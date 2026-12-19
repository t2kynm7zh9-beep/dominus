> **Godkendt rettelse – 19. december 2026:** Ældre historiske afsnit nedenfor kan beskrive Help-sikkerhedspause som tilgængelig for begge deltagere eller som gensidig genoptagelse. Det er ikke længere gældende. Den aktuelle regel er: Kun Top kan aktivere og genoptage sikkerhedspausen; hvis begge relationens roller er ubestemte, kan begge deltagere gøre det. Fast rolle som Bund kan hverken aktivere eller genoptage. Bunds rettigheder til at afslå opgaver, blokere, rapportere, trække samtykke tilbage og afslutte relationen er uændrede. Se `docs/BETA0_STATUS.md` for den autoritative aktuelle strategi og status.

## Exact-head CI confirmation — blocked relationship exit regression — 18 December 2026

**Release decision remains NOT READY. PR #22 remains Draft and unmerged.**

- Exact candidate code/test head: `e60275794ec23b2d009c2fb634a3bfe5b754ccf4`.
- Push workflow [50395248417](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/50395248417) and pull-request workflow [50395253940](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/50395253940) both completed successfully on this exact head; all three jobs passed in each workflow.
- Both database jobs passed **55 pgTAP files / 996 assertions**, generated development bootstrap parity (171 ordered migrations), and the forward-only migration baseline check (140 new migrations; no existing migration modified or deleted).
- All three independent-browser scenarios passed in both workflows: private-gallery isolation, relationship/task lifecycle, and three-account Connect discovery. The relationship/task scenario explicitly verified that Sub/Slave can withdraw consent, report, block Top, and then end the relationship through the actual UI while the silence timer remains active. Connect verified role-specific interest filtering, reciprocal Match, and no automatic relationship/chat creation.
- A preceding PR workflow on the prior candidate head had exposed a failure in the blocked relationship-exit UI assertion. Test-only diagnostics were added on this head; the failure was not reproduced in either exact-head workflow. Because the diagnostic RPC trace only emits on failure, the intermittent cause is not conclusively identified. Keep the strict exit assertion; do not weaken it.
- This is clean-install CI against an isolated local Supabase stack. It does not prove live staging schema parity or authorize deployment.
- The live staging migration ledger remains **124 rows / 122 distinct names**, with duplicate names `refine_chat_history_rls` and `remove_chat_help_bypass`. The current candidate contains 171 ordered migrations. The older 14 December reconciliation report must be refreshed against this exact tree before any migration mapping is approved.
- Live Auth leaked-password protection and other Auth/operational settings, the semantic review of authenticated-callable SECURITY DEFINER functions, legal/privacy/DPIA/age-assurance/moderation sign-off, backup/incident readiness, and real-device two-account rehearsal remain release gates. Do not upgrade the Supabase plan solely for leaked-password protection; record the Free-plan limitation and explicitly approve compensating controls before real-user beta.
- No live staging DDL, grants, migration ledger, data, Auth setting, `main`, or production resource was changed.

---

## Exact-head Connect swipe regression resolved — 16 December 2026

**Release decision remains NOT READY. PR #22 remains Draft and unmerged.**

- Candidate head: `391debd37df9739615680b0b7bc17ff502a01be2`.
- The Connect swipe handler now captures the active pointer on the card during pointerdown. This keeps pointerup delivery stable while swipe feedback transforms the card and visual layer.
- Exact-head workflow [49910192513](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/49910192513) completed successfully. All three jobs passed: frontend syntax, Intelligence type-check, and database tests.
- The database job passed the full pgTAP suite and all three independent-browser scenarios: private-gallery isolation, relationship/task lifecycle, and Connect discovery/swipe/role-interest matching.
- The regression was fixed in application code and the strict Connect browser assertion remains enabled. No expected behavior was weakened.
- This remains clean-install CI against an isolated local Supabase stack. It does not prove live staging migration/schema parity or authorize deployment.
- No live staging DDL, grants, migration ledger, data, Auth setting, `main`, or production resource was changed.

---

## Exact-head CI confirmation — candidate f24eadb — 15 December 2026

**Decision remains NOT READY for closed beta. PR #22 remains Draft and unmerged.**

- Exact PR #22 head: `f24eadbe60fac4d90687f5fb8be7e0493dbc24cc`, targeting `staging`.
- Push workflow `49642086172` and pull-request workflow `49642093757` both completed successfully; all three jobs passed in each run (database tests, frontend syntax, Intelligence function check).
- Both database jobs completed **53 database test files** successfully (`All tests successful`). The PR run also confirmed the **136 new forward-only migration** baseline check; no existing migration was modified or deleted.
- Both runs passed three separate two-account browser scenarios: private-gallery isolation, relationship/task lifecycle, and Connect discovery. The Connect scenario includes persistent left-swipe, incoming slave-interest filtering, reciprocal Match, and no automatic relationship/chat creation.
- This remains validation against a fresh isolated local Supabase stack. It does not prove that the 167 candidate migrations have been safely reconciled with the 124-row live staging ledger, nor does it authorize deployment.
- Outstanding release gates remain migration provenance and native schema-only parity; per-function authorization review; live Auth settings including leaked-password protection; backups/monitoring/incident response; legal/privacy/DPIA/age-assurance/moderation sign-off; and real-device two-account rehearsal.
- No live staging DDL, grants, migration ledger, data, Auth setting, `main`, or production resource was changed.

---

## Latest exact-head CI and release decision — 15 December 2026, 19:45 UTC

**Decision: NOT READY for closed beta. Keep PR #22 Draft and unmerged.**

- Exact candidate head: `c1150ec0e3bed40a37b1ddeaf07208c635e125d9` on `release-candidate/staging-clean-2026-12-13`, targeting `staging`.
- Push workflow [49629586081](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/49629586081) and PR workflow [49629601624](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/49629601624) both completed successfully. All three jobs passed in each workflow: database tests, frontend syntax, and Intelligence function check.
- The database job passed generated-bootstrap parity, the 136-new-forward-only-migration baseline check, the complete pgTAP suite, migration immutability on the PR event, and both two-account browser scenarios. The browser logs explicitly report PASS for private-gallery metadata/Storage isolation and the relationship/task lifecycle.
- The relationship/task browser scenario exercised two separately authenticated accounts, standalone Help, six-tab mobile navigation at 390px, direct Connect invitation, relationship chat and realtime delivery, role-governed online presence, private physical Roulette, reports, boundary draft/share/withdrawal, task accept/complete/decline, Help safety pause and mutual resumption, consent withdrawal, block/relationship exit, durable revocation after unblock, gallery deletion, and relationship-only profile photos.
- Candidate migration tree: **167** SQL migration files. Live staging ledger: **124** rows / **122** distinct names; **5** exact version matches; **50** candidate filenames without a normalized ledger-name match; **5** ledger names without candidate source files; and **2** duplicated ledger names (`refine_chat_history_rls`, `remove_chat_help_bypass`). These are provenance/name discrepancies, not proof that SQL effects are missing or equivalent. Do not repair migration history or apply migrations based on counts.
- Live staging project is `ACTIVE_HEALTHY` on PostgreSQL 17.12. Supabase security checks still report leaked-password protection disabled and 62 SECURITY DEFINER functions executable by authenticated users (none by anon in the current inventory). The latter is a review signal, not automatically a vulnerability; each callable function and its callers still needs semantic authorization review.
- Outstanding release gates: migration provenance and native schema-only parity; semantic review of authenticated-callable SECURITY DEFINER functions; Auth settings (including leaked-password protection, email confirmation, redirects, rate limits); backups/monitoring/incident response; age-assurance wording and legal/privacy/DPIA/retention/moderation sign-off; and a real iPhone two-account rehearsal plus controlled private beta operations.

CI validates the candidate on a clean, isolated local Supabase stack. It does **not** prove live staging schema parity or authorize deployment. No live staging DDL, grants, migration ledger, data, Auth setting, `main`, or production resource was changed.


---

# Current release decision — 15 December 2026

**Decision: NOT READY for closed beta. Keep PR #22 draft and unmerged.** The current application/security candidate head `86ca6c31cc4701857175362079b5953a06c66d67` passed both push workflow `49584153373` and pull-request workflow `49584181315`; all three jobs passed in both workflows. The database job passed **53 pgTAP files / 972 assertions**, generated-bootstrap parity, migration immutability on the PR event, private-gallery isolation in two authenticated browsers, and the relationship/task lifecycle in two authenticated browsers. Frontend syntax and Intelligence type-check also passed.

