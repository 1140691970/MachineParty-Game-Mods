extends "res://minigames/manufacture_gun/scripts/manufacture_gun.gd"

## 4-12P compatibility override for ManufactureGun (枪械工厂).
## - <= 8P: Preserves Overtime MP8_LAYOUT_RING desks at 100% original scale (1.0).
## - 9-12P: Shrinks workstations/empty desks cleanly (0.80 for 9-12P, 0.72 for 13-12P)
##   and uses non-overlapping wall/lane slots clear of desk center, desk left, desk trolley,
##   desk window, recipe board, and pallets.

var mpgm_owns_spawns: bool = true

# First 4 slots (indices 0..3) are the proven 5-8P ring; slots 4..11 add 9-12P clean bays.
const _EXTRA_STATIONS: Array = [
	[Vector3(-3.50, 0.0, -10.50), 90.0],   # 4 (5-8P) South wall west
	[Vector3(-4.00, 0.0, 10.10), 270.0],   # 5 (5-8P) North wall west
	[Vector3(7.03, 0.0, -11.00), 90.0],    # 6 (5-8P) South wall east
	[Vector3(11.50, 0.0, 2.50), 0.0],      # 7 (5-8P) East wall
	[Vector3(6.80, 0.0, 10.50), 270.0],    # 8 (9-16P) North-East wall
	[Vector3(3.85, 0.0, -10.00), 90.0],    # 9 (9-16P) South-Center-East
	[Vector3(-0.30, 0.0, 10.20), 270.0],   # 10 (9-16P) North-Center-West
	[Vector3(8.10, 0.0, -2.60), 0.0],      # 11 (9-16P) Inner-East South
	[Vector3(8.10, 0.0, 2.80), 0.0],       # 12 (9-16P) Inner-East North
	[Vector3(-4.40, 0.0, -3.20), 0.0],     # 13 (9-16P) Inner-West South
	[Vector3(-4.40, 0.0, 3.20), 0.0],      # 14 (9-16P) Inner-West North
	[Vector3(6.80, 0.0, -6.50), 90.0],     # 15 (9-16P) Mid-South-East
]

const _GUN_POWER_BY_COUNT: Dictionary = {
	5: 0.90,
	6: 0.85,
	7: 0.80,
	8: 0.72,
	9: 0.68,
	10: 0.64,
	11: 0.60,
	12: 0.56,
}

var _mpgm_items_scaled: bool = false
var _mpgm_spawns_expanded: bool = false
var _mpgm_workstations_expanded: bool = false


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


static func _desk_scale_for(want: int) -> float:
	if want <= 8:
		return 1.0
	if want <= 12:
		return 0.80
	return 0.72


