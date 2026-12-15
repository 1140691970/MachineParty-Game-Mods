extends Node

## MPML API v2 Entry Point for Roller Carnival (滾筒嘉年華).
## Registers Roller Carnival into the shared Multi-Minigame Coexistence Hub
## (mpm-core Hub v2+ dynamic slot allocation >= 1000) so the official
## Shape Cutter minigame (slot 6) stays visible and playable alongside custom games.

const MOD_ID := "roller-carnival"
const REG_RES_DIR := "res://mods_roller_carnival/"
const DEFAULT_ROUNDS := 1

var _loader = null
var _mod_dir: String = ""
var _slot_id: int = -1
var _config_script = null
var _meshes_script = null
var _game_script = null
var _registered_scripts: Dictionary = {}
var _packed_minigame_scene: PackedScene = null
var _roller_icon_texture: Texture2D = null
var _official_script: GDScript
var _added_playlist_entry: Resource = null


static func _display_name() -> String:
	var loc: String = TranslationServer.get_locale().to_upper()
	if loc.begins_with("ZHS"):
		return "滚筒嘉年华"
	if loc.begins_with("ZH"):
		return "滾筒嘉年華"
	return "ROLLER CARNIVAL"


static func _brief_content() -> String:
	var loc: String = TranslationServer.get_locale().to_upper()
	if loc.begins_with("ZHS"):
		return "高处琥珀滚筒：按住 [S / ↓] 下蹲闪避；\n低处冷钢滚筒：按 [空格 / W / ↑] 跳跃越过；\n被撞击只会向左击退，推入左侧粉碎熔炉即淘汰！"
	if loc.begins_with("ZH"):
		return "高處琥珀滾筒：按住 [S / ↓] 下蹲閃避；\n低處冷鋼滾筒：按 [空白鍵 / W / ↑] 跳躍越過；\n被撞擊只會向左擊退，推入左側粉碎熔爐即淘汰！"
	return "HIGH AMBER ROLLER: Hold [S / Down] to crouch under.\nLOW STEEL ROLLER: Press [Space / W / Up] to jump over.\nHits knock you left into the shredder furnace. Rank by total dodges!"


static func _controls_data() -> Array:
	var loc: String = TranslationServer.get_locale().to_upper()
	var jump_text := "JUMP [SPACE / W] (LOW STEEL ROLLER)"
	var crouch_text := "HOLD CROUCH [S] (HIGH AMBER ROLLER)"
	if loc.begins_with("ZHS"):
		jump_text = "跳跃 [空格 / W]（低处冷钢滚筒）"
		crouch_text = "按住下蹲 [S / ↓]（高处琥珀滚筒）"
	elif loc.begins_with("ZH"):
		jump_text = "跳躍 [空白鍵 / W]（低處冷鋼滾筒）"
		crouch_text = "按住下蹲 [S / ↓]（高處琥珀滾筒）"
	return [
		{
			"control_text": jump_text,
			"controller_text": "JUMP",
			"keyboard_icons": ["KeyboardW"],
			"controller_icons": ["ControllerFaceSouth"],
		},
		{
			"control_text": crouch_text,
			"controller_text": "CROUCH",
			"keyboard_icons": ["KeyboardS"],
			"controller_icons": ["ControllerFaceEast"],
		},
	]


func _mod_init(loader) -> void:
	_loader = loader
	_mod_dir = str(loader.dir_of(MOD_ID))
	_try_register(loader)


func _get_shared_registry(loader, reg_name: String, meta_key: String) -> Dictionary:
	var dict: Dictionary = {}
	if loader != null and loader.has_method("registry"):
		var raw = loader.registry(reg_name)
		if raw is Dictionary:
			dict = raw
	elif Engine.has_meta(meta_key):
		var existing = Engine.get_meta(meta_key)
		if existing is Dictionary:
			dict = existing
	Engine.set_meta(meta_key, dict)
	return dict


func _try_register(loader) -> void:
	if _packed_minigame_scene != null:
		return
	_official_script = loader.compile(_mod_dir.path_join("official_minigame.gd"))
	_register_mod_scripts(loader)
	if not _prepare_packed_minigame_scene():
		return
	if _meshes_script != null:
		_roller_icon_texture = _meshes_script.build_roller_icon()

	_register_into_hub(loader)

	if loader.has_method("on_lobby"):
		loader.on_lobby(func(_lobby): _ensure_default_playlist_entry())
	if loader.has_method("on_scene_script"):
		loader.on_scene_script("res://scripts/scenes/game/game.gd", _on_game_entered)
		loader.on_scene_script("res://scenes/local_game/script/local_game.gd", _on_game_entered)

	if loader.has_method("has_api") and loader.call("has_api", "registry"):
		var reg = loader.registry("minigames")
		if reg is Dictionary:
			reg[MOD_ID] = REG_RES_DIR + "roller_carnival_game.gd"

	loader.note("%s: initialized via mpm-core Hub v2 (slot=%d, mode=both, allow_local_couch=false)" % [MOD_ID, _slot_id])


func _mod_ready(loader) -> void:
	_loader = loader
	if _mod_dir.is_empty():
		_mod_dir = str(loader.dir_of(MOD_ID))

	if _packed_minigame_scene == null:
		_try_register(loader)
	else:
		_register_into_hub(loader)
	_ensure_default_playlist_entry()


