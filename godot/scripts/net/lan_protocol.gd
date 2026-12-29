class_name LanProtocol
extends RefCounted

## Wire framing, IPv4 LAN helpers, endpoint parsing, and zero-tofu nickname
## sanitization for Chinese 8-Ball LAN PVP multiplayer.

const PROTOCOL_VERSION := 2
const PHYSICS_REVISION := "c8b-phys-2"
const RULES_SCHEMA_VERSION := 4
const CAP_AIM_MODE_STR_V2 := "aim_mode_str_v2"
const CAP_EQUIPMENT_V1 := "equipment_v1"
const CAP_RACE_TO_V1 := "race_to_v1"
const CAP_QUICK_CHAT_V1 := "quick_chat_v1"
const CAP_PING_RTT_V1 := "ping_rtt_v1"
const REQUIRED_CAPABILITIES: Array[String] = [
	CAP_AIM_MODE_STR_V2,
	CAP_EQUIPMENT_V1,
	CAP_RACE_TO_V1,
]
const OPTIONAL_CAPABILITIES: Array[String] = [
	CAP_QUICK_CHAT_V1,
	CAP_PING_RTT_V1,
]
const SUPPORTED_CAPABILITIES: Array[String] = [
	CAP_AIM_MODE_STR_V2,
	CAP_EQUIPMENT_V1,
	CAP_RACE_TO_V1,
	CAP_QUICK_CHAT_V1,
	CAP_PING_RTT_V1,
]
const RTT_QUALITY_EXCELLENT_MAX_MS := 35
const RTT_QUALITY_GOOD_MAX_MS := 90
const RTT_QUALITY_FAIR_MAX_MS := 180
const QUICK_CHAT_PRESETS: Array[Dictionary] = [
	{"id": "nice_shot", "text": "好球！这杆稳", "tone": "praise"},
	{"id": "god_shape", "text": "神仙走位！", "tone": "praise"},
	{"id": "respect", "text": "承让了兄弟", "tone": "respect"},
	{"id": "give_chance", "text": "留口饭吃啊！", "tone": "banter"},
	{"id": "no_way", "text": "这也能进？！", "tone": "shock"},
	{"id": "watch_bank", "text": "看我一库翻袋", "tone": "taunt"},
	{"id": "stay_calm", "text": "稳住，不慌", "tone": "focus"},
	{"id": "rematch", "text": "再来一局！", "tone": "respect"},
]
const DEFAULT_RACE_TO := 1
const VALID_RACE_TO: Array[int] = [1, 2, 3, 5]
const VALID_AIM_MODES: Array[String] = ["geometric_pro", "sight_line", "pro_none", "physics_lab"]
const AIM_MODE_LABELS := {
	"geometric_pro": "实战短线",
	"sight_line": "老炮准星",
	"pro_none": "职业盲打",
	"physics_lab": "物理透视",
}
const DEFAULT_TABLE_MODEL := "xingpai_pro"
const DEFAULT_CUE_MODEL := "maple_classic"
const DEFAULT_TIP_MODEL := "tip_medium"
const VALID_TABLE_MODELS: Array[String] = ["club_casual", "xingpai_pro", "joy_fast", "vintage_nap"]
const VALID_CUE_MODELS: Array[String] = ["maple_classic", "ash_snooker", "carbon_ld", "heavy_power"]
const VALID_TIP_MODELS: Array[String] = ["tip_soft", "tip_medium", "tip_hard"]
const TABLE_MODEL_LABELS := {
	"club_casual": "街边休闲厅",
	"xingpai_pro": "星牌标准赛台",
	"joy_fast": "大师快呢赛台",
	"vintage_nap": "复古绒呢紧袋馆",
}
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
		var parser := JSON.new()
		if parser.parse(json_text) != OK or not (parser.data is Dictionary):
			return {
				"frames": frames,
				"remaining": PackedByteArray(),
				"error": "malformed json frame",
			}

		var dict := parser.data as Dictionary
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


