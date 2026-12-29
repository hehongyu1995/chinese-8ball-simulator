class_name GlossaryModal
extends CanvasLayer

## Interactive Chinese 8-Ball Slang & Physics Encyclopedia Modal.
## Supports focused per-stage learning ("本关必学黑话") and full 21-term browsing
## ("全部台球黑话图鉴") with clear, spacious, color-coded cards on mobile & desktop.

signal closed()

var _ui_font: Font = null
var _is_mobile: bool = false
var _root: Control = null
var _modal: PanelContainer = null
var _modal_mat: ShaderMaterial = null

var _header_title_lbl: Label = null
var _header_sub_lbl: Label = null
var _mode_toggle_btn: Button = null
var _cat_bar: HBoxContainer = null
var _cat_buttons: Dictionary = {} # cat_name -> Button
var _term_list_scroll: ScrollContainer = null
var _term_list_box: VBoxContainer = null
var _stage_pills_bar: HBoxContainer = null

var _detail_scroll: ScrollContainer = null
var _detail_cat_lbl: Label = null
var _detail_title_lbl: Label = null
var _detail_slang_lbl: Label = null
var _detail_plain_lbl: Label = null
var _detail_physics_lbl: Label = null
var _detail_tip_lbl: Label = null

var _encyclopedia_mode: bool = false
var _stage_title: String = ""
var _stage_term_ids: Array = []
var _active_category: String = "全部"
var _active_term_id: String = ""
var _term_buttons: Dictionary = {} # term_id -> Button


func _init() -> void:
	layer = 16


func _ready() -> void:
	_ui_font = UiFont.get_font()
	_is_mobile = MobileUiTheme.is_mobile_ui_active()
	_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	_root.visible = false


func is_open() -> bool:
	return _root != null and _root.visible


func get_active_term_id() -> String:
	return _active_term_id


func is_encyclopedia_mode() -> bool:
	return _encyclopedia_mode


func open_for_stage(stage_title: String, term_ids: Array, focus_term_id: String = "") -> void:
	_stage_title = stage_title
	_stage_term_ids = term_ids.duplicate()
	_encyclopedia_mode = _stage_term_ids.is_empty()
	_active_category = "全部"
	var chosen := focus_term_id
	if chosen.is_empty() and not _stage_term_ids.is_empty():
		chosen = str(_stage_term_ids[0])
	_active_term_id = chosen
	_update_responsive_layout()
	_rebuild_navigation()
	_select_term(_active_term_id)
	_root.visible = true


func open_encyclopedia(focus_term_id: String = "") -> void:
	_stage_title = ""
	_stage_term_ids = []
	_encyclopedia_mode = true
	_active_category = "全部"
	_active_term_id = focus_term_id
	_update_responsive_layout()
	_rebuild_navigation()
	_select_term(_active_term_id)
	_root.visible = true


func close() -> void:
	if _root == null or not _root.visible:
		return
	_root.visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()


func _toggle_browse_mode() -> void:
	if _stage_term_ids.is_empty():
		return
	_encyclopedia_mode = not _encyclopedia_mode
	_active_category = "全部"
	_rebuild_navigation()
	if not _encyclopedia_mode and not _stage_term_ids.has(_active_term_id):
		_select_term(str(_stage_term_ids[0]))
	else:
		_select_term(_active_term_id)


func _rebuild_navigation() -> void:
	var all_entries := BilliardGlossary.get_all_entries()

	if _encyclopedia_mode:
		_header_title_lbl.text = "台球黑话与物理图鉴" if _is_mobile else "◆ 台球黑话与物理精讲图鉴"
		_header_sub_lbl.text = "收录 %d 个真实中式八球核心术语 · 用大白话 + 真实物理一次讲透" % all_entries.size()
		_mode_toggle_btn.visible = not _stage_term_ids.is_empty()
		_mode_toggle_btn.text = "回到本关必学" if _is_mobile else "← 回到本关必学"
		_cat_bar.visible = true
		_stage_pills_bar.visible = false
		_term_list_scroll.visible = true
		_rebuild_category_buttons()
		_rebuild_encyclopedia_list()
	else:
		_header_title_lbl.text = "本关台球黑话精讲" if _is_mobile else "◆ 本关台球黑话精讲"
		_header_sub_lbl.text = _stage_title if not _stage_title.is_empty() else "点选上方术语，秒懂概念与打法原理"
		_mode_toggle_btn.visible = true
		_mode_toggle_btn.text = ("全部 %d 个黑话图鉴" % all_entries.size()) if _is_mobile else ("全部 %d 个黑话图鉴 →" % all_entries.size())
		_cat_bar.visible = false
		_stage_pills_bar.visible = true
		_term_list_scroll.visible = false
		_rebuild_stage_pills()


