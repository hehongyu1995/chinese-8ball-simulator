class_name HapticsManager
extends Node

## Flagship Android X-axis linear motor haptic feedback engine.
## Uses Godot 4.7.2 built-in AndroidRuntime + JavaClassWrapper directly (zero Gradle plugins)
## with automatic 3-tier hardware degradation:
##   1. "composition" (Android 11+/12+ VibrationEffect.Composition primitives)
##   2. "amplitude"   (Android 8+ VibrationEffect.createOneShot with amplitude control)
##   3. "basic"       (Legacy motor Input.vibrate_handheld fallback)
## On desktop / headless platforms, runs in "none" mode with full state & telemetry tracking.

const STRENGTH_MULTIPLIERS := {
	"off": 0.0,
	"light": 0.65,
	"medium": 1.0,
	"strong": 1.35,
}

# Official AOSP VibrationEffect.Composition primitive IDs.
const DEFAULT_PRIMITIVE_CLICK := 1
const DEFAULT_PRIMITIVE_THUD := 2
const DEFAULT_PRIMITIVE_SPIN := 3
const DEFAULT_PRIMITIVE_QUICK_RISE := 4
const DEFAULT_PRIMITIVE_SLOW_RISE := 5
const DEFAULT_PRIMITIVE_QUICK_FALL := 6
const DEFAULT_PRIMITIVE_TICK := 7
const DEFAULT_PRIMITIVE_LOW_TICK := 8

# Real physical impulse references (m = 0.17 kg, aligned with procedural_audio.gd).
const BALL_IMPULSE_REF := 1.10
const CUSHION_IMPULSE_REF := 1.45
const JAW_IMPULSE_REF := 0.95

# User-configurable settings.
var _strength: String = "medium"
var _roll_enabled: bool = true
var _strike_sharpness: float = 1.0
var _roll_density: float = 1.0

# Android native bridge state.
var _backend_mode: String = "none" # "composition" | "amplitude" | "basic" | "none"
var _sdk_int: int = 0
var _has_amplitude: bool = false
var _j_vibrator: Variant = null
var _j_vib_effect: Variant = null
var _j_comp_cls: Variant = null
var _supported_primitives: Dictionary = {} # int -> bool

var _prim_click: int = DEFAULT_PRIMITIVE_CLICK
var _prim_thud: int = DEFAULT_PRIMITIVE_THUD
var _prim_spin: int = DEFAULT_PRIMITIVE_SPIN
var _prim_quick_rise: int = DEFAULT_PRIMITIVE_QUICK_RISE
var _prim_slow_rise: int = DEFAULT_PRIMITIVE_SLOW_RISE
var _prim_quick_fall: int = DEFAULT_PRIMITIVE_QUICK_FALL
var _prim_tick: int = DEFAULT_PRIMITIVE_TICK
var _prim_low_tick: int = DEFAULT_PRIMITIVE_LOW_TICK

# Rate-limiting & collision-yield state.
var _last_vernier_ms: int = -10000
var _last_vernier_was_major: bool = false
var _last_power_notch_ms: int = -10000
var _last_bow_max_ms: int = -10000
var _bow_hold_accum_s: float = 0.0
var _last_cancel_zone_ms: int = -10000
var _last_ball_hit_ms: int = -10000
var _last_ball_impulse: float = 0.0
var _last_cushion_ms: int = -10000
var _last_cushion_impulse: float = 0.0
var _last_jaw_ms: int = -10000
var _last_ui_tap_ms: int = -10000
var _last_ui_confirm_ms: int = -10000
var _last_ui_tab_ms: int = -10000
var _last_ui_back_ms: int = -10000
var _last_rush_tick_ms: int = -10000
var _last_impact_ms: int = -10000
var _roll_accum_s: float = 0.0

# Deterministic test clock override (-1 uses live Time.get_ticks_msec()).
var _test_clock_ms: int = -1

# Telemetry counters (used for diagnostics & automated smoke tests).
var last_event_kind: String = ""
var last_primitive_name: String = ""
var last_scale: float = 0.0
var last_peak_scale: float = 0.0
var last_step_count: int = 0
var total_events_fired: int = 0
var roll_pulse_count: int = 0
var bow_hold_pulse_count: int = 0
var throttled_drop_count: int = 0


func _ready() -> void:
	_init_android_bridge()


