# DOMINUS INTELLIGENCE — Scenario Creator

Migration `202612040011_intelligence_consent_and_quota.sql` adds a separate, revocable opt-in for AI processing and an internal daily quota.

## Consent and access
- A signed-in user must have current, server-recorded age assurance.
- AI-processing consent is separate from profile consent.
- Consent history is immutable except for a one-way withdrawal timestamp.
- Withdrawing consent blocks further generation immediately.
- The client cannot read or alter daily quota counters.
- The quota function atomically permits at most five requests per UTC day per user.

## Scenario Creator
The Edge Function `intelligence-scenario` validates the user's JWT, checks the database consent helper, consumes quota, validates request bounds, and calls the OpenAI Responses API server-side. The provider key and model name are environment secrets; neither belongs in browser code.

The function requests non-stored output and does not persist prompt or response content in DOMINUS tables. This does not itself guarantee that the AI provider has no operational/abuse logs. Review the provider's current data controls and terms before enabling the feature with real user data.

## Supabase Edge Function configuration

Configure the following secrets in the Supabase project before deploying the function:

- `OPENAI_API_KEY`: secret provider key.
- `OPENAI_MODEL`: an API model ID enabled for the project.
- `SUPABASE_URL`: Supabase project URL (normally supplied in the Edge Function environment).
- `SUPABASE_ANON_KEY` or `SUPABASE_PUBLISHABLE_KEYS`: Supabase browser/publishable key (normally supplied in the Edge Function environment).
- The function allows the current Netlify origin `https://dominus-g0so.netlify.app` and local development origins. Update this allowlist deliberately if the production domain changes.

The function is configured with `verify_jwt = true`. Do not disable gateway JWT verification.

## Release gates
The consent copy and data-processing disclosure need legal/privacy review, including the provider's retention/logging position. Complete a DPIA and retention policy before public launch. The app must remain closed to real users until trusted age assurance, moderation, incident handling, and security testing are operational.
