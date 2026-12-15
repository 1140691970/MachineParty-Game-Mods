extends "res://minigames/train_race/scripts/train_race.gd"

## 4-12P compatibility override for TrainRace (隧道险境).
## Fixes:
## 1. Runs _unlock_spawners + _setup_extra_nooks + _expand_spawns BEFORE super._ready() so
##    synchronous initialization sees all markers and all nooks.
## 2. Staggers >8P spawns both front/back (Z) and left/right inward (X = ±3.85 / ±2.35) so
##    players never spawn inside tunnel walls or overlap shoulders.
## 3. When >10 players participate, adds 2 extra safe shelter nooks (Nook 9 & Nook 10 at Z = 10.0)
##    cloned 1:1 from vanilla Nook 4 & Nook 8 (full-height doorway + alcove geometry in BOTH
##    StaticBody3D physics collider and `base walls bake` visuals), wired properly to NookHandler
##    occupancy tracking before entering the scene tree.

var mpgm_owns_spawns: bool = true

const _EXTRA_NOOK_Z: float = 10.0
const _OUTER_LANE_X: float = 3.85
const _INNER_LANE_X: float = 2.35

var _mpgm_spawns_done: bool = false
var _mpgm_nooks_done: bool = false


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
	_setup_extra_nooks()
	_expand_spawns()
	super._ready()


func _setup_extra_nooks() -> void:
	if _mpgm_nooks_done:
		return
	var want: int = _target_count()
	if want <= 10:
		_mpgm_nooks_done = true
		return

	var left_parent := get_node_or_null("Geometry/Interactive/Nooks/Left") as Node3D
	var right_parent := get_node_or_null("Geometry/Interactive/Nooks/Right") as Node3D
	if left_parent == null or right_parent == null or nook_handler == null:
		return
	var src_left := left_parent.get_child(left_parent.get_child_count() - 1) as Node3D if left_parent.get_child_count() > 0 else null
	var src_right := right_parent.get_child(right_parent.get_child_count() - 1) as Node3D if right_parent.get_child_count() > 0 else null
	if src_left == null or src_right == null:
		return

	_carve_tunnel_doorways()
	_carve_visual_wall_doorways()
	_push_back_bounds()

	var added_nooks: Array = []
	for spec in [
		[left_parent, src_left, "9"],
		[right_parent, src_right, "10"],
	]:
		var parent: Node3D = spec[0] as Node3D
		var src: Node3D = spec[1] as Node3D
		var node_name: String = str(spec[2])

		var dup := src.duplicate() as Node3D
		if dup == null:
			continue
		dup.name = node_name
		dup.transform = src.transform
		dup.position = Vector3(0.0, src.position.y, _EXTRA_NOOK_Z)
		# Set position BEFORE add_child so AnimatableBody3D & children initialize at z=10.0.
		parent.add_child(dup)
		added_nooks.append(dup)

	for n in added_nooks:
		if not nook_handler.nooks.has(n):
			nook_handler.nooks.append(n)
		# NookHandler._ready() already ran before TrainRace._ready(); wire occupancy signal manually.
		if n.has_signal(&"nook_occupied_updated") and nook_handler.has_method("_on_nook_occupancy_updated"):
			var cb := Callable(nook_handler, "_on_nook_occupancy_updated")
			if not n.nook_occupied_updated.is_connected(cb):
				n.nook_occupied_updated.connect(cb)

	_widen_camera_for_nooks()
	_mpgm_nooks_done = true


