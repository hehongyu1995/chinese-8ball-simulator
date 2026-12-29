class_name NeonRushHud
extends CanvasLayer

## Scheme B ("Neon Street · Techwear Arcade") HUD & After-Action Result Layer
## for the 90-second Neon Rush mode.
## Layer 9: sits cleanly above ShotCalloutHud (8) and below MenuController (10).
## 100% mouse/touch pass-through during play; intercepts input only while Result Card is shown.
## Zero Emoji, zero legacy bullet glyphs, zero desktop shortcut hints, 100% Zero-Tofu UiFont.

signal retry_requested()
signal exit_to_menu_requested()

const OVERDRIVE_THRESHOLD_SEC := 10.0
const DELTA_POPUP_LIFETIME_SEC := 1.55
const MAX_ACTIVE_DELTAS := 5

# Active rush HUD runtime state.
var _rush_active: bool = false
var _result_visible: bool = false
var _time_left: float = 90.0
var _score: int = 0
var _display_score: float = 0.0
var _multiplier: float = 1.0
var _streak: int = 0
var _rack_index: int = 1
var _balls_left: int = 15
var _overdrive: bool = false
var _balls_moving: bool = false
var _best_score: int = 0

# Animation accumulators (deterministic in _process for both runtime & headless tests).
var _pulse_time: float = 0.0
var _score_kick: float = 0.0
var _mult_kick: float = 0.0
var _hud_enter_t: float = 1.0
var _result_enter_t: float = 1.0
var _last_delta_text: String = ""
var _last_grade: String = "C"

# Floating time-delta entries: [{panel: PanelContainer, age: float, lane: int}]
var _delta_popups: Array[Dictionary] = []
var _delta_lane_cursor: int = 0

# Top HUD node references.
var _root: Control = null
var _top_anchor: Control = null
var _top_row: HBoxContainer = null
var _timer_pod: PanelContainer = null
var _timer_pod_style: StyleBoxFlat = null
var _timer_pod_mat: ShaderMaterial = null
var _timer_bolt_icon: TextureRect = null
var _timer_label: Label = null
var _paused_badge: PanelContainer = null
var _paused_label: Label = null
var _overdrive_strip: PanelContainer = null
var _overdrive_label: Label = null

var _score_pod: PanelContainer = null
var _score_pod_style: StyleBoxFlat = null
var _score_pod_mat: ShaderMaterial = null
var _score_value_label: Label = null
var _best_tag_label: Label = null
var _mult_badge: PanelContainer = null
var _mult_badge_style: StyleBoxFlat = null
var _mult_label: Label = null
var _rack_balls_label: Label = null
var _streak_chip: PanelContainer = null
var _streak_chip_label: Label = null
var _delta_anchor: Control = null

# Result overlay node references.
var _result_scrim: ColorRect = null
var _result_center: CenterContainer = null
var _result_card: PanelContainer = null
var _result_card_style: StyleBoxFlat = null
var _result_card_mat: ShaderMaterial = null
var _result_title_label: Label = null
var _result_duration_label: Label = null
var _result_new_best_pill: PanelContainer = null
var _result_grade_stamp: _GradeStampControl = null
var _result_score_label: Label = null
var _result_best_label: Label = null
var _kpi_pots_val: Label = null
var _kpi_racks_val: Label = null
var _kpi_streak_val: Label = null
var _kpi_time_val: Label = null
var _retry_btn: Button = null
var _exit_btn: Button = null


## Custom-drawn skewed neon grade stamp for S+ / S / A / B / C ranks.
class _GradeStampControl extends Control:
	var grade_text: String = "S+"
	var caption_text: String = "霓虹主宰"
	var accent_color: Color = MobileUiTheme.NEON_LIME
	var glow_color: Color = MobileUiTheme.CYBER_CYAN
	var pulse_phase: float = 0.0
	var is_top_tier: bool = true

	func _init() -> void:
		custom_minimum_size = Vector2(158, 126)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var sz := size
		if sz.x < 40.0 or sz.y < 40.0:
			return
		var skew := 14.0
		var pad := 6.0
		var w := sz.x - pad * 2.0 - skew
		var h := sz.y - pad * 2.0
		var x := pad
		var y := pad

		var pulse := 0.86 + 0.14 * sin(pulse_phase * 5.2)

		# 1. Hard comic drop shadow.
		draw_colored_polygon(
			_skew_rect(x + 5.0, y + 5.0, w, h, skew),
			Color(0.0, 0.0, 0.0, 0.88)
		)

		# 2. Outer electric halo for S+ / S / A.
		if is_top_tier:
			draw_colored_polygon(
				_skew_rect(x - 3.0, y - 3.0, w + 6.0, h + 6.0, skew),
				Color(glow_color.r, glow_color.g, glow_color.b, 0.34 * pulse)
			)

		# 3. Slanted carbon chassis.
		draw_colored_polygon(
			_skew_rect(x, y, w, h, skew),
			MobileUiTheme.BG_VOID
		)

		# 4. Left diagonal neon accent stripe & top speed bar.
		draw_colored_polygon(
			_skew_rect(x, y, 7.0, h, skew),
			accent_color
		)
		draw_colored_polygon(
			_skew_rect(x, y, w, 4.0, skew),
			accent_color
		)

		# 5. Crisp skewed wireframe border.
		var frame := _skew_rect(x, y, w, h, skew)
		frame.append(frame[0])
		draw_polyline(frame, accent_color, 2.5, true)

		# 6. Oversized display-italic grade glyph with double outline/shadow.
		var display_font := MobileUiTheme.get_display_italic_font()
		var grade_fs := 58 if grade_text.length() <= 2 else 48
		var g_sz := display_font.get_string_size(grade_text, HORIZONTAL_ALIGNMENT_LEFT, -1, grade_fs)
		var gx := x + skew * 0.52 + (w - g_sz.x) * 0.5
		var gy := y + h * 0.58 + g_sz.y * 0.14

		if is_top_tier:
			draw_string(
				display_font,
				Vector2(gx + 3.0, gy + 3.0),
				grade_text,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				grade_fs,
				Color(glow_color.r, glow_color.g, glow_color.b, 0.48 * pulse)
			)
		draw_string(
			display_font,
			Vector2(gx + 2.0, gy + 2.0),
			grade_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			grade_fs,
			Color(0.0, 0.0, 0.0, 0.90)
		)
		draw_string(
			display_font,
			Vector2(gx, gy),
			grade_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			grade_fs,
			accent_color
		)

		# 7. Bottom rank caption inside stamp.
		var bold_font := MobileUiTheme.get_bold_font()
		var cap_fs := 12
		var c_sz := bold_font.get_string_size(caption_text, HORIZONTAL_ALIGNMENT_LEFT, -1, cap_fs)
		var cx := x + skew * 0.25 + (w - c_sz.x) * 0.5
		var cy := y + h - 10.0
		draw_string(
			bold_font,
			Vector2(cx, cy),
			caption_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			cap_fs,
			MobileUiTheme.TEXT_SECONDARY
		)

	func _skew_rect(x: float, y: float, w: float, h: float, skew: float) -> PackedVector2Array:
		return PackedVector2Array([
			Vector2(x + skew, y),
			Vector2(x + w + skew, y),
			Vector2(x + w, y + h),
			Vector2(x, y + h),
		])


