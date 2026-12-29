class_name MobileControls
extends CanvasLayer

## Flagship cross-platform Mobile Touch Control layer designed for Xiaomi 15 Pro
## (20:9 landscape ~1800x810 logical canvas) and 16:9 phones/tablets.
## Strictly decoupled: emits semantic touch intents and never mutates main.gd internals.

signal aim_yaw_delta(delta_rad: float)
signal aim_point_screen(screen_pos: Vector2)
signal orbit_drag(relative: Vector2)
signal zoom_delta(steps: float)
signal charge_started(initial_power: float)
signal charge_changed(power_mps: float)
signal charge_released(power_mps: float)
signal charge_cancelled()
signal tip_changed(tip_x: float, tip_y: float)
signal tip_reset_requested()
signal elevation_changed(deg: float)
signal action_requested(action: String)
signal bih_cursor_moved(screen_pos: Vector2)
signal bih_confirm_requested()
signal bih_cancel_requested()
signal peek_crouch_changed(active: bool)
signal haptic_vernier_tick(is_major: bool)
signal haptic_power_notch(ratio: float)
signal haptic_power_bow_tick(ratio: float, pulling_back: bool)
signal haptic_power_bow_max()
signal haptic_cancel_zone()
signal haptic_ui_tap()

const OPEN_AIM_YAW_SENS := 0.0036
const OPEN_PINCH_ZOOM_SENS := 0.015
const VERNIER_YAW_SENS := 0.00055
const POWER_MIN_MPS := 0.5
const POWER_MAX_MPS := 10.5
const POWER_MIN_RELEASE_MPS := 0.55
const POWER_CANCEL_PULL_THRESHOLD := 0.04
const POWER_CANCEL_SWIPE_X := 66.0


