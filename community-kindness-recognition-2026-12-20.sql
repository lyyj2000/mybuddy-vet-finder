-- Archive of applied live migrations (20 Dec 2026 SGT); do not rerun as installer.
-- General kindness nominations extend the existing Sharing recognition ledger.
create table public.community_kindness_invites(
 id uuid primary key default gen_random_uuid(),
 nominee_id uuid not null references public.profiles(id) on delete restrict,
 created_at timestamptz not null default clock_timestamp(),
 expires_at timestamptz not null,
 consumed_at timestamptz,
 revoked_at timestamptz,
 check(expires_at>created_at),
 check(consumed_at is null or revoked_at is null)
);
create index community_kindness_invite_member_idx on public.community_kindness_invites(nominee_id,created_at desc);
create unique index community_kindness_one_live_invite on public.community_kindness_invites(nominee_id) where consumed_at is null and revoked_at is null;
alter table public.community_kindness_invites enable row level security;
revoke all on public.community_kindness_invites from public,anon,authenticated;
grant select on public.community_kindness_invites to service_role;

alter table public.community_kindness_nominations
 add column general_invite_id uuid unique references public.community_kindness_invites(id) on delete restrict,
 add column kindness_category text check(kindness_category in ('helping_member','rescue_welfare','guide_assistance_inclusion','community_care','other_pet_kindness')),
 add column public_title text check(public_title is null or char_length(btrim(public_title)) between 1 and 120),
 add column public_story text check(public_story is null or char_length(btrim(public_story)) between 1 and 1500),
 add column nominator_public_consent_at timestamptz,
 add column nominee_confirmed_at timestamptz,
 add column publicity_revoked_at timestamptz,
 add column evidence_verified boolean not null default false,
 add column recognition_source text generated always as (case when sharing_response_id is not null then 'sharing' when general_invite_id is not null then 'general' else 'legacy' end) stored,
 add constraint community_kindness_general_source_check check(general_invite_id is null or (sharing_response_id is null and post_id is null and kindness_category is not null and public_title is not null and char_length(btrim(story)) between 1 and 1000 and status in ('awaiting_confirmation','pending','approved','rejected','declined','withdrawn') and (public_story is null)=(nominator_public_consent_at is null) and (status not in ('pending','approved','rejected') or nominee_confirmed_at is not null) and (publicity_consent_at is null or (public_story is not null and nominee_confirmed_at is not null)) and (not evidence_verified or (status='approved' and reviewed_by is not null)))),
 add constraint community_kindness_independent_review check(reviewed_by is null or reviewed_by not in(nominator_id,nominee_id));
create index community_kindness_member_nominator_idx on public.community_kindness_nominations(nominator_id,created_at desc);
create index community_kindness_member_nominee_idx on public.community_kindness_nominations(nominee_id,created_at desc);
create index community_kindness_general_queue_idx on public.community_kindness_nominations(status,created_at) where general_invite_id is not null;
create index community_kindness_public_idx on public.community_kindness_nominations(reviewed_at desc,id) where general_invite_id is not null and status='approved' and publicity_consent_at is not null and publicity_revoked_at is null;

create function public.community_create_kindness_invite() returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v public.community_kindness_invites%rowtype;
begin
 perform public.assert_current_member_active();
 perform pg_advisory_xact_lock(hashtextextended('kindness-invite:'||a::text,0));
 if (select count(*) from public.community_kindness_invites where nominee_id=a and created_at>now()-interval '24 hours')>=5 then raise exception 'Daily code limit reached. Use your existing code or try tomorrow.'; end if;
 update public.community_kindness_invites set revoked_at=clock_timestamp() where nominee_id=a and consumed_at is null and revoked_at is null;
 insert into public.community_kindness_invites(nominee_id,expires_at) values(a,clock_timestamp()+interval '7 days') returning * into v;
 return jsonb_build_object('code',v.id,'expires_at',v.expires_at);
end; $$;
create function public.community_my_kindness_invite() returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v public.community_kindness_invites%rowtype;
begin
 if a is null then raise exception 'Authentication required'; end if;
 select * into v from public.community_kindness_invites where nominee_id=a and revoked_at is null and consumed_at is null and expires_at>now();
 if not found then return null; end if;
 return jsonb_build_object('code',v.id,'expires_at',v.expires_at);
end; $$;
create function public.community_revoke_kindness_invite() returns void language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 if auth.uid() is null then raise exception 'Authentication required'; end if;
 perform pg_advisory_xact_lock(hashtextextended('kindness-invite:'||auth.uid()::text,0));
 update public.community_kindness_invites set revoked_at=clock_timestamp() where nominee_id=auth.uid() and revoked_at is null and consumed_at is null;
