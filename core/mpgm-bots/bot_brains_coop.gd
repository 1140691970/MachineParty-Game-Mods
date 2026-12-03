extends RefCounted

## Collect, Assemble & Pass Bot Brains (3 official minigames):
## 8.  ManufactureGun (枪械工厂)
## 9.  ForkliftCertified (叉车认证)
## 10. SpineBreaker (碎骨者)


class BaseCoopBrain:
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


class ManufactureGunBrain extends BaseCoopBrain:
	var _workstation = null
	var _target_item = null
	var _interact_cd: float = 0.0
	var _shoot_cd: float = 0.0

	func _find_own_workstation(actor: Node, game: Node):
		var ws_list = game.get("workstations")
		var pres = actor.get("player_presence")
		var my_id: int = int(pres.get("network_id")) if pres != null and is_instance_valid(pres) else -1
		if ws_list is Array:
			for ws in (ws_list as Array):
				if ws != null and is_instance_valid(ws):
					var wsp = ws.get("player_presence")
					if wsp != null and is_instance_valid(wsp) and int(wsp.get("network_id")) == my_id:
						return ws
		var parent = game.get("workstations_node_parent")
		if parent is Node and is_instance_valid(parent):
			for ws in (parent as Node).get_children():
				var wsp = ws.get("player_presence") if "player_presence" in ws else null
				if wsp != null and is_instance_valid(wsp) and int(wsp.get("network_id")) == my_id:
					return ws
		return null

	func _find_matching_item(actor: Node3D, game: Node, needed_var: int):
		var items_pool = game.get("items")
		var pool: Array = []
		if items_pool is Array:
			pool = items_pool
		elif game.get("items_node_parent") is Node:
			pool = (game.get("items_node_parent") as Node).get_children()
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
		var allow_wrong := randf() < float(profile.get("mistake_rate", 0.1)) * 0.25
		for it in pool:
			if not (it is Node3D) or not is_instance_valid(it):
				continue
			if (it as Node3D).global_position.y < -50.0:
				continue
			if watchdog != null and watchdog.is_blacklisted(it.get_instance_id()):
				continue
			var v: int = int(it.get("variation")) if "variation" in it else 0
			if v <= 0:
				continue
			if not allow_wrong and v != needed_var:
				continue
			var d2 := pos.distance_squared_to((it as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = it
		return best

	func _nearest_alive_rival(actor: Node3D, game: Node):
		var players_dict = game.get("active_players")
		if not (players_dict is Dictionary):
			return null
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
		for p in (players_dict as Dictionary).values():
			if p == null or not is_instance_valid(p) or p == actor:
				continue
			if "active" in p and not bool(p.get("active")):
				continue
			var d2 := pos.distance_squared_to((p as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = p
		return best

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var active_ok: bool = (not ("active" in actor) or bool(actor.get("active"))) and (not ("finished" in actor) or not bool(actor.get("finished")))
		if not active_ok:
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_interact_cd -= delta
		_shoot_cd -= delta
		var pos := actor.global_position

		# Phase A: Has assembled gun -> chase & shoot rivals
		if "has_gun" in actor and bool(actor.get("has_gun")):
			var target = _nearest_alive_rival(actor, game)
			if target != null:
				var to_t := _xz((target as Node3D).global_position - pos)
				_face_dir(actor, to_t)
				var move_dir := to_t.normalized() if to_t.length() > 3.0 else Vector3.ZERO
				if _shoot_cd <= 0.0 and to_t.length() <= 14.0:
					if randf() > float(profile.get("aim_jitter_rad", 0.1)):
						_face_dir(actor, to_t)
					else:
						_face_dir(actor, to_t.rotated(Vector3.UP, randf_range(-0.25, 0.25)))
					if actor.has_method("gun_shot_rpc"):
						actor.gun_shot_rpc.rpc()
					_shoot_cd = maxf(0.35, float(profile.get("action_interval", 0.35)) * 2.0)
				var wd := _apply_watchdog(actor, move_dir, delta, false)
				_desired_move = wd["dir"]
				apply_inputs(actor)
			return

		if _workstation == null or not is_instance_valid(_workstation):
			_workstation = _find_own_workstation(actor, game)
		if _workstation == null:
			var wd_idle := _apply_watchdog(actor, Vector3.ZERO, delta, false)
			_desired_move = wd_idle["dir"]
			apply_inputs(actor)
			return

		var raw_in_range = actor.get("interacts_in_range") if "interacts_in_range" in actor else null
		var in_range: Array = raw_in_range if raw_in_range is Array else []
		var held_var: int = int(actor.get("held_item_variation")) if "held_item_variation" in actor else 0
		var raw_seq = _workstation.get("item_sequence") if "item_sequence" in _workstation else null
		var seq: Array = raw_seq if raw_seq is Array else []
		var seq_idx: int = int(_workstation.get("current_item_sequence_index")) if "current_item_sequence_index" in _workstation else 0
		var needed_var: int = int(seq[seq_idx]) if seq_idx >= 0 and seq_idx < seq.size() else 0

		# Phase B: Workstation already has finished gun -> go pick it up
		if "has_gun" in _workstation and bool(_workstation.get("has_gun")):
			if held_var != 0 and actor.has_method("try_drop_item"):
				actor.try_drop_item()
			if in_range.has(_workstation) and _interact_cd <= 0.0:
				if actor.has_method("set_has_gun_rpc") and _workstation.has_method("set_has_gun_rpc"):
					actor.set_has_gun_rpc.rpc(true)
					_workstation.set_has_gun_rpc.rpc(false)
					_interact_cd = 0.3
					return
			var to_ws := _safe_dir((_workstation as Node3D).global_position - pos)
			var wd_ws := _apply_watchdog(actor, to_ws, delta, false)
			_desired_move = wd_ws["dir"]
			apply_inputs(actor)
			return

		# Phase C: Holding an item -> deliver to own workstation (or drop if wrong)
		if held_var != 0:
			if needed_var != 0 and held_var != needed_var and actor.has_method("try_drop_item"):
				actor.try_drop_item()
				_interact_cd = 0.25
				return
			if in_range.has(_workstation) and _interact_cd <= 0.0 and bool(_workstation.get("can_interact")):
				if held_var == needed_var:
					if actor.has_method("play_insert_item_into_workbench_sound"):
						actor.play_insert_item_into_workbench_sound()
					if actor.has_method("set_item_variation_rpc"):
						actor.set_item_variation_rpc.rpc(0)
					if _workstation.has_method("increment_item_sequence"):
						_workstation.increment_item_sequence()
					_interact_cd = maxf(0.20, float(profile.get("action_interval", 0.3)))
					return
			var to_ws2 := _safe_dir((_workstation as Node3D).global_position - pos)
			var wd_del := _apply_watchdog(actor, to_ws2, delta, false)
			_desired_move = wd_del["dir"]
			apply_inputs(actor)
			return

		# Phase D: Empty-handed -> fetch matching part
		if _interact_cd <= 0.0:
			for it in in_range:
				if it == null or not is_instance_valid(it) or not ("variation" in it):
					continue
				var iv: int = int(it.get("variation"))
				if iv > 0 and (needed_var == 0 or iv == needed_var):
					actor.set("held_item_reference", it)
					if actor.has_method("set_item_variation_rpc"):
						actor.set_item_variation_rpc.rpc(iv)
					if it.has_method("set_variation_rpc"):
						it.set_variation_rpc.rpc(0, false)
					if it.has_method("teleport_rpc"):
						it.teleport_rpc.rpc(Vector3.DOWN * 999.0, Vector3.ZERO)
					_interact_cd = maxf(0.20, float(profile.get("action_interval", 0.3)))
					_target_item = null
					return

		if _target_item == null or not is_instance_valid(_target_item) or (int(_target_item.get("variation")) != needed_var and needed_var != 0) or (_target_item as Node3D).global_position.y < -50.0:
			_target_item = _find_matching_item(actor, game, needed_var)

		var move_dir := Vector3.ZERO
		if _target_item is Node3D and is_instance_valid(_target_item):
			move_dir = _safe_dir((_target_item as Node3D).global_position - pos)
		else:
			move_dir = _safe_dir((_workstation as Node3D).global_position - pos)

		var wd_f := _apply_watchdog(actor, move_dir, delta, false)
		if wd_f["retarget"] and _target_item != null and is_instance_valid(_target_item):
			watchdog.blacklist((_target_item as Node).get_instance_id(), 2.5)
			_target_item = null
		_desired_move = wd_f["dir"]
		apply_inputs(actor)


class ForkliftCertifiedBrain extends BaseCoopBrain:
	var _target_crate = null
	var _crate_scan_cd: float = 0.0
	var _fork_cd: float = 0.0
	var _reverse_t: float = 0.0
	var _reverse_steer: float = 1.0
	var _steer_val: float = 0.0
	var _pedal_val: float = 0.0

	func _own_delivery_area(actor: Node, game: Node):
		var da = actor.get("delivery_area") if "delivery_area" in actor else null
		if da != null and is_instance_valid(da):
			return da
		var areas = game.get("delivery_areas")
		var pres = actor.get("player_presence")
		var my_id: int = int(pres.get("network_id")) if pres != null and is_instance_valid(pres) else -1
		if areas is Array:
			for a in (areas as Array):
				if a != null and is_instance_valid(a) and "belongs_to_id" in a and int(a.get("belongs_to_id")) == my_id:
					return a
		return null

	func _find_crates(node: Node, out: Array) -> void:
		if "in_delivery_area" in node and "active" in node and node.has_method("set_forked_rpc"):
			out.append(node)
			return
		for ch in node.get_children():
			_find_crates(ch, out)

	func _pick_crate(actor: Node3D, game: Node, own_da):
		var crates: Array = []
		var cm = game.get("crate_manager")
		if cm is Node and is_instance_valid(cm):
			_find_crates(cm, crates)
		if crates.is_empty():
			_find_crates(game, crates)
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
		var can_steal := randf() < float(profile.get("steal_prob", 0.25))
		for c in crates:
			if not (c is Node3D) or not is_instance_valid(c):
				continue
			if "active" in c and not bool(c.get("active")):
				continue
			if watchdog != null and watchdog.is_blacklisted(c.get_instance_id()):
				continue
			var cpos := (c as Node3D).global_position
			if cpos.y < -5.0:
				continue
			var in_da: bool = "in_delivery_area" in c and bool(c.get("in_delivery_area"))
			if in_da:
				if own_da is Node3D and is_instance_valid(own_da) and _xz(cpos - (own_da as Node3D).global_position).length() < 8.5:
					continue # Already in our own bay
				if not can_steal:
					continue
			var d2 := pos.distance_squared_to(cpos)
			if d2 < best_d2:
				best_d2 = d2
				best = c
		return best

	func _steer_toward(actor: Node3D, target_pos: Vector3) -> void:
		var fwd: Vector3 = -actor.global_transform.basis.z
		fwd.y = 0.0
		fwd = fwd.normalized() if fwd.length_squared() > 0.0001 else Vector3(0.0, 0.0, -1.0)
		var to_t := _xz(target_pos - actor.global_position)
		var dist := to_t.length()
		if dist < 0.25:
			_pedal_val = 0.0
			_steer_val = 0.0
			return
		var sk: float = float(profile.get("skill", 0.55))
		var mr: float = float(profile.get("mistake_rate", 0.12))
		var pace: float = lerpf(0.68, 1.0, sk)
		var dir := to_t / dist
		var dot_f := fwd.dot(dir)
		var cross_y := fwd.cross(dir).y
		var wobble: float = sin(float(Time.get_ticks_msec()) * 0.003 + float(_bot_num) * 1.7) * mr * 0.45
		# If target is sharply behind and close, reverse-turn to avoid circling forever
		if dot_f < -0.25 and dist < 5.5:
			_pedal_val = -0.85 * pace
			_steer_val = clampf(-cross_y * 2.0 + wobble, -1.0, 1.0)
		else:
			_pedal_val = (1.0 if dot_f > 0.15 else 0.55) * pace
			_steer_val = clampf(cross_y * lerpf(1.7, 2.35, sk) + wobble, -1.0, 1.0)

	func apply_inputs(actor: Node) -> void:
		if not is_instance_valid(actor):
			return
		if "steering" in actor:
			actor.set("steering", _steer_val)
		if "pedal" in actor:
			actor.set("pedal", _pedal_val)
		if "movement_input" in actor:
			actor.set("movement_input", Vector3(_steer_val, 0.0, _pedal_val))

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var active_ok: bool = (not ("active" in actor) or bool(actor.get("active"))) and (not ("can_control" in actor) or bool(actor.get("can_control")))
		if not active_ok:
			_steer_val = 0.0
			_pedal_val = 0.0
			apply_inputs(actor)
			return

		_fork_cd -= delta
		_crate_scan_cd = maxf(0.0, _crate_scan_cd - delta)
		if _reverse_t > 0.0:
			_reverse_t -= delta
			_pedal_val = -1.0
			_steer_val = _reverse_steer
			apply_inputs(actor)
			return

		var own_da = _own_delivery_area(actor, game)
		var forked = actor.get("forked_crate") if "forked_crate" in actor else null
		var pos := actor.global_position
		var target_pos := pos

		var sk: float = float(profile.get("skill", 0.55))
		var fork_base_cd: float = lerpf(0.75, 0.32, sk)
		if forked != null and is_instance_valid(forked):
			# Lift fork if lowered, drive to own DropArea, then drop crate
			if "is_fork_down" in actor and bool(actor.get("is_fork_down")) and _fork_cd <= 0.0 and actor.has_method("toggle_fork"):
				actor.toggle_fork()
				_fork_cd = fork_base_cd
			if own_da is Node3D and is_instance_valid(own_da):
				target_pos = (own_da as Node3D).global_position
				_steer_toward(actor, target_pos)
				if _xz(target_pos - pos).length() < 3.6 and _fork_cd <= 0.0:
					if actor.has_method("place_item"):
						actor.place_item()
					elif actor.has_method("toggle_fork"):
						actor.toggle_fork()
					_fork_cd = fork_base_cd + 0.12
			else:
				_steer_val = 0.0
				_pedal_val = 0.3
		else:
			# Ensure fork is lowered before scooping
			if "is_fork_down" in actor and not bool(actor.get("is_fork_down")) and _fork_cd <= 0.0 and actor.has_method("toggle_fork"):
				actor.toggle_fork()
				_fork_cd = fork_base_cd
			# Grab crate if in fork range
			var raw_in_fork = actor.get("in_fork_range") if "in_fork_range" in actor else null
			var in_fork: Array = raw_in_fork if raw_in_fork is Array else []
			if not in_fork.is_empty() and _fork_cd <= 0.0:
				for c in in_fork:
					if c != null and is_instance_valid(c):
						if actor.has_method("attach_crate_rpc"):
							actor.attach_crate_rpc.rpc(c.get_path())
							_fork_cd = fork_base_cd
							_target_crate = null
							break
			if (_target_crate == null or not is_instance_valid(_target_crate)) and _crate_scan_cd <= 0.0:
				_target_crate = _pick_crate(actor, game, own_da)
				_crate_scan_cd = 0.35 if _target_crate == null else 0.15
			if _target_crate is Node3D and is_instance_valid(_target_crate):
				target_pos = (_target_crate as Node3D).global_position
				_steer_toward(actor, target_pos)
			else:
				target_pos = Vector3.ZERO
				_steer_toward(actor, target_pos)

		var wd := _apply_watchdog(actor, _safe_dir(target_pos - pos), delta, false)
		if wd["retarget"]:
			_reverse_t = 0.75
			_reverse_steer = -1.0 if randf() < 0.5 else 1.0
			if _target_crate != null and is_instance_valid(_target_crate):
				watchdog.blacklist((_target_crate as Node).get_instance_id(), 2.5)
				_target_crate = null

		apply_inputs(actor)


class SpineBreakerBrain extends BaseCoopBrain:
	var _throw_cd: float = 0.0

	func _nearest_unattached_prey(actor: Node3D, game: Node):
		var players_dict = game.get("active_players")
		if not (players_dict is Dictionary):
			return null
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
		for p in (players_dict as Dictionary).values():
			if p == null or not is_instance_valid(p) or p == actor:
				continue
			if "active" in p and not bool(p.get("active")):
				continue
			if "has_spine_breaker" in p and bool(p.get("has_spine_breaker")):
				continue
			var d2 := pos.distance_squared_to((p as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = p
		return best

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var active_ok: bool = (not ("active" in actor) or bool(actor.get("active"))) and (not ("can_act" in actor) or bool(actor.get("can_act")))
		if not active_ok:
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_throw_cd -= delta
		var pos := actor.global_position
		var has_dev: bool = "has_spine_breaker" in actor and bool(actor.get("has_spine_breaker"))
		var move_dir := Vector3.ZERO

		if has_dev:
			var prey = _nearest_unattached_prey(actor, game)
			if prey is Node3D and is_instance_valid(prey):
				var to_prey := _xz((prey as Node3D).global_position - pos)
				var dist := to_prey.length()
				move_dir = _safe_dir(to_prey)
				var throw_range: float = lerpf(4.0, 6.2, float(profile.get("skill", 0.5)))
				var dev = actor.get("mpgm_current_device") if "mpgm_current_device" in actor else actor.get("spine_breaker_device")
				var urgent := false
				if dev != null and is_instance_valid(dev) and "activation_timer" in dev:
					var tm = dev.get("activation_timer")
					if is_instance_valid(tm) and tm is Timer and not tm.is_stopped() and tm.time_left <= 2.2:
						urgent = true
				if (dist <= throw_range or urgent) and _throw_cd <= 0.0:
					_face_dir(actor, to_prey)
					var wr = actor.get("wall_raycast")
					var wall_hit := false
					if wr is RayCast3D and is_instance_valid(wr):
						(wr as RayCast3D).force_raycast_update()
						if (wr as RayCast3D).is_colliding():
							var col = (wr as RayCast3D).get_collider()
							if col != null and not ("has_spine_breaker" in col) and not ("is_attached" in col):
								wall_hit = true
					if (not wall_hit or urgent) and actor.has_method("throw_spine_breaker_rpc"):
						actor.throw_spine_breaker_rpc.rpc()
						_throw_cd = 0.65
		else:
			# Flee nearest threatening device or attached player
			var threats: Array = []
			var devs = game.get("_mpgm_devices")
			if devs is Array:
				threats.append_array(devs)
			elif game.get("device") != null:
				threats.append(game.get("device"))
			var steer := Vector3.ZERO
			var awareness: float = float(profile.get("awareness_radius", 10.0))
			for d in threats:
				if not (d is Node3D) or not is_instance_valid(d):
					continue
				if "deactivated" in d and bool(d.get("deactivated")):
					continue
				var away := _xz(pos - (d as Node3D).global_position)
				var dist := away.length()
				if dist < awareness:
					steer += (away.normalized() if dist > 0.05 else Vector3(1.0, 0.0, 0.0)) * (awareness - dist + 1.0)
			# Soft pull toward arena center to avoid corner trapping
			var to_c := _xz(Vector3.ZERO - pos)
			if to_c.length() > 7.0:
				steer += to_c.normalized() * 3.5
			if steer.length_squared() < 0.01:
				var ang := float(Time.get_ticks_msec()) * 0.001 + float(_bot_num)
				steer = Vector3(cos(ang), 0.0, sin(ang))
			move_dir = _safe_dir(steer)

		var wd := _apply_watchdog(actor, move_dir, delta, false)
		_desired_move = wd["dir"]
		apply_inputs(actor)
