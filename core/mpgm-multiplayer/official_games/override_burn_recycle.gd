extends "res://minigames/burn_recycle/scripts/burn_recycle.gd"

## 4-12P compatibility override for BurnRecycle (人工筛选):
## - <= 4P: 100% vanilla untouched (4 stations, 90 deg step, 18 slots).
## - 5-8P: Preserves Overtime 8P verbatim (8 stations at 45 deg, odd seats pushed +2.0m, 9 slots,
##         _mp8_hide_scenery() keeping floor tiles & static frames, same camera & elimination logic).
## - 9-12P: Keeps seats 0..7 on the exact Overtime 8-seat ring and places extra players 8..(N-1)
##          at opposite-facing outer stations across from seats 0..(N-9) so core gameplay,
##          cameras, and sightlines stay completely clean with zero overlap.

var mpgm_owns_spawns: bool = true

const _ORIG_SEATS: int = 4
const _ORIG_SLOTS: int = 18
const _SLOT_FIRST_X: float = -3.0
const _SLOT_SPACING: float = 1.0
const _STATION_RADIAL_Z: float = 5.2
const _ORIG_UV_STEP: float = 0.028
const _OVERTIME_RING_PUSH: float = 2.0
const _EXTRA_OPPOSITE_DIST: float = 21.5
const _FLOOR_MATERIAL_NAME: String = "floor tiles"

var mpgm_seats: int = _ORIG_SEATS
var mpgm_seat_step: float = 90.0
var mpgm_slot_count: int = _ORIG_SLOTS
var mpgm_belt_uv_step: float = _ORIG_UV_STEP
var mpgm_ring_push: float = 0.0

var _mpgm_expanded_seats: int = _ORIG_SEATS
var _mpgm_scenery_hidden: bool = false
var _mpgm_press0: BurnRecyclePress = null
var _mpgm_ind0: BurnRecycleIndicator = null
var _mpgm_belt0: MeshInstance3D = null
var _mpgm_belt0_xf: Transform3D = Transform3D.IDENTITY
var _mpgm_belt_base: Array[Transform3D] = []
var _mpgm_belt_dirs: Array[Vector3] = []
var _mpgm_score_canvas: CanvasLayer = null
var _mpgm_score_panel: Label = null
var _mpgm_elim_round: int = 0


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


func _mpgm_init_params(force_seats: int = -1) -> void:
	var want: int = force_seats if force_seats > 0 else _target_count()
	if want <= _ORIG_SEATS:
		mpgm_seats = _ORIG_SEATS
		mpgm_seat_step = 90.0
		mpgm_slot_count = _ORIG_SLOTS
		mpgm_belt_uv_step = _ORIG_UV_STEP
		mpgm_ring_push = 0.0
		return

	# For 5..8P match Overtime 8P verbatim (always 8 ring slots at 45 deg, 9 belt slots, +2.0m outer push).
	mpgm_seats = 8 if want <= 8 else want
	mpgm_seat_step = 45.0
	mpgm_slot_count = 9
	mpgm_ring_push = _OVERTIME_RING_PUSH
	_mpgm_calc_uv_step()


func _mpgm_calc_uv_step() -> void:
	var span_orig: float = float(_ORIG_SLOTS - 1) * _SLOT_SPACING
	var span_new: float = float(mpgm_slot_count - 1) * _SLOT_SPACING
	var k: float = span_new / span_orig if span_orig > 0.0 else 1.0
	mpgm_belt_uv_step = _ORIG_UV_STEP / maxf(k, 0.01)


func _ready() -> void:
	_unlock_spawners(self)
	super._ready()
	_mpgm_init_params()
	if mpgm_seats > _ORIG_SEATS:
		_mpgm_expand_stations()
		_mpgm_fit_belts(mpgm_slot_count)
		_mpgm_hide_scenery()


func _seat_yaw_deg(seat: int) -> float:
	if seat < 8:
		return 45.0 * float(seat)
	return 45.0 * float(seat - 8) + 180.0


