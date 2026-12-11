extends "res://minigames/green_pea/scripts/green_pea.gd"

## 4-12P compatibility override for GreenPea (餐桌礼仪 / 吃豆子).
## - <= 8P: Preserves Overtime single-table layout, shelves, single coach, and camera completely unchanged.
## - 9-12P (V-Shaped Dual-Table Mode): Widens warehouse walls horizontally, removes mid-back side shelves
##   while preserving back-door flanking shelves and foreground corner shelves/props, places 2 compact
##   V-angled 8-seat tables (strictly 16 seats max, ~0.5m front inner gap, -20/+20 deg rear flare),
##   deploys synchronized dual vanilla supervisors with parallel per-table execution, raises camera to
##   ~38 deg overhead, and highlights the local player's plate and nametag for rear-row readability.

var mpgm_owns_spawns: bool = true

const _EXTRA_Z_SLOTS: Array[float] = [
	0.28, -2.15,
	-1.44, -0.22,
	0.80, 1.85,
]

# Tunable 9-12P V-shaped dual-table layout & camera constants (only active when playerCount > 8)
const V_MAX_DUAL_SEATS: int = 16
const V_ANGLE_DEG: float = 20.5                 # Left table flares -20.5 deg left toward rear; Right table +20.5 deg right
const V_FRONT_INNER_GAP: float = 0.54           # ~0.4m-0.6m tight gap between front-inner chair backs
const V_TABLE_SCALE: float = 0.96               # Keep chair/prop proportion natural without squeezing seats
const V_TABLE_WIDTH_SCALE: float = 1.00         # Keep vanilla table width so opposing plates never overlap
const V_TABLE_Z_SCALE: float = 1.25             # Extended table length matching ~15% wider row spacing
const V_ROW_Z_LOCAL: Array[float] = [2.52, 0.84, -0.84, -2.52] # 1.68m longitudinal step to keep rear plates visible
const V_TABLE_CENTER_Z: float = 0.90            # Baseline global Z for both V-tables
const V_ROOM_SCALE_X: float = 1.74              # Horizontal warehouse expansion for full-width V-tables & clear aisles
const V_COACH_Z_SHIFT: float = -0.38            # Pull each coach slightly back from row 4
const V_BACK_SHELF_X: float = 4.75              # Symmetric shelves behind Left & Right coaches
const V_FRONT_SHELF_X: float = 7.05             # Foreground left/right corner shelves
const V_FRONT_SHELF_Z: float = 1.95
const V_CAM_POS: Vector3 = Vector3(0.0, 7.45, 7.35)
const V_CAM_PITCH_DEG: float = 40.0             # 35-40 deg downward pitch
const V_CAM_BASE_RIG_PITCH_DEG: float = 20.801  # Vanilla camera parent pitch animated by anim_camera sway
const V_CAM_FOV: float = 54.0                   # 50-56 deg vertical FOV
const V_LIGHT_RANGE_MULT: float = 1.70          # Widen ceiling lights for widened V-table room

var _mpgm_seat_z: Array[float] = []
var _mpgm_seat_sides: Array[int] = []           # -1 = left of its table, +1 = right of its table
var _mpgm_seat_tables: Dictionary = {}          # seat_idx -> 0 (left table) or 1 (right table)
var _mpgm_vanilla_seats: Array[Dictionary] = [] # [{idx, side, z}, ...] captured before dual rewrite
var _mpgm_dead_order: Array[int] = []
var _mpgm_seats_done: bool = false
var _mpgm_coach_2: GreenPeaCoach = null
var _mpgm_coach_handler_2: GreenPeaCoachHandler = null
var _mpgm_v_table_transforms: Array[Transform3D] = []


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
	_setup_seats()
	super._ready()


func _setup_seats() -> void:
	if _mpgm_seats_done:
		return
	if player_spawn_positions == null:
		return
	var want: int = _target_count()
	var base: int = player_spawn_positions.get_child_count()
	if base != 4:
		_mpgm_seats_done = true
		return
	if want <= 4:
		_mpgm_seats_done = true
		return
	if want <= 8:
		_setup_single_table_seats(base, want)
	else:
		_setup_dual_table_seats(base, want)
	_mpgm_seats_done = true


