class_name MusicManager
extends Node

## Decoupled dual-deck crossfading 4-Tier Adaptive Dynamic BGM manager with a dedicated
## AudioServer bus ("BilliardsMusic" -> "Master", brickwall limiter only, NO reverb),
## shuffled non-repeating Lounge Jazz playlist rotation (opening always on
## velvet_break), Hot-Hand 4-tier adaptive crossfade escalation/cooldown,
## smooth voiceover auto-ducking, Android lifecycle pause/resume, and headless safety.

signal track_changed(track_info: Dictionary)

const MUSIC_BUS := "BilliardsMusic"
const MUSIC_DIR := "res://assets/audio/music/"

const TRACKS: Array[Dictionary] = [
	{
		"id": "velvet_break",
		"file": "bgm_01_velvet_break.ogg",
		"title_cn": "丝绒夜幕 · 醇厚萨克斯",
		"title_en": "Velvet Break - Late Night Sax",
	},
	{
		"id": "chalk_and_amber",
		"file": "bgm_02_chalk_and_amber.ogg",
		"title_cn": "巧粉琥珀 · 爵士电钢",
		"title_en": "Chalk & Amber - Neo-Soul Rhodes",
	},
	{
		"id": "rosewood_smoke",
		"file": "bgm_03_rosewood_smoke.ogg",
		"title_cn": "红木微醺 · 弱音小号",
		"title_en": "Rosewood Smoke - Muted Trumpet",
	},
	{
		"id": "neon_cushion",
		"file": "bgm_04_neon_cushion.ogg",
		"title_cn": "霓虹库边 · 午夜吉他",
		"title_en": "Neon Cushion - Midnight Guitar",
	},
]

const HOT_TRACKS: Dictionary = {
	1: {
		"id": "hot_heating_up",
		"file": "bgm_hot_01_heating_up.ogg",
		"title_cn": "手感升温 · 律动爵士",
		"title_en": "Heating Up - Nu-Jazz Groove",
	},
	2: {
		"id": "hot_fireball",
		"file": "bgm_hot_02_fireball.ogg",
		"title_cn": "手感火热 · 炽燃放克",
		"title_en": "On Fire - Electro-Swing Funk",
	},
	3: {
		"id": "hot_blue_supernova",
		"file": "bgm_hot_03_blue_supernova.ogg",
		"title_cn": "蓝焰无双 · 赛博高潮",
		"title_en": "Unstoppable - Cyber-Jazz Peak",
	},
}

const LOBBY_TRACKS: Array[Dictionary] = [
	{
		"id": "lobby_jianghu",
		"file": "bgm_lobby_01_jianghu.ogg",
		"title_cn": "一杆惊江湖 · 国风江湖",
		"short_cn": "一杆惊江湖",
	},
	{
		"id": "lobby_memphis",
		"file": "bgm_lobby_02_memphis.ogg",
		"title_cn": "八方清台 · 岭南孟菲斯",
		"short_cn": "八方清台",
	},
]

const LOBBY_THEME_MODES: Array[String] = ["both", "jianghu", "memphis", "jazz"]

const SILENT_DB := -60.0
const INITIAL_FADE_IN_SEC := 1.6
const RESUME_FADE_IN_SEC := 0.8
const LOBBY_TRANSITION_FADE_SEC := 1.2
const LOBBY_SKIP_FADE_SEC := 0.6
const AUTO_CROSSFADE_LEAD_SEC := 2.4
const MIN_AUTO_CROSSFADE_LEN_SEC := 8.0
const HOT_FADE_IN_SEC := {
	1: 0.75,
	2: 0.60,
	3: 0.55,
}
const HOT_INSTANT_FADE_SEC := 0.15
const HOT_COOLDOWN_FADE_SEC := 2.0
const HOT_COOLDOWN_INSTANT_SEC := 0.35
const DUCK_TARGET_DB := -7.5
const DUCK_ATTACK_DB_PER_SEC := 32.0
const DUCK_RELEASE_DB_PER_SEC := 10.0

var loaded_track_count: int = 0
var loaded_hot_track_count: int = 0
var loaded_lobby_track_count: int = 0
var current_track_idx: int = 0

