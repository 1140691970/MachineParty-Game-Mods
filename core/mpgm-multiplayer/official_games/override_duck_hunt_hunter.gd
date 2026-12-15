extends "res://minigames/duck_hunt/components/hunter_player/scripts/hunter_player.gd"

## Preserves vanilla DuckHunt hunter aiming, red laser visibility/length,
## zoom/scope accuracy, shooting, and reload behavior while:
## 1. Extending duck-count capacity/cycle lookup tables for 4-15 ducks (2-12P).
## 2. Forcing bot hunter multiplayer authority to server (peer 1) on ALL peers
##    and refreshing MultiplayerSynchronizer visibility so remote clients never
##    stall or hit invalid-peer authority errors.
## 3. Neutralizing local input/camera/HUD/mouse capture on bot hunters.
## 4. Guarding shoot()/reload()/cleanup_rpc() against 60Hz re-entrancy and freed-tree
##    coroutine callbacks.

const _BOT_SHOT_MIN_MSEC: int = 650

var _mpgm_is_bot: bool = false
var _mpgm_reloading: bool = false
var _mpgm_last_bot_shot_msec: int = 0
var _mpgm_balanced_mag: int = -1
var _mpgm_balanced_cycle: float = -1.0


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


func _ready() -> void:
	super._ready()
	var max_mag: int = int(magazine_capacity_by_duck_count.get(3, 10))
	var min_cycle: float = float(reload_speed_by_duck_count.get(3, 0.80))
	for d in range(4, 16):
		if not magazine_capacity_by_duck_count.has(d):
			magazine_capacity_by_duck_count[d] = max_mag
		if not reload_speed_by_duck_count.has(d):
			reload_speed_by_duck_count[d] = min_cycle


func _force_bot_authority(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	root.set_multiplayer_authority(1, true)
	var is_srv: bool = multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server()
	var peers: PackedInt32Array = multiplayer.get_peers() if is_srv else PackedInt32Array()
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is MultiplayerSynchronizer:
			var sync := cur as MultiplayerSynchronizer
			sync.set_multiplayer_authority(1, false)
			sync.public_visibility = false
			sync.public_visibility = true
			if sync.has_method("update_visibility"):
				sync.update_visibility(0)
			if is_srv:
				for peer_id in peers:
					sync.set_visibility_for(int(peer_id), true)
		for ch in cur.get_children():
			stack.append(ch)


func _neutralize_bot_local_controls() -> void:
	set_process_input(false)
	set_process_unhandled_input(false)
	if "camera" in self:
		var cam = get("camera")
		if cam is Camera3D and is_instance_valid(cam) and (cam as Camera3D).current:
			(cam as Camera3D).current = false
	if "local_camera" in self:
		var lcam = get("local_camera")
		if lcam is Camera3D and is_instance_valid(lcam) and (lcam as Camera3D).current:
			(lcam as Camera3D).current = false


@rpc("any_peer", "call_local", "reliable")
func set_player_presence(network_id: int) -> void:
	super(network_id)
	_mpgm_is_bot = _is_bot_id(network_id)
	if _mpgm_is_bot:
		_force_bot_authority(self)
		_neutralize_bot_local_controls()
		if not GameManager.local_game:
			var is_srv: bool = multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server()
			set_physics_process(is_srv)


func shoot():
	if not is_inside_tree() or not active or not can_shoot or _mpgm_reloading:
		return
	if _mpgm_is_bot:
		var now_msec: int = Time.get_ticks_msec()
		if now_msec - _mpgm_last_bot_shot_msec < _BOT_SHOT_MIN_MSEC:
			return
		_mpgm_last_bot_shot_msec = now_msec
	await super()
	if not is_instance_valid(self) or not is_inside_tree():
		return


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_set_hunter_balance_rpc(hunter_cnt: int, duck_cnt: int) -> void:
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.get_remote_sender_id() > 1:
		return
	if hunter_cnt <= 1:
		_mpgm_balanced_mag = -1
		_mpgm_balanced_cycle = -1.0
		return
	if hunter_cnt == 2:
		_mpgm_balanced_mag = 6 if duck_cnt <= 5 else 7
		_mpgm_balanced_cycle = 1.00
	else:
		_mpgm_balanced_mag = 5 if duck_cnt <= 5 else 6
		_mpgm_balanced_cycle = 1.20
	magazine_capacity = _mpgm_balanced_mag
	num_of_current_rounds_in_magazine = _mpgm_balanced_mag
	magazine_capacity_by_duck_count[duck_cnt] = _mpgm_balanced_mag
	reload_speed_by_duck_count[duck_cnt] = _mpgm_balanced_cycle
	if duck_count != duck_cnt:
		magazine_capacity_by_duck_count[duck_count] = _mpgm_balanced_mag
		reload_speed_by_duck_count[duck_count] = _mpgm_balanced_cycle


func reload():
	if not is_inside_tree() or not active or _mpgm_reloading:
		return
	_mpgm_reloading = true
	await super()
	if not is_instance_valid(self) or not is_inside_tree() or not active:
		_mpgm_reloading = false
		return
	if _mpgm_balanced_mag > 0:
		magazine_capacity = _mpgm_balanced_mag
		num_of_current_rounds_in_magazine = _mpgm_balanced_mag
	_mpgm_reloading = false


@rpc("any_peer", "call_local", "reliable")
func cleanup_rpc():
	active = false
	can_shoot = false
	_mpgm_reloading = false
	super()
