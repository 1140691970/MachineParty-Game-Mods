extends RefCounted

## MPGM Adaptive Network & Render Performance Optimizer (4-12P)
## - 1-4P (or 0 remote peers): Tier 0 (Official vanilla — zero throttling)
## - 5-8P:  Tier 1 (Balanced — 30Hz moving entities, 15Hz props, 10Hz decals)
## - 9-12P: Tier 2 (Full 12P — ~22Hz moving entities, ~12Hz props, 8Hz decals,
##          safe entry-only shadow budget & fixed_fps/amount_ratio GPU particle tuning)
## - Tier 3 (FPS < 35 for 3s): temporary sync step-down with hysteresis recovery at >= 50 FPS.

const META_TUNED_TIER := &"_mpgm_sync_tuned_tier"
const META_ORIG_INTERVAL := &"_mpgm_orig_rep_interval"
const META_ORIG_DELTA := &"_mpgm_orig_delta_interval"
const META_PARTICLE_TUNED := &"_mpgm_particle_tuned_tier"
const META_ORIG_FIXED_FPS := &"_mpgm_orig_fixed_fps"
const META_ORIG_AMOUNT_RATIO := &"_mpgm_orig_amount_ratio"

const CLASS_MOVING := 0
const CLASS_PROP := 1
const CLASS_DECAL := 2

static var _cached_count: int = 4
static var _cached_at_msec: int = -10000
static var _fps_accum_time: float = 0.0
static var _fps_frames: int = 0
static var _low_fps_streak: int = 0
static var _high_fps_streak: int = 0
static var _adaptive_boost: int = 0
static var _sampled_minigame_iid: int = 0
static var _tracked_syncs: Array[MultiplayerSynchronizer] = []
static var _tracked_sync_iids: Dictionary = {}
static var _low_end_gpu_checked: bool = false
static var _low_end_gpu_detected: bool = false
static var _low_end_sticky: bool = false
static var _very_low_fps_streak: int = 0
static var _low_end_recover_streak: int = 0
static var _sample_started_msec: int = 0


static func is_low_end_gpu() -> bool:
	if _low_end_gpu_checked:
		return _low_end_gpu_detected
	_low_end_gpu_checked = true
	var adapter: String = RenderingServer.get_video_adapter_name().to_lower()
	for marker in [
		"intel(r) hd",
		"intel(r) uhd",
		"intel(r) iris",
		"uhd graphics",
		"hd graphics",
		"vega 3",
		"vega 6",
		"vega 8",
		"radeon(tm) graphics",
		"radeon(tm) vega",
		"geforce gt ",
		"geforce mx",
		"gtx 6",
		"gtx 7",
		"gtx 950",
		"gtx 960",
		"rx 550",
		"rx 560",
		"microsoft basic",
		"llvmpipe",
		"swiftshader",
	]:
		if adapter.contains(marker):
			_low_end_gpu_detected = true
			break
	return _low_end_gpu_detected


static func is_low_end_mode() -> bool:
	return is_low_end_gpu() or _low_end_sticky


static func remote_peer_count() -> int:
	var ml = Engine.get_main_loop()
	if ml is SceneTree:
		var mp: MultiplayerAPI = (ml as SceneTree).get_multiplayer()
		if mp != null and mp.has_multiplayer_peer():
			return mp.get_peers().size()
	return 0


static func live_player_count() -> int:
	var now: int = Time.get_ticks_msec()
	if now - _cached_at_msec < 500:
		return _cached_count
	_cached_at_msec = now

	var count: int = 0
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var root: Window = (ml as SceneTree).root
		var pm = root.get_node_or_null("PlayerManager")
		if pm != null and "player_presences" in pm and pm.player_presences is Dictionary:
			count = (pm.player_presences as Dictionary).size()
		if count <= 0:
			var nm = root.get_node_or_null("NetworkManager")
			if nm != null and "active_backend" in nm and nm.active_backend != null:
				var backend = nm.active_backend
				if "connected_players" in backend and backend.connected_players is Dictionary:
					count = (backend.connected_players as Dictionary).size()
			if Engine.has_meta(&"mpgm_bots"):
				var bm = Engine.get_meta(&"mpgm_bots")
				if bm is Dictionary:
					var bots_dict = (bm as Dictionary).get("bots", null)
					if bots_dict is Dictionary:
						count += (bots_dict as Dictionary).size()
	if count <= 0:
		count = 4
	_cached_count = clampi(count, 1, 12)
	return _cached_count