func _init() -> void:
	layer = 9


func _ready() -> void:
	_build_ui()
	if _top_anchor != null:
		_top_anchor.visible = _rush_active
	_apply_hud_visuals()


func set_rush_active(active: bool) -> void:
	var was_active := _rush_active
	_rush_active = active
	if _top_anchor != null:
		_top_anchor.visible = active
	if not active:
		hide_rush_result()
		_clear_delta_popups()
		_hud_enter_t = 1.0
	elif not was_active:
		_hud_enter_t = 0.0
		_apply_hud_visuals()


func is_rush_active() -> bool:
	return _rush_active


func is_result_visible() -> bool:
	return _result_visible


func get_active_delta_count() -> int:
	return _delta_popups.size()


func get_last_delta_text() -> String:
	return _last_delta_text


func get_last_grade() -> String:
	return _last_grade


func update_rush_state(state: Dictionary) -> void:
	if state == null:
		return
	var prev_score := _score
	var prev_mult := _multiplier

	_time_left = maxf(0.0, float(state.get("time_left", _time_left)))
	_score = maxi(0, int(state.get("score", _score)))
	_multiplier = maxf(1.0, float(state.get("multiplier", _multiplier)))
	_streak = maxi(0, int(state.get("streak", _streak)))
	_rack_index = maxi(1, int(state.get("rack_index", _rack_index)))
	_balls_left = maxi(0, int(state.get("balls_left", _balls_left)))
	_balls_moving = bool(state.get("balls_moving", _balls_moving))
	_best_score = maxi(0, int(state.get("best_score", _best_score)))

	if state.has("overdrive"):
		_overdrive = bool(state.get("overdrive", false))
	else:
		_overdrive = (_time_left > 0.0 and _time_left <= OVERDRIVE_THRESHOLD_SEC)

	if _score > prev_score:
		_score_kick = 1.0
	elif _score < prev_score:
		_display_score = float(_score)

	if absf(_multiplier - prev_mult) > 0.05:
		_mult_kick = 1.0

	_apply_hud_visuals()


func show_time_delta(delta_sec: float, reason: String = "") -> void:
	if _delta_anchor == null or is_zero_approx(delta_sec):
		return

	# Cap concurrent floating chips to stay crisp and lightweight on mobile.
	while _delta_popups.size() >= MAX_ACTIVE_DELTAS:
		var oldest: Dictionary = _delta_popups.pop_front()
		var old_node: Control = oldest.get("panel", null) as Control
		if old_node != null and is_instance_valid(old_node):
			old_node.queue_free()

	var clean_reason := MobileUiTheme.sanitize_mobile_text(reason)
	var sign_prefix := "+" if delta_sec > 0.0 else "-"
	var abs_s := absf(delta_sec)
	var num_str := "%s%.1fs" % [sign_prefix, abs_s]
	var full_txt := ("%s %s" % [num_str, clean_reason]) if not clean_reason.is_empty() else num_str
	_last_delta_text = full_txt

	var bg_col: Color
	var fg_col: Color
	var border_col: Color
	var icon_name: String = "bolt"

	if delta_sec < 0.0:
		bg_col = MobileUiTheme.HOT_MAGENTA
		fg_col = MobileUiTheme.TEXT_PRIMARY
		border_col = Color("FFA6C8")
		icon_name = "close"
	elif delta_sec >= 8.0:
		bg_col = MobileUiTheme.CYBER_CYAN
		fg_col = MobileUiTheme.TEXT_DARK
		border_col = Color("C4FAFF")
		icon_name = "flame"
	else:
		bg_col = MobileUiTheme.NEON_LIME
		fg_col = MobileUiTheme.TEXT_DARK
		border_col = Color("F5FFC4")
		icon_name = "bolt"

	var chip := PanelContainer.new()
	chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := MobileUiTheme.make_skew_tag_style(bg_col, border_col)
	sb.content_margin_left = 10
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	chip.add_theme_stylebox_override("panel", sb)

	var hb := HBoxContainer.new()
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_theme_constant_override("separation", 5)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	chip.add_child(hb)

	var ic := MobileUiTheme.make_icon_rect(icon_name, 14, fg_col)
	hb.add_child(ic)

	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = full_txt
	lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", fg_col)
	hb.add_child(lbl)

	var lane := _delta_lane_cursor % 3
	_delta_lane_cursor += 1
	chip.position = Vector2(0.0, float(lane) * 28.0)
	chip.scale = Vector2(0.76, 0.76)
	_delta_anchor.add_child(chip)

	_delta_popups.append({
		"panel": chip,
		"age": 0.0,
		"lane": lane,
	})


