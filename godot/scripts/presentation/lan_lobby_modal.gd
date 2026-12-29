class_name LanLobbyModal
extends CanvasLayer

## Dark-glass responsive LAN PVP Lobby modal (Browse/Create & Room Waiting views).
## Supports desktop (1440x810 / 4K) and mobile landscape (1600x720) with >= 40px touch targets.
## Strictly zero Emoji; uses only bundled NotoSansSC glyphs and vector symbols.

signal closed()
signal nickname_changed(nickname: String)
signal create_room_requested(nickname: String, room_name: String, starter_policy: String, aim_assist_mode: String, allow_top_down: bool, table_model_id: String, allow_custom_cue: bool)
signal create_room_v4_requested(cfg: Dictionary)
signal join_room_requested(ip: String, port: int, nickname: String)
signal starter_policy_changed(policy: String)
signal lobby_rules_changed(starter_policy: String, aim_assist_mode: String, allow_top_down: bool, table_model_id: String, allow_custom_cue: bool)
signal lobby_rules_v4_changed(cfg: Dictionary)
signal start_match_requested()
signal leave_room_requested()
signal refresh_scan_requested()

const DEFAULT_PORT: int = 19848
const DEFAULT_STATUS_COLOR := Color(0.75, 0.88, 0.96)
const ERROR_STATUS_COLOR := Color(1.0, 0.44, 0.40)
const OK_STATUS_COLOR := Color(0.38, 0.96, 0.72)
const GOLD_ACCENT := Color(1.0, 0.82, 0.30)
const CYAN_ACCENT := Color(0.26, 0.86, 1.0)
const WARN_ORANGE := Color(1.0, 0.52, 0.32)

const STARTER_OPTIONS: Array = [
	["host", "房主先开"],
	["guest", "客队先开"],
	["random", "随机先手"],
]

const ASSIST_OPTIONS: Array = [
	["geometric_pro", "实战短线（推荐）"],
	["sight_line", "老炮准星"],
	["pro_none", "职业盲打"],
	["physics_lab", "物理透视（教学）"],
]

const TOPDOWN_OPTIONS: Array = [
	[true, "● 允许俯视"],
	[false, "× 禁用俯视（拟真）"],
]

const MOBILE_TOPDOWN_OPTIONS: Array = [
	[true, "允许俯视"],
	[false, "禁用俯视（拟真）"],
]

const ROOM_TOPDOWN_OPTIONS: Array = [
	[true, "允许"],
	[false, "禁用"],
]

const TABLE_MODEL_OPTIONS: Array = [
	["club_casual", "街边休闲厅"],
	["xingpai_pro", "星牌标准赛台"],
	["joy_fast", "大师快呢赛台"],
	["vintage_nap", "复古绒呢紧袋馆"],
]

const CUE_RULE_OPTIONS: Array = [
	[true, "自由配杆"],
	[false, "统一标准杆"],
]

const RACE_TO_OPTIONS: Array = [
	[1, "单局"],
	[2, "抢 2 局"],
	[3, "抢 3 局"],
	[5, "抢 5 局"],
]

const ROOM_RACE_TO_OPTIONS: Array = [
	[1, "单局"],
	[2, "抢2"],
	[3, "抢3"],
	[5, "抢5"],
]

var _ui_font: Font = null
var _is_mobile: bool = false
var _root: Control = null
var _modal: PanelContainer = null
var _modal_mat: ShaderMaterial = null
var _root_vbox: VBoxContainer = null

# Header widgets
var _nickname_edit: LineEdit = null
var _local_ip_lbl: Label = null
var _close_btn: Button = null

# Main view containers
var _browse_view: Control = null
var _room_view: Control = null

# View A: Browse / Create widgets
var _room_name_edit: LineEdit = null
var _browse_starter_btns: Dictionary = {} # policy -> Button
var _browse_assist_btns: Dictionary = {} # String mode -> Button
var _browse_topdown_btns: Dictionary = {} # bool -> Button
var _browse_table_btns: Dictionary = {} # String table_id -> Button
var _browse_cue_btns: Dictionary = {} # bool allow_custom_cue -> Button
var _browse_race_btns: Dictionary = {} # int race_to -> Button
var _create_room_btn: Button = null
var _scan_status_lbl: Label = null
var _refresh_btn: Button = null
var _room_list_scroll: ScrollContainer = null
var _room_list_box: VBoxContainer = null
var _ip_edit: LineEdit = null
var _direct_join_btn: Button = null

# View B: Room Waiting widgets
var _rv_room_name_lbl: Label = null
var _rv_race_pill_panel: PanelContainer = null
var _rv_race_pill_lbl: Label = null
var _rv_addr_lbl: Label = null
var _rv_host_nick_lbl: Label = null
var _rv_guest_card_style: StyleBoxFlat = null
var _rv_guest_nick_lbl: Label = null
var _rv_guest_status_icon: TextureRect = null
var _rv_guest_status_lbl: Label = null
var _rv_rules_edit_box: VBoxContainer = null
var _rv_starter_edit_row: HBoxContainer = null
var _rv_starter_btns: Dictionary = {} # policy -> Button
var _room_assist_btns: Dictionary = {} # String mode -> Button
var _room_topdown_btns: Dictionary = {} # bool -> Button
var _room_table_btns: Dictionary = {} # String table_id -> Button
var _room_cue_btns: Dictionary = {} # bool allow_custom_cue -> Button
var _room_race_btns: Dictionary = {} # int race_to -> Button
var _rv_starter_readonly_lbl: Label = null
var _rv_rules_sync_icon: TextureRect = null
var _rv_rules_sync_lbl: Label = null
var _rv_start_btn: Button = null
var _rv_wait_lbl: Label = null
var _rv_leave_btn: Button = null

# Footer status bar
var _status_icon: TextureRect = null
var _status_lbl: Label = null

# Internal state
var _in_room: bool = false
var _is_host: bool = false
var _has_guest: bool = false
var _rules_synced: bool = false
var _starter_policy: String = "host"
var _aim_assist_mode: String = "geometric_pro"
var _allow_top_down: bool = true
var _table_model_id: String = "xingpai_pro"
var _allow_custom_cue: bool = true
var _race_to: int = 1
var _alternate_break: bool = true
var _local_ip: String = "—"
var _cached_rooms: Array = []
var _suppress_nick_signal: bool = false
var _is_connecting: bool = false
var _host_nick_raw: String = "房主"
var _guest_nick_raw: String = ""
var _host_title_raw: String = ""
var _guest_title_raw: String = ""


func _init() -> void:
	layer = 14


func _ready() -> void:
	_ui_font = UiFont.get_font()
	_is_mobile = MobileUiTheme.is_mobile_ui_active()
	_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	_refresh_rule_buttons()
	_rebuild_room_list()
	_root.visible = false


func open(local_nick: String, local_ip: String) -> void:
	if _root == null:
		return
	_suppress_nick_signal = true
	if _nickname_edit != null:
		_nickname_edit.text = local_nick.strip_edges().substr(0, 12)
	_suppress_nick_signal = false
	_update_room_name_placeholder()
	set_local_ip(local_ip)
	_update_responsive_layout()
	_is_connecting = false
	_in_room = false
	_browse_view.visible = true
	_room_view.visible = false
	_set_browse_controls_enabled(true)
	_refresh_rule_buttons()
	set_status("请选择左侧创建房间，或加入右侧局域网房间", DEFAULT_STATUS_COLOR)
	_rebuild_room_list()
	_root.visible = true


func close() -> void:
	if _root == null or not _root.visible:
		return
	_in_room = false
	_is_connecting = false
	_root.visible = false
	closed.emit()


func is_open() -> bool:
	return _root != null and _root.visible


func set_local_ip(ip: String) -> void:
	var clean := ip.strip_edges()
	_local_ip = clean if not clean.is_empty() else "未检测到"
	if _local_ip_lbl != null:
		_local_ip_lbl.text = "本机 IP：%s" % _local_ip


func set_rooms(rooms: Array) -> void:
	_cached_rooms = rooms.duplicate(true)
	_rebuild_room_list()


func show_browse_view(status_msg: String = "", status_col: Color = DEFAULT_STATUS_COLOR) -> void:
	_in_room = false
	_is_connecting = false
	if _browse_view != null:
		_browse_view.visible = true
	if _room_view != null:
		_room_view.visible = false
	_set_browse_controls_enabled(true)
	_rebuild_room_list()
	if not status_msg.is_empty():
		set_status(status_msg, status_col)


func show_connecting(target_desc: String) -> void:
	_in_room = false
	_is_connecting = true
	if _browse_view != null:
		_browse_view.visible = true
	if _room_view != null:
		_room_view.visible = false
	_set_browse_controls_enabled(false)
	var clean := target_desc.strip_edges()
	if clean.is_empty():
		clean = "目标房间"
	set_status("● 正在连接 %s …" % clean, CYAN_ACCENT)


func show_room_view(
	is_host: bool,
	room_name: String,
	host_ip: String,
	port: int,
	host_nick: String,
	guest_nick: String,
	starter_policy: String,
	aim_assist_mode: Variant = "geometric_pro",
	allow_top_down: bool = true,
	table_model_id: String = "xingpai_pro",
	allow_custom_cue: bool = true,
	host_title: String = "",
	guest_title: String = "",
	race_to: int = 1,
	alternate_break: bool = true
) -> void:
	var prev_has_guest := _has_guest
	_in_room = true
	_is_host = is_host
	_is_connecting = false
	_starter_policy = _normalize_starter_policy(starter_policy)
	_aim_assist_mode = _normalize_aim_assist_mode(aim_assist_mode)
	_allow_top_down = allow_top_down
	_table_model_id = _normalize_table_model_id(table_model_id)
	_allow_custom_cue = allow_custom_cue
	_race_to = _normalize_race_to(race_to)
	_alternate_break = alternate_break
	_host_nick_raw = host_nick if not host_nick.is_empty() else "房主"
	_guest_nick_raw = guest_nick.strip_edges()
	_host_title_raw = LanProtocol.sanitize_player_title(host_title)
	_guest_title_raw = LanProtocol.sanitize_player_title(guest_title)
	if _browse_view != null:
		_browse_view.visible = false
	if _room_view != null:
		_room_view.visible = true

	var clean_room := room_name.strip_edges()
	if clean_room.is_empty():
		clean_room = "%s的球房" % (host_nick if not host_nick.is_empty() else "房主")
	var clean_ip := host_ip.strip_edges()
	if clean_ip.is_empty():
		clean_ip = _local_ip
	var use_port := port if port > 0 else DEFAULT_PORT

	if _rv_room_name_lbl != null:
		_rv_room_name_lbl.text = clean_room
	if _rv_addr_lbl != null:
		_rv_addr_lbl.text = "房主地址：%s : %d" % [clean_ip, use_port]
	_refresh_seat_badges()

	var has_guest := not _guest_nick_raw.is_empty()
	_has_guest = has_guest
	if not has_guest or not prev_has_guest:
		_rules_synced = false
	if _rv_guest_status_lbl != null:
		if has_guest:
			_rv_guest_status_lbl.text = "已就绪" if _is_mobile else "✓ 已就绪"
			_rv_guest_status_lbl.add_theme_color_override("font_color", MobileUiTheme.SUCCESS_GREEN if _is_mobile else GOLD_ACCENT)
			if _rv_guest_status_icon != null:
				_rv_guest_status_icon.texture = MobileUiTheme.get_icon("check")
				_rv_guest_status_icon.modulate = MobileUiTheme.SUCCESS_GREEN
		else:
			_rv_guest_status_lbl.text = "等待加入" if _is_mobile else "● 等待加入"
			_rv_guest_status_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_MUTED if _is_mobile else Color(0.54, 0.64, 0.72))
			if _rv_guest_status_icon != null:
				_rv_guest_status_icon.texture = MobileUiTheme.get_icon("info")
				_rv_guest_status_icon.modulate = MobileUiTheme.TEXT_MUTED
	if _rv_guest_card_style != null:
		if _is_mobile:
			_rv_guest_card_style.bg_color = MobileUiTheme.BG_ELEVATED if has_guest else MobileUiTheme.BG_CARD
			_rv_guest_card_style.border_color = MobileUiTheme.STREET_ORANGE if has_guest else MobileUiTheme.BORDER_SUBTLE
			_rv_guest_card_style.set_border_width_all(2 if has_guest else 1)
			_rv_guest_card_style.border_width_top = 3 if has_guest else 1
		else:
			_rv_guest_card_style.bg_color = Color(0.11, 0.085, 0.04, 0.92) if has_guest else Color(0.055, 0.075, 0.102, 0.78)
			_rv_guest_card_style.border_color = Color(0.98, 0.78, 0.28, 0.86) if has_guest else Color(0.28, 0.40, 0.50, 0.42)
			_rv_guest_card_style.set_border_width_all(2 if has_guest else 1)

	if _rv_rules_edit_box != null:
		_rv_rules_edit_box.visible = is_host
	_refresh_room_race_pill()
	_refresh_readonly_rules_label()
	if _rv_starter_readonly_lbl != null:
		_rv_starter_readonly_lbl.visible = not is_host
	_refresh_rule_buttons()
	_refresh_rules_sync_ui()

	if _rv_wait_lbl != null:
		_rv_wait_lbl.visible = not is_host
	if _rv_leave_btn != null:
		_rv_leave_btn.text = "解散房间" if is_host else "离开房间"

	if is_host:
		if has_guest and _rules_synced:
			set_status("✓ 对手已就绪！点击「开始对局」进入球台", OK_STATUS_COLOR)
		elif has_guest:
			set_status("… 等待对手确认本局规则哈希…", GOLD_ACCENT)
		else:
			set_status("● 房间已创建并广播，等待好友加入或报上方地址直连", CYAN_ACCENT)
	else:
		set_status("✓ 已加入房间，等待房主点击开始对局…", OK_STATUS_COLOR)


