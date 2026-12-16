extends "res://minigames/chisel_gauntlet_multiplayer/scripts/chisel_gauntlet.gd"

## 4-12P compatibility override for ChiselGauntlet (凿刻考验).
## - <= 8P: Preserves Overtime 4-8P layout (R_8, 45 deg ring copy, single shotgun, zero pit/wall scaling).
## - 9-12P:
##   1. Expands the ring radius to fit 100%-scale consoles seamlessly edge-to-edge
##      (R_N = _DESK_FRONT_DIST + _DESK_HALF_W / tan(PI / N)), trims per-quadrant
##      side ribbon extensions, expands pit/walls/pallets/signs, and adds 360 deg ring lighting.
##   2. Preserves vanilla WorldEnvironment, light colors/energies, and SubViewport_jumbotron feed
##      rendering untouched so visual mood and CRT TV colors match the 8P mod exactly.
##   3. Instantiates an independent second ShotgunDevice (ShotgunDeviceMPGM2) so >8P
##      elimination checks two disjoint halves simultaneously (clockwise + counter-clockwise).

var mpgm_owns_spawns: bool = true

const _RING_ROTATIONS_8: Array = [
	45.0, 225.0, 135.0, -45.0,
]
const _R_8: float = 4.65
const _DESK_FRONT_DIST: float = 2.97   # Distance from button center (4.65) to console front lip (1.68)
const _DESK_HALF_W: float = 2.04       # Half-width with small clearance so adjacent inner corners never touch
const _PLAYER_RAD_VANILLA: float = 8.0
const _WALL_RAD_VANILLA: float = 8.69
const _PREVIEW_Y_OFFSET: float = 200.0

const _SEAT_ART_NODES: Array[String] = [
	"control panel alpha",
	"control panel bravo",
	"control panel charlie",
	"control panel delta",
]
const _SEAT_SIGN_NODES: Array[String] = [
	"sign_alpha",
	"sign_bravo",
	"sign_charlie",
	"sign_delta",
]

var _seats_expanded: bool = false
var _mpgm_want: int = 4
var _mpgm_delta_r: float = 0.0
var _mpgm_scale_xz: float = 1.0
var _mpgm_jumbotron_lifted: bool = false
var _mpgm_shotgun_b: ChiselGauntletShotgunHandler = null
var _mpgm_shotgun_b_vis: Node3D = null
var _mpgm_elim_waves: Array = []
var _mpgm_recorded_elims: Dictionary = {}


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
	if _mpgm_want > 8:
		_lift_jumbotron_preview()
		_setup_second_shotgun()
	_disable_non_interactive_ray_pickable()


func _disable_non_interactive_ray_pickable() -> void:
	var colliders := get_node_or_null("Colliders")
	if colliders == null:
		return
	var stack: Array[Node] = [colliders]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is CollisionObject3D:
			(cur as CollisionObject3D).input_ray_pickable = false
		for ch in cur.get_children():
			stack.append(ch)


func _setup_seats(force_want: int = -1) -> void:
	if _seats_expanded:
		return
	_seats_expanded = true

	var want: int = clampi(force_want, 2, 12) if force_want > 0 else _target_count()
	_mpgm_want = want
	if want <= 4:
		_disable_non_interactive_ray_pickable()
		return

	if want <= 8:
		_setup_seats_8(want)
	else:
		_setup_seats_9_16(want)
	_disable_non_interactive_ray_pickable()


func _setup_seats_8(want: int) -> void:
	var base_rots: Array[float] = []
	for r in player_rotations:
		base_rots.append(float(r))
	if base_rots.is_empty():
		base_rots = [0.0, 180.0, 90.0, -90.0]

	var expanded_rots: Array[float] = base_rots.duplicate()
	for angle in _RING_ROTATIONS_8:
		expanded_rots.append(float(angle))
	player_rotations = expanded_rots

	var order: Array[int] = []
	for i in clampi(want, 1, player_rotations.size()):
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		return _wrap360(player_rotations[a]) < _wrap360(player_rotations[b])
	)
	shotgun_check_order = order

	var colliders: Node3D = get_node_or_null("Colliders") as Node3D
	var desks: Array[Node3D] = []
	if colliders != null:
		for ch in colliders.get_children():
			if ch is StaticBody3D and _has_child_named(ch, "desk"):
				desks.append(ch as Node3D)

	var walls: Node3D = get_node_or_null("chisel gauntlet art2/walls") as Node3D
	var panels: Array[Node3D] = []
	var signs: Array[Node3D] = []
	if walls != null:
		for nm in _SEAT_ART_NODES:
			var n: Node3D = walls.get_node_or_null(nm) as Node3D
			if n != null:
				panels.append(n)
		for nm in _SEAT_SIGN_NODES:
			var n: Node3D = walls.get_node_or_null(nm) as Node3D
			if n != null:
				signs.append(n)

	_clone_group_rotated(colliders, desks, 45.0, "_MPGM1")
	_clone_group_rotated(walls, panels, 45.0, "_MPGM1")
	_clone_group_rotated(walls, signs, 45.0, "_MPGM1")


