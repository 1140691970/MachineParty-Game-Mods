extends "res://minigames/chisel_gauntlet_multiplayer/components/player/scripts/chisel_gauntlet_player.gd"

## 4-12P ChiselGauntletPlayer override:
## 1. Supports zz_mpgm_set_radial_offset_rpc(delta_r) for 9-12P ring expansion at 100% scale.
## 2. Smoothly aims non-90-deg seats toward the nearest jumbotron screen during Memorize phase.
## 3. Hides other players' third-person visuals ONLY on the local client's own view during Memorize
##    so bots/remote peers never toggle the local player's visuals_third_person back ON (which
##    previously caused the player's own character model to block the chisel cube).
## 4. Supports splitscreen local layers cleanly without colliding with wall blood decal layer 10.

var _mpgm_seat_yaw: float = 0.0
var _mpgm_view_offset_deg: float = 0.0
var _mpgm_delta_r: float = 0.0
var _mpgm_view_t: float = 0.0
var _mpgm_rig_rest: Transform3D = Transform3D.IDENTITY
var _mpgm_rig_rest_taken: bool = false
var _mpgm_view_tween: Tween = null
var _mpgm_hidden_others: Array[Node3D] = []
var _mpgm_local_hidden_mask: int = 0
var _mpgm_lights_saved: bool = false
var _mpgm_light_orig: Dictionary = {}
var _mpgm_spectate_pos_saved: bool = false
var _mpgm_spectate_pos: Vector3 = Vector3.ZERO


func _ready() -> void:
	super()
	if spectate_camera != null and is_instance_valid(spectate_camera):
		spectate_camera.top_level = true


func _mpgm_restore_spectate_camera() -> void:
	if spectate_camera != null and is_instance_valid(spectate_camera):
		spectate_camera.top_level = true
		if _mpgm_spectate_pos_saved:
			spectate_camera.global_position = _mpgm_spectate_pos
			spectate_camera.global_rotation = Vector3.ZERO


@rpc("any_peer", "call_local", "reliable")
func set_spectate_position_rpc(_position: Vector3):
	_mpgm_spectate_pos = _position
	_mpgm_spectate_pos_saved = true
	if spectate_camera != null and is_instance_valid(spectate_camera):
		spectate_camera.top_level = true
	super(_position)
	_mpgm_restore_spectate_camera()


@rpc("any_peer", "call_local", "reliable")
func set_spectator_rpc():
	if not _mpgm_is_local_view():
		spectating = true
		return
	_mpgm_hide_others(false)
	_mpgm_restore_spectate_camera()
	super()


func _mpgm_is_local_view() -> bool:
	if player_presence == null:
		return false
	return GameManager.local_game or (multiplayer.get_unique_id() == int(player_presence.network_id))


func _mpgm_local_layer(seat: int, third_person: bool) -> int:
	var layer: int = 3 + clampi(seat, 0, 7) * 2 + int(third_person)
	return layer + int(layer >= 10)


func setup_local_visuals(player_index: int):
	player_index = clampi(player_index, 0, 7)
	var hand_layer: int = _mpgm_local_layer(player_index, false)
	var body_layer: int = _mpgm_local_layer(player_index, true)
	if local_camera != null:
		for layer in range(3, 20):
			if layer != 10:
				local_camera.set_cull_mask_value(layer, false)

	if visuals_third_person != null:
		visuals_third_person.visible = true
	if visuals_first_person != null:
		visuals_first_person.visible = true

	for mesh in local_first_person_meshes:
		if mesh != null:
			mesh.layers = 1 << (hand_layer - 1)

	if local_camera != null:
		local_camera.set_cull_mask_value(hand_layer, true)
		local_camera.set_cull_mask_value(body_layer, false)
		for i in 8:
			if i == player_index:
				continue
			local_camera.set_cull_mask_value(_mpgm_local_layer(i, true), true)

	if customization_assigner != null:
		customization_assigner.set_visibility_layer(1 << (body_layer - 1))

	for mesh in local_third_person_meshes:
		if mesh != null:
			mesh.layers = 1 << (body_layer - 1)


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_set_radial_offset_rpc(delta_r: float) -> void:
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.get_remote_sender_id() > 1:
		return
	var target_r: float = maxf(delta_r, 0.0)
	var diff: float = target_r - _mpgm_delta_r
	_mpgm_delta_r = target_r
	if absf(diff) > 0.0001:
		scale = Vector3.ONE
		global_position += global_transform.basis * Vector3(0.0, 0.0, -diff)
	if _mpgm_delta_r > 0.001:
		_mpgm_adjust_player_lights(_mpgm_delta_r)
	_mpgm_restore_spectate_camera()


