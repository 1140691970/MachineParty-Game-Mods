extends "res://minigames/duck_hunt/scripts/duck_hunt.gd"

## 4-12P compatibility override for DuckHunt (猎鸭).
## Fixes:
## 1. Runs _unlock_spawners(self) BEFORE super._ready().
## 2. Fixes fatal `player_character.setup_rpc` typo -> vanilla `teleport_rpc.rpc(sp.global_position)`
##    AND `dead` signal (not `died`).
## 3. Places <=2 hunters cleanly inside the window opening (no right-wall clipping!) and
##    places >2 hunters (3rd/4th) behind the front row AND elevated +0.72m on visual step-stools
##    so every hunter has a clear unobstructed sightline without overlapping teammates.
## 4. Normalizes multi-hunter kill points and configures balanced tier stats per hunter.
## 5. Fixes RoleReveal/Round transition params and prefixes new RPCs with `zz_mpgm_`.

var mpgm_owns_spawns: bool = true

const _FRONT_HALF_SPAN: float = 1.45
const _BACK_HALF_SPAN: float = 0.80
const _BACK_ROW_STEP_Y: float = 0.72
const _BACK_ROW_DEPTH: float = 1.15

var _hunter_players: Array[DuckHuntHunterPlayer] = []
var _span_set: bool = false
var _span_min: float = -5.0
var _span_max: float = 5.0
var _mpgm_round_transitioned: bool = false
var _mpgm_initial_ducks: int = 0
var _mpgm_ducks_killed: int = 0
var _mpgm_hunter_points_awarded: int = 0
var _mpgm_bot_sync_accum: float = 0.0
var _mpgm_bot_heartbeat: float = 0.0
var _mpgm_last_sent_ducks: Dictionary = {} # nid -> [pos, yaw, moving, crouching, alive]
var _mpgm_remote_duck_targets: Dictionary = {} # nid -> {pos, yaw, moving, crouching, alive}
var _mpgm_remote_duck_nodes: Dictionary = {} # nid -> Node3D
var _mpgm_play_active: bool = false
var _mpgm_round_play_elapsed: float = 0.0
var _mpgm_bot_only_elapsed: float = 0.0
var _mpgm_round_timeout_triggered: bool = false
var _mpgm_bot_duck_progress: Dictionary = {} # nid -> [best_z, stall_t]
var _mpgm_rounds_left: int = 0
var _mpgm_round_duck_count: int = 0
var _mpgm_defer_end_check: bool = false


