extends "res://minigames/spine_breaker/components/device/states/thrown_state.gd"

## MPGM 4-12P Thrown state override:
## Blocks double-attachment when thrown onto an already-occupied player and redirects
## immediately to the nearest unattached alive player.


var _mpgm_air_time: float = 0.0
var _mpgm_stall_time: float = 0.0


func enter(_msg: Dictionary = {}) -> void:
	_mpgm_air_time = 0.0
	_mpgm_stall_time = 0.0
	super.enter(_msg)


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
	if active and multiplayer.is_server():
		_mpgm_air_time += _delta
		var dev_pos: Vector3 = owner.global_position
		var gi = owner.game_instance
		if gi != null and "active_players" in gi and gi.active_players is Dictionary:
			for p in gi.active_players.values():
				if not _mpgm_can_attach(p) or owner.thrown_collision_exceptions.has(p):
					continue
				var pp: Vector3 = p.global_position
				if absf(pp.y - dev_pos.y) < 1.6 and Vector2(pp.x - dev_pos.x, pp.z - dev_pos.z).length() < 1.25:
					state_machine.transition_to(&"Attached", {"target": p})
					return
		var hspeed: float = Vector2(owner.velocity.x, owner.velocity.z).length()
		if hspeed < 0.35:
			_mpgm_stall_time += _delta
		else:
			_mpgm_stall_time = 0.0

	super.update_physics(_delta)

	if active and multiplayer.is_server():
		if _mpgm_air_time >= 1.8 or _mpgm_stall_time >= 0.45 or owner.global_position.y < -2.0:
			if owner.has_method("mpgm_snap_to_navmesh"):
				owner.mpgm_snap_to_navmesh()
			var gi_fb = owner.game_instance
			var next_prey_fb = gi_fb.mpgm_pick_nearest_prey(owner, owner.global_position, false) if (gi_fb != null and gi_fb.has_method("mpgm_pick_nearest_prey")) else null
			if next_prey_fb != null:
				state_machine.transition_to(&"Follow", {"target": next_prey_fb})
			else:
				state_machine.transition_to(&"Idle", {"after_break": true})
		return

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
