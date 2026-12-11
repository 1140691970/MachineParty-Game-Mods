#!/usr/bin/env node
/**
 * Contract & packaging test runner (zero dependencies, compatible with Node 16+).
 */
import { execFileSync } from "node:child_process";
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { packAllMods, REPO_ROOT } from "./pack-mods.mjs";

let passed = 0;

function test(name, fn) {
  try {
    fn();
    console.log(`  PASS  ${name}`);
    passed++;
  } catch (err) {
    console.error(`  FAIL  ${name}`);
    console.error(err);
    process.exit(1);
  }
}

console.log("Running MachineParty Game Mods contract tests...");

test("catalog/games.json schema & required core modules", () => {
  const catalog = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, "catalog", "games.json"), "utf8"));
  assert.equal(catalog.schema, 1);
  assert.equal(catalog.defaultMaxPlayers, 12);
  assert.ok(catalog.maxPlayersPresets.includes(12));

  const coreIds = catalog.coreModules.map((m) => m.id);
  assert.ok(coreIds.includes("mpm-core"));
  assert.ok(coreIds.includes("mpgm-multiplayer"));
  assert.ok(coreIds.includes("mpgm-bots"));
  assert.ok(coreIds.includes("team-party"));
  assert.ok(catalog.games.length >= 1, "Expected at least 1 bundled game in catalog");
});

test("every mod has valid mod.json, entry script, and README.md", () => {
  const catalog = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, "catalog", "games.json"), "utf8"));
  for (const item of [...catalog.coreModules, ...catalog.games]) {
    const dir = path.join(REPO_ROOT, item.sourceDir);
    const modJson = JSON.parse(fs.readFileSync(path.join(dir, "mod.json"), "utf8"));
    assert.equal(modJson.id, item.id);
    assert.equal(modJson.version, item.version);
    assert.ok(fs.existsSync(path.join(dir, modJson.entry)), `Missing entry ${modJson.entry}`);
    assert.ok(fs.existsSync(path.join(dir, "README.md")), `Missing README.md for ${item.id}`);
  }
});

test("deterministic packaging matches mpm-core lock and produces identical SHA-256 across runs", () => {
  const lock = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, "catalog", "mpm-core-lock.json"), "utf8"));
  const out1 = path.join(REPO_ROOT, "dist", ".test-pack-1");
  const out2 = path.join(REPO_ROOT, "dist", ".test-pack-2");
  try {
    const r1 = packAllMods(out1).records;
    const r2 = packAllMods(out2).records;
    assert.equal(r1.length, r2.length);
    for (let i = 0; i < r1.length; i++) {
      assert.equal(r1[i].sha256, r2[i].sha256, `Non-deterministic hash for ${r1[i].id}`);
      assert.equal(r1[i].size, r2[i].size);
    }
    const coreRec = r1.find((r) => r.id === "mpm-core");
    assert.ok(coreRec, "mpm-core package record missing");
    assert.equal(coreRec.size, lock.size, "mpm-core size does not match catalog/mpm-core-lock.json");
    assert.equal(coreRec.sha256, lock.sha256, "mpm-core sha256 does not match catalog/mpm-core-lock.json");
  } finally {
    fs.rmSync(out1, { recursive: true, force: true });
    fs.rmSync(out2, { recursive: true, force: true });
  }
});

test("sdk/mpm-core/tools/lint.mjs passes on core modules and all games", () => {
  const catalog = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, "catalog", "games.json"), "utf8"));
  const targets = [
    ...catalog.coreModules.map((m) => path.join(REPO_ROOT, m.sourceDir)),
    ...catalog.games.map((g) => path.join(REPO_ROOT, g.sourceDir)),
  ];
  execFileSync(
    process.execPath,
    [path.join(REPO_ROOT, "sdk", "mpm-core", "tools", "lint.mjs"), ...targets],
    { cwd: REPO_ROOT, stdio: "pipe" }
  );
});

test("UI i18n dictionary has zh-CN, zh-TW, and en parity", async () => {
  const { MESSAGES } = await import("../apps/desktop/ui/i18n.js");
  const baseKeys = Object.keys(MESSAGES["zh-CN"]).sort();
  assert.deepEqual(Object.keys(MESSAGES["zh-TW"]).sort(), baseKeys);
  assert.deepEqual(Object.keys(MESSAGES["en"]).sort(), baseKeys);
  const baseErrorKeys = Object.keys(MESSAGES["zh-CN"].errors).sort();
  assert.deepEqual(Object.keys(MESSAGES["zh-TW"].errors).sort(), baseErrorKeys);
  assert.deepEqual(Object.keys(MESSAGES["en"].errors).sort(), baseErrorKeys);
});

test("player/dynamic-authority entity overrides never declare @rpc(\"authority\")", () => {
  const officialDir = path.join(REPO_ROOT, "core", "mpgm-multiplayer", "official_games");
  const entityFiles = fs
    .readdirSync(officialDir)
    .filter((f) => /^override_.*_(player|hunter|duck|device)\.gd$/.test(f))
    .sort();
  assert.ok(entityFiles.length > 0, "Expected entity override scripts in official_games");
  for (const file of entityFiles) {
    const src = fs.readFileSync(path.join(officialDir, file), "utf8");
    const lines = src.split(/\r?\n/);
    for (let i = 0; i < lines.length; i++) {
      assert.ok(
        !/@rpc\s*\([^)]*["']authority["']/.test(lines[i]),
        `${file}:${i + 1} uses @rpc("authority") on a per-player/dynamic-authority node; use @rpc("any_peer", ...) with a get_remote_sender_id() > 1 guard so remote clients do not drop server RPCs`
      );
    }
  }
});

console.log(`\nAll ${passed} contract tests passed!`);
