class_name SimBridge
extends RefCounted

## Typed GDScript facade over the native C++ `BilliardsEngine` GDExtension.

var _engine: RefCounted = null
var geometry: Dictionary = {}
var default_config: Dictionary = {}
var last_error: String = ""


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
	if geometry.is_empty():
		last_error = "BilliardsEngine returned empty table geometry."
		push_error(last_error)
		return false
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


func set_config(cfg: Dictionary) -> bool:
	if _engine == null:
		return false
	var json_str := JSON.stringify(cfg)
	return bool(_engine.call(&"set_config_json", json_str))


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


func preview_shot(state: Dictionary, shot_input: Dictionary, max_time_sec: float = 2.0) -> Dictionary:
	if _engine == null:
		return {}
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