@rpc("any_peer", "call_local", "reliable")
func teleport_rpc(_position: Vector3, _rotation: Vector3):
	super(_position, _rotation)
	_mpgm_set_seat_yaw(_rotation.y)
	if _mpgm_delta_r <= 0.001 and game_instance != null and is_instance_valid(game_instance):
		var game_dr = game_instance.get("_mpgm_delta_r")
		if game_dr != null and float(game_dr) > 0.001:
			_mpgm_delta_r = float(game_dr)
	if _mpgm_delta_r > 0.001:
		scale = Vector3.ONE
		global_position += global_transform.basis * Vector3(0.0, 0.0, -_mpgm_delta_r)
		_mpgm_adjust_player_lights(_mpgm_delta_r)
	_mpgm_restore_spectate_camera()


func _mpgm_adjust_player_lights(delta_r: float) -> void:
	var lroot := get_node_or_null("Lights") as Node3D
	if lroot == null:
		return
	if not _mpgm_lights_saved:
		_mpgm_lights_saved = true
		for ch in lroot.get_children():
			if ch is OmniLight3D:
				var ol := ch as OmniLight3D
				_mpgm_light_orig[String(ol.name)] = {
					"pos": ol.position,
					"range": ol.omni_range,
					"energy": ol.light_energy,
					"color": ol.light_color,
				}
	var scale_xz: float = (4.65 + delta_r) / 4.65
	var wall_ratio: float = (8.0 + delta_r) / 8.0
	var vanilla_col: Color = Color(0.7942, 0.6565, 0.6153, 1.0)
	if _mpgm_light_orig.has("OmniLight3D"):
		vanilla_col = _mpgm_light_orig["OmniLight3D"]["color"]

	for lname in _mpgm_light_orig.keys():
		var ol := lroot.get_node_or_null(lname) as OmniLight3D
		if ol == null:
			continue
		var info: Dictionary = _mpgm_light_orig[lname]
		var orig_pos: Vector3 = info["pos"]
		var orig_range: float = float(info["range"])
		var orig_energy: float = float(info["energy"])
		if lname == "OmniLight3D5" or lname == "OmniLight3D3":
			ol.position = orig_pos
			ol.omni_range = maxf(orig_range * scale_xz, 18.0)
		elif lname == "OmniLight3D":
			# Keep Jumbotron key light at the exact vanilla 4.26m offset from arena center for every seat.
			ol.position = orig_pos + Vector3(0.0, 0.0, delta_r)
			ol.omni_range = maxf(orig_range * scale_xz, 36.0)
		elif lname == "OmniLight3D2":
			ol.position = Vector3(orig_pos.x * wall_ratio, orig_pos.y, orig_pos.z + delta_r)
			ol.omni_range = maxf(orig_range * scale_xz, 36.0)
		elif lname == "OmniLight3D4":
			# Push the far-side light across the expanded pit so opposite players sit at the same ~5.3m distance as in 8P.
			ol.position = Vector3(orig_pos.x, 5.2, orig_pos.z + delta_r * 2.0)
			ol.light_energy = orig_energy * 2.6
			ol.omni_range = maxf(orig_range * scale_xz, 38.0)
			ol.shadow_enabled = false

	# Keep total OmniLight3D count under Lights <= 8 (5 vanilla + 3 added) in exact vanilla color.
	var extra_specs: Array = [
		["MPGMPlayerNearKey", Vector3(-0.434, 5.738, -4.256), 10.0, 20.0],
		["MPGMPlayerSideL", Vector3(-(4.65 + delta_r * 0.72), 5.5, delta_r * 1.45), 12.0, 36.0],
		["MPGMPlayerSideR", Vector3(4.65 + delta_r * 0.72, 5.5, delta_r * 1.45), 12.0, 36.0],
	]
	for spec in extra_specs:
		var ename: String = spec[0]
		var extra := lroot.get_node_or_null(ename) as OmniLight3D
		if extra == null:
			extra = OmniLight3D.new()
			extra.name = ename
			lroot.add_child(extra)
		extra.position = spec[1]
		extra.light_color = vanilla_col
		extra.light_energy = float(spec[2])
		extra.omni_range = float(spec[3])
		extra.omni_attenuation = 1.0
		extra.shadow_enabled = false


func _mpgm_camera_rig() -> Node3D:
	if camera_parent == null:
		return null
	return camera_parent.get_parent() as Node3D


