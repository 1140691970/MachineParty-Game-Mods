extends "res://minigames/smoke_break/components/player/scripts/smoke_break_player.gd"

## 4-12P SmokeBreakPlayer override:
## 1. Enforces server authority (peer 1) for bots on all peers inside set_player_presence AND
##    force-refreshes MultiplayerSynchronizer peer visibility so remote clients cleanly see
##    bot inhale, exhale, pause, and choking animations.
## 2. Stores per-seat fallback death/finish animation names for seats >= 4, trims smoke
##    GPUParticles3D on ALL peers in 9-12P mode for smooth multiplayer framerates, and
##    scales/offsets player nametags so all 12 names remain crisp and clear.

var mpgm_death_anim: String = ""
var mpgm_finish_anim: String = ""
var _mpgm_nametag_styled: bool = false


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


static func _trim_smoke_particles(root: Node) -> void:
	if root == null or not is_instance_valid(root):
		return
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is GPUParticles3D:
			var gp := cur as GPUParticles3D
			if not gp.has_meta(&"_mpgm_smoke_trimmed") and gp.amount > 12:
				gp.set_meta(&"_mpgm_smoke_trimmed", true)
				if gp.fixed_fps == 0 or gp.fixed_fps > 30:
					gp.fixed_fps = 30
		for ch in cur.get_children():
			stack.append(ch)


@rpc("any_peer", "call_local", "reliable")
func set_player_presence_rpc(_network_id: int):
	super(_network_id)
	if not GameManager.local_game and _is_bot_id(_network_id):
		_force_bot_authority(self)


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_style_seat_rpc(death_anim: String, bleacher_mode: bool, _seat_idx: int, finish_anim: String = "", is_upper: bool = false) -> void:
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.get_remote_sender_id() > 1:
		return
	mpgm_death_anim = death_anim
	mpgm_finish_anim = finish_anim
	if not bleacher_mode:
		return
	_trim_smoke_particles(self)
	if _mpgm_nametag_styled:
		return
	if player_name_label != null and is_instance_valid(player_name_label):
		_mpgm_nametag_styled = true
		player_name_label.scale *= 0.80
		var y_shift: float = 0.14 if is_upper else -0.08
		player_name_label.position.y += y_shift
