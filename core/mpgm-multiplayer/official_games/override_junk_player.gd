extends "res://minigames/junk_platform/components/player/scripts/junk_platform_player.gd"

## Overtime fix for JunkPlatformPlayer:
## Skips grabbing a junk cube that is already held by another player.


func update_interaction(_delta: float) -> void:
	if player_presence == null or not active or is_hit:
		return
	if GameManager.local_game and not player_presence.local_controller_connected:
		return
	var i: int = in_grab_area.size() - 1
	while i >= 0:
		var cand = in_grab_area[i]
		if cand == null or not is_instance_valid(cand):
			in_grab_area.remove_at(i)
		i -= 1

	if not in_grab_area.is_empty() and held_item == null:
		if DynamicInput.is_action_just_pressed(player_presence.device_id, "action_1"):
			for item in in_grab_area:
				if item == null or not is_instance_valid(item) or not item.active:
					continue
				if item.held_by != null and is_instance_valid(item.held_by):
					continue
				if item.held_by_player != null and is_instance_valid(item.held_by_player) and item.held_by_player != self:
					continue
				held_item = item
				grab_area.set_collision_layer_value(grab_layer, false)
				held_item.set_held_rpc.rpc(true, get_path())
				held_item.freeze = true
				if junk_model != null:
					junk_model.visible = true
				grab_item_rpc.rpc()
				return
			return
	super(_delta)


@rpc("any_peer", "call_local", "reliable")
func grab_item_rpc():
	if junk_model != null:
		junk_model.visible = true
	super()


@rpc("any_peer", "call_local", "reliable")
func throw_item_rpc():
	if junk_model != null:
		junk_model.visible = false
	super()
