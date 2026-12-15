extends "res://minigames/intermission_new/components/intermission_briefing_screen.gd"

## MPGM Override for intermission_briefing_screen.gd
## Pre-allocates up to 12 briefing/loading player slots and lays out active players (2-12P)
## cleanly above the Ready button without shrinking nickname labels or overlapping columns:
##   - 1-4P:   1 column, full vanilla size, spacious line spacing.
##   - 5-6P:   2 columns (3 rows/col), large readable scale.
##   - 7-8P:   2 columns (4 rows/col), balanced scale & spacing.
##   - 9-12P:  2 columns (5-6 rows/col), compact readable scale.

const MAX_BRIEFING_SLOTS := 12
const INVITE_H_RATIO := 0.78
const _ROW_VISUAL_HEIGHT := 15.2
const _MIN_BOTTOM_MARGIN := 4.0

var _mpgm_inv_fit_ok := false
var _mpgm_inv_k := 0.0
var _mpgm_inv_b := 0.0
var _mpgm_inv_act_scale := Vector2.ONE
var _mpgm_invite_h_done := false

var _mpgm_base_captured := false
var _mpgm_orig_x0 := 0.0
var _mpgm_orig_y0 := 0.0
var _mpgm_orig_step_y := 19.0
var _mpgm_orig_name_pos_x := 80.0
var _mpgm_orig_name_scale_x := 0.06703
var _mpgm_orig_name_size_x := 140.0
var _mpgm_orig_row_w := 202.0
var _mpgm_orig_inv_x0 := 0.0
var _mpgm_orig_act_x0 := 0.0
var _mpgm_layout_sig := ""
var _mpgm_expected_pos: Dictionary = {}
var _mpgm_layout_accum: float = 0.0


static func _get_target_capacity() -> int:
	return MAX_BRIEFING_SLOTS


func _mp8_extend_score_slots() -> void:
	pass


func _ready() -> void:
	super()
	_mpgm_extend_briefing_slots()
	_mpgm_apply_briefing_layout(true)


func _physics_process(_delta: float) -> void:
	super(_delta)
	if not active:
		return
	_mpgm_layout_accum += _delta
	if _mpgm_layout_accum >= 0.15:
		_mpgm_layout_accum = 0.0
		_mpgm_apply_briefing_layout(false)


func show_score_nodes():
	_mpgm_apply_briefing_layout(true)
	await super()
	if not is_instance_valid(self) or not is_inside_tree():
		return
	_mpgm_apply_briefing_layout(true)


func show_briefing_screen():
	super()
	_mpgm_apply_briefing_layout(true)
	var next_slot: int = _mpgm_resolve_next_slot_id()
	if _mpgm_is_custom_slot(next_slot):
		if multiplayer != null and multiplayer.has_multiplayer_peer() and multiplayer.is_server():
			zz_mpgm_preload_custom_minigame_rpc.rpc(next_slot)
		else:
			_mpgm_trigger_local_preload(next_slot)


func _mpgm_resolve_next_slot_id() -> int:
	if intermission_manager != null and "game" in intermission_manager:
		var g = intermission_manager.get("game")
		if g != null and "session_next_minigame_identifier" in g:
			var next_id: int = int(g.get("session_next_minigame_identifier"))
			if next_id >= 0:
				return next_id
	var globals_node = get_node_or_null("/root/Globals")
	if globals_node != null and "current_minigame_identifier" in globals_node:
		return int(globals_node.get("current_minigame_identifier"))
	return -1


func _mpgm_is_custom_slot(slot_id: int) -> bool:
	if slot_id < 0 or not Engine.has_meta("_mpm_custom_minigames"):
		return false
	var raw = Engine.get_meta("_mpm_custom_minigames")
	return raw is Dictionary and (raw as Dictionary).has(slot_id)


