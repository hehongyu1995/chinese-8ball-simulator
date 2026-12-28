class_name GhostSelectModal
extends CanvasLayer

## Dark-glass responsive modal for Playing the Ghost ("幽灵清台大厅").
## Three tabs:
##   Tab 0: Certified Ghost Ladder (3 / 4 / 5 / 6 / 8 / 10 balls, Race to 3)
##   Tab 1: Local Daily Ghost Challenge (Dual track: First Run & Best Score)
##   Tab 2: Ghost Practice (2-10 balls free selection + retry last failed rack)
## Purely data-driven via open_modal(modal_data); strictly zero Emoji.

signal certified_start_requested(cfg: Dictionary)
signal daily_first_start_requested(daily_id: String, resume: bool)
signal daily_first_abandon_requested(daily_id: String)
signal daily_best_start_requested(daily_id: String)
signal practice_start_requested(cfg: Dictionary)
signal closed()

const GOLD_ACCENT := Color(1.0, 0.82, 0.30)
const CYAN_ACCENT := Color(0.26, 0.86, 1.0)
const OK_ACCENT := Color(0.36, 0.96, 0.72)
const AMBER_WARN := Color(1.0, 0.74, 0.30)
const ERR_ACCENT := Color(1.0, 0.46, 0.44)
const MUTED_FG := Color(0.56, 0.66, 0.76)

const TAB_LABELS: Array[String] = [
	"◆ 幽灵认证",
	"◆ 每日幽灵",
	"◆ 幽灵练习",
]

const CERTIFIED_BALL_COUNTS: Array[int] = [3, 4, 5, 6, 8, 10]
const PRACTICE_BALL_COUNTS: Array[int] = [2, 3, 4, 5, 6, 7, 8, 9, 10]

const DEFAULT_TIER_TAGS := {
	3: "L2 替代路径",
	4: "L3 需星牌+",
	5: "L4 需快呢+",
	6: "L5 需绒呢+准星",
	8: "荣誉：幽灵终结者",
	10: "荣誉：十球清台大师",
}

const TABLE_ELIGIBILITY_HINTS := {
	"club_casual": "入门/3球",
	"xingpai_pro": "L3 星牌+",
	"joy_fast": "L4 快呢+",
	"vintage_nap": "L5 紧袋+",
}

const TABLE_SHORT_NAMES := {
	"club_casual": "休闲",
	"xingpai_pro": "星牌",
	"joy_fast": "快呢",
	"vintage_nap": "绒呢",
}

var _ui_font: Font = null
var _root: Control = null
var _modal: PanelContainer = null
var _root_vbox: VBoxContainer = null

var _hdr_badge_lbl: Label = null
var _tab_buttons: Array[Button] = []

# Tab 0: Certified
var _cert_page: Control = null
var _cert_table_row: HBoxContainer = null
var _cert_aim_toggle_btn: Button = null
var _cert_tiers_grid: GridContainer = null
var _cert_summary_lbl: Label = null
var _cert_rule_lbl: Label = null

# Tab 1: Daily
var _daily_page: Control = null
var _daily_banner_box: PanelContainer = null
var _daily_tracks_row: HBoxContainer = null

# Tab 2: Practice
var _practice_page: Control = null
var _practice_balls_grid: GridContainer = null
var _practice_tables_grid: GridContainer = null
var _practice_failed_card: PanelContainer = null
var _practice_failed_lbl: Label = null
var _practice_summary_lbl: Label = null

var _modal_data: Dictionary = {}
var _active_tab: int = 0
var _selected_cert_table_id: String = EquipmentCatalog.DEFAULT_TABLE_ID
var _selected_cert_balls: int = 3
var _force_pro_none: bool = false

var _practice_ball_count: int = 4
var _practice_table_id: String = EquipmentCatalog.DEFAULT_TABLE_ID

var _tex_cache: Dictionary = {}


func _init() -> void:
	layer = 29


func _ready() -> void:
	_ui_font = UiFont.get_font()
	_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	_refresh_all()
	_root.visible = false


