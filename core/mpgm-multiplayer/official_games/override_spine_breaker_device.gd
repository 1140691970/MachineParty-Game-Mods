extends "res://minigames/spine_breaker/components/device/spine_breaker_device.gd"

## MPGM 4-12P SpineBreakerDevice override:
## Tracks per-device index, tint, speed baseline, retirement state,
## binds attached players to this exact device, and provides a server fuse watchdog.

var mpgm_retired: bool = false
var mpgm_index: int = 1
var mpgm_speed_base: Array = []
var mpgm_tint: Color = Color.WHITE
var mpgm_tex_key: String = ""
var _mpgm_stuck_attached_t: float = 0.0
var _mpgm_invalid_attached_t: float = 0.0
var _mpgm_break_hang_t: float = 0.0
var _mpgm_idle_stall_t: float = 0.0


func _ready() -> void:
	super._ready()
	if not multiplayer.is_server():
		if state_machine != null:
			state_machine.set_process(false)
			state_machine.set_physics_process(false)
		if player_attach_area != null:
			player_attach_area.set_deferred(&"monitoring", false)
		if player_proximity_area != null:
			player_proximity_area.set_deferred(&"monitoring", false)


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
	if mpgm_retired or deactivated:
		return
	attached_to = null
	breaking_spine = false
	set_is_attached_rpc.rpc(false)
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
	if mpgm_retired and not deactivated and state_machine != null and state_machine.current_state != null \
			and String(state_machine.current_state.name) == "BreakSpine":
		_mpgm_break_hang_t += delta
		if _mpgm_break_hang_t >= 3.0:
			_mpgm_break_hang_t = 0.0
			zz_mpgm_retire_quiet_rpc.rpc(NodePath(""))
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

	# Watchdog: Idle/Empty stall > 4.5s while round is active -> force retarget.
	if sname == "Idle" or sname == "Empty":
		_mpgm_idle_stall_t += delta
		if _mpgm_idle_stall_t >= 4.5:
			_mpgm_idle_stall_t = 0.0
			if global_position.y < -2.0 or global_position.y > 2.5:
				mpgm_snap_to_navmesh()
			if not visible:
				set_visibility_rpc.rpc(true)
			if is_attached:
				set_is_attached_rpc.rpc(false)
			set_collision_layer_value(1, true)
			set_collision_mask_value(1, true)
			can_proximity_target = true
			can_proximity_attach = true
			if game_instance.has_method(&"choose_new_target"):
				game_instance.call(&"choose_new_target", self)
	else:
		_mpgm_idle_stall_t = 0.0

	# Altitude / out-of-bounds & visibility safeguard while grounded.
	if sname == "Follow" or sname == "Idle":
		if global_position.y > 2.5 or global_position.y < -2.0:
			mpgm_snap_to_navmesh()
		if sname == "Follow" and not visible:
			set_visibility_rpc.rpc(true)


