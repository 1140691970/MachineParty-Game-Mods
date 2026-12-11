extends "res://minigames/intermission_new/components/intermission_score_screen.gd"

## MPGM Override for intermission_score_screen.gd
## Pre-allocates up to 12 3D scoreboard slots and lays them out dynamically by actual match player count:
##   - <= 4P: Preserves vanilla 1-column positions and full scale.
##   - 5–8P / 9–10P / 11–12P: Crisp 2-column layout with proportional scaling,
##     re-resolving all duplicated Label3D references so every player displays cleanly!

const MAX_SCORE_SLOTS := 12

var mpgm_rank_y_positions: Array[float] = [0.84, 0.325, -0.19, -0.705]
var mpgm_rank_x_positions: Array[float] = []
var _mpgm_rank_x_offsets: Array[float] = []
var _mpgm_base_x: float = 0.0

var _mpgm_base_captured: bool = false
var _mpgm_orig_positions: Array[Vector3] = []
var _mpgm_orig_scales: Array[Vector3] = []
var _mpgm_orig_left_x: float = 0.0
var _mpgm_orig_src_x: float = 0.0
var _mpgm_lerp_first: float = 0.0
var _mpgm_lerp_last: float = 0.0
var _mpgm_layout_bucket: int = -1


static func _get_target_capacity() -> int:
	return MAX_SCORE_SLOTS


func _mp8_extend() -> void:
	pass


func _ready() -> void:
	super()
	_mpgm_extend_scoreboard.call_deferred()


func _mpgm_capture_base() -> void:
	if _mpgm_base_captured or user_container_array.is_empty():
		return
	var n: int = user_container_array.size()
	var src: Intermission_UserContainer = user_container_array[0]
	if not is_instance_valid(src):
		return
	_mpgm_orig_positions.clear()
	_mpgm_orig_scales.clear()
	for i in range(n):
		var uc: Intermission_UserContainer = user_container_array[i]
		if is_instance_valid(uc):
			_mpgm_orig_positions.append(uc.position)
			_mpgm_orig_scales.append(uc.scale)
		else:
			_mpgm_orig_positions.append(Vector3.ZERO)
			_mpgm_orig_scales.append(Vector3.ONE)
	_mpgm_orig_left_x = 0.0
	for child in src.get_children():
		if child is Node3D:
			_mpgm_orig_left_x = minf(_mpgm_orig_left_x, (child as Node3D).position.x)
	_mpgm_orig_src_x = src.position.x
	_mpgm_lerp_first = src.lerp_duration_score
	var last_uc = user_container_array[n - 1]
	_mpgm_lerp_last = last_uc.lerp_duration_score if is_instance_valid(last_uc) else _mpgm_lerp_first
	_mpgm_base_captured = true


func _mpgm_extend_scoreboard() -> void:
	var target: int = _get_target_capacity()
	var n: int = user_container_array.size()
	if n == 0:
		return
	_mpgm_capture_base()
	if n >= target:
		_mpgm_apply_layout(_mpgm_active_player_count(0))
		return

	var src: Intermission_UserContainer = user_container_array[0]
	if not is_instance_valid(src):
		return
	var parent: Node = src.get_parent()
	if parent == null:
		return

	for i in range(n, target):
		var dup: Intermission_UserContainer = src.duplicate()
		dup.name = "MpgmScoreUser%d" % (i + 1)
		_mpgm_reresolve_children(src, dup)
		dup.container_id = i
		dup.visible = false
		parent.add_child(dup)
		user_container_array.append(dup)

	for uc in user_container_array:
		if is_instance_valid(uc):
			_mpgm_embolden_3d(uc)

	score_container_nodes = user_container_array.duplicate()
	for uc in user_container_array:
		if is_instance_valid(uc):
			uc.user_container_array = user_container_array.duplicate()

	_mpgm_apply_layout(_mpgm_active_player_count(0))
	print("[MPGM] 3D Scoreboard ready: %d -> %d pre-allocated slots" % [n, user_container_array.size()])


