class_name HudController
extends CanvasLayer

## Clean 4K/HiDPI-ready dark-glass HUD with Chinese labels, enlarged cue-ball strike pad,
## power gauge, telemetry readout, quick controls, UI scale toggle, and toggleable help panel.

signal tip_changed(tip_x: float, tip_y: float)
signal tip_reset_requested()
signal elevation_changed(deg: float)
signal power_changed(speed_mps: float)
signal action_requested(action: String)
signal peek_crouch_changed(active: bool)


class StrikePad extends Control:
	signal tip_edited(tx: float, ty: float)

	const MAX_MISCUE_DRAG_OFFSET := 0.94

	var tip_x: float = 0.0
	var tip_y: float = 0.0
	var max_tip_offset: float = 0.80
	var miscue_enabled: bool = false
	var coach_guide_enabled: bool = false
	var coach_tip_x: float = 0.0
	var coach_tip_y: float = 0.0
	var ui_font: Font = null
	var ignore_emulated_mouse: bool = false
	var _dragging: bool = false
	var _touch_index: int = -1

	func _init() -> void:
		custom_minimum_size = Vector2(176, 176)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE
		tooltip_text = "拖动调整击球点 (按住E+鼠标 / I/J/K/L, C回中)"

	func get_active_touch_index() -> int:
		return _touch_index

	func begin_touch(index: int, local_pos: Vector2) -> void:
		if _touch_index == -1:
			_touch_index = index
			_dragging = true
			_apply_pos(local_pos)

	func move_touch(index: int, local_pos: Vector2) -> void:
		if index == _touch_index and _dragging:
			_apply_pos(local_pos)

	func end_touch(index: int) -> void:
		if index == _touch_index:
			_touch_index = -1
			_dragging = false

	func cancel_touch() -> void:
		_touch_index = -1
		_dragging = false

	func set_tip_limits(max_offset: float, allow_miscue: bool) -> void:
		max_tip_offset = clampf(max_offset, 0.50, 0.90)
		miscue_enabled = allow_miscue
		if not miscue_enabled:
			var len_cur := Vector2(tip_x, tip_y).length()
			if len_cur > max_tip_offset and len_cur > 1e-6:
				var s := max_tip_offset / len_cur
				tip_x *= s
				tip_y *= s
		queue_redraw()

	func is_tip_over_limit() -> bool:
		return miscue_enabled and Vector2(tip_x, tip_y).length() > max_tip_offset + 0.001

	func set_tip(tx: float, ty: float) -> void:
		if is_equal_approx(tip_x, tx) and is_equal_approx(tip_y, ty):
			return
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
			if (ignore_emulated_mouse and mb.device == InputEvent.DEVICE_ID_EMULATION) or _touch_index != -1:
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_dragging = mb.pressed
				if mb.pressed:
					_apply_pos(mb.position)
				accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if (ignore_emulated_mouse and mm.device == InputEvent.DEVICE_ID_EMULATION) or _touch_index != -1:
				accept_event()
				return
			if _dragging:
				_apply_pos(mm.position)
				accept_event()

	func _apply_pos(local_pos: Vector2) -> void:
		var center := size * 0.5
		var rad := minf(size.x, size.y) * 0.36
		if rad <= 1.0:
			return
		var v := (local_pos - center) / rad
		var len_v := v.length()
		var clamp_lim := MAX_MISCUE_DRAG_OFFSET if miscue_enabled else max_tip_offset
		if len_v > clamp_lim:
			v = v * (clamp_lim / len_v)
		tip_x = v.x
		tip_y = -v.y  # Screen Y is down; topspin (+tip_y) is up.
		queue_redraw()
		tip_edited.emit(tip_x, tip_y)

	func _draw() -> void:
		var center := size * 0.5
		var rad := minf(size.x, size.y) * 0.36
		var over_lim := is_tip_over_limit()
		var is_mob := MobileUiTheme.is_mobile_ui_active()

		# Outer dark rim + ivory cue ball disc.
		if is_mob:
			draw_circle(center + Vector2(3.0, 4.0), rad + 3.5, Color(0.0, 0.0, 0.0, 0.62))
		draw_circle(center, rad + 4.5, Color(0.05, 0.06, 0.09, 0.98) if is_mob else Color(0.09, 0.13, 0.17, 0.96))
		draw_circle(center, rad, Color(0.955, 0.945, 0.895, 1.0))
		if is_mob:
			# 3D spherical shading + upper-left resin highlight on mobile.
			draw_arc(center + Vector2(2.5, 2.5), rad * 0.82, 0.14 * PI, 0.92 * PI, 32, Color(0.16, 0.20, 0.28, 0.22), rad * 0.26, true)
			draw_circle(center + Vector2(-rad * 0.34, -rad * 0.36), rad * 0.26, Color(1.0, 1.0, 1.0, 0.62))
			draw_circle(center + Vector2(-rad * 0.42, -rad * 0.44), rad * 0.10, Color(1.0, 1.0, 1.0, 0.90))
		draw_arc(center, rad, 0.0, TAU, 64, Color(0.62, 0.66, 0.66, 0.92), 1.8, true)

		# Subtle grid crosshairs.
		draw_line(center + Vector2(-rad, 0), center + Vector2(rad, 0), Color(0.24, 0.30, 0.36, 0.32), 1.1)
		draw_line(center + Vector2(0, -rad), center + Vector2(0, rad), Color(0.24, 0.30, 0.36, 0.32), 1.1)

		if miscue_enabled:
			# Coral-amber danger ring band between tip grip limit and hard drag boundary (0.94R).
			var r_inner := rad * max_tip_offset
			var r_outer := rad * MAX_MISCUE_DRAG_OFFSET
			var r_mid := (r_inner + r_outer) * 0.5
			var band_col := Color(0.98, 0.32, 0.24, 0.34 if over_lim else 0.18)
			draw_arc(center, r_mid, 0.0, TAU, 64, band_col, maxf(1.5, r_outer - r_inner), true)
			# Outer drag boundary ring (subtle).
			draw_arc(center, r_outer, 0.0, TAU, 64, Color(0.96, 0.42, 0.30, 0.46), 1.1, true)
			# Dashed warning limit ring at current tip grip_limit.
			var warn_col := Color(1.0, 0.28, 0.22, 0.98) if over_lim else Color(0.98, 0.58, 0.20, 0.92)
			var dash_count := 24
			var dash_step := TAU / float(dash_count)
			for di in range(dash_count):
				var a0 := float(di) * dash_step
				var a1 := a0 + dash_step * 0.56
				draw_arc(center, r_inner, a0, a1, 4, warn_col, 2.4 if over_lim else 2.0, true)
		else:
			# Standard tip grip limit ring (crisp crimson).
			draw_arc(center, rad * max_tip_offset, 0.0, TAU, 64, Color(0.88, 0.22, 0.22, 0.68), 1.8, true)

		# 40% natural roll sweet-spot ring (crisp cyan).
		var sweet_col := MobileUiTheme.CYBER_CYAN if is_mob else Color(0.08, 0.62, 0.78, 0.80)
		draw_arc(center, rad * 0.40, 0.0, TAU, 48, Color(sweet_col.r, sweet_col.g, sweet_col.b, 0.84), 1.9, true)
		# Small dot at pure roll sweet spot (+0.40 topspin).
		draw_circle(center + Vector2(0.0, -rad * 0.40), 3.0, Color(sweet_col.r, sweet_col.g, sweet_col.b, 0.95))

		# Subtle directional markers outside the ball rim.
		if ui_font != null:
			var label_col := MobileUiTheme.TEXT_SECONDARY if is_mob else Color(0.76, 0.86, 0.92, 0.82)
			var fsize := 13
			var gap := rad + 16.0
			_draw_centered_char("高", center + Vector2(0.0, -gap), fsize, label_col)
			_draw_centered_char("低", center + Vector2(0.0, gap + 1.0), fsize, label_col)
			_draw_centered_char("左", center + Vector2(-gap - 1.0, 0.0), fsize, label_col)
			_draw_centered_char("右", center + Vector2(gap + 1.0, 0.0), fsize, label_col)

		# Hollow golden / lime coach target ring (guided mode only).
		if coach_guide_enabled:
			var gpos := center + Vector2(coach_tip_x, -coach_tip_y) * rad
			var coach_c := MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.82, 0.16, 0.95)
			draw_arc(gpos, 12.2, 0.0, TAU, 36, coach_c, 2.8, true)
			draw_arc(gpos, 15.0, 0.0, TAU, 36, Color(coach_c.r, coach_c.g, coach_c.b, 0.42), 1.4, true)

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


