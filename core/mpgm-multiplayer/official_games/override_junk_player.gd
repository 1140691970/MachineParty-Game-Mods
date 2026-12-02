extends "res://minigames/junk_platform/components/player/scripts/junk_platform_player.gd"

## Overtime fix for JunkPlatformPlayer:
## Skips grabbing a junk cube that is already held by another player.


func update_interaction(_delta: float) -> void:
	if player_presence == null or not active:
		return
	if not in_grab_area.is_empty() and held_item == null:
		if DynamicInput.is_action_just_pressed(player_presence.device_id, "action_1"):
			for item in in_grab_area:
				if item != null and is_instance_valid(item):
					if item.held_by_player != null and is_instance_valid(item.held_by_player) and item.held_by_player != self:
						continue
					held_item = item
					grab_area.set_collision_layer_value(grab_layer, false)
					held_item.set_held_rpc.rpc(true, get_path())
					held_item.freeze = true
					return
	super(_delta)
