extends RefCounted

## Parkour, Dodge & Survival Bot Brains (7 official minigames):
## 1. ExplodingCollarRace (地雷阵)
## 2. EscalatorPit (逆向行进)
## 3. DiscoDodge (立足之本)
## 4. DvdRoomba (致命反弹)
## 5. TrainRace (隧道险境)
## 6. JunkPlatform (残骸平台)
## 7. ScavengerChairs (拾荒避难所 / 抢椅子)


class BaseSpatialBrain:
	var profile: Dictionary = {}
	var watchdog = null
	var _desired_move: Vector3 = Vector3.ZERO
	var _think_cd: float = 0.0
	var _shove_cd: float = 0.0
	var _react_cd: float = 0.0
	var _bot_num: int = 1
	var _next_shove_prox_ms: int = 0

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

	func _nearest_rival(actor: Node3D, game: Node, max_dist: float = 999.0):
		var players_raw = game.get("active_players") if game != null else null
		var pool: Array = []
		if players_raw is Dictionary:
			pool = (players_raw as Dictionary).values()
		elif players_raw is Array:
			pool = players_raw as Array
		else:
			return null
		var pos := actor.global_position
		var best = null
		var best_d2 := max_dist * max_dist
		for p in pool:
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

	func _refresh_shove_proximity(actor: Node, game: Node) -> void:
		var now_ms: int = Time.get_ticks_msec()
		if now_ms < _next_shove_prox_ms:
			return
		_next_shove_prox_ms = now_ms + 100
		if not ("players_in_shove_proximity" in actor) or not ("shove_area" in actor):
			return
		var area = actor.get("shove_area")
		if area == null or not is_instance_valid(area) or not area.has_method("get_overlapping_bodies"):
			return
		var raw_prox = actor.get("players_in_shove_proximity")
		if not (raw_prox is Array):
			return
		var prox: Array = raw_prox as Array
		prox.clear()
		var players_raw = game.get("active_players") if game != null else null
		var active_map: Dictionary = players_raw as Dictionary if players_raw is Dictionary else {}
		var active_arr: Array = players_raw as Array if players_raw is Array else []
		for body in area.get_overlapping_bodies():
			if body is CharacterBody3D and body != actor and (not ("active" in body) or bool(body.get("active"))):
				if _are_teammates(actor, body):
					continue
				var pres = body.get("player_presence") if "player_presence" in body else null
				var body_ok: bool = false
				if not active_map.is_empty():
					if pres != null and is_instance_valid(pres) and "network_id" in pres:
						body_ok = active_map.has(int(pres.get("network_id")))
					else:
						body_ok = active_map.values().has(body)
				elif not active_arr.is_empty():
					body_ok = active_arr.has(body)
				if body_ok:
					prox.append(body)

	func _try_shove(actor: Node3D, rival: Node3D, delta: float) -> bool:
		_shove_cd -= delta
		if _shove_cd > 0.0 or rival == null or not is_instance_valid(rival):
			return false
		if not ("players_in_shove_proximity" in actor) or not actor.has_method("shove"):
			return false
		var raw_prox = actor.get("players_in_shove_proximity")
		if not (raw_prox is Array):
			return false
		var prox: Array = raw_prox as Array
		if not prox.has(rival):
			return false
		if randf() > float(profile.get("shove_prob", 0.35)):
			_shove_cd = 0.45
			return false
		_face_dir(actor, rival.global_position - actor.global_position)
		actor.call("shove")
		_shove_cd = maxf(0.55, float(profile.get("action_interval", 0.32)) * 2.4)
		return true

	func _apply_watchdog(actor: Node3D, desired: Vector3, delta: float, blocked: bool) -> Vector3:
		if watchdog == null:
			return desired
		var wd: Dictionary = watchdog.tick_spatial(actor.global_position, desired, delta, blocked)
		if bool(wd.get("active", false)):
			var esc: Vector3 = wd.get("move_dir", Vector3.ZERO)
			if esc.length_squared() > 0.001:
				return esc
		return desired

	func apply_inputs(actor: Node) -> void:
		if is_instance_valid(actor) and "movement_input" in actor:
			actor.set("movement_input", _desired_move)


