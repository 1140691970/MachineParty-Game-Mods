extends Node

## 《绝命抢房 / Mingle Doors》模组入口
## 基于 MPM Core v0.2.0 (`register_minigame`, Hub v3)，支持 2–12 人联机与内置人机。

const MOD_ID := "mingle-doors"
const REG_RES_DIR := "res://mods_mingle_doors/"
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
	return _pick_loc("绝命抢房", "絕命搶房", "MINGLE DOORS")


static func _brief_content() -> String:
	return _pick_loc(
		"2–12人环形转盘与数字安全门生存淘汰战！鼠标 360° 环顾四周查看亮灯防爆门上的允许人数，倒计时结束前抢进房间或推开对手，使房内人数【正好等于门上数字】；多出、不足或滞留门外将被顶部激光炮淘汰！存活后须在 5 秒内撤离回中央圆盘，循环博弈直至决出最后幸存者！",
		"2–12人環形轉盤與數字安全門生存淘汰戰！滑鼠 360° 環顧四周查看亮燈防爆門上的允許人數，倒數結束前搶進房間或推開對手，使房內人數【正好等於門上數字】；多出、不足或滯留門外將被頂部雷射砲淘汰！存活後須在 5 秒內撤離回中央圓盤，循環博弈直至決出最後倖存者！",
		"2–12 player circular carousel & numbered blast-door survival elimination! Look 360° with Mouse to check each lit door's target headcount, rush inside and shove rivals before time runs out so the room count EXACTLY matches the door number—over, under, or outside gets eliminated by the overhead laser turret! Evacuate back to the central disc within 5s after each round until one survivor remains."
	)


static func _controls_data() -> Array:
	return [
		{
			"control_text": _pick_loc("移动 [WASD / 方向键]", "移動 [WASD / 方向鍵]", "MOVE [WASD / ARROWS]"),
			"controller_text": "MOVE",
			"keyboard_icons": ["KeyboardWASD"],
			"controller_icons": ["ControllerAnalog"],
		},
		{
			"control_text": _pick_loc("360° 环顾 [鼠标] / 推人 [左键 / E / F]", "360° 環顧 [滑鼠] / 推人 [左鍵 / E / F]", "LOOK [MOUSE] / SHOVE [LMB / E / F]"),
			"controller_text": "SHOVE",
			"keyboard_icons": ["MouseLeft"],
			"controller_icons": ["ControllerFaceEast"],
		},
		{
			"control_text": _pick_loc("跳跃 / 淘汰后切观战 [Space]", "跳躍 / 淘汰後切觀戰 [Space]", "JUMP / SPECTATE [SPACE]"),
			"controller_text": "JUMP",
			"keyboard_icons": ["KeyboardSpace"],
			"controller_icons": ["ControllerFaceSouth"],
		},
	]


func _build_icon() -> Texture2D:
	if _icon_texture != null:
		return _icon_texture
	# 256x256 官方 CRT 单色工业剪影图标（环形转盘 + 外圈防爆安全门 + 门牌数字徽章）
	var img := Image.new()
	var err: int = img.load_svg_from_string("""
	<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 256 256" width="256" height="256">
	  <rect width="256" height="256" fill="#000"/>
	  <g fill="none" stroke="#e5e5e5" stroke-width="8" stroke-linecap="round" stroke-linejoin="round">
	    <circle cx="128" cy="144" r="78" stroke-dasharray="18 12"/>
	    <circle cx="128" cy="144" r="44"/>
	    <rect x="86" y="24" width="84" height="92" rx="6" fill="#000" stroke-width="10"/>
	    <line x1="128" y1="54" x2="128" y2="116" stroke-width="6"/>
	  </g>
	  <g fill="#e5e5e5">
	    <rect x="104" y="10" width="48" height="26" rx="4"/>
	    <circle cx="128" cy="144" r="14"/>
	    <circle cx="72" cy="164" r="10"/>
	    <circle cx="184" cy="164" r="10"/>
	  </g>
	  <g fill="#000">
	    <rect x="124" y="15" width="8" height="16" rx="2"/>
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
	root.name = "MingleDoors"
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
		"category": "survival",
		"tags": ["survival", "party", "mingle", "8p", "12p"],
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
