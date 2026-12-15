extends RefCounted

## Non-blocking frame-budgeted preloader for custom minigames (MPGM 2-12P).
## Stages:
##   1. Background threaded ResourceLoader requests (PackedScene, textures, audio, shaders, fonts)
##   2. Frame-budgeted game-specific `prewarm` callables (procedural meshes/materials)
##   3. Lightweight 2-frame hidden SubViewport shader warmup (NEVER instantiates Minigame/RPC nodes)

const MAX_CACHED_SLOTS := 2
const MAX_INFLIGHT_LOADS := 4
const FRAME_BUDGET_USEC := 4000
const WARMUP_FRAMES := 2

enum Status {
	IDLE = 0,
	LOADING_RES = 1,
	PREWARMING = 2,
	WARMING_SHADER = 3,
	READY = 4,
	FAILED = 5,
}

var _epoch: int = 0
var _active_slot: int = -1
var _status_by_slot: Dictionary = {}
var _pending_paths: Array[String] = []
var _inflight_paths: Dictionary = {}
var _pending_prewarms: Array[Callable] = []
var _cached_order: Array[int] = []
var _cached_refs: Dictionary = {}
var _scanned_assets_by_mod: Dictionary = {}
var _warmup_materials: Array[Material] = []
var _warmup_root: Node = null
var _warmup_frames_left: int = 0
var _host_tree: SceneTree = null
var _started_msec: int = 0
var _asset_regex: RegEx = null


func _ensure_regex() -> RegEx:
	if _asset_regex == null:
		var rx := RegEx.new()
		rx.compile("\"(res://[^\"]+\\.(?:glb|gltf|tscn|scn|gdshader|shader|png|jpg|jpeg|webp|ogg|wav|ttf|otf|tres|res))\"")
		_asset_regex = rx
	return _asset_regex


func scan_mod_assets(mod_id: String, mod_dir: String) -> Array[String]:
	if mod_id.is_empty() or mod_dir.is_empty():
		return []
	if _scanned_assets_by_mod.has(mod_id):
		var cached = _scanned_assets_by_mod[mod_id]
		if cached is Array:
			var out_cached: Array[String] = []
			for item in (cached as Array):
				out_cached.append(str(item))
			return out_cached

	var found: Array[String] = []
	var seen: Dictionary = {}
	var rx: RegEx = _ensure_regex()
	var dirs: Array[String] = [mod_dir]
	var depth_map: Dictionary = {mod_dir: 0}

	while not dirs.is_empty():
		var cur_dir: String = dirs.pop_front()
		var cur_depth: int = int(depth_map.get(cur_dir, 0))
		var da := DirAccess.open(cur_dir)
		if da == null:
			continue
		da.list_dir_begin()
		var entry: String = da.get_next()
		while entry != "":
			if not entry.begins_with("."):
				var full_path: String = cur_dir.path_join(entry)
				if da.current_is_dir():
					if cur_depth < 1:
						dirs.append(full_path)
						depth_map[full_path] = cur_depth + 1
				elif entry.ends_with(".gd") and entry != "self_test.gd" and entry != "smoke_test.gd":
					var src: String = FileAccess.get_file_as_string(full_path)
					if not src.is_empty():
						for m in rx.search_all(src):
							var res_path: String = m.get_string(1)
							if res_path.begins_with("res://mods_") or res_path.ends_with("minigame_list_resource.gd"):
								continue
							if not seen.has(res_path):
								seen[res_path] = true
								found.append(res_path)
			entry = da.get_next()
		da.list_dir_end()

	_scanned_assets_by_mod[mod_id] = found.duplicate()
	return found


func _cleanup_warmup_root() -> void:
	if _warmup_root != null and is_instance_valid(_warmup_root):
		_warmup_root.queue_free()
	_warmup_root = null
	_warmup_frames_left = 0


func _touch_lru(slot_id: int) -> void:
	_cached_order.erase(slot_id)
	_cached_order.append(slot_id)


func _evict_to_limit(limit: int, keep_slot: int = -1) -> void:
	var max_keep: int = maxi(0, limit)
	while _cached_order.size() > max_keep:
		var evict_idx: int = -1
		for i in range(_cached_order.size()):
			var cand: int = int(_cached_order[i])
			if cand != keep_slot:
				evict_idx = i
				break
		if evict_idx < 0:
			break
		var victim: int = int(_cached_order[evict_idx])
		_cached_order.remove_at(evict_idx)
		_cached_refs.erase(victim)
		_status_by_slot.erase(victim)


func _custom_map() -> Dictionary:
	if not Engine.has_meta("_mpm_custom_minigames"):
		return {}
	var raw = Engine.get_meta("_mpm_custom_minigames")
	if raw is Dictionary:
		return raw as Dictionary
	return {}


