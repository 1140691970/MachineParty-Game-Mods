extends RefCounted

## Minimalist Centripetal Vault HUD for Bonus Standoff v2 (暗槍分紅):
## - Top-right kept 100% clear for team-party's HUD
## - Opening YOU corner bracket marker tracking the local player at 6 o'clock
## - Large bold outlined 3-2-1-GO! countdown
## - Top-center compact Round pill + bold showdown banner (NO side text panel!)
## - Bottom-center 3-button RPS action strip highlighting current selection & lock
## - Standalone-only end-of-match summary overlay


class YouMarkerOverlay extends Control:
	var top_left: Vector2 = Vector2.ZERO
	var bound_size: Vector2 = Vector2.ZERO
	var marker_font: Font = null
	var marker_text: String = "YOU"
	var shake_offset: Vector2 = Vector2.ZERO
	var active: bool = false

	func _draw() -> void:
		if not active or bound_size.x <= 1.0 or bound_size.y <= 1.0:
			return
		var font_to_use: Font = marker_font if marker_font != null else ThemeDB.fallback_font
		var viewport_rect := get_viewport_rect()
		var bounds_center := top_left + bound_size * 0.5
		var viewport_center := viewport_rect.size * 0.5
		var dir := Vector2(1.0 if bounds_center.x < viewport_center.x else -1.0, 1.0 if bounds_center.y < viewport_center.y else -1.0)
		var start_point := Vector2(
			top_left.x + maxf(bound_size.x * dir.x, 0.0),
			top_left.y + maxf(bound_size.y * dir.y, 0.0)
		) - dir
		var text_size := font_to_use.get_string_size(marker_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24)
		var text_point := start_point + dir * 30.0 + Vector2(minf(dir.x, 0.0) * text_size.x, 0.0)
		var line_pts := PackedVector2Array([
			start_point,
			start_point + dir * 30.0,
			start_point + dir * 30.0 + Vector2(dir.x * text_size.x, 0.0),
		])
		var corner := 16.0
		var shadow := Vector2(2.0, 2.0)
		for pass_idx in range(2):
			var off := (shadow if pass_idx == 0 else Vector2.ZERO) + shake_offset
			var col := Color.BLACK if pass_idx == 0 else Color.WHITE
			var p0 := top_left + off
			var p1 := top_left + Vector2(bound_size.x, 0.0) + off
			var p2 := top_left + bound_size + off
			var p3 := top_left + Vector2(0.0, bound_size.y) + off
			draw_line(p0, p0 + Vector2.RIGHT * corner, col, 2.0)
			draw_line(p0, p0 + Vector2.DOWN * corner, col, 2.0)
			draw_line(p1, p1 + Vector2.LEFT * corner, col, 2.0)
			draw_line(p1, p1 + Vector2.DOWN * corner, col, 2.0)
			draw_line(p2, p2 + Vector2.UP * corner, col, 2.0)
			draw_line(p2, p2 + Vector2.LEFT * corner, col, 2.0)
			draw_line(p3, p3 + Vector2.UP * corner, col, 2.0)
			draw_line(p3, p3 + Vector2.RIGHT * corner, col, 2.0)
			var s_pts := PackedVector2Array([line_pts[0] + off, line_pts[1] + off, line_pts[2] + off])
			draw_polyline(s_pts, col, 2.0, false)
			draw_string(font_to_use, text_point + Vector2(0.0, -4.0) + off, marker_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 24, col)


var _layer: CanvasLayer = null
var _ui_font: Font = null
var _num_font: Font = null

var _you_marker: YouMarkerOverlay = null
var _countdown_label: Label = null
var _round_label: Label = null
var _banner_label: Label = null

var _strip_container: Control = null
var _choose_timer_box: PanelContainer = null
var _choose_timer_label: Label = null
var _choose_bar_track: ColorRect = null
var _choose_bar_fill: ColorRect = null
var _grab_chip: PanelContainer = null
var _grab_label: Label = null
var _shoot_chip: PanelContainer = null
var _shoot_label: Label = null
var _duck_chip: PanelContainer = null
var _duck_label: Label = null
var _lock_label: Label = null

