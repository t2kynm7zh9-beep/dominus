# CONNECT identity, discovery and private chat

Migration: `202612040013_match_chat.sql`.

## User flow

1. Both participants must have current server-recorded 18+ assurance and active sensitive-profile consent. Exact-ID lookup does not require discovery visibility; it still enforces eligibility and mutual-block checks.
2. A conversation is available only after reciprocal CONNECT likes create a match.
3. One participant sends a chat invitation. A unique open-conversation index prevents duplicate pending/active conversations for the pair.
4. Only the recipient may accept or decline. The requester may withdraw a pending invitation; either participant may close an active chat.
5. Text messages are available only in an active conversation and are limited to 3,000 characters. Attachments, images, voice notes and message editing are not enabled.
6. Both participants receive Realtime updates. Message content is rendered as text, not HTML.

## Automatic closure and access

Conversations are closed when eligibility changes, including blocking, withdrawal of profile consent, loss/expiry of age assurance, removal of a reciprocal like or profile visibility. Closed conversations remain as status/history records, but messages are not available after the eligibility change.

## Security and remaining work

RLS is enabled on chat tables. Database triggers enforce participant identity and valid state transitions. Message insertion re-checks active conversation, participant identity and current eligibility. Browser clients cannot hard-delete conversations or edit sent messages.

Before public use, add and test message abuse reporting, spam/rate controls, retention/deletion policy, moderator escalation, two-account end-to-end coverage and independent security review. Do not treat this development implementation as an audited messaging service.


## Private-by-ID discovery

CONNECT does not expose a public people directory or free-text search by alias, name, city or profile text. Each profile receives a permanent, randomly generated `DOM-<32 hex characters>` public ID, independent of the authentication UUID. The ID is immutable and unique in the database. A user can copy and privately share their own ID; another signed-in, eligible user can look up only that exact ID. Exact-ID lookup does not require discovery visibility. It still requires current age assurance and active profile consent, excludes either-direction blocks, and returns only the minimum profile details needed to identify the account. A lookup never creates a relationship automatically: it only enables the user to send a Connect invitation, which the recipient must accept.
