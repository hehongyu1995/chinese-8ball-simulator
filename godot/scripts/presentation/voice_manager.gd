class_name VoiceManager
extends Node

## Decoupled Chinese voiceover playback engine with a dedicated spatial AudioServer bus
## ("BilliardsVoice"), close-mic billiard-hall reverb toggle, break limiting,
## anti-repetition contextual line selection, smooth fade-out interruptions, and
## headless-safe event routing tracking.

signal opponent_line_started(opponent_id: String, clip_id: String, line_info: Dictionary)
signal voice_playback_ended()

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
	# Contextual pot reactions aligned with ShotCalloutClassifier (14)
	"pot_jaw_kiss_1.ogg",
	"pot_jaw_kiss_2.ogg",
	"pot_jaw_kiss_3.ogg",
	"pot_jaw_rattle_1.ogg",
	"pot_jaw_rattle_2.ogg",
	"pot_jaw_rattle_3.ogg",
	"pot_bank_1.ogg",
	"pot_bank_2.ogg",
	"pot_combo_1.ogg",
	"pot_combo_2.ogg",
	"pot_break_1.ogg",
	"pot_break_2.ogg",
	"pot_hot_1.ogg",
	"pot_hot_2.ogg",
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
	# Tournament Announcer Shot Callouts & Hot-Hand Milestones (13)
	"callout_clean_swish.ogg",
	"callout_jaw_kiss.ogg",
	"callout_jaw_rattle.ogg",
	"callout_bank.ogg",
	"callout_multi_bank.ogg",
	"callout_combo.ogg",
	"callout_carom.ogg",
	"callout_masse.ogg",
	"callout_break_pot.ogg",
	"callout_double.ogg",
	"callout_triple.ogg",
	"callout_on_fire.ogg",
	"callout_unstoppable.ogg",
	# PVE Match Mode Coach Reactions (12)
	"pve_start_easy.ogg",
	"pve_start_medium.ogg",
	"pve_start_hard.ogg",
	"pve_ai_turn_1.ogg",
	"pve_ai_turn_2.ogg",
	"pve_ai_pot_1.ogg",
	"pve_ai_pot_2.ogg",
	"pve_ai_miss_1.ogg",
	"pve_ai_miss_2.ogg",
	"pve_player_foul_1.ogg",
	"pve_win_player.ogg",
	"pve_win_ai.ogg",
	# LAN PVP Match Mode Coach Reactions (10)
	"pvp_your_turn_1.ogg",
	"pvp_your_turn_2.ogg",
	"pvp_your_turn_3.ogg",
	"pvp_your_turn_bih.ogg",
	"pvp_opp_turn_1.ogg",
	"pvp_opp_turn_2.ogg",
	"pvp_match_start_you.ogg",
	"pvp_match_start_opp.ogg",
	"pvp_win.ogg",
	"pvp_lose.ogg",
]

