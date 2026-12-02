extends "res://minigames/spine_breaker/components/device/states/attached_state.gd"

## MPGM 4-12P Attached state override:
## Guards against same-frame double-attachment, binds victim to this device via RPC,
## and guarantees activation_timer is armed or triggers BreakSpine immediately.


func _mpgm_is_victim_available(t) -> bool:
	if t == null or not is_instance_valid(t):
		return false
	if not (t is SpineBreakerPlayer):
		return false
	if not t.active or t.has_spine_breaker:
		return false
	var gi = owner.game_instance
	if gi != null and gi.has_method("mpgm_is_attached_by_other"):
		if gi.mpgm_is_attached_by_other(t, owner):
			return false
	return true


func enter(_msg: Dictionary = {}) -> void:
	var target = _msg.get("target")
	if multiplayer.is_server() and owner.attached_to != null and owner.attached_to == target and is_instance_valid(target) and target.active:
		return
	if multiplayer.is_server() and not _mpgm_is_victim_available(target):
		var gi = owner.game_instance
		var alt = gi.mpgm_pick_nearest_prey(owner, owner.global_position) if (gi != null and gi.has_method("mpgm_pick_nearest_prey")) else null
		if alt != null:
			state_machine.call_deferred("transition_to", &"Follow", {"target": alt})
		else:
			state_machine.call_deferred("transition_to", &"Idle", {"after_break": true})
		return

	super.enter(_msg)

	if multiplayer.is_server() and owner.attached_to != null and is_instance_valid(owner.attached_to):
		owner.zz_mpgm_bind_rpc.rpc(owner.attached_to.get_path())
		# Ensure fuse timer is armed if super entered Attached without a running fuse and not timed out yet.
		if state_machine != null and state_machine.current_state == self \
				and owner.activation_timer != null and owner.activation_timer.is_stopped():
			owner.start_timer()