func _init_android_bridge() -> void:
	_backend_mode = "none"
	_sdk_int = 0
	_has_amplitude = false
	_j_vibrator = null
	_j_vib_effect = null
	_j_comp_cls = null
	_supported_primitives.clear()

	if OS.get_name() != "Android" or not Engine.has_singleton("AndroidRuntime"):
		return

	var runtime: Variant = Engine.get_singleton("AndroidRuntime")
	if runtime == null:
		return
	var ctx: Variant = runtime.getApplicationContext()
	if ctx == null:
		return

	var build_ver: Variant = JavaClassWrapper.wrap("android.os.Build$VERSION")
	if build_ver != null:
		var sdk_v: Variant = build_ver.get("SDK_INT")
		if sdk_v != null:
			_sdk_int = int(sdk_v)
	if _sdk_int <= 0:
		# Safe fallback from OS.get_version() (e.g. Android "15" -> API 35, "14" -> 34, "12" -> 31).
		var major_ver := OS.get_version().get_slice(".", 0).to_int()
		if major_ver >= 12:
			_sdk_int = major_ver + 20
		elif major_ver == 11:
			_sdk_int = 30
		elif major_ver == 10:
			_sdk_int = 29
		elif major_ver >= 8:
			_sdk_int = 26

	var vib: Variant = null
	if _sdk_int >= 31:
		var vmgr: Variant = ctx.getSystemService("vibrator_manager")
		if vmgr != null:
			vib = vmgr.getDefaultVibrator()
	if vib == null:
		vib = ctx.getSystemService("vibrator")
	if vib == null or not bool(vib.hasVibrator()):
		return

	_j_vibrator = vib
	if _sdk_int >= 26:
		_j_vib_effect = JavaClassWrapper.wrap("android.os.VibrationEffect")
		_has_amplitude = bool(_j_vibrator.hasAmplitudeControl())

	if _sdk_int >= 30 and _j_vib_effect != null:
		_j_comp_cls = JavaClassWrapper.wrap("android.os.VibrationEffect$Composition")
		if _j_comp_cls != null:
			_prim_click = _read_java_int_const(_j_comp_cls, "PRIMITIVE_CLICK", DEFAULT_PRIMITIVE_CLICK)
			_prim_quick_rise = _read_java_int_const(_j_comp_cls, "PRIMITIVE_QUICK_RISE", DEFAULT_PRIMITIVE_QUICK_RISE)
			_prim_slow_rise = _read_java_int_const(_j_comp_cls, "PRIMITIVE_SLOW_RISE", DEFAULT_PRIMITIVE_SLOW_RISE)
			_prim_quick_fall = _read_java_int_const(_j_comp_cls, "PRIMITIVE_QUICK_FALL", DEFAULT_PRIMITIVE_QUICK_FALL)
			_prim_tick = _read_java_int_const(_j_comp_cls, "PRIMITIVE_TICK", DEFAULT_PRIMITIVE_TICK)
			if _sdk_int >= 31:
				_prim_thud = _read_java_int_const(_j_comp_cls, "PRIMITIVE_THUD", DEFAULT_PRIMITIVE_THUD)
				_prim_spin = _read_java_int_const(_j_comp_cls, "PRIMITIVE_SPIN", DEFAULT_PRIMITIVE_SPIN)
				_prim_low_tick = _read_java_int_const(_j_comp_cls, "PRIMITIVE_LOW_TICK", DEFAULT_PRIMITIVE_LOW_TICK)

			var probe_ids: Array[int] = [_prim_click, _prim_quick_rise, _prim_slow_rise, _prim_quick_fall, _prim_tick]
			if _sdk_int >= 31:
				probe_ids.append(_prim_thud)
				probe_ids.append(_prim_spin)
				probe_ids.append(_prim_low_tick)

			for pid in probe_ids:
				var probe_arr := PackedInt32Array([pid])
				_supported_primitives[pid] = bool(_j_vibrator.areAllPrimitivesSupported(probe_arr))

	if bool(_supported_primitives.get(_prim_click, false)) or bool(_supported_primitives.get(_prim_tick, false)):
		_backend_mode = "composition"
	elif _has_amplitude and _j_vib_effect != null:
		_backend_mode = "amplitude"
	else:
		_backend_mode = "basic"

	var prim_tags: Array[String] = []
	for pid_var in _supported_primitives.keys():
		if bool(_supported_primitives[pid_var]):
			prim_tags.append(_primitive_name(int(pid_var)))
	CrashDiag.mark("HAPTICS_INIT", "sdk=%d mode=%s amp=%s prims=%s" % [_sdk_int, _backend_mode, str(_has_amplitude), ",".join(prim_tags)])


func _read_java_int_const(jcls: Variant, prop_name: String, fallback: int) -> int:
	if jcls == null:
		return fallback
	var v: Variant = jcls.get(prop_name)
	if v is int:
		return int(v)
	return fallback


func _now_ms() -> int:
	return _test_clock_ms if _test_clock_ms >= 0 else Time.get_ticks_msec()


