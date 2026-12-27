class_name LanProtocol
extends RefCounted

## Wire framing, IPv4 LAN helpers, endpoint parsing, and zero-tofu nickname
## sanitization for Chinese 8-Ball LAN PVP multiplayer.

const PROTOCOL_VERSION := 1
const DISCOVERY_MAGIC := "C8B_LAN_V1"
const DEFAULT_DISCOVERY_PORT := 19847
const DEFAULT_GAME_PORT := 19848
const GAME_PORT_FALLBACK_COUNT := 8
const MAX_FRAME_BYTES := 262144

# Safe geometric / punctuation symbols verified present in bundled NotoSansSC-Medium.otf.
const SAFE_SYMBOL_CODEPOINTS := {
	0x00B0: true, # °
	0x00B7: true, # ·
	0x00D7: true, # ×
	0x2014: true, # —
	0x2026: true, # …
	0x2265: true, # ≥
	0x25B6: true, # ▶
	0x25C6: true, # ◆
	0x25C9: true, # ◉
	0x25CE: true, # ◎
	0x25CF: true, # ●
	0x2605: true, # ★
	0x2606: true, # ☆
	0x2713: true, # ✓
}


static func encode_message(msg_type: String, payload: Dictionary = {}) -> PackedByteArray:
	if msg_type.is_empty():
		return PackedByteArray()
	var envelope := {
		"t": msg_type,
		"p": payload,
	}
	var body := JSON.stringify(envelope).to_utf8_buffer()
	var body_len := body.size()
	if body_len <= 0 or body_len > MAX_FRAME_BYTES:
		push_warning("LanProtocol: frame length out of bounds (%d bytes) for '%s'" % [body_len, msg_type])
		return PackedByteArray()

	var frame := PackedByteArray()
	frame.resize(4)
	frame[0] = (body_len >> 24) & 0xFF
	frame[1] = (body_len >> 16) & 0xFF
	frame[2] = (body_len >> 8) & 0xFF
	frame[3] = body_len & 0xFF
	frame.append_array(body)
	return frame


static func extract_frames(buffer: PackedByteArray) -> Dictionary:
	var frames: Array[Dictionary] = []
	var total := buffer.size()
	var offset := 0

	while total - offset >= 4:
		var frame_len: int = (
			(int(buffer[offset]) << 24)
			| (int(buffer[offset + 1]) << 16)
			| (int(buffer[offset + 2]) << 8)
			| int(buffer[offset + 3])
		)
		if frame_len <= 0 or frame_len > MAX_FRAME_BYTES:
			return {
				"frames": frames,
				"remaining": PackedByteArray(),
				"error": "invalid frame length: %d" % frame_len,
			}
		if total - offset - 4 < frame_len:
			break

		var body := buffer.slice(offset + 4, offset + 4 + frame_len)
		var json_text := body.get_string_from_utf8()
		var parsed: Variant = JSON.parse_string(json_text)
		if not (parsed is Dictionary):
			return {
				"frames": frames,
				"remaining": PackedByteArray(),
				"error": "malformed json frame",
			}

		var dict := parsed as Dictionary
		if not dict.has("t") or not (dict["t"] is String) or str(dict["t"]).is_empty():
			return {
				"frames": frames,
				"remaining": PackedByteArray(),
				"error": "missing message type",
			}
		var p_val: Variant = dict.get("p", {})
		if not (p_val is Dictionary):
			return {
				"frames": frames,
				"remaining": PackedByteArray(),
				"error": "invalid message payload",
			}

		frames.append({
			"t": str(dict["t"]),
			"p": p_val as Dictionary,
		})
		offset += 4 + frame_len

	var remaining := PackedByteArray()
	if offset < total:
		remaining = buffer.slice(offset, total)

	return {
		"frames": frames,
		"remaining": remaining,
		"error": "",
	}


static func is_valid_ipv4(ip: String) -> bool:
	if ip.is_empty():
		return false
	var parts := ip.split(".")
	if parts.size() != 4:
		return false
	for part in parts:
		if part.is_empty() or part.length() > 3:
			return false
		if part.length() > 1 and part.unicode_at(0) == 0x30: # leading zero
			return false
		for i in range(part.length()):
			var cp := part.unicode_at(i)
			if cp < 0x30 or cp > 0x39:
				return false
		var val := part.to_int()
		if val < 0 or val > 255:
			return false
	return true


static func is_private_lan_ipv4(ip: String) -> bool:
	if not is_valid_ipv4(ip):
		return false
	var parts := ip.split(".")
	var a := parts[0].to_int()
	var b := parts[1].to_int()
	if a == 192 and b == 168:
		return true
	if a == 10:
		return true
	if a == 172 and b >= 16 and b <= 31:
		return true
	return false


static func normalize_ipv4(ip: String) -> String:
	var s := ip.strip_edges()
	if s.begins_with("::ffff:") or s.begins_with("::FFFF:"):
		s = s.substr(7)
	return s


