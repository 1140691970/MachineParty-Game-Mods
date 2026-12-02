extends "res://minigames/spine_breaker/components/device/states/follow_state.gd"

## MPGM 4-12P Follow state override:
## Prevents attaching to players who already carry a device, avoids claimed targets,
## immediately retargets to the nearest unattached alive player when target is unavailable,
## and sidesteps around blocking players.

const MPGM_STUCK_RATIO: float = 0.35
const MPGM_STUCK_SECS: float = 0.5
const MPGM_DODGE_SECS: float = 0.8
const MPGM_DEADEND_RETRY: float = 1.25

var _mpgm_stuck: float = 0.0
var _mpgm_dodge_left: float = 0.0
var _mpgm_dodge_dir: Vector3 = Vector3.ZERO
var _mpgm_deadend_cd: float = 0.0


func enter(_msg: Dictionary = {}) -> void:
	_mpgm_stuck = 0.0
	_mpgm_dodge_left = 0.0
	_mpgm_deadend_cd = 0.0
	if not owner.mpgm_retired and not owner.breaking_spine and owner.attached_to == null:
		owner.visible = true
		owner.set_collision_layer_value(1, true)
		owner.set_collision_mask_value(1, true)
	super.enter(_msg)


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
	_mpgm_check_dead_end(_delta)
	if not active:
		return

	if _mpgm_dodge_left > 0.0:
		_mpgm_dodge_left -= _delta
		var dodge_spd: float = maxf(owner.speed, 5.5)
		owner.velocity = Vector3(_mpgm_dodge_dir.x * dodge_spd, owner.velocity.y, _mpgm_dodge_dir.z * dodge_spd)
		if not owner.is_on_floor():
			owner.velocity.y -= 20.0 * _delta
		owner.move_and_slide()
		update_proximity_check()
		return

	var before: Vector3 = owner.global_position
	super.update_physics(_delta)
	if not active:
		return
	var move_dir: Vector3 = Vector3(owner.velocity.x, 0.0, owner.velocity.z)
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
		return
	_mpgm_stuck += _delta
	if _mpgm_stuck < MPGM_STUCK_SECS:
		return
	_mpgm_stuck = 0.0
	_mpgm_dodge_dir = _mpgm_pick_dodge(dir)
	_mpgm_dodge_left = MPGM_DODGE_SECS


func _mpgm_pick_dodge(dir: Vector3) -> Vector3:
	var n: Vector3 = Vector3.ZERO
	for i in owner.get_slide_collision_count():
		var cn: Vector3 = owner.get_slide_collision(i).get_normal()
		if absf(cn.y) < 0.7:
			n = cn
			break
	var side: Vector3 = (n.cross(Vector3.UP) if n != Vector3.ZERO else dir.cross(Vector3.UP))
	side.y = 0.0
	if side.length() < 0.01:
		return dir
	side = side.normalized()
	if side.dot(dir) < 0.0:
		side = -side
	return (side * 0.8 + dir * 0.4).normalized()


func update_proximity_check():
	var target_distance: float = INF
	if target != null and is_instance_valid(target) and _mpgm_can_take(target) and not _mpgm_should_yield_target(target):
		target_distance = owner.global_position.distance_to(target.global_position)
	var closest = null
	var closest_distance: float = INF
	for p in owner.players_in_proximity:
		if not _mpgm_can_take(p):
			continue
		var distance: float = owner.global_position.distance_to(p.global_position)
		if distance < 1.45:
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
	if not active:
		return
	if not _mpgm_can_take(body):
		return
	super._on_player_attach_entered(body)
