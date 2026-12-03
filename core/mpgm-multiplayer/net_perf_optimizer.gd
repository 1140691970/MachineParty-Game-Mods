extends RefCounted

## MPGM Adaptive Network & Render Performance Optimizer (4-12P)
## - 1-4P:  Tier 0 (Official vanilla — zero throttling, 100% native smoothness)
## - 5-8P:  Tier 1 (Balanced — 30Hz player sync, ~18Hz prop sync, 15Hz bot sync)
## - 9-12P: Tier 2 (Full 12P — ~22Hz player sync, ~13Hz prop sync, 12.5Hz bot sync,
##          shadow light budget & GPU particle fill-rate tuning across all peers)

const META_TUNED_TIER := &"_mpgm_sync_tuned_tier"
const META_ORIG_INTERVAL := &"_mpgm_orig_rep_interval"
const META_ORIG_DELTA := &"_mpgm_orig_delta_interval"
const META_PARTICLE_TUNED := &"_mpgm_particle_tuned_tier"
const META_ORIG_PARTICLE_AMT := &"_mpgm_orig_particle_amount"

static var _cached_count: int = 4
static var _cached_at_msec: int = -10000
static var _fps_accum_time: float = 0.0
static var _fps_frames: int = 0
static var _low_fps_streak: int = 0
static var _adaptive_boost: int = 0
static var _sampled_minigame_iid: int = 0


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
	_adaptive_boost = 0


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


static func get_snapshot_interval(base_interval: float = 0.05) -> float:
	var tier: int = effective_tier()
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
	var tier: int = effective_tier()
	match tier:
		0:
			return base_interval
		1:
			return maxf(base_interval, 0.045)
		_:
			return maxf(base_interval, 0.050)


static func get_bot_sync_interval(base_interval: float = 0.066) -> float:
	var tier: int = effective_tier()
	match tier:
		0:
			return base_interval
		1:
			return maxf(base_interval, 0.080)
		2:
			return maxf(base_interval, 0.095)
		_:
			return maxf(base_interval, 0.110)


static func _is_player_synchronizer(sync: MultiplayerSynchronizer) -> bool:
	var cur: Node = sync.get_parent()
	var hops: int = 0
	while cur != null and hops < 3:
		if "player_presence" in cur:
			return true
		var low: String = String(cur.name).to_lower()
		if low.contains("player") or low.contains("vehicle") or low.contains("hunter") or low.contains("duck") or low.contains("character"):
			return true
		cur = cur.get_parent()
		hops += 1
	return false


static func tune_synchronizer(sync: MultiplayerSynchronizer, player_count: int = -1) -> void:
	if sync == null or not is_instance_valid(sync):
		return
	var count: int = player_count if player_count > 0 else live_player_count()
	var tier: int = effective_tier(count)

	if not sync.has_meta(META_ORIG_INTERVAL):
		sync.set_meta(META_ORIG_INTERVAL, float(sync.replication_interval))
		sync.set_meta(META_ORIG_DELTA, float(sync.delta_interval))

	if sync.has_meta(META_TUNED_TIER):
		var prev_tier: int = int(sync.get_meta(META_TUNED_TIER))
		if tier <= prev_tier:
			return
	sync.set_meta(META_TUNED_TIER, tier)

	var orig_rep: float = float(sync.get_meta(META_ORIG_INTERVAL))
	var orig_delta: float = float(sync.get_meta(META_ORIG_DELTA))

	if tier == 0:
		# Official 1-4P: restore exact vanilla sync intervals.
		sync.replication_interval = orig_rep
		sync.delta_interval = orig_delta
		return

	var is_player: bool = _is_player_synchronizer(sync)
	var target_rep: float = orig_rep
	var target_delta: float = orig_delta
	match tier:
		1:
			target_rep = 0.033 if is_player else 0.055
			target_delta = 0.033 if is_player else 0.055
		2:
			target_rep = 0.045 if is_player else 0.075
			target_delta = 0.050 if is_player else 0.075
		_:
			target_rep = 0.050 if is_player else 0.085
			target_delta = 0.066 if is_player else 0.085

	# Never speed up a synchronizer that was already configured slower than our target.
	sync.replication_interval = maxf(orig_rep, target_rep)
	sync.delta_interval = maxf(orig_delta, target_delta)


static func tune_particles(gp: GPUParticles3D, tier: int) -> void:
	if gp == null or not is_instance_valid(gp):
		return
	if not gp.has_meta(META_ORIG_PARTICLE_AMT):
		gp.set_meta(META_ORIG_PARTICLE_AMT, int(gp.amount))
	if gp.has_meta(META_PARTICLE_TUNED) and int(gp.get_meta(META_PARTICLE_TUNED)) == tier:
		return
	gp.set_meta(META_PARTICLE_TUNED, tier)
	var orig_amt: int = int(gp.get_meta(META_ORIG_PARTICLE_AMT))
	if tier <= 1 or orig_amt <= 12:
		gp.amount = orig_amt
		return
	var ratio: float = 0.50 if tier >= 3 else 0.65
	var min_amt: int = 6 if tier >= 3 else 8
	gp.amount = maxi(min_amt, int(round(float(orig_amt) * ratio)))


static func sample_fps_and_adapt(minigame_root: Node, delta: float) -> void:
	if minigame_root == null or not is_instance_valid(minigame_root):
		return
	var iid: int = minigame_root.get_instance_id()
	if iid != _sampled_minigame_iid:
		_sampled_minigame_iid = iid
		reset_cache()
	if _adaptive_boost >= 1:
		return
	_fps_accum_time += delta
	_fps_frames += 1
	if _fps_accum_time < 1.0:
		return
	var avg_fps: float = float(_fps_frames) / maxf(_fps_accum_time, 0.001)
	_fps_accum_time = 0.0
	_fps_frames = 0
	var count: int = live_player_count()
	if count >= 5 and avg_fps < 40.0:
		_low_fps_streak += 1
		if _low_fps_streak >= 2:
			_adaptive_boost = 1
			_apply_subtree_tuning(minigame_root, count, effective_tier(count))
	else:
		_low_fps_streak = 0


static func tune_minigame_subtree(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	reset_cache()
	_sampled_minigame_iid = root.get_instance_id()
	var count: int = live_player_count()
	var tier: int = effective_tier(count)
	_apply_subtree_tuning(root, count, tier)


static func _apply_subtree_tuning(root: Node, count: int, tier: int) -> void:
	var max_shadow_lights: int = 999 if tier <= 1 else (3 if tier == 2 else 2)
	var shadow_lights_seen: int = 0

	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MultiplayerSynchronizer:
			tune_synchronizer(cur as MultiplayerSynchronizer, count)
		elif tier >= 2 and cur is GPUParticles3D:
			tune_particles(cur as GPUParticles3D, tier)
		elif tier >= 2 and cur is Light3D and not (cur is DirectionalLight3D):
			var l3: Light3D = cur as Light3D
			if l3.shadow_enabled:
				shadow_lights_seen += 1
				if shadow_lights_seen > max_shadow_lights:
					l3.shadow_enabled = false
		for ch in cur.get_children():
			stack.append(ch)