var _audio_available: bool = true
var _music_enabled: bool = true
var _dynamic_music_enabled: bool = true
var _music_volume: float = 0.45
var _app_paused: bool = false
var _started: bool = false

var _in_lobby: bool = false
var _lobby_vocal_active: bool = false
var _lobby_theme_mode: String = "both"
var _lobby_track_idx: int = 0

var _requested_hot_tier: int = 0
var _active_hot_tier: int = 0
var _saved_lounge_pos: float = 0.0

var _voice_ducking: bool = false
var _duck_db: float = 0.0

var _streams: Array[AudioStream] = []
var _missing_tracks: Array[String] = []
var _hot_streams: Dictionary = {} # int (1..3) -> AudioStream
var _missing_hot_tracks: Array[String] = []
var _lobby_streams: Array[AudioStream] = []
var _missing_lobby_tracks: Array[String] = []
var _playlist_order: Array[int] = []
var _playlist_pos: int = 0

var _players: Array[AudioStreamPlayer] = []
var _deck_gains: Array[float] = [0.0, 0.0]
var _active_deck: int = 0
var _outgoing_deck: int = 1

var _crossfading: bool = false
var _fading_in_only: bool = false
var _fade_elapsed: float = 0.0
var _fade_duration: float = INITIAL_FADE_IN_SEC
var _fade_start_active_gain: float = 0.0
var _fade_start_outgoing_gain: float = 0.0


func _ready() -> void:
	_load_all_tracks()
	_build_initial_playlist()

	if DisplayServer.get_name() == "headless":
		_audio_available = false
		return

	_ensure_music_bus()

	var player_a := AudioStreamPlayer.new()
	player_a.name = "PlayerA"
	player_a.bus = MUSIC_BUS
	player_a.volume_db = SILENT_DB
	player_a.finished.connect(func() -> void: _on_player_finished(0))
	add_child(player_a)

	var player_b := AudioStreamPlayer.new()
	player_b.name = "PlayerB"
	player_b.bus = MUSIC_BUS
	player_b.volume_db = SILENT_DB
	player_b.finished.connect(func() -> void: _on_player_finished(1))
	add_child(player_b)

	_players = [player_a, player_b]
	_deck_gains = [0.0, 0.0]
	_apply_bus_volume()


func _process(delta: float) -> void:
	# Voiceover auto-ducking ramp runs in both real audio & headless modes.
	var prev_duck := _duck_db
	var target_duck := DUCK_TARGET_DB if _voice_ducking else 0.0
	var ramp_rate := DUCK_ATTACK_DB_PER_SEC if target_duck < _duck_db else DUCK_RELEASE_DB_PER_SEC
	_duck_db = move_toward(_duck_db, target_duck, ramp_rate * delta)
	if _audio_available and not is_equal_approx(prev_duck, _duck_db):
		_apply_bus_volume()

	if not _audio_available or _players.size() < 2 or _app_paused:
		return

	if _crossfading:
		_fade_elapsed += delta
		var frac := clampf(_fade_elapsed / maxf(0.05, _fade_duration), 0.0, 1.0)
		var in_gain := sin(frac * PI * 0.5)
		var out_gain := cos(frac * PI * 0.5)

		if _fading_in_only:
			_set_deck_gain(_active_deck, lerpf(_fade_start_active_gain, 1.0, in_gain))
		else:
			_set_deck_gain(_active_deck, in_gain)
			_set_deck_gain(_outgoing_deck, _fade_start_outgoing_gain * out_gain)

		if frac >= 1.0:
			_crossfading = false
			if not _fading_in_only:
				var out_p := _players[_outgoing_deck]
				out_p.stop()
				out_p.stream_paused = false
				_set_deck_gain(_outgoing_deck, 0.0)
			_fading_in_only = false
			_set_deck_gain(_active_deck, 1.0)

	# Automatic end-of-track crossfade (Lobby Vocal & Lounge Jazz; hot tracks loop seamlessly).
	if _started and _active_hot_tier == 0 and not _crossfading and _music_enabled and _music_volume > 0.001:
		var active_p := _players[_active_deck]
		if active_p.playing and not active_p.stream_paused and active_p.stream != null:
			var stream_len := active_p.stream.get_length()
			if stream_len > MIN_AUTO_CROSSFADE_LEN_SEC:
				var remaining := stream_len - active_p.get_playback_position()
				if remaining <= AUTO_CROSSFADE_LEAD_SEC:
					if _lobby_vocal_active:
						_advance_lobby_track_auto(AUTO_CROSSFADE_LEAD_SEC)
					else:
						next_track(AUTO_CROSSFADE_LEAD_SEC)


