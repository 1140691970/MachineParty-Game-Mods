extends "res://minigames/forklift_certified/scripts/forklift_certified.gd"

## 4-12P compatibility override for ForkliftCertified (叉车认证).
## - Dynamically expands warehouse arena and adds DropAreas 5..8 at >8 / >10 / >12 / >14 players.
## - Scales Poisson crate counts, crate spawn extent, and active-team score multipliers.
## - Paces eliminations across rounds (up to 3 teams/round at 8 teams, 2/round at 5..7, 1/round at <=4)
##   while keeping ties fair and never wiping all remaining teams when all score zero.

var mpgm_owns_spawns: bool = true

const _MAX_TEAM_SIZE: int = 4
const _MATE_LATERAL_HALF: float = 2.35
const _MATE_ROW_STEP: float = 7.2
const _UNIFORM_AREA_W: float = 13.2
const _UNIFORM_AREA_D: float = 12.0

var _mpgm_spawns: Array = []          # flat [area_i * _MAX_TEAM_SIZE + mate_i] -> [pos, yaw]
var _mpgm_area_members: Array = []    # [area_i] -> Array[int] network_ids
var _mpgm_area_mults: Dictionary = {} # area -> int multiplier
var _mpgm_blood_pool: Array = []
var _mpgm_floor_indicator_surfaces: Array = []
var _mpgm_floor_mask_mat: StandardMaterial3D = null

var _mpgm_arena_configured_for: int = -1
var _mpgm_captured_base: bool = false
var _mpgm_base_csg_size: Vector3 = Vector3(53.56854, 22.0, 58.57263)
var _mpgm_base_csg_pos: Vector3 = Vector3(-0.046783, 11.0, -2.042786)
var _mpgm_base_vis_scale: Vector3 = Vector3.ONE
var _mpgm_base_cam_pos: Vector3 = Vector3(0.0, 44.82456, 54.40694)
var _mpgm_base_cam_fov: float = 38.0
var _mpgm_base_screen_pos: Vector3 = Vector3(0.0, 10.50565, -30.60594)
var _mpgm_base_lights: Array = []     # [OmniLight3D, base_pos, base_range]
var _mpgm_base_area_positions: Array = []
var _mpgm_base_countdown_time: int = -1

var _mpgm_zero_elims_this_round: int = 0
var _mpgm_pre_round_teams: int = 0
var _mpgm_total_teams: int = 0
var _mpgm_dead_teams: int = 0


func _mpgm_team_score_for_rank(team_rank: int, total_teams: int) -> int:
	var total_p: int = players.size()
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	if sb != null:
		return int(sb.call("team_score_0based", team_rank, total_teams, total_p))
	if total_teams <= 1:
		return 0
	var idx: int = clampi(team_rank, 0, total_teams - 1)
	if total_p > 4:
		var target_cap: int = (total_p - 1) if total_p <= 8 else 8
		if idx == 0:
			return 0
		if idx == total_teams - 1:
			return target_cap
		return clampi(roundi(float(idx) / float(total_teams - 1) * float(target_cap)), 1, maxi(1, target_cap - 1))
	if total_teams <= 4:
		return idx
	var cap: int = total_teams - 1 if total_teams <= 8 else 8
	return cap if idx == total_teams - 1 else mini(cap - 1, roundi(float(idx) / float(total_teams - 1) * float(cap)))


static func mpgm_target_area_count(total_players: int) -> int:
	if total_players <= 8:
		return 4
	if total_players <= 10:
		return 5
	if total_players <= 12:
		return 6
	if total_players <= 14:
		return 7
	return 8


