extends "res://minigames/junk_platform/scripts/junk_platform.gd"

## 4-12P compatibility override for JunkPlatform (残骸平台), coordinating with mpgm-bots,
## override_junk_handler.gd, and override_junk_compactor.gd.
## Fixes:
## 1. Uses actual PlayerManager.player_presences.size() so <=4P/<=8P games keep their intended layout.
## 2. Scales junk_handler.max_junk (want * 12) & platform_radius so 9-12P platforms reliably fill & collapse.
## 3. Hides foreground compactor cylinders facing the camera (layers = 0) so camera view is never blocked.
## 4. Adds server void-fall watchdog (y < -6.0) so fallen players cannot hang the round.
## 5. Rotates each player's camera_base to rad_to_deg(atan2(spawn.x, spawn.z)) (without rotating
##    visuals_base or flipping platform visuals/colliders) so every player sees themselves at
##    bottom-center with matching WASD movement direction and clear camera framing across 2-12P.

var mpgm_owns_spawns: bool = true

var _mpgm_expanded: bool = false
var _mpgm_groups: Array = []
var _mpgm_radius: float = 22.5
var _mpgm_compactors: Array[Node3D] = []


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
	_expand_platforms()
	super._ready()


func _collect_vanilla_compactors() -> void:
	if not platforms.is_empty() and platforms[0] is Node3D:
		var p0 := (platforms[0] as Node3D).global_position
		var r0 := Vector2(p0.x, p0.z).length()
		_mpgm_radius = r0 if r0 > 1.0 else 18.385
	else:
		_mpgm_radius = 18.385
	_mpgm_compactors.clear()
	var comp_parent := get_node_or_null("junk platform compactors")
	if comp_parent != null:
		for ch in comp_parent.get_children():
			if ch is Node3D:
				_mpgm_compactors.append(ch as Node3D)


func _expand_platforms() -> void:
	if _mpgm_expanded:
		return
	var want: int = _target_count()
	var n: int = platforms.size()
	if n == 0 or want <= 4 or n >= want:
		_collect_vanilla_compactors()
		_mpgm_expanded = true
		return
	_mpgm_expanded = true

	var groups: Array = []
	for p in platforms:
		groups.append({"platform": p, "nodes": [], "pos": p.global_position})

	for parent_path in [
		"visuals base/junk platform visuals2",
		"visuals base/damage indicators",
		"junk platform compactors",
	]:
		var parent := get_node_or_null(parent_path)
		if parent != null:
			for ch in parent.get_children():
				if ch is Node3D:
					_assign_to_nearest(groups, ch as Node3D)

	for ch in get_children():
		if ch is Node3D and String(ch.name).begins_with("speaker_indicator alarm"):
			_assign_to_nearest(groups, ch as Node3D)

	var all_groups: Array = groups.duplicate()
	for i in range(n, want):
		var src: Dictionary = groups[i % n]
		var clone := {"nodes": [], "pos": src["pos"]}
		var dup_platform: Node3D = src["platform"].duplicate() as Node3D
		dup_platform.name = "MPGMPlatform%d" % (i + 1)
		src["platform"].get_parent().add_child(dup_platform)
		dup_platform.global_position = src["platform"].global_position
		clone["platform"] = dup_platform
		platforms.append(dup_platform)

		for node in src["nodes"]:
			var dup_node := node.duplicate() as Node3D
			dup_node.name = "MPGM_%d_%s" % [i + 1, String(node.name)]
			node.get_parent().add_child(dup_node)
			dup_node.transform = node.transform
			clone["nodes"].append(dup_node)
		all_groups.append(clone)

	var radius: float = 22.5
	var plat_scale: float = 1.0
	if want > 8:
		radius = 22.5 + float(want - 8) * 1.40
		plat_scale = clampf(1.0 - float(want - 8) * 0.022, 0.80, 1.0)
	_mpgm_radius = radius

	var slots: Array[Vector3] = []
	for i in all_groups.size():
		var ang: float = deg_to_rad(45.0) + TAU * float(i) / float(all_groups.size())
		slots.append(Vector3(sin(ang) * radius, 0.0, cos(ang) * radius))

	_mpgm_compactors.clear()
	for i in all_groups.size():
		var g: Dictionary = all_groups[i]
		var slot: Vector3 = slots[i]
		var yaw: float = atan2(slot.x, slot.z) - atan2((g["pos"] as Vector3).x, (g["pos"] as Vector3).z)
		_move_group(g, slot, yaw, plat_scale)
		g["final_pos"] = slot
		var comp := _pick_node(g, "compactor")
		if comp != null:
			_mpgm_compactors.append(comp)
			comp.set("mpgm_crush_radius", 6.2 * plat_scale)

	_mpgm_groups = all_groups

	for i in all_groups.size():
		var partner: int = _opposite_index(slots, i)
		_wire_platform(all_groups[i], all_groups[partner])

	_rebuild_spawn_points(slots)
	_update_compactor_visibility_layers(0.0)

	if junk_handler != null:
		# Cap active synced RigidBody3D cubes at 72 (combined with faster idle recycling)
		# so 12P never floods physics or MultiplayerSynchronizer bandwidth.
		junk_handler.max_junk = clampi(want * 6, 36, 72)
		if "mpgm_stuck_recycle_time" in junk_handler and want > 8:
			junk_handler.mpgm_stuck_recycle_time = 12.0
		junk_handler.platform_radius = 5.0 * plat_scale

	var extra_r: float = maxf(0.0, radius - 18.385)
	if extra_r > 0.0 and camera != null and camera_base != null:
		var cam_default := camera_base.get_node_or_null("CameraDefault") as Node3D
		if cam_default != null:
			cam_default.position += Vector3(0.0, 0.0, extra_r)
		else:
			var t: Transform3D = camera_base.global_transform.affine_inverse() * camera.global_transform
			t.origin += Vector3(0.0, 0.0, extra_r)
			camera.global_transform = camera_base.global_transform * t


