class_name VfxManager
extends Node3D

## Physical billiard particle VFX manager (100% headless-safe, zero Vulkan compute passes):
## - Powered by lightweight CPUParticles3D to eliminate Adreno mobile Vulkan compute/GMEM stalls
## - Soft radial Gaussian chalk puff on cue strike (scaled by speed & English)
## - Micro-dust burst on firm/hard ball-ball impacts (impulse >= 0.48) with smart burst rate-limiting
## - Gentle drifting ambient dust motes inside the overhead billiard light volume

const CHALK_POOL_SIZE := 4
const CHALK_BURST_POOL_SIZE := 4
const IMPACT_POOL_SIZE := 6
const IMPACT_SPARK_POOL_SIZE := 4
const POCKET_RING_POOL_SIZE := 6
const IMPACT_MIN_IMPULSE := 0.48
const IMPACT_COOLDOWN_MS := 35
const IMPACT_WINDOW_MS := 60
const IMPACT_MAX_PER_WINDOW := 3

var _vfx_enabled: bool = true
var _puff_tex: ImageTexture = null
var _flame_tex: ImageTexture = null
var _ring_tex: ImageTexture = null
var _spark_tex: ImageTexture = null
var _ambient_motes: CPUParticles3D = null
var _chalk_pool: Array[CPUParticles3D] = []
var _impact_pool: Array[CPUParticles3D] = []
var _cue_fire_plume: CPUParticles3D = null
var _cue_fire_burst: CPUParticles3D = null
var _fire_ramp_warm: Gradient = null
var _fire_ramp_orange: Gradient = null
var _fire_ramp_blue: Gradient = null
var _cue_hot_tier: int = 0
var _next_chalk: int = 0
var _next_impact: int = 0
var _last_impact_emit_ms: int = -1000
var _last_impact_impulse: float = 0.0
var _recent_impact_times_ms: Array[int] = []

# Street-tech VFX subsystem container (keeps direct CPUParticles3D children invariant at 13,
# while guaranteeing 0 GPUParticles3D and SHADOW_CASTING_SETTING_OFF across the entire subtree).
var _street_vfx_root: Node3D = null
var _chalk_burst_pool: Array[CPUParticles3D] = []
var _next_chalk_burst: int = 0
var _impact_spark_pool: Array[CPUParticles3D] = []
var _next_impact_spark: int = 0
var _hot_ember_layer: CPUParticles3D = null
var _pocket_rings: Array[Dictionary] = []
var _next_pocket_ring: int = 0
var _active_ring_count: int = 0

var _spark_ramp_normal: Gradient = null
var _spark_ramp_skill: Gradient = null
var _spark_ramp_eight_ball: Gradient = null
var _impact_spark_ramp_clean: Gradient = null
var _impact_spark_ramp_hot_orange: Gradient = null
var _impact_spark_ramp_hot_blue: Gradient = null

var total_chalk_emissions: int = 0
var total_chalk_burst_emissions: int = 0
var total_impact_emissions: int = 0
var total_hot_burst_emissions: int = 0
var total_pocket_ring_emissions: int = 0
var last_pocket_ring_tier: String = ""


func _ready() -> void:
	_puff_tex = _create_gaussian_puff_texture(64)
	_flame_tex = _create_flame_tongue_texture(64)
	_ring_tex = _create_neon_ring_texture(128)
	_spark_tex = _create_spark_streak_texture(32)
	_build_ambient_motes()
	_build_chalk_pool()
	_build_impact_pool()
	_build_cue_fire_vfx()
	_build_street_vfx_layers()
	set_vfx_enabled(_vfx_enabled)


func _process(delta: float) -> void:
	if _active_ring_count <= 0 or _pocket_rings.is_empty():
		return
	var still_active := 0
	for slot in _pocket_rings:
		if not bool(slot["active"]):
			continue
		var elapsed: float = float(slot["elapsed"]) + maxf(delta, 0.0)
		var duration: float = float(slot["duration"])
		slot["elapsed"] = elapsed
		if elapsed >= duration:
			slot["active"] = false
			var m1: MeshInstance3D = slot["primary_mesh"]
			var m2: MeshInstance3D = slot["secondary_mesh"]
			m1.visible = false
			m2.visible = false
			continue
		still_active += 1
		_update_pocket_ring_visual(slot, elapsed, duration)
	_active_ring_count = still_active


func is_vfx_enabled() -> bool:
	return _vfx_enabled


func set_vfx_enabled(enabled: bool) -> void:
	_vfx_enabled = enabled
	if _ambient_motes != null:
		_ambient_motes.emitting = enabled
		_ambient_motes.visible = enabled
	if _cue_fire_plume != null:
		_cue_fire_plume.emitting = enabled and (_cue_hot_tier > 0)
		_cue_fire_plume.visible = enabled and (_cue_hot_tier > 0)
	if _hot_ember_layer != null:
		_hot_ember_layer.emitting = enabled and (_cue_hot_tier >= 2)
		_hot_ember_layer.visible = enabled and (_cue_hot_tier >= 2)
	if not enabled:
		for p in _chalk_pool:
			p.emitting = false
		for p in _chalk_burst_pool:
			p.emitting = false
		for p in _impact_pool:
			p.emitting = false
		for p in _impact_spark_pool:
			p.emitting = false
		if _cue_fire_burst != null:
			_cue_fire_burst.emitting = false
		for slot in _pocket_rings:
			slot["active"] = false
			(slot["primary_mesh"] as MeshInstance3D).visible = false
			(slot["secondary_mesh"] as MeshInstance3D).visible = false
			(slot["sparks"] as CPUParticles3D).emitting = false
		_active_ring_count = 0


func get_cue_hot_tier() -> int:
	return _cue_hot_tier


