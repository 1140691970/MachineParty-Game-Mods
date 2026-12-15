extends "res://minigames/smoke_break/scripts/smoke_break.gd"

## 4-12P compatibility override for SmokeBreak (吸烟小憩).
## - <= 8P: Preserves Overtime/baked 8-seat coordinates, crates, single trolley, and camera completely unchanged.
## - 9-12P:
##   1. V-angle two-tier seating with at most 6 players per row (Left 3 + Right 3 per tier), slightly spaced apart.
##   2. Calibrated FOV (34.5° idle, 31.5° peak inhale, 32.5° trolley) for clean framing without timer clipping.
##   3. Dual independent killing trolleys (Left L->R & Right R->L) with off-screen entry/retreat & exact aim angles.
##   4. Static mesh caching, non-shadowing extra props/lights, and smoke particle fill-rate tuning for smooth 9-12P play.

var mpgm_owns_spawns: bool = true
var mpgm_wide_mode: bool = false
var mpgm_base_fov: float = 35.5
var mpgm_inhale_fov: float = 32.5
var mpgm_trolley_fov: float = 33.5
var mpgm_seat_count: int = 4

static var _mpgm_cached_fan_parts: Dictionary = {}
static var _mpgm_cached_ext_mesh: ArrayMesh = null
static var _mpgm_cached_base_mesh_id: int = 0

const _CRATE_PATH := "smoke break near final3/base mesh/crate1_003"
const _GRATE_NAME := "ventilation box grate"
const _SEAT_DEV_NAME := "seat device"
const _GRATE_RAW_LEN: float = 3.83527
const _BENCH_HEIGHT: float = 1.06
const _BENCH_DEPTH: float = 1.16
const _BENCH_BACK_SHIFT: float = 0.36
const _SEATS_BAKED_8: Array = [
	[Vector2(2.39, 2.70), 0.0, false, null, 0.0],
	[Vector2(1.55, 3.42), -30.0, false, null, 0.0],
	[Vector2(-0.63, 3.55), -60.0, false, null, 0.0],
	[Vector2(3.35, -1.02), 30.0, true, Vector3(3.70, 0.00, -1.61), 113.5],
	[Vector2(-2.02, 3.57), -60.0, true, Vector3(-1.87, 0.00, 3.90), 113.5],
	[Vector2(2.95, 1.69), 15.0, false, null, 0.0],
	[Vector2(0.46, 3.48), -52.5, false, null, 0.0],
	[Vector2(3.15, 0.41), 22.5, false, null, 0.0],
]

# 6-per-row V-angle seats ordered Left -> Right (Left 3 along X-wall, Right 3 along Z-wall),
# spaced slightly wider apart so 9-12P sits cleanly in 2 rows of up to 6 without crowding.
const _V_WING_SEATS_6: Array = [
	[Vector2(3.52, -1.48), 30.0, "left", "death_window", "finish_look_left"],
	[Vector2(3.08, 0.68), 16.0, "left", "death_window", "finish_look_left"],
	[Vector2(2.36, 2.66), 0.0, "left", "death_window", "finish_look_left"],
	[Vector2(1.38, 3.46), -30.0, "right", "death_fan", "finish_look_right"],
	[Vector2(-0.56, 3.54), -48.0, "right", "death_fan", "finish_look_right"],
	[Vector2(-2.54, 3.60), -60.0, "right", "death_left", "finish_look_right"],
]

# Camera-aligned horizontal basis vectors (CameraParent yaw -2.34 rad)
const _BLEACHER_RIGHT := Vector3(-0.6955, 0.0, 0.7185)
const _BLEACHER_FWD := Vector3(0.7185, 0.0, 0.6955)
const _DECK_HEIGHT: float = 2.15
const _CRATE_SCALE := Vector3(0.66, 0.96, 0.72)

var _mpgm_crate_offset := Vector3.ZERO
var _mpgm_death_anims: Array[String] = []
var _mpgm_finish_anims: Array[String] = []
var _mpgm_seat_is_upper: Array[bool] = []
var _mpgm_seat_wings: Array[String] = []
var _mpgm_setup_done: bool = false


func _target_count() -> int:
	var pres: int = PlayerManager.player_presences.size() if PlayerManager != null and PlayerManager.player_presences != null else 0
	if pres > 0:
		return clampi(pres, 2, 12)
	var cfg: int = 12
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary:
			cfg = int(meta.get("max_players", 12))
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
	_setup_seats()
	super._ready()


func _setup_seats() -> void:
	if _mpgm_setup_done:
		return
	var want: int = _target_count()
	mpgm_seat_count = want
	if want <= 4 or player_spawn_positions.is_empty():
		mpgm_wide_mode = false
		_mpgm_setup_done = true
		return

	var trolley := _find_trolley()
	if trolley == null:
		return
	var rots_raw = trolley.get("rot_by_seat_index_array")
	if not (rots_raw is Array) or rots_raw.size() < 4:
		return

	var crate_src := get_node_or_null(_CRATE_PATH) as Node3D
	if crate_src != null and player_spawn_positions.size() >= 4:
		_mpgm_crate_offset = crate_src.global_position - player_spawn_positions[3].global_position

	if want <= 8:
		mpgm_wide_mode = false
		_setup_seats_8(want, trolley, rots_raw as Array, crate_src)
	else:
		mpgm_wide_mode = true
		_setup_seats_v_tiers(want, trolley, crate_src)

	_mpgm_setup_done = true


func _setup_seats_8(want: int, trolley: Node, rots_raw: Array, crate_src: Node3D) -> void:
	var rots: Array = rots_raw.duplicate()
	var parent := player_spawn_positions[0].get_parent() as Node3D
	if parent == null:
		return

	var arc: Array = []
	for i in player_spawn_positions.size():
		var m := player_spawn_positions[i] as Node3D
		arc.append({
			"deg": float((rots[i] as Vector3).x),
			"pos": m.global_position,
			"yaw": m.global_rotation.y,
		})

	for i in mini(4, _SEATS_BAKED_8.size()):
		var row: Array = _SEATS_BAKED_8[i]
		var v2: Vector2 = row[0]
		var m := player_spawn_positions[i] as Node3D
		m.global_position = Vector3(v2.x, m.global_position.y, v2.y)
		m.global_rotation = Vector3(0.0, deg_to_rad(float(row[1])), 0.0)
		arc[i]["pos"] = m.global_position
		arc[i]["yaw"] = m.global_rotation.y

	while player_spawn_positions.size() < want:
		var idx: int = player_spawn_positions.size()
		var row: Array = _SEATS_BAKED_8[idx]
		var v2: Vector2 = row[0]
		var new_pos := Vector3(v2.x, player_spawn_positions[0].global_position.y, v2.y)
		var new_yaw: float = deg_to_rad(float(row[1]))
		arc.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["deg"]) > float(b["deg"]))
		var new_deg: float = _aim_deg_for_pos(new_pos, arc)

		var m := Marker3D.new()
		m.name = "MPGMSeat%d" % idx
		parent.add_child(m)
		m.global_position = new_pos
		m.global_rotation = Vector3(0.0, new_yaw, 0.0)
		player_spawn_positions.append(m)
		rots.append(Vector3(new_deg, 0.0, 0.0))
		arc.append({"deg": new_deg, "pos": new_pos, "yaw": new_yaw})

	if crate_src != null:
		for ci in [3, 4]:
			if ci < player_spawn_positions.size() and ci < _SEATS_BAKED_8.size() and bool(_SEATS_BAKED_8[ci][2]):
				_spawn_crate(ci, player_spawn_positions[ci].global_position, _SEATS_BAKED_8[ci][3], float(_SEATS_BAKED_8[ci][4]), Vector3.ONE)

	_mpgm_death_anims.clear()
	_mpgm_finish_anims.clear()
	_mpgm_seat_is_upper.clear()
	_mpgm_seat_wings.clear()
	for i in range(player_spawn_positions.size()):
		var sp := (player_spawn_positions[i] as Node3D).global_position
		_mpgm_death_anims.append(_death_anim_for_pos(sp))
		_mpgm_finish_anims.append("")
		_mpgm_seat_is_upper.append(false)
		_mpgm_seat_wings.append("left" if sp.dot(_BLEACHER_RIGHT) < 0.85 else "right")

	if trolley.has_method("mpgm_extend_seat_arrays"):
		trolley.call("mpgm_extend_seat_arrays", rots, player_spawn_positions)