# ---------------------------------------------------------------------------
# Settings & Telemetry API
# ---------------------------------------------------------------------------

func set_haptics_settings(strength: String, roll_enabled: bool) -> void:
	var key := strength.to_lower()
	if STRENGTH_MULTIPLIERS.has(key):
		_strength = key
	else:
		_strength = "medium"
	_roll_enabled = roll_enabled
	if _strength == "off":
		_roll_accum_s = 0.0
		_bow_hold_accum_s = 0.0
	elif not _roll_enabled:
		_roll_accum_s = 0.0


func get_haptics_settings() -> Dictionary:
	return {
		"strength": _strength,
		"roll_enabled": _roll_enabled,
		"backend": _backend_mode,
	}


func set_equipment_haptics_profile(table_hap: Dictionary, cue_hap: Dictionary, tip_hap: Dictionary) -> void:
	var cue_sharp := float(cue_hap.get("sharpness", 1.0))
	var tip_sharp := float(tip_hap.get("sharpness", 1.0))
	var table_roll := float(table_hap.get("roll_density", 1.0))
	_strike_sharpness = clampf(cue_sharp * tip_sharp, 0.75, 1.30)
	_roll_density = clampf(table_roll, 0.70, 1.35)


func get_equipment_haptics_profile() -> Dictionary:
	return {
		"strike_sharpness": _strike_sharpness,
		"roll_density": _roll_density,
	}


func get_backend_mode() -> String:
	return _backend_mode


func reset_telemetry() -> void:
	last_event_kind = ""
	last_primitive_name = ""
	last_scale = 0.0
	last_peak_scale = 0.0
	last_step_count = 0
	total_events_fired = 0
	roll_pulse_count = 0
	bow_hold_pulse_count = 0
	throttled_drop_count = 0
	_last_vernier_ms = -10000
	_last_vernier_was_major = false
	_last_power_notch_ms = -10000
	_last_bow_max_ms = -10000
	_bow_hold_accum_s = 0.0
	_last_cancel_zone_ms = -10000
	_last_ball_hit_ms = -10000
	_last_ball_impulse = 0.0
	_last_cushion_ms = -10000
	_last_cushion_impulse = 0.0
	_last_jaw_ms = -10000
	_last_ui_tap_ms = -10000
	_last_ui_confirm_ms = -10000
	_last_ui_tab_ms = -10000
	_last_ui_back_ms = -10000
	_last_rush_tick_ms = -10000
	_last_impact_ms = -10000
	_roll_accum_s = 0.0


# ---------------------------------------------------------------------------
# Core Composition / Degradation Emitter
# ---------------------------------------------------------------------------

func _primitive_name(prim_id: int) -> String:
	if prim_id == _prim_click:
		return "CLICK"
	if prim_id == _prim_thud:
		return "THUD"
	if prim_id == _prim_spin:
		return "SPIN"
	if prim_id == _prim_quick_rise:
		return "QUICK_RISE"
	if prim_id == _prim_slow_rise:
		return "SLOW_RISE"
	if prim_id == _prim_quick_fall:
		return "QUICK_FALL"
	if prim_id == _prim_tick:
		return "TICK"
	if prim_id == _prim_low_tick:
		return "LOW_TICK"
	return "UNKNOWN"


func _resolve_primitive(prim_id: int) -> int:
	if bool(_supported_primitives.get(prim_id, false)):
		return prim_id
	var fallbacks: Array[int] = []
	if prim_id == _prim_low_tick:
		fallbacks = [_prim_tick, _prim_click]
	elif prim_id == _prim_thud:
		fallbacks = [_prim_click, _prim_tick]
	elif prim_id == _prim_quick_rise:
		fallbacks = [_prim_click, _prim_tick]
	elif prim_id == _prim_slow_rise:
		fallbacks = [_prim_quick_rise, _prim_thud, _prim_click]
	elif prim_id == _prim_quick_fall:
		fallbacks = [_prim_thud, _prim_click, _prim_tick]
	elif prim_id == _prim_spin:
		fallbacks = [_prim_tick, _prim_click]
	elif prim_id == _prim_tick:
		fallbacks = [_prim_click]
	elif prim_id == _prim_click:
		fallbacks = [_prim_tick]
	for fb in fallbacks:
		if bool(_supported_primitives.get(fb, false)):
			return fb
	return -1


func _primitive_waveform_ms(prim_id: int) -> int:
	if prim_id == _prim_low_tick:
		return 8
	if prim_id == _prim_tick:
		return 11
	if prim_id == _prim_click:
		return 15
	if prim_id == _prim_thud:
		return 22
	if prim_id == _prim_quick_rise or prim_id == _prim_slow_rise or prim_id == _prim_quick_fall:
		return 20
	return 12


