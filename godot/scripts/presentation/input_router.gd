class_name InputRouter
extends Node

## Explicit intermediate input adapter translating platform-specific input sources
## (Desktop Keyboard/Mouse vs MobileControls Touch, and future Gamepad) into
## unified semantic gameplay intents consumed by main.gd.

enum SourceMode {
	DESKTOP = 0,
	MOBILE = 1,
}

const MIN_POWER := 0.5
const MAX_POWER := 10.5

signal aim_yaw_delta(delta_rad: float)
signal aim_point_screen(screen_pos: Vector2)
signal orbit_drag(relative: Vector2)
signal zoom_delta(steps: float)
signal charge_started(initial_power: float)
signal charge_updated(power_mps: float, manual_drag: bool)
signal charge_released(power_mps: float)
signal charge_cancelled()
signal tip_delta(dx: float, dy: float)
signal tip_changed(tip_x: float, tip_y: float)
signal tip_reset()
signal elevation_delta(delta_deg: float)
signal elevation_changed(deg: float)
signal power_delta(delta_mps: float)
signal action_requested(action: String)
signal bih_moved(screen_pos: Vector2)
signal bih_confirm()
signal bih_cancel()
signal peek_crouch_changed(active: bool)

var active_source: int = SourceMode.DESKTOP

# Lightweight read-only gameplay context synchronized by main.gd.
var _in_menu: bool = true
var _in_briefing: bool = false
var _in_result: bool = false
var _in_coach_demo: bool = false
var _settings_open: bool = false
var _is_aiming: bool = false
var _is_charging: bool = false
var _is_settling: bool = false
var _is_ball_in_hand: bool = false
var _is_aim_camera: bool = true

# Desktop-only transient drag / Space-charge state (isolated from mobile touch).
var _lmb_dragging: bool = false
var _rmb_dragging: bool = false
var _desktop_charging: bool = false
var _desktop_charge_mouse_moved: bool = false
var _desktop_stroke_has_motion: bool = false
var _desktop_charge_hold_time: float = 0.0
var _desktop_charge_power: float = 0.8
var _peek_key_held: bool = false
var _peek_mmb_held: bool = false
var _peek_active_emitted: bool = false

var _mobile_controls: MobileControls = null
var _stroke_calibrator: StrokeCalibrator = null
var _realistic_stroke_enabled: bool = false
var _last_stroke_result: Dictionary = {}
var _last_charge_from_mobile: bool = false
var _desktop_charge_travel_px: float = 220.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		reset_transient_state()


func set_source_mode(mode: int) -> void:
	var clamped := clampi(mode, SourceMode.DESKTOP, SourceMode.MOBILE)
	if active_source == clamped:
		return
	active_source = clamped
	reset_transient_state()


func get_source_mode() -> int:
	return active_source


func is_mobile_source() -> bool:
	return active_source == SourceMode.MOBILE


func set_stroke_calibrator(cal: StrokeCalibrator, realistic_enabled: bool) -> void:
	_stroke_calibrator = cal
	_realistic_stroke_enabled = realistic_enabled
	_last_stroke_result.clear()
	if _mobile_controls != null:
		_mobile_controls.set_stroke_calibrator(cal, realistic_enabled)


func consume_last_stroke_result() -> Dictionary:
	if (active_source == SourceMode.MOBILE or _last_charge_from_mobile) and _mobile_controls != null:
		_last_charge_from_mobile = false
		_last_stroke_result.clear()
		return _mobile_controls.consume_last_stroke_result()
	if not _realistic_stroke_enabled or _last_stroke_result.is_empty():
		_last_stroke_result.clear()
		return {}
	var out := _last_stroke_result.duplicate(true)
	_last_stroke_result.clear()
	return out


func reset_transient_state() -> void:
	if _desktop_charging and _stroke_calibrator != null:
		_stroke_calibrator.cancel_stroke()
	_lmb_dragging = false
	_rmb_dragging = false
	_desktop_charging = false
	_desktop_charge_mouse_moved = false
	_desktop_stroke_has_motion = false
	_desktop_charge_hold_time = 0.0
	_desktop_charge_power = 0.8
	_last_charge_from_mobile = false
	_last_stroke_result.clear()
	_force_release_peek_crouch()


func _can_desktop_peek_crouch() -> bool:
	return (
		active_source == SourceMode.DESKTOP
		and _is_aiming
		and _is_aim_camera
		and not _in_menu
		and not _in_briefing
		and not _settings_open
		and not _in_result
		and not _in_coach_demo
		and not _is_ball_in_hand
	)