const POT_POOL: Array[String] = ["pot_1", "pot_2", "pot_3", "pot_4", "pot_5", "pot_6"]
const POT_CLEAN_POOL: Array[String] = ["pot_1", "pot_2", "pot_3", "pot_4", "pot_5", "pot_6"]
const POT_GENERIC_POOL: Array[String] = ["pot_2", "pot_4", "pot_5"]
const POT_JAW_KISS_POOL: Array[String] = ["pot_jaw_kiss_1", "pot_jaw_kiss_2", "pot_jaw_kiss_3"]
const POT_JAW_RATTLE_POOL: Array[String] = ["pot_jaw_rattle_1", "pot_jaw_rattle_2", "pot_jaw_rattle_3"]
const POT_BANK_POOL: Array[String] = ["pot_bank_1", "pot_bank_2"]
const POT_COMBO_POOL: Array[String] = ["pot_combo_1", "pot_combo_2"]
const POT_BREAK_POOL: Array[String] = ["pot_break_1", "pot_break_2"]
const POT_HOT_POOL: Array[String] = ["pot_hot_1", "pot_hot_2"]
const GREAT_POOL: Array[String] = ["great_1", "great_2", "great_3", "great_4", "great_5"]
const SCRATCH_POOL: Array[String] = ["scratch_1", "scratch_2", "scratch_3", "scratch_4"]
const MISS_JAW_POOL: Array[String] = ["miss_1", "miss_2", "miss_4"]
const MISS_WHIFF_POOL: Array[String] = ["miss_3", "miss_5"]
const MISS_GENERIC_POOL: Array[String] = ["miss_1", "miss_3", "miss_4", "miss_5"]
const IDLE_POOL: Array[String] = ["idle_1", "idle_2", "idle_3", "idle_4", "idle_5"]
const PVE_AI_TURN_POOL: Array[String] = ["pve_ai_turn_1", "pve_ai_turn_2"]
const PVE_AI_POT_POOL: Array[String] = ["pve_ai_pot_1", "pve_ai_pot_2"]
const PVE_AI_MISS_POOL: Array[String] = ["pve_ai_miss_1", "pve_ai_miss_2"]
const PVE_PLAYER_FOUL_POOL: Array[String] = ["pve_player_foul_1"]
const PVP_YOUR_TURN_POOL: Array[String] = ["pvp_your_turn_1", "pvp_your_turn_2", "pvp_your_turn_3"]
const PVP_OPP_TURN_POOL: Array[String] = ["pvp_opp_turn_1", "pvp_opp_turn_2"]

const INTERRUPT_FADE_SEC := 0.045
const QUEUE_GAP_SEC := 0.16
const MAX_VOICE_QUEUE := 5
const SILENT_DB := -60.0
const OPPONENT_INTERRUPT_FADE_SEC := 0.045

var loaded_sample_count: int = 0
var last_played_id: String = ""
var last_queued_sequence: Array[String] = []

var _audio_available: bool = true
var _voice_enabled: bool = true
var _voice_volume: float = 1.0
var _voice_space: String = "hall"

var _clips: Dictionary = {} # clip_id (no extension) -> AudioStream
var _opponent_clips: Dictionary = {} # "<opponent_id>:<clip_id>" -> AudioStream
var _opponent_expected_counts: Dictionary = {} # opponent_id -> int
var _opponent_loaded_counts: Dictionary = {} # opponent_id -> int
var _opponent_missing_samples: Dictionary = {} # opponent_id -> Array[String]
var _missing_samples: Array[String] = []
var _last_pool_clip: Dictionary = {} # pool_key -> clip_id

var _player: AudioStreamPlayer = null
var _fading_out: bool = false
var _fade_elapsed: float = 0.0
var _fade_duration: float = 0.14
var _fade_start_db: float = 0.0
var _pending_clip_id: String = ""
var _current_clip_id: String = ""
var _voice_queue: Array[String] = []
var _queue_gap_timer: float = 0.0
var _was_speaking_frame: bool = false
var _smoothed_peak_level: float = 0.0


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
	if not _audio_available or _player == null:
		_smoothed_peak_level = 0.0
		return

	if _fading_out:
		_fade_elapsed += delta
		var frac := clampf(_fade_elapsed / maxf(0.001, _fade_duration), 0.0, 1.0)
		_player.volume_db = lerpf(_fade_start_db, SILENT_DB, frac)

		if frac >= 1.0:
			_fading_out = false
			_player.stop()
			_current_clip_id = ""
			_player.volume_db = 0.0
			var next_id := _pending_clip_id
			_pending_clip_id = ""
			if not next_id.is_empty() and _voice_enabled and _voice_volume > 0.001:
				_start_player(next_id)
		_update_peak_and_speaking_state(delta)
		return

	# Sequential FIFO voice queue: announcer shot callout finishes cleanly (+0.16s pause),
	# then the next queued callout or coach/opponent reaction plays automatically without overlap!
	if not _voice_queue.is_empty() and not _player.playing and _pending_clip_id.is_empty():
		if _queue_gap_timer > 0.0:
			_queue_gap_timer = maxf(0.0, _queue_gap_timer - delta)
			_update_peak_and_speaking_state(delta)
			return
		if _voice_enabled and _voice_volume > 0.001:
			var next_q: String = _voice_queue.pop_front()
			last_played_id = next_q
			_start_player(next_q)
			if not _voice_queue.is_empty():
				_queue_gap_timer = QUEUE_GAP_SEC
		else:
			_voice_queue.clear()
			_queue_gap_timer = 0.0
	elif _player.playing and not _voice_queue.is_empty():
		_queue_gap_timer = QUEUE_GAP_SEC

	_update_peak_and_speaking_state(delta)


