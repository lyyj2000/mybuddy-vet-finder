-- Archive of applied migrations, 20 Dec 2026 SGT. Do not rerun as installer.
create table public.editorial_policy(
 singleton boolean primary key default true check(singleton),
 public_enabled boolean not null default false, shopify_sync_ready boolean not null default false,
 canonical_blog_root text not null default 'https://mybuddy.sg/blogs/pet-news/' check(canonical_blog_root='https://mybuddy.sg/blogs/pet-news/'),
 readiness_reference text,check(not public_enabled or (shopify_sync_ready and nullif(btrim(readiness_reference),'') is not null))
);
insert into public.editorial_policy(singleton) values(true);
create table public.editorial_source_consents(
 source_kind text not null check(source_kind in('pet_story','guide_story','kindness_story')),source_id uuid not null,source_revision int not null check(source_revision>0),
 member_id uuid not null references public.profiles(id) on delete restrict, consent_version int not null default 1 check(consent_version=1),
 granted_at timestamptz not null default clock_timestamp(),revoked_at timestamptz,
 primary key(source_kind,source_id,source_revision,member_id)
);
create index editorial_consent_member_idx on public.editorial_source_consents(member_id,granted_at desc);
create table public.editorial_articles(
 id uuid primary key default gen_random_uuid(),slug text not null unique check(slug~'^[a-z0-9]+(-[a-z0-9]+)*$' and char_length(slug) between 3 and 100),
 source_kind text not null check(source_kind in('editorial','pet_story','guide_story','kindness_story')),
 source_id uuid,source_revision int,
 category text not null check(category in('singapore','world','health','nutrition','technology','community','kindness')),
 title text not null check(char_length(btrim(title)) between 1 and 120),excerpt text not null check(char_length(btrim(excerpt)) between 1 and 240),
 body text not null check(char_length(btrim(body)) between 1 and 18000),
 seo_title text not null check(char_length(btrim(seo_title)) between 1 and 70),seo_description text not null check(char_length(btrim(seo_description)) between 1 and 160),
 source_links jsonb not null default '[]'::jsonb check(jsonb_typeof(source_links)='array'),
 cover_url text,cover_alt text,cover_rights_reference text,
 placement text not null default 'standard' check(placement in('lead','breaking','standard')),front_page_until date not null,
 editor_id uuid not null references public.profiles(id) on delete restrict,revision int not null default 1 check(revision>0),
 status text not null default 'draft' check(status in('draft','pending','rejected','approved','linked','withdrawal_pending','withdrawn')),
 reviewer_id uuid references public.profiles(id),reviewed_at timestamptz,review_note text,
 canonical_url text unique,shopify_article_ref text unique,blog_verified_by uuid references public.profiles(id),blog_verified_at timestamptz,blog_verification_note text,blog_published_at timestamptz,
 removal_verified_at timestamptz,removal_verified_by uuid references public.profiles(id),withdrawal_reason text,
 created_at timestamptz not null default clock_timestamp(),updated_at timestamptz not null default clock_timestamp(),
 check((source_kind='editorial' and source_id is null and source_revision is null) or (source_kind<>'editorial' and source_id is not null and source_revision>0)),
 check((cover_url is null and cover_alt is null and cover_rights_reference is null) or (cover_url is not null and char_length(btrim(cover_alt)) between 1 and 180 and char_length(btrim(cover_rights_reference)) between 1 and 1000 and (cover_url~'^https://cdn[.]shopify[.]com/s/files/' or cover_url~'^https://mybuddy[.]sg/cdn/shop/files/'))),
 check(reviewer_id is null or reviewer_id<>editor_id),check(blog_verified_by is null or blog_verified_by<>editor_id),
 check(status not in('approved','linked','withdrawal_pending') or (reviewer_id is not null and reviewed_at is not null)),
 check(status not in('linked','withdrawal_pending') or (canonical_url is not null and shopify_article_ref is not null and blog_verified_at is not null and blog_published_at is not null)),
 check(canonical_url is null or canonical_url='https://mybuddy.sg/blogs/pet-news/'||slug)
);
create unique index editorial_one_live_source on public.editorial_articles(source_kind,source_id,source_revision) where source_kind<>'editorial' and status<>'withdrawn';
create index editorial_articles_home_idx on public.editorial_articles(status,front_page_until,blog_published_at desc);
create table public.editorial_article_versions(
 article_id uuid not null references public.editorial_articles(id) on delete restrict,revision int not null,
 approved_snapshot jsonb not null,approved_by uuid not null references public.profiles(id),approved_at timestamptz not null default clock_timestamp(),
 primary key(article_id,revision)
);
alter table public.editorial_policy enable row level security;
alter table public.editorial_source_consents enable row level security;
alter table public.editorial_articles enable row level security;
alter table public.editorial_article_versions enable row level security;
revoke all on public.editorial_policy,public.editorial_source_consents,public.editorial_articles,public.editorial_article_versions from public,anon,authenticated;
grant select on public.editorial_policy,public.editorial_source_consents,public.editorial_articles,public.editorial_article_versions to service_role;

