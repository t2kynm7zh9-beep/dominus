import { assertEquals } from "jsr:@std/assert@1";
import { parseAgeVerificationResult } from "./age-assurance-validation.ts";

Deno.test("accepts a positive verified adult result", () => {
  assertEquals(parseAgeVerificationResult({
    aldersverificeringdk_verification_result: true,
    aldersverificeringdk_verification_age: 18,
  }), { verified: true });
});

Deno.test("rejects a provider-declared underage result", () => {
  assertEquals(parseAgeVerificationResult({
    aldersverificeringdk_verification_result: false,
    aldersverificeringdk_verification_age: 17,
  }), { verified: false });
});

Deno.test("fails closed if a positive result reports an age below 18", () => {
  assertEquals(parseAgeVerificationResult({
    aldersverificeringdk_verification_result: true,
    aldersverificeringdk_verification_age: 17,
  }), { verified: false });
});

Deno.test("rejects missing or malformed claims", () => {
  assertEquals(parseAgeVerificationResult({}), null);
  assertEquals(parseAgeVerificationResult({
    aldersverificeringdk_verification_result: "true",
    aldersverificeringdk_verification_age: 22,
  }), null);
  assertEquals(parseAgeVerificationResult({
    aldersverificeringdk_verification_result: true,
    aldersverificeringdk_verification_age: 131,
  }), null);
});