func _setup_single_table_seats(base: int, want: int) -> void:
	_mpgm_seat_z.clear()
	_mpgm_seat_sides.clear()
	_mpgm_seat_tables.clear()
	for i in range(base):
		var m := player_spawn_positions.get_child(i) as Node3D
		_mpgm_seat_z.append(m.position.z)
		_mpgm_seat_sides.append(-1 if m.position.x < 0.0 else 1)

	var left_src: Node3D = null
	var right_src: Node3D = null
	for i in range(base):
		var m := player_spawn_positions.get_child(i) as Node3D
		if m.position.x < 0.0 and left_src == null:
			left_src = m
		elif m.position.x >= 0.0 and right_src == null:
			right_src = m
	if left_src == null or right_src == null:
		return

	var z_right_bias: float = right_src.position.z - left_src.position.z
	var added_pairs: Array[Vector2] = []
	for z_base in _EXTRA_Z_SLOTS:
		var side_specs: Array = [
			[left_src, z_base],
			[right_src, z_base + z_right_bias],
		]
		var left_added_z: float = z_base
		var right_added_z: float = z_base + z_right_bias
		var pair_added: bool = false
		for spec in side_specs:
			if _mpgm_seat_z.size() >= want:
				break
			var src: Node3D = spec[0] as Node3D
			var target_z: float = float(spec[1])
			var dup := src.duplicate() as Node3D
			dup.name = "MPGMSeat%d" % _mpgm_seat_z.size()
			player_spawn_positions.add_child(dup)
			dup.transform = src.transform
			dup.position = Vector3(src.position.x, src.position.y, target_z)
			_mpgm_seat_z.append(target_z)
			_mpgm_seat_sides.append(-1 if src == left_src else 1)
			pair_added = true
		if pair_added:
			added_pairs.append(Vector2(left_added_z, right_added_z))
		if _mpgm_seat_z.size() >= want:
			break

	_add_chairs_single(left_src, right_src, added_pairs, want)
	_adjust_camera(want)
	_extend_decals_from_spawns(base)
	_map_animations(base)
	_clear_table_cans()


func _add_chairs_single(left_src: Node3D, right_src: Node3D, pairs: Array[Vector2], want: int) -> void:
	var walls := get_node_or_null("pea dinner scene4/walls")
	if walls == null:
		return
	var chair_l := walls.get_node_or_null("chair player0") as Node3D
	var chair_r := walls.get_node_or_null("chair player3") as Node3D
	if chair_l == null or chair_r == null:
		return
	var off_l: float = chair_l.position.z - left_src.position.z
	var off_r: float = chair_r.position.z - right_src.position.z

	var z_scale: float = 0.65
	for existing_name in ["chair player0", "chair player1", "chair player2", "chair player3"]:
		var ec := walls.get_node_or_null(existing_name) as Node3D
		if ec != null:
			var eb: Basis = ec.transform.basis
			eb.z = eb.z.normalized() * z_scale
			ec.transform.basis = eb

	var idx: int = 0
	var placed_seats: int = 4
	for pz in pairs:
		var specs: Array = [
			[chair_l, pz.x + off_l],
			[chair_r, pz.y + off_r],
		]
		for spec in specs:
			if placed_seats >= want:
				break
			var src: Node3D = spec[0] as Node3D
			var d := src.duplicate() as Node3D
			d.name = "MPGMChair%d" % idx
			walls.add_child(d)
			d.transform = src.transform
			d.position = Vector3(src.position.x, src.position.y, float(spec[1]))
			idx += 1
			placed_seats += 1


