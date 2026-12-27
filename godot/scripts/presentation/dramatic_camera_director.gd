class_name DramaticCameraDirector
extends RefCounted

## Non-spoiler dramatic slow-motion & camera focus director (v1.3e / Astra P1-2).
##
## ARCHITECTURAL INVARIANT (Zero-Spoiler Rule):
##   Trigger evaluation MUST rely 100% on observable real-time physical state at
##   `physics_time` (ball positions, velocities, table pocket geometry, and
##   already-occurred `ball_jaw` hits with `event_time <= physics_time`).
##   It NEVER reads `will_pocket_object`, future `ball_pocketed` events, or `final_state`.
##   Both a ball that drops and a ball that rattles/hangs on the jaw trigger identically!

const MODE_OFF := "off"
const MODE_SUBTLE := "subtle"
const MODE_CINEMATIC := "cinematic"
const VALID_MODES: Array[String] = ["off", "subtle", "cinematic"]

# Time-dilation & duration calibration (strictly within Astra P1-2 bands).
const LIVE_SCALE_SUBTLE := 0.55
const LIVE_MAX_REAL_SEC_SUBTLE := 1.15

const LIVE_SCALE_CINEMATIC := 0.45
const LIVE_MAX_REAL_SEC_CINEMATIC := 1.55

const REPLAY_SCALE := 0.22
const REPLAY_MAX_REAL_SEC := 2.40

const LAN_LIVE_SCALE := 0.70
const LAN_LIVE_MAX_REAL_SEC := 0.85

# Observable danger-zone geometry thresholds.
const APPROACH_MAX_DIST := 0.34
const APPROACH_DROP_RADIUS_FACTOR := 0.75
const APPROACH_MIN_SPEED := 0.12
const APPROACH_MAX_SPEED := 2.20
const APPROACH_MIN_DIR_DOT := 0.72

const JAW_RECENCY_SEC := 0.22
const JAW_MAX_DIST := 0.24
const JAW_MIN_SPEED := 0.06
const JAW_MAX_SPEED := 1.35

# Natural exit thresholds.
const POCKETED_HOLD_REAL_SEC := 0.22
const STOPPED_HOLD_REAL_SEC := 0.20
const STOPPED_SPEED_EPS := 0.03
const EXIT_AWAY_DIST := 0.42
const EXIT_AWAY_DOT := -0.10

# Smooth enter/exit interpolation rates (exponential damping).
const SCALE_ENTER_RATE := 18.0
const SCALE_EXIT_RATE := 12.0
const FOCUS_ENTER_RATE := 10.0
const FOCUS_EXIT_RATE := 8.0
const SNAP_EPS := 0.002

# Public director state.
var mode: String = MODE_SUBTLE
var active: bool = false
var triggered_this_shot: bool = false
var skipped_this_shot: bool = false
var trigger_reason: String = ""
var focus_ball_id: int = -1
var focus_world_pos: Vector3 = Vector3.ZERO
var current_time_scale: float = 1.0
var current_focus_intensity: float = 0.0

# Per-shot context & pocket cache.
var _pockets: Array[Dictionary] = []
var _is_replay: bool = false
var _is_lan_live: bool = false
var _allow_camera_zoom: bool = true
var _critical_ball_ids: Array[int] = [8]

# Runtime tracking for the active slow-motion window.
var _focus_pocket_2d: Vector2 = Vector2.ZERO
var _focus_pocket_drop_r: float = 0.054
var _active_real_elapsed: float = 0.0
var _pocketed_hold_elapsed: float = 0.0
var _stopped_hold_elapsed: float = 0.0
var _past_jaw_hits: Dictionary = {}  # ball_id (int) -> latest past event_physics_time (float)


static func is_valid_mode(m: String) -> bool:
	return VALID_MODES.has(m.strip_edges().to_lower())


static func normalize_mode(m: String) -> String:
	var clean := m.strip_edges().to_lower()
	return clean if VALID_MODES.has(clean) else MODE_SUBTLE


static func get_mode_display_name(m: String) -> String:
	match normalize_mode(m):
		MODE_OFF:
			return "关闭"
		MODE_CINEMATIC:
			return "电影感"
		_:
			return "微慢镜"


func set_mode(new_mode: String) -> void:
	mode = normalize_mode(new_mode)
	if mode == MODE_OFF:
		active = false
		current_time_scale = 1.0
		current_focus_intensity = 0.0


