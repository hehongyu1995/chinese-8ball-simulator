class_name SimBridge
extends RefCounted

## Typed GDScript facade over the native C++ `BilliardsEngine` GDExtension.

var _engine: RefCounted = null
var geometry: Dictionary = {}
var default_config: Dictionary = {}
var default_table_spec: Dictionary = {}
var active_table_spec: Dictionary = {}
var active_physics_config: Dictionary = {}
var active_physics_profile: Dictionary = {}
var physics_revision_seq: int = 0
var last_error: String = ""

var realtime_aim_preview_count: int = 0
var ai_preview_count: int = 0
var analysis_preview_count: int = 0
var general_preview_count: int = 0


func reset_preview_counts() -> void:
	realtime_aim_preview_count = 0
	ai_preview_count = 0
	analysis_preview_count = 0
	general_preview_count = 0


func initialize() -> bool:
	last_error = ""
	if not ClassDB.class_exists(&"BilliardsEngine"):
		last_error = "GDExtension class 'BilliardsEngine' not registered. Run `make gdext` and check res://bin/billiards.gdextension."
		push_error(last_error)
		return false

	var inst: Variant = ClassDB.instantiate(&"BilliardsEngine")
	if not (inst is RefCounted):
		last_error = "Failed to instantiate BilliardsEngine."
		push_error(last_error)
		return false

	_engine = inst as RefCounted
	geometry = _parse_dict(_engine.call(&"get_table_geometry_json"))
	default_config = _parse_dict(_engine.call(&"get_default_config_json"))
	default_table_spec = _parse_dict(_engine.call(&"get_default_table_spec_json"))
	if geometry.is_empty():
		last_error = "BilliardsEngine returned empty table geometry."
		push_error(last_error)
		return false
	active_table_spec = default_table_spec.duplicate(true)
	active_physics_config = default_config.duplicate(true)
	active_physics_profile = MatchPhysicsProfile.build_standard(default_table_spec, default_config)
	physics_revision_seq = 0
	return true


func is_ready() -> bool:
	return _engine != null


func get_version() -> String:
	if _engine == null:
		return ""
	return str(_engine.call(&"get_version"))


func get_table_geometry() -> Dictionary:
	if geometry.is_empty() and _engine != null:
		geometry = _parse_dict(_engine.call(&"get_table_geometry_json"))
	return geometry


func get_default_config() -> Dictionary:
	if default_config.is_empty() and _engine != null:
		default_config = _parse_dict(_engine.call(&"get_default_config_json"))
	return default_config


func get_default_table_spec() -> Dictionary:
	if default_table_spec.is_empty() and _engine != null:
		default_table_spec = _parse_dict(_engine.call(&"get_default_table_spec_json"))
	return default_table_spec.duplicate(true)


func get_active_table_spec() -> Dictionary:
	if active_table_spec.is_empty():
		return get_default_table_spec()
	return active_table_spec.duplicate(true)


func get_active_physics_config() -> Dictionary:
	if active_physics_config.is_empty():
		return get_default_config().duplicate(true)
	return active_physics_config.duplicate(true)


func get_active_physics_profile() -> Dictionary:
	return active_physics_profile.duplicate(true)


func set_config(cfg: Dictionary) -> bool:
	if _engine == null:
		return false
	var json_str := JSON.stringify(cfg)
	var ok := bool(_engine.call(&"set_config_json", json_str))
	if ok:
		active_physics_config = cfg.duplicate(true)
	return ok


func set_table_spec(spec: Dictionary) -> bool:
	if _engine == null or spec.is_empty():
		return false
	var json_str := JSON.stringify(spec)
	var ok := bool(_engine.call(&"set_table_spec_json", json_str))
	if not ok:
		last_error = "set_table_spec_json rejected table_spec"
		return false
	var updated_geom := _parse_dict(_engine.call(&"get_table_geometry_json"))
	if updated_geom.is_empty():
		last_error = "Failed to refresh table geometry after set_table_spec"
		return false
	geometry = updated_geom
	active_table_spec = spec.duplicate(true)
	return true


