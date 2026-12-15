extends Node3D

## ============================================================================
## Bonus Standoff v2 / 暗槍分紅 — 1-Phase Round-Table Vault Standoff (007 × Ca$h 'n Guns)
## ============================================================================

signal round_finished(scores: Dictionary)

const CONFIG_RES := "res://mods_bonus_standoff/config.gd"
const MESHES_RES := "res://mods_bonus_standoff/arena_meshes.gd"
const FX_POOL_RES := "res://mods_bonus_standoff/fx_pool.gd"
const HUD_RES := "res://mods_bonus_standoff/hud_ui.gd"
const AI_RES := "res://mods_bonus_standoff/ai_controller.gd"
const SELF_TEST_RES := "res://mods_bonus_standoff/self_test.gd"

const PH_PREP := 0
const PH_CHOOSE := 1
const PH_REVEAL := 2
const PH_ENDED := 3

const HOV_NONE := 0
const HOV_GOLD := 1
const HOV_SELF := 2
const HOV_RIVAL := 3

var C = null
var M = null
var _team = null
var _fx_pool = null
var _hud = null
var _ai_ctrl = null
var _self_test_runner = null

var _standalone_mode: bool = false
var _is_self_test: bool = false
var _screenshot_path: String = ""
var _cli_players: int = 4
var _cli_teams: int = 2
var _cli_per_team: int = 2
var _cli_use_teams: bool = false
var _cli_choose_preview: bool = false
var _is_server_sim: bool = true
var _match_started: bool = false
var _local_net_id: int = 1
var _pck_mounted: bool = false

var _phase: int = PH_PREP
var _round_idx: int = 0
var _resupplied_round: int = -1
var _srv_time: float = 0.0
var _vis_time: float = 0.0
var _phase_timer: float = 2.5
var _phase_elapsed: float = 0.0
var _choose_deadline_timer: float = 5.0
var _choose_fast_forwarded: bool = false
var _client_choose_fast_forwarded: bool = false
var _client_choose_snap_timer: float = 5.0
var _last_countdown_sec: int = 4
var _last_choose_tick_sec: int = 99
var _last_choose_round_sfx: int = -1
var _you_marker_timer: float = 0.0
var _map_seed: int = 20261128
var _sync_accum: float = 0.0
var _fx_warmed_up: bool = false
var _early_victory: bool = false
var _client_round_end_locked: bool = false
var _all_cowards_round: bool = false
var _reveal_fx_played_round: int = -1
var _reveal_fx_dispatch_count: int = 0
var _pending_reveal_events: Dictionary = {}
var _rng := RandomNumberGenerator.new()

var _banner_timer: float = 0.0
var _banner_text: String = ""
var _banner_color: Color = Color.WHITE

var _players: Dictionary = {}
var _player_order: Array = []
var _seat_layout: Array = []
var _seat_rigs: Dictionary = {}
var _final_scores: Dictionary = {}
var _summary_rows: Array = []
var _last_reveal_events: Array = []
var _lasers_buffer: Array = []

# Local-only secret choice mirror during PH_CHOOSE (sequence-guarded against stale round acks)
var _local_pick_action: int = 0
var _local_pick_target: int = 0
var _local_pick_locked: bool = false
var _local_submit_seq: int = 0
var _pending_action_acks: Dictionary = {}

var _arena_root: Node3D = null
var _fx_root: Node3D = null
var _seats_root: Node3D = null
var _shader_layer: CanvasLayer = null
var _camera: Camera3D = null
var _cam_base_pos: Vector3 = Vector3.ZERO
var _cam_look_at: Vector3 = Vector3.ZERO
var _cam_shake: float = 0.0

var _stage_handles: Dictionary = {}
var _gold_bars: Array = []
var _gold_mats: Array = []
var _pot_label: Label3D = null
var _aim_ring: MeshInstance3D = null
var _aim_line: MeshInstance3D = null
var _aim_mat: StandardMaterial3D = null
var _lamp_sway: Node3D = null
var _self_duck_ring: MeshInstance3D = null
var _self_duck_mat: StandardMaterial3D = null
var _gold_origin: Vector3 = Vector3(0.0, 0.99, 0.0)

var _pending_mouse_clicks: Array = []
var _last_mouse_pos: Vector2 = Vector2(-9999.0, -9999.0)
var _hover_chip: int = -1
var _hover_zone: int = HOV_NONE
var _cur_cursor_alias: String = ""
var _owns_cursor: bool = false
var _cursor_acquire_pending: bool = false
var _allow_headless_cursor_for_test: bool = false

var _sfx_shoot: AudioStreamPlayer = null
var _sfx_blank: AudioStreamPlayer = null
var _sfx_death: AudioStreamPlayer = null
var _sfx_ding: AudioStreamPlayer = null
var _sfx_boom: AudioStreamPlayer = null
var _sfx_horn: AudioStreamPlayer = null


static func _pick_loc(en: String, cn: String, tw: String) -> String:
	var low: String = TranslationServer.get_locale().to_lower()
	if low == "zht" or low.contains("tw") or low.contains("hk") or low.contains("hant") or low.contains("mo"):
		return tw
	if low.begins_with("zh") or low == "zhs":
		return cn
	return en


func _load_script_res(reg_path: String, local_file: String):
	if ResourceLoader.exists(reg_path):
		var res = ResourceLoader.load(reg_path)
		if res != null:
			return res
	var fallback_path: String = "res://" + local_file
	if ResourceLoader.exists(fallback_path):
		return ResourceLoader.load(fallback_path)
	return null


func _acquire_team_support():
	if Engine.has_meta(&"mpm_core"):
		var core = Engine.get_meta(&"mpm_core")
		if core is Dictionary:
			var factory = (core as Dictionary).get("create_team_support", Callable())
			if factory is Callable and (factory as Callable).is_valid():
				return (factory as Callable).call()
			var ts_script = (core as Dictionary).get("team_support_script", null)
			if ts_script is GDScript:
				return (ts_script as GDScript).new()
	if ResourceLoader.exists("res://mods_mpm_core/team_support.gd"):
		var ts_res = ResourceLoader.load("res://mods_mpm_core/team_support.gd")
		if ts_res is GDScript:
			return (ts_res as GDScript).new()
	return null


func _load_helpers() -> void:
	if _team == null:
		_team = _acquire_team_support()
	if C != null:
		return
	C = _load_script_res(CONFIG_RES, "config.gd")
	M = _load_script_res(MESHES_RES, "arena_meshes.gd")
	var fx_cls = _load_script_res(FX_POOL_RES, "fx_pool.gd")
	if fx_cls != null:
		_fx_pool = fx_cls.new()
	var hud_cls = _load_script_res(HUD_RES, "hud_ui.gd")
	if hud_cls != null:
		_hud = hud_cls.new()
	var ai_cls = _load_script_res(AI_RES, "ai_controller.gd")
	if ai_cls != null:
		_ai_ctrl = ai_cls.new()


func _ready() -> void:
	_load_helpers()
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var smoke_test: bool = false
	for arg in args:
		if arg == "--self-test":
			_is_self_test = true
			var st_cls = _load_script_res(SELF_TEST_RES, "self_test.gd")
			if st_cls != null:
				_self_test_runner = st_cls.new()
				_self_test_runner.run_self_tests.call_deferred(self)
			return
		elif arg == "--smoke-test":
			smoke_test = true
		elif arg.begins_with("--screenshot="):
			_screenshot_path = arg.substr("--screenshot=".length())
		elif arg.begins_with("--capture-screenshot="):
			_screenshot_path = arg.substr("--capture-screenshot=".length())
		elif arg.begins_with("--players="):
			_cli_players = clampi(int(arg.substr("--players=".length())), 2, 12)
			_cli_use_teams = false
		elif arg.begins_with("--teams="):
			_cli_teams = clampi(int(arg.substr("--teams=".length())), 2, 4)
			_cli_use_teams = true
		elif arg.begins_with("--per-team="):
			_cli_per_team = clampi(int(arg.substr("--per-team=".length())), 1, 4)
			_cli_use_teams = true
		elif arg == "--choose":
			_cli_choose_preview = true

	if smoke_test:
		_is_self_test = true
		_standalone_mode = true
		_is_server_sim = true
		var smoke_roster: Array = _build_standalone_roster(true)
		_setup_match_local(0, _map_seed, smoke_roster, true)
		for _i in range(240):
			step_simulation(1.0 / 60.0)
		print("SMOKE_TEST_PASSED players=%d teams=%s" % [smoke_roster.size(), str(_cli_use_teams)])
		get_tree().quit(0)
		return

	if not _screenshot_path.is_empty():
		_standalone_mode = true
		_is_server_sim = true
		_mount_preview_pck()
		var demo_roster: Array = _build_screenshot_roster()
		_setup_match_local(0, _map_seed, demo_roster, false)
		if _cli_choose_preview:
			stage_choose_screenshot_scene(_cli_use_teams)
		else:
			var st_cls2 = _load_script_res(SELF_TEST_RES, "self_test.gd")
			if st_cls2 != null:
				_self_test_runner = st_cls2.new()
				if _self_test_runner.has_method("stage_screenshot_action"):
					_self_test_runner.stage_screenshot_action(self)
				else:
					stage_screenshot_scene(_cli_use_teams)
			else:
				stage_screenshot_scene(_cli_use_teams)
		call_deferred("_capture_and_quit")
		return

	if get_parent() == get_tree().root:
		_standalone_mode = true
		_is_server_sim = true
		_mount_preview_pck()
		var roster: Array = _build_standalone_roster(false)
		_setup_match_local(0, _map_seed, roster, false)


func _mount_preview_pck() -> void:
	if _pck_mounted or _is_self_test:
		return
	_pck_mounted = true
	if ResourceLoader.exists("res://shaders/vignette.gdshader"):
		return
	var pck_path: String = OS.get_environment("MP_PCK_PATH")
	if not pck_path.is_empty() and FileAccess.file_exists(pck_path):
		ProjectSettings.load_resource_pack(pck_path, false)


func _unhandled_input(event: InputEvent) -> void:
	if _is_self_test or not _screenshot_path.is_empty():
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and _phase == PH_CHOOSE and not _local_pick_locked and not _is_pause_menu_open() and _players.has(_local_net_id):
			var lp_ev: Dictionary = _players[_local_net_id] as Dictionary
			if not bool(lp_ev["is_ai"]) and bool(lp_ev["alive"]):
				if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
					_pending_mouse_clicks.append({"btn": int(mb.button_index), "pos": mb.position})
					var vp_ev: Viewport = get_viewport()
					if vp_ev != null:
						vp_ev.set_input_as_handled()
		return
	if not _standalone_mode:
		return
	if event is InputEventKey and (event as InputEventKey).pressed and not (event as InputEventKey).echo:
		var kc: Key = (event as InputEventKey).keycode
		if kc == KEY_R:
			_map_seed += 1
			_setup_match_local(0, _map_seed, _build_standalone_roster(false), false)
		elif kc == KEY_F2:
			_cli_use_teams = false
			_cli_players = 4
			_map_seed += 1
			_setup_match_local(0, _map_seed, _build_standalone_roster(false), false)
		elif kc == KEY_F3:
			_cli_use_teams = true
			_cli_teams = 2
			_cli_per_team = 2
			_map_seed += 1
			_setup_match_local(0, _map_seed, _build_standalone_roster(false), false)
		elif kc == KEY_F4:
			_cli_use_teams = true
			_cli_teams = 4
			_cli_per_team = 2
			_map_seed += 1
			_setup_match_local(0, _map_seed, _build_standalone_roster(false), false)
		elif kc == KEY_F5:
			_cli_use_teams = false
			_cli_players = 8
			_map_seed += 1
			_setup_match_local(0, _map_seed, _build_standalone_roster(false), false)
		elif kc == KEY_ESCAPE:
			get_tree().quit(0)


func _capture_and_quit() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	_animate_visuals(0.02)
	if _phase == PH_REVEAL:
		_apply_reveal_fx_local(_last_reveal_events, _all_cowards_round)
	if _fx_pool != null:
		_fx_pool.tick(0.03)
	await get_tree().process_frame
	var img: Image = get_viewport().get_texture().get_image()
	if img != null:
		var dir_path: String = _screenshot_path.get_base_dir()
		if not dir_path.is_empty():
			DirAccess.make_dir_recursive_absolute(dir_path)
		img.save_png(_screenshot_path)
		print("SCREENSHOT_SAVED:" + _screenshot_path)
	get_tree().quit(0)


func _build_standalone_roster(all_ai: bool) -> Array:
	var roster: Array = []
	if not _cli_use_teams:
		var n: int = clampi(_cli_players, 2, 12)
		for i in range(n):
			var nid: int = i + 1
			roster.append({
				"id": i,
				"network_id": nid,
				"nickname": "Player %d" % nid if (i == 0 and not all_ai) else "Bot %d" % i,
				"team_id": 0,
				"is_ai": true if all_ai else (i > 0),
				"customization": [],
			})
		return roster

	var teams: int = clampi(_cli_teams, 2, 4)
	var per_team: int = clampi(_cli_per_team, 1, 4)
	var idx: int = 0
	for tid in range(1, teams + 1):
		for slot in range(per_team):
			var nid: int = idx + 1
			roster.append({
				"id": idx,
				"network_id": nid,
				"nickname": "Player %d" % nid if (idx == 0 and not all_ai) else "T%d-Bot%d" % [tid, slot + 1],
				"team_id": tid,
				"is_ai": true if all_ai else (idx > 0),
				"customization": [],
			})
			idx += 1
	return roster


func _build_screenshot_roster() -> Array:
	var roster: Array = _build_standalone_roster(true)
	if not roster.is_empty():
		(roster[0] as Dictionary)["is_ai"] = false
		(roster[0] as Dictionary)["nickname"] = "YOU"
	return roster


## ============================================================================
## Headless / Test API
## ============================================================================

func setup_headless_match(roster: Array, team_mode: bool = false, seed_val: int = 20261128, all_ai: bool = false) -> void:
	_is_self_test = true
	_standalone_mode = true
	_is_server_sim = true
	_local_net_id = 1
	if team_mode and _team != null:
		pass
	_setup_match_local(0, seed_val, roster, all_ai)


func begin_round_for_test(round_idx: int = 0, duration_override: float = -1.0) -> void:
	_round_idx = clampi(round_idx, 0, int(C.TOTAL_ROUNDS) - 1)
	_begin_choose_phase()
	if duration_override > 0.0:
		_phase_timer = duration_override
		_choose_deadline_timer = duration_override
	_client_choose_fast_forwarded = false
	_client_choose_snap_timer = _phase_timer


func submit_action(nid: int, action: int, target_nid: int = 0, locked_in: bool = true) -> bool:
	return _apply_action_choice(nid, action, target_nid, locked_in)


func advance_to_reveal_for_test(duration_override: float = -1.0) -> void:
	_enter_reveal_phase()
	if duration_override > 0.0:
		_phase_timer = duration_override


func step_simulation(dt: float) -> void:
	if not _is_server_sim or _phase == PH_ENDED or not _match_started:
		return
	_srv_time += dt
	_phase_elapsed += dt
	_phase_timer = maxf(0.0, _phase_timer - dt)
	if _phase == PH_CHOOSE:
		_choose_deadline_timer = maxf(0.0, _choose_deadline_timer - dt)

	if _phase == PH_PREP:
		_step_prep()
	elif _phase == PH_CHOOSE:
		_step_choose()
	elif _phase == PH_REVEAL:
		_step_reveal()


func get_player_state(nid: int) -> Dictionary:
	if _players.has(nid):
		return (_players[nid] as Dictionary).duplicate(true)
	return {}


func get_network_snapshot_for_test() -> Dictionary:
	return _build_snapshot()


