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
	var _in_carve_phase: bool = false
	var _plan_remove_queue: Array[int] = []
	var _chiseled_set: Dictionary = {}

	static func _keep_indices(game: Node) -> Dictionary:
		var keep: Dictionary = {}
		var ri = game.get("round_instructions") if "round_instructions" in game else null
		if ri is Array:
			for v in (ri as Array):
				keep[int(v)] = true
		return keep

	func _build_carve_plan(game: Node, ih: Node, skill: float) -> Array[int]:
		var segs = ih.get("cube_segments") if "cube_segments" in ih else null
		var seg_count: int = (segs as Array).size() if segs is Array and not (segs as Array).is_empty() else 19
		var keep_map := _keep_indices(game)

		var true_remove: Array[int] = []
		for i in range(seg_count):
			if not keep_map.has(i):
				true_remove.append(i)

		# Difficulty-scaled exact-correct probability, strictly capped at <= 50% (0.50).
		# Easy (~0.20):     ~16% exact on early rounds
		# Normal (~0.50):   ~29% exact
		# Hard (~0.80):     ~42% exact
		# Nightmare (~0.96): ~48% exact (hard max cap 0.50)
		var complexity_penalty: float = float(maxi(0, true_remove.size() - 4)) * 0.025
		var exact_prob: float = clampf(lerpf(0.08, 0.50, skill) - complexity_penalty, 0.06, 0.50)
		var will_be_exact: bool = (not true_remove.is_empty()) and (randf() < exact_prob)

		var chosen: Dictionary = {}
		for idx in true_remove:
			chosen[idx] = true

		if not will_be_exact:
			var seg_matrix = ih.get("segment_matrix") if "segment_matrix" in ih else null
			var keep_arr: Array[int] = []
			for i in range(seg_count):
				if not chosen.has(i):
					keep_arr.append(i)

			var error_count: int = 1 if skill >= 0.45 else (2 if randf() < 0.45 else 1)
			for _e in range(error_count):
				var cur_keys: Array[int] = []
				for k in chosen.keys():
					cur_keys.append(int(k))
				var roll: float = randf()
				if roll < 0.55 and not cur_keys.is_empty() and not keep_arr.is_empty():
					# Swap one remembered segment with a kept neighbor (simulating off-by-one memory slip)
					var rm_idx: int = cur_keys[randi() % cur_keys.size()]
					var add_idx: int = -1
					if seg_matrix is Dictionary:
						var neighbors: Array[int] = []
						for k_pos in (seg_matrix as Dictionary).keys():
							if int((seg_matrix as Dictionary)[k_pos]) == rm_idx and k_pos is Vector2:
								var vp: Vector2 = k_pos as Vector2
								for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
									var np: Vector2 = vp + dir
									if (seg_matrix as Dictionary).has(np):
										var n_id: int = int((seg_matrix as Dictionary)[np])
										if not chosen.has(n_id) and n_id >= 0 and n_id < seg_count:
											neighbors.append(n_id)
								break
						if not neighbors.is_empty():
							add_idx = neighbors[randi() % neighbors.size()]
					if add_idx < 0:
						add_idx = keep_arr[randi() % keep_arr.size()]
					chosen.erase(rm_idx)
					chosen[add_idx] = true
					keep_arr.erase(add_idx)
					keep_arr.append(rm_idx)
				elif roll < 0.80 and cur_keys.size() > 1:
					# Forget to chisel one segment
					var omit_idx: int = cur_keys[randi() % cur_keys.size()]
					chosen.erase(omit_idx)
					keep_arr.append(omit_idx)
				elif not keep_arr.is_empty():
					# Over-chisel one extra segment
					var extra_idx: int = keep_arr[randi() % keep_arr.size()]
					chosen[extra_idx] = true
					keep_arr.erase(extra_idx)

			# Guarantee non-exact plan differs strictly from true_remove
			var identical := chosen.size() == true_remove.size()
			if identical:
				for idx in true_remove:
					if not chosen.has(idx):
						identical = false
						break
			if identical:
				if not keep_arr.is_empty():
					chosen[keep_arr[randi() % keep_arr.size()]] = true
				elif chosen.size() > 1:
					chosen.erase(chosen.keys()[0])

		var plan: Array[int] = []
		for k in chosen.keys():
			plan.append(int(k))
		plan.shuffle()
		return plan

	func tick(actor: Node, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var alive_ok: bool = not ("alive" in actor) or bool(actor.get("alive"))
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		var can_sub: bool = "can_submit" in game and bool(game.get("can_submit"))
		var already_sub: bool = "submitted" in actor and bool(actor.get("submitted"))
		var carving_now: bool = alive_ok and active_ok and can_sub and not already_sub

		var ih = actor.get("interaction_handler") if "interaction_handler" in actor else null
		var ah = actor.get("anim_handler") if "anim_handler" in actor else null

		if not carving_now:
			if _in_carve_phase:
				_in_carve_phase = false
				if not _submitted_round and ah != null and is_instance_valid(ah) and ah.has_method("enter_waiting_state_rpc"):
					ah.enter_waiting_state_rpc.rpc()
			_plan_remove_queue.clear()
			_chiseled_set.clear()
			_submitted_round = false
			if watchdog != null:
				watchdog.tick_stationary(0, delta, false)
			return

		if ih == null or not is_instance_valid(ih):
			return

		var skill: float = clampf(float(profile.get("skill", 0.5)), 0.0, 1.0)

		if not _in_carve_phase:
			_in_carve_phase = true
			_submitted_round = false
			_chiseled_set.clear()
			if ih.has_method("set_all_segments_visibility_rpc"):
				ih.set_all_segments_visibility_rpc.rpc(true)
			if ah != null and is_instance_valid(ah) and ah.has_method("enter_chiseling_state"):
				ah.enter_chiseling_state.rpc()
			_plan_remove_queue = _build_carve_plan(game, ih, skill)
			_step_cd = lerpf(1.30, 0.30, skill) * randf_range(0.75, 1.25)

		var forced: bool = watchdog != null and watchdog.tick_stationary(_plan_remove_queue.size(), delta, true)
		_step_cd -= delta
		if _step_cd > 0.0 and not forced:
			return

		var segs = ih.get("cube_segments") if "cube_segments" in ih else null
		var seg_arr: Array = segs as Array if segs is Array else []
		var seg_count: int = seg_arr.size() if not seg_arr.is_empty() else 19
		var time_left: float = float(game.get("round_time_remaining")) if "round_time_remaining" in game else 10.0

		if not _plan_remove_queue.is_empty() and time_left > 1.0:
			var seg_id: int = int(_plan_remove_queue.pop_front())
			_chiseled_set[seg_id] = true
			if ih.has_method("set_segment_visibility_rpc"):
				ih.set_segment_visibility_rpc.rpc(seg_id, false)
			if seg_id >= 0 and seg_id < seg_arr.size():
				var seg_node = seg_arr[seg_id]
				if seg_node is Node3D and is_instance_valid(seg_node) and ih.has_method("play_chisel_sound_rpc"):
					ih.play_chisel_sound_rpc.rpc((seg_node as Node3D).global_position)
			if ah != null and is_instance_valid(ah) and ah.has_method("cube_segment_removed_rpc"):
				ah.cube_segment_removed_rpc.rpc()
			if _plan_remove_queue.is_empty():
				_step_cd = lerpf(0.75, 0.22, skill) * randf_range(0.75, 1.20)
			else:
				_step_cd = maxf(0.14, lerpf(1.05, 0.28, skill) * randf_range(0.75, 1.25))
		elif not _submitted_round:
			_submitted_round = true
			var solution: Array[int] = []
			for i in range(seg_count):
				if not _chiseled_set.has(i):
					solution.append(i)
			var nid: int = 0
			var pres = actor.get("player_presence") if "player_presence" in actor else null
			if pres != null and is_instance_valid(pres) and "network_id" in pres:
				nid = int(pres.get("network_id"))
			actor.set("submitted", true)
			if actor.has_method("solution_submitted_rpc"):
				actor.solution_submitted_rpc.rpc(nid, solution)
			elif actor.has_signal("solution_submitted"):
				actor.emit_signal("solution_submitted", nid, solution)
			if actor.has_method("set_timer_label_text_rpc"):
				actor.set_timer_label_text_rpc.rpc("OK")
			if ah != null and is_instance_valid(ah) and ah.has_method("enter_waiting_state_rpc"):
				ah.enter_waiting_state_rpc.rpc()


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
	var _was_safe: bool = false
	var _safe_delay: float = 0.0
	var _danger_delay: float = 0.0
	var _greedy_bite: bool = false
	var _read_elapsed: float = 0.0
	var _watched_elapsed: float = 0.0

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
		# Vanilla GreenPeaCoachHandler.active starts false and is never toggled true; check reading/executing only.
		return not executing and reading

	func tick(actor: Node, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor) or game == null:
			return
		var dead: bool = "is_dead" in actor and bool(actor.get("is_dead"))
		var fin: bool = "is_finished" in actor and bool(actor.get("is_finished"))
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		if dead or fin or not active_ok:
			return
		if "is_player_being_executed" in actor and bool(actor.get("is_player_being_executed")):
			return

		var skill: float = float(profile.get("skill", 0.5))
		var eaten: int = int(actor.get("num_of_peas_eaten")) if "num_of_peas_eaten" in actor else 0
		var on_fork: int = int(actor.get("num_of_peas_on_fork")) if "num_of_peas_on_fork" in actor else 0
		var on_plate: int = int(actor.get("num_peas_on_plate")) if "num_peas_on_plate" in actor else 0
		var max_fork: int = maxi(1, int(actor.get("max_peas_on_fork")) if "max_peas_on_fork" in actor else 3)

		var sup = _my_supervisor(actor, game)
		var is_safe_now := _coach_reading(sup)
		if is_safe_now:
			_read_elapsed += delta
			_watched_elapsed = 0.0
		else:
			_watched_elapsed += delta
			_read_elapsed = 0.0

		if is_safe_now and not _was_safe:
			# Resume sneaking peas after a human-like reaction pause
			_safe_delay = lerpf(0.42, 0.06, skill) * randf_range(0.75, 1.25)
			_danger_delay = 0.0
			_greedy_bite = false
		elif not is_safe_now and _was_safe:
			# Supervisor just lowered newspaper!
			# Easy: slow freeze (0.45-0.75s) & high chance (~45%) to greedily finish a bite -> often caught
			# Normal: moderate freeze (0.20-0.38s) & ~22% greedy bite -> occasionally caught
			# Hard: fast freeze (0.07-0.16s) & ~8% greedy bite -> mostly safe
			# Nightmare: sharp freeze (0.03-0.07s) & ~2% greedy bite -> rarely caught
			_danger_delay = lerpf(0.62, 0.04, skill) * randf_range(0.75, 1.25)
			var greedy_prob: float = clampf(lerpf(0.52, 0.02, skill), 0.02, 0.55)
			if on_fork > 0:
				greedy_prob = minf(0.70, greedy_prob * 1.35)
			_greedy_bite = randf() < greedy_prob
		_was_safe = is_safe_now

		if _safe_delay > 0.0:
			_safe_delay -= delta
		if _danger_delay > 0.0:
			_danger_delay -= delta

		# High-skill bots naturally slow down slightly if supervisor has been reading for a long stretch (>2.6s)
		var cautious_slow: float = 1.0
		if is_safe_now and skill >= 0.65 and _read_elapsed > 2.6:
			cautious_slow = lerpf(1.25, 1.55, skill)

		# Low-skill bots may also impatiently twitch their fork while being watched
		var reckless_twitch := false
		if not is_safe_now and _watched_elapsed > 0.6 and skill < 0.55:
			var twitch_rate: float = lerpf(0.28, 0.02, skill / 0.55)
			if randf() < twitch_rate * delta:
				reckless_twitch = true

		var can_eat: bool = (
			(is_safe_now and _safe_delay <= 0.0)
			or (not is_safe_now and _greedy_bite and _danger_delay > 0.0)
			or reckless_twitch
		)

		var forced: bool = watchdog != null and watchdog.tick_stationary(eaten * 100 + on_fork, delta, is_safe_now and _safe_delay <= 0.0)

		if not can_eat and not forced:
			return
		if "preventing_eat_spam" in actor and bool(actor.get("preventing_eat_spam")):
			return
		if "is_currently_eating" in actor and bool(actor.get("is_currently_eating")):
			return

		_action_cd -= delta
		if _action_cd > 0.0 and not forced and not reckless_twitch:
			return

		var base_cd: float = lerpf(0.40, 0.14, skill) * cautious_slow
		_action_cd = maxf(0.12, base_cd * randf_range(0.82, 1.18))
		var should_quick_bite: bool = (not is_safe_now) or (_read_elapsed > 2.2) or (skill < 0.40 and randf() < 0.45)
		if on_fork > 0 and (on_fork >= max_fork or on_plate <= 0 or should_quick_bite):
			if actor.has_method("try_fork_in_mouth_rpc"):
				actor.try_fork_in_mouth_rpc.rpc()
				if not is_safe_now:
					_greedy_bite = false
		elif on_plate > 0 and on_fork < max_fork:
			if actor.has_method("try_fork_plate_rpc"):
				actor.try_fork_plate_rpc.rpc()
				if not is_safe_now:
					_greedy_bite = false

class SmokeBreakBrain extends BasePuzzleBrain:
	const ST_PAUSE := 0
	const ST_INHALE := 1
	const ST_EXHALE := 2
	const ST_RECOVER := 3

	var _state: int = ST_PAUSE
	var _pause_timer: float = -1.0
	var _puff_drag_cap: float = 0.72
	var _puff_choke_ratio: float = 0.75
	var _puff_overinhale: bool = false
	var _was_choking: bool = false
	var _was_inhaling: bool = false
	var _finished_sent: bool = false
	var _cig_sync_accum: float = 0.0
	var _seen_finished_others: int = 0
	var _others_scan_cd: float = 0.0

	func _set_bot_inhaling(actor: Node, want_inhale: bool) -> void:
		if want_inhale == _was_inhaling:
			return
		_was_inhaling = want_inhale
		var ah = actor.get("anim_handler") if "anim_handler" in actor else null
		if want_inhale:
			if ah != null and is_instance_valid(ah):
				if ah.has_method("start_inhaling_cigarette"):
					ah.start_inhaling_cigarette.rpc()
				if "cigarette_light_delay" in actor:
					actor.set("cigarette_light_delay", float(ah.get("dur_ik_tween")) if "dur_ik_tween" in ah else 0.3)
		else:
			if ah != null and is_instance_valid(ah) and ah.has_method("start_exhaling_cigarette"):
				ah.start_exhaling_cigarette.rpc()

	func _roll_next_puff(skill: float, timer_rush: bool) -> void:
		# Difficulty-tiered human-like puff depth & over-inhale (choke) probability:
		# Easy (~0.20):     ~38% chance to pull too hard and choke; looser pacing
		# Normal (~0.50):   ~18% chance to choke (higher under timer panic)
		# Hard (~0.80):     ~6%  chance to choke; rides close to optimal edge
		# Nightmare (~0.96): ~1.5% chance to choke; fast, disciplined rhythm
		var choke_prob: float = clampf(lerpf(0.44, 0.012, skill), 0.012, 0.45)
		if timer_rush:
			choke_prob = minf(0.55, choke_prob * 1.25)
		_puff_overinhale = randf() < choke_prob
		if _puff_overinhale:
			_puff_drag_cap = 1.05
			_puff_choke_ratio = randf_range(1.06, 1.22)
		else:
			var base_drag: float = lerpf(0.58, 0.90, skill)
			_puff_drag_cap = clampf(base_drag + randf_range(-0.10, 0.07), 0.42, 0.95)
			var base_ratio: float = lerpf(0.56, 0.90, skill) + (0.06 if timer_rush else 0.0)
			_puff_choke_ratio = clampf(base_ratio + randf_range(-0.10, 0.06), 0.40, 0.95)

	func _roll_pause(skill: float, timer_rush: bool, after_choke: bool) -> float:
		if after_choke:
			return lerpf(1.05, 0.35, skill) * randf_range(0.75, 1.25)
		var base_min: float = lerpf(0.45, 0.05, skill)
		var base_max: float = lerpf(1.25, 0.18, skill)
		var dur: float = randf_range(base_min, base_max)
		# Occasional casual breather on Easy/Normal
		if not timer_rush and skill < 0.65 and randf() < lerpf(0.28, 0.05, skill / 0.65):
			dur += randf_range(0.35, 0.85)
		if timer_rush:
			dur *= 0.42
		return maxf(0.04, dur)

	func tick(actor: Node, game: Node, delta: float) -> void:
		if actor == null or not is_instance_valid(actor):
			return
		var active_ok: bool = not ("active" in actor) or bool(actor.get("active"))
		var fin: bool = ("finished" in actor and bool(actor.get("finished"))) or ("is_cigarette_finished" in actor and bool(actor.get("is_cigarette_finished")))
		if not active_ok or fin:
			_set_bot_inhaling(actor, false)
			return

		# Disable native keyboard polling on this bot so only Brain controls inhale/exhale
		if "handle_input" in actor and bool(actor.get("handle_input")):
			actor.set("handle_input", false)

		var skill: float = float(profile.get("skill", 0.5))
		var drag_prog: float = float(actor.get("drag_progress")) if "drag_progress" in actor else 0.0
		var choke_t: float = float(actor.get("choke_timer")) if "choke_timer" in actor else 0.0
		var cig_left: float = float(actor.get("cigarette_left")) if "cigarette_left" in actor else 1.0
		# Vanilla SmokeBreakPlayer.trigger_choke() sets choke_timer = choke_timeout (3.0) and counts DOWN to 0.0
		var is_choking: bool = choke_t > 0.0

		var timer_rush := false
		if game != null and "round_play_state" in game:
			var rps = game.get("round_play_state")
			if rps != null and is_instance_valid(rps) and "state_time" in rps and float(rps.get("state_time")) > 15.0:
				timer_rush = true

		# Notice when other players finish smoking: lower-skill bots get distracted/tempted and may over-inhale!
		_others_scan_cd -= delta
		if _others_scan_cd <= 0.0 and game != null and "players_node_parent" in game:
			_others_scan_cd = 0.12
			var finished_others: int = 0
			var pnp = game.get("players_node_parent")
			if pnp is Node and is_instance_valid(pnp):
				for ch in (pnp as Node).get_children():
					if ch != actor and is_instance_valid(ch) and "is_cigarette_finished" in ch and bool(ch.get("is_cigarette_finished")):
						finished_others += 1
			if finished_others > _seen_finished_others:
				_seen_finished_others = finished_others
				if _state == ST_INHALE and not _puff_overinhale and randf() < clampf(lerpf(0.45, 0.03, skill), 0.02, 0.48):
					_puff_overinhale = true
					_puff_drag_cap = 1.05
					_puff_choke_ratio = randf_range(1.06, 1.20)

		# Initial staggered start pause so bots don't inhale in robotic unison
		if _pause_timer < 0.0:
			_state = ST_PAUSE
			_pause_timer = lerpf(0.85, 0.14, skill) * randf_range(0.55, 1.35)

		# Detect choking trigger when choke_timer jumps > 0.0
		if is_choking and not _was_choking:
			_state = ST_RECOVER
			_pause_timer = _roll_pause(skill, timer_rush, true)
			_set_bot_inhaling(actor, false)
		_was_choking = is_choking

		match _state:
			ST_PAUSE:
				_pause_timer -= delta
				if _pause_timer <= 0.0 and not is_choking and cig_left > 0.0:
					_roll_next_puff(skill, timer_rush)
					_state = ST_INHALE
			ST_INHALE:
				var reached_drag_cap: bool = (not _puff_overinhale) and drag_prog >= _puff_drag_cap
				if reached_drag_cap or cig_left <= 0.0:
					_state = ST_EXHALE
			ST_EXHALE:
				var exhale_floor: float = 0.22 if timer_rush else lerpf(0.05, 0.14, skill)
				if drag_prog <= exhale_floor:
					_state = ST_PAUSE
					_pause_timer = _roll_pause(skill, timer_rush, false)
			ST_RECOVER:
				if not is_choking:
					_pause_timer -= delta
					if _pause_timer <= 0.0 and drag_prog <= 0.20 and cig_left > 0.0:
						_roll_next_puff(skill, timer_rush)
						_state = ST_INHALE

		if watchdog != null and watchdog.tick_stationary(snappedf(cig_left, 0.02), delta, not is_choking and _state == ST_INHALE):
			if _state != ST_INHALE and not is_choking and cig_left > 0.0:
				_roll_next_puff(skill, true)
				_state = ST_INHALE
			elif _state == ST_INHALE:
				_state = ST_EXHALE

		var want_inhale: bool = (_state == ST_INHALE) and not is_choking and cig_left > 0.0
		var want_exhale: bool = (_state == ST_EXHALE or _state == ST_RECOVER) or (not want_inhale and drag_prog > 0.02)

		_set_bot_inhaling(actor, want_inhale)
		actor.set("inhaling", want_inhale)
		actor.set("exhaling", want_exhale)
		if want_inhale and actor.has_method("handle_inhale"):
			actor.call("handle_inhale", delta)
		elif want_exhale and actor.has_method("handle_exhale"):
			actor.call("handle_exhale", delta)
		if actor.has_method("handle_choking"):
			actor.call("handle_choking", delta)

		# Keep cigarette glow and remaining-length visuals synchronized across peers
		# (vanilla SmokeBreakPlayer._physics_process is disabled on bots, so Brain drives these).
		if "cigarette_light" in actor and "cigarette_light_progress" in actor:
			var cl = actor.get("cigarette_light")
			if cl != null and is_instance_valid(cl):
				cl.set("light_energy", float(actor.get("cigarette_light_progress")))

		var ah = actor.get("anim_handler") if "anim_handler" in actor else null
		var cur_cig_left: float = float(actor.get("cigarette_left")) if "cigarette_left" in actor else cig_left
		var cur_drag: float = float(actor.get("drag_progress")) if "drag_progress" in actor else drag_prog
		var cur_choke: float = float(actor.get("choke_timer")) if "choke_timer" in actor else choke_t

		_cig_sync_accum += delta
		if _cig_sync_accum >= 0.10 or (cur_cig_left <= 0.0 and not _finished_sent):
			_cig_sync_accum = 0.0
			if ah != null and is_instance_valid(ah) and ah.has_method("update_cigarette_left_rpc"):
				ah.update_cigarette_left_rpc.rpc(cur_cig_left)

		if not _finished_sent and cur_choke <= 0.0 and cur_cig_left <= 0.0 and cur_drag <= 0.0:
			_finished_sent = true
			_set_bot_inhaling(actor, false)
			if ah != null and is_instance_valid(ah) and ah.has_method("cigarette_finished"):
				var seat_idx: int = int(actor.get("active_player_seat_index")) if "active_player_seat_index" in actor else (int(actor.get("player_seat")) if "player_seat" in actor else 0)
				ah.cigarette_finished.rpc(seat_idx)
			if actor.has_method("set_finished_rpc"):
				actor.set_finished_rpc.rpc(true)
