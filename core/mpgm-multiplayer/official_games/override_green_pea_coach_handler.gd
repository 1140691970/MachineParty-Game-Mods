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


func mpgm_rebind_independent(target_coach: GreenPeaCoach, allowed_seats: Dictionary) -> void:
	mpgm_allowed_seats = allowed_seats.duplicate()
	_mpgm_prev_reading = reading

	if coach != null and coach.execution_finished.is_connected(_on_execution_finished):
		coach.execution_finished.disconnect(_on_execution_finished)
	coach = target_coach
	if coach != null and not coach.execution_finished.is_connected(_on_execution_finished):
		coach.execution_finished.connect(_on_execution_finished)

	var own_timer := get_node_or_null("Timer") as Timer
	if own_timer == null:
		own_timer = Timer.new()
		own_timer.name = "Timer"
		own_timer.one_shot = true
		add_child(own_timer)
	if timer != null and timer != own_timer and timer.timeout.is_connected(_on_timer_timeout):
		timer.timeout.disconnect(_on_timer_timeout)
	timer = own_timer
	if not timer.timeout.is_connected(_on_timer_timeout):
		timer.timeout.connect(_on_timer_timeout)

	if multiplayer != null and multiplayer.is_server():
		set_physics_process(true)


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
			if p == null or not is_instance_valid(p) or p.is_dead:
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
	if executing:
		return
	super(_network_id, seat_index)
