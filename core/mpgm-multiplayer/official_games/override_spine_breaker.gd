extends "res://minigames/spine_breaker/scripts/spine_breaker.gd"

## 4-12P compatibility override for SpineBreaker.
## Supports 1-3 coordinated devices (<=6 -> 1, 7-10 -> 2, 11-16 -> 3),
## strict per-player attachment exclusivity, nearest-free-target retargeting,
## T51 await-race protection, stepped device retirement to 1v1 endgame (<=8 -> 2, <=4 -> 1),
## per-round device reset, and 25-point navmesh-verified spawn pool.

var mpgm_owns_spawns: bool = true
var _mpgm_disconnected_ids: Dictionary = {}

const _DEVICE_SCENE := "res://minigames/spine_breaker/components/device/spine_breaker_device.tscn"
const _DEVICE_FUSE: Array[float] = [20.0, 15.0, 12.0]
const _DEVICE_WAIT: Array[float] = [3.0, 2.0, 1.5]
const _DEVICE_SPEED: Array[float] = [1.0, 1.15, 1.22]
const _DEVICE_TINT: Array[Color] = [
	Color.WHITE,
	Color(1.0, 0.25, 0.2),
	Color(1.0, 0.65, 0.15),
]
const _POOL_BY_COUNT := {
	2: 8,
	3: 10,
	4: 10,
	5: 13,
	6: 16,
	7: 20,
}
const _POOL_BAKED: Array = [
	[Vector3(3.05, 0.0, 2.85), 43.0],
	[Vector3(7.20, 0.0, -1.58), 42.0],
	[Vector3(9.49, 0.0, 3.17), 42.0],
	[Vector3(0.15, 0.0, 6.38), 298.0],
	[Vector3(-5.92, 0.0, 6.82), 283.0],
	[Vector3(10.09, 0.0, 6.86), 43.0],
	[Vector3(13.09, 0.0, 4.86), 43.0],
	[Vector3(15.08, 0.0, -1.14), 43.0],
	[Vector3(15.07, 0.0, -4.14), 43.0],
	[Vector3(6.10, 0.0, 1.84), 43.0],
	[Vector3(-0.91, 0.0, 1.80), 358.0],
	[Vector3(3.07, 0.0, -2.18), 43.0],
	[Vector3(-6.93, 0.0, -0.19), 283.0],
	[Vector3(-7.93, 0.0, -3.20), 238.0],
	[Vector3(-6.91, 0.0, 2.81), 313.0],
	[Vector3(-9.89, 0.0, 6.80), 313.0],
	[Vector3(-13.92, 0.0, 1.78), 313.0],
	[Vector3(-13.97, 0.0, -5.22), 253.0],
	[Vector3(-11.98, 0.0, -10.22), 208.0],
	[Vector3(-4.98, 0.0, -10.21), 238.0],
	[Vector3(4.02, 0.0, -10.18), 148.0],
	[Vector3(10.02, 0.0, -10.14), 133.0],
	[Vector3(14.01, 0.0, -12.13), 133.0],
	[Vector3(2.06, 0.0, -6.20), 118.0],
	[Vector3(-1.94, 0.0, -7.20), 118.0],
]

var _mpgm_devices: Array = []
var _mpgm_active_device_count: int = 1
var _mpgm_kills_started: int = 0
var _mpgm_retired_count: int = 0
var _mpgm_counted_victims: Array = []
var _mpgm_retrying: Dictionary = {}
var _mpgm_orphan_timers: Dictionary = {}
var _mpgm_inactive_timers: Dictionary = {}


