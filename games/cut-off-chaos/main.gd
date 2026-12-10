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
		"1200m 三段式工业高架暴力摩托乱斗！吃尾流提速、猛打方向侧撞别车、贴身 [左/右键] 挥拳返加速；抢夺工业补给箱按 [空格] 施放香蕉皮/扳手/氮气/电磁脉冲，率先冲线获胜！",
		"1200m 三段式工業高架暴力摩托亂鬥！吃尾流提速、猛打方向側撞別車、貼身 [左/右鍵] 揮拳返加速；搶奪工業補給箱按 [空白鍵] 施放香蕉皮/扳手/氮氣/電磁脈衝，率先衝線獲勝！",
		"1200m 3-stage industrial motorcycle brawl! Draft rivals, side-slam them into roadblocks, punch [LMB/RMB] for speed boosts, and grab supply crates ([Space]: Banana, Wrench, Nitro, EMP) to cross the finish first!"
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
		{
			"control_text": _pick_loc("使用补给箱道具 [空格]", "使用補給箱道具 [空白鍵]", "USE ITEM [SPACE]"),
			"controller_text": "ITEM",
			"keyboard_icons": ["KeyboardSpace"],
			"controller_icons": ["ControllerFaceButtonSouth"],
		},
	]


func _build_icon() -> Texture2D:
	if _icon_texture != null:
		return _icon_texture
	# 256x256 官方 CRT 单色工业剪影图标（高架公路 + 正面暴力摩托 + 左右撞击火花）
	var img := Image.new()
	var err: int = img.load_svg_from_string("""
	<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
	  <rect width="256" height="256" fill="#000"/>
	  <g fill="#e5e5e5">
	    <polygon points="56,30 70,30 34,234 16,234"/>
	    <polygon points="186,30 200,30 240,234 222,234"/>
	    <polygon points="24,96 62,112 36,124 68,142 26,148 44,126 16,118" stroke="#000" stroke-width="6" stroke-linejoin="round"/>
	    <polygon points="232,96 194,112 220,124 188,142 230,148 212,126 240,118" stroke="#000" stroke-width="6" stroke-linejoin="round"/>
	    <path d="M48 76 L92 64 L164 64 L208 76 L204 94 L162 82 L94 82 L52 94 Z" stroke="#000" stroke-width="8" stroke-linejoin="round"/>
	    <polygon points="88,50 168,50 180,104 156,146 100,146 76,104" stroke="#000" stroke-width="10" stroke-linejoin="round"/>
	    <rect x="98" y="62" width="60" height="16" rx="4" fill="#000"/>
	    <circle cx="128" cy="108" r="22" fill="#000"/>
	    <circle cx="128" cy="108" r="11" fill="#e5e5e5"/>
	    <rect x="92" y="138" width="16" height="68" rx="4" stroke="#000" stroke-width="6"/>
	    <rect x="148" y="138" width="16" height="68" rx="4" stroke="#000" stroke-width="6"/>
	    <rect x="108" y="146" width="40" height="88" rx="16" stroke="#000" stroke-width="8"/>
	    <rect x="116" y="164" width="24" height="8" rx="2" fill="#000"/>
	    <rect x="116" y="186" width="24" height="8" rx="2" fill="#000"/>
	    <rect x="116" y="208" width="24" height="8" rx="2" fill="#000"/>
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
