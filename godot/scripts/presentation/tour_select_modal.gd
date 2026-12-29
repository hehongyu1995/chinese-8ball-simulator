class_name TourSelectModal
extends CanvasLayer

## Dark-glass responsive modal (Desktop) and Scheme B Neon Street Techwear poster wall (Mobile)
## for selecting either a 5-station Chinese 8-Ball Tour Challenge ("球房踢馆") or configuring
## a Custom PVE Match ("自由约战").
## Reuses EquipmentCatalog, OpponentCatalog, MobileUiTheme & UiFont; receives pre-assembled
## station view dicts so it stays decoupled from tour/rules implementation files.
## Strictly zero Emoji; uses only bundled NotoSansSC safe symbols.

signal tour_station_selected(station_id: String)
signal custom_pve_selected(config: Dictionary)
signal closed()

const GOLD_ACCENT := Color(1.0, 0.82, 0.30)
const CYAN_ACCENT := Color(0.26, 0.86, 1.0)
const OK_ACCENT := Color(0.36, 0.96, 0.72)
const AMBER_WARN := Color(1.0, 0.76, 0.32)
const MUTED_FG := Color(0.56, 0.66, 0.76)

const HAZARD_STRIP_PATH := "res://assets/textures/ui/street_hazard_strip.png"

const TAB_LABELS: Array[String] = [
	"◆ 球房踢馆 (5站)",
	"◆ 自由约战 (自定义)",
]

const MOBILE_TAB_LABELS: Array[String] = [
	"五站巡回",
	"自由约战",
]

const MOBILE_TAB_ICONS: Array[String] = [
	"trophy",
	"target",
]

const DIFF_OPTIONS: Array = [
	["easy", "轻松", "周末陪练", Color(0.14, 0.48, 0.34)],
	["medium", "进阶", "球房高手", Color(0.66, 0.44, 0.12)],
	["hard", "大师", "职业赛级", Color(0.58, 0.20, 0.22)],
]

const RACE_OPTIONS: Array = [
	[1, "单局"],
	[2, "抢 2"],
	[3, "抢 3"],
	[5, "抢 5"],
]

const TOP_DOWN_OPTIONS: Array = [
	[true, "允许"],
	[false, "禁用"],
]

var _ui_font: Font = null
var _mobile_ui: bool = false
var _root: Control = null
var _modal: PanelContainer = null
var _root_vbox: VBoxContainer = null

var _progress_lbl: Label = null
var _tab_buttons: Array[Button] = []
var _tour_page: Control = null
var _tour_scroll: ScrollContainer = null
var _tour_list: BoxContainer = null
var _custom_page: Control = null
var _custom_table_row: HBoxContainer = null
var _diff_buttons: Dictionary = {}
var _race_buttons: Dictionary = {}
var _top_down_buttons: Dictionary = {}
var _custom_summary_lbl: Label = null
var _mobile_custom_pills_row: HBoxContainer = null

var _stations_view: Array = []
var _active_tab: int = 0
var _custom_table_id: String = EquipmentCatalog.DEFAULT_TABLE_ID
var _custom_difficulty: String = "medium"
var _custom_race_to: int = 2
var _custom_allow_top_down: bool = true

var _tex_cache: Dictionary = {}


func _init() -> void:
	layer = 28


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
	stations_view: Array,
	initial_tab: int = 0,
	default_table_id: String = "xingpai_pro"
) -> void:
	if _root == null:
		return
	_stations_view = stations_view.duplicate(true)
	_active_tab = clampi(initial_tab, 0, TAB_LABELS.size() - 1)
	_custom_table_id = default_table_id if EquipmentCatalog.is_valid_table_id(default_table_id) else EquipmentCatalog.DEFAULT_TABLE_ID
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


func select_tab(idx: int) -> void:
	_active_tab = clampi(idx, 0, TAB_LABELS.size() - 1)
	if _root != null:
		_refresh_tabs()
		if _tour_page != null:
			_tour_page.visible = (_active_tab == 0)
		if _custom_page != null:
			_custom_page.visible = (_active_tab == 1)
		if _active_tab == 0 and _tour_scroll != null:
			_tour_scroll.scroll_vertical = 0
			_tour_scroll.scroll_horizontal = 0


static func get_all_static_ui_strings() -> Array[String]:
	var strings: Array[String] = [
		"◆ 球房踢馆与 AI 对战",
		"已通关 0 / 5 站",
		"关闭 (Esc)",
		"◆ 球房踢馆 (5站)",
		"◆ 自由约战 (自定义)",
		"暂无踢馆站点数据",
		"★ 已征服",
		"● 可挑战",
		"◎ 未解锁",
		"▶ 挑战",
		"▶ 再战",
		"第 1 站",
		"顺逆毛",
		"净胜 0 场",
		"对手：",
		"◆ 选择球台场地",
		"AI 难度",
		"对局赛制",
		"俯视视角",
		"轻松",
		"进阶",
		"大师",
		"周末陪练",
		"球房高手",
		"职业赛级",
		"单局",
		"抢 2",
		"抢 3",
		"抢 5",
		"允许",
		"禁用",
		"允许俯视",
		"禁用俯视（拟真）",
		"当前配置：",
		"▶ 下一步：战前选杆",
		"· 踢馆与自由约战均为纯物理规则对战，赛前可自由搭配球杆与皮头",
		"快速",
		"标准",
		"极速",
		"偏慢",
		"偏紧",
		"顺逆毛考场",
		"准度",
		"进攻",
		"走位",
		"防守",
		"「",
		"」",
		# Mobile Scheme B strings
		"STREET TOUR // 5 STAGES",
		"球房踢馆",
		"五站巡回",
		"自由约战",
		"返回",
		"0 / 5 站",
		"已征服",
		"可挑场",
		"未解锁",
		"挑场开干",
		"再战踢馆",
		"暂未解锁",
		"禁俯视",
		"选择球台场地",
		"已选球台",
		"战前选杆",
		"纯物理竞技规则 · 赛前可自由配杆",
	]
	strings.append_array(EquipmentCatalog.get_all_ui_strings())
	strings.append_array(TourCatalog.get_all_ui_strings())
	strings.append_array(OpponentCatalog.get_all_ui_strings())
	return strings


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			close_modal()
			get_viewport().set_input_as_handled()


# ===========================================================================
# DESKTOP BUILD (Untouched original macOS / PC dark-glass presentation)
# ===========================================================================
func _build_ui() -> void:
	_root = Control.new()
	_root.name = "TourSelectModalRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.014, 0.022, 0.036, 0.74)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_modal = PanelContainer.new()
	_modal.name = "TourSelectModalPanel"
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

	# Header bar
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	_root_vbox.add_child(hdr)

	hdr.add_child(_make_label("◆ 球房踢馆与 AI 对战", 21, Color(0.98, 0.99, 1.0)))

	var progress_pill := _make_panel(
		Color(0.088, 0.082, 0.042, 0.92),
		Color(0.98, 0.78, 0.30, 0.62),
		12,
		12,
		4
	)
	progress_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_progress_lbl = _make_label("已通关 0 / 5 站", 13, GOLD_ACCENT)
	progress_pill.add_child(_progress_lbl)
	hdr.add_child(progress_pill)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(hdr_sp)

	var close_btn := _make_accent_button("关闭 (Esc)", Color(0.20, 0.25, 0.32), false, 14)
	close_btn.custom_minimum_size = Vector2(104, 36)
	close_btn.pressed.connect(close_modal)
	hdr.add_child(close_btn)

	# 2 Tabs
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

	# Body container holding both pages
	var body_frame := _make_panel(
		Color(0.026, 0.042, 0.066, 0.80),
		Color(0.24, 0.42, 0.56, 0.40),
		10,
		12,
		10
	)
	body_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_vbox.add_child(body_frame)

	var body_stack := Control.new()
	body_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_frame.add_child(body_stack)

	_build_tour_page(body_stack)
	_build_custom_page(body_stack)


func _build_tour_page(parent: Control) -> void:
	_tour_page = VBoxContainer.new()
	_tour_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_tour_page as VBoxContainer).add_theme_constant_override("separation", 8)
	parent.add_child(_tour_page)

	_tour_scroll = ScrollContainer.new()
	_tour_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tour_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tour_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tour_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_tour_page.add_child(_tour_scroll)

	_tour_list = VBoxContainer.new()
	_tour_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tour_list.add_theme_constant_override("separation", 10)
	_tour_scroll.add_child(_tour_list)