func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if not multiplayer.is_server() or not playing or finished:
		return
	var stale_ids: Array = []
	for nid in active_players.keys():
		var p = active_players[nid]
		if p == null or not is_instance_valid(p):
			stale_ids.append(nid)
	for nid in stale_ids:
		active_players.erase(nid)
		_mpgm_orphan_timers.erase(nid)
		_mpgm_inactive_timers.erase(nid)
	var zombie_ids: Array = []
	for nid in active_players.keys():
		var p = active_players[nid]
		if not p.active:
			var zacc: float = float(_mpgm_inactive_timers.get(nid, 0.0)) + delta
			if zacc >= 2.5:
				zombie_ids.append(nid)
			else:
				_mpgm_inactive_timers[nid] = zacc
		else:
			_mpgm_inactive_timers.erase(nid)
	for nid in zombie_ids:
		active_players.erase(nid)
		_mpgm_orphan_timers.erase(nid)
		_mpgm_inactive_timers.erase(nid)
		var zid: int = int(nid)
		if not dead_players.has(zid):
			dead_players.append(zid)
	if player_count > 0 and active_players.size() <= 1 and not finished:
		check_game_end()
		return
	mpgm_enforce_device_cap()
	if active_players.size() > 1 and _mpgm_unretired_devices().is_empty() and device != null and is_instance_valid(device):
		var revive_pos: Vector3 = _POOL_BAKED[0][0] as Vector3
		if device.has_method(&"mpgm_snap_to_navmesh"):
			device.mpgm_snap_to_navmesh(revive_pos)
			if device.global_position.is_finite() and device.global_position.y >= -2.0 and device.global_position.y <= 2.5:
				revive_pos = device.global_position
		if device.has_method(&"zz_mpgm_unretire_rpc"):
			device.zz_mpgm_unretire_rpc.rpc(revive_pos)
		else:
			if "mpgm_retired" in device:
				device.mpgm_retired = false
			device.deactivated = false
			device.attached_to = null
			device.is_attached = false
			device.breaking_spine = false
			device.can_kick = true
			device.can_proximity_target = true
			device.can_proximity_attach = true
			device.set_visibility_rpc.rpc(true)
			device.call_deferred(&"set_collision_layer_value", 1, true)
			device.call_deferred(&"set_collision_mask_value", 1, true)
		choose_new_target(device)

	for nid in active_players.keys():
		var p = active_players[nid]
		if not p.active or not p.has_spine_breaker:
			_mpgm_orphan_timers.erase(nid)
			continue
		var owned := false
		for d in _mpgm_devices:
			if not is_instance_valid(d) or ("mpgm_retired" in d and d.mpgm_retired):
				continue
			if d.attached_to == p:
				owned = true
				break
			if d.state_machine != null and d.state_machine.current_state != null:
				if String(d.state_machine.current_state.name) == "BreakSpine" and d.state_machine.current_state.get("target") == p:
					owned = true
					break
		if owned:
			_mpgm_orphan_timers.erase(nid)
		else:
			var acc: float = float(_mpgm_orphan_timers.get(nid, 0.0)) + delta
			if acc >= 0.6:
				_mpgm_orphan_timers.erase(nid)
				p.set_spine_breaker_rpc.rpc(false)
			else:
				_mpgm_orphan_timers[nid] = acc