### Live staging SECURITY DEFINER inventory — read-only, 15 December 2026

A fresh catalog-only audit of DOMINUS-STAGING (project ref utbuyvkivhedzbvbgvvg) found **97 SECURITY DEFINER functions** across application and platform schemas. This is the total function inventory; it is not the same as the earlier count of 62 functions executable by authenticated.

- **62** are executable by authenticated; all 62 function bodies contain a direct auth.uid() reference.
- **0** are executable by anon.
- **70** of the 97 bodies contain a direct auth.uid() reference overall.
- All 97 have an explicit function-level search_path: 92 use the empty path, three use pg_catalog, and two Vault functions use pg_catalog, pg_temp.
- The two Vault functions are not executable by anon or authenticated. Platform/trigger helpers without direct auth.uid() are not automatically user-facing endpoints; their invocation context and trigger/RPC callers still require review.

This is a metadata and source-text inventory, **not** a semantic authorization audit. A textual auth.uid() match does not prove that every branch checks the correct participant, relationship, status, consent, or resource ownership. The individual review of the 62 authenticated-callable functions and their callers remains open. No SQL, grants, function definitions, Auth settings, or data were changed by this inspection.

### Help safety pause — implemented and CI-validated in the candidate

The Help area now has a participant-initiated safety pause separate from the ordinary Top-governed pause:

- Either participant, including fixed-role Sub/Slave, can activate it from Help.
- The relationship changes to `paused`, so existing pause gates stop relationship activities and pending/accepted Roulette work.
- Neither participant can resume it alone. One participant requests resumption; the other must explicitly confirm.
- The requester can withdraw their own pending resumption request.
- Ordinary pause/resume authority is unchanged. DYNAMIC identifies a safety pause distinctly and does not offer a unilateral Top resume action.
- Either participant retains independent block, report, consent-withdrawal, and relationship-exit rights.

Database test `help_safety_pause_test.sql` covers the authority metadata, activation, mutual resumption, self-approval denial, request withdrawal, and relationship exit. The two-account browser scenario verifies the Help entry point, both-party safety pause, DYNAMIC's no-unilateral-resume state, request withdrawal, and explicit confirmation.

The first browser iteration exposed a stale/ambiguous relationship-card assertion. The UI now refreshes DYNAMIC when opened, each relationship card exposes its stable relationship ID for precise state identification, and the final two-account push and PR workflows pass. This was fixed in the candidate; no test was weakened.

This remains clean-install CI on an isolated local Supabase stack. It does **not** prove live staging has received these migrations or authorize deployment. Migration provenance and native schema-only parity remain open. No live staging DDL, grants, Auth setting, migration ledger, data, `main`, or production resource was changed.

---

# Current release decision — 14 December 2026

**Decision: NOT READY for closed beta. Keep PR #22 draft and unmerged.** Latest application/security code head `ce2d526348253f406e16041f572ce36f1a1dd440` passed both push workflow `49407584409` and pull-request workflow `49407594423`; all three jobs passed in both workflows. The PR database job reports 51 pgTAP files / 949 tests, migration immutability, generated-bootstrap parity, private-gallery isolation in two authenticated browsers, and the two-account relationship/task lifecycle browser scenario. The two browser scenarios passed, including Help/navigation, Connect/chat/realtime, online visibility, private physical Roulette, boundary-list withdrawal, task lifecycle, consent withdrawal, block/exit, durable revocation after unblock, and relationship-only profile photos.

The CI result validates the candidate on an isolated local Supabase stack only. It does not deploy candidate SQL or establish live staging parity. The current read-only staging inventory is 124 migration-ledger rows / 122 distinct names; candidate source now has 162 migration files; 117 normalized names are shared, 45 candidate filenames have no ledger-name match, five ledger names have no candidate source filename, two names are duplicated, and only five exact version matches were found. The ledger stores applied SQL in `statements text[]`; see `docs/MIGRATION_RECONCILIATION_2026-12-14.md` for the detailed body comparison. Do not repair the ledger or apply migrations based on name/version counts.

## Exact-head and migration-provenance update — 14 December 2026

The latest code head above is independently green on both push and PR workflows. The PR browser log confirms 949 successful pgTAP tests across 51 files. This is a clean-install candidate test, not a live staging upgrade test.

A fresh read-only inventory confirms:
- Candidate branch: 162 migration files.
- Live staging ledger: 124 rows / 122 distinct names.
- 117 normalized names are shared; 45 candidate filenames have no normalized ledger-name match; five ledger names have no candidate source filename; two ledger names are duplicated (`refine_chat_history_rls` and `remove_chat_help_bypass`).
- Only five candidate migration filename versions exactly match a live ledger version. Version mismatch alone does not establish missing SQL effects; names and versions must be reconciled against source history and schema state.

A read-only catalog check confirmed the live migration ledger stores applied SQL in `statements text[]`. A body comparison covered all 119 rows across the 117 shared names: 113 normalized SQL bodies match, and six differences were classified in `docs/MIGRATION_RECONCILIATION_2026-12-14.md`. The ruleset author check is now null-safe in candidate migration `20261214140000_harden_ruleset_questionnaire_author_guard.sql`; the missing self-declared DOB cleanup is restored in `20261214130000_clear_legacy_self_declared_birth_dates.sql`. Both changes have dedicated pgTAP coverage. Live staging currently has zero self-declared rows with a non-null birth date. The legacy DOB helper body and Storage helper argument name remain documented schema/API review items.

No ledger repair, migration replay, schema DDL, grants, Auth changes, staging data changes, `main`, or production changes were made. Do not run `supabase db push`, migration repair, or bulk DDL until the remaining mappings and a native schema-only comparison are complete.

Additional live release blockers remain: Supabase Auth leaked-password protection is disabled; the authenticated-executable SECURITY DEFINER functions have not all received a documented per-function authorization review; candidate block-aware Connect, relationship, task, gallery, Roulette and revocation protections are not yet deployed to staging; and email confirmation, redirect allowlists, rate limits, backups, monitoring and incident alerts still require live-project verification. Privacy notice, terms, GDPR/DPIA, retention/deletion, moderation ownership, backup restoration, and the real-device iPhone walkthrough are also not signed off.

A read-only catalog pass found all 35 public tables have RLS enabled. Seven tables have no policies and no direct grants to `anon` or `authenticated`; preserve that fail-closed state unless an explicit access design is approved. The 62 authenticated-executable SECURITY DEFINER functions each had a fixed empty `search_path`, referenced `auth.uid()`, and were not executable by `anon`; this inventory does not replace function-by-function review.

**Do not change `main`, production, live staging DDL, grants, Auth settings or migration history during this candidate review.** Live staging requires a separately approved deployment plan after provenance, schema parity and the security gates are closed.

---

## Follow-up audit — Connect response eligibility gap — 13 December 2026, 22:12 UTC

- Read-only live-staging inspection confirms `respond_to_relationship_invitation(uuid,text,text,text)` still lacks a final eligibility recheck before accepting or countering an invitation. The live `relationships_guard_state` trigger only enforces state-transition/role authority and does not check both participants' age assurance, active profile consent, or mutual blocks.
- Candidate migration `20261213160000_revalidate_connect_eligibility_on_response.sql` closes this gap: accept, counter, and accept-counter recheck both participants' age verification, active profile consent, block-aware content eligibility, and mutual blocks. Decline deliberately remains available after a block or consent withdrawal so users can exit an invitation.
- Candidate pgTAP file `connect_acceptance_eligibility_test.sql` has five assertions for consent withdrawal, blocking, unblocking not restoring eligibility, and preserving decline. This candidate behavior is CI-tested but is not yet deployed to live staging.
- This is an additional live/candidate parity blocker alongside relationship-task block-aware policies and asymmetric gallery authority. No live database changes were made.

## Follow-up audit — live project health and schedule/task authorization — 13 December 2026, 22:05 UTC

