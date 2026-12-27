class_name StrokeCalibrator
extends RefCounted

## Realistic straight-pull stroke engine with optional 3-pull natural thumb arc
## learning, left-hand mirror support, lift-off outlier trimming, and Astra P0-2
## yaw-only error calibration (strictly zero tip_x_error).

const MODE_CLASSIC := "classic"
const MODE_REALISTIC := "realistic"
const VALID_MODES: Array[String] = [MODE_CLASSIC, MODE_REALISTIC]

const ARC_KNOTS := 5  # Normalized travel s in {0.0, 0.25, 0.50, 0.75, 1.0}
const CALIBRATION_REQUIRED_PULLS := 3
const MAX_KNOT_ABS := 0.35
const MIN_TRAVEL_PX := 80.0
const MIN_CAL_PULL_S := 0.45
const MAX_STORED_SAMPLES := 512

# Astra P0-2 calibration parameters (touch vs mouse independent; yaw_error only).
const TOUCH_DEADZONE_UNCAL := 0.085
const TOUCH_DEADZONE_CAL := 0.055
const TOUCH_USABLE_RANGE := 0.34
const MOUSE_DEADZONE := 0.045
const MOUSE_USABLE_RANGE := 0.28
const MAX_ERROR_DEG := 0.32

# Break-shot power weight cap (smooth saturation at >= 6.8 m/s).
const BREAK_SPEED_THRESHOLD := 6.8
const BREAK_POWER_WEIGHT := 1.0

# Lift-off glitch rejection & late-stroke weighting constants.
const LIFTOFF_WINDOW_MS := 28
const LIFTOFF_JUMP_THRESHOLD := 0.06
const LIFTOFF_SLOPE_DELTA_THRESHOLD := 0.05
const LIFTOFF_MAX_TRIM := 2
const LATE_STROKE_MIN_S := 0.45
const LATE_STROKE_TAIL_RATIO := 0.40

# Personal thumb natural arc profile (canonical right-hand basis).
var calibrated: bool = false
var left_hand_mirror: bool = false
var baseline_knots: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]

var _cal_trials: Array[Array] = []
var _calibrating: bool = false

# Active live-stroke sampling state.
var _active: bool = false
var _was_cancelled: bool = false
var _origin: Vector2 = Vector2.ZERO
var _pull_axis: Vector2 = Vector2(0.0, 1.0)
var _travel_px: float = 200.0
var _is_touch: bool = true
var _samples: Array[Dictionary] = []
var _last_samples: Array[Dictionary] = []


static func is_valid_mode(mode_id: String) -> bool:
	return VALID_MODES.has(mode_id.strip_edges().to_lower())


static func compute_power_weight(mapped_speed: float) -> float:
	if is_nan(mapped_speed) or is_inf(mapped_speed):
		return 0.32
	if mapped_speed >= BREAK_SPEED_THRESHOLD:
		return BREAK_POWER_WEIGHT
	var t := clampf((mapped_speed - 1.2) / 4.6, 0.0, 1.0)
	return clampf(0.32 + 0.68 * t, 0.32, 1.0)


static func sanitize_profile_dict(data: Dictionary) -> Dictionary:
	var out_knots: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	var valid_knots := false
	var raw_knots: Variant = data.get("baseline_knots", null)
	if raw_knots is Array and (raw_knots as Array).size() == ARC_KNOTS:
		valid_knots = true
		var arr := raw_knots as Array
		for i in range(ARC_KNOTS):
			var elem: Variant = arr[i]
			if typeof(elem) != TYPE_FLOAT and typeof(elem) != TYPE_INT:
				valid_knots = false
				break
			var fv := float(elem)
			if is_nan(fv) or is_inf(fv):
				valid_knots = false
				break
			out_knots[i] = clampf(fv, -MAX_KNOT_ABS, MAX_KNOT_ABS)
	if not valid_knots:
		out_knots = [0.0, 0.0, 0.0, 0.0, 0.0]
	var is_cal := bool(data.get("calibrated", false)) and valid_knots
	var mirror := bool(data.get("left_hand_mirror", false))
	return {
		"version": 1,
		"calibrated": is_cal,
		"left_hand_mirror": mirror,
		"baseline_knots": out_knots,
	}