func get_state_snapshot() -> Dictionary:
	var p_out: Dictionary = {}
	for raw_nid in _player_order:
		var nid: int = int(raw_nid)
		var p: Dictionary = _players[nid] as Dictionary
		p_out[nid] = {
			"alive": bool(p["alive"]),
			"team_id": int(p["team_id"]),
			"total_gold": int(p["total_gold"]),
			"ammo": int(p["ammo"]),
		}
	return {"phase": _phase, "round_idx": _round_idx, "players": p_out}


func stage_screenshot_scene(team_mode: bool = false) -> void:
	if _player_order.size() < 2:
		return
	_round_idx = 2
	_begin_choose_phase()
	var nids: Array = _player_order
	var n: int = nids.size()
	for i in range(n):
		var nid: int = int(nids[i])
		var valid: Array = _eligible_targets_for(nid)
		var targ: int = int(valid[0]) if (i == 0 and not valid.is_empty()) else (int(valid[(i + 1) % valid.size()]) if not valid.is_empty() else 0)
		if i == 0:
			_apply_action_choice(nid, int(C.ACT_SHOOT), targ, true)
		elif i % 3 == 1:
			_apply_action_choice(nid, int(C.ACT_GRAB), targ, true)
		elif i % 3 == 2:
			_apply_action_choice(nid, int(C.ACT_DUCK), targ, true)
		else:
			_apply_action_choice(nid, int(C.ACT_SHOOT), int(nids[2]) if n > 2 and not (_team != null and _team.are_teammates(nid, int(nids[2]))) else targ, true)
	if team_mode:
		_set_banner_local(_pick_loc("VAULT SHOWDOWN!", "金库火拼开牌!", "金庫火拚開牌!"), Color(1.0, 0.84, 0.24), 2.5)
	_enter_reveal_phase()
	_phase_elapsed = 0.65
	_vis_time += 0.65
	_phase_timer = 1.95
	_you_marker_timer = 0.0
	_reveal_fx_played_round = _round_idx
	_animate_visuals(0.40)
	if _screenshot_path.is_empty():
		_apply_reveal_fx_local(_last_reveal_events, _all_cowards_round)
		if _fx_pool != null:
			_fx_pool.tick(0.06)
	_animate_visuals(0.06)


func stage_choose_screenshot_scene(team_mode: bool = false) -> void:
	if _player_order.size() < 2:
		return
	_round_idx = 1
	_begin_choose_phase()
	var nids: Array = _player_order
	if nids.size() > 1:
		_apply_action_choice(int(nids[1]), int(C.ACT_GRAB), 0, true)
	var valid: Array = _eligible_targets_for(_local_net_id)
	var target_nid: int = int(nids[2]) if nids.size() > 2 and valid.has(int(nids[2])) else (int(valid[0]) if not valid.is_empty() else 0)
	_hover_zone = HOV_RIVAL
	_hover_chip = -1
	_local_pick_target = target_nid
	_local_pick_locked = false
	_phase_elapsed = 2.6
	_phase_timer = 2.4
	_you_marker_timer = 0.0
	if team_mode:
		_set_banner_local(_pick_loc("ROUND 2 — PICK YOUR MOVE!", "第 2 轮 — 秘密暗选!", "第 2 輪 — 秘密暗選!"), Color(1.0, 0.84, 0.28), 2.2)
	_animate_visuals(0.0)
	_animate_visuals(0.25)


## ============================================================================
## Match Setup & Official Minigame Entry
## ============================================================================

func _pick_match_seed(round_num: int) -> int:
	if _is_server_sim and not _is_self_test and not _standalone_mode:
		var priv_rng := RandomNumberGenerator.new()
		priv_rng.randomize()
		return priv_rng.randi_range(1, 0x7FFFFFFF)
	return 20261128 + round_num * 97


@rpc("authority", "call_local", "reliable")
func start_round(roster: Array) -> void:
	_load_helpers()
	_is_server_sim = multiplayer.is_server()
	_local_net_id = multiplayer.get_unique_id() if not _standalone_mode else 1
	var round_num: int = 0
	if not roster.is_empty() and roster[0] is Dictionary:
		round_num = int((roster[0] as Dictionary).get("round_number", 0))
	_setup_match_local(round_num, _pick_match_seed(round_num), roster, false)


func player_disconnected(network_id: int) -> void:
	if not _is_server_sim or not _players.has(network_id):
		return
	var p: Dictionary = _players[network_id] as Dictionary
	p["connected"] = false
	p["alive"] = false
	p["action"] = int(C.ACT_DUCK)
	p["locked_in"] = true
	if _phase == PH_CHOOSE:
		for raw_oid in _player_order:
			var oid: int = int(raw_oid)
			if oid == network_id or not _players.has(oid):
				continue
			var op: Dictionary = _players[oid] as Dictionary
			if not bool(op["alive"]):
				continue
			# Never unlock already-locked shooters on target disconnect (prevents leaking action/target via public locked_in snapshot).
			# Unlocked players keep safe preview aim target; locked shooters fallback safely to ACT_GRAB without spending ammo at _resolve_showdown.
			if not bool(op["locked_in"]) and int(op["aim_target_nid"]) == network_id:
				var rem: Array = _eligible_targets_for(oid)
				var next_target: int = int(rem[0]) if not rem.is_empty() else 0
				op["aim_target_nid"] = next_target
				if oid == _local_net_id and _local_pick_target == network_id:
					_local_pick_target = next_target
		if not _local_pick_locked and not _is_valid_target(_local_net_id, _local_pick_target):
			_local_pick_target = _default_target_for(_local_net_id)


func _clear_scene_children() -> void:
	_match_started = false
	_lasers_buffer.clear()
	if _fx_pool != null and _fx_pool.has_method("clear_all"):
		_fx_pool.clear_all()
	for child_node in [_arena_root, _fx_root, _seats_root]:
		if child_node != null and is_instance_valid(child_node):
			child_node.queue_free()
	_arena_root = null
	_fx_root = null
	_seats_root = null
	_stage_handles.clear()
	_seat_rigs.clear()
	_gold_bars.clear()
	_gold_mats.clear()
	_pot_label = null
	_aim_ring = null
	_aim_line = null
	_aim_mat = null
	_lamp_sway = null
	_self_duck_ring = null
	_self_duck_mat = null
	_hover_chip = -1
	_hover_zone = HOV_NONE
	_cur_cursor_alias = ""
	_cursor_acquire_pending = false


func _setup_match_local(round_idx: int, seed_val: int, roster: Array, all_ai: bool = false) -> void:
	_load_helpers()
	_clear_scene_children()
	_map_seed = seed_val + round_idx * 31
	_rng.seed = _map_seed

	if _team != null:
		_team.begin_match(self, roster)

	_phase = PH_PREP
	_round_idx = 0
	_resupplied_round = -1
	_srv_time = 0.0
	_phase_timer = float(C.PREP_DURATION)
	_phase_elapsed = 0.0
	_last_countdown_sec = 4
	_you_marker_timer = float(C.PREP_DURATION)
	_sync_accum = 0.0
	_fx_warmed_up = false
	_early_victory = false
	_client_round_end_locked = false
	_all_cowards_round = false
	_reveal_fx_played_round = -1
	_reveal_fx_dispatch_count = 0
	_pending_reveal_events.clear()
	_choose_fast_forwarded = false
	_client_choose_fast_forwarded = false
	_client_choose_snap_timer = float(C.CHOOSE_DURATION)
	_last_choose_tick_sec = 99
	_last_choose_round_sfx = -1
	_banner_timer = 0.0
	_banner_text = ""
	_final_scores.clear()
	_summary_rows.clear()
	_last_reveal_events.clear()

	_players.clear()
	_player_order.clear()
	_cam_shake = 0.0
	_vis_time = 0.0
	_pending_mouse_clicks.clear()
	_hover_chip = -1
	_hover_zone = HOV_NONE
	_cur_cursor_alias = ""
	_cursor_acquire_pending = false
	_local_pick_action = int(C.ACT_GRAB)
	_local_pick_target = 0
	_local_pick_locked = false
	_local_submit_seq = 0
	_pending_action_acks.clear()

	var sorted_roster: Array = _prepare_sorted_roster(roster)
	_seat_layout = C.compute_seat_layout(sorted_roster.size()) as Array

	_arena_root = Node3D.new()
	_arena_root.name = "ArenaRoot"
	add_child(_arena_root)
	_seats_root = Node3D.new()
	_seats_root.name = "SeatsRoot"
	add_child(_seats_root)
	_fx_root = Node3D.new()
	_fx_root.name = "FxRoot"
	add_child(_fx_root)

	if not _is_self_test and M != null and M.has_method("preload_stage_assets"):
		M.preload_stage_assets()
	_spawn_players(sorted_roster, all_ai)
	for _li in range(sorted_roster.size()):
		_lasers_buffer.append({
			"from": Vector3.ZERO,
			"to": Vector3.FORWARD,
			"color": Color.RED,
			"thickness": 0.026,
			"energy": 2.4,
		})

	if not _is_self_test:
		var local_angle: float = 0.0
		if _players.has(_local_net_id):
			local_angle = float((_players[_local_net_id] as Dictionary).get("seat_angle", 0.0))
		_ensure_environment_and_camera(sorted_roster.size(), local_angle)
		_setup_post_fx()
		_init_audio()
		if M != null and M.has_method("build_stage"):
			_stage_handles = M.build_stage(_arena_root, C, sorted_roster.size()) as Dictionary
			var gb_raw = _stage_handles.get("gold_bars", [])
			if gb_raw is Array:
				_gold_bars = gb_raw as Array
			var gm_raw = _stage_handles.get("gold_mats", [])
			if gm_raw is Array:
				_gold_mats = gm_raw as Array
			_pot_label = _stage_handles.get("pot_label", null) as Label3D
			_aim_ring = _stage_handles.get("aim_ring", null) as MeshInstance3D
			_aim_line = _stage_handles.get("aim_line", null) as MeshInstance3D
			_aim_mat = _stage_handles.get("aim_mat", null) as StandardMaterial3D
			_lamp_sway = _stage_handles.get("lamp_sway", null) as Node3D
			_self_duck_ring = _stage_handles.get("self_duck_ring", null) as MeshInstance3D
			_self_duck_mat = _stage_handles.get("self_duck_mat", null) as StandardMaterial3D
			var g_ori = _stage_handles.get("gold_origin", null)
			if g_ori is Vector3:
				_gold_origin = g_ori as Vector3
		if _fx_pool != null and _fx_pool.has_method("setup"):
			_fx_pool.setup(_fx_root, sorted_roster.size())
		if _hud != null and _hud.has_method("setup"):
			_hud.setup(self)
			_hud.show_summary("", [], false)
			_hud.set_banner("", Color.WHITE, false)
			_hud.set_countdown("", false)

	if _ai_ctrl != null:
		_ai_ctrl.reset_match(_players, _map_seed)

	_init_round_defaults()
	_match_started = true
	if not _is_self_test:
		_set_cursor_visible(true)
		_animate_visuals(0.0)


func _prepare_sorted_roster(roster: Array) -> Array:
	var team_active: bool = _team != null and _team.is_active()
	var list: Array = []
	for raw_r in roster:
		if raw_r is Dictionary:
			list.append((raw_r as Dictionary).duplicate(false))
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if team_active:
			var ta: int = int(a.get("team_id", 0))
			if ta <= 0 and _team != null:
				ta = _team.player_team(int(a.get("network_id", 0)))
			var tb: int = int(b.get("team_id", 0))
			if tb <= 0 and _team != null:
				tb = _team.player_team(int(b.get("network_id", 0)))
			var ka: int = ta if ta > 0 else 999
			var kb: int = tb if tb > 0 else 999
			if ka != kb:
				return ka < kb
		return int(a.get("network_id", 0)) < int(b.get("network_id", 0))
	)
	return list


func _spawn_players(sorted_roster: Array, all_ai: bool) -> void:
	var team_active: bool = _team != null and _team.is_active()
	var local_angle: float = 0.0
	for k in range(sorted_roster.size()):
		if int((sorted_roster[k] as Dictionary).get("network_id", k + 1)) == _local_net_id and k < _seat_layout.size():
			local_angle = float((_seat_layout[k] as Dictionary).get("angle", 0.0))
			break
	for i in range(sorted_roster.size()):
		var r: Dictionary = sorted_roster[i] as Dictionary
		var nid: int = int(r.get("network_id", i + 1))
		var tid: int = int(r.get("team_id", 0))
		if tid <= 0 and _team != null:
			tid = _team.player_team(nid)
		if not team_active:
			tid = 0
		var is_ai: bool = all_ai or bool(r.get("is_ai", nid < 0))
		var nick: String = str(r.get("nickname", "P%d" % nid))
		var cust: Array = r.get("customization", []) as Array
		var seat: Dictionary = _seat_layout[i] as Dictionary if i < _seat_layout.size() else {"pos": Vector3.ZERO, "yaw": 0.0, "angle": 0.0}
		var seat_pos: Vector3 = seat.get("pos", Vector3.ZERO) as Vector3
		var seat_yaw: float = float(seat.get("yaw", 0.0))
		var seat_angle: float = float(seat.get("angle", 0.0))
		var accent: Color = C.team_color(tid) as Color if (team_active and tid > 0) else (C.player_fallback_color(i) as Color)
		var t_tag: String = _team.team_tag(tid) if (team_active and _team != null and tid > 0) else ""

		var rig: Dictionary = {}
		var body_root: Node3D = null
		if not _is_self_test and M != null and M.has_method("build_seat_rig") and _seats_root != null:
			rig = M.build_seat_rig(_seats_root, i, seat_pos, seat_yaw, accent, nick, cust, t_tag, sorted_roster.size(), local_angle) as Dictionary
			_seat_rigs[nid] = rig
			body_root = rig.get("body_root", null) as Node3D
			var is_local: bool = (not is_ai) and (nid == _local_net_id)
			if is_local and body_root != null and is_instance_valid(body_root):
				body_root.add_to_group(&"mpm_local_player")
				body_root.set_meta(&"mpm_local_player", true)
				var l_name := rig.get("name_label", null) as Label3D
				var l_badge := rig.get("badge_label", null) as Label3D
				if l_name != null:
					l_name.position = Vector3(-0.74, 0.72, 0.14)
				if l_badge != null:
					l_badge.position = Vector3(-0.74, 1.02, 0.14)

		var chest_world: Vector3 = seat_pos + Vector3(0.0, 0.88, 0.10).rotated(Vector3.UP, seat_yaw)
		_player_order.append(nid)
		_players[nid] = {
			"network_id": nid,
			"slot_index": i,
			"nickname": nick,
			"team_id": tid,
			"team_tag": t_tag,
			"is_ai": is_ai,
			"connected": true,
			"alive": true,
			"ammo": int(C.START_AMMO),
			"action": int(C.ACT_GRAB),
			"aim_target_nid": 0,
			"locked_in": false,
			"total_gold": 0,
			"round_delta": 0,
			"ammo_gained": 0,
			"outcome_tag": "",
			"knocked_back": false,
			"submit_seq": 0,
			"seat_pos": seat_pos,
			"seat_yaw": seat_yaw,
			"seat_angle": seat_angle,
			"chest_pos": chest_world,
			"accent_color": accent,
		}


