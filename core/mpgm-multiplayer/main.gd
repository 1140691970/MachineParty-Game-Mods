extends Node

## MPGM Multiplayer Capacity (多人联机扩容底座 · 默认 12 人，按实际人数自动适配)
## Powered by MachineParty-Overtime's proven architecture:
## - Clones the real vanilla lobby players (preserving baked Armature offsets)
## - Clones the real vanilla rusted chairs from `lobby environment1` with exact row offsets
## - Smoothly adjusts Lobby Camera3D for the 12-seat lobby while minigames & intermissions adapt to live player count
## - Overrides intermission_briefing_screen.gd, intermission_score_screen.gd, and
##   user_container_order_manager.gd so ALL 2–12 players' names, scores, and ready states
##   render cleanly on both the loading/briefing screen and the 3D scoreboard!

const MOD_ID := "mpgm-multiplayer"
const MOD_VERSION := "0.0.5"
const META_KEY := &"mpgm_multiplayer"
const LOBBY_SCRIPT := "res://scenes/lobby/scripts/lobby_scene.gd"

const MULTIPLAYER_OVERRIDES := {
	"res://modules/multiplayer/backends/enet_backend.gd": "override_enet_backend.gd",
	"res://modules/multiplayer/backends/steam_backend.gd": "override_steam_backend.gd",
	"res://modules/multiplayer_lobby/components/lobby_handler/lobby_handler.gd": "override_lobby_handler.gd",
	"res://scenes/lobby/scripts/lobby_scene.gd": "override_lobby_scene.gd",
	"res://modules/multiplayer_lobby/multiplayer_menu.gd": "override_multiplayer_menu.gd",
	"res://minigames/intermission_new/components/intermission_briefing_screen.gd": "override_briefing.gd",
	"res://minigames/intermission_new/components/intermission_score_screen.gd": "override_score_screen.gd",
	"res://minigames/intermission_new/components/user_container_order_manager.gd": "override_order_manager.gd",
	"res://scripts/components/character customization/customization_assigner.gd": "override_customization.gd",
	"res://modules/state_machine/StateMachine.gd": "official_games/override_state_machine.gd",
	"res://minigames/shared/states/round_state.gd": "official_games/override_round_state.gd",
	"res://minigames/shared/states/player_marker_state.gd": "official_games/override_player_marker_state.gd",
	"res://minigames/exploding_collar_race/scripts/exploding_collar_race.gd": "official_games/override_exploding_collar_race.gd",
	"res://minigames/exploding_collar_race/components/player/scripts/exploding_collar_race_player.gd": "official_games/override_exploding_collar_race_player.gd",
	"res://minigames/disco_dodge/scrips/disco_dodge.gd": "official_games/override_disco_dodge.gd",
	"res://minigames/disco_dodge/components/player/scripts/disco_dodge_player.gd": "official_games/override_disco_dodge_player.gd",
	"res://minigames/dvd_roomba/scripts/dvd_roomba.gd": "official_games/override_dvd_roomba.gd",
	"res://minigames/dvd_roomba/components/player/scripts/dvd_roomba_player.gd": "official_games/override_dvd_roomba_player.gd",
	"res://minigames/train_race/scripts/train_race.gd": "official_games/override_train_race.gd",
	"res://minigames/train_race/components/player/scripts/train_race_player.gd": "official_games/override_train_race_player.gd",
	"res://minigames/scavenger_chairs/components/player/scripts/scavanger_chairs_player.gd": "official_games/override_scavenger_chairs_player.gd",
	"res://minigames/chisel_gauntlet_multiplayer/scripts/chisel_gauntlet.gd": "official_games/override_chisel_gauntlet.gd",
	"res://minigames/chisel_gauntlet_multiplayer/components/player/scripts/chisel_gauntlet_player.gd": "official_games/override_chisel_gauntlet_player.gd",
	"res://minigames/chisel_gauntlet_multiplayer/components/player/components/interaction_handler/interaction_handler.gd": "official_games/override_chisel_interaction_handler.gd",
	"res://minigames/chisel_gauntlet_multiplayer/states/round_eliminate.gd": "official_games/override_chisel_round_eliminate.gd",
	"res://minigames/junk_platform/scripts/junk_platform.gd": "official_games/override_junk_platform.gd",
	"res://minigames/junk_platform/scripts/junk_handler.gd": "official_games/override_junk_handler.gd",
	"res://minigames/junk_platform/scripts/junk_platform_compactor.gd": "official_games/override_junk_compactor.gd",
	"res://minigames/junk_platform/components/junk_cube_rigidbody/junk_platform_cube_rigidbody.gd": "official_games/override_junk_cube.gd",
	"res://minigames/junk_platform/components/player/scripts/junk_platform_player.gd": "official_games/override_junk_player.gd",
	"res://minigames/green_pea/scripts/green_pea.gd": "official_games/override_green_pea.gd",
	"res://minigames/green_pea/components/coach_handler/green_pea_coach.gd": "official_games/override_green_pea_coach.gd",
	"res://minigames/green_pea/components/coach_handler/coach_handler.gd": "official_games/override_green_pea_coach_handler.gd",
	"res://minigames/smoke_break/scripts/smoke_break.gd": "official_games/override_smoke_break.gd",
	"res://minigames/smoke_break/scripts/smoke_break_trolley.gd": "official_games/override_smoke_break_trolley.gd",
	"res://minigames/smoke_break/components/player/scripts/smoke_break_player.gd": "official_games/override_smoke_break_player.gd",
	"res://minigames/smoke_break/components/player/scripts/smoke_break_player_anim_handler.gd": "official_games/override_smoke_break_anim_handler.gd",
	"res://minigames/smoke_break/states/round_play_state.gd": "official_games/override_smoke_break_round_play.gd",
	"res://minigames/smoke_break/states/round_end_state.gd": "official_games/override_smoke_break_round_end.gd",
	"res://minigames/escalator_pit/scripts/escalator_pit.gd": "official_games/override_escalator_pit.gd",
	"res://minigames/escalator_pit/components/player/scripts/escalator_pit_player.gd": "official_games/override_escalator_pit_player.gd",
	"res://minigames/burn_recycle/scripts/burn_recycle.gd": "official_games/override_burn_recycle.gd",
	"res://minigames/burn_recycle/components/player/burn_recycle_player.gd": "official_games/override_burn_recycle_player.gd",
	"res://minigames/forklift_certified/scripts/forklift_certified.gd": "official_games/override_forklift_certified.gd",
	"res://minigames/forklift_certified/components/delivery_area/forklift_certified_delivery_area.gd": "official_games/override_forklift_delivery_area.gd",
	"res://minigames/forklift_certified/scripts/crate_manager.gd": "official_games/override_crate_manager.gd",
	"res://minigames/manufacture_gun/scripts/manufacture_gun.gd": "official_games/override_manufacture_gun.gd",
	"res://minigames/manufacture_gun/components/player/scripts/manufacture_gun_player.gd": "official_games/override_manufacture_gun_player.gd",
	"res://minigames/manufacture_gun/components/workstation/scripts/manufacture_gun_workstation.gd": "official_games/override_manufacture_gun_workstation.gd",
	"res://minigames/spine_breaker/scripts/spine_breaker.gd": "official_games/override_spine_breaker.gd",
	"res://minigames/spine_breaker/components/device/spine_breaker_device.gd": "official_games/override_spine_breaker_device.gd",
	"res://minigames/spine_breaker/components/device/states/follow_state.gd": "official_games/override_spine_breaker_follow_state.gd",
	"res://minigames/spine_breaker/components/device/states/thrown_state.gd": "official_games/override_spine_breaker_thrown_state.gd",
	"res://minigames/spine_breaker/components/device/states/attached_state.gd": "official_games/override_spine_breaker_attached_state.gd",
	"res://minigames/spine_breaker/components/device/states/break_spine_state.gd": "official_games/override_spine_breaker_break_state.gd",
	"res://minigames/spine_breaker/components/player/scripts/spine_breaker_player.gd": "official_games/override_spine_breaker_player.gd",
	"res://minigames/duck_hunt/scripts/duck_hunt.gd": "official_games/override_duck_hunt.gd",
	"res://minigames/duck_hunt/components/hunter_player/scripts/hunter_player.gd": "official_games/override_duck_hunt_hunter.gd",
	"res://minigames/duck_hunt/components/duck_player/scripts/duck_player.gd": "official_games/override_duck_hunt_duck.gd",
	"res://minigames/knife_at_the_office/scripts/knife_at_the_office.gd": "official_games/override_knife_at_the_office.gd",
	"res://minigames/knife_at_the_office/components/player/scripts/knife_at_the_office_player.gd": "official_games/override_knife_player.gd",
	"res://minigames/knife_at_the_office/components/countdown_handler/countdown_handler.gd": "official_games/override_knife_countdown.gd",
}

