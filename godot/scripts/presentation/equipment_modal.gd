class_name EquipmentModal
extends CanvasLayer

## Dark-glass responsive "球房与器材工坊" modal (Desktop) and
## Scheme B Neon Street Techwear Gear Lab (Mobile) for selecting table model,
## cue shaft/butt, and leather tip. Displays real Nano Banana textures uncropped,
## segmented neon energy gauges on mobile (zero bullet dots), clean non-overlapping
## card tags, and gamer-friendly core equipment indicator badges.
## Strictly zero Emoji; uses only bundled NotoSansSC glyphs and verified safe symbols.

signal equipment_applied(table_id: String, cue_id: String, tip_id: String)
signal closed()

const GOLD_ACCENT := Color(1.0, 0.82, 0.30)
const CYAN_ACCENT := Color(0.26, 0.86, 1.0)
const OK_ACCENT := Color(0.36, 0.96, 0.72)
const AMBER_WARN := Color(1.0, 0.76, 0.32)
const MUTED_DOT := Color(0.22, 0.31, 0.40, 0.82)

const TAB_LABELS: Array[String] = [
	"◆ 球台型号 (4)",
	"◆ 球杆前节 (4)",
	"◆ 皮头硬度 (3)",
]

const MOBILE_TAB_LABELS: Array[String] = [
	"球台型号 (4)",
	"球杆前节 (4)",
	"皮头硬度 (3)",
]

const MOBILE_TAB_ICONS: Array[String] = [
	"table",
	"cue",
	"tip",
]

const CUE_WEIGHT_LABELS := {
	"maple_classic": "19oz",
	"ash_snooker": "17.5oz",
	"carbon_ld": "19oz",
	"heavy_power": "21oz",
}

var _ui_font: Font = null
var _mobile_ui: bool = false
var _root: Control = null
var _modal: PanelContainer = null
var _root_vbox: VBoxContainer = null

var _header_summary_lbl: Label = null
var _lock_banner: PanelContainer = null
var _lock_banner_lbl: Label = null
var _tab_buttons: Array[Button] = []
var _grid_scroll: ScrollContainer = null
var _card_grid: GridContainer = null
var _footer_stats_lbl: Label = null
var _mobile_footer_badges: HBoxContainer = null
var _reset_btn: Button = null
var _apply_btn: Button = null

var _selected_table_id: String = EquipmentCatalog.DEFAULT_TABLE_ID
var _selected_cue_id: String = EquipmentCatalog.DEFAULT_CUE_ID
var _selected_tip_id: String = EquipmentCatalog.DEFAULT_TIP_ID
var _active_tab: int = 0
var _lock_table: bool = false
var _lock_cue_tip: bool = false
var _lock_reason: String = ""

var _tex_cache: Dictionary = {}


func _init() -> void:
	layer = 32


func _ready() -> void:
	_ui_font = UiFont.get_font()
	_mobile_ui = MobileUiTheme.is_mobile_ui_active()
	if _mobile_ui:
		_build_mobile_ui()
	else:
		_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	_refresh_all()
	_root.visible = false


func open_modal(
	table_id: String,
	cue_id: String,
	tip_id: String,
	lock_table: bool = false,
	lock_cue_tip: bool = false,
	lock_reason: String = ""
) -> void:
	if _root == null:
		return
	_selected_table_id = table_id if EquipmentCatalog.is_valid_table_id(table_id) else EquipmentCatalog.DEFAULT_TABLE_ID
	_selected_cue_id = cue_id if EquipmentCatalog.is_valid_cue_id(cue_id) else EquipmentCatalog.DEFAULT_CUE_ID
	_selected_tip_id = tip_id if EquipmentCatalog.is_valid_tip_id(tip_id) else EquipmentCatalog.DEFAULT_TIP_ID
	_lock_table = lock_table
	_lock_cue_tip = lock_cue_tip
	_lock_reason = lock_reason.strip_edges()
	_update_responsive_layout()
	_refresh_all()
	_root.visible = true


func close_modal() -> void:
	if _root == null or not _root.visible:
		return
	_root.visible = false
	closed.emit()


func is_open() -> bool:
	return _root != null and _root.visible


func select_tab(tab_idx: int) -> void:
	_active_tab = clampi(tab_idx, 0, TAB_LABELS.size() - 1)
	if _root != null:
		_refresh_tabs()
		_rebuild_cards()
		if _grid_scroll != null:
			_grid_scroll.scroll_vertical = 0


func get_selected_equipment() -> Dictionary:
	return {
		"table_id": _selected_table_id,
		"cue_id": _selected_cue_id,
		"tip_id": _selected_tip_id,
	}


static func get_all_static_ui_strings() -> Array[String]:
	var strings: Array[String] = [
		"◆ 球房与器材工坊",
		"关闭 (Esc)",
		"◆ 球台型号 (4)",
		"◆ 球杆前节 (4)",
		"◆ 皮头硬度 (3)",
		"✓ 当前使用",
		"◆ 已锁定",
		"✓ 使用中 · 锁定",
		"点击选用",
		"恢复标准赛套",
		"✓ 应用器材",
		"◆ 当前模式已锁定部分器材，仍可自由浏览参数与纹理",
		"台速",
		"袋口严苛",
		"库边弹性",
		"顺逆毛",
		"低偏移",
		"传力爆发",
		"控球细腻",
		"咬球加塞",
		"容错范围",
		"前节",
		"后把",
		"袋口",
		"让点系数",
		"弹性",
		"打点半径",
		"顺逆毛开启",
		"· 物理差异真实生效，零隐藏辅助",
		# Mobile Scheme B strings
		"GEAR LAB // 48 LOADOUTS",
		"器材工坊",
		"返回",
		"球台型号 (4)",
		"球杆前节 (4)",
		"皮头硬度 (3)",
		"当前装备",
		"使用中",
		"已锁定",
		"恢复标准套",
		"应用装备",
		"91mm 宽容袋口",
		"85mm 赛级袋口",
		"84mm 紧凑袋口",
		"81mm 严苛紧袋",
		"稳重慢台",
		"标准台速",
		"极速快呢",
		"绒呢顺逆毛",
		"极低让点",
		"细尖低让点",
		"标准让点",
		"重杆高穿透",
		"软皮头 · 强咬球",
		"中硬皮头 · 均衡",
		"硬皮头 · 高爆发",
		"大范围加塞",
		"均衡控球",
		"硬弹直传",
		"真实物理参数生效 · 零隐藏辅助",
	]
	strings.append_array(EquipmentCatalog.get_all_ui_strings())
	return strings


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_modal()
			get_viewport().set_input_as_handled()


