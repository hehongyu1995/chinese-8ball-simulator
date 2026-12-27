class_name LanLobbyModal
extends CanvasLayer

## Dark-glass responsive LAN PVP Lobby modal (Browse/Create & Room Waiting views).
## Supports desktop (1440x810 / 4K) and mobile landscape (1600x720) with >= 40px touch targets.
## Strictly zero Emoji; uses only bundled NotoSansSC glyphs and vector symbols.

signal closed()
signal nickname_changed(nickname: String)
signal create_room_requested(nickname: String, room_name: String, starter_policy: String, aim_assist_level: int, allow_top_down: bool)
signal join_room_requested(ip: String, port: int, nickname: String)
signal starter_policy_changed(policy: String)
signal lobby_rules_changed(starter_policy: String, aim_assist_level: int, allow_top_down: bool)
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
	[0, "简洁实战"],
	[1, "教学详解"],
	[2, "基础瞄准"],
	[3, "关闭"],
]

const TOPDOWN_OPTIONS: Array = [
	[true, "● 允许俯视"],
	[false, "× 禁用俯视（拟真）"],
]

const ROOM_TOPDOWN_OPTIONS: Array = [
	[true, "允许"],
	[false, "禁用"],
]

var _ui_font: Font = null
var _root: Control = null
var _modal: PanelContainer = null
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
var _browse_assist_btns: Dictionary = {} # int -> Button
var _browse_topdown_btns: Dictionary = {} # bool -> Button
var _create_room_btn: Button = null
var _scan_status_lbl: Label = null
var _refresh_btn: Button = null
var _room_list_scroll: ScrollContainer = null
var _room_list_box: VBoxContainer = null
var _ip_edit: LineEdit = null
var _direct_join_btn: Button = null

# View B: Room Waiting widgets
var _rv_room_name_lbl: Label = null
var _rv_addr_lbl: Label = null
var _rv_host_nick_lbl: Label = null
var _rv_guest_card_style: StyleBoxFlat = null
var _rv_guest_nick_lbl: Label = null
var _rv_guest_status_lbl: Label = null
var _rv_rules_edit_box: VBoxContainer = null
var _rv_starter_edit_row: HBoxContainer = null
var _rv_starter_btns: Dictionary = {} # policy -> Button
var _room_assist_btns: Dictionary = {} # int -> Button
var _room_topdown_btns: Dictionary = {} # bool -> Button
var _rv_starter_readonly_lbl: Label = null
var _rv_start_btn: Button = null
var _rv_wait_lbl: Label = null
var _rv_leave_btn: Button = null

# Footer status bar
var _status_lbl: Label = null

# Internal state
var _in_room: bool = false
var _is_host: bool = false
var _starter_policy: String = "host"
var _aim_assist_level: int = 0
var _allow_top_down: bool = true
var _local_ip: String = "—"
var _cached_rooms: Array = []
var _suppress_nick_signal: bool = false
var _is_connecting: bool = false


func _init() -> void:
	layer = 14


