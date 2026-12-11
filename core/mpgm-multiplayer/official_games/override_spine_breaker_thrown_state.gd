extends "res://minigames/spine_breaker/components/device/states/thrown_state.gd"

## MPGM 4-12P Thrown state override:
## Blocks double-attachment when thrown onto an already-occupied player and redirects
## immediately to the nearest unattached alive player.


var _mpgm_air_time: float = 0.0
var _mpgm_stall_time: float = 0.0
var _mpgm_throw_gen: int = 0
var _mpgm_pending_attach: bool = false

const MPGM_THROWER_IMMUNE_SECS: float = 0.45


func enter(_msg: Dictionary = {}) -> void:
	if ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	_mpgm_throw_gen += 1
	_mpgm_air_time = 0.0
	_mpgm_stall_time = 0.0
	_mpgm_pending_attach = false
	if multiplayer.is_server():
		if owner.is_attached:
			owner.set_is_attached_rpc.rpc(false)
		owner.can_proximity_target = true
		owner.can_proximity_attach = true
	super.enter(_msg)
	if owner != null and thrower != null and is_instance_valid(thrower):
		if not owner.thrown_collision_exceptions.has(thrower):
			owner.thrown_collision_exceptions.append(thrower)


func exit(_msg: Dictionary = {}) -> void:
	_mpgm_pending_attach = false
	_mpgm_throw_gen += 1
	super.exit(_msg)


func _mpgm_deferred_transition(next_state: StringName, msg: Dictionary, gen: int) -> void:
	if not is_instance_valid(self) or not active or _mpgm_throw_gen != gen:
		return
	if state_machine == null or state_machine.current_state != self:
		return
	if owner == null or not is_instance_valid(owner):
		return
	if ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	if next_state == &"Attached" and not _mpgm_can_attach(msg.get("target")):
		_mpgm_pending_attach = false
		return
	state_machine.transition_to(next_state, msg)


func clear_thrower_exception(delay):
	var my_gen: int = _mpgm_throw_gen
	var tree: SceneTree = get_tree()
	if tree != null and is_inside_tree():
		await tree.create_timer(float(delay)).timeout
	if not is_instance_valid(self) or _mpgm_throw_gen != my_gen:
		return
	if owner != null and is_instance_valid(owner):
		owner.thrown_collision_exceptions.clear()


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
	if ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	if active and multiplayer.is_server():
		_mpgm_air_time += _delta
		if not _mpgm_pending_attach:
			var dev_pos: Vector3 = owner.global_position
			var gi = owner.game_instance
			if gi != null and "active_players" in gi and gi.active_players is Dictionary:
				for p in gi.active_players.values():
					if not _mpgm_can_attach(p) or owner.thrown_collision_exceptions.has(p):
						continue
					if p == thrower and _mpgm_air_time < MPGM_THROWER_IMMUNE_SECS:
						continue
					var pp: Vector3 = p.global_position
					if absf(pp.y - dev_pos.y) < 1.6 and Vector2(pp.x - dev_pos.x, pp.z - dev_pos.z).length() < 1.25:
						_mpgm_pending_attach = true
						state_machine.transition_to(&"Attached", {"target": p})
						return
		var hspeed: float = Vector2(owner.velocity.x, owner.velocity.z).length()
		if hspeed < 0.35:
			_mpgm_stall_time += _delta
		else:
			_mpgm_stall_time = 0.0

	if _mpgm_pending_attach:
		return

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
	if not multiplayer.is_server() or not active or _mpgm_pending_attach \
			or ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	if body is not SpineBreakerPlayer:
		return
	if owner.thrown_collision_exceptions.has(body):
		return
	if body == thrower and _mpgm_air_time < MPGM_THROWER_IMMUNE_SECS:
		return
	if not _mpgm_can_attach(body):
		var next_prey = null
		var gi = owner.game_instance
		if gi != null and gi.has_method("mpgm_pick_nearest_prey"):
			next_prey = gi.mpgm_pick_nearest_prey(owner, owner.global_position)
		_mpgm_pending_attach = true
		if next_prey != null:
			call_deferred(&"_mpgm_deferred_transition", &"Follow", {"target": next_prey}, _mpgm_throw_gen)
		elif body.active:
			call_deferred(&"_mpgm_deferred_transition", &"Follow", {"target": body}, _mpgm_throw_gen)
		else:
			call_deferred(&"_mpgm_deferred_transition", &"Idle", {"after_break": true}, _mpgm_throw_gen)
		return
	_mpgm_pending_attach = true
	call_deferred(&"_mpgm_deferred_transition", &"Attached", {"target": body}, _mpgm_throw_gen)