func get_loaded_track_count() -> int:
	return loaded_track_count


func get_expected_track_count() -> int:
	return TRACKS.size()


func get_missing_tracks() -> Array[String]:
	return _missing_tracks.duplicate()


func get_loaded_hot_track_count() -> int:
	return loaded_hot_track_count


func get_expected_hot_track_count() -> int:
	return HOT_TRACKS.size()


func get_missing_hot_tracks() -> Array[String]:
	return _missing_hot_tracks.duplicate()


func get_loaded_lobby_track_count() -> int:
	return loaded_lobby_track_count


func get_expected_lobby_track_count() -> int:
	return LOBBY_TRACKS.size()


func get_missing_lobby_tracks() -> Array[String]:
	return _missing_lobby_tracks.duplicate()


func is_lobby_vocal_active() -> bool:
	return _lobby_vocal_active


func is_in_lobby() -> bool:
	return _in_lobby


func get_lobby_theme_mode() -> String:
	return _lobby_theme_mode


func set_lobby_theme_mode(mode: String) -> void:
	var norm := mode.strip_edges().to_lower()
	if not LOBBY_THEME_MODES.has(norm):
		norm = "both"
	_lobby_theme_mode = norm
	if not _in_lobby:
		return
	if norm == "jazz":
		if _lobby_vocal_active:
			_transition_to_lounge(LOBBY_TRANSITION_FADE_SEC, false)
		return
	if loaded_lobby_track_count <= 0:
		return
	var target_idx := _resolve_lobby_idx_for_mode(norm)
	if _lobby_vocal_active and _lobby_track_idx == target_idx:
		return
	var fade_sec := LOBBY_SKIP_FADE_SEC if _lobby_vocal_active else LOBBY_TRANSITION_FADE_SEC
	_transition_to_lobby_track(target_idx, fade_sec, false)


func set_lobby_mode(in_lobby: bool, instant: bool = false) -> void:
	_in_lobby = in_lobby
	if in_lobby:
		_requested_hot_tier = 0
		_active_hot_tier = 0
		var want_vocal := (_lobby_theme_mode != "jazz") and (loaded_lobby_track_count > 0)
		if want_vocal:
			var target_idx := _resolve_lobby_idx_for_mode(_lobby_theme_mode)
			if _lobby_vocal_active and _lobby_track_idx == target_idx and _started:
				return
			var fade_sec := INITIAL_FADE_IN_SEC if instant else LOBBY_TRANSITION_FADE_SEC
			_transition_to_lobby_track(target_idx, fade_sec, instant)
		else:
			if _lobby_vocal_active:
				_transition_to_lounge(INITIAL_FADE_IN_SEC if instant else LOBBY_TRANSITION_FADE_SEC, instant)
			elif not _started:
				start_playback()
	else:
		if not _lobby_vocal_active:
			return
		_transition_to_lounge(INITIAL_FADE_IN_SEC if instant else LOBBY_TRANSITION_FADE_SEC, instant)


func next_lobby_track(fade_sec: float = LOBBY_SKIP_FADE_SEC) -> Dictionary:
	if loaded_lobby_track_count <= 0 or LOBBY_TRACKS.is_empty():
		return next_track(fade_sec)
	var target_idx := _lobby_track_idx
	if _lobby_vocal_active:
		target_idx = _pick_next_loaded_lobby_idx(_lobby_track_idx)
	else:
		target_idx = clampi(_lobby_track_idx, 0, LOBBY_TRACKS.size() - 1)
		if _get_lobby_stream(target_idx) == null:
			target_idx = _pick_first_loaded_lobby_idx()
	_transition_to_lobby_track(target_idx, maxf(0.15, fade_sec), false)
	return get_current_track_info()


