-- Development record: already applied to Supabase 20 December 2026 SGT. Do not rerun archive as installer.

create table public.community_guide_resources(
 id uuid primary key default gen_random_uuid(),
 slug text not null unique,
 resource_group text not null check(resource_group in ('understand','access','support','get_involved')),
 title text not null check(char_length(title) between 1 and 160),
 publisher text not null check(char_length(publisher) between 1 and 160),
 summary text not null check(char_length(summary) between 1 and 1000),
 scope text not null check(scope in ('guide_dogs','assistance_dogs','vision_support','general')),
 source_url text not null check(source_url like 'https://%'),
 checked_on date not null,
 active boolean not null default true,
 sort_order integer not null default 0,
 created_at timestamptz not null default now()
);
create table public.community_guide_stories(
 id uuid primary key default gen_random_uuid(),
 author_id uuid not null references public.profiles(id) on delete restrict,
 dog_type text not null check(dog_type in ('guide_dog','assistance_dog','general')),
 topic text not null check(topic in ('lived_experience','everyday_inclusion','accessibility_idea','volunteer_reflection')),
 title text not null check(char_length(btrim(title)) between 1 and 120),
 body text not null check(char_length(btrim(body)) between 1 and 3000),
 permission_confirmed boolean not null check(permission_confirmed),
 privacy_confirmed boolean not null check(privacy_confirmed),
 consent_version integer not null check(consent_version=1),
 consent_at timestamptz not null default clock_timestamp(),
 consent_revoked_at timestamptz,
 status text not null default 'pending' check(status in ('pending','published','changes_requested','rejected','withdrawn')),
 reviewed_by uuid references public.profiles(id),
 reviewed_at timestamptz,
 review_reason text,
 published_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(reviewed_by is null or reviewed_by<>author_id),
 check(status<>'published' or (consent_revoked_at is null and reviewed_by is not null and reviewed_at is not null and published_at is not null))
);
create index community_guide_stories_public_idx on public.community_guide_stories(status,published_at desc);
create index community_guide_stories_author_idx on public.community_guide_stories(author_id,created_at desc);
create table public.community_guide_story_reports(
 id uuid primary key default gen_random_uuid(),
 story_id uuid not null references public.community_guide_stories(id) on delete restrict,
 reporter_id uuid not null references public.profiles(id) on delete restrict,
 reason_code text not null check(reason_code in ('privacy','harassment','inaccurate_guidance','commercial','other')),
 details text not null check(char_length(btrim(details)) between 1 and 2000),
 status text not null default 'pending' check(status in ('pending','reviewing','resolved','dismissed')),
 resolved_by uuid references public.profiles(id),
 resolved_at timestamptz,
 resolution_note text,
 created_at timestamptz not null default now(),
 check(resolved_by is null or resolved_by<>reporter_id)
);
create unique index community_guide_story_report_open_unique on public.community_guide_story_reports(story_id,reporter_id) where status in ('pending','reviewing');
create index community_guide_story_reports_status on public.community_guide_story_reports(status,created_at);
alter table public.community_guide_resources enable row level security;
alter table public.community_guide_stories enable row level security;
alter table public.community_guide_story_reports enable row level security;
revoke all on public.community_guide_resources,public.community_guide_stories,public.community_guide_story_reports from public,anon,authenticated;
grant select on public.community_guide_resources,public.community_guide_stories,public.community_guide_story_reports to service_role;

