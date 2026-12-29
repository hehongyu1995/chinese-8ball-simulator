class_name PreMatchModal
extends CanvasLayer

## Dark-glass pre-match briefing & cue/tip loadout modal (Desktop) and
## Scheme B Neon Street Techwear VS Pre-Match Arcade Briefing (Mobile).
## Implements progressive disclosure: concise plain-language briefing first,
## physical specs collapsed by default, and repeat challenges collapse the cue grid
## into a single "沿用上次配杆" strip for one-tap launch.
## Strictly zero Emoji; uses only bundled NotoSansSC safe symbols.

signal match_confirmed(launch_config: Dictionary)
signal practice_table_requested(table_id: String, aim_mode: String, allow_top_down: bool)
signal closed()

const GOLD_ACCENT := Color(1.0, 0.82, 0.30)
const CYAN_ACCENT := Color(0.26, 0.86, 1.0)
const OK_ACCENT := Color(0.36, 0.96, 0.72)
const AMBER_WARN := Color(1.0, 0.76, 0.32)
const MUTED_FG := Color(0.56, 0.66, 0.76)

const CUE_WEIGHT_LABELS := {
	"maple_classic": "19oz",
	"ash_snooker": "17.5oz",
	"carbon_ld": "19oz",
	"heavy_power": "21oz",
}

const CUE_PLAIN_TRAITS := {
	"maple_classic": "均衡手感",
	"ash_snooker": "细尖灵动",
	"carbon_ld": "极低让点",
	"heavy_power": "重杆爆发",
}

const TIP_SHORT_TAGS := {
	"tip_soft": "软 S · 咬球",
	"tip_medium": "中 M · 均衡",
	"tip_hard": "硬 H · 爆发",
}

const TIP_PLAIN_TRAITS := {
	"tip_soft": "大范围加塞",
	"tip_medium": "均衡稳控",
	"tip_hard": "高弹直传",
}

var _ui_font: Font = null
var _mobile_ui: bool = false
var _root: Control = null
var _modal: PanelContainer = null
var _root_vbox: VBoxContainer = null

var _title_lbl: Label = null
var _subtitle_lbl: Label = null
var _mobile_mode_badge: PanelContainer = null
var _mobile_mode_badge_lbl: Label = null
var _mobile_meta_pills: HBoxContainer = null
var _mobile_table_name_lbl: Label = null
var _mobile_table_tags_row: HBoxContainer = null
var _mobile_footer_pills: HBoxContainer = null
var _mobile_opp_quote_lbl: Label = null

var _table_preview_holder: Control = null
var _table_preview_frame: PanelContainer = null
var _opp_card_panel: PanelContainer = null
var _opp_avatar_frame: PanelContainer = null
var _opp_avatar_holder: Control = null
var _opp_name_lbl: Label = null
var _opp_title_lbl: Label = null
var _opp_stats_grid: GridContainer = null
var _lock_pill: PanelContainer = null
var _diff_lbl: Label = null
var _rule_lbl: Label = null
var _ai_lbl: Label = null
var _phys_toggle_btn: Button = null
var _phys_details_panel: PanelContainer = null
var _phys_details_lbl: Label = null

var _loadout_collapsed_bar: PanelContainer = null
var _loadout_summary_lbl: Label = null
var _loadout_expanded_panel: PanelContainer = null
var _cue_row: HBoxContainer = null
var _tip_row: HBoxContainer = null
var _collapse_loadout_btn: Button = null

var _warmup_btn: Button = null
var _confirm_btn: Button = null

var _context: Dictionary = {}
var _table_id: String = EquipmentCatalog.DEFAULT_TABLE_ID
var _cue_id: String = EquipmentCatalog.DEFAULT_CUE_ID
var _tip_id: String = EquipmentCatalog.DEFAULT_TIP_ID
var _lock_table: bool = false
var _is_repeat: bool = false
var _phys_expanded: bool = false
var _loadout_expanded: bool = true
var _tex_cache: Dictionary = {}


func _init() -> void:
	layer = 30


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
	_root.visible = false