const MIN_PLAYERS := 8
const MAX_SUPPORTED_PLAYERS := 12
const DEFAULT_MAX_PLAYERS := 12

var _loader = null
var _mod_dir: String = ""
var _spawn_topup: GDScript = null
var _net_perf: GDScript = null
var _remote_smoother_script: GDScript = null
var _remote_smoother = null
var _score_balancer: GDScript = null
var _custom_preloader_script: GDScript = null
var _custom_preloader = null
var max_players: int = DEFAULT_MAX_PLAYERS
var allowed_presets: Array = [12]

var _lobby: Node = null

var _base_seat_count: int = 4
var _base_positions: Array = []
var _base_rotations: Array = []
var _base_scales: Array = []
var _base_global_xforms: Array = []
var _extra_players: Array = []
var _chair_rows: Dictionary = {} # row_idx (1..3) -> Node3D holder (used for <= 8P)
var _orig_chairs: Array = []
var _orig_chair_pos: Array = []
var _orig_chair_rot: Array = []
var _orig_chair_scale: Array = []
var _seat_chairs: Array = []
var _seat_chair_pos: Array = []
var _seat_chair_rot: Array = []
var _seat_chair_scale: Array = []
var _seat_chair_global_xforms: Array = []
var _seat_pivots: Array = []
var _stagger_chairs: Array = []
var _orig_env_nodes: Array = []
var _orig_cam_pos: Vector3 = Vector3.ZERO
var _orig_cam_fov: float = 75.0
var _cam_saved: bool = false
var _steam_synced_lobby_id: int = 0
var _steam_synced_limit: int = 0
var _watch_accum: float = 0.0
var _seats_synced_target: int = 0
var _syncing_seats: bool = false
var _last_connected_sig: String = ""
var _active_minigame: Node = null
var _minigame_load_started_msec: int = 0
var _load_gate_accum: float = 0.0


func _mod_init(loader) -> void:
	_loader = loader
	_mod_dir = str(loader.dir_of(MOD_ID)) if loader.has_method("dir_of") else ""
	_load_config()
	_load_spawn_topup()
	_load_net_perf()
	_load_remote_smoother()
	_load_score_balancer()
	_load_custom_preloader()
	_publish_meta(loader)
	_install_ui_overrides(loader)
	if loader.has_method("on_scene_script"):
		loader.on_scene_script(LOBBY_SCRIPT, _on_lobby_entered)
	if loader.has_method("on_node_added"):
		loader.on_node_added(_on_node_added)
	if loader.has_method("note"):
		loader.note("%s: initialized (max_players=%d, presets=%s)" % [MOD_ID, max_players, str(allowed_presets)])


func _install_ui_overrides(loader) -> void:
	if loader == null or not loader.has_method("override_script_rel"):
		return
	for res_path in MULTIPLAYER_OVERRIDES:
		if loader.override_script_rel(MOD_ID, res_path, MULTIPLAYER_OVERRIDES[res_path]):
			var replacement := ResourceLoader.get_cached_ref(res_path) as GDScript
			if replacement != null and replacement.get_base_script() != null:
				var hub_raw = Engine.get_meta("_mpm_custom_minigames_hub", {})
				if hub_raw is Dictionary:
					var hub: Dictionary = hub_raw as Dictionary
					if not hub.has("cached_overrides") or not (hub["cached_overrides"] is Dictionary):
						hub["cached_overrides"] = {}
					(hub["cached_overrides"] as Dictionary)[replacement.get_base_script()] = replacement


func _mod_ready(_loader) -> void:
	_patch_network_manager_runtime()
	_apply_network_capacity()
	var net = _network()
	if net != null:
		if net.has_signal("on_server_created") and not net.on_server_created.is_connected(_on_server_created):
			net.on_server_created.connect(_on_server_created)
		if net.has_signal("on_peer_disconnected") and not net.on_peer_disconnected.is_connected(_on_peer_disconnected):
			net.on_peer_disconnected.connect(_on_peer_disconnected)


func _patch_network_manager_runtime() -> void:
	var globals = get_node_or_null("/root/Globals")
	if globals != null and ("game_version" in globals):
		var gv: String = str(globals.get("game_version"))
		var ot_idx: int = gv.find("+overtime-")
		if ot_idx >= 0:
			gv = gv.substr(0, ot_idx)
		var existing_idx: int = gv.find("+mpgm-")
		if existing_idx >= 0:
			gv = gv.substr(0, existing_idx)
		globals.set("game_version", gv + "+mpgm-" + MOD_VERSION)

	var net = _network()
	if net == null:
		return
	if "_mp8_no_topup" in net:
		net.set("_mp8_no_topup", true)
	var tree := get_tree()
	if tree != null and net.has_method("_mp8_on_node_added"):
		var cb := Callable(net, "_mp8_on_node_added")
		if tree.node_added.is_connected(cb):
			tree.node_added.disconnect(cb)
	if multiplayer != null:
		if net.has_method("_mp8_on_raw_peer_connected"):
			var c_cb := Callable(net, "_mp8_on_raw_peer_connected")
			if multiplayer.peer_connected.is_connected(c_cb):
				multiplayer.peer_connected.disconnect(c_cb)
		if net.has_method("_mp8_on_raw_peer_disconnected"):
			var d_cb := Callable(net, "_mp8_on_raw_peer_disconnected")
			if multiplayer.peer_disconnected.is_connected(d_cb):
				multiplayer.peer_disconnected.disconnect(d_cb)
	var guard: Node = (net as Node).get_node_or_null("MP8LobbySizeGuard") if net is Node else null
	if guard != null:
		if guard is Timer:
			(guard as Timer).stop()
		guard.queue_free()


func _on_peer_disconnected(network_id: int) -> void:
	if not _is_connected_server():
		return
	if _active_minigame == null or not is_instance_valid(_active_minigame):
		return
	if bool(_active_minigame.get("is_all_player_loaded")):
		return
	if "players_loaded" in _active_minigame and _active_minigame.players_loaded is Array:
		(_active_minigame.players_loaded as Array).erase(network_id)
	_recheck_minigame_load_gate(_active_minigame, false)


static func _is_bot_peer_id(nid: int) -> bool:
	if nid >= 2147480000 or nid < 0:
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var bm = Engine.get_meta(&"mpgm_bots")
		if bm is Dictionary:
			var bots_dict = (bm as Dictionary).get("bots", null)
			if bots_dict is Dictionary and (bots_dict as Dictionary).has(nid):
				return true
	return false


func _recheck_minigame_load_gate(mg: Node, force_timeout: bool = false) -> void:
	if not _is_connected_server():
		return
	if mg == null or not is_instance_valid(mg) or not mg.is_inside_tree():
		return
	if bool(mg.get("is_all_player_loaded")) or not mg.has_method("all_players_loaded"):
		return
	if not ("players_loaded" in mg) or not (mg.players_loaded is Array):
		return
	var pm = get_node_or_null("/root/PlayerManager")
	if pm == null or not ("player_presences" in pm) or not (pm.player_presences is Dictionary):
		return
	var presences: Dictionary = pm.player_presences as Dictionary
	var loaded: Array = mg.players_loaded as Array
	var active_peers := {1: true}
	if multiplayer != null and multiplayer.has_multiplayer_peer():
		for pid in multiplayer.get_peers():
			active_peers[int(pid)] = true
	var missing_humans: int = 0
	for raw_id in presences.keys():
		var nid: int = int(raw_id)
		var pres = presences[raw_id]
		if pres != null and is_instance_valid(pres) and bool(pres.get("debug_player")):
			continue
		if _is_bot_peer_id(nid):
			if not loaded.has(raw_id) and not loaded.has(nid):
				loaded.append(raw_id)
			continue
		if not active_peers.has(nid):
			continue
		if not loaded.has(raw_id) and not loaded.has(nid):
			missing_humans += 1
	if missing_humans == 0 or (force_timeout and not loaded.is_empty()):
		if force_timeout and missing_humans > 0:
			for raw_id in presences.keys():
				var nid2: int = int(raw_id)
				var pres2 = presences[raw_id]
				if pres2 != null and is_instance_valid(pres2) and bool(pres2.get("debug_player")):
					continue
				if not loaded.has(raw_id) and not loaded.has(nid2):
					loaded.append(raw_id)
		mg.call("all_players_loaded")


func _on_server_created() -> void:
	_apply_network_capacity()
	_ensure_seat_map_size(maxi(_base_seat_count, max_players))
	call_deferred("_sync_lobby_3d_seats")