func _ready() -> void:
	_ui_font = UiFont.get_font()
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
	aim_assist_level: int = 0,
	allow_top_down: bool = true
) -> void:
	_in_room = true
	_is_host = is_host
	_is_connecting = false
	_starter_policy = _normalize_starter_policy(starter_policy)
	_aim_assist_level = _normalize_aim_assist_level(aim_assist_level)
	_allow_top_down = allow_top_down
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
	if _rv_host_nick_lbl != null:
		_rv_host_nick_lbl.text = host_nick if not host_nick.is_empty() else "房主"

	var has_guest := not guest_nick.strip_edges().is_empty()
	if _rv_guest_nick_lbl != null:
		_rv_guest_nick_lbl.text = guest_nick.strip_edges() if has_guest else "等待对手加入…"
		_rv_guest_nick_lbl.add_theme_color_override(
			"font_color",
			Color(0.98, 0.99, 1.0) if has_guest else Color(0.56, 0.66, 0.74)
		)
	if _rv_guest_status_lbl != null:
		if has_guest:
			_rv_guest_status_lbl.text = "✓ 已就绪"
			_rv_guest_status_lbl.add_theme_color_override("font_color", GOLD_ACCENT)
		else:
			_rv_guest_status_lbl.text = "● 等待加入"
			_rv_guest_status_lbl.add_theme_color_override("font_color", Color(0.54, 0.64, 0.72))
	if _rv_guest_card_style != null:
		_rv_guest_card_style.bg_color = Color(0.11, 0.085, 0.04, 0.92) if has_guest else Color(0.055, 0.075, 0.102, 0.78)
		_rv_guest_card_style.border_color = Color(0.98, 0.78, 0.28, 0.86) if has_guest else Color(0.28, 0.40, 0.50, 0.42)
		_rv_guest_card_style.set_border_width_all(2 if has_guest else 1)

	if _rv_rules_edit_box != null:
		_rv_rules_edit_box.visible = is_host
	if _rv_starter_readonly_lbl != null:
		_rv_starter_readonly_lbl.visible = not is_host
		_rv_starter_readonly_lbl.text = "本局规则（进局锁定）：%s  ·  辅助线：%s  ·  俯视视角：%s" % [
			_starter_policy_label(_starter_policy),
			_assist_level_label(_aim_assist_level),
			_topdown_readonly_label(_allow_top_down),
		]
	_refresh_rule_buttons()

	if _rv_start_btn != null:
		_rv_start_btn.visible = is_host
		_rv_start_btn.disabled = not has_guest
		_rv_start_btn.text = "▶ 开始对局" if has_guest else "等待对手加入后开局"
		_style_accent_button(
			_rv_start_btn,
			Color(0.12, 0.58, 0.42) if has_guest else Color(0.16, 0.22, 0.27),
			not has_guest
		)
	if _rv_wait_lbl != null:
		_rv_wait_lbl.visible = not is_host
	if _rv_leave_btn != null:
		_rv_leave_btn.text = "解散房间" if is_host else "离开房间"

	if is_host:
		if has_guest:
			set_status("✓ 对手已就绪！点击「开始对局」进入球台", OK_STATUS_COLOR)
		else:
			set_status("● 房间已创建并广播，等待好友加入或报上方地址直连", CYAN_ACCENT)
	else:
		set_status("✓ 已加入房间，等待房主点击开始对局…", OK_STATUS_COLOR)


func set_status(msg: String, col: Color = Color(0.76, 0.88, 0.96)) -> void:
	if _status_lbl == null:
		return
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
		"昵称：",
		"输入昵称",
		"本机 IP：",
		"未检测到",
		"关闭 (Esc)",
		"请确保两台设备连接同一 Wi-Fi 或手机热点 · 支持安卓与电脑跨平台对战",
		"创建房间（当房主）",
		"房间名称",
		"留空自动使用 \"球友的球房\"",
		"先手开球",
		"房主先开",
		"客队先开",
		"随机先手",
		"辅助瞄准（进局锁定）",
		"简洁实战",
		"教学详解",
		"基础瞄准",
		"关闭",
		"关闭辅助",
		"俯视视角（进局锁定）",
		"● 允许俯视",
		"× 禁用俯视（拟真）",
		"创建后自动局域网广播 · 进局后规则锁定不可改",
		"▶ 创建局域网房间",
		"● 正在扫描局域网房间…",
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
		"输入房主 IP，如 192.168.1.105",
		"直连加入",
		"房主地址：",
		"◆ 房主",
		"✓ 已就绪",
		"◎ 挑战者",
		"等待对手加入…",
		"● 等待加入",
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
		"等待对手加入后开局",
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


func _on_starter_selected(policy: String) -> void:
	_starter_policy = _normalize_starter_policy(policy)
	_refresh_rule_buttons()
	if _in_room and _is_host:
		starter_policy_changed.emit(_starter_policy)
		lobby_rules_changed.emit(_starter_policy, _aim_assist_level, _allow_top_down)


func _on_assist_selected(level: int) -> void:
	_aim_assist_level = _normalize_aim_assist_level(level)
	_refresh_rule_buttons()
	if _in_room and _is_host:
		lobby_rules_changed.emit(_starter_policy, _aim_assist_level, _allow_top_down)


func _on_topdown_selected(allowed: bool) -> void:
	_allow_top_down = allowed
	_refresh_rule_buttons()
	if _in_room and _is_host:
		lobby_rules_changed.emit(_starter_policy, _aim_assist_level, _allow_top_down)


