# DYNAMIC relationships and task workflow

Migration `202612040010_dynamic_relationships_tasks.sql` introduces two-person relationship invitations and a consent-led task workflow.

## Relationship states

- `pending`: invitation sent; no active relationship exists.
- `active`: invitee explicitly accepted.
- `paused`: either participant paused the relationship.
- `ended`: either participant ended an active or paused relationship.
- `declined`: invitee declined a pending invitation.
- `cancelled`: initiator cancelled a pending invitation.

Only the invitee can accept or decline. Only the initiator can cancel a pending invitation. Either participant can pause, resume or end an active relationship. Database triggers enforce state transitions and system timestamps.

Invitations can be sent from a mutual CONNECT match or directly from a visible profile. Direct requests do not require mutual likes, but the recipient must have opted into visibility and both accounts must pass current age assurance and block checks. Only the invitee can activate the relationship by accepting. An active relationship is not consent to every task or activity.

## Task states

- `proposed`: sender creates a task for the other participant.
- `accepted`: assignee explicitly accepts.
- `declined`: assignee declines.
- `completed`: assignee marks an accepted task complete.
- `cancelled`: sender cancels a proposal, or either participant cancels an accepted task.

Tasks can only be created in an active relationship. A task cannot be accepted or completed while the relationship is paused or ended. Task content is immutable after creation; the assignee may add a response note. Each transition is checked by a trigger and RLS.

## Data minimization and boundaries

The initial task record stores title, description, due date, mode and intensity. It does not store proof media, chat, private preference data, payments, or Findom flows. No automatic task execution exists. Consent to a relationship is not blanket consent to an activity; each task requires separate acceptance.

The initial UI is a development interface. Its task text, status and consent wording require legal/product review and accessibility/usability testing before launch.


## Separate Remote and physical rulesets

Migration 023 separates rulesets into Remote and in-person contexts. Each context has concrete selectable rules for greeting, form of address, posture, check-ins and task scope, alongside written purpose, expectations, boundaries, privacy and stop arrangements. The resulting document is shown to the recipient for review and explicit acceptance.

For physical rulesets only, the author may choose in the proposal that the accepted ruleset is visible only to the Dominant afterward. The recipient sees this choice before accepting. Once submitted, this visibility choice cannot be changed. It never bypasses prior acceptance or the right to stop.
