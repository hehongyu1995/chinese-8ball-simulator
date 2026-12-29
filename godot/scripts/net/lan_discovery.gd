class_name LanDiscovery
extends Node

## UDP broadcast room beacon advertiser and LAN scanner for Chinese 8-Ball PVP.
## Supports both scene-tree _process(delta) and explicit poll(delta) for headless tests.

signal rooms_updated(rooms: Array)

const ADVERTISE_INTERVAL_SEC := 0.85
const ROOM_EXPIRE_SEC := 3.8
const MAX_BEACON_BYTES := 8192
const MAX_DISCOVERED_ROOMS := 64
const MAX_RTT_HINT_MS := 9999

var _adv_udp: PacketPeerUDP = null
var _advertising: bool = false
var _adv_port: int = LanProtocol.DEFAULT_DISCOVERY_PORT
var _adv_room_info: Dictionary = {}
var _adv_extra_targets: Array[String] = []
var _adv_timer: float = 0.0

var _browse_udp: PacketPeerUDP = null
var _browsing: bool = false
var _browse_port: int = LanProtocol.DEFAULT_DISCOVERY_PORT
var _rooms: Dictionary = {}
var _android_multicast_lock: Variant = null


func _process(delta: float) -> void:
	poll(delta)


func _exit_tree() -> void:
	stop_advertising()
	stop_browsing()
	_rooms.clear()
	_adv_room_info.clear()
	_adv_extra_targets.clear()
	_release_android_multicast_lock()


# ---------------------------------------------------------------------------
# Host Advertising
# ---------------------------------------------------------------------------

func start_advertising(
	room_info: Dictionary,
	discovery_port: int = LanProtocol.DEFAULT_DISCOVERY_PORT,
	extra_targets: Array[String] = []
) -> bool:
	stop_advertising()
	var udp := PacketPeerUDP.new()
	var err := udp.bind(0)
	if err != OK:
		push_warning("LanDiscovery: failed to bind advertiser UDP socket (err=%d)" % err)
		return false
	udp.set_broadcast_enabled(true)

	_adv_udp = udp
	_adv_port = discovery_port
	_adv_room_info = room_info.duplicate(true)
	_adv_extra_targets = extra_targets.duplicate()
	_adv_timer = 0.0
	_advertising = true

	_send_beacon()
	return true


func update_room_info(room_info: Dictionary) -> void:
	_adv_room_info = room_info.duplicate(true)
	if _advertising and _adv_udp != null:
		_adv_timer = 0.0
		_send_beacon()


func stop_advertising() -> void:
	_advertising = false
	_adv_timer = 0.0
	if _adv_udp != null:
		_adv_udp.close()
		_adv_udp = null


func is_advertising() -> bool:
	return _advertising


