extends Node

## Built-in GPL-3.0-only mod bootstrap for MachineParty Game Mods (机械狂欢游戏模组中心).
## Loaded first as `autoload/ModLoader` (`*res://modloader/bootstrap.gd`) so
## script overrides and resource registrations execute before game scripts load.

const LOADER_VERSION := "3"
const API_VERSION := 2
const LOG_PATH := "user://mpgm_modloader.log"
const STATE_FILE := ".mpgm-state.json"
const LOBBY_SCENE_SCRIPT := "res://scenes/lobby/scripts/lobby_scene.gd"
const MAIN_MENU_SCRIPT := "res://scenes/main_menu/scripts/main_menu.gd"

## Legacy or mutually-exclusive mod IDs superseded by MPGM built-in modules to prevent double-override crashes.
const SUPERSEDED_BY := {
	"lobby-bots": "mpgm-bots",
	"overtime": "mpgm-multiplayer",
	"machineparty-overtime": "mpgm-multiplayer",
	"mp8": "mpgm-multiplayer",
}

const API_NAMES := [
	"note",
	"compile",
	"override_script",
	"override_script_rel",
	"dir_of",
	"has_mod",
	"mod_list",
	"open_mods_folder",
	"mount_assets",
	"register_script",
	"register_autoload",
	"register_global_class",
	"on_scene_script",
	"on_node_added",
	"on_main_menu",
	"on_lobby",
	"is_local_couch",
	"game_mode",
	"registry",
	"api_version",
	"loader_version",
	"has_api",
]

var mods_root: String = ""
var mods: Array = []

var _by_id: Dictionary = {}
var _kept_scripts: Array = []
var _overridden_paths: Dictionary = {}
var _registries: Dictionary = {}
var _scene_hooks: Dictionary = {}
var _node_added_hooks: Array = []
var _pending_autoloads: Dictionary = {}
var _log_initialized: bool = false


func _init() -> void:
	mods_root = _resolve_mods_root()
	note("MPGM Loader v%s (API v%d) scanning %s" % [LOADER_VERSION, API_VERSION, mods_root])
	_discover_and_init_mods()


func _ready() -> void:
	name = "ModLoader"
	for meta in mods:
		var mod_node = meta.get("node")
		if mod_node is Node and is_instance_valid(mod_node) and (mod_node as Node).get_parent() == null:
			add_child(mod_node as Node)
	if get_tree() != null and not get_tree().node_added.is_connected(_handle_node_added):
		get_tree().node_added.connect(_handle_node_added)
	call_deferred("_on_tree_ready")


func _resolve_mods_root() -> String:
	var exe_dir: String = OS.get_executable_path().get_base_dir()
	if not exe_dir.is_empty():
		return exe_dir.path_join("mods")
	return ProjectSettings.globalize_path("res://").get_base_dir().path_join("mods")


