extends RefCounted

## Reusable MPML API v2 (Loader v7) mock for headless Godot mod tests.

const API_VERSION := 2
const LOADER_VERSION := "7"

const MAIN_MENU_SCRIPTS := [
	"res://scenes/main_menu/main_menu.gd",
	"res://scenes/main_menu/scripts/main_menu.gd",
]
const LOBBY_SCENE_SCRIPT := "res://scenes/lobby/scripts/lobby_scene.gd"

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

var base_dir: String = ""
var mod_dirs: Dictionary = {}
var loaded_mods: Dictionary = {} # id -> version String
var registries: Dictionary = {}
var scene_hooks: Dictionary = {}
var node_added_hooks: Array[Callable] = []
var script_overrides: Dictionary = {}
var registered_scripts: Dictionary = {}
var registered_autoloads: Dictionary = {}
var registered_global_classes: Dictionary = {}
var mounted_assets: Array[Dictionary] = []
var open_mods_folder_calls: int = 0
var notes: Array[String] = []
var local_couch_mode: bool = false
var current_game_mode: StringName = &"menu"
var _kept_scripts: Array = []


func _init(dir: String = "") -> void:
	base_dir = dir


func api_version() -> int:
	return API_VERSION


func loader_version() -> String:
	return LOADER_VERSION


func has_api(name_or_ver) -> bool:
	if name_or_ver is int or name_or_ver is float:
		return API_VERSION >= int(name_or_ver)
	return API_NAMES.has(str(name_or_ver))


func set_mod_dir(mod_id: String, dir: String, version: String = "0.0.0") -> void:
	mod_dirs[mod_id] = dir
	if not loaded_mods.has(mod_id):
		loaded_mods[mod_id] = version


func has_mod(mod_id: String) -> bool:
	return loaded_mods.has(mod_id) or mod_dirs.has(mod_id)


func mod_list() -> Array:
	var out: Array = []
	for k in loaded_mods.keys():
		out.append(str(k))
	out.sort()
	return out


func dir_of(mod_id_or_instance) -> String:
	if mod_id_or_instance is String or mod_id_or_instance is StringName:
		var key: String = str(mod_id_or_instance)
		if mod_dirs.has(key):
			return str(mod_dirs[key])
	return base_dir


func registry(reg_name: String) -> Dictionary:
	if not registries.has(reg_name):
		registries[reg_name] = {}
	return registries[reg_name] as Dictionary


func compile(file_path: String) -> GDScript:
	if FileAccess.file_exists(file_path):
		var src: String = FileAccess.get_file_as_string(file_path)
		if not src.is_empty():
			var gd := GDScript.new()
			gd.source_code = src
			if gd.reload() == OK:
				_kept_scripts.append(gd)
				return gd
			note("compile failed: " + file_path)
			return null
	if ResourceLoader.exists(file_path):
		var loaded = ResourceLoader.load(file_path)
		if loaded is GDScript:
			_kept_scripts.append(loaded)
			return loaded as GDScript
	return null


func override_script(res_path: String, abs_path: String) -> bool:
	if not ResourceLoader.exists(res_path):
		script_overrides[res_path] = abs_path
		return false
	var gd: GDScript = compile(abs_path)
	if gd == null:
		return false
	gd.take_over_path(res_path)
	script_overrides[res_path] = gd
	return true


func override_script_rel(arg1, arg2, arg3 = null) -> bool:
	if arg3 == null:
		var res_path: String = str(arg1)
		var rel_path: String = str(arg2)
		var full_path: String = base_dir.path_join(rel_path) if not base_dir.is_empty() else rel_path
		return override_script(res_path, full_path)
	var mod_id: String = str(arg1)
	var target_res: String = str(arg2)
	var rel: String = str(arg3)
	var mod_base: String = dir_of(mod_id)
	if mod_base.is_empty():
		return false
	return override_script(target_res, mod_base.path_join(rel))


