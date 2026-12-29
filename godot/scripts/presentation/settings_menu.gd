class_name SettingsMenu
extends CanvasLayer

## Modern 4K-ready translucent dark-glass PC game Graphics & Audio Settings modal (Desktop)
## and Scheme B Neon Street Techwear mobile-cleaned settings center (Mobile).
## Mobile automatically hides PC-only display items (Window Mode, VSync, MSAA 8x),
## uses MobileUiTheme.style_slider on all sliders, and preserves graphics preset isolation.

signal settings_changed()
signal closed()
signal next_music_requested()
signal stroke_mode_changed(mode: String)
signal miscue_enabled_changed(enabled: bool)
signal thumb_arc_left_hand_changed(left_hand: bool)
signal thumb_arc_calibrated(profile: Dictionary)
signal thumb_arc_reset_requested()
signal dramatic_cam_mode_changed(mode: String)

const TAB_TITLES: Array[String] = [
	"显示与抗锯齿",
	"光影与后期",
	"材质与特效",
	"音频设置",
	"手感与操控",
]

const MOBILE_TAB_ICONS: Array[String] = [
	"cam_pro",
	"flame",
	"table",
	"volume",
	"haptic",
]


# ---------------------------------------------------------------------------
# Built-in 3-Pull Natural Thumb Arc Calibration Pad (touch + mouse)
# ---------------------------------------------------------------------------
class ThumbArcCalibrationPad extends Control:
	signal pull_finished(samples: Array, travel_px: float)

	const TRACK_TRAVEL_PX := 180.0

	var ui_font: Font = null
	var mobile_theme: bool = false
	var _dragging: bool = false
	var _touch_index: int = -1
	var _origin: Vector2 = Vector2.ZERO
	var _live_samples: Array[Dictionary] = []
	var _past_trails: Array[Array] = []
	var _baseline_knots: Array[float] = []
	var _show_baseline: bool = false

	func _init() -> void:
		custom_minimum_size = Vector2(220, 240)
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func clear_trails() -> void:
		_past_trails.clear()
		_live_samples.clear()
		_baseline_knots.clear()
		_show_baseline = false
		_dragging = false
		_touch_index = -1
		queue_redraw()

	func add_completed_trail(samples: Array) -> void:
		if samples.size() >= 2:
			_past_trails.append(samples.duplicate(true))
		if _past_trails.size() > 3:
			_past_trails.pop_front()
		queue_redraw()

	func set_fitted_baseline(knots: Array) -> void:
		_baseline_knots.clear()
		for k in knots:
			_baseline_knots.append(float(k))
		_show_baseline = (_baseline_knots.size() >= 5)
		queue_redraw()

	func _input(event: InputEvent) -> void:
		if not is_visible_in_tree():
			return
		if event is InputEventScreenTouch:
			var st := event as InputEventScreenTouch
			var local_pos := get_global_transform_with_canvas().affine_inverse() * st.position
			if st.pressed:
				if _touch_index == -1 and Rect2(Vector2.ZERO, size).has_point(local_pos):
					_touch_index = st.index
					_begin_pull(local_pos)
					get_viewport().set_input_as_handled()
			elif st.index == _touch_index:
				_end_pull()
				_touch_index = -1
				get_viewport().set_input_as_handled()
		elif event is InputEventScreenDrag:
			var sd := event as InputEventScreenDrag
			if sd.index == _touch_index and _dragging:
				var local_pos := get_global_transform_with_canvas().affine_inverse() * sd.position
				_record_pull_pos(local_pos)
				get_viewport().set_input_as_handled()

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.device == InputEvent.DEVICE_ID_EMULATION or _touch_index != -1:
				accept_event()
				return
			if mb.button_index == MOUSE_BUTTON_LEFT:
				if mb.pressed:
					_begin_pull(mb.position)
				elif _dragging:
					_end_pull()
				accept_event()
		elif event is InputEventMouseMotion:
			var mm := event as InputEventMouseMotion
			if mm.device == InputEvent.DEVICE_ID_EMULATION or _touch_index != -1:
				accept_event()
				return
			if _dragging:
				_record_pull_pos(mm.position)
				accept_event()

	func _begin_pull(pos: Vector2) -> void:
		_dragging = true
		_origin = pos
		_live_samples.clear()
		_live_samples.append({"pos": pos, "t": Time.get_ticks_msec()})
		queue_redraw()

	func _record_pull_pos(pos: Vector2) -> void:
		_live_samples.append({"pos": pos, "t": Time.get_ticks_msec()})
		if _live_samples.size() > 256:
			_live_samples.pop_front()
		queue_redraw()

	func _end_pull() -> void:
		if not _dragging:
			return
		_dragging = false
		var captured := _live_samples.duplicate(true)
		_live_samples.clear()
		queue_redraw()
		pull_finished.emit(captured, TRACK_TRAVEL_PX)

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var bg := StyleBoxFlat.new()
		if mobile_theme:
			bg.bg_color = MobileUiTheme.BG_VOID
			bg.border_color = MobileUiTheme.NEON_LIME if _dragging else MobileUiTheme.BORDER_STRONG
			bg.set_border_width_all(2)
			bg.set_corner_radius_all(4)
			bg.corner_detail = 1
		else:
			bg.bg_color = Color(0.024, 0.040, 0.064, 0.96)
			bg.border_color = Color(0.32, 0.86, 0.98, 0.84) if _dragging else Color(0.28, 0.56, 0.72, 0.56)
			bg.set_border_width_all(2 if _dragging else 1)
			bg.set_corner_radius_all(12)
		draw_style_box(bg, rect)

		var cx := size.x * 0.5
		var top_y := 30.0
		var bot_y := top_y + TRACK_TRAVEL_PX

		var y := top_y
		while y < bot_y:
			var y2 := minf(y + 8.0, bot_y)
			draw_line(Vector2(cx, y), Vector2(cx, y2), Color(0.56, 0.74, 0.86, 0.34), 1.4, true)
			y += 14.0

		draw_line(Vector2(cx - 28.0, top_y), Vector2(cx + 28.0, top_y), MobileUiTheme.NEON_LIME if mobile_theme else Color(0.34, 0.92, 0.76, 0.55), 1.6, true)
		draw_line(Vector2(cx - 28.0, bot_y), Vector2(cx + 28.0, bot_y), MobileUiTheme.STREET_ORANGE if mobile_theme else Color(0.96, 0.76, 0.28, 0.55), 1.6, true)

		var past_cols: Array[Color] = [
			Color(0.34, 0.92, 0.74, 0.52),
			Color(0.46, 0.84, 1.0, 0.56),
			Color(1.0, 0.84, 0.38, 0.62),
		]
		for ti in range(_past_trails.size()):
			var trail: Array = _past_trails[ti]
			_draw_sample_polyline(trail, top_y, cx, past_cols[ti % past_cols.size()], 2.2)

		if _show_baseline and _baseline_knots.size() >= 5:
			var bpts := PackedVector2Array()
			for i in range(21):
				var s := float(i) / 20.0
				var pos_f := s * 4.0
				var idx := mini(int(floor(pos_f)), 3)
				var frac := clampf(pos_f - float(idx), 0.0, 1.0)
				var x_norm := lerpf(_baseline_knots[idx], _baseline_knots[idx + 1], frac)
				bpts.append(Vector2(cx + x_norm * TRACK_TRAVEL_PX, top_y + s * TRACK_TRAVEL_PX))
			draw_polyline(bpts, MobileUiTheme.NEON_LIME if mobile_theme else Color(1.0, 0.84, 0.26, 0.96), 3.2, true)

		if _live_samples.size() >= 2:
			_draw_sample_polyline(_live_samples, top_y, cx, MobileUiTheme.CYBER_CYAN if mobile_theme else Color(0.32, 0.94, 1.0, 0.95), 2.8)

		if ui_font != null:
			var hint := "松手记录" if _dragging else "在此处向下拉"
			var hsz := ui_font.get_string_size(hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12)
			draw_string(ui_font, Vector2(cx - hsz.x * 0.5, 20.0), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(0.76, 0.90, 0.98, 0.88))

	func _draw_sample_polyline(samples: Array, top_y: float, cx: float, col: Color, width: float) -> void:
		if samples.size() < 2:
			return
		var pts := PackedVector2Array()
		var origin_set := false
		var p0 := Vector2.ZERO
		for item in samples:
			if item is Vector2:
				var v := item as Vector2
				if not origin_set:
					p0 = v
					origin_set = true
				var d := v - p0
				pts.append(Vector2(cx + d.x, clampf(top_y + d.y, top_y, top_y + TRACK_TRAVEL_PX)))
			elif item is Dictionary:
				var d_dict := item as Dictionary
				if d_dict.has("pos") and d_dict["pos"] is Vector2:
					var v := d_dict["pos"] as Vector2
					if not origin_set:
						p0 = v
						origin_set = true
					var d := v - p0
					pts.append(Vector2(cx + d.x, clampf(top_y + d.y, top_y, top_y + TRACK_TRAVEL_PX)))
				elif d_dict.has("s") and d_dict.has("lat"):
					var s := clampf(float(d_dict["s"]), 0.0, 1.0)
					var lat := float(d_dict["lat"])
					pts.append(Vector2(cx + lat * TRACK_TRAVEL_PX, top_y + s * TRACK_TRAVEL_PX))
		if pts.size() >= 2:
			draw_polyline(pts, col, width, true)


