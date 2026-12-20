begin;
create table public.pet_care_reminders (
 id uuid primary key default gen_random_uuid(),
 pet_id uuid not null references public.pets(id) on delete cascade,
 title text not null check (char_length(trim(title)) between 1 and 120),
 category text not null check (category in ('vaccination','checkup','medication','parasite','grooming','dental','weight','insurance','senior','custom')),
 due_date date not null,
 repeat_days integer check (repeat_days between 1 and 3660),
 completed_at timestamptz,
 created_at timestamptz not null default now()
);
create index pet_care_reminders_pet_due_idx on public.pet_care_reminders(pet_id,due_date);
alter table public.pet_care_reminders enable row level security;
revoke all on public.pet_care_reminders from public,anon,authenticated;
grant select,insert on public.pet_care_reminders to authenticated;
grant update(completed_at) on public.pet_care_reminders to authenticated;
create policy reminder_read on public.pet_care_reminders for select to authenticated using (exists(select 1 from public.pets p where p.id=pet_id and p.owner_id=(select auth.uid())));
create policy reminder_insert on public.pet_care_reminders for insert to authenticated with check (completed_at is null and public.is_current_member_active() and exists(select 1 from public.pets p where p.id=pet_id and p.owner_id=(select auth.uid())));
create policy reminder_complete on public.pet_care_reminders for update to authenticated using (completed_at is null and public.is_current_member_active() and exists(select 1 from public.pets p where p.id=pet_id and p.owner_id=(select auth.uid()))) with check (completed_at is not null and public.is_current_member_active() and exists(select 1 from public.pets p where p.id=pet_id and p.owner_id=(select auth.uid())));
create function public.pet_care_complete_trigger() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 new.completed_at := now();
 return new;
end; $$;
create trigger pet_care_completion_stamp before update of completed_at on public.pet_care_reminders for each row execute function public.pet_care_complete_trigger();
create function public.pet_care_next_occurrence() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if old.completed_at is null and new.completed_at is not null and new.repeat_days is not null then
 insert into public.pet_care_reminders(pet_id,title,category,due_date,repeat_days)
 values(new.pet_id,new.title,new.category,new.due_date + new.repeat_days,new.repeat_days);
 end if;
 return new;
end; $$;
create trigger pet_care_recurrence after update of completed_at on public.pet_care_reminders for each row execute function public.pet_care_next_occurrence();
revoke execute on function public.pet_care_complete_trigger(),public.pet_care_next_occurrence() from public,anon,authenticated;
commit;
