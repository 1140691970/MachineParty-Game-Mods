extends "res://minigames/smoke_break/scripts/smoke_break_trolley.gd"

## Dynamic 4-12P SmokeBreak trolley helper.
## - <= 8P: Preserves vanilla single-trolley elimination and Overtime blood decal/smoke behavior.
## - > 8P: Orchestrates dual independent trolleys (Trolley A sweeps Left->Right on left half;
##         Trolley B sweeps Right->Left on right half) with strict disjoint seat partitioning,
##         independent FX/audio/animations, clean off-screen retreat, and guaranteed Finish transition.

const _CAM_RIGHT := Vector3(-0.6955, 0.0, 0.7185)

var _mpgm_fan_seats: Array[int] = [1, 2]
var _mpgm_orig_decals: Array = []
var _mpgm_orig_captured: bool = false

var _mpgm_trolley_b: Node3D = null
var _mpgm_rots_b: Array[Vector3] = []
var _mpgm_b_anim_trolley: AnimationPlayer = null
var _mpgm_b_anim_fire: AnimationPlayer = null
var _mpgm_b_yaw_parent: Node3D = null
var _mpgm_b_shaker: Node = null
var _mpgm_b_setup_audio: AudioStreamPlayer3D = null
var _mpgm_b_fire_audio: AudioStreamPlayer3D = null
var _mpgm_b_particles_smoke: Array = []
var _mpgm_b_smoke_idx: int = -1
var _mpgm_elim_gen: int = 0
var _mpgm_last_left_seats: Array[int] = []
var _mpgm_last_right_seats: Array[int] = []

signal _mpgm_dual_sweep_finished


func mpgm_register_second_trolley(b_root: Node3D, rots_b: Array) -> void:
	_mpgm_trolley_b = b_root
	_mpgm_rots_b.clear()
	for r in rots_b:
		_mpgm_rots_b.append(r as Vector3)
	if b_root == null or not is_instance_valid(b_root):
		return
	_mpgm_b_anim_trolley = b_root.get_node_or_null("anim_smoke break trolley") as AnimationPlayer
	_mpgm_b_anim_fire = b_root.get_node_or_null("anim_fire revolver") as AnimationPlayer
	_mpgm_b_yaw_parent = b_root.get_node_or_null(
		"trolley movement parent/trolley parent/drawer/revolver mechanism holder1/revolver main rotation parent/revolver yaw setup parent/revolver yaw rotator parent"
	) as Node3D
	_mpgm_b_shaker = b_root.get_node_or_null("shaker_trolley")
	_mpgm_b_setup_audio = b_root.get_node_or_null("trolley movement parent/TrolleyAudio") as AudioStreamPlayer3D
	_mpgm_b_fire_audio = b_root.get_node_or_null("trolley movement parent/GunAudio") as AudioStreamPlayer3D
	_mpgm_b_particles_smoke.clear()
	if _mpgm_b_yaw_parent != null:
		var rev := _mpgm_b_yaw_parent.get_node_or_null("revolver")
		if rev != null:
			for ch in rev.get_children():
				if ch is GPUParticles3D:
					_mpgm_b_particles_smoke.append(ch)
	_mpgm_b_smoke_idx = -1


func mpgm_extend_seat_arrays(new_rots: Array, seats: Array) -> void:
	if not _mpgm_orig_captured:
		_mpgm_orig_captured = true
		_mpgm_orig_decals = blood_decals_by_seat_index_array.duplicate()

	var typed: Array[Vector3] = []
	for r in new_rots:
		typed.append(r as Vector3)
	rot_by_seat_index_array = typed

	if seats.size() > 8 and not _mpgm_orig_decals.is_empty():
		var src_template := _mpgm_orig_decals[0] as Node3D
		for i in range(seats.size()):
			var seat_pos: Vector3 = (seats[i] as Node3D).global_position
			if i < blood_decals_by_seat_index_array.size() and blood_decals_by_seat_index_array[i] != null:
				var d0 := blood_decals_by_seat_index_array[i] as Node3D
				d0.global_position = Vector3(seat_pos.x, seat_pos.y - 1.2, seat_pos.z)
				d0.visible = false
			elif src_template != null and is_instance_valid(src_template):
				var dup := src_template.duplicate() as Node3D
				dup.name = "MPGMBloodSeat%d" % i
				src_template.get_parent().add_child(dup)
				dup.global_position = Vector3(seat_pos.x, seat_pos.y - 1.2, seat_pos.z)
				dup.visible = false
				blood_decals_by_seat_index_array.append(dup)
			else:
				blood_decals_by_seat_index_array.append(null)
			# Right-wing seats trigger fan blood decal on wall behind right wing
			if seat_pos.dot(_CAM_RIGHT) > 0.3:
				if not _mpgm_fan_seats.has(i):
					_mpgm_fan_seats.append(i)
		return

	while blood_decals_by_seat_index_array.size() < seats.size():
		var idx: int = blood_decals_by_seat_index_array.size()
		var seat_pos: Vector3 = (seats[idx] as Node3D).global_position
		var src_i: int = 0
		var bd: float = INF
		for i in mini(4, seats.size()):
			if i >= blood_decals_by_seat_index_array.size():
				break
			var d: float = seat_pos.distance_to((seats[i] as Node3D).global_position)
			if d < bd:
				bd = d
				src_i = i
		var src := blood_decals_by_seat_index_array[src_i] as Node3D
		if src == null or not is_instance_valid(src):
			blood_decals_by_seat_index_array.append(null)
			continue
		var dup := src.duplicate() as Node3D
		dup.name = "MPGMBloodSeat%d" % idx
		src.get_parent().add_child(dup)
		dup.global_position = src.global_position + (seat_pos - (seats[src_i] as Node3D).global_position)
		dup.visible = false
		blood_decals_by_seat_index_array.append(dup)
		if src_i in [1, 2]:
			_mpgm_fan_seats.append(idx)


