extends RefCounted

## Dual-mode anti-stuck Watchdog for spatial movement and stationary/interactive minigames.

var timeout_sec: float = 1.5
var stationary_timeout_sec: float = 2.0

var _sample_accum: float = 0.0
var _anchor_pos: Vector3 = Vector3.ZERO
var _has_anchor: bool = false
var _stall_accum: float = 0.0
var _stall_level: int = 0
var _escape_remaining: float = 0.0
var _escape_dir: Vector3 = Vector3.ZERO

var _last_sig: Variant = null
var _sig_has_init: bool = false
var _stationary_accum: float = 0.0

var _blacklist: Dictionary = {}


func _init(spatial_timeout: float = 1.5, stationary_timeout: float = 2.0) -> void:
	timeout_sec = maxf(spatial_timeout, 0.4)
	stationary_timeout_sec = maxf(stationary_timeout, 0.5)


func reset() -> void:
	_sample_accum = 0.0
	_has_anchor = false
	_stall_accum = 0.0
	_stall_level = 0
	_escape_remaining = 0.0
	_escape_dir = Vector3.ZERO
	_sig_has_init = false
	_last_sig = null
	_stationary_accum = 0.0
	_blacklist.clear()


func prune(delta: float) -> void:
	if _blacklist.is_empty():
		return
	var expired: Array = []
	for k in _blacklist.keys():
		var rem: float = float(_blacklist[k]) - delta
		if rem <= 0.0:
			expired.append(k)
		else:
			_blacklist[k] = rem
	for k in expired:
		_blacklist.erase(k)


func blacklist(key: Variant, duration: float = 2.5) -> void:
	if key == null:
		return
	_blacklist[key] = maxf(duration, 0.2)


func is_blacklisted(key: Variant) -> bool:
	return key != null and _blacklist.has(key)


func tick_spatial(pos: Vector3, desired_move: Vector3, delta: float, blocked: bool = false) -> Dictionary:
	prune(delta)
	if blocked:
		_stall_accum = 0.0
		_escape_remaining = 0.0
		_has_anchor = false
		return {"active": false, "move_dir": Vector3.ZERO, "should_retarget": false, "level": 0}

	if _escape_remaining > 0.0:
		_escape_remaining -= delta
		return {
			"active": true,
			"move_dir": _escape_dir,
			"should_retarget": false,
			"level": _stall_level,
		}

	if not _has_anchor:
		_anchor_pos = pos
		_has_anchor = true
		_sample_accum = 0.0
		_stall_accum = 0.0
		return {"active": false, "move_dir": Vector3.ZERO, "should_retarget": false, "level": 0}

	_sample_accum += delta
	if _sample_accum < 0.25:
		return {"active": false, "move_dir": Vector3.ZERO, "should_retarget": false, "level": 0}

	var step_dt: float = _sample_accum
	_sample_accum = 0.0
	var xz_dist: float = Vector2(pos.x - _anchor_pos.x, pos.z - _anchor_pos.z).length()
	if xz_dist >= 0.20:
		_anchor_pos = pos
		_stall_accum = 0.0
		_stall_level = 0
		return {"active": false, "move_dir": Vector3.ZERO, "should_retarget": false, "level": 0}

	# Even if desired_move was tiny/zero due to failed targeting, treat prolonged stillness as a stall.
	_stall_accum += step_dt
	if _stall_accum < timeout_sec:
		return {"active": false, "move_dir": Vector3.ZERO, "should_retarget": false, "level": 0}

	_stall_accum = 0.0
	_stall_level = mini(_stall_level + 1, 3)
	_anchor_pos = pos

	var base := Vector3(desired_move.x, 0.0, desired_move.z)
	if base.length_squared() < 0.001:
		var ang := randf_range(0.0, TAU)
		base = Vector3(cos(ang), 0.0, sin(ang))
	else:
		base = base.normalized()

	var sign_dir: float = -1.0 if randf() < 0.5 else 1.0
	var turn_rad: float = deg_to_rad(randf_range(95.0, 150.0)) * sign_dir
	if _stall_level >= 2:
		turn_rad = deg_to_rad(randf_range(120.0, 175.0)) * sign_dir
	_escape_dir = base.rotated(Vector3.UP, turn_rad).normalized()
	_escape_remaining = 0.60 if _stall_level == 1 else 0.85

	return {
		"active": true,
		"move_dir": _escape_dir,
		"should_retarget": true,
		"level": _stall_level,
	}


func tick_stationary(signature: Variant, delta: float, window_open: bool = true) -> bool:
	if not window_open:
		_stationary_accum = 0.0
		_sig_has_init = false
		return false
	if not _sig_has_init or signature != _last_sig:
		_last_sig = signature
		_sig_has_init = true
		_stationary_accum = 0.0
		return false
	_stationary_accum += delta
	if _stationary_accum >= stationary_timeout_sec:
		_stationary_accum = 0.0
		return true
	return false