# ===========================================================================
# DESKTOP BUILD (Preserved intact)
# ===========================================================================
func _build_ui() -> void:
	_root = Control.new()
	_root.name = "EquipmentModalRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.014, 0.022, 0.036, 0.72)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_modal = PanelContainer.new()
	_modal.name = "EquipmentModalPanel"
	_modal.custom_minimum_size = Vector2(1140, 640)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var m_style := StyleBoxFlat.new()
	m_style.bg_color = Color(0.038, 0.060, 0.092, 0.96)
	m_style.border_color = Color(0.96, 0.78, 0.30, 0.76)
	m_style.set_border_width_all(2)
	m_style.set_corner_radius_all(14)
	m_style.content_margin_left = 18
	m_style.content_margin_right = 18
	m_style.content_margin_top = 12
	m_style.content_margin_bottom = 12
	_modal.add_theme_stylebox_override("panel", m_style)
	center.add_child(_modal)

	_root_vbox = VBoxContainer.new()
	_root_vbox.add_theme_constant_override("separation", 10)
	_modal.add_child(_root_vbox)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	_root_vbox.add_child(hdr)

	var title_lbl := _make_label("◆ 球房与器材工坊", 21, Color(0.98, 0.99, 1.0))
	hdr.add_child(title_lbl)

	var summary_pill := _make_panel(
		Color(0.062, 0.112, 0.156, 0.92),
		Color(0.28, 0.84, 0.96, 0.56),
		12,
		10,
		4
	)
	summary_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	summary_pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_header_summary_lbl = _make_label("", 13, Color(0.68, 0.94, 1.0))
	_header_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_header_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary_pill.add_child(_header_summary_lbl)
	hdr.add_child(summary_pill)

	var close_btn := _make_accent_button("关闭 (Esc)", Color(0.20, 0.25, 0.32), false, 14)
	close_btn.custom_minimum_size = Vector2(104, 38)
	close_btn.pressed.connect(close_modal)
	hdr.add_child(close_btn)

	_lock_banner = _make_panel(
		Color(0.22, 0.145, 0.045, 0.94),
		Color(0.98, 0.74, 0.26, 0.78),
		8,
		12,
		6
	)
	_lock_banner.visible = false
	_lock_banner_lbl = _make_label("", 13, Color(1.0, 0.90, 0.62))
	_lock_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_lock_banner.add_child(_lock_banner_lbl)
	_root_vbox.add_child(_lock_banner)

	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 10)
	_root_vbox.add_child(tab_bar)

	_tab_buttons.clear()
	for i in range(TAB_LABELS.size()):
		var btn := _make_base_button(TAB_LABELS[i], 15)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 38)
		var cap_i := i
		btn.pressed.connect(func() -> void: select_tab(cap_i))
		tab_bar.add_child(btn)
		_tab_buttons.append(btn)

	var body_frame := _make_panel(
		Color(0.026, 0.042, 0.066, 0.80),
		Color(0.24, 0.42, 0.56, 0.40),
		10,
		12,
		10
	)
	body_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_vbox.add_child(body_frame)

	_grid_scroll = ScrollContainer.new()
	_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	body_frame.add_child(_grid_scroll)

	_card_grid = GridContainer.new()
	_card_grid.columns = 2
	_card_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_grid.add_theme_constant_override("h_separation", 12)
	_card_grid.add_theme_constant_override("v_separation", 12)
	_grid_scroll.add_child(_card_grid)

	var footer_panel := _make_panel(
		Color(0.032, 0.054, 0.082, 0.94),
		Color(0.28, 0.52, 0.66, 0.48),
		10,
		14,
		8
	)
	_root_vbox.add_child(footer_panel)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	footer_panel.add_child(footer)

	var stats_v := VBoxContainer.new()
	stats_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_v.alignment = BoxContainer.ALIGNMENT_CENTER
	stats_v.add_theme_constant_override("separation", 2)
	footer.add_child(stats_v)

	_footer_stats_lbl = _make_label("", 13, Color(0.84, 0.95, 1.0))
	_footer_stats_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	stats_v.add_child(_footer_stats_lbl)

	var footer_note := _make_label("· 物理差异真实生效，零隐藏辅助", 11, Color(0.56, 0.70, 0.80))
	stats_v.add_child(footer_note)

	_reset_btn = _make_accent_button("恢复标准赛套", Color(0.14, 0.24, 0.34), false, 14)
	_reset_btn.custom_minimum_size = Vector2(138, 40)
	_reset_btn.pressed.connect(_on_reset_standard_pressed)
	footer.add_child(_reset_btn)

	_apply_btn = _make_accent_button("✓ 应用器材", Color(0.12, 0.58, 0.44), false, 15)
	_apply_btn.custom_minimum_size = Vector2(142, 40)
	_apply_btn.pressed.connect(_on_apply_pressed)
	footer.add_child(_apply_btn)


# ===========================================================================
# MOBILE SCHEME B BUILD (Neon Street Techwear Gear Lab)
# ===========================================================================
func _build_mobile_ui() -> void:
	_root = Control.new()
	_root.name = "EquipmentModalRoot"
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

	_modal = PanelContainer.new()
	_modal.name = "EquipmentModalPanel"
	_modal.custom_minimum_size = Vector2(1520, 684)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var m_style := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_PANEL, MobileUiTheme.BORDER_STRONG, 2, 0, 4, Vector2(6, 6)
	)
	m_style.set_content_margin_all(0)
	_modal.add_theme_stylebox_override("panel", m_style)
	center.add_child(_modal)

	var bg_tex := ColorRect.new()
	bg_tex.color = MobileUiTheme.BG_PANEL
	bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_tex.material = MobileUiTheme.create_street_panel_material(
		MobileUiTheme.CYBER_CYAN, 0.036, 0.028, 0.11, 0.16, 0.07
	)
	bg_tex.resized.connect(func() -> void:
		var sm := bg_tex.material as ShaderMaterial
		if sm != null:
			sm.set_shader_parameter("panel_size", bg_tex.size)
	)
	_modal.add_child(bg_tex)

	var shell_v := VBoxContainer.new()
	shell_v.add_theme_constant_override("separation", 0)
	_modal.add_child(shell_v)

	var top_accent := ColorRect.new()
	top_accent.custom_minimum_size = Vector2(0, 4)
	top_accent.color = MobileUiTheme.NEON_LIME
	top_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell_v.add_child(top_accent)

	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 12)
	shell_v.add_child(margin)

	_root_vbox = VBoxContainer.new()
	_root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_vbox.add_theme_constant_override("separation", 10)
	margin.add_child(_root_vbox)

	# Header: Skewed Sticker + Title + Live Combo Pill + Return
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	_root_vbox.add_child(hdr)

	var sticker := PanelContainer.new()
	sticker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sticker.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sticker.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(
		MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK
	))
	sticker.add_child(_make_mobile_label(
		"GEAR LAB // 48 LOADOUTS",
		12,
		MobileUiTheme.TEXT_DARK,
		MobileUiTheme.get_display_italic_font()
	))
	hdr.add_child(sticker)

	hdr.add_child(_make_mobile_label(
		"器材工坊",
		22,
		MobileUiTheme.TEXT_PRIMARY,
		MobileUiTheme.get_display_italic_font()
	))

	var sum_box := PanelContainer.new()
	sum_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sum_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sum_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID, MobileUiTheme.BORDER_SUBTLE, 1, 0, 3, Vector2.ZERO
	)
	sum_st.content_margin_left = 12
	sum_st.content_margin_right = 12
	sum_st.content_margin_top = 5
	sum_st.content_margin_bottom = 5
	sum_box.add_theme_stylebox_override("panel", sum_st)
	_header_summary_lbl = _make_mobile_label("", 13, MobileUiTheme.CYBER_CYAN, MobileUiTheme.get_bold_font())
	_header_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_header_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sum_box.add_child(_header_summary_lbl)
	hdr.add_child(sum_box)

	var close_btn := MobileUiTheme.make_icon_button("close", "返回", "dark", 14)
	close_btn.custom_minimum_size = Vector2(96, 38)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close_modal)
	hdr.add_child(close_btn)

	# Lock Notice Banner (Scheme B orange alert with ic_lock, zero diamond glyph)
	_lock_banner = PanelContainer.new()
	var lb_st := MobileUiTheme.make_panel_style(
		Color("2A170C"), MobileUiTheme.STREET_ORANGE, 1, 0, 3, Vector2.ZERO
	)
	lb_st.content_margin_left = 12
	lb_st.content_margin_right = 12
	lb_st.content_margin_top = 6
	lb_st.content_margin_bottom = 6
	_lock_banner.add_theme_stylebox_override("panel", lb_st)
	_lock_banner.visible = false
	var lb_h := HBoxContainer.new()
	lb_h.add_theme_constant_override("separation", 8)
	lb_h.alignment = BoxContainer.ALIGNMENT_BEGIN
	_lock_banner.add_child(lb_h)
	lb_h.add_child(MobileUiTheme.make_icon_rect("lock", 15, MobileUiTheme.STREET_ORANGE))
	_lock_banner_lbl = _make_mobile_label("", 12, Color("FFD4B8"), MobileUiTheme.get_bold_font())
	_lock_banner_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_lock_banner_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lb_h.add_child(_lock_banner_lbl)
	_root_vbox.add_child(_lock_banner)

	# 3 Category Tabs with Vector Icons (ic_table / ic_cue / ic_tip)
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 10)
	_root_vbox.add_child(tab_bar)

	_tab_buttons.clear()
	for i in range(MOBILE_TAB_LABELS.size()):
		var btn := _make_mobile_centered_tab_button(MOBILE_TAB_ICONS[i], MOBILE_TAB_LABELS[i], 15, 18)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 42)
		var cap_i := i
		btn.pressed.connect(func() -> void: select_tab(cap_i))
		tab_bar.add_child(btn)
		_tab_buttons.append(btn)

	# Main 2-Column Card Grid inside Scheme B ScrollContainer
	_grid_scroll = ScrollContainer.new()
	_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	MobileUiTheme.style_scroll_container(_grid_scroll, MobileUiTheme.NEON_LIME)
	_root_vbox.add_child(_grid_scroll)

	_card_grid = GridContainer.new()
	_card_grid.columns = 2
	_card_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_grid.add_theme_constant_override("h_separation", 12)
	_card_grid.add_theme_constant_override("v_separation", 12)
	_grid_scroll.add_child(_card_grid)

	# Footer Action Bar with Core Indicator Badge Strip (zero raw developer numbers)
	var footer_panel := PanelContainer.new()
	var fp_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_STRONG, 2, 0, 4, Vector2(4, 4)
	)
	fp_st.content_margin_left = 14
	fp_st.content_margin_right = 14
	fp_st.content_margin_top = 8
	fp_st.content_margin_bottom = 8
	footer_panel.add_theme_stylebox_override("panel", fp_st)
	_root_vbox.add_child(footer_panel)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer_panel.add_child(footer)

	var left_v := VBoxContainer.new()
	left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_v.alignment = BoxContainer.ALIGNMENT_CENTER
	left_v.add_theme_constant_override("separation", 4)
	footer.add_child(left_v)

	_mobile_footer_badges = HBoxContainer.new()
	_mobile_footer_badges.add_theme_constant_override("separation", 8)
	left_v.add_child(_mobile_footer_badges)

	left_v.add_child(_make_mobile_label(
		"真实物理参数生效 · 零隐藏辅助",
		11,
		MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_body_font()
	))

	_reset_btn = MobileUiTheme.make_icon_button("reset", "恢复标准套", "dark", 14)
	_reset_btn.custom_minimum_size = Vector2(146, 44)
	_reset_btn.focus_mode = Control.FOCUS_NONE
	_reset_btn.pressed.connect(_on_reset_standard_pressed)
	footer.add_child(_reset_btn)

	_apply_btn = MobileUiTheme.make_icon_button("check", "应用装备", "lime", 16)
	_apply_btn.custom_minimum_size = Vector2(160, 44)
	_apply_btn.focus_mode = Control.FOCUS_NONE
	_apply_btn.pressed.connect(_on_apply_pressed)
	footer.add_child(_apply_btn)


