# MyBuddy Community — development foundation

Agreed purpose: **A little kindness can make a big difference.**

## Foundation (staged)
- All Passport holders are members without a second signup. Eligibility is derived from existing account + at least one pet Passport, regardless of tier. Existing suspended/deactivated status forbids participation; suspended accounts can read their own submissions while deactivated accounts cannot. Public reading does not require login.
- Private optional broad Singapore regional preferences (Central, East, North, North-East, West). Default: all Singapore; no GPS, postal code or home address collection. Region on each post is intentional and public.
- Help & Sharing: Give Away, Looking For, Need Help, Offer Help. Members submit free, non-commercial posts; every new post is pending until an active Super Admin other than the author approves. No auto-awards. Members may withdraw their own pending or approved posts; moderators may withdraw approved posts for a reason.
- No direct public read of submissions; public projection contains only reviewed text, category, region, and timestamp (plus random post ID). Moderator decisions recorded atomically. Reviewer must manually screen text for contact details, unsafe goods, scams, commercial requests, and consent; no claim of automatic redaction.
- Frontend uses existing Passport session and publishable API key. Moderation available from the Community page to authorized Super Admin; no separate Admin credentials. Production database is NOT modified.
- If the database migration is missing, the UI displays a clear unavailable state rather than fake content.
- THE KIND IN US campaign copy included. Real editorial submissions, member contact requests, reporting, notifications, and reward processing are next phases and are not yet enabled. No launch until those are implemented and tested.

## Next stages
1. Member-to-member responses with privacy, block/report and request acceptance; closure and moderation workload controls.
2. Adoption & Rescue, Pet Stories, Guide & Assistance Dogs (expression of interest through recognised organizations, no independent certification), Pet Events, Forum, and links to existing Click & Connect.
3. Kindness nominations and discretionary admin-awarded Buddycoins via the existing auditable ledger, separately from ordinary approved Forum contributions. Publish verified, consented stories in the front-page news. No competitions or minimum weekly output; keep a genuine editorial reserve.
4. MyBuddy Gives Back: intended 5% of MyBuddy sales for rescue & welfare; define eligible sales basis, refunds, donation frequency, recipients and accounting before implementation. Internal donation register, no public actual donation amount initially. Do not make donation claims before donations occur.
5. Integration tests, safety review, data retention and consent review, staging deployment, then launch sign-off.

## Before migration
Local database test: `npm install @electric-sql/pglite@0.3.15`, then `node tests/community_foundation.test.mjs` (disposable test baseline, no production connectivity). JavaScript syntax was checked; browser layout and full live integration still need verification.

Use a disposable staging database with the same existing schema and role functions. Apply `sql/community_foundation.sql` once (transactional; not a production migration). Do not rerun blindly. Verify grants/RLS via separate anonymous, ordinary authenticated, suspended, non-Passport, and Super Admin sessions. No new public privileges on existing Passport tables. Existing legacy Passport policies should be audited separately; this change doesn't harden them.

## Acceptance tests
- Logged-out user reads approved feed, no preferences, private submissions, or moderation history.
- A logged-in user without a pet Passport cannot create a submission or preferences.
- Owner of a Passport can save private preferences and submit pending post. Second member cannot read preferences, private pending posts, or history; direct insert to feed/history and status forging fail.
- Suspended/deactivated member cannot submit or change preferences/status; public feed remains publicly readable.
- Approved post appears exactly once; rejected/pending/withdrawn posts absent. Admin cannot approve own submission. Invalid transition, missing rejection/removal reason and duplicate approval rejected. Audit created for valid status changes.
- Owner can withdraw own pending/approved post, not another's. No Buddycoin transaction is generated.
- Test XSS-looking input as literal text and privacy rules at moderation. Test mobile keyboard, session expiry, backend unavailable, empty states and no false success.
- Public feed initially empty: seed only authentic, consented posts after approval. Avoid publishing contact details or exact location.
