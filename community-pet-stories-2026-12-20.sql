-- Applied to Supabase 20 Dec 2026. Archive; do not rerun as installer.
create table public.community_pet_stories(
 id uuid primary key default gen_random_uuid(),
 author_id uuid not null references public.profiles(id) on delete restrict,
 pet_type text not null check(pet_type in ('dog','cat','rabbit','hamster','bird','other','multiple','unspecified')),
 topic text not null check(topic in ('everyday_joy','adoption_journey','special_bond','kindness','in_memory')),
 title text not null check(char_length(btrim(title)) between 1 and 120),
 body text not null check(char_length(btrim(body)) between 1 and 3000),
 permission_confirmed boolean not null check(permission_confirmed),
 privacy_confirmed boolean not null check(privacy_confirmed),
 consent_version integer not null check(consent_version=1),
 consent_at timestamptz not null default clock_timestamp(),
 consent_revoked_at timestamptz,
 revision integer not null default 1 check(revision>0),
 photo_count smallint not null default 0 check(photo_count between 0 and 3),
 status text not null default 'draft' check(status in ('draft','pending','published','changes_requested','rejected','withdrawn')),
 reviewed_by uuid references public.profiles(id),
 reviewed_at timestamptz,
 review_reason text,
 published_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(reviewed_by is null or reviewed_by<>author_id),
 check(status<>'published' or (consent_revoked_at is null and reviewed_by is not null and reviewed_at is not null and published_at is not null))
);
create index community_pet_stories_public_idx on public.community_pet_stories(status,published_at desc);
create index community_pet_stories_author_idx on public.community_pet_stories(author_id,created_at desc);
create table public.community_pet_story_reports(
 id uuid primary key default gen_random_uuid(),
 story_id uuid not null references public.community_pet_stories(id) on delete restrict,
 reporter_id uuid not null references public.profiles(id) on delete restrict,
 reported_revision integer not null,
 reason_code text not null check(reason_code in ('privacy','harassment','animal_welfare','commercial','other')),
 details text not null check(char_length(btrim(details)) between 1 and 2000),
 status text not null default 'pending' check(status in ('pending','reviewing','resolved','dismissed')),
 resolved_by uuid references public.profiles(id),
 resolved_at timestamptz,
 resolution_note text,
 created_at timestamptz not null default now(),
 check(resolved_by is null or resolved_by<>reporter_id)
);
create unique index community_pet_story_report_open_unique on public.community_pet_story_reports(story_id,reported_revision,reporter_id) where status in ('pending','reviewing');
create index community_pet_story_reports_status on public.community_pet_story_reports(status,created_at);
create table public.community_pet_story_published_versions(
 story_id uuid not null references public.community_pet_stories(id) on delete restrict,
 revision integer not null check(revision>0),
 title text not null,
 body text not null,
 pet_type text not null,
 topic text not null,
 published_at timestamptz not null,
 primary key(story_id,revision)
);
alter table public.community_pet_story_published_versions enable row level security;
revoke all on public.community_pet_story_published_versions from public,anon,authenticated;
grant select on public.community_pet_story_published_versions to service_role;
alter table public.community_pet_stories enable row level security;
alter table public.community_pet_story_reports enable row level security;
revoke all on public.community_pet_stories,public.community_pet_story_reports from public,anon,authenticated;
grant select on public.community_pet_stories,public.community_pet_story_reports to service_role;
alter table public.community_pet_story_reports add constraint community_pet_report_published_revision_fk foreign key(story_id,reported_revision) references public.community_pet_story_published_versions(story_id,revision);
create table public.community_pet_story_photos(
 id uuid primary key default gen_random_uuid(), story_id uuid not null references public.community_pet_stories(id) on delete restrict,
 revision integer not null check(revision>0),position smallint not null check(position between 1 and 3),object_path text not null unique,
 fingerprint text,byte_count int check(byte_count between 1 and 512000),width int check(width between 1 and 1200),height int check(height between 1 and 1200),
 validated_at timestamptz,unique(story_id,revision,position),
 check(object_path=story_id::text||'/'||revision::text||'/'||position::text||'.webp')
);
alter table public.community_pet_story_photos enable row level security;
revoke all on public.community_pet_story_photos from public,anon,authenticated;
grant select on public.community_pet_story_photos to service_role;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('community-pet-story-photos','community-pet-story-photos',false,512000,array['image/webp']);
create function public.community_pet_story_photo_paths(p_story_id uuid,p_revision int) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select coalesce(jsonb_agg(f.object_path order by f.position),'[]'::jsonb) from public.community_pet_story_photos f where f.story_id=p_story_id and f.revision=p_revision;
$$;
create function public.community_pet_story_photos_ready(p_story_id uuid,p_revision int,p_count int) returns boolean language sql stable security definer set search_path=pg_catalog,public as $$
select (select count(*) from public.community_pet_story_photos f where f.story_id=p_story_id and f.revision=p_revision)=p_count
and (select count(*) from public.community_pet_story_photos f join storage.objects o on o.bucket_id='community-pet-story-photos' and o.name=f.object_path where f.story_id=p_story_id and f.revision=p_revision and f.validated_at is not null and f.fingerprint=md5(jsonb_build_array(o.id,o.updated_at,o.metadata)::text))=p_count;
$$;
create function public.community_pet_can_upload_photo(p_path text) returns boolean language sql stable security definer set search_path=pg_catalog,public as $$
select auth.uid() is not null and public.is_current_member_active() and exists(select 1 from public.community_pet_story_photos f join public.community_pet_stories s on s.id=f.story_id and s.revision=f.revision where f.object_path=p_path and s.author_id=auth.uid() and s.status='draft' and s.consent_revoked_at is null);
$$;
create function public.community_pet_can_read_photo(p_path text) returns boolean language sql stable security definer set search_path=pg_catalog,public as $$
select exists(select 1 from public.community_pet_story_photos f join public.community_pet_stories s on s.id=f.story_id where f.object_path=p_path and
 ((auth.uid() is not null and (s.author_id=auth.uid() or (public.is_current_member_active() and public.has_admin_role(array['super_admin']))))
 OR (s.revision=f.revision and s.status='published' and s.consent_revoked_at is null and public.community_member_eligible(s.author_id) AND public.community_pet_story_photos_ready(s.id,s.revision,s.photo_count))));
