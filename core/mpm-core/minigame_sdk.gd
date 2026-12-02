extends RefCounted

## MPM Core Minigame SDK — declarative minigame registration & dynamic Hub v2 slot allocation (>= 1000).

const DYNAMIC_SLOT_BASE := 1000
const DYNAMIC_SLOT_SPAN := 2000000000
const CUSTOM_PLAYLIST_SIDECAR := "mpm_custom_playlist.json"

var _event_bus = null
var _locale = null


func _init(bus = null, locale_helper = null) -> void:
	_event_bus = bus
	_locale = locale_helper


func _get_custom_map(loader = null) -> Dictionary:
	var dict: Dictionary = {}
	if loader != null and loader.has_method("registry"):
		var raw = loader.registry("custom_minigames")
		if raw is Dictionary:
			dict = raw
	elif Engine.has_meta("_mpm_custom_minigames"):
		var existing = Engine.get_meta("_mpm_custom_minigames")
		if existing is Dictionary:
			dict = existing
	Engine.set_meta("_mpm_custom_minigames", dict)
	return dict


func _get_hub(loader = null) -> Dictionary:
	var dict: Dictionary = {}
	if loader != null and loader.has_method("registry"):
		var raw = loader.registry("custom_minigames_hub")
		if raw is Dictionary:
			dict = raw
	elif Engine.has_meta("_mpm_custom_minigames_hub"):
		var existing = Engine.get_meta("_mpm_custom_minigames_hub")
		if existing is Dictionary:
			dict = existing
	if not dict.has("dynamic_slots") or not (dict["dynamic_slots"] is Dictionary):
		dict["dynamic_slots"] = {}
	Engine.set_meta("_mpm_custom_minigames_hub", dict)
	return dict


static func _stable_slot_for_mod_id(mod_id: String) -> int:
	var h: int = 2166136261
	var bytes: PackedByteArray = mod_id.to_utf8_buffer()
	for b in bytes:
		h = int((h ^ int(b)) * 16777619) & 0x7FFFFFFF
	return DYNAMIC_SLOT_BASE + (h % DYNAMIC_SLOT_SPAN)


func allocate_slot(mod_id: String, preferred_slot: int = -1, loader = null) -> int:
	if preferred_slot > 0:
		return preferred_slot
	var custom_map: Dictionary = _get_custom_map(loader)
	var hub: Dictionary = _get_hub(loader)
	var dynamic_slots: Dictionary = hub["dynamic_slots"] as Dictionary
	if dynamic_slots.has(mod_id):
		return int(dynamic_slots[mod_id])
	var used: Dictionary = {}
	for k in custom_map.keys():
		used[int(k)] = true
	for v in dynamic_slots.values():
		used[int(v)] = true
	var candidate: int = _stable_slot_for_mod_id(mod_id)
	while used.has(candidate):
		candidate = DYNAMIC_SLOT_BASE + ((candidate - DYNAMIC_SLOT_BASE + 1) % DYNAMIC_SLOT_SPAN)
	dynamic_slots[mod_id] = candidate
	return candidate


func register_minigame(spec: Dictionary, loader = null) -> Dictionary:
	var mod_id: String = str(spec.get("mod_id", "")).strip_edges()
	if mod_id.is_empty():
		return {"ok": false, "error": "missing_mod_id"}
	var custom_map: Dictionary = _get_custom_map(loader)
	var preferred: int = int(spec.get("slot_id", -1))
	var slot_id: int = allocate_slot(mod_id, preferred, loader)

	var entry: Dictionary = spec.duplicate()
	entry["mod_id"] = mod_id
	entry["slot_id"] = slot_id
	if not entry.has("scene_path"):
		entry["scene_path"] = ""
	if not entry.has("packed_scene"):
		entry["packed_scene"] = null
	if not entry.has("icon_texture"):
		entry["icon_texture"] = null
	if not entry.has("default_rounds"):
		entry["default_rounds"] = 1
	if not entry.has("display_name"):
		entry["display_name"] = mod_id
	if not entry.has("brief_content"):
		entry["brief_content"] = ""
	if not entry.has("controls_data"):
		entry["controls_data"] = []
	var normalized_adm: Dictionary = normalize_admission(entry)
	entry["admission"] = {
		"mode_support": normalized_adm["mode_support"],
		"auto_temp_teams": normalized_adm["auto_temp_teams"],
		"auto_ffa_fallback": normalized_adm["auto_ffa_fallback"],
		"min_teams": normalized_adm["min_teams"],
		"max_teams": normalized_adm["max_teams"],
		"min_total_players": normalized_adm["min_total_players"],
		"min_players_per_team": normalized_adm["min_players_per_team"],
		"allow_local_couch": normalized_adm["allow_local_couch"],
		"custom_check": normalized_adm["custom_check"],
		"_has_explicit_team_bounds": normalized_adm["_has_explicit_team_bounds"],
		"_has_explicit_per_team": normalized_adm["_has_explicit_per_team"],
	}

	custom_map[slot_id] = entry
	if _event_bus != null and _event_bus.has_method("emit_event"):
		_event_bus.emit_event("mpm_core.minigame_registered", {"mod_id": mod_id, "slot_id": slot_id})
	return {"ok": true, "slot_id": slot_id, "entry": entry}