func _mpgm_set_seat_yaw(yaw_deg: float) -> void:
	_mpgm_seat_yaw = yaw_deg
	var mod90: float = fposmod(yaw_deg, 90.0)
	if mod90 > 45.0:
		mod90 -= 90.0
	_mpgm_view_offset_deg = -mod90


func _mpgm_apply_view_t(t: float) -> void:
	_mpgm_view_t = t
	var rig: Node3D = _mpgm_camera_rig()
	if rig == null:
		return
	if not _mpgm_rig_rest_taken:
		_mpgm_rig_rest = rig.transform
		_mpgm_rig_rest_taken = true
	var deg: float = _mpgm_view_offset_deg * t
	var shift_z: float = _mpgm_delta_r * t
	var t_shift := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, shift_z))
	var t_rot := Transform3D(Basis(Vector3.UP, deg_to_rad(deg)), Vector3.ZERO)
	rig.transform = t_shift * t_rot * _mpgm_rig_rest


func _mpgm_aim_view(target_t: float, dur: float) -> void:
	if _mpgm_view_tween != null and _mpgm_view_tween.is_valid():
		_mpgm_view_tween.kill()
	if is_zero_approx(_mpgm_view_offset_deg) and _mpgm_delta_r <= 0.001:
		return
	if dur <= 0.0:
		_mpgm_apply_view_t(target_t)
		return
	var from_t: float = _mpgm_view_t
	_mpgm_view_tween = create_tween()
	_mpgm_view_tween.set_ease(Tween.EASE_IN_OUT)
	_mpgm_view_tween.set_trans(Tween.TRANS_SINE)
	_mpgm_view_tween.tween_method(_mpgm_apply_view_t, from_t, target_t, dur)


func _mpgm_hide_others(hide_them: bool) -> void:
	if (is_zero_approx(_mpgm_view_offset_deg) and _mpgm_delta_r <= 0.001) or get_parent() == null:
		return
	if GameManager.local_game:
		if local_camera == null:
			return
		if hide_them:
			if _mpgm_local_hidden_mask == 0:
				for index in 8:
					var bit: int = 1 << (_mpgm_local_layer(index, true) - 1)
					_mpgm_local_hidden_mask |= local_camera.cull_mask & bit
				local_camera.cull_mask &= ~_mpgm_local_hidden_mask
		else:
			local_camera.cull_mask |= _mpgm_local_hidden_mask
			_mpgm_local_hidden_mask = 0
		return

	if not _mpgm_is_local_view():
		return

	if not hide_them:
		for v in _mpgm_hidden_others:
			if is_instance_valid(v):
				v.visible = true
		_mpgm_hidden_others.clear()
		return

	if not _mpgm_hidden_others.is_empty():
		return

	for ch in get_parent().get_children():
		if ch != self and ch is ChiselGauntletPlayer:
			var other := ch as ChiselGauntletPlayer
			var v: Node3D = other.visuals_third_person
			if v != null and v.visible:
				v.visible = false
				_mpgm_hidden_others.append(v)


@rpc("any_peer", "call_local", "reliable")
func set_player_presence(_network_id: int):
	super(_network_id)
	if not GameManager.local_game and interaction_handler != null:
		var is_local: bool = _mpgm_is_local_view()
		if interaction_handler.submit_button != null:
			interaction_handler.submit_button.input_ray_pickable = is_local
		if interaction_handler.reset_button != null:
			interaction_handler.reset_button.input_ray_pickable = is_local
		if not is_local and interaction_handler.cube_segment_parent_node != null:
			var stack: Array[Node] = [interaction_handler.cube_segment_parent_node]
			while not stack.is_empty():
				var cur: Node = stack.pop_back()
				if cur is CollisionObject3D:
					(cur as CollisionObject3D).input_ray_pickable = false
				for ch in cur.get_children():
					stack.append(ch)


@rpc("any_peer", "call_local", "reliable")
func look_at_rpc(target: ChiselGauntletPlayer.LookAtTarget):
	if not alive:
		return
	match target:
		ChiselGauntletPlayer.LookAtTarget.Jumbotron:
			_mpgm_aim_view(1.0, 1.5)
			_mpgm_hide_others(true)
		ChiselGauntletPlayer.LookAtTarget.JumbotronInstant:
			_mpgm_aim_view(1.0, 0.0)
			_mpgm_hide_others(true)
		_:
			_mpgm_aim_view(0.0, 1.5)
			_mpgm_hide_others(false)
	super(target)
	if _mpgm_is_local_view() and not GameManager.local_game and visuals_third_person != null:
		visuals_third_person.visible = false
