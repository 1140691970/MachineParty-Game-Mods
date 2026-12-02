extends Node

## Template Minigame 2: Arena Template (能量竞技场模板)
## Built on canonical MPM Core v0.2.0 (`register_minigame`, Hub v3).

const MOD_ID := "template-arena"
const REG_RES_DIR := "res://mods_template_arena/"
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
	return _pick_loc("能量竞技场（模板）", "能量競技場（範本）", "ARENA TEMPLATE")


static func _brief_content() -> String:
	return _pick_loc(
		"极简模板小游戏：在圆形场地中用 [WASD / 方向键] 移动抢夺能量球，按 [空格] 冲刺，倒计时结束分数最高者获胜！支持 2–12 人。",
		"極簡範本小遊戲：在圓形場地中用 [WASD / 方向鍵] 移動搶奪能量球，按 [空白鍵] 衝刺，倒數結束分數最高者獲勝！支援 2–12 人。",
		"Minimal template minigame: Move with [WASD / Arrows] and press [Space] to dash and collect energy orbs! Scales for 2-12 players."
	)


static func _controls_data() -> Array:
	return [
		{
			"control_text": _pick_loc("移动 [WASD / 方向键]", "移動 [WASD / 方向鍵]", "MOVE [WASD / ARROWS]"),
			"controller_text": "MOVE",
			"keyboard_icons": ["KeyboardWASD", "KeyboardArrows"],
			"controller_icons": ["ControllerAnalog"],
		},
		{
			"control_text": _pick_loc("冲刺 [空格]", "衝刺 [空白鍵]", "DASH [SPACE]"),
			"controller_text": "DASH",
			"keyboard_icons": [],
			"controller_icons": ["ControllerFaceSouth"],
		},
	]


func _build_icon() -> Texture2D:
	if _icon_texture != null:
		return _icon_texture
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color("#121724"))
	for y in range(64):
		for x in range(64):
			var d: float = Vector2(x - 32.0, y - 32.0).length()
			if d > 25.0 and d < 29.0:
				img.set_pixel(x, y, Color("#00E5FF"))
			elif d < 10.0:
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
	root.name = "TemplateArena"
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
		"category": "survival",
		"tags": ["template", "arena", "8p", "12p"],
		"min_players": 1,
		"max_players": 12,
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
