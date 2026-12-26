class_name HudController
extends CanvasLayer

## Clean 4K/HiDPI-ready dark-glass HUD with Chinese labels, enlarged cue-ball strike pad,
## power gauge, telemetry readout, quick controls, UI scale toggle, and toggleable help panel.

signal tip_changed(tip_x: float, tip_y: float)
signal tip_reset_requested()
signal elevation_changed(deg: float)
signal power_changed(speed_mps: float)
signal action_requested(action: String)


class StrikePad extends Control:
	signal tip_edited(tx: float, ty: float)

	var tip_x: float = 0.0
	var tip_y: float = 0.0
	var coach_guide_enabled: bool = false
	var coach_tip_x: float = 0.0
	var coach_tip_y: float = 0.0
	var ui_font: Font = null
	var _dragging: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(176, 176)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE
		tooltip_text = "拖动调整击球点 (按住E+鼠标 / I/J/K/L, C回中)"

	func set_tip(tx: float, ty: float) -> void:
		tip_x = tx
		tip_y = ty
		queue_redraw()

	func set_coach_guide(enabled: bool, ctx: float, cty: float) -> void:
		if coach_guide_enabled == enabled and is_equal_approx(coach_tip_x, ctx) and is_equal_approx(coach_tip_y, cty):
			return
		coach_guide_enabled = enabled
		coach_tip_x = ctx
		coach_tip_y = cty
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_dragging = mb.pressed
				if mb.pressed:
					_apply_pos(mb.position)
				accept_event()
		elif event is InputEventMouseMotion and _dragging:
			_apply_pos((event as InputEventMouseMotion).position)
			accept_event()

	func _apply_pos(local_pos: Vector2) -> void:
		var center := size * 0.5
		var rad := minf(size.x, size.y) * 0.36
		if rad <= 1.0:
			return
		var v := (local_pos - center) / rad
		var len_v := v.length()
		if len_v > 0.80:
			v = v * (0.80 / len_v)
		tip_x = v.x
		tip_y = -v.y  # Screen Y is down; topspin (+tip_y) is up.
		queue_redraw()
		tip_edited.emit(tip_x, tip_y)

	func _draw() -> void:
		var center := size * 0.5
		var rad := minf(size.x, size.y) * 0.36

		# Outer dark rim + ivory cue ball disc.
		draw_circle(center, rad + 4.5, Color(0.09, 0.13, 0.17, 0.96))
		draw_circle(center, rad, Color(0.955, 0.945, 0.895, 1.0))
		draw_arc(center, rad, 0.0, TAU, 64, Color(0.62, 0.66, 0.66, 0.92), 1.8, true)

		# Subtle grid crosshairs.
		draw_line(center + Vector2(-rad, 0), center + Vector2(rad, 0), Color(0.24, 0.30, 0.36, 0.32), 1.1)
		draw_line(center + Vector2(0, -rad), center + Vector2(0, rad), Color(0.24, 0.30, 0.36, 0.32), 1.1)

		# 80% miscue limit ring (crisp crimson).
		draw_arc(center, rad * 0.80, 0.0, TAU, 64, Color(0.88, 0.22, 0.22, 0.68), 1.8, true)

		# 40% natural roll sweet-spot ring (crisp cyan).
		draw_arc(center, rad * 0.40, 0.0, TAU, 48, Color(0.08, 0.62, 0.78, 0.80), 1.8, true)
		# Small dot at pure roll sweet spot (+0.40 topspin).
		draw_circle(center + Vector2(0.0, -rad * 0.40), 3.0, Color(0.08, 0.62, 0.78, 0.90))

		# Subtle directional markers outside the ball rim.
		if ui_font != null:
			var label_col := Color(0.76, 0.86, 0.92, 0.82)
			var fsize := 13
			var gap := rad + 16.0
			_draw_centered_char("高", center + Vector2(0.0, -gap), fsize, label_col)
			_draw_centered_char("低", center + Vector2(0.0, gap + 1.0), fsize, label_col)
			_draw_centered_char("左", center + Vector2(-gap - 1.0, 0.0), fsize, label_col)
			_draw_centered_char("右", center + Vector2(gap + 1.0, 0.0), fsize, label_col)

		# Hollow golden coach target ring (guided mode only).
		if coach_guide_enabled:
			var gpos := center + Vector2(coach_tip_x, -coach_tip_y) * rad
			draw_arc(gpos, 12.2, 0.0, TAU, 36, Color(1.0, 0.82, 0.16, 0.95), 2.8, true)
			draw_arc(gpos, 15.0, 0.0, TAU, 36, Color(1.0, 0.86, 0.30, 0.42), 1.4, true)

		# Current tip contact marker with crosshair ticks.
		var tip_pos := center + Vector2(tip_x, -tip_y) * rad
		draw_line(tip_pos + Vector2(-12.0, 0.0), tip_pos + Vector2(12.0, 0.0), Color(0.88, 0.12, 0.14, 0.75), 1.4)
		draw_line(tip_pos + Vector2(0.0, -12.0), tip_pos + Vector2(0.0, 12.0), Color(0.88, 0.12, 0.14, 0.75), 1.4)
		draw_circle(tip_pos, 8.6, Color(0.88, 0.12, 0.14, 0.96))
		draw_arc(tip_pos, 8.6, 0.0, TAU, 28, Color(1.0, 1.0, 1.0, 0.96), 1.8, true)
		draw_circle(tip_pos, 2.7, Color(1.0, 0.95, 0.90, 1.0))

	func _draw_centered_char(ch: String, pt: Vector2, fsize: int, col: Color) -> void:
		var sz := ui_font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		var ascent := ui_font.get_ascent(fsize)
		var descent := ui_font.get_descent(fsize)
		var draw_pos := Vector2(pt.x - sz.x * 0.5, pt.y + (ascent - descent) * 0.5)
		draw_string(ui_font, draw_pos, ch, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


var _root: Control = null
var _telemetry_label: Label = null
var _last_shot_label: Label = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_timer: float = 0.0
var _help_panel: PanelContainer = null
var _strike_pad: StrikePad = null
var _spin_readout: Label = null
var _elev_slider: HSlider = null
var _elev_label: Label = null
var _power_bar: ProgressBar = null
var _power_coach_tick: ColorRect = null
var _power_coach_hint: Label = null
var _power_slider: HSlider = null
var _power_label: Label = null
var _power_fill_style: StyleBoxFlat = null
var _ui_scale_btn: Button = null
var _cloth_theme_btn: Button = null
var _settings_btn: Button = null
var _fps_panel: PanelContainer = null
var _fps_label: Label = null
var _fps_visible: bool = false
var _fps_accum_t: float = 0.0
var _btn_ball_in_hand: Button = null
var _btn_undo: Button = null
var _btn_preset_sep: VSeparator = null
var _btn_presets: Array[Button] = []
var _btn_coach_demo: Button = null
var _btn_stage_select: Button = null
var _btn_main_menu: Button = null
var _task_panel: PanelContainer = null
var _task_title_lbl: Label = null
var _task_step_lbl: Label = null
var _task_obj_lbl: Label = null
var _task_tip_lbl: Label = null
var _task_guided_lbl: Label = null
var _updating_sliders: bool = false
var _ui_font: Font = null
var _show_task_card: bool = false
var _coach_guide_enabled: bool = false
var _coach_guide_speed: float = 0.0


func _ready() -> void:
	_ui_font = _create_cjk_font()
	_build_ui()


func set_hud_visible(vis: bool) -> void:
	if _root != null:
		_root.visible = vis


func apply_capabilities(caps: Dictionary) -> void:
	var allow_presets := bool(caps.get("allow_rack_presets", true))
	var allow_bih := bool(caps.get("allow_ball_in_hand", true))
	var allow_undo := bool(caps.get("allow_undo", true))
	var allow_coach := bool(caps.get("allow_coach_demo", false))
	var allow_stages := bool(caps.get("allow_stage_select", false))
	_show_task_card = bool(caps.get("show_task_card", false))

	if _btn_ball_in_hand != null:
		_btn_ball_in_hand.visible = allow_bih
	if _btn_undo != null:
		_btn_undo.visible = allow_undo
		_btn_undo.text = "重打(R)" if allow_stages else "撤销(R)"
	if _btn_preset_sep != null:
		_btn_preset_sep.visible = allow_presets or allow_coach or allow_stages
	for pb in _btn_presets:
		pb.visible = allow_presets
	if _btn_coach_demo != null:
		_btn_coach_demo.visible = allow_coach
	if _btn_stage_select != null:
		_btn_stage_select.visible = allow_stages
	if _btn_main_menu != null:
		_btn_main_menu.visible = true
	if _task_panel != null:
		_task_panel.visible = _show_task_card


func set_coach_guide(enabled: bool, tip_x: float = 0.0, tip_y: float = 0.0, speed_mps: float = 0.0) -> void:
	_coach_guide_enabled = enabled
	_coach_guide_speed = speed_mps
	if _strike_pad != null:
		_strike_pad.set_coach_guide(enabled, tip_x, tip_y)
	if _power_coach_hint != null:
		_power_coach_hint.visible = enabled
		if enabled:
			_power_coach_hint.text = "教练参考力度 %.1f m/s" % speed_mps
	if _power_coach_tick != null:
		_power_coach_tick.visible = enabled
		if enabled and _power_bar != null:
			var ratio := clampf((speed_mps - 0.5) / 10.0, 0.0, 1.0)
			_power_coach_tick.anchor_left = ratio
			_power_coach_tick.anchor_right = ratio
			_power_coach_tick.offset_left = -1.5
			_power_coach_tick.offset_right = 1.5


func update_task_card(info: Dictionary) -> void:
	if _task_panel == null:
		return
	var show_now := _show_task_card and not info.is_empty()
	_task_panel.visible = show_now
	if not show_now:
		return
	var stars := clampi(int(info.get("best_stars", 0)), 0, 3)
	var star_str := "★".repeat(stars) + "☆".repeat(3 - stars)
	if _task_title_lbl != null:
		_task_title_lbl.text = "%s · %s %s  %s" % [
			str(info.get("tier_label", "")),
			str(info.get("id", "")),
			str(info.get("title", "")),
			star_str,
		]
	var step_lbl := str(info.get("step_label", ""))
	if _task_step_lbl != null:
		_task_step_lbl.visible = not step_lbl.is_empty()
		_task_step_lbl.text = step_lbl
	if _task_obj_lbl != null:
		_task_obj_lbl.text = "目标：" + str(info.get("objective", ""))
	if _task_tip_lbl != null:
		_task_tip_lbl.text = "要点：" + str(info.get("coach_tip", ""))
	if _task_guided_lbl != null:
		_task_guided_lbl.visible = bool(info.get("guided_mode", false))


func _process(delta: float) -> void:
	if _banner_timer > 0.0:
		_banner_timer -= delta
		if _banner_timer <= 0.0 and _banner_panel != null:
			_banner_panel.visible = false
	if _fps_visible and _fps_label != null:
		_fps_accum_t += delta
		if _fps_accum_t >= 0.25:
			_fps_accum_t = 0.0
			_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()


func set_fps_visible(vis: bool) -> void:
	_fps_visible = vis
	if _fps_panel != null:
		_fps_panel.visible = vis
	if vis and _fps_label != null:
		_fps_label.text = "FPS: %d" % Engine.get_frames_per_second()
	if _task_panel != null:
		_task_panel.offset_top = 58 if vis else 20


func is_fps_visible() -> bool:
	return _fps_visible


func show_banner(text: String, accent: Color = Color(0.32, 0.85, 0.98), duration: float = 2.4) -> void:
	if _banner_panel == null or _banner_label == null:
		return
	_banner_label.text = text
	_banner_label.add_theme_color_override("font_color", accent)
	_banner_panel.visible = true
	_banner_timer = duration


func toggle_help() -> void:
	if _help_panel != null:
		_help_panel.visible = not _help_panel.visible


func is_help_visible() -> bool:
	return _help_panel != null and _help_panel.visible


func set_ui_scale_label(scale_factor: float) -> void:
	if _ui_scale_btn != null:
		_ui_scale_btn.text = "UI %d%%" % int(round(scale_factor * 100.0))


func set_cloth_theme_label(theme_name: String) -> void:
	if _cloth_theme_btn != null:
		_cloth_theme_btn.text = "台呢: 湖蓝" if theme_name == "blue" else "台呢: 翠绿"


func update_telemetry(info: Dictionary) -> void:
	if _telemetry_label == null:
		return
	var mode_str := str(info.get("mode", "自由练习"))
	var cam_str := str(info.get("camera", "瞄准视角 (1)"))
	var shot_cam_str := str(info.get("shot_camera", "智能跟拍"))
	var assist_str := str(info.get("assist", "简洁实战"))
	var speed_mult := float(info.get("playback_speed", 1.0))
	var cue_state := _translate_motion_state(str(info.get("cue_state", "stationary")))
	var shots := int(info.get("shot_count", 0))
	var potted: Array = info.get("potted_ids", [])
	var extra_mode := str(info.get("activity", ""))

	var lines: Array[String] = [
		"模式：%s" % mode_str,
		"视角：%s   镜头：%s" % [cam_str, shot_cam_str],
		"辅助：%s   倍速：%.2fx" % [assist_str, speed_mult],
		"母球：%s   击球：%d   进袋：%d/15" % [cue_state, shots, potted.size()],
	]
	if not extra_mode.is_empty():
		lines.append(extra_mode)
	_telemetry_label.text = "\n".join(lines)

	if _last_shot_label != null:
		var summary_text := str(info.get("last_shot_text", "等待击球 — 按住 Space 后拉松手出杆"))
		_last_shot_label.text = summary_text


func update_controls_state(
	tip_x: float,
	tip_y: float,
	elevation_deg: float,
	power_mps: float,
	charging: bool,
	power_state_label: String = "",
	min_elev: float = 0.0,
	blocker_type: String = "none",
	blocker_ball_id: int = -1
) -> void:
	if _strike_pad != null:
		_strike_pad.set_tip(tip_x, tip_y)
	if _spin_readout != null:
		_spin_readout.text = "塞 X:%+.2f   高低 Y:%+.2f" % [tip_x, tip_y]

	_updating_sliders = true
	if _elev_slider != null:
		_elev_slider.value = elevation_deg
	if _elev_label != null:
		var auto_lifted_rail := (blocker_type == "rail" and min_elev >= 5.5 and elevation_deg <= min_elev + 0.15)
		var auto_lifted_ball := (blocker_type == "ball" and min_elev > 3.05 and elevation_deg <= min_elev + 0.15)
		if auto_lifted_rail:
			_elev_label.text = "杆角：%.0f° (贴库抬杆)" % elevation_deg
			_elev_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.34))
		elif auto_lifted_ball:
			_elev_label.text = "杆角：%.0f° (过%d号抬杆)" % [elevation_deg, blocker_ball_id]
			_elev_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.34))
		else:
			_elev_label.text = "杆角：%.0f°" % elevation_deg
			_elev_label.add_theme_color_override("font_color", Color(0.86, 0.93, 0.97))
	if _power_slider != null:
		_power_slider.value = power_mps
	_updating_sliders = false

	var ratio := clampf((power_mps - 0.5) / 10.0, 0.0, 1.0)
	if _power_bar != null:
		_power_bar.value = ratio * 100.0
	if _power_fill_style != null:
		var col := Color(0.20, 0.85, 0.45).lerp(Color(0.98, 0.72, 0.14), clampf(ratio * 2.0, 0.0, 1.0))
		if ratio > 0.5:
			col = Color(0.98, 0.72, 0.14).lerp(Color(0.95, 0.24, 0.22), clampf((ratio - 0.5) * 2.0, 0.0, 1.0))
		_power_fill_style.bg_color = col
	if _power_label != null:
		var prefix := power_state_label
		if prefix.is_empty():
			prefix = "蓄力中 " if charging else "预设力度 "
		_power_label.text = "%s%.2f m/s" % [prefix, power_mps]


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "HudRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_top_left_telemetry()
	_build_top_right_fps_pill()
	_build_top_right_task_card()
	_build_top_center_banner()
	_build_bottom_left_help()
	_build_bottom_center_power()
	_build_bottom_right_strike_pad()


