class_name LanSession
extends Node

## Authoritative Host / Guest TCP session manager for Chinese 8-Ball LAN PVP.
## Handles room hosting, UDP beacon advertising, TCP length-prefixed framing,
## protocol handshakes, single-opponent enforcement, heartbeats, RTT tracking,
## aim/ball-in-hand sync, authoritative shot commits, and rematch votes.

enum State {
	IDLE,
	HOSTING_WAITING,
	CONNECTING,
	LOBBY_CONNECTED,
	IN_MATCH,
	DISCONNECTED,
}

enum Role {
	NONE,
	HOST,
	GUEST,
}

signal state_changed(new_state: int)
signal room_hosted(host_ip: String, port: int)
signal peer_joined(peer_name: String)
signal lobby_config_updated(config: Dictionary)
signal match_started(payload: Dictionary)
signal remote_aim_received(aim_data: Dictionary)
signal bih_committed(payload: Dictionary)
signal shot_requested(shot_input: Dictionary, turn_index: int)
signal shot_requested_with_equipment(shot_input: Dictionary, turn_index: int, cue_id: String, tip_id: String)
signal shot_committed(payload: Dictionary)
signal rematch_state_changed(local_ready: bool, peer_ready: bool)
signal rules_sync_state_changed(confirmed: bool, profile_hash: String)
signal frame_ready_state_changed(completed_frame_index: int, local_ready: bool, peer_ready: bool)
signal frame_next_received(payload: Dictionary)
signal stale_packet_rejected(msg_type: String, reason: String)
signal peer_disconnected(reason: String)
signal rtt_updated(rtt_ms: int, quality: String)
signal quick_chat_received(sender_name: String, preset_id: String, text: String, tone: String)
signal error_occurred(message: String)

const AIM_SYNC_MIN_INTERVAL_SEC := 0.066
const REJECT_LINGER_SEC := 0.15
const QUICK_CHAT_COOLDOWN_SEC := 1.8
const RTT_PING_INTERVAL_SEC := 2.5
const RTT_EMA_ALPHA := 0.35
const MAX_PENDING_RTT_PINGS := 32
const JITTER_PROBE_TRIGGER_RATIO := 0.65
const JITTER_GRACE_WINDOW_SEC := 4.5
const JITTER_PROBE_RETRY_SEC := 1.0

var state: int = State.IDLE
var role: int = Role.NONE
var local_name: String = "台球手"
var peer_name: String = ""
var local_player_title: String = ""
var remote_player_title: String = ""
var room_name: String = ""
var room_id: String = ""
var starter_policy: String = "host"
var aim_assist_mode: String = "geometric_pro"
var aim_assist_level: int = 0
var allow_top_down: bool = true
var table_model_id: String = LanProtocol.DEFAULT_TABLE_MODEL
var allow_custom_cue: bool = true
var race_to: int = LanProtocol.DEFAULT_RACE_TO
var alternate_break: bool = true
var last_shot_equipment: Dictionary = {
	"cue_id": LanProtocol.DEFAULT_CUE_MODEL,
	"tip_id": LanProtocol.DEFAULT_TIP_MODEL,
}
var physics_revision: String = LanProtocol.PHYSICS_REVISION
var rules_schema_version: int = LanProtocol.RULES_SCHEMA_VERSION
var required_capabilities: Array[String] = LanProtocol.REQUIRED_CAPABILITIES.duplicate()
var peer_capabilities: Array[String] = []
var profile_hash: String = ""
var peer_rules_confirmed: bool = false
var peer_confirmed_hash: String = ""
var match_id: String = ""
var first_breaker_side: int = 0
var frame_index: int = 1
var shot_index: int = 0
var local_frame_ready: bool = false
var peer_frame_ready: bool = false
var frame_ready_for_frame: int = 0
var stale_packets_rejected: int = 0
var host_ip: String = ""
var host_port: int = 0
var rtt_ms: int = 0
var local_rematch_ready: bool = false
var peer_rematch_ready: bool = false

var heartbeat_interval_sec: float = 1.5
var heartbeat_timeout_sec: float = 8.0
var connect_timeout_sec: float = 6.0
var rtt_ping_interval_sec: float = RTT_PING_INTERVAL_SEC
var quick_chat_cooldown_sec: float = QUICK_CHAT_COOLDOWN_SEC
var jitter_grace_window_sec: float = JITTER_GRACE_WINDOW_SEC

var _server: TCPServer = null
var _peer: StreamPeerTCP = null
var _peer_handshake_done: bool = false
var _hello_sent: bool = false
var _recv_buf: PackedByteArray = PackedByteArray()
var _pending_rejects: Array[Dictionary] = []

var _discovery: LanDiscovery = null
var _discovery_extra_targets: Array[String] = []
var _beacon_state: String = "waiting"
var _beacon_players: int = 1

var _clock_sec: float = 0.0
var _connect_elapsed: float = 0.0
var _last_rx_sec: float = 0.0
var _last_ping_sent_sec: float = 0.0
var _last_rtt_ping_sent_sec: float = 0.0
var _last_aim_sent_sec: float = -10.0
var _last_quick_chat_sent_sec: float = -100.0
var _rtt_ema_ms: float = -1.0
var _rtt_sample_count: int = 0
var _rtt_ping_seq: int = 0
var _pending_rtt_pings: Dictionary = {}
var _jitter_probe_active: bool = false
var _jitter_probe_started_sec: float = 0.0
var _last_jitter_probe_sent_sec: float = -100.0
var _jitter_probe_count: int = 0
var _jitter_recoveries: int = 0


func _init() -> void:
	_recompute_profile_hash()


func _process(delta: float) -> void:
	poll(delta)


func _exit_tree() -> void:
	leave_room(false)


# ---------------------------------------------------------------------------
# Accessors
# ---------------------------------------------------------------------------

func is_host() -> bool:
	return role == Role.HOST


func is_guest() -> bool:
	return role == Role.GUEST


func is_connected_to_peer() -> bool:
	return state == State.LOBBY_CONNECTED or state == State.IN_MATCH


func get_local_side() -> int:
	return 1 if role == Role.GUEST else 0


func set_local_player_title(title: String) -> void:
	local_player_title = LanProtocol.sanitize_player_title(title)


func get_peer_display_badge(fallback_name: String = "对手") -> String:
	var base := peer_name.strip_edges()
	if base.is_empty():
		base = fallback_name
	if remote_player_title.is_empty():
		return base
	return "%s · 「%s」" % [base, remote_player_title]


func set_discovery_extra_targets(targets: Array[String]) -> void:
	_discovery_extra_targets = targets.duplicate()


func get_rtt_ms() -> int:
	return maxi(0, rtt_ms)


func get_connection_quality() -> String:
	return LanProtocol.classify_connection_quality(get_rtt_ms())


func get_rtt_sample_count() -> int:
	return _rtt_sample_count


func get_quick_chat_cooldown_remaining() -> float:
	var elapsed := _clock_sec - _last_quick_chat_sent_sec
	return maxf(0.0, quick_chat_cooldown_sec - elapsed)


func peer_supports_capability(cap: String) -> bool:
	return peer_capabilities.has(cap)


func peer_supports_quick_chat() -> bool:
	return peer_supports_capability(LanProtocol.CAP_QUICK_CHAT_V1)


func peer_supports_rtt_ping() -> bool:
	return peer_supports_capability(LanProtocol.CAP_PING_RTT_V1)


func is_jitter_probing() -> bool:
	return _jitter_probe_active


func get_jitter_recoveries() -> int:
	return _jitter_recoveries


# ---------------------------------------------------------------------------
# Hosting & Joining
# ---------------------------------------------------------------------------