static func _unlock_spawners(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is MultiplayerSpawner:
		var sp: MultiplayerSpawner = node as MultiplayerSpawner
		if sp.spawn_limit > 0:
			sp.spawn_limit = 0
	for ch in node.get_children():
		_unlock_spawners(ch)


func _ready() -> void:
	_unlock_spawners(self)
	_fill_spawn_pool()
	super._ready()
	_mpgm_devices = [device]
	if device != null and is_instance_valid(device):
		if "mpgm_index" in device:
			device.mpgm_index = 1
		if multiplayer.is_server():
			if device.request_new_target.is_connected(_on_device_requested_target):
				device.request_new_target.disconnect(_on_device_requested_target)
			var cb := _on_device_requested_target_dev.bind(device)
			if not device.request_new_target.is_connected(cb):
				device.request_new_target.connect(cb)


func _fill_spawn_pool() -> void:
	if player_spawn_positions_node == null:
		return
	var have := player_spawn_positions_node.get_child_count()
	for i in range(have, _POOL_BAKED.size()):
		var row: Array = _POOL_BAKED[i]
		var m := Marker3D.new()
		m.name = "MPGMSpinePool%d" % i
		player_spawn_positions_node.add_child(m)
		m.global_position = row[0] as Vector3
		m.rotation_degrees = Vector3(0.0, float(row[1]), 0.0)


func _want_devices(n: int) -> int:
	if n <= 6:
		return 1
	if n <= 10:
		return 2
	return 3


func _max_devices_for_survivors(rem_alive: int) -> int:
	if rem_alive <= 4:
		return 1
	if rem_alive <= 8:
		return 2
	return 3


func _mpgm_unretired_devices() -> Array:
	var out: Array = []
	for d in _mpgm_devices:
		if is_instance_valid(d) and not ("mpgm_retired" in d and d.mpgm_retired):
			out.append(d)
	return out


func _mpgm_count_alive_uncounted() -> int:
	var count: int = 0
	for nid in active_players.keys():
		var p = active_players[nid]
		if p == null or not is_instance_valid(p) or not p.active:
			continue
		if not _mpgm_counted_victims.has(int(nid)):
			count += 1
	return count


func _wait_for_device(d) -> float:
	var i: int = 0
	if d != null and is_instance_valid(d) and "mpgm_index" in d:
		i = maxi(0, int(d.mpgm_index) - 1)
	return _DEVICE_WAIT[mini(i, _DEVICE_WAIT.size() - 1)]


func _tint_device(d, c: Color) -> void:
	if d == null or not is_instance_valid(d):
		return
	for mi in d.find_children("", "MeshInstance3D", true, false):
		if not mi.visible or mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var src = mi.get_active_material(s)
			if not (src is StandardMaterial3D):
				continue
			var sd: StandardMaterial3D = src as StandardMaterial3D
			if "mpgm_tex_key" in d and d.mpgm_tex_key == "" and sd.albedo_texture != null:
				var fname: String = str(sd.albedo_texture.resource_path).get_file()
				var us: int = fname.rfind("_")
				d.mpgm_tex_key = fname.substr(us + 1) if us >= 0 else fname
			if c == Color.WHITE or mi.get_surface_override_material(s) != null:
				continue
			var m: StandardMaterial3D = sd.duplicate() as StandardMaterial3D
			m.albedo_color = c
			mi.set_surface_override_material(s, m)


func spawn_players():
	_unlock_spawners(self)
	var want_count: int = PlayerManager.player_presences.size()
	zz_mpgm_ensure_devices_rpc.rpc(_want_devices(want_count))
	_mpgm_kills_started = 0
	_mpgm_retired_count = 0
	_mpgm_counted_victims.clear()
	_mpgm_retrying.clear()
	_mpgm_orphan_timers.clear()
	_mpgm_inactive_timers.clear()
	zz_mpgm_device_reset_rpc.rpc()

	if player_spawn_positions_node != null and player_spawn_positions_node.get_child_count() < want_count:
		_fill_spawn_pool()

	player_count = want_count
	_mpgm_disconnected_ids.clear()
	var picks: Array = _pick_spaced_spawns(want_count)

	for i in want_count:
		var network_id: int = PlayerManager.player_presences.keys()[i]
		var row: Array = picks[i]
		var player_character = player_scene.instantiate()
		players_node.add_child(player_character, true)
		player_character.set_player_presence.rpc(network_id)
		player_character.setup_rpc.rpc(row[0] as Vector3, device.get_path(), Vector3(0.0, float(row[1]), 0.0))
		player_character.set_manager_from_path_rpc.rpc(String(self.get_path()))
		if player_character.has_signal(&"emit_died") and not player_character.emit_died.is_connected(_on_player_died):
			player_character.emit_died.connect(_on_player_died)
		elif player_character.has_signal(&"died") and not player_character.died.is_connected(_on_player_died):
			player_character.died.connect(_on_player_died)
		players[network_id] = player_character
		active_players[network_id] = player_character
		player_scores[network_id] = 0

	var player_pts: Array = []
	for r in picks:
		player_pts.append(r[0])
	_place_devices_away(player_pts)

	for d in _mpgm_devices:
		if is_instance_valid(d):
			d.set_players_node(players_node)


func _place_devices_away(player_pts: Array) -> void:
	var enabled: int = clampi(int(_POOL_BY_COUNT.get(player_pts.size(), _POOL_BAKED.size())), 1, _POOL_BAKED.size())
	var occupied: Array = player_pts.duplicate()
	var pool: Array = _POOL_BAKED.slice(0, enabled)
	pool.shuffle()
	for d in _mpgm_devices:
		if not is_instance_valid(d) or ("mpgm_retired" in d and d.mpgm_retired):
			continue
		var best_spot = null
		for gap in [8.0, 6.0, 4.0, 2.5]:
			for row in pool:
				var p: Vector3 = row[0]
				var ok: bool = true
				for q in occupied:
					if p.distance_to(q) < gap:
						ok = false
						break
				if ok:
					best_spot = p
					break
			if best_spot != null:
				break
		if best_spot != null:
			zz_mpgm_place_device_rpc.rpc(d.get_path(), best_spot)
			occupied.append(best_spot)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_place_device_rpc(dev_path: NodePath, pos: Vector3) -> void:
	var d = get_node_or_null(dev_path)
	if d != null and is_instance_valid(d):
		d.global_position = pos
		if "velocity" in d:
			d.velocity = Vector3.ZERO


func _pick_spaced_spawns(n: int) -> Array:
	var enabled: int = clampi(int(_POOL_BY_COUNT.get(n, _POOL_BAKED.size())), 1, _POOL_BAKED.size())
	var pool: Array = _POOL_BAKED.slice(0, enabled)
	pool.shuffle()
	var chosen: Array = []
	for gap in [4.0, 2.5, 1.5, 0.0]:
		chosen.clear()
		for row in pool:
			var pos: Vector3 = row[0]
			var ok := true
			for prev in chosen:
				if pos.distance_to(prev[0]) < gap:
					ok = false
					break
			if ok:
				chosen.append(row)
			if chosen.size() >= n:
				return chosen
	while chosen.size() < n:
		chosen.append(_POOL_BAKED[chosen.size() % _POOL_BAKED.size()])
	return chosen


@rpc("authority", "call_local", "reliable")
func zz_mpgm_ensure_devices_rpc(want_devs: int) -> void:
	if device == null or not is_instance_valid(device):
		return
	want_devs = clampi(want_devs, 1, 3)
	_mpgm_active_device_count = want_devs
	while _mpgm_devices.size() < want_devs:
		var ps := load(_DEVICE_SCENE) as PackedScene
		if ps == null:
			break
		var idx := _mpgm_devices.size()
		var d = ps.instantiate()
		d.name = "MPGMDevice%d" % (idx + 1)
		device.get_parent().add_child(d)
		d.game_instance = self
		if "mpgm_index" in d:
			d.mpgm_index = idx + 1
		d.global_position = device.global_position + Vector3(float(idx) * 2.5, 0.0, 0.0)
		for other in _mpgm_devices:
			if is_instance_valid(other):
				d.add_collision_exception_with(other)
				other.add_collision_exception_with(d)
		_mpgm_devices.append(d)
		if multiplayer.is_server():
			d.request_new_target.connect(_on_device_requested_target_dev.bind(d))

	for i in _mpgm_devices.size():
		var d = _mpgm_devices[i]
		if not is_instance_valid(d):
			continue
		if "mpgm_index" in d:
			d.mpgm_index = i + 1
		var fuse: float = _DEVICE_FUSE[mini(i, _DEVICE_FUSE.size() - 1)]
		var sp: float = _DEVICE_SPEED[mini(i, _DEVICE_SPEED.size() - 1)]
		var tint: Color = _DEVICE_TINT[mini(i, _DEVICE_TINT.size() - 1)]
		d.activation_duration = fuse
		if "mpgm_speed_base" in d:
			if d.mpgm_speed_base.is_empty():
				d.mpgm_speed_base = [d.default_speed, d.new_target_speed, d.speed_increase_over_time]
			d.default_speed = d.mpgm_speed_base[0] * sp
			d.new_target_speed = d.mpgm_speed_base[1] * sp
			d.speed_increase_over_time = d.mpgm_speed_base[2] * sp
		if "mpgm_tint" in d:
			d.mpgm_tint = tint
		_tint_device(d, tint)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_device_reset_rpc() -> void:
	for i in _mpgm_devices.size():
		var d = _mpgm_devices[i]
		if not is_instance_valid(d):
			continue
		if d.attached_to != null and is_instance_valid(d.attached_to):
			var victim = d.attached_to
			victim.has_spine_breaker = false
			if "mpgm_current_device" in victim:
				victim.mpgm_current_device = null
			if victim.has_method("mpgm_set_visual_tint"):
				victim.mpgm_set_visual_tint(Color.WHITE)
			if victim.spine_breaker_visual != null:
				victim.spine_breaker_visual.visible = false
			if victim.has_method("set_spinebreaker_visuals"):
				victim.set_spinebreaker_visuals()

		d.attached_to = null
		d.is_attached = false
		d.breaking_spine = false
		d.deactivated = false
		d.active = false
		if "_mpgm_stuck_attached_t" in d:
			d._mpgm_stuck_attached_t = 0.0
			d._mpgm_invalid_attached_t = 0.0
			d._mpgm_break_hang_t = 0.0
			d._mpgm_idle_stall_t = 0.0
		d.players_in_proximity.clear()
		if d.activation_timer != null:
			d.activation_timer.stop()
		if d.light_animation_player != null:
			d.light_animation_player.stop()

		if i >= _mpgm_active_device_count:
			if "mpgm_retired" in d:
				d.mpgm_retired = true
			d.attached_to = null
			d.can_kick = false
			d.can_proximity_target = false
			d.can_proximity_attach = false
			d.visible = false
			d.global_position = Vector3(0.0, -100.0, 0.0)
			if "velocity" in d:
				d.velocity = Vector3.ZERO
			d.call_deferred(&"set_collision_layer_value", 1, false)
			d.call_deferred(&"set_collision_mask_value", 1, false)
			if "player_attach_area" in d and d.player_attach_area != null:
				d.player_attach_area.set_deferred(&"monitoring", false)
			if "player_proximity_area" in d and d.player_proximity_area != null:
				d.player_proximity_area.set_deferred(&"monitoring", false)
			if d.state_machine != null:
				if multiplayer.is_server():
					d.state_machine.call_deferred(&"transition_to", &"Idle")
				else:
					d.state_machine.set_process(false)
					d.state_machine.set_physics_process(false)
			continue

		if "mpgm_retired" in d:
			d.mpgm_retired = false
		d.can_kick = true
		d.can_proximity_target = true
		d.can_proximity_attach = true
		d.visible = true
		d.set_collision_layer_value(1, true)
		d.set_collision_mask_value(1, true)
		if multiplayer.is_server():
			if "player_attach_area" in d and d.player_attach_area != null:
				d.player_attach_area.set_deferred(&"monitoring", true)
			if "player_proximity_area" in d and d.player_proximity_area != null:
				d.player_proximity_area.set_deferred(&"monitoring", true)
			if d.state_machine != null:
				d.state_machine.transition_to(&"Idle")


func _mpgm_hunting(d) -> SpineBreakerPlayer:
	if d == null or not is_instance_valid(d):
		return null
	if "mpgm_retired" in d and d.mpgm_retired:
		return null
	if d.attached_to != null and is_instance_valid(d.attached_to):
		return d.attached_to as SpineBreakerPlayer
	if d.state_machine != null and d.state_machine.current_state != null:
		var st = d.state_machine.current_state
		if String(st.name) == "Follow":
			var t = st.get("target")
			if t is SpineBreakerPlayer and is_instance_valid(t):
				return t as SpineBreakerPlayer
	return null


func mpgm_is_attached_by_other(p, me = null) -> bool:
	if p == null or not is_instance_valid(p):
		return false
	for d in _mpgm_devices:
		if d == me or not is_instance_valid(d):
			continue
		if "mpgm_retired" in d and d.mpgm_retired:
			continue
		if d.attached_to == p:
			return true
	return false


func mpgm_is_claimed_by_other(p, me) -> bool:
	if p == null or not is_instance_valid(p):
		return false
	for d in _mpgm_devices:
		if d == me or not is_instance_valid(d):
			continue
		if "mpgm_retired" in d and d.mpgm_retired:
			continue
		if _mpgm_hunting(d) == p:
			return true
	return false


func mpgm_should_yield_target(p, me) -> bool:
	if p == null or not is_instance_valid(p) or me == null or not is_instance_valid(me):
		return false
	var p_pos: Vector3 = (p as Node3D).global_position
	var my_d2: float = (me as Node3D).global_position.distance_squared_to(p_pos)
	var my_idx: int = (int(me.mpgm_index) if "mpgm_index" in me else 99)
	for d in _mpgm_devices:
		if d == me or not is_instance_valid(d):
			continue
		if "mpgm_retired" in d and d.mpgm_retired:
			continue
		if _mpgm_hunting(d) != p:
			continue
		if d.attached_to == p:
			return true
		var other_d2: float = (d as Node3D).global_position.distance_squared_to(p_pos)
		var other_idx: int = (int(d.mpgm_index) if "mpgm_index" in d else 99)
		if other_d2 + 0.01 < my_d2:
			return true
		if absf(other_d2 - my_d2) <= 0.01 and other_idx < my_idx:
			return true
	return false


func mpgm_pick_nearest_prey(me, prefer_pos: Vector3 = Vector3.INF, strict_unclaimed: bool = false) -> SpineBreakerPlayer:
	var busy: Array = []
	for d in _mpgm_devices:
		if d == me or not is_instance_valid(d):
			continue
		if "mpgm_retired" in d and d.mpgm_retired:
			continue
		var h = _mpgm_hunting(d)
		if h != null:
			busy.append(h)

	var free: Array = []
	var all: Array = []
	for p in active_players.values():
		if not is_instance_valid(p) or not p.active:
			continue
		if p.has_spine_breaker or mpgm_is_attached_by_other(p, me):
			continue
		all.append(p)
		if not busy.has(p):
			free.append(p)

	var pool: Array = (free if (strict_unclaimed or not free.is_empty()) else all)
	if pool.is_empty():
		return null
	if prefer_pos.is_finite():
		var best = null
		var best_d2: float = INF
		for p in pool:
			var d2: float = prefer_pos.distance_squared_to((p as Node3D).global_position)
			if d2 < best_d2:
				best_d2 = d2
				best = p
		return best as SpineBreakerPlayer
	return pool.pick_random() as SpineBreakerPlayer


func _schedule_target_retry(d) -> void:
	if d == null or not is_instance_valid(d) or not multiplayer.is_server():
		return
	var id: int = d.get_instance_id()
	if _mpgm_retrying.has(id):
		return
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	_mpgm_retrying[id] = true
	await tree.create_timer(1.0).timeout
	_mpgm_retrying.erase(id)
	if not is_inside_tree() or finished or active_players.size() <= 1 or not is_instance_valid(d):
		return
	if "mpgm_retired" in d and d.mpgm_retired:
		return
	if d.attached_to != null and is_instance_valid(d.attached_to):
		return
	choose_new_target(d)


func choose_new_target(which = null):
	if finished or active_players.size() <= 1:
		return
	var list: Array = ([which] if which != null else _mpgm_devices)
	for d in list:
		if not is_instance_valid(d):
			continue
		if "mpgm_retired" in d and d.mpgm_retired:
			continue
		# T51 guard: never steal an attached/executing device mid-await.
		if d.attached_to != null and is_instance_valid(d.attached_to):
			continue
		if d.state_machine != null and d.state_machine.current_state != null:
			var sname := String(d.state_machine.current_state.name)
			if sname == "Attached" or sname == "BreakSpine":
				continue

		var prefer_pos: Vector3 = (d.global_position if which != null else Vector3.INF)
		var prey := mpgm_pick_nearest_prey(d, prefer_pos)
		if prey == null:
			_schedule_target_retry(d)
			continue
		d.state_machine.transition_to(&"Follow", {
			"target": prey,
			"new_target": true,
		})
		d.start_timer()


func _on_device_requested_target_dev(d = null) -> void:
	var target_dev = (d if d != null and is_instance_valid(d) else device)
	if target_dev == null or not is_instance_valid(target_dev):
		return
	if "mpgm_retired" in target_dev and target_dev.mpgm_retired:
		return
	if multiplayer.is_server():
		target_dev.laugh_rpc.rpc()
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	var wait := _wait_for_device(target_dev)
	await tree.create_timer(wait).timeout
	if not is_inside_tree() or finished or active_players.size() <= 1 or not is_instance_valid(target_dev):
		return
	if "mpgm_retired" in target_dev and target_dev.mpgm_retired:
		return
	choose_new_target(target_dev)


func mpgm_claim_retire(victim = null) -> bool:
	if not multiplayer.is_server():
		return false
	if victim != null and is_instance_valid(victim):
		var vid := -1
		if "player_presence" in victim and victim.player_presence != null:
			vid = int(victim.player_presence.network_id)
		if vid != -1:
			if _mpgm_counted_victims.has(vid):
				return false
			_mpgm_counted_victims.append(vid)

	_mpgm_kills_started += 1
	var active_devs: int = _mpgm_unretired_devices().size()
	var rem_after: int = _mpgm_count_alive_uncounted()
	var cap: int = mini(clampi(_mpgm_active_device_count, 1, _mpgm_devices.size()), _max_devices_for_survivors(rem_after))
	if active_devs > cap and active_devs > 1:
		_mpgm_retired_count += 1
		return true
	return false


func mpgm_enforce_device_cap() -> void:
	if not multiplayer.is_server() or finished:
		return
	var alive: int = _mpgm_count_alive_uncounted()
	var cap: int = mini(clampi(_mpgm_active_device_count, 1, _mpgm_devices.size()), _max_devices_for_survivors(alive))
	cap = maxi(1, cap)
	for _step in range(_mpgm_devices.size()):
		var live: Array = _mpgm_unretired_devices()
		if live.size() <= cap or live.size() <= 1:
			break
		var best = null
		var best_prio: int = 99
		var best_idx: int = -1
		for d in live:
			if d.attached_to != null and is_instance_valid(d.attached_to):
				continue
			var sname: String = ""
			if d.state_machine != null and d.state_machine.current_state != null:
				sname = String(d.state_machine.current_state.name)
			if sname == "BreakSpine" or sname == "Attached":
				continue
			var prio: int = 3
			if sname == "Idle":
				prio = 0
			elif sname == "Follow":
				prio = 1
			elif sname == "Thrown":
				prio = 2
			var idx: int = int(d.mpgm_index) if ("mpgm_index" in d) else 0
			if prio < best_prio or (prio == best_prio and idx > best_idx):
				best = d
				best_prio = prio
				best_idx = idx
		if best == null:
			break
		if "mpgm_retired" in best:
			best.mpgm_retired = true
		_mpgm_retired_count += 1
		best.zz_mpgm_retire_quiet_rpc.rpc(NodePath(""))


func player_disconnected(_network_id: int):
	remove_player_rpc.rpc(_network_id)
	mpgm_enforce_device_cap()
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.0).timeout
	if not is_inside_tree() or (not is_all_player_loaded and not playing and players.is_empty()):
		return
	check_game_end()