create function public.editorial_source_snapshot(p_kind text,p_id uuid,p_revision int) returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare v jsonb;
begin
 if p_kind='pet_story' then
  select jsonb_build_object('title',s.title,'body',s.body,'participants',jsonb_build_array(s.author_id),'published_at',s.published_at) into v from public.community_pet_stories s where s.id=p_id and s.revision=p_revision and s.status='published' and s.consent_revoked_at is null and public.community_member_eligible(s.author_id) and public.community_pet_story_photos_ready(s.id,s.revision,s.photo_count) and not exists(select 1 from public.community_pet_story_reports r where r.story_id=s.id and r.status in('pending','reviewing'));
 elsif p_kind='guide_story' then
  select jsonb_build_object('title',s.title,'body',s.body,'participants',jsonb_build_array(s.author_id),'published_at',s.published_at) into v from public.community_guide_stories s where s.id=p_id and s.revision=p_revision and s.status='published' and s.consent_revoked_at is null and public.community_member_eligible(s.author_id) and not exists(select 1 from public.community_guide_story_reports r where r.story_id=s.id and r.status in('pending','reviewing'));
 elsif p_kind='kindness_story' and p_revision=1 then
  select jsonb_build_object('title',n.public_title,'body',n.public_story,'participants',jsonb_build_array(n.nominator_id,n.nominee_id),'published_at',n.reviewed_at) into v from public.community_kindness_nominations n where n.id=p_id and n.general_invite_id is not null and n.status='approved' and n.public_story is not null and n.nominator_public_consent_at is not null and n.publicity_consent_at is not null and n.publicity_revoked_at is null and public.community_pair_eligible(n.nominator_id,n.nominee_id) and not exists(select 1 from public.community_kindness_story_reports r where r.nomination_id=n.id and r.status in('pending','reviewing'));
 end if;
 return v;
end; $$;
create function public.editorial_source_ready(p_kind text,p_id uuid,p_revision int) returns boolean language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare s jsonb;
begin
 if p_kind='editorial' then return p_id is null and p_revision is null;end if;
 s:=public.editorial_source_snapshot(p_kind,p_id,p_revision);if s is null then return false;end if;
 return not exists(select 1 from jsonb_array_elements_text(s->'participants') a(member) where not exists(select 1 from public.editorial_source_consents c where c.source_kind=p_kind and c.source_id=p_id and c.source_revision=p_revision and c.member_id=a.member::uuid and c.revoked_at is null));
end; $$;
create function public.editorial_assert_admin() returns void language plpgsql stable security definer set search_path=pg_catalog,public as $$
begin perform public.assert_current_member_active();if not public.has_admin_role(array['super_admin']) then raise exception 'Not authorised';end if;end; $$;
create function public.editorial_participant(p_kind text,p_id uuid,p_member uuid) returns boolean language sql stable security definer set search_path=pg_catalog,public as $$
select case p_kind when 'pet_story' then exists(select 1 from public.community_pet_stories s where s.id=p_id and s.author_id=p_member) when 'guide_story' then exists(select 1 from public.community_guide_stories s where s.id=p_id and s.author_id=p_member) when 'kindness_story' then exists(select 1 from public.community_kindness_nominations n where n.id=p_id and p_member in(n.nominator_id,n.nominee_id)) else false end;
$$;