func _setup_dual_table_seats(base: int, want: int) -> void:
	_mpgm_vanilla_seats.clear()
	for v in range(base):
		var vm := player_spawn_positions.get_child(v) as Node3D
		if vm != null:
			_mpgm_vanilla_seats.append({
				"idx": v,
				"side": -1 if vm.position.x < 0.0 else 1,
				"z": vm.position.z,
			})

	var scene := get_node_or_null("pea dinner scene4") as Node3D
	var walls := get_node_or_null("pea dinner scene4/walls") as Node3D
	if scene == null or walls == null:
		return

	var target_seats: int = mini(want, V_MAX_DUAL_SEATS)

	# 1. Compute V-table world transforms before scaling room walls.
	#    Around +Y, +angle swings local -Z (coach end) left (-X) and local +Z (front) inward (+X).
	var angle_rad: float = deg_to_rad(V_ANGLE_DEG)
	var chair_dx: float = 1.79
	var seat_dx: float = 1.88
	var front_inner_x: float = chair_dx + 0.68
	var front_z: float = V_ROW_Z_LOCAL[0]
	var pivot_x: float = V_FRONT_INNER_GAP * 0.5 + front_inner_x * cos(angle_rad) + front_z * sin(angle_rad)

	var t_left := Transform3D(Basis(Vector3.UP, angle_rad), Vector3(-pivot_x, 0.0, V_TABLE_CENTER_Z))
	var t_right := Transform3D(Basis(Vector3.UP, -angle_rad), Vector3(pivot_x, 0.0, V_TABLE_CENTER_Z))
	_mpgm_v_table_transforms = [t_left, t_right]

	# Capture table-top cans & scattered peas while walls still have scale 1.0.
	var table_src := walls.get_node_or_null("table") as Node3D
	var cos_peas := scene.get_node_or_null("peas on table cosmetic") as Node3D
	var cans_parent := walls.get_node_or_null("pea cans parent") as Node3D
	var boxes_parent := walls.get_node_or_null("cardboard boxes parent") as Node3D
	var table_cans: Array[Dictionary] = []
	if cans_parent != null:
		for ch in cans_parent.get_children():
			if not (ch is Node3D):
				continue
			var n3 := ch as Node3D
			var gp := n3.global_position
			if gp.y >= 1.90 and gp.y <= 2.35 and absf(gp.x) <= 1.05 and absf(gp.z) <= 2.90:
				table_cans.append({"node": n3, "gpos": gp, "grot": n3.rotation})
				n3.visible = false

	# Capture vanilla coach stool local placement BEFORE scaling walls.
	var chair_coach_src := walls.get_node_or_null("chair coach") as Node3D
	var chair_coach_pos: Vector3 = chair_coach_src.position if chair_coach_src != null else Vector3(0.098528, 1.277054, -4.074552)
	var chair_coach_rot: Vector3 = chair_coach_src.rotation if chair_coach_src != null else Vector3(0.0, deg_to_rad(90.0), 0.0)

	# 2. Rearrange shelves & clutter unstretched onto scene before widening room walls.
	_reorganize_room_for_v_layout(scene, walls, cans_parent, boxes_parent)
	walls.scale = Vector3(V_ROOM_SCALE_X, 1.0, 1.0)

	# 3. Create unscaled table roots for Table 0 (Left) & Table 1 (Right) preserving messy tabletop details.
	var chair_l := walls.get_node_or_null("chair player0") as Node3D
	var chair_r := walls.get_node_or_null("chair player3") as Node3D
	var root_l := Node3D.new()
	root_l.name = "MPGMTableRootLeft"
	scene.add_child(root_l)
	root_l.transform = t_left

	var root_r := Node3D.new()
	root_r.name = "MPGMTableRootRight"
	scene.add_child(root_r)
	root_r.transform = t_right

	if table_src != null:
		table_src.visible = false
		for root_node in [root_l, root_r]:
			var tbl := table_src.duplicate() as Node3D
			tbl.name = "MPGMTableMesh"
			root_node.add_child(tbl)
			tbl.visible = true
			tbl.position = Vector3(0.0, 2.000425 * V_TABLE_SCALE, 0.0)
			tbl.rotation = Vector3.ZERO
			tbl.scale = Vector3(V_TABLE_WIDTH_SCALE, V_TABLE_SCALE, V_TABLE_Z_SCALE)

			for can_entry in table_cans:
				var csrc: Node3D = can_entry["node"] as Node3D
				var cgp: Vector3 = can_entry["gpos"] as Vector3
				var cdup := csrc.duplicate() as Node3D
				root_node.add_child(cdup)
				cdup.visible = true
				cdup.position = Vector3(cgp.x * V_TABLE_WIDTH_SCALE, cgp.y * V_TABLE_SCALE, cgp.z * V_TABLE_Z_SCALE)
				cdup.rotation = can_entry["grot"] as Vector3
				cdup.scale = Vector3.ONE * V_TABLE_SCALE

			if cos_peas != null:
				var pdup := cos_peas.duplicate() as Node3D
				pdup.name = "MPGMTablePeas"
				root_node.add_child(pdup)
				pdup.visible = true
				var pgp: Vector3 = cos_peas.position
				pdup.position = Vector3(pgp.x * V_TABLE_WIDTH_SCALE, pgp.y * V_TABLE_SCALE, pgp.z * V_TABLE_Z_SCALE)
				pdup.rotation = cos_peas.rotation
				pdup.scale = Vector3(V_TABLE_WIDTH_SCALE, V_TABLE_SCALE, V_TABLE_Z_SCALE)

	if cos_peas != null:
		cos_peas.visible = false

	# 4. Build strictly <= 16 seats in balanced left/right alternating order from front row to back row.
	var seat_specs: Array = []
	for rz in V_ROW_Z_LOCAL:
		# Outer left on Table 0
		seat_specs.append({"table": 0, "sx": -seat_dx, "sz": rz, "syaw": -PI * 0.5, "cx": -chair_dx, "cyaw": PI, "side": -1})
		# Outer right on Table 1
		seat_specs.append({"table": 1, "sx": seat_dx, "sz": rz, "syaw": PI * 0.5, "cx": chair_dx, "cyaw": 0.0, "side": 1})
		# Inner right on Table 0
		seat_specs.append({"table": 0, "sx": seat_dx, "sz": rz, "syaw": PI * 0.5, "cx": chair_dx, "cyaw": 0.0, "side": 1})
		# Inner left on Table 1
		seat_specs.append({"table": 1, "sx": -seat_dx, "sz": rz, "syaw": -PI * 0.5, "cx": -chair_dx, "cyaw": PI, "side": -1})

	var proto := player_spawn_positions.get_child(0) as Node3D
	var proto_y: float = proto.position.y if proto != null else 0.0
	while player_spawn_positions.get_child_count() < target_seats and proto != null:
		var dup := proto.duplicate() as Node3D
		dup.name = "MPGMSeat%d" % player_spawn_positions.get_child_count()
		player_spawn_positions.add_child(dup)

	_mpgm_seat_z.clear()
	_mpgm_seat_sides.clear()
	_mpgm_seat_tables.clear()
	for existing_name in ["chair player0", "chair player1", "chair player2", "chair player3"]:
		var ec := walls.get_node_or_null(existing_name) as Node3D
		if ec != null:
			ec.visible = false

	for i in range(target_seats):
		var spec: Dictionary = seat_specs[i] as Dictionary
		var t_idx: int = int(spec["table"])
		var t_xform: Transform3D = _mpgm_v_table_transforms[t_idx]
		var root_node: Node3D = root_l if t_idx == 0 else root_r
		var sx_loc: float = float(spec["sx"])
		var sz_loc: float = float(spec["sz"])
		var syaw_loc: float = float(spec["syaw"])
		var local_side: int = int(spec["side"])

		var marker := player_spawn_positions.get_child(i) as Node3D
		var seat_world := t_xform * Transform3D(Basis(Vector3.UP, syaw_loc), Vector3(sx_loc, proto_y, sz_loc))
		marker.global_transform = seat_world
		_mpgm_seat_z.append(sz_loc)
		_mpgm_seat_sides.append(local_side)
		_mpgm_seat_tables[i] = t_idx

		var chair_src: Node3D = chair_l if local_side < 0 else chair_r
		if chair_src != null:
			var ch := chair_src.duplicate() as Node3D
			ch.name = "MPGMDualChair%d" % i
			root_node.add_child(ch)
			ch.visible = true
			ch.position = Vector3(float(spec["cx"]), 1.28 * V_TABLE_SCALE, sz_loc)
			ch.rotation = Vector3(0.0, float(spec["cyaw"]), 0.0)
			ch.scale = Vector3.ONE * V_TABLE_SCALE

	# 5. Deploy symmetric dual vanilla coaches along each V-table centerline + coach chairs.
	_deploy_dual_coaches(t_left, t_right, root_l, root_r, chair_coach_src, chair_coach_pos, chair_coach_rot)

	_adjust_camera(target_seats)
	_extend_decals_from_spawns(base)
	_map_animations(base)


