extends Node

## 《铁轨夺宝 / Rail Heist》MPM Core v0.2.0 入口。

const MOD_ID := "rail-eist"
const REG_RES_DIR := "res://mods_rail_eist/"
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
	return _pick_loc("铁轨夺宝", "鐵軌奪寶", "RAIL HEIST")


static func _brief_content() -> String:
	return _pick_loc(
		"冲过悬崖栈道，蹲红光、跳蓝光、防大摆锤侧面撞飞，抢下远端【三角路障头盔】并坐上两侧悬崖过山车驶回起点得分！乘车返程时用鼠标瞄准、左键发射 1 枚黑铁炮弹轰退对手；过山车忙碌期间不刷新头盔，快用鼠标左键推人抢夺别人头上的路障！",
		"衝過懸崖棧道，蹲紅光、跳藍光、防大擺錘側面撞飛，搶下遠端【三角路障頭盔】並坐上兩側懸崖過山車駛回起點得分！乘車返程時用滑鼠瞄準、左鍵發射 1 枚黑鐵砲彈轟退對手；過山車忙碌期間不刷新頭盔，快用滑鼠左鍵推人搶奪別人頭上的路障！",
		"Dash across the cliffside runway—crouch red lasers, jump cyan lasers, and avoid pendulum side-hits! Grab the Traffic Cone Helmet and ride a cliff roller coaster back to score, aiming and left-clicking to fire 1 black iron cannonball at rivals. No new helmet spawns while coasters are busy—left-click to shove and steal it!"
	)


static func _controls_data() -> Array:
	return [
		{
			"control_text": _pick_loc("移动 [W前 S后 A左 D右] · 乘车鼠标瞄准开炮", "移動 [W前 S後 A左 D右] · 乘車滑鼠瞄準開砲", "MOVE [WASD] · MOUSE AIM IN COASTER"),
			"controller_text": "MOVE",
			"keyboard_icons": ["KeyboardWASD"],
			"controller_icons": ["ControllerAnalog"],
		},
		{
			"control_text": _pick_loc("跳跃躲低蓝激光 [Space]", "跳躍躲低藍激光 [Space]", "JUMP [SPACE]"),
			"controller_text": "JUMP",
			"keyboard_icons": [],
			"controller_icons": ["ControllerFaceSouth"],
		},
		{
			"control_text": _pick_loc("下蹲躲高红激光 [Ctrl]", "下蹲躲高紅激光 [Ctrl]", "CROUCH [CTRL]"),
			"controller_text": "CROUCH",
			"keyboard_icons": [],
			"controller_icons": ["ControllerFaceEast"],
		},
		{
			"control_text": _pick_loc("正前方推人抢盔 / 乘车开炮 [鼠标左键]", "正前方推人搶盔 / 乘車開砲 [滑鼠左鍵]", "SHOVE TO STEAL / COASTER CANNON [LMB]"),
			"controller_text": "ITEM",
			"keyboard_icons": ["MouseRightButton"],
			"controller_icons": ["ControllerFaceWest"],
		},
	]


func _build_icon() -> Texture2D:
	if _icon_texture != null:
		return _icon_texture
	var img := Image.new()
	var err: int = img.load_svg_from_string("""
	<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
	  <rect width="256" height="256" fill="#000"/>
	  <g fill="#e5e5e5">
	    <rect x="123" y="12" width="10" height="22" rx="3"/>
	    <polygon points="64,30 76,22 90,42 78,50"/>
	    <polygon points="192,30 180,22 166,42 178,50"/>
	    <polygon points="90,48 166,48 190,80 128,136 66,80" stroke="#000" stroke-width="10" stroke-linejoin="round"/>
	    <line x1="72" y1="80" x2="184" y2="80" stroke="#000" stroke-width="8"/>
	    <polyline points="104,48 96,80 128,130 160,80 152,48" fill="none" stroke="#000" stroke-width="7" stroke-linejoin="round"/>
	    <rect x="78" y="144" width="100" height="14" rx="2"/>
	    <rect x="64" y="168" width="128" height="16" rx="2"/>
	    <rect x="46" y="194" width="164" height="18" rx="3"/>
	    <rect x="28" y="222" width="200" height="20" rx="3"/>
	    <polygon points="88,132 106,132 68,244 40,244" stroke="#000" stroke-width="8" stroke-linejoin="round"/>
	    <polygon points="150,132 168,132 216,244 188,244" stroke="#000" stroke-width="8" stroke-linejoin="round"/>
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
	root.name = "RailHeist"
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
		if loader != null and loader.has_method("note"):
			loader.note("%s: mpm-core unavailable, skip registration" % MOD_ID)
		return
	var core: Dictionary = Engine.get_meta(&"mpm_core") as Dictionary
	var spec := {
		"mod_id": MOD_ID,
		"category": "race",
		"tags": ["race", "survival", "8p", "12p"],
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
		if loader != null and loader.has_method("note"):
			loader.note("%s: registered on slot %d" % [MOD_ID, _slot_id])
		return
	if loader != null and loader.has_method("note"):
		loader.note("%s: mpm-core register_minigame unavailable, skip registration" % MOD_ID)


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
			(unreg_fn as Callable).call(MOD_ID, _loader)
	_packed_scene = null
	_icon_texture = null
	_loader = null
	_slot_id = -1