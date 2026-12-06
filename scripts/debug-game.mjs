#!/usr/bin/env node
import { spawn, spawnSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import process from "node:process";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, "..");
const CATALOG_PATH = path.join(ROOT, "catalog", "games.json");
const DEFAULT_GAME_ID = "rail-eist";

function loadCatalog() {
  const raw = fs.readFileSync(CATALOG_PATH, "utf8");
  return JSON.parse(raw);
}

function printUsage(catalog) {
  const gameList = (catalog.games ?? [])
    .map((g) => `  - ${g.id} (${g.name?.["zh-CN"] ?? g.name?.en ?? g.id})`)
    .join("\n");
  console.log(`Usage: npm run debug:game -- [game-id] [options]

Options:
  --players=<1..12>       Simulated player count (default: 8)
  --resolution=<WxH>      Window resolution, e.g. 1280x720 (default: 1280x720)
  --godot=<path>          Path to Godot 4.5+ binary (or set GODOT_BIN)
  --pck=<path>            Path to Machine Party.pck (or set MP_PCK_PATH)
  --screenshot=<path>     Capture a screenshot after launch and exit cleanly
  --smoke                 Run headless smoke check and exit with status 0/1
  --smoke-seconds=<sec>   Duration to tick stage before smoke assertion (default: 1.0)
  --list                  List games defined in catalog/games.json
  -h, --help              Show this help message

Hotkeys inside the Debug window:
  F5   Restart round
  F6   Toggle 8P / 12P roster
  F8   Toggle mouse capture / visible
  F12  Save PNG screenshot to dist/debug-screenshots/

Available games (default: ${DEFAULT_GAME_ID}):
${gameList}
`);
}

function parseArgs(argv) {
  const opts = {
    gameId: null,
    players: 8,
    resolution: "1280x720",
    godot: null,
    pck: null,
    screenshot: null,
    smoke: false,
    smokeSeconds: 1.0,
    list: false,
    help: false,
  };

  for (const arg of argv) {
    if (arg === "--" || arg === "'--'") {
      continue;
    } else if (arg === "--list") {
      opts.list = true;
    } else if (arg === "-h" || arg === "--help") {
      opts.help = true;
    } else if (arg === "--smoke") {
      opts.smoke = true;
    } else if (arg.startsWith("--players=")) {
      opts.players = Number.parseInt(arg.slice("--players=".length), 10);
    } else if (arg.startsWith("--resolution=")) {
      opts.resolution = arg.slice("--resolution=".length);
    } else if (arg.startsWith("--godot=")) {
      opts.godot = arg.slice("--godot=".length);
    } else if (arg.startsWith("--pck=")) {
      opts.pck = arg.slice("--pck=".length);
    } else if (arg.startsWith("--screenshot=")) {
      opts.screenshot = arg.slice("--screenshot=".length);
    } else if (arg.startsWith("--smoke-seconds=")) {
      opts.smokeSeconds = Number.parseFloat(
        arg.slice("--smoke-seconds=".length)
      );
    } else if (arg.startsWith("-")) {
      throw new Error(`Unknown option: ${arg}`);
    } else if (opts.gameId === null) {
      opts.gameId = arg;
    } else {
      throw new Error(`Unexpected extra argument: ${arg}`);
    }
  }

  // Fallback for PowerShell invocations where unquoted `--` is stripped before reaching npm.
  if (argv.length === 0 || !argv.some((a) => a.startsWith("--"))) {
    if (process.env.npm_config_list === "true") opts.list = true;
    if (process.env.npm_config_smoke === "true") opts.smoke = true;
    if (process.env.npm_config_players)
      opts.players = Number.parseInt(process.env.npm_config_players, 10);
    if (process.env.npm_config_resolution)
      opts.resolution = process.env.npm_config_resolution;
    if (process.env.npm_config_godot) opts.godot = process.env.npm_config_godot;
    if (process.env.npm_config_pck) opts.pck = process.env.npm_config_pck;
    if (process.env.npm_config_screenshot)
      opts.screenshot = process.env.npm_config_screenshot;
    if (process.env.npm_config_smoke_seconds) {
      opts.smokeSeconds = Number.parseFloat(
        process.env.npm_config_smoke_seconds
      );
    }
  }

  if (!opts.gameId) {
    opts.gameId = DEFAULT_GAME_ID;
  }
  if (!Number.isFinite(opts.players) || opts.players < 1 || opts.players > 12) {
    throw new Error(
      `--players must be an integer between 1 and 12 (got ${opts.players})`
    );
  }
  if (!/^\d+x\d+$/.test(opts.resolution)) {
    throw new Error(
      `--resolution must match <width>x<height> (got ${opts.resolution})`
    );
  }
  if (!Number.isFinite(opts.smokeSeconds) || opts.smokeSeconds < 0.1) {
    throw new Error(
      `--smoke-seconds must be >= 0.1 (got ${opts.smokeSeconds})`
    );
  }
  return opts;
}