func _update_compactor_visibility_layers(cam_yaw_deg: float) -> void:
	var th: float = deg_to_rad(cam_yaw_deg)
	var cam_side := Vector3(sin(th), 0.0, cos(th))
	for comp in _mpgm_compactors:
		if comp == null or not is_instance_valid(comp):
			continue
		if comp is VisualInstance3D:
			var in_foreground: bool = comp.global_position.dot(cam_side) > (_mpgm_radius * 0.15)
			(comp as VisualInstance3D).layers = 0 if in_foreground else 1


@rpc("any_peer", "call_remote", "reliable")
func rotate_camera_rpc(angle_degrees: float):
	if camera_base != null:
		camera_base.rotation_degrees.y = angle_degrees
	_update_compactor_visibility_layers(angle_degrees)


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server():
		return
	for pid in active_players.keys().duplicate():
		var p = active_players.get(pid)
		if p != null and is_instance_valid(p) and bool(p.get("active")):
			var p3 := p as Node3D
			if p3 != null and p3.global_position.y < -6.0:
				p.kill_rpc.rpc()
				if active_players.has(pid):
					_on_player_died(pid)


func _assign_to_nearest(groups: Array, node: Node3D) -> void:
	var best: int = -1
	var best_d: float = 1e20
	var np: Vector3 = node.global_position
	for i in groups.size():
		var gp: Vector3 = groups[i]["pos"]
		var d: float = Vector2(np.x - gp.x, np.z - gp.z).length()
		if d < best_d:
			best_d = d
			best = i
	if best >= 0 and best_d < 12.0:
		groups[best]["nodes"].append(node)


func _move_group(g: Dictionary, target_pos: Vector3, yaw: float, plat_scale: float) -> void:
	var center: Vector3 = g["pos"]
	var rot := Transform3D(Basis(Vector3.UP, yaw), Vector3.ZERO)
	var xf_origin := Transform3D(Basis.IDENTITY, center)
	var p: Node3D = g["platform"]
	p.global_transform = Transform3D(Basis.IDENTITY, target_pos) * rot * xf_origin.affine_inverse() * p.global_transform
	if plat_scale < 0.99:
		p.scale *= plat_scale
	for n in g["nodes"]:
		var n3 := n as Node3D
		if n3 == null:
			continue
		var rel: Vector3 = n3.global_position - center
		var rotated: Vector3 = Basis(Vector3.UP, yaw) * rel
		n3.global_position = Vector3(target_pos.x + rotated.x, n3.global_position.y, target_pos.z + rotated.z)
		n3.global_rotation = Vector3(n3.global_rotation.x, n3.global_rotation.y + yaw, n3.global_rotation.z)
		if plat_scale < 0.99:
			n3.scale *= plat_scale


func _opposite_index(slots: Array[Vector3], i: int) -> int:
	var target := Vector2(-slots[i].x, -slots[i].z)
	var best: int = i
	var best_d: float = 1e20
	for j in slots.size():
		var d: float = Vector2(slots[j].x, slots[j].z).distance_to(target)
		if d < best_d:
			best_d = d
			best = j
	return best


