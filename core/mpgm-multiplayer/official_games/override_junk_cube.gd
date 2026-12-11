extends "res://minigames/junk_platform/components/junk_cube_rigidbody/junk_platform_cube_rigidbody.gd"

## Overtime fix for JunkCubeRigidbody:
## 1. Clears stale collision exceptions when two players grab the same cube in one frame.
## 2. Hides drop_shadow on reset_rpc() so idle-recycled cubes don't leave permanent dark decals.


@rpc("any_peer", "call_local", "reliable")
func set_held_rpc(held: bool, _held_by: NodePath):
	var claimer: Node = get_node_or_null(_held_by)
	if claimer == null:
		return
	if held_by_player != null and is_instance_valid(held_by_player) and held_by_player != claimer:
		remove_collision_exception_with(held_by_player)
	super(held, _held_by)


@rpc("any_peer", "call_local", "reliable")
func reset_rpc():
	if held_by_player != null and is_instance_valid(held_by_player):
		remove_collision_exception_with(held_by_player)
	held_by = null
	held_by_player = null
	if drop_shadow != null:
		drop_shadow.visible = false
	super()