func _trim_panel_side_ribbons(src_mesh: Mesh, src_global_xf: Transform3D) -> ArrayMesh:
	if src_mesh == null:
		return null
	var out := ArrayMesh.new()
	var mdt := MeshDataTool.new()
	var inv_xf := src_global_xf.affine_inverse()
	for surf in range(src_mesh.get_surface_count()):
		# Surface 3 is the per-quadrant ribbon cable sweeping 90 deg to the next station.
		if surf == 3:
			continue
		if mdt.create_from_surface(src_mesh, surf) != OK:
			continue
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var mat := src_mesh.surface_get_material(surf)
		if mat != null:
			st.set_material(mat)
		var kept_tris: int = 0
		for f in range(mdt.get_face_count()):
			var i0 := mdt.get_face_vertex(f, 0)
			var i1 := mdt.get_face_vertex(f, 1)
			var i2 := mdt.get_face_vertex(f, 2)
			var w0 := src_global_xf * mdt.get_vertex(i0)
			var w1 := src_global_xf * mdt.get_vertex(i1)
			var w2 := src_global_xf * mdt.get_vertex(i2)
			# Keep only vertices belonging to the core console unit (X in [-1.98, +1.98]).
			if absf(w0.x) > 1.98 or absf(w1.x) > 1.98 or absf(w2.x) > 1.98:
				continue
			for idx in [i0, i1, i2]:
				st.set_normal(mdt.get_vertex_normal(idx))
				st.set_uv(mdt.get_vertex_uv(idx))
				st.set_uv2(mdt.get_vertex_uv2(idx))
				st.set_color(mdt.get_vertex_color(idx))
				st.add_vertex(mdt.get_vertex(idx))
			kept_tris += 1
		if kept_tris > 0:
			st.commit(out)
	if out.get_surface_count() == 0:
		return null
	var _unused = inv_xf
	return out


