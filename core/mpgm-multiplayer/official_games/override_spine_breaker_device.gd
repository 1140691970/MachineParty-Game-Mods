extends "res://minigames/spine_breaker/components/device/spine_breaker_device.gd"

## MPGM 4-12P SpineBreakerDevice override:
## Tracks per-device index, tint, speed baseline, retirement state,
## binds attached players to this exact device, and provides a server fuse watchdog.

const MPGM_RETIRE_LIGHT: Color = Color(0.2, 1.0, 0.3)
const MPGM_RETIRE_BLINK: float = 0.6

var mpgm_retired: bool = false
var mpgm_index: int = 1
var mpgm_speed_base: Array = []
var mpgm_tint: Color = Color.WHITE
var mpgm_tex_key: String = ""
var _mpgm_stuck_attached_t: float = 0.0
var _mpgm_invalid_attached_t: float = 0.0
var _mpgm_break_hang_t: float = 0.0
var _mpgm_idle_stall_t: float = 0.0


func mpgm_snap_to_navmesh(fallback_pos: Vector3 = Vector3.INF) -> void:
	if not multiplayer.is_server():
		return
	var target_pt: Vector3 = Vector3.INF
	var probe := Vector3(global_position.x, 0.0, global_position.z)
	if navigation_agent != null:
		var nav_map: RID = navigation_agent.get_navigation_map()
		if nav_map.is_valid() and NavigationServer3D.map_get_iteration_id(nav_map) > 0:
			var cp: Vector3 = NavigationServer3D.map_get_closest_point(nav_map, probe)
			if cp.is_finite() and cp.y >= -1.5 and cp.y <= 2.5:
				target_pt = Vector3(cp.x, maxf(cp.y, 0.0), cp.z)
	if not target_pt.is_finite() and fallback_pos.is_finite():
		target_pt = Vector3(fallback_pos.x, maxf(fallback_pos.y, 0.0), fallback_pos.z)
	if not target_pt.is_finite() and game_instance != null:
		var pool = game_instance.get("_POOL_BAKED")
		if pool is Array and not pool.is_empty():
			var best_d2 := INF
			for row in pool:
				var p: Vector3 = row[0] as Vector3
				var d2 := probe.distance_squared_to(p)
				if d2 < best_d2:
					best_d2 = d2
					target_pt = p
	if target_pt.is_finite():
		global_position = target_pt
		velocity = Vector3.ZERO
		force_update_transform()


func _mpgm_recover_to_idle() -> void:
	attached_to = null
	is_attached = false
	breaking_spine = false
	can_kick = true
	can_proximity_target = true
	can_proximity_attach = true
	set_visibility_rpc.rpc(true)
	set_collision_layer_value(1, true)
	set_collision_mask_value(1, true)
	if global_position.y < -2.0 or global_position.y > 2.5:
		mpgm_snap_to_navmesh()
	if state_machine != null:
		state_machine.transition_to(&"Idle", {"after_break": true})


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not multiplayer.is_server():
		return
	if mpgm_retired or deactivated or state_machine == null or state_machine.current_state == null \
			or game_instance == null or not game_instance.playing or game_instance.finished:
		_mpgm_stuck_attached_t = 0.0
		_mpgm_invalid_attached_t = 0.0
		_mpgm_break_hang_t = 0.0
		_mpgm_idle_stall_t = 0.0
		return

	var sname := String(state_machine.current_state.name)
	# Safety watchdog: Attached state checks (fuse stopped OR victim vanished).
	if sname == "Attached":
		if attached_to == null or not is_instance_valid(attached_to) or not attached_to.active:
			_mpgm_stuck_attached_t = 0.0
			_mpgm_invalid_attached_t += delta
			if _mpgm_invalid_attached_t >= 0.3:
				_mpgm_invalid_attached_t = 0.0
				_mpgm_recover_to_idle()
				return
		elif activation_timer != null and activation_timer.is_stopped() and not breaking_spine:
			_mpgm_invalid_attached_t = 0.0
			_mpgm_stuck_attached_t += delta
			if _mpgm_stuck_attached_t >= 0.25:
				_mpgm_stuck_attached_t = 0.0
				state_machine.transition_to(&"BreakSpine", {"target": attached_to})
				return
		else:
			_mpgm_stuck_attached_t = 0.0
			_mpgm_invalid_attached_t = 0.0
	else:
		_mpgm_stuck_attached_t = 0.0
		_mpgm_invalid_attached_t = 0.0

	# Watchdog: BreakSpine hanging > 3.0s (vanilla break takes ~1.0s).
	if sname == "BreakSpine":
		_mpgm_break_hang_t += delta
		if _mpgm_break_hang_t >= 3.0:
			_mpgm_break_hang_t = 0.0
			var cur_t = state_machine.current_state.get("target")
			if cur_t != null and is_instance_valid(cur_t) and "has_spine_breaker" in cur_t and cur_t.has_spine_breaker:
				cur_t.set_spine_breaker_rpc.rpc(false)
			_mpgm_recover_to_idle()
			return
	else:
		_mpgm_break_hang_t = 0.0

	# Watchdog: Idle stall > 4.5s while round is active -> force retarget.
	if sname == "Idle":
		_mpgm_idle_stall_t += delta
		if _mpgm_idle_stall_t >= 4.5:
			_mpgm_idle_stall_t = 0.0
			if game_instance.has_method("choose_new_target"):
				game_instance.choose_new_target(self)
	else:
		_mpgm_idle_stall_t = 0.0

	# Altitude / out-of-bounds safeguard while grounded.
	if sname == "Follow" or sname == "Idle":
		if global_position.y > 2.5 or global_position.y < -2.0:
			mpgm_snap_to_navmesh()


