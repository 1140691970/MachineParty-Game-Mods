extends "res://scenes/lobby/scripts/lobby_scene.gd"

## MPGM Override for lobby_scene.gd
## Expands `player_order_by_seat` to the configured 2-12P capacity (default 12),
## preserves all 12 seats in `start_host()`, `player_joined_lobby_rpc()`, and
## `player_list_updated_rpc()`, prunes disconnected peers so seats never leak,
## fixes the autoload `on_server_created` signal leak crash, and ensures 3D lobby
## seats expand on demand before rendering.


func _mpgm_target_seats() -> int:
	var cap: int = 12
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary and meta.has("max_players"):
			cap = int(meta["max_players"])
	if NetworkManager != null and "max_player_count" in NetworkManager:
		cap = maxi(cap, int(NetworkManager.max_player_count))
	return clampi(cap, 4, 12)


func _mpgm_build_seat_map(host_id: int = -1) -> Dictionary[int, int]:
	var target: int = _mpgm_target_seats()
	var map: Dictionary[int, int] = {}
	for i in range(target):
		map[i] = host_id if i == 0 else -1
	return map


func _mpgm_normalize_seat_map(raw_map: Dictionary) -> Dictionary[int, int]:
	var target: int = _mpgm_target_seats()
	for k in raw_map.keys():
		var ik: int = int(k)
		if ik >= target and ik < 12:
			target = ik + 1
	var normalized: Dictionary[int, int] = {}
	for i in range(target):
		normalized[i] = -1
	for k in raw_map.keys():
		var ik: int = int(k)
		if ik >= 0 and ik < target:
			normalized[ik] = int(raw_map[k])
	return normalized


func _mpgm_ensure_seat_map() -> void:
	var target: int = _mpgm_target_seats()
	if player_order_by_seat.size() == target:
		return
	var rebuilt: Dictionary[int, int] = _mpgm_normalize_seat_map(player_order_by_seat)
	player_order_by_seat = rebuilt


func _mpgm_prune_disconnected_seats(keep_id: int = -1) -> bool:
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return false
	var alive: Dictionary = {1: true}
	if keep_id > 0:
		alive[keep_id] = true
	for peer_id in multiplayer.get_peers():
		alive[int(peer_id)] = true
	var changed: bool = false
	for i in range(player_order_by_seat.size()):
		var occupant: int = int(player_order_by_seat.get(i, -1))
		if occupant > 0 and occupant < 2147480000 and not alive.has(occupant):
			player_order_by_seat[i] = -1
			changed = true
	return changed


func _mpgm_ensure_seats_ready() -> void:
	if not Engine.has_meta(&"mpgm_multiplayer"):
		return
	var meta = Engine.get_meta(&"mpgm_multiplayer")
	if not (meta is Dictionary):
		return
	var mp_node = (meta as Dictionary).get("node", null)
	if mp_node != null and is_instance_valid(mp_node) and mp_node.has_method("ensure_lobby_seats_ready"):
		mp_node.call("ensure_lobby_seats_ready", self)


func _ready() -> void:
	player_order_by_seat = _mpgm_build_seat_map(-1)
	super()


func _exit_tree() -> void:
	if NetworkManager != null:
		if NetworkManager.has_signal("on_peer_connected") and NetworkManager.on_peer_connected.is_connected(_mpgm_on_peer_connected):
			NetworkManager.on_peer_connected.disconnect(_mpgm_on_peer_connected)
		if NetworkManager.has_signal("on_peer_disconnected") and NetworkManager.on_peer_disconnected.is_connected(_mpgm_on_peer_disconnected):
			NetworkManager.on_peer_disconnected.disconnect(_mpgm_on_peer_disconnected)
		if NetworkManager.has_signal("on_server_created") and NetworkManager.on_server_created.is_connected(_mpgm_on_host_server_created):
			NetworkManager.on_server_created.disconnect(_mpgm_on_host_server_created)


func setup_network_signals():
	super()
	if NetworkManager != null:
		if NetworkManager.has_signal("on_peer_connected") and not NetworkManager.on_peer_connected.is_connected(_mpgm_on_peer_connected):
			NetworkManager.on_peer_connected.connect(_mpgm_on_peer_connected)
		if NetworkManager.has_signal("on_peer_disconnected") and not NetworkManager.on_peer_disconnected.is_connected(_mpgm_on_peer_disconnected):
			NetworkManager.on_peer_disconnected.connect(_mpgm_on_peer_disconnected)


