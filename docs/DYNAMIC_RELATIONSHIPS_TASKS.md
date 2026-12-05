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

Invitations require a mutual CONNECT match and current age assurance for both profiles. An active relationship is not consent to every task or activity.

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
