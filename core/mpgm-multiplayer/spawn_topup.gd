extends RefCounted
## Generic spawn-container & spawn-array top-up helper for up to 12 players.
## Skips any minigame that sets `mpgm_owns_spawns = true` or `mp8_owns_spawns = true`.

const MIN_TARGET := 4
const MAX_TARGET := 12


static func target_count() -> int:
	var presences := 0
	if PlayerManager != null and PlayerManager.player_presences != null:
		presences = PlayerManager.player_presences.size()
	if presences > 0:
		return clampi(presences, MIN_TARGET, MAX_TARGET)
	var configured := MAX_TARGET
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary:
			configured = int(meta.get("max_players", MAX_TARGET))
	return clampi(configured, MIN_TARGET, MAX_TARGET)


static func unlock_spawners_now(root: Node) -> void:
	var want := target_count()
	if want > 4:
		_unlock_spawners(root, want)


static func ensure_minigame_spawns(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	var want := target_count()
	if want > 4:
		_unlock_spawners(root, want)
	if _bool_prop(root, "mpgm_owns_spawns") or _bool_prop(root, "mp8_owns_spawns"):
		return
	if _bool_prop(root, "_mpgm_spawns_topped_up"):
		return

	if want <= 4:
		return

	_ensure_spectate_spawns(root, want)

	var container := _find_spawn_container(root)
	if container != null:
		var added := top_up_container(container, want)
		if not added.is_empty():
			_append_to_spawn_array(root, added)
			if root.get("_mpgm_spawns_topped_up") != null:
				root.set("_mpgm_spawns_topped_up", true)
			else:
				root.set_meta(&"_mpgm_spawns_topped_up", true)
		return

	# Fallback: array-only export without a dedicated container
	var arr = root.get("player_spawn_positions")
	if arr is Array and arr.size() > 0 and arr.size() < want:
		var first = arr[0]
		if first is Node3D and is_instance_valid(first) and first.get_parent() != null:
			var parent_node: Node = first.get_parent()
			var existing := PackedVector3Array()
			for item in arr:
				if item is Node3D:
					existing.append((item as Node3D).position)
			var extra := _generate_extra_positions(existing, want - arr.size(), 1.35)
			for i in extra.size():
				var m := Marker3D.new()
				m.name = "MPGMSpawn%d" % (arr.size() + 1)
				parent_node.add_child(m)
				m.position = extra[i]
				arr.append(m)
			if root.get("_mpgm_spawns_topped_up") != null:
				root.set("_mpgm_spawns_topped_up", true)
			else:
				root.set_meta(&"_mpgm_spawns_topped_up", true)


static func _unlock_spawners(node: Node, want: int) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MultiplayerSpawner:
		var sp := node as MultiplayerSpawner
		if sp.spawn_limit > 0 and sp.spawn_limit < want:
			sp.spawn_limit = 0
	for ch in node.get_children():
		_unlock_spawners(ch, want)


static func _bool_prop(obj: Object, prop: String) -> bool:
	var val = obj.get(prop)
	if val is bool and val:
		return true
	if obj is Node and (obj as Node).has_meta(StringName(prop)):
		return bool((obj as Node).get_meta(StringName(prop)))
	return false


static func _ensure_spectate_spawns(root: Node, want: int) -> void:
	for sname in ["SpectatePositions", "spectatepositions"]:
		var sc := root.find_child(sname, true, false)
		if sc is Node3D and (sc as Node3D).get_child_count() > 0 and (sc as Node3D).get_child_count() < want:
			top_up_container(sc as Node3D, want, 1.10)
			return


static func _find_spawn_container(root: Node) -> Node3D:
	for prop in ["player_spawn_positions_node", "player_spawn_parent_node"]:
		var val = root.get(prop)
		if val is Node3D and is_instance_valid(val):
			return val as Node3D

	var direct_names := [
		"PlayerSpawnPositions",
		"playerspawnpositions",
		"SpawnPositions",
		"spawnpositions",
		"PlayerSpawns",
		"Spawns",
		"PlayerPositions",
		"playerpositions",
		"PlayerSpawn",
		"playerspawn",
		"PlayerSpawnParent",
		"playerspawnparent",
	]
	for n in direct_names:
		var c := root.find_child(n, true, false)
		if c is Node3D and (c as Node3D).get_child_count() > 0:
			return c as Node3D

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		for child in cur.get_children():
			if child is Node3D:
				var lname := String(child.name).to_lower()
				if (lname.contains("spawn") and not lname.contains("hunter")) and child.get_child_count() >= 2 and child.get_child_count() <= 8:
					if _has_spatial_children(child):
						return child as Node3D
			stack.append(child)
	return null


static func _has_spatial_children(container: Node) -> bool:
	var count := 0
	for ch in container.get_children():
		if ch is Node3D:
			count += 1
	return count >= 2


static func top_up_container(container: Node3D, want: int, min_spacing: float = 1.45) -> Array[Node3D]:
	var added: Array[Node3D] = []
	if container == null or not is_instance_valid(container):
		return added
	var existing_positions := PackedVector3Array()
	for ch in container.get_children():
		if ch is Node3D:
			existing_positions.append((ch as Node3D).position)
	if existing_positions.is_empty() or existing_positions.size() >= want:
		return added

	var extra := _generate_extra_positions(existing_positions, want - existing_positions.size(), min_spacing)
	for pos in extra:
		var marker := Marker3D.new()
		marker.name = "MPGMSpawn%d" % container.get_child_count()
		container.add_child(marker)
		marker.position = pos
		added.append(marker)
	return added


static func _generate_extra_positions(seed_points: PackedVector3Array, count: int, min_spacing: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	if seed_points.is_empty() or count <= 0:
		return result

	var all_pts := PackedVector3Array(seed_points)
	var centroid := Vector3.ZERO
	var max_r := 0.0
	for p in seed_points:
		centroid += p
	centroid /= float(seed_points.size())
	for p in seed_points:
		var flat := Vector2(p.x - centroid.x, p.z - centroid.z)
		max_r = maxf(max_r, flat.length())

	var base_radius := maxf(max_r, min_spacing * 1.15)
	var avg_y := centroid.y

	# Sample interior convex-hull points first (farthest-point insertion inside original spread)
	# so unknown future official minigame arenas never spawn players outside walls or floors,
	# then add outer ring fallback candidates only if tighter spacing cannot be met inside.
	var interior_candidates := PackedVector3Array()
	for i in seed_points.size():
		for j in range(i + 1, seed_points.size()):
			for step in range(1, 8):
				var t: float = float(step) / 8.0
				var pt := seed_points[i].lerp(seed_points[j], t)
				pt.y = avg_y
				interior_candidates.append(pt)
	if seed_points.size() >= 3:
		for i in seed_points.size():
			var pt_c := seed_points[i].lerp(centroid, 0.45)
			pt_c.y = avg_y
			interior_candidates.append(pt_c)

	var outer_candidates := PackedVector3Array()
	for ring_idx in 3:
		var ring_r := base_radius * (0.75 if ring_idx == 0 else (1.15 if ring_idx == 1 else 1.55))
		var steps := 12 + ring_idx * 8
		var angle_offset := float(ring_idx) * 0.35
		for s in steps:
			var ang := angle_offset + TAU * float(s) / float(steps)
			outer_candidates.append(Vector3(
				centroid.x + cos(ang) * ring_r,
				avg_y,
				centroid.z + sin(ang) * ring_r
			))

	for _k in count:
		var best_pt := centroid + Vector3(min_spacing * float(_k + 1), 0.0, 0.0)
		var best_score := -1.0
		var found_interior := false
		for cand in interior_candidates:
			var min_d := 1e9
			for p in all_pts:
				var d := Vector2(cand.x - p.x, cand.z - p.z).length()
				if d < min_d:
					min_d = d
			if min_d >= 0.75 and min_d > best_score:
				best_score = min_d
				best_pt = cand
				found_interior = true
		if not found_interior:
			var best_fallback_d: float = -1.0
			for cand in outer_candidates:
				var min_d := 1e9
				for p in all_pts:
					var d := Vector2(cand.x - p.x, cand.z - p.z).length()
					if d < min_d:
						min_d = d
				var center_dist := Vector2(cand.x - centroid.x, cand.z - centroid.z).length()
				var score := minf(min_d, min_spacing * 1.6) * 4.0 - center_dist * 0.25
				if min_d >= min_spacing * 0.85 and score > best_score:
					best_score = score
					best_pt = cand
				elif best_score < 0.0 and min_d > best_fallback_d:
					best_fallback_d = min_d
					best_pt = cand
		all_pts.append(best_pt)
		result.append(best_pt)
	return result


static func _append_to_spawn_array(root: Node, added: Array[Node3D]) -> void:
	var arr = root.get("player_spawn_positions")
	if arr is Array:
		for m in added:
			if not arr.has(m):
				arr.append(m)