func _setup_seats_9_16(want: int) -> void:
	# Compute radius so 100%-scale consoles sit cleanly side-by-side even at their inner edge.
	var r_chord: float = _DESK_FRONT_DIST + (_DESK_HALF_W / tan(PI / float(want)))
	var r_trig: float = _R_8 * (sin(PI / 8.0) / sin(PI / float(want)))
	var r_n: float = maxf(r_chord, r_trig)
	var delta_r: float = r_n - _R_8
	var wall_scale_xz: float = (_PLAYER_RAD_VANILLA + delta_r + 1.50) / _WALL_RAD_VANILLA
	var delta_wall_r: float = _WALL_RAD_VANILLA * (wall_scale_xz - 1.0)
	_mpgm_scale_xz = r_n / _R_8
	_mpgm_delta_r = delta_r

	# Evenly spaced seats around 360 deg starting at 0 deg.
	var expanded_rots: Array[float] = []
	var order: Array[int] = []
	for i in range(want):
		expanded_rots.append(360.0 * float(i) / float(want))
		order.append(i)
	player_rotations = expanded_rots
	shotgun_check_order = order

	var art_root := get_node_or_null("chisel gauntlet art2") as Node3D
	var walls := get_node_or_null("chisel gauntlet art2/walls") as Node3D
	if art_root != null and walls != null:
		# Detach delta console & sign (both already aligned to 0 deg world -Z seat).
		var panel_src: Node3D = walls.get_node_or_null("control panel delta") as Node3D
		if panel_src == null:
			panel_src = walls.get_node_or_null("control panel alpha") as Node3D
		var sign_src: Node3D = walls.get_node_or_null("sign_delta") as Node3D
		if sign_src == null:
			sign_src = walls.get_node_or_null("sign_alpha") as Node3D

		var panel_proto: MeshInstance3D = null
		var panel_src_xf := Transform3D.IDENTITY
		var panel_base_yaw_corr: float = 0.0
		if panel_src != null:
			panel_src.reparent(art_root, true)
			panel_src_xf = panel_src.global_transform
			panel_base_yaw_corr = 0.0 if panel_src.name.ends_with("delta") else 90.0
			panel_proto = panel_src.duplicate() as MeshInstance3D
			if panel_proto != null and panel_proto.mesh != null:
				var ref_rot := Transform3D(Basis(Vector3.UP, deg_to_rad(panel_base_yaw_corr)), Vector3.ZERO)
				var trimmed := _trim_panel_side_ribbons(panel_proto.mesh, ref_rot * panel_src_xf)
				if trimmed != null:
					panel_proto.mesh = trimmed
			panel_src.visible = false

		var sign_proto: Node3D = null
		var sign_src_xf := Transform3D.IDENTITY
		var sign_base_yaw_corr: float = 0.0
		if sign_src != null:
			sign_src.reparent(art_root, true)
			sign_src_xf = sign_src.global_transform
			sign_base_yaw_corr = 0.0 if sign_src.name.ends_with("delta") else 90.0
			sign_proto = sign_src.duplicate() as Node3D
			sign_src.visible = false

		for nm in _SEAT_ART_NODES:
			var n: Node3D = walls.get_node_or_null(nm) as Node3D
			if n != null:
				n.visible = false
		for nm in _SEAT_SIGN_NODES:
			var n: Node3D = walls.get_node_or_null(nm) as Node3D
			if n != null:
				n.visible = false

		var jumbotron := walls.get_node_or_null("jumbotron parent") as Node3D
		if jumbotron != null:
			jumbotron.reparent(art_root, true)

		# Scale outer walls, barrels inside walls, railing, and wall lights outward beyond players.
		walls.scale = Vector3(wall_scale_xz, 1.0, wall_scale_xz)

		# Scale central pit shaft & wires slightly wider than walls (1.45x wall_scale) so they cover the central floor cutout cleanly without stretching into a black void.
		var pit_hub_scale: float = wall_scale_xz * 1.45
		for pit_name in ["control panel hole mesh", "control panel hole wires"]:
			var pit_n := art_root.get_node_or_null(pit_name) as Node3D
			if pit_n != null:
				pit_n.scale = Vector3(pit_hub_scale, 1.0, pit_hub_scale)

		# Push floor pallets out behind the outer player perimeter so they never clip consoles.
		for pal_name in ["pallet_001", "pallet_002"]:
			var pal := art_root.get_node_or_null(pal_name) as Node3D
			if pal != null:
				pal.position.x *= wall_scale_xz
				pal.position.z *= wall_scale_xz

		# Push outer walls backdrop meshes radially out past the expanded walls.
		for back_name in ["MeshInstance3D", "MeshInstance3D2", "MeshInstance3D3", "MeshInstance3D4"]:
			var bm := get_node_or_null(back_name) as Node3D
			if bm != null:
				bm.position.x *= wall_scale_xz
				bm.position.z *= wall_scale_xz

		# Clone & place 100%-scale control panel art and signs aligned directly to each seat_yaw_deg.
		for i in range(want):
			var seat_yaw_deg: float = player_rotations[i]
			var th: float = deg_to_rad(seat_yaw_deg)
			var outward := Vector3(-sin(th), 0.0, -cos(th))
			if panel_proto != null:
				var p_dup := panel_proto.duplicate() as Node3D
				p_dup.name = "MPGMControlPanel_%d" % i
				art_root.add_child(p_dup)
				p_dup.visible = true
				var spin_p: float = seat_yaw_deg + panel_base_yaw_corr
				var rot_p := Transform3D(Basis(Vector3.UP, deg_to_rad(spin_p)), Vector3.ZERO)
				var xf_p: Transform3D = rot_p * panel_src_xf
				xf_p.origin += outward * delta_r
				p_dup.global_transform = xf_p
			if sign_proto != null:
				var s_dup := sign_proto.duplicate() as Node3D
				s_dup.name = "MPGMSign_%d" % i
				art_root.add_child(s_dup)
				s_dup.visible = true
				var spin_s: float = seat_yaw_deg + sign_base_yaw_corr
				var rot_s := Transform3D(Basis(Vector3.UP, deg_to_rad(spin_s)), Vector3.ZERO)
				var xf_s: Transform3D = rot_s * sign_src_xf
				xf_s.origin += outward * delta_wall_r
				s_dup.global_transform = xf_s

	# Hide static scene button art at R_8 so no ghost buttons remain in the pit.
	var stray_btns := get_node_or_null("chisel gauntlet art_buttons1") as Node3D
	if stray_btns != null:
		stray_btns.visible = false

	# Replace 4 desk colliders with want 100%-scale clones pushed radially outward by delta_r.
	var colliders := get_node_or_null("Colliders") as Node3D
	if colliders != null:
		var desks: Array[Node3D] = []
		for ch in colliders.get_children():
			if ch is StaticBody3D and _has_child_named(ch, "desk"):
				desks.append(ch as Node3D)
		if not desks.is_empty():
			var proto_desk: Node3D = desks[0]
			for d in desks:
				for sub in d.get_children():
					if sub is CollisionShape3D:
						(sub as CollisionShape3D).disabled = true
			for i in range(want):
				var seat_yaw_deg: float = player_rotations[i]
				var th: float = deg_to_rad(seat_yaw_deg)
				var outward := Vector3(-sin(th), 0.0, -cos(th))
				var dup := proto_desk.duplicate() as Node3D
				dup.name = "MPGMDeskCollider_%d" % i
				colliders.add_child(dup)
				for sub in dup.get_children():
					if sub is CollisionShape3D:
						(sub as CollisionShape3D).disabled = false
				dup.global_rotation_degrees = Vector3(0.0, seat_yaw_deg + 180.0, 0.0)
				dup.global_position = outward * delta_r

	# Widen existing light range to reach the expanded ring without altering colors, energies, or WorldEnvironment.
	_expand_lighting(r_n, _mpgm_scale_xz)

	# Scale spectate camera distance cleanly to match expanded ring without clipping walls.
	var spectate_cam := get_node_or_null("DeadLobby/SubViewport/CameraPivot/Camera3D") as Node3D
	if spectate_cam != null:
		var cam_scale: float = minf(_mpgm_scale_xz, wall_scale_xz * 0.85)
		spectate_cam.position.x *= cam_scale
		spectate_cam.position.z *= cam_scale


