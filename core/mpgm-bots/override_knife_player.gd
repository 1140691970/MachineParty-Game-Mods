extends "res://minigames/knife_at_the_office/components/player/scripts/knife_at_the_office_player.gd"

## Container-based multi-syringe support for KnifeAtTheOfficePlayer.
## Matches MachineParty-Overtime:
## 1. Allows early syringe holders to keep searching other containers until hunting begins.
## 2. Sends the searched container's NodePath via `zz_mpgm_request_item_find_rpc` so the
##    server can track real syringes per container and relocate duplicates cleanly.
## 3. Blocks stabbing until `game_reference.searching_disabled` (hunting phase starts).
## 4. Supports `zz_mpgm_set_infected_speed_rpc` (1.05x for >=5P).

var _mpgm_pending_syringe: bool = false
var _mpgm_crumb: Vector3 = Vector3.ZERO
var _mpgm_prev_pos: Vector3 = Vector3.ZERO
var _mpgm_crumb_set: bool = false
var _mpgm_stuck_t: float = 0.0


func _physics_process(delta: float) -> void:
	super(delta)
	_mpgm_check_stuck(delta)


func _mpgm_is_bot_player() -> bool:
	if player_presence != null and "network_id" in player_presence:
		var nid: int = int(player_presence.network_id)
		if nid >= 2147480000 or nid < 0:
			return true
		if Engine.has_meta(&"mpgm_bots"):
			var bm = Engine.get_meta(&"mpgm_bots")
			if bm is Dictionary and (bm as Dictionary).get("bots") is Dictionary:
				return ((bm as Dictionary).get("bots") as Dictionary).has(nid)
	return false


func _mpgm_check_stuck(delta: float) -> void:
	if player_presence == null or _mpgm_is_bot_player():
		_mpgm_stuck_t = 0.0
		return
	if not GameManager.local_game and not is_multiplayer_authority():
		return
	if searching or not visible:
		_mpgm_stuck_t = 0.0
		return
	if not _mpgm_crumb_set:
		_mpgm_crumb = global_position
		_mpgm_prev_pos = global_position
		_mpgm_crumb_set = true
		return
	var moved: float = Vector2(global_position.x - _mpgm_prev_pos.x, global_position.z - _mpgm_prev_pos.z).length()
	_mpgm_prev_pos = global_position
	if Vector2(global_position.x - _mpgm_crumb.x, global_position.z - _mpgm_crumb.z).length() >= 0.9:
		_mpgm_crumb = global_position
	var inp := DynamicInput.get_vector(player_presence.device_id, "move_left", "move_right", "move_up", "move_down") if DynamicInput != null else Vector2.ZERO
	if inp.length() <= 0.2 or moved >= 0.04:
		_mpgm_stuck_t = 0.0
		return
	_mpgm_stuck_t += delta
	if _mpgm_stuck_t >= 2.5:
		_mpgm_stuck_t = 0.0
		teleport_rpc.rpc(_mpgm_crumb, global_rotation)


func update_interact(delta: float):
	# Bots drive cabinet searching directly via KnifeOfficeBrain; skip DynamicInput so it never cancels bot searches.
	if _mpgm_is_bot_player():
		return
	if GameManager.local_game and player_presence and not player_presence.local_controller_connected:
		if searching:
			stop_searching()
		return

	if PauseMenu.active:
		if searching:
			stop_searching()
		return

	if not can_search:
		return

	if game_reference != null and game_reference.searching_disabled:
		check_if_searching_on_hunting_phase_start()
		set_outline_stencil_alpha(0.0)
		return

	if searchables_in_range.is_empty():
		set_outline_stencil_alpha(0.0)

	for s in searchables_in_range:
		if s.in_use:
			set_outline_stencil_alpha(0.0)
		if s.searched:
			set_outline_stencil_alpha(0.0)
		if not s.outline_material_node.material_override:
			if GameManager.local_game:
				s.outline_material_node.layers = 0
				s.outline_material_node.set_layer_mask_value(local_visual_layer_from + 1, true)
			s.outline_material_node.material_override = outline_shader_material

		var col: Color = s.get_highlight_color()
		if col != Color.RED:
			set_outline_stencil_color(col)
		else:
			set_outline_stencil_alpha(0.0)
		break

	if not searching and DynamicInput.is_action_just_pressed(player_presence.device_id, "action_1"):
		for searchable in searchables_in_range:
			if searchable.searched:
				continue
			if searchable.in_use:
				continue

			searching = true
			anim_start_searching()
			current_searchable = searchable
			current_searchable.set_in_use_rpc.rpc(true)
			animation_tree.set("parameters/blend_run stand/blend_amount", 0.0)
			velocity = Vector3.ZERO
			start_searching_sound_rpc.rpc()
			break

	if searching and current_searchable:
		if not DynamicInput.is_action_pressed(player_presence.device_id, "action_1"):
			stop_searching()
			return

		search_progress += delta
		if search_progress >= 1.0:
			if game_reference != null and game_reference.has_method("zz_mpgm_request_item_find_rpc"):
				game_reference.zz_mpgm_request_item_find_rpc.rpc(
					player_presence.network_id,
					current_searchable.get_path()
				)
			elif game_reference != null:
				game_reference.request_item_find_rpc.rpc(player_presence.network_id)
			set_outline_stencil_alpha(0.0)
			current_searchable.set_searched_rpc.rpc(true)
			current_searchable = null
			search_progress = 0.0
			stop_searching()


func update_has_knife(_delta: float):
	# Bots drive attacks via KnifeOfficeBrain; skip DynamicInput so host/local input never triggers bot attacks.
	if _mpgm_is_bot_player():
		return
	# Block stabbing while the search phase is still open (multi-syringe waiting phase).
	if game_reference != null and not game_reference.searching_disabled:
		return
	super(_delta)


@rpc("any_peer", "call_local", "reliable")
func set_has_item_rpc(_has_item: bool, _equip_item: bool = true):
	if not _equip_item and _has_item:
		# Hidden pre-hunt hold or claw-infected player: record ownership without showing syringe model.
		has_item = true
		is_holding_syringe = false
		is_infected = true
		if syringe_in_hand != null:
			syringe_in_hand.visible = false
		return
	super(_has_item, _equip_item)


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_set_infected_speed_rpc(_multiplier: float) -> void:
	infected_move_speed_multiplier = _multiplier


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_hold_syringe_rpc(found_count: int, target_count: int) -> void:
	_mpgm_pending_syringe = true
	if _mpgm_is_bot_player():
		return
	if game_reference != null and game_reference.has_method("mpgm_on_local_pending_syringe"):
		var is_mine: bool = false
		if GameManager.local_game:
			is_mine = true
		elif player_presence != null and multiplayer != null and multiplayer.has_multiplayer_peer():
			is_mine = int(player_presence.network_id) == int(multiplayer.get_unique_id())
		elif is_multiplayer_authority():
			is_mine = true
		if is_mine:
			game_reference.call("mpgm_on_local_pending_syringe", found_count, target_count)


@rpc("any_peer", "call_local", "reliable")
func zz_mpgm_clear_pending_rpc() -> void:
	_mpgm_pending_syringe = false
