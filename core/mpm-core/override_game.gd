extends "res://scripts/scenes/game/game.gd"

## Multi-Minigame Coexistence Hub Override for res://scripts/scenes/game/game.gd
## Integrates all mods registered in Engine meta `_mpm_custom_minigames`
## into Official Default, Custom Playlist, and Arcade random minigame pools.


var _mpm_uncommitted_scores_pending: bool = false


static func _get_custom_minigames() -> Dictionary:
	var raw = Engine.get_meta("_mpm_custom_minigames", {})
	if raw is Dictionary:
		return raw
	return {}


static func _sorted_custom_slots(custom_map: Dictionary) -> Array:
	var slots: Array = []
	for raw_key in custom_map.keys():
		slots.append(int(raw_key))
	slots.sort()
	return slots


static func _slot_debug_name(slot_id: int, custom_map: Dictionary) -> String:
	var enum_keys: Array = Globals.MinigameIdentifier.keys()
	if slot_id >= 0 and slot_id < enum_keys.size():
		return str(enum_keys[slot_id])
	if custom_map.has(slot_id):
		var spec = custom_map[slot_id]
		if spec is Dictionary:
			return str(spec.get("mod_id", str(slot_id)))
	return str(slot_id)


static func _evaluate_slot(slot_id: int, custom_map: Dictionary) -> Dictionary:
	if not custom_map.has(slot_id):
		return {"eligible": true, "hard_blocked": false}
	var spec_raw = custom_map[slot_id]
	if not (spec_raw is Dictionary):
		return {"eligible": true, "hard_blocked": false}
	if not Engine.has_meta(&"mpm_core"):
		return {"eligible": true, "hard_blocked": false}
	var core_raw = Engine.get_meta(&"mpm_core")
	if not (core_raw is Dictionary):
		return {"eligible": true, "hard_blocked": false}
	var sdk = (core_raw as Dictionary).get("minigame_sdk", null)
	if sdk == null or not sdk.has_method("evaluate_minigame_eligibility"):
		return {"eligible": true, "hard_blocked": false}
	var res = sdk.evaluate_minigame_eligibility(spec_raw as Dictionary, {"is_local": false})
	if res is Dictionary:
		return res as Dictionary
	return {"eligible": true, "hard_blocked": false}


static func _is_slot_eligible(slot_id: int, custom_map: Dictionary) -> bool:
	return bool(_evaluate_slot(slot_id, custom_map).get("eligible", true))


static func _is_slot_hard_blocked(slot_id: int, custom_map: Dictionary) -> bool:
	return bool(_evaluate_slot(slot_id, custom_map).get("hard_blocked", false))


static func _maybe_restore_saved_custom_playlist(custom_map: Dictionary) -> void:
	if not GameManager.custom_game or GameManager.arcade_game:
		return
	if not (&"playlist_save_path" in Globals):
		return
	var save_path: String = str(Globals.get(&"playlist_save_path"))
	if save_path.is_empty():
		return
	if not Engine.has_meta(&"mpm_core"):
		return
	var core_raw = Engine.get_meta(&"mpm_core")
	if not (core_raw is Dictionary):
		return
	var sdk = (core_raw as Dictionary).get("minigame_sdk", null)
	if sdk == null:
		return
	var restored: Array = []
	if sdk.has_method("restore_custom_playlist_sidecar_state"):
		var state = sdk.restore_custom_playlist_sidecar_state(custom_map, save_path, Globals.MinigameIdentifier.values())
		if not (state is Dictionary) or not bool((state as Dictionary).get("matched", false)):
			return
		var entries_raw = (state as Dictionary).get("entries", [])
		if entries_raw is Array:
			restored = entries_raw as Array
	elif sdk.has_method("restore_custom_playlist_sidecar"):
		restored = sdk.restore_custom_playlist_sidecar(custom_map, save_path, Globals.MinigameIdentifier.values())
		if restored.is_empty():
			return
	else:
		return
	Globals.session_playlist.clear()
	for entry in restored:
		if entry is Dictionary:
			var d: Dictionary = entry as Dictionary
			Globals.session_playlist.append(MinigameListResource.create(int(d["gid"]), int(d["r"])))