func _build_custom_page(parent: Control) -> void:
	_custom_page = VBoxContainer.new()
	_custom_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_custom_page as VBoxContainer).add_theme_constant_override("separation", 12)
	parent.add_child(_custom_page)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_custom_page.add_child(scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 14)
	scroll.add_child(content)

	# Section 1: 4 Horizontal Table Cards
	content.add_child(_make_label("◆ 选择球台场地", 15, GOLD_ACCENT))

	_custom_table_row = HBoxContainer.new()
	_custom_table_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_custom_table_row.add_theme_constant_override("separation", 10)
	content.add_child(_custom_table_row)

	# Section 2: 3-column rule options panel
	var rule_panel := _make_panel(
		Color(0.036, 0.058, 0.088, 0.90),
		Color(0.24, 0.44, 0.58, 0.48),
		10,
		14,
		12
	)
	content.add_child(rule_panel)

	var rule_cols := HBoxContainer.new()
	rule_cols.add_theme_constant_override("separation", 18)
	rule_panel.add_child(rule_cols)

	# AI Difficulty
	var diff_col := VBoxContainer.new()
	diff_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_col.add_theme_constant_override("separation", 8)
	rule_cols.add_child(diff_col)
	diff_col.add_child(_make_label("AI 难度", 14, Color(0.84, 0.92, 0.98)))
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	diff_col.add_child(diff_row)
	_diff_buttons.clear()
	for opt in DIFF_OPTIONS:
		var d_key: String = opt[0]
		var d_lbl: String = "%s · %s" % [opt[1], opt[2]]
		var btn := _make_base_button(d_lbl, 13)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 40)
		btn.pressed.connect(func() -> void:
			_custom_difficulty = d_key
			_refresh_custom_controls()
		)
		diff_row.add_child(btn)
		_diff_buttons[d_key] = btn

	# Race format
	var race_col := VBoxContainer.new()
	race_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	race_col.add_theme_constant_override("separation", 8)
	rule_cols.add_child(race_col)
	race_col.add_child(_make_label("对局赛制", 14, Color(0.84, 0.92, 0.98)))
	var race_row := HBoxContainer.new()
	race_row.add_theme_constant_override("separation", 8)
	race_col.add_child(race_row)
	_race_buttons.clear()
	for opt in RACE_OPTIONS:
		var r_val: int = int(opt[0])
		var r_lbl: String = str(opt[1])
		var btn := _make_base_button(r_lbl, 13)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 40)
		btn.pressed.connect(func() -> void:
			_custom_race_to = r_val
			_refresh_custom_controls()
		)
		race_row.add_child(btn)
		_race_buttons[r_val] = btn

	# Top-down toggle
	var td_col := VBoxContainer.new()
	td_col.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	td_col.custom_minimum_size = Vector2(180, 0)
	td_col.add_theme_constant_override("separation", 8)
	rule_cols.add_child(td_col)
	td_col.add_child(_make_label("俯视视角", 14, Color(0.84, 0.92, 0.98)))
	var td_row := HBoxContainer.new()
	td_row.add_theme_constant_override("separation", 8)
	td_col.add_child(td_row)
	_top_down_buttons.clear()
	for opt in TOP_DOWN_OPTIONS:
		var td_val: bool = bool(opt[0])
		var td_lbl: String = str(opt[1])
		var btn := _make_base_button(td_lbl, 13)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 40)
		btn.pressed.connect(func() -> void:
			_custom_allow_top_down = td_val
			_refresh_custom_controls()
		)
		td_row.add_child(btn)
		_top_down_buttons[td_val] = btn

	# Custom footer bar inside page
	var footer_panel := _make_panel(
		Color(0.032, 0.054, 0.082, 0.94),
		Color(0.28, 0.52, 0.66, 0.48),
		10,
		14,
		10
	)
	_custom_page.add_child(footer_panel)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	footer_panel.add_child(footer)

	var sum_v := VBoxContainer.new()
	sum_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sum_v.alignment = BoxContainer.ALIGNMENT_CENTER
	sum_v.add_theme_constant_override("separation", 2)
	footer.add_child(sum_v)

	_custom_summary_lbl = _make_label("", 14, Color(0.84, 0.95, 1.0))
	_custom_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sum_v.add_child(_custom_summary_lbl)
	sum_v.add_child(_make_label("· 踢馆与自由约战均为纯物理规则对战，赛前可自由搭配球杆与皮头", 11, MUTED_FG))

	var next_btn := _make_accent_button("▶ 下一步：战前选杆", Color(0.14, 0.56, 0.42), false, 15)
	next_btn.custom_minimum_size = Vector2(210, 42)
	next_btn.pressed.connect(_on_custom_confirm_pressed)
	footer.add_child(next_btn)


# ===========================================================================
# MOBILE SCHEME B BUILD (Neon Street · Techwear Arcade Challenger Posters)
# ===========================================================================
func _build_mobile_ui() -> void:
	_root = Control.new()
	_root.name = "TourSelectModalRoot"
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
	_modal.name = "TourSelectModalPanel"
	_modal.custom_minimum_size = Vector2(1540, 684)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var m_style := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_PANEL,
		MobileUiTheme.BORDER_STRONG,
		2,
		0,
		4,
		Vector2(6, 6)
	)
	m_style.set_content_margin_all(0)
	_modal.add_theme_stylebox_override("panel", m_style)
	center.add_child(_modal)

	# Full-bleed street techwear shader backdrop inside the hard-shadow shell
	var bg_tex := ColorRect.new()
	bg_tex.color = MobileUiTheme.BG_PANEL
	bg_tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg_tex.material = MobileUiTheme.create_street_panel_material(
		MobileUiTheme.NEON_LIME, 0.036, 0.028, 0.10, 0.16, 0.07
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

	# Razor-sharp 4px neon lime top accent strip
	var top_bar_accent := ColorRect.new()
	top_bar_accent.custom_minimum_size = Vector2(0, 4)
	top_bar_accent.color = MobileUiTheme.NEON_LIME
	top_bar_accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shell_v.add_child(top_bar_accent)

	var inner_margin := MarginContainer.new()
	inner_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner_margin.add_theme_constant_override("margin_left", 16)
	inner_margin.add_theme_constant_override("margin_right", 16)
	inner_margin.add_theme_constant_override("margin_top", 10)
	inner_margin.add_theme_constant_override("margin_bottom", 12)
	shell_v.add_child(inner_margin)

	_root_vbox = VBoxContainer.new()
	_root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_vbox.add_theme_constant_override("separation", 10)
	inner_margin.add_child(_root_vbox)

	# Scheme B Header: Skewed Lime Sticker + Title + Progress Pill + Tabs + Close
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
	var sticker_lbl := _make_mobile_label(
		"STREET TOUR // 5 STAGES",
		12,
		MobileUiTheme.TEXT_DARK,
		MobileUiTheme.get_display_italic_font()
	)
	sticker.add_child(sticker_lbl)
	hdr.add_child(sticker)

	hdr.add_child(_make_mobile_label(
		"球房踢馆",
		22,
		MobileUiTheme.TEXT_PRIMARY,
		MobileUiTheme.get_display_italic_font()
	))

	# Cleared progress chip with ic_trophy
	var prog_box := PanelContainer.new()
	prog_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var prog_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID, MobileUiTheme.BORDER_STRONG, 1, 0, 3, Vector2.ZERO
	)
	prog_st.content_margin_left = 10
	prog_st.content_margin_right = 10
	prog_st.content_margin_top = 4
	prog_st.content_margin_bottom = 4
	prog_box.add_theme_stylebox_override("panel", prog_st)
	var prog_h := HBoxContainer.new()
	prog_h.add_theme_constant_override("separation", 6)
	prog_h.alignment = BoxContainer.ALIGNMENT_CENTER
	prog_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prog_box.add_child(prog_h)
	prog_h.add_child(MobileUiTheme.make_icon_rect("trophy", 15, MobileUiTheme.NEON_LIME))
	_progress_lbl = _make_mobile_label("0 / 5 站", 13, MobileUiTheme.NEON_LIME, MobileUiTheme.get_bold_font())
	prog_h.add_child(_progress_lbl)
	hdr.add_child(prog_box)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(hdr_sp)

	# Inline Scheme B Tab Switcher (saves vertical height for tall challenger posters)
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 8)
	tab_bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(tab_bar)

	_tab_buttons.clear()
	for i in range(MOBILE_TAB_LABELS.size()):
		var tbtn := _make_mobile_centered_icon_button(MOBILE_TAB_ICONS[i], MOBILE_TAB_LABELS[i], 14, 16)
		tbtn.custom_minimum_size = Vector2(142, 38)
		var cap_i := i
		tbtn.pressed.connect(func() -> void: select_tab(cap_i))
		tab_bar.add_child(tbtn)
		_tab_buttons.append(tbtn)

	var sep_div := ColorRect.new()
	sep_div.custom_minimum_size = Vector2(2, 26)
	sep_div.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sep_div.color = MobileUiTheme.BORDER_SUBTLE
	sep_div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(sep_div)

	var close_btn := MobileUiTheme.make_icon_button("close", "返回", "dark", 14)
	close_btn.custom_minimum_size = Vector2(96, 38)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.pressed.connect(close_modal)
	hdr.add_child(close_btn)

	# Body stack container
	var body_stack := Control.new()
	body_stack.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_stack.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_root_vbox.add_child(body_stack)

	_build_mobile_tour_page(body_stack)
	_build_mobile_custom_page(body_stack)


func _build_mobile_tour_page(parent: Control) -> void:
	_tour_page = VBoxContainer.new()
	_tour_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_tour_page as VBoxContainer).add_theme_constant_override("separation", 6)
	parent.add_child(_tour_page)

	_tour_scroll = ScrollContainer.new()
	_tour_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tour_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tour_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_tour_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	MobileUiTheme.style_scroll_container(_tour_scroll, MobileUiTheme.NEON_LIME)
	_tour_page.add_child(_tour_scroll)

	_tour_list = HBoxContainer.new()
	_tour_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tour_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_tour_list.add_theme_constant_override("separation", 12)
	_tour_scroll.add_child(_tour_list)


