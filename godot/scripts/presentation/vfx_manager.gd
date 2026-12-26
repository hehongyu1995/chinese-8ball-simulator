class_name VfxManager
extends Node3D

## Physical billiard particle VFX manager (100% headless-safe):
## - Soft radial Gaussian chalk puff on cue strike (scaled by speed & English)
## - Micro-dust burst on firm/hard ball-ball impacts (impulse >= 0.48)
## - Gentle drifting ambient dust motes inside the overhead billiard light volume

const CHALK_POOL_SIZE := 4
const IMPACT_POOL_SIZE := 6
const IMPACT_MIN_IMPULSE := 0.48

var _vfx_enabled: bool = true
var _puff_tex: ImageTexture = null
var _ambient_motes: GPUParticles3D = null
var _chalk_pool: Array[GPUParticles3D] = []
var _impact_pool: Array[GPUParticles3D] = []
var _next_chalk: int = 0
var _next_impact: int = 0

var total_chalk_emissions: int = 0
var total_impact_emissions: int = 0


func _ready() -> void:
	_puff_tex = _create_gaussian_puff_texture(64)
	_build_ambient_motes()
	_build_chalk_pool()
	_build_impact_pool()
	set_vfx_enabled(_vfx_enabled)


func is_vfx_enabled() -> bool:
	return _vfx_enabled


func set_vfx_enabled(enabled: bool) -> void:
	_vfx_enabled = enabled
	if _ambient_motes != null:
		_ambient_motes.emitting = enabled
		_ambient_motes.visible = enabled
	if not enabled:
		for p in _chalk_pool:
			p.emitting = false
		for p in _impact_pool:
			p.emitting = false


func emit_chalk_puff(pos: Vector3, aim_dir: Vector3, speed: float, spin_mag: float) -> void:
	if not _vfx_enabled or _chalk_pool.is_empty():
		return

	var p := _chalk_pool[_next_chalk]
	_next_chalk = (_next_chalk + 1) % _chalk_pool.size()

	var spd_norm := clampf(speed / 10.0, 0.0, 1.0)
	var spin_norm := clampf(spin_mag / 0.80, 0.0, 1.0)
	var desired_count := clampf(10.0 + spd_norm * 10.0 + spin_norm * 6.0, 10.0, 26.0)
	p.amount_ratio = clampf(desired_count / 26.0, 0.38, 1.0)

	var dir := aim_dir
	if dir.length_squared() < 1e-6:
		dir = Vector3(1.0, 0.0, 0.0)
	else:
		dir = dir.normalized()
	var emit_dir := (dir * 0.85 + Vector3(0.0, 0.38, 0.0)).normalized()

	var pm := p.process_material as ParticleProcessMaterial
	if pm != null:
		pm.direction = emit_dir
		pm.initial_velocity_min = lerpf(0.12, 0.28, spd_norm)
		pm.initial_velocity_max = lerpf(0.28, 0.82, spd_norm) + spin_norm * 0.14

	p.global_position = pos
	p.restart()
	p.emitting = true
	total_chalk_emissions += 1


func emit_impact_burst(pos: Vector3, impulse: float) -> void:
	if not _vfx_enabled or impulse < IMPACT_MIN_IMPULSE or _impact_pool.is_empty():
		return

	var p := _impact_pool[_next_impact]
	_next_impact = (_next_impact + 1) % _impact_pool.size()

	var t := clampf((impulse - IMPACT_MIN_IMPULSE) / 1.10, 0.0, 1.0)
	var desired_count := lerpf(6.0, 14.0, t)
	p.amount_ratio = clampf(desired_count / 14.0, 0.42, 1.0)

	var pm := p.process_material as ParticleProcessMaterial
	if pm != null:
		pm.initial_velocity_min = lerpf(0.22, 0.45, t)
		pm.initial_velocity_max = lerpf(0.55, 1.25, t)

	p.global_position = pos
	p.restart()
	p.emitting = true
	total_impact_emissions += 1


func _build_ambient_motes() -> void:
	_ambient_motes = GPUParticles3D.new()
	_ambient_motes.name = "AmbientLightMotes"
	_ambient_motes.position = Vector3(0.0, 0.88, 0.0)
	_ambient_motes.amount = 36
	_ambient_motes.lifetime = 7.5
	_ambient_motes.preprocess = 2.0
	_ambient_motes.visibility_aabb = AABB(Vector3(-1.8, -0.9, -1.0), Vector3(3.6, 1.8, 2.0))
	_ambient_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(1.15, 0.52, 0.52)
	pm.direction = Vector3(0.25, 0.08, 0.12)
	pm.spread = 180.0
	pm.gravity = Vector3(0.0, -0.0025, 0.0)
	pm.initial_velocity_min = 0.004
	pm.initial_velocity_max = 0.015
	pm.damping_min = 0.05
	pm.damping_max = 0.12
	pm.scale_min = 0.70
	pm.scale_max = 1.35
	pm.color_ramp = _make_color_ramp([
		[0.0, Color(1.0, 0.95, 0.84, 0.0)],
		[0.18, Color(1.0, 0.95, 0.84, 0.16)],
		[0.80, Color(1.0, 0.94, 0.82, 0.14)],
		[1.0, Color(1.0, 0.94, 0.82, 0.0)],
	])
	_ambient_motes.process_material = pm

	var quad := QuadMesh.new()
	quad.size = Vector2(0.008, 0.008)
	quad.material = _make_particle_material(true)
	_ambient_motes.draw_pass_1 = quad
	add_child(_ambient_motes)


