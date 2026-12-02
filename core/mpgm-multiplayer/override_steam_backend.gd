extends "res://modules/multiplayer/backends/steam_backend.gd"

## MPGM Override for steam_backend.gd
## Replaces vanilla's hardcoded `NetworkManager.MAX_PLAYERS` (4) spectator gate
## with the configured 2-16P capacity (`NetworkManager.max_player_count`) and avoids
## double-counting a joining peer whose `receive_player_info` arrived early.


func _mpgm_capacity() -> int:
	var cap: int = 16
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary and meta.has("max_players"):
			cap = int(meta["max_players"])
	var nm_cap: int = int(NetworkManager.max_player_count) if NetworkManager != null else cap
	return clampi(maxi(cap, nm_cap), 4, 16)


func join_host(_player_name: String) -> void:
	if NetworkManager != null:
		NetworkManager.max_player_count = _mpgm_capacity()
	super(_player_name)


@rpc("authority", "call_local", "reliable")
func acknowledge_client_data_rpc(network_id: int, client_data: Dictionary):
	if multiplayer.is_server():
		var debug_only: bool = false
		if not client_data.get("debug", false):
			var active_count: int = 0
			for pid in connected_players.keys():
				if int(pid) == network_id:
					continue
				var info = connected_players[pid]
				if info is Dictionary and bool((info as Dictionary).get("debug", false)):
					continue
				active_count += 1
			debug_only = active_count + 1 > _mpgm_capacity()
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