func _rebuild_category_buttons() -> void:
	for cat_key in _cat_buttons.keys():
		var btn: Button = _cat_buttons[cat_key]
		if _is_mobile:
			_style_mobile_cat_chip(btn, cat_key == _active_category)
		else:
			_style_pill(btn, cat_key == _active_category, false)


func _rebuild_stage_pills() -> void:
	for ch in _stage_pills_bar.get_children():
		ch.queue_free()
	_term_buttons.clear()
	var entries := BilliardGlossary.get_entries_for_ids(_stage_term_ids)
	for entry in entries:
		var tid := str(entry.get("id", ""))
		var stitle := str(entry.get("short_title", tid))
		var b := _make_base_button(stitle if _is_mobile else ("● " + stitle), 15)
		b.custom_minimum_size = Vector2(150, 38)
		var captured := tid
		b.pressed.connect(func() -> void: _select_term(captured))
		_stage_pills_bar.add_child(b)
		_term_buttons[tid] = b


func _rebuild_encyclopedia_list() -> void:
	for ch in _term_list_box.get_children():
		ch.queue_free()
	_term_buttons.clear()
	var entries := BilliardGlossary.get_entries_by_category(_active_category)
	var first_id := ""
	for entry in entries:
		var tid := str(entry.get("id", ""))
		if first_id.is_empty():
			first_id = tid
		var stitle := str(entry.get("short_title", tid))
		var cat := str(entry.get("category", ""))
		var b := _make_base_button("%s · %s" % [stitle, cat] if _is_mobile else ("%s  (%s)" % [stitle, cat]), 14)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 40 if _is_mobile else 38)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var captured := tid
		b.pressed.connect(func() -> void: _select_term(captured))
		_term_list_box.add_child(b)
		_term_buttons[tid] = b
	if not _term_buttons.has(_active_term_id) and not first_id.is_empty():
		_active_term_id = first_id