func _reorganize_room_for_v_layout(scene: Node3D, walls: Node3D, cans_parent: Node3D, boxes_parent: Node3D) -> void:
	# Hide mid-back side shelves that would block outer row-4 seats & coaches.
	for hide_name in ["shelf", "shelf3_001", "chair background_001"]:
		var n := walls.get_node_or_null(hide_name) as Node3D
		if n != null:
			n.visible = false

	# Keep back-wall shelf2 beside the back door and add a symmetric right-side back shelf.
	var back_shelf := walls.get_node_or_null("shelf2") as Node3D
	var back_shift_x: float = 0.0
	if back_shelf != null:
		back_shift_x = -V_BACK_SHELF_X - back_shelf.position.x
		var bs_pos: Vector3 = back_shelf.position
		var bs_rot: Vector3 = back_shelf.rotation
		back_shelf.reparent(scene, false)
		back_shelf.position = Vector3(-V_BACK_SHELF_X, bs_pos.y, bs_pos.z)
		back_shelf.rotation = bs_rot
		back_shelf.scale = Vector3.ONE

		var back_shelf_r := back_shelf.duplicate() as Node3D
		back_shelf_r.name = "MPGMBackShelfRight"
		scene.add_child(back_shelf_r)
		back_shelf_r.position = Vector3(V_BACK_SHELF_X, bs_pos.y, bs_pos.z)
		back_shelf_r.rotation = Vector3(bs_rot.x, -bs_rot.y, bs_rot.z)
		back_shelf_r.scale = Vector3.ONE

	# Keep foreground-right shelf3 & mirror foreground-left shelf symmetrically.
	var front_shelf := walls.get_node_or_null("shelf3") as Node3D
	if front_shelf != null:
		var fs_rot: Vector3 = front_shelf.rotation
		front_shelf.reparent(scene, false)
		front_shelf.position = Vector3(V_FRONT_SHELF_X, 0.0, V_FRONT_SHELF_Z)
		front_shelf.rotation = fs_rot
		front_shelf.scale = Vector3.ONE

		var front_shelf_l := front_shelf.duplicate() as Node3D
		front_shelf_l.name = "MPGMFrontShelfLeft"
		scene.add_child(front_shelf_l)
		front_shelf_l.position = Vector3(-V_FRONT_SHELF_X, 0.0, V_FRONT_SHELF_Z)
		front_shelf_l.rotation = Vector3(fs_rot.x, -fs_rot.y, fs_rot.z)
		front_shelf_l.scale = Vector3.ONE

	# Reposition background chairs cleanly into widened corners.
	for bg_name in ["chair background", "chair background_002", "chair background_003"]:
		var bg := walls.get_node_or_null(bg_name) as Node3D
		if bg != null:
			var gp := bg.global_position
			var rot := bg.rotation
			bg.reparent(scene, false)
			bg.position = Vector3(gp.x * V_ROOM_SCALE_X, gp.y, gp.z)
			bg.rotation = rot
			bg.scale = Vector3.ONE

	# Filter cardboard boxes: hide mid-back shelf clutter, keep back-wall & foreground corner crates unstretched.
	var front_shift_z: float = V_FRONT_SHELF_Z - 4.114
	if boxes_parent != null:
		for ch in boxes_parent.get_children().duplicate():
			if not (ch is Node3D):
				continue
			var n3 := ch as Node3D
			var gp := n3.global_position
			var rot := n3.rotation
			if (gp.z > -4.8 and gp.z < 2.2) or (gp.z >= 2.2 and absf(gp.x) < 3.2):
				n3.visible = false
				continue
			n3.reparent(scene, false)
			if gp.z <= -5.8 and gp.x < -0.5:
				n3.position = Vector3(gp.x + back_shift_x, gp.y, gp.z)
			elif gp.x > 0.0:
				n3.position = Vector3(gp.x + (V_FRONT_SHELF_X - 4.4), gp.y, gp.z + front_shift_z)
			else:
				n3.position = Vector3(gp.x - (V_FRONT_SHELF_X - 4.4), gp.y, gp.z + front_shift_z)
			n3.rotation = rot
			n3.scale = Vector3.ONE

	# Filter pea cans: hide side-shelf cans, mirror back-shelf cans onto both back shelves, shift foreground cans.
	if cans_parent != null:
		for ch in cans_parent.get_children().duplicate():
			if not (ch is Node3D) or not (ch as Node3D).visible:
				continue
			var n3 := ch as Node3D
			var gp := n3.global_position
			var rot := n3.rotation
			if gp.z <= -6.0 and gp.x < 0.3:
				n3.reparent(scene, false)
				n3.position = Vector3(gp.x + back_shift_x, gp.y, gp.z)
				n3.rotation = rot
				n3.scale = Vector3.ONE
				var c_mir := n3.duplicate() as Node3D
				scene.add_child(c_mir)
				c_mir.position = Vector3(-n3.position.x, gp.y, gp.z)
				c_mir.rotation = Vector3(rot.x, -rot.y, rot.z)
				c_mir.scale = Vector3.ONE
			elif gp.z > 2.2 and absf(gp.x) > 3.2:
				n3.reparent(scene, false)
				var shift_x: float = (V_FRONT_SHELF_X - 4.4) if gp.x > 0.0 else -(V_FRONT_SHELF_X - 4.4)
				n3.position = Vector3(gp.x + shift_x, gp.y, gp.z + front_shift_z)
				n3.rotation = rot
				n3.scale = Vector3.ONE
			elif absf(gp.x) > 2.6 and gp.z > -4.8 and gp.z < 2.9:
				n3.visible = false
			else:
				n3.reparent(scene, false)
				n3.position = Vector3(gp.x * 1.15, gp.y, gp.z)
				n3.rotation = rot
				n3.scale = Vector3.ONE