func open_modal(modal_data: Dictionary, initial_tab: int = -1) -> void:
	if _root == null:
		return
	_modal_data = modal_data.duplicate(true)
	var def_table := str(_modal_data.get("default_table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	if EquipmentCatalog.is_valid_table_id(def_table):
		_selected_cert_table_id = def_table
		_practice_table_id = def_table
	var def_balls := int(_modal_data.get("default_ball_count", 0))
	if CERTIFIED_BALL_COUNTS.has(def_balls):
		_selected_cert_balls = def_balls
	var def_prac_balls := int(_modal_data.get("default_practice_balls", 0))
	if PRACTICE_BALL_COUNTS.has(def_prac_balls):
		_practice_ball_count = def_prac_balls
	_force_pro_none = bool(_modal_data.get("force_pro_none", false))
	var req_tab := initial_tab if initial_tab >= 0 else int(_modal_data.get("initial_tab", 0))
	_active_tab = clampi(req_tab, 0, TAB_LABELS.size() - 1)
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
		if _cert_page != null:
			_cert_page.visible = (_active_tab == 0)
		if _daily_page != null:
			_daily_page.visible = (_active_tab == 1)
		if _practice_page != null:
			_practice_page.visible = (_active_tab == 2)


const RULE_CERTIFIED_TEXT := "◆ 玩法规则：首杆摆自由球，必须一杆连续清完台面全部球（最后收黑八）才赢本局；任一杆未进或犯规即判幽灵胜 1 局，抢 3 局决胜。"
const RULE_PRACTICE_TEXT := "◆ 练习规则：首杆摆自由球，目标是连续清光台面全部球；断杆后可选择「继续打完残局」或重新开局，不计认证。"

static func get_all_static_ui_strings() -> Array[String]:
	var strings: Array[String] = [
		"◆ 幽灵清台大厅",
		RULE_CERTIFIED_TEXT,
		RULE_PRACTICE_TEXT,
		"关闭 (Esc)",
		"◆ 幽灵认证",
		"◆ 每日幽灵",
		"◆ 幽灵练习",
		"最高认证：未认证",
		"◆ 选择球台与冲段资格",
		"瞄准规则",
		"☆ 职业盲打冲荣誉（关）",
		"★ 职业盲打冲荣誉（开）",
		"◆ 阶梯认证挑战（抢 3 局）",
		"★ 已认证",
		"未认证",
		"已通球台：暂无",
		"暂无挑战记录",
		"当前配置：",
		"自由复练",
		"· 规则：抢 3 局 · 仅首杆自由球 · 断杆即失 1 局 · 战前可换杆",
		"▶ 战前选杆并开战",
		"L2 替代路径",
		"L3 需星牌+",
		"L4 需快呢+",
		"L5 需绒呢+准星",
		"荣誉：幽灵终结者",
		"荣誉：十球清台大师",
		"入门/3球",
		"L3 星牌+",
		"L4 快呢+",
		"L5 紧袋+",
		"休闲",
		"星牌",
		"快呢",
		"绒呢",
		"◆ 本地每日挑战 · 固定确定性球局（离线可玩）",
		"种子版本：v1 · 固定球阵 · 公平对比",
		"今日首战",
		"唯一正式首战 · 计连胜与神球金银铜",
		"待开战",
		"进行中（可续战",
		"首战已通关",
		"首战已折戟",
		"已放弃首战",
		"首战连胜天数",
		"累计通关天数",
		"首战最高清球",
		"▶ 开始今日首战",
		"▶ 继续今日首战",
		"放弃首战",
		"今日首战已结算",
		"今日最佳",
		"自由复练刷新个人记录 · 不重复发首战奖励",
		"今日最佳比分",
		"今日最高清球",
		"今日挑战次数",
		"▶ 冲刺今日最佳",
		"· 建议先打今日首战，再刷最佳记录",
		"◆ 选择目标球数",
		"◆ 选择练习球台",
		"◆ 幽灵练习规则说明",
		"· 单局自由练 · 断杆后可选择继续打完残局",
		"· 神球仅点亮已发现图鉴，不计正式认证与连胜",
		"· 可自由搭配 2 至 10 球与任意球台，针对性打磨走位",
		"◆ 残局复盘直达",
		"▶ 重练上次失败认证局",
		"▶ 开始幽灵练习",
		"几何准星",
		"视线辅助",
		"职业盲打",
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


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "GhostSelectModalRoot"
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
	_modal.name = "GhostSelectModalPanel"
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

	hdr.add_child(_make_label("◆ 幽灵清台大厅", 21, Color(0.98, 0.99, 1.0)))

	var pill := _make_panel(
		Color(0.088, 0.082, 0.042, 0.92),
		Color(0.98, 0.78, 0.30, 0.62),
		12,
		12,
		4
	)
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_hdr_badge_lbl = _make_label("最高认证：未认证", 13, GOLD_ACCENT)
	pill.add_child(_hdr_badge_lbl)
	hdr.add_child(pill)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(hdr_sp)

	var close_btn := _make_accent_button("关闭 (Esc)", Color(0.20, 0.25, 0.32), false, 14)
	close_btn.custom_minimum_size = Vector2(104, 36)
	close_btn.pressed.connect(close_modal)
	hdr.add_child(close_btn)

	# 3 Tabs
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

	# Body frame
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

	_build_certified_page(body_stack)
	_build_daily_page(body_stack)
	_build_practice_page(body_stack)


func _build_certified_page(parent: Control) -> void:
	_cert_page = VBoxContainer.new()
	_cert_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_cert_page as VBoxContainer).add_theme_constant_override("separation", 8)
	parent.add_child(_cert_page)

	_cert_page.add_child(_make_rule_hint_banner(RULE_CERTIFIED_TEXT, GOLD_ACCENT))

	# Top compact selector bar: 4 tables + pro_none toggle
	var top_bar := _make_panel(
		Color(0.036, 0.058, 0.088, 0.90),
		Color(0.24, 0.44, 0.58, 0.48),
		10,
		10,
		8
	)
	_cert_page.add_child(top_bar)

	var top_h := HBoxContainer.new()
	top_h.add_theme_constant_override("separation", 10)
	top_bar.add_child(top_h)

	var tbl_col := VBoxContainer.new()
	tbl_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tbl_col.add_theme_constant_override("separation", 5)
	top_h.add_child(tbl_col)
	tbl_col.add_child(_make_label("◆ 选择球台与冲段资格", 12, GOLD_ACCENT))

	_cert_table_row = HBoxContainer.new()
	_cert_table_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cert_table_row.add_theme_constant_override("separation", 8)
	tbl_col.add_child(_cert_table_row)

	var aim_col := VBoxContainer.new()
	aim_col.custom_minimum_size = Vector2(216, 0)
	aim_col.alignment = BoxContainer.ALIGNMENT_CENTER
	aim_col.add_theme_constant_override("separation", 5)
	top_h.add_child(aim_col)
	aim_col.add_child(_make_label("瞄准规则", 12, CYAN_ACCENT))

	_cert_aim_toggle_btn = _make_base_button("☆ 职业盲打冲荣誉（关）", 12)
	_cert_aim_toggle_btn.custom_minimum_size = Vector2(216, 46)
	_cert_aim_toggle_btn.pressed.connect(func() -> void:
		_force_pro_none = not _force_pro_none
		_refresh_cert_controls()
	)
	aim_col.add_child(_cert_aim_toggle_btn)

	# Main 3x2 Certified Tier Cards
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_cert_page.add_child(scroll)

	var grid_v := VBoxContainer.new()
	grid_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_v.add_theme_constant_override("separation", 6)
	scroll.add_child(grid_v)

	grid_v.add_child(_make_label("◆ 阶梯认证挑战（抢 3 局）", 13, CYAN_ACCENT))

	_cert_tiers_grid = GridContainer.new()
	_cert_tiers_grid.columns = 3
	_cert_tiers_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cert_tiers_grid.add_theme_constant_override("h_separation", 10)
	_cert_tiers_grid.add_theme_constant_override("v_separation", 10)
	grid_v.add_child(_cert_tiers_grid)

	# Footer action bar
	var footer_panel := _make_panel(
		Color(0.032, 0.054, 0.082, 0.94),
		Color(0.28, 0.52, 0.66, 0.48),
		10,
		14,
		9
	)
	_cert_page.add_child(footer_panel)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	footer_panel.add_child(footer)

	var sum_v := VBoxContainer.new()
	sum_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sum_v.alignment = BoxContainer.ALIGNMENT_CENTER
	sum_v.add_theme_constant_override("separation", 2)
	footer.add_child(sum_v)

	_cert_summary_lbl = _make_label("", 14, Color(0.86, 0.96, 1.0))
	_cert_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sum_v.add_child(_cert_summary_lbl)

	_cert_rule_lbl = _make_label("· 规则：抢 3 局 · 仅首杆自由球 · 断杆即失 1 局 · 战前可换杆", 11, MUTED_FG)
	_cert_rule_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	sum_v.add_child(_cert_rule_lbl)

	var start_btn := _make_accent_button("▶ 战前选杆并开战", Color(0.14, 0.56, 0.42), false, 15)
	start_btn.custom_minimum_size = Vector2(210, 42)
	start_btn.pressed.connect(_on_cert_start_pressed)
	footer.add_child(start_btn)


func _build_daily_page(parent: Control) -> void:
	_daily_page = VBoxContainer.new()
	_daily_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_daily_page as VBoxContainer).add_theme_constant_override("separation", 10)
	parent.add_child(_daily_page)

	_daily_page.add_child(_make_rule_hint_banner(RULE_CERTIFIED_TEXT, GOLD_ACCENT))

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_daily_page.add_child(scroll)

	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 12)
	scroll.add_child(content)

	_daily_banner_box = _make_panel(
		Color(0.050, 0.082, 0.118, 0.94),
		Color(0.96, 0.78, 0.30, 0.68),
		11,
		14,
		12
	)
	content.add_child(_daily_banner_box)

	_daily_tracks_row = HBoxContainer.new()
	_daily_tracks_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_daily_tracks_row.add_theme_constant_override("separation", 14)
	content.add_child(_daily_tracks_row)


