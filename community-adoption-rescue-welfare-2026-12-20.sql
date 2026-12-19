-- Development record: these migrations already applied on Supabase 20 December 2026 (SGT).
-- Do not rerun this archive as an installer.

create table public.community_rescue_organisations(
 id uuid primary key default gen_random_uuid(),
 slug text not null unique,
 name text not null check(char_length(name) between 1 and 160),
 species text[] not null check(cardinality(species)>0 and species <@ array['dog','cat','rabbit','hamster','small_animal','bird','other']::text[]),
 kind text not null check(kind in ('rescue_group','adoption_board')),
 summary text not null check(char_length(summary) between 1 and 1000),
 website_url text not null check(website_url like 'https://%'),
 adoption_url text not null check(adoption_url like 'https://%'),
 official_host text not null check(official_host ~ '^[a-z0-9.-]+$'),
 reference_url text not null check(reference_url like 'https://%'),
 source_checked_on date not null,
 active boolean not null default true,
 allows_listings boolean not null default true,
 created_at timestamptz not null default now()
);
create table public.community_rescue_representatives(
 id uuid primary key default gen_random_uuid(),
 organisation_id uuid not null references public.community_rescue_organisations(id) on delete restrict,
 member_id uuid not null references public.profiles(id) on delete restrict,
 evidence text not null check(char_length(btrim(evidence)) between 1 and 2000),
 status text not null default 'pending' check(status in ('pending','approved','rejected','revoked')),
 reviewed_by uuid references public.profiles(id),
 reviewed_at timestamptz,
 review_reason text,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 unique(organisation_id,member_id),
 check(reviewed_by is null or reviewed_by<>member_id)
);
create table public.community_adoption_listings(
 id uuid primary key default gen_random_uuid(),
 organisation_id uuid not null references public.community_rescue_organisations(id) on delete restrict,
 representative_id uuid not null references public.community_rescue_representatives(id) on delete restrict,
 animal_name text not null check(char_length(btrim(animal_name)) between 1 and 100),
 animal_species text not null check(animal_species in ('dog','cat','rabbit','hamster','small_animal','bird','other')),
 age_description text not null check(char_length(btrim(age_description)) between 1 and 100),
 sex text not null check(sex in ('male','female','unknown')),
 summary text not null check(char_length(btrim(summary)) between 1 and 1500),
 suitability text not null check(char_length(btrim(suitability)) between 1 and 1000),
 health_disclosure text not null check(char_length(btrim(health_disclosure)) between 1 and 1000),
 source_url text not null check(source_url like 'https://%'),
 authority_confirmed boolean not null check(authority_confirmed),
 welfare_confirmed boolean not null check(welfare_confirmed),
 status text not null default 'pending' check(status in ('pending','published','rejected','on_hold','adopted','withdrawn')),
 reviewed_by uuid references public.profiles(id),
 reviewed_at timestamptz,
 review_reason text,
 last_confirmed_at timestamptz,
 expires_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(status not in ('published','on_hold','adopted') or (reviewed_by is not null and reviewed_at is not null and expires_at is not null))
);
create index community_adoption_public_idx on public.community_adoption_listings(status,expires_at,animal_species);
create index community_adoption_rep_idx on public.community_adoption_listings(representative_id,created_at desc);
create index community_rescue_reps_pending_idx on public.community_rescue_representatives(status,created_at);
alter table public.community_rescue_organisations enable row level security;
alter table public.community_rescue_representatives enable row level security;
alter table public.community_adoption_listings enable row level security;
revoke all on public.community_rescue_organisations,public.community_rescue_representatives,public.community_adoption_listings from public,anon,authenticated;
grant select on public.community_rescue_organisations,public.community_rescue_representatives,public.community_adoption_listings to service_role;