static func reset_cache() -> void:
	_cached_at_msec = -10000
	_fps_accum_time = 0.0
	_fps_frames = 0
	_low_fps_streak = 0
	_high_fps_streak = 0
	_very_low_fps_streak = 0
	_low_end_recover_streak = 0
	_adaptive_boost = 0
	_sample_started_msec = Time.get_ticks_msec()
	_tracked_syncs.clear()
	_tracked_sync_iids.clear()


static func tier_for_count(count: int) -> int:
	if count <= 4:
		return 0
	if count <= 8:
		return 1
	return 2


static func effective_tier(count: int = -1) -> int:
	var c: int = count if count > 0 else live_player_count()
	var base: int = tier_for_count(c)
	if base <= 0:
		return 0
	return mini(3, base + _adaptive_boost)


static func effective_net_tier(count: int = -1) -> int:
	if remote_peer_count() <= 0:
		return 0
	return effective_tier(count)


static func get_snapshot_interval(base_interval: float = 0.05) -> float:
	var tier: int = effective_net_tier()
	match tier:
		0:
			return base_interval
		1:
			return maxf(base_interval, 0.045)
		2:
			return maxf(base_interval, 0.066)
		_:
			return maxf(base_interval, 0.075)


static func get_input_interval(base_interval: float = 0.033) -> float:
	var tier: int = effective_net_tier()
	match tier:
		0:
			return base_interval
		1:
			return maxf(base_interval, 0.045)
		_:
			return maxf(base_interval, 0.050)


static func get_bot_sync_interval(base_interval: float = 0.066) -> float:
	var tier: int = effective_net_tier()
	match tier:
		0:
			return base_interval
		1:
			return maxf(base_interval, 0.080)
		2:
			return maxf(base_interval, 0.095)
		_:
			return maxf(base_interval, 0.110)


static func _classify_synchronizer(sync: MultiplayerSynchronizer) -> int:
	var cur: Node = sync.get_parent()
	var hops: int = 0
	while cur != null and hops < 3:
		var low: String = String(cur.name).to_lower()
		if hops < 2 and (low.contains("bootprint") or low.contains("blood_splat") or low.contains("bullet_hole") or low.contains("explosion_mark") or low.contains("decal")):
			return CLASS_DECAL
		if "player_presence" in cur:
			return CLASS_MOVING
		if low.contains("player") or low.contains("vehicle") or low.contains("forklift") or low.contains("hunter") or low.contains("duck") or low.contains("character") or low.contains("roomba") or low.contains("device") or low.contains("harvester") or low.contains("train") or low.contains("van"):
			return CLASS_MOVING
		cur = cur.get_parent()
		hops += 1
	return CLASS_PROP


static func tune_synchronizer(sync: MultiplayerSynchronizer, player_count: int = -1, track: bool = true) -> void:
	if sync == null or not is_instance_valid(sync):
		return
	if track:
		var sync_iid: int = sync.get_instance_id()
		if not _tracked_sync_iids.has(sync_iid):
			_tracked_sync_iids[sync_iid] = true
			_tracked_syncs.append(sync)

	var count: int = player_count if player_count > 0 else live_player_count()
	var tier: int = effective_net_tier(count)

	if not sync.has_meta(META_ORIG_INTERVAL):
		sync.set_meta(META_ORIG_INTERVAL, float(sync.replication_interval))
		sync.set_meta(META_ORIG_DELTA, float(sync.delta_interval))

	if sync.has_meta(META_TUNED_TIER):
		var prev_tier: int = int(sync.get_meta(META_TUNED_TIER))
		if tier == prev_tier:
			return
	sync.set_meta(META_TUNED_TIER, tier)

	var orig_rep: float = float(sync.get_meta(META_ORIG_INTERVAL))
	var orig_delta: float = float(sync.get_meta(META_ORIG_DELTA))

	if tier == 0:
		# Official 1-4P (or solo host): restore exact vanilla sync intervals.
		sync.replication_interval = orig_rep
		sync.delta_interval = orig_delta
		return

	var cls: int = _classify_synchronizer(sync)
	var target_rep: float = orig_rep
	var target_delta: float = orig_delta
	match tier:
		1:
			if cls == CLASS_MOVING:
				target_rep = 0.033
				target_delta = 0.050
			elif cls == CLASS_DECAL:
				target_rep = 0.100
				target_delta = 0.100
			else:
				target_rep = 0.066
				target_delta = 0.080
		2:
			if cls == CLASS_MOVING:
				target_rep = 0.045
				target_delta = 0.066
			elif cls == CLASS_DECAL:
				target_rep = 0.125
				target_delta = 0.125
			else:
				target_rep = 0.085
				target_delta = 0.100
		_:
			if cls == CLASS_MOVING:
				target_rep = 0.055
				target_delta = 0.080
			elif cls == CLASS_DECAL:
				target_rep = 0.150
				target_delta = 0.150
			else:
				target_rep = 0.100
				target_delta = 0.125

	# Never speed up a synchronizer that was already configured slower than our target.
	sync.replication_interval = maxf(orig_rep, target_rep)
	sync.delta_interval = maxf(orig_delta, target_delta)