func _load_config() -> void:
	max_players = MAX_SUPPORTED_PLAYERS
	allowed_presets = [MAX_SUPPORTED_PLAYERS]
	if _mod_dir.is_empty():
		return
	var cfg_path: String = _mod_dir.path_join("config.json")
	if not FileAccess.file_exists(cfg_path):
		_save_config()
		return
	var text: String = FileAccess.get_file_as_string(cfg_path)
	var parsed = JSON.parse_string(text)
	var needs_upgrade := true
	if parsed is Dictionary:
		var d: Dictionary = parsed
		var file_max: int = int(d.get("max_players", 0))
		var raw_presets = d.get("allowed_presets", [])
		var presets_ok: bool = (
			raw_presets is Array
			and (raw_presets as Array).size() == 1
			and int((raw_presets as Array)[0]) == MAX_SUPPORTED_PLAYERS
		)
		needs_upgrade = (file_max != MAX_SUPPORTED_PLAYERS or not presets_ok)
	if needs_upgrade:
		_save_config()


func _save_config() -> void:
	if _mod_dir.is_empty():
		return
	var cfg_path: String = _mod_dir.path_join("config.json")
	var f := FileAccess.open(cfg_path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify({
		"max_players": max_players,
		"allowed_presets": allowed_presets,
	}, "  "))
	f.close()


func _load_spawn_topup() -> void:
	if _mod_dir.is_empty():
		return
	var p: String = _mod_dir.path_join("spawn_topup.gd")
	if not FileAccess.file_exists(p):
		return
	var src: String = FileAccess.get_file_as_string(p)
	if src.is_empty():
		return
	var script := GDScript.new()
	script.source_code = src
	if script.reload() == OK:
		_spawn_topup = script


func _load_net_perf() -> void:
	if _mod_dir.is_empty():
		return
	var p: String = _mod_dir.path_join("net_perf_optimizer.gd")
	if not FileAccess.file_exists(p):
		return
	var src: String = FileAccess.get_file_as_string(p)
	if src.is_empty():
		return
	var script := GDScript.new()
	script.source_code = src
	if script.reload() == OK:
		_net_perf = script


func _load_remote_smoother() -> void:
	if _mod_dir.is_empty():
		return
	var p: String = _mod_dir.path_join("remote_sync_smoother.gd")
	if not FileAccess.file_exists(p):
		return
	var src: String = FileAccess.get_file_as_string(p)
	if src.is_empty():
		return
	var script := GDScript.new()
	script.source_code = src
	if script.reload() == OK:
		_remote_smoother_script = script
		_remote_smoother = _remote_smoother_script.new()


func _load_score_balancer() -> void:
	if _mod_dir.is_empty():
		return
	var p: String = _mod_dir.path_join("score_balancer.gd")
	if not FileAccess.file_exists(p):
		return
	var src: String = FileAccess.get_file_as_string(p)
	if src.is_empty():
		return
	var script := GDScript.new()
	script.source_code = src
	if script.reload() == OK:
		_score_balancer = script
		Engine.set_meta(&"mpgm_score_balancer", _score_balancer)


func _load_custom_preloader() -> void:
	if _mod_dir.is_empty():
		return
	var p: String = _mod_dir.path_join("custom_minigame_preloader.gd")
	if not FileAccess.file_exists(p):
		return
	var src: String = FileAccess.get_file_as_string(p)
	if src.is_empty():
		return
	var script := GDScript.new()
	script.source_code = src
	if script.reload() == OK:
		_custom_preloader_script = script
		_custom_preloader = _custom_preloader_script.new()


func request_custom_preload(slot_id: int) -> bool:
	if _custom_preloader == null:
		return false
	return bool(_custom_preloader.call("request_preload", slot_id, _loader, get_tree()))


func get_snapshot_interval(base_interval: float = 0.05) -> float:
	if _net_perf != null:
		return float(_net_perf.call("get_snapshot_interval", base_interval))
	return base_interval


func get_input_interval(base_interval: float = 0.033) -> float:
	if _net_perf != null:
		return float(_net_perf.call("get_input_interval", base_interval))
	return base_interval


func _publish_meta(loader = null) -> void:
	var api := {
		"node": self,
		"version": MOD_VERSION,
		"max_players": max_players,
		"spawn_topup": _spawn_topup,
		"net_perf": _net_perf,
		"remote_smoother": _remote_smoother,
		"score_balancer": _score_balancer,
		"custom_preloader": _custom_preloader,
		"request_custom_preload": Callable(self, "request_custom_preload"),
		"get_max_players": Callable(self, "get_max_players"),
		"set_max_players": Callable(self, "set_max_players"),
		"get_snapshot_interval": Callable(self, "get_snapshot_interval"),
		"get_input_interval": Callable(self, "get_input_interval"),
		"allowed_presets": allowed_presets,
		"apply_industrial_button": Callable(self, "apply_industrial_button"),
	}
	Engine.set_meta(META_KEY, api)
	if loader != null and loader.has_method("registry"):
		var reg = loader.registry("mpgm_multiplayer")
		if reg is Dictionary:
			(reg as Dictionary).merge(api, true)


func get_max_players() -> int:
	return max_players


func set_max_players(new_limit: int) -> void:
	max_players = clampi(new_limit, MIN_PLAYERS, MAX_SUPPORTED_PLAYERS)
	_steam_synced_limit = 0
	if Engine.has_meta(META_KEY):
		var meta = Engine.get_meta(META_KEY)
		if meta is Dictionary:
			meta["max_players"] = max_players
	_save_config()
	_apply_network_capacity()
	_sync_lobby_3d_seats()
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary and core.get("event_bus") != null:
			core["event_bus"].emit_event("mpgm.capacity_changed", {"max_players": max_players})


func _network():
	return get_node_or_null("/root/NetworkManager")


func _steam():
	return Engine.get_singleton("Steam") if Engine.has_singleton("Steam") else null


func _is_connected_server() -> bool:
	return (
		multiplayer != null
		and multiplayer.has_multiplayer_peer()
		and multiplayer.multiplayer_peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED
		and multiplayer.is_server()
	)


func _bot_count() -> int:
	if Engine.has_meta(&"mpgm_bots"):
		var bm = Engine.get_meta(&"mpgm_bots")
		if bm is Dictionary:
			var bots_dict = (bm as Dictionary).get("bots", null)
			if bots_dict is Dictionary:
				return (bots_dict as Dictionary).size()
	return 0


func _apply_network_capacity() -> void:
	var net = _network()
	if net != null:
		if "_mp8_cap_locked" in net:
			net.set("_mp8_cap_locked", false)
		if "_mp8_cap_want" in net:
			net.set("_mp8_cap_want", max_players)
		if "max_player_count" in net:
			net.max_player_count = max_players
	if net != null and "active_backend" in net and net.active_backend != null:
		var backend = net.active_backend
		if "max_players" in backend:
			backend.max_players = max_players
		var steam = _steam()
		if steam != null and "lobby_id" in backend:
			var lid: int = int(backend.lobby_id)
			if lid > 0 and _is_connected_server():
				var human_count: int = 1
				if "connected_players" in backend and backend.connected_players is Dictionary:
					human_count = maxi(human_count, (backend.connected_players as Dictionary).size())
				if steam.has_method("getNumLobbyMembers"):
					human_count = maxi(human_count, int(steam.call("getNumLobbyMembers", lid)))
				var expected_limit: int = maxi(human_count, max_players)
				if steam.has_method("getLobbyMemberLimit"):
					var cur_limit: int = int(steam.call("getLobbyMemberLimit", lid))
					if cur_limit > 0 and cur_limit < expected_limit:
						_steam_synced_limit = 0
				if lid != _steam_synced_lobby_id or _steam_synced_limit != expected_limit:
					var ok: bool = bool(steam.setLobbyMemberLimit(lid, expected_limit))
					if ok:
						_steam_synced_lobby_id = lid
						_steam_synced_limit = expected_limit


func _connected_players_signature() -> String:
	var net = _network()
	if net == null or not ("active_backend" in net) or net.active_backend == null:
		return ""
	var backend = net.active_backend
	if not ("connected_players" in backend) or not (backend.connected_players is Dictionary):
		return ""
	var cp: Dictionary = backend.connected_players as Dictionary
	var pids: Array = cp.keys()
	pids.sort()
	var parts := PackedStringArray()
	for pid in pids:
		var info = cp[pid]
		var pname: String = ""
		var is_dbg: bool = false
		if info is Dictionary:
			pname = str((info as Dictionary).get("name", ""))
			is_dbg = bool((info as Dictionary).get("debug", false))
		parts.append("%s:%s:%s" % [str(pid), pname, "1" if is_dbg else "0"])
	return "|".join(parts)


func _desired_visual_seats(requested_min: int = 0) -> int:
	return clampi(maxi(max_players, requested_min), _base_seat_count, MAX_SUPPORTED_PLAYERS)


