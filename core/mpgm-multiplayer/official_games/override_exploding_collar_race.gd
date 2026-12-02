extends "res://minigames/exploding_collar_race/scripts/exploding_collar_race.gd"

## 1-12P compatibility override for ExplodingCollarRace.
## Row layout requested:
##   1-4  -> 1 single row
##   5-8  -> 2 staggered rows
##   9-12 -> 2 staggered rows (widened 1.35x corridor)
##   13-16 -> 3 staggered rows (widened 1.50x corridor)

var mpgm_owns_spawns: bool = true

const _WIDE_SCALE_NODES: Array[String] = [
	"Geometry",
	"Colliders",
	"Interactive",
	"Harvester/KillArea",
	"Harvester/BehindKillArea",
	"Harvester/mine clearing machine1",
]
const _WIDE_MOVE_PARENTS: Array[String] = ["StaticBody3D"]
const _SIGN_COLLIDER := "StaticBody3D/CollisionShape3D8"
const _SIGN_VISUAL := "Geometry/collar race level mesh3/sand minefield/sign pole"

var _mpgm_wide: float = 1.0
var _mpgm_corridor_done: bool = false
var _mpgm_dead_order: Array[int] = []
var _mpgm_mines_scaled: bool = false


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
	var n := clampi(PlayerManager.player_presences.size(), 1, 16)
	_mpgm_wide = _target_width_scale(n)
	if _mpgm_wide > 1.0 and not _mpgm_corridor_done:
		_mpgm_corridor_done = true
		_widen_corridor(_mpgm_wide)
	_setup_staggered_spawns(n)
	super._ready()


func _target_width_scale(n: int) -> float:
	if n <= 4:
		return 1.0
	if n <= 8:
		return 1.2
	if n <= 12:
		return 1.35
	return 1.5


func _widen_corridor(wide: float) -> void:
	for path in _WIDE_SCALE_NODES:
		var node := get_node_or_null(path) as Node3D
		if node != null:
			node.scale = Vector3(wide, node.scale.y, node.scale.z)
	for parent_path in _WIDE_MOVE_PARENTS:
		var parent := get_node_or_null(parent_path)
		if parent != null:
			for ch in parent.get_children():
				if ch is Node3D:
					var n3 := ch as Node3D
					n3.position = Vector3(n3.position.x * wide, n3.position.y, n3.position.z)
	var sign_shift := 3.0 * (wide / 1.2)
	var vis := get_node_or_null(_SIGN_VISUAL) as Node3D
	if vis != null:
		vis.position.x += sign_shift / wide
	var col := get_node_or_null(_SIGN_COLLIDER) as Node3D
	if col != null:
		col.position.x += sign_shift


func _setup_staggered_spawns(n: int) -> void:
	if player_spawn_positions.is_empty():
		return
	var parent := player_spawn_positions[0].get_parent() as Node3D
	if parent == null:
		return

	var coords: Array[Vector2] = _compute_row_coords(n, _mpgm_wide)
	var updated: Array[Node3D] = []
	for i in coords.size():
		var marker: Node3D
		if i < player_spawn_positions.size() and is_instance_valid(player_spawn_positions[i]):
			marker = player_spawn_positions[i]
		else:
			marker = Marker3D.new()
			marker.name = "MPGMSpawn%d" % i
			parent.add_child(marker)
		marker.global_position = Vector3(coords[i].x, 0.0, coords[i].y)
		updated.append(marker)

	player_spawn_positions = updated


func _compute_row_coords(n: int, wide: float) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	var half_x := clampf(6.6 * wide, 5.2, 10.8)

	if n <= 4:
		var row := _spread_x_row(n, clampf(half_x * 0.8, 3.6, 6.2), 4.6, 0.0)
		pts.append_array(row)
		return pts

	if n <= 12:
		# 5-8 and 9-12: 2 staggered rows (front closer to start line, back further behind)
		var front_count := ceili(float(n) * 0.5)
		var back_count := n - front_count
		var step := (2.0 * half_x) / float(maxi(front_count, 2))
		var front_row := _spread_x_row(front_count, half_x, 2.3, 0.0)
		var back_row := _spread_x_row(back_count, half_x, 6.3, step * 0.45)
		pts.append_array(front_row)
		pts.append_array(back_row)
		return pts

	# 13-16: 3 staggered rows (evenly balanced across 3 rows with alternating horizontal offset)
	var r0 := ceili(float(n) / 3.0)
	var r1 := ceili(float(n - r0) * 0.5)
	var r2 := n - r0 - r1
	var step3 := (2.0 * half_x) / float(maxi(r0, 3))
	pts.append_array(_spread_x_row(r0, half_x, 1.5, -step3 * 0.2))
	pts.append_array(_spread_x_row(r1, half_x, 4.4, step3 * 0.3))
	pts.append_array(_spread_x_row(r2, half_x, 7.3, -step3 * 0.15))
	return pts


func _spread_x_row(count: int, half_x: float, z: float, x_offset: float) -> Array[Vector2]:
	var out: Array[Vector2] = []
	if count <= 0:
		return out
	if count == 1:
		out.append(Vector2(clampf(x_offset, -half_x, half_x), z))
		return out
	var min_x := -half_x * 0.92
	var max_x := half_x * 0.92
	var limit := 7.4 * _mpgm_wide
	for i in count:
		var t := float(i) / float(count - 1)
		var x := lerpf(min_x, max_x, t) + x_offset
		x = clampf(x, -limit, limit)
		out.append(Vector2(x, clampf(z, -7.5, 8.8)))
	return out


func spawn_players():
	var want: int = maxi(int(PlayerManager.player_presences.size()), player_spawn_positions.size())
	if player_spawn_positions.size() < want:
		_setup_staggered_spawns(clampi(want, 1, 12))
	super()


func spawn_mines():
	_mpgm_mines_scaled = false
	super()
	if _mpgm_wide > 1.0 and not _mpgm_mines_scaled and mines_node_parent != null:
		_mpgm_mines_scaled = true
		for ch in mines_node_parent.get_children():
			if ch is Node3D:
				var m := ch as Node3D
				m.global_position = Vector3(m.global_position.x * _mpgm_wide, m.global_position.y, m.global_position.z)


func _on_player_exploded(network_id):
	if not _mpgm_dead_order.has(network_id):
		_mpgm_dead_order.append(network_id)
	super(network_id)


func check_game_end():
	if active_players.is_empty():
		_apply_ranked_scores()
	super()


func _apply_ranked_scores() -> void:
	var d := _mpgm_dead_order.size()
	var f := finished_players.size()
	for id in player_scores.keys():
		player_scores[id] = 0
	for i in d:
		var dead_id := _mpgm_dead_order[i]
		if player_scores.has(dead_id):
			player_scores[dead_id] = i
	for j in f:
		var p = finished_players[j]
		if p == null or not is_instance_valid(p) or p.player_presence == null:
			continue
		var pid: int = p.player_presence.network_id
		if not player_scores.has(pid):
			continue
		var score := d + (f - 1 - j)
		if p.lives == p.max_lives:
			score += 1
		player_scores[pid] = score