func _build_mobile_custom_page(parent: Control) -> void:
	_custom_page = VBoxContainer.new()
	_custom_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_custom_page as VBoxContainer).add_theme_constant_override("separation", 10)
	parent.add_child(_custom_page)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	MobileUiTheme.style_scroll_container(scroll, MobileUiTheme.NEON_LIME)
	_custom_page.add_child(scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	# Section 1 Header
	var sec1_hdr := HBoxContainer.new()
	sec1_hdr.add_theme_constant_override("separation", 8)
	sec1_hdr.alignment = BoxContainer.ALIGNMENT_BEGIN
	content.add_child(sec1_hdr)
	sec1_hdr.add_child(MobileUiTheme.make_icon_rect("table", 18, MobileUiTheme.NEON_LIME))
	sec1_hdr.add_child(_make_mobile_label(
		"选择球台场地",
		16,
		MobileUiTheme.TEXT_PRIMARY,
		MobileUiTheme.get_display_italic_font()
	))

	_custom_table_row = HBoxContainer.new()
	_custom_table_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_custom_table_row.add_theme_constant_override("separation", 10)
	content.add_child(_custom_table_row)

	# Section 2: Techwear 3-Column Rule Panel
	var rule_panel := PanelContainer.new()
	var rp_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_STRONG, 2, 0, 4, Vector2(3, 3)
	)
	rp_st.content_margin_left = 14
	rp_st.content_margin_right = 14
	rp_st.content_margin_top = 12
	rp_st.content_margin_bottom = 12
	rule_panel.add_theme_stylebox_override("panel", rp_st)
	content.add_child(rule_panel)

	var rule_cols := HBoxContainer.new()
	rule_cols.add_theme_constant_override("separation", 18)
	rule_panel.add_child(rule_cols)

	# AI Difficulty
	var diff_col := VBoxContainer.new()
	diff_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	diff_col.add_theme_constant_override("separation", 8)
	rule_cols.add_child(diff_col)
	var diff_hdr := HBoxContainer.new()
	diff_hdr.add_theme_constant_override("separation", 6)
	diff_col.add_child(diff_hdr)
	diff_hdr.add_child(MobileUiTheme.make_icon_rect("bolt", 15, MobileUiTheme.STREET_ORANGE))
	diff_hdr.add_child(_make_mobile_label("AI 难度", 14, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_bold_font()))
	var diff_row := HBoxContainer.new()
	diff_row.add_theme_constant_override("separation", 8)
	diff_col.add_child(diff_row)
	_diff_buttons.clear()
	for opt in DIFF_OPTIONS:
		var d_key: String = opt[0]
		var d_lbl: String = "%s · %s" % [opt[1], opt[2]]
		var btn := Button.new()
		btn.text = d_lbl
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 44)
		btn.pressed.connect(func() -> void:
			_custom_difficulty = d_key
			_refresh_custom_controls()
		)
		diff_row.add_child(btn)
		_diff_buttons[d_key] = btn

	# Race format
	var race_col := VBoxContainer.new()
	race_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	race_col.add_theme_constant_override("separation", 8)
	rule_cols.add_child(race_col)
	var race_hdr := HBoxContainer.new()
	race_hdr.add_theme_constant_override("separation", 6)
	race_col.add_child(race_hdr)
	race_hdr.add_child(MobileUiTheme.make_icon_rect("trophy", 15, MobileUiTheme.NEON_LIME))
	race_hdr.add_child(_make_mobile_label("对局赛制", 14, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_bold_font()))
	var race_row := HBoxContainer.new()
	race_row.add_theme_constant_override("separation", 8)
	race_col.add_child(race_row)
	_race_buttons.clear()
	for opt in RACE_OPTIONS:
		var r_val: int = int(opt[0])
		var r_lbl: String = str(opt[1])
		var btn := Button.new()
		btn.text = r_lbl
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 44)
		btn.pressed.connect(func() -> void:
			_custom_race_to = r_val
			_refresh_custom_controls()
		)
		race_row.add_child(btn)
		_race_buttons[r_val] = btn

	# Top-down toggle
	var td_col := VBoxContainer.new()
	td_col.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	td_col.custom_minimum_size = Vector2(210, 0)
	td_col.add_theme_constant_override("separation", 8)
	rule_cols.add_child(td_col)
	var td_hdr := HBoxContainer.new()
	td_hdr.add_theme_constant_override("separation", 6)
	td_col.add_child(td_hdr)
	td_hdr.add_child(MobileUiTheme.make_icon_rect("cam_top", 15, MobileUiTheme.CYBER_CYAN))
	td_hdr.add_child(_make_mobile_label("俯视视角", 14, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_bold_font()))
	var td_row := HBoxContainer.new()
	td_row.add_theme_constant_override("separation", 8)
	td_col.add_child(td_row)
	_top_down_buttons.clear()
	for opt in TOP_DOWN_OPTIONS:
		var td_val: bool = bool(opt[0])
		var td_lbl: String = str(opt[1])
		var btn := Button.new()
		btn.text = td_lbl
		btn.focus_mode = Control.FOCUS_NONE
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 44)
		btn.pressed.connect(func() -> void:
			_custom_allow_top_down = td_val
			_refresh_custom_controls()
		)
		td_row.add_child(btn)
		_top_down_buttons[td_val] = btn

	# Footer bar
	var footer_panel := PanelContainer.new()
	var fp_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_STRONG, 2, 0, 4, Vector2(3, 3)
	)
	fp_st.content_margin_left = 14
	fp_st.content_margin_right = 14
	fp_st.content_margin_top = 10
	fp_st.content_margin_bottom = 10
	footer_panel.add_theme_stylebox_override("panel", fp_st)
	_custom_page.add_child(footer_panel)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer_panel.add_child(footer)

	var left_v := VBoxContainer.new()
	left_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_v.add_theme_constant_override("separation", 4)
	footer.add_child(left_v)

	_mobile_custom_pills_row = HBoxContainer.new()
	_mobile_custom_pills_row.add_theme_constant_override("separation", 8)
	left_v.add_child(_mobile_custom_pills_row)

	left_v.add_child(_make_mobile_label(
		"纯物理竞技规则 · 赛前可自由配杆",
		11,
		MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_body_font()
	))

	var next_btn := _make_mobile_centered_cta_button("chevron_right", "战前选杆", "lime", 16, 18)
	next_btn.custom_minimum_size = Vector2(196, 46)
	next_btn.pressed.connect(_on_custom_confirm_pressed)
	footer.add_child(next_btn)


func _refresh_all() -> void:
	_refresh_progress_badge()
	_refresh_tabs()
	_rebuild_tour_cards()
	_rebuild_custom_table_cards()
	_refresh_custom_controls()
	if _tour_page != null:
		_tour_page.visible = (_active_tab == 0)
	if _custom_page != null:
		_custom_page.visible = (_active_tab == 1)


func _refresh_progress_badge() -> void:
	if _progress_lbl == null:
		return
	var cleared := 0
	var total := maxi(5, _stations_view.size())
	if not _stations_view.is_empty():
		total = _stations_view.size()
	for s_var in _stations_view:
		if s_var is Dictionary and bool((s_var as Dictionary).get("cleared", false)):
			cleared += 1
	if _mobile_ui:
		_progress_lbl.text = "%d / %d 站" % [cleared, total]
	else:
		_progress_lbl.text = "已通关 %d / %d 站" % [cleared, total]


func _refresh_tabs() -> void:
	if _mobile_ui:
		for i in range(_tab_buttons.size()):
			var btn := _tab_buttons[i]
			var active := (i == _active_tab)
			var accent := MobileUiTheme.NEON_LIME if i == 0 else MobileUiTheme.CYBER_CYAN
			MobileUiTheme.style_tab_button(btn, active, accent)
			_tint_centered_button(btn, accent if active else MobileUiTheme.TEXT_MUTED)
		return

	for i in range(_tab_buttons.size()):
		var btn := _tab_buttons[i]
		var active := (i == _active_tab)
		var st := StyleBoxFlat.new()
		if active:
			st.bg_color = Color(0.16, 0.42, 0.56, 0.96)
			st.border_color = GOLD_ACCENT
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


func _rebuild_tour_cards() -> void:
	if _tour_list == null:
		return
	for ch in _tour_list.get_children():
		_tour_list.remove_child(ch)
		ch.queue_free()

	if _stations_view.is_empty():
		var empty_lbl := _make_mobile_label("暂无踢馆站点数据", 15, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_bold_font()) if _mobile_ui else _make_label("暂无踢馆站点数据", 15, MUTED_FG)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.custom_minimum_size = Vector2(200, 120)
		empty_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_tour_list.add_child(empty_lbl)
		return

	for s_var in _stations_view:
		if not (s_var is Dictionary):
			continue
		if _mobile_ui:
			_tour_list.add_child(_build_mobile_station_poster_card(s_var as Dictionary))
		else:
			_tour_list.add_child(_build_station_card(s_var as Dictionary))