# ---------------------------------------------------------------------------
# Inner Control A: Precision Vernier Fine-Aim Wheel (64x320 vertical capsule)
# ---------------------------------------------------------------------------
class VernierWheel extends Control:
	signal yaw_delta(delta_rad: float)
	signal tick_crossed(is_major: bool)

	var ui_font: Font = null
	var active_touch_index: int = -1
	var _mouse_dragging: bool = false
	var _last_y: float = 0.0
	var _scroll_offset: float = 0.0
	var _raw_scroll: float = 0.0
	var _last_tick_bucket: int = 0
	var _interact_enabled: bool = true
	var _bg_style: StyleBoxFlat = null

	func _init() -> void:
		custom_minimum_size = Vector2(64, 320)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE
		_bg_style = MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.BORDER_STRONG, 2, 3, 4, Vector2(4, 4))

	func set_interact_enabled(enabled: bool) -> void:
		_interact_enabled = enabled
		if not enabled:
			cancel_drag()

	func cancel_drag() -> void:
		if active_touch_index != -1 or _mouse_dragging:
			active_touch_index = -1
			_mouse_dragging = false
			queue_redraw()

	func apply_drag_delta(dy: float) -> void:
		_raw_scroll += dy
		_scroll_offset = fposmod(_scroll_offset + dy, 1000.0)
		var new_bucket := int(floor(_raw_scroll / 10.0))
		if new_bucket != _last_tick_bucket:
			var crossed_major := false
			if new_bucket > _last_tick_bucket:
				for b in range(_last_tick_bucket + 1, new_bucket + 1):
					if posmod(b, 5) == 0:
						crossed_major = true
						break
			else:
				for b in range(new_bucket, _last_tick_bucket):
					if posmod(b, 5) == 0:
						crossed_major = true
						break
			_last_tick_bucket = new_bucket
			tick_crossed.emit(crossed_major)
		queue_redraw()
		yaw_delta.emit(dy * MobileControls.VERNIER_YAW_SENS)

	func handle_screen_touch(index: int, pressed: bool, local_pos: Vector2) -> bool:
		if not _interact_enabled:
			return false
		if pressed:
			if active_touch_index == -1:
				active_touch_index = index
				_last_y = local_pos.y
				queue_redraw()
				return true
			return false
		elif index == active_touch_index:
			active_touch_index = -1
			queue_redraw()
			return true
		return false

	func handle_screen_drag(index: int, local_pos: Vector2) -> bool:
		if not _interact_enabled or index != active_touch_index:
			return false
		var dy := local_pos.y - _last_y
		_last_y = local_pos.y
		apply_drag_delta(dy)
		return true

	func _gui_input(event: InputEvent) -> void:
		if not _interact_enabled:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION or active_touch_index != -1:
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				_mouse_dragging = mb.pressed
				_last_y = mb.position.y
				queue_redraw()
				accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if mm.device == InputEvent.DEVICE_ID_EMULATION or active_touch_index != -1:
				accept_event()
				return
			if _mouse_dragging:
				var dy := mm.position.y - _last_y
				_last_y = mm.position.y
				apply_drag_delta(dy)
				accept_event()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var is_active_drag := (active_touch_index != -1 or _mouse_dragging)

		# Scheme B industrial chamfered carbon housing + hard comic shadow.
		_bg_style.bg_color = MobileUiTheme.BG_ELEVATED if is_active_drag else Color(0.067, 0.078, 0.110, 0.94)
		_bg_style.border_color = MobileUiTheme.CYBER_CYAN if is_active_drag else MobileUiTheme.BORDER_STRONG
		_bg_style.set_border_width_all(2)
		_bg_style.border_width_top = 3
		draw_style_box(_bg_style, rect)
		# Crisp cyan top accent bar.
		draw_rect(Rect2(2.0, 1.0, size.x - 4.0, 3.0), MobileUiTheme.CYBER_CYAN, true)

		# Recessed knurled vertical groove slot.
		var track_top := 34.0
		var track_bot := size.y - 32.0
		var track_h := maxf(20.0, track_bot - track_top)
		var track_mid_y := (track_top + track_bot) * 0.5
		var slot_rect := Rect2(8.0, track_top, size.x - 16.0, track_h)
		draw_rect(slot_rect, MobileUiTheme.BG_VOID, true)
		draw_rect(slot_rect, MobileUiTheme.BORDER_SUBTLE, false, 1.0)
		# Subtle metallic inner edge highlights.
		draw_line(Vector2(10.0, track_top + 2.0), Vector2(10.0, track_bot - 2.0), Color(0.30, 0.36, 0.48, 0.40), 1.0)
		draw_line(Vector2(size.x - 10.0, track_top + 2.0), Vector2(size.x - 10.0, track_bot - 2.0), Color(0.30, 0.36, 0.48, 0.40), 1.0)

		# Smoothly scrolling precision vernier tick notches with cylindrical top/bottom fade.
		var spacing := 10.0
		var phase_y := fposmod(_scroll_offset, spacing * 5.0)
		var idx := -3
		while true:
			var y := track_top + float(idx) * spacing + fposmod(phase_y, spacing)
			if y > track_bot + spacing:
				break
			if y >= track_top + 3.0 and y <= track_bot - 3.0:
				var norm_dist := absf(y - track_mid_y) / (track_h * 0.5)
				var alpha := clampf(1.0 - norm_dist * norm_dist * 0.88, 0.08, 1.0)
				var logical_tick := int(round((y - track_top - _scroll_offset) / spacing))
				var is_major := (posmod(logical_tick, 5) == 0)
				var half_w := (17.5 if is_major else 9.0)
				var thick := (2.2 if is_major else 1.2)
				var base_col := MobileUiTheme.CYBER_CYAN if (is_major and is_active_drag) else (MobileUiTheme.TEXT_PRIMARY if is_major else MobileUiTheme.TEXT_MUTED)
				var col := Color(base_col.r, base_col.g, base_col.b, alpha * (0.95 if is_major else 0.72))
				draw_line(
					Vector2(size.x * 0.5 - half_w, y),
					Vector2(size.x * 0.5 + half_w, y),
					col,
					thick,
					true
				)
			idx += 1

		# Center fluorescent NEON_LIME precision pointer + crisp inward chevrons.
		var needle_col := MobileUiTheme.NEON_LIME
		draw_line(Vector2(7.0, track_mid_y), Vector2(size.x - 7.0, track_mid_y), Color(0.0, 0.0, 0.0, 0.78), 4.2, true)
		draw_line(Vector2(8.0, track_mid_y), Vector2(size.x - 8.0, track_mid_y), needle_col, 2.4, true)
		var tri_l := PackedVector2Array([
			Vector2(4.0, track_mid_y - 5.0),
			Vector2(12.0, track_mid_y),
			Vector2(4.0, track_mid_y + 5.0),
		])
		var tri_r := PackedVector2Array([
			Vector2(size.x - 4.0, track_mid_y - 5.0),
			Vector2(size.x - 12.0, track_mid_y),
			Vector2(size.x - 4.0, track_mid_y + 5.0),
		])
		draw_colored_polygon(tri_l, needle_col)
		draw_colored_polygon(tri_r, needle_col)

		# Top AIM tech tag & bottom Chinese caption.
		var disp_font := MobileUiTheme.get_display_italic_font()
		var bold_font := MobileUiTheme.get_bold_font()
		_draw_centered_text_with_font(disp_font, "AIM", Vector2(size.x * 0.5, 19.0), 13, MobileUiTheme.CYBER_CYAN)
		_draw_centered_text_with_font(bold_font, "精瞄", Vector2(size.x * 0.5, size.y - 16.0), 11, MobileUiTheme.TEXT_SECONDARY)

	func _draw_centered_text_with_font(f: Font, text: String, pt: Vector2, fsize: int, col: Color) -> void:
		if f == null:
			return
		var sz := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		var ascent := f.get_ascent(fsize)
		var descent := f.get_descent(fsize)
		draw_string(f, Vector2(pt.x - sz.x * 0.5, pt.y + (ascent - descent) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)

	func _draw_centered_text(text: String, pt: Vector2, fsize: int, col: Color) -> void:
		_draw_centered_text_with_font(ui_font, text, pt, fsize, col)


# ---------------------------------------------------------------------------
# Inner Control B: Pull-Back Cue Power Gauge (86x360 vertical frosted track)
# ---------------------------------------------------------------------------
class PullPowerGauge extends Control:
	signal drag_started(initial_power: float)
	signal drag_changed(power_mps: float)
	signal drag_released(power_mps: float)
	signal drag_cancelled()
	signal drag_visual_state_changed(dragging: bool, in_cancel_zone: bool)
	signal notch_crossed(ratio: float)
	signal bow_tick_crossed(ratio: float, pulling_back: bool)
	signal bow_max_reached()
	signal cancel_zone_entered()
	signal stroke_live_updated(bias: float, quality: String)
	signal stroke_result_ready(result: Dictionary)
	signal stroke_cleared()

	const PULL_TRAVEL_PX := 218.0

	var ui_font: Font = null
	var active_touch_index: int = -1
	var _mouse_dragging: bool = false
	var _start_pos: Vector2 = Vector2.ZERO
	var _pull_ratio: float = 0.0
	var _power_mps: float = 3.5
	var _display_power_mps: float = 3.5
	var _in_cancel_zone: bool = false
	var _last_power_notch: int = -1
	var _last_bow_idx: int = 0
	var _bow_max_fired: bool = false
	var _interact_enabled: bool = true
	var _coach_guide_enabled: bool = false
	var _coach_speed_mps: float = 0.0
	var _bg_style: StyleBoxFlat = null
	var _groove_style: StyleBoxFlat = null
	var _stroke_calibrator: StrokeCalibrator = null
	var _realistic_stroke_enabled: bool = false
	var _stroke_live_bias: float = 0.0
	var _stroke_live_quality: String = "steady"

	func _init() -> void:
		custom_minimum_size = Vector2(86, 360)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE
		_bg_style = MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.BORDER_STRONG, 2, 3, 4, Vector2(4, 4))
		_groove_style = StyleBoxFlat.new()
		_groove_style.bg_color = MobileUiTheme.BG_VOID
		_groove_style.border_color = MobileUiTheme.BORDER_STRONG
		_groove_style.set_border_width_all(1)
		_groove_style.set_corner_radius_all(3)
		_groove_style.corner_detail = 1

	func is_dragging() -> bool:
		return active_touch_index != -1 or _mouse_dragging

	func set_interact_enabled(enabled: bool) -> void:
		_interact_enabled = enabled
		if not enabled and is_dragging():
			cancel_active_drag(true)

	func set_display_power(power_mps: float) -> void:
		var clamped := clampf(power_mps, MobileControls.POWER_MIN_MPS, MobileControls.POWER_MAX_MPS)
		if is_equal_approx(_display_power_mps, clamped):
			return
		_display_power_mps = clamped
		if not is_dragging():
			queue_redraw()

	func set_coach_guide(enabled: bool, speed_mps: float) -> void:
		if _coach_guide_enabled == enabled and is_equal_approx(_coach_speed_mps, speed_mps):
			return
		_coach_guide_enabled = enabled
		_coach_speed_mps = clampf(speed_mps, MobileControls.POWER_MIN_MPS, MobileControls.POWER_MAX_MPS)
		queue_redraw()

	func set_stroke_calibrator(cal: StrokeCalibrator, realistic_enabled: bool) -> void:
		_stroke_calibrator = cal
		_realistic_stroke_enabled = realistic_enabled
		if not realistic_enabled:
			_stroke_live_bias = 0.0
			_stroke_live_quality = "steady"
		queue_redraw()

	func cancel_active_drag(emit_cancel_signal: bool = true) -> void:
		var was_dragging := is_dragging()
		if _stroke_calibrator != null:
			_stroke_calibrator.cancel_stroke()
		_stroke_live_bias = 0.0
		_stroke_live_quality = "steady"
		active_touch_index = -1
		_mouse_dragging = false
		_pull_ratio = 0.0
		_in_cancel_zone = false
		_last_power_notch = -1
		_last_bow_idx = 0
		_bow_max_fired = false
		stroke_cleared.emit()
		drag_visual_state_changed.emit(false, false)
		queue_redraw()
		if was_dragging and emit_cancel_signal:
			drag_cancelled.emit()

	static func compute_bow_tick_index(ratio: float) -> int:
		var r := clampf(ratio, 0.0, 1.0)
		if r <= 0.35:
			return int(floor(r / 0.09))
		var ticks_s1 := 0.35 / 0.09
		if r <= 0.72:
			return int(floor(ticks_s1 + (r - 0.35) / 0.065))
		var ticks_s2 := ticks_s1 + 0.37 / 0.065
		return int(floor(ticks_s2 + (r - 0.72) / 0.045))

	static func ratio_to_power(pull_ratio: float) -> float:
		var clamped := clampf(pull_ratio, 0.0, 1.0)
		if clamped < MobileControls.POWER_CANCEL_PULL_THRESHOLD:
			return MobileControls.POWER_MIN_MPS
		var t := clampf(
			(clamped - MobileControls.POWER_CANCEL_PULL_THRESHOLD) / (1.0 - MobileControls.POWER_CANCEL_PULL_THRESHOLD),
			0.0,
			1.0
		)
		# Gentle quadratic blend gives silky control across 1.5 - 4.5 m/s touch shots while reaching 10.5 m/s break.
		var curved := 0.55 * t + 0.45 * t * t
		return lerpf(MobileControls.POWER_MIN_MPS, MobileControls.POWER_MAX_MPS, curved)

	static func power_to_ratio(power_mps: float) -> float:
		var norm := clampf(
			(power_mps - MobileControls.POWER_MIN_MPS) / (MobileControls.POWER_MAX_MPS - MobileControls.POWER_MIN_MPS),
			0.0,
			1.0
		)
		# Inverse of 0.45*t^2 + 0.55*t = norm: t = (-0.55 + sqrt(0.55^2 + 4*0.45*norm)) / (2*0.45)
		var t := (-0.55 + sqrt(0.3025 + 1.8 * norm)) / 0.90
		return clampf(
			MobileControls.POWER_CANCEL_PULL_THRESHOLD + t * (1.0 - MobileControls.POWER_CANCEL_PULL_THRESHOLD),
			0.0,
			1.0
		)

	func simulate_drag(pull_ratio: float, cancel: bool = false, release: bool = true) -> void:
		_pull_ratio = clampf(pull_ratio, 0.0, 1.0)
		_in_cancel_zone = cancel or (_pull_ratio < MobileControls.POWER_CANCEL_PULL_THRESHOLD)
		_power_mps = ratio_to_power(_pull_ratio)
		_display_power_mps = _power_mps
		_mouse_dragging = true
		_start_pos = Vector2(size.x * 0.5, 46.0)
		var sim_end := Vector2(_start_pos.x, _start_pos.y + _pull_ratio * PULL_TRAVEL_PX)
		if _stroke_calibrator != null:
			_stroke_calibrator.begin_stroke(_start_pos, maxf(80.0, PULL_TRAVEL_PX), true)
			var info := _stroke_calibrator.record_sample(sim_end, Time.get_ticks_msec(), _in_cancel_zone)
			_stroke_live_bias = float(info.get("live_bias", 0.0))
			_stroke_live_quality = str(info.get("quality", "steady"))
			stroke_live_updated.emit(_stroke_live_bias, _stroke_live_quality)
		drag_visual_state_changed.emit(true, _in_cancel_zone)
		drag_started.emit(MobileControls.POWER_MIN_MPS)
		drag_changed.emit(MobileControls.POWER_MIN_MPS if _in_cancel_zone else _power_mps)
		queue_redraw()
		if release:
			_finish_drag()

	func handle_screen_touch(index: int, pressed: bool, local_pos: Vector2) -> bool:
		if not _interact_enabled:
			return false
		if pressed:
			if active_touch_index == -1:
				active_touch_index = index
				_begin_drag(local_pos)
				return true
			return false
		elif index == active_touch_index:
			_finish_drag()
			return true
		return false

	func handle_screen_drag(index: int, local_pos: Vector2) -> bool:
		if not _interact_enabled or index != active_touch_index:
			return false
		_update_drag(local_pos)
		return true

	func _gui_input(event: InputEvent) -> void:
		if not _interact_enabled:
			return
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION or active_touch_index != -1:
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_mouse_dragging = true
					_begin_drag(mb.position)
				elif _mouse_dragging:
					_finish_drag()
				accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if mm.device == InputEvent.DEVICE_ID_EMULATION or active_touch_index != -1:
				accept_event()
				return
			if _mouse_dragging:
				_update_drag(mm.position)
				accept_event()

	func _begin_drag(local_pos: Vector2) -> void:
		_start_pos = local_pos
		_pull_ratio = 0.0
		_power_mps = MobileControls.POWER_MIN_MPS
		_in_cancel_zone = true
		_last_power_notch = 0
		_last_bow_idx = 0
		_bow_max_fired = false
		_stroke_live_bias = 0.0
		_stroke_live_quality = "steady"
		if _stroke_calibrator != null:
			_stroke_calibrator.begin_stroke(local_pos, maxf(80.0, PULL_TRAVEL_PX), true)
		stroke_live_updated.emit(0.0, "steady")
		drag_visual_state_changed.emit(true, true)
		drag_started.emit(MobileControls.POWER_MIN_MPS)
		queue_redraw()

	func _update_drag(local_pos: Vector2) -> void:
		var prev_cancel := _in_cancel_zone
		var dy := maxf(0.0, local_pos.y - _start_pos.y)
		var swipe_left := _start_pos.x - local_pos.x
		_pull_ratio = clampf(dy / PULL_TRAVEL_PX, 0.0, 1.0)
		_in_cancel_zone = (_pull_ratio < MobileControls.POWER_CANCEL_PULL_THRESHOLD) or (swipe_left >= MobileControls.POWER_CANCEL_SWIPE_X)
		if _stroke_calibrator != null:
			var sample_info := _stroke_calibrator.record_sample(local_pos, Time.get_ticks_msec(), _in_cancel_zone)
			_stroke_live_bias = float(sample_info.get("live_bias", 0.0))
			_stroke_live_quality = str(sample_info.get("quality", "steady"))
			stroke_live_updated.emit(_stroke_live_bias, _stroke_live_quality)
		if _in_cancel_zone and not prev_cancel:
			cancel_zone_entered.emit()
		if _in_cancel_zone:
			_last_power_notch = 0
			_last_bow_idx = 0
			_bow_max_fired = false
			_stroke_live_bias = 0.0
		else:
			var new_idx := compute_bow_tick_index(_pull_ratio)
			if new_idx != _last_bow_idx:
				var pulling_back := new_idx > _last_bow_idx
				_last_bow_idx = new_idx
				_last_power_notch = new_idx
				bow_tick_crossed.emit(_pull_ratio, pulling_back)
				notch_crossed.emit(_pull_ratio)
			if _pull_ratio >= 0.985 and not _bow_max_fired:
				_bow_max_fired = true
				bow_max_reached.emit()
			elif _pull_ratio < 0.90:
				_bow_max_fired = false
		_power_mps = ratio_to_power(_pull_ratio)
		_display_power_mps = _power_mps
		drag_visual_state_changed.emit(true, _in_cancel_zone)
		drag_changed.emit(MobileControls.POWER_MIN_MPS if _in_cancel_zone else _power_mps)
		queue_redraw()

	func _finish_drag() -> void:
		var should_cancel := _in_cancel_zone or _power_mps < MobileControls.POWER_MIN_RELEASE_MPS
		var final_power := _power_mps
		active_touch_index = -1
		_mouse_dragging = false
		_pull_ratio = 0.0
		_in_cancel_zone = false
		_last_power_notch = -1
		_last_bow_idx = 0
		_bow_max_fired = false
		_stroke_live_bias = 0.0
		_stroke_live_quality = "steady"
		if should_cancel:
			if _stroke_calibrator != null:
				_stroke_calibrator.cancel_stroke()
			stroke_cleared.emit()
			drag_visual_state_changed.emit(false, false)
			queue_redraw()
			drag_cancelled.emit()
		else:
			var stroke_res := {}
			if _stroke_calibrator != null:
				stroke_res = _stroke_calibrator.finish_stroke(final_power, _realistic_stroke_enabled)
			stroke_result_ready.emit(stroke_res)
			drag_visual_state_changed.emit(false, false)
			queue_redraw()
			drag_released.emit(final_power)

	func _power_color(ratio: float) -> Color:
		var c_green := MobileUiTheme.SUCCESS_GREEN
		var c_lime := MobileUiTheme.NEON_LIME
		var c_amber := Color(1.0, 0.76, 0.14)
		var c_orange := MobileUiTheme.STREET_ORANGE
		var c_red := MobileUiTheme.DANGER_RED
		var r := clampf(ratio, 0.0, 1.0)
		if r <= 0.30:
			return c_green.lerp(c_lime, r / 0.30)
		if r <= 0.62:
			return c_lime.lerp(c_amber, (r - 0.30) / 0.32)
		if r <= 0.85:
			return c_amber.lerp(c_orange, (r - 0.62) / 0.23)
		return c_orange.lerp(c_red, (r - 0.85) / 0.15)

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var dragging := is_dragging()

		# Scheme B chamfered carbon housing with hard black shadow + neon state frame.
		_bg_style.bg_color = Color(0.075, 0.088, 0.125, 0.96) if dragging else Color(0.067, 0.078, 0.110, 0.94)
		var top_accent_col := MobileUiTheme.NEON_LIME
		if dragging and _in_cancel_zone:
			_bg_style.border_color = MobileUiTheme.DANGER_RED
			top_accent_col = MobileUiTheme.DANGER_RED
		elif dragging:
			var p_col := _power_color(_pull_ratio)
			_bg_style.border_color = p_col
			top_accent_col = p_col
		else:
			_bg_style.border_color = MobileUiTheme.BORDER_STRONG
		_bg_style.set_border_width_all(2)
		_bg_style.border_width_top = 3
		draw_style_box(_bg_style, rect)
		draw_rect(Rect2(2.0, 1.0, size.x - 4.0, 3.0), top_accent_col, true)

		# Track layout: dedicated left neon energy strip + right-of-center realistic 3D cue slot.
		var track_top := 50.0
		var track_bot := size.y - 32.0
		var track_h := maxf(40.0, track_bot - track_top)
		var meter_x := 11.0
		var meter_w := 10.0
		var track_x := 27.0
		var track_w := size.x - track_x - 11.0
		var cx := track_x + track_w * 0.5

		# Left neon charge tube housing.
		draw_rect(Rect2(meter_x, track_top, meter_w, track_h), MobileUiTheme.BG_VOID, true)
		draw_rect(Rect2(meter_x, track_top, meter_w, track_h), MobileUiTheme.BORDER_STRONG, false, 1.0)

		# Main cue pull groove.
		draw_style_box(_groove_style, Rect2(track_x, track_top, track_w, track_h))

		# Multi-stop fluorescent energy charge bar inside left tube + faint glow inside groove.
		var active_ratio := _pull_ratio if dragging else 0.0
		if active_ratio > 0.005:
			var fill_h := active_ratio * (track_h - 4.0)
			var segs := 22
			var seg_h := fill_h / float(segs)
			for i in range(segs):
				var r0 := (float(i) / float(segs)) * active_ratio
				var col := Color(0.98, 0.22, 0.34, 0.94) if _in_cancel_zone else _power_color(r0)
				draw_rect(
					Rect2(meter_x + 1.5, track_top + 2.0 + float(i) * seg_h, meter_w - 3.0, seg_h + 0.8),
					col,
					true
				)
				# Subtle ambient neon wash on the inner wall of the cue groove.
				draw_rect(
					Rect2(track_x + 2.0, track_top + 2.0 + float(i) * seg_h, track_w - 4.0, seg_h + 0.8),
					Color(col.r, col.g, col.b, 0.16),
					true
				)
			# Crisp dark energy segment cuts across the charge bar.
			var cut_step := (track_h - 4.0) / 10.0
			for ci in range(1, 10):
				var cut_y := track_top + 2.0 + float(ci) * cut_step
				if cut_y < track_top + 2.0 + fill_h:
					draw_line(Vector2(meter_x + 1.0, cut_y), Vector2(meter_x + meter_w - 1.0, cut_y), Color(0.04, 0.05, 0.08, 0.72), 1.4)
		else:
			# Idle subtle charge gauge reference notches inside tube.
			for qi in [0.25, 0.50, 0.75]:
				var qy := track_top + 2.0 + float(qi) * (track_h - 4.0)
				draw_line(Vector2(meter_x + 2.0, qy), Vector2(meter_x + meter_w - 2.0, qy), MobileUiTheme.BORDER_STRONG, 1.2)

		# Quarter power scale marks along right rim of cue groove.
		for q in [0.25, 0.50, 0.75]:
			var ty := track_top + 3.0 + float(q) * (track_h - 6.0)
			draw_line(Vector2(track_x + track_w + 1.5, ty), Vector2(track_x + track_w + 6.5, ty), MobileUiTheme.TEXT_MUTED, 1.5)

		# Golden coach target reference marker when guided mode is active.
		if _coach_guide_enabled:
			var c_ratio := power_to_ratio(_coach_speed_mps)
			var cy := track_top + 3.0 + c_ratio * (track_h - 6.0)
			var gold := MobileUiTheme.NEON_LIME
			draw_line(Vector2(meter_x - 3.0, cy), Vector2(track_x + track_w + 6.0, cy), gold, 2.4, true)
			var marker := PackedVector2Array([
				Vector2(meter_x - 7.0, cy - 4.5),
				Vector2(meter_x - 1.0, cy),
				Vector2(meter_x - 7.0, cy + 4.5),
			])
			draw_colored_polygon(marker, gold)

		# Realistic 3D layered cue stick sliding smoothly down inside groove as player pulls back.
		var cue_top_y := track_top + 6.0 + active_ratio * (track_h - 48.0)
		var cue_bot_y := track_bot - 4.0
		if cue_bot_y > cue_top_y + 18.0:
			# 1. Soft dark groove shadow shifted right.
			draw_rect(Rect2(cx - 3.0, cue_top_y + 6.0, 12.0, cue_bot_y - cue_top_y - 6.0), Color(0.0, 0.0, 0.0, 0.48), true)
			# 2. Chalked blue leather tip with crisp top chalk specular.
			draw_circle(Vector2(cx, cue_top_y + 3.8), 4.9, Color(0.10, 0.44, 0.84, 1.0))
			draw_circle(Vector2(cx - 1.4, cue_top_y + 2.4), 1.8, Color(0.46, 0.84, 1.0, 0.90))
			# 3. White ivory ferrule with 3D cylindrical right shading.
			draw_rect(Rect2(cx - 4.8, cue_top_y + 5.8, 9.6, 8.0), Color(0.96, 0.95, 0.91, 1.0), true)
			draw_rect(Rect2(cx + 1.2, cue_top_y + 5.8, 3.6, 8.0), Color(0.72, 0.72, 0.70, 0.72), true)
			draw_line(Vector2(cx - 4.8, cue_top_y + 13.8), Vector2(cx + 4.8, cue_top_y + 13.8), Color(0.18, 0.14, 0.10, 0.85), 1.1)
			# 4. Tapered turned maple shaft (base + left specular highlight + right shadow edge).
			var shaft_y0 := cue_top_y + 13.8
			var shaft_len := cue_bot_y - shaft_y0
			var wrap_y := shaft_y0 + shaft_len * 0.56
			var shaft_pts := PackedVector2Array([
				Vector2(cx - 4.8, shaft_y0),
				Vector2(cx + 4.8, shaft_y0),
				Vector2(cx + 6.8, wrap_y),
				Vector2(cx - 6.8, wrap_y),
			])
			draw_colored_polygon(shaft_pts, Color(0.90, 0.74, 0.48, 1.0))
			var shaft_hi := PackedVector2Array([
				Vector2(cx - 3.2, shaft_y0),
				Vector2(cx - 0.5, shaft_y0),
				Vector2(cx - 0.8, wrap_y),
				Vector2(cx - 4.4, wrap_y),
			])
			draw_colored_polygon(shaft_hi, Color(1.0, 0.94, 0.78, 0.62))
			var shaft_sh := PackedVector2Array([
				Vector2(cx + 1.8, shaft_y0),
				Vector2(cx + 4.8, shaft_y0),
				Vector2(cx + 6.8, wrap_y),
				Vector2(cx + 2.6, wrap_y),
			])
			draw_colored_polygon(shaft_sh, Color(0.50, 0.34, 0.18, 0.58))
			# 5. Matte carbon-black techwear butt handle with neon energy inlay.
			var butt_pts := PackedVector2Array([
				Vector2(cx - 6.8, wrap_y),
				Vector2(cx + 6.8, wrap_y),
				Vector2(cx + 8.4, cue_bot_y),
				Vector2(cx - 8.4, cue_bot_y),
			])
			draw_colored_polygon(butt_pts, Color(0.10, 0.12, 0.16, 1.0))
			var butt_hi := PackedVector2Array([
				Vector2(cx - 4.8, wrap_y),
				Vector2(cx - 2.4, wrap_y),
				Vector2(cx - 3.0, cue_bot_y),
				Vector2(cx - 6.0, cue_bot_y),
			])
			draw_colored_polygon(butt_hi, Color(0.28, 0.34, 0.44, 0.52))
			var inlay_col := top_accent_col if dragging else MobileUiTheme.NEON_LIME
			draw_line(Vector2(cx, wrap_y + 6.0), Vector2(cx, cue_bot_y - 5.0), Color(inlay_col.r, inlay_col.g, inlay_col.b, 0.82), 2.0, true)
			# 6. Double metallic joint collar.
			draw_line(Vector2(cx - 6.9, wrap_y), Vector2(cx + 6.9, wrap_y), Color(0.92, 0.95, 0.98, 0.96), 2.6)
			draw_line(Vector2(cx - 6.9, wrap_y + 3.0), Vector2(cx + 6.9, wrap_y + 3.0), Color(0.98, 0.78, 0.28, 0.92), 1.4)

		# Subtle in-groove lateral pull-alignment cue (realistic mode only, while dragging).
		if _realistic_stroke_enabled and dragging and not _in_cancel_zone:
			var ind_y := track_top + track_h * 0.5
			var rail_half := track_w * 0.40
			draw_rect(Rect2(track_x + 2.0, ind_y - 6.0, track_w - 4.0, 12.0), Color(0.02, 0.03, 0.05, 0.80), true)
			draw_line(Vector2(cx - rail_half, ind_y), Vector2(cx + rail_half, ind_y), Color(0.68, 0.84, 0.92, 0.42), 1.0, true)
			draw_line(Vector2(cx, ind_y - 5.0), Vector2(cx, ind_y + 5.0), MobileUiTheme.TEXT_PRIMARY, 1.4, true)
			var bias_col := MobileUiTheme.NEON_LIME
			if _stroke_live_quality == "slight_drift":
				bias_col = MobileUiTheme.STREET_ORANGE
			elif _stroke_live_quality == "off_axis":
				bias_col = MobileUiTheme.DANGER_RED
			var bx := cx + clampf(_stroke_live_bias, -1.0, 1.0) * rail_half
			var d_pts := PackedVector2Array([
				Vector2(bx, ind_y - 4.8),
				Vector2(bx + 4.8, ind_y),
				Vector2(bx, ind_y + 4.8),
				Vector2(bx - 4.8, ind_y),
			])
			draw_colored_polygon(d_pts, bias_col)
			draw_polyline(PackedVector2Array([d_pts[0], d_pts[1], d_pts[2], d_pts[3], d_pts[0]]), Color.WHITE, 1.0, true)

		# Top bold display-italic fluorescent speed readout & bottom caption.
		var disp_f := MobileUiTheme.get_display_italic_font()
		var bold_f := MobileUiTheme.get_bold_font()
		if dragging and _in_cancel_zone:
			_draw_centered_text_with_font(disp_f, "取消", Vector2(size.x * 0.5, 25.0), 18, MobileUiTheme.DANGER_RED)
			_draw_centered_text_with_font(bold_f, "松手取消", Vector2(size.x * 0.5, size.y - 16.0), 12, MobileUiTheme.DANGER_RED)
		elif dragging:
			var pcol := _power_color(_pull_ratio)
			_draw_centered_text_with_font(disp_f, "%.1f" % _power_mps, Vector2(size.x * 0.5, 22.0), 22, pcol)
			_draw_centered_text_with_font(bold_f, "M/S", Vector2(size.x * 0.5, 39.0), 9, MobileUiTheme.TEXT_SECONDARY)
			_draw_centered_text_with_font(bold_f, "松手出杆", Vector2(size.x * 0.5, size.y - 16.0), 12, MobileUiTheme.NEON_LIME)
		else:
			_draw_centered_text_with_font(disp_f, "%.1f" % _display_power_mps, Vector2(size.x * 0.5, 22.0), 20, MobileUiTheme.NEON_LIME)
			_draw_centered_text_with_font(bold_f, "M/S", Vector2(size.x * 0.5, 39.0), 9, MobileUiTheme.TEXT_MUTED)
			_draw_centered_text_with_font(bold_f, "下拉蓄力", Vector2(size.x * 0.5, size.y - 16.0), 12, MobileUiTheme.TEXT_SECONDARY)

	func _draw_centered_text_with_font(f: Font, text: String, pt: Vector2, fsize: int, col: Color) -> void:
		if f == null:
			return
		var sz := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		var ascent := f.get_ascent(fsize)
		var descent := f.get_descent(fsize)
		draw_string(f, Vector2(pt.x - sz.x * 0.5, pt.y + (ascent - descent) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)

	func _draw_centered_text(text: String, pt: Vector2, fsize: int, col: Color) -> void:
		_draw_centered_text_with_font(ui_font, text, pt, fsize, col)


# ---------------------------------------------------------------------------
# Inner Control C: Mini Cue-Ball Spin & Elevation Launcher Button (86x86)
# ---------------------------------------------------------------------------
class MiniSpinButton extends Control:
	signal tapped()

	var ui_font: Font = null
	var tip_x: float = 0.0
	var tip_y: float = 0.0
	var elevation_deg: float = 3.0
	var auto_lifted: bool = false
	var popover_open: bool = false
	var coach_guide_enabled: bool = false
	var coach_tip_x: float = 0.0
	var coach_tip_y: float = 0.0
	var active_touch_index: int = -1
	var _pressed_mouse: bool = false
	var _bg_style: StyleBoxFlat = null

	func _init() -> void:
		custom_minimum_size = Vector2(86, 86)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE
		_bg_style = MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN, 2, 3, 4, Vector2(4, 4))

	func cancel_touch() -> void:
		if active_touch_index != -1 or _pressed_mouse:
			active_touch_index = -1
			_pressed_mouse = false
			queue_redraw()

	func handle_screen_touch(index: int, pressed: bool, local_pos: Vector2) -> bool:
		if pressed:
			if active_touch_index == -1:
				active_touch_index = index
				queue_redraw()
				return true
			return false
		elif index == active_touch_index:
			active_touch_index = -1
			queue_redraw()
			if Rect2(Vector2.ZERO, size).grow(14.0).has_point(local_pos):
				tapped.emit()
			return true
		return false

	func update_state(tx: float, ty: float, elev: float, lifted: bool) -> void:
		if (
			is_equal_approx(tip_x, tx)
			and is_equal_approx(tip_y, ty)
			and is_equal_approx(elevation_deg, elev)
			and auto_lifted == lifted
		):
			return
		tip_x = tx
		tip_y = ty
		elevation_deg = elev
		auto_lifted = lifted
		queue_redraw()

	func set_coach_guide(enabled: bool, ctx: float, cty: float) -> void:
		if coach_guide_enabled == enabled and is_equal_approx(coach_tip_x, ctx) and is_equal_approx(coach_tip_y, cty):
			return
		coach_guide_enabled = enabled
		coach_tip_x = ctx
		coach_tip_y = cty
		queue_redraw()

	func set_popover_open(is_open: bool) -> void:
		if popover_open == is_open:
			return
		popover_open = is_open
		queue_redraw()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION or active_touch_index != -1:
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_pressed_mouse = true
					queue_redraw()
				elif _pressed_mouse:
					_pressed_mouse = false
					queue_redraw()
					if Rect2(Vector2.ZERO, size).grow(12.0).has_point(mb.position):
						tapped.emit()
				accept_event()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var is_pressed := (active_touch_index != -1 or _pressed_mouse)

		# Scheme B chamfered carbon frame + cyan/orange tech accent.
		_bg_style.bg_color = MobileUiTheme.BG_ELEVATED if (popover_open or is_pressed) else Color(0.067, 0.078, 0.110, 0.94)
		var top_col := MobileUiTheme.CYBER_CYAN
		if popover_open:
			_bg_style.border_color = MobileUiTheme.CYBER_CYAN
		elif auto_lifted:
			_bg_style.border_color = MobileUiTheme.STREET_ORANGE
			top_col = MobileUiTheme.STREET_ORANGE
		else:
			_bg_style.border_color = Color(MobileUiTheme.CYBER_CYAN.r, MobileUiTheme.CYBER_CYAN.g, MobileUiTheme.CYBER_CYAN.b, 0.72)
		_bg_style.set_border_width_all(2)
		_bg_style.border_width_top = 3
		draw_style_box(_bg_style, rect)
		draw_rect(Rect2(2.0, 1.0, size.x - 4.0, 3.0), top_col, true)

		# 3D shaded ivory cue ball with spherical shadow + resin specular highlight.
		var center := Vector2(size.x * 0.5, 34.0)
		var rad := 24.5
		draw_circle(center + Vector2(2.0, 3.0), rad + 1.2, Color(0.0, 0.0, 0.0, 0.58))
		draw_circle(center, rad + 1.8, Color(0.04, 0.05, 0.08, 0.96))
		draw_circle(center, rad, Color(0.955, 0.945, 0.895, 1.0))
		# 3D lower-right spherical shading crescent.
		draw_arc(center + Vector2(1.5, 1.5), rad * 0.78, 0.14 * PI, 0.92 * PI, 24, Color(0.18, 0.22, 0.28, 0.26), rad * 0.30, true)
		# Subtle upper-left ivory bounce highlight.
		draw_circle(center + Vector2(-rad * 0.34, -rad * 0.36), rad * 0.28, Color(1.0, 1.0, 1.0, 0.64))
		draw_circle(center + Vector2(-rad * 0.42, -rad * 0.44), rad * 0.11, Color(1.0, 1.0, 1.0, 0.92))
		draw_arc(center, rad, 0.0, TAU, 48, Color(0.54, 0.60, 0.68, 0.85), 1.4, true)

		# Precision crosshair & 40%/80% spin rings.
		draw_line(center + Vector2(-rad * 0.92, 0.0), center + Vector2(rad * 0.92, 0.0), Color(0.20, 0.26, 0.34, 0.34), 1.0)
		draw_line(center + Vector2(0.0, -rad * 0.92), center + Vector2(0.0, rad * 0.92), Color(0.20, 0.26, 0.34, 0.34), 1.0)
		draw_arc(center, rad * 0.80, 0.0, TAU, 40, Color(0.96, 0.24, 0.30, 0.60), 1.2, true)
		draw_arc(center, rad * 0.40, 0.0, TAU, 32, Color(0.08, 0.72, 0.88, 0.78), 1.3, true)

		# Fluorescent lime coach guide ring on mini cue ball.
		if coach_guide_enabled:
			var gpos := center + Vector2(coach_tip_x, -coach_tip_y) * rad
			draw_arc(gpos, 6.2, 0.0, TAU, 24, MobileUiTheme.NEON_LIME, 2.2, true)

		# Crisp crimson contact dot with white halo + micro shadow.
		var tpos := center + Vector2(tip_x, -tip_y) * rad
		draw_circle(tpos + Vector2(0.8, 1.2), 5.0, Color(0.0, 0.0, 0.0, 0.42))
		draw_circle(tpos, 4.8, Color(0.95, 0.14, 0.20, 1.0))
		draw_arc(tpos, 4.8, 0.0, TAU, 20, Color(1.0, 1.0, 1.0, 0.96), 1.3, true)

		# Compact bottom elevation angle pill.
		var pill_rect := Rect2(8.0, size.y - 21.0, size.x - 16.0, 16.0)
		draw_rect(pill_rect, MobileUiTheme.BG_VOID, true)
		draw_rect(pill_rect, MobileUiTheme.STREET_ORANGE if auto_lifted else MobileUiTheme.BORDER_STRONG, false, 1.0)
		var elev_f := MobileUiTheme.get_mono_num_font()
		var elev_txt := ("抬 %.0f°" % elevation_deg) if auto_lifted else ("杆角 %.0f°" % elevation_deg)
		var elev_col := MobileUiTheme.STREET_ORANGE if auto_lifted else MobileUiTheme.CYBER_CYAN
		var sz := elev_f.get_string_size(elev_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 11)
		var ascent := elev_f.get_ascent(11)
		var descent := elev_f.get_descent(11)
		draw_string(
			elev_f,
			Vector2(size.x * 0.5 - sz.x * 0.5, size.y - 13.0 + (ascent - descent) * 0.5),
			elev_txt,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			11,
			elev_col
		)