func _update_peak_and_speaking_state(delta: float) -> void:
	if _player != null and _player.playing and not _fading_out:
		var bus_idx := AudioServer.get_bus_index(VOICE_BUS)
		if bus_idx >= 0:
			var peak_db := AudioServer.get_bus_peak_volume_left_db(bus_idx, 0)
			var norm := clampf((peak_db + 48.0) / 44.0, 0.0, 1.0)
			var rate := 22.0 if norm > _smoothed_peak_level else 11.0
			_smoothed_peak_level = lerpf(_smoothed_peak_level, norm, 1.0 - exp(-rate * delta))
		else:
			_smoothed_peak_level = move_toward(_smoothed_peak_level, 0.0, 12.0 * delta)
	else:
		_smoothed_peak_level = move_toward(_smoothed_peak_level, 0.0, 14.0 * delta)

	var speaking_now := is_speaking()
	if _player != null and not _player.playing and not _fading_out:
		_current_clip_id = ""
	if _was_speaking_frame and not speaking_now:
		_smoothed_peak_level = 0.0
		voice_playback_ended.emit()
	_was_speaking_frame = speaking_now


func get_voice_peak_level() -> float:
	if not _audio_available or _player == null or not is_speaking():
		return 0.0
	return clampf(_smoothed_peak_level, 0.0, 1.0)


func get_opponent_loaded_count(opponent_id: String) -> int:
	return int(_opponent_loaded_counts.get(opponent_id, 0))


func get_opponent_expected_count(opponent_id: String) -> int:
	return int(_opponent_expected_counts.get(opponent_id, 0))


func get_opponent_missing_samples(opponent_id: String) -> Array[String]:
	var arr: Array[String] = []
	var raw: Variant = _opponent_missing_samples.get(opponent_id, [])
	if raw is Array:
		for item in (raw as Array):
			arr.append(str(item))
	return arr


func reload_opponent_clips() -> void:
	_load_opponent_clips()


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
	if _fading_out and _pending_clip_id.is_empty() and _voice_queue.is_empty():
		return false
	return _player.playing or not _pending_clip_id.is_empty() or not _voice_queue.is_empty() or _queue_gap_timer > 0.0


func get_queue_size() -> int:
	return _voice_queue.size()


func reset_queued_sequence() -> void:
	last_queued_sequence.clear()


func stop_voice(fade_sec: float = 0.14) -> void:
	_pending_clip_id = ""
	_voice_queue.clear()
	_queue_gap_timer = 0.0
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
		_current_clip_id = ""
		_player.volume_db = 0.0
		_smoothed_peak_level = 0.0
		if _was_speaking_frame:
			_was_speaking_frame = false
			voice_playback_ended.emit()
		return
	_fading_out = true
	_fade_elapsed = 0.0
	_fade_duration = fade_sec
	_fade_start_db = _player.volume_db


func play_stage_briefing(stage_id: String) -> bool:
	if stage_id.is_empty():
		return false
	return _play_clip_id("stage_" + stage_id)


func enqueue_callout(clip_id: String) -> bool:
	if clip_id.is_empty() or not _voice_enabled or _voice_volume <= 0.001:
		return false
	if not _clips.has(clip_id):
		return false
	return _enqueue_clip_id(clip_id)


