# CONNECT identity, relationships and private chat

## User flow

1. A user may discover visible, eligible profiles through Connect or look up a person by their permanent DOM-ID. Both participants must have visible profiles, current age assurance and active profile consent for either path. Exact-ID lookup avoids public-directory or arbitrary name search; it does not bypass profile visibility.
2. Sending a Connect invitation does not create a relationship. The recipient must explicitly accept it.
3. On acceptance, the database creates one active relationship and automatically opens exactly one private chat for that relationship. There is no separate chat invitation or second chat-acceptance step.
4. The relationship stores the roles chosen for that specific connection. Public profile preferences do not grant relationship permissions. Until roles are mutually set, both participants have the symmetric Ubestemt permission set.
5. The chat is opened from the accepted relationship. Relationship profile, control room and Roulette entry are reached from the chat context; Roulette is not a standalone tab or page.
6. Text messages are limited to 3,000 characters. Message content is rendered as text, not HTML. Both participants receive Realtime updates.

## Eligibility and access

Both participants must have current server-recorded 18+ assurance and active profile consent. A block in either direction prevents invitations and closes/restricts existing access. Withdrawal of consent, expiry or revocation of age assurance, profile eligibility loss, or relationship termination must revoke chat access. A paused relationship is read-only for ordinary relationship actions; safety actions remain available.

RLS and database functions—not client-side visibility alone—enforce participant identity, active relationship membership, message insertion, and valid state transitions. Browser clients cannot hard-delete conversations or edit sent messages. The relationship-activation trigger creates the chat idempotently, so retries do not create duplicates.

## Safety and remaining work

Either participant may pause/end the relationship, block, report, withdraw their own consent and request deletion of their own data. These safety actions must not depend on the other participant's approval.

Before public use, complete abuse reporting and moderation operations, message spam/rate controls, retention/deletion policy, account export/deletion, two-account lifecycle coverage for all edge states, independent security review and the legal/DPIA release gates. Do not treat this development implementation as an audited messaging service.