func set_cue_hot_tier(tier: int, cue_pos: Vector3 = Vector3.ZERO) -> void:
	var clamped := clampi(tier, 0, 3)
	_cue_hot_tier = clamped
	if _cue_fire_plume == null:
		return
	if cue_pos != Vector3.ZERO:
		_cue_fire_plume.global_position = cue_pos + Vector3(0.0, 0.014, 0.0)
	if clamped <= 0 or not _vfx_enabled:
		_cue_fire_plume.emitting = false
		_cue_fire_plume.visible = false
		if _hot_ember_layer != null:
			_hot_ember_layer.emitting = false
			_hot_ember_layer.visible = false
		return

	match clamped:
		1:
			_cue_fire_plume.color_ramp = _fire_ramp_warm
			_cue_fire_plume.lifetime = 0.34
			_cue_fire_plume.gravity = Vector3(0.0, 0.45, 0.0)
			_cue_fire_plume.initial_velocity_min = 0.04
			_cue_fire_plume.initial_velocity_max = 0.13
			_cue_fire_plume.scale_amount_min = 0.42
			_cue_fire_plume.scale_amount_max = 0.74
		2:
			_cue_fire_plume.color_ramp = _fire_ramp_orange
			_cue_fire_plume.lifetime = 0.44
			_cue_fire_plume.gravity = Vector3(0.0, 0.88, 0.0)
			_cue_fire_plume.initial_velocity_min = 0.08
			_cue_fire_plume.initial_velocity_max = 0.24
			_cue_fire_plume.scale_amount_min = 0.70
			_cue_fire_plume.scale_amount_max = 1.18
		3:
			_cue_fire_plume.color_ramp = _fire_ramp_blue
			_cue_fire_plume.lifetime = 0.48
			_cue_fire_plume.gravity = Vector3(0.0, 0.98, 0.0)
			_cue_fire_plume.initial_velocity_min = 0.10
			_cue_fire_plume.initial_velocity_max = 0.30
			_cue_fire_plume.scale_amount_min = 0.76
			_cue_fire_plume.scale_amount_max = 1.26

	_cue_fire_plume.visible = true
	if not _cue_fire_plume.emitting:
		_cue_fire_plume.emitting = true

	if _hot_ember_layer != null:
		if cue_pos != Vector3.ZERO:
			_hot_ember_layer.global_position = cue_pos + Vector3(0.0, 0.018, 0.0)
		if clamped >= 2:
			_hot_ember_layer.color_ramp = _impact_spark_ramp_hot_blue if clamped >= 3 else _impact_spark_ramp_hot_orange
			_hot_ember_layer.initial_velocity_min = 0.14 if clamped == 2 else 0.20
			_hot_ember_layer.initial_velocity_max = 0.36 if clamped == 2 else 0.50
			_hot_ember_layer.visible = true
			if not _hot_ember_layer.emitting:
				_hot_ember_layer.emitting = true
		else:
			_hot_ember_layer.emitting = false
			_hot_ember_layer.visible = false


func update_cue_fire_position(cue_pos: Vector3, cue_speed: float = 0.0) -> void:
	if _cue_fire_plume == null or _cue_hot_tier <= 0 or not _vfx_enabled:
		return
	_cue_fire_plume.global_position = cue_pos + Vector3(0.0, 0.014, 0.0)
	# Lengthen comet flame trail gently when cue ball rockets across the cloth!
	var spd_boost := clampf(cue_speed / 6.0, 0.0, 1.0)
	var base_life := 0.34 if _cue_hot_tier == 1 else (0.44 if _cue_hot_tier == 2 else 0.48)
	_cue_fire_plume.lifetime = base_life + spd_boost * 0.16
	if _hot_ember_layer != null and _cue_hot_tier >= 2:
		_hot_ember_layer.global_position = cue_pos + Vector3(0.0, 0.018, 0.0)


func emit_hot_impact_burst(pos: Vector3, tier: int = 2) -> void:
	if not _vfx_enabled or _cue_fire_burst == null:
		return
	var clamped := clampi(tier, 1, 3)
	if clamped == 3:
		_cue_fire_burst.color_ramp = _fire_ramp_blue
		_cue_fire_burst.scale_amount_max = 1.65
	elif clamped == 2:
		_cue_fire_burst.color_ramp = _fire_ramp_orange
		_cue_fire_burst.scale_amount_max = 1.48
	else:
		_cue_fire_burst.color_ramp = _fire_ramp_warm
		_cue_fire_burst.scale_amount_max = 1.05
	_cue_fire_burst.global_position = pos + Vector3(0.0, 0.006, 0.0)
	_cue_fire_burst.restart()
	_cue_fire_burst.emitting = true
	total_hot_burst_emissions += 1


func emit_chalk_puff(pos: Vector3, aim_dir: Vector3, speed: float, spin_mag: float) -> void:
	if not _vfx_enabled or _chalk_pool.is_empty():
		return

	var p := _chalk_pool[_next_chalk]
	_next_chalk = (_next_chalk + 1) % _chalk_pool.size()

	var spd_norm := clampf(speed / 10.0, 0.0, 1.0)
	var spin_norm := clampf(spin_mag / 0.80, 0.0, 1.0)

	var dir := aim_dir
	if dir.length_squared() < 1e-6:
		dir = Vector3(1.0, 0.0, 0.0)
	else:
		dir = dir.normalized()
	var emit_dir := (dir * 0.85 + Vector3(0.0, 0.38, 0.0)).normalized()

	p.direction = emit_dir
	p.initial_velocity_min = lerpf(0.12, 0.28, spd_norm)
	p.initial_velocity_max = lerpf(0.28, 0.82, spd_norm) + spin_norm * 0.14
	p.scale_amount_min = lerpf(0.55, 0.72, spd_norm)
	p.scale_amount_max = lerpf(1.05, 1.45, spd_norm) + spin_norm * 0.15

	p.global_position = pos
	p.restart()
	p.emitting = true
	total_chalk_emissions += 1