func _ensure_environment_and_camera(player_count: int, local_angle: float) -> void:
	if _camera == null or not is_instance_valid(_camera):
		_camera = Camera3D.new()
		_camera.name = "StageCamera"
		_camera.current = true
		add_child(_camera)

	var pose: Dictionary = C.camera_pose_for_local_angle(player_count, local_angle) as Dictionary
	_cam_base_pos = pose.get("pos", Vector3(0.0, 4.45, 6.85)) as Vector3
	_cam_look_at = pose.get("look_at", Vector3(0.0, 0.72, 0.0)) as Vector3
	_camera.fov = float(pose.get("fov", 44.0))
	_camera.position = _cam_base_pos
	_camera.look_at(_cam_look_at, Vector3.UP)

	if get_node_or_null("WorldEnv") == null:
		var env_node := WorldEnvironment.new()
		env_node.name = "WorldEnv"
		var env := Environment.new()
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.background_mode = Environment.BG_COLOR
		env.background_color = Color(0.012, 0.013, 0.015)
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		env.ambient_light_color = Color(0.52, 0.58, 0.66)
		env.ambient_light_energy = 0.23
		env.adjustment_enabled = true
		env.adjustment_brightness = 1.02
		env.adjustment_contrast = 1.12
		env.adjustment_saturation = 0.68
		env.glow_enabled = false
		env.ssao_enabled = true
		env.ssao_radius = 0.68
		env.ssao_intensity = 1.85
		env.ssao_power = 1.45
		env.fog_enabled = true
		env.fog_mode = Environment.FOG_MODE_DEPTH
		env.fog_light_color = Color(0.018, 0.020, 0.024)
		env.fog_depth_begin = 9.5
		env.fog_depth_end = 26.0
		env.fog_depth_curve = 1.25
		env_node.environment = env
		add_child(env_node)


func _setup_post_fx() -> void:
	if _shader_layer != null and is_instance_valid(_shader_layer):
		return
	var post_shader: Shader = null
	var vig_shader: Shader = null
	if ResourceLoader.exists("res://shaders/posterization.gdshader"):
		post_shader = ResourceLoader.load("res://shaders/posterization.gdshader") as Shader
	if ResourceLoader.exists("res://shaders/vignette.gdshader"):
		vig_shader = ResourceLoader.load("res://shaders/vignette.gdshader") as Shader
	if post_shader == null and vig_shader == null:
		return

	_shader_layer = CanvasLayer.new()
	_shader_layer.name = "PostFXLayer"
	_shader_layer.layer = 1
	add_child(_shader_layer)

	var fx_root := Control.new()
	fx_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_shader_layer.add_child(fx_root)

	if vig_shader != null:
		var vig_holder := Control.new()
		vig_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vig_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fx_root.add_child(vig_holder)
		var vig_copy := BackBufferCopy.new()
		vig_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		vig_holder.add_child(vig_copy)
		var vig_rect := ColorRect.new()
		vig_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		vig_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var vm := ShaderMaterial.new()
		vm.shader = vig_shader
		vm.set_shader_parameter("radius", 0.922)
		vm.set_shader_parameter("softness", 0.367)
		vm.set_shader_parameter("intensity", 2.0)
		vm.set_shader_parameter("contrast", 1.572)
		vm.set_shader_parameter("vignette_color", Color(0.0, 0.0, 0.0, 1.0))
		vig_rect.material = vm
		vig_holder.add_child(vig_rect)

	if post_shader != null:
		var post_holder := Control.new()
		post_holder.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		post_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fx_root.add_child(post_holder)
		var post_copy := BackBufferCopy.new()
		post_copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
		post_holder.add_child(post_copy)
		var post_rect := ColorRect.new()
		post_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		post_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pm := ShaderMaterial.new()
		pm.shader = post_shader
		pm.set_shader_parameter("SCREEN_WIDTH", 320.0)
		pm.set_shader_parameter("RED_COMPONENT", 12.0)
		pm.set_shader_parameter("GREEN_COMPONENT", 12.0)
		pm.set_shader_parameter("BLUE_COMPONENT", 12.0)
		post_rect.material = pm
		post_holder.add_child(post_rect)


func _make_audio_player(res_path: String, vol_db: float) -> AudioStreamPlayer:
	if not ResourceLoader.exists(res_path):
		return null
	var st = ResourceLoader.load(res_path)
	if not (st is AudioStream):
		return null
	var ap := AudioStreamPlayer.new()
	ap.stream = st as AudioStream
	ap.volume_db = vol_db
	add_child(ap)
	return ap


func _init_audio() -> void:
	if _sfx_shoot != null:
		return
	_sfx_shoot = _make_audio_player("res://audio/unique/green pea/coach shoot2.ogg", -4.0)
	if _sfx_shoot == null:
		_sfx_shoot = _make_audio_player("res://audio/sfx/manufacture_gun_shoot.ogg", -4.0)
	_sfx_blank = _make_audio_player("res://audio/sfx/click4.ogg", -5.0)
	_sfx_death = _make_audio_player("res://audio/sfx/manufacture_gun_corpse_falling_over.ogg", -4.0)
	_sfx_ding = _make_audio_player("res://audio/sfx/airplane ding.ogg", -4.0)
	_sfx_boom = _make_audio_player("res://audio/sfx/countdown_boom.ogg", -5.0)
	_sfx_horn = _make_audio_player("res://audio/sfx/intermission/definitely_not_a_clown_horn.ogg", -3.0)


func _play_sfx(ap: AudioStreamPlayer) -> void:
	if ap != null and is_instance_valid(ap) and not _is_self_test and _screenshot_path.is_empty() and DisplayServer.get_name() != "headless":
		ap.play()


## ============================================================================
## Eligibility & Target Helpers
## ============================================================================

func _eligible_targets_for(nid: int) -> Array:
	if not _players.has(nid):
		return []
	var me: Dictionary = _players[nid] as Dictionary
	var my_team: int = int(me.get("team_id", 0))
	var team_active: bool = _team != null and _team.is_active()
	var out: Array = []
	for raw_oid in _player_order:
		var oid: int = int(raw_oid)
		if oid == nid:
			continue
		var op: Dictionary = _players[oid] as Dictionary
		if not bool(op.get("alive", true)):
			continue
		if team_active and my_team > 0 and int(op.get("team_id", 0)) == my_team:
			continue
		out.append(oid)
	return out


func _is_valid_target(nid: int, target_nid: int) -> bool:
	if target_nid <= 0 or target_nid == nid or not _players.has(target_nid):
		return false
	var eligible: Array = _eligible_targets_for(nid)
	return eligible.has(target_nid)


func ordered_targets_for(nid: int) -> Array:
	var targets: Array = _eligible_targets_for(nid)
	if targets.size() <= 1 or not _players.has(nid):
		return targets
	var my_angle: float = float((_players[nid] as Dictionary).get("seat_angle", 0.0))
	var cam_pose: Dictionary = C.camera_pose_for_local_angle(maxi(2, _player_order.size()), my_angle) as Dictionary
	var cam_pos: Vector3 = cam_pose.get("pos", Vector3(0.0, 4.45, 6.85)) as Vector3
	var cam_look: Vector3 = cam_pose.get("look_at", Vector3(0.0, 0.72, 0.0)) as Vector3
	var cam_fwd: Vector3 = (cam_look - cam_pos).normalized()
	var cam_right: Vector3 = cam_fwd.cross(Vector3.UP).normalized()
	var ordered: Array = targets.duplicate()
	ordered.sort_custom(func(a_raw, b_raw) -> bool:
		var aid: int = int(a_raw)
		var bid: int = int(b_raw)
		var pa: Vector3 = (_players[aid] as Dictionary).get("seat_pos", Vector3.ZERO) as Vector3 + Vector3(0.0, 1.06, 0.0)
		var pb: Vector3 = (_players[bid] as Dictionary).get("seat_pos", Vector3.ZERO) as Vector3 + Vector3(0.0, 1.06, 0.0)
		var da: Vector3 = pa - cam_pos
		var db: Vector3 = pb - cam_pos
		var sxa: float = cam_right.dot(da) / maxf(0.25, cam_fwd.dot(da))
		var sxb: float = cam_right.dot(db) / maxf(0.25, cam_fwd.dot(db))
		if absf(sxa - sxb) > 0.0005:
			return sxa < sxb
		return aid < bid
	)
	return ordered


func _default_target_for(nid: int) -> int:
	var ordered: Array = ordered_targets_for(nid)
	if ordered.is_empty():
		return 0
	if ordered.size() == 1 or not _players.has(nid):
		return int(ordered[0])
	var me: Dictionary = _players[nid] as Dictionary
	var my_pos: Vector3 = me.get("seat_pos", Vector3.ZERO) as Vector3
	var my_angle: float = float(me.get("seat_angle", 0.0))
	var my_fwd := Vector3(-sin(my_angle), 0.0, -cos(my_angle))
	var best_nid: int = int(ordered[0])
	var best_dot: float = -2.0
	for raw_oid in ordered:
		var oid: int = int(raw_oid)
		var op_pos: Vector3 = (_players[oid] as Dictionary).get("seat_pos", Vector3.ZERO) as Vector3
		var to_op: Vector3 = Vector3(op_pos.x - my_pos.x, 0.0, op_pos.z - my_pos.z)
		var d: float = to_op.normalized().dot(my_fwd) if to_op.length_squared() > 0.001 else 0.0
		if d > best_dot + 0.0005:
			best_dot = d
			best_nid = oid
	return best_nid


func _cycle_local_target(delta: int) -> void:
	var targets: Array = ordered_targets_for(_local_net_id)
	if targets.is_empty():
		return
	var idx: int = targets.find(_local_pick_target)
	if idx < 0:
		_local_pick_target = _default_target_for(_local_net_id)
	else:
		_local_pick_target = int(targets[posmod(idx + delta, targets.size())])


func _init_round_defaults() -> void:
	for raw_nid in _player_order:
		var nid: int = int(raw_nid)
		var p: Dictionary = _players[nid] as Dictionary
		var targets: Array = _eligible_targets_for(nid)
		p["action"] = int(C.ACT_GRAB)
		p["locked_in"] = false
		p["round_delta"] = 0
		p["ammo_gained"] = 0
		p["outcome_tag"] = ""
		p["knocked_back"] = false
		p["submit_seq"] = 0
		p["aim_target_nid"] = int(targets[0]) if not targets.is_empty() else 0
	_local_pick_action = int(C.ACT_GRAB)
	_local_pick_target = _default_target_for(_local_net_id)
	_local_pick_locked = false
	_local_submit_seq = 0
	_pending_mouse_clicks.clear()
	_hover_chip = -1
	_hover_zone = HOV_NONE
	_set_cursor_icon("point")
	if _hud != null and _hud.has_method("set_hover_chip"):
		_hud.set_hover_chip(-1)


## ============================================================================
## Main Loop & Local Input
## ============================================================================

func _process(delta: float) -> void:
	if _is_self_test or not _match_started:
		return
	var dt: float = minf(delta, 0.05)
	_vis_time += dt

	if not _fx_warmed_up and _fx_pool != null and _fx_pool.has_method("warmup_in_frustum"):
		_fx_warmed_up = true
		_fx_pool.warmup_in_frustum(Vector3(0.0, 0.9, 0.0))

	if _you_marker_timer > 0.0:
		_you_marker_timer = maxf(0.0, _you_marker_timer - dt)
	if _banner_timer > 0.0:
		_banner_timer = maxf(0.0, _banner_timer - dt)

	if _owns_cursor and not _is_pause_menu_open():
		if _cursor_acquire_pending:
			_complete_cursor_acquire()
		_enforce_pure_mouse_gm()

	_poll_local_input()

	if _is_server_sim:
		step_simulation(dt)
		if not _standalone_mode and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
			_sync_accum += dt
			var p_cnt: int = _players.size()
			var snap_iv: float = float(C.SNAPSHOT_INTERVAL) if p_cnt <= 8 else (0.066 if p_cnt <= 12 else 0.075)
			if _sync_accum >= snap_iv:
				_sync_accum = 0.0
				_rpc_state_snapshot.rpc(_build_snapshot())
	else:
		_phase_elapsed += dt
		if _phase == PH_CHOOSE:
			var gap: float = _phase_timer - _client_choose_snap_timer
			if gap > 0.0:
				var catch_step: float = maxf(dt, gap * clampf(dt * 10.0, 0.0, 1.0))
				_phase_timer = maxf(_client_choose_snap_timer, _phase_timer - catch_step)
		else:
			_phase_timer = maxf(0.0, _phase_timer - dt)
		_try_play_reveal_fx()

	_animate_visuals(dt)


const CURSOR_META_KEY := &"_bs_cursor_state"


func _get_shared_cursor_state() -> Dictionary:
	if Engine.has_meta(CURSOR_META_KEY):
		var existing = Engine.get_meta(CURSOR_META_KEY)
		if existing is Dictionary:
			return existing as Dictionary
	var created: Dictionary = {"saved": false, "gen": 0}
	Engine.set_meta(CURSOR_META_KEY, created)
	return created


func _cursor_api_enabled() -> bool:
	if not _screenshot_path.is_empty():
		return false
	if _allow_headless_cursor_for_test:
		return true
	return not _is_self_test and DisplayServer.get_name() != "headless"


func _set_cursor_icon(alias: String) -> void:
	if not _cursor_api_enabled():
		return
	if _cur_cursor_alias == alias:
		return
	_cur_cursor_alias = alias
	if get_tree() == null or get_tree().root == null:
		return
	var cm: Node = get_tree().root.get_node_or_null("CursorManager")
	if cm != null and cm.has_method("set_cursor_image"):
		cm.call("set_cursor_image", StringName(alias))


func _enforce_pure_mouse_gm() -> void:
	if get_tree() == null or get_tree().root == null:
		return
	var gm: Node = get_tree().root.get_node_or_null("GameManager")
	if gm != null:
		if bool(gm.get("can_input_switch")):
			gm.set("can_input_switch", false)
		if bool(gm.get("can_set_cursor")):
			gm.set("can_set_cursor", false)
		if int(gm.get("current_input_device")) != 1:
			gm.set("current_input_device", 1)
		var blocker = gm.get("mouse_blocker")
		if blocker is CanvasItem and (blocker as CanvasItem).visible:
			(blocker as CanvasItem).visible = false


func _complete_cursor_acquire() -> void:
	if not _cursor_api_enabled() or not _owns_cursor or _is_pause_menu_open():
		return
	_cursor_acquire_pending = false
	_enforce_pure_mouse_gm()
	var root_node: Node = get_tree().root if (get_tree() != null) else null
	var cm: Node = root_node.get_node_or_null("CursorManager") if root_node != null else null
	if cm != null and is_instance_valid(cm):
		if cm.has_method("set_locked"):
			cm.call("set_locked", false, false)
		if cm.has_method("set_active"):
			cm.call("set_active", true)
		if cm.has_method("set_cursor"):
			cm.call("set_cursor", true, false)
		if cm.has_method("set_mouse_mode"):
			cm.call("set_mouse_mode", Input.MOUSE_MODE_VISIBLE)
		elif DisplayServer.get_name() != "headless":
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	elif DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
	_cur_cursor_alias = ""
	_set_cursor_icon("point")


func _on_pause_menu_unpaused_cursor() -> void:
	if _owns_cursor and not _is_pause_menu_open():
		_complete_cursor_acquire()


