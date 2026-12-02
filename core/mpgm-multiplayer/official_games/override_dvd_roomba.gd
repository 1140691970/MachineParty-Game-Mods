extends "res://minigames/dvd_roomba/scripts/dvd_roomba.gd"

## 4-12P compatibility override for DvdRoomba (致命反弹).
## Fixes:
## 1. Runs _unlock_spawners + _setup_staggered_spawns BEFORE super._ready() so synchronous
##    initialization never sees only 4 spawns or overcrowded positions.
## 2. Arranges >4P spawn/respawn positions into staggered multi-rows (matching ExplodingCollarRace)
##    within safe arena bounds (X in [-8.4, 8.4], Z in [-6.2, 6.2]) so players never crowd or
##    spawn overlapping against walls/hatches.

var mpgm_owns_spawns: bool = true

var _mpgm_spawns_done: bool = false


func _target_count() -> int:
	var pres: int = PlayerManager.player_presences.size() if PlayerManager != null and PlayerManager.player_presences != null else 0
	if pres > 0:
		return clampi(pres, 4, 12)
	var cfg: int = 8
	if Engine.has_meta(&"mpgm_multiplayer"):
		var meta = Engine.get_meta(&"mpgm_multiplayer")
		if meta is Dictionary:
			cfg = int(meta.get("max_players", 8))
	return clampi(cfg, 4, 12)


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
	_setup_staggered_spawns()
	super._ready()


func _spread_x_row(count: int, half_x: float, z: float, x_shift: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if count <= 0:
		return out
	if count == 1:
		out.append(Vector2(clampf(x_shift, -half_x, half_x), z))
		return out
	var min_x: float = -half_x * 0.90
	var max_x: float = half_x * 0.90
	for i in range(count):
		var t: float = float(i) / float(count - 1)
		var x: float = clampf(lerpf(min_x, max_x, t) + x_shift, -8.5, 8.5)
		out.append(Vector2(x, z))
	return out


func _compute_staggered_rows(want: int) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	if want <= 8:
		var r0: int = ceili(float(want) * 0.5)
		var r1: int = want - r0
		var half_x: float = 6.8
		var step: float = (2.0 * half_x) / float(maxi(r0, 2))
		pts.append_array(_spread_x_row(r0, half_x, -3.2, -step * 0.22))
		pts.append_array(_spread_x_row(r1, half_x, 3.2, step * 0.25))
		return pts

	if want <= 12:
		var r0: int = ceili(float(want) / 3.0)
		var r1: int = ceili(float(want - r0) * 0.5)
		var r2: int = want - r0 - r1
		var half_x: float = 7.6
		var step: float = (2.0 * half_x) / float(maxi(r0, 3))
		pts.append_array(_spread_x_row(r0, half_x, -4.8, -step * 0.22))
		pts.append_array(_spread_x_row(r1, half_x, 0.0, step * 0.28))
		pts.append_array(_spread_x_row(r2, half_x, 4.8, -step * 0.18))
		return pts

	var row_counts: Array[int] = [4, 4, 4, want - 12]
	if want == 13:
		row_counts = [4, 3, 3, 3]
	elif want == 14:
		row_counts = [4, 4, 3, 3]
	elif want == 15:
		row_counts = [4, 4, 4, 3]
	var z_rows: Array[float] = [-5.8, -1.9, 2.0, 5.9]
	var half_x4: float = 8.0
	var step4: float = (2.0 * half_x4) / 4.0
	var shifts: Array[float] = [-step4 * 0.20, step4 * 0.24, -step4 * 0.20, step4 * 0.24]
	for ri in range(4):
		pts.append_array(_spread_x_row(row_counts[ri], half_x4, z_rows[ri], shifts[ri]))
	return pts


func _setup_staggered_spawns() -> void:
	if _mpgm_spawns_done:
		return
	if player_spawn_parent_node == null:
		return
	var want: int = _target_count()
	var originals: Array[Node3D] = []
	for ch in player_spawn_parent_node.get_children():
		if ch is Node3D:
			originals.append(ch as Node3D)
	if originals.is_empty():
		return
	if want <= 4:
		_mpgm_spawns_done = true
		return

	var proto: Node3D = originals[0]
	var y_pos: float = proto.position.y
	while player_spawn_parent_node.get_child_count() < want:
		var dup := proto.duplicate() as Node3D
		dup.name = "MPGMSpawn%d" % player_spawn_parent_node.get_child_count()
		player_spawn_parent_node.add_child(dup)

	var markers: Array[Node3D] = []
	for ch in player_spawn_parent_node.get_children():
		if ch is Node3D:
			markers.append(ch as Node3D)

	var coords: Array[Vector2] = _compute_staggered_rows(want)
	for i in range(mini(coords.size(), markers.size())):
		markers[i].position = Vector3(coords[i].x, y_pos, coords[i].y)

	_mpgm_spawns_done = true


func spawn_players():
	_unlock_spawners(self)
	_setup_staggered_spawns()
	super()


func check_game_end():
	if active_players.size() <= 1 and not active_players.is_empty():
		player_count = dead_players.size() + 1
	super()