func _sync_desktop_peek_crouch() -> void:
	var can_peek := _can_desktop_peek_crouch()
	if not can_peek:
		_peek_key_held = false
		_peek_mmb_held = false
	var want := can_peek and (_peek_key_held or _peek_mmb_held)
	if want != _peek_active_emitted:
		_peek_active_emitted = want
		peek_crouch_changed.emit(want)


func _force_release_peek_crouch() -> void:
	_peek_key_held = false
	_peek_mmb_held = false
	if _peek_active_emitted:
		_peek_active_emitted = false
		peek_crouch_changed.emit(false)


func update_context(
	in_menu: bool,
	in_briefing: bool,
	in_result: bool,
	in_coach_demo: bool,
	settings_open: bool,
	is_aiming: bool,
	is_charging: bool,
	is_settling: bool,
	is_ball_in_hand: bool,
	is_aim_camera: bool
) -> void:
	_in_menu = in_menu
	_in_briefing = in_briefing
	_in_result = in_result
	_in_coach_demo = in_coach_demo
	_settings_open = settings_open
	_is_aiming = is_aiming
	_is_charging = is_charging
	_is_settling = is_settling
	_is_ball_in_hand = is_ball_in_hand
	_is_aim_camera = is_aim_camera
	if not _is_charging:
		_desktop_charging = false
	if not _can_desktop_peek_crouch():
		_force_release_peek_crouch()


func bind_mobile_controls(mc: MobileControls) -> void:
	if mc == null or _mobile_controls == mc:
		return
	_mobile_controls = mc
	mc.aim_yaw_delta.connect(func(d: float) -> void:
		if active_source == SourceMode.MOBILE:
			aim_yaw_delta.emit(d)
	)
	mc.aim_point_screen.connect(func(p: Vector2) -> void:
		if active_source == SourceMode.MOBILE:
			aim_point_screen.emit(p)
	)
	mc.orbit_drag.connect(func(rel: Vector2) -> void:
		if active_source == SourceMode.MOBILE:
			orbit_drag.emit(rel)
	)
	mc.zoom_delta.connect(func(steps: float) -> void:
		if active_source == SourceMode.MOBILE:
			zoom_delta.emit(steps)
	)
	mc.charge_started.connect(func(init_pwr: float) -> void:
		if active_source == SourceMode.MOBILE:
			charge_started.emit(init_pwr)
	)
	mc.charge_changed.connect(func(pwr: float) -> void:
		if active_source == SourceMode.MOBILE:
			charge_updated.emit(pwr, true)
	)
	mc.charge_released.connect(func(pwr: float) -> void:
		if active_source == SourceMode.MOBILE:
			_last_charge_from_mobile = true
			charge_released.emit(pwr)
	)
	mc.charge_cancelled.connect(func() -> void:
		if active_source == SourceMode.MOBILE:
			_last_charge_from_mobile = false
			_last_stroke_result.clear()
			charge_cancelled.emit()
	)
	mc.tip_changed.connect(func(tx: float, ty: float) -> void:
		if active_source == SourceMode.MOBILE:
			tip_changed.emit(tx, ty)
	)
	mc.tip_reset_requested.connect(func() -> void:
		if active_source == SourceMode.MOBILE:
			tip_reset.emit()
	)
	mc.elevation_changed.connect(func(deg: float) -> void:
		if active_source == SourceMode.MOBILE:
			elevation_changed.emit(deg)
	)
	mc.action_requested.connect(func(act: String) -> void:
		if active_source == SourceMode.MOBILE:
			action_requested.emit(act)
	)
	mc.bih_cursor_moved.connect(func(p: Vector2) -> void:
		if active_source == SourceMode.MOBILE:
			bih_moved.emit(p)
	)
	mc.bih_confirm_requested.connect(func() -> void:
		if active_source == SourceMode.MOBILE:
			bih_confirm.emit()
	)
	mc.bih_cancel_requested.connect(func() -> void:
		if active_source == SourceMode.MOBILE:
			bih_cancel.emit()
	)
	mc.peek_crouch_changed.connect(func(active: bool) -> void:
		if active_source == SourceMode.MOBILE:
			peek_crouch_changed.emit(active)
	)


	if _stroke_calibrator != null:
		mc.set_stroke_calibrator(_stroke_calibrator, _realistic_stroke_enabled)


func process_raw_input(event: InputEvent) -> void:
	if event is InputEventKey:
		_handle_key_event(event as InputEventKey)
	elif active_source == SourceMode.DESKTOP:
		if event is InputEventMouseButton:
			_handle_desktop_mouse_button(event as InputEventMouseButton)
		elif event is InputEventMouseMotion:
			_handle_desktop_mouse_motion(event as InputEventMouseMotion)