static func mpgm_arena_scale(total_players: int) -> Dictionary:
	if total_players <= 4:
		return {"scale_x": 1.0, "scale_z": 1.0, "cam_pull": 1.0, "fov": 38.0, "half_extent": 6.0, "spawn_radius": 4.0, "extra_time": 0}
	if total_players <= 8:
		return {"scale_x": 1.12, "scale_z": 1.10, "cam_pull": 1.08, "fov": 39.0, "half_extent": 7.5, "spawn_radius": 2.9, "extra_time": 0}
	if total_players <= 12:
		return {"scale_x": 1.56, "scale_z": 1.28, "cam_pull": 1.34, "fov": 42.0, "half_extent": 10.0, "spawn_radius": 3.0, "extra_time": 5}
	return {"scale_x": 1.64, "scale_z": 1.40, "cam_pull": 1.46, "fov": 44.0, "half_extent": 11.5, "spawn_radius": 3.0, "extra_time": 8}


static func mpgm_compute_area_layout(area_count: int, scale_x: float, scale_z: float, base_4: Array = []) -> Array:
	var defaults := [
		Vector3(-16.0, 0.0, -16.0),
		Vector3(15.07599, 0.0, -16.0),
		Vector3(-16.03865, 0.0, 15.31225),
		Vector3(15.04905, 0.0, 15.31225),
	]
	var out: Array = []
	# Preserve indices 0..3 over the 4 baked corner floor bays on main floor_001.
	for i in 4:
		var bp: Vector3 = base_4[i] if i < base_4.size() else defaults[i]
		out.append(Vector3(bp.x * scale_x, bp.y, bp.z * scale_z))
	if area_count >= 5:
		var south_z: float = (base_4[2].z if base_4.size() >= 3 else defaults[2].z) * scale_z
		out.append(Vector3(0.0, 0.0, south_z))
	if area_count >= 6:
		var north_z: float = (base_4[0].z if base_4.size() >= 1 else defaults[0].z) * scale_z
		out.append(Vector3(0.0, 0.0, north_z))
	if area_count >= 7:
		var west_x: float = (base_4[0].x if base_4.size() >= 1 else defaults[0].x) * scale_x
		out.append(Vector3(west_x - 2.0, 0.0, -0.5))
	if area_count >= 8:
		var east_x: float = (base_4[1].x if base_4.size() >= 2 else defaults[1].x) * scale_x
		out.append(Vector3(east_x + 2.0, 0.0, -0.5))
	return out


static func mpgm_compute_round_crate_count(active_teams: int, active_p: int) -> int:
	var t := maxi(active_teams, 1)
	var p := maxi(active_p, 1)
	return clampi(t * 2 + int(ceili(float(p) * 0.45)), t + 2, 26)


static func mpgm_target_round_eliminations(pre_teams: int) -> int:
	if pre_teams >= 8:
		return 3
	if pre_teams >= 5:
		return 2
	return 1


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
	_capture_base_arena()
	_build_spawns()
	super._ready()


func _capture_base_arena() -> void:
	if _mpgm_captured_base:
		return
	_mpgm_captured_base = true
	_mpgm_base_countdown_time = countdown_time

	var csg := get_node_or_null("Placeholder/CSGBox3D main collider")
	if csg is CSGBox3D:
		_mpgm_base_csg_size = (csg as CSGBox3D).size
		_mpgm_base_csg_pos = (csg as CSGBox3D).position

	var vis := get_node_or_null("forklift certified visuals1") as Node3D
	if vis != null:
		_mpgm_base_vis_scale = vis.scale

	var cam := get_node_or_null("Placeholder/Camera3D") as Camera3D
	if cam != null:
		_mpgm_base_cam_pos = cam.position
		_mpgm_base_cam_fov = cam.fov

	var screen := get_node_or_null("MeshInstance3D") as Node3D
	if screen != null:
		_mpgm_base_screen_pos = screen.position

	_mpgm_base_lights.clear()
	for lname in ["OmniLight3D4", "OmniLight3D5", "OmniLight3D6", "OmniLight3D7"]:
		var light := get_node_or_null(lname) as OmniLight3D
		if light != null:
			_mpgm_base_lights.append([light, light.position, light.omni_range])

	_mpgm_base_area_positions.clear()
	if delivery_area_parent != null:
		var children := delivery_area_parent.get_children()
		for i in mini(4, children.size()):
			var a := children[i] as Node3D
			if a != null:
				_mpgm_base_area_positions.append(a.position)