static func _remap_coach_child_refs(src: GreenPeaCoach, dst: GreenPeaCoach) -> void:
	for prop in [
		"anim_coach",
		"anim_tree_coach",
		"anim_deagle_slide",
		"anim_gun_fire",
		"speaker_ready_up",
		"speaker_drone",
		"speaker_shoot",
		"speaker_slide_release",
		"speaker_newspaper",
	]:
		var ref = src.get(prop)
		if ref is Node and is_instance_valid(ref):
			var rel: NodePath = src.get_path_to(ref as Node)
			if not rel.is_empty():
				var resolved := dst.get_node_or_null(rel)
				if resolved != null:
					dst.set(prop, resolved)
	if dst.anim_tree_coach != null and dst.anim_coach != null:
		dst.anim_tree_coach.anim_player = dst.anim_tree_coach.get_path_to(dst.anim_coach)
		dst.anim_tree_coach.active = true
		dst.anim_tree_coach.set("parameters/reading blend/blend_amount", 0.0)
		dst.anim_coach.play("coach_reading_newspaper_idle_2")


func _deploy_dual_coaches(
		t_left: Transform3D,
		t_right: Transform3D,
		root_l: Node3D,
		root_r: Node3D,
		chair_coach_src: Node3D,
		chair_coach_pos: Vector3,
		chair_coach_rot: Vector3) -> void:
	var coach_1: GreenPeaCoach = (coach_handler.coach if coach_handler != null else null) as GreenPeaCoach
	if coach_1 == null:
		coach_1 = get_node_or_null("coach") as GreenPeaCoach
	if coach_1 == null:
		return

	var orig_coach_xform: Transform3D = coach_1.global_transform.orthonormalized()
	var c1_xform := t_left * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, V_COACH_Z_SHIFT)) * orig_coach_xform
	var c2_xform := t_right * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, V_COACH_Z_SHIFT)) * orig_coach_xform

	coach_1.global_transform = c1_xform
	if coach_1.has_method("mpgm_set_base_yaw"):
		coach_1.call("mpgm_set_base_yaw", coach_1.rotation.y)

	if chair_coach_src != null:
		chair_coach_src.visible = false
		for spec in [[root_l, "MPGMChairCoachLeft"], [root_r, "MPGMChairCoachRight"]]:
			var cc := chair_coach_src.duplicate() as Node3D
			cc.name = str(spec[1])
			(spec[0] as Node3D).add_child(cc)
			cc.visible = true
			cc.position = chair_coach_pos + Vector3(0.0, 0.0, V_COACH_Z_SHIFT)
			cc.rotation = chair_coach_rot
			cc.scale = Vector3.ONE

	var coach_2 := coach_1.duplicate() as GreenPeaCoach
	if coach_2 != null:
		coach_2.name = "MPGMCoachRight"
		coach_1.get_parent().add_child(coach_2)
		_remap_coach_child_refs(coach_1, coach_2)
		coach_2.global_transform = c2_xform
		if coach_2.has_method("mpgm_set_base_yaw"):
			coach_2.call("mpgm_set_base_yaw", coach_2.rotation.y)
		coach_2.shaker_camera = coach_1.shaker_camera
		coach_2.player_spawn_parent = coach_1.player_spawn_parent
		coach_2.decals_by_seat_index = coach_1.decals_by_seat_index
		if coach_2.has_method("mpgm_configure_secondary"):
			coach_2.call("mpgm_configure_secondary", true)
		_mpgm_coach_2 = coach_2

		if coach_handler != null:
			var seats_t0: Dictionary = {}
			var seats_t1: Dictionary = {}
			for s_idx in _mpgm_seat_tables.keys():
				if int(_mpgm_seat_tables[s_idx]) == 1:
					seats_t1[int(s_idx)] = true
				else:
					seats_t0[int(s_idx)] = true

			if coach_handler.has_method("mpgm_rebind_independent"):
				coach_handler.call("mpgm_rebind_independent", coach_1, seats_t0)
			if coach_handler.has_method("mpgm_apply_dual_balance"):
				coach_handler.call("mpgm_apply_dual_balance")

			var ch_2 := coach_handler.duplicate() as GreenPeaCoachHandler
			if ch_2 != null:
				ch_2.name = "MPGMCoachHandlerRight"
				ch_2.coach = coach_2
				var t2 := ch_2.get_node_or_null("Timer") as Timer
				if t2 != null:
					for conn in t2.timeout.get_connections():
						t2.timeout.disconnect(conn["callable"])
				coach_handler.get_parent().add_child(ch_2)
				if ch_2.has_method("mpgm_rebind_independent"):
					ch_2.call("mpgm_rebind_independent", coach_2, seats_t1)
				if ch_2.has_method("mpgm_apply_dual_balance"):
					ch_2.call("mpgm_apply_dual_balance")
				coach_handler.set("mpgm_peer_handler", ch_2)
				_mpgm_coach_handler_2 = ch_2


