# DOMINUS migration reconciliation — 14 December 2026

## Scope and safety

This report records a read-only comparison between candidate branch `release-candidate/staging-clean-2026-12-13` and the live staging migration inventory returned by Supabase. The migration inventory was refreshed after the candidate DOB-cleanup migration was added. It does not modify the database or migration ledger.

**Do not run `supabase db push`, `supabase migration repair`, `apply_migration`, `db reset --linked`, or any bulk DDL against staging as a consequence of this report.** A name/version inventory is not proof of SQL equivalence or schema parity.

## Inventory

| Measure | Result |
|---|---:|
| Candidate migration files | 162 |
| Live migration ledger rows | 124 |
| Distinct normalized live names | 122 |
| Names present on both sides | 117 |
| Candidate filenames without a normalized live-name match | 45 |
| Live names without a candidate source filename | 5 |
| Exact candidate filename-version matches in live ledger | 5 |
| Duplicate live normalized names | 2 (two rows each) |
| Shared names with a non-matching version | 112 |

Normalization removes a leading numeric prefix from a filename/name and the `.sql` suffix. This is only an inventory aid; it cannot establish that two SQL bodies are equivalent.

## Exact version matches

Only these five candidate file versions exactly match a live ledger version:

| Version | Live ledger name | Candidate file |
|---|---|---|
| `20261206082313` | `relationship_ruleset_requests` | `20261206082313_relationship_ruleset_requests.sql` |
| `20261206083230` | `allow_repeat_ruleset_requests_after_response` | `20261206083230_allow_repeat_ruleset_requests_after_response.sql` |
| `20261206083336` | `harden_ruleset_request_acceptance` | `20261206083336_harden_ruleset_request_acceptance.sql` |
| `20261206084028` | `optimize_ruleset_request_rls` | `20261206084028_optimize_ruleset_request_rls.sql` |
| `20261206223831` | `revoke_birthdate_age_rpc` | `20261206223831_revoke_birthdate_age_rpc.sql` |

The other 112 shared names have version mismatches. Do not repair those versions by guessing.

## Candidate files with no normalized live-name match

These 45 files need classification as candidate-only, renamed/squashed historical work, or a genuine not-yet-applied migration:

```text
202612050024_restrict_ruleset_guard_execution.sql
20261206220000_stop_roulette_when_relationship_paused_or_ended.sql
20261208080000_connect_role_preferences.sql
20261209220000_roulette_private_delivery_and_undefined_permissions.sql
20261209230000_roulette_chat_only_entry_and_privacy.sql
20261210110000_chat_safety_signal_bypass.sql
20261210120000_remove_chat_safety_shortcuts.sql
20261211003000_profile_photo_block_access.sql
20261211057000_enforce_relationship_block_access.sql
20261211058000_guard_relationship_blocked_rpcs.sql
20261211059000_revoke_online_visibility_after_block.sql
20261211060000_participant_boundary_profiles.sql
20261211070000_roulette_boundary_enforcement.sql
20261211080000_roulette_boundary_integration.sql
20261211090000_participant_boundary_consent.sql
20261211100000_roulette_boundary_transition_guard.sql
20261211110000_roulette_soft_boundary_consent.sql
20261212120000_informational_relationship_boundary_lists.sql
20261212130000_relationship_private_profile_photo.sql
20261212140000_asymmetric_gallery_authority.sql
20261212160000_private_physical_roulette_options.sql
20261212170000_enforce_gallery_block_revocation.sql
20261212180000_restore_top_governed_relationship_pause.sql
20261212181000_restore_private_roulette_role_permissions.sql
20261212190000_enforce_relationship_photo_revocation.sql
20261212200000_enforce_private_gallery_storage_restriction.sql
20261213090000_require_sender_profile_consent_for_likes.sql
20261213100000_require_visible_profiles_for_private_connect.sql
20261213110000_preserve_relationship_chat_when_profile_hidden.sql
20261213120000_preserve_relationship_exit_after_block.sql
20261213130000_backfill_existing_relationship_block_revocations.sql
20261213140000_preserve_relationship_chat_when_profile_hidden_in_eligibility.sql
20261213150000_harden_counterproposal_role_validation.sql
20261213160000_revalidate_connect_eligibility_on_response.sql
20261213170000_guard_relationship_points_after_block.sql
20261213180000_guard_permission_workflows_after_block.sql
20261213190000_guard_remaining_relationship_controls_after_block.sql
20261213200000_secure_ask_grant_consumption_trigger.sql
20261213210000_guard_remaining_controls_after_block.sql
20261213220000_online_visibility_revocation_error_contract.sql
20261214100000_revalidate_schedule_age_and_preserve_refusal.sql
20261214110000_revoke_schedule_history_read_after_block.sql
20261214120000_enforce_relationship_state_eligibility.sql
20261214130000_clear_legacy_self_declared_birth_dates.sql
20261214140000_harden_ruleset_questionnaire_author_guard.sql
```

Many of these are recent candidate hardening migrations and are expected not to be present in the older live staging ledger. The older entries in this list still need explicit classification; do not assume every mismatch is a pending deployment.

## Live ledger names without a candidate source filename

| Live version | Live ledger name |
|---|---|
| `20261206220931` | `allow_self_declaration_after_pending_assurance` |
| `20261206222625` | `checkbox_only_18_plus_declaration` |
| `20261206222638` | `lock_down_internal_age_helpers` |
| `20261205145336` | `202612050024_restrict_ruleset_trigger_function` |
| `20261209122836` | `slave_roulette_access_policy_hardening` |

