extends "res://minigames/chisel_gauntlet_multiplayer/states/round_eliminate.gd"

## MPGM 4-12P RoundEliminate override:
## - <= 8P: Preserves vanilla single-shotgun sequential sweep.
## - > 8P: Runs two independent shotguns concurrently on disjoint seat halves
##   (Gun A: clockwise 0 .. mid - 1, Gun B: counter-clockwise N - 1 .. mid),
##   halving elimination wait time without overlapping or double-eliminating any player.

signal _mpgm_branch_done(branch_idx: int)


func enter(_msg: Dictionary = {}) -> void:
	if owner == null or owner.shotgun_check_order.size() <= 8 or owner.get("_mpgm_shotgun_b") == null:
		super.enter(_msg)
		return

	state_time = 0.0
	if not multiplayer.is_server():
		return

	var sg_a = owner.shotgun_handler
	var sg_b = owner.get("_mpgm_shotgun_b")
	if sg_a == null or sg_b == null:
		super.enter(_msg)
		return

	var players_by_position: Dictionary = owner.players_by_position.duplicate()
	var eliminate_ids: Array = owner.eliminate_players.keys()
	var full_order: Array = owner.shotgun_check_order.duplicate()
	var mid: int = full_order.size() / 2
	var seats_a: Array = full_order.slice(0, mid)
	var seats_b: Array = full_order.slice(mid)
	seats_b.reverse()

	if owner.has_method("zz_mpgm_set_shotgun_b_visible_rpc"):
		owner.zz_mpgm_set_shotgun_b_visible_rpc.rpc(true)

	var pending: Array[bool] = [true, true]
	_run_gun_branch(sg_a, seats_a, players_by_position, eliminate_ids, 0, pending)
	_run_gun_branch(sg_b, seats_b, players_by_position, eliminate_ids, 1, pending)

	while active and is_instance_valid(self) and is_inside_tree() and (pending[0] or pending[1]):
		await _mpgm_branch_done

	if not is_instance_valid(self) or not is_inside_tree() or owner == null or not is_instance_valid(owner):
		return

	if owner.has_method("zz_mpgm_set_shotgun_b_visible_rpc"):
		owner.zz_mpgm_set_shotgun_b_visible_rpc.rpc(false)

	if not active:
		return

	for k in owner.eliminate_players.keys():
		owner.active_players.erase(k)
	owner.check_game_end()


func _run_gun_branch(
	sg,
	seats: Array,
	players_by_position: Dictionary,
	eliminate_ids: Array,
	branch_idx: int,
	pending: Array[bool]
) -> void:
	if not active or not is_instance_valid(sg):
		pending[branch_idx] = false
		_mpgm_branch_done.emit(branch_idx)
		return

	sg.deploy_rpc.rpc()
	await sg.deployment_finished
	if not active or not is_instance_valid(sg):
		pending[branch_idx] = false
		_mpgm_branch_done.emit(branch_idx)
		return

	var first_valid_pos: int = -1
	var sequential: bool = true
	for seat in seats:
		if not active or not is_instance_valid(sg):
			break
		if not players_by_position.has(seat):
			sequential = false
			continue
		var nid = players_by_position[seat]
		if not owner.active_players.has(nid):
			sequential = false
			continue
		if first_valid_pos == -1:
			first_valid_pos = int(seat)
		var player = owner.active_players[nid]
		var rot_deg: float = float(owner.player_rotations[seat]) if (seat is int and int(seat) >= 0 and int(seat) < owner.player_rotations.size()) else 0.0
		var yaw: float = wrapf(rot_deg, -180.0, 180.0)
		sg.rotate_rpc.rpc(yaw, sequential)
		await sg.rotation_finished
		if not active or not is_instance_valid(self) or not is_inside_tree() or not is_instance_valid(sg):
			break
		if not is_instance_valid(player):
			sequential = false
			continue
		sequential = true
		var p_nid: int = int(player.player_presence.network_id) if player.player_presence != null else int(nid)
		sg.verifiy_player_rpc.rpc(eliminate_ids.has(p_nid), p_nid)
		await sg.player_verification_finished

	if active and is_instance_valid(self) and is_inside_tree() and is_instance_valid(sg) and first_valid_pos >= 0 and first_valid_pos < owner.player_rotations.size():
		sg.set_to_standby_rpc.rpc(wrapf(owner.player_rotations[first_valid_pos], -180.0, 180.0))
		await sg.verification_finished

	pending[branch_idx] = false
	_mpgm_branch_done.emit(branch_idx)