create function public.community_my_editorial_consents() returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid();v jsonb;
begin if a is null then raise exception 'Authentication required';end if;
 select coalesce(jsonb_agg(jsonb_build_object('source_kind',c.source_kind,'source_id',c.source_id,'source_revision',c.source_revision,'granted_at',c.granted_at,'revoked_at',c.revoked_at) order by c.granted_at desc),'[]'::jsonb) into v from public.editorial_source_consents c where c.member_id=a;
 return v;
end; $$;
create function public.community_set_editorial_consent(p_kind text,p_id uuid,p_revision int,p_allow boolean) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); s jsonb;
begin
 if a is null or p_allow is null or p_kind is null or p_kind not in('pet_story','guide_story','kindness_story') then raise exception 'Authentication and valid editorial consent required';end if;
 perform pg_advisory_xact_lock(hashtextextended('editorial-source:'||p_kind||':'||p_id::text,0));
 if not public.editorial_participant(p_kind,p_id,a) then raise exception 'Story unavailable';end if;
 if p_allow then
  perform public.assert_current_member_active();s:=public.editorial_source_snapshot(p_kind,p_id,p_revision);
  if s is null or not (s->'participants' @> jsonb_build_array(a)) then raise exception 'Only an eligible current published story can be featured';end if;
  insert into public.editorial_source_consents(source_kind,source_id,source_revision,member_id) values(p_kind,p_id,p_revision,a)
  on conflict(source_kind,source_id,source_revision,member_id) do update set granted_at=clock_timestamp(),revoked_at=null;
 else
  update public.editorial_source_consents set revoked_at=coalesce(revoked_at,clock_timestamp()) where source_kind=p_kind and source_id=p_id and source_revision=p_revision and member_id=a;
  update public.editorial_articles set status='withdrawal_pending',withdrawal_reason='Member withdrew editorial permission; remove external blog article',updated_at=clock_timestamp() where source_kind=p_kind and source_id=p_id and source_revision=p_revision and status='linked';
  update public.editorial_articles set status='withdrawn',withdrawal_reason='Member withdrew editorial permission before publication',updated_at=clock_timestamp() where source_kind=p_kind and source_id=p_id and source_revision=p_revision and status in('draft','pending','rejected','approved');
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'editorial_consent',p_id,case when p_allow then 'granted' else 'withdrawn' end,'Cross-channel text reuse, story revision '||p_revision||'; permission v1');
end; $$;
create function public.editorial_valid_sources(p_sources jsonb) returns boolean language plpgsql stable set search_path=pg_catalog,public as $$
declare r jsonb; d date;
begin
 if p_sources is null or jsonb_typeof(p_sources)<>'array' or jsonb_array_length(p_sources)>10 then return false;end if;
 for r in select value from jsonb_array_elements(p_sources) loop
  if jsonb_typeof(r)<>'object' or jsonb_typeof(r->'url')<>'string' or jsonb_typeof(r->'publisher')<>'string' or jsonb_typeof(r->'title')<>'string' or jsonb_typeof(r->'checked_on')<>'string' or (r->>'url') !~ '^https://[^[:space:]@]+([/?#][^[:space:]]*)?$' or char_length(r->>'url')>1000 or char_length(btrim(r->>'publisher')) not between 1 and 160 or char_length(btrim(r->>'title')) not between 1 and 200 or (r->>'checked_on') !~ '^\d{4}-\d{2}-\d{2}$' then return false;end if;
  begin d:=(r->>'checked_on')::date;exception when others then return false;end;
  if d>(now() at time zone 'Asia/Singapore')::date then return false;end if;
 end loop;return true;