func _mpgm_set_baked_corner_bays_hidden(hide_bays: bool) -> void:
	var vis := get_node_or_null("forklift certified visuals1") as Node3D
	if vis == null:
		return
	if _mpgm_floor_indicator_surfaces.is_empty():
		var targets: Array = []
		var main_floor := vis.find_child("main floor_001", true, false)
		if main_floor is MeshInstance3D:
			targets.append(main_floor)
		for child in vis.find_children("*", "MeshInstance3D", true, false):
			if child is MeshInstance3D and not targets.has(child):
				targets.append(child)
		for node in targets:
			var mi := node as MeshInstance3D
			if mi.mesh == null:
				continue
			for s_idx in mi.mesh.get_surface_count():
				var mat := mi.get_surface_override_material(s_idx)
				if mat == null:
					mat = mi.mesh.surface_get_material(s_idx)
				var hint := (mi.name + " " + (mat.resource_name if mat != null else "") + " " + (mat.resource_path if mat != null else "")).to_lower()
				if hint.contains("area indicator") or hint.contains("area_indicator"):
					_mpgm_floor_indicator_surfaces.append([mi, s_idx])

	if _mpgm_floor_mask_mat == null:
		_mpgm_floor_mask_mat = StandardMaterial3D.new()
		_mpgm_floor_mask_mat.albedo_color = Color(0.22, 0.24, 0.23)
		_mpgm_floor_mask_mat.roughness = 0.85
		_mpgm_floor_mask_mat.metallic = 0.20

	for entry in _mpgm_floor_indicator_surfaces:
		var mi: MeshInstance3D = entry[0] as MeshInstance3D
		var s_idx: int = int(entry[1])
		if is_instance_valid(mi):
			mi.set_surface_override_material(s_idx, _mpgm_floor_mask_mat if hide_bays else null)


func _ensure_arena_configured(total_players: int) -> void:
	_capture_base_arena()
	if _mpgm_arena_configured_for == total_players:
		return
	_mpgm_arena_configured_for = total_players

	var cfg := mpgm_arena_scale(total_players)
	var use_uniform: bool = total_players > 8
	_mpgm_set_baked_corner_bays_hidden(use_uniform)
	var scale_x: float = float(cfg["scale_x"])
	var scale_z: float = float(cfg["scale_z"])
	var cam_pull: float = float(cfg["cam_pull"])
	var cam_fov: float = float(cfg["fov"])
	var area_count: int = mpgm_target_area_count(total_players)

	var csg := get_node_or_null("Placeholder/CSGBox3D main collider")
	if csg is CSGBox3D:
		var box := csg as CSGBox3D
		box.size = Vector3(_mpgm_base_csg_size.x * scale_x, _mpgm_base_csg_size.y, _mpgm_base_csg_size.z * scale_z)
		box.position = Vector3(_mpgm_base_csg_pos.x * scale_x, _mpgm_base_csg_pos.y, _mpgm_base_csg_pos.z * scale_z)

	# Visual mesh root has rotation.y = -90 deg: local X maps to world Z, local Z maps to world X.
	var vis := get_node_or_null("forklift certified visuals1") as Node3D
	if vis != null:
		vis.scale = Vector3(_mpgm_base_vis_scale.x * scale_z, _mpgm_base_vis_scale.y, _mpgm_base_vis_scale.z * scale_x)

	var screen := get_node_or_null("MeshInstance3D") as Node3D
	if screen != null:
		screen.position = Vector3(_mpgm_base_screen_pos.x, _mpgm_base_screen_pos.y, _mpgm_base_screen_pos.z * scale_z)

	var cam := get_node_or_null("Placeholder/Camera3D") as Camera3D
	if cam != null:
		cam.position = _mpgm_base_cam_pos * cam_pull
		cam.fov = cam_fov

	var light_mult: float = maxf(scale_x, scale_z)
	for entry in _mpgm_base_lights:
		var l: OmniLight3D = entry[0] as OmniLight3D
		if is_instance_valid(l):
			var bp: Vector3 = entry[1] as Vector3
			l.position = Vector3(bp.x * scale_x, bp.y, bp.z * scale_z)
			l.omni_range = float(entry[2]) * light_mult

	if _mpgm_base_countdown_time > 0:
		countdown_time = _mpgm_base_countdown_time + int(cfg["extra_time"])

	if delivery_area_parent != null:
		var existing := delivery_area_parent.get_children()
		if not existing.is_empty():
			var tpl := existing[0]
			while delivery_area_parent.get_child_count() < area_count:
				var next_idx: int = delivery_area_parent.get_child_count() + 1
				var cloned := tpl.duplicate()
				cloned.name = "DropArea%d" % next_idx
				delivery_area_parent.add_child(cloned, true)
				if cloned.has_method("zz_mpgm_ensure_unique_material"):
					cloned.zz_mpgm_ensure_unique_material()

			var layout := mpgm_compute_area_layout(area_count, scale_x, scale_z, _mpgm_base_area_positions)
			var all_nodes := delivery_area_parent.get_children()
			for i in all_nodes.size():
				var da := all_nodes[i] as Node3D
				if da == null:
					continue
				if i < area_count:
					da.visible = true
					da.position = layout[i] as Vector3
					da.rotation_degrees = Vector3.ZERO
					if da.has_method("zz_mpgm_configure_area_visuals"):
						da.zz_mpgm_configure_area_visuals(use_uniform, _UNIFORM_AREA_W, _UNIFORM_AREA_D)
					if not delivery_areas.has(da):
						delivery_areas.append(da)
					if da.has_signal("crate_number_changed") and not da.crate_number_changed.is_connected(_on_crate_numbers_changed):
						da.crate_number_changed.connect(_on_crate_numbers_changed)
				else:
					da.visible = false
					delivery_areas.erase(da)

	_build_spawns()