func emit_impact_burst(pos: Vector3, impulse: float) -> void:
	if not _vfx_enabled or impulse < IMPACT_MIN_IMPULSE or _impact_pool.is_empty():
		return

	var now_ms := Time.get_ticks_msec()
	_prune_recent_impacts(now_ms)
	if _recent_impact_times_ms.size() >= IMPACT_MAX_PER_WINDOW:
		return
	if now_ms - _last_impact_emit_ms < IMPACT_COOLDOWN_MS and impulse <= _last_impact_impulse:
		return

	_last_impact_emit_ms = now_ms
	_last_impact_impulse = impulse
	_recent_impact_times_ms.append(now_ms)

	var p := _impact_pool[_next_impact]
	_next_impact = (_next_impact + 1) % _impact_pool.size()

	var t := clampf((impulse - IMPACT_MIN_IMPULSE) / 1.10, 0.0, 1.0)
	p.initial_velocity_min = lerpf(0.22, 0.45, t)
	p.initial_velocity_max = lerpf(0.55, 1.25, t)
	p.scale_amount_min = lerpf(0.52, 0.68, t)
	p.scale_amount_max = lerpf(0.95, 1.32, t)

	p.global_position = pos
	p.restart()
	p.emitting = true
	total_impact_emissions += 1

	# Layer crisp street-tech micro-sparks on firm/hard hits or while hot-streak is active.
	if impulse >= 0.70 or _cue_hot_tier >= 2:
		_emit_impact_spark_accent(pos, impulse, _cue_hot_tier)


func spawn_chalk_burst(pos: Vector3, strike_dir: Vector3, power_ratio: float, spin_mag: float) -> void:
	## Refined pale-blue chalk powder micro-mist burst at the cue-tip contact point.
	## Dynamically scales particle count, velocity, spread and mist softness with power & English.
	if not _vfx_enabled or _chalk_burst_pool.is_empty():
		return

	var p_norm := clampf(power_ratio, 0.0, 1.0)
	var s_norm := clampf(spin_mag, 0.0, 1.0)
	var energy := clampf(p_norm * 0.72 + s_norm * 0.45, 0.0, 1.0)
	# Keep very soft tap shots ultra-clean (no distracting cloud unless strong English is applied).
	if p_norm < 0.22 and s_norm < 0.20:
		return

	var p := _chalk_burst_pool[_next_chalk_burst]
	_next_chalk_burst = (_next_chalk_burst + 1) % _chalk_burst_pool.size()

	var dir := strike_dir
	if dir.length_squared() < 1e-6:
		dir = Vector3(1.0, 0.0, 0.0)
	else:
		dir = dir.normalized()
	# Forward-upward chalk plume with subtle lateral shear from English spin.
	var emit_dir := (dir * 0.78 + Vector3(0.0, 0.42 + s_norm * 0.12, 0.0)).normalized()

	var is_mobile := GraphicsSettings.is_mobile_platform()
	var min_amt := 10 if is_mobile else 14
	var max_amt := 24 if is_mobile else 34
	p.amount = clampi(int(round(lerpf(float(min_amt), float(max_amt), energy))), min_amt, max_amt)
	p.direction = emit_dir
	p.spread = lerpf(36.0, 68.0, clampf(s_norm * 0.7 + p_norm * 0.3, 0.0, 1.0))
	p.lifetime = lerpf(0.50, 0.82, energy)
	p.initial_velocity_min = lerpf(0.10, 0.26, p_norm) + s_norm * 0.06
	p.initial_velocity_max = lerpf(0.28, 0.78, p_norm) + s_norm * 0.22
	p.scale_amount_min = lerpf(0.42, 0.66, energy)
	p.scale_amount_max = lerpf(0.88, 1.32, energy)

	p.global_position = pos + Vector3(0.0, 0.004, 0.0)
	p.restart()
	p.emitting = true
	total_chalk_burst_emissions += 1


func spawn_pocket_neon_ring(pocket_pos: Vector3, tier: String = "normal") -> void:
	## Table-hugging neon shockwave ring + crisp sparks above a pocket mouth on object-ball drop.
	## Tiers:
	##   - "normal":     Emerald green single shockwave ring + mint sparks
	##   - "skill":      Tech-cyan primary + electric-orange accent ring + dual-tone sparks
	##   - "eight_ball": Fluorescent acid-lime + blazing-gold dual shockwave explosion + dense sparks
	if not _vfx_enabled or _pocket_rings.is_empty():
		return

	var norm_tier := tier.to_lower()
	if norm_tier != "skill" and norm_tier != "eight_ball":
		norm_tier = "normal"

	var slot: Dictionary = _pocket_rings[_next_pocket_ring]
	_next_pocket_ring = (_next_pocket_ring + 1) % _pocket_rings.size()

	var m1: MeshInstance3D = slot["primary_mesh"]
	var m2: MeshInstance3D = slot["secondary_mesh"]
	var mat1: StandardMaterial3D = slot["primary_mat"]
	var mat2: StandardMaterial3D = slot["secondary_mat"]
	var sparks: CPUParticles3D = slot["sparks"]

	var anchor := pocket_pos + Vector3(0.0, 0.008, 0.0)
	m1.global_position = anchor
	m2.global_position = anchor + Vector3(0.0, 0.003, 0.0)
	sparks.global_position = anchor + Vector3(0.0, 0.006, 0.0)

	var is_mobile := GraphicsSettings.is_mobile_platform()
	match norm_tier:
		"eight_ball":
			slot["duration"] = 0.58
			slot["start_scale_1"] = 0.085
			slot["end_scale_1"] = 0.34
			slot["color_1"] = Color(0.76, 1.0, 0.14, 1.0) # Fluorescent acid-lime
			slot["use_secondary"] = true
			slot["secondary_delay"] = 0.075
			slot["start_scale_2"] = 0.090
			slot["end_scale_2"] = 0.44
			slot["color_2"] = Color(1.0, 0.74, 0.10, 0.98) # Blazing gold
			sparks.color_ramp = _spark_ramp_eight_ball
			sparks.amount = 24 if is_mobile else 36
			sparks.lifetime = 0.62
			sparks.initial_velocity_min = 0.36
			sparks.initial_velocity_max = 1.05
			sparks.scale_amount_min = 0.78
			sparks.scale_amount_max = 1.48
		"skill":
			slot["duration"] = 0.46
			slot["start_scale_1"] = 0.078
			slot["end_scale_1"] = 0.27
			slot["color_1"] = Color(0.10, 0.94, 1.0, 0.96) # Tech cyan
			slot["use_secondary"] = true
			slot["secondary_delay"] = 0.060
			slot["start_scale_2"] = 0.076
			slot["end_scale_2"] = 0.31
			slot["color_2"] = Color(1.0, 0.48, 0.08, 0.88) # Electric orange
			sparks.color_ramp = _spark_ramp_skill
			sparks.amount = 18 if is_mobile else 26
			sparks.lifetime = 0.48
			sparks.initial_velocity_min = 0.28
			sparks.initial_velocity_max = 0.82
			sparks.scale_amount_min = 0.64
			sparks.scale_amount_max = 1.24
		_:
			slot["duration"] = 0.36
			slot["start_scale_1"] = 0.070
			slot["end_scale_1"] = 0.21
			slot["color_1"] = Color(0.16, 0.95, 0.56, 0.90) # Emerald green
			slot["use_secondary"] = false
			slot["secondary_delay"] = 0.0
			slot["start_scale_2"] = 0.070
			slot["end_scale_2"] = 0.21
			slot["color_2"] = Color(0.16, 0.95, 0.56, 0.0)
			sparks.color_ramp = _spark_ramp_normal
			sparks.amount = 12 if is_mobile else 18
			sparks.lifetime = 0.38
			sparks.initial_velocity_min = 0.20
			sparks.initial_velocity_max = 0.58
			sparks.scale_amount_min = 0.52
			sparks.scale_amount_max = 0.98

	slot["elapsed"] = 0.0
	slot["active"] = true
	mat1.albedo_color = slot["color_1"] as Color
	mat2.albedo_color = Color(0.0, 0.0, 0.0, 0.0)
	var s0: float = float(slot["start_scale_1"])
	m1.scale = Vector3(s0, s0, s0)
	m1.visible = true
	m2.visible = false

	sparks.restart()
	sparks.emitting = true

	var cnt := 0
	for s in _pocket_rings:
		if bool(s["active"]):
			cnt += 1
	_active_ring_count = cnt

	last_pocket_ring_tier = norm_tier
	total_pocket_ring_emissions += 1