func update_room_rules(
	starter_policy: String,
	aim_assist_mode: Variant = "geometric_pro",
	allow_top_down: bool = true,
	table_model_id: String = "xingpai_pro",
	allow_custom_cue: bool = true,
	race_to: int = 1,
	alternate_break: bool = true
) -> void:
	_starter_policy = _normalize_starter_policy(starter_policy)
	_aim_assist_mode = _normalize_aim_assist_mode(aim_assist_mode)
	_allow_top_down = allow_top_down
	_table_model_id = _normalize_table_model_id(table_model_id)
	_allow_custom_cue = allow_custom_cue
	_race_to = _normalize_race_to(race_to)
	_alternate_break = alternate_break
	_refresh_room_race_pill()
	_refresh_readonly_rules_label()
	_refresh_rule_buttons()


func get_selected_create_race_to() -> int:
	return _race_to


func get_selected_room_race_to() -> int:
	return _race_to


func set_room_player_titles(host_title: String, guest_title: String) -> void:
	_host_title_raw = LanProtocol.sanitize_player_title(host_title)
	_guest_title_raw = LanProtocol.sanitize_player_title(guest_title)
	_refresh_seat_badges()


static func format_player_badge(player_name: String, player_title: String = "") -> String:
	var clean_name := LanProtocol.sanitize_nickname(player_name, "", 12)
	var clean_title := LanProtocol.sanitize_player_title(player_title)
	if clean_title.is_empty():
		return clean_name
	return "%s · 「%s」" % [clean_name, clean_title]


func _refresh_seat_badges() -> void:
	if _rv_host_nick_lbl != null:
		var host_badge := format_player_badge(_host_nick_raw, _host_title_raw)
		_rv_host_nick_lbl.text = host_badge
		_rv_host_nick_lbl.add_theme_font_size_override("font_size", 19 if not _host_title_raw.is_empty() else 22)
	if _rv_guest_nick_lbl != null:
		var has_guest := not _guest_nick_raw.is_empty()
		if has_guest:
			_rv_guest_nick_lbl.text = format_player_badge(_guest_nick_raw, _guest_title_raw)
			_rv_guest_nick_lbl.add_theme_font_size_override("font_size", 19 if not _guest_title_raw.is_empty() else 22)
			_rv_guest_nick_lbl.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
		else:
			_rv_guest_nick_lbl.text = "等待对手加入…"
			_rv_guest_nick_lbl.add_theme_font_size_override("font_size", 22)
			_rv_guest_nick_lbl.add_theme_color_override("font_color", Color(0.56, 0.66, 0.74))


func set_rules_synced(synced: bool) -> void:
	_rules_synced = synced
	_refresh_rules_sync_ui()
	if _in_room and _is_host and _has_guest:
		if _rules_synced:
			set_status("✓ 双方规则已校验一致！点击「开始对局」进入球台", OK_STATUS_COLOR)
		else:
			set_status("… 等待对手确认规则…", GOLD_ACCENT)


func is_rules_synced() -> bool:
	return _rules_synced


func _refresh_rules_sync_ui() -> void:
	if _rv_rules_sync_lbl != null:
		if not _has_guest:
			_rv_rules_sync_lbl.text = "对手加入后将自动校验双方规则一致" if _is_mobile else "● 对手加入后将自动校验双方规则一致"
			_rv_rules_sync_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_MUTED if _is_mobile else Color(0.60, 0.72, 0.82))
			if _rv_rules_sync_icon != null:
				_rv_rules_sync_icon.texture = MobileUiTheme.get_icon("info")
				_rv_rules_sync_icon.modulate = MobileUiTheme.TEXT_MUTED
		elif _rules_synced:
			_rv_rules_sync_lbl.text = "双方规则已校验一致" if _is_mobile else "✓ 双方规则已校验一致"
			_rv_rules_sync_lbl.add_theme_color_override("font_color", MobileUiTheme.SUCCESS_GREEN if _is_mobile else OK_STATUS_COLOR)
			if _rv_rules_sync_icon != null:
				_rv_rules_sync_icon.texture = MobileUiTheme.get_icon("check")
				_rv_rules_sync_icon.modulate = MobileUiTheme.SUCCESS_GREEN
		else:
			_rv_rules_sync_lbl.text = "等待对手确认规则…" if _is_mobile else "… 等待对手确认规则"
			_rv_rules_sync_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if _is_mobile else GOLD_ACCENT)
			if _rv_rules_sync_icon != null:
				_rv_rules_sync_icon.texture = MobileUiTheme.get_icon("bolt")
				_rv_rules_sync_icon.modulate = MobileUiTheme.NEON_LIME

	if _rv_start_btn != null:
		_rv_start_btn.visible = _is_host
		var can_start := _has_guest and _rules_synced
		_rv_start_btn.disabled = not can_start
		if _is_mobile:
			if can_start:
				_rv_start_btn.text = "开始对局"
				_rv_start_btn.icon = MobileUiTheme.get_icon("play")
				MobileUiTheme.style_cta_button(_rv_start_btn, "lime", 16)
			elif _has_guest:
				_rv_start_btn.text = "等待对手确认规则"
				_rv_start_btn.icon = null
				MobileUiTheme.style_cta_button(_rv_start_btn, "dark", 15)
			else:
				_rv_start_btn.text = "等待对手加入后开局"
				_rv_start_btn.icon = null
				MobileUiTheme.style_cta_button(_rv_start_btn, "dark", 15)
		else:
			if can_start:
				_rv_start_btn.text = "▶ 开始对局"
			elif _has_guest:
				_rv_start_btn.text = "… 等待对手确认规则"
			else:
				_rv_start_btn.text = "等待对手加入后开局"
			_style_accent_button(
				_rv_start_btn,
				Color(0.12, 0.58, 0.42) if can_start else Color(0.16, 0.22, 0.27),
				not can_start
			)


func set_status(msg: String, col: Color = Color(0.76, 0.88, 0.96)) -> void:
	if _status_lbl == null:
		return
	if _is_mobile:
		_status_lbl.text = _clean_mobile_status(msg)
		_status_lbl.add_theme_color_override("font_color", col)
		if _status_icon != null:
			_status_icon.modulate = col
	else:
		_status_lbl.text = msg
		_status_lbl.add_theme_color_override("font_color", col)


func get_nickname() -> String:
	if _nickname_edit == null:
		return "球友"
	var clean := _nickname_edit.text.strip_edges()
	return clean if not clean.is_empty() else "球友"


static func get_all_static_ui_strings() -> Array[String]:
	return [
		"◆ 局域网联机对战 (LAN PVP)",
		"局域网约战大厅",
		"LAN PVP",
		"昵称：",
		"昵称",
		"输入昵称",
		"本机 IP：",
		"未检测到",
		"关闭 (Esc)",
		"关闭",
		"请确保两台设备连接同一 Wi-Fi 或手机热点 · 支持安卓与电脑跨平台对战",
		"创建房间（当房主）",
		"房间名称",
		"留空自动使用 \"球友的球房\"",
		"先手开球",
		"房主先开",
		"客队先开",
		"随机先手",
		"辅助瞄准（进局锁定）",
		"实战短线（推荐）",
		"老炮准星",
		"职业盲打",
		"物理透视（教学）",
		"实战短线",
		"物理透视",
		"俯视视角（进局锁定）",
		"● 允许俯视",
		"× 禁用俯视（拟真）",
		"禁用俯视（拟真）",
		"创建后自动局域网广播 · 进局后规则锁定不可改",
		"▶ 创建局域网房间",
		"创建约战房间",
		"● 正在扫描局域网房间…",
		"正在扫描局域网房间…",
		"刷新扫描",
		"暂未发现局域网房间",
		"请让好友先点击左侧「创建局域网房间」，或在下方输入对方 IP 直连",
		"房主：",
		"规则：",
		"允许俯视",
		"禁用俯视",
		"等待中 1/2",
		"对战中 2/2",
		"▶ 加入",
		"加入约战",
		"输入房主 IP，如 192.168.1.105",
		"直连加入",
		"房主地址：",
		"◆ 房主",
		"房主",
		"✓ 已就绪",
		"已就绪",
		"◎ 挑战者",
		"挑战者",
		"等待对手加入…",
		"● 等待加入",
		"等待加入",
		"开球：",
		"俯视：",
		"允许",
		"禁用",
		"禁用（拟真）",
		"辅助线（进局锁定）：",
		"本局规则（进局锁定）：",
		"辅助线：",
		"俯视视角：",
		"▶ 开始对局",
		"开始对局",
		"等待对手加入后开局",
		"✓ 双方规则已校验一致",
		"双方规则已校验一致",
		"… 等待对手确认规则",
		"等待对手确认规则",
		"● 对手加入后将自动校验双方规则一致",
		"对手加入后将自动校验双方规则一致",
		"✓ 双方规则已校验一致！点击「开始对局」进入球台",
		"… 等待对手确认本局规则哈希…",
		"解散房间",
		"已加入房间，等待房主点击开始对局…",
		"离开房间",
		"请选择左侧创建房间，或加入右侧局域网房间",
		"IP 地址格式不正确，请输入如 192.168.1.105 或 192.168.1.105:19848",
		"● 正在连接 ",
		"✓ 对手已就绪！点击「开始对局」进入球台",
		"● 房间已创建并广播，等待好友加入或报上方地址直连",
		"✓ 已加入房间，等待房主点击开始对局…",
		"球友",
		"的球房",
		"球台型号（进局锁定）",
		"球台：",
		"街边休闲厅",
		"星牌标准赛台",
		"大师快呢赛台",
		"复古绒呢紧袋馆",
		"球杆规则（进局锁定）",
		"球杆：",
		"自由配杆",
		"统一标准杆",
		"赛制（进局锁定）",
		"赛制：",
		"单局",
		"单局决胜",
		"抢 2 局",
		"抢 3 局",
		"抢 5 局",
		"抢2",
		"抢3",
		"抢5",
		"抢2局",
		"抢3局",
		"抢5局",
		"抢 2 局 · 交替开球",
		"抢 3 局 · 交替开球",
		"抢 5 局 · 交替开球",
		"抢 2 局 · 固定开球",
		"抢 3 局 · 固定开球",
		"抢 5 局 · 固定开球",
	]


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		if (event as InputEventKey).keycode == KEY_ESCAPE:
			_on_close_pressed()
			get_viewport().set_input_as_handled()


