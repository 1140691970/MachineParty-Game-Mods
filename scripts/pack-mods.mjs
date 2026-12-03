#!/usr/bin/env node
/**
 * Deterministic ZIP packager for MachineParty Game Mods (zero dependencies, Node 16+).
 * Uses ZIP_STORED (method 0) with fixed DOS timestamp (1980-01-01 00:00:00) for identical SHA-256 across OSes.
 */
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
export const REPO_ROOT = path.resolve(__dirname, "..");

const CRC_TABLE = (() => {
  const table = new Uint32Array(256);
  for (let i = 0; i < 256; i++) {
    let c = i;
    for (let k = 0; k < 8; k++) {
      c = (c & 1) !== 0 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
    }
    table[i] = c >>> 0;
  }
  return table;
})();

function crc32(buf) {
  let crc = 0xffffffff;
  for (let i = 0; i < buf.length; i++) {
    crc = CRC_TABLE[(crc ^ buf[i]) & 0xff] ^ (crc >>> 8);
  }
  return (crc ^ 0xffffffff) >>> 0;
}

export function buildDeterministicZip(entries) {
  // entries: Array<{ name: string, data: Buffer }>
  const sorted = [...entries].sort((a, b) => a.name.localeCompare(b.name, "en"));
  const localParts = [];
  const centralParts = [];
  let offset = 0;

  for (const entry of sorted) {
    const rel = entry.name.replace(/\\/g, "/");
    const nameBuf = Buffer.from(rel, "utf8");
    const flags = /[^\x00-\x7f]/.test(rel) ? 0x0800 : 0x0000;
    const data = entry.data;
    const crc = crc32(data);

    const local = Buffer.alloc(30 + nameBuf.length);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4); // version needed
    local.writeUInt16LE(flags, 6); // UTF-8 flag when non-ASCII
    local.writeUInt16LE(0, 8); // method: stored
    local.writeUInt16LE(0, 10); // mod time: 00:00:00
    local.writeUInt16LE(0x0021, 12); // mod date: 1980-01-01
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(data.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBuf.length, 26);
    local.writeUInt16LE(0, 28);
    nameBuf.copy(local, 30);

    const central = Buffer.alloc(46 + nameBuf.length);
    central.writeUInt32LE(0x02014b50, 0);
    central.writeUInt16LE(0x0314, 4); // version made by: UNIX 2.0
    central.writeUInt16LE(20, 6);
    central.writeUInt16LE(flags, 8);
    central.writeUInt16LE(0, 10);
    central.writeUInt16LE(0, 12);
    central.writeUInt16LE(0x0021, 14);
    central.writeUInt32LE(crc, 16);
    central.writeUInt32LE(data.length, 20);
    central.writeUInt32LE(data.length, 24);
    central.writeUInt16LE(nameBuf.length, 28);
    central.writeUInt16LE(0, 30);
    central.writeUInt16LE(0, 32);
    central.writeUInt16LE(0, 34);
    central.writeUInt16LE(0, 36);
    central.writeUInt32LE(0x81a40000, 38); // external attrs: regular file 0644
    central.writeUInt32LE(offset, 42);
    nameBuf.copy(central, 46);

    localParts.push(local, data);
    centralParts.push(central);
    offset += local.length + data.length;
  }

  const centralDir = Buffer.concat(centralParts);
  const eocd = Buffer.alloc(22);
  eocd.writeUInt32LE(0x06054b50, 0);
  eocd.writeUInt16LE(0, 4);
  eocd.writeUInt16LE(0, 6);
  eocd.writeUInt16LE(sorted.length, 8);
  eocd.writeUInt16LE(sorted.length, 10);
  eocd.writeUInt32LE(centralDir.length, 12);
  eocd.writeUInt32LE(offset, 16);
  eocd.writeUInt16LE(0, 20);

  return Buffer.concat([...localParts, centralDir, eocd]);
}

export function isSkippedModEntry(name) {
  return (
    name.startsWith(".") ||
    name === "project.godot" ||
    name === "self_test.gd" ||
    name === "tests" ||
    name.endsWith("_test.gd") ||
    name.endsWith(".uid") ||
    name.endsWith(".sh") ||
    name.endsWith(".md") ||
    name.endsWith("_scene.tscn")
  );
}