func _set_cursor_visible(visible: bool) -> void:
	if not _cursor_api_enabled():
		return
	if not visible and not _owns_cursor:
		return
	var root_node: Node = get_tree().root if (get_tree() != null) else null
	var cm: Node = root_node.get_node_or_null("CursorManager") if root_node != null else null
	var gm: Node = root_node.get_node_or_null("GameManager") if root_node != null else null
	var pm: Node = root_node.get_node_or_null("PauseMenu") if root_node != null else null
	var shared: Dictionary = _get_shared_cursor_state()
	if visible:
		shared["gen"] = int(shared.get("gen", 0)) + 1
		if not bool(shared.get("saved", false)):
			shared["mouse_mode"] = int(Input.get_mouse_mode()) if DisplayServer.get_name() != "headless" else int(Input.MOUSE_MODE_CONFINED_HIDDEN)
			if cm != null:
				var cm_locked: bool = bool(cm.get("locked"))
				shared["cm_locked"] = cm_locked
				shared["cm_active"] = bool(cm.get("active"))
				shared["cm_visible"] = bool(cm.get("visible_after_lock")) if cm_locked else bool(cm.call("is_visible"))
			if gm != null:
				shared["gm_can_set"] = bool(gm.get("can_set_cursor"))
				shared["gm_can_switch"] = bool(gm.get("can_input_switch"))
				shared["gm_dev"] = int(gm.get("current_input_device"))
				var raw_blocker = gm.get("mouse_blocker")
				shared["gm_blocker_vis"] = (raw_blocker as CanvasItem).visible if raw_blocker is CanvasItem else false
			if pm != null:
				shared["pm_vis"] = bool(pm.get("game_target_cursor_visible"))
				shared["pm_act"] = bool(pm.get("game_target_cursor_active"))
				shared["pm_can"] = bool(pm.get("game_target_can_set_cursor"))
				var raw_pm_mode = pm.get("game_target_cursor_mouse_mode")
				shared["pm_mode"] = int(raw_pm_mode) if raw_pm_mode != null else int(Input.MOUSE_MODE_CONFINED)
			shared["saved"] = true
		_owns_cursor = true
		var pause_open_enter: bool = pm != null and bool(pm.get("active"))
		if pm != null:
			pm.set("game_target_can_set_cursor", false)
			pm.set("game_target_cursor_active", true)
			pm.set("game_target_cursor_visible", true)
			pm.set("game_target_cursor_mouse_mode", Input.MOUSE_MODE_VISIBLE)
		if pause_open_enter:
			_cursor_acquire_pending = true
			if pm.has_signal("unpaused"):
				var cb := Callable(self, "_on_pause_menu_unpaused_cursor")
				if not pm.is_connected("unpaused", cb):
					pm.connect("unpaused", cb, Object.CONNECT_ONE_SHOT)
			return
		_complete_cursor_acquire()
	elif _owns_cursor:
		_set_cursor_icon("point")
		_cur_cursor_alias = ""
		_cursor_acquire_pending = false
		_owns_cursor = false
		if pm != null and pm.has_signal("unpaused"):
			var cb := Callable(self, "_on_pause_menu_unpaused_cursor")
			if pm.is_connected("unpaused", cb):
				pm.disconnect("unpaused", cb)
		if not bool(shared.get("saved", false)):
			return
		var my_gen: int = int(shared.get("gen", 0))
		if pm != null:
			pm.set("game_target_can_set_cursor", bool(shared.get("pm_can", false)))
			pm.set("game_target_cursor_active", bool(shared.get("pm_act", false)))
			pm.set("game_target_cursor_visible", bool(shared.get("pm_vis", false)))
			pm.set("game_target_cursor_mouse_mode", int(shared.get("pm_mode", int(Input.MOUSE_MODE_CONFINED))) as Input.MouseMode)
		var apply_restore := func() -> void:
			if int(shared.get("gen", 0)) != my_gen or not bool(shared.get("saved", false)):
				return
			shared["saved"] = false
			if Engine.has_meta(CURSOR_META_KEY) and Engine.get_meta(CURSOR_META_KEY) == shared:
				Engine.remove_meta(CURSOR_META_KEY)
			var saved_mode: Input.MouseMode = int(shared.get("mouse_mode", int(Input.MOUSE_MODE_VISIBLE))) as Input.MouseMode
			var saved_locked: bool = bool(shared.get("cm_locked", false))
			var saved_active: bool = bool(shared.get("cm_active", true))
			var saved_visible: bool = bool(shared.get("cm_visible", false))
			if cm != null and is_instance_valid(cm):
				if cm.has_method("set_locked"):
					cm.call("set_locked", false, false)
				if cm.has_method("set_active"):
					cm.call("set_active", saved_active)
				if cm.has_method("set_cursor"):
					cm.call("set_cursor", saved_visible, false)
				if cm.has_method("set_mouse_mode"):
					cm.call("set_mouse_mode", saved_mode)
				elif DisplayServer.get_name() != "headless":
					Input.set_mouse_mode(saved_mode)
				if saved_locked and cm.has_method("set_locked"):
					cm.call("set_locked", true, false)
			elif DisplayServer.get_name() != "headless":
				Input.set_mouse_mode(saved_mode)
			if gm != null and is_instance_valid(gm):
				gm.set("can_input_switch", bool(shared.get("gm_can_switch", true)))
				gm.set("can_set_cursor", bool(shared.get("gm_can_set", true)))
				gm.set("current_input_device", int(shared.get("gm_dev", 1)))
				var raw_blocker = gm.get("mouse_blocker")
				if raw_blocker is CanvasItem:
					(raw_blocker as CanvasItem).visible = bool(shared.get("gm_blocker_vis", false))
		var pause_open: bool = pm != null and bool(pm.get("active"))
		if pause_open and pm.has_signal("unpaused"):
			pm.connect("unpaused", apply_restore, Object.CONNECT_ONE_SHOT)
			return
		apply_restore.call()


func _is_pause_menu_open() -> bool:
	if get_tree() == null:
		return false
	if get_tree().paused:
		return true
	var root_node: Node = get_tree().root
	if root_node != null:
		var pm: Node = root_node.get_node_or_null("PauseMenu")
		if pm != null and bool(pm.get("active")):
			return true
	return false