func _wire_platform(own: Dictionary, partner: Dictionary) -> void:
	var p = own["platform"]
	var own_ind := _pick_node(own, "damage indicator")
	var own_vis := _pick_node(own, "platform main")
	var own_comp := _pick_node(own, "compactor")
	var own_alarm := _pick_node(own, "speaker_indicator alarm")

	var far_ind := _pick_node(partner, "damage indicator")
	var far_vis := _pick_node(partner, "platform main")
	var far_comp := _pick_node(partner, "compactor")
	var far_alarm := _pick_node(partner, "speaker_indicator alarm")

	if own_ind != null:
		p.damage_circle_parent = own_ind
	if far_ind != null:
		p.damage_circle_parent_flipped = far_ind
	var vis: Array[Node3D] = []
	if own_ind != null:
		vis.append(own_ind)
	if own_vis != null:
		vis.append(own_vis)
	p.platform_visuals = vis
	var vis_f: Array[Node3D] = []
	if far_ind != null:
		vis_f.append(far_ind)
	if far_vis != null:
		vis_f.append(far_vis)
	p.platform_visuals_flipped = vis_f
	if own_comp != null:
		p.compactor = own_comp
	if far_comp != null:
		p.compactor_flipped = far_comp
	if own_alarm != null:
		p.speaker_alarm = own_alarm
	if far_alarm != null:
		p.speaker_alarm_flipped = far_alarm
	p.assign_indicators()


func _pick_node(group: Dictionary, keyword: String) -> Node3D:
	for n in group["nodes"]:
		if String(n.name).contains(keyword):
			return n as Node3D
	return null


func _rebuild_spawn_points(slots: Array[Vector3]) -> void:
	if player_spawn_position_node == null:
		return
	var kids := player_spawn_position_node.get_children()
	if kids.is_empty():
		return
	var template := kids[0] as Node3D
	while player_spawn_position_node.get_child_count() < slots.size():
		var dup := template.duplicate() as Node3D
		dup.name = "MPGMSpawn%d" % player_spawn_position_node.get_child_count()
		player_spawn_position_node.add_child(dup)
	var all := player_spawn_position_node.get_children()
	for i in slots.size():
		if i < all.size() and all[i] is Node3D:
			(all[i] as Node3D).global_position = slots[i] + Vector3(0.0, template.global_position.y, 0.0)


func spawn_players():
	_unlock_spawners(self)
	_expand_platforms()
	if GameManager.local_game or not multiplayer.is_server():
		super()
		return

	var bot_mod = get_node_or_null("/root/ModLoader/mpgm-bots")
	var has_bots: bool = bot_mod != null and not bot_mod.bots.is_empty()
	var presences: Dictionary = PlayerManager.player_presences
	var roster: Array = bot_mod.seats_for_round(presences) if has_bots else presences.keys()
	var raw_spawn_count: int = player_spawn_position_node.get_child_count() if player_spawn_position_node != null else 0
	if raw_spawn_count <= 0:
		super()
		return
	var spawn_count: int = raw_spawn_count
	player_count = presences.size()
	for seat in roster.size():
		var id: int = int(roster[seat])
		if id < 0:
			continue
		var spawn_idx: int = seat % spawn_count
		var spawn: Vector3 = (player_spawn_position_node.get_child(spawn_idx) as Node3D).global_position
		if seat >= spawn_count:
			spawn += Vector3(0.45 * float(seat - spawn_count + 1), 0.0, 0.0)
		var rot: float = rad_to_deg(atan2(spawn.x, spawn.z))
		var actor: Node = player_scene.instantiate()
		players_node.add_child(actor, true)
		actor.network_id = id
		junk_handler.add_spawn_point(id, spawn + Vector3.UP * 20.0)
		actor.set_player_presence.rpc(id)
		actor.setup_rpc.rpc(spawn, rot)
		var is_bot: bool = has_bots and bot_mod.bots.has(id)
		if not is_bot:
			if id == multiplayer.get_unique_id():
				rotate_camera_rpc(rot)
			elif multiplayer.get_peers().has(id):
				rotate_camera_rpc.rpc_id(id, rot)
		actor.emit_died.connect(_on_player_died)
		actor.event_fallen.connect(_on_player_fallen)
		players[id] = actor
		active_players[id] = actor
		player_scores[id] = 0


func mpgm_override_final_scores(raw_scores: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in raw_scores.keys():
		out[k] = 0
	for k in player_scores.keys():
		if not out.has(k):
			out[k] = 0
	for i in range(dead_players.size()):
		out[dead_players[i]] = i
	for network_id in active_players.keys():
		out[network_id] = dead_players.size()
	player_scores.clear()
	for ok in out.keys():
		player_scores[int(ok)] = int(out[ok])
	return out
