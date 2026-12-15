extends "res://minigames/knife_at_the_office/scripts/knife_at_the_office.gd"

## 4-12P compatibility override for KnifeAtTheOffice (内部暗手).
## Fixes:
## 1. Runs _unlock_spawners + _disable_unreachable_searchables + _collect_reachable_searchables + _expand_spawns
##    BEFORE super._ready() so synchronous single-host / bot-filled load never sees only 4 spawns or wrong totals.
## 2. Places all 5-12P extra spawns strictly on open corridor floor clear of the central conference table
##    and chair colliders (never spawning inside/on top of the table or furniture).
## 3. Adopts MachineParty-Overtime's container-based syringe placement across the 34 reachable
##    `KnifeAtTheOfficeSearchable` containers, scaled to `clampi(ceili(N / 4.0), 1, 4)` syringes.
##    NEVER soft-locks even if all drawers are searched.
## 4. Sets infected move speed multiplier to 1.05x for >=5P, equips all holders together when
##    hunting starts, and awards surviving non-infected players +2 points.

var mpgm_owns_spawns: bool = true

const _DISABLED_SEARCHABLE_PATHS: Array[String] = [
	"Geometry/kato office art1/searchables parent/desk with drawers3/Searchable right side",
	"Geometry/kato office art1/searchables parent/desk with drawers2/Searchable left side",
]

# Curated open-corridor spawn candidates verified clear of central conference table
# (x in [-3.6, +3.6], z in [-11.5, -1.5]), metal chairs, lower office pillars
# (around x in [-5.2, -2.8] and [2.8, 5.2], z in [-0.2, 3.2]), and wall furniture.
const _OPEN_CORRIDOR_SPAWNS: Array[Vector3] = [
	# Left corridor
	Vector3(-5.20, 0.0, -9.20),
	Vector3(-5.20, 0.0, -4.70),
	Vector3(-5.60, 0.0, -2.20),
	Vector3(-7.40, 0.0, -7.80),
	Vector3(-7.40, 0.0, -5.20),
	Vector3(-7.40, 0.0, -2.20),
	Vector3(-7.60, 0.0, 0.50),
	Vector3(-7.60, 0.0, 2.40),
	# Right corridor (clearing metal chair_024 at (6.33, -3.54), east prop, and lower east pillar)
	Vector3(5.00, 0.0, -9.80),
	Vector3(5.00, 0.0, -5.00),
	Vector3(6.20, 0.0, -8.50),
	Vector3(6.20, 0.0, -6.00),
	Vector3(5.80, 0.0, -1.40),
	Vector3(7.40, 0.0, -1.20),
	Vector3(7.40, 0.0, 1.40),
	# South center open aisle (between the two lower pillars and south of metal chair_005)
	Vector3(-1.80, 0.0, 0.80),
	Vector3(0.20, 0.0, 0.80),
	Vector3(1.85, 0.0, 0.80),
	Vector3(-1.60, 0.0, 2.50),
	Vector3(0.30, 0.0, 2.50),
	Vector3(1.85, 0.0, 2.50),
]

var _mpgm_reachable_drawers: int = 0
var _mpgm_searchables: Array[KnifeAtTheOfficeSearchable] = []
var _mpgm_wall_segments: Array = []  # Array of [Vector2, Vector2] from ConcavePolygonShape3D colliders
var _mpgm_spawns_done: bool = false
var _mpgm_syringes_target: int = 1
var _mpgm_syringe_containers: Array[NodePath] = []
var _mpgm_searched_paths: Dictionary = {}
var _mpgm_found_syringes: Array[int] = []
var _mpgm_hunting_started: bool = false
var _mpgm_round_ended: bool = false