func _on_close_pressed() -> void:
	if _in_room:
		leave_room_requested.emit()
	close()


func _on_nickname_changed(new_text: String) -> void:
	_update_room_name_placeholder()
	if not _suppress_nick_signal:
		nickname_changed.emit(new_text.strip_edges())


func _update_room_name_placeholder() -> void:
	if _room_name_edit == null:
		return
	var nick := get_nickname()
	_room_name_edit.placeholder_text = "留空自动使用 \"%s的球房\"" % nick


func _build_rules_v4_dict() -> Dictionary:
	return {
		"starter_policy": _starter_policy,
		"aim_assist_mode": _aim_assist_mode,
		"allow_top_down": _allow_top_down,
		"table_model_id": _table_model_id,
		"allow_custom_cue": _allow_custom_cue,
		"race_to": _race_to,
		"alternate_break": _alternate_break,
	}


func _emit_lobby_rules_changed() -> void:
	lobby_rules_changed.emit(_starter_policy, _aim_assist_mode, _allow_top_down, _table_model_id, _allow_custom_cue)
	lobby_rules_v4_changed.emit(_build_rules_v4_dict())


func _on_starter_selected(policy: String) -> void:
	_starter_policy = _normalize_starter_policy(policy)
	_refresh_rule_buttons()
	if _in_room and _is_host:
		if _has_guest:
			set_rules_synced(false)
		starter_policy_changed.emit(_starter_policy)
		_emit_lobby_rules_changed()


func _on_assist_selected(mode: String) -> void:
	_aim_assist_mode = _normalize_aim_assist_mode(mode)
	_refresh_rule_buttons()
	if _in_room and _is_host:
		if _has_guest:
			set_rules_synced(false)
		_emit_lobby_rules_changed()


func _on_topdown_selected(allowed: bool) -> void:
	_allow_top_down = allowed
	_refresh_rule_buttons()
	if _in_room and _is_host:
		if _has_guest:
			set_rules_synced(false)
		_emit_lobby_rules_changed()


func _on_table_model_selected(table_id: String) -> void:
	_table_model_id = _normalize_table_model_id(table_id)
	_refresh_rule_buttons()
	if _in_room and _is_host:
		if _has_guest:
			set_rules_synced(false)
		_emit_lobby_rules_changed()


func _on_cue_rule_selected(allow_custom: bool) -> void:
	_allow_custom_cue = allow_custom
	_refresh_rule_buttons()
	if _in_room and _is_host:
		if _has_guest:
			set_rules_synced(false)
		_emit_lobby_rules_changed()


func _on_race_to_selected(race_val: int) -> void:
	_race_to = _normalize_race_to(race_val)
	_refresh_rule_buttons()
	_refresh_room_race_pill()
	_refresh_readonly_rules_label()
	if _in_room and _is_host:
		if _has_guest:
			set_rules_synced(false)
		_emit_lobby_rules_changed()


func _refresh_rule_buttons() -> void:
	if _is_mobile:
		for policy in _browse_starter_btns.keys():
			MobileUiTheme.style_tab_button(_browse_starter_btns[policy] as Button, policy == _starter_policy, MobileUiTheme.STREET_ORANGE)
		for policy in _rv_starter_btns.keys():
			MobileUiTheme.style_tab_button(_rv_starter_btns[policy] as Button, policy == _starter_policy, MobileUiTheme.STREET_ORANGE)
		for mode in _browse_assist_btns.keys():
			MobileUiTheme.style_tab_button(_browse_assist_btns[mode] as Button, str(mode) == _aim_assist_mode, MobileUiTheme.CYBER_CYAN)
		for mode in _room_assist_btns.keys():
			MobileUiTheme.style_tab_button(_room_assist_btns[mode] as Button, str(mode) == _aim_assist_mode, MobileUiTheme.CYBER_CYAN)
		for allow_key in _browse_topdown_btns.keys():
			var is_allow := bool(allow_key)
			MobileUiTheme.style_tab_button(
				_browse_topdown_btns[allow_key] as Button,
				is_allow == _allow_top_down,
				MobileUiTheme.SUCCESS_GREEN if is_allow else MobileUiTheme.STREET_ORANGE
			)
		for allow_key in _room_topdown_btns.keys():
			var is_allow := bool(allow_key)
			MobileUiTheme.style_tab_button(
				_room_topdown_btns[allow_key] as Button,
				is_allow == _allow_top_down,
				MobileUiTheme.SUCCESS_GREEN if is_allow else MobileUiTheme.STREET_ORANGE
			)
		for t_id in _browse_table_btns.keys():
			MobileUiTheme.style_tab_button(_browse_table_btns[t_id] as Button, str(t_id) == _table_model_id, MobileUiTheme.NEON_LIME)
		for t_id in _room_table_btns.keys():
			MobileUiTheme.style_tab_button(_room_table_btns[t_id] as Button, str(t_id) == _table_model_id, MobileUiTheme.NEON_LIME)
		for cue_key in _browse_cue_btns.keys():
			MobileUiTheme.style_tab_button(_browse_cue_btns[cue_key] as Button, bool(cue_key) == _allow_custom_cue, MobileUiTheme.CYBER_CYAN)
		for cue_key in _room_cue_btns.keys():
			MobileUiTheme.style_tab_button(_room_cue_btns[cue_key] as Button, bool(cue_key) == _allow_custom_cue, MobileUiTheme.CYBER_CYAN)
		for r_key in _browse_race_btns.keys():
			MobileUiTheme.style_tab_button(_browse_race_btns[r_key] as Button, int(r_key) == _race_to, MobileUiTheme.NEON_LIME)
		for r_key in _room_race_btns.keys():
			MobileUiTheme.style_tab_button(_room_race_btns[r_key] as Button, int(r_key) == _race_to, MobileUiTheme.NEON_LIME)
		return

	for policy in _browse_starter_btns.keys():
		var btn: Button = _browse_starter_btns[policy]
		_style_toggle_button(btn, policy == _starter_policy, true)
	for policy in _rv_starter_btns.keys():
		var btn: Button = _rv_starter_btns[policy]
		_style_toggle_button(btn, policy == _starter_policy, true)
	for mode in _browse_assist_btns.keys():
		var btn: Button = _browse_assist_btns[mode]
		_style_cyan_toggle_button(btn, str(mode) == _aim_assist_mode, true)
	for mode in _room_assist_btns.keys():
		var btn: Button = _room_assist_btns[mode]
		_style_cyan_toggle_button(btn, str(mode) == _aim_assist_mode, false)
	for allow_key in _browse_topdown_btns.keys():
		var btn: Button = _browse_topdown_btns[allow_key]
		var is_allow := bool(allow_key)
		_style_topdown_toggle_button(btn, is_allow, is_allow == _allow_top_down, true)
	for allow_key in _room_topdown_btns.keys():
		var btn: Button = _room_topdown_btns[allow_key]
		var is_allow := bool(allow_key)
		_style_topdown_toggle_button(btn, is_allow, is_allow == _allow_top_down, false)
	for t_id in _browse_table_btns.keys():
		var btn: Button = _browse_table_btns[t_id]
		_style_toggle_button(btn, str(t_id) == _table_model_id, true)
	for t_id in _room_table_btns.keys():
		var btn: Button = _room_table_btns[t_id]
		_style_toggle_button(btn, str(t_id) == _table_model_id, true)
	for cue_key in _browse_cue_btns.keys():
		var btn: Button = _browse_cue_btns[cue_key]
		_style_cyan_toggle_button(btn, bool(cue_key) == _allow_custom_cue, true)
	for cue_key in _room_cue_btns.keys():
		var btn: Button = _room_cue_btns[cue_key]
		_style_cyan_toggle_button(btn, bool(cue_key) == _allow_custom_cue, true)
	for r_key in _browse_race_btns.keys():
		var btn: Button = _browse_race_btns[r_key]
		_style_toggle_button(btn, int(r_key) == _race_to, true)
	for r_key in _room_race_btns.keys():
		var btn: Button = _room_race_btns[r_key]
		_style_toggle_button(btn, int(r_key) == _race_to, true)


func _refresh_room_race_pill() -> void:
	if _rv_race_pill_lbl != null:
		_rv_race_pill_lbl.text = _format_race_guest_label(_race_to, _alternate_break)
		if _is_mobile:
			_rv_race_pill_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_DARK)
		else:
			_rv_race_pill_lbl.add_theme_color_override("font_color", GOLD_ACCENT if _race_to > 1 else Color(0.56, 0.94, 1.0))
	if _rv_race_pill_panel != null:
		if _is_mobile:
			_rv_race_pill_panel.add_theme_stylebox_override(
				"panel",
				MobileUiTheme.make_skew_tag_style(
					MobileUiTheme.NEON_LIME if _race_to > 1 else MobileUiTheme.CYBER_CYAN,
					MobileUiTheme.TEXT_DARK
				)
			)
		else:
			var st := _rv_race_pill_panel.get_theme_stylebox("panel") as StyleBoxFlat
			if st != null:
				st.bg_color = Color(0.20, 0.145, 0.04, 0.94) if _race_to > 1 else Color(0.055, 0.14, 0.19, 0.92)
				st.border_color = GOLD_ACCENT if _race_to > 1 else Color(0.28, 0.82, 0.98, 0.72)


func _refresh_readonly_rules_label() -> void:
	if _rv_starter_readonly_lbl != null:
		_rv_starter_readonly_lbl.text = "本局规则（进局锁定）：%s  ·  %s  ·  %s" % [
			_format_race_guest_label(_race_to, _alternate_break),
			_starter_policy_label(_starter_policy),
			_format_room_rules_full(_aim_assist_mode, _allow_top_down, _table_model_id, _allow_custom_cue),
		]


func _on_create_room_pressed() -> void:
	if _is_connecting:
		return
	var nick := get_nickname()
	var room := _room_name_edit.text.strip_edges() if _room_name_edit != null else ""
	if room.is_empty():
		room = "%s的球房" % nick
	create_room_requested.emit(nick, room, _starter_policy, _aim_assist_mode, _allow_top_down, _table_model_id, _allow_custom_cue)
	var cfg := _build_rules_v4_dict()
	cfg["nickname"] = nick
	cfg["room_name"] = room
	create_room_v4_requested.emit(cfg)