func get_hot_tier() -> int:
	return _active_hot_tier


func get_requested_hot_tier() -> int:
	return _requested_hot_tier


func is_dynamic_music_enabled() -> bool:
	return _dynamic_music_enabled


func set_dynamic_music_enabled(enabled: bool) -> void:
	if _dynamic_music_enabled == enabled:
		return
	_dynamic_music_enabled = enabled
	_apply_hot_tier_transition(false)


func set_hot_tier(tier: int, instant: bool = false) -> void:
	_requested_hot_tier = clampi(tier, 0, 3)
	_apply_hot_tier_transition(instant)


func get_current_track_info() -> Dictionary:
	if _lobby_vocal_active and not LOBBY_TRACKS.is_empty():
		var lidx := clampi(_lobby_track_idx, 0, LOBBY_TRACKS.size() - 1)
		var lobby_info: Dictionary = LOBBY_TRACKS[lidx].duplicate()
		lobby_info["tier"] = -1
		lobby_info["category"] = "lobby_vocal"
		lobby_info["is_lobby_vocal"] = true
		return lobby_info
	if _active_hot_tier > 0 and HOT_TRACKS.has(_active_hot_tier):
		var hot_info: Dictionary = (HOT_TRACKS[_active_hot_tier] as Dictionary).duplicate()
		hot_info["tier"] = _active_hot_tier
		hot_info["category"] = "hot"
		hot_info["is_lobby_vocal"] = false
		return hot_info
	if TRACKS.is_empty():
		return {}
	var idx := clampi(current_track_idx, 0, TRACKS.size() - 1)
	var lounge_info: Dictionary = TRACKS[idx].duplicate()
	lounge_info["tier"] = 0
	lounge_info["category"] = "lounge"
	lounge_info["is_lobby_vocal"] = false
	return lounge_info


func get_current_track_display() -> String:
	var info := get_current_track_info()
	if info.is_empty():
		return ""
	var cn := str(info.get("title_cn", ""))
	var en := str(info.get("title_en", ""))
	if en.is_empty():
		return cn
	return "%s (%s)" % [cn, en]


func is_voice_ducking() -> bool:
	return _voice_ducking


func get_duck_db() -> float:
	return _duck_db


func is_app_paused() -> bool:
	return _app_paused


func set_voice_ducking(active: bool) -> void:
	_voice_ducking = active


func set_app_paused(paused: bool) -> void:
	if _app_paused == paused:
		return
	_app_paused = paused
	if not _audio_available or _players.size() < 2:
		return

	if _app_paused:
		for p in _players:
			if p.playing:
				p.stream_paused = true
	else:
		if _music_enabled and _music_volume > 0.001:
			var active_p := _players[_active_deck]
			if active_p.playing and active_p.stream_paused:
				active_p.stream_paused = false
				if _crossfading and not _fading_in_only:
					var out_p := _players[_outgoing_deck]
					if out_p.playing and out_p.stream_paused:
						out_p.stream_paused = false
			elif _started and not active_p.playing:
				_start_deck_fade_in_stream(_active_deck, _get_active_stream(), RESUME_FADE_IN_SEC)


func set_music_settings(enabled: bool, volume: float) -> void:
	var was_audible := _music_enabled and _music_volume > 0.001
	_music_enabled = enabled
	_music_volume = clampf(volume, 0.0, 1.0)
	var now_audible := _music_enabled and _music_volume > 0.001

	if not _audio_available or _players.size() < 2:
		return

	_apply_bus_volume()

	if not now_audible:
		for p in _players:
			if p.playing:
				p.stream_paused = true
	elif not was_audible and _started and not _app_paused:
		var active_p := _players[_active_deck]
		var out_p := _players[_outgoing_deck]
		if out_p.playing:
			out_p.stop()
			out_p.stream_paused = false
			_set_deck_gain(_outgoing_deck, 0.0)
		if active_p.playing and active_p.stream_paused:
			active_p.stream_paused = false
			_set_deck_gain(_active_deck, 0.0)
			_crossfading = true
			_fading_in_only = true
			_fade_elapsed = 0.0
			_fade_duration = RESUME_FADE_IN_SEC
			_fade_start_active_gain = 0.0
		elif not active_p.playing:
			_start_deck_fade_in_stream(_active_deck, _get_active_stream(), RESUME_FADE_IN_SEC)