func _build_practice_page(parent: Control) -> void:
	_practice_page = VBoxContainer.new()
	_practice_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_practice_page as VBoxContainer).add_theme_constant_override("separation", 10)
	parent.add_child(_practice_page)

	_practice_page.add_child(_make_rule_hint_banner(RULE_PRACTICE_TEXT, CYAN_ACCENT))

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_practice_page.add_child(scroll)

	var cols := HBoxContainer.new()
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 14)
	scroll.add_child(cols)

	# Left column (60%): ball count + 4 table cards
	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.size_flags_stretch_ratio = 1.45
	left_col.add_theme_constant_override("separation", 10)
	cols.add_child(left_col)

	var balls_panel := _make_panel(
		Color(0.036, 0.058, 0.088, 0.90),
		Color(0.24, 0.44, 0.58, 0.48),
		10,
		12,
		10
	)
	left_col.add_child(balls_panel)
	var bv := VBoxContainer.new()
	bv.add_theme_constant_override("separation", 8)
	balls_panel.add_child(bv)
	bv.add_child(_make_label("◆ 选择目标球数", 14, GOLD_ACCENT))
	_practice_balls_grid = GridContainer.new()
	_practice_balls_grid.columns = 5
	_practice_balls_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_practice_balls_grid.add_theme_constant_override("h_separation", 8)
	_practice_balls_grid.add_theme_constant_override("v_separation", 8)
	bv.add_child(_practice_balls_grid)

	var tables_panel := _make_panel(
		Color(0.036, 0.058, 0.088, 0.90),
		Color(0.24, 0.44, 0.58, 0.48),
		10,
		12,
		10
	)
	left_col.add_child(tables_panel)
	var tv := VBoxContainer.new()
	tv.add_theme_constant_override("separation", 8)
	tables_panel.add_child(tv)
	tv.add_child(_make_label("◆ 选择练习球台", 14, CYAN_ACCENT))
	_practice_tables_grid = GridContainer.new()
	_practice_tables_grid.columns = 2
	_practice_tables_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_practice_tables_grid.add_theme_constant_override("h_separation", 10)
	_practice_tables_grid.add_theme_constant_override("v_separation", 10)
	tv.add_child(_practice_tables_grid)

	# Right column (40%): rule description + optional retry failed + start button
	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.size_flags_stretch_ratio = 1.0
	right_col.add_theme_constant_override("separation", 12)
	cols.add_child(right_col)

	var info_panel := _make_panel(
		Color(0.042, 0.072, 0.106, 0.92),
		Color(0.28, 0.56, 0.72, 0.56),
		10,
		14,
		12
	)
	right_col.add_child(info_panel)
	var iv := VBoxContainer.new()
	iv.add_theme_constant_override("separation", 7)
	info_panel.add_child(iv)
	iv.add_child(_make_label("◆ 幽灵练习规则说明", 15, GOLD_ACCENT))
	var r1 := _make_label("· 单局自由练 · 断杆后可选择继续打完残局", 13, Color(0.86, 0.94, 0.98))
	r1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(r1)
	var r2 := _make_label("· 神球仅点亮已发现图鉴，不计正式认证与连胜", 13, Color(0.86, 0.94, 0.98))
	r2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(r2)
	var r3 := _make_label("· 可自由搭配 2 至 10 球与任意球台，针对性打磨走位", 13, Color(0.76, 0.88, 0.95))
	r3.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	iv.add_child(r3)

	_practice_failed_card = _make_panel(
		Color(0.110, 0.080, 0.036, 0.94),
		GOLD_ACCENT,
		10,
		14,
		12
	)
	var fc_st := _practice_failed_card.get_theme_stylebox("panel") as StyleBoxFlat
	if fc_st != null:
		fc_st.set_border_width_all(2)
	right_col.add_child(_practice_failed_card)
	var fv := VBoxContainer.new()
	fv.add_theme_constant_override("separation", 8)
	_practice_failed_card.add_child(fv)
	fv.add_child(_make_label("◆ 残局复盘直达", 14, GOLD_ACCENT))
	_practice_failed_lbl = _make_label("", 13, Color(0.98, 0.94, 0.82))
	_practice_failed_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fv.add_child(_practice_failed_lbl)
	var retry_btn := _make_accent_button("▶ 重练上次失败认证局", Color(0.66, 0.44, 0.12), false, 14)
	retry_btn.custom_minimum_size = Vector2(0, 40)
	retry_btn.pressed.connect(func() -> void:
		var failed_balls := int(_modal_data.get("last_failed_ball_count", _practice_ball_count))
		var failed_tbl := str(_modal_data.get("last_failed_table_id", _practice_table_id))
		if not EquipmentCatalog.is_valid_table_id(failed_tbl):
			failed_tbl = _practice_table_id
		practice_start_requested.emit({
			"ball_count": clampi(failed_balls, 2, 10),
			"table_id": failed_tbl,
			"use_last_failed": true,
		})
	)
	fv.add_child(retry_btn)

	var p_sp := Control.new()
	p_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_col.add_child(p_sp)

	var action_panel := _make_panel(
		Color(0.034, 0.056, 0.086, 0.94),
		Color(0.28, 0.56, 0.68, 0.52),
		10,
		14,
		12
	)
	right_col.add_child(action_panel)
	var av := VBoxContainer.new()
	av.add_theme_constant_override("separation", 8)
	action_panel.add_child(av)
	_practice_summary_lbl = _make_label("", 13, Color(0.84, 0.95, 1.0))
	_practice_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	av.add_child(_practice_summary_lbl)
	var p_start_btn := _make_accent_button("▶ 开始幽灵练习", Color(0.14, 0.56, 0.42), false, 15)
	p_start_btn.custom_minimum_size = Vector2(0, 44)
	p_start_btn.pressed.connect(func() -> void:
		practice_start_requested.emit({
			"ball_count": _practice_ball_count,
			"table_id": _practice_table_id,
			"use_last_failed": false,
		})
	)
	av.add_child(p_start_btn)