func _on_direct_join_pressed() -> void:
	if _is_connecting or _ip_edit == null:
		return
	var parsed := _parse_ip_and_port(_ip_edit.text)
	if not bool(parsed.get("ok", false)):
		set_status("IP 地址格式不正确，请输入如 192.168.1.105 或 192.168.1.105:19848", ERROR_STATUS_COLOR)
		return
	var ip := str(parsed.get("ip", ""))
	var port := int(parsed.get("port", DEFAULT_PORT))
	join_room_requested.emit(ip, port, get_nickname())


func _on_leave_room_pressed() -> void:
	leave_room_requested.emit()


func _set_browse_controls_enabled(enabled: bool) -> void:
	if _create_room_btn != null:
		_create_room_btn.disabled = not enabled
		if _is_mobile:
			MobileUiTheme.style_cta_button(_create_room_btn, "orange", 15)
		else:
			_style_accent_button(_create_room_btn, Color(0.12, 0.58, 0.42), not enabled)
	if _direct_join_btn != null:
		_direct_join_btn.disabled = not enabled
		if _is_mobile:
			MobileUiTheme.style_cta_button(_direct_join_btn, "cyan", 14)
		else:
			_style_accent_button(_direct_join_btn, Color(0.14, 0.48, 0.72), not enabled)
	if _refresh_btn != null:
		_refresh_btn.disabled = not enabled


func _rebuild_room_list() -> void:
	if _room_list_box == null:
		return
	for ch in _room_list_box.get_children():
		_room_list_box.remove_child(ch)
		ch.queue_free()

	if _scan_status_lbl != null:
		if _cached_rooms.is_empty():
			_scan_status_lbl.text = "正在扫描局域网房间…" if _is_mobile else "● 正在扫描局域网房间…"
		else:
			_scan_status_lbl.text = ("已发现 %d 个局域网房间" % _cached_rooms.size()) if _is_mobile else ("● 已发现 %d 个局域网房间" % _cached_rooms.size())

	if _cached_rooms.is_empty():
		var empty_box := VBoxContainer.new()
		empty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
		empty_box.add_theme_constant_override("separation", 6)
		_room_list_box.add_child(empty_box)

		if _is_mobile:
			var ico_c := CenterContainer.new()
			ico_c.add_child(MobileUiTheme.make_icon_rect("lan", 28, MobileUiTheme.BORDER_STRONG))
			empty_box.add_child(ico_c)

		var e_title := _make_mobile_label("暂未发现局域网房间", 15, MobileUiTheme.TEXT_SECONDARY, false, true) if _is_mobile else _make_label("暂未发现局域网房间", 15, Color(0.76, 0.85, 0.92))
		e_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_box.add_child(e_title)

		var e_hint := _make_mobile_label(
			"请让好友先点击左侧「创建约战房间」，或在下方输入对方 IP 直连",
			12,
			MobileUiTheme.TEXT_MUTED
		) if _is_mobile else _make_label(
			"请让好友先点击左侧「创建局域网房间」，或在下方输入对方 IP 直连",
			13,
			Color(0.56, 0.68, 0.78)
		)
		e_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		e_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty_box.add_child(e_hint)
		return

	for r_var in _cached_rooms:
		if not (r_var is Dictionary):
			continue
		var r := r_var as Dictionary
		_room_list_box.add_child(_build_room_item_card(r))


func _build_room_item_card(room: Dictionary) -> PanelContainer:
	var room_name := str(room.get("room_name", room.get("name", "未命名球房"))).strip_edges()
	if room_name.is_empty():
		room_name = "未命名球房"
	var host_name := str(room.get("host_name", room.get("host_nick", room.get("host", "房主")))).strip_edges()
	if host_name.is_empty():
		host_name = "房主"
	var ip := str(room.get("ip", room.get("host_ip", ""))).strip_edges()
	var port := int(room.get("port", DEFAULT_PORT))
	if port <= 0:
		port = DEFAULT_PORT
	var player_count := int(room.get("player_count", room.get("players", 1)))
	var max_players := maxi(2, int(room.get("max_players", 2)))
	var status_str := str(room.get("status", room.get("state", "waiting"))).to_lower()
	var in_match := (
		bool(room.get("in_game", false))
		or bool(room.get("in_match", false))
		or status_str == "playing"
		or status_str == "in_match"
		or status_str == "full"
		or player_count >= max_players
	)

	var card: PanelContainer
	if _is_mobile:
		card = PanelContainer.new()
		var cst := MobileUiTheme.make_panel_style(
			MobileUiTheme.BG_ELEVATED if not in_match else MobileUiTheme.BG_CARD,
			MobileUiTheme.CYBER_CYAN if not in_match else MobileUiTheme.BORDER_SUBTLE,
			2 if not in_match else 1,
			0,
			4,
			Vector2(4, 4) if not in_match else Vector2.ZERO
		)
		cst.border_width_left = 4
		cst.content_margin_left = 12
		cst.content_margin_right = 12
		cst.content_margin_top = 10
		cst.content_margin_bottom = 10
		card.add_theme_stylebox_override("panel", cst)
	else:
		card = _make_section_card(
			Color(0.06, 0.095, 0.135, 0.92) if not in_match else Color(0.05, 0.065, 0.088, 0.72),
			Color(0.28, 0.78, 0.92, 0.56) if not in_match else Color(0.28, 0.36, 0.44, 0.36),
			10,
			10
		)
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	card.add_child(row)

	var info_v := VBoxContainer.new()
	info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_v.add_theme_constant_override("separation", 4 if _is_mobile else 3)
	row.add_child(info_v)

	var top_info := HBoxContainer.new()
	top_info.add_theme_constant_override("separation", 8)
	info_v.add_child(top_info)

	var name_lbl := _make_mobile_label(
		room_name,
		15,
		MobileUiTheme.TEXT_PRIMARY if not in_match else MobileUiTheme.TEXT_MUTED,
		false,
		true
	) if _is_mobile else _make_label(
		room_name,
		15,
		Color(0.96, 0.98, 1.0) if not in_match else Color(0.62, 0.68, 0.74)
	)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_info.add_child(name_lbl)

	var status_txt := "对战中 2/2" if in_match else ("等待中 %d/%d" % [clampi(player_count, 1, max_players), max_players])
	if _is_mobile:
		top_info.add_child(MobileUiTheme.make_badge_pill(
			status_txt,
			MobileUiTheme.BG_VOID if in_match else MobileUiTheme.SUCCESS_GREEN,
			MobileUiTheme.TEXT_MUTED if in_match else MobileUiTheme.TEXT_DARK
		))
	else:
		var badge := _make_label(
			status_txt,
			12,
			Color(0.56, 0.64, 0.72) if in_match else OK_STATUS_COLOR
		)
		top_info.add_child(badge)

	if _is_mobile:
		var addr_row := HBoxContainer.new()
		addr_row.add_theme_constant_override("separation", 5)
		addr_row.add_child(MobileUiTheme.make_icon_rect("user", 13, MobileUiTheme.CYBER_CYAN if not in_match else MobileUiTheme.TEXT_MUTED))
		var addr_lbl := _make_mobile_label(
			"房主：%s  ·  %s:%d" % [host_name, ip, port],
			12,
			MobileUiTheme.TEXT_SECONDARY if not in_match else MobileUiTheme.TEXT_MUTED
		)
		addr_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		addr_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		addr_row.add_child(addr_lbl)
		info_v.add_child(addr_row)
	else:
		var addr_lbl := _make_label(
			"房主：%s  ·  %s:%d" % [host_name, ip, port],
			12,
			Color(0.66, 0.79, 0.88) if not in_match else Color(0.48, 0.54, 0.60)
		)
		addr_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		info_v.add_child(addr_lbl)

	var raw_aim: Variant = room.get("aim_assist_mode", room.get("aim_assist_level", "geometric_pro"))
	var aim_assist_mode := _normalize_aim_assist_mode(raw_aim)
	var allow_top_down := bool(room.get("allow_top_down", true))
	var table_model_id := _normalize_table_model_id(str(room.get("table_model_id", room.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))))
	var allow_custom_cue := bool(room.get("allow_custom_cue", true))
	var room_race_to := _normalize_race_to(int(room.get("race_to", 1)))
	var is_hardcore := (aim_assist_mode == "pro_none" or not allow_top_down or table_model_id == "vintage_nap")
	var rules_col := (
		(MobileUiTheme.NEON_LIME if (is_hardcore or room_race_to > 1) else MobileUiTheme.CYBER_CYAN) if not in_match else MobileUiTheme.TEXT_MUTED
	) if _is_mobile else (
		GOLD_ACCENT if ((is_hardcore or room_race_to > 1) and not in_match) else (Color(0.46, 0.88, 0.98) if not in_match else Color(0.48, 0.54, 0.60))
	)
	var rules_lbl := _make_mobile_label(
		"规则：%s" % _format_room_rules_full(aim_assist_mode, allow_top_down, table_model_id, allow_custom_cue, room_race_to),
		11,
		rules_col,
		false,
		not in_match
	) if _is_mobile else _make_label(
		"规则：%s" % _format_room_rules_full(aim_assist_mode, allow_top_down, table_model_id, allow_custom_cue, room_race_to),
		12,
		rules_col
	)
	rules_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	info_v.add_child(rules_lbl)

	var join_btn: Button
	if _is_mobile:
		join_btn = MobileUiTheme.make_icon_button("play", "加入约战", "lime" if not in_match else "dark", 14)
		join_btn.custom_minimum_size = Vector2(114, 42)
		join_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		join_btn.disabled = in_match or ip.is_empty() or _is_connecting
	else:
		join_btn = _make_base_button("▶ 加入", 14)
		join_btn.custom_minimum_size = Vector2(88, 40)
		join_btn.disabled = in_match or ip.is_empty() or _is_connecting
		_style_accent_button(
			join_btn,
			Color(0.14, 0.52, 0.74) if not in_match else Color(0.16, 0.20, 0.25),
			join_btn.disabled
		)
	var cap_ip := ip
	var cap_port := port
	join_btn.pressed.connect(func() -> void:
		join_room_requested.emit(cap_ip, cap_port, get_nickname())
	)
	row.add_child(join_btn)
	return card


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "LanLobbyRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if _is_mobile else Color(0.015, 0.025, 0.042, 0.74)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_modal = PanelContainer.new()
	_modal.custom_minimum_size = Vector2(920, 560)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
	if _is_mobile:
		var m_style := MobileUiTheme.make_panel_style(
			MobileUiTheme.BG_PANEL,
			MobileUiTheme.STREET_ORANGE,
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
			MobileUiTheme.STREET_ORANGE, 0.04, 0.03, 0.14, 0.22, 0.08
		)
		_modal.material = _modal_mat
	else:
		var m_style := StyleBoxFlat.new()
		m_style.bg_color = Color(0.042, 0.068, 0.102, 0.96)
		m_style.border_color = Color(0.26, 0.86, 1.0, 0.82)
		m_style.set_border_width_all(2)
		m_style.set_corner_radius_all(14)
		m_style.content_margin_left = 18
		m_style.content_margin_right = 18
		m_style.content_margin_top = 14
		m_style.content_margin_bottom = 14
		_modal.add_theme_stylebox_override("panel", m_style)
	center.add_child(_modal)

	_root_vbox = VBoxContainer.new()
	_root_vbox.add_theme_constant_override("separation", 8 if _is_mobile else 9)
	_modal.add_child(_root_vbox)

	# Header bar
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	_root_vbox.add_child(hdr)

	if _is_mobile:
		var ico_b := PanelContainer.new()
		ico_b.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ico_b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var ib_st := MobileUiTheme.make_skew_tag_style(MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY)
		ib_st.content_margin_left = 9
		ib_st.content_margin_right = 9
		ib_st.content_margin_top = 5
		ib_st.content_margin_bottom = 5
		ico_b.add_theme_stylebox_override("panel", ib_st)
		ico_b.add_child(MobileUiTheme.make_icon_rect("lan", 20, MobileUiTheme.TEXT_PRIMARY))
		hdr.add_child(ico_b)

		hdr.add_child(_make_mobile_label("局域网约战大厅", 21, MobileUiTheme.TEXT_PRIMARY, true))
		hdr.add_child(MobileUiTheme.make_badge_pill("LAN PVP", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY))
	else:
		var title_lbl := _make_label("◆ 局域网联机对战 (LAN PVP)", 20, Color(0.98, 0.99, 1.0))
		hdr.add_child(title_lbl)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(hdr_sp)

	hdr.add_child(_make_mobile_label("昵称", 13, MobileUiTheme.TEXT_SECONDARY, false, true) if _is_mobile else _make_label("昵称：", 14, Color(0.78, 0.89, 0.96)))
	_nickname_edit = _make_line_edit("输入昵称", 12, Vector2(142 if _is_mobile else 138, 40), MobileUiTheme.CYBER_CYAN)
	_nickname_edit.text_changed.connect(_on_nickname_changed)
	_nickname_edit.text_submitted.connect(_on_nickname_changed)
	hdr.add_child(_nickname_edit)

	if _is_mobile:
		var ip_pill := _make_street_card(MobileUiTheme.BG_VOID, MobileUiTheme.CYBER_CYAN, 1, 0, 10, 6, Vector2.ZERO)
		ip_pill.custom_minimum_size = Vector2(0, 40)
		_local_ip_lbl = _make_mobile_label("本机 IP：—", 13, MobileUiTheme.CYBER_CYAN, false, false, true)
		_local_ip_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ip_pill.add_child(_local_ip_lbl)
		hdr.add_child(ip_pill)

		_close_btn = MobileUiTheme.make_icon_button("close", "关闭", "ghost", 14)
		_close_btn.custom_minimum_size = Vector2(94, 40)
	else:
		var ip_pill := _make_section_card(Color(0.055, 0.125, 0.175, 0.94), Color(0.26, 0.82, 0.98, 0.56), 8, 8)
		ip_pill.custom_minimum_size = Vector2(0, 40)
		var ip_pill_st := ip_pill.get_theme_stylebox("panel") as StyleBoxFlat
		if ip_pill_st != null:
			ip_pill_st.content_margin_top = 6
			ip_pill_st.content_margin_bottom = 6
			ip_pill_st.content_margin_left = 10
			ip_pill_st.content_margin_right = 10
		_local_ip_lbl = _make_label("本机 IP：—", 13, Color(0.46, 0.92, 1.0))
		_local_ip_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ip_pill.add_child(_local_ip_lbl)
		hdr.add_child(ip_pill)

		_close_btn = _make_base_button("关闭 (Esc)", 14)
		_close_btn.custom_minimum_size = Vector2(102, 40)
		_style_accent_button(_close_btn, Color(0.22, 0.27, 0.34), false)
	_close_btn.pressed.connect(_on_close_pressed)
	hdr.add_child(_close_btn)

	# Sub-hint strip
	var hint_lbl := _make_mobile_label(
		"请确保两台设备连接同一 Wi-Fi 或手机热点 · 支持安卓与电脑跨平台对战",
		12,
		MobileUiTheme.TEXT_MUTED
	) if _is_mobile else _make_label(
		"请确保两台设备连接同一 Wi-Fi 或手机热点 · 支持安卓与电脑跨平台对战",
		13,
		Color(0.68, 0.84, 0.94)
	)
	_root_vbox.add_child(hint_lbl)
	if not _is_mobile:
		_root_vbox.add_child(HSeparator.new())

	# Build View A and View B
	_build_browse_view()
	_build_room_view()

	# Bottom status bar
	if _is_mobile:
		var status_panel := _make_street_card(MobileUiTheme.BG_VOID, MobileUiTheme.BORDER_SUBTLE, 1, 0, 12, 6, Vector2.ZERO)
		_root_vbox.add_child(status_panel)
		var s_row := HBoxContainer.new()
		s_row.add_theme_constant_override("separation", 8)
		s_row.alignment = BoxContainer.ALIGNMENT_CENTER
		status_panel.add_child(s_row)
		_status_icon = MobileUiTheme.make_icon_rect("info", 15, MobileUiTheme.CYBER_CYAN)
		s_row.add_child(_status_icon)
		_status_lbl = _make_mobile_label("请选择左侧创建房间，或加入右侧局域网房间", 13, MobileUiTheme.TEXT_SECONDARY)
		_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		s_row.add_child(_status_lbl)
	else:
		var status_panel := _make_section_card(Color(0.030, 0.050, 0.078, 0.92), Color(0.26, 0.44, 0.56, 0.45), 8, 8)
		var sp_st := status_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if sp_st != null:
			sp_st.content_margin_top = 6
			sp_st.content_margin_bottom = 6
			sp_st.content_margin_left = 12
			sp_st.content_margin_right = 12
		_root_vbox.add_child(status_panel)

		_status_lbl = _make_label("请选择左侧创建房间，或加入右侧局域网房间", 13, DEFAULT_STATUS_COLOR)
		_status_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		status_panel.add_child(_status_lbl)