var _ui_font: Font = null
var _mobile_ui: bool = false
var _root: Control = null
var _modal: PanelContainer = null
var _settings: GraphicsSettings = null
var _active_tab: int = 0
var _updating_ui: bool = false

var _preset_buttons: Dictionary = {} # preset_key -> Button
var _preset_status_lbl: Label = null
var _tab_buttons: Array[Button] = []
var _tab_scrolls: Array[ScrollContainer] = []
var _tab_pages: Array[Control] = []

# Segmented button groups: setting_key -> Array[{button: Button, value: Variant}]
var _option_groups: Dictionary = {}
# Audio sliders: setting_key -> {slider: HSlider, label: Label}
var _slider_groups: Dictionary = {}
var _music_track_lbl: Label = null

# Feel, Stroke Calibration & Dramatic Camera state (Tab 4; never mutates graphics preset)
var _stroke_mode: String = "classic"
var _miscue_enabled: bool = false
var _thumb_left_hand: bool = false
var _thumb_profile: Dictionary = {}
var _dramatic_cam_mode: String = "subtle"
var _feel_option_groups: Dictionary = {} # key -> Array[{button: Button, value: Variant}]
var _thumb_status_lbl: Label = null
var _thumb_left_btn: Button = null
var _thumb_cal_overlay: Control = null
var _thumb_cal_guide_lbl: Label = null
var _thumb_cal_feedback_lbl: Label = null
var _thumb_cal_pad: ThumbArcCalibrationPad = null
var _thumb_calibrator: StrokeCalibrator = StrokeCalibrator.new()


func _init() -> void:
	layer = 15


func _ready() -> void:
	_ui_font = _create_cjk_font()
	_mobile_ui = MobileUiTheme.is_mobile_ui_active()
	if _mobile_ui:
		_build_mobile_ui()
	else:
		_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	_root.visible = false


func is_open() -> bool:
	return _root != null and _root.visible


func get_active_tab() -> int:
	return _active_tab


func get_tab_content(idx: int) -> Control:
	if idx < 0 or idx >= _tab_pages.size():
		return null
	return _tab_pages[idx]


func set_current_music_track(title_text: String) -> void:
	if _music_track_lbl != null:
		_music_track_lbl.text = title_text


func open(settings: GraphicsSettings) -> void:
	_settings = settings
	if _root == null:
		return
	if _settings != null:
		_stroke_mode = _settings.stroke_mode
		_miscue_enabled = _settings.miscue_enabled
		_thumb_left_hand = _settings.thumb_arc_left_hand
		_thumb_profile = _settings.thumb_arc_profile.duplicate(true)
		_thumb_calibrator.import_profile(_thumb_profile)
		_thumb_calibrator.set_left_hand_mirror(_thumb_left_hand)
	_update_responsive_layout()
	_root.visible = true
	select_tab(_active_tab)
	refresh_from_settings()


func close(save: bool = true) -> void:
	if _root == null or not _root.visible:
		return
	close_thumb_calibration()
	if save and _settings != null:
		_settings.save_settings()
	_root.visible = false
	closed.emit()


func sync_stroke_and_feel_settings(
	stroke_mode: String,
	miscue_enabled: bool,
	thumb_profile: Dictionary,
	left_hand: bool,
	dramatic_mode: String = "subtle"
) -> void:
	_stroke_mode = stroke_mode if StrokeCalibrator.is_valid_mode(stroke_mode) else "classic"
	_miscue_enabled = miscue_enabled
	_thumb_left_hand = left_hand
	_thumb_profile = StrokeCalibrator.sanitize_profile_dict(thumb_profile) if not thumb_profile.is_empty() else {}
	var dm := dramatic_mode.strip_edges().to_lower()
	_dramatic_cam_mode = dm if dm in ["off", "subtle", "cinematic"] else "subtle"
	_thumb_calibrator.import_profile(_thumb_profile)
	_thumb_calibrator.set_left_hand_mirror(_thumb_left_hand)
	_refresh_feel_ui()


func open_thumb_calibration() -> void:
	if _thumb_cal_overlay == null:
		return
	_thumb_calibrator.set_left_hand_mirror(_thumb_left_hand)
	_thumb_calibrator.start_calibration()
	if _thumb_cal_pad != null:
		_thumb_cal_pad.clear_trails()
	_update_thumb_cal_labels(0, "自然下拉并松手即可记录轨迹", MobileUiTheme.TEXT_SECONDARY if _mobile_ui else Color(0.76, 0.88, 0.96))
	_thumb_cal_overlay.visible = true


func close_thumb_calibration() -> void:
	if _thumb_cal_overlay != null:
		_thumb_cal_overlay.visible = false


func is_thumb_calibration_open() -> bool:
	return _thumb_cal_overlay != null and _thumb_cal_overlay.visible


func get_thumb_calibrator() -> StrokeCalibrator:
	return _thumb_calibrator


func record_calibration_pull_samples(raw_samples: Array, travel_px: float = 180.0) -> Dictionary:
	return _handle_thumb_calibration_pull(raw_samples, travel_px)


static func get_all_static_ui_strings() -> Array[String]:
	return [
		"显示与抗锯齿",
		"光影与后期",
		"材质与特效",
		"音频设置",
		"手感与操控",
		"出杆手感",
		"经典直杆为标准直出，拟真直拉根据拉杆直线度微幅影响出杆偏航角",
		"经典直杆",
		"拟真直拉",
		"连续滑杆物理",
		"开启后允许击点超出皮头抓球极限，强塞重打将产生滑杆偏移",
		"关闭",
		"开启（超极限易滑杆）",
		"拇指自然弧线",
		"未校准 · 默认死区",
		"已校准 · 3 次自然拉杆",
		"左手镜像",
		"▶ 校准弧线",
		"重置",
		"精彩戏剧慢镜",
		"在进球关键时刻自动切换节奏感慢镜（绝不提前剧透进球结果）",
		"实战轻缓",
		"大片慢镜",
		"◆ 拇指自然弧线校准",
		"请按平时握机姿势，在下方拉杆区自然下拉并松手 3 次（0 / 3）",
		"自然下拉并松手即可记录轨迹",
		"拉动距离过短，请再自然下拉一次",
		"✓ 个人拇指弧线已学习并保存",
		"重新校准",
		"完成并关闭",
		"在此处向下拉",
		"松手记录",
		# Mobile Scheme B strings
		"SYSTEM // CONFIG",
		"系统设置",
		"校准弧线",
		"下一曲",
		"保存并关闭",
		"设置修改实时生效并自动保存",
		"拇指自然弧线校准",
		"个人拇指弧线已学习并保存",
		"低",
		"中",
		"高",
		"极致",
		"当前：",
		"大厅人声主题曲",
		"主菜单播放原创人声主题曲，进入对局自动平滑切回纯音乐爵士",
		"双曲轮播",
		"一杆惊江湖",
		"八方清台",
		"仅纯爵士",
	]


