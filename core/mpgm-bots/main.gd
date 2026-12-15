extends Node

## MPGM Lobby Bots (内置人机模组)
## Full bot support for 4 / 8 / 10 / 12 player lobbies across all 16 official
## minigames and custom minigames, with lobby-configurable AI difficulty.

const MOD_ID := "mpgm-bots"
const META_KEY := &"mpgm_bots"
const REG_RES_DIR := "res://mods_mpgm_bots/"
const LOBBY := "res://scenes/lobby/scripts/lobby_scene.gd"
const MULTIPLAYER_MENU := "res://modules/multiplayer_lobby/multiplayer_menu.gd"
const JUNK_GAME := "res://minigames/junk_platform/scripts/junk_platform.gd"
const BOT_FIRST_ID := 2147483647
var FIRST_ID: int = BOT_FIRST_ID

const HELPER_SCRIPTS := [
	"bot_difficulty.gd",
	"bot_watchdog.gd",
	"bot_brains_parkour.gd",
	"bot_brains_coop.gd",
	"bot_brains_puzzle.gd",
	"bot_brains_asym.gd",
]

const PLAYER_SCRIPT_MAP := {
	"res://minigames/exploding_collar_race/components/player/scripts/exploding_collar_race_player.gd": "exploding_collar",
	"res://minigames/escalator_pit/components/player/scripts/escalator_pit_player.gd": "escalator_pit",
	"res://minigames/disco_dodge/components/player/scripts/disco_dodge_player.gd": "disco_dodge",
	"res://minigames/dvd_roomba/components/player/scripts/dvd_roomba_player.gd": "dvd_roomba",
	"res://minigames/train_race/components/player/scripts/train_race_player.gd": "train_race",
	"res://minigames/junk_platform/components/player/scripts/junk_platform_player.gd": "junk_platform",
	"res://minigames/scavenger_chairs/components/player/scripts/scavanger_chairs_player.gd": "scavenger_chairs",
	"res://minigames/manufacture_gun/components/player/scripts/manufacture_gun_player.gd": "manufacture_gun",
	"res://minigames/forklift_certified/components/vehicle/scripts/forklift_certified_vehicle.gd": "forklift_certified",
	"res://minigames/spine_breaker/components/player/scripts/spine_breaker_player.gd": "spine_breaker",
	"res://minigames/chisel_gauntlet_multiplayer/components/player/scripts/chisel_gauntlet_player.gd": "chisel_gauntlet",
	"res://minigames/burn_recycle/components/player/burn_recycle_player.gd": "burn_recycle",
	"res://minigames/green_pea/components/player/green_pea_player.gd": "green_pea",
	"res://minigames/smoke_break/components/player/scripts/smoke_break_player.gd": "smoke_break",
	"res://minigames/duck_hunt/components/duck_player/scripts/duck_player.gd": "duck_hunt_duck",
	"res://minigames/duck_hunt/components/hunter_player/scripts/hunter_player.gd": "duck_hunt_hunter",
	"res://minigames/knife_at_the_office/components/player/scripts/knife_at_the_office_player.gd": "knife_office",
}

const PHYSICS_ENABLED_KINDS := {
	"exploding_collar": true,
	"disco_dodge": true,
	"dvd_roomba": true,
	"train_race": true,
	"scavenger_chairs": true,
	"manufacture_gun": true,
	"forklift_certified": true,
	"spine_breaker": true,
	"duck_hunt_duck": true,
	"duck_hunt_hunter": true,
	"knife_office": true,
}

var _mod_dir: String = ""
var _registered_scripts: Dictionary = {}
var _diff_script: GDScript = null
var _watchdog_script: GDScript = null
var _parkour_script: GDScript = null
var _coop_script: GDScript = null
var _puzzle_script: GDScript = null
var _asym_script: GDScript = null

var default_preset: String = "normal"
var config_variance: float = 0.12
var watchdog_timeout_sec: float = 1.5

var bots: Dictionary[int, int] = {}
var outfits: Dictionary[int, Array] = {}
var bot_difficulties: Dictionary[int, String] = {}
var lobby: Node
var game: Node
var panel: Control
var add_button: Button
var fill_button: Button
var clear_button: Button
var default_diff_button: Button
var rows_scroll: ScrollContainer
var rows: VBoxContainer
var shown_seats: Dictionary[int, Array] = {}
var match_seats: Array[int] = []
var locked := false
var reserved_room := 0
var tracked_actors: Array[Dictionary] = []
var junk_override_ready := false
var original_singleplayer := false
var owns_singleplayer := false
var _lobby_ui_accum: float = 0.0
var _brief_ready_accum: float = 0.0
var _last_default_diff_text: String = ""
var _bot_pose_sync_accum: float = 0.0
var _bot_pose_heartbeat: float = 0.0
var _bot_camera_check_accum: float = 0.0
var _last_sent_bot_poses: Dictionary = {} # instance_id -> [pos, yaw, flags, ratio]
var _remote_bot_targets: Dictionary = {} # instance_id -> {node, pos, yaw, alive, moving, crouching, has_vis, ratio}
var _pending_presence_retries: Array[Dictionary] = []
var _presence_retry_accum: float = 0.0
var _roster_synced_from_server: bool = false
var _last_minigame_iid: int = 0


func _mod_init(loader) -> void:
	_mod_dir = str(loader.dir_of(MOD_ID)) if loader.has_method("dir_of") else ""
	_register_mod_scripts(loader)
	_load_config()
	_publish_meta()

	var has_multiplayer: bool = loader.has_method("has_mod") and bool(loader.has_mod("mpgm-multiplayer"))
	if has_multiplayer:
		# mpgm-multiplayer owns the 4-12P override for junk_platform and calls seats_for_round() via engine metadata.
		junk_override_ready = true
	elif loader.has_method("override_script_rel"):
		var result = loader.override_script_rel(MOD_ID, JUNK_GAME, "junk_platform.gd")
		junk_override_ready = result is GDScript or (result is bool and result)
	if loader.has_method("on_scene_script"):
		loader.on_scene_script(LOBBY, _enter_lobby)
		loader.on_scene_script(MULTIPLAYER_MENU, _enter_lobby)
	if loader.has_method("on_node_added"):
		loader.on_node_added(_node_added)
	if loader.has_method("note"):
		loader.note("%s: initialized (junk_override=%s, difficulty=%s)" % [MOD_ID, str(junk_override_ready), default_preset])


func _mod_ready(_loader) -> void:
	_connect_network.call_deferred()


func _register_mod_scripts(loader) -> void:
	if loader == null:
		return
	if loader.has_method("register_script"):
		for rel in HELPER_SCRIPTS:
			var res_path: String = REG_RES_DIR + rel
			loader.register_script(MOD_ID, rel, res_path)
			_registered_scripts[rel] = ResourceLoader.load(res_path)
	elif loader.has_method("compile") and loader.has_method("dir_of"):
		var mod_dir: String = str(loader.dir_of(MOD_ID))
		for rel in HELPER_SCRIPTS:
			var gd = loader.compile(mod_dir.path_join(rel))
			if gd != null:
				gd.take_over_path(REG_RES_DIR + rel)
				_registered_scripts[rel] = gd
	_diff_script = _registered_scripts.get("bot_difficulty.gd", null) as GDScript
	_watchdog_script = _registered_scripts.get("bot_watchdog.gd", null) as GDScript
	_parkour_script = _registered_scripts.get("bot_brains_parkour.gd", null) as GDScript
	_coop_script = _registered_scripts.get("bot_brains_coop.gd", null) as GDScript
	_puzzle_script = _registered_scripts.get("bot_brains_puzzle.gd", null) as GDScript
	_asym_script = _registered_scripts.get("bot_brains_asym.gd", null) as GDScript


