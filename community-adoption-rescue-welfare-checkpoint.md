# MyBuddy — Adoption, Rescue & Welfare checkpoint
20 December 2026 SGT. Three migrations applied to connected Supabase project. SQL archive community-adoption-rescue-welfare-2026-12-20.sql is a record, not a rerunnable installer. Development branch development/community-ai-screening; public production Pages/main unchanged.

## Launch model
- Adoption is a suitability/welfare decision made by the organisation, never FCFS, not a reservation or sale. MyBuddy does not collect adoption payments, process applications, adjudicate adoption outcomes, or promise rescue response. No Buddycoins for adoption.
- Curated directory of six official public reference links (not a MyBuddy partnership, sponsorship, or verified representative). AVS partner directory and first-party links checked; no external animal profiles, copyrighted photos, phone/address records or adoption fees copied. CWS is a public adoption board, not a shelter, and initial representative listing intake is disabled for it.
- Individual rehoming requests are directed to official responsible-rehoming channels initially; MyBuddy profiles require approved organisation representative. A MyBuddy representative application requires private evidence and independent Super Admin verification directly through an official organisation channel, not solely an asserted identity. No personal identity-document upload. Independent review required also for same-organisation Admin conflict. Revocation or restricted account hides affected listings.
- Approved representative submits animal name, species, estimated age, sex, summary, suitability/known health and behaviour considerations, HTTPS official organisation source link on exact approved host (no web redirect verification; Admin must inspect actual first-party page), authorisation and welfare attestations. Prevent duplicate active animal/source entries. No payment link/animal sale; all applications use organisation link. Independent Admin reviews and records reason before publication.
- Adoption profiles start with 30-day validity, hide automatically at deadline, can be paused, marked adopted, withdrawn, or confirmed still available by approved representative. New validity resets on confirmation. No auto renewal, no scheduled reminder yet. Photos stay on original source page for this initial version. No automatic AI screening of adoption content yet; manual moderation required.
- Private listing reports for unavailability, misleading information, sale/payment, impersonation, unsafe, privacy, other. Duplicate open report returns existing record. Independent Super Admin resolve/dismiss, withdraw listing, revoke representative, hide organisation. Hiding organisation closes existing live/pending/paused profiles; restoring link does not revive old assets. No automatic account penalty from a report.
- Reserved generic post categories adoption/rescue/welfare blocked from generic submission, generic approval and generic feed so dedicated process cannot be bypassed.

## Official source references checked (20 Dec 2026)
- https://avs.nparks.gov.sg/outreach/resources/partner-animal-groups/ — authoritative partner group directory.
- https://spca.org.sg/services/adoption/
- https://www.sosd.org.sg/adopt-a-dog/
- https://asdsingapore.com/
- https://www.catwelfare.org/adoptions/
- https://bunnywonderlandsg.com/adoption-info/
- https://www.hamstersociety.sg/faq
- https://avs.nparks.gov.sg/contact-us/ — 24-hour Animal Response Centre 1800 476 1600.
- https://spca.org.sg/ — emergency rescue 6287 5355 ext 9.
- https://avs.nparks.gov.sg/about-us/what-we-do/animal-cruelty-and-welfare/
- https://avs.nparks.gov.sg/pets/rehoming-a-pet/
- https://avs.nparks.gov.sg/pets/getting-a-pet/where-to-get-a-pet/adopting-from-an-animal-group/
These are referral resources, not claims that a group has joined MyBuddy. Welfare service availability and reference links need periodic review.

## Verification
- SQL verification: six directory records, filters dog 3/cat 2/rabbit 2/hamster 2, zero representatives/animal listings/reports. HTTPS source checks valid exact domain (www normalisation), reject deceptive suffix, userinfo, insecure scheme and backslash.
- Negative smoke tests: unauthenticated representative application, unapproved submission, generic adoption bypass, non-Admin private queue/reports/approval, nonexistent report blocked. Transaction-local active Super Admin empty queue and six-directory result verified; no real applications or reports created. All four tables RLS true, no direct anonymous/authenticated table access; public browse only curated JSON and active approved records.
- New HTML community-adoption-development.html with existing MyBuddy theme, links to/from Help & Sharing; static JS parse and unique IDs/static references checked. Actual browser/positive end-to-end representative onboarding, verification, publish/expire/reconfirm/adopt, report/privacy, multi-admin conflict and race tests pending. Existing security-definer, password protection and other RLS advisories remain. No production publication or new notifications enabled.
- No new funds, rewards or donation calculation. Existing kindness policy 20 Buddycoins/max 5 disabled pending test; 5% MyBuddy Gives Back remains as agreed.

## Next
Guide & Assistance Dogs; then Pet Stories and public-consent kindness recognition, MyBuddy Gives Back and editorial/news integration. Directory expansion, additional organisation intake and reminder workflows can be added later.