static func get_local_ipv4_addresses() -> Array[String]:
	var tier_192: Array[String] = []
	var tier_10: Array[String] = []
	var tier_172: Array[String] = []
	var tier_other: Array[String] = []
	var seen: Dictionary = {}

	for raw_addr in IP.get_local_addresses():
		var addr := normalize_ipv4(str(raw_addr))
		if seen.has(addr):
			continue
		if not is_valid_ipv4(addr):
			continue
		if addr.begins_with("127.") or addr.begins_with("169.254.") or addr == "0.0.0.0":
			continue
		seen[addr] = true
		var parts := addr.split(".")
		var a := parts[0].to_int()
		var b := parts[1].to_int()
		if a == 192 and b == 168:
			tier_192.append(addr)
		elif a == 10:
			tier_10.append(addr)
		elif a == 172 and b >= 16 and b <= 31:
			tier_172.append(addr)
		else:
			tier_other.append(addr)

	var result: Array[String] = []
	result.append_array(tier_192)
	result.append_array(tier_10)
	result.append_array(tier_172)
	result.append_array(tier_other)
	return result


static func get_primary_lan_ip() -> String:
	var addrs := get_local_ipv4_addresses()
	if not addrs.is_empty():
		return addrs[0]
	return "127.0.0.1"


static func get_broadcast_targets() -> Array[String]:
	var targets: Array[String] = []
	var seen: Dictionary = {}
	for addr in get_local_ipv4_addresses():
		if not is_private_lan_ipv4(addr):
			continue
		var parts := addr.split(".")
		var subnet_bcast := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
		if not seen.has(subnet_bcast):
			seen[subnet_bcast] = true
			targets.append(subnet_bcast)
	if not seen.has("255.255.255.255"):
		targets.append("255.255.255.255")
	return targets


static func parse_host_endpoint(raw_text: String, default_port: int = DEFAULT_GAME_PORT) -> Dictionary:
	var s := raw_text.strip_edges().replace("：", ":")
	if s.is_empty():
		return {
			"ok": false,
			"ip": "",
			"port": default_port,
			"error": "请输入房主 IP 地址",
		}

	var ip_str := s
	var port := default_port
	var parts := s.split(":")
	if parts.size() == 2:
		ip_str = parts[0].strip_edges()
		var port_str := parts[1].strip_edges()
		if port_str.is_empty() or not _is_ascii_digits(port_str):
			return {
				"ok": false,
				"ip": "",
				"port": default_port,
				"error": "端口格式无效",
			}
		port = port_str.to_int()
	elif parts.size() > 2:
		return {
			"ok": false,
			"ip": "",
			"port": default_port,
			"error": "地址格式无效，请使用 IP 或 IP:端口",
		}

	if not is_valid_ipv4(ip_str):
		return {
			"ok": false,
			"ip": "",
			"port": default_port,
			"error": "无效的 IPv4 地址",
		}

	if port < 1 or port > 65535:
		return {
			"ok": false,
			"ip": "",
			"port": default_port,
			"error": "端口范围必须为 1-65535",
		}

	return {
		"ok": true,
		"ip": ip_str,
		"port": port,
		"error": "",
	}


static func sanitize_nickname(raw: String, fallback: String = "台球手", max_len: int = 12) -> String:
	var trimmed := raw.strip_edges()
	var chars := PackedStringArray()
	var limit := maxi(1, max_len)

	for i in range(trimmed.length()):
		var cp := trimmed.unicode_at(i)
		if not _is_allowed_nickname_codepoint(cp):
			continue
		chars.append(trimmed.substr(i, 1))
		if chars.size() >= limit:
			break

	var cleaned := "".join(chars).strip_edges()
	if cleaned.is_empty():
		return fallback
	return cleaned


static func clamp_aim_assist_level(level: int) -> int:
	return clampi(level, 0, 3)


static func get_aim_assist_label(level: int) -> String:
	match clamp_aim_assist_level(level):
		0:
			return "简洁实战"
		1:
			return "教学详解"
		2:
			return "基础瞄准"
		3:
			return "关闭"
		_:
			return "简洁实战"


static func format_room_rules_short(aim_level: int, allow_top_down: bool) -> String:
	var clamped := clamp_aim_assist_level(aim_level)
	var aim_text := "关闭辅助" if clamped == 3 else get_aim_assist_label(clamped)
	var td_text := "允许俯视" if allow_top_down else "禁俯视"
	return "%s · %s" % [aim_text, td_text]


static func _is_ascii_digits(s: String) -> bool:
	if s.is_empty():
		return false
	for i in range(s.length()):
		var cp := s.unicode_at(i)
		if cp < 0x30 or cp > 0x39:
			return false
	return true


static func _is_allowed_nickname_codepoint(cp: int) -> bool:
	# Reject ASCII and C1 control characters.
	if cp < 0x20 or cp == 0x7F or (cp >= 0x80 and cp <= 0x9F):
		return false
	# Reject zero-width joiners, directional marks, variation selectors, keycap combiner.
	if (cp >= 0x200B and cp <= 0x200F) or cp == 0x20E3 or (cp >= 0xFE00 and cp <= 0xFE0F):
		return false
	# Reject supplementary planes (all modern Emoji blocks >= 0x1F000 and beyond).
	if cp >= 0x1F000:
		return false
	# Allow explicitly vetted NotoSansSC symbols.
	if SAFE_SYMBOL_CODEPOINTS.has(cp):
		return true
	# Reject miscellaneous technical / dingbats / pictographic symbol ranges.
	if (cp >= 0x2300 and cp <= 0x23FF) or (cp >= 0x2600 and cp <= 0x27BF) or (cp >= 0x2B00 and cp <= 0x2BFF):
		return false
	return true