func get_target_time_scale() -> float:
	if mode == MODE_OFF:
		return 1.0
	if _is_replay:
		return REPLAY_SCALE
	if _is_lan_live:
		return LAN_LIVE_SCALE
	if mode == MODE_CINEMATIC:
		return LIVE_SCALE_CINEMATIC
	return LIVE_SCALE_SUBTLE


func get_max_real_duration() -> float:
	if mode == MODE_OFF:
		return 0.0
	if _is_replay:
		return REPLAY_MAX_REAL_SEC
	if _is_lan_live:
		return LAN_LIVE_MAX_REAL_SEC
	if mode == MODE_CINEMATIC:
		return LIVE_MAX_REAL_SEC_CINEMATIC
	return LIVE_MAX_REAL_SEC_SUBTLE


func _get_target_focus_intensity() -> float:
	if not _allow_camera_zoom or mode == MODE_OFF:
		return 0.0
	if _is_replay:
		return 1.0
	if _is_lan_live:
		return 0.45
	if mode == MODE_CINEMATIC:
		return 0.90
	return 0.65


func begin_shot(geometry: Dictionary, context: Dictionary = {}) -> void:
	_parse_pockets(geometry)

	_is_replay = bool(context.get("is_replay", false))
	_is_lan_live = bool(context.get("is_lan_live", false))
	_allow_camera_zoom = bool(context.get("allow_camera_zoom", true))

	_critical_ball_ids.clear()
	var raw_crit: Variant = context.get("critical_ball_ids", null)
	if raw_crit is Array:
		for bid_var in (raw_crit as Array):
			var bid := int(bid_var)
			if bid > 0 and not _critical_ball_ids.has(bid):
				_critical_ball_ids.append(bid)
	if _critical_ball_ids.is_empty():
		_critical_ball_ids.append(8)

	_reset_shot_runtime()


func notify_past_jaw_hit(ball_id: int, event_physics_time: float) -> void:
	if ball_id <= 0:
		return
	var prev := float(_past_jaw_hits.get(ball_id, -1.0))
	if event_physics_time >= prev:
		_past_jaw_hits[ball_id] = event_physics_time


func request_skip() -> void:
	active = false
	skipped_this_shot = true
	current_time_scale = 1.0
	current_focus_intensity = 0.0
	_active_real_elapsed = 0.0
	_pocketed_hold_elapsed = 0.0
	_stopped_hold_elapsed = 0.0


func end_shot() -> void:
	_reset_shot_runtime()


func update_frame(real_delta: float, physics_time: float, sample_balls: Array) -> Dictionary:
	var dt := clampf(real_delta, 0.0, 0.1)

	if mode == MODE_OFF or skipped_this_shot:
		active = false
		current_time_scale = 1.0
		current_focus_intensity = 0.0
		return _build_frame_result()

	if not active and not triggered_this_shot and not _pockets.is_empty() and not sample_balls.is_empty():
		var candidate := _evaluate_observable_danger(physics_time, sample_balls)
		if not candidate.is_empty():
			triggered_this_shot = true
			active = true
			trigger_reason = str(candidate["reason"])
			focus_ball_id = int(candidate["ball_id"])
			_focus_pocket_2d = candidate["pocket_2d"] as Vector2
			_focus_pocket_drop_r = float(candidate["drop_radius"])
			_active_real_elapsed = 0.0
			_pocketed_hold_elapsed = 0.0
			_stopped_hold_elapsed = 0.0
			var bpos_2d := candidate["ball_pos_2d"] as Vector2
			var by := float(candidate["ball_y"])
			var mid := (bpos_2d + _focus_pocket_2d) * 0.5
			focus_world_pos = Vector3(mid.x, clampf(by, 0.02, 0.08), mid.y)

	if active:
		_active_real_elapsed += dt
		var keep_active := _update_active_tracking(dt, sample_balls)
		if not keep_active or _active_real_elapsed >= get_max_real_duration():
			active = false

	# Smoothly interpolate time_scale and focus_intensity without abrupt jumps.
	var target_scale := get_target_time_scale() if active else 1.0
	var target_focus := _get_target_focus_intensity() if active else 0.0
	var scale_rate := SCALE_ENTER_RATE if active else SCALE_EXIT_RATE
	var focus_rate := FOCUS_ENTER_RATE if active else FOCUS_EXIT_RATE

	if dt > 0.0:
		current_time_scale = lerpf(current_time_scale, target_scale, 1.0 - exp(-scale_rate * dt))
		current_focus_intensity = lerpf(current_focus_intensity, target_focus, 1.0 - exp(-focus_rate * dt))

	if absf(current_time_scale - target_scale) <= SNAP_EPS:
		current_time_scale = target_scale
	if absf(current_focus_intensity - target_focus) <= SNAP_EPS:
		current_focus_intensity = target_focus

	return _build_frame_result()