func _mpgm_active_player_count(score_count: int = 0) -> int:
	var pres_n: int = 0
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var pm = (ml as SceneTree).root.get_node_or_null("PlayerManager")
		if pm != null and "player_presences" in pm:
			pres_n = (pm.player_presences as Dictionary).size()
	var active: int = maxi(score_count, pres_n)
	if active <= 0:
		active = 4
	return clampi(active, 1, MAX_SCORE_SLOTS)


func _mpgm_layout_bucket_for(active_count: int) -> int:
	if active_count <= 4:
		return 4
	if active_count <= 8:
		return 8
	if active_count <= 10:
		return 10
	return 12


func _mpgm_apply_layout(active_count: int) -> void:
	if user_container_array.is_empty():
		return
	_mpgm_capture_base()
	var bucket: int = _mpgm_layout_bucket_for(active_count)
	if bucket == _mpgm_layout_bucket:
		return
	_mpgm_layout_bucket = bucket

	var total_slots: int = user_container_array.size()
	var vanilla_n: int = _mpgm_orig_positions.size()

	if bucket <= 4:
		mpgm_rank_y_positions.clear()
		mpgm_rank_x_positions.clear()
		_mpgm_rank_x_offsets.clear()
		_mpgm_base_x = _mpgm_orig_src_x
		for i in range(total_slots):
			var uc: Intermission_UserContainer = user_container_array[i]
			if i < vanilla_n:
				var orig_pos: Vector3 = _mpgm_orig_positions[i]
				var orig_scale: Vector3 = _mpgm_orig_scales[i]
				mpgm_rank_y_positions.append(orig_pos.y)
				mpgm_rank_x_positions.append(orig_pos.x)
				_mpgm_rank_x_offsets.append(0.0)
				if is_instance_valid(uc):
					uc.scale = orig_scale
					uc.position.x = orig_pos.x
					uc.position.y = orig_pos.y
					uc.lerp_duration_score = lerpf(_mpgm_lerp_first, _mpgm_lerp_last, float(i) / float(maxi(1, vanilla_n - 1)))
			else:
				var fallback_y: float = 0.84 - float(i) * 0.515
				mpgm_rank_y_positions.append(fallback_y)
				mpgm_rank_x_positions.append(_mpgm_orig_src_x)
				_mpgm_rank_x_offsets.append(0.0)
				if is_instance_valid(uc):
					uc.scale = _mpgm_orig_scales[0] if vanilla_n > 0 else Vector3.ONE
					uc.position.x = _mpgm_orig_src_x
					uc.position.y = fallback_y
					uc.visible = false
		return

	var target: int = mini(bucket, total_slots)
	var cols: int = 2
	var col_gap: float = 3.5
	var s: float = 0.48 if target <= 8 else (0.42 if target <= 10 else (0.37 if target <= 12 else 0.30))
	var step: float = 0.515 if target <= 8 else (0.41 if target <= 10 else (0.34 if target <= 12 else 0.255))

	var per_col: int = int(ceilf(float(target) / float(cols)))
	var base_y: float = 0.84
	mpgm_rank_y_positions.clear()
	_mpgm_rank_x_offsets.clear()
	for i in range(total_slots):
		mpgm_rank_y_positions.append(base_y - float(i % per_col) * step)
		_mpgm_rank_x_offsets.append(float(i / per_col) * col_gap)

	var x_shift: float = _mpgm_orig_left_x * (1.0 - s)
	_mpgm_base_x = _mpgm_orig_src_x + x_shift

	mpgm_rank_x_positions.clear()
	for i in range(total_slots):
		mpgm_rank_x_positions.append(_mpgm_base_x + _mpgm_rank_x_offsets[i])

	for i in range(total_slots):
		var uc: Intermission_UserContainer = user_container_array[i]
		if not is_instance_valid(uc):
			continue
		uc.scale = Vector3.ONE * s
		uc.position.x = mpgm_rank_x_positions[i]
		uc.position.y = mpgm_rank_y_positions[i]
		uc.lerp_duration_score = lerpf(_mpgm_lerp_first, _mpgm_lerp_last, float(mini(i, target - 1)) / float(maxi(1, target - 1)))
		if i >= target:
			uc.visible = false


