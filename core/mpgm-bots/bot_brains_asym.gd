extends RefCounted

## Asymmetric Role Bot Brains (2 official minigames / 3 player scripts):
## 15a. DuckHunt Duck (猎鸭 - 鸭子)
## 15b. DuckHunt Hunter (猎鸭 - 猎人)
## 16.  KnifeAtTheOffice (内部暗手)


class BaseAsymBrain:
	var profile: Dictionary = {}
	var watchdog = null
	var _desired_move: Vector3 = Vector3.ZERO
	var _bot_num: int = 1

	func _init(prof: Dictionary, wd, bot_number: int = 1) -> void:
		profile = prof
		watchdog = wd
		_bot_num = maxi(1, bot_number)

	func _xz(v: Vector3) -> Vector3:
		return Vector3(v.x, 0.0, v.z)

	func _safe_dir(v: Vector3) -> Vector3:
		var flat := Vector3(v.x, 0.0, v.z)
		return flat.normalized() if flat.length_squared() > 0.0001 else Vector3.ZERO

	func _face_dir(actor: Node3D, dir: Vector3) -> void:
		var flat := _safe_dir(dir)
		if flat == Vector3.ZERO:
			return
		var vis = actor.get("visuals")
		if vis is Node3D and is_instance_valid(vis):
			(vis as Node3D).rotation.y = atan2(-flat.x, -flat.z)

	func _apply_watchdog(actor: Node3D, desired: Vector3, delta: float, blocked: bool) -> Dictionary:
		if watchdog == null:
			return {"dir": desired, "retarget": false}
		var wd: Dictionary = watchdog.tick_spatial(actor.global_position, desired, delta, blocked)
		if bool(wd.get("active", false)):
			var esc: Vector3 = wd.get("move_dir", Vector3.ZERO)
			return {"dir": esc if esc.length_squared() > 0.001 else desired, "retarget": bool(wd.get("should_retarget", false))}
		return {"dir": desired, "retarget": false}

	func apply_inputs(actor: Node) -> void:
		if is_instance_valid(actor) and "movement_input" in actor:
			actor.set("movement_input", _desired_move)


class DuckHuntDuckBrain extends BaseAsymBrain:
	# Only the center corridor (X in [-2.0..+2.0]) has continuous floor past Z=-28 into FinishArea
	# (Center at (0.0, 3.74, -35.98), bounds X in [-11.75..+11.75], Z in [-38.73..-33.23], Y in [0.24..7.24]).
	# Side wings lack floor past Z=-28, so all ducks must funnel through center X~0 before entering the tower.
	const WP_APPROACH: Vector3 = Vector3(0.0, 0.0, -12.6)
	const WP_ENTRY: Vector3 = Vector3(0.0, 0.0, -21.5)
	const WP_TUNNEL: Vector3 = Vector3(0.0, 0.0, -28.0)
	const WP_FINISH: Vector3 = Vector3(0.0, 0.0, -34.2)
	const WP_RECOVER: Vector3 = Vector3(0.0, 0.0, -10.5)

	var _strafe_sign: float = 1.0
	var _zigzag_cd: float = 0.0
	var _hunters_buf: Array = []
	var _crouch_cd: float = 0.0
	var _crouch_hold: float = 0.0
	var _recover_approach_t: float = 0.0
	var _finish_hold_t: float = 0.0
	var _finish_sent: bool = false
	var _crouch_rpc_cd: float = 0.0
	var _crumb_pos: Vector3 = Vector3.ZERO
	var _crumb_set: bool = false
	var _stuck_t: float = 0.0
	var _best_z: float = INF
	var _stagnant_t: float = 0.0
	var _detour_t: float = 0.0
	var _detour_sign: float = 1.0
	var _unstuck_cd: float = 0.0

	func _select_target(pos: Vector3) -> Vector3:
		if _recover_approach_t > 0.0:
			return WP_RECOVER
		# Outside center tower alignment while already near/inside tower Z: step out to align cleanly
		if pos.z <= -13.2 and absf(pos.x) > 2.25:
			return WP_RECOVER
		if pos.z > -12.0 or absf(pos.x) > 2.25:
			return WP_APPROACH
		if pos.z > -20.5:
			return WP_ENTRY
		if pos.z > -27.0:
			return WP_TUNNEL
		return WP_FINISH

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		var hp: int = int(actor.get("health")) if "health" in actor else 1
		if not active_ok or hp <= 0:
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		var pos := actor.global_position
		_unstuck_cd = maxf(0.0, _unstuck_cd - delta)
		if not _crumb_set:
			_crumb_pos = pos
			_crumb_set = true
			_best_z = pos.z

		# Void rescue: if somehow pushed off terrain below tower floor, teleport safely back in front of center approach
		if pos.y < -4.0:
			if actor.has_method("teleport_rpc"):
				actor.teleport_rpc.rpc(Vector3(0.0, 0.5, -12.0))
			_recover_approach_t = 0.0
			_finish_hold_t = 0.0
			_stuck_t = 0.0
			_stagnant_t = 0.0
			_crumb_pos = Vector3(0.0, 0.5, -12.0)
			_best_z = -12.0
			_desired_move = Vector3(0.0, 0.0, -1.0)
			apply_inputs(actor)
			return

		var is_crouching: bool = "is_crouching" in actor and bool(actor.get("is_crouching"))

		# FinishArea verification + fail-safe: once overlapping FinishArea (or inside its center threshold),
		# release crouch and ensure set_finished_rpc fires after 0.35s if area overlap signal lagged.
		var finish_area = game.get("finish_area")
		var in_finish_zone := false
		if finish_area is Area3D and is_instance_valid(finish_area):
			if (finish_area as Area3D).overlaps_body(actor):
				in_finish_zone = true
		if absf(pos.x) <= 2.2 and pos.z <= -33.23 and pos.y >= -1.0:
			in_finish_zone = true

		_crouch_rpc_cd = maxf(0.0, _crouch_rpc_cd - delta)
		if in_finish_zone:
			if is_crouching and _crouch_rpc_cd <= 0.0 and actor.has_method("set_crouching_rpc"):
				actor.set_crouching_rpc.rpc(false)
				_crouch_rpc_cd = 0.20
			_finish_hold_t += delta
			if not _finish_sent and _finish_hold_t >= 0.35 and actor.has_method("set_finished_rpc"):
				_finish_sent = true
				actor.set_finished_rpc.rpc()
			_desired_move = Vector3(0.0, 0.0, -1.0)
			apply_inputs(actor)
			return
		_finish_hold_t = 0.0

		# Progressive stuck detection & Z-progress tracking so bot ducks never wedge behind cover/walls
		var moved_from_crumb: float = _xz(pos - _crumb_pos).length()
		if moved_from_crumb >= 0.20:
			_crumb_pos = pos
			_stuck_t = 0.0
		else:
			_stuck_t += delta

		if pos.z < _best_z - 1.0:
			_best_z = pos.z
			_stagnant_t = 0.0
		else:
			_stagnant_t += delta

		if _detour_t > 0.0:
			_detour_t = maxf(0.0, _detour_t - delta)
		elif _stuck_t >= 2.0:
			_detour_sign = -_detour_sign if randf() < 0.85 else (1.0 if pos.x < 0.0 else -1.0)
			_detour_t = 1.2

		if (_stuck_t >= 4.5 or _stagnant_t >= 7.0) and _unstuck_cd <= 0.0:
			var safe_pos: Vector3
			if pos.z <= -13.0 and absf(pos.x) > 1.8:
				safe_pos = Vector3(clampf(_detour_sign * 0.9, -1.6, 1.6), 0.5, -10.5)
			elif pos.z <= -12.0:
				safe_pos = Vector3(clampf(pos.x * 0.35 + _detour_sign * 0.8, -1.6, 1.6), maxf(pos.y, 0.4), clampf(pos.z - 2.2, -33.5, -12.6))
			else:
				safe_pos = Vector3(clampf(pos.x * 0.35 + _detour_sign * 1.1, -2.0, 2.0), maxf(pos.y, 0.4), clampf(pos.z - 2.0, -12.6, pos.z + 2.5))
			if actor.has_method("teleport_rpc"):
				actor.teleport_rpc.rpc(safe_pos)
			_crumb_pos = safe_pos
			_best_z = minf(_best_z, safe_pos.z)
			_stuck_t = 0.0
			_stagnant_t = 0.0
			_detour_t = 0.0
			_recover_approach_t = 0.0
			_unstuck_cd = 3.5
			_desired_move = Vector3(0.0, 0.0, -1.0)
			apply_inputs(actor)
			return

		if _recover_approach_t > 0.0:
			_recover_approach_t = maxf(0.0, _recover_approach_t - delta)
			if pos.z > -11.8 and absf(pos.x) <= 1.8:
				_recover_approach_t = 0.0

		_zigzag_cd -= delta
		_crouch_cd -= delta
		if _crouch_hold > 0.0:
			_crouch_hold -= delta
		if _zigzag_cd <= 0.0:
			_strafe_sign = -_strafe_sign if randf() < 0.72 else _strafe_sign
			_zigzag_cd = maxf(0.45, float(profile.get("action_interval", 0.35)) * randf_range(2.0, 4.0))

		var target_wp := _select_target(pos)
		var to_wp := _xz(target_wp - pos)
		var finish_dir := to_wp.normalized() if to_wp.length_squared() > 0.01 else Vector3(0.0, 0.0, -1.0)
		var in_tower_funnel := pos.z <= -8.0 or _recover_approach_t > 0.0
		var steer := finish_dir * (2.6 if in_tower_funnel else 2.2)

		if _detour_t > 0.0:
			var detour_side := Vector3(-finish_dir.z, 0.0, finish_dir.x).normalized() * _detour_sign
			steer = detour_side * 2.2 + finish_dir * 0.35 + Vector3(0.0, 0.0, 0.45)

		# Lateral laser/sightline dodge ONLY in open field (Z > -8.0); inside funnel go strictly to center corridor
		var under_aim := false
		if not in_tower_funnel and _detour_t <= 0.0:
			_hunters_buf.clear()
			var h_arr = game.get("_hunter_players")
			if h_arr is Array and not (h_arr as Array).is_empty():
				_hunters_buf.append_array(h_arr as Array)
			elif game.get("hunter_player") != null:
				_hunters_buf.append(game.get("hunter_player"))

			var best_threat_align := -1.0
			var best_threat_perp := Vector3.ZERO
			for h in _hunters_buf:
				if not (h is Node3D) or not is_instance_valid(h):
					continue
				var cam = h.get("camera")
				var hpos: Vector3 = (cam as Node3D).global_position if cam is Node3D and is_instance_valid(cam) else (h as Node3D).global_position
				var aim_fwd: Vector3 = -(cam as Node3D).global_transform.basis.z if cam is Node3D and is_instance_valid(cam) else _safe_dir(pos - hpos)
				aim_fwd = _safe_dir(aim_fwd)
				if aim_fwd == Vector3.ZERO:
					continue
				var to_duck := _safe_dir(pos - hpos)
				var align := aim_fwd.dot(to_duck)
				if align > 0.93 and align > best_threat_align:
					best_threat_align = align
					var perp := Vector3(-aim_fwd.z, 0.0, aim_fwd.x) * _strafe_sign
					if perp.dot(finish_dir) < -0.15:
						perp = -perp
					best_threat_perp = perp

			under_aim = best_threat_align > 0.93
			if under_aim:
				steer += best_threat_perp * 1.55
			else:
				var finish_perp := Vector3(-finish_dir.z, 0.0, finish_dir.x) * _strafe_sign
				steer += finish_perp * 0.42

		# Release crouch inside tower funnel; brief crouch only under laser beam in open field
		if actor.has_method("set_crouching_rpc"):
			if in_tower_funnel:
				if is_crouching and _crouch_rpc_cd <= 0.0:
					actor.set_crouching_rpc.rpc(false)
					_crouch_rpc_cd = 0.20
			elif under_aim and _crouch_cd <= 0.0 and _crouch_rpc_cd <= 0.0 and randf() < float(profile.get("skill", 0.5)) * 0.55:
				actor.set_crouching_rpc.rpc(true)
				_crouch_hold = randf_range(0.35, 0.55)
				_crouch_cd = 1.4
				_crouch_rpc_cd = 0.20
			elif is_crouching and (_crouch_hold <= 0.0 or not under_aim) and _crouch_rpc_cd <= 0.0:
				actor.set_crouching_rpc.rpc(false)
				_crouch_rpc_cd = 0.20

		var move_dir := _safe_dir(steer)
		var wd := _apply_watchdog(actor, move_dir, delta, false)
		if bool(wd.get("retarget", false)):
			# If wedged against tower front/pillars while outside center alignment, step back to WP_RECOVER
			if pos.z <= -13.0 and absf(pos.x) > 1.8:
				_recover_approach_t = 1.4
		_desired_move = wd["dir"]
		apply_inputs(actor)