func _evaluate_observable_danger(physics_time: float, sample_balls: Array) -> Dictionary:
	# Priority 1: Critical ball (e.g., 8-ball or decisive ball) rolling/sliding toward a pocket.
	var best_approach: Dictionary = {}
	var best_approach_score := -1.0

	# Priority 2: Observable jaw cliffhanger (any object ball that just hit a jaw near a pocket).
	var best_jaw: Dictionary = {}
	var best_jaw_score := -1.0

	for b_var in sample_balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		if bid <= 0:
			continue
		var b_state := str(b.get("state", "stationary"))
		if b_state == "pocketed":
			continue

		var pos3 := _extract_vec3(b.get("pos", null))
		var vel3 := _extract_vec3(b.get("vel", null))
		var pos_2d := Vector2(pos3.x, pos3.z)
		var vel_2d := Vector2(vel3.x, vel3.z)
		var speed := vel_2d.length()

		# Check Rule 1: Critical ball approaching a pocket.
		if _critical_ball_ids.has(bid) and (b_state == "sliding" or b_state == "rolling"):
			if speed >= APPROACH_MIN_SPEED and speed <= APPROACH_MAX_SPEED:
				var vel_dir := vel_2d / speed
				for p_dict in _pockets:
					var p2d := p_dict["pos_2d"] as Vector2
					var drop_r := float(p_dict["drop_radius"])
					var to_pocket := p2d - pos_2d
					var dist := to_pocket.length()
					if dist <= APPROACH_MAX_DIST and dist > drop_r * APPROACH_DROP_RADIUS_FACTOR:
						var alignment := vel_dir.dot(to_pocket / dist)
						if alignment >= APPROACH_MIN_DIR_DOT:
							# Prefer 8-ball, closer to pocket, better aligned.
							var score := alignment * 2.0 + (APPROACH_MAX_DIST - dist) * 3.0 + (1.0 if bid == 8 else 0.0)
							if score > best_approach_score:
								best_approach_score = score
								best_approach = {
									"reason": "eight_ball_approach" if bid == 8 else "decisive_ball_approach",
									"ball_id": bid,
									"ball_pos_2d": pos_2d,
									"ball_y": pos3.y,
									"pocket_2d": p2d,
									"drop_radius": drop_r,
								}

		# Check Rule 2: Observable jaw cliffhanger (strictly past jaw hit: event_time <= physics_time).
		if _past_jaw_hits.has(bid):
			var jaw_t := float(_past_jaw_hits[bid])
			var since_jaw := physics_time - jaw_t
			if since_jaw >= -1e-6 and since_jaw <= JAW_RECENCY_SEC:
				if speed >= JAW_MIN_SPEED and speed <= JAW_MAX_SPEED:
					var nearest_dist := INF
					var nearest_p: Dictionary = {}
					for p_dict in _pockets:
						var p2d := p_dict["pos_2d"] as Vector2
						var d := pos_2d.distance_to(p2d)
						if d < nearest_dist:
							nearest_dist = d
							nearest_p = p_dict
					if not nearest_p.is_empty() and nearest_dist <= JAW_MAX_DIST:
						var jaw_score := (JAW_MAX_DIST - nearest_dist) * 4.0 + (1.0 if _critical_ball_ids.has(bid) else 0.0)
						if jaw_score > best_jaw_score:
							best_jaw_score = jaw_score
							best_jaw = {
								"reason": "jaw_cliffhanger",
								"ball_id": bid,
								"ball_pos_2d": pos_2d,
								"ball_y": pos3.y,
								"pocket_2d": nearest_p["pos_2d"],
								"drop_radius": float(nearest_p["drop_radius"]),
							}

	if not best_approach.is_empty():
		return best_approach
	return best_jaw