func show_rush_result(summary: Dictionary) -> void:
	if _result_scrim == null or summary == null:
		return

	var final_score := maxi(0, int(summary.get("score", _score)))
	var grade := str(summary.get("grade", "C")).strip_edges().to_upper()
	if grade not in ["S+", "S", "A", "B", "C"]:
		grade = "C"
	_last_grade = grade

	var pots := maxi(0, int(summary.get("pots", 0)))
	var racks_cleared := maxi(0, int(summary.get("racks_cleared", 0)))
	var best_streak := maxi(0, int(summary.get("best_streak", 0)))
	var is_new_best := bool(summary.get("is_new_best", false))
	var best_score := maxi(final_score if is_new_best else 0, int(summary.get("best_score", _best_score)))
	var duration_played := maxf(0.0, float(summary.get("duration_played", 90.0)))

	var grade_accent := _get_grade_color(grade)
	var grade_glow := _get_grade_glow(grade)
	var grade_caption := _get_grade_caption(grade)
	var is_top_tier := (grade == "S+" or grade == "S" or grade == "A")

	# Update card border, top accent strip, and street surface sheen to match rank color!
	if _result_card_style != null:
		_result_card_style.border_color = grade_accent
	if _result_card_mat != null:
		_result_card_mat.set_shader_parameter("sheen_color", Color(grade_accent.r, grade_accent.g, grade_accent.b, 1.0))
		_result_card_mat.set_shader_parameter("top_glow_color", Color(grade_accent.r, grade_accent.g, grade_accent.b, 1.0))

	if _result_grade_stamp != null:
		_result_grade_stamp.grade_text = grade
		_result_grade_stamp.caption_text = grade_caption
		_result_grade_stamp.accent_color = grade_accent
		_result_grade_stamp.glow_color = grade_glow
		_result_grade_stamp.is_top_tier = is_top_tier
		_result_grade_stamp.queue_redraw()

	if _result_score_label != null:
		_result_score_label.text = _format_comma_int(final_score)
		_result_score_label.add_theme_color_override("font_color", grade_accent if is_top_tier else MobileUiTheme.TEXT_PRIMARY)

	if _result_best_label != null:
		_result_best_label.text = "历史最佳  %s" % _format_comma_int(best_score)

	if _result_new_best_pill != null:
		_result_new_best_pill.visible = is_new_best

	if _result_duration_label != null:
		_result_duration_label.text = "用时 %s" % _format_mm_ss(duration_played)

	if _kpi_pots_val != null:
		_kpi_pots_val.text = "%d 球" % pots
	if _kpi_racks_val != null:
		_kpi_racks_val.text = "%d 桌" % racks_cleared
	if _kpi_streak_val != null:
		_kpi_streak_val.text = "%d 连" % best_streak
	if _kpi_time_val != null:
		_kpi_time_val.text = _format_mm_ss(duration_played)

	_result_visible = true
	_result_enter_t = 0.0
	_result_scrim.visible = true
	_result_scrim.modulate = Color(1.0, 1.0, 1.0, 0.0)
	if _result_card != null:
		_result_card.pivot_offset = _result_card.size * 0.5
		_result_card.scale = Vector2(0.86, 0.86)


func hide_rush_result() -> void:
	_result_visible = false
	_result_enter_t = 1.0
	if _result_scrim != null:
		_result_scrim.visible = false
		_result_scrim.modulate = Color(1.0, 1.0, 1.0, 1.0)
	if _result_card != null:
		_result_card.scale = Vector2.ONE


func collect_all_ui_texts() -> PackedStringArray:
	var out := PackedStringArray()
	if _root != null:
		_collect_label_texts(_root, out)
	# Also include dynamic text templates so font coverage audits verify all branches.
	var templates := [
		"01:24.6",
		"PAUSED",
		"OVERDRIVE ×1.5",
		"×1.0",
		"×5.0 MAX",
		"第 1 桌 · 余 15 球",
		"3 连杆",
		"历史最佳 12,450",
		"新纪录",
		"+3.0s 进球",
		"+10.0s 清台狂潮",
		"-5.0s 犯规",
		"霓虹极速清台 · 战报",
		"S+ S A B C",
		"霓虹主宰 街头王牌 极速猎手 稳健清台 初试锋芒",
		"总进球 清台桌数 最高连杆 总耗时",
		"再来一局 返回大厅",
	]
	for t in templates:
		out.append(t)
	return out


