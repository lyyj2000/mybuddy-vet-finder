# MyBuddy — Private collection, gratitude and kindness recognition
19 December 2026 (SGT). Supabase migrations applied. Development branch: development/community-ai-screening. Production GitHub Pages/main not changed.

## Private collection
- Only current giver and accepted/reserved seeker with active accounts, eligible pairing and an unexpired deadline may read/send. All accesses are server checked. Waiting-list, expired, completed, released, restricted and disconnected members cannot open the thread. New reservation uses a separate response ID/thread. No profile phone/address automatically displayed.
- Text only, 500 characters/message, 15 per participant per reservation (30 total max), 5 per participant per minute. Client message UUID deduplicates retries. No free public chat, media or attachments. Recommend a safe public collection point and avoiding sensitive information.
- Super Admin may inspect message evidence only through an open interaction-specific safety report with a reason, independent of participants/reporter. Each access recorded in moderation log. No publicly exposed message history; content kept for safety evidence pending retention policy approval (not physically deleted on reservation closure).
- In-app-only neutral notification template/event staged disabled. Payload includes IDs, not message contents. UI refreshes while open every 10 seconds, clears on access failure/close/logout. Screenshots and already displayed content cannot be recalled.

## Thanks and kindness
- Seeker may send one optional preset thank-you after giver confirms completed collection and pair remains eligible. Three friendly messages; no free-form thank-you, public score or automatic reward.
- Seeker may separately nominate giver for kindness once per completed response with private story of up to 1000 characters. No public name, story or identifying data is published; publicity permission workflow remains future work. Independent Super Admin reviews pending nominations with mandatory reason and moderation history. No self/participant review, approval blocked on unresolved safety report or restricted/disconnected pair.
- Giver sees approved recognition and eligible thank-you; nominator can see status of own nomination. Notifications are staged disabled.

## Buddycoin integration
- Separate evidence-bound award RPC, existing community_rewards and token_transactions, profile wallet/lifetime balances, atomic transaction, one unique award per nomination and reference, recipient advisory lock, Singapore calendar monthly cap, Super Admin approval + audit reason, independent review, active account and safety guard.
- Jimmy confirmed 20 Buddycoins per approved kindness nomination, maximum 5 awards per recipient per Singapore calendar month (100 Buddycoins maximum). Policy now configured in Supabase but disabled pending consolidated testing. No direct API mutation. Existing generic award_tokens() unchanged. No Buddycoin is issued on thanks or recognition approval; separate award action only when policy enabled. Award policy must be agreed and explicitly configured prior to launch.

## Verification
- Three migrations succeeded, new private tables have RLS and no direct anonymous/authenticated table access. All new client RPCs deny anonymous execute; login, scope, and role checks enforced in body; security-definer functions fixed search_path.
- Live SQL smoke checks rejected unauthenticated read/write/thanks, non-existent conversation read/write/thanks/nomination, oversized message, non-admin evidence/list/recognition and reward. Active Super Admin policy-read and disabled-award gate checked in a transaction-local auth context without creating real activity. Zero message, thanks, nomination, reward or sharing coin ledger records; no payouts.
- Development HTML JavaScript parses, IDs unique, references resolved. Source checks only, not browser interaction test.
- Supabase advisor completed security/performance/health. Existing password leak protection disabled, RLS policy performance warnings and intentional callable SECURITY DEFINER RPC warnings remain. No claim of complete security audit.
- Still need end-to-end testing using actual controlled test members, including FCFS promotion/concurrency, blocked conversation access and refresh, one-time/deduplication positive cases, recognition and payout using disabled/in-test policy. AI, launch disclaimer and new sharing notifications remain disabled.

## Upcoming
Reward amount and monthly cap agreed and configured; retain disabled until consolidated testing. Then Adoption, Rescue & Welfare, Guide & Assistance Dogs, Pet Stories, MyBuddy Gives Back (5% confirmed), front-page newsletter/editorial integration. Public kindness recognition requires explicit consent workflow, no automatic publication.

## Reward-policy confirmation — 19 December 2026 SGT
- Migration `community_confirm_kindness_reward_20_cap_5` applied: 20 Buddycoins, 5 awards/month, enabled=false. Verified zero sharing-kindness ledger/reward records. Development UI shows configured values and disabled status. No payout was made.