static func get_pot_pool_for_category(category: String) -> Array[String]:
	match category:
		"clean":
			return POT_CLEAN_POOL
		"jaw_kiss":
			return POT_JAW_KISS_POOL
		"jaw_rattle":
			return POT_JAW_RATTLE_POOL
		"bank":
			return POT_BANK_POOL
		"combo":
			return POT_COMBO_POOL
		"break_pot":
			return POT_BREAK_POOL
		"hot":
			return POT_HOT_POOL
		"great":
			return GREAT_POOL
		_:
			return POT_GENERIC_POOL


func queue_pot_for_category(category: String) -> bool:
	var pool_key := "great" if category == "great" else ("pot_" + category)
	return _queue_from_pool(pool_key, get_pot_pool_for_category(category))


func play_pot_for_category(category: String) -> bool:
	var pool_key := "great" if category == "great" else ("pot_" + category)
	return _play_from_pool(pool_key, get_pot_pool_for_category(category))


func queue_pot() -> bool:
	return _queue_from_pool("pot", POT_POOL)


func queue_great() -> bool:
	return _queue_from_pool("great", GREAT_POOL)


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


func play_pve_start(difficulty: String) -> bool:
	var diff := difficulty.to_lower()
	if diff != "easy" and diff != "medium" and diff != "hard":
		diff = "medium"
	return _play_clip_id("pve_start_" + diff)


func play_pve_ai_turn() -> bool:
	return _play_from_pool("pve_ai_turn", PVE_AI_TURN_POOL)


func queue_pve_ai_turn() -> bool:
	return _queue_from_pool("pve_ai_turn", PVE_AI_TURN_POOL)


func queue_pve_ai_pot() -> bool:
	return _queue_from_pool("pve_ai_pot", PVE_AI_POT_POOL)


func play_pve_ai_miss() -> bool:
	return _play_from_pool("pve_ai_miss", PVE_AI_MISS_POOL)


func play_pve_player_foul() -> bool:
	return _play_from_pool("pve_player_foul", PVE_PLAYER_FOUL_POOL)


func play_pve_result(player_won: bool) -> bool:
	return _play_clip_id("pve_win_player" if player_won else "pve_win_ai")


func play_pvp_match_start(local_starts: bool) -> bool:
	return _play_clip_id("pvp_match_start_you" if local_starts else "pvp_match_start_opp")


func play_pvp_your_turn(ball_in_hand: bool = false) -> bool:
	if ball_in_hand:
		return _play_clip_id("pvp_your_turn_bih")
	return _play_from_pool("pvp_your_turn", PVP_YOUR_TURN_POOL)


func queue_pvp_your_turn(ball_in_hand: bool = false) -> bool:
	if ball_in_hand:
		return _enqueue_clip_id("pvp_your_turn_bih")
	return _queue_from_pool("pvp_your_turn", PVP_YOUR_TURN_POOL)


func play_pvp_opp_turn() -> bool:
	return _play_from_pool("pvp_opp_turn", PVP_OPP_TURN_POOL)


func queue_pvp_opp_turn() -> bool:
	return _queue_from_pool("pvp_opp_turn", PVP_OPP_TURN_POOL)


func play_pvp_result(local_won: bool) -> bool:
	return _play_clip_id("pvp_win" if local_won else "pvp_lose")


