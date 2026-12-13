# MyBuddy Trust & Safety Monitoring — implementation plan

Status: design and database foundation prepared on branch `feature/click-connect-safety-feedback`. Not deployed to production.

## Operating principles
- Monitor platform events continuously and in scheduled batches.
- Generate explainable signals and deduplicated alerts.
- Risk scores are triage aids, not proof of misconduct.
- Human Admin review is required for enforcement decisions.
- Apply narrowly scoped, reversible protective controls only for clearly defined security threats.
- Keep sensitive event details private to authorised Admins and trusted server-side services.

## Detection areas
1. Fraud and Buddycoin/referral abuse.
2. Harassment, repeated unwanted contact and safety reports.
3. Authentication anomalies and possible account takeover.
4. Click & Connect GPS and meetup reward anomalies.
5. Spam, fake profiles and platform misuse.
6. Cross-account coordination and suspicious account networks.

## Database foundation
Migration `supabase/migrations/202612130001_trust_safety_foundation.sql` introduces:
- `security_rules`: configurable rule catalogue.
- `security_events`: event stream and evidence references.
- `member_risk_scores`: current explainable triage score.
- `security_alerts`: deduplicated Admin alerts.
- `security_cases`: investigation workflow.
- `security_action_log`: immutable-style action history.

RLS grants read access only to Admin/Super Admin. No client-side write policies are created; event ingestion and workflow writes must use trusted server-side functions/Edge Functions.

## Integration work still required
- Authentication event ingestion from Supabase Auth logs/hooks, without exposing raw credentials or unnecessary personal data.
- Server-side event emitters for referral claims, token transactions, connect requests, GPS confirmations, member reports, bookings and account changes.
- Scheduled rule evaluation and score recalculation (pg_cron or Supabase scheduled Edge Function).
- Admin Trust & Safety Centre UI: alert queue, severity filters, member risk profile, case assignment, evidence, notes, outcomes and action audit.
- Notification delivery to authorised Admins.
- Retention, access logging, rate limits, false-positive review and monitoring of the monitoring pipeline itself.

## Risk bands (initial proposal; calibrate in testing)
- 0–29 low; 30–59 medium; 60–79 high; 80–100 critical.
Do not auto-suspend solely on score. Use the score to prioritise investigation and document reasons.

## Scaling
Use indexed event tables, bounded time windows, deduplication keys, batched background jobs and partitioning/retention when volume justifies it. Evaluate account-network signals across relationships rather than treating each account in isolation.

## Safety and privacy
Use hashed IP/device indicators where feasible, coarse location only when necessary, explicit retention limits and role-based access. Do not infer misconduct from a single location change, shared network, device, complaint or rating. Support correction, review and false-positive closure.
