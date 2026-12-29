class_name ReplayController
extends RefCounted

## Deterministic three-clock playback controller over the latest simulated ShotRecord.
## Strictly separates:
##   1. `physics_time`     (kept synced with legacy `current_time`) - physics sampling axis
##   2. `playback_time`    - real animation/camera clock (pauses on `paused`, never rewinds)
##   3. `match_logic_time` - real match clock (advances monotonically until completion)
## Guarantees `playback_finished` is emitted AT MOST ONCE per `start()`, even across
## `skip_to_end()`, re-entrant callbacks, or repeated `advance()` calls.

signal event_triggered(event: Dictionary)
signal playback_finished(is_replay: bool)

const SPEED_PRESETS: Array[float] = [0.1, 0.25, 0.5, 1.0, 2.0]
const USER_SPEED_PRESETS: Array[float] = [0.25, 0.5, 1.0, 1.5]
const MIN_USER_SPEED_SCALE := 0.1
const MAX_USER_SPEED_SCALE := 2.0
const MIN_DRAMATIC_SCALE := 0.15
const MAX_DRAMATIC_SCALE := 1.0
const DEFAULT_FRAME_STEP_SEC := 0.0166667
const SEEK_NEARBY_EVENT_WINDOW_SEC := 0.035

var speed_index: int = 3  # Default: 1.0x
var user_speed_scale: float = 1.0
var playing: bool = false
var is_replay: bool = false
var current_time: float = 0.0
var duration: float = 0.0

# Three-clock isolation & dramatic time-dilation state (v1.3e).
var physics_time: float = 0.0
var playback_time: float = 0.0
var match_logic_time: float = 0.0
var dramatic_scale: float = 1.0
var paused: bool = false
var playback_generation: int = 0

var _events: Array = []
var _next_event_idx: int = 0
var _finished_emitted: bool = false
var _skipped_events_count: int = 0
var _sim_bridge = null
var _sample_provider: Callable = Callable()
var _initial_state: Dictionary = {}
var _final_state: Dictionary = {}
var _cached_samples: Array = []


func get_speed() -> float:
	return user_speed_scale


func set_user_speed_scale(scale: float) -> void:
	if not is_finite(scale):
		user_speed_scale = 1.0
	else:
		user_speed_scale = clampf(scale, MIN_USER_SPEED_SCALE, MAX_USER_SPEED_SCALE)
	_sync_speed_index_from_scale()


func get_user_speed_scale() -> float:
	return user_speed_scale


func cycle_speed_down() -> float:
	speed_index = maxi(0, speed_index - 1)
	user_speed_scale = SPEED_PRESETS[speed_index]
	return get_speed()


func cycle_speed_up() -> float:
	speed_index = mini(SPEED_PRESETS.size() - 1, speed_index + 1)
	user_speed_scale = SPEED_PRESETS[speed_index]
	return get_speed()


func set_dramatic_scale(scale: float) -> void:
	dramatic_scale = clampf(scale, MIN_DRAMATIC_SCALE, MAX_DRAMATIC_SCALE)


func set_paused(p: bool) -> void:
	paused = p


func is_paused() -> bool:
	return paused


func get_effective_speed() -> float:
	if paused:
		return 0.0
	return user_speed_scale * dramatic_scale


func get_normalized_time() -> float:
	if duration <= 0.0:
		return 0.0
	return clampf(physics_time / duration, 0.0, 1.0)


func get_skipped_event_count() -> int:
	return _skipped_events_count


func has_recording() -> bool:
	return duration > 0.0


func set_sim_bridge(bridge) -> void:
	_sim_bridge = bridge


func set_sample_provider(provider: Callable) -> void:
	_sample_provider = provider


func start(summary: Dictionary, replay_mode: bool = false, sim_bridge = null) -> void:
	if sim_bridge != null:
		_sim_bridge = sim_bridge
	duration = maxf(0.0, float(summary.get("duration", 0.0)))
	var raw_events: Variant = summary.get("events", [])
	_events = (raw_events as Array).duplicate(true) if raw_events is Array else []
	var init_raw: Variant = summary.get("initial_state", null)
	_initial_state = (init_raw as Dictionary).duplicate(true) if init_raw is Dictionary else {}
	var final_raw: Variant = summary.get("final_state", null)
	_final_state = (final_raw as Dictionary).duplicate(true) if final_raw is Dictionary else {}
	var samples_raw: Variant = summary.get("samples", null)
	_cached_samples = (samples_raw as Array).duplicate(true) if samples_raw is Array else []
	physics_time = 0.0
	current_time = 0.0
	playback_time = 0.0
	match_logic_time = 0.0
	dramatic_scale = 1.0
	paused = false
	_next_event_idx = 0
	_skipped_events_count = 0
	_finished_emitted = false
	playback_generation += 1
	is_replay = replay_mode
	playing = true
	_emit_due_events(0.0)


