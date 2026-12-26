class_name VoiceManager
extends Node

## Decoupled Chinese voiceover playback engine with a dedicated spatial AudioServer bus
## ("BilliardsVoice"), close-mic billiard-hall reverb toggle, break limiting,
## anti-repetition contextual line selection, smooth fade-out interruptions, and
## headless-safe event routing tracking.

const VOICE_BUS := "BilliardsVoice"
const VOICE_DIR := "res://assets/audio/voice/"

const EXPECTED_FILES: Array[String] = [
	# Stages (15)
	"stage_L1.ogg",
	"stage_L2.ogg",
	"stage_L3.ogg",
	"stage_L4.ogg",
	"stage_L5.ogg",
	"stage_L6.ogg",
	"stage_L7.ogg",
	"stage_L8.ogg",
	"stage_L9.ogg",
	"stage_L10.ogg",
	"stage_L11.ogg",
	"stage_L12.ogg",
	"stage_H1.ogg",
	"stage_H2.ogg",
	"stage_H3.ogg",
	# Normal pot (6)
	"pot_1.ogg",
	"pot_2.ogg",
	"pot_3.ogg",
	"pot_4.ogg",
	"pot_5.ogg",
	"pot_6.ogg",
	# Great shot (5)
	"great_1.ogg",
	"great_2.ogg",
	"great_3.ogg",
	"great_4.ogg",
	"great_5.ogg",
	# Scratch (4)
	"scratch_1.ogg",
	"scratch_2.ogg",
	"scratch_3.ogg",
	"scratch_4.ogg",
	# Miss (5)
	"miss_1.ogg",
	"miss_2.ogg",
	"miss_3.ogg",
	"miss_4.ogg",
	"miss_5.ogg",
	# Aiming idle nudge (5)
	"idle_1.ogg",
	"idle_2.ogg",
	"idle_3.ogg",
	"idle_4.ogg",
	"idle_5.ogg",
]

const POT_POOL: Array[String] = ["pot_1", "pot_2", "pot_3", "pot_4", "pot_5", "pot_6"]
const GREAT_POOL: Array[String] = ["great_1", "great_2", "great_3", "great_4", "great_5"]
const SCRATCH_POOL: Array[String] = ["scratch_1", "scratch_2", "scratch_3", "scratch_4"]
const MISS_JAW_POOL: Array[String] = ["miss_1", "miss_2", "miss_4"]
const MISS_WHIFF_POOL: Array[String] = ["miss_3", "miss_5"]
const MISS_GENERIC_POOL: Array[String] = ["miss_1", "miss_3", "miss_4", "miss_5"]
const IDLE_POOL: Array[String] = ["idle_1", "idle_2", "idle_3", "idle_4", "idle_5"]

const INTERRUPT_FADE_SEC := 0.045
const SILENT_DB := -60.0

var loaded_sample_count: int = 0
var last_played_id: String = ""

var _audio_available: bool = true
var _voice_enabled: bool = true
var _voice_volume: float = 1.0
var _voice_space: String = "hall"

var _clips: Dictionary = {} # clip_id (no extension) -> AudioStream
var _missing_samples: Array[String] = []
var _last_pool_clip: Dictionary = {} # pool_key -> clip_id

var _player: AudioStreamPlayer = null
var _fading_out: bool = false
var _fade_elapsed: float = 0.0
var _fade_duration: float = 0.14
var _fade_start_db: float = 0.0
var _pending_clip_id: String = ""


func _ready() -> void:
	_load_all_clips()

	if DisplayServer.get_name() == "headless":
		_audio_available = false
		return

	_ensure_voice_bus()

	_player = AudioStreamPlayer.new()
	_player.name = "VoicePlayer"
	_player.bus = VOICE_BUS
	_player.volume_db = 0.0
	add_child(_player)

	_apply_bus_settings()


func _process(delta: float) -> void:
	if not _audio_available or _player == null or not _fading_out:
		return

	_fade_elapsed += delta
	var frac := clampf(_fade_elapsed / maxf(0.001, _fade_duration), 0.0, 1.0)
	_player.volume_db = lerpf(_fade_start_db, SILENT_DB, frac)

	if frac >= 1.0:
		_fading_out = false
		_player.stop()
		_player.volume_db = 0.0
		var next_id := _pending_clip_id
		_pending_clip_id = ""
		if not next_id.is_empty() and _voice_enabled and _voice_volume > 0.001:
			_start_player(next_id)


func get_loaded_sample_count() -> int:
	return loaded_sample_count


func get_expected_sample_count() -> int:
	return EXPECTED_FILES.size()


func get_missing_samples() -> Array[String]:
	return _missing_samples.duplicate()


func set_voice_settings(enabled: bool, volume: float, space_mode: String) -> void:
	_voice_enabled = enabled
	_voice_volume = clampf(volume, 0.0, 1.0)
	_voice_space = "dry" if space_mode.to_lower() == "dry" else "hall"
	_apply_bus_settings()
	if not _voice_enabled or _voice_volume <= 0.001:
		stop_voice(0.08)


func get_voice_settings() -> Dictionary:
	return {
		"enabled": _voice_enabled,
		"volume": _voice_volume,
		"space": _voice_space,
	}


func is_speaking() -> bool:
	if not _audio_available or _player == null:
		return false
	if _fading_out and _pending_clip_id.is_empty():
		return false
	return _player.playing or not _pending_clip_id.is_empty()