func _build_browse_view() -> void:
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 14)
	_browse_view = row
	_root_vbox.add_child(_browse_view)

	# Left Column: Create Room (~44%)
	var left_card: PanelContainer
	if _is_mobile:
		left_card = _make_street_card(MobileUiTheme.BG_CARD, MobileUiTheme.STREET_ORANGE, 1, 3, 12, 10, Vector2(4, 4))
	else:
		left_card = _make_section_card(Color(0.048, 0.088, 0.118, 0.90), Color(0.24, 0.82, 0.68, 0.55), 12, 12)
	left_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_card.size_flags_stretch_ratio = 0.44 if _is_mobile else 0.43
	row.add_child(left_card)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left_card.add_child(lv)

	if _is_mobile:
		var l_hdr := HBoxContainer.new()
		l_hdr.add_theme_constant_override("separation", 6)
		l_hdr.add_child(MobileUiTheme.make_icon_rect("flame", 18, MobileUiTheme.STREET_ORANGE))
		l_hdr.add_child(_make_mobile_label("创建房间（当房主）", 16, MobileUiTheme.STREET_ORANGE, true))
		lv.add_child(l_hdr)
	else:
		lv.add_child(_make_label("创建房间（当房主）", 16, Color(0.42, 0.98, 0.78)))

	var form_scroll := ScrollContainer.new()
	form_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	form_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	form_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	if _is_mobile:
		MobileUiTheme.style_scroll_container(form_scroll, MobileUiTheme.STREET_ORANGE)
	lv.add_child(form_scroll)

	var form_v := VBoxContainer.new()
	form_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form_v.add_theme_constant_override("separation", 3 if _is_mobile else 4)
	form_scroll.add_child(form_v)

	var field_col := MobileUiTheme.TEXT_SECONDARY if _is_mobile else Color(0.76, 0.88, 0.96)
	var opt_btn_h := 28 if _is_mobile else 30
	form_v.add_child(_make_mobile_label("房间名称", 11, field_col, false, true) if _is_mobile else _make_label("房间名称", 12, field_col))
	_room_name_edit = _make_line_edit("留空自动使用 \"球友的球房\"", 18, Vector2(0, 32 if _is_mobile else 34), MobileUiTheme.STREET_ORANGE)
	form_v.add_child(_room_name_edit)

	if _is_mobile:
		form_v.add_child(_make_mobile_label("赛制（进局锁定）", 11, MobileUiTheme.NEON_LIME, false, true))
		var race_row_m := HBoxContainer.new()
		race_row_m.add_theme_constant_override("separation", 5)
		form_v.add_child(race_row_m)
		for opt in RACE_TO_OPTIONS:
			var r_val: int = int(opt[0])
			var r_lbl: String = str(opt[1])
			var btn := _make_base_button(r_lbl, 12)
			btn.custom_minimum_size = Vector2(0, opt_btn_h)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cap_r := r_val
			btn.pressed.connect(func() -> void: _on_race_to_selected(cap_r))
			race_row_m.add_child(btn)
			_browse_race_btns[r_val] = btn

	form_v.add_child(_make_mobile_label("辅助瞄准（进局锁定）", 11, field_col, false, true) if _is_mobile else _make_label("先手开球", 12, field_col))
	if not _is_mobile:
		var starter_row := HBoxContainer.new()
		starter_row.add_theme_constant_override("separation", 5)
		form_v.add_child(starter_row)
		for opt in STARTER_OPTIONS:
			var p_key: String = opt[0]
			var p_lbl: String = opt[1]
			var btn := _make_base_button(p_lbl, 12)
			btn.custom_minimum_size = Vector2(0, 30)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cap_key := p_key
			btn.pressed.connect(func() -> void: _on_starter_selected(cap_key))
			starter_row.add_child(btn)
			_browse_starter_btns[p_key] = btn

		form_v.add_child(_make_label("辅助瞄准（进局锁定）", 12, field_col))
	var assist_grid := GridContainer.new()
	assist_grid.columns = 2
	assist_grid.add_theme_constant_override("h_separation", 5)
	assist_grid.add_theme_constant_override("v_separation", 3 if _is_mobile else 4)
	form_v.add_child(assist_grid)
	for opt in ASSIST_OPTIONS:
		var a_mode: String = str(opt[0])
		var a_lbl: String = str(opt[1])
		var btn := _make_base_button(a_lbl, 12)
		btn.custom_minimum_size = Vector2(0, opt_btn_h)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_mode := a_mode
		btn.pressed.connect(func() -> void: _on_assist_selected(cap_mode))
		assist_grid.add_child(btn)
		_browse_assist_btns[a_mode] = btn

	if _is_mobile:
		form_v.add_child(_make_mobile_label("先手开球", 11, field_col, false, true))
		var starter_row_m := HBoxContainer.new()
		starter_row_m.add_theme_constant_override("separation", 5)
		form_v.add_child(starter_row_m)
		for opt in STARTER_OPTIONS:
			var p_key: String = opt[0]
			var p_lbl: String = opt[1]
			var btn := _make_base_button(p_lbl, 12)
			btn.custom_minimum_size = Vector2(0, opt_btn_h)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cap_key := p_key
			btn.pressed.connect(func() -> void: _on_starter_selected(cap_key))
			starter_row_m.add_child(btn)
			_browse_starter_btns[p_key] = btn

	form_v.add_child(_make_mobile_label("俯视视角（进局锁定）", 11, field_col, false, true) if _is_mobile else _make_label("俯视视角（进局锁定）", 12, field_col))
	var topdown_row := HBoxContainer.new()
	topdown_row.add_theme_constant_override("separation", 5)
	form_v.add_child(topdown_row)
	var td_opts: Array = MOBILE_TOPDOWN_OPTIONS if _is_mobile else TOPDOWN_OPTIONS
	for opt in td_opts:
		var td_val: bool = bool(opt[0])
		var td_lbl: String = opt[1]
		var btn := _make_base_button(td_lbl, 12)
		btn.custom_minimum_size = Vector2(0, opt_btn_h)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if _is_mobile:
			var td_ico := MobileUiTheme.get_icon("cam_top" if td_val else "lock")
			if td_ico != null:
				btn.icon = td_ico
				btn.expand_icon = false
				btn.add_theme_constant_override("icon_max_width", 14)
				btn.add_theme_constant_override("h_separation", 5)
		var cap_td := td_val
		btn.pressed.connect(func() -> void: _on_topdown_selected(cap_td))
		topdown_row.add_child(btn)
		_browse_topdown_btns[td_val] = btn

	form_v.add_child(_make_mobile_label("球台型号（进局锁定）", 11, field_col, false, true) if _is_mobile else _make_label("球台型号（进局锁定）", 12, field_col))
	var table_grid := GridContainer.new()
	table_grid.columns = 2
	table_grid.add_theme_constant_override("h_separation", 5)
	table_grid.add_theme_constant_override("v_separation", 3 if _is_mobile else 4)
	form_v.add_child(table_grid)
	for opt in TABLE_MODEL_OPTIONS:
		var t_id: String = str(opt[0])
		var t_lbl: String = str(opt[1])
		var btn := _make_base_button(t_lbl, 12)
		btn.custom_minimum_size = Vector2(0, opt_btn_h)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_tid := t_id
		btn.pressed.connect(func() -> void: _on_table_model_selected(cap_tid))
		table_grid.add_child(btn)
		_browse_table_btns[t_id] = btn

	form_v.add_child(_make_mobile_label("球杆规则（进局锁定）", 11, field_col, false, true) if _is_mobile else _make_label("球杆规则（进局锁定）", 12, field_col))
	var cue_row := HBoxContainer.new()
	cue_row.add_theme_constant_override("separation", 5)
	form_v.add_child(cue_row)
	for opt in CUE_RULE_OPTIONS:
		var cue_allow: bool = bool(opt[0])
		var cue_lbl: String = str(opt[1])
		var btn := _make_base_button(cue_lbl, 12)
		btn.custom_minimum_size = Vector2(0, opt_btn_h)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_cue := cue_allow
		btn.pressed.connect(func() -> void: _on_cue_rule_selected(cap_cue))
		cue_row.add_child(btn)
		_browse_cue_btns[cue_allow] = btn

	if not _is_mobile:
		form_v.add_child(_make_label("赛制（进局锁定）", 12, field_col))
		var race_row := HBoxContainer.new()
		race_row.add_theme_constant_override("separation", 5)
		form_v.add_child(race_row)
		for opt in RACE_TO_OPTIONS:
			var r_val: int = int(opt[0])
			var r_lbl: String = str(opt[1])
			var btn := _make_base_button(r_lbl, 12)
			btn.custom_minimum_size = Vector2(0, 30)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			var cap_r := r_val
			btn.pressed.connect(func() -> void: _on_race_to_selected(cap_r))
			race_row.add_child(btn)
			_browse_race_btns[r_val] = btn

	var create_hint := _make_mobile_label(
		"创建后自动局域网广播 · 进局后规则锁定不可改",
		11,
		MobileUiTheme.TEXT_MUTED
	) if _is_mobile else _make_label(
		"创建后自动局域网广播 · 进局后规则锁定不可改",
		11,
		Color(0.58, 0.72, 0.82)
	)
	create_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	form_v.add_child(create_hint)

	if _is_mobile:
		_create_room_btn = MobileUiTheme.make_icon_button("play", "创建约战房间", "orange", 15)
		_create_room_btn.custom_minimum_size = Vector2(0, 44)
	else:
		_create_room_btn = _make_base_button("▶ 创建局域网房间", 15)
		_create_room_btn.custom_minimum_size = Vector2(0, 40)
		_style_accent_button(_create_room_btn, Color(0.12, 0.58, 0.42), false)
	_create_room_btn.pressed.connect(_on_create_room_pressed)
	lv.add_child(_create_room_btn)

	# Right Column: Discover & Direct IP Join (~56%)
	var right_card: PanelContainer
	if _is_mobile:
		right_card = _make_street_card(MobileUiTheme.BG_CARD, MobileUiTheme.CYBER_CYAN, 1, 3, 14, 10, Vector2(4, 4))
	else:
		right_card = _make_section_card(Color(0.048, 0.080, 0.124, 0.90), Color(0.26, 0.78, 0.98, 0.55), 12, 14)
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.size_flags_stretch_ratio = 0.56 if _is_mobile else 0.57
	row.add_child(right_card)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 9)
	right_card.add_child(rv)

	var scan_hdr := HBoxContainer.new()
	scan_hdr.add_theme_constant_override("separation", 8)
	scan_hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	rv.add_child(scan_hdr)

	if _is_mobile:
		scan_hdr.add_child(MobileUiTheme.make_icon_rect("lan", 18, MobileUiTheme.CYBER_CYAN))
		_scan_status_lbl = _make_mobile_label("正在扫描局域网房间…", 15, MobileUiTheme.CYBER_CYAN, false, true)
	else:
		_scan_status_lbl = _make_label("● 正在扫描局域网房间…", 15, Color(0.46, 0.92, 1.0))
	_scan_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scan_hdr.add_child(_scan_status_lbl)

	if _is_mobile:
		_refresh_btn = MobileUiTheme.make_icon_button("reset", "刷新扫描", "dark", 13)
		_refresh_btn.custom_minimum_size = Vector2(104, 38)
	else:
		_refresh_btn = _make_base_button("刷新扫描", 13)
		_refresh_btn.custom_minimum_size = Vector2(96, 40)
		_style_accent_button(_refresh_btn, Color(0.12, 0.34, 0.48), false)
	_refresh_btn.pressed.connect(func() -> void: refresh_scan_requested.emit())
	scan_hdr.add_child(_refresh_btn)

	var list_frame: PanelContainer
	if _is_mobile:
		list_frame = _make_street_card(MobileUiTheme.BG_VOID, MobileUiTheme.BORDER_SUBTLE, 1, 0, 8, 8, Vector2.ZERO)
	else:
		list_frame = _make_section_card(Color(0.028, 0.048, 0.075, 0.88), Color(0.22, 0.38, 0.50, 0.42), 10, 8)
	list_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(list_frame)

	_room_list_scroll = ScrollContainer.new()
	_room_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if _is_mobile:
		MobileUiTheme.style_scroll_container(_room_list_scroll, MobileUiTheme.CYBER_CYAN)
	list_frame.add_child(_room_list_scroll)

	_room_list_box = VBoxContainer.new()
	_room_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_list_box.add_theme_constant_override("separation", 10 if _is_mobile else 8)
	_room_list_scroll.add_child(_room_list_box)

	var direct_row := HBoxContainer.new()
	direct_row.add_theme_constant_override("separation", 8)
	rv.add_child(direct_row)

	_ip_edit = _make_line_edit("输入房主 IP，如 192.168.1.105", 32, Vector2(0, 42 if _is_mobile else 40), MobileUiTheme.CYBER_CYAN)
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip_edit.text_submitted.connect(func(_t: String) -> void: _on_direct_join_pressed())
	direct_row.add_child(_ip_edit)

	if _is_mobile:
		_direct_join_btn = MobileUiTheme.make_icon_button("lan", "直连加入", "cyan", 14)
		_direct_join_btn.custom_minimum_size = Vector2(114, 42)
	else:
		_direct_join_btn = _make_base_button("直连加入", 14)
		_direct_join_btn.custom_minimum_size = Vector2(98, 40)
		_style_accent_button(_direct_join_btn, Color(0.14, 0.48, 0.72), false)
	_direct_join_btn.pressed.connect(_on_direct_join_pressed)
	direct_row.add_child(_direct_join_btn)