var _mpgm_hud_layer: CanvasLayer = null
var _mpgm_count_label: Label = null
var _mpgm_notice_label: Label = null
var _mpgm_notice_timer: float = 0.0
var _mpgm_synced_searched: int = 0
var _mpgm_synced_total: int = 0
var _mpgm_synced_found: int = 0
var _mpgm_synced_needed: int = 1
var _mpgm_local_has_pending_syringe: bool = false
var _mpgm_hud_accum: float = 0.0
var _mpgm_last_hud_txt: String = ""
var _mpgm_last_hud_warn: int = -1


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


func _target_count() -> int:
	var pres: int = PlayerManager.player_presences.size() if PlayerManager != null and PlayerManager.player_presences != null else 0
	if pres > 0:
		return clampi(pres, 2, 12)
	var cfg: int = 8
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary:
			cfg = int(meta.get("max_players", 8))
	return clampi(cfg, 4, 12)


static func _syringes_needed(total_players: int) -> int:
	return clampi(ceili(float(maxi(total_players, 1)) / 4.0), 1, 4)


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
	_disable_unreachable_searchables()
	_collect_reachable_searchables()
	_expand_spawns()
	_setup_search_hud()
	super._ready()


func _disable_unreachable_searchables() -> void:
	for rel in _DISABLED_SEARCHABLE_PATHS:
		var node: Node = get_node_or_null(rel)
		if node != null:
			node.set_meta(&"_mpgm_disabled", true)
		if node is Area3D:
			var a: Area3D = node as Area3D
			a.monitoring = false
			a.monitorable = false
			a.collision_layer = 0
			a.collision_mask = 0


func _collect_recursive(node: Node, out: Array[KnifeAtTheOfficeSearchable]) -> void:
	if node is KnifeAtTheOfficeSearchable:
		var s: KnifeAtTheOfficeSearchable = node as KnifeAtTheOfficeSearchable
		if not bool(s.get_meta(&"_mpgm_disabled", false)) and s.monitoring:
			out.append(s)
	for c in node.get_children():
		_collect_recursive(c, out)


func _collect_reachable_searchables() -> void:
	_mpgm_searchables.clear()
	_collect_recursive(self, _mpgm_searchables)
	_mpgm_reachable_drawers = _mpgm_searchables.size()
	if _mpgm_synced_total <= 0:
		_mpgm_synced_total = _mpgm_reachable_drawers


func _count_live_searched() -> int:
	var live: int = 0
	for s in _mpgm_searchables:
		if is_instance_valid(s) and bool(s.get("searched")):
			live += 1
	return maxi(live, _mpgm_synced_searched)


func _build_wall_segments() -> void:
	_mpgm_wall_segments.clear()
	for pth in [
		"Geometry/kato office art1/StaticBody3D/CollisionShape3D",
		"Geometry/wall padding collider/StaticBody3D/CollisionShape3D",
	]:
		var cs := get_node_or_null(pth) as CollisionShape3D
		if cs == null or not (cs.shape is ConcavePolygonShape3D):
			continue
		var faces: PackedVector3Array = (cs.shape as ConcavePolygonShape3D).get_faces()
		var xf: Transform3D = cs.global_transform
		var i: int = 0
		while i + 2 < faces.size():
			var a: Vector3 = xf * faces[i]
			var b: Vector3 = xf * faces[i + 1]
			var c: Vector3 = xf * faces[i + 2]
			i += 3
			var nrm: Vector3 = (b - a).cross(c - a)
			if nrm.length_squared() < 0.0001:
				continue
			if absf(nrm.normalized().y) >= 0.45:
				continue
			var min_y: float = minf(a.y, minf(b.y, c.y))
			var max_y: float = maxf(a.y, maxf(b.y, c.y))
			if max_y < 0.15 or min_y > 2.6:
				continue
			var pts: Array[Vector2] = [Vector2(a.x, a.z), Vector2(b.x, b.z), Vector2(c.x, c.z)]
			for e in [[pts[0], pts[1]], [pts[1], pts[2]], [pts[2], pts[0]]]:
				var p0: Vector2 = e[0]
				var p1: Vector2 = e[1]
				if p0.distance_to(p1) >= 0.08:
					_mpgm_wall_segments.append([p0, p1])


