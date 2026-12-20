-- MyBuddy Community | development only. Do not apply to production before review.
-- Requires existing profiles, pets, member_account_status, is_current_member_active(), has_admin_role(text[]).
begin;

create schema if not exists community_internal;
revoke all on schema community_internal from public, anon, authenticated;
grant usage on schema community_internal to authenticated;

-- Suspended accounts may read their own data, but deactivated accounts may not.
-- Only the current caller's status is queried; schema is not exposed to PostgREST.
create function community_internal.can_read_own()
returns boolean language sql stable security definer set search_path = ''
as $$
  select auth.uid() is not null and not exists (
    select 1 from public.member_account_status s
    where s.user_id=auth.uid() and s.account_status='deactivated'
  );
$$;
revoke all on function community_internal.can_read_own() from public, anon, authenticated;
grant execute on function community_internal.can_read_own() to authenticated;

create function public.community_is_passport_member()
returns boolean language sql stable security invoker set search_path = ''
as $$
  select auth.uid() is not null
    and coalesce(auth.jwt()->>'is_anonymous','false') <> 'true'
    and exists (select 1 from public.profiles p where p.id=auth.uid())
    and exists (select 1 from public.pets p where p.owner_id=auth.uid());
$$;
revoke all on function public.community_is_passport_member() from public, anon, authenticated;
grant execute on function public.community_is_passport_member() to authenticated;

create function public.community_can_participate()
returns boolean language sql stable security invoker set search_path = ''
as $$
  select public.community_is_passport_member() and public.is_current_member_active();
$$;
revoke all on function public.community_can_participate() from public, anon, authenticated;
grant execute on function public.community_can_participate() to authenticated;

create table public.community_preferences (
  user_id uuid primary key default auth.uid() references auth.users(id) on delete cascade,
  region text not null default 'all' check(region in ('all','central','east','north','north-east','west')),
  local_participation boolean not null default false,
  check (not local_participation or region <> 'all')
);
alter table public.community_preferences enable row level security;
revoke all on public.community_preferences from public, anon, authenticated;
grant select on public.community_preferences to authenticated;
grant insert(region,local_participation), update(region,local_participation) on public.community_preferences to authenticated;
create policy community_preferences_read on public.community_preferences for select to authenticated using (user_id=(select auth.uid()) and (select community_internal.can_read_own()));
create policy community_preferences_insert on public.community_preferences for insert to authenticated with check (user_id=(select auth.uid()) and (select public.community_can_participate()));
create policy community_preferences_update on public.community_preferences for update to authenticated using (user_id=(select auth.uid()) and (select public.community_can_participate())) with check (user_id=(select auth.uid()) and (select public.community_can_participate()));

create table public.community_posts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  category text not null check(category in ('give','looking','need','offer')),
  region text not null default 'all' check(region in ('all','central','east','north','north-east','west')),
  title text not null check(char_length(btrim(title)) between 5 and 100),
  body text not null check(char_length(btrim(body)) between 15 and 1800),
  consent_to_publish boolean not null check(consent_to_publish),
  status text not null default 'pending' check(status in ('pending','approved','rejected','withdrawn')),
  review_note text check(char_length(review_note)<=500),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);
create index community_posts_author_idx on public.community_posts(author_id,created_at desc);
create index community_posts_queue_idx on public.community_posts(created_at) where status='pending';
alter table public.community_posts enable row level security;
revoke all on public.community_posts from public, anon, authenticated;
grant select on public.community_posts to authenticated;
grant insert(category,region,title,body,consent_to_publish), update(status,review_note) on public.community_posts to authenticated;
create policy community_posts_read on public.community_posts for select to authenticated
using ((author_id=(select auth.uid()) and (select community_internal.can_read_own())) or ((select public.is_current_member_active()) and (select public.has_admin_role(array['super_admin']::text[]))));
create policy community_posts_insert on public.community_posts for insert to authenticated
with check (author_id=(select auth.uid()) and (select public.community_can_participate()) and status='pending' and reviewed_at is null and review_note is null);
create policy community_posts_owner_withdraw on public.community_posts for update to authenticated
using (author_id=(select auth.uid()) and (select public.community_can_participate()) and status in ('pending','approved'))
with check (author_id=(select auth.uid()) and status='withdrawn' and (select public.community_can_participate()));
create policy community_posts_admin_review on public.community_posts for update to authenticated
using ((select public.is_current_member_active()) and (select public.has_admin_role(array['super_admin']::text[])))
with check ((select public.is_current_member_active()) and (select public.has_admin_role(array['super_admin']::text[])));

-- Deliberately no author ID, account details, or private review notes on this public projection.
create table public.community_feed (
  id uuid primary key references public.community_posts(id) on delete cascade,
  category text not null,
  region text not null,
  title text not null,
  body text not null,
  published_at timestamptz not null
);
alter table public.community_feed enable row level security;
revoke all on public.community_feed from public, anon, authenticated;
grant select on public.community_feed to anon, authenticated;
create policy community_feed_public_read on public.community_feed for select to anon, authenticated using (true);
create index community_feed_recent_idx on public.community_feed(published_at desc);

create table public.community_moderation_history (
  id uuid primary key default gen_random_uuid(),
  post_id uuid not null references public.community_posts(id) on delete cascade,
  actor_id uuid references auth.users(id) on delete set null,
  old_status text not null,
  new_status text not null,
  reason text,
  occurred_at timestamptz not null default now()
);
alter table public.community_moderation_history enable row level security;
revoke all on public.community_moderation_history from public, anon, authenticated;
grant select on public.community_moderation_history to authenticated;
create policy community_history_admin_read on public.community_moderation_history for select to authenticated
using ((select public.is_current_member_active()) and (select public.has_admin_role(array['super_admin']::text[])));
create index community_history_post_idx on public.community_moderation_history(post_id,occurred_at desc);

-- Private trigger synchronizes public feed and audit in the very same transaction.
-- Never executable as a public RPC. Only authenticated, explicitly authorized transitions.
create function community_internal.moderate_post()
returns trigger language plpgsql security definer set search_path = ''
as $$
declare
  actor uuid := auth.uid();
  admin_ok boolean;
  owner_ok boolean;
begin
  if actor is null or not public.is_current_member_active() then
    raise exception 'Active member required' using errcode='42501';
  end if;
  admin_ok := public.has_admin_role(array['super_admin']::text[]);
  owner_ok := actor=old.author_id and public.community_can_participate();
  if new.status=old.status then raise exception 'Status must change'; end if;
  if new.status='withdrawn' and old.status in ('pending','approved') and owner_ok then
    new.review_note := null;
  elsif admin_ok and actor<>old.author_id and (
    (old.status='pending' and new.status in ('approved','rejected'))
    or (old.status='approved' and new.status='withdrawn')
  ) then
    if new.status<>'approved' and coalesce(char_length(btrim(new.review_note)),0)<3 then
      raise exception 'Review reason required';
    end if;
  else
    raise exception 'Community status transition not allowed' using errcode='42501';
  end if;
  new.reviewed_at := now();
  if new.status='approved' then
    insert into public.community_feed(id,category,region,title,body,published_at)
    values(old.id,old.category,old.region,old.title,old.body,now());
  else
    delete from public.community_feed where id=old.id;
  end if;
  insert into public.community_moderation_history(post_id,actor_id,old_status,new_status,reason)
  values(old.id,actor,old.status,new.status,new.review_note);
  return new;
end;
$$;
revoke all on function community_internal.moderate_post() from public, anon, authenticated;
create trigger community_post_moderation before update on public.community_posts for each row execute function community_internal.moderate_post();

commit;