-- Public reference links only; no partnership or verified representative implied.
insert into public.community_rescue_organisations(slug,name,species,kind,summary,website_url,adoption_url,official_host,reference_url,source_checked_on,allows_listings) values
('spca','SPCA Singapore',array['dog','cat','rabbit','hamster','small_animal'],'rescue_group','Shelter adoption and animal welfare services.','https://spca.org.sg/','https://spca.org.sg/services/adoption/','spca.org.sg','https://avs.nparks.gov.sg/outreach/resources/partner-animal-groups/','2026-12-20',true),
('sosd','SOSD',array['dog'],'rescue_group','Rescue dogs and adoption through the organisation.','https://www.sosd.org.sg/','https://www.sosd.org.sg/adopt-a-dog/','sosd.org.sg','https://avs.nparks.gov.sg/outreach/resources/partner-animal-groups/','2026-12-20',true),
('asd','Action for Singapore Dogs',array['dog'],'rescue_group','Rescue and rehoming for dogs.','https://asdsingapore.com/','https://asdsingapore.com/','asdsingapore.com','https://avs.nparks.gov.sg/outreach/resources/partner-animal-groups/','2026-12-20',true),
('cws','Cat Welfare Society',array['cat'],'adoption_board','Public cat adoption and foster board; not an animal shelter.','https://www.catwelfare.org/','https://www.catwelfare.org/adoptions/','catwelfare.org','https://avs.nparks.gov.sg/outreach/resources/partner-animal-groups/','2026-12-20',false),
('bunny-wonderland','Bunny Wonderland',array['rabbit'],'rescue_group','Rabbit rescue, foster support and adoption.','https://bunnywonderlandsg.com/','https://bunnywonderlandsg.com/adoption-info/','bunnywonderlandsg.com','https://avs.nparks.gov.sg/outreach/resources/partner-animal-groups/','2026-12-20',true),
('hamster-society','Hamster Society Singapore',array['hamster'],'rescue_group','Foster-based hamster rescue and adoption information.','https://www.hamstersociety.sg/','https://www.hamstersociety.sg/faq','hamstersociety.sg','https://avs.nparks.gov.sg/outreach/resources/partner-animal-groups/','2026-12-20',true);

create or replace function public.community_adoption_link_matches(p_url text,p_host text) returns boolean language sql immutable set search_path=pg_catalog,public as $$
select coalesce(p_url ~ '^https://[A-Za-z0-9.-]+(/[^[:space:]]*)?$' and regexp_replace(lower(substring(p_url from '^https://([A-Za-z0-9.-]+)')),'^www\.','')=p_host and p_url !~ '[\\[:cntrl:]]',false);
$$;
revoke all on function public.community_adoption_link_matches(text,text) from public,anon,authenticated;

create or replace function public.community_list_rescue_organisations(p_species text default null) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'name',o.name,'species',o.species,'kind',o.kind,'summary',o.summary,'website_url',o.website_url,'adoption_url',o.adoption_url,'reference_url',o.reference_url,'source_checked_on',o.source_checked_on,'allows_listings',o.allows_listings) order by o.name),'[]'::jsonb)
from public.community_rescue_organisations o where o.active and (p_species is null or p_species=any(o.species));
$$;
create or replace function public.community_list_adoption_animals(p_species text default null,p_limit integer default 50) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select coalesce(jsonb_agg(to_jsonb(x) order by x.last_confirmed_at desc,x.id),'[]'::jsonb) from (
 select a.id,a.animal_name,a.animal_species,a.age_description,a.sex,a.summary,a.suitability,a.health_disclosure,a.source_url,a.last_confirmed_at,a.expires_at,o.name as organisation_name,o.adoption_url
 from public.community_adoption_listings a join public.community_rescue_organisations o on o.id=a.organisation_id join public.community_rescue_representatives r on r.id=a.representative_id and r.organisation_id=o.id
 where a.status='published' and a.expires_at>now() and o.active and o.allows_listings and r.status='approved' and public.community_member_eligible(r.member_id) and public.community_adoption_link_matches(a.source_url,o.official_host) and (p_species is null or a.animal_species=p_species)
 order by a.last_confirmed_at desc,a.id limit greatest(1,least(coalesce(p_limit,50),100))
)x;
$$;

