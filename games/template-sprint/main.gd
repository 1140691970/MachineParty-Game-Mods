extends Node

## Template Minigame 1: Sprint Template (极速冲刺模板)
## Built on canonical MPM Core v0.2.0 (`register_minigame`, Hub v3).

const MOD_ID := "template-sprint"
const REG_RES_DIR := "res://mods_template_sprint/"
const DEFAULT_ROUNDS := 1

var _loader = null
var _mod_dir: String = ""
var _slot_id: int = -1
var _packed_scene: PackedScene = null
var _icon_texture: Texture2D = null


static func _pick_loc(cn: String, tw: String, en: String) -> String:
	var low: String = TranslationServer.get_locale().to_lower()
	if low == "zht" or low.contains("tw") or low.contains("hk") or low.contains("hant") or low.contains("mo"):
		return tw
	if low.begins_with("zh") or low == "zhs":
		return cn
	return en


static func _display_name() -> String:
	return _pick_loc("极速冲刺（模板）", "極速衝刺（範本）", "SPRINT TEMPLATE")


static func _brief_content() -> String:
	return _pick_loc(
		"极简模板小游戏：使用 [WASD / 方向键] 向前冲刺，率先冲过终点线获得高分！支持 2–16 人与内置人机。",
		"極簡範本小遊戲：使用 [WASD / 方向鍵] 向前衝刺，率先衝過終點線獲得高分！支援 2–16 人與內建機器人。",
		"Minimal template minigame: Move with [WASD / Arrows] to reach the finish line first! Scales for 2-16 players and bots."
	)


static func _controls_data() -> Array:
	return [
		{
			"control_text": _pick_loc("移动冲刺 [WASD / 方向键]", "移動衝刺 [WASD / 方向鍵]", "SPRINT [WASD / ARROWS]"),
			"controller_text": "MOVE",
			"keyboard_icons": ["KeyboardWASD", "KeyboardArrows"],
			"controller_icons": ["ControllerAnalog"],
		},
	]


func _build_icon() -> Texture2D:
	if _icon_texture != null:
		return _icon_texture
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color("#101a2b"))
	for y in range(64):
		for x in range(64):
			if x < 3 or x > 60 or y < 3 or y > 60:
				img.set_pixel(x, y, Color("#00E5FF"))
			elif y >= 14 and y <= 22 and ((x / 8) % 2 == 0):
				img.set_pixel(x, y, Color("#FFFFFF"))
			elif abs(x - 32) <= (60 - y) / 3 and y >= 28 and y <= 52:
				img.set_pixel(x, y, Color("#FFAB00"))
	_icon_texture = ImageTexture.create_from_image(img)
	return _icon_texture


func _build_packed_scene() -> PackedScene:
	if _packed_scene != null:
		return _packed_scene
	if _loader == null or _mod_dir.is_empty():
		return null
	var official_script: GDScript = _loader.compile(_mod_dir.path_join("official_minigame.gd"))
	var game_script: GDScript = _loader.compile(_mod_dir.path_join("game.gd"))
	if official_script == null or game_script == null:
		return null
	game_script.take_over_path(REG_RES_DIR + "game.gd")

	var root: Node = official_script.new()
	root.name = "TemplateSprint"
	var stage: Node3D = game_script.new()
	stage.name = "Stage"
	root.add_child(stage)
	stage.owner = root

	var packed := PackedScene.new()
	var err: int = packed.pack(root)
	root.free()
	if err != OK:
		return null
	_packed_scene = packed
	return _packed_scene


func _mod_init(loader) -> void:
	_loader = loader
	_mod_dir = str(loader.dir_of(MOD_ID)) if loader.has_method("dir_of") else ""
	_register_into_hub(loader)


func _mod_ready(loader) -> void:
	_loader = loader
	if _slot_id <= 0:
		_register_into_hub(loader)


func _register_into_hub(loader) -> void:
	if not Engine.has_meta(&"mpm_core"):
		return
	var core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
	var spec := {
		"mod_id": MOD_ID,
		"category": "race",
		"tags": ["template", "race", "8p", "12p"],
		"min_players": 1,
		"max_players": 16,
		"default_rounds": DEFAULT_ROUNDS,
		"display_name": Callable(self, "_display_name"),
		"brief_content": Callable(self, "_brief_content"),
		"controls_data": Callable(self, "_controls_data"),
		"icon_texture": _build_icon(),
		"packed_scene": _build_packed_scene(),
		"admission": {
			"mode_support": "both",
			"min_total_players": 1,
			"allow_local_couch": true,
		},
	}
	var reg_fn = core.get("register_minigame", Callable())
	var res = null
	if reg_fn is Callable and (reg_fn as Callable).is_valid():
		res = (reg_fn as Callable).call(spec, loader)
	else:
		var sdk = core.get("minigame_sdk", null)
		if sdk != null and sdk.has_method("register_minigame"):
			res = sdk.register_minigame(spec, loader)
	if res is Dictionary and bool((res as Dictionary).get("ok", false)):
		_slot_id = int((res as Dictionary).get("slot_id", -1))
		if loader != null and loader.has_method("note"):
			loader.note("%s: registered on slot %d" % [MOD_ID, _slot_id])


func _exit_tree() -> void:
	if Engine.has_meta(&"mpm_core"):
		var core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
		var unreg_fn = core.get("unregister_minigame", Callable())
		if unreg_fn is Callable and (unreg_fn as Callable).is_valid():
			(unreg_fn as Callable).call(MOD_ID, _loader)
	_packed_scene = null
	_icon_texture = null
	_loader = null
	_slot_id = -1