class DuckHuntHunterBrain extends BaseAsymBrain:
	var _fire_cd: float = 0.0
	var _retarget_cd: float = 0.0
	var _reload_cd: float = 0.0
	var _los_blocked_t: float = 0.0
	var _target_duck = null
	var _aim_offset: Vector2 = Vector2.ZERO
	var _laser_active: bool = false
	var _los_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
	var _los_excl: Array[RID] = []
	var _los_cache_duck_id: int = 0
	var _los_cache_val: bool = true
	var _los_cache_until_ms: int = 0

	func _aim_point_for_duck(duck: Node3D) -> Vector3:
		var is_crouching: bool = "is_crouching" in duck and bool(duck.get("is_crouching"))
		return duck.global_position + Vector3(0.0, 0.55 if is_crouching else 0.95, 0.0)

	func _has_line_of_sight(actor: Node3D, duck: Node3D, game: Node, force: bool = false) -> bool:
		if not is_instance_valid(actor) or not is_instance_valid(duck):
			return false
		var did: int = duck.get_instance_id()
		var now_ms: int = Time.get_ticks_msec()
		if not force and did == _los_cache_duck_id and now_ms < _los_cache_until_ms:
			return _los_cache_val
		var world := actor.get_world_3d()
		if world == null or world.direct_space_state == null:
			return false
		var cam = actor.get("camera") as Node3D
		var l_ray = actor.get("laser_raycast")
		var origin: Vector3 = cam.global_position if cam != null and is_instance_valid(cam) else actor.global_position + Vector3.UP * 1.4
		if l_ray is Node3D and is_instance_valid(l_ray):
			origin = (l_ray as Node3D).global_position
		var aim_pt := _aim_point_for_duck(duck)
		_los_query.from = origin
		_los_query.to = aim_pt
		if l_ray is RayCast3D and is_instance_valid(l_ray):
			_los_query.collision_mask = (l_ray as RayCast3D).collision_mask
			_los_query.collide_with_areas = (l_ray as RayCast3D).collide_with_areas
			_los_query.collide_with_bodies = (l_ray as RayCast3D).collide_with_bodies
		else:
			_los_query.collide_with_areas = true
			_los_query.collide_with_bodies = true
		_los_excl.clear()
		if actor is CollisionObject3D:
			_los_excl.append((actor as CollisionObject3D).get_rid())
		_los_query.exclude = _los_excl
		var hit: Dictionary = world.direct_space_state.intersect_ray(_los_query)
		var visible_res: bool = false
		if hit.is_empty():
			visible_res = true
		else:
			var collider = hit.get("collider", null)
			if collider == duck or (collider is Node and duck.is_ancestor_of(collider as Node)):
				visible_res = true
			else:
				var ducks = game.get("duck_players")
				if collider is Node and ducks is Dictionary:
					for d in (ducks as Dictionary).values():
						if d is Node and is_instance_valid(d) and (collider == d or (d as Node).is_ancestor_of(collider as Node)):
							visible_res = true
							break
		_los_cache_duck_id = did
		_los_cache_val = visible_res
		_los_cache_until_ms = now_ms + 100 + ((_bot_num * 17) % 30)
		return visible_res

	func _pick_duck(actor: Node3D, game: Node):
		var ducks = game.get("duck_players")
		var pool: Array = []
		if ducks is Dictionary:
			pool = (ducks as Dictionary).values()
		elif ducks is Array:
			pool = ducks as Array
		var best_visible = null
		var best_visible_score := INF
		var best_fallback = null
		var best_fallback_score := INF
		for d in pool:
			if d == null or not is_instance_valid(d):
				continue
			if "active" in d and not bool(d.get("active")):
				continue
			var hp: int = int(d.get("health")) if "health" in d else 1
			if hp <= 0:
				continue
			var d3 := d as Node3D
			var sc: float = d3.global_position.z + float(hp) * 8.0
			if _has_line_of_sight(actor, d3, game, true):
				if sc < best_visible_score:
					best_visible_score = sc
					best_visible = d
			elif sc < best_fallback_score:
				best_fallback_score = sc
				best_fallback = d
		return best_visible if best_visible != null else best_fallback

	func _sync_laser_visuals(actor: Node) -> void:
		if not is_instance_valid(actor):
			return
		var l_parent = actor.get("laser_parent_node") if "laser_parent_node" in actor else null
		var l_scale = actor.get("laser_scale_node") if "laser_scale_node" in actor else null
		var l_mesh = actor.get("laser_mesh") if "laser_mesh" in actor else null
		var l_ray = actor.get("laser_raycast") if "laser_raycast" in actor else null

		if l_parent is Node3D and is_instance_valid(l_parent):
			(l_parent as Node3D).visible = _laser_active
		if l_scale is Node3D and is_instance_valid(l_scale):
			(l_scale as Node3D).visible = _laser_active
		if l_mesh is Node3D and is_instance_valid(l_mesh):
			(l_mesh as Node3D).visible = _laser_active
			if l_mesh is VisualInstance3D:
				(l_mesh as VisualInstance3D).layers = 1

		if _laser_active and l_scale is Node3D and is_instance_valid(l_scale):
			if actor.has_method("update_laser"):
				actor.call("update_laser")
			if l_ray is RayCast3D and is_instance_valid(l_ray):
				var ray := l_ray as RayCast3D
				var dist: float = 180.0
				if ray.is_colliding():
					dist = maxf(0.5, ray.global_position.distance_to(ray.get_collision_point()))
				var sc: Vector3 = (l_scale as Node3D).scale
				(l_scale as Node3D).scale = Vector3(sc.x, sc.y, dist)
			# Re-assert visibility after update_laser() in case vanilla toggled it off when unzoomed
			(l_scale as Node3D).visible = true
			if l_parent is Node3D and is_instance_valid(l_parent):
				(l_parent as Node3D).visible = true
			if l_mesh is Node3D and is_instance_valid(l_mesh):
				(l_mesh as Node3D).visible = true

	func apply_inputs(actor: Node) -> void:
		if not is_instance_valid(actor):
			return
		var l_parent = actor.get("laser_parent_node") if "laser_parent_node" in actor else null
		var l_scale = actor.get("laser_scale_node") if "laser_scale_node" in actor else null
		var l_mesh = actor.get("laser_mesh") if "laser_mesh" in actor else null
		if l_parent is Node3D and is_instance_valid(l_parent):
			(l_parent as Node3D).visible = _laser_active
		if l_scale is Node3D and is_instance_valid(l_scale):
			(l_scale as Node3D).visible = _laser_active
		if l_mesh is Node3D and is_instance_valid(l_mesh):
			(l_mesh as Node3D).visible = _laser_active

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		_reload_cd = maxf(0.0, _reload_cd - delta)
		var active_ok: bool = (not ("active" in actor) or bool(actor.get("active"))) and (not ("can_aim" in actor) or bool(actor.get("can_aim")))
		_laser_active = active_ok
		if not active_ok:
			_sync_laser_visuals(actor)
			return

		var can_shoot: bool = not ("can_shoot" in actor) or bool(actor.get("can_shoot"))
		var mag: int = int(actor.get("num_of_current_rounds_in_magazine")) if "num_of_current_rounds_in_magazine" in actor else 1
		if mag <= 0:
			# Vanilla shoot() triggers reload() automatically on the last round; only issue a throttled fallback reload if idle
			if can_shoot and _reload_cd <= 0.0 and actor.has_method("reload"):
				_reload_cd = 4.0
				actor.call("reload")
			_sync_laser_visuals(actor)
			return

		_fire_cd -= delta
		_retarget_cd -= delta
		if _target_duck == null or not is_instance_valid(_target_duck) or ("health" in _target_duck and int(_target_duck.get("health")) <= 0) or _retarget_cd <= 0.0:
			_target_duck = _pick_duck(actor, game)
			_retarget_cd = randf_range(0.8, 1.8)
			_los_blocked_t = 0.0
			var jitter: float = float(profile.get("aim_jitter_rad", 0.1))
			_aim_offset = Vector2(randf_range(-jitter, jitter), randf_range(-jitter * 0.6, jitter * 0.6))

		if not (_target_duck is Node3D) or not is_instance_valid(_target_duck):
			_sync_laser_visuals(actor)
			return

		var cam_h = actor.get("camera_horizontal") as Node3D
		var cam_v = actor.get("camera_vertical") as Node3D
		var cam = actor.get("camera") as Node3D
		var origin: Vector3 = cam.global_position if cam != null and is_instance_valid(cam) else actor.global_position + Vector3.UP * 1.4
		var aim_pt: Vector3 = _aim_point_for_duck(_target_duck as Node3D)
		var delta_vec := aim_pt - origin
		var horiz_len := maxf(0.01, Vector2(delta_vec.x, delta_vec.z).length())
		var want_yaw := atan2(-delta_vec.x, -delta_vec.z) + _aim_offset.x
		var want_pitch := atan2(delta_vec.y, horiz_len) + _aim_offset.y

		var turn_spd: float = lerpf(2.2, 8.5, float(profile.get("skill", 0.5)))
		if cam_h != null and is_instance_valid(cam_h):
			cam_h.global_rotation.y = lerp_angle(cam_h.global_rotation.y, want_yaw, clampf(delta * turn_spd, 0.0, 1.0))
		if cam_v != null and is_instance_valid(cam_v):
			cam_v.rotation.x = lerpf(cam_v.rotation.x, clampf(want_pitch, -0.8, 0.6), clampf(delta * turn_spd, 0.0, 1.0))

		_sync_laser_visuals(actor)

		var aligned := true
		if cam_h != null and is_instance_valid(cam_h):
			aligned = absf(wrapf(cam_h.global_rotation.y - want_yaw, -PI, PI)) <= 0.14

		var has_los: bool = _has_line_of_sight(actor, _target_duck as Node3D, game)
		if not has_los:
			var l_ray = actor.get("laser_raycast")
			if l_ray is RayCast3D and is_instance_valid(l_ray) and (l_ray as RayCast3D).is_colliding():
				var col = (l_ray as RayCast3D).get_collider()
				var target_node := _target_duck as Node
				if col is Node and (col == target_node or target_node.is_ancestor_of(col as Node)):
					has_los = true

		if not has_los:
			_los_blocked_t += delta
			if _los_blocked_t >= 0.45:
				_retarget_cd = minf(_retarget_cd, 0.15)
			return
		_los_blocked_t = 0.0

		if aligned and can_shoot and _fire_cd <= 0.0 and actor.has_method("shoot"):
			actor.call("shoot")
			_fire_cd = maxf(0.32, float(profile.get("action_interval", 0.35)) * 1.6)
			var j2: float = float(profile.get("aim_jitter_rad", 0.1))
			_aim_offset = Vector2(randf_range(-j2, j2), randf_range(-j2 * 0.6, j2 * 0.6))