func _vibrate_amplitude_fallback(steps: Array, mult: float, fallback_ms: int, scaled_fallback: float) -> void:
	if _j_vib_effect == null or _j_vibrator == null:
		return
	if steps.size() >= 2:
		var timings_arr := PackedInt64Array()
		var amps_arr := PackedInt32Array()
		for st_var in steps:
			var st: Dictionary = st_var
			var delay_ms := maxi(0, int(st.get("delay_ms", 0)))
			if delay_ms > 0:
				timings_arr.append(delay_ms)
				amps_arr.append(0)
			var step_scale := clampf(float(st.get("scale", scaled_fallback)) * mult, 0.05, 1.0)
			var step_prim := int(st.get("prim", _prim_click))
			timings_arr.append(_primitive_waveform_ms(step_prim))
			amps_arr.append(clampi(int(round(step_scale * 255.0)), 12, 255))
		if timings_arr.size() > 0:
			var wf: Variant = _j_vib_effect.createWaveform(timings_arr, amps_arr, -1)
			if wf != null:
				_j_vibrator.vibrate(wf)
				return
	var effect_amp: Variant = _j_vib_effect.createOneShot(
		clampi(fallback_ms, 5, 45),
		clampi(int(round(scaled_fallback * 255.0)), 12, 255)
	)
	if effect_amp != null:
		_j_vibrator.vibrate(effect_amp)


func _emit_composition(event_kind: String, steps: Array, fallback_ms: int, fallback_amp: float) -> bool:
	if _strength == "off" or steps.is_empty():
		return false
	var mult := float(STRENGTH_MULTIPLIERS.get(_strength, 1.0))
	if mult <= 0.0:
		return false

	var first_step: Dictionary = steps[0]
	var primary_prim := int(first_step.get("prim", _prim_click))
	var primary_scale := clampf(float(first_step.get("scale", fallback_amp)) * mult, 0.05, 1.0)
	var peak_scale := primary_scale
	for st_var in steps:
		var st_d: Dictionary = st_var
		var s_val := clampf(float(st_d.get("scale", fallback_amp)) * mult, 0.05, 1.0)
		if s_val > peak_scale:
			peak_scale = s_val

	last_event_kind = event_kind
	last_primitive_name = _primitive_name(primary_prim)
	last_scale = primary_scale
	last_peak_scale = peak_scale
	last_step_count = steps.size()
	total_events_fired += 1

	var scaled_fallback := clampf(fallback_amp * mult, 0.05, 1.0)

	if _backend_mode == "composition" and _j_vib_effect != null and _j_vibrator != null:
		var resolved_steps: Array[Dictionary] = []
		for st_var in steps:
			var st: Dictionary = st_var
			var r_prim := _resolve_primitive(int(st.get("prim", _prim_click)))
			if r_prim >= 0:
				resolved_steps.append({
					"prim": r_prim,
					"scale": clampf(float(st.get("scale", fallback_amp)) * mult, 0.05, 1.0),
					"delay_ms": maxi(0, int(st.get("delay_ms", 0))),
				})
		if not resolved_steps.is_empty():
			var comp: Variant = _j_vib_effect.startComposition()
			if comp != null:
				for rs in resolved_steps:
					var d_ms := int(rs["delay_ms"])
					if d_ms <= 0:
						comp.addPrimitive(int(rs["prim"]), float(rs["scale"]))
					else:
						comp.addPrimitive(int(rs["prim"]), float(rs["scale"]), d_ms)
				var effect: Variant = comp.compose()
				if effect != null:
					_j_vibrator.vibrate(effect)
					return true
		# Fall through to amplitude/basic if composition failed at runtime.
		if _has_amplitude:
			_vibrate_amplitude_fallback(steps, mult, fallback_ms, scaled_fallback)
		else:
			Input.vibrate_handheld(clampi(fallback_ms, 8, 35), scaled_fallback)
		return true

	if _backend_mode == "amplitude" and _j_vib_effect != null and _j_vibrator != null:
		_vibrate_amplitude_fallback(steps, mult, fallback_ms, scaled_fallback)
		return true

	if _backend_mode == "basic":
		Input.vibrate_handheld(clampi(fallback_ms, 8, 35), scaled_fallback)
		return true

	return true


# ---------------------------------------------------------------------------
# Public Billiard Linear Haptics API
# ---------------------------------------------------------------------------