@rpc("any_peer", "call_local", "reliable")
func try_throw_rpc(
	_start_position: Vector3,
	_direction: Vector3,
	_strength: float,
	thrower: NodePath,
	kick: bool = false
):
	if not multiplayer.is_server():
		return
	if mpgm_retired or deactivated:
		return
	var possible_thrower = get_node_or_null(thrower)
	if possible_thrower == null or not is_instance_valid(possible_thrower):
		return
	var sname := String(state_machine.current_state.name) if (state_machine != null and state_machine.current_state != null) else ""
	if kick:
		if not can_kick or (sname != "Follow" and sname != "Idle"):
			return
	else:
		if sname != "Attached" or attached_to != possible_thrower:
			return

	var safe_pos: Vector3 = _start_position
	if possible_thrower is Node3D and get_world_3d() != null:
		var from_pos: Vector3 = (possible_thrower as Node3D).global_position + Vector3.UP * 0.8
		var to_pos: Vector3 = Vector3(_start_position.x, from_pos.y, _start_position.z)
		if from_pos.distance_squared_to(to_pos) > 0.001:
			var query := PhysicsRayQueryParameters3D.create(from_pos, to_pos)
			var exclude: Array[RID] = []
			if possible_thrower is CollisionObject3D:
				exclude.append((possible_thrower as CollisionObject3D).get_rid())
			if game_instance != null:
				var devs = game_instance.get("_mpgm_devices")
				if devs is Array:
					for d in devs:
						if d is CollisionObject3D and is_instance_valid(d):
							exclude.append((d as CollisionObject3D).get_rid())
				var pnode = game_instance.get("players_node")
				if pnode != null:
					for ch in pnode.get_children():
						if ch is CollisionObject3D and is_instance_valid(ch):
							exclude.append((ch as CollisionObject3D).get_rid())
			query.exclude = exclude
			var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty():
				var hp: Vector3 = hit.get("position", from_pos)
				var hn: Vector3 = hit.get("normal", Vector3.ZERO)
				safe_pos = Vector3(hp.x + hn.x * 0.55, _start_position.y, hp.z + hn.z * 0.55)

	super.try_throw_rpc(safe_pos, _direction, _strength, thrower, kick)


@rpc("any_peer", "call_local", "reliable")
func set_spine_broken_rpc(_position: Vector3):
	if mpgm_retired:
		return
	if multiplayer.is_server() and state_machine != null and state_machine.current_state != null:
		var sname := String(state_machine.current_state.name)
		if sname == "Follow" or sname == "Thrown" \
				or (sname == "Attached" and attached_to != null and is_instance_valid(attached_to)):
			return
	super.set_spine_broken_rpc(_position)


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_bind_rpc(player_path: NodePath) -> void:
	var p = get_node_or_null(player_path)
	if p == null or not is_instance_valid(p):
		return
	if "mpgm_current_device" in p:
		p.mpgm_current_device = self
	if p.has_method("mpgm_set_visual_tint"):
		p.mpgm_set_visual_tint(mpgm_tint, mpgm_tex_key)


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_retire_quiet_rpc(victim_path: NodePath) -> void:
	mpgm_retired = true
	if activation_timer != null:
		activation_timer.stop()
	if light_animation_player != null:
		light_animation_player.stop()
		light_animation_player.speed_scale = MPGM_RETIRE_BLINK
	if status_light != null:
		status_light.light_color = Color.GREEN

	var v = get_node_or_null(victim_path)
	if v != null and is_instance_valid(v):
		if "blink_animation_player" in v and v.blink_animation_player != null:
			var ap: AnimationPlayer = v.blink_animation_player
			var anim: String = ap.current_animation
			if anim == "" and ap.get_animation_list().size() > 0:
				anim = ap.get_animation_list()[0]
			if anim != "":
				ap.play(anim)
			ap.speed_scale = MPGM_RETIRE_BLINK
		if "spine_breaker_light" in v and v.spine_breaker_light != null:
			v.spine_breaker_light.light_color = MPGM_RETIRE_LIGHT
