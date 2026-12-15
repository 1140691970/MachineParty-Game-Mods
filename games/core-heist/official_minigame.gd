extends Minigame

## Official Game owns loading and scoreboard; Stage owns the simulation.
func _enter_tree() -> void:
	var machine := StateMachine.new()
	machine.name = "StateMachine"
	var play := State.new()
	play.name = "Play"
	machine.add_child(play)
	machine.initial_state = ^"Play"
	add_child(machine)
	machine.owner = self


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
	var pm: Node = get_tree().root.get_node_or_null("PauseMenu") if (get_tree() != null and get_tree().root != null) else null
	if pm != null:
		if &"game_target_can_set_cursor" in pm:
			pm.set(&"game_target_can_set_cursor", false)
		if &"game_target_cursor_active" in pm:
			pm.set(&"game_target_cursor_active", false)
		if &"game_target_cursor_visible" in pm:
			pm.set(&"game_target_cursor_visible", false)
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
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


func _restore_cursor_state() -> void:
	GameManager.can_set_cursor = true
	var pm: Node = get_tree().root.get_node_or_null("PauseMenu") if (get_tree() != null and get_tree().root != null) else null
	if pm != null and &"game_target_can_set_cursor" in pm:
		pm.set(&"game_target_can_set_cursor", true)


func _exit_tree() -> void:
	_restore_cursor_state()


func all_players_loaded():
	if is_all_player_loaded or (multiplayer.has_multiplayer_peer() and not multiplayer.is_server()):
		return
	var bot_ids: Dictionary = _collect_lobby_bot_ids()
	var has_peer: bool = multiplayer.has_multiplayer_peer()
	var active_peers := {1: true}
	if has_peer:
		for pid in multiplayer.get_peers():
			active_peers[int(pid)] = true
	for id in PlayerManager.player_presences:
		var nid: int = int(id)
		if bot_ids.has(nid) or nid >= 2147480000 or nid < 0:
			continue
		if has_peer and not active_peers.has(nid):
			continue
		var presence = PlayerManager.player_presences[id]
		if presence != null and bool(presence.get("debug_player")):
			continue
		if not players_loaded.has(id):
			return
	is_all_player_loaded = true
	minigame_ready.emit(1)


func _collect_lobby_bot_ids() -> Dictionary:
	var bot_ids: Dictionary = {}
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary and (meta as Dictionary).get("bots") is Dictionary:
			for raw_bid in ((meta as Dictionary).get("bots") as Dictionary).keys():
				bot_ids[int(raw_bid)] = true
			return bot_ids
	if get_tree() == null or get_tree().root == null:
		return bot_ids
	var queue: Array = [get_tree().root]
	var depth: int = 0
	while not queue.is_empty() and depth < 5:
		var next_q: Array = []
		for raw_n in queue:
			var n := raw_n as Node
			if n == null or not is_instance_valid(n):
				continue
			var raw_bots = n.get("bots")
			var first_id = n.get("FIRST_ID")
			if raw_bots is Dictionary and first_id != null:
				for raw_bid in (raw_bots as Dictionary).keys():
					bot_ids[int(raw_bid)] = true
			for ch in n.get_children():
				next_q.append(ch)
		queue = next_q
		depth += 1
	return bot_ids


