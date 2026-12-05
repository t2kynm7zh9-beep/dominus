export interface AgeVerificationResult {
  verified: boolean;
}

/** Fail closed unless the signed provider payload has the documented claims. */
export function parseAgeVerificationResult(payload: Record<string, unknown>): AgeVerificationResult | null {
  const result = payload.aldersverificeringdk_verification_result;
  const age = payload.aldersverificeringdk_verification_age;
  if (typeof result !== "boolean" || typeof age !== "number" ||
      !Number.isFinite(age) || age < 0 || age > 130) return null;
  return { verified: result === true && age >= 18 };
}