func play_opponent_event(
	opponent_id: String,
	event_name: String,
	queue_mode: bool = false
) -> Dictionary:
	var lines := OpponentCatalog.get_voice_lines_for_event(opponent_id, event_name)
	if lines.is_empty():
		return {}

	var pool_key := "opp:%s:%s" % [opponent_id, event_name]
	var loaded_lines: Array[Dictionary] = []
	for ln in lines:
		var cid := str(ln.get("id", ""))
		var key := "%s:%s" % [opponent_id, cid]
		if _opponent_clips.has(key):
			loaded_lines.append(ln)

	var pool: Array[Dictionary] = loaded_lines if not loaded_lines.is_empty() else lines
	var chosen_line := _pick_opponent_line(pool_key, opponent_id, pool)
	if chosen_line.is_empty():
		return {}

	var chosen_id := str(chosen_line.get("id", ""))
	var opp_key := "%s:%s" % [opponent_id, chosen_id]
	var info := chosen_line.duplicate(true)
	info["opponent_id"] = opponent_id
	info["played"] = false
	_last_pool_clip[pool_key] = chosen_id

	if not _voice_enabled or _voice_volume <= 0.001:
		return info

	if not _opponent_clips.has(opp_key):
		return info

	var ok := false
	if queue_mode:
		# Prune any stale non-callout clips so consecutive opponent reactions NEVER pile up;
		# only wait behind an active same-shot announcer callout ("callout_*").
		var kept_queue: Array[String] = []
		for qid in _voice_queue:
			if _is_callout_clip(qid):
				kept_queue.append(qid)
		_voice_queue = kept_queue
		var callout_busy := (
			(_player != null and _player.playing and not _fading_out and _is_callout_clip(_current_clip_id))
			or _is_callout_clip(_pending_clip_id)
			or not _voice_queue.is_empty()
		)
		ok = _enqueue_clip_id(opp_key) if callout_busy else _play_clip_id(opp_key, OPPONENT_INTERRUPT_FADE_SEC)
	else:
		ok = _play_clip_id(opp_key, OPPONENT_INTERRUPT_FADE_SEC)
	info["played"] = ok
	if ok and (not _audio_available or _player == null):
		opponent_line_started.emit(opponent_id, chosen_id, info)
	return info


static func _is_callout_clip(clip_id: String) -> bool:
	return clip_id.begins_with("callout_")


static func _is_opponent_clip(clip_id: String) -> bool:
	return clip_id.contains(":")


func _pick_opponent_line(pool_key: String, opponent_id: String, pool: Array[Dictionary]) -> Dictionary:
	if pool.is_empty():
		return {}
	if pool.size() == 1:
		return pool[0]

	var last_for_pool := str(_last_pool_clip.get(pool_key, ""))
	var candidates: Array[Dictionary] = []
	for ln in pool:
		var cid := str(ln.get("id", ""))
		var opp_key := "%s:%s" % [opponent_id, cid]
		if cid != last_for_pool and opp_key != last_played_id:
			candidates.append(ln)
	if candidates.is_empty():
		for ln in pool:
			if str(ln.get("id", "")) != last_for_pool:
				candidates.append(ln)
	if candidates.is_empty():
		candidates = pool
	return candidates[randi() % candidates.size()]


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


func _queue_from_pool(pool_key: String, pool: Array[String]) -> bool:
	if not _voice_enabled or _voice_volume <= 0.001:
		return false
	var chosen := _pick_clip_id(pool_key, pool)
	if chosen.is_empty():
		return false
	var ok := _enqueue_clip_id(chosen)
	if ok:
		_last_pool_clip[pool_key] = chosen
	return ok


func _has_stream(clip_key: String) -> bool:
	return _clips.has(clip_key) or _opponent_clips.has(clip_key)


func _resolve_stream(clip_key: String) -> AudioStream:
	if _clips.has(clip_key):
		return _clips[clip_key] as AudioStream
	if _opponent_clips.has(clip_key):
		return _opponent_clips[clip_key] as AudioStream
	return null


func _enqueue_clip_id(clip_id: String) -> bool:
	if not _voice_enabled or _voice_volume <= 0.001:
		return false
	if not _has_stream(clip_id):
		return false
	# Avoid back-to-back duplicate queueing of the same announcer callout.
	if not _voice_queue.is_empty() and _voice_queue[_voice_queue.size() - 1] == clip_id:
		return true
	if _voice_queue.size() >= MAX_VOICE_QUEUE:
		return false

	last_queued_sequence.append(clip_id)

	if not _audio_available or _player == null:
		last_played_id = clip_id
		return true

	var busy := _player.playing or _fading_out or not _pending_clip_id.is_empty() or not _voice_queue.is_empty()
	if busy:
		_voice_queue.append(clip_id)
		_queue_gap_timer = QUEUE_GAP_SEC
		return true

	last_played_id = clip_id
	_pending_clip_id = ""
	_fading_out = false
	_queue_gap_timer = 0.0
	_start_player(clip_id)
	return true