# ---------------------------------------------------------------------------
# Inner Control D: Hold-to-Peek Low Crouch Camera Button (64x62)
# ---------------------------------------------------------------------------
class PeekCrouchButton extends Control:
	signal hold_changed(active: bool)

	var ui_font: Font = null
	var active_touch_index: int = -1
	var _mouse_held: bool = false
	var _held: bool = false
	var _interact_enabled: bool = true
	var _bg_style: StyleBoxFlat = null

	func _init() -> void:
		custom_minimum_size = Vector2(64, 62)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE
		_bg_style = MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN, 2, 0, 4, Vector2(3, 3))

	func is_held() -> bool:
		return _held

	func set_interact_enabled(enabled: bool) -> void:
		_interact_enabled = enabled
		if not enabled:
			cancel_hold()

	func cancel_hold() -> void:
		active_touch_index = -1
		_mouse_held = false
		_set_held_state(false)

	func _set_held_state(next_held: bool) -> void:
		if _held == next_held:
			return
		_held = next_held
		queue_redraw()
		hold_changed.emit(_held)

	func handle_screen_touch(index: int, pressed: bool, _local_pos: Vector2) -> bool:
		if pressed:
			if not _interact_enabled:
				return false
			if active_touch_index == -1:
				active_touch_index = index
				_set_held_state(true)
				return true
			return false
		elif index == active_touch_index:
			active_touch_index = -1
			_set_held_state(_mouse_held)
			return true
		return false

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION or active_touch_index != -1:
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					if not _interact_enabled:
						return
					_mouse_held = true
					_set_held_state(true)
				elif _mouse_held:
					_mouse_held = false
					_set_held_state(active_touch_index != -1)
				accept_event()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		if _held:
			_bg_style.bg_color = MobileUiTheme.CYBER_CYAN
			_bg_style.border_color = Color.WHITE
			_bg_style.set_border_width_all(2)
			_bg_style.border_width_bottom = 2
		else:
			_bg_style.bg_color = Color(0.067, 0.078, 0.110, 0.94)
			_bg_style.border_color = Color(MobileUiTheme.CYBER_CYAN.r, MobileUiTheme.CYBER_CYAN.g, MobileUiTheme.CYBER_CYAN.b, 0.78)
			_bg_style.set_border_width_all(2)
			_bg_style.border_width_bottom = 3
		draw_style_box(_bg_style, rect)

		# Vector ic_eye_crouch icon (zero symbol prefixes).
		var eye_tex := MobileUiTheme.get_icon("eye_crouch")
		var ic_col := MobileUiTheme.TEXT_DARK if _held else MobileUiTheme.CYBER_CYAN
		if eye_tex != null:
			var ic_sz := 24.0
			draw_texture_rect(eye_tex, Rect2((size.x - ic_sz) * 0.5, 9.0, ic_sz, ic_sz), false, ic_col)

		var lbl_txt := "贴杆" if _held else "趴台"
		var lbl_col := MobileUiTheme.TEXT_DARK if _held else MobileUiTheme.TEXT_PRIMARY
		var bf := MobileUiTheme.get_bold_font()
		if bf != null:
			var sz := bf.get_string_size(lbl_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			var ascent := bf.get_ascent(12)
			var descent := bf.get_descent(12)
			draw_string(bf, Vector2(size.x * 0.5 - sz.x * 0.5, 47.0 + (ascent - descent) * 0.5), lbl_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, lbl_col)

	func _draw_centered_text(text: String, pt: Vector2, fsize: int, col: Color) -> void:
		var sz := ui_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize)
		var ascent := ui_font.get_ascent(fsize)
		var descent := ui_font.get_descent(fsize)
		draw_string(ui_font, Vector2(pt.x - sz.x * 0.5, pt.y + (ascent - descent) * 0.5), text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, col)


