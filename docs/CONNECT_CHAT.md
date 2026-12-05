# CONNECT private chat

Migration: `202612040013_match_chat.sql`.

## User flow
1. Both adults must have current server-recorded age assurance, active sensitive-profile consent and visible profiles.
2. A conversation is available only after reciprocal CONNECT likes create a match.
3. Either matched participant may send one chat invitation. A unique open-conversation index prevents duplicate pending or active conversations for the pair.
4. Only the recipient may accept or decline. The requester may withdraw a pending invitation; either participant may close an active chat.
5. Text messages are available only in an active conversation. Messages are limited to 3,000 characters. The initial version does not support attachments, images, voice notes or message editing.
6. Both participants receive Realtime updates for conversation and message changes.

## Automatic closure
Open conversations are closed when a participant blocks the other, withdraws sensitive-profile consent, loses age assurance, removes a reciprocal like, or hides their profile. A closed conversation remains visible to its participants as a status/history record, but its messages are not available after the eligibility change.

## Security
- RLS is enabled on both chat tables.
- Browser roles cannot hard-delete conversations or edit messages.
- Triggers enforce immutable participant identity and valid state transitions.
- Message inserts re-check active relationship status, participant identity, age assurance, consent, profile visibility, reciprocal likes and blocks.
- The browser renders message content as text, not HTML.
- The chat UI clears private content and realtime subscriptions on logout.

## Setup
Migration 013 is included in `supabase/setup_dev.sql` for a new empty development project. For the existing Supabase project, apply migration 013 incrementally after migrations 010–012; never rerun the full bootstrap against an existing database.

## Before launch
This is a development implementation, not a security audit. Add abuse reporting and moderation workflow for messages, rate limits, spam controls, retention/deletion policy, blocking/report UX review, two-account end-to-end tests, accessibility review and an independent security review. Do not store real sensitive user data until age assurance, GDPR/DPIA, moderation and operational controls are in place.