class ExplodingCollarBrain extends BaseSpatialBrain:
	const MODE_SWEEP := 0   # 扫雷后再走：短停探测周围警报再绕行推进
	const MODE_FOLLOW := 1  # 跟着真人走：沿前方真人走过的安全路线跟进
	const MODE_BLIND := 2   # 瞎走：凭感觉乱冲，容易踩雷

	var _finish_pos: Vector3 = Vector3.ZERO
	var _has_finish: bool = false
	var _mode: int = MODE_SWEEP
	var _mode_timer: float = 0.0
	var _sweep_pause_t: float = 0.0
	var _sweep_walk_dist: float = 0.0
	var _sweep_wiggle_dir: float = 1.0
	var _last_pos: Vector3 = Vector3.ZERO
	var _has_last_pos: bool = false
	var _blind_bias: float = 0.0
	var _blind_bias_t: float = 0.0
	var _known_mines: Array[Dictionary] = [] # [{pos: Vector3, ttl: float}]
	var _probed_mines: Dictionary = {}       # mine_instance_id -> bool (rolled once per probe pause!)
	var _ping_rolled: Dictionary = {}        # mine_instance_id -> float (cooldown for blind-mode reaction roll)
	var _leader_id: int = -1
	var _leader_trail: Array[Vector3] = []
	var _mine_scan_cd: float = 0.0

	func _is_bot_peer_id(pid: int) -> bool:
		if Engine.has_meta(&"mpgm_bots"):
			var bm = Engine.get_meta(&"mpgm_bots")
			if bm is Dictionary and (bm as Dictionary).get("bots") is Dictionary:
				return ((bm as Dictionary).get("bots") as Dictionary).has(pid)
		return pid >= 2147480000

	func _pick_mode(has_leader_ahead: bool) -> int:
		var skill: float = float(profile.get("skill", 0.5))
		# Difficulty-tiered human-like strategy weights:
		# Easy (~0.20):      ~55% blind, ~30% follow human, ~15% sweep
		# Normal (~0.50):    ~25% blind, ~35% follow human, ~40% sweep
		# Hard (~0.80):      ~8%  blind, ~32% follow human, ~60% sweep
		# Nightmare (~0.96): ~2%  blind, ~23% follow human, ~75% sweep
		var blind_p: float = clampf(lerpf(0.68, 0.0, skill * 1.05), 0.02, 0.68)
		var follow_p: float = clampf(lerpf(0.32, 0.23, skill), 0.18, 0.36) if has_leader_ahead else 0.0
		var r: float = randf()
		if r < blind_p:
			return MODE_BLIND
		if r < blind_p + follow_p:
			return MODE_FOLLOW
		return MODE_SWEEP

	func _find_human_leader(actor: Node3D, game: Node, fwd: Vector3) -> Node3D:
		var players_raw = game.get("active_players")
		var pool: Array = []
		if players_raw is Dictionary:
			pool = (players_raw as Dictionary).values()
		elif players_raw is Array:
			pool = players_raw as Array
		else:
			return null
		var pos := actor.global_position
		var best_human: Node3D = null
		var best_human_score: float = INF
		var best_any: Node3D = null
		var best_any_score: float = INF
		for other in pool:
			if other == actor or not (other is Node3D) or not is_instance_valid(other):
				continue
			if "active" in other and not bool(other.get("active")):
				continue
			var pres = other.get("player_presence") if "player_presence" in other else null
			var pid: int = int(pres.get("network_id")) if (pres != null and is_instance_valid(pres) and "network_id" in pres) else 0
			var opos := (other as Node3D).global_position
			var rel := _xz(opos - pos)
			var ahead: float = rel.dot(fwd)
			if ahead < 0.8 or ahead > 15.0:
				continue
			var lateral: float = absf(rel.cross(fwd).y)
			var sc: float = ahead + lateral * 1.25
			if not _is_bot_peer_id(pid):
				if sc < best_human_score:
					best_human_score = sc
					best_human = other as Node3D
			elif sc < best_any_score:
				best_any_score = sc
				best_any = other as Node3D
		return best_human if best_human != null else best_any

	func _update_leader_trail(leader: Node3D) -> void:
		if leader == null or not is_instance_valid(leader):
			_leader_id = -1
			_leader_trail.clear()
			return
		var lid: int = leader.get_instance_id()
		if lid != _leader_id:
			_leader_id = lid
			_leader_trail.clear()
			_leader_trail.append(leader.global_position)
			return
		var lpos: Vector3 = leader.global_position
		if _leader_trail.is_empty() or _xz(_leader_trail[-1] - lpos).length_squared() >= 0.36:
			_leader_trail.append(lpos)
			if _leader_trail.size() > 16:
				_leader_trail.remove_at(0)

	func _remember_mine(mpos: Vector3) -> void:
		for entry in _known_mines:
			if (entry["pos"] as Vector3).distance_squared_to(mpos) < 0.36:
				entry["ttl"] = 10.0
				return
		_known_mines.append({"pos": mpos, "ttl": 10.0})

	func _decay_known_mines(delta: float) -> void:
		for i in range(_known_mines.size() - 1, -1, -1):
			var ttl: float = float(_known_mines[i]["ttl"]) - delta
			if ttl <= 0.0:
				_known_mines.remove_at(i)
			else:
				_known_mines[i]["ttl"] = ttl
		var expired_ping: Array = []
		for k in _ping_rolled.keys():
			var rem: float = float(_ping_rolled[k]) - delta
			if rem <= 0.0:
				expired_ping.append(k)
			else:
				_ping_rolled[k] = rem
		for ek in expired_ping:
			_ping_rolled.erase(ek)

	func _start_sonar(actor: Node) -> void:
		if "using_sonar" in actor and bool(actor.get("using_sonar")):
			return
		if "using_sonar" in actor:
			actor.set("using_sonar", true)
		if "sonar_progress" in actor:
			actor.set("sonar_progress", 0.0)
		if "sonar_fade_started" in actor:
			actor.set("sonar_fade_started", false)
		if "sonar_mesh" in actor:
			var sm = actor.get("sonar_mesh")
			if sm != null and is_instance_valid(sm):
				sm.set("scale", Vector3.ONE * 0.01)
				sm.set("visible", true)
		if actor.has_signal("sonar_started"):
			actor.emit_signal("sonar_started")
		if actor.has_method("raise_radio_rpc"):
			actor.raise_radio_rpc.rpc()

	func _stop_sonar(actor: Node) -> void:
		if "using_sonar" in actor and bool(actor.get("using_sonar")):
			if actor.has_method("stop_sonar"):
				actor.call("stop_sonar")
			else:
				actor.set("using_sonar", false)
				if "sonar_mesh" in actor:
					var sm = actor.get("sonar_mesh")
					if sm != null and is_instance_valid(sm):
						sm.set("visible", false)
				if actor.has_method("lower_radio_rpc"):
					actor.lower_radio_rpc.rpc()

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var dead: bool = ("is_dead" in actor and bool(actor.get("is_dead"))) or ("dead" in actor and bool(actor.get("dead")))
		var fin: bool = ("is_finished" in actor and bool(actor.get("is_finished"))) or ("finished" in actor and bool(actor.get("finished")))
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		var allowed_ok: bool = not ("movement_allowed" in actor) or bool(actor.get("movement_allowed"))
		if dead or fin or not active_ok or not allowed_ok:
			_stop_sonar(actor)
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		# Drive sonar noise fade-in once expanding sonar passes threshold (mirroring vanilla _process).
		if "using_sonar" in actor and bool(actor.get("using_sonar")):
			var sprog: float = float(actor.get("sonar_progress")) if "sonar_progress" in actor else 0.0
			var fstarted: bool = "sonar_fade_started" in actor and bool(actor.get("sonar_fade_started"))
			if sprog > 0.1 and not fstarted:
				if "sonar_fade_started" in actor:
					actor.set("sonar_fade_started", true)
				if actor.has_method("fade_in_noise_sound_rpc"):
					actor.fade_in_noise_sound_rpc.rpc()

		var pos := actor.global_position
		if not _has_finish:
			var fa = game.get("finish_area")
			if fa is Node3D and is_instance_valid(fa):
				_finish_pos = (fa as Node3D).global_position
				_has_finish = true
			else:
				_finish_pos = pos + Vector3(0.0, 0.0, 80.0)
				_has_finish = true

		if _has_last_pos:
			_sweep_walk_dist += _xz(pos - _last_pos).length()
		_last_pos = pos
		_has_last_pos = true

		_decay_known_mines(delta)

		var fwd := _safe_dir(_finish_pos - pos)
		if fwd == Vector3.ZERO:
			fwd = Vector3(0.0, 0.0, 1.0)
		var right := Vector3(-fwd.z, 0.0, fwd.x)
		var skill: float = float(profile.get("skill", 0.5))

		var leader: Node3D = _find_human_leader(actor, game, fwd)
		_update_leader_trail(leader)

		_mode_timer -= delta
		if _mode_timer <= 0.0:
			_mode = _pick_mode(leader != null)
			_mode_timer = randf_range(3.5, 6.8)
			_sweep_walk_dist = 0.0
			_sweep_pause_t = 0.0
			_stop_sonar(actor)
			_probed_mines.clear()
		elif _mode == MODE_FOLLOW and leader == null:
			_mode = MODE_SWEEP if skill >= 0.45 else MODE_BLIND
			_mode_timer = randf_range(2.5, 4.5)

		# Harvester urgency: if harvester is close behind, never pause to sweep
		var harvester_urgent := false
		var harv = game.get("harvester")
		if harv is Node3D and is_instance_valid(harv):
			var hd := _xz(pos - (harv as Node3D).global_position).length()
			if hd < 8.5:
				harvester_urgent = true
				_sweep_pause_t = 0.0
				_stop_sonar(actor)

		# Scan mines realistically (no 60Hz wallhack):
		# - Actively pinging/triggered mines can be heard & remembered (blind bots often ignore them).
		# - During a MODE_SWEEP probe pause, each nearby mine is rolled ONCE per pause (not every frame!),
		#   simulating a human pausing to listen for the collar beep before stepping around it.
		_mine_scan_cd -= delta
		var mines_parent = game.get("mines_node_parent")
		var active_avoid_r: float = lerpf(2.0, 4.2, skill)
		var probe_sense_r: float = lerpf(2.0, 3.6, skill) if (_mode == MODE_SWEEP and _sweep_pause_t > 0.0) else 0.0
		var probe_detect_p: float = clampf(lerpf(0.36, 0.92, skill), 0.30, 0.94)
		if _mine_scan_cd <= 0.0 and mines_parent is Node and is_instance_valid(mines_parent):
			_mine_scan_cd = 0.10
			for m in (mines_parent as Node).get_children():
				if not (m is Node3D) or not is_instance_valid(m):
					continue
				var mpos := (m as Node3D).global_position
				var d := _xz(pos - mpos).length()
				if d > maxf(active_avoid_r, probe_sense_r):
					continue
				var mid: int = m.get_instance_id()
				var pinging: bool = ("pinging" in m and bool(m.get("pinging"))) or ("in_explosion_area" in m and bool(m.get("in_explosion_area")))
				if pinging:
					if _mode != MODE_BLIND:
						if not _ping_rolled.has(mid):
							_ping_rolled[mid] = 1.6
							if randf() < lerpf(0.55, 0.96, skill):
								_remember_mine(mpos)
					else:
						if not _ping_rolled.has(mid):
							_ping_rolled[mid] = 2.0
							if randf() < lerpf(0.08, 0.32, skill):
								_remember_mine(mpos)
				elif probe_sense_r > 0.0 and d <= probe_sense_r:
					if not _probed_mines.has(mid):
						_probed_mines[mid] = true
						if randf() < probe_detect_p:
							_remember_mine(mpos)

		# MODE_SWEEP: walk a cautious stride, pause to trigger real sonar radar sweep, then resume
		if _mode == MODE_SWEEP and not harvester_urgent:
			if _sweep_pause_t > 0.0:
				_sweep_pause_t -= delta
				_start_sonar(actor)
				_face_dir(actor, fwd + right * (_sweep_wiggle_dir * 0.45))
				_desired_move = Vector3.ZERO
				apply_inputs(actor)
				if _sweep_pause_t <= 0.0:
					_stop_sonar(actor)
				return
			_stop_sonar(actor)
			var stride_limit: float = lerpf(2.6, 1.65, skill)
			if _sweep_walk_dist >= stride_limit:
				_sweep_walk_dist = 0.0
				_probed_mines.clear()
				_sweep_wiggle_dir = -_sweep_wiggle_dir if randf() < 0.7 else _sweep_wiggle_dir
				_sweep_pause_t = randf_range(0.95, 1.75) * lerpf(1.15, 0.85, skill)
				_start_sonar(actor)
				_desired_move = Vector3.ZERO
				apply_inputs(actor)
				return
		else:
			_stop_sonar(actor)

		var steer := fwd * 1.35

		if _mode == MODE_FOLLOW and leader != null:
			# Follow the human's actual recorded breadcrumb trail so bots step where the human stepped
			while _leader_trail.size() > 1 and _xz(_leader_trail[0] - pos).length() < 0.95:
				_leader_trail.remove_at(0)
			var target_pt: Vector3 = _leader_trail[0] if not _leader_trail.is_empty() else (leader.global_position - fwd * 1.6)
			var to_trail := _xz(target_pt - pos)
			var dist_leader := _xz(leader.global_position - pos).length()
			if dist_leader < 1.35:
				steer = fwd * 0.65
			elif to_trail.length() > 0.35:
				steer = _safe_dir(to_trail) * 1.55
			else:
				steer = fwd * 0.95
		elif _mode == MODE_BLIND:
			_blind_bias_t -= delta
			if _blind_bias_t <= 0.0:
				_blind_bias = randf_range(-0.85, 0.85)
				_blind_bias_t = randf_range(0.6, 1.6)
			steer = (fwd * 1.35 + right * _blind_bias)

		# Avoid only KNOWN (pinged / swept) mines — never unrevealed mines!
		var avoid_scale: float = 0.25 if _mode == MODE_BLIND else lerpf(1.3, 3.0, skill)
		for entry in _known_mines:
			var mpos: Vector3 = entry["pos"] as Vector3
			var diff := _xz(pos - mpos)
			var d := diff.length()
			if d > active_avoid_r:
				continue
			if d < 0.05:
				steer += right * (1.0 if (_bot_num % 2 == 0) else -1.0) * avoid_scale
			else:
				steer += (diff / d) * (avoid_scale * (1.0 - d / active_avoid_r))

		if harvester_urgent:
			steer += fwd * 1.4

		# Soft player separation to reduce clump-stalling
		var players_raw = game.get("active_players")
		var sep_pool: Array = []
		if players_raw is Dictionary:
			sep_pool = (players_raw as Dictionary).values()
		elif players_raw is Array:
			sep_pool = players_raw as Array
		for other in sep_pool:
			if other == actor or not (other is Node3D) or not is_instance_valid(other):
				continue
			var sep := _xz(pos - (other as Node3D).global_position)
			var sd := sep.length()
			if sd > 0.01 and sd < 1.05:
				steer += (sep / sd) * 0.6

		var move_dir := _safe_dir(steer)
		move_dir = _apply_watchdog(actor, move_dir, delta, false)
		_desired_move = move_dir
		apply_inputs(actor)