static func sanitize_player_title(raw: Variant, max_len: int = 16) -> String:
	if not (raw is String):
		return ""
	return sanitize_nickname(str(raw), "", max_len)


static func make_hello(
	player_name: String,
	player_title: String = "",
	physics_rev: String = PHYSICS_REVISION,
	rules_schema: int = RULES_SCHEMA_VERSION,
	caps: Array = SUPPORTED_CAPABILITIES
) -> Dictionary:
	return {
		"proto": PROTOCOL_VERSION,
		"protocol_version": PROTOCOL_VERSION,
		"name": sanitize_nickname(player_name, "台球手", 12),
		"player_title": sanitize_player_title(player_title),
		"physics_revision": physics_rev,
		"rules_schema_version": rules_schema,
		"supported_capabilities": normalize_capabilities(caps),
	}


static func validate_network_aim_mode(raw: Variant) -> String:
	if not (raw is String):
		return ""
	var s := raw as String
	if VALID_AIM_MODES.has(s):
		return s
	return ""


static func get_aim_mode_label(mode_id: String) -> String:
	return str(AIM_MODE_LABELS.get(mode_id, ""))


static func aim_level_to_mode(level: int) -> String:
	if level >= 0 and level < VALID_AIM_MODES.size():
		return VALID_AIM_MODES[level]
	return ""


static func aim_mode_to_level(mode_id: String) -> int:
	return VALID_AIM_MODES.find(mode_id)


static func clamp_aim_assist_level(level: int) -> int:
	return clampi(level, 0, 3)


static func get_aim_assist_label(level: int) -> String:
	match clamp_aim_assist_level(level):
		0:
			return "实战短线"
		1:
			return "老炮准星"
		2:
			return "职业盲打"
		3:
			return "物理透视"
		_:
			return "实战短线"


static func validate_network_table_model(raw: Variant) -> String:
	if not (raw is String):
		return ""
	var s := raw as String
	if VALID_TABLE_MODELS.has(s):
		return s
	return ""


static func validate_network_cue_model(raw: Variant) -> String:
	if not (raw is String):
		return ""
	var s := raw as String
	if VALID_CUE_MODELS.has(s):
		return s
	return ""


static func validate_network_tip_model(raw: Variant) -> String:
	if not (raw is String):
		return ""
	var s := raw as String
	if VALID_TIP_MODELS.has(s):
		return s
	return ""


static func get_table_model_label(table_id: String) -> String:
	return str(TABLE_MODEL_LABELS.get(table_id, ""))


static func validate_network_race_to(raw: Variant) -> int:
	var t := typeof(raw)
	if t == TYPE_INT:
		var vi := int(raw)
		return vi if VALID_RACE_TO.has(vi) else -1
	if t == TYPE_FLOAT:
		var vf := float(raw)
		if not is_finite(vf):
			return -1
		var vi := int(vf)
		if not is_equal_approx(vf, float(vi)):
			return -1
		return vi if VALID_RACE_TO.has(vi) else -1
	return -1


static func format_race_to_label(race_to: int) -> String:
	if race_to <= 1:
		return "单局"
	return "抢%d局" % race_to


static func format_room_rules_short(
	aim_mode_or_level: Variant,
	allow_top_down: bool,
	table_model_id: String = "",
	allow_custom_cue: bool = true,
	race_to: int = DEFAULT_RACE_TO
) -> String:
	var aim_text := "未知规则"
	if aim_mode_or_level is String:
		var valid_mode := validate_network_aim_mode(aim_mode_or_level)
		if not valid_mode.is_empty():
			aim_text = get_aim_mode_label(valid_mode)
	elif typeof(aim_mode_or_level) == TYPE_INT or typeof(aim_mode_or_level) == TYPE_FLOAT:
		aim_text = get_aim_assist_label(int(aim_mode_or_level))
	var td_text := "允许俯视" if allow_top_down else "禁俯视"
	var parts: Array[String] = []
	if not table_model_id.is_empty():
		var valid_table := validate_network_table_model(table_model_id)
		parts.append(get_table_model_label(valid_table) if not valid_table.is_empty() else "未知球台")
	parts.append(aim_text)
	parts.append(td_text)
	if not allow_custom_cue:
		parts.append("统一标准杆")
	if race_to > 1:
		parts.append(format_race_to_label(race_to))
	return " · ".join(parts)


