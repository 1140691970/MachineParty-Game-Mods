extends "res://minigames/green_pea/components/coach_handler/green_pea_coach.gd"

## Dynamic 4-12P support for GreenPeaCoach (matches vanilla crossfades without snapping):
## - Maps extra seats 4..11 to vanilla coach_shoot_position_0..3 via _mpgm_anim_index().
## - Keeps decals_by_seat_index padded before calling vanilla gun_shot_visuals().
## - Preserves vanilla stand-up / draw / shoot crossfades, audio (ready_up + drone), and
##   AnimationTree reading-blend restoration on every execution without root-yaw teleporting.
## - Dilutes stagger wait across player count (MPGM_STAGGER_BUDGET).

const MPGM_STAGGER_BUDGET: float = 1.2
var _mpgm_anim_by_seat: Array = []
var mpgm_is_secondary_coach: bool = false
var _mpgm_shoot_serial: int = 0
var _mpgm_base_yaw_saved: bool = false
var _mpgm_base_yaw: float = 0.0
var _mpgm_executing: bool = false
var _mpgm_read_tween: Tween = null
var _mpgm_fakeout_serial: int = 0


func _ready() -> void:
	super._ready()
	if not _mpgm_base_yaw_saved:
		_mpgm_base_yaw = rotation.y
		_mpgm_base_yaw_saved = true
	if mpgm_is_secondary_coach:
		_mpgm_tune_secondary_audio()


func _mpgm_tune_secondary_audio() -> void:
	if speaker_drone != null:
		speaker_drone.volume_db = -3.0


func mpgm_configure_secondary(is_secondary: bool) -> void:
	mpgm_is_secondary_coach = is_secondary
	if is_secondary:
		_mpgm_tune_secondary_audio()


func mpgm_set_base_yaw(yaw: float) -> void:
	_mpgm_base_yaw = yaw
	_mpgm_base_yaw_saved = true
	rotation.y = yaw


func _mpgm_restore_base_yaw() -> void:
	if _mpgm_base_yaw_saved:
		rotation.y = _mpgm_base_yaw


func _mpgm_kill_read_tween() -> void:
	_mpgm_fakeout_serial += 1
	if _mpgm_read_tween != null and is_instance_valid(_mpgm_read_tween):
		_mpgm_read_tween.kill()
	_mpgm_read_tween = null


func stop_reading():
	if _mpgm_executing:
		return
	_mpgm_kill_read_tween()
	if anim_tree_coach != null:
		anim_tree_coach.active = true
		_mpgm_read_tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
		_mpgm_read_tween.tween_property(anim_tree_coach, "parameters/reading blend/blend_amount", 1.0, 0.5)
	play_newspaper_sound()


func start_reading():
	if _mpgm_executing:
		return
	_mpgm_kill_read_tween()
	_mpgm_restore_base_yaw()
	if anim_tree_coach != null:
		anim_tree_coach.active = true
		_mpgm_read_tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
		_mpgm_read_tween.tween_property(anim_tree_coach, "parameters/reading blend/blend_amount", 0.0, 0.6)
	play_newspaper_sound()


func stop_reading_fakeout():
	if _mpgm_executing:
		return
	_mpgm_kill_read_tween()
	var my_f: int = _mpgm_fakeout_serial
	if anim_tree_coach != null:
		anim_tree_coach.active = true
		_mpgm_read_tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
		_mpgm_read_tween.tween_property(anim_tree_coach, "parameters/reading blend/blend_amount", 0.7, 0.3)
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(0.2, false).timeout
	if not is_instance_valid(self) or not is_inside_tree() or _mpgm_executing or my_f != _mpgm_fakeout_serial:
		return
	if anim_tree_coach != null:
		_mpgm_read_tween = create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC)
		_mpgm_read_tween.tween_property(anim_tree_coach, "parameters/reading blend/blend_amount", 0.0, 0.3)
	play_newspaper_sound()


func register_mpgm_animations(seat_map: Array) -> void:
	_mpgm_anim_by_seat = seat_map.duplicate()


func _mpgm_anim_index(seat: int) -> int:
	if seat >= 0 and seat < _mpgm_anim_by_seat.size():
		return int(_mpgm_anim_by_seat[seat])
	return clampi(seat, 0, 3)


func shoot_player(seat_position_to_shoot: int):
	if anim_coach == null:
		return
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	_mpgm_shoot_serial += 1
	var serial: int = _mpgm_shoot_serial
	_mpgm_executing = true
	_mpgm_kill_read_tween()

	if multiplayer.is_server():
		pause_eating_for_players(seat_position_to_shoot)

	if speaker_ready_up != null:
		speaker_ready_up.play()
	if speaker_drone != null:
		speaker_drone.play()

	_mpgm_restore_base_yaw()
	# Match vanilla crossfade pipeline: switching to reading idle before deagle_ready_up
	# guarantees 2nd+ executions start from frame 0 with a smooth 0.5s blend and no snap.
	anim_coach.play("coach_reading_newspaper_idle_2")
	if anim_tree_coach != null:
		anim_tree_coach.active = false
	anim_coach.stop(true)
	anim_coach.play("coach_deagle_ready_up", 0.5)

	await tree.create_timer(1.1, false).timeout
	if not is_inside_tree() or serial != _mpgm_shoot_serial:
		return

	var anim_name: String = "coach_shoot_position_" + str(_mpgm_anim_index(seat_position_to_shoot))
	if anim_coach.current_animation == anim_name:
		anim_coach.stop(true)
	anim_coach.play(anim_name, 0.2)

	if decals_by_seat_index != null and not decals_by_seat_index.is_empty():
		while decals_by_seat_index.size() <= seat_position_to_shoot:
			decals_by_seat_index.append(decals_by_seat_index[0])
	gun_shot_visuals(seat_position_to_shoot)

	await tree.create_timer(4.0, false).timeout
	if not is_inside_tree() or serial != _mpgm_shoot_serial:
		return

	if multiplayer.is_server():
		continue_eating_for_players()
	_mpgm_restore_base_yaw()
	_mpgm_executing = false
	if anim_tree_coach != null:
		anim_tree_coach.set("parameters/reading blend/blend_amount", 0.0)
		anim_tree_coach.active = true
	execution_finished.emit()


func _mpgm_stagger() -> float:
	return randf_range(0.0, MPGM_STAGGER_BUDGET / float(maxi(players.size(), 1)))


func pause_eating_for_players(position_being_shot: int):
	if multiplayer.is_server():
		for player in players:
			if not is_inside_tree():
				return
			if player and is_instance_valid(player) and !player.is_dead and player.player_seat_position != position_being_shot:
				player.pause_eating_rpc.rpc()
			var tree: SceneTree = get_tree()
			if tree == null:
				return
			await tree.create_timer(_mpgm_stagger()).timeout


func continue_eating_for_players():
	if multiplayer.is_server():
		for player in players:
			if not is_inside_tree():
				return
			if player and is_instance_valid(player) and !player.is_dead:
				player.continue_eating_rpc.rpc()
			var tree: SceneTree = get_tree()
			if tree == null:
				return
			await tree.create_timer(_mpgm_stagger()).timeout