func unregister_minigame(mod_id: String, loader = null) -> bool:
	var custom_map: Dictionary = _get_custom_map(loader)
	var hub: Dictionary = _get_hub(loader)
	var dynamic_slots: Dictionary = hub["dynamic_slots"] as Dictionary
	var removed := false
	var to_erase: Array = []
	for key in custom_map.keys():
		var item = custom_map[key]
		if item is Dictionary and str((item as Dictionary).get("mod_id", "")) == mod_id:
			to_erase.append(key)
	for key in to_erase:
		custom_map.erase(key)
		removed = true
	if dynamic_slots.has(mod_id):
		dynamic_slots.erase(mod_id)
		removed = true
	if removed and _event_bus != null and _event_bus.has_method("emit_event"):
		_event_bus.emit_event("mpm_core.minigame_unregistered", {"mod_id": mod_id})
	return removed


func list_minigames(loader = null) -> Array:
	var custom_map: Dictionary = _get_custom_map(loader)
	var slots: Array = []
	for k in custom_map.keys():
		slots.append(int(k))
	slots.sort()
	var out: Array = []
	for slot_id in slots:
		out.append(custom_map[slot_id])
	return out


func normalize_admission(spec: Dictionary) -> Dictionary:
	var raw_val = spec.get("admission", {})
	var raw: Dictionary = raw_val if raw_val is Dictionary else {}
	var mode_support: String = str(raw.get("mode_support", "both")).strip_edges().to_lower()
	if mode_support != "team_only" and mode_support != "ffa_only":
		mode_support = "both"
	var auto_temp_teams: bool = bool(raw.get("auto_temp_teams", false))
	var auto_ffa_fallback: bool = bool(raw.get("auto_ffa_fallback", false))
	var min_teams: int = max(2, int(raw.get("min_teams", 2)))
	var max_teams: int = max(min_teams, int(raw.get("max_teams", 4)))
	var min_total_players: int = max(0, int(raw.get("min_total_players", 0)))
	var min_players_per_team: int = max(1, int(raw.get("min_players_per_team", 1)))
	var allow_local_couch: bool = bool(raw.get("allow_local_couch", true))
	var custom_raw = raw.get("custom_check", Callable())
	var custom_check: Callable = custom_raw if custom_raw is Callable else Callable()
	var has_bounds: bool = bool(raw["_has_explicit_team_bounds"]) if raw.has("_has_explicit_team_bounds") else (raw.has("min_teams") or raw.has("max_teams"))
	var has_per_team: bool = bool(raw["_has_explicit_per_team"]) if raw.has("_has_explicit_per_team") else raw.has("min_players_per_team")
	return {
		"mode_support": mode_support,
		"auto_temp_teams": auto_temp_teams,
		"auto_ffa_fallback": auto_ffa_fallback,
		"min_teams": min_teams,
		"max_teams": max_teams,
		"min_total_players": min_total_players,
		"min_players_per_team": min_players_per_team,
		"allow_local_couch": allow_local_couch,
		"custom_check": custom_check,
		"_has_explicit_team_bounds": has_bounds,
		"_has_explicit_per_team": has_per_team,
	}


func _count_lobby_bots(root: Window) -> int:
	if root == null:
		return 0
	var direct := root.get_node_or_null("ModLoader/lobby-bots")
	if direct != null and is_instance_valid(direct):
		var raw_bots = direct.get("bots")
		if raw_bots is Dictionary:
			return (raw_bots as Dictionary).size()
	var queue: Array = [root]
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
				return (raw_bots as Dictionary).size()
			for ch in n.get_children():
				next_q.append(ch)
		queue = next_q
		depth += 1
	return 0


func _count_network_players(root: Window) -> int:
	if root == null:
		return -1
	var nm := root.get_node_or_null("NetworkManager")
	if nm == null or not is_instance_valid(nm) or not (&"active_backend" in nm):
		return -1
	var backend = nm.get(&"active_backend")
	if backend == null:
		return -1
	var connected = null
	if backend is Dictionary:
		connected = (backend as Dictionary).get("connected_players", null)
	elif backend is Object and is_instance_valid(backend) and (&"connected_players" in backend):
		connected = (backend as Object).get(&"connected_players")
	if connected is Dictionary:
		return (connected as Dictionary).size()
	return -1


