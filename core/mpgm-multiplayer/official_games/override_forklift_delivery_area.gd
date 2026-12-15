extends "res://minigames/forklift_certified/components/delivery_area/forklift_certified_delivery_area.gd"

## 4-12P DeliveryArea override:
## - Caches indicator state (mpgm_indicator_state) to avoid speaker_mechanism audio spam.
## - Tracks teammate network_ids (mpgm_member_ids) so all teammates see their area spotlight.
## - Applies team score multiplier (mpgm_score_mult) consistently to counter_label.

var mpgm_indicator_state: int = -1
var mpgm_member_ids: Array[int] = []
var mpgm_score_mult: int = 1

var _mpgm_base_captured: bool = false
var _mpgm_base_col_size: Vector3 = Vector3(14.42004, 1.0, 13.01915)
var _mpgm_base_dmi_y: float = -0.25492
var _mpgm_base_counter_y: float = 0.0
var _mpgm_frame_active: bool = false
var _mpgm_active_team: bool = true
var _mpgm_led_mat: StandardMaterial3D = null


func _mpgm_capture_base() -> void:
	if _mpgm_base_captured:
		return
	_mpgm_base_captured = true
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	if col != null and col.shape is BoxShape3D:
		_mpgm_base_col_size = (col.shape as BoxShape3D).size
	if display_background_mesh_instance != null:
		_mpgm_base_dmi_y = display_background_mesh_instance.position.y
	if counter_label != null:
		_mpgm_base_counter_y = counter_label.position.y


func _mpgm_state_color(winning: bool) -> Color:
	if winning:
		return winning_color if winning_color is Color else Color(0.14, 0.95, 0.25)
	return losing_color if losing_color is Color else Color(0.95, 0.14, 0.12)


func _mpgm_ensure_led_mat() -> StandardMaterial3D:
	if _mpgm_led_mat == null:
		_mpgm_led_mat = StandardMaterial3D.new()
		_mpgm_led_mat.roughness = 0.35
		_mpgm_led_mat.emission_enabled = true
		_mpgm_apply_led_color(false)
	return _mpgm_led_mat


func _mpgm_apply_led_color(winning: bool) -> void:
	var mat := _mpgm_ensure_led_mat()
	var col: Color = _mpgm_state_color(winning)
	mat.albedo_color = col
	mat.emission = col
	mat.emission_energy_multiplier = 2.0


func _mpgm_dim_led() -> void:
	var mat := _mpgm_ensure_led_mat()
	mat.albedo_color = Color(0.12, 0.12, 0.13)
	mat.emission = Color.BLACK
	mat.emission_energy_multiplier = 0.0


func update_counter():
	if counter_label != null:
		counter_label.text = str(crates_in_area.size() * mpgm_score_mult).pad_zeros(2)


func _on_area_entered(body):
	super(body)
	if mpgm_score_mult != 1 and multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		update_counter_rpc.rpc(crates_in_area.size() * mpgm_score_mult)


func _on_area_exited(body):
	super(body)
	if mpgm_score_mult != 1 and multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		update_counter_rpc.rpc(crates_in_area.size() * mpgm_score_mult)


@rpc("any_peer", "call_local", "reliable")
func set_owner_rpc(network_id: int):
	mpgm_indicator_state = -1
	if network_id <= belongs_to_threshold:
		mpgm_member_ids.clear()
		mpgm_score_mult = 1
		_mpgm_active_team = false
		_mpgm_dim_led()
	else:
		_mpgm_active_team = true
		_mpgm_apply_led_color(false)
	super(network_id)


@rpc("any_peer", "call_local", "reliable")
func set_indicator_light_rpc(winning: bool):
	super(winning)
	if _mpgm_active_team:
		_mpgm_apply_led_color(winning)
	else:
		_mpgm_dim_led()


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_add_owner_rpc(network_id: int) -> void:
	if not mpgm_member_ids.has(network_id):
		mpgm_member_ids.append(network_id)
	if multiplayer.get_unique_id() == network_id and area_light != null:
		area_light.visible = true


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_set_score_mult_rpc(mult: int) -> void:
	mpgm_score_mult = maxi(1, mult)
	if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
		update_counter_rpc.rpc(crates_in_area.size() * mpgm_score_mult)


