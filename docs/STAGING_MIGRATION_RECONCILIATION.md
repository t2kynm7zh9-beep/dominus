# Staging migration reconciliation

Audit date: 2026-12-12  
Project: `DOMINUS-STAGING` (`utbuyvkivhedzbvbgvvg`)

## Guardrails

- Do not run `supabase/setup_dev.sql` against this project. It is only for a new, empty local project.
- Do not edit or delete a migration that has already been applied.
- Do not apply branch migrations to staging until PR #15 has complete green CI and the schema/history comparison has been reviewed.
- Reconcile with new forward-only migrations only after the actual staging state is understood.

## Observed migration history

The connected staging project reports 124 applied migration records. The current feature branch contains 142 migration files (including the new forward-only relationship-photo revocation fix). The first 31 migration files in `staging` and `feature/connect-card-polish` have identical Git blob contents, but the live database migration ledger contains several identifiers that do not have a same-named source file in the current branch:

| Applied migration record | Recorded version | Observation |
|---|---:|---|
| `202612050024_restrict_ruleset_trigger_function` | `20261205145336` | The tracked file at the corresponding early sequence is named `202612050024_restrict_ruleset_guard_execution.sql`; do not assume the SQL is identical. |
| `allow_self_declaration_after_pending_assurance` | `20261206220931` | No same-named tracked migration file found. |
| `checkbox_only_18_plus_declaration` | `20261206222625` | No same-named tracked migration file found. |
| `lock_down_internal_age_helpers` | `20261206222638` | No same-named tracked migration file found. |
| `slave_roulette_access_policy_hardening` | `20261209122836` | No same-named tracked migration file found. |

This is a migration-source/history discrepancy, not proof that the live schema is wrong. Some effects may have been incorporated into later tracked migrations; that must be established by comparing the actual database objects and policies with the source, not by guessing from names.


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