static func _point_to_segment_dist_sq(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var ab_len_sq: float = ab.length_squared()
	if ab_len_sq <= 0.0001:
		return p.distance_squared_to(a)
	var t: float = clampf((p - a).dot(ab) / ab_len_sq, 0.0, 1.0)
	var proj: Vector2 = a + ab * t
	return p.distance_squared_to(proj)


func _viewport_hit_scale() -> float:
	var vp: Viewport = get_viewport()
	if vp == null:
		return 1.0
	return maxf(0.75, vp.get_visible_rect().size.y / 720.0)


func _pick_seat_with_dist_sq(mpos: Vector2) -> Dictionary:
	if _camera == null or not is_instance_valid(_camera):
		return {"nid": 0, "dist_sq": INF}
	var max_r: float = 64.0 * _viewport_hit_scale()
	var best_d2: float = max_r * max_r
	var best_nid: int = 0
	for raw_oid in _player_order:
		var oid: int = int(raw_oid)
		if oid == _local_net_id or not _players.has(oid):
			continue
		var p_o: Dictionary = _players[oid] as Dictionary
		if not bool(p_o["alive"]):
			continue
		var sp: Vector3 = p_o.get("seat_pos", Vector3.ZERO) as Vector3
		var low_w: Vector3 = sp + Vector3(0.0, 0.62, 0.0)
		var high_w: Vector3 = sp + Vector3(0.0, 1.32, 0.0)
		if _camera.is_position_behind(low_w) and _camera.is_position_behind(high_w):
			continue
		var a2: Vector2 = _camera.unproject_position(low_w)
		var b2: Vector2 = _camera.unproject_position(high_w)
		var d2: float = _point_to_segment_dist_sq(mpos, a2, b2)
		if d2 <= best_d2:
			best_d2 = d2
			best_nid = oid
	return {"nid": best_nid, "dist_sq": best_d2}


func _pick_seat_under_mouse(mpos: Vector2) -> int:
	return int(_pick_seat_with_dist_sq(mpos)["nid"])


func _pick_rival_under_mouse(mpos: Vector2) -> int:
	var hit_nid: int = _pick_seat_under_mouse(mpos)
	if hit_nid != 0 and _is_valid_target(_local_net_id, hit_nid):
		return hit_nid
	return 0


func _gold_hit_dist_sq(mpos: Vector2) -> float:
	if _camera == null or not is_instance_valid(_camera):
		return INF
	var sc: float = _viewport_hit_scale()
	var best_d2: float = INF
	var center_r2: float = pow(38.0 * sc, 2.0)
	if not _camera.is_position_behind(_gold_origin):
		var cd2: float = mpos.distance_squared_to(_camera.unproject_position(_gold_origin))
		if cd2 <= center_r2:
			best_d2 = cd2
	var bar_r2: float = pow(28.0 * sc, 2.0)
	for raw_bar in _gold_bars:
		var bar := raw_bar as Node3D
		if bar == null or not is_instance_valid(bar) or not bar.visible:
			continue
		var bpos: Vector3 = bar.global_position
		if not _camera.is_position_behind(bpos):
			var bd2: float = mpos.distance_squared_to(_camera.unproject_position(bpos))
			if bd2 <= bar_r2 and bd2 < best_d2:
				best_d2 = bd2
	return best_d2


func _is_mouse_over_gold(mpos: Vector2) -> bool:
	return _gold_hit_dist_sq(mpos) < INF


func _is_mouse_over_local_seat(mpos: Vector2) -> bool:
	if _camera == null or not is_instance_valid(_camera) or not _players.has(_local_net_id):
		return false
	var sp: Vector3 = (_players[_local_net_id] as Dictionary).get("seat_pos", Vector3.ZERO) as Vector3
	var hit_w: Vector3 = sp + Vector3(0.0, 0.58, 0.0)
	if _camera.is_position_behind(hit_w):
		return false
	return mpos.distance_to(_camera.unproject_position(hit_w)) <= 76.0 * _viewport_hit_scale()


func _resolve_world_pick(mpos: Vector2) -> Dictionary:
	var seat_res: Dictionary = _pick_seat_with_dist_sq(mpos)
	var hit_seat: int = int(seat_res["nid"])
	var seat_d2: float = float(seat_res["dist_sq"])
	var gold_d2: float = _gold_hit_dist_sq(mpos)
	if gold_d2 < INF and (hit_seat == 0 or gold_d2 <= seat_d2):
		return {"zone": HOV_GOLD, "seat": 0}
	if hit_seat != 0:
		return {"zone": HOV_RIVAL, "seat": hit_seat}
	if _is_mouse_over_local_seat(mpos):
		return {"zone": HOV_SELF, "seat": _local_net_id}
	return {"zone": HOV_NONE, "seat": 0}


func _poll_local_input() -> void:
	if not _screenshot_path.is_empty():
		return
	var can_act: bool = (_phase == PH_CHOOSE and not _local_pick_locked and _players.has(_local_net_id) and not _is_pause_menu_open())
	if can_act:
		var lp: Dictionary = _players[_local_net_id] as Dictionary
		if bool(lp["is_ai"]) or not bool(lp["alive"]):
			can_act = false
	if not can_act:
		_pending_mouse_clicks.clear()
		if _hover_chip != -1:
			_hover_chip = -1
			if _hud != null and _hud.has_method("set_hover_chip"):
				_hud.set_hover_chip(-1)
		_hover_zone = HOV_NONE
		_set_cursor_icon("point")
		return

	var lp: Dictionary = _players[_local_net_id] as Dictionary
	var vp: Viewport = get_viewport()
	var mpos: Vector2 = vp.get_mouse_position() if vp != null else _last_mouse_pos
	var cm_node: Node = get_tree().root.get_node_or_null("CursorManager") if (get_tree() != null and get_tree().root != null) else null
	if _owns_cursor and _cursor_api_enabled() and (_cursor_acquire_pending or (cm_node != null and (not bool(cm_node.get("active")) or not bool(cm_node.call("is_visible"))))):
		_complete_cursor_acquire()
	var cursor_ready: bool = true if cm_node == null else bool(cm_node.call("is_visible"))

	if cursor_ready:
		_last_mouse_pos = mpos
		var chip_hov: int = _hud.hit_test_chip(mpos) if (_hud != null and _hud.has_method("hit_test_chip")) else -1
		if chip_hov != _hover_chip:
			_hover_chip = chip_hov
			if _hud != null and _hud.has_method("set_hover_chip"):
				_hud.set_hover_chip(chip_hov)
		var has_ammo: bool = int(lp["ammo"]) > 0
		var next_zone: int = HOV_NONE
		var next_cursor: String = "point"
		if chip_hov == 0:
			next_zone = HOV_GOLD
			next_cursor = "grab"
		elif chip_hov == 1:
			next_zone = HOV_RIVAL if has_ammo else HOV_NONE
			next_cursor = "hover" if has_ammo else "invalid"
		elif chip_hov == 2:
			next_zone = HOV_SELF
			next_cursor = "hover"
		else:
			var world_pick: Dictionary = _resolve_world_pick(mpos)
			var w_zone: int = int(world_pick["zone"])
			var w_seat: int = int(world_pick["seat"])
			if w_zone == HOV_RIVAL:
				if _is_valid_target(_local_net_id, w_seat):
					_local_pick_target = w_seat
					next_zone = HOV_RIVAL
					next_cursor = "hover" if has_ammo else "invalid"
				else:
					next_cursor = "invalid"
			elif w_zone == HOV_SELF:
				next_zone = HOV_SELF
				next_cursor = "hover"
			elif w_zone == HOV_GOLD:
				next_zone = HOV_GOLD
				next_cursor = "grab"
		_hover_zone = next_zone
		_set_cursor_icon(next_cursor)

	var locked_now: bool = false
	var try_shoot: bool = false
	if not _pending_mouse_clicks.is_empty():
		var ev_click: Dictionary = _pending_mouse_clicks.pop_front() as Dictionary
		_pending_mouse_clicks.clear()
		var btn_idx: int = int(ev_click.get("btn", 0))
		var click_pos: Vector2 = ev_click.get("pos", mpos) as Vector2
		if btn_idx == MOUSE_BUTTON_RIGHT:
			_local_pick_action = int(C.ACT_DUCK)
			_local_pick_locked = true
			locked_now = true
		elif btn_idx == MOUSE_BUTTON_LEFT:
			var click_chip: int = _hud.hit_test_chip(click_pos) if (_hud != null and _hud.has_method("hit_test_chip")) else -1
			if click_chip == 0:
				_local_pick_action = int(C.ACT_GRAB)
				_local_pick_locked = true
				locked_now = true
			elif click_chip == 2:
				_local_pick_action = int(C.ACT_DUCK)
				_local_pick_locked = true
				locked_now = true
			elif click_chip == 1:
				try_shoot = true
			else:
				var world_click: Dictionary = _resolve_world_pick(click_pos)
				var c_zone: int = int(world_click["zone"])
				var c_seat: int = int(world_click["seat"])
				if c_zone == HOV_RIVAL and _is_valid_target(_local_net_id, c_seat):
					_local_pick_target = c_seat
					try_shoot = true
				elif c_zone == HOV_SELF:
					_local_pick_action = int(C.ACT_DUCK)
					_local_pick_locked = true
					locked_now = true
				elif c_zone == HOV_GOLD:
					_local_pick_action = int(C.ACT_GRAB)
					_local_pick_locked = true
					locked_now = true

	if try_shoot:
		if int(lp["ammo"]) > 0 and _is_valid_target(_local_net_id, _local_pick_target):
			_local_pick_action = int(C.ACT_SHOOT)
			_local_pick_locked = true
			locked_now = true
		elif int(lp["ammo"]) <= 0:
			_play_sfx(_sfx_blank)
			_set_banner_local(_pick_loc("NO AMMO LEFT — CLICK GOLD OR YOURSELF!", "没有子弹了 — 点击金条抢钱或点自己缩头!", "沒有子彈了 — 點擊金條搶錢或點自己縮頭!"), Color(1.0, 0.45, 0.30), 1.0)

	if locked_now:
		_play_sfx(_sfx_blank)
		_set_cursor_icon("point")
		_local_submit_seq += 1
		if _is_server_sim:
			_apply_action_choice(_local_net_id, _local_pick_action, _local_pick_target, true, _local_submit_seq)
		elif multiplayer.has_multiplayer_peer():
			_rpc_submit_action.rpc_id(1, _round_idx, _local_submit_seq, _local_pick_action, _local_pick_target, true)


func _handle_client_submit(pid: int, round_idx: int, submit_seq: int, action: int, target_nid: int, locked_in: bool) -> Dictionary:
	var accepted: bool = false
	if _phase == PH_CHOOSE and round_idx == _round_idx:
		accepted = _apply_action_choice(pid, action, target_nid, locked_in, submit_seq)
	if not _players.has(pid):
		return {}
	var p: Dictionary = _players[pid] as Dictionary
	# Echo higher same-round request seq on rejections so clients never remain stuck locked locally.
	if not accepted and round_idx == _round_idx and submit_seq > int(p.get("submit_seq", 0)):
		p["submit_seq"] = submit_seq
	return {
		"round_idx": _round_idx,
		"submit_seq": int(p.get("submit_seq", 0)),
		"action": int(p["action"]),
		"target_nid": int(p["aim_target_nid"]),
		"locked_in": bool(p["locked_in"]),
	}


@rpc("any_peer", "call_local", "reliable")
func _rpc_submit_action(round_idx: int, submit_seq: int, action: int, target_nid: int, locked_in: bool) -> void:
	if not _is_server_sim:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	var pid: int = 1 if sender == 0 else sender
	var ack: Dictionary = _handle_client_submit(pid, round_idx, submit_seq, action, target_nid, locked_in)
	if not ack.is_empty() and sender > 1 and not _standalone_mode and multiplayer.has_multiplayer_peer() and Array(multiplayer.get_peers()).has(sender):
		_rpc_action_ack.rpc_id(sender, int(ack["round_idx"]), int(ack["submit_seq"]), int(ack["action"]), int(ack["target_nid"]), bool(ack["locked_in"]))


@rpc("authority", "call_remote", "reliable")
func _rpc_action_ack(round_idx: int, submit_seq: int, action: int, target_nid: int, locked_in: bool) -> void:
	if _is_server_sim:
		return
	if round_idx < _round_idx:
		return
	if round_idx > _round_idx:
		var prev_pending: Dictionary = _pending_action_acks.get(round_idx, {}) as Dictionary
		if submit_seq >= int(prev_pending.get("submit_seq", 0)):
			_pending_action_acks[round_idx] = {
				"submit_seq": submit_seq,
				"action": action,
				"target_nid": target_nid,
				"locked_in": locked_in,
			}
		return
	if submit_seq < _local_submit_seq:
		return
	_local_submit_seq = submit_seq
	_local_pick_action = action
	_local_pick_target = target_nid
	_local_pick_locked = locked_in


func _apply_action_choice(nid: int, action: int, target_nid: int, locked_in: bool, submit_seq: int = 0) -> bool:
	if _phase != PH_CHOOSE or not _players.has(nid):
		return false
	var p: Dictionary = _players[nid] as Dictionary
	if not bool(p["alive"]) or bool(p["locked_in"]):
		return false
	if submit_seq > 0 and submit_seq < int(p.get("submit_seq", 0)):
		return false
	var act: int = clampi(action, int(C.ACT_GRAB), int(C.ACT_DUCK))
	if act == int(C.ACT_SHOOT):
		if int(p["ammo"]) <= 0:
			return false
		if not _is_valid_target(nid, target_nid):
			return false
		p["aim_target_nid"] = target_nid
	elif _is_valid_target(nid, target_nid):
		p["aim_target_nid"] = target_nid
	if submit_seq > 0:
		p["submit_seq"] = submit_seq
	# Un-locked previews stay non-committal (ACT_GRAB until locked)
	p["action"] = act if locked_in else int(C.ACT_GRAB)
	p["locked_in"] = locked_in
	return true


## ============================================================================
## 1-Phase Server Simulation & RPS Showdown Resolution
## ============================================================================

func _step_prep() -> void:
	if _phase_timer <= 0.0:
		_begin_choose_phase()


func _begin_choose_phase() -> void:
	_phase = PH_CHOOSE
	_phase_timer = float(C.CHOOSE_DURATION)
	_choose_deadline_timer = float(C.CHOOSE_DURATION)
	_choose_fast_forwarded = false
	_client_choose_fast_forwarded = false
	_client_choose_snap_timer = _phase_timer
	_phase_elapsed = 0.0
	_last_choose_tick_sec = 99
	if _round_idx > 0 and _last_choose_round_sfx != _round_idx:
		_last_choose_round_sfx = _round_idx
		_play_sfx(_sfx_ding)
	_all_cowards_round = false
	_last_reveal_events.clear()
	_init_round_defaults()

	var bonus_msg: String = ""
	if _round_idx == int(C.RESUPPLY_ROUND_IDX) and _resupplied_round < _round_idx:
		_resupplied_round = _round_idx
		for raw_nid in _player_order:
			var p: Dictionary = _players[raw_nid] as Dictionary
			if bool(p["alive"]) and int(p["ammo"]) < int(C.MAX_AMMO):
				p["ammo"] = int(p["ammo"]) + 1
		bonus_msg = _pick_loc("  ·  +1 AMMO DROP!", "  ·  全员补给 +1 子弹!", "  ·  全員補給 +1 子彈!")

	if _ai_ctrl != null and _ai_ctrl.has_method("reset_round"):
		_ai_ctrl.reset_round(_round_idx, _players, _map_seed)

	var btxt: String = _pick_loc(
		"ROUND %d/%d — POT $%d%s",
		"第 %d/%d 轮 — 奖金 $%d%s",
		"第 %d/%d 輪 — 獎金 $%d%s"
	) % [_round_idx + 1, int(C.TOTAL_ROUNDS), int(C.round_pool(_round_idx)), bonus_msg]
	var bcol := Color(1.0, 0.84, 0.28)
	_set_banner_local(btxt, bcol, 2.2)
	if not _standalone_mode and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_phase_banner.rpc(btxt, bcol, 2.2)


func _step_choose() -> void:
	var team_active: bool = _team != null and _team.is_active()
	for raw_nid in _player_order:
		var nid: int = int(raw_nid)
		var p: Dictionary = _players[nid] as Dictionary
		if not bool(p["alive"]) or not bool(p["is_ai"]) or bool(p["locked_in"]):
			continue
		if _ai_ctrl != null and _ai_ctrl.has_method("compute_choose_decision"):
			var dec: Dictionary = _ai_ctrl.compute_choose_decision(nid, _round_idx, _phase_elapsed, _players, team_active, int(C.TOTAL_ROUNDS)) as Dictionary
			if not dec.is_empty():
				_apply_action_choice(nid, int(dec.get("action", int(C.ACT_GRAB))), int(dec.get("target_nid", 0)), true)

	var all_locked: bool = true
	var connected_alive: int = 0
	for raw_nid in _player_order:
		var p: Dictionary = _players[raw_nid] as Dictionary
		if bool(p["alive"]) and bool(p["connected"]):
			connected_alive += 1
			if not bool(p["locked_in"]):
				all_locked = false
				break
	if connected_alive > 0 and all_locked and _phase_timer > float(C.CHOOSE_FAST_FORWARD):
		_choose_fast_forwarded = true
		_phase_timer = float(C.CHOOSE_FAST_FORWARD)

	if _phase_timer <= 0.0:
		_enter_reveal_phase()


func _enter_reveal_phase() -> void:
	for raw_nid in _player_order:
		var nid: int = int(raw_nid)
		var p: Dictionary = _players[nid] as Dictionary
		if not bool(p["alive"]):
			continue
		if not bool(p["locked_in"]):
			p["action"] = int(C.ACT_GRAB)
			p["locked_in"] = true
			p["submit_seq"] = int(p.get("submit_seq", 0)) + 1
		if nid == _local_net_id:
			_local_pick_action = int(p["action"])
			_local_pick_target = int(p["aim_target_nid"])
			_local_pick_locked = true
			_local_submit_seq = maxi(_local_submit_seq, int(p.get("submit_seq", 1)))
		elif not _standalone_mode and multiplayer.has_multiplayer_peer() and nid > 1 and not bool(p["is_ai"]) and bool(p["connected"]) and Array(multiplayer.get_peers()).has(nid):
			_rpc_action_ack.rpc_id(nid, _round_idx, maxi(1, int(p.get("submit_seq", 1))), int(p["action"]), int(p["aim_target_nid"]), true)

	_phase = PH_REVEAL
	_phase_timer = float(C.REVEAL_DURATION)
	_phase_elapsed = 0.0

	_resolve_showdown()


func _resolve_showdown() -> void:
	var pool: int = int(C.round_pool(_round_idx))
	var grabbers: Array = []
	var shooters: Array = []
	var duckers: Array = []

	for raw_nid in _player_order:
		var nid: int = int(raw_nid)
		var p: Dictionary = _players[nid] as Dictionary
		if not bool(p["alive"]):
			continue
		var act: int = int(p["action"])
		var targ: int = int(p["aim_target_nid"])
		if act == int(C.ACT_SHOOT) and (int(p["ammo"]) <= 0 or not _is_valid_target(nid, targ)):
			act = int(C.ACT_GRAB)
			p["action"] = act
		p["round_delta"] = 0
		p["ammo_gained"] = 0
		p["outcome_tag"] = ""
		p["knocked_back"] = false

		if act == int(C.ACT_GRAB):
			grabbers.append(nid)
		elif act == int(C.ACT_SHOOT):
			p["ammo"] = maxi(0, int(p["ammo"]) - 1)
			shooters.append(nid)
		else:
			duckers.append(nid)

	# Steal share is based on everyone who originally reached for the pot
	var stolen_grab_base: int = int(pool / grabbers.size()) if not grabbers.is_empty() else 0

	# Detect mutual shoot clashes (A shoots B and B shoots A)
	var clash_set: Dictionary = {}
	var events: Array = []
	for raw_a in shooters:
		var a: int = int(raw_a)
		if clash_set.has(a):
			continue
		var pa: Dictionary = _players[a] as Dictionary
		var ta: int = int(pa["aim_target_nid"])
		if shooters.has(ta):
			var pb: Dictionary = _players[ta] as Dictionary
			if int(pb["aim_target_nid"]) == a:
				clash_set[a] = true
				clash_set[ta] = true
				pa["outcome_tag"] = "clash"
				pb["outcome_tag"] = "clash"
				pa["knocked_back"] = true
				pb["knocked_back"] = true
				events.append({"kind": "clash", "from": a, "to": ta})

	# Group non-clash shooters by target
	var shooters_on_target: Dictionary = {}
	for raw_s in shooters:
		var s: int = int(raw_s)
		if clash_set.has(s):
			continue
		var ps: Dictionary = _players[s] as Dictionary
		var targ: int = int(ps["aim_target_nid"])
		if not shooters_on_target.has(targ):
			shooters_on_target[targ] = []
		(shooters_on_target[targ] as Array).append(s)

	var blasted_grabbers: Dictionary = {}
	var any_robbery: bool = false
	var any_bait: bool = false

	for raw_targ in shooters_on_target.keys():
		var targ: int = int(raw_targ)
		var attackers: Array = shooters_on_target[raw_targ] as Array
		if not _players.has(targ):
			continue
		var pt: Dictionary = _players[targ] as Dictionary
		var t_act: int = int(pt["action"])

		if t_act == int(C.ACT_GRAB):
			blasted_grabbers[targ] = true
			pt["knocked_back"] = true
			pt["outcome_tag"] = "blasted"
			pt["round_delta"] = 0
			var total_loot: int = stolen_grab_base + int(C.TAKEDOWN_BONUS)
			var cut: int = int(total_loot / attackers.size())
			any_robbery = true
			for raw_att in attackers:
				var att: int = int(raw_att)
				var patt: Dictionary = _players[att] as Dictionary
				patt["round_delta"] = int(patt["round_delta"]) + cut
				patt["outcome_tag"] = "robbed"
				events.append({"kind": "shoot_grabber", "from": att, "to": targ, "gain": cut})

		elif t_act == int(C.ACT_DUCK):
			any_bait = true
			var att_cnt: int = attackers.size()
			var bait_gold: int = int(C.BAIT_BONUS) * att_cnt
			var old_ammo: int = int(pt["ammo"])
			var new_ammo: int = mini(int(C.MAX_AMMO), old_ammo + att_cnt)
			pt["outcome_tag"] = "baited"
			pt["round_delta"] = int(pt["round_delta"]) + bait_gold
			pt["ammo"] = new_ammo
			pt["ammo_gained"] = int(pt["ammo_gained"]) + (new_ammo - old_ammo)
			for raw_att in attackers:
				var att: int = int(raw_att)
				var patt: Dictionary = _players[att] as Dictionary
				if str(patt["outcome_tag"]).is_empty():
					patt["outcome_tag"] = "blocked"
				events.append({"kind": "shoot_shield", "from": att, "to": targ})

		else:
			pt["knocked_back"] = true
			if str(pt["outcome_tag"]).is_empty():
				pt["outcome_tag"] = "blasted"
			for raw_att in attackers:
				var att: int = int(raw_att)
				var patt: Dictionary = _players[att] as Dictionary
				patt["round_delta"] = int(patt["round_delta"]) + int(C.TAKEDOWN_BONUS)
				patt["outcome_tag"] = "quickdraw"
				events.append({"kind": "shoot_hit", "from": att, "to": targ, "gain": int(C.TAKEDOWN_BONUS)})

	# Un-shot Grabbers evenly split the full pot (blasted grabbers excluded from denominator!)
	var surviving_grabbers: Array = []
	for raw_g in grabbers:
		var g: int = int(raw_g)
		if not blasted_grabbers.has(g):
			surviving_grabbers.append(g)
	var unshot_share: int = int(pool / surviving_grabbers.size()) if not surviving_grabbers.is_empty() else 0
	for raw_sg in surviving_grabbers:
		var sg: int = int(raw_sg)
		var pg: Dictionary = _players[sg] as Dictionary
		pg["round_delta"] = unshot_share
		pg["outcome_tag"] = "grabbed"
		if unshot_share > 0:
			events.append({"kind": "grab_payout", "to": sg, "gain": unshot_share})

	for raw_d in duckers:
		var d: int = int(raw_d)
		var pd: Dictionary = _players[d] as Dictionary
		if str(pd["outcome_tag"]).is_empty():
			pd["outcome_tag"] = "ducked"

	for raw_nid in _player_order:
		var p: Dictionary = _players[raw_nid] as Dictionary
		p["total_gold"] = int(p["total_gold"]) + int(p["round_delta"])

	_all_cowards_round = grabbers.is_empty() and shooters.is_empty()
	_last_reveal_events = events

	var btxt: String = _pick_loc("GOLD SPLIT!", "金条分红!", "金條分紅!")
	var bcol := Color(1.0, 0.84, 0.24)
	if _all_cowards_round:
		btxt = _pick_loc("ALL DUCKED — GOLD CONFISCATED!", "全员抱头 — 奖金没收!", "全員抱頭 — 獎金沒收!")
		bcol = Color(1.0, 0.44, 0.36)
	elif any_robbery:
		btxt = _pick_loc("HEIST ROBBERY! GRABBER BLASTED!", "当场抢劫! 贪心鬼被轰飞!", "當場搶劫! 貪心鬼被轟飛!")
		bcol = Color(1.0, 0.36, 0.28)
	elif any_bait:
		btxt = _pick_loc("BAITED THE SHOT! +$30/SHOT & +AMMO!", "完美诱骗空枪! +$30/人 与 +弹药!", "完美誘騙空槍! +$30/人 與 +彈藥!")
		bcol = Color(0.42, 0.98, 0.58)
	elif not clash_set.is_empty():
		btxt = _pick_loc("BULLET CLASH IN MID-AIR!", "双方对射互爆!", "雙方對射互爆!")
		bcol = Color(1.0, 0.68, 0.28)

	_set_banner_local(btxt, bcol, 2.2)
	if not _standalone_mode and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_reveal_resolution.rpc(_round_idx, events, btxt, bcol, _all_cowards_round)


const REVEAL_FIRE_TIME := 0.42
const REVEAL_KNOCKBACK_TIME := 0.50


func _is_shooter_gun_active(nid: int) -> bool:
	if not _players.has(nid):
		return false
	var p: Dictionary = _players[nid] as Dictionary
	if not bool(p["alive"]):
		return false
	if bool(p.get("knocked_back", false)) and _phase_elapsed >= REVEAL_KNOCKBACK_TIME:
		return false
	if _seat_rigs.has(nid):
		var rig: Dictionary = _seat_rigs[nid] as Dictionary
		var gp := rig.get("gun_pivot", null) as Node3D
		if gp != null and is_instance_valid(gp) and not gp.visible:
			return false
	return true


func _try_play_reveal_fx() -> void:
	if _phase != PH_REVEAL or _reveal_fx_played_round == _round_idx or _phase_elapsed < REVEAL_FIRE_TIME:
		return
	var evs: Array = _last_reveal_events
	var cowards: bool = _all_cowards_round
	if not _is_server_sim:
		if not _pending_reveal_events.has(_round_idx):
			return
		var bundle: Dictionary = _pending_reveal_events[_round_idx] as Dictionary
		evs = bundle.get("events", []) as Array
		cowards = bool(bundle.get("all_cowards", false))
	_reveal_fx_played_round = _round_idx
	_reveal_fx_dispatch_count += 1
	_apply_reveal_fx_local(evs, cowards)


func _apply_reveal_fx_local(events: Array, all_cowards: bool) -> void:
	if _is_self_test:
		return
	var any_shot: bool = false
	var any_clash: bool = false
	var any_blast: bool = false
	var any_gold: bool = false

	for raw_ev in events:
		if not (raw_ev is Dictionary):
			continue
		var ev: Dictionary = raw_ev as Dictionary
		var kind: String = str(ev.get("kind", ""))
		var from_nid: int = int(ev.get("from", 0))
		var to_nid: int = int(ev.get("to", 0))
		if kind == "clash":
			any_shot = true
			any_clash = true
			var a_gun_active: bool = _is_shooter_gun_active(from_nid)
			var b_gun_active: bool = _is_shooter_gun_active(to_nid)
			var pa: Vector3 = _get_muzzle_world_pos(from_nid) if a_gun_active else _get_chest_world_pos(from_nid)
			var pb: Vector3 = _get_muzzle_world_pos(to_nid) if b_gun_active else _get_chest_world_pos(to_nid)
			var mid: Vector3 = (pa + pb) * 0.5
			if _fx_pool != null:
				if a_gun_active:
					_fx_pool.trigger_live_shot(pa, mid, from_nid)
				if b_gun_active:
					_fx_pool.trigger_live_shot(pb, mid, to_nid)
				_fx_pool.trigger_clash_spark(mid)
			if a_gun_active:
				_eject_shooter_shell(from_nid)
			if b_gun_active:
				_eject_shooter_shell(to_nid)
		elif kind == "shoot_grabber" or kind == "shoot_hit":
			any_shot = true
			any_blast = true
			var hit_pos: Vector3 = _get_chest_world_pos(to_nid)
			var can_fire_fx: bool = _is_shooter_gun_active(from_nid)
			if _fx_pool != null:
				if can_fire_fx:
					var from_pos: Vector3 = _get_muzzle_world_pos(from_nid)
					_fx_pool.trigger_live_shot(from_pos, hit_pos, from_nid)
				_fx_pool.trigger_blood_hit(hit_pos)
				if kind == "shoot_grabber" and _players.has(from_nid):
					_fx_pool.trigger_gold_payout(_gold_origin, (_players[from_nid] as Dictionary)["seat_pos"] as Vector3 + Vector3(0.0, 1.0, 0.0))
					any_gold = true
			if can_fire_fx:
				_eject_shooter_shell(from_nid)
		elif kind == "shoot_shield":
			any_shot = true
			any_clash = true
			var can_fire_shield: bool = _is_shooter_gun_active(from_nid)
			var shield_pos: Vector3 = _get_shield_world_pos(to_nid)
			if _fx_pool != null:
				if can_fire_shield:
					var fp: Vector3 = _get_shot_origin_world_pos(from_nid, to_nid)
					_fx_pool.trigger_live_shot(fp, shield_pos, from_nid)
				_fx_pool.trigger_clash_spark(shield_pos)
				_fx_pool.trigger_blank_click(shield_pos)
			if can_fire_shield:
				_eject_shooter_shell(from_nid)
			if _seat_rigs.has(to_nid):
				(_seat_rigs[to_nid] as Dictionary)["shield_hit_timer"] = 0.28
		elif kind == "grab_payout" and _players.has(to_nid):
			any_gold = true
			if _fx_pool != null:
				_fx_pool.trigger_gold_payout(_gold_origin, (_players[to_nid] as Dictionary)["seat_pos"] as Vector3 + Vector3(0.0, 1.0, 0.0))

	if all_cowards:
		_play_sfx(_sfx_horn)
	if any_shot:
		_play_sfx(_sfx_shoot)
		_cam_shake = 0.72
	if any_clash:
		_play_sfx(_sfx_blank)
	if any_blast:
		_play_sfx(_sfx_death)
		_cam_shake = 0.90
	if any_gold and not all_cowards:
		_play_sfx(_sfx_ding)


func _step_reveal() -> void:
	_try_play_reveal_fx()

	if _phase_timer > 0.0:
		return

	# Only end early if zero connected active players remain; otherwise complete all 5 rounds
	var any_active: bool = false
	for raw_nid in _player_order:
		var p: Dictionary = _players[raw_nid] as Dictionary
		if bool(p["alive"]) and bool(p["connected"]):
			any_active = true
			break
	if not any_active:
		_early_victory = true
		_finish_match()
		return
	if _round_idx + 1 >= int(C.TOTAL_ROUNDS):
		_finish_match()
	else:
		_round_idx += 1
		_begin_choose_phase()


func _finish_match() -> void:
	if _phase == PH_ENDED:
		return
	_phase = PH_ENDED

	var team_active: bool = _team != null and _team.is_active()
	var alive_ids: Array = []
	for raw_nid in _player_order:
		var p: Dictionary = _players[raw_nid] as Dictionary
		if bool(p["alive"]):
			alive_ids.append(int(raw_nid))

	var entries: Array = []
	for raw_nid in _player_order:
		var p: Dictionary = _players[raw_nid] as Dictionary
		entries.append({
			"network_id": int(p["network_id"]),
			"nickname": str(p["nickname"]),
			"team_id": int(p["team_id"]),
			"team_tag": str(p["team_tag"]),
			"gold": int(p["total_gold"]),
			"ammo": int(p["ammo"]),
			"alive": bool(p["alive"]),
			"is_local": (not bool(p["is_ai"])) and (int(p["network_id"]) == _local_net_id),
		})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if bool(a["alive"]) != bool(b["alive"]):
			return bool(a["alive"])
		if int(a["gold"]) != int(b["gold"]):
			return int(a["gold"]) > int(b["gold"])
		return int(a["network_id"]) < int(b["network_id"])
	)

	_summary_rows.clear()
	var prev_rank: int = 1
	for i in range(entries.size()):
		var cur_e: Dictionary = entries[i] as Dictionary
		var row: Dictionary = cur_e.duplicate(false)
		if i > 0:
			var prev_e: Dictionary = entries[i - 1] as Dictionary
			if bool(cur_e["alive"]) != bool(prev_e["alive"]) or int(cur_e["gold"]) != int(prev_e["gold"]):
				prev_rank = i + 1
		row["rank"] = prev_rank
		_summary_rows.append(row)

	var raw_scores: Dictionary = {}
	var winner_tid: int = 0

	if team_active:
		var team_gold: Dictionary = {}
		var team_alive: Dictionary = {}
		for raw_e in entries:
			var e: Dictionary = raw_e as Dictionary
			var tid: int = int(e["team_id"])
			if tid <= 0:
				continue
			team_gold[tid] = int(team_gold.get(tid, 0)) + int(e["gold"])
			if bool(e["alive"]):
				team_alive[tid] = true
		var ranked_teams: Array = []
		for raw_tid in team_gold.keys():
			var tid: int = int(raw_tid)
			ranked_teams.append({
				"tid": tid,
				"gold": int(team_gold[tid]),
				"alive": bool(team_alive.get(tid, false)),
			})
		ranked_teams.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			if _early_victory and bool(a["alive"]) != bool(b["alive"]):
				return bool(a["alive"])
			if int(a["gold"]) != int(b["gold"]):
				return int(a["gold"]) > int(b["gold"])
			return int(a["tid"]) < int(b["tid"])
		)
		var team_pts: Dictionary = {}
		var t_total: int = ranked_teams.size()
		var t_rank_idx: int = 0
		for ti in range(t_total):
			var rt: Dictionary = ranked_teams[ti] as Dictionary
			if ti > 0:
				var prev_rt: Dictionary = ranked_teams[ti - 1] as Dictionary
				var same_alive: bool = (not _early_victory) or (bool(rt["alive"]) == bool(prev_rt["alive"]))
				if not same_alive or int(rt["gold"]) != int(prev_rt["gold"]):
					t_rank_idx = ti
			team_pts[int(rt["tid"])] = maxi(1, t_total - t_rank_idx)
		if not ranked_teams.is_empty():
			winner_tid = int((ranked_teams[0] as Dictionary)["tid"])
		for raw_e in entries:
			var e: Dictionary = raw_e as Dictionary
			var nid: int = int(e["network_id"])
			var tid: int = int(e["team_id"])
			raw_scores[nid] = int(team_pts.get(tid, 1))
		_final_scores = _team.sync_scores(raw_scores, alive_ids) as Dictionary
		_team.notify_round_win(_final_scores, self)
		if not _standalone_mode:
			_team.mark_scores_applied(self)
	else:
		var total_p: int = _summary_rows.size()
		var sb = Engine.get_meta(&"mpgm_score_balancer", null)
		for raw_row in _summary_rows:
			var row: Dictionary = raw_row as Dictionary
			var rk: int = clampi(int(row["rank"]), 1, maxi(1, total_p))
			var pts: int = 1
			if sb != null:
				pts = int(sb.call("ranked_score_1based", rk, total_p))
			elif total_p <= 4:
				pts = maxi(1, total_p - rk + 1)
			else:
				var cap: int = 4 if total_p <= 8 else 5
				var idx_bot: int = total_p - rk
				var b_sc: int = cap if idx_bot == total_p - 1 else mini(cap - 1, roundi(float(idx_bot) / float(maxi(1, total_p - 1)) * float(cap)))
				pts = 1 + b_sc
			raw_scores[int(row["network_id"])] = pts
		_final_scores = raw_scores
		if not _standalone_mode and _team != null:
			_team.mark_scores_applied(self)

	var title: String = _pick_loc("FINAL RESULTS", "最终结算", "最終結算")
	if team_active and winner_tid > 0 and _team != null:
		title = _team.team_win_banner(winner_tid)
	elif not _summary_rows.is_empty():
		title = _pick_loc("%s WINS!" % [str((_summary_rows[0] as Dictionary)["nickname"])], "%s 获胜!" % [str((_summary_rows[0] as Dictionary)["nickname"])], "%s 獲勝!" % [str((_summary_rows[0] as Dictionary)["nickname"])])

	if _hud != null and not _is_self_test:
		_hud.set_banner(title, Color(1.0, 0.86, 0.28), true)
		if _standalone_mode:
			_hud.show_summary(title, _summary_rows, true)
	if not _is_self_test:
		_set_cursor_visible(false)

	if not _standalone_mode and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_rpc_round_end.rpc(_final_scores, _summary_rows, winner_tid)

	round_finished.emit(_final_scores)