func _build_top_right_fps_pill() -> void:
	# Placed directly on the CanvasLayer so FPS remains visible across Main Menu & gameplay.
	_fps_panel = _make_glass_panel(Color(0.042, 0.070, 0.102, 0.82))
	_fps_panel.name = "FpsPill"
	_fps_panel.anchor_left = 1.0
	_fps_panel.anchor_right = 1.0
	_fps_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_fps_panel.offset_right = -20
	_fps_panel.offset_left = -126
	_fps_panel.offset_top = 16
	_fps_panel.offset_bottom = 48
	_fps_panel.visible = _fps_visible
	_fps_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_fps_panel)

	_fps_label = _make_label("FPS: 60", 14, Color(0.38, 0.96, 0.72))
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fps_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fps_panel.add_child(_fps_label)


func _build_top_right_task_card() -> void:
	_task_panel = _make_glass_panel(Color(0.048, 0.078, 0.112, 0.88))
	_task_panel.anchor_left = 1.0
	_task_panel.anchor_right = 1.0
	_task_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_task_panel.offset_right = -20
	_task_panel.offset_left = -356
	_task_panel.offset_top = 58 if _fps_visible else 20
	_task_panel.visible = false
	_root.add_child(_task_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_task_panel.add_child(vbox)

	_task_title_lbl = _make_label("", 15, Color(1.0, 0.88, 0.42))
	_task_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_task_title_lbl)

	_task_step_lbl = _make_label("", 13, Color(0.32, 0.96, 0.72))
	_task_step_lbl.visible = false
	vbox.add_child(_task_step_lbl)

	_task_obj_lbl = _make_label("", 13, Color(0.92, 0.96, 1.0))
	_task_obj_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_task_obj_lbl)

	_task_tip_lbl = _make_label("", 12, Color(0.76, 0.86, 0.94))
	_task_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_task_tip_lbl)

	_task_guided_lbl = _make_label("★ 教练引导中：击球盘金圈 & 力度金标为参考", 12, Color(1.0, 0.82, 0.24))
	_task_guided_lbl.visible = false
	vbox.add_child(_task_guided_lbl)