class EscalatorPitBrain extends BaseSpatialBrain:
	var _beat_cd: float = 0.0
	var _pulse_speed: float = 0.0
	var _stumble_cd: float = 0.0

	func tick(actor: Node, _game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor):
			return
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		if not active_ok:
			return
		var gi = actor.get("game_instance")
		if gi == null or not is_instance_valid(gi):
			return
		var active_p = gi.get("active_players")
		if active_p is Dictionary and (active_p as Dictionary).size() <= 1:
			return
		elif active_p is Array and (active_p as Array).size() <= 1:
			return

		var esc_speed: float = float(actor.get("escalator_speed")) if "escalator_speed" in actor else 0.5
		var max_spd: float = float(actor.get("maximum_speed")) if "maximum_speed" in actor else 3.0
		var ratio_scale: float = float(actor.get("progress_ratio_increase_scale")) if "progress_ratio_increase_scale" in actor else 0.1
		var pf = actor.get("path_follow_3d")
		var cur_ratio: float = float(pf.get("progress_ratio")) if pf != null and is_instance_valid(pf) else 0.5

		_beat_cd -= delta
		_stumble_cd -= delta
		if _beat_cd <= 0.0:
			var interval: float = float(profile.get("action_interval", 0.32))
			var jitter: float = float(profile.get("rhythm_jitter", 0.18))
			_beat_cd = maxf(0.08, interval * randf_range(1.0 - jitter, 1.0 + jitter))

			var skill: float = float(profile.get("skill", 0.5))
			var target_adv: float = lerpf(-0.08, 0.65, skill)
			if cur_ratio < 0.25:
				target_adv += 0.45 # Recovery burst near bottom pit
			elif cur_ratio > 0.85:
				target_adv *= 0.65

			if randf() < float(profile.get("mistake_rate", 0.12)):
				_stumble_cd = 0.35
			if _stumble_cd > 0.0:
				_pulse_speed = maxf(0.1, esc_speed * 0.72)
			else:
				_pulse_speed = clampf(esc_speed + target_adv, 0.2, max_spd)

		if watchdog != null and watchdog.tick_stationary(snappedf(cur_ratio, 0.01), delta, true):
			_pulse_speed = clampf(esc_speed + 0.75, 0.5, max_spd)

		var cur_spd: float = float(actor.get("speed")) if "speed" in actor else 0.0
		var next_spd: float = move_toward(cur_spd, _pulse_speed, delta * 4.5)
		actor.set("speed", next_spd)
		if pf != null and is_instance_valid(pf):
			var advance: float = (next_spd - esc_speed) * ratio_scale * delta
			pf.set("progress_ratio", clampf(cur_ratio + advance, 0.0, 1.0))
		var anim_tree = actor.get("character_animation_tree")
		if anim_tree != null and is_instance_valid(anim_tree):
			anim_tree.set("parameters/run_blend/blend_amount", minf(1.5, next_spd + esc_speed))


