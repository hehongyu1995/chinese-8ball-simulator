class_name ProfileModal
extends CanvasLayer

## Dark-glass responsive Player Profile Modal ("个人球手档案").
## Three tabs in v1.3b-2:
##   Tab 0: Rank & Honors (L1-L5/L6 badge, promotion checklist, 6 honor badges, title pills)
##   Tab 1: Career Stats (4x2 KPIs incl. Ghost) & 3x3 Shot Callout Codex (9 skill shot medals)
##   Tab 2: Weak-Spot Drills (causal miss ranking + one-click drill launch)
## Strictly zero Emoji; uses only bundled NotoSansSC safe symbols.

signal title_selected(title_text: String)
signal weakness_drill_requested(archetype_id: String, drill_cfg: Dictionary)
signal closed()

const GOLD_ACCENT := Color(1.0, 0.82, 0.30)
const CYAN_ACCENT := Color(0.26, 0.86, 1.0)
const OK_ACCENT := Color(0.36, 0.96, 0.72)
const BRONZE_ACCENT := Color(0.84, 0.56, 0.32)
const SILVER_ACCENT := Color(0.78, 0.86, 0.94)
const MUTED_FG := Color(0.56, 0.66, 0.76)

const TAB_LABELS: Array[String] = [
	"◆ 段位与荣誉",
	"◆ 生涯统计与神球图鉴",
	"◆ 弱点专项练",
]

const MOBILE_TAB_DEFS: Array = [
	["trophy", "段位与荣誉", MobileUiTheme.NEON_LIME],
	["flame", "9 类神球图鉴", MobileUiTheme.CYBER_CYAN],
	["target", "弱点专项练", MobileUiTheme.STREET_ORANGE],
]

const STARTER_WEAKNESS_DRILLS: Array[Dictionary] = [
	{
		"archetype_id": "long_straight",
		"title": "远台直球",
		"desc": "远距离母球到目标球直线击打稳定度",
		"drill_title": "远台直球定位练",
		"coaching_tip": "出杆前锁定进球中心点，收紧手腕避免远台偏摆",
		"count": 0,
		"ratio": 0.0,
		"is_starter": true,
	},
	{
		"archetype_id": "thin_cut",
		"title": "大角度薄切",
		"desc": "厚薄度判断与薄切假想球点控制",
		"drill_title": "薄切进球线专项练",
		"coaching_tip": "先找目标球进袋延长线，再倒推母球碰撞球心位置",
		"count": 0,
		"ratio": 0.0,
		"is_starter": true,
	},
	{
		"archetype_id": "side_spin_squirt",
		"title": "加塞让点",
		"desc": "强左右塞母球前段偏移与吃库走位修正",
		"drill_title": "加塞让点补偿练",
		"coaching_tip": "发力越大让点越明显，先用中力体会当前球杆的偏移量",
		"count": 0,
		"ratio": 0.0,
		"is_starter": true,
	},
]

const FALLBACK_CALLOUT_METAS: Array = [
	{"id": "clean_swish", "name": "空心入袋", "desc": "零碰袋角 · 丝滑直进"},
	{"id": "jaw_kiss", "name": "擦角进袋", "desc": "轻蹭袋角 · 稳稳入袋"},
	{"id": "jaw_rattle", "name": "晃袋险进", "desc": "连撞袋角 · 极限落袋"},
	{"id": "bank", "name": "一库翻袋", "desc": "镜像弹库 · 翻袋入洞"},
	{"id": "multi_bank", "name": "折线神球", "desc": "两库以上反射翻袋"},
	{"id": "combo", "name": "隔山打牛", "desc": "借力传球 · 组合入袋"},
	{"id": "carom", "name": "借力折射", "desc": "解球借力 · 折线入袋"},
	{"id": "masse", "name": "香蕉弧线", "desc": "高抬扎杆 · 绕障入袋"},
	{"id": "break_pot", "name": "开球炸进", "desc": "开球冲袋 · 先声夺人"},
]

var _ui_font: Font = null
var _is_mobile: bool = false
var _root: Control = null
var _modal: PanelContainer = null
var _modal_mat: ShaderMaterial = null
var _root_vbox: VBoxContainer = null

var _hdr_rank_lbl: Label = null
var _hdr_title_lbl: Label = null
var _tab_buttons: Array[Button] = []
var _rank_page: Control = null
var _rank_tier_code_lbl: Label = null
var _rank_badge_lbl: Label = null
var _rank_title_pill_lbl: Label = null
var _rank_sub_lbl: Label = null
var _rank_reqs_title_lbl: Label = null
var _rank_reqs_box: VBoxContainer = null
var _badges_hdr_lbl: Label = null
var _badges_grid: GridContainer = null
var _titles_flow: HFlowContainer = null

var _stats_page: Control = null
var _kpi_grid: GridContainer = null
var _codex_grid: GridContainer = null

var _weakness_page: Control = null
var _weakness_banner_lbl: Label = null
var _weakness_list: VBoxContainer = null

var _profile_data: Dictionary = {}
var _equipped_title: String = "初入球房"
var _active_tab: int = 0


func _init() -> void:
	layer = 31


func _ready() -> void:
	_ui_font = UiFont.get_font()
	_is_mobile = MobileUiTheme.is_mobile_ui_active()
	_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	_root.visible = false


func open_modal(profile_data: Dictionary) -> void:
	if _root == null:
		return
	_profile_data = profile_data.duplicate(true)
	var eq_t := str(_profile_data.get("equipped_title", "")).strip_edges()
	var rs: Dictionary = _profile_data.get("rank_summary", {})
	_equipped_title = eq_t if not eq_t.is_empty() else str(rs.get("name", "初入球房"))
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
		if _rank_page != null:
			_rank_page.visible = (_active_tab == 0)
		if _stats_page != null:
			_stats_page.visible = (_active_tab == 1)
		if _weakness_page != null:
			_weakness_page.visible = (_active_tab == 2)