func spawn_ball_impact(pos: Vector3, impulse: float, hot_tier: int = -1) -> void:
	## Enhanced street-tech ball impact entry point: triggers core burst + hot-tier layered sparks.
	if not _vfx_enabled:
		return
	var prev_count := total_impact_emissions
	emit_impact_burst(pos, impulse)
	var eff_tier := _cue_hot_tier if hot_tier < 0 else clampi(hot_tier, 0, 3)
	if total_impact_emissions > prev_count and eff_tier >= 1 and impulse >= 0.55:
		_emit_impact_spark_accent(pos, impulse, eff_tier)


func _emit_impact_spark_accent(pos: Vector3, impulse: float, hot_tier: int) -> void:
	if not _vfx_enabled or _impact_spark_pool.is_empty():
		return
	var p := _impact_spark_pool[_next_impact_spark]
	_next_impact_spark = (_next_impact_spark + 1) % _impact_spark_pool.size()
	var t := clampf((impulse - 0.50) / 1.10, 0.0, 1.0)
	if hot_tier >= 3:
		p.color_ramp = _impact_spark_ramp_hot_blue
	elif hot_tier >= 2:
		p.color_ramp = _impact_spark_ramp_hot_orange
	else:
		p.color_ramp = _impact_spark_ramp_clean
	p.initial_velocity_min = lerpf(0.35, 0.65, t)
	p.initial_velocity_max = lerpf(0.85, 1.65, t)
	p.scale_amount_min = lerpf(0.55, 0.85, t)
	p.scale_amount_max = lerpf(0.95, 1.45, t)
	p.global_position = pos + Vector3(0.0, 0.006, 0.0)
	p.restart()
	p.emitting = true


func _update_pocket_ring_visual(slot: Dictionary, elapsed: float, duration: float) -> void:
	var t1 := clampf(elapsed / maxf(duration, 0.001), 0.0, 1.0)
	# Snappy ease-out cubic expansion so shockwave pops immediately on ball drop.
	var ease1 := 1.0 - pow(1.0 - t1, 3.0)
	var s1 := lerpf(float(slot["start_scale_1"]), float(slot["end_scale_1"]), ease1)
	var c1: Color = slot["color_1"]
	var alpha1 := c1.a * (1.0 - smoothstep_f(0.18, 1.0, t1))
	var m1: MeshInstance3D = slot["primary_mesh"]
	var mat1: StandardMaterial3D = slot["primary_mat"]
	m1.scale = Vector3(s1, s1, s1)
	mat1.albedo_color = Color(c1.r, c1.g, c1.b, clampf(alpha1, 0.0, 1.0))
	m1.visible = alpha1 > 0.01

	var m2: MeshInstance3D = slot["secondary_mesh"]
	if not bool(slot["use_secondary"]):
		m2.visible = false
		return
	var delay2: float = float(slot["secondary_delay"])
	if elapsed < delay2:
		m2.visible = false
		return
	var t2 := clampf((elapsed - delay2) / maxf(duration - delay2, 0.001), 0.0, 1.0)
	var ease2 := 1.0 - pow(1.0 - t2, 2.6)
	var s2 := lerpf(float(slot["start_scale_2"]), float(slot["end_scale_2"]), ease2)
	var c2: Color = slot["color_2"]
	var alpha2 := c2.a * (1.0 - smoothstep_f(0.14, 1.0, t2))
	var mat2: StandardMaterial3D = slot["secondary_mat"]
	m2.scale = Vector3(s2, s2, s2)
	mat2.albedo_color = Color(c2.r, c2.g, c2.b, clampf(alpha2, 0.0, 1.0))
	m2.visible = alpha2 > 0.01


func _prune_recent_impacts(now_ms: int) -> void:
	while not _recent_impact_times_ms.is_empty() and now_ms - _recent_impact_times_ms[0] > IMPACT_WINDOW_MS:
		_recent_impact_times_ms.pop_front()