- Supabase project `DOMINUS-STAGING` reports `ACTIVE_HEALTHY` on PostgreSQL 17.12. This is infrastructure availability only; it is not a security or release approval.
- Candidate migration review confirms that `20261211058000_guard_relationship_blocked_rpcs.sql` guards schedule proposal, response, cancellation, and completion RPCs with `can_access_relationship_content`. The candidate also applies the same block-aware gate to relationship task SELECT/INSERT/UPDATE policies in `20261211057000_enforce_relationship_block_access.sql`.
- Candidate follow-up migrations add block-aware checks to points, permission workflows, rulesets/role changes, gallery access, chat controls, display names, and online visibility. These have CI coverage but are not yet deployed to live staging.
- Live staging's task policies still lack the block-aware gate and its gallery setter still permits all four roles. This confirms two concrete candidate/live parity gaps that must be resolved only through reviewed migration reconciliation and a controlled release.
- The latest candidate documentation commit `cf9b059ef80e803d4b23b1163cb0c226f8607e19` is running both push and PR workflows. Frontend and Intelligence jobs passed in both. Database jobs reached the two-independent-browser task lifecycle scenario and are still running; do not mark this exact SHA green until both runs complete successfully.
- No live schema, grants, Auth settings, migration ledger, `main`, or production deployment were changed.

## Exact-head CI and live relationship-task policy findings — 13 December 2026, 21:55 UTC

- Exact PR #22 head before this documentation-only update: `3143a29f57a3311ec7c787daffb066784d36f68e`.
- Push workflow `49168013426` and pull-request workflow `49168021624` both completed with **success** on that exact SHA; all three jobs passed in each run.
- This confirms CI on the current candidate documentation head, not on live staging. PR #22 remains draft and unmerged.
- Read-only live-staging inspection found the `relationship_tasks` RLS policies still use `is_relationship_participant(relationship_id)` for SELECT and UPDATE, and the INSERT policy uses participant membership plus active relationship status. They do not use the candidate's block-aware `can_access_relationship_content(uuid)` gate.
- The live staging database does not currently contain `public.can_access_relationship_content(uuid)`. The candidate migration `20261211057000_enforce_relationship_block_access.sql` defines this gate and replaces task read/create/update policies to enforce it. This means the block-aware task revocation behavior validated in the candidate is not yet present in live staging.
- Live staging still exposes authenticated INSERT on `relationship_tasks`; authenticated UPDATE/DELETE/TRUNCATE are not granted directly. The existing UPDATE RLS policy therefore does not itself establish that direct updates are possible, but the SELECT and INSERT policies remain too broad with respect to blocks until the candidate migration is safely deployed.
- Live staging `set_relationship_gallery_access(uuid,boolean)` remains the older implementation that allows all four roles to change their own gallery permission. Candidate migration `20261213190000_guard_remaining_relationship_controls_after_block.sql` adds active-content, age, block, and Dominant/Ubestemt checks.
- The 62 authenticated-executable SECURITY DEFINER functions all have fixed empty search_path and reference `auth.uid()`; this is only an inventory-level check. It is not proof of correct per-function authorization. Helper functions and deliberate safety actions (including participant ability to stop an accepted Roulette session) must not be blindly revoked.
- No live staging DDL, grants, Auth setting, migration ledger, `main`, or production deployment was changed. Do not repair the migration ledger or apply candidate migrations until historical provenance and schema-only parity have been reviewed.

## Exact-head CI and two-account browser verification — 13 December 2026, 21:45 UTC

- Exact PR #22 head: `0697746e7dc956acdb1b537541e52354916a2d4d`.
- Both pull-request workflow `49167647289` and push workflow `49167643015` completed with overall **success** on this exact SHA. All three jobs passed in both workflows.
- The database job confirmed the generated bootstrap matches all **157 ordered migrations**; pgTAP passed **51 files / 907 assertions**.
- Both independent authenticated-browser scenarios passed. Gallery isolation verified that account B cannot read account A's gallery metadata or download its private Storage object.
- The relationship/task browser flow verified, among other things: standalone Help without chat; six-tab layout at 390px; direct Connect; realtime relationship chat; role-governed online presence; private physical Roulette isolation and decline; report flow; private/shared boundary profiles and withdrawal; task create/accept/complete/decline and realtime updates; consent withdrawal, report, block and relationship exit during an active silence action; durable revocation after unblock; and relationship-only profile-photo behavior.
- This is full CI validation on an isolated local Supabase stack. It does not establish live staging schema parity or authorize migration application.
- PR #22 remains draft and unmerged. The five historical ledger-name discrepancies, two duplicate ledger names, native schema-only parity, live Auth leaked-password protection, and remaining function-by-function authorization review are still release gates. No live staging DDL, grants, Auth setting, `main`, or production deployment was changed.

## Exact-head verification and live gallery permission finding — 13 December 2026, 21:42 UTC

- Exact PR #22 head: `8089a0fb0157d4a2ef5febe836a78400d316b24b`.
- Both push workflow `49167277918` and pull-request workflow `49167282228` completed with overall **success** on this exact SHA. All three jobs passed in both runs: database tests, frontend syntax, and Intelligence Edge Function type-check.
- Database CI passed 51 pgTAP files / 907 assertions and both independent authenticated-browser scenarios: private-gallery isolation and relationship/task lifecycle.
- Read-only live-staging function inventory: all 91 public SECURITY DEFINER functions have a fixed search_path; 62 are executable by authenticated and all 62 reference auth.uid(). This is an inventory baseline, **not** a completed per-function authorization audit.
- Additional live-staging finding: the currently deployed `set_relationship_gallery_access(uuid,boolean)` accepts all four relationship roles and lets any participant update the permission row for their own gallery. That does not satisfy the product rule that only Dominant/Ubestemt may manage their own gallery access. The candidate migration `20261212140000_asymmetric_gallery_authority.sql` explicitly restricts the setter to Dominant/Ubestemt and the 35-assertion test verifies Sub/Slave calls are rejected. Candidate code is CI-validated; live staging has not been changed.
- Roulette stop RPCs currently permit either relationship participant to stop an accepted session. This has not been changed: stopping may be a safety control and must remain available unless a separate product/safety decision says otherwise.
- PR #22 remains draft and unmerged. Historical migration provenance, native schema-only parity, live Auth leaked-password protection, full per-function authorization review, and privacy/operational gates remain open. No live staging DDL, grants, Auth setting, `main`, or production deployment was changed.

## Latest exact-head verification — 13 December 2026, 21:37 UTC

- Exact PR #22 head: `4759826a37983597b27ceb4efd95f00a141b829b`.
- Pull-request workflow `49166653543` and push workflow `49166648128` both completed with overall **success** on this exact SHA. All three jobs passed in both workflows: database tests, frontend syntax, and Intelligence Edge Function type-check.
- Database CI passed **51 pgTAP files / 907 assertions**, including the two independent authenticated-browser scenarios: private-gallery isolation and relationship/task lifecycle. Both browser tests completed successfully.
- Candidate migration `20261212140000_asymmetric_gallery_authority.sql` encodes the intended asymmetric rule: the governing/undecided participant always retains access to the Sub/Slave gallery; the Sub/Slave cannot change permissions; a gallery lock only limits the Sub/Slave's access to the governing participant's gallery. The focused 35-assertion gallery test covers stale permission rows, role swaps, Ubestemt, blocks, and lock behavior.
- Exact private-ID Connect remains distinct from public discovery. Candidate migration `20261213100000_require_visible_profiles_for_private_connect.sql` keeps hidden-profile lookup and invitation available by exact shared DOMINUS ID while requiring age assurance, active consent for both participants, and no mutual block. The test suite includes hidden-to-hidden lookup/invitation cases.
- Read-only live-staging inspection confirms the newer asymmetric gallery migration is not yet reflected in the live function definition; live staging still has the older gallery-lock/permission behavior. The candidate correction is CI-validated, not deployed.
- PR #22 remains draft, unmerged, and targeted at `staging`. The 5 historical ledger-name discrepancies, two duplicate ledger names, native schema-only parity, and live Auth leaked-password protection remain open. No staging DDL, migration, grants, Auth setting, `main`, or production deployment was changed.

# DOMINUS private beta runbook

## Latest exact-head CI and release gate — 13 December 2026, 21:31 UTC