static func get_all_static_ui_strings() -> Array[String]:
	var strings: Array[String] = [
		"◆ 个人球手档案",
		"街头球手档案",
		"关闭 (Esc)",
		"关闭",
		"◆ 段位与荣誉",
		"段位与荣誉",
		"◆ 生涯统计与神球图鉴",
		"9 类神球图鉴",
		"◆ 弱点专项练",
		"弱点专项练",
		"晋级下一段位条件",
		"晋级下一段位条件（满足任一即可）",
		"当前段位状态",
		"★ 已达最高球房段位，荣耀封顶",
		"已达最高球房段位，荣耀封顶",
		"继续挑战球房踢馆与单球学院积累荣誉",
		"◆ 荣誉徽章 (7)",
		"荣誉徽章 (7)",
		"◆ 已解锁称号（用于局域网名片，点击佩戴）",
		"已解锁称号（用于局域网名片，点击佩戴）",
		"已佩戴",
		"已获得",
		"未达成",
		"◆ 生涯核心数据",
		"生涯核心数据",
		"进球杆占比",
		"历史最高连杆",
		"炸清 / 接清",
		"踢馆进度",
		"学院大师金章",
		"沙盒掌握球数",
		"幽灵最高认证",
		"每日首战连胜",
		"抢 3 正式认证",
		"累计通关",
		"未认证",
		"◆ 神球图鉴 (9 类)",
		"神球图鉴 (9 类)",
		"未发现",
		"已发现",
		"铜章",
		"银章",
		"金章",
		"正式累计",
		"初入球房",
		"破晓开球",
		"学院新秀",
		"清台好手",
		"踢馆先驱",
		"神球猎手",
		"球房传说",
		"累计正式胜场达到 1 场",
		"学院获得 1 枚大师金章",
		"历史最高连杆达到 4 杆",
		"球房踢馆通关至少 3 站",
		"点亮 6 类神球图鉴",
		"球房踢馆全通 5 站",
		"◆ 根据你在实战与幽灵挑战中的因果失误统计自动排序，点击「专项练习」一键进入对应球阵演练。",
		"根据你在实战与幽灵挑战中的因果失误统计自动排序，点击「专项练习」一键进入对应球阵演练。",
		"◎ 暂无足够失误样本，先为你推荐 3 项基础核心专项练！",
		"暂无足够失误样本，先为你推荐 3 项基础核心专项练！",
		"◆ 已根据你的近期失误样本按占比从高到低自动排序",
		"已根据你的近期失误样本按占比从高到低自动排序",
		"▶ 专项练习",
		"专项练习",
		"基础",
		"推荐基础",
		"推荐",
		"占比",
		"失误占比",
	]
	for item in FALLBACK_CALLOUT_METAS:
		strings.append(str(item["name"]))
		strings.append(str(item["desc"]))
	for drill in STARTER_WEAKNESS_DRILLS:
		strings.append(str(drill["title"]))
		strings.append(str(drill["desc"]))
		strings.append(str(drill["drill_title"]))
		strings.append(str(drill["coaching_tip"]))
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
	_root.name = "ProfileModalRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if _is_mobile else Color(0.014, 0.022, 0.036, 0.74)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_modal = PanelContainer.new()
	_modal.name = "ProfileModalPanel"
	_modal.custom_minimum_size = Vector2(1140, 640)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	if _is_mobile:
		var m_style := MobileUiTheme.make_panel_style(
			MobileUiTheme.BG_PANEL,
			MobileUiTheme.NEON_LIME,
			2,
			4,
			4,
			Vector2(6, 6)
		)
		m_style.content_margin_left = 18
		m_style.content_margin_right = 18
		m_style.content_margin_top = 12
		m_style.content_margin_bottom = 12
		_modal.add_theme_stylebox_override("panel", m_style)
		_modal_mat = MobileUiTheme.create_street_panel_material(
			MobileUiTheme.NEON_LIME, 0.04, 0.03, 0.14, 0.20, 0.08
		)
		_modal.material = _modal_mat
	else:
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
	_root_vbox.add_theme_constant_override("separation", 9 if _is_mobile else 10)
	_modal.add_child(_root_vbox)

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	_root_vbox.add_child(hdr)

	if _is_mobile:
		var ico_badge := PanelContainer.new()
		ico_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ico_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var ib_st := MobileUiTheme.make_skew_tag_style(MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK)
		ib_st.content_margin_left = 9
		ib_st.content_margin_right = 9
		ib_st.content_margin_top = 5
		ib_st.content_margin_bottom = 5
		ico_badge.add_theme_stylebox_override("panel", ib_st)
		ico_badge.add_child(MobileUiTheme.make_icon_rect("user", 20, MobileUiTheme.TEXT_DARK))
		hdr.add_child(ico_badge)

		hdr.add_child(_make_mobile_label("街头球手档案", 22, MobileUiTheme.TEXT_PRIMARY, true))

		var rank_pill := PanelContainer.new()
		rank_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rank_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		rank_pill.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK))
		var rp_h := HBoxContainer.new()
		rp_h.add_theme_constant_override("separation", 5)
		rp_h.alignment = BoxContainer.ALIGNMENT_CENTER
		rp_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		rank_pill.add_child(rp_h)
		rp_h.add_child(MobileUiTheme.make_icon_rect("trophy", 14, MobileUiTheme.TEXT_DARK))
		_hdr_rank_lbl = _make_mobile_label("L1 · 初入球房", 13, MobileUiTheme.TEXT_DARK, false, true)
		rp_h.add_child(_hdr_rank_lbl)
		hdr.add_child(rank_pill)

		var title_pill := PanelContainer.new()
		title_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_pill.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(MobileUiTheme.BG_ELEVATED, MobileUiTheme.CYBER_CYAN))
		var tp_h := HBoxContainer.new()
		tp_h.add_theme_constant_override("separation", 5)
		tp_h.alignment = BoxContainer.ALIGNMENT_CENTER
		tp_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		title_pill.add_child(tp_h)
		tp_h.add_child(MobileUiTheme.make_icon_rect("medal", 14, MobileUiTheme.CYBER_CYAN))
		_hdr_title_lbl = _make_mobile_label("称号：初入球房", 12, MobileUiTheme.CYBER_CYAN, false, true)
		tp_h.add_child(_hdr_title_lbl)
		hdr.add_child(title_pill)
	else:
		hdr.add_child(_make_label("◆ 个人球手档案", 21, Color(0.98, 0.99, 1.0)))

		var pill := _make_panel(
			Color(0.088, 0.082, 0.042, 0.92),
			Color(0.98, 0.78, 0.30, 0.62),
			12,
			12,
			4
		)
		pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_hdr_rank_lbl = _make_label("◆ L1 · 初入球房", 13, GOLD_ACCENT)
		pill.add_child(_hdr_rank_lbl)
		hdr.add_child(pill)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(hdr_sp)

	var close_btn: Button
	if _is_mobile:
		close_btn = MobileUiTheme.make_icon_button("close", "关闭", "ghost", 14)
		close_btn.custom_minimum_size = Vector2(96, 38)
	else:
		close_btn = _make_accent_button("关闭 (Esc)", Color(0.20, 0.25, 0.32), false, 14)
		close_btn.custom_minimum_size = Vector2(104, 36)
	close_btn.pressed.connect(close_modal)
	hdr.add_child(close_btn)

	# 3 Tabs (Rank, Stats+Codex, Weak-Spot Drills)
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 10)
	_root_vbox.add_child(tab_bar)

	_tab_buttons.clear()
	for i in range(TAB_LABELS.size()):
		var btn: Button
		if _is_mobile:
			var tdef: Array = MOBILE_TAB_DEFS[i]
			btn = Button.new()
			btn.text = str(tdef[1])
			btn.focus_mode = Control.FOCUS_NONE
			btn.mouse_filter = Control.MOUSE_FILTER_STOP
			btn.add_theme_font_size_override("font_size", 15)
			var ic_tex := MobileUiTheme.get_icon(str(tdef[0]))
			if ic_tex != null:
				btn.icon = ic_tex
				btn.expand_icon = false
				btn.add_theme_constant_override("icon_max_width", 18)
				btn.add_theme_constant_override("h_separation", 8)
			btn.custom_minimum_size = Vector2(0, 40)
		else:
			btn = _make_base_button(TAB_LABELS[i], 15)
			btn.custom_minimum_size = Vector2(0, 38)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_i := i
		btn.pressed.connect(func() -> void: select_tab(cap_i))
		tab_bar.add_child(btn)
		_tab_buttons.append(btn)

	# Body frame
	var body_frame: PanelContainer
	if _is_mobile:
		body_frame = PanelContainer.new()
		var bf_st := MobileUiTheme.make_panel_style(
			MobileUiTheme.BG_VOID,
			MobileUiTheme.BORDER_SUBTLE,
			1,
			0,
			4,
			Vector2.ZERO
		)
		bf_st.content_margin_left = 12
		bf_st.content_margin_right = 12
		bf_st.content_margin_top = 10
		bf_st.content_margin_bottom = 10
		body_frame.add_theme_stylebox_override("panel", bf_st)
	else:
		body_frame = _make_panel(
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

	_build_rank_page(body_stack)
	_build_stats_page(body_stack)
	_build_weakness_page(body_stack)


func _build_rank_page(parent: Control) -> void:
	_rank_page = ScrollContainer.new()
	_rank_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_rank_page as ScrollContainer).horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	(_rank_page as ScrollContainer).vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	if _is_mobile:
		MobileUiTheme.style_scroll_container(_rank_page as ScrollContainer, MobileUiTheme.NEON_LIME)
	parent.add_child(_rank_page)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 12)
	_rank_page.add_child(v)

	# Rank hero card
	var hero: PanelContainer
	if _is_mobile:
		hero = _make_street_card(MobileUiTheme.BG_CARD, MobileUiTheme.NEON_LIME, 2, 3, 16, 12, Vector2(4, 4))
	else:
		hero = _make_panel(
			Color(0.066, 0.062, 0.044, 0.94),
			Color(0.98, 0.78, 0.30, 0.78),
			12,
			16,
			12
		)
	v.add_child(hero)

	var hero_h := HBoxContainer.new()
	hero_h.add_theme_constant_override("separation", 18 if _is_mobile else 20)
	hero.add_child(hero_h)

	if _is_mobile:
		var shield := PanelContainer.new()
		shield.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shield.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var sh_st := MobileUiTheme.make_skew_tag_style(MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK)
		sh_st.content_margin_left = 18
		sh_st.content_margin_right = 18
		sh_st.content_margin_top = 10
		sh_st.content_margin_bottom = 10
		shield.add_theme_stylebox_override("panel", sh_st)
		var sh_h := HBoxContainer.new()
		sh_h.add_theme_constant_override("separation", 8)
		sh_h.alignment = BoxContainer.ALIGNMENT_CENTER
		sh_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		shield.add_child(sh_h)
		sh_h.add_child(MobileUiTheme.make_icon_rect("trophy", 28, MobileUiTheme.TEXT_DARK))
		_rank_tier_code_lbl = _make_mobile_label("L1", 30, MobileUiTheme.TEXT_DARK, true)
		sh_h.add_child(_rank_tier_code_lbl)
		hero_h.add_child(shield)

		var badge_box := VBoxContainer.new()
		badge_box.alignment = BoxContainer.ALIGNMENT_CENTER
		badge_box.custom_minimum_size = Vector2(210, 0)
		badge_box.add_theme_constant_override("separation", 5)
		hero_h.add_child(badge_box)

		_rank_badge_lbl = _make_mobile_label("初入球房", 24, MobileUiTheme.TEXT_PRIMARY, true)
		badge_box.add_child(_rank_badge_lbl)

		var eq_pill := PanelContainer.new()
		eq_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
		eq_pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		eq_pill.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_DARK))
		var eq_h := HBoxContainer.new()
		eq_h.add_theme_constant_override("separation", 5)
		eq_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		eq_pill.add_child(eq_h)
		eq_h.add_child(MobileUiTheme.make_icon_rect("medal", 13, MobileUiTheme.TEXT_DARK))
		_rank_title_pill_lbl = _make_mobile_label("初入球房", 12, MobileUiTheme.TEXT_DARK, false, true)
		eq_h.add_child(_rank_title_pill_lbl)
		badge_box.add_child(eq_pill)

		_rank_sub_lbl = _make_mobile_label("", 12, MobileUiTheme.TEXT_SECONDARY)
		badge_box.add_child(_rank_sub_lbl)
	else:
		var badge_box := VBoxContainer.new()
		badge_box.alignment = BoxContainer.ALIGNMENT_CENTER
		badge_box.custom_minimum_size = Vector2(280, 0)
		badge_box.add_theme_constant_override("separation", 4)
		hero_h.add_child(badge_box)

		_rank_badge_lbl = _make_label("◆ L1 · 初入球房", 28, GOLD_ACCENT)
		badge_box.add_child(_rank_badge_lbl)
		_rank_sub_lbl = _make_label("", 13, Color(0.90, 0.88, 0.78))
		badge_box.add_child(_rank_sub_lbl)

	var vsep := VSeparator.new()
	hero_h.add_child(vsep)

	var req_col := VBoxContainer.new()
	req_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	req_col.alignment = BoxContainer.ALIGNMENT_CENTER
	req_col.add_theme_constant_override("separation", 5)
	hero_h.add_child(req_col)

	_rank_reqs_title_lbl = _make_mobile_label("晋级下一段位条件（满足任一即可）", 13, MobileUiTheme.CYBER_CYAN, false, true) if _is_mobile else _make_label("晋级下一段位条件（满足任一即可）", 13, CYAN_ACCENT)
	req_col.add_child(_rank_reqs_title_lbl)
	_rank_reqs_box = VBoxContainer.new()
	_rank_reqs_box.add_theme_constant_override("separation", 4)
	req_col.add_child(_rank_reqs_box)

	# Honor Badges (dynamic count)
	if _is_mobile:
		var bh := HBoxContainer.new()
		bh.add_theme_constant_override("separation", 6)
		bh.add_child(MobileUiTheme.make_icon_rect("medal", 18, MobileUiTheme.NEON_LIME))
		_badges_hdr_lbl = _make_mobile_label("荣誉徽章 (7)", 15, MobileUiTheme.NEON_LIME, false, true)
		bh.add_child(_badges_hdr_lbl)
		v.add_child(bh)
	else:
		_badges_hdr_lbl = _make_label("◆ 荣誉徽章 (6)", 15, GOLD_ACCENT)
		v.add_child(_badges_hdr_lbl)
	_badges_grid = GridContainer.new()
	_badges_grid.columns = 3
	_badges_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_badges_grid.add_theme_constant_override("h_separation", 10)
	_badges_grid.add_theme_constant_override("v_separation", 10)
	v.add_child(_badges_grid)

	# Title pills
	if _is_mobile:
		var th := HBoxContainer.new()
		th.add_theme_constant_override("separation", 6)
		th.add_child(MobileUiTheme.make_icon_rect("medal", 18, MobileUiTheme.CYBER_CYAN))
		th.add_child(_make_mobile_label("已解锁称号（用于局域网名片，点击佩戴）", 15, MobileUiTheme.CYBER_CYAN, false, true))
		v.add_child(th)
		var titles_panel := _make_street_card(MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_STRONG, 1, 0, 12, 10, Vector2(3, 3))
		v.add_child(titles_panel)
		_titles_flow = HFlowContainer.new()
		_titles_flow.add_theme_constant_override("h_separation", 10)
		_titles_flow.add_theme_constant_override("v_separation", 8)
		titles_panel.add_child(_titles_flow)
	else:
		v.add_child(_make_label("◆ 已解锁称号（用于局域网名片，点击佩戴）", 15, CYAN_ACCENT))
		var titles_panel := _make_panel(
			Color(0.036, 0.058, 0.088, 0.88),
			Color(0.24, 0.44, 0.58, 0.46),
			10,
			12,
			10
		)
		v.add_child(titles_panel)

		_titles_flow = HFlowContainer.new()
		_titles_flow.add_theme_constant_override("h_separation", 8)
		_titles_flow.add_theme_constant_override("v_separation", 8)
		titles_panel.add_child(_titles_flow)


