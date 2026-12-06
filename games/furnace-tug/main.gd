extends Node

## 《熔炉拔河 / Furnace Tug-of-War》模组入口
## 基于 MPM Core v0.2.0 (`register_minigame`, Hub v3)，支持 2–12 人联机与内置人机。

const MOD_ID := "furnace-tug"
const REG_RES_DIR := "res://mods_furnace_tug/"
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
	return _pick_loc("熔炉拔河", "熔爐拔河", "FURNACE TUG-OF-WAR")


static func _brief_content() -> String:
	return _pick_loc(
		"12人环形熔炉废料坑绞盘拔河混战！用鼠标或 [A/D] 瞄准旋转熔渣流中的黄金核心、巨型金核与生锈齿轮，[左键/Space] 发射抓钩；多人勾中同一核心即刻触发【拼手速拔河】，小心钢缆纠缠、绞盘过热与红油桶爆破！",
		"12人環形熔爐廢料坑絞盤拔河混戰！用滑鼠或 [A/D] 瞄準旋轉熔渣流中的黃金核心、巨型金核與生鏽齒輪，[左鍵/Space] 發射抓鉤；多人勾中同一核心即刻觸發【拚手速拔河】，小心鋼纜糾纏、絞盤過熱與紅油桶爆破！",
		"12-player circular furnace pit winch brawl! Aim with Mouse or [A/D] into the swirling molten slag pit and press [LMB / Space] to fire your grappling hook. Multi-hook clashes trigger a frantic Tug-of-War—watch out for tangled cables, winch overheat, and explosive red barrels!"
	)


static func _controls_data() -> Array:
	return [
		{
			"control_text": _pick_loc("瞄准绞盘方向 [鼠标 / A / D]", "瞄準絞盤方向 [滑鼠 / A / D]", "AIM WINCH [MOUSE / A / D]"),
			"controller_text": "AIM",
			"keyboard_icons": ["KeyboardWASD"],
			"controller_icons": ["ControllerAnalog"],
		},
		{
			"control_text": _pick_loc("发射抓钩 / 狂按拔河 [左键 / Space]", "發射抓鉤 / 狂按拔河 [左鍵 / Space]", "FIRE HOOK / MASH TUG [LMB / SPACE]"),
			"controller_text": "GRAPPLE",
			"keyboard_icons": ["MouseLeft"],
			"controller_icons": ["ControllerFaceSouth"],
		},
		{
			"control_text": _pick_loc("松钩抛弃危险油桶 [右键 / E]", "鬆鉤拋棄危險油桶 [右鍵 / E]", "RELEASE BARREL [RMB / E]"),
			"controller_text": "RELEASE",
			"keyboard_icons": ["MouseRight"],
			"controller_icons": ["ControllerFaceEast"],
		},
	]


func _build_icon() -> Texture2D:
	if _icon_texture != null:
		return _icon_texture
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	img.fill(Color("#151110"))
	for y in range(64):
		for x in range(64):
			var dx: float = float(x) - 32.0
			var dy: float = float(y) - 32.0
			var d: float = sqrt(dx * dx + dy * dy)
			if x < 3 or x > 60 or y < 3 or y > 60:
				img.set_pixel(x, y, Color("#ff7a18"))
			elif d >= 22.0 and d <= 27.0:
				img.set_pixel(x, y, Color("#565e6b"))
			elif d < 9.0:
				img.set_pixel(x, y, Color("#ffd84d"))
			elif d < 22.0:
				img.set_pixel(x, y, Color("#b8390e"))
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
	root.name = "FurnaceTug"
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
		"category": "party",
		"tags": ["party", "brawl", "tug-of-war", "8p", "12p"],
		"min_players": 2,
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