func build_admission_context(overrides: Dictionary = {}) -> Dictionary:
	var is_local: bool = false
	if overrides.has("is_local"):
		is_local = bool(overrides["is_local"])
	else:
		var ml_local = Engine.get_main_loop()
		if ml_local is SceneTree and (ml_local as SceneTree).root != null:
			var gm = (ml_local as SceneTree).root.get_node_or_null("GameManager")
			if gm != null and (&"local_game" in gm):
				is_local = bool(gm.get(&"local_game"))
	var tp_meta: Dictionary = {}
	if Engine.has_meta(&"mpm_team_party"):
		var raw_tp = Engine.get_meta(&"mpm_team_party")
		if raw_tp is Dictionary:
			tp_meta = raw_tp as Dictionary
	var team_enabled: bool = false
	if overrides.has("team_enabled"):
		team_enabled = bool(overrides["team_enabled"])
	elif not is_local or bool(tp_meta.get("local_supported", false)):
		team_enabled = bool(tp_meta.get("enabled", false))
	var team_count: int = int(overrides.get("team_count", tp_meta.get("team_count", 0)))
	var teams_raw = overrides.get("teams", tp_meta.get("teams", {}))
	var teams: Dictionary = teams_raw if teams_raw is Dictionary else {}
	var total_players: int = -1
	if overrides.has("total_players") and int(overrides["total_players"]) >= 0:
		total_players = int(overrides["total_players"])
	else:
		var ml = Engine.get_main_loop()
		var root_win: Window = (ml as SceneTree).root if (ml is SceneTree) else null
		var presences_count: int = -1
		if root_win != null:
			var pm = root_win.get_node_or_null("PlayerManager")
			if pm != null and (&"player_presences" in pm):
				var presences = pm.get(&"player_presences")
				if presences is Dictionary:
					presences_count = (presences as Dictionary).size()
		var teams_count: int = teams.size() if not teams.is_empty() else -1
		if not is_local:
			var net_count: int = _count_network_players(root_win)
			var bot_count: int = _count_lobby_bots(root_win)
			var base_human: int = maxi(1, net_count) if bot_count > 0 else net_count
			var online_count: int = (maxi(0, base_human) + bot_count) if (net_count >= 0 or bot_count > 0) else -1
			if presences_count > 0 or online_count >= 0 or teams_count >= 0:
				total_players = maxi(presences_count, maxi(online_count, teams_count))
		else:
			if presences_count >= 0 or teams_count >= 0:
				total_players = maxi(presences_count, teams_count)
	return {
		"is_local": is_local,
		"team_enabled": team_enabled,
		"team_count": team_count,
		"teams": teams,
		"total_players": total_players,
	}


