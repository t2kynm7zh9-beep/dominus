import { assertEquals } from "jsr:@std/assert";
import { parseScenarioRequest } from "./scenario-validation.ts";

const valid = {
  topic: "En rolig struktureret aften med tydelige aftaler",
  participants: 2,
  roles: ["Dominant", "Sub"],
  duration: "30 minutter",
  intensity: "Lav",
  vibe: "Rolig og fokuseret",
};

Deno.test("accepts a complete valid scenario request", () => {
  assertEquals(parseScenarioRequest(valid), valid);
});

Deno.test("rejects non-string role values instead of silently filtering them", () => {
  assertEquals(parseScenarioRequest({ ...valid, roles: ["Dominant", 7] }), null);
});

Deno.test("rejects additional roles beyond the participant count", () => {
  assertEquals(parseScenarioRequest({ ...valid, roles: ["Dominant", "Sub", "Switch"] }), null);
});

Deno.test("rejects participant and role count mismatches", () => {
  assertEquals(parseScenarioRequest({ ...valid, participants: 3 }), null);
});

Deno.test("rejects unknown roles", () => {
  assertEquals(parseScenarioRequest({ ...valid, roles: ["Dominant", "Admin"] }), null);
});

Deno.test("rejects malformed optional settings instead of silently defaulting them", () => {
  assertEquals(parseScenarioRequest({ ...valid, vibe: 42 }), null);
});

Deno.test("supports documented defaults only when optional fields are omitted", () => {
  assertEquals(
    parseScenarioRequest({ topic: valid.topic, participants: 2, roles: valid.roles }),
    { ...valid, duration: "30 minutter", intensity: "Lav", vibe: "Legende og fokuseret" },
  );
});

Deno.test("rejects non-object JSON values", () => {
  assertEquals(parseScenarioRequest(["not", "an", "object"]), null);
});
