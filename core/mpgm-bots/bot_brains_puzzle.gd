extends RefCounted

## Puzzle, Sorting & Observation Bot Brains (4 official minigames):
## 11. ChiselGauntlet (雕刻考验)
## 12. BurnRecycle (人工筛选)
## 13. GreenPea (餐桌礼仪 / 偷食豆子)
## 14. SmokeBreak (吸烟小憩)


class BasePuzzleBrain:
	var profile: Dictionary = {}
	var watchdog = null
	var _bot_num: int = 1

	func _init(prof: Dictionary, wd, bot_number: int = 1) -> void:
		profile = prof
		watchdog = wd
		_bot_num = maxi(1, bot_number)

	func apply_inputs(_actor: Node) -> void:
		pass


class ChiselGauntletBrain extends BasePuzzleBrain:
	var _step_cd: float = 0.0
	var _submitted_round: bool = false
	var _last_round_num: int = -1

	func _target_remove_indices(game: Node) -> Array:
		var ch = game.get("cube_handler")
		if ch != null and is_instance_valid(ch) and "current_cube_instructions" in ch:
			var inst = ch.get("current_cube_instructions")
			if inst is Array and not (inst as Array).is_empty():
				return inst as Array
		var ri = game.get("round_instructions")
		if ri is Array:
			return ri as Array
		return []

	func tick(actor: Node, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var alive_ok: bool = not ("alive" in actor) or bool(actor.get("alive"))
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		if not alive_ok or not active_ok:
			return

		var rnum: int = int(game.get("round_number")) if "round_number" in game else 0
		if rnum != _last_round_num:
			_last_round_num = rnum
			_submitted_round = false

		var can_sub: bool = "can_submit" in game and bool(game.get("can_submit"))
		if not can_sub or ("submitted" in actor and bool(actor.get("submitted"))):
			_submitted_round = false
			if watchdog != null:
				watchdog.tick_stationary(0, delta, false)
			return

		var ih = actor.get("interaction_handler")
		if ih == null or not is_instance_valid(ih):
			return
		var segs_by_id = ih.get("segments_by_id")
		if not (segs_by_id is Dictionary) or (segs_by_id as Dictionary).is_empty():
			return

		var remove_list: Array = _target_remove_indices(game)
		var pending_remove: Array = []
		var active_count: int = 0
		for seg_id in (segs_by_id as Dictionary).keys():
			var seg = segs_by_id[seg_id]
			if seg == null or not is_instance_valid(seg):
				continue
			var is_act: bool = not ("active" in seg) or bool(seg.get("active"))
			if is_act:
				active_count += 1
				if remove_list.has(seg_id) or remove_list.has(int(seg_id)):
					pending_remove.append(seg_id)

		var forced: bool = watchdog != null and watchdog.tick_stationary(active_count, delta, true)
		_step_cd -= delta
		if _step_cd > 0.0 and not forced:
			return

		var interval: float = float(profile.get("action_interval", 0.32))
		var jitter: float = float(profile.get("rhythm_jitter", 0.15))
		_step_cd = maxf(0.08, interval * randf_range(1.0 - jitter, 1.0 + jitter))

		var time_left: float = float(game.get("round_time_remaining")) if "round_time_remaining" in game else 10.0

		if not pending_remove.is_empty() and time_left > 1.2:
			var target_id = pending_remove[0]
			# Low skill occasionally hits an adjacent wrong cube segment
			if randf() < float(profile.get("mistake_rate", 0.1)) * 0.35:
				var all_keys: Array = (segs_by_id as Dictionary).keys()
				var wrong = all_keys[randi() % all_keys.size()]
				if ih.has_method("set_segment_visibility_rpc"):
					ih.set_segment_visibility_rpc.rpc(wrong, false)
					return
			if ih.has_method("set_segment_visibility_rpc"):
				ih.set_segment_visibility_rpc.rpc(target_id, false)
		elif not _submitted_round:
			_submitted_round = true
			if ih.has_method("player_submit_cube"):
				ih.call("player_submit_cube")


class BurnRecycleBrain extends BasePuzzleBrain:
	var _react_cd: float = 0.0
	var _seen_item_id: int = -1

	func _current_item(actor: Node):
		if "item_in_piston_area" in actor:
			var p_item = actor.get("item_in_piston_area")
			if p_item != null and is_instance_valid(p_item):
				return p_item
		var items = actor.get("items")
		var idx: int = int(actor.get("active_item_index")) if "active_item_index" in actor else 0
		if items is Dictionary:
			if (items as Dictionary).has(idx) and is_instance_valid(items[idx]):
				return items[idx]
			for k in (items as Dictionary).keys():
				var it = items[k]
				if it != null and is_instance_valid(it):
					return it
		elif items is Array and not (items as Array).is_empty():
			for it in (items as Array):
				if it != null and is_instance_valid(it):
					return it
		return null

	func tick(actor: Node, _game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor):
			return
		var dead: bool = "is_dead" in actor and bool(actor.get("is_dead"))
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		if dead or not active_ok:
			return
		if "penalty_timer" in actor and float(actor.get("penalty_timer")) > 0.0:
			return
		if "lever_tweening" in actor and bool(actor.get("lever_tweening")):
			return

		var item = _current_item(actor)
		var iid: int = item.get_instance_id() if item != null else -1
		if iid != _seen_item_id:
			_seen_item_id = iid
			_react_cd = float(profile.get("reaction_delay", 0.25)) + float(profile.get("action_interval", 0.25)) * 0.5

		var score_sig: int = (int(actor.get("valid_burns")) if "valid_burns" in actor else 0) + (int(actor.get("valid_recycles")) if "valid_recycles" in actor else 0)
		var forced: bool = watchdog != null and watchdog.tick_stationary(score_sig, delta, item != null)

		if item == null:
			return
		_react_cd -= delta
		if _react_cd > 0.0 and not forced:
			return

		var burnable: bool = bool(item.get("burnable")) if "burnable" in item else (int(item.get("type")) % 2 == 0 if "type" in item else true)
		var do_burn: bool = burnable
		if not forced and randf() < float(profile.get("mistake_rate", 0.10)):
			do_burn = not do_burn

		if do_burn and actor.has_method("burn_rpc"):
			actor.burn_rpc.rpc()
		elif not do_burn and actor.has_method("recycle_rpc"):
			actor.recycle_rpc.rpc()
		_seen_item_id = -1
		_react_cd = maxf(0.18, float(profile.get("action_interval", 0.3)))


class GreenPeaBrain extends BasePuzzleBrain:
	var _action_cd: float = 0.0
	var _safe_delay: float = 0.0
	var _danger_delay: float = 0.0
	var _was_safe: bool = false

	func _my_supervisor(actor: Node, game: Node):
		var seat: int = int(actor.get("player_seat_position")) if "player_seat_position" in actor else 0
		var ch2 = game.get("_mpgm_coach_handler_2")
		if ch2 != null and is_instance_valid(ch2) and "mpgm_allowed_seats" in ch2:
			var allowed = ch2.get("mpgm_allowed_seats")
			if allowed is Dictionary and (allowed as Dictionary).has(seat):
				return ch2
		return game.get("coach_handler")

	func _coach_reading(sup) -> bool:
		if sup == null or not is_instance_valid(sup):
			return true
		var reading: bool = "reading" in sup and bool(sup.get("reading"))
		var executing: bool = "executing" in sup and bool(sup.get("executing"))
		var active: bool = not ("active" in sup) or bool(sup.get("active"))
		if not active or executing or not reading:
			return false
		# Lookahead: check if supervisor timer is almost out so high-skill bots stop slightly early
		var tm = sup.get("timer")
		if tm is Timer and not tm.is_stopped():
			var lookahead: float = float(profile.get("lookahead_sec", 0.5)) * 0.45
			if tm.time_left <= lookahead:
				return false
		return true

	func tick(actor: Node, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var dead: bool = "is_dead" in actor and bool(actor.get("is_dead"))
		var fin: bool = "is_finished" in actor and bool(actor.get("is_finished"))
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		if dead or fin or not active_ok:
			return

		var sup = _my_supervisor(actor, game)
		var is_safe_now := _coach_reading(sup)
		if is_safe_now and not _was_safe:
			_safe_delay = float(profile.get("reaction_delay", 0.25))
		elif not is_safe_now and _was_safe:
			# Low skill has delayed freeze reaction when coach turns around
			_danger_delay = maxf(0.0, float(profile.get("reaction_delay", 0.25)) - 0.12)
		_was_safe = is_safe_now

		if _safe_delay > 0.0:
			_safe_delay -= delta
		if _danger_delay > 0.0:
			_danger_delay -= delta

		var can_eat: bool = (is_safe_now and _safe_delay <= 0.0) or (not is_safe_now and _danger_delay > 0.0 and randf() < float(profile.get("mistake_rate", 0.1)) * 0.4)

		var eaten: int = int(actor.get("num_of_peas_eaten")) if "num_of_peas_eaten" in actor else 0
		var on_fork: int = int(actor.get("num_of_peas_on_fork")) if "num_of_peas_on_fork" in actor else 0
		var on_plate: int = int(actor.get("num_peas_on_plate")) if "num_peas_on_plate" in actor else 0
		var forced: bool = watchdog != null and watchdog.tick_stationary(eaten * 100 + on_fork, delta, can_eat)

		if not can_eat and not forced:
			return
		if "preventing_eat_spam" in actor and bool(actor.get("preventing_eat_spam")):
			return

		_action_cd -= delta
		if _action_cd > 0.0 and not forced:
			return

		_action_cd = maxf(0.14, float(profile.get("action_interval", 0.28)) * randf_range(0.85, 1.2))
		if on_fork <= 0 and on_plate > 0:
			if actor.has_method("try_fork_plate_rpc"):
				actor.try_fork_plate_rpc.rpc()
		elif on_fork > 0:
			if actor.has_method("try_fork_in_mouth_rpc"):
				actor.try_fork_in_mouth_rpc.rpc()


class SmokeBreakBrain extends BasePuzzleBrain:
	var _want_inhale: bool = true
	var _phase_cd: float = 0.0
	var _choke_cooldown: float = 0.0

	func tick(actor: Node, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor):
			return
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		var fin: bool = ("finished" in actor and bool(actor.get("finished"))) or ("is_cigarette_finished" in actor and bool(actor.get("is_cigarette_finished")))
		if not active_ok or fin:
			return

		# Disable native keyboard polling on this bot so only Brain controls inhale/exhale
		if "handle_input" in actor and bool(actor.get("handle_input")):
			actor.set("handle_input", false)

		var drag_prog: float = float(actor.get("drag_progress")) if "drag_progress" in actor else 0.0
		var choke_t: float = float(actor.get("choke_timer")) if "choke_timer" in actor else 0.0
		var choke_max: float = float(actor.get("choke_timeout")) if "choke_timeout" in actor else 1.5
		var cig_left: float = float(actor.get("cigarette_left")) if "cigarette_left" in actor else 1.0
		var skill: float = float(profile.get("skill", 0.5))

		_choke_cooldown -= delta
		_phase_cd -= delta

		# Safe drag cap scales with skill; low skill risks over-inhaling slightly
		var safe_cap: float = lerpf(0.62, 0.88, skill)
		if randf() < float(profile.get("mistake_rate", 0.1)) * 0.05:
			safe_cap = 0.98

		# Rush if cigarette nearly done or round timer almost up
		var timer_rush := false
		if game != null and "round_play_state" in game:
			var rps = game.get("round_play_state")
			if rps != null and "state_time" in rps and float(rps.get("state_time")) > 16.0:
				timer_rush = true

		if _choke_cooldown > 0.0:
			_want_inhale = false
		elif _want_inhale:
			if (choke_max > 0.0 and choke_t >= choke_max * (0.82 if timer_rush else 0.60)) or drag_prog >= safe_cap:
				_want_inhale = false
				_phase_cd = maxf(0.25, float(profile.get("action_interval", 0.35)))
		else:
			if drag_prog <= (0.28 if timer_rush else 0.12) and _phase_cd <= 0.0:
				_want_inhale = true

		if watchdog != null and watchdog.tick_stationary(snappedf(cig_left, 0.02), delta, true):
			_want_inhale = not _want_inhale
			_choke_cooldown = 0.0

		actor.set("inhaling", _want_inhale)
		actor.set("exhaling", not _want_inhale)
		if _want_inhale and actor.has_method("handle_inhale"):
			actor.call("handle_inhale", delta)
		elif not _want_inhale and actor.has_method("handle_exhale"):
			actor.call("handle_exhale", delta)
		if actor.has_method("handle_choking"):
			actor.call("handle_choking", delta)