static func _unlock_spawners(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MultiplayerSpawner:
		var sp: MultiplayerSpawner = node as MultiplayerSpawner
		if sp.spawn_limit > 0:
			sp.spawn_limit = 0
	for ch in node.get_children():
		_unlock_spawners(ch)


static func _is_bot_id(nid: int) -> bool:
	if nid >= 2147480000:
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var bm = Engine.get_meta(&"mpgm_bots")
		if bm is Dictionary:
			var bots_dict = (bm as Dictionary).get("bots", null)
			if bots_dict is Dictionary and (bots_dict as Dictionary).has(nid):
				return true
	return false


func _ready() -> void:
	_unlock_spawners(self)
	super._ready()
	if multiplayer.is_server():
		if countdown_state != null and countdown_state.has_signal(&"countdown_started"):
			if not countdown_state.countdown_started.is_connected(_on_mpgm_countdown_started):
				countdown_state.countdown_started.connect(_on_mpgm_countdown_started)
		if state_machine != null and state_machine.has_signal(&"state_changed"):
			if not state_machine.state_changed.is_connected(_on_mpgm_state_transitioned):
				state_machine.state_changed.connect(_on_mpgm_state_transitioned)


func _on_mpgm_countdown_started() -> void:
	_enable_all_hunters_aim()


func _on_mpgm_state_transitioned(state_name: StringName) -> void:
	if state_name == &"Countdown" or state_name == &"Play":
		_enable_all_hunters_aim()
	if state_name == &"Play":
		_mpgm_play_active = true
		_mpgm_round_play_elapsed = 0.0
		_mpgm_bot_only_elapsed = 0.0
		_mpgm_round_timeout_triggered = false
		_mpgm_bot_duck_progress.clear()
	elif state_name == &"Reset" or state_name == &"Finished":
		_mpgm_play_active = false


func _enable_all_hunters_aim() -> void:
	if not multiplayer.is_server():
		return
	for h in _hunter_players:
		if is_instance_valid(h) and h.has_method("set_can_aim_rpc"):
			h.set_can_aim_rpc.rpc(true)


func _mpgm_plan_round_hunters(total_players: int) -> int:
	if possible_hunters.is_empty() and int(current_round) == 0:
		for raw_id in PlayerManager.player_presences.keys():
			var pid: int = int(raw_id)
			if not possible_hunters.has(pid):
				possible_hunters.append(pid)
	var rem: int = 0
	for raw_id in possible_hunters:
		if PlayerManager.player_presences.has(int(raw_id)):
			rem += 1
	if rem <= 0:
		return 1
	if int(current_round) == 0 or _mpgm_rounds_left <= 0:
		if total_players <= 5:
			_mpgm_rounds_left = rem
		elif total_players <= 7:
			_mpgm_rounds_left = 3
		else:
			_mpgm_rounds_left = 4
	if total_players <= 5 and _mpgm_rounds_left >= rem:
		_mpgm_rounds_left = maxi(rem - 1, 0)
		return 1
	if rem >= 2:
		_mpgm_rounds_left = clampi(_mpgm_rounds_left, 1, maxi(1, int(floor(float(rem) / 2.0))))
	else:
		_mpgm_rounds_left = 1
	var want: int = int(floor(float(rem) / float(maxi(_mpgm_rounds_left, 1))))
	want = clampi(want, 1, mini(4, maxi(total_players - 1, 1)))
	_mpgm_rounds_left = maxi(0, _mpgm_rounds_left - 1)
	return want


func _hunter_axes() -> Dictionary:
	var base: Vector3 = hunter_player_spawn_position.global_position
	var forward := -hunter_player_spawn_position.global_transform.basis.z
	if duck_player_spawn_positions != null and duck_player_spawn_positions.get_child_count() > 0:
		var sum := Vector3.ZERO
		var cnt := 0
		for ch in duck_player_spawn_positions.get_children():
			if ch is Node3D:
				sum += (ch as Node3D).global_position
				cnt += 1
		if cnt > 0:
			var to_ducks: Vector3 = (sum / float(cnt)) - base
			to_ducks.y = 0.0
			if to_ducks.length_squared() > 0.01:
				forward = to_ducks.normalized()
	forward.y = 0.0
	if forward.length_squared() < 0.001:
		forward = Vector3(0.0, 0.0, 1.0)
	else:
		forward = forward.normalized()
	var right: Vector3 = forward.cross(Vector3.UP).normalized()
	if right.length_squared() < 0.001:
		right = Vector3(1.0, 0.0, 0.0)
	return {"base": base, "forward": forward, "right": right}


func _hunter_position(idx: int, total_hunters: int, axes: Dictionary) -> Vector3:
	var base: Vector3 = axes["base"] as Vector3
	var forward: Vector3 = axes["forward"] as Vector3
	var right: Vector3 = axes["right"] as Vector3
	if total_hunters <= 1:
		return base
	if idx == 0:
		return base - right * _FRONT_HALF_SPAN
	if idx == 1:
		return base + right * _FRONT_HALF_SPAN
	if total_hunters == 3:
		return base + Vector3.UP * _BACK_ROW_STEP_Y - forward * _BACK_ROW_DEPTH
	var back_side: float = -_BACK_HALF_SPAN if idx == 2 else _BACK_HALF_SPAN
	return base + right * back_side + Vector3.UP * _BACK_ROW_STEP_Y - forward * _BACK_ROW_DEPTH


func _ensure_duck_spawns(needed: int) -> void:
	var container: Node3D = duck_player_spawn_positions
	if container == null or needed <= 0:
		return
	var kids: Array = container.get_children()
	if kids.is_empty():
		return
	if not _span_set:
		var xs: Array[float] = []
		for k in kids:
			if k is Node3D:
				xs.append((k as Node3D).position.x)
		xs.sort()
		if not xs.is_empty():
			_span_min = xs[0]
			_span_max = xs[xs.size() - 1]
			_span_set = true

	var template: Node3D = kids[0] as Node3D
	while container.get_child_count() < needed:
		var dup: Node3D = template.duplicate() as Node3D
		dup.name = "MPGMDuckSpawn%d" % container.get_child_count()
		container.add_child(dup)

	var all: Array = container.get_children()
	var n := all.size()
	for i in range(n):
		if all[i] is Node3D:
			var node := all[i] as Node3D
			var t := 0.5 if n <= 1 else float(i) / float(n - 1)
			node.position = Vector3(lerpf(_span_min, _span_max, t), node.position.y, node.position.z)


func _pick_hunters_preferring_humans(hunter_want: int) -> Array[int]:
	if possible_hunters.is_empty() and int(current_round) == 0:
		for raw_id in PlayerManager.player_presences.keys():
			var pid: int = int(raw_id)
			if not possible_hunters.has(pid):
				possible_hunters.append(pid)
	var humans: Array[int] = []
	var bots: Array[int] = []
	for pid in possible_hunters:
		var id: int = int(pid)
		if not PlayerManager.player_presences.has(id):
			continue
		if _is_bot_id(id):
			bots.append(id)
		else:
			humans.append(id)
	humans.shuffle()
	bots.shuffle()

	var target_cnt: int = mini(hunter_want, humans.size() + bots.size())
	var picked: Array[int] = []
	for id in humans:
		if picked.size() >= target_cnt:
			break
		picked.append(id)
	for id in bots:
		if picked.size() >= target_cnt:
			break
		picked.append(id)
	for id in picked:
		possible_hunters.erase(id)
	return picked


func _auto_ack_bots_and_arm_failsafe() -> void:
	if not multiplayer.is_server() or GameManager.local_game:
		return
	for raw_id in PlayerManager.player_presences.keys():
		var pid: int = int(raw_id)
		var is_connected_peer: bool = pid == 1 or Array(multiplayer.get_peers()).has(pid)
		if _is_bot_id(pid) or not is_connected_peer:
			acknowledge_role_rpc(pid)

	var tree: SceneTree = get_tree()
	if tree != null and is_inside_tree():
		var captured_round: int = int(current_round)
		tree.create_timer(3.0, false).timeout.connect(func():
			if not is_instance_valid(self) or not is_inside_tree():
				return
			if _mpgm_round_transitioned or int(current_round) != captured_round:
				return
			for raw_id in PlayerManager.player_presences.keys():
				acknowledge_role_rpc(int(raw_id))
		, CONNECT_ONE_SHOT)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_reset_round_cache_rpc() -> void:
	_mpgm_remote_duck_targets.clear()
	_mpgm_remote_duck_nodes.clear()
	_mpgm_last_sent_ducks.clear()
	_mpgm_bot_duck_progress.clear()
	_mpgm_play_active = false
	_mpgm_round_play_elapsed = 0.0
	_mpgm_bot_only_elapsed = 0.0
	_mpgm_round_timeout_triggered = false


func spawn_players():
	_unlock_spawners(self)
	_mpgm_round_transitioned = false
	_mpgm_ducks_killed = 0
	_mpgm_hunter_points_awarded = 0
	if GameManager.local_game:
		zz_mpgm_reset_round_cache_rpc()
	elif multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		zz_mpgm_reset_round_cache_rpc.rpc()

	var total: int = PlayerManager.player_presences.size()

	if GameManager.local_game:
		local_handler.clear_views()
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.0, false).timeout
	if not is_inside_tree():
		return

	players_acknowledged.clear()
	duck_players.clear()
	local_duck_players.clear()
	players.clear()
	_hunter_players.clear()
	var player_presence: PlayerPresence

	for pid in PlayerManager.player_presences.keys():
		local_game_players_order[int(pid)] = null

	var hunter_want: int = _mpgm_plan_round_hunters(total)
	var hunter_ids: Array[int] = _pick_hunters_preferring_humans(hunter_want)
	var hunter_names: Array[String] = []
	for hid in hunter_ids:
		if PlayerManager.player_presences.has(hid):
			hunter_names.append(String(PlayerManager.player_presences[hid].network_name))

	set_hunter_name_rpc.rpc(", ".join(hunter_names))
	if GameManager.local_game:
		set_local_lights()
	else:
		zz_mpgm_set_ambient_light_rpc.rpc(hunter_ids)
	_ensure_duck_spawns(maxi(total - hunter_ids.size(), 1))

	var spawn_positions: Array = duck_player_spawn_positions.get_children()
	spawn_positions.shuffle()
	player_count = total

	var counter := 0
	for network_id in PlayerManager.player_presences.keys():
		if hunter_ids.has(int(network_id)):
			continue
		player_presence = PlayerManager.player_presences[network_id]
		var player_character = duck_player_scene.instantiate()
		duck_player_spawn_parent.add_child(player_character, true)
		player_character.set_player_presence.rpc(player_presence.network_id)
		var sp: Node3D = spawn_positions[counter % spawn_positions.size()] as Node3D
		player_character.teleport_rpc.rpc(sp.global_position)
		player_character.dead.connect(_on_player_died)
		player_character.finished.connect(_on_player_finished)
		duck_players[player_presence.network_id] = player_character
		players.append(player_character)
		local_game_players_order[player_presence.network_id] = player_character
		if GameManager.local_game:
			local_duck_players[player_presence.network_id] = player_character
		counter += 1

	duck_player_count = duck_players.size()
	_mpgm_round_duck_count = duck_player_count
	_mpgm_initial_ducks = maxi(duck_player_count, 1)
	zz_mpgm_set_hunters_rpc.rpc(hunter_ids)

	var delay := 8.0
	if current_round > 0:
		delay = 5.0
	if GameManager.local_game:
		delay -= 2.0

	var axes: Dictionary = _hunter_axes()
	var base_y: float = (axes["base"] as Vector3).y
	var stool_bases: Array = []

	for hi in range(hunter_ids.size()):
		var hid: int = int(hunter_ids[hi])
		var hp: Node = hunter_player_scene.instantiate()
		hunter_player_spawn_parent.add_child(hp, true)
		hp.set_player_presence.rpc(hid)
		var h_pos: Vector3 = _hunter_position(hi, hunter_ids.size(), axes)
		if hi >= 2:
			stool_bases.append(Vector3(h_pos.x, base_y, h_pos.z))
		hp.setup_rpc.rpc(h_pos, duck_player_count)
		hp.zz_mpgm_set_hunter_balance_rpc.rpc(hunter_ids.size(), duck_player_count)
		hp.initialize_hunter_rpc.rpc(delay)
		local_game_players_order[hid] = hp
		_hunter_players.append(hp)
		players.append(hp)

	zz_mpgm_sync_hunter_stools_rpc.rpc(stool_bases, axes["forward"] as Vector3)

	hunter_player = _hunter_players[0] if not _hunter_players.is_empty() else null
	for nid in duck_players.keys():
		duck_player_added_rpc.rpc(nid)

	if GameManager.local_game and hunter_player != null:
		local_handler.setup(local_multiplayer_camera_viewport, hunter_player.local_viewport)
		for id in PlayerManager.player_presences.keys():
			acknowledge_role_rpc(id)
	else:
		_schedule_initial_bot_duck_sync()
		_auto_ack_bots_and_arm_failsafe()


