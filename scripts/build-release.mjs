#!/usr/bin/env node
/**
 * Dual-track release builder for MachineParty Game Mods:
 *   1. Portable / Easy Package (dist/installer/MachineParty-Game-Mods-Portable-v<ver>/):
 *      - Standalone desktop .exe + bundled payload/ (core/ + games/) ready to double-click.
 *   2. Production Windows Setup Installer (dist/production/MachineParty-Game-Mods-Setup-v<ver>.exe):
 *      - Native Windows NSIS installer wizard with shortcuts, uninstaller, custom icon, and bundled payload.
 *   3. Individual Deterministic Mod Packages (dist/production/packages/*.zip + manifest.json):
 *      - Ready for future CDN / online incremental updates across 100s–1,000s of games.
 */
import { execFileSync, execSync } from "node:child_process";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { isSkippedModEntry, packAllMods, REPO_ROOT } from "./pack-mods.mjs";

function copyDirClean(src, dst) {
  fs.mkdirSync(dst, { recursive: true });
  for (const name of fs.readdirSync(src)) {
    if (isSkippedModEntry(name)) continue;
    const from = path.join(src, name);
    const to = path.join(dst, name);
    if (fs.statSync(from).isDirectory()) copyDirClean(from, to);
    else fs.copyFileSync(from, to);
  }
}

function findMakensis() {
  const candidates = [
    process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, "tauri", "NSIS", "makensis.exe"),
    "C:\\Program Files (x86)\\NSIS\\makensis.exe",
    "C:\\Program Files\\NSIS\\makensis.exe",
  ].filter(Boolean);
  for (const c of candidates) {
    if (fs.existsSync(c)) return c;
  }
  return null;
}

function buildPortable(catalog) {
  const skipRust = process.argv.includes("--skip-rust");
  const tauriManifest = path.join(REPO_ROOT, "apps", "desktop", "src-tauri", "Cargo.toml");
  const exePath = path.join(
    REPO_ROOT,
    "apps",
    "desktop",
    "src-tauri",
    "target",
    "release",
    process.platform === "win32" ? "machine-party-game-mods.exe" : "machine-party-game-mods"
  );

  if (!skipRust) {
    console.log("\n[Desktop App] Building release binary via Cargo...");
    execSync(`cargo build --release --manifest-path "${tauriManifest}"`, { stdio: "inherit" });
  }

  const portableRoot = path.join(
    REPO_ROOT,
    "dist",
    "installer",
    `MachineParty-Game-Mods-Portable-v${catalog.suiteVersion}`
  );
  fs.rmSync(portableRoot, { recursive: true, force: true });
  fs.mkdirSync(portableRoot, { recursive: true });

  if (!fs.existsSync(exePath)) {
    throw new Error(`Expected release binary at ${exePath}`);
  }
  fs.copyFileSync(exePath, path.join(portableRoot, path.basename(exePath)));

  for (const item of [...catalog.coreModules, ...catalog.games]) {
    copyDirClean(
      path.join(REPO_ROOT, item.sourceDir),
      path.join(portableRoot, "payload", item.sourceDir)
    );
  }

  fs.writeFileSync(
    path.join(portableRoot, "使用说明-README.txt"),
    [
      `MachineParty Game Mods · 机械狂欢游戏模组中心 v${catalog.suiteVersion}`,
      "============================================================",
      "1. 请确保 Steam 版《Machine Party》已完全关闭。",
      "2. 双击运行 machine-party-game-mods.exe。",
      "3. 确认自动识别到的游戏目录（默认支持 16 人联机，按实际人数自动适配 2–16 人）。",
      "4. 点击【一键安装模组包】，完成后直接通过 Steam 启动游戏即可！",
      "5. 如需恢复原版，点击【一键还原纯净版】即可无损还原。",
      "",
    ].join("\r\n"),
    "utf8"
  );

  console.log(`[Portable Package] Staged -> ${portableRoot}`);
  return portableRoot;
}

function buildWindowsSetupExe(catalog, portableRoot) {
  const makensis = findMakensis();
  if (!makensis) {
    throw new Error("NSIS makensis.exe not found; cannot build Windows Setup .exe");
  }
  const prodDir = path.join(REPO_ROOT, "dist", "production");
  fs.mkdirSync(prodDir, { recursive: true });

  const outExe = path.join(prodDir, `MachineParty-Game-Mods-Setup-v${catalog.suiteVersion}.exe`);
  const nsiScript = path.join(REPO_ROOT, "scripts", "installer.nsi");
  const iconFile = path.join(REPO_ROOT, "apps", "desktop", "src-tauri", "icons", "icon.ico");

  console.log(`\n[Windows Setup Installer] Building ${path.basename(outExe)} via NSIS...`);
  execFileSync(
    makensis,
    [
      "/INPUTCHARSET",
      "UTF8",
      `/DPRODUCT_VERSION=${catalog.suiteVersion}`,
      `/DSTAGE_DIR=${portableRoot}`,
      `/DOUT_FILE=${outExe}`,
      `/DICON_FILE=${iconFile}`,
      nsiScript,
    ],
    { stdio: "inherit" }
  );

  const buf = fs.readFileSync(outExe);
  const sha = crypto.createHash("sha256").update(buf).digest("hex");
  console.log(`[Windows Setup Installer] Built -> ${outExe} (${buf.length} bytes, sha256:${sha.slice(0, 16)}…)`);
  return { filename: path.basename(outExe), size: buf.length, sha256: sha };
}

const { catalog, records } = packAllMods();
const portableRoot = buildPortable(catalog);
const installerMeta = buildWindowsSetupExe(catalog, portableRoot);

const prodDir = path.join(REPO_ROOT, "dist", "production");
fs.writeFileSync(
  path.join(prodDir, "manifest.json"),
  JSON.stringify(
    {
      suiteVersion: catalog.suiteVersion,
      defaultMaxPlayers: catalog.defaultMaxPlayers,
      windowsInstaller: installerMeta,
      packages: records,
    },
    null,
    2
  )
);

// Also export mpm-compatible catalog entries so our games can be directly submitted
// to JamesGZM/machine-party-mod-manager or any MPML-compatible catalog!
const mpmExport = catalog.games.map((g, idx) => {
  const pkg = records.find((r) => r.id === g.id);
  return {
    id: g.id,
    category: "game",
    order: 100 + idx,
    version: `v${g.version}`,
    supportedGameVersions: catalog.supportedGameVersions,
    dependencies: ["mpm-core"],
    package: pkg
      ? { filename: pkg.filename, size: pkg.size, sha256: pkg.sha256, mirrorApproved: true }
      : {},
    adapter: {
      kind: "loader-files",
      platforms: ["windows"],
      target: "pckDir",
      touches: ["mods"],
      exclusive: "loader",
      autoLoader: true,
      requiredFiles: pkg ? pkg.files : [],
      upstreamUninstall: false,
    },
    name: g.name,
    summary: g.summary,
    detail: g.summary,
    aliases: g.tags,
  };
});
fs.writeFileSync(path.join(prodDir, "mpm-catalog-export.json"), JSON.stringify(mpmExport, null, 2));

console.log("\nRelease build complete!");
