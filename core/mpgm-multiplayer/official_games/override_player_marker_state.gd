extends "res://minigames/shared/states/player_marker_state.gd"

## Fixes `[您]` ("YOU") marker duplicating onto bots, firing twice on re-entry,
## or pointing to stale pre-teleport bounds, and aligns ManufactureGun tutorial keys/anims with vanilla.

var _mpgm_shown_in_state: bool = false


static func _is_bot_id(nid: int) -> bool:
	if nid >= 2147480000:
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var bm = Engine.get_meta(&"mpgm_bots")
		if bm is Dictionary:
			var bots_dict = (bm as Dictionary).get("bots", null)
			if bots_dict is Dictionary and (bots_dict as Dictionary).has(nid):
				return true
			var fn = (bm as Dictionary).get("is_bot", null)
			if fn is Callable and (fn as Callable).is_valid() and bool((fn as Callable).call(nid)):
				return true
	return false


func _local_peer_id() -> int:
	if multiplayer != null and multiplayer.has_multiplayer_peer():
		return int(multiplayer.get_unique_id())
	return 1


func _is_local_human_player(player: Node) -> bool:
	if player == null or not is_instance_valid(player):
		return false
	var presence = player.get("player_presence")
	if presence != null:
		var pid: int = int(presence.get("network_id"))
		if _is_bot_id(pid):
			return false
		return pid == _local_peer_id()
	var net_prop = player.get("network_id")
	if net_prop != null and int(net_prop) != 0:
		var nid: int = int(net_prop)
		if _is_bot_id(nid):
			return false
		return nid == _local_peer_id()
	return player.is_multiplayer_authority()


func enter(_msg: Dictionary = {}) -> void:
	_mpgm_shown_in_state = false
	super(_msg)


func exit(_msg: Dictionary = {}) -> void:
	_mpgm_shown_in_state = false
	super(_msg)


func _pick_workspace_box_index(player: Node) -> int:
	if marker == null:
		return 0
	var boxes = marker.get("bounds_workspaces")
	if not (boxes is Array) or (boxes as Array).is_empty():
		return -1
	var p3: Node3D = player as Node3D
	if p3 != null:
		var best_i: int = -1
		var best_d: float = INF
		for i in range((boxes as Array).size()):
			var b = (boxes as Array)[i]
			if b is Node3D and is_instance_valid(b):
				var b3: Node3D = b as Node3D
				var d: float = Vector2(b3.global_position.x - p3.global_position.x, b3.global_position.z - p3.global_position.z).length()
				if d < best_d:
					best_d = d
					best_i = i
		if best_i >= 0 and best_d < 6.0:
			return best_i
		var gx: float = p3.global_position.x
		var gz: float = p3.global_position.z
		var fallback: int = 0
		if gx > 1.0 and gz < 1.0:
			fallback = 0
		elif gx > 1.0 and gz > 1.0:
			fallback = 1
		elif gx < 1.0 and gz < 1.0:
			fallback = 2
		elif gx < 1.0 and gz > 1.0:
			fallback = 3
		return clampi(fallback, 0, (boxes as Array).size() - 1)
	return 0


func _deactivate_marker(pm: Node) -> void:
	if pm == null or not is_instance_valid(pm):
		return
	if pm.has_method("set_active"):
		pm.set_active(false)
	if pm is Node3D:
		(pm as Node3D).visible = false


func show_player_marker(showing_tutorial: bool = false):
	if _mpgm_shown_in_state:
		return
	_mpgm_shown_in_state = true

	if players_node == null or not is_instance_valid(players_node):
		return

	var target_player: Node = null
	for player in players_node.get_children():
		if not is_instance_valid(player):
			continue
		if target_player == null and _is_local_human_player(player):
			target_player = player
		else:
			_deactivate_marker(player.get("player_marker") as Node)

	if target_player == null:
		return

	var tree: SceneTree = get_tree()
	if tree == null:
		return

	await tree.create_timer(0.5, false).timeout
	if not is_instance_valid(target_player) or not is_inside_tree():
		return

	var pm: Node = target_player.get("player_marker") as Node
	if pm != null and is_instance_valid(pm):
		if pm.has_method("calculate_bounds"):
			var tm = pm.get("target_mesh")
			if tm != null and tm.has_method("get_aabb"):
				pm.set("target_aabb", tm.get_aabb())
			pm.calculate_bounds()
		var upd_int = pm.get("update_interval")
		if upd_int != null:
			pm.set("frame_timer", int(upd_int))
		if pm.has_method("set_active"):
			pm.set_active(true)
		elif pm is Node3D:
			(pm as Node3D).visible = true
	if SoundManager != null:
		SoundManager.play_omni("airplane ding")

	await tree.create_timer(0.8, false).timeout
	if not is_instance_valid(target_player) or not is_inside_tree():
		return

	if showing_tutorial and marker != null and is_instance_valid(marker):
		var ws_index: int = _pick_workspace_box_index(target_player)
		await tree.create_timer(2.0, false).timeout
		if not is_inside_valid_tutorial():
			return

		marker.target_mesh = marker.bounds_recipe
		marker.offset_node = marker.bounds_recipe
		marker.draw_node.custom_string = tr("LOC_CONTROL_RECIPE")
		marker.target_aabb = marker.target_mesh.get_aabb()
		marker.calculate_bounds()
		marker.set_active(true)
		if marker.speaker_show != null and marker.sounds_show.size() > 0:
			marker.speaker_show.stream = marker.sounds_show[0]
			marker.speaker_show.play()

		await tree.create_timer(3.0, false).timeout
		if not is_inside_valid_tutorial():
			return
		marker.animation_player.play("hide_indicator_custom")

		await tree.create_timer(0.4, false).timeout
		if not is_inside_valid_tutorial():
			return

		var boxes = marker.get("bounds_workspaces")
		if ws_index >= 0 and boxes is Array and ws_index < (boxes as Array).size():
			var box = (boxes as Array)[ws_index]
			if is_instance_valid(box):
				marker.target_mesh = box
				marker.offset_node = box
				marker.draw_node.custom_string = tr("LOC_CONTROL_WORKSPACE")
				marker.target_aabb = marker.target_mesh.get_aabb()
				marker.calculate_bounds()
				marker.set_active(true)
				if marker.speaker_show != null and marker.sounds_show.size() > 1:
					marker.speaker_show.stream = marker.sounds_show[1]
					marker.speaker_show.play()

				await tree.create_timer(3.0, false).timeout
				if is_inside_valid_tutorial():
					marker.animation_player.play("hide_indicator_custom")


func is_inside_valid_tutorial() -> bool:
	return is_inside_tree() and marker != null and is_instance_valid(marker)