func _mpgm_reresolve_children(src: Intermission_UserContainer, dup: Intermission_UserContainer) -> void:
	if is_instance_valid(src.anim_connector):
		dup.anim_connector = dup.get_node(src.get_path_to(src.anim_connector))
	if is_instance_valid(src.label_rank):
		dup.label_rank = dup.get_node(src.get_path_to(src.label_rank))
	if is_instance_valid(src.label_score):
		dup.label_score = dup.get_node(src.get_path_to(src.label_score))
	if is_instance_valid(src.label_name):
		dup.label_name = dup.get_node(src.get_path_to(src.label_name))
	if is_instance_valid(src.speaker_connector):
		dup.speaker_connector = dup.get_node(src.get_path_to(src.speaker_connector))
	var ops: Array[GeometryInstance3D] = []
	for op in src.opacity_visuals:
		if is_instance_valid(op):
			var re = dup.get_node_or_null(src.get_path_to(op))
			if re != null:
				ops.append(re)
	dup.opacity_visuals = ops


func _mpgm_embolden_3d(uc: Intermission_UserContainer) -> void:
	if uc.has_meta(&"mpgm_emboldened"):
		return
	uc.set_meta(&"mpgm_emboldened", true)
	for lbl in [uc.label_rank, uc.label_score, uc.label_name]:
		if lbl is Label3D and is_instance_valid(lbl) and (lbl as Label3D).font != null:
			var fv := FontVariation.new()
			fv.base_font = (lbl as Label3D).font
			fv.variation_embolden = 0.12
			(lbl as Label3D).font = fv


func _mpgm_place(uc: Node3D, i: int) -> void:
	if i < mpgm_rank_y_positions.size():
		uc.position.y = mpgm_rank_y_positions[i]
	if i < mpgm_rank_x_positions.size():
		uc.position.x = mpgm_rank_x_positions[i]


func reset_user_containers(
	_total_score_by_network_id: Dictionary[int, int],
	_game_score_by_network_id: Dictionary[int, int]
):
	if user_container_array.size() < MAX_SCORE_SLOTS:
		_mpgm_extend_scoreboard()
	_mpgm_apply_layout(_mpgm_active_player_count(_total_score_by_network_id.size()))
	for i in range(user_container_array.size()):
		var user_container = user_container_array[i]
		if not is_instance_valid(user_container):
			continue
		user_container.set_user_container_as_empty()
		user_container.user_network_id = -2
		user_container.user_rank_value = -1
		_mpgm_place(user_container, i)
		user_container.container_active = false
		user_container.visible = false

	var player_by_score_array: Array = []
	for key in _total_score_by_network_id.keys():
		player_by_score_array.append({
			"network_id": key,
			"score": _total_score_by_network_id[key],
		})
	player_by_score_array.sort_custom(func(a, b):
		var sa: int = int(a["score"])
		var sb: int = int(b["score"])
		if sa != sb:
			return sa > sb
		return int(a["network_id"]) < int(b["network_id"])
	)

	for i in range(user_container_array.size()):
		var user_container = user_container_array[i]
		if not is_instance_valid(user_container):
			continue
		_mpgm_place(user_container, i)
		if i < player_by_score_array.size():
			var user_score: int = maxi(0, int(player_by_score_array[i]["score"]))
			var nid: int = int(player_by_score_array[i]["network_id"])
			var user_name: String = ""
			if is_instance_valid(intermission_manager):
				user_name = str(intermission_manager.get_user_name_from_network_id(nid))
			user_container.set_user_container_data(user_score, user_name)
			user_container.set_user_rank_label(i + 1)
			user_container.user_network_id = nid
			user_container.container_active = true
			user_container.visible = true
		else:
			user_container.set_user_container_as_empty()
			user_container.container_active = false
			user_container.visible = false
