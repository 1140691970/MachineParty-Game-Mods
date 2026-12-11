extends "res://minigames/spine_breaker/components/device/states/follow_state.gd"

## MPGM 4-12P Follow state override:
## Prevents attaching to players who already carry a device, avoids claimed targets,
## immediately retargets to the nearest unattached alive player when target is unavailable,
## and sidesteps around blocking players.

const MPGM_STUCK_RATIO: float = 0.35
const MPGM_STUCK_SECS: float = 0.5
const MPGM_DODGE_SECS: float = 0.7
const MPGM_DEADEND_RETRY: float = 1.25
const MPGM_STUCK_SNAP_SECS: float = 2.5

var _mpgm_stuck: float = 0.0
var _mpgm_stuck_total: float = 0.0
var _mpgm_good_time: float = 0.0
var _mpgm_dodge_left: float = 0.0
var _mpgm_dodge_dir: Vector3 = Vector3.ZERO
var _mpgm_dodge_sign: float = 1.0
var _mpgm_deadend_cd: float = 0.0
var _mpgm_pending_attach: bool = false
var _mpgm_enter_gen: int = 0


func enter(_msg: Dictionary = {}) -> void:
	if ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	_mpgm_enter_gen += 1
	_mpgm_stuck = 0.0
	_mpgm_stuck_total = 0.0
	_mpgm_good_time = 0.0
	_mpgm_dodge_left = 0.0
	_mpgm_dodge_sign = 1.0
	_mpgm_deadend_cd = 0.0
	_mpgm_pending_attach = false
	if multiplayer.is_server() and not ("mpgm_retired" in owner and owner.mpgm_retired) \
			and not owner.breaking_spine and owner.attached_to == null:
		if owner.global_position.y < -2.0 or owner.global_position.y > 2.5:
			if owner.has_method(&"mpgm_snap_to_navmesh"):
				owner.mpgm_snap_to_navmesh()
		if not owner.visible:
			owner.set_visibility_rpc.rpc(true)
		if owner.is_attached:
			owner.set_is_attached_rpc.rpc(false)
		owner.can_proximity_target = true
		owner.can_proximity_attach = true
		owner.set_collision_layer_value(1, true)
		owner.set_collision_mask_value(1, true)

	var fixed_msg: Dictionary = _msg
	var candidate = _msg.get("target", null)
	if candidate == null or not is_instance_valid(candidate) or not (candidate is SpineBreakerPlayer) or not candidate.active:
		var gi = owner.game_instance
		var alt = gi.mpgm_pick_nearest_prey(owner, owner.global_position, false) if (gi != null and gi.has_method("mpgm_pick_nearest_prey")) else null
		if alt != null:
			fixed_msg = _msg.duplicate()
			fixed_msg["target"] = alt
		else:
			call_deferred(&"_mpgm_deferred_transition", &"Idle", {"after_break": true}, _mpgm_enter_gen)
			return
	super.enter(fixed_msg)


func exit(_msg: Dictionary = {}) -> void:
	_mpgm_pending_attach = false
	_mpgm_enter_gen += 1
	super.exit(_msg)


func _mpgm_deferred_transition(next_state: StringName, msg: Dictionary, gen: int) -> void:
	if not is_instance_valid(self) or not active or _mpgm_enter_gen != gen:
		return
	if state_machine == null or state_machine.current_state != self:
		return
	if owner == null or not is_instance_valid(owner):
		return
	if ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	if next_state == &"Attached" and not _mpgm_can_take(msg.get("target")):
		_mpgm_pending_attach = false
		return
	state_machine.transition_to(next_state, msg)


func set_target(_target: SpineBreakerPlayer, new_target: bool):
	super.set_target(_target, new_target)
	if owner != null and target != null and is_instance_valid(target):
		if owner.navigation_agent != null:
			owner.navigation_agent.target_position = target.global_position
		if owner.navigation_update_timer != null and owner.navigation_update_timer.is_stopped():
			owner.navigation_update_timer.start(owner.navigation_update_interval)


func _on_navigation_timer_timeout():
	if not active:
		return
	if target == null or not is_instance_valid(target) or not target.active:
		target = null
		if owner.navigation_update_timer != null:
			owner.navigation_update_timer.start(owner.navigation_update_interval)
		return
	super._on_navigation_timer_timeout()