$$;
create policy "Pet story authors upload own draft photo" on storage.objects for insert to authenticated with check(bucket_id='community-pet-story-photos' and public.community_pet_can_upload_photo(name));
create policy "Pet story authorised photo reads" on storage.objects for select to anon,authenticated using(bucket_id='community-pet-story-photos' and public.community_pet_can_read_photo(name));
create function public.community_pet_photo_validation_targets(p_story_id uuid) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare s public.community_pet_stories%rowtype; a jsonb;
begin perform public.assert_current_member_active();
select * into s from public.community_pet_stories where id=p_story_id and author_id=auth.uid() and status='draft';
if not found then raise exception 'Editable story unavailable'; end if;
select coalesce(jsonb_agg(jsonb_build_object('id',f.id,'path',f.object_path,'position',f.position,'revision',f.revision,'fingerprint',md5(jsonb_build_array(o.id,o.updated_at,o.metadata)::text)) order by f.position),'[]'::jsonb) into a
from public.community_pet_story_photos f join storage.objects o on o.bucket_id='community-pet-story-photos' and o.name=f.object_path where f.story_id=s.id and f.revision=s.revision;
if jsonb_array_length(a)<>s.photo_count then raise exception 'Upload every selected photo first'; end if; return a;
end; $$;
create function public.community_pet_record_photo_validation(p_photo_id uuid,p_fingerprint text,p_bytes int,p_width int,p_height int) returns boolean language plpgsql security definer set search_path=pg_catalog,public as $$
declare f public.community_pet_story_photos%rowtype;
begin select * into f from public.community_pet_story_photos where id=p_photo_id;
if not found then return false; end if;
perform 1 from public.community_pet_stories where id=f.story_id and revision=f.revision and status='draft' for update;
if not found or not exists(select 1 from storage.objects o where o.bucket_id='community-pet-story-photos' and o.name=f.object_path and md5(jsonb_build_array(o.id,o.updated_at,o.metadata)::text)=p_fingerprint) then return false; end if;
update public.community_pet_story_photos set fingerprint=p_fingerprint,byte_count=p_bytes,width=p_width,height=p_height,validated_at=clock_timestamp() where id=f.id;
return true; end; $$;
create function public.community_save_pet_story(p_story_id uuid,p_pet_type text,p_topic text,p_title text,p_body text,p_permission_confirmed boolean,p_privacy_confirmed boolean,p_consent_version int,p_photo_count int default 0) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); s public.community_pet_stories%rowtype;
begin perform public.assert_current_member_active();
if p_permission_confirmed is distinct from true or p_privacy_confirmed is distinct from true or p_consent_version is distinct from 1 then raise exception 'Permission, privacy and publication consent required'; end if;
if p_photo_count is null or p_photo_count not between 0 and 3 then raise exception 'Choose up to three photos'; end if;
perform pg_advisory_xact_lock(hashtextextended('pet-story:'||a::text,0));
if (select count(*) from public.community_moderation_log where actor_id=a and target_type='pet_story' and action='draft_saved' and created_at>now()-interval '24 hours')>=10 then raise exception 'Daily draft revision limit reached; try again later'; end if;
if p_story_id is null then
 if (select count(*) from public.community_pet_stories where author_id=a and status in ('draft','pending','changes_requested'))>=3 then raise exception 'Complete or withdraw an existing story first'; end if;
 insert into public.community_pet_stories(author_id,pet_type,topic,title,body,permission_confirmed,privacy_confirmed,consent_version,photo_count) values(a,p_pet_type,p_topic,btrim(p_title),btrim(p_body),true,true,1,p_photo_count) returning * into s;