end; $$;
create function public.admin_editorial_candidates() returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare v jsonb;
begin perform public.editorial_assert_admin();
 select coalesce(jsonb_agg(to_jsonb(x) order by x.published_at desc),'[]'::jsonb) into v from (
  select 'pet_story'::text as source_kind,s.id as source_id,s.revision as source_revision,s.title,s.body,s.published_at from public.community_pet_stories s where public.editorial_source_ready('pet_story',s.id,s.revision) and not exists(select 1 from public.editorial_articles a where a.source_kind='pet_story' and a.source_id=s.id and a.source_revision=s.revision and a.status<>'withdrawn')
  union all select 'guide_story',s.id,s.revision,s.title,s.body,s.published_at from public.community_guide_stories s where public.editorial_source_ready('guide_story',s.id,s.revision) and not exists(select 1 from public.editorial_articles a where a.source_kind='guide_story' and a.source_id=s.id and a.source_revision=s.revision and a.status<>'withdrawn')
  union all select 'kindness_story',n.id,1,n.public_title,n.public_story,n.reviewed_at from public.community_kindness_nominations n where public.editorial_source_ready('kindness_story',n.id,1) and not exists(select 1 from public.editorial_articles a where a.source_kind='kindness_story' and a.source_id=n.id and a.source_revision=1 and a.status<>'withdrawn')
  order by published_at desc limit 100
 )x;return v;
end; $$;

create function public.admin_editorial_save(p_article_id uuid,p_slug text,p_source_kind text,p_source_id uuid,p_source_revision int,p_category text,p_title text,p_excerpt text,p_body text,p_seo_title text,p_seo_description text,p_source_links jsonb,p_cover_url text,p_cover_alt text,p_cover_rights_ref text,p_placement text,p_front_page_until date,p_submit boolean) returns uuid language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid(); v public.editorial_articles%rowtype;s jsonb;v_title text;v_body text; today date:=(now() at time zone 'Asia/Singapore')::date;
begin perform public.editorial_assert_admin();
 if p_source_kind is null or p_source_kind not in('editorial','pet_story','guide_story','kindness_story') or p_submit is null or p_front_page_until is null or p_front_page_until<today or p_front_page_until>today+31 or p_placement is null or p_placement not in('lead','standard','breaking') or (p_placement='breaking' and p_front_page_until>today+1) then raise exception 'Choose valid source and headline expiry (breaking: today or tomorrow; other: up to 31 days)';end if;
 if p_source_kind<>'editorial' then
  if p_source_id is null or p_source_revision is null then raise exception 'Choose approved community source';end if;
  perform pg_advisory_xact_lock(hashtextextended('editorial-source:'||p_source_kind||':'||p_source_id::text,0));
  if not public.editorial_source_ready(p_source_kind,p_source_id,p_source_revision) then raise exception 'Current source and all editorial consents required';end if;
  s:=public.editorial_source_snapshot(p_source_kind,p_source_id,p_source_revision);v_title:=s->>'title';v_body:=s->>'body';
  if p_category not in('community','kindness') or p_placement='breaking' then raise exception 'Community stories use Community or Kindness, not Breaking News';end if;
 else
  if p_source_id is not null or p_source_revision is not null then raise exception 'Editorial articles cannot attach a community source';end if;v_title:=btrim(p_title);v_body:=btrim(p_body);
 end if;
 if not public.editorial_valid_sources(p_source_links) or (p_source_kind='editorial' and jsonb_array_length(p_source_links)<1) then raise exception 'Add verified HTTPS source links, publishers, titles and checked dates';end if;
 if p_article_id is not null then
  select * into v from public.editorial_articles where id=p_article_id for update;
  if not found or v.editor_id<>a or v.status not in('draft','rejected','approved','withdrawn') or (v.canonical_url is not null and v.removal_verified_at is null) or v.source_kind<>p_source_kind or v.source_id is distinct from p_source_id or v.source_revision is distinct from p_source_revision or v.slug<>p_slug then raise exception 'Editable article unavailable; preserve slug/source and confirm external removal first';end if;
  update public.editorial_articles set revision=revision+1,category=p_category,title=v_title,excerpt=btrim(p_excerpt),body=v_body,seo_title=btrim(p_seo_title),seo_description=btrim(p_seo_description),source_links=p_source_links,cover_url=p_cover_url,cover_alt=p_cover_alt,cover_rights_reference=p_cover_rights_ref,placement=p_placement,front_page_until=p_front_page_until,status=case when p_submit then 'pending' else 'draft' end,reviewer_id=null,reviewed_at=null,review_note=null,canonical_url=null,shopify_article_ref=null,blog_verified_by=null,blog_verified_at=null,blog_verification_note=null,blog_published_at=null,removal_verified_at=null,removal_verified_by=null,withdrawal_reason=null,updated_at=clock_timestamp() where id=v.id returning * into v;
 else
  insert into public.editorial_articles(slug,source_kind,source_id,source_revision,category,title,excerpt,body,seo_title,seo_description,source_links,cover_url,cover_alt,cover_rights_reference,placement,front_page_until,editor_id,status)
  values(p_slug,p_source_kind,p_source_id,p_source_revision,p_category,v_title,btrim(p_excerpt),v_body,btrim(p_seo_title),btrim(p_seo_description),p_source_links,p_cover_url,p_cover_alt,p_cover_rights_ref,p_placement,p_front_page_until,a,case when p_submit then 'pending' else 'draft' end) returning * into v;
 end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'editorial_article',v.id,case when p_submit then 'submitted' else 'draft_saved' end,'Editorial revision '||v.revision);
 return v.id;