func _send_beacon() -> void:
	if _adv_udp == null or not _advertising:
		return

	var aim_mode := LanProtocol.validate_network_aim_mode(_adv_room_info.get("aim_assist_mode", null))
	if aim_mode.is_empty():
		aim_mode = LanProtocol.aim_level_to_mode(int(_adv_room_info.get("aim_assist_level", 0)))
	if aim_mode.is_empty():
		aim_mode = "geometric_pro"
	var allow_td := bool(_adv_room_info.get("allow_top_down", true))
	var table_id := LanProtocol.validate_network_table_model(_adv_room_info.get("table_model_id", null))
	if table_id.is_empty():
		table_id = LanProtocol.DEFAULT_TABLE_MODEL
	var allow_custom_cue := bool(_adv_room_info.get("allow_custom_cue", true))
	var race_to := LanProtocol.validate_network_race_to(_adv_room_info.get("race_to", LanProtocol.DEFAULT_RACE_TO))
	if race_to < 0:
		race_to = LanProtocol.DEFAULT_RACE_TO
	var alt_break_var: Variant = _adv_room_info.get("alternate_break", true)
	var alternate_break := bool(alt_break_var) if typeof(alt_break_var) == TYPE_BOOL else true
	var phys_rev := _safe_str(_adv_room_info.get("physics_revision", LanProtocol.PHYSICS_REVISION), LanProtocol.PHYSICS_REVISION)
	var schema_ver := _safe_int(_adv_room_info.get("rules_schema_version", LanProtocol.RULES_SCHEMA_VERSION), LanProtocol.RULES_SCHEMA_VERSION)
	var raw_caps_var: Variant = _adv_room_info.get("required_capabilities", LanProtocol.REQUIRED_CAPABILITIES)
	var req_caps: Array = raw_caps_var if raw_caps_var is Array else LanProtocol.REQUIRED_CAPABILITIES
	var canonical := LanProtocol.build_canonical_rules(
		aim_mode,
		allow_td,
		phys_rev,
		schema_ver,
		req_caps,
		table_id,
		allow_custom_cue,
		race_to,
		alternate_break
	)
	var profile_hash := _safe_str(_adv_room_info.get("profile_hash", ""), "")
	if profile_hash.is_empty():
		profile_hash = LanProtocol.compute_profile_hash(canonical)
	var rtt_hint_ms := _sanitize_rtt_hint(_adv_room_info.get("rtt_hint_ms", _adv_room_info.get("rtt_hint", -1)))

	var beacon := {
		"magic": LanProtocol.DISCOVERY_MAGIC,
		"proto": LanProtocol.PROTOCOL_VERSION,
		"protocol_version": LanProtocol.PROTOCOL_VERSION,
		"room_id": _safe_str(_adv_room_info.get("room_id", ""), ""),
		"room_name": _safe_str(_adv_room_info.get("room_name", "中式八球房"), "中式八球房"),
		"host_name": _safe_str(_adv_room_info.get("host_name", "房主"), "房主"),
		"port": _safe_int(_adv_room_info.get("port", LanProtocol.DEFAULT_GAME_PORT), LanProtocol.DEFAULT_GAME_PORT),
		"state": _safe_str(_adv_room_info.get("state", "waiting"), "waiting"),
		"players": clampi(_safe_int(_adv_room_info.get("players", 1), 1), 0, 2),
		"physics_revision": canonical["physics_revision"],
		"rules_schema_version": canonical["rules_schema_version"],
		"required_capabilities": canonical["required_capabilities"],
		"supported_capabilities": LanProtocol.normalize_capabilities(LanProtocol.SUPPORTED_CAPABILITIES),
		"aim_assist_mode": canonical["aim_assist_mode"],
		"aim_assist_level": LanProtocol.aim_mode_to_level(aim_mode),
		"allow_top_down": canonical["allow_top_down"],
		"table_model_id": canonical["table_model_id"],
		"allow_custom_cue": canonical["allow_custom_cue"],
		"race_to": canonical["race_to"],
		"alternate_break": canonical["alternate_break"],
		"profile_hash": profile_hash,
		"rtt_hint_ms": rtt_hint_ms,
		"beacon_sent_ms": Time.get_ticks_msec(),
	}
	var bytes := JSON.stringify(beacon).to_utf8_buffer()

	var targets := LanProtocol.get_broadcast_targets()
	for extra in _adv_extra_targets:
		var t := extra.strip_edges()
		if not t.is_empty() and not targets.has(t):
			targets.append(t)

	for target in targets:
		if _adv_udp.set_dest_address(target, _adv_port) == OK:
			_adv_udp.put_packet(bytes)


# ---------------------------------------------------------------------------
# Guest Browsing
# ---------------------------------------------------------------------------

func start_browsing(discovery_port: int = LanProtocol.DEFAULT_DISCOVERY_PORT) -> bool:
	stop_browsing()
	_acquire_android_multicast_lock()
	var udp := PacketPeerUDP.new()
	var err := udp.bind(discovery_port, "*")
	if err != OK:
		_release_android_multicast_lock()
		push_warning("LanDiscovery: failed to bind browser UDP port %d (err=%d)" % [discovery_port, err])
		return false
	udp.set_broadcast_enabled(true)

	_browse_udp = udp
	_browse_port = discovery_port
	_browsing = true
	return true


func stop_browsing() -> void:
	_browsing = false
	if _browse_udp != null:
		_browse_udp.close()
		_browse_udp = null
	_release_android_multicast_lock()