func _set_banner_local(txt: String, col: Color, dur: float) -> void:
	_banner_text = txt
	_banner_color = col
	_banner_timer = dur
	if _hud != null and not _is_self_test:
		_hud.set_banner(txt, col, not txt.is_empty())


## ============================================================================
## Anti-Cheat Snapshots & Client RPC Handlers
## ============================================================================

func _build_snapshot() -> Dictionary:
	var expose_reveal: bool = (_phase == PH_REVEAL or _phase == PH_ENDED)
	var p_snap: Dictionary = {}
	for raw_nid in _player_order:
		var nid: int = int(raw_nid)
		var p: Dictionary = _players[nid] as Dictionary
		var d: Dictionary = {
			"alive": bool(p["alive"]),
			"ammo": int(p["ammo"]),
			"locked_in": bool(p["locked_in"]),
			"total_gold": int(p["total_gold"]),
		}
		if expose_reveal:
			d["action"] = int(p["action"])
			d["aim_target_nid"] = int(p["aim_target_nid"])
			d["round_delta"] = int(p["round_delta"])
			d["ammo_gained"] = int(p.get("ammo_gained", 0))
			d["outcome_tag"] = str(p["outcome_tag"])
			d["knocked_back"] = bool(p["knocked_back"])
		p_snap[nid] = d
	return {
		"phase": _phase,
		"round_idx": _round_idx,
		"phase_timer": _phase_timer,
		"choose_fast_forwarded": _choose_fast_forwarded,
		"all_cowards": _all_cowards_round,
		"players": p_snap,
	}


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_state_snapshot(snap: Dictionary) -> void:
	if _is_server_sim:
		return
	var incoming_phase: int = int(snap.get("phase", _phase))
	if (_client_round_end_locked or _phase == PH_ENDED) and incoming_phase != PH_ENDED:
		return
	var prev_phase: int = _phase
	var prev_round: int = _round_idx
	_phase = int(snap.get("phase", _phase))
	_round_idx = int(snap.get("round_idx", _round_idx))
	var snap_timer: float = float(snap.get("phase_timer", _phase_timer))
	var snap_ff: bool = bool(snap.get("choose_fast_forwarded", false))
	_all_cowards_round = bool(snap.get("all_cowards", false))

	if prev_phase != _phase or prev_round != _round_idx:
		_phase_elapsed = 0.0
		_phase_timer = snap_timer
		_client_choose_fast_forwarded = snap_ff
		_client_choose_snap_timer = snap_timer
		_last_choose_tick_sec = 99
		if _phase == PH_CHOOSE:
			_init_round_defaults()
			if _round_idx > 0 and _last_choose_round_sfx != _round_idx:
				_last_choose_round_sfx = _round_idx
				_play_sfx(_sfx_ding)
		if _pending_action_acks.has(_round_idx):
			var ack: Dictionary = _pending_action_acks[_round_idx] as Dictionary
			_local_submit_seq = int(ack.get("submit_seq", _local_submit_seq))
			_local_pick_action = int(ack.get("action", int(C.ACT_GRAB)))
			_local_pick_target = int(ack.get("target_nid", _local_pick_target))
			_local_pick_locked = bool(ack.get("locked_in", false))
			_pending_action_acks.erase(_round_idx)
		for old_r in _pending_action_acks.keys():
			if int(old_r) < _round_idx:
				_pending_action_acks.erase(old_r)
		if _phase == PH_REVEAL and _pending_reveal_events.has(_round_idx):
			var bundle: Dictionary = _pending_reveal_events[_round_idx] as Dictionary
			_all_cowards_round = bool(bundle.get("all_cowards", false))
			_last_reveal_events = (bundle.get("events", []) as Array).duplicate(true)
			_set_banner_local(str(bundle.get("btxt", "")), bundle.get("bcol", Color.WHITE) as Color, 2.2)
		for old_ev_r in _pending_reveal_events.keys():
			if int(old_ev_r) < _round_idx:
				_pending_reveal_events.erase(old_ev_r)
	elif _phase == PH_CHOOSE:
		if _client_choose_fast_forwarded and not snap_ff:
			# Host restored un-fast-forwarded deadline after target disconnected
			_client_choose_snap_timer = snap_timer
			_phase_timer = maxf(_phase_timer, snap_timer)
			_client_choose_fast_forwarded = false
		else:
			_client_choose_snap_timer = minf(_client_choose_snap_timer, snap_timer)
			if not _client_choose_fast_forwarded and snap_ff:
				_phase_timer = minf(_phase_timer, _client_choose_snap_timer)
			_client_choose_fast_forwarded = snap_ff
	else:
		_phase_timer = snap_timer
		_client_choose_fast_forwarded = false

	var p_snap: Dictionary = snap.get("players", {}) as Dictionary
	for raw_nid in p_snap.keys():
		var nid: int = int(raw_nid)
		if not _players.has(nid):
			continue
		var src: Dictionary = p_snap[raw_nid] as Dictionary
		var dst: Dictionary = _players[nid] as Dictionary
		dst["alive"] = bool(src.get("alive", true))
		dst["ammo"] = int(src.get("ammo", 0))
		dst["locked_in"] = bool(src.get("locked_in", false))
		dst["total_gold"] = int(src.get("total_gold", 0))
		if src.has("action"):
			dst["action"] = int(src.get("action", int(C.ACT_GRAB)))
		if src.has("aim_target_nid"):
			dst["aim_target_nid"] = int(src.get("aim_target_nid", 0))
		if src.has("round_delta"):
			dst["round_delta"] = int(src.get("round_delta", 0))
		if src.has("ammo_gained"):
			dst["ammo_gained"] = int(src.get("ammo_gained", 0))
		if src.has("outcome_tag"):
			dst["outcome_tag"] = str(src.get("outcome_tag", ""))
		if src.has("knocked_back"):
			dst["knocked_back"] = bool(src.get("knocked_back", false))
	if _phase == PH_CHOOSE and not _local_pick_locked and not _is_valid_target(_local_net_id, _local_pick_target):
		_local_pick_target = _default_target_for(_local_net_id)