func stop_voice(fade_sec: float = 0.14) -> void:
	_pending_clip_id = ""
	if not _audio_available or _player == null:
		_fading_out = false
		return
	if not _player.playing:
		_fading_out = false
		_player.volume_db = 0.0
		return
	if fade_sec <= 0.005:
		_fading_out = false
		_player.stop()
		_player.volume_db = 0.0
		return
	_fading_out = true
	_fade_elapsed = 0.0
	_fade_duration = fade_sec
	_fade_start_db = _player.volume_db


func play_stage_briefing(stage_id: String) -> bool:
	if stage_id.is_empty():
		return false
	return _play_clip_id("stage_" + stage_id)


func play_pot() -> bool:
	return _play_from_pool("pot", POT_POOL)


func play_great() -> bool:
	return _play_from_pool("great", GREAT_POOL)


func play_scratch() -> bool:
	return _play_from_pool("scratch", SCRATCH_POOL)


func play_miss(jaw_hit: bool = false, whiff: bool = false) -> bool:
	var pool: Array[String] = MISS_GENERIC_POOL
	if whiff:
		pool = MISS_WHIFF_POOL
	elif jaw_hit:
		pool = MISS_JAW_POOL
	return _play_from_pool("miss", pool)


func play_idle_nudge() -> bool:
	if not _voice_enabled or _voice_volume <= 0.001 or is_speaking():
		return false
	return _play_from_pool("idle", IDLE_POOL)


func _play_from_pool(pool_key: String, pool: Array[String]) -> bool:
	if not _voice_enabled or _voice_volume <= 0.001:
		return false
	var chosen := _pick_clip_id(pool_key, pool)
	if chosen.is_empty():
		return false
	var ok := _play_clip_id(chosen)
	if ok:
		_last_pool_clip[pool_key] = chosen
	return ok


func _play_clip_id(clip_id: String) -> bool:
	if not _voice_enabled or _voice_volume <= 0.001:
		return false
	if not _clips.has(clip_id):
		return false

	last_played_id = clip_id

	if not _audio_available or _player == null:
		return true

	if _player.playing:
		_pending_clip_id = clip_id
		if _fading_out:
			var remaining := maxf(0.0, _fade_duration - _fade_elapsed)
			if remaining > INTERRUPT_FADE_SEC:
				_fade_start_db = _player.volume_db
				_fade_elapsed = 0.0
				_fade_duration = INTERRUPT_FADE_SEC
		else:
			_fading_out = true
			_fade_elapsed = 0.0
			_fade_duration = INTERRUPT_FADE_SEC
			_fade_start_db = _player.volume_db
		return true

	_pending_clip_id = ""
	_fading_out = false
	_start_player(clip_id)
	return true


func _start_player(clip_id: String) -> void:
	if _player == null or not _clips.has(clip_id):
		return
	var stream: AudioStream = _clips[clip_id]
	_player.stream = stream
	_player.volume_db = 0.0
	_player.pitch_scale = 1.0
	_player.play()


func _pick_clip_id(pool_key: String, pool: Array[String]) -> String:
	var available: Array[String] = []
	for cid in pool:
		if _clips.has(cid):
			available.append(cid)
	if available.is_empty():
		return ""
	if available.size() == 1:
		return available[0]

	var last_for_pool := str(_last_pool_clip.get(pool_key, ""))
	var candidates: Array[String] = []
	for cid in available:
		if cid != last_for_pool and cid != last_played_id:
			candidates.append(cid)
	if candidates.is_empty():
		for cid in available:
			if cid != last_for_pool:
				candidates.append(cid)
	if candidates.is_empty():
		candidates = available
	return candidates[randi() % candidates.size()]


func _load_all_clips() -> void:
	loaded_sample_count = 0
	_missing_samples.clear()
	_clips.clear()

	for filename in EXPECTED_FILES:
		var path := VOICE_DIR + filename
		if not ResourceLoader.exists(path):
			_missing_samples.append(filename)
			push_warning("Missing voice asset: " + path)
			continue
		var res: Resource = load(path)
		if res is AudioStream:
			var clip_id := filename.get_basename()
			_clips[clip_id] = res as AudioStream
			loaded_sample_count += 1
		else:
			_missing_samples.append(filename)
			push_warning("Voice asset is not AudioStream: " + path)


func _ensure_voice_bus() -> void:
	var bus_idx := AudioServer.get_bus_index(VOICE_BUS)
	if bus_idx >= 0:
		return
	AudioServer.add_bus()
	bus_idx = AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus_idx, VOICE_BUS)
	AudioServer.set_bus_send(bus_idx, "Master")

	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.22
	reverb.damping = 0.72
	reverb.spread = 0.55
	reverb.wet = 0.07
	reverb.dry = 0.98
	reverb.hipass = 0.15
	AudioServer.add_bus_effect(bus_idx, reverb)

	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(bus_idx, limiter)


func _apply_bus_settings() -> void:
	if not _audio_available:
		return
	var bus_idx := AudioServer.get_bus_index(VOICE_BUS)
	if bus_idx < 0:
		return
	var muted := (not _voice_enabled) or (_voice_volume <= 0.001)
	AudioServer.set_bus_mute(bus_idx, muted)
	AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(0.001, _voice_volume)))
	if AudioServer.get_bus_effect_count(bus_idx) > 0:
		AudioServer.set_bus_effect_enabled(bus_idx, 0, _voice_space == "hall")
