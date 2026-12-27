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
const MIN_DRAMATIC_SCALE := 0.15
const MAX_DRAMATIC_SCALE := 1.0

var speed_index: int = 3  # Default: 1.0x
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


func get_speed() -> float:
	return SPEED_PRESETS[clampi(speed_index, 0, SPEED_PRESETS.size() - 1)]


func cycle_speed_down() -> float:
	speed_index = maxi(0, speed_index - 1)
	return get_speed()


func cycle_speed_up() -> float:
	speed_index = mini(SPEED_PRESETS.size() - 1, speed_index + 1)
	return get_speed()


func set_dramatic_scale(scale: float) -> void:
	dramatic_scale = clampf(scale, MIN_DRAMATIC_SCALE, MAX_DRAMATIC_SCALE)


func set_paused(p: bool) -> void:
	paused = p


func get_effective_speed() -> float:
	if paused:
		return 0.0
	return get_speed() * dramatic_scale


func get_skipped_event_count() -> int:
	return _skipped_events_count


func has_recording() -> bool:
	return duration > 0.0


func start(summary: Dictionary, replay_mode: bool = false) -> void:
	duration = maxf(0.0, float(summary.get("duration", 0.0)))
	var raw_events: Variant = summary.get("events", [])
	_events = (raw_events as Array).duplicate(true) if raw_events is Array else []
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
	var dt_phys := real_dt * get_speed() * dramatic_scale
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
		"dramatic_scale": dramatic_scale,
		"user_speed": get_speed(),
		"paused": paused,
		"playing": playing,
		"finished_emitted": _finished_emitted,
		"skipped_events": _skipped_events_count,
		"generation": playback_generation,
	}


func _emit_due_events(up_to_time: float) -> void:
	var gen := playback_generation
	while _next_event_idx < _events.size():
		if gen != playback_generation:
			return
		var ev_var: Variant = _events[_next_event_idx]
		if not (ev_var is Dictionary):
			_next_event_idx += 1
			continue
		var ev := ev_var as Dictionary
		if float(ev.get("time", 0.0)) <= up_to_time + 1e-6:
			_next_event_idx += 1
			event_triggered.emit(ev)
		else:
			break