func _mpgm_trigger_local_preload(slot_id: int) -> void:
	if not _mpgm_is_custom_slot(slot_id):
		return
	if not Engine.has_meta(&"mpgm_multiplayer"):
		return
	var mp = Engine.get_meta(&"mpgm_multiplayer")
	if mp is Dictionary:
		var fn = (mp as Dictionary).get("request_custom_preload", null)
		if fn is Callable and (fn as Callable).is_valid():
			(fn as Callable).call(slot_id)


@rpc("authority", "call_local", "reliable")
func zz_mpgm_preload_custom_minigame_rpc(slot_id: int) -> void:
	_mpgm_trigger_local_preload(slot_id)


static func _mpgm_reresolve_children_2d(src: Node, dup: Node) -> void:
	for prop in ["label_rank", "label_score", "label_name", "ready_indicator", "speaker_ready", "opacity_visuals"]:
		var ref = src.get(prop)
		if ref is Node and is_instance_valid(ref):
			var rel: NodePath = src.get_path_to(ref as Node)
			if not rel.is_empty():
				var resolved := dup.get_node_or_null(rel)
				if resolved != null:
					dup.set(prop, resolved)


func _mpgm_extend_briefing_slots() -> void:
	var target: int = _get_target_capacity()
	var n: int = user_container_array.size()
	if n == 0:
		return

	var src = user_container_array[0]
	if not is_instance_valid(src):
		return
	var parent: Node = src.get_parent()
	if parent == null:
		return

	_mpgm_capture_base(src)

	for i in range(n, target):
		var dup = src.duplicate()
		dup.name = "MpgmBriefUser%d" % i
		parent.add_child(dup)
		_mpgm_reresolve_children_2d(src, dup)
		if "container_id" in dup:
			dup.set("container_id", i)
		user_container_array.append(dup)

	for uc in user_container_array:
		if is_instance_valid(uc):
			_mpgm_embolden_2d(uc)

	_mpgm_extend_invite_buttons(maxi(target, n))

	while score_container_nodes.size() < user_container_array.size():
		score_container_nodes.append(user_container_array[score_container_nodes.size()])

	var spk_n: int = speakers_show_player_card.size()
	if spk_n > 0:
		while speakers_show_player_card.size() < user_container_array.size():
			speakers_show_player_card.append(speakers_show_player_card[speakers_show_player_card.size() % spk_n])

	print("[MPGM] Briefing screen ready: %d -> %d slots" % [n, user_container_array.size()])


func _mpgm_capture_base(src: Node) -> void:
	if _mpgm_base_captured or not is_instance_valid(src):
		return
	_mpgm_orig_x0 = float(src.get("position").x) if src.get("position") is Vector2 else 0.0
	_mpgm_orig_y0 = float(src.get("position").y) if src.get("position") is Vector2 else 0.0
	if rank_y_positions.size() > 0:
		_mpgm_orig_y0 = float(rank_y_positions[0])
	if user_container_array.size() >= 2 and is_instance_valid(user_container_array[1]):
		var p1 = user_container_array[1].get("position")
		if p1 is Vector2:
			_mpgm_orig_step_y = maxf(absf((p1 as Vector2).y - _mpgm_orig_y0), 12.0)
	elif rank_y_positions.size() >= 2:
		_mpgm_orig_step_y = maxf(absf(float(rank_y_positions[1]) - _mpgm_orig_y0), 12.0)

	var max_w: float = 0.0
	if src is Control:
		max_w = maxf(max_w, (src as Control).size.x * maxf(absf((src as Control).scale.x), 0.001))
	for prop in ["label_rank", "label_score", "label_name"]:
		var lbl = src.get(prop)
		if lbl is Control and is_instance_valid(lbl):
			var c: Control = lbl as Control
			max_w = maxf(max_w, c.position.x + c.size.x * maxf(absf(c.scale.x), 0.001))
	var name_lbl = src.get("label_name")
	if name_lbl is Control and is_instance_valid(name_lbl):
		var nc: Control = name_lbl as Control
		_mpgm_orig_name_pos_x = float(nc.position.x)
		_mpgm_orig_name_scale_x = maxf(absf(nc.scale.x), 0.001)
		_mpgm_orig_name_size_x = maxf(float(nc.size.x), 48.0)
	_mpgm_orig_row_w = clampf(max_w, 150.0, 260.0) if max_w > 40.0 else 202.0

	var vis: Array[Button] = invite_buttons_visuals
	var act: Array[Button] = invite_buttons_interacts
	if not vis.is_empty() and is_instance_valid(vis[0]):
		_mpgm_orig_inv_x0 = vis[0].position.x
	if not act.is_empty() and is_instance_valid(act[0]):
		_mpgm_orig_act_x0 = act[0].position.x
	_mpgm_base_captured = true


