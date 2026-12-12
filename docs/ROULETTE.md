# Roulette

Roulette is available only from the other participant's relationship profile after that profile is opened from the active chat. It is not a standalone tab, page, or general relationship-room module. The profile button is shown to the assigned Top, or to both participants while both roles are undecided; database permissions enforce the same rule.

## Current flow

1. A participant opens the other person's profile from the active chat. Eligible users see the Roulette button on that profile.
2. They choose a category, Remote or physical context, and optional clothing, equipment and timeframe preferences.
3. The participant spins. The result is immediately available only to the person who created it.
4. The creator reviews the concrete task and chooses one explicit delivery action:
   - **Send to chat:** the task is sent as a message from the creator. The recipient can accept or decline in chat.
   - **Only for me / physical:** available for in-person activities; the task remains visible only to the creator. No chat message or notification is created.
5. A locally approved task can later be sent with a separate, explicit **Send now** action. Sending is idempotent: a task can create only one chat message.
6. Rejecting a result ends that round without sending anything. Both participants can always stop an accepted activity.

Spinning is not consent to perform the result. A task is a proposal, not an instruction that must be obeyed. The recipient can decline, and either participant can stop an accepted activity without penalty.

## Relationship roles

- While both relationship roles are **undefined**, both participants have equal Top-level Roulette permissions. Either can spin, change their own task options, approve a private physical task, or explicitly send their own task to chat.
- Once a role pair is mutually accepted, only the assigned Top retains Roulette controls. The assigned Sub/Slave cannot access Roulette tables or management RPCs; they receive an explicitly sent task in chat and can accept or decline it there.
- A role preference on a public profile never grants relationship permissions. Only the roles stored on that specific, mutually accepted relationship are authoritative.
- The private physical Roulette option is restricted to the creator's device and does not notify the other participant. A verbal yes is still required before an in-person activity begins.

## Privacy and database enforcement

Migrations `20261209220000_roulette_private_delivery_and_undefined_permissions.sql` and `20261209230000_roulette_chat_only_entry_and_privacy.sql` enforce private-by-default delivery, chat-only entry, and `local_approved_at`.

- All new Roulette spins are creator-private by default, whether the relationship is undecided or roles are fixed.
- RLS permits a creator to read their own local result, and permits eligible Top/undecided participants to read only chat-delivered, non-top-only sessions.
- Assigned Sub/Slave users cannot read Roulette session rows, including local sessions created before role finalization.
- The legacy pre-approval pending-result RPC is revoked. A task appears in chat only after the send RPC inserts the message; local rounds are inaccessible to the other participant through RLS, RPCs, and realtime.
- The send RPC locks the session row, validates relationship roles and age assurance, inserts the linked chat message, and marks the task sent in the same transaction.
- Task options, local approval, chat approval, readiness and task response functions enforce the relationship-specific role pair. Stop functions remain available to either participant.

The chat message is the delivery channel for a sent task. The chat-side status RPC returns status only for Roulette tasks already linked to a message in that conversation.

## Activity quality

The curated activity pool is maintained through migrations, not browser writes. Activities must:
- Keep the submissive/Slave as the central person performing or receiving the action.
- Be concrete, specific and measurable, with a clear completion criterion.
- Follow platform/legal safety requirements and the accepted relationship ruleset. Personal boundary-list entries are informational and do not automatically filter a task; the recipient decides whether to accept or decline the specific proposal.
- Carry explicit Remote, in-person or hybrid metadata, duration and intensity.

## Validation and release gates

The branch includes pgTAP coverage for private delivery, one-message-only sending, fixed-role restrictions, and symmetric undecided permissions. CI must pass before any staging deployment. Two-account browser testing, independent security review, trusted age assurance, privacy/legal review and operational moderation remain required before public launch.