else 
 select * into s from public.community_pet_stories where id=p_story_id for update;
 if not found or s.author_id<>a or s.status not in ('draft','changes_requested','pending','published') or s.consent_revoked_at is not null then raise exception 'Story unavailable for revision'; end if;
 if s.status='published' and (select count(*) from public.community_pet_stories where author_id=a and status in ('draft','pending','changes_requested'))>=3 then raise exception 'Complete or withdraw an existing story first'; end if;
 -- No unreviewed changes to the public version. Revisions have distinct immutable storage paths.
 update public.community_pet_stories set revision=revision+1,pet_type=p_pet_type,topic=p_topic,title=btrim(p_title),body=btrim(p_body),photo_count=p_photo_count,permission_confirmed=true,privacy_confirmed=true,consent_version=1,consent_at=clock_timestamp(),status='draft',reviewed_by=null,reviewed_at=null,review_reason=null,updated_at=clock_timestamp() where id=s.id returning * into s;
end if;
insert into public.community_pet_story_photos(story_id,revision,position,object_path)
select s.id,s.revision,i,s.id::text||'/'||s.revision::text||'/'||i::text||'.webp' from generate_series(1,p_photo_count) i;
insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'pet_story',s.id,'draft_saved','Voluntary publication consent v1; draft revision '||s.revision);
return jsonb_build_object('id',s.id,'revision',s.revision,'photos',public.community_pet_story_photo_paths(s.id,s.revision));
end; $$;
create function public.community_submit_pet_story(p_story_id uuid,p_revision int) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare s public.community_pet_stories%rowtype;
begin perform public.assert_current_member_active();
select * into s from public.community_pet_stories where id=p_story_id for update;
if not found or s.author_id<>auth.uid() or s.status<>'draft' or s.revision is distinct from p_revision or s.consent_revoked_at is not null then raise exception 'Draft unavailable or changed'; end if;
if not public.community_pet_story_photos_ready(s.id,s.revision,s.photo_count) then raise exception 'Photos must be uploaded and validated before review'; end if;
update public.community_pet_stories set status='pending',updated_at=clock_timestamp() where id=s.id;
insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(auth.uid(),'pet_story',s.id,'submitted','Revision '||s.revision||' submitted for independent review');
end; $$;
CREATE OR REPLACE FUNCTION public.community_list_pet_stories(p_topic text DEFAULT NULL::text, p_limit integer DEFAULT 30)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
select coalesce(jsonb_agg(to_jsonb(x) order by x.published_on desc,x.id),'[]'::jsonb) from (
 select s.id,s.revision,s.pet_type,s.topic,s.title,s.body,public.community_pet_story_photo_paths(s.id,s.revision) as photos,(s.published_at at time zone 'Asia/Singapore')::date as published_on
 from public.community_pet_stories s where s.status='published' and public.community_pet_story_photos_ready(s.id,s.revision,s.photo_count) and s.consent_revoked_at is null and public.community_member_eligible(s.author_id) and (p_topic is null or s.topic=p_topic)
 order by s.published_at desc,s.id limit greatest(1,least(coalesce(p_limit,30),100))
)x;
$function$
;
CREATE OR REPLACE FUNCTION public.community_my_pet_stories(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 if v_actor is null then raise exception 'Authentication required'; end if;
 select coalesce(jsonb_agg(to_jsonb(x) order by x.created_at desc,x.id),'[]'::jsonb) into v_out from (
 select s.id,s.revision,s.pet_type,s.topic,s.title,s.body,s.photo_count,public.community_pet_story_photo_paths(s.id,s.revision) as photos,s.status,s.review_reason,s.created_at,s.published_at,s.consent_revoked_at from public.community_pet_stories s where s.author_id=v_actor order by s.created_at desc,s.id limit greatest(1,least(coalesce(p_limit,50),100))
 )x;
 return v_out;
end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_list_pet_stories(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'conflict',true,'created_at',x.created_at) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'changes_requested' then 1 else 2 end,x.created_at desc),'[]'::jsonb) into v_out from (
 select s.id,s.revision,s.author_id,s.pet_type,s.topic,s.title,s.body,s.photo_count,public.community_pet_story_photo_paths(s.id,s.revision) as photos,public.community_pet_story_photos_ready(s.id,s.revision,s.photo_count) as photos_validated,s.status,s.consent_version,s.consent_at,s.consent_revoked_at,s.review_reason,s.created_at,s.updated_at,(s.author_id=v_actor or exists(select 1 from public.community_pet_story_reports r where r.story_id=s.id and r.reporter_id=v_actor and r.status in ('pending','reviewing'))) as conflict,
 exists(select 1 from public.community_pet_story_reports r where r.story_id=s.id and r.status in ('pending','reviewing')) as open_report
 from public.community_pet_stories s where s.status<>'draft' order by case s.status when 'pending' then 0 when 'changes_requested' then 1 else 2 end,s.created_at desc limit greatest(1,least(coalesce(p_limit,100),100))
 )x;
 return v_out;