func _refresh_all() -> void:
	_refresh_header_and_footer()
	_refresh_lock_banner()
	_refresh_tabs()
	_rebuild_cards()


func _refresh_header_and_footer() -> void:
	var table_data := EquipmentCatalog.get_table(_selected_table_id)
	var cue_data := EquipmentCatalog.get_cue(_selected_cue_id)
	var tip_data := EquipmentCatalog.get_tip(_selected_tip_id)

	var t_name := str(table_data.get("name", ""))
	var c_name := _short_cue_name(str(cue_data.get("name", "")))
	var tp_name := _short_tip_name(str(tip_data.get("name", "")))

	if _header_summary_lbl != null:
		_header_summary_lbl.text = "%s · %s · %s" % [t_name, c_name, tp_name]

	var t_spec: Dictionary = table_data.get("table_spec_overrides", {})
	var t_phys: Dictionary = table_data.get("physics_overrides", {})
	var c_phys: Dictionary = cue_data.get("physics_overrides", {})
	var tp_phys: Dictionary = tip_data.get("physics_overrides", {})

	var corner_mm := int(round(float(t_spec.get("corner_opening", 0.085)) * 1000.0))
	var side_mm := int(round(float(t_spec.get("side_opening", 0.087)) * 1000.0))
	var mu_r := float(t_phys.get("mu_r", 0.015))
	var e_c := float(t_phys.get("e_c", 0.78))
	var mu_nap := float(t_phys.get("mu_nap", 0.0))
	var k_squirt := float(c_phys.get("k_squirt", 0.065))
	var e_tip := float(tp_phys.get("e_tip", 0.72))
	var max_off := float(tp_phys.get("max_tip_offset", 0.80))

	if _mobile_ui:
		if _mobile_footer_badges != null:
			for ch in _mobile_footer_badges.get_children():
				_mobile_footer_badges.remove_child(ch)
				ch.queue_free()

			# 1. Pocket badge (plain gamer language)
			var pocket_label := "%dmm 赛级袋口" % corner_mm
			var pocket_bg := MobileUiTheme.NEON_LIME
			var pocket_fg := MobileUiTheme.TEXT_DARK
			if corner_mm >= 90:
				pocket_label = "%dmm 宽容袋口" % corner_mm
				pocket_bg = MobileUiTheme.SUCCESS_GREEN
			elif corner_mm <= 82:
				pocket_label = "%dmm 严苛紧袋" % corner_mm
				pocket_bg = MobileUiTheme.HOT_MAGENTA
				pocket_fg = MobileUiTheme.TEXT_PRIMARY
			elif corner_mm <= 84:
				pocket_label = "%dmm 紧凑袋口" % corner_mm
				pocket_bg = MobileUiTheme.CYBER_CYAN
			_mobile_footer_badges.add_child(MobileUiTheme.make_badge_pill(pocket_label, pocket_bg, pocket_fg, "table"))

			# 2. Cloth speed / nap badge
			var speed_label := "标准台速"
			var speed_bg := MobileUiTheme.BG_ELEVATED
			var speed_fg := MobileUiTheme.CYBER_CYAN
			if mu_nap > 0.0:
				speed_label = "绒呢顺逆毛"
				speed_bg = MobileUiTheme.STREET_ORANGE
				speed_fg = MobileUiTheme.TEXT_PRIMARY
			elif mu_r <= 0.012:
				speed_label = "极速快呢"
				speed_bg = MobileUiTheme.CYBER_CYAN
				speed_fg = MobileUiTheme.TEXT_DARK
			elif mu_r >= 0.0175:
				speed_label = "稳重慢台"
				speed_bg = MobileUiTheme.BG_ELEVATED
				speed_fg = MobileUiTheme.TEXT_PRIMARY
			_mobile_footer_badges.add_child(MobileUiTheme.make_badge_pill(speed_label, speed_bg, speed_fg, "bolt"))

			# 3. Cue deflection badge
			var cue_label := "标准让点"
			if k_squirt <= 0.035:
				cue_label = "极低让点"
			elif k_squirt <= 0.055:
				cue_label = "细尖低让点"
			elif k_squirt > 0.068:
				cue_label = "重杆高穿透"
			_mobile_footer_badges.add_child(MobileUiTheme.make_badge_pill(
				cue_label, MobileUiTheme.BG_ELEVATED, MobileUiTheme.TEXT_PRIMARY, "cue"
			))

			# 4. Tip hardness badge
			var tip_label := "中硬皮头 · 均衡"
			if _selected_tip_id == "tip_soft":
				tip_label = "软皮头 · 强咬球"
			elif _selected_tip_id == "tip_hard":
				tip_label = "硬皮头 · 高爆发"
			_mobile_footer_badges.add_child(MobileUiTheme.make_badge_pill(
				tip_label, MobileUiTheme.BG_ELEVATED, MobileUiTheme.NEON_LIME, "tip"
			))

		if _reset_btn != null:
			_reset_btn.disabled = (_lock_table and _lock_cue_tip)
		return

	if _footer_stats_lbl != null:
		var nap_part := " · 顺逆毛开启" if mu_nap > 0.0 else ""
		_footer_stats_lbl.text = "袋口 %d/%dmm · 台速 %.3f · 库弹 %.2f · 让点系数 %.3f · 弹性 %.2f · 打点半径 %.2fR%s" % [
			corner_mm,
			side_mm,
			mu_r,
			e_c,
			k_squirt,
			e_tip,
			max_off,
			nap_part,
		]

	if _reset_btn != null:
		var all_locked := _lock_table and _lock_cue_tip
		_reset_btn.disabled = all_locked
		_style_accent_button(_reset_btn, Color(0.14, 0.24, 0.34), all_locked)


func _refresh_lock_banner() -> void:
	if _lock_banner == null or _lock_banner_lbl == null:
		return
	var any_locked := _lock_table or _lock_cue_tip
	_lock_banner.visible = any_locked
	if any_locked:
		var msg := _lock_reason if not _lock_reason.is_empty() else "当前模式已锁定部分器材，仍可自由浏览参数与纹理"
		if _mobile_ui:
			_lock_banner_lbl.text = MobileUiTheme.sanitize_mobile_text(msg)
		else:
			_lock_banner_lbl.text = "◆ " + msg


func _refresh_tabs() -> void:
	if _mobile_ui:
		var tab_accents := [
			MobileUiTheme.NEON_LIME,
			MobileUiTheme.CYBER_CYAN,
			MobileUiTheme.STREET_ORANGE,
		]
		for i in range(_tab_buttons.size()):
			var btn := _tab_buttons[i]
			var active := (i == _active_tab)
			var locked_tab := (i == 0 and _lock_table) or ((i == 1 or i == 2) and _lock_cue_tip)
			var base_label := MOBILE_TAB_LABELS[i]
			var full_txt := (base_label + " · 锁定") if locked_tab else base_label
			var acc: Color = MobileUiTheme.STREET_ORANGE if locked_tab else tab_accents[i % tab_accents.size()]
			MobileUiTheme.style_tab_button(btn, active, acc)
			_update_mobile_tab_button_content(btn, full_txt, acc if active else MobileUiTheme.TEXT_MUTED)
		return

	for i in range(_tab_buttons.size()):
		var btn := _tab_buttons[i]
		var active := (i == _active_tab)
		var locked_tab := (i == 0 and _lock_table) or ((i == 1 or i == 2) and _lock_cue_tip)
		var base_label := TAB_LABELS[i]
		btn.text = (base_label + " · 锁定") if locked_tab else base_label
		_style_tab_button(btn, active, locked_tab)