The original SQL bodies for the five ledger-only names were retrieved from `statements text[]` and compared against the candidate tree. Three age-related entries are represented by the candidate's DOB/checkbox flow and helper revocations, one ruleset entry maps to the candidate's renamed revoke migration, and the Roulette hardening entry maps to the candidate's final policy migration. The remaining non-executable DOB helper body difference is documented below.

## Verified historical rename mapping

Live ledger version `20261205145336` is named `202612050024_restrict_ruleset_trigger_function`. The candidate file `202612050024_restrict_ruleset_guard_execution.sql` contains:

```sql
revoke all on function public.guard_relationship_ruleset_context() from public, anon, authenticated;
```

Git commit `d095e1b81826863e102a1323658c0d9e15532d52` introduced this same executable statement. The live ledger's `statements` column stores the applied SQL text; a read-only query confirmed that the `REVOKE ALL ON FUNCTION` statement matches, although the comments differ. This is now a verified SQL-effect mapping for this pair, not merely a filename guess.

The next live ledger entry, version `20261205145854`, is named `202612050025_restrict_ruleset_trigger_function_execute`; the candidate has `202612050025_restrict_ruleset_trigger_function_execute.sql`. The names align after normalization, but the live ledger version is different from the candidate filename version.

## Applied SQL-body comparison — read-only follow-up

The live `supabase_migrations.schema_migrations` table has a `statements text[]` column. The original applied SQL is therefore available for direct comparison; the earlier assumption that the ledger lacked the SQL body was incorrect and is superseded by this section.

Verified comparisons:
- `slave_roulette_access_policy_hardening` (live version `20261209122836`) has the same policy SQL body as candidate file `20261209190000_slave_roulette_access_policy.sql`; the migration was renamed/re-timestamped in the candidate.
- Both rows named `refine_chat_history_rls` have identical SQL bodies (one distinct body hash across two rows). Candidate file `20261207140000_refine_chat_history_rls.sql` carries that same policy change.
- Both rows named `remove_chat_help_bypass` have identical SQL bodies (one distinct body hash across two rows). Candidate file `20261211052000_remove_chat_help_bypass.sql` carries the same function removal.
- The ruleset-trigger ledger row stores the same executable revoke statement as candidate file `202612050024_restrict_ruleset_guard_execution.sql`; only explanatory comments differ.
- The live no-argument `public.declare_adult()` definition matches the candidate checkbox-only flow in `20261207210000_remove_untrusted_signup_age_metadata.sql`. Live staging confirms authenticated can execute this no-argument RPC, while the legacy date-argument RPC and `record_self_declared_age(uuid,date)` are not executable by authenticated or anon. The signup metadata trigger/handler is absent on live staging, matching the candidate's later removal.

**A real privacy omission was found and corrected in the candidate:** live migration `checkbox_only_18_plus_declaration` includes a backfill that clears previously stored `date_of_birth` values for `provider='self_declaration'`. The candidate's corresponding checkbox-only migration removed the old signup handler and introduced the no-DOB flow, but omitted that bulk cleanup. Candidate migration `20261214130000_clear_legacy_self_declared_birth_dates.sql` now performs the same targeted cleanup. The database test was extended to seed a legacy self-declared DOB and verify that the checkbox-only declaration clears it. This new migration has not been applied to live staging.

A read-only aggregate check on live staging found 0 self-declared age rows with a non-null `date_of_birth` and 2 self-declared rows with it already null; no individual DOB values were read. The live historical backfill has therefore already cleaned the current staging data. The candidate's new forward migration preserves that cleanup when the candidate history is installed elsewhere.

One residual definition difference remains for the legacy, non-executable `record_self_declared_age(uuid,date)` helper: the applied live helper and candidate helper bodies differ. The helper is not executable by browser roles on live staging, and the candidate revokes that access as well; the current UI uses `declare_adult()`, not the DOB helper. Keep this as a schema-parity item for dependency review rather than assuming it is a user-facing bypass.

## Shared-name SQL body audit

A direct comparison was performed for all 119 live ledger rows whose normalized names are shared with the candidate's 117 distinct names (the two duplicate ledger names account for two extra rows). After removing SQL comments and normalizing whitespace, 113 row bodies match; six row-level differences were inspected and classified:

1. `expand_ruleset_questionnaire` — live version `20261206215737`, candidate `20261206120000_expand_ruleset_questionnaire.sql`. Candidate adds bounded answer validation and requires a concrete rule before proposal. Its author check was less null-safe than staging; forward migration `20261214140000_harden_ruleset_questionnaire_author_guard.sql` now uses `auth.uid() IS DISTINCT FROM old.created_by`, with a pgTAP assertion.
2. `roulette_completion_subject` — live version `20261207133020`, candidate `20261207150000_roulette_completion_subject.sql`. Candidate retains the data update and adds a fail-fast check that every active completion criterion explicitly names Sub.
3. `remove_untrusted_signup_age_metadata` — live version `20261207182100`, candidate `20261207210000_remove_untrusted_signup_age_metadata.sql`. Candidate restates the no-argument `declare_adult()` function already created by an earlier live migration, then removes the signup trigger/handler. The final function definition and removal state match; the omitted historical-DOB backfill was separately restored by candidate migration `20261214130000_clear_legacy_self_declared_birth_dates.sql`.
4. `slave_roulette_access_policy` — live version `20261209115909`, candidate `20261209190000_slave_roulette_access_policy.sql`. The candidate's final policy matches the later live ledger entry `slave_roulette_access_policy_hardening` (version `20261209122836`); the earlier live policy is superseded.
5. `storage_policy_scoped_age_checks` — live version `20261210152837`, candidate `20261211005300_storage_policy_scoped_age_checks.sql`. The candidate drops/recreates `can_read_profile_photo(text)` and renames its argument from `p_owner_id` to `owner_path`; the access logic is otherwise equivalent. Current frontend files do not call this helper through RPC; the Storage policy calls it. Keep the argument-name change visible as an internal API-surface difference.
6. `undecided_relationship_tasks` — live version `20261210201906`, candidate `20261211054000_undecided_relationship_tasks.sql`. Authorization and state logic match; only the explanatory exception text differs.

