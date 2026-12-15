extends Minigame

## 《绝命抢房 / Mingle Doors》官方 Minigame 生命周期包装。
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


var _finish_emitted: bool = false


func _restore_vanilla_minigame_state() -> void:
	var root_node: Node = get_tree().root if get_tree() != null else null
	if root_node != null:
		for mgr_name in ["PropManager", "EffectManager", "DecalManager"]:
			var mgr: Node = root_node.get_node_or_null(mgr_name)
			if mgr != null and &"visible" in mgr:
				mgr.set(&"visible", true)
	var sfx_bus: int = AudioServer.get_bus_index("MINIGAME_SFX")
	if sfx_bus >= 0:
		AudioServer.set_bus_volume_linear(sfx_bus, 1.0)


func _ready() -> void:
	$Stage.round_finished.connect(_finish)
	_restore_vanilla_minigame_state()
	GameManager.can_set_cursor = false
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
	var has_peer: bool = multiplayer.has_multiplayer_peer()
	var active_peers := {1: true}
	if has_peer:
		for pid in multiplayer.get_peers():
			active_peers[int(pid)] = true
	for id in PlayerManager.player_presences.keys():
		var nid: int = int(id)
		if bot_ids.has(nid) or nid >= 2147480000 or nid < 0:
			continue
		if has_peer and not active_peers.has(nid):
			continue
		var presence = PlayerManager.player_presences[id]
		if presence != null and bool(presence.get("debug_player")):
			continue
		if not players_loaded.has(nid):
			return
	is_all_player_loaded = true
	minigame_ready.emit(1)


func initialize(current_round: int, rounds: int, _scores: Dictionary = {}) -> void:
	round_number = current_round
	total_rounds = rounds
	var bot_ids: Dictionary = _mpgm_bot_ids()
	var is_online: bool = multiplayer.has_multiplayer_peer() and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer)
	var active_peers := {1: true}
	if is_online:
		for pid in multiplayer.get_peers():
			active_peers[int(pid)] = true
	var roster: Array = []
	var ids: Array = PlayerManager.player_presences.keys()
	ids.sort()
	for id in ids:
		var presence = PlayerManager.player_presences[id]
		if presence == null or bool(presence.get("debug_player")):
			continue
		var nid: int = int(id)
		if is_online and not bot_ids.has(nid) and nid < 2147480000 and nid >= 0 and not active_peers.has(nid):
			continue
		var cust = presence.get("customization")
		roster.append({
			"id": roster.size(),
			"network_id": nid,
			"nickname": str(presence.network_name),
			"customization": cust.duplicate() if cust is Array else [],
		})
	if multiplayer.has_multiplayer_peer():
		$Stage.start_round.rpc(roster)
	else:
		$Stage.start_round(roster)


func player_disconnected(network_id: int) -> void:
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		players_loaded.erase(network_id)
		$Stage.player_disconnected(network_id)
		all_players_loaded.call_deferred()


func _exit_tree() -> void:
	GameManager.can_set_cursor = true
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _finish(scores: Dictionary) -> void:
	if _finish_emitted:
		return
	_finish_emitted = true
	GameManager.can_set_cursor = true
	if DisplayServer.get_name() != "headless" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	player_scores_finalized.emit(scores)
	minigame_finished.emit(1)