class MatchBallsRow extends Control:
	var ball_ids: Array[int] = []
	var ui_font: Font = null
	var align_right: bool = false
	var is_active_side: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(162, 22)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_balls(ids: Array, active: bool) -> void:
		var next_ids: Array[int] = []
		for v in ids:
			next_ids.append(int(v))
		if next_ids == ball_ids and is_active_side == active:
			return
		ball_ids = next_ids
		is_active_side = active
		queue_redraw()

	func _draw() -> void:
		var mid_y := size.y * 0.5
		if MobileUiTheme.is_mobile_ui_active():
			_draw_mobile_balls(mid_y)
			return
		if ball_ids.is_empty():
			if ui_font != null:
				var dash_x := size.x - 10.0 if align_right else 4.0
				draw_string(ui_font, Vector2(dash_x, mid_y + 4.5), "—", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.56, 0.66, 0.74, 0.72))
			return

		# Black-8 final ball stage: prominent glowing 8-ball badge.
		if ball_ids.size() == 1 and ball_ids[0] == 8:
			var label_txt := "黑八"
			var cx := (size.x - 11.0) if align_right else 11.0
			var rim := Color(1.0, 0.84, 0.30, 0.98) if is_active_side else Color(0.76, 0.80, 0.86, 0.82)
			draw_circle(Vector2(cx, mid_y), 9.8, rim)
			draw_circle(Vector2(cx, mid_y), 8.2, Color(0.08, 0.08, 0.10, 1.0))
			draw_circle(Vector2(cx, mid_y), 4.6, Color(0.96, 0.95, 0.92, 1.0))
			if ui_font != null:
				var nsz := ui_font.get_string_size("8", HORIZONTAL_ALIGNMENT_LEFT, -1, 9)
				var nasc := ui_font.get_ascent(9)
				var ndesc := ui_font.get_descent(9)
				draw_string(ui_font, Vector2(cx - nsz.x * 0.5, mid_y + (nasc - ndesc) * 0.5), "8", HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(0.08, 0.08, 0.10))
				var tsz := ui_font.get_string_size(label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
				var tx := (cx - 14.0 - tsz.x) if align_right else (cx + 14.0)
				draw_string(ui_font, Vector2(tx, mid_y + (ui_font.get_ascent(12) - ui_font.get_descent(12)) * 0.5), label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1.0, 0.88, 0.42))
			return

		var count := ball_ids.size()
		var compact := count > 7
		var radius := 4.4 if compact else 8.2
		var step := 10.4 if compact else 20.5
		var total_w := float(count - 1) * step + radius * 2.0
		var start_x := (size.x - total_w + radius) if align_right else radius

		for i in range(count):
			var bid := ball_ids[i]
			var cx := start_x + float(i) * step
			var center := Vector2(cx, mid_y)
			var bcol := ShotCalloutClassifier.get_ball_color(bid)
			var striped := ShotCalloutClassifier.is_striped_ball(bid)

			if striped:
				draw_circle(center, radius, Color(0.95, 0.94, 0.90, 1.0))
				var band_h := radius * 1.1
				draw_rect(Rect2(cx - radius * 0.92, mid_y - band_h * 0.5, radius * 1.84, band_h), bcol, true)
			else:
				draw_circle(center, radius, bcol)

			var rim_col := Color(0.94, 0.84, 0.42, 0.88) if bid == 8 else Color(0.08, 0.10, 0.14, 0.72)
			draw_arc(center, radius, 0.0, TAU, 20, rim_col, 1.2 if bid == 8 else 1.0, true)
			if not compact:
				draw_circle(center + Vector2(-radius * 0.30, -radius * 0.32), 1.7, Color(1.0, 1.0, 1.0, 0.48))
				if ui_font != null:
					var id_str := str(bid)
					var fsz := 9
					var ssz := ui_font.get_string_size(id_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz)
					var asc := ui_font.get_ascent(fsz)
					var desc := ui_font.get_descent(fsz)
					var num_col := Color(0.08, 0.10, 0.14) if (bid == 1 or bid == 9) else Color(0.98, 0.98, 1.0)
					if striped:
						draw_circle(center, 4.4, Color(0.96, 0.95, 0.92, 0.95))
						num_col = Color(0.10, 0.12, 0.16)
					draw_string(ui_font, Vector2(cx - ssz.x * 0.5, mid_y + (asc - desc) * 0.5), id_str, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, num_col)


	func _draw_mobile_balls(mid_y: float) -> void:
		var bf := MobileUiTheme.get_bold_font()
		var df := MobileUiTheme.get_display_italic_font()
		if ball_ids.is_empty():
			if bf != null:
				var dash_x := size.x - 10.0 if align_right else 4.0
				draw_string(bf, Vector2(dash_x, mid_y + 4.5), "—", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MobileUiTheme.TEXT_MUTED)
			return

		# Black-8 final ball stage: prominent glowing 3D 8-ball + bold italic badge.
		if ball_ids.size() == 1 and ball_ids[0] == 8:
			var label_txt := "决胜黑八"
			var cx := (size.x - 12.0) if align_right else 12.0
			var rim := (MobileUiTheme.STREET_ORANGE if align_right else MobileUiTheme.NEON_LIME) if is_active_side else MobileUiTheme.BORDER_STRONG
			draw_circle(Vector2(cx, mid_y), 11.2, Color(rim.r, rim.g, rim.b, 0.34))
			draw_arc(Vector2(cx, mid_y), 10.6, 0.0, TAU, 24, rim, 1.8, true)
			MobileUiTheme.make_billiard_ball_draw(self, Vector2(cx, mid_y), 9.0, 8, false)
			if df != null:
				var tsz := df.get_string_size(label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
				var tx := (cx - 16.0 - tsz.x) if align_right else (cx + 16.0)
				draw_string(df, Vector2(tx, mid_y + (df.get_ascent(12) - df.get_descent(12)) * 0.5), label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, rim)
			return

		var count := ball_ids.size()
		# Open table (>10 balls, e.g. unassigned 14-15 balls): crisp 2-ball sample + readable badge (zero tiny 4.4px dots!).
		if count > 10:
			var sample_r := 6.8
			var open_txt := "自由选色 · 剩%d球" % count
			var tsz := bf.get_string_size(open_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11) if bf != null else Vector2(88.0, 12.0)
			if align_right:
				var bx1 := size.x - sample_r - 2.0
				var bx2 := bx1 - 16.0
				MobileUiTheme.make_billiard_ball_draw(self, Vector2(bx1, mid_y), sample_r, 9, false)
				MobileUiTheme.make_billiard_ball_draw(self, Vector2(bx2, mid_y), sample_r, 1, false)
				if bf != null:
					draw_string(bf, Vector2(bx2 - sample_r - 8.0 - tsz.x, mid_y + (bf.get_ascent(11) - bf.get_descent(11)) * 0.5), open_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, MobileUiTheme.TEXT_SECONDARY)
			else:
				var bx1 := sample_r + 2.0
				var bx2 := bx1 + 16.0
				MobileUiTheme.make_billiard_ball_draw(self, Vector2(bx1, mid_y), sample_r, 1, false)
				MobileUiTheme.make_billiard_ball_draw(self, Vector2(bx2, mid_y), sample_r, 9, false)
				if bf != null:
					draw_string(bf, Vector2(bx2 + sample_r + 8.0, mid_y + (bf.get_ascent(11) - bf.get_descent(11)) * 0.5), open_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, MobileUiTheme.TEXT_SECONDARY)
			return

		# Assigned group (1..7 balls) or Ghost rack (2..10 balls): crisp 3D glossy mini billiard balls!
		var radius := 7.4 if count <= 7 else 6.4
		var step := 18.4 if count <= 7 else 15.2
		var max_step := (size.x - radius * 2.0 - 4.0) / maxf(1.0, float(count - 1))
		if count > 1:
			step = minf(step, max_step)
		var total_w := float(count - 1) * step + radius * 2.0
		var start_x := (size.x - total_w + radius - 2.0) if align_right else (radius + 2.0)
		for i in range(count):
			var bid := ball_ids[i]
			var cx := start_x + float(i) * step
			MobileUiTheme.make_billiard_ball_draw(self, Vector2(cx, mid_y), radius, bid, false)


var _root: Control = null
var _top_left_panel: PanelContainer = null
var _bottom_center_panel: PanelContainer = null
var _bottom_right_panel: PanelContainer = null
var _mobile_compact: bool = false
var _desktop_help_visible: bool = true
var _telemetry_label: Label = null
var _last_shot_label: Label = null
var _banner_panel: PanelContainer = null
var _banner_label: Label = null
var _banner_timer: float = 0.0
var _help_panel: PanelContainer = null
var _strike_pad: StrikePad = null
var _spin_readout: Label = null
var _miscue_warn_lbl: Label = null
var _realistic_badge_lbl: Label = null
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
var _equipment_btn: Button = null
var _settings_btn: Button = null
var _fps_panel: PanelContainer = null
var _fps_label: Label = null
var _fps_visible: bool = false
var _fps_accum_t: float = 0.0
var _btn_camera: Button = null
var _btn_peek_crouch: Button = null
var _btn_assist: Button = null
var _btn_ball_in_hand: Button = null
var _btn_undo: Button = null
var _btn_replay: Button = null
var _btn_preset_sep: VSeparator = null
var _btn_presets: Array[Button] = []
var _btn_coach_demo: Button = null
var _btn_glossary: Button = null
var _btn_stage_select: Button = null
var _btn_main_menu: Button = null
var _task_panel: PanelContainer = null
var _task_title_lbl: Label = null
var _task_step_lbl: Label = null
var _task_obj_lbl: Label = null
var _task_tip_lbl: Label = null
var _task_guided_lbl: Label = null
var _match_hud_panel: PanelContainer = null
var _match_player_box: PanelContainer = null
var _match_player_style: StyleBoxFlat = null
var _match_player_title_lbl: Label = null
var _match_player_balls: MatchBallsRow = null
var _match_diff_lbl: Label = null
var _match_series_lbl: Label = null
var _match_status_lbl: Label = null
var _match_ai_box: PanelContainer = null
var _match_ai_style: StyleBoxFlat = null
var _match_ai_title_lbl: Label = null
var _match_ai_balls: MatchBallsRow = null
var _match_ghost_info_lbl: Label = null
var _match_hud_visible: bool = false

var _best_shot_banner_panel: PanelContainer = null
var _best_shot_banner_lbl: Label = null
var _best_shot_banner_active: bool = false

# Peek crouch indicator, post-shot causal error diagnosis card, quick pill, and sandbox bar.
var _peek_crouch_active: bool = false
var _peek_crouch_btn_held: bool = false
var _post_shot_pill: PanelContainer = null
var _post_pill_review_btn: Button = null
var _post_pill_retry_btn: Button = null
var _analysis_panel: PanelContainer = null
var _analysis_headline_lbl: Label = null
var _analysis_lines_box: VBoxContainer = null
var _analysis_tip_lbl: Label = null
var _analysis_retry_btn: Button = null
var _post_record: Dictionary = {}
var _post_review_active: bool = false
var _post_can_retry: bool = false

var _sandbox_panel: PanelContainer = null
var _sandbox_title_lbl: Label = null
var _sandbox_lab_btn: Button = null
var _sandbox_active: bool = false
var _sandbox_hits: int = 0
var _sandbox_mastered: bool = false
var _sandbox_lab_on: bool = false

var _aim_stub_hint_panel: PanelContainer = null
var _aim_stub_hint_lbl: Label = null
var _aim_stub_hint_text: String = ""

var _updating_sliders: bool = false
var _ui_font: Font = null
var _show_task_card: bool = false
var _coach_guide_enabled: bool = false
var _coach_guide_speed: float = 0.0
var _last_telemetry_text: String = ""
var _last_shot_summary_cached: String = ""
var _last_spin_readout: String = ""
var _last_elev_text: String = ""
var _last_elev_lifted: int = -1
var _last_elev_slider_val: float = -1.0
var _last_power_text: String = ""
var _last_power_mps_ui: float = -1.0


func _ready() -> void:
	_ui_font = _create_cjk_font()
	_build_ui()


func set_hud_visible(vis: bool) -> void:
	if _root != null:
		_root.visible = vis
	if not vis and _peek_crouch_btn_held:
		_peek_crouch_btn_held = false
		peek_crouch_changed.emit(false)


func set_mobile_compact(enabled: bool) -> void:
	if _mobile_compact == enabled:
		return
	if enabled and _help_panel != null:
		_desktop_help_visible = _help_panel.visible
	_mobile_compact = enabled

	if _top_left_panel != null:
		_top_left_panel.visible = not enabled
	if _bottom_center_panel != null:
		_bottom_center_panel.visible = not enabled
	if _bottom_right_panel != null:
		_bottom_right_panel.visible = not enabled
	if _help_panel != null:
		_help_panel.visible = false if enabled else _desktop_help_visible

	if _task_panel != null:
		if enabled:
			_task_panel.anchor_left = 0.5
			_task_panel.anchor_right = 0.5
			_task_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
			_task_panel.offset_left = -230
			_task_panel.offset_right = 230
			_task_panel.offset_top = 68
		else:
			_task_panel.anchor_left = 1.0
			_task_panel.anchor_right = 1.0
			_task_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			_task_panel.offset_right = -20
			_task_panel.offset_left = -356
			_task_panel.offset_top = 58 if _fps_visible else 20

	if _banner_panel != null:
		_update_banner_and_sandbox_offsets()
	_layout_analysis_panel()
	_refresh_post_shot_ui()
	_refresh_sandbox_ui()

	if _fps_panel != null:
		if enabled:
			_fps_panel.offset_top = 72
			_fps_panel.offset_bottom = 104
		else:
			_fps_panel.offset_top = 16
			_fps_panel.offset_bottom = 48

	if not enabled:
		_last_telemetry_text = ""
		_last_shot_summary_cached = ""
		_last_spin_readout = ""
		_last_elev_text = ""
		_last_elev_lifted = -1
		_last_elev_slider_val = -1.0
		_last_power_text = ""
		_last_power_mps_ui = -1.0


func is_mobile_compact() -> bool:
	return _mobile_compact


func apply_capabilities(caps: Dictionary) -> void:
	var allow_presets := bool(caps.get("allow_rack_presets", true))
	var allow_bih := bool(caps.get("allow_ball_in_hand", true))
	var allow_undo := bool(caps.get("allow_undo", true))
	var allow_replay := bool(caps.get("allow_replay", true))
	var allow_coach := bool(caps.get("allow_coach_demo", false))
	var allow_stages := bool(caps.get("allow_stage_select", false))
	var allow_assist := bool(caps.get("allow_aim_assist_cycle", true))
	var allow_top_down := bool(caps.get("allow_top_down", true))
	_show_task_card = bool(caps.get("show_task_card", false))

	if _btn_camera != null:
		_btn_camera.disabled = not allow_top_down
		_btn_camera.text = "视角(Tab)" if allow_top_down else "俯视(禁用)"
	if _btn_assist != null:
		_btn_assist.disabled = not allow_assist
		_btn_assist.text = "辅助(G)" if allow_assist else "辅助(锁定)"
	if _btn_ball_in_hand != null:
		_btn_ball_in_hand.visible = allow_bih
	if _btn_undo != null:
		_btn_undo.visible = allow_undo
		_btn_undo.text = "重打(R)" if allow_stages else "撤销(R)"
	if _btn_replay != null:
		_btn_replay.visible = allow_replay
	if _btn_preset_sep != null:
		_btn_preset_sep.visible = allow_presets or allow_coach or allow_stages
	for pb in _btn_presets:
		pb.visible = allow_presets
	if _btn_coach_demo != null:
		_btn_coach_demo.visible = allow_coach
	if _btn_glossary != null:
		_btn_glossary.visible = allow_stages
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
	var is_mob := MobileUiTheme.is_mobile_ui_active()
	var stars := clampi(int(info.get("best_stars", 0)), 0, 3)
	if _task_title_lbl != null:
		if is_mob:
			_task_title_lbl.text = "%s · %s %s (%d/3星)" % [
				str(info.get("tier_label", "")),
				str(info.get("id", "")),
				str(info.get("title", "")),
				stars,
			]
		else:
			var star_str := "★".repeat(stars) + "☆".repeat(3 - stars)
			_task_title_lbl.text = "%s · %s %s  %s" % [
				str(info.get("tier_label", "")),
				str(info.get("id", "")),
				str(info.get("title", "")),
				star_str,
			]
	var step_lbl := str(info.get("step_label", ""))
	if _task_step_lbl != null:
		_task_step_lbl.visible = not step_lbl.is_empty()
		_task_step_lbl.text = MobileUiTheme.sanitize_mobile_text(step_lbl) if is_mob else step_lbl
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
	if _task_panel != null and not _mobile_compact:
		_task_panel.offset_top = 58 if vis else 20


func is_fps_visible() -> bool:
	return _fps_visible


func show_banner(text: String, accent: Color = Color(0.32, 0.85, 0.98), duration: float = 2.4) -> void:
	if _banner_panel == null or _banner_label == null:
		return
	var is_mob := MobileUiTheme.is_mobile_ui_active()
	var display_txt := MobileUiTheme.sanitize_mobile_text(text) if is_mob else text
	_banner_label.text = display_txt
	if is_mob:
		var mob_accent := accent
		if accent.g > 0.82 and accent.r < 0.55 and accent.b < 0.82:
			mob_accent = MobileUiTheme.NEON_LIME
		elif accent.r > 0.88 and accent.g < 0.58:
			mob_accent = MobileUiTheme.DANGER_RED
		elif accent.r > 0.88 and accent.g >= 0.58:
			mob_accent = MobileUiTheme.STREET_ORANGE
		else:
			mob_accent = MobileUiTheme.CYBER_CYAN
		_banner_label.add_theme_color_override("font_color", mob_accent)
		var bst := _banner_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if bst != null:
			bst.border_color = mob_accent
	else:
		_banner_label.add_theme_color_override("font_color", accent)
	_banner_panel.visible = true
	_banner_timer = duration


func hide_banner() -> void:
	_banner_timer = 0.0
	if _banner_panel != null:
		_banner_panel.visible = false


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
	if _mobile_compact or _telemetry_label == null:
		return
	var mode_str := str(info.get("mode", "自由练习"))
	var cam_str := str(info.get("camera", "瞄准视角 (1)"))
	var shot_cam_str := str(info.get("shot_camera", "智能跟拍"))
	var assist_str := str(info.get("assist", "实战短线"))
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
	var next_telemetry := "\n".join(lines)
	if next_telemetry != _last_telemetry_text:
		_last_telemetry_text = next_telemetry
		_telemetry_label.text = next_telemetry

	if _last_shot_label != null:
		var summary_text := str(info.get("last_shot_text", "等待击球 — 按住 Space 后拉松手出杆"))
		if summary_text != _last_shot_summary_cached:
			_last_shot_summary_cached = summary_text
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
	if _mobile_compact:
		return
	if _strike_pad != null:
		_strike_pad.set_tip(tip_x, tip_y)
	_refresh_miscue_warning()
	if _spin_readout != null:
		var next_spin := "塞 X:%+.2f   高低 Y:%+.2f" % [tip_x, tip_y]
		if next_spin != _last_spin_readout:
			_last_spin_readout = next_spin
			_spin_readout.text = next_spin

	_updating_sliders = true
	if _elev_slider != null and not is_equal_approx(_last_elev_slider_val, elevation_deg):
		_last_elev_slider_val = elevation_deg
		_elev_slider.value = elevation_deg
	if _elev_label != null:
		var auto_lifted_rail := (blocker_type == "rail" and min_elev >= 5.5 and elevation_deg <= min_elev + 0.15)
		var auto_lifted_ball := (blocker_type == "ball" and min_elev > 3.05 and elevation_deg <= min_elev + 0.15)
		var next_elev_text: String
		var lifted_state: int
		if auto_lifted_rail:
			next_elev_text = "杆角：%.0f° (贴库抬杆)" % elevation_deg
			lifted_state = 1
		elif auto_lifted_ball:
			next_elev_text = "杆角：%.0f° (过%d号抬杆)" % [elevation_deg, blocker_ball_id]
			lifted_state = 1
		else:
			next_elev_text = "杆角：%.0f°" % elevation_deg
			lifted_state = 0
		if next_elev_text != _last_elev_text:
			_last_elev_text = next_elev_text
			_elev_label.text = next_elev_text
		if lifted_state != _last_elev_lifted:
			_last_elev_lifted = lifted_state
			_elev_label.add_theme_color_override("font_color", Color(1.0, 0.78, 0.34) if lifted_state == 1 else Color(0.86, 0.93, 0.97))
	if _power_slider != null and not is_equal_approx(_last_power_mps_ui, power_mps):
		_power_slider.value = power_mps
	_updating_sliders = false

	if not is_equal_approx(_last_power_mps_ui, power_mps):
		_last_power_mps_ui = power_mps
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
		var next_pwr := "%s%.2f m/s" % [prefix, power_mps]
		if next_pwr != _last_power_text:
			_last_power_text = next_pwr
			_power_label.text = next_pwr


func set_strike_tip_limits(max_offset: float, allow_miscue: bool) -> void:
	if _strike_pad != null:
		_strike_pad.set_tip_limits(max_offset, allow_miscue)
	_refresh_miscue_warning()


func set_realistic_stroke_indicator(active: bool) -> void:
	if _realistic_badge_lbl != null:
		_realistic_badge_lbl.visible = active


func _refresh_miscue_warning() -> void:
	if _miscue_warn_lbl == null or _strike_pad == null:
		return
	var over := _strike_pad.is_tip_over_limit()
	_miscue_warn_lbl.visible = over


func set_peek_crouch_state(active: bool) -> void:
	_peek_crouch_active = active
	if _btn_peek_crouch == null:
		return
	_btn_peek_crouch.text = "◉ 趴台(F)" if active else "趴台(F)"
	if active:
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.10, 0.38, 0.48, 0.96)
		st.border_color = Color(0.32, 0.94, 1.0, 0.95)
		st.set_border_width_all(2)
		st.set_corner_radius_all(6)
		st.content_margin_left = 8
		st.content_margin_right = 8
		st.content_margin_top = 3
		st.content_margin_bottom = 3
		_btn_peek_crouch.add_theme_stylebox_override("normal", st)
		_btn_peek_crouch.add_theme_stylebox_override("hover", st)
		_btn_peek_crouch.add_theme_stylebox_override("pressed", st)
		_btn_peek_crouch.add_theme_color_override("font_color", Color(0.92, 1.0, 1.0))
	else:
		_btn_peek_crouch.remove_theme_stylebox_override("normal")
		_btn_peek_crouch.remove_theme_stylebox_override("hover")
		_btn_peek_crouch.remove_theme_stylebox_override("pressed")
		_btn_peek_crouch.remove_theme_color_override("font_color")