func _process(delta: float) -> void:
	var dt := clampf(delta, 0.0001, 0.1)
	_pulse_time += dt

	if _rush_active:
		# Smooth entrance slide/fade for top dock.
		if _hud_enter_t < 1.0 and _top_anchor != null:
			_hud_enter_t = minf(1.0, _hud_enter_t + dt / 0.24)
			var ease_out := 1.0 - pow(1.0 - _hud_enter_t, 3.0)
			_top_anchor.modulate.a = ease_out
			_top_anchor.offset_top = lerpf(-22.0, 10.0, ease_out)

		# Smooth rolling score counter.
		if absf(_display_score - float(_score)) > 0.5:
			_display_score = lerpf(_display_score, float(_score), 1.0 - exp(-12.0 * dt))
			if absf(_display_score - float(_score)) <= 1.0:
				_display_score = float(_score)
			if _score_value_label != null:
				_score_value_label.text = _format_comma_int(int(round(_display_score)))

		if _score_kick > 0.001:
			_score_kick = maxf(0.0, _score_kick - dt * 4.2)
			if _score_value_label != null:
				var s := 1.0 + 0.12 * _score_kick
				_score_value_label.pivot_offset = _score_value_label.size * 0.5
				_score_value_label.scale = Vector2(s, s)

		if _mult_kick > 0.001:
			_mult_kick = maxf(0.0, _mult_kick - dt * 4.5)
			if _mult_badge != null:
				var ms := 1.0 + 0.14 * _mult_kick
				_mult_badge.pivot_offset = _mult_badge.size * 0.5
				_mult_badge.scale = Vector2(ms, ms)

		# Breathing visuals for PAUSED and OVERDRIVE states.
		if _balls_moving and _paused_badge != null and _paused_badge.visible:
			var pause_breath := 0.58 + 0.42 * (0.5 + 0.5 * sin(_pulse_time * 4.2))
			_paused_badge.modulate.a = pause_breath

		if _overdrive:
			var flash := 0.5 + 0.5 * sin(_pulse_time * 10.5)
			var od_col := MobileUiTheme.HOT_MAGENTA.lerp(MobileUiTheme.STREET_ORANGE, flash)
			if _timer_pod_style != null:
				_timer_pod_style.border_color = od_col
			if _timer_label != null:
				_timer_label.add_theme_color_override("font_color", od_col.lerp(Color.WHITE, 0.20 * flash))
			if _timer_bolt_icon != null:
				_timer_bolt_icon.modulate = od_col
			if _overdrive_strip != null:
				_overdrive_strip.modulate.a = 0.84 + 0.16 * flash

	# Animate floating time-delta popups.
	if not _delta_popups.is_empty():
		var kept: Array[Dictionary] = []
		for entry in _delta_popups:
			var chip: Control = entry.get("panel", null) as Control
			if chip == null or not is_instance_valid(chip):
				continue
			var age := float(entry.get("age", 0.0)) + dt
			entry["age"] = age
			if age >= DELTA_POPUP_LIFETIME_SEC:
				chip.queue_free()
				continue
			var lane := int(entry.get("lane", 0))
			var base_y := float(lane) * 28.0
			var rise := lerpf(0.0, -34.0, clampf(age / DELTA_POPUP_LIFETIME_SEC, 0.0, 1.0))
			var pop_s := 1.0
			if age < 0.14:
				var u := age / 0.14
				pop_s = lerpf(0.72, 1.10, 1.0 - pow(1.0 - u, 3.0))
			elif age < 0.26:
				var u := (age - 0.14) / 0.12
				pop_s = lerpf(1.10, 1.0, u)
			var alpha := 1.0
			if age > 1.12:
				alpha = clampf(1.0 - (age - 1.12) / (DELTA_POPUP_LIFETIME_SEC - 1.12), 0.0, 1.0)
			chip.position = Vector2(0.0, base_y + rise)
			chip.scale = Vector2(pop_s, pop_s)
			chip.modulate.a = alpha
			kept.append(entry)
		_delta_popups = kept

	# Animate result modal entrance & top-tier stamp electric pulse.
	if _result_visible:
		if _result_enter_t < 1.0:
			_result_enter_t = minf(1.0, _result_enter_t + dt / 0.26)
			var ease_p := 1.0 - pow(1.0 - _result_enter_t, 3.0)
			if _result_scrim != null:
				_result_scrim.modulate.a = ease_p
			if _result_card != null:
				_result_card.pivot_offset = _result_card.size * 0.5
				var sc := lerpf(0.88, 1.0, ease_p)
				_result_card.scale = Vector2(sc, sc)
		if _result_grade_stamp != null and _result_grade_stamp.is_top_tier:
			_result_grade_stamp.pulse_phase = _pulse_time
			_result_grade_stamp.queue_redraw()


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "NeonRushRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_top_hud()
	_build_result_overlay()
	_apply_hud_visuals()