func get_music_settings() -> Dictionary:
	return {
		"enabled": _music_enabled,
		"volume": _music_volume,
		"dynamic_hot_music": _dynamic_music_enabled,
		"lobby_theme_mode": _lobby_theme_mode,
	}


func start_playback() -> void:
	if _started:
		return
	_started = true
	if _playlist_order.is_empty():
		_build_initial_playlist()
	current_track_idx = _playlist_order[_playlist_pos]

	if _audio_available and _players.size() >= 2 and _music_enabled and _music_volume > 0.001 and not _app_paused:
		_start_deck_fade_in_stream(_active_deck, _get_active_stream(), INITIAL_FADE_IN_SEC)

	track_changed.emit(get_current_track_info())


func next_track(fade_sec: float = 1.1) -> Dictionary:
	var prev_idx := current_track_idx
	if _playlist_order.is_empty():
		_build_initial_playlist()
	else:
		_playlist_pos += 1
		if _playlist_pos >= _playlist_order.size():
			_reshuffle_cycle(prev_idx)
			_playlist_pos = 0

	current_track_idx = _playlist_order[_playlist_pos]
	_lobby_vocal_active = false
	_active_hot_tier = 0
	_requested_hot_tier = 0
	_saved_lounge_pos = 0.0
	_started = true

	if _audio_available and _players.size() >= 2:
		if _music_enabled and _music_volume > 0.001 and not _app_paused:
			var next_stream := _get_stream(current_track_idx)
			if next_stream != null:
				var active_p := _players[_active_deck]
				if active_p.playing and not active_p.stream_paused:
					_begin_crossfade_stream(next_stream, fade_sec, 0.0)
				else:
					_start_deck_fade_in_stream(_active_deck, next_stream, maxf(0.15, fade_sec), 0.0)
		else:
			_crossfading = false
			_fading_in_only = false
			for p in _players:
				p.stop()
				p.stream_paused = false
			_set_deck_gain(0, 0.0)
			_set_deck_gain(1, 0.0)

	var info := get_current_track_info()
	track_changed.emit(info)
	return info


func _resolve_effective_hot_tier(requested: int) -> int:
	if _lobby_vocal_active:
		return 0
	var clamped := clampi(requested, 0, 3)
	if clamped <= 0 or not _dynamic_music_enabled:
		return 0
	if _hot_streams.get(clamped) != null:
		return clamped
	return 0


func _resolve_lobby_idx_for_mode(mode: String) -> int:
	if LOBBY_TRACKS.is_empty():
		return 0
	var desired := clampi(_lobby_track_idx, 0, LOBBY_TRACKS.size() - 1)
	if mode == "jianghu":
		desired = 0
	elif mode == "memphis":
		desired = mini(1, LOBBY_TRACKS.size() - 1)
	if _get_lobby_stream(desired) != null:
		return desired
	return _pick_first_loaded_lobby_idx()


func _pick_first_loaded_lobby_idx() -> int:
	for i in range(_lobby_streams.size()):
		if _lobby_streams[i] != null:
			return i
	return 0


func _pick_next_loaded_lobby_idx(cur_idx: int) -> int:
	var n := LOBBY_TRACKS.size()
	if n <= 1:
		return 0
	for step in range(1, n + 1):
		var cand := (cur_idx + step) % n
		if _get_lobby_stream(cand) != null:
			return cand
	return clampi(cur_idx, 0, n - 1)