func register_script(arg1, arg2, arg3 = null) -> bool:
	if arg3 == null and arg2 is Script:
		var res_path: String = str(arg1)
		var scr: Script = arg2 as Script
		if scr is GDScript:
			(scr as GDScript).take_over_path(res_path)
		registered_scripts[res_path] = scr
		_kept_scripts.append(scr)
		return true
	var mod_id: String = str(arg1)
	var rel: String = str(arg2)
	var res_id: String = str(arg3)
	var mod_base: String = dir_of(mod_id)
	if mod_base.is_empty():
		return false
	var gd: GDScript = compile(mod_base.path_join(rel))
	if gd == null:
		return false
	gd.take_over_path(res_id)
	registered_scripts[res_id] = gd
	return true


func register_autoload(singleton_name: String, mod_id: String, rel: String) -> bool:
	var mod_base: String = dir_of(mod_id)
	if singleton_name.is_empty() or mod_base.is_empty():
		return false
	var target_res: String = "res://modloader/autoload_%s_%s.gd" % [mod_id, singleton_name]
	var gd: GDScript = compile(mod_base.path_join(rel))
	if gd == null:
		return false
	gd.take_over_path(target_res)
	registered_autoloads[singleton_name] = gd
	return true


func register_global_class(cls_name: String, mod_id: String, rel: String) -> bool:
	if cls_name.is_empty():
		return false
	var target_res: String = "res://modloader/class_%s_%s.gd" % [mod_id, cls_name]
	if not register_script(mod_id, rel, target_res):
		return false
	registered_global_classes[cls_name] = target_res
	return true


func mount_assets(mod_id: String, rel_zip: String) -> bool:
	var mod_base: String = dir_of(mod_id)
	if mod_base.is_empty() or rel_zip.is_empty():
		return false
	var full: String = mod_base.path_join(rel_zip)
	var exists: bool = FileAccess.file_exists(full)
	mounted_assets.append({
		"mod_id": mod_id,
		"rel_zip": rel_zip,
		"path": full,
		"exists": exists,
	})
	return exists


func open_mods_folder() -> void:
	open_mods_folder_calls += 1
	note("open_mods_folder")


func on_scene_script(res_path: String, cb: Callable) -> void:
	if not scene_hooks.has(res_path):
		scene_hooks[res_path] = []
	var hooks: Array = scene_hooks[res_path] as Array
	hooks.append(cb)


func on_node_added(cb: Callable) -> void:
	node_added_hooks.append(cb)


func on_main_menu(cb: Callable) -> void:
	for path in MAIN_MENU_SCRIPTS:
		on_scene_script(path, cb)


func on_lobby(cb: Callable) -> void:
	for path in MAIN_MENU_SCRIPTS:
		on_scene_script(path, cb)
	on_scene_script(LOBBY_SCENE_SCRIPT, cb)


func is_local_couch() -> bool:
	return local_couch_mode


func game_mode() -> StringName:
	if local_couch_mode:
		return &"local"
	return current_game_mode


func note(msg: String) -> void:
	notes.append(msg)


func trigger_scene(res_path: String, node: Node) -> void:
	if not scene_hooks.has(res_path):
		return
	var hooks: Array = (scene_hooks[res_path] as Array).duplicate()
	for cb in hooks:
		if cb is Callable and (cb as Callable).is_valid():
			(cb as Callable).call(node)


func trigger_lobby(node: Node) -> void:
	trigger_scene(LOBBY_SCENE_SCRIPT, node)


func trigger_main_menu(node: Node) -> void:
	trigger_scene(MAIN_MENU_SCRIPTS[0], node)


func trigger_node_added(node: Node) -> void:
	for cb in node_added_hooks.duplicate():
		if cb.is_valid():
			cb.call(node)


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


static func compare_numeric_versions(a: String, b: String) -> int:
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