func _select_term(term_id: String) -> void:
	var entry := BilliardGlossary.get_entry(term_id)
	if entry.is_empty():
		var all := BilliardGlossary.get_all_entries()
		if all.is_empty():
			return
		entry = all[0]
		term_id = str(entry.get("id", ""))

	_active_term_id = term_id
	for tid in _term_buttons.keys():
		if _is_mobile:
			MobileUiTheme.style_tab_button(_term_buttons[tid] as Button, tid == _active_term_id, MobileUiTheme.NEON_LIME)
		else:
			_style_pill(_term_buttons[tid] as Button, tid == _active_term_id, true)

	_detail_cat_lbl.text = str(entry.get("category", "")) if _is_mobile else ("● " + str(entry.get("category", "")))
	_detail_title_lbl.text = str(entry.get("title", ""))
	_detail_slang_lbl.text = str(entry.get("slang", ""))
	_detail_plain_lbl.text = str(entry.get("plain_meaning", ""))
	_detail_physics_lbl.text = str(entry.get("physics_deep_dive", ""))
	_detail_tip_lbl.text = str(entry.get("real_table_tip", ""))
	if _detail_scroll != null:
		_detail_scroll.scroll_vertical = 0


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "GlossaryRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	# Clickable translucent dark scrim.
	var scrim := Button.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.flat = true
	scrim.focus_mode = Control.FOCUS_NONE
	scrim.pressed.connect(close)
	_root.add_child(scrim)

	var scrim_bg := ColorRect.new()
	scrim_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim_bg.color = MobileUiTheme.SCRIM_MODAL if _is_mobile else Color(0.015, 0.025, 0.042, 0.72)
	scrim_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(scrim_bg)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_modal = PanelContainer.new()
	_modal.custom_minimum_size = Vector2(960, 600)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	if _is_mobile:
		var m_style := MobileUiTheme.make_panel_style(
			MobileUiTheme.BG_PANEL,
			MobileUiTheme.CYBER_CYAN,
			2,
			4,
			4,
			Vector2(6, 6)
		)
		m_style.set_content_margin_all(18)
		_modal.add_theme_stylebox_override("panel", m_style)
		_modal_mat = MobileUiTheme.create_street_panel_material(
			MobileUiTheme.CYBER_CYAN, 0.035, 0.028, 0.12, 0.18, 0.07
		)
		_modal.material = _modal_mat
	else:
		var m_style := StyleBoxFlat.new()
		m_style.bg_color = Color(0.042, 0.068, 0.102, 0.96)
		m_style.border_color = Color(0.32, 0.84, 0.92, 0.78)
		m_style.set_border_width_all(2)
		m_style.set_corner_radius_all(14)
		m_style.set_content_margin_all(20)
		_modal.add_theme_stylebox_override("panel", m_style)
	center.add_child(_modal)

	var root_vbox := VBoxContainer.new()
	root_vbox.add_theme_constant_override("separation", 10 if _is_mobile else 12)
	_modal.add_child(root_vbox)

	# Header bar.
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	root_vbox.add_child(hdr)

	if _is_mobile:
		var ico_b := PanelContainer.new()
		ico_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ico_b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var ib_st := MobileUiTheme.make_skew_tag_style(MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_DARK)
		ib_st.content_margin_left = 9
		ib_st.content_margin_right = 9
		ib_st.content_margin_top = 5
		ib_st.content_margin_bottom = 5
		ico_b.add_theme_stylebox_override("panel", ib_st)
		ico_b.add_child(MobileUiTheme.make_icon_rect("book", 20, MobileUiTheme.TEXT_DARK))
		hdr.add_child(ico_b)

	var title_col := VBoxContainer.new()
	title_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_col.add_theme_constant_override("separation", 2)
	hdr.add_child(title_col)
	_header_title_lbl = _make_mobile_label("本关台球黑话精讲", 22, MobileUiTheme.TEXT_PRIMARY, true) if _is_mobile else _make_label("◆ 本关台球黑话精讲", 21, Color(0.98, 0.99, 1.0))
	title_col.add_child(_header_title_lbl)
	_header_sub_lbl = _make_mobile_label("", 12, MobileUiTheme.TEXT_MUTED) if _is_mobile else _make_label("", 13, Color(0.68, 0.82, 0.90))
	title_col.add_child(_header_sub_lbl)

	if _is_mobile:
		_mode_toggle_btn = MobileUiTheme.make_icon_button("book", "全部黑话图鉴", "cyan", 13)
		_mode_toggle_btn.custom_minimum_size = Vector2(168, 38)
	else:
		_mode_toggle_btn = _make_accent_button("全部黑话图鉴 →", Color(0.14, 0.42, 0.56))
		_mode_toggle_btn.custom_minimum_size = Vector2(174, 36)
	_mode_toggle_btn.pressed.connect(_toggle_browse_mode)
	hdr.add_child(_mode_toggle_btn)

	var close_btn: Button
	if _is_mobile:
		close_btn = MobileUiTheme.make_icon_button("close", "关闭", "ghost", 14)
		close_btn.custom_minimum_size = Vector2(92, 38)
	else:
		close_btn = _make_accent_button("× 关闭", Color(0.24, 0.28, 0.34))
		close_btn.custom_minimum_size = Vector2(92, 36)
	close_btn.pressed.connect(close)
	hdr.add_child(close_btn)

	# Category filter row (Encyclopedia mode).
	_cat_bar = HBoxContainer.new()
	_cat_bar.add_theme_constant_override("separation", 10 if _is_mobile else 8)
	root_vbox.add_child(_cat_bar)
	var cats: Array[String] = ["全部"]
	cats.append_array(BilliardGlossary.CATEGORY_ORDER)
	for c_name in cats:
		var cb := _make_base_button(c_name, 13)
		cb.custom_minimum_size = Vector2(98, 34 if _is_mobile else 32)
		var captured_cat := c_name
		cb.pressed.connect(func() -> void:
			_active_category = captured_cat
			_rebuild_category_buttons()
			_rebuild_encyclopedia_list()
			_select_term(_active_term_id)
		)
		_cat_bar.add_child(cb)
		_cat_buttons[c_name] = cb

	# Stage term pills bar (Stage mode).
	_stage_pills_bar = HBoxContainer.new()
	_stage_pills_bar.add_theme_constant_override("separation", 10)
	root_vbox.add_child(_stage_pills_bar)

	if not _is_mobile:
		root_vbox.add_child(HSeparator.new())

	# Body split: left term list (encyclopedia mode) + right spacious 4-card detail reader.
	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 16)
	root_vbox.add_child(body)

	_term_list_scroll = ScrollContainer.new()
	_term_list_scroll.custom_minimum_size = Vector2(248, 0)
	_term_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_term_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if _is_mobile:
		MobileUiTheme.style_scroll_container(_term_list_scroll, MobileUiTheme.NEON_LIME)
	body.add_child(_term_list_scroll)

	_term_list_box = VBoxContainer.new()
	_term_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_term_list_box.add_theme_constant_override("separation", 6)
	_term_list_scroll.add_child(_term_list_box)

	_detail_scroll = ScrollContainer.new()
	_detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if _is_mobile:
		MobileUiTheme.style_scroll_container(_detail_scroll, MobileUiTheme.CYBER_CYAN)
	body.add_child(_detail_scroll)

	var detail_v := VBoxContainer.new()
	detail_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_v.add_theme_constant_override("separation", 12)
	_detail_scroll.add_child(detail_v)

	# Title + category + slang strip.
	var title_row := HBoxContainer.new()
	title_row.add_theme_constant_override("separation", 12 if _is_mobile else 10)
	title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	detail_v.add_child(title_row)
	if _is_mobile:
		var cat_pill := PanelContainer.new()
		cat_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cat_pill.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_DARK))
		var cp_h := HBoxContainer.new()
		cp_h.add_theme_constant_override("separation", 5)
		cp_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		cat_pill.add_child(cp_h)
		cp_h.add_child(MobileUiTheme.make_icon_rect("book", 13, MobileUiTheme.TEXT_DARK))
		_detail_cat_lbl = _make_mobile_label("基本杆法", 12, MobileUiTheme.TEXT_DARK, false, true)
		cp_h.add_child(_detail_cat_lbl)
		title_row.add_child(cat_pill)

		_detail_title_lbl = _make_mobile_label("", 24, MobileUiTheme.TEXT_PRIMARY, true)
		_detail_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_detail_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title_row.add_child(_detail_title_lbl)

		var slang_card := _make_mobile_editorial_card(MobileUiTheme.BG_ELEVATED, MobileUiTheme.NEON_LIME)
		detail_v.add_child(slang_card)
		var slang_h := HBoxContainer.new()
		slang_h.add_theme_constant_override("separation", 10)
		slang_h.alignment = BoxContainer.ALIGNMENT_CENTER
		slang_card.add_child(slang_h)
		slang_h.add_child(MobileUiTheme.make_badge_pill("球房黑话", MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK))
		_detail_slang_lbl = _make_mobile_label("", 14, MobileUiTheme.NEON_LIME, false, true)
		_detail_slang_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_detail_slang_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		slang_h.add_child(_detail_slang_lbl)

		# Section 1: Plain-language analogy.
		var plain_card := _make_mobile_editorial_card(MobileUiTheme.BG_CARD, MobileUiTheme.CYBER_CYAN)
		detail_v.add_child(plain_card)
		var plain_v := VBoxContainer.new()
		plain_v.add_theme_constant_override("separation", 8)
		plain_card.add_child(plain_v)
		var p_hdr := HBoxContainer.new()
		p_hdr.add_theme_constant_override("separation", 8)
		p_hdr.add_child(MobileUiTheme.make_badge_pill("大白话秒懂", MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_DARK, "info"))
		plain_v.add_child(p_hdr)
		_detail_plain_lbl = _make_mobile_label("", 15, MobileUiTheme.TEXT_PRIMARY)
		_detail_plain_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		plain_v.add_child(_detail_plain_lbl)

		# Section 2: Real physics deep-dive.
		var phys_card := _make_mobile_editorial_card(MobileUiTheme.BG_CARD, MobileUiTheme.STREET_ORANGE)
		detail_v.add_child(phys_card)
		var phys_v := VBoxContainer.new()
		phys_v.add_theme_constant_override("separation", 8)
		phys_card.add_child(phys_v)
		var ph_hdr := HBoxContainer.new()
		ph_hdr.add_theme_constant_override("separation", 8)
		ph_hdr.add_child(MobileUiTheme.make_badge_pill("物理原理解读", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY, "bolt"))
		ph_hdr.add_child(_make_mobile_label("为什么会这样？", 12, MobileUiTheme.TEXT_MUTED, false, true))
		phys_v.add_child(ph_hdr)
		_detail_physics_lbl = _make_mobile_label("", 14, MobileUiTheme.TEXT_SECONDARY)
		_detail_physics_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		phys_v.add_child(_detail_physics_lbl)

		# Section 3: Table-ready practical rule.
		var tip_card := _make_mobile_editorial_card(MobileUiTheme.BG_CARD, MobileUiTheme.SUCCESS_GREEN)
		detail_v.add_child(tip_card)
		var tip_v := VBoxContainer.new()
		tip_v.add_theme_constant_override("separation", 8)
		tip_card.add_child(tip_v)
		var t_hdr := HBoxContainer.new()
		t_hdr.add_theme_constant_override("separation", 8)
		t_hdr.add_child(MobileUiTheme.make_badge_pill("球房实战口诀", MobileUiTheme.SUCCESS_GREEN, MobileUiTheme.TEXT_DARK, "target"))
		tip_v.add_child(t_hdr)
		_detail_tip_lbl = _make_mobile_label("", 15, MobileUiTheme.TEXT_PRIMARY)
		_detail_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip_v.add_child(_detail_tip_lbl)
	else:
		_detail_cat_lbl = _make_label("● 基本杆法", 13, Color(0.38, 0.94, 0.80))
		title_row.add_child(_detail_cat_lbl)
		_detail_title_lbl = _make_label("", 22, Color(0.99, 1.0, 1.0))
		_detail_title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_detail_title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		title_row.add_child(_detail_title_lbl)

		var slang_card := _make_section_card(Color(0.16, 0.12, 0.05, 0.88), Color(0.96, 0.76, 0.28, 0.55))
		detail_v.add_child(slang_card)
		_detail_slang_lbl = _make_label("", 14, Color(1.0, 0.88, 0.54))
		_detail_slang_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		slang_card.add_child(_detail_slang_lbl)

		# Section 1: Plain-language analogy.
		var plain_card := _make_section_card(Color(0.06, 0.12, 0.16, 0.90), Color(0.32, 0.86, 0.96, 0.45))
		detail_v.add_child(plain_card)
		var plain_v := VBoxContainer.new()
		plain_v.add_theme_constant_override("separation", 6)
		plain_card.add_child(plain_v)
		plain_v.add_child(_make_label("一、大白话秒懂", 15, Color(0.42, 0.92, 1.0)))
		_detail_plain_lbl = _make_label("", 16, Color(0.95, 0.98, 1.0))
		_detail_plain_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		plain_v.add_child(_detail_plain_lbl)

		# Section 2: Real physics deep-dive.
		var phys_card := _make_section_card(Color(0.055, 0.095, 0.145, 0.90), Color(0.44, 0.68, 0.96, 0.40))
		detail_v.add_child(phys_card)
		var phys_v := VBoxContainer.new()
		phys_v.add_theme_constant_override("separation", 6)
		phys_card.add_child(phys_v)
		phys_v.add_child(_make_label("二、背后的真实物理（为什么会这样？）", 15, Color(0.62, 0.82, 1.0)))
		_detail_physics_lbl = _make_label("", 15, Color(0.88, 0.93, 0.98))
		_detail_physics_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		phys_v.add_child(_detail_physics_lbl)

		# Section 3: Table-ready practical rule.
		var tip_card := _make_section_card(Color(0.055, 0.145, 0.105, 0.92), Color(0.34, 0.94, 0.66, 0.55))
		detail_v.add_child(tip_card)
		var tip_v := VBoxContainer.new()
		tip_v.add_theme_constant_override("separation", 6)
		tip_card.add_child(tip_v)
		tip_v.add_child(_make_label("三、球房实战口诀", 15, Color(0.42, 0.98, 0.72)))
		_detail_tip_lbl = _make_label("", 15, Color(0.94, 0.99, 0.96))
		_detail_tip_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		tip_v.add_child(_detail_tip_lbl)