func _load_config() -> void:
	default_preset = "normal"
	config_variance = 0.12
	watchdog_timeout_sec = 1.5
	if _mod_dir.is_empty():
		return
	var cfg_path := _mod_dir.path_join("config.json")
	if not FileAccess.file_exists(cfg_path):
		_save_config()
		return
	var text := FileAccess.get_file_as_string(cfg_path)
	var parsed = JSON.parse_string(text)
	if parsed is Dictionary:
		var d: Dictionary = parsed
		var raw_preset := str(d.get("default_preset", "normal"))
		if _diff_script != null:
			default_preset = str(_diff_script.call("normalize_preset", raw_preset))
		config_variance = clampf(float(d.get("variance", 0.12)), 0.0, 0.35)
		watchdog_timeout_sec = clampf(float(d.get("watchdog_timeout_sec", 1.5)), 0.5, 5.0)


func _save_config() -> void:
	if _mod_dir.is_empty():
		return
	var cfg_path := _mod_dir.path_join("config.json")
	var payload := {
		"default_preset": default_preset,
		"variance": config_variance,
		"watchdog_timeout_sec": watchdog_timeout_sec,
	}
	var f := FileAccess.open(cfg_path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(payload, "  ") + "\n")
		f.close()


func _publish_meta() -> void:
	Engine.set_meta(META_KEY, {
		"node": self,
		"bots": bots,
		"bot_difficulties": bot_difficulties,
		"default_preset": default_preset,
		"is_bot": Callable(self, "is_bot_id"),
		"get_skill": Callable(self, "get_bot_skill"),
		"get_profile": Callable(self, "get_bot_profile"),
	})


func is_bot_id(nid: int) -> bool:
	return bots.has(nid)


func get_bot_skill(nid: int) -> float:
	var preset: String = str(bot_difficulties.get(nid, default_preset))
	var bot_num: int = int(bots.get(nid, 1))
	if _diff_script != null:
		return float(_diff_script.call("skill_for", preset, bot_num, config_variance))
	return 0.50


func get_bot_profile(nid: int) -> Dictionary:
	var skill := get_bot_skill(nid)
	if _diff_script != null:
		return _diff_script.call("build_profile", skill) as Dictionary
	return {"skill": skill}


func _is_connected_peer() -> bool:
	return (
		multiplayer != null
		and multiplayer.has_multiplayer_peer()
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
	)


func _is_connected_server() -> bool:
	return _is_connected_peer() and multiplayer.is_server()


func _connect_network() -> void:
	var network = _network()
	if network != null and network.has_signal("on_peer_connected") and not network.on_peer_connected.is_connected(_peer_connected):
		network.on_peer_connected.connect(_peer_connected)


func get_bot_count() -> int:
	return bots.size()


func get_occupied_bot_seats() -> Dictionary:
	var occupied: Dictionary = {}
	if bots.is_empty():
		return occupied
	var seats: Array[int] = _lobby_seats()
	for seat in range(seats.size()):
		var id: int = seats[seat]
		if bots.has(id):
			occupied[seat] = id
	return occupied


func evict_bots_for_human(extra_humans: int = 1, known_humans: int = -1, explicit_cap: int = -1) -> int:
	if not _is_connected_server() or bots.is_empty():
		return 0
	var cap: int = explicit_cap if explicit_cap > 0 else _capacity()
	var humans: int = known_humans if known_humans >= 0 else _humans()
	var need_evict: int = (humans + maxi(0, extra_humans) + bots.size()) - cap
	if need_evict <= 0:
		return 0
	var ordered_ids: Array = bots.keys()
	ordered_ids.sort_custom(func(a, b): return int(bots[a]) > int(bots[b]))
	var removed: int = 0
	for raw_id in ordered_ids:
		if removed >= need_evict:
			break
		var bid: int = int(raw_id)
		bots.erase(bid)
		outfits.erase(bid)
		bot_difficulties.erase(bid)
		removed += 1
	if removed > 0:
		shown_seats.clear()
		_reserve(bots.size())
		_changed()
	return removed


func _peer_connected(id: int) -> void:
	if _is_connected_server():
		if not bots.is_empty():
			evict_bots_for_human(0)
		_sync_roster.rpc_id(id, bots, outfits, bot_difficulties)


func _match_script_chain(node: Node) -> String:
	var scr = node.get_script()
	while scr is Script:
		var path: String = str((scr as Script).resource_path)
		if PLAYER_SCRIPT_MAP.has(path):
			return str(PLAYER_SCRIPT_MAP[path])
		scr = (scr as Script).get_base_script()
	return ""


func _node_added(node: Node) -> void:
	if node == null or node.get_script() == null:
		return
	if node.has_signal("player_game_ready") and node.has_method("load_minigame"):
		node.ready.connect(_game_ready.bind(node), CONNECT_ONE_SHOT)
		return
	if bots.is_empty() and _is_connected_server():
		return
	if is_instance_valid(game):
		var kind := _match_script_chain(node)
		if kind != "" and (not bots.is_empty() or not _is_connected_server()):
			if _is_connected_server():
				_track_actor(node, kind)
			else:
				_track_client_actor_when_ready(node, kind)
		if not _is_connected_server() or bots.is_empty():
			return
		if node.has_signal("minigame_ready") and node.has_method("player_loaded"):
			if not node.is_node_ready():
				node.ready.connect(_schedule_bots_loaded.bind(node), CONNECT_ONE_SHOT)
			else:
				call_deferred("_mark_bots_loaded", node)


func _schedule_bots_loaded(node: Node) -> void:
	call_deferred("_mark_bots_loaded", node)


func _mark_bots_loaded(node: Node) -> void:
	if not is_instance_valid(node) or not node.is_inside_tree() or not _is_connected_server():
		return
	if not ("players_loaded" in node):
		return
	if bool(node.get("is_all_player_loaded")):
		return
	for id in bots:
		if not node.players_loaded.has(id):
			node.players_loaded.append(id)
	var players = get_node_or_null("/root/PlayerManager")
	if players == null or not ("player_presences" in players) or not (players.player_presences is Dictionary):
		return
	var presences: Dictionary = players.player_presences as Dictionary
	var active_peers := {1: true}
	if multiplayer != null and multiplayer.has_multiplayer_peer():
		for pid in multiplayer.get_peers():
			active_peers[int(pid)] = true
	for raw_id in presences.keys():
		var nid: int = int(raw_id)
		var pres = presences[raw_id]
		if pres != null and is_instance_valid(pres) and bool(pres.get("debug_player")):
			continue
		if not bots.has(nid) and not active_peers.has(nid):
			continue
		if not node.players_loaded.has(raw_id) and not node.players_loaded.has(nid):
			return
	if not bool(node.get("is_all_player_loaded")) and node.has_method("all_players_loaded"):
		node.all_players_loaded()