end; $$;
create function public.community_nominate_kindness(p_code uuid,p_category text,p_title text,p_private_story text,p_public_story text default null,p_public_consent boolean default false) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v public.community_kindness_invites%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_category is null or p_category not in ('helping_member','rescue_welfare','guide_assistance_inclusion','community_care','other_pet_kindness') or p_title is null or char_length(btrim(p_title)) not between 1 and 120 or p_private_story is null or char_length(btrim(p_private_story)) not between 1 and 1000 then raise exception 'Choose a kind act and enter a title and private description'; end if;
 if p_public_story is not null and (char_length(btrim(p_public_story)) not between 1 and 1500 or p_public_consent is distinct from true) then raise exception 'Public story requires explicit consent and 1–1500 characters'; end if;
 if p_public_story is null and p_public_consent is distinct from false then raise exception 'No public story selected'; end if;
 perform pg_advisory_xact_lock(hashtextextended('kindness-nominate:'||a::text,0));
 if (select count(*) from public.community_kindness_nominations where nominator_id=a and general_invite_id is not null and created_at>now()-interval '24 hours')>=5 then raise exception 'Daily nomination limit reached'; end if;
 if (select count(*) from public.community_kindness_nominations where nominator_id=a and general_invite_id is not null and (status='pending' or (status='awaiting_confirmation' and created_at>now()-interval '14 days')))>=3 then raise exception 'Complete or withdraw an existing nomination first'; end if;
 select * into v from public.community_kindness_invites where id=p_code for update;
 if not found or v.consumed_at is not null or v.revoked_at is not null or v.expires_at<=now() or not public.community_pair_eligible(a,v.nominee_id) then raise exception 'Nomination code unavailable. Ask the member for a new code.'; end if;
 if not exists(select 1 from public.profiles where id=v.nominee_id) then raise exception 'Nomination code unavailable'; end if;
 -- One use, private exact-code lookup only; no member directory or arbitrary recipient ID.
 insert into public.community_kindness_nominations(general_invite_id,nominator_id,nominee_id,story,status,kindness_category,public_title,public_story,nominator_public_consent_at)
 values(v.id,a,v.nominee_id,btrim(p_private_story),'awaiting_confirmation',p_category,btrim(p_title),case when p_public_story is not null then btrim(p_public_story) end,case when p_public_story is not null then clock_timestamp() end) returning id into v_id;
 update public.community_kindness_invites set consumed_at=clock_timestamp() where id=v.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',v_id,'nominated','General nomination; awaiting nominee confirmation');
 perform public.enqueue_click_connect_notification(v.nominee_id,'community.kindness_confirmation_requested',jsonb_build_object('nomination_id',v_id),'community:kindness_confirmation:'||v_id);
 return v_id;
end; $$;
create function public.community_confirm_kindness_nomination(p_nomination_id uuid,p_accept boolean,p_public_consent boolean default false) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare n public.community_kindness_nominations%rowtype; a uuid:=auth.uid();
begin
 perform public.assert_current_member_active();
 if p_accept is null or p_public_consent is null then raise exception 'Choose a response'; end if;
 select * into n from public.community_kindness_nominations where id=p_nomination_id and general_invite_id is not null for update;
 if not found or n.nominee_id<>a or n.status<>'awaiting_confirmation' or n.created_at<=now()-interval '14 days' then raise exception 'Nomination unavailable'; end if;
 if p_accept and not public.community_pair_eligible(n.nominator_id,n.nominee_id) then raise exception 'Nomination unavailable'; end if;
 if p_public_consent and (not p_accept or n.public_story is null or n.nominator_public_consent_at is null or n.publicity_revoked_at is not null) then raise exception 'No public story available for consent'; end if;
 update public.community_kindness_nominations set status=case when p_accept then 'pending' else 'declined' end,nominee_confirmed_at=case when p_accept then clock_timestamp() end,publicity_consent_at=case when p_accept and p_public_consent then clock_timestamp() end where id=n.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',n.id,case when p_accept then 'confirmed' else 'declined' end,case when p_accept and p_public_consent then 'Nominee confirmed exact public text' when p_accept then 'Private recognition only' else 'Nominee declined' end);
