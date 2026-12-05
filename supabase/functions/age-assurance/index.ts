// DOMINUS age assurance via UNQVerify / MitID.
// The browser callback is public by design. Every completion is protected by
// RS256 JWT verification and a short-lived, single-use, account-bound state.
import { createClient } from "npm:@supabase/supabase-js@2";
import { createRemoteJWKSet, jwtVerify } from "npm:jose@5.9.6";
import { parseAgeVerificationResult } from "./age-assurance-validation.ts";

const STAGING_ORIGIN = "https://dominus-staging-t2kynm7zh9-beep.vercel.app";
const ALLOWED_ORIGINS = new Set([
  STAGING_ORIGIN,
  "https://dominus-g0so.netlify.app",
  "https://staging--dominus-g0so.netlify.app",
  "http://localhost:8888",
  "http://127.0.0.1:8888",
]);

const json = (body: unknown, status: number, origin: string | null) =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      "Vary": "Origin",
      ...(origin && ALLOWED_ORIGINS.has(origin) ? {
        "Access-Control-Allow-Origin": origin,
        "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
      } : {}),
    },
  });

function readJsonEnv(name: string): Record<string, string> {
  const raw = Deno.env.get(name);
  if (!raw) return {};
  try {
    const value = JSON.parse(raw);
    return value && typeof value === "object" ? value : {};
  } catch {
    return {};
  }
}

function publishableKey(): string {
  return Deno.env.get("SUPABASE_ANON_KEY") ||
    readJsonEnv("SUPABASE_PUBLISHABLE_KEYS").default || "";
}

function serviceKey(): string {
  return Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ||
    readJsonEnv("SUPABASE_SECRET_KEYS").default || "";
}

function providerConfig() {
  const environment = Deno.env.get("UNQVERIFY_ENVIRONMENT") || "test";
  if (environment !== "test" && environment !== "production") {
    throw new Error("Unsupported UNQVerify environment.");
  }
  const production = environment === "production";
  return {
    apiBase: production ? "https://api.aldersverificering.dk" : "https://test.api.aldersverificering.dk",
    issuer: production ? "https://aldersverificering.dk" : "https://test.aldersverificering.dk",
    jwksUrl: production
      ? "https://api.aldersverificering.dk/well-known/openid-configuration/jwks"
      : "https://test.api.aldersverificering.dk/well-known/openid-configuration/jwks",
  };
}

function getAdminClient() {
  const url = Deno.env.get("SUPABASE_URL");
  const key = serviceKey();
  if (!url || !key) throw new Error("Server database credentials are missing.");
  return createClient(url, key, {
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
}

function validApiKey(req: Request): boolean {
  const expected = publishableKey();
  return Boolean(expected && req.headers.get("apikey") === expected);
}

const hex = (bytes: Uint8Array) =>
  [...bytes].map(value => value.toString(16).padStart(2, "0")).join("");

async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return hex(new Uint8Array(digest));
}

async function startVerification(req: Request, origin: string | null): Promise<Response> {
  if (!origin || !ALLOWED_ORIGINS.has(origin)) return json({ error: "Origin not allowed." }, 403, origin);
  if (!validApiKey(req)) return json({ error: "Invalid application key." }, 401, origin);

  const authorization = req.headers.get("authorization");
  if (!authorization?.startsWith("Bearer ")) return json({ error: "Log ind for at fortsætte." }, 401, origin);

  const url = Deno.env.get("SUPABASE_URL");
  const key = publishableKey();
  const providerKey = Deno.env.get("UNQVERIFY_PUBLIC_KEY");
  const appOrigin = Deno.env.get("DOMINUS_APP_ORIGIN") || STAGING_ORIGIN;
  if (!url || !key || !providerKey || !ALLOWED_ORIGINS.has(appOrigin)) {
    return json({ error: "MitID-alderstjek er endnu ikke konfigureret på serveren." }, 503, origin);
  }

  const userClient = createClient(url, key, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });
  const token = authorization.slice(7);
  const { data: userData, error: userError } = await userClient.auth.getUser(token);
  if (userError || !userData.user) return json({ error: "Din session er udløbet. Log ind igen." }, 401, origin);

  const admin = getAdminClient();
  const { data: alreadyVerified, error: ageError } = await userClient.rpc("can_submit_profile_consent");
  if (ageError) return json({ error: "Aldersstatus kunne ikke kontrolleres." }, 503, origin);
  if (alreadyVerified === true) return json({ alreadyVerified: true }, 200, origin);

  const now = new Date();
  const recent = new Date(now.getTime() - 60_000).toISOString();
  const { count, error: rateError } = await admin.from("age_assurance_attempts")
    .select("id", { count: "exact", head: true })
    .eq("user_id", userData.user.id)
    .gte("created_at", recent);
  if (rateError) return json({ error: "Alderskontrollen kunne ikke startes. Prøv igen." }, 503, origin);
  if ((count || 0) >= 3) return json({ error: "Vent et minut, før du starter et nyt alderscheck." }, 429, origin);

  const state = hex(crypto.getRandomValues(new Uint8Array(32)));
  const stateHash = await sha256(state);
  const expiresAt = new Date(now.getTime() + 15 * 60_000).toISOString();

  const { error: cleanupError } = await admin.from("age_assurance_attempts")
    .delete()
    .or(`user_id.eq.${userData.user.id},expires_at.lt.${now.toISOString()}`);
  if (cleanupError) return json({ error: "Alderskontrollen kunne ikke klargøres." }, 503, origin);

  const { error: insertError } = await admin.from("age_assurance_attempts").insert({
    user_id: userData.user.id,
    state_hash: stateHash,
    expires_at: expiresAt,
  });
  if (insertError) return json({ error: "Alderskontrollen kunne ikke klargøres." }, 503, origin);

  try {
    const provider = providerConfig();
    const callback = new URL("/age-verification-callback.html", appOrigin);
    callback.searchParams.set("state", state);

    const createUrl = new URL("/api/v1/oidc/create", provider.apiBase);
    createUrl.searchParams.set("RedirectUri", callback.toString());
    createUrl.searchParams.set("AgeToVerify", "18");

    const response = await fetch(createUrl, {
      method: "POST",
      headers: { "Content-Type": "application/json", "x-public-key": providerKey },
      signal: AbortSignal.timeout(15_000),
    });
    if (!response.ok) {
      await admin.from("age_assurance_attempts").delete().eq("state_hash", stateHash);
      return json({ error: "UNQVerify kunne ikke starte MitID-flowet. Kontrollér testnøgle og domæneopsætning." }, 502, origin);
    }
    const redirectUrl = (await response.text()).trim();
    const parsedRedirect = new URL(redirectUrl);
    if (parsedRedirect.protocol !== "https:") throw new Error("Provider returned a non-HTTPS URL.");
    return json({ url: parsedRedirect.toString() }, 200, origin);
  } catch {
    await admin.from("age_assurance_attempts").delete().eq("state_hash", stateHash);
    return json({ error: "Forbindelsen til UNQVerify fejlede. Prøv igen senere." }, 502, origin);
  }
}

