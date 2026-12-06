#!/usr/bin/env node
/**
 * One-command minigame scaffold generator for scaling to 100s–1,000s of games.
 * Usage: npm run new-game -- <game-id> "<中文名>" "<English Name>" [category]
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "..");

const [, , rawId, zhName, enName, category = "party"] = process.argv;
if (!rawId || !/^[a-z0-9-]+$/.test(rawId)) {
  console.error('Usage: npm run new-game -- <kebab-case-id> "<中文名>" "<English Name>" [race|survival|party]');
  process.exit(1);
}

const titleZh = zhName || rawId;
const titleEn = enName || rawId;
const snakeId = rawId.replace(/-/g, "_");
const targetDir = path.join(REPO_ROOT, "games", rawId);

if (fs.existsSync(targetDir)) {
  console.error(`Game directory already exists: ${targetDir}`);
  process.exit(1);
}
fs.mkdirSync(targetDir, { recursive: true });

fs.writeFileSync(
  path.join(targetDir, "mod.json"),
  JSON.stringify(
    {
      id: rawId,
      name: `${titleEn} (${titleZh})`,
      version: "0.0.2",
      authors: ["MachineParty Game Mods Team"],
      license: "MIT",
      entry: "main.gd",
      priority: 10,
      minLoaderApi: 2,
      gameVersions: ["v2.1.2+"],
      requires: ["mpm-core"],
      requireVersions: {
        "mpm-core": {
          minVersion: "0.2.0",
        },
      },
    },
    null,
    2
  ) + "\n"
);

fs.writeFileSync(
  path.join(targetDir, "main.gd"),
  `extends Node

const MOD_ID := "${rawId}"
const REG_RES_DIR := "res://mods_${snakeId}/"

var _loader = null
var _mod_dir: String = ""
var _slot_id: int = -1
var _packed_scene: PackedScene = null


static func _display_name() -> String:
\tif Engine.has_meta(&"mpm_core"):
\t\tvar core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
\t\tvar loc = core.get("locale", null)
\t\tif loc != null and loc.has_method("pick"):
\t\t\treturn str(loc.call("pick", "${titleEn}", "${titleZh}", "${titleZh}"))
\treturn "${titleZh}"


static func _brief_content() -> String:
\tif Engine.has_meta(&"mpm_core"):
\t\tvar core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
\t\tvar loc = core.get("locale", null)
\t\tif loc != null and loc.has_method("pick"):
\t\t\treturn str(loc.call("pick", "${titleEn} - Move with [WASD / Arrows].", "${titleZh} — 使用 [WASD / 方向键] 移动。", "${titleZh} — 使用 [WASD / 方向鍵] 移動。"))
\treturn "${titleZh} — 使用 [WASD / 方向键] 移动。"


static func _controls_data() -> Array:
\treturn [
\t\t{
\t\t\t"control_text": "MOVE [WASD / ARROWS]",
\t\t\t"controller_text": "MOVE",
\t\t\t"keyboard_icons": ["KeyboardWASD", "KeyboardArrows"],
\t\t\t"controller_icons": ["ControllerAnalog"],
\t\t},
\t]


func _mod_init(loader) -> void:
\t_loader = loader
\t_mod_dir = str(loader.dir_of(MOD_ID)) if loader != null and loader.has_method("dir_of") else ""
\t_register_into_hub(loader)


func _mod_ready(loader) -> void:
\t_loader = loader
\tif _slot_id < 0:
\t\t_register_into_hub(loader)


func _register_into_hub(loader) -> void:
\tif not Engine.has_meta(&"mpm_core"):
\t\treturn
\tvar core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
\tvar reg_fn = core.get("register_minigame", Callable())
\tif not (reg_fn is Callable) or not (reg_fn as Callable).is_valid():
\t\treturn
\tvar spec := {
\t\t"mod_id": MOD_ID,
\t\t"category": "${category}",
\t\t"tags": ["${category}", "8p", "12p"],
\t\t"min_players": 1,
\t\t"max_players": 12,
\t\t"default_rounds": 1,
\t\t"display_name": Callable(self, "_display_name"),
\t\t"brief_content": Callable(self, "_brief_content"),
\t\t"controls_data": Callable(self, "_controls_data"),
\t\t"packed_scene": _build_packed_scene(),
\t\t"admission": {
\t\t\t"mode_support": "both",
\t\t\t"min_total_players": 1,
\t\t\t"allow_local_couch": true,
\t\t},
\t}
\tvar res = (reg_fn as Callable).call(spec, loader)
\tif res is Dictionary and bool((res as Dictionary).get("ok", false)):
\t\t_slot_id = int((res as Dictionary).get("slot_id", -1))


func get_slot_id() -> int:
\treturn _slot_id


func _build_packed_scene() -> PackedScene:
\tif _packed_scene != null:
\t\treturn _packed_scene
\tvar gd = _loader.compile(_mod_dir.path_join("game.gd")) if _loader != null else null
\tif gd == null:
\t\treturn null
\tgd.take_over_path(REG_RES_DIR + "game.gd")
\tvar root := Node3D.new()
\troot.name = "${snakeId}_root"
\troot.set_script(gd)
\tvar packed := PackedScene.new()
\tif packed.pack(root) == OK:
\t\t_packed_scene = packed
\troot.free()
\treturn _packed_scene


func _exit_tree() -> void:
\tif Engine.has_meta(&"mpm_core"):
\t\tvar core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
\t\tvar unreg_fn = core.get("unregister_minigame", Callable())
\t\tif unreg_fn is Callable and (unreg_fn as Callable).is_valid():
\t\t\t(unreg_fn as Callable).call(MOD_ID, _loader)
\t_packed_scene = null
\t_loader = null
\t_slot_id = -1
`
);

fs.writeFileSync(
  path.join(targetDir, "game.gd"),
  `extends Node3D

signal host_loaded
signal minigame_loaded
signal minigame_ready
signal minigame_finished
signal player_scored(player_id: int, score: int)
signal player_scores_finalized(scores: Dictionary)

var players_loaded: Array = []
var local_actor: Node3D = null


func _ready() -> void:
\thost_loaded.emit()
\tminigame_loaded.emit()
\tminigame_ready.emit()


func setup_match(roster: Array) -> void:
\tvar local_id: int = multiplayer.get_unique_id() if multiplayer != null and multiplayer.has_multiplayer_peer() else 1
\tfor raw in roster:
\t\tvar entry: Dictionary = raw as Dictionary
\t\tvar pid: int = int(entry.get("network_id", 1))
\t\tvar actor := Node3D.new()
\t\tactor.name = "Player_%d" % pid
\t\tif pid == local_id:
\t\t\tactor.add_to_group(&"mpm_local_player")
\t\t\tactor.set_meta(&"mpm_local_player", true)
\t\t\tlocal_actor = actor
\t\tadd_child(actor)


@rpc("any_peer", "call_local")
func cleanup_rpc() -> void:
\tqueue_free()
`
);

fs.writeFileSync(
  path.join(targetDir, "smoke_test.gd"),
  `extends SceneTree

const MOD_ID := "${rawId}"

var _failed: bool = false


func _expect(cond: bool, label: String) -> void:
\tif not cond:
\t\tpush_error("FAIL: " + label)
\t\t_failed = true


func _init() -> void:
\tcall_deferred("_run")


func _run() -> void:
\tvar mod_dir: String = (get_script() as Script).resource_path
\tif mod_dir.begins_with("res://"):
\t\tmod_dir = ProjectSettings.globalize_path(mod_dir)
\tmod_dir = mod_dir.get_base_dir()
\tvar repo_root: String = mod_dir.get_base_dir().get_base_dir()
\tvar core_src: String = repo_root.path_join("core/mpm-core")
\tvar harness_dir: String = repo_root.path_join("sdk/mpm-core/harness")

\tvar MockLoader := ResourceLoader.load(harness_dir.path_join("mock_loader.gd")) as Script
\tvar MockGameEnv := ResourceLoader.load(harness_dir.path_join("mock_game_env.gd")) as Script
\t_expect(MockLoader != null and MockGameEnv != null, "mpm-core harness scripts loaded")
\tif MockLoader == null or MockGameEnv == null:
\t\tquit(1)
\t\treturn

\tMockGameEnv.setup_viewport(self, Vector2i(1280, 720))
\tvar loader = MockLoader.new(core_src)
\tloader.set_mod_dir("mpm-core", core_src, "0.2.0")
\tloader.set_mod_dir(MOD_ID, mod_dir, "0.0.2")

\tvar core_script: GDScript = loader.compile(core_src.path_join("main.gd"))
\tvar core: Node = core_script.new() as Node
\troot.add_child(core)
\tcore.call("_mod_init", loader)
\tcore.call("_mod_ready", loader)

\tvar mod_script: GDScript = loader.compile(mod_dir.path_join("main.gd"))
\tvar mod_node: Node = mod_script.new() as Node
\troot.add_child(mod_node)
\tmod_node.call("_mod_init", loader)
\tmod_node.call("_mod_ready", loader)

\tvar slot_id: int = int(mod_node.call("get_slot_id"))
\t_expect(slot_id >= 1000, "registered slot_id >= 1000")
\tmod_node.free()
\tcore.free()
\tloader.clear()
\tMockGameEnv.cleanup_uids([
\t\tharness_dir.path_join("mock_loader.gd"),
\t\tharness_dir.path_join("mock_game_env.gd"),
\t\t(get_script() as Script).resource_path,
\t])
\tquit(1 if _failed else 0)
`
);

fs.writeFileSync(path.join(targetDir, "README.md"), `# ${titleZh} (${titleEn})\n\n自定义小游戏模组 \`${rawId}\`。\n`);

const catalogPath = path.join(REPO_ROOT, "catalog", "games.json");
const catalog = JSON.parse(fs.readFileSync(catalogPath, "utf8"));
catalog.games.push({
  id: rawId,
  version: "0.0.2",
  category,
  sourceDir: `games/${rawId}`,
  minPlayers: 1,
  maxPlayers: 12,
  tags: [category, "8p", "12p"],
  name: { "zh-CN": titleZh, "zh-TW": titleZh, en: titleEn },
  summary: { "zh-CN": `${titleZh} 自定义小游戏。`, "zh-TW": `${titleZh} 自訂小遊戲。`, en: `${titleEn} custom minigame.` },
  controls: { "zh-CN": "WASD / 方向键移动", "zh-TW": "WASD / 方向鍵移動", en: "WASD / Arrows to move" },
});
fs.writeFileSync(catalogPath, JSON.stringify(catalog, null, 2) + "\n");

console.log(`Created new game scaffold at games/${rawId}/ and registered in catalog/games.json`);