func _build_top_hud() -> void:
	# Centered top container holding timer pod + score/multiplier pod + floating delta anchor.
	_top_anchor = Control.new()
	_top_anchor.name = "TopRushDock"
	_top_anchor.anchor_left = 0.5
	_top_anchor.anchor_right = 0.5
	_top_anchor.anchor_top = 0.0
	_top_anchor.anchor_bottom = 0.0
	_top_anchor.offset_left = -290.0
	_top_anchor.offset_right = 290.0
	_top_anchor.offset_top = 10.0
	_top_anchor.offset_bottom = 96.0
	_top_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_top_anchor)

	var dock_vb := VBoxContainer.new()
	dock_vb.name = "DockVBox"
	dock_vb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dock_vb.alignment = BoxContainer.ALIGNMENT_BEGIN
	dock_vb.add_theme_constant_override("separation", 4)
	dock_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_top_anchor.add_child(dock_vb)

	_top_row = HBoxContainer.new()
	_top_row.name = "TopPodRow"
	_top_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_top_row.add_theme_constant_override("separation", 10)
	_top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock_vb.add_child(_top_row)

	# --- 1. Slanted Techwear Countdown Pod ---
	_timer_pod = PanelContainer.new()
	_timer_pod.name = "TimerPod"
	_timer_pod.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer_pod_style = MobileUiTheme.make_panel_style(
		Color(MobileUiTheme.BG_PANEL.r, MobileUiTheme.BG_PANEL.g, MobileUiTheme.BG_PANEL.b, 0.94),
		MobileUiTheme.NEON_LIME,
		2,
		3,
		4,
		Vector2(4, 4)
	)
	_timer_pod_style.skew = Vector2(0.14, 0.0)
	_timer_pod_style.content_margin_left = 14
	_timer_pod_style.content_margin_right = 16
	_timer_pod_style.content_margin_top = 6
	_timer_pod_style.content_margin_bottom = 6
	_timer_pod.add_theme_stylebox_override("panel", _timer_pod_style)
	_timer_pod_mat = MobileUiTheme.create_street_panel_material(MobileUiTheme.NEON_LIME, 0.055, 0.04, 0.16, 0.28, 0.10)
	_timer_pod.material = _timer_pod_mat
	_timer_pod.resized.connect(func() -> void:
		if _timer_pod_mat != null:
			_timer_pod_mat.set_shader_parameter("panel_size", _timer_pod.size)
	)
	_top_row.add_child(_timer_pod)

	var timer_hb := HBoxContainer.new()
	timer_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	timer_hb.add_theme_constant_override("separation", 8)
	timer_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_timer_pod.add_child(timer_hb)

	_timer_bolt_icon = MobileUiTheme.make_icon_rect("bolt", 22, MobileUiTheme.NEON_LIME)
	timer_hb.add_child(_timer_bolt_icon)

	_timer_label = Label.new()
	_timer_label.name = "TimerLabel"
	_timer_label.text = "01:30.0"
	_timer_label.custom_minimum_size = Vector2(114, 0)
	_timer_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer_label.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_timer_label.add_theme_font_size_override("font_size", 28)
	_timer_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	_timer_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	timer_hb.add_child(_timer_label)

	# Soft breathing PAUSED indicator when balls are rolling (timer frozen).
	_paused_badge = PanelContainer.new()
	_paused_badge.name = "PausedBadge"
	_paused_badge.visible = false
	_paused_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var paused_sb := MobileUiTheme.make_skew_tag_style(Color("1B2436"), MobileUiTheme.CYBER_CYAN)
	paused_sb.border_width_left = 1
	paused_sb.border_width_right = 1
	paused_sb.border_width_top = 1
	paused_sb.border_width_bottom = 1
	paused_sb.shadow_size = 0
	paused_sb.content_margin_left = 7
	paused_sb.content_margin_right = 7
	paused_sb.content_margin_top = 2
	paused_sb.content_margin_bottom = 2
	_paused_badge.add_theme_stylebox_override("panel", paused_sb)
	timer_hb.add_child(_paused_badge)

	_paused_label = Label.new()
	_paused_label.text = "PAUSED"
	_paused_label.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_paused_label.add_theme_font_size_override("font_size", 11)
	_paused_label.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN)
	_paused_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_paused_badge.add_child(_paused_label)

	# --- 2. Right-Side Score, Multiplier & Rack Counter Pod ---
	_score_pod = PanelContainer.new()
	_score_pod.name = "ScorePod"
	_score_pod.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_pod_style = MobileUiTheme.make_panel_style(
		Color(MobileUiTheme.BG_CARD.r, MobileUiTheme.BG_CARD.g, MobileUiTheme.BG_CARD.b, 0.92),
		MobileUiTheme.BORDER_STRONG,
		2,
		3,
		4,
		Vector2(4, 4)
	)
	_score_pod_style.skew = Vector2(0.10, 0.0)
	_score_pod_style.content_margin_left = 12
	_score_pod_style.content_margin_right = 14
	_score_pod_style.content_margin_top = 5
	_score_pod_style.content_margin_bottom = 5
	_score_pod.add_theme_stylebox_override("panel", _score_pod_style)
	_score_pod_mat = MobileUiTheme.create_street_panel_material(MobileUiTheme.CYBER_CYAN, 0.04, 0.03, 0.10, 0.18, 0.06)
	_score_pod.material = _score_pod_mat
	_score_pod.resized.connect(func() -> void:
		if _score_pod_mat != null:
			_score_pod_mat.set_shader_parameter("panel_size", _score_pod.size)
	)
	_top_row.add_child(_score_pod)

	var score_hb := HBoxContainer.new()
	score_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	score_hb.add_theme_constant_override("separation", 10)
	score_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score_pod.add_child(score_hb)

	# Score + Best vertical stack.
	var score_vb := VBoxContainer.new()
	score_vb.add_theme_constant_override("separation", 0)
	score_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_hb.add_child(score_vb)

	_score_value_label = Label.new()
	_score_value_label.name = "ScoreValueLabel"
	_score_value_label.text = "0"
	_score_value_label.custom_minimum_size = Vector2(86, 0)
	_score_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_score_value_label.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_score_value_label.add_theme_font_size_override("font_size", 23)
	_score_value_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	_score_value_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_vb.add_child(_score_value_label)

	_best_tag_label = Label.new()
	_best_tag_label.name = "BestTagLabel"
	_best_tag_label.text = "第 1 桌 · 余 15 球"
	_best_tag_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_best_tag_label.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_best_tag_label.add_theme_font_size_override("font_size", 11)
	_best_tag_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_MUTED)
	_best_tag_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	score_vb.add_child(_best_tag_label)

	# Multiplier slanted energy block (x1.0 -> x5.0 MAX).
	_mult_badge = PanelContainer.new()
	_mult_badge.name = "MultiplierBadge"
	_mult_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mult_badge_style = MobileUiTheme.make_skew_tag_style(MobileUiTheme.BG_ELEVATED, MobileUiTheme.CYBER_CYAN)
	_mult_badge_style.content_margin_left = 9
	_mult_badge_style.content_margin_right = 10
	_mult_badge_style.content_margin_top = 4
	_mult_badge_style.content_margin_bottom = 4
	_mult_badge.add_theme_stylebox_override("panel", _mult_badge_style)
	score_hb.add_child(_mult_badge)

	_mult_label = Label.new()
	_mult_label.name = "MultiplierLabel"
	_mult_label.text = "×1.0"
	_mult_label.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_mult_label.add_theme_font_size_override("font_size", 17)
	_mult_label.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN)
	_mult_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mult_badge.add_child(_mult_label)

	# --- 3. Sub-Row: Overdrive ×1.5 Warning Strip + Rack/Streak Micro-Chips ---
	var sub_row := HBoxContainer.new()
	sub_row.name = "SubMetaRow"
	sub_row.alignment = BoxContainer.ALIGNMENT_CENTER
	sub_row.add_theme_constant_override("separation", 8)
	sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dock_vb.add_child(sub_row)

	_overdrive_strip = PanelContainer.new()
	_overdrive_strip.name = "OverdriveStrip"
	_overdrive_strip.visible = false
	_overdrive_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var od_sb := MobileUiTheme.make_skew_tag_style(MobileUiTheme.HOT_MAGENTA, Color("FFB3CE"))
	od_sb.content_margin_left = 10
	od_sb.content_margin_right = 10
	od_sb.content_margin_top = 2
	od_sb.content_margin_bottom = 2
	_overdrive_strip.add_theme_stylebox_override("panel", od_sb)
	sub_row.add_child(_overdrive_strip)

	var od_hb := HBoxContainer.new()
	od_hb.add_theme_constant_override("separation", 5)
	od_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	od_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overdrive_strip.add_child(od_hb)
	od_hb.add_child(MobileUiTheme.make_icon_rect("flame", 13, MobileUiTheme.TEXT_PRIMARY))

	_overdrive_label = Label.new()
	_overdrive_label.text = "OVERDRIVE ×1.5"
	_overdrive_label.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_overdrive_label.add_theme_font_size_override("font_size", 12)
	_overdrive_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	_overdrive_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	od_hb.add_child(_overdrive_label)

	var rack_pill := PanelContainer.new()
	rack_pill.name = "RackMetaPill"
	rack_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rack_sb := MobileUiTheme.make_panel_style(
		Color(MobileUiTheme.BG_VOID.r, MobileUiTheme.BG_VOID.g, MobileUiTheme.BG_VOID.b, 0.80),
		MobileUiTheme.BORDER_SUBTLE,
		1,
		0,
		3,
		Vector2.ZERO
	)
	rack_sb.skew = Vector2(0.12, 0.0)
	rack_sb.content_margin_left = 9
	rack_sb.content_margin_right = 9
	rack_sb.content_margin_top = 2
	rack_sb.content_margin_bottom = 2
	rack_pill.add_theme_stylebox_override("panel", rack_sb)
	sub_row.add_child(rack_pill)

	_rack_balls_label = Label.new()
	_rack_balls_label.name = "RackBallsLabel"
	_rack_balls_label.text = "第 1 桌 · 余 15 球"
	_rack_balls_label.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_rack_balls_label.add_theme_font_size_override("font_size", 11)
	_rack_balls_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	_rack_balls_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rack_pill.add_child(_rack_balls_label)

	_streak_chip = PanelContainer.new()
	_streak_chip.name = "StreakChip"
	_streak_chip.visible = false
	_streak_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st_sb := MobileUiTheme.make_skew_tag_style(MobileUiTheme.STREET_ORANGE, Color("FFC2AD"))
	st_sb.shadow_size = 0
	st_sb.content_margin_left = 8
	st_sb.content_margin_right = 9
	st_sb.content_margin_top = 2
	st_sb.content_margin_bottom = 2
	_streak_chip.add_theme_stylebox_override("panel", st_sb)
	sub_row.add_child(_streak_chip)

	_streak_chip_label = Label.new()
	_streak_chip_label.text = "2 连杆"
	_streak_chip_label.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_streak_chip_label.add_theme_font_size_override("font_size", 11)
	_streak_chip_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	_streak_chip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_streak_chip.add_child(_streak_chip_label)

	# --- 4. Floating Time-Delta Anchor (to the right of the top dock) ---
	_delta_anchor = Control.new()
	_delta_anchor.name = "TimeDeltaAnchor"
	_delta_anchor.anchor_left = 0.5
	_delta_anchor.anchor_right = 0.5
	_delta_anchor.anchor_top = 0.0
	_delta_anchor.anchor_bottom = 0.0
	_delta_anchor.offset_left = 258.0
	_delta_anchor.offset_right = 490.0
	_delta_anchor.offset_top = 18.0
	_delta_anchor.offset_bottom = 140.0
	_delta_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_delta_anchor)