end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_review_pet_story_revision(p_story_id uuid, p_revision integer, p_decision text, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_story public.community_pet_stories%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_decision is null or p_decision not in ('published','changes_requested','rejected','withdrawn') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_story from public.community_pet_stories where id=p_story_id for update;
 if not found or v_actor=v_story.author_id or exists(select 1 from public.community_pet_story_reports r where r.story_id=p_story_id and r.reporter_id=v_actor and r.status in ('pending','reviewing')) then raise exception 'Independent Admin review required'; end if;
 if p_revision is distinct from v_story.revision then raise exception 'Story has changed; refresh and review the current revision'; end if;
 if not ((v_story.status='pending' and p_decision in ('published','changes_requested','rejected','withdrawn')) or (v_story.status='published' and p_decision in ('changes_requested','withdrawn')) or (v_story.status='changes_requested' and p_decision='withdrawn')) then raise exception 'Story review unavailable'; end if;
 if p_decision='published' and (not public.community_pet_story_photos_ready(v_story.id,v_story.revision,v_story.photo_count) or v_story.consent_revoked_at is not null or not v_story.permission_confirmed or not v_story.privacy_confirmed or not public.community_member_eligible(v_story.author_id) or exists(select 1 from public.community_pet_story_reports r where r.story_id=v_story.id and r.status in ('pending','reviewing'))) then raise exception 'Consent, account eligibility and safety review required'; end if;
 update public.community_pet_stories set status=p_decision,reviewed_by=v_actor,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason),published_at=case when p_decision='published' then clock_timestamp() else published_at end,updated_at=clock_timestamp() where id=p_story_id;
 if p_decision='published' then
 insert into public.community_pet_story_published_versions(story_id,revision,title,body,pet_type,topic,published_at) values(v_story.id,v_story.revision,v_story.title,v_story.body,v_story.pet_type,v_story.topic,clock_timestamp());
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'pet_story',p_story_id,p_decision,btrim(p_reason));
end; $function$
;
CREATE OR REPLACE FUNCTION public.community_report_pet_story_revision(p_story_id uuid, p_revision integer, p_reason_code text, p_details text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_story public.community_pet_stories%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_reason_code is null or p_reason_code not in ('privacy','harassment','animal_welfare','commercial','other') or p_details is null or char_length(btrim(p_details)) not between 1 and 2000 then raise exception 'Choose a reason and describe the concern'; end if;
 select * into v_story from public.community_pet_stories where id=p_story_id for update;
 if not found or v_story.author_id=v_actor or p_revision is null or not exists(select 1 from public.community_pet_story_published_versions v where v.story_id=p_story_id and v.revision=p_revision) then raise exception 'Story report unavailable'; end if;
 insert into public.community_pet_story_reports(story_id,reported_revision,reporter_id,reason_code,details) values(p_story_id,p_revision,v_actor,p_reason_code,btrim(p_details)) on conflict(story_id,reported_revision,reporter_id) where status in ('pending','reviewing') do nothing returning id into v_id;
 if v_id is null then select id into v_id from public.community_pet_story_reports where story_id=p_story_id and reported_revision=p_revision and reporter_id=v_actor and status in ('pending','reviewing'); end if;
 return v_id;
end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_list_pet_story_reports(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'conflict',true) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,x.created_at desc),'[]'::jsonb) into v_out from (
 select r.id,r.story_id,r.reporter_id,r.reason_code,r.details,r.status,r.resolution_note,r.created_at,v.title,v.body,public.community_pet_story_photo_paths(v.story_id,v.revision) as photos,r.reported_revision,s.revision as current_revision,s.status as story_status,(r.reporter_id=v_actor or s.author_id=v_actor) as conflict
 from public.community_pet_story_reports r join public.community_pet_stories s on s.id=r.story_id join public.community_pet_story_published_versions v on v.story_id=r.story_id and v.revision=r.reported_revision order by case r.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,r.created_at desc limit greatest(1,least(coalesce(p_limit,100),100)))x;
 return v_out;