func _rebuild_cards() -> void:
	if _card_grid == null:
		return
	for ch in _card_grid.get_children():
		_card_grid.remove_child(ch)
		ch.queue_free()

	match _active_tab:
		0:
			for table_data in EquipmentCatalog.get_all_tables():
				_card_grid.add_child(_build_mobile_table_card(table_data) if _mobile_ui else _build_table_card(table_data))
		1:
			for cue_data in EquipmentCatalog.get_all_cues():
				_card_grid.add_child(_build_mobile_cue_card(cue_data) if _mobile_ui else _build_cue_card(cue_data))
		2:
			for tip_data in EquipmentCatalog.get_all_tips():
				_card_grid.add_child(_build_mobile_tip_card(tip_data) if _mobile_ui else _build_tip_card(tip_data))


# ===========================================================================
# MOBILE SCHEME B EQUIPMENT CARDS (Zero Bullet Dots, Clean Non-Overlapping Tags)
# ===========================================================================
func _build_mobile_table_card(data: Dictionary) -> Button:
	var id := str(data.get("id", ""))
	var selected := (id == _selected_table_id)
	var locked := _lock_table
	var vis: Dictionary = data.get("visual", {})
	var spec: Dictionary = data.get("table_spec_overrides", {})
	var phys: Dictionary = data.get("physics_overrides", {})
	var ratings: Dictionary = data.get("ratings", {})
	var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))
	var mu_nap := float(phys.get("mu_nap", 0.0))

	var card := _make_mobile_card_button(selected, locked, 214.0)
	if not locked:
		card.pressed.connect(func() -> void:
			_selected_table_id = id
			_refresh_header_and_footer()
			_rebuild_cards()
		)

	var v := _make_card_inner_vbox(card)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 14)
	v.add_child(top_row)

	# Left: Clean uncropped 2:1 cloth preview with zero floating badge collisions
	var wood_tint: Color = vis.get("wood_tint", Color(0.75, 0.65, 0.55))
	var preview_frame := PanelContainer.new()
	preview_frame.custom_minimum_size = Vector2(228, 122)
	preview_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	preview_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pf_st := MobileUiTheme.make_panel_style(
		wood_tint.darkened(0.65),
		MobileUiTheme.NEON_LIME if (selected and not locked) else (MobileUiTheme.STREET_ORANGE if selected else MobileUiTheme.BORDER_STRONG),
		2,
		0,
		3,
		Vector2.ZERO
	)
	pf_st.set_content_margin_all(3)
	preview_frame.add_theme_stylebox_override("panel", pf_st)
	top_row.add_child(preview_frame)

	var tex_holder := Control.new()
	tex_holder.custom_minimum_size = Vector2(218, 112)
	tex_holder.clip_contents = true
	tex_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_frame.add_child(tex_holder)

	var fb := ColorRect.new()
	fb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fb.color = vis.get("base", Color(0.14, 0.48, 0.22))
	fb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_holder.add_child(fb)

	var tex_rect := TextureRect.new()
	tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex_rect.texture = _load_texture(str(vis.get("cloth_tex", "")))
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_holder.add_child(tex_rect)

	# Right: Title + Status Badge + Clean Inline Tags Row + Segmented Neon Energy Bars
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 5)
	top_row.add_child(info)

	info.add_child(_make_mobile_card_title_row(str(data.get("name", "")), selected, locked))

	# Dedicated clean tag row (pocket mm + nap tag placed safely inside card info area)
	var tags_row := HBoxContainer.new()
	tags_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tags_row.add_theme_constant_override("separation", 6)
	info.add_child(tags_row)

	tags_row.add_child(_make_mobile_chip(
		"%dMM" % corner_mm,
		MobileUiTheme.BG_VOID,
		MobileUiTheme.CYBER_CYAN,
		MobileUiTheme.CYBER_CYAN
	))
	if mu_nap > 0.0:
		tags_row.add_child(_make_mobile_chip(
			"顺逆毛",
			Color("2C180C"),
			MobileUiTheme.STREET_ORANGE,
			MobileUiTheme.STREET_ORANGE
		))
	var sub_lbl := _make_mobile_label(
		str(data.get("subtitle", "")),
		11,
		MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_body_font()
	)
	sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tags_row.add_child(sub_lbl)

	# Neon segmented stat bars (completely replaces bullet dots)
	var ratings_box := VBoxContainer.new()
	ratings_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ratings_box.add_theme_constant_override("separation", 4)
	info.add_child(ratings_box)

	ratings_box.add_child(_make_mobile_stat_bar("台速", int(ratings.get("speed", 3)), MobileUiTheme.CYBER_CYAN))
	ratings_box.add_child(_make_mobile_stat_bar("袋口严苛", int(ratings.get("pocket_tightness", 3)), MobileUiTheme.STREET_ORANGE))
	ratings_box.add_child(_make_mobile_stat_bar("库边弹性", int(ratings.get("cushion_bounce", 3)), MobileUiTheme.NEON_LIME))
	var nap_rating := int(ratings.get("nap_effect", 0))
	if nap_rating > 0:
		ratings_box.add_child(_make_mobile_stat_bar("顺逆毛", nap_rating, MobileUiTheme.HOT_MAGENTA))

	var feel_lbl := _make_mobile_label(
		str(data.get("feel_summary", "")),
		12,
		MobileUiTheme.TEXT_SECONDARY,
		MobileUiTheme.get_body_font()
	)
	feel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feel_lbl.max_lines_visible = 2
	v.add_child(feel_lbl)

	return card


func _build_mobile_cue_card(data: Dictionary) -> Button:
	var id := str(data.get("id", ""))
	var selected := (id == _selected_cue_id)
	var locked := _lock_cue_tip
	var vis: Dictionary = data.get("visual", {})
	var phys: Dictionary = data.get("physics_overrides", {})
	var ratings: Dictionary = data.get("ratings", {})

	var card := _make_mobile_card_button(selected, locked, 214.0)
	if not locked:
		card.pressed.connect(func() -> void:
			_selected_cue_id = id
			_refresh_header_and_footer()
			_rebuild_cards()
		)

	var v := _make_card_inner_vbox(card)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 14)
	v.add_child(top_row)

	# Left: Dual uncropped shaft + joint + butt swatches
	var swatch_frame := PanelContainer.new()
	swatch_frame.custom_minimum_size = Vector2(228, 122)
	swatch_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sf_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID,
		MobileUiTheme.NEON_LIME if (selected and not locked) else MobileUiTheme.BORDER_STRONG,
		2,
		0,
		3,
		Vector2.ZERO
	)
	sf_st.set_content_margin_all(3)
	swatch_frame.add_theme_stylebox_override("panel", sf_st)
	top_row.add_child(swatch_frame)

	var duo_row := HBoxContainer.new()
	duo_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duo_row.add_theme_constant_override("separation", 0)
	swatch_frame.add_child(duo_row)

	duo_row.add_child(_make_labeled_texture_swatch(
		str(vis.get("shaft_tex", "")),
		vis.get("shaft_tint", Color.WHITE),
		"前节",
		Vector2(105, 112)
	))
	var joint_bar := ColorRect.new()
	joint_bar.custom_minimum_size = Vector2(8, 112)
	joint_bar.color = vis.get("joint_color", Color(0.84, 0.72, 0.40))
	joint_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duo_row.add_child(joint_bar)
	duo_row.add_child(_make_labeled_texture_swatch(
		str(vis.get("butt_tex", "")),
		vis.get("butt_tint", Color.WHITE),
		"后把",
		Vector2(105, 112)
	))

	# Right: Title + Status + Clean Chips + Segmented Neon Energy Bars
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 5)
	top_row.add_child(info)

	info.add_child(_make_mobile_card_title_row(_short_cue_name(str(data.get("name", ""))), selected, locked))

	var tip_mm := float(phys.get("cue_tip_radius", 0.0063)) * 2000.0
	var k_sq := float(phys.get("k_squirt", 0.065))
	var w_lbl := str(CUE_WEIGHT_LABELS.get(id, "%.2fkg" % float(phys.get("cue_mass", 0.54))))
	var sq_tag := "标准让点"
	if k_sq <= 0.035:
		sq_tag = "极低让点"
	elif k_sq <= 0.055:
		sq_tag = "细尖低让点"
	elif k_sq > 0.068:
		sq_tag = "重杆高穿透"

	var tags_row := HBoxContainer.new()
	tags_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tags_row.add_theme_constant_override("separation", 6)
	info.add_child(tags_row)

	tags_row.add_child(_make_mobile_chip(w_lbl, MobileUiTheme.BG_VOID, MobileUiTheme.NEON_LIME, MobileUiTheme.NEON_LIME))
	tags_row.add_child(_make_mobile_chip("%.1fmm" % tip_mm, MobileUiTheme.BG_VOID, MobileUiTheme.CYBER_CYAN, MobileUiTheme.CYBER_CYAN))
	tags_row.add_child(_make_mobile_chip(sq_tag, MobileUiTheme.BG_VOID, MobileUiTheme.BORDER_STRONG, MobileUiTheme.TEXT_SECONDARY))

	var ratings_box := VBoxContainer.new()
	ratings_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ratings_box.add_theme_constant_override("separation", 4)
	info.add_child(ratings_box)

	ratings_box.add_child(_make_mobile_stat_bar("低偏移", int(ratings.get("low_deflection", 3)), MobileUiTheme.CYBER_CYAN))
	ratings_box.add_child(_make_mobile_stat_bar("传力爆发", int(ratings.get("power_transfer", 3)), MobileUiTheme.STREET_ORANGE))
	ratings_box.add_child(_make_mobile_stat_bar("控球细腻", int(ratings.get("finesse", 3)), MobileUiTheme.NEON_LIME))

	var feel_lbl := _make_mobile_label(
		str(data.get("feel_summary", "")),
		12,
		MobileUiTheme.TEXT_SECONDARY,
		MobileUiTheme.get_body_font()
	)
	feel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feel_lbl.max_lines_visible = 2
	v.add_child(feel_lbl)

	return card


