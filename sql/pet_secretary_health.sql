begin;
create table public.pet_health_observations (
 id uuid primary key default gen_random_uuid(),
 pet_id uuid not null references public.pets(id) on delete cascade,
 observed_on date not null,
 weight_kg numeric check(weight_kg > 0 and weight_kg <= 300),
 appetite text check(appetite in ('usual','less','more','none')),
 drinking text check(drinking in ('usual','less','more','none')),
 mobility text check(mobility in ('usual','reduced','difficulty')),
 notes text check(char_length(notes)<=1000),
 created_at timestamptz not null default now(),
 check(weight_kg is not null or appetite is not null or drinking is not null or mobility is not null or nullif(trim(notes),'') is not null)
);
create index pet_health_observations_pet_date on public.pet_health_observations(pet_id,observed_on desc);
alter table public.pet_health_observations enable row level security;
revoke all on public.pet_health_observations from public,anon,authenticated;
grant select,insert,delete on public.pet_health_observations to authenticated;
create policy health_read on public.pet_health_observations for select to authenticated using(exists(select 1 from public.pets p where p.id=pet_id and p.owner_id=(select auth.uid())));
create policy health_insert on public.pet_health_observations for insert to authenticated with check(public.is_current_member_active() and exists(select 1 from public.pets p where p.id=pet_id and p.owner_id=(select auth.uid())));
create policy health_delete on public.pet_health_observations for delete to authenticated using(public.is_current_member_active() and exists(select 1 from public.pets p where p.id=pet_id and p.owner_id=(select auth.uid())));
commit;
