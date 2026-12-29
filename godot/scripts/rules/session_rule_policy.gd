class_name SessionRulePolicy
extends RefCounted

## Unified rule-policy contract governing allowed aim assist modes, camera
## restrictions, equipment lockouts, sandbox availability, and persistence
## across Free Play, Academy, Tour Stations, Custom PVE, LAN PVP, and Sandbox.
##
## Always validates aim assist using explicit String whitelists — never integer
## enum comparisons.

const ALL_AIM_MODES: Array[String] = [
	"geometric_pro",
	"sight_line",
	"pro_none",
	"physics_lab",
]

const COMPETITIVE_AIM_MODES: Array[String] = [
	"geometric_pro",
	"sight_line",
	"pro_none",
]

const HARDCORE_AIM_MODES: Array[String] = [
	"sight_line",
	"pro_none",
]


static func for_free_play() -> Dictionary:
	return _build_policy(
		"free_play",
		ALL_AIM_MODES,
		"geometric_pro",
		true,
		true,
		true,
		true,
		true,
		true,
		true,
		""
	)


static func for_academy(mastery_trial: bool = false) -> Dictionary:
	if mastery_trial:
		return _build_policy(
			"academy_mastery_trial",
			COMPETITIVE_AIM_MODES,
			"geometric_pro",
			true,
			false,
			false,
			false,
			false,
			false,
			false,
			"xingpai_pro",
			false,
			false
		)
	return _build_policy(
		"academy",
		ALL_AIM_MODES,
		"physics_lab",
		true,
		true,
		true,
		true,
		true,
		true,
		false,
		"",
		false,
		false
	)


static func for_tour_station(station: Dictionary) -> Dictionary:
	var station_id := str(station.get("id", "unknown"))
	var raw_allowed: Variant = station.get("allowed_aim_modes", COMPETITIVE_AIM_MODES)
	var sanitized := _sanitize_aim_modes(raw_allowed, COMPETITIVE_AIM_MODES, false)
	var req_default := str(station.get("default_aim_mode", sanitized[0]))
	var default_mode := req_default if sanitized.has(req_default) else sanitized[0]
	var allow_top_down := bool(station.get("allow_top_down", true))
	var table_id := str(station.get("table_id", "xingpai_pro"))
	var allow_realistic := bool(station.get("allow_realistic_stroke", true))
	var allow_miscue := bool(station.get("allow_miscue", true))
	return _build_policy(
		"tour_station:%s" % station_id,
		sanitized,
		default_mode,
		allow_top_down,
		false,
		true,
		false,
		true,
		false,
		false,
		table_id,
		allow_realistic,
		allow_miscue
	)


static func for_custom_pve(table_id: String = "", allow_top_down: bool = true) -> Dictionary:
	return _build_policy(
		"custom_pve",
		COMPETITIVE_AIM_MODES,
		"geometric_pro",
		allow_top_down,
		false,
		true,
		false,
		true,
		false,
		false,
		table_id
	)


static func for_lan_pvp(
	aim_mode: String,
	allow_top_down: bool,
	table_id: String,
	allow_custom_cue: bool
) -> Dictionary:
	var valid_mode := aim_mode if ALL_AIM_MODES.has(aim_mode) else "geometric_pro"
	var single_list: Array[String] = [valid_mode]
	return _build_policy(
		"lan_pvp",
		single_list,
		valid_mode,
		allow_top_down,
		false,
		allow_custom_cue,
		false,
		false,
		valid_mode == "physics_lab",
		false,
		table_id
	)


static func for_sandbox(initial_mode: String = "geometric_pro") -> Dictionary:
	var valid_init := initial_mode if ALL_AIM_MODES.has(initial_mode) else "geometric_pro"
	var modes: Array[String] = [valid_init]
	if valid_init != "physics_lab":
		modes.append("physics_lab")
	return _build_policy(
		"sandbox",
		modes,
		valid_init,
		true,
		false,
		false,
		true,
		false,
		true,
		false,
		""
	)


static func for_ghost_practice(table_id: String = "") -> Dictionary:
	return _build_policy(
		"ghost_practice",
		ALL_AIM_MODES,
		"geometric_pro",
		true,
		false,
		true,
		true,
		true,
		true,
		false,
		table_id
	)