func _is_spawn_clear(pos: Vector3, min_margin: float) -> bool:
	# Hard exclude the central conference table + chairs zone in front of the projector.
	if pos.x >= -3.6 and pos.x <= 3.6 and pos.z >= -11.5 and pos.z <= -1.5:
		return false
	if _mpgm_wall_segments.is_empty():
		_build_wall_segments()
	var p2 := Vector2(pos.x, pos.z)
	for seg in _mpgm_wall_segments:
		var closest: Vector2 = Geometry2D.get_closest_point_to_segment(p2, seg[0] as Vector2, seg[1] as Vector2)
		if p2.distance_to(closest) < min_margin:
			return false
	var col_root := get_node_or_null("Geometry/colliders/StaticBody3D") as Node
	if col_root == null:
		return true
	for ch in col_root.get_children():
		if not (ch is CollisionShape3D):
			continue
		var cs := ch as CollisionShape3D
		if cs.shape == null:
			continue
		var rel: Vector3 = pos - cs.position
		var ry: float = -cs.rotation.y
		var lx: float = rel.x * cos(ry) - rel.z * sin(ry)
		var lz: float = rel.x * sin(ry) + rel.z * cos(ry)
		if cs.shape is BoxShape3D:
			var sz: Vector3 = (cs.shape as BoxShape3D).size * 0.5
			var dx: float = maxf(absf(lx) - sz.x, 0.0)
			var dz: float = maxf(absf(lz) - sz.z, 0.0)
			if Vector2(dx, dz).length() < min_margin:
				return false
		elif cs.shape is CylinderShape3D:
			var r: float = (cs.shape as CylinderShape3D).radius
			if Vector2(lx, lz).length() < r + min_margin:
				return false
	return true


func _expand_spawns() -> void:
	if _mpgm_spawns_done:
		return
	if player_spawn_positions_node == null:
		return
	var want: int = _target_count()
	var orig: Array[Vector3] = []
	for c in player_spawn_positions_node.get_children():
		if c is Node3D:
			orig.append((c as Node3D).position)
	if orig.size() >= want or orig.is_empty():
		_mpgm_spawns_done = true
		return

	var base_y: float = orig[0].y
	var chosen: Array[Vector3] = orig.duplicate()
	var pool: Array[Vector3] = []
	for cand in _OPEN_CORRIDOR_SPAWNS:
		var p := Vector3(cand.x, base_y, cand.z)
		if _is_spawn_clear(p, 0.90):
			pool.append(p)

	if pool.is_empty():
		pool = orig.duplicate()

	var proto: Node3D = player_spawn_positions_node.get_child(0) as Node3D
	while chosen.size() < want:
		var best: Vector3 = pool[0]
		var best_d: float = -1.0
		for cand in pool:
			var min_d: float = INF
			for c in chosen:
				min_d = minf(min_d, Vector2(cand.x - c.x, cand.z - c.z).length())
			if min_d > best_d:
				best_d = min_d
				best = cand
		chosen.append(best)
		var m: Node3D = proto.duplicate() as Node3D
		m.name = "MPGMSpawn%d" % player_spawn_positions_node.get_child_count()
		player_spawn_positions_node.add_child(m)
		m.position = best
	_mpgm_spawns_done = true


func _pick_initial_syringe_containers(syringe_count: int) -> Array[NodePath]:
	var out: Array[NodePath] = []
	var pool: Array[KnifeAtTheOfficeSearchable] = []
	for s in _mpgm_searchables:
		if is_instance_valid(s):
			pool.append(s)
	pool.shuffle()
	var want: int = mini(syringe_count, pool.size())
	while out.size() < want and not pool.is_empty():
		var best_idx: int = 0
		if not out.is_empty():
			var best_min_d: float = -1.0
			for i in range(pool.size()):
				var p3: Vector3 = pool[i].global_position
				var min_d: float = INF
				for np in out:
					var existing := get_node_or_null(np) as Node3D
					if existing != null:
						min_d = minf(min_d, p3.distance_to(existing.global_position))
				if min_d > best_min_d:
					best_min_d = min_d
					best_idx = i
		var picked: KnifeAtTheOfficeSearchable = pool[best_idx]
		pool.remove_at(best_idx)
		out.append(picked.get_path())
	return out