This is a migration SQL-body comparison, not a native final-catalog schema diff. The separate legacy `record_self_declared_age(uuid,date)` helper body remains different; it is not executable by authenticated or anon on live staging, and the candidate also revokes browser execution.

## Duplicate ledger names

| Normalized name | Live ledger versions |
|---|---|
| `refine_chat_history_rls` | `20261207111632`, `20261207112554` |
| `remove_chat_help_bypass` | `20261210194130`, `20261210194700` |

Both duplicate pairs are now confirmed to contain identical SQL bodies (one distinct body hash per pair). This establishes that the duplicate rows do not represent two different SQL changes; retain the historical rows and do not delete or repair them without a separately reviewed migration-ledger plan.

## Follow-up code change — legacy DOB cleanup

Candidate migration `20261214130000_clear_legacy_self_declared_birth_dates.sql` now mirrors the historical privacy cleanup found in the live `checkbox_only_18_plus_declaration` SQL: it clears non-null `date_of_birth` values only for `provider='self_declaration'`. The existing signup-age pgTAP file now seeds a synthetic legacy DOB and verifies that the checkbox-only `declare_adult()` flow clears it. The generated `supabase/setup_dev.sql` bootstrap was extended with the new ordered migration. This does not touch live staging.

The remaining age-related source mismatch is the body of the legacy, non-executable `record_self_declared_age(uuid,date)` helper. Live staging and candidate both deny browser execution; candidate UI uses the no-argument `declare_adult()` RPC. Keep the helper-body difference visible for final schema-parity review rather than silently treating it as identical.

## Required next evidence

1. Review the non-executable legacy DOB helper definition and the Storage helper argument-name difference; do not change either without a dependency/API decision.
2. Run a native schema-only comparison of the live staging project against a clean database built from this candidate, covering public schema objects, grants, RLS policies, functions, triggers, publications, and the custom Storage policies used by DOMINUS.
3. Classify each candidate-only migration as unapplied, superseded/squashed, or already represented by a verified equivalent SQL change.
4. Only after independent review, prepare a staged migration reconciliation plan with explicit forward-only steps and rollback/restore strategy.

## Verification context

Candidate code head `ce2d526348253f406e16041f572ce36f1a1dd440` passed push workflow `49407584409` and PR workflow `49407594423`; all three jobs passed in both. The PR database job passed 51 pgTAP files / 949 tests, migration immutability, generated-bootstrap parity, private-gallery isolation in two authenticated browsers, and the relationship/task lifecycle in two authenticated browsers.

This verifies a clean candidate install and application behavior. It does not prove live staging schema parity or authorize deployment.


## Focused candidate-only classification — 15 December 2026

A further read-only pass checked the early candidate-only entries against the live ledger SQL and final staging catalog. This is a focused classification, not a complete 45-file disposition.

| Candidate file | Finding | Classification / consequence |
|---|---|---|
| `20261206180000_18_plus_self_declaration.sql` | Live ledger contains `18_plus_self_declaration` at version `20261206220609`; its stored SQL contains the same DOB column, self-declaration helper, and trigger setup. | Already represented in live history; this is not a pending migration. |
| `20261206220000_stop_roulette_when_relationship_paused_or_ended.sql` | Live ledger contains `stop_roulette_when_relationship_inactive` at `20261207065931`; the final trigger and function exist in staging. The candidate trigger adds a WHEN filter, while the candidate function writes `resolved_at=now()` and the live body preserves an existing timestamp with `coalesce`. | Historical effect is present, but the function-body difference must remain in the parity review; do not mark as byte-identical or replay it. |
| `20261208080000_connect_role_preferences.sql` | Candidate adds a profile-level preference. Later candidate migration `20261208142000_profile_pair_connect_intents.sql` explicitly moves intent to each sender/recipient pair in `likes.relation_intent` and drops the profile-level column. The live staging profile has no `connect_role_preference` column. | Superseded design; do not deploy this migration independently. The pair-specific intent migration is the intended model and must be reconciled as a unit. |
| `20261209220000_roulette_private_delivery_and_undefined_permissions.sql` and `20261209230000_roulette_chat_only_entry_and_privacy.sql` | Live staging `roulette_sessions` has neither `delivery_mode` nor `local_approved_at`; the corresponding final delivery-mode change is therefore absent from the live catalog. | Genuine candidate feature/security work not yet represented in staging. Requires controlled migration planning, including review of the data backfill and private-by-default behavior. |
| `20261210110000_chat_safety_signal_bypass.sql` and `20261210120000_remove_chat_safety_shortcuts.sql` | The pair's net final state removes the temporary chat safety-signal bypass and its helper/notification entry points. Live staging has no `send_chat_safety_signal` or `notify_chat_safety_signal` function/trigger, and its current message guard contains no safety-signal bypass. | The final no-bypass behavior is represented in the current live catalog, but the historical path is not proven by a one-to-one migration mapping. Preserve the separate non-chat Help/withdrawal/block/report controls; do not reintroduce a chat bypass from the intermediate migration. |

