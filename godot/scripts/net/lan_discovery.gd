class_name LanDiscovery
extends Node

## UDP broadcast room beacon advertiser and LAN scanner for Chinese 8-Ball PVP.
## Supports both scene-tree _process(delta) and explicit poll(delta) for headless tests.

signal rooms_updated(rooms: Array)

const ADVERTISE_INTERVAL_SEC := 0.85
const ROOM_EXPIRE_SEC := 3.8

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

	var beacon := {
		"magic": LanProtocol.DISCOVERY_MAGIC,
		"proto": LanProtocol.PROTOCOL_VERSION,
		"room_id": str(_adv_room_info.get("room_id", "")),
		"room_name": str(_adv_room_info.get("room_name", "中式八球房")),
		"host_name": str(_adv_room_info.get("host_name", "房主")),
		"port": int(_adv_room_info.get("port", LanProtocol.DEFAULT_GAME_PORT)),
		"state": str(_adv_room_info.get("state", "waiting")),
		"players": int(_adv_room_info.get("players", 1)),
		"aim_assist_level": LanProtocol.clamp_aim_assist_level(int(_adv_room_info.get("aim_assist_level", 0))),
		"allow_top_down": bool(_adv_room_info.get("allow_top_down", true)),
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
			if _browse_udp.get_packet_error() != OK or pkt.is_empty():
				continue

			var parsed: Variant = JSON.parse_string(pkt.get_string_from_utf8())
			if not (parsed is Dictionary):
				continue
			var d := parsed as Dictionary
			if str(d.get("magic", "")) != LanProtocol.DISCOVERY_MAGIC:
				continue
			if int(d.get("proto", -1)) != LanProtocol.PROTOCOL_VERSION:
				continue

			var game_port := int(d.get("port", 0))
			if game_port < 1 or game_port > 65535:
				continue

			var ip := sender_ip
			if not LanProtocol.is_valid_ipv4(ip):
				ip = LanProtocol.normalize_ipv4(str(d.get("ip", "")))
			if not LanProtocol.is_valid_ipv4(ip):
				continue

			var rid := str(d.get("room_id", "")).strip_edges()
			if rid.is_empty():
				rid = "%s:%d" % [ip, game_port]

			# If the same room_id arrives on both LAN broadcast and loopback (e.g. local test
			# or multi-homed host), prefer the private LAN IPv4 so `ip` never flaps.
			if _rooms.has(rid):
				var existing := _rooms[rid] as Dictionary
				var prev_ip := str(existing.get("ip", ""))
				if prev_ip != ip and LanProtocol.is_private_lan_ipv4(prev_ip) and not LanProtocol.is_private_lan_ipv4(ip):
					ip = prev_ip

			var room_entry := {
				"room_id": rid,
				"room_name": LanProtocol.sanitize_nickname(str(d.get("room_name", "")), "中式八球房", 24),
				"host_name": LanProtocol.sanitize_nickname(str(d.get("host_name", "")), "房主", 12),
				"ip": ip,
				"port": game_port,
				"state": str(d.get("state", "waiting")),
				"players": clampi(int(d.get("players", 1)), 0, 2),
				"aim_assist_level": LanProtocol.clamp_aim_assist_level(int(d.get("aim_assist_level", 0))),
				"allow_top_down": bool(d.get("allow_top_down", true)),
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
		or bool(a.get("allow_top_down", true)) != bool(b.get("allow_top_down", true))
	)