var _summary_panel: PanelContainer = null
var _summary_title: Label = null
var _summary_body: Label = null

var _cached_round_txt: String = ""
var _cached_phase: int = -99
var _cached_action: int = -99
var _cached_target: String = "__init__"
var _cached_ammo: int = -99
var _cached_locked: bool = false
var _cached_alive: bool = true
var _hover_chip: int = -1
var _cached_countdown_fsize: int = -1
var _cached_countdown_col: Color = Color(-1.0, 0.0, 0.0, 0.0)
var _cached_timer_border: Color = Color(-1.0, 0.0, 0.0, 0.0)
var _cached_timer_fill: Color = Color(-1.0, 0.0, 0.0, 0.0)
var _cached_timer_txt_col: Color = Color(-1.0, 0.0, 0.0, 0.0)


static func _loc(en: String, cn: String, tw: String) -> String:
	var low: String = TranslationServer.get_locale().to_lower()
	if low == "zht" or low.contains("tw") or low.contains("hk") or low.contains("hant") or low.contains("mo"):
		return tw
	if low.begins_with("zh") or low == "zhs":
		return cn
	return en


static func _make_cjk_font() -> Dictionary:
	var raw_font: Font = null
	if ResourceLoader.exists("res://fonts/Terminal F4.ttf"):
		raw_font = ResourceLoader.load("res://fonts/Terminal F4.ttf") as Font
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray([
		"PingFang TC", "PingFang SC", "Microsoft JhengHei", "Microsoft YaHei",
		"Noto Sans CJK TC", "Noto Sans CJK SC", "Heiti TC", "Helvetica Neue", "Arial",
	])
	var ui_font: Font = sys
	if raw_font != null:
		var fv := FontVariation.new()
		fv.base_font = raw_font
		fv.fallbacks = [sys]
		ui_font = fv
	return {
		"ui": ui_font,
		"num": raw_font if raw_font != null else ui_font,
	}


static func _make_chip_panel(bg: Color, border: Color, pad_h: float, pad_v: float) -> PanelContainer:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(0)
	sb.content_margin_left = pad_h
	sb.content_margin_right = pad_h
	sb.content_margin_top = pad_v
	sb.content_margin_bottom = pad_v
	panel.add_theme_stylebox_override("panel", sb)
	return panel


func _set_chip_style(panel: PanelContainer, bg: Color, border: Color) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	var sb := panel.get_theme_stylebox("panel") as StyleBoxFlat
	if sb != null:
		sb.bg_color = bg
		sb.border_color = border


func _apply_outlined(lbl: Label, size: int, col: Color, outline: int, use_num: bool = false) -> void:
	lbl.add_theme_font_size_override("font_size", size)
	lbl.add_theme_color_override("font_color", col)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.add_theme_constant_override("outline_size", outline)
	var f: Font = _num_font if (use_num and _num_font != null) else _ui_font
	if f != null:
		lbl.add_theme_font_override("font", f)