func _build_top_left_telemetry() -> void:
	var panel := _make_glass_panel()
	panel.position = Vector2(20, 20)
	panel.custom_minimum_size = Vector2(360, 0)
	_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := _make_label("中式八球物理模拟器", 18, Color(0.94, 0.97, 1.0))
	vbox.add_child(title)

	_telemetry_label = _make_label("", 14, Color(0.82, 0.89, 0.95))
	vbox.add_child(_telemetry_label)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	_last_shot_label = _make_label("等待击球 — 按住 Space 后拉松手出杆", 14, Color(0.98, 0.88, 0.58))
	_last_shot_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_last_shot_label.custom_minimum_size = Vector2(336, 0)
	vbox.add_child(_last_shot_label)


func _build_top_center_banner() -> void:
	_banner_panel = _make_glass_panel(Color(0.05, 0.08, 0.12, 0.90))
	_banner_panel.anchor_left = 0.5
	_banner_panel.anchor_right = 0.5
	_banner_panel.offset_left = -270
	_banner_panel.offset_right = 270
	_banner_panel.offset_top = 20
	_banner_panel.offset_bottom = 68
	_banner_panel.visible = false
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_banner_panel)

	_banner_label = _make_label("", 17, Color(0.32, 0.85, 0.98))
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_panel.add_child(_banner_label)