static func for_ghost_certified(
	table_id: String,
	ball_count: int,
	max_aim_mode: String = ""
) -> Dictionary:
	var allowed: Array[String] = COMPETITIVE_AIM_MODES
	if max_aim_mode == "pro_none":
		allowed = ["pro_none"]
	elif max_aim_mode == "sight_line" or (table_id == "vintage_nap" and ball_count >= 6):
		allowed = HARDCORE_AIM_MODES
	return _build_policy(
		"ghost_certified",
		allowed,
		allowed[0],
		true,
		false,
		false,
		false,
		true,
		false,
		false,
		table_id
	)


static func for_ghost_daily(table_id: String, allowed_aim_modes: Array = []) -> Dictionary:
	var sanitized := _sanitize_aim_modes(allowed_aim_modes, COMPETITIVE_AIM_MODES, false)
	return _build_policy(
		"ghost_daily",
		sanitized,
		sanitized[0],
		true,
		false,
		false,
		false,
		true,
		false,
		false,
		table_id
	)


static func for_neon_rush(table_id: String = "") -> Dictionary:
	return _build_policy(
		"neon_rush",
		COMPETITIVE_AIM_MODES,
		"geometric_pro",
		true,
		false,
		true,
		false,
		false,
		false,
		false,
		table_id
	)


static func is_aim_mode_allowed(policy: Dictionary, mode_id: String) -> bool:
	if mode_id.is_empty():
		return false
	var allowed := _extract_allowed_modes(policy)
	return allowed.has(mode_id)


static func normalize_aim_mode(policy: Dictionary, requested: String) -> String:
	var allowed := _extract_allowed_modes(policy)
	if allowed.is_empty():
		return "geometric_pro"
	if allowed.has(requested):
		return requested
	var def_mode := str(policy.get("default_aim_mode", ""))
	if allowed.has(def_mode):
		return def_mode
	return allowed[0]


static func next_allowed_aim_mode(policy: Dictionary, current: String) -> String:
	var allowed := _extract_allowed_modes(policy)
	if allowed.is_empty():
		return "geometric_pro"
	if allowed.size() == 1:
		return allowed[0]
	var idx := allowed.find(current)
	if idx < 0:
		return normalize_aim_mode(policy, current)
	return allowed[(idx + 1) % allowed.size()]


static func _build_policy(
	policy_id: String,
	allowed_modes: Array[String],
	default_mode: String,
	allow_top_down: bool,
	allow_equipment_change: bool,
	allow_cue_tip_change: bool,
	allow_undo: bool,
	allow_retry_sandbox: bool,
	allow_physics_lab: bool,
	persist_aim_changes: bool,
	locked_table_id: String,
	allow_realistic_stroke: bool = true,
	allow_miscue: bool = true
) -> Dictionary:
	var clean_modes := _sanitize_aim_modes(allowed_modes, COMPETITIVE_AIM_MODES, allow_physics_lab)
	var clean_default := default_mode if clean_modes.has(default_mode) else clean_modes[0]
	return {
		"policy_id": policy_id,
		"allowed_aim_modes": clean_modes,
		"default_aim_mode": clean_default,
		"allow_top_down": allow_top_down,
		"allow_equipment_change": allow_equipment_change,
		"allow_cue_tip_change": allow_cue_tip_change,
		"allow_undo": allow_undo,
		"allow_retry_sandbox": allow_retry_sandbox,
		"allow_physics_lab": allow_physics_lab,
		"persist_aim_changes": persist_aim_changes,
		"locked_table_id": locked_table_id,
		"allow_realistic_stroke": allow_realistic_stroke,
		"allow_miscue": allow_miscue,
	}


static func _sanitize_aim_modes(
	raw: Variant,
	fallback: Array[String],
	allow_physics_lab: bool
) -> Array[String]:
	var out: Array[String] = []
	if raw is Array:
		for item in (raw as Array):
			var mode_str := str(item)
			if not ALL_AIM_MODES.has(mode_str):
				continue
			if not allow_physics_lab and mode_str == "physics_lab":
				continue
			if not out.has(mode_str):
				out.append(mode_str)
	if out.is_empty():
		for fb in fallback:
			if not allow_physics_lab and fb == "physics_lab":
				continue
			if not out.has(fb):
				out.append(fb)
	if out.is_empty():
		out.append("geometric_pro")
	return out


static func _extract_allowed_modes(policy: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var raw: Variant = policy.get("allowed_aim_modes", [])
	if raw is Array:
		for item in (raw as Array):
			var mode_str := str(item)
			if ALL_AIM_MODES.has(mode_str) and not out.has(mode_str):
				out.append(mode_str)
	return out
