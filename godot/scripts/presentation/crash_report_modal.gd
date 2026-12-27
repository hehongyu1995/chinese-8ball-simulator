class_name CrashReportModal
extends CanvasLayer

## Responsive dark-glass diagnostics modal for inspecting, copying, and exporting
## crash backtraces and breadcrumb logs on both 20:9 mobile (Xiaomi 15 Pro) and desktop.

signal closed()

var _ui_font: Font = null
var _root: Control = null
var _modal: PanelContainer = null
var _modal_style: StyleBoxFlat = null
var _title_lbl: Label = null
var _subtitle_lbl: Label = null
var _text_edit: TextEdit = null
var _status_lbl: Label = null


func _init() -> void:
	layer = 20


func _ready() -> void:
	_ui_font = _create_cjk_font()
	_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	_root.visible = false


func _input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			close()
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func is_open() -> bool:
	return _root != null and _root.visible


func open(report_text: String, auto_crash_alert: bool = false) -> void:
	if _root == null:
		return
	_update_responsive_layout()
	if auto_crash_alert:
		_title_lbl.text = "⚠ 检测到上次异常闪退 · 诊断日志"
		_title_lbl.add_theme_color_override("font_color", Color(1.0, 0.72, 0.36))
		_modal_style.border_color = Color(0.98, 0.56, 0.32, 0.85)
	else:
		_title_lbl.text = "⚠ 运行与崩溃诊断日志"
		_title_lbl.add_theme_color_override("font_color", Color(0.96, 0.98, 1.0))
		_modal_style.border_color = Color(0.30, 0.72, 0.86, 0.70)

	_text_edit.text = report_text
	_text_edit.scroll_vertical = 0
	_text_edit.set_caret_line(0)
	_status_lbl.text = ""
	_root.visible = true


func close() -> void:
	if _root == null or not _root.visible:
		return
	CrashDiag.clear_unread_flag()
	_root.visible = false
	closed.emit()


func _on_copy_pressed() -> void:
	var content := _text_edit.text if _text_edit != null else ""
	if DisplayServer.get_name() != "headless":
		DisplayServer.clipboard_set(content)
		_status_lbl.text = "✓ 已复制全部日志到剪贴板！直接粘贴发给助手即可"
	else:
		_status_lbl.text = "✓ 已准备日志内容（headless 模式跳过剪贴板写入）"
	_status_lbl.add_theme_color_override("font_color", Color(0.36, 0.96, 0.68))


func _on_export_pressed() -> void:
	var res := CrashDiag.export_report_to_file()
	if bool(res.get("ok", false)):
		_status_lbl.text = "✓ 已导出到：" + str(res.get("path", ""))
		_status_lbl.add_theme_color_override("font_color", Color(0.36, 0.96, 0.68))
	else:
		_status_lbl.text = "× 导出失败，请点击「一键复制全部日志」"
		_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.45, 0.42))


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "CrashReportRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.015, 0.025, 0.040, 0.62)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_modal = PanelContainer.new()
	_modal.name = "CrashReportPanel"
	_modal.custom_minimum_size = Vector2(960, 620)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	_modal_style = StyleBoxFlat.new()
	_modal_style.bg_color = Color(0.042, 0.066, 0.098, 0.94)
	_modal_style.border_color = Color(0.30, 0.72, 0.86, 0.70)
	_modal_style.set_border_width_all(1)
	_modal_style.set_corner_radius_all(14)
	_modal_style.content_margin_left = 20
	_modal_style.content_margin_right = 20
	_modal_style.content_margin_top = 16
	_modal_style.content_margin_bottom = 16
	_modal.add_theme_stylebox_override("panel", _modal_style)
	center.add_child(_modal)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10)
	_modal.add_child(vbox)

	_title_lbl = _make_label("⚠ 运行与崩溃诊断日志", 21, Color(0.96, 0.98, 1.0))
	vbox.add_child(_title_lbl)

	_subtitle_lbl = _make_label("点击下方「一键复制全部日志」后直接粘贴发回即可精准定位闪退行", 13, Color(0.74, 0.86, 0.94))
	_subtitle_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_subtitle_lbl)

	_text_edit = TextEdit.new()
	_text_edit.name = "ReportTextEdit"
	_text_edit.editable = false
	_text_edit.selecting_enabled = true
	_text_edit.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_text_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_text_edit.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text_edit.focus_mode = Control.FOCUS_CLICK
	if _ui_font != null:
		_text_edit.add_theme_font_override("font", _ui_font)
	_text_edit.add_theme_font_size_override("font_size", 13)
	_text_edit.add_theme_color_override("font_readonly_color", Color(0.88, 0.94, 0.98))
	_text_edit.add_theme_color_override("font_color", Color(0.88, 0.94, 0.98))
	var te_style := StyleBoxFlat.new()
	te_style.bg_color = Color(0.022, 0.036, 0.056, 0.95)
	te_style.border_color = Color(0.24, 0.42, 0.56, 0.55)
	te_style.set_border_width_all(1)
	te_style.set_corner_radius_all(8)
	te_style.set_content_margin_all(10)
	_text_edit.add_theme_stylebox_override("normal", te_style)
	_text_edit.add_theme_stylebox_override("read_only", te_style)
	_text_edit.add_theme_stylebox_override("focus", te_style)
	vbox.add_child(_text_edit)

	_status_lbl = _make_label("", 13, Color(0.36, 0.96, 0.68))
	_status_lbl.custom_minimum_size = Vector2(0, 20)
	_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_status_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	var btn_copy := _make_accent_button("◆ 一键复制全部日志", Color(0.14, 0.56, 0.44))
	btn_copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_copy.custom_minimum_size = Vector2(0, 48)
	btn_copy.pressed.connect(_on_copy_pressed)
	btn_row.add_child(btn_copy)

	var btn_export := _make_accent_button("◆ 导出日志到文件", Color(0.16, 0.46, 0.72))
	btn_export.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_export.custom_minimum_size = Vector2(0, 48)
	btn_export.pressed.connect(_on_export_pressed)
	btn_row.add_child(btn_export)

	var btn_close := _make_accent_button("关闭", Color(0.16, 0.21, 0.28))
	btn_close.custom_minimum_size = Vector2(128, 48)
	btn_close.pressed.connect(close)
	btn_row.add_child(btn_close)


func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_accent_button(text: String, base_col: Color) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	if _ui_font != null:
		btn.add_theme_font_override("font", _ui_font)
	btn.add_theme_font_size_override("font_size", 15)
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


func _update_responsive_layout() -> void:
	if _modal == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var vp_sz := vp.get_visible_rect().size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		return
	var pad_x := 40.0 if vp_sz.x < 1100.0 else 80.0
	var pad_y := 32.0 if vp_sz.y < 760.0 else 60.0
	var mw := clampf(vp_sz.x - pad_x, 320.0, 1020.0)
	var mh := clampf(vp_sz.y - pad_y, 260.0, 680.0)
	_modal.custom_minimum_size = Vector2(mw, mh)


func _create_cjk_font() -> Font:
	return UiFont.get_font()
