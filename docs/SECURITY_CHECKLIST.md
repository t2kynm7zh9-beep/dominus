# DOMINUS — security and release checklist

This is a release gate. A checked box must be supported by a repeatable test or operational evidence; source code alone is not proof of safe operation.

## Current staging controls observed

- RLS is enabled on the core profile, consent, relationship, ruleset, request and Roulette tables inspected in staging.
- The browser uses a publishable Supabase key; privileged AI credentials are held server-side.
- The Intelligence Edge Function requires JWT verification and checks age assurance, separate AI consent and a server-side daily quota.
- Relationship, task, chat, ruleset and Roulette state transitions use database policies/triggers/RPCs.
- The database schema includes blocks, reports and moderation lifecycle tables.
- These observations are not an independent security audit and do not prove every policy or edge case is correct.
- The staging Security Advisor currently reports seven RLS-enabled tables without direct policies: `age_assurance`, `intelligence_usage`, `relationship_presence_preferences`, `roulette_activity_pool`, `roulette_ready`, `roulette_responses` and `user_presence`. Current table grants show no privileges for `anon` or `authenticated`; these are internal-only tables, not client-readable. Keep them policy-free unless a specific client use case is approved.
- The advisor reports 62 callable `SECURITY DEFINER` functions for authenticated users. A focused staging audit found all 62 reference `auth.uid()` and pin `search_path`; none failed either check. This does not replace per-function authorization review. Do not blanket-revoke or convert them: review each function's caller requirements, body, grants and authorization checks individually, especially moderator-only operations and participant-bound Roulette/task/ruleset transitions. No `SECURITY DEFINER` function in this audit was executable by `anon`.

## Required before public launch

- [ ] Document and approve the proportionality of the current 18+ self-declaration for DOMINUS's adult-only service. If the legal/risk assessment requires stronger assurance, integrate a trusted provider with signed callbacks, expiry and replay protection; retain only the minimum age-threshold result.
- [ ] Review all SQL migrations and SECURITY DEFINER functions with a PostgreSQL/Supabase security specialist.
- [ ] Verify RLS is enabled on every sensitive table and no anonymous role can read user data.
- [ ] Test grants, RLS and state transitions with two independent authenticated accounts and an unauthenticated client.
- [ ] Test withdrawn consent, expired age assurance, both directions of blocking, paused/ended relationships and stale sessions.
- [ ] Test relationship-scoped online presence in two browsers: only an opted-in Top or Ubestemt participant appears online; a Sub/Slave cannot publish; role changes revoke old opt-ins; blocking and clearing the heartbeat hide the indicator. Automated pgTAP coverage checks the database rules, but browser-level verification remains required.
- [ ] Complete the full two-account private-gallery lifecycle matrix, including role changes, explicit lock expiry/revocation, ended relationships and withdrawn age assurance. The focused browser test currently verifies that an unrelated authenticated account cannot read gallery metadata or download the private Storage object; pgTAP covers role-based sharing, block, age-assurance and relationship-state rules. Verify that no public or long-lived signed image URLs are created.
- [ ] Test chat invitations, closure, message access and abuse controls.
- [ ] Test ruleset and Roulette acceptance/decline/stop flows from both participants' devices. The task lifecycle is covered by the two-account browser test below.
- [x] Verify Sub/Slave pause and end actions through the DYNAMIC UI. A UI authorization mismatch was fixed in commit `d4a4c31`; both actions passed in the two-account browser test in run `49011054603`.
- [ ] Add message/report rate limits, abuse monitoring and operational moderator staffing.
- [ ] Define retention, account deletion, data export, backups, restore and incident response.
- [ ] Complete GDPR Article 9/legal basis review, privacy notices, consent versioning and DPIA.
- [ ] Review AI provider data controls, retention/logging and processor terms.
- [ ] Complete accessibility and mobile end-to-end review.
- [ ] Obtain independent security review and documented release approval.

## Latest repeatable CI evidence (12 December 2026)