func _build_mobile_station_poster_card(station: Dictionary) -> PanelContainer:
	var sid := str(station.get("id", ""))
	var s_idx := int(station.get("index", 1))
	var s_name := str(station.get("name", ""))
	var table_id := str(station.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	var table_data := EquipmentCatalog.get_table(table_id)
	var race_to := int(station.get("race_to", 2))
	var allow_td := bool(station.get("allow_top_down", true))
	var ai_desc := str(station.get("ai_persona_desc", ""))
	var unlocked := bool(station.get("unlocked", false))
	var cleared := bool(station.get("cleared", false))
	var unlock_hint := str(station.get("unlock_hint", ""))
	var wins := int(station.get("wins", 0))

	var opp := OpponentCatalog.get_opponent_for_station(sid)
	var opp_id := str(opp.get("id", ""))
	var opp_display := str(opp.get("display_name", station.get("ai_character_name", "")))
	var opp_short := str(opp.get("short_name", opp_display))
	var opp_title := str(opp.get("title", ""))
	var raw_accent: Variant = opp.get("accent_color", MobileUiTheme.NEON_LIME)
	var opp_accent: Color = (raw_accent as Color) if (raw_accent is Color) else MobileUiTheme.NEON_LIME
	var opp_tags: Array = opp.get("archetype_tags", [])
	var opp_quote := str(opp.get("quote", ""))
	var opp_stats: Dictionary = opp.get("stats", {})

	var spec: Dictionary = table_data.get("table_spec_overrides", {})
	var phys: Dictionary = table_data.get("physics_overrides", {})
	var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))
	var mu_nap := float(phys.get("mu_nap", 0.0))
	var race_txt := "单局" if race_to <= 1 else ("抢%d" % race_to)

	var card_border := MobileUiTheme.BORDER_SUBTLE
	var top_strip_col := MobileUiTheme.BORDER_SUBTLE
	var card_bg := Color("10131B")
	if cleared:
		card_border = MobileUiTheme.SUCCESS_GREEN.lerp(MobileUiTheme.BORDER_STRONG, 0.25)
		top_strip_col = MobileUiTheme.SUCCESS_GREEN
		card_bg = MobileUiTheme.BG_CARD
	elif unlocked:
		card_border = opp_accent.lerp(MobileUiTheme.BORDER_STRONG, 0.18)
		top_strip_col = opp_accent
		card_bg = MobileUiTheme.BG_CARD

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(280, 520)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var st := MobileUiTheme.make_panel_style(
		card_bg,
		card_border,
		2 if unlocked else 1,
		0,
		4,
		Vector2(4, 4) if unlocked else Vector2(2, 2)
	)
	st.set_content_margin_all(0)
	card.add_theme_stylebox_override("panel", st)

	# Subtle techwear shader surface on unlocked posters
	if unlocked:
		var poster_bg := ColorRect.new()
		poster_bg.color = card_bg
		poster_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		poster_bg.material = MobileUiTheme.create_street_panel_material(
			opp_accent, 0.04, 0.032, 0.12, 0.18, 0.09
		)
		poster_bg.resized.connect(func() -> void:
			var sm := poster_bg.material as ShaderMaterial
			if sm != null:
				sm.set_shader_parameter("panel_size", poster_bg.size)
		)
		card.add_child(poster_bg)

	var outer_v := VBoxContainer.new()
	outer_v.add_theme_constant_override("separation", 0)
	outer_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(outer_v)

	# 4px Neon Accent Top Bar
	var top_strip := ColorRect.new()
	top_strip.custom_minimum_size = Vector2(0, 4)
	top_strip.color = top_strip_col
	top_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer_v.add_child(top_strip)

	# Hero Portrait Poster Stage (218px tall, full width)
	var hero := Control.new()
	hero.custom_minimum_size = Vector2(0, 218)
	hero.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero.clip_contents = true
	hero.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer_v.add_child(hero)

	var hero_bg := ColorRect.new()
	hero_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hero_bg.color = Color(
		lerpf(0.05, opp_accent.r, 0.20 if unlocked else 0.05),
		lerpf(0.06, opp_accent.g, 0.20 if unlocked else 0.05),
		lerpf(0.09, opp_accent.b, 0.20 if unlocked else 0.05),
		1.0
	)
	hero_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(hero_bg)

	var initial_char := opp_short.substr(0, 1) if not opp_short.is_empty() else (opp_display.substr(0, 1) if not opp_display.is_empty() else str(s_idx))
	var initial_lbl := _make_mobile_label(
		initial_char,
		54,
		opp_accent if unlocked else MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_display_italic_font()
	)
	initial_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	initial_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	hero.add_child(initial_lbl)

	var portrait_tex: Texture2D = null
	if not opp_id.is_empty():
		portrait_tex = _load_texture(OpponentCatalog.get_expression_texture_path(opp_id, "idle"))
	if portrait_tex != null:
		initial_lbl.visible = false
		var p_rect := TextureRect.new()
		p_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		p_rect.texture = portrait_tex
		p_rect.modulate = Color.WHITE if unlocked else Color(0.32, 0.35, 0.42, 0.92)
		p_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hero.add_child(p_rect)

	# Layered dark scrim on bottom third of portrait so poster typography is razor crisp
	var fade_top := ColorRect.new()
	fade_top.anchor_left = 0.0
	fade_top.anchor_right = 1.0
	fade_top.anchor_top = 0.56
	fade_top.anchor_bottom = 0.72
	fade_top.color = Color(0.039, 0.043, 0.059, 0.42)
	fade_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(fade_top)

	var fade_bot := ColorRect.new()
	fade_bot.anchor_left = 0.0
	fade_bot.anchor_right = 1.0
	fade_bot.anchor_top = 0.70
	fade_bot.anchor_bottom = 1.0
	fade_bot.color = Color(0.039, 0.043, 0.059, 0.88)
	fade_bot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(fade_bot)

	# Locked overlay: subtle hazard caution tape + crisp centered lock icon
	if not unlocked:
		var lock_dim := ColorRect.new()
		lock_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		lock_dim.color = Color(0.03, 0.035, 0.05, 0.40)
		lock_dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hero.add_child(lock_dim)

		var haz_tex := _load_texture(HAZARD_STRIP_PATH)
		if haz_tex != null:
			var haz_bar := TextureRect.new()
			haz_bar.anchor_left = 0.0
			haz_bar.anchor_right = 1.0
			haz_bar.anchor_top = 0.46
			haz_bar.anchor_bottom = 0.46
			haz_bar.offset_top = -11
			haz_bar.offset_bottom = 11
			haz_bar.texture = haz_tex
			haz_bar.stretch_mode = TextureRect.STRETCH_TILE
			haz_bar.modulate = Color(
				MobileUiTheme.STREET_ORANGE.r,
				MobileUiTheme.STREET_ORANGE.g,
				MobileUiTheme.STREET_ORANGE.b,
				0.34
			)
			haz_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hero.add_child(haz_bar)

		var lock_center := CenterContainer.new()
		lock_center.anchor_left = 0.0
		lock_center.anchor_right = 1.0
		lock_center.anchor_top = 0.18
		lock_center.anchor_bottom = 0.68
		lock_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hero.add_child(lock_center)

		var lock_emblem := PanelContainer.new()
		lock_emblem.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var le_st := MobileUiTheme.make_panel_style(
			Color(0.04, 0.05, 0.08, 0.92), MobileUiTheme.STREET_ORANGE, 2, 0, 4, Vector2(3, 3)
		)
		le_st.set_content_margin_all(10)
		lock_emblem.add_theme_stylebox_override("panel", le_st)
		lock_emblem.add_child(MobileUiTheme.make_icon_rect("lock", 26, MobileUiTheme.STREET_ORANGE))
		lock_center.add_child(lock_emblem)

	# Top-left electric station tag: 01 // 91MM
	var top_overlay := HBoxContainer.new()
	top_overlay.anchor_left = 0.0
	top_overlay.anchor_right = 1.0
	top_overlay.anchor_top = 0.0
	top_overlay.anchor_bottom = 0.0
	top_overlay.offset_left = 8
	top_overlay.offset_top = 8
	top_overlay.offset_right = -8
	top_overlay.offset_bottom = 34
	top_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(top_overlay)

	var stage_code := "%02d // %dMM" % [s_idx, corner_mm]
	var code_bg := MobileUiTheme.NEON_LIME if unlocked else MobileUiTheme.BG_VOID
	var code_fg := MobileUiTheme.TEXT_DARK if unlocked else MobileUiTheme.TEXT_MUTED
	top_overlay.add_child(_make_compact_skew_tag(stage_code, code_bg, code_fg, ""))

	var ov_sp := Control.new()
	ov_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ov_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_overlay.add_child(ov_sp)

	if cleared:
		top_overlay.add_child(_make_compact_skew_tag("已征服", MobileUiTheme.SUCCESS_GREEN, MobileUiTheme.TEXT_DARK, "star_fill"))
	elif unlocked:
		var badge_fg := MobileUiTheme.TEXT_DARK if opp_accent.get_luminance() > 0.44 else MobileUiTheme.TEXT_PRIMARY
		top_overlay.add_child(_make_compact_skew_tag("可挑场", opp_accent, badge_fg, "bolt"))
	else:
		top_overlay.add_child(_make_compact_skew_tag("未解锁", MobileUiTheme.BG_VOID, MobileUiTheme.TEXT_MUTED, "lock"))

	# Bottom portrait overlay: Opponent Name + Title + Venue/Race
	var name_overlay := VBoxContainer.new()
	name_overlay.anchor_left = 0.0
	name_overlay.anchor_right = 1.0
	name_overlay.anchor_top = 1.0
	name_overlay.anchor_bottom = 1.0
	name_overlay.offset_left = 10
	name_overlay.offset_right = -10
	name_overlay.offset_top = -62
	name_overlay.offset_bottom = -6
	name_overlay.alignment = BoxContainer.ALIGNMENT_END
	name_overlay.add_theme_constant_override("separation", 1)
	name_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero.add_child(name_overlay)

	var venue_line := _make_mobile_label(
		"%s · %s" % [s_name, race_txt],
		11,
		opp_accent.lightened(0.24) if unlocked else MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_bold_font()
	)
	venue_line.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_overlay.add_child(venue_line)

	var opp_row := HBoxContainer.new()
	opp_row.add_theme_constant_override("separation", 6)
	opp_row.alignment = BoxContainer.ALIGNMENT_BEGIN
	opp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_overlay.add_child(opp_row)

	var opp_name_lbl := _make_mobile_label(
		opp_display if not opp_display.is_empty() else s_name,
		21,
		MobileUiTheme.TEXT_PRIMARY if unlocked else MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_display_italic_font()
	)
	opp_row.add_child(opp_name_lbl)

	if not opp_title.is_empty():
		var title_l := _make_mobile_label(
			opp_title,
			11,
			MobileUiTheme.TEXT_SECONDARY if unlocked else MobileUiTheme.TEXT_MUTED,
			MobileUiTheme.get_bold_font()
		)
		title_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_l.size_flags_vertical = Control.SIZE_SHRINK_END
		title_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		opp_row.add_child(title_l)

	# Thin horizontal divider below hero portrait
	var hero_line := ColorRect.new()
	hero_line.custom_minimum_size = Vector2(0, 2)
	hero_line.color = opp_accent if unlocked else MobileUiTheme.BORDER_SUBTLE
	hero_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer_v.add_child(hero_line)

	# Poster Body (Tags + Quote + 4 Neon Stat Bars + Action CTA)
	var body_m := MarginContainer.new()
	body_m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_m.add_theme_constant_override("margin_left", 10)
	body_m.add_theme_constant_override("margin_right", 10)
	body_m.add_theme_constant_override("margin_top", 8)
	body_m.add_theme_constant_override("margin_bottom", 10)
	body_m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer_v.add_child(body_m)

	var body_v := VBoxContainer.new()
	body_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_v.add_theme_constant_override("separation", 7)
	body_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_m.add_child(body_v)

	# Archetype & Table Modifier Chips (capped cleanly to avoid horizontal wrapping)
	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 5)
	chip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_v.add_child(chip_row)

	var shown_chips := 0
	for tag_var in opp_tags:
		if shown_chips >= 2:
			break
		var tag_str := str(tag_var).strip_edges()
		if tag_str.is_empty():
			continue
		var c_bg := MobileUiTheme.BG_ELEVATED if unlocked else MobileUiTheme.BG_VOID
		var c_bd := opp_accent.lerp(MobileUiTheme.BORDER_STRONG, 0.35) if unlocked else MobileUiTheme.BORDER_SUBTLE
		var c_fg := opp_accent.lightened(0.28) if unlocked else MobileUiTheme.TEXT_MUTED
		chip_row.add_child(_make_mobile_chip(tag_str, c_bg, c_bd, c_fg))
		shown_chips += 1

	if not allow_td:
		chip_row.add_child(_make_mobile_chip(
			"禁俯视",
			Color("2D1020") if unlocked else MobileUiTheme.BG_VOID,
			MobileUiTheme.HOT_MAGENTA if unlocked else MobileUiTheme.BORDER_SUBTLE,
			MobileUiTheme.HOT_MAGENTA if unlocked else MobileUiTheme.TEXT_MUTED
		))
	elif mu_nap > 0.0:
		chip_row.add_child(_make_mobile_chip(
			"顺逆毛",
			Color("2C180C") if unlocked else MobileUiTheme.BG_VOID,
			MobileUiTheme.STREET_ORANGE if unlocked else MobileUiTheme.BORDER_SUBTLE,
			MobileUiTheme.STREET_ORANGE if unlocked else MobileUiTheme.TEXT_MUTED
		))

	# Signature Quote (fixed 2-line height so stat bars align across all 5 cards)
	var quote_txt := ("「%s」" % opp_quote) if not opp_quote.is_empty() else ai_desc
	var quote_lbl := _make_mobile_label(
		quote_txt,
		11,
		MobileUiTheme.TEXT_SECONDARY if unlocked else MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_body_font()
	)
	quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	quote_lbl.max_lines_visible = 2
	quote_lbl.custom_minimum_size = Vector2(0, 34)
	body_v.add_child(quote_lbl)

	# 4 High-Contrast Neon Segmented Stat Bars (using MobileUiTheme.make_stat_bar)
	var stats_panel := PanelContainer.new()
	stats_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sp_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID,
		MobileUiTheme.BORDER_SUBTLE,
		1,
		0,
		3,
		Vector2.ZERO
	)
	sp_st.content_margin_left = 8
	sp_st.content_margin_right = 8
	sp_st.content_margin_top = 7
	sp_st.content_margin_bottom = 7
	stats_panel.add_theme_stylebox_override("panel", sp_st)
	body_v.add_child(stats_panel)

	var stats_v := VBoxContainer.new()
	stats_v.add_theme_constant_override("separation", 5)
	stats_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_panel.add_child(stats_v)

	var muted_bar := Color("64748B")
	var stat_defs := [
		["准度", int(opp_stats.get("accuracy", 75)), MobileUiTheme.NEON_LIME],
		["进攻", int(opp_stats.get("offense", 75)), MobileUiTheme.STREET_ORANGE],
		["走位", int(opp_stats.get("position", 75)), MobileUiTheme.CYBER_CYAN],
		["防守", int(opp_stats.get("defense", 75)), MobileUiTheme.HOT_MAGENTA],
	]
	for sd in stat_defs:
		var s_bar := MobileUiTheme.make_stat_bar(
			str(sd[0]),
			int(sd[1]),
			100,
			(sd[2] as Color) if unlocked else muted_bar
		)
		s_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		stats_v.add_child(s_bar)

	# Spacer pushes CTA button to bottom cleanly
	var card_sp := Control.new()
	card_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	body_v.add_child(card_sp)

	# Bottom CTA or Locked Unlock Condition
	if unlocked:
		if cleared and wins > 0:
			var win_row := HBoxContainer.new()
			win_row.alignment = BoxContainer.ALIGNMENT_CENTER
			win_row.add_theme_constant_override("separation", 5)
			win_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
			win_row.add_child(MobileUiTheme.make_icon_rect("medal", 13, MobileUiTheme.NEON_LIME))
			win_row.add_child(_make_mobile_label(
				"净胜 %d 场" % wins,
				11,
				MobileUiTheme.NEON_LIME,
				MobileUiTheme.get_mono_num_font()
			))
			body_v.add_child(win_row)
		var cta_btn: Button
		if cleared:
			cta_btn = _make_mobile_centered_cta_button("play", "再战踢馆", "cyan", 15, 16)
		else:
			cta_btn = _make_mobile_centered_cta_button("bolt", "挑场开干", "lime", 15, 16)
		cta_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cta_btn.custom_minimum_size = Vector2(0, 44)
		cta_btn.pressed.connect(func() -> void: tour_station_selected.emit(sid))
		body_v.add_child(cta_btn)
	else:
		if not unlock_hint.is_empty():
			var hint_box := HBoxContainer.new()
			hint_box.alignment = BoxContainer.ALIGNMENT_CENTER
			hint_box.add_theme_constant_override("separation", 5)
			hint_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
			hint_box.add_child(MobileUiTheme.make_icon_rect("lock", 12, MobileUiTheme.STREET_ORANGE))
			var hint_l := _make_mobile_label(unlock_hint, 10, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_body_font())
			hint_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			hint_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hint_box.add_child(hint_l)
			body_v.add_child(hint_box)
		var lock_btn := _make_mobile_centered_cta_button("lock", "暂未解锁", "dark", 14, 15)
		lock_btn.disabled = true
		_tint_centered_button(lock_btn, Color("556075"))
		lock_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lock_btn.custom_minimum_size = Vector2(0, 42)
		body_v.add_child(lock_btn)

	return card


