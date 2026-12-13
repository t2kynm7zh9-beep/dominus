# DOMINUS — current architecture and release boundaries

## Current implementation

DOMINUS is a mobile-first web application/PWA prototype. The current feature branch connects a browser client to a non-production Supabase project using Supabase Auth and a publishable browser key. Vercel hosts a separate staging deployment. This is not a public production service.

The app has five main navigation areas:
- **CONNECT:** pseudonymous profiles, filters, reciprocal likes/matches, direct relationship invitations, blocking, reports and consent-gated private chat.
- **ROULETTE:** curated shared activities, Remote/physical context, shared readiness, separate accept/decline and stop states; a restricted top-only physical suggestion flow also exists.
- **INTELLIGENCE:** a consent-gated Scenario Creator backed by a Supabase Edge Function and a server-side model API key.
- **DYNAMIC:** two-person relationships, pause/end, assigned task proposals, separate Remote/physical rulesets and ruleset requests.
- **Profil:** private profile settings and preferences, profile-photo management, and a private personal gallery. Gallery images use a private Storage bucket; access is owner-only by default and can be shared or revoked per active relationship. Profile photos and gallery images are separate storage concerns.

## Runtime architecture

- Static HTML/CSS/JavaScript served by Vercel.
- Supabase Auth handles email/password identity and session persistence.
- Supabase Postgres stores profiles, consent records, relationships, tasks, rulesets, chat metadata/messages, roulette sessions and safety records, protected by RLS, SQL grants and database triggers/RPCs.
- Supabase Realtime updates chat and shared Roulette state.
- The `intelligence-scenario` Edge Function validates JWT, age assurance and separate AI-processing consent, applies a daily quota, validates input/output, and calls the AI provider server-side. Provider credentials are never placed in browser code.
- A service worker caches the app shell for PWA/offline shell behavior. This does not make server-backed functions available offline.

## Trust boundaries and current limitations

1. Authentication is not age verification. The current registration checkbox is only self-declaration. A trusted age-assurance provider and verified server callback are not yet integrated. Therefore public discovery and real-user use remain release-blocked.
2. Profile consent and AI-processing consent are separate. Consent withdrawal must immediately block further relevant processing.
3. No exact location is used. Profiles use coarse city only.
4. Public profiles use pseudonymous handles; do not require a legal name.
5. Blocks must suppress discovery and new interactions in either direction.
6. A like or match is not consent to chat or an activity. Each chat, task, ruleset and Roulette activity has its own acceptance state.
7. No service-role key, age-provider secret, AI provider key or payment secret belongs in browser files.
8. Chat and moderation are implemented as development features but still require abuse handling, rate limits, retention/deletion policy, operational staffing and independent security review.
9. Profile photos and private gallery images are stored separately. Gallery objects are private, downloaded through authenticated Storage access, and checked against current relationship permissions. Previously downloaded copies cannot be recalled.
10. No payments, subscriptions, Findom or public image/video hosting are enabled.

## Staging and production separation

- GitHub feature branch: `feature/connect-card-polish`.
- Supabase project used for this work: `utbuyvkivhedzbvbgvvg`, EU region, non-production staging.
- Vercel project: `dominus-staging`, target environment `staging`.
- Work is held in an open draft pull request. Do not merge to the production branch or deploy to production as part of routine staging work.
- Production credentials, project settings and database are out of scope and must remain untouched.

## Release gates before real users

- Select and integrate a trusted age-assurance provider with signed server callbacks, expiry and replay protection.
- Complete GDPR special-category data review, legal basis, explicit consent wording, DPIA, privacy notices, retention/deletion and data export.
- Test RLS and all state transitions with two independent authenticated accounts and an unauthenticated client.
- Complete moderation staffing, escalation for underage concerns, abuse reporting, message rate limits and incident response.
- Test account deletion, backups, restore, monitoring and audit logging.
- Complete independent security review, accessibility review and end-to-end testing on mobile devices.


## Relationship-first navigation

Each account has a private personal profile. CONNECT discovery is opt-in and uses swipe or a direct Connect request. An accepted connection opens a separate relationship room. The selected room is shared application context: DYNAMIC rulesets and tasks, Roulette sessions and history, and relationship actions all belong to that relationship. Switching rooms must update the active context across features and must never carry another relationship's data into the selected room. A member can maintain multiple independent relationship rooms.

DYNAMIC and Roulette are independent capabilities inside a relationship room. DYNAMIC contains standing rules, boundaries, routines and recurring tasks; it is optional. Roulette contains spontaneous activities and does not require a DYNAMIC ruleset. In a role-based relationship, only the Dominant/top or an undefined role may start shared Roulette. The Sub/Slave can respond to the revealed activity and always stop an accepted activity. The Dominant can run private physical Roulette on their own device while the other participant is present without a phone.