func _refresh_all() -> void:
	_refresh_header_badge()
	_refresh_tabs()
	_rebuild_cert_tables()
	_rebuild_cert_tiers()
	_refresh_cert_controls()
	_rebuild_daily_page()
	_rebuild_practice_controls()
	if _cert_page != null:
		_cert_page.visible = (_active_tab == 0)
	if _daily_page != null:
		_daily_page.visible = (_active_tab == 1)
	if _practice_page != null:
		_practice_page.visible = (_active_tab == 2)


func _refresh_header_badge() -> void:
	if _hdr_badge_lbl == null:
		return
	var max_cert := int(_modal_data.get("max_certified_balls", 0))
	if max_cert <= 0:
		for bc in CERTIFIED_BALL_COUNTS:
			var t := _find_tier_data(bc)
			if bool(t.get("certified", false)):
				max_cert = maxi(max_cert, bc)
	if max_cert > 0:
		_hdr_badge_lbl.text = "最高认证：%d 球" % max_cert
	else:
		_hdr_badge_lbl.text = "最高认证：未认证"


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


func _rebuild_cert_tables() -> void:
	if _cert_table_row == null:
		return
	for ch in _cert_table_row.get_children():
		_cert_table_row.remove_child(ch)
		ch.queue_free()

	for table_data in EquipmentCatalog.get_all_tables():
		var tid := str(table_data.get("id", ""))
		var selected := (tid == _selected_cert_table_id)
		var vis: Dictionary = table_data.get("visual", {})
		var spec: Dictionary = table_data.get("table_spec_overrides", {})
		var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))
		var short_name := str(TABLE_SHORT_NAMES.get(tid, table_data.get("name", "")))
		var elig_txt := str(TABLE_ELIGIBILITY_HINTS.get(tid, ""))

		var card := Button.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 50)
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.pressed.connect(func() -> void:
			_selected_cert_table_id = tid
			_rebuild_cert_tables()
			_refresh_cert_controls()
		)

		var st := StyleBoxFlat.new()
		if selected:
			st.bg_color = Color(0.082, 0.148, 0.188, 0.96)
			st.border_color = GOLD_ACCENT
			st.set_border_width_all(2)
		else:
			st.bg_color = Color(0.048, 0.074, 0.108, 0.90)
			st.border_color = Color(0.24, 0.38, 0.50, 0.46)
			st.set_border_width_all(1)
		st.set_corner_radius_all(8)
		card.add_theme_stylebox_override("normal", st)
		var hv := st.duplicate() as StyleBoxFlat
		hv.bg_color = st.bg_color.lightened(0.08)
		card.add_theme_stylebox_override("hover", hv)
		card.add_theme_stylebox_override("pressed", hv)

		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 8
		h.offset_top = 6
		h.offset_right = -8
		h.offset_bottom = -6
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_theme_constant_override("separation", 8)
		card.add_child(h)

		var thumb := _make_cloth_thumb(vis, Vector2(58, 30), false)
		thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(thumb)

		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 1)
		h.add_child(v)

		var top_l := _make_label(
			"%s · %dmm" % [short_name, corner_mm],
			12,
			GOLD_ACCENT.lightened(0.22) if selected else Color(0.92, 0.96, 1.0)
		)
		top_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(top_l)

		var sub_l := _make_label(elig_txt, 10, CYAN_ACCENT if selected else MUTED_FG)
		sub_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(sub_l)

		_cert_table_row.add_child(card)


