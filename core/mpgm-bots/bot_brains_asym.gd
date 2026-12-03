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
	var _crouch_cd: float = 0.0
	var _crouch_hold: float = 0.0
	var _recover_approach_t: float = 0.0
	var _finish_hold_t: float = 0.0
	var _finish_sent: bool = false
	var _crouch_rpc_cd: float = 0.0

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
		# Void rescue: if somehow pushed off terrain below tower floor, teleport safely back in front of center approach
		if pos.y < -4.0:
			if actor.has_method("teleport_rpc"):
				actor.teleport_rpc.rpc(Vector3(0.0, 0.5, -12.0))
			_recover_approach_t = 0.0
			_finish_hold_t = 0.0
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

		# Lateral laser/sightline dodge ONLY in open field (Z > -8.0); inside funnel go strictly to center corridor
		var under_aim := false
		if not in_tower_funnel:
			var hunters: Array = []
			var h_arr = game.get("_hunter_players")
			if h_arr is Array and not (h_arr as Array).is_empty():
				hunters.append_array(h_arr as Array)
			elif game.get("hunter_player") != null:
				hunters.append(game.get("hunter_player"))

			var best_threat_align := -1.0
			var best_threat_perp := Vector3.ZERO
			for h in hunters:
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
	var _target_duck = null
	var _aim_offset: Vector2 = Vector2.ZERO
	var _laser_active: bool = false

	func _pick_duck(game: Node):
		var ducks = game.get("duck_players")
		var pool: Array = []
		if ducks is Dictionary:
			pool = (ducks as Dictionary).values()
		elif ducks is Array:
			pool = ducks as Array
		var best = null
		var best_score := INF
		for d in pool:
			if d == null or not is_instance_valid(d):
				continue
			if "active" in d and not bool(d.get("active")):
				continue
			var hp: int = int(d.get("health")) if "health" in d else 1
			if hp <= 0:
				continue
			# Prioritize ducks closest to FinishArea (lowest Z) and lower health
			var sc: float = (d as Node3D).global_position.z + float(hp) * 8.0
			if sc < best_score:
				best_score = sc
				best = d
		return best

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
				ray.force_raycast_update()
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
		var active_ok: bool = (not ("active" in actor) or bool(actor.get("active"))) and (not ("can_aim" in actor) or bool(actor.get("can_aim")))
		_laser_active = active_ok
		if not active_ok:
			_sync_laser_visuals(actor)
			return

		var mag: int = int(actor.get("num_of_current_rounds_in_magazine")) if "num_of_current_rounds_in_magazine" in actor else 1
		if mag <= 0:
			if actor.has_method("reload"):
				actor.call("reload")
			_sync_laser_visuals(actor)
			return

		_fire_cd -= delta
		_retarget_cd -= delta
		if _target_duck == null or not is_instance_valid(_target_duck) or ("health" in _target_duck and int(_target_duck.get("health")) <= 0) or _retarget_cd <= 0.0:
			_target_duck = _pick_duck(game)
			_retarget_cd = randf_range(0.8, 1.8)
			var jitter: float = float(profile.get("aim_jitter_rad", 0.1))
			_aim_offset = Vector2(randf_range(-jitter, jitter), randf_range(-jitter * 0.6, jitter * 0.6))

		if not (_target_duck is Node3D) or not is_instance_valid(_target_duck):
			_sync_laser_visuals(actor)
			return

		var cam_h = actor.get("camera_horizontal") as Node3D
		var cam_v = actor.get("camera_vertical") as Node3D
		var cam = actor.get("camera") as Node3D
		var origin: Vector3 = cam.global_position if cam != null and is_instance_valid(cam) else actor.global_position + Vector3.UP * 1.4
		var aim_pt: Vector3 = (_target_duck as Node3D).global_position + Vector3(0.0, 0.85, 0.0)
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

		var can_shoot: bool = not ("can_shoot" in actor) or bool(actor.get("can_shoot"))
		if aligned and can_shoot and _fire_cd <= 0.0 and actor.has_method("shoot"):
			actor.call("shoot")
			_fire_cd = maxf(0.32, float(profile.get("action_interval", 0.35)) * 1.6)
			var j2: float = float(profile.get("aim_jitter_rad", 0.1))
			_aim_offset = Vector2(randf_range(-j2, j2), randf_range(-j2 * 0.6, j2 * 0.6))