end; $$;
create function public.community_withdraw_kindness_nomination(p_nomination_id uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare n public.community_kindness_nominations%rowtype; a uuid:=auth.uid();
begin
 if a is null then raise exception 'Authentication required'; end if;
 select * into n from public.community_kindness_nominations where id=p_nomination_id and general_invite_id is not null for update;
 if not found or a not in(n.nominator_id,n.nominee_id) then raise exception 'Nomination unavailable'; end if;
 if n.status in('declined','rejected','withdrawn') or n.publicity_revoked_at is not null then return; end if;
 update public.community_kindness_nominations set status=case when n.status in('awaiting_confirmation','pending') then 'withdrawn' else n.status end,publicity_revoked_at=clock_timestamp() where id=n.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',n.id,'consent_withdrawn',case when n.status='approved' then 'Public story consent withdrawn; private recognition and reward history retained' else 'Nomination withdrawn before review' end);
end; $$;
create function public.community_my_kindness_nominations(p_limit int default 50) returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v jsonb;
begin
 if a is null then raise exception 'Authentication required'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into v from (
 select n.id,n.recognition_source as source,case when n.nominator_id=a then 'sent' else 'received' end as direction,
  case when n.status='awaiting_confirmation' and n.created_at<=now()-interval '14 days' then 'expired' else n.status end as status,
  n.kindness_category,coalesce(n.public_title,p.title,'Kindness nomination') as title,
  -- Original Sharing evidence stays Admin-only for the giver, as promised.
  case when n.nominator_id=a then n.story end as private_description,
  case when n.general_invite_id is not null then n.public_story end as public_story,
  (n.nominator_public_consent_at is not null and n.publicity_consent_at is not null and n.publicity_revoked_at is null) as public_consent,
  n.publicity_revoked_at,n.created_at,n.reviewed_at,
  coalesce(w.amount,0) as awarded_amount,
  n.evidence_verified
 from public.community_kindness_nominations n left join public.community_posts p on p.id=n.post_id left join public.community_rewards w on w.nomination_id=n.id
 where n.recognition_source in('sharing','general') and a in(n.nominator_id,n.nominee_id)
 order by n.created_at desc,n.id limit greatest(1,least(coalesce(p_limit,50),100))
 )x; return v;
end; $$;

create function public.community_list_kindness_stories(p_limit int default 30) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select coalesce(jsonb_agg(to_jsonb(x) order by x.published_on desc,x.id),'[]'::jsonb) from (
 select n.id,n.kindness_category,n.public_title as title,n.public_story as story,(n.reviewed_at at time zone 'Asia/Singapore')::date as published_on
 from public.community_kindness_nominations n
 where n.general_invite_id is not null and n.status='approved' and n.public_story is not null and n.nominator_public_consent_at is not null and n.publicity_consent_at is not null and n.publicity_revoked_at is null
 and public.community_pair_eligible(n.nominator_id,n.nominee_id)
 order by n.reviewed_at desc,n.id limit greatest(1,least(coalesce(p_limit,30),100))
)x; $$;

create function public.admin_community_list_general_kindness(p_limit int default 100) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict_of_interest then jsonb_build_object('id',x.id,'status',x.status,'created_at',x.created_at,'conflict_of_interest',true,'source','general') else to_jsonb(x) end order by case x.status when 'pending' then 0 else 1 end,x.created_at,x.id),'[]'::jsonb) into v from (
 select n.id,'general'::text as source,n.nominator_id,n.nominee_id,n.kindness_category,n.public_title as title,n.story,n.public_story,n.status,n.created_at,n.reviewed_at,n.reviewed_by,n.review_reason,n.evidence_verified,
 n.publicity_consent_at is not null and n.nominator_public_consent_at is not null and n.publicity_revoked_at is null as public_consent,n.publicity_revoked_at,
 public.community_pair_eligible(n.nominator_id,n.nominee_id) as pair_eligible,
 a in(n.nominator_id,n.nominee_id) as conflict_of_interest,exists(select 1 from public.community_rewards w where w.nomination_id=n.id) as reward_recorded
 from public.community_kindness_nominations n where n.general_invite_id is not null and n.status in('pending','approved','rejected','withdrawn') and n.nominee_confirmed_at is not null
 order by case n.status when 'pending' then 0 else 1 end,n.created_at,n.id limit greatest(1,least(coalesce(p_limit,100),100))
 )x; return v;
end; $$;
create function public.admin_community_review_general_kindness(p_nomination_id uuid,p_approve boolean,p_evidence_verified boolean,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); n public.community_kindness_nominations%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_approve is null or p_evidence_verified is null or (not p_approve and p_evidence_verified) or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into n from public.community_kindness_nominations where id=p_nomination_id and general_invite_id is not null for update;
 if not found or n.status<>'pending' or n.nominee_confirmed_at is null then raise exception 'Confirmed pending nomination required'; end if;
 if a in(n.nominator_id,n.nominee_id) then raise exception 'Independent Admin review required'; end if;
 if p_approve and not public.community_pair_eligible(n.nominator_id,n.nominee_id) then raise exception 'Resolve safety restrictions before recognition'; end if;
 update public.community_kindness_nominations set status=case when p_approve then 'approved' else 'rejected' end,reviewed_by=a,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason),evidence_verified=p_evidence_verified where id=n.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',n.id,case when p_approve then 'approved' else 'rejected' end,(case when p_evidence_verified then 'Evidence independently verified: ' else 'Recognition only; ' end)||btrim(p_reason));
 if p_approve then perform public.enqueue_click_connect_notification(n.nominee_id,'community.kindness_recognised',jsonb_build_object('nomination_id',n.id),'community:kindness_recognised:'||n.id); end if;