func setup(parent: Node) -> void:
	if parent == null:
		return
	if _layer != null and is_instance_valid(_layer):
		return

	var fonts: Dictionary = _make_cjk_font()
	_ui_font = fonts["ui"] as Font
	_num_font = fonts["num"] as Font

	_layer = CanvasLayer.new()
	_layer.name = "BonusStandoffHud"
	_layer.layer = 10
	parent.add_child(_layer)

	var root_ctrl := Control.new()
	root_ctrl.name = "HudRoot"
	root_ctrl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(root_ctrl)

	# 1. Opening YOU corner bracket
	_you_marker = YouMarkerOverlay.new()
	_you_marker.name = "YouMarkerOverlay"
	_you_marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_you_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_you_marker.marker_font = _ui_font
	_you_marker.marker_text = _loc("YOU", "你", "你")
	_you_marker.visible = false
	root_ctrl.add_child(_you_marker)

	# 2. Large centered 3-2-1-GO! countdown
	_countdown_label = Label.new()
	_countdown_label.name = "CountdownLabel"
	_countdown_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_countdown_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_countdown_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_outlined(_countdown_label, 76, Color(1.0, 0.90, 0.56), 14, true)
	_countdown_label.visible = false
	root_ctrl.add_child(_countdown_label)

	# 3. Top-left minimal Round & Timer badge (keeps top-right clear for team-party HUD)
	_round_label = Label.new()
	_round_label.name = "RoundTimerLabel"
	_round_label.anchor_left = 0.0
	_round_label.anchor_top = 0.0
	_round_label.offset_left = 18.0
	_round_label.offset_top = 12.0
	_round_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_outlined(_round_label, 20, Color(1.0, 0.88, 0.42), 6)
	_round_label.text = ""
	root_ctrl.add_child(_round_label)

	# 4. Centered upper banner on dedicated row below RoundTimerLabel (zero overlap across EN/CN/TW at 1280x720)
	_banner_label = Label.new()
	_banner_label.name = "StandoffBannerLabel"
	_banner_label.anchor_left = 0.14
	_banner_label.anchor_right = 0.86
	_banner_label.anchor_top = 0.115
	_banner_label.anchor_bottom = 0.178
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_outlined(_banner_label, 24, Color(1.0, 0.84, 0.28), 7)
	_banner_label.visible = false
	root_ctrl.add_child(_banner_label)

	# 5. Centered Choose Countdown Bar above Bottom Action Strip
	var timer_center := CenterContainer.new()
	timer_center.name = "ChooseTimerCenter"
	timer_center.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	timer_center.offset_top = -114.0
	timer_center.offset_bottom = -68.0
	timer_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.add_child(timer_center)

	_choose_timer_box = _make_chip_panel(Color(0.05, 0.055, 0.065, 0.92), Color(0.92, 0.72, 0.24, 0.92), 14.0, 5.0)
	_choose_timer_box.name = "ChooseTimerPanel"
	_choose_timer_box.custom_minimum_size = Vector2(440.0, 0.0)
	_choose_timer_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choose_timer_box.visible = false
	timer_center.add_child(_choose_timer_box)

	var timer_vbox := VBoxContainer.new()
	timer_vbox.add_theme_constant_override("separation", 4)
	timer_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choose_timer_box.add_child(timer_vbox)

	_choose_timer_label = Label.new()
	_choose_timer_label.name = "ChooseTimerLabel"
	_choose_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_choose_timer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_outlined(_choose_timer_label, 16, Color(1.0, 0.90, 0.44), 4)
	timer_vbox.add_child(_choose_timer_label)

	_choose_bar_track = ColorRect.new()
	_choose_bar_track.name = "ChooseBarTrack"
	_choose_bar_track.custom_minimum_size = Vector2(408.0, 8.0)
	_choose_bar_track.color = Color(0.03, 0.035, 0.04, 0.96)
	_choose_bar_track.mouse_filter = Control.MOUSE_FILTER_IGNORE
	timer_vbox.add_child(_choose_bar_track)

	_choose_bar_fill = ColorRect.new()
	_choose_bar_fill.name = "ChooseBarFill"
	_choose_bar_fill.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_choose_bar_fill.color = Color(0.98, 0.78, 0.24, 1.0)
	_choose_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_choose_bar_track.add_child(_choose_bar_fill)

	# 6. Bottom-center 3-Button RPS Action Strip
	var bottom_center := CenterContainer.new()
	bottom_center.name = "BottomActionStripCenter"
	bottom_center.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	bottom_center.offset_top = -62.0
	bottom_center.offset_bottom = -12.0
	bottom_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root_ctrl.add_child(bottom_center)
	_strip_container = bottom_center

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 12)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_center.add_child(hbox)

	_grab_chip = _make_chip_panel(Color(0.07, 0.07, 0.06, 0.92), Color(0.82, 0.64, 0.22, 0.92), 14.0, 7.0)
	_grab_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_grab_chip)
	_grab_label = Label.new()
	_grab_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_outlined(_grab_label, 18, Color(1.0, 0.88, 0.44), 4)
	_grab_chip.add_child(_grab_label)

	_shoot_chip = _make_chip_panel(Color(0.08, 0.05, 0.05, 0.92), Color(0.88, 0.28, 0.22, 0.92), 14.0, 7.0)
	_shoot_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_shoot_chip)
	_shoot_label = Label.new()
	_shoot_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_outlined(_shoot_label, 18, Color(1.0, 0.48, 0.40), 4)
	_shoot_chip.add_child(_shoot_label)

	_duck_chip = _make_chip_panel(Color(0.05, 0.08, 0.06, 0.92), Color(0.28, 0.78, 0.46, 0.92), 14.0, 7.0)
	_duck_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(_duck_chip)
	_duck_label = Label.new()
	_duck_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_outlined(_duck_label, 18, Color(0.46, 0.96, 0.62), 4)
	_duck_chip.add_child(_duck_label)

	_lock_label = Label.new()
	_lock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_outlined(_lock_label, 18, Color(0.56, 0.98, 0.60), 4)
	_lock_label.text = ""
	hbox.add_child(_lock_label)

	# 6. Standalone end-of-match summary overlay
	_summary_panel = _make_chip_panel(Color(0.04, 0.045, 0.055, 0.96), Color(0.90, 0.72, 0.24, 0.95), 24.0, 18.0)
	_summary_panel.name = "StandaloneSummaryPanel"
	_summary_panel.anchor_left = 0.5
	_summary_panel.anchor_right = 0.5
	_summary_panel.anchor_top = 0.5
	_summary_panel.anchor_bottom = 0.5
	_summary_panel.offset_left = -270.0
	_summary_panel.offset_right = 270.0
	_summary_panel.offset_top = -170.0
	_summary_panel.offset_bottom = 170.0
	_summary_panel.visible = false
	root_ctrl.add_child(_summary_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_summary_panel.add_child(vbox)

	_summary_title = Label.new()
	_summary_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_apply_outlined(_summary_title, 28, Color(1.0, 0.84, 0.28), 5)
	vbox.add_child(_summary_title)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(490.0, 220.0)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vbox.add_child(scroll)

	_summary_body = Label.new()
	_summary_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_summary_body.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_apply_outlined(_summary_body, 19, Color(0.88, 0.92, 0.96), 4)
	scroll.add_child(_summary_body)


func set_you_marker(camera: Camera3D, world_pos: Vector3, visible: bool) -> void:
	if _you_marker == null or not is_instance_valid(_you_marker):
		return
	if not visible or camera == null or not is_instance_valid(camera):
		if _you_marker.active or _you_marker.visible:
			_you_marker.active = false
			_you_marker.visible = false
		return

	var center := world_pos + Vector3(0.0, 0.94, 0.0)
	var half := Vector3(0.42, 0.72, 0.42)
	var min_pt := Vector2(INF, INF)
	var max_pt := Vector2(-INF, -INF)
	var vp_h: float = _you_marker.get_viewport_rect().size.y
	if vp_h <= 10.0:
		vp_h = 720.0
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var wp := center + Vector3(sx * half.x, sy * half.y, sz * half.z)
				if camera.is_position_behind(wp):
					_you_marker.active = false
					_you_marker.visible = false
					return
				var sp := camera.unproject_position(wp)
				min_pt.x = minf(min_pt.x, sp.x)
				min_pt.y = minf(min_pt.y, sp.y)
				max_pt.x = maxf(max_pt.x, sp.x)
				max_pt.y = maxf(max_pt.y, sp.y)
	max_pt.y = minf(max_pt.y, vp_h - 82.0)

	_you_marker.top_left = min_pt
	_you_marker.bound_size = max_pt - min_pt
	var tick_idx: int = int(Time.get_ticks_msec() / 66) % 4
	var jitters: Array[Vector2] = [Vector2(0.5, 0.5), Vector2(-0.5, -0.5), Vector2(-0.5, 0.5), Vector2(0.5, -0.5)]
	_you_marker.shake_offset = jitters[tick_idx]
	_you_marker.active = true
	_you_marker.visible = true
	_you_marker.queue_redraw()


func set_countdown(text: String, visible: bool, urgent: bool = false) -> void:
	if _countdown_label == null or not is_instance_valid(_countdown_label):
		return
	if not visible or text.is_empty():
		if _countdown_label.visible:
			_countdown_label.visible = false
		return
	if _countdown_label.text != text:
		_countdown_label.text = text
	var fsize: int = 76 if text.length() <= 3 else 52
	if _cached_countdown_fsize != fsize:
		_cached_countdown_fsize = fsize
		_countdown_label.add_theme_font_size_override("font_size", fsize)
	var is_go: bool = text.to_upper().contains("GO") or text.contains("开始") or text.contains("開始")
	var col: Color = Color(1.0, 0.30, 0.22) if urgent else (Color(1.0, 0.80, 0.24) if is_go else Color(1.0, 0.94, 0.72))
	if not _cached_countdown_col.is_equal_approx(col):
		_cached_countdown_col = col
		_countdown_label.add_theme_color_override("font_color", col)
	if not _countdown_label.visible:
		_countdown_label.visible = true


func set_choose_timer(
	visible: bool,
	time_left: float,
	total_duration: float,
	locked_in: bool,
	locked_count: int,
	total_alive: int,
	is_spectating: bool = false
) -> void:
	if _choose_timer_box == null or not is_instance_valid(_choose_timer_box):
		return
	if _choose_timer_box.visible != visible:
		_choose_timer_box.visible = visible
	if not visible:
		return
	var clamped_left: float = maxf(0.0, time_left)
	var frac: float = clampf(clamped_left / maxf(0.1, total_duration), 0.0, 1.0)
	if _choose_bar_fill != null and is_instance_valid(_choose_bar_fill):
		_choose_bar_fill.anchor_right = frac
	var fill_col := Color(0.98, 0.78, 0.24, 1.0)
	var border_col := Color(0.90, 0.70, 0.22, 0.92)
	var txt_col := Color(1.0, 0.90, 0.44)
	var msg: String = ""
	if locked_in:
		fill_col = Color(0.32, 0.94, 0.54, 1.0)
		border_col = Color(0.32, 0.90, 0.52, 0.95)
		txt_col = Color(0.56, 0.98, 0.64)
		msg = _loc(
			"✓ LOCKED · WAITING (%d/%d) · %.1fs",
			"✓ 已锁定 · 等待对手 (%d/%d) · %.1fs",
			"✓ 已鎖定 · 等待對手 (%d/%d) · %.1fs"
		) % [locked_count, maxi(1, total_alive), clamped_left]
	elif is_spectating:
		fill_col = Color(0.58, 0.66, 0.74, 1.0)
		border_col = Color(0.52, 0.60, 0.68, 0.85)
		txt_col = Color(0.84, 0.88, 0.94)
		msg = _loc(
			"WAITING (%d/%d) · %.1fs",
			"等待亮牌 (%d/%d) · %.1fs",
			"等待亮牌 (%d/%d) · %.1fs"
		) % [locked_count, maxi(1, total_alive), clamped_left]
	elif clamped_left <= 1.5:
		fill_col = Color(1.0, 0.26, 0.20, 1.0)
		border_col = Color(1.0, 0.28, 0.22, 1.0)
		txt_col = Color(1.0, 0.42, 0.34)
		msg = _loc("HURRY! PICK NOW · %.1fs", "最后决定! · %.1fs", "最後決定! · %.1fs") % [clamped_left]
	elif clamped_left <= 2.5:
		fill_col = Color(1.0, 0.58, 0.18, 1.0)
		border_col = Color(1.0, 0.58, 0.20, 0.95)
		txt_col = Color(1.0, 0.72, 0.28)
		msg = _loc("HURRY! · %.1fs", "时间不多! · %.1fs", "時間不多! · %.1fs") % [clamped_left]
	else:
		msg = _loc("PICK YOUR MOVE · %.1fs", "暗选倒数 · %.1fs", "暗選倒數 · %.1fs") % [clamped_left]

	if _choose_bar_fill != null and is_instance_valid(_choose_bar_fill) and not _cached_timer_fill.is_equal_approx(fill_col):
		_cached_timer_fill = fill_col
		_choose_bar_fill.color = fill_col
	if not _cached_timer_border.is_equal_approx(border_col):
		_cached_timer_border = border_col
		_set_chip_style(_choose_timer_box, Color(0.05, 0.055, 0.065, 0.92), border_col)
	if _choose_timer_label != null and is_instance_valid(_choose_timer_label):
		if _choose_timer_label.text != msg:
			_choose_timer_label.text = msg
		if not _cached_timer_txt_col.is_equal_approx(txt_col):
			_cached_timer_txt_col = txt_col
			_choose_timer_label.add_theme_color_override("font_color", txt_col)


func set_round_header(round_idx: int, total_rounds: int, phase_mode: int, time_left: float, my_gold: int, round_pot: int = 0) -> void:
	if _round_label == null or not is_instance_valid(_round_label):
		return
	var ph_txt: String = _loc("READY", "准备", "準備")
	if phase_mode == 1:
		ph_txt = _loc("CHOOSE", "暗选", "暗選")
	elif phase_mode == 2:
		ph_txt = _loc("SHOWDOWN!", "亮牌!", "亮牌!")
	elif phase_mode == 3:
		ph_txt = _loc("DONE", "结束", "結束")
	var sec_str: String = " · %.1fs" % maxf(0.0, time_left) if phase_mode == 1 else ""
	var pot_str: String = _loc("POT $%d" % round_pot, "奖池 $%d" % round_pot, "獎池 $%d" % round_pot)
	var full: String = "R%d/%d  ·  %s%s   ·   %s   ·   %s $%d" % [round_idx + 1, total_rounds, ph_txt, sec_str, pot_str, _loc("YOU", "你", "你"), my_gold]
	if _cached_round_txt != full:
		_cached_round_txt = full
		_round_label.text = full


func set_banner(text: String, color: Color, visible: bool) -> void:
	if _banner_label == null or not is_instance_valid(_banner_label):
		return
	if not visible or text.is_empty():
		_banner_label.visible = false
		return
	if _banner_label.text != text:
		_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", color)
	_banner_label.visible = true


func set_action_strip(phase_mode: int, alive: bool, action: int, target_name: String, ammo: int, locked_in: bool) -> void:
	if _strip_container == null or not is_instance_valid(_strip_container):
		return
	if (
		_cached_phase == phase_mode
		and _cached_alive == alive
		and _cached_action == action
		and _cached_target == target_name
		and _cached_ammo == ammo
		and _cached_locked == locked_in
	):
		return
	_cached_phase = phase_mode
	_cached_alive = alive
	_cached_action = action
	_cached_target = target_name
	_cached_ammo = ammo
	_cached_locked = locked_in

	_strip_container.visible = alive
	if not alive:
		return

	var pips: String = ""
	for _i in range(maxi(0, ammo)):
		pips += "●"
	if pips.is_empty():
		pips = "○"

	var grab_txt: String = _loc("CLICK GOLD: GRAB", "点击金条: 抢钱", "點擊金條: 搶錢")
	var shoot_txt: String = (_loc("CLICK RIVAL: SHOOT %s %s", "点击对手: 打 %s %s", "點擊對手: 打 %s %s") % [target_name, pips]) if ammo > 0 else _loc("NO AMMO (○)", "无子弹 (○)", "無子彈 (○)")
	var duck_txt: String = _loc("CLICK SELF / RMB: DUCK", "点自己 / 右键: 缩头", "點自己 / 右鍵: 縮頭")

	if _grab_label != null:
		_grab_label.text = grab_txt
	if _shoot_label != null:
		_shoot_label.text = shoot_txt
		_shoot_label.add_theme_color_override("font_color", Color(1.0, 0.48, 0.40) if ammo > 0 else Color(0.55, 0.55, 0.58))
	if _duck_label != null:
		_duck_label.text = duck_txt

	_refresh_chip_styles()

	if _lock_label != null:
		if phase_mode == 1 and locked_in:
			_lock_label.text = _loc("✓ LOCKED", "✓ 已锁定", "✓ 已鎖定")
			_lock_label.visible = true
		else:
			_lock_label.text = ""
			_lock_label.visible = false


func _refresh_chip_styles() -> void:
	var active_choose: bool = (_cached_phase == 1)
	var sel_grab: bool = (_cached_action == 0) and (_cached_locked or not active_choose)
	var sel_shoot: bool = (_cached_action == 1)
	var sel_duck: bool = (_cached_action == 2) and (_cached_locked or not active_choose)
	var hov_grab: bool = active_choose and _hover_chip == 0
	var hov_shoot: bool = active_choose and _hover_chip == 1
	var hov_duck: bool = active_choose and _hover_chip == 2

	_set_chip_style(
		_grab_chip,
		Color(0.32, 0.24, 0.06, 0.96) if sel_grab else (Color(0.18, 0.15, 0.06, 0.92) if hov_grab else Color(0.08, 0.08, 0.07, 0.86)),
		Color(1.0, 0.84, 0.24, 1.0) if (sel_grab or hov_grab) else Color(0.55, 0.44, 0.18, 0.80)
	)
	_set_chip_style(
		_shoot_chip,
		Color(0.36, 0.09, 0.09, 0.96) if (sel_shoot and _cached_ammo > 0) else (Color(0.20, 0.07, 0.07, 0.92) if (hov_shoot and _cached_ammo > 0) else Color(0.08, 0.08, 0.08, 0.86)),
		Color(1.0, 0.30, 0.24, 1.0) if _cached_ammo > 0 else Color(0.35, 0.35, 0.38, 0.70)
	)
	_set_chip_style(
		_duck_chip,
		Color(0.07, 0.28, 0.14, 0.96) if sel_duck else (Color(0.06, 0.16, 0.10, 0.92) if hov_duck else Color(0.07, 0.09, 0.08, 0.86)),
		Color(0.34, 0.96, 0.54, 1.0) if (sel_duck or hov_duck) else Color(0.22, 0.52, 0.34, 0.80)
	)


func set_hover_chip(chip_idx: int) -> void:
	if _hover_chip == chip_idx:
		return
	_hover_chip = chip_idx
	_refresh_chip_styles()


func hit_test_chip(screen_pos: Vector2) -> int:
	if _strip_container == null or not is_instance_valid(_strip_container) or not _strip_container.visible:
		return -1
	if _grab_chip != null and is_instance_valid(_grab_chip) and _grab_chip.get_global_rect().has_point(screen_pos):
		return 0
	if _shoot_chip != null and is_instance_valid(_shoot_chip) and _shoot_chip.get_global_rect().has_point(screen_pos):
		return 1
	if _duck_chip != null and is_instance_valid(_duck_chip) and _duck_chip.get_global_rect().has_point(screen_pos):
		return 2
	return -1


func show_summary(title: String, rows: Array, visible: bool) -> void:
	if _summary_panel == null or not is_instance_valid(_summary_panel):
		return
	if not visible:
		_summary_panel.visible = false
		return
	if _summary_title != null and is_instance_valid(_summary_title):
		_summary_title.text = title
	if _summary_body != null and is_instance_valid(_summary_body):
		var lines: Array[String] = []
		for idx in range(rows.size()):
			var item = rows[idx]
			if item is Dictionary:
				var d: Dictionary = item as Dictionary
				var rnk: int = int(d.get("rank", idx + 1))
				var nick: String = str(d.get("nickname", "P%d" % rnk))
				var ttag: String = str(d.get("team_tag", ""))
				var gold_val: int = int(d.get("gold", 0))
				var ammo_cnt: int = int(d.get("ammo", 0))
				var you_tag: String = _loc(" (YOU)", " (你)", " (你)") if bool(d.get("is_local", false)) else ""
				var prefix: String = ("%s " % ttag) if not ttag.is_empty() else ""
				lines.append("#%d  %s%s%s  —  $%d  [%d●]" % [rnk, prefix, nick, you_tag, gold_val, ammo_cnt])
			else:
				lines.append(str(item))
		_summary_body.text = "\n".join(lines)
	_summary_panel.visible = true