func stop() -> void:
	playing = false
	paused = false
	dramatic_scale = 1.0


func advance(delta: float) -> float:
	if not playing:
		return physics_time

	var real_dt := maxf(0.0, delta)
	match_logic_time += real_dt

	if paused:
		return physics_time

	playback_time += real_dt
	var dt_phys := real_dt * user_speed_scale * dramatic_scale
	physics_time += dt_phys
	current_time = physics_time

	var gen := playback_generation
	if physics_time >= duration:
		physics_time = duration
		current_time = duration
		_emit_due_events(physics_time)
		if gen != playback_generation:
			return physics_time
		dramatic_scale = 1.0
		paused = false
		playing = false
		if not _finished_emitted:
			_finished_emitted = true
			playback_finished.emit(is_replay)
		return physics_time

	_emit_due_events(physics_time)
	return physics_time


func step_single_frame(step_sec: float = DEFAULT_FRAME_STEP_SEC) -> Dictionary:
	if not has_recording():
		return _build_frame_snapshot(false, [])
	if not is_finite(step_sec) or step_sec <= 0.0:
		return _build_frame_snapshot(false, [])

	paused = true

	if physics_time >= duration - 1e-9:
		physics_time = duration
		current_time = duration
		return _build_frame_snapshot(true, [])

	playback_time += step_sec
	match_logic_time += step_sec
	physics_time = minf(duration, physics_time + step_sec)
	current_time = physics_time

	var triggered := _emit_due_events_collecting(physics_time)
	return _build_frame_snapshot(true, triggered)


func seek_normalized(t_norm: float) -> Dictionary:
	if not has_recording():
		return _build_frame_snapshot(false, [])

	var clamped_norm := 0.0
	if is_nan(t_norm):
		clamped_norm = 0.0
	elif is_inf(t_norm):
		clamped_norm = 1.0 if t_norm > 0.0 else 0.0
	else:
		clamped_norm = clampf(t_norm, 0.0, 1.0)

	# Only moves physics_time/current_time; playback_time and match_logic_time NEVER rewind,
	# and NO transient events or playback_finished settlement signals are fired.
	physics_time = clamped_norm * duration
	current_time = physics_time
	_sync_event_cursor_silent(physics_time)

	return _build_frame_snapshot(true, [])


func skip_to_end(suppress_transient_events: bool = true) -> int:
	if not playing or _finished_emitted:
		return 0

	physics_time = duration
	current_time = duration
	dramatic_scale = 1.0
	paused = false
	playing = false
	_finished_emitted = true

	var skipped := 0
	if suppress_transient_events:
		while _next_event_idx < _events.size():
			var ev_var: Variant = _events[_next_event_idx]
			_next_event_idx += 1
			if ev_var is Dictionary:
				skipped += 1
		_skipped_events_count += skipped
	else:
		_emit_due_events(duration)

	playback_finished.emit(is_replay)
	return skipped


func get_clock_snapshot() -> Dictionary:
	return {
		"physics_time": physics_time,
		"playback_time": playback_time,
		"match_logic_time": match_logic_time,
		"duration": duration,
		"normalized_time": get_normalized_time(),
		"dramatic_scale": dramatic_scale,
		"user_speed": user_speed_scale,
		"user_speed_scale": user_speed_scale,
		"effective_speed": get_effective_speed(),
		"paused": paused,
		"playing": playing,
		"finished_emitted": _finished_emitted,
		"skipped_events": _skipped_events_count,
		"generation": playback_generation,
	}


func _emit_due_events(up_to_time: float) -> void:
	_emit_due_events_collecting(up_to_time)


func _emit_due_events_collecting(up_to_time: float) -> Array:
	var emitted: Array = []
	var gen := playback_generation
	while _next_event_idx < _events.size():
		if gen != playback_generation:
			return emitted
		var ev_var: Variant = _events[_next_event_idx]
		if not (ev_var is Dictionary):
			_next_event_idx += 1
			continue
		var ev := ev_var as Dictionary
		if float(ev.get("time", 0.0)) <= up_to_time + 1e-6:
			_next_event_idx += 1
			emitted.append(ev.duplicate(true))
			event_triggered.emit(ev)
		else:
			break
	return emitted


func _sync_event_cursor_silent(target_time: float) -> void:
	var idx := 0
	while idx < _events.size():
		var ev_var: Variant = _events[idx]
		if not (ev_var is Dictionary):
			idx += 1
			continue
		var ev := ev_var as Dictionary
		if float(ev.get("time", 0.0)) <= target_time + 1e-6:
			idx += 1
		else:
			break
	_next_event_idx = idx