end; $$;

create function public.admin_community_hide_kindness_story(p_nomination_id uuid,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); n public.community_kindness_nominations%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Reason required'; end if;
 select * into n from public.community_kindness_nominations where id=p_nomination_id and general_invite_id is not null for update;
 if not found or n.status<>'approved' or n.publicity_consent_at is null then raise exception 'Published story unavailable';end if;
 if a in(n.nominator_id,n.nominee_id) then raise exception 'Independent Admin review required';end if;
 if n.publicity_revoked_at is not null then return; end if;
 update public.community_kindness_nominations set publicity_revoked_at=clock_timestamp() where id=n.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',n.id,'public_story_hidden',btrim(p_reason));
end; $$;

create function public.admin_community_award_general_kindness(p_nomination_id uuid,p_reason text) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); n public.community_kindness_nominations%rowtype; pol public.community_sharing_reward_policy%rowtype; w public.community_rewards%rowtype; tx uuid; start_at timestamptz; end_at timestamptz;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Award reason required'; end if;
 select * into pol from public.community_sharing_reward_policy where singleton for share;
 if not found or not pol.enabled or pol.reward_amount is null or pol.monthly_limit is null then raise exception 'Kindness rewards are not enabled'; end if;
 select * into n from public.community_kindness_nominations where id=p_nomination_id and general_invite_id is not null for update;
 if not found or n.status<>'approved' or n.nominee_confirmed_at is null or not n.evidence_verified or n.reviewed_by is null or n.reviewed_by in(n.nominator_id,n.nominee_id) then raise exception 'Independently verified recognition required'; end if;
 if a in(n.nominator_id,n.nominee_id) then raise exception 'Independent Admin approval required'; end if;
 select * into w from public.community_rewards where nomination_id=n.id;
 if found then return jsonb_build_object('awarded',true,'created',false,'amount',w.amount);end if;
 if not public.community_pair_eligible(n.nominator_id,n.nominee_id) then raise exception 'Resolve safety restrictions before award';end if;
 perform pg_advisory_xact_lock(hashtextextended(n.nominee_id::text,0));
 perform 1 from public.profiles where id=n.nominee_id for update;
 if not found then raise exception 'Member profile not found';end if;
 start_at:=date_trunc('month',now() at time zone 'Asia/Singapore') at time zone 'Asia/Singapore';
 end_at:=(start_at at time zone 'Asia/Singapore'+interval '1 month') at time zone 'Asia/Singapore';
 if (select count(*) from public.token_transactions where user_id=n.nominee_id and transaction_type in('sharing_kindness','community_kindness') and created_at>=start_at and created_at<end_at)>=pol.monthly_limit then raise exception 'Combined monthly kindness reward limit reached';end if;
 insert into public.token_transactions(user_id,amount,transaction_type,reference_id) values(n.nominee_id,pol.reward_amount,'community_kindness',n.id::text) returning id into tx;
 update public.profiles set tokens=coalesce(tokens,0)+pol.reward_amount,lifetime_tokens=coalesce(lifetime_tokens,0)+pol.reward_amount where id=n.nominee_id;
 insert into public.community_rewards(nomination_id,recipient_id,approved_by,amount,transaction_id) values(n.id,n.nominee_id,a,pol.reward_amount,tx);
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',n.id,'buddycoins_awarded',btrim(p_reason));
 perform public.enqueue_click_connect_notification(n.nominee_id,'community.buddycoins_awarded',jsonb_build_object('amount',pol.reward_amount,'nomination_id',n.id),'community:kindness_reward:'||n.id);
 return jsonb_build_object('awarded',true,'created',true,'amount',pol.reward_amount);
end; $$;

