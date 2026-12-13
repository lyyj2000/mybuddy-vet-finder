-- MyBuddy Trust & Safety Foundation
-- Prepared for review on feature/click-connect-safety-feedback.
-- This migration is intentionally NOT applied to production.
begin;

create table if not exists public.security_rules (
  id uuid primary key default gen_random_uuid(),
  rule_key text not null unique,
  category text not null check (category in ('fraud','abuse','login_security','click_connect','platform_misuse','account_security')),
  title text not null,
  description text not null,
  severity text not null default 'medium' check (severity in ('low','medium','high','critical')),
  score_weight integer not null default 0 check (score_weight between 0 and 100),
  threshold_config jsonb not null default '{}'::jsonb,
  enabled boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.security_events (
  id uuid primary key default gen_random_uuid(),
  member_id uuid references auth.users(id) on delete set null,
  actor_user_id uuid references auth.users(id) on delete set null,
  event_type text not null,
  category text not null check (category in ('fraud','abuse','login_security','click_connect','platform_misuse','account_security','system')),
  source_table text,
  source_record_id text,
  occurred_at timestamptz not null default now(),
  ip_hash text,
  device_fingerprint_hash text,
  coarse_location text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists security_events_member_time_idx on public.security_events(member_id, occurred_at desc);
create index if not exists security_events_type_time_idx on public.security_events(event_type, occurred_at desc);
create index if not exists security_events_category_time_idx on public.security_events(category, occurred_at desc);

create table if not exists public.member_risk_scores (
  member_id uuid primary key references auth.users(id) on delete cascade,
  score integer not null default 0 check (score between 0 and 100),
  band text generated always as (
    case when score >= 80 then 'critical'
         when score >= 60 then 'high'
         when score >= 30 then 'medium'
         else 'low' end
  ) stored,
  signal_count integer not null default 0,
  last_calculated_at timestamptz not null default now(),
  score_version integer not null default 1,
  updated_at timestamptz not null default now()
);

create table if not exists public.security_alerts (
  id uuid primary key default gen_random_uuid(),
  member_id uuid references auth.users(id) on delete set null,
  rule_id uuid references public.security_rules(id) on delete set null,
  category text not null check (category in ('fraud','abuse','login_security','click_connect','platform_misuse','account_security','system')),
  severity text not null check (severity in ('low','medium','high','critical')),
  title text not null,
  summary text not null,
  evidence jsonb not null default '{}'::jsonb,
  dedupe_key text,
  status text not null default 'open' check (status in ('open','acknowledged','investigating','resolved','dismissed','false_positive')),
  assigned_admin uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index if not exists security_alerts_status_severity_time_idx on public.security_alerts(status, severity, created_at desc);
create index if not exists security_alerts_member_time_idx on public.security_alerts(member_id, created_at desc);
create unique index if not exists security_alerts_open_dedupe_idx on public.security_alerts(dedupe_key)
  where dedupe_key is not null and status in ('open','acknowledged','investigating');

create table if not exists public.security_cases (
  id uuid primary key default gen_random_uuid(),
  alert_id uuid references public.security_alerts(id) on delete set null,
  member_id uuid references auth.users(id) on delete set null,
  status text not null default 'open' check (status in ('open','investigating','awaiting_information','closed','dismissed')),
  outcome text check (outcome in ('no_action','warning','restriction','suspended','restored','referred')),
  assigned_admin uuid references auth.users(id) on delete set null,
  summary text not null,
  findings text,
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists security_cases_member_time_idx on public.security_cases(member_id, created_at desc);
create index if not exists security_cases_status_time_idx on public.security_cases(status, created_at desc);

create table if not exists public.security_action_log (
  id uuid primary key default gen_random_uuid(),
  case_id uuid references public.security_cases(id) on delete set null,
  alert_id uuid references public.security_alerts(id) on delete set null,
  actor_user_id uuid references auth.users(id) on delete set null,
  target_user_id uuid references auth.users(id) on delete set null,
  action text not null,
  reason text not null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create index if not exists security_action_log_target_time_idx on public.security_action_log(target_user_id, created_at desc);

alter table public.security_rules enable row level security;
alter table public.security_events enable row level security;
alter table public.member_risk_scores enable row level security;
alter table public.security_alerts enable row level security;
alter table public.security_cases enable row level security;
alter table public.security_action_log enable row level security;

-- Only authorised Admins can read monitoring data. No member-facing access.
drop policy if exists security_rules_admin_read on public.security_rules;
create policy security_rules_admin_read on public.security_rules for select to authenticated
  using (public.has_admin_role(array['admin','super_admin']::text[]));
drop policy if exists security_events_admin_read on public.security_events;
create policy security_events_admin_read on public.security_events for select to authenticated
  using (public.has_admin_role(array['admin','super_admin']::text[]));
drop policy if exists member_risk_scores_admin_read on public.member_risk_scores;
create policy member_risk_scores_admin_read on public.member_risk_scores for select to authenticated
  using (public.has_admin_role(array['admin','super_admin']::text[]));
drop policy if exists security_alerts_admin_read on public.security_alerts;
create policy security_alerts_admin_read on public.security_alerts for select to authenticated
  using (public.has_admin_role(array['admin','super_admin']::text[]));
drop policy if exists security_cases_admin_read on public.security_cases;
create policy security_cases_admin_read on public.security_cases for select to authenticated
  using (public.has_admin_role(array['admin','super_admin']::text[]));
drop policy if exists security_action_log_admin_read on public.security_action_log;
create policy security_action_log_admin_read on public.security_action_log for select to authenticated
  using (public.has_admin_role(array['admin','super_admin']::text[]));

-- Writes are deliberately server-side only (service role / trusted backend).
-- Do not add client INSERT/UPDATE/DELETE policies for these tables.

insert into public.security_rules (rule_key,category,title,description,severity,score_weight,threshold_config)
values
 ('referral_burst','fraud','Unusual referral burst','Detect unusually concentrated referral creation or reward claims.','medium',25,'{"window_minutes":1440,"requires_network_analysis":true}'::jsonb),
 ('buddycoin_velocity','fraud','Unusual Buddycoin earning velocity','Detect reward accrual outside expected earning patterns.','high',35,'{"window_minutes":1440,"compare_to_program_limits":true}'::jsonb),
 ('repeat_meetup_pair','click_connect','Repeated meetup reward pattern','Review repeated reward claims involving the same pair or coordinated accounts.','medium',20,'{"requires_pair_history":true}'::jsonb),
 ('gps_pattern_anomaly','click_connect','GPS confirmation anomaly','Flag implausible or repeated GPS confirmation patterns for review.','high',35,'{"requires_location_quality_checks":true}'::jsonb),
 ('login_failure_burst','login_security','Repeated failed login attempts','Detect repeated failed authentication attempts and possible credential attacks.','high',35,'{"window_minutes":15,"threshold":"configurable"}'::jsonb),
 ('account_takeover_pattern','account_security','Possible account takeover','Correlate unusual session, password reset and account-change events.','critical',60,'{"requires_auth_event_integration":true}'::jsonb),
 ('repeated_safety_reports','abuse','Repeated safety reports','Identify multiple independently submitted safety reports for review.','high',40,'{"requires_report_quality_review":true}'::jsonb),
 ('platform_submission_spam','platform_misuse','Repeated platform submissions','Detect unusually repetitive or high-volume submissions.','medium',20,'{"window_minutes":60,"threshold":"configurable"}'::jsonb)
on conflict (rule_key) do nothing;

commit;
