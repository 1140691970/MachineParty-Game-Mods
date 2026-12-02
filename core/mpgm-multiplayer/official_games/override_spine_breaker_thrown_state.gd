extends "res://minigames/spine_breaker/components/device/states/thrown_state.gd"

## MPGM 4-16P Thrown state override:
## Blocks double-attachment when thrown onto an already-occupied player and redirects
## immediately to the nearest unattached alive player.


func _mpgm_can_attach(p) -> bool:
	if p == null or not is_instance_valid(p):
		return false
	if not (p is SpineBreakerPlayer):
		return false
	if not p.active:
		return false
	if p.has_spine_breaker:
		return false
	var gi = owner.game_instance
	if gi != null and gi.has_method("mpgm_is_attached_by_other"):
		if gi.mpgm_is_attached_by_other(p, owner):
			return false
	return true


func update_physics(_delta: float) -> void:
	super.update_physics(_delta)
	if active or not multiplayer.is_server():
		return
	# If vanilla landing transitioned into Follow targeting an occupied or claimed player, swap immediately.
	if state_machine != null and state_machine.current_state != null and String(state_machine.current_state.name) == "Follow":
		var st = state_machine.current_state
		var cur = st.get("target")
		var gi = owner.game_instance
		if not _mpgm_can_attach(cur):
			if gi != null and gi.has_method("mpgm_pick_nearest_prey"):
				var next_prey = gi.mpgm_pick_nearest_prey(owner, owner.global_position, false)
				if next_prey != null and st.has_method("set_target"):
					st.set_target(next_prey, false)
		elif gi != null and gi.has_method("mpgm_is_claimed_by_other") and gi.mpgm_is_claimed_by_other(cur, owner):
			if gi.has_method("mpgm_pick_nearest_prey"):
				var next_unclaimed = gi.mpgm_pick_nearest_prey(owner, owner.global_position, true)
				if next_unclaimed != null and st.has_method("set_target"):
					st.set_target(next_unclaimed, false)


func _on_player_attach_entered(body):
	if not active:
		return
	if body is not SpineBreakerPlayer:
		return
	if owner.thrown_collision_exceptions.has(body):
		return
	if not _mpgm_can_attach(body):
		var next_prey = null
		var gi = owner.game_instance
		if gi != null and gi.has_method("mpgm_pick_nearest_prey"):
			next_prey = gi.mpgm_pick_nearest_prey(owner, owner.global_position)
		if next_prey != null:
			state_machine.transition_to(&"Follow", {"target": next_prey})
		else:
			state_machine.transition_to(&"Follow", {"target": body})
		return
	super._on_player_attach_entered(body)