func host_room(
	p_host_name: String,
	p_room_name: String,
	p_starter_policy: String = "host",
	preferred_port: int = LanProtocol.DEFAULT_GAME_PORT,
	enable_discovery: bool = true,
	discovery_port: int = LanProtocol.DEFAULT_DISCOVERY_PORT,
	p_aim_assist_level: Variant = "geometric_pro",
	p_allow_top_down: bool = true,
	p_table_model_id: String = LanProtocol.DEFAULT_TABLE_MODEL,
	p_allow_custom_cue: bool = true,
	p_race_to: int = LanProtocol.DEFAULT_RACE_TO,
	p_alternate_break: bool = true
) -> Dictionary:
	var resolved_mode := _resolve_aim_mode_param(p_aim_assist_level)
	if resolved_mode.is_empty():
		var bad_mode_msg := "不支持的辅助瞄准模式"
		error_occurred.emit(bad_mode_msg)
		return {
			"ok": false,
			"ip": "",
			"port": 0,
			"error": bad_mode_msg,
		}
	var resolved_table := LanProtocol.validate_network_table_model(p_table_model_id)
	if resolved_table.is_empty():
		var bad_table_msg := "不支持的球台型号"
		error_occurred.emit(bad_table_msg)
		return {
			"ok": false,
			"ip": "",
			"port": 0,
			"error": bad_table_msg,
		}
	var resolved_race := LanProtocol.validate_network_race_to(p_race_to)
	if resolved_race < 0:
		var bad_race_msg := "不支持的赛制局数"
		error_occurred.emit(bad_race_msg)
		return {
			"ok": false,
			"ip": "",
			"port": 0,
			"error": bad_race_msg,
		}

	leave_room(false)

	local_name = LanProtocol.sanitize_nickname(p_host_name, "房主", 12)
	var default_room := "%s的球房" % local_name
	room_name = LanProtocol.sanitize_nickname(p_room_name, default_room, 24)
	starter_policy = _normalize_starter_policy(p_starter_policy)
	aim_assist_mode = resolved_mode
	aim_assist_level = LanProtocol.aim_mode_to_level(aim_assist_mode)
	allow_top_down = p_allow_top_down
	table_model_id = resolved_table
	allow_custom_cue = p_allow_custom_cue
	race_to = resolved_race
	alternate_break = p_alternate_break
	last_shot_equipment = {
		"cue_id": LanProtocol.DEFAULT_CUE_MODEL,
		"tip_id": LanProtocol.DEFAULT_TIP_MODEL,
	}
	physics_revision = LanProtocol.PHYSICS_REVISION
	rules_schema_version = LanProtocol.RULES_SCHEMA_VERSION
	required_capabilities = LanProtocol.REQUIRED_CAPABILITIES.duplicate()
	peer_capabilities = []
	_recompute_profile_hash()
	peer_rules_confirmed = false
	peer_confirmed_hash = ""
	_reset_match_runtime_identity(true)
	room_id = "%x_%x" % [Time.get_ticks_usec(), randi()]

	var srv := TCPServer.new()
	var bound_port := 0
	var base_port := clampi(preferred_port, 1024, 65535)
	for offset in range(LanProtocol.GAME_PORT_FALLBACK_COUNT):
		var candidate := base_port + offset
		if candidate > 65535:
			break
		if srv.listen(candidate, "0.0.0.0") == OK:
			bound_port = candidate
			break

	if bound_port == 0:
		var err_msg := "无法开启局域网监听端口，请检查网络或防火墙"
		error_occurred.emit(err_msg)
		return {
			"ok": false,
			"ip": "",
			"port": 0,
			"error": err_msg,
		}

	_server = srv
	role = Role.HOST
	host_port = bound_port
	host_ip = LanProtocol.get_primary_lan_ip()
	peer_name = ""
	remote_player_title = ""
	peer_capabilities = []
	_reset_rtt_and_social_state()
	local_rematch_ready = false
	peer_rematch_ready = false
	peer_rules_confirmed = false
	peer_confirmed_hash = ""
	frame_index = 1
	shot_index = 0
	_peer_handshake_done = false
	_hello_sent = false
	_recv_buf.clear()
	_beacon_state = "waiting"
	_beacon_players = 1

	if enable_discovery:
		_discovery = LanDiscovery.new()
		_discovery.set_process(false)
		_discovery.start_advertising(
			_build_beacon_info(),
			discovery_port,
			_discovery_extra_targets
		)

	_set_state(State.HOSTING_WAITING)
	room_hosted.emit(host_ip, host_port)
	return {
		"ok": true,
		"ip": host_ip,
		"port": host_port,
		"error": "",
	}


func join_room(ip: String, port: int, p_guest_name: String) -> bool:
	leave_room(false)

	var clean_ip := LanProtocol.normalize_ipv4(ip)
	if not LanProtocol.is_valid_ipv4(clean_ip) or port < 1 or port > 65535:
		error_occurred.emit("无效的房主 IP 地址或端口")
		return false

	local_name = LanProtocol.sanitize_nickname(p_guest_name, "台球手", 12)
	var tcp := StreamPeerTCP.new()
	var err := tcp.connect_to_host(clean_ip, port)
	if err != OK:
		error_occurred.emit("无法连接到房主 %s:%d" % [clean_ip, port])
		return false

	_peer = tcp
	role = Role.GUEST
	host_ip = clean_ip
	host_port = port
	peer_name = ""
	remote_player_title = ""
	room_name = ""
	room_id = ""
	peer_capabilities = []
	_reset_rtt_and_social_state()
	local_rematch_ready = false
	peer_rematch_ready = false
	peer_rules_confirmed = false
	peer_confirmed_hash = ""
	_reset_match_runtime_identity(true)
	_peer_handshake_done = false
	_hello_sent = false
	_recv_buf.clear()
	_connect_elapsed = 0.0
	_last_rx_sec = _clock_sec
	_last_ping_sent_sec = _clock_sec
	_last_rtt_ping_sent_sec = _clock_sec

	_set_state(State.CONNECTING)
	return true


func leave_room(send_bye: bool = true) -> void:
	if send_bye and _peer != null:
		_peer.poll()
		if _peer.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			_send_frame_on(_peer, "leave", {"reason": "对方已离开房间"})
			_peer.poll()

	_close_peer()
	_close_server()
	_close_pending_rejects()
	_stop_discovery()

	role = Role.NONE
	peer_name = ""
	remote_player_title = ""
	room_name = ""
	room_id = ""
	aim_assist_mode = "geometric_pro"
	aim_assist_level = 0
	allow_top_down = true
	table_model_id = LanProtocol.DEFAULT_TABLE_MODEL
	allow_custom_cue = true
	race_to = LanProtocol.DEFAULT_RACE_TO
	alternate_break = true
	last_shot_equipment = {
		"cue_id": LanProtocol.DEFAULT_CUE_MODEL,
		"tip_id": LanProtocol.DEFAULT_TIP_MODEL,
	}
	physics_revision = LanProtocol.PHYSICS_REVISION
	rules_schema_version = LanProtocol.RULES_SCHEMA_VERSION
	required_capabilities = LanProtocol.REQUIRED_CAPABILITIES.duplicate()
	peer_capabilities = []
	_recompute_profile_hash()
	peer_rules_confirmed = false
	peer_confirmed_hash = ""
	_reset_match_runtime_identity(true)
	host_ip = ""
	host_port = 0
	_reset_rtt_and_social_state()
	local_rematch_ready = false
	peer_rematch_ready = false
	_peer_handshake_done = false
	_hello_sent = false
	_connect_elapsed = 0.0
	_last_aim_sent_sec = -10.0

	_set_state(State.IDLE)


# ---------------------------------------------------------------------------
# Lobby & Match Messaging
# ---------------------------------------------------------------------------

func set_lobby_rules(
	p_starter_policy: String,
	p_aim_assist: Variant,
	p_allow_top_down: bool,
	p_table_model_id: String = LanProtocol.DEFAULT_TABLE_MODEL,
	p_allow_custom_cue: bool = true,
	p_race_to: int = -1,
	p_alternate_break: Variant = null
) -> bool:
	if not is_host():
		return false
	var resolved_mode := _resolve_aim_mode_param(p_aim_assist)
	if resolved_mode.is_empty():
		error_occurred.emit("不支持的辅助瞄准模式")
		return false
	var resolved_table := LanProtocol.validate_network_table_model(p_table_model_id)
	if resolved_table.is_empty():
		error_occurred.emit("不支持的球台型号")
		return false
	var resolved_race := race_to
	if p_race_to != -1:
		resolved_race = LanProtocol.validate_network_race_to(p_race_to)
		if resolved_race < 0:
			error_occurred.emit("不支持的赛制局数")
			return false
	var resolved_alt_break := alternate_break
	if p_alternate_break != null:
		if typeof(p_alternate_break) != TYPE_BOOL:
			error_occurred.emit("轮流开球规则必须为布尔值")
			return false
		resolved_alt_break = bool(p_alternate_break)
	starter_policy = _normalize_starter_policy(p_starter_policy)
	aim_assist_mode = resolved_mode
	aim_assist_level = LanProtocol.aim_mode_to_level(aim_assist_mode)
	allow_top_down = p_allow_top_down
	table_model_id = resolved_table
	allow_custom_cue = p_allow_custom_cue
	race_to = resolved_race
	alternate_break = resolved_alt_break
	_recompute_profile_hash()
	peer_rules_confirmed = false
	peer_confirmed_hash = ""
	rules_sync_state_changed.emit(false, profile_hash)
	if _discovery != null and _discovery.is_advertising():
		_discovery.update_room_info(_build_beacon_info())
	var cfg := _build_lobby_config_payload()
	if is_connected_to_peer():
		_send_frame("lobby_config", cfg)
	lobby_config_updated.emit(cfg)
	return true


