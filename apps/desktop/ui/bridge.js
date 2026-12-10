// Sole module that touches window.__TAURI__. Includes a browser-preview mock fallback.

const hasTauri = () => Boolean(window.__TAURI__?.core?.invoke);

const invoke = (cmd, args = {}) => window.__TAURI__.core.invoke(cmd, args);

let mockInstalled = false;
let mockMaxPlayers = 12;
let mockDisabled = [];

export async function getCatalog() {
  if (hasTauri()) return invoke("get_catalog");
  const resp = await fetch("../../../catalog/games.json");
  return resp.json();
}

export async function detectGames() {
  if (hasTauri()) return invoke("detect_games");
  return ["C:\\Program Files (x86)\\Steam\\steamapps\\common\\Machine Party"];
}

export async function pickGameFolder() {
  if (hasTauri()) return invoke("pick_game_folder");
  return "C:\\Program Files (x86)\\Steam\\steamapps\\common\\Machine Party";
}

export async function inspectGame(gameRoot) {
  if (hasTauri()) return invoke("inspect_game", { gameRoot });
  return {
    validGame: Boolean(gameRoot),
    gameRoot,
    pckDir: gameRoot,
    gameRunning: false,
    installed: mockInstalled,
    loaderInstalled: mockInstalled,
    suiteVersion: mockInstalled ? "0.0.2" : null,
    maxPlayers: mockMaxPlayers,
    installedMods: mockInstalled
      ? ["mpm-core", "mpgm-multiplayer", "mpgm-bots", "rail-eist"]
      : [],
    disabledMods: [...mockDisabled],
    pckIntegrity: "cleanVanilla",
    otherModsDetected: false,
    detectedConflicts: [],
    needsSteamRepair: false,
    repairReason: null,
  };
}

export async function installGameSuite(gameRoot, maxPlayers, disabledIds) {
  if (hasTauri()) {
    return invoke("install_game_suite", { gameRoot, maxPlayers, disabledIds });
  }
  mockInstalled = true;
  mockMaxPlayers = maxPlayers;
  mockDisabled = [...disabledIds];
  return inspectGame(gameRoot);
}

export async function restoreGameVanilla(gameRoot) {
  if (hasTauri()) return invoke("restore_game_vanilla", { gameRoot });
  mockInstalled = false;
  mockDisabled = [];
  return inspectGame(gameRoot);
}

export async function setRoomCapacity(gameRoot, maxPlayers) {
  if (hasTauri()) return invoke("set_room_capacity", { gameRoot, maxPlayers });
  mockMaxPlayers = maxPlayers;
  return inspectGame(gameRoot);
}

export async function toggleModEnabled(gameRoot, modId, enabled) {
  if (hasTauri())
    return invoke("toggle_mod_enabled", { gameRoot, modId, enabled });
  if (enabled) mockDisabled = mockDisabled.filter((id) => id !== modId);
  else if (!mockDisabled.includes(modId)) mockDisabled.push(modId);
  return inspectGame(gameRoot);
}

export async function launchGame(gameRoot) {
  if (hasTauri()) return invoke("launch_game", { gameRoot });
  return null;
}

export async function closeGame(gameRoot) {
  if (hasTauri()) return invoke("close_game", { gameRoot });
  return inspectGame(gameRoot);
}

export async function repairGameViaSteam(gameRoot) {
  if (hasTauri()) return invoke("repair_game_via_steam", { gameRoot });
  return {
    status: await inspectGame(gameRoot),
    removedItems: [],
    restoredFromBackup: false,
    steamLaunched: false,
  };
}

export async function pickModZip() {
  if (hasTauri()) return invoke("pick_mod_zip");
  return null;
}

export async function importExternalMod(gameRoot, sourcePath) {
  if (hasTauri())
    return invoke("import_external_mod", { gameRoot, sourcePath });
  return inspectGame(gameRoot);
}

export async function removeExternalMod(gameRoot, modId) {
  if (hasTauri()) return invoke("remove_external_mod", { gameRoot, modId });
  return inspectGame(gameRoot);
}

export async function openAuthorUrl() {
  if (hasTauri()) return invoke("open_author_url");
  window.open(
    "https://github.com/1140691970/MachineParty-Game-Mods",
    "_blank",
    "noopener,noreferrer"
  );
  return null;
}

export async function openExternalUrl(url) {
  if (!url) return null;
  if (hasTauri()) return invoke("open_external_url", { url });
  window.open(url, "_blank", "noopener,noreferrer");
  return null;
}

export async function onInstallProgress(handler) {
  const listen = window.__TAURI__?.event?.listen;
  if (typeof listen !== "function") {
    return () => {};
  }
  try {
    return await listen("install-progress", (event) => {
      if (event?.payload) handler(event.payload);
    });
  } catch {
    return () => {};
  }
}
