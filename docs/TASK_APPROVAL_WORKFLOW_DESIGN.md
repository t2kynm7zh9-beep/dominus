# Task submission and Top approval — implementation contract

Status: design contract for the stacked task-approval change. This file does not claim that the workflow is implemented.

## Scope and stacking

- This work is isolated from PR #15 and is based on its current head.
- The intended pull request is stacked on `feature/connect-card-polish`; it must not duplicate PR #15's full diff or target `main`.
- No migration is applied to staging. No production or `main` changes are permitted.
- The feature is not complete until the database and two-account browser tests below pass.

## State machine

Allowed forward path:

`proposed → accepted → submitted → approved`

Revision path:

`submitted → revision_requested → submitted → approved`

Existing pre-accept decline and participant stop/withdrawal remain separate terminal actions where already supported. No transition may skip acceptance, submission or Top approval. `approved` is the only successful terminal state for this new workflow.

## Authority

- The task creator must be the assigned Top. In an Ubestemt/Ubestemt relationship, both participants retain Top-equivalent rights under the existing product rule.
- The assignee alone may accept a proposed task and submit it after acceptance or after a revision request.
- Only the assigned Top (or either Top-equivalent participant while both are Ubestemt) may request a revision or approve a submitted task.
- The assignee can never approve their own submission, even if a stale client sends an approval request.
- A revision request must include a non-empty reason. A pre-accept decline must also include a reason.
- Approval is performed only through an authenticated, narrowly scoped database RPC. Direct table UPDATE must not be able to set `approved` or bypass the transition graph.

## Submission, evidence and history

- A submission is a new immutable record, not an overwrite of the previous submission.
- Each submission stores its author, submission sequence, optional response text, optional evidence reference and server timestamp.
- Evidence is optional by default and may be required per task only when the task creator explicitly marks that requirement before the assignee accepts. The evidence path must be private and relationship/task scoped; no public URLs.
- Revision requests and approvals are immutable history events with actor, reason where required, submission reference and server timestamp.
- UPDATE and DELETE are denied for submission/event history, including to authenticated participants. The RPC/trigger path is the only writer.
- The task's current status is a projection of the append-only history and is guarded by the database state machine.

## Safety and lifecycle invariants

The approval workflow must not change or block any existing safety route:
- Skammekrog and silence may remain active; they do not prevent the assignee from using independent safety controls.
- Pause and relationship end remain available according to existing role rules.
- Blocking, reporting and withdrawal of the user's own consent remain independently available.
- Ending the relationship or losing required consent/block eligibility prevents new task transitions and evidence reads; it must not erase the task's historical audit trail.
- Blocking or durable relationship-content revocation must immediately deny the former partner's access to evidence. Unblocking must not restore access.
- No chat message or notification may be used as a substitute for the database state transition.

## Required pgTAP coverage

Use `authenticated` role and at least two distinct users in a real active relationship:
1. Valid proposed → accepted → submitted → approved path.
2. Submitted → revision_requested (with reason) → resubmitted → approved path.
3. Reject empty revision reason and empty required evidence.
4. Reject assignee self-approval.
5. Reject Top approval before submission, duplicate approval, skipped states and writes by non-participants.
6. Reject direct UPDATE attempts to set status, approval timestamp, or history rows.
7. Prove submissions/events are append-only and preserve the full sequence and reasons.
8. Prove evidence is visible only to the two eligible relationship participants and denied after block, consent withdrawal, pause/end as specified by relationship-content policy.
9. Prove role changes cannot let a former Sub approve or a former Top act after authority changes.
10. Prove task actions are frozen when relationship state or authorization no longer permits work, without deleting history.
11. Verify legacy task records remain readable and legacy cancellation/stop semantics are preserved where applicable.

## Required two-account browser test

Use two independent authenticated browser contexts and the actual app UI:
- Top creates task and marks evidence requirement only if appropriate.
- Assignee accepts, submits, and sees the submission recorded.
- Top requests revision with a reason; assignee sees the reason and resubmits.
- Top approves; both accounts see the final approved state and complete history.
- Repeat with a task where evidence is optional and omitted.
- Verify assignee cannot see or trigger approval controls.
- Verify the assignee can still end the relationship, block, report and withdraw their own consent while Skammekrog/silence is active.
- Verify pause, block, relationship end and consent withdrawal do not erase history or permit unauthorized later approval/submission.
- Verify no public evidence URL or cross-relationship evidence access exists.

The browser test must assert persisted database state after each action and must not weaken existing safety checks to make the test pass.

## Release gate

- All pgTAP assertions pass on a fresh database built from the full migration sequence.
- Both browser contexts complete the full happy path and revision path.
- Existing gallery, relationship lifecycle and task tests remain green.
- Generated `supabase/setup_dev.sql` exactly matches migration sources.
- PR remains draft until review; no merge to PR #15, staging, `main`, or production without explicit user approval.