func _play_clip_id(clip_id: String, interrupt_fade_sec: float = INTERRUPT_FADE_SEC) -> bool:
	if not _voice_enabled or _voice_volume <= 0.001:
		return false
	if not _has_stream(clip_id):
		return false

	_voice_queue.clear()
	_queue_gap_timer = 0.0
	last_played_id = clip_id
	last_queued_sequence.append(clip_id)

	if not _audio_available or _player == null:
		_current_clip_id = clip_id
		return true

	var eff_fade := clampf(interrupt_fade_sec, 0.015, INTERRUPT_FADE_SEC)
	if _player.playing:
		_pending_clip_id = clip_id
		if _fading_out:
			var remaining := maxf(0.0, _fade_duration - _fade_elapsed)
			if remaining > eff_fade:
				_fade_start_db = _player.volume_db
				_fade_elapsed = 0.0
				_fade_duration = eff_fade
		else:
			_fading_out = true
			_fade_elapsed = 0.0
			_fade_duration = eff_fade
			_fade_start_db = _player.volume_db
		return true

	_pending_clip_id = ""
	_fading_out = false
	_start_player(clip_id)
	return true


func _start_player(clip_id: String) -> void:
	if _player == null or not _has_stream(clip_id):
		return
	var stream := _resolve_stream(clip_id)
	if stream == null:
		return
	_current_clip_id = clip_id
	_player.stream = stream
	_player.volume_db = 0.0
	_player.pitch_scale = 1.0
	CrashDiag.mark("VOICE_START", clip_id)
	_player.play()
	_was_speaking_frame = true
	CrashDiag.mark("VOICE_STARTED", clip_id)
	var sep_idx := clip_id.find(":")
	if sep_idx > 0:
		var opp_id := clip_id.substr(0, sep_idx)
		var raw_cid := clip_id.substr(sep_idx + 1)
		var info := OpponentCatalog.get_voice_line_info(opp_id, raw_cid)
		if info.is_empty():
			info = {"id": raw_cid, "opponent_id": opp_id}
		info["played"] = true
		opponent_line_started.emit(opp_id, raw_cid, info)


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

	_load_opponent_clips()


func _load_opponent_clips() -> void:
	_opponent_clips.clear()
	_opponent_expected_counts.clear()
	_opponent_loaded_counts.clear()
	_opponent_missing_samples.clear()

	for opp in OpponentCatalog.get_all_opponents():
		var opp_id := str(opp.get("id", ""))
		var vdir := str(opp.get("voice_dir", ""))
		if opp_id.is_empty() or vdir.is_empty():
			continue
		if not vdir.ends_with("/"):
			vdir += "/"
		var lines: Array = opp.get("voice_lines", [])
		var expected_cnt := 0
		var loaded_cnt := 0
		var missing_list: Array[String] = []
		for line_var in lines:
			if not (line_var is Dictionary):
				continue
			var cid := str((line_var as Dictionary).get("id", ""))
			if cid.is_empty():
				continue
			expected_cnt += 1
			var fname := cid + ".ogg"
			var path := vdir + fname
			if not ResourceLoader.exists(path):
				missing_list.append(fname)
				continue
			var res: Resource = load(path)
			if res is AudioStream:
				_opponent_clips["%s:%s" % [opp_id, cid]] = res as AudioStream
				loaded_cnt += 1
			else:
				missing_list.append(fname)
		_opponent_expected_counts[opp_id] = expected_cnt
		_opponent_loaded_counts[opp_id] = loaded_cnt
		_opponent_missing_samples[opp_id] = missing_list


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
