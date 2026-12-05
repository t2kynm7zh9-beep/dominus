// DOMINUS Intelligence scenario generator.
// Requires a valid Supabase user JWT, server-recorded age assurance,
// separate AI-processing consent, and an atomic daily quota check.
import { createClient } from "npm:@supabase/supabase-js@2";

const allowedOrigins = new Set([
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
      ...(origin && allowedOrigins.has(origin) ? {
        "Access-Control-Allow-Origin": origin,
        "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
        "Access-Control-Allow-Methods": "POST, OPTIONS",
      } : {}),
    },
  });

const instructions = `
You are DOMINUS Intelligence, a careful creative scenario designer for adults.
Create a practical, non-graphic, consensual BDSM-inspired relationship scenario.
All participants must be adults and must freely opt in to this specific scenario.
Never infer consent from a role, relationship, previous agreement, silence or past activity.
Every participant must be able to decline, pause or stop without punishment or pressure.
Do not create coercion, threats, blackmail, financial pressure, non-consensual humiliation,
dangerous restraint, breath restriction, injury instructions, illegal activity or scenarios
involving intoxication or impaired consent. Do not ask for explicit sexual detail.
Keep suggestions non-graphic, avoid real names and identifying information.
Make each participant's role and actions clear. Include preparation, a short sequence,
a measurable end condition, a check-in and an aftercare/debrief step.
Return the roles array as exactly the selected role names, in the same order, with no added roles.
Return duration and intensity exactly as selected by the user.
When the selected roles include Sub or Slave, every task action must be centered on that
submissive participant as the person performing or receiving the activity. Never describe
the Dominant as the person carrying out the task. The Dominant may define an agreed
framework, observe, offer feedback or provide a pre-approved reward, but the Sub/Slave
remains the active subject of every task step. Do not invent a Sub/Slave role if none was selected.
Every step must be concrete and measurable. State a clear completion_criteria that tells
the participants exactly when the task is complete. A voluntary stop, decline or pause is
always valid and never counts as failure or triggers a consequence.
The task must be a proposal only, never an instruction that someone is obliged to perform.
Return only a JSON object with keys:
title, concept, roles, preparation, steps, completion_criteria, duration, intensity, consent_check, stop_rule, debrief.
roles and preparation are arrays of strings; steps is an array of 3 to 6 strings.
All other values are strings. Keep the output concise and concrete.
`;

const schema = {
  type: "object",
  additionalProperties: false,
  properties: {
    title: { type: "string" },
    concept: { type: "string" },
    roles: { type: "array", items: { type: "string" } },
    preparation: { type: "array", items: { type: "string" } },
    steps: { type: "array", items: { type: "string" }, minItems: 3, maxItems: 6 },
    completion_criteria: { type: "string" },
    duration: { type: "string" },
    intensity: { type: "string" },
    consent_check: { type: "string" },
    stop_rule: { type: "string" },
    debrief: { type: "string" },
  },
  required: ["title","concept","roles","preparation","steps","completion_criteria","duration","intensity","consent_check","stop_rule","debrief"],
};