static func normalize_capabilities(raw_caps: Array) -> Array[String]:
	var seen: Dictionary = {}
	var out: Array[String] = []
	for item in raw_caps:
		if item is String:
			var s := (item as String).strip_edges()
			if not s.is_empty() and not seen.has(s):
				seen[s] = true
				out.append(s)
	out.sort()
	return out


static func build_canonical_rules(
	aim_assist_mode: String,
	allow_top_down: bool,
	physics_rev: String = PHYSICS_REVISION,
	rules_schema: int = RULES_SCHEMA_VERSION,
	req_caps: Array = REQUIRED_CAPABILITIES,
	table_model_id: String = DEFAULT_TABLE_MODEL,
	allow_custom_cue: bool = true,
	race_to: int = DEFAULT_RACE_TO,
	alternate_break: bool = true
) -> Dictionary:
	return {
		"physics_revision": physics_rev,
		"rules_schema_version": rules_schema,
		"required_capabilities": normalize_capabilities(req_caps),
		"aim_assist_mode": aim_assist_mode,
		"allow_top_down": allow_top_down,
		"table_model_id": table_model_id,
		"allow_custom_cue": allow_custom_cue,
		"race_to": race_to,
		"alternate_break": alternate_break,
	}


static func compute_profile_hash(rules: Dictionary) -> String:
	var phys := str(rules.get("physics_revision", ""))
	var schema := int(rules.get("rules_schema_version", -1))
	var raw_caps_var: Variant = rules.get("required_capabilities", [])
	var caps: Array[String] = []
	if raw_caps_var is Array:
		caps = normalize_capabilities(raw_caps_var as Array)
	var aim_mode := str(rules.get("aim_assist_mode", ""))
	var allow_td := bool(rules.get("allow_top_down", false))
	var table_id := str(rules.get("table_model_id", ""))
	var allow_cue := bool(rules.get("allow_custom_cue", true))
	var race_to := int(rules.get("race_to", DEFAULT_RACE_TO))
	var alt_break := bool(rules.get("alternate_break", true))
	var canonical_str := "physics_revision=%s|rules_schema_version=%d|required_capabilities=%s|aim_assist_mode=%s|allow_top_down=%s|table_model_id=%s|allow_custom_cue=%s|race_to=%d|alternate_break=%s" % [
		phys,
		schema,
		",".join(caps),
		aim_mode,
		"true" if allow_td else "false",
		table_id,
		"true" if allow_cue else "false",
		race_to,
		"true" if alt_break else "false",
	]
	return canonical_str.sha256_text().substr(0, 16)