func set_post_shot_analysis(record: Dictionary, review_active: bool, can_retry: bool) -> void:
	_post_record = record.duplicate(true)
	_post_review_active = review_active
	_post_can_retry = can_retry
	_refresh_post_shot_ui()


func clear_post_shot_analysis() -> void:
	_post_record.clear()
	_post_review_active = false
	_post_can_retry = false
	_refresh_post_shot_ui()


func set_sandbox_state(active: bool, consecutive_hits: int = 0, mastered: bool = false, physics_lab_on: bool = false) -> void:
	_sandbox_active = active
	_sandbox_hits = maxi(0, consecutive_hits)
	_sandbox_mastered = mastered
	_sandbox_lab_on = physics_lab_on
	_refresh_sandbox_ui()
	_refresh_post_shot_ui()
	_update_banner_and_sandbox_offsets()


func set_aim_stub_hint(text: String) -> void:
	_aim_stub_hint_text = text.strip_edges()
	if _aim_stub_hint_lbl != null:
		_aim_stub_hint_lbl.text = _aim_stub_hint_text
	_refresh_aim_stub_hint_ui()


func _refresh_aim_stub_hint_ui() -> void:
	if _aim_stub_hint_panel == null:
		return
	var show_hint := (not _mobile_compact and not _aim_stub_hint_text.is_empty())
	_aim_stub_hint_panel.visible = show_hint
	if show_hint:
		var post_pill_up := (_post_shot_pill != null and _post_shot_pill.visible)
		var bot := -212 if post_pill_up else -164
		_aim_stub_hint_panel.offset_bottom = bot
		_aim_stub_hint_panel.offset_top = bot - 30


func _refresh_post_shot_ui() -> void:
	var has_record := not _post_record.is_empty()
	var show_card := has_record and _post_review_active

	if _analysis_panel != null:
		_analysis_panel.visible = show_card
		if show_card:
			_populate_analysis_card()

	if _post_shot_pill != null:
		var show_pill := (
			not _mobile_compact
			and not _sandbox_active
			and not show_card
			and (_post_can_retry or has_record)
		)
		_post_shot_pill.visible = show_pill
		if _post_pill_review_btn != null:
			_post_pill_review_btn.visible = has_record
		if _post_pill_retry_btn != null:
			_post_pill_retry_btn.visible = _post_can_retry
	_refresh_aim_stub_hint_ui()


func _populate_analysis_card() -> void:
	if _analysis_lines_box == null:
		return
	for ch in _analysis_lines_box.get_children():
		ch.queue_free()

	var headline := str(_post_record.get("headline", _post_record.get("verdict", ""))).strip_edges()
	if _analysis_headline_lbl != null:
		_analysis_headline_lbl.visible = not headline.is_empty()
		_analysis_headline_lbl.text = headline

	var lines: Array[String] = []
	var raw_lines: Variant = _post_record.get("summary_lines", [])
	if raw_lines is Array:
		for item in raw_lines:
			var s := str(item).strip_edges()
			if not s.is_empty():
				lines.append(s)
				if lines.size() >= 4:
					break

	if lines.is_empty():
		for key in ["aim_error_text", "throw_error_text", "execution_error_text"]:
			var s := str(_post_record.get(key, "")).strip_edges()
			if not s.is_empty():
				lines.append(s)
				if lines.size() >= 4:
					break

	if lines.is_empty():
		lines.append("· 已记录本杆三层因果偏差数据")

	for i in range(lines.size()):
		var col := Color(0.92, 0.97, 1.0)
		if i == 0:
			col = Color(0.46, 0.92, 1.0)
		elif i == 1:
			col = Color(1.0, 0.86, 0.44)
		elif i == 2:
			col = Color(0.96, 0.72, 0.62)
		var lbl := _make_label(lines[i], 13, col)
		lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_analysis_lines_box.add_child(lbl)

	var tip_txt := str(
		_post_record.get(
			"correction_tip",
			_post_record.get("suggestion", _post_record.get("advice", ""))
		)
	).strip_edges()
	if _analysis_tip_lbl != null:
		_analysis_tip_lbl.visible = not tip_txt.is_empty()
		if not tip_txt.is_empty():
			var is_mob := MobileUiTheme.is_mobile_ui_active()
			_analysis_tip_lbl.text = ("纠偏建议：" if is_mob else "▶ 纠偏建议：") + (MobileUiTheme.sanitize_mobile_text(tip_txt) if is_mob else tip_txt)

	if _analysis_retry_btn != null:
		_analysis_retry_btn.visible = _post_can_retry


