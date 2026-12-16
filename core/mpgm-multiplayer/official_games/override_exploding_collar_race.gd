extends "res://minigames/exploding_collar_race/scripts/exploding_collar_race.gd"

## 1-12P compatibility override for ExplodingCollarRace.
## Row layout requested:
##   1-4  -> 1 single row
##   5-8  -> 2 staggered rows
##   9-12 -> 2 staggered rows (widened 1.35x corridor)
##   13-16 -> 3 staggered rows (widened 1.50x corridor)

var mpgm_owns_spawns: bool = true

const _WIDE_SCALE_NODES: Array[String] = [
	"Geometry",
	"Colliders",
	"Interactive",
	"Harvester/KillArea",
	"Harvester/BehindKillArea",
	"Harvester/mine clearing machine1",
]
const _WIDE_MOVE_PARENTS: Array[String] = ["StaticBody3D"]
const _SIGN_COLLIDER := "StaticBody3D/CollisionShape3D8"
const _SIGN_VISUAL := "Geometry/collar race level mesh3/sand minefield/sign pole"

var _mpgm_wide: float = 1.0
var _mpgm_corridor_done: bool = false
var _mpgm_dead_order: Array[int] = []
var _mpgm_mines_scaled: bool = false
var _mpgm_bot_sync_accum: float = 0.0
var _mpgm_bot_heartbeat: float = 0.0
var _mpgm_last_sent_bots: Dictionary = {} # nid -> [pos, yaw, moving, alive]
var _mpgm_remote_bot_targets: Dictionary = {} # nid -> {pos, yaw, moving, alive}
var _mpgm_remote_bot_nodes: Dictionary = {} # nid -> Node3D
var _mpgm_game_ended: bool = false
var _mpgm_watchdog_accum: float = 0.0
var _mpgm_dead_since: Dictionary = {} # nid -> elapsed seconds while lives <= 0 and not active
var _mpgm_harvester_done_time: float = 0.0


