# DOMINUS — authentication and onboarding

## Current implementation

The browser client uses Supabase Auth with the project's URL and publishable key. It supports email/password registration, sign-in, sign-out, session persistence, password-reset email and authenticated password update after a recovery link is opened.

The registration screen includes an 18+ self-declaration. This is only a declaration and is not an independent age check.

## Security boundaries

- Only a Supabase publishable key may be present in browser code. Never add a service-role key, database password, age-provider token or AI provider secret.
- The self-declaration does not set `age_assurance.status='verified'`.
- Profile creation/discovery, chat, DYNAMIC and Intelligence depend on server-side age assurance and explicit consent gates enforced by database policies and functions.
- A signed-in user is not automatically eligible for adult discovery or sensitive processing.
- This remains a development authentication flow, not a production-ready identity or age-verification system.

## Supabase configuration

1. Keep email confirmation enabled.
2. Configure SMTP/custom email delivery before public launch.
3. Configure password policy, MFA for administrators and auth rate limits.
4. Allow only the exact staging and approved production redirect URLs.
5. Test sign-up, confirmation, sign-in, sign-out, password reset and password change with test accounts.
6. Review auth logs and ensure no secret key has been exposed.

## CONNECT profile consent

The CONNECT UI checks server-side eligibility helpers before allowing profile creation and discovery. Profile consent wording and purpose/version are still development copy and require legal/privacy review. Withdrawal must hide the profile and prevent further processing; the client must never claim success if the database operation fails.

## Moderation

The client includes a report form and a moderator panel. Moderator privileges must come from trusted `auth.users.app_metadata.role`, not user-editable metadata or profile fields. Moderator actions use audited database functions. The panel is not a substitute for staffed operational moderation, escalation and response procedures.