func play_vernier_tick(is_major: bool) -> bool:
	if _strength == "off":
		return false
	var now := _now_ms()
	if now - _last_vernier_ms < 18:
		if not (is_major and not _last_vernier_was_major):
			throttled_drop_count += 1
			return false
	_last_vernier_ms = now
	_last_vernier_was_major = is_major
	if is_major:
		return _emit_composition(
			"vernier_major",
			[{"prim": _prim_tick, "scale": 0.44, "delay_ms": 0}],
			10,
			0.44
		)
	return _emit_composition(
		"vernier_minor",
		[{"prim": _prim_low_tick, "scale": 0.22, "delay_ms": 0}],
		6,
		0.22
	)


func play_power_bow_tick(ratio: float, pulling_back: bool = true) -> bool:
	if _strength == "off":
		return false
	var r := clampf(ratio, 0.0, 1.0)
	var now := _now_ms()
	var min_gap := 20 if r >= 0.72 else 28
	if now - _last_power_notch_ms < min_gap:
		throttled_drop_count += 1
		return false
	_last_power_notch_ms = now

	if not pulling_back:
		var rel_scale := lerpf(0.07, 0.30, r)
		return _emit_composition(
			"power_bow_release",
			[{"prim": _prim_low_tick, "scale": rel_scale, "delay_ms": 0}],
			6,
			rel_scale
		)

	if r < 0.35:
		var low_scale := lerpf(0.09, 0.26, clampf(r / 0.35, 0.0, 1.0))
		return _emit_composition(
			"power_bow_low",
			[{"prim": _prim_low_tick, "scale": low_scale, "delay_ms": 0}],
			6,
			low_scale
		)

	if r < 0.72:
		var mid_scale := lerpf(0.32, 0.64, clampf((r - 0.35) / 0.37, 0.0, 1.0))
		return _emit_composition(
			"power_bow_mid",
			[{"prim": _prim_tick, "scale": mid_scale, "delay_ms": 0}],
			10,
			mid_scale
		)

	var t_hi := clampf((r - 0.72) / 0.28, 0.0, 1.0)
	var click_scale := lerpf(0.68, 0.96, t_hi)
	var thud_scale := lerpf(0.32, 0.66, t_hi)
	return _emit_composition(
		"power_bow_high",
		[
			{"prim": _prim_click, "scale": click_scale, "delay_ms": 0},
			{"prim": _prim_thud, "scale": thud_scale, "delay_ms": 10},
		],
		18,
		click_scale
	)


func play_power_notch(ratio: float) -> bool:
	return play_power_bow_tick(ratio, true)


func play_power_bow_max() -> bool:
	if _strength == "off":
		return false
	var now := _now_ms()
	if now - _last_bow_max_ms < 220:
		throttled_drop_count += 1
		return false
	_last_bow_max_ms = now
	return _emit_composition(
		"power_bow_max",
		[
			{"prim": _prim_quick_rise, "scale": 0.80, "delay_ms": 0},
			{"prim": _prim_thud, "scale": 0.92, "delay_ms": 16},
		],
		28,
		0.92
	)


func update_power_bow_hold(ratio: float, delta: float) -> bool:
	if _strength == "off" or ratio < 0.75:
		_bow_hold_accum_s = 0.0
		return false
	var strain := clampf((ratio - 0.75) / 0.25, 0.0, 1.0)
	var interval := lerpf(0.26, 0.165, strain)
	_bow_hold_accum_s += maxf(delta, 0.0)
	if _bow_hold_accum_s < interval:
		return false
	_bow_hold_accum_s = 0.0
	var scale := lerpf(0.14, 0.32, strain)
	if _emit_composition(
		"power_bow_hold",
		[{"prim": _prim_low_tick, "scale": scale, "delay_ms": 0}],
		6,
		scale
	):
		bow_hold_pulse_count += 1
		return true
	return false


func stop_power_bow_hold() -> void:
	_bow_hold_accum_s = 0.0


func play_cancel_zone_enter() -> bool:
	if _strength == "off":
		return false
	_bow_hold_accum_s = 0.0
	var now := _now_ms()
	if now - _last_cancel_zone_ms < 80:
		throttled_drop_count += 1
		return false
	_last_cancel_zone_ms = now
	return _emit_composition(
		"cancel_zone",
		[{"prim": _prim_thud, "scale": 0.36, "delay_ms": 0}],
		14,
		0.36
	)