func _setup_seats_v_tiers(want: int, trolley: Node, crate_src: Node3D) -> void:
	var parent := player_spawn_positions[0].get_parent() as Node3D
	if parent == null:
		return

	var base_seat_y: float = (player_spawn_positions[0] as Node3D).global_position.y
	if crate_src != null:
		crate_src.visible = false
	var seat_dev_src := find_child(_SEAT_DEV_NAME, true, false) as Node3D
	if seat_dev_src != null:
		seat_dev_src.visible = false
	var grate_src := find_child(_GRATE_NAME, true, false) as Node3D

	var front_shift: Vector3 = -_BLEACHER_FWD * 3.30
	var upper_shift: Vector3 = -_BLEACHER_FWD * 0.50

	var l_tangent := Vector3(
		_V_WING_SEATS_6[0][0].x - _V_WING_SEATS_6[2][0].x,
		0.0,
		_V_WING_SEATS_6[0][0].y - _V_WING_SEATS_6[2][0].y
	).normalized()
	var r_tangent := Vector3(
		_V_WING_SEATS_6[5][0].x - _V_WING_SEATS_6[3][0].x,
		0.0,
		_V_WING_SEATS_6[5][0].y - _V_WING_SEATS_6[3][0].y
	).normalized()

	var front_specs: Array = []
	var upper_specs: Array = []
	for i in range(6):
		var v: Array = _V_WING_SEATS_6[i] as Array
		var v2: Vector2 = v[0] as Vector2
		var base_p := Vector3(v2.x, base_seat_y, v2.y)
		var yaw: float = deg_to_rad(float(v[1]))
		var wing: String = String(v[2])
		var death_anim: String = String(v[3])
		var fin_anim: String = String(v[4])
		var wing_tan: Vector3 = l_tangent if wing == "left" else r_tangent
		front_specs.append({
			"pos": base_p + front_shift + wing_tan * 0.34,
			"yaw": yaw,
			"floor_y": 0.0,
			"is_upper": false,
			"wing": wing,
			"death_anim": death_anim,
			"finish_anim": fin_anim,
		})
		var up_p := base_p + upper_shift + wing_tan * 0.14
		up_p.y = base_seat_y + _DECK_HEIGHT
		upper_specs.append({
			"pos": up_p,
			"yaw": yaw,
			"floor_y": _DECK_HEIGHT,
			"is_upper": true,
			"wing": wing,
			"death_anim": death_anim,
			"finish_anim": fin_anim,
		})

	_build_v_corner_bleacher(upper_specs)
	_build_industrial_benches(grate_src, front_specs, upper_specs)
	if grate_src != null:
		grate_src.visible = false

	# Seats 0..5 occupy the front V-row (3 Left + 3 Right); seats 6..11 fill the upper V-row center-outward.
	var ordered_specs: Array = []
	for fs in front_specs:
		ordered_specs.append(fs)
	for u_idx in [2, 3, 1, 4, 0, 5]:
		ordered_specs.append(upper_specs[u_idx])

	while player_spawn_positions.size() < want:
		var m := Marker3D.new()
		m.name = "MPGMSeat%d" % player_spawn_positions.size()
		parent.add_child(m)
		player_spawn_positions.append(m)

	_mpgm_death_anims.clear()
	_mpgm_finish_anims.clear()
	_mpgm_seat_is_upper.clear()
	_mpgm_seat_wings.clear()

	for i in range(want):
		var spec: Dictionary = ordered_specs[i] as Dictionary
		var pos: Vector3 = spec["pos"] as Vector3
		var yaw: float = float(spec["yaw"])
		var m := player_spawn_positions[i] as Node3D
		m.global_position = pos
		m.global_rotation = Vector3(0.0, yaw, 0.0)

		_mpgm_death_anims.append(String(spec["death_anim"]))
		_mpgm_finish_anims.append(String(spec["finish_anim"]))
		_mpgm_seat_is_upper.append(bool(spec["is_upper"]))
		_mpgm_seat_wings.append(String(spec["wing"]))

	# Raise wall countdown timer & backlight above upper-tier heads/hats/nametags.
	var timer_parent := get_node_or_null("smoke break near final3/base mesh/timer parent") as Node3D
	if timer_parent != null:
		timer_parent.position.y += 2.65
	var timer_light := get_node_or_null("light parent/light_timer backlight") as Node3D
	if timer_light != null:
		timer_light.position.y += 2.65

	# Frame full V-corner 12P gallery & wall countdown cleanly with comfortable inhale headroom.
	var cam_parent := get_node_or_null("CameraParent") as Node3D
	if cam_parent != null:
		cam_parent.global_position -= _BLEACHER_FWD * 4.55
		cam_parent.global_position += Vector3(0.0, 0.98, 0.0)
	if camera != null and is_instance_valid(camera):
		camera.fov = mpgm_base_fov

	_setup_env_polish_12p()
	_setup_dual_trolleys(trolley)