func open_modal(context: Dictionary) -> void:
	if _root == null:
		return
	_context = context.duplicate(true)
	var req_table := str(_context.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	var req_cue := str(_context.get("cue_id", EquipmentCatalog.DEFAULT_CUE_ID))
	var req_tip := str(_context.get("tip_id", EquipmentCatalog.DEFAULT_TIP_ID))
	_table_id = req_table if EquipmentCatalog.is_valid_table_id(req_table) else EquipmentCatalog.DEFAULT_TABLE_ID
	_cue_id = req_cue if EquipmentCatalog.is_valid_cue_id(req_cue) else EquipmentCatalog.DEFAULT_CUE_ID
	_tip_id = req_tip if EquipmentCatalog.is_valid_tip_id(req_tip) else EquipmentCatalog.DEFAULT_TIP_ID
	_lock_table = bool(_context.get("lock_table", false))
	_is_repeat = bool(_context.get("is_repeat", false))
	_phys_expanded = false
	_loadout_expanded = not _is_repeat
	_update_responsive_layout()
	_refresh_all()
	_root.visible = true


func open_for_ghost(cfg: Dictionary) -> void:
	var sub_mode := GhostChallengeMode.parse_sub_mode(cfg.get("sub_mode", GhostChallengeMode.GhostSubMode.CERTIFIED))
	var req_table := str(cfg.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	var table_id := req_table if EquipmentCatalog.is_valid_table_id(req_table) else EquipmentCatalog.DEFAULT_TABLE_ID
	var t_data := EquipmentCatalog.get_table(table_id)
	var t_name := str(t_data.get("name", "星牌标准赛台"))
	var ball_count := clampi(int(cfg.get("ball_count", 5)), GhostLayoutGenerator.MIN_BALL_COUNT, GhostLayoutGenerator.MAX_BALL_COUNT)
	var race_to := clampi(int(cfg.get("race_to", 3)), 1, 5)
	var daily_id := str(cfg.get("daily_id", "")).strip_edges()

	var title_txt := str(cfg.get("title", "")).strip_edges()
	var sub_txt := str(cfg.get("subtitle", "")).strip_edges()
	var rule_txt := str(cfg.get("rule_summary", "")).strip_edges()
	var ai_txt := str(cfg.get("ai_summary", "")).strip_edges()
	var cue_adv := str(cfg.get("cue_advice", "")).strip_edges()

	if title_txt.is_empty():
		match sub_mode:
			GhostChallengeMode.GhostSubMode.DAILY_FIRST:
				title_txt = "◆ 每日幽灵首战 · 战前选杆"
			GhostChallengeMode.GhostSubMode.DAILY_BEST:
				title_txt = "◆ 每日幽灵刷分 · 战前选杆"
			_:
				title_txt = "◆ 幽灵认证挑战 · 战前选杆"

	if sub_txt.is_empty():
		if not daily_id.is_empty():
			sub_txt = "%s · %s · %d 球幽灵 · 抢 %d 局" % [daily_id, t_name, ball_count, race_to]
		else:
			sub_txt = "%s · %d 球幽灵 · 抢 %d 局" % [t_name, ball_count, race_to]

	if rule_txt.is_empty():
		var max_aim := str(cfg.get("max_aim_mode", ""))
		var aim_note := "禁用物理透视"
		if max_aim == "pro_none":
			aim_note = "全程职业盲打（冲无辅荣誉）"
		elif max_aim == "sight_line":
			aim_note = "仅限老炮准星 / 职业盲打"
		rule_txt = "抢 %d 局 · 仅首杆自由球 · 断杆幽灵得 1 局 · %s · 本场锁定所选球杆与皮头" % [race_to, aim_note]

	if ai_txt.is_empty():
		match sub_mode:
			GhostChallengeMode.GhostSubMode.DAILY_FIRST:
				ai_txt = "今日唯一正式首战，进局即锁死球杆与皮头并计入连胜天数"
			GhostChallengeMode.GhostSubMode.DAILY_BEST:
				ai_txt = "自由刷分冲击今日最佳比分与最少杆数，不覆盖首战记录"
			_:
				ai_txt = "一杆清台胜幽灵 · 连续走位与低失误率是通关关键"

	if cue_adv.is_empty():
		cue_adv = "紧袋或快呢台推荐低碳低让点前节配中/软皮头以稳控走位。"

	var ctx := cfg.duplicate(true)
	ctx["mode_kind"] = "ghost"
	ctx["sub_mode"] = sub_mode
	ctx["table_id"] = table_id
	ctx["ball_count"] = ball_count
	ctx["race_to"] = race_to
	ctx["lock_table"] = true
	ctx["allow_warmup_trial"] = false
	ctx["title"] = title_txt
	ctx["subtitle"] = sub_txt
	ctx["diff_summary"] = str(cfg.get("diff_summary", t_data.get("feel_summary", "")))
	ctx["rule_summary"] = rule_txt
	ctx["ai_summary"] = ai_txt
	ctx["cue_advice"] = cue_adv
	open_modal(ctx)


func close_modal() -> void:
	if _root == null or not _root.visible:
		return
	_root.visible = false
	closed.emit()


func is_open() -> bool:
	return _root != null and _root.visible


func set_loadout_expanded(expanded: bool) -> void:
	_loadout_expanded = expanded
	if _root != null:
		_refresh_loadout_visibility()


func get_current_loadout() -> Dictionary:
	return {
		"table_id": _table_id,
		"cue_id": _cue_id,
		"tip_id": _tip_id,
	}


static func get_all_static_ui_strings() -> Array[String]:
	var strings: Array[String] = [
		"◆ 战前简报与选杆",
		"◆ 幽灵认证挑战 · 战前选杆",
		"◆ 每日幽灵首战 · 战前选杆",
		"◆ 每日幽灵刷分 · 战前选杆",
		"返回 (Esc)",
		"◆ 本站锁定球台",
		"本台特点：",
		"本场规则：",
		"对手与选杆参考：",
		"▶ 展开物理详参",
		"◎ 收起物理详参",
		"沿用上次配杆：",
		"更换球杆/皮头",
		"◆ 选择球杆与皮头",
		"收起",
		"前节",
		"后把",
		"软 S · 咬球",
		"中 M · 均衡",
		"硬 H · 爆发",
		"◆ 同规则试台",
		"▶ 执杆上台",
		"▶ 沿用配置 · 一键开赛",
		"顺逆毛",
		"无顺逆毛",
		"袋口",
		"台速",
		"库弹",
		"杆重",
		"让点",
		"弹性",
		"打点半径",
		"· 物理参数真实生效，零隐藏辅助",
		"守擂对手",
		"准度",
		"进攻",
		"走位",
		"防守",
		"准",
		"攻",
		"走",
		"防",
		# Mobile Scheme B strings
		"VS // 踢馆备战",
		"VS // 自由约战",
		"GHOST // 幽灵清台",
		"战前简报",
		"返回",
		"锁定赛台",
		"禁俯视",
		"展开详参",
		"收起详参",
		"出战配杆",
		"选择球杆与皮头",
		"更换配杆",
		"同规则试台",
		"立刻开战",
		"沿用配杆 · 立刻开战",
		"均衡手感",
		"细尖灵动",
		"极低让点",
		"重杆爆发",
		"大范围加塞",
		"均衡稳控",
		"高弹直传",
		"单局",
		"抢2",
		"抢3",
		"抢5",
		"球幽灵",
		"对手情报：",
	]
	strings.append_array(EquipmentCatalog.get_all_ui_strings())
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
# DESKTOP BUILD (Preserved intact)
# ===========================================================================
func _build_ui() -> void:
	_root = Control.new()
	_root.name = "PreMatchModalRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.014, 0.022, 0.036, 0.76)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_modal = PanelContainer.new()
	_modal.name = "PreMatchModalPanel"
	_modal.custom_minimum_size = Vector2(1100, 620)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var m_style := StyleBoxFlat.new()
	m_style.bg_color = Color(0.038, 0.060, 0.092, 0.96)
	m_style.border_color = Color(0.96, 0.78, 0.30, 0.78)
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

	# Header
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	_root_vbox.add_child(hdr)

	_title_lbl = _make_label("◆ 战前简报与选杆", 21, Color(0.98, 0.99, 1.0))
	hdr.add_child(_title_lbl)

	var sub_pill := _make_panel(
		Color(0.062, 0.112, 0.156, 0.92),
		Color(0.28, 0.84, 0.96, 0.56),
		12,
		12,
		4
	)
	sub_pill.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sub_pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_subtitle_lbl = _make_label("", 13, Color(0.76, 0.94, 1.0))
	_subtitle_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_subtitle_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_pill.add_child(_subtitle_lbl)
	hdr.add_child(sub_pill)

	var back_btn := _make_accent_button("返回 (Esc)", Color(0.20, 0.25, 0.32), false, 14)
	back_btn.custom_minimum_size = Vector2(104, 36)
	back_btn.pressed.connect(close_modal)
	hdr.add_child(back_btn)

	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_root_vbox.add_child(body_scroll)

	var body_v := VBoxContainer.new()
	body_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_v.add_theme_constant_override("separation", 10)
	body_scroll.add_child(body_v)

	# Briefing card
	var brief_card := _make_panel(
		Color(0.032, 0.052, 0.080, 0.92),
		Color(0.26, 0.50, 0.66, 0.55),
		12,
		14,
		12
	)
	body_v.add_child(brief_card)

	var brief_v := VBoxContainer.new()
	brief_v.add_theme_constant_override("separation", 8)
	brief_card.add_child(brief_v)

	var brief_top := HBoxContainer.new()
	brief_top.add_theme_constant_override("separation", 16)
	brief_v.add_child(brief_top)

	_table_preview_frame = PanelContainer.new()
	_table_preview_frame.custom_minimum_size = Vector2(222, 114)
	_table_preview_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var pf_st := StyleBoxFlat.new()
	pf_st.bg_color = Color(0.18, 0.14, 0.10)
	pf_st.border_color = GOLD_ACCENT
	pf_st.set_border_width_all(2)
	pf_st.set_corner_radius_all(8)
	pf_st.set_content_margin_all(2)
	_table_preview_frame.add_theme_stylebox_override("panel", pf_st)
	brief_top.add_child(_table_preview_frame)

	_table_preview_holder = Control.new()
	_table_preview_holder.custom_minimum_size = Vector2(216, 108)
	_table_preview_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table_preview_frame.add_child(_table_preview_holder)

	_opp_card_panel = _make_panel(
		Color(0.042, 0.068, 0.104, 0.94),
		Color(0.32, 0.56, 0.72, 0.58),
		10,
		10,
		8
	)
	_opp_card_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_opp_card_panel.visible = false
	brief_top.add_child(_opp_card_panel)

	var opp_row := HBoxContainer.new()
	opp_row.add_theme_constant_override("separation", 10)
	opp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_opp_card_panel.add_child(opp_row)

	_opp_avatar_frame = PanelContainer.new()
	_opp_avatar_frame.custom_minimum_size = Vector2(100, 100)
	_opp_avatar_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var oa_st := StyleBoxFlat.new()
	oa_st.bg_color = Color(0.042, 0.064, 0.098, 0.98)
	oa_st.border_color = GOLD_ACCENT
	oa_st.set_border_width_all(2)
	oa_st.set_corner_radius_all(8)
	oa_st.set_content_margin_all(2)
	_opp_avatar_frame.add_theme_stylebox_override("panel", oa_st)
	opp_row.add_child(_opp_avatar_frame)

	_opp_avatar_holder = Control.new()
	_opp_avatar_holder.custom_minimum_size = Vector2(96, 96)
	_opp_avatar_holder.clip_contents = true
	_opp_avatar_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_opp_avatar_frame.add_child(_opp_avatar_holder)

	var opp_meta := VBoxContainer.new()
	opp_meta.custom_minimum_size = Vector2(142, 0)
	opp_meta.alignment = BoxContainer.ALIGNMENT_CENTER
	opp_meta.add_theme_constant_override("separation", 4)
	opp_meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	opp_row.add_child(opp_meta)

	_opp_name_lbl = _make_label("", 15, GOLD_ACCENT)
	_opp_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opp_meta.add_child(_opp_name_lbl)

	_opp_title_lbl = _make_label("", 11, Color(0.80, 0.90, 0.98))
	_opp_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opp_meta.add_child(_opp_title_lbl)

	_opp_stats_grid = GridContainer.new()
	_opp_stats_grid.columns = 2
	_opp_stats_grid.add_theme_constant_override("h_separation", 5)
	_opp_stats_grid.add_theme_constant_override("v_separation", 4)
	_opp_stats_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	opp_meta.add_child(_opp_stats_grid)

	_lock_pill = _make_status_pill("◆ 本站锁定球台", Color(0.30, 0.20, 0.05, 0.94), AMBER_WARN)
	_lock_pill.visible = false

	var brief_info := VBoxContainer.new()
	brief_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brief_info.alignment = BoxContainer.ALIGNMENT_CENTER
	brief_info.add_theme_constant_override("separation", 7)
	brief_top.add_child(brief_info)

	_diff_lbl = _make_label("", 14, Color(0.92, 0.97, 1.0))
	_diff_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief_info.add_child(_diff_lbl)

	_rule_lbl = _make_label("", 14, GOLD_ACCENT.lightened(0.12))
	_rule_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief_info.add_child(_rule_lbl)

	_ai_lbl = _make_label("", 14, Color(0.76, 0.92, 1.0))
	_ai_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	brief_info.add_child(_ai_lbl)

	var toggle_row := HBoxContainer.new()
	toggle_row.add_theme_constant_override("separation", 10)
	brief_info.add_child(toggle_row)

	_phys_toggle_btn = _make_accent_button("▶ 展开物理详参", Color(0.10, 0.22, 0.32), false, 12)
	_phys_toggle_btn.custom_minimum_size = Vector2(142, 28)
	_phys_toggle_btn.pressed.connect(func() -> void:
		_phys_expanded = not _phys_expanded
		_refresh_phys_details()
	)
	toggle_row.add_child(_phys_toggle_btn)

	toggle_row.add_child(_lock_pill)

	_phys_details_panel = _make_panel(
		Color(0.022, 0.036, 0.056, 0.92),
		Color(0.26, 0.48, 0.62, 0.45),
		8,
		12,
		8
	)
	_phys_details_panel.visible = false
	brief_v.add_child(_phys_details_panel)

	_phys_details_lbl = _make_label("", 12, Color(0.84, 0.94, 1.0))
	_phys_details_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_phys_details_panel.add_child(_phys_details_lbl)

	_loadout_collapsed_bar = _make_panel(
		Color(0.046, 0.082, 0.118, 0.94),
		Color(0.28, 0.72, 0.86, 0.56),
		10,
		14,
		10
	)
	body_v.add_child(_loadout_collapsed_bar)

	var c_row := HBoxContainer.new()
	c_row.add_theme_constant_override("separation", 12)
	_loadout_collapsed_bar.add_child(c_row)

	_loadout_summary_lbl = _make_label("", 14, Color(0.95, 0.98, 1.0))
	_loadout_summary_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loadout_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	c_row.add_child(_loadout_summary_lbl)

	var expand_btn := _make_accent_button("更换球杆/皮头", Color(0.14, 0.36, 0.50), false, 13)
	expand_btn.custom_minimum_size = Vector2(138, 34)
	expand_btn.pressed.connect(func() -> void: set_loadout_expanded(true))
	c_row.add_child(expand_btn)

	_loadout_expanded_panel = _make_panel(
		Color(0.030, 0.048, 0.074, 0.90),
		Color(0.24, 0.44, 0.58, 0.48),
		12,
		14,
		10
	)
	body_v.add_child(_loadout_expanded_panel)

	var l_v := VBoxContainer.new()
	l_v.add_theme_constant_override("separation", 10)
	_loadout_expanded_panel.add_child(l_v)

	var l_hdr := HBoxContainer.new()
	l_hdr.add_theme_constant_override("separation", 10)
	l_v.add_child(l_hdr)
	l_hdr.add_child(_make_label("◆ 选择球杆与皮头", 15, GOLD_ACCENT))
	var l_sp := Control.new()
	l_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l_hdr.add_child(l_sp)
	_collapse_loadout_btn = _make_accent_button("收起", Color(0.18, 0.24, 0.32), false, 12)
	_collapse_loadout_btn.custom_minimum_size = Vector2(72, 28)
	_collapse_loadout_btn.pressed.connect(func() -> void: set_loadout_expanded(false))
	l_hdr.add_child(_collapse_loadout_btn)

	_cue_row = HBoxContainer.new()
	_cue_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cue_row.add_theme_constant_override("separation", 10)
	l_v.add_child(_cue_row)

	_tip_row = HBoxContainer.new()
	_tip_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tip_row.add_theme_constant_override("separation", 10)
	l_v.add_child(_tip_row)

	var footer_panel := _make_panel(
		Color(0.032, 0.054, 0.082, 0.94),
		Color(0.28, 0.52, 0.66, 0.48),
		10,
		14,
		10
	)
	_root_vbox.add_child(footer_panel)

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	footer_panel.add_child(footer)

	_warmup_btn = _make_accent_button("◆ 同规则试台", Color(0.14, 0.38, 0.54), false, 14)
	_warmup_btn.custom_minimum_size = Vector2(150, 42)
	_warmup_btn.pressed.connect(_on_warmup_pressed)
	footer.add_child(_warmup_btn)

	var note_lbl := _make_label("· 物理参数真实生效，零隐藏辅助", 12, MUTED_FG)
	note_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	note_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(note_lbl)

	_confirm_btn = _make_accent_button("▶ 执杆上台", Color(0.14, 0.58, 0.42), false, 15)
	_confirm_btn.custom_minimum_size = Vector2(226, 42)
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	footer.add_child(_confirm_btn)


# ===========================================================================
# MOBILE SCHEME B BUILD (VS Arcade Pre-Match Briefing & Loadout Deck)
# ===========================================================================
func _build_mobile_ui() -> void:
	_root = Control.new()
	_root.name = "PreMatchModalRoot"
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
	_modal.name = "PreMatchModalPanel"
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
		MobileUiTheme.NEON_LIME, 0.036, 0.028, 0.12, 0.18, 0.07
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

	# Header: Skewed Mode Sticker + Title + Meta Format Pills + Return
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 12)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	_root_vbox.add_child(hdr)

	_mobile_mode_badge = PanelContainer.new()
	_mobile_mode_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mobile_mode_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_mobile_mode_badge.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(
		MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK
	))
	_mobile_mode_badge_lbl = _make_mobile_label(
		"VS // 踢馆备战",
		12,
		MobileUiTheme.TEXT_DARK,
		MobileUiTheme.get_display_italic_font()
	)
	_mobile_mode_badge.add_child(_mobile_mode_badge_lbl)
	hdr.add_child(_mobile_mode_badge)

	_title_lbl = _make_mobile_label(
		"战前简报",
		21,
		MobileUiTheme.TEXT_PRIMARY,
		MobileUiTheme.get_display_italic_font()
	)
	hdr.add_child(_title_lbl)

	_mobile_meta_pills = HBoxContainer.new()
	_mobile_meta_pills.add_theme_constant_override("separation", 8)
	_mobile_meta_pills.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hdr.add_child(_mobile_meta_pills)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(hdr_sp)

	_subtitle_lbl = _make_mobile_label("", 12, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_body_font())
	_subtitle_lbl.visible = false
	hdr.add_child(_subtitle_lbl)

	var back_btn := MobileUiTheme.make_icon_button("close", "返回", "dark", 14)
	back_btn.custom_minimum_size = Vector2(96, 38)
	back_btn.focus_mode = Control.FOCUS_NONE
	back_btn.pressed.connect(close_modal)
	hdr.add_child(back_btn)

	# Scrollable body (fits without scrolling at 1600x720, scrolls gracefully on shorter viewports)
	var body_scroll := ScrollContainer.new()
	body_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	MobileUiTheme.style_scroll_container(body_scroll, MobileUiTheme.NEON_LIME)
	_root_vbox.add_child(body_scroll)

	var body_v := VBoxContainer.new()
	body_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_v.add_theme_constant_override("separation", 10)
	body_scroll.add_child(body_v)

	# Upper VS Arena Briefing Banner
	var brief_card := PanelContainer.new()
	var bc_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_STRONG, 2, 0, 4, Vector2(4, 4)
	)
	bc_st.content_margin_left = 14
	bc_st.content_margin_right = 14
	bc_st.content_margin_top = 12
	bc_st.content_margin_bottom = 12
	brief_card.add_theme_stylebox_override("panel", bc_st)
	body_v.add_child(brief_card)

	var brief_v := VBoxContainer.new()
	brief_v.add_theme_constant_override("separation", 8)
	brief_card.add_child(brief_v)

	var brief_top := HBoxContainer.new()
	brief_top.add_theme_constant_override("separation", 14)
	brief_v.add_child(brief_top)

	# 1) Highlighted Large Opponent VS Card (shown on Tour, hidden on Custom PVE & Ghost)
	_opp_card_panel = PanelContainer.new()
	_opp_card_panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_opp_card_panel.visible = false
	var oc_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID, MobileUiTheme.NEON_LIME, 2, 0, 4, Vector2(3, 3)
	)
	oc_st.content_margin_left = 10
	oc_st.content_margin_right = 12
	oc_st.content_margin_top = 10
	oc_st.content_margin_bottom = 10
	_opp_card_panel.add_theme_stylebox_override("panel", oc_st)
	brief_top.add_child(_opp_card_panel)

	var opp_row := HBoxContainer.new()
	opp_row.add_theme_constant_override("separation", 12)
	opp_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_opp_card_panel.add_child(opp_row)

	_opp_avatar_frame = PanelContainer.new()
	_opp_avatar_frame.custom_minimum_size = Vector2(174, 174)
	_opp_avatar_frame.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var oa_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME, 2, 0, 3, Vector2(3, 3)
	)
	oa_st.set_content_margin_all(2)
	_opp_avatar_frame.add_theme_stylebox_override("panel", oa_st)
	opp_row.add_child(_opp_avatar_frame)

	_opp_avatar_holder = Control.new()
	_opp_avatar_holder.custom_minimum_size = Vector2(166, 166)
	_opp_avatar_holder.clip_contents = true
	_opp_avatar_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_opp_avatar_frame.add_child(_opp_avatar_holder)

	var opp_meta := VBoxContainer.new()
	opp_meta.custom_minimum_size = Vector2(174, 0)
	opp_meta.alignment = BoxContainer.ALIGNMENT_CENTER
	opp_meta.add_theme_constant_override("separation", 5)
	opp_meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	opp_row.add_child(opp_meta)

	_opp_name_lbl = _make_mobile_label("", 22, MobileUiTheme.NEON_LIME, MobileUiTheme.get_display_italic_font())
	_opp_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opp_meta.add_child(_opp_name_lbl)

	_opp_title_lbl = _make_mobile_label("", 12, MobileUiTheme.TEXT_SECONDARY, MobileUiTheme.get_bold_font())
	_opp_title_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opp_meta.add_child(_opp_title_lbl)

	_mobile_opp_quote_lbl = _make_mobile_label("", 11, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_body_font())
	_mobile_opp_quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mobile_opp_quote_lbl.max_lines_visible = 2
	opp_meta.add_child(_mobile_opp_quote_lbl)

	_opp_stats_grid = GridContainer.new()
	_opp_stats_grid.columns = 2
	_opp_stats_grid.add_theme_constant_override("h_separation", 6)
	_opp_stats_grid.add_theme_constant_override("v_separation", 5)
	_opp_stats_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	opp_meta.add_child(_opp_stats_grid)

	# 2) Clean Table Cloth Showcase Column
	var tbl_col := VBoxContainer.new()
	tbl_col.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tbl_col.add_theme_constant_override("separation", 6)
	brief_top.add_child(tbl_col)

	_table_preview_frame = PanelContainer.new()
	_table_preview_frame.custom_minimum_size = Vector2(236, 120)
	var pf_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID, MobileUiTheme.BORDER_STRONG, 2, 0, 3, Vector2(2, 2)
	)
	pf_st.set_content_margin_all(2)
	_table_preview_frame.add_theme_stylebox_override("panel", pf_st)
	tbl_col.add_child(_table_preview_frame)

	_table_preview_holder = Control.new()
	_table_preview_holder.custom_minimum_size = Vector2(228, 112)
	_table_preview_holder.clip_contents = true
	_table_preview_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table_preview_frame.add_child(_table_preview_holder)

	_mobile_table_name_lbl = _make_mobile_label("", 13, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_bold_font())
	_mobile_table_name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	tbl_col.add_child(_mobile_table_name_lbl)

	_mobile_table_tags_row = HBoxContainer.new()
	_mobile_table_tags_row.add_theme_constant_override("separation", 6)
	tbl_col.add_child(_mobile_table_tags_row)

	# 3) Right: Plain-Language Intel Stack + Collapsible Physics Spec Toggle
	var brief_info := VBoxContainer.new()
	brief_info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	brief_info.alignment = BoxContainer.ALIGNMENT_CENTER
	brief_info.add_theme_constant_override("separation", 8)
	brief_top.add_child(brief_info)

	_diff_lbl = _add_mobile_intel_row(brief_info, "table", MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_PRIMARY)
	_rule_lbl = _add_mobile_intel_row(brief_info, "info", MobileUiTheme.NEON_LIME, MobileUiTheme.NEON_LIME.lerp(MobileUiTheme.TEXT_PRIMARY, 0.35))
	_ai_lbl = _add_mobile_intel_row(brief_info, "cue", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_SECONDARY)
	_ai_lbl.max_lines_visible = 3

	var toggle_row := HBoxContainer.new()
	toggle_row.add_theme_constant_override("separation", 8)
	brief_info.add_child(toggle_row)

	_phys_toggle_btn = MobileUiTheme.make_icon_button("info", "展开详参", "ghost", 12)
	_phys_toggle_btn.custom_minimum_size = Vector2(114, 30)
	_phys_toggle_btn.focus_mode = Control.FOCUS_NONE
	_phys_toggle_btn.pressed.connect(func() -> void:
		_phys_expanded = not _phys_expanded
		_refresh_phys_details()
	)
	toggle_row.add_child(_phys_toggle_btn)

	_lock_pill = MobileUiTheme.make_badge_pill("锁定赛台", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY, "lock")
	_lock_pill.visible = false
	toggle_row.add_child(_lock_pill)

	# Collapsible physics spec drawer (hidden by default so zero dev jargon on screen)
	_phys_details_panel = PanelContainer.new()
	var pd_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_VOID, MobileUiTheme.BORDER_SUBTLE, 1, 0, 3, Vector2.ZERO
	)
	pd_st.content_margin_left = 12
	pd_st.content_margin_right = 12
	pd_st.content_margin_top = 8
	pd_st.content_margin_bottom = 8
	_phys_details_panel.add_theme_stylebox_override("panel", pd_st)
	_phys_details_panel.visible = false
	brief_v.add_child(_phys_details_panel)

	_phys_details_lbl = _make_mobile_label("", 12, MobileUiTheme.TEXT_SECONDARY, MobileUiTheme.get_mono_num_font())
	_phys_details_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_phys_details_panel.add_child(_phys_details_lbl)

	# Loadout Section A: Repeat Quick Strip
	_loadout_collapsed_bar = PanelContainer.new()
	var lcb_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_ELEVATED, MobileUiTheme.CYBER_CYAN, 2, 0, 4, Vector2(3, 3)
	)
	lcb_st.content_margin_left = 14
	lcb_st.content_margin_right = 14
	lcb_st.content_margin_top = 10
	lcb_st.content_margin_bottom = 10
	_loadout_collapsed_bar.add_theme_stylebox_override("panel", lcb_st)
	body_v.add_child(_loadout_collapsed_bar)

	var c_row := HBoxContainer.new()
	c_row.add_theme_constant_override("separation", 10)
	c_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_loadout_collapsed_bar.add_child(c_row)

	c_row.add_child(MobileUiTheme.make_icon_rect("cue", 18, MobileUiTheme.NEON_LIME))
	_loadout_summary_lbl = _make_mobile_label("", 14, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_bold_font())
	_loadout_summary_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_loadout_summary_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	c_row.add_child(_loadout_summary_lbl)

	var expand_btn := MobileUiTheme.make_icon_button("cue", "更换配杆", "dark", 13)
	expand_btn.custom_minimum_size = Vector2(126, 36)
	expand_btn.focus_mode = Control.FOCUS_NONE
	expand_btn.pressed.connect(func() -> void: set_loadout_expanded(true))
	c_row.add_child(expand_btn)

	# Loadout Section B: Expanded Cue Cards + Tip Capsules
	_loadout_expanded_panel = PanelContainer.new()
	var lep_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_STRONG, 2, 0, 4, Vector2(3, 3)
	)
	lep_st.content_margin_left = 14
	lep_st.content_margin_right = 14
	lep_st.content_margin_top = 10
	lep_st.content_margin_bottom = 10
	_loadout_expanded_panel.add_theme_stylebox_override("panel", lep_st)
	body_v.add_child(_loadout_expanded_panel)

	var l_v := VBoxContainer.new()
	l_v.add_theme_constant_override("separation", 9)
	_loadout_expanded_panel.add_child(l_v)

	var l_hdr := HBoxContainer.new()
	l_hdr.add_theme_constant_override("separation", 8)
	l_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	l_v.add_child(l_hdr)
	l_hdr.add_child(MobileUiTheme.make_icon_rect("cue", 17, MobileUiTheme.NEON_LIME))
	l_hdr.add_child(_make_mobile_label("出战配杆", 15, MobileUiTheme.TEXT_PRIMARY, MobileUiTheme.get_display_italic_font()))
	l_hdr.add_child(_make_mobile_label("选择球杆与皮头", 12, MobileUiTheme.TEXT_MUTED, MobileUiTheme.get_body_font()))
	var l_sp := Control.new()
	l_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	l_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l_hdr.add_child(l_sp)
	_collapse_loadout_btn = MobileUiTheme.make_icon_button("close", "收起", "ghost", 12)
	_collapse_loadout_btn.custom_minimum_size = Vector2(78, 28)
	_collapse_loadout_btn.focus_mode = Control.FOCUS_NONE
	_collapse_loadout_btn.pressed.connect(func() -> void: set_loadout_expanded(false))
	l_hdr.add_child(_collapse_loadout_btn)

	_cue_row = HBoxContainer.new()
	_cue_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cue_row.add_theme_constant_override("separation", 10)
	l_v.add_child(_cue_row)

	_tip_row = HBoxContainer.new()
	_tip_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_tip_row.add_theme_constant_override("separation", 10)
	l_v.add_child(_tip_row)

	# Bottom Footer Action Bar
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

	var foot_back := MobileUiTheme.make_icon_button("close", "返回", "dark", 14)
	foot_back.custom_minimum_size = Vector2(98, 44)
	foot_back.focus_mode = Control.FOCUS_NONE
	foot_back.pressed.connect(close_modal)
	footer.add_child(foot_back)

	_warmup_btn = MobileUiTheme.make_icon_button("sandbox", "同规则试台", "cyan", 14)
	_warmup_btn.custom_minimum_size = Vector2(146, 44)
	_warmup_btn.focus_mode = Control.FOCUS_NONE
	_warmup_btn.pressed.connect(_on_warmup_pressed)
	footer.add_child(_warmup_btn)

	_mobile_footer_pills = HBoxContainer.new()
	_mobile_footer_pills.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_mobile_footer_pills.alignment = BoxContainer.ALIGNMENT_CENTER
	_mobile_footer_pills.add_theme_constant_override("separation", 8)
	footer.add_child(_mobile_footer_pills)

	_confirm_btn = _make_mobile_centered_cta_button("bolt", "立刻开战", "lime", 17, 18)
	_confirm_btn.custom_minimum_size = Vector2(246, 48)
	_confirm_btn.pressed.connect(_on_confirm_pressed)
	footer.add_child(_confirm_btn)


