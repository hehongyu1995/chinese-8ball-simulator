class_name ProceduralAudio
extends Node

## Studio-realistic billiard SFX engine powered by mastered CC0 recorded WAV samples
## with velocity layering, anti-repetition, 3D spatial positioning, room reverb,
## break limiting, and continuous velocity-modulated cloth rolling bed.

const SFX_BUS := "BilliardsSFX"
const AUDIO_DIR := "res://assets/audio/"
const POOL_SIZE := 16
const MOBILE_POOL_SIZE := 10
const UI_POOL_SIZE := 6
const UI_SAMPLE_RATE := 22050

const EXPECTED_FILES: Array[String] = [
	"cue_strike_1.wav",
	"cue_strike_2.wav",
	"cue_strike_3.wav",
	"cue_strike_hard.wav",
	"ball_hit_soft_1.wav",
	"ball_hit_soft_2.wav",
	"ball_hit_med_1.wav",
	"ball_hit_med_2.wav",
	"ball_hit_med_3.wav",
	"ball_hit_hard_1.wav",
	"ball_hit_hard_2.wav",
	"cushion_1.wav",
	"cushion_2.wav",
	"cushion_3.wav",
	"jaw_hit_1.wav",
	"jaw_hit_2.wav",
	"pocket_drop_1.wav",
	"pocket_drop_2.wav",
	"pocket_drop_3.wav",
	"cloth_roll_loop.wav",
]

var loaded_sample_count: int = 0
var total_stinger_plays: int = 0
var last_stinger_id: String = ""
var total_ui_sfx_plays: int = 0
var last_ui_sfx_id: String = ""
var _enabled: bool = true
var _players: Array[AudioStreamPlayer3D] = []
var _next_player: int = 0
var _ui_players: Array[AudioStreamPlayer] = []
var _next_ui_player: int = 0
var _ui_last_play_ms: Dictionary = {}
var _roll_player: AudioStreamPlayer = null
var _ui_chime_player: AudioStreamPlayer = null
var _stinger_player: AudioStreamPlayer = null
var _sfx_chime: AudioStreamWAV = null
var _sfx_miscue: AudioStreamWAV = null
var _sfx_ignite_t1: AudioStreamWAV = null
var _sfx_ignite_t2: AudioStreamWAV = null
var _sfx_ignite_t3: AudioStreamWAV = null
var _sfx_hot_cooldown: AudioStreamWAV = null
var _sfx_ui_tap: AudioStreamWAV = null
var _sfx_ui_tab: AudioStreamWAV = null
var _sfx_ui_confirm: AudioStreamWAV = null
var _sfx_ui_back: AudioStreamWAV = null
var _sfx_ui_open: AudioStreamWAV = null
var _sfx_ui_match_start: AudioStreamWAV = null
var _sfx_rush_tick: AudioStreamWAV = null
var _sfx_rush_tick_urgent: AudioStreamWAV = null
var _sfx_rush_bonus: AudioStreamWAV = null
var _sfx_ui_unlock_stinger: AudioStreamWAV = null
var _roll_db: float = -60.0

var _sfx_cue: Array[AudioStreamWAV] = []
var _sfx_cue_hard: AudioStreamWAV = null
var _sfx_ball_soft: Array[AudioStreamWAV] = []
var _sfx_ball_med: Array[AudioStreamWAV] = []
var _sfx_ball_hard: Array[AudioStreamWAV] = []
var _sfx_cushion: Array[AudioStreamWAV] = []
var _sfx_jaw: Array[AudioStreamWAV] = []
var _sfx_pocket: Array[AudioStreamWAV] = []
var _sfx_roll: AudioStreamWAV = null

var _missing_samples: Array[String] = []
var _last_variant_idx: Dictionary = {}
var _recent_hit_times_ms: Array[int] = []
var _last_hit_time_ms: int = -1000
var _last_hit_impulse: float = 0.0
var _recent_cushion_times_ms: Array[int] = []
var _last_cushion_time_ms: int = -1000
var _last_cushion_impulse: float = 0.0
var _recent_jaw_times_ms: Array[int] = []
var _last_jaw_time_ms: int = -1000
var _last_jaw_impulse: float = 0.0
var _master_volume: float = 1.0
var _sfx_volume: float = 1.0
var _roll_volume: float = 1.0
var _cue_pitch_mult: float = 1.0
var _cushion_pitch_mult: float = 1.0
var _roll_gain_mult: float = 1.0


func _ready() -> void:
	_load_all_samples()
	_sfx_chime = _synthesize_callout_chime_wav()
	_sfx_miscue = _synthesize_miscue_wav()
	_sfx_ignite_t1 = _synthesize_ignite_t1_wav()
	_sfx_ignite_t2 = _synthesize_ignite_t2_wav()
	_sfx_ignite_t3 = _synthesize_ignite_t3_wav()
	_sfx_hot_cooldown = _synthesize_hot_cooldown_wav()
	_synthesize_street_ui_bank()

	if DisplayServer.get_name() == "headless":
		_enabled = false
		return

	_ensure_audio_bus()

	var pool_sz := MOBILE_POOL_SIZE if GraphicsSettings.is_mobile_platform() else POOL_SIZE
	for i in range(pool_sz):
		var p := AudioStreamPlayer3D.new()
		p.name = "SfxPlayer3D_%d" % i
		p.bus = SFX_BUS
		p.unit_size = 3.2
		p.max_db = 3.0
		p.attenuation_filter_cutoff_hz = 18000.0
		p.max_distance = 12.0
		p.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_DISTANCE
		add_child(p)
		_players.append(p)

	for i in range(UI_POOL_SIZE):
		var up := AudioStreamPlayer.new()
		up.name = "UiSfxPlayer_%d" % i
		up.bus = SFX_BUS
		add_child(up)
		_ui_players.append(up)

	_roll_player = AudioStreamPlayer.new()
	_roll_player.name = "ClothRollPlayer"
	_roll_player.bus = SFX_BUS
	_roll_player.stream = _sfx_roll
	_roll_player.volume_db = -60.0
	add_child(_roll_player)

	_ui_chime_player = AudioStreamPlayer.new()
	_ui_chime_player.name = "CalloutChimePlayer"
	_ui_chime_player.bus = SFX_BUS
	_ui_chime_player.stream = _sfx_chime
	add_child(_ui_chime_player)

	_stinger_player = AudioStreamPlayer.new()
	_stinger_player.name = "HotStingerPlayer"
	_stinger_player.bus = SFX_BUS
	add_child(_stinger_player)

	_apply_master_bus_volume()