func _carve_tunnel_doorways() -> void:
	var col_shape := get_node_or_null("Geometry/StaticBody3D/CollisionShape3D") as CollisionShape3D
	if col_shape == null or not (col_shape.shape is ConcavePolygonShape3D):
		return
	var orig_shape := col_shape.shape as ConcavePolygonShape3D
	var dup_shape := orig_shape.duplicate() as ConcavePolygonShape3D
	if dup_shape == null:
		return
	var faces: PackedVector3Array = dup_shape.get_faces()
	if faces.size() < 3:
		return

	var col_xf: Transform3D = col_shape.global_transform
	var col_inv: Transform3D = col_xf.affine_inverse()
	var kept := PackedVector3Array()
	var cloned_nook_faces := PackedVector3Array()
	var z_shift := Vector3(0.0, 0.0, 4.0)

	var i: int = 0
	while i + 2 < faces.size():
		var pts: Array[Vector3] = [
			col_xf * faces[i],
			col_xf * faces[i + 1],
			col_xf * faces[i + 2],
		]
		var min_x: float = minf(pts[0].x, minf(pts[1].x, pts[2].x))
		var max_x: float = maxf(pts[0].x, maxf(pts[1].x, pts[2].x))
		var min_z: float = minf(pts[0].z, minf(pts[1].z, pts[2].z))
		var max_z: float = maxf(pts[0].z, maxf(pts[1].z, pts[2].z))

		# Clone vanilla Nook 4 (x <= -5.20, z in [4.95..7.05]) & Nook 8 (x >= 5.20, z in [4.95..7.05]) +4m to z=10.
		if (max_x <= -5.20 or min_x >= 5.20) and min_z >= 4.95 and max_z <= 7.05:
			for p in pts:
				cloned_nook_faces.append(col_inv * (p + z_shift))

		# Trim Wall9+ (flat tunnel walls at |x|=6.0, z in [9.0..19.0]) back to z=11.00 across all Y.
		if absf(max_x - min_x) < 0.08 and absf(absf(min_x) - 6.0) < 0.15 and min_z >= 8.95 and max_z > 11.0:
			for k in range(3):
				if pts[k].z < 9.05:
					pts[k].z = 11.00
				kept.append(col_inv * pts[k])
		else:
			kept.append(faces[i])
			kept.append(faces[i + 1])
			kept.append(faces[i + 2])
		i += 3

	kept.append_array(cloned_nook_faces)
	dup_shape.set_faces(kept)
	col_shape.shape = dup_shape


static var _mpgm_src_wall_mesh: ArrayMesh = null
static var _mpgm_carved_wall_cache: ArrayMesh = null