class KnifeOfficeBrain extends BaseAsymBrain:
	var _target_container = null
	var _slash_cd: float = 0.0

	func _nearest_searchable(actor: Node3D, game: Node):
		var pool = game.get("_mpgm_searchables")
		if not (pool is Array) or (pool as Array).is_empty():
			pool = game.get("searchables")
		if not (pool is Array):
			return null
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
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
			if d2 < best_d2:
				best_d2 = d2
				best = s
		return best

	func _is_killer(p: Node) -> bool:
		return ("is_infected" in p and bool(p.get("is_infected"))) or ("is_holding_syringe" in p and bool(p.get("is_holding_syringe"))) or ("has_item" in p and bool(p.get("has_item")))

	func _nearest_prey(actor: Node3D, game: Node):
		var players_dict = game.get("active_players")
		if not (players_dict is Dictionary):
			return null
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
		for p in (players_dict as Dictionary).values():
			if p == null or not is_instance_valid(p) or p == actor:
				continue
			if "is_alive" in p and not bool(p.get("is_alive")):
				continue
			if "active" in p and not bool(p.get("active")):
				continue
			if _is_killer(p):
				continue
			var d2 := pos.distance_squared_to((p as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = p
		return best

	func _nearest_killer(actor: Node3D, game: Node):
		var players_dict = game.get("active_players")
		if not (players_dict is Dictionary):
			return null
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
		for p in (players_dict as Dictionary).values():
			if p == null or not is_instance_valid(p) or p == actor:
				continue
			if "is_alive" in p and not bool(p.get("is_alive")):
				continue
			if not _is_killer(p):
				continue
			var d2 := pos.distance_squared_to((p as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = p
		return best

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var alive_ok: bool = (not ("is_alive" in actor) or bool(actor.get("is_alive"))) and (not ("active" in actor) or bool(actor.get("active")))
		if not alive_ok:
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_slash_cd -= delta
		var pos := actor.global_position
		var hunt_phase: bool = "searching_disabled" in game and bool(game.get("searching_disabled"))

		# Phase 1: Search drawers/containers
		if not hunt_phase:
			var raw_in_range = actor.get("searchables_in_range") if "searchables_in_range" in actor else null
			var in_range: Array = raw_in_range if raw_in_range is Array else []
			var searching: bool = "searching" in actor and bool(actor.get("searching"))
			var cur_s = actor.get("current_searchable") if "current_searchable" in actor else null

			if searching and cur_s != null and is_instance_valid(cur_s):
				if bool(cur_s.get("searched")):
					if actor.has_method("stop_searching"):
						actor.stop_searching()
					_target_container = null
					return
				_desired_move = Vector3.ZERO
				apply_inputs(actor)
				var sk_s: float = float(profile.get("skill", 0.55))
				var prog: float = float(actor.get("search_progress")) + delta * lerpf(0.80, 1.12, sk_s)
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
					actor.set("current_searchable", null)
					actor.set("search_progress", 0.0)
					if actor.has_method("stop_searching"):
						actor.stop_searching()
					_target_container = null
				return

			# Start searching if standing near an unsearched container
			for s in in_range:
				if s != null and is_instance_valid(s) and not bool(s.get("searched")) and not bool(s.get("in_use")):
					actor.set("searching", true)
					if actor.has_method("anim_start_searching"):
						actor.anim_start_searching()
					actor.set("current_searchable", s)
					if s.has_method("set_in_use_rpc"):
						s.set_in_use_rpc.rpc(true)
					if actor.has_method("start_searching_sound_rpc"):
						actor.start_searching_sound_rpc.rpc()
					_desired_move = Vector3.ZERO
					apply_inputs(actor)
					return

			if _target_container == null or not is_instance_valid(_target_container) or bool(_target_container.get("searched")) or bool(_target_container.get("in_use")):
				_target_container = _nearest_searchable(actor, game)

			var move_dir := Vector3.ZERO
			if _target_container is Node3D and is_instance_valid(_target_container):
				move_dir = _safe_dir((_target_container as Node3D).global_position - pos)
			else:
				var ang := float(Time.get_ticks_msec()) * 0.001 + float(_bot_num)
				move_dir = Vector3(cos(ang), 0.0, sin(ang))

			var wd := _apply_watchdog(actor, move_dir, delta, false)
			if wd["retarget"] and _target_container != null and is_instance_valid(_target_container):
				watchdog.blacklist((_target_container as Node).get_instance_id(), 3.0)
				_target_container = null
			_desired_move = wd["dir"]
			apply_inputs(actor)
			return

		# Phase 2: Hunt phase
		if "searching" in actor and bool(actor.get("searching")) and actor.has_method("stop_searching"):
			actor.stop_searching()

		var sk_h: float = float(profile.get("skill", 0.55))
		var mr_h: float = float(profile.get("mistake_rate", 0.12))
		var move_dir2 := Vector3.ZERO
		if _is_killer(actor):
			var prey = _nearest_prey(actor, game)
			if prey is Node3D and is_instance_valid(prey):
				var to_p := _xz((prey as Node3D).global_position - pos)
				move_dir2 = _safe_dir(to_p)
				var on_cd: bool = "knife_on_cooldown" in actor and bool(actor.get("knife_on_cooldown"))
				var slash_range: float = lerpf(1.65, 1.95, sk_h)
				if to_p.length() <= slash_range and not on_cd and _slash_cd <= 0.0:
					_face_dir(actor, to_p)
					if randf() >= mr_h * 0.45:
						if actor.has_method("syringe_slash_rpc"):
							actor.syringe_slash_rpc.rpc()
						elif actor.has_method("infected_slash_rpc"):
							actor.infected_slash_rpc.rpc()
					_slash_cd = maxf(0.35, float(profile.get("action_interval", 0.35)) * lerpf(2.1, 1.15, sk_h))
		else:
			var killer = _nearest_killer(actor, game)
			var steer := Vector3.ZERO
			if killer is Node3D and is_instance_valid(killer):
				var away := _xz(pos - (killer as Node3D).global_position)
				var d := away.length()
				if d < float(profile.get("awareness_radius", 12.0)):
					steer += (away.normalized() if d > 0.05 else Vector3(1.0, 0.0, 0.0)) * lerpf(1.35, 2.35, sk_h)
			# Keep moving along office corridors
			var ang2 := float(Time.get_ticks_msec()) * 0.0008 + float(_bot_num) * 1.1
			steer += Vector3(cos(ang2), 0.0, sin(ang2)) * 0.75
			move_dir2 = _safe_dir(steer)

		var wd2 := _apply_watchdog(actor, move_dir2, delta, false)
		_desired_move = wd2["dir"]
		apply_inputs(actor)
