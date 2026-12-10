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
	# 256x256 官方 CRT 单色工业剪影图标（环形熔炉 + 反应核心 + 双侧拔河抓钩）
	var img := Image.new()
	var err: int = img.load_svg_from_string("""
	<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
	  <rect width="256" height="256" fill="#000"/>
	  <g fill="none" stroke="#e5e5e5" stroke-width="10" stroke-linecap="round" stroke-linejoin="round">
	    <circle cx="128" cy="128" r="96"/>
	    <circle cx="128" cy="128" r="72" stroke-dasharray="18 12" stroke-width="7"/>
	    <line x1="28" y1="68" x2="92" y2="108" stroke-width="9"/>
	    <line x1="228" y1="188" x2="164" y2="148" stroke-width="9"/>
	    <path d="M84 92 L104 114 L78 122" stroke-width="9"/>
	    <path d="M172 164 L152 142 L178 134" stroke-width="9"/>
	  </g>
	  <g fill="#e5e5e5">
	    <circle cx="128" cy="128" r="34"/>
	    <circle cx="128" cy="128" r="16" fill="#000"/>
	    <circle cx="128" cy="128" r="7" fill="#e5e5e5"/>
	    <rect x="118" y="82" width="20" height="14" rx="2"/>
	    <rect x="118" y="160" width="20" height="14" rx="2"/>
	    <rect x="82" y="118" width="14" height="20" rx="2"/>
	    <rect x="160" y="118" width="14" height="20" rx="2"/>
	  </g>
	</svg>""")
	if err == OK and not img.is_empty():
		_icon_texture = ImageTexture.create_from_image(img)
		return _icon_texture
	var fb := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	fb.fill(Color("#000000"))
	_icon_texture = ImageTexture.create_from_image(fb)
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
	if loader != null:
		if loader.has_method("on_lobby"):
			loader.on_lobby(func(_lobby): _ensure_default_playlist_entry())
		if loader.has_method("on_scene_script"):
			loader.on_scene_script("res://scripts/scenes/game/game.gd", func(_g): _ensure_default_playlist_entry())
			loader.on_scene_script("res://scenes/local_game/script/local_game.gd", func(_g): _ensure_default_playlist_entry())


func _mod_ready(loader) -> void:
	_loader = loader
	if _slot_id <= 0:
		_register_into_hub(loader)
	_ensure_default_playlist_entry()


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
		_ensure_default_playlist_entry()


func get_slot_id() -> int:
	return _slot_id


func _get_globals_node() -> Node:
	if get_tree() == null or get_tree().root == null:
		return null
	return get_tree().root.get_node_or_null("Globals")


func _ensure_default_playlist_entry() -> void:
	if _slot_id <= 0 or _packed_scene == null:
		return
	var glb := _get_globals_node()
	if glb == null:
		return
	var default_pl = glb.get("default_playlist")
	if default_pl is Array:
		for item in default_pl:
			if item != null and int(item.get("game_identifier")) == _slot_id:
				return
		if ResourceLoader.exists("res://scripts/resources/minigame_list_resource.gd"):
			var mlr_script = ResourceLoader.load("res://scripts/resources/minigame_list_resource.gd")
			if mlr_script != null:
				var mlr = mlr_script.new()
				mlr.set("game_identifier", _slot_id)
				mlr.set("total_rounds", DEFAULT_ROUNDS)
				(default_pl as Array).append(mlr)


func _remove_default_playlist_entry() -> void:
	if _slot_id <= 0:
		return
	var glb := _get_globals_node()
	if glb == null:
		return
	var default_pl = glb.get("default_playlist")
	if default_pl is Array:
		var arr: Array = default_pl as Array
		for i in range(arr.size() - 1, -1, -1):
			var item = arr[i]
			if item != null and int(item.get("game_identifier")) == _slot_id:
				arr.remove_at(i)


func _exit_tree() -> void:
	_remove_default_playlist_entry()
	if Engine.has_meta(&"mpm_core"):
		var core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
		var unreg_fn = core.get("unregister_minigame", Callable())
		if unreg_fn is Callable and (unreg_fn as Callable).is_valid():
			(unreg_fn as Callable).call(MOD_ID)
	_slot_id = -1
