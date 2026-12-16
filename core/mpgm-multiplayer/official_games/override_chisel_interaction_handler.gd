extends "res://minigames/chisel_gauntlet_multiplayer/components/player/components/interaction_handler/interaction_handler.gd"

## Reliable Submit/Reset button raycast fallback for ChiselGauntlet online multiplayer.
## Prevents Godot SubViewport/CollisionObject3D mouse_entered signals from being missed
## when non-interactive desk colliders, other players' consoles, or rotated seats overlap.

var _mpgm_ray_hover_btn: int = InteractObject.None


func set_active(_active: bool):
	_mpgm_ray_hover_btn = InteractObject.None
	super(_active)


func _mpgm_raycast_button() -> int:
	if not active or GameManager.local_game or submit_button == null or reset_button == null:
		return InteractObject.None
	var vp := get_viewport()
	var cam: Camera3D = player_camera if (player_camera != null and is_instance_valid(player_camera)) else (vp.get_camera_3d() if vp != null else null)
	if vp == null or cam == null or not cam.is_inside_tree():
		return InteractObject.None
	var world := cam.get_world_3d()
	if world == null:
		return InteractObject.None
	var space := world.direct_space_state
	if space == null:
		return InteractObject.None

	var mouse_pos: Vector2 = vp.get_mouse_position()
	var origin: Vector3 = cam.project_ray_origin(mouse_pos)
	var end: Vector3 = origin + cam.project_ray_normal(mouse_pos) * 20.0
	var exclude: Array[RID] = []

	for _step in 8:
		var query := PhysicsRayQueryParameters3D.create(origin, end)
		query.collide_with_bodies = true
		query.collide_with_areas = false
		query.exclude = exclude
		var result: Dictionary = space.intersect_ray(query)
		if result.is_empty():
			return InteractObject.None
		var collider = result.get("collider", null)
		if collider == submit_button:
			return InteractObject.Submit
		if collider == reset_button:
			return InteractObject.Reset
		if collider is Node and cube_segment_parent_node != null and cube_segment_parent_node.is_ancestor_of(collider as Node):
			return InteractObject.None
		if collider is CollisionObject3D:
			exclude.append((collider as CollisionObject3D).get_rid())
		else:
			return InteractObject.None
	return InteractObject.None


func process_mouse_and_keyboard_input(_delta: float) -> void:
	if not GameManager.local_game and active and not GameManager.is_using_controller():
		var hit_btn: int = _mpgm_raycast_button()
		if hit_btn == InteractObject.Submit or hit_btn == InteractObject.Reset:
			active_interact_object = hit_btn
			active_segment = null
			CursorManager.set_cursor_image("hover")
			_mpgm_ray_hover_btn = hit_btn
		elif _mpgm_ray_hover_btn != InteractObject.None:
			if active_interact_object == _mpgm_ray_hover_btn:
				active_interact_object = InteractObject.None
				CursorManager.set_cursor_image("point")
			_mpgm_ray_hover_btn = InteractObject.None
	super(_delta)