@rpc("any_peer", "call_local", "reliable")
func acknowledge_role_rpc(_network_id: int):
	if not players_acknowledged.has(_network_id):
		players_acknowledged.append(_network_id)
	if not multiplayer.is_server():
		return
	if _mpgm_round_transitioned:
		return
	if players_acknowledged.size() >= PlayerManager.player_presences.size():
		_mpgm_round_transitioned = true
		if current_round == 0:
			first_round = false
			state_machine.transition_to_rpc.rpc(&"Round", {"round": round_number, "total": total_rounds})
		else:
			first_round = false
			state_machine.transition_to_rpc.rpc(&"RoleReveal")


func _mpgm_damage_taken(duck) -> int:
	if duck == null or not is_instance_valid(duck):
		return 0
	var max_hp: int = int(duck.get("max_health")) if "max_health" in duck else 2
	var hp: int = int(duck.get("health")) if "health" in duck else max_hp
	return clampi(max_hp - hp, 0, max_hp)


func _on_player_finished(_network_id: int):
	_mpgm_bot_only_elapsed = 0.0
	_mpgm_bot_duck_progress.erase(_network_id)
	if player_count <= 4:
		super(_network_id)
		return

	var was_duck: bool = duck_players.has(_network_id)
	var dmg_taken: int = _mpgm_damage_taken(duck_players[_network_id]) if was_duck else 0
	var pre_duck_score: int = int(player_scores.get(_network_id, 0))
	var j: int = players_finished.size()
	_mpgm_defer_end_check = true
	super(_network_id)
	_mpgm_defer_end_check = false

	if was_duck:
		if dmg_taken > 0:
			for h in _hunter_players:
				if is_instance_valid(h) and h.player_presence != null:
					var hid: int = int(h.player_presence.network_id)
					player_scores[hid] = int(player_scores.get(hid, 0)) + dmg_taken
		var rank_pts: int = 2 * maxi(_mpgm_round_duck_count - 1 - j, 0)
		player_scores[_network_id] = pre_duck_score + rank_pts
	check_game_end()