@rpc("authority", "call_remote", "reliable")
func _rpc_phase_banner(txt: String, col: Color, dur: float) -> void:
	if _is_server_sim:
		return
	_set_banner_local(txt, col, dur)


@rpc("authority", "call_remote", "reliable")
func _rpc_reveal_resolution(round_idx: int, events: Array, btxt: String, bcol: Color, all_cowards: bool) -> void:
	if _is_server_sim or round_idx < _round_idx:
		return
	_pending_reveal_events[round_idx] = {
		"events": events.duplicate(true),
		"btxt": btxt,
		"bcol": bcol,
		"all_cowards": all_cowards,
	}
	if round_idx == _round_idx and _phase == PH_REVEAL:
		_all_cowards_round = all_cowards
		_last_reveal_events = events.duplicate(true)
		_set_banner_local(btxt, bcol, 2.2)
		_try_play_reveal_fx()


@rpc("authority", "call_remote", "reliable")
func _rpc_round_end(scores: Dictionary, rows: Array, winner_tid: int) -> void:
	if _is_server_sim:
		return
	_client_round_end_locked = true
	_phase = PH_ENDED
	_final_scores = scores.duplicate()
	_summary_rows = rows.duplicate(true)
	var title: String = _pick_loc("FINAL RESULTS", "最终结算", "最終結算")
	if _team != null and _team.is_active() and winner_tid > 0:
		title = _team.team_win_banner(winner_tid)
	elif not _summary_rows.is_empty():
		var wname: String = str((_summary_rows[0] as Dictionary)["nickname"])
		title = _pick_loc("%s WINS!" % [wname], "%s 获胜!" % [wname], "%s 獲勝!" % [wname])
	if _hud != null and not _is_self_test:
		_hud.set_banner(title, Color(1.0, 0.86, 0.28), true)
	if not _is_self_test:
		_set_cursor_visible(false)


## ============================================================================
## 3D Visuals & Diegetic Animation
## ============================================================================

func _get_chest_world_pos(nid: int) -> Vector3:
	if _players.has(nid):
		return (_players[nid] as Dictionary).get("chest_pos", Vector3(0.0, 1.0, 0.0)) as Vector3
	return Vector3(0.0, 1.0, 0.0)


func _get_shield_world_pos(nid: int) -> Vector3:
	if _players.has(nid):
		var p: Dictionary = _players[nid] as Dictionary
		var spos: Vector3 = p.get("seat_pos", Vector3.ZERO) as Vector3
		var syaw: float = float(p.get("seat_yaw", 0.0))
		return spos + Vector3(0.0, 0.96, 0.90).rotated(Vector3.UP, syaw)
	return Vector3(0.0, 1.0, 0.0)


func _get_muzzle_world_pos(nid: int) -> Vector3:
	if _seat_rigs.has(nid):
		var rig: Dictionary = _seat_rigs[nid] as Dictionary
		var muzzle := rig.get("muzzle_node", null) as Node3D
		if muzzle != null and is_instance_valid(muzzle) and muzzle.is_inside_tree():
			return muzzle.global_position
	return _get_chest_world_pos(nid)


func _get_eject_world_pos(nid: int) -> Dictionary:
	if _seat_rigs.has(nid):
		var rig: Dictionary = _seat_rigs[nid] as Dictionary
		var eject := rig.get("eject_node", null) as Node3D
		if eject != null and is_instance_valid(eject) and eject.is_inside_tree():
			var basis_x: Vector3 = eject.global_transform.basis.x
			var right_dir: Vector3 = basis_x.normalized() if basis_x.length_squared() > 0.001 else Vector3.RIGHT
			return {"pos": eject.global_position, "right": right_dir}
	return {"pos": _get_muzzle_world_pos(nid), "right": Vector3.RIGHT}


func _get_shot_origin_world_pos(from_nid: int, to_nid: int) -> Vector3:
	if _players.has(from_nid):
		var fp: Dictionary = _players[from_nid] as Dictionary
		if _seat_rigs.has(from_nid):
			var gp := (_seat_rigs[from_nid] as Dictionary).get("gun_pivot", null) as Node3D
			if gp != null and is_instance_valid(gp) and gp.visible:
				return _get_muzzle_world_pos(from_nid)
		var spos: Vector3 = fp.get("seat_pos", Vector3.ZERO) as Vector3
		var shoulder: Vector3 = spos + Vector3(0.0, 0.78, 0.0)
		var dst: Vector3 = _get_shield_world_pos(to_nid)
		var dir: Vector3 = Vector3(dst.x - shoulder.x, 0.0, dst.z - shoulder.z)
		if dir.length_squared() > 0.001:
			return shoulder + dir.normalized() * 0.62
		return shoulder
	return _get_muzzle_world_pos(from_nid)


func _eject_shooter_shell(nid: int) -> void:
	if _fx_pool == null or not _fx_pool.has_method("trigger_shell_eject"):
		return
	var ej: Dictionary = _get_eject_world_pos(nid)
	_fx_pool.trigger_shell_eject(ej["pos"] as Vector3, ej["right"] as Vector3)