@rpc("authority", "call_local", "reliable")
func zz_mpgm_configure_arena_rpc(total_players: int) -> void:
	_ensure_arena_configured(total_players)


func _build_spawns() -> void:
	_mpgm_spawns.clear()
	if delivery_area_parent == null:
		return
	var area_nodes := delivery_area_parent.get_children()
	for i in area_nodes.size():
		var area_node := area_nodes[i] as Node3D
		if area_node == null:
			continue
		var pos: Vector3 = area_node.position
		var yaw: float = 0.0
		var inward := Vector3.ZERO
		var perp := Vector3.ZERO
		if absf(pos.x) > absf(pos.z) + 1.0:
			# East / West perimeter DropAreas face horizontally toward arena center.
			if pos.x < 0.0:
				yaw = 90.0
				inward = Vector3(1.0, 0.0, 0.0)
			else:
				yaw = -90.0
				inward = Vector3(-1.0, 0.0, 0.0)
			perp = Vector3(0.0, 0.0, 1.0)
		else:
			# North / South perimeter DropAreas face along Z toward arena center.
			if pos.z <= 0.0:
				yaw = 0.0
				inward = Vector3(0.0, 0.0, 1.0)
			else:
				yaw = 180.0
				inward = Vector3(0.0, 0.0, -1.0)
			perp = Vector3(1.0, 0.0, 0.0)

		# Place teammates side-by-side clearing 3.0m x 6.0m forklift hull, then a staggered second row if needed.
		_mpgm_spawns.append([pos + perp * (-_MATE_LATERAL_HALF) + inward * 1.0, yaw])
		_mpgm_spawns.append([pos + perp * (_MATE_LATERAL_HALF) + inward * 1.0, yaw])
		_mpgm_spawns.append([pos + perp * (-_MATE_LATERAL_HALF) + inward * (1.0 + _MATE_ROW_STEP), yaw])
		_mpgm_spawns.append([pos + perp * (_MATE_LATERAL_HALF) + inward * (1.0 + _MATE_ROW_STEP), yaw])