static func _collect_synced_amount_ratios(sync: MultiplayerSynchronizer, out_iids: Dictionary) -> void:
	if sync == null or not is_instance_valid(sync):
		return
	var cfg: SceneReplicationConfig = sync.replication_config
	if cfg == null:
		return
	var root_node: Node = sync.get_node_or_null(sync.root_path)
	if root_node == null or not is_instance_valid(root_node):
		return
	for prop_path in cfg.get_properties():
		if prop_path.get_subname_count() <= 0:
			continue
		if String(prop_path.get_subname(0)) != "amount_ratio":
			continue
		var node_rel: String = String(prop_path.get_concatenated_names())
		var target_node: Node = root_node if (node_rel.is_empty() or node_rel == ".") else root_node.get_node_or_null(NodePath(node_rel))
		if target_node != null and is_instance_valid(target_node):
			out_iids[target_node.get_instance_id()] = true


static func tune_particles(gp: GPUParticles3D, tier: int, synced_ratio_iids: Dictionary = {}) -> void:
	if gp == null or not is_instance_valid(gp):
		return
	if not gp.has_meta(META_ORIG_FIXED_FPS):
		gp.set_meta(META_ORIG_FIXED_FPS, int(gp.fixed_fps))
		gp.set_meta(META_ORIG_AMOUNT_RATIO, float(gp.amount_ratio))

	var low_end: bool = is_low_end_mode()
	var effective_p_tier: int = tier + (10 if low_end else 0)
	if gp.has_meta(META_PARTICLE_TUNED) and int(gp.get_meta(META_PARTICLE_TUNED)) == effective_p_tier:
		return
	gp.set_meta(META_PARTICLE_TUNED, effective_p_tier)

	var orig_fps: int = int(gp.get_meta(META_ORIG_FIXED_FPS))
	var orig_ratio: float = float(gp.get_meta(META_ORIG_AMOUNT_RATIO))
	var is_synced_ratio: bool = synced_ratio_iids.has(gp.get_instance_id())

	if tier <= 1 and not low_end:
		gp.fixed_fps = orig_fps
		if not is_synced_ratio:
			gp.amount_ratio = orig_ratio
		return

	# Never mutate gp.amount at runtime (avoids Vulkan/D3D12 GPU SSBO reallocation freeze/CTD).
	var target_fps: int = 20 if low_end else 30
	if orig_fps == 0 or orig_fps > target_fps:
		gp.fixed_fps = target_fps
	var target_ratio: float = 0.50 if low_end else 0.65
	if not is_synced_ratio and int(gp.amount) > 12:
		gp.amount_ratio = minf(orig_ratio, target_ratio)


static func _tune_world_environment(we: WorldEnvironment, tier: int, low_end: bool) -> void:
	if we == null or not is_instance_valid(we) or we.environment == null:
		return
	if tier < 2 and not low_end:
		return
	if not we.has_meta(&"_mpgm_env_duped"):
		we.environment = we.environment.duplicate() as Environment
		we.set_meta(&"_mpgm_env_duped", true)
	var env: Environment = we.environment
	if env == null:
		return
	env.ssao_enabled = false
	env.ssil_enabled = false
	env.ssr_enabled = false
	env.sdfgi_enabled = false
	env.volumetric_fog_enabled = false
	if low_end:
		env.glow_enabled = false


static func _retune_tracked_synchronizers(count: int) -> void:
	for i in range(_tracked_syncs.size() - 1, -1, -1):
		var sync: MultiplayerSynchronizer = _tracked_syncs[i]
		if sync == null or not is_instance_valid(sync) or not sync.is_inside_tree():
			if sync != null:
				_tracked_sync_iids.erase(sync.get_instance_id())
			_tracked_syncs.remove_at(i)
			continue
		tune_synchronizer(sync, count, false)
	for raw_iid in _tracked_sync_iids.keys().duplicate():
		var inst = instance_from_id(int(raw_iid))
		if inst == null or not is_instance_valid(inst):
			_tracked_sync_iids.erase(raw_iid)