func _mpgm_count_active_players() -> int:
	var pres_n: int = 0
	var ml = Engine.get_main_loop()
	if ml is SceneTree and (ml as SceneTree).root != null:
		var pm = (ml as SceneTree).root.get_node_or_null("PlayerManager")
		if pm != null and "player_presences" in pm:
			pres_n = (pm.player_presences as Dictionary).size()

	var score_n: int = 0
	if "active_total_score_by_network_id" in self:
		var ats = get("active_total_score_by_network_id")
		if ats is Dictionary:
			score_n = (ats as Dictionary).size()

	var uc_n: int = 0
	for uc in user_container_array:
		if not is_instance_valid(uc):
			continue
		var st = uc.get("state")
		if st != null and int(st) == 1:
			uc_n += 1

	var total: int = user_container_array.size()
	var active_n: int = maxi(pres_n, maxi(uc_n, score_n))
	if active_n <= 0:
		active_n = mini(4, total)
	if not GameManager.local_game and active_n < 4:
		active_n = mini(4, total)
	return clampi(active_n, 1, maxi(total, 1))


func _mpgm_ordered_containers(_n_layout: int) -> Array:
	var active_ordered: Array = []
	var idle_ordered: Array = []
	var seen: Dictionary = {}

	var collect := func(uc_node) -> void:
		if not is_instance_valid(uc_node):
			return
		var id: int = uc_node.get_instance_id()
		if seen.has(id):
			return
		seen[id] = true
		var st = uc_node.get("state")
		if st != null and int(st) == 1:
			active_ordered.append(uc_node)
		else:
			idle_ordered.append(uc_node)

	for uc in score_container_nodes:
		collect.call(uc)
	for uc in user_container_array:
		collect.call(uc)

	var combined: Array = []
	for uc in active_ordered:
		combined.append(uc)
	for uc in idle_ordered:
		combined.append(uc)
	return combined


func _mpgm_measure_bounds(parent: Node) -> Vector2:
	var avail_w: float = clampf(_mpgm_orig_row_w, 150.0, 260.0)
	var avail_h: float = 74.5
	var ready_ctrl: Control = null
	if "button_ready" in self and get("button_ready") is Control:
		ready_ctrl = get("button_ready") as Control
	elif "ready_button_parent" in self and get("ready_button_parent") is Control:
		ready_ctrl = get("ready_button_parent") as Control

	if ready_ctrl != null and is_instance_valid(ready_ctrl) and parent is CanvasItem:
		var p_item: CanvasItem = parent as CanvasItem
		var inv_parent: Transform2D = p_item.get_global_transform().affine_inverse()
		var xf: Transform2D = inv_parent * ready_ctrl.get_global_transform()
		var ready_left_x: float = xf.origin.x
		var ready_right_x: float = (xf * Vector2(ready_ctrl.size.x, 0.0)).x
		var inset_l: float = maxf(_mpgm_orig_x0 - ready_left_x, 0.0)
		var measured_w: float = (ready_right_x - _mpgm_orig_x0) - inset_l
		if measured_w > 80.0 and measured_w < 1920.0:
			avail_w = clampf(measured_w, 150.0, 260.0)
		var ready_top_y: float = xf.origin.y
		var measured_h: float = (ready_top_y - _mpgm_orig_y0) - _MIN_BOTTOM_MARGIN
		if measured_h > 44.0 and measured_h < 400.0:
			avail_h = clampf(measured_h, 64.0, 92.0)
	return Vector2(avail_w, avail_h)