func _process(delta: float) -> void:
	if _remote_smoother != null:
		_remote_smoother.call("step", delta)
	if _custom_preloader != null:
		_custom_preloader.call("tick", delta)
	if _active_minigame != null and is_instance_valid(_active_minigame) and _active_minigame.is_inside_tree():
		if _net_perf != null and _net_perf.has_method("sample_fps_and_adapt"):
			_net_perf.call("sample_fps_and_adapt", _active_minigame, delta)
		if _is_connected_server() and not bool(_active_minigame.get("is_all_player_loaded")):
			_load_gate_accum += delta
			if _load_gate_accum >= 0.5:
				_load_gate_accum = 0.0
				var elapsed_ms: int = Time.get_ticks_msec() - _minigame_load_started_msec
				_recheck_minigame_load_gate(_active_minigame, elapsed_ms >= 12000)
	elif _active_minigame != null:
		_active_minigame = null
		_load_gate_accum = 0.0
		if _remote_smoother != null:
			_remote_smoother.call("prune_invalid")

	if _lobby == null or not is_instance_valid(_lobby):
		return
	_watch_accum += delta
	if _watch_accum < 0.50:
		return
	_watch_accum = 0.0

	_apply_network_capacity()

	var cur_sig: String = _connected_players_signature()
	if cur_sig != _last_connected_sig:
		_last_connected_sig = cur_sig
		var need_visual: int = _desired_visual_seats()
		if need_visual > _seats_synced_target:
			_sync_lobby_3d_seats(false, need_visual)
		if _lobby.has_method("update_player_list"):
			_lobby.update_player_list()

	var seat_map = _lobby.get("player_order_by_seat")
	var current_size: int = 0
	if seat_map is Dictionary:
		current_size = (seat_map as Dictionary).size()
	elif seat_map is Array:
		current_size = (seat_map as Array).size()
	var target: int = maxi(_base_seat_count, max_players)
	if current_size < target:
		_ensure_seat_map_size(target)
		if Engine.has_meta(&"mpm_core"):
			var core = Engine.get_meta(&"mpm_core")
			if core is Dictionary and core.get("event_bus") != null:
				core["event_bus"].emit_event("mpgm.capacity_changed", {"max_players": max_players})


func _on_node_added(node: Node) -> void:
	if node == null:
		return
	if node is MultiplayerSynchronizer:
		if _net_perf != null:
			_net_perf.call("tune_synchronizer", node)
		if _remote_smoother != null:
			_remote_smoother.call("register_synchronizer", node)
		return
	if node is GPUParticles3D:
		if _active_minigame != null and is_instance_valid(_active_minigame) and _net_perf != null:
			var tier_now: int = int(_net_perf.call("effective_tier"))
			if tier_now >= 2 or bool(_net_perf.call("is_low_end_mode")):
				_net_perf.call_deferred("tune_particles", node, tier_now)
		return
	var sc: Script = node.get_script()
	if sc == null:
		return
	var script_path: String = str(sc.resource_path)
	if script_path.ends_with("multiplayer_menu.gd"):
		call_deferred("_apply_network_capacity")
		if _lobby != node and "lobby_handler" in node:
			_on_lobby_entered(node)
	elif script_path.ends_with("network_manager.gd"):
		call_deferred("_apply_network_capacity")
	elif script_path.ends_with("dialog_message_handler.gd"):
		call_deferred("_mpgm_fix_dialog_wrap", node)
	elif node.has_signal(&"minigame_ready") or node.has_signal(&"player_scores_finalized"):
		if node.has_meta(&"mpgm_minigame_hooked"):
			return
		node.set_meta(&"mpgm_minigame_hooked", true)
		_active_minigame = node
		_minigame_load_started_msec = Time.get_ticks_msec()
		_load_gate_accum = 0.0
		if _spawn_topup != null:
			_spawn_topup.unlock_spawners_now(node)
			_spawn_topup.ensure_minigame_spawns.call_deferred(node)
		if _net_perf != null:
			_net_perf.call_deferred("tune_minigame_subtree", node)
		if _score_balancer != null and node.has_signal(&"player_scores_finalized"):
			call_deferred("_attach_score_balancer", node)


func _mpgm_fix_dialog_wrap(dialog_node: Node) -> void:
	if dialog_node == null or not is_instance_valid(dialog_node):
		return
	var lbl = dialog_node.get("message_label")
	if lbl is Label:
		(lbl as Label).autowrap_mode = TextServer.AUTOWRAP_WORD_SMART


func _attach_score_balancer(minigame_node: Node) -> void:
	if minigame_node == null or not is_instance_valid(minigame_node) or _score_balancer == null:
		return
	var gm = get_node_or_null("/root/GameManager")
	var is_local: bool = gm != null and bool(gm.get("local_game"))
	if not is_local and not _is_connected_server():
		return
	if not minigame_node.has_signal(&"player_scores_finalized"):
		return
	if minigame_node.has_meta(&"mpgm_score_hook_attached") and bool(minigame_node.get_meta(&"mpgm_score_hook_attached")):
		return
	minigame_node.set_meta(&"mpgm_score_hook_attached", true)

	var sig := Signal(minigame_node, &"player_scores_finalized")
	var conns: Array = sig.get_connections()
	for conn_raw in conns:
		if not (conn_raw is Dictionary):
			continue
		var conn: Dictionary = conn_raw as Dictionary
		var cb_raw = conn.get("callable", null)
		if not (cb_raw is Callable):
			continue
		var cb: Callable = cb_raw as Callable
		if not cb.is_valid():
			continue
		var target_obj = cb.get_object()
		if target_obj == self:
			continue
		var flags: int = int(conn.get("flags", 0))
		sig.disconnect(cb)
		sig.connect(func(raw_scores: Dictionary) -> void:
			var out_scores: Dictionary = raw_scores
			if is_instance_valid(minigame_node) and minigame_node.has_method(&"mpgm_override_final_scores"):
				var overridden = minigame_node.call(&"mpgm_override_final_scores", out_scores)
				if overridden is Dictionary:
					out_scores = overridden as Dictionary
			if is_instance_valid(minigame_node) and _score_balancer != null:
				var already_balanced: bool = minigame_node.has_meta(&"mpgm_scores_balanced") and bool(minigame_node.get_meta(&"mpgm_scores_balanced"))
				if already_balanced:
					out_scores = _score_balancer.call("sanitize_scores_dict", out_scores)
				else:
					var live_n: int = out_scores.size() if not out_scores.is_empty() else (int(_net_perf.call("live_player_count")) if _net_perf != null else 4)
					out_scores = _score_balancer.call("normalize_scores_dict", out_scores, live_n, true)
			if cb.is_valid():
				cb.call(out_scores)
		, flags)


func _on_lobby_entered(lobby: Node) -> void:
	_lobby = lobby
	if _remote_smoother != null:
		_remote_smoother.call("clear")
	if _custom_preloader != null:
		_custom_preloader.call("cancel_all")
	_seats_synced_target = 0
	_syncing_seats = false
	_extra_players.clear()
	_base_positions.clear()
	_base_rotations.clear()
	_base_scales.clear()
	_base_global_xforms.clear()
	_chair_rows.clear()
	_orig_chairs.clear()
	_orig_chair_pos.clear()
	_orig_chair_rot.clear()
	_orig_chair_scale.clear()
	_seat_chairs.clear()
	_seat_chair_pos.clear()
	_seat_chair_rot.clear()
	_seat_chair_scale.clear()
	_seat_chair_global_xforms.clear()
	_seat_pivots.clear()
	_stagger_chairs.clear()
	_orig_env_nodes.clear()
	_cam_saved = false
	_steam_synced_lobby_id = 0
	_steam_synced_limit = 0
	_watch_accum = 0.0
	_last_connected_sig = ""
	if Engine.has_meta(META_KEY):
		var meta = Engine.get_meta(META_KEY)
		if meta is Dictionary:
			meta.erase("lobby_panel_mount")
			meta.erase("lobby_panel_sep")
	_apply_network_capacity()
	if lobby.is_node_ready():
		_setup_lobby_capacity()
	elif not lobby.ready.is_connected(_setup_lobby_capacity):
		lobby.ready.connect(_setup_lobby_capacity, CONNECT_ONE_SHOT)


func ensure_lobby_seats_ready(lobby: Node = null, requested_min: int = 0) -> void:
	if _syncing_seats:
		return
	if lobby != null and is_instance_valid(lobby) and _lobby != lobby:
		_on_lobby_entered(lobby)
	if _lobby == null or not is_instance_valid(_lobby):
		return
	var seat_cap: int = maxi(_base_seat_count, max_players)
	var visual_target: int = _desired_visual_seats(requested_min)
	if "lobby_handler" in _lobby and _lobby.lobby_handler != null:
		var handler = _lobby.lobby_handler
		if "players" in handler and handler.players is Array:
			if (handler.players as Array).size() < visual_target or _seats_synced_target < visual_target:
				_sync_lobby_3d_seats(false, visual_target)
	_ensure_seat_map_size(seat_cap)