func evaluate_minigame_eligibility(spec: Dictionary, context: Dictionary = {}) -> Dictionary:
	var adm: Dictionary = normalize_admission(spec)
	var ctx: Dictionary = build_admission_context(context)
	var is_local: bool = bool(ctx["is_local"])
	var team_enabled: bool = bool(ctx["team_enabled"])
	var team_count: int = int(ctx["team_count"])
	var teams: Dictionary = ctx["teams"] as Dictionary
	var total_players: int = int(ctx["total_players"])
	var mode_support: String = str(adm["mode_support"])
	var auto_temp_teams: bool = bool(adm.get("auto_temp_teams", false))
	var auto_ffa_fallback: bool = bool(adm.get("auto_ffa_fallback", false))
	var min_teams: int = int(adm["min_teams"])
	var max_teams: int = int(adm["max_teams"])
	var min_total_players: int = int(adm["min_total_players"])
	var min_players_per_team: int = int(adm["min_players_per_team"])
	var has_explicit_bounds: bool = bool(adm.get("_has_explicit_team_bounds", false))
	var has_explicit_per_team: bool = bool(adm.get("_has_explicit_per_team", false))
	var enforce_bounds: bool = (mode_support == "team_only") or (has_explicit_bounds and not auto_ffa_fallback)
	var enforce_active_teams: bool = (mode_support == "team_only") or ((has_explicit_bounds or has_explicit_per_team) and not auto_ffa_fallback)
	var auto_temp_teams_active: bool = false

	if not bool(adm["allow_local_couch"]) and is_local:
		return {"eligible": false, "hard_blocked": true, "soft_warning": false, "reason_key": "local_unsupported", "auto_temp_teams_active": false, "admission": adm}
	if mode_support == "team_only" and not team_enabled:
		return {"eligible": false, "hard_blocked": true, "soft_warning": false, "reason_key": "needs_team_mode", "auto_temp_teams_active": false, "admission": adm}
	if mode_support == "ffa_only" and team_enabled:
		return {"eligible": false, "hard_blocked": true, "soft_warning": false, "reason_key": "ffa_only", "auto_temp_teams_active": false, "admission": adm}
	if team_enabled and enforce_bounds:
		if team_count < min_teams or team_count > max_teams:
			return {"eligible": false, "hard_blocked": true, "soft_warning": false, "reason_key": "team_count_out_of_range", "auto_temp_teams_active": false, "admission": adm}

	if min_total_players > 0 and total_players >= 0 and total_players < min_total_players:
		return {"eligible": false, "hard_blocked": false, "soft_warning": true, "reason_key": "needs_more_players", "auto_temp_teams_active": auto_temp_teams_active, "admission": adm}

	if team_enabled and enforce_active_teams and not auto_temp_teams_active:
		if not teams.is_empty() or total_players >= 0:
			var team_sizes: Dictionary = {}
			for raw_tid in teams.values():
				var tid: int = int(raw_tid)
				if tid >= 1 and tid <= team_count:
					team_sizes[tid] = int(team_sizes.get(tid, 0)) + 1
			var active_team_count: int = team_sizes.size()
			if active_team_count < min_teams:
				if auto_temp_teams:
					auto_temp_teams_active = true
				else:
					return {"eligible": false, "hard_blocked": false, "soft_warning": true, "reason_key": "needs_more_teams", "auto_temp_teams_active": false, "admission": adm}
			if not auto_temp_teams_active:
				var min_active_size: int = 999999
				for sz in team_sizes.values():
					min_active_size = min(min_active_size, int(sz))
				if min_players_per_team > 1 and min_active_size < min_players_per_team:
					if auto_temp_teams:
						auto_temp_teams_active = true
					else:
						return {"eligible": false, "hard_blocked": false, "soft_warning": true, "reason_key": "needs_more_per_team", "auto_temp_teams_active": false, "admission": adm}

	var custom_check: Callable = adm["custom_check"] as Callable
	if custom_check.is_valid():
		var res = custom_check.call(spec, ctx)
		if res is Dictionary:
			var d: Dictionary = res as Dictionary
			var ok: bool = bool(d.get("eligible", true))
			if not ok:
				return {
					"eligible": false,
					"hard_blocked": bool(d.get("hard_blocked", false)),
					"soft_warning": bool(d.get("soft_warning", not bool(d.get("hard_blocked", false)))),
					"reason_key": str(d.get("reason_key", "custom_blocked")),
					"auto_temp_teams_active": auto_temp_teams_active,
					"admission": adm,
				}
		elif res is bool and not bool(res):
			return {"eligible": false, "hard_blocked": true, "soft_warning": false, "reason_key": "custom_blocked", "auto_temp_teams_active": auto_temp_teams_active, "admission": adm}

	return {"eligible": true, "hard_blocked": false, "soft_warning": false, "reason_key": "", "auto_temp_teams_active": auto_temp_teams_active, "admission": adm}


func _pick_locale(en: String, cn: String, tw: String) -> String:
	if _locale != null and _locale.has_method("pick"):
		return str(_locale.call("pick", en, cn, tw))
	var low: String = TranslationServer.get_locale().to_lower()
	if low == "zht" or low.contains("tw") or low.contains("hk") or low.contains("hant") or low.contains("mo"):
		return tw
	if low.begins_with("zh") or low == "zhs":
		return cn
	return en


func format_admission_tag(result: Dictionary, spec: Dictionary = {}) -> String:
	if bool(result.get("eligible", true)):
		if bool(result.get("auto_temp_teams_active", false)):
			return _pick_locale("[Auto Teams]", "[自动分队]", "[自動分隊]")
		return ""
	var reason: String = str(result.get("reason_key", ""))
	var adm_raw = result.get("admission", normalize_admission(spec))
	var adm: Dictionary = adm_raw if adm_raw is Dictionary else normalize_admission(spec)
	var min_t: int = int(adm.get("min_teams", 2))
	var max_t: int = int(adm.get("max_teams", 4))
	var min_p: int = int(adm.get("min_total_players", 2))
	var min_per: int = int(adm.get("min_players_per_team", 1))
	match reason:
		"needs_team_mode":
			return _pick_locale("[Team Mode]", "[需组队]", "[需組隊]")
		"ffa_only":
			return _pick_locale("[Solo Only]", "[仅混战]", "[僅混戰]")
		"team_count_out_of_range":
			if min_t == max_t:
				return _pick_locale("[%d Teams Only]" % min_t, "[限 %d 队]" % min_t, "[限 %d 隊]" % min_t)
			return _pick_locale("[%d-%d Teams]" % [min_t, max_t], "[%d-%d 队]" % [min_t, max_t], "[%d-%d 隊]" % [min_t, max_t])
		"needs_more_players":
			return _pick_locale("[Need %d+ Players]" % min_p, "[需 %d+ 人]" % min_p, "[需 %d+ 人]" % min_p)
		"needs_more_teams":
			return _pick_locale("[Need %d+ Teams]" % min_t, "[需 %d+ 队]" % min_t, "[需 %d+ 隊]" % min_t)
		"needs_more_per_team":
			return _pick_locale("[Need %d+/Team]" % min_per, "[每队需≥%d人]" % min_per, "[每隊需≥%d人]" % min_per)
		"local_unsupported":
			return _pick_locale("[Online Only]", "[仅联机]", "[僅連線]")
		"custom_blocked":
			return _pick_locale("[Locked]", "[未满足条件]", "[未滿足條件]")
	return ""


