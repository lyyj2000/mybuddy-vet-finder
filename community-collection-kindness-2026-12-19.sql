-- Already applied on Supabase on 2026-12-19; development record, not a rerunnable installer.
-- Apply via migration history, not by running this archive again.

create table public.community_collection_messages(
 id uuid primary key default gen_random_uuid(),
 response_id uuid not null references public.community_responses(id) on delete restrict,
 sender_id uuid not null references public.profiles(id) on delete restrict,
 client_message_id uuid not null,
 body text not null check(char_length(btrim(body)) between 1 and 500),
 created_at timestamptz not null default clock_timestamp(),
 unique(response_id,sender_id,client_message_id)
);
create index community_collection_messages_thread on public.community_collection_messages(response_id,created_at,id);
alter table public.community_collection_messages enable row level security;
revoke all on public.community_collection_messages from public,anon,authenticated;
grant select,insert on public.community_collection_messages to service_role;

insert into public.notification_event_types(event_key,module,description,channel_policy,delivery_class,is_enabled) values
('community.collection_message','community','A new private collection message','{"in_app":"required","email":"disabled","whatsapp":"disabled"}'::jsonb,'transactional',false)
on conflict(event_key) do nothing;
insert into public.notification_templates(event_key,channel,subject_template,body_template) values ('community.collection_message','in_app','Collection update','You have a new collection message. Open My Sharing Activity to view it while your reservation is active.')
on conflict(event_key,channel,locale,template_version) do nothing;

create or replace function public.community_get_collection_messages(p_response_id uuid) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active();
 select jsonb_build_object('response_id',r.id,'title',p.title,'collection_due_at',r.collection_due_at,'role',case when p.author_id=v_actor then 'giver' else 'seeker' end,
 'messages',coalesce((select jsonb_agg(jsonb_build_object('id',m.id,'body',m.body,'created_at',m.created_at,'mine',m.sender_id=v_actor) order by m.created_at,m.id) from public.community_collection_messages m where m.response_id=r.id),'[]'::jsonb))
 into v_out from public.community_posts p join public.community_responses r on r.post_id=p.id
 where r.id=p_response_id and p.category='sharing' and p.status='published' and r.status='accepted' and r.collection_due_at>clock_timestamp()
 and v_actor in (p.author_id,r.author_id) and public.community_pair_eligible(p.author_id,r.author_id);
 if v_out is null then raise exception 'Collection conversation unavailable'; end if;
 return v_out;
end; $$;

create or replace function public.community_send_collection_message(p_response_id uuid,p_body text,p_client_message_id uuid) returns uuid
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_post public.community_posts%rowtype; v_response public.community_responses%rowtype; v_id uuid; v_recipient uuid;
begin
 perform public.assert_current_member_active();
 if p_client_message_id is null or p_body is null or char_length(btrim(p_body)) not between 1 and 500 then raise exception 'Message must contain 1 to 500 characters'; end if;
 select p.* into v_post from public.community_posts p join public.community_responses r on r.post_id=p.id where r.id=p_response_id for update of p;
 if not found then raise exception 'Collection conversation unavailable'; end if;
 select * into v_response from public.community_responses where id=p_response_id for update;
 if not found or v_post.category<>'sharing' or v_post.status<>'published' or v_response.status<>'accepted' or v_response.collection_due_at is null or v_response.collection_due_at<=clock_timestamp() or v_actor not in (v_post.author_id,v_response.author_id) or not public.community_pair_eligible(v_post.author_id,v_response.author_id) then raise exception 'Collection conversation unavailable'; end if;
 select id into v_id from public.community_collection_messages where response_id=p_response_id and sender_id=v_actor and client_message_id=p_client_message_id;
 if v_id is not null then return v_id; end if;
 if (select count(*) from public.community_collection_messages where response_id=p_response_id and sender_id=v_actor)>=15 then raise exception 'Collection message limit reached'; end if;
 if (select count(*) from public.community_collection_messages where response_id=p_response_id and sender_id=v_actor and created_at>clock_timestamp()-interval '1 minute')>=5 then raise exception 'Please wait before sending another message'; end if;
 insert into public.community_collection_messages(response_id,sender_id,client_message_id,body) values(p_response_id,v_actor,p_client_message_id,btrim(p_body)) returning id into v_id;
 v_recipient:=case when v_post.author_id=v_actor then v_response.author_id else v_post.author_id end;
 perform public.enqueue_click_connect_notification(v_recipient,'community.collection_message',jsonb_build_object('post_id',v_post.id,'response_id',p_response_id),'community:collection_message:'||v_id);
 return v_id;
end; $$;

create or replace function public.admin_community_get_collection_evidence(p_report_id uuid,p_reason text) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_report public.community_reports%rowtype; v_giver uuid; v_seeker uuid; v_out jsonb;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 1000 then raise exception 'Evidence access requires a reason'; end if;
 select * into v_report from public.community_reports where id=p_report_id and response_id is not null and status in ('pending','reviewing');
 if not found then raise exception 'Open interaction report unavailable'; end if;
 select p.author_id,r.author_id into v_giver,v_seeker from public.community_posts p join public.community_responses r on r.post_id=p.id where p.id=v_report.post_id and r.id=v_report.response_id and p.category='sharing';
 if not found or v_actor in (v_giver,v_seeker,v_report.reporter_id) then raise exception 'Independent Admin review required'; end if;
 select coalesce(jsonb_agg(jsonb_build_object('body',m.body,'created_at',m.created_at,'sender_role',case when m.sender_id=v_giver then 'giver' else 'seeker' end) order by m.created_at,m.id),'[]'::jsonb) into v_out from public.community_collection_messages m where m.response_id=v_report.response_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'report',p_report_id,'viewed_collection_evidence',btrim(p_reason));
 return v_out;
end; $$;

revoke all on function public.community_get_collection_messages(uuid),public.community_send_collection_message(uuid,text,uuid),public.admin_community_get_collection_evidence(uuid,text) from public,anon;
grant execute on function public.community_get_collection_messages(uuid),public.community_send_collection_message(uuid,text,uuid),public.admin_community_get_collection_evidence(uuid,text) to authenticated;


-- Next recorded migration


create table public.community_sharing_thanks(
 response_id uuid primary key references public.community_responses(id) on delete restrict,
 sender_id uuid not null references public.profiles(id) on delete restrict,
 recipient_id uuid not null references public.profiles(id) on delete restrict,
 thank_you_code text not null check(thank_you_code in ('thank_you','made_a_difference','very_kind')),
 created_at timestamptz not null default clock_timestamp(),
 check(sender_id<>recipient_id)
);
alter table public.community_sharing_thanks enable row level security;
revoke all on public.community_sharing_thanks from public,anon,authenticated;
grant select,insert on public.community_sharing_thanks to service_role;

alter table public.community_kindness_nominations
 add column if not exists sharing_response_id uuid references public.community_responses(id) on delete restrict,
 add column if not exists reviewed_at timestamptz,
 add column if not exists reviewed_by uuid references public.profiles(id),
 add column if not exists review_reason text;
create unique index community_kindness_once_per_sharing_response on public.community_kindness_nominations(sharing_response_id) where sharing_response_id is not null;
alter table public.community_kindness_nominations add constraint community_sharing_nomination_status_check check(sharing_response_id is null or status in ('pending','approved','rejected'));
create index community_sharing_nomination_queue on public.community_kindness_nominations(status,created_at) where sharing_response_id is not null;
revoke all on public.community_kindness_nominations,public.community_rewards from public,anon,authenticated;

insert into public.notification_event_types(event_key,module,description,channel_policy,delivery_class,is_enabled) values
('community.sharing_thank_you','community','A private thank-you after successful sharing','{"in_app":"required","email":"disabled","whatsapp":"disabled"}'::jsonb,'transactional',false),
('community.kindness_recognised','community','Independently approved kindness recognition','{"in_app":"required","email":"disabled","whatsapp":"disabled"}'::jsonb,'transactional',false)
on conflict(event_key) do nothing;
insert into public.notification_templates(event_key,channel,subject_template,body_template) values
('community.sharing_thank_you','in_app','Someone said thank you','Your kindness made a difference. Open My Sharing Activity to see your thank-you.'),
('community.kindness_recognised','in_app','Kindness recognised','Your sharing contribution has been recognised by MyBuddy. Thank you for being kind.')
on conflict(event_key,channel,locale,template_version) do nothing;