func _add_mobile_intel_row(parent: VBoxContainer, icon_name: String, icon_col: Color, text_col: Color) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN
	parent.add_child(row)

	var ic := MobileUiTheme.make_icon_rect(icon_name, 16, icon_col)
	ic.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	row.add_child(ic)

	var lbl := _make_mobile_label("", 13, text_col, MobileUiTheme.get_body_font())
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.max_lines_visible = 2
	row.add_child(lbl)
	return lbl


func _refresh_all() -> void:
	var title_txt := str(_context.get("title", "")).strip_edges()
	if _mobile_ui:
		var clean_title := MobileUiTheme.sanitize_mobile_text(title_txt)
		_title_lbl.text = clean_title if not clean_title.is_empty() else "战前简报"
		_refresh_mobile_header_badges()
	else:
		_title_lbl.text = title_txt if not title_txt.is_empty() else "◆ 战前简报与选杆"
	_subtitle_lbl.text = MobileUiTheme.sanitize_mobile_text(str(_context.get("subtitle", ""))) if _mobile_ui else str(_context.get("subtitle", ""))

	_rebuild_table_preview()
	_rebuild_opponent_briefing()

	var table_data := EquipmentCatalog.get_table(_table_id)
	var diff_txt := str(_context.get("diff_summary", "")).strip_edges()
	if diff_txt.is_empty():
		diff_txt = str(table_data.get("feel_summary", ""))
	_diff_lbl.text = "本台特点：" + (MobileUiTheme.sanitize_mobile_text(diff_txt) if _mobile_ui else diff_txt)

	var rule_txt := str(_context.get("rule_summary", "")).strip_edges()
	var clean_rule := rule_txt if not rule_txt.is_empty() else "标准中式八球规则"
	_rule_lbl.text = "本场规则：" + (MobileUiTheme.sanitize_mobile_text(clean_rule) if _mobile_ui else clean_rule)

	var ai_txt := str(_context.get("ai_summary", "")).strip_edges()
	var cue_adv := str(_context.get("cue_advice", "")).strip_edges()
	var combined_ai := ai_txt
	if not cue_adv.is_empty():
		combined_ai = (ai_txt + " · " + cue_adv) if not ai_txt.is_empty() else cue_adv
	if _mobile_ui:
		_ai_lbl.text = "对手情报：" + MobileUiTheme.sanitize_mobile_text(combined_ai if not combined_ai.is_empty() else "按习惯自由搭配球杆与皮头")
	else:
		_ai_lbl.text = "对手与选杆参考：" + (combined_ai if not combined_ai.is_empty() else "按习惯选择前节与皮头硬度")

	_lock_pill.visible = _lock_table
	_warmup_btn.visible = bool(_context.get("allow_warmup_trial", false))
	if _mobile_ui:
		_set_centered_btn_text(_confirm_btn, "沿用配杆 · 立刻开战" if _is_repeat else "立刻开战")
	else:
		_confirm_btn.text = "▶ 沿用配置 · 一键开赛" if _is_repeat else "▶ 执杆上台"

	_refresh_phys_details()
	_rebuild_cue_cards()
	_rebuild_tip_capsules()
	_refresh_loadout_summary()
	_refresh_loadout_visibility()


