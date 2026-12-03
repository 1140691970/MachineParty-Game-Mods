extends "res://minigames/intermission_new/components/user_container_order_manager.gd"

## MPGM Override for user_container_order_manager.gd
## Computes both X and Y target positions from the 2-column scoreboard tables so
## rank-swap animations move cleanly across columns without drift.


func switch_places(container1: Intermission_UserContainer, container2: Intermission_UserContainer):
	if not is_instance_valid(container1) or not is_instance_valid(container2) or user_container_order_worker_instance == null:
		return
	var rank_container1 = container1.user_rank_value
	var rank_container2 = container2.user_rank_value
	var pos_to_move_container1_to = _mpgm_slot_position(container1, rank_container2)
	var pos_to_move_container2_to = _mpgm_slot_position(container2, rank_container1)

	var worker: Intermission_UserContainerOrder_Worker = user_container_order_worker_instance.instantiate()
	add_child(worker)
	worker.move_containers(container1, pos_to_move_container1_to, container2, pos_to_move_container2_to)
	container1.set_user_rank_label(rank_container2)
	container2.set_user_rank_label(rank_container1)


func _mpgm_slot_position(container: Intermission_UserContainer, rank: int) -> Vector3:
	var pos: Vector3 = container.transform.origin
	var index: int = rank - 1
	if index < 0 or intermission_score == null:
		return pos

	var ys_val = intermission_score.get("mpgm_rank_y_positions")
	if ys_val is Array and index < (ys_val as Array).size():
		pos.y = float((ys_val as Array)[index])
	elif index < intermission_score.rank_y_positions.size():
		pos.y = float(intermission_score.rank_y_positions[index])

	var xs_val = intermission_score.get("mpgm_rank_x_positions")
	if xs_val is Array and index < (xs_val as Array).size():
		pos.x = float((xs_val as Array)[index])

	return pos
