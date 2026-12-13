# DYNAMIC relationships, tasks and rulesets

## Relationships

A relationship invitation can be sent from a mutual CONNECT match or directly from a visible profile. Direct requests do not require mutual likes. The invitee alone can accept or decline; the initiator can cancel a pending request. Either participant can end an active or paused relationship. In a fixed role pairing, only the assigned Top can pause or resume; while both participants are Ubestemt, either participant can pause or resume.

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

## Planned workflow completion (not implemented yet)

The current task lifecycle is not considered complete until the following separately reviewed stages are implemented. These are roadmap requirements, not claims about current functionality.

### Stage 1 — Top approval and optional evidence

The intended lifecycle is `proposed → accepted → submitted → approved`, with `revision_requested` returning a submission to the assignee. Only the governing Top may approve a submitted task. The assignee cannot approve their own submission. A revision request must include a reason. Approval authority and state transitions must be enforced by database constraints/triggers or narrowly scoped RPCs, not only by the UI. Evidence is optional and task-dependent; any evidence must use private, relationship-scoped access and must not be exposed through public URLs.

Stage 1 must include a two-account safety regression test: while the relationship has active skammekrog, silence restrictions and permission-to-ask mode, Bund must still be able to end the relationship, block Top, report Top and withdraw their own consent. Bund is not promised a pause action in a fixed role pairing. The test must verify successful database effects and must prove that chat restrictions cannot suppress or bypass these safety actions.

### Stage 2 — Daily questions

Top may ask a question manually or enable an automatic daily question at a chosen time. Automatic questions must have a defined answer source selected by Top (the accepted ruleset, Top's own question library, or facts Top explicitly chose to share). Supported answer formats must be fair to minor spelling/case/whitespace differences; multiple choice or normalized answers are preferred. Bund gets one attempt, sees the correct answer afterward, and Top may override the result. Wrong answers may trigger minus points only when enabled by Top, explicitly present in the accepted ruleset, and within a Top-configured daily maximum. No answer or a paused relationship must never trigger a penalty. Keep answer history private to the relationship participants.

### Stage 3 — Routines and “Husk mig”

Recurring good-morning/good-night routines and recurring “Husk mig” reminders are separate from calendar appointments and one-off requests. Top configures “Husk mig” as a repeated task with an interval, active time window, response deadline, quiet hours, daily cap, and minimum spacing. Bund receives a notification and a “Jeg husker dig” button. Each press records its timestamp; Top sees a timeline of timely, late, and missed responses. Consequences may be applied only when included in the accepted ruleset. Changes take effect only after Bund accepts them. All reminders and response windows freeze while the relationship is paused.

### Always-accessible help and safety navigation

Help pages, safety information, and links to professional support must be reachable from a persistent app navigation area that Bund can access regardless of chat restrictions, skammekrog, silence, or relationship pause. This is an information/navigation area, not a chat shortcut and must not send a message to Top. End relationship, block, and report actions remain separately accessible and independently enforced.

### Required validation for each stage

Each stage must ship as a separate small pull request against `staging`, with pgTAP coverage and a two-account browser test. No stage is considered complete based on UI-only checks. PR #15 and migration reconciliation must be complete first; no merge to `main` is permitted before the full browser/security matrix and integration review pass.

