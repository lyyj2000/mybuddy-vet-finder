-- DEVELOPMENT RECORD: three migrations already applied on 2026-12-19.
-- Not a rerunnable production installer; use Supabase migration history.

alter table public.community_collection_history add column if not exists reason_code text;
create or replace function public.community_member_eligible(p_user_id uuid) returns boolean language sql stable security invoker set search_path=pg_catalog,public as $$
select p_user_id is not null and not exists(select 1 from public.member_account_status s where s.user_id=p_user_id and s.account_status<>'active');
$$;
create or replace function public.community_pair_eligible(p_giver uuid,p_seeker uuid) returns boolean language sql stable security invoker set search_path=pg_catalog,public as $$
select p_giver is not null and p_seeker is not null and p_giver<>p_seeker and public.community_member_eligible(p_giver) and public.community_member_eligible(p_seeker) and not exists(select 1 from public.click_connect_disconnections d where (d.actor_user_id=p_giver and d.target_user_id=p_seeker) or (d.actor_user_id=p_seeker and d.target_user_id=p_giver));
$$;
revoke all on function public.community_member_eligible(uuid), public.community_pair_eligible(uuid,uuid) from public,anon,authenticated;
create or replace function public.community_promote_next_internal(p_post_id uuid) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_post public.community_posts%rowtype; v_next uuid; v_now timestamptz:=clock_timestamp();
begin
 select * into v_post from public.community_posts where id=p_post_id for update;
 if not found or v_post.status<>'published' or v_post.category<>'sharing' then return null; end if;
 with closed as (
 update public.community_responses r set status='rejected' where post_id=p_post_id and status in ('pending','accepted') and not public.community_pair_eligible(v_post.author_id,r.author_id) returning id
 ) insert into public.community_collection_history(post_id,response_id,event,reason_code) select p_post_id,id,'cancelled','safety_unavailable' from closed;
 with expired as (
 update public.community_responses set status='expired' where post_id=p_post_id and status='accepted' and (collection_due_at is null or collection_due_at<=v_now) returning id
 ) insert into public.community_collection_history(post_id,response_id,event,reason_code) select p_post_id,id,'expired','collection_deadline' from expired;
 if not public.community_member_eligible(v_post.author_id) or exists(select 1 from public.community_responses where post_id=p_post_id and status='accepted') then return null; end if;
 select r.id into v_next from public.community_responses r where r.post_id=p_post_id and r.status='pending' and public.community_pair_eligible(v_post.author_id,r.author_id) order by r.created_at,r.id limit 1 for update;
 if v_next is null then return null; end if;
 update public.community_responses set status='accepted',reserved_at=v_now,collection_due_at=v_now+make_interval(mins=>v_post.collection_window_minutes) where id=v_next;
 insert into public.community_collection_history(post_id,response_id,event) values(p_post_id,v_next,'reserved');
 return v_next;
end; $$;
create or replace function public.community_process_expired_reservations() returns integer language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_post_id uuid; v_count integer:=0;
begin
 for v_post_id in select p.id from public.community_posts p where p.category='sharing' and p.status='published' and (
 exists(select 1 from public.community_responses r where r.post_id=p.id and r.status in ('accepted','pending') and (not public.community_pair_eligible(p.author_id,r.author_id) or (r.status='accepted' and (r.collection_due_at is null or r.collection_due_at<=clock_timestamp()))))
 or (exists(select 1 from public.community_responses r where r.post_id=p.id and r.status='pending') and not exists(select 1 from public.community_responses r where r.post_id=p.id and r.status='accepted'))
 ) order by p.id limit 100 for update of p skip locked
 loop perform public.community_promote_next_internal(v_post_id); v_count:=v_count+1; end loop;
 return v_count;