func spawn_players():
	_unlock_spawners(self)
	_disable_unreachable_searchables()
	_collect_reachable_searchables()
	_expand_spawns()

	_mpgm_found_syringes.clear()
	_mpgm_syringe_containers.clear()
	_mpgm_searched_paths.clear()
	_mpgm_hunting_started = false
	_mpgm_round_ended = false
	_mpgm_local_has_pending_syringe = false

	super()

	var n_players: int = PlayerManager.player_presences.size()
	var max_possible: int = maxi(_mpgm_reachable_drawers - 1, 1)
	_mpgm_syringes_target = mini(_syringes_needed(n_players), mini(max_possible, maxi(n_players - 1, 1)))
	if _mpgm_syringes_target < 1:
		_mpgm_syringes_target = 1

	_mpgm_syringe_containers = _pick_initial_syringe_containers(_mpgm_syringes_target)
	guaranteed_search_result = 999999
	searchables = _mpgm_searchables.duplicate()

	if multiplayer.is_server():
		if n_players >= 5:
			for p in players.values():
				if is_instance_valid(p) and p.has_method("zz_mpgm_set_infected_speed_rpc"):
					if GameManager.local_game:
						p.zz_mpgm_set_infected_speed_rpc(1.05)
					else:
						p.zz_mpgm_set_infected_speed_rpc.rpc(1.05)
		zz_mpgm_sync_hud_rpc.rpc(0, _mpgm_reachable_drawers, 0, _mpgm_syringes_target)


func _send_search_result(nid: int, found: bool) -> void:
	if not players.has(nid) or not is_instance_valid(players[nid]):
		return
	if GameManager.local_game:
		players[nid].search_result_rpc(found)
	else:
		players[nid].search_result_rpc.rpc(found)


func _unsearched_container_paths(exclude_assigned: bool = false) -> Array[NodePath]:
	var out: Array[NodePath] = []
	for s in _mpgm_searchables:
		if not is_instance_valid(s):
			continue
		var np: NodePath = s.get_path()
		if bool(s.get("searched")) or _mpgm_searched_paths.has(np):
			continue
		if exclude_assigned and _mpgm_syringe_containers.has(np):
			continue
		out.append(np)
	return out


func _relocate_syringe_container(from_pos: Vector3) -> bool:
	var candidates: Array[NodePath] = _unsearched_container_paths(true)
	if candidates.is_empty():
		return false
	var chosen_np: NodePath = candidates[0]
	var best_d: float = -1.0
	for np in candidates:
		var node := get_node_or_null(np) as Node3D
		if node != null:
			var d: float = node.global_position.distance_to(from_pos)
			if d > best_d:
				best_d = d
				chosen_np = np
	_mpgm_syringe_containers.append(chosen_np)
	return true


func _count_uninfected_humans() -> int:
	var n: int = 0
	for raw_id in active_players.keys():
		var pid: int = int(raw_id)
		if _is_bot_id(pid):
			continue
		if _mpgm_found_syringes.has(pid) or infected_players.has(pid):
			continue
		n += 1
	return n