end; $$;
create function public.admin_editorial_review(p_article_id uuid,p_revision int,p_approve boolean,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid();v public.editorial_articles%rowtype;
begin perform public.editorial_assert_admin(); if p_approve is null or p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Reason required';end if;
 select * into v from public.editorial_articles where id=p_article_id for update;
 if not found or v.status<>'pending' or v.revision is distinct from p_revision then raise exception 'Pending revision unavailable';end if;
 if a=v.editor_id or public.editorial_participant(v.source_kind,v.source_id,a) then raise exception 'Independent Admin review required';end if;
 if p_approve and not public.editorial_source_ready(v.source_kind,v.source_id,v.source_revision) then raise exception 'Source or editorial consent no longer available';end if;
 if p_approve and not public.editorial_valid_sources(v.source_links) then raise exception 'Review current source references';end if;
 update public.editorial_articles set status=case when p_approve then 'approved' else 'rejected' end,reviewer_id=a,reviewed_at=clock_timestamp(),review_note=btrim(p_reason),updated_at=clock_timestamp() where id=v.id returning * into v;
 if p_approve then insert into public.editorial_article_versions(article_id,revision,approved_snapshot,approved_by) values(v.id,v.revision,to_jsonb(v),a);end if;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'editorial_article',v.id,case when p_approve then 'approved' else 'rejected' end,btrim(p_reason));
end; $$;

create function public.admin_editorial_blog_package(p_article_id uuid,p_revision int) returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare v public.editorial_articles%rowtype;
begin perform public.editorial_assert_admin();
 select * into v from public.editorial_articles where id=p_article_id and revision=p_revision and status in('approved','linked');
 if not found or not public.editorial_source_ready(v.source_kind,v.source_id,v.source_revision) then raise exception 'Approved consented editorial revision required';end if;
 return jsonb_build_object('article_id',v.id,'revision',v.revision,'title',v.title,'slug',v.slug,'excerpt',v.excerpt,'body',v.body,'seo_title',v.seo_title,'seo_description',v.seo_description,'category',v.category,'source_kind',v.source_kind,'source_links',v.source_links,'cover_url',v.cover_url,'cover_alt',v.cover_alt,'canonical_candidate','https://mybuddy.sg/blogs/pet-news/'||v.slug,'author',case when v.source_kind='editorial' then 'MyBuddy Editorial' else 'MyBuddy Community' end,'publish_ready',(select public_enabled and shopify_sync_ready from public.editorial_policy where singleton),'blog_published_at',v.blog_published_at);