# ===========================================================================
# DESKTOP STATION CARD (Preserved intact)
# ===========================================================================
func _build_station_card(station: Dictionary) -> PanelContainer:
	var sid := str(station.get("id", ""))
	var s_idx := int(station.get("index", 1))
	var s_name := str(station.get("name", ""))
	var table_id := str(station.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	var table_data := EquipmentCatalog.get_table(table_id)
	var table_name := str(station.get("table_name", table_data.get("name", "")))
	var race_to := int(station.get("race_to", 2))
	var ai_name := str(station.get("ai_persona_name", "球房守擂"))
	var ai_desc := str(station.get("ai_persona_desc", ""))
	var rule_hl := str(station.get("rule_highlight", "抢 %d 局" % race_to))
	var unlocked := bool(station.get("unlocked", false))
	var cleared := bool(station.get("cleared", false))
	var unlock_hint := str(station.get("unlock_hint", ""))
	var wins := int(station.get("wins", 0))

	var opp := OpponentCatalog.get_opponent_for_station(sid)
	var opp_id := str(opp.get("id", ""))
	var opp_display := str(opp.get("display_name", station.get("ai_character_name", "")))
	var opp_short := str(opp.get("short_name", opp_display))
	var opp_title := str(opp.get("title", ""))
	var raw_accent: Variant = opp.get("accent_color", CYAN_ACCENT)
	var opp_accent: Color = (raw_accent as Color) if (raw_accent is Color) else CYAN_ACCENT
	var opp_tags: Array = opp.get("archetype_tags", [])
	var opp_quote := str(opp.get("quote", ""))
	var opp_stats: Dictionary = opp.get("stats", {})

	var vis: Dictionary = table_data.get("visual", {})
	var spec: Dictionary = table_data.get("table_spec_overrides", {})
	var phys: Dictionary = table_data.get("physics_overrides", {})
	var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))
	var mu_nap := float(phys.get("mu_nap", 0.0))
	var cloth_col: Color = vis.get("base", Color(0.14, 0.48, 0.22))

	var bg_col := Color(0.048, 0.076, 0.112, 0.92)
	var bd_col := Color(0.28, 0.56, 0.72, 0.58)
	var bd_w := 1
	if cleared:
		bg_col = Color(0.054, 0.094, 0.088, 0.95)
		bd_col = Color(0.96, 0.78, 0.28, 0.78)
		bd_w = 2
	elif unlocked:
		bg_col = Color(0.054, 0.090, 0.132, 0.95)
		bd_col = Color(opp_accent.r, opp_accent.g, opp_accent.b, 0.76)
		bd_w = 2
	else:
		bg_col = Color(0.036, 0.050, 0.070, 0.76)
		bd_col = Color(0.24, 0.30, 0.36, 0.42)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(0, 126)
	var st := StyleBoxFlat.new()
	st.bg_color = bg_col
	st.border_color = bd_col
	st.set_border_width_all(bd_w)
	st.set_corner_radius_all(11)
	st.content_margin_left = 12
	st.content_margin_right = 12
	st.content_margin_top = 10
	st.content_margin_bottom = 10
	card.add_theme_stylebox_override("panel", st)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)

	# Left: Framed Square Character Portrait (102x102 inside 106x106 bezel)
	var portrait_frame := PanelContainer.new()
	portrait_frame.custom_minimum_size = Vector2(106, 106)
	portrait_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pf_st := StyleBoxFlat.new()
	pf_st.bg_color = Color(0.042, 0.064, 0.098, 0.98)
	pf_st.border_color = opp_accent if unlocked else Color(opp_accent.r * 0.40, opp_accent.g * 0.40, opp_accent.b * 0.40, 0.55)
	pf_st.set_border_width_all(2)
	pf_st.set_corner_radius_all(9)
	pf_st.set_content_margin_all(2)
	portrait_frame.add_theme_stylebox_override("panel", pf_st)
	row.add_child(portrait_frame)

	var portrait_holder := Control.new()
	portrait_holder.custom_minimum_size = Vector2(102, 102)
	portrait_holder.clip_contents = true
	portrait_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_frame.add_child(portrait_holder)

	var fb_bg := ColorRect.new()
	fb_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fb_bg.color = Color(
		lerpf(0.06, opp_accent.r, 0.16),
		lerpf(0.09, opp_accent.g, 0.16),
		lerpf(0.14, opp_accent.b, 0.16),
		1.0
	)
	fb_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_holder.add_child(fb_bg)

	var fb_stripe := ColorRect.new()
	fb_stripe.anchor_left = 0.0
	fb_stripe.anchor_right = 1.0
	fb_stripe.anchor_top = 0.64
	fb_stripe.anchor_bottom = 1.0
	fb_stripe.color = Color(0.02, 0.04, 0.07, 0.52)
	fb_stripe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait_holder.add_child(fb_stripe)

	var initial_char := opp_short.substr(0, 1) if not opp_short.is_empty() else (opp_display.substr(0, 1) if not opp_display.is_empty() else str(s_idx))
	var initial_lbl := _make_label(
		initial_char,
		34,
		opp_accent.lightened(0.18) if unlocked else Color(0.56, 0.64, 0.72)
	)
	initial_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	initial_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	portrait_holder.add_child(initial_lbl)

	var portrait_tex: Texture2D = null
	if not opp_id.is_empty():
		var tex_path := OpponentCatalog.get_expression_texture_path(opp_id, "idle")
		portrait_tex = _load_texture(tex_path)
	if portrait_tex != null:
		initial_lbl.visible = false
		var p_rect := TextureRect.new()
		p_rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		p_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		p_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		p_rect.texture = portrait_tex
		p_rect.modulate = Color.WHITE if unlocked else Color(0.46, 0.50, 0.56)
		p_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		portrait_holder.add_child(p_rect)

	var num_badge := _make_mini_badge(
		"第 %d 站" % s_idx,
		Color(0.04, 0.07, 0.11, 0.90),
		GOLD_ACCENT if unlocked else Color(0.62, 0.68, 0.74)
	)
	num_badge.anchor_left = 0.0
	num_badge.anchor_top = 0.0
	num_badge.anchor_right = 0.0
	num_badge.anchor_bottom = 0.0
	num_badge.offset_left = 3
	num_badge.offset_top = 3
	num_badge.offset_right = 52
	num_badge.offset_bottom = 20
	portrait_holder.add_child(num_badge)

	var mm_badge := _make_mini_badge(
		"%dmm" % corner_mm,
		Color(0.03, 0.05, 0.08, 0.86),
		Color(0.94, 0.97, 1.0) if unlocked else Color(0.62, 0.68, 0.74)
	)
	mm_badge.anchor_left = 1.0
	mm_badge.anchor_top = 1.0
	mm_badge.anchor_right = 1.0
	mm_badge.anchor_bottom = 1.0
	mm_badge.offset_left = -45
	mm_badge.offset_top = -20
	mm_badge.offset_right = -3
	mm_badge.offset_bottom = -3
	portrait_holder.add_child(mm_badge)

	# Middle Column (Expanding)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.alignment = BoxContainer.ALIGNMENT_CENTER
	info.add_theme_constant_override("separation", 4)
	row.add_child(info)

	var row1 := HBoxContainer.new()
	row1.add_theme_constant_override("separation", 7)
	info.add_child(row1)

	var title_lbl := _make_label(
		s_name,
		16,
		Color(0.98, 0.99, 1.0) if unlocked else Color(0.66, 0.72, 0.78)
	)
	row1.add_child(title_lbl)

	var short_tbl := _short_name(table_name)
	var tbl_txt := "%s · %dmm" % [short_tbl, corner_mm]
	if mu_nap > 0.0:
		tbl_txt += " · 顺逆毛"
	var tbl_pill := _make_cloth_table_pill(
		tbl_txt,
		cloth_col if unlocked else cloth_col.darkened(0.45),
		Color(0.80, 0.94, 1.0) if unlocked else Color(0.58, 0.64, 0.70)
	)
	row1.add_child(tbl_pill)

	var race_txt := "单局" if race_to <= 1 else ("抢 %d" % race_to)
	var race_pill := _make_status_pill(
		race_txt,
		Color(0.14, 0.11, 0.04, 0.90) if unlocked else Color(0.10, 0.12, 0.16, 0.85),
		GOLD_ACCENT if unlocked else Color(0.58, 0.64, 0.70)
	)
	row1.add_child(race_pill)

	var row2 := HBoxContainer.new()
	row2.add_theme_constant_override("separation", 6)
	info.add_child(row2)

	var opp_heading := ai_name
	if not opp_display.is_empty():
		opp_heading = ("%s · %s" % [opp_display, opp_title]) if not opp_title.is_empty() else opp_display
	var opp_lbl := _make_label(
		opp_heading,
		13,
		opp_accent.lightened(0.10) if unlocked else opp_accent.lerp(MUTED_FG, 0.62)
	)
	row2.add_child(opp_lbl)

	for tag_var in opp_tags:
		var tag_str := str(tag_var).strip_edges()
		if tag_str.is_empty():
			continue
		var chip_bg := Color(
			lerpf(0.05, opp_accent.r, 0.18),
			lerpf(0.08, opp_accent.g, 0.18),
			lerpf(0.12, opp_accent.b, 0.18),
			0.92
		) if unlocked else Color(0.09, 0.11, 0.15, 0.85)
		var chip_fg := opp_accent.lightened(0.28) if unlocked else Color(0.60, 0.66, 0.74)
		row2.add_child(_make_status_pill(tag_str, chip_bg, chip_fg))

	var quote_text := ("「%s」" % opp_quote) if not opp_quote.is_empty() else ai_desc
	var quote_lbl := _make_label(
		quote_text,
		12,
		Color(0.96, 0.92, 0.80) if unlocked else Color(0.58, 0.64, 0.70)
	)
	quote_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(quote_lbl)

	var sub_line := rule_hl if not rule_hl.is_empty() else ai_desc
	var sub_lbl := _make_label(
		sub_line,
		11,
		Color(0.72, 0.86, 0.94) if unlocked else MUTED_FG
	)
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(sub_lbl)

	var stat_box := _build_stat_meter_box(opp_stats, opp_accent, unlocked)
	row.add_child(stat_box)

	var act := VBoxContainer.new()
	act.custom_minimum_size = Vector2(146, 0)
	act.alignment = BoxContainer.ALIGNMENT_CENTER
	act.add_theme_constant_override("separation", 6)
	row.add_child(act)

	var status_row := HBoxContainer.new()
	status_row.alignment = BoxContainer.ALIGNMENT_CENTER
	status_row.add_theme_constant_override("separation", 5)
	act.add_child(status_row)

	if cleared:
		status_row.add_child(_make_status_pill("★ 已征服", Color(0.10, 0.28, 0.20, 0.96), OK_ACCENT))
		if wins > 0:
			status_row.add_child(_make_label("净胜 %d 场" % wins, 11, GOLD_ACCENT))
	elif unlocked:
		status_row.add_child(_make_status_pill("● 可挑战", Color(0.08, 0.22, 0.30, 0.95), CYAN_ACCENT))
	else:
		status_row.add_child(_make_status_pill("◎ 未解锁", Color(0.14, 0.16, 0.20, 0.88), MUTED_FG))

	if unlocked:
		var btn_text := "▶ 再战" if cleared else "▶ 挑战"
		var btn_col := Color(0.16, 0.50, 0.40) if cleared else Color(0.12, 0.52, 0.74)
		var btn := _make_accent_button(btn_text, btn_col, false, 14)
		btn.custom_minimum_size = Vector2(132, 36)
		btn.pressed.connect(func() -> void: tour_station_selected.emit(sid))
		act.add_child(btn)
	else:
		var lock_btn := _make_accent_button("◎ 未解锁", Color(0.18, 0.21, 0.26), true, 13)
		lock_btn.disabled = true
		lock_btn.custom_minimum_size = Vector2(132, 34)
		act.add_child(lock_btn)
		if not unlock_hint.is_empty():
			var hint_lbl := _make_label(unlock_hint, 10, MUTED_FG)
			hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			hint_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			act.add_child(hint_lbl)

	return card


