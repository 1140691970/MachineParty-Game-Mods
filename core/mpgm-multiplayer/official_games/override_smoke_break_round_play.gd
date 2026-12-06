extends "res://minigames/smoke_break/states/round_play_state.gd"

## 4-12P SmokeBreak RoundPlayState audio-storm guard:
## `tick_rpc` is `call_local`, so in 12P every peer previously broadcast `ekg_beep`
## back to all peers (12x12 = 144 RPCs per tick). Guard the sound broadcast so only
## the server (or local offline session) emits it once per tick.


@rpc("any_peer", "call_local", "reliable")
func tick_rpc(time):
	timer_updated.emit(time)
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or multiplayer.is_server():
		SoundManager.play_omni_rpc.rpc(
			"ekg_beep",
			&"MINIGAME_SFX",
			3,
			randf_range(0.97, 1.03),
		)