func _auto_fill_remaining_syringes() -> void:
	var target: int = mini(_mpgm_syringes_target, maxi(active_players.size() - 1, 1))
	var humans: Array[int] = []
	var bots_pool: Array[int] = []
	for raw_id in active_players.keys():
		var pid: int = int(raw_id)
		if _mpgm_found_syringes.has(pid) or infected_players.has(pid):
			continue
		if _is_bot_id(pid):
			bots_pool.append(pid)
		else:
			humans.append(pid)
	humans.shuffle()
	bots_pool.shuffle()
	var candidates: Array[int] = []
	candidates.append_array(humans)
	candidates.append_array(bots_pool)
	for pid in candidates:
		if _mpgm_found_syringes.size() >= target:
			break
		_mpgm_found_syringes.append(pid)
	_mpgm_syringe_containers.clear()


@rpc("any_peer", "call_local", "reliable")
func request_item_find_rpc(_network_id: int):
	zz_mpgm_request_item_find_rpc(_network_id, NodePath(""))


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_request_item_find_rpc(_network_id: int, _container_path: NodePath) -> void:
	if not multiplayer.is_server():
		return

	containers_searched += 1
	if not _container_path.is_empty():
		_mpgm_searched_paths[_container_path] = true

	if searching_disabled or hunting_phase or _mpgm_hunting_started:
		_send_search_result(_network_id, false)
		zz_mpgm_sync_hud_rpc.rpc(containers_searched, _mpgm_reachable_drawers, _mpgm_found_syringes.size(), _mpgm_syringes_target)
		return

	var target: int = mini(_mpgm_syringes_target, maxi(active_players.size() - 1, 1))
	var already_holder: bool = _mpgm_found_syringes.has(_network_id) or infected_players.has(_network_id)
	var hit_idx: int = -1
	if not _container_path.is_empty():
		hit_idx = _mpgm_syringe_containers.find(_container_path)
	elif not _mpgm_syringe_containers.is_empty():
		var fallback_left: int = maxi(_mpgm_reachable_drawers - containers_searched, 0)
		if fallback_left < _mpgm_syringe_containers.size():
			hit_idx = 0

	var picked_pos: Vector3 = Vector3.ZERO
	if players.has(_network_id) and is_instance_valid(players[_network_id]):
		picked_pos = (players[_network_id] as Node3D).global_position

	if hit_idx >= 0:
		_mpgm_syringe_containers.remove_at(hit_idx)
		if not already_holder:
			_mpgm_found_syringes.append(_network_id)
			if _mpgm_found_syringes.size() < target:
				if players.has(_network_id) and is_instance_valid(players[_network_id]):
					var p = players[_network_id]
					if p.has_method("zz_mpgm_hold_syringe_rpc"):
						if GameManager.local_game:
							p.zz_mpgm_hold_syringe_rpc(_mpgm_found_syringes.size(), target)
						else:
							p.zz_mpgm_hold_syringe_rpc.rpc(_mpgm_found_syringes.size(), target)
				zz_mpgm_notify_infected_rpc.rpc(_mpgm_found_syringes.size(), target)
		else:
			_relocate_syringe_container(picked_pos)

	_send_search_result(_network_id, false)

	var unsearched: Array[NodePath] = _unsearched_container_paths(false)
	var uninfected_humans: int = _count_uninfected_humans()
	var only_bots_uninfected_done: bool = (
		uninfected_humans == 0
		and _mpgm_found_syringes.size() >= 1
		and containers_searched >= mini(maxi(int(round(float(_mpgm_reachable_drawers) * 0.45)), 8), maxi(_mpgm_reachable_drawers - 1, 1))
	)
	var out_of_containers: bool = unsearched.is_empty() or unsearched.size() <= _mpgm_syringe_containers.size()

	if _mpgm_found_syringes.size() >= target or out_of_containers or only_bots_uninfected_done:
		_auto_fill_remaining_syringes()
		zz_mpgm_sync_hud_rpc.rpc(containers_searched, _mpgm_reachable_drawers, _mpgm_found_syringes.size(), target)
		_mpgm_begin_hunting_phase()
		return

	zz_mpgm_sync_hud_rpc.rpc(containers_searched, _mpgm_reachable_drawers, _mpgm_found_syringes.size(), target)


