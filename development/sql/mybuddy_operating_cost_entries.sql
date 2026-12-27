-- Additive, owner-only operating-cost ledger. Review and apply as a named Supabase migration.
-- No existing table, membership setting, function, reward or policy is changed.
begin;
create table public.mybuddy_operating_cost_entries (
  id uuid primary key default gen_random_uuid(),
  month date not null check (extract(day from month) = 1),
  category text not null check (category in (
    'budget','fixed_cost','variable_cost','payment_fee','gross_sales','refund',
    'contribution_due','contribution_paid'
  )),
  basis text not null check (basis in ('estimate','actual')),
  amount_sgd numeric(12,2) not null check (amount_sgd <> 0),
  item text not null check (char_length(btrim(item)) between 1 and 100),
  adjustment boolean not null default false,
  reason text check (reason is null or char_length(btrim(reason)) between 5 and 300),
  reference text check (reference is null or char_length(reference) <= 100),
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now(),
  constraint operating_cost_adjustment_reason check (
    (not adjustment and amount_sgd > 0 and reason is null)
    or (adjustment and reason is not null)
  ),
  constraint operating_cost_budget_basis check (category <> 'budget' or basis = 'estimate')
);
create index mybuddy_operating_cost_entries_month_created_idx
  on public.mybuddy_operating_cost_entries(month, created_at desc);
alter table public.mybuddy_operating_cost_entries enable row level security;
revoke all on public.mybuddy_operating_cost_entries from public, anon, authenticated;
grant select on public.mybuddy_operating_cost_entries to authenticated;
grant insert (id, month, category, basis, amount_sgd, item, adjustment, reason, reference)
  on public.mybuddy_operating_cost_entries to authenticated;
create policy owner_read_operating_cost_entries on public.mybuddy_operating_cost_entries
  for select to authenticated
  using ((select auth.uid()) is not null
    and (select public.has_admin_role(array['super_admin']::text[])));
create policy owner_append_operating_cost_entries on public.mybuddy_operating_cost_entries
  for insert to authenticated
  with check (created_by = (select auth.uid())
    and (select auth.uid()) is not null
    and (select public.has_admin_role(array['super_admin']::text[])));
-- No update/delete grants or policies. Corrections are explicit signed adjustment entries.
commit;