func _rebuild_cert_tiers() -> void:
	if _cert_tiers_grid == null:
		return
	for ch in _cert_tiers_grid.get_children():
		_cert_tiers_grid.remove_child(ch)
		ch.queue_free()

	for bc in CERTIFIED_BALL_COUNTS:
		var t := _find_tier_data(bc)
		var selected := (bc == _selected_cert_balls)
		var certified := bool(t.get("certified", false))
		var tag_txt := str(t.get("rank_tag", t.get("tag", DEFAULT_TIER_TAGS.get(bc, ""))))

		var card := Button.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 148)
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		var cap_bc := bc
		card.pressed.connect(func() -> void:
			_selected_cert_balls = cap_bc
			_rebuild_cert_tiers()
			_refresh_cert_controls()
		)

		var bg_col := Color(0.056, 0.104, 0.094, 0.94) if certified else Color(0.048, 0.076, 0.112, 0.92)
		var bd_col := Color(0.28, 0.56, 0.72, 0.54)
		var bd_w := 1
		if selected:
			bg_col = bg_col.lightened(0.05)
			bd_col = GOLD_ACCENT.lerp(CYAN_ACCENT, 0.25)
			bd_w = 2
		elif certified:
			bd_col = Color(0.96, 0.78, 0.28, 0.68)
			bd_w = 2

		var st := StyleBoxFlat.new()
		st.bg_color = bg_col
		st.border_color = bd_col
		st.set_border_width_all(bd_w)
		st.set_corner_radius_all(11)
		card.add_theme_stylebox_override("normal", st)
		var hv := st.duplicate() as StyleBoxFlat
		hv.bg_color = bg_col.lightened(0.07)
		card.add_theme_stylebox_override("hover", hv)
		card.add_theme_stylebox_override("pressed", hv)

		var v := VBoxContainer.new()
		v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		v.offset_left = 14
		v.offset_top = 11
		v.offset_right = -14
		v.offset_bottom = -11
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 6)
		card.add_child(v)

		var top_r := HBoxContainer.new()
		top_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_r.add_theme_constant_override("separation", 8)
		v.add_child(top_r)

		var title_lbl := _make_label(
			"%d 球幽灵" % bc,
			19,
			GOLD_ACCENT.lightened(0.2) if selected else Color(0.98, 0.99, 1.0)
		)
		top_r.add_child(title_lbl)

		var top_sp := Control.new()
		top_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		top_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top_r.add_child(top_sp)

		top_r.add_child(_make_status_pill(
			"★ 已认证" if certified else "未认证",
			Color(0.10, 0.29, 0.20, 0.96) if certified else Color(0.14, 0.18, 0.24, 0.88),
			OK_ACCENT if certified else MUTED_FG
		))

		var tag_lbl := _make_label("◆ " + tag_txt, 12, GOLD_ACCENT if bc >= 8 else CYAN_ACCENT)
		tag_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(tag_lbl)

		var cleared_txt := _format_cleared_tables(t.get("cleared_tables", t.get("certified_tables", [])))
		var tbl_lbl := _make_label(cleared_txt, 11, Color(0.80, 0.90, 0.96) if certified else MUTED_FG)
		tbl_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(tbl_lbl)

		var sp := Control.new()
		sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
		sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(sp)

		var feedback_txt := _format_tier_learning_feedback(t)
		var fb_col := Color(0.88, 0.94, 0.98)
		if feedback_txt == "暂无挑战记录":
			fb_col = MUTED_FG
		var fb_panel := _make_panel(
			Color(0.028, 0.046, 0.072, 0.82),
			Color(0.24, 0.42, 0.56, 0.36),
			7,
			9,
			5
		)
		fb_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var fb_lbl := _make_label(feedback_txt, 11, fb_col)
		fb_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		fb_panel.add_child(fb_lbl)
		v.add_child(fb_panel)

		_cert_tiers_grid.add_child(card)


func _refresh_cert_controls() -> void:
	if _cert_aim_toggle_btn != null:
		var st := StyleBoxFlat.new()
		if _force_pro_none:
			_cert_aim_toggle_btn.text = "★ 职业盲打冲荣誉（开）"
			st.bg_color = Color(0.46, 0.30, 0.08, 0.96)
			st.border_color = GOLD_ACCENT
			st.set_border_width_all(2)
			_cert_aim_toggle_btn.add_theme_color_override("font_color", Color(1.0, 0.96, 0.80))
		else:
			_cert_aim_toggle_btn.text = "☆ 职业盲打冲荣誉（关）"
			st.bg_color = Color(0.068, 0.100, 0.142, 0.88)
			st.border_color = Color(0.24, 0.38, 0.48, 0.54)
			st.set_border_width_all(1)
			_cert_aim_toggle_btn.add_theme_color_override("font_color", Color(0.78, 0.88, 0.96))
		st.set_corner_radius_all(8)
		st.content_margin_left = 10
		st.content_margin_right = 10
		_cert_aim_toggle_btn.add_theme_stylebox_override("normal", st)
		var hv := st.duplicate() as StyleBoxFlat
		hv.bg_color = st.bg_color.lightened(0.09)
		_cert_aim_toggle_btn.add_theme_stylebox_override("hover", hv)
		_cert_aim_toggle_btn.add_theme_stylebox_override("pressed", hv)

	if _cert_summary_lbl != null:
		var t_name := str(EquipmentCatalog.get_table(_selected_cert_table_id).get("name", ""))
		var aim_mode := _resolve_cert_aim_mode()
		var aim_label := _aim_mode_display_name(aim_mode)
		_cert_summary_lbl.text = "当前配置：%d 球幽灵 · %s · 抢 3 局 · %s" % [
			_selected_cert_balls,
			t_name,
			aim_label,
		]