func _update_active_tracking(dt: float, sample_balls: Array) -> bool:
	var focus_ball: Dictionary = {}
	for b_var in sample_balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if int(b.get("id", -1)) == focus_ball_id:
			focus_ball = b
			break

	if focus_ball.is_empty():
		return false

	var b_state := str(focus_ball.get("state", "stationary"))
	if b_state == "pocketed":
		_pocketed_hold_elapsed += dt
		var pocket_target := Vector3(_focus_pocket_2d.x, 0.03, _focus_pocket_2d.y)
		if dt > 0.0:
			focus_world_pos = focus_world_pos.lerp(pocket_target, 1.0 - exp(-10.0 * dt))
		else:
			focus_world_pos = pocket_target
		return _pocketed_hold_elapsed < POCKETED_HOLD_REAL_SEC

	_pocketed_hold_elapsed = 0.0
	var pos3 := _extract_vec3(focus_ball.get("pos", null))
	var vel3 := _extract_vec3(focus_ball.get("vel", null))
	var pos_2d := Vector2(pos3.x, pos3.z)
	var vel_2d := Vector2(vel3.x, vel3.z)
	var speed := vel_2d.length()

	var mid := (pos_2d + _focus_pocket_2d) * 0.5
	focus_world_pos = Vector3(mid.x, clampf(pos3.y, 0.02, 0.08), mid.y)

	# Exit if ball came to a stop on the table for long enough.
	if b_state == "stationary" or speed < STOPPED_SPEED_EPS:
		_stopped_hold_elapsed += dt
		return _stopped_hold_elapsed < STOPPED_HOLD_REAL_SEC
	_stopped_hold_elapsed = 0.0

	# Exit if ball bounced away and is now clearly moving away from the target pocket.
	var to_pocket := _focus_pocket_2d - pos_2d
	var dist := to_pocket.length()
	if dist > EXIT_AWAY_DIST and speed > 1e-5:
		var alignment := (vel_2d / speed).dot(to_pocket / dist)
		if alignment < EXIT_AWAY_DOT:
			return false

	return true


func _parse_pockets(geometry: Dictionary) -> void:
	_pockets.clear()
	var raw_pockets: Variant = geometry.get("pockets", [])
	if not (raw_pockets is Array):
		return
	for p_var in (raw_pockets as Array):
		if not (p_var is Dictionary):
			continue
		var p := p_var as Dictionary
		var c_var: Variant = p.get("center", null)
		var pos_2d := Vector2.ZERO
		if c_var is Array and (c_var as Array).size() >= 2:
			var arr := c_var as Array
			pos_2d = Vector2(float(arr[0]), float(arr[1]))
		elif c_var is Vector2:
			pos_2d = c_var as Vector2
		elif c_var is Vector3:
			var v3 := c_var as Vector3
			pos_2d = Vector2(v3.x, v3.z)
		else:
			continue
		var drop_r := maxf(0.02, float(p.get("drop_radius", 0.054)))
		_pockets.append({
			"pos_2d": pos_2d,
			"drop_radius": drop_r,
		})


func _reset_shot_runtime() -> void:
	active = false
	triggered_this_shot = false
	skipped_this_shot = false
	trigger_reason = ""
	focus_ball_id = -1
	focus_world_pos = Vector3.ZERO
	current_time_scale = 1.0
	current_focus_intensity = 0.0
	_focus_pocket_2d = Vector2.ZERO
	_focus_pocket_drop_r = 0.054
	_active_real_elapsed = 0.0
	_pocketed_hold_elapsed = 0.0
	_stopped_hold_elapsed = 0.0
	_past_jaw_hits.clear()


func _build_frame_result() -> Dictionary:
	return {
		"active": active,
		"time_scale": current_time_scale,
		"focus_pos": focus_world_pos,
		"focus_intensity": current_focus_intensity,
		"focus_ball_id": focus_ball_id,
		"trigger_reason": trigger_reason,
	}


static func _extract_vec3(raw: Variant) -> Vector3:
	if raw is Vector3:
		return raw as Vector3
	if raw is Array and (raw as Array).size() >= 3:
		var arr := raw as Array
		return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	if raw is Vector2:
		var v2 := raw as Vector2
		return Vector3(v2.x, 0.028575, v2.y)
	return Vector3.ZERO