func _build_ambient_motes() -> void:
	_ambient_motes = CPUParticles3D.new()
	_ambient_motes.name = "AmbientLightMotes"
	_ambient_motes.position = Vector3(0.0, 0.88, 0.0)
	_ambient_motes.amount = 36
	_ambient_motes.lifetime = 7.5
	_ambient_motes.preprocess = 2.0
	_ambient_motes.local_coords = false
	_ambient_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_ambient_motes.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	_ambient_motes.emission_box_extents = Vector3(1.15, 0.52, 0.52)
	_ambient_motes.direction = Vector3(0.25, 0.08, 0.12)
	_ambient_motes.spread = 180.0
	_ambient_motes.gravity = Vector3(0.0, -0.0025, 0.0)
	_ambient_motes.initial_velocity_min = 0.004
	_ambient_motes.initial_velocity_max = 0.015
	_ambient_motes.damping_min = 0.05
	_ambient_motes.damping_max = 0.12
	_ambient_motes.scale_amount_min = 0.70
	_ambient_motes.scale_amount_max = 1.35
	_ambient_motes.color_ramp = _make_color_gradient([
		[0.0, Color(1.0, 0.95, 0.84, 0.0)],
		[0.18, Color(1.0, 0.95, 0.84, 0.16)],
		[0.80, Color(1.0, 0.94, 0.82, 0.14)],
		[1.0, Color(1.0, 0.94, 0.82, 0.0)],
	])

	var quad := QuadMesh.new()
	quad.size = Vector2(0.008, 0.008)
	quad.material = _make_particle_material(true)
	_ambient_motes.mesh = quad
	add_child(_ambient_motes)


func _build_chalk_pool() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.024, 0.024)
	quad.material = _make_particle_material(false)

	var ramp := _make_color_gradient([
		[0.0, Color(0.62, 0.82, 0.98, 0.55)],
		[0.25, Color(0.58, 0.78, 0.96, 0.44)],
		[0.70, Color(0.56, 0.76, 0.94, 0.14)],
		[1.0, Color(0.56, 0.76, 0.94, 0.0)],
	])
	var scale_curve := _make_scale_curve(0.45, 2.20)

	for i in range(CHALK_POOL_SIZE):
		var p := CPUParticles3D.new()
		p.name = "ChalkPuff_%d" % i
		p.amount = 24
		p.lifetime = 0.72
		p.one_shot = true
		p.explosiveness = 0.92
		p.local_coords = false
		p.emitting = false
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.007
		p.direction = Vector3(1.0, 0.35, 0.0).normalized()
		p.spread = 52.0
		p.gravity = Vector3(0.0, -0.08, 0.0)
		p.initial_velocity_min = 0.14
		p.initial_velocity_max = 0.45
		p.damping_min = 2.9
		p.damping_max = 3.5
		p.scale_amount_min = 0.65
		p.scale_amount_max = 1.35
		p.scale_amount_curve = scale_curve
		p.color_ramp = ramp
		p.mesh = quad
		add_child(p)
		_chalk_pool.append(p)


func _build_impact_pool() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.013, 0.013)
	quad.material = _make_particle_material(true)

	var ramp := _make_color_gradient([
		[0.0, Color(0.92, 0.95, 0.98, 0.52)],
		[0.35, Color(0.84, 0.90, 0.96, 0.28)],
		[1.0, Color(0.78, 0.86, 0.94, 0.0)],
	])
	var scale_curve := _make_scale_curve(0.85, 0.25)

	for i in range(IMPACT_POOL_SIZE):
		var p := CPUParticles3D.new()
		p.name = "ImpactBurst_%d" % i
		p.amount = 12
		p.lifetime = 0.38
		p.one_shot = true
		p.explosiveness = 0.96
		p.local_coords = false
		p.emitting = false
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		p.emission_sphere_radius = 0.004
		p.direction = Vector3(0.0, 0.35, 0.0)
		p.spread = 180.0
		p.flatness = 0.55
		p.gravity = Vector3(0.0, -0.35, 0.0)
		p.initial_velocity_min = 0.25
		p.initial_velocity_max = 0.75
		p.damping_min = 4.2
		p.damping_max = 5.6
		p.scale_amount_min = 0.60
		p.scale_amount_max = 1.25
		p.scale_amount_curve = scale_curve
		p.color_ramp = ramp
		p.mesh = quad
		add_child(p)
		_impact_pool.append(p)