The initial focused check also corrected an inventory pitfall: the live name `18_plus_self_declaration` begins with digits that are part of its name, not a timestamp prefix. Normalization must strip only a 12–14 digit migration timestamp followed by an underscore; stripping any leading digits incorrectly makes this already-applied migration appear missing.

The remaining candidate-only entries have not been exhaustively classified in this pass. In particular, the later block-revocation, Connect-eligibility, boundary, gallery, points, permissions, and schedule hardening migrations remain candidate-only until each is mapped to live SQL and catalog state. The live absence of the private Roulette delivery columns confirms at least one substantive feature gap; it does not justify applying the entire candidate migration set.

No staging DDL, data change, grant change, migration-ledger repair, Auth setting change, `main` change, or production change was performed.


## Second focused classification — block, boundary, gallery and control hardening

Read-only catalog checks on staging confirm that the following candidate changes are **not** represented by the current live schema, unless stated otherwise:

| Candidate migration group | Live evidence | Disposition |
|---|---|---|
| `20261211057000_enforce_relationship_block_access.sql`, `20261211058000_guard_relationship_blocked_rpcs.sql`, `20261213130000_backfill_existing_relationship_block_revocations.sql` | No `relationship_access_revocations` table, no `can_access_relationship_content` or `record_relationship_access_revocation` function, and no blocked-write guard function exists in staging. | Substantive security gap. These migrations form a dependency chain: durable revocation table/trigger/helper first, write/RPC guards next, then backfill existing block pairs. Do not apply any one of them in isolation. Unblocking must not restore access. |
| `20261211060000_participant_boundary_profiles.sql`, `20261211070000_roulette_boundary_enforcement.sql`, `20261211080000_roulette_boundary_integration.sql`, `20261211090000_participant_boundary_consent.sql`, `20261211100000_roulette_boundary_transition_guard.sql`, `20261212120000_informational_relationship_boundary_lists.sql` | No boundary catalog/profile/items/consent tables or Roulette boundary-classification functions exist in staging. | Feature/security work not yet deployed. The final intended design is the **informational boundary list** in migration `20261212120000`. It supersedes the earlier soft-boundary approval implementation; do not deploy the intermediate `20261211110000_roulette_soft_boundary_consent.sql` as a standalone feature. The final model must not turn a soft boundary into an actionable permission or separate approval flow. |
| `20261211110000_roulette_soft_boundary_consent.sql` | Its approval and approval-event tables are absent in staging; later candidate migration `20261212120000` rewrites the model to informational lists and hard-boundary enforcement. | Superseded intermediate design. Retain in immutable migration history, but reconcile to the final informational model only. |
| `20261212130000_relationship_private_profile_photo.sql`, `20261212190000_enforce_relationship_photo_revocation.sql` | No `relationship_private_profile_photos` table or associated relationship-photo read/set/get helpers exist in staging. | New relationship-private profile-photo feature and its revocation enforcement are not deployed. Treat the two migrations as one ordered feature/security unit. |
| `20261212140000_asymmetric_gallery_authority.sql`, `20261212170000_enforce_gallery_block_revocation.sql`, `20261212200000_enforce_private_gallery_storage_restriction.sql` | Staging has the earlier gallery permission table and gallery helpers, but lacks the durable relationship access revocation helper and the restrictive Storage policy `Private gallery durable relationship restriction`. | Existing gallery model has later candidate hardening not represented in staging. The restrictive Storage policy matters because permissive Storage policies combine with OR; it must be reviewed with the helper and durable block-revocation chain. |
| `20261212160000_private_physical_roulette_options.sql` and `20261212181000_restore_private_roulette_role_permissions.sql` | Staging has `display_mode`, `interaction_mode`, and the top-only confirmation columns, but lacks `delivery_mode`. | Partial feature overlap only. The new options RPC and local/private delivery behavior are not proven present; do not infer completion from the older columns. |
| `20261213090000_require_sender_profile_consent_for_likes.sql` | Staging has the policy with the same name. | The policy object exists, but its expression must be compared before classifying it as equivalent. Presence by name alone is not proof. |
| `20261213100000_require_visible_profiles_for_private_connect.sql`, `20261213110000_preserve_relationship_chat_when_profile_hidden.sql` | Staging already has exact-ID lookup/invite functions and the profile-hidden relationship chat path. | The core behavior is represented in the live catalog. The exact function bodies and grants still belong in the native schema diff; do not replay solely because filenames are absent. |
| `20261213120000_preserve_relationship_exit_after_block.sql` | A fresh catalog query found no public `end_relationship(uuid)` RPC in staging. The existing `guard_relationship_state()` trigger does allow a participant's active/paused relationship transition to `ended`, but that is a different API path. | Candidate adds an explicit SECURITY DEFINER `end_relationship(uuid)` RPC that checks participant identity and deliberately does not require the shared-content access helper. Treat it as a new, useful exit API; verify both RPC and direct status-transition behavior after block. |
| `20261213150000_harden_counterproposal_role_validation.sql`, `20261213170000_guard_relationship_points_after_block.sql`, `20261213180000_guard_permission_workflows_after_block.sql`, `20261213190000_guard_remaining_relationship_controls_after_block.sql`, `20261213200000_secure_ask_grant_consumption_trigger.sql`, `20261213210000_guard_remaining_controls_after_block.sql`, `20261213220000_online_visibility_revocation_error_contract.sql` | Staging contains the major invitation, points, permission, and chat guard functions, but does not contain the durable relationship access helper these guards depend on. | Treat these as dependent hardening, not isolated RPC replacements. Review the final function bodies as a group after the durable revocation foundation is reconciled. The ask-grant trigger must retain one-time grant consumption atomically. |
| `20261214100000_revalidate_schedule_age_and_preserve_refusal.sql`, `20261214110000_revoke_schedule_history_read_after_block.sql`, `20261214120000_enforce_relationship_state_eligibility.sql` | Staging has schedule and relationship-state functions, but lacks the durable relationship access helper. | Candidate adds eligibility and post-block controls to existing functions/policies. These must be compared and tested as a dependency set, including that refusal and either-participant exit remain possible after a block. |