func play_cue_strike(speed_mps: float) -> bool:
	if _strength == "off":
		return false
	var now := _now_ms()
	_last_impact_ms = now
	_bow_hold_accum_s = 0.0
	var sr := clampf((speed_mps - 0.5) / 10.0, 0.0, 1.0)
	var sharp_dur_inv := 1.0 / sqrt(_strike_sharpness)
	if sr < 0.28:
		var light_scale := clampf(lerpf(0.18, 0.36, clampf(sr / 0.28, 0.0, 1.0)) * _strike_sharpness, 0.05, 1.0)
		return _emit_composition(
			"cue_strike",
			[{"prim": _prim_tick, "scale": light_scale, "delay_ms": 0}],
			clampi(int(round(9.0 * sharp_dur_inv)), 6, 14),
			light_scale
		)
	if sr < 0.70:
		var mid_t := clampf((sr - 0.28) / 0.42, 0.0, 1.0)
		var mid_scale := clampf(lerpf(0.46, 0.82, mid_t) * _strike_sharpness, 0.05, 1.0)
		return _emit_composition(
			"cue_strike",
			[{"prim": _prim_click, "scale": mid_scale, "delay_ms": 0}],
			clampi(int(round(lerpf(12.0, 18.0, mid_t) * sharp_dur_inv)), 9, 22),
			mid_scale
		)
	var hi_t := clampf((sr - 0.70) / 0.30, 0.0, 1.0)
	var hi_click := clampf(lerpf(0.88, 1.0, hi_t) * _strike_sharpness, 0.05, 1.0)
	var hi_thud := clampf(lerpf(0.68, 0.92, hi_t) * lerpf(1.0, 1.0 / _strike_sharpness, 0.35), 0.05, 1.0)
	return _emit_composition(
		"cue_strike",
		[
			{"prim": _prim_click, "scale": hi_click, "delay_ms": 0},
			{"prim": _prim_thud, "scale": hi_thud, "delay_ms": 10},
		],
		clampi(int(round(24.0 * sharp_dur_inv)), 18, 28),
		hi_click
	)


func play_ball_hit(impulse: float) -> bool:
	if _strength == "off" or impulse < 0.025:
		return false
	var now := _now_ms()
	if now - _last_ball_hit_ms < 28:
		if impulse <= _last_ball_impulse * 1.15:
			throttled_drop_count += 1
			return false
	_last_ball_hit_ms = now
	_last_ball_impulse = impulse
	_last_impact_ms = now

	var norm := clampf((impulse - 0.025) / (BALL_IMPULSE_REF - 0.025), 0.0, 1.0)
	var curved := pow(norm, 1.32)

	if impulse < 0.14:
		var s_grazing := lerpf(0.06, 0.20, clampf((impulse - 0.025) / 0.115, 0.0, 1.0))
		return _emit_composition(
			"ball_hit",
			[{"prim": _prim_low_tick, "scale": s_grazing, "delay_ms": 0}],
			5,
			s_grazing
		)
	if impulse < 0.36:
		var s_soft := lerpf(0.24, 0.50, clampf((impulse - 0.14) / 0.22, 0.0, 1.0))
		return _emit_composition(
			"ball_hit",
			[{"prim": _prim_tick, "scale": s_soft, "delay_ms": 0}],
			9,
			s_soft
		)
	if impulse < 0.85:
		var s_firm := lerpf(0.56, 0.94, clampf((impulse - 0.36) / 0.49, 0.0, 1.0))
		return _emit_composition(
			"ball_hit",
			[{"prim": _prim_click, "scale": s_firm, "delay_ms": 0}],
			15,
			s_firm
		)
	var s_break_click := clampf(0.92 + 0.08 * curved, 0.92, 1.0)
	var s_break_thud := clampf(0.72 + 0.28 * curved, 0.72, 1.0)
	return _emit_composition(
		"ball_hit",
		[
			{"prim": _prim_click, "scale": s_break_click, "delay_ms": 0},
			{"prim": _prim_thud, "scale": s_break_thud, "delay_ms": 12},
		],
		26,
		s_break_click
	)


func play_cushion(impulse: float) -> bool:
	if _strength == "off" or impulse < 0.05:
		return false
	var now := _now_ms()
	if now - _last_cushion_ms < 32:
		if impulse <= _last_cushion_impulse * 1.2:
			throttled_drop_count += 1
			return false
	_last_cushion_ms = now
	_last_cushion_impulse = impulse
	_last_impact_ms = now

	if impulse < 0.24:
		var s_soft := lerpf(0.08, 0.24, clampf((impulse - 0.05) / 0.19, 0.0, 1.0))
		return _emit_composition(
			"cushion",
			[{"prim": _prim_low_tick, "scale": s_soft, "delay_ms": 0}],
			6,
			s_soft
		)
	var t_heavy := clampf((impulse - 0.24) / (CUSHION_IMPULSE_REF - 0.24), 0.0, 1.0)
	var s_heavy := lerpf(0.30, 0.95, pow(t_heavy, 1.20))
	return _emit_composition(
		"cushion",
		[{"prim": _prim_thud, "scale": s_heavy, "delay_ms": 0}],
		clampi(int(round(lerpf(11.0, 24.0, s_heavy))), 11, 24),
		s_heavy
	)