func _mpgm_can_take(p) -> bool:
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


func _mpgm_can_target(p) -> bool:
	var gi = owner.game_instance
	if gi != null and gi.has_method("mpgm_is_claimed_by_other"):
		if gi.mpgm_is_claimed_by_other(p, owner):
			return false
	return true


func _mpgm_should_yield_target(p) -> bool:
	var gi = owner.game_instance
	if gi != null and gi.has_method("mpgm_should_yield_target"):
		return bool(gi.mpgm_should_yield_target(p, owner))
	return false


func update_physics(_delta: float) -> void:
	if owner.mpgm_retired or owner.deactivated:
		return
	_mpgm_check_dead_end(_delta)
	if not active:
		return

	if _mpgm_dodge_left > 0.0:
		_mpgm_dodge_left -= _delta
		var dodge_before: Vector3 = owner.global_position
		var dodge_spd: float = maxf(owner.speed, 5.5)
		owner.velocity = Vector3(_mpgm_dodge_dir.x * dodge_spd, owner.velocity.y, _mpgm_dodge_dir.z * dodge_spd)
		if not owner.is_on_floor():
			owner.velocity.y -= 20.0 * _delta
		owner.move_and_slide()
		var dodge_got: float = Vector2(owner.global_position.x - dodge_before.x, owner.global_position.z - dodge_before.z).length()
		if dodge_got < dodge_spd * _delta * MPGM_STUCK_RATIO:
			_mpgm_stuck_total += _delta
			if _mpgm_stuck_total >= MPGM_STUCK_SNAP_SECS:
				_mpgm_stuck = 0.0
				_mpgm_stuck_total = 0.0
				_mpgm_dodge_left = 0.0
				if owner.has_method("mpgm_snap_to_navmesh"):
					owner.mpgm_snap_to_navmesh()
				if target != null and is_instance_valid(target) and owner.navigation_agent != null:
					owner.navigation_agent.target_position = target.global_position
		update_proximity_check()
		return

	var before: Vector3 = owner.global_position
	super.update_physics(_delta)
	if not active:
		return
	var move_dir: Vector3 = Vector3(owner.velocity.x, 0.0, owner.velocity.z)
	if move_dir.length() < 0.2 and target != null and is_instance_valid(target) and _mpgm_can_take(target):
		if owner.navigation_update_timer != null and owner.navigation_update_timer.is_stopped():
			owner.navigation_update_timer.start(owner.navigation_update_interval)
		var to_t := Vector3(target.global_position.x - owner.global_position.x, 0.0, target.global_position.z - owner.global_position.z)
		if to_t.length() > 0.5:
			var steer := to_t.normalized()
			var spd: float = maxf(owner.speed, owner.default_speed)
			owner.velocity = Vector3(steer.x * spd, owner.velocity.y, steer.z * spd)
			owner.move_and_slide()
			update_proximity_check()
			if not active:
				return
			move_dir = Vector3(owner.velocity.x, 0.0, owner.velocity.z)
	if move_dir.length() > 0.01:
		_mpgm_check_stuck(_delta, before, move_dir.normalized())


func _mpgm_check_dead_end(_delta: float) -> void:
	if not active or not multiplayer.is_server():
		return
	if _mpgm_deadend_cd > 0.0:
		_mpgm_deadend_cd -= _delta
		return

	var gi = owner.game_instance
	if target == null or not _mpgm_can_take(target):
		if gi != null and gi.has_method("mpgm_pick_nearest_prey"):
			var next_prey = gi.mpgm_pick_nearest_prey(owner, owner.global_position, false)
			if next_prey != null:
				set_target(next_prey, false)
				_mpgm_deadend_cd = 0.25
				return
		_mpgm_deadend_cd = MPGM_DEADEND_RETRY
		return

	if _mpgm_should_yield_target(target):
		if gi != null and gi.has_method("mpgm_pick_nearest_prey"):
			var next_unclaimed = gi.mpgm_pick_nearest_prey(owner, owner.global_position, true)
			if next_unclaimed != null and next_unclaimed != target:
				set_target(next_unclaimed, false)
				_mpgm_deadend_cd = 0.35
				return
		_mpgm_deadend_cd = 0.5
		return