func _on_player_died(_network_id: int):
	if not duck_players.has(_network_id):
		return
	_mpgm_bot_only_elapsed = 0.0
	_mpgm_bot_duck_progress.erase(_network_id)
	if not is_instance_valid(hunter_player) and not _hunter_players.is_empty():
		for h in _hunter_players:
			if is_instance_valid(h):
				hunter_player = h
				break
	if not is_instance_valid(hunter_player) or hunter_player.player_presence == null:
		duck_players.erase(_network_id)
		if GameManager.local_game and local_duck_players.has(_network_id):
			local_duck_players.erase(_network_id)
		if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
			remove_spectate_player_rpc.rpc(_network_id)
		players_shot.append(_network_id)
		check_game_end()
		return

	if player_count <= 4:
		super(_network_id)
		return

	var pre_duck_score: int = int(player_scores.get(_network_id, 0))
	var i: int = players_shot.size()
	var pre_hunter_scores: Dictionary = {}
	for h in _hunter_players:
		if is_instance_valid(h) and h.player_presence != null:
			var hid: int = int(h.player_presence.network_id)
			pre_hunter_scores[hid] = int(player_scores.get(hid, 0))

	_mpgm_defer_end_check = true
	super(_network_id)
	_mpgm_defer_end_check = false

	for hid in pre_hunter_scores.keys():
		player_scores[hid] = int(pre_hunter_scores[hid]) + 2
	if player_scores.has(_network_id):
		player_scores[_network_id] = pre_duck_score + 2 * i
	check_game_end()