func _track_actor(actor: Node, kind: String) -> void:
	var entry := {"actor": actor, "kind": kind}
	tracked_actors.append(entry)
	actor.tree_exiting.connect(func(): tracked_actors.erase(entry), CONNECT_ONE_SHOT)


func _track_client_actor_when_ready(actor: Node, kind: String) -> void:
	call_deferred("_check_client_actor_is_bot", actor, kind, Time.get_ticks_msec() + 5000)


func _check_client_actor_is_bot(actor: Node, kind: String, deadline_ms: int) -> void:
	if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
		return
	var pres = actor.get("player_presence") if "player_presence" in actor else null
	if pres != null and is_instance_valid(pres) and "network_id" in pres:
		var nid: int = int(pres.get("network_id"))
		if bots.has(nid) or nid >= 2147480000:
			_track_actor(actor, kind)
		return
	if Time.get_ticks_msec() < deadline_ms:
		var tree := get_tree()
		if tree != null:
			tree.create_timer(0.2, false).timeout.connect(
				_check_client_actor_is_bot.bind(actor, kind, deadline_ms),
				CONNECT_ONE_SHOT
			)


func _enter_lobby(node: Node) -> void:
	if _is_connected_server() or not _roster_synced_from_server:
		_reset()
	else:
		tracked_actors.clear()
		_remote_bot_targets.clear()
		_last_sent_bot_poses.clear()
		shown_seats.clear()
		match_seats.clear()
		game = null
	lobby = node
	locked = false
	lobby.ready.connect(_setup_panel, CONNECT_ONE_SHOT)
	lobby.tree_exiting.connect(_leave_lobby, CONNECT_ONE_SHOT)
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary and core.get("event_bus") != null:
			core["event_bus"].on("mpgm.capacity_changed", Callable(self, "_on_capacity_changed"))


func _on_capacity_changed(_payload: Dictionary = {}) -> void:
	shown_seats.clear()
	if not _is_connected_server():
		_draw_rows()
		return
	var cap: int = _capacity()
	var erased: bool = false
	while _humans() + bots.size() > cap and not bots.is_empty():
		var last_id: int = int(bots.keys()[-1])
		bots.erase(last_id)
		outfits.erase(last_id)
		bot_difficulties.erase(last_id)
		erased = true
	_reserve(bots.size())
	if erased:
		_changed()
	else:
		_draw_rows()


func _style_bot_button(btn: Button) -> void:
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary and mp.get("apply_industrial_button") is Callable:
			(mp["apply_industrial_button"] as Callable).call(btn)
			return
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.08, 0.085, 0.095, 0.92)
	normal.border_color = Color(0.74, 0.76, 0.79, 0.82)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(2)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 5
	normal.content_margin_bottom = 5
	btn.add_theme_stylebox_override("normal", normal)


func _lang_code() -> String:
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary and core.get("locale") != null:
			var picked: String = str(core["locale"].pick("en", "cn", "tw"))
			return picked
	var loc := TranslationServer.get_locale().to_lower()
	if loc in ["zht", "zh_tw", "zh_hant"]:
		return "tw"
	if loc.begins_with("zh"):
		return "cn"
	return "en"


func _diff_label(preset: String) -> String:
	if _diff_script != null:
		return str(_diff_script.call("label_for", preset, _lang_code()))
	return preset.capitalize()


func _cycle_default_difficulty() -> void:
	if not _can_edit():
		return
	if _diff_script != null:
		default_preset = str(_diff_script.call("next_preset", default_preset))
	_save_config()
	_publish_meta()
	_refresh_default_diff_button()


func _cycle_bot_difficulty(id: int) -> void:
	if not _can_edit() or not bots.has(id):
		return
	var cur := str(bot_difficulties.get(id, default_preset))
	var nxt := str(_diff_script.call("next_preset", cur)) if _diff_script != null else "normal"
	bot_difficulties[id] = nxt
	_changed()


func _refresh_default_diff_button() -> void:
	if not is_instance_valid(default_diff_button):
		return
	var prefix := _label("Default AI: ", "默认难度: ", "預設難度: ")
	var wanted: String = prefix + _diff_label(default_preset)
	if wanted != _last_default_diff_text or default_diff_button.text != wanted:
		_last_default_diff_text = wanted
		default_diff_button.text = wanted


func _setup_panel() -> void:
	if not is_instance_valid(lobby) or not ("lobby_handler" in lobby) or lobby.lobby_handler == null:
		return
	var handler = lobby.lobby_handler
	var mount: Node = null
	var mount_sep: Control = null
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary and mp.get("lobby_panel_mount") is Control and is_instance_valid(mp["lobby_panel_mount"]):
			mount = mp["lobby_panel_mount"] as Control
			if mp.get("lobby_panel_sep") is Control and is_instance_valid(mp["lobby_panel_sep"]):
				mount_sep = mp["lobby_panel_sep"] as Control

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	vbox.add_theme_constant_override("separation", 6)

	var pc_to_register: PanelContainer = null
	if mount != null:
		panel = vbox
		mount.add_child(vbox)
		(mount as Control).visible = true
		if mount_sep != null:
			mount_sep.visible = true
	else:
		var pc := PanelContainer.new()
		pc.name = "MpgmBotsPanel"
		pc.set_anchors_preset(Control.PRESET_TOP_LEFT)
		pc.offset_left = 18.0
		pc.offset_top = 18.0
		pc.grow_horizontal = Control.GROW_DIRECTION_END
		pc.grow_vertical = Control.GROW_DIRECTION_END
		pc.clip_contents = true
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.05, 0.055, 0.065, 0.90)
		style.border_color = Color(0.75, 0.78, 0.80, 0.78)
		style.set_border_width_all(1)
		style.set_corner_radius_all(2)
		style.set_content_margin_all(8)
		pc.add_theme_stylebox_override("panel", style)
		handler.root.add_child(pc)
		pc.add_child(vbox)
		panel = pc
		pc_to_register = pc

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	vbox.add_child(btn_row)

	add_button = Button.new()
	add_button.text = _label("+ Add Bot", "+ 添加人机", "+ 加入機器人")
	add_button.pressed.connect(_add)
	_style_bot_button(add_button)
	btn_row.add_child(add_button)

	fill_button = Button.new()
	fill_button.text = _label("Fill Room", "补满房间", "補滿房間")
	fill_button.pressed.connect(_fill)
	_style_bot_button(fill_button)
	btn_row.add_child(fill_button)

	clear_button = Button.new()
	clear_button.text = _label("Clear", "清空", "清空")
	clear_button.pressed.connect(_clear_all)
	_style_bot_button(clear_button)
	btn_row.add_child(clear_button)

	default_diff_button = Button.new()
	default_diff_button.pressed.connect(_cycle_default_difficulty)
	_style_bot_button(default_diff_button)
	_refresh_default_diff_button()
	vbox.add_child(default_diff_button)

	rows_scroll = ScrollContainer.new()
	rows_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	rows_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	rows_scroll.clip_contents = true
	rows_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	rows_scroll.custom_minimum_size = Vector2(280.0, 0.0)
	vbox.add_child(rows_scroll)

	var rows_margin := MarginContainer.new()
	rows_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows_margin.add_theme_constant_override("margin_right", 6)
	rows_scroll.add_child(rows_margin)

	rows = VBoxContainer.new()
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 4)
	rows_margin.add_child(rows)

	if handler.has_signal("start_pressed"):
		handler.start_pressed.connect(_lock_for_game)
	if handler.has_signal("back_pressed"):
		handler.back_pressed.connect(_reset)

	_draw_rows()
	_fit_panel_size()
	if pc_to_register != null and Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary and core.get("lobby_ui") != null:
			core["lobby_ui"].register_panel(pc_to_register)