func check_game_end():
	var stale_ids: Array = []
	for nid in active_players.keys():
		var p = active_players[nid]
		if p == null or not is_instance_valid(p):
			stale_ids.append(nid)
	for nid in stale_ids:
		active_players.erase(nid)
		_mpgm_orphan_timers.erase(nid)
	if finished or active_players.size() > 1:
		return
	finished = true
	set_playing_rpc.rpc(false)
	for d in _mpgm_devices:
		if is_instance_valid(d):
			d.deactive_rpc.rpc()
	var order: Array[int] = []
	for did in dead_players:
		var id: int = int(did)
		if _mpgm_disconnected_ids.has(id):
			player_scores[id] = 0
		elif not order.has(id):
			order.append(id)
	for network_id in active_players.keys():
		var aid: int = int(network_id)
		if not order.has(aid):
			order.append(aid)
		break
	var total_n: int = order.size()
	var sb = Engine.get_meta(&"mpgm_score_balancer", null)
	for i in total_n:
		if sb != null:
			player_scores[order[i]] = int(sb.call("ranked_score_0based", i, total_n))
		elif total_n <= 4:
			player_scores[order[i]] = i
		else:
			var cap: int = 4 if total_n <= 8 else 5
			player_scores[order[i]] = cap if i == total_n - 1 else mini(cap - 1, roundi(float(i) / float(maxi(1, total_n - 1)) * float(cap)))
	set_meta(&"mpgm_scores_balanced", true)
	player_scores_finalized.emit(player_scores)
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(2.0).timeout
	if not is_inside_tree():
		return
	set_minigame_sfx_linear_volume_rpc.rpc(0.0)
	state_machine.transition_to_rpc.rpc(&"Finished")
	if has_method(&"set_effects_visibility_rpc"):
		set_effects_visibility_rpc.rpc(false)


@rpc("any_peer", "call_local", "reliable")
func remove_player_rpc(_network_id: int):
	var player_instance = players.get(_network_id, null)
	if player_instance:
		if multiplayer.is_server():
			for d in _mpgm_devices:
				if is_instance_valid(d):
					d.player_disconnected(player_instance)
		player_instance.queue_free()
		players.erase(_network_id)
		active_players.erase(_network_id)
	_mpgm_disconnected_ids[_network_id] = true
	if not dead_players.has(_network_id):
		dead_players.append(_network_id)