func _refresh_sandbox_ui() -> void:
	if _sandbox_panel == null:
		return
	_sandbox_panel.visible = _sandbox_active and not _mobile_compact
	if _sandbox_title_lbl != null:
		if _sandbox_mastered:
			_sandbox_title_lbl.text = "★ 此杆已掌握 (%d/3)！点右侧返回原局" % _sandbox_hits
			_sandbox_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.34))
		else:
			_sandbox_title_lbl.text = "◆ 单杆练习沙盒（反复练同一杆）· 连进 %d/3" % _sandbox_hits
			_sandbox_title_lbl.add_theme_color_override("font_color", Color(0.98, 0.88, 0.56))
	if _sandbox_lab_btn != null:
		_sandbox_lab_btn.text = "物理透视: 开" if _sandbox_lab_on else "物理透视: 关"
		if _sandbox_lab_on:
			var st := StyleBoxFlat.new()
			st.bg_color = Color(0.10, 0.40, 0.54, 0.96)
			st.border_color = Color(0.34, 0.92, 1.0, 0.92)
			st.set_border_width_all(1)
			st.set_corner_radius_all(6)
			st.content_margin_left = 10
			st.content_margin_right = 10
			st.content_margin_top = 4
			st.content_margin_bottom = 4
			_sandbox_lab_btn.add_theme_stylebox_override("normal", st)
			_sandbox_lab_btn.add_theme_stylebox_override("hover", st)
			_sandbox_lab_btn.add_theme_stylebox_override("pressed", st)
			_sandbox_lab_btn.add_theme_color_override("font_color", Color(0.92, 1.0, 1.0))
		else:
			_sandbox_lab_btn.remove_theme_stylebox_override("normal")
			_sandbox_lab_btn.remove_theme_stylebox_override("hover")
			_sandbox_lab_btn.remove_theme_stylebox_override("pressed")
			_sandbox_lab_btn.remove_theme_color_override("font_color")


func _update_banner_and_sandbox_offsets() -> void:
	var desktop_sandbox := _sandbox_active and not _mobile_compact
	var match_bottom := int(_match_hud_panel.offset_bottom) if _match_hud_panel != null else 72
	if _sandbox_panel != null:
		var s_top := (match_bottom + 8) if _match_hud_visible else 14
		_sandbox_panel.offset_top = s_top
		_sandbox_panel.offset_bottom = s_top + 46
	if _banner_panel != null:
		var b_top := 16 if _mobile_compact else 20
		if _match_hud_visible:
			b_top = (match_bottom + 62) if desktop_sandbox else (match_bottom + 10)
		elif desktop_sandbox:
			b_top = 68
		var b_h := 44 if _mobile_compact else 48
		if _mobile_compact:
			_banner_panel.offset_left = -240
			_banner_panel.offset_right = 240
		else:
			_banner_panel.offset_left = -270
			_banner_panel.offset_right = 270
		_banner_panel.offset_top = b_top
		_banner_panel.offset_bottom = b_top + b_h


func _layout_analysis_panel() -> void:
	if _analysis_panel == null:
		return
	if _mobile_compact:
		_analysis_panel.anchor_left = 0.0
		_analysis_panel.anchor_right = 0.0
		_analysis_panel.anchor_top = 0.0
		_analysis_panel.anchor_bottom = 0.0
		_analysis_panel.grow_horizontal = Control.GROW_DIRECTION_END
		_analysis_panel.grow_vertical = Control.GROW_DIRECTION_END
		_analysis_panel.offset_left = 110
		_analysis_panel.offset_right = 454
		_analysis_panel.offset_top = 104
		_analysis_panel.offset_bottom = 104
	else:
		_analysis_panel.anchor_left = 1.0
		_analysis_panel.anchor_right = 1.0
		_analysis_panel.anchor_top = 1.0
		_analysis_panel.anchor_bottom = 1.0
		_analysis_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		_analysis_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_analysis_panel.offset_right = -20
		_analysis_panel.offset_left = -364
		_analysis_panel.offset_bottom = -364
		_analysis_panel.offset_top = -364


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "HudRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_top_left_telemetry()
	_build_top_right_fps_pill()
	_build_top_right_task_card()
	_build_match_hud_bar()
	_build_best_shot_replay_banner()
	_build_sandbox_top_bar()
	_build_top_center_banner()
	_build_bottom_left_help()
	_build_bottom_center_power()
	_build_post_shot_pill()
	_build_aim_stub_hint()
	_build_analysis_card()
	_build_bottom_right_strike_pad()


func set_match_hud_visible(vis: bool) -> void:
	_match_hud_visible = vis
	if _match_hud_panel != null:
		_match_hud_panel.visible = vis
	_update_banner_and_sandbox_offsets()


func is_match_hud_visible() -> bool:
	return _match_hud_visible and _match_hud_panel != null and _match_hud_panel.visible


func set_best_shot_replay_banner(active: bool, label_text: String = "") -> void:
	_best_shot_banner_active = active
	if _best_shot_banner_panel == null:
		return
	_best_shot_banner_panel.visible = active
	if active and _best_shot_banner_lbl != null:
		var is_mob := MobileUiTheme.is_mobile_ui_active()
		var clean := label_text.strip_edges()
		if is_mob:
			clean = MobileUiTheme.sanitize_mobile_text(clean)
			_best_shot_banner_lbl.text = "最佳神球独立回放" if clean.is_empty() else ("最佳神球回放 · %s" % clean)
		else:
			if clean.is_empty():
				_best_shot_banner_lbl.text = "★ 最佳神球独立回放"
			else:
				_best_shot_banner_lbl.text = "★ 最佳神球回放 · %s" % clean


func is_best_shot_replay_banner_visible() -> bool:
	return _best_shot_banner_active and _best_shot_banner_panel != null and _best_shot_banner_panel.visible


func update_ghost_hud(snapshot: Dictionary) -> void:
	if _match_hud_panel == null or snapshot.is_empty():
		return

	var sub_mode := int(snapshot.get("sub_mode", GhostChallengeMode.GhostSubMode.PRACTICE))
	var stage := int(snapshot.get("stage", GhostChallengeMode.GhostStage.PLAYING))
	var ball_count := maxi(1, int(snapshot.get("ball_count", 5)))
	var cleared := clampi(int(snapshot.get("cleared_in_frame", 0)), 0, ball_count)
	var best_cleared := clampi(int(snapshot.get("best_cleared_in_run", 0)), 0, ball_count)
	var race_to := maxi(1, int(snapshot.get("race_to", 1)))
	var frame_idx := maxi(1, int(snapshot.get("frame_index", 1)))
	var p_frames := maxi(0, int(snapshot.get("player_frames", 0)))
	var g_frames := maxi(0, int(snapshot.get("ghost_frames", 0)))
	var bih_avail := bool(snapshot.get("bih_available", false))
	var cont_after_miss := bool(snapshot.get("continued_after_miss", false))
	var rem_ids: Array = snapshot.get("remaining_object_ids", [])
	var tid := str(snapshot.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	var t_name := str(EquipmentCatalog.get_table(tid).get("name", "星牌标准赛台"))

	var is_mob := MobileUiTheme.is_mobile_ui_active()
	var is_series := race_to > 1
	var half_w := 318
	var bar_bottom := (88 if is_series else 80) if is_mob else (80 if is_series else 72)
	_match_hud_panel.offset_left = -half_w
	_match_hud_panel.offset_right = half_w
	_match_hud_panel.offset_bottom = bar_bottom
	_update_banner_and_sandbox_offsets()

	var is_playing := (stage == GhostChallengeMode.GhostStage.PLAYING)

	if _match_player_title_lbl != null:
		_match_player_title_lbl.text = "我 · 清球 %d/%d" % [cleared, ball_count]
		_match_player_title_lbl.add_theme_color_override("font_color", (MobileUiTheme.NEON_LIME if is_playing else MobileUiTheme.TEXT_SECONDARY) if is_mob else (Color(0.38, 0.98, 0.74) if is_playing else Color(0.84, 0.90, 0.94)))
	if _match_player_style != null:
		if is_mob:
			_match_player_style.bg_color = MobileUiTheme.BG_ELEVATED.lerp(MobileUiTheme.NEON_LIME, 0.14) if is_playing else MobileUiTheme.BG_CARD
			_match_player_style.border_color = MobileUiTheme.NEON_LIME if is_playing else MobileUiTheme.BORDER_SUBTLE
			_match_player_style.set_border_width_all(2 if is_playing else 1)
		else:
			_match_player_style.bg_color = Color(0.05, 0.14, 0.11, 0.92) if is_playing else Color(0.045, 0.068, 0.095, 0.72)
			_match_player_style.border_color = Color(0.30, 0.96, 0.70, 0.92) if is_playing else Color(0.28, 0.42, 0.52, 0.36)
			_match_player_style.set_border_width_all(2 if is_playing else 1)
	if _match_player_balls != null:
		_match_player_balls.visible = true
		_match_player_balls.set_balls(rem_ids, is_playing)

	if _match_diff_lbl != null:
		var mode_hdr := ""
		match sub_mode:
			GhostChallengeMode.GhostSubMode.CERTIFIED:
				mode_hdr = "幽灵认证 · %d球 · %s" % [ball_count, t_name]
			GhostChallengeMode.GhostSubMode.DAILY_FIRST:
				mode_hdr = "每日幽灵 · 首战 · %d球" % ball_count
			GhostChallengeMode.GhostSubMode.DAILY_BEST:
				mode_hdr = "每日幽灵 · 刷分 · %d球" % ball_count
			_:
				mode_hdr = "幽灵练习 · %d球 · %s" % [ball_count, t_name]
		_match_diff_lbl.text = mode_hdr
		_match_diff_lbl.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN if is_mob else Color(0.86, 0.94, 1.0))

	if _match_series_lbl != null:
		_match_series_lbl.visible = is_series
		if is_series:
			_match_series_lbl.text = ("%d : %d · 抢%d · 第%d局" % [p_frames, g_frames, race_to, frame_idx]) if is_mob else ("你 %d : %d 幽灵 · 抢%d · 第%d局" % [p_frames, g_frames, race_to, frame_idx])

	if _match_status_lbl != null:
		var st_txt := "连续清台中"
		var st_col := MobileUiTheme.NEON_LIME if is_mob else Color(0.38, 0.96, 0.72)
		if stage == GhostChallengeMode.GhostStage.SERIES_RESULT:
			st_txt = "本场结束"
			st_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.86, 0.38)
		elif stage == GhostChallengeMode.GhostStage.FRAME_RESULT:
			st_txt = "本局结算"
			st_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.86, 0.38)
		elif cont_after_miss:
			st_txt = "残局练习中"
			st_col = MobileUiTheme.CYBER_CYAN if is_mob else Color(0.42, 0.90, 1.0)
		elif bih_avail:
			st_txt = "首杆自由球可摆位"
			st_col = MobileUiTheme.CYBER_CYAN if is_mob else Color(0.42, 0.98, 0.76)
		_match_status_lbl.text = st_txt
		_match_status_lbl.add_theme_font_size_override("font_size", 12 if is_series else 14)
		_match_status_lbl.add_theme_color_override("font_color", st_col)

	if _match_ai_title_lbl != null:
		_match_ai_title_lbl.text = ("幽灵 · 抢%d" % race_to) if is_series else "幽灵 · 练习"
		_match_ai_title_lbl.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN if is_mob else Color(1.0, 0.84, 0.36))
	if _match_ai_style != null:
		if is_mob:
			_match_ai_style.bg_color = MobileUiTheme.BG_CARD
			_match_ai_style.border_color = MobileUiTheme.CYBER_CYAN
			_match_ai_style.set_border_width_all(1)
		else:
			_match_ai_style.bg_color = Color(0.068, 0.064, 0.044, 0.86)
			_match_ai_style.border_color = Color(0.96, 0.78, 0.30, 0.56)
			_match_ai_style.set_border_width_all(1)
	if _match_ai_balls != null:
		_match_ai_balls.visible = false
	if _match_ghost_info_lbl != null:
		_match_ghost_info_lbl.visible = true
		_match_ghost_info_lbl.text = "本场最高 %d/%d 球 · 剩 %d 球" % [best_cleared, ball_count, rem_ids.size()]