func _refresh_mobile_header_badges() -> void:
	if _mobile_mode_badge == null or _mobile_meta_pills == null:
		return
	var mode_kind := str(_context.get("mode_kind", "tour"))
	var badge_bg := MobileUiTheme.NEON_LIME
	var badge_fg := MobileUiTheme.TEXT_DARK
	var badge_txt := "VS // 踢馆备战"
	if mode_kind == "custom_pve":
		badge_bg = MobileUiTheme.CYBER_CYAN
		badge_fg = MobileUiTheme.TEXT_DARK
		badge_txt = "VS // 自由约战"
	elif mode_kind == "ghost":
		badge_bg = MobileUiTheme.HOT_MAGENTA
		badge_fg = MobileUiTheme.TEXT_PRIMARY
		badge_txt = "GHOST // 幽灵清台"

	_mobile_mode_badge.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(
		badge_bg, MobileUiTheme.TEXT_DARK if badge_bg.get_luminance() > 0.45 else badge_bg.lightened(0.28)
	))
	_mobile_mode_badge_lbl.text = badge_txt
	_mobile_mode_badge_lbl.add_theme_color_override("font_color", badge_fg)

	for ch in _mobile_meta_pills.get_children():
		_mobile_meta_pills.remove_child(ch)
		ch.queue_free()

	var t_data := EquipmentCatalog.get_table(_table_id)
	var t_spec: Dictionary = t_data.get("table_spec_overrides", {})
	var t_phys: Dictionary = t_data.get("physics_overrides", {})
	var corner_mm := int(round(float(t_spec.get("corner_opening", 0.085)) * 1000.0))
	var mu_nap := float(t_phys.get("mu_nap", 0.0))

	var race_to := int(_context.get("race_to", 0))
	var allow_td := bool(_context.get("allow_top_down", true))
	var sid := str(_context.get("station_id", ""))
	if not sid.is_empty() and TourCatalog.is_valid_station_id(sid):
		var st := TourCatalog.get_station(sid)
		if race_to <= 0:
			race_to = int(st.get("race_to", 2))
		allow_td = bool(st.get("allow_top_down", true))
	if race_to <= 0:
		race_to = 1

	var race_str := "单局" if race_to <= 1 else ("抢%d" % race_to)
	var format_str := "%dmm · %s" % [corner_mm, race_str]
	if mode_kind == "ghost":
		var bc := int(_context.get("ball_count", 5))
		format_str = "%dmm · %d球幽灵 · %s" % [corner_mm, bc, race_str]

	_mobile_meta_pills.add_child(MobileUiTheme.make_badge_pill(
		format_str, MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK, "trophy"
	))
	if mu_nap > 0.0:
		_mobile_meta_pills.add_child(MobileUiTheme.make_badge_pill(
			"顺逆毛", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY, ""
		))
	if not allow_td:
		_mobile_meta_pills.add_child(MobileUiTheme.make_badge_pill(
			"禁俯视", MobileUiTheme.HOT_MAGENTA, MobileUiTheme.TEXT_PRIMARY, "cam_top"
		))


