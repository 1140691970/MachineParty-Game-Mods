extends "res://minigames/exploding_collar_race/components/player/scripts/exploding_collar_race_player.gd"

## Compatibility, visibility & sync override for ExplodingCollarRacePlayer (扫雷 / 地雷阵):
## 1. Enforces server authority (peer 1) on ALL peers for bots inside set_player_presence
##    AND force-refreshes MultiplayerSynchronizer peer visibility so Godot 4 never drops
##    server transform updates (fixing the "footprints only, invisible bot" bug).
## 2. Guarantees alive bot meshes stay visible on Layer 1 and drives smooth client-side
##    position/yaw interpolation + walk animation updates via mpgm_apply_remote_bot_pose().

var _mpgm_is_bot: bool = false
var _mpgm_vis_ensured: bool = false


static func _is_bot_id(nid: int) -> bool:
	if nid >= 2147480000:
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var bm = Engine.get_meta(&"mpgm_bots")
		if bm is Dictionary:
			var bots_dict = (bm as Dictionary).get("bots", null)
			if bots_dict is Dictionary and (bots_dict as Dictionary).has(nid):
				return true
	return false


func _force_bot_authority(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	root.set_multiplayer_authority(1, true)
	var is_srv: bool = multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server()
	var peers: PackedInt32Array = multiplayer.get_peers() if is_srv else PackedInt32Array()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MultiplayerSynchronizer:
			var sync := cur as MultiplayerSynchronizer
			sync.set_multiplayer_authority(1, false)
			sync.public_visibility = false
			sync.public_visibility = true
			if sync.has_method("update_visibility"):
				sync.update_visibility(0)
			if is_srv:
				for peer_id in peers:
					sync.set_visibility_for(int(peer_id), true)
		for ch in cur.get_children():
			stack.append(ch)


func mpgm_ensure_bot_visible() -> void:
	if not _mpgm_is_bot:
		return
	var alive_now: bool = (not ("active" in self) or bool(get("active"))) and (not ("is_dead" in self) or not bool(get("is_dead")))
	if not alive_now:
		return
	if not visible:
		visible = true
	if "visuals" in self:
		var vis = get("visuals")
		if vis is Node3D and is_instance_valid(vis) and not (vis as Node3D).visible:
			(vis as Node3D).visible = true
	if _mpgm_vis_ensured:
		return
	_mpgm_vis_ensured = true
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is VisualInstance3D and not (cur is GPUParticles3D):
			var vi := cur as VisualInstance3D
			if not vi.get_layer_mask_value(1):
				vi.set_layer_mask_value(1, true)
		for ch in cur.get_children():
			stack.append(ch)


func mpgm_apply_remote_bot_pose(pos: Vector3, yaw: float, moving: bool, alive: bool, snap: bool, blend_t: float) -> void:
	if not _mpgm_is_bot:
		_mpgm_is_bot = true
	if get_multiplayer_authority() != 1:
		_force_bot_authority(self)
	if snap or global_position.distance_squared_to(pos) > 6.25:
		global_position = pos
	elif global_position.distance_squared_to(pos) > 0.0025:
		global_position = global_position.lerp(pos, blend_t)
	if "visuals" in self:
		var vis = get("visuals")
		if vis is Node3D and is_instance_valid(vis):
			(vis as Node3D).rotation.y = yaw if snap else lerp_angle((vis as Node3D).rotation.y, yaw, blend_t)
			if alive and not (vis as Node3D).visible:
				(vis as Node3D).visible = true
	else:
		rotation.y = yaw if snap else lerp_angle(rotation.y, yaw, blend_t)
	if alive:
		mpgm_ensure_bot_visible()
	if "animation_tree" in self:
		var at = get("animation_tree")
		if at is AnimationTree and is_instance_valid(at):
			var target_blend: float = 1.0 if moving else 0.0
			for param_path in [
				"parameters/blend_run stand/blend_amount",
				"parameters/blend_walk/blend_amount",
				"parameters/move_blend/blend_amount",
			]:
				if (at as AnimationTree).get(param_path) != null:
					var cur_b: float = float((at as AnimationTree).get(param_path))
					(at as AnimationTree).set(param_path, target_blend if snap else lerpf(cur_b, target_blend, blend_t))
					break


@rpc("any_peer", "call_local", "reliable")
func set_player_presence(_network_id: int):
	super(_network_id)
	_mpgm_is_bot = _is_bot_id(_network_id)
	if not GameManager.local_game and _mpgm_is_bot:
		_force_bot_authority(self)
		set_process_input(false)
		set_process_unhandled_input(false)
		var is_srv: bool = multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server()
		set_physics_process(is_srv)
		mpgm_ensure_bot_visible()