func _seat_offset(seat: int) -> Vector3:
	if mpgm_seats <= _ORIG_SEATS:
		return Vector3.ZERO
	if seat < 8:
		if (seat % 2) == 1:
			var th: float = deg_to_rad(45.0 * float(seat))
			return Vector3(sin(th), 0.0, cos(th)) * mpgm_ring_push
		return Vector3.ZERO
	var base_s: int = seat - 8
	var th_b: float = deg_to_rad(45.0 * float(base_s))
	var base_push: float = mpgm_ring_push if (base_s % 2) == 1 else 0.0
	return Vector3(sin(th_b), 0.0, cos(th_b)) * (_EXTRA_OPPOSITE_DIST + base_push)


func mpgm_seat_offset(seat: int) -> Vector3:
	return _seat_offset(seat)


func _goods_dir_for_yaw(yaw_deg: float) -> Vector3:
	var th: float = deg_to_rad(yaw_deg)
	return Vector3(cos(th), 0.0, -sin(th))


func _spin(t: Transform3D, deg: float) -> Transform3D:
	var b: Basis = Basis(Vector3.UP, deg_to_rad(deg))
	return Transform3D(b * t.basis, b * t.origin)


func _place_from_seat0(seat0_xf: Transform3D, to_seat: int) -> Transform3D:
	var yaw_deg: float = _seat_yaw_deg(to_seat)
	var out: Transform3D = _spin(seat0_xf, yaw_deg)
	out.origin += _seat_offset(to_seat)
	return out


func _mpgm_place(t: Transform3D, from_seat: int, to_seat: int) -> Transform3D:
	var d_deg: float = _seat_yaw_deg(to_seat) - _seat_yaw_deg(from_seat)
	var out: Transform3D = _spin(t, d_deg)
	out.origin += _seat_offset(to_seat)
	var back: Vector3 = Basis(Vector3.UP, deg_to_rad(d_deg)) * _seat_offset(from_seat)
	out.origin -= back
	return out