-- Prepare the in-app confirmation event, leaving delivery off with the existing Community launch switch.
insert into public.notification_event_types(event_key,module,description,channel_policy,delivery_class,is_enabled)
select 'community.kindness_confirmation_requested',module,'A member has nominated you for kindness recognition',channel_policy,delivery_class,false from public.notification_event_types where event_key='community.kindness_recognised' on conflict(event_key) do nothing;
insert into public.notification_templates(event_key,channel,locale,template_version,subject_template,body_template,is_active)
select 'community.kindness_confirmation_requested',channel,locale,template_version,'Kindness nomination','A MyBuddy member nominated you. Open Kindness Recognition to review or decline.',is_active from public.notification_templates where event_key='community.kindness_recognised' on conflict do nothing;
update public.notification_templates set body_template='Your contribution has been recognised by MyBuddy. Thank you for being kind.' where event_key='community.kindness_recognised' and channel='in_app';
CREATE OR REPLACE FUNCTION public.admin_community_award_sharing_kindness(p_nomination_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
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
 if (select count(*) from public.token_transactions where user_id=v_nom.nominee_id and transaction_type in ('sharing_kindness','community_kindness') and created_at>=v_month_start and created_at<v_month_end)>=v_policy.monthly_limit then raise exception 'Combined monthly kindness reward limit reached'; end if;
 -- Dedicated, evidence-bound route. Do not add an unrestricted sharing reward type to award_tokens().
 insert into public.token_transactions(user_id,amount,transaction_type,reference_id) values(v_nom.nominee_id,v_policy.reward_amount,'sharing_kindness',v_nom.id::text) returning id into v_tx;
 update public.profiles set tokens=coalesce(tokens,0)+v_policy.reward_amount,lifetime_tokens=coalesce(lifetime_tokens,0)+v_policy.reward_amount where id=v_nom.nominee_id;
 insert into public.community_rewards(nomination_id,recipient_id,approved_by,amount,transaction_id) values(v_nom.id,v_nom.nominee_id,v_actor,v_policy.reward_amount,v_tx);
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'kindness_nomination',v_nom.id,'buddycoins_awarded',btrim(p_reason));
 -- The existing shared notification event is enabled, but the award route remains disabled by policy until launch approval.
 perform public.enqueue_click_connect_notification(v_nom.nominee_id,'community.buddycoins_awarded',jsonb_build_object('amount',v_policy.reward_amount,'nomination_id',v_nom.id),'community:kindness_reward:'||v_nom.id);
 return jsonb_build_object('awarded',true,'created',true,'amount',v_policy.reward_amount);