func _build_mobile_tip_card(data: Dictionary) -> Button:
	var id := str(data.get("id", ""))
	var selected := (id == _selected_tip_id)
	var locked := _lock_cue_tip
	var vis: Dictionary = data.get("visual", {})
	var ratings: Dictionary = data.get("ratings", {})
	var tip_col: Color = vis.get("color", Color(0.20, 0.42, 0.64))

	var card := _make_mobile_card_button(selected, locked, 214.0)
	if not locked:
		card.pressed.connect(func() -> void:
			_selected_tip_id = id
			_refresh_header_and_footer()
			_rebuild_cards()
		)

	var v := _make_card_inner_vbox(card)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 14)
	v.add_child(top_row)

	# Left: Clean domed layered leather tip + ferrule visual stage (zero floating badge overlap)
	var tip_stage := PanelContainer.new()
	tip_stage.custom_minimum_size = Vector2(228, 122)
	tip_stage.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tip_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ts_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID,
		MobileUiTheme.NEON_LIME if (selected and not locked) else tip_col.lightened(0.32),
		2,
		0,
		3,
		Vector2.ZERO
	)
	ts_st.set_content_margin_all(2)
	tip_stage.add_theme_stylebox_override("panel", ts_st)
	top_row.add_child(tip_stage)

	var stage_ctrl := Control.new()
	stage_ctrl.custom_minimum_size = Vector2(220, 114)
	stage_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_stage.add_child(stage_ctrl)

	var halo := Panel.new()
	halo.position = Vector2(66, 13)
	halo.size = Vector2(88, 88)
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h_st := StyleBoxFlat.new()
	h_st.bg_color = Color(tip_col.r, tip_col.g, tip_col.b, 0.22)
	h_st.border_color = Color(tip_col.lightened(0.42).r, tip_col.lightened(0.42).g, tip_col.lightened(0.42).b, 0.55)
	h_st.set_border_width_all(1)
	h_st.set_corner_radius_all(44)
	halo.add_theme_stylebox_override("panel", h_st)
	stage_ctrl.add_child(halo)

	var tip_column := VBoxContainer.new()
	tip_column.position = Vector2(80, 26)
	tip_column.size = Vector2(60, 66)
	tip_column.alignment = BoxContainer.ALIGNMENT_CENTER
	tip_column.add_theme_constant_override("separation", 0)
	tip_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_ctrl.add_child(tip_column)

	var tip_dome := Panel.new()
	tip_dome.custom_minimum_size = Vector2(60, 32)
	tip_dome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var td_st := StyleBoxFlat.new()
	td_st.bg_color = tip_col.lightened(0.10)
	td_st.border_color = tip_col.lightened(0.44)
	td_st.set_border_width_all(1)
	td_st.corner_radius_top_left = 28
	td_st.corner_radius_top_right = 28
	td_st.corner_radius_bottom_left = 2
	td_st.corner_radius_bottom_right = 2
	tip_dome.add_theme_stylebox_override("panel", td_st)
	tip_column.add_child(tip_dome)

	var glint := Panel.new()
	glint.position = Vector2(15, 7)
	glint.size = Vector2(18, 6)
	glint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g_st := StyleBoxFlat.new()
	g_st.bg_color = Color(1.0, 1.0, 1.0, 0.30)
	g_st.set_corner_radius_all(3)
	glint.add_theme_stylebox_override("panel", g_st)
	tip_dome.add_child(glint)

	var leather_base := Panel.new()
	leather_base.custom_minimum_size = Vector2(60, 9)
	leather_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lb_st := StyleBoxFlat.new()
	lb_st.bg_color = tip_col.darkened(0.28)
	leather_base.add_theme_stylebox_override("panel", lb_st)
	tip_column.add_child(leather_base)

	var ferrule := Panel.new()
	ferrule.custom_minimum_size = Vector2(60, 22)
	ferrule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fe_st := StyleBoxFlat.new()
	fe_st.bg_color = Color(0.92, 0.90, 0.84)
	fe_st.corner_radius_bottom_left = 3
	fe_st.corner_radius_bottom_right = 3
	ferrule.add_theme_stylebox_override("panel", fe_st)
	tip_column.add_child(ferrule)

	# Right: Title + Status + Clean Trait Tags + Segmented Neon Energy Bars
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 5)
	top_row.add_child(info)

	info.add_child(_make_mobile_card_title_row(str(data.get("name", "")), selected, locked))

	var trait_tag := "均衡控球"
	var trait_col := MobileUiTheme.NEON_LIME
	if id == "tip_soft":
		trait_tag = "大范围加塞"
		trait_col = MobileUiTheme.CYBER_CYAN
	elif id == "tip_hard":
		trait_tag = "硬弹直传"
		trait_col = MobileUiTheme.STREET_ORANGE

	var tags_row := HBoxContainer.new()
	tags_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tags_row.add_theme_constant_override("separation", 6)
	info.add_child(tags_row)
	tags_row.add_child(_make_mobile_chip(trait_tag, MobileUiTheme.BG_VOID, trait_col, trait_col))
	var sub_lbl := _make_mobile_label(
		str(data.get("subtitle", "")),
		11,
		MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_body_font()
	)
	sub_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tags_row.add_child(sub_lbl)

	var ratings_box := VBoxContainer.new()
	ratings_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ratings_box.add_theme_constant_override("separation", 4)
	info.add_child(ratings_box)

	ratings_box.add_child(_make_mobile_stat_bar("咬球加塞", int(ratings.get("spin_bite", 3)), MobileUiTheme.CYBER_CYAN))
	ratings_box.add_child(_make_mobile_stat_bar("传力爆发", int(ratings.get("power_transfer", 3)), MobileUiTheme.STREET_ORANGE))
	ratings_box.add_child(_make_mobile_stat_bar("容错范围", int(ratings.get("control_margin", 3)), MobileUiTheme.NEON_LIME))

	var feel_lbl := _make_mobile_label(
		str(data.get("feel_summary", "")),
		12,
		MobileUiTheme.TEXT_SECONDARY,
		MobileUiTheme.get_body_font()
	)
	feel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feel_lbl.max_lines_visible = 2
	v.add_child(feel_lbl)

	return card


func _make_mobile_card_button(selected: bool, locked: bool, min_h: float) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, min_h)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.disabled = false

	var bg := MobileUiTheme.BG_CARD
	var bd := MobileUiTheme.BORDER_STRONG
	var bw := 1
	var top_w := 0
	var sh := Vector2(2, 2)
	if selected:
		bg = MobileUiTheme.BG_ELEVATED if not locked else Color("1F1A14")
		bd = MobileUiTheme.NEON_LIME if not locked else MobileUiTheme.STREET_ORANGE
		bw = 2
		top_w = 4
		sh = Vector2(4, 4)
	elif locked:
		bg = Color("11141B")
		bd = MobileUiTheme.BORDER_SUBTLE
		sh = Vector2.ZERO

	var normal := MobileUiTheme.make_panel_style(bg, bd, bw, top_w, 4, sh)
	normal.set_content_margin_all(0)
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	if not locked:
		hover.bg_color = normal.bg_color.lightened(0.06)
		hover.border_color = MobileUiTheme.NEON_LIME if selected else MobileUiTheme.CYBER_CYAN
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	return btn