func _mpgm_begin_hunting_phase() -> void:
	if _mpgm_hunting_started:
		return
	_mpgm_hunting_started = true
	hunting_phase = true

	set_searching_disabled_rpc.rpc(true)

	for hid in _mpgm_found_syringes:
		if not infected_players.has(hid):
			infected_players.append(hid)
			Globals.broadcast_mark_player_dead(hid)
		player_scores[hid] = player_scores.get(hid, 0) + 1
		if players.has(hid) and is_instance_valid(players[hid]):
			var p = players[hid]
			if p.has_method("zz_mpgm_clear_pending_rpc"):
				if GameManager.local_game:
					p.zz_mpgm_clear_pending_rpc()
				else:
					p.zz_mpgm_clear_pending_rpc.rpc()
			if GameManager.local_game:
				p.set_has_item_rpc(true, true)
			else:
				p.set_has_item_rpc.rpc(true, true)

	if not projector_started:
		start_projector_hide_hunt_loop_rpc.rpc()
	projector_started = true

	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.5).timeout
	if not is_inside_tree() or _mpgm_round_ended:
		return

	if light_handler != null and is_instance_valid(light_handler):
		light_handler.transition_to_dark_rpc.rpc()
	await tree.create_timer(3.0).timeout
	if not is_inside_tree() or _mpgm_round_ended:
		return

	var alive_count: int = maxi(active_players.size() - infected_players.size(), 0)
	if countdown_handler != null and is_instance_valid(countdown_handler):
		countdown_handler.set_active_rpc.rpc(alive_count)
	enable_player_fow_rpc.rpc()


func player_disconnected(_network_id: int):
	remove_player_rpc.rpc(_network_id)
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.0).timeout
	if not is_inside_tree() or not is_all_player_loaded:
		return
	check_game_end()


@rpc("any_peer", "call_local", "reliable")
func remove_player_rpc(_network_id: int):
	infected_players.erase(_network_id)
	_mpgm_found_syringes.erase(_network_id)
	super(_network_id)
	if multiplayer.is_server() and hunting_phase and countdown_handler != null and is_instance_valid(countdown_handler):
		var alive_uninfected: int = maxi(active_players.size() - infected_players.size(), 0)
		countdown_handler.update_alive_indicator_rpc.rpc(alive_uninfected)


func check_game_end():
	var stale: Array = []
	for raw_id in active_players.keys():
		var p = active_players[raw_id]
		if p == null or not is_instance_valid(p):
			stale.append(raw_id)
	for raw_id in stale:
		active_players.erase(raw_id)
		infected_players.erase(int(raw_id))
	for idx in range(infected_players.size() - 1, -1, -1):
		if not active_players.has(infected_players[idx]):
			infected_players.remove_at(idx)
	super()


@rpc("any_peer", "call_local", "reliable")
func _on_item_found(_network_id):
	if _mpgm_hunting_started:
		if not infected_players.has(_network_id):
			infected_players.append(_network_id)
		return
	if not _mpgm_found_syringes.has(_network_id):
		_mpgm_found_syringes.append(_network_id)
	_auto_fill_remaining_syringes()
	_mpgm_begin_hunting_phase()


func end_game():
	if _mpgm_round_ended:
		return
	_mpgm_round_ended = true

	for p in players.values():
		if is_instance_valid(p):
			p.set_active_rpc.rpc(false)

	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.0).timeout
	if not is_inside_tree():
		return

	# Surviving uninfected players receive +2 points in 5-12P (vanilla +1 in <=4P),
	# then balance N-player max score.
	var survivor_bonus: int = 2 if players.size() >= 5 else 1
	for p in players.values():
		if not is_instance_valid(p) or p.player_presence == null:
			continue
		var pid: int = int(p.player_presence.network_id)
		if infected_players.has(pid):
			continue
		player_scores[pid] = player_scores.get(pid, 0) + survivor_bonus
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	if sb != null:
		var normalized = sb.call("normalize_scores_dict", player_scores, players.size(), true)
		if normalized is Dictionary:
			player_scores.clear()
			for nk in (normalized as Dictionary).keys():
				player_scores[int(nk)] = int((normalized as Dictionary)[nk])
	set_meta(&"mpgm_scores_balanced", true)
	player_scores_finalized.emit(player_scores)

	await tree.create_timer(1.0).timeout
	if not is_inside_tree():
		return
	set_minigame_sfx_linear_volume_rpc.rpc(0.0)
	state_machine.transition_to_rpc.rpc(&"Finished")
	set_effects_visibility_rpc.rpc(false)