func select_tab(tab_idx: int) -> void:
	_active_tab = clampi(tab_idx, 0, _tab_pages.size() - 1)
	for i in range(_tab_pages.size()):
		if i < _tab_scrolls.size():
			_tab_scrolls[i].visible = (i == _active_tab)
			_tab_pages[i].visible = true
		else:
			_tab_pages[i].visible = (i == _active_tab)
		if _mobile_ui:
			var is_act := (i == _active_tab)
			MobileUiTheme.style_tab_button(_tab_buttons[i], is_act, MobileUiTheme.NEON_LIME)
			_tint_mobile_tab_button(_tab_buttons[i], MobileUiTheme.NEON_LIME if is_act else MobileUiTheme.TEXT_MUTED)
		else:
			_style_tab_button(_tab_buttons[i], i == _active_tab)


func select_preset(preset_name: String) -> void:
	if _settings == null:
		return
	_settings.apply_preset(preset_name)
	refresh_from_settings()
	settings_changed.emit()


func refresh_from_settings() -> void:
	if _settings == null:
		return
	_updating_ui = true

	if _preset_status_lbl != null:
		if _mobile_ui:
			_preset_status_lbl.text = "当前：" + _settings.get_preset_label()
		else:
			_preset_status_lbl.text = "当前预设：" + _settings.get_preset_label()

	for pkey in _preset_buttons.keys():
		var btn: Button = _preset_buttons[pkey]
		_style_segmented_btn(btn, pkey == _settings.preset, true)

	for skey in _option_groups.keys():
		var cur_val: Variant = _settings.get(skey)
		var items: Array = _option_groups[skey]
		for item in items:
			var b: Button = item["button"]
			var v: Variant = item["value"]
			var matched := false
			if v is float and cur_val is float:
				matched = is_equal_approx(float(v), float(cur_val))
			else:
				matched = (v == cur_val)
			_style_segmented_btn(b, matched, false)

	for skey in _slider_groups.keys():
		var sg: Dictionary = _slider_groups[skey]
		var val := float(_settings.get(skey))
		var sl: HSlider = sg["slider"]
		var lbl: Label = sg["label"]
		sl.value = val * 100.0
		lbl.text = "%d%%" % int(round(val * 100.0))

	_refresh_feel_ui()
	_updating_ui = false


func _refresh_feel_ui() -> void:
	var val_map := {
		"stroke_mode": _stroke_mode,
		"miscue_enabled": _miscue_enabled,
		"dramatic_cam_mode": _dramatic_cam_mode,
	}
	for fkey in _feel_option_groups.keys():
		var cur_val: Variant = val_map.get(fkey, null)
		var items: Array = _feel_option_groups[fkey]
		for item in items:
			var b: Button = item["button"]
			var v: Variant = item["value"]
			_style_segmented_btn(b, v == cur_val, false)

	if _thumb_status_lbl != null:
		var is_cal := bool(_thumb_profile.get("calibrated", false))
		_thumb_status_lbl.text = "已校准 · 3 次自然拉杆" if is_cal else "未校准 · 默认死区"
		if _mobile_ui:
			_thumb_status_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_cal else MobileUiTheme.TEXT_MUTED)
		else:
			_thumb_status_lbl.add_theme_color_override("font_color", Color(0.42, 0.96, 0.78) if is_cal else Color(0.68, 0.78, 0.88))

	if _thumb_left_btn != null:
		_style_segmented_btn(_thumb_left_btn, _thumb_left_hand, false)


func _on_feel_option_selected(fkey: String, value: Variant) -> void:
	match fkey:
		"stroke_mode":
			var sm := str(value)
			_stroke_mode = sm
			if _settings != null:
				_settings.set_value("stroke_mode", sm)
			_refresh_feel_ui()
			stroke_mode_changed.emit(sm)
		"miscue_enabled":
			var en := bool(value)
			_miscue_enabled = en
			if _settings != null:
				_settings.set_value("miscue_enabled", en)
			_refresh_feel_ui()
			miscue_enabled_changed.emit(en)
		"dramatic_cam_mode":
			var dm := str(value)
			_dramatic_cam_mode = dm
			_refresh_feel_ui()
			dramatic_cam_mode_changed.emit(dm)


func _on_toggle_thumb_left_hand() -> void:
	_thumb_left_hand = not _thumb_left_hand
	_thumb_calibrator.set_left_hand_mirror(_thumb_left_hand)
	if not _thumb_profile.is_empty():
		_thumb_profile["left_hand_mirror"] = _thumb_left_hand
	if _settings != null:
		_settings.set_value("thumb_arc_left_hand", _thumb_left_hand)
	_refresh_feel_ui()
	thumb_arc_left_hand_changed.emit(_thumb_left_hand)


func _on_reset_thumb_calibration() -> void:
	_thumb_calibrator.reset_calibration()
	_thumb_profile = {}
	if _settings != null:
		_settings.set_value("thumb_arc_profile", {})
	if _thumb_cal_pad != null:
		_thumb_cal_pad.clear_trails()
	_refresh_feel_ui()
	thumb_arc_reset_requested.emit()


func _handle_thumb_calibration_pull(raw_samples: Array, travel_px: float) -> Dictionary:
	if not _thumb_calibrator.is_calibrating():
		_thumb_calibrator.start_calibration()
	var res := _thumb_calibrator.record_calibration_pull(raw_samples, travel_px)
	var ok := bool(res.get("ok", false))
	var cnt := int(res.get("count", 0))
	var completed := bool(res.get("completed", false))
	if not ok:
		_update_thumb_cal_labels(cnt, "拉动距离过短，请再自然下拉一次", MobileUiTheme.STREET_ORANGE if _mobile_ui else Color(1.0, 0.56, 0.36))
		return res
	if _thumb_cal_pad != null:
		_thumb_cal_pad.add_completed_trail(raw_samples)
	if completed:
		var prof: Dictionary = res.get("profile", _thumb_calibrator.export_profile())
		_thumb_profile = prof.duplicate(true)
		if _settings != null:
			_settings.set_value("thumb_arc_profile", _thumb_profile)
		if _thumb_cal_pad != null:
			var knots_var: Variant = _thumb_profile.get("baseline_knots", [])
			if knots_var is Array:
				var display_knots: Array[float] = []
				for k in (knots_var as Array):
					var fv := float(k)
					display_knots.append(-fv if _thumb_left_hand else fv)
				_thumb_cal_pad.set_fitted_baseline(display_knots)
		_refresh_feel_ui()
		var done_msg := "个人拇指弧线已学习并保存" if _mobile_ui else "✓ 个人拇指弧线已学习并保存"
		_update_thumb_cal_labels(cnt, done_msg, MobileUiTheme.NEON_LIME if _mobile_ui else Color(0.40, 0.98, 0.74))
		thumb_arc_calibrated.emit(_thumb_profile.duplicate(true))
	else:
		_update_thumb_cal_labels(cnt, "已记录第 %d 次拉杆，请继续自然下拉" % cnt, MobileUiTheme.CYBER_CYAN if _mobile_ui else Color(0.46, 0.90, 1.0))
	return res


func _update_thumb_cal_labels(count: int, feedback: String, col: Color) -> void:
	if _thumb_cal_guide_lbl != null:
		_thumb_cal_guide_lbl.text = "请按平时握机姿势，在下方拉杆区自然下拉并松手 3 次（%d / 3）" % clampi(count, 0, 3)
	if _thumb_cal_feedback_lbl != null:
		_thumb_cal_feedback_lbl.text = feedback
		_thumb_cal_feedback_lbl.add_theme_color_override("font_color", col)


func _on_option_selected(skey: String, value: Variant) -> void:
	if _updating_ui or _settings == null:
		return
	_settings.set_value(skey, value)
	refresh_from_settings()
	settings_changed.emit()