func export_profile() -> Dictionary:
	var knots_copy: Array[float] = []
	for i in range(ARC_KNOTS):
		var v := baseline_knots[i] if i < baseline_knots.size() else 0.0
		if is_nan(v) or is_inf(v):
			v = 0.0
		knots_copy.append(clampf(v, -MAX_KNOT_ABS, MAX_KNOT_ABS))
	return {
		"version": 1,
		"calibrated": calibrated,
		"left_hand_mirror": left_hand_mirror,
		"baseline_knots": knots_copy,
	}


func import_profile(data: Dictionary) -> void:
	if data.is_empty():
		calibrated = false
		baseline_knots = [0.0, 0.0, 0.0, 0.0, 0.0]
		return
	var clean := sanitize_profile_dict(data)
	calibrated = bool(clean["calibrated"])
	if data.has("left_hand_mirror"):
		left_hand_mirror = bool(clean["left_hand_mirror"])
	var knots_var: Variant = clean["baseline_knots"]
	baseline_knots = [0.0, 0.0, 0.0, 0.0, 0.0]
	if knots_var is Array and (knots_var as Array).size() == ARC_KNOTS:
		for i in range(ARC_KNOTS):
			baseline_knots[i] = float((knots_var as Array)[i])


func set_left_hand_mirror(mirror: bool) -> void:
	left_hand_mirror = mirror


func sample_baseline_x(s: float) -> float:
	if not calibrated or baseline_knots.size() < ARC_KNOTS:
		return 0.0
	if is_nan(s) or is_inf(s):
		return 0.0
	var sc := clampf(s, 0.0, 1.0)
	var pos := sc * float(ARC_KNOTS - 1)
	var idx := mini(int(floor(pos)), ARC_KNOTS - 2)
	var frac := clampf(pos - float(idx), 0.0, 1.0)
	var val := lerpf(baseline_knots[idx], baseline_knots[idx + 1], frac)
	if is_nan(val) or is_inf(val):
		return 0.0
	return -val if left_hand_mirror else val


func start_calibration() -> void:
	_cal_trials.clear()
	_calibrating = true


func is_calibrating() -> bool:
	return _calibrating


func get_calibration_progress() -> Dictionary:
	return {
		"calibrating": _calibrating,
		"count": _cal_trials.size(),
		"required": CALIBRATION_REQUIRED_PULLS,
		"calibrated": calibrated,
	}


func record_calibration_pull(raw_samples: Array, travel_px: float) -> Dictionary:
	var safe_travel := maxf(travel_px, MIN_TRAVEL_PX)
	var pts := _normalize_calibration_samples(raw_samples, safe_travel)
	if pts.size() >= 3:
		var trim_res := _trim_liftoff_outliers(pts)
		pts = trim_res["samples"]

	var max_s := 0.0
	for p in pts:
		var ps := float(p["s"])
		if ps > max_s:
			max_s = ps

	if pts.size() < 3 or max_s < MIN_CAL_PULL_S:
		return {
			"ok": false,
			"count": _cal_trials.size(),
			"required": CALIBRATION_REQUIRED_PULLS,
			"completed": false,
			"profile": export_profile(),
			"reason": "pull_too_short",
		}

	var fitted := _fit_knots_from_samples(pts)
	# Store canonical (un-mirrored) knots so sample_baseline_x() stays symmetric
	# under left_hand_mirror toggling.
	if left_hand_mirror:
		for i in range(ARC_KNOTS):
			fitted[i] = -fitted[i]

	_cal_trials.append(fitted)
	var completed := false
	if _cal_trials.size() >= CALIBRATION_REQUIRED_PULLS:
		var avg_knots: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
		var n := float(_cal_trials.size())
		for trial in _cal_trials:
			for i in range(ARC_KNOTS):
				avg_knots[i] += float(trial[i]) / n
		for i in range(ARC_KNOTS):
			avg_knots[i] = clampf(avg_knots[i], -MAX_KNOT_ABS, MAX_KNOT_ABS)
		avg_knots[0] = 0.0
		baseline_knots = avg_knots
		calibrated = true
		_calibrating = false
		completed = true

	return {
		"ok": true,
		"count": mini(_cal_trials.size(), CALIBRATION_REQUIRED_PULLS),
		"required": CALIBRATION_REQUIRED_PULLS,
		"completed": completed,
		"profile": export_profile(),
	}


func reset_calibration() -> void:
	calibrated = false
	baseline_knots = [0.0, 0.0, 0.0, 0.0, 0.0]
	_cal_trials.clear()
	_calibrating = false