func _build_stat_meter_box(stats: Dictionary, accent: Color, unlocked: bool) -> PanelContainer:
	var box := _make_panel(
		Color(0.024, 0.038, 0.060, 0.90),
		Color(accent.r, accent.g, accent.b, 0.36) if unlocked else Color(0.22, 0.28, 0.36, 0.36),
		8,
		10,
		7
	)
	box.custom_minimum_size = Vector2(182, 0)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(v)

	var rows := [
		["准度", int(stats.get("accuracy", 75))],
		["进攻", int(stats.get("offense", 75))],
		["走位", int(stats.get("position", 75))],
		["防守", int(stats.get("defense", 75))],
	]
	for item in rows:
		var lbl_txt: String = str(item[0])
		var val: int = clampi(int(item[1]), 0, 100)
		var bar_col := _stat_tier_color(val, unlocked)

		var r := HBoxContainer.new()
		r.add_theme_constant_override("separation", 6)
		r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(r)

		var name_l := _make_label(lbl_txt, 11, Color(0.78, 0.88, 0.96) if unlocked else MUTED_FG)
		name_l.custom_minimum_size = Vector2(26, 0)
		r.add_child(name_l)

		var track := Control.new()
		track.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		track.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		track.custom_minimum_size = Vector2(0, 7)
		track.mouse_filter = Control.MOUSE_FILTER_IGNORE
		r.add_child(track)

		var track_bg := ColorRect.new()
		track_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		track_bg.color = Color(0.10, 0.15, 0.22, 0.95)
		track_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(track_bg)

		var fill := ColorRect.new()
		fill.anchor_left = 0.0
		fill.anchor_top = 0.0
		fill.anchor_bottom = 1.0
		fill.anchor_right = clampf(float(val) / 100.0, 0.0, 1.0)
		fill.offset_left = 0.0
		fill.offset_top = 0.0
		fill.offset_right = 0.0
		fill.offset_bottom = 0.0
		fill.color = bar_col
		fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		track.add_child(fill)

		var val_l := _make_label("%d" % val, 11, bar_col.lightened(0.12) if unlocked else MUTED_FG)
		val_l.custom_minimum_size = Vector2(22, 0)
		val_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		r.add_child(val_l)

	return box