function resolveGodotBin(explicitPath) {
  const candidates = [
    explicitPath,
    process.env.GODOT_BIN,
    path.resolve(
      ROOT,
      ".agent",
      "mod-dev",
      "tools",
      "godot",
      "Godot_v4.5.2-stable_win64_console.exe"
    ),
  ].filter(Boolean);

  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) {
      return path.resolve(candidate);
    }
  }

  const probeCmd = process.platform === "win32" ? "where.exe" : "which";
  const probe = spawnSync(probeCmd, ["godot"], { encoding: "utf8" });
  if (probe.status === 0 && probe.stdout) {
    const first = probe.stdout
      .split(/\r?\n/)
      .map((line) => line.trim())
      .find(Boolean);
    if (first && fs.existsSync(first)) {
      return first;
    }
  }

  throw new Error(
    "Could not locate Godot 4.5 binary. Pass --godot=<path> or set GODOT_BIN."
  );
}

function resolvePckPath(explicitPath) {
  const candidates = [];
  if (explicitPath) candidates.push(explicitPath);
  if (process.env.MP_PCK_PATH) candidates.push(process.env.MP_PCK_PATH);

  const drives = ["E", "C", "D", "F", "G", "H"];
  const suffixes = [
    path.join(
      "Program Files (x86)",
      "Steam",
      "steamapps",
      "common",
      "party project",
      "Machine Party_Windows",
      "Machine Party.pck"
    ),
    path.join(
      "Program Files",
      "Steam",
      "steamapps",
      "common",
      "party project",
      "Machine Party_Windows",
      "Machine Party.pck"
    ),
    path.join(
      "SteamLibrary",
      "steamapps",
      "common",
      "party project",
      "Machine Party_Windows",
      "Machine Party.pck"
    ),
    path.join(
      "Steam",
      "steamapps",
      "common",
      "party project",
      "Machine Party_Windows",
      "Machine Party.pck"
    ),
    path.join(
      "Games",
      "Steam",
      "steamapps",
      "common",
      "party project",
      "Machine Party_Windows",
      "Machine Party.pck"
    ),
  ];
  for (const drive of drives) {
    for (const suffix of suffixes) {
      candidates.push(`${drive}:\\${suffix}`);
    }
  }

  for (const candidate of candidates) {
    if (candidate && fs.existsSync(candidate)) {
      return path.resolve(candidate);
    }
  }

  throw new Error(
    "Could not locate official Machine Party.pck. Pass --pck=<path> or set MP_PCK_PATH."
  );
}