func _acquire_android_multicast_lock() -> void:
	if _android_multicast_lock != null:
		return
	if OS.get_name() != "Android" or not Engine.has_singleton("AndroidRuntime"):
		return
	var runtime: Variant = Engine.get_singleton("AndroidRuntime")
	if runtime == null:
		return
	var ctx: Variant = runtime.getApplicationContext()
	if ctx == null:
		return
	var wifi_mgr: Variant = ctx.getSystemService("wifi")
	if wifi_mgr == null:
		return
	var lock: Variant = wifi_mgr.createMulticastLock("Chinese8BallLan")
	if lock == null:
		return
	lock.setReferenceCounted(false)
	lock.acquire()
	_android_multicast_lock = lock


func _release_android_multicast_lock() -> void:
	if _android_multicast_lock == null:
		return
	var lock: Variant = _android_multicast_lock
	_android_multicast_lock = null
	if OS.get_name() != "Android":
		return
	if bool(lock.isHeld()):
		lock.release()


func is_browsing() -> bool:
	return _browsing


func clear_rooms() -> void:
	if not _rooms.is_empty():
		_rooms.clear()
		rooms_updated.emit(get_discovered_rooms())


func get_discovered_rooms() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for entry_var in _rooms.values():
		if entry_var is Dictionary:
			list.append((entry_var as Dictionary).duplicate(true))
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var name_a := str(a.get("room_name", ""))
		var name_b := str(b.get("room_name", ""))
		if name_a != name_b:
			return name_a < name_b
		var ip_a := str(a.get("ip", ""))
		var ip_b := str(b.get("ip", ""))
		if ip_a != ip_b:
			return ip_a < ip_b
		var port_a := int(a.get("port", 0))
		var port_b := int(b.get("port", 0))
		if port_a != port_b:
			return port_a < port_b
		return str(a.get("room_id", "")) < str(b.get("room_id", ""))
	)
	return list