func _sidecar_path(vanilla_save_path: String) -> String:
	if vanilla_save_path.is_empty():
		return ""
	return vanilla_save_path.get_base_dir().path_join(CUSTOM_PLAYLIST_SIDECAR)


func _read_vanilla_playlist_raw(vanilla_save_path: String) -> String:
	if vanilla_save_path.is_empty() or not FileAccess.file_exists(vanilla_save_path):
		return ""
	return FileAccess.get_file_as_string(vanilla_save_path)


func save_custom_playlist_sidecar(session_playlist: Array, custom_map: Dictionary, vanilla_save_path: String) -> bool:
	var sidecar: String = _sidecar_path(vanilla_save_path)
	if sidecar.is_empty():
		return false
	var abs_sidecar: String = ProjectSettings.globalize_path(sidecar) if (sidecar.begins_with("user://") or sidecar.begins_with("res://")) else sidecar
	var entries: Array = []
	var has_dynamic: bool = false
	for mlr in session_playlist:
		if mlr == null:
			continue
		var gid: int = int(mlr.get("game_identifier"))
		var rounds: int = maxi(1, int(mlr.get("total_rounds")))
		var mod_id: String = ""
		if gid >= DYNAMIC_SLOT_BASE and custom_map.has(gid):
			var spec = custom_map[gid]
			if spec is Dictionary:
				mod_id = str((spec as Dictionary).get("mod_id", "")).strip_edges()
		if gid >= DYNAMIC_SLOT_BASE:
			if mod_id.is_empty():
				continue
			has_dynamic = true
		entries.append({"gid": gid, "mod_id": mod_id, "r": rounds})
	if not has_dynamic:
		var abs_bak_cleanup: String = abs_sidecar + ".bak"
		if FileAccess.file_exists(abs_bak_cleanup):
			DirAccess.remove_absolute(abs_bak_cleanup)
		if FileAccess.file_exists(sidecar):
			return DirAccess.remove_absolute(abs_sidecar) == OK
		return true
	var payload := {
		"version": 1,
		"vanilla_raw": _read_vanilla_playlist_raw(vanilla_save_path),
		"entries": entries,
	}
	var encoded: String = JSON.stringify(payload)
	var tmp_path: String = sidecar + ".tmp"
	var abs_tmp: String = ProjectSettings.globalize_path(tmp_path) if (tmp_path.begins_with("user://") or tmp_path.begins_with("res://")) else tmp_path
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return false
	var stored: bool = f.store_string(encoded)
	var err: int = f.get_error()
	f.flush()
	f.close()
	if not stored or err != OK:
		if FileAccess.file_exists(abs_tmp):
			DirAccess.remove_absolute(abs_tmp)
		return false
	var abs_bak: String = abs_sidecar + ".bak"
	var moved_existing := false
	if FileAccess.file_exists(abs_sidecar):
		if FileAccess.file_exists(abs_bak):
			DirAccess.remove_absolute(abs_bak)
		if DirAccess.rename_absolute(abs_sidecar, abs_bak) != OK:
			if FileAccess.file_exists(abs_tmp):
				DirAccess.remove_absolute(abs_tmp)
			return false
		moved_existing = true
	var rename_err: int = DirAccess.rename_absolute(abs_tmp, abs_sidecar)
	if rename_err != OK:
		if FileAccess.file_exists(abs_tmp):
			DirAccess.remove_absolute(abs_tmp)
		if moved_existing and FileAccess.file_exists(abs_bak) and not FileAccess.file_exists(abs_sidecar):
			DirAccess.rename_absolute(abs_bak, abs_sidecar)
		return false
	if moved_existing and FileAccess.file_exists(abs_bak):
		DirAccess.remove_absolute(abs_bak)
	return true


func _read_parsed_sidecar_file(sidecar_path: String, vanilla_raw: String) -> Dictionary:
	if sidecar_path.is_empty() or not FileAccess.file_exists(sidecar_path):
		return {}
	var txt: String = FileAccess.get_file_as_string(sidecar_path)
	if txt.is_empty():
		return {}
	var parsed = JSON.parse_string(txt)
	if not (parsed is Dictionary):
		return {}
	var data: Dictionary = parsed as Dictionary
	if int(data.get("version", 0)) != 1:
		return {}
	if str(data.get("vanilla_raw", "")) != vanilla_raw:
		return {}
	var entries_raw = data.get("entries", [])
	if not (entries_raw is Array):
		return {}
	return data


