extends "res://minigames/manufacture_gun/components/workstation/scripts/manufacture_gun_workstation.gd"

## 4-12P & Bot safety override for ManufactureGunWorkstation (枪械工厂工作台).
## 1. Prevents OOB index crashes when bots receive `local_set_item_sequence()`,
##    call `increment_item_sequence()`, or call `wrong_item_tried()` in online games
##    where `local_preview_item_meshes` and `sequence_preview_item_node_meshes` are empty.
## 2. Keeps host human `recipe_indicator_ligths` untouched when a bot makes a mistake
##    or inserts a component.


func _mpgm_is_bot_workstation() -> bool:
	if player_presence == null or not is_instance_valid(player_presence):
		return false
	var nid: int = int(player_presence.network_id)
	if nid >= 2147480000:
		return true
	if Engine.has_meta(&"mpgm_bots"):
		var meta = Engine.get_meta(&"mpgm_bots")
		if meta is Dictionary:
			var bots = (meta as Dictionary).get("bots", null)
			if bots is Dictionary and (bots as Dictionary).has(nid):
				return true
	return false


func local_set_item_sequence(_item_sequence):
	if GameManager != null and GameManager.local_game and not _mpgm_is_bot_workstation():
		if local_preview_item_meshes != null and not local_preview_item_meshes.is_empty():
			super(_item_sequence)
			return
	item_sequence = _item_sequence
	current_item_sequence_index = 0
	if local_preview_item_meshes != null and item_sequence is Array and not item_sequence.is_empty():
		var first_var: int = int(item_sequence[0])
		if first_var >= 0 and first_var < local_preview_item_meshes.size():
			var m = local_preview_item_meshes[first_var]
			if m != null and is_instance_valid(m):
				m.visible = true


func increment_item_sequence():
	var is_bot_ws: bool = _mpgm_is_bot_workstation()
	var is_local_game: bool = GameManager != null and GameManager.local_game
	if not is_bot_ws:
		if is_local_game and local_preview_item_meshes != null and not local_preview_item_meshes.is_empty():
			super()
			return
		if not is_local_game and sequence_preview_item_node_meshes != null and not sequence_preview_item_node_meshes.is_empty():
			super()
			return

	if not (item_sequence is Array) or current_item_sequence_index < 0 or current_item_sequence_index >= item_sequence.size():
		return
	item_received.emit(item_sequence[current_item_sequence_index])
	current_item_sequence_index += 1
	increment_assembly_rpc.rpc(current_item_sequence_index)
	if current_item_sequence_index >= item_sequence.size():
		can_interact = false
		set_has_gun_rpc.rpc(true)
	else:
		item_sequence_updated.emit(current_item_sequence_index)


func wrong_item_tried():
	if _mpgm_is_bot_workstation():
		return
	var is_local_game: bool = GameManager != null and GameManager.local_game
	if is_local_game:
		if local_preview_item_meshes == null or local_preview_item_meshes.is_empty():
			return
	else:
		if sequence_preview_item_node_meshes == null or sequence_preview_item_node_meshes.is_empty():
			return
	super()