async function completeVerification(req: Request, origin: string | null): Promise<Response> {
  if (!origin || !ALLOWED_ORIGINS.has(origin)) return json({ error: "Origin not allowed." }, 403, origin);
  if (!validApiKey(req)) return json({ error: "Invalid application key." }, 401, origin);
  if (!(req.headers.get("content-type") || "").toLowerCase().includes("application/json")) {
    return json({ error: "Invalid request." }, 415, origin);
  }

  let body: Record<string, unknown>;
  try {
    const raw = await req.text();
    if (raw.length > 12_000) return json({ error: "Invalid request." }, 413, origin);
    const parsed = JSON.parse(raw);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) throw new Error("Invalid body.");
    body = parsed;
  } catch {
    return json({ error: "Verificeringen kunne ikke valideres." }, 400, origin);
  }

  const state = typeof body.state === "string" ? body.state : "";
  const jwt = typeof body.jwt === "string" ? body.jwt : "";
  if (!/^[a-f0-9]{64}$/.test(state) || jwt.length < 20 || jwt.length > 8192) {
    return json({ error: "Verificeringen kunne ikke valideres." }, 400, origin);
  }

  let provider;
  try { provider = providerConfig(); } catch {
    return json({ error: "Alderskontrollen er ikke konfigureret." }, 503, origin);
  }

  let claims;
  try {
    const jwks = createRemoteJWKSet(new URL(provider.jwksUrl));
    const verified = await jwtVerify(jwt, jwks, {
      issuer: provider.issuer,
      algorithms: ["RS256"],
    });
    claims = parseAgeVerificationResult(verified.payload as Record<string, unknown>);
  } catch {
    return json({ error: "UNQVerify-resultatet er ugyldigt eller udløbet. Start alderskontrollen igen." }, 400, origin);
  }
  if (!claims) return json({ error: "UNQVerify-resultatet mangler de nødvendige aldersoplysninger." }, 400, origin);

  const admin = getAdminClient();
  const now = new Date().toISOString();
  const stateHash = await sha256(state);
  const { data: attempt, error: attemptError } = await admin.from("age_assurance_attempts")
    .update({ consumed_at: now })
    .eq("state_hash", stateHash)
    .is("consumed_at", null)
    .gt("expires_at", now)
    .select("user_id")
    .maybeSingle();
  if (attemptError || !attempt?.user_id) {
    return json({ error: "Alderskontrollen er udløbet eller allerede brugt. Start igen." }, 400, origin);
  }

  const { error: saveError } = await admin.from("age_assurance").upsert({
    user_id: attempt.user_id,
    provider: "unqverify",
    status: claims.verified ? "verified" : "failed",
    verified_at: claims.verified ? now : null,
    expires_at: null,
  }, { onConflict: "user_id" });
  if (saveError) return json({ error: "Aldersresultatet kunne ikke gemmes. Kontakt support." }, 503, origin);

  return json({ verified: claims.verified }, 200, origin);
}

Deno.serve(async (req: Request) => {
  const url = new URL(req.url);
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") {
    if (!origin || !ALLOWED_ORIGINS.has(origin)) return new Response(null, { status: 403 });
    return new Response("ok", {
      headers: {
        "Access-Control-Allow-Origin": origin,
        "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
        "Vary": "Origin",
      },
    });
  }
  if (req.method !== "POST") return json({ error: "Method not allowed." }, 405, origin);

  if (url.pathname.endsWith("/start")) return await startVerification(req, origin);
  if (url.pathname.endsWith("/complete")) return await completeVerification(req, origin);
  return json({ error: "Not found." }, 404, origin);
});
