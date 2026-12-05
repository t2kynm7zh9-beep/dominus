export type ScenarioRole = "Dominant" | "Sub" | "Slave" | "Switch" | "Andet";
export type ScenarioDuration = "15 minutter" | "30 minutter" | "45 minutter" | "60 minutter";
export type ScenarioIntensity = "Lav" | "Moderat";

export interface ScenarioRequest {
  topic: string;
  participants: number;
  roles: ScenarioRole[];
  duration: ScenarioDuration;
  intensity: ScenarioIntensity;
  vibe: string;
}

const allowedRoles = new Set<ScenarioRole>(["Dominant", "Sub", "Slave", "Switch", "Andet"]);
const allowedDurations = new Set<ScenarioDuration>(["15 minutter", "30 minutter", "45 minutter", "60 minutter"]);
const allowedIntensities = new Set<ScenarioIntensity>(["Lav", "Moderat"]);

/** Strictly validates untrusted JSON without silently dropping or rewriting user fields. */
export function parseScenarioRequest(value: unknown): ScenarioRequest | null {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const body = value as Record<string, unknown>;

  if (typeof body.topic !== "string") return null;
  const topic = body.topic.trim();
  if (topic.length < 8 || topic.length > 700) return null;

  if (!Number.isInteger(body.participants) || typeof body.participants !== "number" ||
      body.participants < 2 || body.participants > 4) return null;
  const participants = body.participants;

  if (!Array.isArray(body.roles) || body.roles.length !== participants ||
      !body.roles.every((role): role is ScenarioRole =>
        typeof role === "string" && allowedRoles.has(role as ScenarioRole))) return null;

  const duration = body.duration === undefined ? "30 minutter" : body.duration;
  const intensity = body.intensity === undefined ? "Lav" : body.intensity;
  const vibe = body.vibe === undefined ? "Legende og fokuseret" : body.vibe;
  if (typeof duration !== "string" || !allowedDurations.has(duration as ScenarioDuration) ||
      typeof intensity !== "string" || !allowedIntensities.has(intensity as ScenarioIntensity) ||
      typeof vibe !== "string" || vibe.trim().length > 100) return null;

  return {
    topic,
    participants,
    roles: [...body.roles] as ScenarioRole[],
    duration: duration as ScenarioDuration,
    intensity: intensity as ScenarioIntensity,
    vibe: vibe.trim(),
  };
}