func _build_result_overlay() -> void:
	_result_scrim = ColorRect.new()
	_result_scrim.name = "RushResultScrim"
	_result_scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_scrim.color = MobileUiTheme.SCRIM_MODAL
	_result_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_result_scrim.visible = false
	_root.add_child(_result_scrim)

	_result_center = CenterContainer.new()
	_result_center.name = "RushResultCenter"
	_result_center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result_scrim.add_child(_result_center)

	_result_card = PanelContainer.new()
	_result_card.name = "RushResultCard"
	_result_card.custom_minimum_size = Vector2(588, 392)
	_result_card_style = MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_PANEL,
		MobileUiTheme.NEON_LIME,
		2,
		5,
		4,
		Vector2(6, 6)
	)
	_result_card_style.content_margin_left = 22
	_result_card_style.content_margin_right = 22
	_result_card_style.content_margin_top = 18
	_result_card_style.content_margin_bottom = 18
	_result_card.add_theme_stylebox_override("panel", _result_card_style)
	_result_card_mat = MobileUiTheme.create_street_panel_material(MobileUiTheme.NEON_LIME, 0.05, 0.04, 0.18, 0.24, 0.11)
	_result_card.material = _result_card_mat
	_result_card.resized.connect(func() -> void:
		if _result_card_mat != null:
			_result_card_mat.set_shader_parameter("panel_size", _result_card.size)
	)
	_result_center.add_child(_result_card)

	var card_vb := VBoxContainer.new()
	card_vb.add_theme_constant_override("separation", 14)
	_result_card.add_child(card_vb)

	# 1. Header Strip: Mode title + New Best pill + Elapsed time.
	var hdr := HBoxContainer.new()
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	hdr.add_theme_constant_override("separation", 10)
	card_vb.add_child(hdr)

	hdr.add_child(MobileUiTheme.make_icon_rect("bolt", 22, MobileUiTheme.NEON_LIME))

	_result_title_label = Label.new()
	_result_title_label.text = "霓虹极速清台 · 战报"
	_result_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_result_title_label.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_result_title_label.add_theme_font_size_override("font_size", 21)
	_result_title_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	hdr.add_child(_result_title_label)

	_result_new_best_pill = MobileUiTheme.make_badge_pill("新纪录", MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK, "trophy")
	_result_new_best_pill.visible = false
	hdr.add_child(_result_new_best_pill)

	_result_duration_label = Label.new()
	_result_duration_label.text = "用时 01:30"
	_result_duration_label.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	_result_duration_label.add_theme_font_size_override("font_size", 13)
	_result_duration_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	hdr.add_child(_result_duration_label)

	# Crisp hairline divider.
	var sep := ColorRect.new()
	sep.custom_minimum_size = Vector2(0, 2)
	sep.color = MobileUiTheme.BORDER_SUBTLE
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card_vb.add_child(sep)

	# 2. Hero Showcase Row: Giant Skewed Neon Grade Stamp + Score Showcase.
	var hero := HBoxContainer.new()
	hero.alignment = BoxContainer.ALIGNMENT_CENTER
	hero.add_theme_constant_override("separation", 20)
	card_vb.add_child(hero)

	_result_grade_stamp = _GradeStampControl.new()
	_result_grade_stamp.name = "GradeStamp"
	hero.add_child(_result_grade_stamp)

	var score_hero_vb := VBoxContainer.new()
	score_hero_vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_hero_vb.alignment = BoxContainer.ALIGNMENT_CENTER
	score_hero_vb.add_theme_constant_override("separation", 4)
	hero.add_child(score_hero_vb)

	var score_kicker := Label.new()
	score_kicker.text = "最终战绩得分"
	score_kicker.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	score_kicker.add_theme_font_size_override("font_size", 13)
	score_kicker.add_theme_color_override("font_color", MobileUiTheme.TEXT_MUTED)
	score_hero_vb.add_child(score_kicker)

	_result_score_label = Label.new()
	_result_score_label.name = "ResultScoreLabel"
	_result_score_label.text = "0"
	_result_score_label.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_result_score_label.add_theme_font_size_override("font_size", 46)
	_result_score_label.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME)
	score_hero_vb.add_child(_result_score_label)

	_result_best_label = Label.new()
	_result_best_label.name = "ResultBestLabel"
	_result_best_label.text = "历史最佳  0"
	_result_best_label.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	_result_best_label.add_theme_font_size_override("font_size", 14)
	_result_best_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	score_hero_vb.add_child(_result_best_label)

	# 3. Four-Cell Skewed KPI Strip.
	var kpi_row := HBoxContainer.new()
	kpi_row.name = "ResultKpiRow"
	kpi_row.add_theme_constant_override("separation", 10)
	card_vb.add_child(kpi_row)

	_kpi_pots_val = _make_kpi_cell(kpi_row, "target", "总进球", "0 球", MobileUiTheme.CYBER_CYAN)
	_kpi_racks_val = _make_kpi_cell(kpi_row, "trophy", "清台桌数", "0 桌", MobileUiTheme.NEON_LIME)
	_kpi_streak_val = _make_kpi_cell(kpi_row, "flame", "最高连杆", "0 连", MobileUiTheme.STREET_ORANGE)
	_kpi_time_val = _make_kpi_cell(kpi_row, "bolt", "总耗时", "01:30", MobileUiTheme.TEXT_PRIMARY)

	# 4. Action CTA Row: Neon Lime Primary + Carbon Secondary.
	var cta_row := HBoxContainer.new()
	cta_row.name = "ResultCtaRow"
	cta_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cta_row.add_theme_constant_override("separation", 14)
	card_vb.add_child(cta_row)

	_retry_btn = MobileUiTheme.make_icon_button("play", "再来一局", "lime", 18)
	_retry_btn.name = "RetryButton"
	_retry_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_retry_btn.custom_minimum_size = Vector2(0, 48)
	_retry_btn.pressed.connect(func() -> void:
		hide_rush_result()
		retry_requested.emit()
	)
	cta_row.add_child(_retry_btn)

	_exit_btn = MobileUiTheme.make_icon_button("menu", "返回大厅", "dark", 16)
	_exit_btn.name = "ExitButton"
	_exit_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_exit_btn.custom_minimum_size = Vector2(0, 48)
	_exit_btn.pressed.connect(func() -> void:
		hide_rush_result()
		exit_to_menu_requested.emit()
	)
	cta_row.add_child(_exit_btn)