end; $function$
;
create or replace function public.community_withdraw_pet_story(p_story_id uuid) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_story public.community_pet_stories%rowtype;
begin
 -- Consent may be withdrawn even if an otherwise read-only account is suspended.
 if v_actor is null then raise exception 'Authentication required'; end if;
 select * into v_story from public.community_pet_stories where id=p_story_id for update;
 if not found or v_story.author_id<>v_actor then raise exception 'Story unavailable'; end if;
 if v_story.consent_revoked_at is not null then return; end if;
 update public.community_pet_stories set status='withdrawn',consent_revoked_at=clock_timestamp(),updated_at=clock_timestamp() where id=p_story_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'pet_story',p_story_id,'consent_withdrawn','Author withdrew publication consent');
end; $$;

create or replace function public.admin_community_resolve_pet_story_report(p_report_id uuid,p_status text,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_r public.community_pet_story_reports%rowtype; v_author uuid;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_status is null or p_status not in ('reviewing','resolved','dismissed') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_r from public.community_pet_story_reports where id=p_report_id for update;
 if not found or v_r.status not in ('pending','reviewing') then raise exception 'Open report unavailable'; end if;
 select author_id into v_author from public.community_pet_stories where id=v_r.story_id;
 if v_actor=v_r.reporter_id or v_actor=v_author then raise exception 'Independent Admin review required'; end if;
 update public.community_pet_story_reports set status=p_status,resolved_by=case when p_status in ('resolved','dismissed') then v_actor end,resolved_at=case when p_status in ('resolved','dismissed') then clock_timestamp() end,resolution_note=btrim(p_reason) where id=p_report_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'pet_story_report',p_report_id,p_status,btrim(p_reason));
end; $$;

