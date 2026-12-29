extends SceneTree

## Standalone verification suite for Street-Tech Juice Track:
## - ProceduralAudio: 10 pre-baked DSP UI/Arcade WAV streams (PCM integrity, anti-clipping, zero-click fade, throttling)
## - VfxManager: 100% CPUParticles3D + unshaded zero-shadow MeshInstance3D, chalk mist, 3-tier pocket neon rings, hot layers
## - HapticsManager: refined UI & combo/countdown haptic primitives, strength scaling, off-mode safety & throttling

var _failures: int = 0
var _started: bool = false
var _pa: ProceduralAudio = null
var _vfx: VfxManager = null
var _hm: HapticsManager = null


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		_failures += 1
	else:
		print("[PASS] " + msg)


func _initialize() -> void:
	_pa = ProceduralAudio.new()
	_vfx = VfxManager.new()
	_hm = HapticsManager.new()
	root.add_child(_pa)
	root.add_child(_vfx)
	root.add_child(_hm)


func _process(_delta: float) -> bool:
	if _started:
		return false
	_started = true
	print("=== Street-Tech VFX / Procedural UI SFX / Haptics Verification ===")
	_test_procedural_audio_ui_bank(_pa)
	_test_vfx_manager_street_layers(_vfx)
	_test_haptics_manager_street_primitives(_hm)
	print("=== Completed with %d failure(s) ===" % _failures)
	quit(0 if _failures == 0 else 1)
	return true


func _decode_pcm16_stats(wav: AudioStreamWAV) -> Dictionary:
	var data: PackedByteArray = wav.data
	var byte_len := data.size()
	var sample_count := int(byte_len / 2)
	var peak_abs := 0
	var sum_sq := 0.0
	var last_sample := 0
	var valid_samples := true
	for i in range(sample_count):
		var lo := int(data[i * 2])
		var hi := int(data[i * 2 + 1])
		var raw := lo | (hi << 8)
		if raw >= 32768:
			raw -= 65536
		if raw < -32768 or raw > 32767:
			valid_samples = false
		var a := absi(raw)
		if a > peak_abs:
			peak_abs = a
		var norm := float(raw) / 32767.0
		if is_nan(norm) or is_inf(norm):
			valid_samples = false
		sum_sq += norm * norm
		if i == sample_count - 1:
			last_sample = raw
	var rms := sqrt(sum_sq / maxf(float(sample_count), 1.0))
	return {
		"bytes": byte_len,
		"samples": sample_count,
		"duration_s": float(sample_count) / maxf(float(wav.mix_rate), 1.0),
		"peak_norm": float(peak_abs) / 32767.0,
		"rms": rms,
		"last_abs": absi(last_sample),
		"valid": valid_samples,
	}