func update_match_scoreboard(snapshot: Dictionary, ai_status_text: String = "", extra_badge: String = "") -> void:
	update_match_hud(snapshot, ai_status_text, extra_badge)


func update_match_hud(snapshot: Dictionary, ai_status_text: String = "", extra_badge: String = "") -> void:
	if _match_hud_panel == null or snapshot.is_empty():
		return
	if _match_ai_balls != null:
		_match_ai_balls.visible = true
	if _match_ghost_info_lbl != null:
		_match_ghost_info_lbl.visible = false

	var is_mob := MobileUiTheme.is_mobile_ui_active()
	var is_pvp := bool(snapshot.get("is_pvp", false))
	if is_pvp:
		var race_to := maxi(1, int(snapshot.get("race_to", 1)))
		var frame_idx := maxi(1, int(snapshot.get("frame_index", 1)))
		var local_side := int(snapshot.get("local_side", 0))
		var p_frames := maxi(0, int(snapshot.get("player_frames", 0)))
		var a_frames := maxi(0, int(snapshot.get("ai_frames", 0)))
		var local_frames := p_frames if local_side == 0 else a_frames
		var remote_frames := a_frames if local_side == 0 else p_frames
		var match_stage := int(snapshot.get("match_stage", snapshot.get("stage", SeriesState.MatchStage.PLAYING)))
		var is_series := race_to > 1
		var half_w := (308 if is_mob else (304 if is_series else 260))
		var bar_bottom := (88 if is_series else 80) if is_mob else (80 if is_series else 72)
		_match_hud_panel.offset_left = -half_w
		_match_hud_panel.offset_right = half_w
		_match_hud_panel.offset_bottom = bar_bottom
		_update_banner_and_sandbox_offsets()
		var current_turn := int(snapshot.get("current_turn", 0))
		var match_over := bool(snapshot.get("match_over", false))
		var bih_req := bool(snapshot.get("ball_in_hand_required", false))
		var local_name := str(snapshot.get("local_name", "我"))
		var remote_name := str(snapshot.get("remote_name", "对手"))
		var is_local_p0 := (local_side == 0)
		var local_grp := int(snapshot.get("local_group", snapshot.get("player_group" if is_local_p0 else "ai_group", MatchMode.Group.OPEN)))
		var remote_grp := int(snapshot.get("remote_group", snapshot.get("ai_group" if is_local_p0 else "player_group", MatchMode.Group.OPEN)))
		var local_rem: Array = snapshot.get("local_remaining_ids", snapshot.get("player_remaining_ids" if is_local_p0 else "ai_remaining_ids", []))
		var remote_rem: Array = snapshot.get("remote_remaining_ids", snapshot.get("ai_remaining_ids" if is_local_p0 else "player_remaining_ids", []))

		var is_playing := (not match_over and (not is_series or match_stage == SeriesState.MatchStage.PLAYING))
		var local_active := (is_playing and current_turn == local_side)
		var remote_active := (is_playing and current_turn != local_side)

		if _match_player_title_lbl != null:
			_match_player_title_lbl.text = "%s · %s" % [local_name, _short_group_label(local_grp)]
			_match_player_title_lbl.add_theme_color_override("font_color", (MobileUiTheme.NEON_LIME if local_active else MobileUiTheme.TEXT_MUTED) if is_mob else (Color(0.38, 0.98, 0.74) if local_active else Color(0.76, 0.84, 0.90)))
		if _match_player_style != null:
			if is_mob:
				_match_player_style.bg_color = MobileUiTheme.BG_ELEVATED.lerp(MobileUiTheme.NEON_LIME, 0.14) if local_active else MobileUiTheme.BG_CARD
				_match_player_style.border_color = MobileUiTheme.NEON_LIME if local_active else MobileUiTheme.BORDER_SUBTLE
				_match_player_style.set_border_width_all(2 if local_active else 1)
			else:
				_match_player_style.bg_color = Color(0.05, 0.14, 0.11, 0.92) if local_active else Color(0.045, 0.068, 0.095, 0.72)
				_match_player_style.border_color = Color(0.30, 0.96, 0.70, 0.92) if local_active else Color(0.28, 0.42, 0.52, 0.36)
				_match_player_style.set_border_width_all(2 if local_active else 1)
		if _match_player_balls != null:
			_match_player_balls.set_balls(local_rem, local_active)

		if _match_ai_title_lbl != null:
			_match_ai_title_lbl.text = "%s · %s" % [remote_name, _short_group_label(remote_grp)]
			_match_ai_title_lbl.add_theme_color_override("font_color", (MobileUiTheme.STREET_ORANGE if remote_active else MobileUiTheme.TEXT_MUTED) if is_mob else (Color(1.0, 0.84, 0.34) if remote_active else Color(0.76, 0.84, 0.90)))
		if _match_ai_style != null:
			if is_mob:
				_match_ai_style.bg_color = MobileUiTheme.BG_ELEVATED.lerp(MobileUiTheme.STREET_ORANGE, 0.14) if remote_active else MobileUiTheme.BG_CARD
				_match_ai_style.border_color = MobileUiTheme.STREET_ORANGE if remote_active else MobileUiTheme.BORDER_SUBTLE
				_match_ai_style.set_border_width_all(2 if remote_active else 1)
			else:
				_match_ai_style.bg_color = Color(0.14, 0.10, 0.04, 0.92) if remote_active else Color(0.045, 0.068, 0.095, 0.72)
				_match_ai_style.border_color = Color(1.0, 0.78, 0.28, 0.92) if remote_active else Color(0.28, 0.42, 0.52, 0.36)
				_match_ai_style.set_border_width_all(2 if remote_active else 1)
		if _match_ai_balls != null:
			_match_ai_balls.set_balls(remote_rem, remote_active)

		if _match_diff_lbl != null:
			_match_diff_lbl.text = ("局域网 · " + extra_badge) if not extra_badge.is_empty() else "局域网 PVP"
			_match_diff_lbl.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN if is_mob else Color(0.38, 0.90, 1.0))

		if _match_series_lbl != null:
			_match_series_lbl.visible = is_series
			if is_series:
				_match_series_lbl.text = ("%d : %d · 抢%d · 第%d局" % [local_frames, remote_frames, race_to, frame_idx]) if is_mob else ("你 %d : %d 对手 · 抢%d · 第%d局" % [local_frames, remote_frames, race_to, frame_idx])

		if _match_status_lbl != null:
			var status_txt := ""
			var status_col := MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.92, 0.97, 1.0)
			if match_over:
				status_txt = "本场结束" if is_series else "本局结束"
				status_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.86, 0.38)
			elif is_series and match_stage == SeriesState.MatchStage.FRAME_RESULT:
				status_txt = "本局结算"
				status_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.86, 0.38)
			elif local_active:
				if bih_req:
					status_txt = "摆放自由球"
					status_col = MobileUiTheme.CYBER_CYAN if is_mob else Color(0.42, 0.98, 0.76)
				else:
					status_txt = "你的回合"
					status_col = MobileUiTheme.NEON_LIME if is_mob else Color(0.38, 0.96, 0.72)
			else:
				status_txt = ai_status_text if not ai_status_text.is_empty() else "等待对手…"
				status_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.82, 0.32)
			_match_status_lbl.text = status_txt
			_match_status_lbl.add_theme_font_size_override("font_size", 12 if is_series else 14)
			_match_status_lbl.add_theme_color_override("font_color", status_col)
		return

	var current_turn := int(snapshot.get("current_turn", MatchMode.Side.PLAYER))
	var match_over := bool(snapshot.get("match_over", false))
	var match_stage := int(snapshot.get("match_stage", snapshot.get("stage", SeriesState.MatchStage.PLAYING)))
	var bih_req := bool(snapshot.get("ball_in_hand_required", false))
	var diff := str(snapshot.get("difficulty", "medium"))
	var p_grp := int(snapshot.get("player_group", MatchMode.Group.OPEN))
	var a_grp := int(snapshot.get("ai_group", MatchMode.Group.OPEN))
	var p_rem: Array = snapshot.get("player_remaining_ids", [])
	var a_rem: Array = snapshot.get("ai_remaining_ids", [])
	var race_to := maxi(1, int(snapshot.get("race_to", 1)))
	var p_frames := maxi(0, int(snapshot.get("player_frames", 0)))
	var a_frames := maxi(0, int(snapshot.get("ai_frames", 0)))
	var frame_idx := maxi(1, int(snapshot.get("frame_index", 1)))
	var station_name := str(snapshot.get("tour_station_name", "")).strip_edges()

	var is_series := race_to > 1
	var has_station := not station_name.is_empty()
	var half_w := (308 if is_mob else (304 if (is_series or has_station) else 260))
	var bar_bottom := (88 if is_series else 80) if is_mob else (80 if is_series else 72)
	_match_hud_panel.offset_left = -half_w
	_match_hud_panel.offset_right = half_w
	_match_hud_panel.offset_bottom = bar_bottom
	_update_banner_and_sandbox_offsets()

	var is_playing := (not match_over and match_stage == SeriesState.MatchStage.PLAYING)
	var player_active := (is_playing and current_turn == MatchMode.Side.PLAYER)
	var ai_active := (is_playing and current_turn == MatchMode.Side.AI)

	if _match_player_title_lbl != null:
		_match_player_title_lbl.text = "我 · %s" % _short_group_label(p_grp)
		_match_player_title_lbl.add_theme_color_override("font_color", (MobileUiTheme.NEON_LIME if player_active else MobileUiTheme.TEXT_MUTED) if is_mob else (Color(0.38, 0.98, 0.74) if player_active else Color(0.76, 0.84, 0.90)))
	if _match_player_style != null:
		if is_mob:
			_match_player_style.bg_color = MobileUiTheme.BG_ELEVATED.lerp(MobileUiTheme.NEON_LIME, 0.14) if player_active else MobileUiTheme.BG_CARD
			_match_player_style.border_color = MobileUiTheme.NEON_LIME if player_active else MobileUiTheme.BORDER_SUBTLE
			_match_player_style.set_border_width_all(2 if player_active else 1)
		else:
			_match_player_style.bg_color = Color(0.05, 0.14, 0.11, 0.92) if player_active else Color(0.045, 0.068, 0.095, 0.72)
			_match_player_style.border_color = Color(0.30, 0.96, 0.70, 0.92) if player_active else Color(0.28, 0.42, 0.52, 0.36)
			_match_player_style.set_border_width_all(2 if player_active else 1)
	if _match_player_balls != null:
		_match_player_balls.set_balls(p_rem, player_active)

	var st_id_hud := str(snapshot.get("tour_station_id", "")).strip_edges()
	var short_opp_name := "小妹"
	var opp_title_name := ""
	if not st_id_hud.is_empty():
		var opp_meta := OpponentCatalog.get_opponent_for_station(st_id_hud)
		if not opp_meta.is_empty():
			opp_title_name = str(opp_meta.get("display_name", opp_meta.get("short_name", ""))).strip_edges()
			var sn := str(opp_meta.get("short_name", "")).strip_edges()
			if not sn.is_empty():
				short_opp_name = sn
		var st_meta := TourCatalog.get_station(st_id_hud)
		var persona := str(st_meta.get("ai_persona_name", "")).strip_edges()
		if opp_title_name.is_empty():
			opp_title_name = persona
		if short_opp_name == "小妹" and not persona.is_empty():
			short_opp_name = persona
	if opp_title_name.is_empty():
		opp_title_name = str(snapshot.get("opponent_name", snapshot.get("guest_name", snapshot.get("ai_persona_name", "")))).strip_edges()
	if opp_title_name.is_empty():
		opp_title_name = "小妹"
	if short_opp_name == "小妹" and not opp_title_name.is_empty() and opp_title_name != "小妹":
		short_opp_name = opp_title_name

	if _match_ai_title_lbl != null:
		_match_ai_title_lbl.text = "%s · %s" % [opp_title_name, _short_group_label(a_grp)]
		_match_ai_title_lbl.add_theme_color_override("font_color", (MobileUiTheme.STREET_ORANGE if ai_active else MobileUiTheme.TEXT_MUTED) if is_mob else (Color(1.0, 0.84, 0.34) if ai_active else Color(0.76, 0.84, 0.90)))
	if _match_ai_style != null:
		if is_mob:
			_match_ai_style.bg_color = MobileUiTheme.BG_ELEVATED.lerp(MobileUiTheme.STREET_ORANGE, 0.14) if ai_active else MobileUiTheme.BG_CARD
			_match_ai_style.border_color = MobileUiTheme.STREET_ORANGE if ai_active else MobileUiTheme.BORDER_SUBTLE
			_match_ai_style.set_border_width_all(2 if ai_active else 1)
		else:
			_match_ai_style.bg_color = Color(0.14, 0.10, 0.04, 0.92) if ai_active else Color(0.045, 0.068, 0.095, 0.72)
			_match_ai_style.border_color = Color(1.0, 0.78, 0.28, 0.92) if ai_active else Color(0.28, 0.42, 0.52, 0.36)
			_match_ai_style.set_border_width_all(2 if ai_active else 1)
	if _match_ai_balls != null:
		_match_ai_balls.set_balls(a_rem, ai_active)

	if _match_diff_lbl != null:
		var short_diff := "进阶"
		var diff_col := MobileUiTheme.CYBER_CYAN if is_mob else Color(1.0, 0.82, 0.32)
		match diff:
			"easy":
				short_diff = "轻松"
				diff_col = MobileUiTheme.SUCCESS_GREEN if is_mob else Color(0.38, 0.92, 0.66)
			"hard":
				short_diff = "大师"
				diff_col = MobileUiTheme.HOT_MAGENTA if is_mob else Color(1.0, 0.48, 0.46)
		if has_station:
			_match_diff_lbl.text = "%s · %s" % [station_name, short_diff]
			_match_diff_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY if is_mob else Color(0.84, 0.92, 1.0))
		else:
			_match_diff_lbl.text = short_diff
			_match_diff_lbl.add_theme_color_override("font_color", diff_col)

	if _match_series_lbl != null:
		_match_series_lbl.visible = is_series
		if is_series:
			_match_series_lbl.text = ("%d : %d · 抢%d · 第%d局" % [p_frames, a_frames, race_to, frame_idx]) if is_mob else ("你 %d : %d 对手 · 抢%d · 第%d局" % [p_frames, a_frames, race_to, frame_idx])

	if _match_status_lbl != null:
		var status_txt := ""
		var status_col := MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.92, 0.97, 1.0)
		if match_over or match_stage == SeriesState.MatchStage.MATCH_RESULT:
			status_txt = "本场结束" if is_series else "本局结束"
			status_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.86, 0.38)
		elif match_stage == SeriesState.MatchStage.FRAME_RESULT:
			status_txt = "本局结算"
			status_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.86, 0.38)
		elif player_active:
			if bih_req:
				status_txt = "摆放自由球"
				status_col = MobileUiTheme.CYBER_CYAN if is_mob else Color(0.42, 0.98, 0.76)
			else:
				status_txt = "你的回合"
				status_col = MobileUiTheme.NEON_LIME if is_mob else Color(0.38, 0.96, 0.72)
		else:
			status_txt = ai_status_text if not ai_status_text.is_empty() else ("%s思考中…" % short_opp_name)
			status_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.82, 0.32)
		_match_status_lbl.text = status_txt
		_match_status_lbl.add_theme_font_size_override("font_size", 13 if (is_mob and is_series) else (12 if is_series else 14))
		_match_status_lbl.add_theme_color_override("font_color", status_col)