func request_preload(slot_id: int, loader = null, scene_tree: SceneTree = null, custom_map_override = null) -> bool:
	var cmap: Dictionary = custom_map_override as Dictionary if custom_map_override is Dictionary else _custom_map()
	if not cmap.has(slot_id):
		return false
	var spec_raw = cmap[slot_id]
	if not (spec_raw is Dictionary):
		return false
	var spec: Dictionary = spec_raw as Dictionary

	if int(_status_by_slot.get(slot_id, Status.IDLE)) == Status.READY and _cached_refs.has(slot_id):
		_touch_lru(slot_id)
		return true

	if _active_slot == slot_id:
		var cur_st: int = int(_status_by_slot.get(slot_id, Status.IDLE))
		if cur_st == Status.LOADING_RES or cur_st == Status.PREWARMING or cur_st == Status.WARMING_SHADER:
			return true

	_epoch += 1
	_active_slot = slot_id
	_pending_paths.clear()
	_inflight_paths.clear()
	_pending_prewarms.clear()
	_warmup_materials.clear()
	_cleanup_warmup_root()
	_host_tree = scene_tree
	_started_msec = Time.get_ticks_msec()

	_evict_to_limit(MAX_CACHED_SLOTS - 1, slot_id)
	_cached_refs[slot_id] = []
	_touch_lru(slot_id)

	var packed = spec.get("packed_scene", null)
	if packed is PackedScene:
		(_cached_refs[slot_id] as Array).append(packed)

	var seen: Dictionary = {}
	var add_candidate := func(p_raw) -> void:
		var p: String = str(p_raw).strip_edges()
		if p.is_empty() or seen.has(p):
			return
		if ResourceLoader.exists(p):
			seen[p] = true
			_pending_paths.append(p)

	var scene_path: String = str(spec.get("scene_path", "")).strip_edges()
	if not scene_path.is_empty() and not (packed is PackedScene):
		add_candidate.call(scene_path)

	var explicit_list = spec.get("preload_resources", null)
	var has_explicit: bool = explicit_list is Array and not (explicit_list as Array).is_empty()
	if has_explicit:
		for item in (explicit_list as Array):
			add_candidate.call(item)

	var mod_id: String = str(spec.get("mod_id", "")).strip_edges()
	var mod_dir: String = ""
	if not mod_id.is_empty() and loader != null and loader.has_method("dir_of"):
		mod_dir = str(loader.dir_of(mod_id))
	if not has_explicit and not mod_dir.is_empty():
		for scanned_path in scan_mod_assets(mod_id, mod_dir):
			add_candidate.call(scanned_path)

	var prewarm_fn = spec.get("prewarm", null)
	if prewarm_fn is Callable and (prewarm_fn as Callable).is_valid():
		_pending_prewarms.append(prewarm_fn as Callable)

	var warmup_mats = spec.get("warmup_materials", null)
	if warmup_mats is Array:
		for m in (warmup_mats as Array):
			if m is Material:
				_warmup_materials.append(m as Material)

	_status_by_slot[slot_id] = Status.LOADING_RES
	print("[MPGM-Preload] start slot=%d mod=%s queued=%d" % [slot_id, mod_id, _pending_paths.size()])
	_pump_threaded_requests()
	if _pending_paths.is_empty() and _inflight_paths.is_empty():
		_advance_after_resources()
	return true


func _pump_threaded_requests() -> void:
	while _inflight_paths.size() < MAX_INFLIGHT_LOADS and not _pending_paths.is_empty():
		var path: String = _pending_paths.pop_front()
		var err: int = ResourceLoader.load_threaded_request(path, "", false, ResourceLoader.CACHE_MODE_REUSE)
		if err == OK:
			_inflight_paths[path] = true


func _advance_after_resources() -> void:
	if _active_slot < 0:
		return
	if not _pending_prewarms.is_empty():
		_status_by_slot[_active_slot] = Status.PREWARMING
		return
	_enter_shader_warmup_or_finish()


func _enter_shader_warmup_or_finish() -> void:
	if _active_slot < 0:
		return
	var can_render_warmup: bool = (
		not _warmup_materials.is_empty()
		and _host_tree != null
		and _host_tree.root != null
		and DisplayServer.get_name() != "headless"
	)
	if can_render_warmup:
		_status_by_slot[_active_slot] = Status.WARMING_SHADER
		_spawn_warmup_viewport()
		return
	_finish_active_slot()


