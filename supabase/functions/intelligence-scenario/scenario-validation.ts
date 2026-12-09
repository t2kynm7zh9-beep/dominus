export type ScenarioRole = "Dominant" | "Sub" | "Slave" | "Switch" | "Andet";
export type ScenarioDuration = "15 minutter" | "30 minutter" | "45 minutter" | "60 minutter";
export type ScenarioIntensity = "Lav" | "Moderat";
export type ScenarioMode = "remote" | "in_person" | "hybrid";

export interface ScenarioRequest {
  topic: string;
  mode: ScenarioMode;
  participants: number;
  roles: ScenarioRole[];
  duration: ScenarioDuration;
  intensity: ScenarioIntensity;
  vibe: string;
}

export interface ScenarioOutput {
  title: string;
  concept: string;
  roles: string[];
  preparation: string[];
  steps: string[];
  completion_criteria: string;
  duration: ScenarioDuration;
  intensity: ScenarioIntensity;
  mode: ScenarioMode;
  consent_check: string;
  stop_rule: string;
  debrief: string;
}

const allowedRoles = new Set<ScenarioRole>(["Dominant", "Sub", "Slave", "Switch", "Andet"]);
const allowedDurations = new Set<ScenarioDuration>(["15 minutter", "30 minutter", "45 minutter", "60 minutter"]);
const allowedIntensities = new Set<ScenarioIntensity>(["Lav", "Moderat"]);
const allowedModes = new Set<ScenarioMode>(["remote", "in_person", "hybrid"]);

const isText = (value: unknown, min: number, max: number): value is string =>
  typeof value === "string" && value.trim().length >= min && value.length <= max;

const isTextArray = (value: unknown, minItems: number, maxItems: number, maxLength: number): value is string[] =>
  Array.isArray(value) && value.length >= minItems && value.length <= maxItems &&
  value.every(item => isText(item, 1, maxLength));

const hasSubmissiveSubject = (text: string): boolean =>
  /\b(?:sub|slave|submissive|slaven|underkastede)\b/i.test(text);

const dominantActor = String.raw`(?:dominant(?:en)?|dom|hersker(?:en|inden)?|toppen|den styrende part|the dominant|the governing participant)`;
const taskAction = String.raw`(?:perform(?:s|ed)?|do(?:es)?|carry out|complete(?:s|d)?|completed|execute(?:s|d)?|executed|write(?:s|n)?|written|send(?:s|t)?|sent|prepare(?:s|d)?|prepared|clean(?:s|ed)?|cleaned|serve(?:s|d)?|served|gennemfør(?:er|e|es|t)|udfør(?:er|e|es|t)|skriv(?:er|e|es|et)|send(?:er|e|es|t)|forbered(?:er|e|es|t)|rengør(?:er|e|es|t)|server(?:er|e|es|t))`;
const assignsTaskToDominant = (text: string): boolean => {
  const activeAssignment = new RegExp(
    String.raw`\\b${dominantActor}\\b.{0,60}\\b(?:(?:skal|vil|kan|bør|must|will|should)\\s+)?${taskAction}\\b`,
    "i",
  );
  const passiveAssignment = new RegExp(
    String.raw`\\b${taskAction}\\b.{0,60}\\b(?:af|by)\\s+${dominantActor}\\b`,
    "i",
  );
  return activeAssignment.test(text) || passiveAssignment.test(text);
};

/** Strictly validates untrusted JSON without silently dropping or rewriting user fields. */
export function parseScenarioRequest(value: unknown): ScenarioRequest | null {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const body = value as Record<string, unknown>;

  if (typeof body.topic !== "string") return null;
  const topic = body.topic.trim();
  if (topic.length < 8 || topic.length > 700) return null;

  if (typeof body.mode !== "string" || !allowedModes.has(body.mode as ScenarioMode)) return null;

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
    mode: body.mode as ScenarioMode,
    participants,
    roles: [...body.roles] as ScenarioRole[],
    duration: duration as ScenarioDuration,
    intensity: intensity as ScenarioIntensity,
    vibe: vibe.trim(),
  };
}

/** Validates model output again before it can be returned to the browser. */
export function parseScenarioOutput(value: unknown, request: ScenarioRequest): ScenarioOutput | null {
  if (!value || typeof value !== "object" || Array.isArray(value)) return null;
  const item = value as Record<string, unknown>;

  if (!isText(item.title, 1, 120) || !isText(item.concept, 1, 1200)) return null;
  if (!Array.isArray(item.roles) || item.roles.length !== request.participants ||
      !item.roles.every((role, index) => role === request.roles[index])) return null;
  if (!isTextArray(item.preparation, 0, 10, 300) || !isTextArray(item.steps, 3, 6, 500)) return null;
  if (!isText(item.completion_criteria, 10, 500)) return null;
  if (request.roles.some(role => role === "Sub" || role === "Slave")) {
    if (!item.steps.every(step => hasSubmissiveSubject(step) && !assignsTaskToDominant(step))) return null;
    if (!hasSubmissiveSubject(item.completion_criteria) || assignsTaskToDominant(item.completion_criteria)) return null;
  }
  if (item.duration !== request.duration || item.intensity !== request.intensity || item.mode !== request.mode) return null;
  if (!isText(item.consent_check, 10, 800) ||
      !isText(item.stop_rule, 10, 800) ||
      !isText(item.debrief, 10, 800)) return null;

  return item as unknown as ScenarioOutput;
}
