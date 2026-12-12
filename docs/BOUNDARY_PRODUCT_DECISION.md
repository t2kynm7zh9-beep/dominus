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

The current branch still implements the previous design:
- personal boundary values are used to block Roulette eligibility;
- a per-task soft-boundary approval flow exists for some delivered tasks;
- boundary-profile UI says the list is private and not visible to the relationship partner;
- profile changes can cancel open Roulette sessions.

This decision is not yet implemented. Do not edit historical migrations in place. Before changing behavior, audit all callers, triggers, policies, setup bootstrap, tests and UI. Add a forward migration that retires personal-boundary gating and the per-task approval flow, preserves independent security checks, and adds relationship-scoped read access to activated lists. Profile withdrawal should remove partner visibility without unnecessarily cancelling unrelated Roulette sessions.

Add tests for both relationship directions, draft privacy, unrelated-user denial, owner-only edits, withdrawal, every Roulette creation/delivery/acceptance path, and proof that declining/stopping does not automatically create point deductions. Keep PR #15 draft; no merge, staging deployment, production/main change, or paid resource is authorized.