func _register_into_hub(loader) -> void:
	var spec := {
		"mod_id": MOD_ID,
		"scene_path": "",
		"packed_scene": _packed_minigame_scene,
		"icon_texture": _roller_icon_texture,
		"default_rounds": DEFAULT_ROUNDS,
		"display_name": Callable(self, "_display_name"),
		"brief_content": Callable(self, "_brief_content"),
		"controls_data": Callable(self, "_controls_data"),
		"admission": {
			"mode_support": "both",
			"auto_ffa_fallback": true,
			"min_teams": 2,
			"max_teams": 4,
			"min_total_players": 2,
			"min_players_per_team": 1,
			"allow_local_couch": false,
		},
	}
	if _slot_id > 0:
		spec["slot_id"] = _slot_id
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary:
			var sdk = (core as Dictionary).get("minigame_sdk", null)
			if sdk != null and sdk.has_method("register_minigame"):
				var res = sdk.register_minigame(spec, loader)
				if res is Dictionary and bool((res as Dictionary).get("ok", false)):
					_slot_id = int((res as Dictionary).get("slot_id", -1))
					return
	var custom_map: Dictionary = _get_shared_registry(loader, "custom_minigames", "_mpm_custom_minigames")
	if _slot_id <= 0:
		_slot_id = 1000
		while custom_map.has(_slot_id):
			_slot_id += 1
	spec["slot_id"] = _slot_id
	custom_map[_slot_id] = spec


func _register_mod_scripts(loader) -> void:
	var helper_files: Array[String] = [
		"config.gd",
		"carnival_meshes.gd",
		"fx_pool.gd",
		"hud_ui.gd",
		"self_test.gd",
		"roller_carnival_game.gd",
	]
	var use_register_api := false
	if loader.has_method("has_api"):
		use_register_api = bool(loader.call("has_api", "register_script"))

	if use_register_api and loader.has_method("register_script"):
		for rel in helper_files:
			var res_path: String = REG_RES_DIR + rel
			loader.register_script(MOD_ID, rel, res_path)
			_registered_scripts[rel] = ResourceLoader.load(res_path)
		_config_script = _registered_scripts.get("config.gd", null)
		_meshes_script = _registered_scripts.get("carnival_meshes.gd", null)
		_game_script = _registered_scripts.get("roller_carnival_game.gd", null)
		return

	if loader.has_method("compile"):
		for rel in helper_files:
			var gd = loader.compile(_mod_dir.path_join(rel))
			if gd != null:
				gd.take_over_path(REG_RES_DIR + rel)
				_registered_scripts[rel] = gd
		_config_script = _registered_scripts.get("config.gd", null)
		_meshes_script = _registered_scripts.get("carnival_meshes.gd", null)
		_game_script = _registered_scripts.get("roller_carnival_game.gd", null)


func _prepare_packed_minigame_scene() -> bool:
	if _game_script == null or _official_script == null or _meshes_script == null or _config_script == null:
		_loader.note(MOD_ID + ": missing runtime script, skipping playlist registration")
		return false
	var dummy_root: Node = _official_script.new()
	dummy_root.name = "RollerCarnival"
	var stage: Node3D = _game_script.new()
	stage.name = "Stage"
	dummy_root.add_child(stage)
	stage.owner = dummy_root

	var packed := PackedScene.new()
	var err: int = packed.pack(dummy_root)
	dummy_root.free()
	if err != OK:
		if _loader != null:
			_loader.note(MOD_ID + ": failed to pack RollerCarnival scene, err=" + str(err))
		return false

	_packed_minigame_scene = packed
	return true


func _get_globals_node() -> Node:
	if get_tree() == null or get_tree().root == null:
		return null
	return get_tree().root.get_node_or_null("Globals")


func _ensure_default_playlist_entry() -> void:
	if _packed_minigame_scene == null or _slot_id <= 0:
		return
	var glb := _get_globals_node()
	if glb == null:
		return

	var default_pl = glb.get("default_playlist")
	if default_pl is Array:
		var has_slot := false
		for item in default_pl:
			if item != null and int(item.get("game_identifier")) == _slot_id:
				has_slot = true
				break
		if not has_slot and ResourceLoader.exists("res://scripts/resources/minigame_list_resource.gd"):
			var mlr_script = ResourceLoader.load("res://scripts/resources/minigame_list_resource.gd")
			if mlr_script != null:
				var mlr: Resource = mlr_script.new() as Resource
				mlr.set("game_identifier", _slot_id)
				mlr.set("total_rounds", DEFAULT_ROUNDS)
				default_pl.append(mlr)
				_added_playlist_entry = mlr


func _on_game_entered(game_node: Node) -> void:
	if game_node == null or _packed_minigame_scene == null:
		return
	_ensure_default_playlist_entry()


func _exit_tree() -> void:
	var glb := _get_globals_node()
	if glb != null and _added_playlist_entry != null:
		var default_pl = glb.get("default_playlist")
		if default_pl is Array:
			(default_pl as Array).erase(_added_playlist_entry)
	_added_playlist_entry = null
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary:
			var sdk = (core as Dictionary).get("minigame_sdk", null)
			if sdk != null and sdk.has_method("unregister_minigame"):
				sdk.unregister_minigame(MOD_ID, _loader)
	if Engine.has_meta("_mpm_custom_minigames") and _slot_id > 0:
		var custom_map = Engine.get_meta("_mpm_custom_minigames")
		if custom_map is Dictionary:
			(custom_map as Dictionary).erase(_slot_id)
			if (custom_map as Dictionary).is_empty():
				Engine.remove_meta("_mpm_custom_minigames")
	_registered_scripts.clear()
	_config_script = null
	_meshes_script = null
	_game_script = null
	_packed_minigame_scene = null
	_roller_icon_texture = null