func generate_session_playlist() -> void:
	var custom_map: Dictionary = _get_custom_minigames()
	var custom_slots: Array = _sorted_custom_slots(custom_map)
	var minigames_shuffled: Array[Globals.MinigameIdentifier] = []
	session_minigame_rounds.clear()

	if GameManager.custom_game:
		_maybe_restore_saved_custom_playlist(custom_map)
		if Globals.session_playlist.is_empty():
			for mlr in Globals.default_playlist:
				Globals.session_playlist.append(mlr)

		if GameManager.arcade_game:
			var arcade_games_count: int = 10
			var all_allowed_minigame_identifiers: Array = Globals.CustomMinigamesWhitelist.duplicate(true)
			for slot_id in custom_slots:
				if not _is_slot_eligible(slot_id, custom_map):
					continue
				if not all_allowed_minigame_identifiers.has(slot_id):
					all_allowed_minigame_identifiers.append(slot_id)
			all_allowed_minigame_identifiers.shuffle()

			var count: int = min(arcade_games_count, all_allowed_minigame_identifiers.size())
			for i in count:
				var identifier: Globals.MinigameIdentifier = all_allowed_minigame_identifiers[i]
				minigames_shuffled.append(identifier)
				session_minigame_rounds[identifier] = randi_range(1, 2)
		else:
			for game in Globals.session_playlist:
				var gid: int = int(game.game_identifier)
				if not Globals.CustomMinigamesWhitelist.has(game.game_identifier) and not custom_map.has(gid):
					continue
				if custom_map.has(gid) and not _is_slot_eligible(gid, custom_map):
					continue
				minigames_shuffled.append(game.game_identifier)
				session_minigame_rounds[game.game_identifier] = max(game.total_rounds, 1)

			if GameManager.custom_shuffled:
				minigames_shuffled.shuffle()
	else:
		Globals.session_playlist.clear()
		var present_slots: Dictionary = {}
		for mlr in Globals.default_playlist:
			Globals.session_playlist.append(mlr)
			present_slots[int(mlr.game_identifier)] = true

		for slot_id in custom_slots:
			if not present_slots.has(slot_id):
				var spec = custom_map[slot_id]
				var default_rounds: int = 1
				if spec is Dictionary:
					default_rounds = max(1, int(spec.get("default_rounds", 1)))
				var fallback_mlr := MinigameListResource.create(slot_id, default_rounds)
				Globals.session_playlist.append(fallback_mlr)
				present_slots[slot_id] = true

		for game in Globals.session_playlist:
			var gid: int = int(game.game_identifier)
			if custom_map.has(gid) and not _is_slot_eligible(gid, custom_map):
				continue
			minigames_shuffled.append(game.game_identifier)
			session_minigame_rounds[game.game_identifier] = max(game.total_rounds, 1)

	if minigames_shuffled.is_empty():
		for mlr in Globals.default_playlist:
			var gid: int = int(mlr.game_identifier)
			if custom_map.has(gid) and not _is_slot_eligible(gid, custom_map):
				continue
			minigames_shuffled.append(mlr.game_identifier)
			session_minigame_rounds[mlr.game_identifier] = max(mlr.total_rounds, 1)

	if not debug_no_shuffle:
		minigames_shuffled.shuffle()

	total_games_count = minigames_shuffled.size()

	for game in minigames_shuffled:
		print("Generating session playlist with: ", _slot_debug_name(int(game), custom_map))

	session_minigame_list = minigames_shuffled