end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_moderate_post(p_post_id uuid, p_approve boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_post public.community_posts%rowtype; v_status text; begin perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if; if p_approve is null or nullif(trim(p_reason),'') is null then raise exception 'Decision and reason required'; end if; select * into v_post from public.community_posts where id=p_post_id for update; if not found or v_post.status<>'pending' then raise exception 'Pending post not found'; end if; if v_post.category in ('adoption','rescue','welfare') then raise exception 'Use dedicated Adoption, Rescue & Welfare workflow'; end if; if v_post.category='kindness' then raise exception 'Use dedicated Kindness Recognition workflow'; end if; if v_post.category='pet_stories' then raise exception 'Use dedicated Pet Stories workflow'; end if; if v_post.category='guide_dogs' then raise exception 'Use dedicated Guide & Assistance Dogs story workflow'; end if; if v_post.author_id=auth.uid() and v_post.category<>'official' then raise exception 'Cannot moderate own member post'; end if; v_status:=case when p_approve then 'published' else 'rejected' end; update public.community_posts set status=v_status where id=p_post_id; insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(auth.uid(),'post',p_post_id,v_status,trim(p_reason)); end; $function$
;
CREATE OR REPLACE FUNCTION public.community_list_published_posts(p_limit integer DEFAULT 30)
 RETURNS TABLE(id uuid, category text, title text, body text, status text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ select p.id,p.category,p.title,p.body,p.status,p.created_at from public.community_posts p where p.category not in ('adoption','rescue','welfare','guide_dogs','pet_stories','kindness') and p.status in ('published','fulfilled') and (p.category<>'sharing' or (public.community_member_eligible(p.author_id) and (p.status='fulfilled' or (p.sharing_submitted_at is not null and p.sharing_expires_at>now())))) order by p.created_at desc,p.id limit greatest(1,least(coalesce(p_limit,30),100)); $function$
;
CREATE OR REPLACE FUNCTION public.community_submit_post(p_category text, p_title text, p_body text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_id uuid; begin perform public.assert_current_member_active(); if p_category in ('adoption','rescue','welfare') then raise exception 'Use dedicated Adoption, Rescue & Welfare workflow'; end if; if p_category='kindness' then raise exception 'Use dedicated Kindness Recognition workflow'; end if; if p_category='pet_stories' then raise exception 'Use dedicated Pet Stories workflow'; end if; if p_category='guide_dogs' then raise exception 'Use dedicated Guide & Assistance Dogs story workflow'; end if; if p_category='sharing' then raise exception 'Use dedicated sharing submission'; end if; if p_category='official' and not public.has_admin_role(array['super_admin']::text[]) then raise exception 'Not authorized'; end if; insert into public.community_posts(author_id,category,title,body) values(auth.uid(),p_category,trim(p_title),trim(p_body)) returning id into v_id; return v_id; end; $function$
;
revoke all on function public.community_list_kindness_stories(integer) from public,anon,authenticated,service_role;
grant execute on function public.community_list_kindness_stories(integer) to anon,authenticated;
revoke all on function public.community_create_kindness_invite(),public.community_my_kindness_invite(),public.community_revoke_kindness_invite(),public.community_nominate_kindness(uuid,text,text,text,text,boolean),public.community_confirm_kindness_nomination(uuid,boolean,boolean),public.community_withdraw_kindness_nomination(uuid),public.community_my_kindness_nominations(integer),public.admin_community_list_general_kindness(integer),public.admin_community_review_general_kindness(uuid,boolean,boolean,text),public.admin_community_hide_kindness_story(uuid,text),public.admin_community_award_general_kindness(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.community_create_kindness_invite(),public.community_my_kindness_invite(),public.community_revoke_kindness_invite(),public.community_nominate_kindness(uuid,text,text,text,text,boolean),public.community_confirm_kindness_nomination(uuid,boolean,boolean),public.community_withdraw_kindness_nomination(uuid),public.community_my_kindness_nominations(integer),public.admin_community_list_general_kindness(integer),public.admin_community_review_general_kindness(uuid,boolean,boolean,text),public.admin_community_hide_kindness_story(uuid,text),public.admin_community_award_general_kindness(uuid,text) to authenticated;

-- Safety report migration
create table public.community_kindness_story_reports(
 id uuid primary key default gen_random_uuid(), nomination_id uuid not null references public.community_kindness_nominations(id) on delete restrict,
 reporter_id uuid not null references public.profiles(id) on delete restrict,
 reason_code text not null check(reason_code in('privacy','misrepresentation','animal_welfare','harassment','commercial','other')),
 details text not null check(char_length(btrim(details)) between 1 and 2000),
 status text not null default 'pending' check(status in('pending','reviewing','resolved','dismissed')),
 resolved_by uuid references public.profiles(id),resolved_at timestamptz,resolution_note text,
 created_at timestamptz not null default clock_timestamp(),check(resolved_by is null or resolved_by<>reporter_id)
);
create unique index community_kindness_report_one_open on public.community_kindness_story_reports(nomination_id,reporter_id) where status in('pending','reviewing');
create index community_kindness_report_queue_idx on public.community_kindness_story_reports(status,created_at);
alter table public.community_kindness_story_reports enable row level security;
revoke all on public.community_kindness_story_reports from public,anon,authenticated;
grant select on public.community_kindness_story_reports to service_role;

create function public.community_report_kindness_story(p_nomination_id uuid,p_reason_code text,p_details text) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); n public.community_kindness_nominations%rowtype; rid uuid;
begin perform public.assert_current_member_active();
 if p_reason_code is null or p_reason_code not in('privacy','misrepresentation','animal_welfare','harassment','commercial','other') or p_details is null or char_length(btrim(p_details)) not between 1 and 2000 then raise exception 'Choose a reason and describe the concern'; end if;
 select * into n from public.community_kindness_nominations where id=p_nomination_id and general_invite_id is not null and status='approved' and public_story is not null and nominator_public_consent_at is not null and publicity_consent_at is not null for update;
 if not found or a in(n.nominator_id,n.nominee_id) then raise exception 'Story report unavailable; participants may withdraw consent';end if;
 insert into public.community_kindness_story_reports(nomination_id,reporter_id,reason_code,details) values(n.id,a,p_reason_code,btrim(p_details)) on conflict(nomination_id,reporter_id) where status in('pending','reviewing') do nothing returning id into rid;
 if rid is null then select id into rid from public.community_kindness_story_reports where nomination_id=n.id and reporter_id=a and status in('pending','reviewing'); end if;
 return rid;
end; $$;
create function public.admin_community_list_kindness_reports(p_limit int default 100) returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v jsonb;
begin perform public.assert_current_member_active();if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised';end if;
 select coalesce(jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'conflict',true) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,x.created_at),'[]'::jsonb) into v from (
 select r.id,r.nomination_id,r.reason_code,r.details,r.status,r.created_at,r.resolution_note,n.public_title as title,n.public_story,n.publicity_revoked_at,(a in(r.reporter_id,n.nominator_id,n.nominee_id)) as conflict
 from public.community_kindness_story_reports r join public.community_kindness_nominations n on n.id=r.nomination_id order by case r.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,r.created_at limit greatest(1,least(coalesce(p_limit,100),100))
 )x;return v;
end; $$;
create function public.admin_community_resolve_kindness_report(p_report_id uuid,p_status text,p_reason text,p_hide boolean default false) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); r public.community_kindness_story_reports%rowtype; n public.community_kindness_nominations%rowtype;
begin perform public.assert_current_member_active();if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised';end if;
 if p_status is null or p_status not in('reviewing','resolved','dismissed') or p_hide is null or (p_hide and p_status<>'resolved') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required';end if;
 select * into r from public.community_kindness_story_reports where id=p_report_id;
 if not found then raise exception 'Report unavailable';end if;
 select * into n from public.community_kindness_nominations where id=r.nomination_id for update;
 select * into r from public.community_kindness_story_reports where id=p_report_id for update;
 if r.status not in('pending','reviewing') or a in(r.reporter_id,n.nominator_id,n.nominee_id) then raise exception 'Independent Admin review required';end if;
 if p_hide then
  update public.community_kindness_nominations set publicity_revoked_at=coalesce(publicity_revoked_at,clock_timestamp()) where id=n.id;
  insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',n.id,'public_story_hidden',btrim(p_reason));
 end if;
 update public.community_kindness_story_reports set status=p_status,resolution_note=btrim(p_reason),resolved_by=case when p_status in('resolved','dismissed') then a end,resolved_at=case when p_status in('resolved','dismissed') then clock_timestamp() end where id=r.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_story_report',r.id,p_status,btrim(p_reason));