func _rebuild_daily_page() -> void:
	if _daily_banner_box == null or _daily_tracks_row == null:
		return
	for ch in _daily_banner_box.get_children():
		_daily_banner_box.remove_child(ch)
		ch.queue_free()
	for ch in _daily_tracks_row.get_children():
		_daily_tracks_row.remove_child(ch)
		ch.queue_free()

	var daily_var: Variant = _modal_data.get("daily", {})
	var daily: Dictionary = daily_var as Dictionary if daily_var is Dictionary else {}
	var daily_id := str(daily.get("daily_id", _modal_data.get("daily_id", "2026-12-27")))
	var table_id := str(daily.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	if not EquipmentCatalog.is_valid_table_id(table_id):
		table_id = EquipmentCatalog.DEFAULT_TABLE_ID
	var table_data := EquipmentCatalog.get_table(table_id)
	var table_name := str(daily.get("table_name", table_data.get("name", "")))
	var ball_count := int(daily.get("ball_count", 5))
	var race_to := int(daily.get("race_to", 3))
	var seed_ver := str(daily.get("seed_version", "v1"))
	var spec: Dictionary = table_data.get("table_spec_overrides", {})
	var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))

	# Top Banner
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 16)
	_daily_banner_box.add_child(bh)

	var vis: Dictionary = table_data.get("visual", {})
	var thumb_holder := _make_cloth_thumb(vis, Vector2(156, 78), true)
	var mm_b := _make_mini_badge("%dmm" % corner_mm, Color(0.03, 0.05, 0.08, 0.86), Color(0.95, 0.98, 1.0))
	mm_b.anchor_left = 1.0
	mm_b.anchor_top = 1.0
	mm_b.anchor_right = 1.0
	mm_b.anchor_bottom = 1.0
	mm_b.offset_left = -46
	mm_b.offset_top = -21
	mm_b.offset_right = -4
	mm_b.offset_bottom = -4
	thumb_holder.add_child(mm_b)
	bh.add_child(thumb_holder)

	var bv := VBoxContainer.new()
	bv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 5)
	bh.add_child(bv)

	var btop := HBoxContainer.new()
	btop.add_theme_constant_override("separation", 10)
	bv.add_child(btop)
	btop.add_child(_make_label("◆ 本地每日挑战 · 固定确定性球局（离线可玩）", 17, Color(0.98, 0.99, 1.0)))
	btop.add_child(_make_status_pill(daily_id, Color(0.10, 0.24, 0.34, 0.94), CYAN_ACCENT))

	var binfo := _make_label(
		"锁定场地：%s · %d 球幽灵 · 抢 %d 局 · 仅首杆自由球" % [table_name, ball_count, race_to],
		13,
		GOLD_ACCENT
	)
	binfo.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	bv.add_child(binfo)

	var bseed := _make_label(
		"种子版本：%s · 固定球阵 · 公平对比" % seed_ver,
		11,
		MUTED_FG
	)
	bv.add_child(bseed)

	# Dual Tracks
	var first_status := str(daily.get("first_status", "pending")).to_lower()
	var first_p_frames := int(daily.get("first_player_frames", 0))
	var first_g_frames := int(daily.get("first_ghost_frames", 0))
	var streak_days := int(daily.get("streak_days", daily.get("first_streak_days", 0)))
	var total_cleared_days := int(daily.get("total_cleared_days", daily.get("cleared_days", 0)))
	var first_best_cleared := int(daily.get("first_best_cleared", 0))

	var status_label := "待开战"
	var status_bg := Color(0.08, 0.22, 0.30, 0.95)
	var status_fg := CYAN_ACCENT
	match first_status:
		"in_progress":
			status_label = "进行中（可续战 %d:%d）" % [first_p_frames, first_g_frames]
			status_bg = Color(0.30, 0.22, 0.06, 0.96)
			status_fg = AMBER_WARN
		"won", "cleared":
			status_label = "首战已通关"
			status_bg = Color(0.10, 0.29, 0.20, 0.96)
			status_fg = OK_ACCENT
		"lost", "failed":
			status_label = "首战已折戟"
			status_bg = Color(0.30, 0.12, 0.12, 0.95)
			status_fg = ERR_ACCENT
		"abandoned":
			status_label = "已放弃首战"
			status_bg = Color(0.18, 0.18, 0.22, 0.92)
			status_fg = MUTED_FG

	# Left card: Today's First Run
	var left_card := _make_panel(
		Color(0.056, 0.068, 0.048, 0.94),
		Color(0.96, 0.78, 0.30, 0.78),
		12,
		16,
		14
	)
	var lc_st := left_card.get_theme_stylebox("panel") as StyleBoxFlat
	if lc_st != null:
		lc_st.set_border_width_all(2)
	left_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_card.custom_minimum_size = Vector2(0, 310)
	_daily_tracks_row.add_child(left_card)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 12)
	left_card.add_child(lv)

	var l_hdr := HBoxContainer.new()
	l_hdr.add_theme_constant_override("separation", 8)
	lv.add_child(l_hdr)
	l_hdr.add_child(_make_label("今日首战", 20, GOLD_ACCENT))
	var l_sp := Control.new()
	l_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l_hdr.add_child(l_sp)
	l_hdr.add_child(_make_status_pill(status_label, status_bg, status_fg))

	var l_sub := _make_label("唯一正式首战 · 计连胜与神球金银铜", 13, Color(0.92, 0.88, 0.78))
	lv.add_child(l_sub)

	var l_kpis := HBoxContainer.new()
	l_kpis.add_theme_constant_override("separation", 10)
	lv.add_child(l_kpis)
	l_kpis.add_child(_make_mini_kpi("首战连胜天数", "%d 天" % streak_days, GOLD_ACCENT))
	l_kpis.add_child(_make_mini_kpi("累计通关天数", "%d 天" % total_cleared_days, OK_ACCENT))
	l_kpis.add_child(_make_mini_kpi("首战最高清球", "%d / %d" % [first_best_cleared, ball_count], CYAN_ACCENT))

	var l_spacer := Control.new()
	l_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(l_spacer)

	var l_btn_row := HBoxContainer.new()
	l_btn_row.add_theme_constant_override("separation", 10)
	lv.add_child(l_btn_row)

	if first_status == "pending" or first_status == "ready" or first_status.is_empty():
		var start_f := _make_accent_button("▶ 开始今日首战", Color(0.70, 0.48, 0.12), false, 15)
		start_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		start_f.custom_minimum_size = Vector2(0, 44)
		start_f.pressed.connect(func() -> void: daily_first_start_requested.emit(daily_id, false))
		l_btn_row.add_child(start_f)
	elif first_status == "in_progress":
		var resume_f := _make_accent_button("▶ 继续今日首战", Color(0.14, 0.56, 0.42), false, 15)
		resume_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		resume_f.custom_minimum_size = Vector2(0, 44)
		resume_f.pressed.connect(func() -> void: daily_first_start_requested.emit(daily_id, true))
		l_btn_row.add_child(resume_f)

		var abandon_f := _make_accent_button("放弃首战", Color(0.46, 0.18, 0.18), false, 14)
		abandon_f.custom_minimum_size = Vector2(116, 44)
		abandon_f.pressed.connect(func() -> void: daily_first_abandon_requested.emit(daily_id))
		l_btn_row.add_child(abandon_f)
	else:
		var done_f := _make_accent_button("今日首战已结算", Color(0.18, 0.21, 0.26), true, 14)
		done_f.disabled = true
		done_f.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		done_f.custom_minimum_size = Vector2(0, 44)
		l_btn_row.add_child(done_f)

	# Right card: Today's Best Score
	var best_score_str := str(daily.get("best_score", "—"))
	if best_score_str.is_empty():
		best_score_str = "—"
	var best_cleared := int(daily.get("best_cleared", 0))
	var attempts_today := int(daily.get("attempts", daily.get("best_attempts", 0)))

	var right_card := _make_panel(
		Color(0.042, 0.080, 0.122, 0.94),
		Color(0.26, 0.86, 1.0, 0.72),
		12,
		16,
		14
	)
	var rc_st := right_card.get_theme_stylebox("panel") as StyleBoxFlat
	if rc_st != null:
		rc_st.set_border_width_all(2)
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.custom_minimum_size = Vector2(0, 310)
	_daily_tracks_row.add_child(right_card)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 12)
	right_card.add_child(rv)

	var r_hdr := HBoxContainer.new()
	r_hdr.add_theme_constant_override("separation", 8)
	rv.add_child(r_hdr)
	r_hdr.add_child(_make_label("今日最佳", 20, CYAN_ACCENT))
	var r_sp := Control.new()
	r_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r_hdr.add_child(r_sp)
	r_hdr.add_child(_make_status_pill("自由复练", Color(0.08, 0.22, 0.30, 0.95), CYAN_ACCENT))

	var r_sub := _make_label("自由复练刷新个人记录 · 不重复发首战奖励", 13, Color(0.78, 0.90, 0.96))
	rv.add_child(r_sub)

	var r_kpis := HBoxContainer.new()
	r_kpis.add_theme_constant_override("separation", 10)
	rv.add_child(r_kpis)
	r_kpis.add_child(_make_mini_kpi("今日最佳比分", best_score_str, CYAN_ACCENT))
	r_kpis.add_child(_make_mini_kpi("今日最高清球", "%d / %d" % [best_cleared, ball_count], OK_ACCENT))
	r_kpis.add_child(_make_mini_kpi("今日挑战次数", "%d 场" % attempts_today, GOLD_ACCENT))

	var r_spacer := Control.new()
	r_spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(r_spacer)

	if first_status == "pending" or first_status == "ready" or first_status == "in_progress" or first_status.is_empty():
		rv.add_child(_make_label("· 建议先打今日首战，再刷最佳记录", 12, AMBER_WARN))

	var best_btn := _make_accent_button("▶ 冲刺今日最佳", Color(0.10, 0.54, 0.76), false, 15)
	best_btn.custom_minimum_size = Vector2(0, 44)
	best_btn.pressed.connect(func() -> void: daily_best_start_requested.emit(daily_id))
	rv.add_child(best_btn)