@rpc("any_peer", "call_local", "reliable")
func eliminate_players_routine_rpc(player_seats_to_eliminate):
	if _mpgm_trolley_b == null or not is_instance_valid(_mpgm_trolley_b) or manager == null or not bool(manager.get("mpgm_wide_mode")):
		super(player_seats_to_eliminate)
		return

	_mpgm_elim_gen += 1
	var gen: int = _mpgm_elim_gen

	var seat_to_player: Dictionary = {}
	for player: SmokeBreakPlayer in manager.players_node_parent.get_children():
		if not is_instance_valid(player):
			continue
		if not player.is_cigarette_finished:
			player.anim_handler.start_exhaling_cigarette()
		player.anim_handler.pan_trolley_animation_fov()
		var sidx: int = int(player.active_player_seat_index)
		seat_to_player[sidx] = player

	var elim_set: Dictionary = {}
	for raw_s in player_seats_to_eliminate:
		elim_set[int(raw_s)] = true

	# Sort all active seats strictly Left -> Right on screen for disjoint split
	var ordered_seats: Array[int] = []
	for sidx in seat_to_player.keys():
		ordered_seats.append(int(sidx))
	ordered_seats.sort_custom(func(a: int, b: int) -> bool:
		var pa: Node3D = seat_to_player[a] as Node3D
		var pb: Node3D = seat_to_player[b] as Node3D
		var ua: float = pa.global_position.dot(_CAM_RIGHT)
		var ub: float = pb.global_position.dot(_CAM_RIGHT)
		if absf(ua - ub) > 0.15:
			return ua < ub
		if absf(pa.global_position.y - pb.global_position.y) > 0.1:
			return pa.global_position.y > pb.global_position.y
		return a < b
	)

	var mid: int = ordered_seats.size() / 2
	var left_seats: Array[int] = []
	for i in range(0, mid):
		left_seats.append(ordered_seats[i])
	var right_seats: Array[int] = []
	for i in range(ordered_seats.size() - 1, mid - 1, -1):
		right_seats.append(ordered_seats[i])
	_mpgm_last_left_seats = left_seats.duplicate()
	_mpgm_last_right_seats = right_seats.duplicate()

	# Roll both trolleys onto stage concurrently
	setup_trolley()
	_mpgm_setup_trolley_b()
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.65, false).timeout
	if not is_inside_tree() or _mpgm_elim_gen != gen:
		return

	var sync_state: Dictionary = {"done": 0, "judged": {}, "shot": {}}
	_mpgm_sweep_lane(false, left_seats, elim_set, seat_to_player, sync_state, gen)
	_mpgm_sweep_lane(true, right_seats, elim_set, seat_to_player, sync_state, gen)

	while sync_state["done"] < 2:
		if not is_inside_tree() or _mpgm_elim_gen != gen:
			return
		await _mpgm_dual_sweep_finished

	if not is_inside_tree() or _mpgm_elim_gen != gen:
		return

	# Reset both revolvers forward and smoothly retreat both trolleys off-screen
	_mpgm_retreat_trolleys()
	tree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.95, false).timeout
	if not is_inside_tree() or _mpgm_elim_gen != gen:
		return

	tree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.2, false).timeout
	if not is_inside_tree() or _mpgm_elim_gen != gen:
		return
	if state_machine != null and is_instance_valid(state_machine):
		state_machine.transition_to("Finish")


func _mpgm_setup_trolley_b() -> void:
	if _mpgm_b_anim_trolley != null:
		_mpgm_b_anim_trolley.play("setup trolley")
	if _mpgm_b_setup_audio != null:
		_mpgm_b_setup_audio.stop()
		_mpgm_b_setup_audio.play(0.0)