func initialize(current_round: int, rounds: int, _scores: Dictionary = {}):
	round_number = current_round
	total_rounds = rounds
	var tp_node = null
	var tp_enabled: bool = false
	var tp_team_count: int = 0
	if Engine.has_meta(&"mpm_team_party"):
		var tp_meta = Engine.get_meta(&"mpm_team_party")
		if tp_meta is Dictionary:
			var tp_dict: Dictionary = tp_meta as Dictionary
			tp_enabled = bool(tp_dict.get("enabled", false))
			tp_team_count = int(tp_dict.get("team_count", 0))
			if tp_enabled:
				tp_node = tp_dict.get("node", null)
	if tp_enabled and (tp_node == null or not is_instance_valid(tp_node) or tp_team_count < 2 or tp_team_count > 4):
		tp_enabled = false
		tp_node = null
	var bot_ids: Dictionary = _collect_lobby_bot_ids()
	var roster: Array = []
	var ids: Array = PlayerManager.player_presences.keys()
	ids.sort()
	for id in ids:
		var nid: int = int(id)
		var presence = PlayerManager.player_presences[id]
		var cust = presence.get("customization")
		var is_bot: bool = bot_ids.has(nid) or nid >= 2147480000 or (nid < 0)
		var entry := {
			"id": roster.size(),
			"network_id": nid,
			"nickname": presence.network_name,
			"is_ai": is_bot,
			"customization": cust.duplicate() if cust is Array else [],
			"round_number": current_round,
			"total_rounds": rounds,
		}
		if tp_node != null and is_instance_valid(tp_node) and tp_node.has_method("get_team"):
			var tid: int = int(tp_node.call("get_team", id))
			if tid > 0:
				entry["team_id"] = tid
		roster.append(entry)
	var distinct_teams: Dictionary = {}
	for raw_entry in roster:
		if raw_entry is Dictionary:
			var tid_val: int = int((raw_entry as Dictionary).get("team_id", 0))
			if tid_val > 0:
				distinct_teams[tid_val] = true
	if (distinct_teams.size() < 2 or distinct_teams.size() > 4) and roster.size() >= 2:
		for idx in range(roster.size()):
			if roster[idx] is Dictionary:
				var e: Dictionary = roster[idx] as Dictionary
				e["team_id"] = (idx % 2) + 1
				e["_auto_temp_team"] = true
	else:
		var active_tids: Array = distinct_teams.keys()
		active_tids.sort()
		var team_counts: Dictionary = {}
		for tid_v in active_tids:
			team_counts[int(tid_v)] = 0
		for raw_entry in roster:
			if raw_entry is Dictionary:
				var tid_cur: int = int((raw_entry as Dictionary).get("team_id", 0))
				if tid_cur > 0 and team_counts.has(tid_cur):
					team_counts[tid_cur] = int(team_counts[tid_cur]) + 1
		for raw_entry in roster:
			if raw_entry is Dictionary and int((raw_entry as Dictionary).get("team_id", 0)) <= 0 and not active_tids.is_empty():
				var best_tid: int = int(active_tids[0])
				var best_cnt: int = int(team_counts.get(best_tid, 0))
				for tid_v in active_tids:
					var tid_i: int = int(tid_v)
					var cnt: int = int(team_counts.get(tid_i, 0))
					if cnt < best_cnt:
						best_cnt = cnt
						best_tid = tid_i
				var e2: Dictionary = raw_entry as Dictionary
				e2["team_id"] = best_tid
				team_counts[best_tid] = int(team_counts.get(best_tid, 0)) + 1
	if roster.size() < 2:
		push_error("[mpm] %s requires at least 2 participants; aborting round." % name)
		minigame_finished.emit(1)
		return
	if multiplayer.has_multiplayer_peer():
		$Stage.start_round.rpc(roster)
	else:
		$Stage.start_round(roster)


func player_disconnected(network_id: int):
	if not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		players_loaded.erase(network_id)
		$Stage.player_disconnected(network_id)
		all_players_loaded.call_deferred()


var _end_banner_delay: float = 1.8
var _finish_emitted: bool = false


func _finish(scores: Dictionary) -> void:
	if _finish_emitted:
		return
	_finish_emitted = true
	_restore_cursor_state()
	set_meta(&"_mpm_celebration_scores_pending", true)
	player_scores_finalized.emit(scores)
	var stage: Node = get_node_or_null("Stage")
	var skip_delay: bool = _end_banner_delay <= 0.0 or not is_inside_tree() or get_tree() == null
	if not skip_delay and stage != null:
		skip_delay = bool(stage.get("_is_self_test")) or bool(stage.get("_standalone_mode"))
	if not skip_delay:
		await get_tree().create_timer(_end_banner_delay, false).timeout
		if not is_inside_tree():
			return
	minigame_finished.emit(1)