func _test_procedural_audio_ui_bank(pa: ProceduralAudio) -> void:
	print("--- 1. ProceduralAudio Street-Tech UI SFX Bank ---")

	var streams: Dictionary = pa.get_ui_sfx_streams()
	var expected_dur := {
		"ui_tap": [0.020, 0.040],
		"ui_tab": [0.035, 0.060],
		"ui_confirm": [0.080, 0.120],
		"ui_back": [0.050, 0.085],
		"ui_open": [0.070, 0.110],
		"ui_match_start": [0.280, 0.360],
		"rush_tick": [0.028, 0.055],
		"rush_tick_urgent": [0.050, 0.080],
		"rush_bonus": [0.150, 0.220],
		"ui_unlock_stinger": [0.380, 0.460],
	}

	_assert_true(streams.size() == expected_dur.size(), "ProceduralAudio exposes all %d street-tech UI WAV streams" % expected_dur.size())

	var all_wavs_valid := true
	for key in expected_dur.keys():
		var wav: AudioStreamWAV = streams.get(key, null) as AudioStreamWAV
		if wav == null:
			push_error("Missing pre-baked UI WAV: " + key)
			all_wavs_valid = false
			continue
		var st := _decode_pcm16_stats(wav)
		var lo_dur: float = expected_dur[key][0]
		var hi_dur: float = expected_dur[key][1]
		var ok := (
			wav.format == AudioStreamWAV.FORMAT_16_BITS
			and wav.mix_rate == 22050
			and not wav.stereo
			and wav.loop_mode == AudioStreamWAV.LOOP_DISABLED
			and int(st["bytes"]) > 0
			and int(st["bytes"]) % 2 == 0
			and bool(st["valid"])
			and float(st["duration_s"]) >= lo_dur
			and float(st["duration_s"]) <= hi_dur
			and float(st["peak_norm"]) >= 0.15
			and float(st["peak_norm"]) <= 0.99
			and float(st["rms"]) > 0.015
			and int(st["last_abs"]) < 1200
		)
		if not ok:
			push_error("WAV audit failed for %s: %s" % [key, str(st)])
			all_wavs_valid = false
		else:
			print("    [WAV] %-18s dur=%.3fs peak=%.3f rms=%.3f end=%d" % [key, float(st["duration_s"]), float(st["peak_norm"]), float(st["rms"]), int(st["last_abs"])])
	_assert_true(all_wavs_valid, "All 10 street-tech UI WAVs pass 16-bit PCM integrity, anti-clipping, RMS & zero-click tail checks")

	# Verify Android loop_end safety invariant on cloth_roll_loop.wav remains untouched.
	var roll_wav: AudioStreamWAV = pa._sfx_roll
	var roll_frames := int(roll_wav.data.size() / 2) if roll_wav != null else 0
	_assert_true(
		roll_wav != null and roll_wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and roll_wav.loop_end == roll_frames - 2,
		"cloth_roll_loop.wav preserves Android loop_end == frames - 2 (%d / %d)" % [roll_wav.loop_end if roll_wav else -1, roll_frames]
	)

	# Exercise all new public play methods & telemetry + mute safety.
	pa.set_volumes(1.0, 0.85, 0.8)
	var before_plays := pa.total_ui_sfx_plays
	pa.play_ui_tap()
	pa.play_ui_tab()
	pa.play_ui_confirm()
	pa.play_ui_back()
	pa.play_ui_open()
	pa.play_ui_match_start()
	pa.play_rush_tick(false)
	pa.play_rush_tick(true)
	pa.play_rush_bonus()
	pa.play_ui_unlock_stinger()
	_assert_true(
		pa.total_ui_sfx_plays == before_plays + 10 and pa.last_ui_sfx_id == "ui_unlock_stinger",
		"All 10 street-tech UI SFX methods execute safely and record telemetry (plays=%d, last=%s)" % [pa.total_ui_sfx_plays, pa.last_ui_sfx_id]
	)

	# Rapid duplicate call within cooldown should be throttled cleanly.
	var pre_spam := pa.total_ui_sfx_plays
	pa.play_ui_tap()
	pa.play_ui_tap()
	_assert_true(pa.total_ui_sfx_plays == pre_spam, "Immediate duplicate ui_tap within cooldown is throttled cleanly")

	# Muted SFX bus suppresses playback cleanly.
	pa._ui_last_play_ms.clear()
	pa.set_volumes(1.0, 0.0, 0.8)
	var pre_mute := pa.total_ui_sfx_plays
	pa.play_ui_confirm()
	pa.play_ui_unlock_stinger()
	_assert_true(pa.total_ui_sfx_plays == pre_mute, "Zero SFX volume cleanly suppresses street-tech UI SFX playback")

	pa.queue_free()