func set_volumes(master: float, sfx: float, roll: float) -> void:
	_master_volume = clampf(master, 0.0, 1.0)
	_sfx_volume = clampf(sfx, 0.0, 1.0)
	_roll_volume = clampf(roll, 0.0, 1.0)
	_apply_master_bus_volume()
	if _roll_volume <= 0.001 or _master_volume <= 0.001:
		stop_rolling()


func get_volumes() -> Dictionary:
	return {
		"master": _master_volume,
		"sfx": _sfx_volume,
		"roll": _roll_volume,
	}


func set_equipment_audio_profile(table_audio: Dictionary, cue_audio: Dictionary, tip_audio: Dictionary) -> void:
	var cue_pitch := float(cue_audio.get("cue_pitch", 1.0))
	var tip_pitch := float(tip_audio.get("cue_pitch", 1.0))
	var cushion_pitch := float(table_audio.get("cushion_pitch", 1.0))
	var roll_gain := float(table_audio.get("roll_gain", 1.0))
	_cue_pitch_mult = clampf(cue_pitch * tip_pitch, 0.85, 1.20)
	_cushion_pitch_mult = clampf(cushion_pitch, 0.85, 1.18)
	_roll_gain_mult = clampf(roll_gain, 0.75, 1.25)


func get_equipment_audio_profile() -> Dictionary:
	return {
		"cue_pitch_mult": _cue_pitch_mult,
		"cushion_pitch_mult": _cushion_pitch_mult,
		"roll_gain_mult": _roll_gain_mult,
	}


func _apply_master_bus_volume() -> void:
	if not _enabled:
		return
	var master_idx := AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, _master_volume <= 0.001)
		AudioServer.set_bus_volume_db(master_idx, linear_to_db(maxf(0.001, _master_volume)))


func get_loaded_sample_count() -> int:
	return loaded_sample_count


func get_expected_sample_count() -> int:
	return EXPECTED_FILES.size()


func get_missing_samples() -> Array[String]:
	return _missing_samples.duplicate()


func play_cue_strike(speed: float, pos: Vector3 = Vector3.ZERO) -> void:
	var stream: AudioStreamWAV = _sfx_cue_hard if (speed >= 6.8 and _sfx_cue_hard != null) else _pick_variant("cue", _sfx_cue)
	var gain := pow(clampf(speed / 10.0, 0.08, 1.0), 0.72)
	var pitch := (0.97 + randf() * 0.06) * _cue_pitch_mult
	_play_3d(stream, pos, gain, pitch)


func play_miscue(speed_mps: float, grip_factor: float = 0.5, pos: Vector3 = Vector3.ZERO) -> void:
	if _sfx_miscue == null:
		return
	var gf := clampf(grip_factor, 0.0, 1.0)
	var gain := clampf(pow(clampf(speed_mps / 8.0, 0.14, 1.0), 0.65) * lerpf(1.05, 0.82, gf), 0.18, 1.0)
	var pitch := clampf(lerpf(1.16, 0.94, gf) * (0.96 + randf() * 0.08) * _cue_pitch_mult, 0.78, 1.38)
	_play_3d(_sfx_miscue, pos, gain, pitch)


func play_ball_hit(impulse: float, pos: Vector3 = Vector3.ZERO) -> void:
	var now_ms := Time.get_ticks_msec()
	_prune_recent_times(_recent_hit_times_ms, now_ms, 25)
	if _recent_hit_times_ms.size() >= 4:
		return
	if now_ms - _last_hit_time_ms < 5 and impulse <= _last_hit_impulse:
		return

	_last_hit_time_ms = now_ms
	_last_hit_impulse = impulse
	_recent_hit_times_ms.append(now_ms)

	var stream: AudioStreamWAV = null
	if impulse < 0.16:
		stream = _pick_variant("ball_soft", _sfx_ball_soft)
	elif impulse < 0.45:
		stream = _pick_variant("ball_med", _sfx_ball_med)
	else:
		stream = _pick_variant("ball_hard", _sfx_ball_hard)

	var gain := clampf(pow(impulse * 1.15, 0.62), 0.10, 1.0)
	var pitch := lerpf(0.96, 1.01, clampf(impulse / 1.2, 0.0, 1.0)) + randf() * 0.03
	_play_3d(stream, pos, gain, pitch)


func play_cushion(impulse: float, pos: Vector3 = Vector3.ZERO) -> void:
	var now_ms := Time.get_ticks_msec()
	_prune_recent_times(_recent_cushion_times_ms, now_ms, 25)
	if _recent_cushion_times_ms.size() >= 3:
		return
	if now_ms - _last_cushion_time_ms < 8 and impulse <= _last_cushion_impulse:
		return

	_last_cushion_time_ms = now_ms
	_last_cushion_impulse = impulse
	_recent_cushion_times_ms.append(now_ms)

	var stream := _pick_variant("cushion", _sfx_cushion)
	var gain := clampf(pow(impulse * 0.95, 0.65), 0.08, 0.92)
	var pitch := (0.95 + randf() * 0.10) * _cushion_pitch_mult
	_play_3d(stream, pos, gain, pitch)


func play_jaw(impulse: float, pos: Vector3 = Vector3.ZERO) -> void:
	var now_ms := Time.get_ticks_msec()
	_prune_recent_times(_recent_jaw_times_ms, now_ms, 25)
	if _recent_jaw_times_ms.size() >= 3:
		return
	if now_ms - _last_jaw_time_ms < 8 and impulse <= _last_jaw_impulse:
		return

	_last_jaw_time_ms = now_ms
	_last_jaw_impulse = impulse
	_recent_jaw_times_ms.append(now_ms)

	var stream := _pick_variant("jaw", _sfx_jaw)
	var gain := clampf(pow(impulse * 1.05, 0.65), 0.10, 0.95)
	var pitch := 0.96 + randf() * 0.10
	_play_3d(stream, pos, gain, pitch)


func play_pocket(pos: Vector3 = Vector3.ZERO) -> void:
	var stream := _pick_variant("pocket", _sfx_pocket)
	_play_3d(stream, pos, 0.86, 0.96 + randf() * 0.08)