func _build_stats_page(parent: Control) -> void:
	_stats_page = ScrollContainer.new()
	_stats_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_stats_page as ScrollContainer).horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	(_stats_page as ScrollContainer).vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	if _is_mobile:
		MobileUiTheme.style_scroll_container(_stats_page as ScrollContainer, MobileUiTheme.CYBER_CYAN)
	parent.add_child(_stats_page)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 12)
	_stats_page.add_child(v)

	if _is_mobile:
		var kh := HBoxContainer.new()
		kh.add_theme_constant_override("separation", 6)
		kh.add_child(MobileUiTheme.make_icon_rect("bolt", 18, MobileUiTheme.CYBER_CYAN))
		kh.add_child(_make_mobile_label("生涯核心数据", 15, MobileUiTheme.CYBER_CYAN, false, true))
		v.add_child(kh)
	else:
		v.add_child(_make_label("◆ 生涯核心数据", 15, CYAN_ACCENT))
	_kpi_grid = GridContainer.new()
	_kpi_grid.columns = 4
	_kpi_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_kpi_grid.add_theme_constant_override("h_separation", 10)
	_kpi_grid.add_theme_constant_override("v_separation", 8)
	v.add_child(_kpi_grid)

	if _is_mobile:
		var ch := HBoxContainer.new()
		ch.add_theme_constant_override("separation", 6)
		ch.add_child(MobileUiTheme.make_icon_rect("flame", 18, MobileUiTheme.NEON_LIME))
		ch.add_child(_make_mobile_label("神球图鉴 (9 类)", 15, MobileUiTheme.NEON_LIME, false, true))
		v.add_child(ch)
	else:
		v.add_child(_make_label("◆ 神球图鉴 (9 类)", 15, GOLD_ACCENT))
	_codex_grid = GridContainer.new()
	_codex_grid.columns = 3
	_codex_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_codex_grid.add_theme_constant_override("h_separation", 10)
	_codex_grid.add_theme_constant_override("v_separation", 10 if _is_mobile else 8)
	v.add_child(_codex_grid)