end; $$;
create function public.admin_editorial_confirm_blog(p_article_id uuid,p_revision int,p_url text,p_shopify_ref text,p_published_at timestamptz,p_verification_note text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid();v public.editorial_articles%rowtype;
begin perform public.editorial_assert_admin();
 if not exists(select 1 from public.editorial_policy where singleton and public_enabled and shopify_sync_ready) then raise exception 'MyBuddy Shopify publishing and withdrawal integration not activated';end if;
 if p_shopify_ref is null or char_length(btrim(p_shopify_ref)) not between 1 and 160 or p_published_at is null or p_published_at>now() or p_verification_note is null or char_length(btrim(p_verification_note)) not between 1 and 2000 then raise exception 'Actual article reference, publication date and verification evidence required';end if;
 select * into v from public.editorial_articles where id=p_article_id for update;
 if not found or v.status<>'approved' or v.revision is distinct from p_revision or p_url is distinct from 'https://mybuddy.sg/blogs/pet-news/'||v.slug then raise exception 'Approved exact article and MyBuddy canonical URL required';end if;
 if a=v.editor_id or public.editorial_participant(v.source_kind,v.source_id,a) then raise exception 'Independent verification required';end if;
 if not public.editorial_source_ready(v.source_kind,v.source_id,v.source_revision) then raise exception 'Source or editorial consent no longer available';end if;
 update public.editorial_articles set status='linked',canonical_url=p_url,shopify_article_ref=btrim(p_shopify_ref),blog_verified_by=a,blog_verified_at=clock_timestamp(),blog_verification_note=btrim(p_verification_note),blog_published_at=p_published_at,updated_at=clock_timestamp() where id=v.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'editorial_article',v.id,'blog_verified',btrim(p_verification_note));
end; $$;
create function public.admin_editorial_withdraw(p_article_id uuid,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid();v public.editorial_articles%rowtype;
begin perform public.editorial_assert_admin();if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Reason required';end if;
 select * into v from public.editorial_articles where id=p_article_id for update;
 if not found or v.status in('withdrawn','withdrawal_pending') then raise exception 'Article unavailable';end if;
 update public.editorial_articles set status=case when canonical_url is not null then 'withdrawal_pending' else 'withdrawn' end,withdrawal_reason=btrim(p_reason),updated_at=clock_timestamp() where id=v.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'editorial_article',v.id,'withdrawal_requested',btrim(p_reason));
end; $$;
create function public.admin_editorial_confirm_removed(p_article_id uuid,p_reason text) returns void language plpgsql security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid();v public.editorial_articles%rowtype;
begin perform public.editorial_assert_admin();if p_reason is null or char_length(btrim(p_reason)) not between 1 and 2000 then raise exception 'External removal verification required';end if;
 select * into v from public.editorial_articles where id=p_article_id for update;
 if not found or v.canonical_url is null or not (v.status='withdrawal_pending' or (v.status='linked' and not public.editorial_source_ready(v.source_kind,v.source_id,v.source_revision))) then raise exception 'External removal not required';end if;
 if a=v.editor_id or public.editorial_participant(v.source_kind,v.source_id,a) then raise exception 'Independent Admin verification required';end if;
 update public.editorial_articles set status='withdrawn',removal_verified_at=clock_timestamp(),removal_verified_by=a,withdrawal_reason=coalesce(withdrawal_reason,'Source permission or safety no longer valid'),updated_at=clock_timestamp() where id=v.id;
 insert into public.community_moderation_log(actor_id,target_type,target_id,action,reason) values(a,'editorial_article',v.id,'blog_removal_verified',btrim(p_reason));
end; $$;

