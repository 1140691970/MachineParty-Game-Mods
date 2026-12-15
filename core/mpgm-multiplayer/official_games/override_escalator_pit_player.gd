extends "res://minigames/escalator_pit/components/player/scripts/escalator_pit_player.gd"

## 4-12P EscalatorPitPlayer audio-storm guard:
## `kill_rpc` and `show_death_indicator` run on every peer (`call_local`), so in 12P
## every peer previously broadcast `escalator_pit_death` and `escalator_pit_fail_alert`
## back to all peers. Guard both SoundManager RPC broadcasts so only the server (or
## local offline session) emits each sound once while keeping all visual indicators intact.


func show_death_indicator():
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.2, false).timeout
	if not is_inside_tree():
		return
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		SoundManager.play_omni_rpc.rpc(
			"escalator_pit_fail_alert",
			"SFX",
			4,
			randf_range(0.95, 1.05),
		)

	if is_instance_valid(input_indicator):
		input_indicator.visible = false
	if is_instance_valid(win_indicator):
		win_indicator.visible = false
	if is_instance_valid(lose_indicator):
		lose_indicator.visible = true


@rpc("any_peer", "call_local", "reliable")
func kill_rpc():
	if not active:
		return

	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return

	bottom_reached.emit()
	var my_nid: int = int(player_presence.network_id) if (player_presence != null and &"network_id" in player_presence) else (multiplayer.get_unique_id() if multiplayer != null else 1)
	if multiplayer != null and my_nid == multiplayer.get_unique_id() and is_instance_valid(game_instance) and is_instance_valid(game_instance.sequence_character_parent):
		game_instance.sequence_character_parent.visible = false

	active = false
	if is_instance_valid(player_name_label):
		player_name_label.visible = false

	var tween = tree.create_tween().set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_CUBIC).set_parallel(true)
	var blend_time = 0.5
	tween.tween_property(ik_left_hand, "influence", 0, blend_time)
	tween.tween_property(ik_right_hand, "influence", 0, blend_time)
	tween.tween_property(ik_torso, "influence", 0, blend_time)
	tween.tween_property(character_animation_tree, "parameters/death_blend/blend_amount", 1, blend_time)

	if multiplayer == null or not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		SoundManager.play_positional_rpc.rpc(
			"escalator_pit_death",
			global_position,
			"SFX",
			1,
			randf_range(0.95, 1.0),
		)

	show_death_indicator()

	dead.emit(my_nid)

	await tree.create_timer(0.5, false).timeout
	if not is_inside_tree():
		return
	if is_instance_valid(particles_blood):
		particles_blood.emitting = true
	if is_instance_valid(particles_blood2):
		particles_blood2.emitting = true