func _leave_lobby() -> void:
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary and core.get("event_bus") != null:
			core["event_bus"].off("mpgm.capacity_changed", Callable(self, "_on_capacity_changed"))
	if _is_connected_server():
		if not locked:
			_reset()
	elif not _is_connected_peer():
		_reset()


func _lock_for_game() -> void:
	if _is_connected_server() and not locked:
		match_seats = _lobby_seats()
		locked = true


func _label(en: String, cn: String, tw: String) -> String:
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary and core.get("locale") != null:
			return str(core["locale"].pick(en, cn, tw))
	return cn


func _network():
	return get_node_or_null("/root/NetworkManager")


func _steam():
	return Engine.get_singleton("Steam") if Engine.has_singleton("Steam") else null


func _can_edit() -> bool:
	return (
		is_instance_valid(lobby)
		and not locked
		and _is_connected_server()
		and ("lobby_handler" in lobby)
		and is_instance_valid(lobby.lobby_handler)
		and bool(lobby.lobby_handler.active)
		and not bool(lobby.loading)
		and _network() != null
		and _network().active_backend != null
	)


func _configured_max_players() -> int:
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary and mp.get("get_max_players") is Callable:
			return int((mp["get_max_players"] as Callable).call())
	var net = _network()
	if net != null and "max_player_count" in net:
		return int(net.max_player_count)
	return 12


func _capacity() -> int:
	return _configured_max_players()


func _humans() -> int:
	var net = _network()
	if net == null or net.active_backend == null:
		return 1
	var backend = net.active_backend
	var count: int = backend.connected_players.size() if ("connected_players" in backend and backend.connected_players is Dictionary) else 1
	var steam = _steam()
	if steam != null and "lobby_id" in backend and int(backend.lobby_id) > 0:
		count = maxi(count, int(steam.getNumLobbyMembers(backend.lobby_id)))
	return maxi(1, count)


func _reserve(_bot_count: int) -> bool:
	var net = _network()
	if net == null or net.active_backend == null:
		return true
	var backend = net.active_backend
	var steam = _steam()
	if steam == null or not ("lobby_id" in backend) or int(backend.lobby_id) <= 0:
		return true
	var total_cap: int = _capacity()
	reserved_room = int(backend.lobby_id)
	steam.setLobbyMemberLimit(backend.lobby_id, total_cap)
	return true


func _has_space() -> bool:
	return _humans() + bots.size() < _capacity()


func _random_outfit() -> Array:
	var used := outfits.values()
	var choices: Array = []
	var colors: Array = get_node("/root/Globals").suit_colors
	var net = _network()
	var backend = net.active_backend if net != null else null
	var self_data = backend.get("self_data") if backend != null and "self_data" in backend else null
	if self_data is Dictionary and (self_data as Dictionary).get("customization") is Array:
		var host: Array = (self_data as Dictionary).get("customization") as Array
		if host.size() >= 3:
			used.append([host[0], host[1], host[2] if colors.has(host[2]) else "blue"])
	for hat in ["", "beer_hat", "cap_blade", "tophat", "traffic_cone", "maska_helmet", "drill_sgt_hat", "hard_hat"]:
		for glasses in ([""] if hat == "maska_helmet" else ["", "sunglasses", "reading_glasses"]):
			for color in colors:
				var outfit := [hat, glasses, color]
				if not used.has(outfit):
					choices.append(outfit)
	return choices.pick_random() if not choices.is_empty() else ["", "", "blue"]


func _add_bot_entry() -> bool:
	if not _can_edit() or not _has_space():
		return false
	var number := 1
	var net = _network()
	var cp: Dictionary = net.active_backend.connected_players if (net != null and net.active_backend != null and "connected_players" in net.active_backend) else {}
	while bots.values().has(number) or cp.has(FIRST_ID - number):
		number += 1
	var bot_id := FIRST_ID - number
	bots[bot_id] = number
	outfits[bot_id] = _random_outfit()
	bot_difficulties[bot_id] = default_preset
	return true


func _add() -> void:
	if _add_bot_entry():
		_reserve(bots.size())
		_changed()


func _fill() -> void:
	if not _can_edit():
		return
	var guard := 0
	var added_any: bool = false
	while _has_space() and guard < 12:
		if not _add_bot_entry():
			break
		added_any = true
		guard += 1
	if added_any:
		_reserve(bots.size())
		_changed()


func _clear_all() -> void:
	if not _can_edit() or bots.is_empty():
		return
	bots.clear()
	outfits.clear()
	bot_difficulties.clear()
	_reserve(0)
	_changed()


func _remove(id: int) -> void:
	if _can_edit() and bots.has(id):
		bots.erase(id)
		outfits.erase(id)
		bot_difficulties.erase(id)
		_reserve(bots.size())
		_changed()


func _changed() -> void:
	var globals = get_node("/root/Globals")
	if not bots.is_empty() and not owns_singleplayer:
		original_singleplayer = globals.allow_singleplayer
		globals.allow_singleplayer = true
		owns_singleplayer = true
	elif bots.is_empty():
		_restore_singleplayer()
	if is_instance_valid(lobby) and lobby.has_method("update_player_list"):
		lobby.update_player_list()
	if _is_connected_server() and is_inside_tree():
		_sync_roster.rpc(bots, outfits, bot_difficulties)
	_publish_meta()
	_draw_rows()


@rpc("authority", "call_remote", "reliable")
func _sync_roster(roster: Dictionary, appearances: Dictionary, difficulties: Dictionary = {}) -> void:
	_roster_synced_from_server = true
	bots.clear()
	for k in roster.keys():
		bots[int(k)] = int(roster[k])
	outfits.clear()
	for k in appearances.keys():
		var app = appearances[k]
		if app is Array:
			outfits[int(k)] = (app as Array).duplicate()
	bot_difficulties.clear()
	for k in difficulties.keys():
		bot_difficulties[int(k)] = str(difficulties[k])
	_publish_meta()
	_draw_rows()


func _draw_rows() -> void:
	if not is_instance_valid(rows):
		return
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	for id in bots:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 4)
		rows.add_child(row)

		var preset := str(bot_difficulties.get(id, default_preset))
		var diff_text := _diff_label(preset)

		var label := Label.new()
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.add_theme_color_override("font_color", Color(0.88, 0.90, 0.92))
		label.add_theme_font_size_override("font_size", 13)
		label.text = ("Bot %02d" % bots[id]) if _is_connected_server() else ("Bot %02d · %s" % [bots[id], diff_text])
		row.add_child(label)

		if _is_connected_server():
			var diff_btn := Button.new()
			diff_btn.text = diff_text
			_style_bot_button(diff_btn)
			diff_btn.pressed.connect(_cycle_bot_difficulty.bind(id))
			row.add_child(diff_btn)

			var remove := Button.new()
			remove.text = _label("Remove", "移除", "移除")
			_style_bot_button(remove)
			remove.pressed.connect(_remove.bind(id))
			row.add_child(remove)
	if is_instance_valid(rows_scroll):
		var target_h: float = clampf(float(bots.size()) * 40.0, 0.0, 220.0)
		rows_scroll.custom_minimum_size = Vector2(280.0, target_h)
		rows_scroll.visible = bots.size() > 0
	call_deferred("_fit_panel_size")