func _adjust_camera(want: int) -> void:
	if camera == null or not is_instance_valid(camera):
		return
	if want <= 4:
		return
	var rig := camera.get_parent().get_parent() as Node3D
	if rig != null:
		if want <= 8:
			rig.position += rig.transform.basis.z * 1.4
		else:
			rig.position = V_CAM_POS
			# Apply pitch delta on Camera3D because anim_camera sway drives camera parent around -20.8 deg.
			camera.rotation_degrees.x = -(V_CAM_PITCH_DEG - V_CAM_BASE_RIG_PITCH_DEG)
			var lp := get_node_or_null("light parent")
			if lp != null:
				for lc in lp.get_children():
					if lc is OmniLight3D:
						(lc as OmniLight3D).omni_range *= V_LIGHT_RANGE_MULT
						(lc as OmniLight3D).light_energy *= 1.15
	camera.fov = 49.0 if want <= 8 else V_CAM_FOV


func _extend_decals_from_spawns(base: int) -> void:
	var coach = coach_handler.coach if coach_handler != null else null
	if coach == null or coach.decals_by_seat_index == null:
		return
	var arr: Array = coach.decals_by_seat_index
	if arr.size() != base:
		return
	var want: int = _mpgm_seat_z.size()
	if want > 8:
		var angle_rad: float = deg_to_rad(V_ANGLE_DEG)
		var templates: Array = arr.duplicate()
		var left_v: int = 0
		var right_v: int = 1 if base > 1 else 0
		for vs in _mpgm_vanilla_seats:
			if int(vs["side"]) < 0:
				left_v = int(vs["idx"])
				break
		for vs in _mpgm_vanilla_seats:
			if int(vs["side"]) > 0:
				right_v = int(vs["idx"])
				break
		for i in range(want):
			var sp := player_spawn_positions.get_child(i) as Node3D
			var side: int = _mpgm_seat_sides[i]
			var t_idx: int = int(_mpgm_seat_tables.get(i, 0))
			var t_yaw: float = angle_rad if t_idx == 0 else -angle_rad
			var v: int = left_v if side < 0 else right_v
			if i < base:
				var d0 := arr[i] as Node3D
				if d0 != null and is_instance_valid(d0):
					d0.global_position = Vector3(sp.global_position.x, d0.global_position.y, sp.global_position.z)
					d0.rotation = Vector3(0.0, t_yaw + (0.0 if side < 0 else -PI), 0.0)
					d0.visible = false
			else:
				var src := templates[v] as Node3D
				if src == null or not is_instance_valid(src):
					arr.append(null)
					continue
				var dup := src.duplicate() as Node3D
				src.get_parent().add_child(dup)
				dup.name = "MPGMDecals%d" % i
				dup.global_position = Vector3(sp.global_position.x, src.global_position.y, sp.global_position.z)
				dup.rotation = Vector3(0.0, t_yaw + (0.0 if side < 0 else -PI), 0.0)
				dup.visible = false
				arr.append(dup)
		if _mpgm_coach_2 != null:
			_mpgm_coach_2.decals_by_seat_index = arr
		return

	for i in range(base, want):
		var v: int = _nearest_vanilla(i, base)
		var src = arr[v]
		if src == null or not is_instance_valid(src):
			arr.append(null)
			continue
		var d := (src as Node3D).duplicate() as Node3D
		src.get_parent().add_child(d)
		d.name = "MPGMDecals%d" % i
		d.transform = (src as Node3D).transform
		d.position = (src as Node3D).position + Vector3(0.0, 0.0, _mpgm_seat_z[i] - _mpgm_seat_z[v])
		d.visible = false
		arr.append(d)


