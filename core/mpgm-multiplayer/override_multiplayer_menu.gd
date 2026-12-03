extends "res://modules/multiplayer_lobby/multiplayer_menu.gd"

## MPGM Override for multiplayer_menu.gd
## Expands `player_order_by_seat` to 2-12P (default 12) for ENet/debug lobbies,
## preserves all 12 seats across host creation, join, and peer sync, and cleans
## disconnected peers so seats never leak across reconnects.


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
	player_order_by_seat = _mpgm_normalize_seat_map(player_order_by_seat)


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
	if NetworkManager != null and NetworkManager.has_signal("on_peer_disconnected"):
		if not NetworkManager.on_peer_disconnected.is_connected(_mpgm_on_peer_disconnected):
			NetworkManager.on_peer_disconnected.connect(_mpgm_on_peer_disconnected)


func _exit_tree() -> void:
	if NetworkManager != null and NetworkManager.has_signal("on_peer_disconnected"):
		if NetworkManager.on_peer_disconnected.is_connected(_mpgm_on_peer_disconnected):
			NetworkManager.on_peer_disconnected.disconnect(_mpgm_on_peer_disconnected)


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


func update_player_list():
	if not is_inside_tree() or NetworkManager == null or not NetworkManager.active_backend:
		return

	_mpgm_ensure_seat_map()
	_mpgm_ensure_seats_ready()

	var ordered: Array = []
	for i in range(player_order_by_seat.size()):
		ordered.append(int(player_order_by_seat.get(i, -1)))
	if lobby_handler != null and is_instance_valid(lobby_handler):
		lobby_handler.update_player_list(ordered)


func _on_host_button_pressed():
	NetworkManager.start_host(debug_lobby_handler.name_entry.text)
	player_order_by_seat = _mpgm_build_seat_map(1)
	if multiplayer != null and multiplayer.has_multiplayer_peer():
		player_list_updated_rpc.rpc(player_order_by_seat)


func _on_server_created():
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_mpgm_ensure_seat_map()
		if int(player_order_by_seat.get(0, -1)) < 0:
			player_order_by_seat[0] = 1
	super()


func _on_peer_connected(_network_id: int):
	super(_network_id)
	if is_inside_tree():
		update_player_list()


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

	if loading_overlay != null and is_instance_valid(loading_overlay):
		loading_overlay.visible = false