end; $$;
CREATE OR REPLACE FUNCTION public.community_confirm_collection(p_response_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_post public.community_posts%rowtype; v_response public.community_responses%rowtype; begin perform public.assert_current_member_active(); select p.* into v_post from public.community_posts p join public.community_responses r on r.post_id=p.id where r.id=p_response_id for update of p; if not found or v_post.author_id<>auth.uid() or v_post.status<>'published' or v_post.category<>'sharing' then raise exception 'Action unavailable'; end if; select * into v_response from public.community_responses where id=p_response_id for update; if not public.community_pair_eligible(v_post.author_id,v_response.author_id) or v_response.status<>'accepted' or v_response.collection_due_at is null or v_response.collection_due_at<=clock_timestamp() then raise exception 'Reservation no longer active'; end if; update public.community_responses set status='completed',completed_at=clock_timestamp() where id=p_response_id; insert into public.community_collection_history(post_id,response_id,actor_id,event) values(v_post.id,p_response_id,auth.uid(),'completed'); with closed as (update public.community_responses set status='rejected' where post_id=v_post.id and status='pending' returning id) insert into public.community_collection_history(post_id,response_id,actor_id,event) select v_post.id,id,auth.uid(),'cancelled' from closed; update public.community_posts set status='fulfilled' where id=v_post.id; end; $function$
;
CREATE OR REPLACE FUNCTION public.community_list_sharing(p_category_code text DEFAULT NULL::text, p_condition text DEFAULT NULL::text, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
select coalesce(jsonb_agg(to_jsonb(x) order by x.published_at desc),'[]'::jsonb) from (
 select p.id,p.title,p.body,p.sharing_category_code,p.item_condition,p.condition_details,p.defect_disclosure,p.collection_window_minutes,p.sharing_published_at as published_at,p.sharing_expires_at as expires_at,
 case when exists(select 1 from public.community_responses r where r.post_id=p.id and r.status='accepted' and r.collection_due_at>now() and public.community_pair_eligible(p.author_id,r.author_id)) then 'reserved' else 'available' end as availability,
 (select jsonb_agg(jsonb_build_object('position',f.position,'path',f.object_path) order by f.position) from public.community_sharing_photos f join public.community_photo_validations v on v.photo_id=f.id where f.post_id=p.id) as photos
 from public.community_posts p where p.category='sharing' and p.status='published' and public.community_member_eligible(p.author_id) and p.sharing_submitted_at is not null and p.sharing_expires_at>now() and (p_category_code is null or p.sharing_category_code=p_category_code) and (p_condition is null or p.item_condition=p_condition) order by p.sharing_published_at desc,p.id limit greatest(1,least(coalesce(p_limit,30),100))
)x
$function$
;
CREATE OR REPLACE FUNCTION public.community_list_published_posts(p_limit integer DEFAULT 30)
 RETURNS TABLE(id uuid, category text, title text, body text, status text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ select p.id,p.category,p.title,p.body,p.status,p.created_at from public.community_posts p where p.status in ('published','fulfilled') and (p.category<>'sharing' or (public.community_member_eligible(p.author_id) and (p.status='fulfilled' or (p.sharing_submitted_at is not null and p.sharing_expires_at>now())))) order by p.created_at desc,p.id limit greatest(1,least(coalesce(p_limit,30),100)); $function$
;
CREATE OR REPLACE FUNCTION public.community_can_read_approved_photo(p_path text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
select exists(select 1 from public.community_sharing_photos f join public.community_posts p on p.id=f.post_id join public.community_photo_validations v on v.photo_id=f.id where f.object_path=p_path and p.category='sharing' and p.status='published' and public.community_member_eligible(p.author_id) and p.sharing_expires_at>now() and p.sharing_submitted_at is not null)
$function$
;
create or replace function public.community_guard_restricted_giver() returns trigger language plpgsql security definer set search_path=pg_catalog,public as $$
begin if new.category='sharing' and new.status='published' and (tg_op='INSERT' or old.status is distinct from new.status) and not public.community_member_eligible(new.author_id) then raise exception 'Listing unavailable'; end if; return new; end; $$;
revoke all on function public.community_guard_restricted_giver() from public,anon,authenticated;
create trigger community_guard_restricted_giver before insert or update of status on public.community_posts for each row execute function public.community_guard_restricted_giver();
create or replace function public.community_disconnect_member(p_response_id uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_post public.community_posts%rowtype; v_response public.community_responses%rowtype; v_target uuid; v_created boolean;
begin
 perform public.assert_current_member_active();
 select p.* into v_post from public.community_posts p join public.community_responses r on r.post_id=p.id where r.id=p_response_id for update of p;
 if not found or v_post.category<>'sharing' then raise exception 'Interaction unavailable'; end if;
 select * into v_response from public.community_responses where id=p_response_id;
 if v_actor=v_post.author_id then v_target:=v_response.author_id; elsif v_actor=v_response.author_id then v_target:=v_post.author_id; else raise exception 'Interaction unavailable'; end if;
 if v_target=v_actor then raise exception 'Interaction unavailable'; end if;
 insert into public.click_connect_disconnections(actor_user_id,target_user_id) values(v_actor,v_target) on conflict(actor_user_id,target_user_id) do nothing;
 v_created:=found;
 perform public.community_promote_next_internal(v_post.id);
 return jsonb_build_object('success',true,'created',v_created);
end; $$;
create or replace function public.community_reconnect_member(p_response_id uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_target uuid; v_removed boolean;
begin
 perform public.assert_current_member_active();
 select case when p.author_id=v_actor then r.author_id when r.author_id=v_actor then p.author_id end into v_target from public.community_posts p join public.community_responses r on r.post_id=p.id where r.id=p_response_id and p.category='sharing';
 if v_target is null or v_actor=v_target then raise exception 'Interaction unavailable'; end if;
 delete from public.click_connect_disconnections where actor_user_id=v_actor and target_user_id=v_target;
 v_removed:=found;
 return jsonb_build_object('success',true,'removed_own_block',v_removed);
end; $$;
revoke all on function public.community_disconnect_member(uuid),public.community_reconnect_member(uuid) from public,anon;
grant execute on function public.community_disconnect_member(uuid),public.community_reconnect_member(uuid) to authenticated;
revoke all on function public.community_promote_next_internal(uuid),public.community_process_expired_reservations() from public,anon,authenticated;
grant execute on function public.community_process_expired_reservations() to service_role;


-- Next recorded migration


alter table public.community_reports add column if not exists reason_code text not null default 'other', add column if not exists resolved_at timestamptz, add column if not exists resolved_by uuid references public.profiles(id), add column if not exists resolution_note text;
alter table public.community_reports add constraint community_report_status_valid check(status in ('pending','reviewing','resolved','dismissed'));
alter table public.community_reports add constraint community_report_reason_code_valid check(reason_code in ('irrelevant','unsafe_item','misleading','commercial','privacy','harassment','no_show','other'));
create index community_reports_review_queue on public.community_reports(status,created_at);
create index community_reports_post_reporter_idx on public.community_reports(post_id,reporter_id);
create or replace function public.community_report_sharing(p_post_id uuid,p_response_id uuid,p_reason_code text,p_reason text) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_post public.community_posts%rowtype; v_response public.community_responses%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_reason_code is null or p_reason_code not in ('irrelevant','unsafe_item','misleading','commercial','privacy','harassment','no_show','other') or p_reason is null or char_length(trim(p_reason)) not between 1 and 2000 then raise exception 'Choose a reason and describe the issue (1-2000 characters)'; end if;
 select * into v_post from public.community_posts where id=p_post_id for update;
 if not found or v_post.category<>'sharing' then raise exception 'Report unavailable'; end if;
 if p_response_id is null then
   if v_post.author_id=v_actor or v_post.status not in ('published','fulfilled') then raise exception 'Report unavailable'; end if;
 else
   select * into v_response from public.community_responses where id=p_response_id and post_id=p_post_id;
   if not found or v_actor not in (v_post.author_id,v_response.author_id) or v_post.author_id=v_response.author_id then raise exception 'Report unavailable'; end if;
 end if;
 select id into v_id from public.community_reports where post_id=p_post_id and response_id is not distinct from p_response_id and reporter_id=v_actor and status in ('pending','reviewing') order by created_at limit 1;
 if v_id is not null then return v_id; end if;
 insert into public.community_reports(post_id,response_id,reporter_id,reason_code,reason,status) values(p_post_id,p_response_id,v_actor,p_reason_code,trim(p_reason),'pending') returning id into v_id;
 return v_id;
end; $$;
create or replace function public.admin_community_list_reports(p_limit integer default 50) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_result jsonb;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at,x.id),'[]'::jsonb) into v_result from (
 select r.id,r.post_id,r.response_id,r.reporter_id,r.reason_code,r.reason,r.status,r.created_at,r.resolved_at,r.resolved_by,r.resolution_note,p.title,p.author_id as giver_id,s.author_id as seeker_id,p.status as listing_status,
 (auth.uid() in (r.reporter_id,p.author_id) or coalesce(auth.uid()=s.author_id,false)) as conflict_of_interest
 from public.community_reports r join public.community_posts p on p.id=r.post_id left join public.community_responses s on s.id=r.response_id and s.post_id=p.id where p.category='sharing' order by case r.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,r.created_at,r.id limit greatest(1,least(coalesce(p_limit,50),100))
 ) x;
 return v_result;
end; $$;
create or replace function public.admin_community_resolve_report(p_report_id uuid,p_status text,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_report public.community_reports%rowtype; v_post public.community_posts%rowtype; v_seeker uuid;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_status is null or p_status not in ('reviewing','resolved','dismissed') or p_reason is null or char_length(trim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_report from public.community_reports where id=p_report_id for update;
 if not found or v_report.status not in ('pending','reviewing') then raise exception 'Open report unavailable'; end if;
 select * into v_post from public.community_posts where id=v_report.post_id;
 select author_id into v_seeker from public.community_responses where id=v_report.response_id;
 if v_post.category<>'sharing' or v_actor=v_report.reporter_id or v_actor=v_post.author_id or v_actor=v_seeker then raise exception 'Independent Admin review required'; end if;
 update public.community_reports set status=p_status,resolved_at=case when p_status in ('resolved','dismissed') then clock_timestamp() end,resolved_by=case when p_status in ('resolved','dismissed') then v_actor end,resolution_note=trim(p_reason) where id=p_report_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'report',p_report_id,p_status,trim(p_reason));
end; $$;
create or replace function public.admin_community_withdraw_sharing_listing(p_post_id uuid,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_post public.community_posts%rowtype; v record;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_reason is null or char_length(trim(p_reason)) not between 1 and 2000 then raise exception 'Reason required'; end if;
 select * into v_post from public.community_posts where id=p_post_id for update;
 if not found or v_post.category<>'sharing' or v_post.status not in ('pending','published') then raise exception 'Listing unavailable'; end if;
 if v_post.author_id=v_actor or exists(select 1 from public.community_responses where post_id=p_post_id and author_id=v_actor) then raise exception 'Independent Admin review required'; end if;
 update public.community_posts set status='withdrawn',sharing_close_reason='cancelled' where id=p_post_id;
 for v in update public.community_responses set status='rejected' where post_id=p_post_id and status in ('pending','accepted') returning id,author_id loop
 insert into public.community_collection_history(post_id,response_id,actor_id,event,reason_code) values(p_post_id,v.id,v_actor,'cancelled','admin_withdrawal');
 perform public.enqueue_click_connect_notification(v.author_id,'community.listing_cancelled',jsonb_build_object('post_id',p_post_id,'response_id',v.id),'community:listing_cancelled:'||p_post_id||':'||v.author_id);
 end loop;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'post',p_post_id,'safety_withdrawal',trim(p_reason));
end; $$;
create or replace function public.community_my_sharing_interactions(p_limit integer default 50) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_result jsonb;
begin
 if v_actor is null then raise exception 'Authentication required'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.response_id),'[]'::jsonb) into v_result from (
 select p.id as post_id,p.title,p.status as listing_status,r.id as response_id,r.status,r.created_at,r.reserved_at,r.collection_due_at,r.completed_at,
 case when p.author_id=v_actor then 'giver' else 'seeker' end as role,
 public.community_pair_eligible(p.author_id,r.author_id) as interaction_available,
 exists(select 1 from public.click_connect_disconnections d where d.actor_user_id=v_actor and d.target_user_id=case when p.author_id=v_actor then r.author_id else p.author_id end) as disconnected_by_me,
 case when r.status='pending' and public.community_pair_eligible(p.author_id,r.author_id) then 1+(select count(*) from public.community_responses r2 where r2.post_id=p.id and r2.status='pending' and (r2.created_at,r2.id)<(r.created_at,r.id) and public.community_pair_eligible(p.author_id,r2.author_id)) end as waiting_position
 from public.community_responses r join public.community_posts p on p.id=r.post_id where p.category='sharing' and (p.author_id=v_actor or r.author_id=v_actor) order by r.created_at desc,r.id limit greatest(1,least(coalesce(p_limit,50),100))
 ) x;
 return v_result;
end; $$;
revoke all on function public.community_report_sharing(uuid,uuid,text,text),public.admin_community_list_reports(integer),public.admin_community_resolve_report(uuid,text,text),public.admin_community_withdraw_sharing_listing(uuid,text),public.community_my_sharing_interactions(integer) from public,anon;
grant execute on function public.community_report_sharing(uuid,uuid,text,text),public.admin_community_list_reports(integer),public.admin_community_resolve_report(uuid,text,text),public.admin_community_withdraw_sharing_listing(uuid,text),public.community_my_sharing_interactions(integer) to authenticated;
revoke all on function public.community_guard_expired_listing(),public.community_sharing_lifetime_trigger() from public,anon,authenticated;


-- Next recorded migration


insert into public.notification_event_types(event_key,module,description,channel_policy,delivery_class,is_enabled) values
('community.interaction_unavailable','community','Neutral update when a sharing interaction becomes unavailable','{"in_app":"required","email":"disabled","whatsapp":"disabled"}'::jsonb,'transactional',false)
on conflict(event_key) do nothing;
insert into public.notification_templates(event_key,channel,subject_template,body_template) values ('community.interaction_unavailable','in_app','Sharing update','This sharing request is no longer available. Please check your current sharing activity for updates.')
on conflict(event_key,channel,locale,template_version) do nothing;
create or replace function public.community_notify_collection_history() returns trigger language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_recipient uuid; v_giver uuid; v_due timestamptz; v_reserved timestamptz; v_event text; v_payload jsonb;
begin
 select r.author_id,p.author_id,r.collection_due_at,r.reserved_at into v_recipient,v_giver,v_due,v_reserved from public.community_responses r join public.community_posts p on p.id=r.post_id where r.id=new.response_id;
 if not found then return new; end if;
 if new.event='cancelled' and new.reason_code='safety_unavailable' then
  v_payload:=jsonb_build_object('post_id',new.post_id,'response_id',new.response_id);
  if public.community_member_eligible(v_recipient) then perform public.enqueue_click_connect_notification(v_recipient,'community.interaction_unavailable',v_payload,'community:history:'||new.id||':'||v_recipient); end if;
  if v_reserved is not null and public.community_member_eligible(v_giver) then perform public.enqueue_click_connect_notification(v_giver,'community.interaction_unavailable',v_payload,'community:history:'||new.id||':'||v_giver); end if;
  return new;
 end if;
 v_event:=case new.event when 'reserved' then case when exists(select 1 from public.community_collection_history h where h.post_id=new.post_id and h.event='reserved' and h.id<>new.id) then 'community.seeker_promoted' else 'community.reservation_confirmed' end when 'expired' then 'community.reservation_expired' when 'completed' then 'community.collection_completed' else null end;
 if v_event is null then return new; end if;
 v_payload:=jsonb_build_object('post_id',new.post_id,'response_id',new.response_id,'collection_due_at',v_due);
 perform public.enqueue_click_connect_notification(v_recipient,v_event,v_payload,'community:history:'||new.id||':'||v_recipient);
 if new.event='completed' then perform public.enqueue_click_connect_notification(v_giver,v_event,v_payload,'community:history:'||new.id||':'||v_giver); end if;
 return new;
end; $$;
revoke all on function public.community_notify_collection_history() from public,anon,authenticated;
create or replace function public.community_reconnect_member(p_response_id uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_target uuid; v_removed boolean; v_post_id uuid;
begin
 perform public.assert_current_member_active();
 select case when p.author_id=v_actor then r.author_id when r.author_id=v_actor then p.author_id end into v_target from public.community_posts p join public.community_responses r on r.post_id=p.id where r.id=p_response_id and p.category='sharing';
 if v_target is null or v_actor=v_target then raise exception 'Interaction unavailable'; end if;
 if not exists(select 1 from public.click_connect_disconnections where actor_user_id=v_actor and target_user_id=v_target) then return jsonb_build_object('success',true,'removed_own_block',false); end if;
 -- Reconcile live affected requests while the block remains in place, so reconnect never restores them.
 for v_post_id in select p.id from public.community_posts p where p.category='sharing' and p.status='published' and exists(select 1 from public.community_responses r where r.post_id=p.id and r.status in ('pending','accepted') and ((p.author_id=v_actor and r.author_id=v_target) or (p.author_id=v_target and r.author_id=v_actor))) order by p.id for update of p
 loop perform public.community_promote_next_internal(v_post_id); end loop;
 delete from public.click_connect_disconnections where actor_user_id=v_actor and target_user_id=v_target;
 v_removed:=found;
 return jsonb_build_object('success',true,'removed_own_block',v_removed);
end; $$;
create or replace function public.admin_community_list_reports(p_limit integer default 50) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_result jsonb;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict_of_interest then jsonb_build_object('id',x.id,'status',x.status,'created_at',x.created_at,'conflict_of_interest',true) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,x.created_at,x.id),'[]'::jsonb) into v_result from (
 select r.id,r.post_id,r.response_id,r.reporter_id,r.reason_code,r.reason,r.status,r.created_at,r.resolved_at,r.resolved_by,r.resolution_note,p.title,p.author_id as giver_id,s.author_id as seeker_id,p.status as listing_status,
 (auth.uid() in (r.reporter_id,p.author_id) or coalesce(auth.uid()=s.author_id,false)) as conflict_of_interest
 from public.community_reports r join public.community_posts p on p.id=r.post_id left join public.community_responses s on s.id=r.response_id and s.post_id=p.id where p.category='sharing' order by case r.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,r.created_at,r.id limit greatest(1,least(coalesce(p_limit,50),100))
 ) x;
 return v_result;
end; $$;