func _apply_crate_scaling(total_players: int, active_teams: int, alive_players: int) -> void:
	if crate_manager == null:
		return
	var cfg := mpgm_arena_scale(total_players)
	crate_manager.set("mpgm_half_extent", float(cfg["half_extent"]))
	crate_manager.spawn_radius = float(cfg["spawn_radius"])
	if total_players <= 4:
		crate_manager.set("mpgm_override_crate_count", -1)
	else:
		crate_manager.set("mpgm_override_crate_count", mpgm_compute_round_crate_count(active_teams, alive_players))


func initialize(_round_number: int, _total_rounds: int, _scores: Dictionary = {}):
	var count: int = maxi(PlayerManager.player_presences.size(), 1)
	zz_mpgm_configure_arena_rpc.rpc(count)
	var area_count: int = mpgm_target_area_count(count)
	_mpgm_zero_elims_this_round = 0
	_mpgm_pre_round_teams = mini(area_count, count) if count > 4 else count
	_apply_crate_scaling(count, _mpgm_pre_round_teams, count)
	super(_round_number, _total_rounds, _scores)


func _mpgm_reset_active_indicators() -> void:
	for da in delivery_areas:
		if da.belongs_to_id <= check_id_threshold or _active_members_of_area(da).is_empty():
			continue
		da.set("mpgm_indicator_state", -1)
		_mpgm_set_indicator(da, false)


func start_new_round():
	_mpgm_zero_elims_this_round = 0
	_mpgm_pre_round_teams = _active_team_count()
	_refresh_score_mults()
	_mpgm_reset_active_indicators()
	var total_p: int = maxi(player_count, PlayerManager.player_presences.size())
	_apply_crate_scaling(total_p, _mpgm_pre_round_teams, maxi(active_players.size(), 1))
	super()


func spawn_players():
	_unlock_spawners(self)
	var count: int = PlayerManager.player_presences.size()
	_ensure_arena_configured(count)
	if count <= 4 and _mpgm_area_members.is_empty():
		_mpgm_area_members.clear()
		super()
		return

	var area_count: int = mpgm_target_area_count(count)
	var all_area_nodes: Array = delivery_area_parent.get_children()
	var area_nodes: Array = all_area_nodes.slice(0, mini(area_count, all_area_nodes.size()))
	player_count = count

	var shuffled_areas: Array[int] = []
	for i in area_nodes.size():
		shuffled_areas.append(i)
	shuffled_areas.shuffle()

	_mpgm_area_members.clear()
	for _i in area_nodes.size():
		_mpgm_area_members.append([])

	var seats: Array = []
	for pass_i in _MAX_TEAM_SIZE:
		for a in shuffled_areas:
			seats.append([a, pass_i])

	if _mpgm_spawns.is_empty():
		return
	var counter: int = 0
	for i in PlayerManager.player_presences.size():
		var network_id: int = PlayerManager.player_presences.keys()[i]
		var seat: Array = seats[counter % maxi(seats.size(), 1)]
		var area_i: int = int(seat[0])
		var mate_i: int = int(seat[1])
		var spawn_idx: int = area_i * _MAX_TEAM_SIZE + mate_i
		var row: Array = _mpgm_spawns[spawn_idx % _mpgm_spawns.size()]

		var player_character = player_scene.instantiate()
		players_node.add_child(player_character, true)
		player_character.set_player_presence.rpc(network_id)
		player_character.setup_rpc.rpc(
			row[0] as Vector3,
			Vector3(0.0, deg_to_rad(float(row[1])), 0.0),
			area_nodes[area_i].get_path()
		)
		if mate_i == 0:
			area_nodes[area_i].set_owner_rpc.rpc(network_id)
		elif area_nodes[area_i].has_method("zz_mpgm_add_owner_rpc"):
			area_nodes[area_i].zz_mpgm_add_owner_rpc.rpc(network_id)

		(_mpgm_area_members[area_i] as Array).append(network_id)
		player_character.died.connect(_on_player_died)
		players[network_id] = player_character
		active_players[network_id] = player_character
		player_scores[network_id] = 0
		counter += 1

	_mpgm_pre_round_teams = _active_team_count()
	_mpgm_total_teams = _mpgm_pre_round_teams
	_mpgm_dead_teams = 0
	_refresh_score_mults()
	_mpgm_reset_active_indicators()
	zz_mpgm_tune_engine_audio_rpc.rpc(count)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_tune_engine_audio_rpc(total_players: int) -> void:
	if total_players <= 4 or players_node == null:
		return
	var local_id: int = multiplayer.get_unique_id() if multiplayer != null and multiplayer.has_multiplayer_peer() else 1
	var extra_db: float = clampf(10.0 * log(float(total_players) / 4.0) / log(10.0) + 5.0, 5.0, 14.0)
	for ch in players_node.get_children():
		if not is_instance_valid(ch):
			continue
		var presence = ch.get("player_presence")
		var pid: int = int(presence.get("network_id")) if presence != null else -1
		var is_local: bool = (pid == local_id)
		var eng := ch.get_node_or_null("speaker_engine") as AudioStreamPlayer3D
		if eng != null:
			if not eng.has_meta(&"_mpgm_base_vol"):
				eng.set_meta(&"_mpgm_base_vol", eng.volume_db)
			var base_vol: float = float(eng.get_meta(&"_mpgm_base_vol"))
			if is_local:
				eng.volume_db = base_vol - 3.0
			else:
				eng.volume_db = base_vol - extra_db
				eng.max_db = -5.0
				eng.unit_size = 5.5
				eng.max_distance = 28.0