static func sample_fps_and_adapt(minigame_root: Node, delta: float) -> void:
	if minigame_root == null or not is_instance_valid(minigame_root):
		return
	var iid: int = minigame_root.get_instance_id()
	if iid != _sampled_minigame_iid:
		_sampled_minigame_iid = iid
		reset_cache()
	if not DisplayServer.window_is_focused():
		_fps_accum_time = 0.0
		_fps_frames = 0
		return
	if Time.get_ticks_msec() - _sample_started_msec < 3000:
		return
	_fps_accum_time += delta
	_fps_frames += 1
	if _fps_accum_time < 1.0:
		return
	var avg_fps: float = float(_fps_frames) / maxf(_fps_accum_time, 0.001)
	_fps_accum_time = 0.0
	_fps_frames = 0
	if not _low_end_sticky and avg_fps < 30.0:
		_very_low_fps_streak += 1
		_low_end_recover_streak = 0
		if _very_low_fps_streak >= 4:
			_low_end_sticky = true
	elif _low_end_sticky and avg_fps >= 50.0:
		_very_low_fps_streak = 0
		_low_end_recover_streak += 1
		if _low_end_recover_streak >= 8:
			_low_end_sticky = false
			_low_end_recover_streak = 0
	else:
		_very_low_fps_streak = 0
		_low_end_recover_streak = 0
	var count: int = live_player_count()
	if count >= 5 and avg_fps < 35.0:
		_high_fps_streak = 0
		_low_fps_streak += 1
		if _adaptive_boost == 0 and _low_fps_streak >= 3:
			_adaptive_boost = 1
			_retune_tracked_synchronizers(count)
	elif _adaptive_boost > 0 and avg_fps >= 50.0:
		_low_fps_streak = 0
		_high_fps_streak += 1
		if _high_fps_streak >= 4:
			_adaptive_boost = 0
			_retune_tracked_synchronizers(count)
	else:
		_low_fps_streak = 0
		_high_fps_streak = 0


static func tune_minigame_subtree(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	reset_cache()
	_sampled_minigame_iid = root.get_instance_id()
	var count: int = live_player_count()
	var tier: int = effective_tier(count)
	_apply_subtree_tuning(root, count, tier)


static func _apply_subtree_tuning(root: Node, count: int, tier: int) -> void:
	var low_end: bool = is_low_end_mode()
	var syncs: Array[MultiplayerSynchronizer] = []
	var particles: Array[GPUParticles3D] = []
	var lights: Array[Light3D] = []
	var dir_lights: Array[DirectionalLight3D] = []
	var world_envs: Array[WorldEnvironment] = []
	var synced_ratio_iids: Dictionary = {}

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MultiplayerSynchronizer:
			var sync: MultiplayerSynchronizer = cur as MultiplayerSynchronizer
			syncs.append(sync)
			_collect_synced_amount_ratios(sync, synced_ratio_iids)
		elif (tier >= 2 or low_end) and cur is GPUParticles3D:
			particles.append(cur as GPUParticles3D)
		elif (tier >= 2 or low_end) and cur is WorldEnvironment:
			world_envs.append(cur as WorldEnvironment)
		elif (tier >= 2 or low_end) and cur is DirectionalLight3D:
			var dl: DirectionalLight3D = cur as DirectionalLight3D
			if dl.shadow_enabled:
				dir_lights.append(dl)
		elif (tier >= 2 or low_end) and cur is Light3D and not (cur is DirectionalLight3D):
			var l3: Light3D = cur as Light3D
			if l3.shadow_enabled:
				lights.append(l3)
		for ch in cur.get_children():
			stack.append(ch)

	for sync in syncs:
		tune_synchronizer(sync, count, true)
	for gp in particles:
		tune_particles(gp, tier, synced_ratio_iids)
	for we in world_envs:
		_tune_world_environment(we, tier, low_end)

	var max_shadow_lights: int = 0 if low_end else (999 if tier <= 1 else 2)
	if lights.size() > max_shadow_lights:
		for i in range(max_shadow_lights, lights.size()):
			lights[i].shadow_enabled = false

	if low_end and not dir_lights.is_empty():
		dir_lights[0].directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
		dir_lights[0].directional_shadow_max_distance = minf(float(dir_lights[0].directional_shadow_max_distance), 45.0)
		for i in range(1, dir_lights.size()):
			dir_lights[i].shadow_enabled = false