func _setup_search_hud() -> void:
	if _mpgm_hud_layer != null and is_instance_valid(_mpgm_hud_layer):
		return
	var hud := CanvasLayer.new()
	hud.name = "MpgmSearchHud"
	hud.layer = 100
	add_child(hud)
	_mpgm_hud_layer = hud

	var font: Font = load("res://fonts/Terminal F4.ttf") as Font if ResourceLoader.exists("res://fonts/Terminal F4.ttf") else null

	var lbl := Label.new()
	lbl.name = "MpgmSearchCountLabel"
	lbl.anchor_left = 1.0
	lbl.anchor_right = 1.0
	lbl.anchor_top = 0.0
	lbl.anchor_bottom = 0.0
	lbl.offset_left = -380.0
	lbl.offset_top = 58.0
	lbl.offset_right = -18.0
	lbl.offset_bottom = 96.0
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	lbl.add_theme_font_size_override("font_size", 24)
	lbl.add_theme_color_override("font_color", Color(0.95, 0.96, 0.98, 0.96))
	lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	lbl.add_theme_constant_override("outline_size", 4)
	if font != null:
		lbl.add_theme_font_override("font", font)
	hud.add_child(lbl)
	_mpgm_count_label = lbl

	var notice := Label.new()
	notice.name = "MpgmInfectionNoticeLabel"
	notice.anchor_left = 1.0
	notice.anchor_right = 1.0
	notice.anchor_top = 0.0
	notice.anchor_bottom = 0.0
	notice.offset_left = -460.0
	notice.offset_top = 98.0
	notice.offset_right = -18.0
	notice.offset_bottom = 136.0
	notice.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	notice.add_theme_font_size_override("font_size", 20)
	notice.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35, 1.0))
	notice.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	notice.add_theme_constant_override("outline_size", 4)
	if font != null:
		notice.add_theme_font_override("font", font)
	notice.visible = false
	hud.add_child(notice)
	_mpgm_notice_label = notice


func _pick_hud_text(zh_cn: String, zh_tw: String, en: String) -> String:
	if Engine.has_meta(&"mpgm_core"):
		var core = Engine.get_meta(&"mpgm_core")
		if core is Dictionary and core.get("locale") != null:
			return str(core["locale"].pick(zh_cn, zh_tw, en))
	var loc: String = TranslationServer.get_locale().to_lower()
	if loc.begins_with("zh") or loc == "zhs":
		if loc.contains("tw") or loc.contains("hk") or loc.contains("hant") or loc == "zht":
			return zh_tw
		return zh_cn
	return en


func _process(delta: float) -> void:
	super(delta)
	_refresh_search_hud(delta)


