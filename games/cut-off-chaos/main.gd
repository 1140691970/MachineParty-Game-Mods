extends Node

## 《别车大乱斗 / Cut-Off Chaos》模组入口
## 基于 MPM Core v0.2.0 (`register_minigame`, Hub v3)，支持最多 12 人联机与内置人机。

const MOD_ID := "cut-off-chaos"
const REG_RES_DIR := "res://mods_cut_off_chaos/"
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
	return _pick_loc("别车大乱斗", "別車大亂鬥", "CUT-OFF CHAOS")


static func _brief_content() -> String:
	return _pick_loc(
		"暴力摩托工业直道竞速！[W] 加速、[S] 刹车、[A/D] 压弯变道绕开随机路障；贴身按 [鼠标左键/右键] 向左/右挥拳猛击对手，率先冲过 400m 终点龙门架！",
		"暴力摩托工業直道競速！[W] 加速、[S] 煞車、[A/D] 壓彎變道繞開隨機路障；貼身按 [滑鼠左鍵/右鍵] 向左/右揮拳猛擊對手，率先衝過 400m 終點龍門架！",
		"Industrial Road Rash highway brawl! Hold [W] to accelerate, [S] to brake, [A/D] to weave past random roadblocks, and [LMB / RMB] to punch rivals at close range. First across the 400m finish gantry wins!"
	)


static func _controls_data() -> Array:
	return [
		{
			"control_text": _pick_loc("加速 / 刹车 [W / S]", "加速 / 煞車 [W / S]", "THROTTLE / BRAKE [W / S]"),
			"controller_text": "THROTTLE",
			"keyboard_icons": ["KeyboardWASD"],
			"controller_icons": ["ControllerAnalog"],
		},
		{
			"control_text": _pick_loc("压弯变道 / 贴边微调 [A / D]", "壓彎變道 / 貼邊微調 [A / D]", "STEER / WEAVE [A / D]"),
			"controller_text": "STEER",
			"keyboard_icons": ["KeyboardWASD"],
			"controller_icons": ["ControllerAnalog"],
		},
		{
			"control_text": _pick_loc("左/右贴身挥拳 [左键 / 右键]", "左/右貼身揮拳 [左鍵 / 右鍵]", "LEFT / RIGHT PUNCH [LMB / RMB]"),
			"controller_text": "PUNCH",
			"keyboard_icons": ["MouseLeft", "MouseRight"],
			"controller_icons": ["ControllerFaceButtonWest"],
		},
	]


func _build_icon() -> Texture2D:
	if _icon_texture != null:
		return _icon_texture
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color("#191412"))
	for y in range(64):
		for x in range(64):
			if x < 3 or x > 60 or y < 3 or y > 60:
				img.set_pixel(x, y, Color("#d97226"))
			elif y >= 10 and y <= 17 and (((x / 6) + (y / 4)) % 2 == 0):
				img.set_pixel(x, y, Color("#e8dfd2"))
			elif y >= 24 and y <= 50 and abs(x - 32) <= 14:
				if y >= 32 and y <= 40 and abs(x - 32) <= 5:
					img.set_pixel(x, y, Color("#ffae33"))
				else:
					img.set_pixel(x, y, Color("#6b442b"))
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
	root.name = "CutOffChaos"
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
	_mod_dir = str(loader.dir_of(MOD_ID)) if loader != null and loader.has_method("dir_of") else ""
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
		"tags": ["race", "brawl", "motorcycle", "8p", "12p"],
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


func get_slot_id() -> int:
	return _slot_id


func _exit_tree() -> void:
	if Engine.has_meta(&"mpm_core"):
		var core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
		var unreg_fn = core.get("unregister_minigame", Callable())
		if unreg_fn is Callable and (unreg_fn as Callable).is_valid():
			(unreg_fn as Callable).call(MOD_ID)