- [x] GitHub Actions run `49011407186` on commit `9705ec878d043b3585fc3b753dba3b3ee6adb25d`: frontend syntax, Intelligence Edge Function type-check, database tests and both two-account browser tests passed.
- [x] pgTAP suite: 47 files and 783 assertions passed (`Result: PASS`).
- [x] Two independent authenticated browser contexts completed real signup and confirmed that an unrelated authenticated account cannot read private gallery metadata or download the private Storage object.
- [x] The browser run verified the standalone Help tab and its navigation shortcuts without opening chat, including six-tab layout at 390px mobile width.
- [x] The browser run submitted a profile report through the ordinary user-facing report dialog.
- [x] The browser run verified private boundary drafts, both directions of activated partner sharing, and immediate partner-view removal after consent withdrawal.
- [x] The same browser run completed direct Connect invitation, relationship acceptance, task creation, realtime inbox delivery, acceptance, response note, completion, decline and sender-side realtime updates.
- [x] The browser run confirmed that a relationship-only profile photo remains available after general gallery sharing is withdrawn.
- [x] The browser run confirmed that Sub/Slave can pause and end their own relationship from DYNAMIC without Top approval.
- [x] pgTAP verified the latest Ubestemt gallery symmetry and Roulette availability without personal boundary profiles.
- [x] The local Supabase Auth email configuration uses the current `auth.email.enabled` key; the latest clean-stack run no longer emits the deprecated `enable_signup` warning.
- [ ] The full product-wide two-account matrix and the operational/legal release gates below remain open.

## Expanded two-account checks — passed 13 December 2026

- [x] PR #22 head `8f84f002dfd1da4f2443b7c092efe4038c3c6596`, GitHub Actions run `49142374711`: all jobs passed, including frontend syntax, Intelligence Edge Function checks, generated development bootstrap parity, full pgTAP, private-gallery isolation and the two-account relationship/task browser test.
- [x] The relationship/task browser test passed 36 checks using two independent authenticated accounts. It covered mobile navigation and standalone Help; exact-ID Connect; accepted relationship and Realtime chat; online-presence permissions; private physical Roulette privacy and decline; report submission; private and activated boundary lists plus withdrawal; task create/accept/respond/complete/decline; consent withdrawal, block, relationship exit; durable post-unblock denial; gallery owner deletion; and relationship-only profile photos.
- [x] The separate private-gallery browser test confirmed that an unrelated authenticated account cannot read another user's gallery metadata or download the private Storage object.
- [x] The exit-safety regression test now verifies that a non-participant cannot end another user's relationship. It passed as part of the full pgTAP suite on this head.

These results validate the current release-candidate migration sequence on an isolated CI Supabase database. They do not prove that the live staging database has the same schema, resolve migration-history provenance gaps, or authorize deployment.

## Two-account test matrix

Use independent accounts A and B plus an unauthenticated browser:
- Anonymous access to private profile, consent, chat, task and relationship records is denied.
- A cannot create/publish a profile without an active server-recorded 18+ declaration and active profile consent. Confirm the selected assurance level is appropriate for the service before public launch.
- B sees A only when A is visible, eligible and not blocked in either direction.
- A cannot read B's private consent, age-assurance or report records.
- A cannot alter moderation outcomes or another user's state.
- A Connect invitation does not create a relationship; recipient acceptance creates exactly one active relationship and its private chat. Verify no second chat-acceptance step exists.
- Either participant can close chat, pause/end a relationship or stop an accepted Roulette activity.
- A task or ruleset proposal is not active until the assigned recipient explicitly accepts it.
- Online presence is relationship-scoped and opt-in; a block in either direction or a cleared/expired heartbeat hides the indicator, and no last-active history is exposed.
- Decline, withdrawal or stop does not trigger a penalty or consequence.
- Withdrawn AI consent blocks further generation immediately.

## Operational release gates

Do not invite real users until age assurance, legal/DPIA, moderation, rate limiting, retention/deletion, incident response, backups/restore, monitoring, accessibility, two-account E2E and independent security review are complete.


## Latest repeatable staging evidence (10 December 2026)

- [x] GitHub Actions run `48633081171`: frontend syntax, Intelligence Edge Function type-check, generated development bootstrap and full pgTAP database suite passed.
- [x] Playwright created two fresh accounts through the real signup flow in separate authenticated browser contexts. Account A uploaded a private gallery image; account B could not read Account A's gallery metadata or download the private Storage object.
- [x] Staging verification confirmed `request_chat_help(uuid)` is absent, the point-action and gallery-access RPCs exist, the private-gallery visibility guard exists, and the gallery metadata and Storage policies are present.
- [x] The 62 authenticated-callable SECURITY DEFINER functions passed the focused `auth.uid()` and pinned `search_path` checks.
- [ ] The 10 December browser run itself was a focused gallery-isolation test. The broader 12 December run above adds Help, report, boundary-list, task and pause/end flows, but online presence, full chat/Roulette/ruleset lifecycle, bidirectional blocks, role changes and remaining edge states still need additional browser coverage.
- [ ] Enable Supabase Auth compromised-password protection in the project dashboard before public release.
- [ ] Replace the current 18+ self-declaration with an appropriately assessed trusted age-assurance solution before public release.
