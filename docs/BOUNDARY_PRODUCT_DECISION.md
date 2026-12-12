# DOMINUS boundary-list product decision

Decision date: 2026-12-12
Status: accepted product direction; implementation audit in progress.

## User-facing behavior

- The boundary list is a visible relationship reference, comparable to a ruleset.
- Each participant edits only their own list.
- The participant must explicitly choose **Aktivér og del**. Only then is the list visible to the other participant in the active relationship. Drafts and legacy active profiles default to unshared; unrelated users and public discovery never see it.
- The list informs understanding and discussion. Personal entries do not automatically block Roulette or other tasks.
- The normal task accept/decline action is the task-level choice. There is no separate per-soft-boundary approval step, approval token, or repeated consent dialog.
- A participant can decline, pause, or stop. Declining or stopping must not itself trigger a point deduction or other automatic negative consequence.
- Points and agreed consequences remain available for accepted tasks within the accepted ruleset. A task may still be offered even if it touches a listed preference; the recipient decides whether to take part.

## Independent protections that remain

Age assurance, active relationship and role authorization, block/report, pause/leave/stop, privacy, RLS, and platform/legal safety checks remain enforced. Personal boundary preferences are not a replacement for these controls, and user choice does not authorize unlawful or prohibited content.

The one-time privacy consent to store sensitive boundary information remains distinct from accepting a task. It must remain proportionate and withdrawable.

## Implementation status and migration requirements

A forward migration has now been drafted on `feature/connect-card-polish` as `20261212120000_informational_relationship_boundary_lists.sql`. It replaces the legacy boundary-dependent Roulette functions and central transition guard, retires the per-task soft-boundary approval functions/tables, adds explicit partner sharing, and removes the profile-change cancellation trigger. Historical migrations remain unchanged. The migration has not been applied to the staging database; it must pass the complete clean-database CI suite first.

The UI now offers private draft versus **Aktivér og del**, and the relationship room reads only the other participant's activated list through an authenticated, relationship-scoped RPC. The database migration retains active-relationship, age-assurance, reviewed-activity, block/privacy and participant authorization checks. Personal list values no longer act as task eligibility rules. The two-user browser scenario covers private draft and partner visibility; pgTAP additionally covers both sharing directions, outsider and anonymous denial, withdrawal, the server-side 18+ and consent gate, and immediate access revocation after a block.

Point changes remain explicit, reasoned ledger entries under the accepted ruleset. Roulette decline is a response state only; it must not create an automatic point deduction. A regression assertion has been added for the decline path. Keep PR #15 draft; no merge, staging deployment, production/main change, or paid resource is authorized.