func _make_section_card(bg_col: Color, border_col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = bg_col
	st.border_color = border_col
	st.set_border_width_all(1)
	st.set_corner_radius_all(10)
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 10
	st.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", st)
	return p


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
	var st := StyleBoxFlat.new()
	st.bg_color = base_col
	st.border_color = base_col.lightened(0.32)
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	st.content_margin_left = 12
	st.content_margin_right = 12
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = base_col.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)
	btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	return btn


func _style_pill(btn: Button, selected: bool, is_term: bool) -> void:
	var st := StyleBoxFlat.new()
	if selected:
		st.bg_color = Color(0.14, 0.54, 0.44, 0.96) if is_term else Color(0.15, 0.46, 0.62, 0.96)
		st.border_color = Color(0.38, 0.98, 0.78, 0.95) if is_term else Color(0.42, 0.88, 1.0, 0.95)
		btn.add_theme_color_override("font_color", Color(0.99, 1.0, 1.0))
	else:
		st.bg_color = Color(0.08, 0.12, 0.17, 0.88)
		st.border_color = Color(0.26, 0.40, 0.50, 0.50)
		btn.add_theme_color_override("font_color", Color(0.78, 0.87, 0.94))
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	st.content_margin_left = 10
	st.content_margin_right = 10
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
	var pad_x := 44.0 if (vp_sz.x < 1100.0 or _is_mobile) else 96.0
	var pad_y := 28.0 if _is_mobile else (32.0 if vp_sz.y < 760.0 else 68.0)
	var mw := clampf(vp_sz.x - pad_x, 360.0, 1140.0 if _is_mobile else 1020.0)
	var mh := clampf(vp_sz.y - pad_y, 320.0, 668.0 if _is_mobile else 640.0)
	_modal.custom_minimum_size = Vector2(mw, mh)
	if _modal_mat != null:
		_modal_mat.set_shader_parameter("panel_size", Vector2(mw, mh))
	if _term_list_scroll != null:
		_term_list_scroll.custom_minimum_size = Vector2(215.0 if mw < 780.0 else 258.0, 0.0)