func poll(delta: float) -> void:
	if _advertising and _adv_udp != null:
		_adv_timer += maxf(delta, 0.0)
		if _adv_timer >= ADVERTISE_INTERVAL_SEC:
			_adv_timer = 0.0
			_send_beacon()

	if _browsing and _browse_udp != null:
		var changed := false
		var now_ms := Time.get_ticks_msec()
		var guard := 64

		while _browse_udp.get_available_packet_count() > 0 and guard > 0:
			guard -= 1
			var pkt := _browse_udp.get_packet()
			var sender_ip := LanProtocol.normalize_ipv4(_browse_udp.get_packet_ip())
			if _browse_udp.get_packet_error() != OK or pkt.is_empty() or pkt.size() > MAX_BEACON_BYTES:
				continue
			if not _is_valid_json_utf8_object(pkt):
				continue

			var parser := JSON.new()
			if parser.parse(pkt.get_string_from_utf8()) != OK or not (parser.data is Dictionary):
				continue
			var d := parser.data as Dictionary
			if _safe_str(d.get("magic", ""), "") != LanProtocol.DISCOVERY_MAGIC:
				continue
			if _safe_int(d.get("proto", -1), -1) != LanProtocol.PROTOCOL_VERSION:
				continue
			if d.has("protocol_version") and _safe_int(d.get("protocol_version", -1), -1) != LanProtocol.PROTOCOL_VERSION:
				continue
			var rules_check := LanProtocol.validate_rules_snapshot(d)
			if not bool(rules_check["ok"]):
				continue
			var canonical_rules: Dictionary = rules_check["rules"]
			var validated_hash := str(rules_check["profile_hash"])
			var validated_mode := str(canonical_rules["aim_assist_mode"])

			var game_port := _safe_int(d.get("port", 0), 0)
			if game_port < 1 or game_port > 65535:
				continue

			var ip := sender_ip
			if not LanProtocol.is_valid_ipv4(ip):
				ip = LanProtocol.normalize_ipv4(_safe_str(d.get("ip", ""), ""))
			if not LanProtocol.is_valid_ipv4(ip):
				continue

			var rid := _safe_str(d.get("room_id", ""), "").strip_edges()
			if rid.length() > 64:
				rid = rid.substr(0, 64)
			if rid.is_empty():
				rid = "%s:%d" % [ip, game_port]

			# If the same room_id arrives on both LAN broadcast and loopback (e.g. local test
			# or multi-homed host), prefer the private LAN IPv4 so `ip` never flaps.
			if _rooms.has(rid):
				var existing := _rooms[rid] as Dictionary
				var prev_ip := str(existing.get("ip", ""))
				if prev_ip != ip and LanProtocol.is_private_lan_ipv4(prev_ip) and not LanProtocol.is_private_lan_ipv4(ip):
					ip = prev_ip
			elif _rooms.size() >= MAX_DISCOVERED_ROOMS:
				_evict_oldest_room()

			var raw_state := _safe_str(d.get("state", "waiting"), "waiting")
			if raw_state != "waiting" and raw_state != "ready" and raw_state != "playing":
				raw_state = "waiting"
			var rtt_hint_ms := _sanitize_rtt_hint(d.get("rtt_hint_ms", d.get("rtt_hint", -1)))
			var supported_caps := _safe_capabilities(d.get("supported_capabilities", null))

			var room_entry := {
				"room_id": rid,
				"room_name": LanProtocol.sanitize_nickname(_safe_str(d.get("room_name", ""), ""), "中式八球房", 24),
				"host_name": LanProtocol.sanitize_nickname(_safe_str(d.get("host_name", ""), ""), "房主", 12),
				"ip": ip,
				"port": game_port,
				"state": raw_state,
				"players": clampi(_safe_int(d.get("players", 1), 1), 0, 2),
				"protocol_version": LanProtocol.PROTOCOL_VERSION,
				"physics_revision": str(canonical_rules["physics_revision"]),
				"rules_schema_version": int(canonical_rules["rules_schema_version"]),
				"required_capabilities": canonical_rules["required_capabilities"],
				"supported_capabilities": supported_caps,
				"aim_assist_mode": validated_mode,
				"aim_assist_level": LanProtocol.aim_mode_to_level(validated_mode),
				"allow_top_down": bool(canonical_rules["allow_top_down"]),
				"table_model_id": str(canonical_rules["table_model_id"]),
				"allow_custom_cue": bool(canonical_rules["allow_custom_cue"]),
				"race_to": int(canonical_rules["race_to"]),
				"alternate_break": bool(canonical_rules["alternate_break"]),
				"profile_hash": validated_hash,
				"rtt_hint_ms": rtt_hint_ms,
				"last_seen_ms": now_ms,
			}

			if not _rooms.has(rid):
				changed = true
			else:
				var prev := _rooms[rid] as Dictionary
				if _room_fields_changed(prev, room_entry):
					changed = true
			_rooms[rid] = room_entry

		var expire_ms := int(ROOM_EXPIRE_SEC * 1000.0)
		var expired_keys: Array[String] = []
		for k_var in _rooms.keys():
			var k := str(k_var)
			var entry := _rooms[k] as Dictionary
			if now_ms - int(entry.get("last_seen_ms", 0)) > expire_ms:
				expired_keys.append(k)
		for k in expired_keys:
			_rooms.erase(k)
			changed = true

		if changed:
			rooms_updated.emit(get_discovered_rooms())


static func _room_fields_changed(a: Dictionary, b: Dictionary) -> bool:
	return (
		str(a.get("room_name", "")) != str(b.get("room_name", ""))
		or str(a.get("host_name", "")) != str(b.get("host_name", ""))
		or str(a.get("ip", "")) != str(b.get("ip", ""))
		or int(a.get("port", 0)) != int(b.get("port", 0))
		or str(a.get("state", "")) != str(b.get("state", ""))
		or int(a.get("players", 0)) != int(b.get("players", 0))
		or int(a.get("aim_assist_level", 0)) != int(b.get("aim_assist_level", 0))
		or str(a.get("aim_assist_mode", "")) != str(b.get("aim_assist_mode", ""))
		or str(a.get("physics_revision", "")) != str(b.get("physics_revision", ""))
		or int(a.get("rules_schema_version", 0)) != int(b.get("rules_schema_version", 0))
		or str(a.get("profile_hash", "")) != str(b.get("profile_hash", ""))
		or bool(a.get("allow_top_down", true)) != bool(b.get("allow_top_down", true))
		or str(a.get("table_model_id", "")) != str(b.get("table_model_id", ""))
		or bool(a.get("allow_custom_cue", true)) != bool(b.get("allow_custom_cue", true))
		or int(a.get("race_to", LanProtocol.DEFAULT_RACE_TO)) != int(b.get("race_to", LanProtocol.DEFAULT_RACE_TO))
		or bool(a.get("alternate_break", true)) != bool(b.get("alternate_break", true))
		or int(a.get("rtt_hint_ms", -1)) != int(b.get("rtt_hint_ms", -1))
	)