func _refresh_rule_buttons() -> void:
	for policy in _browse_starter_btns.keys():
		var btn: Button = _browse_starter_btns[policy]
		_style_toggle_button(btn, policy == _starter_policy, true)
	for policy in _rv_starter_btns.keys():
		var btn: Button = _rv_starter_btns[policy]
		_style_toggle_button(btn, policy == _starter_policy, true)
	for level in _browse_assist_btns.keys():
		var btn: Button = _browse_assist_btns[level]
		_style_cyan_toggle_button(btn, int(level) == _aim_assist_level, true)
	for level in _room_assist_btns.keys():
		var btn: Button = _room_assist_btns[level]
		_style_cyan_toggle_button(btn, int(level) == _aim_assist_level, false)
	for allow_key in _browse_topdown_btns.keys():
		var btn: Button = _browse_topdown_btns[allow_key]
		var is_allow := bool(allow_key)
		_style_topdown_toggle_button(btn, is_allow, is_allow == _allow_top_down, true)
	for allow_key in _room_topdown_btns.keys():
		var btn: Button = _room_topdown_btns[allow_key]
		var is_allow := bool(allow_key)
		_style_topdown_toggle_button(btn, is_allow, is_allow == _allow_top_down, false)


func _on_create_room_pressed() -> void:
	if _is_connecting:
		return
	var nick := get_nickname()
	var room := _room_name_edit.text.strip_edges() if _room_name_edit != null else ""
	if room.is_empty():
		room = "%s的球房" % nick
	create_room_requested.emit(nick, room, _starter_policy, _aim_assist_level, _allow_top_down)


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
		_style_accent_button(_create_room_btn, Color(0.12, 0.58, 0.42), not enabled)
	if _direct_join_btn != null:
		_direct_join_btn.disabled = not enabled
		_style_accent_button(_direct_join_btn, Color(0.14, 0.48, 0.72), not enabled)
	if _refresh_btn != null:
		_refresh_btn.disabled = not enabled