func _expand_lighting(r_n: float, scale_xz: float) -> void:
	# Online multiplayer renders lighting from each client's local ChiselGauntletPlayer/Lights node;
	# only LocalMultiplayer/Lights (splitscreen) lives on the scene root.
	var lroot := get_node_or_null("LocalMultiplayer/Lights") as Node3D
	if lroot == null:
		return
	for ch in lroot.get_children():
		if ch is OmniLight3D:
			var ol := ch as OmniLight3D
			ol.omni_range = maxf(ol.omni_range * scale_xz, r_n * 2.5)


func _lift_jumbotron_preview() -> void:
	if _mpgm_jumbotron_lifted:
		return
	_mpgm_jumbotron_lifted = true
	# Lift preview subviewport nodes + backdrop cleanly above expanded walls (max_y ~50m) without altering layers/masks/colors.
	var vp := get_node_or_null("SubViewport_jumbotron feed") as Node
	if vp != null:
		for rel in ["jumbotron feed screens", "light_jumbotron feed", "camera parent jumbotron feed"]:
			var n := vp.get_node_or_null(rel) as Node3D
			if n != null:
				n.position.y += _PREVIEW_Y_OFFSET
	var backdrop := get_node_or_null("MeshInstance3D5") as Node3D
	if backdrop != null:
		backdrop.position.y += _PREVIEW_Y_OFFSET