func _on_slider_changed(skey: String, pct_value: float) -> void:
	if _updating_ui or _settings == null:
		return
	var norm := clampf(pct_value / 100.0, 0.0, 1.0)
	_settings.set_value(skey, norm)
	if _slider_groups.has(skey):
		var lbl: Label = (_slider_groups[skey] as Dictionary)["label"]
		lbl.text = "%d%%" % int(round(norm * 100.0))
	settings_changed.emit()


func _on_reset_defaults() -> void:
	if _settings == null:
		return
	_settings.reset_defaults()
	refresh_from_settings()
	settings_changed.emit()


# ===========================================================================
# DESKTOP BUILD (Preserved intact)
# ===========================================================================
func _build_ui() -> void:
	_root = Control.new()
	_root.name = "SettingsRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.015, 0.025, 0.040, 0.28)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	var modal := PanelContainer.new()
	_modal = modal
	modal.name = "SettingsModal"
	modal.custom_minimum_size = Vector2(980, 640)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var mstyle := StyleBoxFlat.new()
	mstyle.bg_color = Color(0.042, 0.066, 0.098, 0.90)
	mstyle.border_color = Color(0.30, 0.72, 0.86, 0.65)
	mstyle.set_border_width_all(1)
	mstyle.set_corner_radius_all(14)
	mstyle.content_margin_left = 24
	mstyle.content_margin_right = 24
	mstyle.content_margin_top = 18
	mstyle.content_margin_bottom = 18
	modal.add_theme_stylebox_override("panel", mstyle)
	center.add_child(modal)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 12)
	modal.add_child(main_vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	main_vbox.add_child(hdr)

	var title := _make_label("◆ 图形与系统设置", 22, Color(0.96, 0.98, 1.0))
	hdr.add_child(title)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(hdr_sp)

	var preset_defs := [
		["low", "低 Low"],
		["medium", "中 Medium"],
		["high", "高 High"],
		["ultra", "极致 Ultra"],
	]
	for pd in preset_defs:
		var pkey: String = pd[0]
		var btn := _make_base_button(pd[1], 13)
		btn.custom_minimum_size = Vector2(96, 32)
		btn.pressed.connect(func() -> void: select_preset(pkey))
		_preset_buttons[pkey] = btn
		hdr.add_child(btn)

	var status_pill := PanelContainer.new()
	var sp_style := StyleBoxFlat.new()
	sp_style.bg_color = Color(0.08, 0.14, 0.20, 0.92)
	sp_style.border_color = Color(0.34, 0.86, 0.74, 0.60)
	sp_style.set_border_width_all(1)
	sp_style.set_corner_radius_all(8)
	sp_style.content_margin_left = 10
	sp_style.content_margin_right = 10
	sp_style.content_margin_top = 4
	sp_style.content_margin_bottom = 4
	status_pill.add_theme_stylebox_override("panel", sp_style)
	hdr.add_child(status_pill)

	_preset_status_lbl = _make_label("当前预设：极致 Ultra", 13, Color(0.42, 0.96, 0.78))
	status_pill.add_child(_preset_status_lbl)

	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 8)
	main_vbox.add_child(tab_bar)

	_tab_buttons.clear()
	for i in range(TAB_TITLES.size()):
		var tbtn := _make_base_button(TAB_TITLES[i], 15)
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.custom_minimum_size = Vector2(0, 38)
		var idx := i
		tbtn.pressed.connect(func() -> void: select_tab(idx))
		_tab_buttons.append(tbtn)
		tab_bar.add_child(tbtn)

	main_vbox.add_child(HSeparator.new())

	var body_panel := PanelContainer.new()
	body_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color(0.032, 0.050, 0.075, 0.72)
	bstyle.border_color = Color(0.24, 0.42, 0.56, 0.35)
	bstyle.set_border_width_all(1)
	bstyle.set_corner_radius_all(10)
	bstyle.content_margin_left = 18
	bstyle.content_margin_right = 18
	bstyle.content_margin_top = 14
	bstyle.content_margin_bottom = 14
	body_panel.add_theme_stylebox_override("panel", bstyle)
	main_vbox.add_child(body_panel)

	var pages_holder := Control.new()
	pages_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.add_child(pages_holder)

	_tab_scrolls.clear()
	_tab_pages.clear()
	_tab_pages.append(_build_display_tab(pages_holder))
	_tab_pages.append(_build_lighting_tab(pages_holder))
	_tab_pages.append(_build_materials_tab(pages_holder))
	_tab_pages.append(_build_audio_tab(pages_holder))
	_tab_pages.append(_build_feel_tab(pages_holder))

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	main_vbox.add_child(footer)

	var reset_btn := _make_base_button("恢复默认", 14)
	reset_btn.custom_minimum_size = Vector2(126, 38)
	_style_pill_button(reset_btn, false, false)
	reset_btn.pressed.connect(_on_reset_defaults)
	footer.add_child(reset_btn)

	var hint_lbl := _make_label("所有画质与音效修改实时生效 — 可直接观察四周 3D 球台效果", 13, Color(0.68, 0.80, 0.88))
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(hint_lbl)

	var save_btn := _make_accent_button("保存并关闭 (Esc)", Color(0.14, 0.56, 0.44))
	save_btn.custom_minimum_size = Vector2(180, 38)
	save_btn.pressed.connect(func() -> void: close(true))
	footer.add_child(save_btn)

	select_tab(0)
	_build_thumb_cal_overlay()