func _setup_lobby_capacity() -> void:
	_apply_network_capacity()
	_sync_lobby_3d_seats()


func _row_offset_for(row_idx: int, total_seats: int) -> Vector3:
	if total_seats <= 8:
		return Vector3(0.6, 0.0, 5.2) * float(row_idx)
	elif total_seats <= 12:
		match row_idx:
			1:
				return Vector3(0.45, 0.0, 3.6)
			2:
				return Vector3(-0.25, 0.0, 7.2)
			_:
				return Vector3(0.35, 0.0, 3.6 * float(row_idx))
	else:
		match row_idx:
			1:
				return Vector3(0.35, 0.0, 2.7)
			2:
				return Vector3(-0.30, 0.0, 5.4)
			3:
				return Vector3(0.35, 0.0, 8.1)
			_:
				return Vector3(0.35, 0.0, 2.7 * float(row_idx))


func _find_lobby_env(players_parent: Node) -> Node:
	if players_parent == null or players_parent.get_parent() == null:
		return null
	var vp_root: Node = players_parent.get_parent()
	var env := vp_root.get_node_or_null("lobby environment1")
	if env != null:
		return env
	for c in vp_root.get_children():
		var low: String = str(c.name).to_lower()
		if low.contains("environment") or low.contains("lobby"):
			for gc in c.get_children():
				if str(gc.name).to_lower().begins_with("chair"):
					return c
	return null


func _capture_lobby_env(env: Node) -> void:
	if env == null:
		return
	if _orig_chairs.is_empty():
		for c in env.get_children():
			var cname: String = str(c.name)
			if cname.begins_with("MpgmChair"):
				continue
			if c is Node3D and (c as Node3D).visible and cname.to_lower().begins_with("chair"):
				var c3: Node3D = c as Node3D
				_orig_chairs.append(c3)
				_orig_chair_pos.append(c3.position)
				_orig_chair_rot.append(c3.rotation)
				_orig_chair_scale.append(c3.scale)
	if _orig_env_nodes.is_empty():
		for c in env.get_children():
			var cname: String = str(c.name)
			if cname.begins_with("MpgmChair"):
				continue
			if c is Node3D and not cname.to_lower().begins_with("chair"):
				var c3: Node3D = c as Node3D
				_orig_env_nodes.append({
					"node": c3,
					"pos": c3.position,
					"scale": c3.scale,
				})


func _room_width_scale(total_seats: int) -> float:
	if total_seats <= 8:
		return 1.0
	return lerpf(1.08, 1.32, clampf(float(total_seats - 9) / 7.0, 0.0, 1.0))


func _apply_room_width(players_parent: Node, total_seats: int) -> float:
	var env: Node = _find_lobby_env(players_parent)
	if env == null:
		return 1.0
	_capture_lobby_env(env)
	var wide: float = _room_width_scale(total_seats)
	for entry in _orig_env_nodes:
		var node = entry["node"]
		if node is Node3D and is_instance_valid(node):
			var n3: Node3D = node as Node3D
			var orig_pos: Vector3 = entry["pos"] as Vector3
			var orig_scale: Vector3 = entry["scale"] as Vector3
			n3.position = Vector3(orig_pos.x * wide, orig_pos.y, orig_pos.z)
			n3.scale = Vector3(orig_scale.x * wide, orig_scale.y, orig_scale.z)
	return wide


func _restore_vanilla_chairs() -> void:
	for i in range(_orig_chairs.size()):
		var c = _orig_chairs[i]
		if c is Node3D and is_instance_valid(c):
			var c3: Node3D = c as Node3D
			c3.position = _orig_chair_pos[i] as Vector3
			c3.rotation = _orig_chair_rot[i] as Vector3
			c3.scale = _orig_chair_scale[i] as Vector3
			c3.visible = true
	for c in _stagger_chairs:
		if c is Node3D and is_instance_valid(c):
			(c as Node3D).visible = false


func _disable_chair_physics(node: Node, disable_shadows: bool = false) -> void:
	if node == null or not is_instance_valid(node):
		return
	if disable_shadows and node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if node is RigidBody3D:
		var rb: RigidBody3D = node as RigidBody3D
		rb.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rb.freeze = true
		rb.linear_velocity = Vector3.ZERO
		rb.angular_velocity = Vector3.ZERO
		rb.collision_layer = 0
		rb.collision_mask = 0
	elif node is CollisionObject3D:
		var co: CollisionObject3D = node as CollisionObject3D
		co.collision_layer = 0
		co.collision_mask = 0
	for ch in node.get_children():
		_disable_chair_physics(ch, disable_shadows)


func _is_upright_chair(node: Node3D) -> bool:
	if node == null or not is_instance_valid(node):
		return false
	var rx: float = absf(wrapf(node.rotation.x, -PI, PI))
	var rz: float = absf(wrapf(node.rotation.z, -PI, PI))
	return rx < 0.35 and rz < 0.35 and node.global_transform.basis.y.normalized().y > 0.85


func _collect_world_mesh_aabb(node: Node, include_hidden: bool, out_min: Array[float], out_max: Array[float]) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MeshInstance3D:
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi.mesh != null and (include_hidden or mi.visible):
			var aabb: AABB = mi.mesh.get_aabb()
			var xf: Transform3D = mi.global_transform
			for cx in [aabb.position.x, aabb.end.x]:
				for cy in [aabb.position.y, aabb.end.y]:
					for cz in [aabb.position.z, aabb.end.z]:
						var pt: Vector3 = xf * Vector3(cx, cy, cz)
						out_min[0] = minf(out_min[0], pt.x)
						out_min[1] = minf(out_min[1], pt.y)
						out_min[2] = minf(out_min[2], pt.z)
						out_max[0] = maxf(out_max[0], pt.x)
						out_max[1] = maxf(out_max[1], pt.y)
						out_max[2] = maxf(out_max[2], pt.z)
	for child in node.get_children():
		_collect_world_mesh_aabb(child, include_hidden, out_min, out_max)


func _measure_world_aabb(node: Node, include_hidden: bool) -> Dictionary:
	if node == null or not is_instance_valid(node):
		return {"valid": false}
	var mins: Array[float] = [INF, INF, INF]
	var maxs: Array[float] = [-INF, -INF, -INF]
	_collect_world_mesh_aabb(node, include_hidden, mins, maxs)
	if mins[0] == INF or maxs[0] == -INF:
		if node is Node3D:
			var gp: Vector3 = (node as Node3D).global_position
			return {
				"valid": false,
				"min": gp,
				"max": gp,
				"center": gp,
				"size": Vector3(1.15, 1.0, 1.15),
			}
		return {"valid": false}
	var vmin := Vector3(mins[0], mins[1], mins[2])
	var vmax := Vector3(maxs[0], maxs[1], maxs[2])
	return {
		"valid": true,
		"min": vmin,
		"max": vmax,
		"center": (vmin + vmax) * 0.5,
		"size": vmax - vmin,
	}


func _resolve_seat_chairs(handler) -> void:
	if not _seat_chairs.is_empty() or _base_positions.is_empty() or _orig_chairs.is_empty():
		return
	var upright_indices: Array[int] = []
	var chair_aabbs: Dictionary = {}
	for ci in range(_orig_chairs.size()):
		var ch = _orig_chairs[ci]
		if ch is Node3D and is_instance_valid(ch):
			var c3: Node3D = ch as Node3D
			_disable_chair_physics(c3)
			chair_aabbs[ci] = _measure_world_aabb(c3, true)
			if _is_upright_chair(c3):
				upright_indices.append(ci)
	if upright_indices.is_empty():
		for ci in range(_orig_chairs.size()):
			upright_indices.append(ci)

	var used: Dictionary = {}
	var p_count: int = mini(_base_seat_count, handler.players.size()) if handler != null and "players" in handler else _base_positions.size()
	for bi in range(p_count):
		var target_center: Vector3 = _base_positions[bi] as Vector3
		if handler != null and "players" in handler and bi < handler.players.size():
			var p = handler.players[bi]
			if p is Node3D and is_instance_valid(p):
				var pa: Dictionary = _measure_world_aabb(p as Node3D, true)
				if bool(pa.get("valid", false)):
					target_center = pa["center"] as Vector3
				else:
					target_center = (p as Node3D).global_position

		var best_idx: int = upright_indices[0]
		var best_dist: float = INF
		for ci in upright_indices:
			if used.has(ci):
				continue
			var ca: Dictionary = chair_aabbs[ci] as Dictionary
			var cpos: Vector3 = ca["center"] as Vector3 if ca.has("center") else (_orig_chairs[ci] as Node3D).global_position
			var d: float = Vector2(cpos.x - target_center.x, cpos.z - target_center.z).length_squared()
			if d < best_dist:
				best_dist = d
				best_idx = ci
		if best_dist == INF:
			for ci in upright_indices:
				var ca2: Dictionary = chair_aabbs[ci] as Dictionary
				var cpos2: Vector3 = ca2["center"] as Vector3 if ca2.has("center") else (_orig_chairs[ci] as Node3D).global_position
				var d2: float = Vector2(cpos2.x - target_center.x, cpos2.z - target_center.z).length_squared()
				if d2 < best_dist:
					best_dist = d2
					best_idx = ci
		if best_idx < 0 or best_idx >= _orig_chairs.size():
			continue
		used[best_idx] = true
		var chosen: Node3D = _orig_chairs[best_idx] as Node3D
		if not is_instance_valid(chosen):
			continue
		var ca_best: Dictionary = chair_aabbs[best_idx] as Dictionary
		var c_center: Vector3 = ca_best["center"] as Vector3 if ca_best.has("center") else chosen.global_position
		var c_min_y: float = (ca_best["min"] as Vector3).y if ca_best.has("min") else chosen.global_position.y
		_seat_chairs.append(chosen)
		_seat_chair_pos.append(_orig_chair_pos[best_idx])
		_seat_chair_rot.append(_orig_chair_rot[best_idx])
		_seat_chair_scale.append(_orig_chair_scale[best_idx])
		_seat_chair_global_xforms.append(chosen.global_transform)
		_seat_pivots.append(Vector3(c_center.x, c_min_y, c_center.z))