func _mpgm_needs_drift_fix(ordered: Array, n_layout: int) -> bool:
	for i in range(ordered.size()):
		var uc = ordered[i]
		if not is_instance_valid(uc):
			continue
		if i < n_layout:
			var id: int = uc.get_instance_id()
			if not _mpgm_expected_pos.has(id):
				return true
			var exp_pos: Vector2 = _mpgm_expected_pos[id] as Vector2
			var cur_pos = uc.get("position")
			if cur_pos is Vector2 and (cur_pos as Vector2).distance_squared_to(exp_pos) > 0.04:
				return true
		else:
			var st = uc.get("state")
			var is_normal: bool = st != null and int(st) == 1
			if not is_normal and uc is CanvasItem and (uc as CanvasItem).visible:
				return true
	return false


func _mpgm_apply_briefing_layout(force: bool) -> void:
	if user_container_array.is_empty():
		return
	var src = user_container_array[0]
	if not is_instance_valid(src):
		return
	var parent: Node = src.get_parent()
	if parent == null:
		return
	_mpgm_capture_base(src)

	var n_layout: int = _mpgm_count_active_players()
	var ordered: Array = _mpgm_ordered_containers(n_layout)
	var bounds: Vector2 = _mpgm_measure_bounds(parent)
	var avail_w: float = bounds.x
	var avail_h: float = bounds.y

	var order_hash: int = 17
	for i in range(mini(n_layout, ordered.size())):
		if is_instance_valid(ordered[i]):
			order_hash = int(order_hash * 31 + ordered[i].get_instance_id())

	var sig: String = "%d|%d|%.1f|%.1f|%d" % [n_layout, ordered.size(), avail_w, avail_h, order_hash]
	if not force and sig == _mpgm_layout_sig and not _mpgm_needs_drift_fix(ordered, n_layout):
		return
	_mpgm_layout_sig = sig

	var cols: int = 1 if n_layout <= 4 else 2
	var left_rows: int = n_layout if cols == 1 else ceili(float(n_layout) / 2.0)
	var gap_w: float = 0.0 if cols == 1 else clampf(avail_w * 0.055, 8.0, 18.0)
	var col_w: float = avail_w if cols == 1 else (avail_w - gap_w) * 0.5
	var col_step_x: float = 0.0 if cols == 1 else (col_w + gap_w)

	var s: float = 1.0
	var step_y: float = _mpgm_orig_step_y
	if cols == 1:
		var single_step: float = _mpgm_orig_step_y
		if n_layout <= 2:
			single_step = 22.0
		elif n_layout == 3:
			single_step = 20.5
		var fit_single: float = (avail_h - _ROW_VISUAL_HEIGHT) / float(maxi(n_layout - 1, 1)) if n_layout > 1 else avail_h
		step_y = clampf(minf(single_step, fit_single), 14.0, 24.0)
	else:
		var target_s: float = 0.66
		var max_step: float = 21.0
		if left_rows == 4:
			target_s = 0.62
			max_step = 18.2
		elif left_rows == 5:
			target_s = 0.55
			max_step = 14.8
		elif left_rows == 6:
			target_s = 0.50
			max_step = 12.6
		elif left_rows == 7:
			target_s = 0.45
			max_step = 10.9
		elif left_rows >= 8:
			target_s = 0.41
			max_step = 9.55

		if _mpgm_orig_name_pos_x > 1.0:
			target_s = minf(target_s, (col_w * 0.54) / _mpgm_orig_name_pos_x)
		s = clampf(target_s, 0.34, 0.72)

		var fit_step: float = (avail_h - _ROW_VISUAL_HEIGHT * s) / float(maxi(left_rows - 1, 1)) if left_rows > 1 else avail_h
		step_y = clampf(minf(max_step, fit_step), 7.5, 22.0)

	var local_name_w: float = maxf((avail_w - 2.0) - _mpgm_orig_name_pos_x, 48.0)
	if cols == 2:
		local_name_w = maxf(((col_w - 3.0) / maxf(s, 0.25)) - _mpgm_orig_name_pos_x, 42.0)

	rank_y_positions.clear()
	_mpgm_expected_pos.clear()
	for i in range(ordered.size()):
		var uc = ordered[i]
		if not is_instance_valid(uc):
			rank_y_positions.append(_mpgm_orig_y0 + float(i) * step_y)
			continue
		_mpgm_embolden_2d(uc)

		var col: int = 0 if (cols == 1 or i < left_rows) else 1
		var row: int = i if col == 0 else (i - left_rows)
		var pos_x: float = _mpgm_orig_x0 + float(col) * col_step_x
		var pos_y: float = _mpgm_orig_y0 + float(row) * step_y
		var target_pos := Vector2(pos_x, pos_y)

		rank_y_positions.append(pos_y)
		_mpgm_expected_pos[uc.get_instance_id()] = target_pos
		uc.position = target_pos
		uc.scale = Vector2(s, s)

		var lbl_name = uc.get("label_name")
		if lbl_name is Label and is_instance_valid(lbl_name):
			var nl: Label = lbl_name as Label
			nl.autowrap_mode = TextServer.AUTOWRAP_OFF
			nl.clip_text = true
			nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			nl.custom_minimum_size.x = 0.0
			var nl_scale_x: float = maxf(absf(nl.scale.x), 0.001)
			nl.size.x = local_name_w / nl_scale_x

		if i >= n_layout:
			var st = uc.get("state")
			var is_normal: bool = st != null and int(st) == 1
			if not is_normal:
				uc.visible = false
				if uc.has_method("hide_invite_button"):
					uc.call("hide_invite_button")

	_mpgm_align_invite_buttons_grid(s, n_layout, left_rows, cols, col_step_x, step_y)