func _sync_speed_index_from_scale() -> void:
	var best_idx := 0
	var best_diff := INF
	for i in range(SPEED_PRESETS.size()):
		var diff := absf(SPEED_PRESETS[i] - user_speed_scale)
		if diff < best_diff:
			best_diff = diff
			best_idx = i
	speed_index = best_idx


func _build_frame_snapshot(ok: bool, triggered_events: Array) -> Dictionary:
	var sampled := _sample_balls_at(physics_time) if ok else []
	var nearby := _collect_nearby_events(physics_time) if ok else []
	return {
		"ok": ok,
		"time": physics_time,
		"physics_time": physics_time,
		"playback_time": playback_time,
		"match_logic_time": match_logic_time,
		"duration": duration,
		"normalized_time": get_normalized_time(),
		"paused": paused,
		"playing": playing,
		"is_replay": is_replay,
		"user_speed_scale": user_speed_scale,
		"dramatic_scale": dramatic_scale,
		"effective_speed": get_effective_speed(),
		"balls": sampled,
		"triggered_events": triggered_events,
		"nearby_events": nearby,
		"reached_end": has_recording() and physics_time >= duration - 1e-6,
	}


func _collect_nearby_events(at_time: float) -> Array:
	var out: Array = []
	for ev_var in _events:
		if not (ev_var is Dictionary):
			continue
		var ev := ev_var as Dictionary
		if absf(float(ev.get("time", 0.0)) - at_time) <= SEEK_NEARBY_EVENT_WINDOW_SEC:
			out.append(ev.duplicate(true))
	return out


func _sample_balls_at(at_time: float) -> Array:
	if _sample_provider.is_valid():
		var provided: Variant = _sample_provider.call(at_time)
		if provided is Dictionary:
			var b_raw: Variant = (provided as Dictionary).get("balls", [])
			if b_raw is Array:
				return (b_raw as Array).duplicate(true)
		elif provided is Array:
			return (provided as Array).duplicate(true)

	if _sim_bridge != null and _sim_bridge.has_method(&"is_ready") and bool(_sim_bridge.call(&"is_ready")):
		var shot_dur := float(_sim_bridge.call(&"get_last_shot_duration"))
		if shot_dur > 0.0:
			var sample: Variant = _sim_bridge.call(&"sample_last_shot", clampf(at_time, 0.0, shot_dur))
			if sample is Dictionary:
				var sb_raw: Variant = (sample as Dictionary).get("balls", [])
				if sb_raw is Array:
					return (sb_raw as Array).duplicate(true)

	if not _cached_samples.is_empty():
		var best_sample: Dictionary = {}
		var best_dt := INF
		for s_var in _cached_samples:
			if not (s_var is Dictionary):
				continue
			var sd := s_var as Dictionary
			var dt := absf(float(sd.get("time", 0.0)) - at_time)
			if dt < best_dt:
				best_dt = dt
				best_sample = sd
		if not best_sample.is_empty():
			var cb_raw: Variant = best_sample.get("balls", [])
			if cb_raw is Array:
				return (cb_raw as Array).duplicate(true)

	var init_balls_var: Variant = _initial_state.get("balls", null)
	var final_balls_var: Variant = _final_state.get("balls", null)
	if init_balls_var is Array and final_balls_var is Array and duration > 1e-6:
		var frac := clampf(at_time / duration, 0.0, 1.0)
		return _lerp_ball_states(init_balls_var as Array, final_balls_var as Array, frac)

	if final_balls_var is Array:
		return (final_balls_var as Array).duplicate(true)
	if init_balls_var is Array:
		return (init_balls_var as Array).duplicate(true)
	return []


func _lerp_ball_states(init_balls: Array, final_balls: Array, frac: float) -> Array:
	var final_by_id: Dictionary = {}
	for fb_var in final_balls:
		if fb_var is Dictionary:
			var fb := fb_var as Dictionary
			final_by_id[int(fb.get("id", -1))] = fb

	var out: Array = []
	for ib_var in init_balls:
		if not (ib_var is Dictionary):
			continue
		var ib := (ib_var as Dictionary).duplicate(true)
		var bid := int(ib.get("id", -1))
		if final_by_id.has(bid):
			var fb: Dictionary = final_by_id[bid]
			var ip: Variant = ib.get("pos", null)
			var fp: Variant = fb.get("pos", null)
			if ip is Array and fp is Array and (ip as Array).size() >= 3 and (fp as Array).size() >= 3:
				var ia := ip as Array
				var fa := fp as Array
				ib["pos"] = [
					lerpf(float(ia[0]), float(fa[0]), frac),
					lerpf(float(ia[1]), float(fa[1]), frac),
					lerpf(float(ia[2]), float(fa[2]), frac),
				]
			if frac >= 0.999 and fb.has("state"):
				ib["state"] = fb["state"]
		out.append(ib)
	return out
