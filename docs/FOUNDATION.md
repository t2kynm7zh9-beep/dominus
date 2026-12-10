# DOMINUS — data foundation and current status

## Current status

The repository contains a working development application and an evolving Supabase/Postgres backend, not merely a static concept. The active feature branch includes Supabase Auth, profile discovery, reciprocal likes/matches, direct relationship invitations, consent-gated chat, DYNAMIC relationships/tasks/rulesets, shared Roulette, moderation UI and a server-side Intelligence scenario function.

The non-production Supabase project `utbuyvkivhedzbvbgvvg` is in the EU region. Its migrations have been applied through the ruleset-request RLS optimization migration. The Vercel project `dominus-staging` is deployed to the staging target. Production has not been changed.

This is still a closed development/staging product. It is not approved for public launch or real sensitive user data.

## Implemented data areas

- Age-assurance status records (currently no external age provider integration).
- Versioned sensitive-profile consent and separate AI-processing consent.
- Pseudonymous profiles with coarse city, role, visibility, profile text and separately stored private profile photos.
- Private personal galleries with relationship-scoped, revocable image sharing.
- Blocks, likes, matches and user reports.
- Relationships with pending/active/paused/ended/declined/cancelled states.
- Task proposals with explicit acceptance, decline, completion and cancellation.
- Separate Remote and in-person rulesets, proposal acceptance and ruleset requests.
- Private chat conversations and text messages, with explicit invitation/acceptance and lifecycle controls.
- Roulette sessions, participant readiness, separate decisions and stop state.
- Internal Intelligence usage quota and AI consent records.

## Privacy and safety rules

- DOMINUS is intended for adults only. A self-declared 18+ checkbox is not age verification. A vetted provider and trusted server-side callback must be integrated before public access.
- BDSM role and profile information can reveal highly sensitive information. Obtain explicit, versioned consent before profile visibility and separate consent for AI processing.
- Consent withdrawal must stop the relevant processing and hide a profile where applicable.
- Use aliases. Do not collect or publish exact location.
- Do not store identity documents or biometric material in the DOMINUS database.
- Blocking must prevent profile discovery and new interactions in either direction.
- Reports are private to the reporter; moderator access must use a restricted and audited workflow.
- Never put service-role keys, provider secrets or model API keys in browser code.
- Profile photos and gallery images use separate private storage buckets. Gallery downloads are authenticated and relationship permissions are checked at request time; previously downloaded copies cannot be recalled.

## Before public use

1. Select the legal entity, hosting region, processors and trusted age-assurance provider.
2. Review GDPR Article 9 processing, explicit consent, DPIA, retention/deletion, international transfers and user rights with qualified counsel.
3. Implement and independently test provider callbacks and age assurance.
4. Test every RLS policy with at least two unrelated authenticated accounts and an unauthenticated client.
5. Add account deletion, retention, data export, backups, restore tests, rate limits, audit logging and incident response.
6. Staff the moderation workflow and define response times and underage-report escalation.
7. Complete end-to-end, accessibility and independent security reviews.

## Explicitly not enabled

Payments, subscriptions, Findom, public image/video uploads and persistent profile-photo hosting are not enabled. These require separate legal, privacy, threat-model and provider reviews.