Deno.serve(async (req: Request) => {
  const origin = req.headers.get("origin");
  if (req.method === "OPTIONS") {
    if (!origin || !allowedOrigins.has(origin)) return new Response(null, { status: 403 });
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
  if (!origin || !allowedOrigins.has(origin)) return json({ error: "Origin not allowed." }, 403, origin);

  const authorization = req.headers.get("authorization");
  const apiKey = req.headers.get("apikey");
  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const openAiKey = Deno.env.get("OPENAI_API_KEY");
  const model = Deno.env.get("OPENAI_MODEL");

  let publishableKey = Deno.env.get("SUPABASE_ANON_KEY") || "";
  const publishableMap = Deno.env.get("SUPABASE_PUBLISHABLE_KEYS");
  if (publishableMap) {
    try { publishableKey = JSON.parse(publishableMap).default || publishableKey; } catch { /* use legacy fallback */ }
  }

  if (!supabaseUrl || !publishableKey || !openAiKey || !model) {
    return json({ error: "Intelligence is not configured on the server." }, 503, origin);
  }
  if (!authorization?.startsWith("Bearer ") || !apiKey) {
    return json({ error: "Sign in is required." }, 401, origin);
  }

  const supabase = createClient(supabaseUrl, publishableKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false },
  });

  const { data: userData, error: userError } = await supabase.auth.getUser(authorization.slice(7));
  if (userError || !userData.user) return json({ error: "Your session is not valid. Sign in again." }, 401, origin);

  const contentLength = Number(req.headers.get("content-length") || "0");
  if (contentLength > 10000) return json({ error: "Request is too large." }, 413, origin);
  if (!(req.headers.get("content-type") || "").toLowerCase().includes("application/json")) {
    return json({ error: "Content-Type must be application/json." }, 415, origin);
  }

  let body: Record<string, unknown>;
  try {
    // Enforce the limit while streaming; Content-Length may be omitted or forged.
    if (!req.body) throw new Error("Missing body");
    const reader = req.body.getReader();
    const chunks: Uint8Array[] = [];
    let totalBytes = 0;
    while (true) {
      const { value, done } = await reader.read();
      if (done) break;
      totalBytes += value.byteLength;
      if (totalBytes > 10000) {
        await reader.cancel();
        return json({ error: "Request is too large." }, 413, origin);
      }
      chunks.push(value);
    }
    const bytes = new Uint8Array(totalBytes);
    let offset = 0;
    for (const chunk of chunks) {
      bytes.set(chunk, offset);
      offset += chunk.byteLength;
    }
    body = JSON.parse(new TextDecoder().decode(bytes));
    if (!body || typeof body !== "object" || Array.isArray(body)) throw new Error("Invalid body");
  } catch {
    return json({ error: "Invalid JSON request." }, 400, origin);
  }

  const topic = typeof body.topic === "string" ? body.topic.trim() : "";
  const allowedRoles = new Set(["Dominant", "Sub", "Slave", "Switch", "Andet"]);
  const roles = Array.isArray(body.roles) ? body.roles.filter((x): x is string => typeof x === "string").slice(0, 4) : [];
  const participants = Number(body.participants);
  const duration = typeof body.duration === "string" ? body.duration : "30 minutter";
  const intensity = typeof body.intensity === "string" ? body.intensity : "Lav";
  const vibe = typeof body.vibe === "string" ? body.vibe.trim() : "Legende og fokuseret";

  if (topic.length < 8 || topic.length > 700 || participants < 2 || participants > 4 ||
      !Number.isInteger(participants) || roles.length !== participants ||
      roles.some(role => !allowedRoles.has(role)) || !["15 minutter","30 minutter","45 minutter","60 minutter"].includes(duration) ||
      !["Lav","Moderat"].includes(intensity) || vibe.length > 100) {
    return json({ error: "Check the scenario fields and try again." }, 400, origin);
  }

  const { data: eligible, error: eligibilityError } = await supabase.rpc("can_use_intelligence");
  if (eligibilityError || eligible !== true) {
    return json({ error: "Current age verification and separate AI-processing consent are required." }, 403, origin);
  }

  const { data: quotaAvailable, error: quotaError } = await supabase.rpc("consume_intelligence_quota");
  if (quotaError || quotaAvailable !== true) {
    return json({ error: "Daily scenario limit reached. Try again tomorrow." }, 429, origin);
  }

  const userInput = [
    "Create one scenario using these user-selected settings:",
    `Theme: ${topic}`,
    `Participants: ${participants}`,
    `Roles: ${roles.join(", ")}`,
    `Duration: ${duration}`,
    `Intensity: ${intensity}`,
    `Vibe: ${vibe}`,
    "Keep every action optional and individually accepted. Do not add any participant or role not listed.",
  ].join("\n");

  try {
    const response = await fetch("https://api.openai.com/v1/responses", {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${openAiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        model,
        store: false,
        max_output_tokens: 1200,
        instructions,
        input: userInput,
        text: { format: { type: "json_schema", name: "dominus_scenario", strict: true, schema } },
      }),
      signal: AbortSignal.timeout(45000),
    });

    if (!response.ok) {
      // Do not return or log provider response bodies; they may contain sensitive context.
      return json({ error: "The scenario service is temporarily unavailable." }, 502, origin);
    }
    const result = await response.json();
    const outputText = (result.output || [])
      .flatMap((item: any) => item.content || [])
      .filter((item: any) => item.type === "output_text")
      .map((item: any) => item.text)
      .join("\n");
    if (!outputText) return json({ error: "No scenario was returned. Please try again." }, 502, origin);

    let scenario: Record<string, unknown>;
    try { scenario = JSON.parse(outputText); } catch { return json({ error: "The scenario could not be validated." }, 502, origin); }
    const valid = typeof scenario.title === "string" && scenario.title.length <= 120 &&
      typeof scenario.concept === "string" && scenario.concept.length <= 1200 &&
      Array.isArray(scenario.roles) && scenario.roles.length === participants &&
      scenario.roles.every((x: unknown, index: number) => typeof x === "string" && x === roles[index]) &&
      Array.isArray(scenario.preparation) && scenario.preparation.length <= 10 &&
      scenario.preparation.every((x: unknown) => typeof x === "string" && x.length <= 300) &&
      Array.isArray(scenario.steps) && scenario.steps.length >= 3 && scenario.steps.length <= 6 &&
      scenario.steps.every((x: unknown) => typeof x === "string" && x.length <= 500) &&
      typeof scenario.completion_criteria === "string" && scenario.completion_criteria.length >= 10 && scenario.completion_criteria.length <= 500 &&
      scenario.duration === duration && scenario.intensity === intensity &&
      typeof scenario.consent_check === "string" && scenario.consent_check.length <= 800 &&
      typeof scenario.stop_rule === "string" && scenario.stop_rule.length <= 800 &&
      typeof scenario.debrief === "string" && scenario.debrief.length <= 800;
    if (!valid) return json({ error: "The scenario could not be validated." }, 502, origin);

    return json({ scenario }, 200, origin);
  } catch {
    return json({ error: "The scenario service timed out or is unavailable." }, 502, origin);
  }
});