- PR #22 head `e900a812ac79746628cd6eba916845bae992048e` passed both push workflow `49165891574` and pull-request workflow `49165899307`; all three jobs passed in both runs.
- Database CI completed pgTAP successfully and passed both two-account browser scenarios (private-gallery isolation and relationship/task lifecycle). Frontend syntax and Intelligence Edge Function checks also passed.
- PR #22 remains draft, unmerged, and targets `staging`. Do not merge or deploy until historical migration provenance, native schema-only parity, live Auth configuration, and the remaining privacy/operational gates are closed.
- A normalized inventory now identifies 5 live-ledger names without a matching normalized candidate filename and 2 duplicate ledger-name pairs. See `docs/STAGING_MIGRATION_RECONCILIATION.md` for the exact names and counts.
- Supabase currently reports leaked-password protection disabled. This remains an owner/dashboard action; no Auth setting was changed.


Status: **NOT APPROVED for beta or deployment.** The checklist below is an entry-gate record; unchecked items remain blockers. This document does not authorize deployment.

## Latest exact-head CI — 13 December 2026

- PR #22 head `4bd92f3e7946fa137f37848a0f68ede114c13574` passed both push workflow `49165457235` and pull-request workflow `49165462684`.
- All three jobs passed: frontend syntax, Intelligence Edge Function type-check, and database tests.
- The PR workflow passed migration immutability (126 new forward-only migrations; no existing migration changed/deleted), generated development-bootstrap parity, 51 pgTAP files / 907 assertions, and both two-account browser scenarios.
- This validates the candidate on a clean, isolated CI Supabase stack. It does not validate live staging schema parity, historical migration provenance, live Auth dashboard settings, or legal/operational readiness.

## Release boundary

- Candidate branch: `release-candidate/staging-clean-2026-12-13`.
- PR #22 remains draft until every release gate is closed.
- Do not merge to `staging` or change `main`/production as part of this runbook.
- Do not apply candidate migrations to live staging until migration provenance and native schema parity have been reviewed.
- Use synthetic accounts and non-sensitive test content during pre-beta verification.

## Entry gates

### Engineering and security

- [x] Application/security baseline fully green in workflow 49163887243: database tests, frontend syntax, Intelligence type-check, migration immutability, generated-bootstrap parity, and both two-account browser workflows.
- [x] Revalidate the 907-assertion test/error-contract follow-up on exact PR head `4bd92f3e7946fa137f37848a0f68ede114c13574` in workflow `49165462684`.
- [x] pgTAP suite passed: 907 assertions across 51 SQL test files on workflow `49165462684`.
- [x] Two independent authenticated browser sessions verified private-gallery isolation and relationship/task lifecycle on workflow `49165462684`.
- [ ] Reconcile the live staging migration ledger, including the duplicate `refine_chat_history_rls` and `remove_chat_help_bypass` entries, against their original migration provenance.
- [ ] Run a native schema-only dump of live staging and a clean candidate database; compare tables, columns, constraints, indexes, policies, functions, grants, triggers, and extensions.

For that comparison, obtain the staging database URL through the authorized Supabase Dashboard/secret store; never commit it or paste it into source control. With the candidate's local Supabase stack running, use the local database URL reported by `supabase status -o env` and compare normalized schema dumps:

```sh
# STAGING_DATABASE_URL must be supplied securely by the operator.
eval "$(supabase status -o env)"
: "${DB_URL:?Local Supabase DB_URL is missing}"
: "${STAGING_DATABASE_URL:?Authorized staging DB URL is missing}"
pg_dump --schema-only --no-owner --schema=public --schema=storage "$STAGING_DATABASE_URL" > /tmp/dominus-staging-schema.sql
pg_dump --schema-only --no-owner --schema=public --schema=storage "$DB_URL" > /tmp/dominus-candidate-schema.sql
diff -u /tmp/dominus-staging-schema.sql /tmp/dominus-candidate-schema.sql
```

A non-empty diff must be reviewed and classified; do not auto-apply it. This command is a review aid, not permission to change staging.
- [ ] Review all authenticated-executable SECURITY DEFINER functions and record evidence for authorization, fixed search_path, data returned, and negative tests.
- [ ] Enable and verify Supabase Auth leaked-password protection.
- [ ] Verify email confirmation, redirect allowlists, rate limits, backups, database monitoring, Edge Function logs, and incident alerts in the live project.
- [ ] Complete a real-device iPhone walkthrough of signup, consent, private-ID Connect, relationship chat, tasks, gallery, block/report, and consent withdrawal.

### Privacy, safety, and operations

- [ ] Publish and approve privacy notice, terms, community/safety rules, retention/deletion policy, and a clear contact route.
- [ ] Complete a documented GDPR/DPIA assessment for sensitive relationship/profile data, private images, chat, age assurance, and moderation reports.
- [ ] Confirm the age-assurance approach and evidence-retention rules with appropriate legal/privacy review.
- [ ] Assign a human moderator and a response owner for reports, threats, non-consensual content, account compromise, and urgent safety concerns.
- [ ] Define a data-subject request process for access, correction, export, withdrawal, and deletion.
- [ ] Test backup restoration and document the rollback owner and decision path.

## Suggested closed-beta rollout

1. **Internal rehearsal:** two synthetic accounts; run the full entry checklist and record screenshots/log references without storing real intimate content.
2. **Pilot wave:** 5–10 invited pairs; manual onboarding; confirm consent and age assurance before enabling relationship features.
3. **Second wave:** expand toward 20–50 invited pairs only after the first wave has no unresolved critical/high security or safety issues.
4. **No public discovery expansion:** keep Connect discovery, invites, and any feature flags limited to the agreed beta cohort.
5. **Daily review:** check auth failures, Edge Function errors, database errors, reports, account blocks, consent withdrawals, and unexpected gallery/chat access.
6. **Pause trigger:** immediately pause invitations and disable the affected feature flag if private data is exposed, consent/block enforcement fails, or account access is compromised.
7. **Exit:** either close the cohort and delete/retain data under the published policy, or approve a new release review before widening access.

## Required scenario checklist

- [ ] A hidden profile can be found only through the exact private DOMINUS ID flow, and only when both sides meet the relevant eligibility/consent checks.
- [ ] A Connect invitation cannot be accepted or countered after age assurance/consent is withdrawn or either side blocks the other.
- [ ] Established relationship chat remains available when a profile is merely hidden, but not after a block or durable access revocation.
- [ ] The dominant/undefined gallery authority is asymmetric as specified; public and unmatched users cannot access private gallery objects.
- [ ] Online visibility can always be switched off; a prior block does not silently restore it when the block is removed.
- [ ] Roulette is private, role-gated, and delivered only after approval; private in-person results do not notify the other participant.
- [ ] Tasks can be accepted/completed/declined through the intended workflow, with both participants seeing only permitted states.
- [ ] Boundary profiles are private to the participants; soft-boundary handling and withdrawal match the recorded consent.
- [ ] Either participant can block, report, withdraw consent, and exit a relationship; access revocation remains effective after unblock.
- [ ] Help and safety actions are reachable without opening chat.

## Release decision record

Do not mark the beta as approved until every unchecked entry gate has an owner, evidence, and explicit sign-off. CI green is necessary but does not establish live staging parity, live Auth configuration, legal readiness, or operational readiness.

## Exact-head verification and migration inventory refresh — 14 December 2026

Candidate head: `b51c234dc6fb19250d2a440ba76c1db80781539e`.

- Push workflow `49399310933` and pull-request workflow `49399325505` both completed successfully on this exact head.
- All three jobs passed in both workflows: frontend syntax, Intelligence Edge Function type-check, and database tests.
- The PR database job passed 51 pgTAP files / 946 assertions, migration immutability, generated-bootstrap parity for all 160 ordered candidate migrations, private-gallery isolation in two independent authenticated browsers, and relationship/task lifecycle in two independent authenticated browsers.
- The three latest candidate migrations add current-age checks and safe refusal/cancellation behavior to schedule workflows, hide schedule history after durable block revocation, and enforce age/consent/block eligibility in the relationship-state trigger. Their behavior is covered by the current database suite; the exact-head CI result above is the validation evidence.
- This remains clean-install CI on an isolated local Supabase stack. It does not prove that the live staging schema contains these changes.

Read-only migration inventory refresh against live staging:

