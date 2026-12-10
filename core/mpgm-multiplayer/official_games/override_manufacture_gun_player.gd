extends "res://minigames/manufacture_gun/components/player/scripts/manufacture_gun_player.gd"

## 4-12P compatibility & crash/freeze fix for ManufactureGunPlayer (枪械工厂).
## 1. Uses `continue` instead of `return` when an adjacent player's workstation enters
##    `interacts_in_range`, so tight 5-12P desk layouts never block interacting with your own
##    workbench or picking up nearby items.
## 2. Guards positional audio RPC broadcasts in `gun_reloaded_rpc`, `set_has_gun_rpc`, and
##    `kill_rpc` so only the server emits the broadcast once per event.
## 3. Scales gun cooldown & hit sphere per player count (`mpgm_set_gun_power_rpc`) without
##    mutating shared resources.
## 4. Prevents self-hit / re-kill in `handle_gun()`, null-guards `gun_shot_rpc()` / `loose_hat_rpc()`
##    with automatic smoke particle cleanup, and makes `kill_rpc()` strictly idempotent.

var mpgm_gun_power: float = 1.0
var _mpgm_cd_base: float = -1.0
var _mpgm_area_base_pos: Vector3 = Vector3.INF


@rpc("any_peer", "call_local", "reliable")
func mpgm_set_gun_power_rpc(m: float) -> void:
	mpgm_gun_power = maxf(0.05, m)
	if _mpgm_cd_base < 0.0:
		_mpgm_cd_base = shoot_cooldown
	if _mpgm_area_base_pos == Vector3.INF and is_instance_valid(gun_shot_area):
		_mpgm_area_base_pos = gun_shot_area.position
	shoot_cooldown = _mpgm_cd_base / mpgm_gun_power
	if is_instance_valid(gun_shot_area):
		gun_shot_area.position = _mpgm_area_base_pos * mpgm_gun_power
		gun_shot_area.scale = Vector3.ONE * mpgm_gun_power


func handle_gun(_delta: float):
	if not active or finished or not has_gun or player_presence == null or not is_instance_valid(gun_shot_area):
		return
	if shoot_cooldown_timer <= 0.0 and DynamicInput.is_action_just_pressed(player_presence.device_id, "action_1"):
		var overlapping_bodies: Array = gun_shot_area.get_overlapping_bodies()
		for body in overlapping_bodies:
			if body == self or not is_instance_valid(body):
				continue
			if body is ManufactureGunPlayer:
				if not bool(body.get("active")) or bool(body.get("finished")):
					continue
				body.kill_rpc.rpc(player_presence.network_id)
		gun_shot_rpc.rpc()
		shoot_cooldown_timer = shoot_cooldown


func handle_interaction(_delta: float):
	if not active or finished or has_gun or player_presence == null:
		return

	if DynamicInput.is_action_just_pressed(player_presence.device_id, "action_2"):
		if held_item_reference and held_item_variation != ManufactureGunItem.Variation.None:
			for i in interacts_in_range:
				if i is ManufactureGunWorkstation:
					if i.player_presence == null or i.player_presence.network_id != player_presence.network_id:
						continue
					if i.can_interact:
						if i.current_item_sequence_index >= 0 and i.current_item_sequence_index < i.item_sequence.size() and held_item_variation == i.item_sequence[i.current_item_sequence_index]:
							item_used.emit(held_item_variation)
							play_insert_item_into_workbench_sound()
							if not ManufactureGunItem.NonConsumableItems.has(held_item_variation):
								set_item_variation_rpc.rpc(ManufactureGunItem.Variation.None)
							i.increment_item_sequence()
						else:
							i.wrong_item_tried()
						return
		try_drop_item()

	if DynamicInput.is_action_just_pressed(player_presence.device_id, "action_1"):
		for i in interacts_in_range:
			if i is ManufactureGunWorkstation:
				if i.player_presence == null or i.player_presence.network_id != player_presence.network_id:
					continue
				if i.has_gun and held_item_variation == ManufactureGunItem.Variation.None:
					set_has_gun_rpc.rpc(true)
					i.set_has_gun_rpc.rpc(false)
					return
			elif i is ManufactureGunItem:
				if held_item_variation == ManufactureGunItem.Variation.None:
					held_item_reference = i
					item_picked_up.emit(held_item_reference.variation)
					play_pickup_item_sound(held_item_reference.variation)
					set_item_variation_rpc.rpc(held_item_reference.variation)
					held_item_reference.set_variation_rpc.rpc(ManufactureGunItem.Variation.None, false)
					held_item_reference.teleport_rpc.rpc(Vector3.DOWN * 999, Vector3.ZERO)
					return