class KnifeOfficeBrain extends BaseAsymBrain:
	## 内部猎手（KnifeAtTheOffice）独立拟人化人机策略：
	## 1. 独立个体：每个 Bot 拥有独立 RNG、个性节奏与全局柜子/点位占位表，避免多人机同步行动或扎堆。
	## 2. 搜柜阶段：走到未搜查的柜子旁直接执行完整搜查（配合 override_knife_player.gd 防止被 DynamicInput 打断），
	##    搜完一个柜子立即前往下一个未被他人占用的未搜查柜子，直到所有柜子搜完或进入狩猎阶段。
	## 3. 猎手阶段：巡逻寻人仅约 50% 概率朝存活者大致区域排查（其余搜空区），寻人等待时自动切换右键手电筒与左键针筒；
	##    只有手电筒在无遮挡视线下照到人后才反应锁定追击，并切出针筒左键注射感染。
	## 4. 幸存者阶段：他人捡到针筒进入狩猎后，各自挑不同角落关灯躲避，被盯上或逼近时按难度反应延迟逃跑换点。
	const _META_CLAIMS := &"mpgm_knife_office_bot_claims"
	const _OFFICE_SPOTS: Array[Vector3] = [
		Vector3(-5.20, 0.0, -9.20),
		Vector3(-5.20, 0.0, -4.70),
		Vector3(-5.60, 0.0, -2.20),
		Vector3(-7.40, 0.0, -7.80),
		Vector3(-7.40, 0.0, -5.20),
		Vector3(-7.40, 0.0, -2.20),
		Vector3(-7.60, 0.0, 0.50),
		Vector3(-7.60, 0.0, 2.40),
		Vector3(5.00, 0.0, -9.80),
		Vector3(5.00, 0.0, -5.00),
		Vector3(6.20, 0.0, -8.50),
		Vector3(6.20, 0.0, -6.00),
		Vector3(5.80, 0.0, -1.40),
		Vector3(7.40, 0.0, -1.20),
		Vector3(7.40, 0.0, 1.40),
		Vector3(-1.80, 0.0, 0.80),
		Vector3(0.20, 0.0, 0.80),
		Vector3(1.85, 0.0, 0.80),
		Vector3(-1.60, 0.0, 2.50),
		Vector3(0.30, 0.0, 2.50),
		Vector3(1.85, 0.0, 2.50),
	]

	# 每个 Bot 独立随机源与个性偏移（彻底错开多个人机行为）
	var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var _pace_mul: float = 1.0
	var _sweep_speed: float = 2.0
	var _patrol_bias_idx: int = 0

	# 搜索阶段状态
	var _target_container = null
	var _search_elapsed: float = 0.0

	# 猎手状态
	var _slash_cd: float = 0.0
	var _patrol_target: Vector3 = Vector3.ZERO
	var _patrol_spot_idx: int = -1
	var _has_patrol_target: bool = false
	var _patrol_timer: float = 0.0
	var _patrol_wait_t: float = 0.0
	var _spotted_prey = null
	var _pending_prey = null
	var _spot_react_t: float = 0.0
	var _chase_memory_t: float = 0.0
	var _last_seen_pos: Vector3 = Vector3.ZERO

	# 手电筒（右键）与针筒/注射（左键）运行时钩子
	var _flashlight_on: bool = true
	var _syringe_out: bool = false
	var _stance_timer: float = 0.0
	var _sweep_phase: float = 0.0
	var _facing_dir: Vector3 = Vector3(0.0, 0.0, -1.0)
	var _hooks_scanned: bool = false
	var _flashlight_method: String = ""
	var _flashlight_method_argc: int = 0
	var _syringe_method: String = ""
	var _syringe_method_argc: int = 0
	var _attack_methods: Array[String] = []
	var _spotlights: Array[SpotLight3D] = []

	# 幸存者躲避与逃跑状态
	var _hide_spot: Vector3 = Vector3.ZERO
	var _hide_spot_idx: int = -1
	var _has_hide_spot: bool = false
	var _hide_relocate_t: float = 0.0
	var _flee_timer: float = 0.0
	var _flee_react_t: float = -1.0
	var _flee_target: Vector3 = Vector3.ZERO
	var _has_flee_target: bool = false
	var _survivor_light_off_done: bool = false
	var _los_query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.new()
	var _los_excl: Array[RID] = []
	var _los_cache: Dictionary = {} # key -> [bool, expire_ms]
	var _last_claims_prune_ms: int = 0

	func _init(prof: Dictionary, wd, bot_number: int = 1) -> void:
		super._init(prof, wd, bot_number)
		_rng.seed = int(Time.get_ticks_usec()) ^ (bot_number * 2654435761)
		_pace_mul = _rng.randf_range(0.88, 1.14)
		_sweep_speed = _rng.randf_range(1.6, 2.9)
		_sweep_phase = _rng.randf_range(0.0, TAU)
		_patrol_bias_idx = (bot_number * 5 + _rng.randi_range(0, 4)) % _OFFICE_SPOTS.size()
		_stance_timer = _rng.randf_range(1.8, 4.8)
		_hide_relocate_t = _rng.randf_range(8.5, 17.5)

	func _skill() -> float:
		return clampf(float(profile.get("skill", 0.50)), 0.05, 1.0)

	func _is_killer(p: Node) -> bool:
		return ("is_infected" in p and bool(p.get("is_infected"))) or ("is_holding_syringe" in p and bool(p.get("is_holding_syringe"))) or ("has_item" in p and bool(p.get("has_item")))

	# 全局占位表：让不同 Bot 各自挑选不同柜子与不同躲藏/巡逻点，避免动作一致或扎堆
	func _get_claims(game: Node) -> Dictionary:
		if not game.has_meta(_META_CLAIMS):
			game.set_meta(_META_CLAIMS, {})
		var c = game.get_meta(_META_CLAIMS)
		var claims: Dictionary = c as Dictionary if c is Dictionary else {}
		var now_ms: int = Time.get_ticks_msec()
		if now_ms >= _last_claims_prune_ms and not claims.is_empty():
			_last_claims_prune_ms = now_ms + 500
			for raw_id in claims.keys().duplicate():
				var obj = instance_from_id(int(raw_id))
				if obj == null or not is_instance_valid(obj) or not (obj is Node) or not (obj as Node).is_inside_tree():
					claims.erase(raw_id)
				elif ("is_alive" in obj and not bool(obj.get("is_alive"))) or ("active" in obj and not bool(obj.get("active"))):
					claims.erase(raw_id)
		return claims

	func _set_claim(actor: Node3D, game: Node, key: String, val: int) -> void:
		var claims := _get_claims(game)
		var my_id: int = actor.get_instance_id()
		var rec: Dictionary = claims.get(my_id, {}) as Dictionary
		rec[key] = val
		claims[my_id] = rec

	func _is_claimed_by_other(actor: Node3D, game: Node, key: String, val: int) -> bool:
		if val < 0:
			return false
		var claims := _get_claims(game)
		var my_id: int = actor.get_instance_id()
		for other_id in claims.keys():
			if int(other_id) == my_id:
				continue
			var rec = claims[other_id]
			if rec is Dictionary and int((rec as Dictionary).get(key, -1)) == val:
				return true
		return false

	func _set_facing(actor: Node3D, dir: Vector3) -> void:
		var flat := _safe_dir(dir)
		if flat == Vector3.ZERO:
			return
		_facing_dir = flat
		_face_dir(actor, flat)

	func _get_actor_forward(actor: Node3D) -> Vector3:
		var vis = actor.get("visuals")
		if vis is Node3D and is_instance_valid(vis):
			var yaw: float = (vis as Node3D).rotation.y
			var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
			if fwd.length_squared() > 0.001:
				return fwd.normalized()
		return _facing_dir if _facing_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)

	func _discover_tool_hooks(actor: Node3D) -> void:
		if _hooks_scanned:
			return
		_hooks_scanned = true
		_spotlights.clear()
		_attack_methods.clear()
		var stack: Array[Node] = [actor]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is SpotLight3D:
				_spotlights.append(cur as SpotLight3D)
			for ch in cur.get_children():
				stack.append(ch)
		# 优先记录已知左键注射/攻击方法
		for known in ["syringe_slash_rpc", "infected_slash_rpc", "slash_rpc", "stab_rpc", "inject_rpc", "syringe_slash", "infected_slash", "slash", "stab", "inject"]:
			if actor.has_method(known):
				_attack_methods.append(known)
		for m in actor.get_method_list():
			var mname: String = str(m.get("name", ""))
			var lower := mname.to_lower()
			var argc: int = (m.get("args", []) as Array).size()
			if argc == 0 and (lower.contains("slash") or lower.contains("stab") or lower.contains("inject")) and not _attack_methods.has(mname):
				_attack_methods.append(mname)
			if argc > 1:
				continue
			if (lower.contains("flashlight") or lower.contains("torch") or lower.contains("fow") or (lower.contains("light") and not lower.contains("highlight"))) and (lower.contains("toggle") or lower.contains("set_") or lower.contains("switch") or lower.contains("enable")):
				if _flashlight_method == "" or lower.ends_with("_rpc"):
					_flashlight_method = mname
					_flashlight_method_argc = argc
			elif (lower.contains("syringe") or lower.contains("knife")) and (lower.contains("toggle") or lower.contains("equip") or lower.contains("hold") or lower.contains("switch")) and not lower.contains("slash") and not lower.contains("has_item"):
				if _syringe_method == "" or lower.ends_with("_rpc"):
					_syringe_method = mname
					_syringe_method_argc = argc

	func _invoke_hook(actor: Node3D, method_name: String, argc: int, want_state: bool) -> bool:
		if method_name == "" or not actor.has_method(method_name):
			return false
		if method_name.ends_with("_rpc"):
			if argc == 1:
				actor.rpc(method_name, want_state)
			else:
				actor.rpc(method_name)
		else:
			if argc == 1:
				actor.call(method_name, want_state)
			else:
				actor.call(method_name)
		return true

	func _apply_tool_stance(actor: Node3D, want_flashlight: bool, _want_syringe: bool) -> void:
		_discover_tool_hooks(actor)
		var changed_light: bool = (want_flashlight != _flashlight_on)

		# 切勿通过 set_has_item_rpc 强行让 Bot 拔出针筒：被扎感染的爪击僵尸本身 has_item=true, is_holding_syringe=false，
		# 若调 set_has_item_rpc(true, true) 会导致所有被感染的 Bot 全部变成拿针筒。
		if changed_light:
			if not _invoke_hook(actor, _flashlight_method, _flashlight_method_argc, want_flashlight):
				for prop in ["flashlight_on", "is_flashlight_on", "flashlight_enabled", "light_on"]:
					if prop in actor:
						actor.set(prop, want_flashlight)
				for sl in _spotlights:
					if is_instance_valid(sl):
						sl.visible = want_flashlight

		_flashlight_on = want_flashlight
		_syringe_out = "is_holding_syringe" in actor and bool(actor.get("is_holding_syringe"))

	func _perform_inject_attack(actor: Node3D, game: Node) -> bool:
		if game == null or not ("searching_disabled" in game and bool(game.get("searching_disabled"))):
			return false
		if "knife_on_cooldown" in actor and bool(actor.get("knife_on_cooldown")):
			return false
		_discover_tool_hooks(actor)
		var holding_syringe: bool = "is_holding_syringe" in actor and bool(actor.get("is_holding_syringe"))
		if holding_syringe and actor.has_method("syringe_slash_rpc"):
			actor.syringe_slash_rpc.rpc()
		elif actor.has_method("infected_slash_rpc"):
			actor.infected_slash_rpc.rpc()
		else:
			var played := false
			for mname in _attack_methods:
				if actor.has_method(mname):
					if mname.ends_with("_rpc"):
						actor.rpc(mname)
					else:
						actor.call(mname)
					played = true
					break
			if not played:
				return false

		var my_id: int = 0
		var pres = actor.get("player_presence")
		if pres != null and is_instance_valid(pres) and "network_id" in pres:
			my_id = int(pres.get("network_id"))

		var targets: Array = []
		var raw_range = actor.get("in_item_range") if "in_item_range" in actor else null
		if raw_range is Array:
			for p in (raw_range as Array):
				if p != null and is_instance_valid(p) and p != actor and not targets.has(p):
					targets.append(p)
		var players_dict = game.get("active_players")
		if players_dict is Dictionary:
			var pos := actor.global_position
			for p in (players_dict as Dictionary).values():
				if p == null or not is_instance_valid(p) or p == actor or targets.has(p):
					continue
				if p is Node3D and _xz((p as Node3D).global_position - pos).length() <= 2.15 and _has_line_of_sight(actor, p as Node3D, true):
					targets.append(p)

		for victim in targets:
			if victim == null or not is_instance_valid(victim):
				continue
			if "active" in victim and not bool(victim.get("active")):
				continue
			if _is_killer(victim):
				continue
			if victim.has_method("infected_rpc"):
				victim.infected_rpc.rpc(my_id)
		return true

	func _has_line_of_sight(actor: Node3D, target: Node3D, force: bool = false) -> bool:
		var now_ms: int = Time.get_ticks_msec()
		var cache_key: String = "%d>%d" % [actor.get_instance_id(), target.get_instance_id()]
		if not force and _los_cache.has(cache_key):
			var rec: Array = _los_cache[cache_key] as Array
			if now_ms < int(rec[1]):
				return bool(rec[0])
		var world := actor.get_world_3d()
		if world == null:
			return true
		var space := world.direct_space_state
		if space == null:
			return true
		_los_query.from = actor.global_position + Vector3(0.0, 1.0, 0.0)
		_los_query.to = target.global_position + Vector3(0.0, 1.0, 0.0)
		_los_excl.clear()
		if actor is CollisionObject3D:
			_los_excl.append((actor as CollisionObject3D).get_rid())
		if target is CollisionObject3D:
			_los_excl.append((target as CollisionObject3D).get_rid())
		_los_query.exclude = _los_excl
		_los_query.collide_with_areas = false
		_los_query.collide_with_bodies = true
		var hit := space.intersect_ray(_los_query)
		var res: bool = false
		if hit.is_empty():
			res = true
		else:
			var collider = hit.get("collider", null)
			if collider == target or (collider is Node and target.is_ancestor_of(collider as Node)):
				res = true
		if _los_cache.size() > 32:
			_los_cache.clear()
		_los_cache[cache_key] = [res, now_ms + 100 + ((_bot_num * 19) % 40)]
		return res

	func _pick_searchable(actor: Node3D, game: Node):
		var pool = game.get("_mpgm_searchables")
		if not (pool is Array) or (pool as Array).is_empty():
			pool = game.get("searchables")
		if not (pool is Array):
			return null
		var pos := actor.global_position
		var unclaimed: Array = []
		var fallback: Array = []
		for s in (pool as Array):
			if not (s is Node3D) or not is_instance_valid(s):
				continue
			if bool(s.get_meta(&"_mpgm_disabled", false)):
				continue
			if "searched" in s and bool(s.get("searched")):
				continue
			if "in_use" in s and bool(s.get("in_use")):
				continue
			if watchdog != null and watchdog.is_blacklisted(s.get_instance_id()):
				continue
			var d2 := pos.distance_squared_to((s as Node3D).global_position)
			var item := {"node": s, "d2": d2}
			if _is_claimed_by_other(actor, game, "container", s.get_instance_id()):
				fallback.append(item)
			else:
				unclaimed.append(item)
		var list: Array = unclaimed if not unclaimed.is_empty() else fallback
		if list.is_empty():
			_set_claim(actor, game, "container", -1)
			return null
		list.sort_custom(func(a, b): return float(a["d2"]) < float(b["d2"]))
		# 每个 Bot 用独立 RNG 从前 3 个未被他人占用的柜子中挑一个，分散开来搜
		var top_k: int = mini(3, list.size())
		var pick_idx: int = _rng.randi_range(0, top_k - 1) if (top_k > 1 and _rng.randf() < 0.55) else 0
		var chosen = list[pick_idx]["node"]
		_set_claim(actor, game, "container", (chosen as Node).get_instance_id())
		return chosen

	func _alive_survivors(actor: Node3D, game: Node) -> Array:
		var out: Array = []
		var players_dict = game.get("active_players")
		if not (players_dict is Dictionary):
			return out
		for p in (players_dict as Dictionary).values():
			if p == null or not is_instance_valid(p) or p == actor:
				continue
			if "is_alive" in p and not bool(p.get("is_alive")):
				continue
			if "active" in p and not bool(p.get("active")):
				continue
			if _is_killer(p):
				continue
			out.append(p)
		return out

	func _alive_killers(actor: Node3D, game: Node) -> Array:
		var out: Array = []
		var players_dict = game.get("active_players")
		if not (players_dict is Dictionary):
			return out
		for p in (players_dict as Dictionary).values():
			if p == null or not is_instance_valid(p) or p == actor:
				continue
			if "is_alive" in p and not bool(p.get("is_alive")):
				continue
			if not _is_killer(p):
				continue
			out.append(p)
		return out

	func _find_prey_in_flashlight(actor: Node3D, game: Node, sk: float):
		var survivors := _alive_survivors(actor, game)
		if survivors.is_empty():
			return null
		var pos := actor.global_position
		var fwd := _get_actor_forward(actor)
		var cone_range: float = lerpf(6.5, 9.2, sk)
		var cone_cos: float = cos(deg_to_rad(lerpf(26.0, 36.0, sk)))
		var best = null
		var best_d := INF
		for p in survivors:
			var p3 := p as Node3D
			var to_p := _xz(p3.global_position - pos)
			var dist := to_p.length()
			if dist > cone_range:
				continue
			var dir := to_p / maxf(dist, 0.001)
			var in_beam: bool = _flashlight_on and fwd.dot(dir) >= cone_cos
			var bumped: bool = dist <= 1.75
			if not in_beam and not bumped:
				continue
			if not _has_line_of_sight(actor, p3):
				continue
			if dist < best_d:
				best_d = dist
				best = p3
		return best

	func _pick_hunter_patrol_target(actor: Node3D, game: Node, sk: float) -> Vector3:
		# 找人仅约 50% 概率朝存活玩家大致区域搜寻（按难度在 38%~58% 温和浮动），其余去未被占用的空区域巡查
		var find_chance: float = lerpf(0.38, 0.58, sk)
		var survivors := _alive_survivors(actor, game)
		if not survivors.is_empty() and _rng.randf() < find_chance:
			var pick := survivors[_rng.randi_range(0, survivors.size() - 1)] as Node3D
			var ang := _rng.randf_range(0.0, TAU)
			var jitter_r := _rng.randf_range(2.0, lerpf(4.5, 2.6, sk))
			var approx := pick.global_position + Vector3(cos(ang) * jitter_r, 0.0, sin(ang) * jitter_r)
			approx.x = clampf(approx.x, -7.8, 7.6)
			approx.z = clampf(approx.z, -10.2, 2.8)
			approx.y = actor.global_position.y
			_patrol_spot_idx = -1
			_set_claim(actor, game, "patrol_spot", -1)
			return approx
		var chosen_idx: int = (_patrol_bias_idx + _rng.randi_range(1, _OFFICE_SPOTS.size() - 1)) % _OFFICE_SPOTS.size()
		for _try in range(6):
			var cand_idx: int = _rng.randi_range(0, _OFFICE_SPOTS.size() - 1)
			if cand_idx != _patrol_spot_idx and not _is_claimed_by_other(actor, game, "patrol_spot", cand_idx):
				chosen_idx = cand_idx
				break
		_patrol_spot_idx = chosen_idx
		_set_claim(actor, game, "patrol_spot", chosen_idx)
		var pt := _OFFICE_SPOTS[chosen_idx]
		return Vector3(pt.x, actor.global_position.y, pt.z)

	func _pick_safe_spot(actor: Node3D, game: Node, killers: Array, prefer_far_from_self: bool) -> Vector3:
		var pos := actor.global_position
		var best_idx: int = _rng.randi_range(0, _OFFICE_SPOTS.size() - 1)
		var best_score: float = -INF
		for i in range(_OFFICE_SPOTS.size()):
			var sp := _OFFICE_SPOTS[i]
			var cand := Vector3(sp.x, pos.y, sp.z)
			var min_k_dist: float = 20.0
			for k in killers:
				if k is Node3D and is_instance_valid(k):
					min_k_dist = minf(min_k_dist, _xz(cand - (k as Node3D).global_position).length())
			var self_dist: float = _xz(cand - pos).length()
			var score: float = min_k_dist + _rng.randf_range(0.0, 3.2)
			if _is_claimed_by_other(actor, game, "hide_spot", i):
				score -= 8.0
			if prefer_far_from_self:
				if self_dist < 4.5:
					score -= 5.0
			else:
				if absf(cand.x) >= 6.8 or cand.z >= 1.8 or cand.z <= -8.5:
					score += 1.8
			if score > best_score:
				best_score = score
				best_idx = i
		_hide_spot_idx = best_idx
		_set_claim(actor, game, "hide_spot", best_idx)
		var chosen := _OFFICE_SPOTS[best_idx]
		return Vector3(chosen.x, pos.y, chosen.z)

	func _begin_searching_container(actor: Node3D, s: Node3D, pos: Vector3) -> void:
		actor.set("searching", true)
		actor.set("search_progress", 0.0)
		_search_elapsed = 0.0
		if actor.has_method("anim_start_searching"):
			actor.anim_start_searching()
		actor.set("current_searchable", s)
		if s.has_method("set_in_use_rpc"):
			s.set_in_use_rpc.rpc(true)
		var anim_tree = actor.get("animation_tree") if "animation_tree" in actor else null
		if anim_tree != null and is_instance_valid(anim_tree) and anim_tree.has_method("set"):
			anim_tree.set("parameters/blend_run stand/blend_amount", 0.0)
		if "velocity" in actor:
			actor.set("velocity", Vector3.ZERO)
		if actor.has_method("start_searching_sound_rpc"):
			actor.start_searching_sound_rpc.rpc()
		_desired_move = Vector3.ZERO
		_set_facing(actor, s.global_position - pos)
		apply_inputs(actor)

	func _tick_search_phase(actor: Node3D, game: Node, delta: float, sk: float) -> void:
		var pos := actor.global_position
		var raw_in_range = actor.get("searchables_in_range") if "searchables_in_range" in actor else null
		var in_range: Array = raw_in_range if raw_in_range is Array else []
		var searching: bool = "searching" in actor and bool(actor.get("searching"))
		var cur_s = actor.get("current_searchable") if "current_searchable" in actor else null

		# 正在搜查柜子（模拟长按鼠标左键直到进度满 1.0）
		if searching and cur_s != null and is_instance_valid(cur_s):
			if bool(cur_s.get("searched")):
				if actor.has_method("stop_searching"):
					actor.stop_searching()
				actor.set("searching", false)
				actor.set("current_searchable", null)
				actor.set("search_progress", 0.0)
				_target_container = _pick_searchable(actor, game)
				return
			_desired_move = Vector3.ZERO
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			_set_facing(actor, (cur_s as Node3D).global_position - pos)
			apply_inputs(actor)
			var step_rate: float = lerpf(0.82, 1.05, sk) * _pace_mul
			_search_elapsed += delta * step_rate
			var prog: float = maxf(float(actor.get("search_progress")) + delta * step_rate, _search_elapsed)
			actor.set("search_progress", prog)
			if prog >= 1.0:
				var pres = actor.get("player_presence")
				var my_id: int = int(pres.get("network_id")) if pres != null and is_instance_valid(pres) else 0
				if game.has_method("zz_mpgm_request_item_find_rpc"):
					game.zz_mpgm_request_item_find_rpc.rpc(my_id, cur_s.get_path())
				elif game.has_method("request_item_find_rpc"):
					game.request_item_find_rpc.rpc(my_id)
				if cur_s.has_method("set_searched_rpc"):
					cur_s.set_searched_rpc.rpc(true)
				if cur_s.has_method("set_in_use_rpc"):
					cur_s.set_in_use_rpc.rpc(false)
				actor.set("current_searchable", null)
				actor.set("search_progress", 0.0)
				actor.set("searching", false)
				if actor.has_method("stop_searching"):
					actor.stop_searching()
				_search_elapsed = 0.0
				# 搜完立刻前往下一个未搜查的柜子，直到全部搜完
				_target_container = _pick_searchable(actor, game)
			return

		# 优先检查交互范围内可搜查的柜子
		for s in in_range:
			if s != null and is_instance_valid(s) and not bool(s.get_meta(&"_mpgm_disabled", false)) and not bool(s.get("searched")) and not bool(s.get("in_use")):
				_begin_searching_container(actor, s as Node3D, pos)
				return

		# 刷新目标柜子（若已被搜或被占用则立刻换下一个未搜查柜子）
		if _target_container == null or not is_instance_valid(_target_container) or bool(_target_container.get("searched")) or bool(_target_container.get("in_use")):
			_target_container = _pick_searchable(actor, game)

		# 兜底：若已紧贴目标柜子（< 1.55m）但 Area3D 尚未触发，也直接开始搜查
		if _target_container is Node3D and is_instance_valid(_target_container):
			var to_c := _xz((_target_container as Node3D).global_position - pos)
			if to_c.length() <= 1.55 and not bool(_target_container.get("searched")) and not bool(_target_container.get("in_use")):
				_begin_searching_container(actor, _target_container as Node3D, pos)
				return

		var move_dir := Vector3.ZERO
		if _target_container is Node3D and is_instance_valid(_target_container):
			move_dir = _safe_dir((_target_container as Node3D).global_position - pos)
		else:
			# 所有柜子都已搜完时，各自朝不同点位自然等待进入狩猎
			var wait_pt := _OFFICE_SPOTS[_patrol_bias_idx]
			var to_w := _xz(wait_pt - pos)
			move_dir = _safe_dir(to_w) if to_w.length() > 1.2 else Vector3.ZERO

		var wd := _apply_watchdog(actor, move_dir, delta, move_dir == Vector3.ZERO)
		if wd["retarget"] and _target_container != null and is_instance_valid(_target_container):
			watchdog.blacklist((_target_container as Node).get_instance_id(), 3.0)
			_target_container = _pick_searchable(actor, game)
		_desired_move = wd["dir"]
		if _desired_move.length_squared() > 0.001:
			_set_facing(actor, _desired_move)
		apply_inputs(actor)

	func _tick_hunter(actor: Node3D, game: Node, delta: float, sk: float, mr: float) -> void:
		var pos := actor.global_position
		_set_claim(actor, game, "container", -1)

		if _spotted_prey != null:
			if not is_instance_valid(_spotted_prey) or _is_killer(_spotted_prey) or ("is_alive" in _spotted_prey and not bool(_spotted_prey.get("is_alive"))):
				_spotted_prey = null
				_chase_memory_t = 0.0

		# 用右键打开的手电筒光束探测视野内目标
		var beam_hit = _find_prey_in_flashlight(actor, game, sk)
		if beam_hit != null:
			if _spotted_prey == beam_hit:
				_chase_memory_t = lerpf(2.6, 4.8, sk)
				_last_seen_pos = (beam_hit as Node3D).global_position
			else:
				if _pending_prey != beam_hit:
					_pending_prey = beam_hit
					_spot_react_t = lerpf(0.42, 0.12, sk) * _pace_mul
				else:
					_spot_react_t -= delta
					if _spot_react_t <= 0.0:
						_spotted_prey = beam_hit
						_pending_prey = null
						_chase_memory_t = lerpf(2.6, 4.8, sk)
						_last_seen_pos = (beam_hit as Node3D).global_position
		else:
			_pending_prey = null

		# 状态 A：手电筒照到人 -> 紧跟追击并切换针筒左键注射感染
		if _spotted_prey != null and is_instance_valid(_spotted_prey):
			var prey3 := _spotted_prey as Node3D
			var to_p := _xz(prey3.global_position - pos)
			var dist := to_p.length()
			var has_los := _has_line_of_sight(actor, prey3)
			if has_los and dist <= 10.5:
				_chase_memory_t = lerpf(2.4, 4.5, sk)
				_last_seen_pos = prey3.global_position
			else:
				_chase_memory_t -= delta

			if _chase_memory_t <= 0.0 or dist > 12.0:
				_spotted_prey = null
				_has_patrol_target = false
				_apply_tool_stance(actor, true, false)
				_stance_timer = _rng.randf_range(2.5, 4.8)
			else:
				if dist <= 4.6:
					_apply_tool_stance(actor, false, true)
				elif dist >= 5.6:
					_apply_tool_stance(actor, true, false)

				var chase_dest := prey3.global_position if has_los else _last_seen_pos
				var move_c := _safe_dir(chase_dest - pos)
				var wd_c := _apply_watchdog(actor, move_c, delta, false)
				_desired_move = wd_c["dir"]
				_set_facing(actor, to_p if has_los else _desired_move)

				var on_cd: bool = "knife_on_cooldown" in actor and bool(actor.get("knife_on_cooldown"))
				var slash_range: float = lerpf(1.85, 2.25, sk)
				if dist <= slash_range and has_los and not on_cd and _slash_cd <= 0.0:
					_apply_tool_stance(actor, false, true)
					_set_facing(actor, to_p)
					if _rng.randf() >= mr * 0.45:
						_perform_inject_attack(actor, game)
					_slash_cd = lerpf(1.10, 0.55, sk)
				apply_inputs(actor)
				return

		# 状态 B：未照到人 -> 独立巡逻搜寻 + 等待时切换右键手电筒与针筒
		_stance_timer -= delta
		if _stance_timer <= 0.0:
			if _flashlight_on:
				_apply_tool_stance(actor, false, true)
				_stance_timer = _rng.randf_range(1.0, 2.4)
			else:
				_apply_tool_stance(actor, true, false)
				_stance_timer = _rng.randf_range(2.6, 5.4)

		if _patrol_wait_t > 0.0:
			_patrol_wait_t -= delta
			_sweep_phase += delta * _sweep_speed
			var look_ang := sin(_sweep_phase) * 0.85
			var base_look := _facing_dir if _facing_dir.length_squared() > 0.001 else Vector3(0.0, 0.0, -1.0)
			_face_dir(actor, base_look.rotated(Vector3.UP, look_ang))
			_desired_move = Vector3.ZERO
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			apply_inputs(actor)
			return

		_patrol_timer -= delta
		if not _has_patrol_target or _patrol_timer <= 0.0 or _xz(_patrol_target - pos).length() < 1.35:
			if _has_patrol_target and _rng.randf() < 0.35:
				_patrol_wait_t = _rng.randf_range(0.6, 1.7)
				if _rng.randf() < 0.55:
					_apply_tool_stance(actor, not _flashlight_on, _flashlight_on)
					_stance_timer = _rng.randf_range(1.6, 3.4)
			_patrol_target = _pick_hunter_patrol_target(actor, game, sk)
			_has_patrol_target = true
			_patrol_timer = _rng.randf_range(3.5, 6.8)

		var move_p := _safe_dir(_patrol_target - pos)
		var wd_p := _apply_watchdog(actor, move_p, delta, false)
		if wd_p["retarget"]:
			_patrol_target = _pick_hunter_patrol_target(actor, game, sk)
			_patrol_timer = _rng.randf_range(3.0, 5.5)
		_desired_move = wd_p["dir"]
		if _desired_move.length_squared() > 0.001:
			_sweep_phase += delta * _sweep_speed
			var sweep := sin(_sweep_phase) * 0.35
			_set_facing(actor, _desired_move.rotated(Vector3.UP, sweep))
		apply_inputs(actor)

	func _tick_survivor(actor: Node3D, game: Node, delta: float, sk: float) -> void:
		var pos := actor.global_position
		_set_claim(actor, game, "container", -1)
		if not _survivor_light_off_done:
			_survivor_light_off_done = true
			_apply_tool_stance(actor, false, false)

		var killers := _alive_killers(actor, game)
		var nearest_k: Node3D = null
		var nearest_k_dist: float = INF
		var spotted_by_killer: bool = false
		var awareness: float = lerpf(4.8, 8.0, sk)

		for k in killers:
			var k3 := k as Node3D
			var to_me := _xz(pos - k3.global_position)
			var d := to_me.length()
			if d < nearest_k_dist:
				nearest_k_dist = d
				nearest_k = k3
			if d <= awareness:
				var close_danger: bool = d <= lerpf(2.8, 3.8, sk)
				var k_fwd := _get_actor_forward(k3)
				var facing_me: bool = d > 0.05 and k_fwd.dot(to_me / d) >= 0.40
				if close_danger or (facing_me and _has_line_of_sight(k3, actor)):
					spotted_by_killer = true

		if spotted_by_killer:
			if _flee_timer <= 0.0:
				if _flee_react_t < 0.0:
					_flee_react_t = lerpf(0.55, 0.12, sk) * _pace_mul
				else:
					_flee_react_t -= delta
					if _flee_react_t <= 0.0:
						_flee_timer = _rng.randf_range(2.8, 4.8)
						_flee_target = _pick_safe_spot(actor, game, killers, true)
						_has_flee_target = true
						_has_hide_spot = false
			else:
				_flee_timer = maxf(_flee_timer, 1.4)
		else:
			_flee_react_t = -1.0

		if _flee_timer > 0.0:
			_flee_timer -= delta
			if not _has_flee_target or _xz(_flee_target - pos).length() < 1.5:
				_flee_target = _pick_safe_spot(actor, game, killers, true)
				_has_flee_target = true
			var steer := _safe_dir(_flee_target - pos) * 1.1
			if nearest_k != null and nearest_k_dist < awareness + 2.0:
				var away := _safe_dir(pos - nearest_k.global_position)
				steer += away * lerpf(1.0, 1.6, sk)
			var panic_wobble: float = sin(float(Time.get_ticks_msec()) * 0.004 * _pace_mul + _sweep_phase) * lerpf(0.32, 0.05, sk)
			var flee_dir := _safe_dir(steer).rotated(Vector3.UP, panic_wobble)
			var wd_f := _apply_watchdog(actor, flee_dir, delta, false)
			if wd_f["retarget"]:
				_flee_target = _pick_safe_spot(actor, game, killers, true)
			_desired_move = wd_f["dir"]
			if _desired_move.length_squared() > 0.001:
				_set_facing(actor, _desired_move)
			apply_inputs(actor)
			return

		_hide_relocate_t -= delta
		var killer_drifting_near: bool = nearest_k != null and nearest_k_dist < awareness + 2.2 and _hide_relocate_t < 6.0
		if not _has_hide_spot or _hide_relocate_t <= 0.0 or killer_drifting_near:
			_hide_spot = _pick_safe_spot(actor, game, killers, false)
			_has_hide_spot = true
			_hide_relocate_t = _rng.randf_range(9.0, 17.0)

		var to_hide := _xz(_hide_spot - pos)
		if to_hide.length() <= 1.15:
			_desired_move = Vector3.ZERO
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			if nearest_k != null:
				_set_facing(actor, nearest_k.global_position - pos)
			apply_inputs(actor)
			return

		var move_h := _safe_dir(to_hide)
		var wd_h := _apply_watchdog(actor, move_h, delta, false)
		if wd_h["retarget"]:
			_hide_spot = _pick_safe_spot(actor, game, killers, false)
		_desired_move = wd_h["dir"]
		if _desired_move.length_squared() > 0.001:
			_set_facing(actor, _desired_move)
		apply_inputs(actor)

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var alive_ok: bool = (not ("is_alive" in actor) or bool(actor.get("is_alive"))) and (not ("active" in actor) or bool(actor.get("active")))
		if not alive_ok:
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_slash_cd = maxf(0.0, _slash_cd - delta)
		var sk: float = _skill()
		var mr: float = float(profile.get("mistake_rate", 0.12))
		var hunt_phase: bool = "searching_disabled" in game and bool(game.get("searching_disabled"))

		if not hunt_phase:
			_tick_search_phase(actor, game, delta, sk)
			return

		if "searching" in actor and bool(actor.get("searching")) and actor.has_method("stop_searching"):
			actor.stop_searching()

		if _is_killer(actor):
			_tick_hunter(actor, game, delta, sk, mr)
		else:
			_tick_survivor(actor, game, delta, sk)
