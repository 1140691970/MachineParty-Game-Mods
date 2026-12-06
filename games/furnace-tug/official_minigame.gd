extends Minigame

## 《熔炉拔河 / Furnace Tug-of-War》官方 Minigame 生命周期包装。
## 匹配机械狂欢 Minigame + StateMachine + Stage 契约，支持 2–12 人联机与内置人机。


func _enter_tree() -> void:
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
	GameManager.can_set_cursor = true
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		host_loaded.emit()
		player_loaded(1)
	else:
		player_loaded.rpc_id(1, multiplayer.get_unique_id())


@rpc("any_peer", "call_remote", "reliable")
func player_loaded(network_id: int) -> void:
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id() if multiplayer.has_multiplayer_peer() else 0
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


func all_players_loaded() -> void:
	if is_all_player_loaded:
		return
	if multiplayer.has_multiplayer_peer() and not multiplayer.is_server():
		return
	var bot_ids: Dictionary = _mpgm_bot_ids()
	for id in PlayerManager.player_presences.keys():
		if bot_ids.has(int(id)):
			continue
		var presence = PlayerManager.player_presences[id]
		if presence != null and bool(presence.get("debug_player")):
			continue
		if not players_loaded.has(id):
			return
	is_all_player_loaded = true
	minigame_ready.emit(1)


func initialize(current_round: int, rounds: int, _scores: Dictionary = {}) -> void:
	round_number = current_round
	total_rounds = rounds
	var roster: Array = []
	var ids: Array = PlayerManager.player_presences.keys()
	ids.sort()
	for id in ids:
		var presence = PlayerManager.player_presences[id]
		if presence != null and bool(presence.get("debug_player")):
			continue
		var cust = presence.get("customization")
		roster.append({
			"id": roster.size(),
			"network_id": int(id),
			"nickname": str(presence.network_name),
			"customization": cust.duplicate() if cust is Array else [],
		})
	if multiplayer.has_multiplayer_peer():
		$Stage.start_round.rpc(roster)
	else:
		$Stage.start_round(roster)


func player_disconnected(network_id: int) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		$Stage.player_disconnected(network_id)
		all_players_loaded.call_deferred()


func _finish(scores: Dictionary) -> void:
	player_scores_finalized.emit(scores)
	minigame_finished.emit(1)