func check_manifest_compatibility(manifest: Dictionary, available_versions: Dictionary = {}) -> Dictionary:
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

	if manifest.has("requires") and not (manifest["requires"] is Array):
		return {
			"ok": false,
			"reason": "skipped mod %s: invalid requires field (expected array)" % mod_id,
		}
	if manifest.has("requireVersions") and not (manifest["requireVersions"] is Dictionary):
		return {
			"ok": false,
			"reason": "skipped mod %s: invalid requireVersions field (expected object)" % mod_id,
		}

	var requires_list: Array = manifest["requires"] if manifest.has("requires") else []
	var req_versions: Dictionary = manifest["requireVersions"] if manifest.has("requireVersions") else {}

	for rv_key in req_versions.keys():
		var rv_entry = req_versions[rv_key]
		if not (rv_entry is Dictionary):
			return {
				"ok": false,
				"reason": "skipped mod %s: invalid requireVersions entry for %s (expected object)" % [mod_id, str(rv_key)],
			}
		var rv_dict: Dictionary = rv_entry as Dictionary
		if _parse_optional_version_bound(rv_dict, "minVersion") == null or _parse_optional_version_bound(rv_dict, "maxVersion") == null:
			return {
				"ok": false,
				"reason": "skipped mod %s: invalid requireVersions bound for %s (expected non-empty string)" % [mod_id, str(rv_key)],
			}

	var versions: Dictionary = loaded_mods.duplicate()
	versions.merge(available_versions, true)

	var constraints: Array[Dictionary] = []
	for raw_dep in requires_list:
		var dep_id: String = ""
		var min_v: String = ""
		var max_v: String = ""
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
			if parsed_min == null or parsed_max == null:
				return {
					"ok": false,
					"reason": "skipped mod %s: invalid requires version bound for %s (expected non-empty string)" % [mod_id, dep_id],
				}
			min_v = str(parsed_min)
			max_v = str(parsed_max)
		else:
			return {"ok": false, "reason": "skipped mod %s: invalid requires entry (expected string or object)" % mod_id}

		if req_versions.has(dep_id):
			var rv: Dictionary = req_versions[dep_id] as Dictionary
			if min_v.is_empty() and rv.has("minVersion"):
				min_v = (rv["minVersion"] as String).strip_edges()
			if max_v.is_empty() and rv.has("maxVersion"):
				max_v = (rv["maxVersion"] as String).strip_edges()
		constraints.append({
			"id": dep_id,
			"minVersion": min_v,
			"maxVersion": max_v,
		})

	for item in constraints:
		var dep_id: String = str(item["id"])
		if not versions.has(dep_id):
			return {
				"ok": false,
				"reason": "skipped mod %s: missing dependency %s" % [mod_id, dep_id],
			}
		var dep_ver: String = str(versions[dep_id])
		var min_ver: String = str(item["minVersion"])
		var max_ver: String = str(item["maxVersion"])
		if not min_ver.is_empty():
			var cmp_min: int = compare_numeric_versions(dep_ver, min_ver)
			if cmp_min == -999 or cmp_min < 0:
				return {
					"ok": false,
					"reason": "skipped mod %s: requires %s >= %s (found %s)" % [mod_id, dep_id, min_ver, dep_ver],
				}
		if not max_ver.is_empty():
			var cmp_max: int = compare_numeric_versions(dep_ver, max_ver)
			if cmp_max == -999 or cmp_max > 0:
				return {
					"ok": false,
					"reason": "skipped mod %s: requires %s <= %s (found %s)" % [mod_id, dep_id, max_ver, dep_ver],
				}

	return {"ok": true, "reason": ""}


func clear() -> void:
	registries.clear()
	scene_hooks.clear()
	node_added_hooks.clear()
	script_overrides.clear()
	registered_scripts.clear()
	registered_autoloads.clear()
	registered_global_classes.clear()
	mounted_assets.clear()
	open_mods_folder_calls = 0
	mod_dirs.clear()
	loaded_mods.clear()
	notes.clear()
	_kept_scripts.clear()