func apply_physics_profile(profile: Dictionary) -> Dictionary:
	if _engine == null:
		last_error = "engine_not_initialized"
		return {
			"ok": false,
			"error": last_error,
			"geometry": geometry,
			"profile": active_physics_profile,
			"revision_seq": physics_revision_seq,
		}
	if profile.is_empty() or (profile.has("ok") and not bool(profile.get("ok", true))):
		last_error = str(profile.get("error", "invalid_physics_profile"))
		if last_error.is_empty():
			last_error = "invalid_physics_profile"
		return {
			"ok": false,
			"error": last_error,
			"geometry": geometry,
			"profile": active_physics_profile,
			"revision_seq": physics_revision_seq,
		}
	var new_spec_var: Variant = profile.get("table_spec", null)
	var new_cfg_var: Variant = profile.get("physics_config", null)
	if not (new_spec_var is Dictionary) or (new_spec_var as Dictionary).is_empty() \
			or not (new_cfg_var is Dictionary) or (new_cfg_var as Dictionary).is_empty():
		last_error = "profile_missing_table_spec_or_physics_config"
		return {
			"ok": false,
			"error": last_error,
			"geometry": geometry,
			"profile": active_physics_profile,
			"revision_seq": physics_revision_seq,
		}

	var prev_spec := active_table_spec.duplicate(true)
	if prev_spec.is_empty():
		prev_spec = default_table_spec.duplicate(true)
	var prev_cfg := active_physics_config.duplicate(true)
	if prev_cfg.is_empty():
		prev_cfg = default_config.duplicate(true)
	var prev_geom := geometry.duplicate(true)
	var prev_profile := active_physics_profile.duplicate(true)

	var new_spec: Dictionary = new_spec_var
	var new_cfg: Dictionary = new_cfg_var

	if not set_table_spec(new_spec):
		_engine.call(&"set_table_spec_json", JSON.stringify(prev_spec))
		var restored_geom_1 := _parse_dict(_engine.call(&"get_table_geometry_json"))
		geometry = restored_geom_1 if not restored_geom_1.is_empty() else prev_geom
		active_table_spec = prev_spec
		active_physics_config = prev_cfg
		active_physics_profile = prev_profile
		last_error = "set_table_spec_failed"
		return {
			"ok": false,
			"error": last_error,
			"geometry": geometry,
			"profile": active_physics_profile,
			"revision_seq": physics_revision_seq,
		}

	if not set_config(new_cfg):
		_engine.call(&"set_table_spec_json", JSON.stringify(prev_spec))
		_engine.call(&"set_config_json", JSON.stringify(prev_cfg))
		var restored_geom_2 := _parse_dict(_engine.call(&"get_table_geometry_json"))
		geometry = restored_geom_2 if not restored_geom_2.is_empty() else prev_geom
		active_table_spec = prev_spec
		active_physics_config = prev_cfg
		active_physics_profile = prev_profile
		last_error = "set_config_failed"
		return {
			"ok": false,
			"error": last_error,
			"geometry": geometry,
			"profile": active_physics_profile,
			"revision_seq": physics_revision_seq,
		}

	active_physics_profile = profile.duplicate(true)
	physics_revision_seq += 1
	last_error = ""
	return {
		"ok": true,
		"error": "",
		"geometry": geometry,
		"profile": active_physics_profile,
		"revision_seq": physics_revision_seq,
	}


func get_rack_state(preset_name: String) -> Dictionary:
	if _engine == null:
		return {}
	return _parse_dict(_engine.call(&"get_rack_state_json", preset_name))


func is_valid_ball_placement(state: Dictionary, ball_id: int, x: float, z: float) -> bool:
	if _engine == null:
		return false
	var state_json := JSON.stringify(state)
	return bool(_engine.call(&"is_valid_ball_placement", state_json, ball_id, x, z))


func simulate_shot(state: Dictionary, shot_input: Dictionary) -> Dictionary:
	if _engine == null:
		return {"error": "engine not initialized"}
	var res := _parse_dict(_engine.call(&"simulate_shot_json", JSON.stringify(state), JSON.stringify(shot_input)))
	if res.has("error"):
		last_error = str(res["error"])
		push_error("simulate_shot error: " + last_error)
	return res


func get_last_shot_duration() -> float:
	if _engine == null:
		return 0.0
	return float(_engine.call(&"get_last_shot_duration"))


func sample_last_shot(time_sec: float) -> Dictionary:
	if _engine == null:
		return {}
	return _parse_dict(_engine.call(&"sample_last_shot_json", time_sec))


func preview_shot(
	state: Dictionary,
	shot_input: Dictionary,
	max_time_sec: float = 2.0,
	caller_tag: String = "general"
) -> Dictionary:
	if _engine == null:
		return {}
	match caller_tag:
		"realtime_aim":
			realtime_aim_preview_count += 1
		"ai":
			ai_preview_count += 1
		"analysis":
			analysis_preview_count += 1
		_:
			general_preview_count += 1
	return _parse_dict(_engine.call(&"preview_shot_json", JSON.stringify(state), JSON.stringify(shot_input), max_time_sec))


func compute_cue_clearance(state: Dictionary, shot_input: Dictionary) -> Dictionary:
	if _engine == null:
		return {}
	return _parse_dict(_engine.call(&"compute_cue_clearance_json", JSON.stringify(state), JSON.stringify(shot_input)))


func install_crash_logger(log_path: String) -> bool:
	if _engine == null or not _engine.has_method(&"install_crash_logger"):
		return false
	return bool(_engine.call(&"install_crash_logger", log_path))


func get_ball_radius() -> float:
	return float(geometry.get("ball_radius", 0.028575))


func _parse_dict(raw: Variant) -> Dictionary:
	if not (raw is String):
		return {}
	var text := raw as String
	if text.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed as Dictionary
	last_error = "Invalid JSON from BilliardsEngine: " + text.substr(0, 120)
	push_error(last_error)
	return {}