function buildDebugHostGd() {
  return `extends Node

const HATS := [
	"tophat",
	"traffic_cone",
	"rubiks_cube",
	"maska_helmet",
	"beer_hat",
	"cap_blade",
	"drill_sgt_hat",
	"hard_hat",
]
const GLASSES := ["", "sunglasses", "reading_glasses"]
const COLORS := ["red", "blue", "green", "yellow", "purple"]

var _game_id: String = ""
var _game_gd_path: String = ""
var _pck_path: String = ""
var _player_count: int = 8
var _smoke: bool = false
var _smoke_seconds: float = 1.0
var _screenshot_out: String = ""
var _screenshot_dir: String = ""

var _stage_script: GDScript = null
var _stage: Node = null
var _hud_label: Label = null
var _elapsed: float = 0.0
var _finishing: bool = false


func _ready() -> void:
	_game_id = OS.get_environment("MPGM_DEBUG_GAME_ID")
	_game_gd_path = OS.get_environment("MPGM_DEBUG_GAME_GD")
	_pck_path = OS.get_environment("MPGM_DEBUG_PCK_PATH")
	_player_count = clampi(int(OS.get_environment("MPGM_DEBUG_PLAYERS")), 1, 12)
	_smoke = OS.get_environment("MPGM_DEBUG_SMOKE") == "1"
	_smoke_seconds = maxf(0.1, float(OS.get_environment("MPGM_DEBUG_SMOKE_SECONDS")))
	_screenshot_out = OS.get_environment("MPGM_DEBUG_SCREENSHOT")
	_screenshot_dir = OS.get_environment("MPGM_DEBUG_SCREENSHOT_DIR")

	if _pck_path.is_empty() or not FileAccess.file_exists(_pck_path):
		push_error("[MPGM][DebugHost] Official Machine Party.pck not found: %s" % _pck_path)
		_cleanup_and_quit(1)
		return

	if not ProjectSettings.load_resource_pack(_pck_path, false):
		push_error("[MPGM][DebugHost] Failed to mount official PCK: %s" % _pck_path)
		_cleanup_and_quit(1)
		return

	var src := FileAccess.get_file_as_string(_game_gd_path)
	if src.is_empty():
		push_error("[MPGM][DebugHost] Could not read game stage script: %s" % _game_gd_path)
		_cleanup_and_quit(1)
		return

	_stage_script = GDScript.new()
	_stage_script.source_code = src
	var err := _stage_script.reload()
	if err != OK:
		push_error("[MPGM][DebugHost] Failed to compile %s (err=%d)" % [_game_gd_path, err])
		_cleanup_and_quit(1)
		return

	_build_debug_overlay()
	_spawn_stage()


func _build_debug_overlay() -> void:
	var layer := CanvasLayer.new()
	layer.name = "DebugOverlay"
	layer.layer = 100
	if not _screenshot_out.is_empty():
		layer.visible = false
	add_child(layer)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	panel.offset_left = 14
	panel.offset_bottom = -14
	panel.offset_top = -54
	panel.offset_right = 760
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.08, 0.14, 0.84)
	style.border_color = Color(0.22, 0.74, 0.97, 0.75)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", style)
	layer.add_child(panel)

	_hud_label = Label.new()
	_hud_label.add_theme_color_override("font_color", Color("#e2f1ff"))
	_hud_label.add_theme_font_size_override("font_size", 13)
	panel.add_child(_hud_label)


func _build_mock_roster(count: int) -> Array:
	var roster: Array = []
	for i in range(count):
		var nid := i + 1
		var hat: String = str(HATS[i % HATS.size()])
		var glasses: String = str(GLASSES[i % GLASSES.size()])
		var color: String = str(COLORS[i % COLORS.size()])
		roster.append({
			"id": nid,
			"network_id": nid,
			"nickname": "DebugP%d" % nid,
			"customization": [hat, glasses, color],
		})
	return roster


func _spawn_stage() -> void:
	if is_instance_valid(_stage):
		remove_child(_stage)
		_stage.queue_free()
		_stage = null

	_stage = _stage_script.new()
	_stage.name = "Stage"
	if _stage.has_signal("round_finished"):
		_stage.round_finished.connect(_on_round_finished)
	add_child(_stage)
	_stage.start_round(_build_mock_roster(_player_count))
	_elapsed = 0.0
	_update_overlay_text()
	print("[MPGM][DebugHost] Started '%s' with %d players (%d GLB rigs verified)" % [
		_game_id,
		_player_count,
		_count_verified_rigs(),
	])


func _get_stage_actor_dict() -> Dictionary:
	if not is_instance_valid(_stage):
		return {}
	var actors = _stage.get("_actors")
	if actors is Dictionary and not (actors as Dictionary).is_empty():
		return actors as Dictionary
	var riders = _stage.get("_riders")
	if riders is Dictionary and not (riders as Dictionary).is_empty():
		return riders as Dictionary
	return {}


func _count_verified_rigs() -> int:
	var actors := _get_stage_actor_dict()
	if actors.is_empty():
		return 0
	var rigs := 0
	for nid in actors:
		var entry = actors[nid]
		var actor: Node = null
		if entry is Node:
			actor = entry as Node
		elif entry is Dictionary and (entry as Dictionary).get("body") is Node:
			actor = (entry as Dictionary).get("body") as Node
		if actor == null:
			continue
		if (
			actor.get_node_or_null("Visual/OfficialCharacterRig/Armature/Skeleton3D/character mesh") != null
			or actor.get_node_or_null("VisualPivot/OfficialCharacterRig/Armature/Skeleton3D/character mesh") != null
		):
			rigs += 1
	return rigs


func _update_overlay_text() -> void:
	if _hud_label == null:
		return
	var rigs := _count_verified_rigs()
	_hud_label.text = "[DEBUG] %s | %dP | GLB Rigs: %d/%d | FPS: %d | F5 Restart  F6 8P/12P  F8 Mouse  F12 Shot" % [
		_game_id,
		_player_count,
		rigs,
		_player_count,
		Engine.get_frames_per_second(),
	]


func _process(delta: float) -> void:
	_elapsed += delta
	_update_overlay_text()

	if _finishing:
		return

	if not _screenshot_out.is_empty() and _elapsed >= 4.0:
		_finishing = true
		call_deferred("_capture_and_finish", _screenshot_out, true)
		return

	if _smoke and _elapsed >= _smoke_seconds:
		_finishing = true
		_verify_smoke_and_quit()


func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	if key.keycode == KEY_F5:
		_spawn_stage()
	elif key.keycode == KEY_F6:
		_player_count = 12 if _player_count != 12 else 8
		_spawn_stage()
	elif key.keycode == KEY_F8:
		var next_mode := Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
		Input.mouse_mode = next_mode
	elif key.keycode == KEY_F12:
		var shot_path := _screenshot_dir.path_join("%s_%d.png" % [_game_id, Time.get_unix_time_from_system()])
		_capture_and_finish(shot_path, false)


func _capture_and_finish(out_path: String, exit_after: bool) -> void:
	var rigs := _count_verified_rigs()
	if rigs != _player_count:
		push_error("[MPGM][DebugHost] Rig check failed before screenshot: %d/%d" % [rigs, _player_count])
		if exit_after:
			_cleanup_and_quit(2)
			return

	DirAccess.make_dir_recursive_absolute(out_path.get_base_dir())
	var img := get_viewport().get_texture().get_image()
	if img == null:
		push_error("[MPGM][DebugHost] Failed to grab viewport image")
		if exit_after:
			_cleanup_and_quit(3)
		return
	var save_err := img.save_png(out_path)
	if save_err != OK:
		push_error("[MPGM][DebugHost] Failed to save screenshot %s (err=%d)" % [out_path, save_err])
		if exit_after:
			_cleanup_and_quit(4)
		return
	print("DEBUG_SCREENSHOT_SAVED:%s:rigs=%d/%d" % [out_path, rigs, _player_count])
	if exit_after:
		_cleanup_and_quit(0)


func _verify_smoke_and_quit() -> void:
	var actors := _get_stage_actor_dict()
	if actors.size() != _player_count:
		push_error("[MPGM][DebugHost] Smoke failed: expected %d actors, got %d" % [_player_count, actors.size()])
		_cleanup_and_quit(2)
		return
	var rigs := _count_verified_rigs()
	if rigs != _player_count:
		push_error("[MPGM][DebugHost] Smoke failed: expected %d official GLB rigs, got %d" % [_player_count, rigs])
		_cleanup_and_quit(3)
		return
	print("DEBUG_SMOKE_PASSED:%s:players=%d:rigs=%d" % [_game_id, _player_count, rigs])
	_cleanup_and_quit(0)


func _on_round_finished(scores: Dictionary) -> void:
	print("[MPGM][DebugHost] round_finished emitted with %d scores" % scores.size())


func _cleanup_and_quit(code: int) -> void:
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if is_instance_valid(_stage):
		remove_child(_stage)
		_stage.queue_free()
		_stage = null
	_stage_script = null
	get_tree().quit(code)
`;
}

