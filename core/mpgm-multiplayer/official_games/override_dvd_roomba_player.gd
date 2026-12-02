extends "res://minigames/dvd_roomba/components/player/scripts/dvd_roomba_player.gd"

## Fix shove lock for DvdRoomba (致命反弹):
## 1. Enables server-side physics for bots so shove_velocity physically moves them and decays cleanly.
## 2. Clears shoved state on non-physics proxies and recovers from any stuck shoved lock.

var _mpgm_shoved_at_msec: int = 0
var _mpgm_shove_seq: int = 0


static func _is_bot_id(nid: int) -> bool:
	if nid >= 2147480000:
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var bm = Engine.get_meta(&"mpgm_bots")
		if bm is Dictionary:
			var bots_dict = (bm as Dictionary).get("bots", null)
			if bots_dict is Dictionary and (bots_dict as Dictionary).has(nid):
				return true
	return false


func _mpgm_shove_duration_sec() -> float:
	return clampf(maxf(float(shove_strength), 1.0) / maxf(float(shove_decay), 1.0), 0.35, 2.5)


func _mpgm_clear_shove_state() -> void:
	shoved = false
	shove_velocity = Vector3.ZERO
	ach_shoved_by_network_id = 0


@rpc("any_peer", "call_local", "reliable")
func set_player_presence(_network_id: int):
	super(_network_id)
	if not GameManager.local_game and _is_bot_id(_network_id):
		set_multiplayer_authority(1, true)
		set_physics_process(multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server())


@rpc("any_peer", "call_local", "reliable")
func shoved_rpc(
	_position: Vector3,
	_shove_global_position: Vector3,
	_shove_direction: Vector3,
	_shover_node_path: NodePath,
	_shover_network_id: int,
	_shove_strength: float = 1.0
):
	var max_dur_sec: float = _mpgm_shove_duration_sec() * maxf(_shove_strength, 1.0)
	var max_dur_ms: int = int(ceilf(max_dur_sec * 1000.0)) + 250
	if shoved:
		if not is_physics_processing() or shove_velocity.length() <= 0.01 or (Time.get_ticks_msec() - _mpgm_shoved_at_msec) >= max_dur_ms:
			_mpgm_clear_shove_state()

	var was_shoved: bool = shoved
	super(_position, _shove_global_position, _shove_direction, _shover_node_path, _shover_network_id, _shove_strength)
	if not was_shoved and shoved:
		_mpgm_shoved_at_msec = Time.get_ticks_msec()
		_mpgm_shove_seq += 1
		var seq: int = _mpgm_shove_seq
		var reset_delay: float = 0.50 if not is_physics_processing() else (max_dur_sec + 0.5)
		var tree: SceneTree = get_tree()
		if tree != null and is_inside_tree():
			tree.create_timer(reset_delay, false).timeout.connect(func():
				if is_instance_valid(self) and _mpgm_shove_seq == seq and shoved:
					_mpgm_clear_shove_state()
			, CONNECT_ONE_SHOT)