func _animate_visuals(dt: float) -> void:
	if _is_self_test:
		return

	if _camera != null and is_instance_valid(_camera):
		if _cam_shake > 0.001:
			_cam_shake = maxf(0.0, _cam_shake - dt * 1.6)
			var ox: float = sin(_vis_time * 52.0) * _cam_shake * 0.14
			var oy: float = cos(_vis_time * 44.0) * _cam_shake * 0.10
			_camera.position = _cam_base_pos + Vector3(ox, oy, 0.0)
		else:
			_camera.position = _cam_base_pos
		_camera.look_at(_cam_look_at, Vector3.UP)

	var pot: int = int(C.round_pool(_round_idx))
	var bar_count: int = int(C.round_bar_count(_round_idx))
	for bi in range(_gold_bars.size()):
		var b_node := _gold_bars[bi] as Node3D
		if b_node != null and is_instance_valid(b_node):
			b_node.visible = (bi < bar_count) and not (_phase == PH_REVEAL and _all_cowards_round)

	if _pot_label != null and is_instance_valid(_pot_label):
		_pot_label.text = "$%d  ·  R%d/%d" % [pot, _round_idx + 1, int(C.TOTAL_ROUNDS)]

	if _lamp_sway != null and is_instance_valid(_lamp_sway):
		_lamp_sway.rotation.z = sin(_vis_time * 0.95) * 0.022
		_lamp_sway.rotation.x = cos(_vis_time * 0.72) * 0.014

	var gold_hov: bool = (_phase == PH_CHOOSE and not _local_pick_locked and (_hover_zone == HOV_GOLD or _hover_chip == 0))
	for raw_gm in _gold_mats:
		var gm_mat := raw_gm as StandardMaterial3D
		if gm_mat != null:
			gm_mat.emission_energy_multiplier = 0.68 if gold_hov else 0.24

	var self_hov: bool = (_phase == PH_CHOOSE and not _local_pick_locked and (_hover_zone == HOV_SELF or _hover_chip == 2))
	if _self_duck_ring != null and is_instance_valid(_self_duck_ring) and _players.has(_local_net_id):
		var lp_self: Dictionary = _players[_local_net_id] as Dictionary
		if self_hov and bool(lp_self["alive"]):
			_self_duck_ring.visible = true
			_self_duck_ring.position = (lp_self["seat_pos"] as Vector3) + Vector3(0.0, 0.05, 0.0)
			var spulse: float = 1.0 + 0.06 * sin(_vis_time * 12.0)
			_self_duck_ring.scale = Vector3(spulse, 0.16, spulse)
			if _self_duck_mat != null:
				_self_duck_mat.emission_energy_multiplier = 2.6 + 0.6 * sin(_vis_time * 12.0)
		else:
			_self_duck_ring.visible = false

	# Local-only aim ring & felt guide line during PH_CHOOSE (uses exact same guard as local pistol preview)
	var local_shoot_preview: bool = false
	if _phase == PH_CHOOSE and _players.has(_local_net_id):
		var lp_aim: Dictionary = _players[_local_net_id] as Dictionary
		var want_shoot_zone: bool = (_local_pick_action == int(C.ACT_SHOOT)) if _local_pick_locked else (_hover_zone == HOV_RIVAL or _hover_chip == 1)
		if want_shoot_zone and bool(lp_aim["alive"]) and not bool(lp_aim["is_ai"]) and int(lp_aim["ammo"]) > 0 and _is_valid_target(_local_net_id, _local_pick_target):
			local_shoot_preview = true

	var show_local_aim: bool = false
	if local_shoot_preview:
		var lp_aim2: Dictionary = _players[_local_net_id] as Dictionary
		var tp_aim: Dictionary = _players[_local_pick_target] as Dictionary
		var from_p: Vector3 = (lp_aim2["seat_pos"] as Vector3) * 0.68 + Vector3(0.0, 0.87, 0.0)
		var to_p: Vector3 = (tp_aim["seat_pos"] as Vector3) * 0.72 + Vector3(0.0, 0.87, 0.0)
		if from_p.distance_squared_to(to_p) > 0.04:
			show_local_aim = true
			if _aim_ring != null and is_instance_valid(_aim_ring):
				_aim_ring.visible = true
				_aim_ring.position = (tp_aim["seat_pos"] as Vector3) + Vector3(0.0, 0.05, 0.0)
				var ps: float = 1.0 + 0.06 * sin(_vis_time * 12.0)
				_aim_ring.scale = Vector3(ps, 0.16, ps)
			if _aim_line != null and is_instance_valid(_aim_line):
				_aim_line.visible = true
				_aim_line.position = (from_p + to_p) * 0.5
				_aim_line.look_at(to_p, Vector3.UP)
				_aim_line.scale = Vector3(1.0, 1.0, from_p.distance_to(to_p))
			if _aim_mat != null:
				var lock_shoot: bool = _local_pick_locked and _local_pick_action == int(C.ACT_SHOOT)
				var acol: Color = Color(1.0, 0.16, 0.14, 0.96) if lock_shoot else Color(1.0, 0.62, 0.22, 0.68)
				_aim_mat.albedo_color = acol
				_aim_mat.emission = Color(acol.r, acol.g, acol.b, 1.0)
	if not show_local_aim:
		if _aim_ring != null and is_instance_valid(_aim_ring):
			_aim_ring.visible = false
		if _aim_line != null and is_instance_valid(_aim_line):
			_aim_line.visible = false

	var show_reveal_lasers: bool = (_phase == PH_REVEAL)
	var laser_count: int = 0
	var danger_target_local: bool = false

	for raw_nid in _player_order:
		var nid: int = int(raw_nid)
		if not _seat_rigs.has(nid) or not _players.has(nid):
			continue
		var p: Dictionary = _players[nid] as Dictionary
		var rig: Dictionary = _seat_rigs[nid] as Dictionary
		var alive: bool = bool(p["alive"])
		var act: int = int(p["action"])
		var ammo: int = int(p["ammo"])
		var locked: bool = bool(p["locked_in"])
		var knocked: bool = bool(p["knocked_back"]) and (_phase == PH_REVEAL) and _phase_elapsed >= REVEAL_KNOCKBACK_TIME

		var is_duck: bool = show_reveal_lasers and alive and act == int(C.ACT_DUCK)
		var is_grab: bool = show_reveal_lasers and alive and act == int(C.ACT_GRAB)
		var is_shoot: bool = show_reveal_lasers and alive and act == int(C.ACT_SHOOT) and not knocked

		# Local-only interactive hover & locked ready poses during PH_CHOOSE (never leaked to remote clients/AI)
		var preview_state: int = 0
		var preview_blend: float = 0.0
		var preview_target_nid: int = 0
		var preview_shield_rot: float = 1.54
		var preview_eyes_closed: bool = false
		if nid == _local_net_id and _phase == PH_CHOOSE and alive and not bool(p["is_ai"]):
			if local_shoot_preview:
				preview_state = 2
				preview_blend = 0.85 if _local_pick_locked else 0.65
				preview_target_nid = _local_pick_target
			elif _local_pick_locked:
				if _local_pick_action == int(C.ACT_DUCK):
					preview_state = 3
					preview_blend = 0.72
					preview_shield_rot = 0.56
					preview_eyes_closed = true
				elif _local_pick_action == int(C.ACT_GRAB):
					preview_state = 1
					preview_blend = 0.78
			else:
				if _hover_zone == HOV_GOLD or _hover_chip == 0:
					preview_state = 1
					preview_blend = 0.58
				elif _hover_zone == HOV_SELF or _hover_chip == 2:
					preview_state = 3
					preview_blend = 0.48
					preview_shield_rot = 1.08
					preview_eyes_closed = true
		var preview_shoot: bool = (preview_state == 2 and preview_target_nid != 0)
		var show_gun: bool = is_shoot or preview_shoot

		var sh_hit: float = maxf(0.0, float(rig.get("shield_hit_timer", 0.0)) - dt)
		rig["shield_hit_timer"] = sh_hit

		var shield := rig.get("shield_pivot", null) as Node3D
		if shield != null and is_instance_valid(shield):
			var target_sx: float = (0.0 + sin(sh_hit * 46.0) * 0.10) if is_duck else preview_shield_rot
			shield.rotation.x = lerpf(shield.rotation.x, target_sx, clampf(dt * 18.0, 0.0, 1.0)) if dt > 0.0 else target_sx
			shield.visible = true

		var want_dead: bool = (not alive) or knocked
		var eye_mat := rig.get("eye_mat", null) as StandardMaterial3D
		var eye_open_tex := rig.get("eye_open_tex", null) as Texture2D
		var eye_closed_tex := rig.get("eye_closed_tex", null) as Texture2D
		if eye_mat != null and eye_open_tex != null and eye_closed_tex != null:
			var bt: float = float(rig.get("blink_timer", 2.0)) - dt
			if bt <= -0.14:
				bt = 2.4 + fmod(float(nid) * 0.83 + _vis_time * 0.37, 2.2)
			rig["blink_timer"] = bt
			var eyes_closed: bool = want_dead or is_duck or preview_eyes_closed or (bt < 0.0)
			var want_eye_tex: Texture2D = eye_closed_tex if eyes_closed else eye_open_tex
			if eye_mat.albedo_texture != want_eye_tex:
				eye_mat.albedo_texture = want_eye_tex

		var sk := rig.get("skeleton", null) as Skeleton3D
		var ap := rig.get("anim_player", null) as AnimationPlayer
		var pose_mod = rig.get("pose_modifier", null)
		var hand_r_idx: int = int(rig.get("hand_r_idx", -1))
		var has_skel: bool = (sk != null and is_instance_valid(sk) and pose_mod != null)

		if ap != null and is_instance_valid(ap):
			var idle_name: String = str(rig.get("idle_anim", "sit"))
			var cur_anim: String = str(rig.get("cur_anim", idle_name))
			var want_anim: String = "death" if want_dead else idle_name
			if cur_anim != want_anim:
				rig["cur_anim"] = want_anim
				if want_anim == "death" and ap.has_animation(&"bs_sit/death"):
					ap.play(&"bs_sit/death")
					if not _screenshot_path.is_empty():
						ap.advance(0.42)
				else:
					var idle_key := StringName("bs_sit/" + idle_name)
					if ap.has_animation(idle_key):
						ap.play(idle_key)
					elif ap.has_animation(&"bs_sit/sit"):
						ap.play(&"bs_sit/sit")

		var shot_kick: float = 0.0
		if is_shoot and _phase == PH_REVEAL and _phase_elapsed >= 0.42 and _phase_elapsed <= 0.72:
			shot_kick = clampf(1.0 - (_phase_elapsed - 0.42) / 0.28, 0.0, 1.0)
		var grab_scoop: float = clampf((_phase_elapsed - 0.72) / 0.28, 0.0, 1.0) if (is_grab and _phase == PH_REVEAL) else 0.0
		var duck_flinch: float = clampf(sh_hit / 0.28, 0.0, 1.0) if is_duck else 0.0

		var active_target_nid: int = int(p["aim_target_nid"]) if is_shoot else preview_target_nid
		var active_aim_pos: Vector3 = _get_chest_world_pos(active_target_nid) if active_target_nid != 0 else Vector3.ZERO
		if has_skel:
			var p_state: int = 0
			var p_max_blend: float = 1.0
			var dir_sk := Vector3(1.0, 0.0, 0.0)
			var aim_pos_sk: Vector3 = active_aim_pos
			if want_dead:
				p_state = 4
			elif is_shoot:
				p_state = 2
				var shoulder_approx: Vector3 = (p["seat_pos"] as Vector3) + Vector3(0.0, 0.76, 0.0)
				var world_dir: Vector3 = (aim_pos_sk - shoulder_approx).normalized()
				if world_dir.length_squared() > 0.001 and sk.is_inside_tree():
					dir_sk = (sk.global_transform.basis.inverse() * world_dir).normalized()
			elif is_grab:
				p_state = 1
			elif is_duck:
				p_state = 3
			elif preview_state != 0:
				p_state = preview_state
				p_max_blend = preview_blend
				if preview_shoot:
					var p_shoulder: Vector3 = (p["seat_pos"] as Vector3) + Vector3(0.0, 0.76, 0.0)
					var p_dir: Vector3 = (aim_pos_sk - p_shoulder).normalized()
					if p_dir.length_squared() > 0.001 and sk.is_inside_tree():
						dir_sk = (sk.global_transform.basis.inverse() * p_dir).normalized()
			pose_mod.aim_world_pos = aim_pos_sk
			var grab_phase_val: float = (_vis_time * 3.5 + float(nid)) if (preview_state == 1 and not is_grab) else (_vis_time * 7.5 + float(nid))
			pose_mod.set_pose_state(p_state, dir_sk, shot_kick, grab_phase_val, dt, grab_scoop, duck_flinch, p_max_blend)

		var gun_pivot := rig.get("gun_pivot", null) as Node3D
		if gun_pivot != null and is_instance_valid(gun_pivot):
			gun_pivot.visible = show_gun
			if not is_shoot and _fx_pool != null and _fx_pool.has_method("cancel_muzzle_flash_for"):
				_fx_pool.cancel_muzzle_flash_for(nid)
			if show_gun:
				if not has_skel and active_aim_pos.distance_squared_to(gun_pivot.global_position) > 0.04 and gun_pivot.is_inside_tree():
					var cur_smooth = rig.get("smooth_gun_aim", Vector3.ZERO)
					var next_smooth: Vector3 = active_aim_pos
					if (cur_smooth is Vector3) and (cur_smooth as Vector3).length_squared() > 0.001 and dt > 0.0:
						next_smooth = (cur_smooth as Vector3).lerp(active_aim_pos, clampf(dt * 16.0, 0.0, 1.0))
					rig["smooth_gun_aim"] = next_smooth
					gun_pivot.look_at(next_smooth + Vector3(0.0, 0.24 * shot_kick, 0.0), Vector3.UP)
				if is_shoot:
					var t_nid: int = int(p["aim_target_nid"])
					var aim_pos: Vector3 = _get_chest_world_pos(t_nid)
					var gun_ready_for_laser: bool = (not has_skel) or bool(pose_mod.gun_posed)
					if gun_ready_for_laser and aim_pos.distance_squared_to(gun_pivot.global_position) > 0.04 and laser_count < _lasers_buffer.size():
						var l_slot: Dictionary = _lasers_buffer[laser_count] as Dictionary
						l_slot["from"] = _get_muzzle_world_pos(nid)
						l_slot["to"] = aim_pos
						if t_nid == _local_net_id:
							danger_target_local = true
							l_slot["color"] = Color(1.0, 0.18, 0.14, 0.90)
							l_slot["thickness"] = 0.020
							l_slot["energy"] = 2.6
						else:
							l_slot["color"] = Color(1.0, 0.68, 0.22, 0.78)
							l_slot["thickness"] = 0.014
							l_slot["energy"] = 2.0
						laser_count += 1
			else:
				rig["smooth_gun_aim"] = Vector3.ZERO

		var body_root := rig.get("body_root", null) as Node3D
		if body_root != null and is_instance_valid(body_root):
			if has_skel:
				var sk_y: float = -0.08 if want_dead else 0.0
				var sk_rx: float = -0.34 if want_dead else 0.0
				var sk_rz: float = 0.24 if want_dead else 0.0
				body_root.position.y = lerpf(body_root.position.y, sk_y, clampf(dt * 14.0, 0.0, 1.0)) if dt > 0.0 else sk_y
				body_root.rotation.x = lerpf(body_root.rotation.x, sk_rx, clampf(dt * 14.0, 0.0, 1.0)) if dt > 0.0 else sk_rx
				body_root.rotation.z = lerpf(body_root.rotation.z, sk_rz, clampf(dt * 14.0, 0.0, 1.0)) if dt > 0.0 else sk_rz
			else:
				var target_y: float = 0.0
				var target_rx: float = 0.0
				var target_rz: float = 0.0
				if not alive:
					target_y = -0.14
					target_rz = 0.35
				elif knocked:
					target_rx = -0.34
					target_rz = 0.24
					target_y = -0.14
				elif is_duck:
					target_y = -0.34
				elif is_grab:
					target_rx = 0.42
				elif preview_state == 3:
					target_y = -0.34 * preview_blend
				elif preview_state == 1:
					target_rx = 0.42 * preview_blend
				body_root.position.y = lerpf(body_root.position.y, target_y, clampf(dt * 14.0, 0.0, 1.0)) if dt > 0.0 else target_y
				body_root.rotation.x = lerpf(body_root.rotation.x, target_rx, clampf(dt * 14.0, 0.0, 1.0)) if dt > 0.0 else target_rx
				body_root.rotation.z = lerpf(body_root.rotation.z, target_rz, clampf(dt * 14.0, 0.0, 1.0)) if dt > 0.0 else target_rz

		var overlay_mats: Array = rig.get("char_overlay_mats", []) as Array
		for raw_om in overlay_mats:
			var om := raw_om as StandardMaterial3D
			if om != null and (not alive or knocked):
				om.albedo_color = Color(0.28, 0.24, 0.24)
			elif om != null:
				om.albedo_color = (p["accent_color"] as Color).lightened(0.25)

		var name_lbl := rig.get("name_label", null) as Label3D
		if name_lbl != null and is_instance_valid(name_lbl):
			var pips: String = ""
			for _ai in range(maxi(0, ammo)):
				pips += "●"
			var ttag: String = str(p["team_tag"])
			var prefix: String = "" if ttag.is_empty() else ("%s " % ttag)
			name_lbl.text = "%s%s · $%d %s" % [prefix, str(p["nickname"]), int(p["total_gold"]), pips]

		var badge_lbl := rig.get("badge_label", null) as Label3D
		if badge_lbl != null and is_instance_valid(badge_lbl):
			if not alive:
				badge_lbl.text = "DC"
				badge_lbl.modulate = Color(0.65, 0.65, 0.68)
			elif _phase == PH_CHOOSE:
				badge_lbl.text = "✓" if locked else "?"
				badge_lbl.modulate = Color(0.44, 0.96, 0.54) if locked else Color(1.0, 0.86, 0.34)
			elif _phase == PH_REVEAL:
				var otag: String = str(p["outcome_tag"])
				var delta_g: int = int(p["round_delta"])
				if _phase_elapsed < 0.42:
					if act == int(C.ACT_GRAB):
						badge_lbl.text = _pick_loc("GRAB!", "抢钱!", "搶錢!")
						badge_lbl.modulate = Color(1.0, 0.84, 0.24)
					elif act == int(C.ACT_SHOOT):
						badge_lbl.text = _pick_loc("SHOOT!", "开火!", "開火!")
						badge_lbl.modulate = Color(1.0, 0.32, 0.26)
					else:
						badge_lbl.text = _pick_loc("DUCK!", "抱头!", "抱頭!")
						badge_lbl.modulate = Color(0.42, 0.94, 0.56)
				else:
					if otag == "blasted":
						badge_lbl.text = _pick_loc("BLASTED! $0", "被轰飞! $0", "被轟飛! $0")
						badge_lbl.modulate = Color(1.0, 0.28, 0.24)
					elif otag == "clash":
						badge_lbl.text = _pick_loc("CLASH! $0", "对射互爆! $0", "對射互爆! $0")
						badge_lbl.modulate = Color(1.0, 0.64, 0.26)
					elif otag == "baited":
						var ag: int = int(p.get("ammo_gained", 0))
						var ammo_str: String = (" +%d●" % ag) if ag > 0 else ""
						badge_lbl.text = _pick_loc("BAITED! +$%d%s" % [delta_g, ammo_str], "骗到空枪! +$%d%s" % [delta_g, ammo_str], "騙到空槍! +$%d%s" % [delta_g, ammo_str])
						badge_lbl.modulate = Color(0.40, 0.98, 0.58)
					elif otag == "robbed" or otag == "quickdraw" or otag == "grabbed":
						badge_lbl.text = "+$%d" % delta_g
						badge_lbl.modulate = Color(1.0, 0.88, 0.26)
					elif otag == "blocked":
						badge_lbl.text = _pick_loc("BLOCKED!", "打盾牌!", "打盾牌!")
						badge_lbl.modulate = Color(0.82, 0.84, 0.88)
					else:
						badge_lbl.text = "$0"
						badge_lbl.modulate = Color(0.72, 0.78, 0.74)
			else:
				badge_lbl.text = ""

	if _fx_pool != null:
		var local_danger_pos: Vector3 = (_players[_local_net_id] as Dictionary).get("seat_pos", Vector3.ZERO) as Vector3 if _players.has(_local_net_id) else Vector3.ZERO
		_fx_pool.update_aim_lasers(_lasers_buffer, show_reveal_lasers and danger_target_local, local_danger_pos, laser_count)
		_fx_pool.tick(dt)

	if _hud != null:
		var alive_cnt: int = 0
		var locked_cnt: int = 0
		for raw_cnt_id in _player_order:
			var cp: Dictionary = _players[raw_cnt_id] as Dictionary
			if bool(cp["alive"]) and bool(cp.get("connected", true)):
				alive_cnt += 1
				if bool(cp["locked_in"]):
					locked_cnt += 1

		var lp_alive: bool = _players.has(_local_net_id) and bool((_players[_local_net_id] as Dictionary)["alive"])
		var lp_ai: bool = (not _players.has(_local_net_id)) or bool((_players[_local_net_id] as Dictionary)["is_ai"])
		var choose_ff_active: bool = _choose_fast_forwarded if _is_server_sim else _client_choose_fast_forwarded
		if _phase == PH_PREP and _phase_timer > 0.0:
			var sec_left: int = clampi(int(ceil(_phase_timer)), 1, 3)
			if sec_left != _last_countdown_sec:
				_last_countdown_sec = sec_left
				_play_sfx(_sfx_boom)
			_hud.set_countdown(str(sec_left), true, false)
		elif _phase == PH_CHOOSE and _round_idx == 0 and _phase_elapsed < 0.70:
			_hud.set_countdown(_pick_loc("GO!", "开始!", "開始!"), true, false)
		elif _phase == PH_CHOOSE and _round_idx > 0 and _phase_elapsed < 0.85:
			_hud.set_countdown(_pick_loc("ROUND %d · PICK!" % (_round_idx + 1), "第 %d 轮 · 开始暗选!" % (_round_idx + 1), "第 %d 輪 · 開始暗選!" % (_round_idx + 1)), true, false)
		elif _phase == PH_CHOOSE and lp_alive and not lp_ai and not _local_pick_locked and not choose_ff_active and _phase_timer > 0.0 and _phase_timer <= 3.0:
			var choose_sec: int = clampi(int(ceil(_phase_timer)), 1, 3)
			if choose_sec < _last_choose_tick_sec:
				_last_choose_tick_sec = choose_sec
				_play_sfx(_sfx_boom if choose_sec <= 1 else _sfx_blank)
			_hud.set_countdown(str(choose_sec), true, choose_sec <= 1)
		else:
			_hud.set_countdown("", false, false)

		if _banner_timer <= 0.0 and _phase == PH_CHOOSE:
			_hud.set_banner("", Color.WHITE, false)

		var header_pot: int = int(C.round_pool(_round_idx))
		if _players.has(_local_net_id):
			var lp: Dictionary = _players[_local_net_id] as Dictionary
			_hud.set_round_header(_round_idx, int(C.TOTAL_ROUNDS), _phase, _phase_timer, int(lp["total_gold"]), header_pot)
			_hud.set_you_marker(_camera, lp["seat_pos"] as Vector3, _phase == PH_PREP and _you_marker_timer > 0.0 and not bool(lp["is_ai"]))
			var target_name: String = "-"
			if _players.has(_local_pick_target):
				target_name = str((_players[_local_pick_target] as Dictionary)["nickname"])
			var disp_action: int = int(lp["action"]) if _phase == PH_REVEAL else _local_pick_action
			var disp_locked: bool = true if _phase == PH_REVEAL else _local_pick_locked
			_hud.set_action_strip(_phase, bool(lp["alive"]), disp_action, target_name, int(lp["ammo"]), disp_locked)
			_hud.set_choose_timer(_phase == PH_CHOOSE, _phase_timer, float(C.CHOOSE_DURATION), disp_locked, locked_cnt, alive_cnt, not bool(lp["alive"]) or bool(lp["is_ai"]))
		else:
			_hud.set_round_header(_round_idx, int(C.TOTAL_ROUNDS), _phase, _phase_timer, 0, header_pot)
			_hud.set_you_marker(_camera, Vector3.ZERO, false)
			_hud.set_action_strip(_phase, false, 0, "", 0, false)
			_hud.set_choose_timer(false, 0.0, float(C.CHOOSE_DURATION), false, 0, 0, true)


func _exit_tree() -> void:
	_set_cursor_visible(false)
	for ap in [_sfx_shoot, _sfx_blank, _sfx_death, _sfx_ding, _sfx_boom, _sfx_horn]:
		if ap != null and is_instance_valid(ap):
			(ap as AudioStreamPlayer).stop()
			(ap as AudioStreamPlayer).stream = null
	_clear_scene_children()
	if _hud != null and _hud._layer != null and is_instance_valid(_hud._layer):
		_hud._layer.queue_free()
		_hud._layer = null
	if _shader_layer != null and is_instance_valid(_shader_layer):
		_shader_layer.queue_free()
		_shader_layer = null
	_players.clear()
	_player_order.clear()
	_lasers_buffer.clear()
