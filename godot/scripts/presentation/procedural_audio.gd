class_name ProceduralAudio
extends Node

## Studio-realistic billiard SFX engine powered by mastered CC0 recorded WAV samples
## with velocity layering, anti-repetition, 3D spatial positioning, room reverb,
## break limiting, and continuous velocity-modulated cloth rolling bed.

const SFX_BUS := "BilliardsSFX"
const AUDIO_DIR := "res://assets/audio/"
const POOL_SIZE := 16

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
var _enabled: bool = true
var _players: Array[AudioStreamPlayer3D] = []
var _next_player: int = 0
var _roll_player: AudioStreamPlayer = null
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
var _master_volume: float = 1.0
var _sfx_volume: float = 1.0
var _roll_volume: float = 1.0


func _ready() -> void:
	_load_all_samples()

	if DisplayServer.get_name() == "headless":
		_enabled = false
		return

	_ensure_audio_bus()

	for i in range(POOL_SIZE):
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

	_roll_player = AudioStreamPlayer.new()
	_roll_player.name = "ClothRollPlayer"
	_roll_player.bus = SFX_BUS
	_roll_player.stream = _sfx_roll
	_roll_player.volume_db = -60.0
	add_child(_roll_player)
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
	var pitch := 0.97 + randf() * 0.06
	_play_3d(stream, pos, gain, pitch)


func play_ball_hit(impulse: float, pos: Vector3 = Vector3.ZERO) -> void:
	var now_ms := Time.get_ticks_msec()
	_prune_recent_hits(now_ms)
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
	var stream := _pick_variant("cushion", _sfx_cushion)
	var gain := clampf(pow(impulse * 0.95, 0.65), 0.08, 0.92)
	var pitch := 0.95 + randf() * 0.10
	_play_3d(stream, pos, gain, pitch)


func play_jaw(impulse: float, pos: Vector3 = Vector3.ZERO) -> void:
	var stream := _pick_variant("jaw", _sfx_jaw)
	var gain := clampf(pow(impulse * 1.05, 0.65), 0.10, 0.95)
	var pitch := 0.96 + randf() * 0.10
	_play_3d(stream, pos, gain, pitch)


func play_pocket(pos: Vector3 = Vector3.ZERO) -> void:
	var stream := _pick_variant("pocket", _sfx_pocket)
	_play_3d(stream, pos, 0.86, 0.96 + randf() * 0.08)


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

	target_db += linear_to_db(maxf(0.001, _roll_volume))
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
			if frames > 0:
				roll_copy.loop_end = frames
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


func _prune_recent_hits(now_ms: int) -> void:
	var kept: Array[int] = []
	for t in _recent_hit_times_ms:
		if now_ms - t <= 25:
			kept.append(t)
	_recent_hit_times_ms = kept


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
