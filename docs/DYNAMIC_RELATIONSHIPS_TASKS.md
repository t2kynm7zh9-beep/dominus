# DYNAMIC relationships, tasks and rulesets

## Relationships

A relationship invitation can be sent from a mutual CONNECT match or directly from a visible profile. Direct requests do not require mutual likes. The invitee alone can accept or decline; the initiator can cancel a pending request. Either participant can pause, resume or end an active relationship.

An active relationship is not blanket consent to tasks, rulesets or Roulette activities.

## Tasks

Task states are proposed, accepted, declined, completed and cancelled. A task is created for the other participant and must be explicitly accepted by the assignee before execution. The assignee may complete an accepted task; either participant may cancel an accepted task. Tasks cannot be accepted/completed while the relationship is paused or ended.

The relationship control room now includes a direct task composer and a sent-task overview. The composer captures a title, concrete instructions and completion criterion, optional due time, Remote/physical/both context and intensity. The recipient sees the task in the relationship task inbox, grouped into pending, active and history states, and can accept, decline, complete or stop an accepted task. The sender can see status, feedback and completion time, and can withdraw or stop a task.

In a fixed Dominant–Sub/Slave relationship, only the Dominant can propose a direct task to the Sub/Slave. While both participants are Ubestemt, either may propose a task to the other and both receive the task inbox; this exploratory permission ends when a fixed role pairing is applied. These permissions are enforced by the database trigger and RLS, not only by the UI. Task changes are published through Supabase Realtime; the participant-only SELECT policy still determines which rows each account can receive. Task content is immutable after creation. The assignee may add a response note. No proof media or automatic task execution exists.

The Roulette activity library remains a separate task-generation flow; a Roulette result is not the same as a directly assigned relationship task.

## Rulesets

Remote and physical rulesets are stored separately. They include structured choices and written expectations, boundaries, privacy and stop arrangements. A proposal must be reviewed and explicitly accepted by the recipient before it becomes active.

A Sub/Slave can request a ruleset from the Dominant. The request can be accepted, declined or cancelled. Accepting a request means the Dominant agrees to prepare a proposal; it does not itself activate a ruleset. The recipient must still review and accept the resulting ruleset. Remote and physical requests are separate.

For physical rulesets, the proposal can include an optional top-only visibility choice. This is disclosed to the recipient before acceptance and cannot be changed after submission. It does not remove the recipient's ability to decline or stop.

## Remaining work

Review the task action library and wording with users, then test the complete lifecycle with two accounts on mobile. Add server-side validation for due-time bounds if due dates become a critical scheduling control. Legal/product review and accessibility review are still required.


### Permission requests and role changes

Open permission requests are closed as superseded when a mutually approved role change is applied. Their history is retained, but they cannot be acted on under the new role pairing. A new request can be created if the matter remains relevant. Previously completed requests are not altered.
