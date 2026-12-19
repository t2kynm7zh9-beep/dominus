## Exact-head refresh — 15 December 2026

This read-only inventory supersedes earlier migration counts in this document. It does not authorize migration repair, DDL, deployment, or merge.

- PR #22 candidate head before this documentation commit: `041db6efffd0739f2226fb66a549642e40ae1cb4`; PR remains open, Draft, unmerged, and targets `staging`.
- Exact-head push workflow [49605742484](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/49605742484) and pull-request workflow [49605755836](https://github.com/t2kynm7zh9-beep/dominus/actions/runs/49605755836) both completed successfully. All three jobs passed in each workflow.
- Each database job passed **53 pgTAP files / 977 assertions**, generated development-bootstrap parity, and both two-account browser scenarios: private-gallery isolation and relationship/task lifecycle.
- The Help safety-pause test now executes all **18 planned assertions**. It explicitly verifies that both fixed-role Sub/Slave and Top can independently activate the safety pause, that resumption requires the other participant, and that request withdrawal and independent safety actions remain available.
- Candidate tree: **165 SQL migration files**. The `staging` base contains **31** migration files; all 31 paths are present in the candidate with identical Git blob contents. The `main` branch currently has **4** migration files; this work did not modify it.
- Live staging ledger: **124 records**, **122 distinct names**. A normalized filename/name comparison finds **117 shared names**, **48 candidate filenames without a normalized ledger-name match**, and **5 distinct ledger names without a candidate filename**. Two ledger names remain duplicated: `refine_chat_history_rls` and `remove_chat_help_bypass`. Only **5 candidate filename versions** exactly match a live ledger version.
- The five unmatched ledger names are `202612050024_restrict_ruleset_trigger_function`, `allow_self_declaration_after_pending_assurance`, `checkbox_only_18_plus_declaration`, `lock_down_internal_age_helpers`, and `slave_roulette_access_policy_hardening`.
- These are lexical/version discrepancies, not proof of missing SQL effects or proof that similarly named migrations are equivalent. Historical SQL provenance and a native schema-only comparison are still required.
- Fresh live catalog review: **91 public SECURITY DEFINER functions**, all with an explicitly empty `search_path`; **62** are executable by `authenticated`, **0** by `anon`, and all 62 contain a direct `auth.uid()` reference. This remains a structural inventory, not semantic proof of per-function authorization.
- Supabase Security Advisor still reports leaked-password protection disabled and the 62 authenticated-executable SECURITY DEFINER functions. The Health Advisor returned no findings.
- No live staging DDL, grants, migration ledger, data, Auth setting, `main`, or production resource was changed.

**Release decision remains NOT READY.** Outstanding gates: recover and map original SQL provenance for unmatched/duplicate ledger records; produce and review a native schema-only staging-vs-clean-candidate comparison; complete semantic authorization review of all 62 authenticated-executable SECURITY DEFINER functions; verify live Auth configuration and age-assurance/legal/privacy decisions; and complete the remaining operational/device rehearsal. Keep PR #22 Draft and unmerged.

---

## Exact-head refresh — 14 December 2026, 13:xx CET

This section supersedes earlier migration-count snapshots below. It is a read-only inventory; it does not authorize migration repair, DDL, deployment, or merge.

- Current PR #22 head at time of audit: `8369e419088540135ea11b351def7c4be75c21f8`; PR is open, draft, unmerged, and targets `staging`.
- Exact-head pull-request workflow `49359230919` completed successfully. The three required CI jobs passed, including database tests, frontend syntax, and Intelligence Edge Function type-check.
- Candidate migration tree: **160 SQL migration files** total: 31 already on the `staging` base plus 129 candidate-only forward migration files.
- Live staging ledger: **124 records**, **122 distinct normalized names**.
- Normalizing timestamp prefixes and `.sql` suffixes on both sides gives **116 shared names**, **44 candidate names without a normalized live-ledger match**, and **6 live-ledger names without a normalized candidate filename**.
- The six live-ledger names without a candidate filename are: `allow_self_declaration_after_pending_assurance`, `checkbox_only_18_plus_declaration`, `lock_down_internal_age_helpers`, `plus_self_declaration`, `restrict_ruleset_trigger_function`, and `slave_roulette_access_policy_hardening`.
- Two names are duplicated in the live ledger: `refine_chat_history_rls` (versions `20261207111632`, `20261207112554`) and `remove_chat_help_bypass` (versions `20261210194130`, `20261210194700`).
- The 44 candidate-only names are a lexical discrepancy list, not proof that SQL effects are absent. Likewise, a name match is not proof of SQL equivalence. Original migration SQL provenance and a native schema-only comparison are still required.
- The exact-head CI success is isolated clean-database evidence. It does not prove that the live staging database matches the candidate tree.
- No live staging DDL, grants, migration ledger, data, Auth setting, `main`, or production resource was changed.

The earlier section dated 14 December 2026, 18:25 CET refers to a different candidate snapshot and has stale counts; this refresh is the current inventory for the head above. Re-run the inventory after any subsequent PR commit before using these counts for a release decision.

---

# Staging migration reconciliation

## Exact-head update — 14 December 2026, 18:25 CET

This snapshot supersedes older CI and inventory counts below where they differ. It records read-only evidence only; it does not authorize applying migrations or merging PR #22.

- Exact PR #22 head: `6a3052beeefa5a46b6eea08fad5ae23e49c8c417`; PR remains **draft**, open, unmerged, and targets `staging`.
- Push workflow `49344912836` and pull-request workflow `49344925355` both completed with overall **success** on this exact head. All three jobs passed: database tests, frontend syntax, and Intelligence Edge Function check.
- Database log confirms **51 pgTAP files and 920 assertions**, ending with `All tests successful` and `Result: PASS`.
- The same database job passed generated development-bootstrap parity, private-gallery isolation in two independent authenticated browsers, and relationship/task lifecycle in two independent authenticated browsers.
- Candidate migration directory: **158 files**. Staging base branch: **31 files**. The candidate therefore adds **127 forward migration files** relative to the branch base; the CI migration-immutability job must continue to protect the 31 existing files.
- Live staging ledger (read-only): **124 records**, **122 distinct names**. Normalizing timestamp prefixes and `.sql` suffixes yields **116 shared names**, **42 candidate filenames without a matching normalized ledger name**, and **6 ledger names without a matching normalized candidate filename**. These are lexical differences, not proof of unapplied effects or missing SQL provenance.
- The six unmatched live ledger names are `202612050024_restrict_ruleset_trigger_function`, `18_plus_self_declaration`, `allow_self_declaration_after_pending_assurance`, `checkbox_only_18_plus_declaration`, `lock_down_internal_age_helpers`, and `slave_roulette_access_policy_hardening`. Duplicate live names remain `refine_chat_history_rls` and `remove_chat_help_bypass`, each recorded under two versions.
- The candidate includes the new forward migration `20261214100000_revalidate_schedule_age_and_preserve_refusal.sql`. It rechecks both participants' age assurance and relationship access before schedule creation/acceptance/completion while preserving decline and cancellation as refusal/exit actions. Its behavior is covered by the current clean-database test workflow, but live staging has not been changed.
- No staging migration, DDL, grants, Auth setting, migration ledger, data, `main` branch, or production deployment was changed during this update.

Still blocked: original SQL provenance for unmatched/duplicate ledger entries; native schema-only comparison of live staging with a clean candidate database; function-by-function authorization review; and live Auth configuration verification. Keep PR #22 draft and do not apply migrations until these gates are independently reviewed.


## Exact-head verification and corrected normalized migration inventory — 13 December 2026, 21:31 UTC

- Exact PR #22 head: `e900a812ac79746628cd6eba916845bae992048e`; PR remains draft, open, unmerged, and targets `staging`.
- Push workflow `49165891574` and pull-request workflow `49165899307` both completed successfully on this exact head. All three jobs passed in both workflows: database tests, frontend syntax, and Intelligence Edge Function type-check.
- The database job completed the pgTAP suite successfully and both independent authenticated-browser scenarios: private-gallery isolation and relationship/task lifecycle. The test log ends with “All tests successful.”
- No application code changed in the documentation-only commits since the previously validated code head. This latest run nevertheless revalidated the complete candidate test workflow.

A corrected normalized inventory was computed by stripping the timestamp prefix from **both** candidate migration filenames and live ledger names before comparing their suffixes. This corrects earlier notes that compared only one side and incorrectly counted the two timestamp-prefixed ledger names below as unmatched.

- Candidate branch: **157 migration files**.
- Live staging ledger: **124 records**, **122 distinct names**.
- **117 distinct normalized migration names** are represented on both sides.
- **40 candidate migration filenames** have no matching normalized name in the current live ledger. These are a discrepancy list, not proof of missing effects; many are candidate-only forward migrations.
- **5 live ledger names** still have no matching normalized candidate filename:
  - `202612050024_restrict_ruleset_trigger_function` (version `20261205145336`)
  - `allow_self_declaration_after_pending_assurance` (version `20261206220931`)
  - `checkbox_only_18_plus_declaration` (version `20261206222625`)
  - `lock_down_internal_age_helpers` (version `20261206222638`)
  - `slave_roulette_access_policy_hardening` (version `20261209122836`)
- The ledger entries `202612050025_restrict_ruleset_trigger_function_execute` and `202612050026_restrict_chat_trigger_function_execute` do have matching candidate filename stems after normalizing the timestamp prefix; they are no longer classified as unmatched.
- The candidate file `202612050024_restrict_ruleset_guard_execution.sql` is thematically related to the unmatched ledger name ending `restrict_ruleset_trigger_function`, but the suffix differs. The current file revokes browser-role execution on `guard_relationship_ruleset_context()`; this is evidence of a current equivalent-looking restriction, not proof that the original applied SQL was identical.
- Duplicate live ledger names remain `refine_chat_history_rls` and `remove_chat_help_bypass`, each under two distinct version identifiers. Their original deployment provenance is still unresolved.

The current catalog audit also remains: 91 public SECURITY DEFINER functions, all with an explicit fixed search_path; 62 executable by authenticated and none by anon. The Supabase security issue report still flags leaked-password protection as disabled. Fixed search_path and function-level auth checks are positive controls, but do not replace the per-function authorization review.

Still blocked: original SQL provenance for the five unmatched ledger names and two duplicate-name pairs; native schema-only comparison against staging; and live Auth configuration. Do not repair ledger rows, apply migrations, alter grants, or change staging to make the counts align. No staging DDL, migration, grants, Auth setting, data, `main`, or production deployment was changed during this audit.

## Exact-head verification update — 13 December 2026, 21:24 UTC

This is the newest verified snapshot and supersedes earlier candidate migration counts and CI snapshots in this document.

- Exact PR #22 head: `4bd92f3e7946fa137f37848a0f68ede114c13574`.
- Push workflow `49165457235` and pull-request workflow `49165462684` both completed with overall **success** on this exact head.
- The pull-request database job passed migration immutability: **126 new forward-only migration files**, with no existing migration changed or deleted.
- Generated development-bootstrap parity passed.
- The complete database suite passed: **51 pgTAP files, 907 assertions**.
- Both independent two-account browser scenarios passed: private-gallery metadata/Storage isolation, and relationship/task lifecycle.
- Frontend syntax and Intelligence Edge Function checks passed.

Fresh inventory against the same candidate head:
- Candidate branch: **157 migration files**.
- Staging base branch: **31 migration files**.
- Candidate-only forward migration files: **126**.
- Live staging ledger: **124 records**, **124 distinct version identifiers**, **122 distinct names**.
- Duplicate ledger names: `refine_chat_history_rls` and `remove_chat_help_bypass`.
- A normalized exact-name comparison finds **40 candidate filenames without an exact ledger-name match** and **7 ledger names without an exact candidate filename**. This lexical comparison is only a discrepancy index; it does not prove that an effect is absent or that a candidate migration is unapplied. Timestamp/version identifiers differ between the source tree and live ledger, and historical source provenance remains unresolved.

The seven ledger names without an exact candidate filename are:
- `202612050024_restrict_ruleset_trigger_function` (version `20261205145336`)
- `202612050025_restrict_ruleset_trigger_function_execute` (version `20261205145854`)
- `202612050026_restrict_chat_trigger_function_execute` (version `20261205150704`)
- `allow_self_declaration_after_pending_assurance` (version `20261206220931`)
- `checkbox_only_18_plus_declaration` (version `20261206222625`)
- `lock_down_internal_age_helpers` (version `20261206222638`)
- `slave_roulette_access_policy_hardening` (version `20261209122836`)

Still outstanding:
1. Recover and map the original SQL/history for the seven unmatched ledger names and two duplicate-name pairs.
2. Obtain an authorized staging database connection and produce a native schema-only dump; compare it with a fresh candidate database, including policies, functions, grants, triggers, constraints, indexes and extensions.
3. Verify live Auth configuration, including enabling leaked-password protection, email confirmation, redirect allowlists and rate limits.
4. Keep PR #22 in draft and do not apply migrations to staging until the historical mapping and schema comparison are independently reviewed.

No staging migration, DDL, grants, Auth setting, `main` branch, or production deployment was changed during this update.


Audit date: 2026-12-13  
Project: `DOMINUS-STAGING` (`utbuyvkivhedzbvbgvvg`)


## Current candidate and staging snapshot — 13 December 2026, 19:20 UTC

This section supersedes earlier candidate-count and CI snapshots below where the numbers differ. It does **not** resolve live staging schema parity or authorize a deployment.

- Current PR: #22, draft, branch `release-candidate/staging-clean-2026-12-13`. The application-code snapshot validated by CI is `0fc542af67d90267dffb11b6c9aecd282dc3da50`; the latest documentation-only head is `22bde1584c20b2e57214956bcc4b1523be51e38a`.
- Application-code PR workflow `49152832032`: `database-tests`, `frontend-syntax`, and `intelligence-function-check` all completed successfully. The follow-up documentation-only push workflow `49152935464` has its two non-database jobs green and its database job still running at the time of this note.
- The database job confirmed that `supabase/setup_dev.sql` exactly matches all **150 ordered migration files**. The migration immutability check found **119 new forward-only migrations** and no edits/deletions to the 31 migration files already on the staging base.
- The clean-database run executed **49 pgTAP SQL test files**. Both two-account browser scenarios passed: private gallery metadata/Storage isolation, and relationship/task lifecycle (including Help, Connect, chat/realtime, online visibility, Roulette, boundary sharing/withdrawal, task responses, consent withdrawal, report, block, exit, and photo access).
- A fresh read-only staging migration-ledger query returned **124 records**, **122 distinct names**, and **124 distinct versions**. There are no duplicate version numbers. The two duplicate names remain `refine_chat_history_rls` (versions `20261207111632`, `20261207112554`) and `remove_chat_help_bypass` (versions `20261210194130`, `20261210194700`).
- Candidate count (150) and live ledger count (124) are not directly comparable as a simple applied/unapplied difference: historical names/version identifiers differ. Exact historical mapping and native schema-only comparison are still required.
- Candidate-only access work includes durable block revocation, gallery and relationship-photo enforcement, private exact-ID Connect, relationship exit after blocking, and relationship chat eligibility when a public profile is hidden. These changes remain unapplied to staging.
- Read-only catalog checks still show candidate-only objects such as `relationship_access_revocations`, `relationship_private_profile_photos`, `can_access_relationship_content(uuid)`, and `end_relationship(uuid)` absent from staging.
- A fresh Supabase advisor snapshot reports leaked-password protection **disabled**; the owner must enable it in the Auth dashboard. The advisor also flags 62 authenticated-callable `SECURITY DEFINER` functions; a read-only catalog check confirms all 62 have an explicit fixed `search_path` (0 missing). These are intentional RPC entry points requiring function-by-function authorization review, not a blanket revoke target.
- Seven staging tables have RLS enabled but no policies; the same read-only check confirms **zero** direct `SELECT` grants to either `authenticated` or `anon` on those tables. This is not a blanket data-leak finding.
- The staging advisor also reports 20 unindexed foreign keys and 29 unused indexes. Do not automatically add/drop indexes based only on advisor counters; assess query plans and workload before any change.
- Staging still exposes the legacy `get_my_pending_roulette_tasks(uuid)` RPC to `authenticated`; the candidate explicitly revokes that legacy pre-approval disclosure path, and `roulette_delivery_test.sql` asserts that a Sub/Slave receives permission denied. Staging's current `create_connect_invitation_by_public_id(text,text)` also lacks explicit NULL-role rejection; the candidate fixes this with a forward-only replacement.
- No staging migration, Auth setting, `main` branch, or production deployment was changed.

The green CI run validates a clean candidate database and browser behavior. It does not validate live staging schema parity, historical migration provenance, or live Supabase Auth dashboard settings. Keep PR #22 in draft until those gates are independently completed.

## Guardrails

- Do not run `supabase/setup_dev.sql` against this project. It is only for a new, empty local project.
- Do not edit or delete a migration that has already been applied.
- Do not apply branch migrations to staging until PR #22 has complete green CI and the schema/history comparison has been reviewed.
- Reconcile with new forward-only migrations only after the actual staging state is understood.

## Observed migration history

The connected staging project reports 124 applied migration records. The current feature branch contains 146 migration files (including the new forward-only relationship-photo revocation fix). The first 31 migration files in `staging` and `feature/connect-card-polish` have identical Git blob contents, but the live database migration ledger contains several identifiers that do not have a same-named source file in the current branch:

| Applied migration record | Recorded version | Observation |
|---|---:|---|
| `202612050024_restrict_ruleset_trigger_function` | `20261205145336` | The tracked file at the corresponding early sequence is named `202612050024_restrict_ruleset_guard_execution.sql`; do not assume the SQL is identical. |
| `allow_self_declaration_after_pending_assurance` | `20261206220931` | No same-named tracked migration file found. |
| `checkbox_only_18_plus_declaration` | `20261206222625` | No same-named tracked migration file found. |
| `lock_down_internal_age_helpers` | `20261206222638` | No same-named tracked migration file found. |
| `slave_roulette_access_policy_hardening` | `20261209122836` | No same-named tracked migration file found. |

This is a migration-source/history discrepancy, not proof that the live schema is wrong. Some effects may have been incorporated into later tracked migrations; that must be established by comparing the actual database objects and policies with the source, not by guessing from names.


## Read-only catalog verification — 13 December 2026

The current PR head is `574700f76e9814dccbf3b3734c12a66e656b4908`. A fresh Git tree comparison reports 31 migration files on the PR base branch (`staging`) and 143 on `feature/connect-card-polish`; all 31 paths shared by both branches have identical Git blob contents. The staging database still reports 124 applied migration records.

An exact identifier comparison currently finds:
- Five applied ledger names without an exact same-named source file in the feature branch (listed above).
- Twenty-five feature-branch migration filenames without an exact same-named ledger record. This is **not** proof that all 25 are unapplied: some historical records use different version/name identifiers, so source-to-ledger mapping must be established individually.
- Two duplicate ledger names: `refine_chat_history_rls` and `remove_chat_help_bypass`. Each appears twice in the applied ledger and needs explicit historical mapping.

The following current database effects were checked directly through read-only catalog queries:

| Historical area | Live staging evidence | Assessment |
|---|---|---|
| Ruleset trigger execution restriction | `guard_relationship_ruleset()`, `guard_relationship_ruleset_context()` and `guard_relationship_ruleset_questionnaire()` are not executable by `authenticated` or `anon`; trigger functions remain present. | The relevant privilege restriction is present. Original SQL for the unmatched historical record is still not recovered. |
| 18+ declaration after a pending assurance row | `declare_adult()` is executable by `authenticated`, requires `auth.uid()`, and updates only that user's row to `self_declaration` / `verified`. | Current self-declaration flow is present. |
| Checkbox-only declaration | The current zero-argument `declare_adult()` clears `date_of_birth`; the legacy `declare_adult(date)` and `record_self_declared_age(uuid,date)` are not executable by browser roles. The signup metadata trigger is absent. The six-assertion `signup_age_metadata_test.sql` covers the intended flow. | Current browser flow does not collect a date of birth. |
| Internal age helpers | `is_age_verified(uuid)` and `record_self_declared_age(uuid,date)` are not executable by `authenticated` or `anon`. | The helper privilege boundary is present. |
| Age assurance table privacy | RLS is enabled; `anon` and `authenticated` have no table SELECT/INSERT/UPDATE/DELETE privileges and there are no client-facing policies. The staging table currently has two rows and zero non-null date-of-birth values. | No direct browser table access was found. The row counts are an audit snapshot, not a retention policy. |
| Sub/Slave Roulette read boundary | The live `roulette_sessions` SELECT policy checks relationship participation and excludes assigned `sub`/`slave` roles; undefined roles remain eligible. Private rows are creator-only and shared rows are visible to eligible participants. | The current policy matches the tracked `20261209190000_slave_roulette_access_policy.sql` behavior. |

These checks establish current catalog state and selected behavior, not the exact historical SQL that produced it. They do not replace fresh-database CI or two-account tests. In particular, do not mark the five historical source discrepancies resolved solely because the corresponding current effects are present.

No DDL was run, no migration was applied, and no data was changed during this audit. `main` and production remain untouched.


## Follow-up — relationship photo revocation

A further review found that the selected relationship-only profile photo had a separate Storage access path. Its original checks handled the active relationship, age assurance and current blocks, but did not consult the durable `relationship_access_revocations` record. That could allow a previously selected image to become visible again after the block row was removed.

The feature branch now includes:

- `20261212190000_enforce_relationship_photo_revocation.sql`, which applies the durable `can_access_relationship_content` guard to relationship-photo selection, retrieval, the relationship-photo RLS helper, and partner Storage access.
- `relationship_private_profile_photo_revocation_test.sql`, with 10 pgTAP assertions for pre-block access, immediate revocation, persistence after unblock, denial of reselection, and continued owner access to the owner's own object.
- The corresponding migration in `supabase/setup_dev.sql`.

The migration has not been applied to staging. CI is required to validate the fresh-database migration sequence and the regression test before any deployment decision.

## Required next steps

1. Recover the original SQL for each unmatched applied record from the original authoring history or deployment artifacts, if available.
2. Compare each recovered migration's effects with the current staging schema and the tracked migration sequence.
3. Identify which effects are already represented by later migrations and which are not.
4. Only then create any necessary forward-only reconciliation migration on the feature branch.
5. Add a CI check against the actual staging schema/history once a secure, read-only staging connection is available to CI. The current Git diff guard only prevents edits to migration files already present on the PR base branch; it is not a live-schema comparison.

No staging migration was applied as part of this audit.


## Staging gallery revocation gap — 13 December 2026

A separate read-only catalog check confirms that the staging database has **not** yet received the durable block-revocation migrations present in the feature branch:

- `public.relationship_access_revocations` is absent.
- `public.relationship_private_profile_photos` is absent.
- The current `can_read_private_gallery_object(text)` helper checks ownership or the current active relationship plus `can_view_private_gallery`; it does not call `can_access_relationship_content`.
- The current `Private gallery read authorized` Storage policy is permissive. The restrictive `Private gallery durable relationship restriction` policy from `20261212200000` is absent.

The feature branch addresses this in layers: `20261211057000_enforce_relationship_block_access.sql` creates durable revocation records when a block is created; `20261212170000_enforce_gallery_block_revocation.sql` applies that guard to general gallery access; `20261212130000_relationship_private_profile_photo.sql` and `20261212190000_enforce_relationship_photo_revocation.sql` protect the separate relationship-photo path; and `20261212200000_enforce_private_gallery_storage_restriction.sql` adds a restrictive Storage SELECT policy so older permissive policies cannot OR-bypass the authorization check.

This is an expected staging/branch deployment gap, not evidence that the latest branch code is failing: the branch CI and two-account browser test exercise the new migrations on the test database, while staging has deliberately not received them. **Do not use the current staging gallery implementation as proof that durable post-unblock revocation is live.** Keep the migration unapplied until the source/history reconciliation and release gate are complete. No database changes were made by this check.


## CI verification update — 13 December 2026

Pull-request CI run `49085388787` completed successfully on current head `574700f76e9814dccbf3b3734c12a66e656b4908`. All three jobs passed: frontend syntax, Intelligence Edge Function type-check, and database tests. The database job completed the migration immutability check, generated bootstrap parity check, full pgTAP suite, private-gallery isolation in two independent authenticated browsers, and the two-account relationship lifecycle browser scenario.

The relationship lifecycle browser output explicitly confirms:
- Boundary drafts remain private; activated lists are visible to both participants; withdrawal immediately removes the partner's view.
- Blocking revokes shared relationship content, and unblocking does not restore relationship photo, gallery metadata, or private Storage access.
- The task flow, online-presence permissions, private physical Roulette, report flow, consent withdrawal, relationship exit, and gallery-owner deletion all completed in the browser scenario.

This validates the current feature-branch migration sequence on the ephemeral CI database. It does **not** apply the branch migrations to staging and does not resolve the five historical source discrepancies or the duplicate migration-ledger entries. The counts in this document are the latest audit: 143 feature-branch migration files, 124 applied staging ledger records, five unmatched applied historical names, 25 feature filenames without exact-name ledger records, and two duplicated ledger names. No staging DDL or data changes were made. PR #15 remains an unmerged draft; production and `main` remain untouched.


## Migration identifier reconciliation correction — 13 December 2026

A fresh comparison of all 143 current feature-branch migration file stems against all 124 live staging ledger records was performed using both the ordinary migration suffix and the full historical filename embedded in some ledger `name` fields. This is more accurate than comparing only the raw `version_name` pair or only the suffix.

Results:
- 117 of the 143 feature-branch migration files have a corresponding ledger name (including two legacy records whose ledger `name` contains the original filename stem).
- 26 feature-branch migration files have no corresponding ledger name: `202612050024_restrict_ruleset_guard_execution`, `20261206220000_stop_roulette_when_relationship_paused_or_ended`, `20261208080000_connect_role_preferences`, `20261209220000_roulette_private_delivery_and_undefined_permissions`, `20261209230000_roulette_chat_only_entry_and_privacy`, `20261210110000_chat_safety_signal_bypass`, `20261210120000_remove_chat_safety_shortcuts`, `20261211003000_profile_photo_block_access`, `20261211057000_enforce_relationship_block_access`, `20261211058000_guard_relationship_blocked_rpcs`, `20261211059000_revoke_online_visibility_after_block`, `20261211060000_participant_boundary_profiles`, `20261211070000_roulette_boundary_enforcement`, `20261211080000_roulette_boundary_integration`, `20261211090000_participant_boundary_consent`, `20261211100000_roulette_boundary_transition_guard`, `20261211110000_roulette_soft_boundary_consent`, `20261212120000_informational_relationship_boundary_lists`, `20261212130000_relationship_private_profile_photo`, `20261212140000_asymmetric_gallery_authority`, `20261212160000_private_physical_roulette_options`, `20261212170000_enforce_gallery_block_revocation`, `20261212180000_restore_top_governed_relationship_pause`, `20261212181000_restore_private_roulette_role_permissions`, `20261212190000_enforce_relationship_photo_revocation`, and `20261212200000_enforce_private_gallery_storage_restriction`.
- Five ledger records still have no corresponding source file by either mapping rule: `20261205145336 / 202612050024_restrict_ruleset_trigger_function`, `20261206220931 / allow_self_declaration_after_pending_assurance`, `20261206222625 / checkbox_only_18_plus_declaration`, `20261206222638 / lock_down_internal_age_helpers`, and `20261209122836 / slave_roulette_access_policy_hardening`.
- The two ledger names that embed a full old filename, `202612050025_restrict_ruleset_trigger_function_execute` and `202612050026_restrict_chat_trigger_function_execute`, do map to same-stem source files in the feature branch. They are not additional missing-source cases.
- The duplicate ledger names remain `refine_chat_history_rls` and `remove_chat_help_bypass`; each appears twice. A single current source file does not establish which historical execution each duplicate represents.

The earlier statement of 25 feature filenames without exact-name ledger records is superseded by the corrected count of 26 under the explicit source-name mapping above. The five unmatched applied records and two duplicate names remain unresolved. No attempt has been made to fabricate source SQL, mark migrations as applied, or alter the staging database.

The current PR head is `eafcc6de05e31e4f48f1295ace689e6d3ab3a627`. CI run `49085778941` completed successfully on that exact head with all three jobs passing. This is a validation of the current branch on CI's ephemeral database, not a resolution of the staging migration provenance gaps.


## Latest CI and additional live security findings — 13 December 2026

- Current PR head: `fb37b3cb0ea1ad4f9d3d6f6a1daa08b688a1d18e`.
- Pull-request CI run `49086194928` completed successfully on this exact head. All three jobs passed: frontend syntax, Intelligence Edge Function check, and database tests. The database job completed the migration immutability check, generated bootstrap parity, full pgTAP suite (all tests successful), private-gallery two-account isolation, and the two-account relationship lifecycle browser test.
- The relationship lifecycle browser test explicitly passed 36 checks, including independent authenticated accounts, mobile navigation, Connect, realtime chat, online-presence permissions, private Roulette, boundary-list visibility and withdrawal, task lifecycle, consent withdrawal, reporting, blocking, relationship exit, and post-unblock denial of relationship-photo, gallery metadata and private Storage access.
- A focused read-only staging function review found that the live `set_relationship_gallery_access(uuid,boolean)` implementation accepts all four roles (`dominant`, `undefined`, `sub`, `slave`). This means a Sub/Slave can currently change their own gallery-sharing permission in staging, contrary to the intended asymmetric authority. The feature branch corrects this in `20261212140000_asymmetric_gallery_authority.sql` and reinforces the durable-revocation check in `20261212170000_enforce_gallery_block_revocation.sql`. These migrations have not been applied to staging. This is a verified staging/branch deployment gap; do not treat staging as compliant with the intended Top-only gallery-control rule until a reviewed forward-only deployment has been completed.
- The same read-only check confirms staging still lacks `relationship_access_revocations`, `relationship_private_profile_photos`, `can_access_relationship_content(uuid)`, and the restrictive `Private gallery durable relationship restriction` Storage policy. The branch contains the relevant forward-only migrations; no staging DDL was run.
- Supabase currently reports 62 `SECURITY DEFINER` functions executable by `authenticated`. A static catalog check found all 62 definitions reference `auth.uid()` and set an empty `search_path`. This is a useful baseline, not proof that each function enforces correct participant, role, consent and object-level authorization. Continue individual review; do not blanket-revoke execute grants because RLS and Storage policy expressions may rely on these functions.
- Compromised-password protection remains disabled in Supabase Auth and requires dashboard configuration before public release.
- The migration reconciliation counts remain 143 feature-branch migration files and 124 applied staging ledger records. The corrected mapping still has 26 branch filenames without a matching ledger name, five applied ledger records without a corresponding source file, and two duplicated ledger names. These are provenance issues, not permission to guess historical SQL or mark migrations as applied.
- No DDL, migration, grant, Auth setting or data change was made to staging during this follow-up. PR #15 remains an unmerged draft targeting `staging`; `main` and production remain untouched.

## Latest gallery regression verification — 13 December 2026

- Tested PR head: `23a71b3b9cfc6f4651892aad0794b1f0eed6cd5b`.
- Pull-request CI run `49087398995` completed successfully on this exact head. All three jobs passed: frontend syntax, Intelligence Edge Function type-check, and database tests.
- The database job completed the applied-staging-migration immutability check, generated development bootstrap parity check, local Supabase startup, full pgTAP suite, private-gallery isolation in two independent authenticated browsers, and the two-account relationship task lifecycle browser test.
- `private_gallery_access_test.sql` now has 35 planned and counted assertions. New coverage checks that Sub/Slave cannot enable or disable sharing of their own gallery; a stale disabled permission row cannot revoke Top's access to the Sub/Slave gallery; and a Top-only `lock_gallery` action limits Sub/Slave access to Top's gallery without limiting Top's access to Sub/Slave's gallery.
- This is fresh-database CI validation of the feature branch. It does not deploy any migration to staging and does not resolve the historical migration provenance discrepancies above.
- PR #15 remains an unmerged draft targeting `staging`. No staging DDL, migration, grant, Auth setting or data change was made during this verification. `main` and production remain untouched.

## Boundary-list and soft-boundary flow review — 13 December 2026

A source review of the final forward migration `20261212120000_informational_relationship_boundary_lists.sql` and the browser modules `boundary-profile.js` and `relationship-boundary-view.js` confirms the intended model:

- Each participant edits only their own personal list. Drafts remain private; the participant explicitly activates sharing before the active partner can read the list through `get_my_relationship_boundary_list(uuid)`.
- The partner-list RPC checks active relationship membership, durable relationship-content access, age assurance for both participants, active profile status, explicit sharing, and current personal-data consent. Unrelated users, drafts, withdrawn lists, and blocked relationship access are denied.
- Personal list entries are informational. The final migration replaces the old boundary comparison functions with reviewed-activity classification only, removes the hard/soft severity column, drops the per-task soft-boundary approval functions and tables, and removes the trigger that cancelled open Roulette sessions on list edits.
- The separate versioned consent for storing personal boundary information remains. It is not a second approval for each soft-boundary conflict; withdrawal disables sharing and deletes the participant's own selections.
- The Roulette regression suite explicitly checks that a soft preference does not automatically block an activity, no per-task soft approval is required, Roulette remains available when lists are withdrawn, the obsolete approval functions/table are absent, and the severity column is gone.
- The relationship-visibility suite checks private drafts, bilateral visibility of each participant's activated list, outsider denial, immediate withdrawal, and block revocation.

The final migration and test source agree with the requested informational-list model. This source review does not change the separate staging migration-history gap: the final migration still needs a reviewed deployment plan after the unmatched historical records are reconciled.


## Documentation-head CI and gallery authority cross-check — 13 December 2026

- Documentation-only PR head: `e72510d1671268768b72e5eb6f7c12bb129bdd7a`.
- Pull-request CI run `49088686868` completed successfully on this exact head. All three jobs passed: frontend syntax, Intelligence Edge Function type-check, and database tests. The database job completed the staging-migration immutability check, generated development bootstrap parity check, full pgTAP suite, private-gallery isolation in two independent authenticated browsers, and the two-account relationship task lifecycle browser test.
- The live staging definition of `set_relationship_gallery_access(uuid,boolean)` was re-read. It still accepts `dominant`, `undefined`, `sub`, and `slave`, so the staging defect is confirmed. No attempt was made to change the live function.
- The feature-branch migration `20261212140000_asymmetric_gallery_authority.sql` explicitly restricts the permission writer to `dominant` and `undefined`, makes the Top/undefined participant's access to the Sub/Slave gallery unconditional, and keeps the Sub/Slave's access to the Top gallery dependent on explicit permission. The 35-assertion `private_gallery_access_test.sql` covers the Sub/Slave write denial, stale permission-row behavior, role reversal, equal Ubestemt rights, and the direction of the Top-only gallery lock.
- The later `20261212170000_enforce_gallery_block_revocation.sql` adds the durable relationship-content guard to both gallery read and gallery permission mutation. The restrictive Storage policy in `20261212200000_enforce_private_gallery_storage_restriction.sql` prevents older permissive Storage SELECT policies from bypassing the helper.
- These source changes are covered by the successful functional CI run `49087398995` on commit `23a71b3b9cfc6f4651892aad0794b1f0eed6cd5b`. The current head `e72510d...` changes only this documentation file relative to that functional commit. The documentation-head CI also passed.
- CI uses an ephemeral local Supabase database. It does not apply the migrations to staging. The five unmatched historical applied source records, two duplicate ledger names, 26 feature filenames without exact ledger matches, live staging gallery-authority defect, missing durable revocation objects/policy, and Auth compromised-password protection remain release blockers.
- No staging DDL, migration, grant, Auth setting or data change was made. PR #15 remains an unmerged draft targeting `staging`; `main` and production remain untouched.


## Focused SECURITY DEFINER review — 13 December 2026

A read-only review of selected staging functions checked both their bodies and browser-role EXECUTE privileges:

- `get_relationship_control_settings(uuid)` and `current_relationship_control_settings(uuid)` require an authenticated relationship participant before returning the accepted Remote ruleset settings. The returned settings are relationship-shared data, not private Roulette results.
- `get_relationship_points_state(uuid)` checks that the caller is one of the relationship participants before calculating and returning the current period balance and configured thresholds.
- `get_my_online_visibility()` filters preferences to rows owned by `auth.uid()`, and only active relationships in which the caller participates.
- `get_online_status(uuid[])` caps the requested list at 100 and returns only eligible active relationship partners who opted into visibility, with age assurance, profile consent, role and bilateral-block checks. It does not return arbitrary users' presence.
- `can_view_private_gallery(uuid,uuid)` checks caller identity, active relationship participation, age assurance, blocks, relationship role and gallery permissions. This is the current staging implementation; it still lacks the durable revocation guard described above.
- `can_read_profile_photo(text)` requires both parties' current age assurance, target profile visibility and active sensitive-profile consent, and denies bilateral blocks; owner access is retained.
- Internal helpers `is_age_verified(uuid)` and `has_active_profile_consent(uuid)` accept a target user ID, but direct EXECUTE is denied to both `anon` and `authenticated` on staging. They must not be made browser-callable without a separate privacy review.
- `relationship_points_period_key(uuid,timestamptz)` delegates to `current_relationship_control_settings(uuid)`, which enforces participant membership before returning a value.

No concrete arbitrary-user data disclosure was demonstrated in this focused sample. This is not a full audit of all 62 SECURITY DEFINER functions; continue function-by-function review, especially for exposed RPCs accepting user- or relationship-controlled identifiers. Do not blanket-revoke grants: policy expressions and other database functions may depend on them.

The staging gallery mutation RPC remains a confirmed defect: `set_relationship_gallery_access(uuid,boolean)` currently accepts all four role labels, including `sub` and `slave`. The branch migration restricts this writer to `dominant` and `undefined`; staging has not received it.

At the time of this documentation update, CI run `49089198278` for commit `67fa3b66de8ac82eef23ecdd21402cc07f245406` has passed frontend syntax and Intelligence type-check, and pgTAP plus the private-gallery two-browser test. The full two-account relationship lifecycle browser test is still running. Do not mark the run fully green until that final browser test and cleanup steps complete.

All checks above were read-only. No staging DDL, migration, grant, Auth setting or data change was made. PR #15 remains an unmerged draft targeting `staging`; `main` and production remain untouched.


## Latest exact-head CI and staging recheck — 13 December 2026

- Current PR head checked: `6e2ea86bf48a16f91b09f89f8a275fb16732451b`.
- Pull-request CI run `49089439623` completed successfully on that exact head. All three jobs passed: frontend syntax, Intelligence Edge Function type-check, and database tests. The database job completed generated development bootstrap parity, full pgTAP, private-gallery isolation in two authenticated browsers, and the two-account relationship task lifecycle browser test.
- The staging migration ledger was re-read: 124 applied records and 122 unique names. The duplicate names remain `refine_chat_history_rls` and `remove_chat_help_bypass`, each appearing twice. The 143-file feature-branch reconciliation still has 26 branch migration filenames without a matching ledger name and five applied ledger records without a corresponding source file under the established full-stem/name mapping. These provenance discrepancies remain unresolved.
- A fresh read-only staging catalog check reconfirmed that `relationship_access_revocations`, `relationship_private_profile_photos`, and `can_access_relationship_content(uuid)` are absent. The live `set_relationship_gallery_access(uuid,boolean)` still accepts all four roles (`dominant`, `undefined`, `sub`, `slave`), so the Sub/Slave gallery-sharing mutation defect remains live on staging. The feature-branch correction is not deployed.
- The CI run validates the branch on its ephemeral local Supabase database only. It does not deploy to staging or resolve the historical migration-source gaps. No staging DDL, migration, grant, Auth setting or data change was made during this recheck.
- PR #15 remains open, draft, and unmerged, targeting `staging`. `main` and production remain untouched.


## Security advisor and privileged-RPC follow-up — 13 December 2026

A fresh Supabase security-advisor snapshot reports three relevant categories:

- 62 `SECURITY DEFINER` functions in the exposed `public` schema executable by `authenticated`. This is a review queue, not proof that all 62 are vulnerable. The sampled definitions use an empty `search_path` and authenticated identity checks, but each endpoint still needs authorization review. Do not blanket-revoke: several are intentional RPC entry points and may also be used by policy/function dependencies.
- Seven tables have RLS enabled but no policies: `age_assurance`, `intelligence_usage`, `relationship_presence_preferences`, `roulette_activity_pool`, `roulette_ready`, `roulette_responses`, and `user_presence`. A separate privilege check confirms that neither `anon` nor `authenticated` has direct SELECT/INSERT/UPDATE privileges on these tables. The advisor finding is therefore consistent with deliberate RPC-only/internal access, not evidence of direct table exposure. Preserve this boundary unless a reviewed client access requirement changes.
- Compromised-password protection remains disabled; this is still an Auth dashboard release task and was not changed during this audit.

Focused source review of the live staging RPCs `add_relationship_points` and `apply_relationship_point_action` confirms that both require an authenticated caller, an active age-verified relationship, the accepted ruleset's points feature enabled, and a valid Top/undefined authority check before inserting append-only point entries or actions. In a fully undefined relationship, either participant can act as Top, matching the current equal-rights rule. Action codes, reason lengths, durations, recipient role and accepted catalogue are validated. No change was made.

The live `stop_active_top_only_roulette_session(uuid)` allows either authenticated relationship participant to stop the latest accepted Top-only session. This is retained as a safety-stop capability; do not tighten it to Top-only without explicit product confirmation, because stopping an activity is a participant safety control rather than authoring/approval authority.

The known live staging gallery defect remains unchanged: `set_relationship_gallery_access(uuid,boolean)` accepts Sub/Slave as well as Dominant/Ubestemt. The branch's asymmetric-authority migration is not deployed. All queries in this follow-up were read-only; no DDL, grants, Auth settings or data were changed.


## Current-head verification and privileged-RPC review — 13 December 2026

- Current PR head checked: `4f279fc98f4d68159166c88ccfdc9e85968ae86c`.
- Pull-request CI run `49110374599` completed successfully on this exact head. Frontend syntax, Intelligence Edge Function type-check, migration immutability, generated bootstrap parity, full pgTAP suite, private-gallery isolation in two authenticated browsers, and the two-account relationship task lifecycle browser test all passed.
- The Connect invitation security test now has 15 planned assertions. It explicitly rejects a NULL relationship-role proposal and rejects exact DOMINUS-ID lookup when the caller's own profile is hidden. The forward migration and generated `setup_dev.sql` section were checked for exact content parity.
- A fresh read-only catalog review found 62 `SECURITY DEFINER` functions executable by `authenticated`. All 62 reviewed definitions use `auth.uid()` and an empty `search_path`; this remains a review baseline, not proof of correct per-object authorization. No blanket EXECUTE revocation was made.
- The exposed `moderate_report(uuid,text,text)` RPC is executable by authenticated users but checks `public.is_dom_moderator()` before changing a report. That helper reads the signed JWT `app_metadata.role` claim and is not SECURITY DEFINER. The reports table remains RLS-protected, with authenticated users unable to update or delete report rows directly. No moderation privilege gap was demonstrated by this check.
- The staging gallery-authority defect remains confirmed: its live `set_relationship_gallery_access(uuid,boolean)` still accepts Sub/Slave roles. The feature branch's `20261212140000_asymmetric_gallery_authority.sql` restricts the writer to Dominant/Ubestemt and is covered by the 35-assertion private-gallery test. The durable block-revocation migrations and restrictive Storage policy are also still absent from staging.
- The migration provenance gap remains unresolved: 124 applied staging ledger records, 143 feature-branch migration files, 26 branch files without a matching ledger name under the documented mapping, five applied records without source files, and two duplicated ledger names. These differences must be reconciled before deployment; no migration has been marked applied or applied to staging.
- Supabase Auth compromised-password protection remains disabled and is a dashboard release task.
- All database/catalog checks in this follow-up were read-only. No staging DDL, migration, grant, Auth setting or data change was made. PR #15 remains an unmerged draft targeting `staging`; `main` and production remain untouched.


## Corrected repository-tree counts and exact-head CI — 13 December 2026

A fresh GitHub directory listing of both branches was used for this audit, rather than inferring the complete feature-branch migration count from the PR changed-file list.

- `feature/connect-card-polish` contains **145** SQL migration files.
- `staging` contains **31** SQL migration files.
- All **31** staging paths also exist on the feature branch; none are missing or renamed.
- The feature branch therefore adds **114** migration paths relative to staging.
- The connected staging database still reports **124 applied records / 122 unique names**.
- Under exact filename-stem matching (including the legacy full-stem ledger names), **119 applied records** map to source files. Five applied records remain without a matching source file; the two duplicate ledger names remain `refine_chat_history_rls` and `remove_chat_help_bypass`.
- **27 feature-branch migration files** have no exact matching ledger name. This is a source/history mismatch count, not proof that all 27 are unapplied or that their effects are absent. They require individual object/history mapping before any deployment.
- The earlier 143-file / 26-unmatched-file count in this document is superseded by these fresh directory-listing results.

Current exact head at the time of this check: `535123d80e17d549321eecce2727d137b2309863`. Pull-request run `49111503709` completed successfully: frontend syntax, Intelligence Edge Function type-check, staging migration immutability, generated bootstrap parity, full pgTAP suite, private-gallery isolation in two authenticated browsers, and the two-account relationship/task lifecycle browser test all passed. Push run `49111499790` also completed successfully.

A fresh read-only staging catalog query reconfirmed that `relationship_access_revocations`, `relationship_private_profile_photos`, `can_access_relationship_content(uuid)`, and the restrictive private-gallery Storage SELECT policy are absent. The live `set_relationship_gallery_access(uuid,boolean)` still allows `sub` and `slave` to change their own gallery-sharing permission. The feature branch contains the forward-only correction and tests, but it has not been applied to staging.

No staging DDL, migration, grant, Auth setting or data was changed. Do not mark historical migrations as applied or merge/deploy until the 27 branch-file mappings, five unmatched applied records, duplicate ledger names and staging schema drift have been individually reconciled. PR #15 remains a draft targeting `staging`; `main` and production remain untouched.

## Exact-ID visibility enforcement and latest CI — 13 December 2026

- A source review found that the exact DOMINUS-ID lookup and invitation RPCs still allowed an otherwise eligible user to connect while either participant's profile was hidden. This contradicted the product rule that both participants must have visible profiles for Connect.
- New forward-only migration `20261213100000_require_visible_profiles_for_private_connect.sql` now requires both the caller's and target's `profiles.is_visible` values to be true for exact-ID lookup and direct invitation creation. Age assurance, active profile consent, exact ID format and mutual-block checks remain enforced.
- The Connect invitation pgTAP suite now checks hidden senders, hidden recipients, missing consent, blocks and invalid role proposals. The public-ID suite and two-account browser scenario also verify that hidden profiles cannot be found through exact-ID lookup.
- Pull-request CI run `49112767607` completed successfully on head `a295d1b1431d04c75b5fe38bf9fc01dc857312f8`: frontend syntax, Intelligence type-check, staging migration immutability, exact generated bootstrap parity, all 853 pgTAP assertions, private-gallery isolation in two authenticated browsers, and the two-account relationship/task lifecycle browser test all passed.
- The branch contains 145 migration files and the connected staging ledger still contains 124 applied records. The 27 branch-file mapping gaps, five applied records without source files, and two duplicated ledger names described above remain unresolved. The new Connect visibility migration has **not** been applied to staging.
- This is CI validation on an ephemeral database, not a staging deployment. PR #15 remains an unmerged draft targeting `staging`; no staging DDL, migration, Auth setting or data change was made. `main` and production remain untouched.


## Exact-head correction, updated migration counts and staging catalog baseline — 13 December 2026

This section supersedes earlier migration counts and any earlier wording that implied exact private DOMINUS-ID lookup requires public profile visibility.

### Exact current repository and CI state

- Feature branch: `feature/connect-card-polish`
- Exact head: `f4198d31993f81610e35bd16f91264b063d3eee1`
- PR #15: open, draft, base `staging`, not merged.
- Repository tree contains **146** SQL migration files on the feature branch and **31** on `staging`. All 31 staging migration paths are present on the feature branch.
- The three newest files are present on this exact head:
  - `20261213090000_require_sender_profile_consent_for_likes.sql`
  - `20261213100000_require_visible_profiles_for_private_connect.sql`
  - `20261213110000_preserve_relationship_chat_when_profile_hidden.sql`
- Push CI run **49119335217** and pull-request CI run **49119340455** both completed successfully on this exact head. All three jobs passed: frontend syntax, Intelligence Edge Function type-check, and database tests.
- The PR run explicitly passed the applied-staging-migration immutability check, generated development bootstrap parity, full pgTAP suite, two-account private-gallery isolation, and two-account relationship/task lifecycle browser test.
- This is validation on CI's ephemeral local Supabase database. It is not a staging deployment and does not reconcile the live staging schema.

### Correct private-ID behavior

Exact DOMINUS-ID lookup is a private, user-initiated discovery path and **does not require either profile to be publicly visible**. The migration `20261213100000_require_visible_profiles_for_private_connect.sql` explicitly preserves that behavior while requiring both users to be age-verified, actively consenting, and not blocked in either direction. The preceding migration `20261213090000_require_sender_profile_consent_for_likes.sql` applies public visibility to the sender's ordinary Connect-like action, not to private-ID lookup.

The two-account browser test hides both profiles, confirms each user can resolve the other's exact shared ID, confirms neither hidden profile is readable through the public profile query, and exercises the exact-ID UI path. It then restores visibility for the remaining public Connect flow. Any earlier paragraph in this document saying that the 20261213100000 migration requires visible profiles for exact-ID lookup is incorrect and is superseded by this clarification.

### Read-only staging catalog snapshot

A read-only SQL catalog inventory was captured from the connected `DOMINUS-STAGING` project on this date. It is a structured catalog inventory, **not** a native `supabase db dump --schema-only` output. Counts at capture time:

| Object | Count |
|---|---:|
| Public tables | 35 |
| Public views/materialized views | 1 |
| Public columns | 312 |
| Public constraints | 240 |
| Public indexes | 95 |
| Public RLS policies | 61 |
| Public triggers | 61 |
| Public functions | 107 |
| Installed extensions | 5 |

The catalog snapshot reconfirms several important deployment differences between staging and the current feature branch:

- `relationship_access_revocations` is absent.
- `relationship_private_profile_photos` is absent.
- `can_access_relationship_content(uuid)` is absent.
- The restrictive private-gallery Storage SELECT policy `Private gallery durable relationship restriction` is absent.
- The live `close_chats_for_user()` definition does not yet include the `relationship_id is null` visibility guard. The feature branch migration `20261213110000_preserve_relationship_chat_when_profile_hidden.sql` is therefore not deployed to staging.
- The live `set_relationship_gallery_access(uuid,boolean)` remains the previously confirmed implementation that permits Sub/Slave as well as Dominant/Ubestemt to mutate their own gallery-sharing permission. The feature branch's asymmetric-authority correction is not deployed.

The inventory also confirms that the internal age helpers `is_age_verified(uuid)` and `record_self_declared_age(uuid,date)` are not executable by `authenticated`; the current zero-argument `declare_adult()` exists. This supports the current effect checks for the historical age-helper/declaration area, but does not recover the original SQL or prove exact migration provenance.

### What remains outstanding for a true schema comparison

The available Supabase connection exposes read-only SQL/catalog queries and the migration ledger, but does not expose a native schema-dump operation or a shell/CLI session against staging. Therefore this inventory must not be mislabeled as the requested `supabase db dump --schema-only` baseline. The actual native staging dump and a normalized diff against a fresh database built from all 146 repository migrations remain outstanding. No staging DDL, migration, grant, Auth setting or data was changed to produce this inventory.

The live ledger remains 124 records / 122 unique names. The five unmatched historical applied records and two duplicate ledger names remain unresolved. Current effects for selected age and Roulette behaviors have been observed, but that is not proof of original SQL provenance. Do not invent historical SQL, mark records applied, replay migrations, or deploy forward reconciliation migrations until the native schema comparison and historical mapping are reviewed.

### Release and environment guardrails

- No migration was applied to staging during this audit.
- Staging remains unsuitable for real-user testing of the affected gallery-authority, durable-revocation, and relationship-chat visibility paths until a reviewed migration plan is approved and applied.
- Compromised-password protection remains disabled in Supabase Auth and is a release blocker that the project owner must enable in the dashboard.
- PR #15 remains an unmerged draft targeting `staging`; `main` and production remain untouched.


### Additional exact-ID caller-consent discrepancy — read-only function-body check

A direct read of the live staging definitions confirms that `lookup_profile_by_public_id(text)` currently checks the caller's age assurance and the target's age assurance plus active profile consent, but it does **not** check the caller's active profile consent. It also does not require public visibility, which is correct for exact private-ID lookup. The feature-branch migration `20261213100000_require_visible_profiles_for_private_connect.sql` adds the missing caller-side active-consent check while deliberately retaining lookup for hidden profiles. The browser test verifies hidden-profile lookup in both directions and public profile-read denial.

This is a confirmed staging authorization gap. Do not apply the fix to staging until the native schema dump and source-history reconciliation are complete and reviewed.


### Fresh normalized migration-name comparison — exact 146-file tree

A fresh comparison was run against the current feature-branch tree and the live staging ledger, normalizing the timestamp prefix from both migration filenames and legacy full-stem ledger names:

- Feature branch: **146** migration files.
- Staging ledger: **124** records / **122** unique names.
- Feature-branch filenames without a normalized ledger-name match: **29**.
- Unique ledger names without a normalized feature-branch source filename: **5**:
  `restrict_ruleset_trigger_function`,
  `allow_self_declaration_after_pending_assurance`,
  `checkbox_only_18_plus_declaration`,
  `lock_down_internal_age_helpers`,
  `slave_roulette_access_policy_hardening`.
- Duplicate ledger names: `refine_chat_history_rls` and `remove_chat_help_bypass`, each appearing twice.

The 29 branch filenames without a matching ledger name are not automatically "unapplied"; the live schema may contain their effects through historical or differently named SQL. The five unmatched applied names are still missing exact source provenance. These are identifier/source mappings, not a deployment plan. No history rows were inserted, deleted or modified.


## Current normalized reconciliation and release-history gate — 13 December 2026

This section supersedes earlier migration-file counts and filename-only comparisons in this document.

- Feature branch `feature/connect-card-polish`: **146** migration files.
- PR base `staging`: **31** migration files; all 31 paths are present on the feature branch with identical contents.
- `main`: **4** migration files. No changes to `main` are authorized as part of this work.
- Live staging migration ledger: **124** records and **122** unique names.
- Normalized comparison of migration filename stems against ledger names: **29** feature-branch migration filenames have no matching normalized ledger name; **5** applied historical ledger names have no corresponding source file; **2** ledger names are duplicated (`refine_chat_history_rls` and `remove_chat_help_bypass`).

The 29/5/2 result supersedes the older 143-file / 26-unmatched-file count and the earlier exact-name-only comparisons above. The five unmatched applied names and two duplicate records remain unresolved provenance questions. The 29 unmatched feature filenames are not proof that all corresponding effects are absent from staging. Do not mark migrations as applied, recreate missing historical SQL from guesswork, or deploy the branch until each mapping is understood.

The current PR head `ed22ee94b1d2cb79f61c8686e3fd32dfc749a947` passed pull-request CI run `49121880584`: frontend syntax, Intelligence Edge Function type-check, migration immutability, generated bootstrap parity, full pgTAP, private-gallery isolation in two authenticated browsers, and the two-account relationship/task lifecycle browser test. This is ephemeral CI validation, not a staging deployment.

The staging catalog inventory remains a read-only inventory, **not** a native `supabase db dump --schema-only`. The native schema dump and normalized comparison against a fresh migration-built database are still outstanding. The available connected Supabase interface does not provide a CLI/native schema-dump session, so no dump is claimed.

PR #15 remains open, draft and unmerged, with **1,828 commits and 200 changed files** against staging. The PR history/size is an independent release-structure concern even though CI is green. A smaller, reviewable release branch or otherwise verified history reconciliation is required before merge. No staging DDL, migration, grants, Auth settings or data were changed during this audit. `main` and production remain untouched.

## Current clean release-candidate reconciliation snapshot — 13 December 2026, 18:00 CET

This section supersedes earlier migration-file counts for the current PR #22 source tree. It does not resolve the historical discrepancies.

- Release candidate: `release-candidate/staging-clean-2026-12-13`, current audited head `052757321f91a03eaf74671c5bb66568ff7addbf`.
- PR #22 is open, draft, unmerged, and targets `staging`; it contains 201 changed files and 147 migration files in its source tree.
- The 31 migration paths on `staging` are present in the release candidate with identical contents; the candidate adds 116 migration paths and removes none.
- Live staging ledger: 124 records, 122 unique names.
- After normalizing timestamp prefixes, 30 candidate migration filenames have no matching normalized ledger name; five applied historical ledger names have no corresponding candidate source file; two names are duplicated (`refine_chat_history_rls` and `remove_chat_help_bypass`).
- The five unmatched applied records remain: `202612050024_restrict_ruleset_trigger_function`, `allow_self_declaration_after_pending_assurance`, `checkbox_only_18_plus_declaration`, `lock_down_internal_age_helpers`, and `slave_roulette_access_policy_hardening`.
- The 30 candidate files without a normalized ledger match are: `202612050024_restrict_ruleset_guard_execution`, `20261206220000_stop_roulette_when_relationship_paused_or_ended`, `20261208080000_connect_role_preferences`, `20261209220000_roulette_private_delivery_and_undefined_permissions`, `20261209230000_roulette_chat_only_entry_and_privacy`, `20261210110000_chat_safety_signal_bypass`, `20261210120000_remove_chat_safety_shortcuts`, `20261211003000_profile_photo_block_access`, `20261211057000_enforce_relationship_block_access`, `20261211058000_guard_relationship_blocked_rpcs`, `20261211059000_revoke_online_visibility_after_block`, `20261211060000_participant_boundary_profiles`, `20261211070000_roulette_boundary_enforcement`, `20261211080000_roulette_boundary_integration`, `20261211090000_participant_boundary_consent`, `20261211100000_roulette_boundary_transition_guard`, `20261211110000_roulette_soft_boundary_consent`, `20261212120000_informational_relationship_boundary_lists`, `20261212130000_relationship_private_profile_photo`, `20261212140000_asymmetric_gallery_authority`, `20261212160000_private_physical_roulette_options`, `20261212170000_enforce_gallery_block_revocation`, `20261212180000_restore_top_governed_relationship_pause`, `20261212181000_restore_private_roulette_role_permissions`, `20261212190000_enforce_relationship_photo_revocation`, `20261212200000_enforce_private_gallery_storage_restriction`, `20261213090000_require_sender_profile_consent_for_likes`, `20261213100000_require_visible_profiles_for_private_connect`, `20261213110000_preserve_relationship_chat_when_profile_hidden`, and `20261213120000_preserve_relationship_exit_after_block`.
- These are name/provenance mismatches, not proof that the corresponding SQL effects are absent. Do not mark migrations applied or reconstruct missing historical SQL by guessing.
- A native `supabase db dump --schema-only` of staging and normalized comparison against a clean database built from the candidate are still outstanding. The connected Supabase interface used for this audit provides ledger and read-only catalog queries, but not a native dump or CLI session.
- The last fully green CI evidence before the documentation-only refresh is run `49142374711` on code head `8f84f00`: full pgTAP, private-gallery isolation and the 36-check two-account browser flow passed. Documentation updates trigger CI again; the latest documentation commit must complete its own checks before it is treated as green.
- Known live staging deployment gaps remain: asymmetric gallery authority, durable block revocation and the relationship-chat visibility guard. Supabase Auth compromised-password protection is also still disabled.

No staging DDL, migration, grant, Auth setting or data was changed for this snapshot. No changes were made to `main` or production. PR #22 remains a draft and must not be merged or deployed until the source/history and schema comparisons are reviewed.


## Exact release-candidate CI and staging recheck — 13 December 2026

This entry supersedes the earlier candidate-head and CI-status statements above where they refer to older commits.

### Release candidate and CI

- Release candidate: `release-candidate/staging-clean-2026-12-13`.
- Exact audited head before this documentation update: `f945656d030c0df2d6a9e7b4d273ea7b11e697a2`.
- PR #22 remains open, draft, unmerged, and targets `staging`.
- Pull-request CI run `49143086546` completed successfully on that exact head. All three jobs passed:
  - `frontend-syntax`
  - `intelligence-function-check`
  - `database-tests`
- The database job completed the staging-migration immutability check, generated development bootstrap parity check, full pgTAP suite, private-gallery isolation in two independent authenticated browsers, and the two-account relationship task lifecycle browser test.
- Push CI run `49143081431` also completed successfully.
- These checks ran against CI's ephemeral local Supabase stack. They do not prove live staging schema parity or deploy any migration.

### Current migration inventory

The release-candidate snapshot remains:

- 147 migration files in the candidate source tree.
- 31 migration paths on `staging`; all 31 are present in the candidate with identical contents.
- 116 additional candidate migration paths; no staging migration paths were deleted.
- Live staging ledger: 124 records / 122 unique names.
- Normalized comparison: 30 candidate migration filenames have no matching normalized ledger name; five applied historical ledger names have no corresponding candidate source file; two names are duplicated (`refine_chat_history_rls` and `remove_chat_help_bypass`).
- The five unmatched applied historical names remain `202612050024_restrict_ruleset_trigger_function`, `allow_self_declaration_after_pending_assurance`, `checkbox_only_18_plus_declaration`, `lock_down_internal_age_helpers`, and `slave_roulette_access_policy_hardening`.

These are migration provenance/name discrepancies, not proof that the corresponding SQL effects are absent. Do not mark migrations applied, reconstruct historical SQL from names, or replay migrations to make the counts align.

### Fresh read-only staging checks

A fresh catalog query reconfirmed that the following are absent from live staging:

- `public.relationship_access_revocations`
- `public.relationship_private_profile_photos`
- `public.can_access_relationship_content(uuid)`

The live `set_relationship_gallery_access(uuid,boolean)` still accepts all four role labels (`dominant`, `undefined`, `sub`, `slave`), so Sub/Slave can still change their own gallery-sharing permission in staging. The candidate migration `20261212140000_asymmetric_gallery_authority.sql` restricts this to Dominant/Ubestemt.

The live `close_chats_for_user()` function still closes chats when either participant's public profile is hidden without limiting that visibility rule to chats that are not already bound to a relationship. The candidate migration `20261213110000_preserve_relationship_chat_when_profile_hidden.sql` adds that distinction.

The live `end_relationship(uuid)` RPC is absent. The candidate migration `20261213120000_preserve_relationship_exit_after_block.sql` adds the participant-only exit path that remains available after shared relationship content has been revoked.

The live staging gallery read helper also lacks the durable revocation guard. The restrictive private-gallery Storage policy and durable revocation path remain undeployed.

### Remaining release gates

1. Obtain a native `supabase db dump --schema-only` of staging and compare it with a fresh database built from the candidate migrations. The connected Supabase interface used here provides SQL/catalog queries and the migration ledger, but not a native CLI dump/session.
2. Resolve the five source-less applied ledger records and two duplicate ledger names using original deployment artifacts or authoring history; do not infer historical SQL.
3. Review a forward-only migration plan for the confirmed gallery, durable revocation, relationship-chat visibility and relationship-exit gaps. Apply nothing until separately approved.
4. Enable and verify Supabase Auth compromised-password protection and verify live email-confirmation/redirect settings.
5. Establish a separate private preview deployment and complete an iPhone walkthrough with two synthetic test accounts.

No staging DDL, migration, grant, Auth setting or data was changed during this audit. `main` and production remain untouched. PR #22 remains a draft and must not be merged until the schema/history and deployment gates above are closed.


### Exact DOMINUS-ID lookup — caller-consent recheck

A fresh read-only inspection of live staging's `lookup_profile_by_public_id(text)` confirms:

- Exact DOMINUS-ID lookup does **not** require public profile visibility. This is correct and preserves the user's private-ID requirement.
- The function currently checks the caller's age assurance, the target's age assurance and active profile consent, and bilateral blocks.
- The live function does **not** check the caller's own active profile consent. This is a separate staging authorization gap.
- The release-candidate migration `20261213100000_require_visible_profiles_for_private_connect.sql` adds `has_active_profile_consent(auth.uid())` while retaining lookup for hidden profiles. The same migration's direct invitation RPC checks active consent for both participants and does not add a public-visibility condition.
- Neither correction has been applied to staging.

Do not “fix” this by requiring public visibility for exact-ID lookup. The correct private lookup contract is: the user supplies the exact shared DOMINUS ID; both users must be age-verified, actively consenting, and not blocked in either direction; public visibility is irrelevant to this private lookup.


### Direct invitation RPC — invalid null-role handling in live staging

A further read-only inspection of `create_connect_invitation_by_public_id(text,text)` found that live staging validates the proposed role with `target_initiator_role not in (...)` but does not explicitly reject `NULL`. In PL/pgSQL, that comparison evaluates to NULL rather than TRUE, so a NULL role can pass this particular validation branch and fall through the role mapping's `else` case as `undefined`.

The release-candidate migration explicitly checks `target_initiator_role is null OR target_initiator_role not in (...)` and raises an error, closing that validation gap. The same candidate function retains the exact-ID-only lookup and bilateral consent/age/block checks. This candidate fix is not deployed to staging.

This is another reason not to treat the current staging Connect RPC as beta-ready. Add a regression assertion that a NULL role proposal is rejected, alongside valid `dominant`, `slave`, and `undefined` proposals, before any approved staging rollout.


### Additional durable-block revocation gap and candidate correction

A further migration review found a gap in the original durable block-revocation migration `20261211057000_enforce_relationship_block_access.sql`: its trigger records blocks inserted after deployment, but it does not backfill block rows that already existed when the trigger was installed. If one of those old block rows were later deleted (unblocked), the durable revocation record would be absent and shared access could be restored for the historical relationship.

A forward-only candidate migration, `20261213130000_backfill_existing_relationship_block_revocations.sql`, now backfills every currently existing block against **all** historical relationship records for the two accounts. It uses `ON CONFLICT DO NOTHING`, so it is safe to rerun and does not overwrite an earlier revocation record.

A focused pgTAP regression test, `supabase/tests/database/existing_relationship_block_revocation_backfill_test.sql`, simulates a block predating the trigger, runs the same backfill statement, removes the block row to simulate unblocking, and asserts that shared relationship access remains revoked.

This is candidate code only. It has not been applied to staging. It must pass the full CI suite before being considered ready, and staging schema/history reconciliation remains a separate release gate.


## Latest exact-head CI verification — 13 December 2026, 18:38 UTC

This entry supersedes the older statements above that described run `49147778992` as still in progress.

- Release-candidate head: `dcba8e4d0c63ea7d34608c07ff050a2e8322b687`.
- Push workflow run `49147778992` completed successfully; all three jobs passed: `frontend-syntax`, `intelligence-function-check`, and `database-tests`.
- The database job reports all **49 pgTAP SQL test files** successful, including the hidden-profile relationship-chat regression and the historical-block revocation backfill test.
- The two independent-browser scenarios passed:
  - Private gallery: two real signup-created accounts, age assurance, owner upload, and denial of the other account's gallery metadata and private Storage download.
  - Relationship lifecycle: Help without chat, mobile navigation, exact-ID Connect invitation, relationship chat/realtime, role-governed online presence, private physical Roulette, report flow, private/activated/withdrawn boundary lists, task acceptance/completion/decline, consent withdrawal, report/block/relationship exit, durable revocation after unblock, and relationship-only profile-photo access.
- Bootstrap parity passed. The migration immutability guard was skipped because this candidate adds forward-only migrations and does not edit migrations already present on the staging base.

This is strong validation of the candidate on CI's ephemeral Supabase environment. It does **not** resolve live staging's migration provenance or schema-parity gate, and it does not deploy any migration.

The live staging ledger remains 124 records / 122 unique names. The current reconciliation snapshot remains 30 candidate migration filenames without normalized ledger matches, five applied historical names without corresponding source files, and two duplicated ledger names. A native schema-only dump of staging and normalized comparison with a clean candidate-built database are still outstanding. Auth leaked-password protection remains disabled pending owner action in the Supabase Dashboard. The candidate must remain a draft; no staging migration, Auth setting, main-branch change, or production change is authorized by this CI result.


## Documentation-head CI closure — 13 December 2026

The documentation-only update on head `50150f1e1dd669a52f67ecfb90b9307b3a482cd9` has now also completed successfully. Push workflow `49148210925` finished with all three jobs green:
- `frontend-syntax`: success.
- `intelligence-function-check`: success.
- `database-tests`: success, including all pgTAP tests, bootstrap parity, and both two-account browser scenarios (private gallery isolation and relationship/task lifecycle).

This second run confirms the documentation commit did not disturb the candidate's tested state. The application-code head remains `dcba8e4d0c63ea7d34608c07ff050a2e8322b687`; the documentation-only commit does not change application code. Neither CI run validates the live staging schema or migration provenance.

A fresh read-only staging catalog check reconfirmed that the following candidate objects are absent from live staging: `relationship_access_revocations`, `relationship_private_profile_photos`, `can_access_relationship_content(uuid)`, and `end_relationship(uuid)`. The established `can_chat_with(uuid)`, exact-ID lookup/invite, and gallery permission RPCs exist but still require the previously documented policy-definition audit. No staging DDL was run.


## Fresh migration and staging catalog audit — 13 December 2026 (latest read-only snapshot)

This section supersedes earlier migration-count snapshots in this document where their figures differ. It was generated by enumerating the complete candidate migration directory on `release-candidate/staging-clean-2026-12-13` and comparing it with the live staging migration ledger; it does not infer migration application from CI.

**Candidate source inventory**
- 150 migration files total: 31 baseline files and 119 forward-only candidate migrations.
- The 31 baseline files are unchanged on the staging base according to the candidate's migration-immutability CI guard.
- 119 forward-only migrations are present in the candidate branch.

**Live staging ledger and name mapping**
- 124 ledger records, 122 distinct names and 124 distinct version identifiers.
- 115 candidate migration filenames have a name matching a live ledger name.
- Only 5 candidate filenames have an exact version match in the live ledger; all five exact version matches also have matching names.
- Seven distinct live ledger names have no exact candidate filename-name match:
  - `202612050024_restrict_ruleset_trigger_function`
  - `202612050025_restrict_ruleset_trigger_function_execute`
  - `202612050026_restrict_chat_trigger_function_execute`
  - `allow_self_declaration_after_pending_assurance`
  - `checkbox_only_18_plus_declaration`
  - `lock_down_internal_age_helpers`
  - `slave_roulette_access_policy_hardening`
- Two live ledger names are duplicated under different version identifiers: `refine_chat_history_rls` and `remove_chat_help_bypass`.
- 35 candidate filenames have no matching name in the live ledger. This includes three baseline naming/version-history differences and 32 forward-only migrations whose names are not in the live ledger. The 32 forward-only migrations must not be described as already applied merely because their code exists in the candidate.
- The 115 name matches are not proof of byte-for-byte SQL equivalence or successful application order. The exact version mapping, historical renames and duplicate ledger provenance remain unresolved.

**Read-only live schema inventory**
- The public schema currently exposes 35 tables; all 35 report RLS enabled in the table inventory.
- A direct catalog check confirms these candidate objects are absent from live staging: `relationship_access_revocations`, `relationship_private_profile_photos`, `participant_boundary_profiles`, `participant_boundary_items`, `participant_boundary_consents`, `can_access_relationship_content(uuid)`, and `end_relationship(uuid)`.
- These are schema differences, not permission to apply the candidate migrations. The clean candidate database and staging still need a native schema-only dump comparison, including functions, triggers, policies, grants, indexes, constraints and storage policies.

**Release implication**
- Do not use the arithmetic difference between 150 candidate files and 124 ledger records as a deployment plan.
- Preserve the live migration ledger. Do not delete, rename, repair or reinsert historical ledger rows to make the counts align.
- Resolve the seven ledger-only names and two duplicated names from original deployment artifacts/history, then produce a normalized migration provenance map.
- Obtain and compare native schema-only snapshots before any staging rollout. No staging DDL, migration, grant, Auth setting, or data was changed in this audit.


## Fresh staging security and CI closure — 13 December 2026

This entry records a new read-only catalog pass and the completed documentation-head workflow. It supersedes earlier status statements for workflow `49153652497`, but does not close the live schema/history release gate.

### Exact candidate-head CI

- PR #22 head at this check: `f80a7ec1b8669047352c8715b50fafedba8bb49e`.
- Workflow `49153652497` completed successfully for all three jobs: `database-tests`, `frontend-syntax`, and `intelligence-function-check`.
- The database job log confirms the full database/browser test sequence completed and the local Supabase stack shut down cleanly. The workflow tests the candidate on an isolated CI database; it does not prove live staging parity.
- PR #22 remains open, draft, unmerged, and targeted at `staging`.

### Fresh read-only staging catalog counts

- 35 public tables; all 35 have RLS enabled.
- Seven public tables have no RLS policies: `age_assurance`, `intelligence_usage`, `relationship_presence_preferences`, `roulette_activity_pool`, `roulette_ready`, `roulette_responses`, and `user_presence`.
- Those seven tables have no direct table grants to either `anon` or `authenticated` (including SELECT, INSERT, UPDATE, and DELETE). This is not a direct Data API exposure finding.
- 91 public `SECURITY DEFINER` functions exist. A catalog check found an explicit `search_path` setting on all 91 (zero missing). Of these, 62 are executable by `authenticated`; none of the 62 is executable by `anon` in the checked privilege state. Fixed search paths are a useful hardening control, not proof that every function's authorization logic is correct.
- The inventory also returned 41 non-internal public triggers and 95 public indexes. No changes were made to any of them.

### Roulette pre-approval RPC remains callable on staging

A direct definition and privilege check confirms that live staging's `public.get_my_pending_roulette_tasks(uuid)` remains executable by `authenticated` (not `anon`). It is a `SECURITY DEFINER` function with an empty fixed search path; it requires an authenticated Sub/Slave participant, an active relationship, current age assurance for both participants, and an eligible active relationship chat. However, it still returns a revealed shared Roulette task while `task_sent_at` and `dominant_approved_at` are both NULL. That means the live staging endpoint remains a pre-approval task-disclosure path even though its internal participant checks are present.

The candidate's final migration `20261209230000_roulette_chat_only_entry_and_privacy.sql` revokes browser-role execution of this legacy RPC, and the candidate database test asserts that a Sub/Slave receives permission denied. This correction is not deployed to staging. Keep the staging endpoint classified as an open release blocker; do not treat the candidate CI result as a live fix.

### Release implications

- The latest candidate CI is green, but live migration provenance and native schema-only parity remain unresolved.
- Preserve the existing seven no-policy tables' current lack of client grants unless an explicit access design is approved; do not add blanket policies or grants.
- Review the 62 authenticated-callable privileged functions individually for participant/consent/role checks; do not blanket-revoke them.
- Keep the pre-approval Roulette RPC, gallery authority/revocation, Connect consent, relationship-chat visibility, relationship exit, migration provenance, native schema comparison, and Auth dashboard settings on the release-blocker list.
- No staging DDL, migration, grant, data, Auth setting, `main` branch, or production deployment was changed during this check. PR #22 remains draft and must not be merged.


## Follow-up — documentation CI and legacy Roulette RPC ACL recheck — 13 December 2026, 20:39 CET

- Documentation commit supplied for this update: `68fc6b76b09c148193481617af270d5945891a43`.
- The associated workflow run `49154242676` completed successfully. All three jobs passed: `frontend-syntax`, `intelligence-function-check`, and `database-tests`.
- The database job completed the staging-migration immutability guard, generated development-bootstrap parity, full pgTAP suite, and both independent-account browser scenarios (private gallery isolation and relationship/task lifecycle).
- This CI run validates the candidate on the ephemeral CI Supabase stack. It does not validate live staging schema parity, migration provenance, or deploy any migration.
- A fresh read-only SQL check against `DOMINUS-STAGING` reconfirmed that `public.get_my_pending_roulette_tasks(uuid)` exists and remains executable by `authenticated`; it is not executable by `anon` or `PUBLIC`. It is `SECURITY DEFINER` with an empty fixed `search_path`. Its body references `task_sent_at`, but that does not prevent the confirmed pre-approval disclosure path: the function remains callable before the explicit approval/send transition.
- The candidate migration `20261209230000_roulette_chat_only_entry_and_privacy.sql` revokes execution from `PUBLIC`, `anon`, and `authenticated`. The candidate pgTAP test asserts that an assigned Sub/Slave receives permission denied when calling the legacy RPC.
- Therefore the candidate correction is CI-validated, while the live staging vulnerability remains open until an approved forward-only migration is applied after migration-history and native schema-only reconciliation.
- No staging DDL, migration ledger, grants, Auth setting, data, `main`, or production resource was changed during this follow-up. PR #22 remains draft and unmerged.


## Follow-up — exact release-candidate head CI confirmation — 13 December 2026

- Release-candidate head: `8b314e1f4965b88ded7cae6a3622c0c8b1f8c333` (PR #22, draft, base `staging`).
- Push workflow `49154783865` and pull-request workflow `49154788725` both completed successfully on this head. All three jobs passed in both runs: frontend syntax, Intelligence Edge Function type-check, and database tests.
- The PR database job passed the applied-staging-migration immutability guard, generated development-bootstrap parity, local Supabase startup, full pgTAP suite, private-gallery isolation in two independent authenticated browsers, and the two-account relationship/task lifecycle browser scenario.
- This is a candidate/ephemeral-CI result only. It does not resolve the staging migration-ledger provenance differences, does not establish native schema-only parity, and does not change the live staging Roulette RPC, Connect, gallery, revocation, or chat authorization gaps.
- The connected Supabase project actions available for this review expose catalog queries, migration ledger records, and SQL execution, but do not provide a native `supabase db dump --schema-only` or a CLI session against both databases. Do not label a catalog inventory as a schema dump or claim parity from it. The exact native dump and normalized comparison remain a blocked deliverable pending an authorized CLI/CI environment with access to the staging database connection string and a clean candidate database.
- No staging DDL, migration ledger, grants, Auth configuration, data, `main`, or production resource was changed. PR #22 remains draft/unmerged.



## Follow-up — live staging ledger inventory and current candidate CI — 13 December 2026

- A fresh read-only call to the connected staging migration ledger returned **124 entries and 122 unique migration names**.
- Two names occur twice in the live ledger: `refine_chat_history_rls` and `remove_chat_help_bypass`. The duplicate entries have distinct version identifiers. This is a provenance/reconciliation concern; it is not evidence that either migration should be deleted or replayed.
- The latest live ledger entries end at version `20261210203256` (`enable_relationship_tasks_realtime`). Candidate files include later migrations through 13 December, but a list of PR-changed files is not a complete branch migration inventory and must not be used to calculate the definitive missing-migration count.
- Supabase Security Advisor currently reports 7 RLS-enabled tables without policies, 62 authenticated-callable SECURITY DEFINER functions, and leaked-password protection disabled. The seven tables are `age_assurance`, `intelligence_usage`, `relationship_presence_preferences`, `roulette_activity_pool`, `roulette_ready`, `roulette_responses`, and `user_presence`. Their lack of policies must be evaluated together with direct table grants; no blanket policies or grants are appropriate.
- The 62 SECURITY DEFINER warnings are a review queue, not proof of 62 vulnerabilities. The functions must be checked individually for authorization, ownership, consent, relationship state, and role constraints. Fixed `search_path` alone is not sufficient.
- Candidate commit `fd74de0c7fa9d646154b2e038bef5c74d5a0171b` passed both push workflow `49156756689` and pull-request workflow `49156762006`; all three jobs passed in each run.
- CI validates the candidate in its isolated test environment only. The live staging pre-approval Roulette RPC remains callable by `authenticated`; the candidate revoke/test has not been deployed.
- No staging DDL, migration ledger, grants, Auth setting, data, `main`, or production resource was changed. PR #22 remains draft/unmerged.


## Fresh read-only reconciliation and boundary-model review — 17 December 2026

This section supersedes earlier candidate filename counts where they differ. It is an inventory update, not a migration repair or proof of schema parity.

### Current exact candidate head and CI

- PR #22 head: `08a66688e722b93681e5d2016e96eb4a896bcafb`, open, Draft, base `staging`, unmerged.
- Pull-request workflow `50109832022` completed successfully on this exact head. All three jobs passed: frontend syntax, database tests, and Intelligence function check.
- The database job passed the staging-migration immutability guard, generated development-bootstrap parity, all pgTAP tests, private-gallery isolation in two authenticated browsers, relationship-task lifecycle in two authenticated browsers, and Connect discovery/swipe/role-interest matching in three authenticated browsers.
- This remains isolated candidate CI. It does not validate live staging schema parity or authorize deployment.

### Recomputed migration inventory

The full recursive Git tree for the exact PR head was enumerated; this is not based on the PR changed-file list.

- Candidate branch: **168 SQL migration files**, 168 distinct normalized migration names.
- Live staging ledger: **124 rows**, 122 distinct names and 124 distinct version identifiers.
- Candidate/live normalized-name intersection: **115**.
- Candidate names without a same-named live ledger entry: **53**.
- Distinct live ledger names without a same-named candidate file: **7**.
- Exact candidate filename-version matches in the live ledger: **5**.
- Duplicate live ledger names: `refine_chat_history_rls` (versions `20261207111632`, `20261207112554`) and `remove_chat_help_bypass` (versions `20261210194130`, `20261210194700`).

The 53/7 figures are name-inventory differences only. A candidate-only filename does not prove that its SQL effects are absent, and a same-named ledger row does not prove byte-for-byte SQL equivalence or application order. The exact-version mismatch and historical provenance remain unresolved. Do not repair, delete, rename, reinsert, replay, or bulk-apply migration ledger entries based on these counts.

### Fresh live-staging object and RPC checks

A read-only catalog check reconfirmed that live staging does not contain:

- `public.relationship_access_revocations`
- `public.can_access_relationship_content(uuid)`
- `public.relationship_private_profile_photos`
- `public.participant_boundary_profiles`
- `public.participant_boundary_items`
- `public.participant_boundary_consents`

A focused live function-body inspection also found that:

- `create_connect_invitation_by_public_id(text,text)` contains the caller's active-consent check, but has no explicit `target_initiator_role is null` rejection.
- `lookup_profile_by_public_id(text)` does not contain the candidate's caller active-consent check.
- `get_my_pending_roulette_tasks(uuid)` remains present and callable by `authenticated`; its body does not require the task to have been sent/approved before returning the pending task result.
- `respond_to_relationship_invitation(uuid,text,text,text)` does not contain the candidate's acceptance-time age/consent/block revalidation.
- `set_relationship_gallery_access(uuid,boolean)` remains the older live function body without the candidate's durable relationship-access gate.

These are live/candidate differences to resolve through the controlled migration and schema reconciliation process. A text scan is not a complete authorization proof; called helpers, RLS, triggers and grants must also be compared. No staging DDL, grants, Auth settings, data, or migration ledger rows were changed.

### Boundary model — important product/safety behavior change

The candidate's later migration `20261212120000_informational_relationship_boundary_lists.sql` deliberately changes the earlier boundary implementation:

- Personal entries no longer have a `hard`/`soft` severity field.
- The separate per-task soft-boundary approval and audit-snapshot flow is retired.
- Participant boundary lists are owner-controlled and can be explicitly shared with the partner in an active relationship.
- Roulette eligibility now checks that an activity is active and fully classified; it does **not** compare that activity against either participant's personal boundary list.
- Normal task acceptance/decline remains the task-level choice.

This is a material safety/product behavior change from the earlier hard/soft boundary enforcement design. It must receive explicit product and safety sign-off before beta; do not describe the current candidate as enforcing hard boundaries or a soft-boundary approval flow. The relevant candidate pgTAP files are `participant_boundary_profiles_test.sql`, `participant_boundary_relationship_visibility_test.sql`, and `roulette_boundary_enforcement_test.sql`.

### Remaining release requirements

- Native schema-only dump of live staging and comparison against a clean database built from the exact candidate head.
- Provenance mapping for the 53 candidate-only and 7 ledger-only names, including the duplicate historical rows.
- Function, trigger, RLS policy, grants, index, constraint and Storage-policy comparison; catalog object presence alone is not schema parity.
- Owner-controlled Auth leaked-password protection and confirmation/redirect/rate-limit/back-up/monitoring checks.
- Product/safety sign-off for the informational boundary model, privacy/legal review, and two-account physical iPhone walkthrough.

No live staging migration or DDL, migration ledger, grant, Auth setting, `main`, or production resource was changed by this audit. PR #22 remains Draft and must not be merged until the release gates are closed.