func _transition_to_lobby_track(target_idx: int, fade_sec: float, soft_start: bool) -> void:
	if not _lobby_vocal_active and _active_hot_tier == 0 and _started:
		_capture_lounge_position()
	_lobby_track_idx = clampi(target_idx, 0, maxi(0, LOBBY_TRACKS.size() - 1))
	_lobby_vocal_active = true
	_active_hot_tier = 0
	_requested_hot_tier = 0
	_started = true

	if _audio_available and _players.size() >= 2:
		if _music_enabled and _music_volume > 0.001 and not _app_paused:
			var target_stream := _get_lobby_stream(_lobby_track_idx)
			if target_stream != null:
				var active_p := _players[_active_deck]
				if not soft_start and active_p.playing and not active_p.stream_paused:
					_begin_crossfade_stream(target_stream, fade_sec, 0.0)
				else:
					_start_deck_fade_in_stream(_active_deck, target_stream, maxf(0.15, fade_sec), 0.0)
		else:
			_stop_all_decks_silent()

	track_changed.emit(get_current_track_info())


func _transition_to_lounge(fade_sec: float, soft_start: bool) -> void:
	_lobby_vocal_active = false
	_active_hot_tier = 0
	_requested_hot_tier = 0
	if _playlist_order.is_empty():
		_build_initial_playlist()
	current_track_idx = _playlist_order[_playlist_pos]
	_started = true

	if _audio_available and _players.size() >= 2:
		if _music_enabled and _music_volume > 0.001 and not _app_paused:
			var target_stream := _get_stream(current_track_idx)
			if target_stream != null:
				var active_p := _players[_active_deck]
				if not soft_start and active_p.playing and not active_p.stream_paused:
					_begin_crossfade_stream(target_stream, fade_sec, _saved_lounge_pos)
				else:
					_start_deck_fade_in_stream(_active_deck, target_stream, maxf(0.15, fade_sec), _saved_lounge_pos)
		else:
			_stop_all_decks_silent()

	track_changed.emit(get_current_track_info())


func _advance_lobby_track_auto(fade_sec: float) -> void:
	if not _lobby_vocal_active or loaded_lobby_track_count <= 0:
		next_track(fade_sec)
		return
	var next_idx := _lobby_track_idx
	if _lobby_theme_mode == "both":
		next_idx = _pick_next_loaded_lobby_idx(_lobby_track_idx)
	_transition_to_lobby_track(next_idx, fade_sec, false)


func _stop_all_decks_silent() -> void:
	_crossfading = false
	_fading_in_only = false
	for p in _players:
		p.stop()
		p.stream_paused = false
	_set_deck_gain(0, 0.0)
	_set_deck_gain(1, 0.0)


func _capture_lounge_position() -> void:
	if not _audio_available or _players.size() < 2:
		return
	var active_p := _players[_active_deck]
	if active_p.playing and active_p.stream != null:
		_saved_lounge_pos = _clamp_stream_pos(active_p.stream, active_p.get_playback_position())


func _clamp_stream_pos(stream: AudioStream, pos: float) -> float:
	if stream == null or pos <= 0.0:
		return 0.0
	var length := stream.get_length()
	if length <= 0.5 or pos >= length - 0.5:
		return 0.0
	return pos


func _get_active_stream() -> AudioStream:
	if _lobby_vocal_active:
		var ls := _get_lobby_stream(_lobby_track_idx)
		if ls != null:
			return ls
	if _active_hot_tier > 0:
		return _hot_streams.get(_active_hot_tier, null) as AudioStream
	return _get_stream(current_track_idx)


func _apply_hot_tier_transition(instant: bool) -> void:
	var old_tier := _active_hot_tier
	var new_tier := _resolve_effective_hot_tier(_requested_hot_tier)
	if new_tier == old_tier:
		return

	if old_tier == 0 and new_tier > 0:
		_capture_lounge_position()

	_active_hot_tier = new_tier

	if _audio_available and _players.size() >= 2 and _started:
		if _music_enabled and _music_volume > 0.001 and not _app_paused:
			var target_stream: AudioStream = null
			var fade_sec := 0.75
			var start_pos := 0.0

			if new_tier > 0:
				target_stream = _hot_streams.get(new_tier, null) as AudioStream
				fade_sec = HOT_INSTANT_FADE_SEC if instant else float(HOT_FADE_IN_SEC.get(new_tier, 0.65))
				start_pos = 0.0
			else:
				target_stream = _get_stream(current_track_idx)
				fade_sec = HOT_COOLDOWN_INSTANT_SEC if instant else HOT_COOLDOWN_FADE_SEC
				start_pos = _saved_lounge_pos

			if target_stream != null:
				var active_p := _players[_active_deck]
				if active_p.playing and not active_p.stream_paused:
					_begin_crossfade_stream(target_stream, fade_sec, start_pos)
				else:
					_start_deck_fade_in_stream(_active_deck, target_stream, maxf(0.15, fade_sec), start_pos)
		else:
			_crossfading = false
			_fading_in_only = false
			for p in _players:
				p.stop()
				p.stream_paused = false
			_set_deck_gain(0, 0.0)
			_set_deck_gain(1, 0.0)

	track_changed.emit(get_current_track_info())


