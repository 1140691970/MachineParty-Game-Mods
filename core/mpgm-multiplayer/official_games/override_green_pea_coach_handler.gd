extends "res://minigames/green_pea/components/coach_handler/coach_handler.gd"

## Independent per-table GreenPeaCoachHandler extension (>8P only) + execution serialization fix.
## - <= 8P: mpgm_allowed_seats stays empty; preserves vanilla GreenPeaCoachHandler behavior while
##   guarding against overlapping concurrent executions.
## - > 8P: Each table has its own independent GreenPeaCoachHandler + Timer + GreenPeaCoach.
##   Each supervisor runs its own read/look/fakeout patrol rhythm, pauses/resumes only its
##   own table, and shoots violators one by one with full stand-up/shoot animations.

var mpgm_allowed_seats: Dictionary = {} # seat_idx: int -> true
var mpgm_peer_handler: GreenPeaCoachHandler = null
var _mpgm_prev_reading: bool = true
var _mpgm_timer_gen: int = 0
var _mpgm_dual_mode: bool = false


func mpgm_apply_dual_balance() -> void:
	_mpgm_dual_mode = true
	min_read_time = 3.6
	max_read_time = 6.4
	min_look_time = 1.2
	max_look_time = 3.2
	fakeout_chance = 0.18


func mpgm_rebind_independent(target_coach: GreenPeaCoach, allowed_seats: Dictionary) -> void:
	mpgm_allowed_seats = allowed_seats.duplicate()
	_mpgm_dual_mode = true
	_mpgm_prev_reading = reading
	_mpgm_timer_gen += 1

	if coach != null and coach.execution_finished.is_connected(_on_execution_finished):
		coach.execution_finished.disconnect(_on_execution_finished)
	coach = target_coach
	if coach != null and not coach.execution_finished.is_connected(_on_execution_finished):
		coach.execution_finished.connect(_on_execution_finished)

	var own_timer := get_node_or_null("Timer") as Timer
	if own_timer == null:
		own_timer = Timer.new()
		own_timer.name = "Timer"
		add_child(own_timer)
	own_timer.one_shot = true
	own_timer.stop()
	for conn in own_timer.timeout.get_connections():
		own_timer.timeout.disconnect(conn["callable"])
	if timer != null and timer != own_timer and timer.timeout.is_connected(_on_timer_timeout):
		timer.timeout.disconnect(_on_timer_timeout)
	timer = own_timer
	timer.timeout.connect(_on_timer_timeout)

	if multiplayer != null and multiplayer.is_server():
		set_physics_process(true)


func _mpgm_has_active_table_players() -> bool:
	if players.is_empty():
		return not _mpgm_dual_mode
	for p in players.values():
		if p != null and is_instance_valid(p) and not p.is_dead and not bool(p.get("is_finished")):
			return true
	return false


func activate():
	if not multiplayer.is_server():
		return
	_mpgm_timer_gen += 1
	executing = false
	reading = true
	_mpgm_prev_reading = true
	if timer != null:
		timer.one_shot = true
		timer.stop()
		if not timer.timeout.is_connected(_on_timer_timeout):
			timer.timeout.connect(_on_timer_timeout)
		if _mpgm_has_active_table_players():
			timer.start(randf_range(min_read_time, max_read_time))


func _on_execution_finished():
	_mpgm_timer_gen += 1
	executing = false
	reading = true
	_mpgm_prev_reading = true
	if timer != null:
		timer.stop()
		if _mpgm_has_active_table_players():
			timer.start(randf_range(min_read_time, max_read_time))


func _on_timer_timeout():
	if not multiplayer.is_server() or executing:
		return
	if not _mpgm_has_active_table_players():
		if not reading:
			start_reading_rpc.rpc()
			reading = true
			_mpgm_prev_reading = true
		if timer != null:
			timer.stop()
		return

	var my_gen: int = _mpgm_timer_gen
	if reading:
		if randf() < fakeout_chance:
			stop_reading_fakeout_rpc.rpc()
			if timer != null:
				timer.start(randf_range(min_read_time, max_read_time))
		else:
			stop_reading_rpc.rpc()
			var tree: SceneTree = get_tree()
			if tree == null or not is_inside_tree():
				return
			await tree.create_timer(react_start_delay, false).timeout
			if not is_instance_valid(self) or not is_inside_tree() or executing or _mpgm_timer_gen != my_gen:
				return
			reading = false
			if timer != null:
				timer.start(randf_range(min_look_time, max_look_time))
	else:
		start_reading_rpc.rpc()
		reading = true
		if timer != null:
			timer.start(randf_range(min_read_time, max_read_time))


func _physics_process(_delta: float) -> void:
	if mpgm_allowed_seats.is_empty():
		return
	if multiplayer == null or not multiplayer.is_server():
		return
	# Catch players who are already mid-eat right as this coach finishes lowering its newspaper.
	# Break after the first violator starts execution so two shoot_player() coroutines never overlap.
	if _mpgm_prev_reading and not reading and not executing and coach != null:
		for p in coach.players:
			if executing:
				break
			if p == null or not is_instance_valid(p) or p.is_dead or bool(p.get("is_finished")):
				continue
			if p.get("is_currently_eating") == true and p.player_presence != null:
				_on_player_acted(int(p.player_presence.network_id), int(p.player_seat_position))
				break
	_mpgm_prev_reading = reading


func set_players(_players):
	if mpgm_allowed_seats.is_empty():
		super(_players)
		return
	if mpgm_peer_handler != null and is_instance_valid(mpgm_peer_handler):
		mpgm_peer_handler.set_players(_players)

	var filtered: Dictionary = {}
	if _players is Dictionary:
		for pid in _players.keys():
			var p = _players[pid]
			if p == null or not is_instance_valid(p):
				continue
			var s_idx: int = int(p.player_seat_position)
			if mpgm_allowed_seats.has(s_idx):
				filtered[pid] = p
				if p.has_signal("acted"):
					var fn_self := Callable(self, "_on_player_acted")
					if not p.acted.is_connected(fn_self):
						p.acted.connect(fn_self)
					if mpgm_peer_handler != null and is_instance_valid(mpgm_peer_handler):
						var fn_peer := Callable(mpgm_peer_handler, "_on_player_acted")
						if p.acted.is_connected(fn_peer):
							p.acted.disconnect(fn_peer)
			elif p.has_signal("acted"):
				var fn_self := Callable(self, "_on_player_acted")
				if p.acted.is_connected(fn_self):
					p.acted.disconnect(fn_self)
	players.clear()
	if coach != null:
		coach.players.clear()
	for pid in filtered.keys():
		var p = filtered[pid]
		players[pid] = p
		if coach != null:
			coach.players.append(p)


func _on_player_acted(_network_id: int, seat_index: int):
	if not mpgm_allowed_seats.is_empty() and not mpgm_allowed_seats.has(seat_index):
		return
	if executing or reading:
		return
	if players.has(_network_id):
		var p = players[_network_id]
		if p == null or not is_instance_valid(p) or p.is_dead or bool(p.get("is_finished")):
			return
	executing = true
	_mpgm_timer_gen += 1
	if timer != null:
		timer.stop()
	shoot_player_rpc.rpc(seat_index)