# ===========================================================================
# MOBILE SCHEME B BUILD (Clean Techwear Settings Center)
# ===========================================================================
func _build_mobile_ui() -> void:
	_root = Control.new()
	_root.name = "SettingsRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	var modal := PanelContainer.new()
	_modal = modal
	modal.name = "SettingsModal"
	modal.custom_minimum_size = Vector2(1480, 684)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var mstyle := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_PANEL, MobileUiTheme.BORDER_STRONG, 2, 0, 4, Vector2(6, 6)
	)
	mstyle.set_content_margin_all(0)
	modal.add_theme_stylebox_override("panel", mstyle)
	center.add_child(modal)

	var bg_tex := ColorRect.new()
	bg_tex.color = MobileUiTheme.BG_PANEL
	bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_tex.material = MobileUiTheme.create_street_panel_material(
		MobileUiTheme.NEON_LIME, 0.032, 0.024, 0.09, 0.14, 0.06
	)
	bg_tex.resized.connect(func() -> void:
		var sm := bg_tex.material as ShaderMaterial
		if sm != null:
			sm.set_shader_parameter("panel_size", bg_tex.size)
	)
	modal.add_child(bg_tex)

	var shell_v := VBoxContainer.new()
	shell_v.add_theme_constant_override("separation", 0)
	modal.add_child(shell_v)

	var top_accent := ColorRect.new()
	top_accent.custom_minimum_size = Vector2(0, 4)
	top_accent.color = MobileUiTheme.NEON_LIME
	top_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell_v.add_child(top_accent)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	shell_v.add_child(margin)

	var main_vbox := VBoxContainer.new()
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_theme_constant_override("separation", 10)
	margin.add_child(main_vbox)

	# Header: Skewed Sticker + Title + Preset Pills + Status Pill
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(hdr)

	var sticker := PanelContainer.new()
	sticker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sticker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sticker.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(
		MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK
	))
	sticker.add_child(_make_mobile_label(
		"SYSTEM // CONFIG",
		12,
		MobileUiTheme.TEXT_DARK,
		MobileUiTheme.get_display_italic_font()
	))
	hdr.add_child(sticker)

	hdr.add_child(_make_mobile_label(
		"系统设置",
		22,
		MobileUiTheme.TEXT_PRIMARY,
		MobileUiTheme.get_display_italic_font()
	))

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(hdr_sp)

	var preset_defs := [
		["low", "低"],
		["medium", "中"],
		["high", "高"],
		["ultra", "极致"],
	]
	for pd in preset_defs:
		var pkey: String = pd[0]
		var btn := _make_base_button(pd[1], 13)
		btn.custom_minimum_size = Vector2(68, 34)
		btn.pressed.connect(func() -> void: select_preset(pkey))
		_preset_buttons[pkey] = btn
		hdr.add_child(btn)

	var status_pill := PanelContainer.new()
	status_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sp_style := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID, MobileUiTheme.NEON_LIME, 1, 0, 3, Vector2.ZERO
	)
	sp_style.content_margin_left = 10
	sp_style.content_margin_right = 10
	sp_style.content_margin_top = 5
	sp_style.content_margin_bottom = 5
	status_pill.add_theme_stylebox_override("panel", sp_style)
	hdr.add_child(status_pill)

	_preset_status_lbl = _make_mobile_label("当前：高 High", 12, MobileUiTheme.NEON_LIME, MobileUiTheme.get_bold_font())
	status_pill.add_child(_preset_status_lbl)

	# 5 Category Tabs with crisp vector icons (ic_cam_pro / ic_flame / ic_table / ic_volume / ic_haptic)
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 8)
	main_vbox.add_child(tab_bar)

	_tab_buttons.clear()
	for i in range(TAB_TITLES.size()):
		var tbtn := _make_mobile_centered_tab_button(MOBILE_TAB_ICONS[i], TAB_TITLES[i], 14, 17)
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.custom_minimum_size = Vector2(0, 42)
		var idx := i
		tbtn.pressed.connect(func() -> void: select_tab(idx))
		_tab_buttons.append(tbtn)
		tab_bar.add_child(tbtn)

	# Tab body area (no ugly HTML5 HSeparator)
	var body_panel := PanelContainer.new()
	body_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var bstyle := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID, MobileUiTheme.BORDER_SUBTLE, 1, 0, 4, Vector2.ZERO
	)
	bstyle.content_margin_left = 12
	bstyle.content_margin_right = 12
	bstyle.content_margin_top = 10
	bstyle.content_margin_bottom = 10
	body_panel.add_theme_stylebox_override("panel", bstyle)
	main_vbox.add_child(body_panel)

	var pages_holder := Control.new()
	pages_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.add_child(pages_holder)

	_tab_scrolls.clear()
	_tab_pages.clear()
	_tab_pages.append(_build_display_tab(pages_holder))
	_tab_pages.append(_build_lighting_tab(pages_holder))
	_tab_pages.append(_build_materials_tab(pages_holder))
	_tab_pages.append(_build_audio_tab(pages_holder))
	_tab_pages.append(_build_feel_tab(pages_holder))

	# Footer bar
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	main_vbox.add_child(footer)

	var reset_btn := MobileUiTheme.make_icon_button("reset", "恢复默认", "dark", 14)
	reset_btn.custom_minimum_size = Vector2(138, 44)
	reset_btn.focus_mode = Control.FOCUS_NONE
	reset_btn.pressed.connect(_on_reset_defaults)
	footer.add_child(reset_btn)

	var hint_lbl := _make_mobile_label("设置修改实时生效并自动保存", 12, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_body_font())
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(hint_lbl)

	var save_btn := _make_mobile_centered_cta_button("check", "保存并关闭", "lime", 15, 17)
	save_btn.custom_minimum_size = Vector2(182, 44)
	save_btn.pressed.connect(func() -> void: close(true))
	footer.add_child(save_btn)

	select_tab(0)
	_build_thumb_cal_overlay()


func _build_display_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 8 if _mobile_ui else 10)
	# Desktop-only options (Window Mode, VSync) are strictly excluded on Mobile
	if not _mobile_ui:
		_add_option_row(box, "显示模式", "切换窗口化、无边框或独占全屏", "window_mode", [
			["窗口", "windowed"],
			["无边框全屏", "borderless"],
			["独占全屏", "fullscreen"],
		])
		_add_option_row(box, "垂直同步 VSync", "消除画面撕裂，自适应模式兼顾低延迟", "vsync", [
			["开启", "enabled"],
			["关闭", "disabled"],
			["自适应", "adaptive"],
		])
	_add_option_row(box, "帧率上限 FPS Cap", "限制最高渲染帧率以降低功耗与发热", "fps_cap", [
		["不限", 0],
		["60 FPS", 60],
		["120 FPS", 120],
		["144 FPS", 144],
	])
	var msaa_opts: Array = [
		["关闭", 0],
		["2x", 1],
		["4x", 2],
	]
	if not _mobile_ui:
		msaa_opts.append(["8x", 3])
	_add_option_row(box, "多重采样 MSAA 3D", "硬件几何边缘抗锯齿（推荐 4x）", "msaa_3d", msaa_opts)
	_add_option_row(box, "后期抗锯齿 Post-AA", "平滑高光与细线锯齿（FXAA / TAA）", "post_aa", [
		["关闭", "off"],
		["FXAA", "fxaa"],
		["TAA", "taa"],
	])
	_add_option_row(box, "3D 渲染比例", "降低内部 3D 分辨率可大幅提升帧率", "render_scale", [
		["75%", 0.75],
		["85%", 0.85],
		["100% 原生", 1.0],
	])
	_add_option_row(box, "界面缩放 UI Scale", "适配不同尺寸屏幕界面大小", "ui_scale", [
		["85%", 0.85],
		["100%", 1.0],
		["115%", 1.15],
		["130%", 1.30],
	])
	_add_option_row(box, "实时帧率显示", "在屏幕右上角显示轻量 FPS 计数", "show_fps", [
		["关闭", false],
		["开启", true],
	])
	return box


func _build_lighting_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 8 if _mobile_ui else 10)
	_add_option_row(box, "环境光遮蔽 SSAO", "增强库边、球体与袋口角落立体纵深阴影", "ssao", [
		["关闭", "off"],
		["中 Medium", "medium"],
		["高 High", "high"],
	])
	_add_option_row(box, "间接光反弹 SSIL", "模拟翠绿/湖蓝台呢向球体与库边的漫反射溢色", "ssil", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "屏幕空间反射 SSR", "增强花梨木扶手、镀铬饰条与球面光泽反射", "ssr", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "球厅反射探针", "实时为 16 颗球反射顶棚灯带与球厅空间环境", "reflection_probe", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "软阴影质量", "控制多灯源投影数量与 PCF 柔边过滤精度", "shadow_quality", [
		["低", 0],
		["中", 1],
		["高", 2],
		["极致", 3],
	])
	_add_option_row(box, "HDR 柔和泛光 Glow", "为顶棚灯带、壁灯与球面高光增添影院级光晕", "glow", [
		["关闭", "off"],
		["柔和", "soft"],
		["强烈", "strong"],
	])
	_add_option_row(box, "电影色调映射 Tonemap", "AgX 保留鲜艳球色不偏色，ACES 对比更锐利", "tonemap", [
		["AgX (推荐)", "agx"],
		["ACES", "aces"],
		["Filmic", "filmic"],
	])
	_add_option_row(box, "色彩防色带 Debanding", "消除暗部渐变与灯光衰减区域的阶梯色带", "debanding", [
		["关闭", false],
		["开启", true],
	])
	return box


func _build_materials_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 8 if _mobile_ui else 16)
	_add_option_row(box, "球面磨损与细微划痕", "控制酚醛树脂球面的撞击微痕、划痕与清漆损耗", "ball_wear", [
		["全新 0%", 0.0],
		["轻微 50%", 0.5],
		["真实 100%", 1.0],
		["沧桑 140%", 1.4],
	])
	_add_option_row(box, "实时 16 球接触阴影 AO", "解析级球底柔和暗影，消除悬空感并随落袋渐隐", "contact_ao", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "巧克粉尘与光束浮尘", "出杆巧克轻雾、大力撞击微尘及顶灯微粒浮尘", "vfx_enabled", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "球台台呢配色", "随时切换星牌经典翠绿 6811 或乔氏赛场湖蓝", "cloth_theme", [
		["星牌翠绿", "green"],
		["乔氏湖蓝", "blue"],
	])
	_add_option_row(box, "3D 陪练助教", "在球桌旁显示 3D 台球助教并同步互动动作与视线追踪", "show_coach_avatar", [
		["关闭", false],
		["开启", true],
	])
	return box