func _rebuild_practice_controls() -> void:
	if _practice_balls_grid == null or _practice_tables_grid == null:
		return
	for ch in _practice_balls_grid.get_children():
		_practice_balls_grid.remove_child(ch)
		ch.queue_free()
	for ch in _practice_tables_grid.get_children():
		_practice_tables_grid.remove_child(ch)
		ch.queue_free()

	for bc in PRACTICE_BALL_COUNTS:
		var btn := _make_base_button("%d 球" % bc, 14)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 42)
		var cap_bc := bc
		btn.pressed.connect(func() -> void:
			_practice_ball_count = cap_bc
			_rebuild_practice_controls()
		)
		_style_chip_button(btn, _practice_ball_count == bc, Color(0.14, 0.46, 0.64))
		_practice_balls_grid.add_child(btn)

	for table_data in EquipmentCatalog.get_all_tables():
		var tid := str(table_data.get("id", ""))
		var selected := (tid == _practice_table_id)
		var vis: Dictionary = table_data.get("visual", {})
		var spec: Dictionary = table_data.get("table_spec_overrides", {})
		var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))

		var card := Button.new()
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 108)
		card.focus_mode = Control.FOCUS_NONE
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		card.pressed.connect(func() -> void:
			_practice_table_id = tid
			_rebuild_practice_controls()
		)

		var st := StyleBoxFlat.new()
		if selected:
			st.bg_color = Color(0.075, 0.140, 0.178, 0.96)
			st.border_color = GOLD_ACCENT.lerp(CYAN_ACCENT, 0.30)
			st.set_border_width_all(2)
		else:
			st.bg_color = Color(0.048, 0.074, 0.108, 0.90)
			st.border_color = Color(0.24, 0.38, 0.50, 0.46)
			st.set_border_width_all(1)
		st.set_corner_radius_all(10)
		card.add_theme_stylebox_override("normal", st)
		var hv := st.duplicate() as StyleBoxFlat
		hv.bg_color = st.bg_color.lightened(0.07)
		card.add_theme_stylebox_override("hover", hv)
		card.add_theme_stylebox_override("pressed", hv)

		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 10
		h.offset_top = 10
		h.offset_right = -10
		h.offset_bottom = -10
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_theme_constant_override("separation", 10)
		card.add_child(h)

		var thumb := _make_cloth_thumb(vis, Vector2(124, 62), true)
		thumb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var mm_b := _make_mini_badge("%dmm" % corner_mm, Color(0.03, 0.05, 0.08, 0.86), Color(0.95, 0.98, 1.0))
		mm_b.anchor_left = 0.0
		mm_b.anchor_top = 1.0
		mm_b.anchor_right = 0.0
		mm_b.anchor_bottom = 1.0
		mm_b.offset_left = 4
		mm_b.offset_top = -20
		mm_b.offset_right = 46
		mm_b.offset_bottom = -3
		thumb.add_child(mm_b)
		h.add_child(thumb)

		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.alignment = BoxContainer.ALIGNMENT_CENTER
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 4)
		h.add_child(v)
		var name_l := _make_label(
			str(table_data.get("name", "")),
			14,
			GOLD_ACCENT.lightened(0.24) if selected else Color(0.94, 0.97, 1.0)
		)
		name_l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(name_l)
		var sub_l := _make_label(
			str(TABLE_ELIGIBILITY_HINTS.get(tid, "")),
			11,
			CYAN_ACCENT if selected else MUTED_FG
		)
		v.add_child(sub_l)

		_practice_tables_grid.add_child(card)

	var has_failed := bool(_modal_data.get("has_last_failed_layout", false))
	if _practice_failed_card != null:
		_practice_failed_card.visible = has_failed
	if _practice_failed_lbl != null and has_failed:
		var summary := str(_modal_data.get("last_failed_summary", "")).strip_edges()
		if summary.is_empty():
			summary = "发现上次未通关的认证残局，点击下方按钮立即针对性复盘"
		_practice_failed_lbl.text = summary

	if _practice_summary_lbl != null:
		var t_name := str(EquipmentCatalog.get_table(_practice_table_id).get("name", ""))
		_practice_summary_lbl.text = "当前练习：%d 球幽灵 · %s（单局自由练）" % [_practice_ball_count, t_name]