func load_minigame(minigame_identifier: Globals.MinigameIdentifier, _is_round: bool, _total_rounds: int = -1):
	if multiplayer.is_server() and not _is_round:
		_mpm_uncommitted_scores_pending = false
	var custom_map: Dictionary = _get_custom_minigames()
	var slot_id: int = int(minigame_identifier)
	if slot_id >= 1000 and not custom_map.has(slot_id) and not Globals.MinigamePaths.has(minigame_identifier):
		push_error("[mpm-core] Missing custom minigame mod for dynamic slot %d; verify all peers have matching mod versions." % slot_id)
		return
	if not custom_map.has(slot_id) or Globals.MinigamePaths.has(minigame_identifier):
		return await super(minigame_identifier, _is_round, _total_rounds)

	var spec: Dictionary = custom_map[slot_id]
	if multiplayer.is_server() and _is_slot_hard_blocked(slot_id, custom_map):
		push_error("[mpm-core] Refusing to start hard-blocked custom slot %d (requires Team Party 2-4 teams)." % slot_id)
		return
	var minigame_scene: PackedScene = spec.get("packed_scene", null) as PackedScene
	if minigame_scene == null:
		var scene_path: String = str(spec.get("scene_path", ""))
		if not scene_path.is_empty():
			minigame_scene = load(scene_path) as PackedScene
	if minigame_scene == null:
		return await super(minigame_identifier, _is_round, _total_rounds)

	var mp8_has_load_serial: bool = "_mp8_load_serial" in self
	var mp8_load_serial: int = 0
	if mp8_has_load_serial:
		mp8_load_serial = int(get("_mp8_load_serial")) + 1
		set("_mp8_load_serial", mp8_load_serial)
	if has_method("_mp8_round_close"):
		call("_mp8_round_close", "load")

	Globals.current_minigame_identifier = minigame_identifier
	if multiplayer.is_server():
		if _total_rounds >= 0:
			session_current_minigame_round = 1
			session_current_minigame_max_rounds = _total_rounds
		DecalManager.clear_rpc.rpc()
		PropManager.clear_rpc.rpc()

	if is_instance_valid(minigame):
		var prev_minigame = minigame
		minigame = null
		if prev_minigame.minigame_loaded.is_connected(_on_minigame_loaded):
			prev_minigame.minigame_loaded.disconnect(_on_minigame_loaded)
		if prev_minigame.minigame_ready.is_connected(_on_minigame_ready):
			prev_minigame.minigame_ready.disconnect(_on_minigame_ready)
		if multiplayer.is_server():
			if not prev_minigame.is_queued_for_deletion():
				prev_minigame.cleanup_rpc.rpc()
				await get_tree().create_timer(1.0).timeout
				if mp8_has_load_serial and mp8_load_serial != int(get("_mp8_load_serial")):
					return
		else:
			if not prev_minigame.is_queued_for_deletion():
				prev_minigame.cleanup()
				prev_minigame.queue_free()
			if is_instance_valid(prev_minigame) and prev_minigame.get_parent() != null:
				prev_minigame.get_parent().remove_child(prev_minigame)

	var minigame_instance = minigame_scene.instantiate()
	minigame = minigame_instance
	if multiplayer.is_server() and has_method("_mp8_round_open"):
		call("_mp8_round_open", slot_id)

	minigame.host_loaded.connect(_on_host_minigame_loaded)
	minigame.minigame_loaded.connect(_on_minigame_loaded)
	minigame.minigame_ready.connect(_on_minigame_ready)

	if multiplayer.is_server():
		minigame.player_scored.connect(_on_minigame_player_scored)
		minigame.player_scores_finalized.connect(_on_minigame_player_score_finalized)

	if NetworkManager.active_backend.self_data.get("debug", false):
		minigame.debug_player_specifics_initialized.connect(
			_on_debug_specifics_initialized, CONNECT_ONE_SHOT
		)
		minigame.before_player_marker_show.connect(func():
			debug_player_handler.update_ui_visibility()
		)

	for ch in minigame_parent.get_children():
		if is_instance_valid(ch) and ch.is_queued_for_deletion():
			minigame_parent.remove_child(ch)

	GameManager.minigame_loaded.emit(minigame_identifier)
	GameManager.current_minigame_identifier = minigame_identifier
	minigame_parent.add_child(minigame_instance, true)

	if has_method("_mp8_vote_refresh_ui"):
		call("_mp8_vote_refresh_ui")
	if multiplayer.is_server() and has_method("_mp8_vote_broadcast") and has_method("_mp8_vote_roster"):
		var mp8_roster = call("_mp8_vote_roster")
		var mp8_need: int = int((mp8_roster as Dictionary).size() / 2) + 1 if mp8_roster is Dictionary else 1
		call("_mp8_vote_broadcast", mp8_need)


func _on_minigame_player_score_finalized(player_scores):
	super(player_scores)
	if multiplayer.is_server() and not is_current_game_cutscene() and is_instance_valid(minigame) and bool(minigame.get_meta(&"_mpm_celebration_scores_pending", false)) and player_scores is Dictionary and not player_scores.is_empty():
		_mpm_uncommitted_scores_pending = true


func update_scores(more_rounds: bool):
	super(more_rounds)
	if not more_rounds:
		_mpm_uncommitted_scores_pending = false
		if is_instance_valid(minigame):
			minigame.set_meta(&"_mpm_celebration_scores_pending", false)


func clear_game_scores():
	super()
	_mpm_uncommitted_scores_pending = false


func _on_peer_disconnected(_network_id: int):
	if not is_viewing_final_credits and multiplayer.is_server() and _mpm_uncommitted_scores_pending:
		var pending_round: int = int(round_score_by_network_id.get(_network_id, 0))
		var pending_game: int = int(game_score_by_network_id.get(_network_id, 0))
		var pending_total: int = pending_round + pending_game
		if pending_total != 0 and not is_current_game_cutscene():
			total_score_by_network_id[_network_id] = int(total_score_by_network_id.get(_network_id, 0)) + pending_total
			round_score_by_network_id[_network_id] = 0
			game_score_by_network_id[_network_id] = 0
	super(_network_id)