func _setup_env_polish_12p() -> void:
	if get_node_or_null("MPGMEnvPolish") != null:
		return
	var bm := get_node_or_null("smoke break near final3/base mesh") as MeshInstance3D
	if bm == null or bm.mesh == null or bm.mesh.get_surface_count() < 3:
		return

	var base_id: int = bm.mesh.get_instance_id()
	var fan_parts: Dictionary = {}
	if _mpgm_cached_base_mesh_id == base_id and _mpgm_cached_ext_mesh != null and not _mpgm_cached_fan_parts.is_empty():
		fan_parts = _mpgm_cached_fan_parts
		bm.mesh = _mpgm_cached_ext_mesh
	else:
		# Extract authentic official fan S0 concrete bevel, outer 20-gon rim, and full S2 metal duct BEFORE mutating bm.mesh.
		fan_parts = _extract_official_fan_parts(bm.mesh)
		var holes: Array[Dictionary] = [
			{
				"axis": "z",
				"plane": 5.012673,
				"normal": Vector3(0.0, 0.0, -1.0),
				"cu": -2.90,
				"cv": 4.95,
				"half_box": 1.78,
				"ref_uv": Vector2(0.149859, 0.595911),
				"ref_u": -3.998913,
				"ref_v": 5.235159,
				"duv_du": Vector2(0.0, 0.0541757),
				"duv_dv": Vector2(-0.054175, 0.0),
				"flip_u": false,
			},
			{
				"axis": "x",
				"plane": 5.012673,
				"normal": Vector3(-1.0, 0.0, 0.0),
				"cu": -3.80,
				"cv": 3.74,
				"half_box": 1.72,
				"ref_uv": Vector2(0.458076, 0.790295),
				"ref_u": -1.928713,
				"ref_v": 5.235159,
				"duv_du": Vector2(0.0, -0.0541764),
				"duv_dv": Vector2(-0.0541777, 0.0),
				"flip_u": true,
			},
		]
		_extend_base_mesh_seamlessly(bm, holes, fan_parts.get("ring_2d", []))
		if bm.mesh is ArrayMesh:
			_mpgm_cached_base_mesh_id = base_id
			_mpgm_cached_fan_parts = fan_parts
			_mpgm_cached_ext_mesh = bm.mesh as ArrayMesh

	var concrete_mat := (bm.get_active_material(0).duplicate() if bm.get_active_material(0) != null else StandardMaterial3D.new()) as StandardMaterial3D
	concrete_mat.uv1_triplanar = true
	concrete_mat.uv1_world_triplanar = true
	concrete_mat.uv1_scale = Vector3(0.054, 0.054, 0.054)

	var floor_mat := (bm.get_active_material(1).duplicate() if bm.get_active_material(1) != null else StandardMaterial3D.new()) as StandardMaterial3D
	floor_mat.uv1_triplanar = true
	floor_mat.uv1_world_triplanar = true
	floor_mat.uv1_scale = Vector3(0.080, 0.080, 0.080)

	var env_root := Node3D.new()
	env_root.name = "MPGMEnvPolish"
	add_child(env_root)

	# Out-of-sight safety net planes only; visible walls & floor are seamlessly extruded in bm.mesh.
	_add_polish_box(env_root, "CeilingFill", Vector3(-1.0, 10.75, -1.0), Vector3(32.0, 0.25, 32.0), concrete_mat)
	_add_polish_box(env_root, "FloorFill", Vector3(-2.0, -0.05, -2.0), Vector3(32.0, 0.02, 32.0), floor_mat)

	var lp := get_node_or_null("light parent")
	var fan := bm.get_node_or_null("fan") as MeshInstance3D
	var void_card := bm.get_node_or_null("void") as MeshInstance3D
	var fan_light_src := lp.get_node_or_null("light_timer backlight2") as OmniLight3D if lp != null else null
	if fan != null:
		# Leave original behind-player fan, bm/void, and light_timer backlight2 100% untouched.
		_spawn_cloned_fan(bm, lp, fan, void_card, fan_light_src, fan_parts, "MPGMRightFanPivot", Vector3(-2.90, 4.95, 5.012673), Vector3.ZERO)
		_spawn_cloned_fan(bm, lp, fan, void_card, fan_light_src, fan_parts, "MPGMLeftFanPivot", Vector3(5.012673, 3.74, -3.80), Vector3(0.0, 90.0, 0.0))

	var sign_node := bm.get_node_or_null("no smoking sign") as Node3D
	if sign_node != null:
		sign_node.position = Vector3(-5.05, 4.55, 4.99)

	if lp != null:
		var l_room := lp.get_node_or_null("light_room") as OmniLight3D
		if l_room != null:
			l_room.omni_range = maxf(l_room.omni_range, 19.0)
		var l_room2 := lp.get_node_or_null("light_room2") as OmniLight3D
		if l_room2 != null:
			l_room2.omni_range = maxf(l_room2.omni_range, 18.0)
			l_room2.shadow_enabled = false


func _extract_official_fan_parts(bm_mesh: Mesh) -> Dictionary:
	var origin := Vector3(1.04537, 3.6646, 5.012673)
	var s0_bevel: ArrayMesh = null
	var s2_duct: ArrayMesh = null
	var ring_2d: Array[Vector2] = []

	var mdt0 := MeshDataTool.new()
	if mdt0.create_from_surface(bm_mesh, 0) == OK:
		var st0 := SurfaceTool.new()
		st0.begin(Mesh.PRIMITIVE_TRIANGLES)
		var tri0: int = 0
		var ring_map: Dictionary = {}
		for fi in range(mdt0.get_face_count()):
			var v_idxs: Array[int] = [mdt0.get_face_vertex(fi, 0), mdt0.get_face_vertex(fi, 1), mdt0.get_face_vertex(fi, 2)]
			var any_deep: bool = false
			var all_near: bool = true
			for vi in v_idxs:
				var p: Vector3 = mdt0.get_vertex(vi)
				if p.z > 5.03:
					any_deep = true
				if Vector2(p.x - origin.x, p.y - origin.y).length() > 1.9 or p.z < 4.95:
					all_near = false
					break
			if not any_deep or not all_near:
				continue
			for vi in v_idxs:
				var p: Vector3 = mdt0.get_vertex(vi)
				st0.set_normal(mdt0.get_vertex_normal(vi))
				st0.set_uv(mdt0.get_vertex_uv(vi))
				st0.add_vertex(p - origin)
				if absf(p.z - 5.013) < 0.02:
					var q := Vector2(snappedf(p.x - origin.x, 0.002), snappedf(p.y - origin.y, 0.002))
					ring_map[q] = Vector2(p.x - origin.x, p.y - origin.y)
			tri0 += 1
		if tri0 > 0:
			s0_bevel = st0.commit()
			var mat0 := bm_mesh.surface_get_material(0)
			if mat0 != null and s0_bevel.get_surface_count() > 0:
				s0_bevel.surface_set_material(0, mat0)
		for k in ring_map.keys():
			ring_2d.append(ring_map[k] as Vector2)
		ring_2d.sort_custom(func(a: Vector2, b: Vector2) -> bool:
			return atan2(a.y, a.x) < atan2(b.y, b.x)
		)

	var mdt2 := MeshDataTool.new()
	if mdt2.create_from_surface(bm_mesh, 2) == OK:
		var st2 := SurfaceTool.new()
		st2.begin(Mesh.PRIMITIVE_TRIANGLES)
		var tri2: int = 0
		for fi in range(mdt2.get_face_count()):
			var v_idxs2: Array[int] = [mdt2.get_face_vertex(fi, 0), mdt2.get_face_vertex(fi, 1), mdt2.get_face_vertex(fi, 2)]
			var inside: bool = true
			for vi in v_idxs2:
				var p2: Vector3 = mdt2.get_vertex(vi)
				if Vector2(p2.x - origin.x, p2.y - origin.y).length() > 1.85 or p2.z < 4.5:
					inside = false
					break
			if not inside:
				continue
			for vi in v_idxs2:
				st2.set_normal(mdt2.get_vertex_normal(vi))
				st2.set_uv(mdt2.get_vertex_uv(vi))
				st2.add_vertex(mdt2.get_vertex(vi) - origin)
			tri2 += 1
		if tri2 > 0:
			s2_duct = st2.commit()
			var mat2 := bm_mesh.surface_get_material(2)
			if mat2 != null and s2_duct.get_surface_count() > 0:
				s2_duct.surface_set_material(0, mat2)

	return {
		"origin": origin,
		"s0_bevel": s0_bevel,
		"s2_duct": s2_duct,
		"ring_2d": ring_2d,
	}


func _spawn_cloned_fan(
		bm: MeshInstance3D,
		lp: Node,
		src_fan: MeshInstance3D,
		src_void: MeshInstance3D,
		fan_light_src: OmniLight3D,
		fan_parts: Dictionary,
		pivot_name: String,
		wall_pos: Vector3,
		rot_deg: Vector3) -> void:
	var origin: Vector3 = fan_parts.get("origin", Vector3(1.04537, 3.6646, 5.012673)) as Vector3
	var s0_bevel: ArrayMesh = fan_parts.get("s0_bevel", null) as ArrayMesh
	var s2_duct: ArrayMesh = fan_parts.get("s2_duct", null) as ArrayMesh

	var pivot := Node3D.new()
	pivot.name = pivot_name
	bm.add_child(pivot)
	pivot.position = wall_pos
	pivot.rotation_degrees = rot_deg

	if s0_bevel != null:
		var bevel_mi := MeshInstance3D.new()
		bezel_name_set(bevel_mi, "FanS0Bevel", s0_bevel, pivot)
	if s2_duct != null:
		var duct_mi := MeshInstance3D.new()
		bezel_name_set(duct_mi, "FanS2Duct", s2_duct, pivot)

	var clone_fan := src_fan.duplicate() as MeshInstance3D
	clone_fan.name = pivot_name.replace("Pivot", "")
	var decal := clone_fan.get_node_or_null("blood decal fan")
	if decal != null:
		decal.queue_free()
	pivot.add_child(clone_fan)
	clone_fan.position = src_fan.position - origin
	clone_fan.rotation = Vector3.ZERO
	clone_fan.scale = src_fan.scale
	var ap := clone_fan.get_node_or_null("anim_fan") as AnimationPlayer
	if ap != null and ap.has_animation("rotate"):
		ap.play("rotate")

	if src_void != null:
		var clone_void := src_void.duplicate() as MeshInstance3D
		clone_void.name = "FanVoid"
		pivot.add_child(clone_void)
		clone_void.position = src_void.position - origin
		clone_void.rotation = src_void.rotation
		clone_void.scale = src_void.scale

	if fan_light_src != null and lp != null:
		var l_clone := fan_light_src.duplicate() as OmniLight3D
		l_clone.name = "light_%s" % pivot_name.to_lower()
		l_clone.shadow_enabled = false
		lp.add_child(l_clone)
		l_clone.global_position = pivot.to_global(fan_light_src.position - origin)
		l_clone.light_energy = fan_light_src.light_energy
		l_clone.omni_range = fan_light_src.omni_range
		l_clone.light_color = fan_light_src.light_color