func _short_group_label(grp: int) -> String:
	match grp:
		MatchMode.Group.SOLIDS:
			return "全色"
		MatchMode.Group.STRIPES:
			return "花色"
		_:
			return "未分色"


func _build_match_hud_bar() -> void:
	# Added directly on the CanvasLayer so set_hud_visible(false) never hides it accidentally.
	var is_mob := MobileUiTheme.is_mobile_ui_active()
	_match_hud_panel = _make_glass_panel(Color(0.036, 0.060, 0.088, 0.90))
	_match_hud_panel.name = "MatchScoreboardHud"
	_match_hud_panel.anchor_left = 0.5
	_match_hud_panel.anchor_right = 0.5
	_match_hud_panel.anchor_top = 0.0
	_match_hud_panel.anchor_bottom = 0.0
	_match_hud_panel.offset_left = -308 if is_mob else -260
	_match_hud_panel.offset_right = 308 if is_mob else 260
	_match_hud_panel.offset_top = 8 if is_mob else 10
	_match_hud_panel.offset_bottom = 80 if is_mob else 72
	_match_hud_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_match_hud_panel.visible = false
	if is_mob:
		var m_bar := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.BORDER_STRONG, 1, 0, 4, Vector2(4, 4))
		m_bar.border_width_left = 1
		m_bar.border_width_right = 1
		m_bar.border_width_bottom = 2
		m_bar.border_width_top = 1
		m_bar.border_color = MobileUiTheme.BORDER_STRONG
		m_bar.content_margin_left = 0
		m_bar.content_margin_right = 0
		m_bar.content_margin_top = 0
		m_bar.content_margin_bottom = 0
		_match_hud_panel.add_theme_stylebox_override("panel", m_bar)
	else:
		var bar_style := _match_hud_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if bar_style != null:
			bar_style.content_margin_left = 8
			bar_style.content_margin_right = 8
			bar_style.content_margin_top = 6
			bar_style.content_margin_bottom = 6
			bar_style.set_corner_radius_all(12)
			bar_style.border_color = Color(0.36, 0.64, 0.78, 0.58)
	add_child(_match_hud_panel)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_mob:
		var bar_v := VBoxContainer.new()
		bar_v.add_theme_constant_override("separation", 0)
		bar_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_match_hud_panel.add_child(bar_v)
		var top_rail := ColorRect.new()
		top_rail.name = "ScoreboardLimeTopRail"
		top_rail.color = MobileUiTheme.NEON_LIME
		top_rail.custom_minimum_size = Vector2(0, 3)
		top_rail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_rail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_v.add_child(top_rail)
		var bar_m := MarginContainer.new()
		bar_m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar_m.size_flags_vertical = Control.SIZE_EXPAND_FILL
		bar_m.add_theme_constant_override("margin_left", 8)
		bar_m.add_theme_constant_override("margin_right", 8)
		bar_m.add_theme_constant_override("margin_top", 5)
		bar_m.add_theme_constant_override("margin_bottom", 5)
		bar_m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_v.add_child(bar_m)
		bar_m.add_child(hbox)
	else:
		_match_hud_panel.add_child(hbox)

	# Left section: Player
	_match_player_box = PanelContainer.new()
	_match_player_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_match_player_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_match_player_style = StyleBoxFlat.new()
	if is_mob:
		_match_player_style.bg_color = MobileUiTheme.BG_CARD
		_match_player_style.border_color = MobileUiTheme.BORDER_SUBTLE
		_match_player_style.set_border_width_all(1)
		_match_player_style.set_corner_radius_all(3)
		_match_player_style.corner_detail = 1
		_match_player_style.content_margin_left = 8
		_match_player_style.content_margin_right = 8
		_match_player_style.content_margin_top = 4
		_match_player_style.content_margin_bottom = 4
	else:
		_match_player_style.bg_color = Color(0.045, 0.068, 0.095, 0.72)
		_match_player_style.border_color = Color(0.28, 0.42, 0.52, 0.36)
		_match_player_style.set_border_width_all(1)
		_match_player_style.set_corner_radius_all(8)
		_match_player_style.content_margin_left = 8
		_match_player_style.content_margin_right = 8
		_match_player_style.content_margin_top = 3
		_match_player_style.content_margin_bottom = 3
	_match_player_box.add_theme_stylebox_override("panel", _match_player_style)
	hbox.add_child(_match_player_box)

	var pv := VBoxContainer.new()
	pv.add_theme_constant_override("separation", 2)
	pv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_match_player_box.add_child(pv)
	_match_player_title_lbl = _make_label("我 · 未分色", 13, MobileUiTheme.NEON_LIME if is_mob else Color(0.38, 0.98, 0.74))
	if is_mob:
		_match_player_title_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_match_player_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	pv.add_child(_match_player_title_lbl)
	_match_player_balls = MatchBallsRow.new()
	if is_mob:
		_match_player_balls.custom_minimum_size = Vector2(170, 26)
	_match_player_balls.ui_font = _ui_font
	_match_player_balls.align_right = false
	pv.add_child(_match_player_balls)

	# Center section: Venue/Difficulty + Series Score + Turn Status Badge
	var center_v := VBoxContainer.new()
	center_v.custom_minimum_size = Vector2(188 if is_mob else 184, 0)
	center_v.alignment = BoxContainer.ALIGNMENT_CENTER
	center_v.add_theme_constant_override("separation", 1)
	center_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(center_v)

	_match_diff_lbl = _make_label("进阶", 11, MobileUiTheme.CYBER_CYAN if is_mob else Color(1.0, 0.82, 0.32))
	if is_mob:
		_match_diff_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_match_diff_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_match_diff_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	center_v.add_child(_match_diff_lbl)

	_match_series_lbl = _make_label("", 13 if is_mob else 11, MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.86, 0.34))
	if is_mob:
		_match_series_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_match_series_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_match_series_lbl.visible = false
	center_v.add_child(_match_series_lbl)

	_match_status_lbl = _make_label("你的回合", 14, MobileUiTheme.NEON_LIME if is_mob else Color(0.38, 0.96, 0.72))
	if is_mob:
		_match_status_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_match_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	center_v.add_child(_match_status_lbl)

	# Right section: AI Opponent
	_match_ai_box = PanelContainer.new()
	_match_ai_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_match_ai_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_match_ai_style = StyleBoxFlat.new()
	if is_mob:
		_match_ai_style.bg_color = MobileUiTheme.BG_CARD
		_match_ai_style.border_color = MobileUiTheme.BORDER_SUBTLE
		_match_ai_style.set_border_width_all(1)
		_match_ai_style.set_corner_radius_all(3)
		_match_ai_style.corner_detail = 1
		_match_ai_style.content_margin_left = 8
		_match_ai_style.content_margin_right = 8
		_match_ai_style.content_margin_top = 4
		_match_ai_style.content_margin_bottom = 4
	else:
		_match_ai_style.bg_color = Color(0.045, 0.068, 0.095, 0.72)
		_match_ai_style.border_color = Color(0.28, 0.42, 0.52, 0.36)
		_match_ai_style.set_border_width_all(1)
		_match_ai_style.set_corner_radius_all(8)
		_match_ai_style.content_margin_left = 8
		_match_ai_style.content_margin_right = 8
		_match_ai_style.content_margin_top = 3
		_match_ai_style.content_margin_bottom = 3
	_match_ai_box.add_theme_stylebox_override("panel", _match_ai_style)
	hbox.add_child(_match_ai_box)

	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 2)
	av.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_match_ai_box.add_child(av)
	_match_ai_title_lbl = _make_label("小妹 · 未分色", 13, MobileUiTheme.TEXT_MUTED if is_mob else Color(0.76, 0.84, 0.90))
	if is_mob:
		_match_ai_title_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_match_ai_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_match_ai_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	av.add_child(_match_ai_title_lbl)
	_match_ai_balls = MatchBallsRow.new()
	if is_mob:
		_match_ai_balls.custom_minimum_size = Vector2(170, 26)
	_match_ai_balls.ui_font = _ui_font
	_match_ai_balls.align_right = true
	av.add_child(_match_ai_balls)

	_match_ghost_info_lbl = _make_label("", 12, MobileUiTheme.TEXT_SECONDARY if is_mob else Color(0.84, 0.92, 0.98))
	_match_ghost_info_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_match_ghost_info_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_match_ghost_info_lbl.visible = false
	av.add_child(_match_ghost_info_lbl)


