extends "res://minigames/junk_platform/scripts/junk_handler.gd"

## 4-12P JunkPlatformJunkHandler override:
## 1. Scales max_junk dynamically with player count (default 40 * ceil(N/4) or N*12) so 16 platforms never starve.
## 2. Recycles idle stationary cubes resting on platforms after 25s so new cubes always fall until platforms collapse.

@export var mpgm_stuck_recycle_time: float = 25.0
@export var mpgm_stuck_speed_threshold: float = 0.22

var _mpgm_idle_time: Dictionary = {}
var _mpgm_recycle_accum: float = 0.0
var _mpgm_sync_tuned: Dictionary = {}


func _physics_process(_delta: float) -> void:
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		_mpgm_recycle_accum += _delta
		if _mpgm_recycle_accum >= 0.25:
			var step: float = _mpgm_recycle_accum
			_mpgm_recycle_accum = 0.0
			_mpgm_tune_cube_syncs()
			_mpgm_recycle_stuck_junk(step)
	super(_delta)


func _mpgm_tune_cube_syncs() -> void:
	if junk_instances.size() <= 8:
		return
	for k in junk_instances.keys():
		var junk = junk_instances[k]
		if junk == null or not is_instance_valid(junk):
			_mpgm_sync_tuned.erase(k)
			continue
		if _mpgm_sync_tuned.has(k):
			continue
		_mpgm_sync_tuned[k] = true
		var stack: Array[Node] = [junk]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is MultiplayerSynchronizer:
				var sync := cur as MultiplayerSynchronizer
				sync.replication_interval = maxf(sync.replication_interval, 0.045)
				sync.delta_interval = maxf(sync.delta_interval, 0.045)
			for ch in cur.get_children():
				stack.append(ch)


func set_active(_active: bool):
	_mpgm_idle_time.clear()
	_mpgm_sync_tuned.clear()
	if _active and multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		var pcount: int = spawn_points.size()
		if pcount <= 0 and PlayerManager != null and PlayerManager.player_presences != null:
			pcount = PlayerManager.player_presences.size()
		if pcount > 8:
			spawn_interval = 4.2
			min_spawn_interval = 2.3
		else:
			spawn_interval = 3.8
			min_spawn_interval = 2.0
		time_to_spawn_interval_limit = 35.0
		elapsed = 0.0
	super(_active)


func _mpgm_recycle_stuck_junk(delta: float) -> void:
	if not active:
		_mpgm_idle_time.clear()
		return

	for k in junk_instances.keys():
		var junk = junk_instances[k]
		if junk == null or not is_instance_valid(junk):
			_mpgm_idle_time.erase(k)
			continue
		if not junk.active:
			_mpgm_idle_time[k] = 0.0
			continue
		if junk.held_by != null or junk.held_by_player != null:
			_mpgm_idle_time[k] = 0.0
			continue
		if junk.linear_velocity.length() > mpgm_stuck_speed_threshold:
			_mpgm_idle_time[k] = 0.0
			continue

		var idle: float = float(_mpgm_idle_time.get(k, 0.0)) + delta
		if idle < mpgm_stuck_recycle_time:
			_mpgm_idle_time[k] = idle
			continue

		_mpgm_idle_time[k] = 0.0
		junk.reset_rpc.rpc()
		caught_junk.append(junk)