func _stat_tier_color(val: int, unlocked: bool) -> Color:
	var c := Color(0.46, 0.56, 0.68)
	if val >= 90:
		c = GOLD_ACCENT
	elif val >= 85:
		c = CYAN_ACCENT
	elif val >= 60:
		c = OK_ACCENT.lerp(CYAN_ACCENT, 0.28)
	if not unlocked:
		return c.lerp(Color(0.38, 0.44, 0.52), 0.55)
	return c


func _make_cloth_table_pill(text: String, dot_col: Color, fg_col: Color) -> PanelContainer:
	var pill := _make_panel(
		Color(0.06, 0.11, 0.16, 0.92),
		Color(fg_col.r, fg_col.g, fg_col.b, 0.48),
		10,
		8,
		2
	)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 5)
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(h)
	h.add_child(_make_label("●", 10, dot_col.lightened(0.28)))
	h.add_child(_make_label(text, 11, fg_col))
	return pill


func _short_name(full_name: String) -> String:
	var paren := full_name.find(" (")
	return full_name.substr(0, paren) if paren > 0 else full_name


func _rebuild_custom_table_cards() -> void:
	if _custom_table_row == null:
		return
	for ch in _custom_table_row.get_children():
		_custom_table_row.remove_child(ch)
		ch.queue_free()

	for table_data in EquipmentCatalog.get_all_tables():
		if _mobile_ui:
			_custom_table_row.add_child(_build_mobile_custom_table_card(table_data))
		else:
			_custom_table_row.add_child(_build_desktop_custom_table_card(table_data))


func _build_mobile_custom_table_card(table_data: Dictionary) -> Button:
	var tid := str(table_data.get("id", ""))
	var selected := (tid == _custom_table_id)
	var vis: Dictionary = table_data.get("visual", {})
	var spec: Dictionary = table_data.get("table_spec_overrides", {})
	var phys: Dictionary = table_data.get("physics_overrides", {})
	var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))
	var mu_r := float(phys.get("mu_r", 0.015))
	var mu_nap := float(phys.get("mu_nap", 0.0))

	var card := Button.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(210, 246)
	card.focus_mode = Control.FOCUS_NONE
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.pressed.connect(func() -> void:
		_custom_table_id = tid
		_rebuild_custom_table_cards()
		_refresh_custom_controls()
	)

	var normal := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_ELEVATED if selected else MobileUiTheme.BG_CARD,
		MobileUiTheme.NEON_LIME if selected else MobileUiTheme.BORDER_STRONG,
		2 if selected else 1,
		4 if selected else 0,
		4,
		Vector2(4, 4) if selected else Vector2(2, 2)
	)
	normal.set_content_margin_all(0)
	card.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.06)
	card.add_theme_stylebox_override("hover", hover)
	card.add_theme_stylebox_override("pressed", hover)
	card.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_top = 10
	v.offset_right = -10
	v.offset_bottom = -10
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 8)
	card.add_child(v)

	# Clean uncropped cloth preview framed without floating overlap
	var tex_frame := PanelContainer.new()
	tex_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tex_frame.custom_minimum_size = Vector2(0, 140)
	tex_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tf_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID,
		MobileUiTheme.NEON_LIME if selected else MobileUiTheme.BORDER_SUBTLE,
		2 if selected else 1,
		0,
		2,
		Vector2.ZERO
	)
	tf_st.set_content_margin_all(0)
	tex_frame.add_theme_stylebox_override("panel", tf_st)
	v.add_child(tex_frame)

	var tex_holder := Control.new()
	tex_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tex_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tex_holder.clip_contents = true
	tex_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_frame.add_child(tex_holder)

	var fb := ColorRect.new()
	fb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fb.color = vis.get("base", Color(0.14, 0.48, 0.22))
	fb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_holder.add_child(fb)

	var tr := TextureRect.new()
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture = _load_texture(str(vis.get("cloth_tex", "")))
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_holder.add_child(tr)

	# Title row with check icon when selected
	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 6)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(name_row)

	var name_lbl := _make_mobile_label(
		str(table_data.get("name", "")),
		15,
		MobileUiTheme.NEON_LIME if selected else MobileUiTheme.TEXT_PRIMARY,
		MobileUiTheme.get_bold_font()
	)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_row.add_child(name_lbl)

	if selected:
		name_row.add_child(MobileUiTheme.make_icon_rect("check", 16, MobileUiTheme.NEON_LIME))

	# Dedicated clean badge row (zero border overlap)
	var tag_row := HBoxContainer.new()
	tag_row.add_theme_constant_override("separation", 6)
	tag_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(tag_row)

	tag_row.add_child(_make_mobile_chip(
		"%dMM" % corner_mm,
		MobileUiTheme.NEON_LIME if selected else MobileUiTheme.BG_VOID,
		MobileUiTheme.NEON_LIME if selected else MobileUiTheme.BORDER_STRONG,
		MobileUiTheme.TEXT_DARK if selected else MobileUiTheme.TEXT_PRIMARY
	))

	var speed_tag := "标准台速"
	if mu_r <= 0.012:
		speed_tag = "极速快呢"
	elif mu_r >= 0.0175:
		speed_tag = "稳重慢台"
	tag_row.add_child(_make_mobile_chip(
		speed_tag,
		MobileUiTheme.BG_VOID,
		MobileUiTheme.CYBER_CYAN if selected else MobileUiTheme.BORDER_SUBTLE,
		MobileUiTheme.CYBER_CYAN if selected else MobileUiTheme.TEXT_SECONDARY
	))

	if mu_nap > 0.0:
		tag_row.add_child(_make_mobile_chip(
			"顺逆毛",
			Color("2C180C"),
			MobileUiTheme.STREET_ORANGE,
			MobileUiTheme.STREET_ORANGE
		))

	return card


func _build_desktop_custom_table_card(table_data: Dictionary) -> Button:
	var tid := str(table_data.get("id", ""))
	var selected := (tid == _custom_table_id)
	var vis: Dictionary = table_data.get("visual", {})
	var spec: Dictionary = table_data.get("table_spec_overrides", {})
	var phys: Dictionary = table_data.get("physics_overrides", {})
	var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))
	var mu_r := float(phys.get("mu_r", 0.015))
	var mu_nap := float(phys.get("mu_nap", 0.0))

	var card := Button.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(200, 178)
	card.focus_mode = Control.FOCUS_NONE
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.pressed.connect(func() -> void:
		_custom_table_id = tid
		_rebuild_custom_table_cards()
		_refresh_custom_controls()
	)

	var normal := StyleBoxFlat.new()
	if selected:
		normal.bg_color = Color(0.075, 0.132, 0.168, 0.96)
		normal.border_color = GOLD_ACCENT.lerp(CYAN_ACCENT, 0.30)
		normal.set_border_width_all(2)
	else:
		normal.bg_color = Color(0.048, 0.074, 0.108, 0.90)
		normal.border_color = Color(0.24, 0.38, 0.50, 0.46)
		normal.set_border_width_all(1)
	normal.set_corner_radius_all(10)
	card.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.07)
	card.add_theme_stylebox_override("hover", hover)
	card.add_theme_stylebox_override("pressed", hover)

	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_top = 8
	v.offset_right = -10
	v.offset_bottom = -8
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var tex_holder := Control.new()
	tex_holder.custom_minimum_size = Vector2(0, 92)
	tex_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tex_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(tex_holder)

	var fb := ColorRect.new()
	fb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fb.color = vis.get("base", Color(0.14, 0.48, 0.22))
	fb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_holder.add_child(fb)

	var tr := TextureRect.new()
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture = _load_texture(str(vis.get("cloth_tex", "")))
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex_holder.add_child(tr)

	var mm_b := _make_mini_badge("%dmm" % corner_mm, Color(0.03, 0.05, 0.08, 0.85), Color(0.95, 0.98, 1.0))
	mm_b.anchor_left = 0.0
	mm_b.anchor_top = 1.0
	mm_b.anchor_right = 0.0
	mm_b.anchor_bottom = 1.0
	mm_b.offset_left = 4
	mm_b.offset_top = -21
	mm_b.offset_right = 46
	mm_b.offset_bottom = -4
	tex_holder.add_child(mm_b)

	if mu_nap > 0.0:
		var nap_b := _make_mini_badge("顺逆毛", Color(0.32, 0.20, 0.05, 0.92), GOLD_ACCENT)
		nap_b.anchor_left = 1.0
		nap_b.anchor_top = 0.0
		nap_b.anchor_right = 1.0
		nap_b.anchor_bottom = 0.0
		nap_b.offset_left = -52
		nap_b.offset_top = 4
		nap_b.offset_right = -4
		nap_b.offset_bottom = 21
		tex_holder.add_child(nap_b)

	var name_lbl := _make_label(
		str(table_data.get("name", "")),
		14,
		GOLD_ACCENT.lightened(0.25) if selected else Color(0.94, 0.97, 1.0)
	)
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(name_lbl)

	var speed_tag := "标准"
	if mu_r <= 0.012:
		speed_tag = "极速"
	elif mu_r >= 0.0175:
		speed_tag = "偏慢"
	var tag_str := "%s · %dmm" % [speed_tag, corner_mm]
	if mu_nap > 0.0:
		tag_str = "顺逆毛考场 · %dmm" % corner_mm
	var sub_lbl := _make_label(tag_str, 11, CYAN_ACCENT if selected else Color(0.72, 0.84, 0.92))
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(sub_lbl)

	return card