end; $$;
create or replace function public.admin_community_list_general_kindness(p_limit int default 100) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict_of_interest then jsonb_build_object('id',x.id,'status',x.status,'created_at',x.created_at,'conflict_of_interest',true,'source','general') else to_jsonb(x) end order by case x.status when 'pending' then 0 else 1 end,x.created_at,x.id),'[]'::jsonb) into v from (
 select n.id,'general'::text as source,n.nominator_id,n.nominee_id,n.kindness_category,n.public_title as title,n.story,n.public_story,n.status,n.created_at,n.reviewed_at,n.reviewed_by,n.review_reason,n.evidence_verified,
 n.publicity_consent_at is not null and n.nominator_public_consent_at is not null and n.publicity_revoked_at is null as public_consent,n.publicity_revoked_at,
 public.community_pair_eligible(n.nominator_id,n.nominee_id) as pair_eligible,
 (a in(n.nominator_id,n.nominee_id) or exists(select 1 from public.community_kindness_story_reports r where r.nomination_id=n.id and r.reporter_id=a and r.status in('pending','reviewing'))) as conflict_of_interest,exists(select 1 from public.community_kindness_story_reports r where r.nomination_id=n.id and r.status in('pending','reviewing')) as open_safety_report,(select count(*) from public.community_kindness_nominations k where k.id<>n.id and ((k.nominator_id=n.nominator_id and k.nominee_id=n.nominee_id) or (k.nominator_id=n.nominee_id and k.nominee_id=n.nominator_id)) and k.created_at>=now()-interval '30 days') as recent_pair_nominations,exists(select 1 from public.community_rewards w where w.nomination_id=n.id) as reward_recorded
 from public.community_kindness_nominations n where n.general_invite_id is not null and n.status in('pending','approved','rejected','withdrawn') and n.nominee_confirmed_at is not null
 order by case n.status when 'pending' then 0 else 1 end,n.created_at,n.id limit greatest(1,least(coalesce(p_limit,100),100))
 )x; return v;
