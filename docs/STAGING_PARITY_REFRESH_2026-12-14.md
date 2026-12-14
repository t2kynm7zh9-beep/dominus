# DOMINUS — staging parity refresh

## Exact-head verification — 14 December 2026, 20:10 UTC

This section supersedes the earlier candidate-head and CI snapshots in this document. It records isolated CI evidence only; it does not authorize migration application, staging repair, merge, or deployment.

- Exact PR #22 head: `e20a2b220c49403d7d26f2dc7b2238408d5f8faf`; PR remains **draft**, open, unmerged, and targets `staging`.
- Push workflow `49379995814` and pull-request workflow `49380007366` both completed with overall **success** on this exact head. All three required jobs passed in both workflows: database tests, frontend syntax, and Intelligence Edge Function check.
- The pull-request database job passed the migration immutability check: **129 new forward-only migrations**, with no existing migration modified or deleted.
- Generated development bootstrap exactly matches all **160 ordered migrations**.
- The pgTAP runner completed successfully: **50 database test files passed**, including `relationship_schedule_items_test.sql` with its 28 planned assertions. The new block cases reject schedule creation, acceptance, and completion after revocation while preserving decline and cancellation as refusal/exit actions.
- Both independent-authenticated-browser scenarios passed:
  - Private gallery: two fresh accounts; the second account could not read the first account's gallery metadata or download its private Storage object.
  - Relationship/task lifecycle: two separate authenticated accounts; standalone Help, mobile navigation, direct Connect, realtime chat, role-governed online presence, private physical Roulette, reports, boundary consent withdrawal, task lifecycle, block/exit safety, and relationship-only profile-photo behavior all passed.
- A focused source review also confirmed that exact DOMINUS-ID lookup uses a canonical full ID, is separate from public discovery, and intentionally permits a user to resolve a hidden profile only when the exact ID was shared. Age assurance, active profile consent, and mutual-block checks remain mandatory. The Connect invitation test covers hidden-to-hidden exact-ID invitations.
- The SQL test quoting correction is present in the exact tested commit; the earlier intermediate correction commit did not change the file content and is not the validated head.

These results are isolated clean-database CI evidence. They do **not** establish that the live Supabase staging schema matches the candidate. Historical migration provenance, native schema-only parity, the function-by-function authorization review, live Auth configuration, and owner-controlled device/privacy/legal checks remain release gates.

No live staging DDL, grants, Auth setting, migration ledger, data, `main`, or production deployment was changed. PR #22 remains draft and unmerged.

---

**Audit date:** 14 December 2026  
**Repository:** `t2kynm7zh9-beep/dominus`  
**Candidate:** PR #22, `release-candidate/staging-clean-2026-12-13`  
**Exact code head audited:** `bffc5deb5a1a9f1ddfe7d6cd39b295d19f4e95d3`

This is a read-only staging audit and CI evidence record. It does not authorize migration repair, migration application, deployment, or merge.

## 1. Exact-head CI — green

Both workflows completed successfully on the exact code head:

- Push workflow `49351856666`: all three jobs succeeded.
- Pull-request workflow `49351869538`: all three jobs succeeded.
- Each database job passed **51 pgTAP files / 922 assertions**.
- Both jobs passed the private-gallery isolation scenario using two independent authenticated browser contexts.
- Both jobs passed the relationship/task lifecycle scenario using two independent authenticated browser contexts.
- The relationship lifecycle explicitly verifies that a participant can withdraw consent, report, block, and then end the active relationship. This validates the recent UI exit-path fix on the exact head.
- Generated development-bootstrap parity, frontend syntax, and Intelligence Edge Function type-check passed.
- PR migration-immutability check passed: **128 new forward-only migrations**, with no existing migration modified or deleted.

The test suite runs against an isolated clean Supabase database. It does not establish that the live staging project has the same schema.

## 2. Migration inventory — read-only

A fresh comparison was made between the complete candidate migration directory, the `staging` branch migration directory, and the live staging migration ledger.

| Inventory | Count |
|---|---:|
| Candidate migration files | 159 |
| Migration files on `staging` base | 31 |
| Candidate additions over `staging` | 128 |
| Live ledger rows | 124 |
| Distinct normalized live ledger names | 122 |
| Normalized names represented on both sides | 117 |
| Candidate names without a normalized live-ledger match | 42 |
| Live ledger names without a normalized candidate filename | 5 |
| Exact candidate filename-version matches in live ledger | 5 |

The five live-ledger names without a normalized candidate filename are:

- `202612050024_restrict_ruleset_trigger_function` (version `20261205145336`)
- `allow_self_declaration_after_pending_assurance` (version `20261206220931`)
- `checkbox_only_18_plus_declaration` (version `20261206222625`)
- `lock_down_internal_age_helpers` (version `20261206222638`)
- `slave_roulette_access_policy_hardening` (version `20261209122836`)

Two normalized names are duplicated in the live ledger:

- `refine_chat_history_rls` — versions `20261207111632` and `20261207112554`
- `remove_chat_help_bypass` — versions `20261210194130` and `20261210194700`

These are lexical inventory results, not a deployment map. A matching name does not prove SQL equivalence, and a nonmatching name does not prove the effect is absent. Only five exact version identifiers match. Recover original SQL provenance and compare actual database objects before considering any ledger action.

## 3. Fresh live staging catalog findings

The linked `DOMINUS-STAGING` project is active and reports PostgreSQL 17.12. Read-only catalog checks show the following candidate objects are absent from live staging:

- `public.end_relationship(uuid)`
- `public.can_access_relationship_content(uuid)`
- `public.relationship_access_revocations`
- `public.relationship_private_profile_photos`

The live `relationship_tasks` policies still authorize SELECT and UPDATE using participant membership alone. The INSERT policy checks participant membership and active relationship state. These policies do not use the candidate's durable block-aware content gate.

The live `relationship_schedule_items` SELECT policy still checks participant membership alone. The live schedule RPC definitions were inspected directly:

- `propose_relationship_schedule_item` checks authentication, active relationship, participant membership, and input validity, but does not revalidate both participants' current age assurance or the durable block-access gate.
- `respond_relationship_schedule_item` checks that the other participant responds to a pending item and that the relationship is active; it does not revalidate age assurance or durable block access before acceptance.
- `complete_relationship_schedule_item` checks accepted one-time item, start time, active relationship, and participant membership; it does not revalidate age assurance or durable block access.
- `cancel_relationship_schedule_item` checks active relationship and participant membership. The candidate intentionally preserves cancellation as a safe refusal/exit action after a block or loss of age assurance.

The candidate migrations `20261214100000_revalidate_schedule_age_and_preserve_refusal.sql` and `20261214110000_revoke_schedule_history_read_after_block.sql` address these schedule gaps. The current `relationship_schedule_items_test.sql` exercises current-age checks, decline/cancel after loss of age assurance or a block, and history isolation from both participants after durable block revocation. The test passes in both exact-head CI workflows. None of these candidate changes has been applied to live staging.

## 4. Release gates

Still open:

1. Recover the original SQL/deployment provenance for five ledger-only names and both duplicate-name pairs.
2. Produce an authorized native schema-only dump of live staging and compare it with a clean database built from the candidate. The comparison must include tables, columns, constraints, indexes, policies, grants, functions, triggers, extensions, and Storage policies.
3. Continue function-by-function authorization review; do not blanket-revoke the 62 authenticated-executable SECURITY DEFINER functions.
4. Enable and verify leaked/compromised-password protection in Supabase Auth, then verify email confirmation, redirect allowlists, rate limits, backups, and monitoring.
5. Complete privacy/legal review and the real-device iPhone walkthrough with two independent synthetic accounts.
6. Verify the separate private preview deployment before inviting the 20–50 closed-beta pairs.

## 5. Guardrails and actions taken

- No live staging DDL, grants, migration ledger, data, or Auth settings were changed.
- No migration repair, migration application, or deployment was performed.
- `main` and production were not touched.
- PR #22 remains draft and unmerged.
- Do not merge or deploy until the migration provenance and native schema comparison are independently reviewed and the owner-controlled beta gates are closed.


## Exact-head CI refresh — 14 December 2026, 20:49 UTC

Candidate application/security head: `e5edd32cd3d0b8db4f6ce7035535ac372a9e2989` (PR #22 merge ref `635b1865ea88ac44ce27b1d45b9cdd46dc4195ed`).

- Pull-request workflow `49388834275` completed successfully; all three jobs passed: frontend syntax, Intelligence Edge Function type-check, and database tests.
- The database job passed **51 pgTAP files / 946 assertions**.
- The security-grants test now verifies that all 26 named relationship-control SECURITY DEFINER functions have an empty `search_path` and are not executable by `anon`; the exact-head suite passed this assertion.
- Migration immutability passed: **129 new forward-only migrations**, with no existing migration modified or deleted.
- Generated development bootstrap parity passed: it matches all **160 ordered migrations**.
- Both independent-authenticated-browser scenarios passed. Gallery isolation verified that a second account cannot read another account's gallery metadata or private Storage object. Relationship/task lifecycle covered direct Connect, realtime chat, role-governed online presence, private physical Roulette, reports, boundary consent withdrawal, task acceptance/completion/decline, block/exit safety, and relationship-only profile-photo behavior.

This is exact-head isolated CI evidence only. It does not resolve the live migration-history provenance or native schema-only parity gates, and it does not authorize applying migrations, repairing the live ledger, merging PR #22, or deploying. No live staging DDL, grants, Auth settings, migration ledger, data, `main`, or production resource was changed.


## Migration inventory refresh — current PR head, 14 December 2026

A fresh read-only comparison was run against candidate commit `ca564f8eaa2be5a9305ba904446541d655f68c39` and the live staging `schema_migrations` ledger. The comparison normalizes 12- or 14-digit timestamp prefixes in candidate filenames and ledger names; it does not infer SQL equivalence.

| Inventory | Count |
|---|---:|
| Candidate migration files | 160 |
| Live ledger rows | 124 |
| Distinct normalized live-ledger names | 122 |
| Normalized names represented on both sides | 117 |
| Candidate names without a normalized ledger-name match | 43 |
| Live ledger names without a candidate source filename | 5 |
| Exact candidate filename-version matches in live ledger | 5 |

The five ledger-only normalized names remain: `allow_self_declaration_after_pending_assurance`, `checkbox_only_18_plus_declaration`, `lock_down_internal_age_helpers`, `restrict_ruleset_trigger_function`, and `slave_roulette_access_policy_hardening`. The two duplicated ledger names remain `refine_chat_history_rls` and `remove_chat_help_bypass`.

The 43 candidate-only names are forward additions or name mismatches and are not, by themselves, proof that their SQL effects are absent. The five exact version matches are likewise not sufficient to establish whole-schema parity. Recover SQL provenance and perform the native schema-only comparison before any migration repair or deployment. This audit was read-only; no live schema, grants, migration ledger, Auth settings, data, `main`, or production resource was changed.