- Candidate branch: 160 migration files.
- Live staging ledger: 124 rows / 122 distinct names.
- A simple normalized-name comparison finds 116 names on both sides, 44 candidate names without a ledger-name match, and 6 ledger names without a candidate filename.
- The two duplicate ledger names remain `refine_chat_history_rls` and `remove_chat_help_bypass`.
- Only 5 candidate migration versions exactly match a live ledger version.

The normalized-name comparison is an inventory aid only. It does not establish that unmatched entries are missing SQL effects, nor that similarly named entries are equivalent. The differences require historical SQL provenance and a native schema-only comparison before any migration repair or deployment. Do not run `supabase db push`, migration repair, or apply candidate DDL to live staging on the basis of these counts.

No live staging schema, grants, migration ledger, data, Auth setting, `main`, or production resource was changed by this verification. PR #22 remains draft/unmerged; beta remains **NOT APPROVED** until all entry gates are closed and signed off.

## Exact-head CI verification — 15 December 2026, 18:05 UTC

**Candidate head:** `9404921b6b939ad5ba5bfc0498a1f816608a0768`  
**Decision remains: NOT READY for closed beta. PR #22 remains Draft and unmerged.**

- Push workflow `49609828079` and pull-request workflow `49609846455` both completed successfully on this exact head.
- All three jobs passed in both workflows: frontend syntax, Intelligence type-check, and database tests.
- Database suite: **53 pgTAP files / 978 assertions**, result PASS.
- Generated development bootstrap parity and applied-staging-migration immutability checks passed.
- Both independent authenticated-browser scenarios passed: private-gallery isolation and relationship/task lifecycle.
- The duplicate migration version discovered during the preceding CI attempt was corrected by renaming the caller-consent migration to `20261215120000_require_caller_consent_for_private_id_lookup.sql`; the generated bootstrap was updated and parity passed.
- This is isolated clean-candidate CI only. It does not establish live staging schema parity or authorize a migration deployment.

The live staging read-only review still shows the older four-role implementation of `set_relationship_gallery_access(uuid,boolean)`; the candidate migration `20261213190000_guard_remaining_relationship_controls_after_block.sql` adds the content-access, age, bilateral-block, and Dominant/Ubestemt authority checks. This candidate fix is not deployed.

No live staging DDL, grants, migration ledger, data, Auth setting, `main`, or production resource was changed.

## Focused SECURITY DEFINER semantic follow-up — 15 December 2026

A fresh read-only inspection of live staging function bodies reconfirmed several candidate-only fixes:

- Live `set_relationship_gallery_access(uuid,boolean)` still accepts all four relationship roles for changing the caller's own gallery permission. Candidate migration `20261213190000_guard_remaining_relationship_controls_after_block.sql` restricts this to Dominant/Ubestemt and checks active content access, age assurance, and bilateral blocks.
- Live `update_relationship_display_names(uuid,text,text)` and `update_submissive_chat_controls(uuid,smallint)` do not yet call the durable relationship-content gate. Candidate migration `20261213210000_guard_remaining_controls_after_block.sql` adds `can_access_relationship_content(...)` checks.
- Live `can_chat_with(uuid)` still requires public profile visibility for an established relationship chat; the candidate's hidden-profile chat migrations preserve an existing relationship chat while retaining age, consent, and block checks.
- Live private exact-ID lookup still lacks the caller's active profile-consent check; candidate migration `20261215120000_require_caller_consent_for_private_id_lookup.sql` adds it.
- Participant-authorized Roulette stop functions were reviewed separately. Their ability to stop an accepted activity is an intentional safety affordance and must not be removed merely because it does not use the ordinary content-access gate.

These findings are live-vs-candidate parity blockers, not permission to hot-patch staging. The 62 authenticated-executable SECURITY DEFINER functions have not all received a complete semantic authorization review. No live database changes were made.

## Live staging schema inventory snapshot — read-only, 15 December 2026

A catalog-only snapshot of live staging was collected to establish a reproducible baseline for the required schema-only comparison:

- 35 public tables, 1 public view, 312 public columns.
- 240 table constraints, 95 indexes, 61 public RLS policies, 41 non-internal public triggers.
- 107 public functions and 53 table-grant rows for `anon` / `authenticated`.
- Supabase migration ledger: 124 rows, 124 distinct version identifiers, 122 distinct migration names (two names occur more than once).
- Candidate branch migration directory at this snapshot: 135 SQL migration files. A normalized filename/name comparison finds 87 shared names, 48 candidate names without a normalized ledger-name match, and 35 distinct live ledger names without a normalized candidate filename match.

**Important:** filename/name mismatches are only reconciliation clues. They do not prove that SQL effects are absent or different; earlier statement-body comparison found substantial historical equivalence despite naming/version drift. Do not repair migration history or deploy based on these counts.

Still required: a native schema-only dump of live staging and a clean candidate database, then normalized comparison of tables, columns, constraints, indexes, policies, functions, grants, triggers, and extensions. The available read-only SQL/catalog access does not provide a native dump of the isolated CI database, so this comparison cannot be honestly marked complete from the current evidence.

No live staging schema, grants, data, migration ledger, Auth settings, `main`, or production resource was changed.


## Fourth focused SECURITY DEFINER review — points and one-time chat grants — 15 December 2026

Read-only source review of the candidate PR diff and live staging function definitions:

- Candidate point RPCs `add_relationship_points`, `apply_relationship_point_action`, `get_relationship_points_state`, and `revoke_relationship_point_action` use the durable `can_access_relationship_content(...)` gate. The helper also requires `auth.uid()` to be one of the relationship's two participants, in addition to denying bilateral blocks and recorded revocations. This closes the apparent outsider-access concern in the two-Ubestemt branch: the branch lets either participant act as Top, not an arbitrary authenticated user.
- Point mutations still require an active, age-verified relationship and accepted ruleset configuration. Point actions validate the action code, reason, duration, configured catalogue, and recipient role. Revocation is limited to assigned Dominant or the creator in a two-Ubestemt relationship. The append-only point-entry model remains separate from action revocation.
- Candidate `guard_chat_message_insert` validates that the sender is the authenticated participant, locks and validates the active conversation and relationship, checks durable relationship access and current chat eligibility, and locks the allowed ask grant. A `single_message` grant is consumed inside the trigger in the same transaction as message insertion; the client is not granted direct execution of the trigger function or direct update access to consume grants.
- This is a source-level review only. It does not replace two-account runtime tests for outsider access, block-before-write/read, grant expiry, one-time consumption, concurrent sends, or rollback when message insertion fails. Candidate CI's existing database/browser results remain the available automated evidence; no new tests were run in this review.

No live staging schema, grants, data, migration ledger, Auth settings, `main`, or production resource was changed.


## Fifth focused SECURITY DEFINER review — Roulette lifecycle — 15 December 2026

Read-only comparison of live staging definitions with the final candidate functions in PR #22:

- Live staging `approve_roulette_and_send_task`, `respond_to_dominant_roulette_task`, `update_dominant_roulette_options`, and `confirm_top_only_roulette_session` do not consistently call the durable block-revocation gate. Candidate replacements add `can_access_relationship_content(...)` directly or use `can_manage_roulette_relationship(...)`, whose definition includes the durable gate, active relationship, participant identity, and allowed role pairing.
- Candidate `mark_roulette_ready` is restricted to shared chat-delivery sessions and requires participant identity plus `can_manage_roulette_relationship(...)`. It no longer allows a local/private physical session to enter the shared two-party readiness flow.
- Candidate task delivery is explicit and creator-authorized; it checks active relationship, durable access, age assurance, and either two-Ubestemt authority or the assigned Dominant/Sub role pairing before inserting a chat message. Task response is restricted to the recipient and repeats the relationship/age/access checks.
- Candidate private top-only confirmation remains creator-only, private, in-person, and uses `can_manage_roulette_relationship(...)` before accepting/declining. The private physical path therefore remains separate from the shared chat delivery path.
- This is source-level evidence only. Two-account tests must still cover block before readiness, block after reveal but before delivery, block before recipient response, no message after revocation, private top-only visibility/confirmation, and stop/exit affordances. Do not remove participant-authorized stop controls: they are intentional safety affordances.

No live staging schema, grants, data, migration ledger, Auth settings, `main`, or production resource was changed. The documentation-only commit for the preceding point/ask-grant review and this Roulette review does not trigger the repository's path-filtered CI workflows; the last green code candidate remains the previously recorded application-code head.



