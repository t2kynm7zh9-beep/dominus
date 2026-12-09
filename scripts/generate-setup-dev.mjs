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
  let previousIndex = -1;
  for (const section of sections) {
    const marker = section.split("\\n", 1)[0];
    const markerIndex = current.indexOf(marker);
    if (markerIndex <= previousIndex || !current.includes(section.trimEnd())) {
      console.error(`Bootstrap is missing or out of order: ${marker}`);
      process.exitCode = 1;
      break;
    }
    previousIndex = markerIndex;
  }
  if (process.exitCode !== 1) {
    console.log(`Bootstrap contains all ${names.length} migrations in order.`);
  }
} else {
  await writeFile(outputPath, generated, "utf8");
  console.log(`Generated supabase/setup_dev.sql from ${names.length} migrations.`);
}