func process_continuous_input(delta: float) -> void:
	if active_source != SourceMode.DESKTOP:
		return
	if _settings_open or _in_menu or _in_briefing or _in_result or _in_coach_demo:
		return

	if _desktop_charging and _is_charging:
		_desktop_charge_hold_time += delta
		if not _desktop_charge_mouse_moved and _desktop_charge_hold_time > 0.14:
			var ramp_rate := 2.8 if _desktop_charge_power < 4.5 else 5.2
			_desktop_charge_power = minf(MAX_POWER, _desktop_charge_power + ramp_rate * delta)
			charge_updated.emit(_desktop_charge_power, false)

	if not (_is_aiming or _is_charging or _is_settling):
		return

	var fine := Input.is_key_pressed(KEY_SHIFT)
	var aim_speed := (0.20 if fine else 1.25) * delta

	if _is_settling:
		if (
			Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_D)
			or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_S)
			or Input.is_key_pressed(KEY_Q) or Input.is_key_pressed(KEY_Z)
			or Input.is_key_pressed(KEY_I) or Input.is_key_pressed(KEY_J)
			or Input.is_key_pressed(KEY_K) or Input.is_key_pressed(KEY_L)
		):
			action_requested.emit("skip_settling")

	if _is_aiming or _is_charging:
		if Input.is_key_pressed(KEY_A):
			aim_yaw_delta.emit(-aim_speed)
		if Input.is_key_pressed(KEY_D):
			aim_yaw_delta.emit(aim_speed)

		var spin_rate := 0.85 * delta
		var dx := 0.0
		var dy := 0.0
		if Input.is_key_pressed(KEY_I):
			dy += spin_rate
		if Input.is_key_pressed(KEY_K):
			dy -= spin_rate
		if Input.is_key_pressed(KEY_J):
			dx -= spin_rate
		if Input.is_key_pressed(KEY_L):
			dx += spin_rate
		if dx != 0.0 or dy != 0.0:
			tip_delta.emit(dx, dy)

		if Input.is_key_pressed(KEY_Q):
			elevation_delta.emit(28.0 * delta)
		if Input.is_key_pressed(KEY_Z):
			elevation_delta.emit(-28.0 * delta)

		if _is_aiming:
			if Input.is_key_pressed(KEY_W):
				power_delta.emit(3.8 * delta)
			if Input.is_key_pressed(KEY_S):
				power_delta.emit(-3.8 * delta)


func _handle_key_event(ev: InputEventKey) -> void:
	if ev.echo:
		return

	if ev.keycode == KEY_F:
		if not ev.pressed:
			_peek_key_held = false
			_sync_desktop_peek_crouch()
			return
		if active_source == SourceMode.DESKTOP and _can_desktop_peek_crouch():
			_peek_key_held = true
			_sync_desktop_peek_crouch()
			_mark_handled()
		return

	if ev.pressed and ev.keycode == KEY_F10:
		action_requested.emit("toggle_settings")
		_mark_handled()
		return

	if _settings_open:
		if ev.pressed and ev.keycode == KEY_ESCAPE:
			action_requested.emit("close_settings")
			_mark_handled()
		return

	if _in_menu or _in_briefing:
		return

	if _in_result:
		if ev.pressed and ev.keycode == KEY_R:
			action_requested.emit("retry_result")
		return

	if ev.keycode == KEY_SPACE:
		if active_source != SourceMode.DESKTOP or _in_coach_demo:
			return
		if ev.pressed:
			if _is_settling:
				action_requested.emit("skip_settling")
			if _is_aiming or _is_settling:
				_desktop_charging = true
				_desktop_charge_mouse_moved = false
				_desktop_stroke_has_motion = false
				_desktop_charge_hold_time = 0.0
				_desktop_charge_power = 0.8
				_last_charge_from_mobile = false
				_last_stroke_result.clear()
				if _stroke_calibrator != null:
					var vp := get_viewport()
					var origin := vp.get_mouse_position() if vp != null else Vector2.ZERO
					_stroke_calibrator.begin_stroke(origin, _desktop_charge_travel_px, false)
				charge_started.emit(_desktop_charge_power)
		else:
			if _desktop_charging or _is_charging:
				var pwr := _desktop_charge_power
				_desktop_charging = false
				_last_charge_from_mobile = false
				if _stroke_calibrator != null:
					if _realistic_stroke_enabled and _desktop_stroke_has_motion:
						_last_stroke_result = _stroke_calibrator.finish_stroke(pwr, true)
					else:
						_stroke_calibrator.cancel_stroke()
						_last_stroke_result.clear()
				else:
					_last_stroke_result.clear()
				_desktop_stroke_has_motion = false
				charge_released.emit(pwr)
		return

	if not ev.pressed:
		return

	match ev.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			# Classic keyboard shot: strictly straight (0.0 deg yaw error).
			_last_charge_from_mobile = false
			_last_stroke_result.clear()
			action_requested.emit("shoot")
		KEY_ESCAPE:
			if _in_coach_demo:
				action_requested.emit("skip_coach_demo")
			elif _is_charging:
				_desktop_charging = false
				_desktop_stroke_has_motion = false
				_last_stroke_result.clear()
				if _stroke_calibrator != null:
					_stroke_calibrator.cancel_stroke()
				charge_cancelled.emit()
			elif _is_ball_in_hand:
				bih_cancel.emit()
			elif _is_settling:
				action_requested.emit("skip_settling")
		KEY_TAB:
			action_requested.emit("toggle_camera")
			_mark_handled()
		KEY_V:
			action_requested.emit("cycle_shot_cam")
		KEY_1:
			action_requested.emit("cam_aim")
		KEY_2:
			action_requested.emit("cam_top_down")
		KEY_3:
			action_requested.emit("cam_orbit")
		KEY_C:
			tip_reset.emit()
		KEY_R:
			action_requested.emit("undo")
		KEY_T:
			action_requested.emit("replay")
		KEY_BRACKETLEFT:
			action_requested.emit("speed_down")
		KEY_BRACKETRIGHT:
			action_requested.emit("speed_up")
		KEY_G:
			action_requested.emit("assist")
		KEY_B:
			action_requested.emit("ball_in_hand")
		KEY_M:
			action_requested.emit("toggle_cloth")
		KEY_N:
			action_requested.emit("next_music")
		KEY_F1:
			action_requested.emit("preset_8ball")
		KEY_F2:
			action_requested.emit("preset_cuts")
		KEY_F3:
			action_requested.emit("preset_two")
		KEY_F5:
			action_requested.emit("coach_demo")
		KEY_H:
			action_requested.emit("toggle_help")