func _make_kpi_cell(parent: HBoxContainer, icon_name: String, title_txt: String, init_val: String, accent: Color) -> Label:
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_CARD,
		MobileUiTheme.BORDER_SUBTLE,
		1,
		3,
		3,
		Vector2(3, 3)
	)
	sb.skew = Vector2(0.10, 0.0)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.65)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	cell.add_theme_stylebox_override("panel", sb)
	parent.add_child(cell)

	var vb := VBoxContainer.new()
	vb.alignment = BoxContainer.ALIGNMENT_CENTER
	vb.add_theme_constant_override("separation", 3)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(vb)

	var top_hb := HBoxContainer.new()
	top_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	top_hb.add_theme_constant_override("separation", 5)
	top_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top_hb)

	top_hb.add_child(MobileUiTheme.make_icon_rect(icon_name, 13, accent))

	var t_lbl := Label.new()
	t_lbl.text = title_txt
	t_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	t_lbl.add_theme_font_size_override("font_size", 11)
	t_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_MUTED)
	t_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hb.add_child(t_lbl)

	var v_lbl := Label.new()
	v_lbl.text = init_val
	v_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	v_lbl.add_theme_font_size_override("font_size", 19)
	v_lbl.add_theme_color_override("font_color", accent)
	v_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(v_lbl)

	return v_lbl