func _atomic_write_text_file(target_path: String, content: String) -> bool:
	if target_path.is_empty():
		return false
	var abs_target: String = ProjectSettings.globalize_path(target_path) if (target_path.begins_with("user://") or target_path.begins_with("res://")) else target_path
	var tmp_path: String = target_path + ".swap.tmp"
	var abs_tmp: String = abs_target + ".swap.tmp"
	var abs_old: String = abs_target + ".swap_old"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f == null:
		return false
	var ok_write: bool = f.store_string(content) and f.get_error() == OK
	f.flush()
	f.close()
	if not ok_write:
		if FileAccess.file_exists(abs_tmp):
			DirAccess.remove_absolute(abs_tmp)
		return false
	var moved_old := false
	if FileAccess.file_exists(abs_target):
		if FileAccess.file_exists(abs_old):
			DirAccess.remove_absolute(abs_old)
		if DirAccess.rename_absolute(abs_target, abs_old) != OK:
			if FileAccess.file_exists(abs_tmp):
				DirAccess.remove_absolute(abs_tmp)
			return false
		moved_old = true
	if DirAccess.rename_absolute(abs_tmp, abs_target) != OK:
		if FileAccess.file_exists(abs_tmp):
			DirAccess.remove_absolute(abs_tmp)
		if moved_old and FileAccess.file_exists(abs_old) and not FileAccess.file_exists(abs_target):
			DirAccess.rename_absolute(abs_old, abs_target)
		return false
	if moved_old and FileAccess.file_exists(abs_old):
		DirAccess.remove_absolute(abs_old)
	return true


func _commit_journal_path(vanilla_save_path: String) -> String:
	if vanilla_save_path.is_empty():
		return ""
	return vanilla_save_path.get_base_dir().path_join("mpm_playlist_commit.json")


func _globalize(path: String) -> String:
	return ProjectSettings.globalize_path(path) if (path.begins_with("user://") or path.begins_with("res://")) else path


func recover_interrupted_playlist_commit(vanilla_save_path: String) -> Dictionary:
	var journal_path: String = _commit_journal_path(vanilla_save_path)
	if journal_path.is_empty() or not FileAccess.file_exists(journal_path):
		return {"found": false, "recovered": false}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(journal_path))
	if not (parsed is Dictionary):
		return {"found": true, "recovered": false}
	var info: Dictionary = parsed as Dictionary
	if int(info.get("version", 0)) != 1:
		return {"found": true, "recovered": false}
	var had_prev_vanilla: bool = bool(info.get("had_prev_vanilla", false))
	var had_prev_sidecar: bool = bool(info.get("had_prev_sidecar", false))
	var vanilla_bak: String = vanilla_save_path + ".commit.bak"
	var sidecar: String = _sidecar_path(vanilla_save_path)
	var sidecar_bak: String = sidecar + ".commit.bak"

	# Verify full backup pair BEFORE mutating either live file so we never split a pair.
	if had_prev_vanilla and not FileAccess.file_exists(vanilla_bak):
		return {"found": true, "recovered": false}
	if had_prev_sidecar and (sidecar.is_empty() or not FileAccess.file_exists(sidecar_bak)):
		return {"found": true, "recovered": false}

	var ok_all := true
	if had_prev_vanilla:
		var prev_v: String = FileAccess.get_file_as_string(vanilla_bak)
		if not _atomic_write_text_file(vanilla_save_path, prev_v):
			ok_all = false
	elif FileAccess.file_exists(vanilla_save_path):
		if DirAccess.remove_absolute(_globalize(vanilla_save_path)) != OK:
			ok_all = false

	if ok_all and not sidecar.is_empty():
		if had_prev_sidecar:
			var prev_s: String = FileAccess.get_file_as_string(sidecar_bak)
			if not _atomic_write_text_file(sidecar, prev_s):
				ok_all = false
		elif FileAccess.file_exists(sidecar):
			if DirAccess.remove_absolute(_globalize(sidecar)) != OK:
				ok_all = false

	if not ok_all:
		return {"found": true, "recovered": false}

	# Completion point: remove journal FIRST before deleting .commit.bak files.
	if DirAccess.remove_absolute(_globalize(journal_path)) != OK:
		return {"found": true, "recovered": false}
	if FileAccess.file_exists(vanilla_bak):
		DirAccess.remove_absolute(_globalize(vanilla_bak))
	if not sidecar.is_empty() and FileAccess.file_exists(sidecar_bak):
		DirAccess.remove_absolute(_globalize(sidecar_bak))
	return {"found": true, "recovered": true}