export function toLf(bytes) {
  if (bytes.includes(0)) return bytes;
  let count = 0;
  for (let i = 0; i < bytes.length - 1; i++) {
    if (bytes[i] === 13 && bytes[i + 1] === 10) count++;
  }
  if (count === 0) return bytes;
  const out = Buffer.allocUnsafe(bytes.length - count);
  let j = 0;
  for (let i = 0; i < bytes.length; i++) {
    if (bytes[i] === 13 && bytes[i + 1] === 10) continue;
    out[j++] = bytes[i];
  }
  return out;
}

export function collectModFiles(modDir, prefix = "") {
  const out = [];
  for (const name of fs.readdirSync(modDir).sort((a, b) => a.localeCompare(b, "en"))) {
    if (isSkippedModEntry(name)) continue;
    const full = path.join(modDir, name);
    const stat = fs.statSync(full);
    if (stat.isSymbolicLink()) continue;
    const rel = prefix ? `${prefix}/${name}` : name;
    if (stat.isDirectory()) {
      out.push(...collectModFiles(full, rel));
    } else if (stat.isFile()) {
      out.push({ name: rel, data: toLf(fs.readFileSync(full)) });
    }
  }
  return out;
}

export function packAllMods(outDir = path.join(REPO_ROOT, "dist", "production", "packages")) {
  const catalogPath = path.join(REPO_ROOT, "catalog", "games.json");
  const catalog = JSON.parse(fs.readFileSync(catalogPath, "utf8"));
  const lockPath = path.join(REPO_ROOT, "catalog", "mpm-core-lock.json");
  const mpmCoreLock = fs.existsSync(lockPath)
    ? JSON.parse(fs.readFileSync(lockPath, "utf8"))
    : null;
  fs.mkdirSync(outDir, { recursive: true });
  for (const existing of fs.readdirSync(outDir)) {
    if (existing.endsWith(".zip")) {
      fs.rmSync(path.join(outDir, existing), { force: true });
    }
  }

  const allItems = [
    ...catalog.coreModules.map((m) => ({ ...m, kind: "core" })),
    ...catalog.games.map((g) => ({ ...g, kind: "game" })),
  ];

  const records = [];
  for (const item of allItems) {
    const absDir = path.join(REPO_ROOT, item.sourceDir);
    const modJsonPath = path.join(absDir, "mod.json");
    if (!fs.existsSync(modJsonPath)) {
      throw new Error(`Missing mod.json for ${item.id} at ${modJsonPath}`);
    }
    const manifest = JSON.parse(fs.readFileSync(modJsonPath, "utf8"));
    if (manifest.id !== item.id) {
      throw new Error(`mod.json id mismatch: expected ${item.id}, got ${manifest.id}`);
    }
    if (manifest.version !== item.version) {
      throw new Error(`mod.json version mismatch for ${item.id}: ${manifest.version} !== ${item.version}`);
    }

    const files = collectModFiles(absDir);
    const zipBuf = buildDeterministicZip(files);
    const sha256 = crypto.createHash("sha256").update(zipBuf).digest("hex");
    const filename = `${item.id}-${item.version}.zip`;

    if (item.id === "mpm-core" && mpmCoreLock) {
      if (zipBuf.length !== mpmCoreLock.size || sha256 !== mpmCoreLock.sha256) {
        throw new Error(
          `mpm-core package parity mismatch against catalog/mpm-core-lock.json: ` +
            `got size=${zipBuf.length} sha256=${sha256}, expected size=${mpmCoreLock.size} sha256=${mpmCoreLock.sha256}`
        );
      }
    }

    fs.writeFileSync(path.join(outDir, filename), zipBuf);

    records.push({
      id: item.id,
      kind: item.kind,
      version: item.version,
      filename,
      size: zipBuf.length,
      sha256,
      files: files.map((f) => f.name),
    });
  }

  return { catalog, records };
}

if (process.argv[1] && path.resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  const { catalog, records } = packAllMods();
  const manifestPath = path.join(REPO_ROOT, "dist", "production", "manifest.json");
  fs.writeFileSync(
    manifestPath,
    JSON.stringify(
      {
        suiteVersion: catalog.suiteVersion,
        generatedAt: new Date().toISOString(),
        packages: records,
      },
      null,
      2
    )
  );
  console.log(`Packed ${records.length} deterministic mod packages -> dist/production/packages/`);
  for (const r of records) {
    console.log(`  [${r.kind}] ${r.filename} (${r.size} bytes, sha256:${r.sha256.slice(0, 12)}…)`);
  }
}