create or replace function public.community_apply_rescue_representative(p_organisation_id uuid,p_evidence text) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_id uuid;
begin
 perform public.assert_current_member_active();
 if p_evidence is null or char_length(btrim(p_evidence)) not between 1 and 2000 then raise exception 'Provide evidence of authorisation (1–2000 characters)'; end if;
 if not exists(select 1 from public.community_rescue_organisations where id=p_organisation_id and active and allows_listings) then raise exception 'Organisation not accepting listing representatives'; end if;
 insert into public.community_rescue_representatives(organisation_id,member_id,evidence) values(p_organisation_id,v_actor,btrim(p_evidence)) on conflict(organisation_id,member_id) do nothing returning id into v_id;
 if v_id is null then select id into v_id from public.community_rescue_representatives where organisation_id=p_organisation_id and member_id=v_actor; end if;
 return v_id;
end; $$;

create or replace function public.community_my_rescue_workspace() returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 if v_actor is null then raise exception 'Authentication required'; end if;
 select jsonb_build_object('representations',coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'organisation_id',r.organisation_id,'organisation_name',o.name,'species',o.species,'status',r.status,'review_reason',r.review_reason,'active',o.active and o.allows_listings) order by o.name) from public.community_rescue_representatives r join public.community_rescue_organisations o on o.id=r.organisation_id where r.member_id=v_actor),'[]'::jsonb),
 'listings',coalesce((select jsonb_agg(jsonb_build_object('id',a.id,'animal_name',a.animal_name,'animal_species',a.animal_species,'organisation_name',o.name,'status',a.status,'expires_at',a.expires_at,'review_reason',a.review_reason,'created_at',a.created_at) order by a.created_at desc) from public.community_adoption_listings a join public.community_rescue_representatives r on r.id=a.representative_id join public.community_rescue_organisations o on o.id=a.organisation_id where r.member_id=v_actor),'[]'::jsonb)) into v_out;
 return v_out;
end; $$;

create or replace function public.admin_community_review_rescue_representative(p_id uuid,p_decision text,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_rep public.community_rescue_representatives%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_decision is null or p_decision not in ('approved','rejected','revoked') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_rep from public.community_rescue_representatives where id=p_id for update;
 if not found or v_rep.member_id=v_actor then raise exception 'Independent Admin review required'; end if;
 if not ((v_rep.status='pending' and p_decision in ('approved','rejected')) or (v_rep.status='approved' and p_decision='revoked')) then raise exception 'Application decision unavailable'; end if;
 if p_decision='approved' and (not public.community_member_eligible(v_rep.member_id) or not exists(select 1 from public.community_rescue_organisations where id=v_rep.organisation_id and active and allows_listings)) then raise exception 'Applicant or organisation unavailable'; end if;
 update public.community_rescue_representatives set status=p_decision,reviewed_by=v_actor,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason),updated_at=clock_timestamp() where id=p_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'rescue_representative',p_id,p_decision,btrim(p_reason));
end; $$;

create or replace function public.community_submit_adoption_animal(p_representative_id uuid,p_animal_name text,p_species text,p_age text,p_sex text,p_summary text,p_suitability text,p_health_disclosure text,p_source_url text,p_authority_confirmed boolean,p_welfare_confirmed boolean) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_org public.community_rescue_organisations%rowtype; v_rep public.community_rescue_representatives%rowtype; v_id uuid;
begin
 perform public.assert_current_member_active();
 select * into v_rep from public.community_rescue_representatives where id=p_representative_id for update;
 if not found or v_rep.member_id<>v_actor or v_rep.status<>'approved' then raise exception 'Approved organisation representative required'; end if;
 select * into v_org from public.community_rescue_organisations where id=v_rep.organisation_id and active and allows_listings;
 if not found or p_species is null or not (p_species=any(v_org.species)) or not public.community_adoption_link_matches(p_source_url,v_org.official_host) then raise exception 'Select a supported species and an official organisation source URL'; end if;
 if p_authority_confirmed is distinct from true or p_welfare_confirmed is distinct from true then raise exception 'Authorisation and welfare declarations required'; end if;
 if exists(select 1 from public.community_adoption_listings a where a.organisation_id=v_org.id and lower(a.animal_name)=lower(btrim(p_animal_name)) and a.animal_species=p_species and a.source_url=p_source_url and a.status in ('pending','published','on_hold')) then raise exception 'An active listing already exists for this animal and source'; end if;
 insert into public.community_adoption_listings(organisation_id,representative_id,animal_name,animal_species,age_description,sex,summary,suitability,health_disclosure,source_url,authority_confirmed,welfare_confirmed)
 values(v_org.id,v_rep.id,btrim(p_animal_name),p_species,btrim(p_age),p_sex,btrim(p_summary),btrim(p_suitability),btrim(p_health_disclosure),p_source_url,true,true) returning id into v_id;
 return v_id;
