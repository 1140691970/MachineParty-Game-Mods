extends "res://minigames/manufacture_gun/components/player/scripts/manufacture_gun_player.gd"

## 4-12P compatibility override for ManufactureGunPlayer (枪械工厂).
## Based on MachineParty-Overtime:
## 1. Uses `continue` instead of `return` when an adjacent player's workstation enters
##    `interacts_in_range`, so tight 5-12P desk layouts never block interacting with your own
##    workbench or picking up nearby items.
## 2. Guards positional audio RPC broadcasts in `gun_reloaded_rpc`, `set_has_gun_rpc`, and
##    `kill_rpc` so only the server emits the broadcast once per event.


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
func kill_rpc(_killer_network_id: int):
	if player_presence != null and multiplayer.get_unique_id() == player_presence.network_id:
		try_drop_item()

	anim_handler.got_shot()
	if multiplayer.is_server():
		play_death_sound()
	loose_hat_rpc()

	if is_instance_valid(game_instance) and blood_decal_instance != null:
		var blood_decal: Node3D = blood_decal_instance.instantiate() as Node3D
		var player_pos: Vector3 = self.global_position
		game_instance.add_child(blood_decal)
		blood_decal.global_position = Vector3(player_pos.x, 0.2, player_pos.z)

	active = false
	player_collider.disabled = true
	player_name_label.visible = false

	var tree: SceneTree = get_tree()
	if tree != null and is_inside_tree():
		await tree.create_timer(3.0).timeout
	if is_instance_valid(self) and player_presence != null:
		dead.emit(player_presence.network_id, _killer_network_id)