func _build_best_shot_replay_banner() -> void:
	# Placed directly on the CanvasLayer so it remains visible while regular HUD is hidden during replay.
	var is_mob := MobileUiTheme.is_mobile_ui_active()
	_best_shot_banner_panel = _make_glass_panel(Color(0.050, 0.082, 0.118, 0.94))
	_best_shot_banner_panel.name = "BestShotReplayBanner"
	_best_shot_banner_panel.anchor_left = 0.5
	_best_shot_banner_panel.anchor_right = 0.5
	_best_shot_banner_panel.anchor_top = 0.0
	_best_shot_banner_panel.anchor_bottom = 0.0
	_best_shot_banner_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_best_shot_banner_panel.offset_left = -286
	_best_shot_banner_panel.offset_right = 286
	_best_shot_banner_panel.offset_top = 14
	_best_shot_banner_panel.offset_bottom = 60
	_best_shot_banner_panel.visible = false
	if is_mob:
		var mst := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.STREET_ORANGE, 2, 3, 4, Vector2(4, 4))
		mst.content_margin_left = 14
		mst.content_margin_right = 12
		mst.content_margin_top = 6
		mst.content_margin_bottom = 6
		_best_shot_banner_panel.add_theme_stylebox_override("panel", mst)
	else:
		var st := _best_shot_banner_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if st != null:
			st.border_color = Color(1.0, 0.82, 0.30, 0.88)
			st.set_border_width_all(2)
			st.set_corner_radius_all(12)
			st.content_margin_left = 14
			st.content_margin_right = 12
			st.content_margin_top = 6
			st.content_margin_bottom = 6
	add_child(_best_shot_banner_panel)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 10)
	_best_shot_banner_panel.add_child(hbox)

	if is_mob:
		hbox.add_child(MobileUiTheme.make_icon_rect("flame", 18, MobileUiTheme.STREET_ORANGE))
	_best_shot_banner_lbl = _make_label("最佳神球独立回放" if is_mob else "★ 最佳神球独立回放", 14, MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.88, 0.38))
	if is_mob:
		_best_shot_banner_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_best_shot_banner_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_best_shot_banner_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hbox.add_child(_best_shot_banner_lbl)

	if is_mob:
		var stop_m := MobileUiTheme.make_icon_button("close", "结束回放", "danger", 13)
		stop_m.focus_mode = Control.FOCUS_NONE
		stop_m.custom_minimum_size = Vector2(114, 34)
		stop_m.pressed.connect(func() -> void: action_requested.emit("stop_best_shot_replay"))
		hbox.add_child(stop_m)
	else:
		var stop_btn := _make_action_button("结束回放 (Esc)", "stop_best_shot_replay")
		stop_btn.custom_minimum_size = Vector2(126, 32)
		hbox.add_child(stop_btn)


func _build_top_right_fps_pill() -> void:
	# Placed directly on the CanvasLayer so FPS remains visible across Main Menu & gameplay.
	var is_mob := MobileUiTheme.is_mobile_ui_active()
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
	if is_mob:
		var fst := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME, 1, 0, 3, Vector2(2, 2))
		fst.content_margin_left = 8
		fst.content_margin_right = 8
		fst.content_margin_top = 4
		fst.content_margin_bottom = 4
		_fps_panel.add_theme_stylebox_override("panel", fst)
	add_child(_fps_panel)

	_fps_label = _make_label("FPS: 60", 14, MobileUiTheme.NEON_LIME if is_mob else Color(0.38, 0.96, 0.72))
	if is_mob:
		_fps_label.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	_fps_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fps_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_fps_panel.add_child(_fps_label)


func _build_top_right_task_card() -> void:
	var is_mob := MobileUiTheme.is_mobile_ui_active()
	_task_panel = _make_glass_panel(Color(0.048, 0.078, 0.112, 0.88))
	_task_panel.anchor_left = 1.0
	_task_panel.anchor_right = 1.0
	_task_panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_task_panel.offset_right = -20
	_task_panel.offset_left = -356
	_task_panel.offset_top = 58 if _fps_visible else 20
	_task_panel.visible = false
	if is_mob:
		var tst := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN, 2, 3, 4, Vector2(4, 4))
		tst.content_margin_left = 12
		tst.content_margin_right = 12
		tst.content_margin_top = 8
		tst.content_margin_bottom = 8
		_task_panel.add_theme_stylebox_override("panel", tst)
	_root.add_child(_task_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_task_panel.add_child(vbox)

	_task_title_lbl = _make_label("", 15, MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.88, 0.42))
	if is_mob:
		_task_title_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_task_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_task_title_lbl)

	_task_step_lbl = _make_label("", 13, MobileUiTheme.CYBER_CYAN if is_mob else Color(0.32, 0.96, 0.72))
	_task_step_lbl.visible = false
	vbox.add_child(_task_step_lbl)

	_task_obj_lbl = _make_label("", 13, MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.92, 0.96, 1.0))
	_task_obj_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_task_obj_lbl)

	_task_tip_lbl = _make_label("", 12, MobileUiTheme.TEXT_SECONDARY if is_mob else Color(0.76, 0.86, 0.94))
	_task_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_task_tip_lbl)

	_task_guided_lbl = _make_label("教练引导中：击球盘亮圈与力度标为参考" if is_mob else "★ 教练引导中：击球盘金圈 & 力度金标为参考", 12, MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.82, 0.24))
	_task_guided_lbl.visible = false
	vbox.add_child(_task_guided_lbl)


func _build_top_left_telemetry() -> void:
	var panel := _make_glass_panel()
	_top_left_panel = panel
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
	var is_mob := MobileUiTheme.is_mobile_ui_active()
	_banner_panel = _make_glass_panel(Color(0.05, 0.08, 0.12, 0.90))
	_banner_panel.anchor_left = 0.5
	_banner_panel.anchor_right = 0.5
	_banner_panel.offset_left = -270
	_banner_panel.offset_right = 270
	_banner_panel.offset_top = 20
	_banner_panel.offset_bottom = 68
	_banner_panel.visible = false
	_banner_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if is_mob:
		var bst := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN, 2, 3, 3, Vector2(4, 4))
		bst.skew = Vector2(0.10, 0.0)
		bst.content_margin_left = 18
		bst.content_margin_right = 18
		bst.content_margin_top = 6
		bst.content_margin_bottom = 6
		_banner_panel.add_theme_stylebox_override("panel", bst)
	_root.add_child(_banner_panel)

	_banner_label = _make_label("", 16 if is_mob else 17, MobileUiTheme.CYBER_CYAN if is_mob else Color(0.32, 0.85, 0.98))
	if is_mob:
		_banner_label.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_banner_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_banner_panel.add_child(_banner_label)


func _build_bottom_left_help() -> void:
	_help_panel = _make_glass_panel()
	_help_panel.anchor_top = 1.0
	_help_panel.anchor_bottom = 1.0
	_help_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_help_panel.offset_left = 20
	_help_panel.offset_right = 338
	_help_panel.offset_bottom = -20
	_help_panel.offset_top = -340
	_root.add_child(_help_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	_help_panel.add_child(vbox)

	vbox.add_child(_make_label("操作说明  (H 隐藏/显示)", 14, Color(0.95, 0.97, 0.99)))
	var help_text := (
		"左键拖动(1) / A D : 瞄准 (+Shift微调)\n"
		+ "左键点拖(2/3) : 指哪打哪直瞄\n"
		+ "右键拖动 / 滚轮 : 自由视角/缩放\n"
		+ "F / 中键 : 按住临时趴台观察\n"
		+ "Tab 瞄准↔俯视 | 1/2/3 视角 | V 镜头\n"
		+ "按住 Space 后拉松手出杆 (右键/Esc取消)\n"
		+ "W / S 调预设力度 | Enter 直接出杆\n"
		+ "按住 E+鼠标 / 盘 / IJKL : 调塞 (C回中)\n"
		+ "Q / Z 或滑块 : 杆角 (3°~65°, 贴库自动抬杆)\n"
		+ "R 重打 | T 回放 | [ ] 倍速\n"
		+ "G 辅助(实战短线/老炮准星/职业盲打/物理透视)\n"
		+ "B 摆球 | M 台呢 | N 切歌 | F10 设置\n"
		+ "F1 开球阵 | F2 切球练 | F3 双球"
	)
	vbox.add_child(_make_label(help_text, 13, Color(0.78, 0.86, 0.92)))


func _build_sandbox_top_bar() -> void:
	_sandbox_panel = _make_glass_panel(Color(0.068, 0.062, 0.038, 0.92))
	_sandbox_panel.name = "SandboxTopBar"
	_sandbox_panel.anchor_left = 0.5
	_sandbox_panel.anchor_right = 0.5
	_sandbox_panel.anchor_top = 0.0
	_sandbox_panel.anchor_bottom = 0.0
	_sandbox_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sandbox_panel.offset_left = -396
	_sandbox_panel.offset_right = 396
	_sandbox_panel.offset_top = 14
	_sandbox_panel.offset_bottom = 60
	_sandbox_panel.visible = false
	var st := _sandbox_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if st != null:
		st.border_color = Color(0.98, 0.78, 0.28, 0.82)
		st.set_border_width_all(1)
		st.set_corner_radius_all(12)
		st.content_margin_left = 14
		st.content_margin_right = 12
		st.content_margin_top = 6
		st.content_margin_bottom = 6
	_root.add_child(_sandbox_panel)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 10)
	_sandbox_panel.add_child(hbox)

	_sandbox_title_lbl = _make_label("◆ 单杆练习沙盒（反复练同一杆）· 连进 0/3", 14, Color(0.98, 0.88, 0.56))
	hbox.add_child(_sandbox_title_lbl)

	var reset_btn := _make_action_button("重摆此杆 (R)", "sandbox_reset_shot")
	hbox.add_child(reset_btn)

	_sandbox_lab_btn = _make_action_button("物理透视: 关", "sandbox_toggle_physics_lab")
	hbox.add_child(_sandbox_lab_btn)

	var exit_btn := _make_action_button("▶ 返回原局", "exit_retry_sandbox")
	var exit_st := StyleBoxFlat.new()
	exit_st.bg_color = Color(0.14, 0.58, 0.42, 0.96)
	exit_st.border_color = Color(0.42, 0.96, 0.72, 0.92)
	exit_st.set_border_width_all(1)
	exit_st.set_corner_radius_all(6)
	exit_st.content_margin_left = 12
	exit_st.content_margin_right = 12
	exit_st.content_margin_top = 4
	exit_st.content_margin_bottom = 4
	exit_btn.add_theme_stylebox_override("normal", exit_st)
	var exit_hv := exit_st.duplicate() as StyleBoxFlat
	exit_hv.bg_color = exit_st.bg_color.lightened(0.12)
	exit_btn.add_theme_stylebox_override("hover", exit_hv)
	exit_btn.add_theme_stylebox_override("pressed", exit_hv)
	exit_btn.add_theme_color_override("font_color", Color(0.98, 1.0, 0.99))
	hbox.add_child(exit_btn)


