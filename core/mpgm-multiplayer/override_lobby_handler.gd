extends "res://modules/multiplayer_lobby/components/lobby_handler/lobby_handler.gd"

## MPGM Override for lobby_handler.gd
## Keeps seat indices strictly aligned with `_player_list` (even if peer info arrives
## slightly after `player_list_updated_rpc`), ensures 3D seats are expanded before
## rendering, clears unused nametags, and prevents index overflow across 2-16 players.


func _mpgm_ensure_seats_for_list(list_size: int) -> void:
	if list_size <= players.size():
		return
	if not Engine.has_meta(&"mpgm_multiplayer"):
		return
	var meta = Engine.get_meta(&"mpgm_multiplayer")
	if not (meta is Dictionary):
		return
	var mp_node = (meta as Dictionary).get("node", null)
	if mp_node == null or not is_instance_valid(mp_node):
		return
	var owner_lobby: Node = get_parent()
	while owner_lobby != null and not ("lobby_handler" in owner_lobby):
		owner_lobby = owner_lobby.get_parent()
	if owner_lobby != null and mp_node.has_method("ensure_lobby_seats_ready"):
		mp_node.call("ensure_lobby_seats_ready", owner_lobby)


func update_player_list(_player_list: Array):
	clear_player_list()

	for p in players:
		if p != null and is_instance_valid(p):
			p.visible = false
	for nt in nametags:
		if nt != null and is_instance_valid(nt) and "text" in nt:
			nt.text = ""

	if not NetworkManager.active_backend:
		return

	_mpgm_ensure_seats_for_list(_player_list.size())

	if is_instance_valid(debug_player_label):
		debug_player_label.text = ""
	var debug_player_text: PackedStringArray = PackedStringArray()

	for seat_idx in range(_player_list.size()):
		var network_id: int = int(_player_list[seat_idx])
		if network_id < 0:
			continue

		if not NetworkManager.active_backend.connected_players.has(network_id):
			continue

		var player_info = NetworkManager.active_backend.connected_players[network_id]
		if player_info is Dictionary and bool((player_info as Dictionary).get("debug", false)):
			debug_player_text.append(str((player_info as Dictionary).get("name", "error")))
			continue

		if seat_idx >= players.size():
			continue

		if seat_idx < customization_assigners.size() and is_instance_valid(customization_assigners[seat_idx]):
			var customization_data = player_info.get("customization", null) if player_info is Dictionary else player_info.customization
			if customization_data is Array and (customization_data as Array).size() >= 3:
				customization_assigners[seat_idx].assign_hat(str(customization_data[0]))
				customization_assigners[seat_idx].assign_glasses(str(customization_data[1]))
				customization_assigners[seat_idx].assign_suit_color(str(customization_data[2]))

		var player_name: String = str(player_info.get("name", "")) if player_info is Dictionary else str(player_info.name)
		player_name = player_name.left(14)
		if player_name.length() == 14:
			player_name += "-"
		if seat_idx < nametags.size() and is_instance_valid(nametags[seat_idx]):
			nametags[seat_idx].text = player_name

		if is_instance_valid(players[seat_idx]):
			players[seat_idx].visible = true

	if is_instance_valid(debug_player_label):
		debug_player_label.text = ", ".join(debug_player_text)

	if multiplayer and multiplayer.is_server():
		start_button.disabled = NetworkManager.active_backend.connected_players.size() <= 1

		if allow_single_player:
			start_button.disabled = false

		if Globals.allow_singleplayer:
			start_button.disabled = false

		if start_button.disabled:
			start_button.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		else:
			start_button.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED
