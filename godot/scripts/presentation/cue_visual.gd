class_name CueVisual
extends Node3D

## Tapered 3D cue stick with baked hard-rock maple shaft, Irish linen wrap,
## rosewood butt/forearm PBR textures, positioned accurately behind the cue ball.

const TABLE_TEX_DIR := "res://assets/textures/table/"
const TENSION_THRESHOLD := 0.72
const MAX_TREMOR_AMP := 0.00055       # Strictly <= 0.6mm (0.0006m) max high-power micro-tremor.
const STRIKE_IMPACT_TIME := 0.052     # Crisp whip acceleration phase from pullback to cue-ball contact.
const STRIKE_FOLLOW_TIME := 0.098     # Post-impact follow-through and elastic wrist-check damp.

var _ball_radius: float = 0.028575
var _stick_pivot: Node3D = null
var _cue_id: String = "maple_classic"
var _tip_id: String = "tip_medium"
var _cue_profile: Dictionary = {}
var _tip_profile: Dictionary = {}
var _strike_offset: float = 0.0
var _striking: bool = false
var _strike_timer: float = 0.0
var _strike_start_pull: float = 0.0
var _strike_duration: float = STRIKE_IMPACT_TIME + STRIKE_FOLLOW_TIME
var _smooth_elev: float = 3.0
var _elev_initialized: bool = false
var _body_mats: Array[StandardMaterial3D] = []
var _body_base_colors: Array[Color] = []
var _tip_mats: Array[StandardMaterial3D] = []
var _tip_base_colors: Array[Color] = []
var _cue_body_alpha: float = 1.0
var _alpha_transparent_on: bool = false
var _charge_tension: float = 0.0
var _explicit_tension: float = 0.0
var _explicit_tension_active: bool = false
var _tremor_phase: float = 0.0
var _last_tremor_offset: Vector3 = Vector3.ZERO


func get_cue_id() -> String:
	return _cue_id


func get_tip_id() -> String:
	return _tip_id


func get_current_cue_alpha() -> float:
	return _cue_body_alpha


func set_charge_tension(ratio: float) -> void:
	if not is_finite(ratio):
		_explicit_tension = 0.0
		_charge_tension = 0.0
		_explicit_tension_active = false
		return
	if ratio < 0.0:
		_explicit_tension_active = false
		return
	_explicit_tension = clampf(ratio, 0.0, 1.0)
	_explicit_tension_active = true
	_charge_tension = _explicit_tension


func clear_charge_tension_override() -> void:
	_explicit_tension_active = false
	_explicit_tension = 0.0


func get_charge_tension() -> float:
	return _charge_tension


func get_last_tremor_offset() -> Vector3:
	return _last_tremor_offset


func get_strike_offset() -> float:
	return _strike_offset


func setup(ball_radius: float) -> void:
	_ball_radius = ball_radius
	for child in get_children():
		remove_child(child)
		child.queue_free()

	_stick_pivot = Node3D.new()
	_stick_pivot.name = "CueStickPivot"
	add_child(_stick_pivot)
	_rebuild_stick()


func apply_equipment(cue_profile: Dictionary, tip_profile: Dictionary) -> void:
	if not cue_profile.is_empty():
		var cid := str(cue_profile.get("id", _cue_id)).strip_edges()
		if not cid.is_empty():
			_cue_id = cid
		_cue_profile = cue_profile.duplicate(true)
	if not tip_profile.is_empty():
		var tid := str(tip_profile.get("id", _tip_id)).strip_edges()
		if not tid.is_empty():
			_tip_id = tid
		_tip_profile = tip_profile.duplicate(true)

	if _stick_pivot == null or not is_instance_valid(_stick_pivot):
		_stick_pivot = Node3D.new()
		_stick_pivot.name = "CueStickPivot"
		add_child(_stick_pivot)
	_rebuild_stick()


func _rebuild_stick() -> void:
	if _stick_pivot == null:
		return
	for child in _stick_pivot.get_children():
		_stick_pivot.remove_child(child)
		child.queue_free()
	_body_mats.clear()
	_body_base_colors.clear()
	_tip_mats.clear()
	_tip_base_colors.clear()
	_cue_body_alpha = 1.0
	_alpha_transparent_on = false

	var cue_vis: Dictionary = _cue_profile.get("visual", {}) if _cue_profile.get("visual", {}) is Dictionary else {}
	var tip_vis: Dictionary = _tip_profile.get("visual", {}) if _tip_profile.get("visual", {}) is Dictionary else {}

	var r_tip := clampf(float(cue_vis.get("tip_radius", 0.0063)), 0.0040, 0.0100)
	var r_butt := clampf(float(cue_vis.get("butt_radius", 0.0162)), r_tip + 0.0040, 0.0220)

	var tip_color: Color = tip_vis.get("color", Color(0.22, 0.44, 0.66))
	var tip_rough := 0.86
	match _tip_id:
		"tip_soft":
			tip_rough = 0.90
		"tip_hard":
			tip_rough = 0.58
		_:
			tip_rough = 0.86

	# Local +Z points back away from the cue ball toward the shooter;
	# tip face sits exactly at local Z = 0.
	var leather_mat := _mat(tip_color, tip_rough, 0.0)

	var ferrule_color: Color = cue_vis.get("ferrule_color", Color(0.95, 0.94, 0.90))
	var default_ferrule_metal := 0.85 if (_cue_id == "ash_snooker" or _cue_id == "heavy_power") else 0.0
	var ferrule_metal := clampf(float(cue_vis.get("ferrule_metallic", default_ferrule_metal)), 0.0, 1.0)
	var ferrule_mat := _mat(ferrule_color, 0.22, ferrule_metal)
	ferrule_mat.clearcoat_enabled = true
	ferrule_mat.clearcoat = 0.35

	var shaft_tex_path := str(cue_vis.get("shaft_tex", TABLE_TEX_DIR + "maple_albedo.png"))
	var is_carbon := (_cue_id == "carbon_ld") or shaft_tex_path.contains("carbon")
	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = cue_vis.get("shaft_tint", Color(1.0, 1.0, 1.0))
	if not shaft_tex_path.is_empty() and ResourceLoader.exists(shaft_tex_path):
		shaft_mat.albedo_texture = load(shaft_tex_path)
	else:
		shaft_mat.albedo_texture = load(TABLE_TEX_DIR + "maple_albedo.png")
	shaft_mat.normal_enabled = true
	shaft_mat.normal_texture = load(TABLE_TEX_DIR + "maple_normal.png")
	shaft_mat.normal_scale = 0.08 if is_carbon else 0.30
	shaft_mat.roughness = clampf(float(cue_vis.get("shaft_roughness", 0.26)), 0.12, 0.65)
	shaft_mat.metallic = 0.08 if is_carbon else 0.0
	shaft_mat.clearcoat_enabled = true
	shaft_mat.clearcoat = 0.36 if is_carbon else 0.45
	shaft_mat.clearcoat_roughness = 0.16 if is_carbon else 0.14
	shaft_mat.uv1_scale = Vector3(1.0, 2.2, 1.0)

	var joint_color: Color = cue_vis.get("joint_color", Color(0.84, 0.72, 0.40))
	var joint_mat := _mat(joint_color, 0.20, 0.88)

	var butt_tex_path := str(cue_vis.get("butt_tex", ""))
	var has_custom_butt := not butt_tex_path.is_empty() and ResourceLoader.exists(butt_tex_path)
	var butt_mat := StandardMaterial3D.new()
	if has_custom_butt:
		butt_mat.albedo_color = cue_vis.get("butt_tint", Color(1.0, 1.0, 1.0))
		butt_mat.albedo_texture = load(butt_tex_path)
		butt_mat.normal_enabled = true
		butt_mat.normal_texture = load(TABLE_TEX_DIR + "maple_normal.png")
		butt_mat.normal_scale = 0.10 if is_carbon else 0.22
		butt_mat.roughness = 0.28 if is_carbon else 0.24
		butt_mat.metallic = 0.08 if is_carbon else 0.0
		butt_mat.clearcoat_enabled = true
		butt_mat.clearcoat = 0.62
		butt_mat.clearcoat_roughness = 0.12
		butt_mat.uv1_scale = Vector3(1.0, 1.0, 1.0)
	else:
		butt_mat.albedo_color = Color(0.88, 0.82, 0.78)
		butt_mat.albedo_texture = load(TABLE_TEX_DIR + "rosewood_albedo.png")
		butt_mat.normal_enabled = true
		butt_mat.normal_texture = load(TABLE_TEX_DIR + "rosewood_normal.png")
		butt_mat.normal_scale = 0.40
		butt_mat.roughness = 1.0
		butt_mat.roughness_texture = load(TABLE_TEX_DIR + "rosewood_roughness.png")
		butt_mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
		butt_mat.metallic = 0.0
		butt_mat.clearcoat_enabled = true
		butt_mat.clearcoat = 0.62
		butt_mat.clearcoat_roughness = 0.12
		butt_mat.uv1_scale = Vector3(1.0, 1.4, 1.0)

	var wrap_mat := StandardMaterial3D.new()
	wrap_mat.albedo_color = cue_vis.get("wrap_color", Color(0.11, 0.11, 0.13))
	wrap_mat.normal_enabled = true
	wrap_mat.normal_texture = load(TABLE_TEX_DIR + "linen_wrap_normal.png")
	wrap_mat.normal_scale = 0.70
	wrap_mat.roughness = 0.82
	wrap_mat.metallic = 0.0
	wrap_mat.uv1_scale = Vector3(1.0, 2.4, 1.0)

	var bumper_mat := _mat(Color(0.06, 0.06, 0.07), 0.78, 0.0)

	# Smooth linear taper from exact cue tip_radius to butt_radius (aligned with C++ clearance).
	var r0 := r_tip
	var r1 := lerpf(r_tip, r_butt, 0.010)
	var r2 := lerpf(r_tip, r_butt, 0.030)
	var r3 := lerpf(r_tip, r_butt, 0.434)
	var r4 := lerpf(r_tip, r_butt, 0.455)
	var r5 := lerpf(r_tip, r_butt, 0.697)
	var r6 := lerpf(r_tip, r_butt, 0.859)
	var r7 := r_butt

	var z := 0.0
	z = _add_segment("Tip", r0, r1, 0.008, z, leather_mat)
	z = _add_segment("Ferrule", r1, r2, 0.022, z, ferrule_mat)
	z = _add_segment("Shaft", r2, r3, 0.700, z, shaft_mat)
	z = _add_segment("Joint", r3, r4, 0.016, z, joint_mat)
	z = _add_segment("Forearm", r4, r5, 0.280, z, butt_mat)
	z = _add_segment("Wrap", r5, r6, 0.280, z, wrap_mat)
	z = _add_segment("ButtCap", r6, r7, 0.160, z, butt_mat)
	_add_segment("Bumper", r7 * 0.963, r7 * 0.914, 0.016, z, bumper_mat)

	# Cache material groups for high-elevation ghost transparency (flat shots stay 100% opaque).
	for m in [shaft_mat, joint_mat, butt_mat, wrap_mat, bumper_mat]:
		_body_mats.append(m)
		_body_base_colors.append(m.albedo_color)
	for m in [leather_mat, ferrule_mat]:
		_tip_mats.append(m)
		_tip_base_colors.append(m.albedo_color)


