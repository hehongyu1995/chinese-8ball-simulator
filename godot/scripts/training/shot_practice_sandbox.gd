class_name ShotPracticeSandbox
extends RefCounted

## Lifecycle-isolated "Retry This Shot" practice sandbox state machine.
## Preserves original match snapshot independently from pre-shot replay state,
## guards async callbacks with monotonic session_id/generation tokens,
## and never mutates match statistics or ProgressStore.

const MASTERY_STREAK := 3

var session_id: int = 0
var generation: int = 0
var active: bool = false

var _pre_shot_state: Dictionary = {}
var _pre_shot_input: Dictionary = {}
var _target_ball_id: int = -1
var _analysis_record: Dictionary = {}
var _suspended_snapshot: Dictionary = {}

var attempts: int = 0
var consecutive_hits: int = 0
var mastered: bool = false
var sandbox_aim_mode: String = AimAssist.MODE_GEOMETRIC_PRO
var _base_aim_mode: String = AimAssist.MODE_GEOMETRIC_PRO


func make_token() -> Dictionary:
	return {
		"session_id": session_id,
		"generation": generation,
		"in_sandbox": active,
	}


func invalidate_tokens() -> Dictionary:
	generation += 1
	return make_token()


func is_token_valid(token: Dictionary) -> bool:
	if token.is_empty():
		return false
	return (
		int(token.get("session_id", -1)) == session_id
		and int(token.get("generation", -1)) == generation
		and bool(token.get("in_sandbox", not active)) == active
	)


func can_enter(is_in_lan_match: bool, is_settled_stable: bool, analysis_record: Dictionary) -> bool:
	if is_in_lan_match or not is_settled_stable or analysis_record.is_empty():
		return false
	var pre_state: Variant = analysis_record.get("pre_shot_state", null)
	if not (pre_state is Dictionary):
		return false
	var state_dict := pre_state as Dictionary
	var balls: Variant = state_dict.get("balls", null)
	return (balls is Array) and not (balls as Array).is_empty()


func enter(
	analysis_record: Dictionary,
	suspended_snapshot: Dictionary,
	initial_aim_mode: String
) -> Dictionary:
	if analysis_record.is_empty():
		return {"ok": false, "error": "empty_analysis_record"}
	var pre_state_var: Variant = analysis_record.get("pre_shot_state", null)
	if not (pre_state_var is Dictionary):
		return {"ok": false, "error": "missing_pre_shot_state"}
	var pre_state_dict := pre_state_var as Dictionary
	var balls_var: Variant = pre_state_dict.get("balls", null)
	if not (balls_var is Array) or (balls_var as Array).is_empty():
		return {"ok": false, "error": "empty_pre_shot_balls"}

	session_id += 1
	generation += 1
	active = true

	_analysis_record = analysis_record.duplicate(true)
	_pre_shot_state = pre_state_dict.duplicate(true)
	_pre_shot_input = _extract_pre_shot_input(analysis_record).duplicate(true)
	_suspended_snapshot = suspended_snapshot.duplicate(true)

	var tgt := int(analysis_record.get("target_ball_id", -1))
	if tgt <= 0:
		tgt = int(analysis_record.get("first_contact_ball_id", -1))
	if tgt <= 0:
		tgt = int(analysis_record.get("geometric_hit_ball_id", -1))
	_target_ball_id = tgt if tgt > 0 else -1

	attempts = 0
	consecutive_hits = 0
	mastered = false

	var resolved_mode := initial_aim_mode if AimAssist.is_valid_mode_id(initial_aim_mode) else AimAssist.MODE_GEOMETRIC_PRO
	sandbox_aim_mode = resolved_mode
	_base_aim_mode = resolved_mode if resolved_mode != AimAssist.MODE_PHYSICS_LAB else AimAssist.MODE_GEOMETRIC_PRO

	return {
		"ok": true,
		"pre_shot_state": _pre_shot_state.duplicate(true),
		"pre_shot_input": _pre_shot_input.duplicate(true),
		"aim_mode": sandbox_aim_mode,
		"target_ball_id": _target_ball_id,
		"token": make_token(),
	}


func reset_attempt() -> Dictionary:
	if not active:
		return {"ok": false, "error": "sandbox_not_active"}
	generation += 1
	return {
		"ok": true,
		"pre_shot_state": _pre_shot_state.duplicate(true),
		"pre_shot_input": _pre_shot_input.duplicate(true),
		"aim_mode": sandbox_aim_mode,
		"target_ball_id": _target_ball_id,
		"token": make_token(),
	}