func _carve_visual_wall_doorways() -> void:
	var vis_wall := get_node_or_null("Geometry/train race visuals1/base walls bake") as MeshInstance3D
	if vis_wall == null or vis_wall.mesh == null:
		return
	var src_mesh: Mesh = vis_wall.mesh
	if not (src_mesh is ArrayMesh):
		return
	var arr_mesh := src_mesh as ArrayMesh
	if _mpgm_src_wall_mesh == arr_mesh and _mpgm_carved_wall_cache != null:
		vis_wall.mesh = _mpgm_carved_wall_cache
		return
	var new_mesh := ArrayMesh.new()
	var xf: Transform3D = vis_wall.global_transform
	var inv_xf: Transform3D = xf.affine_inverse()
	var z_shift := Vector3(0.0, 0.0, 4.0)

	for surf_idx in range(arr_mesh.get_surface_count()):
		var mat: Material = vis_wall.get_active_material(surf_idx)
		if mat == null:
			mat = arr_mesh.surface_get_material(surf_idx)
		var mdt := MeshDataTool.new()
		if mdt.create_from_surface(arr_mesh, surf_idx) != OK:
			var arrs: Array = arr_mesh.surface_get_arrays(surf_idx)
			new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrs)
			if mat != null:
				new_mesh.surface_set_material(new_mesh.get_surface_count() - 1, mat)
			continue

		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		if mat != null:
			st.set_material(mat)
		var cloned_tris: Array = []

		for f_i in range(mdt.get_face_count()):
			var vi: Array[int] = [
				mdt.get_face_vertex(f_i, 0),
				mdt.get_face_vertex(f_i, 1),
				mdt.get_face_vertex(f_i, 2),
			]
			var pts: Array[Vector3] = [
				xf * mdt.get_vertex(vi[0]),
				xf * mdt.get_vertex(vi[1]),
				xf * mdt.get_vertex(vi[2]),
			]
			var nrms: Array[Vector3] = [
				mdt.get_vertex_normal(vi[0]),
				mdt.get_vertex_normal(vi[1]),
				mdt.get_vertex_normal(vi[2]),
			]
			var uvs: Array[Vector2] = [
				mdt.get_vertex_uv(vi[0]),
				mdt.get_vertex_uv(vi[1]),
				mdt.get_vertex_uv(vi[2]),
			]
			var uv2s: Array[Vector2] = [
				mdt.get_vertex_uv2(vi[0]),
				mdt.get_vertex_uv2(vi[1]),
				mdt.get_vertex_uv2(vi[2]),
			]

			var min_x: float = minf(pts[0].x, minf(pts[1].x, pts[2].x))
			var max_x: float = maxf(pts[0].x, maxf(pts[1].x, pts[2].x))
			var min_z: float = minf(pts[0].z, minf(pts[1].z, pts[2].z))
			var max_z: float = maxf(pts[0].z, maxf(pts[1].z, pts[2].z))

			# Clone vanilla Nook 4 & Nook 8 visual alcove + trim + frame triangles (+4m to z=10).
			if surf_idx == 0 and (max_x <= -5.20 or min_x >= 5.20) and min_z >= 4.75 and max_z <= 7.25:
				cloned_tris.append([
					[inv_xf * (pts[0] + z_shift), nrms[0], uvs[0], uv2s[0]],
					[inv_xf * (pts[1] + z_shift), nrms[1], uvs[1], uv2s[1]],
					[inv_xf * (pts[2] + z_shift), nrms[2], uvs[2], uv2s[2]],
				])

			var is_flat_wall: bool = surf_idx == 0 and absf(max_x - min_x) < 0.08 and absf(absf(min_x) - 6.0) < 0.15
			if is_flat_wall and min_z >= 7.10 and max_z <= 9.05:
				# Trim Pillar7..9 back edge (z > 8.95) to 8.768 so cloned Nook 9/10 front trim sits flush.
				_trim_wall_tri_z(pts, uvs, uv2s, 8.95, true, 8.768, 8.50)
			elif is_flat_wall and min_z >= 8.95 and max_z > 11.50:
				# Trim Wall9+ front edge (z < 9.05) to 11.232 to open the full-height doorway.
				_trim_wall_tri_z(pts, uvs, uv2s, 9.05, false, 11.232, 12.00)

			for k in range(3):
				_emit_st_vert(st, inv_xf * pts[k], nrms[k], uvs[k], uv2s[k])

		for ctri in cloned_tris:
			for k in range(3):
				var cv: Array = ctri[k] as Array
				_emit_st_vert(st, cv[0] as Vector3, cv[1] as Vector3, cv[2] as Vector2, cv[3] as Vector2)

		st.commit(new_mesh)
		if mat != null:
			new_mesh.surface_set_material(new_mesh.get_surface_count() - 1, mat)

	if new_mesh.get_surface_count() > 0:
		_mpgm_src_wall_mesh = arr_mesh
		_mpgm_carved_wall_cache = new_mesh
		vis_wall.mesh = new_mesh


static func _trim_wall_tri_z(
		pts: Array[Vector3],
		uvs: Array[Vector2],
		uv2s: Array[Vector2],
		z_thresh: float,
		cut_greater: bool,
		target_z: float,
		ref_thresh: float) -> void:
	var ref_i: int = -1
	for k in range(3):
		var z: float = pts[k].z
		if (cut_greater and z < ref_thresh) or (not cut_greater and z > ref_thresh):
			ref_i = k
			break
	if ref_i < 0:
		return
	var rz: float = pts[ref_i].z
	var ruv: Vector2 = uvs[ref_i]
	var ruv2: Vector2 = uv2s[ref_i]
	for k in range(3):
		var cz: float = pts[k].z
		var should_cut: bool = (cz > z_thresh) if cut_greater else (cz < z_thresh)
		if should_cut and absf(cz - rz) > 0.05:
			var t: float = clampf((target_z - rz) / (cz - rz), 0.0, 1.0)
			pts[k].z = target_z
			uvs[k] = ruv.lerp(uvs[k], t)
			uv2s[k] = ruv2.lerp(uv2s[k], t)