create or replace function public.community_say_thank_you(p_response_id uuid,p_thank_you_code text) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_post public.community_posts%rowtype; v_response public.community_responses%rowtype; v_created boolean;
begin
 perform public.assert_current_member_active();
 if p_thank_you_code is null or p_thank_you_code not in ('thank_you','made_a_difference','very_kind') then raise exception 'Choose a thank-you message'; end if;
 select p.* into v_post from public.community_posts p join public.community_responses r on r.post_id=p.id where r.id=p_response_id for update of p;
 if not found then raise exception 'Thank-you unavailable'; end if;
 select * into v_response from public.community_responses where id=p_response_id for update;
 if not found or v_post.category<>'sharing' or v_post.status<>'fulfilled' or v_response.status<>'completed' or v_response.completed_at is null or v_response.author_id<>v_actor or not public.community_pair_eligible(v_post.author_id,v_actor) then raise exception 'Thank-you unavailable'; end if;
 insert into public.community_sharing_thanks(response_id,sender_id,recipient_id,thank_you_code) values(p_response_id,v_actor,v_post.author_id,p_thank_you_code) on conflict(response_id) do nothing;
 v_created:=found;
 if v_created then perform public.enqueue_click_connect_notification(v_post.author_id,'community.sharing_thank_you',jsonb_build_object('post_id',v_post.id,'response_id',p_response_id),'community:sharing_thank_you:'||p_response_id); end if;
 return jsonb_build_object('sent',true,'created',v_created);
end; $$;

create or replace function public.community_nominate_sharing_kindness(p_response_id uuid,p_story text) returns uuid
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_post public.community_posts%rowtype; v_response public.community_responses%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_story is null or char_length(btrim(p_story)) not between 1 and 1000 then raise exception 'Describe the kindness (1–1000 characters)'; end if;
 select p.* into v_post from public.community_posts p join public.community_responses r on r.post_id=p.id where r.id=p_response_id for update of p;
 if not found then raise exception 'Nomination unavailable'; end if;
 select * into v_response from public.community_responses where id=p_response_id for update;
 if not found or v_post.category<>'sharing' or v_post.status<>'fulfilled' or v_response.status<>'completed' or v_response.completed_at is null or v_response.author_id<>v_actor or not public.community_pair_eligible(v_post.author_id,v_actor) then raise exception 'Nomination unavailable'; end if;
 select id into v_id from public.community_kindness_nominations where sharing_response_id=p_response_id;
 if v_id is not null then return v_id; end if;
 insert into public.community_kindness_nominations(post_id,sharing_response_id,nominator_id,nominee_id,story,status) values(v_post.id,p_response_id,v_actor,v_post.author_id,btrim(p_story),'pending') returning id into v_id;
 return v_id;
end; $$;

create or replace function public.admin_community_list_sharing_nominations(p_limit integer default 50) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_result jsonb;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict_of_interest then jsonb_build_object('id',x.id,'status',x.status,'created_at',x.created_at,'conflict_of_interest',true) else to_jsonb(x) end order by case x.status when 'pending' then 0 else 1 end,x.created_at,x.id),'[]'::jsonb) into v_result from (
 select n.id,n.post_id,n.sharing_response_id,n.nominator_id,n.nominee_id,n.story,n.status,n.created_at,n.reviewed_at,n.reviewed_by,n.review_reason,p.title,
 v_actor in (n.nominator_id,n.nominee_id) as conflict_of_interest,
 exists(select 1 from public.community_reports r where r.post_id=n.post_id and (r.response_id is null or r.response_id=n.sharing_response_id) and r.status in ('pending','reviewing')) as open_safety_report,
 exists(select 1 from public.community_rewards w where w.nomination_id=n.id) as reward_recorded
 from public.community_kindness_nominations n join public.community_posts p on p.id=n.post_id where n.sharing_response_id is not null and p.category='sharing'
 order by case n.status when 'pending' then 0 else 1 end,n.created_at,n.id limit greatest(1,least(coalesce(p_limit,50),100))
 ) x;
 return v_result;
end; $$;