end; $$;

create or replace function public.admin_community_review_adoption_animal(p_id uuid,p_approve boolean,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_listing public.community_adoption_listings%rowtype; v_rep public.community_rescue_representatives%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_approve is null or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_listing from public.community_adoption_listings where id=p_id for update;
 if not found or v_listing.status<>'pending' then raise exception 'Pending animal unavailable'; end if;
 select * into v_rep from public.community_rescue_representatives where id=v_listing.representative_id for update;
 if not found or v_rep.member_id=v_actor or exists(select 1 from public.community_rescue_representatives where organisation_id=v_listing.organisation_id and member_id=v_actor and status='approved') then raise exception 'Independent Admin review required'; end if;
 if p_approve and (v_rep.status<>'approved' or not public.community_member_eligible(v_rep.member_id) or not exists(select 1 from public.community_rescue_organisations o where o.id=v_listing.organisation_id and o.active and o.allows_listings and public.community_adoption_link_matches(v_listing.source_url,o.official_host))) then raise exception 'Organisation authorisation or source unavailable'; end if;
 update public.community_adoption_listings set status=case when p_approve then 'published' else 'rejected' end,reviewed_by=v_actor,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason),last_confirmed_at=case when p_approve then clock_timestamp() else null end,expires_at=case when p_approve then clock_timestamp()+interval '30 days' else null end,updated_at=clock_timestamp() where id=p_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'adoption_listing',p_id,case when p_approve then 'published' else 'rejected' end,btrim(p_reason));
end; $$;

create or replace function public.community_update_adoption_status(p_id uuid,p_action text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_l public.community_adoption_listings%rowtype; v_rep public.community_rescue_representatives%rowtype;
begin
 perform public.assert_current_member_active();
 select * into v_l from public.community_adoption_listings where id=p_id for update;
 if not found then raise exception 'Listing unavailable'; end if;
 select * into v_rep from public.community_rescue_representatives where id=v_l.representative_id for update;
 if not found or v_rep.member_id<>v_actor or v_rep.status<>'approved' then raise exception 'Listing unavailable'; end if;
 if p_action='withdrawn' and v_l.status in ('pending','published','on_hold') then
  update public.community_adoption_listings set status='withdrawn',updated_at=clock_timestamp() where id=p_id;
 elsif p_action='adopted' and v_l.status in ('published','on_hold') then
  update public.community_adoption_listings set status='adopted',updated_at=clock_timestamp() where id=p_id;
 elsif p_action='on_hold' and v_l.status='published' then
  update public.community_adoption_listings set status='on_hold',updated_at=clock_timestamp() where id=p_id;
 elsif p_action='confirm_available' and v_l.status in ('published','on_hold') and exists(select 1 from public.community_rescue_organisations o where o.id=v_l.organisation_id and o.active and o.allows_listings and public.community_adoption_link_matches(v_l.source_url,o.official_host)) then
  update public.community_adoption_listings set status='published',last_confirmed_at=clock_timestamp(),expires_at=clock_timestamp()+interval '30 days',updated_at=clock_timestamp() where id=p_id;
 else raise exception 'Status change unavailable'; end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'adoption_listing',p_id,p_action,'Organisation representative status update');
end; $$;

