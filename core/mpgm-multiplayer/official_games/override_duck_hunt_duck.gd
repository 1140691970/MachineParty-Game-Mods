extends "res://minigames/duck_hunt/components/duck_player/scripts/duck_player.gd"

## Compatibility, visibility & multiplayer-sync override for DuckHuntDuckPlayer (猎鸭鸭子):
## 1. Forces bot multiplayer authority to server (peer 1) on ALL peers (including remote Hunters)
##    inside set_player_presence so MultiplayerSynchronizer never drops server transform updates.
##    (Batched 15Hz fallback pose & visibility sync is handled centrally by core/mpgm-bots/main.gd.)
## 2. Guards shot_rpc against duplicate simultaneous lethal hits from multiple hunters.
## 3. Keeps the 3-second stuck-duck breadcrumb self-rescue so corner snags never trap a duck.

const _STUCK_SECONDS: float = 3.0
const _STUCK_EPSILON: float = 0.05
const _CRUMB_DISTANCE: float = 1.0

var _mpgm_stuck_t: float = 0.0
var _mpgm_prev_pos: Vector3 = Vector3.ZERO
var _mpgm_crumb: Vector3 = Vector3.ZERO
var _mpgm_crumb_set: bool = false
var _mpgm_is_bot: bool = false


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


static func _force_bot_authority(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	root.set_multiplayer_authority(1, true)
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MultiplayerSynchronizer:
			var sync := cur as MultiplayerSynchronizer
			sync.set_multiplayer_authority(1, false)
			sync.public_visibility = true
		for ch in cur.get_children():
			stack.append(ch)


@rpc("any_peer", "call_local", "reliable")
func set_player_presence(_network_id: int):
	super(_network_id)
	_mpgm_is_bot = _is_bot_id(_network_id)
	if not GameManager.local_game and _mpgm_is_bot:
		_force_bot_authority(self)
		var is_srv: bool = multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server()
		set_physics_process(is_srv)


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