static func bezel_name_set(mi: MeshInstance3D, node_name: String, mesh_res: ArrayMesh, parent: Node3D) -> void:
	mi.name = node_name
	mi.mesh = mesh_res
	parent.add_child(mi)


func _extend_base_mesh_seamlessly(bm: MeshInstance3D, holes: Array[Dictionary], ring_2d: Array) -> void:
	var orig := bm.mesh
	var new_mesh := ArrayMesh.new()
	for si in range(orig.get_surface_count()):
		var mat := bm.get_active_material(si)
		if mat == null:
			mat = orig.surface_get_material(si)
		if si == 2:
			var arrays := orig.surface_get_arrays(si)
			new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
			if mat != null:
				new_mesh.surface_set_material(new_mesh.get_surface_count() - 1, mat)
			continue

		var mdt := MeshDataTool.new()
		if mdt.create_from_surface(orig, si) != OK:
			var arrays_fb := orig.surface_get_arrays(si)
			new_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays_fb)
			if mat != null:
				new_mesh.surface_set_material(new_mesh.get_surface_count() - 1, mat)
			continue

		var dz_fallback: Vector2 = Vector2(0.0, 0.05418) if si == 0 else Vector2(-0.08014, 0.0)
		var dx_fallback: Vector2 = Vector2(0.0, 0.05420) if si == 0 else Vector2(0.0, 0.08015)
		var dy_fallback: Vector2 = Vector2(0.05418, 0.0)

		for vi in range(mdt.get_vertex_count()):
			var v: Vector3 = mdt.get_vertex(vi)
			var uv: Vector2 = mdt.get_vertex_uv(vi)
			var delta := Vector3.ZERO
			if v.z < -5.4:
				delta.z = -9.0
			if v.x < -6.1:
				delta.x = -9.0
			if si == 0 and v.y > 7.7:
				delta.y = 3.0
			if delta == Vector3.ZERO:
				continue

			var duv := Vector2.ZERO
			var edges: PackedInt32Array = mdt.get_vertex_edges(vi)
			if absf(delta.z) > 0.001:
				duv += _edge_uv_rate(mdt, vi, v, uv, edges, 2, dz_fallback) * delta.z
			if absf(delta.x) > 0.001:
				duv += _edge_uv_rate(mdt, vi, v, uv, edges, 0, dx_fallback) * delta.x
			if absf(delta.y) > 0.001:
				duv += _edge_uv_rate(mdt, vi, v, uv, edges, 1, dy_fallback) * delta.y

			mdt.set_vertex(vi, v + delta)
			mdt.set_vertex_uv(vi, uv + duv)

		if si == 0 and not holes.is_empty() and not ring_2d.is_empty():
			_commit_s0_with_holes(mdt, new_mesh, holes, ring_2d)
		else:
			mdt.commit_to_surface(new_mesh)
		if mat != null:
			new_mesh.surface_set_material(new_mesh.get_surface_count() - 1, mat)

	bm.mesh = new_mesh


static func _commit_s0_with_holes(
		mdt: MeshDataTool,
		target_mesh: ArrayMesh,
		holes: Array[Dictionary],
		ring_2d: Array) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for fi in range(mdt.get_face_count()):
		var tris: Array = [[
			{"p": mdt.get_vertex(mdt.get_face_vertex(fi, 0)), "n": mdt.get_vertex_normal(mdt.get_face_vertex(fi, 0)), "uv": mdt.get_vertex_uv(mdt.get_face_vertex(fi, 0))},
			{"p": mdt.get_vertex(mdt.get_face_vertex(fi, 1)), "n": mdt.get_vertex_normal(mdt.get_face_vertex(fi, 1)), "uv": mdt.get_vertex_uv(mdt.get_face_vertex(fi, 1))},
			{"p": mdt.get_vertex(mdt.get_face_vertex(fi, 2)), "n": mdt.get_vertex_normal(mdt.get_face_vertex(fi, 2)), "uv": mdt.get_vertex_uv(mdt.get_face_vertex(fi, 2))},
		]]
		for hole in holes:
			var next_tris: Array = []
			for tri in tris:
				var clipped: Array = _clip_tri_outside_hole(tri, hole)
				for ct in clipped:
					next_tris.append(ct)
			tris = next_tris
		for tri in tris:
			_emit_tri(st, tri[0], tri[1], tri[2])

	for hole in holes:
		_emit_hole_collar(st, hole, ring_2d)

	st.commit(target_mesh)


static func _emit_tri(st: SurfaceTool, a: Dictionary, b: Dictionary, c: Dictionary) -> void:
	st.set_normal(a["n"])
	st.set_uv(a["uv"])
	st.add_vertex(a["p"])
	st.set_normal(b["n"])
	st.set_uv(b["uv"])
	st.add_vertex(b["p"])
	st.set_normal(c["n"])
	st.set_uv(c["uv"])
	st.add_vertex(c["p"])


static func _wall_uv_coords(p: Vector3, hole: Dictionary) -> Vector2:
	if String(hole["axis"]) == "z":
		return Vector2(p.x, p.y)
	return Vector2(p.z, p.y)


static func _clip_tri_outside_hole(tri: Array, hole: Dictionary) -> Array:
	var plane_val: float = float(hole["plane"])
	var wall_n: Vector3 = hole["normal"] as Vector3
	var is_z: bool = String(hole["axis"]) == "z"

	for v in tri:
		var p: Vector3 = v["p"] as Vector3
		var d_plane: float = absf(p.z - plane_val) if is_z else absf(p.x - plane_val)
		if d_plane > 0.03:
			return [tri]
	var tri_n: Vector3 = ((tri[1]["p"] as Vector3) - (tri[0]["p"] as Vector3)).cross((tri[2]["p"] as Vector3) - (tri[0]["p"] as Vector3))
	# Godot front-facing triangles are CW, so cross product points along -wall_n.
	if tri_n.length_squared() < 1e-10 or tri_n.normalized().dot(-wall_n) < 0.5:
		return [tri]

	var cu: float = float(hole["cu"])
	var cv: float = float(hole["cv"])
	var hb: float = float(hole["half_box"])
	var umin: float = cu - hb
	var umax: float = cu + hb
	var vmin: float = cv - hb
	var vmax: float = cv + hb

	var t_umin := INF
	var t_umax := -INF
	var t_vmin := INF
	var t_vmax := -INF
	for v in tri:
		var uv2 := _wall_uv_coords(v["p"] as Vector3, hole)
		t_umin = minf(t_umin, uv2.x)
		t_umax = maxf(t_umax, uv2.x)
		t_vmin = minf(t_vmin, uv2.y)
		t_vmax = maxf(t_vmax, uv2.y)
	if t_umax <= umin + 1e-5 or t_umin >= umax - 1e-5 or t_vmax <= vmin + 1e-5 or t_vmin >= vmax - 1e-5:
		return [tri]

	var out_tris: Array = []
	var rem_polys: Array = [tri]
	var cuts: Array = [
		{"is_u": true, "val": umin, "keep_low": true},
		{"is_u": true, "val": umax, "keep_low": false},
		{"is_u": false, "val": vmin, "keep_low": true},
		{"is_u": false, "val": vmax, "keep_low": false},
	]
	for cut in cuts:
		var next_rem: Array = []
		for poly in rem_polys:
			var split: Dictionary = _split_poly_axis(poly, hole, bool(cut["is_u"]), float(cut["val"]))
			var low_poly: Array = split["low"] as Array
			var high_poly: Array = split["high"] as Array
			var outside_poly: Array = low_poly if bool(cut["keep_low"]) else high_poly
			var inside_poly: Array = high_poly if bool(cut["keep_low"]) else low_poly
			if outside_poly.size() >= 3:
				for k in range(1, outside_poly.size() - 1):
					var cand: Array = [outside_poly[0], outside_poly[k], outside_poly[k + 1]]
					var cn: Vector3 = ((cand[1]["p"] as Vector3) - (cand[0]["p"] as Vector3)).cross((cand[2]["p"] as Vector3) - (cand[0]["p"] as Vector3))
					if cn.length_squared() > 1e-10:
						if cn.dot(-wall_n) < 0.0:
							cand = [outside_poly[0], outside_poly[k + 1], outside_poly[k]]
						out_tris.append(cand)
			if inside_poly.size() >= 3:
				next_rem.append(inside_poly)
		rem_polys = next_rem
		if rem_polys.is_empty():
			break
	return out_tris