func _rebuild_table_preview() -> void:
	for ch in _table_preview_holder.get_children():
		_table_preview_holder.remove_child(ch)
		ch.queue_free()

	var table_data := EquipmentCatalog.get_table(_table_id)
	var vis: Dictionary = table_data.get("visual", {})
	var spec: Dictionary = table_data.get("table_spec_overrides", {})
	var phys: Dictionary = table_data.get("physics_overrides", {})
	var wood_tint: Color = vis.get("wood_tint", Color(0.75, 0.65, 0.55))
	var metal_col: Color = vis.get("metal_color", Color(0.82, 0.80, 0.72))

	var pf_st := _table_preview_frame.get_theme_stylebox("panel") as StyleBoxFlat
	if pf_st != null:
		if _mobile_ui:
			pf_st.border_color = MobileUiTheme.STREET_ORANGE if _lock_table else MobileUiTheme.BORDER_STRONG
		else:
			pf_st.bg_color = wood_tint.darkened(0.62)
			pf_st.border_color = AMBER_WARN if _lock_table else metal_col.lerp(wood_tint, 0.45)

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = vis.get("base", Color(0.14, 0.48, 0.22))
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table_preview_holder.add_child(bg)

	var tr := TextureRect.new()
	tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tr.texture = _load_texture(str(vis.get("cloth_tex", "")))
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table_preview_holder.add_child(tr)

	var corner_mm := int(round(float(spec.get("corner_opening", 0.085)) * 1000.0))
	var mu_nap := float(phys.get("mu_nap", 0.0))

	if _mobile_ui:
		# Put table name and tags cleanly below the texture preview (zero border collision)
		if _mobile_table_name_lbl != null:
			_mobile_table_name_lbl.text = str(table_data.get("name", ""))
		if _mobile_table_tags_row != null:
			for ch in _mobile_table_tags_row.get_children():
				_mobile_table_tags_row.remove_child(ch)
				ch.queue_free()
			_mobile_table_tags_row.add_child(_make_mobile_chip(
				"%dMM" % corner_mm,
				MobileUiTheme.BG_VOID,
				MobileUiTheme.CYBER_CYAN,
				MobileUiTheme.CYBER_CYAN
			))
			if mu_nap > 0.0:
				_mobile_table_tags_row.add_child(_make_mobile_chip(
					"顺逆毛",
					Color("2C180C"),
					MobileUiTheme.STREET_ORANGE,
					MobileUiTheme.STREET_ORANGE
				))
		return

	var mm_badge := _make_mini_badge("%dmm" % corner_mm, Color(0.03, 0.05, 0.08, 0.86), Color(0.95, 0.98, 1.0))
	mm_badge.anchor_left = 0.0
	mm_badge.anchor_top = 1.0
	mm_badge.anchor_right = 0.0
	mm_badge.anchor_bottom = 1.0
	mm_badge.offset_left = 5
	mm_badge.offset_top = -22
	mm_badge.offset_right = 52
	mm_badge.offset_bottom = -4
	_table_preview_holder.add_child(mm_badge)

	if mu_nap > 0.0:
		var nap_b := _make_mini_badge("顺逆毛", Color(0.32, 0.20, 0.05, 0.92), GOLD_ACCENT)
		nap_b.anchor_left = 1.0
		nap_b.anchor_top = 0.0
		nap_b.anchor_right = 1.0
		nap_b.anchor_bottom = 0.0
		nap_b.offset_left = -54
		nap_b.offset_top = 4
		nap_b.offset_right = -4
		nap_b.offset_bottom = 22
		_table_preview_holder.add_child(nap_b)