insert into public.community_guide_resources(slug,resource_group,title,publisher,summary,scope,source_url,checked_on,sort_order) values
('gds-programme','understand','What guide dogs do','Guide Dogs Singapore','Learn how guide dogs and their handlers work together, and what the guide dog programme offers.','guide_dogs','https://guidedogs.org.sg/guide-dogs/guide-dog-programme/','2026-12-20',10),
('gds-public','understand','Everyday etiquette and inclusion','Guide Dogs Singapore','Guidance for speaking with and offering assistance to people with vision loss, respecting working dogs, and welcoming teams in workplaces.','guide_dogs','https://guidedogs.org.sg/resources/for-public/','2026-12-20',20),
('gds-faq','understand','Guide dog frequently asked questions','Guide Dogs Singapore','Read about guide dog care, training, rest, appropriate public behaviour and common questions.','guide_dogs','https://guidedogs.org.sg/resources/frequently-asked-questions/','2026-12-20',30),
('gds-laws','access','Guide dog access in Singapore','Guide Dogs Singapore','Read the organisation’s guide to access rules and relevant legislation; check context-specific restrictions.','guide_dogs','https://guidedogs.org.sg/guide-dogs/guide-dog-laws/','2026-12-20',10),
('sfa-food','access','Guide dogs and food retail establishments','SFA / MSF / SG Enable','Official joint circular explains the circumstances and conditions for guide dog access to licensed food retail premises.','guide_dogs','https://www.sfa.gov.sg/docs/default-source/food-retail/joint-circular-on-permitting-guide-dogs-into-food-establishments.pdf','2026-12-20',20),
('mot-transport','access','Guide dogs on public transport','Ministry of Transport','Official parliamentary reply distinguishes trained guide dogs from ordinary pets on public transport.','guide_dogs','https://www.mot.gov.sg/news-resources/newsroom/written-reply-to-parliamentary-question-on-pilot-study-on-allowing-pets-on-public-transport/','2026-12-20',30),
('muis-guide','access','Advisory on guide dogs','MUIS','Religious guidance from the Office of the Mufti on interaction with guide dogs.','guide_dogs','https://www.muis.gov.sg/resources/khutbah-and-religious-advice/irsyad/advisory-on-guide-dogs-english/','2026-12-20',40),
('muis-assistance','access','Advisory on assistance dogs','MUIS','Read the separate religious advisory concerning guide and assistance dogs. This is not a general legal access guarantee.','assistance_dogs','https://www.muis.gov.sg/resources/khutbah-and-religious-advice/irsyad/advisory-on-assistance-dogs--english/','2026-12-20',50),
('gds-apply','support','Apply for a guide dog','Guide Dogs Singapore','Refer directly to the organisation for its application information and suitability assessment.','guide_dogs','https://guidedogs.org.sg/guide-dogs/guide-dog-programme/apply-to-be-a-guide-dog-user/','2026-12-20',10),
('gds-vision','support','Resources for people with vision loss','Guide Dogs Singapore','Find guide dog, mobility and independent-living resources for people with vision loss.','vision_support','https://guidedogs.org.sg/resources/for-people-with-vision-loss/','2026-12-20',20),
('savh-support','support','Vision support services','Singapore Association of the Visually Handicapped','Explore rehabilitation, training, accessibility and other support through the organisation’s own website.','vision_support','https://savh.org.sg/','2026-12-20',30),
('gds-volunteer','get_involved','Volunteer with Guide Dogs Singapore','Guide Dogs Singapore','Explore current outreach, administrative and other volunteer opportunities directly with the organisation.','guide_dogs','https://guidedogs.org.sg/get-involved/volunteer/','2026-12-20',10),
('gds-involved','get_involved','Other ways to support guide dogs','Guide Dogs Singapore','Find the organisation’s current ways to help, including awareness and volunteering.','guide_dogs','https://guidedogs.org.sg/get-involved/','2026-12-20',20);

create or replace function public.community_list_guide_resources(p_group text default null) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select coalesce(jsonb_agg(jsonb_build_object('id',r.id,'resource_group',r.resource_group,'title',r.title,'publisher',r.publisher,'summary',r.summary,'scope',r.scope,'source_url',r.source_url,'checked_on',r.checked_on) order by r.resource_group,r.sort_order,r.id),'[]'::jsonb) from public.community_guide_resources r where r.active and (p_group is null or r.resource_group=p_group);
$$;