static func _emit_st_vert(st: SurfaceTool, pos: Vector3, nrm: Vector3, uv: Vector2, uv2: Vector2) -> void:
	if nrm.length_squared() > 0.0001:
		st.set_normal(nrm)
	st.set_uv(uv)
	if uv2 != Vector2.ZERO:
		st.set_uv2(uv2)
	st.add_vertex(pos)


func _push_back_bounds() -> void:
	var bounds := get_node_or_null("Geometry/Lights/StatcBodyBounds") as Node3D
	if bounds == null:
		return
	for ch in bounds.get_children():
		if ch is CollisionShape3D:
			var c3 := ch as CollisionShape3D
			if c3.global_position.z > 7.0:
				var gp := c3.global_position
				gp.z = 12.2
				c3.global_position = gp


func _widen_camera_for_nooks() -> void:
	if camera != null and is_instance_valid(camera):
		camera.fov = maxf(camera.fov, 78.0)
	var main_parent := get_node_or_null("CameraBase/camera main parent") as Node3D
	if main_parent != null:
		main_parent.position += Vector3(0.0, 1.85, 3.60)


func _expand_spawns() -> void:
	if _mpgm_spawns_done:
		return
	if player_spawn_positions_node == null:
		return
	var originals: Array[Node3D] = []
	for ch in player_spawn_positions_node.get_children():
		if ch is Node3D:
			originals.append(ch as Node3D)
	if originals.is_empty():
		return
	var want: int = _target_count()
	if want <= 4:
		_mpgm_spawns_done = true
		return

	var proto: Node3D = originals[0]
	var y_pos: float = proto.position.y
	while player_spawn_positions_node.get_child_count() < want:
		var extra := proto.duplicate() as Node3D
		extra.name = "MPGMSpawn_%d" % player_spawn_positions_node.get_child_count()
		player_spawn_positions_node.add_child(extra)

	var markers: Array[Node3D] = []
	for ch in player_spawn_positions_node.get_children():
		if ch is Node3D:
			markers.append(ch as Node3D)

	var left_count: int = ceili(float(want) * 0.5)
	var right_count: int = want - left_count
	var z_min: float = -6.4 if want > 8 else -4.4
	var z_max: float = 8.8 if want > 10 else (6.2 if want > 8 else 4.4)

	var idx: int = 0
	for li in range(left_count):
		var t: float = 0.5 if left_count <= 1 else float(li) / float(left_count - 1)
		var x: float = -(_INNER_LANE_X if (want > 8 and li % 2 == 1) else _OUTER_LANE_X)
		var z: float = lerpf(z_min, z_max, t)
		if idx < markers.size():
			markers[idx].position = Vector3(x, y_pos, z)
			idx += 1

	for ri in range(right_count):
		var t: float = 0.5 if right_count <= 1 else float(ri) / float(right_count - 1)
		var use_inner: bool = want > 8 and (ri % 2 == 0)
		var x: float = _INNER_LANE_X if use_inner else _OUTER_LANE_X
		var z_shift: float = 0.35 if (want > 8 and right_count > 1) else 0.0
		var z: float = clampf(lerpf(z_min, z_max, t) + z_shift, z_min, z_max)
		if idx < markers.size():
			markers[idx].position = Vector3(x, y_pos, z)
			idx += 1

	_mpgm_spawns_done = true


func spawn_players():
	_unlock_spawners(self)
	_setup_extra_nooks()
	_expand_spawns()
	super()


func check_game_end():
	if active_players.size() <= 1 and not active_players.is_empty():
		player_count = dead_players.size() + 1
	super()
