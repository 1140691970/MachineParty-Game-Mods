extends "res://minigames/green_pea/components/coach_handler/green_pea_coach.gd"

## Dynamic 4-12P support for GreenPeaCoach (matches Overtime architecture without mutating AnimationLibrary):
## - Maps extra seats 4..11 to vanilla coach_shoot_position_0..3 via _mpgm_anim_index().
## - Keeps decals_by_seat_index padded before calling vanilla gun_shot_visuals().
## - Cleanly resets AnimationPlayer (stop + seek(0.0, true)) and guards serial execution so EVERY
##   execution (1st, 2nd, 3rd...) reliably plays the full stand-up + aim + shoot animation.
## - Dilutes stagger wait across player count (MPGM_STAGGER_BUDGET).

const MPGM_STAGGER_BUDGET: float = 1.2
var _mpgm_anim_by_seat: Array = []
var mpgm_is_secondary_coach: bool = false
var _mpgm_shoot_serial: int = 0
var _mpgm_base_yaw_saved: bool = false
var _mpgm_base_yaw: float = 0.0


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


func start_reading():
	_mpgm_restore_base_yaw()
	if anim_coach != null:
		anim_coach.stop(true)
	if anim_tree_coach != null:
		anim_tree_coach.active = true
	super()


func register_mpgm_animations(seat_map: Array) -> void:
	_mpgm_anim_by_seat = seat_map.duplicate()


func _mpgm_anim_index(seat: int) -> int:
	if seat >= 0 and seat < _mpgm_anim_by_seat.size():
		return int(_mpgm_anim_by_seat[seat])
	return clampi(seat, 0, 3)


func _mpgm_find_player_by_seat(seat_idx: int) -> Node3D:
	for p in players:
		if p != null and is_instance_valid(p) and "player_seat_position" in p:
			if int(p.player_seat_position) == seat_idx and p is Node3D:
				return p as Node3D
	return null


func _mpgm_aim_toward_seat(seat_position_to_shoot: int) -> void:
	if not _mpgm_base_yaw_saved:
		_mpgm_base_yaw = rotation.y
		_mpgm_base_yaw_saved = true
	_mpgm_restore_base_yaw()
	# Keep 1-4P 100% vanilla; for 5-12P apply a bounded yaw trim toward the exact violator seat.
	if players.size() <= 4:
		return
	var target: Node3D = _mpgm_find_player_by_seat(seat_position_to_shoot)
	if target == null:
		return
	var ref_anim_idx: int = _mpgm_anim_index(seat_position_to_shoot)
	var ref_player: Node3D = _mpgm_find_player_by_seat(ref_anim_idx)
	if ref_player == null or ref_player == target:
		return
	var to_target := Vector2(target.global_position.x - global_position.x, target.global_position.z - global_position.z)
	var to_ref := Vector2(ref_player.global_position.x - global_position.x, ref_player.global_position.z - global_position.z)
	if to_target.length_squared() < 0.01 or to_ref.length_squared() < 0.01:
		return
	var ang_target: float = atan2(to_target.x, to_target.y)
	var ang_ref: float = atan2(to_ref.x, to_ref.y)
	var delta_yaw: float = clampf(wrapf(ang_target - ang_ref, -PI, PI), -0.38, 0.38)
	rotation.y = _mpgm_base_yaw + delta_yaw


func shoot_player(seat_position_to_shoot: int):
	if anim_coach == null:
		return
	_mpgm_shoot_serial += 1
	var serial: int = _mpgm_shoot_serial

	if multiplayer.is_server():
		pause_eating_for_players(seat_position_to_shoot)

	# Disable AnimationTree and hard-reset AnimationPlayer so 2nd+ executions always replay
	# the full stand-up + deagle draw animation from frame 0.
	if anim_tree_coach != null:
		anim_tree_coach.active = false
	_mpgm_restore_base_yaw()
	anim_coach.stop(true)
	anim_coach.play("coach_deagle_ready_up", 0.25)
	anim_coach.seek(0.0, true)

	await get_tree().create_timer(1.1, false).timeout
	if not is_inside_tree() or serial != _mpgm_shoot_serial:
		return

	_mpgm_aim_toward_seat(seat_position_to_shoot)
	var anim_name: String = "coach_shoot_position_" + str(_mpgm_anim_index(seat_position_to_shoot))
	anim_coach.stop(true)
	anim_coach.play(anim_name, 0.15)
	anim_coach.seek(0.0, true)

	if decals_by_seat_index != null and not decals_by_seat_index.is_empty():
		while decals_by_seat_index.size() <= seat_position_to_shoot:
			decals_by_seat_index.append(decals_by_seat_index[0])
	gun_shot_visuals(seat_position_to_shoot)

	await get_tree().create_timer(4.0, false).timeout
	if not is_inside_tree() or serial != _mpgm_shoot_serial:
		return

	_mpgm_restore_base_yaw()
	anim_coach.stop(true)
	if multiplayer.is_server():
		continue_eating_for_players()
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