func _build_bottom_left_help() -> void:
	_help_panel = _make_glass_panel()
	_help_panel.anchor_top = 1.0
	_help_panel.anchor_bottom = 1.0
	_help_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_help_panel.offset_left = 20
	_help_panel.offset_right = 336
	_help_panel.offset_bottom = -20
	_help_panel.offset_top = -316
	_root.add_child(_help_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_help_panel.add_child(vbox)

	vbox.add_child(_make_label("操作说明  (H 隐藏/显示)", 14, Color(0.95, 0.97, 0.99)))
	var help_text := (
		"左键拖动(1) / A D : 瞄准 (+Shift微调)\n"
		+ "左键点拖(2/3) : 指哪打哪直瞄\n"
		+ "右键拖动 / 滚轮 : 自由视角/缩放\n"
		+ "Tab 瞄准↔俯视 | 1/2/3 视角 | V 镜头\n"
		+ "按住 Space 后拉松手出杆 (右键/Esc取消)\n"
		+ "W / S 调预设力度 | Enter 直接出杆\n"
		+ "按住 E+鼠标 / 盘 / IJKL : 调塞 (C回中)\n"
		+ "Q / Z 或滑块 : 杆角 (3°~65°, 贴库自动抬杆)\n"
		+ "R 重打 | T 回放 | [ ] 倍速\n"
		+ "G 辅助线 | B 自由摆球 | M 台呢颜色\n"
		+ "F1 开球阵 | F2 切球练 | F3 双球 | F10 设置"
	)
	vbox.add_child(_make_label(help_text, 13, Color(0.78, 0.86, 0.92)))


func _build_bottom_center_power() -> void:
	var panel := _make_glass_panel()
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_left = -374
	panel.offset_right = 374
	panel.offset_top = -156
	panel.offset_bottom = -20
	_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 12)
	vbox.add_child(top_row)

	_power_label = _make_label("预设力度 3.50 m/s", 14, Color(0.95, 0.97, 0.99))
	_power_label.custom_minimum_size = Vector2(182, 0)
	top_row.add_child(_power_label)

	_power_bar = ProgressBar.new()
	_power_bar.min_value = 0.0
	_power_bar.max_value = 100.0
	_power_bar.value = 30.0
	_power_bar.show_percentage = false
	_power_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_power_bar.custom_minimum_size = Vector2(180, 16)
	_power_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.14, 0.17, 0.21, 0.92)
	bg.set_corner_radius_all(5)
	_power_bar.add_theme_stylebox_override("background", bg)

	_power_fill_style = StyleBoxFlat.new()
	_power_fill_style.bg_color = Color(0.24, 0.85, 0.45)
	_power_fill_style.set_corner_radius_all(5)
	_power_bar.add_theme_stylebox_override("fill", _power_fill_style)
	_power_coach_tick = ColorRect.new()
	_power_coach_tick.color = Color(1.0, 0.84, 0.20, 0.98)
	_power_coach_tick.anchor_top = 0.0
	_power_coach_tick.anchor_bottom = 1.0
	_power_coach_tick.offset_top = -3
	_power_coach_tick.offset_bottom = 3
	_power_coach_tick.visible = false
	_power_coach_tick.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_power_bar.add_child(_power_coach_tick)
	top_row.add_child(_power_bar)

	_power_slider = HSlider.new()
	_power_slider.min_value = 0.5
	_power_slider.max_value = 10.5
	_power_slider.step = 0.1
	_power_slider.value = 3.5
	_power_slider.custom_minimum_size = Vector2(150, 20)
	_power_slider.mouse_filter = Control.MOUSE_FILTER_STOP
	_power_slider.focus_mode = Control.FOCUS_NONE
	_power_slider.value_changed.connect(func(v: float) -> void:
		if not _updating_sliders:
			power_changed.emit(v)
	)
	top_row.add_child(_power_slider)

	_power_coach_hint = _make_label("教练参考力度 0.0 m/s", 12, Color(1.0, 0.84, 0.26))
	_power_coach_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_power_coach_hint.visible = false
	vbox.add_child(_power_coach_hint)

	var btn_row1 := HBoxContainer.new()
	btn_row1.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row1.add_theme_constant_override("separation", 6)
	vbox.add_child(btn_row1)

	btn_row1.add_child(_make_action_button("出杆", "shoot"))
	btn_row1.add_child(_make_action_button("视角(Tab)", "toggle_camera"))
	btn_row1.add_child(_make_action_button("镜头(V)", "cycle_shot_cam"))
	_btn_undo = _make_action_button("重打(R)", "undo")
	btn_row1.add_child(_btn_undo)
	btn_row1.add_child(_make_action_button("回放(T)", "replay"))
	btn_row1.add_child(_make_action_button("减速[", "speed_down"))
	btn_row1.add_child(_make_action_button("加速]", "speed_up"))
	btn_row1.add_child(_make_action_button("辅助(G)", "assist"))

	var btn_row2 := HBoxContainer.new()
	btn_row2.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row2.add_theme_constant_override("separation", 6)
	vbox.add_child(btn_row2)

	_btn_ball_in_hand = _make_action_button("摆球(B)", "ball_in_hand")
	btn_row2.add_child(_btn_ball_in_hand)
	_cloth_theme_btn = _make_action_button("台呢: 翠绿", "toggle_cloth")
	btn_row2.add_child(_cloth_theme_btn)
	_ui_scale_btn = _make_action_button("UI 100%", "ui_scale")
	btn_row2.add_child(_ui_scale_btn)
	_settings_btn = _make_action_button("设置(F10)", "open_settings")
	btn_row2.add_child(_settings_btn)

	_btn_preset_sep = VSeparator.new()
	_btn_preset_sep.custom_minimum_size = Vector2(10, 0)
	btn_row2.add_child(_btn_preset_sep)

	_btn_presets.clear()
	var preset_actions := [
		["开球F1", "preset_8ball"],
		["切球F2", "preset_cuts"],
		["双球F3", "preset_two"],
	]
	for item in preset_actions:
		var pb := _make_action_button(item[0], item[1])
		_btn_presets.append(pb)
		btn_row2.add_child(pb)

	_btn_coach_demo = _make_action_button("教练示范(F5)", "coach_demo")
	_btn_coach_demo.visible = false
	btn_row2.add_child(_btn_coach_demo)

	_btn_stage_select = _make_action_button("课程目录", "stage_select")
	_btn_stage_select.visible = false
	btn_row2.add_child(_btn_stage_select)

	_btn_main_menu = _make_action_button("主菜单", "main_menu")
	btn_row2.add_child(_btn_main_menu)