func _mpgm_embolden_2d(uc: Node) -> void:
	if not is_instance_valid(uc):
		return
	var lbl_name = uc.get("label_name")
	if lbl_name is Label and is_instance_valid(lbl_name):
		var nl: Label = lbl_name as Label
		nl.autowrap_mode = TextServer.AUTOWRAP_OFF
		nl.clip_text = true
		nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if uc.has_meta(&"mpgm_emboldened"):
		return
	uc.set_meta(&"mpgm_emboldened", true)
	for prop in ["label_rank", "label_score", "label_name"]:
		var lbl = uc.get(prop)
		if lbl is Label and is_instance_valid(lbl):
			var base: Font = (lbl as Label).get_theme_font("font")
			if base != null:
				var fv := FontVariation.new()
				fv.base_font = base
				fv.variation_embolden = 0.12
				(lbl as Label).add_theme_font_override("font", fv)


func _mpgm_fit_invite_mapping() -> void:
	var vis: Array[Button] = invite_buttons_visuals
	var act: Array[Button] = invite_buttons_interacts
	var n: int = mini(vis.size(), act.size())
	if n < 2:
		return
	var xs: Array[float] = []
	var ys: Array[float] = []
	for i in range(n):
		if is_instance_valid(vis[i]) and is_instance_valid(act[i]):
			xs.append(vis[i].position.y)
			ys.append(act[i].position.y)
	if xs.size() < 2:
		return
	var mx := 0.0
	var my := 0.0
	for i in range(xs.size()):
		mx += xs[i]
		my += ys[i]
	mx /= float(xs.size())
	my /= float(xs.size())
	var num := 0.0
	var den := 0.0
	for i in range(xs.size()):
		num += (xs[i] - mx) * (ys[i] - my)
		den += (xs[i] - mx) * (xs[i] - mx)
	if absf(den) < 0.0001:
		return
	_mpgm_inv_k = num / den
	_mpgm_inv_b = my - _mpgm_inv_k * mx
	_mpgm_inv_act_scale = act[0].scale if is_instance_valid(act[0]) else Vector2.ONE
	_mpgm_inv_fit_ok = true