func _mpgm_expand_stations() -> void:
	if _mpgm_expanded_seats >= mpgm_seats:
		return

	if _mpgm_expanded_seats <= _ORIG_SEATS:
		# 1. Presses: renumber vanilla 0..3 -> 0,2,4,6, clone 1,3,5,7 (Overtime ring).
		var orig_presses: Array = presses.duplicate()
		for src in orig_presses:
			if src == null:
				continue
			var old_id: int = src.press_id
			src.press_id = old_id * 2
			if src.press_id == 0:
				_mpgm_press0 = src
			var dup: BurnRecyclePress = src.duplicate() as BurnRecyclePress
			dup.name = "MPGMPress%d" % (old_id * 2 + 1)
			src.get_parent().add_child(dup)
			dup.global_transform = _mpgm_place(src.global_transform, old_id * 2, old_id * 2 + 1)
			dup.press_id = old_id * 2 + 1
			_reresolve_press(src, dup)
			presses.append(dup)
		if _mpgm_press0 == null and not orig_presses.is_empty():
			_mpgm_press0 = orig_presses[0]

		# 2. Tally Indicators: same exact ring numbering (0,2,4,6 + 1,3,5,7).
		var orig_inds: Array = indicators.duplicate()
		for src in orig_inds:
			if src == null:
				continue
			var old_id: int = src.indicator_id
			src.indicator_id = old_id * 2
			if src.indicator_id == 0:
				_mpgm_ind0 = src
			var dup: BurnRecycleIndicator = src.duplicate() as BurnRecycleIndicator
			dup.name = "MPGMIndicator%d" % (old_id * 2 + 1)
			src.get_parent().add_child(dup)
			dup.global_transform = _mpgm_place(src.global_transform, old_id * 2, old_id * 2 + 1)
			dup.indicator_id = old_id * 2 + 1
			indicators.append(dup)
		if _mpgm_ind0 == null and not orig_inds.is_empty():
			_mpgm_ind0 = orig_inds[0]

		# 3. Conveyor Belts: anchor seat0 geometrically, reuse vanilla belts on even seats 0,2,4,6, clone 1,3,5,7.
		var anchor := Vector3(
			_SLOT_FIRST_X + float(_ORIG_SLOTS - 1) * _SLOT_SPACING * 0.5,
			0.0,
			_STATION_RADIAL_Z
		)
		var best_d: float = INF
		for b in belts:
			if b == null:
				continue
			var d: float = Vector2((b as Node3D).global_position.x - anchor.x, (b as Node3D).global_position.z - anchor.z).length()
			if d < best_d:
				best_d = d
				_mpgm_belt0 = b as MeshInstance3D

		if _mpgm_belt0 != null:
			_mpgm_belt0_xf = _mpgm_belt0.global_transform
			var originals: Array = belts.duplicate()
			var rebuilt: Array[MeshInstance3D] = []
			_mpgm_belt_base.clear()
			_mpgm_belt_dirs.clear()
			for s in range(mini(8, mpgm_seats)):
				var want_xf: Transform3D = _place_from_seat0(_mpgm_belt0_xf, s)
				var use_belt: MeshInstance3D = null
				for ob in originals:
					if ob != null and (ob as Node3D).global_position.distance_to(want_xf.origin) < 0.5:
						use_belt = ob as MeshInstance3D
						break
				if use_belt == null:
					use_belt = _mpgm_belt0.duplicate() as MeshInstance3D
					use_belt.name = "MPGMBelt%d" % s
					_mpgm_belt0.get_parent().add_child(use_belt)
					use_belt.global_transform = want_xf
				var belt_mat: Material = use_belt.get_active_material(0)
				if belt_mat != null:
					use_belt.set_surface_override_material(0, belt_mat.duplicate())
				rebuilt.append(use_belt)
				_mpgm_belt_base.append(use_belt.global_transform)
				_mpgm_belt_dirs.append(_goods_dir_for_yaw(_seat_yaw_deg(s)))
			belts = rebuilt
		_mpgm_expanded_seats = maxi(8, mini(8, mpgm_seats))

	# Support incremental growth from 8 seats -> 9..12 seats if player_presences grew after _ready().
	for s in range(_mpgm_expanded_seats, mpgm_seats):
		if _mpgm_press0 != null:
			var dup_ex: BurnRecyclePress = _mpgm_press0.duplicate() as BurnRecyclePress
			dup_ex.name = "MPGMPress%d" % s
			_mpgm_press0.get_parent().add_child(dup_ex)
			dup_ex.global_transform = _mpgm_place(_mpgm_press0.global_transform, _mpgm_press0.press_id, s)
			dup_ex.press_id = s
			_reresolve_press(_mpgm_press0, dup_ex)
			presses.append(dup_ex)
		if _mpgm_ind0 != null:
			var dup_ind: BurnRecycleIndicator = _mpgm_ind0.duplicate() as BurnRecycleIndicator
			dup_ind.name = "MPGMIndicator%d" % s
			_mpgm_ind0.get_parent().add_child(dup_ind)
			dup_ind.global_transform = _mpgm_place(_mpgm_ind0.global_transform, _mpgm_ind0.indicator_id, s)
			dup_ind.indicator_id = s
			indicators.append(dup_ind)
		if _mpgm_belt0 != null:
			var want_xf2: Transform3D = _place_from_seat0(_mpgm_belt0_xf, s)
			var use_belt2: MeshInstance3D = _mpgm_belt0.duplicate() as MeshInstance3D
			use_belt2.name = "MPGMBelt%d" % s
			_mpgm_belt0.get_parent().add_child(use_belt2)
			use_belt2.global_transform = want_xf2
			var belt_mat2: Material = use_belt2.get_active_material(0)
			if belt_mat2 != null:
				use_belt2.set_surface_override_material(0, belt_mat2.duplicate())
			belts.append(use_belt2)
			_mpgm_belt_base.append(use_belt2.global_transform)
			_mpgm_belt_dirs.append(_goods_dir_for_yaw(_seat_yaw_deg(s)))
	_mpgm_expanded_seats = mpgm_seats


