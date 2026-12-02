extends "res://minigames/green_pea/components/coach_handler/green_pea_coach.gd"

## Dynamic 4-12P support for GreenPeaCoach (matches Overtime architecture without mutating AnimationLibrary):
## - Maps extra seats 4..15 to vanilla coach_shoot_position_0..3 via _mpgm_anim_index().
## - Keeps decals_by_seat_index padded before calling vanilla gun_shot_visuals().
## - Keeps AnimTree toggle intact so both independent coaches play vanilla read/look & shoot animations.
## - Dilutes stagger wait across player count (MPGM_STAGGER_BUDGET).

const MPGM_STAGGER_BUDGET: float = 1.2
var mp8_anim_by_seat: Array = []
var mpgm_is_secondary_coach: bool = false


func _ready() -> void:
	super._ready()
	if mpgm_is_secondary_coach:
		_mpgm_tune_secondary_audio()


func _mpgm_tune_secondary_audio() -> void:
	if speaker_drone != null:
		speaker_drone.volume_db = -3.0


func mpgm_configure_secondary(is_secondary: bool) -> void:
	mpgm_is_secondary_coach = is_secondary
	if is_secondary:
		_mpgm_tune_secondary_audio()


func start_reading():
	if anim_tree_coach != null:
		anim_tree_coach.active = true
	super()


func register_mpgm_animations(seat_map: Array) -> void:
	mp8_anim_by_seat = seat_map.duplicate()


func _mpgm_anim_index(seat: int) -> int:
	if seat >= 0 and seat < mp8_anim_by_seat.size():
		return int(mp8_anim_by_seat[seat])
	return clampi(seat, 0, 3)


func shoot_player(seat_position_to_shoot: int):
	if anim_coach == null:
		return
	if multiplayer.is_server():
		pause_eating_for_players(seat_position_to_shoot)
	if anim_tree_coach != null:
		anim_tree_coach.active = false
	anim_coach.play("coach_deagle_ready_up", 0.5)
	await get_tree().create_timer(1.1, false).timeout
	if not is_inside_tree():
		return
	var anim_name: String = "coach_shoot_position_" + str(_mpgm_anim_index(seat_position_to_shoot))
	anim_coach.play(anim_name, 0.2)
	if decals_by_seat_index != null and not decals_by_seat_index.is_empty():
		while decals_by_seat_index.size() <= seat_position_to_shoot:
			decals_by_seat_index.append(decals_by_seat_index[0])
	gun_shot_visuals(seat_position_to_shoot)
	await get_tree().create_timer(4.0, false).timeout
	if not is_inside_tree():
		return
	if multiplayer.is_server():
		continue_eating_for_players()
	execution_finished.emit()


func _mpgm_stagger() -> float:
	return randf_range(0.0, MPGM_STAGGER_BUDGET / float(maxi(players.size(), 1)))


func pause_eating_for_players(position_being_shot: int):
	if multiplayer.is_server():
		for player in players:
			if player and !player.is_dead and player.player_seat_position != position_being_shot:
				player.pause_eating_rpc.rpc()
			await get_tree().create_timer(_mpgm_stagger()).timeout


func continue_eating_for_players():
	if multiplayer.is_server():
		for player in players:
			if player and !player.is_dead:
				player.continue_eating_rpc.rpc()
			await get_tree().create_timer(_mpgm_stagger()).timeout