## Sixth and seventh focused SECURITY DEFINER reviews — Connect eligibility, permission workflows and schedules — 15 December 2026

Read-only comparison of live staging function definitions with candidate migrations and pgTAP coverage.

### Connect and profile eligibility

The live staging definitions expose several concrete parity gaps:

- `create_connect_invitation_by_public_id(text,text)` checks `target_initiator_role NOT IN (...)` without first rejecting NULL. SQL three-valued logic means NULL does not enter that rejection branch; the later CASE falls through to `undefined`. Candidate migration `20261213100000_require_visible_profiles_for_private_connect.sql` explicitly rejects NULL and unsupported role values.
- Live `respond_to_relationship_invitation(uuid,text,text,text)` authorizes who may accept/counter/accept-counter, but does not revalidate both participants' current age assurance, active profile consent, bilateral blocks, or durable relationship access at response time. Candidate migration `20261213160000_revalidate_connect_eligibility_on_response.sql` adds those checks while preserving decline as an independent refusal action.
- Live `lookup_profile_by_public_id(text)` checks the target's active consent and age assurance but omits the caller's active profile-consent check. Candidate migration `20261215120000_require_caller_consent_for_private_id_lookup.sql` requires both parties to retain consent and age assurance.
- Live `can_chat_with(uuid)` requires both profiles to be publicly visible even for an already-established relationship chat. Candidate migration `20261213140000_preserve_relationship_chat_when_profile_hidden_in_eligibility.sql` separates private relationship-chat eligibility from mutual-like discovery eligibility; hidden profiles remain discoverable only through the exact shared-ID path.
- Candidate migration `20261214120000_enforce_relationship_state_eligibility.sql` adds a database trigger guard so direct relationship-table state updates cannot bypass current age, consent, block and durable-access checks. The Connect acceptance test covers RPC and direct-table activation/counterproposal paths.

Relevant candidate tests: `connect_invitation_security_test.sql` (including NULL role rejection and private-ID eligibility) and `connect_acceptance_eligibility_test.sql` (consent withdrawal, age-assurance loss, block-after-invitation, durable revocation after unblock, direct table transitions, and decline availability).

### Permission and schedule workflows

- Live schedule RPCs currently check participant membership and active relationship state but do not consistently enforce durable block revocation or current age assurance. Candidate migration `20261211058000_guard_relationship_blocked_rpcs.sql` adds the content-access gate to schedule creation, response, cancellation and completion, plus database-level write guards.
- Candidate migration `20261214100000_revalidate_schedule_age_and_preserve_refusal.sql` rechecks age and access for creation, acceptance and completion. It deliberately preserves decline and cancellation after access revocation through narrowly validated trigger exceptions; this avoids turning a security block into a trap that prevents refusal or cancellation.
- Candidate migration `20261214110000_revoke_schedule_history_read_after_block.sql` hides shared schedule history after durable relationship revocation.
- Candidate migration `20261213180000_guard_permission_workflows_after_block.sql` applies durable-access checks to permission workflows, hides request history after revocation, and removes direct authenticated UPDATE access to ask-request state. One-time chat grants are consumed by the fixed-search-path message trigger rather than client-side table updates.
- Candidate tests `relationship_schedule_items_test.sql` and `relationship_permission_requests_test.sql` cover participant/role authority, age loss, block-after-creation, refusal/cancellation availability, blocked history, and request withdrawal.

### Evidence boundary and remaining work

This review confirms candidate source-level controls and corresponding test intent; it does not prove that the candidate has been installed on live staging, nor does it replace a fresh exact-head CI run or two-account runtime verification for every path. The current live staging functions remain unchanged. No live DDL, grants, migration ledger, data, Auth settings, `main`, or production resource was changed.

The semantic review is now documented for the Connect/profile, permission/schedule, point/ask-grant, and Roulette groups. The full 62-function inventory is not yet complete: remaining functions and their callers still need the same per-function authorization, data-exposure, role/status, consent, block/revocation, and negative-test mapping. Migration provenance and native schema-only parity remain independent release blockers.



## Eighth focused SECURITY DEFINER review — private gallery and online presence — 15 December 2026

Read-only review of live staging definitions, candidate migrations, and the focused candidate pgTAP tests.

### Private gallery

- Live staging `set_relationship_gallery_access(uuid,boolean)` still allows any of the four relationship roles to change the caller's own gallery permission. This violates the intended product authority: only Dominant/Ubestemt may manage their own gallery access; the Sub/Slave cannot change it.
- Candidate migration `20261212140000_asymmetric_gallery_authority.sql` implements the asymmetric role rule and preserves the intended behavior: Dominant/Ubestemt always retains access to a Sub/Slave gallery; a Sub/Slave sees a Dominant/Ubestemt gallery only after explicit owner permission; a gallery lock affects only the Sub/Slave's access to the Dominant/Ubestemt gallery.
- Candidate migration `20261212170000_enforce_gallery_block_revocation.sql` adds durable relationship revocation to gallery viewing and the gallery permission setter. Removing the block does not restore access or allow the old relationship to re-enable sharing.
- Candidate migration `20261212200000_enforce_private_gallery_storage_restriction.sql` adds a restrictive Storage SELECT policy. This is important because permissive Storage policies combine with OR; the restrictive policy ensures an older broad policy cannot bypass the private-object authorization helper.
- Candidate migration `20261213190000_guard_remaining_relationship_controls_after_block.sql` further requires durable access and current age assurance for gallery permission changes.
- Candidate `private_gallery_access_test.sql` has 35 planned assertions covering non-participant denial, role asymmetry, stale permission rows, role swaps, Ubestemt, gallery lock direction, age assurance, block revocation and no automatic restoration after unblock. Prior runbook evidence also records a two-independent-authenticated-browser test confirming account B cannot read account A's gallery metadata or download its private Storage object.

### Online presence

- Live staging's `set_relationship_online_visibility(uuid,boolean)` checks active relationship, role, age and profile consent when enabling, but does not apply the durable relationship-access gate. Its `get_online_status(uuid[])` checks current bilateral blocks, but without durable revocation an unblock can make an old relationship opt-in effective again.
- Candidate migration `20261211059000_revoke_online_visibility_after_block.sql` adds `can_access_relationship_content(...)` to enabling visibility, heartbeat publication, online-status lookup and visibility preference reads. It intentionally allows the owner to turn visibility off after block, consent withdrawal, role change, pause or relationship end.
- Candidate migration `20261213220000_online_visibility_revocation_error_contract.sql` makes the enable-after-revocation error contract explicit while preserving the always-available opt-out.
- Candidate `online_presence_access_test.sql` has 31 planned assertions covering Dominant/Sub, Ubestemt/Ubestemt, heartbeat expiry, immediate opt-out, block in either direction, no restoration after unblock, opt-out after end, and role changes away from and back to Dominant requiring a fresh opt-in.

### Assessment and remaining evidence

These are concrete live-versus-candidate parity gaps. The candidate contains corresponding controls and focused tests, but none of these migrations were applied to live staging during this review. Candidate source and test inspection is not a substitute for a fresh exact-head CI run or runtime validation against two separate accounts.

The review of private gallery and online presence is now documented. Remaining SECURITY DEFINER functions still require per-function mapping and negative-test evidence. Migration provenance and native schema-only parity remain independent release blockers. No live staging schema, grants, data, migration ledger, Auth settings, `main`, or production resource was changed.



## Ninth focused SECURITY DEFINER review — age assurance, profile consent, Intelligence quota and moderation — 15 December 2026

Read-only review of live staging function definitions and relevant candidate source/tests.

### Age assurance and profile consent

