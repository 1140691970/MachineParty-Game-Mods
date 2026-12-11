extends "res://minigames/smoke_break/states/round_end_state.gd"

## 4-12P SmokeBreak RoundEndState override:
## Flags 5-12P rounds for Overtime-style ranked scoring while preserving all
## vanilla shooting, camera, and round transition flow inside super.enter().


func enter(_msg: Dictionary = {}) -> void:
	if owner != null and owner.has_method(&"mpgm_prepare_round_end_scoring"):
		owner.call(&"mpgm_prepare_round_end_scoring")
	super(_msg)
