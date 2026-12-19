# Help & Sharing — Community AI screening development checkpoint

Date: 19 December 2026 (SGT)

This branch is for development only. Main / GitHub Pages were not changed.
Open community-screening-development.html from an appropriate test host (mybuddy.sg or lyyj2000.github.io), not as a live launch.

## Deployed Supabase components
- community-photo-validation v2: verifies member JWT via Auth and listing ownership. Static WebP container check, 1–3 registered photographs, <=512000 bytes and <=1200px; rejects unsupported/metadata/animation chunks. Not a full image decoder or safety certification.
- community-ai-screening v2: dedicated server secret, current claimed payload only, explicit member AI opt-in, structured response validation, request limits, retry/recovery, manual fallback, usage accounting. Provider settings are separate from deployment.
- A scheduled dispatch job runs every minute and exits without a network call while AI is disabled. Existing fallback/recovery jobs remain.
- Approval requires current disclaimer/category/declarations, validated cover photo, locked submitted revision, current screening and independent Admin decision. Bulk approval is limited to 25 passed jobs per action.
- Old submission and screening RPCs revoked from ordinary clients; use the draft/finalize RPCs in this preview instead.
- Browser re-encodes and resizes images to WebP; server independently checks container/header and restrictions. Photos remain private until approved active listing; signed URLs should be short-lived.
- Disclaimer version 2 incorporates the screening disclosure and remains inactive pending review. Members can select manual review. No live listing can finalize until the current disclaimer is activated.
- Existing Help & Sharing notification events remain disabled. No actual photos or paid API calls have been sent.

## Activation (do NOT perform until Jimmy confirms launch/privacy review)
1. Create a dedicated OpenAI project/API billing setup, usage alert and restricted API key; never paste credentials into chat or source.
2. In Supabase Edge Functions Secrets set OPENAI_API_KEY, COMMUNITY_AI_MODEL (test a currently supported configured vision model), COMMUNITY_AI_WORKER_SECRET (random >=32 characters), COMMUNITY_AI_WORKER_ENABLED=false, and optional COMMUNITY_AI_INPUT_USD_PER_MILLION and COMMUNITY_AI_OUTPUT_USD_PER_MILLION using verified model rates. Cost ledger is approximate and ignores cached-input discounts; missing rates remain unpriced.
3. In Supabase Vault store the same random dispatch secret as community_ai_worker_secret. Do not hardcode it into cron or SQL source.
4. Review draft disclaimer v2 including photo processing disclosure; use a controlled test setup and approved wording. Keep production disabled until approval.
5. Verify synthetic/test-account uploads/compression, cross-account access denial, validation, stale replacements, submission, manual review and independent publication. Verify account restrictions, actual provider compatibility, billing, mock/real responses and provider privacy settings. Do not use real member photos for initial tests.
6. For paid screening activation, change Edge secret COMMUNITY_AI_WORKER_ENABLED to true and database community_ai_settings.enabled to true only after configuration and approval.
7. Confirm one test screening results in expected status and usage cost, with no automatic publication. After testing, turn off settings if required. Never merge development UI to main before review.

## Verification completed
- Database: worker claim and dispatch return disabled, zero usage attempts, private 512000-byte WebP bucket, expected triggers enabled, validation table RLS, service-only worker RPC grants, legacy member routes revoked.
- SQL no-auth requests to finalization, Admin queue and photo validation rejected; unknown photo not visible; invalid screening attempt returns no payload.
- Local static WebP tests: valid lossy, lossless and alpha images passed; oversized dimensions, truncated bytes, >512000 bytes and EXIF chunk rejected.
- Local mocked worker checks: unauthorized, unconfigured, disabled and no-member-token paths; structured passing result, token/cost ledger inputs and provider 429 failure handling passed.
- Development HTML JS syntax check passed. No interactive browser, real member upload, actual AI provider call, scheduler dispatch with secrets or live publication tested.
- Security advisor reported no critical issues; warning-level public RPCs require intended access review, and project-wide leaked-password protection is disabled.

## Remaining unrelated Community work
Private collection coordination, broader Trust & Safety/restriction automation, physical storage cleanup, live notifications, Say Thank You, kindness recognition/Buddycoins, broader Community pillars and final testing. This checkpoint concerns the screening portion; it is not a launch authorization.