func _refresh_score_mults() -> void:
	_mpgm_area_mults.clear()
	var areas: Array = delivery_area_parent.get_children()
	var alive_counts: Array[int] = []
	var max_team: int = 1
	for i in mini(_mpgm_area_members.size(), areas.size()):
		var da = areas[i]
		var alive_in_area: int = 0
		if da.belongs_to_id > check_id_threshold:
			for pid in (_mpgm_area_members[i] as Array):
				if active_players.has(pid):
					alive_in_area += 1
		alive_counts.append(alive_in_area)
		max_team = maxi(max_team, alive_in_area)
	for i in alive_counts.size():
		var n: int = alive_counts[i]
		if n > 0:
			var mult: int = maxi(1, roundi(float(max_team) / float(n)))
			_mpgm_area_mults[areas[i]] = mult
			if areas[i].has_method("zz_mpgm_set_score_mult_rpc"):
				areas[i].zz_mpgm_set_score_mult_rpc.rpc(mult)


func _members_of_area(area) -> Array:
	var idx: int = -1
	if delivery_area_parent != null:
		idx = delivery_area_parent.get_children().find(area)
	if idx < 0:
		idx = delivery_areas.find(area)
	if idx >= 0 and idx < _mpgm_area_members.size():
		var members: Array = _mpgm_area_members[idx]
		if not members.is_empty():
			return members
	if area.belongs_to_id > check_id_threshold:
		return [area.belongs_to_id]
	return []


func _active_members_of_area(area) -> Array:
	var out: Array = []
	for pid in _members_of_area(area):
		if active_players.has(pid):
			out.append(pid)
	return out


func _area_has_member(area, pid: int) -> bool:
	return _members_of_area(area).has(pid)


func _area_score(area) -> int:
	var mult: int = int(_mpgm_area_mults.get(area, 1))
	return area.crates_in_area.size() * mult


func _active_team_count() -> int:
	if _mpgm_area_members.is_empty():
		return active_players.size()
	var n: int = 0
	for members in _mpgm_area_members:
		for pid in members:
			if active_players.has(pid):
				n += 1
				break
	return n


func _light_team(area, on: bool) -> void:
	for pid in _members_of_area(area):
		if active_players.has(pid) and is_instance_valid(active_players[pid]):
			active_players[pid].set_indicator_light_rpc.rpc(on)