# ---------------------------------------------------------------------------
# MobileControls State & UI Nodes
# ---------------------------------------------------------------------------

var _ui_font: Font = null
var _active: bool = false
var _gameplay_visible: bool = false
var _can_shoot: bool = false
var _is_ball_in_hand: bool = false
var _is_aim_camera: bool = true
var _ai_turn_locked: bool = false
var _bih_cancel_allowed: bool = true
var _caps: Dictionary = {}

var _root: Control = null
var _safe_margin: MarginContainer = null
var _safe_overlay: Control = null

# Top strip containers & buttons
var _top_left_bar: HBoxContainer = null
var _top_right_bar: HBoxContainer = null
var _btn_menu: Button = null
var _btn_stages: Button = null
var _btn_coach: Button = null
var _btn_glossary: Button = null
var _btn_preset: Button = null
var _btn_undo: Button = null
var _btn_replay: Button = null
var _btn_camera: Button = null
var _btn_assist: Button = null
var _btn_bih: Button = null
var _btn_equipment: Button = null
var _btn_settings: Button = null

# Aim / Shoot touch widgets
var _vernier: VernierWheel = null
var _peek_crouch_btn: PeekCrouchButton = null
var _right_shoot_box: VBoxContainer = null
var _mini_spin_btn: MiniSpinButton = null
var _power_gauge: PullPowerGauge = null
var _cancel_badge: PanelContainer = null
var _cancel_badge_lbl: Label = null

# Post-shot quick review / retry strip & Sandbox compact top bar
var _post_shot_bar: PanelContainer = null
var _btn_post_review: Button = null
var _btn_post_retry: Button = null
var _post_show_review: bool = false
var _post_show_retry: bool = false
var _post_review_active: bool = false

var _sandbox_bar: PanelContainer = null
var _sandbox_status_lbl: Label = null
var _btn_sandbox_reset: Button = null
var _btn_sandbox_lab: Button = null
var _btn_sandbox_exit: Button = null
var _sandbox_active: bool = false
var _sandbox_hits: int = 0
var _sandbox_mastered: bool = false
var _sandbox_lab_on: bool = false

# Lightweight non-blocking aim stub hidden reason hint pill
var _aim_stub_hint_panel: PanelContainer = null
var _aim_stub_hint_lbl: Label = null
var _aim_stub_hint_text: String = ""

# Ball-in-Hand bottom bar
var _bih_bar: PanelContainer = null
var _bih_hint_lbl: Label = null
var _bih_ok_btn: Button = null
var _bih_cancel_btn: Button = null
var _bih_valid: bool = true
var _bih_last_valid_styled: int = -1
var _bih_bar_style_valid: StyleBoxFlat = null
var _bih_bar_style_invalid: StyleBoxFlat = null

# Enlarged Spin & Elevation Popover
var _spin_popover_overlay: Control = null
var _popover_card: PanelContainer = null
var _popover_strike_pad: HudController.StrikePad = null
var _popover_spin_lbl: Label = null
var _popover_elev_lbl: Label = null
var _popover_elev_slider: HSlider = null
var _updating_popover_slider: bool = false

# Cached UI/control state to eliminate redundant redraws & text shaping
var _cached_tip_x: float = 0.0
var _cached_tip_y: float = 0.0
var _cached_elev: float = 3.0
var _cached_min_elev: float = 0.0
var _cached_blocker_type: String = "none"
var _cached_blocker_ball_id: int = -1
var _last_popover_spin_text: String = ""
var _last_popover_elev_text: String = ""
var _last_popover_elev_lifted: int = -1
var _last_bih_styled_state: int = -1
var _cancel_style_armed: StyleBoxFlat = null
var _cancel_style_idle: StyleBoxFlat = null
var _last_cancel_armed: int = -1

# Open-table multi-touch gesture tracking
var _touches: Dictionary = {} # int -> Vector2
var _ui_ignored_touches: Dictionary = {} # int -> bool (fingers that began on top buttons / BiH bar)
var _pinch_prev_mid: Vector2 = Vector2.ZERO
var _pinch_prev_dist: float = 0.0
var _mouse_open_dragging: bool = false
var _mouse_orbit_dragging: bool = false

# Realistic straight-pull stroke calibrator bridge state
var _stroke_calibrator: StrokeCalibrator = null
var _realistic_stroke_enabled: bool = false
var _stroke_live_bias: float = 0.0
var _stroke_live_quality: String = "steady"
var _last_stroke_result: Dictionary = {}


func _init() -> void:
	layer = 6


func _ready() -> void:
	_ui_font = _create_cjk_font()
	_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_safe_area_layout)
	_update_safe_area_layout()
	set_active(false)


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func set_active(enabled: bool) -> void:
	_active = enabled
	_clear_gesture_state()
	close_spin_popover()
	if _vernier != null:
		_vernier.cancel_drag()
	if _peek_crouch_btn != null:
		_peek_crouch_btn.cancel_hold()
	if _power_gauge != null:
		_power_gauge.cancel_active_drag(false)
	if _mini_spin_btn != null:
		_mini_spin_btn.cancel_touch()
	if _popover_strike_pad != null:
		_popover_strike_pad.cancel_touch()
	if not enabled:
		if _root != null:
			_root.visible = false
		visible = false
		process_mode = Node.PROCESS_MODE_DISABLED
	else:
		process_mode = Node.PROCESS_MODE_INHERIT
		visible = true
		_update_safe_area_layout()
		_apply_visibility_state()


func is_active() -> bool:
	return _active


func set_ai_turn_locked(locked: bool) -> void:
	if _ai_turn_locked == locked:
		return
	_ai_turn_locked = locked
	if locked:
		if is_spin_popover_open():
			close_spin_popover()
		if _vernier != null:
			_vernier.cancel_drag()
		if _peek_crouch_btn != null:
			_peek_crouch_btn.cancel_hold()
		if _power_gauge != null:
			_power_gauge.cancel_active_drag(true)
		if _mini_spin_btn != null:
			_mini_spin_btn.cancel_touch()
		if _popover_strike_pad != null:
			_popover_strike_pad.cancel_touch()
	_apply_visibility_state()


func is_ai_turn_locked() -> bool:
	return _ai_turn_locked


func set_bih_cancel_allowed(allowed: bool) -> void:
	_bih_cancel_allowed = allowed
	if _bih_cancel_btn != null:
		_bih_cancel_btn.visible = allowed
	if _bih_bar != null:
		var half_w := 264 if allowed else 218
		_bih_bar.offset_left = -half_w
		_bih_bar.offset_right = half_w


func is_bih_cancel_allowed() -> bool:
	return _bih_cancel_allowed


func set_bih_valid(valid: bool) -> void:
	_bih_valid = valid
	var state := 1 if valid else 0
	if state == _bih_last_valid_styled:
		return
	_bih_last_valid_styled = state
	if _bih_hint_lbl != null:
		if valid:
			_bih_hint_lbl.text = "拖动台面摆放白球"
			_bih_hint_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
		else:
			_bih_hint_lbl.text = "此处不可摆球（重叠/靠袋）"
			_bih_hint_lbl.add_theme_color_override("font_color", MobileUiTheme.DANGER_RED)
	if _bih_ok_btn != null:
		_bih_ok_btn.text = "确认摆球"
		_bih_ok_btn.icon = MobileUiTheme.get_icon("check")
		MobileUiTheme.style_cta_button(_bih_ok_btn, "lime" if valid else "dark", 15)
		_bih_ok_btn.disabled = not valid
	if _bih_bar != null:
		if _bih_bar_style_valid != null and _bih_bar_style_invalid != null:
			_bih_bar.add_theme_stylebox_override("panel", _bih_bar_style_valid if valid else _bih_bar_style_invalid)