func set_lobby_starter_policy(policy: String) -> void:
	set_lobby_rules(policy, aim_assist_mode, allow_top_down, table_model_id, allow_custom_cue, race_to, alternate_break)


func send_match_start(
	starter_side: int,
	initial_state: Dictionary,
	match_seq: int = 1,
	p_match_id: String = ""
) -> bool:
	if not is_host() or not is_connected_to_peer():
		return false
	if not peer_rules_confirmed or peer_confirmed_hash != profile_hash:
		error_occurred.emit("对手尚未确认当前房间规则，无法开局")
		return false
	var clean_mid := p_match_id.strip_edges()
	var resolved_mid := clean_mid if not clean_mid.is_empty() else ("lan_%s_%d_%x" % [room_id, match_seq, Time.get_ticks_usec()])
	var clean_starter := 1 if starter_side == 1 else 0
	var rules := _build_canonical_rules()
	var payload := {
		"match_id": resolved_mid,
		"first_breaker_side": clean_starter,
		"starter_side": clean_starter,
		"initial_state": initial_state.duplicate(true),
		"match_seq": match_seq,
		"frame_index": 1,
		"shot_index": 0,
		"host_name": local_name,
		"guest_name": peer_name,
		"race_to": race_to,
		"alternate_break": alternate_break,
		"rules": rules,
		"profile_hash": profile_hash,
		"physics_revision": physics_revision,
		"rules_schema_version": rules_schema_version,
		"required_capabilities": rules["required_capabilities"],
		"aim_assist_mode": aim_assist_mode,
		"aim_assist_level": aim_assist_level,
		"allow_top_down": allow_top_down,
		"table_model_id": table_model_id,
		"allow_custom_cue": allow_custom_cue,
	}
	if not _send_frame("match_start", payload):
		return false
	local_rematch_ready = false
	peer_rematch_ready = false
	match_id = resolved_mid
	first_breaker_side = clean_starter
	frame_index = 1
	shot_index = 0
	local_frame_ready = false
	peer_frame_ready = false
	frame_ready_for_frame = 0
	stale_packets_rejected = 0
	_update_beacon("playing", 2)
	_set_state(State.IN_MATCH)
	return true


func send_aim_sync(aim_data: Dictionary, force: bool = false) -> void:
	if state != State.IN_MATCH or not is_connected_to_peer():
		return
	if not force and (_clock_sec - _last_aim_sent_sec) < AIM_SYNC_MIN_INTERVAL_SEC:
		return
	_last_aim_sent_sec = _clock_sec
	var payload := aim_data.duplicate(true)
	payload["match_id"] = match_id
	payload["frame_index"] = frame_index
	payload["shot_index"] = shot_index
	_send_frame("aim_sync", payload)


func send_bih_commit(pos: Vector3, updated_state: Dictionary = {}) -> bool:
	if state != State.IN_MATCH or not is_connected_to_peer():
		return false
	var payload := {
		"match_id": match_id,
		"frame_index": frame_index,
		"shot_index": shot_index,
		"pos": [pos.x, pos.y, pos.z],
		"state": updated_state,
	}
	return _send_frame("bih_commit", payload)


func send_shot_request(
	shot_input: Dictionary,
	turn_index: int,
	p_cue_id: String = LanProtocol.DEFAULT_CUE_MODEL,
	p_tip_id: String = LanProtocol.DEFAULT_TIP_MODEL
) -> bool:
	if not is_guest() or state != State.IN_MATCH:
		return false
	var req_cue := LanProtocol.DEFAULT_CUE_MODEL
	var req_tip := LanProtocol.DEFAULT_TIP_MODEL
	if allow_custom_cue:
		req_cue = LanProtocol.validate_network_cue_model(p_cue_id)
		req_tip = LanProtocol.validate_network_tip_model(p_tip_id)
		if req_cue.is_empty() or req_tip.is_empty():
			error_occurred.emit("出杆请求包含非法球杆或皮头型号")
			return false
	return _send_frame("shot_request", {
		"match_id": match_id,
		"shot_input": shot_input,
		"turn_index": turn_index,
		"cue_id": req_cue,
		"tip_id": req_tip,
		"frame_index": frame_index,
		"shot_index": shot_index,
		"physics_revision": physics_revision,
		"profile_hash": profile_hash,
	})


func send_shot_commit(
	shot_input: Dictionary,
	authoritative_final_state: Dictionary,
	turn_result: Dictionary,
	match_state: Dictionary,
	shot_seq: int,
	p_cue_id: String = LanProtocol.DEFAULT_CUE_MODEL,
	p_tip_id: String = LanProtocol.DEFAULT_TIP_MODEL
) -> bool:
	if not is_host() or state != State.IN_MATCH:
		return false
	var auth_cue := LanProtocol.DEFAULT_CUE_MODEL
	var auth_tip := LanProtocol.DEFAULT_TIP_MODEL
	if allow_custom_cue:
		auth_cue = LanProtocol.validate_network_cue_model(p_cue_id)
		auth_tip = LanProtocol.validate_network_tip_model(p_tip_id)
		if auth_cue.is_empty() or auth_tip.is_empty():
			error_occurred.emit("权威回执包含非法球杆或皮头型号")
			return false
	var next_shot_index := shot_index + 1
	var wire_turn_result := _serialize_turn_result(turn_result)
	var ok := _send_frame("shot_commit", {
		"match_id": match_id,
		"shot_input": shot_input,
		"final_state": authoritative_final_state,
		"turn_result": wire_turn_result,
		"match_state": match_state,
		"shot_seq": shot_seq,
		"cue_id": auth_cue,
		"tip_id": auth_tip,
		"table_model_id": table_model_id,
		"allow_custom_cue": allow_custom_cue,
		"frame_index": frame_index,
		"shot_index": next_shot_index,
		"physics_revision": physics_revision,
		"profile_hash": profile_hash,
	})
	if not ok:
		return false
	last_shot_equipment = {
		"cue_id": auth_cue,
		"tip_id": auth_tip,
	}
	shot_index = next_shot_index
	return true


func send_frame_ready(completed_frame_index: int = -1) -> bool:
	if state != State.IN_MATCH or not is_connected_to_peer():
		return false
	var target_f := completed_frame_index if completed_frame_index > 0 else frame_index
	if target_f != frame_index:
		return false
	if local_frame_ready and frame_ready_for_frame == target_f:
		return true
	var prev_for_frame := frame_ready_for_frame
	frame_ready_for_frame = target_f
	local_frame_ready = true
	var ok := _send_frame("frame_ready", {
		"match_id": match_id,
		"frame_index": target_f,
		"profile_hash": profile_hash,
		"physics_revision": physics_revision,
	})
	if not ok:
		local_frame_ready = false
		frame_ready_for_frame = prev_for_frame
		return false
	frame_ready_state_changed.emit(target_f, local_frame_ready, peer_frame_ready)
	return true


func are_both_frame_ready() -> bool:
	return local_frame_ready and peer_frame_ready and frame_ready_for_frame == frame_index


func send_frame_next(
	next_frame_index: int,
	next_breaker_side: int,
	initial_state: Dictionary,
	host_frames: int,
	guest_frames: int
) -> bool:
	if not is_host() or state != State.IN_MATCH or not is_connected_to_peer():
		return false
	if not are_both_frame_ready():
		return false
	if next_frame_index != frame_index + 1:
		return false
	var clean_breaker := 1 if next_breaker_side == 1 else 0
	var payload := {
		"match_id": match_id,
		"frame_index": next_frame_index,
		"shot_index": 0,
		"breaker_side": clean_breaker,
		"initial_state": initial_state.duplicate(true),
		"host_frames": maxi(0, host_frames),
		"guest_frames": maxi(0, guest_frames),
		"race_to": race_to,
		"alternate_break": alternate_break,
		"rules": _build_canonical_rules(),
		"profile_hash": profile_hash,
		"physics_revision": physics_revision,
	}
	if not _send_frame("frame_next", payload):
		return false
	frame_index = next_frame_index
	shot_index = 0
	local_frame_ready = false
	peer_frame_ready = false
	frame_ready_for_frame = 0
	return true