func _setup_second_shotgun() -> void:
	var sg_a := get_node_or_null("ShotgunDevice") as ChiselGauntletShotgunHandler
	var vis_a := get_node_or_null("ShotgunDevice new") as Node3D
	if sg_a == null or vis_a == null or _mpgm_shotgun_b != null:
		return

	var vis_b := vis_a.duplicate() as Node3D
	vis_b.name = "ShotgunDevice new MPGM2"
	add_child(vis_b)
	var inner_frame := vis_b.get_node_or_null("jumbotron inner frame") as Node3D
	if inner_frame != null:
		inner_frame.visible = false
	var rot_b := vis_b.get_node_or_null("shotgun device tweener rotator") as Node3D
	if rot_b != null:
		rot_b.position.y -= 0.42
		# sg_b._ready() applies the initial -45 deg rotation once on add_child; start rot_b at 0 so it matches sg_a (-45 deg).
		rot_b.rotation_degrees.y = 0.0
	vis_b.visible = false

	var sg_b := sg_a.duplicate() as ChiselGauntletShotgunHandler
	sg_b.name = "ShotgunDeviceMPGM2"
	sg_b.set("root_node", self)
	sg_b.game_instance = self
	sg_b.anim_device = vis_b.get_node_or_null("anim_shotgun device mechanism new") as AnimationPlayer
	sg_b.anim_shotgun = vis_b.get_node_or_null("anim_shotgun device firing new") as AnimationPlayer
	sg_b.device_rotation_parent = rot_b
	add_child(sg_b)
	sg_b.traffic_light_indicator_green = vis_b.get_node_or_null(
		"shotgun device tweener rotator/shotgun device main parent/shotgun device main pivot/shotgun device traffic main light indicator/traffic light parent green"
	) as MeshInstance3D
	sg_b.traffic_light_indicator_red = vis_b.get_node_or_null(
		"shotgun device tweener rotator/shotgun device main parent/shotgun device main pivot/shotgun device traffic main light indicator/traffic light parent red"
	) as MeshInstance3D
	sg_b.smoke_particle_spawn_pos = vis_b.get_node_or_null(
		"shotgun device tweener rotator/shotgun device main parent/shotgun device main pivot/shotgun device chassis main parent/shotgun device chassis sub parent/shotgun device chassis/shotgun device firearm pivot/smoke particle spawn pos"
	) as Node3D

	var new_inds: Array[MeshInstance3D] = []
	for ind in sg_a.indicators:
		if ind != null and is_instance_valid(ind) and vis_a.is_ancestor_of(ind):
			var rel := vis_a.get_path_to(ind)
			var mapped := vis_b.get_node_or_null(rel) as MeshInstance3D
			if mapped != null:
				new_inds.append(mapped)
	sg_b.indicators = new_inds

	var new_fire_spk: Array[AudioStreamPlayer3D] = []
	for spk in sg_a.speakers_shotgun_fire:
		if spk != null and is_instance_valid(spk) and vis_a.is_ancestor_of(spk):
			var rel := vis_a.get_path_to(spk)
			var mapped := vis_b.get_node_or_null(rel) as AudioStreamPlayer3D
			if mapped != null:
				new_fire_spk.append(mapped)
	sg_b.speakers_shotgun_fire = new_fire_spk

	var spk_parent := get_node_or_null("speakers") as Node3D
	if spk_parent != null:
		var spk_b_holder := Node3D.new()
		spk_b_holder.name = "speakers_mpgm2"
		add_child(spk_b_holder)
		for prop in [
			"speaker_device_fold_into_holster",
			"speaker_device_fold_out_of_holster",
			"speaker_device_setup_first_time",
			"speaker_device_move_fast",
			"speaker_device_move_slow",
			"speaker_device_correct",
			"speaker_device_invalid",
		]:
			var orig_s = sg_a.get(prop)
			if orig_s is AudioStreamPlayer3D and is_instance_valid(orig_s):
				var dup_s := (orig_s as AudioStreamPlayer3D).duplicate() as AudioStreamPlayer3D
				spk_b_holder.add_child(dup_s)
				sg_b.set(prop, dup_s)

	if not sg_b.eliminate_player_by_id.is_connected(_on_player_eliminated):
		sg_b.eliminate_player_by_id.connect(_on_player_eliminated)

	_mpgm_shotgun_b = sg_b
	_mpgm_shotgun_b_vis = vis_b


@rpc("authority", "call_local", "reliable")
func zz_mpgm_set_shotgun_b_visible_rpc(vis: bool) -> void:
	if _mpgm_shotgun_b_vis != null and is_instance_valid(_mpgm_shotgun_b_vis):
		_mpgm_shotgun_b_vis.visible = vis