function buildDebugProjectFiles(tempDir) {
  const projectGodot = `[application]
config/name="MachineParty Debug Host"
run/main_scene="res://debug_scene.tscn"
config/features=PackedStringArray("4.5")
`;
  const debugScene = `[gd_scene load_steps=2 format=3]

[ext_resource type="Script" path="res://debug_host.gd" id="1_debug"]

[node name="DebugHost" type="Node"]
script = ExtResource("1_debug")
`;
  fs.writeFileSync(path.join(tempDir, "project.godot"), projectGodot, "utf8");
  fs.writeFileSync(path.join(tempDir, "debug_scene.tscn"), debugScene, "utf8");
  fs.writeFileSync(
    path.join(tempDir, "debug_host.gd"),
    buildDebugHostGd(),
    "utf8"
  );
}

async function main() {
  const catalog = loadCatalog();
  const opts = parseArgs(process.argv.slice(2));

  if (opts.help) {
    printUsage(catalog);
    return;
  }

  if (opts.list) {
    for (const game of catalog.games ?? []) {
      console.log(
        `${game.id}\t${game.version}\t${
          game.name?.["zh-CN"] ?? game.name?.en ?? game.id
        }`
      );
    }
    return;
  }

  const gameMeta = (catalog.games ?? []).find((g) => g.id === opts.gameId);
  if (!gameMeta) {
    const valid = (catalog.games ?? []).map((g) => g.id).join(", ");
    throw new Error(
      `Unknown game '${opts.gameId}'. Available games in catalog/games.json: ${valid}`
    );
  }

  const gameGdPath = path.join(ROOT, "games", opts.gameId, "game.gd");
  if (!fs.existsSync(gameGdPath)) {
    throw new Error(`Missing game stage script: ${gameGdPath}`);
  }

  const godotBin = resolveGodotBin(opts.godot);
  const pckPath = resolvePckPath(opts.pck);
  const screenshotDir = path.join(ROOT, "dist", "debug-screenshots");
  const screenshotOut = opts.screenshot ? path.resolve(opts.screenshot) : "";

  const tempDir = fs.mkdtempSync(path.join(os.tmpdir(), "mpgm-debug-host-"));
  buildDebugProjectFiles(tempDir);

  const godotArgs = ["--path", tempDir];
  if (opts.smoke) {
    godotArgs.push("--headless");
  } else {
    godotArgs.push("--resolution", opts.resolution);
  }

  const env = {
    ...process.env,
    MP_PCK_PATH: pckPath,
    MPGM_DEBUG_GAME_ID: opts.gameId,
    MPGM_DEBUG_GAME_GD: gameGdPath.replace(/\\/g, "/"),
    MPGM_DEBUG_PCK_PATH: pckPath.replace(/\\/g, "/"),
    MPGM_DEBUG_PLAYERS: String(opts.players),
    MPGM_DEBUG_SMOKE: opts.smoke ? "1" : "0",
    MPGM_DEBUG_SMOKE_SECONDS: String(opts.smokeSeconds),
    MPGM_DEBUG_SCREENSHOT: screenshotOut
      ? screenshotOut.replace(/\\/g, "/")
      : "",
    MPGM_DEBUG_SCREENSHOT_DIR: screenshotDir.replace(/\\/g, "/"),
  };

  console.log(
    `[debug-game] game=${opts.gameId} players=${opts.players} mode=${
      opts.smoke ? "headless-smoke" : "windowed"
    }`
  );
  console.log(`[debug-game] godot=${godotBin}`);
  console.log(`[debug-game] pck=${pckPath}`);

  const child = spawn(godotBin, godotArgs, {
    env,
    stdio: "inherit",
  });

  const cleanup = () => {
    try {
      fs.rmSync(tempDir, { recursive: true, force: true });
    } catch {
      // Ignore cleanup errors on exit.
    }
  };

  process.on("SIGINT", () => {
    child.kill("SIGINT");
  });

  const timeoutMs =
    opts.smoke || Boolean(opts.screenshot)
      ? Math.max(25000, Math.round((opts.smokeSeconds + 20) * 1000))
      : 0;

  const code = await new Promise((resolve) => {
    let timer = null;
    if (timeoutMs > 0) {
      timer = setTimeout(() => {
        console.error(
          `[debug-game] Timed out after ${timeoutMs}ms waiting for Godot to exit.`
        );
        child.kill("SIGKILL");
        resolve(124);
      }, timeoutMs);
    }
    child.on("close", (exitCode) => {
      if (timer) clearTimeout(timer);
      resolve(exitCode ?? 1);
    });
    child.on("error", (err) => {
      if (timer) clearTimeout(timer);
      console.error(`[debug-game] Failed to start Godot: ${err.message}`);
      resolve(1);
    });
  });

  cleanup();
  process.exitCode = code;
}

main().catch((err) => {
  console.error(`[debug-game] ${err.message}`);
  process.exitCode = 1;
});