func _apply_hud_visuals() -> void:
	if _timer_label != null:
		_timer_label.text = _format_countdown(_time_left)

	if _paused_badge != null:
		_paused_badge.visible = _balls_moving
		if not _balls_moving:
			_paused_badge.modulate.a = 1.0

	if _overdrive_strip != null:
		_overdrive_strip.visible = _overdrive
		if not _overdrive:
			_overdrive_strip.modulate.a = 1.0

	# Timer pod normal vs paused vs overdrive color state.
	if _timer_pod_style != null and _timer_label != null and _timer_bolt_icon != null:
		if _overdrive:
			_timer_pod_style.border_color = MobileUiTheme.HOT_MAGENTA
			_timer_label.add_theme_color_override("font_color", MobileUiTheme.HOT_MAGENTA)
			_timer_bolt_icon.modulate = MobileUiTheme.STREET_ORANGE
			if _timer_pod_mat != null:
				_timer_pod_mat.set_shader_parameter("sheen_color", Color(MobileUiTheme.HOT_MAGENTA.r, MobileUiTheme.HOT_MAGENTA.g, MobileUiTheme.HOT_MAGENTA.b, 1.0))
				_timer_pod_mat.set_shader_parameter("top_glow_color", Color(MobileUiTheme.STREET_ORANGE.r, MobileUiTheme.STREET_ORANGE.g, MobileUiTheme.STREET_ORANGE.b, 1.0))
				_timer_pod_mat.set_shader_parameter("sheen_speed", 0.65)
		elif _balls_moving:
			_timer_pod_style.border_color = MobileUiTheme.CYBER_CYAN
			_timer_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
			_timer_bolt_icon.modulate = MobileUiTheme.CYBER_CYAN
			if _timer_pod_mat != null:
				_timer_pod_mat.set_shader_parameter("sheen_color", Color(MobileUiTheme.CYBER_CYAN.r, MobileUiTheme.CYBER_CYAN.g, MobileUiTheme.CYBER_CYAN.b, 1.0))
				_timer_pod_mat.set_shader_parameter("top_glow_color", Color(MobileUiTheme.CYBER_CYAN.r, MobileUiTheme.CYBER_CYAN.g, MobileUiTheme.CYBER_CYAN.b, 1.0))
				_timer_pod_mat.set_shader_parameter("sheen_speed", 0.16)
		else:
			_timer_pod_style.border_color = MobileUiTheme.NEON_LIME
			_timer_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
			_timer_bolt_icon.modulate = MobileUiTheme.NEON_LIME
			if _timer_pod_mat != null:
				_timer_pod_mat.set_shader_parameter("sheen_color", Color(MobileUiTheme.NEON_LIME.r, MobileUiTheme.NEON_LIME.g, MobileUiTheme.NEON_LIME.b, 1.0))
				_timer_pod_mat.set_shader_parameter("top_glow_color", Color(MobileUiTheme.NEON_LIME.r, MobileUiTheme.NEON_LIME.g, MobileUiTheme.NEON_LIME.b, 1.0))
				_timer_pod_mat.set_shader_parameter("sheen_speed", 0.28)

	# Score & best subtitle.
	if _score_value_label != null and absf(_display_score - float(_score)) <= 1.0:
		_score_value_label.text = _format_comma_int(_score)

	if _best_tag_label != null:
		if _best_score > 0 and _score > _best_score:
			_best_tag_label.text = "新纪录"
			_best_tag_label.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME)
		elif _best_score > 0:
			_best_tag_label.text = "最佳 %s" % _format_comma_int(_best_score)
			_best_tag_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_MUTED)
		else:
			_best_tag_label.text = "极速积分"
			_best_tag_label.add_theme_color_override("font_color", MobileUiTheme.TEXT_MUTED)

	# Progressive multiplier badge color & MAX tag.
	if _mult_badge_style != null and _mult_label != null:
		var m_bg := MobileUiTheme.BG_ELEVATED
		var m_border := MobileUiTheme.CYBER_CYAN
		var m_fg := MobileUiTheme.CYBER_CYAN
		var m_txt := "×%.1f" % _multiplier

		if _multiplier >= 5.0:
			m_bg = MobileUiTheme.HOT_MAGENTA
			m_border = Color("FFB3CE")
			m_fg = MobileUiTheme.TEXT_PRIMARY
			m_txt = "×%.1f MAX" % _multiplier
		elif _multiplier >= 3.5:
			m_bg = MobileUiTheme.STREET_ORANGE
			m_border = Color("FFC2AD")
			m_fg = MobileUiTheme.TEXT_PRIMARY
		elif _multiplier >= 2.5:
			m_bg = MobileUiTheme.NEON_LIME
			m_border = Color("F5FFC4")
			m_fg = MobileUiTheme.TEXT_DARK
		elif _multiplier >= 1.5:
			m_bg = MobileUiTheme.CYBER_CYAN
			m_border = Color("C4FAFF")
			m_fg = MobileUiTheme.TEXT_DARK

		_mult_badge_style.bg_color = m_bg
		_mult_badge_style.border_color = m_border
		_mult_label.text = m_txt
		_mult_label.add_theme_color_override("font_color", m_fg)
		if _score_pod_style != null:
			_score_pod_style.border_color = m_bg if _multiplier >= 1.5 else MobileUiTheme.BORDER_STRONG

	# Rack index & remaining balls + streak chip.
	if _rack_balls_label != null:
		_rack_balls_label.text = "第 %d 桌 · 余 %d 球" % [_rack_index, _balls_left]

	if _streak_chip != null and _streak_chip_label != null:
		_streak_chip.visible = (_streak >= 2)
		if _streak >= 2:
			_streak_chip_label.text = "%d 连杆" % _streak


func _clear_delta_popups() -> void:
	for entry in _delta_popups:
		var chip: Control = entry.get("panel", null) as Control
		if chip != null and is_instance_valid(chip):
			chip.queue_free()
	_delta_popups.clear()
	_delta_lane_cursor = 0


func _collect_label_texts(node: Node, out: PackedStringArray) -> void:
	if node is Label:
		var txt := (node as Label).text
		if not txt.is_empty():
			out.append(txt)
	elif node is Button:
		var txt := (node as Button).text
		if not txt.is_empty():
			out.append(txt)
	for child in node.get_children():
		_collect_label_texts(child, out)


static func _get_grade_color(grade: String) -> Color:
	match grade:
		"S+":
			return MobileUiTheme.NEON_LIME
		"S":
			return MobileUiTheme.STREET_ORANGE
		"A":
			return MobileUiTheme.CYBER_CYAN
		"B":
			return Color("E2E8F0")
		_:
			return Color("CBD5E1")


static func _get_grade_glow(grade: String) -> Color:
	match grade:
		"S+":
			return MobileUiTheme.CYBER_CYAN
		"S":
			return MobileUiTheme.NEON_LIME
		"A":
			return MobileUiTheme.CYBER_CYAN
		_:
			return MobileUiTheme.BORDER_STRONG


static func _get_grade_caption(grade: String) -> String:
	match grade:
		"S+":
			return "霓虹主宰"
		"S":
			return "街头王牌"
		"A":
			return "极速猎手"
		"B":
			return "稳健清台"
		_:
			return "初试锋芒"


static func _format_countdown(sec: float) -> String:
	var clamped := maxf(0.0, sec)
	var total_tenths := int(floor(clamped * 10.0 + 1e-4))
	var tenths := total_tenths % 10
	var total_secs := total_tenths / 10
	var mins := total_secs / 60
	var secs := total_secs % 60
	return "%02d:%02d.%d" % [mins, secs, tenths]


static func _format_mm_ss(sec: float) -> String:
	var total_secs := maxi(0, int(round(maxf(0.0, sec))))
	var mins := total_secs / 60
	var secs := total_secs % 60
	return "%02d:%02d" % [mins, secs]


static func _format_comma_int(val: int) -> String:
	var s := str(maxi(0, val))
	if s.length() <= 3:
		return s
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "," + out
		out = s[i] + out
		count += 1
	return out