func _build_post_shot_pill() -> void:
	_post_shot_pill = _make_glass_panel(Color(0.045, 0.075, 0.112, 0.90))
	_post_shot_pill.name = "PostShotQuickPill"
	_post_shot_pill.anchor_left = 0.5
	_post_shot_pill.anchor_right = 0.5
	_post_shot_pill.anchor_top = 1.0
	_post_shot_pill.anchor_bottom = 1.0
	_post_shot_pill.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_post_shot_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_post_shot_pill.offset_left = -146
	_post_shot_pill.offset_right = 146
	_post_shot_pill.offset_bottom = -164
	_post_shot_pill.offset_top = -204
	_post_shot_pill.visible = false
	var st := _post_shot_pill.get_theme_stylebox("panel") as StyleBoxFlat
	if st != null:
		st.border_color = Color(0.32, 0.82, 0.96, 0.66)
		st.set_corner_radius_all(12)
		st.content_margin_left = 10
		st.content_margin_right = 10
		st.content_margin_top = 5
		st.content_margin_bottom = 5
	_root.add_child(_post_shot_pill)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 8)
	_post_shot_pill.add_child(hbox)

	_post_pill_review_btn = _make_action_button("◆ 误差复盘", "toggle_error_review")
	hbox.add_child(_post_pill_review_btn)

	_post_pill_retry_btn = _make_action_button("▶ 沙盒练此杆", "enter_retry_sandbox")
	hbox.add_child(_post_pill_retry_btn)


func _build_aim_stub_hint() -> void:
	_aim_stub_hint_panel = _make_glass_panel(Color(0.095, 0.072, 0.032, 0.86))
	_aim_stub_hint_panel.name = "AimStubHintPill"
	_aim_stub_hint_panel.anchor_left = 0.5
	_aim_stub_hint_panel.anchor_right = 0.5
	_aim_stub_hint_panel.anchor_top = 1.0
	_aim_stub_hint_panel.anchor_bottom = 1.0
	_aim_stub_hint_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_aim_stub_hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_aim_stub_hint_panel.offset_left = -210
	_aim_stub_hint_panel.offset_right = 210
	_aim_stub_hint_panel.offset_bottom = -164
	_aim_stub_hint_panel.offset_top = -194
	_aim_stub_hint_panel.visible = false
	_aim_stub_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := _aim_stub_hint_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if st != null:
		st.border_color = Color(0.96, 0.76, 0.30, 0.62)
		st.set_border_width_all(1)
		st.set_corner_radius_all(12)
		st.content_margin_left = 12
		st.content_margin_right = 12
		st.content_margin_top = 4
		st.content_margin_bottom = 4
	_root.add_child(_aim_stub_hint_panel)

	_aim_stub_hint_lbl = _make_label("", 12, Color(1.0, 0.88, 0.56))
	_aim_stub_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aim_stub_hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_aim_stub_hint_panel.add_child(_aim_stub_hint_lbl)


func _build_analysis_card() -> void:
	var is_mob := MobileUiTheme.is_mobile_ui_active()
	_analysis_panel = _make_glass_panel(Color(0.042, 0.070, 0.106, 0.94))
	_analysis_panel.name = "ShotAnalysisCard"
	_analysis_panel.visible = false
	if is_mob:
		var mst := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN, 2, 3, 4, Vector2(5, 5))
		mst.content_margin_left = 14
		mst.content_margin_right = 14
		mst.content_margin_top = 10
		mst.content_margin_bottom = 10
		_analysis_panel.add_theme_stylebox_override("panel", mst)
	else:
		var st := _analysis_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if st != null:
			st.border_color = Color(0.30, 0.84, 0.98, 0.78)
			st.set_border_width_all(1)
			st.set_corner_radius_all(12)
			st.content_margin_left = 14
			st.content_margin_right = 14
			st.content_margin_top = 10
			st.content_margin_bottom = 10
	_root.add_child(_analysis_panel)
	_layout_analysis_panel()

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	_analysis_panel.add_child(vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	vbox.add_child(hdr)

	if is_mob:
		hdr.add_child(MobileUiTheme.make_icon_rect("info", 16, MobileUiTheme.CYBER_CYAN))
	var title_lbl := _make_label("击球因果复盘" if is_mob else "◆ 击球因果复盘", 15, MobileUiTheme.CYBER_CYAN if is_mob else Color(0.42, 0.94, 1.0))
	if is_mob:
		title_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(title_lbl)

	if is_mob:
		var close_xm := MobileUiTheme.make_icon_button("close", "", "ghost", 13)
		close_xm.focus_mode = Control.FOCUS_NONE
		close_xm.custom_minimum_size = Vector2(30, 28)
		close_xm.pressed.connect(func() -> void: action_requested.emit("toggle_error_review"))
		hdr.add_child(close_xm)
	else:
		var close_x := _make_action_button("×", "toggle_error_review")
		close_x.custom_minimum_size = Vector2(28, 26)
		hdr.add_child(close_x)

	_analysis_headline_lbl = _make_label("", 13, MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.88, 0.44))
	_analysis_headline_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_analysis_headline_lbl.visible = false
	vbox.add_child(_analysis_headline_lbl)

	_analysis_lines_box = VBoxContainer.new()
	_analysis_lines_box.add_theme_constant_override("separation", 4)
	vbox.add_child(_analysis_lines_box)

	_analysis_tip_lbl = _make_label("", 12, MobileUiTheme.SUCCESS_GREEN if is_mob else Color(0.46, 0.96, 0.74))
	_analysis_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_analysis_tip_lbl.visible = false
	vbox.add_child(_analysis_tip_lbl)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_END
	btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(btn_row)

	if is_mob:
		var close_m := MobileUiTheme.make_icon_button("close", "关闭复盘", "dark", 13)
		close_m.focus_mode = Control.FOCUS_NONE
		close_m.pressed.connect(func() -> void: action_requested.emit("toggle_error_review"))
		btn_row.add_child(close_m)

		_analysis_retry_btn = MobileUiTheme.make_icon_button("play", "沙盒练此杆", "lime", 13)
		_analysis_retry_btn.focus_mode = Control.FOCUS_NONE
		_analysis_retry_btn.pressed.connect(func() -> void: action_requested.emit("enter_retry_sandbox"))
		btn_row.add_child(_analysis_retry_btn)
	else:
		var close_btn := _make_action_button("关闭复盘", "toggle_error_review")
		btn_row.add_child(close_btn)

		_analysis_retry_btn = _make_action_button("▶ 沙盒练此杆", "enter_retry_sandbox")
		btn_row.add_child(_analysis_retry_btn)


func _build_bottom_center_power() -> void:
	var panel := _make_glass_panel()
	_bottom_center_panel = panel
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
	btn_row1.add_theme_constant_override("separation", 5)
	vbox.add_child(btn_row1)

	btn_row1.add_child(_make_action_button("出杆", "shoot"))
	_btn_camera = _make_action_button("视角(Tab)", "toggle_camera")
	btn_row1.add_child(_btn_camera)
	_btn_peek_crouch = Button.new()
	_btn_peek_crouch.text = "趴台(F)"
	_btn_peek_crouch.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_peek_crouch.focus_mode = Control.FOCUS_NONE
	_btn_peek_crouch.tooltip_text = "按住临时趴台低机位观察 (F / 鼠标中键)"
	if _ui_font != null:
		_btn_peek_crouch.add_theme_font_override("font", _ui_font)
	_btn_peek_crouch.add_theme_font_size_override("font_size", 13)
	_btn_peek_crouch.button_down.connect(func() -> void:
		_peek_crouch_btn_held = true
		peek_crouch_changed.emit(true)
	)
	_btn_peek_crouch.button_up.connect(func() -> void:
		if _peek_crouch_btn_held:
			_peek_crouch_btn_held = false
			peek_crouch_changed.emit(false)
	)
	btn_row1.add_child(_btn_peek_crouch)
	btn_row1.add_child(_make_action_button("镜头(V)", "cycle_shot_cam"))
	_btn_undo = _make_action_button("重打(R)", "undo")
	btn_row1.add_child(_btn_undo)
	_btn_replay = _make_action_button("回放(T)", "replay")
	btn_row1.add_child(_btn_replay)
	btn_row1.add_child(_make_action_button("减速[", "speed_down"))
	btn_row1.add_child(_make_action_button("加速]", "speed_up"))
	_btn_assist = _make_action_button("辅助(G)", "assist")
	btn_row1.add_child(_btn_assist)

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
	_equipment_btn = _make_action_button("器材", "open_equipment")
	btn_row2.add_child(_equipment_btn)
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

	_btn_glossary = _make_action_button("本关术语", "open_glossary")
	_btn_glossary.visible = false
	btn_row2.add_child(_btn_glossary)

	_btn_stage_select = _make_action_button("课程目录", "stage_select")
	_btn_stage_select.visible = false
	btn_row2.add_child(_btn_stage_select)

	_btn_main_menu = _make_action_button("主菜单", "main_menu")
	btn_row2.add_child(_btn_main_menu)


func _build_bottom_right_strike_pad() -> void:
	var panel := _make_glass_panel()
	_bottom_right_panel = panel
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.offset_right = -20
	panel.offset_left = -290
	panel.offset_bottom = -20
	panel.offset_top = -358
	_root.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 4)
	panel.add_child(vbox)

	var hdr_row := HBoxContainer.new()
	hdr_row.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr_row.add_theme_constant_override("separation", 6)
	vbox.add_child(hdr_row)

	var hdr := _make_label("击球点盘 (青圈=40%)", 14, Color(0.86, 0.93, 0.97))
	hdr.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hdr_row.add_child(hdr)

	_realistic_badge_lbl = _make_label("◆ 拟真出杆", 11, Color(0.42, 0.96, 0.80))
	_realistic_badge_lbl.visible = false
	hdr_row.add_child(_realistic_badge_lbl)

	var pad_center := CenterContainer.new()
	vbox.add_child(pad_center)
	_strike_pad = StrikePad.new()
	_strike_pad.ui_font = _ui_font
	_strike_pad.tip_edited.connect(func(tx: float, ty: float) -> void:
		_refresh_miscue_warning()
		tip_changed.emit(tx, ty)
	)
	pad_center.add_child(_strike_pad)

	_spin_readout = _make_label("塞 X:+0.00   高低 Y:+0.00", 14, Color(0.92, 0.95, 0.98))
	_spin_readout.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_spin_readout)

	_miscue_warn_lbl = _make_label("◆ 越界易滑杆", 12, Color(1.0, 0.44, 0.36))
	_miscue_warn_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_miscue_warn_lbl.visible = false
	vbox.add_child(_miscue_warn_lbl)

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
	return UiFont.get_font()
