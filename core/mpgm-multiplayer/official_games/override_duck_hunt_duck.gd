extends "res://minigames/duck_hunt/components/duck_player/scripts/duck_player.gd"

## Compatibility & safety override for DuckHuntDuckPlayer (猎鸭鸭子):
## 1. Guards shot_rpc against duplicate simultaneous lethal hits from multiple hunters.
## 2. Adds Overtime's 3-second stuck-duck breadcrumb self-rescue so corner snags never trap a duck.

const _STUCK_SECONDS: float = 3.0
const _STUCK_EPSILON: float = 0.05
const _CRUMB_DISTANCE: float = 1.0

var _mpgm_stuck_t: float = 0.0
var _mpgm_prev_pos: Vector3 = Vector3.ZERO
var _mpgm_crumb: Vector3 = Vector3.ZERO
var _mpgm_crumb_set: bool = false


@rpc("any_peer", "call_local", "reliable")
func shot_rpc(_damage: int):
	if not active or health <= 0:
		return
	super(_damage)


@rpc("any_peer", "call_local", "reliable")
func teleport_rpc(_position: Vector3):
	super(_position)
	_mpgm_crumb = _position
	_mpgm_prev_pos = _position
	_mpgm_crumb_set = true
	_mpgm_stuck_t = 0.0


func _physics_process(delta: float) -> void:
	super(delta)
	_mpgm_check_stuck(delta)


func _mpgm_check_stuck(delta: float) -> void:
	if not active or health <= 0 or player_presence == null:
		_mpgm_stuck_t = 0.0
		return
	if not GameManager.local_game and not is_multiplayer_authority():
		return
	if not _mpgm_crumb_set:
		_mpgm_crumb = global_position
		_mpgm_prev_pos = global_position
		_mpgm_crumb_set = true
		return

	var moved: float = global_position.distance_to(_mpgm_prev_pos)
	_mpgm_prev_pos = global_position
	if global_position.distance_to(_mpgm_crumb) >= _CRUMB_DISTANCE:
		_mpgm_crumb = global_position
	if movement_input.length() <= 0.1 or moved >= _STUCK_EPSILON:
		_mpgm_stuck_t = 0.0
		return

	_mpgm_stuck_t += delta
	if _mpgm_stuck_t >= _STUCK_SECONDS:
		_mpgm_stuck_t = 0.0
		teleport_rpc.rpc(_mpgm_crumb)
