extends "res://minigames/spine_breaker/components/player/scripts/spine_breaker_player.gd"

## MPGM 4-12P SpineBreakerPlayer override:
## Binds to the exact attached device (2/3-device safe), bypasses other players/devices
## on throw wall_raycast, and routes break_spine/throw RPCs to the bound device.

const MPGM_THROW_BUFFER_SECS: float = 0.22

var mpgm_current_device: SpineBreakerDevice = null
var _mpgm_tinted: Array = []
var _mpgm_current_tint: Color = Color.WHITE
var _mpgm_attach_msec: int = 0
var _mpgm_throw_buffer_t: float = 0.0
var _mpgm_breaking: bool = false

static var _mpgm_tint_cache: Dictionary = {}


func _mpgm_all_devices() -> Array:
	var out: Array = []
	var gi = game_instance
	if gi == null or not is_instance_valid(gi):
		var p = get_parent()
		if p != null and is_instance_valid(p):
			var gp = p.get_parent()
			if gp != null and is_instance_valid(gp) and gp.has_method("choose_new_target"):
				gi = gp
	if gi != null and is_instance_valid(gi):
		var list = gi.get("_mpgm_devices")
		if list is Array:
			for d in list:
				if is_instance_valid(d) and not out.has(d):
					out.append(d)
		var gparent = gi if out.is_empty() else null
		if gparent != null:
			for ch in gparent.get_children():
				if ch is SpineBreakerDevice and is_instance_valid(ch) and not out.has(ch):
					out.append(ch)
	if spine_breaker_device != null and is_instance_valid(spine_breaker_device) and not out.has(spine_breaker_device):
		out.append(spine_breaker_device)
	return out


func _mpgm_dev() -> SpineBreakerDevice:
	if mpgm_current_device != null and is_instance_valid(mpgm_current_device):
		return mpgm_current_device
	return spine_breaker_device


func _mpgm_dev_to_throw() -> SpineBreakerDevice:
	if mpgm_current_device != null and is_instance_valid(mpgm_current_device) \
			and mpgm_current_device.attached_to == self \
			and not ("mpgm_retired" in mpgm_current_device and mpgm_current_device.mpgm_retired):
		return mpgm_current_device
	for d in _mpgm_all_devices():
		if not is_instance_valid(d) or ("mpgm_retired" in d and d.mpgm_retired):
			continue
		if d.attached_to == self:
			return d
	return null


func mpgm_mark_attached() -> void:
	_mpgm_attach_msec = Time.get_ticks_msec()


func _mpgm_hide_attached_visuals() -> void:
	has_spine_breaker = false
	_mpgm_throw_buffer_t = 0.0
	mpgm_current_device = null
	mpgm_set_visual_tint(Color.WHITE)
	if spine_breaker_visual != null:
		spine_breaker_visual.visible = false
	if has_method("set_spinebreaker_visuals"):
		set_spinebreaker_visuals()


