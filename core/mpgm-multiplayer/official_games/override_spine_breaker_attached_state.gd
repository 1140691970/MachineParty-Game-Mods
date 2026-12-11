extends "res://minigames/spine_breaker/components/device/states/attached_state.gd"

## MPGM 4-12P Attached state override:
## Guards against same-frame double-attachment, binds victim to this device via RPC,
## and guarantees activation_timer is armed or triggers BreakSpine immediately.


var _mpgm_enter_gen: int = 0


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


func can_enter() -> bool:
	if not multiplayer.is_server():
		return true
	if owner == null or not is_instance_valid(owner):
		return false
	if ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return false
	if active:
		return false
	if state_machine != null and state_machine.current_state != null:
		var sname := String(state_machine.current_state.name)
		if sname == "Attached" or sname == "BreakSpine":
			return false
	return true


func exit(_msg: Dictionary = {}) -> void:
	_mpgm_enter_gen += 1
	attached_to = null
	super.exit(_msg)


func _on_activation_timer_timeout():
	if not active or not multiplayer.is_server():
		return
	if ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	if attached_to == null or not is_instance_valid(attached_to) or not attached_to.active:
		return
	if owner.attached_to != attached_to:
		return
	super._on_activation_timer_timeout()


func _mpgm_deferred_bounce(gen: int) -> void:
	if not is_instance_valid(self) or not active or _mpgm_enter_gen != gen:
		return
	if state_machine == null or state_machine.current_state != self:
		return
	if owner == null or not is_instance_valid(owner):
		return
	if ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	if owner.global_position.y < -2.0 or not owner.visible:
		if owner.has_method(&"mpgm_snap_to_navmesh"):
			owner.mpgm_snap_to_navmesh()
		owner.set_visibility_rpc.rpc(true)
		owner.set_collision_layer_value(1, true)
		owner.set_collision_mask_value(1, true)
		owner.can_proximity_target = true
		owner.can_proximity_attach = true
	var gi = owner.game_instance
	var alt = gi.mpgm_pick_nearest_prey(owner, owner.global_position) if (gi != null and gi.has_method("mpgm_pick_nearest_prey")) else null
	if alt != null:
		state_machine.transition_to(&"Follow", {"target": alt})
	else:
		state_machine.transition_to(&"Idle", {"after_break": true})


func enter(_msg: Dictionary = {}) -> void:
	_mpgm_enter_gen += 1
	if multiplayer.is_server() and (("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated):
		return
	var target = _msg.get("target")
	if multiplayer.is_server() and owner.attached_to != null and owner.attached_to == target and is_instance_valid(target) and target.active:
		return
	if multiplayer.is_server() and not _mpgm_is_victim_available(target):
		attached_to = null
		owner.attached_to = null
		call_deferred(&"_mpgm_deferred_bounce", _mpgm_enter_gen)
		return

	# Bind BEFORE super.enter(_msg): when timed_out == true, super.enter() synchronously
	# transitions to BreakSpine and Attached.exit() clears owner.attached_to to null.
	if multiplayer.is_server() and target != null and is_instance_valid(target):
		owner.zz_mpgm_bind_rpc.rpc(target.get_path())
		if target.has_method("mpgm_mark_attached"):
			target.mpgm_mark_attached()
		# Force deterministic BreakSpine path if fuse already expired or <= 0.05s remains.
		if owner.activation_timer != null and (owner.activation_timer.is_stopped() or owner.activation_timer.time_left <= 0.05):
			owner.activation_timer.stop()

	super.enter(_msg)

	if multiplayer.is_server() and owner.attached_to != null and is_instance_valid(owner.attached_to):
		# Ensure fuse timer is armed if super entered Attached without a running fuse and not timed out yet.
		if state_machine != null and state_machine.current_state == self \
				and owner.activation_timer != null and owner.activation_timer.is_stopped():
			owner.start_timer()