class DiscoDodgeBrain extends BaseSpatialBrain:
	var _waypoint: Vector3 = Vector3.ZERO
	var _last_symbol: int = -2
	var _known_symbol: int = -1
	var _symbol_react_cd: float = 0.0

	func _cell(arena: Node, pos: Vector3) -> Vector2i:
		if not ("tile_size" in arena) or not ("tile_rows" in arena) or not ("tile_columns" in arena):
			return Vector2i.ZERO
		var ts: float = maxf(0.01, float(arena.get("tile_size")))
		var rows: float = float(arena.get("tile_rows"))
		var cols: float = float(arena.get("tile_columns"))
		return Vector2i(floori(pos.x / ts + cols * 0.5), floori(pos.z / ts + rows * 0.5))

	func _tile_at(arena: Node, idx: Vector2i):
		var raw = arena.get("tiles")
		if not (raw is Array):
			return null
		var tiles: Array = raw as Array
		if idx.y < 0 or idx.y >= tiles.size():
			return null
		var row_raw = tiles[idx.y]
		if not (row_raw is Array):
			return null
		var row: Array = row_raw as Array
		if idx.x < 0 or idx.x >= row.size():
			return null
		return row[idx.x]

	func _solid(tile) -> bool:
		if tile == null or not is_instance_valid(tile):
			return false
		var col = tile.get("collision_shape")
		var col_disabled: bool = col != null and is_instance_valid(col) and bool(col.get("disabled"))
		return not bool(tile.get("armed")) and not bool(tile.get("is_tile_removed_from_play")) and not col_disabled

	func _nearest_solid_pos(arena: Node, pos: Vector3, want_symbol: int) -> Vector3:
		var raw = arena.get("tiles")
		if not (raw is Array):
			return pos
		var tiles: Array = raw as Array
		var best_pos := pos
		var best_d2 := INF
		for row in tiles:
			if not (row is Array):
				continue
			for tile in row:
				if not _solid(tile):
					continue
				if want_symbol >= 0 and int(tile.get("symbol_index")) != want_symbol:
					continue
				var d2 := pos.distance_squared_to((tile as Node3D).global_position)
				if d2 < best_d2:
					best_d2 = d2
					best_pos = (tile as Node3D).global_position
		if best_d2 < INF:
			return best_pos
		if want_symbol >= 0:
			return _nearest_solid_pos(arena, pos, -1)
		return pos

	func _decide(actor: Node3D, arena: Node) -> void:
		var pos := actor.global_position
		var start := _cell(arena, pos)
		var current = _tile_at(arena, start)
		_waypoint = pos

		if not _solid(current):
			_waypoint = _nearest_solid_pos(arena, pos, _known_symbol)
			return

		var rival = _nearest_rival(actor, arena)
		var symbol := _known_symbol
		var safe_here: bool = _solid(current) and (symbol < 0 or int(current.get("symbol_index")) == symbol)

		if safe_here and rival != null and _try_shove(actor, rival, 0.0):
			return

		var queue: Array[Vector2i] = [start]
		var first_step: Dictionary = {start: start}
		var best: Vector2i = start
		var best_dist := INF
		var rival_cell: Vector2i = _cell(arena, (rival as Node3D).global_position) if rival != null else start
		var qi := 0
		while qi < queue.size():
			var index: Vector2i = queue[qi]
			qi += 1
			var tile = _tile_at(arena, index)
			if _solid(tile) and (symbol < 0 or int(tile.get("symbol_index")) == symbol):
				var d: float = float(index.distance_squared_to(rival_cell)) if rival != null else 0.0
				if d < best_dist:
					best = index
					best_dist = d
				if not safe_here or d == 0.0:
					break
			for offset in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var next: Vector2i = index + offset
				if first_step.has(next):
					continue
				var adj = _tile_at(arena, next)
				if not _solid(adj):
					continue
				if safe_here and symbol >= 0 and int(adj.get("symbol_index")) != symbol:
					continue
				first_step[next] = next if index == start else first_step[index]
				queue.append(next)

		if safe_here and rival != null and start == rival_cell:
			_waypoint = (rival as Node3D).global_position
		elif best != start or safe_here:
			var next_tile = _tile_at(arena, first_step[best])
			if next_tile is Node3D:
				_waypoint = (next_tile as Node3D).global_position
		else:
			_waypoint = _nearest_solid_pos(arena, pos, symbol)

	func tick(actor: Node3D, arena: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or arena == null:
			return
		if "active" in actor and not bool(actor.get("active")):
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_refresh_shove_proximity(actor, arena)
		_shove_cd -= delta

		# Read live symbol with reaction delay
		var live_sym := -1
		var syms = arena.get("display1_symbols")
		if syms is Array:
			for i in (syms as Array).size():
				var s_node = syms[i]
				if s_node != null and is_instance_valid(s_node) and bool(s_node.get("visible")):
					live_sym = i
					break
		if live_sym != _last_symbol:
			_last_symbol = live_sym
			_symbol_react_cd = float(profile.get("reaction_delay", 0.25))
		if _symbol_react_cd > 0.0:
			_symbol_react_cd -= delta
			if _symbol_react_cd <= 0.0:
				_known_symbol = _last_symbol
		else:
			_known_symbol = _last_symbol

		var shoved_or_shoving: bool = ("shoved" in actor and bool(actor.get("shoved"))) or ("shoving" in actor and bool(actor.get("shoving")))
		if shoved_or_shoving:
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			return

		_think_cd -= delta
		if _think_cd <= 0.0:
			_decide(actor, arena)
			_think_cd = clampf(float(profile.get("action_interval", 0.20)) * 0.5, 0.08, 0.28)

		var dir := _xz(_waypoint - actor.global_position)
		var desired := dir.normalized() if dir.length() > 0.16 else Vector3.ZERO
		var cur_tile = _tile_at(arena, _cell(arena, actor.global_position))
		var standing_safe: bool = desired == Vector3.ZERO and _solid(cur_tile) and (_known_symbol < 0 or int(cur_tile.get("symbol_index")) == _known_symbol)
		desired = _apply_watchdog(actor, desired, delta, standing_safe)
		_desired_move = desired
		apply_inputs(actor)


class DvdRoombaBrain extends BaseSpatialBrain:
	var _hesitate_t: float = 0.0

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		if "active" in actor and not bool(actor.get("active")):
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_refresh_shove_proximity(actor, game)
		_shove_cd -= delta
		var shoved_or_shoving: bool = ("shoved" in actor and bool(actor.get("shoved"))) or ("shoving" in actor and bool(actor.get("shoving")))
		if shoved_or_shoving:
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			return

		var sk: float = float(profile.get("skill", 0.55))
		var mr: float = float(profile.get("mistake_rate", 0.12))
		if _hesitate_t > 0.0:
			_hesitate_t -= delta
		elif mr > 0.03 and randf() < mr * delta * 0.9:
			_hesitate_t = lerpf(0.32, 0.10, sk)

		var pos := actor.global_position
		var lookahead: float = float(profile.get("lookahead_sec", 0.6))
		var awareness: float = float(profile.get("awareness_radius", 10.0))
		var danger_r: float = lerpf(2.9, 4.0, sk)
		var dodge_gain: float = lerpf(1.75, 2.75, sk) * (0.45 if _hesitate_t > 0.0 else 1.0)
		var steer := Vector3.ZERO
		var threat_max := 0.0

		var rp = game.get("roomba_parent_node")
		if rp is Node and is_instance_valid(rp):
			for rb in (rp as Node).get_children():
				if not (rb is Node3D) or not is_instance_valid(rb):
					continue
				if "active" in rb and not bool(rb.get("active")):
					continue
				var rpos := (rb as Node3D).global_position
				var rdir: Vector3 = _safe_dir(rb.get("direction") if "direction" in rb else Vector3.ZERO)
				var rspd: float = float(rb.get("speed")) if "speed" in rb else 6.0
				var to_actor := _xz(pos - rpos)
				var dist := to_actor.length()
				if dist > awareness:
					continue

				# Predict closest approach along roomba velocity ray over lookahead_sec
				var closest_pt := rpos
				if rdir != Vector3.ZERO:
					var seg_len := rspd * lookahead
					var t_proj := clampf(to_actor.dot(rdir), 0.0, seg_len)
					closest_pt = rpos + rdir * t_proj
				var away := _xz(pos - closest_pt)
				var perp_dist := away.length()
				if perp_dist < danger_r or dist < lerpf(2.6, 3.4, sk):
					var w: float = (danger_r - minf(perp_dist, dist)) / danger_r + 0.35
					threat_max = maxf(threat_max, w)
					var escape := _safe_dir(away)
					if escape == Vector3.ZERO and rdir != Vector3.ZERO:
						escape = Vector3(-rdir.z, 0.0, rdir.x)
					elif escape == Vector3.ZERO:
						escape = Vector3(1.0, 0.0, 0.0)
					steer += escape * (w * dodge_gain)

		# Stay away from arena walls/corners (soft centering force)
		var center_pull := _xz(Vector3.ZERO - pos)
		var center_d := center_pull.length()
		if center_d > 5.0:
			steer += center_pull.normalized() * clampf((center_d - 5.0) * 0.35, 0.2, 1.4)

		# Opportunistic shove when safe
		var rival = _nearest_rival(actor, game, 2.2)
		if threat_max < 0.4 and rival != null:
			_try_shove(actor, rival, 0.0)

		if steer.length_squared() < 0.01:
			# Gentle patrol around center so bot never stands like a statue
			var ang := float(Time.get_ticks_msec()) * 0.001 + float(_bot_num) * 1.3
			steer = Vector3(cos(ang), 0.0, sin(ang)) * 0.55

		var move_dir := _safe_dir(steer)
		move_dir = _apply_watchdog(actor, move_dir, delta, false)
		_desired_move = move_dir
		apply_inputs(actor)


class TrainRaceBrain extends BaseSpatialBrain:
	var _target_nook = null
	var _shelter_react_cd: float = 0.0
	var _prev_shelter_open: bool = false
	var _patrol_dir: float = 1.0

	func _pick_nook(actor: Node3D, game: Node) -> Node3D:
		var nh = game.get("nook_handler")
		if nh == null or not is_instance_valid(nh):
			return null
		var nooks = nh.get("nooks")
		if not (nooks is Array) or (nooks as Array).is_empty():
			return null
		var pos := actor.global_position
		var best: Node3D = null
		var best_score := INF
		var sk: float = float(profile.get("skill", 0.55))
		var mr: float = float(profile.get("mistake_rate", 0.12))
		var occ_weight: float = lerpf(1.8, 7.5, sk)
		for nk in (nooks as Array):
			if not (nk is Node3D) or not is_instance_valid(nk):
				continue
			if watchdog != null and watchdog.is_blacklisted(nk.get_instance_id()):
				continue
			var npos := (nk as Node3D).global_position
			var d := _xz(pos - npos).length()
			var occ_pen := occ_weight if ("player_in_nook" in nk and bool(nk.get("player_in_nook"))) else 0.0
			var sc := d + occ_pen + randf() * mr * 3.0
			if sc < best_score:
				best_score = sc
				best = nk as Node3D
		return best

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		if "active" in actor and not bool(actor.get("active")):
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_refresh_shove_proximity(actor, game)
		_shove_cd -= delta
		var shoved_or_shoving: bool = ("shoved" in actor and bool(actor.get("shoved"))) or ("shoving" in actor and bool(actor.get("shoving")))
		if shoved_or_shoving:
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			return

		var nh = game.get("nook_handler")
		var gh = game.get("game_handler")
		var th = gh.get("train_handler") if gh != null and is_instance_valid(gh) else null
		var nooks_open: bool = nh != null and is_instance_valid(nh) and bool(nh.get("nooks_opened"))
		var train_active: bool = th != null and is_instance_valid(th) and bool(th.get("train_active"))
		var need_shelter: bool = nooks_open or train_active

		if need_shelter and not _prev_shelter_open:
			_shelter_react_cd = float(profile.get("reaction_delay", 0.25)) * randf_range(0.85, 1.25)
			_target_nook = null
		_prev_shelter_open = need_shelter
		if _shelter_react_cd > 0.0:
			_shelter_react_cd -= delta

		var pos := actor.global_position
		var move_dir := Vector3.ZERO

		if need_shelter and _shelter_react_cd <= 0.0:
			if _target_nook == null or not is_instance_valid(_target_nook):
				_target_nook = _pick_nook(actor, game)
			if _target_nook != null and is_instance_valid(_target_nook):
				var to_nook := _xz((_target_nook as Node3D).global_position - pos)
				if to_nook.length() > 0.45:
					move_dir = to_nook.normalized()
				else:
					move_dir = Vector3.ZERO
					# Defend nook if rival tries to crowd in
					var rival = _nearest_rival(actor, game, 1.8)
					if rival != null:
						_try_shove(actor, rival, 0.0)
			else:
				# Emergency hug wall X away from center track (X=0)
				move_dir = Vector3(-1.0 if pos.x < 0.0 else 1.0, 0.0, 0.0)
		else:
			_target_nook = null
			# Roam safely along tunnel center corridor between trains
			var target_x := 0.0
			if absf(pos.x) > 2.2:
				target_x = -signf(pos.x) * 1.2
			if absf(pos.z) > 10.0:
				_patrol_dir = -signf(pos.z)
			move_dir = _safe_dir(Vector3(target_x, 0.0, _patrol_dir))

		if move_dir != Vector3.ZERO:
			move_dir = _apply_watchdog(actor, move_dir, delta, false)
			if watchdog != null and _target_nook != null and is_instance_valid(_target_nook) and move_dir != _safe_dir((_target_nook as Node3D).global_position - pos):
				watchdog.blacklist((_target_nook as Node).get_instance_id(), 2.0)
				_target_nook = null
		elif not need_shelter:
			move_dir = _apply_watchdog(actor, Vector3(0.0, 0.0, _patrol_dir), delta, false)
		else:
			_apply_watchdog(actor, Vector3.ZERO, delta, true)

		_desired_move = move_dir
		apply_inputs(actor)


class JunkPlatformBrain extends BaseSpatialBrain:
	## 残骸平台（JunkPlatform）拟人化人机策略：
	## 1. 在自己平台上走位、捡起平台上的垃圾并像真人移动鼠标一样平滑转向平台边缘把垃圾丢出去。
	## 2. 躲避上方掉落的垃圾方块，但按人机难度控制反应延迟与失误率，即使最高难度也不会 100% 完美躲避。
	## 3. 搬运、瞄准与丢出节奏贴近真人操作速度，避免机械瞬甩，确保真人玩家有公平反超机会。
	var _action_cd: float = 0.0
	var _aim_hold_t: float = 0.0
	var _throw_dir: Vector3 = Vector3.ZERO
	var _cached_junks: Array = []
	var _junks_cache_ms: int = 0
	var _own_platform_pos: Vector3 = Vector3.ZERO
	var _has_own_platform: bool = false
	var _roam_offset: Vector3 = Vector3.ZERO
	var _roam_timer: float = 0.0
	# 记录每个下落方块是否被该人机注意到，避免每帧重骰导致必然躲开
	var _cube_dodge_rolls: Dictionary = {}

	func _skill() -> float:
		return clampf(float(profile.get("skill", 0.50)), 0.05, 1.0)

	func _get_junks(game: Node) -> Array:
		var now_ms: int = Time.get_ticks_msec()
		if now_ms < _junks_cache_ms:
			return _cached_junks
		_junks_cache_ms = now_ms + 80
		var jn = game.get("junks_node")
		if jn is Node and is_instance_valid(jn):
			_cached_junks = (jn as Node).get_children()
		else:
			_cached_junks = []
		return _cached_junks

	func _nearest_platform_center(actor: Node3D, game: Node) -> Vector3:
		if _has_own_platform:
			return _own_platform_pos
		var plats = game.get("platforms")
		var pos := actor.global_position
		if not (plats is Array) or (plats as Array).is_empty():
			return Vector3(pos.x, 0.0, pos.z)
		var best_pos := pos
		var best_d2 := INF
		for p in (plats as Array):
			if not (p is Node3D) or not is_instance_valid(p):
				continue
			if "visible" in p and not bool(p.get("visible")):
				continue
			var d2 := pos.distance_squared_to((p as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best_pos = (p as Node3D).global_position
		_own_platform_pos = best_pos
		_has_own_platform = true
		return best_pos

	func _smooth_face_dir(actor: Node3D, dir: Vector3, turn_speed: float, delta: float) -> float:
		var flat := _safe_dir(dir)
		if flat == Vector3.ZERO:
			return 0.0
		var vis = actor.get("visuals")
		if not (vis is Node3D) or not is_instance_valid(vis):
			return 0.0
		var v3 := vis as Node3D
		var target_yaw: float = atan2(-flat.x, -flat.z)
		var diff: float = wrapf(target_yaw - v3.rotation.y, -PI, PI)
		var max_step: float = turn_speed * delta
		v3.rotation.y = wrapf(v3.rotation.y + clampf(diff, -max_step, max_step), -PI, PI)
		return absf(wrapf(target_yaw - v3.rotation.y, -PI, PI))

	func _nearest_platform_cube(actor: Node3D, plat_center: Vector3, junks: Array, max_r: float = 3.4):
		if junks.is_empty():
			return null
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
		for c in junks:
			if not (c is Node3D) or not is_instance_valid(c):
				continue
			if "active" in c and not bool(c.get("active")):
				continue
			if watchdog != null and watchdog.is_blacklisted(c.get_instance_id()):
				continue
			var holder = c.get("held_by_player") if "held_by_player" in c else null
			if holder != null and is_instance_valid(holder):
				continue
			var cpos := (c as Node3D).global_position
			# 只捡落在自己平台表面上的垃圾，不追已经掉出边缘或别人平台上的方块
			if absf(cpos.y - pos.y) > 1.8:
				continue
			if _xz(cpos - plat_center).length() > max_r:
				continue
			var d2 := pos.distance_squared_to(cpos)
			if d2 < best_d2:
				best_d2 = d2
				best = c
		return best

	func _eval_falling_dodge(pos: Vector3, junks: Array, sk: float, carrying: bool, delta: float) -> Vector3:
		# 即使最高难度也有约 24% 概率漏看或反应偏慢，保持跟真人接近的被砸概率
		var notice_prob: float = lerpf(0.42, 0.76, sk)
		if carrying:
			notice_prob *= 0.85
		var notice_height: float = lerpf(4.8, 8.2, sk)
		var base_react: float = lerpf(0.36, 0.12, sk)
		var dodge_vec := Vector3.ZERO
		var seen_ids: Dictionary = {}

		for c in junks:
			if not (c is Node3D) or not is_instance_valid(c):
				continue
			var cpos := (c as Node3D).global_position
			if cpos.y <= pos.y + 0.7 or cpos.y >= pos.y + notice_height:
				continue
			var away := _xz(pos - cpos)
			var d := away.length()
			if d >= 2.35:
				continue
			var cid: int = c.get_instance_id()
			seen_ids[cid] = true
			if not _cube_dodge_rolls.has(cid):
				_cube_dodge_rolls[cid] = {
					"will_dodge": randf() < notice_prob,
					"react_t": base_react + randf_range(0.0, 0.14),
					"jitter": randf_range(-0.35, 0.35) * lerpf(1.0, 0.35, sk),
				}
			var rec: Dictionary = _cube_dodge_rolls[cid]
			if not bool(rec["will_dodge"]):
				continue
			var rt: float = float(rec["react_t"]) - delta
			rec["react_t"] = rt
			if rt > 0.0:
				continue
			var escape_dir := (away.normalized() if d > 0.05 else Vector3(1.0, 0.0, 0.0)).rotated(Vector3.UP, float(rec["jitter"]))
			dodge_vec += escape_dir * lerpf(1.45, 2.15, sk)

		# 清理已落地或远离的方块记录
		if _cube_dodge_rolls.size() > 24:
			for k in _cube_dodge_rolls.keys():
				if not seen_ids.has(k):
					_cube_dodge_rolls.erase(k)
		return dodge_vec

	func _pick_outward_throw_dir(pos: Vector3, plat_center: Vector3) -> Vector3:
		var out := _xz(pos - plat_center)
		if out.length() < 0.45:
			var ang := randf_range(0.0, TAU)
			return Vector3(cos(ang), 0.0, sin(ang))
		return out.normalized().rotated(Vector3.UP, randf_range(-0.45, 0.45))

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		if not active_ok:
			return

		var sk: float = _skill()
		var pos := actor.global_position
		var plat_center := _nearest_platform_center(actor, game)
		var to_center := _xz(plat_center - pos)
		var dist_from_center := to_center.length()
		var is_stunned: bool = "is_hit" in actor and bool(actor.get("is_hit"))
		var steer := Vector3.ZERO
		_action_cd = maxf(0.0, _action_cd - delta)
		_aim_hold_t = maxf(0.0, _aim_hold_t - delta)

		var held = actor.get("held_item") if "held_item" in actor else null
		var is_carrying: bool = (held != null and is_instance_valid(held))

		# 1. 平台边缘保护（防掉下去，低难度稍宽松；9-12P 平台缩放到 0.80x）
		var plat_scale: float = float(game.get("_mpgm_platform_scale")) if "_mpgm_platform_scale" in game else 1.0
		var edge_limit: float = lerpf(2.35, 2.05, sk) * clampf(plat_scale, 0.72, 1.0)
		if dist_from_center > edge_limit:
			steer += to_center.normalized() * lerpf(1.5, 2.3, sk)

		# 2. 拟人化躲避上方掉落的垃圾（带难度反应延迟与非 100% 躲避概率）
		var junks: Array = _get_junks(game)
		var dodge_vec := _eval_falling_dodge(pos, junks, sk, is_carrying, delta)
		steer += dodge_vec

		# 3. 搬运并像真人控制鼠标一样转向边缘丢掉垃圾
		var turn_speed: float = lerpf(5.2, 9.8, sk)
		if not is_stunned:
			if is_carrying:
				if _throw_dir.length_squared() < 0.01:
					_throw_dir = _pick_outward_throw_dir(pos, plat_center)
				# 如果离平台中心太近，先稍微往边缘走几步再往外丢，避免砸回自己平台
				if dist_from_center < 1.35 and dodge_vec.length_squared() < 0.01:
					steer += _throw_dir * 0.95
				var angle_err: float = _smooth_face_dir(actor, _throw_dir, turn_speed, delta)
				if _action_cd <= 0.0 and _aim_hold_t <= 0.0 and angle_err <= 0.32:
					if actor.has_method("throw_item_rpc"):
						actor.throw_item_rpc.rpc()
					# 丢出后冷却贴近真人手速（简单 1.1~1.6s，高级 0.55~0.85s）
					_action_cd = randf_range(lerpf(1.10, 0.55, sk), lerpf(1.60, 0.85, sk))
					_throw_dir = Vector3.ZERO
			else:
				_throw_dir = Vector3.ZERO
				var raw_grab = actor.get("in_grab_area") if "in_grab_area" in actor else null
				var in_grab: Array = raw_grab if raw_grab is Array else []
				var grabbed := false
				if _action_cd <= 0.0 and not in_grab.is_empty():
					for item in in_grab:
						if item != null and is_instance_valid(item):
							if "active" in item and not bool(item.get("active")):
								continue
							var holder = item.get("held_by_player") if "held_by_player" in item else null
							if holder != null and is_instance_valid(holder) and holder != actor:
								continue
							var holder_alt = item.get("held_by") if "held_by" in item else null
							if holder_alt != null and is_instance_valid(holder_alt) and holder_alt != actor:
								continue
							actor.set("held_item", item)
							var ga = actor.get("grab_area")
							var gl = actor.get("grab_layer")
							if ga != null and is_instance_valid(ga) and gl != null:
								ga.set_collision_layer_value(int(gl), false)
							if item.has_method("set_held_rpc"):
								item.set_held_rpc.rpc(true, actor.get_path())
							if actor.has_method("grab_item_rpc"):
								actor.grab_item_rpc.rpc()
							if "freeze" in item:
								item.set("freeze", true)
							_throw_dir = _pick_outward_throw_dir(pos, plat_center)
							# 捡起后像真人一样需要一小段转身瞄准时间（简单 0.65~1.05s，高级 0.30~0.50s）
							_aim_hold_t = randf_range(lerpf(0.65, 0.30, sk), lerpf(1.05, 0.50, sk))
							_action_cd = 0.25
							grabbed = true
							break
				if not grabbed and dodge_vec.length_squared() < 0.01:
					var cube = _nearest_platform_cube(actor, plat_center, junks, 3.4 * clampf(plat_scale, 0.75, 1.0))
					if cube != null:
						var to_cube := _xz((cube as Node3D).global_position - pos)
						if to_cube.length() > 0.35:
							steer += to_cube.normalized() * lerpf(0.80, 1.05, sk)
						_smooth_face_dir(actor, to_cube, turn_speed, delta)

		# 4. 平台空旷时自然微调站位，像真人一样在平台中央附近走动观察
		if steer.length_squared() < 0.01:
			_roam_timer -= delta
			if _roam_timer <= 0.0:
				var ang := randf_range(0.0, TAU)
				var rad := randf_range(0.3, 1.35)
				_roam_offset = Vector3(cos(ang) * rad, 0.0, sin(ang) * rad)
				_roam_timer = randf_range(1.2, 2.5)
			var to_roam := _xz(plat_center + _roam_offset - pos)
			if to_roam.length() > 0.35:
				steer = to_roam.normalized() * 0.65

		var move_dir := _safe_dir(steer)
		var safe_idle: bool = is_stunned or (move_dir == Vector3.ZERO and not is_carrying and dist_from_center <= edge_limit)
		move_dir = _apply_watchdog(actor, move_dir, delta, safe_idle)
		_desired_move = move_dir
		if not is_carrying and move_dir.length_squared() > 0.001:
			_smooth_face_dir(actor, move_dir, turn_speed, delta)
		apply_inputs(actor)

		# Native server physics drive (matches original mpgm-bots)
		if actor.has_method("update_movement"):
			actor.call("update_movement", delta)
		if actor.has_method("update_fall"):
			actor.call("update_fall", delta)
		if actor.has_method("update_animations"):
			actor.call("update_animations", delta)

class ScavengerChairsBrain extends BaseSpatialBrain:
	var _interact_cd: float = 0.0
	var _last_target_id: int = -999
	var _cached_item = null
	var _item_scan_cd: float = 0.0

	func _nearest_matching_item(actor: Node3D, game: Node, target_id: int):
		var items_val = game.get("items")
		var pool: Array = []
		if items_val is Array:
			pool = items_val
		elif game.get("items_node") is Node:
			pool = (game.get("items_node") as Node).get_children()
		var pos := actor.global_position
		var best = null
		var best_d2 := INF
		var want_wrong := randf() < float(profile.get("mistake_rate", 0.1)) * 0.35
		for it in pool:
			if not (it is Node3D) or not is_instance_valid(it):
				continue
			if (it as Node3D).global_position.y < -50.0:
				continue
			if watchdog != null and watchdog.is_blacklisted(it.get_instance_id()):
				continue
			var iid: int = int(it.get("item_id")) if "item_id" in it else -1
			if iid < 0:
				continue
			if not want_wrong and iid != target_id:
				continue
			var d2 := pos.distance_squared_to((it as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = it
		return best

	func tick(actor: Node3D, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var active_ok: bool = (not ("active" in actor) or bool(actor.get("active"))) and (not ("finished" in actor) or not bool(actor.get("finished")))
		if not active_ok:
			_desired_move = Vector3.ZERO
			apply_inputs(actor)
			return

		_refresh_shove_proximity(actor, game)
		_shove_cd -= delta
		_interact_cd -= delta
		_item_scan_cd = maxf(0.0, _item_scan_cd - delta)
		var shoved_or_shoving: bool = ("shoved" in actor and bool(actor.get("shoved"))) or ("shoving" in actor and bool(actor.get("shoving")))
		if shoved_or_shoving:
			_apply_watchdog(actor, Vector3.ZERO, delta, true)
			return

		var target_id: int = int(game.get("target_item_id")) if "target_item_id" in game else -1
		if target_id != _last_target_id:
			_last_target_id = target_id
			_react_cd = float(profile.get("reaction_delay", 0.2))
		if _react_cd > 0.0:
			_react_cd -= delta
			return

		var pos := actor.global_position
		var held_id: int = int(actor.get("held_item_identifier")) if "held_item_identifier" in actor else -1
		var safe_node = game.get("safe_area")
		if not (safe_node is Node3D) or not is_instance_valid(safe_node):
			safe_node = game.get("aperture_area")
		var safe_pos: Vector3 = (safe_node as Node3D).global_position if safe_node is Node3D and is_instance_valid(safe_node) else Vector3.ZERO

		var move_dir := Vector3.ZERO
		if target_id >= 0 and held_id != target_id:
			# Check interacts_in_range first
			var raw_in_range = actor.get("interacts_in_range") if "interacts_in_range" in actor else null
			var in_range: Array = raw_in_range if raw_in_range is Array else []
			var picked := false
			if _interact_cd <= 0.0:
				for it in in_range:
					if it == null or not is_instance_valid(it) or not ("item_id" in it):
						continue
					var iid: int = int(it.get("item_id"))
					if iid == target_id or (held_id < 0 and randf() < float(profile.get("mistake_rate", 0.1)) * 0.25):
						if actor.has_method("set_item_by_id_rpc"):
							actor.set_item_by_id_rpc.rpc(iid)
						if it.has_method("teleport_rpc"):
							it.teleport_rpc.rpc(Vector3.DOWN * 999.0, Vector3.ZERO)
						_interact_cd = maxf(0.25, float(profile.get("action_interval", 0.3)))
						_cached_item = null
						picked = true
						break
			if not picked:
				var cached_valid: bool = _cached_item != null and is_instance_valid(_cached_item) and (_cached_item is Node3D) and (_cached_item as Node3D).global_position.y >= -50.0
				if not cached_valid or _item_scan_cd <= 0.0:
					_cached_item = _nearest_matching_item(actor, game, target_id)
					_item_scan_cd = 0.15
				if _cached_item is Node3D and is_instance_valid(_cached_item):
					move_dir = _safe_dir((_cached_item as Node3D).global_position - pos)
				else:
					move_dir = _safe_dir(safe_pos - pos)
		else:
			# Has correct item (or between rounds): go into safe aperture area and shove rivals out
			var to_safe := _xz(safe_pos - pos)
			if to_safe.length() > 1.2:
				move_dir = to_safe.normalized()
			else:
				var rival = _nearest_rival(actor, game, 2.2)
				if rival != null:
					_try_shove(actor, rival, 0.0)
				var ang := float(Time.get_ticks_msec()) * 0.001 + float(_bot_num)
				move_dir = _safe_dir(safe_pos + Vector3(cos(ang), 0.0, sin(ang)) * 0.8 - pos)

		move_dir = _apply_watchdog(actor, move_dir, delta, false)
		_desired_move = move_dir
		apply_inputs(actor)