### Key dependency and product decisions

1. **Durable block revocation is foundational.** The current staging catalog does not have the revocation table/helper. A block must revoke every historical relationship between the pair, including gallery, photos, tasks, schedules, Roulette, points, permissions, online presence and control actions. Unblocking must not silently restore shared access.
2. **Exit is an exception by design.** A participant must still be able to end/leave a relationship after blocking; a global access guard must not accidentally prevent that safety action.
3. **Boundary model is informational.** The final candidate migration changes the boundary model away from a separate soft-boundary approval workflow. This matches the product decision: boundary lists communicate limits; they are not themselves a permission engine. Roulette may enforce hard boundaries, but must not reinterpret soft boundaries as granted consent.
4. **Gallery hardening must include Storage.** Database RLS alone is insufficient if an older permissive Storage policy can still authorize object reads. The restrictive policy and the helper need a single reviewed final state.
5. **Roulette delivery is only partially present in staging.** Existing interaction/display/top-only columns do not prove private local delivery is implemented; `delivery_mode` is absent.

These findings identify real staging gaps, but do not authorize a bulk migration push. A native schema-only dump/diff and a two-account test plan remain prerequisites. No live database change was made during this pass.


## Third focused catalog comparison — points, permissions and block trigger (15 December 2026)

A further read-only inspection compared the live staging function definitions, direct-read RLS policies and block triggers against candidate migrations 20261211057000, 20261213170000, and 20261213180000.

### Confirmed live staging gaps

- The only non-internal trigger currently attached to public.blocks is close_chats_after_block, which calls close_chats_for_user(). There is no blocks_revoke_relationship_access trigger.
- Live staging has no durable revocation table/helper (as noted above).
- The live SECURITY DEFINER functions add_relationship_points, apply_relationship_point_action, get_relationship_points_state, and revoke_relationship_point_action are executable by authenticated, but their current definitions do not call can_access_relationship_content.
- The live permission workflow functions request_relationship_permission, respond_relationship_permission, revise_relationship_permission_request, request_permission_to_ask, and respond_permission_to_ask are also executable by authenticated and do not call the durable access helper.
- The direct-read policies on relationship_point_entries, relationship_point_actions, and relationship_point_threshold_events currently use only is_relationship_participant(relationship_id). The ask-request read/update policies use the same participant-only check. The permission-request read policy checks relationship membership, not durable revocation.
- The task read/update policies likewise use is_relationship_participant; the insert policy checks creator/assignee and active relationship but not durable revocation.

This means the gap is not limited to new writes. After a block, staging's current direct table policies can still authorize reads of historical point, permission/ask, and task records based on participant status. The candidate point and permission migrations replace these policies with can_access_relationship_content(relationship_id) and add the same guard to the relevant SECURITY DEFINER RPCs.

### Candidate migration coverage reviewed

- 20261211057000_enforce_relationship_block_access.sql creates the revocation table, records revocation for every historical relationship row between the blocked pair, installs the block-insert trigger, and defines the shared access helper. The helper denies access both when a bilateral block exists and when a durable revocation row exists. Removing a block alone therefore does not restore access.
- 20261213170000_guard_relationship_points_after_block.sql guards point balance reads, point awards/deductions, action activation and action revocation, and changes the direct-read policies for point entries/actions/threshold events.
- 20261213180000_guard_permission_workflows_after_block.sql guards both permission-request workflows and ask-permission workflows, and tightens direct-read policies for permission/ask records.
- 20261213200000_secure_ask_grant_consumption_trigger.sql changes the chat insert trigger to SECURITY DEFINER with a fixed empty search path and revokes direct browser execution. Its single-message grant is consumed inside the trigger in the same transaction as the message insert; retain this atomic behavior during reconciliation.
- 20261211058000_guard_relationship_blocked_rpcs.sql uses the durable helper for schedule, Roulette and gallery operations. It depends on the helper from 20261211057000 and must not be applied first.

### Required ordering and test cases

The migration plan must preserve this dependency order:

1. Create durable revocation storage, its block-insert trigger, and the access helper.
2. Install guards and restrictive RLS policies for tasks, schedule, Roulette, gallery, points, permissions/ask, online visibility, photos and remaining relationship controls.
3. Backfill revocations for existing block pairs, covering all historical relationship rows for each pair.
4. Verify the exception path: either participant can still leave/end a relationship after a block; a global shared-content guard must not block that safety action.
5. Verify that unblocking does not restore any revoked relationship content. Any future restoration must require a distinct explicit reauthorization flow.