func _nearest_vanilla_local(side: int, sz_loc: float) -> int:
	var best: int = -1
	var best_d: float = INF
	for vs in _mpgm_vanilla_seats:
		if int(vs["side"]) != side:
			continue
		var d: float = absf(float(vs["z"]) - sz_loc)
		if d < best_d:
			best_d = d
			best = int(vs["idx"])
	if best >= 0:
		return best
	var is_front_half: bool = sz_loc > 0.0
	if side < 0:
		return 0 if is_front_half else 2
	return 1 if is_front_half else 3


func _map_animations(base: int) -> void:
	var coach = coach_handler.coach if coach_handler != null else null
	if coach == null:
		return
	var table: Array = []
	var want: int = _mpgm_seat_z.size()
	for i in range(want):
		if want > 8:
			# Map each seat in its OWN table's local space to vanilla coach_shoot_position_0..3.
			table.append(_nearest_vanilla_local(_mpgm_seat_sides[i], _mpgm_seat_z[i]))
		else:
			table.append(i if i < base else _nearest_vanilla(i, base))

	var targets: Array = [coach]
	if _mpgm_coach_2 != null:
		targets.append(_mpgm_coach_2)
	for tgt in targets:
		if tgt.has_method("register_mpgm_animations"):
			tgt.call("register_mpgm_animations", table)


func _nearest_vanilla(seat: int, base: int) -> int:
	var mine := player_spawn_positions.get_child(seat) as Node3D
	var best: int = 0
	var best_d: float = INF
	for v in range(base):
		var vm := player_spawn_positions.get_child(v) as Node3D
		if signf(vm.position.x) != signf(mine.position.x):
			continue
		var d := absf(vm.position.z - mine.position.z)
		if d < best_d:
			best_d = d
			best = v
	return best