func _mpgm_extend_invite_buttons(target: int) -> void:
	var vis: Array[Button] = invite_buttons_visuals
	var act: Array[Button] = invite_buttons_interacts
	if vis.is_empty() or not is_instance_valid(vis[0]):
		return
	_mpgm_fit_invite_mapping()
	var n0: int = vis.size()
	if n0 < target:
		var vis_parent: Node = vis[0].get_parent()
		if vis_parent == null:
			return
		var act_parent: Node = act[0].get_parent() if (not act.is_empty() and is_instance_valid(act[0])) else null
		for i in range(n0, target):
			var v: Button = vis[0].duplicate()
			v.name = "MpgmInviteButton%d" % i
			v.visible = false
			vis_parent.add_child(v)
			vis.append(v)
			if act_parent != null:
				var a: Button = act[0].duplicate()
				a.name = "MpgmInviteOverlayButton%d" % i
				a.visible = false
				act_parent.add_child(a)
				act.append(a)
				var bc: Node = a.get_node_or_null("ButtonClass")
				if bc != null:
					bc.set("custom_ui_target", v)
				if not GameManager.local_game and Engine.has_singleton("Steam"):
					a.pressed.connect(func():
						var steam = Engine.get_singleton("Steam")
						if steam != null and NetworkManager.active_backend != null and "lobby_id" in NetworkManager.active_backend:
							var lid: int = int(NetworkManager.active_backend.lobby_id)
							if lid > 0:
								steam.activateGameOverlayInviteDialog(lid)
					)
	for i in range(user_container_array.size()):
		var uc = user_container_array[i]
		if not is_instance_valid(uc):
			continue
		if i < vis.size() and is_instance_valid(vis[i]):
			uc.set("invite_visual_button", vis[i])
		if i < act.size() and is_instance_valid(act[i]):
			uc.set("invite_interact_button", act[i])
	if GameManager.local_game:
		for b in vis:
			if is_instance_valid(b):
				b.visible = false
		for b in act:
			if is_instance_valid(b):
				b.visible = false


func _mpgm_align_invite_buttons_grid(
		s: float,
		n_layout: int,
		left_rows: int,
		cols: int,
		col_step_x: float,
		step_y: float) -> void:
	var vis: Array[Button] = invite_buttons_visuals
	if vis.is_empty():
		return
	var act: Array[Button] = invite_buttons_interacts
	for i in range(vis.size()):
		var col: int = 0 if (cols == 1 or i < left_rows) else 1
		var row: int = i if col == 0 else (i - left_rows)
		var dx: float = float(col) * col_step_x
		var new_y: float = _mpgm_orig_y0 + float(row) * step_y + 3.5 * s
		var active_slot: bool = i < n_layout
		if is_instance_valid(vis[i]):
			if not _mpgm_invite_h_done:
				var span: float = vis[i].anchor_bottom - vis[i].anchor_top
				vis[i].anchor_bottom = vis[i].anchor_top + span * INVITE_H_RATIO
			vis[i].scale = Vector2(s, s)
			vis[i].position = Vector2(_mpgm_orig_inv_x0 + dx, new_y)
			if not active_slot or GameManager.local_game:
				vis[i].visible = false
		if _mpgm_inv_fit_ok and i < act.size() and is_instance_valid(act[i]):
			act[i].position = Vector2(_mpgm_orig_act_x0 + dx * _mpgm_inv_k, _mpgm_inv_k * new_y + _mpgm_inv_b)
			act[i].scale = _mpgm_inv_act_scale * s
			if not active_slot or GameManager.local_game:
				act[i].visible = false
	_mpgm_invite_h_done = true