func send_rematch_vote(ready: bool) -> bool:
	if not is_connected_to_peer():
		return false
	local_rematch_ready = ready
	var ok := _send_frame("rematch_vote", {"ready": ready})
	rematch_state_changed.emit(local_rematch_ready, peer_rematch_ready)
	return ok


func reset_rematch_votes() -> void:
	if local_rematch_ready or peer_rematch_ready:
		local_rematch_ready = false
		peer_rematch_ready = false
		rematch_state_changed.emit(false, false)


func send_quick_chat(preset_id: String) -> bool:
	if not is_connected_to_peer():
		return false
	if not LanProtocol.is_valid_quick_chat_id(preset_id):
		return false
	if (_clock_sec - _last_quick_chat_sent_sec) < quick_chat_cooldown_sec:
		return false
	var payload := LanProtocol.make_quick_chat_payload(preset_id)
	if payload.is_empty():
		return false
	if not _send_frame("quick_chat", payload):
		return false
	_last_quick_chat_sent_sec = _clock_sec
	return true


func send_rtt_ping() -> int:
	if not is_connected_to_peer() or _peer == null:
		return 0
	_rtt_ping_seq += 1
	var seq := _rtt_ping_seq
	var now_ms := Time.get_ticks_msec()
	var payload := LanProtocol.make_rtt_ping_payload(seq, now_ms)
	if payload.is_empty():
		return 0
	if not _send_frame("rtt_ping", payload):
		return 0
	_pending_rtt_pings[seq] = now_ms
	_prune_pending_rtt_pings()
	_last_rtt_ping_sent_sec = _clock_sec
	return seq


# ---------------------------------------------------------------------------
# Polling Loop (works in SceneTree & headless tests)
# ---------------------------------------------------------------------------