static func _split_poly_axis(poly: Array, hole: Dictionary, is_u: bool, cut_val: float) -> Dictionary:
	var low: Array = []
	var high: Array = []
	var n: int = poly.size()
	for i in range(n):
		var a: Dictionary = poly[i]
		var b: Dictionary = poly[(i + 1) % n]
		var uva := _wall_uv_coords(a["p"] as Vector3, hole)
		var uvb := _wall_uv_coords(b["p"] as Vector3, hole)
		var da: float = (uva.x if is_u else uva.y) - cut_val
		var db: float = (uvb.x if is_u else uvb.y) - cut_val
		if da <= 1e-5:
			low.append(a)
		if da >= -1e-5:
			high.append(a)
		if (da < -1e-5 and db > 1e-5) or (da > 1e-5 and db < -1e-5):
			var t: float = clampf(-da / (db - da), 0.0, 1.0)
			var mid := {
				"p": (a["p"] as Vector3).lerp(b["p"] as Vector3, t),
				"n": ((a["n"] as Vector3).lerp(b["n"] as Vector3, t)).normalized(),
				"uv": (a["uv"] as Vector2).lerp(b["uv"] as Vector2, t),
			}
			low.append(mid)
			high.append(mid)
	return {"low": low, "high": high}


static func _hole_vertex_dict(du: float, dv: float, hole: Dictionary) -> Dictionary:
	var cu: float = float(hole["cu"])
	var cv: float = float(hole["cv"])
	var u: float = cu + du
	var v: float = cv + dv
	var plane_val: float = float(hole["plane"])
	var wall_n: Vector3 = hole["normal"] as Vector3
	var pos: Vector3 = Vector3(u, v, plane_val) if String(hole["axis"]) == "z" else Vector3(plane_val, v, u)
	var ref_uv: Vector2 = hole["ref_uv"] as Vector2
	var duv_du: Vector2 = hole["duv_du"] as Vector2
	var duv_dv: Vector2 = hole["duv_dv"] as Vector2
	var uv: Vector2 = ref_uv + duv_du * (u - float(hole["ref_u"])) + duv_dv * (v - float(hole["ref_v"]))
	return {"p": pos, "n": wall_n, "uv": uv}


static func _emit_hole_collar(st: SurfaceTool, hole: Dictionary, src_ring: Array) -> void:
	var hb: float = float(hole["half_box"])
	var wall_n: Vector3 = hole["normal"] as Vector3
	var flip_u: bool = bool(hole["flip_u"])

	var pts: Array[Vector2] = []
	for p_raw in src_ring:
		var pr := p_raw as Vector2
		pts.append(Vector2(-pr.x if flip_u else pr.x, pr.y))
	pts.sort_custom(func(a: Vector2, b: Vector2) -> bool:
		return atan2(a.y, a.x) < atan2(b.y, b.x)
	)

	var corners: Array[Vector2] = [
		Vector2(hb, hb),
		Vector2(-hb, hb),
		Vector2(-hb, -hb),
		Vector2(hb, -hb),
	]

	var n: int = pts.size()
	for i in range(n):
		var j: int = (i + 1) % n
		var ri: Vector2 = pts[i]
		var rj: Vector2 = pts[j]
		var si: Vector2 = ri * (hb / maxf(absf(ri.x), absf(ri.y)))
		var sj: Vector2 = rj * (hb / maxf(absf(rj.x), absf(rj.y)))

		var ang_i: float = atan2(ri.y, ri.x)
		var ang_j: float = atan2(rj.y, rj.x)
		if ang_j <= ang_i:
			ang_j += TAU

		var mid_corner: Variant = null
		for c in corners:
			var ang_c: float = atan2(c.y, c.x)
			if ang_c <= ang_i:
				ang_c += TAU
			if ang_c > ang_i + 1e-4 and ang_c < ang_j - 1e-4:
				mid_corner = c
				break

		var v_ri := _hole_vertex_dict(ri.x, ri.y, hole)
		var v_rj := _hole_vertex_dict(rj.x, rj.y, hole)
		var v_si := _hole_vertex_dict(si.x, si.y, hole)
		var v_sj := _hole_vertex_dict(sj.x, sj.y, hole)
		if mid_corner != null:
			var vc := _hole_vertex_dict((mid_corner as Vector2).x, (mid_corner as Vector2).y, hole)
			_emit_oriented_tri(st, v_ri, v_rj, vc, wall_n)
			_emit_oriented_tri(st, v_ri, vc, v_si, wall_n)
			_emit_oriented_tri(st, v_rj, v_sj, vc, wall_n)
		else:
			_emit_oriented_tri(st, v_ri, v_rj, v_sj, wall_n)
			_emit_oriented_tri(st, v_ri, v_sj, v_si, wall_n)


static func _emit_oriented_tri(st: SurfaceTool, a: Dictionary, b: Dictionary, c: Dictionary, wall_n: Vector3) -> void:
	var nvec: Vector3 = ((b["p"] as Vector3) - (a["p"] as Vector3)).cross((c["p"] as Vector3) - (a["p"] as Vector3))
	if nvec.length_squared() < 1e-10:
		return
	if nvec.dot(-wall_n) >= 0.0:
		_emit_tri(st, a, b, c)
	else:
		_emit_tri(st, a, c, b)


static func _edge_uv_rate(
		mdt: MeshDataTool,
		vi: int,
		v: Vector3,
		uv: Vector2,
		edges: PackedInt32Array,
		axis: int,
		fallback: Vector2) -> Vector2:
	for ei in edges:
		var a: int = mdt.get_edge_vertex(ei, 0)
		var b: int = mdt.get_edge_vertex(ei, 1)
		var nb: int = b if a == vi else a
		var vn: Vector3 = mdt.get_vertex(nb)
		var dv: Vector3 = v - vn
		var d_axis: float = dv.x if axis == 0 else (dv.y if axis == 1 else dv.z)
		if absf(d_axis) > 0.2:
			var other_sum: float = absf(dv.x) + absf(dv.y) + absf(dv.z) - absf(d_axis)
			if other_sum < 0.05:
				return (uv - mdt.get_vertex_uv(nb)) / d_axis
	return fallback


