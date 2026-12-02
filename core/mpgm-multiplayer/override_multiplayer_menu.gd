extends "res://modules/multiplayer_lobby/multiplayer_menu.gd"

## MPGM Override for multiplayer_menu.gd
## Expands `player_order_by_seat` to 2-16P (default 16) for ENet/debug lobbies
## and preserves all 16 seats across host creation, join, and peer sync.


func _mpgm_target_seats() -> int:
	var cap: int = 16
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary and meta.has("max_players"):
			cap = int(meta["max_players"])
	if NetworkManager != null and "max_player_count" in NetworkManager:
		cap = maxi(cap, int(NetworkManager.max_player_count))
	return clampi(cap, 4, 16)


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
		if ik >= target and ik < 16:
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


func update_player_list():
	if not NetworkManager.active_backend:
		return

	_mpgm_ensure_seat_map()
	_mpgm_ensure_seats_ready()

	var ordered: Array = []
	for i in range(player_order_by_seat.size()):
		ordered.append(int(player_order_by_seat.get(i, -1)))
	lobby_handler.update_player_list(ordered)


func _on_host_button_pressed():
	NetworkManager.start_host(debug_lobby_handler.name_entry.text)
	player_order_by_seat = _mpgm_build_seat_map(1)
	player_list_updated_rpc.rpc(player_order_by_seat)


func _on_server_created():
	if multiplayer and multiplayer.is_server():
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
	_mpgm_ensure_seat_map()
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
	player_order_by_seat = _mpgm_normalize_seat_map(_player_order)
	update_player_list()

	if not lobby_handler.active:
		lobby_handler.set_active(true)

	loading_overlay.visible = false
