import { execFileSync } from "node:child_process";

const base = process.env.GITHUB_BASE_REF || "staging";
execFileSync("git", ["fetch", "origin", base], { stdio: "inherit" });

const diff = execFileSync(
  "git",
  ["diff", "--name-status", "--find-renames", `origin/${base}...HEAD`, "--", "supabase/migrations"],
  { encoding: "utf8" },
);
const changes = diff.trim() ? diff.trim().split("\n").map((line) => line.split("\t")) : [];
const rewritten = changes.filter(([status]) => status !== "A");

if (rewritten.length) {
  console.error("Existing migrations from the base branch must never be edited or deleted:");
  for (const [status, ...paths] of rewritten) console.error(`  ${status}\t${paths.join("\t")}`);
  process.exit(1);
}

const added = changes.filter(([status]) => status === "A").length;
console.log(`Migration baseline check passed: ${added} new forward-only migration(s); no existing migration was modified or deleted.`);
