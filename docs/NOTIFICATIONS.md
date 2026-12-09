# DOMINUS activity center

The Activity tab is a recipient-only inbox for important relationship events.

## Event types

- Incoming Connect interest and direct relationship invitations.
- Incoming Connect interests/invitations, counterproposals and responses.
- Active-relationship role-change requests, approvals and declines.
- Ruleset requests, responses, proposals, change requests, acceptances and declines.
- Roulette tasks explicitly delivered to the relationship chat.
- The recipient's accept/decline response to a delivered Roulette task, sent to the assigned Top.
- STOP and HELP safety signals, including a STOP alert to the other participant.

## Privacy and authorization

- Every row belongs to exactly one recipient and is protected by RLS.
- Clients can read their own rows and update only `read_at`; they cannot insert, rewrite, or delete notifications.
- Notification creation is server-side through restricted trigger functions.
- The notification payload contains generic metadata, not chat message bodies, ruleset contents, or task descriptions.
- A local/private Roulette result does not create a chat message, so it cannot create a recipient notification.
- STOP and HELP signals are fixed messages; STOP immediately stops all accepted Roulette activities in the relationship.
- A delivered Roulette task notification is emitted only after the send RPC sets `delivery_mode='chat'` and `task_sent_at`.
- Realtime subscriptions are filtered to the authenticated recipient and remain subject to RLS.

## User experience

- Unread count in the main navigation.
- All / unread filters and mark-read / mark-all-read actions.
- Realtime refresh when a notification arrives.
- Opening a notification navigates to the relevant Connect, Dynamic, or relationship chat context.
- The center displays the latest 100 notifications; older history remains in the database and can be paginated in a future iteration.