func _rebuild_room_list() -> void:
	if _room_list_box == null:
		return
	for ch in _room_list_box.get_children():
		ch.queue_free()

	if _scan_status_lbl != null:
		if _cached_rooms.is_empty():
			_scan_status_lbl.text = "● 正在扫描局域网房间…"
		else:
			_scan_status_lbl.text = "● 已发现 %d 个局域网房间" % _cached_rooms.size()

	if _cached_rooms.is_empty():
		var empty_box := VBoxContainer.new()
		empty_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
		empty_box.alignment = BoxContainer.ALIGNMENT_CENTER
		empty_box.add_theme_constant_override("separation", 6)
		_room_list_box.add_child(empty_box)

		var e_title := _make_label("暂未发现局域网房间", 15, Color(0.76, 0.85, 0.92))
		e_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty_box.add_child(e_title)

		var e_hint := _make_label(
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

	var card := _make_section_card(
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
	info_v.add_theme_constant_override("separation", 3)
	row.add_child(info_v)

	var top_info := HBoxContainer.new()
	top_info.add_theme_constant_override("separation", 8)
	info_v.add_child(top_info)

	var name_lbl := _make_label(
		room_name,
		15,
		Color(0.96, 0.98, 1.0) if not in_match else Color(0.62, 0.68, 0.74)
	)
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_info.add_child(name_lbl)

	var badge := _make_label(
		"对战中 2/2" if in_match else ("等待中 %d/%d" % [clampi(player_count, 1, max_players), max_players]),
		12,
		Color(0.56, 0.64, 0.72) if in_match else OK_STATUS_COLOR
	)
	top_info.add_child(badge)

	var addr_lbl := _make_label(
		"房主：%s  ·  %s:%d" % [host_name, ip, port],
		12,
		Color(0.66, 0.79, 0.88) if not in_match else Color(0.48, 0.54, 0.60)
	)
	addr_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(addr_lbl)

	var aim_assist_level := _normalize_aim_assist_level(int(room.get("aim_assist_level", 0)))
	var allow_top_down := bool(room.get("allow_top_down", true))
	var is_hardcore := (aim_assist_level == 3 or not allow_top_down)
	var td_short := "允许俯视" if allow_top_down else "禁用俯视"
	var rules_col := GOLD_ACCENT if (is_hardcore and not in_match) else (Color(0.46, 0.88, 0.98) if not in_match else Color(0.48, 0.54, 0.60))
	var rules_lbl := _make_label(
		"规则：%s · %s" % [_assist_level_short_badge(aim_assist_level), td_short],
		12,
		rules_col
	)
	rules_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_v.add_child(rules_lbl)

	var join_btn := _make_base_button("▶ 加入", 14)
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
	scrim.color = Color(0.015, 0.025, 0.042, 0.74)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	_modal = PanelContainer.new()
	_modal.custom_minimum_size = Vector2(920, 560)
	_modal.mouse_filter = Control.MOUSE_FILTER_STOP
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
	_root_vbox.add_theme_constant_override("separation", 9)
	_modal.add_child(_root_vbox)

	# Header bar
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	_root_vbox.add_child(hdr)

	var title_lbl := _make_label("◆ 局域网联机对战 (LAN PVP)", 20, Color(0.98, 0.99, 1.0))
	hdr.add_child(title_lbl)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(hdr_sp)

	hdr.add_child(_make_label("昵称：", 14, Color(0.78, 0.89, 0.96)))
	_nickname_edit = _make_line_edit("输入昵称", 12, Vector2(138, 40))
	_nickname_edit.text_changed.connect(_on_nickname_changed)
	_nickname_edit.text_submitted.connect(_on_nickname_changed)
	hdr.add_child(_nickname_edit)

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
	var hint_lbl := _make_label(
		"请确保两台设备连接同一 Wi-Fi 或手机热点 · 支持安卓与电脑跨平台对战",
		13,
		Color(0.68, 0.84, 0.94)
	)
	_root_vbox.add_child(hint_lbl)
	_root_vbox.add_child(HSeparator.new())

	# Build View A and View B
	_build_browse_view()
	_build_room_view()

	# Bottom status bar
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

	# Left Column: Create Room (~43%)
	var left_card := _make_section_card(Color(0.048, 0.088, 0.118, 0.90), Color(0.24, 0.82, 0.68, 0.55), 12, 12)
	left_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_card.size_flags_stretch_ratio = 0.43
	row.add_child(left_card)

	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", 6)
	left_card.add_child(lv)

	lv.add_child(_make_label("创建房间（当房主）", 16, Color(0.42, 0.98, 0.78)))

	lv.add_child(_make_label("房间名称", 12, Color(0.76, 0.88, 0.96)))
	_room_name_edit = _make_line_edit("留空自动使用 \"球友的球房\"", 18, Vector2(0, 36))
	lv.add_child(_room_name_edit)

	lv.add_child(_make_label("先手开球", 12, Color(0.76, 0.88, 0.96)))
	var starter_row := HBoxContainer.new()
	starter_row.add_theme_constant_override("separation", 6)
	lv.add_child(starter_row)
	for opt in STARTER_OPTIONS:
		var p_key: String = opt[0]
		var p_lbl: String = opt[1]
		var btn := _make_base_button(p_lbl, 12)
		btn.custom_minimum_size = Vector2(0, 32)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_key := p_key
		btn.pressed.connect(func() -> void: _on_starter_selected(cap_key))
		starter_row.add_child(btn)
		_browse_starter_btns[p_key] = btn

	lv.add_child(_make_label("辅助瞄准（进局锁定）", 12, Color(0.76, 0.88, 0.96)))
	var assist_row := HBoxContainer.new()
	assist_row.add_theme_constant_override("separation", 5)
	lv.add_child(assist_row)
	for opt in ASSIST_OPTIONS:
		var a_level: int = int(opt[0])
		var a_lbl: String = opt[1]
		var btn := _make_base_button(a_lbl, 12)
		btn.custom_minimum_size = Vector2(0, 32)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_level := a_level
		btn.pressed.connect(func() -> void: _on_assist_selected(cap_level))
		assist_row.add_child(btn)
		_browse_assist_btns[a_level] = btn

	lv.add_child(_make_label("俯视视角（进局锁定）", 12, Color(0.76, 0.88, 0.96)))
	var topdown_row := HBoxContainer.new()
	topdown_row.add_theme_constant_override("separation", 6)
	lv.add_child(topdown_row)
	for opt in TOPDOWN_OPTIONS:
		var td_val: bool = bool(opt[0])
		var td_lbl: String = opt[1]
		var btn := _make_base_button(td_lbl, 12)
		btn.custom_minimum_size = Vector2(0, 32)
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var cap_td := td_val
		btn.pressed.connect(func() -> void: _on_topdown_selected(cap_td))
		topdown_row.add_child(btn)
		_browse_topdown_btns[td_val] = btn

	var create_hint := _make_label(
		"创建后自动局域网广播 · 进局后规则锁定不可改",
		11,
		Color(0.58, 0.72, 0.82)
	)
	create_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lv.add_child(create_hint)

	var lv_sp := Control.new()
	lv_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lv.add_child(lv_sp)

	_create_room_btn = _make_base_button("▶ 创建局域网房间", 15)
	_create_room_btn.custom_minimum_size = Vector2(0, 42)
	_style_accent_button(_create_room_btn, Color(0.12, 0.58, 0.42), false)
	_create_room_btn.pressed.connect(_on_create_room_pressed)
	lv.add_child(_create_room_btn)

	# Right Column: Discover & Direct IP Join (~57%)
	var right_card := _make_section_card(Color(0.048, 0.080, 0.124, 0.90), Color(0.26, 0.78, 0.98, 0.55), 12, 14)
	right_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_card.size_flags_stretch_ratio = 0.57
	row.add_child(right_card)

	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 9)
	right_card.add_child(rv)

	var scan_hdr := HBoxContainer.new()
	scan_hdr.add_theme_constant_override("separation", 8)
	rv.add_child(scan_hdr)

	_scan_status_lbl = _make_label("● 正在扫描局域网房间…", 15, Color(0.46, 0.92, 1.0))
	_scan_status_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scan_hdr.add_child(_scan_status_lbl)

	_refresh_btn = _make_base_button("刷新扫描", 13)
	_refresh_btn.custom_minimum_size = Vector2(96, 40)
	_style_accent_button(_refresh_btn, Color(0.12, 0.34, 0.48), false)
	_refresh_btn.pressed.connect(func() -> void: refresh_scan_requested.emit())
	scan_hdr.add_child(_refresh_btn)

	var list_frame := _make_section_card(Color(0.028, 0.048, 0.075, 0.88), Color(0.22, 0.38, 0.50, 0.42), 10, 8)
	list_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rv.add_child(list_frame)

	_room_list_scroll = ScrollContainer.new()
	_room_list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	list_frame.add_child(_room_list_scroll)

	_room_list_box = VBoxContainer.new()
	_room_list_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_room_list_box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_room_list_box.add_theme_constant_override("separation", 8)
	_room_list_scroll.add_child(_room_list_box)

	var direct_row := HBoxContainer.new()
	direct_row.add_theme_constant_override("separation", 8)
	rv.add_child(direct_row)

	_ip_edit = _make_line_edit("输入房主 IP，如 192.168.1.105", 32, Vector2(0, 40))
	_ip_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ip_edit.text_submitted.connect(func(_t: String) -> void: _on_direct_join_pressed())
	direct_row.add_child(_ip_edit)

	_direct_join_btn = _make_base_button("直连加入", 14)
	_direct_join_btn.custom_minimum_size = Vector2(98, 40)
	_style_accent_button(_direct_join_btn, Color(0.14, 0.48, 0.72), false)
	_direct_join_btn.pressed.connect(_on_direct_join_pressed)
	direct_row.add_child(_direct_join_btn)


func _build_room_view() -> void:
	var vbox := VBoxContainer.new()
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 12)
	vbox.visible = false
	_room_view = vbox
	_root_vbox.add_child(_room_view)

	# Prominent room info & IP address banner
	var banner := _make_section_card(Color(0.052, 0.112, 0.158, 0.94), Color(0.26, 0.86, 1.0, 0.76), 12, 14)
	var b_st := banner.get_theme_stylebox("panel") as StyleBoxFlat
	if b_st != null:
		b_st.set_border_width_all(2)
	vbox.add_child(banner)

	var bv := VBoxContainer.new()
	bv.alignment = BoxContainer.ALIGNMENT_CENTER
	bv.add_theme_constant_override("separation", 5)
	banner.add_child(bv)

	_rv_room_name_lbl = _make_label("球友的球房", 20, Color(0.98, 0.99, 1.0))
	_rv_room_name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(_rv_room_name_lbl)

	_rv_addr_lbl = _make_label("房主地址：192.168.1.100 : 19848", 22, Color(0.42, 0.94, 1.0))
	_rv_addr_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	bv.add_child(_rv_addr_lbl)

	# Dual player seat cards
	var seats_row := HBoxContainer.new()
	seats_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	seats_row.add_theme_constant_override("separation", 16)
	vbox.add_child(seats_row)

	# Host seat
	var host_card := _make_section_card(Color(0.045, 0.120, 0.112, 0.92), Color(0.30, 0.94, 0.74, 0.84), 12, 14)
	var hc_st := host_card.get_theme_stylebox("panel") as StyleBoxFlat
	if hc_st != null:
		hc_st.set_border_width_all(2)
	host_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seats_row.add_child(host_card)

	var hv := VBoxContainer.new()
	hv.alignment = BoxContainer.ALIGNMENT_CENTER
	hv.add_theme_constant_override("separation", 8)
	host_card.add_child(hv)

	var host_tag := _make_label("◆ 房主", 15, Color(0.40, 0.98, 0.76))
	host_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hv.add_child(host_tag)

	_rv_host_nick_lbl = _make_label("房主", 22, Color(0.98, 0.99, 1.0))
	_rv_host_nick_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rv_host_nick_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hv.add_child(_rv_host_nick_lbl)

	var host_ready := _make_label("✓ 已就绪", 14, Color(0.38, 0.96, 0.72))
	host_ready.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hv.add_child(host_ready)

	# Guest seat
	var guest_card := _make_section_card(Color(0.055, 0.075, 0.102, 0.78), Color(0.28, 0.40, 0.50, 0.42), 12, 14)
	_rv_guest_card_style = guest_card.get_theme_stylebox("panel") as StyleBoxFlat
	guest_card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	seats_row.add_child(guest_card)

	var gv := VBoxContainer.new()
	gv.alignment = BoxContainer.ALIGNMENT_CENTER
	gv.add_theme_constant_override("separation", 8)
	guest_card.add_child(gv)

	var guest_tag := _make_label("◎ 挑战者", 15, GOLD_ACCENT)
	guest_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(guest_tag)

	_rv_guest_nick_lbl = _make_label("等待对手加入…", 22, Color(0.56, 0.66, 0.74))
	_rv_guest_nick_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rv_guest_nick_lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	gv.add_child(_rv_guest_nick_lbl)

	_rv_guest_status_lbl = _make_label("● 等待加入", 14, Color(0.54, 0.64, 0.72))
	_rv_guest_status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	gv.add_child(_rv_guest_status_lbl)

	# Match rules bar (editable by host, read-only for guest)
	var policy_card := _make_section_card(Color(0.044, 0.072, 0.108, 0.90), Color(0.30, 0.52, 0.66, 0.48), 10, 10)
	vbox.add_child(policy_card)

	var policy_holder := VBoxContainer.new()
	policy_holder.add_theme_constant_override("separation", 6)
	policy_card.add_child(policy_holder)

	_rv_rules_edit_box = VBoxContainer.new()
	_rv_rules_edit_box.add_theme_constant_override("separation", 8)
	policy_holder.add_child(_rv_rules_edit_box)

	_rv_starter_edit_row = HBoxContainer.new()
	_rv_starter_edit_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_rv_starter_edit_row.add_theme_constant_override("separation", 8)
	_rv_rules_edit_box.add_child(_rv_starter_edit_row)

	_rv_starter_edit_row.add_child(_make_label("开球：", 13, Color(0.82, 0.92, 0.98)))
	for opt in STARTER_OPTIONS:
		var p_key: String = opt[0]
		var p_lbl: String = opt[1]
		var btn := _make_base_button(p_lbl, 13)
		btn.custom_minimum_size = Vector2(98, 34)
		var cap_key := p_key
		btn.pressed.connect(func() -> void: _on_starter_selected(cap_key))
		_rv_starter_edit_row.add_child(btn)
		_rv_starter_btns[p_key] = btn

	var row_gap := Control.new()
	row_gap.custom_minimum_size = Vector2(22, 0)
	_rv_starter_edit_row.add_child(row_gap)

	_rv_starter_edit_row.add_child(_make_label("俯视：", 13, Color(0.82, 0.92, 0.98)))
	for opt in ROOM_TOPDOWN_OPTIONS:
		var td_val: bool = bool(opt[0])
		var td_lbl: String = opt[1]
		var btn := _make_base_button(td_lbl, 13)
		btn.custom_minimum_size = Vector2(88, 34)
		var cap_td := td_val
		btn.pressed.connect(func() -> void: _on_topdown_selected(cap_td))
		_rv_starter_edit_row.add_child(btn)
		_room_topdown_btns[td_val] = btn

	var assist_edit_row := HBoxContainer.new()
	assist_edit_row.alignment = BoxContainer.ALIGNMENT_CENTER
	assist_edit_row.add_theme_constant_override("separation", 8)
	_rv_rules_edit_box.add_child(assist_edit_row)

	assist_edit_row.add_child(_make_label("辅助线（进局锁定）：", 13, Color(0.82, 0.92, 0.98)))
	for opt in ASSIST_OPTIONS:
		var a_level: int = int(opt[0])
		var a_lbl: String = opt[1]
		var btn := _make_base_button(a_lbl, 13)
		btn.custom_minimum_size = Vector2(104, 34)
		var cap_level := a_level
		btn.pressed.connect(func() -> void: _on_assist_selected(cap_level))
		assist_edit_row.add_child(btn)
		_room_assist_btns[a_level] = btn

	_rv_starter_readonly_lbl = _make_label("本局规则（进局锁定）：房主先开  ·  辅助线：简洁实战  ·  俯视视角：允许", 15, GOLD_ACCENT)
	_rv_starter_readonly_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rv_starter_readonly_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_rv_starter_readonly_lbl.visible = false
	policy_holder.add_child(_rv_starter_readonly_lbl)

	# Bottom action buttons
	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	vbox.add_child(btn_row)

	_rv_start_btn = _make_base_button("等待对手加入后开局", 16)
	_rv_start_btn.custom_minimum_size = Vector2(246, 44)
	_rv_start_btn.disabled = true
	_style_accent_button(_rv_start_btn, Color(0.16, 0.22, 0.27), true)
	_rv_start_btn.pressed.connect(func() -> void: start_match_requested.emit())
	btn_row.add_child(_rv_start_btn)

	_rv_wait_lbl = _make_label("已加入房间，等待房主点击开始对局…", 15, Color(0.80, 0.92, 0.98))
	_rv_wait_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_rv_wait_lbl.visible = false
	btn_row.add_child(_rv_wait_lbl)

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
	var mw := clampf(vp_sz.x - 64.0, 360.0, 920.0)
	var mh := clampf(vp_sz.y - 48.0, 320.0, 580.0)
	_modal.custom_minimum_size = Vector2(mw, mh)
	if _root_vbox != null:
		_root_vbox.add_theme_constant_override("separation", 8 if vp_sz.y < 760.0 else 10)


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


func _normalize_aim_assist_level(level: int) -> int:
	return clampi(level, 0, 3)


func _assist_level_label(level: int) -> String:
	match _normalize_aim_assist_level(level):
		1:
			return "教学详解"
		2:
			return "基础瞄准"
		3:
			return "关闭"
		_:
			return "简洁实战"


func _assist_level_short_badge(level: int) -> String:
	match _normalize_aim_assist_level(level):
		1:
			return "教学详解"
		2:
			return "基础瞄准"
		3:
			return "关闭辅助"
		_:
			return "简洁实战"


func _topdown_readonly_label(allowed: bool) -> String:
	return "允许" if allowed else "禁用（拟真）"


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


func _make_line_edit(placeholder: String, max_len: int, min_sz: Vector2) -> LineEdit:
	var le := LineEdit.new()
	le.placeholder_text = placeholder
	le.max_length = max_len
	le.custom_minimum_size = min_sz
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