end; $$;
create or replace function public.admin_community_award_general_kindness(p_nomination_id uuid,p_reason text) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); n public.community_kindness_nominations%rowtype; pol public.community_sharing_reward_policy%rowtype; w public.community_rewards%rowtype; tx uuid; start_at timestamptz; end_at timestamptz;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Award reason required'; end if;
 select * into pol from public.community_sharing_reward_policy where singleton for share;
 if not found or not pol.enabled or pol.reward_amount is null or pol.monthly_limit is null then raise exception 'Kindness rewards are not enabled'; end if;
 select * into n from public.community_kindness_nominations where id=p_nomination_id and general_invite_id is not null for update;
 if not found or n.status<>'approved' or n.nominee_confirmed_at is null or not n.evidence_verified or n.reviewed_by is null or n.reviewed_by in(n.nominator_id,n.nominee_id) then raise exception 'Independently verified recognition required'; end if;
 if a in(n.nominator_id,n.nominee_id) then raise exception 'Independent Admin approval required'; end if;
 select * into w from public.community_rewards where nomination_id=n.id;
 if found then return jsonb_build_object('awarded',true,'created',false,'amount',w.amount);end if;
 if not public.community_pair_eligible(n.nominator_id,n.nominee_id) or exists(select 1 from public.community_kindness_story_reports r where r.nomination_id=n.id and r.status in('pending','reviewing')) then raise exception 'Resolve safety restrictions before award';end if;
 perform pg_advisory_xact_lock(hashtextextended(n.nominee_id::text,0));
 perform 1 from public.profiles where id=n.nominee_id for update;
 if not found then raise exception 'Member profile not found';end if;
 start_at:=date_trunc('month',now() at time zone 'Asia/Singapore') at time zone 'Asia/Singapore';
 end_at:=(start_at at time zone 'Asia/Singapore'+interval '1 month') at time zone 'Asia/Singapore';
 if (select count(*) from public.token_transactions where user_id=n.nominee_id and transaction_type in('sharing_kindness','community_kindness') and created_at>=start_at and created_at<end_at)>=pol.monthly_limit then raise exception 'Combined monthly kindness reward limit reached';end if;
 insert into public.token_transactions(user_id,amount,transaction_type,reference_id) values(n.nominee_id,pol.reward_amount,'community_kindness',n.id::text) returning id into tx;
 update public.profiles set tokens=coalesce(tokens,0)+pol.reward_amount,lifetime_tokens=coalesce(lifetime_tokens,0)+pol.reward_amount where id=n.nominee_id;
 insert into public.community_rewards(nomination_id,recipient_id,approved_by,amount,transaction_id) values(n.id,n.nominee_id,a,pol.reward_amount,tx);
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',n.id,'buddycoins_awarded',btrim(p_reason));
 perform public.enqueue_click_connect_notification(n.nominee_id,'community.buddycoins_awarded',jsonb_build_object('amount',pol.reward_amount,'nomination_id',n.id),'community:kindness_reward:'||n.id);
 return jsonb_build_object('awarded',true,'created',true,'amount',pol.reward_amount);
end; $$;
create or replace function public.admin_community_hide_kindness_story(p_nomination_id uuid,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); n public.community_kindness_nominations%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Reason required'; end if;
 select * into n from public.community_kindness_nominations where id=p_nomination_id and general_invite_id is not null for update;
 if not found or n.status<>'approved' or n.publicity_consent_at is null then raise exception 'Published story unavailable';end if;
 if a in(n.nominator_id,n.nominee_id) or exists(select 1 from public.community_kindness_story_reports r where r.nomination_id=n.id and r.reporter_id=a and r.status in('pending','reviewing')) then raise exception 'Independent Admin review required';end if;
 if n.publicity_revoked_at is not null then return; end if;
 update public.community_kindness_nominations set publicity_revoked_at=clock_timestamp() where id=n.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'kindness_nomination',n.id,'public_story_hidden',btrim(p_reason));
end; $$;
revoke all on function public.community_report_kindness_story(uuid,text,text),public.admin_community_list_kindness_reports(integer),public.admin_community_resolve_kindness_report(uuid,text,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.community_report_kindness_story(uuid,text,text),public.admin_community_list_kindness_reports(integer),public.admin_community_resolve_kindness_report(uuid,text,text,boolean) to authenticated;

-- Sharing duplicate warning
CREATE OR REPLACE FUNCTION public.admin_community_list_sharing_nominations(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_result jsonb;
begin
 perform public.assert_current_member_active();
 if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict_of_interest then jsonb_build_object('id',x.id,'status',x.status,'created_at',x.created_at,'conflict_of_interest',true) else to_jsonb(x) end order by case x.status when 'pending' then 0 else 1 end,x.created_at,x.id),'[]'::jsonb) into v_result from (
 select n.id,n.post_id,n.sharing_response_id,n.nominator_id,n.nominee_id,n.story,n.status,n.created_at,n.reviewed_at,n.reviewed_by,n.review_reason,p.title,
 v_actor in (n.nominator_id,n.nominee_id) as conflict_of_interest,
 exists(select 1 from public.community_reports r where r.post_id=n.post_id and (r.response_id is null or r.response_id=n.sharing_response_id) and r.status in ('pending','reviewing')) as open_safety_report,
 exists(select 1 from public.community_rewards w where w.nomination_id=n.id) as reward_recorded,
 (select count(*) from public.community_kindness_nominations k where k.id<>n.id and ((k.nominator_id=n.nominator_id and k.nominee_id=n.nominee_id) or (k.nominator_id=n.nominee_id and k.nominee_id=n.nominator_id)) and k.created_at>=now()-interval '30 days') as recent_pair_nominations
 from public.community_kindness_nominations n join public.community_posts p on p.id=n.post_id where n.sharing_response_id is not null and p.category='sharing'
 order by case n.status when 'pending' then 0 else 1 end,n.created_at,n.id limit greatest(1,least(coalesce(p_limit,50),100))
 ) x;
 return v_result;
end; $function$
;