func commit_custom_playlist_save(new_playlist: Array, custom_map: Dictionary, vanilla_save_path: String) -> bool:
	if vanilla_save_path.is_empty():
		return false
	var rec: Dictionary = recover_interrupted_playlist_commit(vanilla_save_path)
	if bool(rec.get("found", false)) and not bool(rec.get("recovered", false)):
		return false
	var sidecar: String = _sidecar_path(vanilla_save_path)
	var journal_path: String = _commit_journal_path(vanilla_save_path)
	if sidecar.is_empty() or journal_path.is_empty():
		return false
	var had_prev_vanilla: bool = FileAccess.file_exists(vanilla_save_path)
	var prev_vanilla: String = FileAccess.get_file_as_string(vanilla_save_path) if had_prev_vanilla else ""
	var had_prev_sidecar: bool = FileAccess.file_exists(sidecar)
	var prev_sidecar: String = FileAccess.get_file_as_string(sidecar) if had_prev_sidecar else ""
	var vanilla_bak: String = vanilla_save_path + ".commit.bak"
	var sidecar_bak: String = sidecar + ".commit.bak"

	if had_prev_vanilla and not _atomic_write_text_file(vanilla_bak, prev_vanilla):
		return false
	if had_prev_sidecar and not _atomic_write_text_file(sidecar_bak, prev_sidecar):
		if FileAccess.file_exists(vanilla_bak):
			DirAccess.remove_absolute(_globalize(vanilla_bak))
		return false

	var journal_payload := JSON.stringify({
		"version": 1,
		"had_prev_vanilla": had_prev_vanilla,
		"had_prev_sidecar": had_prev_sidecar,
	})
	if not _atomic_write_text_file(journal_path, journal_payload):
		if FileAccess.file_exists(vanilla_bak):
			DirAccess.remove_absolute(_globalize(vanilla_bak))
		if FileAccess.file_exists(sidecar_bak):
			DirAccess.remove_absolute(_globalize(sidecar_bak))
		return false

	var vanilla_data: Array = []
	for mlr in new_playlist:
		if mlr == null:
			continue
		vanilla_data.append({
			"gid": int(mlr.get("game_identifier")),
			"r": int(mlr.get("total_rounds")),
		})
	var vanilla_line: String = JSON.stringify(vanilla_data) + "\n"
	if not _atomic_write_text_file(vanilla_save_path, vanilla_line):
		recover_interrupted_playlist_commit(vanilla_save_path)
		return false
	if not save_custom_playlist_sidecar(new_playlist, custom_map, vanilla_save_path):
		recover_interrupted_playlist_commit(vanilla_save_path)
		return false

	# Completion point: remove journal FIRST; if removal fails, keep backups & recover/abort!
	if DirAccess.remove_absolute(_globalize(journal_path)) != OK:
		recover_interrupted_playlist_commit(vanilla_save_path)
		return false
	if FileAccess.file_exists(vanilla_bak):
		DirAccess.remove_absolute(_globalize(vanilla_bak))
	if FileAccess.file_exists(sidecar_bak):
		DirAccess.remove_absolute(_globalize(sidecar_bak))
	return true


func _parse_vanilla_playlist_entries(cur_vanilla_raw: String, vanilla_valid_ids: Array) -> Array:
	var vanilla_set: Dictionary = {}
	for vid in vanilla_valid_ids:
		vanilla_set[int(vid)] = true
	var out: Array = []
	if cur_vanilla_raw.strip_edges().is_empty():
		return out
	var parsed = JSON.parse_string(cur_vanilla_raw)
	if not (parsed is Array):
		return out
	for raw_item in (parsed as Array):
		if not (raw_item is Dictionary):
			continue
		var d: Dictionary = raw_item as Dictionary
		var gid: int = int(d.get("gid", -1))
		var r: int = maxi(1, int(d.get("r", 1)))
		if gid >= 0 and (vanilla_set.is_empty() or vanilla_set.has(gid)):
			out.append({"gid": gid, "r": r})
	return out