func _make_mobile_card_title_row(title_text: String, selected: bool, locked: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	var title_lbl := _make_mobile_label(
		title_text,
		16,
		MobileUiTheme.NEON_LIME if (selected and not locked) else (MobileUiTheme.TEXT_PRIMARY if (selected or not locked) else MobileUiTheme.TEXT_MUTED),
		MobileUiTheme.get_display_italic_font()
	)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(title_lbl)

	if selected and locked:
		row.add_child(_make_compact_status_badge("使用中", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY, "lock"))
	elif selected:
		row.add_child(_make_compact_status_badge("当前装备", MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK, "check"))
	elif locked:
		row.add_child(_make_compact_status_badge("已锁定", MobileUiTheme.BG_VOID, MobileUiTheme.TEXT_MUTED, "lock"))
	else:
		row.add_child(_make_mobile_label("点击选用", 11, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_bold_font()))
	return row


func _make_mobile_stat_bar(label_text: String, score: int, fill_color: Color) -> HBoxContainer:
	var bar := MobileUiTheme.make_stat_bar(label_text, score, 5, fill_color)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if bar.get_child_count() > 0 and bar.get_child(0) is Label:
		(bar.get_child(0) as Label).custom_minimum_size = Vector2(58, 0)
	return bar


func _make_compact_status_badge(text: String, bg: Color, fg: Color, icon_name: String) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var bd := bg.lightened(0.24) if bg.get_luminance() < 0.45 else MobileUiTheme.TEXT_DARK
	var sb := MobileUiTheme.make_skew_tag_style(bg, bd)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	sb.shadow_offset = Vector2(2, 2)
	pc.add_theme_stylebox_override("panel", sb)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 4)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(hb)

	if not icon_name.is_empty():
		hb.add_child(MobileUiTheme.make_icon_rect(icon_name, 12, fg))
	hb.add_child(_make_mobile_label(text, 11, fg, MobileUiTheme.get_bold_font()))
	return pc


# ===========================================================================
# DESKTOP EQUIPMENT CARDS (Preserved intact)
# ===========================================================================
func _build_table_card(data: Dictionary) -> Button:
	var id := str(data.get("id", ""))
	var selected := (id == _selected_table_id)
	var locked := _lock_table
	var vis: Dictionary = data.get("visual", {})
	var spec: Dictionary = data.get("table_spec_overrides", {})
	var phys: Dictionary = data.get("physics_overrides", {})
	var ratings: Dictionary = data.get("ratings", {})

	var card := _make_card_button(selected, locked, 178.0)
	if not locked:
		card.pressed.connect(func() -> void:
			_selected_table_id = id
			_refresh_header_and_footer()
			_rebuild_cards()
		)

	var v := _make_card_inner_vbox(card)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 12)
	v.add_child(top_row)

	var wood_tint: Color = vis.get("wood_tint", Color(0.75, 0.65, 0.55))
	var metal_col: Color = vis.get("metal_color", Color(0.82, 0.80, 0.72))
	var preview_frame := PanelContainer.new()
	preview_frame.custom_minimum_size = Vector2(216, 108)
	preview_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	preview_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pf_st := StyleBoxFlat.new()
	pf_st.bg_color = wood_tint.darkened(0.62)
	pf_st.border_color = metal_col.lerp(wood_tint, 0.45)
	pf_st.set_border_width_all(3)
	pf_st.set_corner_radius_all(8)
	pf_st.set_content_margin_all(2)
	preview_frame.add_theme_stylebox_override("panel", pf_st)
	top_row.add_child(preview_frame)

	var tex_holder := Control.new()
	tex_holder.custom_minimum_size = Vector2(206, 98)
	tex_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview_frame.add_child(tex_holder)

	var fallback_bg := ColorRect.new()
	fallback_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fallback_bg.color = vis.get("base", Color(0.14, 0.48, 0.22))
	fallback_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_holder.add_child(fallback_bg)

	var tex_rect := TextureRect.new()
	tex_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tex_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex_rect.texture = _load_texture(str(vis.get("cloth_tex", "")))
	tex_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_holder.add_child(tex_rect)

	var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))
	var pocket_badge := _make_mini_badge("%dmm" % corner_mm, Color(0.03, 0.05, 0.08, 0.84), Color(0.95, 0.98, 1.0))
	pocket_badge.anchor_left = 0.0
	pocket_badge.anchor_top = 1.0
	pocket_badge.anchor_right = 0.0
	pocket_badge.anchor_bottom = 1.0
	pocket_badge.offset_left = 4
	pocket_badge.offset_top = -22
	pocket_badge.offset_right = 52
	pocket_badge.offset_bottom = -4
	tex_holder.add_child(pocket_badge)

	if float(phys.get("mu_nap", 0.0)) > 0.0:
		var nap_badge := _make_mini_badge("顺逆毛", Color(0.32, 0.20, 0.05, 0.90), GOLD_ACCENT)
		nap_badge.anchor_left = 1.0
		nap_badge.anchor_top = 0.0
		nap_badge.anchor_right = 1.0
		nap_badge.anchor_bottom = 0.0
		nap_badge.offset_left = -56
		nap_badge.offset_top = 4
		nap_badge.offset_right = -4
		nap_badge.offset_bottom = 22
		tex_holder.add_child(nap_badge)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 4)
	top_row.add_child(info)

	info.add_child(_make_card_title_row(str(data.get("name", "")), selected, locked))
	var sub_lbl := _make_label(str(data.get("subtitle", "")), 12, Color(0.72, 0.86, 0.96))
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(sub_lbl)

	var ratings_box := VBoxContainer.new()
	ratings_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ratings_box.add_theme_constant_override("separation", 3)
	info.add_child(ratings_box)

	ratings_box.add_child(_make_rating_row("台速", int(ratings.get("speed", 3)), CYAN_ACCENT))
	ratings_box.add_child(_make_rating_row("袋口严苛", int(ratings.get("pocket_tightness", 3)), GOLD_ACCENT))
	ratings_box.add_child(_make_rating_row("库边弹性", int(ratings.get("cushion_bounce", 3)), OK_ACCENT))
	var nap_rating := int(ratings.get("nap_effect", 0))
	if nap_rating > 0:
		ratings_box.add_child(_make_rating_row("顺逆毛", nap_rating, AMBER_WARN))

	var feel_lbl := _make_label(str(data.get("feel_summary", "")), 12, Color(0.84, 0.90, 0.95))
	feel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feel_lbl.max_lines_visible = 2
	v.add_child(feel_lbl)

	return card


func _build_cue_card(data: Dictionary) -> Button:
	var id := str(data.get("id", ""))
	var selected := (id == _selected_cue_id)
	var locked := _lock_cue_tip
	var vis: Dictionary = data.get("visual", {})
	var phys: Dictionary = data.get("physics_overrides", {})
	var ratings: Dictionary = data.get("ratings", {})

	var card := _make_card_button(selected, locked, 178.0)
	if not locked:
		card.pressed.connect(func() -> void:
			_selected_cue_id = id
			_refresh_header_and_footer()
			_rebuild_cards()
		)

	var v := _make_card_inner_vbox(card)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 12)
	v.add_child(top_row)

	var swatch_frame := PanelContainer.new()
	swatch_frame.custom_minimum_size = Vector2(216, 108)
	swatch_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	swatch_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sf_st := StyleBoxFlat.new()
	sf_st.bg_color = Color(0.032, 0.048, 0.072, 0.96)
	sf_st.border_color = (vis.get("joint_color", Color(0.82, 0.72, 0.42)) as Color).lerp(Color(0.36, 0.48, 0.60), 0.35)
	sf_st.set_border_width_all(2)
	sf_st.set_corner_radius_all(8)
	sf_st.set_content_margin_all(4)
	swatch_frame.add_theme_stylebox_override("panel", sf_st)
	top_row.add_child(swatch_frame)

	var duo_row := HBoxContainer.new()
	duo_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duo_row.add_theme_constant_override("separation", 0)
	swatch_frame.add_child(duo_row)

	duo_row.add_child(_make_labeled_texture_swatch(
		str(vis.get("shaft_tex", "")),
		vis.get("shaft_tint", Color.WHITE),
		"前节",
		Vector2(98, 98)
	))

	var joint_bar := ColorRect.new()
	joint_bar.custom_minimum_size = Vector2(8, 98)
	joint_bar.color = vis.get("joint_color", Color(0.84, 0.72, 0.40))
	joint_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duo_row.add_child(joint_bar)

	duo_row.add_child(_make_labeled_texture_swatch(
		str(vis.get("butt_tex", "")),
		vis.get("butt_tint", Color.WHITE),
		"后把",
		Vector2(98, 98)
	))

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 4)
	top_row.add_child(info)

	info.add_child(_make_card_title_row(str(data.get("name", "")), selected, locked))
	var tip_mm := float(phys.get("cue_tip_radius", 0.0063)) * 2000.0
	var k_sq := float(phys.get("k_squirt", 0.065))
	var w_lbl := str(CUE_WEIGHT_LABELS.get(id, "%.2fkg" % float(phys.get("cue_mass", 0.54))))
	var sub_lbl := _make_label(str(data.get("subtitle", "")), 12, Color(0.72, 0.86, 0.96))
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(sub_lbl)
	var metrics_lbl := _make_label(
		"头径 %.1fmm · 让点 %.3f · %s" % [tip_mm, k_sq, w_lbl],
		11,
		GOLD_ACCENT.lightened(0.18)
	)
	metrics_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(metrics_lbl)

	var ratings_box := VBoxContainer.new()
	ratings_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ratings_box.add_theme_constant_override("separation", 3)
	info.add_child(ratings_box)

	ratings_box.add_child(_make_rating_row("低偏移", int(ratings.get("low_deflection", 3)), CYAN_ACCENT))
	ratings_box.add_child(_make_rating_row("传力爆发", int(ratings.get("power_transfer", 3)), GOLD_ACCENT))
	ratings_box.add_child(_make_rating_row("控球细腻", int(ratings.get("finesse", 3)), OK_ACCENT))

	var feel_lbl := _make_label(str(data.get("feel_summary", "")), 12, Color(0.84, 0.90, 0.95))
	feel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feel_lbl.max_lines_visible = 2
	v.add_child(feel_lbl)

	return card