func _build_cue_fire_vfx() -> void:
	# Alpha-blended (BLEND_MODE_MIX) rich saturated ramps cut crisply over bright lake-blue AND emerald-green cloth
	# without washing out toward white under AgX tonemapping!
	_fire_ramp_warm = _make_color_gradient([
		[0.0, Color(1.0, 0.86, 0.22, 0.80)],
		[0.52, Color(1.0, 0.54, 0.06, 0.58)],
		[1.0, Color(0.95, 0.24, 0.02, 0.0)],
	])
	_fire_ramp_orange = _make_color_gradient([
		[0.0, Color(1.0, 0.78, 0.14, 0.94)],
		[0.26, Color(1.0, 0.36, 0.02, 0.94)],
		[0.64, Color(0.94, 0.12, 0.01, 0.80)],
		[1.0, Color(0.70, 0.04, 0.005, 0.0)],
	])
	_fire_ramp_blue = _make_color_gradient([
		[0.0, Color(0.45, 0.94, 1.0, 0.94)],
		[0.26, Color(0.18, 0.56, 1.0, 0.94)],
		[0.62, Color(0.52, 0.16, 1.0, 0.84)],
		[1.0, Color(0.28, 0.04, 0.72, 0.0)],
	])

	var plume_mat := _make_particle_material(false, _flame_tex)
	plume_mat.albedo_color = Color(1.35, 1.35, 1.35, 1.0)
	var plume_quad := QuadMesh.new()
	plume_quad.size = Vector2(0.036, 0.056)
	plume_quad.material = plume_mat

	var is_mobile := GraphicsSettings.is_mobile_platform()
	_cue_fire_plume = CPUParticles3D.new()
	_cue_fire_plume.name = "CueFirePlume"
	_cue_fire_plume.amount = 34 if is_mobile else 50
	_cue_fire_plume.lifetime = 0.44
	_cue_fire_plume.local_coords = false
	_cue_fire_plume.emitting = false
	_cue_fire_plume.visible = false
	_cue_fire_plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Crown ring wraps flames around Ball_0's rim so the molten/lightning orb stays hero-visible!
	_cue_fire_plume.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_cue_fire_plume.emission_ring_axis = Vector3(0.0, 1.0, 0.0)
	_cue_fire_plume.emission_ring_radius = 0.025
	_cue_fire_plume.emission_ring_inner_radius = 0.017
	_cue_fire_plume.emission_ring_height = 0.016
	_cue_fire_plume.direction = Vector3(0.0, 1.0, 0.0)
	_cue_fire_plume.spread = 32.0
	_cue_fire_plume.gravity = Vector3(0.0, 0.88, 0.0)
	_cue_fire_plume.initial_velocity_min = 0.08
	_cue_fire_plume.initial_velocity_max = 0.24
	_cue_fire_plume.damping_min = 1.4
	_cue_fire_plume.damping_max = 2.4
	_cue_fire_plume.scale_amount_min = 0.70
	_cue_fire_plume.scale_amount_max = 1.18
	_cue_fire_plume.scale_amount_curve = _make_scale_curve(1.05, 0.16)
	_cue_fire_plume.color_ramp = _fire_ramp_orange
	_cue_fire_plume.mesh = plume_quad
	add_child(_cue_fire_plume)

	var burst_mat := _make_particle_material(false, _flame_tex)
	burst_mat.albedo_color = Color(1.35, 1.35, 1.35, 1.0)
	var burst_quad := QuadMesh.new()
	burst_quad.size = Vector2(0.026, 0.042)
	burst_quad.material = burst_mat

	_cue_fire_burst = CPUParticles3D.new()
	_cue_fire_burst.name = "CueFireBurst"
	_cue_fire_burst.amount = 24 if is_mobile else 34
	_cue_fire_burst.lifetime = 0.52
	_cue_fire_burst.one_shot = true
	_cue_fire_burst.explosiveness = 0.96
	_cue_fire_burst.local_coords = false
	_cue_fire_burst.emitting = false
	_cue_fire_burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_cue_fire_burst.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_cue_fire_burst.emission_ring_axis = Vector3(0.0, 1.0, 0.0)
	_cue_fire_burst.emission_ring_radius = 0.026
	_cue_fire_burst.emission_ring_inner_radius = 0.018
	_cue_fire_burst.emission_ring_height = 0.014
	_cue_fire_burst.direction = Vector3(0.0, 0.72, 0.0)
	_cue_fire_burst.spread = 135.0
	_cue_fire_burst.flatness = 0.30
	_cue_fire_burst.gravity = Vector3(0.0, 0.52, 0.0)
	_cue_fire_burst.initial_velocity_min = 0.28
	_cue_fire_burst.initial_velocity_max = 0.82
	_cue_fire_burst.damping_min = 3.0
	_cue_fire_burst.damping_max = 4.4
	_cue_fire_burst.scale_amount_min = 0.65
	_cue_fire_burst.scale_amount_max = 1.32
	_cue_fire_burst.scale_amount_curve = _make_scale_curve(1.10, 0.14)
	_cue_fire_burst.color_ramp = _fire_ramp_orange
	_cue_fire_burst.mesh = burst_quad
	add_child(_cue_fire_burst)


