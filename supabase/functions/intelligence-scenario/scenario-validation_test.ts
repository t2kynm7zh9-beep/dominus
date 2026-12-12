import { assertEquals } from "jsr:@std/assert";
import { parseScenarioOutput, parseScenarioRequest, type ScenarioOutput, type ScenarioRequest } from "./scenario-validation.ts";

const validRequest: ScenarioRequest = {
  topic: "En rolig struktureret aften med tydelige aftaler",
  mode: "in_person",
  participants: 2,
  roles: ["Dominant", "Sub"],
  duration: "30 minutter",
  intensity: "Lav",
  vibe: "Rolig og fokuseret",
};

const validOutput: ScenarioOutput = {
  title: "En aftale med tydelig afslutning",
  concept: "Et kort og frivilligt forløb med klare forventninger.",
  roles: ["Dominant", "Sub"],
  preparation: ["Aftal stopord og rammer."],
  steps: ["Sub læser aftalen højt.", "Sub gennemfører den valgte opgave.", "Sub bekræfter afslutningen."],
  completion_criteria: "Sub har gennemført alle tre trin eller frivilligt stoppet forløbet.",
  duration: "30 minutter",
  intensity: "Lav",
  mode: "in_person",
  consent_check: "Begge bekræfter frivilligt deltagelse inden start.",
  stop_rule: "Begge kan stoppe eller holde pause når som helst.",
  debrief: "Tal sammen om oplevelsen og eventuelle ændringer.",
};

Deno.test("accepts a complete valid scenario request", () => {
  assertEquals(parseScenarioRequest(validRequest), validRequest);
});

Deno.test("rejects missing or unsupported activity context", () => {
  const { mode: _mode, ...withoutMode } = validRequest;
  assertEquals(parseScenarioRequest(withoutMode), null);
  assertEquals(parseScenarioRequest({ ...validRequest, mode: "somewhere" }), null);
});

Deno.test("rejects non-string role values instead of silently filtering them", () => {
  assertEquals(parseScenarioRequest({ ...validRequest, roles: ["Dominant", 7] }), null);
});

Deno.test("rejects additional roles beyond the participant count", () => {
  assertEquals(parseScenarioRequest({ ...validRequest, roles: ["Dominant", "Sub", "Switch"] }), null);
});

Deno.test("rejects participant and role count mismatches", () => {
  assertEquals(parseScenarioRequest({ ...validRequest, participants: 3 }), null);
});

Deno.test("rejects unknown roles", () => {
  assertEquals(parseScenarioRequest({ ...validRequest, roles: ["Dominant", "Admin"] }), null);
});

Deno.test("rejects malformed optional settings instead of silently defaulting them", () => {
  assertEquals(parseScenarioRequest({ ...validRequest, vibe: 42 }), null);
});

Deno.test("supports documented defaults only when optional fields are omitted", () => {
  assertEquals(
    parseScenarioRequest({ topic: validRequest.topic, mode: validRequest.mode, participants: 2, roles: validRequest.roles }),
    { ...validRequest, duration: "30 minutter", intensity: "Lav", vibe: "Legende og fokuseret" },
  );
});

Deno.test("rejects non-object JSON values", () => {
  assertEquals(parseScenarioRequest(["not", "an", "object"]), null);
});

Deno.test("accepts a complete valid model response", () => {
  assertEquals(parseScenarioOutput(validOutput, validRequest), validOutput);
});

Deno.test("rejects model responses with a different activity context", () => {
  assertEquals(parseScenarioOutput({ ...validOutput, mode: "remote" }, validRequest), null);
});

Deno.test("rejects model responses that add or reorder participant roles", () => {
  assertEquals(parseScenarioOutput({ ...validOutput, roles: ["Sub", "Dominant"] }, validRequest), null);
});

Deno.test("rejects model responses with a different duration or intensity", () => {
  assertEquals(parseScenarioOutput({ ...validOutput, duration: "60 minutter" }, validRequest), null);
  assertEquals(parseScenarioOutput({ ...validOutput, intensity: "Moderat" }, validRequest), null);
});