func _refresh_search_hud(delta: float) -> void:
	if _mpgm_hud_layer == null or not is_instance_valid(_mpgm_hud_layer):
		return
	var hide_hud: bool = hunting_phase or _mpgm_hunting_started or searching_disabled
	_mpgm_hud_layer.visible = not hide_hud
	if hide_hud:
		return

	if _mpgm_notice_label != null and _mpgm_notice_timer > 0.0:
		_mpgm_notice_timer = maxf(_mpgm_notice_timer - delta, 0.0)
		if _mpgm_notice_timer <= 0.0 and not _mpgm_local_has_pending_syringe:
			_mpgm_notice_label.visible = false

	_mpgm_hud_accum += delta
	if _mpgm_hud_accum < 0.10:
		return
	_mpgm_hud_accum = 0.0

	if _mpgm_count_label != null:
		var total: int = maxi(_mpgm_synced_total, _mpgm_reachable_drawers)
		var searched: int = _count_live_searched()
		var needed: int = maxi(_mpgm_synced_needed, 1)
		var found: int = _mpgm_synced_found
		var base_txt: String = _pick_hud_text(
			"容器 %d/%d" % [searched, total],
			"容器 %d/%d" % [searched, total],
			"CONTAINERS %d/%d" % [searched, total]
		)
		if needed > 1:
			base_txt += _pick_hud_text(
				"  针筒 %d/%d" % [found, needed],
				"  針筒 %d/%d" % [found, needed],
				"  SYRINGES %d/%d" % [found, needed]
			)
		if base_txt != _mpgm_last_hud_txt:
			_mpgm_last_hud_txt = base_txt
			_mpgm_count_label.text = base_txt
		var warn_state: int = 1 if (total > 0 and searched >= total) else 0
		if warn_state != _mpgm_last_hud_warn:
			_mpgm_last_hud_warn = warn_state
			var col: Color = Color(1.0, 0.30, 0.30, 0.98) if warn_state == 1 else Color(0.95, 0.96, 0.98, 0.96)
			_mpgm_count_label.add_theme_color_override("font_color", col)

	if _mpgm_notice_label != null and _mpgm_notice_timer <= 0.0 and _mpgm_local_has_pending_syringe:
		var pending_txt: String = _pick_hud_text(
			"你已秘藏针筒 (%d/%d)，找齐后统一猎杀" % [_mpgm_synced_found, maxi(_mpgm_synced_needed, 1)],
			"你已秘藏針筒 (%d/%d)，找齊後統一獵殺" % [_mpgm_synced_found, maxi(_mpgm_synced_needed, 1)],
			"SYRINGE HELD (%d/%d) - HUNT STARTS TOGETHER" % [_mpgm_synced_found, maxi(_mpgm_synced_needed, 1)]
		)
		if _mpgm_notice_label.text != pending_txt:
			_mpgm_notice_label.text = pending_txt
			_mpgm_notice_label.add_theme_color_override("font_color", Color(0.45, 0.95, 0.55, 1.0))
		_mpgm_notice_label.visible = true


func mpgm_on_local_pending_syringe(found_count: int, target_count: int) -> void:
	_mpgm_local_has_pending_syringe = true
	_mpgm_synced_found = found_count
	_mpgm_synced_needed = target_count


@rpc("authority", "call_local", "reliable")
func zz_mpgm_sync_hud_rpc(searched: int, total: int, found_syringes: int, needed_syringes: int) -> void:
	_mpgm_synced_searched = searched
	_mpgm_synced_total = total
	_mpgm_synced_found = found_syringes
	_mpgm_synced_needed = needed_syringes


@rpc("authority", "call_local", "reliable")
func zz_mpgm_notify_infected_rpc(found_syringes: int, needed_syringes: int) -> void:
	_mpgm_synced_found = found_syringes
	_mpgm_synced_needed = needed_syringes
	if _mpgm_notice_label != null and not _mpgm_local_has_pending_syringe:
		_mpgm_notice_label.text = _pick_hud_text(
			"有人已被感染 (%d/%d)" % [found_syringes, needed_syringes],
			"有人已被感染 (%d/%d)" % [found_syringes, needed_syringes],
			"SOMEONE INFECTED (%d/%d)" % [found_syringes, needed_syringes]
		)
		_mpgm_notice_label.add_theme_color_override("font_color", Color(1.0, 0.35, 0.35, 1.0))
		_mpgm_notice_label.visible = true
		_mpgm_notice_timer = 3.5
