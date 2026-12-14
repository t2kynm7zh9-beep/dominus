# DOMINUS — authentication and onboarding

## Current implementation

The browser client uses Supabase Auth with the project's URL and publishable key. It supports email/password registration, sign-in, sign-out, session persistence, password-reset email and authenticated password update after a recovery link is opened.

The registration screen requires an explicit 18+ self-declaration. A signed-in user can also register the declaration from an existing account. The database records this gate as `provider='self_declaration'` and `status='verified'` so existing eligibility checks can use it. The word `verified` is an internal gate status only: it does **not** mean that DOMINUS has independently checked a person's identity or actual age.

The current flow deliberately does not collect a date of birth, government ID, MitID or selfie. It is a low-friction self-declaration, not independent age verification. Whether that level is sufficient for public launch must be confirmed through a documented, proportionate legal and risk assessment for DOMINUS's adult-only service. Do not describe the current flow as identity-verified or provider-verified.

## Security boundaries

- Only a Supabase publishable key may be present in browser code. Never add a service-role key, database password, age-provider token or AI provider secret.
- The declaration is stored server-side and eligibility is checked by database functions/policies; a browser checkbox alone is not authorization.
- Profile creation/discovery, chat, DYNAMIC and Intelligence depend on server-side 18+ eligibility and separate consent gates enforced by database policies and functions.
- A signed-in user is not automatically eligible for adult discovery or sensitive processing.
- If the risk assessment requires stronger assurance, integrate a trusted provider with signed callbacks, expiry and replay protection. Prefer receiving a minimal age-threshold result rather than collecting or retaining identity documents.
- This remains a development authentication flow, not a production-ready age-assurance or identity-verification system.

## Supabase configuration

1. Keep email confirmation enabled.
2. Configure SMTP/custom email delivery before public launch.
3. Configure password policy, MFA for administrators and auth rate limits.
4. Check the Supabase Auth **leaked password protection** setting. The live staging Advisor currently reports it disabled. Supabase documents this feature as available on the Pro plan and above; if the project is not on an eligible plan, do not describe it as enabled and do not upgrade or add paid services without explicit owner approval. Record the residual risk and obtain an explicit beta risk decision, or use an independently reviewed server-side control that cannot be bypassed by calling Supabase Auth directly. See [Supabase password security](https://supabase.com/docs/guides/auth/password-security).
5. Keep email confirmation enabled and verify the actual redirect allowlist against the staging origin.
6. Configure SMTP/custom email delivery before public launch.
7. Test sign-up, confirmation, sign-in, sign-out, password reset and password change with synthetic accounts.
8. Review auth logs and ensure no secret key has been exposed.
4. Allow only the exact staging and approved production redirect URLs.
5. Test sign-up, confirmation, sign-in, sign-out, password reset and password change with test accounts.
6. Review auth logs and ensure no secret key has been exposed.

## CONNECT profile consent

The CONNECT UI checks server-side eligibility helpers before allowing profile creation and discovery. Profile consent wording and purpose/version are still development copy and require legal/privacy review. Withdrawal must hide the profile and prevent further processing; the client must never claim success if the database operation fails.

## Moderation

The client includes a report form and a moderator panel. Moderator privileges must come from trusted `auth.users.app_metadata.role`, not user-editable metadata or profile fields. Moderator actions use audited database functions. The panel is not a substitute for staffed operational moderation, escalation and response procedures.