func _build_weakness_page(parent: Control) -> void:
	_weakness_page = ScrollContainer.new()
	_weakness_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	(_weakness_page as ScrollContainer).horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	(_weakness_page as ScrollContainer).vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	if _is_mobile:
		MobileUiTheme.style_scroll_container(_weakness_page as ScrollContainer, MobileUiTheme.STREET_ORANGE)
	parent.add_child(_weakness_page)

	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 10)
	_weakness_page.add_child(v)

	if _is_mobile:
		var intro := PanelContainer.new()
		var ist := MobileUiTheme.make_panel_style(MobileUiTheme.BG_CARD, MobileUiTheme.STREET_ORANGE, 1, 0, 4, Vector2(3, 3))
		ist.border_width_left = 4
		ist.content_margin_left = 14
		ist.content_margin_right = 14
		ist.content_margin_top = 10
		ist.content_margin_bottom = 10
		intro.add_theme_stylebox_override("panel", ist)
		v.add_child(intro)
		var ih := HBoxContainer.new()
		ih.add_theme_constant_override("separation", 10)
		ih.alignment = BoxContainer.ALIGNMENT_CENTER
		intro.add_child(ih)
		ih.add_child(MobileUiTheme.make_icon_rect("target", 22, MobileUiTheme.STREET_ORANGE))
		var iv := VBoxContainer.new()
		iv.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		iv.add_theme_constant_override("separation", 4)
		ih.add_child(iv)
		var top_txt := _make_mobile_label(
			"根据你在实战与幽灵挑战中的因果失误统计自动排序，点击「专项练习」一键进入对应球阵演练。",
			13,
			MobileUiTheme.TEXT_PRIMARY
		)
		top_txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		iv.add_child(top_txt)
		_weakness_banner_lbl = _make_mobile_label("", 12, MobileUiTheme.NEON_LIME, false, true)
		iv.add_child(_weakness_banner_lbl)
	else:
		var intro := _make_panel(
			Color(0.042, 0.076, 0.112, 0.92),
			Color(0.26, 0.86, 1.0, 0.56),
			10,
			14,
			10
		)
		v.add_child(intro)
		var iv := VBoxContainer.new()
		iv.add_theme_constant_override("separation", 4)
		intro.add_child(iv)
		var top_txt := _make_label(
			"◆ 根据你在实战与幽灵挑战中的因果失误统计自动排序，点击「专项练习」一键进入对应球阵演练。",
			13,
			Color(0.88, 0.95, 1.0)
		)
		top_txt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		iv.add_child(top_txt)
		_weakness_banner_lbl = _make_label("", 12, GOLD_ACCENT)
		iv.add_child(_weakness_banner_lbl)

	_weakness_list = VBoxContainer.new()
	_weakness_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_weakness_list.add_theme_constant_override("separation", 10)
	v.add_child(_weakness_list)


func _refresh_all() -> void:
	_refresh_header_and_rank()
	_rebuild_badges()
	_rebuild_titles()
	_rebuild_kpis()
	_rebuild_codex()
	_rebuild_weakness()
	_refresh_tabs()
	if _rank_page != null:
		_rank_page.visible = (_active_tab == 0)
	if _stats_page != null:
		_stats_page.visible = (_active_tab == 1)
	if _weakness_page != null:
		_weakness_page.visible = (_active_tab == 2)


func _refresh_tabs() -> void:
	for i in range(_tab_buttons.size()):
		var btn := _tab_buttons[i]
		var active := (i == _active_tab)
		if _is_mobile:
			var tdef: Array = MOBILE_TAB_DEFS[i]
			MobileUiTheme.style_tab_button(btn, active, tdef[2] as Color)
			continue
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


func _refresh_header_and_rank() -> void:
	var rs: Dictionary = _profile_data.get("rank_summary", {})
	var tier := int(rs.get("tier", 1))
	var r_name := str(rs.get("name", "初入球房"))
	var next_name := str(rs.get("next_name", ""))
	var is_max := bool(rs.get("is_max_rank", tier >= 6))

	if _is_mobile:
		_hdr_rank_lbl.text = "L%d · %s" % [tier, r_name]
		if _hdr_title_lbl != null:
			_hdr_title_lbl.text = "称号：%s" % _equipped_title
		if _rank_tier_code_lbl != null:
			_rank_tier_code_lbl.text = "L%d" % tier
		_rank_badge_lbl.text = r_name
		if _rank_title_pill_lbl != null:
			_rank_title_pill_lbl.text = "已佩戴 · %s" % _equipped_title
		if is_max:
			_rank_sub_lbl.text = "已达最高段位 · 荣耀封顶"
		elif not next_name.is_empty():
			_rank_sub_lbl.text = "下一段位：L%d %s" % [tier + 1, next_name]
		else:
			_rank_sub_lbl.text = "持续挑战球房踢馆与幽灵认证"
	else:
		_hdr_rank_lbl.text = "◆ L%d · %s  |  称号：%s" % [tier, r_name, _equipped_title]
		_rank_badge_lbl.text = "◆ L%d · %s" % [tier, r_name]
		if is_max:
			_rank_sub_lbl.text = "★ 已达最高段位 · 当前佩戴「%s」" % _equipped_title
		elif not next_name.is_empty():
			_rank_sub_lbl.text = "下一段位：L%d %s · 当前佩戴「%s」" % [tier + 1, next_name, _equipped_title]
		else:
			_rank_sub_lbl.text = "当前佩戴称号：「%s」" % _equipped_title

	for ch in _rank_reqs_box.get_children():
		_rank_reqs_box.remove_child(ch)
		ch.queue_free()

	var reqs: Array = rs.get("requirements", [])
	if _rank_reqs_title_lbl != null:
		if is_max and reqs.is_empty():
			_rank_reqs_title_lbl.text = "当前段位状态"
		elif reqs.size() > 1:
			_rank_reqs_title_lbl.text = "晋级下一段位条件（满足任一即可）"
		else:
			_rank_reqs_title_lbl.text = "晋级下一段位条件"

	if is_max and reqs.is_empty():
		if _is_mobile:
			var max_r := HBoxContainer.new()
			max_r.add_theme_constant_override("separation", 6)
			max_r.add_child(MobileUiTheme.make_icon_rect("trophy", 16, MobileUiTheme.NEON_LIME))
			max_r.add_child(_make_mobile_label("已达最高球房段位，荣耀封顶", 14, MobileUiTheme.NEON_LIME, false, true))
			_rank_reqs_box.add_child(max_r)
		else:
			_rank_reqs_box.add_child(_make_label("★ 已达最高球房段位，荣耀封顶", 14, GOLD_ACCENT))
		return

	if reqs.is_empty():
		if _is_mobile:
			var emp_r := HBoxContainer.new()
			emp_r.add_theme_constant_override("separation", 6)
			emp_r.add_child(MobileUiTheme.make_icon_rect("target", 15, MobileUiTheme.TEXT_MUTED))
			emp_r.add_child(_make_mobile_label("继续挑战球房踢馆与单球学院积累荣誉", 13, MobileUiTheme.TEXT_MUTED))
			_rank_reqs_box.add_child(emp_r)
		else:
			_rank_reqs_box.add_child(_make_label("◎ 继续挑战球房踢馆与单球学院积累荣誉", 13, MUTED_FG))
		return

	for r_var in reqs:
		if not (r_var is Dictionary):
			continue
		var r := r_var as Dictionary
		var ok := bool(r.get("ok", r.get("done", r.get("met", false))))
		var lbl_txt := str(r.get("label", r.get("text", "")))
		if _is_mobile:
			var row := HBoxContainer.new()
			row.add_theme_constant_override("separation", 7)
			row.add_child(MobileUiTheme.make_icon_rect(
				"check" if ok else "target",
				15,
				MobileUiTheme.SUCCESS_GREEN if ok else MobileUiTheme.TEXT_MUTED
			))
			var lbl := _make_mobile_label(
				lbl_txt,
				13,
				MobileUiTheme.SUCCESS_GREEN if ok else MobileUiTheme.TEXT_SECONDARY,
				false,
				ok
			)
			lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			row.add_child(lbl)
			_rank_reqs_box.add_child(row)
		else:
			var prefix := "✓ " if ok else "◎ "
			var col := OK_ACCENT if ok else Color(0.68, 0.74, 0.80)
			var lbl := _make_label(prefix + lbl_txt, 13, col)
			lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_rank_reqs_box.add_child(lbl)