func _build_room_view() -> void:
	var vbox := VBoxContainer.new()
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 10 if _is_mobile else 12)
	vbox.visible = false
	_room_view = vbox
	_root_vbox.add_child(_room_view)

	# Prominent room info & IP address banner
	var banner: PanelContainer
	if _is_mobile:
		banner = _make_street_card(MobileUiTheme.BG_CARD, MobileUiTheme.CYBER_CYAN, 2, 3, 14, 10, Vector2(4, 4))
	else:
		banner = _make_section_card(Color(0.052, 0.112, 0.158, 0.94), Color(0.26, 0.86, 1.0, 0.76), 12, 14)
		var b_st := banner.get_theme_stylebox("panel") as StyleBoxFlat
		if b_st != null:
			b_st.set_border_width_all(2)
	vbox.add_child(banner)

	var bv := VBoxContainer.new()
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 5)
	banner.add_child(bv)

	var rv_title_row := HBoxContainer.new()
	rv_title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	rv_title_row.add_theme_constant_override("separation", 10)
	bv.add_child(rv_title_row)

	_rv_room_name_lbl = _make_mobile_label("球友的球房", 20, MobileUiTheme.TEXT_PRIMARY, true) if _is_mobile else _make_label("球友的球房", 20, Color(0.98, 0.99, 1.0))
	rv_title_row.add_child(_rv_room_name_lbl)

	if _is_mobile:
		_rv_race_pill_panel = PanelContainer.new()
		_rv_race_pill_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_rv_race_pill_panel.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_DARK))
		_rv_race_pill_lbl = _make_mobile_label("单局决胜", 12, MobileUiTheme.TEXT_DARK, false, true)
		_rv_race_pill_panel.add_child(_rv_race_pill_lbl)
	else:
		_rv_race_pill_panel = _make_section_card(Color(0.055, 0.14, 0.19, 0.92), Color(0.28, 0.82, 0.98, 0.72), 12, 4)
		var rp_st := _rv_race_pill_panel.get_theme_stylebox("panel") as StyleBoxFlat
		if rp_st != null:
			rp_st.content_margin_left = 10
			rp_st.content_margin_right = 10
			rp_st.content_margin_top = 2
			rp_st.content_margin_bottom = 2
		_rv_race_pill_lbl = _make_label("单局决胜", 12, Color(0.56, 0.94, 1.0))
		_rv_race_pill_panel.add_child(_rv_race_pill_lbl)
	rv_title_row.add_child(_rv_race_pill_panel)

	_rv_addr_lbl = _make_mobile_label("房主地址：192.168.1.100 : 19848", 21, MobileUiTheme.CYBER_CYAN, false, false, true) if _is_mobile else _make_label("房主地址：192.168.1.100 : 19848", 22, Color(0.42, 0.94, 1.0))
	_rv_addr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(_rv_addr_lbl)

	# Dual player seat cards
	var seats_row := HBoxContainer.new()
	seats_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	seats_row.add_theme_constant_override("separation", 16)
	vbox.add_child(seats_row)

	# Host seat
	var host_card: PanelContainer
	if _is_mobile:
		host_card = _make_street_card(MobileUiTheme.BG_ELEVATED, MobileUiTheme.CYBER_CYAN, 2, 3, 14, 12, Vector2(4, 4))
	else:
		host_card = _make_section_card(Color(0.045, 0.120, 0.112, 0.92), Color(0.30, 0.94, 0.74, 0.84), 12, 14)
		var hc_st := host_card.get_theme_stylebox("panel") as StyleBoxFlat
		if hc_st != null:
			hc_st.set_border_width_all(2)
	host_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seats_row.add_child(host_card)

	var hv := VBoxContainer.new()
	hv.alignment = BoxContainer.ALIGNMENT_CENTER
	hv.add_theme_constant_override("separation", 8)
	host_card.add_child(hv)

	if _is_mobile:
		var ht_c := CenterContainer.new()
		ht_c.add_child(MobileUiTheme.make_badge_pill("房主", MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_DARK, "user"))
		hv.add_child(ht_c)
	else:
		var host_tag := _make_label("◆ 房主", 15, Color(0.40, 0.98, 0.76))
		host_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hv.add_child(host_tag)

	_rv_host_nick_lbl = _make_mobile_label("房主", 22, MobileUiTheme.TEXT_PRIMARY, false, true) if _is_mobile else _make_label("房主", 22, Color(0.98, 0.99, 1.0))
	_rv_host_nick_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rv_host_nick_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hv.add_child(_rv_host_nick_lbl)

	if _is_mobile:
		var hr_row := HBoxContainer.new()
		hr_row.alignment = BoxContainer.ALIGNMENT_CENTER
		hr_row.add_theme_constant_override("separation", 5)
		hr_row.add_child(MobileUiTheme.make_icon_rect("check", 15, MobileUiTheme.SUCCESS_GREEN))
		hr_row.add_child(_make_mobile_label("已就绪", 14, MobileUiTheme.SUCCESS_GREEN, false, true))
		hv.add_child(hr_row)
	else:
		var host_ready := _make_label("✓ 已就绪", 14, Color(0.38, 0.96, 0.72))
		host_ready.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		hv.add_child(host_ready)

	# Guest seat
	var guest_card: PanelContainer
	if _is_mobile:
		guest_card = _make_street_card(MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_SUBTLE, 1, 1, 14, 12, Vector2(4, 4))
	else:
		guest_card = _make_section_card(Color(0.055, 0.075, 0.102, 0.78), Color(0.28, 0.40, 0.50, 0.42), 12, 14)
	_rv_guest_card_style = guest_card.get_theme_stylebox("panel") as StyleBoxFlat
	guest_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seats_row.add_child(guest_card)

	var gv := VBoxContainer.new()
	gv.alignment = BoxContainer.ALIGNMENT_CENTER
	gv.add_theme_constant_override("separation", 8)
	guest_card.add_child(gv)

	if _is_mobile:
		var gt_c := CenterContainer.new()
		gt_c.add_child(MobileUiTheme.make_badge_pill("挑战者", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY, "bolt"))
		gv.add_child(gt_c)
	else:
		var guest_tag := _make_label("◎ 挑战者", 15, GOLD_ACCENT)
		guest_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		gv.add_child(guest_tag)

	_rv_guest_nick_lbl = _make_mobile_label("等待对手加入…", 22, MobileUiTheme.TEXT_MUTED, false, true) if _is_mobile else _make_label("等待对手加入…", 22, Color(0.56, 0.66, 0.74))
	_rv_guest_nick_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rv_guest_nick_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	gv.add_child(_rv_guest_nick_lbl)

	if _is_mobile:
		var gs_row := HBoxContainer.new()
		gs_row.alignment = BoxContainer.ALIGNMENT_CENTER
		gs_row.add_theme_constant_override("separation", 5)
		_rv_guest_status_icon = MobileUiTheme.make_icon_rect("info", 15, MobileUiTheme.TEXT_MUTED)
		gs_row.add_child(_rv_guest_status_icon)
		_rv_guest_status_lbl = _make_mobile_label("等待加入", 14, MobileUiTheme.TEXT_MUTED, false, true)
		gs_row.add_child(_rv_guest_status_lbl)
		gv.add_child(gs_row)
	else:
		_rv_guest_status_lbl = _make_label("● 等待加入", 14, Color(0.54, 0.64, 0.72))
		_rv_guest_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		gv.add_child(_rv_guest_status_lbl)

	# Match rules bar (editable by host, read-only for guest)
	var policy_card: PanelContainer
	if _is_mobile:
		policy_card = _make_street_card(MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_STRONG, 1, 0, 12, 10, Vector2(3, 3))
	else:
		policy_card = _make_section_card(Color(0.044, 0.072, 0.108, 0.90), Color(0.30, 0.52, 0.66, 0.48), 10, 10)
	vbox.add_child(policy_card)

	var policy_holder := VBoxContainer.new()
	policy_holder.add_theme_constant_override("separation", 6)
	policy_card.add_child(policy_holder)

	_rv_rules_edit_box = VBoxContainer.new()
	_rv_rules_edit_box.add_theme_constant_override("separation", 5)
	policy_holder.add_child(_rv_rules_edit_box)

	var row_lbl_col := MobileUiTheme.TEXT_SECONDARY if _is_mobile else Color(0.82, 0.92, 0.98)

	_rv_starter_edit_row = HBoxContainer.new()
	_rv_starter_edit_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_rv_starter_edit_row.add_theme_constant_override("separation", 8)
	_rv_rules_edit_box.add_child(_rv_starter_edit_row)

	_rv_starter_edit_row.add_child(_make_label("开球：", 13, row_lbl_col))
	for opt in STARTER_OPTIONS:
		var p_key: String = opt[0]
		var p_lbl: String = opt[1]
		var btn := _make_base_button(p_lbl, 13)
		btn.custom_minimum_size = Vector2(98, 30)
		var cap_key := p_key
		btn.pressed.connect(func() -> void: _on_starter_selected(cap_key))
		_rv_starter_edit_row.add_child(btn)
		_rv_starter_btns[p_key] = btn

	var row_gap := Control.new()
	row_gap.custom_minimum_size = Vector2(22, 0)
	_rv_starter_edit_row.add_child(row_gap)

	_rv_starter_edit_row.add_child(_make_label("俯视：", 13, row_lbl_col))
	for opt in ROOM_TOPDOWN_OPTIONS:
		var td_val: bool = bool(opt[0])
		var td_lbl: String = opt[1]
		var btn := _make_base_button(td_lbl, 13)
		btn.custom_minimum_size = Vector2(88, 30)
		var cap_td := td_val
		btn.pressed.connect(func() -> void: _on_topdown_selected(cap_td))
		_rv_starter_edit_row.add_child(btn)
		_room_topdown_btns[td_val] = btn

	var assist_edit_row := HBoxContainer.new()
	assist_edit_row.alignment = BoxContainer.ALIGNMENT_CENTER
	assist_edit_row.add_theme_constant_override("separation", 8)
	_rv_rules_edit_box.add_child(assist_edit_row)

	assist_edit_row.add_child(_make_label("辅助线（进局锁定）：", 13, row_lbl_col))
	for opt in ASSIST_OPTIONS:
		var a_mode: String = str(opt[0])
		var a_lbl: String = str(opt[1])
		var btn := _make_base_button(a_lbl, 12)
		btn.custom_minimum_size = Vector2(124, 30)
		var cap_mode := a_mode
		btn.pressed.connect(func() -> void: _on_assist_selected(cap_mode))
		assist_edit_row.add_child(btn)
		_room_assist_btns[a_mode] = btn

	var table_edit_row := HBoxContainer.new()
	table_edit_row.alignment = BoxContainer.ALIGNMENT_CENTER
	table_edit_row.add_theme_constant_override("separation", 6)
	_rv_rules_edit_box.add_child(table_edit_row)

	table_edit_row.add_child(_make_label("球台：", 13, row_lbl_col))
	for opt in TABLE_MODEL_OPTIONS:
		var t_id: String = str(opt[0])
		var t_lbl: String = str(opt[1])
		var btn := _make_base_button(t_lbl, 12)
		btn.custom_minimum_size = Vector2(110, 30)
		var cap_tid := t_id
		btn.pressed.connect(func() -> void: _on_table_model_selected(cap_tid))
		table_edit_row.add_child(btn)
		_room_table_btns[t_id] = btn

	var eq_gap := Control.new()
	eq_gap.custom_minimum_size = Vector2(16, 0)
	table_edit_row.add_child(eq_gap)

	table_edit_row.add_child(_make_label("球杆：", 13, row_lbl_col))
	for opt in CUE_RULE_OPTIONS:
		var cue_allow: bool = bool(opt[0])
		var cue_lbl: String = str(opt[1])
		var btn := _make_base_button(cue_lbl, 12)
		btn.custom_minimum_size = Vector2(88, 30)
		var cap_cue := cue_allow
		btn.pressed.connect(func() -> void: _on_cue_rule_selected(cap_cue))
		table_edit_row.add_child(btn)
		_room_cue_btns[cue_allow] = btn

	var race_edit_row := HBoxContainer.new()
	race_edit_row.alignment = BoxContainer.ALIGNMENT_CENTER
	race_edit_row.add_theme_constant_override("separation", 8)
	_rv_rules_edit_box.add_child(race_edit_row)

	race_edit_row.add_child(_make_label("赛制（进局锁定）：", 13, row_lbl_col))
	for opt in ROOM_RACE_TO_OPTIONS:
		var r_val: int = int(opt[0])
		var r_lbl: String = str(opt[1])
		var btn := _make_base_button(r_lbl, 12)
		btn.custom_minimum_size = Vector2(84, 30)
		var cap_r := r_val
		btn.pressed.connect(func() -> void: _on_race_to_selected(cap_r))
		race_edit_row.add_child(btn)
		_room_race_btns[r_val] = btn

	_rv_starter_readonly_lbl = _make_mobile_label("本局规则（进局锁定）：房主先开  ·  实战短线 · 允许俯视", 14, MobileUiTheme.NEON_LIME, false, true) if _is_mobile else _make_label("本局规则（进局锁定）：房主先开  ·  实战短线 · 允许俯视", 15, GOLD_ACCENT)
	_rv_starter_readonly_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rv_starter_readonly_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rv_starter_readonly_lbl.visible = false
	policy_holder.add_child(_rv_starter_readonly_lbl)

	if _is_mobile:
		var sync_row := HBoxContainer.new()
		sync_row.alignment = BoxContainer.ALIGNMENT_CENTER
		sync_row.add_theme_constant_override("separation", 6)
		_rv_rules_sync_icon = MobileUiTheme.make_icon_rect("info", 14, MobileUiTheme.TEXT_MUTED)
		sync_row.add_child(_rv_rules_sync_icon)
		_rv_rules_sync_lbl = _make_mobile_label("对手加入后将自动校验双方规则一致", 13, MobileUiTheme.TEXT_MUTED)
		sync_row.add_child(_rv_rules_sync_lbl)
		policy_holder.add_child(sync_row)
	else:
		_rv_rules_sync_lbl = _make_label("● 对手加入后将自动校验双方规则一致", 13, Color(0.60, 0.72, 0.82))
		_rv_rules_sync_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		policy_holder.add_child(_rv_rules_sync_lbl)

	# Bottom action buttons
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	vbox.add_child(btn_row)

	if _is_mobile:
		_rv_start_btn = MobileUiTheme.make_icon_button("", "等待对手加入后开局", "dark", 15)
		_rv_start_btn.custom_minimum_size = Vector2(246, 46)
		_rv_start_btn.disabled = true
	else:
		_rv_start_btn = _make_base_button("等待对手加入后开局", 16)
		_rv_start_btn.custom_minimum_size = Vector2(246, 44)
		_rv_start_btn.disabled = true
		_style_accent_button(_rv_start_btn, Color(0.16, 0.22, 0.27), true)
	_rv_start_btn.pressed.connect(func() -> void: start_match_requested.emit())
	btn_row.add_child(_rv_start_btn)

	_rv_wait_lbl = _make_mobile_label("已加入房间，等待房主点击开始对局…", 15, MobileUiTheme.TEXT_SECONDARY, false, true) if _is_mobile else _make_label("已加入房间，等待房主点击开始对局…", 15, Color(0.80, 0.92, 0.98))
	_rv_wait_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rv_wait_lbl.visible = false
	btn_row.add_child(_rv_wait_lbl)

	if _is_mobile:
		_rv_leave_btn = MobileUiTheme.make_icon_button("close", "解散房间", "danger", 15)
		_rv_leave_btn.custom_minimum_size = Vector2(148, 46)
	else:
		_rv_leave_btn = _make_base_button("解散房间", 15)
		_rv_leave_btn.custom_minimum_size = Vector2(142, 44)
		_style_accent_button(_rv_leave_btn, Color(0.46, 0.20, 0.22), false)
	_rv_leave_btn.pressed.connect(_on_leave_room_pressed)
	btn_row.add_child(_rv_leave_btn)