func _mpgm_fit_belts(slots: int) -> void:
	if _mpgm_belt_base.is_empty():
		return
	var span_orig: float = float(_ORIG_SLOTS - 1) * _SLOT_SPACING
	var span_new: float = float(slots - 1) * _SLOT_SPACING
	var k: float = span_new / span_orig
	var slide: float = (span_new - span_orig) * 0.5
	for i in range(_mpgm_belt_base.size()):
		if i >= belts.size() or belts[i] == null:
			continue
		var base: Transform3D = _mpgm_belt_base[i]
		var t: Transform3D = base
		t.basis = base.basis * Basis.from_scale(Vector3(k, 1.0, 1.0))
		t.origin = base.origin + _mpgm_belt_dirs[i] * slide
		belts[i].global_transform = t


func _mpgm_invisible_material() -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.disable_receive_shadows = true
	return m


func _mpgm_hide_scenery() -> void:
	if not _mpgm_scenery_hidden:
		_mpgm_scenery_hidden = true
		var mw := find_child("main walls", true, false) as MeshInstance3D
		if mw != null and mw.mesh != null:
			var floor_i: int = -1
			for i in range(mw.mesh.get_surface_count()):
				var mat: Material = mw.mesh.surface_get_material(i)
				if mat != null and String(mat.resource_name) == _FLOOR_MATERIAL_NAME:
					floor_i = i
					break
			if floor_i >= 0:
				for i in range(mw.mesh.get_surface_count()):
					if i != floor_i:
						mw.set_surface_override_material(i, _mpgm_invisible_material())
				mw.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var inc := find_child("incinerator", true, false) as Node3D
		if inc != null:
			inc.visible = false
		if mw != null and mw.mesh != null and get_node_or_null("MPGMFloorCenterPatch") == null:
			var floor_src: Material = null
			for i in range(mw.mesh.get_surface_count()):
				var mat_f: Material = mw.mesh.surface_get_material(i)
				if mat_f != null and String(mat_f.resource_name) == _FLOOR_MATERIAL_NAME:
					floor_src = mat_f
					break
			if floor_src is StandardMaterial3D:
				var patch_mat := (floor_src as StandardMaterial3D).duplicate() as StandardMaterial3D
				patch_mat.uv1_triplanar = true
				patch_mat.uv1_world_triplanar = true
				var patch := MeshInstance3D.new()
				patch.name = "MPGMFloorCenterPatch"
				var bm := BoxMesh.new()
				bm.size = Vector3(5.6, 0.04, 5.6)
				bm.material = patch_mat
				patch.mesh = bm
				add_child(patch)
				patch.global_position = Vector3(0.0, -0.025, 0.0)

	# Keep static frames for <= 8P (Overtime behavior); for > 8P scale floor and add lights for outer opposite ring.
	if mpgm_seats > 8:
		var mw2 := find_child("main walls", true, false) as MeshInstance3D
		if mw2 != null:
			mw2.scale = Vector3(1.45, 1.0, 1.45)
		var cs := get_node_or_null("clientside visuals parent") as Node3D
		if cs != null and cs.get_node_or_null("MPGMPerimLight0") == null:
			for li in range(4):
				var th: float = deg_to_rad(45.0 + 90.0 * float(li))
				var ol := OmniLight3D.new()
				ol.name = "MPGMPerimLight%d" % li
				ol.shadow_enabled = false
				ol.position = Vector3(sin(th) * 20.0, 10.5, cos(th) * 20.0)
				ol.omni_range = 32.0
				ol.light_energy = 1.5
				cs.add_child(ol)


func _reresolve_press(src: Node, dup: Node) -> void:
	if src.anim_press != null:
		var rel: NodePath = src.get_path_to(src.anim_press)
		var node: Node = dup.get_node_or_null(rel)
		if node is AnimationPlayer:
			dup.anim_press = node
	var new_decals: Array[Decal] = []
	for d in src.decals:
		if d != null:
			var nd: Node = dup.get_node_or_null(src.get_path_to(d))
			if nd is Decal:
				new_decals.append(nd)
	dup.decals = new_decals


@rpc("authority", "call_local", "reliable")
func zz_mpgm_sync_rpc(seats: int, slots: int, ring_push: float) -> void:
	_mpgm_init_params(seats)
	mpgm_slot_count = clampi(slots, 4, _ORIG_SLOTS)
	mpgm_ring_push = ring_push
	_mpgm_calc_uv_step()
	if mpgm_seats > _ORIG_SEATS:
		if _mpgm_expanded_seats < mpgm_seats:
			_mpgm_expand_stations()
		_mpgm_fit_belts(mpgm_slot_count)
		_mpgm_hide_scenery()