func _mpgm_set_indicator(da, winning: bool) -> void:
	var want: int = 1 if winning else 0
	var cur = da.get("mpgm_indicator_state")
	if cur != null and int(cur) == want:
		return
	da.set("mpgm_indicator_state", want)
	da.set_indicator_light_rpc.rpc(winning)
	_light_team(da, winning)


func check_game_end(from_disconnect: bool = false):
	if _mpgm_area_members.is_empty():
		super(from_disconnect)
		return
	if _active_team_count() > 1:
		if from_disconnect:
			return
		start_new_round()
		return
	var win_team_rank: int = maxi(0, _mpgm_total_teams - 1)
	var win_score: int = _mpgm_team_score_for_rank(win_team_rank, maxi(1, _mpgm_total_teams))
	for network_id in active_players.keys():
		player_scores[network_id] = win_score
	set_meta(&"mpgm_scores_balanced", true)
	player_scores_finalized.emit(player_scores)
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(2.0).timeout
	if not is_inside_tree():
		return
	set_minigame_sfx_linear_volume_rpc.rpc(0.0)
	state_machine.transition_to_rpc.rpc(&"Finished")


func remove_zero_scoring_players():
	if _mpgm_area_members.is_empty():
		super()
		return
	_mpgm_zero_elims_this_round = 0
	var active_areas: Array = []
	var zero_areas: Array = []
	for da in delivery_areas:
		if da.belongs_to_id <= check_id_threshold:
			continue
		if _active_members_of_area(da).is_empty():
			continue
		active_areas.append(da)
		if da.crates_in_area.size() == 0:
			zero_areas.append(da)

	# Never wipe all remaining teams if everyone finished the round with zero crates.
	if zero_areas.is_empty() or zero_areas.size() >= active_areas.size():
		return

	var team_score: int = _mpgm_team_score_for_rank(_mpgm_dead_teams, maxi(1, _mpgm_total_teams))
	var zero_ids: Array[int] = []
	for da in zero_areas:
		for pid in _active_members_of_area(da):
			if not zero_ids.has(pid):
				zero_ids.append(pid)
	for nid in zero_ids:
		remove_active_player_rpc.rpc(nid)
		player_scores[nid] = team_score
	_mpgm_dead_teams += zero_areas.size()
	for nid in zero_ids:
		if not dead_players.has(nid):
			dead_players.append(nid)
	for da in zero_areas:
		da.set_owner_rpc.rpc(set_inactive_area_to)
	_mpgm_zero_elims_this_round = zero_areas.size()


func calculate_results():
	if _mpgm_area_members.is_empty():
		super()
		return
	if _active_team_count() <= 1:
		return

	var active_areas: Array = []
	for da in delivery_areas:
		if da.belongs_to_id <= check_id_threshold:
			continue
		if _active_members_of_area(da).is_empty():
			continue
		active_areas.append(da)
	if active_areas.size() <= 1:
		return

	var pre_teams: int = maxi(_mpgm_pre_round_teams, active_areas.size() + _mpgm_zero_elims_this_round)
	var target_elims: int = mpgm_target_round_eliminations(pre_teams)
	var remaining_quota: int = target_elims - _mpgm_zero_elims_this_round
	if remaining_quota <= 0:
		return

	var areas_by_score: Dictionary = {}
	for da in active_areas:
		var score: int = _area_score(da)
		if not areas_by_score.has(score):
			areas_by_score[score] = []
		(areas_by_score[score] as Array).append(da)

	var score_keys: Array = areas_by_score.keys()
	score_keys.sort()
	var highest_score: int = int(score_keys[score_keys.size() - 1])
	var lowest_score: int = int(score_keys[0])
	if lowest_score == highest_score:
		return

	var remaining_active_areas: int = active_areas.size()
	for s in score_keys:
		var score: int = int(s)
		if score >= highest_score or remaining_quota <= 0:
			break
		var tier_areas: Array = areas_by_score[score] as Array
		if remaining_active_areas - tier_areas.size() < 1:
			break
		var tier_pids: Array[int] = []
		for da in tier_areas:
			for pid in _active_members_of_area(da):
				if not tier_pids.has(pid):
					tier_pids.append(pid)
		var tier_score: int = _mpgm_team_score_for_rank(_mpgm_dead_teams, maxi(1, _mpgm_total_teams))
		for pid in tier_pids:
			remove_active_player_rpc.rpc(pid)
			player_scores[pid] = tier_score
		_mpgm_dead_teams += tier_areas.size()
		for pid in tier_pids:
			if not dead_players.has(pid):
				dead_players.append(pid)
		for da in tier_areas:
			da.set_owner_rpc.rpc(set_inactive_area_to)
		remaining_active_areas -= tier_areas.size()
		remaining_quota -= tier_areas.size()