func _build_chalk_pool() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.024, 0.024)
	quad.material = _make_particle_material(false)

	var ramp := _make_color_ramp([
		[0.0, Color(0.62, 0.82, 0.98, 0.55)],
		[0.25, Color(0.58, 0.78, 0.96, 0.44)],
		[0.70, Color(0.56, 0.76, 0.94, 0.14)],
		[1.0, Color(0.56, 0.76, 0.94, 0.0)],
	])
	var scale_curve := _make_scale_curve(0.45, 2.20)

	for i in range(CHALK_POOL_SIZE):
		var p := GPUParticles3D.new()
		p.name = "ChalkPuff_%d" % i
		p.amount = 26
		p.lifetime = 0.72
		p.one_shot = true
		p.explosiveness = 0.92
		p.emitting = false
		p.visibility_aabb = AABB(Vector3(-0.6, -0.3, -0.6), Vector3(1.2, 0.8, 1.2))
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.007
		pm.direction = Vector3(1.0, 0.35, 0.0).normalized()
		pm.spread = 52.0
		pm.gravity = Vector3(0.0, -0.08, 0.0)
		pm.initial_velocity_min = 0.14
		pm.initial_velocity_max = 0.45
		pm.damping_min = 2.9
		pm.damping_max = 3.5
		pm.scale_min = 0.65
		pm.scale_max = 1.35
		pm.scale_curve = scale_curve
		pm.color_ramp = ramp
		p.process_material = pm
		p.draw_pass_1 = quad
		add_child(p)
		_chalk_pool.append(p)


func _build_impact_pool() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(0.013, 0.013)
	quad.material = _make_particle_material(true)

	var ramp := _make_color_ramp([
		[0.0, Color(0.92, 0.95, 0.98, 0.52)],
		[0.35, Color(0.84, 0.90, 0.96, 0.28)],
		[1.0, Color(0.78, 0.86, 0.94, 0.0)],
	])
	var scale_curve := _make_scale_curve(0.85, 0.25)

	for i in range(IMPACT_POOL_SIZE):
		var p := GPUParticles3D.new()
		p.name = "ImpactBurst_%d" % i
		p.amount = 14
		p.lifetime = 0.38
		p.one_shot = true
		p.explosiveness = 0.96
		p.emitting = false
		p.visibility_aabb = AABB(Vector3(-0.5, -0.2, -0.5), Vector3(1.0, 0.6, 1.0))
		p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var pm := ParticleProcessMaterial.new()
		pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		pm.emission_sphere_radius = 0.004
		pm.direction = Vector3(0.0, 0.35, 0.0)
		pm.spread = 180.0
		pm.flatness = 0.55
		pm.gravity = Vector3(0.0, -0.35, 0.0)
		pm.initial_velocity_min = 0.25
		pm.initial_velocity_max = 0.75
		pm.damping_min = 4.2
		pm.damping_max = 5.6
		pm.scale_min = 0.60
		pm.scale_max = 1.25
		pm.scale_curve = scale_curve
		pm.color_ramp = ramp
		p.process_material = pm
		p.draw_pass_1 = quad
		add_child(p)
		_impact_pool.append(p)


func _make_particle_material(additive: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if additive:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = _puff_tex
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	return mat


func _make_color_ramp(stops: Array) -> GradientTexture1D:
	var grad := Gradient.new()
	grad.offsets = PackedFloat32Array()
	grad.colors = PackedColorArray()
	for s in stops:
		grad.add_point(float(s[0]), s[1] as Color)
	var tex := GradientTexture1D.new()
	tex.gradient = grad
	return tex


func _make_scale_curve(start_v: float, end_v: float) -> CurveTexture:
	var c := Curve.new()
	c.add_point(Vector2(0.0, start_v))
	c.add_point(Vector2(1.0, end_v))
	var ct := CurveTexture.new()
	ct.curve = c
	return ct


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


func smoothstep_f(edge0: float, edge1: float, x: float) -> float:
	var t := clampf((x - edge0) / maxf(edge1 - edge0, 1e-6), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