create or replace function public.admin_community_review_sharing_nomination(p_nomination_id uuid,p_approve boolean,p_reason text) returns void
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_nom public.community_kindness_nominations%rowtype; v_post public.community_posts%rowtype; v_resp public.community_responses%rowtype; v_status text;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_approve is null or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_nom from public.community_kindness_nominations where id=p_nomination_id and sharing_response_id is not null;
 if not found then raise exception 'Pending nomination unavailable'; end if;
 select * into v_post from public.community_posts where id=v_nom.post_id for update;
 if not found then raise exception 'Pending nomination unavailable'; end if;
 select * into v_nom from public.community_kindness_nominations where id=p_nomination_id for update;
 if v_nom.status<>'pending' then raise exception 'Pending nomination unavailable'; end if;
 if v_actor in (v_nom.nominator_id,v_nom.nominee_id) then raise exception 'Independent Admin review required'; end if;
 select * into v_resp from public.community_responses where id=v_nom.sharing_response_id and post_id=v_post.id for update;
 if not found or v_post.category<>'sharing' or v_post.status<>'fulfilled' or v_resp.status<>'completed' or v_resp.completed_at is null or v_resp.author_id<>v_nom.nominator_id or v_post.author_id<>v_nom.nominee_id then raise exception 'Completed sharing record required'; end if;
 if p_approve and (not public.community_pair_eligible(v_nom.nominee_id,v_nom.nominator_id) or exists(select 1 from public.community_reports r where r.post_id=v_post.id and (r.response_id is null or r.response_id=v_resp.id) and r.status in ('pending','reviewing'))) then raise exception 'Resolve safety restrictions before recognising kindness'; end if;
 v_status:=case when p_approve then 'approved' else 'rejected' end;
 update public.community_kindness_nominations set status=v_status,reviewed_at=clock_timestamp(),reviewed_by=v_actor,review_reason=btrim(p_reason) where id=v_nom.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'kindness_nomination',v_nom.id,v_status,btrim(p_reason));
 if p_approve then perform public.enqueue_click_connect_notification(v_nom.nominee_id,'community.kindness_recognised',jsonb_build_object('post_id',v_post.id,'response_id',v_resp.id),'community:kindness_recognised:'||v_nom.id); end if;
end; $$;

CREATE OR REPLACE FUNCTION public.community_my_sharing_interactions(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_result jsonb;
begin
 if v_actor is null then raise exception 'Authentication required'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.response_id),'[]'::jsonb) into v_result from (
 select p.id as post_id,p.title,p.status as listing_status,r.id as response_id,r.status,r.created_at,r.reserved_at,r.collection_due_at,r.completed_at,
 case when p.author_id=v_actor then 'giver' else 'seeker' end as role,
 public.community_pair_eligible(p.author_id,r.author_id) as interaction_available,
 exists(select 1 from public.click_connect_disconnections d where d.actor_user_id=v_actor and d.target_user_id=case when p.author_id=v_actor then r.author_id else p.author_id end) as disconnected_by_me,
 case when v_actor=r.author_id or public.community_pair_eligible(p.author_id,r.author_id) then (select t.thank_you_code from public.community_sharing_thanks t where t.response_id=r.id) end as thank_you_code,
 (select n.status from public.community_kindness_nominations n where n.sharing_response_id=r.id and (n.nominator_id=v_actor or (n.nominee_id=v_actor and n.status='approved'))) as kindness_status,
 case when r.status='pending' and public.community_pair_eligible(p.author_id,r.author_id) then 1+(select count(*) from public.community_responses r2 where r2.post_id=p.id and r2.status='pending' and (r2.created_at,r2.id)<(r.created_at,r.id) and public.community_pair_eligible(p.author_id,r2.author_id)) end as waiting_position
 from public.community_responses r join public.community_posts p on p.id=r.post_id where p.category='sharing' and (p.author_id=v_actor or r.author_id=v_actor) order by r.created_at desc,r.id limit greatest(1,least(coalesce(p_limit,50),100))
 ) x;
 return v_result;
end; $function$
;

revoke all on function public.community_say_thank_you(uuid,text),public.community_nominate_sharing_kindness(uuid,text),public.admin_community_list_sharing_nominations(integer),public.admin_community_review_sharing_nomination(uuid,boolean,text) from public,anon;
grant execute on function public.community_say_thank_you(uuid,text),public.community_nominate_sharing_kindness(uuid,text),public.admin_community_list_sharing_nominations(integer),public.admin_community_review_sharing_nomination(uuid,boolean,text) to authenticated;


-- Next recorded migration


create table public.community_sharing_reward_policy(
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false,
 reward_amount integer check(reward_amount>0),
 monthly_limit integer check(monthly_limit>0),
 updated_at timestamptz not null default now(),
 check(not enabled or (reward_amount is not null and monthly_limit is not null))
);
insert into public.community_sharing_reward_policy(singleton,enabled) values(true,false);
alter table public.community_sharing_reward_policy enable row level security;
revoke all on public.community_sharing_reward_policy from public,anon,authenticated;
grant select on public.community_sharing_reward_policy to service_role;

create or replace function public.admin_community_sharing_reward_policy() returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_policy public.community_sharing_reward_policy%rowtype;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select * into v_policy from public.community_sharing_reward_policy where singleton;
 return jsonb_build_object('enabled',coalesce(v_policy.enabled,false),'reward_amount',v_policy.reward_amount,'monthly_limit',v_policy.monthly_limit);
end; $$;