func is_bih_valid() -> bool:
	return _bih_valid


func apply_capabilities(caps: Dictionary) -> void:
	_caps = caps.duplicate(true)
	var allow_presets := bool(caps.get("allow_rack_presets", true))
	var allow_bih := bool(caps.get("allow_ball_in_hand", true))
	var allow_undo := bool(caps.get("allow_undo", true))
	var allow_replay := bool(caps.get("allow_replay", true))
	var allow_coach := bool(caps.get("allow_coach_demo", false))
	var allow_stages := bool(caps.get("allow_stage_select", false))
	var allow_assist := bool(caps.get("allow_aim_assist_cycle", true))
	var allow_top_down := bool(caps.get("allow_top_down", true))

	if _btn_stages != null:
		_btn_stages.visible = allow_stages
	if _btn_coach != null:
		_btn_coach.visible = allow_coach
	if _btn_glossary != null:
		_btn_glossary.visible = allow_stages
	if _btn_preset != null:
		_btn_preset.visible = allow_presets
	if _btn_bih != null:
		_btn_bih.visible = allow_bih
	if _btn_undo != null:
		_btn_undo.visible = allow_undo
		_btn_undo.text = "重打" if allow_stages else "撤销"
	if _btn_replay != null:
		_btn_replay.visible = allow_replay
	if _btn_assist != null:
		_btn_assist.visible = allow_assist
	if _btn_camera != null:
		_btn_camera.visible = allow_top_down


func set_phase_state(
	gameplay_visible: bool,
	can_shoot: bool,
	is_ball_in_hand: bool,
	is_aim_camera: bool,
	camera_mode_name: String,
	assist_name: String,
	free_preset_label: String
) -> void:
	var prev_can_shoot := _can_shoot
	_gameplay_visible = gameplay_visible
	_can_shoot = can_shoot
	_is_ball_in_hand = is_ball_in_hand
	_is_aim_camera = is_aim_camera

	if not gameplay_visible or is_ball_in_hand or not can_shoot:
		if is_spin_popover_open():
			close_spin_popover()
		if _vernier != null:
			_vernier.cancel_drag()
		if _peek_crouch_btn != null:
			_peek_crouch_btn.cancel_hold()
		if _power_gauge != null and _power_gauge.is_dragging():
			_power_gauge.cancel_active_drag(false)
	elif not is_aim_camera and _peek_crouch_btn != null:
		_peek_crouch_btn.cancel_hold()
	if not gameplay_visible:
		_clear_gesture_state()
	elif prev_can_shoot != can_shoot and not can_shoot:
		_touches.clear()

	if _btn_camera != null:
		var _unused_cam := camera_mode_name
		var next_cam := "俯视" if is_aim_camera else "实战"
		if _btn_camera.text != next_cam:
			_btn_camera.text = next_cam
			_btn_camera.icon = MobileUiTheme.get_icon("cam_top" if is_aim_camera else "cam_pro")

	if _btn_assist != null:
		var short_assist := "辅助"
		if assist_name.contains("实战"):
			short_assist = "实战"
		elif assist_name.contains("准星") or assist_name.contains("基础"):
			short_assist = "准星"
		elif assist_name.contains("盲打") or assist_name.contains("关闭"):
			short_assist = "盲打"
		elif assist_name.contains("透视") or assist_name.contains("详解"):
			short_assist = "透视"
		if _btn_assist.text != short_assist:
			_btn_assist.text = short_assist

	if _btn_preset != null:
		var short_preset := "换阵"
		if free_preset_label.contains("开球"):
			short_preset = "开球"
		elif free_preset_label.contains("切球"):
			short_preset = "切球"
		elif free_preset_label.contains("双球"):
			short_preset = "双球"
		if _btn_preset.text != short_preset:
			_btn_preset.text = short_preset

	if _btn_bih != null:
		var bih_state := 1 if is_ball_in_hand else 0
		if bih_state != _last_bih_styled_state:
			_last_bih_styled_state = bih_state
			_style_hud_icon_button(_btn_bih, "lime" if is_ball_in_hand else "dark")

	_apply_visibility_state()


func update_controls_state(
	tip_x: float,
	tip_y: float,
	elevation_deg: float,
	power_mps: float,
	charging: bool,
	min_elev: float = 0.0,
	blocker_type: String = "none",
	blocker_ball_id: int = -1
) -> void:
	_cached_tip_x = tip_x
	_cached_tip_y = tip_y
	_cached_elev = elevation_deg
	_cached_min_elev = min_elev
	_cached_blocker_type = blocker_type
	_cached_blocker_ball_id = blocker_ball_id

	var auto_lifted_rail := (blocker_type == "rail" and min_elev >= 5.5 and elevation_deg <= min_elev + 0.15)
	var auto_lifted_ball := (blocker_type == "ball" and min_elev > 3.05 and elevation_deg <= min_elev + 0.15)
	var is_lifted := auto_lifted_rail or auto_lifted_ball

	if _mini_spin_btn != null:
		_mini_spin_btn.update_state(tip_x, tip_y, elevation_deg, is_lifted)

	if _power_gauge != null and not charging:
		_power_gauge.set_display_power(power_mps)

	if is_spin_popover_open():
		_refresh_popover_controls()


func _refresh_popover_controls() -> void:
	if _popover_strike_pad != null:
		_popover_strike_pad.set_tip(_cached_tip_x, _cached_tip_y)
	if _popover_spin_lbl != null:
		var next_spin := "塞 X:%+.2f   高低 Y:%+.2f" % [_cached_tip_x, _cached_tip_y]
		if next_spin != _last_popover_spin_text:
			_last_popover_spin_text = next_spin
			_popover_spin_lbl.text = next_spin

	var auto_lifted_rail := (_cached_blocker_type == "rail" and _cached_min_elev >= 5.5 and _cached_elev <= _cached_min_elev + 0.15)
	var auto_lifted_ball := (_cached_blocker_type == "ball" and _cached_min_elev > 3.05 and _cached_elev <= _cached_min_elev + 0.15)

	_updating_popover_slider = true
	if _popover_elev_slider != null and not is_equal_approx(_popover_elev_slider.value, _cached_elev):
		_popover_elev_slider.value = _cached_elev
	if _popover_elev_lbl != null:
		var next_elev_text: String
		var lifted_state: int
		if auto_lifted_rail:
			next_elev_text = "杆角：%.0f° (贴库抬杆)" % _cached_elev
			lifted_state = 1
		elif auto_lifted_ball:
			next_elev_text = "杆角：%.0f° (过%d号抬杆)" % [_cached_elev, _cached_blocker_ball_id]
			lifted_state = 1
		else:
			next_elev_text = "杆角：%.0f°" % _cached_elev
			lifted_state = 0
		if next_elev_text != _last_popover_elev_text:
			_last_popover_elev_text = next_elev_text
			_popover_elev_lbl.text = next_elev_text
		if lifted_state != _last_popover_elev_lifted:
			_last_popover_elev_lifted = lifted_state
			_popover_elev_lbl.add_theme_color_override("font_color", Color(1.0, 0.78, 0.34) if lifted_state == 1 else Color(0.88, 0.94, 0.98))
	_updating_popover_slider = false


func set_coach_guide(enabled: bool, tip_x: float = 0.0, tip_y: float = 0.0, speed_mps: float = 0.0) -> void:
	if _mini_spin_btn != null:
		_mini_spin_btn.set_coach_guide(enabled, tip_x, tip_y)
	if _popover_strike_pad != null:
		_popover_strike_pad.set_coach_guide(enabled, tip_x, tip_y)
	if _power_gauge != null:
		_power_gauge.set_coach_guide(enabled, speed_mps)


func open_spin_popover() -> void:
	if not _active or not _gameplay_visible or _is_ball_in_hand or _ai_turn_locked:
		return
	_clear_gesture_state()
	if _peek_crouch_btn != null:
		_peek_crouch_btn.cancel_hold()
	if _spin_popover_overlay != null:
		_spin_popover_overlay.visible = true
	if _mini_spin_btn != null:
		_mini_spin_btn.set_popover_open(true)
	_refresh_popover_controls()


func close_spin_popover() -> void:
	if _popover_strike_pad != null:
		_popover_strike_pad.cancel_touch()
	if _spin_popover_overlay != null:
		_spin_popover_overlay.visible = false
	if _mini_spin_btn != null:
		_mini_spin_btn.set_popover_open(false)


func is_spin_popover_open() -> bool:
	return _spin_popover_overlay != null and _spin_popover_overlay.visible


func set_stroke_calibrator(cal: StrokeCalibrator, realistic_enabled: bool) -> void:
	_stroke_calibrator = cal
	_realistic_stroke_enabled = realistic_enabled
	_stroke_live_bias = 0.0
	_stroke_live_quality = "steady"
	_last_stroke_result.clear()
	if _power_gauge != null:
		_power_gauge.set_stroke_calibrator(cal, realistic_enabled)


func consume_last_stroke_result() -> Dictionary:
	if not _realistic_stroke_enabled or _last_stroke_result.is_empty():
		_last_stroke_result.clear()
		return {}
	var out := _last_stroke_result.duplicate(true)
	_last_stroke_result.clear()
	return out


func set_strike_tip_limits(max_offset: float, allow_miscue: bool) -> void:
	if _popover_strike_pad != null:
		_popover_strike_pad.set_tip_limits(max_offset, allow_miscue)


func get_active_bow_pull_ratio() -> float:
	if _power_gauge != null and _power_gauge.is_dragging() and not _power_gauge._in_cancel_zone:
		return _power_gauge._pull_ratio
	return 0.0


func simulate_vernier_drag(dy: float) -> void:
	if not _active or _vernier == null:
		return
	_vernier.apply_drag_delta(dy)


func simulate_power_drag(pull_ratio: float, cancel: bool = false, release: bool = true) -> void:
	if not _active or _power_gauge == null:
		return
	_power_gauge.simulate_drag(pull_ratio, cancel, release)


func set_post_shot_actions_visible(show_review: bool, show_retry: bool, review_active: bool = false) -> void:
	_post_show_review = show_review
	_post_show_retry = show_retry
	_post_review_active = review_active
	if _btn_post_review != null:
		_btn_post_review.visible = show_review
		_btn_post_review.text = "关闭复盘" if review_active else "误差复盘"
		_style_hud_icon_button(_btn_post_review, "cyan" if review_active else "dark")
	if _btn_post_retry != null:
		_btn_post_retry.visible = show_retry
	_apply_visibility_state()


func set_sandbox_hud_state(active: bool, consecutive_hits: int = 0, mastered: bool = false, physics_lab_on: bool = false) -> void:
	_sandbox_active = active
	_sandbox_hits = maxi(0, consecutive_hits)
	_sandbox_mastered = mastered
	_sandbox_lab_on = physics_lab_on
	if _sandbox_status_lbl != null:
		if mastered:
			_sandbox_status_lbl.text = "已掌握 (%d/3)！点右侧返回" % _sandbox_hits
			_sandbox_status_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME)
		else:
			_sandbox_status_lbl.text = "单杆沙盒 · 连进 %d/3" % _sandbox_hits
			_sandbox_status_lbl.add_theme_color_override("font_color", MobileUiTheme.STREET_ORANGE)
	if _btn_sandbox_lab != null:
		_btn_sandbox_lab.text = "物理透视:开" if physics_lab_on else "物理透视:关"
		_style_hud_icon_button(_btn_sandbox_lab, "cyan" if physics_lab_on else "dark")
	_apply_visibility_state()


func set_aim_stub_hint(text: String) -> void:
	_aim_stub_hint_text = MobileUiTheme.sanitize_mobile_text(text)
	if _aim_stub_hint_lbl != null:
		_aim_stub_hint_lbl.text = _aim_stub_hint_text
	_apply_visibility_state()


# ---------------------------------------------------------------------------
# Multi-Touch Widget Capture (_input) & Open-Table Gestures (_unhandled_input)
# ---------------------------------------------------------------------------
# In Godot 4, Control._gui_input only receives Mouse events (including emulated
# mouse from finger 0), NOT InputEventScreenTouch/ScreenDrag. Capturing raw
# multi-touch events in _input gives true multi-finger precision, out-of-bounds
# drag tracking (e.g., swipe-left-to-cancel on PullPowerGauge), and clean
# separation from open-table gestures.

func _to_control_local(ctrl: Control, canvas_pos: Vector2) -> Vector2:
	return ctrl.get_global_transform_with_canvas().affine_inverse() * canvas_pos


func _is_point_on_control(ctrl: Control, canvas_pos: Vector2) -> bool:
	if ctrl == null or not ctrl.is_visible_in_tree():
		return false
	return ctrl.get_global_rect().has_point(canvas_pos)