func _add_polish_box(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	parent.add_child(mi)
	mi.global_position = pos


func _setup_dual_trolleys(trolley_a_mgr: Node) -> void:
	var a_root := get_node_or_null("trolley gun main parent") as Node3D
	if a_root == null or trolley_a_mgr == null:
		return

	var a_offset: Vector3 = -_BLEACHER_RIGHT * 1.60 - _BLEACHER_FWD * 3.25
	var b_offset: Vector3 = _BLEACHER_RIGHT * 1.60 - _BLEACHER_FWD * 3.25

	# Clone Trolley B BEFORE moving A or altering animations, and strip its manager script so A alone drives RPCs.
	var b_root := a_root.duplicate() as Node3D
	b_root.name = "MPGMTrolleyB"
	a_root.get_parent().add_child(b_root)

	var b_mgr := b_root.get_node_or_null("trolley gun manager")
	if b_mgr != null:
		b_mgr.set_script(null)

	# Give B its own ShakerComponent3D target pointing to B's trolley parent (prevent shaking A!).
	var b_shaker := b_root.get_node_or_null("shaker_trolley")
	var b_trolley_parent := b_root.get_node_or_null("trolley movement parent/trolley parent")
	if b_shaker != null and b_trolley_parent != null:
		var targets: Array[Node3D] = [b_trolley_parent as Node3D]
		b_shaker.set("Targets", targets)

	# Give B unique muzzle flash mesh & materials so firing animations never bleed across trolleys.
	var b_muzzle := b_root.get_node_or_null(
		"trolley movement parent/trolley parent/drawer/revolver mechanism holder1/revolver main rotation parent/revolver yaw setup parent/revolver yaw rotator parent/muzzle flash"
	) as MeshInstance3D
	if b_muzzle != null and b_muzzle.mesh != null:
		var uniq_mesh := b_muzzle.mesh.duplicate(true) as Mesh
		for si in range(uniq_mesh.get_surface_count()):
			var smat := uniq_mesh.surface_get_material(si)
			if smat != null:
				uniq_mesh.surface_set_material(si, smat.duplicate())
		b_muzzle.mesh = uniq_mesh

	a_root.global_position += a_offset
	b_root.global_position += b_offset

	# Make unique AnimationLibraries on both A & B so per-side entry/exit paths never mutate shared resources.
	_configure_trolley_anims(a_root, -_BLEACHER_RIGHT * 7.5 - _BLEACHER_FWD * 3.0, true)
	_configure_trolley_anims(b_root, _BLEACHER_RIGHT * 7.5 - _BLEACHER_FWD * 3.0, false)

	var a_yaw_p := trolley_a_mgr.get("revolver_yaw_parent") as Node3D
	var b_yaw_p := b_root.get_node_or_null(
		"trolley movement parent/trolley parent/drawer/revolver mechanism holder1/revolver main rotation parent/revolver yaw setup parent/revolver yaw rotator parent"
	) as Node3D
	var a_anim := a_root.get_node_or_null("anim_smoke break trolley") as AnimationPlayer
	var b_anim := b_root.get_node_or_null("anim_smoke break trolley") as AnimationPlayer

	var rots_a: Array = _calibrate_trolley_rots(a_root, a_anim, a_yaw_p, player_spawn_positions)
	var rots_b: Array = _calibrate_trolley_rots(b_root, b_anim, b_yaw_p, player_spawn_positions)

	if trolley_a_mgr.has_method("mpgm_extend_seat_arrays"):
		trolley_a_mgr.call("mpgm_extend_seat_arrays", rots_a, player_spawn_positions)
	if trolley_a_mgr.has_method("mpgm_register_second_trolley"):
		trolley_a_mgr.call("mpgm_register_second_trolley", b_root, rots_b)


func _configure_trolley_anims(t_root: Node3D, start_world_offset: Vector3, keep_cam_track: bool) -> void:
	for ap_name in ["anim_smoke break trolley", "anim_fire revolver"]:
		var ap := t_root.get_node_or_null(ap_name) as AnimationPlayer
		if ap == null:
			continue
		for lib_name in ap.get_animation_library_list():
			var old_lib := ap.get_animation_library(lib_name)
			if old_lib == null:
				continue
			var new_lib := AnimationLibrary.new()
			for aname in old_lib.get_animation_list():
				var orig_anim := old_lib.get_animation(aname)
				if orig_anim != null:
					new_lib.add_animation(aname, orig_anim.duplicate(true))
			ap.remove_animation_library(lib_name)
			ap.add_animation_library(lib_name, new_lib)

	var ap_setup := t_root.get_node_or_null("anim_smoke break trolley") as AnimationPlayer
	if ap_setup == null:
		return
	var anim_setup := ap_setup.get_animation("setup trolley")
	var anim_reset := ap_setup.get_animation("RESET")
	var move_node := t_root.get_node_or_null("trolley movement parent") as Node3D
	if anim_setup != null and move_node != null:
		var t_cam_setup := anim_setup.find_track(NodePath("../CameraParent/OffsetParent/Camera3D:rotation"), Animation.TYPE_VALUE)
		if not keep_cam_track and t_cam_setup >= 0:
			anim_setup.remove_track(t_cam_setup)
		var t_pos := anim_setup.find_track(NodePath("trolley movement parent:position"), Animation.TYPE_VALUE)
		if t_pos >= 0 and anim_setup.track_get_key_count(t_pos) >= 2:
			var kc: int = anim_setup.track_get_key_count(t_pos)
			var end_local: Vector3 = anim_setup.track_get_key_value(t_pos, kc - 1)
			var end_world: Vector3 = t_root.to_global(end_local)
			var parked_local: Vector3 = t_root.to_local(end_world + start_world_offset)
			anim_setup.track_set_key_value(t_pos, 0, parked_local)
			if anim_reset != null:
				var tr_reset := anim_reset.find_track(NodePath("trolley movement parent:position"), Animation.TYPE_VALUE)
				if tr_reset >= 0 and anim_reset.track_get_key_count(tr_reset) >= 1:
					for ki in range(anim_reset.track_get_key_count(tr_reset)):
						anim_reset.track_set_key_value(tr_reset, ki, parked_local)
			move_node.position = parked_local
	if anim_reset != null and not keep_cam_track:
		var t_cam_reset := anim_reset.find_track(NodePath("../CameraParent/OffsetParent/Camera3D:rotation"), Animation.TYPE_VALUE)
		if t_cam_reset >= 0:
			anim_reset.remove_track(t_cam_reset)


func _calibrate_trolley_rots(t_root: Node3D, ap: AnimationPlayer, yaw_p: Node3D, seats: Array) -> Array:
	var rots: Array = []
	if t_root == null or ap == null or yaw_p == null:
		for _i in range(seats.size()):
			rots.append(Vector3.ZERO)
		return rots

	var saved_cam_rot: Vector3 = camera.rotation if camera != null and is_instance_valid(camera) else Vector3.ZERO
	ap.play("setup trolley")
	ap.seek(1.6, true)
	yaw_p.rotation_degrees = Vector3.ZERO
	var gun_pos: Vector3 = yaw_p.global_position
	var muzzle := yaw_p.get_node_or_null("muzzle flash") as Node3D
	var muzzle_dir: Vector3 = (muzzle.global_position - gun_pos).normalized() if muzzle != null else yaw_p.global_transform.basis.z.normalized()
	var az0: float = rad_to_deg(atan2(muzzle_dir.x, muzzle_dir.z))

	for s in seats:
		var seat_pos: Vector3 = (s as Node3D).global_position
		var dx: float = seat_pos.x - gun_pos.x
		var dz: float = seat_pos.z - gun_pos.z
		var target_az: float = rad_to_deg(atan2(dx, dz))
		var rot_x: float = wrapf(target_az - az0, -180.0, 180.0)
		rots.append(Vector3(rot_x, 0.0, 0.0))

	ap.play("RESET")
	ap.seek(0.0, true)
	ap.stop()
	if camera != null and is_instance_valid(camera):
		camera.rotation = saved_cam_rot
	return rots


func _triplanar_mat_from_surface(surf_idx: int, uv_scale: float, tint: Color, metallic_v: float, rough_v: float) -> StandardMaterial3D:
	var bm := get_node_or_null("smoke break near final3/base mesh") as MeshInstance3D
	var src: Material = null
	if bm != null:
		src = bm.get_active_material(surf_idx)
		if src == null and bm.mesh != null and surf_idx < bm.mesh.get_surface_count():
			src = bm.mesh.surface_get_material(surf_idx)
	var mat := (src.duplicate() if src is StandardMaterial3D else StandardMaterial3D.new()) as StandardMaterial3D
	if src is StandardMaterial3D:
		mat.uv1_triplanar = true
		mat.uv1_world_triplanar = false
		mat.uv1_scale = Vector3(uv_scale, uv_scale, uv_scale)
		mat.albedo_color = mat.albedo_color * tint
	else:
		mat.albedo_color = tint
	mat.metallic = metallic_v
	mat.roughness = rough_v
	return mat


static func _disable_shadows(node: Node) -> void:
	if node is GeometryInstance3D:
		(node as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for ch in node.get_children():
		_disable_shadows(ch)


func _build_industrial_benches(grate_src: Node3D, front_specs: Array, upper_specs: Array) -> void:
	if get_node_or_null("MPGMIndustrialBenches") != null:
		return
	if front_specs.size() < 6 or upper_specs.size() < 6:
		return
	var root_n := Node3D.new()
	root_n.name = "MPGMIndustrialBenches"
	add_child(root_n)

	var body_mat := _triplanar_mat_from_surface(2, 0.36, Color(0.88, 0.90, 0.92, 1.0), 0.45, 0.62)
	var cap_mat := _triplanar_mat_from_surface(2, 0.32, Color(1.05, 1.06, 1.08, 1.0), 0.55, 0.52)
	var base_mat := _triplanar_mat_from_surface(2, 0.42, Color(0.55, 0.57, 0.60, 1.0), 0.60, 0.72)

	# Front row: continuous Left (0..2) & Right (3..5) long benches using official ventilation box grate.
	_spawn_wing_bench(root_n, grate_src, "FrontLeftBench", front_specs[0]["pos"] as Vector3, front_specs[2]["pos"] as Vector3, 0.0, 0.54, 0.56, body_mat, cap_mat, base_mat)
	_spawn_wing_bench(root_n, grate_src, "FrontRightBench", front_specs[3]["pos"] as Vector3, front_specs[5]["pos"] as Vector3, 0.0, 0.56, 0.54, body_mat, cap_mat, base_mat)

	# Upper row: matching Left & Right long benches resting flush on the elevated mezzanine deck.
	_spawn_wing_bench(root_n, grate_src, "UpperLeftBench", upper_specs[0]["pos"] as Vector3, upper_specs[2]["pos"] as Vector3, _DECK_HEIGHT, 0.54, 0.46, body_mat, cap_mat, base_mat)
	_spawn_wing_bench(root_n, grate_src, "UpperRightBench", upper_specs[3]["pos"] as Vector3, upper_specs[5]["pos"] as Vector3, _DECK_HEIGHT, 0.46, 0.54, body_mat, cap_mat, base_mat)


func _spawn_wing_bench(
		parent: Node3D,
		grate_src: Node3D,
		bench_name: String,
		p0: Vector3,
		p1: Vector3,
		floor_y: float,
		pad_start: float,
		pad_end: float,
		body_mat: Material,
		cap_mat: Material,
		base_mat: Material) -> void:
	var dir := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z).normalized()
	var front_n := Vector3(-dir.z, 0.0, dir.x).normalized()
	if front_n.dot(-_BLEACHER_FWD) < 0.0:
		front_n = -front_n

	var a := Vector3(p0.x, 0.0, p0.z) - dir * pad_start
	var b := Vector3(p1.x, 0.0, p1.z) + dir * pad_end
	var length: float = a.distance_to(b)
	var mid := (a + b) * 0.5 - front_n * _BENCH_BACK_SHIFT

	# Vanilla ventilation box grate faces -Z; orient local -Z along front_n with +Y straight up.
	var bz: Vector3 = -front_n
	var by: Vector3 = Vector3.UP
	var bx: Vector3 = by.cross(bz).normalized()
	var pivot := Node3D.new()
	pivot.name = bench_name
	parent.add_child(pivot)
	pivot.global_transform = Transform3D(Basis(bx, by, bz), Vector3(mid.x, floor_y, mid.z))

	# Kickplate base plinth
	_add_local_box(pivot, "Plinth", Vector3(0.0, 0.05, 0.0), Vector3(length + 0.02, 0.10, _BENCH_DEPTH + 0.02), base_mat)
	# Metallic housing body
	var body_h: float = _BENCH_HEIGHT - 0.09
	_add_local_box(pivot, "CabinetBody", Vector3(0.0, 0.05 + body_h * 0.5, 0.0), Vector3(length - 0.04, body_h, _BENCH_DEPTH - 0.04), body_mat)
	# End-frame vertical pilasters framing the recessed front grate
	for sx in [-1.0, 1.0]:
		_add_local_box(pivot, "EndFrame", Vector3(sx * (length * 0.5 - 0.09), 0.05 + body_h * 0.5, 0.0), Vector3(0.14, body_h, _BENCH_DEPTH + 0.01), cap_mat)
	# Top beveled seat cap overhang
	_add_local_box(pivot, "SeatCap", Vector3(0.0, _BENCH_HEIGHT - 0.045, 0.0), Vector3(length + 0.04, 0.09, _BENCH_DEPTH + 0.06), cap_mat)

	if grate_src != null:
		var g := grate_src.duplicate() as Node3D
		g.name = "FrontGrate"
		g.visible = true
		_disable_shadows(g)
		pivot.add_child(g)
		g.rotation = Vector3.ZERO
		g.scale = Vector3(maxf(0.25, (length - 0.34) / _GRATE_RAW_LEN), 1.0, 1.0)
		g.position = Vector3(0.0, 0.87, -(_BENCH_DEPTH * 0.5 - 0.04))


static func _add_local_box(parent: Node3D, node_name: String, lpos: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.position = lpos


func _build_v_corner_bleacher(upper_specs: Array) -> void:
	if get_node_or_null("MPGMIndustrialBleacher") != null:
		return
	var root_n := Node3D.new()
	root_n.name = "MPGMIndustrialBleacher"
	add_child(root_n)

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.16, 0.17, 0.18, 1.0)
	steel_mat.metallic = 0.55
	steel_mat.roughness = 0.72

	var deck_mat := StandardMaterial3D.new()
	deck_mat.albedo_color = Color(0.22, 0.21, 0.20, 1.0)
	deck_mat.metallic = 0.35
	deck_mat.roughness = 0.85

	var rail_mat := StandardMaterial3D.new()
	rail_mat.albedo_color = Color(0.30, 0.31, 0.32, 1.0)
	rail_mat.metallic = 0.70
	rail_mat.roughness = 0.48

	if upper_specs.size() < 6:
		return

	# Left wing deck spans Upper L0..L2; Right wing deck spans Upper R0..R2.
	var l_start: Vector3 = upper_specs[0]["pos"] as Vector3
	var l_end: Vector3 = upper_specs[2]["pos"] as Vector3
	var r_start: Vector3 = upper_specs[3]["pos"] as Vector3
	var r_end: Vector3 = upper_specs[5]["pos"] as Vector3

	_add_wing_deck(root_n, l_start, l_end, 0.65, 0.98, 2.65, 0.86, deck_mat, rail_mat)
	_add_wing_deck(root_n, r_start, r_end, 1.02, 0.65, 2.65, 0.86, deck_mat, rail_mat)

	# Side access steps at outer ends of both V-wings
	var l_dir := Vector3(l_end.x - l_start.x, 0.0, l_end.z - l_start.z).normalized()
	var l_yaw: float = atan2(-l_dir.z, l_dir.x)
	for step_i in range(3):
		var h: float = _DECK_HEIGHT * float(3 - step_i) / 3.0
		var step_pos: Vector3 = Vector3(l_start.x, h * 0.5, l_start.z) - l_dir * (0.78 + float(step_i) * 0.42)
		_add_bleacher_box(root_n, step_pos, -l_yaw, Vector3(0.44, h, 1.30), steel_mat)

	var r_dir := Vector3(r_end.x - r_start.x, 0.0, r_end.z - r_start.z).normalized()
	var r_yaw: float = atan2(-r_dir.z, r_dir.x)
	for step_i in range(3):
		var h2: float = _DECK_HEIGHT * float(3 - step_i) / 3.0
		var step_pos2: Vector3 = Vector3(r_end.x, h2 * 0.5, r_end.z) + r_dir * (0.78 + float(step_i) * 0.42)
		_add_bleacher_box(root_n, step_pos2, -r_yaw, Vector3(0.44, h2, 1.30), steel_mat)


func _add_wing_deck(
		root_n: Node3D,
		p0: Vector3,
		p1: Vector3,
		pad_start: float,
		pad_end: float,
		width: float,
		back_bias: float,
		deck_mat: Material,
		rail_mat: Material) -> void:
	var dir := Vector3(p1.x - p0.x, 0.0, p1.z - p0.z).normalized()
	var a := Vector3(p0.x, 0.0, p0.z) - dir * pad_start
	var b := Vector3(p1.x, 0.0, p1.z) + dir * pad_end
	var length: float = a.distance_to(b)
	var mid := (a + b) * 0.5

	# Pick perpendicular pointing toward the camera side (front edge)
	var perp := Vector3(-dir.z, 0.0, dir.x).normalized()
	if perp.dot(-_BLEACHER_FWD) < 0.0:
		perp = -perp

	var rot_y: float = atan2(-dir.z, dir.x)
	var deck_center := mid - perp * back_bias + Vector3(0.0, _DECK_HEIGHT * 0.5, 0.0)
	_add_bleacher_box(root_n, deck_center, -rot_y, Vector3(length, _DECK_HEIGHT, width), deck_mat)

	# Safety railing along front edge of the elevated deck
	var front_edge_offset: float = (width * 0.5) - back_bias - 0.08
	var rail_mid := mid + perp * front_edge_offset
	for pi in range(5):
		var t: float = lerpf(-0.46, 0.46, float(pi) / 4.0)
		var post_p := rail_mid + dir * (length * t) + Vector3(0.0, _DECK_HEIGHT + 0.45, 0.0)
		_add_bleacher_box(root_n, post_p, -rot_y, Vector3(0.07, 0.90, 0.07), rail_mat)
	for bh in [0.88, 0.45]:
		var bar_p := rail_mid + Vector3(0.0, _DECK_HEIGHT + bh, 0.0)
		_add_bleacher_box(root_n, bar_p, -rot_y, Vector3(length * 0.94, 0.06, 0.06), rail_mat)


func _add_bleacher_box(parent: Node3D, pos: Vector3, yaw: float, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	bm.material = mat
	mi.mesh = bm
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	mi.global_position = pos
	mi.rotation = Vector3(0.0, -yaw, 0.0)


func _death_anim_for_pos(pos: Vector3) -> String:
	var u: float = pos.dot(_BLEACHER_RIGHT)
	if u < -0.5:
		return "death_window"
	if u > 0.9:
		return "death_left"
	return "death_fan"


func _aim_deg_for_pos(pos: Vector3, arc: Array) -> float:
	if arc.is_empty():
		return -20.0
	var closest := arc.duplicate()
	closest.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return pos.distance_to(a["pos"]) < pos.distance_to(b["pos"])
	)
	if closest.size() >= 2:
		return (float(closest[0]["deg"]) + float(closest[1]["deg"])) * 0.5
	return float(closest[0]["deg"])


func _spawn_crate(seat_idx: int, seat_pos: Vector3, custom_pos, custom_yaw: float, crate_scale: Vector3) -> void:
	var src := get_node_or_null(_CRATE_PATH) as Node3D
	if src == null:
		return
	var dup := src.duplicate() as Node3D
	dup.name = "MPGMCrate%d" % seat_idx
	src.get_parent().add_child(dup)
	dup.visible = true
	if custom_pos is Vector3:
		dup.global_position = custom_pos as Vector3
		dup.global_rotation = Vector3(0.0, deg_to_rad(custom_yaw), 0.0)
	else:
		dup.global_position = seat_pos + _mpgm_crate_offset
	if crate_scale != Vector3.ONE:
		dup.scale = crate_scale
	if mpgm_wide_mode:
		for ch in dup.find_children("*", "GeometryInstance3D", true, false):
			(ch as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if dup is GeometryInstance3D:
			(dup as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _find_trolley() -> Node:
	var t := get_node_or_null("trolley gun main parent/trolley gun manager")
	if t != null:
		return t
	for c in find_children("*", "", true, false):
		if c.get("rot_by_seat_index_array") != null:
			return c
	return null


func spawn_players():
	_unlock_spawners(self)
	_setup_seats()
	super()
	if not multiplayer.is_server():
		return
	var want: int = _target_count()
	if want <= 4:
		return
	var use_bleacher: bool = want > 8
	var idx: int = 0
	for pid in PlayerManager.player_presences.keys():
		if player_characters.has(pid) and is_instance_valid(player_characters[pid]):
			var p = player_characters[pid]
			var anim: String = _mpgm_death_anims[idx] if idx < _mpgm_death_anims.size() else "death_window"
			var fin: String = _mpgm_finish_anims[idx] if idx < _mpgm_finish_anims.size() else ""
			var is_up: bool = _mpgm_seat_is_upper[idx] if idx < _mpgm_seat_is_upper.size() else false
			if use_bleacher:
				_mpgm_trim_smoke_particles(p)
			if p.has_method("zz_mpgm_style_seat_rpc"):
				p.zz_mpgm_style_seat_rpc.rpc(anim, use_bleacher, idx, fin, is_up)
		idx += 1


static func _mpgm_trim_smoke_particles(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is GPUParticles3D:
			var gp := cur as GPUParticles3D
			if not gp.has_meta(&"_mpgm_smoke_trimmed") and gp.amount > 12:
				gp.set_meta(&"_mpgm_smoke_trimmed", true)
				if gp.fixed_fps == 0 or gp.fixed_fps > 30:
					gp.fixed_fps = 30
		for ch in cur.get_children():
			stack.append(ch)


func mpgm_prepare_round_end_scoring() -> void:
	if player_scores.size() > 4:
		set_meta(&"mpgm_smoke_ranked", true)


func mpgm_override_final_scores(raw_scores: Dictionary) -> Dictionary:
	var total: int = player_scores.size() if not player_scores.is_empty() else raw_scores.size()
	if total <= 4:
		return raw_scores
	var out: Dictionary = {}
	for id in player_scores.keys():
		out[id] = 0
	for raw_k in raw_scores.keys():
		if not out.has(raw_k):
			out[raw_k] = 0
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	for j in range(finished_players.size()):
		var p = finished_players[j]
		if p == null or not is_instance_valid(p) or p.player_presence == null:
			continue
		var pid: int = int(p.player_presence.network_id)
		var base_sc: int = int(sb.call("ranked_score_1based", j + 1, total)) if sb != null else maxi(1, total - j)
		var bonus: int = 1 if j == 0 else 0
		if sb != null:
			out[pid] = int(sb.call("cap_with_bonus", base_sc, bonus, total))
		else:
			var hard_cap: int = ((total - 1) if total <= 8 else 8) + 1
			out[pid] = mini(hard_cap, base_sc + bonus)
	player_scores.clear()
	for ok in out.keys():
		player_scores[int(ok)] = int(out[ok])
	set_meta(&"mpgm_scores_balanced", true)
	return out