func _build_tip_card(data: Dictionary) -> Button:
	var id := str(data.get("id", ""))
	var selected := (id == _selected_tip_id)
	var locked := _lock_cue_tip
	var vis: Dictionary = data.get("visual", {})
	var phys: Dictionary = data.get("physics_overrides", {})
	var ratings: Dictionary = data.get("ratings", {})
	var tip_col: Color = vis.get("color", Color(0.20, 0.42, 0.64))

	var card := _make_card_button(selected, locked, 178.0)
	if not locked:
		card.pressed.connect(func() -> void:
			_selected_tip_id = id
			_refresh_header_and_footer()
			_rebuild_cards()
		)

	var v := _make_card_inner_vbox(card)

	var top_row := HBoxContainer.new()
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 12)
	v.add_child(top_row)

	var tip_stage := PanelContainer.new()
	tip_stage.custom_minimum_size = Vector2(216, 108)
	tip_stage.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tip_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ts_st := StyleBoxFlat.new()
	ts_st.bg_color = Color(0.036, 0.056, 0.086, 0.96)
	ts_st.border_color = tip_col.lightened(0.32)
	ts_st.set_border_width_all(2)
	ts_st.set_corner_radius_all(8)
	tip_stage.add_theme_stylebox_override("panel", ts_st)
	top_row.add_child(tip_stage)

	var stage_ctrl := Control.new()
	stage_ctrl.custom_minimum_size = Vector2(212, 104)
	stage_ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_stage.add_child(stage_ctrl)

	var halo := Panel.new()
	halo.position = Vector2(64, 10)
	halo.size = Vector2(84, 84)
	halo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var h_st := StyleBoxFlat.new()
	h_st.bg_color = Color(tip_col.r, tip_col.g, tip_col.b, 0.18)
	h_st.border_color = Color(tip_col.lightened(0.38).r, tip_col.lightened(0.38).g, tip_col.lightened(0.38).b, 0.42)
	h_st.set_border_width_all(1)
	h_st.set_corner_radius_all(42)
	halo.add_theme_stylebox_override("panel", h_st)
	stage_ctrl.add_child(halo)

	var tip_column := VBoxContainer.new()
	tip_column.position = Vector2(78, 22)
	tip_column.size = Vector2(56, 62)
	tip_column.alignment = BoxContainer.ALIGNMENT_CENTER
	tip_column.add_theme_constant_override("separation", 0)
	tip_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage_ctrl.add_child(tip_column)

	var tip_dome := Panel.new()
	tip_dome.custom_minimum_size = Vector2(56, 30)
	tip_dome.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var td_st := StyleBoxFlat.new()
	td_st.bg_color = tip_col.lightened(0.08)
	td_st.border_color = tip_col.lightened(0.42)
	td_st.set_border_width_all(1)
	td_st.corner_radius_top_left = 26
	td_st.corner_radius_top_right = 26
	td_st.corner_radius_bottom_left = 2
	td_st.corner_radius_bottom_right = 2
	tip_dome.add_theme_stylebox_override("panel", td_st)
	tip_column.add_child(tip_dome)

	var glint := Panel.new()
	glint.position = Vector2(14, 7)
	glint.size = Vector2(16, 6)
	glint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var g_st := StyleBoxFlat.new()
	g_st.bg_color = Color(1.0, 1.0, 1.0, 0.28)
	g_st.set_corner_radius_all(3)
	glint.add_theme_stylebox_override("panel", g_st)
	tip_dome.add_child(glint)

	var leather_base := Panel.new()
	leather_base.custom_minimum_size = Vector2(56, 8)
	leather_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lb_st := StyleBoxFlat.new()
	lb_st.bg_color = tip_col.darkened(0.28)
	leather_base.add_theme_stylebox_override("panel", lb_st)
	tip_column.add_child(leather_base)

	var ferrule := Panel.new()
	ferrule.custom_minimum_size = Vector2(56, 20)
	ferrule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fe_st := StyleBoxFlat.new()
	fe_st.bg_color = Color(0.92, 0.90, 0.84)
	fe_st.corner_radius_bottom_left = 3
	fe_st.corner_radius_bottom_right = 3
	ferrule.add_theme_stylebox_override("panel", fe_st)
	tip_column.add_child(ferrule)

	var max_off := float(phys.get("max_tip_offset", 0.80))
	var e_tip := float(phys.get("e_tip", 0.72))
	var off_badge := _make_mini_badge("打点 %.2fR" % max_off, Color(0.03, 0.05, 0.08, 0.86), Color(0.94, 0.97, 1.0))
	off_badge.anchor_left = 0.0
	off_badge.anchor_top = 1.0
	off_badge.anchor_right = 0.0
	off_badge.anchor_bottom = 1.0
	off_badge.offset_left = 6
	off_badge.offset_top = -22
	off_badge.offset_right = 80
	off_badge.offset_bottom = -4
	stage_ctrl.add_child(off_badge)

	var e_badge := _make_mini_badge("弹性 %.2f" % e_tip, Color(0.03, 0.05, 0.08, 0.86), GOLD_ACCENT)
	e_badge.anchor_left = 1.0
	e_badge.anchor_top = 1.0
	e_badge.anchor_right = 1.0
	e_badge.anchor_bottom = 1.0
	e_badge.offset_left = -68
	e_badge.offset_top = -22
	e_badge.offset_right = -6
	e_badge.offset_bottom = -4
	stage_ctrl.add_child(e_badge)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info.add_theme_constant_override("separation", 4)
	top_row.add_child(info)

	info.add_child(_make_card_title_row(str(data.get("name", "")), selected, locked))
	var sub_lbl := _make_label(str(data.get("subtitle", "")), 12, Color(0.72, 0.86, 0.96))
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(sub_lbl)

	var ratings_box := VBoxContainer.new()
	ratings_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ratings_box.add_theme_constant_override("separation", 3)
	info.add_child(ratings_box)

	ratings_box.add_child(_make_rating_row("咬球加塞", int(ratings.get("spin_bite", 3)), CYAN_ACCENT))
	ratings_box.add_child(_make_rating_row("传力爆发", int(ratings.get("power_transfer", 3)), GOLD_ACCENT))
	ratings_box.add_child(_make_rating_row("容错范围", int(ratings.get("control_margin", 3)), OK_ACCENT))

	var feel_lbl := _make_label(str(data.get("feel_summary", "")), 12, Color(0.84, 0.90, 0.95))
	feel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feel_lbl.max_lines_visible = 2
	v.add_child(feel_lbl)

	return card


func _make_card_button(selected: bool, locked: bool, min_h: float) -> Button:
	var btn := Button.new()
	btn.custom_minimum_size = Vector2(0, min_h)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.disabled = false

	var normal := StyleBoxFlat.new()
	if selected:
		normal.bg_color = Color(0.075, 0.132, 0.168, 0.96) if not locked else Color(0.112, 0.110, 0.072, 0.95)
		normal.border_color = GOLD_ACCENT.lerp(CYAN_ACCENT, 0.35) if not locked else AMBER_WARN
		normal.set_border_width_all(2)
	else:
		normal.bg_color = Color(0.048, 0.074, 0.108, 0.90) if not locked else Color(0.042, 0.058, 0.080, 0.72)
		normal.border_color = Color(0.24, 0.38, 0.50, 0.46) if not locked else Color(0.28, 0.34, 0.40, 0.36)
		normal.set_border_width_all(1)
	normal.set_corner_radius_all(11)
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	if not locked:
		hover.bg_color = normal.bg_color.lightened(0.07)
		hover.border_color = GOLD_ACCENT if selected else CYAN_ACCENT.lerp(Color.WHITE, 0.12)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	return btn


func _make_card_inner_vbox(card: Button) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 12
	v.offset_top = 12 if _mobile_ui else 10
	v.offset_right = -12
	v.offset_bottom = -10
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)
	return v