func _build_audio_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 8 if _mobile_ui else 12)
	_add_slider_row(box, "主音量 Master", "控制全局所有台球音效与房间混响输出音量", "master_volume")
	_add_slider_row(box, "击球与碰撞音效 SFX", "控制出杆、球球清脆撞击、碰库与进袋声响", "sfx_volume")
	_add_slider_row(box, "台呢滚动声 Roll", "控制球体高速滑行与纯滚时的细微毛呢摩擦声", "roll_volume")
	_add_option_row(box, "陪练人声语音", "开启或关闭台球陪练小妹的教学讲解与实战互动语音", "voice_enabled", [
		["开启", true],
		["关闭", false],
	])
	_add_slider_row(box, "陪练语音音量", "独立调节陪练小妹讲解、夸奖与调侃语音音量", "voice_volume")
	_add_option_row(box, "语音空间质感", "球厅近场模拟真实桌边微混响融合音效，纯净干声极致贴耳", "voice_space", [
		["球厅近场", "hall"],
		["纯净干声", "dry"],
	])
	_add_option_row(box, "爵士背景音乐 BGM", "开启或关闭球厅爵士酒廊背景音乐自动轮播", "music_enabled", [
		["开启", true],
		["关闭", false],
	])
	_add_slider_row(box, "背景音乐音量", "独立调节爵士酒廊背景音乐音量（人声讲解时自动柔降）", "music_volume")
	_add_option_row(box, "火热动态配乐", "连进升温与蓝焰无双时自动切入动感配乐，失误后平滑回归爵士", "dynamic_hot_music", [
		["开启", true],
		["关闭", false],
	])
	_add_option_row(box, "大厅人声主题曲", "主菜单播放原创人声主题曲，进入对局自动平滑切回纯音乐爵士", "lobby_theme_mode", [
		["双曲轮播", "both"],
		["一杆惊江湖", "jianghu"],
		["八方清台", "memphis"],
		["仅纯爵士", "jazz"],
	])
	_add_music_track_row(box)
	_add_option_row(box, "线性触感反馈", "安卓线性马达碰撞、微调齿轮与蓄力手感", "haptics_strength", [
		["关闭", "off"],
		["轻柔", "light"],
		["标准", "medium"],
		["强劲", "strong"],
	])
	_add_option_row(box, "滚球台呢微震", "高速滚球时叠加极轻低频滚布颗粒触感", "haptics_roll_enabled", [
		["关闭", false],
		["开启", true],
	])
	return box


func _build_feel_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 8 if _mobile_ui else 14)
	_add_feel_option_row(box, "出杆手感", "经典直杆为标准直出，拟真直拉根据拉杆直线度微幅影响出杆偏航角", "stroke_mode", [
		["经典直杆", "classic"],
		["拟真直拉", "realistic"],
	])
	_add_feel_option_row(box, "连续滑杆物理", "开启后允许击点超出皮头抓球极限，强塞重打将产生滑杆偏移", "miscue_enabled", [
		["关闭", false],
		["开启（超极限易滑杆）", true],
	])
	_add_thumb_arc_row(box)
	_add_feel_option_row(box, "精彩戏剧慢镜", "在进球关键时刻自动切换节奏感慢镜（绝不提前剧透进球结果）", "dramatic_cam_mode", [
		["关闭", "off"],
		["实战轻缓", "subtle"],
		["大片慢镜", "cinematic"],
	])
	return box


func _add_feel_option_row(parent: VBoxContainer, title_text: String, desc_text: String, fkey: String, options: Array) -> void:
	var row := _make_row_container(parent, 52 if _mobile_ui else 44)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 2)
	row.add_child(left)

	left.add_child(_make_row_title_label(title_text))
	var dl := _make_row_desc_label(desc_text)
	dl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	left.add_child(dl)

	var btn_group := HBoxContainer.new()
	btn_group.alignment = BoxContainer.ALIGNMENT_END
	btn_group.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn_group.add_theme_constant_override("separation", 6)
	row.add_child(btn_group)

	var entries: Array = []
	for opt in options:
		var lbl_str: String = opt[0]
		var val: Variant = opt[1]
		var b := _make_base_button(lbl_str, 13)
		b.custom_minimum_size = Vector2(166 if lbl_str.length() >= 7 else (112 if _mobile_ui else 104), 38 if _mobile_ui else 34)
		var captured_val: Variant = val
		b.pressed.connect(func() -> void: _on_feel_option_selected(fkey, captured_val))
		btn_group.add_child(b)
		entries.append({"button": b, "value": val})
	_feel_option_groups[fkey] = entries


func _add_thumb_arc_row(parent: VBoxContainer) -> void:
	var row := _make_row_container(parent, 56 if _mobile_ui else 50)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 2)
	row.add_child(left)

	left.add_child(_make_row_title_label("拇指自然弧线"))
	_thumb_status_lbl = _make_row_desc_label("未校准 · 默认死区")
	left.add_child(_thumb_status_lbl)

	var btn_group := HBoxContainer.new()
	btn_group.alignment = BoxContainer.ALIGNMENT_END
	btn_group.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn_group.add_theme_constant_override("separation", 8 if _mobile_ui else 6)
	row.add_child(btn_group)

	_thumb_left_btn = _make_base_button("左手镜像", 13)
	_thumb_left_btn.custom_minimum_size = Vector2(104 if _mobile_ui else 96, 38 if _mobile_ui else 34)
	_style_segmented_btn(_thumb_left_btn, _thumb_left_hand, false)
	_thumb_left_btn.pressed.connect(_on_toggle_thumb_left_hand)
	btn_group.add_child(_thumb_left_btn)

	if _mobile_ui:
		var cal_btn := MobileUiTheme.make_icon_button("target", "校准弧线", "cyan", 13)
		cal_btn.custom_minimum_size = Vector2(126, 38)
		cal_btn.focus_mode = Control.FOCUS_NONE
		cal_btn.pressed.connect(open_thumb_calibration)
		btn_group.add_child(cal_btn)

		var rst_btn := MobileUiTheme.make_icon_button("reset", "重置", "dark", 13)
		rst_btn.custom_minimum_size = Vector2(86, 38)
		rst_btn.focus_mode = Control.FOCUS_NONE
		rst_btn.pressed.connect(_on_reset_thumb_calibration)
		btn_group.add_child(rst_btn)
	else:
		var cal_btn := _make_accent_button("▶ 校准弧线", Color(0.14, 0.48, 0.62))
		cal_btn.custom_minimum_size = Vector2(114, 34)
		cal_btn.pressed.connect(open_thumb_calibration)
		btn_group.add_child(cal_btn)

		var rst_btn := _make_base_button("重置", 13)
		rst_btn.custom_minimum_size = Vector2(72, 34)
		_style_pill_button(rst_btn, false, false)
		rst_btn.pressed.connect(_on_reset_thumb_calibration)
		btn_group.add_child(rst_btn)