func player_disconnected(player_instance: SpineBreakerPlayer):
	if not multiplayer.is_server():
		return
	if players_in_proximity.has(player_instance):
		players_in_proximity.erase(player_instance)
	if thrown_collision_exceptions.has(player_instance):
		thrown_collision_exceptions.erase(player_instance)
	var cur = state_machine.current_state if state_machine != null else null
	var sname := String(cur.name) if cur != null else ""
	if mpgm_retired:
		if sname == "BreakSpine" and cur.get("target") == player_instance:
			zz_mpgm_retire_quiet_rpc.rpc(NodePath(""))
		return
	if deactivated:
		return
	if sname == "Follow" and cur.get("target") == player_instance:
		cur.set("target", null)
	if sname == "Thrown" and cur.get("thrower") == player_instance:
		cur.set("thrower", null)
	if attached_to == player_instance or (sname == "BreakSpine" and cur.get("target") == player_instance):
		var drop_pos: Vector3 = player_instance.global_position if is_instance_valid(player_instance) else Vector3.INF
		if activation_timer != null:
			activation_timer.stop()
		if light_animation_player != null:
			light_animation_player.stop()
		mpgm_snap_to_navmesh(drop_pos)
		_mpgm_recover_to_idle()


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
	var dir_out: Vector3 = _direction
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
				var hn_xz := Vector3(hn.x, 0.0, hn.z)
				if hn_xz.length_squared() > 0.001:
					hn_xz = hn_xz.normalized()
					safe_pos = Vector3(hp.x + hn_xz.x * 0.55, _start_position.y, hp.z + hn_xz.z * 0.55)
					if dir_out.dot(hn_xz) < 0.0:
						var deflected: Vector3 = dir_out - hn_xz * (dir_out.dot(hn_xz) * 1.4)
						dir_out = deflected.normalized() if deflected.length_squared() > 0.01 else hn_xz
				else:
					safe_pos = Vector3(hp.x + hn.x * 0.55, _start_position.y, hp.z + hn.z * 0.55)

	super.try_throw_rpc(safe_pos, dir_out, _strength, thrower, kick)


@rpc("any_peer", "call_local", "reliable")
func set_spine_broken_rpc(_position: Vector3):
	if mpgm_retired:
		return
	if multiplayer.is_server() and state_machine != null and state_machine.current_state != null:
		var sname := String(state_machine.current_state.name)
		if sname != "BreakSpine" and not (sname == "Idle" and attached_to == null and global_position.distance_squared_to(_position) <= 4.0):
			return
	super.set_spine_broken_rpc(_position)


@rpc("any_peer", "call_local", "reliable")
func spine_broken_exited_rpc():
	if mpgm_retired:
		return
	super.spine_broken_exited_rpc()
	set_collision_layer_value(1, true)
	set_collision_mask_value(1, true)
	can_proximity_target = true
	can_proximity_attach = true


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_unretire_rpc(pos: Vector3) -> void:
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.get_remote_sender_id() > 1:
		return
	mpgm_retired = false
	deactivated = false
	attached_to = null
	is_attached = false
	breaking_spine = false
	can_kick = true
	can_proximity_target = true
	can_proximity_attach = true
	visible = true
	velocity = Vector3.ZERO
	if pos.is_finite():
		global_position = pos
		force_update_transform()
	set_collision_layer_value(1, true)
	set_collision_mask_value(1, true)
	if multiplayer.is_server():
		if player_attach_area != null:
			player_attach_area.set_deferred(&"monitoring", true)
		if player_proximity_area != null:
			player_proximity_area.set_deferred(&"monitoring", true)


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
	attached_to = null
	is_attached = false
	breaking_spine = false
	can_kick = false
	can_proximity_target = false
	can_proximity_attach = false
	if activation_timer != null:
		activation_timer.stop()
	if light_animation_player != null:
		light_animation_player.stop()
	visible = false
	velocity = Vector3.ZERO
	global_position = Vector3(0.0, -100.0, 0.0)
	call_deferred(&"set_collision_layer_value", 1, false)
	call_deferred(&"set_collision_mask_value", 1, false)
	if player_attach_area != null:
		player_attach_area.set_deferred(&"monitoring", false)
	if player_proximity_area != null:
		player_proximity_area.set_deferred(&"monitoring", false)

	var v = get_node_or_null(victim_path)
	if v != null and is_instance_valid(v):
		if v.has_method("_mpgm_hide_attached_visuals"):
			v._mpgm_hide_attached_visuals()
		else:
			if "has_spine_breaker" in v:
				v.has_spine_breaker = false
			if "spine_breaker_visual" in v and v.spine_breaker_visual != null:
				v.spine_breaker_visual.visible = false
			if v.has_method("set_spinebreaker_visuals"):
				v.set_spinebreaker_visuals()

	if multiplayer.is_server() and state_machine != null:
		state_machine.call_deferred(&"transition_to", &"Idle")
