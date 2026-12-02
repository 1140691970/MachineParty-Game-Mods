extends "res://minigames/smoke_break/components/player/scripts/smoke_break_player.gd"

## 4-12P SmokeBreakPlayer override:
## Stores per-seat fallback death/finish animation names for seats >= 4 and scales/offsets
## player nametags in 9-12P two-tier V-angle mode so all 16 names remain crisp and clear.

var mpgm_death_anim: String = ""
var mpgm_finish_anim: String = ""
var _mpgm_nametag_styled: bool = false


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