func _evict_oldest_room() -> void:
	var oldest_key := ""
	var oldest_ms := 0x7FFFFFFFFFFFFFFF
	for k_var in _rooms.keys():
		var k := str(k_var)
		var entry := _rooms[k] as Dictionary
		var seen := int(entry.get("last_seen_ms", 0))
		if seen < oldest_ms:
			oldest_ms = seen
			oldest_key = k
	if not oldest_key.is_empty():
		_rooms.erase(oldest_key)


static func _safe_int(raw: Variant, fallback: int) -> int:
	var t := typeof(raw)
	if t == TYPE_INT:
		return int(raw)
	if t == TYPE_FLOAT:
		var vf := float(raw)
		if not is_finite(vf):
			return fallback
		var vi := int(vf)
		if not is_equal_approx(vf, float(vi)):
			return fallback
		return vi
	return fallback


static func _safe_str(raw: Variant, fallback: String) -> String:
	if raw is String:
		return raw as String
	return fallback


static func _sanitize_rtt_hint(raw: Variant) -> int:
	var v := _safe_int(raw, -1)
	if v < 0:
		return -1
	return mini(v, MAX_RTT_HINT_MS)


static func _safe_capabilities(raw: Variant) -> Array[String]:
	if not (raw is Array):
		return []
	var capped: Array = []
	for item in (raw as Array):
		if item is String:
			capped.append(item)
			if capped.size() >= 16:
				break
	return LanProtocol.normalize_capabilities(capped)


static func _is_valid_json_utf8_object(pkt: PackedByteArray) -> bool:
	var n := pkt.size()
	if n < 2:
		return false
	var first_non_ws := -1
	var last_non_ws := -1
	var i := 0
	while i < n:
		var b := pkt[i]
		if b == 0x00:
			return false
		if first_non_ws == -1 and b != 0x20 and b != 0x09 and b != 0x0A and b != 0x0D:
			first_non_ws = b
		if b != 0x20 and b != 0x09 and b != 0x0A and b != 0x0D:
			last_non_ws = b
		if b < 0x80:
			i += 1
		elif (b & 0xE0) == 0xC0:
			if i + 1 >= n or (pkt[i + 1] & 0xC0) != 0x80:
				return false
			# Reject overlong 2-byte UTF-8.
			if b < 0xC2:
				return false
			i += 2
		elif (b & 0xF0) == 0xE0:
			if i + 2 >= n or (pkt[i + 1] & 0xC0) != 0x80 or (pkt[i + 2] & 0xC0) != 0x80:
				return false
			if b == 0xE0 and pkt[i + 1] < 0xA0:
				return false
			if b == 0xED and pkt[i + 1] >= 0xA0: # UTF-16 surrogates
				return false
			i += 3
		elif (b & 0xF8) == 0xF0:
			if i + 3 >= n or (pkt[i + 1] & 0xC0) != 0x80 or (pkt[i + 2] & 0xC0) != 0x80 or (pkt[i + 3] & 0xC0) != 0x80:
				return false
			if b == 0xF0 and pkt[i + 1] < 0x90:
				return false
			if b > 0xF4 or (b == 0xF4 and pkt[i + 1] >= 0x90):
				return false
			i += 4
		else:
			return false
	return first_non_ws == 0x7B and last_non_ws == 0x7D