create or replace function public.community_list_guide_stories(p_topic text default null,p_limit integer default 30) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select coalesce(jsonb_agg(to_jsonb(x) order by x.published_on desc,x.id),'[]'::jsonb) from (
 select s.id,s.dog_type,s.topic,s.title,s.body,(s.published_at at time zone 'Asia/Singapore')::date as published_on
 from public.community_guide_stories s where s.status='published' and s.consent_revoked_at is null and public.community_member_eligible(s.author_id) and (p_topic is null or s.topic=p_topic)
 order by s.published_at desc,s.id limit greatest(1,least(coalesce(p_limit,30),100))
)x;
$$;

create or replace function public.community_save_guide_story(p_story_id uuid,p_dog_type text,p_topic text,p_title text,p_body text,p_permission_confirmed boolean,p_privacy_confirmed boolean,p_consent_version integer) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_story public.community_guide_stories%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_dog_type is null or p_dog_type not in ('guide_dog','assistance_dog','general') or p_topic is null or p_topic not in ('lived_experience','everyday_inclusion','accessibility_idea','volunteer_reflection') or p_title is null or char_length(btrim(p_title)) not between 1 and 120 or p_body is null or char_length(btrim(p_body)) not between 1 and 3000 then raise exception 'Choose a topic and enter your story (title up to 120, story up to 3000 characters)'; end if;
 if p_permission_confirmed is distinct from true or p_privacy_confirmed is distinct from true or p_consent_version is distinct from 1 then raise exception 'Permission, privacy and voluntary publication consent are required'; end if;
 if p_story_id is null then
  -- Avoid duplicate open submissions and reduce the review burden. Not a reward limit.
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('guide-story:'||v_actor::text,0));
  if (select count(*) from public.community_guide_stories where author_id=v_actor and status in ('pending','changes_requested'))>=3 then raise exception 'Please complete or withdraw your existing pending stories first'; end if;
  insert into public.community_guide_stories(author_id,dog_type,topic,title,body,permission_confirmed,privacy_confirmed,consent_version) values(v_actor,p_dog_type,p_topic,btrim(p_title),btrim(p_body),true,true,1) returning id into v_id;
 else
  select * into v_story from public.community_guide_stories where id=p_story_id for update;
  if not found or v_story.author_id<>v_actor or v_story.status not in ('pending','changes_requested','published') or v_story.consent_revoked_at is not null then raise exception 'Story unavailable for revision'; end if;
  update public.community_guide_stories set dog_type=p_dog_type,topic=p_topic,title=btrim(p_title),body=btrim(p_body),permission_confirmed=true,privacy_confirmed=true,consent_version=1,consent_at=clock_timestamp(),status='pending',reviewed_by=null,reviewed_at=null,review_reason=null,updated_at=clock_timestamp() where id=p_story_id;
  v_id:=p_story_id;
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'guide_story',v_id,'submitted','Voluntary public text consent version 1; submitted for independent review');
 return v_id;
end; $$;

create or replace function public.community_my_guide_stories(p_limit integer default 50) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 if v_actor is null then raise exception 'Authentication required'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into v_out from (
 select s.id,s.dog_type,s.topic,s.title,s.body,s.status,s.review_reason,s.created_at,s.published_at,s.consent_revoked_at from public.community_guide_stories s where s.author_id=v_actor order by s.created_at desc,s.id limit greatest(1,least(coalesce(p_limit,50),100))
 )x;
 return v_out;
end; $$;

create or replace function public.community_withdraw_guide_story(p_story_id uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_story public.community_guide_stories%rowtype;
begin
 -- Consent may be withdrawn even if an otherwise read-only account is suspended.
 if v_actor is null then raise exception 'Authentication required'; end if;
 select * into v_story from public.community_guide_stories where id=p_story_id for update;
 if not found or v_story.author_id<>v_actor then raise exception 'Story unavailable'; end if;
 if v_story.consent_revoked_at is not null then return; end if;
 update public.community_guide_stories set status='withdrawn',consent_revoked_at=clock_timestamp(),updated_at=clock_timestamp() where id=p_story_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'guide_story',p_story_id,'consent_withdrawn','Author withdrew publication consent');