create function public.admin_editorial_overview() returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare a uuid:=auth.uid();v jsonb;
begin perform public.editorial_assert_admin();
 select jsonb_build_object('policy',(select to_jsonb(p) from public.editorial_policy p where singleton),'articles',coalesce((select jsonb_agg(to_jsonb(x) order by x.takedown_required desc,x.updated_at desc) from (
 select e.*,e.editor_id=a as own_article,public.editorial_participant(e.source_kind,e.source_id,a) as source_conflict,public.editorial_source_ready(e.source_kind,e.source_id,e.source_revision) as source_ready,
 (e.status='withdrawal_pending' or (e.status='linked' and not public.editorial_source_ready(e.source_kind,e.source_id,e.source_revision))) as takedown_required from public.editorial_articles e order by (e.status='withdrawal_pending' or (e.status='linked' and not public.editorial_source_ready(e.source_kind,e.source_id,e.source_revision))) desc,e.updated_at desc limit 200
 )x),'[]'::jsonb)) into v;return v;
end; $$;
create function public.editorial_homepage(p_limit int default 30) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select coalesce(jsonb_agg(to_jsonb(x) order by case x.placement when 'breaking' then 0 when 'lead' then 1 else 2 end,x.blog_published_at desc,x.id),'[]'::jsonb) from (
 select e.id,e.title,e.category,e.placement,e.canonical_url,e.cover_url,e.cover_alt,e.blog_published_at,e.front_page_until
 from public.editorial_articles e where e.status='linked' and e.front_page_until>=(now() at time zone 'Asia/Singapore')::date and public.editorial_source_ready(e.source_kind,e.source_id,e.source_revision)
 and exists(select 1 from public.editorial_policy p where singleton and public_enabled and shopify_sync_ready)
 order by case e.placement when 'breaking' then 0 when 'lead' then 1 else 2 end,e.blog_published_at desc,e.id limit greatest(1,least(coalesce(p_limit,30),60))
)x;
$$;
create function public.community_editorial_links(p_kind text) returns jsonb language sql stable security definer set search_path=pg_catalog,public as $$
select coalesce(jsonb_agg(jsonb_build_object('source_id',e.source_id,'source_revision',e.source_revision,'title',e.title,'excerpt',e.excerpt,'canonical_url',e.canonical_url) order by e.blog_published_at desc),'[]'::jsonb)
from public.editorial_articles e where p_kind in('pet_story','guide_story','kindness_story') and e.source_kind=p_kind and e.status='linked' and public.editorial_source_ready(e.source_kind,e.source_id,e.source_revision)
and exists(select 1 from public.editorial_policy p where singleton and public_enabled and shopify_sync_ready);
$$;

revoke all on function public.editorial_source_snapshot(text,uuid,integer),public.editorial_source_ready(text,uuid,integer),public.editorial_assert_admin(),public.editorial_participant(text,uuid,uuid),public.editorial_valid_sources(jsonb) from public,anon,authenticated,service_role;
revoke all on function public.editorial_homepage(integer),public.community_editorial_links(text) from public,anon,authenticated,service_role;
grant execute on function public.editorial_homepage(integer),public.community_editorial_links(text) to anon,authenticated;
revoke all on function public.community_my_editorial_consents(),public.community_set_editorial_consent(text,uuid,integer,boolean),public.admin_editorial_candidates(),public.admin_editorial_save(uuid,text,text,uuid,integer,text,text,text,text,text,text,jsonb,text,text,text,text,date,boolean),public.admin_editorial_review(uuid,integer,boolean,text),public.admin_editorial_blog_package(uuid,integer),public.admin_editorial_confirm_blog(uuid,integer,text,text,timestamptz,text),public.admin_editorial_withdraw(uuid,text),public.admin_editorial_confirm_removed(uuid,text),public.admin_editorial_overview() from public,anon,authenticated,service_role;
grant execute on function public.community_my_editorial_consents(),public.community_set_editorial_consent(text,uuid,integer,boolean),public.admin_editorial_candidates(),public.admin_editorial_save(uuid,text,text,uuid,integer,text,text,text,text,text,text,jsonb,text,text,text,text,date,boolean),public.admin_editorial_review(uuid,integer,boolean,text),public.admin_editorial_blog_package(uuid,integer),public.admin_editorial_confirm_blog(uuid,integer,text,text,timestamptz,text),public.admin_editorial_withdraw(uuid,text),public.admin_editorial_confirm_removed(uuid,text),public.admin_editorial_overview() to authenticated;

