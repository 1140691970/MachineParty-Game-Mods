extends Minigame

## The official Game owns loading and the scoreboard. Stage owns the simulation.
func _enter_tree() -> void:
	# Minigame resolves $StateMachine before _ready, even for a single-state game.
	var machine := StateMachine.new()
	machine.name = "StateMachine"
	var play := State.new()
	play.name = "Play"
	machine.add_child(play)
	machine.initial_state = ^"Play"
	add_child(machine)
	machine.owner = self


func _ready() -> void:
	$Stage.round_finished.connect(_finish)
	GameManager.can_set_cursor = false
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		# The game's handler takes no argument, as in the stock Minigame.
		host_loaded.emit()
		player_loaded(1)
	else:
		player_loaded.rpc_id(1, multiplayer.get_unique_id())


@rpc("any_peer", "call_remote", "reliable")
func player_loaded(network_id: int):
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id() if multiplayer.has_multiplayer_peer() else 0
	if network_id != (1 if sender == 0 else sender):
		return
	if not players_loaded.has(network_id):
		players_loaded.append(network_id)
	all_players_loaded()


func _mpgm_bot_ids() -> Dictionary:
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary:
			var bots = (meta as Dictionary).get("bots", {})
			if bots is Dictionary:
				return bots as Dictionary
	return {}


func all_players_loaded():
	if is_all_player_loaded or (multiplayer.has_multiplayer_peer() and not multiplayer.is_server()):
		return
	var bot_ids: Dictionary = _mpgm_bot_ids()
	for id in PlayerManager.player_presences:
		var nid: int = int(id)
		if bot_ids.has(nid) or nid >= 2147480000 or nid < 0:
			continue
		var presence = PlayerManager.player_presences[id]
		if presence != null and bool(presence.get("debug_player")):
			continue
		if not players_loaded.has(id):
			return
	is_all_player_loaded = true
	minigame_ready.emit(1)


func initialize(current_round: int, rounds: int, _scores: Dictionary = {}):
	round_number = current_round
	total_rounds = rounds
	var roster := []
	var ids: Array = PlayerManager.player_presences.keys()
	ids.sort()
	for id in ids:
		var presence = PlayerManager.player_presences[id]
		var cust = presence.get("customization")
		roster.append({
			"id": roster.size(),
			"network_id": id,
			"nickname": presence.network_name,
			"customization": cust.duplicate() if cust is Array else [],
			"round_number": current_round,
			"total_rounds": rounds,
		})
	if multiplayer.has_multiplayer_peer():
		$Stage.start_round.rpc(roster)
	else:
		$Stage.start_round(roster)


func player_disconnected(network_id: int):
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		players_loaded.erase(network_id)
		$Stage.player_disconnected(network_id)
		all_players_loaded.call_deferred()


func _finish(scores: Dictionary) -> void:
	player_scores_finalized.emit(scores)
	minigame_finished.emit(1)