func _begin_crossfade(track_idx: int, fade_sec: float) -> void:
	_begin_crossfade_stream(_get_stream(track_idx), fade_sec, 0.0)


func _begin_crossfade_stream(next_stream: AudioStream, fade_sec: float, start_pos: float = 0.0) -> void:
	if next_stream == null:
		return

	var old_active := _active_deck
	var new_active := 1 - _active_deck

	# Ensure the standby deck is cleanly stopped before swapping into it.
	var new_p := _players[new_active]
	new_p.stop()
	new_p.stream_paused = false

	_outgoing_deck = old_active
	_active_deck = new_active
	_fade_start_outgoing_gain = maxf(0.0, _deck_gains[_outgoing_deck])
	_fade_start_active_gain = 0.0
	_fade_elapsed = 0.0
	_fade_duration = maxf(0.05, fade_sec)
	_fading_in_only = false
	_crossfading = true

	new_p.stream = next_stream
	_set_deck_gain(_active_deck, 0.0)
	var seek_pos := _clamp_stream_pos(next_stream, start_pos)
	new_p.play(seek_pos)


func _start_deck_fade_in(deck_idx: int, track_idx: int, fade_sec: float) -> void:
	_start_deck_fade_in_stream(deck_idx, _get_stream(track_idx), fade_sec, 0.0)


func _start_deck_fade_in_stream(deck_idx: int, stream: AudioStream, fade_sec: float, start_pos: float = 0.0) -> void:
	if stream == null:
		return

	var other_deck := 1 - deck_idx
	var other_p := _players[other_deck]
	other_p.stop()
	other_p.stream_paused = false
	_set_deck_gain(other_deck, 0.0)

	_active_deck = deck_idx
	_outgoing_deck = other_deck
	var p := _players[deck_idx]
	p.stop()
	p.stream_paused = false
	p.stream = stream
	_set_deck_gain(deck_idx, 0.0)
	var seek_pos := _clamp_stream_pos(stream, start_pos)
	p.play(seek_pos)

	_crossfading = true
	_fading_in_only = true
	_fade_elapsed = 0.0
	_fade_duration = maxf(0.05, fade_sec)
	_fade_start_active_gain = 0.0
	_fade_start_outgoing_gain = 0.0


func _on_player_finished(deck_idx: int) -> void:
	if not _audio_available or deck_idx != _active_deck:
		return
	if _active_hot_tier > 0:
		return
	if _crossfading or _app_paused or not _started:
		return
	if not _music_enabled or _music_volume <= 0.001:
		return
	if _lobby_vocal_active:
		_advance_lobby_track_auto(1.1)
	else:
		next_track(1.1)


func _build_initial_playlist() -> void:
	_playlist_order.clear()
	if TRACKS.is_empty():
		_playlist_pos = 0
		current_track_idx = 0
		return
	_playlist_order.append(0)
	var rest: Array[int] = []
	for i in range(1, TRACKS.size()):
		rest.append(i)
	rest.shuffle()
	for idx in rest:
		_playlist_order.append(idx)
	_playlist_pos = 0
	current_track_idx = _playlist_order[0]


func _reshuffle_cycle(last_played_idx: int) -> void:
	var new_order: Array[int] = []
	for i in range(TRACKS.size()):
		new_order.append(i)
	new_order.shuffle()
	if new_order.size() > 1 and new_order[0] == last_played_idx:
		var swap_pos := 1 + (randi() % (new_order.size() - 1))
		var tmp := new_order[0]
		new_order[0] = new_order[swap_pos]
		new_order[swap_pos] = tmp
	_playlist_order = new_order