func _rebuild_badges() -> void:
	for ch in _badges_grid.get_children():
		_badges_grid.remove_child(ch)
		ch.queue_free()

	var rs: Dictionary = _profile_data.get("rank_summary", {})
	var badges: Array = rs.get("badges", [])
	if badges.is_empty():
		var cs: Dictionary = _profile_data.get("career_stats", {})
		var wins := int(cs.get("wins", 0)) + int(cs.get("pvp_wins", 0))
		var max_run := int(cs.get("max_run", cs.get("best_run", 0)))
		var tour_c := int(_profile_data.get("tour_cleared_count", 0))
		var master_c := int(_profile_data.get("master_clear_count", 0))
		var disc_cnt := _count_discovered_callouts()
		badges = [
			{"name": "破晓开球", "unlocked": wins >= 1, "hint": "累计正式胜场达到 1 场"},
			{"name": "学院新秀", "unlocked": master_c >= 1, "hint": "学院获得 1 枚大师金章"},
			{"name": "清台好手", "unlocked": max_run >= 4, "hint": "历史最高连杆达到 4 杆"},
			{"name": "踢馆先驱", "unlocked": tour_c >= 3, "hint": "球房踢馆通关至少 3 站"},
			{"name": "神球猎手", "unlocked": disc_cnt >= 6, "hint": "点亮 6 类神球图鉴"},
			{"name": "球房传说", "unlocked": tour_c >= 5, "hint": "球房踢馆全通 5 站"},
		]

	if _badges_hdr_lbl != null:
		_badges_hdr_lbl.text = ("荣誉徽章 (%d)" % badges.size()) if _is_mobile else ("◆ 荣誉徽章 (%d)" % badges.size())

	for b_var in badges:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var unlocked := bool(b.get("unlocked", false))
		var b_name := str(b.get("name", ""))
		var b_hint := str(b.get("hint", b.get("desc", "")))

		var card: PanelContainer
		if _is_mobile:
			card = _make_street_card(
				MobileUiTheme.BG_ELEVATED if unlocked else MobileUiTheme.BG_CARD,
				MobileUiTheme.NEON_LIME if unlocked else MobileUiTheme.BORDER_SUBTLE,
				2 if unlocked else 1,
				3 if unlocked else 0,
				12,
				10,
				Vector2(3, 3) if unlocked else Vector2(2, 2)
			)
		else:
			card = _make_panel(
				Color(0.068, 0.112, 0.100, 0.94) if unlocked else Color(0.042, 0.060, 0.086, 0.80),
				GOLD_ACCENT if unlocked else Color(0.24, 0.34, 0.44, 0.44),
				10,
				12,
				10
			)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		card.custom_minimum_size = Vector2(0, 74)

		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 5 if _is_mobile else 4)
		card.add_child(v)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 6)
		v.add_child(top)
		if _is_mobile:
			top.add_child(MobileUiTheme.make_icon_rect(
				"star_fill" if unlocked else "star_empty",
				16,
				MobileUiTheme.NEON_LIME if unlocked else MobileUiTheme.TEXT_MUTED
			))
			var nl := _make_mobile_label(b_name, 14, MobileUiTheme.TEXT_PRIMARY if unlocked else MobileUiTheme.TEXT_MUTED, false, true)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			top.add_child(nl)
			if unlocked:
				top.add_child(MobileUiTheme.make_badge_pill("已获得", MobileUiTheme.SUCCESS_GREEN, MobileUiTheme.TEXT_DARK, "check"))
			else:
				top.add_child(MobileUiTheme.make_badge_pill("未达成", MobileUiTheme.BG_VOID, MobileUiTheme.TEXT_MUTED, "lock"))
		else:
			top.add_child(_make_label("★ " if unlocked else "☆ ", 15, GOLD_ACCENT if unlocked else MUTED_FG))
			var nl := _make_label(b_name, 14, Color(0.99, 0.98, 0.92) if unlocked else Color(0.64, 0.72, 0.80))
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			top.add_child(nl)
			top.add_child(_make_status_pill(
				"已获得" if unlocked else "未达成",
				Color(0.10, 0.30, 0.22, 0.95) if unlocked else Color(0.14, 0.18, 0.24, 0.88),
				OK_ACCENT if unlocked else MUTED_FG
			))

		var hl := _make_mobile_label(
			b_hint,
			11,
			MobileUiTheme.TEXT_SECONDARY if unlocked else MobileUiTheme.TEXT_MUTED
		) if _is_mobile else _make_label(b_hint, 11, Color(0.80, 0.90, 0.96) if unlocked else MUTED_FG)
		hl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		v.add_child(hl)

		_badges_grid.add_child(card)


func _rebuild_titles() -> void:
	for ch in _titles_flow.get_children():
		_titles_flow.remove_child(ch)
		ch.queue_free()

	var rs: Dictionary = _profile_data.get("rank_summary", {})
	var titles_var: Variant = rs.get("unlocked_titles", [])
	var titles: Array[String] = []
	if titles_var is Array:
		for t in (titles_var as Array):
			var ts := str(t).strip_edges()
			if not ts.is_empty() and not titles.has(ts):
				titles.append(ts)
	if titles.is_empty():
		titles.append(_equipped_title if not _equipped_title.is_empty() else "初入球房")

	for t_text in titles:
		var is_eq := (t_text == _equipped_title)
		var btn: Button
		if _is_mobile:
			if is_eq:
				btn = MobileUiTheme.make_icon_button("check", "%s · 已佩戴" % t_text, "lime", 13)
			else:
				btn = MobileUiTheme.make_icon_button("medal", t_text, "dark", 13)
			btn.custom_minimum_size = Vector2(0, 36)
		else:
			var btn_label := ("✓ %s（已佩戴）" % t_text) if is_eq else ("◆ %s" % t_text)
			btn = _make_base_button(btn_label, 13)
			btn.custom_minimum_size = Vector2(0, 32)
			var st := StyleBoxFlat.new()
			if is_eq:
				st.bg_color = Color(0.14, 0.42, 0.36, 0.96)
				st.border_color = GOLD_ACCENT
				st.set_border_width_all(2)
				btn.add_theme_color_override("font_color", Color(1.0, 0.98, 0.90))
			else:
				st.bg_color = Color(0.068, 0.110, 0.156, 0.90)
				st.border_color = Color(0.28, 0.56, 0.72, 0.56)
				st.set_border_width_all(1)
				btn.add_theme_color_override("font_color", Color(0.80, 0.90, 0.98))
			st.set_corner_radius_all(16)
			st.content_margin_left = 12
			st.content_margin_right = 12
			st.content_margin_top = 4
			st.content_margin_bottom = 4
			btn.add_theme_stylebox_override("normal", st)
			var hv := st.duplicate() as StyleBoxFlat
			hv.bg_color = st.bg_color.lightened(0.10)
			btn.add_theme_stylebox_override("hover", hv)
			btn.add_theme_stylebox_override("pressed", hv)
		var cap_t := t_text
		btn.pressed.connect(func() -> void:
			_equipped_title = cap_t
			_refresh_header_and_rank()
			_rebuild_titles()
			title_selected.emit(cap_t)
		)
		_titles_flow.add_child(btn)