func spawn_players():
	_mpgm_elim_round = 0
	_unlock_spawners(self)
	_mpgm_init_params()
	if mpgm_seats > _ORIG_SEATS:
		if _mpgm_expanded_seats < mpgm_seats:
			_mpgm_expand_stations()
		_mpgm_fit_belts(mpgm_slot_count)
		_mpgm_hide_scenery()

	if not multiplayer.is_server():
		return

	if mpgm_seats <= _ORIG_SEATS:
		super()
		return

	zz_mpgm_sync_rpc.rpc(mpgm_seats, mpgm_slot_count, mpgm_ring_push)

	var random_type_byte_array: PackedByteArray = []
	for t in random_item_types:
		random_type_byte_array.append(t)

	player_count = PlayerManager.player_presences.size()
	var counter: int = 0
	for key in PlayerManager.player_presences.keys():
		var player_presence: PlayerPresence = PlayerManager.player_presences[key]
		var player_character = player_scene.instantiate()
		player_parent_node.add_child(player_character, true)
		player_character.set_manager_from_path_rpc.rpc(self.get_path())
		player_character.set_player_presence.rpc(player_presence.network_id, counter)
		player_character.setup_rpc.rpc(
			Vector3(0.0, _seat_yaw_deg(counter), 0.0),
			random_type_byte_array,
			mpgm_slot_count,
			_seat_offset(counter)
		)
		players[player_presence.network_id] = player_character
		active_players[player_presence.network_id] = player_character
		player_character.item_queue_cleared.connect(_on_player_queue_cleared)
		player_character.item_launched.connect(_on_item_launched)
		player_scores[player_presence.network_id] = 0
		counter += 1

	if GameManager.local_game:
		local_handler.set_players(players.values())


func round_finished():
	_mpgm_score_broadcast()
	super()


static func _mpgm_elim_count_for_round(total_players: int, elim_round: int, alive_count: int) -> int:
	if alive_count <= 1:
		return 0
	if total_players <= 6:
		return 1
	if total_players <= 8:
		return mini(2, alive_count - 1)
	if total_players <= 10:
		if elim_round == 1:
			return mini(3, alive_count - 1)
		if elim_round == 2:
			return mini(2, alive_count - 1)
		return alive_count - 1
	if total_players <= 12:
		if elim_round == 1:
			return mini(4, alive_count - 1)
		if elim_round == 2:
			return mini(2, alive_count - 1)
		return alive_count - 1
	if total_players <= 14:
		if elim_round == 1:
			return mini(5, alive_count - 1)
		if elim_round == 2:
			return mini(4, alive_count - 1)
		return alive_count - 1
	if elim_round == 1:
		return mini(6, alive_count - 1)
	if elim_round == 2:
		return mini(5, alive_count - 1)
	return alive_count - 1


func eliminate_players():
	var total: int = maxi(player_count, players.size())
	if total <= 6:
		super()
		return
	if not multiplayer.is_server() or finished:
		return

	_mpgm_elim_round += 1
	var elim_count: int = _mpgm_elim_count_for_round(total, _mpgm_elim_round, active_players.size())
	if elim_count <= 0:
		check_game_end()
		return

	var ranked: Array = []
	for nid in active_players.keys():
		var pl = active_players[nid]
		if pl == null or not is_instance_valid(pl):
			continue
		var score: int = int(pl.valid_burns) + int(pl.valid_recycles)
		ranked.append([score, randf(), int(nid), pl])

	ranked.sort_custom(func(a: Array, b: Array) -> bool:
		if int(a[0]) != int(b[0]):
			return int(a[0]) < int(b[0])
		return float(a[1]) < float(b[1])
	)

	var take: int = mini(elim_count, ranked.size() - 1)
	if take <= 0:
		check_game_end()
		return

	var targets: Array = ranked.slice(0, take)
	var focus_player = targets[0][3]
	var seat_to_focus_index: int = int(focus_player.active_seat_index) if focus_player != null and is_instance_valid(focus_player) else -1
	if seat_to_focus_index >= 0:
		start_camera_movement_rpc.rpc(seat_to_focus_index)

	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.0).timeout
	if not is_instance_valid(self) or not is_inside_tree():
		return

	for entry in targets:
		var nid: int = int(entry[2])
		if not dead_players.has(nid):
			dead_players.append(nid)
		if GameManager.local_game and players.has(nid):
			local_handler.hide_player_tag(players.get(nid))
		if active_players.has(nid) and is_instance_valid(active_players[nid]):
			active_players[nid].set_eliminated_rpc.rpc()
		remove_active_player_rpc.rpc(nid)

	tree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(2.0).timeout
	if not is_instance_valid(self) or not is_inside_tree():
		return
	check_game_end()