func _make_mobile_editorial_card(bg_col: Color, accent_col: Color) -> PanelContainer:
	var p := PanelContainer.new()
	var st := MobileUiTheme.make_panel_style(bg_col, MobileUiTheme.BORDER_STRONG, 1, 0, 4, Vector2(3, 3))
	st.border_width_left = 4
	st.border_color = accent_col
	st.content_margin_left = 14
	st.content_margin_right = 14
	st.content_margin_top = 10
	st.content_margin_bottom = 10
	p.add_theme_stylebox_override("panel", st)
	return p


func _make_mobile_label(
	text: String,
	font_size: int,
	col: Color,
	display_italic: bool = false,
	bold: bool = false
) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if display_italic:
		lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	elif bold:
		lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	else:
		lbl.add_theme_font_override("font", MobileUiTheme.get_body_font())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _style_mobile_cat_chip(btn: Button, selected: bool) -> void:
	var st := StyleBoxFlat.new()
	st.corner_detail = 1
	st.set_corner_radius_all(2)
	st.skew = Vector2(0.16, 0.0)
	st.anti_aliasing = true
	st.anti_aliasing_size = 0.75
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 5
	st.content_margin_bottom = 5
	if selected:
		st.bg_color = MobileUiTheme.NEON_LIME
		st.border_color = Color("F5FFB8")
		st.set_border_width_all(2)
		st.shadow_color = MobileUiTheme.SHADOW_HARD
		st.shadow_size = 1
		st.shadow_offset = Vector2(3, 3)
		btn.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
		btn.add_theme_color_override("font_color", MobileUiTheme.TEXT_DARK)
		btn.add_theme_color_override("font_hover_color", MobileUiTheme.TEXT_DARK)
		btn.add_theme_color_override("font_pressed_color", MobileUiTheme.TEXT_DARK)
	else:
		st.bg_color = MobileUiTheme.BG_CARD
		st.border_color = MobileUiTheme.BORDER_STRONG
		st.set_border_width_all(1)
		st.shadow_size = 0
		btn.add_theme_font_override("font", MobileUiTheme.get_bold_font())
		btn.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
		btn.add_theme_color_override("font_hover_color", MobileUiTheme.TEXT_PRIMARY)
		btn.add_theme_color_override("font_pressed_color", MobileUiTheme.NEON_LIME)
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.09)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