func _refresh_custom_controls() -> void:
	if _mobile_ui:
		var diff_variants := {
			"easy": "lime",
			"medium": "orange",
			"hard": "magenta",
		}
		for opt in DIFF_OPTIONS:
			var k: String = opt[0]
			var btn: Button = _diff_buttons.get(k, null)
			if btn != null:
				MobileUiTheme.style_cta_button(btn, str(diff_variants.get(k, "lime")) if _custom_difficulty == k else "dark", 13)

		for opt in RACE_OPTIONS:
			var r: int = int(opt[0])
			var btn: Button = _race_buttons.get(r, null)
			if btn != null:
				MobileUiTheme.style_cta_button(btn, "lime" if _custom_race_to == r else "dark", 13)

		for opt in TOP_DOWN_OPTIONS:
			var td: bool = bool(opt[0])
			var btn: Button = _top_down_buttons.get(td, null)
			if btn != null:
				var active_v := "cyan" if td else "orange"
				MobileUiTheme.style_cta_button(btn, active_v if _custom_allow_top_down == td else "dark", 13)

		if _mobile_custom_pills_row != null:
			for ch in _mobile_custom_pills_row.get_children():
				_mobile_custom_pills_row.remove_child(ch)
				ch.queue_free()
			var t_data := EquipmentCatalog.get_table(_custom_table_id)
			var t_name := str(t_data.get("name", ""))
			var d_name := "进阶"
			for opt in DIFF_OPTIONS:
				if opt[0] == _custom_difficulty:
					d_name = str(opt[1])
					break
			var r_name := "单局" if _custom_race_to == 1 else ("抢 %d 局" % _custom_race_to)
			var td_name := "允许俯视" if _custom_allow_top_down else "禁俯视"
			_mobile_custom_pills_row.add_child(MobileUiTheme.make_badge_pill(t_name, MobileUiTheme.BG_ELEVATED, MobileUiTheme.TEXT_PRIMARY, "table"))
			_mobile_custom_pills_row.add_child(MobileUiTheme.make_badge_pill(d_name + " AI", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY, "bolt"))
			_mobile_custom_pills_row.add_child(MobileUiTheme.make_badge_pill(r_name, MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK, "trophy"))
			_mobile_custom_pills_row.add_child(MobileUiTheme.make_badge_pill(
				td_name,
				MobileUiTheme.CYBER_CYAN if _custom_allow_top_down else MobileUiTheme.HOT_MAGENTA,
				MobileUiTheme.TEXT_DARK if _custom_allow_top_down else MobileUiTheme.TEXT_PRIMARY,
				"cam_top"
			))
		return

	for opt in DIFF_OPTIONS:
		var k: String = opt[0]
		var col: Color = opt[3]
		var btn: Button = _diff_buttons.get(k, null)
		if btn != null:
			_style_chip_button(btn, _custom_difficulty == k, col)

	for opt in RACE_OPTIONS:
		var r: int = int(opt[0])
		var btn: Button = _race_buttons.get(r, null)
		if btn != null:
			_style_chip_button(btn, _custom_race_to == r, Color(0.14, 0.44, 0.62))

	for opt in TOP_DOWN_OPTIONS:
		var td: bool = bool(opt[0])
		var btn: Button = _top_down_buttons.get(td, null)
		if btn != null:
			var col := Color(0.14, 0.50, 0.40) if td else Color(0.56, 0.34, 0.14)
			_style_chip_button(btn, _custom_allow_top_down == td, col)

	if _custom_summary_lbl != null:
		var t_name := str(EquipmentCatalog.get_table(_custom_table_id).get("name", ""))
		var d_name := "进阶"
		for opt in DIFF_OPTIONS:
			if opt[0] == _custom_difficulty:
				d_name = str(opt[1])
				break
		var r_name := "单局" if _custom_race_to == 1 else ("抢 %d 局" % _custom_race_to)
		var td_name := "允许俯视" if _custom_allow_top_down else "禁用俯视（拟真）"
		_custom_summary_lbl.text = "当前配置：%s · %s AI · %s · %s" % [t_name, d_name, r_name, td_name]


func _on_custom_confirm_pressed() -> void:
	custom_pve_selected.emit({
		"table_id": _custom_table_id,
		"difficulty": _custom_difficulty,
		"race_to": _custom_race_to,
		"allow_top_down": _custom_allow_top_down,
	})


func _style_chip_button(btn: Button, active: bool, accent: Color) -> void:
	var st := StyleBoxFlat.new()
	if active:
		st.bg_color = accent
		st.border_color = GOLD_ACCENT
		st.set_border_width_all(2)
		btn.add_theme_color_override("font_color", Color(1.0, 0.99, 0.95))
	else:
		st.bg_color = Color(0.068, 0.100, 0.142, 0.88)
		st.border_color = Color(0.24, 0.38, 0.48, 0.48)
		st.set_border_width_all(1)
		btn.add_theme_color_override("font_color", Color(0.76, 0.86, 0.94))
	st.set_corner_radius_all(8)
	st.content_margin_left = 8
	st.content_margin_right = 8
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.10)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)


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
		if _root_vbox != null:
			_root_vbox.add_theme_constant_override("separation", 8 if vp_sz.y < 680.0 else 10)
		return
	var mw := clampf(vp_sz.x - 56.0, 520.0, 1180.0)
	var mh := clampf(vp_sz.y - 36.0, 360.0, 680.0)
	_modal.custom_minimum_size = Vector2(mw, mh)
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


func _make_compact_skew_tag(text: String, bg: Color, fg: Color, icon_name: String = "") -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var border_col := bg.lightened(0.26) if bg.get_luminance() < 0.45 else MobileUiTheme.TEXT_DARK
	var sb := MobileUiTheme.make_skew_tag_style(bg, border_col)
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
		var tex := MobileUiTheme.get_icon(icon_name)
		if tex != null:
			hb.add_child(MobileUiTheme.make_icon_rect(icon_name, 12, fg))

	hb.add_child(_make_mobile_label(
		MobileUiTheme.sanitize_mobile_text(text),
		11,
		fg,
		MobileUiTheme.get_bold_font()
	))
	return pc


func _make_mobile_centered_icon_button(icon_name: String, label_text: String, font_size: int, icon_px: int) -> Button:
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
	var ic := MobileUiTheme.make_icon_rect(icon_name, icon_px, MobileUiTheme.TEXT_PRIMARY)
	ic.name = "BtnIcon"
	hb.add_child(ic)
	var lbl := _make_mobile_label(label_text, font_size, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_bold_font())
	lbl.name = "BtnLabel"
	hb.add_child(lbl)
	return btn


func _make_mobile_centered_cta_button(icon_name: String, label_text: String, variant: String, font_size: int, icon_px: int) -> Button:
	var btn := _make_mobile_centered_icon_button(icon_name, label_text, font_size, icon_px)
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


func _tint_centered_button(btn: Button, col: Color) -> void:
	var row := btn.get_node_or_null("CenteredRow")
	if row == null:
		return
	var ic := row.get_node_or_null("BtnIcon") as TextureRect
	if ic != null:
		ic.modulate = col
	var lbl := row.get_node_or_null("BtnLabel") as Label
	if lbl != null:
		lbl.add_theme_color_override("font_color", col)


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


func _make_status_pill(text: String, bg_col: Color, fg_col: Color) -> PanelContainer:
	var pill := _make_panel(bg_col, Color(fg_col.r, fg_col.g, fg_col.b, 0.72), 10, 8, 2)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.add_child(_make_label(text, 11, fg_col))
	return pill


func _make_mini_badge(text: String, bg_col: Color, fg_col: Color) -> PanelContainer:
	var pill := _make_panel(bg_col, Color(fg_col.r, fg_col.g, fg_col.b, 0.48), 5, 5, 1)
	pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := _make_label(text, 10, fg_col)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	pill.add_child(lbl)
	return pill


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
	return btn