func _update_responsive_layout() -> void:
	if _modal == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var vp_sz := vp.get_visible_rect().size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		return
	var mw := clampf(vp_sz.x - (44.0 if _is_mobile else 56.0), 360.0, 1180.0 if _is_mobile else 960.0)
	var mh := clampf(vp_sz.y - (28.0 if _is_mobile else 40.0), 320.0, 668.0 if _is_mobile else 620.0)
	_modal.custom_minimum_size = Vector2(mw, mh)
	if _modal_mat != null:
		_modal_mat.set_shader_parameter("panel_size", Vector2(mw, mh))
	if _root_vbox != null:
		_root_vbox.add_theme_constant_override("separation", 7 if vp_sz.y < 760.0 else 9)


func _parse_ip_and_port(raw: String) -> Dictionary:
	var txt := raw.strip_edges()
	if txt.is_empty():
		return {"ok": false}
	var host := txt
	var port := DEFAULT_PORT
	var colon_idx := txt.find(":")
	if colon_idx != -1:
		if txt.find(":", colon_idx + 1) != -1:
			return {"ok": false}
		host = txt.substr(0, colon_idx).strip_edges()
		var port_str := txt.substr(colon_idx + 1).strip_edges()
		if port_str.is_empty() or not port_str.is_valid_int():
			return {"ok": false}
		port = port_str.to_int()
		if port < 1 or port > 65535:
			return {"ok": false}
	var parts := host.split(".")
	if parts.size() != 4:
		return {"ok": false}
	for p in parts:
		if p.is_empty() or p.length() > 3:
			return {"ok": false}
		for i in range(p.length()):
			var ch := p.unicode_at(i)
			if ch < 48 or ch > 57:
				return {"ok": false}
		var oct := p.to_int()
		if oct < 0 or oct > 255:
			return {"ok": false}
	return {"ok": true, "ip": host, "port": port}


