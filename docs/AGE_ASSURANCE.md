# DOMINUS age assurance

The development integration uses UNQVerify's documented custom API flow with a MitID test key.

## Flow
1. A signed-in user starts `age-assurance/start`. The Edge Function validates the Supabase user JWT and checks the account is not already age-verified.
2. The server creates a random 256-bit state value, stores only its SHA-256 hash in `age_assurance_attempts`, and gives UNQVerify a callback URL on the Vercel staging domain.
3. UNQVerify returns the browser to `age-verification-callback.html` with its signed JWT. Its documented callback contract returns only `jwt`; DOMINUS therefore retains the one-time state in the originating tab's `sessionStorage`.
4. The callback page immediately removes the JWT from the visible URL, retrieves the one-time state from that tab's `sessionStorage`, and posts both to `age-assurance/complete`.
5. The Edge Function validates the RS256 signature against the environment-specific JWKS, issuer, expiration, age-result claims, and single-use state before writing `age_assurance`.

The age-attempt table is inaccessible to browser roles. The function is configured with `verify_jwt = false` only because the external provider callback cannot carry a Supabase user JWT. The `start` route manually validates the user's bearer token; the `complete` route requires a valid provider JWT and an unexpired, account-bound, one-time state.

## Required Supabase Edge Function secrets
- `UNQVERIFY_PUBLIC_KEY`: test key beginning `pk_test_`
- `UNQVERIFY_ENVIRONMENT`: `test`
- `DOMINUS_APP_ORIGIN`: `https://dominus-staging-t2kynm7zh9-beep.vercel.app`

Supabase's standard `SUPABASE_URL`, publishable key, and service-role/secret key must also be available to Edge Functions.

## Provider setup
Create a UNQVerify account, verify its email, create a test API key, and whitelist the exact Vercel staging domain. Do not use a production key in staging.

## Test matrix
- Adult test identity: status becomes `verified`.
- Under-18 test identity: status becomes `failed`; protected features remain locked.
- Cancelled or interrupted flow: no verified status is written.
- Expired state, replayed state, invalid signature, wrong issuer, or missing claims: request rejected.
- Signed-out start request: rejected.
- Repeated start requests: rate-limited.
