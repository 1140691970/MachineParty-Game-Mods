extends "res://minigames/burn_recycle/components/player/burn_recycle_player.gd"

## 4-12P BurnRecyclePlayer override (Overtime architecture + >8P opposite stations):
## 1. Fixes fixed 4-entry visual_parent_rotations OOB crash for seats >= 4.
## 2. Wraps client tally indicator index dynamically to (mpgm_seats - 1).
## 3. Bounds-checks belts/presses and skips missing active_press in set_eliminated_rpc cleanly.
## 4. Replaces hardcoded 4x4 look_at_seat match with dynamic N-seat angular offset formula.
## 5. Compensates belt UV step, resizes item_positions, AND rebuilds items dict cleanly.
## 6. Applies world offset Vector3 for both 5-8P Overtime outer ring and 9-12P opposite stations.
## 7. Deducts 1 point on wrong sort via apply_penalty() (clamped at 0) and refreshes score screen.


func _mpgm_seats() -> int:
	if game_instance != null and game_instance.get("mpgm_seats") != null:
		return maxi(int(game_instance.get("mpgm_seats")), 4)
	return 4


func _mpgm_uv_step() -> float:
	if game_instance != null and game_instance.get("mpgm_belt_uv_step") != null:
		return float(game_instance.get("mpgm_belt_uv_step"))
	return 0.028


func _mpgm_visual_rotation(seat: int) -> float:
	if seat < 8:
		var step: float = 90.0 if _mpgm_seats() <= 4 else 45.0
		return fposmod(180.0 + step * float(seat), 360.0)
	return fposmod(45.0 * float(seat - 8), 360.0)


func setup_clientside_visuals(_seat_counter: int):
	var tree: SceneTree = get_tree()
	if tree == null or not is_inside_tree():
		return
	await tree.create_timer(1.0, false).timeout
	if not is_inside_tree() or not is_instance_valid(game_instance):
		return
	var n: int = _mpgm_seats()
	game_instance.clientside_visuals_parent.rotation_degrees = Vector3(
		0.0, _mpgm_visual_rotation(_seat_counter), 0.0
	)
	var prev_seat: int = _seat_counter - 1
	if prev_seat < 0:
		prev_seat = n - 1
	for i in game_instance.player_parent_node.get_children():
		var pl: BurnRecyclePlayer = i as BurnRecyclePlayer
		if pl != null and pl.active_seat_index == prev_seat:
			for _indicator in game_instance.indicators:
				if _indicator != null and _indicator.indicator_id == _seat_counter and _indicator.get_child_count() > 0:
					pl.indicator = _indicator.get_child(0)
					break
			break


func set_active_belt(_seat_counter: int):
	active_seat_index = _seat_counter
	if is_instance_valid(debug):
		debug.text = "seat: " + str(_seat_counter)
	if game_instance != null and _seat_counter >= 0 and _seat_counter < game_instance.belts.size():
		active_belt = game_instance.belts[_seat_counter]


func set_active_press(_seat_counter: int):
	if game_instance == null:
		return
	for i in game_instance.presses:
		if i != null and i.press_id == _seat_counter:
			active_press = i
			break


func look_at_seat(_seat_index: int):
	if anim_camera_movement == null:
		return
	var n: int = _mpgm_seats()
	var offset: int = ((_seat_index - active_seat_index) % n + n) % n
	var direction: String = "center"
	if offset == 0:
		direction = "self"
	elif offset * 2 < n:
		direction = "right"
	elif offset * 2 == n:
		direction = "center"
	else:
		direction = "left"
	anim_camera_movement.play("look " + direction)


func move_items_visual():
	for slot_key in items.keys():
		var item = items[slot_key]
		if item == null or not is_instance_valid(item):
			continue
		var sidx: int = int(slot_key)
		if sidx < 0 or sidx >= item_positions.size() or item_positions[sidx] == null:
			continue
		var target_pos: Vector3 = (item_positions[sidx] as Node3D).position
		if item_tweens.has(item):
			var old_t = item_tweens[item]
			if old_t is Tween and (old_t as Tween).is_valid():
				(old_t as Tween).kill()
		var t: Tween = create_tween()
		t.tween_property(item, "position", target_pos, conveyor_move_time).set_ease(Tween.EASE_IN_OUT).set_trans(Tween.TRANS_QUAD)
		item_tweens[item] = t
		t.tween_callback(func() -> void: item_tweens.erase(item))

	if active_belt == null or not is_instance_valid(active_belt):
		return
	var mat: StandardMaterial3D = active_belt.get_active_material(0) as StandardMaterial3D
	if mat != null:
		var uv_step: float = _mpgm_uv_step()
		var t2: Tween = create_tween()
		var prev_uv: float = mat.uv1_offset.x
		t2.tween_property(mat, "uv1_offset", Vector3(prev_uv - uv_step, mat.uv1_offset.y, mat.uv1_offset.z), conveyor_move_time / 1.5)


@rpc("any_peer", "call_local", "reliable")
func set_eliminated_rpc():
	is_dead = true
	active = false
	if ik_left != null:
		ik_left.stop()
	if ik_right != null:
		ik_right.stop()
	if active_press != null:
		active_press.start_press()
	if anim_character != null:
		anim_character.play("thrown on control panel death1")
	hide_nametag()
	shake_camera()
	play_death_sound()


@rpc("any_peer", "call_local", "reliable")
func setup_rpc(_rotation_degrees: Vector3, _random_types_byte_array: PackedByteArray, _slots: int = 0, _offset: Vector3 = Vector3.ZERO):
	rotation_degrees = _rotation_degrees
	if _offset != Vector3.ZERO:
		position = _offset
	if _slots > 4 and _slots < item_positions.size():
		item_positions.resize(_slots)
		items.clear()
		for i in range(_slots):
			items[i] = null
	for b in _random_types_byte_array:
		random_item_types.append(BurnRecycleMinigame.ItemTypes.values()[b])


func apply_penalty():
	super()
	if valid_burns + valid_recycles > 0:
		if valid_burns > 0:
			valid_burns -= 1
		elif valid_recycles > 0:
			valid_recycles -= 1
		update_score_screen()