func _load_all_tracks() -> void:
	loaded_track_count = 0
	loaded_hot_track_count = 0
	loaded_lobby_track_count = 0
	_missing_tracks.clear()
	_streams.clear()
	_hot_streams.clear()
	_missing_hot_tracks.clear()
	_lobby_streams.clear()
	_missing_lobby_tracks.clear()

	for entry in TRACKS:
		var filename := str(entry.get("file", ""))
		var path := MUSIC_DIR + filename
		if not ResourceLoader.exists(path):
			_missing_tracks.append(filename)
			_streams.append(null)
			push_warning("Missing music asset: " + path)
			continue
		var res: Resource = load(path)
		if res is AudioStream:
			var stream := res as AudioStream
			if stream is AudioStreamOggVorbis:
				(stream as AudioStreamOggVorbis).loop = false
			_streams.append(stream)
			loaded_track_count += 1
		else:
			_missing_tracks.append(filename)
			_streams.append(null)
			push_warning("Music asset is not AudioStream: " + path)

	for tier in [1, 2, 3]:
		var hot_entry: Dictionary = HOT_TRACKS[tier]
		var hot_file := str(hot_entry.get("file", ""))
		var hot_path := MUSIC_DIR + hot_file
		if not ResourceLoader.exists(hot_path):
			_missing_hot_tracks.append(hot_file)
			push_warning("Missing dynamic hot music asset: " + hot_path)
			continue
		var hres: Resource = load(hot_path)
		if hres is AudioStream:
			var hstream := hres as AudioStream
			if hstream is AudioStreamOggVorbis:
				(hstream as AudioStreamOggVorbis).loop = true
			_hot_streams[tier] = hstream
			loaded_hot_track_count += 1
		else:
			_missing_hot_tracks.append(hot_file)
			push_warning("Dynamic hot music asset is not AudioStream: " + hot_path)

	for lentry in LOBBY_TRACKS:
		var lfile := str(lentry.get("file", ""))
		var lpath := MUSIC_DIR + lfile
		if not ResourceLoader.exists(lpath):
			_missing_lobby_tracks.append(lfile)
			_lobby_streams.append(null)
			push_warning("Missing lobby vocal music asset: " + lpath)
			continue
		var lres: Resource = load(lpath)
		if lres is AudioStream:
			var lstream := lres as AudioStream
			if lstream is AudioStreamOggVorbis:
				(lstream as AudioStreamOggVorbis).loop = false
			_lobby_streams.append(lstream)
			loaded_lobby_track_count += 1
		else:
			_missing_lobby_tracks.append(lfile)
			_lobby_streams.append(null)
			push_warning("Lobby vocal music asset is not AudioStream: " + lpath)


func _get_stream(idx: int) -> AudioStream:
	if idx < 0 or idx >= _streams.size():
		return null
	return _streams[idx]


func _get_lobby_stream(idx: int) -> AudioStream:
	if idx < 0 or idx >= _lobby_streams.size():
		return null
	return _lobby_streams[idx]


func _ensure_music_bus() -> void:
	var bus_idx := AudioServer.get_bus_index(MUSIC_BUS)
	if bus_idx >= 0:
		return
	AudioServer.add_bus()
	bus_idx = AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus_idx, MUSIC_BUS)
	AudioServer.set_bus_send(bus_idx, "Master")

	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(bus_idx, limiter)


func _apply_bus_volume() -> void:
	if not _audio_available:
		return
	var bus_idx := AudioServer.get_bus_index(MUSIC_BUS)
	if bus_idx < 0:
		return
	var muted := (not _music_enabled) or (_music_volume <= 0.001)
	AudioServer.set_bus_mute(bus_idx, muted)
	AudioServer.set_bus_volume_db(bus_idx, linear_to_db(maxf(0.001, _music_volume)) + _duck_db)


func _set_deck_gain(deck_idx: int, gain: float) -> void:
	var clamped := clampf(gain, 0.0, 1.0)
	_deck_gains[deck_idx] = clamped
	if deck_idx >= 0 and deck_idx < _players.size():
		_players[deck_idx].volume_db = SILENT_DB if clamped <= 0.001 else linear_to_db(clamped)