func _make_card_title_row(title_text: String, selected: bool, locked: bool) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)

	var title_lbl := _make_label(
		title_text,
		16,
		Color(0.99, 0.99, 1.0) if (selected or not locked) else Color(0.68, 0.74, 0.80)
	)
	title_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(title_lbl)

	if selected and locked:
		row.add_child(_make_status_pill("✓ 使用中 · 锁定", Color(0.28, 0.20, 0.06, 0.95), AMBER_WARN))
	elif selected:
		row.add_child(_make_status_pill("✓ 当前使用", Color(0.08, 0.30, 0.24, 0.95), OK_ACCENT))
	elif locked:
		row.add_child(_make_status_pill("◆ 已锁定", Color(0.18, 0.16, 0.12, 0.88), Color(0.82, 0.70, 0.46)))
	else:
		row.add_child(_make_label("点击选用", 11, Color(0.50, 0.64, 0.76)))
	return row


func _make_status_pill(text: String, bg_col: Color, fg_col: Color) -> PanelContainer:
	var pill := _make_panel(bg_col, Color(fg_col.r, fg_col.g, fg_col.b, 0.72), 10, 8, 2)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var lbl := _make_label(text, 11, fg_col)
	pill.add_child(lbl)
	return pill


func _make_mini_badge(text: String, bg_col: Color, fg_col: Color) -> PanelContainer:
	var pill := _make_panel(bg_col, Color(fg_col.r, fg_col.g, fg_col.b, 0.45), 5, 5, 1)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := _make_label(text, 10, fg_col)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pill.add_child(lbl)
	return pill


func _make_rating_row(label_text: String, score: int, accent_col: Color) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)

	var name_lbl := _make_label(label_text, 12, Color(0.76, 0.84, 0.92))
	name_lbl.custom_minimum_size = Vector2(56, 0)
	row.add_child(name_lbl)

	var dots := HBoxContainer.new()
	dots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dots.add_theme_constant_override("separation", 3)
	row.add_child(dots)

	var clamped := clampi(score, 0, 5)
	for i in range(5):
		var d := _make_label("●", 12, accent_col if i < clamped else MUTED_DOT)
		dots.add_child(d)
	return row


func _make_labeled_texture_swatch(tex_path: String, tint: Color, caption: String, sz: Vector2) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = sz
	holder.clip_contents = true
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.08, 0.10, 0.14)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(bg)

	var tr := TextureRect.new()
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture = _load_texture(tex_path)
	tr.modulate = tint
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(tr)

	if _mobile_ui:
		var cap_bar := ColorRect.new()
		cap_bar.anchor_left = 0.0
		cap_bar.anchor_right = 1.0
		cap_bar.anchor_top = 1.0
		cap_bar.anchor_bottom = 1.0
		cap_bar.offset_top = -20
		cap_bar.offset_bottom = 0
		cap_bar.color = Color(0.04, 0.045, 0.065, 0.82)
		cap_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		holder.add_child(cap_bar)
		var cap_l := _make_mobile_label(caption, 10, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_bold_font())
		cap_l.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		cap_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap_l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cap_bar.add_child(cap_l)
		return holder

	var cap_pill := _make_mini_badge(caption, Color(0.025, 0.04, 0.065, 0.82), Color(0.90, 0.95, 1.0))
	cap_pill.anchor_left = 0.0
	cap_pill.anchor_top = 1.0
	cap_pill.anchor_right = 0.0
	cap_pill.anchor_bottom = 1.0
	cap_pill.offset_left = 3
	cap_pill.offset_top = -18
	cap_pill.offset_right = 37
	cap_pill.offset_bottom = -3
	holder.add_child(cap_pill)
	return holder


func _on_reset_standard_pressed() -> void:
	if not _lock_table:
		_selected_table_id = EquipmentCatalog.DEFAULT_TABLE_ID
	if not _lock_cue_tip:
		_selected_cue_id = EquipmentCatalog.DEFAULT_CUE_ID
		_selected_tip_id = EquipmentCatalog.DEFAULT_TIP_ID
	_refresh_header_and_footer()
	_rebuild_cards()


func _on_apply_pressed() -> void:
	equipment_applied.emit(_selected_table_id, _selected_cue_id, _selected_tip_id)
	close_modal()


func _load_texture(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex != null:
		_tex_cache[path] = tex
	return tex


func _short_cue_name(full_name: String) -> String:
	var paren := full_name.find(" (")
	return full_name.substr(0, paren) if paren > 0 else full_name


func _short_tip_name(full_name: String) -> String:
	var paren := full_name.find(" (")
	return full_name.substr(0, paren) if paren > 0 else full_name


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
		var mw := clampf(vp_sz.x - 32.0, 520.0, 1560.0)
		var mh := clampf(vp_sz.y - 24.0, 360.0, 696.0)
		_modal.custom_minimum_size = Vector2(mw, mh)
		if _card_grid != null:
			_card_grid.columns = 2 if mw >= 860.0 else 1
		if _root_vbox != null:
			_root_vbox.add_theme_constant_override("separation", 8 if vp_sz.y < 680.0 else 10)
		return
	var mw := clampf(vp_sz.x - 56.0, 480.0, 1180.0)
	var mh := clampf(vp_sz.y - 36.0, 360.0, 680.0)
	_modal.custom_minimum_size = Vector2(mw, mh)
	if _card_grid != null:
		_card_grid.columns = 2 if mw >= 860.0 else 1
	if _root_vbox != null:
		_root_vbox.add_theme_constant_override("separation", 8 if vp_sz.y < 760.0 else 10)


# ===========================================================================
# MOBILE SCHEME B HELPERS
# ===========================================================================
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


func _make_mobile_chip(text: String, bg: Color, border_col: Color, fg: Color) -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var sb := MobileUiTheme.make_panel_style(bg, border_col, 1, 0, 2, Vector2.ZERO)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	pc.add_theme_stylebox_override("panel", sb)
	pc.add_child(_make_mobile_label(
		MobileUiTheme.sanitize_mobile_text(text),
		10,
		fg,
		MobileUiTheme.get_bold_font()
	))
	return pc


func _make_mobile_centered_tab_button(icon_name: String, label_text: String, font_size: int, icon_px: int) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	var hb := HBoxContainer.new()
	hb.name = "CenteredRow"
	hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 8)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hb)
	var ic := MobileUiTheme.make_icon_rect(icon_name, icon_px, MobileUiTheme.TEXT_MUTED)
	ic.name = "BtnIcon"
	hb.add_child(ic)
	var lbl := _make_mobile_label(label_text, font_size, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_bold_font())
	lbl.name = "BtnLabel"
	hb.add_child(lbl)
	return btn


func _update_mobile_tab_button_content(btn: Button, text: String, col: Color) -> void:
	var row := btn.get_node_or_null("CenteredRow")
	if row == null:
		btn.text = text
		return
	var ic := row.get_node_or_null("BtnIcon") as TextureRect
	if ic != null:
		ic.modulate = col
	var lbl := row.get_node_or_null("BtnLabel") as Label
	if lbl != null:
		lbl.text = text
		lbl.add_theme_color_override("font_color", col)


# ===========================================================================
# DESKTOP HELPERS (Preserved intact)
# ===========================================================================
func _make_panel(bg_col: Color, border_col: Color, radius: int, pad_h: int, pad_v: int) -> PanelContainer:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = bg_col
	st.border_color = border_col
	st.set_border_width_all(1)
	st.set_corner_radius_all(radius)
	st.content_margin_left = pad_h
	st.content_margin_right = pad_h
	st.content_margin_top = pad_v
	st.content_margin_bottom = pad_v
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


func _make_accent_button(text: String, base_col: Color, is_disabled: bool, font_size: int) -> Button:
	var btn := _make_base_button(text, font_size)
	_style_accent_button(btn, base_col, is_disabled)
	return btn


func _style_accent_button(btn: Button, base_col: Color, is_disabled: bool) -> void:
	var st := StyleBoxFlat.new()
	st.bg_color = base_col
	st.border_color = base_col.lightened(0.18 if is_disabled else 0.34)
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 6
	st.content_margin_bottom = 6
	btn.add_theme_stylebox_override("normal", st)

	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = base_col if is_disabled else base_col.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)
	btn.add_theme_stylebox_override("disabled", st)

	var fg := Color(0.56, 0.64, 0.72) if is_disabled else Color(0.98, 0.99, 1.0)
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", fg)
	btn.add_theme_color_override("font_pressed_color", fg)
	btn.add_theme_color_override("font_disabled_color", Color(0.56, 0.64, 0.72))


func _style_tab_button(btn: Button, active: bool, locked_tab: bool) -> void:
	var st := StyleBoxFlat.new()
	if active:
		st.bg_color = Color(0.16, 0.42, 0.56, 0.96) if not locked_tab else Color(0.28, 0.22, 0.10, 0.96)
		st.border_color = GOLD_ACCENT if not locked_tab else AMBER_WARN
		st.set_border_width_all(2)
		btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.90))
	else:
		st.bg_color = Color(0.068, 0.102, 0.146, 0.88)
		st.border_color = Color(0.24, 0.38, 0.48, 0.50)
		st.set_border_width_all(1)
		btn.add_theme_color_override("font_color", Color(0.76, 0.86, 0.94))
	st.set_corner_radius_all(8)
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.09)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)