func _build_street_vfx_layers() -> void:
	_street_vfx_root = Node3D.new()
	_street_vfx_root.name = "StreetVfxContainer"
	add_child(_street_vfx_root)

	# Gradients for pocket sparks & enhanced impact sparks
	_spark_ramp_normal = _make_color_gradient([
		[0.0, Color(0.75, 1.0, 0.86, 0.96)],
		[0.35, Color(0.16, 0.96, 0.56, 0.82)],
		[1.0, Color(0.05, 0.58, 0.32, 0.0)],
	])
	_spark_ramp_skill = _make_color_gradient([
		[0.0, Color(0.78, 0.99, 1.0, 1.0)],
		[0.32, Color(0.10, 0.92, 1.0, 0.92)],
		[0.72, Color(1.0, 0.50, 0.08, 0.70)],
		[1.0, Color(0.90, 0.25, 0.02, 0.0)],
	])
	_spark_ramp_eight_ball = _make_color_gradient([
		[0.0, Color(0.92, 1.0, 0.65, 1.0)],
		[0.28, Color(0.76, 1.0, 0.14, 0.98)],
		[0.64, Color(1.0, 0.74, 0.08, 0.88)],
		[1.0, Color(1.0, 0.36, 0.02, 0.0)],
	])
	_impact_spark_ramp_clean = _make_color_gradient([
		[0.0, Color(1.0, 0.98, 0.92, 0.92)],
		[0.40, Color(0.72, 0.94, 1.0, 0.64)],
		[1.0, Color(0.45, 0.80, 1.0, 0.0)],
	])
	_impact_spark_ramp_hot_orange = _make_color_gradient([
		[0.0, Color(1.0, 0.95, 0.55, 0.98)],
		[0.42, Color(1.0, 0.46, 0.05, 0.85)],
		[1.0, Color(0.88, 0.12, 0.01, 0.0)],
	])
	_impact_spark_ramp_hot_blue = _make_color_gradient([
		[0.0, Color(0.80, 0.99, 1.0, 1.0)],
		[0.42, Color(0.18, 0.68, 1.0, 0.90)],
		[1.0, Color(0.48, 0.18, 1.0, 0.0)],
	])

	var is_mobile := GraphicsSettings.is_mobile_platform()

	# 1. Pale-blue chalk powder micro-mist pool
	var chalk_quad := QuadMesh.new()
	chalk_quad.size = Vector2(0.022, 0.022)
	chalk_quad.material = _make_particle_material(false, _puff_tex)
	var chalk_mist_ramp := _make_color_gradient([
		[0.0, Color(0.72, 0.90, 1.0, 0.52)],
		[0.24, Color(0.62, 0.84, 0.98, 0.40)],
		[0.68, Color(0.56, 0.78, 0.96, 0.14)],
		[1.0, Color(0.54, 0.76, 0.94, 0.0)],
	])
	var chalk_scale_curve := _make_scale_curve(0.38, 2.35)
	for i in range(CHALK_BURST_POOL_SIZE):
		var cp := CPUParticles3D.new()
		cp.name = "ChalkBurstMist_%d" % i
		cp.amount = 16 if is_mobile else 24
		cp.lifetime = 0.68
		cp.one_shot = true
		cp.explosiveness = 0.94
		cp.local_coords = false
		cp.emitting = false
		cp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		cp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		cp.emission_sphere_radius = 0.006
		cp.direction = Vector3(1.0, 0.42, 0.0).normalized()
		cp.spread = 48.0
		cp.gravity = Vector3(0.0, -0.06, 0.0)
		cp.initial_velocity_min = 0.14
		cp.initial_velocity_max = 0.48
		cp.damping_min = 3.2
		cp.damping_max = 4.2
		cp.scale_amount_min = 0.50
		cp.scale_amount_max = 1.15
		cp.scale_amount_curve = chalk_scale_curve
		cp.color_ramp = chalk_mist_ramp
		cp.mesh = chalk_quad
		_street_vfx_root.add_child(cp)
		_chalk_burst_pool.append(cp)

	# 2. Street-tech impact micro-spark pool
	var spark_quad := QuadMesh.new()
	spark_quad.size = Vector2(0.011, 0.011)
	spark_quad.material = _make_particle_material(true, _spark_tex)
	var spark_scale_curve := _make_scale_curve(1.0, 0.12)
	for i in range(IMPACT_SPARK_POOL_SIZE):
		var sp := CPUParticles3D.new()
		sp.name = "ImpactSparkAccent_%d" % i
		sp.amount = 10 if is_mobile else 16
		sp.lifetime = 0.30
		sp.one_shot = true
		sp.explosiveness = 0.98
		sp.local_coords = false
		sp.emitting = false
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		sp.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		sp.emission_sphere_radius = 0.004
		sp.direction = Vector3(0.0, 0.45, 0.0)
		sp.spread = 180.0
		sp.flatness = 0.48
		sp.gravity = Vector3(0.0, -1.2, 0.0)
		sp.initial_velocity_min = 0.40
		sp.initial_velocity_max = 1.15
		sp.damping_min = 3.6
		sp.damping_max = 5.0
		sp.scale_amount_min = 0.60
		sp.scale_amount_max = 1.15
		sp.scale_amount_curve = spark_scale_curve
		sp.color_ramp = _impact_spark_ramp_clean
		sp.mesh = spark_quad
		_street_vfx_root.add_child(sp)
		_impact_spark_pool.append(sp)

	# 3. Hot-streak layered rising ember/spark accent (Tier 2 orange / Tier 3 plasma blue)
	_hot_ember_layer = CPUParticles3D.new()
	_hot_ember_layer.name = "CueHotEmberLayer"
	_hot_ember_layer.amount = 14 if is_mobile else 22
	_hot_ember_layer.lifetime = 0.56
	_hot_ember_layer.local_coords = false
	_hot_ember_layer.emitting = false
	_hot_ember_layer.visible = false
	_hot_ember_layer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_hot_ember_layer.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	_hot_ember_layer.emission_ring_axis = Vector3(0.0, 1.0, 0.0)
	_hot_ember_layer.emission_ring_radius = 0.028
	_hot_ember_layer.emission_ring_inner_radius = 0.016
	_hot_ember_layer.emission_ring_height = 0.010
	_hot_ember_layer.direction = Vector3(0.0, 1.0, 0.0)
	_hot_ember_layer.spread = 42.0
	_hot_ember_layer.gravity = Vector3(0.0, 0.35, 0.0)
	_hot_ember_layer.initial_velocity_min = 0.14
	_hot_ember_layer.initial_velocity_max = 0.38
	_hot_ember_layer.damping_min = 1.2
	_hot_ember_layer.damping_max = 2.0
	_hot_ember_layer.scale_amount_min = 0.45
	_hot_ember_layer.scale_amount_max = 0.92
	_hot_ember_layer.scale_amount_curve = spark_scale_curve
	_hot_ember_layer.color_ramp = _impact_spark_ramp_hot_orange
	_hot_ember_layer.mesh = spark_quad
	_street_vfx_root.add_child(_hot_ember_layer)

	# 4. Pocket neon shockwave ring pool (table-hugging 2-tri QuadMesh rings + CPUParticles3D sparks)
	var ring_quad := QuadMesh.new()
	ring_quad.size = Vector2(1.0, 1.0)
	var pocket_spark_quad := QuadMesh.new()
	pocket_spark_quad.size = Vector2(0.013, 0.013)
	pocket_spark_quad.material = _make_particle_material(true, _spark_tex)

	for i in range(POCKET_RING_POOL_SIZE):
		var mat1 := _make_ring_material()
		var m1 := MeshInstance3D.new()
		m1.name = "PocketNeonRingA_%d" % i
		m1.mesh = ring_quad
		m1.material_override = mat1
		m1.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		m1.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m1.visible = false
		_street_vfx_root.add_child(m1)

		var mat2 := _make_ring_material()
		var m2 := MeshInstance3D.new()
		m2.name = "PocketNeonRingB_%d" % i
		m2.mesh = ring_quad
		m2.material_override = mat2
		m2.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		m2.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		m2.visible = false
		_street_vfx_root.add_child(m2)

		var ps := CPUParticles3D.new()
		ps.name = "PocketNeonSparks_%d" % i
		ps.amount = 14 if is_mobile else 22
		ps.lifetime = 0.44
		ps.one_shot = true
		ps.explosiveness = 0.94
		ps.local_coords = false
		ps.emitting = false
		ps.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		ps.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		ps.emission_ring_axis = Vector3(0.0, 1.0, 0.0)
		ps.emission_ring_radius = 0.036
		ps.emission_ring_inner_radius = 0.022
		ps.emission_ring_height = 0.008
		ps.direction = Vector3(0.0, 0.88, 0.0)
		ps.spread = 78.0
		ps.flatness = 0.20
		ps.gravity = Vector3(0.0, -0.95, 0.0)
		ps.initial_velocity_min = 0.22
		ps.initial_velocity_max = 0.68
		ps.damping_min = 2.6
		ps.damping_max = 3.8
		ps.scale_amount_min = 0.55
		ps.scale_amount_max = 1.10
		ps.scale_amount_curve = spark_scale_curve
		ps.color_ramp = _spark_ramp_normal
		ps.mesh = pocket_spark_quad
		_street_vfx_root.add_child(ps)

		_pocket_rings.append({
			"active": false,
			"elapsed": 0.0,
			"duration": 0.36,
			"primary_mesh": m1,
			"primary_mat": mat1,
			"secondary_mesh": m2,
			"secondary_mat": mat2,
			"sparks": ps,
			"start_scale_1": 0.07,
			"end_scale_1": 0.21,
			"color_1": Color(0.16, 0.95, 0.56, 0.90),
			"use_secondary": false,
			"secondary_delay": 0.0,
			"start_scale_2": 0.07,
			"end_scale_2": 0.21,
			"color_2": Color(1.0, 0.74, 0.10, 0.0),
		})