func begin_stroke(origin: Vector2, travel_px: float, is_touch: bool = true) -> void:
	begin_stroke_axis(origin, Vector2(0.0, 1.0), travel_px, is_touch)


func begin_stroke_axis(
	origin: Vector2,
	pull_axis_unit: Vector2,
	travel_px: float,
	is_touch: bool = true
) -> void:
	_active = true
	_was_cancelled = false
	_origin = origin
	if pull_axis_unit.length_squared() > 1e-6:
		_pull_axis = pull_axis_unit.normalized()
	else:
		_pull_axis = Vector2(0.0, 1.0)
	_travel_px = maxf(travel_px, MIN_TRAVEL_PX)
	_is_touch = is_touch
	_samples.clear()


func record_sample(pos: Vector2, timestamp_ms: int, in_cancel_zone: bool = false) -> Dictionary:
	if in_cancel_zone:
		_samples.clear()
		_was_cancelled = true
		return {
			"live_bias": 0.0,
			"quality": "cancelled",
			"residual_norm": 0.0,
			"pull_s": 0.0,
		}
	if not _active:
		return {
			"live_bias": 0.0,
			"quality": "idle",
			"residual_norm": 0.0,
			"pull_s": 0.0,
		}
	if _was_cancelled:
		# Re-entered active pull after passing through cancel zone: start fresh
		# without any pre-cancel samples polluting this stroke.
		_was_cancelled = false
		_samples.clear()

	var delta := pos - _origin
	# Lateral axis is orthogonal to pull_axis: for downward (0, 1), lateral is (+1, 0).
	var lat_axis := Vector2(_pull_axis.y, -_pull_axis.x)
	var pull_s := clampf(delta.dot(_pull_axis) / _travel_px, 0.0, 1.0)
	var lat_norm := delta.dot(lat_axis) / _travel_px
	if is_nan(pull_s) or is_inf(pull_s):
		pull_s = 0.0
	if is_nan(lat_norm) or is_inf(lat_norm):
		lat_norm = 0.0

	_samples.append({
		"pos": pos,
		"s": pull_s,
		"lat": lat_norm,
		"t": timestamp_ms,
	})
	if _samples.size() > MAX_STORED_SAMPLES:
		_samples.pop_front()

	var d := lat_norm - sample_baseline_x(pull_s)
	var usable_range := _get_usable_range(_is_touch)
	var deadzone := _get_deadzone(_is_touch)
	var live_bias := clampf(d / usable_range, -1.0, 1.0)
	var quality := _classify_quality(absf(d), deadzone, usable_range)
	return {
		"live_bias": live_bias,
		"quality": quality,
		"residual_norm": d,
		"pull_s": pull_s,
	}


func cancel_stroke() -> void:
	_active = false
	_was_cancelled = true
	_samples.clear()


func is_stroke_active() -> bool:
	return _active


func get_last_stroke_samples() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for s in _last_samples:
		out.append(s.duplicate())
	return out


func evaluate_residual_deg(residual_norm: float, mapped_speed: float, is_touch: bool = true) -> float:
	if is_nan(residual_norm) or is_inf(residual_norm):
		return 0.0
	var deadzone := _get_deadzone(is_touch)
	var usable_range := _get_usable_range(is_touch)
	var u := clampf((absf(residual_norm) - deadzone) / usable_range, 0.0, 1.0)
	if u <= 0.0:
		return 0.0
	var pw := compute_power_weight(mapped_speed)
	return clampf(signf(residual_norm) * (u * u) * pw * MAX_ERROR_DEG, -MAX_ERROR_DEG, MAX_ERROR_DEG)