func _spawn_warmup_viewport() -> void:
	_cleanup_warmup_root()
	if _host_tree == null or _host_tree.root == null:
		_finish_active_slot()
		return
	var vp := SubViewport.new()
	vp.name = "MpgmPreloadWarmupVP"
	vp.size = Vector2i(8, 8)
	vp.own_world_3d = true
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var cam := Camera3D.new()
	cam.position = Vector3(0.0, 0.0, 3.0)
	vp.add_child(cam)
	var shared_box := BoxMesh.new()
	shared_box.size = Vector3(0.2, 0.2, 0.2)
	for m in _warmup_materials:
		if m == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = shared_box
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		vp.add_child(mi)
	_host_tree.root.add_child(vp)
	_warmup_root = vp
	_warmup_frames_left = WARMUP_FRAMES


func _finish_active_slot() -> void:
	var slot_id: int = _active_slot
	_cleanup_warmup_root()
	_warmup_materials.clear()
	_active_slot = -1
	if slot_id >= 0:
		_status_by_slot[slot_id] = Status.READY
		var refs = _cached_refs.get(slot_id, [])
		var ref_count: int = (refs as Array).size() if refs is Array else 0
		var elapsed_ms: int = maxi(0, Time.get_ticks_msec() - _started_msec)
		print("[MPGM-Preload] ready slot=%d cached=%d elapsed_ms=%d" % [slot_id, ref_count, elapsed_ms])


func tick(_delta: float) -> void:
	if _active_slot < 0:
		return
	var epoch_snap: int = _epoch
	var st: int = int(_status_by_slot.get(_active_slot, Status.IDLE))
	var start_usec: int = Time.get_ticks_usec()

	if st == Status.LOADING_RES:
		for raw_p in _inflight_paths.keys().duplicate():
			var p: String = str(raw_p)
			var load_st: int = ResourceLoader.load_threaded_get_status(p)
			if load_st == ResourceLoader.THREAD_LOAD_LOADED:
				var res = ResourceLoader.load_threaded_get(p)
				if epoch_snap != _epoch or _active_slot < 0:
					return
				if res != null:
					var bucket = _cached_refs.get(_active_slot, null)
					if bucket is Array:
						(bucket as Array).append(res)
					if res is Shader:
						var sm := ShaderMaterial.new()
						sm.shader = res as Shader
						_warmup_materials.append(sm)
				_inflight_paths.erase(p)
			elif load_st == ResourceLoader.THREAD_LOAD_FAILED or load_st == ResourceLoader.THREAD_LOAD_INVALID_RESOURCE:
				_inflight_paths.erase(p)
			if Time.get_ticks_usec() - start_usec >= FRAME_BUDGET_USEC:
				break
		if Time.get_ticks_usec() - start_usec < FRAME_BUDGET_USEC:
			_pump_threaded_requests()
		if _pending_paths.is_empty() and _inflight_paths.is_empty():
			_advance_after_resources()
		return

	if st == Status.PREWARMING:
		while not _pending_prewarms.is_empty():
			var fn: Callable = _pending_prewarms[0]
			if not fn.is_valid():
				_pending_prewarms.pop_front()
				continue
			var out = fn.call()
			if epoch_snap != _epoch or _active_slot < 0:
				return
			var step_done: bool = true
			if out is bool:
				step_done = bool(out)
			elif out is Dictionary:
				var d: Dictionary = out as Dictionary
				step_done = bool(d.get("done", true))
				var refs_arr = d.get("refs", null)
				if refs_arr is Array:
					var bucket = _cached_refs.get(_active_slot, null)
					if bucket is Array:
						for r in (refs_arr as Array):
							if r != null:
								(bucket as Array).append(r)
				var mats_arr = d.get("materials", null)
				if mats_arr is Array:
					for m in (mats_arr as Array):
						if m is Material:
							_warmup_materials.append(m as Material)
			if not step_done:
				break
			_pending_prewarms.pop_front()
			if Time.get_ticks_usec() - start_usec >= FRAME_BUDGET_USEC:
				break
		if _pending_prewarms.is_empty():
			_enter_shader_warmup_or_finish()
		return

	if st == Status.WARMING_SHADER:
		_warmup_frames_left -= 1
		if _warmup_frames_left <= 0:
			_finish_active_slot()


func cancel_all() -> void:
	_epoch += 1
	_active_slot = -1
	_pending_paths.clear()
	_inflight_paths.clear()
	_pending_prewarms.clear()
	_warmup_materials.clear()
	_cleanup_warmup_root()
	_cached_order.clear()
	_cached_refs.clear()
	_status_by_slot.clear()
	_host_tree = null


func get_status(slot_id: int) -> int:
	return int(_status_by_slot.get(slot_id, Status.IDLE))


func is_ready(slot_id: int) -> bool:
	return get_status(slot_id) == Status.READY and _cached_refs.has(slot_id)


func get_cached_count() -> int:
	return _cached_refs.size()