func evaluate_sandbox_shot(shot_summary: Dictionary) -> Dictionary:
	var cue_id := int(_pre_shot_input.get("cue_ball_id", 0))
	var scratched := false
	var pocketed_objects: Array[int] = []

	var events_raw: Variant = shot_summary.get("events", [])
	if events_raw is Array:
		for ev_var in events_raw as Array:
			if not (ev_var is Dictionary):
				continue
			var ev := ev_var as Dictionary
			if str(ev.get("type", "")) != "ball_pocketed":
				continue
			var bid := int(ev.get("ball_a", -1))
			if bid == cue_id:
				scratched = true
			elif bid > 0 and not pocketed_objects.has(bid):
				pocketed_objects.append(bid)

	attempts += 1
	var success := false
	if not scratched:
		if _target_ball_id > 0:
			success = pocketed_objects.has(_target_ball_id)
		else:
			success = not pocketed_objects.is_empty()

	var was_mastered := mastered
	if success:
		consecutive_hits += 1
		if consecutive_hits >= MASTERY_STREAK:
			mastered = true
	else:
		consecutive_hits = 0

	var just_mastered := (not was_mastered) and mastered
	var msg := ""
	if scratched:
		msg = "母球摔袋 · 已重置连进计数"
	elif just_mastered:
		msg = "★ 连续命中 %d 次 · 已掌握此球型" % MASTERY_STREAK
	elif success:
		msg = "✓ 命中目标 · 连进 %d / %d" % [mini(consecutive_hits, MASTERY_STREAK), MASTERY_STREAK]
	elif _target_ball_id > 0:
		msg = "未进 %d 号目标球 · 微调瞄准再试" % _target_ball_id
	else:
		msg = "未命中进袋 · 微调瞄准再试"

	return {
		"success": success,
		"scratched": scratched,
		"attempts": attempts,
		"consecutive_hits": consecutive_hits,
		"mastered": mastered,
		"just_mastered": just_mastered,
		"message": msg,
	}


func toggle_physics_lab() -> String:
	if sandbox_aim_mode == AimAssist.MODE_PHYSICS_LAB:
		sandbox_aim_mode = _base_aim_mode
	else:
		if AimAssist.is_valid_mode_id(sandbox_aim_mode):
			_base_aim_mode = sandbox_aim_mode
		sandbox_aim_mode = AimAssist.MODE_PHYSICS_LAB
	return sandbox_aim_mode


func exit_sandbox() -> Dictionary:
	var restored_snapshot := _suspended_snapshot.duplicate(true)
	var summary := {
		"attempts": attempts,
		"consecutive_hits": consecutive_hits,
		"mastered": mastered,
	}

	active = false
	generation += 1

	_pre_shot_state = {}
	_pre_shot_input = {}
	_target_ball_id = -1
	_analysis_record = {}
	_suspended_snapshot = {}
	attempts = 0
	consecutive_hits = 0
	mastered = false
	sandbox_aim_mode = AimAssist.MODE_GEOMETRIC_PRO
	_base_aim_mode = AimAssist.MODE_GEOMETRIC_PRO

	return {
		"ok": true,
		"suspended_snapshot": restored_snapshot,
		"stats": summary,
		"token": make_token(),
	}


func get_target_ball_id() -> int:
	return _target_ball_id


func get_analysis_record() -> Dictionary:
	return _analysis_record.duplicate(true)


func get_pre_shot_state() -> Dictionary:
	return _pre_shot_state.duplicate(true)


func get_pre_shot_input() -> Dictionary:
	return _pre_shot_input.duplicate(true)


func _extract_pre_shot_input(analysis_record: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var intended: Variant = analysis_record.get("intended_input", null)
	if intended is Dictionary and not (intended as Dictionary).is_empty():
		out = (intended as Dictionary).duplicate(true)
	else:
		var executed: Variant = analysis_record.get("executed_input", null)
		if executed is Dictionary and not (executed as Dictionary).is_empty():
			out = (executed as Dictionary).duplicate(true)
	if not out.is_empty() and not out.has("user_elevation_deg"):
		if analysis_record.has("user_elevation_deg"):
			out["user_elevation_deg"] = clampf(float(analysis_record.get("user_elevation_deg", 3.0)), 3.0, 65.0)
		else:
			var exec_v: Variant = analysis_record.get("executed_input", null)
			if exec_v is Dictionary and (exec_v as Dictionary).has("user_elevation_deg"):
				out["user_elevation_deg"] = clampf(float((exec_v as Dictionary).get("user_elevation_deg", 3.0)), 3.0, 65.0)
			else:
				out["user_elevation_deg"] = 3.0
	return out