func _measure_room_world_bounds(vp_root: Node, env: Node) -> Dictionary:
	var mins: Array[float] = [INF, INF, INF]
	var maxs: Array[float] = [-INF, -INF, -INF]
	var found: bool = false

	var scan_node := func(n: Node) -> void:
		if n == null or not is_instance_valid(n):
			return
		var ma: Dictionary = _measure_world_aabb(n, false)
		if not bool(ma.get("valid", false)):
			return
		var sz: Vector3 = ma["size"] as Vector3
		var vmin: Vector3 = ma["min"] as Vector3
		var vmax: Vector3 = ma["max"] as Vector3
		# Ignore tiny props and huge exterior/skybox shells so room floor/wall mesh drives safe bounds.
		if sz.x >= 4.0 and sz.x <= 36.0 and sz.z >= 3.0 and sz.z <= 36.0:
			mins[0] = minf(mins[0], vmin.x)
			mins[1] = minf(mins[1], vmin.y)
			mins[2] = minf(mins[2], vmin.z)
			maxs[0] = maxf(maxs[0], vmax.x)
			maxs[1] = maxf(maxs[1], vmax.y)
			maxs[2] = maxf(maxs[2], vmax.z)
			found = true

	if env != null and is_instance_valid(env):
		for ch in env.get_children():
			var low: String = str(ch.name).to_lower()
			if low.begins_with("chair") or low.begins_with("mpgmchair"):
				continue
			scan_node.call(ch)

	if vp_root != null and is_instance_valid(vp_root):
		for ch in vp_root.get_children():
			if ch == env:
				continue
			var low: String = str(ch.name).to_lower()
			if low.contains("wall") or low.contains("floor") or low.contains("room") or low.contains("ground") or low.contains("environment"):
				scan_node.call(ch)

	if not found or (maxs[0] - mins[0]) < 4.5:
		return {"valid": false}
	return {
		"valid": true,
		"min_x": mins[0],
		"max_x": maxs[0],
		"min_y": mins[1],
		"max_y": maxs[1],
		"min_z": mins[2],
		"max_z": maxs[2],
	}


func _compute_staggered_seats(handler, total_seats: int, wide: float, vp_root: Node, env: Node, cam: Camera3D) -> Array:
	var slots: Array = []
	if _base_positions.is_empty():
		return slots
	_resolve_seat_chairs(handler)
	if _seat_pivots.is_empty():
		return slots

	var v_min_x: float = INF
	var v_max_x: float = -INF
	var v_min_z: float = INF
	var v_max_z: float = -INF
	var sum_x: float = 0.0
	var sum_z: float = 0.0
	for p in _seat_pivots:
		var pv: Vector3 = p as Vector3
		v_min_x = minf(v_min_x, pv.x)
		v_max_x = maxf(v_max_x, pv.x)
		v_min_z = minf(v_min_z, pv.z)
		v_max_z = maxf(v_max_z, pv.z)
		sum_x += pv.x
		sum_z += pv.z
	var v_center_x: float = sum_x / float(_seat_pivots.size())
	var base_seat_z: float = (v_min_z + v_max_z) * 0.5

	var chair_w: float = 1.15
	var chair_d: float = 1.15
	if not _seat_chairs.is_empty() and is_instance_valid(_seat_chairs[0]):
		var ca: Dictionary = _measure_world_aabb(_seat_chairs[0] as Node3D, true)
		if bool(ca.get("valid", false)):
			var csz: Vector3 = ca["size"] as Vector3
			chair_w = clampf(csz.x, 0.85, 1.80)
			chair_d = clampf(csz.z, 0.85, 1.80)

	var seat_scale: float = 0.96 if total_seats <= 12 else 0.92
	var room_bounds: Dictionary = _measure_room_world_bounds(vp_root, env)

	var v_half_x: float = maxf((v_max_x - v_min_x) * 0.5, 4.0) * wide
	var safe_min_x: float = v_center_x - v_half_x
	var safe_max_x: float = v_center_x + v_half_x
	var pad_z_back: float = clampf(chair_d * 0.65 * seat_scale, 0.65, 1.00)
	var safe_min_z: float = v_min_z - 0.45
	var safe_max_z: float = v_max_z + 5.60

	if bool(room_bounds.get("valid", false)):
		var rmin_x: float = float(room_bounds["min_x"])
		var rmax_x: float = float(room_bounds["max_x"])
		var rmin_z: float = float(room_bounds["min_z"])
		var rmax_z: float = float(room_bounds["max_z"])
		var rwidth: float = rmax_x - rmin_x
		if rwidth > 5.0:
			var pad_x: float = clampf(maxf(chair_w * 0.85, rwidth * 0.08), 0.85, 1.35)
			safe_min_x = rmin_x + pad_x
			safe_max_x = rmax_x - pad_x
		if rmin_z + pad_z_back < safe_max_z - 2.0:
			safe_min_z = maxf(safe_min_z, rmin_z + pad_z_back)
		if rmax_z > v_max_z + 3.0:
			safe_max_z = minf(safe_max_z, rmax_z - 0.80)

	if cam != null and is_instance_valid(cam) and cam.global_position.z > base_seat_z:
		safe_max_z = minf(safe_max_z, cam.global_position.z - 2.30)
	if safe_max_z < safe_min_z + 3.5:
		safe_max_z = safe_min_z + 4.8

	pass

	var room_mid_x: float = (safe_min_x + safe_max_x) * 0.5
	var span_x: float = maxf(safe_max_x - safe_min_x, 3.0)
	var span_z: float = maxf(safe_max_z - safe_min_z, 3.0)
	var num_rows: int = 3 if total_seats <= 12 else 4
	var cell_d: float = span_z / float(maxi(num_rows - 1, 1))

	var rng := RandomNumberGenerator.new()
	rng.seed = 0x4D50474D + total_seats * 7919

	var pts: Array[Vector2] = []
	var delta_yaws: Array[float] = []
	var base_per_row: int = total_seats / num_rows
	var rem: int = total_seats % num_rows
	var placed: int = 0
	for r in range(num_rows):
		var count_in_row: int = base_per_row + (1 if r < rem else 0)
		if count_in_row <= 0:
			continue
		var z_t: float = float(r) / float(maxi(num_rows - 1, 1))
		var row_z: float = lerpf(safe_min_z, safe_max_z, z_t)
		var cell_w: float = span_x / float(maxi(count_in_row, 1))
		var row_stagger: float = (0.22 if (r % 2 == 1) else -0.15) * minf(cell_w, chair_w * 1.35)
		for c in range(count_in_row):
			if placed >= total_seats:
				break
			var u: float = (float(c) + 0.5) / float(count_in_row) * 2.0 - 1.0
			var base_px: float = room_mid_x + u * (span_x * 0.5 - cell_w * 0.14) + row_stagger
			var jx: float = rng.randf_range(-0.18, 0.18) * cell_w
			var jz: float = rng.randf_range(-0.18, 0.18) * cell_d
			var px: float = clampf(base_px + jx, safe_min_x, safe_max_x)
			var pz: float = clampf(row_z + jz, safe_min_z, safe_max_z)
			pts.append(Vector2(px, pz))
			var inward_yaw: float = deg_to_rad(-u * 15.0)
			var rand_yaw: float = deg_to_rad(rng.randf_range(-20.0, 20.0))
			delta_yaws.append(inward_yaw + rand_yaw)
			placed += 1

	var min_dist: float = clampf(maxf(chair_w, chair_d) * 1.55 * seat_scale, 1.75, 2.55)
	var occ_thresh: float = chair_w * 0.55 * seat_scale
	for _iter in range(20):
		for i in range(pts.size()):
			for j in range(i + 1, pts.size()):
				var diff: Vector2 = pts[j] - pts[i]
				var dist: float = diff.length()
				if dist < 0.001:
					diff = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.5, 0.5)).normalized()
					dist = 0.01
				if dist < min_dist:
					var push: Vector2 = diff.normalized() * ((min_dist - dist) * 0.52)
					pts[i] -= push
					pts[j] += push
				elif absf(pts[j].x - pts[i].x) < occ_thresh and absf(pts[j].y - pts[i].y) > 0.35:
					var sgn_occ: float = 1.0 if pts[j].x >= pts[i].x else -1.0
					if absf(pts[j].x - pts[i].x) < 0.02:
						sgn_occ = 1.0 if ((i + j) % 2 == 0) else -1.0
					var nudge: float = (occ_thresh - absf(pts[j].x - pts[i].x)) * 0.30
					pts[i].x -= sgn_occ * nudge
					pts[j].x += sgn_occ * nudge
		for i in range(pts.size()):
			pts[i].x = clampf(pts[i].x, safe_min_x, safe_max_x)
			pts[i].y = clampf(pts[i].y, safe_min_z, safe_max_z)

	for i in range(pts.size()):
		var tpl: int = i % _seat_pivots.size()
		var pivot_y: float = (_seat_pivots[tpl] as Vector3).y
		slots.append({
			"tpl": tpl,
			"target": Vector3(pts[i].x, pivot_y, pts[i].y),
			"delta_yaw": delta_yaws[i],
			"scale": seat_scale,
		})

	return slots