CREATE OR REPLACE FUNCTION public.admin_community_moderate_post(p_post_id uuid, p_approve boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_post public.community_posts%rowtype; v_status text; begin perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if; if p_approve is null or nullif(trim(p_reason),'') is null then raise exception 'Decision and reason required'; end if; select * into v_post from public.community_posts where id=p_post_id for update; if not found or v_post.status<>'pending' then raise exception 'Pending post not found'; end if; if v_post.category in ('adoption','rescue','welfare') then raise exception 'Use dedicated Adoption, Rescue & Welfare workflow'; end if; if v_post.category='pet_stories' then raise exception 'Use dedicated Pet Stories workflow'; end if; if v_post.category='guide_dogs' then raise exception 'Use dedicated Guide & Assistance Dogs story workflow'; end if; if v_post.author_id=auth.uid() and v_post.category<>'official' then raise exception 'Cannot moderate own member post'; end if; v_status:=case when p_approve then 'published' else 'rejected' end; update public.community_posts set status=v_status where id=p_post_id; insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(auth.uid(),'post',p_post_id,v_status,trim(p_reason)); end; $function$

;
CREATE OR REPLACE FUNCTION public.community_list_published_posts(p_limit integer DEFAULT 30)
 RETURNS TABLE(id uuid, category text, title text, body text, status text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ select p.id,p.category,p.title,p.body,p.status,p.created_at from public.community_posts p where p.category not in ('adoption','rescue','welfare','guide_dogs','pet_stories') and p.status in ('published','fulfilled') and (p.category<>'sharing' or (public.community_member_eligible(p.author_id) and (p.status='fulfilled' or (p.sharing_submitted_at is not null and p.sharing_expires_at>now())))) order by p.created_at desc,p.id limit greatest(1,least(coalesce(p_limit,30),100)); $function$

;
CREATE OR REPLACE FUNCTION public.community_submit_post(p_category text, p_title text, p_body text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_id uuid; begin perform public.assert_current_member_active(); if p_category in ('adoption','rescue','welfare') then raise exception 'Use dedicated Adoption, Rescue & Welfare workflow'; end if; if p_category='pet_stories' then raise exception 'Use dedicated Pet Stories workflow'; end if; if p_category='guide_dogs' then raise exception 'Use dedicated Guide & Assistance Dogs story workflow'; end if; if p_category='sharing' then raise exception 'Use dedicated sharing submission'; end if; if p_category='official' and not public.has_admin_role(array['super_admin']::text[]) then raise exception 'Not authorized'; end if; insert into public.community_posts(author_id,category,title,body) values(auth.uid(),p_category,trim(p_title),trim(p_body)) returning id into v_id; return v_id; end; $function$

;
revoke all on function public.community_list_pet_stories(text,integer),public.community_pet_can_read_photo(text) from public,anon,authenticated,service_role;
grant execute on function public.community_list_pet_stories(text,integer),public.community_pet_can_read_photo(text) to anon,authenticated;
revoke all on function public.community_save_pet_story(uuid,text,text,text,text,boolean,boolean,integer,integer),public.community_submit_pet_story(uuid,integer),public.community_my_pet_stories(integer),public.community_withdraw_pet_story(uuid),public.admin_community_list_pet_stories(integer),public.admin_community_review_pet_story_revision(uuid,integer,text,text),public.community_report_pet_story_revision(uuid,integer,text,text),public.admin_community_list_pet_story_reports(integer),public.admin_community_resolve_pet_story_report(uuid,text,text),public.community_pet_can_upload_photo(text),public.community_pet_photo_validation_targets(uuid) from public,anon,authenticated,service_role;
grant execute on function public.community_save_pet_story(uuid,text,text,text,text,boolean,boolean,integer,integer),public.community_submit_pet_story(uuid,integer),public.community_my_pet_stories(integer),public.community_withdraw_pet_story(uuid),public.admin_community_list_pet_stories(integer),public.admin_community_review_pet_story_revision(uuid,integer,text,text),public.community_report_pet_story_revision(uuid,integer,text,text),public.admin_community_list_pet_story_reports(integer),public.admin_community_resolve_pet_story_report(uuid,text,text),public.community_pet_can_upload_photo(text),public.community_pet_photo_validation_targets(uuid) to authenticated;
revoke all on function public.community_pet_record_photo_validation(uuid,text,integer,integer,integer) from public,anon,authenticated,service_role;
grant execute on function public.community_pet_record_photo_validation(uuid,text,integer,integer,integer) to service_role;
revoke all on function public.community_pet_story_photo_paths(uuid,integer),public.community_pet_story_photos_ready(uuid,integer,integer) from public,anon,authenticated,service_role;