Minimum two-account regression cases must include: block before point award; block before point-action activation; block before permission request/response; block while an ask grant is pending or active; read historical point/permission/task rows after block; attempt all corresponding writes after block; unblock and retry reads/writes; end the relationship while blocked; and confirm single-message ask grants cannot be reused or consumed by a participant other than the requester.

### CI status for the inspected candidate head

Candidate head a496a1d55f9b09b91702cdc013c8bbc6fffa167f completed both GitHub Actions runs successfully:
- Push run 49488876681: database-tests, frontend-syntax, and intelligence-function-check all passed.
- Pull-request run 49488883318: the same three jobs all passed.

CI success verifies the candidate checks on this commit; it does not apply the missing migrations to staging and does not replace the required native schema diff or two-account live staging verification.

No staging DDL, data change, grant change, migration-ledger repair, Auth setting change, main change, or production change was performed.


### Exit-path clarification — explicit RPC is absent from live staging

A focused read-only catalog query corrected the earlier statement that staging already had an end_relationship(uuid) function: no such public RPC exists in the live staging catalog. The current guard_relationship_state() trigger does permit either participant to transition an active or paused relationship to ended, and the candidate state-eligibility migration applies the durable access check only when moving into active/counter_proposed states, not when ending. Candidate migration 20261213120000_preserve_relationship_exit_after_block.sql additionally introduces a SECURITY DEFINER end_relationship(uuid) RPC. It checks that the caller is one of the two participants, accepts active or paused relationships, and intentionally does not call can_access_relationship_content(). This is the correct safety exception in principle, but the eventual two-account test must prove that a blocked participant can still exit through the UI/API and that the RPC cannot end another user's relationship.


## Fourth focused comparison — remaining ruleset and pause-history policies (15 December 2026)

A further read-only policy inspection found two additional shared-content paths that were not yet covered by the candidate's durable block-revocation guards:

- `relationship_ruleset_requests`: staging's SELECT and UPDATE policies authorize by `requested_by` / `requested_from` user ID alone, and its INSERT policy checks participant identity but not durable relationship access. A user could therefore continue reading or changing request history after block, and could create a new request after the block row is removed even though the relationship remains durably revoked.
- `relationship_control_pause_periods`: staging's SELECT policy checks only `is_relationship_participant(relationship_id)`, so it does not hide historical control-pause periods after durable revocation.

The candidate's existing `20261213190000_guard_remaining_relationship_controls_after_block.sql` does correctly add `can_access_relationship_content` to ruleset read/insert/update policies and role-change-request history. It does not update the separate `relationship_ruleset_requests` or `relationship_control_pause_periods` policies. The online-presence preference table is RLS-enabled and grants no direct authenticated table privileges; its access is through the SECURITY DEFINER RPC. The current online visibility RPC, however, requires an active relationship even when turning visibility off. Candidate `20261213220000_online_visibility_revocation_error_contract.sql` fixes this safety/cleanup issue: disabling remains possible after block, pause, consent withdrawal or relationship end, while enabling requires current durable access.

### New candidate correction added

Added migration `20261214150000_guard_ruleset_requests_and_control_pause_after_block.sql` to the candidate branch. It replaces the ruleset-request SELECT, UPDATE and INSERT policies and the control-pause history SELECT policy with checks that require both participant identity and `can_access_relationship_content(relationship_id)`. This preserves ordinary access while active and unrevoked, but does not restore access after unblocking.

Added pgTAP file `supabase/tests/database/relationship_block_ruleset_pause_history_test.sql`. It creates two authenticated users and a relationship, seeds request/pause history, blocks the pair, checks that **both** participants lose access, verifies blocked updates do not alter request history, removes the block, and verifies historical reads and new request creation remain denied. The test passed in the full migration-applied pgTAP suite on candidate head `f24eadbe60fac4d90687f5fb8be7e0493dbc24cc`: both push and PR database jobs completed successfully, each covering 53 database test files. The same exact-head workflows also passed the independent two-account gallery, relationship/task, and Connect discovery browser scenarios. This is clean-install CI evidence only; it does not establish that the policy changes are present in live staging.

No live staging DDL, data change, grant change, migration-ledger repair, Auth setting change, `main` change, or production change was performed. The new migration and test exist only on the candidate branch pending CI and review.


## Fifth focused policy inventory — authenticated participant-only RLS paths (18 December 2026)

A fresh read-only query of `pg_policies` on live staging enumerated policies whose USING or WITH CHECK expression references `is_relationship_participant(relationship_id)`. It confirms that staging still has participant-only authorization on shared-content paths for:

- `relationship_ask_requests` read/update;
- `relationship_control_pause_periods` read;
- point-entry, point-action and point-threshold history reads;
- `relationship_ruleset_requests` insert (and the earlier read/update policies identified in the 15 December inspection);
- `relationship_rulesets` read/create/update;
- `relationship_tasks` read/create/update;
- `roulette_sessions` read, with role/delivery restrictions.

This is consistent with the earlier catalog findings: staging has not received the durable block-revocation foundation, so participant membership alone does not reliably revoke historical shared-content access. The query did not inspect row contents.

The exact candidate head `8246982c28b01cd0121b85475079a8b0cf6ec507` contains corresponding final policy guards in the generated clean-install bootstrap:

