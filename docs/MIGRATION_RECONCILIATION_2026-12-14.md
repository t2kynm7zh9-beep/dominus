# DOMINUS migration reconciliation — 14 December 2026

## Scope and safety

This report records a read-only comparison between candidate branch `release-candidate/staging-clean-2026-12-13` and the live staging migration inventory returned by Supabase. The migration inventory was refreshed after the candidate DOB-cleanup migration was added. It does not modify the database or migration ledger.

**Do not run `supabase db push`, `supabase migration repair`, `apply_migration`, `db reset --linked`, or any bulk DDL against staging as a consequence of this report.** A name/version inventory is not proof of SQL equivalence or schema parity.

## Inventory

| Measure | Result |
|---|---:|
| Candidate migration files | 161 |
| Live migration ledger rows | 124 |
| Distinct normalized live names | 122 |
| Names present on both sides | 117 |
| Candidate filenames without a normalized live-name match | 44 |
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

These 44 files need classification as candidate-only, renamed/squashed historical work, or a genuine not-yet-applied migration:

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

The candidate tree has a current `18_plus_self_declaration` migration and a current `slave_roulette_access_policy` migration, but their existence does not prove equivalence to the three age-assurance entries or the older Roulette hardening entry. Original SQL provenance is required.

## One probable historical rename mapping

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

One residual definition difference remains for the legacy, non-executable `record_self_declared_age(uuid,date)` helper: the applied live helper and candidate helper bodies differ. The helper is not executable by browser roles on live staging, and the candidate revokes that access as well; the current UI uses `declare_adult()`, not the DOB helper. Keep this as a schema-parity item for dependency review rather than assuming it is a user-facing bypass.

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

1. Map the retrieved SQL bodies for the four remaining ledger-only names to candidate files or document why no equivalent source exists; keep the non-executable DOB helper definition difference visible.
2. Run a native schema-only comparison of the live staging project against a clean database built from this candidate, covering public schema objects, grants, RLS policies, functions, triggers, publications, and the custom Storage policies used by DOMINUS.
3. Classify each candidate-only migration as unapplied, superseded/squashed, or already represented by a verified equivalent SQL change.
4. Only after independent review, prepare a staged migration reconciliation plan with explicit forward-only steps and rollback/restore strategy.

## Verification context

Candidate code head `669e6072c743914a1d500092c5706625d38ad6bf` passed push workflow `49402541869` and PR workflow `49402552231`. The PR database job passed 51 pgTAP files / 947 tests, migration immutability, generated-bootstrap parity, private-gallery isolation in two authenticated browsers, and the relationship/task lifecycle in two authenticated browsers.

This verifies a clean candidate install and application behavior. It does not prove live staging schema parity or authorize deployment.
