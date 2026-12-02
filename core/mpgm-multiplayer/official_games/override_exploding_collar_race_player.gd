extends "res://minigames/exploding_collar_race/components/player/scripts/exploding_collar_race_player.gd"

## Compatibility & sync override for ExplodingCollarRacePlayer (扫雷 / 地雷阵):
## Enforces server authority (peer 1) on ALL peers for bots inside set_player_presence
## so MultiplayerSynchronizer immediately accepts server position/animation updates.
## (Batched 15Hz fallback pose & visibility sync is handled centrally by core/mpgm-bots/main.gd.)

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