-- Validation hardening
create or replace function public.editorial_valid_sources(p_sources jsonb) returns boolean language plpgsql stable set search_path=pg_catalog,public as $$
declare r jsonb; d date;
begin
 if p_sources is null or jsonb_typeof(p_sources)<>'array' or jsonb_array_length(p_sources)>10 then return false;end if;
 for r in select value from jsonb_array_elements(p_sources) loop
  if jsonb_typeof(r)<>'object' or jsonb_typeof(r->'url') is distinct from 'string' or jsonb_typeof(r->'publisher') is distinct from 'string' or jsonb_typeof(r->'title') is distinct from 'string' or jsonb_typeof(r->'checked_on') is distinct from 'string' or (r->>'url') !~ '^https://[^[:space:]@]+([/?#][^[:space:]]*)?$' or char_length(r->>'url')>1000 or char_length(btrim(r->>'publisher')) not between 1 and 160 or char_length(btrim(r->>'title')) not between 1 and 200 or (r->>'checked_on') !~ '^\d{4}-\d{2}-\d{2}$' then return false;end if;
  begin d:=(r->>'checked_on')::date;exception when others then return false;end;
  if d>(now() at time zone 'Asia/Singapore')::date then return false;end if;
 end loop;return true;
end; $$;
alter table public.editorial_articles add constraint editorial_cover_complete check((cover_url is null and cover_alt is null and cover_rights_reference is null) or (cover_url is not null and cover_alt is not null and cover_rights_reference is not null));
alter table public.editorial_articles add constraint editorial_source_revision_complete check(source_kind='editorial' or source_revision is not null);
-- Verified production Community backlinks
alter table public.editorial_policy add column pet_stories_url text,add column guide_stories_url text,add column kindness_stories_url text,
add constraint editorial_verified_community_routes check(not public_enabled or (
pet_stories_url is not null and guide_stories_url is not null and kindness_stories_url is not null and pet_stories_url~'^https://(mybuddy[.]sg/|lyyj2000[.]github[.]io/mybuddy-vet-finder/)[^[:space:]]+$' and guide_stories_url~'^https://(mybuddy[.]sg/|lyyj2000[.]github[.]io/mybuddy-vet-finder/)[^[:space:]]+$' and kindness_stories_url~'^https://(mybuddy[.]sg/|lyyj2000[.]github[.]io/mybuddy-vet-finder/)[^[:space:]]+$'));
create or replace function public.admin_editorial_blog_package(p_article_id uuid,p_revision int) returns jsonb language plpgsql stable security definer set search_path=pg_catalog,public as $$
declare v public.editorial_articles%rowtype;
begin perform public.editorial_assert_admin();
 select * into v from public.editorial_articles where id=p_article_id and revision=p_revision and status in('approved','linked');
 if not found or not public.editorial_source_ready(v.source_kind,v.source_id,v.source_revision) then raise exception 'Approved consented editorial revision required';end if;
 return jsonb_build_object('article_id',v.id,'revision',v.revision,'title',v.title,'slug',v.slug,'excerpt',v.excerpt,'body',v.body,'seo_title',v.seo_title,'seo_description',v.seo_description,'category',v.category,'source_kind',v.source_kind,'source_links',v.source_links,'cover_url',v.cover_url,'cover_alt',v.cover_alt,'canonical_candidate','https://mybuddy.sg/blogs/pet-news/'||v.slug,'community_url',(select case v.source_kind when 'pet_story' then pet_stories_url when 'guide_story' then guide_stories_url when 'kindness_story' then kindness_stories_url end from public.editorial_policy where singleton),'author',case when v.source_kind='editorial' then 'MyBuddy Editorial' else 'MyBuddy Community' end,'publish_ready',(select public_enabled and shopify_sync_ready from public.editorial_policy where singleton),'blog_published_at',v.blog_published_at);
end; $$;