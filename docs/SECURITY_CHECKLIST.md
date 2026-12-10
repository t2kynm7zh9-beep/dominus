# DOMINUS — security and release checklist

This is a release gate. A checked box must be supported by a repeatable test or operational evidence; source code alone is not proof of safe operation.

## Current staging controls observed

- RLS is enabled on the core profile, consent, relationship, ruleset, request and Roulette tables inspected in staging.
- The browser uses a publishable Supabase key; privileged AI credentials are held server-side.
- The Intelligence Edge Function requires JWT verification and checks age assurance, separate AI consent and a server-side daily quota.
- Relationship, task, chat, ruleset and Roulette state transitions use database policies/triggers/RPCs.
- The database schema includes blocks, reports and moderation lifecycle tables.
- These observations are not an independent security audit and do not prove every policy or edge case is correct.
- The staging Security Advisor currently reports five RLS-enabled tables without direct policies: `age_assurance`, `intelligence_usage`, `roulette_activity_pool`, `roulette_ready` and `roulette_responses`. Current grants show these tables are accessible only to `service_role`, not `anon` or `authenticated`; confirm this is intentional and add explicit policies only if a client-side use case is approved.
- The advisor also reports 20 callable `SECURITY DEFINER` functions. Several are deliberate guarded RPCs or internal helpers. Do not blanket-revoke or convert them: review each function's caller requirements, body, grants, fixed `search_path`, and authorization checks individually. In particular, verify moderator-only operations and participant-bound Roulette/task/ruleset transitions.

## Required before public launch

- [ ] Document and approve the proportionality of the current 18+ self-declaration for DOMINUS's adult-only service. If the legal/risk assessment requires stronger assurance, integrate a trusted provider with signed callbacks, expiry and replay protection; retain only the minimum age-threshold result.
- [ ] Review all SQL migrations and SECURITY DEFINER functions with a PostgreSQL/Supabase security specialist.
- [ ] Verify RLS is enabled on every sensitive table and no anonymous role can read user data.
- [ ] Test grants, RLS and state transitions with two independent authenticated accounts and an unauthenticated client.
- [ ] Test withdrawn consent, expired age assurance, both directions of blocking, paused/ended relationships and stale sessions.
- [ ] Test relationship-scoped online presence in two browsers: only an opted-in Top or Ubestemt participant appears online; a Sub/Slave cannot publish; role changes revoke old opt-ins; blocking and clearing the heartbeat hide the indicator. Automated pgTAP coverage checks the database rules, but browser-level verification remains required.
- [ ] Test private galleries with two independent accounts: owners always retain access to their own gallery; role-based default sharing is correct; explicit lock/unlock is relationship-scoped; role changes reset prior decisions; ended relationships, blocks and withdrawn age assurance revoke partner access; storage downloads are denied immediately after revocation. Verify that no public or long-lived signed image URLs are created.
- [ ] Test chat invitations, closure, message access and abuse controls.
- [ ] Test task, ruleset and Roulette acceptance/decline/stop flows from both participants' devices.
- [ ] Add message/report rate limits, abuse monitoring and operational moderator staffing.
- [ ] Define retention, account deletion, data export, backups, restore and incident response.
- [ ] Complete GDPR Article 9/legal basis review, privacy notices, consent versioning and DPIA.
- [ ] Review AI provider data controls, retention/logging and processor terms.
- [ ] Complete accessibility and mobile end-to-end review.
- [ ] Obtain independent security review and documented release approval.

## Two-account test matrix

Use independent accounts A and B plus an unauthenticated browser:
- Anonymous access to private profile, consent, chat, task and relationship records is denied.
- A cannot create/publish a profile without an active server-recorded 18+ declaration and active profile consent. Confirm the selected assurance level is appropriate for the service before public launch.
- B sees A only when A is visible, eligible and not blocked in either direction.
- A cannot read B's private consent, age-assurance or report records.
- A cannot alter moderation outcomes or another user's state.
- A match does not grant chat access until a chat invitation is accepted.
- Either participant can close chat, pause/end a relationship or stop an accepted Roulette activity.
- A task or ruleset proposal is not active until the assigned recipient explicitly accepts it.
- Online presence is relationship-scoped and opt-in; a block in either direction or a cleared/expired heartbeat hides the indicator, and no last-active history is exposed.
- Decline, withdrawal or stop does not trigger a penalty or consequence.
- Withdrawn AI consent blocks further generation immediately.

## Operational release gates

Do not invite real users until age assurance, legal/DPIA, moderation, rate limiting, retention/deletion, incident response, backups/restore, monitoring, accessibility, two-account E2E and independent security review are complete.