create or replace function public.admin_community_award_sharing_kindness(p_nomination_id uuid,p_reason text) returns jsonb
language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_policy public.community_sharing_reward_policy%rowtype;
 v_nom public.community_kindness_nominations%rowtype; v_post public.community_posts%rowtype; v_resp public.community_responses%rowtype;
 v_reward public.community_rewards%rowtype; v_tx uuid; v_month_start timestamptz; v_month_end timestamptz;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Award reason required'; end if;
 select * into v_policy from public.community_sharing_reward_policy where singleton for share;
 if not found or not v_policy.enabled or v_policy.reward_amount is null or v_policy.monthly_limit is null then raise exception 'Sharing kindness rewards are not enabled'; end if;
 select * into v_nom from public.community_kindness_nominations where id=p_nomination_id and sharing_response_id is not null;
 if not found then raise exception 'Approved recognition required'; end if;
 select * into v_post from public.community_posts where id=v_nom.post_id for update;
 if not found then raise exception 'Approved recognition required'; end if;
 select * into v_nom from public.community_kindness_nominations where id=p_nomination_id for update;
 if v_nom.status<>'approved' or v_nom.reviewed_by is null or v_nom.reviewed_by in (v_nom.nominator_id,v_nom.nominee_id) or v_nom.reviewed_at is null then raise exception 'Independent recognition required'; end if;
 if v_actor in (v_nom.nominator_id,v_nom.nominee_id) then raise exception 'Independent Admin approval required'; end if;
 select * into v_reward from public.community_rewards where nomination_id=v_nom.id;
 if found then return jsonb_build_object('awarded',true,'created',false,'amount',v_reward.amount); end if;
 select * into v_resp from public.community_responses where id=v_nom.sharing_response_id and post_id=v_post.id for update;
 if not found or v_post.category<>'sharing' or v_post.status<>'fulfilled' or v_resp.status<>'completed' or v_resp.completed_at is null or v_resp.author_id<>v_nom.nominator_id or v_post.author_id<>v_nom.nominee_id then raise exception 'Completed sharing record required'; end if;
 if not public.community_pair_eligible(v_nom.nominee_id,v_nom.nominator_id) or exists(select 1 from public.community_reports r where r.post_id=v_post.id and (r.response_id is null or r.response_id=v_resp.id) and r.status in ('pending','reviewing')) then raise exception 'Resolve safety restrictions before awarding Buddycoins'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended(v_nom.nominee_id::text,0));
 perform 1 from public.profiles where id=v_nom.nominee_id for update;
 if not found then raise exception 'Member profile not found'; end if;
 v_month_start:=date_trunc('month',now() at time zone 'Asia/Singapore') at time zone 'Asia/Singapore';
 v_month_end:=(v_month_start at time zone 'Asia/Singapore'+interval '1 month') at time zone 'Asia/Singapore';
 if (select count(*) from public.token_transactions where user_id=v_nom.nominee_id and transaction_type='sharing_kindness' and created_at>=v_month_start and created_at<v_month_end)>=v_policy.monthly_limit then raise exception 'Monthly sharing kindness reward limit reached'; end if;
 -- Dedicated, evidence-bound route. Do not add an unrestricted sharing reward type to award_tokens().
 insert into public.token_transactions(user_id,amount,transaction_type,reference_id) values(v_nom.nominee_id,v_policy.reward_amount,'sharing_kindness',v_nom.id::text) returning id into v_tx;
 update public.profiles set tokens=coalesce(tokens,0)+v_policy.reward_amount,lifetime_tokens=coalesce(lifetime_tokens,0)+v_policy.reward_amount where id=v_nom.nominee_id;
 insert into public.community_rewards(nomination_id,recipient_id,approved_by,amount,transaction_id) values(v_nom.id,v_nom.nominee_id,v_actor,v_policy.reward_amount,v_tx);
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'kindness_nomination',v_nom.id,'buddycoins_awarded',btrim(p_reason));
 -- The existing shared notification event is enabled, but the award route remains disabled by policy until launch approval.
 perform public.enqueue_click_connect_notification(v_nom.nominee_id,'community.buddycoins_awarded',jsonb_build_object('amount',v_policy.reward_amount,'nomination_id',v_nom.id),'community:kindness_reward:'||v_nom.id);
 return jsonb_build_object('awarded',true,'created',true,'amount',v_policy.reward_amount);
end; $$;

revoke all on function public.admin_community_sharing_reward_policy(),public.admin_community_award_sharing_kindness(uuid,text) from public,anon;
grant execute on function public.admin_community_sharing_reward_policy(),public.admin_community_award_sharing_kindness(uuid,text) to authenticated;