static func _unlock_spawners(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MultiplayerSpawner:
		var sp: MultiplayerSpawner = node as MultiplayerSpawner
		if sp.spawn_limit > 0:
			sp.spawn_limit = 0
	for ch in node.get_children():
		_unlock_spawners(ch)


func _ready() -> void:
	_unlock_spawners(self)
	var n := clampi(PlayerManager.player_presences.size(), 1, 16)
	_mpgm_wide = _target_width_scale(n)
	if _mpgm_wide > 1.0 and not _mpgm_corridor_done:
		_mpgm_corridor_done = true
		_widen_corridor(_mpgm_wide)
	_setup_staggered_spawns(n)
	super._ready()


func _target_width_scale(n: int) -> float:
	if n <= 4:
		return 1.0
	if n <= 8:
		return 1.2
	if n <= 12:
		return 1.35
	return 1.5


func _widen_corridor(wide: float) -> void:
	for path in _WIDE_SCALE_NODES:
		var node := get_node_or_null(path) as Node3D
		if node != null:
			node.scale = Vector3(wide, node.scale.y, node.scale.z)
	for parent_path in _WIDE_MOVE_PARENTS:
		var parent := get_node_or_null(parent_path)
		if parent != null:
			for ch in parent.get_children():
				if ch is Node3D:
					var n3 := ch as Node3D
					n3.position = Vector3(n3.position.x * wide, n3.position.y, n3.position.z)
	var sign_shift := 3.0 * (wide / 1.2)
	var vis := get_node_or_null(_SIGN_VISUAL) as Node3D
	if vis != null:
		vis.position.x += sign_shift / wide
	var col := get_node_or_null(_SIGN_COLLIDER) as Node3D
	if col != null:
		col.position.x += sign_shift


func _setup_staggered_spawns(n: int) -> void:
	if player_spawn_positions.is_empty():
		return
	var parent := player_spawn_positions[0].get_parent() as Node3D
	if parent == null:
		return

	var coords: Array[Vector2] = _compute_row_coords(n, _mpgm_wide)
	var updated: Array[Node3D] = []
	for i in coords.size():
		var marker: Node3D
		if i < player_spawn_positions.size() and is_instance_valid(player_spawn_positions[i]):
			marker = player_spawn_positions[i]
		else:
			marker = Marker3D.new()
			marker.name = "MPGMSpawn%d" % i
			parent.add_child(marker)
		marker.global_position = Vector3(coords[i].x, 0.0, coords[i].y)
		updated.append(marker)

	player_spawn_positions = updated


func _compute_row_coords(n: int, wide: float) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	var half_x := clampf(6.6 * wide, 5.2, 10.8)

	if n <= 4:
		var row := _spread_x_row(n, clampf(half_x * 0.8, 3.6, 6.2), 4.6, 0.0)
		pts.append_array(row)
		return pts

	if n <= 12:
		# 5-8 and 9-12: 2 staggered rows (front closer to start line, back further behind)
		var front_count := ceili(float(n) * 0.5)
		var back_count := n - front_count
		var step := (2.0 * half_x) / float(maxi(front_count, 2))
		var front_row := _spread_x_row(front_count, half_x, 2.3, 0.0)
		var back_row := _spread_x_row(back_count, half_x, 6.3, step * 0.45)
		pts.append_array(front_row)
		pts.append_array(back_row)
		return pts

	# 13-16: 3 staggered rows (evenly balanced across 3 rows with alternating horizontal offset)
	var r0 := ceili(float(n) / 3.0)
	var r1 := ceili(float(n - r0) * 0.5)
	var r2 := n - r0 - r1
	var step3 := (2.0 * half_x) / float(maxi(r0, 3))
	pts.append_array(_spread_x_row(r0, half_x, 1.5, -step3 * 0.2))
	pts.append_array(_spread_x_row(r1, half_x, 4.4, step3 * 0.3))
	pts.append_array(_spread_x_row(r2, half_x, 7.3, -step3 * 0.15))
	return pts


func _spread_x_row(count: int, half_x: float, z: float, x_offset: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if count <= 0:
		return out
	if count == 1:
		out.append(Vector2(clampf(x_offset, -half_x, half_x), z))
		return out
	var min_x := -half_x * 0.92
	var max_x := half_x * 0.92
	var limit := 7.4 * _mpgm_wide
	for i in count:
		var t := float(i) / float(count - 1)
		var x := lerpf(min_x, max_x, t) + x_offset
		x = clampf(x, -limit, limit)
		out.append(Vector2(x, clampf(z, -7.5, 8.8)))
	return out


func spawn_players():
	_mpgm_game_ended = false
	_mpgm_watchdog_accum = 0.0
	_mpgm_dead_since.clear()
	_mpgm_harvester_done_time = 0.0
	_mpgm_dead_order.clear()
	var want: int = maxi(int(PlayerManager.player_presences.size()), player_spawn_positions.size())
	if player_spawn_positions.size() < want:
		_setup_staggered_spawns(clampi(want, 1, 12))
	super()
	_schedule_initial_bot_sync()


func spawn_mines():
	_mpgm_mines_scaled = false
	super()
	if _mpgm_wide > 1.0 and not _mpgm_mines_scaled and mines_node_parent != null:
		_mpgm_mines_scaled = true
		for ch in mines_node_parent.get_children():
			if ch is Node3D:
				var m := ch as Node3D
				m.global_position = Vector3(m.global_position.x * _mpgm_wide, m.global_position.y, m.global_position.z)


func _on_player_exploded(network_id):
	if not _mpgm_dead_order.has(network_id):
		_mpgm_dead_order.append(network_id)
	super(network_id)


func check_game_end():
	if _mpgm_game_ended:
		return
	if active_players.is_empty():
		_mpgm_game_ended = true
		_apply_ranked_scores()
	super()


func _on_finish_area_entered(body):
	if body is ExplodingCollarRacePlayer:
		if not body.active or finished_players.has(body):
			return
	super(body)


func _apply_ranked_scores() -> void:
	var d := _mpgm_dead_order.size()
	var f := finished_players.size()
	var order: Array[int] = []
	var finish_full_lives: Dictionary = {}
	for id in player_scores.keys():
		player_scores[id] = 0
	for i in d:
		var dead_id := int(_mpgm_dead_order[i])
		if player_scores.has(dead_id) and not order.has(dead_id):
			order.append(dead_id)
	for j in range(f - 1, -1, -1):
		var p = finished_players[j]
		if p == null or not is_instance_valid(p) or p.player_presence == null:
			continue
		var pid: int = int(p.player_presence.network_id)
		if not player_scores.has(pid) or order.has(pid):
			continue
		order.append(pid)
		if p.lives == p.max_lives:
			finish_full_lives[pid] = true

	var total_n: int = order.size()
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	for idx in total_n:
		var pid: int = order[idx]
		var base_sc: int = idx
		if total_n > 4:
			if sb != null:
				base_sc = int(sb.call("ranked_score_0based", idx, total_n))
			else:
				var cap: int = 4 if total_n <= 8 else 5
				base_sc = cap if idx == total_n - 1 else mini(cap - 1, roundi(float(idx) / float(maxi(1, total_n - 1)) * float(cap)))
		var bonus: int = 1 if finish_full_lives.has(pid) else 0
		if sb != null:
			player_scores[pid] = int(sb.call("cap_with_bonus", base_sc, bonus, total_n))
		else:
			var hard_cap: int = (maxi(1, total_n - 1) if total_n <= 4 else ((total_n - 1) if total_n <= 8 else 8)) + 1
			player_scores[pid] = mini(hard_cap, base_sc + bonus)
	if total_n > 4:
		var scale_f: float = 0.75 if total_n <= 8 else 0.70
		if sb != null:
			var scaled = sb.call("scale_scores_dict", player_scores, scale_f)
			if scaled is Dictionary:
				player_scores.clear()
				for k in (scaled as Dictionary).keys():
					player_scores[int(k)] = int((scaled as Dictionary)[k])
		else:
			for id in player_scores.keys():
				var v: int = maxi(0, int(player_scores[id]))
				player_scores[id] = maxi(1, roundi(float(v) * scale_f)) if v > 0 else 0
	set_meta(&"mpgm_scores_balanced", true)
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


func _mpgm_bot_sync_interval() -> float:
	if Engine.has_meta(&"mpgm_multiplayer"):
		var mp = Engine.get_meta(&"mpgm_multiplayer")
		if mp is Dictionary:
			var np = (mp as Dictionary).get("net_perf", null)
			if np != null and np.has_method("get_bot_sync_interval"):
				return float(np.call("get_bot_sync_interval", 0.066))
	return 0.066


func _schedule_initial_bot_sync() -> void:
	if GameManager.local_game or multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_mpgm_last_sent_bots.clear()
	var tree: SceneTree = get_tree()
	if tree != null and is_inside_tree():
		tree.create_timer(0.18, false).timeout.connect(func():
			if is_instance_valid(self) and is_inside_tree():
				_broadcast_bot_players(true)
		, CONNECT_ONE_SHOT)


func _collect_bot_players_batch(force_all: bool) -> Array:
	var batch: Array = []
	for p in active_players:
		if not (p is Node3D) or not is_instance_valid(p) or not (p as Node).is_inside_tree():
			continue
		var pres = p.get("player_presence") if "player_presence" in p else null
		if pres == null or not ("network_id" in pres):
			continue
		var nid: int = int(pres.get("network_id"))
		if not _is_bot_id(nid):
			continue
		var p3: Node3D = p as Node3D
		var pos: Vector3 = p3.global_position
		var vis = p.get("visuals") if "visuals" in p else null
		var yaw: float = (vis as Node3D).rotation.y if (vis is Node3D and is_instance_valid(vis)) else p3.rotation.y
		var vel: Vector3 = p.get("velocity") as Vector3 if "velocity" in p and p.get("velocity") is Vector3 else Vector3.ZERO
		var moving: bool = Vector2(vel.x, vel.z).length_squared() > 0.09
		var alive: bool = (not ("active" in p) or bool(p.get("active"))) and (not ("is_dead" in p) or not bool(p.get("is_dead")))
		if not force_all and _mpgm_last_sent_bots.has(nid):
			var prev: Array = _mpgm_last_sent_bots[nid] as Array
			var prev_pos: Vector3 = prev[0] as Vector3
			var prev_yaw: float = float(prev[1])
			if prev_pos.distance_squared_to(pos) < 0.0004 and absf(angle_difference(prev_yaw, yaw)) < 0.025 and bool(prev[2]) == moving and bool(prev[3]) == alive:
				continue
		_mpgm_last_sent_bots[nid] = [pos, yaw, moving, alive]
		batch.append([nid, pos, yaw, moving, alive])
	return batch


func _broadcast_bot_players(reliable_snap: bool = false) -> void:
	if GameManager.local_game or multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	if multiplayer.get_peers().is_empty():
		return
	var batch: Array = _collect_bot_players_batch(reliable_snap)
	if batch.is_empty():
		return
	if reliable_snap:
		zz_mpgm_sync_bot_players_reliable_rpc.rpc(batch)
	else:
		zz_mpgm_sync_bot_players_rpc.rpc(batch)


func _resolve_remote_bot_node(nid: int) -> Node:
	if _mpgm_remote_bot_nodes.has(nid):
		var cached = _mpgm_remote_bot_nodes[nid]
		if cached != null and is_instance_valid(cached) and (cached as Node).is_inside_tree():
			return cached as Node
		_mpgm_remote_bot_nodes.erase(nid)
	var parent_node = get("players_node_parent") if "players_node_parent" in self else null
	if parent_node is Node and is_instance_valid(parent_node):
		for ch in (parent_node as Node).get_children():
			if ch == null or not is_instance_valid(ch) or not ("player_presence" in ch):
				continue
			var pres = ch.get("player_presence")
			if pres != null and "network_id" in pres and int(pres.get("network_id")) == nid:
				_mpgm_remote_bot_nodes[nid] = ch
				return ch
	for ap in active_players:
		if ap is Node and is_instance_valid(ap) and "player_presence" in ap:
			var apres = ap.get("player_presence")
			if apres != null and "network_id" in apres and int(apres.get("network_id")) == nid:
				_mpgm_remote_bot_nodes[nid] = ap
				return ap as Node
	return null


func _ingest_bot_players_batch(batch: Array, snap: bool) -> void:
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		return
	for item in batch:
		if not (item is Array) or (item as Array).size() < 5:
			continue
		var arr: Array = item as Array
		var nid: int = int(arr[0])
		var pos: Vector3 = arr[1] as Vector3
		var yaw: float = float(arr[2])
		var moving: bool = bool(arr[3])
		var alive: bool = bool(arr[4])
		_mpgm_remote_bot_targets[nid] = {
			"pos": pos,
			"yaw": yaw,
			"moving": moving,
			"alive": alive,
		}
		if snap:
			var pnode: Node = _resolve_remote_bot_node(nid)
			if pnode != null and pnode.has_method("mpgm_apply_remote_bot_pose"):
				pnode.call("mpgm_apply_remote_bot_pose", pos, yaw, moving, alive, true, 1.0)


@rpc("authority", "call_remote", "unreliable_ordered")
func zz_mpgm_sync_bot_players_rpc(batch: Array) -> void:
	_ingest_bot_players_batch(batch, false)


@rpc("authority", "call_remote", "reliable")
func zz_mpgm_sync_bot_players_reliable_rpc(batch: Array) -> void:
	_ingest_bot_players_batch(batch, true)


func _mpgm_prune_active_players() -> void:
	for i in range(active_players.size() - 1, -1, -1):
		var p = active_players[i]
		if p == null or not is_instance_valid(p) or p.player_presence == null:
			active_players.remove_at(i)


func _mpgm_run_round_watchdog(step: float) -> void:
	if _mpgm_game_ended:
		return
	if state_machine == null or state_machine.current_state == null or String(state_machine.current_state.name) != "Play":
		return
	var active_peers := {1: true}
	if not GameManager.local_game and multiplayer != null and multiplayer.has_multiplayer_peer():
		for pid in multiplayer.get_peers():
			active_peers[int(pid)] = true
	var has_harv_dir: bool = false
	var harv_dir: Vector3 = Vector3.FORWARD
	if harvester != null and is_instance_valid(harvester) and harvester.active:
		var harv_vec: Vector3 = harvester.end_position - harvester.start_position
		if harv_vec.length_squared() > 0.01:
			has_harv_dir = true
			harv_dir = harv_vec.normalized()
	for p in active_players.duplicate():
		if p == null or not is_instance_valid(p) or p.player_presence == null:
			active_players.erase(p)
			continue
		var nid: int = int(p.player_presence.network_id)
		if finished_players.has(p):
			active_players.erase(p)
			_mpgm_dead_since.erase(nid)
			continue
		if not GameManager.local_game and not _is_bot_id(nid) and not active_peers.has(nid):
			remove_active_player_rpc.rpc(nid, true)
			_mpgm_dead_since.erase(nid)
			continue
		if p.lives <= 0 and not p.active:
			var dead_elapsed: float = float(_mpgm_dead_since.get(nid, 0.0)) + step
			_mpgm_dead_since[nid] = dead_elapsed
			if dead_elapsed >= 4.5:
				if not _mpgm_dead_order.has(nid):
					_mpgm_dead_order.append(nid)
				remove_active_player_rpc.rpc(nid)
				_mpgm_dead_since.erase(nid)
			continue
		_mpgm_dead_since.erase(nid)
		if p.active and p.lives > 0 and has_harv_dir:
			if (p.global_position - harvester.global_position).dot(harv_dir) < -3.5:
				p.explode_rpc.rpc(999)
	if harvester != null and is_instance_valid(harvester) and harvester.active and harvester.global_position.distance_to(harvester.end_position) < 0.5:
		_mpgm_harvester_done_time += step
		if _mpgm_harvester_done_time >= 15.0:
			for p in active_players.duplicate():
				if is_instance_valid(p) and p.active:
					p.explode_rpc.rpc(999)
	if active_players.is_empty() and not _mpgm_game_ended:
		check_game_end()


func _physics_process(delta: float) -> void:
	_mpgm_prune_active_players()
	super._physics_process(delta)
	if GameManager.local_game or multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	if multiplayer.is_server():
		_mpgm_watchdog_accum += delta
		if _mpgm_watchdog_accum >= 0.5:
			var step: float = _mpgm_watchdog_accum
			_mpgm_watchdog_accum = 0.0
			_mpgm_run_round_watchdog(step)
		if active_players.is_empty() or multiplayer.get_peers().is_empty():
			return
		_mpgm_bot_sync_accum += delta
		_mpgm_bot_heartbeat += delta
		var interval: float = _mpgm_bot_sync_interval()
		if _mpgm_bot_sync_accum >= interval:
			_mpgm_bot_sync_accum = 0.0
			var force_hb: bool = _mpgm_bot_heartbeat >= 1.0
			if force_hb:
				_mpgm_bot_heartbeat = 0.0
			_broadcast_bot_players(force_hb)
	elif not _mpgm_remote_bot_targets.is_empty():
		var blend_t: float = clampf(delta * 18.0, 0.0, 1.0)
		for nid in _mpgm_remote_bot_targets.keys():
			var pnode: Node = _resolve_remote_bot_node(int(nid))
			if pnode != null and pnode.has_method("mpgm_apply_remote_bot_pose"):
				var row: Dictionary = _mpgm_remote_bot_targets[nid] as Dictionary
				pnode.call(
					"mpgm_apply_remote_bot_pose",
					row["pos"] as Vector3,
					float(row["yaw"]),
					bool(row["moving"]),
					bool(row["alive"]),
					false,
					blend_t
				)