@rpc("any_peer", "call_local", "reliable")
func remove_player_rpc(_network_id: int):
	var player_instance = null
	for p in players:
		if is_instance_valid(p) and "player_presence" in p:
			var pres = p.get("player_presence")
			if pres != null and "network_id" in pres and int(pres.get("network_id")) == _network_id:
				player_instance = p
				break

	_mpgm_remote_duck_targets.erase(_network_id)
	_mpgm_remote_duck_nodes.erase(_network_id)
	_mpgm_last_sent_ducks.erase(_network_id)
	_mpgm_bot_duck_progress.erase(_network_id)
	possible_hunters.erase(_network_id)
	players_acknowledged.erase(_network_id)

	if player_instance != null and is_instance_valid(player_instance):
		if player_instance is DuckHuntDuckPlayer:
			if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
				remove_spectate_player_rpc.rpc(_network_id)
			duck_players.erase(_network_id)
			local_duck_players.erase(_network_id)
		elif player_instance is DuckHuntHunterPlayer:
			_hunter_players.erase(player_instance)
			hunter_player = _hunter_players[0] if not _hunter_players.is_empty() else null
			duck_player_count = maxi(duck_player_count - 1, 0)
		players.erase(player_instance)
		player_instance.queue_free()
	else:
		duck_players.erase(_network_id)
		local_duck_players.erase(_network_id)


func player_disconnected(_network_id: int):
	if not is_all_player_loaded:
		possible_hunters.erase(_network_id)
		players_acknowledged.erase(_network_id)
		return
	super(_network_id)


func _prune_invalid_round_actors() -> void:
	var dead_duck_keys: Array = []
	for raw_nid in duck_players.keys():
		var d = duck_players[raw_nid]
		if d == null or not is_instance_valid(d) or (d is Node and (d as Node).is_queued_for_deletion()):
			dead_duck_keys.append(raw_nid)
	for raw_nid in dead_duck_keys:
		duck_players.erase(raw_nid)

	var valid_hunters: Array[DuckHuntHunterPlayer] = []
	for h in _hunter_players:
		if h != null and is_instance_valid(h) and not (h as Node).is_queued_for_deletion():
			valid_hunters.append(h)
	_hunter_players = valid_hunters
	hunter_player = _hunter_players[0] if not _hunter_players.is_empty() else null


func check_game_end():
	if _mpgm_defer_end_check:
		return
	if not is_all_player_loaded:
		return
	_prune_invalid_round_actors()
	if resetting:
		return
	if not duck_players.is_empty() and not _hunter_players.is_empty():
		return
	_mpgm_play_active = false
	super()