func _build_thumb_cal_overlay() -> void:
	_thumb_cal_overlay = Control.new()
	_thumb_cal_overlay.name = "ThumbArcCalOverlay"
	_thumb_cal_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_thumb_cal_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_thumb_cal_overlay.visible = false
	_root.add_child(_thumb_cal_overlay)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if _mobile_ui else Color(0.010, 0.018, 0.030, 0.68)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_thumb_cal_overlay.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_thumb_cal_overlay.add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(480 if _mobile_ui else 460, 440 if _mobile_ui else 420)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	if _mobile_ui:
		var cs := MobileUiTheme.make_panel_style(
			MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME, 2, 4, 4, Vector2(6, 6)
		)
		cs.content_margin_left = 22
		cs.content_margin_right = 22
		cs.content_margin_top = 18
		cs.content_margin_bottom = 18
		card.add_theme_stylebox_override("panel", cs)
	else:
		var cs := StyleBoxFlat.new()
		cs.bg_color = Color(0.040, 0.066, 0.100, 0.98)
		cs.border_color = Color(0.36, 0.88, 0.98, 0.82)
		cs.set_border_width_all(2)
		cs.set_corner_radius_all(14)
		cs.content_margin_left = 22
		cs.content_margin_right = 22
		cs.content_margin_top = 18
		cs.content_margin_bottom = 18
		card.add_theme_stylebox_override("panel", cs)
	center.add_child(card)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	card.add_child(v)

	if _mobile_ui:
		var title := _make_mobile_label("拇指自然弧线校准", 19, MobileUiTheme.NEON_LIME, MobileUiTheme.get_display_italic_font())
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(title)
	else:
		var title := _make_label("◆ 拇指自然弧线校准", 19, Color(0.96, 0.98, 1.0))
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		v.add_child(title)

	_thumb_cal_guide_lbl = _make_label("请按平时握机姿势，在下方拉杆区自然下拉并松手 3 次（0 / 3）", 13, MobileUiTheme.TEXT_SECONDARY if _mobile_ui else Color(0.84, 0.92, 0.98))
	_thumb_cal_guide_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_thumb_cal_guide_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_thumb_cal_guide_lbl)

	var pad_wrap := CenterContainer.new()
	v.add_child(pad_wrap)
	_thumb_cal_pad = ThumbArcCalibrationPad.new()
	_thumb_cal_pad.ui_font = _ui_font
	_thumb_cal_pad.mobile_theme = _mobile_ui
	_thumb_cal_pad.pull_finished.connect(func(samples: Array, travel_px: float) -> void:
		_handle_thumb_calibration_pull(samples, travel_px)
	)
	pad_wrap.add_child(_thumb_cal_pad)

	_thumb_cal_feedback_lbl = _make_label("自然下拉并松手即可记录轨迹", 13, MobileUiTheme.TEXT_SECONDARY if _mobile_ui else Color(0.76, 0.88, 0.96))
	_thumb_cal_feedback_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_thumb_cal_feedback_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	v.add_child(btn_row)

	if _mobile_ui:
		var retry_btn := MobileUiTheme.make_icon_button("reset", "重新校准", "dark", 14)
		retry_btn.custom_minimum_size = Vector2(134, 40)
		retry_btn.focus_mode = Control.FOCUS_NONE
		retry_btn.pressed.connect(func() -> void:
			_thumb_calibrator.start_calibration()
			if _thumb_cal_pad != null:
				_thumb_cal_pad.clear_trails()
			_update_thumb_cal_labels(0, "自然下拉并松手即可记录轨迹", MobileUiTheme.TEXT_SECONDARY)
		)
		btn_row.add_child(retry_btn)

		var done_btn := MobileUiTheme.make_icon_button("check", "完成并关闭", "lime", 14)
		done_btn.custom_minimum_size = Vector2(150, 40)
		done_btn.focus_mode = Control.FOCUS_NONE
		done_btn.pressed.connect(close_thumb_calibration)
		btn_row.add_child(done_btn)
	else:
		var retry_btn := _make_base_button("重新校准", 14)
		retry_btn.custom_minimum_size = Vector2(126, 36)
		_style_pill_button(retry_btn, false, false)
		retry_btn.pressed.connect(func() -> void:
			_thumb_calibrator.start_calibration()
			if _thumb_cal_pad != null:
				_thumb_cal_pad.clear_trails()
			_update_thumb_cal_labels(0, "自然下拉并松手即可记录轨迹", Color(0.76, 0.88, 0.96))
		)
		btn_row.add_child(retry_btn)

		var done_btn := _make_accent_button("完成并关闭", Color(0.14, 0.56, 0.44))
		done_btn.custom_minimum_size = Vector2(142, 36)
		done_btn.pressed.connect(close_thumb_calibration)
		btn_row.add_child(done_btn)


func _unhandled_input(event: InputEvent) -> void:
	if not is_open() or not is_thumb_calibration_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_thumb_calibration()
			get_viewport().set_input_as_handled()


func _add_music_track_row(parent: VBoxContainer) -> void:
	var row := _make_row_container(parent, 54 if _mobile_ui else 48)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 2)
	row.add_child(left)

	left.add_child(_make_row_title_label("当前播放曲目"))
	_music_track_lbl = _make_mobile_label(
		"丝绒夜幕 · 醇厚萨克斯 (Velvet Break - Late Night Sax)",
		12,
		MobileUiTheme.NEON_LIME,
		MobileUiTheme.get_bold_font()
	) if _mobile_ui else _make_label(
		"丝绒夜幕 · 醇厚萨克斯 (Velvet Break - Late Night Sax)",
		13,
		Color(0.98, 0.86, 0.56)
	)
	_music_track_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	left.add_child(_music_track_lbl)

	if _mobile_ui:
		var skip_btn := MobileUiTheme.make_icon_button("chevron_right", "下一曲", "dark", 13)
		skip_btn.custom_minimum_size = Vector2(116, 38)
		skip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		skip_btn.focus_mode = Control.FOCUS_NONE
		skip_btn.pressed.connect(func() -> void: next_music_requested.emit())
		row.add_child(skip_btn)
	else:
		var skip_btn := _make_base_button("▶▶ 下一曲", 13)
		skip_btn.custom_minimum_size = Vector2(118, 34)
		skip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_style_pill_button(skip_btn, false, false)
		skip_btn.pressed.connect(func() -> void: next_music_requested.emit())
		row.add_child(skip_btn)


func _make_tab_vbox(parent: Control, sep: int) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if _mobile_ui:
		MobileUiTheme.style_scroll_container(scroll, MobileUiTheme.NEON_LIME)
	parent.add_child(scroll)
	_tab_scrolls.append(scroll)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", sep)
	scroll.add_child(box)
	return box


func _make_row_container(parent: VBoxContainer, min_h: int) -> HBoxContainer:
	if _mobile_ui:
		var card := PanelContainer.new()
		var cst := MobileUiTheme.make_panel_style(
			MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_SUBTLE, 1, 0, 3, Vector2.ZERO
		)
		cst.content_margin_left = 14
		cst.content_margin_right = 14
		cst.content_margin_top = 8
		cst.content_margin_bottom = 8
		card.add_theme_stylebox_override("panel", cst)
		parent.add_child(card)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		row.custom_minimum_size = Vector2(0, max(38, min_h - 16))
		card.add_child(row)
		return row

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.custom_minimum_size = Vector2(0, min_h)
	parent.add_child(row)
	return row


func _make_row_title_label(text: String) -> Label:
	if _mobile_ui:
		return _make_mobile_label(text, 14, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_bold_font())
	return _make_label(text, 14, Color(0.95, 0.97, 1.0))


func _make_row_desc_label(text: String) -> Label:
	if _mobile_ui:
		return _make_mobile_label(text, 12, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_body_font())
	return _make_label(text, 12, Color(0.62, 0.74, 0.84))


func _add_option_row(parent: VBoxContainer, title_text: String, desc_text: String, skey: String, options: Array) -> void:
	var row := _make_row_container(parent, 52 if _mobile_ui else 40)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 2 if _mobile_ui else 1)
	row.add_child(left)

	left.add_child(_make_row_title_label(title_text))
	left.add_child(_make_row_desc_label(desc_text))

	var btn_group := HBoxContainer.new()
	btn_group.alignment = BoxContainer.ALIGNMENT_END
	btn_group.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn_group.add_theme_constant_override("separation", 6)
	row.add_child(btn_group)

	var entries: Array = []
	for opt in options:
		var lbl_str: String = opt[0]
		var val: Variant = opt[1]
		var b := _make_base_button(lbl_str, 13)
		var min_w := 92 if options.size() >= 4 else 110
		if not _mobile_ui:
			min_w = 88 if options.size() >= 4 else 104
		if lbl_str.length() >= 5:
			min_w = maxi(min_w, 102 if _mobile_ui else 96)
		b.custom_minimum_size = Vector2(min_w, 38 if _mobile_ui else 32)
		var captured_val: Variant = val
		b.pressed.connect(func() -> void: _on_option_selected(skey, captured_val))
		btn_group.add_child(b)
		entries.append({"button": b, "value": val})
	_option_groups[skey] = entries


