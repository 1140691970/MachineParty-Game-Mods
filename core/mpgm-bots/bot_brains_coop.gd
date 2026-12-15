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

	func _are_teammates(a: Node, b: Node) -> bool:
		if a == null or b == null or a == b or not Engine.has_meta(&"mpm_team_party"):
			return false
		var tp_meta = Engine.get_meta(&"mpm_team_party")
		if not (tp_meta is Dictionary) or not bool((tp_meta as Dictionary).get("enabled", false)):
			return false
		var pa = a.get("player_presence") if "player_presence" in a else null
		var pb = b.get("player_presence") if "player_presence" in b else null
		if pa == null or pb == null or not ("network_id" in pa) or not ("network_id" in pb):
			return false
		var tp_node = (tp_meta as Dictionary).get("node", null)
		if tp_node != null and is_instance_valid(tp_node) and tp_node.has_method("are_teammates"):
			return bool(tp_node.call("are_teammates", int(pa.get("network_id")), int(pb.get("network_id"))))
		return false


class ManufactureGunBrain extends BaseCoopBrain:
	## 枪械工厂人机策略：
	## 1. 开局超过 20 秒（21~27s）后才允许启动组装，此前全部人机仅随机游走。
	## 2. 整场对局最多只有 1 名人机可认领组装资格，其余人机整场仅随机游走、不抢零件不装枪。
	## 3. 组装人机会逐件组装，有概率拿错零件并发现拿错后丢弃重拿正确零件，最终完成装枪。
	## 4. 装好枪后开火间隔严格 >= 5 秒（5.2~8.2s），且每 4 枪中最多只有 1 枪瞄准目标（其余 3 枪明显偏射，保证最多 4 中 1）。
	const _META_ASSEMBLER_ID := &"mpgm_gun_factory_assembler_id"
	const _ARENA_CENTER := Vector3(1.5, 0.0, 0.0)
	const _MIN_SHOOT_INTERVAL := 5.2
	const _MAX_SHOOT_INTERVAL := 8.2
	const _WRONG_PART_CHANCE := 0.40

	var _workstation = null
	var _target_item = null
	var _interact_cd: float = 0.0
	var _shoot_cd: float = 0.0
	var _post_shot_hold: float = 0.0

	# 随机游走状态
	var _wander_dir: Vector3 = Vector3.ZERO
	var _wander_timer: float = 0.0
	var _pause_timer: float = 0.0

	# 延迟组装与拿错纠错状态
	var _elapsed: float = 0.0
	var _start_assemble_delay: float = 23.0
	var _step_pause_timer: float = 0.0
	var _rolled_seq_idx: int = -1
	var _want_wrong_item: bool = false
	var _wrong_realize_timer: float = 0.0
	var _gun_cd_initialized: bool = false

	# 4 枪最多中 1 枪循环计数
	var _shot_cycle_idx: int = 0
	var _accurate_slot: int = 0

	func _init(prof: Dictionary, wd, bot_number: int = 1) -> void:
		super._init(prof, wd, bot_number)
		_start_assemble_delay = randf_range(21.0, 27.0)
		_accurate_slot = randi_range(0, 3)

	func _pick_wander_dir(pos: Vector3) -> Vector3:
		var ang := randf_range(0.0, TAU)
		var dir := Vector3(cos(ang), 0.0, sin(ang))
		if pos.x < -5.5 or pos.x > 9.5 or pos.z < -9.5 or pos.z > 9.5:
			var inward := _safe_dir(_ARENA_CENTER - pos)
			if inward != Vector3.ZERO:
				dir = _safe_dir(inward * 1.4 + dir * 0.6)
		return dir if dir != Vector3.ZERO else Vector3(1.0, 0.0, 0.0)

	func _tick_wander(actor: Node3D, delta: float) -> void:
		var pos := actor.global_position
		if _pause_timer > 0.0:
			_pause_timer -= delta
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_wander_timer -= delta
		if _wander_timer <= 0.0 or _wander_dir.length_squared() < 0.001:
			if _wander_dir.length_squared() >= 0.001 and randf() < 0.20:
				_pause_timer = randf_range(0.35, 0.85)
				_wander_dir = Vector3.ZERO
				_apply_watchdog(actor, Vector3.ZERO, delta, true)
				_desired_move = Vector3.ZERO
				apply_inputs(actor)
				return
			_wander_dir = _pick_wander_dir(pos)
			_wander_timer = randf_range(1.2, 2.8)

		var wd := _apply_watchdog(actor, _wander_dir, delta, false)
		if wd["retarget"]:
			var esc: Vector3 = _safe_dir(wd["dir"])
			_wander_dir = esc if esc != Vector3.ZERO else _pick_wander_dir(pos)
			_wander_timer = randf_range(1.0, 2.2)

		_desired_move = wd["dir"]
		if _desired_move.length_squared() > 0.001:
			_face_dir(actor, _desired_move)
		apply_inputs(actor)

	func _try_claim_assembler_slot(actor: Node3D, game: Node) -> bool:
		var my_id: int = actor.get_instance_id()
		if game.has_meta(_META_ASSEMBLER_ID):
			var holder_id: int = int(game.get_meta(_META_ASSEMBLER_ID))
			if holder_id == my_id:
				return true
			var holder = instance_from_id(holder_id)
			if holder != null and is_instance_valid(holder) and holder is Node and (holder as Node).is_inside_tree():
				var holder_alive: bool = (not ("active" in holder) or bool(holder.get("active"))) and (not ("finished" in holder) or not bool(holder.get("finished")))
				if holder_alive:
					return false
		game.set_meta(_META_ASSEMBLER_ID, my_id)
		return true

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

	func _find_item(actor: Node3D, game: Node, needed_var: int, prefer_wrong: bool):
		var items_pool = game.get("items")
		var pool: Array = []
		if items_pool is Array:
			pool = items_pool
		elif game.get("items_node_parent") is Node:
			pool = (game.get("items_node_parent") as Node).get_children()
		var pos := actor.global_position
		var best_match = null
		var best_match_d2 := INF
		var best_wrong = null
		var best_wrong_d2 := INF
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
			var d2 := pos.distance_squared_to((it as Node3D).global_position)
			if needed_var == 0 or v == needed_var:
				if d2 < best_match_d2:
					best_match_d2 = d2
					best_match = it
			else:
				if d2 < best_wrong_d2:
					best_wrong_d2 = d2
					best_wrong = it
		if prefer_wrong and best_wrong != null:
			return best_wrong
		return best_match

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
			if _are_teammates(actor, p):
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

		_elapsed += delta
		_interact_cd = maxf(0.0, _interact_cd - delta)
		_shoot_cd = maxf(0.0, _shoot_cd - delta)
		_post_shot_hold = maxf(0.0, _post_shot_hold - delta)

		# 超过 20 秒前，所有人都只随机游走
		if _elapsed < _start_assemble_delay:
			_tick_wander(actor, delta)
			return

		# 整场最多只有 1 名人机可以认领组装资格，其余人机整场只随机游走
		if not _try_claim_assembler_slot(actor, game):
			var stray_held: int = int(actor.get("held_item_variation")) if "held_item_variation" in actor else 0
			if stray_held != 0 and actor.has_method("try_drop_item"):
				actor.try_drop_item()
			_tick_wander(actor, delta)
			return

		var pos := actor.global_position

		# Phase A: 已装好枪 -> 慢速漫步 + 至少间隔 5 秒才开一枪，且每 4 枪最多 1 枪瞄准
		if "has_gun" in actor and bool(actor.get("has_gun")):
			if not _gun_cd_initialized:
				_gun_cd_initialized = true
				_shoot_cd = randf_range(_MIN_SHOOT_INTERVAL, _MAX_SHOOT_INTERVAL)
			if _post_shot_hold > 0.0:
				_desired_move = Vector3.ZERO
				_apply_watchdog(actor, Vector3.ZERO, delta, true)
				apply_inputs(actor)
				return
			var target = _nearest_alive_rival(actor, game)
			if target != null:
				var to_t := _xz((target as Node3D).global_position - pos)
				var dist := to_t.length()
				if _shoot_cd <= 0.0 and dist <= 14.0 and dist > 0.1:
					if _shot_cycle_idx == 0:
						_accurate_slot = randi_range(0, 3)
					var is_accurate: bool = (_shot_cycle_idx == _accurate_slot)
					_shot_cycle_idx = (_shot_cycle_idx + 1) % 4
					var aim_dir := to_t
					if is_accurate:
						aim_dir = to_t.rotated(Vector3.UP, randf_range(-0.06, 0.06))
					else:
						var miss_sign: float = -1.0 if randf() < 0.5 else 1.0
						aim_dir = to_t.rotated(Vector3.UP, deg_to_rad(randf_range(30.0, 58.0)) * miss_sign)
					_face_dir(actor, aim_dir)
					if is_accurate and dist <= 8.5 and is_instance_valid(target) and target != actor and not _are_teammates(actor, target):
						var target_active: bool = (not ("active" in target) or bool(target.get("active")))
						var target_finished: bool = ("finished" in target and bool(target.get("finished")))
						var has_los: bool = true
						var world := actor.get_world_3d()
						if world != null and world.direct_space_state != null:
							var q := PhysicsRayQueryParameters3D.create(pos + Vector3.UP, (target as Node3D).global_position + Vector3.UP)
							var excl: Array[RID] = []
							if actor is CollisionObject3D:
								excl.append((actor as CollisionObject3D).get_rid())
							if target is CollisionObject3D:
								excl.append((target as CollisionObject3D).get_rid())
							q.exclude = excl
							q.collide_with_areas = false
							q.collide_with_bodies = true
							var hit := world.direct_space_state.intersect_ray(q)
							if not hit.is_empty():
								var col = hit.get("collider", null)
								has_los = (col == target or (col is Node and (target as Node).is_ancestor_of(col as Node)))
						if target_active and not target_finished and has_los:
							var my_pres = actor.get("player_presence") if "player_presence" in actor else null
							var my_id: int = int(my_pres.get("network_id")) if my_pres != null and is_instance_valid(my_pres) else -1
							if my_id > 0 and target.has_method("kill_rpc"):
								target.kill_rpc.rpc(my_id)
					if actor.has_method("gun_shot_rpc"):
						actor.gun_shot_rpc.rpc()
					_shoot_cd = randf_range(_MIN_SHOOT_INTERVAL, _MAX_SHOOT_INTERVAL)
					_post_shot_hold = 0.25
					_desired_move = Vector3.ZERO
					apply_inputs(actor)
					return
				# 冷却期间保持中等距离缓慢游走，不贴脸紧逼
				if dist > 9.5:
					var wd_ch := _apply_watchdog(actor, _safe_dir(to_t), delta, false)
					_desired_move = wd_ch["dir"]
					if _desired_move.length_squared() > 0.001:
						_face_dir(actor, _desired_move)
					apply_inputs(actor)
				else:
					_tick_wander(actor, delta)
			else:
				_tick_wander(actor, delta)
			return

		# 逐件组装节奏停顿（拿错发现后或装完一个零件后的短暂停顿）
		if _step_pause_timer > 0.0:
			_step_pause_timer -= delta
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		if _workstation == null or not is_instance_valid(_workstation):
			_workstation = _find_own_workstation(actor, game)
		if _workstation == null:
			_tick_wander(actor, delta)
			return

		var raw_in_range = actor.get("interacts_in_range") if "interacts_in_range" in actor else null
		var in_range: Array = raw_in_range if raw_in_range is Array else []
		var held_var: int = int(actor.get("held_item_variation")) if "held_item_variation" in actor else 0
		var raw_seq = _workstation.get("item_sequence") if "item_sequence" in _workstation else null
		var seq: Array = raw_seq if raw_seq is Array else []
		var seq_idx: int = int(_workstation.get("current_item_sequence_index")) if "current_item_sequence_index" in _workstation else 0
		var needed_var: int = int(seq[seq_idx]) if seq_idx >= 0 and seq_idx < seq.size() else 0

		# Phase B: 工作台已组装出成品枪 -> 前往拾取
		if "has_gun" in _workstation and bool(_workstation.get("has_gun")):
			if held_var != 0 and actor.has_method("try_drop_item"):
				actor.try_drop_item()
			if in_range.has(_workstation) and _interact_cd <= 0.0:
				if actor.has_method("set_has_gun_rpc") and _workstation.has_method("set_has_gun_rpc"):
					actor.set_has_gun_rpc.rpc(true)
					_workstation.set_has_gun_rpc.rpc(false)
					_gun_cd_initialized = true
					_shoot_cd = randf_range(_MIN_SHOOT_INTERVAL, _MAX_SHOOT_INTERVAL)
					_interact_cd = 0.5
					return
			var to_ws := _safe_dir((_workstation as Node3D).global_position - pos)
			var wd_ws := _apply_watchdog(actor, to_ws, delta, false)
			_desired_move = wd_ws["dir"]
			if _desired_move.length_squared() > 0.001:
				_face_dir(actor, _desired_move)
			apply_inputs(actor)
			return

		# Phase C: 手持零件 -> 送到工作台；若发现拿错了则丢弃并重新拿正确的
		if held_var != 0:
			if needed_var != 0 and held_var != needed_var:
				_wrong_realize_timer -= delta
				var at_ws: bool = in_range.has(_workstation)
				if at_ws or _wrong_realize_timer <= 0.0:
					if at_ws and _workstation.has_method("wrong_item_tried"):
						_workstation.wrong_item_tried()
					var dropped_ref = actor.get("held_item_reference") if "held_item_reference" in actor else null
					if actor.has_method("try_drop_item"):
						actor.try_drop_item()
					if watchdog != null and dropped_ref != null and is_instance_valid(dropped_ref):
						watchdog.blacklist((dropped_ref as Node).get_instance_id(), 5.0)
					_want_wrong_item = false
					_target_item = null
					_step_pause_timer = randf_range(0.8, 1.5)
					_interact_cd = 0.5
					return
				var to_ws_wrong := _safe_dir((_workstation as Node3D).global_position - pos)
				var wd_w := _apply_watchdog(actor, to_ws_wrong, delta, false)
				_desired_move = wd_w["dir"]
				if _desired_move.length_squared() > 0.001:
					_face_dir(actor, _desired_move)
				apply_inputs(actor)
				return

			if in_range.has(_workstation) and _interact_cd <= 0.0 and bool(_workstation.get("can_interact")):
				if held_var == needed_var:
					if actor.has_method("play_insert_item_into_workbench_sound"):
						actor.play_insert_item_into_workbench_sound()
					if actor.has_method("set_item_variation_rpc"):
						actor.set_item_variation_rpc.rpc(0)
					if _workstation.has_method("increment_item_sequence"):
						_workstation.increment_item_sequence()
					_step_pause_timer = randf_range(1.1, 2.1)
					_interact_cd = 0.6
					return
			var to_ws2 := _safe_dir((_workstation as Node3D).global_position - pos)
			var wd_del := _apply_watchdog(actor, to_ws2, delta, false)
			_desired_move = wd_del["dir"]
			if _desired_move.length_squared() > 0.001:
				_face_dir(actor, _desired_move)
			apply_inputs(actor)
			return

		# Phase D: 空手 -> 决定本步是否会拿错一次，然后寻找并拾取零件
		if _rolled_seq_idx != seq_idx:
			_rolled_seq_idx = seq_idx
			_want_wrong_item = (needed_var != 0 and randf() < _WRONG_PART_CHANCE)
			_target_item = null

		if _interact_cd <= 0.0:
			for it in in_range:
				if it == null or not is_instance_valid(it) or not ("variation" in it):
					continue
				if watchdog != null and watchdog.is_blacklisted(it.get_instance_id()):
					continue
				var iv: int = int(it.get("variation"))
				if iv <= 0:
					continue
				var should_pick: bool = false
				if _want_wrong_item:
					should_pick = (it == _target_item or iv != needed_var)
				else:
					should_pick = (needed_var == 0 or iv == needed_var)
				if should_pick:
					actor.set("held_item_reference", it)
					if actor.has_method("set_item_variation_rpc"):
						actor.set_item_variation_rpc.rpc(iv)
					if it.has_method("set_variation_rpc"):
						it.set_variation_rpc.rpc(0, false)
					if it.has_method("teleport_rpc"):
						it.teleport_rpc.rpc(Vector3.DOWN * 999.0, Vector3.ZERO)
					if iv != needed_var and needed_var != 0:
						_wrong_realize_timer = randf_range(1.4, 2.5)
						_want_wrong_item = false
					_interact_cd = 0.5
					_target_item = null
					return

		var need_retarget: bool = (_target_item == null or not is_instance_valid(_target_item) or (_target_item as Node3D).global_position.y < -50.0)
		if not need_retarget:
			var tv: int = int(_target_item.get("variation")) if "variation" in _target_item else 0
			if tv <= 0:
				need_retarget = true
			elif not _want_wrong_item and needed_var != 0 and tv != needed_var:
				need_retarget = true
			elif _want_wrong_item and needed_var != 0 and tv == needed_var:
				need_retarget = true
		if need_retarget:
			_target_item = _find_item(actor, game, needed_var, _want_wrong_item)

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
		if _desired_move.length_squared() > 0.001:
			_face_dir(actor, _desired_move)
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
		var now_ms: int = Time.get_ticks_msec()
		var cached = game.get_meta(&"_mpgm_cached_crates", null) if game.has_meta(&"_mpgm_cached_crates") else null
		var cached_at: int = int(game.get_meta(&"_mpgm_cached_crates_ms", 0)) if game.has_meta(&"_mpgm_cached_crates_ms") else 0
		if cached is Array and now_ms - cached_at < 1500:
			crates = cached as Array
		else:
			var cm = game.get("crate_manager")
			if cm is Node and is_instance_valid(cm):
				_find_crates(cm, crates)
			if crates.is_empty():
				_find_crates(game, crates)
			game.set_meta(&"_mpgm_cached_crates", crates)
			game.set_meta(&"_mpgm_cached_crates_ms", now_ms)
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
						if "active" in c and not bool(c.get("active")):
							continue
						if "in_delivery_area" in c and bool(c.get("in_delivery_area")):
							var cpos_f := (c as Node3D).global_position
							if own_da is Node3D and is_instance_valid(own_da) and _xz(cpos_f - (own_da as Node3D).global_position).length() < 8.5:
								continue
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
			if _are_teammates(actor, p):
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
					if wall_hit and urgent:
						var open_dir := _xz(Vector3.ZERO - pos)
						if open_dir.length_squared() < 0.01:
							open_dir = Vector3(1.0, 0.0, 0.0)
						_face_dir(actor, open_dir)
						actor.force_update_transform()
						if wr is RayCast3D and is_instance_valid(wr):
							(wr as RayCast3D).force_raycast_update()
						wall_hit = false
					if (not wall_hit or urgent) and actor.has_method("throw_spine_breaker_rpc"):
						actor.throw_spine_breaker_rpc.rpc()
						_throw_cd = 0.65
		else:
			# Flee nearest threatening (active, unattached, grounded) device or attached player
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
				if "mpgm_retired" in d and bool(d.get("mpgm_retired")):
					continue
				if "is_attached" in d and bool(d.get("is_attached")):
					continue
				if (d as Node3D).global_position.y < -10.0:
					continue
				var away := _xz(pos - (d as Node3D).global_position)
				var dist := away.length()
				if dist < awareness:
					steer += (away.normalized() if dist > 0.05 else Vector3(1.0, 0.0, 0.0)) * (awareness - dist + 1.0)
			var players_dict = game.get("active_players")
			if players_dict is Dictionary:
				for p in (players_dict as Dictionary).values():
					if not (p is Node3D) or not is_instance_valid(p) or p == actor:
						continue
					if "active" in p and not bool(p.get("active")):
						continue
					if not ("has_spine_breaker" in p and bool(p.get("has_spine_breaker"))):
						continue
					var away_p := _xz(pos - (p as Node3D).global_position)
					var dist_p := away_p.length()
					if dist_p < awareness:
						steer += (away_p.normalized() if dist_p > 0.05 else Vector3(1.0, 0.0, 0.0)) * (awareness - dist_p + 1.5)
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