func poll(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	_clock_sec += dt

	_poll_pending_rejects(dt)

	if _discovery != null:
		_discovery.poll(dt)

	if state == State.IDLE or state == State.DISCONNECTED:
		return

	if is_host():
		_poll_host(dt)
	elif is_guest():
		_poll_guest(dt)


func _poll_host(dt: float) -> void:
	if _server != null:
		while _server.is_connection_available():
			var incoming := _server.take_connection()
			if incoming == null:
				continue
			incoming.set_no_delay(true)
			if _peer != null or state != State.HOSTING_WAITING:
				_reject_incoming(incoming, "房间已满")
			else:
				_peer = incoming
				_peer_handshake_done = false
				_recv_buf.clear()
				_connect_elapsed = 0.0
				_last_rx_sec = _clock_sec
				_last_ping_sent_sec = _clock_sec
				_last_rtt_ping_sent_sec = _clock_sec

	if _peer == null:
		return

	_peer.poll()
	var tcp_status := _peer.get_status()
	if tcp_status == StreamPeerTCP.STATUS_ERROR or tcp_status == StreamPeerTCP.STATUS_NONE:
		if _peer_handshake_done:
			_handle_unexpected_disconnect("对手已断开连接")
		else:
			_close_peer()
		return

	if tcp_status == StreamPeerTCP.STATUS_CONNECTED:
		_pump_incoming_data()
		if _peer == null:
			return
		if not _peer_handshake_done:
			_connect_elapsed += dt
			if _connect_elapsed >= connect_timeout_sec:
				_close_peer()
			return
		_poll_heartbeat()


func _poll_guest(dt: float) -> void:
	if _peer == null:
		return

	_peer.poll()
	var tcp_status := _peer.get_status()

	if state == State.CONNECTING:
		if tcp_status == StreamPeerTCP.STATUS_ERROR or tcp_status == StreamPeerTCP.STATUS_NONE:
			_close_peer()
			_set_state(State.DISCONNECTED)
			var msg := "连接房主失败，请确认双方在同一局域网且房间已开启"
			error_occurred.emit(msg)
			peer_disconnected.emit("连接失败")
			return

		if tcp_status == StreamPeerTCP.STATUS_CONNECTED:
			if not _hello_sent:
				_peer.set_no_delay(true)
				_hello_sent = true
				_last_rx_sec = _clock_sec
				_send_frame("hello", LanProtocol.make_hello(local_name, local_player_title))
			_pump_incoming_data()
			if _peer == null or state != State.CONNECTING:
				return

		_connect_elapsed += dt
		if _connect_elapsed >= connect_timeout_sec:
			_close_peer()
			_set_state(State.DISCONNECTED)
			error_occurred.emit("连接房主超时，请检查局域网连接")
			peer_disconnected.emit("连接超时")
		return

	if tcp_status != StreamPeerTCP.STATUS_CONNECTED:
		_handle_unexpected_disconnect("与房主的连接已断开")
		return

	_pump_incoming_data()
	if _peer == null:
		return
	_poll_heartbeat()


func _poll_heartbeat() -> void:
	if not is_connected_to_peer() or _peer == null:
		return

	var silence := _clock_sec - _last_rx_sec
	if silence >= heartbeat_timeout_sec:
		if not _jitter_probe_active:
			_jitter_probe_active = true
			_jitter_probe_started_sec = _clock_sec
			_last_jitter_probe_sent_sec = _clock_sec
			_jitter_probe_count = 1
			_send_jitter_probe()
			return
		var grace_elapsed := _clock_sec - _jitter_probe_started_sec
		if grace_elapsed >= jitter_grace_window_sec:
			var reason := "对手连接超时" if is_host() else "房主连接超时"
			_handle_unexpected_disconnect(reason)
			return
		if (_clock_sec - _last_jitter_probe_sent_sec) >= JITTER_PROBE_RETRY_SEC:
			_last_jitter_probe_sent_sec = _clock_sec
			_jitter_probe_count += 1
			_send_jitter_probe()
		return

	# Proactive early probe if link has been unusually quiet (helps Wi-Fi power-save wake).
	if silence >= heartbeat_timeout_sec * JITTER_PROBE_TRIGGER_RATIO:
		if (_clock_sec - _last_jitter_probe_sent_sec) >= JITTER_PROBE_RETRY_SEC:
			_last_jitter_probe_sent_sec = _clock_sec
			_send_jitter_probe()

	if (_clock_sec - _last_ping_sent_sec) >= heartbeat_interval_sec:
		_last_ping_sent_sec = _clock_sec
		_send_frame("ping", {"ts": Time.get_ticks_msec()})

	if peer_supports_rtt_ping() and (_clock_sec - _last_rtt_ping_sent_sec) >= rtt_ping_interval_sec:
		send_rtt_ping()


func _pump_incoming_data() -> void:
	if _peer == null:
		return
	var avail := _peer.get_available_bytes()
	if avail <= 0:
		return

	var res := _peer.get_data(avail)
	if int(res[0]) != OK:
		_handle_unexpected_disconnect("网络读取异常")
		return

	var chunk: PackedByteArray = res[1]
	if chunk.is_empty():
		return

	_last_rx_sec = _clock_sec
	if _jitter_probe_active:
		_jitter_probe_active = false
		_jitter_probe_count = 0
		_jitter_recoveries += 1
	_recv_buf.append_array(chunk)

	if _recv_buf.size() > LanProtocol.MAX_FRAME_BYTES + 64:
		var pre_check := LanProtocol.extract_frames(_recv_buf)
		if not str(pre_check["error"]).is_empty():
			_abort_corrupt_peer("网络数据包异常，已断开连接")
			return
		_recv_buf = pre_check["remaining"]
		_dispatch_frames(pre_check["frames"])
		return

	var extracted := LanProtocol.extract_frames(_recv_buf)
	_recv_buf = extracted["remaining"]
	if not str(extracted["error"]).is_empty():
		_abort_corrupt_peer("网络数据包异常，已断开连接")
		return

	_dispatch_frames(extracted["frames"])


func _dispatch_frames(frames: Array) -> void:
	for frame_var in frames:
		if _peer == null:
			break
		if not (frame_var is Dictionary):
			continue
		var frame := frame_var as Dictionary
		var msg_type := str(frame.get("t", ""))
		var payload_var: Variant = frame.get("p", {})
		var payload: Dictionary = payload_var if payload_var is Dictionary else {}
		_handle_frame(msg_type, payload)


func _handle_frame(msg_type: String, p: Dictionary) -> void:
	match msg_type:
		"hello":
			if not is_host() or _peer_handshake_done:
				return
			var proto := int(p.get("proto", p.get("protocol_version", -1)))
			if proto != LanProtocol.PROTOCOL_VERSION:
				var rejected := _peer
				_peer = null
				_recv_buf.clear()
				_reject_incoming(rejected, "版本不兼容，请升级至最新联机协议")
				return
			if p.has("protocol_version") and int(p.get("protocol_version", -1)) != LanProtocol.PROTOCOL_VERSION:
				var rejected_pv := _peer
				_peer = null
				_recv_buf.clear()
				_reject_incoming(rejected_pv, "版本不兼容，请升级至最新联机协议")
				return
			var guest_phys := str(p.get("physics_revision", ""))
			if guest_phys != LanProtocol.PHYSICS_REVISION:
				var rejected_phys := _peer
				_peer = null
				_recv_buf.clear()
				_reject_incoming(rejected_phys, "物理版本不兼容，请升级至最新版本")
				return
			if int(p.get("rules_schema_version", -1)) != LanProtocol.RULES_SCHEMA_VERSION:
				var rejected_schema := _peer
				_peer = null
				_recv_buf.clear()
				_reject_incoming(rejected_schema, "规则协议版本不兼容，请升级至最新版本")
				return
			var guest_caps_var: Variant = p.get("supported_capabilities", null)
			if not (guest_caps_var is Array):
				var rejected_cap_type := _peer
				_peer = null
				_recv_buf.clear()
				_reject_incoming(rejected_cap_type, "对方客户端缺少能力声明，请升级至最新版本")
				return
			var guest_caps := LanProtocol.normalize_capabilities(guest_caps_var as Array)
			for req_cap in required_capabilities:
				if not guest_caps.has(req_cap):
					var rejected_cap := _peer
					_peer = null
					_recv_buf.clear()
					_reject_incoming(rejected_cap, "对方客户端不支持规则能力：%s" % req_cap)
					return

			_peer_handshake_done = true
			peer_name = LanProtocol.sanitize_nickname(str(p.get("name", "")), "对手", 12)
			remote_player_title = LanProtocol.sanitize_player_title(p.get("player_title", ""))
			peer_capabilities = guest_caps
			local_rematch_ready = false
			peer_rematch_ready = false
			peer_rules_confirmed = false
			peer_confirmed_hash = ""
			_reset_rtt_and_social_state()
			_recompute_profile_hash()
			_last_rx_sec = _clock_sec
			_last_ping_sent_sec = _clock_sec
			_last_rtt_ping_sent_sec = _clock_sec
			var host_rules := _build_canonical_rules()
			_send_frame("hello_ack", {
				"proto": LanProtocol.PROTOCOL_VERSION,
				"protocol_version": LanProtocol.PROTOCOL_VERSION,
				"room_id": room_id,
				"room_name": room_name,
				"host_name": local_name,
				"player_title": local_player_title,
				"starter_policy": starter_policy,
				"rules": host_rules,
				"profile_hash": profile_hash,
				"physics_revision": physics_revision,
				"rules_schema_version": rules_schema_version,
				"required_capabilities": host_rules["required_capabilities"],
				"supported_capabilities": LanProtocol.normalize_capabilities(LanProtocol.SUPPORTED_CAPABILITIES),
				"aim_assist_mode": aim_assist_mode,
				"aim_assist_level": aim_assist_level,
				"allow_top_down": allow_top_down,
				"table_model_id": table_model_id,
				"allow_custom_cue": allow_custom_cue,
				"race_to": race_to,
				"alternate_break": alternate_break,
			})
			_update_beacon("ready", 2)
			_set_state(State.LOBBY_CONNECTED)
			peer_joined.emit(peer_name)
			rules_sync_state_changed.emit(false, profile_hash)

		"hello_ack", "welcome":
			if not is_guest() or state != State.CONNECTING:
				return
			var proto := int(p.get("proto", p.get("protocol_version", -1)))
			if proto != LanProtocol.PROTOCOL_VERSION:
				_close_peer()
				_set_state(State.DISCONNECTED)
				error_occurred.emit("版本不兼容，请升级至最新联机协议")
				peer_disconnected.emit("版本不匹配")
				return
			var rules_check := _validate_incoming_rules_payload(p)
			if not bool(rules_check["ok"]):
				var err_msg := "房间规则校验失败，已拒绝开局：%s" % str(rules_check["error"])
				_close_peer()
				_set_state(State.DISCONNECTED)
				error_occurred.emit(err_msg)
				peer_disconnected.emit("规则不兼容")
				return
			_apply_validated_rules(rules_check["rules"], str(rules_check["profile_hash"]))
			var host_caps_var: Variant = p.get("supported_capabilities", null)
			if host_caps_var is Array:
				peer_capabilities = LanProtocol.normalize_capabilities(host_caps_var as Array)
			else:
				peer_capabilities = required_capabilities.duplicate()
			_peer_handshake_done = true
			room_id = str(p.get("room_id", ""))
			room_name = LanProtocol.sanitize_nickname(str(p.get("room_name", "")), "中式八球房", 24)
			peer_name = LanProtocol.sanitize_nickname(str(p.get("host_name", "")), "房主", 12)
			remote_player_title = LanProtocol.sanitize_player_title(p.get("player_title", ""))
			starter_policy = _normalize_starter_policy(str(p.get("starter_policy", "host")))
			local_rematch_ready = false
			peer_rematch_ready = false
			peer_rules_confirmed = true
			peer_confirmed_hash = profile_hash
			_reset_rtt_and_social_state()
			_last_rx_sec = _clock_sec
			_last_ping_sent_sec = _clock_sec
			_last_rtt_ping_sent_sec = _clock_sec
			_send_frame("rules_ack", {
				"profile_hash": profile_hash,
				"physics_revision": physics_revision,
			})
			_set_state(State.LOBBY_CONNECTED)
			peer_joined.emit(peer_name)
			rules_sync_state_changed.emit(true, profile_hash)
			lobby_config_updated.emit(_build_lobby_config_payload())

		"rules_ack":
			if not is_host() or not _peer_handshake_done:
				return
			var ack_phys := str(p.get("physics_revision", ""))
			var ack_hash := str(p.get("profile_hash", ""))
			if ack_phys == physics_revision and ack_hash == profile_hash:
				peer_rules_confirmed = true
				peer_confirmed_hash = ack_hash
				rules_sync_state_changed.emit(true, profile_hash)

		"reject":
			var reason := str(p.get("reason", "房主拒绝了连接"))
			_close_peer()
			_set_state(State.DISCONNECTED)
			error_occurred.emit(reason)
			peer_disconnected.emit(reason)

		"lobby_config":
			if not is_guest() or not is_connected_to_peer():
				return
			var cfg_check := _validate_incoming_rules_payload(p)
			if not bool(cfg_check["ok"]):
				var cfg_err := "房间规则校验失败，已断开连接：%s" % str(cfg_check["error"])
				_close_peer()
				_set_state(State.DISCONNECTED)
				error_occurred.emit(cfg_err)
				peer_disconnected.emit("规则不兼容")
				return
			_apply_validated_rules(cfg_check["rules"], str(cfg_check["profile_hash"]))
			if p.has("starter_policy"):
				starter_policy = _normalize_starter_policy(str(p["starter_policy"]))
			if p.has("room_name"):
				room_name = LanProtocol.sanitize_nickname(str(p["room_name"]), room_name, 24)
			peer_rules_confirmed = true
			peer_confirmed_hash = profile_hash
			_send_frame("rules_ack", {
				"profile_hash": profile_hash,
				"physics_revision": physics_revision,
			})
			rules_sync_state_changed.emit(true, profile_hash)
			lobby_config_updated.emit(_build_lobby_config_payload())

		"match_start":
			if not is_guest() or not is_connected_to_peer():
				return
			var ms_check := _validate_incoming_rules_payload(p)
			if not bool(ms_check["ok"]):
				var ms_err := "开局规则校验失败，已拒绝开局：%s" % str(ms_check["error"])
				_close_peer()
				_set_state(State.DISCONNECTED)
				error_occurred.emit(ms_err)
				peer_disconnected.emit("规则校验失败")
				return
			var ms_hash := str(ms_check["profile_hash"])
			if not profile_hash.is_empty() and ms_hash != profile_hash:
				_close_peer()
				_set_state(State.DISCONNECTED)
				error_occurred.emit("开局规则哈希与已确认规则不一致，已拒绝开局")
				peer_disconnected.emit("规则哈希不一致")
				return
			_apply_validated_rules(ms_check["rules"], ms_hash)
			var incoming_mid := str(p.get("match_id", "")).strip_edges()
			if incoming_mid.is_empty():
				_close_peer()
				_set_state(State.DISCONNECTED)
				error_occurred.emit("开局消息缺少对局标识，已拒绝开局")
				peer_disconnected.emit("开局参数异常")
				return
			match_id = incoming_mid
			first_breaker_side = 1 if int(p.get("first_breaker_side", p.get("starter_side", 0))) == 1 else 0
			frame_index = 1
			shot_index = 0
			local_frame_ready = false
			peer_frame_ready = false
			frame_ready_for_frame = 0
			stale_packets_rejected = 0
			local_rematch_ready = false
			peer_rematch_ready = false
			_set_state(State.IN_MATCH)
			match_started.emit(p.duplicate(true))

		"aim_sync":
			if state == State.IN_MATCH:
				if match_id.is_empty() or not p.has("match_id") or str(p.get("match_id", "")) != match_id:
					_reject_stale_packet("aim_sync", "match_id mismatch")
					return
				if not p.has("frame_index") or int(p.get("frame_index", -1)) != frame_index:
					_reject_stale_packet("aim_sync", "frame_index mismatch")
					return
				remote_aim_received.emit(p.duplicate(true))

		"bih_commit":
			if state == State.IN_MATCH:
				if match_id.is_empty() or not p.has("match_id") or str(p.get("match_id", "")) != match_id:
					_reject_stale_packet("bih_commit", "match_id mismatch")
					return
				if not p.has("frame_index") or int(p.get("frame_index", -1)) != frame_index:
					_reject_stale_packet("bih_commit", "frame_index mismatch")
					return
				var payload := p.duplicate(true)
				var pos_var: Variant = payload.get("pos", null)
				if pos_var is Array and (pos_var as Array).size() >= 3:
					var arr := pos_var as Array
					payload["pos_vec"] = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
				bih_committed.emit(payload)

		"shot_request":
			if is_host() and state == State.IN_MATCH:
				if match_id.is_empty() or not p.has("match_id") or str(p.get("match_id", "")) != match_id:
					_reject_stale_packet("shot_request", "match_id mismatch")
					return
				if not p.has("frame_index") or int(p.get("frame_index", -1)) != frame_index:
					_reject_stale_packet("shot_request", "frame_index mismatch")
					return
				if not p.has("shot_index") or int(p.get("shot_index", -1)) != shot_index:
					_reject_stale_packet("shot_request", "shot_index mismatch")
					return
				if str(p.get("physics_revision", "")) != physics_revision or str(p.get("profile_hash", "")) != profile_hash:
					error_occurred.emit("出杆请求的物理版本或规则哈希不匹配，已拒绝执行")
					return
				var si_var: Variant = p.get("shot_input", null)
				if not (si_var is Dictionary):
					return
				var auth_cue := LanProtocol.DEFAULT_CUE_MODEL
				var auth_tip := LanProtocol.DEFAULT_TIP_MODEL
				if allow_custom_cue:
					auth_cue = LanProtocol.validate_network_cue_model(p.get("cue_id", LanProtocol.DEFAULT_CUE_MODEL))
					auth_tip = LanProtocol.validate_network_tip_model(p.get("tip_id", LanProtocol.DEFAULT_TIP_MODEL))
					if auth_cue.is_empty() or auth_tip.is_empty():
						error_occurred.emit("出杆请求包含非法球杆或皮头型号，已拒绝执行")
						return
				else:
					if p.has("cue_id") and LanProtocol.validate_network_cue_model(p["cue_id"]).is_empty():
						error_occurred.emit("出杆请求包含非法球杆型号，已拒绝执行")
						return
					if p.has("tip_id") and LanProtocol.validate_network_tip_model(p["tip_id"]).is_empty():
						error_occurred.emit("出杆请求包含非法皮头型号，已拒绝执行")
						return
					auth_cue = LanProtocol.DEFAULT_CUE_MODEL
					auth_tip = LanProtocol.DEFAULT_TIP_MODEL
				last_shot_equipment = {
					"cue_id": auth_cue,
					"tip_id": auth_tip,
				}
				var si_copy := (si_var as Dictionary).duplicate(true)
				var turn_idx := int(p.get("turn_index", 1))
				shot_requested.emit(si_copy, turn_idx)
				shot_requested_with_equipment.emit(si_copy.duplicate(true), turn_idx, auth_cue, auth_tip)

		"shot_commit":
			if is_guest() and state == State.IN_MATCH:
				if match_id.is_empty() or not p.has("match_id") or str(p.get("match_id", "")) != match_id:
					_reject_stale_packet("shot_commit", "match_id mismatch")
					return
				if not p.has("frame_index") or int(p.get("frame_index", -1)) != frame_index:
					_reject_stale_packet("shot_commit", "frame_index mismatch")
					return
				var incoming_shot_idx := int(p.get("shot_index", 0))
				if not p.has("shot_index") or incoming_shot_idx <= shot_index:
					_reject_stale_packet("shot_commit", "stale or duplicate shot_index")
					return
				if str(p.get("physics_revision", "")) != physics_revision or str(p.get("profile_hash", "")) != profile_hash:
					error_occurred.emit("权威回执的物理版本或规则哈希不匹配，已拒绝同步")
					_handle_unexpected_disconnect("规则或物理版本不一致")
					return
				var commit_cue := LanProtocol.validate_network_cue_model(p.get("cue_id", LanProtocol.DEFAULT_CUE_MODEL))
				var commit_tip := LanProtocol.validate_network_tip_model(p.get("tip_id", LanProtocol.DEFAULT_TIP_MODEL))
				if commit_cue.is_empty() or commit_tip.is_empty():
					error_occurred.emit("权威回执包含非法球杆或皮头型号，已拒绝同步")
					_handle_unexpected_disconnect("器材参数异常")
					return
				if not allow_custom_cue:
					commit_cue = LanProtocol.DEFAULT_CUE_MODEL
					commit_tip = LanProtocol.DEFAULT_TIP_MODEL
				last_shot_equipment = {
					"cue_id": commit_cue,
					"tip_id": commit_tip,
				}
				shot_index = incoming_shot_idx
				var payload := p.duplicate(true)
				payload["cue_id"] = commit_cue
				payload["tip_id"] = commit_tip
				var tr_var: Variant = payload.get("turn_result", {})
				if tr_var is Dictionary:
					var fs_var: Variant = payload.get("final_state", {})
					var fs: Dictionary = fs_var if fs_var is Dictionary else {}
					payload["turn_result"] = _deserialize_turn_result(tr_var as Dictionary, fs)
				shot_committed.emit(payload)

		"frame_ready":
			if state != State.IN_MATCH or not is_connected_to_peer():
				_reject_stale_packet("frame_ready", "not in match")
				return
			if match_id.is_empty() or not p.has("match_id") or str(p.get("match_id", "")) != match_id:
				_reject_stale_packet("frame_ready", "match_id mismatch")
				return
			if not p.has("frame_index") or int(p.get("frame_index", -1)) != frame_index:
				_reject_stale_packet("frame_ready", "frame_index mismatch")
				return
			if str(p.get("profile_hash", "")) != profile_hash or str(p.get("physics_revision", "")) != physics_revision:
				_reject_stale_packet("frame_ready", "profile or physics mismatch")
				return
			if peer_frame_ready and frame_ready_for_frame == frame_index:
				return
			frame_ready_for_frame = frame_index
			peer_frame_ready = true
			frame_ready_state_changed.emit(frame_index, local_frame_ready, peer_frame_ready)

		"frame_next":
			if not is_guest() or state != State.IN_MATCH:
				_reject_stale_packet("frame_next", "invalid role or state")
				return
			if match_id.is_empty() or not p.has("match_id") or str(p.get("match_id", "")) != match_id:
				_reject_stale_packet("frame_next", "match_id mismatch")
				return
			if not p.has("frame_index") or int(p.get("frame_index", -1)) != frame_index + 1:
				_reject_stale_packet("frame_next", "frame_index mismatch")
				return
			if str(p.get("profile_hash", "")) != profile_hash or str(p.get("physics_revision", "")) != physics_revision:
				_reject_stale_packet("frame_next", "profile or physics mismatch")
				return
			var next_f := int(p["frame_index"])
			frame_index = next_f
			shot_index = 0
			local_frame_ready = false
			peer_frame_ready = false
			frame_ready_for_frame = 0
			var next_payload := p.duplicate(true)
			next_payload["frame_index"] = next_f
			next_payload["shot_index"] = 0
			next_payload["breaker_side"] = 1 if int(next_payload.get("breaker_side", 0)) == 1 else 0
			next_payload["host_frames"] = maxi(0, int(next_payload.get("host_frames", 0)))
			next_payload["guest_frames"] = maxi(0, int(next_payload.get("guest_frames", 0)))
			next_payload["race_to"] = int(next_payload.get("race_to", race_to))
			frame_next_received.emit(next_payload)

		"rematch_vote":
			if is_connected_to_peer():
				peer_rematch_ready = bool(p.get("ready", false))
				rematch_state_changed.emit(local_rematch_ready, peer_rematch_ready)

		"quick_chat":
			if is_connected_to_peer():
				var qc := LanProtocol.validate_quick_chat_payload(p)
				if bool(qc.get("ok", false)):
					var sender := peer_name if not peer_name.is_empty() else ("房主" if is_guest() else "对手")
					quick_chat_received.emit(
						sender,
						str(qc["preset_id"]),
						str(qc["text"]),
						str(qc["tone"])
					)

		"rtt_ping":
			if is_connected_to_peer():
				var rp := LanProtocol.validate_rtt_ping_payload(p)
				if bool(rp.get("ok", false)):
					_send_frame("rtt_pong", LanProtocol.make_rtt_pong_payload(int(rp["seq"]), int(rp["client_ms"])))

		"rtt_pong":
			if is_connected_to_peer():
				var rpo := LanProtocol.validate_rtt_pong_payload(p)
				if bool(rpo.get("ok", false)):
					var pong_seq := int(rpo["seq"])
					if _pending_rtt_pings.has(pong_seq):
						var sent_ms := int(_pending_rtt_pings[pong_seq])
						_pending_rtt_pings.erase(pong_seq)
						var sample_ms := maxi(0, Time.get_ticks_msec() - sent_ms)
						_record_rtt_sample(sample_ms)

		"ping":
			if is_connected_to_peer():
				_send_frame("pong", {"ts": int(p.get("ts", 0))})

		"pong":
			if is_connected_to_peer():
				var sent_ts := int(p.get("ts", 0))
				if sent_ts > 0:
					var legacy_sample_ms := maxi(0, Time.get_ticks_msec() - sent_ts)
					_record_rtt_sample(legacy_sample_ms)

		"leave":
			var reason := str(p.get("reason", "对方已离开房间"))
			_handle_unexpected_disconnect(reason)


# ---------------------------------------------------------------------------
# Internal Helpers
# ---------------------------------------------------------------------------

func _set_state(new_state: int) -> void:
	if state == new_state:
		return
	state = new_state
	state_changed.emit(new_state)


func _send_frame(msg_type: String, payload: Dictionary = {}) -> bool:
	if _peer == null:
		return false
	return _send_frame_on(_peer, msg_type, payload)


func _send_frame_on(tcp: StreamPeerTCP, msg_type: String, payload: Dictionary = {}) -> bool:
	if tcp == null:
		return false
	tcp.poll()
	if tcp.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	var bytes := LanProtocol.encode_message(msg_type, payload)
	if bytes.is_empty():
		return false
	return tcp.put_data(bytes) == OK


func _reject_incoming(tcp: StreamPeerTCP, reason: String) -> void:
	if tcp == null:
		return
	_send_frame_on(tcp, "reject", {"reason": reason})
	tcp.poll()
	_pending_rejects.append({
		"peer": tcp,
		"ttl": REJECT_LINGER_SEC,
	})


func _poll_pending_rejects(dt: float) -> void:
	if _pending_rejects.is_empty():
		return
	var keep: Array[Dictionary] = []
	for item in _pending_rejects:
		var tcp: StreamPeerTCP = item["peer"]
		var ttl: float = float(item["ttl"]) - dt
		if tcp != null:
			tcp.poll()
		if ttl > 0.0 and tcp != null and tcp.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			item["ttl"] = ttl
			keep.append(item)
		elif tcp != null:
			tcp.disconnect_from_host()
	_pending_rejects = keep


func _close_pending_rejects() -> void:
	for item in _pending_rejects:
		var tcp: StreamPeerTCP = item.get("peer", null)
		if tcp != null:
			tcp.disconnect_from_host()
	_pending_rejects.clear()


func _handle_unexpected_disconnect(reason: String) -> void:
	var was_connected := _peer_handshake_done or is_connected_to_peer()
	_close_peer()
	_close_server()
	_stop_discovery()
	peer_capabilities = []
	_reset_rtt_and_social_state()
	local_rematch_ready = false
	peer_rematch_ready = false
	peer_rules_confirmed = false
	peer_confirmed_hash = ""
	_reset_match_runtime_identity(false)
	_set_state(State.DISCONNECTED)
	if was_connected:
		peer_disconnected.emit(reason)


func _abort_corrupt_peer(reason: String) -> void:
	if is_host() and not _peer_handshake_done:
		_close_peer()
		return
	_close_peer()
	_close_server()
	_stop_discovery()
	peer_capabilities = []
	_reset_rtt_and_social_state()
	local_rematch_ready = false
	peer_rematch_ready = false
	peer_rules_confirmed = false
	peer_confirmed_hash = ""
	_reset_match_runtime_identity(false)
	_set_state(State.DISCONNECTED)
	error_occurred.emit(reason)
	peer_disconnected.emit(reason)


func _reset_rtt_and_social_state() -> void:
	rtt_ms = 0
	_rtt_ema_ms = -1.0
	_rtt_sample_count = 0
	_rtt_ping_seq = 0
	_pending_rtt_pings.clear()
	_last_quick_chat_sent_sec = -100.0
	_jitter_probe_active = false
	_jitter_probe_started_sec = 0.0
	_last_jitter_probe_sent_sec = -100.0
	_jitter_probe_count = 0
	_jitter_recoveries = 0


func _send_jitter_probe() -> void:
	if peer_supports_rtt_ping():
		send_rtt_ping()
	else:
		_last_ping_sent_sec = _clock_sec
		_send_frame("ping", {"ts": Time.get_ticks_msec()})


func _prune_pending_rtt_pings() -> void:
	if _pending_rtt_pings.size() <= MAX_PENDING_RTT_PINGS:
		return
	var keys := _pending_rtt_pings.keys()
	keys.sort()
	var remove_count := _pending_rtt_pings.size() - MAX_PENDING_RTT_PINGS
	for i in range(remove_count):
		_pending_rtt_pings.erase(keys[i])


func _record_rtt_sample(sample_ms: int) -> void:
	var clamped := maxi(0, sample_ms)
	if _rtt_sample_count == 0 or _rtt_ema_ms < 0.0:
		_rtt_ema_ms = float(clamped)
	else:
		_rtt_ema_ms = RTT_EMA_ALPHA * float(clamped) + (1.0 - RTT_EMA_ALPHA) * _rtt_ema_ms
	_rtt_sample_count += 1
	rtt_ms = maxi(0, int(round(_rtt_ema_ms)))
	_emit_rtt_updated(rtt_ms, get_connection_quality())


func _emit_rtt_updated(p_rtt_ms: int, p_quality: String) -> void:
	var conns := get_signal_connection_list("rtt_updated")
	var has_legacy_listener := false
	for conn in conns:
		var cb: Callable = conn.get("callable", Callable())
		if cb.is_valid() and cb.get_argument_count() < 2:
			has_legacy_listener = true
			break
	if not has_legacy_listener:
		rtt_updated.emit(p_rtt_ms, p_quality)
		return
	# Support legacy 1-arg listeners (e.g. main.gd & smoke_test.gd) alongside new 2-arg listeners.
	for conn in conns:
		var cb: Callable = conn.get("callable", Callable())
		if not cb.is_valid():
			continue
		var flags := int(conn.get("flags", 0))
		if (flags & CONNECT_ONE_SHOT) != 0 and is_connected("rtt_updated", cb):
			disconnect("rtt_updated", cb)
		var argc := cb.get_argument_count()
		var deferred := (flags & CONNECT_DEFERRED) != 0
		if argc == 1:
			if deferred:
				cb.call_deferred(p_rtt_ms)
			else:
				cb.call(p_rtt_ms)
		elif argc == 0:
			if deferred:
				cb.call_deferred()
			else:
				cb.call()
		else:
			if deferred:
				cb.call_deferred(p_rtt_ms, p_quality)
			else:
				cb.call(p_rtt_ms, p_quality)


func _reset_match_runtime_identity(clear_stale_counter: bool = false) -> void:
	match_id = ""
	first_breaker_side = 0
	frame_index = 1
	shot_index = 0
	local_frame_ready = false
	peer_frame_ready = false
	frame_ready_for_frame = 0
	if clear_stale_counter:
		stale_packets_rejected = 0


func _reject_stale_packet(msg_type: String, reason: String) -> void:
	stale_packets_rejected += 1
	stale_packet_rejected.emit(msg_type, reason)


func _close_peer() -> void:
	if _peer != null:
		_peer.disconnect_from_host()
		_peer = null
	_peer_handshake_done = false
	_hello_sent = false
	_recv_buf.clear()


func _close_server() -> void:
	if _server != null:
		_server.stop()
		_server = null


func _stop_discovery() -> void:
	if _discovery != null:
		_discovery.stop_advertising()
		_discovery.stop_browsing()
		_discovery.free()
		_discovery = null


func _build_beacon_info() -> Dictionary:
	var rules := _build_canonical_rules()
	return {
		"room_id": room_id,
		"room_name": room_name,
		"host_name": local_name,
		"port": host_port,
		"state": _beacon_state,
		"players": _beacon_players,
		"physics_revision": rules["physics_revision"],
		"rules_schema_version": rules["rules_schema_version"],
		"required_capabilities": rules["required_capabilities"],
		"aim_assist_mode": aim_assist_mode,
		"aim_assist_level": aim_assist_level,
		"allow_top_down": allow_top_down,
		"table_model_id": table_model_id,
		"allow_custom_cue": allow_custom_cue,
		"race_to": race_to,
		"alternate_break": alternate_break,
		"profile_hash": profile_hash,
		"rtt_hint_ms": rtt_ms if _rtt_sample_count > 0 else -1,
	}


func _resolve_aim_mode_param(raw: Variant) -> String:
	if raw is String:
		return LanProtocol.validate_network_aim_mode(raw)
	if typeof(raw) == TYPE_INT:
		return LanProtocol.aim_level_to_mode(int(raw))
	return ""


func _build_canonical_rules() -> Dictionary:
	return LanProtocol.build_canonical_rules(
		aim_assist_mode,
		allow_top_down,
		physics_revision,
		rules_schema_version,
		required_capabilities,
		table_model_id,
		allow_custom_cue,
		race_to,
		alternate_break
	)


func _recompute_profile_hash() -> String:
	profile_hash = LanProtocol.compute_profile_hash(_build_canonical_rules())
	return profile_hash


func _build_lobby_config_payload() -> Dictionary:
	var rules := _build_canonical_rules()
	return {
		"starter_policy": starter_policy,
		"rules": rules,
		"profile_hash": profile_hash,
		"physics_revision": physics_revision,
		"rules_schema_version": rules_schema_version,
		"required_capabilities": rules["required_capabilities"],
		"aim_assist_mode": aim_assist_mode,
		"aim_assist_level": aim_assist_level,
		"allow_top_down": allow_top_down,
		"table_model_id": table_model_id,
		"allow_custom_cue": allow_custom_cue,
		"race_to": race_to,
		"alternate_break": alternate_break,
		"room_name": room_name,
		"host_name": local_name if is_host() else peer_name,
		"host_title": local_player_title if is_host() else remote_player_title,
	}


func _validate_incoming_rules_payload(p: Dictionary) -> Dictionary:
	var rules_raw: Variant = p.get("rules", p)
	var check := LanProtocol.validate_rules_snapshot(rules_raw)
	if not bool(check["ok"]):
		return check
	var expected_hash := str(check["profile_hash"])
	var canonical: Dictionary = check["rules"]
	if p.has("profile_hash"):
		var top_hash: Variant = p["profile_hash"]
		if not (top_hash is String) or str(top_hash) != expected_hash:
			return {"ok": false, "error": "顶层规则哈希不一致", "rules": {}, "profile_hash": ""}
	if p.has("aim_assist_mode"):
		var top_mode := LanProtocol.validate_network_aim_mode(p["aim_assist_mode"])
		if top_mode.is_empty() or top_mode != str(canonical["aim_assist_mode"]):
			return {"ok": false, "error": "顶层辅助模式与快照不一致", "rules": {}, "profile_hash": ""}
	if p.has("allow_top_down"):
		if typeof(p["allow_top_down"]) != TYPE_BOOL or bool(p["allow_top_down"]) != bool(canonical["allow_top_down"]):
			return {"ok": false, "error": "顶层俯视规则与快照不一致", "rules": {}, "profile_hash": ""}
	if p.has("table_model_id"):
		var top_table := LanProtocol.validate_network_table_model(p["table_model_id"])
		if top_table.is_empty() or top_table != str(canonical["table_model_id"]):
			return {"ok": false, "error": "顶层球台型号与快照不一致", "rules": {}, "profile_hash": ""}
	if p.has("allow_custom_cue"):
		if typeof(p["allow_custom_cue"]) != TYPE_BOOL or bool(p["allow_custom_cue"]) != bool(canonical["allow_custom_cue"]):
			return {"ok": false, "error": "顶层球杆规则与快照不一致", "rules": {}, "profile_hash": ""}
	if p.has("race_to"):
		var top_race := LanProtocol.validate_network_race_to(p["race_to"])
		if top_race < 0 or top_race != int(canonical["race_to"]):
			return {"ok": false, "error": "顶层赛制局数与快照不一致", "rules": {}, "profile_hash": ""}
	if p.has("alternate_break"):
		if typeof(p["alternate_break"]) != TYPE_BOOL or bool(p["alternate_break"]) != bool(canonical["alternate_break"]):
			return {"ok": false, "error": "顶层轮流开球规则与快照不一致", "rules": {}, "profile_hash": ""}
	return check


func _apply_validated_rules(canonical: Dictionary, validated_hash: String) -> void:
	physics_revision = str(canonical["physics_revision"])
	rules_schema_version = int(canonical["rules_schema_version"])
	var caps_out: Array[String] = []
	for c in (canonical["required_capabilities"] as Array):
		caps_out.append(str(c))
	required_capabilities = caps_out
	aim_assist_mode = str(canonical["aim_assist_mode"])
	aim_assist_level = LanProtocol.aim_mode_to_level(aim_assist_mode)
	allow_top_down = bool(canonical["allow_top_down"])
	table_model_id = str(canonical["table_model_id"])
	allow_custom_cue = bool(canonical["allow_custom_cue"])
	race_to = int(canonical["race_to"])
	alternate_break = bool(canonical["alternate_break"])
	profile_hash = validated_hash


func _update_beacon(new_beacon_state: String, players: int) -> void:
	_beacon_state = new_beacon_state
	_beacon_players = players
	if _discovery != null and _discovery.is_advertising():
		_discovery.update_room_info(_build_beacon_info())


static func _normalize_starter_policy(policy: String) -> String:
	match policy:
		"host", "guest", "random":
			return policy
		_:
			return "host"


static func _serialize_turn_result(turn_result: Dictionary) -> Dictionary:
	var out := turn_result.duplicate(true)
	out.erase("state")
	var col_var: Variant = out.get("banner_color", null)
	if col_var is Color:
		var c := col_var as Color
		out["banner_color"] = [c.r, c.g, c.b, c.a]
	return out


static func _deserialize_turn_result(turn_result: Dictionary, final_state: Dictionary) -> Dictionary:
	var out := turn_result.duplicate(true)
	var col_var: Variant = out.get("banner_color", null)
	if col_var is Array:
		var arr := col_var as Array
		if arr.size() >= 4:
			out["banner_color"] = Color(float(arr[0]), float(arr[1]), float(arr[2]), float(arr[3]))
		elif arr.size() >= 3:
			out["banner_color"] = Color(float(arr[0]), float(arr[1]), float(arr[2]), 1.0)
	if not out.has("state") and not final_state.is_empty():
		out["state"] = final_state.duplicate(true)
	return out
