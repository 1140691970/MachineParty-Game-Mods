extends "res://minigames/spine_breaker/components/device/states/break_spine_state.gd"

## MPGM 4-12P BreakSpine state override:
## Prevents deadlock when target already died, handles server-authoritative device
## retirement for balanced 1v1 endgame, and suppresses reset for retired devices.


func enter(_msg: Dictionary = {}) -> void:
	var t = _msg.get("target")
	if t == null or not is_instance_valid(t) or not t.active:
		if owner.light_animation_player != null:
			owner.light_animation_player.stop()
		state_machine.call_deferred("transition_to", &"Idle", {"after_break": true})
		return

	if multiplayer.is_server():
		owner.zz_mpgm_bind_rpc.rpc(t.get_path())
		if owner.game_instance != null and owner.game_instance.has_method("mpgm_claim_retire"):
			if owner.game_instance.mpgm_claim_retire(t):
				owner.mpgm_retired = true

	super.enter(_msg)


func _on_spine_broken():
	if owner.mpgm_retired:
		if target != null and is_instance_valid(target):
			owner.zz_mpgm_retire_quiet_rpc.rpc(target.get_path())
		return
	super._on_spine_broken()