func _add_slider_row(parent: VBoxContainer, title_text: String, desc_text: String, skey: String) -> void:
	var row := _make_row_container(parent, 58 if _mobile_ui else 56)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 2)
	row.add_child(left)

	left.add_child(_make_row_title_label(title_text))
	left.add_child(_make_row_desc_label(desc_text))

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = 100.0
	slider.custom_minimum_size = Vector2(340 if _mobile_ui else 300, 32 if _mobile_ui else 28)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	if _mobile_ui:
		MobileUiTheme.style_slider(slider, MobileUiTheme.NEON_LIME)
	slider.value_changed.connect(func(v: float) -> void: _on_slider_changed(skey, v))
	row.add_child(slider)

	var val_lbl := _make_mobile_label("100%", 15, MobileUiTheme.NEON_LIME, MobileUiTheme.get_mono_num_font()) if _mobile_ui else _make_label("100%", 15, Color(0.42, 0.94, 0.82))
	val_lbl.custom_minimum_size = Vector2(56, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(val_lbl)

	_slider_groups[skey] = {"slider": slider, "label": val_lbl}


func _style_segmented_btn(btn: Button, selected: bool, is_preset: bool) -> void:
	if _mobile_ui:
		_style_mobile_segmented_btn(btn, selected, is_preset)
	else:
		_style_pill_button(btn, selected, is_preset)


func _style_mobile_segmented_btn(btn: Button, selected: bool, is_preset: bool) -> void:
	var sb_norm: StyleBoxFlat
	var sb_hover: StyleBoxFlat
	var sb_press: StyleBoxFlat
	var fg_norm: Color
	var fg_hover: Color
	if selected:
		var accent := MobileUiTheme.NEON_LIME
		sb_norm = MobileUiTheme.make_panel_style(accent, Color("F5FFB8"), 2, 0, 3, Vector2(2, 2))
		sb_hover = MobileUiTheme.make_panel_style(accent.lightened(0.10), Color.WHITE, 2, 0, 3, Vector2(2, 2))
		sb_press = MobileUiTheme.make_panel_style(accent.darkened(0.10), accent, 2, 0, 3, Vector2(1, 1))
		fg_norm = MobileUiTheme.TEXT_DARK
		fg_hover = MobileUiTheme.TEXT_DARK
		btn.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_preset else MobileUiTheme.get_bold_font())
	else:
		sb_norm = MobileUiTheme.make_panel_style(MobileUiTheme.BG_ELEVATED, MobileUiTheme.BORDER_STRONG, 1, 0, 3, Vector2.ZERO)
		sb_hover = MobileUiTheme.make_panel_style(MobileUiTheme.BG_ELEVATED.lightened(0.08), MobileUiTheme.NEON_LIME, 1, 0, 3, Vector2(1, 1))
		sb_press = MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME, 1, 0, 3, Vector2.ZERO)
		fg_norm = MobileUiTheme.TEXT_SECONDARY
		fg_hover = MobileUiTheme.TEXT_PRIMARY
		btn.add_theme_font_override("font", MobileUiTheme.get_bold_font())

	for sb in [sb_norm, sb_hover, sb_press]:
		sb.content_margin_left = 10
		sb.content_margin_right = 10
		sb.content_margin_top = 4
		sb.content_margin_bottom = 4

	btn.add_theme_stylebox_override("normal", sb_norm)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_press)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_color_override("font_color", fg_norm)
	btn.add_theme_color_override("font_hover_color", fg_hover)
	btn.add_theme_color_override("font_pressed_color", fg_norm)
	btn.add_theme_color_override("font_focus_color", fg_norm)


func _make_mobile_label(text: String, font_size: int, col: Color, font_res: Font) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if font_res != null:
		lbl.add_theme_font_override("font", font_res)
	elif _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_mobile_centered_tab_button(icon_name: String, label_text: String, font_size: int, icon_px: int) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var hb := HBoxContainer.new()
	hb.name = "CenteredRow"
	hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 7)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hb)
	var ic := MobileUiTheme.make_icon_rect(icon_name, icon_px, MobileUiTheme.TEXT_MUTED)
	ic.name = "BtnIcon"
	hb.add_child(ic)
	var lbl := _make_mobile_label(label_text, font_size, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_bold_font())
	lbl.name = "BtnLabel"
	hb.add_child(lbl)
	return btn


func _make_mobile_centered_cta_button(icon_name: String, label_text: String, variant: String, font_size: int, icon_px: int) -> Button:
	var btn := _make_mobile_centered_tab_button(icon_name, label_text, font_size, icon_px)
	MobileUiTheme.style_cta_button(btn, variant, font_size)
	var fg := btn.get_theme_color("font_color")
	var font_res := btn.get_theme_font("font")
	var row := btn.get_node_or_null("CenteredRow")
	if row != null:
		var ic := row.get_node_or_null("BtnIcon") as TextureRect
		if ic != null:
			ic.modulate = fg
		var lbl := row.get_node_or_null("BtnLabel") as Label
		if lbl != null:
			lbl.add_theme_color_override("font_color", fg)
			if font_res != null:
				lbl.add_theme_font_override("font", font_res)
	return btn


func _tint_mobile_tab_button(btn: Button, col: Color) -> void:
	var row := btn.get_node_or_null("CenteredRow")
	if row == null:
		return
	var ic := row.get_node_or_null("BtnIcon") as TextureRect
	if ic != null:
		ic.modulate = col
	var lbl := row.get_node_or_null("BtnLabel") as Label
	if lbl != null:
		lbl.add_theme_color_override("font_color", col)


func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_base_button(text: String, font_size: int) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	if _ui_font != null:
		btn.add_theme_font_override("font", _ui_font)
	btn.add_theme_font_size_override("font_size", font_size)
	return btn


func _make_accent_button(text: String, base_col: Color) -> Button:
	var btn := _make_base_button(text, 14)
	var normal := StyleBoxFlat.new()
	normal.bg_color = base_col
	normal.border_color = base_col.lightened(0.32)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	btn.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = base_col.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	return btn


func _style_tab_button(btn: Button, active: bool) -> void:
	var st := StyleBoxFlat.new()
	if active:
		st.bg_color = Color(0.14, 0.42, 0.56, 0.94)
		st.border_color = Color(0.38, 0.88, 0.98, 0.92)
		btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	else:
		st.bg_color = Color(0.075, 0.110, 0.155, 0.85)
		st.border_color = Color(0.24, 0.38, 0.48, 0.45)
		btn.add_theme_color_override("font_color", Color(0.76, 0.84, 0.92))
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.08)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)


func _style_pill_button(btn: Button, selected: bool, is_preset: bool) -> void:
	var st := StyleBoxFlat.new()
	if selected:
		st.bg_color = Color(0.14, 0.56, 0.46, 0.96) if is_preset else Color(0.16, 0.48, 0.66, 0.96)
		st.border_color = Color(0.38, 0.96, 0.78, 0.95) if is_preset else Color(0.42, 0.88, 1.0, 0.95)
		btn.add_theme_color_override("font_color", Color(0.99, 1.0, 1.0))
	else:
		st.bg_color = Color(0.082, 0.118, 0.165, 0.88)
		st.border_color = Color(0.25, 0.38, 0.48, 0.48)
		btn.add_theme_color_override("font_color", Color(0.78, 0.86, 0.93))
	st.set_border_width_all(1)
	st.set_corner_radius_all(7)
	st.content_margin_left = 8
	st.content_margin_right = 8
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.10)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)


func _update_responsive_layout() -> void:
	if _modal == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var vp_sz := vp.get_visible_rect().size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		return
	if _mobile_ui:
		var mw := clampf(vp_sz.x - 40.0, 520.0, 1480.0)
		var mh := clampf(vp_sz.y - 24.0, 360.0, 696.0)
		_modal.custom_minimum_size = Vector2(mw, mh)
		return
	var mw := minf(980.0, vp_sz.x - 80.0)
	var mh := minf(640.0, vp_sz.y - 60.0)
	_modal.custom_minimum_size = Vector2(mw, mh)


func _create_cjk_font() -> Font:
	return UiFont.get_font()