- `declare_adult()` is an explicit, authenticated self-declaration. It can only write the caller's own age-assurance row; it does not accept a caller-supplied user ID or date of birth. The function converts the caller's record to `provider='self_declaration'`, `status='verified'`, clears expiry, and clears any stored date of birth.
- Candidate `signup_age_metadata_test.sql` has seven planned assertions verifying that user-editable signup metadata cannot create age assurance, the legacy metadata trigger is absent, only the authenticated user can explicitly self-declare, and the declaration does not retain a DOB.
- The common `is_age_verified(uuid)` helper treats any non-expired row with status `verified` as verified, including `self_declaration`. This is a critical product/legal distinction: the database enforces an explicit adult declaration, not independent identity or age-document verification. The closed-beta policy and user-facing language must accurately state the assurance method. If DOMINUS requires stronger age assurance, this needs a separately designed provider-backed flow; it must not be implied by the current boolean helper.
- `can_create_own_profile()` and `can_publish_own_profile()` require authenticated identity, age assurance and active sensitive-profile consent. `can_submit_profile_consent()` requires age assurance before a user can submit their own consent.
- Live `lookup_profile_by_public_id(text)` requires the caller and target to have current age assurance and target consent, and denies bilateral blocks, but does not check the caller's own active profile consent. Candidate migration `20261215120000_require_caller_consent_for_private_id_lookup.sql` adds that missing caller-consent condition and keeps lookup to one exact-format public ID.

### Intelligence quota

- `can_use_intelligence()` requires the authenticated user to have age assurance and an unwithdrawn AI-processing consent. It does not rely on the general sensitive-profile consent as a substitute for the distinct AI-processing consent.
- `consume_intelligence_quota()` calls that eligibility helper and atomically increments a per-user/per-UTC-day counter only while the existing count is below five. The conditional upsert prevents concurrent requests from both consuming the final slot. A denied or ineligible request returns false.
- Remaining evidence needed: verify that every Edge Function / API path invokes the quota-consumption RPC before model processing and does not expose a bypass path with a service-role credential. This is an application integration check, not established by the SQL function alone.

### Reports and moderation

- `moderate_report(uuid,text,text)` requires `is_dom_moderator()`, restricts status transitions to reviewing/resolved/dismissed, caps the moderator note, locks the report row, refuses already-closed reports, and appends a moderation event.
- Live `is_dom_moderator()` reads the JWT `app_metadata.role='moderator'`; this metadata is server-controlled rather than user-editable `user_metadata`. Reports SELECT policies expose a report only to its reporter or a moderator; moderation-event SELECT is moderator-only; reporter INSERT requires `reporter_id=auth.uid()` and initial status `received`.
- This supports the intended reporter/moderator separation at the database layer. The remaining operational control is to verify who can assign or change the server-controlled moderator claim, how moderator accounts are protected, and whether moderation events are retained and reviewed. No moderator claim was changed.

### Assessment and remaining evidence

The most material finding in this group is not an arbitrary-user database exploit: it is the distinction between an explicit self-declaration and independent age verification. That must be settled as a product/legal beta acceptance criterion. The candidate correctly prevents signup metadata from silently manufacturing age assurance, and adds caller-consent enforcement to private-ID lookup.

This source review did not execute new tests or change live staging. The full 62-function review remains incomplete; the remaining functions and Edge Function call paths still need explicit mapping. Migration provenance and native schema-only parity remain independent release blockers. No live DDL, grants, data, migration ledger, Auth settings, `main`, or production resource was changed.



## Tenth focused SECURITY DEFINER review — role changes, rulesets and relationship controls — 15 December 2026

Read-only review of the live staging RPC definitions, candidate guard migrations, and relevant candidate pgTAP tests.

### Role changes

- Live `request_relationship_role_change(uuid,text)` checks authentication, active relationship membership, allowed role values, duplicate pending requests, and does not apply the new roles before approval. The candidate migration `20261213190000_guard_remaining_relationship_controls_after_block.sql` adds `can_access_relationship_content(...)` before a new request can be created.
- Live `respond_relationship_role_change(uuid,text)` uses a consistent relationship-then-request row-lock order, prevents self-approval, validates the response, and allows the requester to cancel. Candidate migration adds durable-access validation for responses other than `cancel`.
- Candidate `relationship_role_change_approval_test.sql` covers pending-only proposal, direct role-update rejection, self-approval rejection, NULL response rejection, explicit approval, and explicit decline.
- **Open semantic edge case:** the candidate response guard currently requires durable relationship access for both `approve` and `decline` (it exempts only `cancel`). After a block permanently revokes shared relationship access, the non-requesting participant cannot decline the pending role proposal. Approval must remain impossible, but refusal should remain possible as a safe terminal action, consistent with the schedule/permission refusal model. Add a test and adjust the guard so `decline` can only close the request without applying role changes after revocation. Verify that neither participant can use the exception to approve or mutate roles.

### Rulesets and control settings

- Live `respond_relationship_ruleset(uuid,text)` requires the assigned recipient and proposed status; accepting additionally checks active relationship membership and current age assurance for both users. Candidate `20261213190000_guard_remaining_relationship_controls_after_block.sql` adds durable relationship access before any response is written.
- **Open semantic edge case:** unlike the permission and schedule workflows, the candidate ruleset response path applies the access gate to `declined` and `changes_requested` as well as `accepted`. After durable revocation the assigned recipient cannot explicitly decline or request changes to a pending proposal. Preserve safe refusal/closure after revocation, while keeping acceptance and any content mutation unavailable. Confirm whether `changes_requested` should remain allowed after revocation; safest default is allow only decline/cancel as terminal closure, not a new negotiation.
- Candidate migration `20261213210000_guard_remaining_controls_after_block.sql` adds durable-access checks to chat silence, chat message-limit changes, and relationship display-name changes. It also retains role/age authority checks: only assigned Top, or either participant while both roles are Ubestemt, can change these controls.
- Candidate `20261213190000_guard_remaining_relationship_controls_after_block.sql` protects control-settings reads, role-change RPCs and ruleset responses, and tightens ruleset/role-change history RLS. Candidate `20261214150000_guard_ruleset_requests_and_control_pause_after_block.sql` hides ruleset-request and control-pause history after durable revocation.
- Candidate tests inspected: `relationship_control_authority_test.sql` (role-governed pause/resume, either participant can end, Ubestemt authority), `chat_controls_test.sql` (Top-only message limits and timed silence), `relationship_role_change_approval_test.sql` (mutual role approval), and `relationship_block_ruleset_pause_history_test.sql` (history hidden to both parties and not restored after unblock).

### Review conclusion

The candidate adds meaningful durable-block protection to these relationship-control paths, and its tests cover role authority and selected post-block history behavior. Two refusal-path gaps remain in the candidate itself: declining a pending role-change proposal and declining a pending ruleset proposal after durable revocation. These are not unauthorized-access bypasses; they are fail-closed workflow dead ends. They should be corrected with narrowly scoped terminal-decline exceptions and explicit two-user tests before beta.

This review is source-level and read-only against live staging. Candidate migrations have not been installed on live staging, and no new tests were executed in this review. The 62-function semantic inventory remains incomplete. Migration provenance and native schema-only parity remain independent release blockers. No live DDL, grants, data, migration ledger, Auth settings, `main`, or production resource was changed.


## Eleventh focused fix — safe refusal after a relationship block — 15 December 2026

A follow-up implementation closed the two refusal-path dead ends identified in the tenth review.

- New candidate migration: `20261215130000_allow_safe_decline_after_relationship_revocation.sql`.
- Role-change response: durable relationship access is now required for `approve`, but not for `decline` or requester-initiated `cancel`. The existing active-relationship, participant, pending-request, and non-self-approval checks remain. A decline only closes the request; it never applies the proposed role pairing.
- Ruleset response: durable access and current age assurance remain required for `accepted` and `changes_requested`. The assigned recipient may still choose `declined` after a block or age-assurance loss. This is a terminal refusal, not permission to negotiate or accept.
- Role regression test extended: `relationship_role_change_approval_test.sql` now verifies a recipient can decline after the requester blocks them and that the relationship roles remain unchanged.
- New test: `relationship_safe_decline_after_block_test.sql` verifies ruleset decline succeeds after block, acceptance remains rejected, and the declined state is persisted.
- GitHub Actions push run observed for candidate commit `f23dce1c414501da17bb9a68764bdb09ba5e7ae6`: database test workflow `49628821787` was pending when this runbook entry was written. No passing result is claimed until the workflow completes. The other two CI jobs have not yet been observed for this commit.
- No changes were made to live staging, `main`, production, live migration ledger, or Auth configuration. This is a candidate-branch migration and test change only. It must pass the full CI suite and migration-order/schema-parity checks before any staging deployment.


## Exact-head CI confirmation — Connect discovery stabilization — 15 December 2026