func _rebuild_kpis() -> void:
	for ch in _kpi_grid.get_children():
		_kpi_grid.remove_child(ch)
		ch.queue_free()

	var cs: Dictionary = _profile_data.get("career_stats", {})
	var total_shots := int(cs.get("total_shots", 0))
	var pot_shots := int(cs.get("pot_shots", cs.get("pocket_shots", 0)))
	var pot_rate := float(cs.get("pot_rate", cs.get("pocket_rate", -1.0)))
	if pot_rate < 0.0:
		pot_rate = (float(pot_shots) / float(total_shots)) if total_shots > 0 else 0.0
	var pot_pct_str := ("%.1f%%" % (pot_rate * 100.0)) if total_shots > 0 else "0.0%"
	var max_run := int(cs.get("max_run", cs.get("best_run", 0)))
	var br := int(cs.get("break_and_run", cs.get("break_run_count", 0)))
	var ro := int(cs.get("run_out", cs.get("run_out_count", 0)))
	var tour_c := int(_profile_data.get("tour_cleared_count", 0))
	var master_c := int(_profile_data.get("master_clear_count", 0))
	var sandbox_c := int(_profile_data.get("sandbox_mastered_count", 0))
	var ghost_sum_var: Variant = _profile_data.get("ghost_summary", {})
	var ghost_sum: Dictionary = ghost_sum_var as Dictionary if ghost_sum_var is Dictionary else {}
	var ghost_max_cert := int(ghost_sum.get("max_certified_balls", _profile_data.get("ghost_max_certified", 0)))
	var daily_streak := int(ghost_sum.get("daily_streak_days", ghost_sum.get("streak_days", _profile_data.get("daily_streak", 0))))
	var daily_cleared := int(ghost_sum.get("daily_cleared_days", ghost_sum.get("total_cleared_days", _profile_data.get("daily_cleared_days", 0))))

	var ghost_cert_str := ("最高 %d 球" % ghost_max_cert) if ghost_max_cert > 0 else "未认证"

	var kpis: Array = [
		["进球杆占比", pot_pct_str, "%d / %d 杆" % [pot_shots, total_shots], MobileUiTheme.CYBER_CYAN if _is_mobile else CYAN_ACCENT],
		["历史最高连杆", "%d 杆" % max_run, "正式对局记录", MobileUiTheme.NEON_LIME if _is_mobile else GOLD_ACCENT],
		["炸清 / 接清", "%d / %d" % [br, ro], "一杆清台高光", MobileUiTheme.SUCCESS_GREEN if _is_mobile else OK_ACCENT],
		["踢馆进度", "%d / 5 站" % tour_c, "球房巡回挑战", MobileUiTheme.STREET_ORANGE if _is_mobile else GOLD_ACCENT],
		["学院大师金章", "%d / 15" % master_c, "无物理透视通关", MobileUiTheme.NEON_LIME if _is_mobile else Color(1.0, 0.78, 0.34)],
		["沙盒掌握球数", "%d 球" % sandbox_c, "自由练球累积", MobileUiTheme.CYBER_CYAN if _is_mobile else CYAN_ACCENT],
		["幽灵最高认证", ghost_cert_str, "抢 3 正式认证", MobileUiTheme.SUCCESS_GREEN if _is_mobile else OK_ACCENT],
		["每日首战连胜", "%d 天" % daily_streak, "累计通关 %d 天" % daily_cleared, MobileUiTheme.STREET_ORANGE if _is_mobile else GOLD_ACCENT],
	]

	for item in kpis:
		var accent_c := item[3] as Color
		var card: PanelContainer
		if _is_mobile:
			card = _make_street_card(MobileUiTheme.BG_CARD, accent_c, 1, 3, 12, 8, Vector2(3, 3))
		else:
			card = _make_panel(
				Color(0.046, 0.078, 0.114, 0.92),
				Color(accent_c.r, accent_c.g, accent_c.b, 0.56),
				10,
				12,
				8
			)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 2)
		card.add_child(v)
		if _is_mobile:
			v.add_child(_make_mobile_label(str(item[0]), 11, MobileUiTheme.TEXT_SECONDARY, false, true))
			v.add_child(_make_mobile_label(str(item[1]), 20, accent_c, false, false, true))
			v.add_child(_make_mobile_label(str(item[2]), 10, MobileUiTheme.TEXT_MUTED))
		else:
			v.add_child(_make_label(str(item[0]), 11, Color(0.76, 0.86, 0.94)))
			v.add_child(_make_label(str(item[1]), 19, accent_c))
			v.add_child(_make_label(str(item[2]), 10, MUTED_FG))
		_kpi_grid.add_child(card)


