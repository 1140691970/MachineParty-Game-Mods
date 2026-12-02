extends "res://minigames/junk_platform/scripts/junk_platform_compactor.gd"

## 4-12P JunkPlatformCompactor override (Overtime T49 + deterministic crush fallback):
## 1. Server-authoritative kill only: clients never trigger stale local Area3D kills.
## 2. Duplicate-kill guard (`if not body.active: return`).
## 3. Deterministic fallback inside slam() on the server so scaled/repositioned platforms ALWAYS
##    crush and kill any active player still inside the slammed platform's zone even if physics Area3D misses.

var mpgm_crush_radius: float = 6.2


func _kill_player_authoritative(body: JunkPlatformPlayer) -> void:
	if not multiplayer.is_server():
		return
	if body == null or not is_instance_valid(body) or not body.active:
		return
	if body.player_presence == null:
		return
	var nid: int = int(body.player_presence.network_id)
	body.kill_rpc.rpc()
	body.emit_died.emit(nid)
	if manager != null and manager.junk_handler != null:
		manager.junk_handler.remove_spawn_point(nid)


func on_body_entered(body):
	if body is JunkPlatformPlayer:
		_kill_player_authoritative(body as JunkPlatformPlayer)


func slam():
	super()
	if not multiplayer.is_server():
		return
	if not is_inside_tree():
		return
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	# Check at impact timing in case a stationary/scaled collider fails Area3D body_entered.
	for delay_s in [0.35, 0.65]:
		tree.create_timer(delay_s, false).timeout.connect(func() -> void:
			if not is_instance_valid(self) or not is_inside_tree() or manager == null:
				return
			var center_node: Node3D = area if area != null and is_instance_valid(area) else self
			var cpos: Vector3 = center_node.global_position
			var r_limit: float = mpgm_crush_radius
			for pid in manager.active_players.keys().duplicate():
				var p = manager.active_players.get(pid)
				if p is JunkPlatformPlayer and is_instance_valid(p) and (p as JunkPlatformPlayer).active:
					var jp := p as JunkPlatformPlayer
					var dx: float = jp.global_position.x - cpos.x
					var dz: float = jp.global_position.z - cpos.z
					var dy: float = absf(jp.global_position.y - cpos.y)
					if Vector2(dx, dz).length() <= r_limit and dy <= 5.0:
						_kill_player_authoritative(jp)
		, CONNECT_ONE_SHOT)
