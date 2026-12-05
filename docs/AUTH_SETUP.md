# DOMINUS — Authentication foundation

This branch adds browser-based Supabase Auth to the static prototype.

## Included
- Supabase JavaScript v2 loaded from jsDelivr.
- Browser client initialized with the project's URL and publishable key.
- Email/password sign-in, sign-up, sign-out, session persistence, password-reset email and authenticated password update after the recovery link is opened.
- 18+ self-declaration required only for new account registration (not for existing-user sign-in).

## Security boundaries
- Only the Supabase publishable key is in browser code. Never add a secret/service-role key, database password, provider token or private credential.
- The 18+ checkbox is only a self-declaration. It is not age verification and does not set age_assurance.status='verified'.
- This flow writes no profile, preference, consent, dating, messaging or BDSM data.
- Existing RLS rules must not be weakened to make onboarding appear complete.
- Profile creation and discovery remain disabled until a real server-side age-assurance provider path and explicit sensitive-data consent workflow are implemented and tested.
- This is a development foundation, not a production-ready identity or age-verification system.

## Supabase dashboard configuration
1. In Authentication → URL Configuration, add the exact Netlify site URL to allowed Site URL / Redirect URLs.
2. Keep email confirmation enabled.
3. Configure SMTP/custom email delivery before public launch.
4. Configure password policy and rate limits appropriate for production.
5. Add the exact recovery redirect URL to the allowed Redirect URLs list (the current page URL is used by the client).
6. Test sign-up, email confirmation, sign-in, sign-out, password-reset email delivery and completing the password change with a test address.
7. Review Auth logs and ensure no service-role key has been exposed.

The project URL and publishable key in supabase-config.js are public browser configuration, not secrets. RLS and least-privilege database grants remain mandatory.


## CONNECT client (feature branch)

The CONNECT UI adds profile editing, profile discovery, mutual likes, blocking and reporting. It intentionally calls the server-side `can_submit_profile_consent()` helper before allowing profile creation and checks `can_create_own_profile()` before discovery. The 18+ checkbox is never treated as proof of age.

The profile consent wording and purpose/version are a development draft only. Before launch, obtain privacy/legal review, record the exact text/version and timestamp shown to the user, and complete a DPIA and retention/deletion design. Consent withdrawal hides the profile before recording the one-way withdrawal timestamp. If a database operation fails, the UI must not claim withdrawal succeeded.

No chat, media upload, exact location, private preference storage or AI processing is enabled by this client. The app remains a static frontend; a trusted server-side age-assurance integration and operational moderation process are still required.


## Report moderation

- Reports are visible to their submitter and to accounts whose trusted `auth.users.app_metadata.role` claim is `moderator`.
- Moderator access is never granted through `user_metadata`, profile fields or browser input. Assign the claim only through trusted Supabase administrative tooling.
- Moderation decisions must use the `moderate_report` database function. It records each transition in `report_moderation_events`; participants cannot write directly to the audit table.
- The browser panel is an operational UI, not an identity-verification or abuse-response service. Define moderator onboarding, escalation, response times, retention and account-deletion procedures before public launch.