Deno.test("rejects too few or too many steps", () => {
  assertEquals(parseScenarioOutput({ ...validOutput, steps: ["Kun et trin"] }, validRequest), null);
  assertEquals(parseScenarioOutput({ ...validOutput, steps: [...validOutput.steps, "Ekstra trin", "Ekstra trin", "Ekstra trin", "Ekstra trin"] }, validRequest), null);
});

Deno.test("rejects empty consent, stop and debrief safeguards", () => {
  assertEquals(parseScenarioOutput({ ...validOutput, consent_check: "" }, validRequest), null);
  assertEquals(parseScenarioOutput({ ...validOutput, stop_rule: " " }, validRequest), null);
  assertEquals(parseScenarioOutput({ ...validOutput, debrief: "" }, validRequest), null);
});

Deno.test("rejects an unclear completion criterion", () => {
  assertEquals(parseScenarioOutput({ ...validOutput, completion_criteria: "Done" }, validRequest), null);
});

Deno.test("rejects malformed step and preparation entries", () => {
  assertEquals(parseScenarioOutput({ ...validOutput, steps: ["Ok", 4, "Ok"] }, validRequest), null);
  assertEquals(parseScenarioOutput({ ...validOutput, preparation: [" ".repeat(1)] }, validRequest), null);
});

Deno.test("requires the Sub or Slave to be explicit in every task step and the completion criterion", () => {
  assertEquals(parseScenarioOutput({
    ...validOutput,
    steps: ["Sub læser aftalen højt.", "Den anden deltager venter.", "Sub bekræfter afslutningen."],
  }, validRequest), null);
  assertEquals(parseScenarioOutput({
    ...validOutput,
    completion_criteria: "Forløbet er afsluttet, når alle trin er gennemført.",
  }, validRequest), null);
});

Deno.test("rejects task steps that assign performance to the Dominant", () => {
  assertEquals(parseScenarioOutput({
    ...validOutput,
    steps: ["Sub læser aftalen højt.", "Dominant gennemfører opgaven.", "Sub bekræfter afslutningen."],
  }, validRequest), null);
  assertEquals(parseScenarioOutput({
    ...validOutput,
    completion_criteria: "Dominant gennemfører alle tre trin før forløbet afsluttes.",
  }, validRequest), null);
});

Deno.test("rejects passive wording that assigns the task to the Dominant", () => {
  assertEquals(parseScenarioOutput({
    ...validOutput,
    steps: ["Sub læser aftalen højt.", "Opgaven udføres af Dominant.", "Sub bekræfter afslutningen."],
  }, validRequest), null);
  assertEquals(parseScenarioOutput({
    ...validOutput,
    completion_criteria: "Alle trin er gennemført af den styrende part, før forløbet afsluttes.",
  }, validRequest), null);
  assertEquals(parseScenarioOutput({
    ...validOutput,
    steps: ["Sub læser aftalen højt.", "The task is completed by the governing participant.", "Sub bekræfter afslutningen."],
  }, validRequest), null);
});

Deno.test("supports Slave wording while keeping the submissive participant central", () => {
  const request: ScenarioRequest = { ...validRequest, roles: ["Dominant", "Slave"] };
  const output: ScenarioOutput = {
    ...validOutput,
    roles: ["Dominant", "Slave"],
    steps: ["Slaven læser aftalen højt.", "Slaven gennemfører den valgte opgave.", "Slaven bekræfter afslutningen."],
    completion_criteria: "Slaven har gennemført alle tre trin eller frivilligt stoppet forløbet.",
  };
  assertEquals(parseScenarioOutput(output, request), output);
  assertEquals(parseScenarioOutput({
    ...output,
    steps: ["Slaven læser aftalen højt.", "Dominant udfører opgaven.", "Slaven bekræfter afslutningen."],
  }, request), null);
});

Deno.test("keeps scenarios without Sub or Slave role unaffected by submissive-actor checks", () => {
  const request: ScenarioRequest = { ...validRequest, roles: ["Dominant", "Switch"] };
  const output: ScenarioOutput = {
    ...validOutput,
    roles: ["Dominant", "Switch"],
    steps: ["Dominant forbereder rammen.", "Switch vælger en aktivitet.", "Begge afslutter sammen."],
    completion_criteria: "Forløbet er afsluttet, når begge deltagere er færdige.",
  };
  assertEquals(parseScenarioOutput(output, request), output);
});