func play_jaw(impulse: float) -> bool:
	if _strength == "off" or impulse < 0.04:
		return false
	var now := _now_ms()
	if now - _last_jaw_ms < 24:
		throttled_drop_count += 1
		return false
	_last_jaw_ms = now
	_last_impact_ms = now

	if impulse < 0.22:
		var s_soft := lerpf(0.10, 0.28, clampf((impulse - 0.04) / 0.18, 0.0, 1.0))
		return _emit_composition(
			"jaw",
			[{"prim": _prim_low_tick, "scale": s_soft, "delay_ms": 0}],
			6,
			s_soft
		)
	var t_heavy := clampf((impulse - 0.22) / (JAW_IMPULSE_REF - 0.22), 0.0, 1.0)
	var s_heavy := lerpf(0.36, 0.92, pow(t_heavy, 1.15))
	return _emit_composition(
		"jaw",
		[{"prim": _prim_tick, "scale": s_heavy, "delay_ms": 0}],
		clampi(int(round(lerpf(9.0, 18.0, s_heavy))), 9, 18),
		s_heavy
	)


func play_pocket(is_scratch: bool = false) -> bool:
	if _strength == "off":
		return false
	_last_impact_ms = _now_ms()
	if is_scratch:
		return _emit_composition(
			"pocket_scratch",
			[
				{"prim": _prim_thud, "scale": 0.70, "delay_ms": 0},
				{"prim": _prim_low_tick, "scale": 0.30, "delay_ms": 65},
				{"prim": _prim_low_tick, "scale": 0.17, "delay_ms": 85},
				{"prim": _prim_thud, "scale": 0.32, "delay_ms": 105},
			],
			28,
			0.70
		)
	return _emit_composition(
		"pocket",
		[
			{"prim": _prim_tick, "scale": 0.42, "delay_ms": 0},
			{"prim": _prim_thud, "scale": 0.76, "delay_ms": 48},
			{"prim": _prim_low_tick, "scale": 0.36, "delay_ms": 72},
			{"prim": _prim_low_tick, "scale": 0.28, "delay_ms": 58},
			{"prim": _prim_low_tick, "scale": 0.19, "delay_ms": 68},
			{"prim": _prim_low_tick, "scale": 0.11, "delay_ms": 84},
			{"prim": _prim_thud, "scale": 0.26, "delay_ms": 92},
		],
		28,
		0.76
	)


func play_hot_ignition(hot_tier: int) -> bool:
	if _strength == "off":
		return false
	_last_impact_ms = _now_ms()
	var click_scale := 0.95 if hot_tier >= 3 else 0.82
	return _emit_composition(
		"hot_ignition",
		[
			{"prim": _prim_quick_rise, "scale": 0.75, "delay_ms": 0},
			{"prim": _prim_click, "scale": click_scale, "delay_ms": 20},
		],
		28,
		click_scale
	)


func update_rolling(total_speed: float, delta: float) -> bool:
	if _strength == "off" or not _roll_enabled or total_speed < 0.85:
		_roll_accum_s = 0.0
		return false
	# Skip cloth micro-buzz on legacy ERM motors ("basic") to avoid mushy vibration.
	if _backend_mode == "basic":
		_roll_accum_s = 0.0
		return false
	var now := _now_ms()
	# Yield for 140ms after any crisp impact so rolling texture never masks collisions.
	if now - _last_impact_ms < 140:
		_roll_accum_s = 0.0
		return false

	var interval := lerpf(0.115, 0.042, clampf((total_speed - 0.85) / 5.5, 0.0, 1.0)) / _roll_density
	_roll_accum_s += maxf(delta, 0.0)
	if _roll_accum_s < interval:
		return false
	_roll_accum_s = 0.0

	var scale := clampf(lerpf(0.06, 0.15, clampf((total_speed - 0.85) / 6.0, 0.0, 1.0)) * lerpf(1.0, _roll_density, 0.5), 0.05, 0.25)
	if _emit_composition(
		"rolling",
		[{"prim": _prim_low_tick, "scale": scale, "delay_ms": 0}],
		6,
		scale
	):
		roll_pulse_count += 1
		return true
	return false


func stop_rolling() -> void:
	_roll_accum_s = 0.0


func play_ui_tap() -> bool:
	if _strength == "off":
		return false
	var now := _now_ms()
	if now - _last_ui_tap_ms < 25:
		throttled_drop_count += 1
		return false
	_last_ui_tap_ms = now
	return _emit_composition(
		"ui_tap",
		[{"prim": _prim_tick, "scale": 0.28, "delay_ms": 0}],
		7,
		0.28
	)


