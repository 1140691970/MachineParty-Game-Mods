extends "res://scenes/lobby/scripts/lobby_scene.gd"

## MPGM Override for lobby_scene.gd
## Expands `player_order_by_seat` to the configured 2-16P capacity (default 16),
## preserves all 16 seats in `start_host()`, `player_joined_lobby_rpc()`, and
## `player_list_updated_rpc()`, ensures 3D lobby seats exist before rendering,
## and refreshes the seat view whenever peer info finishes arriving.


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
	var rebuilt: Dictionary[int, int] = _mpgm_normalize_seat_map(player_order_by_seat)
	player_order_by_seat = rebuilt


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


func setup_network_signals():
	super()
	if NetworkManager != null and NetworkManager.has_signal("on_peer_connected"):
		if not NetworkManager.on_peer_connected.is_connected(_mpgm_on_peer_connected):
			NetworkManager.on_peer_connected.connect(_mpgm_on_peer_connected)


func _mpgm_on_peer_connected(_network_id: int) -> void:
	if is_inside_tree():
		update_player_list()


func start_host():
	hide_scene_roots()

	NetworkManager.on_server_created.connect(func():
		player_order_by_seat = _mpgm_build_seat_map(1)
		player_list_updated_rpc.rpc(player_order_by_seat)
		fade_loading_screen()
	)

	NetworkManager.active_backend_type = NetworkManager.NetworkBackendType.Steam
	NetworkManager.start_host("steam host")


func update_player_list():
	if not NetworkManager.active_backend:
		return

	_mpgm_ensure_seat_map()
	_mpgm_ensure_seats_ready()

	var ordered: Array = []
	var target: int = player_order_by_seat.size()
	for i in range(target):
		ordered.append(int(player_order_by_seat.get(i, -1)))
	lobby_handler.update_player_list(ordered)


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

	if not multiplayer.is_server():
		fade_loading_screen()