func mpgm_override_final_scores(raw_scores: Dictionary) -> Dictionary:
	if player_count <= 4:
		return raw_scores
	var scale_f: float = 0.8 if player_count == 6 else (0.5 if player_count <= 8 else 0.4)
	var cap: int = 18 if player_count <= 8 else 20
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	var out: Dictionary = {}
	if sb != null:
		out = sb.call("scale_scores_dict", raw_scores, scale_f, cap)
	else:
		for k in raw_scores.keys():
			var v: int = maxi(0, int(raw_scores[k]))
			out[k] = mini(cap, maxi(1, roundi(float(v) * scale_f))) if v > 0 else 0
	player_scores.clear()
	for ok in out.keys():
		player_scores[int(ok)] = int(out[ok])
	set_meta(&"mpgm_scores_balanced", true)
	return out


@rpc("authority", "call_local", "reliable")
func zz_mpgm_sync_hunter_stools_rpc(stool_bases: Array, forward_dir: Vector3) -> void:
	var old: Node = get_node_or_null("MpgmHunterStools")
	if old != null and is_instance_valid(old):
		old.queue_free()
	if stool_bases.is_empty():
		return

	var container := Node3D.new()
	container.name = "MpgmHunterStools"
	add_child(container)

	var body_mat := StandardMaterial3D.new()
	body_mat.albedo_color = Color(0.28, 0.19, 0.12, 1.0)
	body_mat.roughness = 0.85

	var trim_mat := StandardMaterial3D.new()
	trim_mat.albedo_color = Color(0.42, 0.30, 0.19, 1.0)
	trim_mat.roughness = 0.72

	var yaw: float = atan2(forward_dir.x, forward_dir.z)
	for i in range(stool_bases.size()):
		var base_pos: Vector3 = stool_bases[i] as Vector3
		var stool := Node3D.new()
		stool.name = "HunterStool%d" % i
		container.add_child(stool)
		stool.global_position = base_pos
		stool.rotation.y = yaw

		var base_mesh := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.95, _BACK_ROW_STEP_Y, 0.95)
		box.material = body_mat
		base_mesh.mesh = box
		base_mesh.position = Vector3(0.0, _BACK_ROW_STEP_Y * 0.5, 0.0)
		stool.add_child(base_mesh)

		var top_mesh := MeshInstance3D.new()
		var top_box := BoxMesh.new()
		top_box.size = Vector3(1.04, 0.08, 1.04)
		top_box.material = trim_mat
		top_mesh.mesh = top_box
		top_mesh.position = Vector3(0.0, _BACK_ROW_STEP_Y - 0.02, 0.0)
		stool.add_child(top_mesh)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_set_ambient_light_rpc(hunter_ids: Array) -> void:
	if light_parent_ducks_only != null:
		light_parent_ducks_only.visible = not hunter_ids.has(multiplayer.get_unique_id())


@rpc("authority", "call_local", "reliable")
func zz_mpgm_set_hunters_rpc(hunter_ids: Array) -> void:
	if GameManager.local_game:
		is_hunter = false
		for id in PlayerManager.player_presences.keys():
			if not PlayerManager.player_presences[id].using_joystick:
				is_hunter = hunter_ids.has(id)
				break
		return
	is_hunter = hunter_ids.has(multiplayer.get_unique_id())
	if is_hunter:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	acknowledge_role_rpc.rpc(multiplayer.get_unique_id())
func _mpgm_bot_sync_interval() -> float:
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary:
			var np = (mp as Dictionary).get("net_perf", null)
			if np != null and np.has_method("get_bot_sync_interval"):
				return float(np.call("get_bot_sync_interval", 0.066))
	return 0.066


func _schedule_initial_bot_duck_sync() -> void:
	if GameManager.local_game or multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_mpgm_last_sent_ducks.clear()
	var tree: SceneTree = get_tree()
	if tree != null and is_inside_tree():
		tree.create_timer(0.18, false).timeout.connect(func():
			if is_instance_valid(self) and is_inside_tree():
				_broadcast_bot_ducks(true)
		, CONNECT_ONE_SHOT)