func _input(event: InputEvent) -> void:
	if not _active or not _gameplay_visible:
		return

	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		var idx := st.index
		var pos := st.position

		# Always deliver release to whichever custom touch control owns this finger (even outside bounds!).
		if not st.pressed:
			if _power_gauge != null and idx == _power_gauge.active_touch_index:
				_power_gauge.handle_screen_touch(idx, false, _to_control_local(_power_gauge, pos))
				get_viewport().set_input_as_handled()
				return
			if _vernier != null and idx == _vernier.active_touch_index:
				_vernier.handle_screen_touch(idx, false, _to_control_local(_vernier, pos))
				get_viewport().set_input_as_handled()
				return
			if _peek_crouch_btn != null and idx == _peek_crouch_btn.active_touch_index:
				_peek_crouch_btn.handle_screen_touch(idx, false, _to_control_local(_peek_crouch_btn, pos))
				get_viewport().set_input_as_handled()
				return
			if _mini_spin_btn != null and idx == _mini_spin_btn.active_touch_index:
				_mini_spin_btn.handle_screen_touch(idx, false, _to_control_local(_mini_spin_btn, pos))
				get_viewport().set_input_as_handled()
				return
			if _popover_strike_pad != null and idx == _popover_strike_pad.get_active_touch_index():
				_popover_strike_pad.end_touch(idx)
				get_viewport().set_input_as_handled()
				return
			if _ui_ignored_touches.has(idx):
				_ui_ignored_touches.erase(idx)
			return

		# Touch pressed: route to Spin Popover first when open.
		if is_spin_popover_open():
			if _is_point_on_control(_popover_strike_pad, pos):
				_popover_strike_pad.begin_touch(idx, _to_control_local(_popover_strike_pad, pos))
				get_viewport().set_input_as_handled()
				return
			if not _is_point_on_control(_popover_card, pos):
				close_spin_popover()
				get_viewport().set_input_as_handled()
				return
			# Touch inside popover card (slider / reset / done buttons) uses Godot's standard button/slider GUI handling.
			_ui_ignored_touches[idx] = true
			return

		# Touch pressed on custom tactile controls.
		if _can_shoot and not _is_ball_in_hand and not _ai_turn_locked:
			if _is_point_on_control(_power_gauge, pos):
				if _power_gauge.handle_screen_touch(idx, true, _to_control_local(_power_gauge, pos)):
					get_viewport().set_input_as_handled()
					return
			if _is_point_on_control(_vernier, pos):
				if _vernier.handle_screen_touch(idx, true, _to_control_local(_vernier, pos)):
					get_viewport().set_input_as_handled()
					return
			if _is_aim_camera and _is_point_on_control(_peek_crouch_btn, pos):
				if _peek_crouch_btn.handle_screen_touch(idx, true, _to_control_local(_peek_crouch_btn, pos)):
					haptic_ui_tap.emit()
					get_viewport().set_input_as_handled()
					return
			if _is_point_on_control(_mini_spin_btn, pos):
				if _mini_spin_btn.handle_screen_touch(idx, true, _to_control_local(_mini_spin_btn, pos)):
					get_viewport().set_input_as_handled()
					return

		# Touch pressed on top floating strip buttons, Ball-in-Hand bar, post-shot bar, or sandbox bar:
		# allow Godot's button press via emulated mouse, but prevent open-table aim leak.
		if (
			_is_point_on_control(_top_left_bar, pos)
			or _is_point_on_control(_top_right_bar, pos)
			or _is_point_on_control(_bih_bar, pos)
			or _is_point_on_control(_post_shot_bar, pos)
			or _is_point_on_control(_sandbox_bar, pos)
		):
			_ui_ignored_touches[idx] = true
			return

	elif event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		var idx := sd.index
		var pos := sd.position
		if _power_gauge != null and idx == _power_gauge.active_touch_index:
			_power_gauge.handle_screen_drag(idx, _to_control_local(_power_gauge, pos))
			get_viewport().set_input_as_handled()
			return
		if _vernier != null and idx == _vernier.active_touch_index:
			_vernier.handle_screen_drag(idx, _to_control_local(_vernier, pos))
			get_viewport().set_input_as_handled()
			return
		if _popover_strike_pad != null and idx == _popover_strike_pad.get_active_touch_index():
			_popover_strike_pad.move_touch(idx, _to_control_local(_popover_strike_pad, pos))
			get_viewport().set_input_as_handled()
			return
		if _mini_spin_btn != null and idx == _mini_spin_btn.active_touch_index:
			get_viewport().set_input_as_handled()
			return
		if _peek_crouch_btn != null and idx == _peek_crouch_btn.active_touch_index:
			get_viewport().set_input_as_handled()
			return
		if _ui_ignored_touches.has(idx):
			return


func _unhandled_input(event: InputEvent) -> void:
	if not _active or not _gameplay_visible or is_spin_popover_open():
		return

	if event is InputEventScreenTouch:
		_handle_open_screen_touch(event as InputEventScreenTouch)
		return
	if event is InputEventScreenDrag:
		_handle_open_screen_drag(event as InputEventScreenDrag)
		return

	# Desktop --mobile-preview mouse fallback ONLY on non-mobile platforms (never fires on Android).
	if not GraphicsSettings.is_mobile_platform() and _touches.is_empty():
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION:
				return
			_handle_preview_mouse_button(mb)
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if mm.device == InputEvent.DEVICE_ID_EMULATION:
				return
			_handle_preview_mouse_motion(mm)


func _handle_open_screen_touch(st: InputEventScreenTouch) -> void:
	if _ui_ignored_touches.has(st.index):
		return
	if _vernier != null and st.index == _vernier.active_touch_index:
		return
	if _peek_crouch_btn != null and st.index == _peek_crouch_btn.active_touch_index:
		return
	if _power_gauge != null and st.index == _power_gauge.active_touch_index:
		return
	if _mini_spin_btn != null and st.index == _mini_spin_btn.active_touch_index:
		return

	if st.pressed:
		_touches[st.index] = st.position
		if _touches.size() == 1:
			if _is_ball_in_hand:
				bih_cursor_moved.emit(st.position)
			elif _can_shoot and not _ai_turn_locked and not _is_aim_camera:
				aim_point_screen.emit(st.position)
		elif _touches.size() == 2:
			_snapshot_pinch_pair()
		get_viewport().set_input_as_handled()
	else:
		if _touches.has(st.index):
			_touches.erase(st.index)
			if _touches.size() == 2:
				_snapshot_pinch_pair()
			get_viewport().set_input_as_handled()


func _handle_open_screen_drag(sd: InputEventScreenDrag) -> void:
	if not _touches.has(sd.index):
		if _is_ball_in_hand and not _ui_ignored_touches.has(sd.index) and _touches.is_empty():
			_touches[sd.index] = sd.position
		else:
			return
	var prev_pos: Vector2 = _touches[sd.index]
	var rel := sd.position - prev_pos
	_touches[sd.index] = sd.position

	if _touches.size() == 1:
		if _is_ball_in_hand:
			bih_cursor_moved.emit(sd.position)
		elif _can_shoot and not _ai_turn_locked and _is_aim_camera:
			aim_yaw_delta.emit(rel.x * OPEN_AIM_YAW_SENS)
		elif _can_shoot and not _ai_turn_locked and not _is_aim_camera:
			aim_point_screen.emit(sd.position)
		else:
			orbit_drag.emit(rel)
	elif _touches.size() >= 2:
		var keys := _touches.keys()
		var p0: Vector2 = _touches[keys[0]]
		var p1: Vector2 = _touches[keys[1]]
		var mid := (p0 + p1) * 0.5
		var dist := p0.distance_to(p1)
		var mid_delta := mid - _pinch_prev_mid
		var dist_delta := dist - _pinch_prev_dist
		_pinch_prev_mid = mid
		_pinch_prev_dist = dist
		if mid_delta.length_squared() > 0.01:
			orbit_drag.emit(mid_delta)
		if absf(dist_delta) > 0.1:
			zoom_delta.emit(dist_delta * OPEN_PINCH_ZOOM_SENS)

	get_viewport().set_input_as_handled()


func _handle_preview_mouse_button(mb: InputEventMouseButton) -> void:
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
		zoom_delta.emit(1.0)
		get_viewport().set_input_as_handled()
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
		zoom_delta.emit(-1.0)
		get_viewport().set_input_as_handled()
		return
	if mb.button_index == MOUSE_BUTTON_RIGHT:
		_mouse_orbit_dragging = mb.pressed
		get_viewport().set_input_as_handled()
		return
	if mb.button_index == MOUSE_BUTTON_LEFT:
		_mouse_open_dragging = mb.pressed
		if mb.pressed:
			if _is_ball_in_hand:
				bih_cursor_moved.emit(mb.position)
			elif _can_shoot and not _ai_turn_locked and not _is_aim_camera:
				aim_point_screen.emit(mb.position)
		get_viewport().set_input_as_handled()


func _handle_preview_mouse_motion(mm: InputEventMouseMotion) -> void:
	if _mouse_orbit_dragging:
		orbit_drag.emit(mm.relative)
		get_viewport().set_input_as_handled()
		return
	if _mouse_open_dragging:
		if _is_ball_in_hand:
			bih_cursor_moved.emit(mm.position)
		elif _can_shoot and not _ai_turn_locked and _is_aim_camera:
			aim_yaw_delta.emit(mm.relative.x * OPEN_AIM_YAW_SENS)
		elif _can_shoot and not _ai_turn_locked and not _is_aim_camera:
			aim_point_screen.emit(mm.position)
		else:
			orbit_drag.emit(mm.relative)
		get_viewport().set_input_as_handled()


func _snapshot_pinch_pair() -> void:
	var keys := _touches.keys()
	if keys.size() < 2:
		return
	var p0: Vector2 = _touches[keys[0]]
	var p1: Vector2 = _touches[keys[1]]
	_pinch_prev_mid = (p0 + p1) * 0.5
	_pinch_prev_dist = p0.distance_to(p1)


func _clear_gesture_state() -> void:
	_touches.clear()
	_ui_ignored_touches.clear()
	_mouse_open_dragging = false
	_mouse_orbit_dragging = false


# ---------------------------------------------------------------------------
# UI Construction & Safe-Area Layout
# ---------------------------------------------------------------------------

func _apply_visibility_state() -> void:
	if _root != null:
		_root.visible = _active and _gameplay_visible
	var show_shoot_widgets := _active and _gameplay_visible and _can_shoot and not _is_ball_in_hand and not _ai_turn_locked
	if _vernier != null:
		_vernier.visible = show_shoot_widgets
		_vernier.set_interact_enabled(show_shoot_widgets)
	var show_peek := show_shoot_widgets and _is_aim_camera
	if _peek_crouch_btn != null:
		_peek_crouch_btn.visible = show_peek
		_peek_crouch_btn.set_interact_enabled(show_peek)
	if _right_shoot_box != null:
		_right_shoot_box.visible = show_shoot_widgets
	if _power_gauge != null:
		_power_gauge.set_interact_enabled(show_shoot_widgets)
	if _cancel_badge != null and not show_shoot_widgets:
		_cancel_badge.visible = false
	if _bih_bar != null:
		_bih_bar.visible = _active and _gameplay_visible and _is_ball_in_hand
	var show_post := (
		_active
		and _gameplay_visible
		and not _sandbox_active
		and not _is_ball_in_hand
		and (_post_show_review or _post_show_retry)
	)
	if _post_shot_bar != null:
		_post_shot_bar.visible = show_post
	if _sandbox_bar != null:
		_sandbox_bar.visible = _active and _gameplay_visible and _sandbox_active
	if _aim_stub_hint_panel != null:
		var show_hint := (
			not _aim_stub_hint_text.is_empty()
			and _active
			and _gameplay_visible
			and not _is_ball_in_hand
			and not _ai_turn_locked
		)
		_aim_stub_hint_panel.visible = show_hint
		if show_hint:
			var bot := -70 if show_post else -14
			_aim_stub_hint_panel.offset_bottom = bot
			_aim_stub_hint_panel.offset_top = bot - 30
	if _btn_assist != null:
		_btn_assist.visible = bool(_caps.get("allow_aim_assist_cycle", true))
	if _btn_camera != null:
		_btn_camera.visible = bool(_caps.get("allow_top_down", true))


func _update_safe_area_layout() -> void:
	if _safe_margin == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var vp_size := vp.get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return

	var aspect := vp_size.x / vp_size.y
	var margin_l := 16.0
	var margin_r := 16.0
	var margin_t := 12.0
	var margin_b := 14.0

	# Enforce >= 36px horizontal inset on 20:9+ ultra-wide screens (Xiaomi 15 Pro punch-hole + curved corners).
	if aspect >= 1.95:
		margin_l = 36.0
		margin_r = 36.0
	elif aspect >= 1.75:
		margin_l = 22.0
		margin_r = 22.0

	if DisplayServer.get_name() != "headless":
		var screen_sz := Vector2(DisplayServer.screen_get_size())
		var safe := DisplayServer.get_display_safe_area()
		if screen_sz.x > 1.0 and screen_sz.y > 1.0 and safe.size.x > 0 and safe.size.y > 0:
			var sx := vp_size.x / screen_sz.x
			var sy := vp_size.y / screen_sz.y
			var inset_l := maxf(0.0, float(safe.position.x) * sx)
			var inset_r := maxf(0.0, (screen_sz.x - float(safe.position.x + safe.size.x)) * sx)
			var inset_t := maxf(0.0, float(safe.position.y) * sy)
			var inset_b := maxf(0.0, (screen_sz.y - float(safe.position.y + safe.size.y)) * sy)
			var sym_h := minf(maxf(inset_l, inset_r) + 8.0, 96.0)
			margin_l = maxf(margin_l, sym_h if sym_h > 8.0 else inset_l + 8.0)
			margin_r = maxf(margin_r, sym_h if sym_h > 8.0 else inset_r + 8.0)
			margin_t = maxf(margin_t, inset_t + 8.0)
			margin_b = maxf(margin_b, inset_b + 8.0)

	_safe_margin.add_theme_constant_override("margin_left", int(round(margin_l)))
	_safe_margin.add_theme_constant_override("margin_right", int(round(margin_r)))
	_safe_margin.add_theme_constant_override("margin_top", int(round(margin_t)))
	_safe_margin.add_theme_constant_override("margin_bottom", int(round(margin_b)))

	if _popover_card != null:
		var pop_w := minf(344.0, vp_size.x - 160.0)
		var pop_h := minf(414.0, vp_size.y - 48.0)
		_popover_card.offset_right = -int(round(margin_r + 106.0))
		_popover_card.offset_left = _popover_card.offset_right - int(round(pop_w))
		_popover_card.offset_top = -int(round(pop_h * 0.5))
		_popover_card.offset_bottom = int(round(pop_h * 0.5))


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "MobileControlsRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_safe_margin = MarginContainer.new()
	_safe_margin.name = "SafeAreaMargin"
	_safe_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_safe_margin)

	_safe_overlay = Control.new()
	_safe_overlay.name = "SafeAreaOverlay"
	_safe_overlay.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_safe_overlay.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_safe_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_margin.add_child(_safe_overlay)

	_build_top_action_strips()
	_build_sandbox_bar()
	_build_left_vernier()
	_build_right_shoot_cluster()
	_build_post_shot_bar()
	_build_aim_stub_hint()
	_build_bih_bar()
	_build_spin_popover()