func finish_stroke(mapped_speed: float, enabled: bool = true) -> Dictionary:
	var working: Array[Dictionary] = []
	for s in _samples:
		working.append(s)
	_last_samples = working.duplicate(true)
	var was_cancelled := _was_cancelled
	var is_touch := _is_touch
	_samples.clear()
	_active = false
	_was_cancelled = false

	if not enabled:
		return {
			"yaw_error_rad": 0.0,
			"yaw_error_deg": 0.0,
			"residual_norm": 0.0,
			"u": 0.0,
			"power_weight": 0.0,
			"quality": MODE_CLASSIC,
			"outlier_trimmed": false,
			"sample_count": 0,
		}

	if was_cancelled or working.is_empty():
		return {
			"yaw_error_rad": 0.0,
			"yaw_error_deg": 0.0,
			"residual_norm": 0.0,
			"u": 0.0,
			"power_weight": compute_power_weight(mapped_speed),
			"quality": "cancelled" if was_cancelled else "steady",
			"outlier_trimmed": false,
			"sample_count": 0,
		}

	var trim_res := _trim_liftoff_outliers(working)
	var pts: Array[Dictionary] = trim_res["samples"]
	var outlier_trimmed := bool(trim_res["trimmed"])

	# Select late-stroke effective segment: s >= 0.45, or tail 40% for short soft pulls.
	var late_pts: Array[Dictionary] = []
	for p in pts:
		if float(p["s"]) >= LATE_STROKE_MIN_S:
			late_pts.append(p)
	if late_pts.is_empty():
		var start_idx := clampi(int(floor(float(pts.size()) * (1.0 - LATE_STROKE_TAIL_RATIO))), 0, pts.size() - 1)
		for i in range(start_idx, pts.size()):
			late_pts.append(pts[i])

	var w_sum := 0.0
	var res_sum := 0.0
	for p in late_pts:
		var ps := float(p["s"])
		var lat := float(p["lat"])
		var w := maxf(ps, 0.05)
		var r := lat - sample_baseline_x(ps)
		res_sum += w * r
		w_sum += w
	var d := (res_sum / w_sum) if w_sum > 1e-9 else 0.0

	var deadzone := _get_deadzone(is_touch)
	var usable_range := _get_usable_range(is_touch)
	var u := clampf((absf(d) - deadzone) / usable_range, 0.0, 1.0)
	var pw := compute_power_weight(mapped_speed)
	var yaw_deg := 0.0
	if u > 0.0:
		yaw_deg = clampf(signf(d) * (u * u) * pw * MAX_ERROR_DEG, -MAX_ERROR_DEG, MAX_ERROR_DEG)
	var yaw_rad := deg_to_rad(yaw_deg)
	var quality := "steady"
	if u > 0.45:
		quality = "off_axis"
	elif u > 0.0:
		quality = "slight_drift"

	return {
		"yaw_error_rad": yaw_rad,
		"yaw_error_deg": yaw_deg,
		"residual_norm": d,
		"u": u,
		"power_weight": pw,
		"quality": quality,
		"outlier_trimmed": outlier_trimmed,
		"sample_count": pts.size(),
	}


func _get_deadzone(is_touch: bool) -> float:
	if is_touch:
		return TOUCH_DEADZONE_CAL if calibrated else TOUCH_DEADZONE_UNCAL
	return MOUSE_DEADZONE


func _get_usable_range(is_touch: bool) -> float:
	return TOUCH_USABLE_RANGE if is_touch else MOUSE_USABLE_RANGE


func _classify_quality(abs_residual: float, deadzone: float, usable_range: float) -> String:
	if abs_residual <= deadzone:
		return "steady"
	if abs_residual <= deadzone + usable_range * 0.45:
		return "slight_drift"
	return "off_axis"


func _trim_liftoff_outliers(samples: Array[Dictionary]) -> Dictionary:
	var pts: Array[Dictionary] = []
	for s in samples:
		pts.append(s)
	var trimmed := false
	if pts.size() < 3:
		return {"samples": pts, "trimmed": false}

	var t_end := int(pts[pts.size() - 1].get("t", -1))
	var trim_count := 0
	while pts.size() >= 3 and trim_count < LIFTOFF_MAX_TRIM:
		var last := pts[pts.size() - 1]
		var prev := pts[pts.size() - 2]
		var prev2 := pts[pts.size() - 3]
		var t_last := int(last.get("t", -1))
		var t_prev := int(prev.get("t", -1))
		if t_last < 0 or t_prev < 0 or t_end < 0:
			break
		var dt_last := t_last - t_prev
		var dt_from_end := t_end - t_prev
		if dt_last < 0 or dt_last > LIFTOFF_WINDOW_MS or dt_from_end > LIFTOFF_WINDOW_MS:
			break
		var dx_last := float(last["lat"]) - float(prev["lat"])
		var dx_prev := float(prev["lat"]) - float(prev2["lat"])
		if absf(dx_last) <= LIFTOFF_JUMP_THRESHOLD:
			break
		var sign_flip := (dx_last * dx_prev) < 0.0
		var sharp_spike := (
			absf(dx_last - dx_prev) > LIFTOFF_SLOPE_DELTA_THRESHOLD
			and absf(dx_last) > maxf(absf(dx_prev) * 2.5, LIFTOFF_JUMP_THRESHOLD)
		)
		if sign_flip or sharp_spike:
			pts.pop_back()
			trimmed = true
			trim_count += 1
		else:
			break
	return {"samples": pts, "trimmed": trimmed}