func _rebuild_opponent_briefing() -> void:
	if _opp_card_panel == null:
		return
	var sid := str(_context.get("station_id", "")).strip_edges()
	var opp := OpponentCatalog.get_opponent_for_station(sid) if not sid.is_empty() else {}
	if opp.is_empty():
		_opp_card_panel.visible = false
		return

	_opp_card_panel.visible = true
	var opp_id := str(opp.get("id", ""))
	var opp_display := str(opp.get("display_name", "守擂对手"))
	var opp_short := str(opp.get("short_name", opp_display))
	var opp_title := str(opp.get("title", ""))
	var opp_quote := str(opp.get("quote", ""))
	var raw_accent: Variant = opp.get("accent_color", GOLD_ACCENT)
	var accent: Color = (raw_accent as Color) if (raw_accent is Color) else GOLD_ACCENT
	var stats: Dictionary = opp.get("stats", {})

	var card_st := _opp_card_panel.get_theme_stylebox("panel") as StyleBoxFlat
	if card_st != null:
		card_st.border_color = accent if _mobile_ui else Color(accent.r, accent.g, accent.b, 0.64)
	var av_st := _opp_avatar_frame.get_theme_stylebox("panel") as StyleBoxFlat
	if av_st != null:
		av_st.border_color = accent

	for ch in _opp_avatar_holder.get_children():
		_opp_avatar_holder.remove_child(ch)
		ch.queue_free()

	var fb_bg := ColorRect.new()
	fb_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	fb_bg.color = Color(
		lerpf(0.06, accent.r, 0.18),
		lerpf(0.09, accent.g, 0.18),
		lerpf(0.14, accent.b, 0.18),
		1.0
	)
	fb_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_opp_avatar_holder.add_child(fb_bg)

	var initial_char := opp_short.substr(0, 1) if not opp_short.is_empty() else opp_display.substr(0, 1)
	var initial_lbl := _make_mobile_label(initial_char, 40, accent.lightened(0.18), MobileUiTheme.get_display_italic_font()) if _mobile_ui else _make_label(initial_char, 32, accent.lightened(0.18))
	initial_lbl.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	initial_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	initial_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_opp_avatar_holder.add_child(initial_lbl)

	var p_tex := _load_texture(OpponentCatalog.get_expression_texture_path(opp_id, "idle"))
	if p_tex != null:
		initial_lbl.visible = false
		var tr := TextureRect.new()
		tr.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		tr.texture = p_tex
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_opp_avatar_holder.add_child(tr)

	if _mobile_ui:
		var vs_tag := PanelContainer.new()
		vs_tag.anchor_left = 0.0
		vs_tag.anchor_top = 0.0
		vs_tag.anchor_right = 0.0
		vs_tag.anchor_bottom = 0.0
		vs_tag.offset_left = 6
		vs_tag.offset_top = 6
		vs_tag.offset_right = 46
		vs_tag.offset_bottom = 26
		vs_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var vst := MobileUiTheme.make_skew_tag_style(MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK)
		vst.content_margin_left = 6
		vst.content_margin_right = 6
		vst.content_margin_top = 1
		vst.content_margin_bottom = 1
		vst.shadow_offset = Vector2(2, 2)
		vs_tag.add_theme_stylebox_override("panel", vst)
		var vsl := _make_mobile_label("VS", 11, MobileUiTheme.TEXT_DARK, MobileUiTheme.get_display_italic_font())
		vsl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vs_tag.add_child(vsl)
		_opp_avatar_holder.add_child(vs_tag)

	_opp_name_lbl.text = opp_display
	_opp_name_lbl.add_theme_color_override("font_color", accent.lightened(0.18 if _mobile_ui else 0.12))
	_opp_title_lbl.text = opp_title if not opp_title.is_empty() else "守擂对手"
	if _mobile_opp_quote_lbl != null:
		_mobile_opp_quote_lbl.text = ("「%s」" % opp_quote) if not opp_quote.is_empty() else ""

	for ch in _opp_stats_grid.get_children():
		_opp_stats_grid.remove_child(ch)
		ch.queue_free()

	var stat_items := [
		["准", int(stats.get("accuracy", 75)), MobileUiTheme.NEON_LIME],
		["攻", int(stats.get("offense", 75)), MobileUiTheme.STREET_ORANGE],
		["走", int(stats.get("position", 75)), MobileUiTheme.CYBER_CYAN],
		["防", int(stats.get("defense", 75)), MobileUiTheme.HOT_MAGENTA],
	]
	for item in stat_items:
		var k_txt: String = str(item[0])
		var val: int = clampi(int(item[1]), 0, 100)
		if _mobile_ui:
			var scol: Color = item[2]
			var pill := PanelContainer.new()
			pill.custom_minimum_size = Vector2(78, 24)
			pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var pst := MobileUiTheme.make_panel_style(
				MobileUiTheme.BG_CARD, Color(scol.r, scol.g, scol.b, 0.55), 1, 0, 2, Vector2.ZERO
			)
			pst.content_margin_left = 7
			pst.content_margin_right = 7
			pst.content_margin_top = 2
			pst.content_margin_bottom = 2
			pill.add_theme_stylebox_override("panel", pst)
			var l := _make_mobile_label("%s %d" % [k_txt, val], 12, scol, MobileUiTheme.get_mono_num_font())
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			pill.add_child(l)
			_opp_stats_grid.add_child(pill)
		else:
			var tier_col := Color(0.62, 0.72, 0.82)
			if val >= 90:
				tier_col = GOLD_ACCENT
			elif val >= 85:
				tier_col = CYAN_ACCENT
			elif val >= 60:
				tier_col = OK_ACCENT.lerp(CYAN_ACCENT, 0.25)
			var pill := _make_panel(
				Color(0.024, 0.040, 0.064, 0.92),
				Color(tier_col.r, tier_col.g, tier_col.b, 0.45),
				6,
				6,
				2
			)
			pill.custom_minimum_size = Vector2(66, 0)
			pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var l := _make_label("%s %d" % [k_txt, val], 11, tier_col.lightened(0.10))
			l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			pill.add_child(l)
			_opp_stats_grid.add_child(pill)