func _mpgm_on_peer_connected(_network_id: int) -> void:
	if is_inside_tree():
		update_player_list()


func _mpgm_on_peer_disconnected(network_id: int) -> void:
	if not is_inside_tree():
		return
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		var changed: bool = false
		for i in range(player_order_by_seat.size()):
			if int(player_order_by_seat.get(i, -1)) == network_id:
				player_order_by_seat[i] = -1
				changed = true
		if changed:
			player_list_updated_rpc.rpc(player_order_by_seat)
			return
	update_player_list()


func _mpgm_on_host_server_created() -> void:
	if not is_inside_tree():
		return
	player_order_by_seat = _mpgm_build_seat_map(1)
	if multiplayer != null and multiplayer.has_multiplayer_peer():
		player_list_updated_rpc.rpc(player_order_by_seat)
	fade_loading_screen()


func start_host():
	hide_scene_roots()

	if NetworkManager != null and NetworkManager.has_signal("on_server_created"):
		if NetworkManager.on_server_created.is_connected(_mpgm_on_host_server_created):
			NetworkManager.on_server_created.disconnect(_mpgm_on_host_server_created)
		NetworkManager.on_server_created.connect(_mpgm_on_host_server_created, CONNECT_ONE_SHOT)

	NetworkManager.active_backend_type = NetworkManager.NetworkBackendType.Steam
	NetworkManager.start_host("steam host")


func update_player_list():
	if not is_inside_tree() or NetworkManager == null or not NetworkManager.active_backend:
		return

	_mpgm_ensure_seat_map()
	_mpgm_ensure_seats_ready()

	var ordered: Array = []
	var target: int = player_order_by_seat.size()
	for i in range(target):
		ordered.append(int(player_order_by_seat.get(i, -1)))
	if lobby_handler != null and is_instance_valid(lobby_handler):
		lobby_handler.update_player_list(ordered)


@rpc("any_peer", "call_remote", "reliable")
func player_joined_lobby_rpc(_network_id: int):
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		return
	_mpgm_ensure_seat_map()
	_mpgm_prune_disconnected_seats(_network_id)

	var already_seated: bool = false
	for i in range(player_order_by_seat.size()):
		if int(player_order_by_seat.get(i, -1)) == _network_id:
			already_seated = true
			break
	if not already_seated:
		for i in range(player_order_by_seat.size()):
			if int(player_order_by_seat.get(i, -1)) < 0:
				player_order_by_seat[i] = _network_id
				break

	player_list_updated_rpc.rpc(player_order_by_seat)


@rpc("any_peer", "call_local", "reliable")
func player_list_updated_rpc(_player_order: Dictionary):
	if not is_inside_tree():
		return
	if multiplayer != null and multiplayer.has_multiplayer_peer():
		var sender: int = multiplayer.get_remote_sender_id()
		if sender != 0 and sender != 1:
			return
	player_order_by_seat = _mpgm_normalize_seat_map(_player_order)
	update_player_list()

	if lobby_handler != null and is_instance_valid(lobby_handler) and not lobby_handler.active:
		lobby_handler.set_active(true)

	if multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		fade_loading_screen()


func _on_join_allowed(reconnect: bool, game_in_progress: bool, _debug_only: bool):
	if game_in_progress and not reconnect:
		update_player_list()
		if lobby_handler != null and is_instance_valid(lobby_handler):
			lobby_handler.set_active(false)
		fade_loading_screen()
		hide_scene_roots()
		if reconnect_handler != null and is_instance_valid(reconnect_handler):
			reconnect_handler.set_active(true)
		if NetworkManager != null and multiplayer != null and multiplayer.has_multiplayer_peer():
			NetworkManager.add_player_to_join_queue_rpc.rpc_id(1, multiplayer.get_unique_id())
		if GameManager != null and GameManager.is_using_controller and reconnect_handler != null and is_instance_valid(reconnect_handler):
			if reconnect_handler.cancel_button != null:
				reconnect_handler.cancel_button.grab_focus()
		return
	super(reconnect, game_in_progress, _debug_only)