func _fit_panel_size() -> void:
	if not is_instance_valid(panel):
		return
	if panel is PanelContainer:
		var pc: PanelContainer = panel as PanelContainer
		pc.reset_size()
		pc.size = pc.get_combined_minimum_size()


func _game_ready(node: Node) -> void:
	game = node
	game.tree_exiting.connect(_reset, CONNECT_ONE_SHOT)
	if not _is_connected_server() or bots.is_empty():
		return
	var players = get_node_or_null("/root/PlayerManager")
	if players == null:
		return
	for id in bots:
		var outfit: Array = outfits.get(id, ["", "", "blue"])
		var presence = players.add_player(id, outfit.duplicate())
		if presence == null or not is_instance_valid(presence):
			continue
		_configure_presence(id, players.get_path_to(presence), bots[id], outfit)
		game.total_score_by_network_id[id] = 0
		game.game_score_by_network_id[id] = 0
		game.round_score_by_network_id[id] = 0
	game.player_game_ready.connect(_send_presences)
	call_deferred("_broadcast_all_presences")


func _broadcast_all_presences() -> void:
	if not _is_connected_server() or bots.is_empty():
		return
	if multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	var peers: PackedInt32Array = multiplayer.get_peers()
	if peers.is_empty():
		return
	_sync_roster.rpc(bots, outfits, bot_difficulties)
	for peer_id in peers:
		_send_presences(int(peer_id))


func _send_presences(peer: int) -> void:
	if peer == 1 or not _is_connected_server():
		return
	var players = get_node_or_null("/root/PlayerManager")
	if players == null or not ("player_presences" in players):
		return
	for id in bots:
		var p = players.player_presences.get(id, null)
		if p != null and is_instance_valid(p):
			_configure_presence.rpc_id(peer, id, players.get_path_to(p), bots[id], p.customization)


func _apply_presence_config(players: Node, p: Node, id: int, number: int, outfit: Array) -> void:
	p.network_id = id
	p.network_name = "Bot %d" % number
	p.customization = outfit
	p.active = true
	if "device_id" in p:
		p.device_id = -999
	if "local" in p:
		p.local = false
	if "local_main" in p:
		p.local_main = false
	if "local_controller_connected" in p:
		p.local_controller_connected = false
	p.set_multiplayer_authority(1)
	players.player_presences[id] = p


func _queue_presence_retry(id: int, path: NodePath, number: int, outfit: Array) -> void:
	var deadline_msec: int = Time.get_ticks_msec() + 15000
	for i in range(_pending_presence_retries.size()):
		if int(_pending_presence_retries[i]["id"]) == id:
			_pending_presence_retries[i] = {
				"id": id,
				"path": path,
				"number": number,
				"outfit": outfit,
				"deadline": deadline_msec,
			}
			return
	_pending_presence_retries.append({
		"id": id,
		"path": path,
		"number": number,
		"outfit": outfit,
		"deadline": deadline_msec,
	})


func _process_presence_retries(delta: float) -> void:
	if _pending_presence_retries.is_empty():
		return
	_presence_retry_accum += delta
	if _presence_retry_accum < 0.2:
		return
	_presence_retry_accum = 0.0
	var now_msec: int = Time.get_ticks_msec()
	var players = get_node_or_null("/root/PlayerManager")
	for i in range(_pending_presence_retries.size() - 1, -1, -1):
		var item: Dictionary = _pending_presence_retries[i]
		if now_msec > int(item["deadline"]):
			_pending_presence_retries.remove_at(i)
			continue
		if players == null:
			continue
		var p = players.get_node_or_null(item["path"] as NodePath)
		if p == null:
			continue
		_apply_presence_config(players, p, int(item["id"]), int(item["number"]), item["outfit"] as Array)
		_pending_presence_retries.remove_at(i)


@rpc("authority", "call_remote", "reliable")
func _configure_presence(id: int, path: NodePath, number: int, outfit: Array) -> void:
	var players = get_node_or_null("/root/PlayerManager")
	if players == null:
		_queue_presence_retry(id, path, number, outfit)
		return
	var p = players.get_node_or_null(path)
	if p == null:
		_queue_presence_retry(id, path, number, outfit)
		return
	_apply_presence_config(players, p, id, number, outfit)


func _lobby_seats() -> Array[int]:
	var seats: Array[int] = []
	var ids := bots.keys()
	var next := 0
	var total: int = _capacity()
	var seat_map = lobby.get("player_order_by_seat") if is_instance_valid(lobby) else null
	for seat in range(total):
		var id: int = -1
		if seat_map is Dictionary and (seat_map as Dictionary).has(seat):
			id = int((seat_map as Dictionary)[seat])
		elif seat_map is Array and seat < (seat_map as Array).size():
			id = int((seat_map as Array)[seat])
		if id < 0 and next < ids.size():
			id = int(ids[next])
			next += 1
		seats.append(id)
	return seats


func seats_for_round(presences: Dictionary) -> Array[int]:
	var seats := match_seats.duplicate()
	for seat in seats.size():
		if not presences.has(seats[seat]):
			seats[seat] = -1
	for id in presences:
		if seats.has(id):
			continue
		var free := seats.find(-1)
		if free < 0:
			seats.append(id)
		else:
			seats[free] = id
	match_seats = seats
	return seats


func _show_lobby_seats() -> void:
	if not is_instance_valid(lobby) or not ("lobby_handler" in lobby):
		return
	var handler = lobby.lobby_handler
	if handler == null or not is_instance_valid(handler) or not ("players" in handler):
		return
	var seat_map = lobby.get("player_order_by_seat")
	var seats := _lobby_seats()
	var highest_bot_seat: int = 0
	for s_i in range(seats.size()):
		if bots.has(seats[s_i]):
			highest_bot_seat = s_i + 1
	if highest_bot_seat > handler.players.size() and Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary:
			var mp_node = (mp as Dictionary).get("node", null)
			if mp_node != null and is_instance_valid(mp_node) and mp_node.has_method("ensure_lobby_seats_ready"):
				mp_node.call("ensure_lobby_seats_ready", lobby, highest_bot_seat)
	for seat in mini(seats.size(), handler.players.size()):
		var slot = handler.players[seat]
		if not is_instance_valid(slot):
			continue
		var human_id: int = -1
		if seat_map is Dictionary and (seat_map as Dictionary).has(seat):
			human_id = int((seat_map as Dictionary)[seat])
		elif seat_map is Array and seat < (seat_map as Array).size():
			human_id = int((seat_map as Array)[seat])
		if human_id > 0 and not bots.has(human_id):
			shown_seats.erase(seat)
			continue
		var id := seats[seat]
		if not bots.has(id):
			if shown_seats.erase(seat) and id < 0:
				slot.visible = false
				slot.process_mode = Node.PROCESS_MODE_DISABLED
				if seat < handler.nametags.size() and is_instance_valid(handler.nametags[seat]):
					handler.nametags[seat].text = ""
			continue
		var outfit: Array = outfits.get(id, ["", "", "blue"])
		if outfit.size() < 3:
			outfit = ["", "", "blue"]
		var appearance := [id, outfit]
		if shown_seats.get(seat) != appearance or not slot.visible:
			var assigner = handler.customization_assigners[seat] if seat < handler.customization_assigners.size() else null
			if is_instance_valid(assigner):
				assigner.assign_hat(outfit[0])
				assigner.assign_glasses(outfit[1])
				assigner.assign_suit_color(outfit[2])
			if seat < handler.nametags.size() and is_instance_valid(handler.nametags[seat]):
				handler.nametags[seat].text = "Bot %d" % bots[id]
			slot.visible = true
			slot.process_mode = Node.PROCESS_MODE_INHERIT
			shown_seats[seat] = appearance