func _clear_table_cans() -> void:
	var scene := get_node_or_null("pea dinner scene4")
	if scene == null:
		return
	var table := scene.find_child("table", true, false) as MeshInstance3D
	if table == null or table.mesh == null:
		return
	var tb: AABB = table.global_transform * table.mesh.get_aabb()
	for m in scene.find_children("pea can*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if mi.mesh == null:
			continue
		var c: Vector3 = (mi.global_transform * mi.mesh.get_aabb()).get_center()
		if c.y >= tb.end.y - 0.10 and c.x >= tb.position.x and c.x <= tb.end.x and c.z >= tb.position.z and c.z <= tb.end.z:
			mi.visible = false


func _partition_dual_coaches() -> void:
	if _mpgm_coach_handler_2 == null or coach_handler == null:
		return
	if player_characters is Dictionary and not player_characters.is_empty():
		coach_handler.set_players(player_characters)


func spawn_players():
	_unlock_spawners(self)
	_setup_seats()
	super()
	if _target_count() > 8:
		_partition_dual_coaches()
		zz_mpgm_style_dual_players_rpc.rpc(V_TABLE_SCALE)


func _on_countdown_started():
	_partition_dual_coaches()
	super()
	if _mpgm_coach_handler_2 != null and multiplayer.is_server():
		_mpgm_coach_handler_2.start_reading_rpc.rpc()


func _on_countdown_tick(time_left: int):
	super(time_left)
	if time_left == 1 and _mpgm_coach_handler_2 != null and multiplayer.is_server():
		_mpgm_coach_handler_2.stop_reading_fakeout_rpc.rpc()


func _on_countdown_expired():
	_partition_dual_coaches()
	super()
	if _mpgm_coach_handler_2 != null and multiplayer.is_server():
		_mpgm_coach_handler_2.activate()


@rpc("authority", "call_local", "reliable")
func zz_mpgm_style_dual_players_rpc(dual_scale: float) -> void:
	_apply_dual_player_style(dual_scale)


func _apply_dual_player_style(dual_scale: float) -> void:
	var container: Node = get("player_spawn_parent") as Node
	if container == null:
		container = get_node_or_null("Networked/Players")
	if container == null:
		container = get_node_or_null("Players")
	var list: Array = []
	if container != null and is_instance_valid(container):
		list = container.get_children()
	elif player_characters is Dictionary and not player_characters.is_empty():
		list = player_characters.values()

	var local_peer_id: int = multiplayer.get_unique_id() if multiplayer != null else 1
	var styled: int = 0
	for ch in list:
		if not (ch is Node3D):
			continue
		var p3 := ch as Node3D
		var presence = p3.get("player_presence")
		var pid: int = int(presence.network_id) if presence != null else -1
		var is_local: bool = pid > 0 and pid == local_peer_id

		if not p3.has_meta(&"_mpgm_dual_styled"):
			p3.set_meta(&"_mpgm_dual_styled", true)
			# Keep player root at Vector3.ONE so Skeleton3D/PhysicalBoneSimulator3D never crashes on 10/12/12P Ready.
			var lbl := p3.get("player_name_label") as Label3D
			if lbl == null:
				lbl = p3.find_child("PlayerNameLabel", true, false) as Label3D
			if lbl != null:
				lbl.scale *= clampf(dual_scale, 0.75, 0.90)
				var seat_idx: int = int(p3.get("player_seat_position")) if p3.get("player_seat_position") != null else styled
				# Stagger inner/outer and odd/even rows cleanly to prevent label overlap in 38 deg view.
				var t_idx: int = int(_mpgm_seat_tables.get(seat_idx, 0))
				var local_side: int = _mpgm_seat_sides[seat_idx] if seat_idx >= 0 and seat_idx < _mpgm_seat_sides.size() else -1
				var is_inner: bool = (t_idx == 0 and local_side > 0) or (t_idx == 1 and local_side < 0)
				var y_bump: float = (0.18 if is_inner else 0.0) + (0.14 if (int(seat_idx / 2) % 2 == 1) else 0.0)
				lbl.position.y += y_bump

		if is_local and not p3.has_meta(&"_mpgm_local_highlighted"):
			p3.set_meta(&"_mpgm_local_highlighted", true)
			_highlight_local_player(p3)
		styled += 1

	if _mpgm_coach_handler_2 != null and _mpgm_coach_2 != null and coach_handler != null and coach_handler.coach != null:
		if multiplayer != null and multiplayer.is_server() and player_characters is Dictionary and not player_characters.is_empty():
			coach_handler.set_players(player_characters)
		else:
			coach_handler.coach.players.clear()
			_mpgm_coach_2.players.clear()
			for ch in list:
				if ch != null and ch.get("player_seat_position") != null:
					if int(_mpgm_seat_tables.get(int(ch.get("player_seat_position")), 0)) == 1:
						_mpgm_coach_2.players.append(ch)
					else:
						coach_handler.coach.players.append(ch)

	var expected: int = mini(_target_count(), V_MAX_DUAL_SEATS)
	if styled < expected and is_inside_tree():
		var tree: SceneTree = get_tree()
		if tree != null:
			tree.create_timer(0.15, false).timeout.connect(func() -> void:
				if is_instance_valid(self) and is_inside_tree():
					_apply_dual_player_style(dual_scale)
			, CONNECT_ONE_SHOT)


func _highlight_local_player(p3: Node3D) -> void:
	var lbl := p3.get("player_name_label") as Label3D
	if lbl == null:
		lbl = p3.find_child("PlayerNameLabel", true, false) as Label3D
	if lbl != null:
		lbl.modulate = Color(1.0, 0.92, 0.25)
		lbl.outline_modulate = Color(0.25, 0.12, 0.0)
		lbl.pixel_size *= 1.25
		if not lbl.text.begins_with("▼ "):
			lbl.text = "▼ " + lbl.text


func _on_player_died(_network_id: int):
	if not _mpgm_dead_order.has(_network_id):
		_mpgm_dead_order.append(_network_id)
	super(_network_id)


func check_game_end():
	if finished:
		return
	if active_players.size() <= 0:
		_apply_ranked_scores()
		if _mpgm_coach_handler_2 != null:
			_mpgm_coach_handler_2.active = false
			if _mpgm_coach_handler_2.timer != null:
				_mpgm_coach_handler_2.timer.stop()
	super()


func _apply_ranked_scores() -> void:
	for k in player_scores.keys():
		player_scores[k] = 0
	var order: Array = []
	for want_half in [false, true]:
		for nid in _mpgm_dead_order:
			if finished_players.has(nid):
				continue
			if halfway_done_players.has(nid) == want_half:
				order.append(nid)
	var fin := finished_players.duplicate()
	fin.reverse()
	order.append_array(fin)
	var total_n: int = order.size()
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	var first_fin: int = int(finished_players[0]) if not finished_players.is_empty() else -1
	for i in range(total_n):
		var pid: int = int(order[i])
		var base_sc: int = i
		if total_n > 4:
			if sb != null:
				base_sc = int(sb.call("ranked_score_0based", i, total_n))
			else:
				var cap: int = (total_n - 1) if total_n <= 8 else 8
				base_sc = cap if i == total_n - 1 else mini(cap - 1, roundi(float(i) / float(maxi(1, total_n - 1)) * float(cap)))
		var bonus: int = 1 if pid == first_fin else 0
		if sb != null:
			player_scores[pid] = int(sb.call("cap_with_bonus", base_sc, bonus, total_n))
		else:
			var hard_cap: int = (maxi(1, total_n - 1) if total_n <= 4 else ((total_n - 1) if total_n <= 8 else 8)) + 1
			player_scores[pid] = mini(hard_cap, base_sc + bonus)
	set_meta(&"mpgm_scores_balanced", true)