func _mpgm_check_stuck(_delta: float, before: Vector3, dir: Vector3) -> void:
	var want: float = Vector2(owner.velocity.x, owner.velocity.z).length() * _delta
	var got: float = Vector2(owner.global_position.x - before.x, owner.global_position.z - before.z).length()
	if want <= 0.001 or got >= want * MPGM_STUCK_RATIO:
		_mpgm_stuck = 0.0
		_mpgm_good_time += _delta
		if _mpgm_good_time >= 0.3:
			_mpgm_stuck_total = 0.0
		return
	_mpgm_good_time = 0.0
	_mpgm_stuck += _delta
	_mpgm_stuck_total += _delta
	if _mpgm_stuck_total >= MPGM_STUCK_SNAP_SECS:
		_mpgm_stuck = 0.0
		_mpgm_stuck_total = 0.0
		_mpgm_dodge_left = 0.0
		if owner.has_method("mpgm_snap_to_navmesh"):
			owner.mpgm_snap_to_navmesh()
		if target != null and is_instance_valid(target) and owner.navigation_agent != null:
			owner.navigation_agent.target_position = target.global_position
		return
	if _mpgm_stuck < MPGM_STUCK_SECS:
		return
	_mpgm_stuck = 0.0
	_mpgm_dodge_dir = _mpgm_pick_dodge(dir)
	_mpgm_dodge_sign = -_mpgm_dodge_sign
	_mpgm_dodge_left = MPGM_DODGE_SECS


func _mpgm_pick_dodge(dir: Vector3) -> Vector3:
	var n: Vector3 = Vector3.ZERO
	for i in owner.get_slide_collision_count():
		var cn: Vector3 = owner.get_slide_collision(i).get_normal()
		if absf(cn.y) < 0.7:
			n = Vector3(cn.x, 0.0, cn.z).normalized()
			break
	if n != Vector3.ZERO:
		var side: Vector3 = n.cross(Vector3.UP).normalized() * _mpgm_dodge_sign
		if side.length() < 0.01:
			return n
		return (n * 0.45 + side * 0.85).normalized()
	var side_alt: Vector3 = dir.cross(Vector3.UP).normalized() * _mpgm_dodge_sign
	if side_alt.length() < 0.01:
		return -dir
	return (-dir * 0.25 + side_alt * 0.95).normalized()


func update_proximity_check():
	if not active or _mpgm_pending_attach or ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	var dev_pos: Vector3 = owner.global_position
	var target_distance: float = INF
	if target != null and is_instance_valid(target) and _mpgm_can_take(target) and not _mpgm_should_yield_target(target):
		var tp: Vector3 = target.global_position
		target_distance = Vector2(tp.x - dev_pos.x, tp.z - dev_pos.z).length()

	var candidates: Array = []
	var gi = owner.game_instance
	if gi != null and "active_players" in gi and gi.active_players is Dictionary:
		candidates = gi.active_players.values()
	else:
		candidates = owner.players_in_proximity

	var closest = null
	var closest_distance: float = INF
	for p in candidates:
		if not _mpgm_can_take(p):
			continue
		var pp: Vector3 = p.global_position
		if absf(pp.y - dev_pos.y) >= 1.6:
			continue
		var distance: float = Vector2(pp.x - dev_pos.x, pp.z - dev_pos.z).length()
		if distance < 1.45:
			_mpgm_pending_attach = true
			state_machine.transition_to(&"Attached", {
				"target": p
			})
			return
		if not _mpgm_can_target(p):
			continue
		if distance < closest_distance:
			closest_distance = distance
			closest = p
	if closest != target and closest != null and closest_distance < target_distance - 0.5:
		set_target(closest, false)


func _on_player_attach_entered(body):
	if not multiplayer.is_server() or not active or _mpgm_pending_attach \
			or ("mpgm_retired" in owner and owner.mpgm_retired) or owner.deactivated:
		return
	if not _mpgm_can_take(body):
		return
	_mpgm_pending_attach = true
	call_deferred(&"_mpgm_deferred_transition", &"Attached", {"target": body}, _mpgm_enter_gen)