func _build_top_action_strips() -> void:
	# Left floating Scheme B chamfered vector icon toolbar.
	var left_bar := HBoxContainer.new()
	_top_left_bar = left_bar
	left_bar.name = "TopLeftStrip"
	left_bar.anchor_left = 0.0
	left_bar.anchor_top = 0.0
	left_bar.offset_left = 0
	left_bar.offset_top = 0
	left_bar.offset_bottom = 44
	left_bar.add_theme_constant_override("separation", 6)
	left_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_overlay.add_child(left_bar)

	_btn_menu = _make_hud_icon_button("menu", "菜单", "main_menu", "dark")
	left_bar.add_child(_btn_menu)

	_btn_stages = _make_hud_icon_button("academy", "课程", "stage_select", "dark")
	_btn_stages.visible = false
	left_bar.add_child(_btn_stages)

	_btn_coach = _make_hud_icon_button("play", "示范", "coach_demo", "orange")
	_btn_coach.visible = false
	left_bar.add_child(_btn_coach)

	_btn_glossary = _make_hud_icon_button("book", "术语", "open_glossary", "cyan")
	_btn_glossary.visible = false
	left_bar.add_child(_btn_glossary)

	_btn_preset = _make_hud_icon_button("table", "换阵", "cycle_free_preset", "dark")
	left_bar.add_child(_btn_preset)

	_btn_undo = _make_hud_icon_button("reset", "撤销", "undo", "dark")
	left_bar.add_child(_btn_undo)

	_btn_replay = _make_hud_icon_button("replay", "回放", "replay", "dark")
	left_bar.add_child(_btn_replay)

	# Right floating Scheme B chamfered vector icon toolbar.
	var right_bar := HBoxContainer.new()
	_top_right_bar = right_bar
	right_bar.name = "TopRightStrip"
	right_bar.anchor_left = 1.0
	right_bar.anchor_right = 1.0
	right_bar.anchor_top = 0.0
	right_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	right_bar.offset_right = 0
	right_bar.offset_top = 0
	right_bar.offset_bottom = 44
	right_bar.add_theme_constant_override("separation", 6)
	right_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_overlay.add_child(right_bar)

	_btn_camera = _make_hud_icon_button("cam_top", "俯视", "toggle_camera", "dark")
	right_bar.add_child(_btn_camera)

	_btn_assist = _make_hud_icon_button("target", "实战", "assist", "dark")
	right_bar.add_child(_btn_assist)

	_btn_bih = _make_hud_icon_button("target", "摆球", "ball_in_hand", "dark")
	right_bar.add_child(_btn_bih)

	_btn_equipment = _make_hud_icon_button("cue", "器材", "open_equipment", "dark")
	right_bar.add_child(_btn_equipment)

	_btn_settings = _make_hud_icon_button("gear", "设置", "open_settings", "dark")
	right_bar.add_child(_btn_settings)


func _build_left_vernier() -> void:
	_vernier = VernierWheel.new()
	_vernier.name = "VernierWheel"
	_vernier.ui_font = _ui_font
	_vernier.anchor_left = 0.0
	_vernier.anchor_right = 0.0
	_vernier.anchor_top = 0.5
	_vernier.anchor_bottom = 0.5
	_vernier.offset_left = 0
	_vernier.offset_right = 64
	_vernier.offset_top = -146
	_vernier.offset_bottom = 174
	_vernier.yaw_delta.connect(func(d: float) -> void: aim_yaw_delta.emit(d))
	_vernier.tick_crossed.connect(func(is_major: bool) -> void: haptic_vernier_tick.emit(is_major))
	_safe_overlay.add_child(_vernier)

	_peek_crouch_btn = PeekCrouchButton.new()
	_peek_crouch_btn.name = "PeekCrouchButton"
	_peek_crouch_btn.ui_font = _ui_font
	_peek_crouch_btn.anchor_left = 0.0
	_peek_crouch_btn.anchor_right = 0.0
	_peek_crouch_btn.anchor_top = 0.5
	_peek_crouch_btn.anchor_bottom = 0.5
	_peek_crouch_btn.offset_left = 0
	_peek_crouch_btn.offset_right = 64
	_peek_crouch_btn.offset_top = 184
	_peek_crouch_btn.offset_bottom = 246
	_peek_crouch_btn.hold_changed.connect(func(active: bool) -> void:
		peek_crouch_changed.emit(active)
	)
	_safe_overlay.add_child(_peek_crouch_btn)


func _build_post_shot_bar() -> void:
	_post_shot_bar = PanelContainer.new()
	_post_shot_bar.name = "PostShotActionsBar"
	_post_shot_bar.anchor_left = 0.5
	_post_shot_bar.anchor_right = 0.5
	_post_shot_bar.anchor_top = 1.0
	_post_shot_bar.anchor_bottom = 1.0
	_post_shot_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_post_shot_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_post_shot_bar.offset_left = -168
	_post_shot_bar.offset_right = 168
	_post_shot_bar.offset_bottom = -10
	_post_shot_bar.offset_top = -62
	_post_shot_bar.visible = false
	_post_shot_bar.mouse_filter = Control.MOUSE_FILTER_STOP

	var st := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN, 2, 3, 4, Vector2(4, 4))
	st.content_margin_left = 10
	st.content_margin_right = 10
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	_post_shot_bar.add_theme_stylebox_override("panel", st)
	_safe_overlay.add_child(_post_shot_bar)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 10)
	_post_shot_bar.add_child(hbox)

	_btn_post_review = MobileUiTheme.make_icon_button("info", "误差复盘", "dark", 14)
	_btn_post_review.focus_mode = Control.FOCUS_NONE
	_btn_post_review.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_post_review.custom_minimum_size = Vector2(126, 40)
	_btn_post_review.pressed.connect(func() -> void:
		haptic_ui_tap.emit()
		action_requested.emit("toggle_error_review")
	)
	hbox.add_child(_btn_post_review)

	_btn_post_retry = MobileUiTheme.make_icon_button("play", "沙盒练此杆", "lime", 14)
	_btn_post_retry.focus_mode = Control.FOCUS_NONE
	_btn_post_retry.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_post_retry.custom_minimum_size = Vector2(138, 40)
	_btn_post_retry.pressed.connect(func() -> void:
		haptic_ui_tap.emit()
		action_requested.emit("enter_retry_sandbox")
	)
	hbox.add_child(_btn_post_retry)


func _build_sandbox_bar() -> void:
	_sandbox_bar = PanelContainer.new()
	_sandbox_bar.name = "SandboxCompactBar"
	_sandbox_bar.anchor_left = 0.5
	_sandbox_bar.anchor_right = 0.5
	_sandbox_bar.anchor_top = 0.0
	_sandbox_bar.anchor_bottom = 0.0
	_sandbox_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_sandbox_bar.offset_left = -316
	_sandbox_bar.offset_right = 316
	_sandbox_bar.offset_top = 52
	_sandbox_bar.offset_bottom = 98
	_sandbox_bar.visible = false
	_sandbox_bar.mouse_filter = Control.MOUSE_FILTER_STOP

	var st := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.STREET_ORANGE, 2, 3, 4, Vector2(4, 4))
	st.content_margin_left = 12
	st.content_margin_right = 10
	st.content_margin_top = 5
	st.content_margin_bottom = 5
	_sandbox_bar.add_theme_stylebox_override("panel", st)
	_safe_overlay.add_child(_sandbox_bar)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 8)
	_sandbox_bar.add_child(hbox)

	hbox.add_child(MobileUiTheme.make_icon_rect("sandbox", 16, MobileUiTheme.STREET_ORANGE))
	_sandbox_status_lbl = _make_label("单杆沙盒 · 连进 0/3", 13, MobileUiTheme.STREET_ORANGE)
	_sandbox_status_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	hbox.add_child(_sandbox_status_lbl)

	_btn_sandbox_reset = MobileUiTheme.make_icon_button("reset", "重摆此杆", "dark", 13)
	_btn_sandbox_reset.focus_mode = Control.FOCUS_NONE
	_btn_sandbox_reset.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_sandbox_reset.custom_minimum_size = Vector2(96, 34)
	_btn_sandbox_reset.pressed.connect(func() -> void:
		haptic_ui_tap.emit()
		action_requested.emit("sandbox_reset_shot")
	)
	hbox.add_child(_btn_sandbox_reset)

	_btn_sandbox_lab = MobileUiTheme.make_icon_button("target", "物理透视:关", "dark", 13)
	_btn_sandbox_lab.focus_mode = Control.FOCUS_NONE
	_btn_sandbox_lab.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_sandbox_lab.custom_minimum_size = Vector2(114, 34)
	_btn_sandbox_lab.pressed.connect(func() -> void:
		haptic_ui_tap.emit()
		action_requested.emit("sandbox_toggle_physics_lab")
	)
	hbox.add_child(_btn_sandbox_lab)

	_btn_sandbox_exit = MobileUiTheme.make_icon_button("play", "返回原局", "lime", 13)
	_btn_sandbox_exit.focus_mode = Control.FOCUS_NONE
	_btn_sandbox_exit.mouse_filter = Control.MOUSE_FILTER_STOP
	_btn_sandbox_exit.custom_minimum_size = Vector2(108, 34)
	_btn_sandbox_exit.pressed.connect(func() -> void:
		haptic_ui_tap.emit()
		action_requested.emit("exit_retry_sandbox")
	)
	hbox.add_child(_btn_sandbox_exit)


func _build_right_shoot_cluster() -> void:
	_right_shoot_box = VBoxContainer.new()
	_right_shoot_box.name = "RightShootCluster"
	_right_shoot_box.anchor_left = 1.0
	_right_shoot_box.anchor_right = 1.0
	_right_shoot_box.anchor_top = 1.0
	_right_shoot_box.anchor_bottom = 1.0
	_right_shoot_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_right_shoot_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_right_shoot_box.offset_right = 0
	_right_shoot_box.offset_left = -86
	_right_shoot_box.offset_bottom = -8
	_right_shoot_box.offset_top = -466
	_right_shoot_box.add_theme_constant_override("separation", 10)
	_right_shoot_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_overlay.add_child(_right_shoot_box)

	_mini_spin_btn = MiniSpinButton.new()
	_mini_spin_btn.name = "MiniSpinButton"
	_mini_spin_btn.ui_font = _ui_font
	_mini_spin_btn.tapped.connect(func() -> void:
		if is_spin_popover_open():
			close_spin_popover()
		else:
			open_spin_popover()
	)
	_right_shoot_box.add_child(_mini_spin_btn)

	_power_gauge = PullPowerGauge.new()
	_power_gauge.name = "PullPowerGauge"
	_power_gauge.ui_font = _ui_font
	_power_gauge.drag_started.connect(func(p: float) -> void: charge_started.emit(p))
	_power_gauge.drag_changed.connect(func(p: float) -> void: charge_changed.emit(p))
	_power_gauge.drag_released.connect(func(p: float) -> void: charge_released.emit(p))
	_power_gauge.drag_cancelled.connect(func() -> void: charge_cancelled.emit())
	_power_gauge.drag_visual_state_changed.connect(_on_power_visual_state_changed)
	_power_gauge.notch_crossed.connect(func(r: float) -> void: haptic_power_notch.emit(r))
	_power_gauge.bow_tick_crossed.connect(func(r: float, pulling_back: bool) -> void: haptic_power_bow_tick.emit(r, pulling_back))
	_power_gauge.bow_max_reached.connect(func() -> void: haptic_power_bow_max.emit())
	_power_gauge.cancel_zone_entered.connect(func() -> void: haptic_cancel_zone.emit())
	_power_gauge.stroke_live_updated.connect(func(bias: float, quality: String) -> void:
		_stroke_live_bias = bias
		_stroke_live_quality = quality
	)
	_power_gauge.stroke_result_ready.connect(func(res: Dictionary) -> void:
		_last_stroke_result = res.duplicate(true) if not res.is_empty() else {}
	)
	_power_gauge.stroke_cleared.connect(func() -> void:
		_stroke_live_bias = 0.0
		_stroke_live_quality = "steady"
		_last_stroke_result.clear()
	)
	if _stroke_calibrator != null:
		_power_gauge.set_stroke_calibrator(_stroke_calibrator, _realistic_stroke_enabled)
	_right_shoot_box.add_child(_power_gauge)

	# Floating cancel badge to the left of the power gauge while pulling.
	_cancel_badge = PanelContainer.new()
	_cancel_badge.name = "PowerCancelBadge"
	_cancel_badge.anchor_left = 1.0
	_cancel_badge.anchor_right = 1.0
	_cancel_badge.anchor_top = 1.0
	_cancel_badge.anchor_bottom = 1.0
	_cancel_badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_cancel_badge.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_cancel_badge.offset_right = -102
	_cancel_badge.offset_left = -226
	_cancel_badge.offset_bottom = -164
	_cancel_badge.offset_top = -212
	_cancel_badge.visible = false
	_cancel_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_overlay.add_child(_cancel_badge)

	var cancel_hb := HBoxContainer.new()
	cancel_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	cancel_hb.add_theme_constant_override("separation", 6)
	cancel_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cancel_badge.add_child(cancel_hb)
	cancel_hb.add_child(MobileUiTheme.make_icon_rect("close", 14, MobileUiTheme.TEXT_PRIMARY))

	_cancel_badge_lbl = _make_label("滑此取消", 14, MobileUiTheme.TEXT_PRIMARY)
	_cancel_badge_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_cancel_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_cancel_badge_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	cancel_hb.add_child(_cancel_badge_lbl)
	_style_cancel_badge(false)


