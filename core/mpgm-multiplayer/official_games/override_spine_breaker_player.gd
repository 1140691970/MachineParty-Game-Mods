extends "res://minigames/spine_breaker/components/player/scripts/spine_breaker_player.gd"

## MPGM 4-12P SpineBreakerPlayer override:
## Binds to the exact attached device (2/3-device safe), bypasses other players/devices
## on throw wall_raycast, and routes break_spine/throw RPCs to the bound device.

var mpgm_current_device: SpineBreakerDevice = null
var _mpgm_tinted: Array = []


func _mpgm_dev() -> SpineBreakerDevice:
	if mpgm_current_device != null and is_instance_valid(mpgm_current_device):
		return mpgm_current_device
	return spine_breaker_device


func _mpgm_dev_to_throw() -> SpineBreakerDevice:
	if mpgm_current_device != null and is_instance_valid(mpgm_current_device) \
			and mpgm_current_device.attached_to == self:
		return mpgm_current_device
	if game_instance != null:
		var list = game_instance.get("_mpgm_devices")
		if list is Array:
			for d in list:
				if is_instance_valid(d) and d.attached_to == self:
					return d
	return null


func mpgm_set_visual_tint(c: Color, tex_key: String = "") -> int:
	for row in _mpgm_tinted:
		var old_mi = row[0]
		if is_instance_valid(old_mi):
			old_mi.set_surface_override_material(row[1], row[2])
	_mpgm_tinted.clear()

	if c == Color.WHITE or visuals == null:
		return 0

	var n: int = 0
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
			var m: StandardMaterial3D = sd.duplicate() as StandardMaterial3D
			m.albedo_color = c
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
	if not has_spine_breaker:
		return
	var temp_exclusions: Array = []
	if wall_raycast != null:
		for _step in range(4):
			wall_raycast.force_raycast_update()
			if not wall_raycast.is_colliding():
				break
			var hit = wall_raycast.get_collider()
			if hit is SpineBreakerPlayer or hit is SpineBreakerDevice:
				wall_raycast.add_exception(hit)
				temp_exclusions.append(hit)
			else:
				break
	super.update_throwing(_delta)
	if wall_raycast != null:
		for hit in temp_exclusions:
			if is_instance_valid(hit):
				wall_raycast.remove_exception(hit)


@rpc("any_peer", "call_local", "reliable")
func set_spine_breaker_rpc(_has_spine_breaker: bool, _thrown: bool = false, _from_direction: int = 0):
	if not _has_spine_breaker:
		mpgm_current_device = null
		mpgm_set_visual_tint(Color.WHITE)
	super.set_spine_breaker_rpc(_has_spine_breaker, _thrown, _from_direction)


func _mpgm_dev_for_break() -> SpineBreakerDevice:
	if mpgm_current_device != null and is_instance_valid(mpgm_current_device):
		return mpgm_current_device
	if game_instance != null:
		var list = game_instance.get("_mpgm_devices")
		if list is Array:
			for d in list:
				if not is_instance_valid(d) or d.state_machine == null or d.state_machine.current_state == null:
					continue
				if String(d.state_machine.current_state.name) == "BreakSpine" and d.state_machine.current_state.get("target") == self:
					return d
			if list.size() <= 1:
				return spine_breaker_device
			return null
	return spine_breaker_device


@rpc("any_peer", "call_local", "reliable")
func break_spine_rpc():
	var dev: SpineBreakerDevice = _mpgm_dev_for_break()
	var orig_dev: SpineBreakerDevice = spine_breaker_device
	if dev != null and is_instance_valid(dev):
		spine_breaker_device = dev
	await super.break_spine_rpc()
	if is_instance_valid(self):
		spine_breaker_device = orig_dev


@rpc("any_peer", "call_local", "reliable")
func throw_spine_breaker_rpc():
	if not multiplayer.is_server():
		super.throw_spine_breaker_rpc()
		return
	var dev: SpineBreakerDevice = _mpgm_dev_to_throw()
	if dev == null:
		return
	var orig_dev: SpineBreakerDevice = spine_breaker_device
	spine_breaker_device = dev
	super.throw_spine_breaker_rpc()
	spine_breaker_device = orig_dev
