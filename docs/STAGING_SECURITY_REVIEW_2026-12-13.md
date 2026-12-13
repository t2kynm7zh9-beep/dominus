# Staging security review — 13 December 2026

## Scope and evidence

This is a read-only review of the connected Supabase staging project, compared with the release-candidate source and its CI tests. No staging schema, grants, data, migration ledger, Auth settings, or production resources were changed.

The GitHub CI evidence is separate: the candidate was tested on an isolated local Supabase stack built from its migrations. A green local CI run is not evidence that live staging has the same schema.

## Confirmed staging findings

| Area | Live staging observation | Candidate direction | Release impact |
|---|---|---|---|
| Private DOMINUS-ID lookup | The lookup does not require the caller's active profile consent. | Require caller age assurance and active consent; keep exact-ID lookup independent of public profile visibility. | Blocker until reconciled and deployed. |
| Direct Connect invitation | A NULL role proposal can pass the existing validation path. | Explicitly reject NULL and unsupported roles. | Blocker until reconciled and deployed. |
| Gallery permission | A Sub/Slave participant can call the staging permission RPC to change their own gallery permission. | Only Dominant/Undefined may control their own gallery visibility; Dominant retains access to the Sub/Slave gallery under the product's asymmetric rule. | High-priority blocker. |
| Pending Roulette task RPC | Authenticated callers can execute the staging RPC. | Candidate revokes direct execution and tests denial; task delivery remains through the intended chat/task workflow. | High-priority blocker pending end-to-end reconciliation. |
| Established relationship chat | Staging eligibility remains coupled to public profile visibility. | Candidate preserves established relationship chat when a profile is hidden, while retaining age, consent, block, and durable-revocation checks. | Blocker until deployed and verified. |

These observations are from live catalog/function-definition inspection. Do not describe them as runtime exploit demonstrations unless a separate authenticated test reproduces them.

## Additional security observations

- Seven RLS-enabled tables were reported without policies: `age_assurance`, `intelligence_usage`, `relationship_presence_preferences`, `roulette_activity_pool`, `roulette_ready`, `roulette_responses`, and `user_presence`. A follow-up privilege check found no direct SELECT or INSERT grants to `anon` or `authenticated` on these tables. This reduces direct-table exposure but does not replace review of privileged RPCs, triggers, service-role access, or indirect data paths.
- Supabase Advisor reports 62 SECURITY DEFINER functions executable by `authenticated`. This is a review queue, not a count of confirmed vulnerabilities. Each function must be assessed for caller identity, participant/owner checks, consent, age assurance, block/revocation state, row locking where needed, fixed search_path, and returned data.
- The reviewed staging definitions use an empty/fixed search_path for the sampled SECURITY DEFINER functions. This is a useful hardening property, not proof that their authorization logic is correct.
- Supabase Auth leaked-password protection is disabled. Enable and verify it in the Dashboard before any real-user beta.
- Email confirmation, redirect allowlists, rate limits, backups, and monitoring still require live configuration verification.

## Candidate checks reviewed

The candidate contains database assertions for exact-ID lookup with hidden profiles, consent and block eligibility, invalid/NULL role rejection, asymmetric gallery authority, and established relationship chat while profiles are hidden. The CI workflow also runs two independent authenticated browser sessions for private gallery isolation and relationship/task lifecycle.

## Follow-up RPC and request-state review

A deeper read-only inspection found additional privileged paths that also needed to honor durable block revocation:

- `get_relationship_points_state`, `add_relationship_points`, `apply_relationship_point_action`, and `revoke_relationship_point_action` were SECURITY DEFINER RPCs without an explicit `can_access_relationship_content` check. The candidate adds that check before reading or mutating points/actions.
- Permission-request and ask-permission RPCs did not consistently check durable relationship access. The candidate now guards creation, revision, and response paths.
- The staging `relationship_ask_requests` table grants `UPDATE` to `authenticated`. Its RLS update policy is participant-only, which is too broad for grant/status state. The candidate removes direct client UPDATE and retains the guarded RPC/trigger path.
- Staging request-history read policies use participant checks rather than durable relationship access. The candidate replaces them with `can_access_relationship_content(relationship_id)`.

- The same participant-only read-policy pattern existed on point entries, threshold events, point actions, and relationship pause history. The candidate now uses durable relationship access for those direct SELECT paths as well as for the SECURITY DEFINER point RPCs.
- Remaining relationship-control RPCs for online visibility, chat silence, message limits, and display names also lacked a consistent durable-block check. The candidate now guards those mutations, in addition to the gallery, role-change, ruleset, and task-state RPCs covered by the adjacent hardening migration.
- A migration-version collision was avoided by assigning the ask-grant trigger change its own unique migration version after the existing `20261213190000_guard_remaining_relationship_controls_after_block.sql` migration. The ordered empty-project bootstrap includes both in the same order as the migration directory.


The first CI attempt after revoking direct UPDATE exposed that the chat-message trigger itself consumed a single-message ask grant using the caller's table privileges. The candidate changes that trigger to a fixed-search-path SECURITY DEFINER trigger function, so clients do not need broad UPDATE privileges. This was caught by existing tests and is being revalidated; do not treat the latest changes as green until the full workflow finishes.

## Required release gates

1. Reconcile all migration names and duplicate ledger entries against their provenance. Do not infer migration history from filenames alone.
2. Produce a native schema-only dump of live staging and compare it with a clean database built from the candidate migrations.
3. Review all authenticated-executable SECURITY DEFINER functions individually; record the exact function signature, caller/participant authorization, data returned, and test evidence.
4. Apply no migration or grant changes to staging until gates 1–3 are complete and explicitly reviewed.
5. Verify Supabase Auth and operational settings in the live Dashboard.
6. Run a private preview and a complete iPhone walkthrough with two synthetic accounts before inviting beta users.

## Safety boundary

PR #22 remains draft and unmerged. Do not merge or deploy this candidate based solely on CI success. The `main` branch and production must remain untouched.