create or replace function public.admin_community_adoption_queue(p_limit integer default 100) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select jsonb_build_object('representatives',coalesce((select jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'organisation_name',x.organisation_name,'conflict',true) else to_jsonb(x) end) from (select r.id,r.member_id,r.status,r.evidence,r.review_reason,r.created_at,o.name as organisation_name,o.website_url,r.member_id=v_actor as conflict from public.community_rescue_representatives r join public.community_rescue_organisations o on o.id=r.organisation_id order by case when r.status='pending' then 0 else 1 end,r.created_at desc limit greatest(1,least(coalesce(p_limit,100),100)))x),'[]'::jsonb),
 'animals',coalesce((select jsonb_agg(case when y.conflict then jsonb_build_object('id',y.id,'status',y.status,'organisation_name',y.organisation_name,'conflict',true) else to_jsonb(y) end) from (select a.id,a.animal_name,a.animal_species,a.age_description,a.sex,a.summary,a.suitability,a.health_disclosure,a.source_url,a.status,a.review_reason,a.created_at,a.expires_at,o.name as organisation_name,r.status as representative_status,(r.member_id=v_actor or exists(select 1 from public.community_rescue_representatives rr where rr.organisation_id=a.organisation_id and rr.member_id=v_actor and rr.status='approved')) as conflict from public.community_adoption_listings a join public.community_rescue_representatives r on r.id=a.representative_id join public.community_rescue_organisations o on o.id=a.organisation_id order by case when a.status='pending' then 0 else 1 end,a.created_at desc limit greatest(1,least(coalesce(p_limit,100),100)))y),'[]'::jsonb)) into v_out;
 return v_out;
end; $$;

revoke all on function public.community_list_rescue_organisations(text),public.community_list_adoption_animals(text,integer) from public;
grant execute on function public.community_list_rescue_organisations(text),public.community_list_adoption_animals(text,integer) to anon,authenticated;
revoke all on function public.community_apply_rescue_representative(uuid,text),public.community_my_rescue_workspace(),public.admin_community_review_rescue_representative(uuid,text,text),public.community_submit_adoption_animal(uuid,text,text,text,text,text,text,text,text,boolean,boolean),public.admin_community_review_adoption_animal(uuid,boolean,text),public.community_update_adoption_status(uuid,text),public.admin_community_adoption_queue(integer) from public,anon;
grant execute on function public.community_apply_rescue_representative(uuid,text),public.community_my_rescue_workspace(),public.admin_community_review_rescue_representative(uuid,text,text),public.community_submit_adoption_animal(uuid,text,text,text,text,text,text,text,text,boolean,boolean),public.admin_community_review_adoption_animal(uuid,boolean,text),public.community_update_adoption_status(uuid,text),public.admin_community_adoption_queue(integer) to authenticated;