func _on_cert_start_pressed() -> void:
	certified_start_requested.emit({
		"ball_count": _selected_cert_balls,
		"table_id": _selected_cert_table_id,
		"max_aim_mode": _resolve_cert_aim_mode(),
	})


func _resolve_cert_aim_mode() -> String:
	if _force_pro_none:
		return "pro_none"
	if _selected_cert_balls == 6 and _selected_cert_table_id == "vintage_nap":
		return "sight_line"
	return "geometric_pro"


func _aim_mode_display_name(mode_id: String) -> String:
	match mode_id:
		"pro_none":
			return "职业盲打"
		"sight_line":
			return "视线辅助"
		_:
			return "几何准星"


func _find_tier_data(ball_count: int) -> Dictionary:
	var raw: Variant = _modal_data.get("certified_tiers", _modal_data.get("tiers", []))
	if raw is Array:
		for item in (raw as Array):
			if item is Dictionary and int((item as Dictionary).get("ball_count", -1)) == ball_count:
				return item as Dictionary
	elif raw is Dictionary:
		var d := raw as Dictionary
		var key := str(ball_count)
		if d.has(key) and d[key] is Dictionary:
			return d[key] as Dictionary
		if d.has(ball_count) and d[ball_count] is Dictionary:
			return d[ball_count] as Dictionary
	return {"ball_count": ball_count, "certified": false}


func _format_cleared_tables(raw_tables: Variant) -> String:
	if not (raw_tables is Array) or (raw_tables as Array).is_empty():
		return "已通球台：暂无"
	var names: Array[String] = []
	for t in (raw_tables as Array):
		var ts := str(t).strip_edges()
		if ts.is_empty():
			continue
		var mapped := str(TABLE_SHORT_NAMES.get(ts, ts))
		if not names.has(mapped):
			names.append(mapped)
	if names.is_empty():
		return "已通球台：暂无"
	return "已通球台：" + " · ".join(names)


func _format_tier_learning_feedback(t: Dictionary) -> String:
	var attempts := int(t.get("attempts", t.get("recent_attempts", 0)))
	var has_rate := t.has("recent_rate") or t.has("clear_rate") or t.has("win_rate")
	if attempts <= 0 and not has_rate:
		return "暂无挑战记录"
	var rate_val := 0.0
	if has_rate:
		rate_val = float(t.get("recent_rate", t.get("clear_rate", t.get("win_rate", 0.0))))
		if rate_val <= 1.0:
			rate_val *= 100.0
	elif attempts > 0:
		var clears := int(t.get("recent_clears", t.get("clears", 0)))
		rate_val = float(clears) / float(attempts) * 100.0
	var base := "近10局清台率 %.0f%%" % clampf(rate_val, 0.0, 100.0)
	var miss_ball := int(t.get("most_common_miss_ball", t.get("common_fail_ball", t.get("fail_ball", 0))))
	if miss_ball > 0:
		return base + " · 最常断在第 %d 球" % miss_ball
	return base


func _make_cloth_thumb(vis: Dictionary, sz: Vector2, with_border: bool) -> Control:
	var holder := Control.new()
	holder.custom_minimum_size = sz
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var fb := ColorRect.new()
	fb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fb.color = vis.get("base", Color(0.14, 0.48, 0.22))
	fb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(fb)

	var tr := TextureRect.new()
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture = _load_texture(str(vis.get("cloth_tex", "")))
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(tr)

	if with_border:
		var bd := Panel.new()
		bd.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		bd.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bst := StyleBoxFlat.new()
		bst.bg_color = Color(0, 0, 0, 0)
		bst.border_color = vis.get("metal_color", Color(0.82, 0.80, 0.72))
		bst.set_border_width_all(2)
		bst.set_corner_radius_all(4)
		bd.add_theme_stylebox_override("panel", bst)
		holder.add_child(bd)

	return holder


func _make_mini_kpi(title: String, value: String, accent: Color) -> PanelContainer:
	var p := _make_panel(
		Color(0.032, 0.052, 0.080, 0.88),
		Color(accent.r, accent.g, accent.b, 0.50),
		9,
		10,
		10
	)
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 4)
	p.add_child(v)
	var tl := _make_label(title, 11, Color(0.76, 0.86, 0.94))
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(tl)
	var vl := _make_label(value, 22, accent)
	vl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(vl)
	return p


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
	if _cert_tiers_grid != null:
		_cert_tiers_grid.columns = 3 if mw >= 860.0 else 2


func _make_rule_hint_banner(text: String, accent: Color) -> PanelContainer:
	var panel := _make_panel(
		Color(0.068, 0.064, 0.036, 0.92) if accent.r > 0.7 else Color(0.036, 0.072, 0.098, 0.92),
		Color(accent.r, accent.g, accent.b, 0.68),
		9,
		12,
		6
	)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := _make_label(text, 12, accent.lightened(0.24))
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(lbl)
	return panel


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