end; $$;

create or replace function public.admin_community_list_guide_stories(p_limit integer default 100) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'conflict',true,'created_at',x.created_at) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'changes_requested' then 1 else 2 end,x.created_at desc),'[]'::jsonb) into v_out from (
 select s.id,s.author_id,s.dog_type,s.topic,s.title,s.body,s.status,s.consent_version,s.consent_at,s.consent_revoked_at,s.review_reason,s.created_at,s.updated_at,s.author_id=v_actor as conflict,
 exists(select 1 from public.community_guide_story_reports r where r.story_id=s.id and r.status in ('pending','reviewing')) as open_report
 from public.community_guide_stories s order by case s.status when 'pending' then 0 when 'changes_requested' then 1 else 2 end,s.created_at desc limit greatest(1,least(coalesce(p_limit,100),100))
 )x;
 return v_out;
end; $$;

create or replace function public.admin_community_review_guide_story(p_story_id uuid,p_decision text,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_story public.community_guide_stories%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_decision is null or p_decision not in ('published','changes_requested','rejected','withdrawn') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_story from public.community_guide_stories where id=p_story_id for update;
 if not found or v_actor=v_story.author_id then raise exception 'Independent Admin review required'; end if;
 if not ((v_story.status='pending' and p_decision in ('published','changes_requested','rejected','withdrawn')) or (v_story.status='published' and p_decision in ('changes_requested','withdrawn')) or (v_story.status='changes_requested' and p_decision='withdrawn')) then raise exception 'Story review unavailable'; end if;
 if p_decision='published' and (v_story.consent_revoked_at is not null or not v_story.permission_confirmed or not v_story.privacy_confirmed or not public.community_member_eligible(v_story.author_id) or exists(select 1 from public.community_guide_story_reports r where r.story_id=v_story.id and r.status in ('pending','reviewing'))) then raise exception 'Consent, account eligibility and safety review required'; end if;
 update public.community_guide_stories set status=p_decision,reviewed_by=v_actor,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason),published_at=case when p_decision='published' then clock_timestamp() else published_at end,updated_at=clock_timestamp() where id=p_story_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'guide_story',p_story_id,p_decision,btrim(p_reason));
end; $$;

create or replace function public.community_report_guide_story(p_story_id uuid,p_reason_code text,p_details text) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_story public.community_guide_stories%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_reason_code is null or p_reason_code not in ('privacy','harassment','inaccurate_guidance','commercial','other') or p_details is null or char_length(btrim(p_details)) not between 1 and 2000 then raise exception 'Choose a reason and describe the concern'; end if;
 select * into v_story from public.community_guide_stories where id=p_story_id for update;
 if not found or v_story.published_at is null or v_story.author_id=v_actor then raise exception 'Story report unavailable'; end if;
 insert into public.community_guide_story_reports(story_id,reporter_id,reason_code,details) values(p_story_id,v_actor,p_reason_code,btrim(p_details)) on conflict(story_id,reporter_id) where status in ('pending','reviewing') do nothing returning id into v_id;
 if v_id is null then select id into v_id from public.community_guide_story_reports where story_id=p_story_id and reporter_id=v_actor and status in ('pending','reviewing'); end if;
 return v_id;
end; $$;

create or replace function public.admin_community_list_guide_story_reports(p_limit integer default 100) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'conflict',true) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,x.created_at desc),'[]'::jsonb) into v_out from (
 select r.id,r.story_id,r.reporter_id,r.reason_code,r.details,r.status,r.resolution_note,r.created_at,s.title,s.body,s.status as story_status,(r.reporter_id=v_actor or s.author_id=v_actor) as conflict
 from public.community_guide_story_reports r join public.community_guide_stories s on s.id=r.story_id order by case r.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,r.created_at desc limit greatest(1,least(coalesce(p_limit,100),100)))x;
 return v_out;