func _collect_bot_duck_batch(force_all: bool) -> Array:
	var batch: Array = []
	for raw_nid in duck_players.keys():
		var nid: int = int(raw_nid)
		if not _is_bot_id(nid):
			continue
		var d = duck_players[raw_nid]
		if not (d is Node3D) or not is_instance_valid(d) or not (d as Node).is_inside_tree():
			continue
		var d3: Node3D = d as Node3D
		var pos: Vector3 = d3.global_position
		var vis = d.get("visuals") if "visuals" in d else null
		var yaw: float = (vis as Node3D).rotation.y if (vis is Node3D and is_instance_valid(vis)) else d3.rotation.y
		var vel: Vector3 = d.get("velocity") as Vector3 if "velocity" in d and d.get("velocity") is Vector3 else Vector3.ZERO
		var moving: bool = Vector2(vel.x, vel.z).length_squared() > 0.09
		var crouching: bool = "is_crouching" in d and bool(d.get("is_crouching"))
		var alive: bool = (not ("active" in d) or bool(d.get("active"))) and (not ("health" in d) or int(d.get("health")) > 0)
		if not force_all and _mpgm_last_sent_ducks.has(nid):
			var prev: Array = _mpgm_last_sent_ducks[nid] as Array
			var prev_pos: Vector3 = prev[0] as Vector3
			var prev_yaw: float = float(prev[1])
			if prev_pos.distance_squared_to(pos) < 0.0004 and absf(angle_difference(prev_yaw, yaw)) < 0.025 and bool(prev[2]) == moving and bool(prev[3]) == crouching and bool(prev[4]) == alive:
				continue
		_mpgm_last_sent_ducks[nid] = [pos, yaw, moving, crouching, alive]
		batch.append([nid, pos, yaw, moving, crouching, alive])
	return batch


func _broadcast_bot_ducks(reliable_snap: bool = false) -> void:
	if GameManager.local_game or multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	if multiplayer.get_peers().is_empty():
		return
	var batch: Array = _collect_bot_duck_batch(reliable_snap)
	if batch.is_empty():
		return
	if reliable_snap:
		zz_mpgm_sync_bot_ducks_reliable_rpc.rpc(batch)
	else:
		zz_mpgm_sync_bot_ducks_rpc.rpc(batch)


func _resolve_remote_duck_node(nid: int) -> Node:
	if _mpgm_remote_duck_nodes.has(nid):
		var cached = _mpgm_remote_duck_nodes[nid]
		if cached != null and is_instance_valid(cached) and (cached as Node).is_inside_tree():
			return cached as Node
		_mpgm_remote_duck_nodes.erase(nid)
	if duck_player_spawn_parent != null and is_instance_valid(duck_player_spawn_parent):
		for ch in duck_player_spawn_parent.get_children():
			if ch == null or not is_instance_valid(ch) or not ("player_presence" in ch):
				continue
			var pres = ch.get("player_presence")
			if pres != null and "network_id" in pres and int(pres.get("network_id")) == nid:
				_mpgm_remote_duck_nodes[nid] = ch
				return ch
	return null


func _ingest_bot_ducks_batch(batch: Array, snap: bool) -> void:
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return
	for item in batch:
		if not (item is Array) or (item as Array).size() < 6:
			continue
		var arr: Array = item as Array
		var nid: int = int(arr[0])
		var pos: Vector3 = arr[1] as Vector3
		var yaw: float = float(arr[2])
		var moving: bool = bool(arr[3])
		var crouching: bool = bool(arr[4])
		var alive: bool = bool(arr[5])
		_mpgm_remote_duck_targets[nid] = {
			"pos": pos,
			"yaw": yaw,
			"moving": moving,
			"crouching": crouching,
			"alive": alive,
		}
		if snap:
			var dnode: Node = _resolve_remote_duck_node(nid)
			if dnode != null and dnode.has_method("mpgm_apply_remote_bot_pose"):
				dnode.call("mpgm_apply_remote_bot_pose", pos, yaw, moving, crouching, alive, true, 1.0)


@rpc("authority", "call_remote", "unreliable_ordered")
func zz_mpgm_sync_bot_ducks_rpc(batch: Array) -> void:
	_ingest_bot_ducks_batch(batch, false)


@rpc("authority", "call_remote", "reliable")
func zz_mpgm_sync_bot_ducks_reliable_rpc(batch: Array) -> void:
	_ingest_bot_ducks_batch(batch, true)