func _sync_staggered_chairs(players_parent: Node, handler, slots: Array) -> void:
	var env: Node = _find_lobby_env(players_parent)
	if env == null or _orig_chairs.is_empty():
		return
	var mp8_row := env.get_node_or_null("MP8ChairRow")
	if mp8_row is Node3D:
		(mp8_row as Node3D).visible = false
	_resolve_seat_chairs(handler)
	if _seat_chairs.is_empty():
		return
	for holder in _chair_rows.values():
		if holder is Node3D and is_instance_valid(holder):
			(holder as Node3D).visible = false

	# Hide any non-seat decorative chairs (including any knocked-over floor prop).
	for ch in _orig_chairs:
		if ch is Node3D and is_instance_valid(ch) and not _seat_chairs.has(ch):
			var d3: Node3D = ch as Node3D
			d3.visible = false
			_disable_chair_physics(d3)

	var needed_extra: int = maxi(0, slots.size() - _seat_chairs.size())
	while _stagger_chairs.size() < needed_extra:
		var seat_i: int = _seat_chairs.size() + _stagger_chairs.size()
		var tpl_c: int = seat_i % _seat_chairs.size()
		var src_chair: Node3D = _seat_chairs[tpl_c] as Node3D
		if not is_instance_valid(src_chair):
			break
		var dup: Node3D = src_chair.duplicate() as Node3D
		if dup == null:
			break
		dup.name = "MpgmChairStagger_%d" % seat_i
		_disable_chair_physics(dup, true)
		env.add_child(dup)
		_stagger_chairs.append(dup)

	for i in range(_seat_chairs.size() + _stagger_chairs.size()):
		var c: Node3D = (_seat_chairs[i] if i < _seat_chairs.size() else _stagger_chairs[i - _seat_chairs.size()]) as Node3D
		if c == null or not is_instance_valid(c):
			continue
		if i >= slots.size():
			c.visible = false
			continue
		var row: Dictionary = slots[i]
		var tpl: int = int(row["tpl"])
		var target_pos: Vector3 = row["target"] as Vector3
		var delta_yaw: float = float(row["delta_yaw"])
		var s: float = float(row["scale"])
		var pivot: Vector3 = _seat_pivots[tpl] as Vector3
		var move_world: Transform3D = Transform3D(Basis.IDENTITY, target_pos) * Transform3D(Basis(Vector3.UP, delta_yaw).scaled(Vector3(s, s, s)), Vector3.ZERO) * Transform3D(Basis.IDENTITY, -pivot)

		if handler != null and "players" in handler and i < handler.players.size():
			var p = handler.players[i]
			if p is Node3D and is_instance_valid(p) and tpl < _base_global_xforms.size():
				(p as Node3D).global_transform = move_world * (_base_global_xforms[tpl] as Transform3D)

		if tpl < _seat_chair_global_xforms.size():
			c.global_transform = move_world * (_seat_chair_global_xforms[tpl] as Transform3D)
			if absf(c.rotation.x) < 0.35 and absf(c.rotation.z) < 0.35:
				c.rotation = Vector3(0.0, c.rotation.y, 0.0)
		_disable_chair_physics(c)
		c.visible = true


func _sync_chair_rows(players_parent: Node, target: int) -> void:
	var env: Node = _find_lobby_env(players_parent)
	if env == null:
		return
	_capture_lobby_env(env)
	_restore_vanilla_chairs()

	var needed_extra_rows: int = int(ceilf(float(maxi(0, target - _base_seat_count)) / float(maxi(1, _base_seat_count))))
	for row_idx in range(1, 4):
		var active: bool = row_idx <= needed_extra_rows
		var offset: Vector3 = _row_offset_for(row_idx, target)
		if active and not _chair_rows.has(row_idx):
			var holder := Node3D.new()
			holder.name = "MpgmChairRow_%d" % row_idx
			env.add_child(holder)
			for idx in range(_orig_chairs.size()):
				var c: Node3D = _orig_chairs[idx] as Node3D
				if not is_instance_valid(c):
					continue
				var d := c.duplicate() as Node3D
				if d == null:
					continue
				d.name = "MpgmChair_R%d_%d" % [row_idx, idx]
				holder.add_child(d)
				d.transform = c.transform
				d.visible = true
			_chair_rows[row_idx] = holder

		if _chair_rows.has(row_idx):
			var holder_node = _chair_rows[row_idx]
			if holder_node is Node3D and is_instance_valid(holder_node):
				(holder_node as Node3D).position = offset
				(holder_node as Node3D).visible = active
				var chairs_in_row: int = mini(_base_seat_count, maxi(0, target - row_idx * _base_seat_count))
				var ch_children := (holder_node as Node3D).get_children()
				for ci in range(ch_children.size()):
					if ch_children[ci] is Node3D:
						(ch_children[ci] as Node3D).visible = active and (ci < chairs_in_row or ch_children.size() > _base_seat_count)


func _ensure_seat_map_size(target: int) -> void:
	if _lobby == null or not is_instance_valid(_lobby):
		return
	var seat_map = _lobby.get("player_order_by_seat")
	if seat_map is Dictionary:
		var d: Dictionary = seat_map as Dictionary
		for s in range(target):
			if not d.has(s):
				d[s] = -1
		for k in d.keys().duplicate():
			if int(k) >= target:
				d.erase(k)
	elif seat_map is Array:
		var arr: Array = seat_map as Array
		while arr.size() < target:
			arr.append(-1)
		while arr.size() > target:
			arr.pop_back()