func _create_brain(kind: String, bot_id: int, actor: Node):
	var profile := get_bot_profile(bot_id)
	var bot_num: int = int(bots.get(bot_id, 1))
	var wd = _watchdog_script.new(watchdog_timeout_sec, maxf(2.0, watchdog_timeout_sec + 0.5)) if _watchdog_script != null else null
	match kind:
		"exploding_collar":
			return _parkour_script.ExplodingCollarBrain.new(profile, wd, bot_num) if _parkour_script != null else null
		"escalator_pit":
			return _parkour_script.EscalatorPitBrain.new(profile, wd, bot_num) if _parkour_script != null else null
		"disco_dodge":
			if actor.has_signal("died"):
				actor.died.connect(func(_id):
					if "players_in_shove_proximity" in actor:
						actor.players_in_shove_proximity.clear()
				)
			return _parkour_script.DiscoDodgeBrain.new(profile, wd, bot_num) if _parkour_script != null else null
		"dvd_roomba":
			return _parkour_script.DvdRoombaBrain.new(profile, wd, bot_num) if _parkour_script != null else null
		"train_race":
			return _parkour_script.TrainRaceBrain.new(profile, wd, bot_num) if _parkour_script != null else null
		"junk_platform":
			return _parkour_script.JunkPlatformBrain.new(profile, wd, bot_num) if _parkour_script != null else null
		"scavenger_chairs":
			return _parkour_script.ScavengerChairsBrain.new(profile, wd, bot_num) if _parkour_script != null else null
		"manufacture_gun":
			return _coop_script.ManufactureGunBrain.new(profile, wd, bot_num) if _coop_script != null else null
		"forklift_certified":
			return _coop_script.ForkliftCertifiedBrain.new(profile, wd, bot_num) if _coop_script != null else null
		"spine_breaker":
			return _coop_script.SpineBreakerBrain.new(profile, wd, bot_num) if _coop_script != null else null
		"chisel_gauntlet":
			return _puzzle_script.ChiselGauntletBrain.new(profile, wd, bot_num) if _puzzle_script != null else null
		"burn_recycle":
			return _puzzle_script.BurnRecycleBrain.new(profile, wd, bot_num) if _puzzle_script != null else null
		"green_pea":
			actor.set_process_unhandled_input(false)
			return _puzzle_script.GreenPeaBrain.new(profile, wd, bot_num) if _puzzle_script != null else null
		"smoke_break":
			actor.set_process(false)
			return _puzzle_script.SmokeBreakBrain.new(profile, wd, bot_num) if _puzzle_script != null else null
		"duck_hunt_duck":
			return _asym_script.DuckHuntDuckBrain.new(profile, wd, bot_num) if _asym_script != null else null
		"duck_hunt_hunter":
			actor.set_process_input(false)
			return _asym_script.DuckHuntHunterBrain.new(profile, wd, bot_num) if _asym_script != null else null
		"knife_office":
			return _asym_script.KnifeOfficeBrain.new(profile, wd, bot_num) if _asym_script != null else null
	return null


func _process(_delta: float) -> void:
	if is_instance_valid(lobby) and is_instance_valid(panel):
		_lobby_ui_accum += _delta
		if _lobby_ui_accum >= 0.25:
			_lobby_ui_accum = 0.0
			var editable := _can_edit()
			var handler_active: bool = ("lobby_handler" in lobby) and is_instance_valid(lobby.lobby_handler) and bool(lobby.lobby_handler.active)
			panel.visible = handler_active and not bool(lobby.loading) and (editable or not bots.is_empty())
			if panel.visible and (not bots.is_empty() or not shown_seats.is_empty()):
				_show_lobby_seats()
			var space := _has_space()
			if is_instance_valid(add_button):
				add_button.visible = editable
			if is_instance_valid(fill_button):
				fill_button.visible = editable
			if is_instance_valid(clear_button):
				clear_button.visible = editable
			if is_instance_valid(default_diff_button):
				default_diff_button.visible = editable
			if editable:
				if is_instance_valid(add_button):
					add_button.disabled = not space
				if is_instance_valid(fill_button):
					fill_button.disabled = not space
				if is_instance_valid(clear_button):
					clear_button.disabled = bots.is_empty()
				_refresh_default_diff_button()
	if not bots.is_empty() and is_instance_valid(game) and not _is_connected_server():
		_step_remote_bot_interpolation(_delta)
	if bots.is_empty() or not is_instance_valid(game) or not _is_connected_server():
		return
	var im = game.get("intermission_manager")
	if im != null and is_instance_valid(im):
		var brief = im.get("screen_briefing")
		if brief != null and is_instance_valid(brief) and brief.active and not brief.all_ready:
			_brief_ready_accum += _delta
			if _brief_ready_accum >= 0.25:
				_brief_ready_accum = 0.0
				for id in bots:
					if not brief.players_ready.has(id) or brief.players_ready.get(id, false) == false:
						brief.set_ready_rpc.rpc(id, true)

	# Re-apply desired inputs after vanilla _process frames so host keyboard/DynamicInput never zeroes bot movement.
	for entry in tracked_actors:
		var actor: Node = entry.get("actor", null)
		if actor == null or not is_instance_valid(actor):
			continue
		if actor.has_meta(&"mpgm_bots_brain"):
			var brain = actor.get_meta(&"mpgm_bots_brain")
			if brain != null and brain.has_method("apply_inputs"):
				brain.apply_inputs(actor)


func _neutralize_bot_cameras(actor: Node) -> bool:
	if actor == null or not is_instance_valid(actor):
		return false
	var cleared_current: bool = false
	var stack: Array[Node] = [actor]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Camera3D:
			var cam := cur as Camera3D
			if cam.current:
				cam.current = false
				cleared_current = true
		elif cur is AudioListener3D:
			var listener := cur as AudioListener3D
			if listener.is_current():
				listener.clear_current()
		for ch in cur.get_children():
			stack.append(ch)
	return cleared_current


func _is_node_inside_bot_actor(node: Node) -> bool:
	var cur: Node = node
	while cur != null:
		if "player_presence" in cur:
			var pres = cur.get("player_presence")
			if pres != null and is_instance_valid(pres) and "network_id" in pres:
				if bots.has(int(pres.get("network_id"))):
					return true
		cur = cur.get_parent()
	return false