@rpc("authority", "call_local", "reliable")
func zz_mpgm_sync_arena_rpc(want: int) -> void:
	var target: int = clampi(want, 2, 12)
	if _seats_expanded and _mpgm_want == target:
		return
	if _mpgm_want <= 4 and target > 4:
		_seats_expanded = false
		_setup_seats(target)
		if _mpgm_want > 8:
			_lift_jumbotron_preview()
			_setup_second_shotgun()


func _clone_group_rotated(parent: Node3D, sources: Array[Node3D], delta_deg: float, suffix: String) -> void:
	if parent == null or sources.is_empty():
		return
	var center := _field_transform()
	var rot := Transform3D(Basis(Vector3.UP, deg_to_rad(delta_deg)), Vector3.ZERO)
	for s in sources:
		var dup: Node3D = s.duplicate() as Node3D
		dup.name = "%s%s" % [String(s.name), suffix]
		parent.add_child(dup)
		dup.global_transform = center * rot * center.affine_inverse() * s.global_transform


func _field_transform() -> Transform3D:
	if player_spawn_node != null:
		return player_spawn_node.global_transform
	return Transform3D.IDENTITY


func _has_child_named(n: Node, needle: String) -> bool:
	for ch in n.get_children():
		if ch is Node3D and String(ch.name).to_lower().contains(needle):
			return true
	return false


func _wrap360(a: float) -> float:
	return fposmod(a, 360.0)


func spawn_players():
	_mpgm_elim_waves.clear()
	_mpgm_recorded_elims.clear()
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		zz_mpgm_sync_arena_rpc.rpc(_mpgm_want)
	var need: int = _target_count()
	if spectate_positions.size() > 0 and spectate_positions.size() < need:
		var orig: Array = spectate_positions.duplicate()
		var idx: int = 0
		while spectate_positions.size() < need:
			spectate_positions.append(orig[idx % orig.size()])
			idx += 1
	super()
	if _mpgm_delta_r > 0.001 and multiplayer.is_server():
		for p in players.values():
			if is_instance_valid(p) and p.has_method("zz_mpgm_set_radial_offset_rpc"):
				p.zz_mpgm_set_radial_offset_rpc.rpc(_mpgm_delta_r)


func check_game_end():
	var wave: Array[int] = []
	if eliminate_players is Dictionary:
		for raw_nid in (eliminate_players as Dictionary).keys():
			var nid: int = int(raw_nid)
			if not _mpgm_recorded_elims.has(nid):
				_mpgm_recorded_elims[nid] = true
				wave.append(nid)
	if not wave.is_empty():
		_mpgm_elim_waves.append(wave)
	super()
	if active_players.size() > 1:
		for k in player_scores.keys():
			player_scores[k] = maxi(0, int(player_scores[k]))


func mpgm_override_final_scores(_raw_scores: Dictionary) -> Dictionary:
	for k in player_scores.keys():
		player_scores[k] = 0

	var waves: Array = _mpgm_elim_waves.duplicate()
	var survivors: Array[int] = []
	for raw_nid in active_players.keys():
		var nid: int = int(raw_nid)
		if not _mpgm_recorded_elims.has(nid):
			survivors.append(nid)

	var total_ranked: int = survivors.size()
	for w in waves:
		total_ranked += (w as Array).size()

	if total_ranked <= 0:
		set_meta(&"mpgm_scores_balanced", true)
		return player_scores

	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	var rank_offset: int = 0
	for wi in range(waves.size()):
		var w: Array = waves[wi] as Array
		var is_last_non_survivor_wave: bool = survivors.is_empty() and wi == waves.size() - 1
		var rank_idx: int = (total_ranked - 1) if is_last_non_survivor_wave else rank_offset
		var sc: int = int(sb.call("ranked_score_0based", rank_idx, total_ranked)) if sb != null else rank_idx
		for nid in w:
			if player_scores.has(nid):
				player_scores[nid] = maxi(0, sc)
		rank_offset += w.size()

	if not survivors.is_empty():
		var win_idx: int = total_ranked - 1
		var win_sc: int = int(sb.call("ranked_score_0based", win_idx, total_ranked)) if sb != null else win_idx
		for nid in survivors:
			if player_scores.has(nid):
				player_scores[nid] = maxi(0, win_sc)

	set_meta(&"mpgm_scores_balanced", true)
	return player_scores