-- Prevent the generic free-text community route bypassing animal-welfare controls.
CREATE OR REPLACE FUNCTION public.community_submit_post(p_category text, p_title text, p_body text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_id uuid; begin perform public.assert_current_member_active(); if p_category in ('adoption','rescue','welfare') then raise exception 'Use dedicated Adoption, Rescue & Welfare workflow'; end if; if p_category='sharing' then raise exception 'Use dedicated sharing submission'; end if; if p_category='official' and not public.has_admin_role(array['super_admin']::text[]) then raise exception 'Not authorized'; end if; insert into public.community_posts(author_id,category,title,body) values(auth.uid(),p_category,trim(p_title),trim(p_body)) returning id into v_id; return v_id; end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_moderate_post(p_post_id uuid, p_approve boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ declare v_post public.community_posts%rowtype; v_status text; begin perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if; if p_approve is null or nullif(trim(p_reason),'') is null then raise exception 'Decision and reason required'; end if; select * into v_post from public.community_posts where id=p_post_id for update; if not found or v_post.status<>'pending' then raise exception 'Pending post not found'; end if; if v_post.category in ('adoption','rescue','welfare') then raise exception 'Use dedicated Adoption, Rescue & Welfare workflow'; end if; if v_post.author_id=auth.uid() and v_post.category<>'official' then raise exception 'Cannot moderate own member post'; end if; v_status:=case when p_approve then 'published' else 'rejected' end; update public.community_posts set status=v_status where id=p_post_id; insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(auth.uid(),'post',p_post_id,v_status,trim(p_reason)); end; $function$
;
CREATE OR REPLACE FUNCTION public.community_list_published_posts(p_limit integer DEFAULT 30)
 RETURNS TABLE(id uuid, category text, title text, body text, status text, created_at timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$ select p.id,p.category,p.title,p.body,p.status,p.created_at from public.community_posts p where p.category not in ('adoption','rescue','welfare') and p.status in ('published','fulfilled') and (p.category<>'sharing' or (public.community_member_eligible(p.author_id) and (p.status='fulfilled' or (p.sharing_submitted_at is not null and p.sharing_expires_at>now())))) order by p.created_at desc,p.id limit greatest(1,least(coalesce(p_limit,30),100)); $function$
;


-- Next applied migration


create unique index community_adoption_live_source_unique on public.community_adoption_listings(organisation_id,lower(animal_name),animal_species,source_url) where status in ('pending','published','on_hold');
create table public.community_adoption_reports(
 id uuid primary key default gen_random_uuid(),
 listing_id uuid not null references public.community_adoption_listings(id) on delete restrict,
 reporter_id uuid not null references public.profiles(id) on delete restrict,
 reason_code text not null check(reason_code in ('unavailable','misleading','commercial_sale','impersonation','unsafe','privacy','other')),
 details text not null check(char_length(btrim(details)) between 1 and 2000),
 status text not null default 'pending' check(status in ('pending','reviewing','resolved','dismissed')),
 resolved_by uuid references public.profiles(id),
 resolved_at timestamptz,
 resolution_note text,
 created_at timestamptz not null default now(),
 check(resolved_by is null or resolved_by<>reporter_id)
);
create unique index community_adoption_report_open_unique on public.community_adoption_reports(listing_id,reporter_id) where status in ('pending','reviewing');
create index community_adoption_reports_status on public.community_adoption_reports(status,created_at);
alter table public.community_adoption_reports enable row level security;
revoke all on public.community_adoption_reports from public,anon,authenticated;
grant select on public.community_adoption_reports to service_role;

create or replace function public.community_report_adoption_listing(p_listing_id uuid,p_reason_code text,p_details text) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_id uuid; v_l public.community_adoption_listings%rowtype;
begin
 perform public.assert_current_member_active();
 if p_reason_code is null or p_reason_code not in ('unavailable','misleading','commercial_sale','impersonation','unsafe','privacy','other') or p_details is null or char_length(btrim(p_details)) not between 1 and 2000 then raise exception 'Choose a reason and describe the concern'; end if;
 select * into v_l from public.community_adoption_listings where id=p_listing_id for update;
 if not found or v_l.reviewed_at is null or v_l.status not in ('published','on_hold','adopted','withdrawn') then raise exception 'Listing report unavailable'; end if;
 if exists(select 1 from public.community_rescue_representatives where id=v_l.representative_id and member_id=v_actor) then raise exception 'Use your organisation workspace to update your listing'; end if;
 insert into public.community_adoption_reports(listing_id,reporter_id,reason_code,details) values(p_listing_id,v_actor,p_reason_code,btrim(p_details)) on conflict(listing_id,reporter_id) where status in ('pending','reviewing') do nothing returning id into v_id;
 if v_id is null then select id into v_id from public.community_adoption_reports where listing_id=p_listing_id and reporter_id=v_actor and status in ('pending','reviewing'); end if;
 return v_id;
end; $$;

create or replace function public.admin_community_list_adoption_reports(p_limit integer default 100) returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select coalesce(jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'conflict',true) else to_jsonb(x) end order by case x.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,x.created_at desc),'[]'::jsonb) into v_out from (
 select r.id,r.listing_id,r.reporter_id,r.reason_code,r.details,r.status,r.resolution_note,r.created_at,a.animal_name,a.status as listing_status,o.name as organisation_name,
 (r.reporter_id=v_actor or rr.member_id=v_actor or exists(select 1 from public.community_rescue_representatives rr2 where rr2.organisation_id=a.organisation_id and rr2.member_id=v_actor and rr2.status='approved')) as conflict
 from public.community_adoption_reports r join public.community_adoption_listings a on a.id=r.listing_id join public.community_rescue_organisations o on o.id=a.organisation_id join public.community_rescue_representatives rr on rr.id=a.representative_id
 order by case r.status when 'pending' then 0 when 'reviewing' then 1 else 2 end,r.created_at desc limit greatest(1,least(coalesce(p_limit,100),100)))x;
 return v_out;
end; $$;

create or replace function public.admin_community_resolve_adoption_report(p_report_id uuid,p_status text,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_r public.community_adoption_reports%rowtype; v_l public.community_adoption_listings%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_status is null or p_status not in ('reviewing','resolved','dismissed') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_r from public.community_adoption_reports where id=p_report_id for update;
 if not found or v_r.status not in ('pending','reviewing') then raise exception 'Open report unavailable'; end if;
 select * into v_l from public.community_adoption_listings where id=v_r.listing_id;
 if v_actor=v_r.reporter_id or exists(select 1 from public.community_rescue_representatives r where r.member_id=v_actor and (r.id=v_l.representative_id or (r.organisation_id=v_l.organisation_id and r.status='approved'))) then raise exception 'Independent Admin review required'; end if;
 update public.community_adoption_reports set status=p_status,resolved_by=case when p_status in ('resolved','dismissed') then v_actor end,resolved_at=case when p_status in ('resolved','dismissed') then clock_timestamp() end,resolution_note=btrim(p_reason) where id=p_report_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'adoption_report',p_report_id,p_status,btrim(p_reason));
end; $$;

create or replace function public.admin_community_withdraw_adoption_animal(p_id uuid,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid(); v_l public.community_adoption_listings%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Reason required'; end if;
 select * into v_l from public.community_adoption_listings where id=p_id for update;
 if not found or v_l.status not in ('pending','published','on_hold') then raise exception 'Listing unavailable'; end if;
 if exists(select 1 from public.community_rescue_representatives r where r.member_id=v_actor and (r.id=v_l.representative_id or (r.organisation_id=v_l.organisation_id and r.status='approved'))) then raise exception 'Independent Admin review required'; end if;
 update public.community_adoption_listings set status='withdrawn',review_reason=btrim(p_reason),updated_at=clock_timestamp() where id=p_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'adoption_listing',p_id,'safety_withdrawal',btrim(p_reason));
end; $$;

create or replace function public.admin_community_set_rescue_organisation_active(p_id uuid,p_active boolean,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare v_actor uuid:=auth.uid();
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_active is null or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 if exists(select 1 from public.community_rescue_representatives r where r.organisation_id=p_id and r.member_id=v_actor and r.status='approved') then raise exception 'Independent Admin review required'; end if;
 update public.community_rescue_organisations set active=p_active,source_checked_on=case when p_active then (clock_timestamp() at time zone 'Asia/Singapore')::date else source_checked_on end where id=p_id;
 if not found then raise exception 'Organisation unavailable'; end if;
 if not p_active then update public.community_adoption_listings set status='withdrawn',updated_at=clock_timestamp(),review_reason='Organisation directory entry withdrawn' where organisation_id=p_id and status in ('pending','published','on_hold'); end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'rescue_organisation',p_id,case when p_active then 'restored' else 'hidden' end,btrim(p_reason));
end; $$;

create or replace function public.admin_community_list_rescue_directory() returns jsonb language plpgsql security definer set search_path=pg_catalog,public as $$
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 return coalesce((select jsonb_agg(jsonb_build_object('id',o.id,'name',o.name,'website_url',o.website_url,'adoption_url',o.adoption_url,'active',o.active,'source_checked_on',o.source_checked_on) order by o.name) from public.community_rescue_organisations o),'[]'::jsonb);
end; $$;

revoke all on function public.community_report_adoption_listing(uuid,text,text),public.admin_community_list_adoption_reports(integer),public.admin_community_resolve_adoption_report(uuid,text,text),public.admin_community_withdraw_adoption_animal(uuid,text),public.admin_community_set_rescue_organisation_active(uuid,boolean,text),public.admin_community_list_rescue_directory() from public,anon;
grant execute on function public.community_report_adoption_listing(uuid,text,text),public.admin_community_list_adoption_reports(integer),public.admin_community_resolve_adoption_report(uuid,text,text),public.admin_community_withdraw_adoption_animal(uuid,text),public.admin_community_set_rescue_organisation_active(uuid,boolean,text),public.admin_community_list_rescue_directory() to authenticated;


-- Next applied migration

CREATE OR REPLACE FUNCTION public.admin_community_review_rescue_representative(p_id uuid, p_decision text, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_rep public.community_rescue_representatives%rowtype;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 if p_decision is null or p_decision not in ('approved','rejected','revoked') or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into v_rep from public.community_rescue_representatives where id=p_id for update;
 if not found or v_rep.member_id=v_actor or exists(select 1 from public.community_rescue_representatives r where r.organisation_id=v_rep.organisation_id and r.member_id=v_actor and r.status='approved') then raise exception 'Independent Admin review required'; end if;
 if not ((v_rep.status='pending' and p_decision in ('approved','rejected')) or (v_rep.status='approved' and p_decision='revoked')) then raise exception 'Application decision unavailable'; end if;
 if p_decision='approved' and (not public.community_member_eligible(v_rep.member_id) or not exists(select 1 from public.community_rescue_organisations where id=v_rep.organisation_id and active and allows_listings)) then raise exception 'Applicant or organisation unavailable'; end if;
 update public.community_rescue_representatives set status=p_decision,reviewed_by=v_actor,reviewed_at=clock_timestamp(),review_reason=btrim(p_reason),updated_at=clock_timestamp() where id=p_id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(v_actor,'rescue_representative',p_id,p_decision,btrim(p_reason));
end; $function$
;
CREATE OR REPLACE FUNCTION public.admin_community_adoption_queue(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog', 'public'
AS $function$
declare v_actor uuid:=auth.uid(); v_out jsonb;
begin
 perform public.assert_current_member_active(); if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised'; end if;
 select jsonb_build_object('representatives',coalesce((select jsonb_agg(case when x.conflict then jsonb_build_object('id',x.id,'status',x.status,'organisation_name',x.organisation_name,'conflict',true) else to_jsonb(x) end) from (select r.id,r.member_id,r.status,r.evidence,r.review_reason,r.created_at,o.name as organisation_name,o.website_url,(r.member_id=v_actor or exists(select 1 from public.community_rescue_representatives rr where rr.organisation_id=r.organisation_id and rr.member_id=v_actor and rr.status='approved')) as conflict from public.community_rescue_representatives r join public.community_rescue_organisations o on o.id=r.organisation_id order by case when r.status='pending' then 0 else 1 end,r.created_at desc limit greatest(1,least(coalesce(p_limit,100),100)))x),'[]'::jsonb),
 'animals',coalesce((select jsonb_agg(case when y.conflict then jsonb_build_object('id',y.id,'status',y.status,'organisation_name',y.organisation_name,'conflict',true) else to_jsonb(y) end) from (select a.id,a.animal_name,a.animal_species,a.age_description,a.sex,a.summary,a.suitability,a.health_disclosure,a.source_url,a.status,a.review_reason,a.created_at,a.expires_at,o.name as organisation_name,r.status as representative_status,(r.member_id=v_actor or exists(select 1 from public.community_rescue_representatives rr where rr.organisation_id=a.organisation_id and rr.member_id=v_actor and rr.status='approved')) as conflict from public.community_adoption_listings a join public.community_rescue_representatives r on r.id=a.representative_id join public.community_rescue_organisations o on o.id=a.organisation_id order by case when a.status='pending' then 0 else 1 end,a.created_at desc limit greatest(1,least(coalesce(p_limit,100),100)))y),'[]'::jsonb)) into v_out;
 return v_out;
end; $function$
;