func _normalize_calibration_samples(raw_samples: Array, safe_travel: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if raw_samples.is_empty():
		return out
	var origin_set := false
	var origin := Vector2.ZERO
	var lat_axis := Vector2(_pull_axis.y, -_pull_axis.x)

	for item in raw_samples:
		if item is Vector2:
			var v := item as Vector2
			if not origin_set:
				origin = v
				origin_set = true
			var delta := v - origin
			var ps := clampf(delta.dot(_pull_axis) / safe_travel, 0.0, 1.0)
			var lat := delta.dot(lat_axis) / safe_travel
			if not (is_nan(ps) or is_inf(ps) or is_nan(lat) or is_inf(lat)):
				out.append({"s": ps, "lat": lat, "t": -1})
		elif item is Dictionary:
			var d := item as Dictionary
			if d.has("s") and d.has("lat"):
				var ps := clampf(float(d["s"]), 0.0, 1.0)
				var lat := float(d["lat"])
				var t_val := int(d.get("t", -1))
				if not (is_nan(ps) or is_inf(ps) or is_nan(lat) or is_inf(lat)):
					out.append({"s": ps, "lat": lat, "t": t_val})
			elif d.has("pull_s") and d.has("lat_norm"):
				var ps := clampf(float(d["pull_s"]), 0.0, 1.0)
				var lat := float(d["lat_norm"])
				var t_val := int(d.get("t", -1))
				if not (is_nan(ps) or is_inf(ps) or is_nan(lat) or is_inf(lat)):
					out.append({"s": ps, "lat": lat, "t": t_val})
			elif d.has("pos") and d["pos"] is Vector2:
				var v := d["pos"] as Vector2
				if not origin_set:
					origin = v
					origin_set = true
				var delta := v - origin
				var ps := clampf(delta.dot(_pull_axis) / safe_travel, 0.0, 1.0)
				var lat := delta.dot(lat_axis) / safe_travel
				var t_val := int(d.get("t", -1))
				if not (is_nan(ps) or is_inf(ps) or is_nan(lat) or is_inf(lat)):
					out.append({"s": ps, "lat": lat, "t": t_val})
	return out


func _fit_knots_from_samples(pts: Array[Dictionary]) -> Array[float]:
	var sorted: Array[Dictionary] = []
	for p in pts:
		sorted.append({"s": float(p["s"]), "lat": float(p["lat"])})
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["s"]) < float(b["s"])
	)

	# Merge duplicate/near-duplicate s entries by averaging their lateral value.
	var merged: Array[Dictionary] = []
	for p in sorted:
		var ps := float(p["s"])
		var plat := float(p["lat"])
		if not merged.is_empty() and absf(ps - float(merged[merged.size() - 1]["s"])) < 1e-4:
			var prev := merged[merged.size() - 1]
			var cnt := int(prev["n"]) + 1
			prev["lat"] = (float(prev["lat"]) * float(cnt - 1) + plat) / float(cnt)
			prev["n"] = cnt
			merged[merged.size() - 1] = prev
		else:
			merged.append({"s": ps, "lat": plat, "n": 1})

	var knots: Array[float] = [0.0, 0.0, 0.0, 0.0, 0.0]
	if merged.is_empty():
		return knots

	knots[0] = 0.0
	for k in range(1, ARC_KNOTS):
		var target_s := float(k) / float(ARC_KNOTS - 1)
		var val := 0.0
		if target_s <= float(merged[0]["s"]):
			val = float(merged[0]["lat"])
		elif target_s >= float(merged[merged.size() - 1]["s"]):
			val = float(merged[merged.size() - 1]["lat"])
		else:
			for i in range(merged.size() - 1):
				var s0 := float(merged[i]["s"])
				var s1 := float(merged[i + 1]["s"])
				if s0 <= target_s and target_s <= s1:
					var span := s1 - s0
					var frac := ((target_s - s0) / span) if span > 1e-6 else 0.0
					val = lerpf(float(merged[i]["lat"]), float(merged[i + 1]["lat"]), frac)
					break
		knots[k] = clampf(val, -MAX_KNOT_ABS, MAX_KNOT_ABS)
	return knots