end; $$;

create or replace function public.admin_community_resolve_guide_story_report(p_report_id uuid,p_status text,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_r public.community_guide_story_reports%rowtype; v_author uuid;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_status is null or p_status not in ('reviewing','resolved','dismissed') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_r from public.community_guide_story_reports where id=p_report_id for update;
 if not found or v_r.status not in ('pending','reviewing') then raise exception 'Open report unavailable'; end if;
 select author_id into v_author from public.community_guide_stories where id=v_r.story_id;
 if v_actor=v_r.reporter_id or v_actor=v_author then raise exception 'Independent Admin review required'; end if;
 update public.community_guide_story_reports set status=p_status,resolved_by=case when p_status in ('resolved','dismissed') then v_actor end,resolved_at=case when p_status in ('resolved','dismissed') then clock_timestamp() end,resolution_note=btrim(p_reason) where id=p_report_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'guide_story_report',p_report_id,p_status,btrim(p_reason));
end; $$;

create or replace function public.admin_community_list_guide_resources() returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'title',r.title,'publisher',r.publisher,'source_url',r.source_url,'checked_on',r.checked_on,'active',r.active) order by r.resource_group,r.sort_order,r.id) from public.community_guide_resources r),'[]'::jsonb);
end; $$;
create or replace function public.admin_community_set_guide_resource_active(p_id uuid,p_active boolean,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid();
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_active is null or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 update public.community_guide_resources set active=p_active,checked_on=case when p_active then (clock_timestamp() at time zone 'Asia/Singapore')::date else checked_on end where id=p_id;
 if not found then raise exception 'Resource unavailable'; end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'guide_resource',p_id,case when p_active then 'confirmed' else 'hidden' end,btrim(p_reason));
end; $$;

revoke all on function public.community_list_guide_resources(text),public.community_list_guide_stories(text,integer) from public;
grant execute on function public.community_list_guide_resources(text),public.community_list_guide_stories(text,integer) to anon,authenticated;
revoke all on function public.community_save_guide_story(uuid,text,text,text,text,boolean,boolean,integer),public.community_my_guide_stories(integer),public.community_withdraw_guide_story(uuid),public.admin_community_list_guide_stories(integer),public.admin_community_review_guide_story(uuid,text,text),public.community_report_guide_story(uuid,text,text),public.admin_community_list_guide_story_reports(integer),public.admin_community_resolve_guide_story_report(uuid,text,text),public.admin_community_list_guide_resources(),public.admin_community_set_guide_resource_active(uuid,boolean,text) from public,anon;
grant execute on function public.community_save_guide_story(uuid,text,text,text,text,boolean,boolean,integer),public.community_my_guide_stories(integer),public.community_withdraw_guide_story(uuid),public.admin_community_list_guide_stories(integer),public.admin_community_review_guide_story(uuid,text,text),public.community_report_guide_story(uuid,text,text),public.admin_community_list_guide_story_reports(integer),public.admin_community_resolve_guide_story_report(uuid,text,text),public.admin_community_list_guide_resources(),public.admin_community_set_guide_resource_active(uuid,boolean,text) to authenticated;