func _on_power_visual_state_changed(dragging: bool, in_cancel_zone: bool) -> void:
	if _cancel_badge == null:
		return
	_cancel_badge.visible = dragging and _active and _gameplay_visible
	_style_cancel_badge(in_cancel_zone)


func _style_cancel_badge(armed_cancel: bool) -> void:
	if _cancel_badge == null:
		return
	var state := 1 if armed_cancel else 0
	if state == _last_cancel_armed:
		return
	_last_cancel_armed = state
	if _cancel_style_armed == null:
		_cancel_style_armed = MobileUiTheme.make_panel_style(Color("C81D3D"), Color.WHITE, 2, 0, 4, Vector2(4, 4))
		_cancel_style_armed.content_margin_left = 12
		_cancel_style_armed.content_margin_right = 12
		_cancel_style_armed.content_margin_top = 8
		_cancel_style_armed.content_margin_bottom = 8
	if _cancel_style_idle == null:
		_cancel_style_idle = MobileUiTheme.make_panel_style(Color("36101B"), MobileUiTheme.DANGER_RED, 2, 0, 4, Vector2(3, 3))
		_cancel_style_idle.content_margin_left = 12
		_cancel_style_idle.content_margin_right = 12
		_cancel_style_idle.content_margin_top = 8
		_cancel_style_idle.content_margin_bottom = 8
	_cancel_badge.add_theme_stylebox_override("panel", _cancel_style_armed if armed_cancel else _cancel_style_idle)
	if _cancel_badge_lbl != null:
		_cancel_badge_lbl.text = "松手取消" if armed_cancel else "滑此取消"
		_cancel_badge_lbl.add_theme_color_override("font_color", Color.WHITE if armed_cancel else Color("FF8AA0"))


func _build_aim_stub_hint() -> void:
	_aim_stub_hint_panel = PanelContainer.new()
	_aim_stub_hint_panel.name = "AimStubHintPill"
	_aim_stub_hint_panel.anchor_left = 0.5
	_aim_stub_hint_panel.anchor_right = 0.5
	_aim_stub_hint_panel.anchor_top = 1.0
	_aim_stub_hint_panel.anchor_bottom = 1.0
	_aim_stub_hint_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_aim_stub_hint_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_aim_stub_hint_panel.offset_left = -200
	_aim_stub_hint_panel.offset_right = 200
	_aim_stub_hint_panel.offset_bottom = -14
	_aim_stub_hint_panel.offset_top = -44
	_aim_stub_hint_panel.visible = false
	_aim_stub_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.STREET_ORANGE, 2, 0, 3, Vector2(3, 3))
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	_aim_stub_hint_panel.add_theme_stylebox_override("panel", st)
	_safe_overlay.add_child(_aim_stub_hint_panel)

	_aim_stub_hint_lbl = _make_label("", 12, MobileUiTheme.STREET_ORANGE)
	_aim_stub_hint_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_aim_stub_hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_aim_stub_hint_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_aim_stub_hint_panel.add_child(_aim_stub_hint_lbl)


func _build_bih_bar() -> void:
	_bih_bar = PanelContainer.new()
	_bih_bar.name = "BallInHandBar"
	_bih_bar.anchor_left = 0.5
	_bih_bar.anchor_right = 0.5
	_bih_bar.anchor_top = 1.0
	_bih_bar.anchor_bottom = 1.0
	_bih_bar.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_bih_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	var half_w := 264 if _bih_cancel_allowed else 218
	_bih_bar.offset_left = -half_w
	_bih_bar.offset_right = half_w
	_bih_bar.offset_bottom = -12
	_bih_bar.offset_top = -82
	_bih_bar.visible = false
	_bih_bar.mouse_filter = Control.MOUSE_FILTER_STOP

	_bih_bar_style_valid = MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME, 2, 3, 4, Vector2(5, 5))
	_bih_bar_style_valid.content_margin_left = 18
	_bih_bar_style_valid.content_margin_right = 14
	_bih_bar_style_valid.content_margin_top = 10
	_bih_bar_style_valid.content_margin_bottom = 10

	_bih_bar_style_invalid = MobileUiTheme.make_panel_style(Color("240B12"), MobileUiTheme.DANGER_RED, 2, 3, 4, Vector2(5, 5))
	_bih_bar_style_invalid.content_margin_left = 18
	_bih_bar_style_invalid.content_margin_right = 14
	_bih_bar_style_invalid.content_margin_top = 10
	_bih_bar_style_invalid.content_margin_bottom = 10

	_bih_bar.add_theme_stylebox_override("panel", _bih_bar_style_valid)
	_safe_overlay.add_child(_bih_bar)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 12)
	_bih_bar.add_child(hbox)

	_bih_hint_lbl = _make_label("拖动台面摆放白球", 15, MobileUiTheme.TEXT_PRIMARY)
	_bih_hint_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	hbox.add_child(_bih_hint_lbl)

	var ok_btn := MobileUiTheme.make_icon_button("check", "确认摆球", "lime", 15)
	_bih_ok_btn = ok_btn
	ok_btn.focus_mode = Control.FOCUS_NONE
	ok_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	ok_btn.custom_minimum_size = Vector2(140, 46)
	ok_btn.pressed.connect(func() -> void:
		haptic_ui_tap.emit()
		bih_confirm_requested.emit()
	)
	hbox.add_child(ok_btn)

	var cancel_btn := MobileUiTheme.make_icon_button("close", "取消", "dark", 14)
	_bih_cancel_btn = cancel_btn
	cancel_btn.visible = _bih_cancel_allowed
	cancel_btn.focus_mode = Control.FOCUS_NONE
	cancel_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	cancel_btn.custom_minimum_size = Vector2(88, 46)
	cancel_btn.pressed.connect(func() -> void: bih_cancel_requested.emit())
	hbox.add_child(cancel_btn)

	_bih_last_valid_styled = -1
	set_bih_valid(_bih_valid)


func _build_spin_popover() -> void:
	_spin_popover_overlay = Control.new()
	_spin_popover_overlay.name = "SpinPopoverOverlay"
	_spin_popover_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_spin_popover_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_spin_popover_overlay.visible = false
	_root.add_child(_spin_popover_overlay)

	# Translucent dim scrim: tap outside to dismiss cleanly.
	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.035, 0.04, 0.06, 0.68)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed:
			close_spin_popover()
			scrim.accept_event()
		elif ev is InputEventMouseButton:
			var mb := ev as InputEventMouseButton
			if mb.device != InputEvent.DEVICE_ID_EMULATION and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
				close_spin_popover()
				scrim.accept_event()
	)
	_spin_popover_overlay.add_child(scrim)

	_popover_card = PanelContainer.new()
	_popover_card.name = "SpinPopoverCard"
	_popover_card.anchor_left = 1.0
	_popover_card.anchor_right = 1.0
	_popover_card.anchor_top = 0.5
	_popover_card.anchor_bottom = 0.5
	_popover_card.offset_right = -132
	_popover_card.offset_left = -472
	_popover_card.offset_top = -196
	_popover_card.offset_bottom = 196
	_popover_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var cstyle := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN, 2, 4, 4, Vector2(6, 6))
	cstyle.content_margin_left = 18
	cstyle.content_margin_right = 18
	cstyle.content_margin_top = 14
	cstyle.content_margin_bottom = 14
	_popover_card.add_theme_stylebox_override("panel", cstyle)
	_popover_card.material = MobileUiTheme.create_street_panel_material(MobileUiTheme.CYBER_CYAN, 0.04, 0.032, 0.14, 0.20, 0.09)
	_spin_popover_overlay.add_child(_popover_card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	_popover_card.add_child(vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 8)
	vbox.add_child(hdr)
	hdr.add_child(MobileUiTheme.make_icon_rect("target", 18, MobileUiTheme.CYBER_CYAN))
	var title := Label.new()
	title.text = "击球点与杆角"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	hdr.add_child(title)
	var x_btn := MobileUiTheme.make_icon_button("close", "", "ghost", 14)
	x_btn.focus_mode = Control.FOCUS_NONE
	x_btn.custom_minimum_size = Vector2(36, 32)
	x_btn.pressed.connect(close_spin_popover)
	hdr.add_child(x_btn)

	var pad_center := CenterContainer.new()
	vbox.add_child(pad_center)
	_popover_strike_pad = HudController.StrikePad.new()
	_popover_strike_pad.custom_minimum_size = Vector2(216, 216)
	_popover_strike_pad.ignore_emulated_mouse = true
	_popover_strike_pad.ui_font = _ui_font
	_popover_strike_pad.tip_edited.connect(func(tx: float, ty: float) -> void:
		tip_changed.emit(tx, ty)
	)
	pad_center.add_child(_popover_strike_pad)

	_popover_spin_lbl = _make_label("塞 X:+0.00   高低 Y:+0.00", 14, MobileUiTheme.TEXT_PRIMARY)
	_popover_spin_lbl.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	_popover_spin_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_popover_spin_lbl)

	var elev_row := HBoxContainer.new()
	elev_row.add_theme_constant_override("separation", 10)
	vbox.add_child(elev_row)

	_popover_elev_lbl = _make_label("杆角：3°", 14, MobileUiTheme.TEXT_PRIMARY)
	_popover_elev_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_popover_elev_lbl.custom_minimum_size = Vector2(96, 0)
	elev_row.add_child(_popover_elev_lbl)

	_popover_elev_slider = HSlider.new()
	_popover_elev_slider.min_value = 3.0
	_popover_elev_slider.max_value = 65.0
	_popover_elev_slider.step = 1.0
	_popover_elev_slider.value = 3.0
	_popover_elev_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_popover_elev_slider.custom_minimum_size = Vector2(0, 32)
	_popover_elev_slider.focus_mode = Control.FOCUS_NONE
	_popover_elev_slider.mouse_filter = Control.MOUSE_FILTER_STOP
	MobileUiTheme.style_slider(_popover_elev_slider, MobileUiTheme.CYBER_CYAN)
	_popover_elev_slider.value_changed.connect(func(v: float) -> void:
		if not _updating_popover_slider:
			haptic_ui_tap.emit()
			elevation_changed.emit(v)
	)
	elev_row.add_child(_popover_elev_slider)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	var reset_btn := _make_centered_cta_button("reset", "回中", "dark", 15, MobileUiTheme.TEXT_PRIMARY)
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.custom_minimum_size = Vector2(0, 42)
	reset_btn.pressed.connect(func() -> void:
		haptic_ui_tap.emit()
		tip_reset_requested.emit()
	)
	btn_row.add_child(reset_btn)

	var done_btn := _make_centered_cta_button("check", "完成", "lime", 15, MobileUiTheme.TEXT_DARK)
	done_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done_btn.custom_minimum_size = Vector2(0, 42)
	done_btn.pressed.connect(close_spin_popover)
	btn_row.add_child(done_btn)


func _make_centered_cta_button(icon_name: String, label_text: String, variant: String, font_size: int, fg_col: Color) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	MobileUiTheme.style_cta_button(btn, variant, font_size)
	var hb := HBoxContainer.new()
	hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 7)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hb)
	if not icon_name.is_empty():
		hb.add_child(MobileUiTheme.make_icon_rect(icon_name, 16, fg_col))
	var lbl := Label.new()
	lbl.text = label_text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if variant == "lime" else MobileUiTheme.get_bold_font())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", fg_col)
	hb.add_child(lbl)
	return btn


func _make_hud_icon_button(icon_name: String, label_text: String, act_id: String, variant: String = "dark") -> Button:
	var btn := MobileUiTheme.make_icon_button(icon_name, label_text, variant, 14)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.custom_minimum_size = Vector2(0, 44)
	_style_hud_icon_button(btn, variant)
	btn.pressed.connect(func() -> void: action_requested.emit(act_id))
	return btn


func _style_hud_icon_button(btn: Button, variant: String = "dark") -> void:
	if btn == null:
		return
	MobileUiTheme.style_cta_button(btn, variant, 13)
	btn.add_theme_constant_override("icon_max_width", 16)
	btn.add_theme_constant_override("h_separation", 6)
	for st_name in ["normal", "hover", "pressed"]:
		var sb := btn.get_theme_stylebox(st_name) as StyleBoxFlat
		if sb != null:
			sb.content_margin_left = 10
			sb.content_margin_right = 10
			sb.content_margin_top = 6
			sb.content_margin_bottom = 6


func _make_pill_button(label_text: String, act_id: String, bg_col: Color = Color(0.055, 0.088, 0.125, 0.84)) -> Button:
	var _unused_bg := bg_col
	return _make_hud_icon_button("", MobileUiTheme.sanitize_mobile_text(label_text), act_id, "dark")


func _style_pill_button(btn: Button, bg_col: Color, emphasized: bool) -> void:
	var _unused_bg := bg_col
	_style_hud_icon_button(btn, "lime" if emphasized else "dark")


func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _create_cjk_font() -> Font:
	return UiFont.get_font()