func _rebuild_codex() -> void:
	for ch in _codex_grid.get_children():
		_codex_grid.remove_child(ch)
		ch.queue_free()

	var codex_var: Variant = _profile_data.get("callout_codex", {})
	var codex_dict := codex_var as Dictionary if codex_var is Dictionary else {}
	var metas := _resolve_callout_metas()

	for meta in metas:
		var cid := str(meta.get("id", ""))
		var c_name := str(meta.get("name", meta.get("title", cid)))
		var c_desc := str(meta.get("desc", meta.get("subtitle", "")))
		var entry_var: Variant = codex_dict.get(cid, {})
		var entry := entry_var as Dictionary if entry_var is Dictionary else {}
		var count := int(entry.get("count", entry.get("total_count", 0)))
		var raw_tier := str(entry.get("tier", entry.get("medal", entry.get("status", "")))).to_lower()
		var tier_label := "未发现"
		var tier_col := MUTED_FG
		var mob_tier_col := MobileUiTheme.TEXT_MUTED
		var mob_pill_bg := MobileUiTheme.BG_VOID
		var mob_pill_fg := MobileUiTheme.TEXT_MUTED
		var mob_icon := "star_empty"
		var discovered := bool(entry.get("discovered", count > 0 or (raw_tier != "" and raw_tier != "undiscovered" and raw_tier != "locked")))

		if raw_tier == "gold" or raw_tier == "金章":
			tier_label = "金章"
			tier_col = GOLD_ACCENT
			mob_tier_col = MobileUiTheme.NEON_LIME
			mob_pill_bg = MobileUiTheme.NEON_LIME
			mob_pill_fg = MobileUiTheme.TEXT_DARK
			mob_icon = "trophy"
			discovered = true
		elif raw_tier == "silver" or raw_tier == "银章":
			tier_label = "银章"
			tier_col = SILVER_ACCENT
			mob_tier_col = MobileUiTheme.TEXT_PRIMARY
			mob_pill_bg = MobileUiTheme.TEXT_SECONDARY
			mob_pill_fg = MobileUiTheme.TEXT_DARK
			mob_icon = "medal"
			discovered = true
		elif raw_tier == "bronze" or raw_tier == "铜章":
			tier_label = "铜章"
			tier_col = BRONZE_ACCENT
			mob_tier_col = MobileUiTheme.STREET_ORANGE
			mob_pill_bg = MobileUiTheme.STREET_ORANGE
			mob_pill_fg = MobileUiTheme.TEXT_PRIMARY
			mob_icon = "medal"
			discovered = true
		elif discovered:
			tier_label = "已发现"
			tier_col = CYAN_ACCENT
			mob_tier_col = MobileUiTheme.CYBER_CYAN
			mob_pill_bg = MobileUiTheme.CYBER_CYAN
			mob_pill_fg = MobileUiTheme.TEXT_DARK
			mob_icon = "star_fill"

		var card: PanelContainer
		if _is_mobile:
			card = _make_street_card(
				MobileUiTheme.BG_ELEVATED if discovered else MobileUiTheme.BG_CARD,
				mob_tier_col if discovered else MobileUiTheme.BORDER_SUBTLE,
				2 if discovered else 1,
				3 if discovered else 0,
				12,
				9,
				Vector2(3, 3) if discovered else Vector2(2, 2)
			)
		else:
			card = _make_panel(
				Color(0.052, 0.088, 0.124, 0.92) if discovered else Color(0.036, 0.052, 0.074, 0.76),
				Color(tier_col.r, tier_col.g, tier_col.b, 0.68 if discovered else 0.34),
				10,
				12,
				9
			)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var v := VBoxContainer.new()
		v.add_theme_constant_override("separation", 4)
		card.add_child(v)

		var top := HBoxContainer.new()
		top.add_theme_constant_override("separation", 6)
		v.add_child(top)
		if _is_mobile:
			top.add_child(MobileUiTheme.make_icon_rect(mob_icon, 16, mob_tier_col))
			var nl := _make_mobile_label(c_name, 14, MobileUiTheme.TEXT_PRIMARY if discovered else MobileUiTheme.TEXT_MUTED, false, true)
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			top.add_child(nl)
			top.add_child(MobileUiTheme.make_badge_pill(tier_label, mob_pill_bg, mob_pill_fg))
		else:
			var star_mark := "★ " if tier_label == "金章" else ("◆ " if discovered else "☆ ")
			top.add_child(_make_label(star_mark, 13, tier_col))
			var nl := _make_label(c_name, 14, Color(0.97, 0.99, 1.0) if discovered else Color(0.62, 0.70, 0.78))
			nl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			nl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			top.add_child(nl)
			top.add_child(_make_status_pill(
				tier_label,
				Color(tier_col.r * 0.25, tier_col.g * 0.25, tier_col.b * 0.25, 0.94),
				tier_col
			))

		var dl := _make_mobile_label(c_desc, 11, MobileUiTheme.TEXT_SECONDARY if discovered else MobileUiTheme.TEXT_MUTED) if _is_mobile else _make_label(c_desc, 11, Color(0.76, 0.86, 0.94) if discovered else MUTED_FG)
		dl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		v.add_child(dl)

		var cl := _make_mobile_label("正式累计 %d 次" % count, 11, MobileUiTheme.NEON_LIME if count > 0 else MobileUiTheme.TEXT_MUTED, false, false, true) if _is_mobile else _make_label("正式累计 %d 次" % count, 11, GOLD_ACCENT.lightened(0.2) if count > 0 else MUTED_FG)
		v.add_child(cl)

		_codex_grid.add_child(card)


func _rebuild_weakness() -> void:
	if _weakness_list == null:
		return
	for ch in _weakness_list.get_children():
		_weakness_list.remove_child(ch)
		ch.queue_free()

	var raw_var: Variant = _profile_data.get("weakness_items", [])
	var items: Array = []
	var has_samples := false
	if raw_var is Array:
		for it in (raw_var as Array):
			if it is Dictionary:
				var d := it as Dictionary
				items.append(d)
				if int(d.get("count", 0)) > 0:
					has_samples = true

	var display_items: Array = items
	if not has_samples:
		if _weakness_banner_lbl != null:
			_weakness_banner_lbl.text = "暂无足够失误样本，先为你推荐 3 项基础核心专项练！" if _is_mobile else "◎ 暂无足够失误样本，先为你推荐 3 项基础核心专项练！"
			_weakness_banner_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if _is_mobile else GOLD_ACCENT)
		if display_items.is_empty():
			display_items = STARTER_WEAKNESS_DRILLS.duplicate(true)
	else:
		if _weakness_banner_lbl != null:
			_weakness_banner_lbl.text = "已根据你的近期失误样本按占比从高到低自动排序" if _is_mobile else "◆ 已根据你的近期失误样本按占比从高到低自动排序"
			_weakness_banner_lbl.add_theme_color_override("font_color", MobileUiTheme.SUCCESS_GREEN if _is_mobile else OK_ACCENT)

	var rank_idx := 0
	for item_var in display_items:
		if not (item_var is Dictionary):
			continue
		var item := (item_var as Dictionary).duplicate(true)
		rank_idx += 1
		var arch_id := str(item.get("archetype_id", "starter_%d" % rank_idx))
		var title := str(item.get("title", arch_id))
		var desc := str(item.get("desc", ""))
		var tip := str(item.get("coaching_tip", item.get("drill_title", "")))
		var cnt := int(item.get("count", 0))
		var raw_ratio := float(item.get("ratio", 0.0))
		var ratio := raw_ratio / 100.0 if raw_ratio > 1.0 else raw_ratio
		ratio = clampf(ratio, 0.0, 1.0)
		var is_starter := bool(item.get("is_starter", cnt <= 0 and not has_samples))

		var card: PanelContainer
		if _is_mobile:
			card = _make_street_card(
				MobileUiTheme.BG_CARD,
				MobileUiTheme.STREET_ORANGE if (rank_idx == 1 and not is_starter) else MobileUiTheme.BORDER_STRONG,
				2 if (rank_idx == 1 and not is_starter) else 1,
				0,
				14,
				10,
				Vector2(4, 4)
			)
		else:
			card = _make_panel(
				Color(0.048, 0.080, 0.118, 0.94),
				Color(0.96, 0.78, 0.30, 0.62) if (rank_idx == 1 and not is_starter) else Color(0.28, 0.56, 0.72, 0.52),
				10,
				14,
				10
			)
		card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		card.add_child(row)

		# Rank badge
		var badge_txt := "基础" if is_starter else ("#%d" % rank_idx)
		if _is_mobile:
			var r_bg := MobileUiTheme.CYBER_CYAN if is_starter else (MobileUiTheme.STREET_ORANGE if rank_idx == 1 else MobileUiTheme.BG_ELEVATED)
			var r_fg := MobileUiTheme.TEXT_DARK if is_starter else (MobileUiTheme.TEXT_PRIMARY if rank_idx == 1 else MobileUiTheme.NEON_LIME)
			var rank_box := PanelContainer.new()
			rank_box.custom_minimum_size = Vector2(64, 0)
			rank_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			rank_box.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(r_bg, MobileUiTheme.TEXT_DARK if is_starter else r_fg))
			var rl := _make_mobile_label(badge_txt, 16, r_fg, true)
			rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rank_box.add_child(rl)
			row.add_child(rank_box)
		else:
			var badge_col := CYAN_ACCENT if is_starter else (GOLD_ACCENT if rank_idx == 1 else Color(0.84, 0.90, 0.96))
			var rank_box := _make_panel(
				Color(0.08, 0.14, 0.20, 0.94),
				Color(badge_col.r, badge_col.g, badge_col.b, 0.72),
				8,
				10,
				8
			)
			rank_box.custom_minimum_size = Vector2(62, 0)
			rank_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var rl := _make_label(badge_txt, 16, badge_col)
			rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rank_box.add_child(rl)
			row.add_child(rank_box)

		# Middle info + progress bar
		var info := VBoxContainer.new()
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		info.add_theme_constant_override("separation", 5 if _is_mobile else 4)
		row.add_child(info)

		var top_r := HBoxContainer.new()
		top_r.add_theme_constant_override("separation", 8)
		info.add_child(top_r)
		var tl := _make_mobile_label(title, 16, MobileUiTheme.TEXT_PRIMARY, false, true) if _is_mobile else _make_label(title, 16, Color(0.98, 0.99, 1.0))
		top_r.add_child(tl)
		if is_starter:
			if _is_mobile:
				top_r.add_child(MobileUiTheme.make_badge_pill("推荐基础", MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_DARK))
			else:
				top_r.add_child(_make_status_pill("推荐基础", Color(0.08, 0.22, 0.30, 0.94), CYAN_ACCENT))
		else:
			if _is_mobile:
				top_r.add_child(MobileUiTheme.make_badge_pill(
					"%d 次 · %.0f%%" % [cnt, ratio * 100.0],
					MobileUiTheme.STREET_ORANGE if rank_idx == 1 else MobileUiTheme.BG_ELEVATED,
					MobileUiTheme.TEXT_PRIMARY if rank_idx == 1 else MobileUiTheme.NEON_LIME
				))
			else:
				top_r.add_child(_make_status_pill(
					"%d 次 · %.0f%%" % [cnt, ratio * 100.0],
					Color(0.28, 0.16, 0.08, 0.94),
					Color(1.0, 0.78, 0.36)
				))

		# Ratio bar
		if _is_mobile:
			var fill_c := MobileUiTheme.CYBER_CYAN if is_starter else (MobileUiTheme.STREET_ORANGE if rank_idx == 1 else MobileUiTheme.NEON_LIME)
			var bar_val := 2 if is_starter else maxi(1, int(round(ratio * 100.0)))
			var bar_max := 5 if is_starter else 100
			info.add_child(MobileUiTheme.make_stat_bar("推荐" if is_starter else "占比", bar_val, bar_max, fill_c))
		else:
			var bar_bg := ColorRect.new()
			bar_bg.custom_minimum_size = Vector2(0, 7)
			bar_bg.color = Color(0.10, 0.16, 0.24, 0.92)
			bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
			info.add_child(bar_bg)

			var bar_fill := ColorRect.new()
			bar_fill.anchor_left = 0.0
			bar_fill.anchor_top = 0.0
			bar_fill.anchor_bottom = 1.0
			bar_fill.anchor_right = 0.18 if is_starter else clampf(ratio, 0.04, 1.0)
			bar_fill.color = CYAN_ACCENT if is_starter else (GOLD_ACCENT if rank_idx == 1 else Color(0.96, 0.56, 0.34))
			bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			bar_bg.add_child(bar_fill)

		if not desc.is_empty():
			var dl := _make_mobile_label(desc, 12, MobileUiTheme.TEXT_SECONDARY) if _is_mobile else _make_label(desc, 12, Color(0.80, 0.90, 0.96))
			dl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			info.add_child(dl)
		if not tip.is_empty():
			if _is_mobile:
				var tip_row := HBoxContainer.new()
				tip_row.add_theme_constant_override("separation", 5)
				tip_row.add_child(MobileUiTheme.make_icon_rect("tip", 13, MobileUiTheme.SUCCESS_GREEN if not is_starter else MobileUiTheme.CYBER_CYAN))
				var tip_l := _make_mobile_label(tip, 11, MobileUiTheme.SUCCESS_GREEN if not is_starter else MobileUiTheme.TEXT_MUTED)
				tip_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				tip_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				tip_row.add_child(tip_l)
				info.add_child(tip_row)
			else:
				var tip_l := _make_label("◆ " + tip, 11, OK_ACCENT if not is_starter else MUTED_FG)
				tip_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
				info.add_child(tip_l)

		# Right action button
		var drill_btn: Button
		if _is_mobile:
			drill_btn = MobileUiTheme.make_icon_button("play", "专项练习", "lime", 14)
			drill_btn.custom_minimum_size = Vector2(132, 42)
		else:
			drill_btn = _make_accent_button("▶ 专项练习", Color(0.12, 0.52, 0.44), false, 14)
			drill_btn.custom_minimum_size = Vector2(126, 40)
		drill_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var cap_id := arch_id
		var cap_item := item.duplicate(true)
		drill_btn.pressed.connect(func() -> void:
			close_modal()
			weakness_drill_requested.emit(cap_id, cap_item)
		)
		row.add_child(drill_btn)

		_weakness_list.add_child(card)