func _find_camera_in_player(player: Node) -> Camera3D:
	if player == null or not is_instance_valid(player):
		return null
	for prop in ["local_camera", "camera", "player_camera"]:
		if prop in player:
			var val = player.get(prop)
			if val is Camera3D and is_instance_valid(val):
				return val as Camera3D
	var stack: Array[Node] = [player]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is Camera3D:
			return cur as Camera3D
		for ch in cur.get_children():
			stack.append(ch)
	return null


func _ensure_local_human_camera(mg: Node) -> void:
	if not is_inside_tree() or get_viewport() == null:
		return
	var active_cam := get_viewport().get_camera_3d()
	if active_cam == null or not _is_node_inside_bot_actor(active_cam):
		return
	active_cam.current = false
	var local_id: int = int(multiplayer.get_unique_id()) if (multiplayer != null and multiplayer.has_multiplayer_peer()) else 1
	var search_roots: Array[Node] = []
	if mg != null and is_instance_valid(mg):
		search_roots.append(mg)
	for root_node in search_roots:
		var stack: Array[Node] = [root_node]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if "player_presence" in cur:
				var pres = cur.get("player_presence")
				if pres != null and is_instance_valid(pres) and "network_id" in pres:
					var nid: int = int(pres.get("network_id"))
					if nid == local_id and not bots.has(nid):
						var human_cam := _find_camera_in_player(cur)
						if human_cam != null:
							human_cam.make_current()
							return
			for ch in cur.get_children():
				stack.append(ch)


func _enforce_bot_authority(actor: Node) -> void:
	if actor == null or not is_instance_valid(actor):
		return
	actor.set_multiplayer_authority(1, true)
	var hijacked_cam: bool = _neutralize_bot_cameras(actor)
	var is_srv: bool = _is_connected_server()
	var peers: PackedInt32Array = multiplayer.get_peers() if is_srv else PackedInt32Array()
	var stack: Array[Node] = [actor]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MultiplayerSynchronizer:
			var sync := cur as MultiplayerSynchronizer
			sync.set_multiplayer_authority(1, false)
			sync.public_visibility = false
			sync.public_visibility = true
			if sync.has_method("update_visibility"):
				sync.update_visibility(0)
			if is_srv:
				for peer_id in peers:
					sync.set_visibility_for(int(peer_id), true)
		for ch in cur.get_children():
			stack.append(ch)
	if hijacked_cam and is_instance_valid(game) and "minigame" in game:
		_ensure_local_human_camera(game.minigame)


static func _is_actor_alive(actor: Node) -> bool:
	if "is_dead" in actor and bool(actor.get("is_dead")):
		return false
	if "dead" in actor and typeof(actor.get("dead")) == TYPE_BOOL and bool(actor.get("dead")):
		return false
	if "health" in actor and int(actor.get("health")) <= 0:
		return false
	if "active" in actor and not bool(actor.get("active")):
		return false
	return true


func _bot_sync_interval() -> float:
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary:
			var np = (mp as Dictionary).get("net_perf", null)
			if np != null and np.has_method("get_bot_sync_interval"):
				return float(np.call("get_bot_sync_interval", 0.066))
	return 0.066


func _broadcast_bot_poses_batch(force_all: bool = false) -> void:
	if not _is_connected_server() or tracked_actors.is_empty():
		return
	if multiplayer.get_peers().is_empty():
		return
	var batch: Array = []
	for entry in tracked_actors:
		var actor: Node = entry.get("actor", null)
		if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
			continue
		if not (actor is Node3D):
			continue
		var presence = actor.get("player_presence") if "player_presence" in actor else null
		if presence == null or not is_instance_valid(presence) or not ("network_id" in presence):
			continue
		var nid: int = int(presence.get("network_id"))
		if not bots.has(nid):
			continue
		var a3: Node3D = actor as Node3D
		var pos: Vector3 = a3.global_position
		var vis = actor.get("visuals") if "visuals" in actor else null
		var yaw: float = (vis as Node3D).rotation.y if (vis is Node3D and is_instance_valid(vis)) else a3.rotation.y
		var has_vis: bool = vis is Node3D and is_instance_valid(vis)
		var alive: bool = _is_actor_alive(actor)
		var vel: Vector3 = actor.get("velocity") as Vector3 if ("velocity" in actor and actor.get("velocity") is Vector3) else Vector3.ZERO
		var moving: bool = Vector2(vel.x, vel.z).length_squared() > 0.09
		var crouching: bool = "is_crouching" in actor and bool(actor.get("is_crouching"))
		var flags: int = (1 if alive else 0) | (2 if moving else 0) | (4 if crouching else 0)
		var ratio: float = -1.0
		if "path_follow_3d" in actor:
			var pf = actor.get("path_follow_3d")
			if pf != null and is_instance_valid(pf) and "progress_ratio" in pf:
				ratio = float(pf.get("progress_ratio"))
		var iid: int = actor.get_instance_id()
		if not force_all and _last_sent_bot_poses.has(iid):
			var prev: Array = _last_sent_bot_poses[iid] as Array
			var prev_pos: Vector3 = prev[0] as Vector3
			if prev_pos.distance_squared_to(pos) < 0.0004 and absf(angle_difference(float(prev[1]), yaw)) < 0.025 and int(prev[2]) == flags and absf(float(prev[3]) - ratio) < 0.002:
				continue
		_last_sent_bot_poses[iid] = [pos, yaw, flags, ratio]
		batch.append([actor.get_path(), pos, yaw, has_vis, flags, ratio, nid])
	if not batch.is_empty():
		_sync_bot_poses.rpc(batch)


func _find_tracked_actor_by_nid(nid: int) -> Node:
	if nid <= 0:
		return null
	for entry in tracked_actors:
		var actor: Node = entry.get("actor", null)
		if actor == null or not is_instance_valid(actor) or not actor.is_inside_tree():
			continue
		if "player_presence" in actor:
			var pres = actor.get("player_presence")
			if pres != null and is_instance_valid(pres) and "network_id" in pres and int(pres.get("network_id")) == nid:
				return actor
	return null