func trigger_strike(pullback: float) -> void:
	_striking = true
	_strike_timer = 0.0
	var safe_pull := pullback if is_finite(pullback) else 0.08
	_strike_start_pull = clampf(safe_pull, 0.015, 0.38)
	_last_tremor_offset = Vector3.ZERO


func is_striking() -> bool:
	return _striking


func _get_stick_world_xform() -> Transform3D:
	if _stick_pivot.is_inside_tree():
		return _stick_pivot.global_transform
	return transform * _stick_pivot.transform


func get_tip_world_pos() -> Vector3:
	if _stick_pivot == null:
		return global_position if is_inside_tree() else position
	return _get_stick_world_xform().origin


func get_shaft_back_dir() -> Vector3:
	if _stick_pivot == null:
		return Vector3.BACK
	return _get_stick_world_xform().basis.z.normalized()


func get_world_point_along_shaft(dist_from_tip: float) -> Vector3:
	if _stick_pivot == null:
		return global_position if is_inside_tree() else position
	var xf := _get_stick_world_xform()
	return xf.origin + xf.basis.z.normalized() * dist_from_tip


func update_transform(
	visible_now: bool,
	cue_pos: Vector3,
	aim_yaw: float,
	elevation_deg: float,
	tip_x: float,
	tip_y: float,
	power_ratio: float,
	delta: float
) -> void:
	if _stick_pivot == null:
		return

	var safe_delta := clampf(delta if is_finite(delta) else 0.016, 0.0, 0.1)
	var safe_ratio := clampf(power_ratio if is_finite(power_ratio) else 0.0, 0.0, 1.0)
	var safe_yaw := aim_yaw if is_finite(aim_yaw) else 0.0
	var safe_elev_in := clampf(elevation_deg if is_finite(elevation_deg) else 3.0, 0.0, 72.0)
	var safe_tx := clampf(tip_x if is_finite(tip_x) else 0.0, -0.95, 0.95)
	var safe_ty := clampf(tip_y if is_finite(tip_y) else 0.0, -0.95, 0.95)
	if not (is_finite(cue_pos.x) and is_finite(cue_pos.y) and is_finite(cue_pos.z)):
		cue_pos = Vector3(0.0, _ball_radius, 0.0)

	var eff_tension := _explicit_tension if _explicit_tension_active else safe_ratio
	_charge_tension = clampf(eff_tension, 0.0, 1.0)

	var strike_shock_amp := 0.0
	if _striking:
		_strike_timer += safe_delta
		var total_dur := maxf(_strike_duration, 0.06)
		var impact_t := minf(STRIKE_IMPACT_TIME, total_dur * 0.45)
		var shot_energy := clampf((_strike_start_pull - 0.025) / 0.28, 0.0, 1.0)
		if _strike_timer <= impact_t:
			# Phase 1: crisp whip acceleration into cue-ball contact (offset -> 0).
			var t_acc := clampf(_strike_timer / maxf(impact_t, 0.001), 0.0, 1.0)
			var ease_acc := t_acc * t_acc * (0.45 + 0.55 * t_acc)
			_strike_offset = lerpf(_strike_start_pull, 0.0, ease_acc)
		else:
			# Phase 2: post-impact follow-through and damped wrist-check arrest.
			var follow_dur := maxf(total_dur - impact_t, 0.02)
			var t_ft := clampf((_strike_timer - impact_t) / follow_dur, 0.0, 1.0)
			var max_follow := lerpf(-0.048, -0.105, shot_energy)
			var damped_curve := 1.0 - exp(-4.8 * t_ft) * cos(3.8 * t_ft)
			_strike_offset = max_follow * damped_curve
			# Subtle high-frequency cue impact vibration strictly damped below 0.5mm.
			strike_shock_amp = exp(-18.0 * t_ft) * sin(t_ft * 62.0) * 0.00045 * shot_energy
		if _strike_timer >= total_dur:
			_striking = false
			visible_now = false
		else:
			visible_now = true
	else:
		var extra_coil := 0.0
		if safe_ratio > TENSION_THRESHOLD:
			var coil_u := clampf((safe_ratio - TENSION_THRESHOLD) / (1.0 - TENSION_THRESHOLD), 0.0, 1.0)
			extra_coil = 0.016 * coil_u * coil_u * (3.0 - 2.0 * coil_u)
		var target_pull := 0.025 + safe_ratio * 0.28 + extra_coil
		_strike_offset = lerpf(_strike_offset, target_pull, clampf(safe_delta * 18.0, 0.0, 1.0))

	var was_visible := visible
	visible = visible_now
	if not visible_now:
		_last_tremor_offset = Vector3.ZERO
		return

	if not _elev_initialized or (not was_visible and not _striking):
		_smooth_elev = safe_elev_in
		_elev_initialized = true
	elif not _striking:
		_smooth_elev = lerpf(_smooth_elev, safe_elev_in, clampf(safe_delta * 18.0, 0.0, 1.0))

	var elev := deg_to_rad(clampf(_smooth_elev, 0.0, 72.0))
	var u_horiz := Vector3(cos(safe_yaw), 0.0, sin(safe_yaw))
	var r_vec := Vector3(-sin(safe_yaw), 0.0, cos(safe_yaw))
	var u_c := (u_horiz * cos(elev) - Vector3.UP * sin(elev)).normalized()
	var y_c := (u_horiz * sin(elev) + Vector3.UP * cos(elev)).normalized()

	var am := safe_tx * _ball_radius
	var bm := safe_ty * _ball_radius
	var cm := sqrt(maxf(0.0, _ball_radius * _ball_radius - am * am - bm * bm))

	# Fine high-power pullback micro-tremor (ratio > 0.72, strictly <= 0.6mm amplitude).
	var tremor_world := Vector3.ZERO
	if not _striking and _charge_tension > TENSION_THRESHOLD:
		_tremor_phase = fposmod(_tremor_phase + safe_delta, 1000.0)
		var raw_t := clampf((_charge_tension - TENSION_THRESHOLD) / (1.0 - TENSION_THRESHOLD), 0.0, 1.0)
		var tension_gain := raw_t * raw_t * (3.0 - 2.0 * raw_t)
		var lat := sin(_tremor_phase * 179.0) * 0.62 + sin(_tremor_phase * 263.0 + 1.17) * 0.38
		var vert := (cos(_tremor_phase * 211.0 + 0.53) * 0.60 + sin(_tremor_phase * 307.0 + 2.41) * 0.40) * 0.72
		var axial := sin(_tremor_phase * 149.0 + 0.88) * 0.32
		var amp := MAX_TREMOR_AMP * tension_gain
		tremor_world = (r_vec * lat + y_c * vert - u_c * axial) * amp
		var t_len := tremor_world.length()
		if t_len > MAX_TREMOR_AMP:
			tremor_world *= (MAX_TREMOR_AMP / t_len)
	elif _striking and absf(strike_shock_amp) > 1e-6:
		tremor_world = (r_vec * 0.55 + y_c * 0.83) * strike_shock_amp
	_last_tremor_offset = tremor_world

	# Contact point on back hemisphere of cue ball, pulled back along -u_c.
	var tip_pos := cue_pos - u_c * (cm + _strike_offset) + r_vec * am + y_c * bm + tremor_world
	var back_dir := -u_c
	_stick_pivot.position = tip_pos
	_stick_pivot.basis = Basis(r_vec, y_c, back_dir).orthonormalized()

	_update_cue_ghost_alpha()


func _update_cue_ghost_alpha() -> void:
	var elev_t := 0.0
	if not _striking and _smooth_elev > 10.5:
		elev_t = clampf((_smooth_elev - 10.5) / 14.5, 0.0, 1.0)
	var target_body_alpha := lerpf(1.0, 0.22, elev_t)
	var target_tip_alpha := lerpf(1.0, 0.58, elev_t)
	var want_transparent := target_body_alpha < 0.995

	if not want_transparent:
		if _alpha_transparent_on or not is_equal_approx(_cue_body_alpha, 1.0):
			for i in range(_body_mats.size()):
				var m := _body_mats[i]
				if m == null:
					continue
				m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
				m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
				var bc := _body_base_colors[i]
				m.albedo_color = Color(bc.r, bc.g, bc.b, bc.a)
			for i in range(_tip_mats.size()):
				var m := _tip_mats[i]
				if m == null:
					continue
				m.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
				m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_OPAQUE_ONLY
				var tc := _tip_base_colors[i]
				m.albedo_color = Color(tc.r, tc.g, tc.b, tc.a)
			_alpha_transparent_on = false
			_cue_body_alpha = 1.0
		return

	var mode_changed := not _alpha_transparent_on
	if mode_changed or absf(target_body_alpha - _cue_body_alpha) > 0.001:
		for i in range(_body_mats.size()):
			var m := _body_mats[i]
			if m == null:
				continue
			if mode_changed:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			var bc := _body_base_colors[i]
			m.albedo_color = Color(bc.r, bc.g, bc.b, bc.a * target_body_alpha)
		for i in range(_tip_mats.size()):
			var m := _tip_mats[i]
			if m == null:
				continue
			if mode_changed:
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			var tc := _tip_base_colors[i]
			m.albedo_color = Color(tc.r, tc.g, tc.b, tc.a * target_tip_alpha)
		_alpha_transparent_on = true
		_cue_body_alpha = target_body_alpha


func _add_segment(seg_name: String, r_front: float, r_back: float, length: float, z_start: float, mat: Material) -> float:
	var cyl := CylinderMesh.new()
	cyl.top_radius = r_front
	cyl.bottom_radius = r_back
	cyl.height = length
	cyl.radial_segments = 24
	var mi := MeshInstance3D.new()
	mi.name = seg_name
	mi.mesh = cyl
	# Cylinder axis is Y; rotate -90° around X so top (front) faces -Z and bottom (back) faces +Z.
	mi.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	mi.position = Vector3(0.0, 0.0, z_start + length * 0.5)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	_stick_pivot.add_child(mi)
	return z_start + length


func _mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m