func play_callout_chime(tier: int = 1, streak: int = 1) -> void:
	if not _enabled or _ui_chime_player == null or _sfx_chime == null:
		return
	if _sfx_volume <= 0.001 or _master_volume <= 0.001:
		return
	var st_step := clampi(streak - 1, 0, 6)
	var pitch := 0.96 + float(st_step) * 0.068 + float(clampi(tier - 1, 0, 3)) * 0.025
	var gain := clampf((0.26 + float(clampi(tier, 1, 4)) * 0.045) * _sfx_volume, 0.05, 0.55)
	_ui_chime_player.stream = _sfx_chime
	_ui_chime_player.pitch_scale = pitch
	_ui_chime_player.volume_db = linear_to_db(gain)
	_ui_chime_player.play()


func _synthesize_callout_chime_wav() -> AudioStreamWAV:
	# Synthesizes a clean, crystalline 2-note major-fifth arcade flourish (~0.28s mono 16-bit PCM).
	var sample_rate := 22050
	var num_samples := int(sample_rate * 0.28)
	var pcm := PackedByteArray()
	pcm.resize(num_samples * 2)
	var f1 := 880.0   # A5
	var f2 := 1318.51 # E6
	var f3 := 1760.0  # A6 shimmer
	for i in range(num_samples):
		var t := float(i) / float(sample_rate)
		var env1 := exp(-t * 14.0) * minf(1.0, t / 0.006)
		var t2 := maxf(0.0, t - 0.055)
		var env2 := (exp(-t2 * 11.0) * minf(1.0, t2 / 0.006)) if t >= 0.055 else 0.0
		var sig := sin(TAU * f1 * t) * 0.42 * env1 + sin(TAU * f2 * t2) * 0.44 * env2 + sin(TAU * f3 * t2) * 0.16 * env2
		var s16 := clampi(int(round(sig * 26000.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm
	return wav


func play_hot_ignition_stinger(tier: int) -> void:
	var clamped_tier := clampi(tier, 0, 3)
	if clamped_tier <= 0:
		return
	if _sfx_volume <= 0.001 or _master_volume <= 0.001:
		return
	var stream: AudioStreamWAV = null
	var gain := 0.42
	match clamped_tier:
		1:
			stream = _sfx_ignite_t1
			last_stinger_id = "ignite_t1"
			gain = 0.36
		2:
			stream = _sfx_ignite_t2
			last_stinger_id = "ignite_t2"
			gain = 0.48
		3:
			stream = _sfx_ignite_t3
			last_stinger_id = "ignite_t3"
			gain = 0.54
	if stream == null:
		return
	total_stinger_plays += 1
	if not _enabled or _stinger_player == null:
		return
	_stinger_player.stream = stream
	_stinger_player.pitch_scale = 1.0
	_stinger_player.volume_db = linear_to_db(clampf(gain * _sfx_volume, 0.05, 0.72))
	_stinger_player.play()


func play_hot_cooldown_stinger() -> void:
	if _sfx_volume <= 0.001 or _master_volume <= 0.001:
		return
	if _sfx_hot_cooldown == null:
		return
	last_stinger_id = "hot_cooldown"
	total_stinger_plays += 1
	if not _enabled or _stinger_player == null:
		return
	_stinger_player.stream = _sfx_hot_cooldown
	_stinger_player.pitch_scale = 1.0
	_stinger_player.volume_db = linear_to_db(clampf(0.32 * _sfx_volume, 0.05, 0.55))
	_stinger_player.play()


func _make_mono_16_wav(pcm: PackedByteArray, sample_rate: int = 22050) -> AudioStreamWAV:
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.loop_mode = AudioStreamWAV.LOOP_DISABLED
	wav.data = pcm
	return wav


# ---------------------------------------------------------------------------
# Street-Tech UI & Arcade Mode Procedural Audio Bank (Zero External Assets)
# ---------------------------------------------------------------------------

func get_ui_sfx_streams() -> Dictionary:
	return {
		"ui_tap": _sfx_ui_tap,
		"ui_tab": _sfx_ui_tab,
		"ui_confirm": _sfx_ui_confirm,
		"ui_back": _sfx_ui_back,
		"ui_open": _sfx_ui_open,
		"ui_match_start": _sfx_ui_match_start,
		"rush_tick": _sfx_rush_tick,
		"rush_tick_urgent": _sfx_rush_tick_urgent,
		"rush_bonus": _sfx_rush_bonus,
		"ui_unlock_stinger": _sfx_ui_unlock_stinger,
	}


func play_ui_tap() -> void:
	_play_ui_sfx("ui_tap", _sfx_ui_tap, 0.28, 0.98 + randf() * 0.04, 22)


func play_ui_tab() -> void:
	_play_ui_sfx("ui_tab", _sfx_ui_tab, 0.30, 0.99 + randf() * 0.025, 25)


func play_ui_confirm() -> void:
	_play_ui_sfx("ui_confirm", _sfx_ui_confirm, 0.38, 1.0, 40)


func play_ui_back() -> void:
	_play_ui_sfx("ui_back", _sfx_ui_back, 0.32, 1.0, 35)


func play_ui_open() -> void:
	_play_ui_sfx("ui_open", _sfx_ui_open, 0.30, 1.0, 45)


func play_ui_match_start() -> void:
	_play_ui_sfx("ui_match_start", _sfx_ui_match_start, 0.48, 1.0, 100)


func play_rush_tick(urgent: bool = false) -> void:
	if urgent:
		_play_ui_sfx("rush_tick_urgent", _sfx_rush_tick_urgent, 0.42, 1.0, 75)
	else:
		_play_ui_sfx("rush_tick", _sfx_rush_tick, 0.30, 1.0, 75)


func play_rush_bonus() -> void:
	_play_ui_sfx("rush_bonus", _sfx_rush_bonus, 0.40, 1.0, 50)


func play_ui_unlock_stinger() -> void:
	_play_ui_sfx("ui_unlock_stinger", _sfx_ui_unlock_stinger, 0.46, 1.0, 120)


func _play_ui_sfx(sfx_id: String, stream: AudioStreamWAV, base_gain: float, pitch: float, cooldown_ms: int) -> void:
	if stream == null:
		return
	if _sfx_volume <= 0.001 or _master_volume <= 0.001:
		return
	var now_ms := Time.get_ticks_msec()
	var prev_ms: int = int(_ui_last_play_ms.get(sfx_id, -10000))
	if now_ms - prev_ms < cooldown_ms:
		return
	_ui_last_play_ms[sfx_id] = now_ms
	last_ui_sfx_id = sfx_id
	total_ui_sfx_plays += 1
	if not _enabled or _ui_players.is_empty():
		return
	var p: AudioStreamPlayer = _ui_players[_next_ui_player]
	_next_ui_player = (_next_ui_player + 1) % _ui_players.size()
	p.stream = stream
	p.pitch_scale = clampf(pitch, 0.75, 1.35)
	p.volume_db = linear_to_db(clampf(base_gain * _sfx_volume, 0.02, 0.68))
	p.play()


func _synthesize_street_ui_bank() -> void:
	_sfx_ui_tap = _synthesize_ui_tap_wav()
	_sfx_ui_tab = _synthesize_ui_tab_wav()
	_sfx_ui_confirm = _synthesize_ui_confirm_wav()
	_sfx_ui_back = _synthesize_ui_back_wav()
	_sfx_ui_open = _synthesize_ui_open_wav()
	_sfx_ui_match_start = _synthesize_ui_match_start_wav()
	_sfx_rush_tick = _synthesize_rush_tick_wav(false)
	_sfx_rush_tick_urgent = _synthesize_rush_tick_wav(true)
	_sfx_rush_bonus = _synthesize_rush_bonus_wav()
	_sfx_ui_unlock_stinger = _synthesize_ui_unlock_stinger_wav()


func _synthesize_ui_tap_wav() -> AudioStreamWAV:
	# Crisp tech micro-switch click (~28ms): high-freq transient + soft woody low-mid damping.
	var sr := UI_SAMPLE_RATE
	var dur := 0.028
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var body_phase := 0.0
	var rng_state: int = 104729
	var hp_prev := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var atk := minf(1.0, t / 0.0008)
		# Crisp mechanical switch transient
		var snap_env := atk * exp(-t * 210.0)
		var snap := (sin(TAU * 2380.0 * t) * 0.44 + sin(TAU * 4120.0 * t) * 0.24) * snap_env
		# Subtle woody tactile body (270 Hz -> 140 Hz)
		var body_f := 140.0 + 130.0 * exp(-t * 140.0)
		body_phase += TAU * body_f / float(sr)
		var body := sin(body_phase) * 0.36 * atk * exp(-t * 125.0)
		# Tiny micro-click air transient
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var white := (float(rng_state) / 1073741824.0) - 1.0
		var hp := white - hp_prev
		hp_prev = white
		var air := hp * 0.14 * atk * exp(-t * 320.0)
		var tail := clampf((dur - t) / 0.004, 0.0, 1.0)
		var out_v := tanh((snap + body + air) * 1.15) * tail
		var s16 := clampi(int(round(out_v * 25500.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ui_tab_wav() -> AudioStreamWAV:
	# Crisp dual-tone rocker tab switch (~45ms): two clean ascending detents.
	var sr := UI_SAMPLE_RATE
	var dur := 0.045
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(sr)
		var sig := 0.0
		# Pulse 1 at 0ms (A5/A6 crisp tick)
		var env1 := minf(1.0, t / 0.001) * exp(-t * 145.0)
		sig += (sin(TAU * 880.0 * t) * 0.42 + sin(TAU * 1760.0 * t) * 0.22 + sin(TAU * 310.0 * t) * 0.18) * env1
		# Pulse 2 at 16ms (D6/A6 bright confirmation tick)
		if t >= 0.016:
			var t2 := t - 0.016
			var env2 := minf(1.0, t2 / 0.001) * exp(-t2 * 130.0)
			sig += (sin(TAU * 1174.66 * t2) * 0.48 + sin(TAU * 2349.32 * t2) * 0.20) * env2
		var tail := clampf((dur - t) / 0.005, 0.0, 1.0)
		var out_v := tanh(sig * 1.1) * tail
		var s16 := clampi(int(round(out_v * 25000.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ui_confirm_wav() -> AudioStreamWAV:
	# Acid-lime primary CTA confirm (~95ms): crisp tech synth upward D5 -> A5 -> D6 chord lift.
	var sr := UI_SAMPLE_RATE
	var dur := 0.095
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var notes := [
		[587.33, 0.000, 0.36],  # D5
		[880.00, 0.018, 0.40],  # A5
		[1174.66, 0.036, 0.34], # D6
	]
	for i in range(n):
		var t := float(i) / float(sr)
		var sig := 0.0
		# Subtle initial switch click for crisp tactile bite
		var bite := sin(TAU * 2600.0 * t) * 0.18 * minf(1.0, t / 0.0008) * exp(-t * 240.0)
		sig += bite
		for note in notes:
			var f: float = note[0]
			var t0: float = note[1]
			var amp: float = note[2]
			if t >= t0:
				var dt := t - t0
				var env := minf(1.0, dt / 0.0022) * exp(-dt * 36.0)
				# Clean FM electro-bell texture
				var fm := sin(TAU * f * 2.0 * dt) * 0.28 * exp(-dt * 60.0)
				sig += (sin(TAU * f * dt + fm) * 0.80 + sin(TAU * f * 2.0 * dt) * 0.20) * amp * env
		var tail := clampf((dur - t) / 0.012, 0.0, 1.0)
		var out_v := tanh(sig * 1.05) * tail
		var s16 := clampi(int(round(out_v * 26000.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ui_back_wav() -> AudioStreamWAV:
	# Soft descending pneumatic swish + light tap (~65ms).
	var sr := UI_SAMPLE_RATE
	var dur := 0.065
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var tone_phase := 0.0
	var rng_state: int = 331997
	var lp1 := 0.0
	var hp_prev := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var frac := t / dur
		# Soft downward pitch tap (560 Hz -> 260 Hz)
		var f_tone := lerpf(560.0, 260.0, pow(frac, 0.72))
		tone_phase += TAU * f_tone / float(sr)
		var tone_env := minf(1.0, t / 0.002) * exp(-t * 58.0)
		var tone := sin(tone_phase) * 0.42 * tone_env
		# Gentle descending filtered air swish
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var white := (float(rng_state) / 1073741824.0) - 1.0
		var hp := white - hp_prev
		hp_prev = white
		var alpha := lerpf(0.30, 0.06, frac)
		lp1 += alpha * (hp - lp1)
		var air_env := sin(clampf(frac, 0.0, 1.0) * PI) * 0.34
		var tail := clampf((dur - t) / 0.010, 0.0, 1.0)
		var out_v := tanh((tone + lp1 * air_env) * 1.05) * tail
		var s16 := clampi(int(round(out_v * 24500.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ui_open_wav() -> AudioStreamWAV:
	# Slanted panel slide-in transient wind-cut (~85ms) + soft crystalline lock-in ping.
	var sr := UI_SAMPLE_RATE
	var dur := 0.085
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var rng_state: int = 519223
	var hp_prev := 0.0
	var bp := 0.0
	var sweep_phase := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var frac := t / dur
		# Rising silky air cut
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var white := (float(rng_state) / 1073741824.0) - 1.0
		var hp := white - hp_prev
		hp_prev = white
		var alpha := lerpf(0.08, 0.38, pow(frac, 0.85))
		bp += alpha * (hp - bp)
		var wind_env := sin(clampf(frac, 0.0, 1.0) * PI) * exp(-maxf(0.0, t - 0.045) * 26.0)
		var wind := bp * 0.44 * wind_env
		# Subtle rising harmonic glide (340 Hz -> 880 Hz)
		var sf := lerpf(340.0, 880.0, pow(frac, 0.65))
		sweep_phase += TAU * sf / float(sr)
		var glide := sin(sweep_phase) * 0.16 * sin(clampf(frac, 0.0, 1.0) * PI)
		# Crisp lock-in ping near 38ms
		var ping := 0.0
		if t >= 0.036:
			var pt := t - 0.036
			ping = (sin(TAU * 1174.66 * pt) * 0.24 + sin(TAU * 1760.0 * pt) * 0.10) * minf(1.0, pt / 0.002) * exp(-pt * 52.0)
		var tail := clampf((dur - t) / 0.012, 0.0, 1.0)
		var out_v := tanh((wind + glide + ping) * 1.1) * tail
		var s16 := clampi(int(round(out_v * 25000.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ui_match_start_wav() -> AudioStreamWAV:
	# Street-tour match start (~320ms): heavy sub-bass metallic slam + neon charge riser.
	var sr := UI_SAMPLE_RATE
	var dur := 0.32
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var sub_phase := 0.0
	var riser_phase := 0.0
	var rng_state: int = 776531
	var hp_prev := 0.0
	var bp := 0.0
	for i in range(n):
		var t := float(i) / float(sr)
		var frac := t / dur

		# 1. Heavy sub-bass punch (155 Hz -> 42 Hz)
		var sub_f := 42.0 + 113.0 * exp(-t * 19.0)
		sub_phase += TAU * sub_f / float(sr)
		var sub_sig := sin(sub_phase) * 0.62 * minf(1.0, t / 0.003) * exp(-t * 9.5)

		# 2. Industrial metallic impact partials
		var metal_env := minf(1.0, t / 0.0015) * exp(-t * 24.0)
		var metal := (
			sin(TAU * 392.0 * t) * 0.30
			+ sin(TAU * 622.25 * t) * 0.24
			+ sin(TAU * 1086.0 * t) * 0.18
			+ sin(TAU * 1790.0 * t) * 0.12
		) * metal_env

		# 3. Neon synth charge-up riser (220 Hz -> 880 Hz with controlled FM)
		var r_frac := clampf(t / 0.23, 0.0, 1.0)
		var riser_f := 220.0 * pow(4.0, r_frac * r_frac)
		riser_phase += TAU * riser_f / float(sr)
		var fm_mod := sin(riser_phase * 1.5) * (0.65 * r_frac)
		var riser_env := minf(1.0, t / 0.03) * (1.0 - smoothstep(0.20, 0.31, t))
		var riser := sin(riser_phase + fm_mod) * 0.28 * riser_env

		# 4. Crisp D5 + A5 neon lock-in stab at 195ms
		var stab := 0.0
		if t >= 0.195:
			var st := t - 0.195
			var s_env := minf(1.0, st / 0.004) * exp(-st * 19.0)
			stab = (sin(TAU * 587.33 * st) * 0.36 + sin(TAU * 880.0 * st) * 0.30 + sin(TAU * 1174.66 * st) * 0.16) * s_env

		# 5. Subtle transient metallic air hiss
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var white := (float(rng_state) / 1073741824.0) - 1.0
		var hp := white - hp_prev
		hp_prev = white
		bp += 0.25 * (hp - bp)
		var air := bp * 0.16 * exp(-t * 16.0)

		var tail := clampf((dur - t) / 0.028, 0.0, 1.0)
		var out_v := tanh((sub_sig + metal + riser + stab + air) * 1.05) * tail
		var s16 := clampi(int(round(out_v * 26500.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_rush_tick_wav(urgent: bool) -> AudioStreamWAV:
	# Speed-clear stopwatch tick (~38ms normal, ~62ms urgent double-pip).
	var sr := UI_SAMPLE_RATE
	var dur := 0.062 if urgent else 0.038
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	for i in range(n):
		var t := float(i) / float(sr)
		var sig := 0.0
		if not urgent:
			var env := minf(1.0, t / 0.0012) * exp(-t * 105.0)
			sig = (sin(TAU * 880.0 * t) * 0.56 + sin(TAU * 1760.0 * t) * 0.26 + sin(TAU * 440.0 * t) * 0.16) * env
		else:
			var env1 := minf(1.0, t / 0.0010) * exp(-t * 120.0)
			sig += (sin(TAU * 1174.66 * t) * 0.54 + sin(TAU * 2349.32 * t) * 0.26) * env1
			if t >= 0.024:
				var t2 := t - 0.024
				var env2 := minf(1.0, t2 / 0.0010) * exp(-t2 * 95.0)
				sig += (sin(TAU * 1567.98 * t2) * 0.52 + sin(TAU * 3135.96 * t2) * 0.20) * env2
		var tail := clampf((dur - t) / 0.006, 0.0, 1.0)
		var out_v := tanh(sig * 1.1) * tail
		var s16 := clampi(int(round(out_v * 25500.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_rush_bonus_wav() -> AudioStreamWAV:
	# Energetic time-bonus chime (~180ms): rapid ascending D-minor pentatonic sparkle.
	var sr := UI_SAMPLE_RATE
	var dur := 0.18
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var notes := [
		[587.33, 0.000, 0.32],  # D5
		[698.46, 0.028, 0.34],  # F5
		[880.00, 0.056, 0.36],  # A5
		[1174.66, 0.084, 0.42], # D6
	]
	for i in range(n):
		var t := float(i) / float(sr)
		var sig := 0.0
		for note in notes:
			var f: float = note[0]
			var t0: float = note[1]
			var amp: float = note[2]
			if t >= t0:
				var dt := t - t0
				var env := minf(1.0, dt / 0.0025) * exp(-dt * 24.0)
				var fm := sin(TAU * f * 2.0 * dt) * 0.22 * exp(-dt * 45.0)
				sig += (sin(TAU * f * dt + fm) * 0.78 + sin(TAU * f * 2.0 * dt) * 0.22) * amp * env
		var tail := clampf((dur - t) / 0.020, 0.0, 1.0)
		var out_v := tanh(sig * 1.02) * tail
		var s16 := clampi(int(round(out_v * 26000.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ui_unlock_stinger_wav() -> AudioStreamWAV:
	# High-energy unlock / rank-up / stage-clear stinger (~420ms) in D minor pentatonic,
	# harmonically locked to the game's 7-track D minor soundtrack.
	var sr := UI_SAMPLE_RATE
	var dur := 0.42
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var arp := [
		[587.33, 0.000, 0.28],  # D5
		[698.46, 0.042, 0.30],  # F5
		[880.00, 0.084, 0.33],  # A5
		[1046.50, 0.126, 0.34], # C6
		[1174.66, 0.168, 0.40], # D6 hero peak
		[1760.00, 0.200, 0.22], # A6 airy shimmer
	]
	for i in range(n):
		var t := float(i) / float(sr)
		var sig := 0.0

		# 1. Warm D3 sub-foundation + D4/A4 power-fifth synth pad
		var pad_env := minf(1.0, t / 0.025) * exp(-maxf(0.0, t - 0.14) * 6.8)
		var pad := (
			sin(TAU * 146.83 * t) * 0.34
			+ sin(TAU * 293.66 * t) * 0.26
			+ sin(TAU * 440.00 * t) * 0.22
		)
		sig += tanh(pad * 1.25) * 0.36 * pad_env

		# 2. Ascending D-minor pentatonic FM synth bell cascade
		for note in arp:
			var f: float = note[0]
			var t0: float = note[1]
			var amp: float = note[2]
			if t >= t0:
				var dt := t - t0
				var env := minf(1.0, dt / 0.004) * exp(-dt * 9.5)
				var fm := sin(TAU * f * 2.0 * dt) * 0.25 * exp(-dt * 30.0)
				sig += (sin(TAU * f * dt + fm) * 0.78 + sin(TAU * f * 2.0 * dt) * 0.22) * amp * env

		var tail := clampf((dur - t) / 0.040, 0.0, 1.0)
		var out_v := tanh(sig * 0.96) * tail
		var s16 := clampi(int(round(out_v * 26500.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_miscue_wav() -> AudioStreamWAV:
	# Synthesizes a dry, unmistakable hollow ferrule clack + chalk scrape (~0.22s mono 16-bit PCM).
	# Strictly non-looping one-shot for Godot 4.7 Android safety.
	var sr := 22050
	var dur := 0.22
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var rng_state: int = 427189
	var hp_prev := 0.0
	var bp_state := 0.0
	for i in range(n):
		var t := float(i) / float(sr)

		# 1. Hollow dry wooden ferrule clack (inharmonic damped modes)
		var atk := minf(1.0, t / 0.0014)
		var clack_env := atk * exp(-t * 36.0)
		var clack := (
			sin(TAU * 690.0 * t) * 0.42
			+ sin(TAU * 1435.0 * t) * 0.36
			+ sin(TAU * 2390.0 * t) * 0.22
		) * clack_env

		# 2. Crisp leather/chalk skitter scrape (high-passed filtered noise burst)
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var white := (float(rng_state) / 1073741824.0) - 1.0
		var hp := white - hp_prev
		hp_prev = white
		bp_state += 0.36 * (hp - bp_state)
		var scrape_env := minf(1.0, t / 0.002) * exp(-t * 24.0)
		var scrape := bp_state * 0.52 * scrape_env

		# 3. Faint secondary glancing bounce ping ~15ms later
		var ping := 0.0
		if t >= 0.015:
			var pt := t - 0.015
			ping = (sin(TAU * 980.0 * pt) * 0.18 + sin(TAU * 1840.0 * pt) * 0.10) * minf(1.0, pt / 0.0015) * exp(-pt * 48.0)

		var tail := clampf((dur - t) / 0.025, 0.0, 1.0)
		var out_v := tanh((clack + scrape + ping) * 1.15) * tail
		var s16 := clampi(int(round(out_v * 27000.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ignite_t1_wav() -> AudioStreamWAV:
	# Silky ascending jazz-major-9th shimmer chime (~0.38s mono 16-bit PCM).
	var sr := 22050
	var dur := 0.38
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var notes := [
		[440.0, 0.000, 0.30],    # A4
		[554.37, 0.048, 0.32],   # C#5
		[659.25, 0.096, 0.34],   # E5
		[830.61, 0.144, 0.36],   # G#5
		[987.77, 0.190, 0.32],   # B5 shimmer
	]
	for i in range(n):
		var t := float(i) / float(sr)
		var sig := 0.0
		for note in notes:
			var f: float = note[0]
			var t0: float = note[1]
			var amp: float = note[2]
			if t >= t0:
				var dt := t - t0
				var env := minf(1.0, dt / 0.007) * exp(-dt * 9.5)
				sig += (sin(TAU * f * dt) * 0.78 + sin(TAU * f * 2.0 * dt) * 0.22) * amp * env
		var tail := clampf((dur - t) / 0.03, 0.0, 1.0)
		var out_v := tanh(sig * 0.95) * tail
		var s16 := clampi(int(round(out_v * 25000.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ignite_t2_wav() -> AudioStreamWAV:
	# Punchy sub-bass thump + warm filtered fire whoosh + brassy power-fifth swell (~0.56s).
	var sr := 22050
	var dur := 0.56
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var sub_phase := 0.0
	var lp_noise := 0.0
	var rng_state: int = 133791
	for i in range(n):
		var t := float(i) / float(sr)
		var frac := t / dur

		# 1. Sub-bass ignition thump (135 Hz -> 46 Hz)
		var sub_f := 46.0 + 89.0 * exp(-t * 15.0)
		sub_phase += TAU * sub_f / float(sr)
		var sub_env := minf(1.0, t / 0.005) * exp(-t * 7.8)
		var sub_sig := sin(sub_phase) * 0.56 * sub_env

		# 2. Warm filtered fire whoosh (deterministic LCG + dynamic one-pole LPF)
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var white := (float(rng_state) / 1073741824.0) - 1.0
		var cutoff_alpha := lerpf(0.06, 0.34, sin(clampf(frac * 1.15, 0.0, 1.0) * PI))
		lp_noise += cutoff_alpha * (white - lp_noise)
		var whoosh_env := sin(clampf(frac, 0.0, 1.0) * PI) * minf(1.0, t / 0.04) * exp(-maxf(0.0, t - 0.18) * 3.6)
		var whoosh_sig := lp_noise * 0.48 * whoosh_env

		# 3. Brassy power-fifth swell (D4 + A4 + D5 with warm 2nd/3rd harmonics)
		var sw_t := maxf(0.0, t - 0.04)
		var sw_env := (minf(1.0, sw_t / 0.10) * exp(-maxf(0.0, sw_t - 0.14) * 5.2)) if t >= 0.04 else 0.0
		var brass := (
			sin(TAU * 293.66 * sw_t) * 0.40
			+ sin(TAU * 440.0 * sw_t) * 0.34
			+ sin(TAU * 587.33 * sw_t) * 0.28
			+ sin(TAU * 880.0 * sw_t) * 0.14
		)
		var brass_sig := tanh(brass * 1.55) * 0.42 * sw_env

		var tail := clampf((dur - t) / 0.035, 0.0, 1.0)
		var out_v := tanh((sub_sig + whoosh_sig + brass_sig) * 1.05) * tail
		var s16 := clampi(int(round(out_v * 26500.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_ignite_t3_wav() -> AudioStreamWAV:
	# Electrifying crystalline synth sweep + deep plasma boom + high-octave sparkle (~0.62s).
	var sr := 22050
	var dur := 0.62
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var boom_phase := 0.0
	var sweep_phase := 0.0
	var rng_state: int = 982451
	var hp_prev := 0.0
	var lp_sizzle := 0.0
	var sparkles := [
		[659.25, 0.06, 0.24],   # E5
		[987.77, 0.12, 0.26],   # B5
		[1318.51, 0.18, 0.28],  # E6
		[1661.22, 0.24, 0.24],  # G#6
		[1975.53, 0.30, 0.20],  # B6
	]
	for i in range(n):
		var t := float(i) / float(sr)
		var frac := t / dur

		# 1. Deep plasma boom (165 Hz -> 38 Hz)
		var boom_f := 38.0 + 127.0 * exp(-t * 13.0)
		boom_phase += TAU * boom_f / float(sr)
		var boom_env := minf(1.0, t / 0.004) * exp(-t * 6.5)
		var boom_sig := sin(boom_phase) * 0.56 * boom_env

		# 2. Crystalline FM synth upward sweep (320 Hz -> 1480 Hz)
		var sweep_f := 320.0 * pow(4.6, clampf(frac * 1.25, 0.0, 1.0))
		sweep_phase += TAU * sweep_f / float(sr)
		var fm_mod := sin(sweep_phase * 2.0) * (1.2 * (1.0 - frac * 0.5))
		var sweep_env := minf(1.0, t / 0.05) * exp(-maxf(0.0, t - 0.16) * 4.8)
		var sweep_sig := sin(sweep_phase + fm_mod) * 0.30 * sweep_env

		# 3. High-frequency electric crackle/sizzle
		rng_state = (rng_state * 1103515245 + 12345) & 0x7FFFFFFF
		var white := (float(rng_state) / 1073741824.0) - 1.0
		var hp := white - hp_prev
		hp_prev = white
		lp_sizzle += 0.28 * (hp - lp_sizzle)
		var sizzle_env := sin(clampf(frac, 0.0, 1.0) * PI) * exp(-maxf(0.0, t - 0.20) * 4.2)
		var sizzle_sig := lp_sizzle * 0.22 * sizzle_env

		# 4. High-octave crystalline harmonic sparkle arpeggio
		var sp_sig := 0.0
		for sp in sparkles:
			var sf: float = sp[0]
			var st0: float = sp[1]
			var samp: float = sp[2]
			if t >= st0:
				var dt := t - st0
				var env := minf(1.0, dt / 0.005) * exp(-dt * 9.0)
				sp_sig += (sin(TAU * sf * dt) * 0.76 + sin(TAU * sf * 1.5 * dt) * 0.24) * samp * env

		var tail := clampf((dur - t) / 0.04, 0.0, 1.0)
		var out_v := tanh((boom_sig + sweep_sig + sizzle_sig + sp_sig) * 1.05) * tail
		var s16 := clampi(int(round(out_v * 26500.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func _synthesize_hot_cooldown_wav() -> AudioStreamWAV:
	# Gentle descending warm Rhodes/bell wind-down (~0.34s mono 16-bit PCM).
	var sr := 22050
	var dur := 0.34
	var n := int(sr * dur)
	var pcm := PackedByteArray()
	pcm.resize(n * 2)
	var notes := [
		[659.25, 0.000, 0.34],   # E5
		[554.37, 0.075, 0.32],   # C#5
		[440.00, 0.150, 0.36],   # A4
	]
	for i in range(n):
		var t := float(i) / float(sr)
		var sig := 0.0
		for note in notes:
			var f: float = note[0]
			var t0: float = note[1]
			var amp: float = note[2]
			if t >= t0:
				var dt := t - t0
				var env := minf(1.0, dt / 0.008) * exp(-dt * 10.5)
				# Warm Rhodes-like fundamental + mellow 2nd harmonic
				sig += (sin(TAU * f * dt) * 0.84 + sin(TAU * f * 2.0 * dt) * 0.16 * exp(-dt * 8.0)) * amp * env
		var tail := clampf((dur - t) / 0.03, 0.0, 1.0)
		var out_v := tanh(sig * 0.90) * tail
		var s16 := clampi(int(round(out_v * 24000.0)), -32767, 32767)
		pcm[i * 2] = s16 & 0xFF
		pcm[i * 2 + 1] = (s16 >> 8) & 0xFF
	return _make_mono_16_wav(pcm, sr)


func update_rolling(total_speed: float, playback_speed: float = 1.0) -> void:
	if not _enabled or _roll_player == null or _sfx_roll == null:
		return

	if _roll_volume <= 0.001 or _master_volume <= 0.001:
		stop_rolling()
		return

	if total_speed < 0.04:
		_roll_db = lerpf(_roll_db, -60.0, 0.25)
		if _roll_db <= -57.0:
			if _roll_player.playing:
				_roll_player.stop()
		else:
			_roll_player.volume_db = _roll_db
		return

	var target_db := -28.0
	if total_speed <= 1.0:
		var frac := clampf((total_speed - 0.04) / 0.96, 0.0, 1.0)
		target_db = lerpf(-46.0, -28.0, sqrt(frac))
	else:
		var hi := clampf(log(total_speed) / log(12.0), 0.0, 1.0)
		target_db = lerpf(-28.0, -17.0, hi)

	target_db += linear_to_db(maxf(0.001, _roll_volume * _roll_gain_mult))
	_roll_db = lerpf(_roll_db, target_db, 0.22)
	var base_pitch := lerpf(0.85, 1.18, clampf(total_speed / 10.0, 0.0, 1.0))
	var slowmo_scale := clampf(pow(maxf(0.1, playback_speed), 0.35), 0.45, 1.25)
	_roll_player.pitch_scale = clampf(base_pitch * slowmo_scale, 0.40, 1.35)
	_roll_player.volume_db = _roll_db
	if not _roll_player.playing:
		_roll_player.play()


func stop_rolling() -> void:
	_roll_db = -60.0
	if _roll_player != null:
		_roll_player.volume_db = -60.0
		if _roll_player.playing:
			_roll_player.stop()


func _load_all_samples() -> void:
	loaded_sample_count = 0
	_missing_samples.clear()
	_sfx_cue.clear()
	_sfx_ball_soft.clear()
	_sfx_ball_med.clear()
	_sfx_ball_hard.clear()
	_sfx_cushion.clear()
	_sfx_jaw.clear()
	_sfx_pocket.clear()
	_sfx_cue_hard = null
	_sfx_roll = null

	for f in ["cue_strike_1.wav", "cue_strike_2.wav", "cue_strike_3.wav"]:
		var s := _load_wav(f)
		if s != null:
			_sfx_cue.append(s)
	_sfx_cue_hard = _load_wav("cue_strike_hard.wav")

	for f in ["ball_hit_soft_1.wav", "ball_hit_soft_2.wav"]:
		var s := _load_wav(f)
		if s != null:
			_sfx_ball_soft.append(s)
	for f in ["ball_hit_med_1.wav", "ball_hit_med_2.wav", "ball_hit_med_3.wav"]:
		var s := _load_wav(f)
		if s != null:
			_sfx_ball_med.append(s)
	for f in ["ball_hit_hard_1.wav", "ball_hit_hard_2.wav"]:
		var s := _load_wav(f)
		if s != null:
			_sfx_ball_hard.append(s)

	for f in ["cushion_1.wav", "cushion_2.wav", "cushion_3.wav"]:
		var s := _load_wav(f)
		if s != null:
			_sfx_cushion.append(s)
	for f in ["jaw_hit_1.wav", "jaw_hit_2.wav"]:
		var s := _load_wav(f)
		if s != null:
			_sfx_jaw.append(s)
	for f in ["pocket_drop_1.wav", "pocket_drop_2.wav", "pocket_drop_3.wav"]:
		var s := _load_wav(f)
		if s != null:
			_sfx_pocket.append(s)

	var roll_raw := _load_wav("cloth_roll_loop.wav")
	if roll_raw != null:
		var roll_copy := roll_raw.duplicate() as AudioStreamWAV
		if roll_copy != null:
			roll_copy.loop_mode = AudioStreamWAV.LOOP_FORWARD
			roll_copy.loop_begin = 0
			var channels := 2 if roll_copy.stereo else 1
			var frames := 0
			if roll_copy.format == AudioStreamWAV.FORMAT_16_BITS:
				frames = int(roll_copy.data.size() / (2 * channels))
			elif roll_copy.format == AudioStreamWAV.FORMAT_8_BITS:
				frames = int(roll_copy.data.size() / channels)
			elif roll_copy.loop_end > 0:
				frames = roll_copy.loop_end
			elif roll_copy.mix_rate > 0:
				frames = int(round(roll_copy.get_length() * float(roll_copy.mix_rate)))
			if frames > 2:
				# Godot 4.7 AudioStreamPlaybackWAV treats loop_end as an inclusive sample index;
				# setting loop_end == frames overreads past the PCM buffer end on Android Scudo/guard pages!
				roll_copy.loop_end = frames - 2
			elif frames > 0:
				roll_copy.loop_end = maxi(0, frames - 1)
			_sfx_roll = roll_copy


func _load_wav(filename: String) -> AudioStreamWAV:
	var path := AUDIO_DIR + filename
	if not ResourceLoader.exists(path):
		_missing_samples.append(filename)
		push_warning("Missing audio asset: " + path)
		return null
	var res: Resource = load(path)
	if res is AudioStreamWAV:
		loaded_sample_count += 1
		return res as AudioStreamWAV
	_missing_samples.append(filename)
	push_warning("Audio asset is not AudioStreamWAV: " + path)
	return null


func _ensure_audio_bus() -> void:
	var bus_idx := AudioServer.get_bus_index(SFX_BUS)
	if bus_idx >= 0:
		return
	AudioServer.add_bus()
	bus_idx = AudioServer.bus_count - 1
	AudioServer.set_bus_name(bus_idx, SFX_BUS)
	AudioServer.set_bus_send(bus_idx, "Master")

	var reverb := AudioEffectReverb.new()
	reverb.room_size = 0.26
	reverb.damping = 0.65
	reverb.spread = 0.70
	reverb.wet = 0.13
	reverb.dry = 0.96
	AudioServer.add_bus_effect(bus_idx, reverb)

	var limiter := AudioEffectLimiter.new()
	limiter.ceiling_db = -1.0
	AudioServer.add_bus_effect(bus_idx, limiter)


func _pick_variant(pool_key: String, pool: Array[AudioStreamWAV]) -> AudioStreamWAV:
	if pool.is_empty():
		return null
	if pool.size() == 1:
		return pool[0]
	var last_idx: int = int(_last_variant_idx.get(pool_key, -1))
	var idx := randi() % pool.size()
	if idx == last_idx:
		idx = (idx + 1 + (randi() % (pool.size() - 1))) % pool.size()
	_last_variant_idx[pool_key] = idx
	return pool[idx]


func _prune_recent_times(times: Array[int], now_ms: int, window_ms: int) -> void:
	while not times.is_empty() and now_ms - times[0] > window_ms:
		times.pop_front()


func _play_3d(stream: AudioStreamWAV, pos: Vector3, gain: float, pitch: float) -> void:
	if not _enabled or stream == null or _players.is_empty():
		return
	if _sfx_volume <= 0.001 or _master_volume <= 0.001:
		return
	var scaled_gain := gain * _sfx_volume
	var p: AudioStreamPlayer3D = _players[_next_player]
	_next_player = (_next_player + 1) % _players.size()
	p.global_position = pos
	p.stream = stream
	p.volume_db = linear_to_db(maxf(0.005, scaled_gain))
	p.pitch_scale = pitch
	p.play()