func _resolve_callout_metas() -> Array:
	var raw: Variant = _profile_data.get("callout_metas", [])
	var out: Array = []
	if raw is Array and not (raw as Array).is_empty():
		for item in (raw as Array):
			if item is Dictionary:
				out.append(item)
	elif raw is Dictionary and not (raw as Dictionary).is_empty():
		var d := raw as Dictionary
		for fallback in FALLBACK_CALLOUT_METAS:
			var fid := str(fallback["id"])
			if d.has(fid) and d[fid] is Dictionary:
				var m := (d[fid] as Dictionary).duplicate()
				if not m.has("id"):
					m["id"] = fid
				out.append(m)
		for k in d.keys():
			var ks := str(k)
			var exists := false
			for e in out:
				if str(e.get("id", "")) == ks:
					exists = true
					break
			if not exists and d[k] is Dictionary:
				var m := (d[k] as Dictionary).duplicate()
				m["id"] = ks
				out.append(m)
	if out.is_empty():
		return FALLBACK_CALLOUT_METAS.duplicate(true)
	return out


func _count_discovered_callouts() -> int:
	var codex_var: Variant = _profile_data.get("callout_codex", {})
	if not (codex_var is Dictionary):
		return 0
	var cnt := 0
	for v in (codex_var as Dictionary).values():
		if v is Dictionary:
			var d := v as Dictionary
			var c := int(d.get("count", d.get("total_count", 0)))
			var raw_tier := str(d.get("tier", d.get("medal", d.get("status", "")))).to_lower()
			if bool(d.get("discovered", false)) or c > 0 or (raw_tier != "" and raw_tier != "undiscovered" and raw_tier != "locked"):
				cnt += 1
	return cnt


func _update_responsive_layout() -> void:
	if _modal == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var vp_sz := vp.get_visible_rect().size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		return
	var mw := clampf(vp_sz.x - (44.0 if _is_mobile else 56.0), 520.0, 1220.0 if _is_mobile else 1180.0)
	var mh := clampf(vp_sz.y - (28.0 if _is_mobile else 36.0), 360.0, 684.0 if _is_mobile else 680.0)
	_modal.custom_minimum_size = Vector2(mw, mh)
	if _modal_mat != null:
		_modal_mat.set_shader_parameter("panel_size", Vector2(mw, mh))
	if _root_vbox != null:
		_root_vbox.add_theme_constant_override("separation", 7 if vp_sz.y < 760.0 else 10)
	if _badges_grid != null:
		_badges_grid.columns = 3 if mw >= 860.0 else 2
	if _kpi_grid != null:
		_kpi_grid.columns = 4 if mw >= 860.0 else 2
	if _codex_grid != null:
		_codex_grid.columns = 3 if mw >= 860.0 else 2


func _make_street_card(
	bg_col: Color,
	border_col: Color,
	border_w: int = 1,
	top_w: int = 0,
	pad_h: int = 12,
	pad_v: int = 10,
	shadow_off: Vector2 = Vector2(3, 3)
) -> PanelContainer:
	var p := PanelContainer.new()
	var st := MobileUiTheme.make_panel_style(bg_col, border_col, border_w, top_w, 4, shadow_off)
	st.content_margin_left = pad_h
	st.content_margin_right = pad_h
	st.content_margin_top = pad_v
	st.content_margin_bottom = pad_v
	p.add_theme_stylebox_override("panel", st)
	return p


func _make_mobile_label(
	text: String,
	font_size: int,
	col: Color,
	display_italic: bool = false,
	bold: bool = false,
	mono_num: bool = false
) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if display_italic:
		lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	elif mono_num:
		lbl.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	elif bold:
		lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	else:
		lbl.add_theme_font_override("font", MobileUiTheme.get_body_font())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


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