func _refresh_phys_details() -> void:
	_phys_details_panel.visible = _phys_expanded
	if _mobile_ui:
		_phys_toggle_btn.text = "收起详参" if _phys_expanded else "展开详参"
	else:
		_phys_toggle_btn.text = "◎ 收起物理详参" if _phys_expanded else "▶ 展开物理详参"
	var t_data := EquipmentCatalog.get_table(_table_id)
	var c_data := EquipmentCatalog.get_cue(_cue_id)
	var tp_data := EquipmentCatalog.get_tip(_tip_id)
	var t_spec: Dictionary = t_data.get("table_spec_overrides", {})
	var t_phys: Dictionary = t_data.get("physics_overrides", {})
	var c_phys: Dictionary = c_data.get("physics_overrides", {})
	var tp_phys: Dictionary = tp_data.get("physics_overrides", {})

	var corner_mm := int(round(float(t_spec.get("corner_opening", 0.085)) * 1000.0))
	var side_mm := int(round(float(t_spec.get("side_opening", 0.087)) * 1000.0))
	var mu_r := float(t_phys.get("mu_r", 0.015))
	var e_c := float(t_phys.get("e_c", 0.78))
	var mu_nap := float(t_phys.get("mu_nap", 0.0))
	var k_squirt := float(c_phys.get("k_squirt", 0.065))
	var e_tip := float(tp_phys.get("e_tip", 0.72))
	var max_off := float(tp_phys.get("max_tip_offset", 0.80))
	var w_lbl := str(CUE_WEIGHT_LABELS.get(_cue_id, "%.2fkg" % float(c_phys.get("cue_mass", 0.54))))
	var nap_str := ("顺逆毛 %.4f" % mu_nap) if mu_nap > 0.0 else "无顺逆毛"

	_phys_details_lbl.text = "袋口 %d/%dmm · 台速 %.3f · 库弹 %.2f · %s · 杆重 %s · 让点 %.3f · 皮头弹性 %.2f · 打点半径 %.2fR" % [
		corner_mm,
		side_mm,
		mu_r,
		e_c,
		nap_str,
		w_lbl,
		k_squirt,
		e_tip,
		max_off,
	]


func _rebuild_cue_cards() -> void:
	for ch in _cue_row.get_children():
		_cue_row.remove_child(ch)
		ch.queue_free()

	for cue_data in EquipmentCatalog.get_all_cues():
		if _mobile_ui:
			_cue_row.add_child(_build_mobile_cue_card(cue_data))
		else:
			_cue_row.add_child(_build_desktop_cue_card(cue_data))


func _build_mobile_cue_card(cue_data: Dictionary) -> Button:
	var cid := str(cue_data.get("id", ""))
	var selected := (cid == _cue_id)
	var vis: Dictionary = cue_data.get("visual", {})
	var phys: Dictionary = cue_data.get("physics_overrides", {})

	var card := Button.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(210, 148)
	card.focus_mode = Control.FOCUS_NONE
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.pressed.connect(func() -> void:
		_cue_id = cid
		_rebuild_cue_cards()
		_refresh_loadout_summary()
		_refresh_phys_details()
	)

	var st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_ELEVATED if selected else MobileUiTheme.BG_VOID,
		MobileUiTheme.NEON_LIME if selected else MobileUiTheme.BORDER_STRONG,
		2 if selected else 1,
		4 if selected else 0,
		4,
		Vector2(3, 3) if selected else Vector2.ZERO
	)
	st.set_content_margin_all(0)
	card.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.06)
	card.add_theme_stylebox_override("hover", hv)
	card.add_theme_stylebox_override("pressed", hv)
	card.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_top = 8
	v.offset_right = -10
	v.offset_bottom = -8
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	# Dual shaft + joint + butt swatch strip
	var sw_frame := PanelContainer.new()
	sw_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sf_st := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_PANEL,
		MobileUiTheme.NEON_LIME if selected else MobileUiTheme.BORDER_SUBTLE,
		1,
		0,
		2,
		Vector2.ZERO
	)
	sf_st.set_content_margin_all(1)
	sw_frame.add_theme_stylebox_override("panel", sf_st)
	v.add_child(sw_frame)

	var duo := HBoxContainer.new()
	duo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duo.add_theme_constant_override("separation", 0)
	sw_frame.add_child(duo)

	duo.add_child(_make_tex_half(str(vis.get("shaft_tex", "")), vis.get("shaft_tint", Color.WHITE), "前节", 74))
	var joint := ColorRect.new()
	joint.custom_minimum_size = Vector2(6, 74)
	joint.color = vis.get("joint_color", Color(0.84, 0.72, 0.40))
	joint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duo.add_child(joint)
	duo.add_child(_make_tex_half(str(vis.get("butt_tex", "")), vis.get("butt_tint", Color.WHITE), "后把", 74))

	# Name + check icon
	var n_row := HBoxContainer.new()
	n_row.add_theme_constant_override("separation", 5)
	n_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(n_row)

	var c_name := _short_name(str(cue_data.get("name", "")))
	var name_lbl := _make_mobile_label(
		c_name,
		13,
		MobileUiTheme.NEON_LIME if selected else MobileUiTheme.TEXT_PRIMARY,
		MobileUiTheme.get_bold_font()
	)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	n_row.add_child(name_lbl)

	if selected:
		n_row.add_child(MobileUiTheme.make_icon_rect("check", 14, MobileUiTheme.NEON_LIME))

	# Plain-language trait chips (no raw k_squirt float)
	var tip_mm := float(phys.get("cue_tip_radius", 0.0063)) * 2000.0
	var w_lbl := str(CUE_WEIGHT_LABELS.get(cid, ""))
	var trait_lbl := str(CUE_PLAIN_TRAITS.get(cid, "均衡手感"))
	var meta_lbl := _make_mobile_label(
		"%s · %s · %.1fmm" % [trait_lbl, w_lbl, tip_mm],
		11,
		MobileUiTheme.CYBER_CYAN if selected else MobileUiTheme.TEXT_MUTED,
		MobileUiTheme.get_body_font()
	)
	meta_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(meta_lbl)

	return card


func _build_desktop_cue_card(cue_data: Dictionary) -> Button:
	var cid := str(cue_data.get("id", ""))
	var selected := (cid == _cue_id)
	var vis: Dictionary = cue_data.get("visual", {})
	var phys: Dictionary = cue_data.get("physics_overrides", {})

	var card := Button.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(200, 148)
	card.focus_mode = Control.FOCUS_NONE
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	card.pressed.connect(func() -> void:
		_cue_id = cid
		_rebuild_cue_cards()
		_refresh_loadout_summary()
		_refresh_phys_details()
	)

	var st := StyleBoxFlat.new()
	if selected:
		st.bg_color = Color(0.075, 0.132, 0.168, 0.96)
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

	var v := VBoxContainer.new()
	v.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	v.offset_left = 10
	v.offset_top = 8
	v.offset_right = -10
	v.offset_bottom = -8
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 6)
	card.add_child(v)

	var sw_frame := PanelContainer.new()
	sw_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sf_st := StyleBoxFlat.new()
	sf_st.bg_color = Color(0.032, 0.048, 0.072, 0.96)
	sf_st.border_color = (vis.get("joint_color", Color(0.82, 0.72, 0.42)) as Color).lerp(Color(0.36, 0.48, 0.60), 0.35)
	sf_st.set_border_width_all(1)
	sf_st.set_corner_radius_all(6)
	sf_st.set_content_margin_all(2)
	sw_frame.add_theme_stylebox_override("panel", sf_st)
	v.add_child(sw_frame)

	var duo := HBoxContainer.new()
	duo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duo.add_theme_constant_override("separation", 0)
	sw_frame.add_child(duo)

	duo.add_child(_make_tex_half(str(vis.get("shaft_tex", "")), vis.get("shaft_tint", Color.WHITE), "前节", 68))
	var joint := ColorRect.new()
	joint.custom_minimum_size = Vector2(6, 68)
	joint.color = vis.get("joint_color", Color(0.84, 0.72, 0.40))
	joint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	duo.add_child(joint)
	duo.add_child(_make_tex_half(str(vis.get("butt_tex", "")), vis.get("butt_tint", Color.WHITE), "后把", 68))

	var c_name := _short_name(str(cue_data.get("name", "")))
	var name_lbl := _make_label(
		c_name,
		13,
		GOLD_ACCENT.lightened(0.25) if selected else Color(0.95, 0.98, 1.0)
	)
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(name_lbl)

	var tip_mm := float(phys.get("cue_tip_radius", 0.0063)) * 2000.0
	var k_sq := float(phys.get("k_squirt", 0.065))
	var w_lbl := str(CUE_WEIGHT_LABELS.get(cid, ""))
	var meta := "%s · 让点 %.3f · %.1fmm" % [w_lbl, k_sq, tip_mm]
	var meta_lbl := _make_label(meta, 11, CYAN_ACCENT if selected else Color(0.72, 0.84, 0.92))
	meta_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(meta_lbl)

	return card