@rpc("authority", "call_local", "reliable")
func disconnect_player_rpc(_network_id: int):
	if _mpgm_area_members.is_empty():
		super(_network_id)
		return
	if active_players.has(_network_id):
		if is_instance_valid(active_players[_network_id]):
			active_players[_network_id].queue_free()
		active_players.erase(_network_id)
	var areas: Array = delivery_area_parent.get_children() if delivery_area_parent != null else delivery_areas
	for i in _mpgm_area_members.size():
		var members: Array = _mpgm_area_members[i]
		if not members.has(_network_id):
			continue
		members.erase(_network_id)
		var remaining_active: Array = []
		for m in members:
			if active_players.has(m):
				remaining_active.append(m)
		if remaining_active.is_empty() and i < areas.size():
			areas[i].set_owner_rpc.rpc(set_inactive_area_to)
		elif i < areas.size() and areas[i].belongs_to_id == _network_id:
			areas[i].set_owner_rpc.rpc(int(remaining_active[0]))
	_refresh_score_mults()
	player_scores.erase(_network_id)
	if not dead_players.has(_network_id):
		dead_players.append(_network_id)


func _on_crate_numbers_changed():
	if _mpgm_area_members.is_empty():
		super()
		return
	var active_areas: Array = []
	var scores: Array[int] = []
	var highest: int = 0
	for da in delivery_areas:
		if da.belongs_to_id <= check_id_threshold or _active_members_of_area(da).is_empty():
			continue
		if da.crates_in_area.size() >= ach_crate_number:
			for pid in _active_members_of_area(da):
				if active_players.has(pid) and is_instance_valid(active_players[pid]):
					active_players[pid].trigger_achievement_rpc.rpc()
		active_areas.append(da)
		var sc: int = _area_score(da)
		scores.append(sc)
		highest = maxi(highest, sc)

	if highest <= 0 or active_areas.is_empty():
		for da in active_areas:
			_mpgm_set_indicator(da, false)
		return

	var elim_k: int = mpgm_target_round_eliminations(active_areas.size())
	var pass_slots: int = maxi(1, active_areas.size() - elim_k)
	scores.sort()
	scores.reverse()
	var cutoff: int = scores[mini(pass_slots - 1, scores.size() - 1)]

	for da in active_areas:
		var sc: int = _area_score(da)
		_mpgm_set_indicator(da, sc > 0 and sc >= cutoff)


@rpc("authority", "call_local", "reliable")
func spawn_blood_rpc(_at_pos: Vector3):
	var decal: Node3D = null
	if blood_decals_environment_parent != null and blood_decals_environment_parent.get_child_count() > 0:
		decal = blood_decals_environment_parent.get_child(0) as Node3D
		decal.get_parent().remove_child(decal)
		add_child(decal)
		_mpgm_blood_pool.append(decal)
	elif not _mpgm_blood_pool.is_empty():
		decal = _mpgm_blood_pool.pop_front() as Node3D
		if not is_instance_valid(decal):
			return
		_mpgm_blood_pool.append(decal)
	else:
		return
	decal.global_position = _at_pos
	decal.global_rotation = Vector3(decal.global_rotation.x, randf_range(0, 360), decal.global_rotation.z)