func zz_mpgm_ensure_unique_material() -> void:
	mpgm_indicator_state = -1
	_mpgm_led_mat = null
	if material is Material:
		material = (material as Material).duplicate()
	if border_mesh_instance != null:
		var mat := border_mesh_instance.get_surface_override_material(0)
		if mat == null and border_mesh_instance.mesh != null and border_mesh_instance.mesh.get_surface_count() > 0:
			mat = border_mesh_instance.mesh.surface_get_material(0)
		if mat is Material:
			var dup := (mat as Material).duplicate()
			border_mesh_instance.set_surface_override_material(0, dup)
			material = dup
	if display_background_mesh_instance != null:
		var bg_mat := display_background_mesh_instance.get_surface_override_material(0)
		if bg_mat is Material:
			display_background_mesh_instance.set_surface_override_material(0, (bg_mat as Material).duplicate())


func zz_mpgm_configure_area_visuals(use_uniform_frame: bool, target_w: float = 13.2, target_d: float = 12.0) -> void:
	_mpgm_capture_base()
	_mpgm_frame_active = use_uniform_frame
	var col := get_node_or_null("CollisionShape3D") as CollisionShape3D
	var frame := get_node_or_null("MpgmAreaBorderFrame") as Node3D

	if not use_uniform_frame:
		if col != null and col.shape is BoxShape3D:
			(col.shape as BoxShape3D).size = _mpgm_base_col_size
		if border_mesh_instance != null:
			border_mesh_instance.visible = true
		if display_background_mesh_instance != null:
			display_background_mesh_instance.position.y = _mpgm_base_dmi_y
		if counter_label != null:
			counter_label.position.y = _mpgm_base_counter_y
		if frame != null:
			frame.visible = false
		return

	if col != null and col.shape is BoxShape3D:
		if not col.shape.has_meta(&"mpgm_unique_shape"):
			col.shape = col.shape.duplicate()
			col.shape.set_meta(&"mpgm_unique_shape", true)
		(col.shape as BoxShape3D).size = Vector3(target_w, _mpgm_base_col_size.y, target_d)

	# Hide vanilla sunken border so corners do not retain larger/darker outlines than extra zones.
	if border_mesh_instance != null:
		border_mesh_instance.visible = false
	if display_background_mesh_instance != null:
		display_background_mesh_instance.position.y = 0.05
	if counter_label != null and counter_label.get_parent() == self and counter_label.position.y < 0.08:
		counter_label.position.y = 0.12

	var cx: float = col.position.x if col != null else 0.445862
	var cz: float = col.position.z if col != null else -3.132858

	if frame == null:
		frame = Node3D.new()
		frame.name = "MpgmAreaBorderFrame"
		add_child(frame)

		var rim_mat := StandardMaterial3D.new()
		rim_mat.albedo_color = Color(0.025, 0.025, 0.03)
		rim_mat.roughness = 0.85

		var led_mat := _mpgm_ensure_led_mat()
		var rim_t: float = 0.78
		var rim_h: float = 0.03
		var rim_y: float = 0.020
		var led_t: float = 0.42
		var led_h: float = 0.035
		var led_y: float = 0.040

		var specs := [
			["Rim_North", Vector3(target_w + rim_t, rim_h, rim_t), Vector3(cx, rim_y, cz - target_d * 0.5), rim_mat],
			["Rim_South", Vector3(target_w + rim_t, rim_h, rim_t), Vector3(cx, rim_y, cz + target_d * 0.5), rim_mat],
			["Rim_West", Vector3(rim_t, rim_h, target_d + rim_t), Vector3(cx - target_w * 0.5, rim_y, cz), rim_mat],
			["Rim_East", Vector3(rim_t, rim_h, target_d + rim_t), Vector3(cx + target_w * 0.5, rim_y, cz), rim_mat],
			["Led_North", Vector3(target_w + led_t, led_h, led_t), Vector3(cx, led_y, cz - target_d * 0.5), led_mat],
			["Led_South", Vector3(target_w + led_t, led_h, led_t), Vector3(cx, led_y, cz + target_d * 0.5), led_mat],
			["Led_West", Vector3(led_t, led_h, target_d + led_t), Vector3(cx - target_w * 0.5, led_y, cz), led_mat],
			["Led_East", Vector3(led_t, led_h, target_d + led_t), Vector3(cx + target_w * 0.5, led_y, cz), led_mat],
		]
		for spec in specs:
			var bar := MeshInstance3D.new()
			bar.name = str(spec[0])
			var box := BoxMesh.new()
			box.size = spec[1] as Vector3
			bar.mesh = box
			bar.material_override = spec[3] as Material
			bar.position = spec[2] as Vector3
			bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			frame.add_child(bar)

	else:
		var led_mat := _mpgm_ensure_led_mat()
		for child in frame.get_children():
			if child is MeshInstance3D and child.name.begins_with("Led_"):
				(child as MeshInstance3D).material_override = led_mat

	frame.visible = true
	if _mpgm_active_team:
		_mpgm_apply_led_color(mpgm_indicator_state == 1)
	else:
		_mpgm_dim_led()
