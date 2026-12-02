extends "res://minigames/smoke_break/components/player/scripts/smoke_break_player.gd"

## 4-12P SmokeBreakPlayer override:
## 1. Enforces server authority (peer 1) for bots on all peers inside set_player_presence so
##    remote clients cleanly see bot inhale, exhale, pause, and choking animations.
## 2. Stores per-seat fallback death/finish animation names for seats >= 4 and scales/offsets
##    player nametags in 9-12P two-tier V-angle mode so all 12 names remain crisp and clear.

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


@rpc("any_peer", "call_local", "reliable")
func set_player_presence(_network_id: int):
	super(_network_id)
	if not GameManager.local_game and _is_bot_id(_network_id):
		set_multiplayer_authority(1, true)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_style_seat_rpc(death_anim: String, bleacher_mode: bool, _seat_idx: int, finish_anim: String = "", is_upper: bool = false) -> void:
	mpgm_death_anim = death_anim
	mpgm_finish_anim = finish_anim
	if not bleacher_mode or _mpgm_nametag_styled:
		return
	if player_name_label != null and is_instance_valid(player_name_label):
		_mpgm_nametag_styled = true
		player_name_label.scale *= 0.80
		var y_shift: float = 0.14 if is_upper else -0.08
		player_name_label.position.y += y_shift