func play_miscue_haptic(intensity: float = 0.85) -> void:
	if _strength == "off":
		return
	var amp := clampf(intensity, 0.25, 1.0)
	_last_impact_ms = _now_ms()
	_bow_hold_accum_s = 0.0
	_emit_composition(
		"miscue",
		[
			{"prim": _prim_tick, "scale": clampf(0.76 * amp, 0.20, 1.0), "delay_ms": 0},
			{"prim": _prim_low_tick, "scale": clampf(0.56 * amp, 0.16, 0.85), "delay_ms": 28},
		],
		16,
		clampf(0.76 * amp, 0.20, 1.0)
	)


func play_turn_notify(is_ball_in_hand: bool = false) -> void:
	if _strength == "off":
		return
	var second_prim := _prim_quick_rise if is_ball_in_hand else _prim_click
	var first_scale := 0.52 if is_ball_in_hand else 0.44
	var second_scale := 0.72 if is_ball_in_hand else 0.58
	_emit_composition(
		"turn_notify",
		[
			{"prim": _prim_click, "scale": first_scale, "delay_ms": 0},
			{"prim": second_prim, "scale": second_scale, "delay_ms": 90},
		],
		18,
		second_scale
	)


# ---------------------------------------------------------------------------
# Street-Tech Refined UI & Combo Haptics Primitives
# ---------------------------------------------------------------------------

func pulse_ui_confirm() -> bool:
	## Crisp, snappy medium-short haptic pulse for primary CTA confirmation.
	if _strength == "off":
		return false
	var now := _now_ms()
	if now - _last_ui_confirm_ms < 35:
		throttled_drop_count += 1
		return false
	_last_ui_confirm_ms = now
	return _emit_composition(
		"ui_confirm",
		[
			{"prim": _prim_click, "scale": 0.56, "delay_ms": 0},
			{"prim": _prim_tick, "scale": 0.28, "delay_ms": 22},
		],
		14,
		0.56
	)


func pulse_ui_tab() -> bool:
	## Ultra-light detent tick for switching tabs or filter pills.
	if _strength == "off":
		return false
	var now := _now_ms()
	if now - _last_ui_tab_ms < 20:
		throttled_drop_count += 1
		return false
	_last_ui_tab_ms = now
	return _emit_composition(
		"ui_tab",
		[{"prim": _prim_low_tick, "scale": 0.24, "delay_ms": 0}],
		6,
		0.24
	)


func pulse_ui_back() -> bool:
	## Soft gentle touch for closing modals or stepping back.
	if _strength == "off":
		return false
	var now := _now_ms()
	if now - _last_ui_back_ms < 25:
		throttled_drop_count += 1
		return false
	_last_ui_back_ms = now
	return _emit_composition(
		"ui_back",
		[{"prim": _prim_low_tick, "scale": 0.18, "delay_ms": 0}],
		6,
		0.18
	)


func pulse_pocket_skill(is_eight_ball: bool = false) -> bool:
	## Compound double-pulse for skill pockets and clutch 8-ball finishes.
	if _strength == "off":
		return false
	_last_impact_ms = _now_ms()
	if is_eight_ball:
		return _emit_composition(
			"pocket_eight_ball",
			[
				{"prim": _prim_quick_rise, "scale": 0.84, "delay_ms": 0},
				{"prim": _prim_click, "scale": 0.98, "delay_ms": 26},
				{"prim": _prim_thud, "scale": 0.92, "delay_ms": 42},
			],
			28,
			0.98
		)
	return _emit_composition(
		"pocket_skill",
		[
			{"prim": _prim_quick_rise, "scale": 0.62, "delay_ms": 0},
			{"prim": _prim_click, "scale": 0.84, "delay_ms": 30},
		],
		22,
		0.84
	)


func pulse_rush_countdown(urgent: bool = false) -> bool:
	## Stopwatch tick pulse for speed-clear countdown (gentle normal tick / insistent urgent double-tap).
	if _strength == "off":
		return false
	var now := _now_ms()
	if now - _last_rush_tick_ms < 80:
		throttled_drop_count += 1
		return false
	_last_rush_tick_ms = now
	if urgent:
		return _emit_composition(
			"rush_countdown_urgent",
			[
				{"prim": _prim_click, "scale": 0.68, "delay_ms": 0},
				{"prim": _prim_tick, "scale": 0.50, "delay_ms": 40},
			],
			16,
			0.68
		)
	return _emit_composition(
		"rush_countdown",
		[{"prim": _prim_tick, "scale": 0.34, "delay_ms": 0}],
		8,
		0.34
	)