func _rebuild_tip_capsules() -> void:
	for ch in _tip_row.get_children():
		_tip_row.remove_child(ch)
		ch.queue_free()

	for tip_data in EquipmentCatalog.get_all_tips():
		var tid := str(tip_data.get("id", ""))
		var selected := (tid == _tip_id)
		var vis: Dictionary = tip_data.get("visual", {})
		var phys: Dictionary = tip_data.get("physics_overrides", {})
		var tip_col: Color = vis.get("color", Color(0.22, 0.44, 0.66))
		var tag := str(TIP_SHORT_TAGS.get(tid, _short_name(str(tip_data.get("name", "")))))
		var max_off := float(phys.get("max_tip_offset", 0.80))
		var e_tip := float(phys.get("e_tip", 0.72))

		var btn := Button.new()
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 50 if _mobile_ui else 44)
		btn.focus_mode = Control.FOCUS_NONE
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		btn.pressed.connect(func() -> void:
			_tip_id = tid
			_rebuild_tip_capsules()
			_refresh_loadout_summary()
			_refresh_phys_details()
		)

		if _mobile_ui:
			var mst := MobileUiTheme.make_panel_style(
				MobileUiTheme.BG_ELEVATED if selected else MobileUiTheme.BG_VOID,
				MobileUiTheme.NEON_LIME if selected else MobileUiTheme.BORDER_STRONG,
				2 if selected else 1,
				0,
				4,
				Vector2(2, 2) if selected else Vector2.ZERO
			)
			mst.set_content_margin_all(0)
			btn.add_theme_stylebox_override("normal", mst)
			var mhv := mst.duplicate() as StyleBoxFlat
			mhv.bg_color = mst.bg_color.lightened(0.07)
			btn.add_theme_stylebox_override("hover", mhv)
			btn.add_theme_stylebox_override("pressed", mhv)
			btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())

			var h := HBoxContainer.new()
			h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
			h.offset_left = 14
			h.offset_right = -14
			h.alignment = BoxContainer.ALIGNMENT_CENTER
			h.add_theme_constant_override("separation", 8)
			h.mouse_filter = Control.MOUSE_FILTER_IGNORE
			btn.add_child(h)

			# Vector leather swatch pill (replaces legacy bullet glyph)
			var swatch := Panel.new()
			swatch.custom_minimum_size = Vector2(14, 14)
			swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
			var sw_st := StyleBoxFlat.new()
			sw_st.bg_color = tip_col.lightened(0.24)
			sw_st.border_color = MobileUiTheme.NEON_LIME if selected else tip_col.lightened(0.48)
			sw_st.set_border_width_all(1)
			sw_st.set_corner_radius_all(3)
			sw_st.corner_detail = 1
			swatch.add_theme_stylebox_override("panel", sw_st)
			h.add_child(swatch)

			h.add_child(_make_mobile_label(
				tag,
				13,
				MobileUiTheme.NEON_LIME if selected else MobileUiTheme.TEXT_PRIMARY,
				MobileUiTheme.get_bold_font()
			))
			var plain_trait := str(TIP_PLAIN_TRAITS.get(tid, "均衡稳控"))
			h.add_child(_make_mobile_label(
				"· " + plain_trait,
				11,
				MobileUiTheme.TEXT_SECONDARY if selected else MobileUiTheme.TEXT_MUTED,
				MobileUiTheme.get_body_font()
			))
			if selected:
				h.add_child(MobileUiTheme.make_icon_rect("check", 14, MobileUiTheme.NEON_LIME))
			_tip_row.add_child(btn)
			continue

		var st := StyleBoxFlat.new()
		if selected:
			st.bg_color = Color(0.085, 0.165, 0.215, 0.96)
			st.border_color = GOLD_ACCENT
			st.set_border_width_all(2)
		else:
			st.bg_color = Color(0.052, 0.080, 0.116, 0.90)
			st.border_color = Color(0.24, 0.38, 0.50, 0.48)
			st.set_border_width_all(1)
		st.set_corner_radius_all(20)
		btn.add_theme_stylebox_override("normal", st)
		var hv := st.duplicate() as StyleBoxFlat
		hv.bg_color = st.bg_color.lightened(0.09)
		btn.add_theme_stylebox_override("hover", hv)
		btn.add_theme_stylebox_override("pressed", hv)

		var h := HBoxContainer.new()
		h.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 14
		h.offset_right = -14
		h.alignment = BoxContainer.ALIGNMENT_CENTER
		h.add_theme_constant_override("separation", 8)
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		btn.add_child(h)

		var dot := _make_label("●", 14, tip_col.lightened(0.32))
		h.add_child(dot)
		h.add_child(_make_label(tag, 13, Color(1.0, 0.98, 0.90) if selected else Color(0.84, 0.92, 0.98)))
		h.add_child(_make_label("· %.2fR / 弹性 %.2f" % [max_off, e_tip], 11, GOLD_ACCENT.lightened(0.2) if selected else MUTED_FG))

		_tip_row.add_child(btn)


func _refresh_loadout_summary() -> void:
	var t_name := str(EquipmentCatalog.get_table(_table_id).get("name", ""))
	var c_name := _short_name(str(EquipmentCatalog.get_cue(_cue_id).get("name", "")))
	var tp_name := _short_name(str(EquipmentCatalog.get_tip(_tip_id).get("name", "")))
	_loadout_summary_lbl.text = "沿用上次配杆：%s · %s" % [c_name, tp_name]

	if _mobile_ui and _mobile_footer_pills != null:
		for ch in _mobile_footer_pills.get_children():
			_mobile_footer_pills.remove_child(ch)
			ch.queue_free()
		_mobile_footer_pills.add_child(MobileUiTheme.make_badge_pill(
			t_name, MobileUiTheme.BG_ELEVATED, MobileUiTheme.TEXT_PRIMARY, "table"
		))
		_mobile_footer_pills.add_child(MobileUiTheme.make_badge_pill(
			c_name, MobileUiTheme.BG_ELEVATED, MobileUiTheme.CYBER_CYAN, "cue"
		))
		_mobile_footer_pills.add_child(MobileUiTheme.make_badge_pill(
			str(TIP_SHORT_TAGS.get(_tip_id, tp_name)), MobileUiTheme.BG_ELEVATED, MobileUiTheme.NEON_LIME, "tip"
		))


func _refresh_loadout_visibility() -> void:
	_loadout_collapsed_bar.visible = not _loadout_expanded
	_loadout_expanded_panel.visible = _loadout_expanded
	_collapse_loadout_btn.visible = _is_repeat


func _on_warmup_pressed() -> void:
	var aim_mode := str(_context.get("warmup_aim_mode", "ghost"))
	var allow_td := bool(_context.get("warmup_allow_top_down", true))
	practice_table_requested.emit(_table_id, aim_mode, allow_td)


func _on_confirm_pressed() -> void:
	var cfg := _context.duplicate(true)
	cfg["table_id"] = _table_id
	cfg["cue_id"] = _cue_id
	cfg["tip_id"] = _tip_id
	match_confirmed.emit(cfg)


func _make_tex_half(tex_path: String, tint: Color, caption: String, h_px: int = 68) -> Control:
	var holder := Control.new()
	holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	holder.custom_minimum_size = Vector2(0, h_px)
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
		cap_bar.offset_top = -18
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

	var cap := _make_mini_badge(caption, Color(0.025, 0.04, 0.065, 0.84), Color(0.90, 0.95, 1.0))
	cap.anchor_left = 0.0
	cap.anchor_top = 1.0
	cap.anchor_right = 0.0
	cap.anchor_bottom = 1.0
	cap.offset_left = 3
	cap.offset_top = -18
	cap.offset_right = 35
	cap.offset_bottom = -3
	holder.add_child(cap)
	return holder


func _short_name(full_name: String) -> String:
	var paren := full_name.find(" (")
	return full_name.substr(0, paren) if paren > 0 else full_name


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
			_root_vbox.add_theme_constant_override("separation", 8 if vp_sz.y < 700.0 else 10)
		return
	var mw := clampf(vp_sz.x - 56.0, 520.0, 1140.0)
	var mh := clampf(vp_sz.y - 40.0, 360.0, 668.0)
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


func _make_mobile_centered_cta_button(icon_name: String, label_text: String, variant: String, font_size: int, icon_px: int) -> Button:
	var btn := Button.new()
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	MobileUiTheme.style_cta_button(btn, variant, font_size)
	var fg := btn.get_theme_color("font_color")
	var font_res := btn.get_theme_font("font")
	var hb := HBoxContainer.new()
	hb.name = "CenteredRow"
	hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.add_theme_constant_override("separation", 8)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(hb)
	var ic := MobileUiTheme.make_icon_rect(icon_name, icon_px, fg)
	ic.name = "BtnIcon"
	hb.add_child(ic)
	var lbl := _make_mobile_label(label_text, font_size, fg, font_res)
	lbl.name = "BtnLabel"
	hb.add_child(lbl)
	return btn


func _set_centered_btn_text(btn: Button, text: String) -> void:
	var row := btn.get_node_or_null("CenteredRow")
	if row != null:
		var lbl := row.get_node_or_null("BtnLabel") as Label
		if lbl != null:
			lbl.text = text
			return
	btn.text = text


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