func _build_bottom_right_strike_pad() -> void:
	var panel := _make_glass_panel()
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -20
	panel.offset_left = -290
	panel.offset_bottom = -20
	panel.offset_top = -352
	_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var hdr := _make_label("击球点盘 (青圈=40%)", 14, Color(0.86, 0.93, 0.97))
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(hdr)

	var pad_center := CenterContainer.new()
	vbox.add_child(pad_center)
	_strike_pad = StrikePad.new()
	_strike_pad.ui_font = _ui_font
	_strike_pad.tip_edited.connect(func(tx: float, ty: float) -> void:
		tip_changed.emit(tx, ty)
	)
	pad_center.add_child(_strike_pad)

	_spin_readout = _make_label("塞 X:+0.00   高低 Y:+0.00", 14, Color(0.92, 0.95, 0.98))
	_spin_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_spin_readout)

	var elev_row := HBoxContainer.new()
	elev_row.add_theme_constant_override("separation", 8)
	vbox.add_child(elev_row)

	_elev_label = _make_label("杆角：3°", 14, Color(0.86, 0.93, 0.97))
	_elev_label.custom_minimum_size = Vector2(150, 0)
	elev_row.add_child(_elev_label)

	_elev_slider = HSlider.new()
	_elev_slider.min_value = 3.0
	_elev_slider.max_value = 65.0
	_elev_slider.step = 1.0
	_elev_slider.value = 3.0
	_elev_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_elev_slider.mouse_filter = Control.MOUSE_FILTER_STOP
	_elev_slider.focus_mode = Control.FOCUS_NONE
	_elev_slider.value_changed.connect(func(v: float) -> void:
		if not _updating_sliders:
			elevation_changed.emit(v)
	)
	elev_row.add_child(_elev_slider)

	var center_btn := Button.new()
	center_btn.text = "回中 (C)"
	center_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	center_btn.focus_mode = Control.FOCUS_NONE
	if _ui_font != null:
		center_btn.add_theme_font_override("font", _ui_font)
	center_btn.add_theme_font_size_override("font_size", 13)
	center_btn.pressed.connect(func() -> void: tip_reset_requested.emit())
	vbox.add_child(center_btn)


func _make_action_button(label_text: String, act_id: String) -> Button:
	var btn := Button.new()
	btn.text = label_text
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.focus_mode = Control.FOCUS_NONE
	if _ui_font != null:
		btn.add_theme_font_override("font", _ui_font)
	btn.add_theme_font_size_override("font_size", 13)
	btn.pressed.connect(func() -> void: action_requested.emit(act_id))
	return btn


func _make_glass_panel(bg_col: Color = Color(0.055, 0.080, 0.110, 0.80)) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = bg_col
	style.border_color = Color(0.32, 0.56, 0.68, 0.45)
	style.set_border_width_all(1)
	style.set_corner_radius_all(9)
	style.set_content_margin_all(12)
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _translate_motion_state(state: String) -> String:
	match state:
		"stationary":
			return "静止"
		"spinning":
			return "自旋"
		"sliding":
			return "滑动"
		"rolling":
			return "纯滚"
		"pocketed":
			return "落袋"
		_:
			return state


func _create_cjk_font() -> Font:
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray([
		"Hiragino Sans GB",
		"Heiti SC",
		"STHeiti",
		"PingFang SC",
		"Noto Sans CJK SC",
		"Microsoft YaHei",
		"Helvetica Neue",
	])
	return sys