- tasks and Roulette session access require `can_access_relationship_content` through `20261211058000_guard_relationship_blocked_rpcs.sql`;
- point history policies require the helper through `20261213170000_guard_relationship_points_after_block.sql`;
- permission/ask history policies require the helper through `20261213180000_guard_permission_workflows_after_block.sql`;
- ruleset read/create/update policies require the helper through `20261213190000_guard_remaining_relationship_controls_after_block.sql`;
- ruleset-request read/insert/update and control-pause history read policies require the helper through `20261214150000_guard_ruleset_requests_and_control_pause_after_block.sql`.

The added 10-assertion pgTAP test `relationship_block_ruleset_pause_history_test.sql` exercises both participants losing ruleset-request and control-pause history access after block, denies updates, and proves unblocking does not restore access or allow a new ruleset request. It passed in both exact-head CI workflows. The wider 55-file / 996-test suite and all three browser scenarios also passed on this head.

**Disposition:** the candidate contains explicit final policy guards for every table identified in this focused inventory. This is not proof of final live/candidate catalog parity: live staging still lacks the durable revocation table/helper and associated triggers, and a native schema-only diff remains mandatory before any staging migration plan. Continue semantic review of SECURITY DEFINER and indirect read paths; a policy-expression inventory alone is not a complete authorization audit.

No live staging DDL, data, grants, migration ledger, Auth settings, `main`, or production resource was changed by this read-only comparison.


## Current exact migration inventory — 18 December 2026 (corrected normalization)

The inventory was recomputed from the candidate directory at `e969aac6207cffcb367d9373cc9431eb9f46c5df` and the live staging `supabase_migrations.schema_migrations` ledger. **Correction to the previous section:** ledger names can themselves contain a timestamp prefix (for example `202612050025_...`). The earlier comparison stripped prefixes only from candidate filenames, which incorrectly counted two already-matched ledger entries as missing. This corrected comparison strips only a leading 8–14 digit timestamp followed by an underscore from **both** candidate filenames and ledger names; ordinary numeric names such as `18_plus_self_declaration` are preserved. Version equality is still checked separately.

| Measure | Corrected result |
|---|---:|
| Candidate SQL migration files | 171 |
| Distinct candidate names | 171 |
| Live ledger rows | 124 |
| Distinct live ledger names | 122 |
| Candidate/live normalized-name matches | 117 |
| Candidate names with no live ledger name | 54 |
| Live ledger names with no candidate filename | 5 |
| Exact candidate/live version matches | 5 |
| Live duplicate names | 2 |

The two duplicate live names remain `refine_chat_history_rls` and `remove_chat_help_bypass`. The five live names without an identically normalized candidate filename are:

- `202612050024_restrict_ruleset_trigger_function`
- `allow_self_declaration_after_pending_assurance`
- `checkbox_only_18_plus_declaration`
- `lock_down_internal_age_helpers`
- `slave_roulette_access_policy_hardening`

Only these candidate migration versions exactly match a live ledger version: `20261206082313`, `20261206083230`, `20261206083336`, `20261206084028`, `20261206223831`. The remaining version differences must not be interpreted as proof that SQL effects are missing or present.

### Candidate filenames without a normalized live-name match

These 54 files are filename/name mismatches, **not** 54 proven unapplied migrations. Each must be classified by stored applied SQL, final live catalog state, dependencies and data effects before any rollout decision:

```text
202612050024_restrict_ruleset_guard_execution.sql
20261206220000_stop_roulette_when_relationship_paused_or_ended.sql
20261208080000_connect_role_preferences.sql
20261209220000_roulette_private_delivery_and_undefined_permissions.sql
20261209230000_roulette_chat_only_entry_and_privacy.sql
20261210110000_chat_safety_signal_bypass.sql
20261210120000_remove_chat_safety_shortcuts.sql
20261211003000_profile_photo_block_access.sql
20261211057000_enforce_relationship_block_access.sql
20261211058000_guard_relationship_blocked_rpcs.sql
20261211059000_revoke_online_visibility_after_block.sql
20261211060000_participant_boundary_profiles.sql
20261211070000_roulette_boundary_enforcement.sql
20261211080000_roulette_boundary_integration.sql
20261211090000_participant_boundary_consent.sql
20261211100000_roulette_boundary_transition_guard.sql
20261211110000_roulette_soft_boundary_consent.sql
20261212120000_informational_relationship_boundary_lists.sql
20261212130000_relationship_private_profile_photo.sql
20261212140000_asymmetric_gallery_authority.sql
20261212160000_private_physical_roulette_options.sql
20261212170000_enforce_gallery_block_revocation.sql
20261212180000_restore_top_governed_relationship_pause.sql
20261212181000_restore_private_roulette_role_permissions.sql
20261212190000_enforce_relationship_photo_revocation.sql
20261212200000_enforce_private_gallery_storage_restriction.sql
20261213090000_require_sender_profile_consent_for_likes.sql
20261213100000_require_visible_profiles_for_private_connect.sql
20261213110000_preserve_relationship_chat_when_profile_hidden.sql
20261213120000_preserve_relationship_exit_after_block.sql
20261213130000_backfill_existing_relationship_block_revocations.sql
20261213140000_preserve_relationship_chat_when_profile_hidden_in_eligibility.sql
20261213150000_harden_counterproposal_role_validation.sql
20261213160000_revalidate_connect_eligibility_on_response.sql
20261213170000_guard_relationship_points_after_block.sql
20261213180000_guard_permission_workflows_after_block.sql
20261213190000_guard_remaining_relationship_controls_after_block.sql
20261213200000_secure_ask_grant_consumption_trigger.sql
20261213210000_guard_remaining_controls_after_block.sql
20261213220000_online_visibility_revocation_error_contract.sql
20261214100000_revalidate_schedule_age_and_preserve_refusal.sql
20261214110000_revoke_schedule_history_read_after_block.sql
20261214120000_enforce_relationship_state_eligibility.sql
20261214130000_clear_legacy_self_declared_birth_dates.sql
20261214140000_harden_ruleset_questionnaire_author_guard.sql
20261214150000_guard_ruleset_requests_and_control_pause_after_block.sql
20261215100000_help_safety_pause_two_party_resume.sql
20261215110000_allow_withdraw_safety_resume_request.sql
20261215120000_require_caller_consent_for_private_id_lookup.sql
20261215130000_allow_safe_decline_after_relationship_revocation.sql
20261215140000_reject_null_relationship_role_change.sql
20261217100000_terminate_roulette_on_relationship_revocation.sql
20261217110000_preserve_schedule_exit_after_block.sql
20261218100000_tighten_schedule_safety_after_revocation.sql
```