func mpgm_set_visual_tint(c: Color, tex_key: String = "") -> int:
	if c == _mpgm_current_tint:
		return 0
	for row in _mpgm_tinted:
		var old_mi = row[0]
		if is_instance_valid(old_mi):
			old_mi.set_surface_override_material(row[1], row[2])
	_mpgm_tinted.clear()
	_mpgm_current_tint = c

	if c == Color.WHITE or visuals == null:
		return 0

	var n: int = 0
	var tint_hex: String = c.to_html()
	for node in visuals.find_children("", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s in mi.mesh.get_surface_count():
			var src = mi.get_active_material(s)
			if not (src is StandardMaterial3D):
				continue
			var sd: StandardMaterial3D = src as StandardMaterial3D
			if sd.albedo_texture == null:
				continue
			if tex_key != "":
				var fname: String = str(sd.albedo_texture.resource_path).get_file()
				if not fname.ends_with(tex_key):
					continue
			var cache_key: String = "%d:%s" % [sd.get_instance_id(), tint_hex]
			var m: StandardMaterial3D = null
			if _mpgm_tint_cache.has(cache_key):
				var cached = _mpgm_tint_cache[cache_key]
				if cached is StandardMaterial3D and is_instance_valid(cached):
					m = cached as StandardMaterial3D
			if m == null:
				if _mpgm_tint_cache.size() >= 128:
					_mpgm_tint_cache.clear()
				m = sd.duplicate() as StandardMaterial3D
				m.albedo_color = c
				_mpgm_tint_cache[cache_key] = m
			_mpgm_tinted.append([mi, s, mi.get_surface_override_material(s)])
			mi.set_surface_override_material(s, m)
			n += 1
	return n


func _process(delta: float) -> void:
	super._process(delta)
	var dev: SpineBreakerDevice = _mpgm_dev()
	if dev != null and is_instance_valid(dev) and dev.light_animation_player != null and blink_animation_player != null:
		blink_animation_player.speed_scale = dev.light_animation_player.speed_scale


func update_throwing(_delta: float):
	_mpgm_throw_buffer_t = maxf(0.0, _mpgm_throw_buffer_t - _delta)
	if not active or not has_spine_breaker:
		_mpgm_throw_buffer_t = 0.0
		return
	if player_presence == null:
		return
	if GameManager.local_game and not player_presence.local_controller_connected:
		return
	var pressed_rel: bool = DynamicInput.is_action_just_released(player_presence.device_id, "action_1")
	if not can_act or kicking:
		if pressed_rel:
			_mpgm_throw_buffer_t = MPGM_THROW_BUFFER_SECS
		return
	if pressed_rel or _mpgm_throw_buffer_t > 0.0:
		_mpgm_throw_buffer_t = 0.0
		throw_spine_breaker_rpc.rpc()
		kick_timeout = 0.2


@rpc("any_peer", "call_local", "reliable")
func set_spine_breaker_rpc(_has_spine_breaker: bool, _thrown: bool = false, _from_direction: int = 0):
	if not _has_spine_breaker:
		var still_owned: bool = false
		if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
			for d in _mpgm_all_devices():
				if is_instance_valid(d) and not ("mpgm_retired" in d and d.mpgm_retired) and d.attached_to == self:
					still_owned = true
					break
		if not still_owned:
			mpgm_current_device = null
			mpgm_set_visual_tint(Color.WHITE)
		_mpgm_throw_buffer_t = 0.0
	else:
		_mpgm_attach_msec = Time.get_ticks_msec()
	super.set_spine_breaker_rpc(_has_spine_breaker, _thrown, _from_direction)


func _mpgm_dev_for_break() -> SpineBreakerDevice:
	if mpgm_current_device != null and is_instance_valid(mpgm_current_device):
		return mpgm_current_device
	var list: Array = _mpgm_all_devices()
	for d in list:
		if not is_instance_valid(d):
			continue
		if d.state_machine != null and d.state_machine.current_state != null:
			if String(d.state_machine.current_state.name) == "BreakSpine" and d.state_machine.current_state.get("target") == self:
				return d
		if d.attached_to == self:
			return d
	if list.size() <= 1:
		return spine_breaker_device
	return null


@rpc("any_peer", "call_local", "reliable")
func setup_rpc(_position: Vector3, _device_node_path: NodePath, rot: Vector3 = Vector3.ZERO):
	_mpgm_breaking = false
	super.setup_rpc(_position, _device_node_path, rot)


@rpc("any_peer", "call_local", "reliable")
func break_spine_rpc():
	if _mpgm_breaking:
		return
	_mpgm_breaking = true
	var dev: SpineBreakerDevice = _mpgm_dev_for_break()
	var orig_dev: SpineBreakerDevice = spine_breaker_device
	if dev != null and is_instance_valid(dev):
		spine_breaker_device = dev
	await super.break_spine_rpc()
	if is_instance_valid(self) and is_inside_tree():
		spine_breaker_device = orig_dev
		_mpgm_hide_attached_visuals()
	_mpgm_breaking = false


@rpc("any_peer", "call_local", "reliable")
func throw_spine_breaker_rpc():
	if not active:
		return
	if multiplayer == null or not multiplayer.has_multiplayer_peer() or not multiplayer.is_server():
		super.throw_spine_breaker_rpc()
		return
	var dev: SpineBreakerDevice = _mpgm_dev_to_throw()
	if dev == null:
		return
	if not can_act:
		var elapsed: float = float(Time.get_ticks_msec() - _mpgm_attach_msec) / 1000.0
		if _mpgm_attach_msec > 0 and elapsed < maxf(attach_delay - 0.12, 0.25):
			return
		can_act = true
	var orig_dev: SpineBreakerDevice = spine_breaker_device
	spine_breaker_device = dev
	super.throw_spine_breaker_rpc()
	spine_breaker_device = orig_dev