func _make_ring_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.albedo_texture = _ring_tex
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.no_depth_test = false
	return mat


func _create_neon_ring_texture(size: int) -> ImageTexture:
	## Procedural razor-crisp neon shockwave ring texture (bright thin core + smooth outer bloom).
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		var dy := (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx := (float(x) + 0.5 - half) / half
			var r := sqrt(dx * dx + dy * dy)
			var dist_core := absf(r - 0.76)
			var sharp_core := exp(-(dist_core * dist_core) / 0.0024)
			var soft_halo := exp(-(dist_core * dist_core) / 0.016) * 0.52
			var inner_wash := smoothstep_f(0.42, 0.76, r) * (1.0 - smoothstep_f(0.76, 0.96, r)) * 0.22
			var edge_guard := 1.0 - smoothstep_f(0.92, 1.0, r)
			var alpha := clampf((sharp_core + soft_halo + inner_wash) * edge_guard, 0.0, 1.0)
			var lum := clampf(0.86 + sharp_core * 0.14, 0.0, 1.0)
			img.set_pixel(x, y, Color(lum, lum, lum, alpha))
	return ImageTexture.create_from_image(img)


func _create_spark_streak_texture(size: int) -> ImageTexture:
	## Bright radial pinpoint spark core with crisp falloff for street-tech sparks & embers.
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		var dy := (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx := (float(x) + 0.5 - half) / half
			var r2 := dx * dx + dy * dy
			var core := exp(-r2 * 10.5)
			var glow := exp(-r2 * 3.8) * 0.42
			var edge := 1.0 - smoothstep_f(0.72, 1.0, sqrt(r2))
			var alpha := clampf((core + glow) * edge, 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


func _make_particle_material(additive: bool, tex: Texture2D = null) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	else:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = tex if tex != null else _puff_tex
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return mat


func _make_color_gradient(stops: Array) -> Gradient:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array()
	grad.colors = PackedColorArray()
	for s in stops:
		grad.add_point(float(s[0]), s[1] as Color)
	return grad


func _make_scale_curve(start_v: float, end_v: float) -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, start_v))
	c.add_point(Vector2(1.0, end_v))
	return c


func _create_gaussian_puff_texture(size: int) -> ImageTexture:
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	var half := float(size) * 0.5
	for y in range(size):
		var dy := (float(y) + 0.5 - half) / half
		for x in range(size):
			var dx := (float(x) + 0.5 - half) / half
			var r2 := dx * dx + dy * dy
			var edge_fade := clampf(1.0 - smoothstep_f(0.55, 1.0, sqrt(r2)), 0.0, 1.0)
			var g := exp(-r2 * 4.2) * edge_fade
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, clampf(g, 0.0, 1.0)))
	return ImageTexture.create_from_image(img)


func _create_flame_tongue_texture(size: int) -> ImageTexture:
	## Synthesizes a sculpted upward-tapering fiery flame tongue / teardrop wisp (64x64)
	## with a bright glowing core, darker saturated outer flame rim, and clean alpha border.
	var img := Image.create(size, size, false, Image.FORMAT_RGBA8)
	for y in range(size):
		# v = 0.0 at TOP tip, v = 1.0 at BOTTOM base
		var v := (float(y) + 0.5) / float(size)
		var sway := sin(v * 7.2 + 0.65) * 0.12 * (1.0 - v) + sin(v * 15.5 - 0.4) * 0.04 * (1.0 - v)
		# Rounded teardrop core near v ~ 0.68, tapering cleanly to a sharp tip at v ~ 0.06
		var base_round := sqrt(clampf(1.0 - pow(maxf(0.0, (v - 0.68) / 0.24), 2.0), 0.0, 1.0))
		var tip_taper := pow(clampf((v - 0.05) / 0.66, 0.0, 1.0), 0.90)
		var jagged := 1.0 + 0.15 * sin(v * 18.0 + 0.9) * (1.0 - v * 0.65)
		var half_w := maxf(0.001, 0.46 * base_round * tip_taper * jagged)
		var v_mask := smoothstep_f(0.05, 0.16, v) * (1.0 - smoothstep_f(0.84, 0.94, v))

		for x in range(size):
			var u := ((float(x) + 0.5) / float(size)) * 2.0 - 1.0
			var h_mask := 1.0 - smoothstep_f(0.76, 0.94, absf(u))
			var du := (u - sway) / half_w
			var radial := absf(du)
			# Subtle secondary flame lick offset on the flank for organic silhouette
			var wisp_u := (u + 0.20 * (1.0 - v) - 0.05 * sin(v * 11.0)) / maxf(0.001, half_w * 0.56)
			var wisp_v := smoothstep_f(0.18, 0.34, v) * (1.0 - smoothstep_f(0.66, 0.82, v))
			var wisp_a := (1.0 - smoothstep_f(0.26, 1.0, absf(wisp_u))) * wisp_v * 0.72

			var main_core := 1.0 - smoothstep_f(0.16, 1.0, radial)
			var alpha := clampf(maxf(main_core, wisp_a) * v_mask * h_mask, 0.0, 1.0)
			# Inner-core brightness gradient gives volumetric depth (hot inner heart -> rich saturated edge)
			var inner_core := smoothstep_f(0.68, 0.0, radial) * smoothstep_f(0.16, 0.64, v) * (1.0 - smoothstep_f(0.74, 0.90, v))
			alpha = clampf(pow(alpha, 0.82), 0.0, 1.0)
			var lum := lerpf(0.84, 1.0, inner_core)
			img.set_pixel(x, y, Color(lum, lum, lum, alpha))
	return ImageTexture.create_from_image(img)


func smoothstep_f(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / maxf(edge1 - edge0, 1e-6), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