func _mpgm_resolve_stalled_ducks(prefer_finish_in_tunnel: bool) -> void:
	for raw_nid in duck_players.keys().duplicate():
		var d = duck_players.get(raw_nid)
		if not (d is Node3D) or not is_instance_valid(d):
			duck_players.erase(raw_nid)
			continue
		var d3: Node3D = d as Node3D
		if prefer_finish_in_tunnel and d3.global_position.z <= -24.0 and d.has_method("set_finished_rpc"):
			d.set_finished_rpc.rpc()
		elif d.has_method("shot_rpc"):
			d.shot_rpc.rpc(99)
	if not duck_players.is_empty():
		duck_players.clear()
		check_game_end()


func _mpgm_tick_round_failsafe(delta: float) -> void:
	if not _mpgm_play_active or resetting or _mpgm_round_timeout_triggered:
		return
	_prune_invalid_round_actors()
	if duck_players.is_empty() or _hunter_players.is_empty():
		check_game_end()
		return

	_mpgm_round_play_elapsed += delta
	if _mpgm_round_play_elapsed >= 150.0:
		_mpgm_round_timeout_triggered = true
		_mpgm_resolve_stalled_ducks(true)
		return

	var all_bots_left: bool = true
	for raw_nid in duck_players.keys():
		if not _is_bot_id(int(raw_nid)):
			all_bots_left = false
			break

	if not all_bots_left:
		_mpgm_bot_only_elapsed = 0.0
		_mpgm_bot_duck_progress.clear()
		return

	_mpgm_bot_only_elapsed += delta
	for raw_nid in duck_players.keys():
		var nid: int = int(raw_nid)
		var d = duck_players[raw_nid]
		if not (d is Node3D) or not is_instance_valid(d):
			continue
		var pos: Vector3 = (d as Node3D).global_position
		if not _mpgm_bot_duck_progress.has(nid):
			_mpgm_bot_duck_progress[nid] = [pos.z, 0.0]
			continue
		var entry: Array = _mpgm_bot_duck_progress[nid] as Array
		var best_z: float = float(entry[0])
		var stall_t: float = float(entry[1])
		if pos.z < best_z - 1.5:
			_mpgm_bot_duck_progress[nid] = [pos.z, 0.0]
		else:
			stall_t += delta
			if stall_t >= 12.0 and d.has_method("teleport_rpc"):
				var rescue_pos := Vector3(
					randf_range(-1.2, 1.2),
					0.5,
					-33.6
				) if pos.z <= -24.0 else Vector3(
					randf_range(-1.6, 1.6),
					0.5,
					clampf(pos.z - 3.5, -24.0, -10.5)
				)
				d.teleport_rpc.rpc(rescue_pos)
				_mpgm_bot_duck_progress[nid] = [rescue_pos.z, 0.0]
			else:
				_mpgm_bot_duck_progress[nid] = [best_z, stall_t]

	if _mpgm_bot_only_elapsed >= 45.0:
		_mpgm_round_timeout_triggered = true
		_mpgm_resolve_stalled_ducks(true)


func _physics_process(delta: float) -> void:
	if GameManager.local_game:
		_mpgm_tick_round_failsafe(delta)
		return
	if multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	if multiplayer.is_server():
		_mpgm_tick_round_failsafe(delta)
		if duck_players.is_empty() or multiplayer.get_peers().is_empty():
			return
		_mpgm_bot_sync_accum += delta
		_mpgm_bot_heartbeat += delta
		var interval: float = _mpgm_bot_sync_interval()
		if _mpgm_bot_sync_accum >= interval:
			_mpgm_bot_sync_accum = 0.0
			var force_hb: bool = _mpgm_bot_heartbeat >= 1.0
			if force_hb:
				_mpgm_bot_heartbeat = 0.0
			_broadcast_bot_ducks(force_hb)
	elif not _mpgm_remote_duck_targets.is_empty():
		var blend_t: float = clampf(delta * 18.0, 0.0, 1.0)
		for nid in _mpgm_remote_duck_targets.keys():
			var dnode: Node = _resolve_remote_duck_node(int(nid))
			if dnode != null and dnode.has_method("mpgm_apply_remote_bot_pose"):
				var row: Dictionary = _mpgm_remote_duck_targets[nid] as Dictionary
				dnode.call(
					"mpgm_apply_remote_bot_pose",
					row["pos"] as Vector3,
					float(row["yaw"]),
					bool(row["moving"]),
					bool(row["crouching"]),
					bool(row["alive"]),
					false,
					blend_t
				)