static func validate_rules_snapshot(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {"ok": false, "error": "规则快照不是字典结构", "rules": {}, "profile_hash": ""}
	var d := raw as Dictionary

	var phys_var: Variant = d.get("physics_revision", null)
	if not (phys_var is String) or str(phys_var) != PHYSICS_REVISION:
		return {"ok": false, "error": "物理版本不匹配", "rules": {}, "profile_hash": ""}

	if not d.has("rules_schema_version"):
		return {"ok": false, "error": "缺少规则架构版本", "rules": {}, "profile_hash": ""}
	var schema_var: Variant = d["rules_schema_version"]
	if typeof(schema_var) != TYPE_INT and typeof(schema_var) != TYPE_FLOAT:
		return {"ok": false, "error": "规则架构版本格式无效", "rules": {}, "profile_hash": ""}
	var schema_f := float(schema_var)
	var schema_i := int(schema_f)
	if not is_equal_approx(schema_f, float(schema_i)) or schema_i != RULES_SCHEMA_VERSION:
		return {"ok": false, "error": "规则架构版本不匹配", "rules": {}, "profile_hash": ""}

	var aim_mode := validate_network_aim_mode(d.get("aim_assist_mode", null))
	if aim_mode.is_empty():
		return {"ok": false, "error": "未知的辅助瞄准模式", "rules": {}, "profile_hash": ""}

	if not d.has("allow_top_down") or typeof(d["allow_top_down"]) != TYPE_BOOL:
		return {"ok": false, "error": "缺少或无效的俯视规则字段", "rules": {}, "profile_hash": ""}
	var allow_td := bool(d["allow_top_down"])

	var table_id := validate_network_table_model(d.get("table_model_id", null))
	if table_id.is_empty():
		return {"ok": false, "error": "未知的球台型号", "rules": {}, "profile_hash": ""}

	if not d.has("allow_custom_cue") or typeof(d["allow_custom_cue"]) != TYPE_BOOL:
		return {"ok": false, "error": "缺少或无效的球杆规则字段", "rules": {}, "profile_hash": ""}
	var allow_cue := bool(d["allow_custom_cue"])

	if not d.has("race_to"):
		return {"ok": false, "error": "缺少赛制局数字段", "rules": {}, "profile_hash": ""}
	var race_to := validate_network_race_to(d["race_to"])
	if race_to < 0:
		return {"ok": false, "error": "无效的赛制局数", "rules": {}, "profile_hash": ""}

	if not d.has("alternate_break") or typeof(d["alternate_break"]) != TYPE_BOOL:
		return {"ok": false, "error": "缺少或无效的轮流开球字段", "rules": {}, "profile_hash": ""}
	var alt_break := bool(d["alternate_break"])

	if not d.has("required_capabilities") or not (d["required_capabilities"] is Array):
		return {"ok": false, "error": "缺少或无效的必需能力列表", "rules": {}, "profile_hash": ""}
	var raw_caps := d["required_capabilities"] as Array
	for item in raw_caps:
		if not (item is String) or not SUPPORTED_CAPABILITIES.has(str(item)):
			return {"ok": false, "error": "包含不支持的联机能力：%s" % str(item), "rules": {}, "profile_hash": ""}
	var canonical := build_canonical_rules(aim_mode, allow_td, str(phys_var), schema_i, raw_caps, table_id, allow_cue, race_to, alt_break)
	var expected_hash := compute_profile_hash(canonical)

	if d.has("profile_hash"):
		var ph_var: Variant = d["profile_hash"]
		if not (ph_var is String) or str(ph_var) != expected_hash:
			return {"ok": false, "error": "规则配置哈希不一致", "rules": {}, "profile_hash": ""}

	return {
		"ok": true,
		"error": "",
		"rules": canonical,
		"profile_hash": expected_hash,
	}


static func get_quick_chat_presets() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry in QUICK_CHAT_PRESETS:
		out.append(entry.duplicate(true))
	return out


static func get_quick_chat_preset(preset_id: Variant) -> Dictionary:
	if not (preset_id is String):
		return {}
	var target := (preset_id as String).strip_edges()
	if target.is_empty():
		return {}
	for entry in QUICK_CHAT_PRESETS:
		if str(entry.get("id", "")) == target:
			return entry.duplicate(true)
	return {}


static func is_valid_quick_chat_id(preset_id: Variant) -> bool:
	return not get_quick_chat_preset(preset_id).is_empty()


static func make_quick_chat_payload(preset_id: String, client_ms: int = -1) -> Dictionary:
	var preset := get_quick_chat_preset(preset_id)
	if preset.is_empty():
		return {}
	var ts_ms := client_ms if client_ms >= 0 else Time.get_ticks_msec()
	return {
		"preset_id": str(preset["id"]),
		"client_ms": maxi(0, ts_ms),
	}


static func encode_quick_chat(preset_id: String, client_ms: int = -1) -> PackedByteArray:
	var payload := make_quick_chat_payload(preset_id, client_ms)
	if payload.is_empty():
		return PackedByteArray()
	return encode_message("quick_chat", payload)


static func validate_quick_chat_payload(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {"ok": false, "error": "quick_chat payload must be a dictionary"}
	var d := raw as Dictionary
	var pid_var: Variant = d.get("preset_id", null)
	if not (pid_var is String):
		return {"ok": false, "error": "missing or invalid preset_id"}
	var preset := get_quick_chat_preset(pid_var)
	if preset.is_empty():
		return {"ok": false, "error": "unknown quick_chat preset_id"}
	var client_ms := 0
	if d.has("client_ms"):
		var ms_parsed := _parse_non_negative_int(d["client_ms"])
		if ms_parsed >= 0:
			client_ms = ms_parsed
	# Always resolve text & tone strictly from local whitelist, ignoring any wire text.
	return {
		"ok": true,
		"error": "",
		"preset_id": str(preset["id"]),
		"text": str(preset["text"]),
		"tone": str(preset["tone"]),
		"client_ms": client_ms,
	}


static func make_rtt_ping_payload(seq: int, client_ms: int = -1) -> Dictionary:
	if seq < 1:
		return {}
	var ts_ms := client_ms if client_ms >= 0 else Time.get_ticks_msec()
	return {
		"seq": seq,
		"client_ms": maxi(0, ts_ms),
	}


static func encode_rtt_ping(seq: int, client_ms: int = -1) -> PackedByteArray:
	var payload := make_rtt_ping_payload(seq, client_ms)
	if payload.is_empty():
		return PackedByteArray()
	return encode_message("rtt_ping", payload)


static func validate_rtt_ping_payload(raw: Variant) -> Dictionary:
	return _validate_rtt_probe_payload(raw)


static func make_rtt_pong_payload(seq: int, client_ms: int) -> Dictionary:
	if seq < 1 or client_ms < 0:
		return {}
	return {
		"seq": seq,
		"client_ms": client_ms,
	}


static func encode_rtt_pong(seq: int, client_ms: int) -> PackedByteArray:
	var payload := make_rtt_pong_payload(seq, client_ms)
	if payload.is_empty():
		return PackedByteArray()
	return encode_message("rtt_pong", payload)


static func validate_rtt_pong_payload(raw: Variant) -> Dictionary:
	return _validate_rtt_probe_payload(raw)


static func classify_connection_quality(p_rtt_ms: int) -> String:
	if p_rtt_ms < 0:
		return "poor"
	if p_rtt_ms < RTT_QUALITY_EXCELLENT_MAX_MS:
		return "excellent"
	if p_rtt_ms < RTT_QUALITY_GOOD_MAX_MS:
		return "good"
	if p_rtt_ms < RTT_QUALITY_FAIR_MAX_MS:
		return "fair"
	return "poor"


static func _validate_rtt_probe_payload(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {"ok": false, "error": "rtt payload must be a dictionary"}
	var d := raw as Dictionary
	var seq := _parse_non_negative_int(d.get("seq", null))
	if seq < 1:
		return {"ok": false, "error": "invalid rtt seq"}
	var client_ms := _parse_non_negative_int(d.get("client_ms", null))
	if client_ms < 0:
		return {"ok": false, "error": "invalid rtt client_ms"}
	return {
		"ok": true,
		"error": "",
		"seq": seq,
		"client_ms": client_ms,
	}


static func _parse_non_negative_int(raw: Variant) -> int:
	var t := typeof(raw)
	if t == TYPE_INT:
		var vi := int(raw)
		return vi if vi >= 0 else -1
	if t == TYPE_FLOAT:
		var vf := float(raw)
		if not is_finite(vf) or vf < 0.0:
			return -1
		var vi := int(vf)
		if not is_equal_approx(vf, float(vi)):
			return -1
		return vi
	return -1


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