func _handle_desktop_mouse_button(mb: InputEventMouseButton) -> void:
	if mb.button_index == MOUSE_BUTTON_MIDDLE:
		if not mb.pressed:
			_peek_mmb_held = false
			_sync_desktop_peek_crouch()
			return
		if _can_desktop_peek_crouch():
			_peek_mmb_held = true
			_sync_desktop_peek_crouch()
		return

	if _settings_open or _in_menu or _in_briefing or _in_result:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
		zoom_delta.emit(1.0)
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
		zoom_delta.emit(-1.0)
		return

	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if mb.pressed and _is_charging:
			_desktop_charging = false
			_desktop_stroke_has_motion = false
			_last_stroke_result.clear()
			if _stroke_calibrator != null:
				_stroke_calibrator.cancel_stroke()
			charge_cancelled.emit()
			return
		_rmb_dragging = mb.pressed
		return

	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed and _is_settling:
			action_requested.emit("skip_settling")
		if _is_ball_in_hand and mb.pressed:
			bih_moved.emit(mb.position)
			bih_confirm.emit()
			return
		_lmb_dragging = mb.pressed
		if mb.pressed and _is_aiming and not _is_aim_camera:
			aim_point_screen.emit(mb.position)


func _handle_desktop_mouse_motion(mm: InputEventMouseMotion) -> void:
	if _settings_open or _in_menu or _in_briefing or _in_result:
		return
	if _is_ball_in_hand:
		bih_moved.emit(mm.position)

	if _rmb_dragging:
		orbit_drag.emit(mm.relative)
		return

	if Input.is_key_pressed(KEY_E) and (_is_aiming or _is_charging):
		tip_delta.emit(mm.relative.x * 0.005, -mm.relative.y * 0.005)
		return

	if _desktop_charging and _is_charging:
		if absf(mm.relative.y) > 0.5:
			_desktop_charge_mouse_moved = true
		if mm.relative.length_squared() > 0.01:
			_desktop_stroke_has_motion = true
		if _stroke_calibrator != null:
			_stroke_calibrator.record_sample(mm.position, Time.get_ticks_msec(), false)
		_desktop_charge_power = clampf(_desktop_charge_power + mm.relative.y * 0.028, MIN_POWER, MAX_POWER)
		charge_updated.emit(_desktop_charge_power, _desktop_charge_mouse_moved)
		return

	if _lmb_dragging and _is_aiming:
		if not _is_aim_camera:
			aim_point_screen.emit(mm.position)
		else:
			var fine := 0.15 if Input.is_key_pressed(KEY_SHIFT) else 1.0
			aim_yaw_delta.emit(mm.relative.x * 0.0042 * fine)


func _mark_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
