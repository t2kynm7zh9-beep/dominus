# DOMINUS — Authentication foundation

This branch adds browser-based Supabase Auth to the static prototype.

## Included
- Supabase JavaScript v2 loaded from jsDelivr.
- Browser client initialized with the project's URL and publishable key.
- Email/password sign-in, sign-up, sign-out, session persistence and password-reset request.
- Required 18+ self-declaration at the account form.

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
5. Test sign-up, email confirmation, sign-in, sign-out and password reset with a test address.
6. Review Auth logs and ensure no service-role key has been exposed.

The project URL and publishable key in supabase-config.js are public browser configuration, not secrets. RLS and least-privilege database grants remain mandatory.