@rpc("authority", "call_remote", "unreliable_ordered")
func _sync_bot_poses(batch: Array) -> void:
	if _is_connected_server() or not is_inside_tree():
		return
	var root: Window = get_tree().root if get_tree() != null else null
	if root == null:
		return
	for item in batch:
		if not (item is Array) or (item as Array).size() < 6:
			continue
		var arr: Array = item as Array
		var node: Node = root.get_node_or_null(arr[0] as NodePath)
		if (node == null or not is_instance_valid(node)) and arr.size() >= 7:
			node = _find_tracked_actor_by_nid(int(arr[6]))
		if node == null or not is_instance_valid(node) or not (node is Node3D):
			continue
		if node.get_multiplayer_authority() != 1:
			_enforce_bot_authority(node)
		var pos: Vector3 = arr[1] as Vector3
		var yaw: float = float(arr[2])
		var has_vis: bool = bool(arr[3])
		var raw_flags = arr[4]
		var alive: bool = true
		var moving: bool = false
		var crouching: bool = false
		if raw_flags is int:
			var f: int = int(raw_flags)
			alive = (f & 1) != 0
			moving = (f & 2) != 0
			crouching = (f & 4) != 0
		else:
			alive = bool(raw_flags)
		var ratio: float = float(arr[5])
		var n3: Node3D = node as Node3D
		if node.has_method("mpgm_apply_remote_bot_pose"):
			if "is_crouching" in node:
				node.set("is_crouching", crouching)
			var is_first_snap: bool = not _remote_bot_targets.has(node.get_instance_id())
			node.call("mpgm_apply_remote_bot_pose", pos, yaw, moving, alive, is_first_snap, 1.0 if is_first_snap else 0.35)
		elif ratio >= 0.0 and "path_follow_3d" in node:
			var pf = node.get("path_follow_3d")
			if pf != null and is_instance_valid(pf) and "progress_ratio" in pf:
				pf.set("progress_ratio", ratio)
		elif n3.global_position.distance_squared_to(pos) > 6.25:
			n3.global_position = pos
		if alive and not n3.visible:
			n3.visible = true
		if alive and has_vis and "visuals" in node:
			var vis = node.get("visuals")
			if vis is Node3D and is_instance_valid(vis) and not (vis as Node3D).visible:
				(vis as Node3D).visible = true
		if alive and node.has_method("mpgm_ensure_bot_visible"):
			node.call("mpgm_ensure_bot_visible")
		n3.set_meta(&"_mpgm_bot_rpc_managed", true)
		_remote_bot_targets[node.get_instance_id()] = {
			"node": n3,
			"pos": pos,
			"yaw": yaw,
			"has_vis": has_vis,
			"alive": alive,
			"moving": moving,
			"crouching": crouching,
			"ratio": ratio,
		}


func _step_remote_bot_interpolation(delta: float) -> void:
	if _remote_bot_targets.is_empty() or delta <= 0.0:
		return
	var t: float = 1.0 - exp(-18.0 * minf(delta, 0.1))
	var stale_keys: Array = []
	for id_key in _remote_bot_targets.keys():
		var row: Dictionary = _remote_bot_targets[id_key] as Dictionary
		var n3 = row.get("node", null)
		if n3 == null or not is_instance_valid(n3) or not (n3 as Node).is_inside_tree():
			stale_keys.append(id_key)
			continue
		var node3d: Node3D = n3 as Node3D
		if node3d.has_method("mpgm_apply_remote_bot_pose"):
			node3d.call(
				"mpgm_apply_remote_bot_pose",
				row["pos"] as Vector3,
				float(row["yaw"]),
				bool(row.get("moving", false)),
				bool(row.get("alive", true)),
				false,
				t
			)
		elif float(row.get("ratio", -1.0)) < 0.0:
			var target_pos: Vector3 = row["pos"] as Vector3
			if node3d.global_position.distance_squared_to(target_pos) > 0.0001:
				node3d.global_position = node3d.global_position.lerp(target_pos, t)
			var target_yaw: float = float(row["yaw"])
			if bool(row.get("has_vis", false)) and "visuals" in node3d:
				var vis = node3d.get("visuals")
				if vis is Node3D and is_instance_valid(vis):
					(vis as Node3D).rotation.y = lerp_angle((vis as Node3D).rotation.y, target_yaw, t)
			else:
				node3d.rotation.y = lerp_angle(node3d.rotation.y, target_yaw, t)
	for sk in stale_keys:
		_remote_bot_targets.erase(sk)


func _physics_process(delta: float) -> void:
	_process_presence_retries(delta)
	if not is_instance_valid(game):
		_remote_bot_targets.clear()
		_last_sent_bot_poses.clear()
		_last_minigame_iid = 0
		return
	if bots.is_empty():
		return
	var is_srv := _is_connected_server()
	var mg: Node = game.minigame if ("minigame" in game and is_instance_valid(game.minigame)) else null
	var cur_mg_iid: int = mg.get_instance_id() if mg != null else 0
	if cur_mg_iid != _last_minigame_iid:
		_last_minigame_iid = cur_mg_iid
		_last_sent_bot_poses.clear()
		_remote_bot_targets.clear()

	for i in range(tracked_actors.size() - 1, -1, -1):
		var entry: Dictionary = tracked_actors[i]
		var actor: Node = entry.get("actor", null)
		if actor == null or not is_instance_valid(actor):
			tracked_actors.remove_at(i)
			continue
		if not actor.is_inside_tree():
			continue
		var presence = actor.get("player_presence") if "player_presence" in actor else null
		if presence == null or not is_instance_valid(presence) or not ("network_id" in presence):
			continue
		var nid: int = int(presence.get("network_id"))
		if not bots.has(nid):
			continue

		if actor.get_multiplayer_authority() != 1 or not actor.has_meta(&"_mpgm_bot_auth_synced"):
			_enforce_bot_authority(actor)
			actor.set_meta(&"_mpgm_bot_auth_synced", true)
		var kind: String = str(entry.get("kind", ""))
		if PHYSICS_ENABLED_KINDS.has(kind) and actor.is_physics_processing() != is_srv:
			actor.set_physics_process(is_srv)

		if not is_srv or mg == null:
			continue

		if not actor.has_meta(&"mpgm_bots_brain"):
			var brain = _create_brain(kind, nid, actor)
			if brain == null:
				continue
			actor.set_meta(&"mpgm_bots_brain", brain)
		var brain = actor.get_meta(&"mpgm_bots_brain")
		if brain != null:
			brain.tick(actor, mg, delta)

	if mg != null and not bots.is_empty():
		_bot_camera_check_accum += delta
		if _bot_camera_check_accum >= 0.25:
			_bot_camera_check_accum = 0.0
			_ensure_local_human_camera(mg)

	if is_srv and mg != null and not bots.is_empty() and not multiplayer.get_peers().is_empty():
		_bot_pose_sync_accum += delta
		_bot_pose_heartbeat += delta
		if _bot_pose_sync_accum >= _bot_sync_interval():
			_bot_pose_sync_accum = 0.0
			var force_hb: bool = _bot_pose_heartbeat >= 1.0
			if force_hb:
				_bot_pose_heartbeat = 0.0
			_broadcast_bot_poses_batch(force_hb)


func _restore_singleplayer() -> void:
	if owns_singleplayer:
		var g = get_node_or_null("/root/Globals")
		if g != null:
			g.allow_singleplayer = original_singleplayer
		owns_singleplayer = false


func _reset() -> void:
	if reserved_room > 0 and _is_connected_server():
		var net = _network()
		var backend = net.active_backend if net != null else null
		if backend != null and "lobby_id" in backend and int(backend.lobby_id) == reserved_room and _steam() != null:
			_steam().setLobbyMemberLimit(backend.lobby_id, _configured_max_players())
	reserved_room = 0
	_roster_synced_from_server = false
	_last_minigame_iid = 0
	tracked_actors.clear()
	_remote_bot_targets.clear()
	_last_sent_bot_poses.clear()
	_pending_presence_retries.clear()
	_presence_retry_accum = 0.0
	_bot_pose_sync_accum = 0.0
	_bot_pose_heartbeat = 0.0
	shown_seats.clear()
	match_seats.clear()
	_restore_singleplayer()
	bots.clear()
	outfits.clear()
	bot_difficulties.clear()
	_publish_meta()
	game = null
	lobby = null