func restore_custom_playlist_sidecar_state(custom_map: Dictionary, vanilla_save_path: String, vanilla_valid_ids: Array = []) -> Dictionary:
	var rec: Dictionary = recover_interrupted_playlist_commit(vanilla_save_path)
	var sidecar: String = _sidecar_path(vanilla_save_path)
	if sidecar.is_empty():
		return {"matched": false, "entries": []}
	var cur_vanilla_raw: String = _read_vanilla_playlist_raw(vanilla_save_path)
	var data: Dictionary = _read_parsed_sidecar_file(sidecar, cur_vanilla_raw)
	if data.is_empty():
		var sidecar_bak: String = sidecar + ".bak"
		var abs_sidecar: String = ProjectSettings.globalize_path(sidecar) if (sidecar.begins_with("user://") or sidecar.begins_with("res://")) else sidecar
		var abs_sidecar_bak: String = abs_sidecar + ".bak"
		var candidate_bak: Dictionary = _read_parsed_sidecar_file(sidecar_bak, cur_vanilla_raw)
		if not candidate_bak.is_empty():
			var bak_txt: String = FileAccess.get_file_as_string(sidecar_bak)
			if _atomic_write_text_file(sidecar, bak_txt) and not _read_parsed_sidecar_file(sidecar, cur_vanilla_raw).is_empty():
				data = candidate_bak
				if FileAccess.file_exists(abs_sidecar_bak):
					DirAccess.remove_absolute(abs_sidecar_bak)
		elif not vanilla_save_path.is_empty() and FileAccess.file_exists(vanilla_save_path + ".bak"):
			var vanilla_bak_path: String = vanilla_save_path + ".bak"
			var abs_vanilla_bak: String = ProjectSettings.globalize_path(vanilla_bak_path) if (vanilla_bak_path.begins_with("user://") or vanilla_bak_path.begins_with("res://")) else vanilla_bak_path
			var bak_vanilla_raw: String = _read_vanilla_playlist_raw(vanilla_bak_path)
			var primary_with_bak: Dictionary = _read_parsed_sidecar_file(sidecar, bak_vanilla_raw)
			if not primary_with_bak.is_empty():
				if _atomic_write_text_file(vanilla_save_path, bak_vanilla_raw) and _read_vanilla_playlist_raw(vanilla_save_path) == bak_vanilla_raw:
					data = primary_with_bak
					if FileAccess.file_exists(abs_vanilla_bak):
						DirAccess.remove_absolute(abs_vanilla_bak)
			else:
				candidate_bak = _read_parsed_sidecar_file(sidecar_bak, bak_vanilla_raw)
				if not candidate_bak.is_empty():
					var bak_txt2: String = FileAccess.get_file_as_string(sidecar_bak)
					var v_ok: bool = _atomic_write_text_file(vanilla_save_path, bak_vanilla_raw) and _read_vanilla_playlist_raw(vanilla_save_path) == bak_vanilla_raw
					var s_ok: bool = v_ok and _atomic_write_text_file(sidecar, bak_txt2) and not _read_parsed_sidecar_file(sidecar, bak_vanilla_raw).is_empty()
					if s_ok:
						data = candidate_bak
						if FileAccess.file_exists(abs_vanilla_bak):
							DirAccess.remove_absolute(abs_vanilla_bak)
						if FileAccess.file_exists(abs_sidecar_bak):
							DirAccess.remove_absolute(abs_sidecar_bak)
	if data.is_empty():
		if bool(rec.get("recovered", false)):
			return {"matched": true, "entries": _parse_vanilla_playlist_entries(cur_vanilla_raw, vanilla_valid_ids)}
		return {"matched": false, "entries": []}
	var entries_raw = data.get("entries", [])
	var mod_id_to_slot: Dictionary = {}
	for raw_k in custom_map.keys():
		var slot_id: int = int(raw_k)
		var sp = custom_map[raw_k]
		if sp is Dictionary:
			var mid: String = str((sp as Dictionary).get("mod_id", "")).strip_edges()
			if not mid.is_empty():
				mod_id_to_slot[mid] = slot_id
	var vanilla_set: Dictionary = {}
	for vid in vanilla_valid_ids:
		vanilla_set[int(vid)] = true
	var out: Array = []
	var seen: Dictionary = {}
	for raw_entry in (entries_raw as Array):
		if not (raw_entry is Dictionary):
			continue
		var e: Dictionary = raw_entry as Dictionary
		var rounds: int = maxi(1, int(e.get("r", 1)))
		var mod_id: String = str(e.get("mod_id", "")).strip_edges()
		var resolved_gid: int = -1
		if not mod_id.is_empty():
			if mod_id_to_slot.has(mod_id):
				resolved_gid = int(mod_id_to_slot[mod_id])
		else:
			var gid: int = int(e.get("gid", -1))
			if gid >= 0 and (vanilla_set.is_empty() or vanilla_set.has(gid)):
				resolved_gid = gid
			elif custom_map.has(gid):
				resolved_gid = gid
		if resolved_gid >= 0 and not seen.has(resolved_gid):
			seen[resolved_gid] = true
			out.append({"gid": resolved_gid, "r": rounds})
	return {"matched": true, "entries": out}


func restore_custom_playlist_sidecar(custom_map: Dictionary, vanilla_save_path: String, vanilla_valid_ids: Array = []) -> Array:
	var state: Dictionary = restore_custom_playlist_sidecar_state(custom_map, vanilla_save_path, vanilla_valid_ids)
	var entries_raw = state.get("entries", [])
	return (entries_raw as Array) if (entries_raw is Array) else []
