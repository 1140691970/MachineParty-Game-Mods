extends "res://minigames/duck_hunt/components/duck_player/scripts/duck_player.gd"

## Compatibility, visibility & multiplayer-sync override for DuckHuntDuckPlayer (猎鸭鸭子):
## 1. Forces bot multiplayer authority to server (peer 1) on ALL peers (including remote Hunters)
##    inside set_player_presence AND force-refreshes MultiplayerSynchronizer peer visibility
##    so Godot 4 SceneReplicationInterface never drops server transform updates.
## 2. Ensures teleport_rpc updates global_position on all peers for bots and guarantees
##    alive bot visuals/meshes stay visible on Layer 1 so remote Hunters always see them.
## 3. Guards shot_rpc against duplicate simultaneous lethal hits from multiple hunters.
## 4. Keeps the 3-second stuck-duck breadcrumb self-rescue so corner snags never trap a duck.

const _STUCK_SECONDS: float = 3.0
const _STUCK_EPSILON: float = 0.05
const _CRUMB_DISTANCE: float = 1.0

var _mpgm_stuck_t: float = 0.0
var _mpgm_prev_pos: Vector3 = Vector3.ZERO
var _mpgm_crumb: Vector3 = Vector3.ZERO
var _mpgm_crumb_set: bool = false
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
			# Toggle public_visibility so Godot 4 forces a visibility refresh after authority bounce.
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
	var alive_now: bool = (not ("active" in self) or bool(get("active"))) and (not ("health" in self) or int(get("health")) > 0)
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
	# Guarantee Layer 1 visibility on character meshes so remote Hunter cameras never cull bots.
	var stack: Array[Node] = [self]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is VisualInstance3D and not (cur is GPUParticles3D):
			var vi := cur as VisualInstance3D
			if not vi.get_layer_mask_value(1):
				vi.set_layer_mask_value(1, true)
		for ch in cur.get_children():
			stack.append(ch)


func mpgm_apply_remote_bot_pose(pos: Vector3, yaw: float, moving: bool, crouching: bool, alive: bool, snap: bool, blend_t: float) -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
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
	if "is_crouching" in self:
		set("is_crouching", crouching)
	if "animation_tree" in self:
		var at = get("animation_tree")
		if at is AnimationTree and is_instance_valid(at):
			var target_blend: float = 1.0 if (moving and alive) else 0.0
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
		var is_srv: bool = multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server()
		set_physics_process(is_srv)
		mpgm_ensure_bot_visible()


@rpc("any_peer", "call_local", "reliable")
func shot_rpc(_damage: int):
	if not active or health <= 0:
		return
	super(_damage)


@rpc("any_peer", "call_local", "reliable")
func teleport_rpc(_position: Vector3):
	super(_position)
	if _mpgm_is_bot:
		global_position = _position
		mpgm_ensure_bot_visible()
	_mpgm_crumb = _position
	_mpgm_prev_pos = _position
	_mpgm_crumb_set = true
	_mpgm_stuck_t = 0.0


func _physics_process(delta: float) -> void:
	super(delta)
	_mpgm_check_stuck(delta)


func _mpgm_check_stuck(delta: float) -> void:
	if not active or health <= 0 or player_presence == null or _mpgm_is_bot:
		_mpgm_stuck_t = 0.0
		return
	if not GameManager.local_game and not is_multiplayer_authority():
		return
	if not _mpgm_crumb_set:
		_mpgm_crumb = global_position
		_mpgm_prev_pos = global_position
		_mpgm_crumb_set = true
		return

	var moved: float = global_position.distance_to(_mpgm_prev_pos)
	_mpgm_prev_pos = global_position
	if global_position.distance_to(_mpgm_crumb) >= _CRUMB_DISTANCE:
		_mpgm_crumb = global_position
	if movement_input.length() <= 0.1 or moved >= _STUCK_EPSILON:
		_mpgm_stuck_t = 0.0
		return

	_mpgm_stuck_t += delta
	if _mpgm_stuck_t >= _STUCK_SECONDS:
		_mpgm_stuck_t = 0.0
		teleport_rpc.rpc(_mpgm_crumb)
