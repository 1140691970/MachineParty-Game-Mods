extends "res://modules/multiplayer_lobby/components/lobby_handler/lobby_handler.gd"

## MPGM Override for lobby_handler.gd
## Keeps seat indices strictly aligned with `_player_list`, expands 3D seats on demand,
## diff-caches per-seat character customization (avoiding redundant hat/glasses/suit
## rebuilds on every lobby refresh), and disables processing on hidden empty slots.

var _mpgm_seat_appearance_sig: Dictionary = {}


func _mpgm_ensure_seats_for_list(needed_slots: int) -> void:
	if needed_slots <= players.size():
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
		mp_node.call("ensure_lobby_seats_ready", owner_lobby, needed_slots)


func _mpgm_set_slot_active(slot: Node, active_flag: bool) -> void:
	if slot == null or not is_instance_valid(slot):
		return
	if slot is Node3D:
		(slot as Node3D).visible = active_flag
	slot.process_mode = Node.PROCESS_MODE_INHERIT if active_flag else Node.PROCESS_MODE_DISABLED


func update_player_list(_player_list: Array):
	if NetworkManager == null or not NetworkManager.active_backend:
		clear_player_list()
		_mpgm_seat_appearance_sig.clear()
		return

	var highest_occupied: int = 0
	var cp: Dictionary = NetworkManager.active_backend.connected_players as Dictionary
	for seat_idx in range(_player_list.size()):
		var nid: int = int(_player_list[seat_idx])
		if nid >= 0 and cp.has(nid):
			var info = cp[nid]
			if not (info is Dictionary and bool((info as Dictionary).get("debug", false))):
				highest_occupied = seat_idx + 1

	_mpgm_ensure_seats_for_list(maxi(4, highest_occupied))

	if is_instance_valid(debug_player_label):
		debug_player_label.text = ""
	var debug_player_text: PackedStringArray = PackedStringArray()
	var active_seats: Dictionary = {}

	for seat_idx in range(_player_list.size()):
		var network_id: int = int(_player_list[seat_idx])
		if network_id < 0 or not cp.has(network_id):
			continue

		var player_info = cp[network_id]
		if player_info is Dictionary and bool((player_info as Dictionary).get("debug", false)):
			debug_player_text.append(str((player_info as Dictionary).get("name", "error")))
			continue

		if seat_idx >= players.size():
			continue

		active_seats[seat_idx] = true
		var customization_data = player_info.get("customization", null) if player_info is Dictionary else player_info.customization
		var hat_str: String = ""
		var glasses_str: String = ""
		var suit_str: String = ""
		var has_cust: bool = customization_data is Array and (customization_data as Array).size() >= 3
		if has_cust:
			hat_str = str(customization_data[0])
			glasses_str = str(customization_data[1])
			suit_str = str(customization_data[2])

		var appearance_sig: String = "%d|%s|%s|%s" % [network_id, hat_str, glasses_str, suit_str]
		if has_cust and str(_mpgm_seat_appearance_sig.get(seat_idx, "")) != appearance_sig:
			if seat_idx < customization_assigners.size() and is_instance_valid(customization_assigners[seat_idx]):
				customization_assigners[seat_idx].assign_hat(hat_str)
				customization_assigners[seat_idx].assign_glasses(glasses_str)
				customization_assigners[seat_idx].assign_suit_color(suit_str)
				_mpgm_seat_appearance_sig[seat_idx] = appearance_sig

		var player_name: String = str(player_info.get("name", "")) if player_info is Dictionary else str(player_info.name)
		player_name = player_name.left(14)
		if player_name.length() == 14:
			player_name += "-"
		if seat_idx < nametags.size() and is_instance_valid(nametags[seat_idx]):
			if nametags[seat_idx].text != player_name:
				nametags[seat_idx].text = player_name

		_mpgm_set_slot_active(players[seat_idx], true)

	for seat_idx in range(players.size()):
		if not active_seats.has(seat_idx):
			var bot_seats: Dictionary = _mpgm_get_bot_seats()
			if bot_seats.has(seat_idx):
				continue
			_mpgm_set_slot_active(players[seat_idx], false)
			_mpgm_seat_appearance_sig.erase(seat_idx)
			if seat_idx < nametags.size() and is_instance_valid(nametags[seat_idx]) and "text" in nametags[seat_idx]:
				if nametags[seat_idx].text != "":
					nametags[seat_idx].text = ""

	if is_instance_valid(debug_player_label):
		debug_player_label.text = ", ".join(debug_player_text)

	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server() and is_instance_valid(start_button):
		var non_debug_humans: int = 0
		for pid in cp.keys():
			var info = cp[pid]
			if info is Dictionary and bool((info as Dictionary).get("debug", false)):
				continue
			non_debug_humans += 1
		var total_participants: int = non_debug_humans + _mpgm_get_bot_count()
		start_button.disabled = total_participants <= 1

		if allow_single_player:
			start_button.disabled = false

		if Globals.allow_singleplayer:
			start_button.disabled = false

		if start_button.disabled:
			start_button.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_DISABLED
		else:
			start_button.focus_behavior_recursive = Control.FOCUS_BEHAVIOR_INHERITED


func _mpgm_get_bots_node():
	if not Engine.has_meta(&"mpgm_bots"):
		return null
	var bm = Engine.get_meta(&"mpgm_bots")
	if bm is Dictionary:
		var n = (bm as Dictionary).get("node", null)
		if is_instance_valid(n):
			return n
	return null


func _mpgm_get_bot_count() -> int:
	var bots_node = _mpgm_get_bots_node()
	if bots_node != null and bots_node.has_method("get_bot_count"):
		return int(bots_node.call("get_bot_count"))
	if Engine.has_meta(&"mpgm_bots"):
		var bm = Engine.get_meta(&"mpgm_bots")
		if bm is Dictionary and (bm as Dictionary).get("bots") is Dictionary:
			return ((bm as Dictionary).get("bots") as Dictionary).size()
	return 0


func _mpgm_get_bot_seats() -> Dictionary:
	var bots_node = _mpgm_get_bots_node()
	if bots_node != null and bots_node.has_method("get_occupied_bot_seats"):
		var res = bots_node.call("get_occupied_bot_seats")
		if res is Dictionary:
			return res as Dictionary
	return {}