static func _unlock_spawners(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MultiplayerSpawner:
		var sp: MultiplayerSpawner = node as MultiplayerSpawner
		if sp.spawn_limit > 0:
			sp.spawn_limit = 0
	for ch in node.get_children():
		_unlock_spawners(ch)


func _is_real_peer(nid: int) -> bool:
	if nid >= 2147480000:
		return false
	if Engine.has_meta(&"mpgm_bots"):
		var bm = Engine.get_meta(&"mpgm_bots")
		if bm is Dictionary:
			var bots_dict = (bm as Dictionary).get("bots", null)
			if bots_dict is Dictionary and (bots_dict as Dictionary).has(nid):
				return false
	if nid == 1:
		return true
	if multiplayer != null and multiplayer.has_multiplayer_peer():
		return Array(multiplayer.get_peers()).has(nid)
	return false


func _ready() -> void:
	var want: int = _target_count()
	_unlock_spawners(self)
	if want > 4:
		_expand_workstations(want)
		_expand_spawns(want)
	super._ready()


func _expand_spawns(want: int) -> void:
	var sp := get_node_or_null("SpawnPositions") as Node3D
	if sp == null or sp.get_child_count() >= want:
		_mpgm_spawns_expanded = true
		return
	var orig: Array[Node3D] = []
	for c in sp.get_children():
		if c is Node3D:
			orig.append(c as Node3D)
	if orig.is_empty():
		return

	var center := Vector3(1.5, 0.0, 0.0)
	var proto: Node3D = orig[0]
	var existing: Array[Vector3] = []
	for o in orig:
		existing.append(o.global_position)

	# Build spawn slots facing inward from each extra workstation, plus open aisle candidates.
	var candidates: Array[Vector3] = []
	for entry in _EXTRA_STATIONS:
		var st_pos: Vector3 = entry[0] as Vector3
		var yaw_deg: float = float(entry[1])
		# Desk faces along local -X or +Z depending on orientation; offset slightly toward arena center.
		var inward: Vector3 = st_pos.move_toward(center, 1.95)
		inward.y = proto.global_position.y
		candidates.append(inward)
	for ix in [-5.8, -2.5, 5.6]:
		for iz in [-7.5, -4.5, 0.0, 4.5, 7.5]:
			candidates.append(Vector3(ix, proto.global_position.y, iz))

	while sp.get_child_count() < want:
		var best_pos: Vector3 = Vector3(5.6, proto.global_position.y, 0.0)
		var best_dist: float = -1.0
		for cand in candidates:
			# Avoid spawning inside desk center [-1.1..3.9, -5.4..5.4].
			if cand.x >= -1.5 and cand.x <= 4.3 and cand.z >= -5.8 and cand.z <= 5.8:
				continue
			var min_d: float = INF
			for ex in existing:
				min_d = minf(min_d, Vector2(cand.x - ex.x, cand.z - ex.z).length())
			if min_d > best_dist:
				best_dist = min_d
				best_pos = cand
		existing.append(best_pos)
		var dup: Marker3D = Marker3D.new()
		dup.name = "MPGMSpawn%d" % sp.get_child_count()
		sp.add_child(dup)
		dup.global_position = best_pos
		var look_dir: Vector3 = center - best_pos
		if Vector2(look_dir.x, look_dir.z).length() > 0.05:
			dup.rotation = Vector3(0.0, atan2(-look_dir.x, -look_dir.z), 0.0)
	_mpgm_spawns_expanded = true


func _expand_workstations(want: int) -> void:
	if _mpgm_workstations_expanded:
		return
	var ws := get_node_or_null("WorkstationSpawns") as Node3D
	if ws == null:
		return
	var originals: Array[Node3D] = []
	for c in ws.get_children():
		if c is Node3D:
			originals.append(c as Node3D)
	if originals.is_empty():
		return

	var desk_scale: float = _desk_scale_for(want)
	var desks := get_node_or_null("empty_desks") as Node3D
	var src: Node3D = originals[0]
	var src_desk := _nearest_child(desks, src.global_position) if desks != null else null
	var src_box := _find_nearest_box(src.global_position)
	var pm := find_child("PlayerMarker", true, false)
	var boxes_arr: Array = []
	if pm != null and pm.get("bounds_workspaces") is Array:
		boxes_arr = (pm.get("bounds_workspaces") as Array).duplicate()

	if want > 8:
		for ed in empty_desk_array:
			if ed is Node3D:
				(ed as Node3D).scale = Vector3.ONE * desk_scale
		for bx in boxes_arr:
			if bx is Node3D:
				(bx as Node3D).scale = Vector3.ONE * desk_scale

	if originals.size() < want:
		for i in range(_EXTRA_STATIONS.size()):
			if ws.get_child_count() >= want:
				break
			var entry: Array = _EXTRA_STATIONS[i] as Array
			var target: Vector3 = entry[0] as Vector3
			var yaw: float = float(entry[1])

			var dup := src.duplicate() as Node3D
			dup.name = "MPGMWorkstation%d" % i
			ws.add_child(dup)
			dup.global_position = Vector3(target.x, src.global_position.y, target.z)
			dup.rotation_degrees = Vector3(0.0, yaw, 0.0)

			if src_desk != null:
				var desk_dup := _clone_to(src_desk, target, yaw, "MPGM%d" % i)
				if desk_dup != null:
					desk_dup.scale = Vector3.ONE * desk_scale
					empty_desk_array.append(desk_dup)

			if src_box != null:
				var box_dup := _clone_to(src_box, target, yaw, "MPGM%d" % i)
				if box_dup != null:
					box_dup.scale = Vector3.ONE * desk_scale
					boxes_arr.append(box_dup)

		if pm != null and not boxes_arr.is_empty():
			pm.set("bounds_workspaces", boxes_arr)
	_mpgm_workstations_expanded = true


func _clone_to(src: Node3D, target: Vector3, yaw: float, tag: String) -> Node3D:
	if src == null or src.get_parent() == null:
		return null
	var dup := src.duplicate() as Node3D
	if dup == null:
		return null
	dup.name = "%s_%s" % [String(src.name), tag]
	src.get_parent().add_child(dup)
	dup.global_position = Vector3(target.x, src.global_position.y, target.z)
	dup.rotation_degrees = Vector3(0.0, yaw, 0.0)
	return dup


func _nearest_child(parent: Node, pos: Vector3) -> Node3D:
	if parent == null:
		return null
	var best: Node3D = null
	var best_d: float = INF
	for c in parent.get_children():
		if c is Node3D:
			var n3 := c as Node3D
			var d := Vector2(n3.global_position.x - pos.x, n3.global_position.z - pos.z).length()
			if d < best_d:
				best_d = d
				best = n3
	return best


func _find_nearest_box(pos: Vector3) -> MeshInstance3D:
	var pm := find_child("PlayerMarker", true, false)
	if pm == null:
		return null
	var best: MeshInstance3D = null
	var best_d: float = INF
	for c in pm.get_children():
		if c is MeshInstance3D and String(c.name).begins_with("bound box workspace indicator"):
			var mi := c as MeshInstance3D
			var d := Vector2(mi.global_position.x - pos.x, mi.global_position.z - pos.z).length()
			if d < best_d:
				best_d = d
				best = mi
	return best


func spawn_players():
	var want: int = _target_count()
	_unlock_spawners(self)
	if want > 4:
		_expand_workstations(want)
		_expand_spawns(want)
	super()
	if want > 4:
		var power: float = float(_GUN_POWER_BY_COUNT.get(want, 0.56))
		for p in active_players.values():
			if is_instance_valid(p) and p.has_method("mpgm_set_gun_power_rpc"):
				p.mpgm_set_gun_power_rpc.rpc(power)


func spawn_workstations():
	var want: int = _target_count()
	var desk_scale: float = _desk_scale_for(want)
	_unlock_spawners(self)
	if want > 4:
		_expand_workstations(want)

	var ws := get_node_or_null("WorkstationSpawns") as Node3D
	if ws == null:
		super()
		return

	var spawn_positions: Array[Vector3] = []
	var spawn_rotations: Array[Vector3] = []
	for c in ws.get_children():
		if c is Node3D:
			var c3 := c as Node3D
			spawn_positions.append(c3.global_position)
			spawn_rotations.append(c3.rotation_degrees)

	if spawn_positions.is_empty():
		return

	var counter: int = 0
	for player in active_players.values():
		var player_presence: PlayerPresence = player.player_presence
		if player_presence == null:
			continue
		var slot_idx: int = mini(counter, spawn_positions.size() - 1)
		var workstation_instance = workstation_scene.instantiate()
		workstations_node_parent.add_child(workstation_instance, true)

		workstation_instance.set_manager_from_path_rpc.rpc(self.get_path())
		workstation_instance.set_player_presence.rpc(player_presence.network_id)
		workstation_instance.teleport_rpc.rpc(spawn_positions[slot_idx])
		workstation_instance.teleport_rpc_with_rot.rpc(spawn_positions[slot_idx], spawn_rotations[slot_idx])
		if desk_scale < 0.99:
			zz_mpgm_scale_workstation_rpc.rpc(workstation_instance.get_path(), desk_scale)
		workstation_instance.item_assembled.connect(_on_item_assembled)

		remove_empty_workstation_rpc.rpc(counter)
		workstations.append(workstation_instance)

		if GameManager.local_game or not _is_real_peer(int(player_presence.network_id)):
			local_setup_workstation(player_presence.network_id)
		else:
			spawned_workstation_rpc.rpc_id(player_presence.network_id)

		counter += 1


@rpc("authority", "call_local", "reliable")
func zz_mpgm_scale_workstation_rpc(ws_path: NodePath, scale_val: float) -> void:
	var nd := get_node_or_null(ws_path) as Node3D
	if nd != null and is_instance_valid(nd):
		nd.scale = Vector3.ONE * scale_val


func spawn_items():
	_unlock_spawners(self)
	var want: int = maxi(PlayerManager.player_presences.size(), 4)
	if not _mpgm_items_scaled and want > 4:
		_mpgm_items_scaled = true
		var item_spawns := get_node_or_null("ItemSpawner/ItemSpawns") as Node3D
		if item_spawns != null:
			var base_nodes: Array[Node3D] = []
			for c in item_spawns.get_children():
				if c is Node3D:
					base_nodes.append(c as Node3D)
			var mult: int = ceili(float(want) / 4.0) - 1
			for rep in range(mult):
				var off := Vector3(0.45 * float((rep + 1) % 3), 0.25 * float(rep + 1), -0.45 * float(rep / 2))
				for bn in base_nodes:
					var dup := bn.duplicate() as Node3D
					dup.name = "%s_M%d" % [String(bn.name), rep]
					item_spawns.add_child(dup)
					dup.position = bn.position + off
	super()


@rpc("any_peer", "call_local", "reliable")
func remove_empty_workstation_rpc(index: int):
	if index < 0 or index >= empty_desk_array.size():
		return
	var desk: Node3D = empty_desk_array[index] as Node3D
	if desk != null and is_instance_valid(desk):
		desk.queue_free()
		empty_desk_array[index] = null


func _on_player_dead(network_id, killer_network_id):
	if not active_players.has(network_id):
		return
	if not player_scores.has(killer_network_id):
		player_scores[killer_network_id] = 0
	super(network_id, killer_network_id)


func player_disconnected(_network_id: int):
	if not active_players.has(_network_id):
		if player_characters.has(_network_id):
			player_characters.erase(_network_id)
		return
	super(_network_id)
