class_name ReplayController
extends RefCounted

## Deterministic playback clock over the latest simulated ShotRecord.

signal event_triggered(event: Dictionary)
signal playback_finished(is_replay: bool)

const SPEED_PRESETS: Array[float] = [0.1, 0.25, 0.5, 1.0, 2.0]

var speed_index: int = 3  # Default: 1.0x
var playing: bool = false
var is_replay: bool = false
var current_time: float = 0.0
var duration: float = 0.0

var _events: Array = []
var _next_event_idx: int = 0


func get_speed() -> float:
	return SPEED_PRESETS[clampi(speed_index, 0, SPEED_PRESETS.size() - 1)]


func cycle_speed_down() -> float:
	speed_index = maxi(0, speed_index - 1)
	return get_speed()


func cycle_speed_up() -> float:
	speed_index = mini(SPEED_PRESETS.size() - 1, speed_index + 1)
	return get_speed()


func has_recording() -> bool:
	return duration > 0.0


func start(summary: Dictionary, replay_mode: bool = false) -> void:
	duration = float(summary.get("duration", 0.0))
	var raw_events: Variant = summary.get("events", [])
	_events = (raw_events as Array).duplicate(true) if raw_events is Array else []
	current_time = 0.0
	_next_event_idx = 0
	is_replay = replay_mode
	playing = true
	_emit_due_events(0.0)


func stop() -> void:
	playing = false


func advance(delta: float) -> float:
	if not playing:
		return current_time

	current_time += maxf(0.0, delta) * get_speed()
	if current_time >= duration:
		current_time = duration
		_emit_due_events(current_time)
		playing = false
		playback_finished.emit(is_replay)
		return current_time

	_emit_due_events(current_time)
	return current_time


func _emit_due_events(up_to_time: float) -> void:
	while _next_event_idx < _events.size():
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