func _mpgm_retreat_trolleys() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	if revolver_yaw_parent != null and is_instance_valid(revolver_yaw_parent):
		var tw_a := tree.create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
		tw_a.tween_property(revolver_yaw_parent, "rotation_degrees", Vector3.ZERO, 0.25)
	if _mpgm_b_yaw_parent != null and is_instance_valid(_mpgm_b_yaw_parent):
		var tw_b := tree.create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
		tw_b.tween_property(_mpgm_b_yaw_parent, "rotation_degrees", Vector3.ZERO, 0.25)
	await tree.create_timer(0.28, false).timeout
	if not is_inside_tree():
		return
	if anim_trolley != null:
		anim_trolley.play_backwards("setup trolley")
	if setup_audio_player != null:
		setup_audio_player.stop()
		setup_audio_player.play(0.0)
	if _mpgm_b_anim_trolley != null:
		_mpgm_b_anim_trolley.play_backwards("setup trolley")
	if _mpgm_b_setup_audio != null:
		_mpgm_b_setup_audio.stop()
		_mpgm_b_setup_audio.play(0.0)


func _mpgm_sweep_lane(
		is_b: bool,
		seats: Array[int],
		elim_set: Dictionary,
		seat_to_player: Dictionary,
		sync_state: Dictionary,
		gen: int) -> void:
	var yaw_node: Node3D = _mpgm_b_yaw_parent if is_b else revolver_yaw_parent
	var rots: Array[Vector3] = _mpgm_rots_b if is_b else rot_by_seat_index_array

	for seat in seats:
		if not is_inside_tree() or _mpgm_elim_gen != gen:
			break
		if sync_state["judged"].has(seat):
			continue
		sync_state["judged"][seat] = true

		if yaw_node != null and seat >= 0 and seat < rots.size():
			var tw_tree: SceneTree = get_tree()
			if tw_tree == null or not is_inside_tree():
				break
			var tw := tw_tree.create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_ELASTIC)
			tw.tween_property(yaw_node, "rotation_degrees", rots[seat], 0.26)
			await tw_tree.create_timer(0.40, false).timeout
			if not is_inside_tree() or _mpgm_elim_gen != gen:
				break

		var tree: SceneTree = get_tree()
		if tree == null or not is_inside_tree():
			break
		if elim_set.has(seat) and not sync_state["shot"].has(seat):
			sync_state["shot"][seat] = true
			var target_p = seat_to_player.get(seat, null)
			_mpgm_fire_at_player(is_b, seat, target_p)
			await tree.create_timer(0.55, false).timeout
		else:
			await tree.create_timer(0.20, false).timeout
		if not is_inside_tree() or _mpgm_elim_gen != gen:
			break

	sync_state["done"] += 1
	if sync_state["done"] >= 2:
		_mpgm_dual_sweep_finished.emit()


func _mpgm_fire_at_player(is_b: bool, seat: int, player_to_shoot) -> void:
	if is_b:
		_mpgm_b_smoke_idx += 1
		if _mpgm_b_anim_fire != null:
			_mpgm_b_anim_fire.play("fire")
		if _mpgm_b_fire_audio != null:
			_mpgm_b_fire_audio.stop()
			_mpgm_b_fire_audio.play(0.0)
		if _mpgm_b_particles_smoke.size() > 0:
			(_mpgm_b_particles_smoke[_mpgm_b_smoke_idx % _mpgm_b_particles_smoke.size()] as GPUParticles3D).emitting = true
		if _mpgm_b_shaker != null:
			_mpgm_b_shaker.force_stop_shake()
			_mpgm_b_shaker.play_shake()
	else:
		smoke_particle_active_index += 1
		if anim_revolver_firing != null:
			anim_revolver_firing.play("fire")
		if fire_audio_player != null:
			fire_audio_player.stop()
			fire_audio_player.play(0.0)
		if particles_smoke.size() > 0:
			particles_smoke[smoke_particle_active_index % particles_smoke.size()].emitting = true
		if shaker_trolley != null:
			shaker_trolley.force_stop_shake()
			shaker_trolley.play_shake()

	if player_to_shoot != null and is_instance_valid(player_to_shoot) and player_to_shoot.anim_handler != null:
		player_to_shoot.anim_handler.get_eliminated()
		player_to_shoot.anim_handler.show_blood_on_player()

	if seat >= 0 and seat < blood_decals_by_seat_index_array.size():
		var bd := blood_decals_by_seat_index_array[seat] as Node3D
		if bd != null and is_instance_valid(bd):
			bd.visible = true
	if seat in _mpgm_fan_seats and blood_decal_fan != null:
		blood_decal_fan.visible = true


func shoot_player(seat: int):
	if seat < 0 or seat >= rot_by_seat_index_array.size():
		return
	if particles_smoke.size() > 0 and smoke_particle_active_index + 1 >= particles_smoke.size():
		smoke_particle_active_index = -1
	super(seat)
	if seat in _mpgm_fan_seats and blood_decal_fan != null:
		blood_decal_fan.visible = true
