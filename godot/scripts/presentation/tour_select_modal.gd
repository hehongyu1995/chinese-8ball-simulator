class_name TourSelectModal
extends CanvasLayer

## Dark-glass responsive modal for selecting either a 5-station Chinese 8-Ball
## Tour Challenge ("球房踢馆") or configuring a Custom PVE Match ("自由约战").
## Reuses EquipmentCatalog & UiFont; receives pre-assembled station view dicts
## so it stays decoupled from tour/rules implementation files.
## Strictly zero Emoji; uses only bundled NotoSansSC safe symbols.

signal tour_station_selected(station_id: String)
signal custom_pve_selected(config: Dictionary)
signal closed()

const GOLD_ACCENT := Color(1.0, 0.82, 0.30)
const CYAN_ACCENT := Color(0.26, 0.86, 1.0)
const OK_ACCENT := Color(0.36, 0.96, 0.72)
const AMBER_WARN := Color(1.0, 0.76, 0.32)
const MUTED_FG := Color(0.56, 0.66, 0.76)

const TAB_LABELS: Array[String] = [
	"◆ 球房踢馆 (5站)",
	"◆ 自由约战 (自定义)",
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
var _root: Control = null
var _modal: PanelContainer = null
var _root_vbox: VBoxContainer = null

var _progress_lbl: Label = null
var _tab_buttons: Array[Button] = []
var _tour_page: Control = null
var _tour_scroll: ScrollContainer = null
var _tour_list: VBoxContainer = null
var _custom_page: Control = null
var _custom_table_row: HBoxContainer = null
var _diff_buttons: Dictionary = {}
var _race_buttons: Dictionary = {}
var _top_down_buttons: Dictionary = {}
var _custom_summary_lbl: Label = null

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
	_progress_lbl.text = "已通关 %d / %d 站" % [cleared, total]


func _refresh_tabs() -> void:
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
		var empty_lbl := _make_label("暂无踢馆站点数据", 15, MUTED_FG)
		empty_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_lbl.custom_minimum_size = Vector2(0, 120)
		empty_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_tour_list.add_child(empty_lbl)
		return

	for s_var in _stations_view:
		if not (s_var is Dictionary):
			continue
		_tour_list.add_child(_build_station_card(s_var as Dictionary))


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

	# Sleek accent fallback backdrop + centered character initial (for headless / pre-bake)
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

	# Row 1: Station Name + Table Pill (with cloth dot) + Race Pill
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

	# Row 2: Opponent Name & Title (accent colored) + Archetype Style Chips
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

	# Row 3: Signature Quote
	var quote_text := ("「%s」" % opp_quote) if not opp_quote.is_empty() else ai_desc
	var quote_lbl := _make_label(
		quote_text,
		12,
		Color(0.96, 0.92, 0.80) if unlocked else Color(0.58, 0.64, 0.70)
	)
	quote_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(quote_lbl)

	# Row 4: Concise rule highlight / persona bio
	var sub_line := rule_hl if not rule_hl.is_empty() else ai_desc
	var sub_lbl := _make_label(
		sub_line,
		11,
		Color(0.72, 0.86, 0.94) if unlocked else MUTED_FG
	)
	sub_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info.add_child(sub_lbl)

	# Center-Right Column: Clean 4-Bar Character Attribute Meter Box (182px)
	var stat_box := _build_stat_meter_box(opp_stats, opp_accent, unlocked)
	row.add_child(stat_box)

	# Right Column (146px): Status pill + Action button + Unlock hint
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

		_custom_table_row.add_child(card)


func _refresh_custom_controls() -> void:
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
	var mw := clampf(vp_sz.x - 56.0, 520.0, 1180.0)
	var mh := clampf(vp_sz.y - 36.0, 360.0, 680.0)
	_modal.custom_minimum_size = Vector2(mw, mh)
	if _root_vbox != null:
		_root_vbox.add_theme_constant_override("separation", 8 if vp_sz.y < 760.0 else 10)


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
