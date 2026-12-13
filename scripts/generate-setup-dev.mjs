#!/usr/bin/env node
/**
 * Rebuild the empty-project Supabase bootstrap from the ordered migrations.
 *
 * Usage:
 *   node scripts/generate-setup-dev.mjs
 *   node scripts/generate-setup-dev.mjs --check
 *
 * Never run supabase/setup_dev.sql against an existing project. Apply migrations
 * incrementally to existing databases.
 */
import { readdir, readFile, writeFile } from "node:fs/promises";
import { join } from "node:path";

const root = process.cwd();
const migrationDir = join(root, "supabase", "migrations");
const outputPath = join(root, "supabase", "setup_dev.sql");
const header = [
  "-- DOMINUS development bootstrap for a NEW, EMPTY Supabase project only.",
  "-- Never run this file against an existing project. Apply migrations incrementally instead.",
  "",
  "",
  ""
].join("\n");

const names = (await readdir(migrationDir))
  .filter((name) => name.endsWith(".sql"))
  .sort();

if (names.length === 0) {
  throw new Error("No SQL migrations found; refusing to overwrite the bootstrap.");
}

const sections = [];
for (const name of names) {
  const path = join(migrationDir, name);
  const sql = (await readFile(path, "utf8")).trim();
  if (!sql) throw new Error(`Migration is empty: ${name}`);
  sections.push(`-- ===== ${`supabase/migrations/${name}`} =====\n\n${sql}\n`);
}

const generated = header + sections
  .map((section, index) => index === 0 ? section : `\n${section}`)
  .join("");

if (process.argv.includes("--check")) {
  const current = await readFile(outputPath, "utf8");
  if (current !== generated) {
    let mismatch = 0;
    while (
      mismatch < current.length &&
      mismatch < generated.length &&
      current[mismatch] === generated[mismatch]
    ) mismatch += 1;

    const line = current.slice(0, mismatch).split("\n").length;
    const sectionStart = current.lastIndexOf("-- ===== ", mismatch);
    const sectionEnd = current.indexOf("\n", sectionStart);
    const section = sectionStart >= 0
      ? current.slice(sectionStart, sectionEnd < 0 ? undefined : sectionEnd)
      : "(bootstrap header)";
    const contextStart = Math.max(0, mismatch - 180);
    const contextEnd = mismatch + 260;

    console.error(
      "supabase/setup_dev.sql is not an exact rendering of the ordered migration files."
    );
    console.error(`First mismatch: byte ${mismatch}, line ${line}, section ${section}`);
    console.error("Expected: " + JSON.stringify(generated.slice(contextStart, contextEnd)));
    console.error("Actual:   " + JSON.stringify(current.slice(contextStart, contextEnd)));
    console.error(
      `Lengths: expected ${generated.length} bytes, actual ${current.length} bytes.`
    );
    console.error("Run: node scripts/generate-setup-dev.mjs");
    process.exitCode = 1;
  } else {
    console.log(`Bootstrap exactly matches all ${names.length} ordered migrations.`);
  }
} else {
  await writeFile(outputPath, generated, "utf8");
  console.log(`Generated supabase/setup_dev.sql from ${names.length} migrations.`);
}