### Classification progress from SQL and catalog review

| Candidate change(s) | Evidence so far | Current disposition |
|---|---|---|
| `202612050024_restrict_ruleset_guard_execution.sql` | Its executable REVOKE statement matches the live ledger's `202612050024_restrict_ruleset_trigger_function` entry; only comments/name differ. | Historical SQL effect represented; do not replay solely because the filename differs. |
| `20261206220000_stop_roulette_when_relationship_paused_or_ended.sql` | The live trigger/function effect exists, but the function body differs in how it preserves `resolved_at`. | Effect present with a definition difference; requires final-catalog review, not replay. |
| `20261208080000_connect_role_preferences.sql` | This profile-level preference was superseded by pair-specific intent; candidate later drops the profile column. | Superseded intermediate design; do not deploy independently. |
| `20261209220000_roulette_private_delivery_and_undefined_permissions.sql` and `20261209230000_roulette_chat_only_entry_and_privacy.sql` | Live `roulette_sessions` lacks `delivery_mode` and `local_approved_at`. | Substantive candidate gap; requires reviewed data/backfill and rollout plan. |
| `20261210110000_chat_safety_signal_bypass.sql` and `20261210120000_remove_chat_safety_shortcuts.sql` | Their final net effect removes the temporary chat bypass; current staging has no corresponding safety-signal RPC/trigger and its message guard has no bypass. | Final no-bypass state is represented; preserve independent Help/withdrawal/block/report controls. |
| `20261211057000_enforce_relationship_block_access.sql` and dependent block guards | Live staging lacks the durable revocation table/helper and block trigger. | Foundational security gap. Dependent points, permission, tasks, schedule, Roulette, gallery and visibility guards must be reconciled as one ordered set. |
| Boundary, gallery/photo and Connect-eligibility migrations from 11–15 December | Candidate creates boundary/profile/photo objects absent from staging and adds policy/RPC guards; the current table inventory shows nine candidate-only public tables. | Real schema/security scope remains to be mapped against native catalog and Storage policies; do not bulk apply. |
| Schedule and safety-pause migrations from 14–18 December | Candidate contains newer refusal/exit and two-party safety-resume behavior. | Review as a connected state-machine change; preserve safe decline, cancellation, stop, exit and report paths after revocation. |

The earlier detailed SQL-body audit remains relevant: 117 normalized names are shared; 119 live ledger rows map to those shared names because two names occur twice. The prior audit classified six row-level SQL-body differences, with 113 matching after comment/whitespace normalization. Duplicate rows have identical bodies. The old legacy DOB helper definition and Storage helper argument-name difference remain schema-parity review items.

**Important:** this corrected count supersedes the immediately preceding 56/7 result and older 45/5 snapshots in this document. The root cause was normalization asymmetry, not a change to the live database. No migration ledger rows were inserted, removed or repaired.

**Merge implication:** do not merge or deploy on the basis of filename counts. Continue mapping candidate-only files to applied SQL and live object state, then compare a native schema-only dump of staging with a clean candidate database. Produce a reviewed, forward-only rollout with explicit handling for already-applied effects, backfills, dependency order and restore strategy. No staging DDL, data, grants, migration ledger, Auth settings, `main`, or production resource was changed.


## Public table inventory cross-check — 18 December 2026

A read-only table-name comparison was made between the 35 public tables currently reported by live staging and the candidate's generated `supabase/setup_dev.sql` bootstrap at `2b822f64682a0a407b3607fff9df8bce6483bc5f`.

- All 35 live public table names are present in the candidate bootstrap.
- The candidate bootstrap defines nine additional public tables not currently present in live staging:
  - `relationship_access_revocations`
  - `boundary_attribute_catalog`
  - `participant_boundary_profiles`
  - `participant_boundary_items`
  - `roulette_activity_boundary_requirements`
  - `participant_boundary_consents`
  - `participant_roulette_soft_boundary_approvals`
  - `participant_roulette_soft_boundary_approval_events`
  - `relationship_private_profile_photos`

This is a useful object-inventory signal and confirms that the candidate adds concrete schema objects missing from staging. It is **not** a native schema-only diff: table-name matching does not compare columns, constraints, indexes, policies, triggers, functions, grants, extensions, enum types, Storage policies, or data/backfill requirements. It must not be used to declare schema parity or to authorize applying migrations.

Next required artifact remains a native schema-only dump of live staging compared with a clean candidate database, followed by a reviewed forward-only migration plan. No live DDL or data was changed.
