extends "res://modules/multiplayer/backends/enet_backend.gd"

## MPGM Override for enet_backend.gd
## Replaces vanilla's hardcoded `NetworkManager.MAX_PLAYERS` (4) spectator gate
## with the configured 2-12P capacity (`NetworkManager.max_player_count`), prunes
## stale disconnected peers before capacity checks, and prevents ghost-slot rejections.


func _mpgm_capacity() -> int:
	var cap: int = 12
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary and meta.has("max_players"):
			cap = int(meta["max_players"])
	var nm_cap: int = int(NetworkManager.max_player_count) if NetworkManager != null else cap
	return clampi(maxi(cap, nm_cap), 4, 12)


func join_host(_player_name: String) -> void:
	var cap: int = _mpgm_capacity()
	if NetworkManager != null:
		NetworkManager.max_player_count = cap
	if "max_players" in self:
		set("max_players", cap)
	if "self_data" in self and self_data is Dictionary:
		self_data["debug"] = false
	super(_player_name)


func start_host(_player_name: String) -> void:
	var cap: int = _mpgm_capacity()
	if NetworkManager != null:
		NetworkManager.max_player_count = cap
	if "max_players" in self:
		set("max_players", cap)
	super(_player_name)


func _mpgm_prune_stale_players(joining_id: int) -> void:
	if multiplayer == null or not multiplayer.has_multiplayer_peer():
		return
	var alive: Dictionary = {1: true, joining_id: true}
	for peer_id in multiplayer.get_peers():
		alive[int(peer_id)] = true
	for pid in connected_players.keys().duplicate():
		var ipid: int = int(pid)
		if ipid >= 2147480000:
			continue
		if not alive.has(ipid):
			connected_players.erase(pid)
			on_peer_disconnected.emit(ipid)


func _mpgm_evict_bots_if_needed(active_humans: int, cap: int) -> void:
	if not Engine.has_meta(&"mpgm_bots"):
		return
	var bm = Engine.get_meta(&"mpgm_bots")
	if not (bm is Dictionary):
		return
	var bots_node = (bm as Dictionary).get("node", null)
	if is_instance_valid(bots_node) and bots_node.has_method("evict_bots_for_human"):
		bots_node.call("evict_bots_for_human", 1, active_humans, cap)


@rpc("authority", "call_local", "reliable")
func acknowledge_client_data_rpc(network_id: int, client_data: Dictionary):
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return

	_mpgm_prune_stale_players(network_id)

	var debug_only: bool = false
	if not client_data.get("debug", false):
		var active_count: int = 0
		for pid in connected_players.keys():
			if int(pid) == network_id or int(pid) >= 2147480000:
				continue
			var info = connected_players[pid]
			if info is Dictionary and bool((info as Dictionary).get("debug", false)):
				continue
			active_count += 1
		var cap: int = _mpgm_capacity()
		if active_count + 1 <= cap:
			_mpgm_evict_bots_if_needed(active_count, cap)
		debug_only = active_count + 1 > cap
		if debug_only:
			client_data["debug"] = true
			set_as_debug_rpc.rpc_id(network_id, true)
			return
	else:
		debug_only = bool(client_data.get("debug", false))

	connected_players[network_id] = client_data
	send_connected_player_data_rpc.rpc(connected_players)
	on_peer_connected.emit(network_id)

	if GameManager.game_in_progress:
		add_client_to_join_queue.emit(network_id)

	allow_player_join_rpc.rpc_id(
		network_id,
		int(client_data.get("reconnect_id", 0)) > 0,
		GameManager.game_in_progress,
		debug_only
	)