func _normalize_starter_policy(policy: String) -> String:
	match policy:
		"host", "guest", "random":
			return policy
		_:
			return "host"


func _starter_policy_label(policy: String) -> String:
	match policy:
		"guest":
			return "客队先开"
		"random":
			return "随机先手"
		_:
			return "房主先开"


func _normalize_aim_assist_mode(raw: Variant) -> String:
	if raw is String:
		var valid := LanProtocol.validate_network_aim_mode((raw as String).strip_edges().to_lower())
		if not valid.is_empty():
			return valid
	elif typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
		var mapped := LanProtocol.aim_level_to_mode(int(raw))
		if not mapped.is_empty():
			return mapped
	return "geometric_pro"


func _format_room_rules_short(aim_mode: String, allow_top_down: bool) -> String:
	return LanProtocol.format_room_rules_short(_normalize_aim_assist_mode(aim_mode), allow_top_down)


func _normalize_table_model_id(raw: String) -> String:
	var clean := raw.strip_edges().to_lower()
	return clean if EquipmentCatalog.is_valid_table_id(clean) else EquipmentCatalog.DEFAULT_TABLE_ID


func _table_model_label(table_id: String) -> String:
	var data := EquipmentCatalog.get_table(_normalize_table_model_id(table_id))
	return str(data.get("name", "星牌标准赛台"))


func _cue_rule_label(allow_custom_cue: bool) -> String:
	return "自由配杆" if allow_custom_cue else "统一标准杆"


func _normalize_race_to(val: int) -> int:
	match val:
		1, 2, 3, 5:
			return val
		_:
			return 1


func _format_race_label(race_to: int) -> String:
	var r := _normalize_race_to(race_to)
	return "单局" if r <= 1 else ("抢%d局" % r)


func _format_race_guest_label(race_to: int, alternate_break: bool) -> String:
	var r := _normalize_race_to(race_to)
	if r <= 1:
		return "单局决胜"
	return ("抢 %d 局 · 交替开球" % r) if alternate_break else ("抢 %d 局 · 固定开球" % r)


func _format_room_rules_full(aim_mode: String, allow_top_down: bool, table_model_id: String, allow_custom_cue: bool, race_to: int = -1) -> String:
	var base := "%s · %s · %s" % [
		_format_room_rules_short(aim_mode, allow_top_down),
		_table_model_label(table_model_id),
		_cue_rule_label(allow_custom_cue),
	]
	if race_to >= 1:
		return "%s · %s" % [_format_race_label(race_to), base]
	return base


func _make_section_card(bg_col: Color, border_col: Color, radius: int, pad: int) -> PanelContainer:
	var p := PanelContainer.new()
	var st := StyleBoxFlat.new()
	st.bg_color = bg_col
	st.border_color = border_col
	st.set_border_width_all(1)
	st.set_corner_radius_all(radius)
	st.set_content_margin_all(pad)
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


func _make_line_edit(placeholder: String, max_len: int, min_sz: Vector2, mobile_accent: Color = MobileUiTheme.CYBER_CYAN) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = placeholder
	le.max_length = max_len
	le.custom_minimum_size = min_sz
	if _is_mobile:
		MobileUiTheme.style_line_edit(le, mobile_accent)
		le.add_theme_font_size_override("font_size", 14)
		return le
	if _ui_font != null:
		le.add_theme_font_override("font", _ui_font)
	le.add_theme_font_size_override("font_size", 14)
	le.add_theme_color_override("font_color", Color(0.96, 0.99, 1.0))
	le.add_theme_color_override("font_placeholder_color", Color(0.50, 0.62, 0.72))

	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0.032, 0.052, 0.082, 0.95)
	normal.border_color = Color(0.28, 0.48, 0.62, 0.62)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 10
	normal.content_margin_right = 10
	normal.content_margin_top = 6
	normal.content_margin_bottom = 6
	le.add_theme_stylebox_override("normal", normal)

	var focused := normal.duplicate() as StyleBoxFlat
	focused.border_color = CYAN_ACCENT
	focused.set_border_width_all(2)
	le.add_theme_stylebox_override("focus", focused)
	return le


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


func _clean_mobile_status(raw: String) -> String:
	var out := MobileUiTheme.sanitize_mobile_text(raw)
	for prefix in ["✓ ", "× ", String.chr(0x26A0) + " ", "… "]:
		if out.begins_with(prefix):
			out = out.substr(prefix.length()).strip_edges()
	return out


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

	var text_col := Color(0.58, 0.66, 0.72) if is_disabled else Color(0.98, 0.99, 1.0)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", text_col)
	btn.add_theme_color_override("font_pressed_color", text_col)
	btn.add_theme_color_override("font_disabled_color", Color(0.58, 0.66, 0.72))


func _style_toggle_button(btn: Button, selected: bool, compact: bool = false) -> void:
	var st := StyleBoxFlat.new()
	if selected:
		st.bg_color = Color(0.16, 0.44, 0.58, 0.96)
		st.border_color = GOLD_ACCENT
		st.set_border_width_all(2)
		btn.add_theme_color_override("font_color", Color(1.0, 0.95, 0.78))
		btn.add_theme_color_override("font_hover_color", Color(1.0, 0.97, 0.85))
	else:
		st.bg_color = Color(0.07, 0.11, 0.155, 0.88)
		st.border_color = Color(0.26, 0.40, 0.50, 0.52)
		st.set_border_width_all(1)
		btn.add_theme_color_override("font_color", Color(0.76, 0.86, 0.94))
		btn.add_theme_color_override("font_hover_color", Color(0.92, 0.97, 1.0))
	st.set_corner_radius_all(8)
	st.content_margin_left = 4 if compact else 8
	st.content_margin_right = 4 if compact else 8
	st.content_margin_top = 4 if compact else 6
	st.content_margin_bottom = 4 if compact else 6
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.10)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)


func _style_cyan_toggle_button(btn: Button, selected: bool, compact: bool = false) -> void:
	var st := StyleBoxFlat.new()
	if selected:
		st.bg_color = Color(0.08, 0.34, 0.48, 0.96)
		st.border_color = CYAN_ACCENT
		st.set_border_width_all(2)
		btn.add_theme_color_override("font_color", Color(0.86, 0.98, 1.0))
		btn.add_theme_color_override("font_hover_color", Color(0.94, 1.0, 1.0))
	else:
		st.bg_color = Color(0.07, 0.11, 0.155, 0.88)
		st.border_color = Color(0.26, 0.40, 0.50, 0.52)
		st.set_border_width_all(1)
		btn.add_theme_color_override("font_color", Color(0.76, 0.86, 0.94))
		btn.add_theme_color_override("font_hover_color", Color(0.92, 0.97, 1.0))
	st.set_corner_radius_all(8)
	st.content_margin_left = 4 if compact else 8
	st.content_margin_right = 4 if compact else 8
	st.content_margin_top = 4 if compact else 6
	st.content_margin_bottom = 4 if compact else 6
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.10)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)


func _style_topdown_toggle_button(btn: Button, is_allow_option: bool, selected: bool, compact: bool = false) -> void:
	var st := StyleBoxFlat.new()
	if selected:
		if is_allow_option:
			st.bg_color = Color(0.09, 0.40, 0.36, 0.96)
			st.border_color = Color(0.32, 0.94, 0.76)
			btn.add_theme_color_override("font_color", Color(0.84, 1.0, 0.94))
			btn.add_theme_color_override("font_hover_color", Color(0.92, 1.0, 0.97))
		else:
			st.bg_color = Color(0.46, 0.18, 0.12, 0.96)
			st.border_color = WARN_ORANGE
			btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.84))
			btn.add_theme_color_override("font_hover_color", Color(1.0, 0.95, 0.90))
		st.set_border_width_all(2)
	else:
		st.bg_color = Color(0.07, 0.11, 0.155, 0.88)
		st.border_color = Color(0.26, 0.40, 0.50, 0.52)
		st.set_border_width_all(1)
		btn.add_theme_color_override("font_color", Color(0.76, 0.86, 0.94))
		btn.add_theme_color_override("font_hover_color", Color(0.92, 0.97, 1.0))
	st.set_corner_radius_all(8)
	st.content_margin_left = 4 if compact else 8
	st.content_margin_right = 4 if compact else 8
	st.content_margin_top = 4 if compact else 6
	st.content_margin_bottom = 4 if compact else 6
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.10)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)