func _read_json_dict(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text: String = FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(text)
	return parsed as Dictionary if parsed is Dictionary else {}


func _read_disabled_mods() -> Dictionary:
	var state: Dictionary = _read_json_dict(mods_root.path_join(STATE_FILE))
	var disabled := {}
	var list = state.get("disabled", [])
	if list is Array:
		for item in list:
			disabled[str(item)] = true
	return disabled


func _discover_and_init_mods() -> void:
	if mods_root.is_empty() or not DirAccess.dir_exists_absolute(mods_root):
		return
	var da := DirAccess.open(mods_root)
	if da == null:
		return
	var disabled_ids: Dictionary = _read_disabled_mods()
	var candidates: Array = []
	var discovered_ids: Dictionary = {}
	da.list_dir_begin()
	while true:
		var entry_name: String = da.get_next()
		if entry_name.is_empty():
			break
		if entry_name.begins_with(".") or not da.current_is_dir():
			continue
		var mod_dir: String = mods_root.path_join(entry_name)
		var manifest: Dictionary = _read_json_dict(mod_dir.path_join("mod.json"))
		if manifest.is_empty() or manifest.get("enabled", true) == false:
			continue
		var mod_id: String = str(manifest.get("id", "")).strip_edges()
		var entry_rel: String = str(manifest.get("entry", "")).strip_edges()
		if mod_id.is_empty() or entry_rel.is_empty() or disabled_ids.has(mod_id):
			continue
		discovered_ids[mod_id] = true
		candidates.append({
			"id": mod_id,
			"name": str(manifest.get("name", mod_id)),
			"version": str(manifest.get("version", "0.0.0")),
			"dir": mod_dir,
			"entry": entry_rel,
			"priority": int(manifest.get("priority", 0)),
			"manifest": manifest,
		})
	da.list_dir_end()

	candidates.sort_custom(func(a, b):
		if int(a["priority"]) != int(b["priority"]):
			return int(a["priority"]) < int(b["priority"])
		return str(a["id"]) < str(b["id"])
	)

	var loaded_versions: Dictionary = {}
	for meta in candidates:
		var mod_id: String = str(meta["id"])
		if SUPERSEDED_BY.has(mod_id) and discovered_ids.has(SUPERSEDED_BY[mod_id]):
			note("skipped legacy mod %s (superseded by %s)" % [mod_id, SUPERSEDED_BY[mod_id]])
			continue
		var manifest_dict: Dictionary = meta.get("manifest", {}) as Dictionary
		var compat: Dictionary = _check_manifest_compatibility(manifest_dict, loaded_versions)
		if not bool(compat.get("ok", false)):
			note(str(compat.get("reason", "skipped incompatible mod %s" % mod_id)))
			continue
		var entry_abs: String = str(meta["dir"]).path_join(str(meta["entry"]))
		var script: GDScript = compile(entry_abs)
		if script == null:
			note("failed to compile entry for %s: %s" % [mod_id, entry_abs])
			continue
		_by_id[mod_id] = meta
		var inst = script.new()
		if inst is Node:
			(inst as Node).name = mod_id
		meta["node"] = inst
		mods.append(meta)
		loaded_versions[mod_id] = str(meta["version"])
		if inst != null and inst.has_method("_mod_init"):
			inst.call("_mod_init", self)
		note("loaded mod %s v%s (priority=%d)" % [mod_id, meta["version"], int(meta["priority"])])


static func _parse_optional_version_bound(dict: Dictionary, field: String) -> Variant:
	if not dict.has(field):
		return ""
	var raw = dict[field]
	if typeof(raw) != TYPE_STRING:
		return null
	var trimmed: String = (raw as String).strip_edges()
	if trimmed.is_empty():
		return null
	return trimmed


static func _parse_numeric_version(raw: String) -> Array[int]:
	var text: String = raw.strip_edges()
	if text.begins_with("v") or text.begins_with("V"):
		text = text.substr(1)
	if text.is_empty():
		return []
	var parts: PackedStringArray = text.split(".")
	var nums: Array[int] = []
	for p in parts:
		if p.is_empty():
			return []
		for idx in range(p.length()):
			var code: int = p.unicode_at(idx)
			if code < 48 or code > 57:
				return []
		nums.append(int(p))
	return nums


static func _compare_numeric_versions(a: String, b: String) -> int:
	var va: Array[int] = _parse_numeric_version(a)
	var vb: Array[int] = _parse_numeric_version(b)
	if va.is_empty() or vb.is_empty():
		return -999
	var count: int = maxi(va.size(), vb.size())
	for i in range(count):
		var na: int = va[i] if i < va.size() else 0
		var nb: int = vb[i] if i < vb.size() else 0
		if na < nb:
			return -1
		if na > nb:
			return 1
	return 0


func _check_manifest_compatibility(manifest: Dictionary, loaded_versions: Dictionary) -> Dictionary:
	var mod_id: String = str(manifest.get("id", "")).strip_edges()
	if manifest.has("minLoaderApi"):
		var min_api_raw = manifest["minLoaderApi"]
		var api_type: int = typeof(min_api_raw)
		var api_is_pos_int: bool = (
			api_type == TYPE_INT
			or (api_type == TYPE_FLOAT and float(int(min_api_raw)) == float(min_api_raw))
		) and int(min_api_raw) >= 1
		if not api_is_pos_int:
			return {
				"ok": false,
				"reason": "skipped mod %s: invalid minLoaderApi value (expected positive integer)" % mod_id,
			}
		var min_api: int = int(min_api_raw)
		if min_api > API_VERSION:
			return {
				"ok": false,
				"reason": "skipped mod %s: requires loader API >= %d (current %d)" % [mod_id, min_api, API_VERSION],
			}

	var req_raw = manifest.get("requires", [])
	var req_versions_raw = manifest.get("requireVersions", {})
	if manifest.has("requires") and not (req_raw is Array) and not (req_raw is Dictionary):
		return {
			"ok": false,
			"reason": "skipped mod %s: invalid requires field (expected array or object)" % mod_id,
		}
	if manifest.has("requireVersions") and not (req_versions_raw is Dictionary):
		return {
			"ok": false,
			"reason": "skipped mod %s: invalid requireVersions field (expected object)" % mod_id,
		}

	var req_versions: Dictionary = req_versions_raw if req_versions_raw is Dictionary else {}
	for rv_key in req_versions.keys():
		var rv_entry = req_versions[rv_key]
		if not (rv_entry is Dictionary):
			return {
				"ok": false,
				"reason": "skipped mod %s: invalid requireVersions entry for %s (expected object)" % [mod_id, str(rv_key)],
			}
		var rv_dict: Dictionary = rv_entry as Dictionary
		if _parse_optional_version_bound(rv_dict, "minVersion") == null or _parse_optional_version_bound(rv_dict, "maxVersion") == null or _parse_optional_version_bound(rv_dict, "maxExclusive") == null:
			return {
				"ok": false,
				"reason": "skipped mod %s: invalid requireVersions bound for %s (expected non-empty string)" % [mod_id, str(rv_key)],
			}

	var constraints: Array[Dictionary] = []
	if req_raw is Dictionary:
		var req_dict: Dictionary = req_raw as Dictionary
		for dep_key in req_dict.keys():
			var dep_id: String = str(dep_key).strip_edges()
			if dep_id.is_empty():
				return {"ok": false, "reason": "skipped mod %s: invalid requires key (empty string)" % mod_id}
			var val = req_dict[dep_key]
			var min_v: String = ""
			var max_v: String = ""
			var max_ex: String = ""
			if val is Dictionary:
				var d: Dictionary = val as Dictionary
				var p_min = _parse_optional_version_bound(d, "minVersion")
				var p_max = _parse_optional_version_bound(d, "maxVersion")
				var p_ex = _parse_optional_version_bound(d, "maxExclusive")
				if p_min == null or p_max == null or p_ex == null:
					return {"ok": false, "reason": "skipped mod %s: invalid requires version bound for %s" % [mod_id, dep_id]}
				min_v = str(p_min)
				max_v = str(p_max)
				max_ex = str(p_ex)
			elif val is String and not (val as String).strip_edges().is_empty():
				min_v = (val as String).strip_edges()
			constraints.append({"id": dep_id, "minVersion": min_v, "maxVersion": max_v, "maxExclusive": max_ex})
	else:
		var requires_list: Array = req_raw if req_raw is Array else []
		for raw_dep in requires_list:
			var dep_id: String = ""
			var min_v: String = ""
			var max_v: String = ""
			var max_ex: String = ""
			if raw_dep is String:
				dep_id = (raw_dep as String).strip_edges()
				if dep_id.is_empty():
					return {"ok": false, "reason": "skipped mod %s: invalid requires entry (empty string)" % mod_id}
			elif raw_dep is Dictionary:
				var d: Dictionary = raw_dep as Dictionary
				if not d.has("id") or typeof(d["id"]) != TYPE_STRING or (d["id"] as String).strip_edges().is_empty():
					return {"ok": false, "reason": "skipped mod %s: invalid requires entry (expected non-empty string id)" % mod_id}
				dep_id = (d["id"] as String).strip_edges()
				var parsed_min = _parse_optional_version_bound(d, "minVersion")
				var parsed_max = _parse_optional_version_bound(d, "maxVersion")
				var parsed_ex = _parse_optional_version_bound(d, "maxExclusive")
				if parsed_min == null or parsed_max == null or parsed_ex == null:
					return {
						"ok": false,
						"reason": "skipped mod %s: invalid requires version bound for %s (expected non-empty string)" % [mod_id, dep_id],
					}
				min_v = str(parsed_min)
				max_v = str(parsed_max)
				max_ex = str(parsed_ex)
			else:
				return {"ok": false, "reason": "skipped mod %s: invalid requires entry (expected string or object)" % mod_id}

			if req_versions.has(dep_id):
				var rv: Dictionary = req_versions[dep_id] as Dictionary
				if min_v.is_empty() and rv.has("minVersion"):
					min_v = (rv["minVersion"] as String).strip_edges()
				if max_v.is_empty() and rv.has("maxVersion"):
					max_v = (rv["maxVersion"] as String).strip_edges()
				if max_ex.is_empty() and rv.has("maxExclusive"):
					max_ex = (rv["maxExclusive"] as String).strip_edges()
			constraints.append({
				"id": dep_id,
				"minVersion": min_v,
				"maxVersion": max_v,
				"maxExclusive": max_ex,
			})

	for item in constraints:
		var dep_id: String = str(item["id"])
		if not loaded_versions.has(dep_id):
			return {
				"ok": false,
				"reason": "skipped mod %s: missing dependency %s" % [mod_id, dep_id],
			}
		var dep_ver: String = str(loaded_versions[dep_id])
		var min_ver: String = str(item["minVersion"])
		var max_ver: String = str(item["maxVersion"])
		var max_ex_ver: String = str(item["maxExclusive"])
		if not min_ver.is_empty():
			var cmp_min: int = _compare_numeric_versions(dep_ver, min_ver)
			if cmp_min == -999 or cmp_min < 0:
				return {
					"ok": false,
					"reason": "skipped mod %s: requires %s >= %s (found %s)" % [mod_id, dep_id, min_ver, dep_ver],
				}
		if not max_ver.is_empty():
			var cmp_max: int = _compare_numeric_versions(dep_ver, max_ver)
			if cmp_max == -999 or cmp_max > 0:
				return {
					"ok": false,
					"reason": "skipped mod %s: requires %s <= %s (found %s)" % [mod_id, dep_id, max_ver, dep_ver],
				}
		if not max_ex_ver.is_empty():
			var cmp_ex: int = _compare_numeric_versions(dep_ver, max_ex_ver)
			if cmp_ex == -999 or cmp_ex >= 0:
				return {
					"ok": false,
					"reason": "skipped mod %s: requires %s < %s (found %s)" % [mod_id, dep_id, max_ex_ver, dep_ver],
				}

	return {"ok": true, "reason": ""}


func _on_tree_ready() -> void:
	for singleton_name in _pending_autoloads.keys():
		var gd: GDScript = _pending_autoloads[singleton_name]
		if gd != null and get_tree() != null and get_tree().root != null:
			var inst: Node = gd.new() as Node
			if inst != null:
				inst.name = singleton_name
				get_tree().root.add_child(inst)
	_pending_autoloads.clear()
	for meta in mods:
		var inst = meta.get("node")
		if inst != null and inst.has_method("_mod_ready"):
			inst.call("_mod_ready", self)


func _handle_node_added(node: Node) -> void:
	if not is_instance_valid(node):
		return
	var sc: Script = node.get_script()
	if sc != null and not sc.resource_path.is_empty():
		var hooks = _scene_hooks.get(sc.resource_path, [])
		for cb in hooks:
			if not is_instance_valid(node):
				return
			if cb is Callable and (cb as Callable).is_valid():
				(cb as Callable).call(node)
	for cb in _node_added_hooks:
		if not is_instance_valid(node):
			return
		if cb is Callable and (cb as Callable).is_valid():
			(cb as Callable).call(node)


func note(text: String) -> void:
	var line := "[MPGM] " + str(text)
	print(line)
	var f: FileAccess = null
	if not _log_initialized:
		_log_initialized = true
		f = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	else:
		f = FileAccess.open(LOG_PATH, FileAccess.READ_WRITE)
		if f != null:
			f.seek_end()
		else:
			f = FileAccess.open(LOG_PATH, FileAccess.WRITE)
	if f != null:
		f.store_line(line)
		f.close()


func compile(abs_path: String) -> GDScript:
	if not FileAccess.file_exists(abs_path):
		return null
	var src: String = FileAccess.get_file_as_string(abs_path)
	var gd := GDScript.new()
	gd.source_code = src
	var err := gd.reload()
	if err != OK:
		note("compile error (%d) in %s" % [err, abs_path])
		return null
	_kept_scripts.append(gd)
	return gd


func override_script(res_path: String, abs_path: String) -> bool:
	if _overridden_paths.has(res_path):
		note("skip duplicate override for %s <- %s" % [res_path, abs_path])
		return false
	if not ResourceLoader.exists(res_path):
		note("skip override (base script missing in this game version): %s" % res_path)
		return false
	var gd := compile(abs_path)
	if gd == null:
		return false
	gd.take_over_path(res_path)
	_overridden_paths[res_path] = abs_path
	note("override %s <- %s" % [res_path, abs_path])
	return true


func override_script_rel(mod_id: String, res_path: String, rel: String) -> bool:
	var d: String = dir_of(mod_id)
	if d.is_empty():
		return false
	return override_script(res_path, d.path_join(rel))


func register_script(mod_id: String, rel: String, res_id: String) -> bool:
	var d: String = dir_of(mod_id)
	if d.is_empty():
		return false
	var gd := compile(d.path_join(rel))
	if gd == null:
		return false
	gd.take_over_path(res_id)
	return true


func register_autoload(singleton_name: String, mod_id: String, rel: String) -> bool:
	var d: String = dir_of(mod_id)
	if d.is_empty():
		return false
	var gd := compile(d.path_join(rel))
	if gd == null:
		return false
	_pending_autoloads[singleton_name] = gd
	return true


func register_global_class(_cls_name: String, mod_id: String, rel: String) -> bool:
	return register_script(mod_id, rel, "res://mods_global/%s/%s" % [mod_id, rel])


func mount_assets(mod_id: String, rel_zip: String) -> bool:
	var d: String = dir_of(mod_id)
	if d.is_empty():
		return false
	return ProjectSettings.load_resource_pack(d.path_join(rel_zip), false)


func on_scene_script(res_path: String, cb: Callable) -> void:
	var list: Array = _scene_hooks.get(res_path, [])
	list.append(cb)
	_scene_hooks[res_path] = list


func on_node_added(cb: Callable) -> void:
	_node_added_hooks.append(cb)


func on_lobby(cb: Callable) -> void:
	on_scene_script(LOBBY_SCENE_SCRIPT, cb)


func on_main_menu(cb: Callable) -> void:
	on_scene_script(MAIN_MENU_SCRIPT, cb)


func dir_of(mod_id: String) -> String:
	return str(_by_id[mod_id]["dir"]) if _by_id.has(mod_id) else ""


func has_mod(mod_id: String) -> bool:
	return _by_id.has(mod_id)


func mod_list() -> Array:
	var out: Array = []
	for meta in mods:
		out.append(str(meta["id"]))
	return out


func open_mods_folder() -> void:
	if not mods_root.is_empty():
		OS.shell_open(mods_root)


func is_local_couch() -> bool:
	if Engine.get_main_loop() is SceneTree:
		var root: Window = (Engine.get_main_loop() as SceneTree).root
		if root != null:
			var gm = root.get_node_or_null("GameManager")
			if gm != null and "local_game" in gm:
				return bool(gm.get("local_game"))
	return multiplayer == null or not multiplayer.has_multiplayer_peer()


func game_mode() -> String:
	return "local" if is_local_couch() else "online"


func registry(reg_name: String) -> Dictionary:
	if not _registries.has(reg_name):
		_registries[reg_name] = {}
	return _registries[reg_name]


func api_version() -> int:
	return API_VERSION


func loader_version() -> String:
	return LOADER_VERSION


func has_api(name_or_ver) -> bool:
	if name_or_ver is int:
		return int(name_or_ver) <= API_VERSION
	return API_NAMES.has(str(name_or_ver))