@rpc("any_peer", "call_local", "reliable")
func gun_reloaded_rpc():
	anim_indicator.play("reloaded")
	if not multiplayer.is_server():
		return
	SoundManager.play_positional_rpc.rpc(
		"manufacture_gun_reload",
		global_position,
		"MINIGAME_SFX",
		1,
		randf_range(0.95, 1.05)
	)


@rpc("any_peer", "call_local", "reliable")
func set_has_gun_rpc(_has_gun: bool):
	has_gun = _has_gun
	gun_picked_up.emit()
	if multiplayer.is_server():
		play_pickup_gun_sound()


@rpc("any_peer", "call_local", "reliable")
func gun_shot_rpc():
	if is_instance_valid(anim_handler):
		anim_handler.gun_shot()
	if is_instance_valid(anim_indicator):
		anim_indicator.play("fired")
	if is_instance_valid(shaker_main_camera):
		shaker_main_camera.force_stop_shake()
		shaker_main_camera.play_shake()

	if gun_fire_smoke_instance != null and is_instance_valid(gun_fire_smoke_instance_parent):
		var smoke_inst := gun_fire_smoke_instance.instantiate()
		if smoke_inst is GPUParticles3D:
			var smoke_particles := smoke_inst as GPUParticles3D
			gun_fire_smoke_instance_parent.add_child(smoke_particles)
			var pos_particles: Vector3 = smoke_particles.global_position
			if is_instance_valid(game_instance):
				smoke_particles.get_parent().remove_child(smoke_particles)
				game_instance.add_child(smoke_particles)
				smoke_particles.global_position = pos_particles
			smoke_particles.emitting = true
			var tree: SceneTree = get_tree()
			if tree != null:
				tree.create_timer(3.0, false).timeout.connect(func() -> void:
					if is_instance_valid(smoke_particles):
						smoke_particles.queue_free()
				, CONNECT_ONE_SHOT)
		elif smoke_inst != null:
			smoke_inst.queue_free()

	if is_instance_valid(anim_smoke_emitter_after_fire):
		anim_smoke_emitter_after_fire.play("RESET")
		anim_smoke_emitter_after_fire.play("change amount ratio")

	if is_instance_valid(gunshot_audio_player):
		gunshot_audio_player.pitch_scale = randf_range(0.95, 1.05)
		gunshot_audio_player.play()


@rpc("any_peer", "call_local", "reliable")
func loose_hat_rpc():
	if is_instance_valid(customization_assigner):
		customization_assigner.hide_hat()
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		if player_presence != null and is_instance_valid(player_presence) and player_presence.customization.size() > 0:
			if PropManager != null and is_instance_valid(visuals):
				PropManager.spawn_rpc.rpc(
					"hat_gib",
					global_position + Vector3.UP * 6.0,
					visuals.global_rotation_degrees,
					Vector3.ONE,
					player_presence.customization[0],
				)


@rpc("any_peer", "call_local", "reliable")
func kill_rpc(_killer_network_id: int):
	if not active:
		return
	active = false

	if player_presence != null and is_instance_valid(player_presence) and multiplayer != null and multiplayer.get_unique_id() == player_presence.network_id:
		try_drop_item()

	if is_instance_valid(anim_handler):
		anim_handler.got_shot()
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		play_death_sound()
	if player_presence != null and is_instance_valid(player_presence):
		loose_hat_rpc()

	if is_instance_valid(game_instance) and blood_decal_instance != null:
		var blood_decal: Node3D = blood_decal_instance.instantiate() as Node3D
		if blood_decal != null:
			var player_pos: Vector3 = self.global_position
			game_instance.add_child(blood_decal)
			blood_decal.global_position = Vector3(player_pos.x, 0.2, player_pos.z)

	if is_instance_valid(player_collider):
		player_collider.disabled = true
	if is_instance_valid(player_name_label):
		player_name_label.visible = false

	var tree: SceneTree = get_tree()
	if tree != null and is_inside_tree():
		await tree.create_timer(3.0).timeout
	if is_instance_valid(self) and is_inside_tree() and player_presence != null and is_instance_valid(player_presence):
		dead.emit(player_presence.network_id, _killer_network_id)
