extends "res://minigames/spine_breaker/components/device/states/break_spine_state.gd"

## MPGM 4-12P BreakSpine state override:
## Prevents deadlock when target already died, handles server-authoritative device
## retirement for balanced 1v1 endgame, and suppresses reset for retired devices.


func can_enter() -> bool:
	if multiplayer.is_server() and (owner == null or not is_instance_valid(owner) \
			or ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated):
		return false
	return true


func enter(_msg: Dictionary = {}) -> void:
	var t = _msg.get("target")
	if t == null or not is_instance_valid(t) or not t.active:
		if owner.light_animation_player != null:
			owner.light_animation_player.stop()
		target = null
		owner.breaking_spine = false
		if owner.has_method(&"_mpgm_recover_to_idle"):
			owner.call_deferred(&"_mpgm_recover_to_idle")
		else:
			state_machine.call_deferred("transition_to", &"Idle", {"after_break": true})
		return

	owner.breaking_spine = true
	if multiplayer.is_server():
		owner.zz_mpgm_bind_rpc.rpc(t.get_path())
		if owner.game_instance != null and owner.game_instance.has_method("mpgm_claim_retire"):
			if owner.game_instance.mpgm_claim_retire(t):
				owner.mpgm_retired = true

	super.enter(_msg)


func exit(_msg: Dictionary = {}) -> void:
	owner.breaking_spine = false
	if target != null and is_instance_valid(target) and target.spine_broken.is_connected(_on_spine_broken):
		target.spine_broken.disconnect(_on_spine_broken)
	target = null


func _on_spine_broken():
	owner.breaking_spine = false
	if "mpgm_retired" in owner and owner.mpgm_retired:
		if target != null and is_instance_valid(target):
			target.set_spine_breaker_rpc.rpc(false)
			owner.zz_mpgm_retire_quiet_rpc.rpc(target.get_path())
		else:
			owner.zz_mpgm_retire_quiet_rpc.rpc(NodePath(""))
		return
	owner.set_is_attached_rpc.rpc(false)
	owner.can_proximity_target = true
	owner.can_proximity_attach = true
	owner.set_collision_layer_value(1, true)
	owner.set_collision_mask_value(1, true)
	super._on_spine_broken()
	if owner.global_position.y < -1.5 or owner.global_position.y > 2.5:
		if owner.has_method(&"mpgm_snap_to_navmesh"):
			owner.mpgm_snap_to_navmesh(fallback_position)