func _remap_clone_exports(source: Node, copy: Node, source_root: Node, copy_root: Node) -> void:
	if source == null or copy == null:
		return
	for property in source.get_property_list():
		if not (int(property.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var value = source.get(property.name)
		if value is Node and (value == source_root or source_root.is_ancestor_of(value)):
			copy.set(property.name, copy_root.get_node(source_root.get_path_to(value)))
		elif value is Array:
			var rebound: Array = value.duplicate()
			var changed: bool = false
			for i in rebound.size():
				if rebound[i] is Node and (rebound[i] == source_root or source_root.is_ancestor_of(rebound[i])):
					rebound[i] = copy_root.get_node(source_root.get_path_to(rebound[i]))
					changed = true
			if changed:
				copy.set(property.name, rebound)
	for i in mini(source.get_child_count(), copy.get_child_count()):
		_remap_clone_exports(source.get_child(i), copy.get_child(i), source_root, copy_root)


func _sync_lobby_3d_seats(refresh_list: bool = true, requested_visual: int = 0) -> void:
	if _syncing_seats:
		return
	if _lobby == null or not is_instance_valid(_lobby):
		return
	if not ("lobby_handler" in _lobby) or _lobby.lobby_handler == null:
		return
	var handler = _lobby.lobby_handler
	if not ("players" in handler) or not (handler.players is Array) or handler.players.size() < 2:
		return
	_syncing_seats = true

	if _base_positions.is_empty():
		var base_list: Array = []
		for p_node in handler.players:
			if p_node is Node and is_instance_valid(p_node):
				var pname := str((p_node as Node).name)
				if pname.begins_with("MP8Slot") or pname.begins_with("MpgmSlot"):
					continue
			base_list.append(p_node)
		if base_list.is_empty():
			base_list = handler.players.duplicate()
		_base_seat_count = base_list.size()
		_base_positions.clear()
		_base_rotations.clear()
		_base_scales.clear()
		_base_global_xforms.clear()
		for i in range(_base_seat_count):
			var bp = base_list[i]
			if bp is Node3D:
				var b3: Node3D = bp as Node3D
				_base_positions.append(b3.position)
				_base_rotations.append(b3.rotation)
				_base_scales.append(b3.scale)
				_base_global_xforms.append(b3.global_transform)
			else:
				_base_positions.append(Vector3.ZERO)
				_base_rotations.append(Vector3.ZERO)
				_base_scales.append(Vector3.ONE)
				_base_global_xforms.append(Transform3D.IDENTITY)

	var seat_cap: int = maxi(_base_seat_count, max_players)
	var target: int = maxi(_desired_visual_seats(requested_visual), _seats_synced_target)
	target = clampi(target, _base_seat_count, seat_cap)
	var first_slot = handler.players[0]
	if not is_instance_valid(first_slot) or not (first_slot is Node):
		_syncing_seats = false
		return
	var players_parent: Node = (first_slot as Node).get_parent()
	if players_parent == null:
		_syncing_seats = false
		return

	if target <= _base_seat_count:
		_ensure_seat_map_size(seat_cap)
		_seats_synced_target = target
		_syncing_seats = false
		if refresh_list and _lobby.has_method("update_player_list"):
			_lobby.update_player_list()
		return

	var wide: float = _apply_room_width(players_parent, target)

	while handler.players.size() < target:
		var seat_idx: int = handler.players.size()
		var tpl_idx: int = seat_idx % _base_seat_count
		var row_idx: int = seat_idx / _base_seat_count
		var src_slot: Node3D = handler.players[tpl_idx] as Node3D
		var src_assigner: Node = handler.customization_assigners[tpl_idx] as Node if tpl_idx < handler.customization_assigners.size() else null
		var src_nametag: Node = handler.nametags[tpl_idx] as Node if tpl_idx < handler.nametags.size() else null
		var has_models: bool = "player_models" in handler and handler.player_models is Array
		var src_model: Node = handler.player_models[tpl_idx] as Node if (has_models and tpl_idx < handler.player_models.size()) else null
		if not is_instance_valid(src_slot):
			break

		# Use duplicate(14) (groups | scripts | instantiation) without DUPLICATE_SIGNALS
		# so runtime Skeleton3D.skeleton_updated connections are not duplicated onto clones.
		var dup: Node3D = src_slot.duplicate(14) as Node3D
		if dup == null:
			break
		dup.name = "MpgmSlot%d" % seat_idx
		_remap_clone_exports(src_slot, dup, src_slot, dup)
		players_parent.add_child(dup)
		dup.position = (_base_positions[tpl_idx] as Vector3) + _row_offset_for(row_idx, target)
		dup.visible = false
		dup.process_mode = Node.PROCESS_MODE_DISABLED

		handler.players.append(dup)
		_extra_players.append(dup)

		if has_models and src_model != null:
			if src_slot.is_ancestor_of(src_model):
				var cloned_m := dup.get_node_or_null(src_slot.get_path_to(src_model))
				handler.player_models.append(cloned_m if cloned_m != null else src_model)
			else:
				handler.player_models.append(src_model)

		if src_assigner != null and src_slot.is_ancestor_of(src_assigner):
			var rel_a: NodePath = src_slot.get_path_to(src_assigner)
			var cloned_a := dup.get_node_or_null(rel_a)
			if cloned_a != null:
				handler.customization_assigners.append(cloned_a)
			else:
				handler.customization_assigners.append(src_assigner)
		elif src_assigner != null:
			handler.customization_assigners.append(src_assigner)

		if src_nametag != null and src_slot.is_ancestor_of(src_nametag):
			var rel_t: NodePath = src_slot.get_path_to(src_nametag)
			var cloned_t := dup.get_node_or_null(rel_t)
			if cloned_t != null:
				if "text" in cloned_t:
					cloned_t.text = ""
				handler.nametags.append(cloned_t)
			else:
				handler.nametags.append(src_nametag)
		elif src_nametag != null:
			handler.nametags.append(src_nametag)

	_adjust_lobby_camera(players_parent, target)

	if target >= 9:
		var env: Node = _find_lobby_env(players_parent)
		var vp_root: Node = players_parent.get_parent()
		var cam := vp_root.get_node_or_null("Camera3D") as Camera3D if vp_root != null else null
		var slots: Array = _compute_staggered_seats(handler, target, wide, vp_root, env, cam)
		for i in range(handler.players.size()):
			var p = handler.players[i]
			if not (p is Node3D) or not is_instance_valid(p):
				continue
			if i >= slots.size():
				(p as Node3D).visible = false
		_sync_staggered_chairs(players_parent, handler, slots)
	else:
		for i in range(mini(_base_seat_count, handler.players.size())):
			var p = handler.players[i]
			if p is Node3D and is_instance_valid(p):
				var p3: Node3D = p as Node3D
				if i < _base_global_xforms.size():
					p3.global_transform = _base_global_xforms[i] as Transform3D
				else:
					p3.position = _base_positions[i] as Vector3
					p3.rotation = _base_rotations[i] as Vector3
					p3.scale = _base_scales[i] as Vector3
		for i in range(_extra_players.size()):
			var seat_idx: int = _base_seat_count + i
			var tpl_idx: int = seat_idx % _base_seat_count
			var row_idx: int = seat_idx / _base_seat_count
			var active: bool = seat_idx < target
			var p = _extra_players[i]
			if p is Node3D and is_instance_valid(p):
				var p3: Node3D = p as Node3D
				p3.position = (_base_positions[tpl_idx] as Vector3) + _row_offset_for(row_idx, target)
				p3.rotation = _base_rotations[tpl_idx] as Vector3
				p3.scale = _base_scales[tpl_idx] as Vector3
				if not active:
					p3.visible = false
		_sync_chair_rows(players_parent, target)

	_ensure_seat_map_size(seat_cap)
	_seats_synced_target = target
	_syncing_seats = false

	if refresh_list and _lobby.has_method("update_player_list"):
		_lobby.update_player_list()


func _adjust_lobby_camera(players_parent: Node, total_seats: int) -> void:
	if players_parent == null or players_parent.get_parent() == null:
		return
	var cam := players_parent.get_parent().get_node_or_null("Camera3D") as Camera3D
	if cam == null:
		return
	if not cam.has_meta(&"_mpgm_orig_cam_pos"):
		cam.set_meta(&"_mpgm_orig_cam_pos", cam.position)
		cam.set_meta(&"_mpgm_orig_cam_fov", cam.fov)
	_orig_cam_pos = cam.get_meta(&"_mpgm_orig_cam_pos") as Vector3
	_orig_cam_fov = float(cam.get_meta(&"_mpgm_orig_cam_fov"))
	_cam_saved = true
	# Keep camera anchored at the comfortable 8P position so it never pulls behind walls.
	cam.position = Vector3(_orig_cam_pos.x, _orig_cam_pos.y * 1.08, _orig_cam_pos.z * 1.22)
	if total_seats <= 8:
		cam.fov = _orig_cam_fov
	elif total_seats <= 12:
		cam.fov = clampf(_orig_cam_fov + 3.5, _orig_cam_fov, _orig_cam_fov + 8.0)
	else:
		cam.fov = clampf(_orig_cam_fov + 6.5, _orig_cam_fov, _orig_cam_fov + 8.0)


static func apply_industrial_button(btn: Control) -> void:
	if btn == null:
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

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.16, 0.175, 0.195, 0.96)
	hover.border_color = Color(0.95, 0.96, 0.98, 0.98)

	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.24, 0.26, 0.28, 0.98)
	pressed.border_color = Color(1.0, 1.0, 1.0, 1.0)

	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.05, 0.05, 0.055, 0.60)
	disabled.border_color = Color(0.40, 0.42, 0.45, 0.35)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("disabled", disabled)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_color_override("font_color", Color(0.93, 0.95, 0.97))
	btn.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_pressed_color", Color(1.0, 1.0, 1.0))
	btn.add_theme_color_override("font_disabled_color", Color(0.50, 0.52, 0.55, 0.72))
	btn.add_theme_font_size_override("font_size", 14)
