extends Node

## MPML API v2 Entry Point for Spike Ring (尖刺圆环).
## Registers into the shared Multi-Minigame Coexistence Hub (mpm-core Hub v2+)
## using dynamic custom slot allocation (>= 1000) so the official BurnRecycle
## minigame (slot 17) stays visible and playable in playlists and CRT picker.

const MOD_ID := "spike-ring"
const REG_RES_DIR := "res://mods_spike_ring/"
const DEFAULT_ROUNDS := 2                   # 两关：自动切换机关配置与难度倍率

var _loader = null
var _mod_dir: String = ""
var _slot_id: int = -1
var _config_script = null
var _meshes_script = null
var _game_script = null
var _registered_scripts: Dictionary = {}
var _packed_minigame_scene: PackedScene = null
var _icon_texture: Texture2D = null
var _official_script: GDScript
var _added_playlist_entry: Resource = null


static func _display_name() -> String:
	var loc: String = TranslationServer.get_locale().to_upper()
	if loc.begins_with("ZH"):
		return "尖刺圆环"
	return "SPIKE RING"


static func _brief_content() -> String:
	var loc: String = TranslationServer.get_locale().to_upper()
	if loc.begins_with("ZHS"):
		return "3 秒准备后开启 60 秒生存赛，躲开墙壁激光、电锯、伸缩地刺与终局缩圈尖刺环！\n[WASD / 方向键] 移动，[空格] 推搡对手；拾取空投护盾、重推 2x 与 360° 冲击波争夺优势。\n每存活 1 秒 +1 分，推倒对手 +2 分，终局存活额外 +10 分！"
	if loc.begins_with("ZH"):
		return "3 秒準備後開啟 60 秒生存賽，躲開牆壁雷射、電鋸、伸縮地刺與終局縮圈尖刺環！\n[WASD / 方向鍵] 移動，[空白鍵] 推搡對手；拾取空投護盾、重推 2x 與 360° 衝擊波爭奪優勢。\n每存活 1 秒 +1 分，推倒對手 +2 分，終局存活額外 +10 分！"
	return "3s prep then a 60s survival match: dodge wall lasers, saws, floor spikes and the shrinking spike ring!\n[WASD / Arrows] move, [Space] shove rivals; grab visible airdrops (Shield, 2x Shove, 360° Shockwave).\n+1 per second alive, +2 per shove, +10 survival bonus at the end!"


static func _controls_data() -> Array:
	var loc: String = TranslationServer.get_locale().to_upper()
	var move_text := "MOVE [WASD / ARROWS]"
	var shove_text := "SHOVE [SPACE]"
	if loc.begins_with("ZHS"):
		move_text = "移动 [WASD / 方向键]"
		shove_text = "推搡 [空格]"
	elif loc.begins_with("ZH"):
		move_text = "移動 [WASD / 方向鍵]"
		shove_text = "推搡 [空白鍵]"
	return [
		{
			"control_text": move_text,
			"controller_text": move_text,
			"keyboard_icons": ["KeyboardWASD", "KeyboardArrows"],
			"controller_icons": [],
		},
		{
			"control_text": shove_text,
			"controller_text": shove_text,
			"keyboard_icons": [],
			"controller_icons": [],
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
		_icon_texture = _meshes_script.build_spike_ring_icon()

	_register_into_hub(loader)

	if loader.has_method("on_lobby"):
		loader.on_lobby(func(_lobby): _ensure_default_playlist_entry())
	if loader.has_method("on_scene_script"):
		loader.on_scene_script("res://scripts/scenes/game/game.gd", _on_game_entered)
		loader.on_scene_script("res://scenes/local_game/script/local_game.gd", _on_game_entered)

	if loader.has_method("has_api") and loader.call("has_api", "registry"):
		var reg = loader.registry("minigames")
		if reg is Dictionary:
			reg[MOD_ID] = REG_RES_DIR + "spike_ring_game.gd"

	loader.note("%s: initialized via mpm-core Hub v2 (slot=%d, mode=both, allow_local_couch=true)" % [MOD_ID, _slot_id])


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
		"icon_texture": _icon_texture,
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
			"allow_local_couch": true,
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
		"arena_meshes.gd",
		"hazard_director.gd",
		"fx_pool.gd",
		"ai_controller.gd",
		"self_test.gd",
		"spike_ring_game.gd",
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
		_meshes_script = _registered_scripts.get("arena_meshes.gd", null)
		_game_script = _registered_scripts.get("spike_ring_game.gd", null)
		return
	if loader.has_method("compile"):
		for rel in helper_files:
			var gd = loader.compile(_mod_dir.path_join(rel))
			if gd != null:
				gd.take_over_path(REG_RES_DIR + rel)
				_registered_scripts[rel] = gd
		_config_script = _registered_scripts.get("config.gd", null)
		_meshes_script = _registered_scripts.get("arena_meshes.gd", null)
		_game_script = _registered_scripts.get("spike_ring_game.gd", null)


func _prepare_packed_minigame_scene() -> bool:
	if _game_script == null or _official_script == null or _meshes_script == null or _config_script == null:
		_loader.note(MOD_ID + ": missing runtime script, skipping playlist registration")
		return false
	var dummy_root: Node = _official_script.new()
	dummy_root.name = "SpikeRing"
	var stage: Node3D = _game_script.new()
	stage.name = "Stage"                   # official_minigame.gd expects $Stage
	dummy_root.add_child(stage)
	stage.owner = dummy_root

	var packed := PackedScene.new()
	var err: int = packed.pack(dummy_root)
	dummy_root.free()
	if err != OK:
		_loader.note(MOD_ID + ": failed to pack SpikeRing scene, err=" + str(err))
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
	_icon_texture = null