Candidate commit: `044b735d05c2581549218f57795907511e2d6b43` (`Make Connect discovery queue navigation deterministic in browser test`).

Both exact-head workflows completed successfully:
- Push workflow `49638960830`: all three jobs passed.
- Pull-request workflow `49638973796`: all three jobs passed.
- Each database job completed the full pgTAP suite: **983 tests, all successful**.
- Each database job passed independent-browser checks for private-gallery isolation, relationship/task lifecycle, and Connect discovery.

The Connect browser scenario used three independent authenticated accounts and verified: per-person slave intent from the discovery card; persisted left-swipe pass; exclusion of normal interest from the slave-interest pool; correct incoming slave-interest filtering; reciprocal interest creating a mutual Match for both users; one-way interest not creating a Match; and a Match not automatically creating a relationship or chat.

This is CI evidence against a fresh, isolated local Supabase stack. It does not establish live staging schema parity, prove the candidate migrations have been deployed, or close the external Auth, legal/privacy, moderator-operations, and real-device gates. PR #22 remains Draft and unmerged. No live staging database, migration ledger, Auth setting, `main`, or production resource was changed.


## Migration inventory refresh — read-only comparison — 15 December 2026

A fresh read-only comparison was made after the Connect CI verification. It confirms the migration reconciliation blocker is still open and is larger than a simple version-number mismatch:

- Live staging migration ledger: **124 records**.
- Candidate branch migration files: **167 files**.
- Only **5 of 124** live ledger versions have an exact matching candidate filename version.
- By normalized migration name, **116 of 167** candidate filenames have a name represented in the live ledger; **51** candidate names have no normalized ledger-name match.
- **6** live ledger names have no matching candidate source filename.
- Two names are duplicated in the live ledger: `refine_chat_history_rls` and `remove_chat_help_bypass`.
- All ten candidate migrations dated 14–15 December are absent from the current live ledger.

These counts are inventory evidence only. A missing exact filename/version or normalized name does **not** prove that SQL is unapplied, equivalent, or safe to replay. Conversely, a ledger row does not prove that the corresponding candidate source is present. The next valid step remains a provenance-backed, object-level comparison of a native live staging schema-only dump against a clean candidate schema, followed by a reviewed mapping for every ledger record. No migration repair, bulk apply, schema DDL, or ledger mutation is authorized by this inventory.

The inventory was read-only. No live staging database, migration ledger, Auth setting, `main`, or production resource was changed.


## Live SECURITY DEFINER snapshot — read-only — 15 December 2026

A fresh read-only query against live staging counted the functions that Supabase's security advisor flags:
- **62** public `SECURITY DEFINER` functions executable by `authenticated`.
- **62/62** function bodies explicitly reference `auth.uid()`.
- **62/62** have an explicit function-level `search_path`.
- **7/62** bodies mention `blocks`.
- **0/62** bodies reference the candidate's durable `can_access_relationship_content(...)` gate; the helper itself is not present in the current live staging schema.

Interpretation: the first two counts are useful baseline hardening signals, not proof of correct authorization. The zero durable-gate count is expected because the candidate migration that introduces the gate has not been applied to live staging. It confirms that staging must not be treated as release-ready and that the candidate's block/revocation controls need a provenance-backed schema reconciliation and two-user validation before rollout. Do not blanket-revoke the 62 functions: many are intended authenticated RPCs and must be reviewed individually for authorization and least privilege.

This query was read-only. No live staging database, migration ledger, Auth setting, `main`, or production resource was changed.


## Live catalog spot-check — candidate-only security and boundary objects — 15 December 2026

A read-only catalog query against the active `DOMINUS-STAGING` project checked the candidate's new security-revocation and participant-boundary objects. Of ten named objects checked, five exist on live staging and five do not:

| Object | Live staging |
|---|---|
| `private_gallery_items` | Present |
| `relationship_control_pause_periods` | Present |
| `relationship_permission_requests` | Present |
| `relationship_ruleset_requests` | Present |
| `relationship_schedule_items` | Present |
| `relationship_access_revocations` | **Absent** |
| `boundary_attribute_catalog` | **Absent** |
| `participant_boundary_profiles` | **Absent** |
| `participant_boundary_items` | **Absent** |
| `participant_boundary_consents` | **Absent** |

The absent objects are explicitly introduced by candidate migrations `20261211057000_enforce_relationship_block_access.sql`, `20261211060000_participant_boundary_profiles.sql`, and `20261211090000_participant_boundary_consent.sql`. This is direct catalog evidence that these candidate capabilities are not yet represented in the current live staging schema; it is not merely a migration-name mismatch.

**Release implication:** do not conduct a two-account acceptance rehearsal against live staging and assume it exercises these candidate controls. First complete the native schema-only comparison and a reviewed, ordered migration rollout plan. Candidate CI on an isolated fresh database remains valid code evidence but cannot substitute for this live-schema proof.

The query was read-only. No schema, data, migration ledger, Auth setting, `main`, or production resource was changed.


## SECURITY DEFINER source-pattern triage — read-only — 15 December 2026

A second read-only source-pattern query triaged the same 62 authenticated-callable public `SECURITY DEFINER` functions. It counted functions whose bodies contain recognizable authorization-related markers:

| Source marker | Functions |
|---|---:|
| Participant/owner/user identity markers | 55/62 |
| Age-assurance markers | 33/62 |
| Profile-consent markers | 11/62 |
| Block markers | 7/62 |
| Role/status markers | 29/62 and 50/62 |
| Candidate durable relationship-access helper | 0/62 |

These are search-pattern counts, **not a semantic pass/fail**: a marker can occur without enforcing the correct policy, and a function may delegate authorization to a helper without repeating the marker in its own body. The result is useful to prioritize the manual review, not to justify blanket grants/revokes. In particular, all 62 are currently missing a direct reference to the candidate's durable relationship-access helper because that helper/table is absent from live staging.

The next audit pass must review the 62 signatures by caller and resource family (profile/consent, Connect, relationship chat, gallery/storage, schedules, tasks/points, Roulette, and Intelligence), then verify the candidate-side authorization implementation and negative tests for each family. No live privileges were changed.


## Read-only staging SECURITY DEFINER and RLS review — 18 December 2026

A fresh catalog review of the live staging project found:

- 91 SECURITY DEFINER functions in `public`; 62 are executable by `authenticated`, zero are executable by `anon`.
- All 91 have an explicit empty `search_path`. All 62 authenticated-callable functions contain an `auth.uid()` check in their function body. This is a useful baseline, not proof that every row/object authorization path is correct.
- The Supabase security advisor reports 62 authenticated SECURITY DEFINER functions as WARN. This is an inventory warning because these are intentionally exposed RPCs in the current app architecture; do not blanket-revoke them or convert them to SECURITY INVOKER without reviewing their call sites, ownership checks, and RLS/trigger dependencies one by one.
- The only public view found is `public.matches`, and it has `security_invoker=true`. No public view with default SECURITY DEFINER view semantics was found in this catalog query.
- No public UPDATE/ALL RLS policy was found without a `WITH CHECK` expression.
- Seven RLS-enabled tables have no policies: `age_assurance`, `intelligence_usage`, `relationship_presence_preferences`, `roulette_activity_pool`, `roulette_ready`, `roulette_responses`, and `user_presence`. A separate privilege query confirmed no direct `SELECT` or `INSERT` privilege for either `anon` or `authenticated` on these seven tables. Their no-policy state is therefore default-deny for those direct operations; continue checking indirect function/trigger access where relevant.
- Supabase Auth leaked-password protection remains disabled (advisor WARN). This is an outstanding Auth hardening item, not something fixed by database migrations. Do not upgrade the Supabase plan without the owner's approval; document the plan limitation and compensating controls if the feature cannot be enabled.

Focused function review also reconfirmed why staging is not the candidate: its current schedule RPCs still require an active relationship for cancellation/completion and its current Roulette stop/cancel RPCs rely on participant membership. The candidate adds durable block-aware guards and preserves only safe terminal exits (decline/cancel/stop/end) while denying acceptance, completion, new shared activity, and shared-content reads after revocation. Candidate tests cover these distinctions, including schedule decline/cancel after block, denied accept/complete, Roulette termination on block, and relationship exit.

All queries above were read-only. No staging schema, data, grants, Auth settings, migration ledger, `main`, or production resource was changed.