func start_new_round():
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server() and mpgm_seats > _ORIG_SEATS:
		zz_mpgm_score_board_rpc.rpc(PackedInt32Array(), PackedInt32Array())
	super()


func _mpgm_score_broadcast() -> void:
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server() or mpgm_seats <= _ORIG_SEATS:
		return
	var ids := PackedInt32Array()
	var counts := PackedInt32Array()
	for nid in players.keys():
		var p = players[nid]
		if p == null or not is_instance_valid(p):
			continue
		ids.append(int(nid))
		counts.append(-1 if not active_players.has(nid) else (int(p.valid_burns) + int(p.valid_recycles)))
	if not ids.is_empty():
		zz_mpgm_score_board_rpc.rpc(ids, counts)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_score_board_rpc(ids: PackedInt32Array, counts: PackedInt32Array) -> void:
	if ids.size() != counts.size():
		return
	if ids.is_empty():
		if _mpgm_score_panel != null:
			_mpgm_score_panel.text = ""
		return

	var rows: Array = []
	for i in range(ids.size()):
		var nid: int = int(ids[i])
		var who: String = str(nid)
		if PlayerManager.player_presences.has(nid):
			who = String(PlayerManager.player_presences[nid].network_name)
		rows.append([int(counts[i]), who])
	rows.sort_custom(func(a: Array, b: Array) -> bool:
		var da: bool = int(a[0]) < 0
		var db: bool = int(b[0]) < 0
		if da != db:
			return db
		if not da and int(a[0]) != int(b[0]):
			return int(a[0]) > int(b[0])
		return String(a[1]) < String(b[1])
	)

	var lines := PackedStringArray()
	lines.append("本轮零件数")
	for r in rows:
		var n: int = int(r[0])
		var num: String = "——" if n < 0 else "%3d" % n
		var line: String = "%s  —  %s%s" % [num, String(r[1]), "  已淘汰" if n < 0 else ""]
		lines.append(line)

	if _mpgm_score_panel == null:
		var lbl := Label.new()
		lbl.name = "MPGMScoreBoard"
		lbl.set_anchors_preset(Control.PRESET_TOP_LEFT)
		lbl.position = Vector2(14.0, 14.0)
		lbl.add_theme_color_override("font_color", Color(1.0, 0.94, 0.6))
		lbl.add_theme_color_override("font_outline_color", Color.BLACK)
		lbl.add_theme_constant_override("outline_size", 5)
		lbl.add_theme_font_size_override("font_size", 16 if mpgm_seats > 8 else 21)
		_mpgm_score_canvas = CanvasLayer.new()
		_mpgm_score_canvas.layer = 127
		_mpgm_score_canvas.add_child(lbl)
		add_child(_mpgm_score_canvas)
		_mpgm_score_panel = lbl
	_mpgm_score_panel.text = "\n".join(lines)


func player_disconnected(_network_id: int):
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.0).timeout
	if not is_inside_tree():
		return
	if multiplayer.is_server() and not is_all_player_loaded:
		return
	super(_network_id)


func check_game_end(from_disconnect: bool = false):
	if active_players.size() <= 1 and not active_players.is_empty():
		player_count = dead_players.size() + 1
	super(from_disconnect)