CREATE OR REPLACE FUNCTION public.community_submit_post(p_category text, p_title text, p_body text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_id uuid; begin perform public.assert_current_member_active(); if p_category in ('adoption','rescue','welfare') then raise exception 'Use dedicated Adoption, Rescue & Welfare workflow'; end if; if p_category='guide_dogs' then raise exception 'Use dedicated Guide & Assistance Dogs story workflow'; end if; if p_category='sharing' then raise exception 'Use dedicated sharing submission'; end if; if p_category='official' and not public.has_admin_role(array['super_admin']::text[]) then raise exception 'Not authorized'; end if; insert into public.community_posts(author_id,category,title,body) values(auth.uid(),p_category,trim(p_title),trim(p_body)) returning id into v_id; return v_id; end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_moderate_post(p_post_id uuid, p_approve boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_post public.community_posts%rowtype; v_status text; begin perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if; if p_approve is null or nullif(trim(p_reason),'') is null then raise exception 'Decision and reason required'; end if; select * into v_post from public.community_posts where id=p_post_id for update; if not found or v_post.status<>'pending' then raise exception 'Pending post not found'; end if; if v_post.category in ('adoption','rescue','welfare') then raise exception 'Use dedicated Adoption, Rescue & Welfare workflow'; end if; if v_post.category='guide_dogs' then raise exception 'Use dedicated Guide & Assistance Dogs story workflow'; end if; if v_post.author_id=auth.uid() and v_post.category<>'official' then raise exception 'Cannot moderate own member post'; end if; v_status:=case when p_approve then 'published' else 'rejected' end; update public.community_posts set status=v_status where id=p_post_id; insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(auth.uid(),'post',p_post_id,v_status,trim(p_reason)); end; $function$
;
CREATE OR REPLACE FUNCTION public.community_list_published_posts(p_limit integer DEFAULT 30)
 RETURNS TABLE(id uuid, category text, title text, body text, status text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ select p.id,p.category,p.title,p.body,p.status,p.created_at from public.community_posts p where p.category not in ('adoption','rescue','welfare','guide_dogs') and p.status in ('published','fulfilled') and (p.category<>'sharing' or (public.community_member_eligible(p.author_id) and (p.status='fulfilled' or (p.sharing_submitted_at is not null and p.sharing_expires_at>now())))) order by p.created_at desc,p.id limit greatest(1,least(coalesce(p_limit,30),100)); $function$
;


-- Next applied migration


alter table public.community_guide_stories add column revision integer not null default 1 check(revision>0);
create table public.community_guide_story_published_versions(
 story_id uuid not null references public.community_guide_stories(id) on delete restrict,
 revision integer not null check(revision>0),
 title text not null,
 body text not null,
 dog_type text not null,
 topic text not null,
 published_at timestamptz not null,
 primary key(story_id,revision)
);
alter table public.community_guide_story_published_versions enable row level security;
revoke all on public.community_guide_story_published_versions from public,anon,authenticated;
grant select on public.community_guide_story_published_versions to service_role;
alter table public.community_guide_story_reports add column reported_revision integer not null;
alter table public.community_guide_story_reports add constraint community_guide_report_published_revision_fk foreign key(story_id,reported_revision) references public.community_guide_story_published_versions(story_id,revision);
drop index public.community_guide_story_report_open_unique;
create unique index community_guide_story_report_open_unique on public.community_guide_story_reports(story_id,reported_revision,reporter_id) where status in ('pending','reviewing');

CREATE OR REPLACE FUNCTION public.community_save_guide_story(p_story_id uuid, p_dog_type text, p_topic text, p_title text, p_body text, p_permission_confirmed boolean, p_privacy_confirmed boolean, p_consent_version integer)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_story public.community_guide_stories%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_dog_type is null or p_dog_type not in ('guide_dog','assistance_dog','general') or p_topic is null or p_topic not in ('lived_experience','everyday_inclusion','accessibility_idea','volunteer_reflection') or p_title is null or char_length(btrim(p_title)) not between 1 and 120 or p_body is null or char_length(btrim(p_body)) not between 1 and 3000 then raise exception 'Choose a topic and enter your story (title up to 120, story up to 3000 characters)'; end if;
 if p_permission_confirmed is distinct from true or p_privacy_confirmed is distinct from true or p_consent_version is distinct from 1 then raise exception 'Permission, privacy and voluntary publication consent are required'; end if;
 perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('guide-story:'||v_actor::text,0));
 if p_story_id is null then
  if (select count(*) from public.community_guide_stories where author_id=v_actor and status in ('pending','changes_requested'))>=3 then raise exception 'Please complete or withdraw your existing pending stories first'; end if;
  insert into public.community_guide_stories(author_id,dog_type,topic,title,body,permission_confirmed,privacy_confirmed,consent_version) values(v_actor,p_dog_type,p_topic,btrim(p_title),btrim(p_body),true,true,1) returning id into v_id;
 else
  select * into v_story from public.community_guide_stories where id=p_story_id for update;
  if not found or v_story.author_id<>v_actor or v_story.status not in ('pending','changes_requested','published') or v_story.consent_revoked_at is not null then raise exception 'Story unavailable for revision'; end if;
  if v_story.status='published' and (select count(*) from public.community_guide_stories where author_id=v_actor and status in ('pending','changes_requested'))>=3 then raise exception 'Please complete or withdraw your existing pending stories first'; end if;
  update public.community_guide_stories set revision=revision+1,dog_type=p_dog_type,topic=p_topic,title=btrim(p_title),body=btrim(p_body),permission_confirmed=true,privacy_confirmed=true,consent_version=1,consent_at=clock_timestamp(),status='pending',reviewed_by=null,reviewed_at=null,review_reason=null,updated_at=clock_timestamp() where id=p_story_id;
  v_id:=p_story_id;
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'guide_story',v_id,'submitted','Voluntary public text consent version 1; submitted for independent review');
 return v_id;
end; $function$
;
CREATE OR REPLACE FUNCTION public.community_list_guide_stories(p_topic text DEFAULT NULL::text, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
select coalesce(jsonb_agg(to_jsonb(x) order by x.published_on desc,x.id),'[]'::jsonb) from (
 select s.id,s.revision,s.dog_type,s.topic,s.title,s.body,(s.published_at at time zone 'Asia/Singapore')::date as published_on
 from public.community_guide_stories s where s.status='published' and s.consent_revoked_at is null and public.community_member_eligible(s.author_id) and (p_topic is null or s.topic=p_topic)
 order by s.published_at desc,s.id limit greatest(1,least(coalesce(p_limit,30),100))
)x;
$function$
;
CREATE OR REPLACE FUNCTION public.community_my_guide_stories(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 if v_actor is null then raise exception 'Authentication required'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into v_out from (
 select s.id,s.revision,s.dog_type,s.topic,s.title,s.body,s.status,s.review_reason,s.created_at,s.published_at,s.consent_revoked_at from public.community_guide_stories s where s.author_id=v_actor order by s.created_at desc,s.id limit greatest(1,least(coalesce(p_limit,50),100))
 )x;
 return v_out;
end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_list_guide_stories(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'conflict',true,'created_at',x.created_at) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'changes_requested' then 1 else 2 end,x.created_at desc),'[]'::jsonb) into v_out from (
 select s.id,s.revision,s.author_id,s.dog_type,s.topic,s.title,s.body,s.status,s.consent_version,s.consent_at,s.consent_revoked_at,s.review_reason,s.created_at,s.updated_at,s.author_id=v_actor as conflict,
 exists(select 1 from public.community_guide_story_reports r where r.story_id=s.id and r.status in ('pending','reviewing')) as open_report
 from public.community_guide_stories s order by case s.status when 'pending' then 0 when 'changes_requested' then 1 else 2 end,s.created_at desc limit greatest(1,least(coalesce(p_limit,100),100))
 )x;
 return v_out;
end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_review_guide_story_revision(p_story_id uuid, p_revision integer, p_decision text, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_story public.community_guide_stories%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_decision is null or p_decision not in ('published','changes_requested','rejected','withdrawn') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_story from public.community_guide_stories where id=p_story_id for update;
 if not found or v_actor=v_story.author_id or exists(select 1 from public.community_guide_story_reports r where r.story_id=p_story_id and r.reporter_id=v_actor and r.status in ('pending','reviewing')) then raise exception 'Independent Admin review required'; end if;
 if p_revision is distinct from v_story.revision then raise exception 'Story has changed; refresh and review the current revision'; end if;
 if not ((v_story.status='pending' and p_decision in ('published','changes_requested','rejected','withdrawn')) or (v_story.status='published' and p_decision in ('changes_requested','withdrawn')) or (v_story.status='changes_requested' and p_decision='withdrawn')) then raise exception 'Story review unavailable'; end if;
 if p_decision='published' and (v_story.consent_revoked_at is not null or not v_story.permission_confirmed or not v_story.privacy_confirmed or not public.community_member_eligible(v_story.author_id) or exists(select 1 from public.community_guide_story_reports r where r.story_id=v_story.id and r.status in ('pending','reviewing'))) then raise exception 'Consent, account eligibility and safety review required'; end if;
 update public.community_guide_stories set status=p_decision,reviewed_by=v_actor,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason),published_at=case when p_decision='published' then clock_timestamp() else published_at end,updated_at=clock_timestamp() where id=p_story_id;
 if p_decision='published' then
 insert into public.community_guide_story_published_versions(story_id,revision,title,body,dog_type,topic,published_at) values(v_story.id,v_story.revision,v_story.title,v_story.body,v_story.dog_type,v_story.topic,clock_timestamp());
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'guide_story',p_story_id,p_decision,btrim(p_reason));
end; $function$
;
CREATE OR REPLACE FUNCTION public.community_report_guide_story_revision(p_story_id uuid, p_revision integer, p_reason_code text, p_details text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_story public.community_guide_stories%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_reason_code is null or p_reason_code not in ('privacy','harassment','inaccurate_guidance','commercial','other') or p_details is null or char_length(btrim(p_details)) not between 1 and 2000 then raise exception 'Choose a reason and describe the concern'; end if;
 select * into v_story from public.community_guide_stories where id=p_story_id for update;
 if not found or v_story.author_id=v_actor or p_revision is null or not exists(select 1 from public.community_guide_story_published_versions v where v.story_id=p_story_id and v.revision=p_revision) then raise exception 'Story report unavailable'; end if;
 insert into public.community_guide_story_reports(story_id,reported_revision,reporter_id,reason_code,details) values(p_story_id,p_revision,v_actor,p_reason_code,btrim(p_details)) on conflict(story_id,reported_revision,reporter_id) where status in ('pending','reviewing') do nothing returning id into v_id;
 if v_id is null then select id into v_id from public.community_guide_story_reports where story_id=p_story_id and reported_revision=p_revision and reporter_id=v_actor and status in ('pending','reviewing'); end if;
 return v_id;
end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_list_guide_story_reports(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'conflict',true) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,x.created_at desc),'[]'::jsonb) into v_out from (
 select r.id,r.story_id,r.reporter_id,r.reason_code,r.details,r.status,r.resolution_note,r.created_at,v.title,v.body,r.reported_revision,s.revision as current_revision,s.status as story_status,(r.reporter_id=v_actor or s.author_id=v_actor) as conflict
 from public.community_guide_story_reports r join public.community_guide_stories s on s.id=r.story_id join public.community_guide_story_published_versions v on v.story_id=r.story_id and v.revision=r.reported_revision order by case r.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,r.created_at desc limit greatest(1,least(coalesce(p_limit,100),100)))x;
 return v_out;
end; $function$
;

revoke all on function public.admin_community_review_guide_story(uuid,text,text),public.community_report_guide_story(uuid,text,text) from public,anon,authenticated,service_role;
revoke all on function public.admin_community_review_guide_story_revision(uuid,integer,text,text),public.community_report_guide_story_revision(uuid,integer,text,text) from public,anon;
grant execute on function public.admin_community_review_guide_story_revision(uuid,integer,text,text),public.community_report_guide_story_revision(uuid,integer,text,text) to authenticated;