func _test_vfx_manager_street_layers(vfx: VfxManager) -> void:
	print("--- 2. VfxManager Street-Tech VFX & Zero-GPU / Zero-Shadow Invariants ---")

	# 2a. Direct CPUParticles3D children invariant (smoke_test Section 17a compatibility).
	var direct_cpu := 0
	var direct_gpu := 0
	for ch in vfx.get_children():
		if ch is CPUParticles3D:
			direct_cpu += 1
		elif ch is GPUParticles3D:
			direct_gpu += 1
	_assert_true(
		direct_gpu == 0 and direct_cpu == 13,
		"VfxManager preserves exact 13 direct CPUParticles3D children for smoke_test compatibility (cpu=%d, gpu=%d)" % [direct_cpu, direct_gpu]
	)

	# 2b. Full recursive audit: GPUParticles3D == 0 and every GeometryInstance3D has SHADOW_CASTING_SETTING_OFF.
	var stack: Array[Node] = [vfx]
	var total_cpu := 0
	var total_gpu := 0
	var total_meshes := 0
	var shadow_casters := 0
	var unshaded_ok := true
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is CPUParticles3D:
			total_cpu += 1
		elif cur is GPUParticles3D:
			total_gpu += 1
		elif cur is MeshInstance3D:
			total_meshes += 1
			var mi := cur as MeshInstance3D
			var mat := mi.material_override as StandardMaterial3D
			if mat == null or mat.shading_mode != BaseMaterial3D.SHADING_MODE_UNSHADED or mat.albedo_texture == null:
				unshaded_ok = false
		if cur is GeometryInstance3D:
			if (cur as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_casters += 1
				push_error("Unexpected shadow caster in VfxManager: " + cur.name)
		for child in cur.get_children():
			stack.append(child)

	_assert_true(
		total_gpu == 0 and total_cpu >= 28 and total_meshes == VfxManager.POCKET_RING_POOL_SIZE * 2,
		"VfxManager subtree has 0 GPUParticles3D, %d CPUParticles3D, and %d lightweight ring meshes" % [total_cpu, total_meshes]
	)
	_assert_true(
		shadow_casters == 0 and unshaded_ok,
		"All VfxManager particles & ring meshes have SHADOW_CASTING_SETTING_OFF and unshaded neon materials"
	)

	# 2c. Chalk mist burst scaling & soft-tap suppression.
	var cb0 := vfx.total_chalk_burst_emissions
	vfx.spawn_chalk_burst(Vector3(-0.5, 0.03, 0.0), Vector3.RIGHT, 0.12, 0.05) # Very soft tap -> clean skip
	_assert_true(vfx.total_chalk_burst_emissions == cb0, "spawn_chalk_burst skips ultra-soft no-spin tap cleanly")
	vfx.spawn_chalk_burst(Vector3(-0.5, 0.03, 0.0), Vector3.RIGHT, 0.72, 0.65)
	var cb_node: CPUParticles3D = vfx._chalk_burst_pool[0]
	var high_vel := cb_node.initial_velocity_max
	vfx.spawn_chalk_burst(Vector3(-0.5, 0.03, 0.0), Vector3.RIGHT, 0.30, 0.10)
	var cb_node_low: CPUParticles3D = vfx._chalk_burst_pool[1]
	_assert_true(
		vfx.total_chalk_burst_emissions == cb0 + 2 and high_vel > cb_node_low.initial_velocity_max,
		"spawn_chalk_burst emits dynamically scaled pale-blue mist (hi_vel=%.2f > lo_vel=%.2f)" % [high_vel, cb_node_low.initial_velocity_max]
	)

	# 2d. Pocket neon rings across all 3 tiers + _process lifecycle cleanup.
	var pr0 := vfx.total_pocket_ring_emissions
	vfx.spawn_pocket_neon_ring(Vector3(1.27, 0.0, 0.635), "normal")
	vfx.spawn_pocket_neon_ring(Vector3(0.0, 0.0, -0.635), "skill")
	vfx.spawn_pocket_neon_ring(Vector3(-1.27, 0.0, 0.635), "eight_ball")
	_assert_true(
		vfx.total_pocket_ring_emissions == pr0 + 3 and vfx.last_pocket_ring_tier == "eight_ball" and vfx._active_ring_count == 3,
		"spawn_pocket_neon_ring activates normal / skill / eight_ball tiers cleanly (active=%d)" % vfx._active_ring_count
	)

	# Advance 0.15s: normal ring has 1 mesh visible; eight_ball ring has BOTH primary & secondary visible!
	vfx._process(0.15)
	var normal_slot: Dictionary = vfx._pocket_rings[0]
	var eight_slot: Dictionary = vfx._pocket_rings[2]
	var normal_single_ok := (normal_slot["primary_mesh"] as MeshInstance3D).visible and not (normal_slot["secondary_mesh"] as MeshInstance3D).visible
	var eight_dual_ok := (eight_slot["primary_mesh"] as MeshInstance3D).visible and (eight_slot["secondary_mesh"] as MeshInstance3D).visible
	_assert_true(
		normal_single_ok and eight_dual_ok,
		"Pocket neon ring lifecycle: normal shows single emerald ring while eight_ball bursts acid-lime + gold dual rings"
	)

	# Advance past max duration -> all rings auto-deactivate & hide cleanly.
	vfx._process(0.65)
	_assert_true(
		vfx._active_ring_count == 0
		and not (eight_slot["primary_mesh"] as MeshInstance3D).visible
		and not (eight_slot["secondary_mesh"] as MeshInstance3D).visible,
		"Pocket neon rings complete and auto-hide cleanly with zero leaked active slots"
	)

	# 2e. Enhanced ball impact & hot-streak ember layering.
	vfx.set_cue_hot_tier(3, Vector3(0.1, 0.03, 0.0))
	vfx.update_cue_fire_position(Vector3(0.3, 0.03, 0.0), 4.5)
	_assert_true(
		vfx._hot_ember_layer != null and vfx._hot_ember_layer.emitting and vfx._hot_ember_layer.visible,
		"Hot Tier 3 activates layered rising plasma ember particles following Ball_0"
	)
	var imp0 := vfx.total_impact_emissions
	vfx._recent_impact_times_ms.clear()
	vfx._last_impact_emit_ms = -1000
	vfx.spawn_ball_impact(Vector3(0.4, 0.03, 0.0), 0.95, 3)
	_assert_true(
		vfx.total_impact_emissions == imp0 + 1,
		"spawn_ball_impact triggers impact burst + hot-tier spark accent cleanly"
	)

	# 2f. set_vfx_enabled(false) cleanly disables & blocks all new street VFX.
	vfx.spawn_pocket_neon_ring(Vector3.ZERO, "eight_ball")
	vfx.set_vfx_enabled(false)
	var blocked_ring_base := vfx.total_pocket_ring_emissions
	var blocked_chalk_base := vfx.total_chalk_burst_emissions
	vfx.spawn_pocket_neon_ring(Vector3.ZERO, "skill")
	vfx.spawn_chalk_burst(Vector3.ZERO, Vector3.RIGHT, 0.9, 0.8)
	_assert_true(
		vfx._active_ring_count == 0
		and not vfx._hot_ember_layer.emitting
		and vfx.total_pocket_ring_emissions == blocked_ring_base
		and vfx.total_chalk_burst_emissions == blocked_chalk_base,
		"set_vfx_enabled(false) shuts down active rings/embers and blocks further street VFX"
	)

	vfx.queue_free()


func _test_haptics_manager_street_primitives(hm: HapticsManager) -> void:
	print("--- 3. HapticsManager Street-Tech UI & Combo Primitives ---")
	hm.reset_telemetry()
	hm.set_haptics_settings("medium", true)

	hm._test_clock_ms = 1000
	var ok_confirm := hm.pulse_ui_confirm()
	var confirm_kind := hm.last_event_kind
	var confirm_steps := hm.last_step_count
	var confirm_peak := hm.last_peak_scale

	hm._test_clock_ms = 1010
	var drop_confirm := hm.pulse_ui_confirm() # Within 35ms cooldown -> throttled

	hm._test_clock_ms = 1100
	var ok_tab := hm.pulse_ui_tab()
	var tab_kind := hm.last_event_kind
	var tab_scale := hm.last_scale

	hm._test_clock_ms = 1200
	var ok_back := hm.pulse_ui_back()
	var back_kind := hm.last_event_kind
	var back_scale := hm.last_scale

	_assert_true(
		ok_confirm and not drop_confirm and confirm_kind == "ui_confirm" and confirm_steps == 2 and confirm_peak > tab_scale
		and ok_tab and tab_kind == "ui_tab"
		and ok_back and back_kind == "ui_back" and back_scale < tab_scale,
		"UI haptics hierarchy verified: confirm(%.2f, 2-step) > tab(%.2f) > back(%.2f), cooldown throttle active" % [confirm_peak, tab_scale, back_scale]
	)

	# Skill pocket vs 8-ball clutch compound pulses + rolling yield.
	hm._test_clock_ms = 2000
	var ok_skill := hm.pulse_pocket_skill(false)
	var skill_kind := hm.last_event_kind
	var skill_steps := hm.last_step_count
	var skill_peak := hm.last_peak_scale

	hm._test_clock_ms = 2050
	var roll_yielded := not hm.update_rolling(4.0, 0.20) # Must yield within 140ms of pocket_skill impact!

	hm._test_clock_ms = 2300
	var ok_8ball := hm.pulse_pocket_skill(true)
	var eight_kind := hm.last_event_kind
	var eight_steps := hm.last_step_count
	var eight_peak := hm.last_peak_scale

	_assert_true(
		ok_skill and skill_kind == "pocket_skill" and skill_steps == 2 and roll_yielded
		and ok_8ball and eight_kind == "pocket_eight_ball" and eight_steps >= 2 and eight_peak > skill_peak,
		"Pocket skill (%.2f, %d-step) & 8-ball clutch (%.2f, %d-step) fire compound pulses and yield rolling buzz" % [skill_peak, skill_steps, eight_peak, eight_steps]
	)

	# Rush countdown normal vs urgent.
	hm._test_clock_ms = 3000
	var ok_rush_norm := hm.pulse_rush_countdown(false)
	var rush_norm_steps := hm.last_step_count
	var rush_norm_peak := hm.last_peak_scale

	hm._test_clock_ms = 3020
	var drop_rush := hm.pulse_rush_countdown(true) # Within 80ms cooldown

	hm._test_clock_ms = 3200
	var ok_rush_urg := hm.pulse_rush_countdown(true)
	var rush_urg_kind := hm.last_event_kind
	var rush_urg_steps := hm.last_step_count
	var rush_urg_peak := hm.last_peak_scale

	_assert_true(
		ok_rush_norm and rush_norm_steps == 1 and not drop_rush
		and ok_rush_urg and rush_urg_kind == "rush_countdown_urgent" and rush_urg_steps == 2 and rush_urg_peak > rush_norm_peak,
		"Rush countdown escalates cleanly from normal (%.2f, 1-step) to urgent (%.2f, 2-step)" % [rush_norm_peak, rush_urg_peak]
	)

	# Off-mode completely suppresses all 5 new primitives.
	hm.set_haptics_settings("off", true)
	hm._test_clock_ms = 5000
	var count_before_off := hm.total_events_fired
	var any_off_fired := (
		hm.pulse_ui_confirm()
		or hm.pulse_ui_tab()
		or hm.pulse_ui_back()
		or hm.pulse_pocket_skill(false)
		or hm.pulse_pocket_skill(true)
		or hm.pulse_rush_countdown(false)
		or hm.pulse_rush_countdown(true)
	)
	_assert_true(
		not any_off_fired and hm.total_events_fired == count_before_off,
		"haptics_strength='off' completely suppresses all 5 new street-tech haptic primitives"
	)

	hm.queue_free()
