class_name CueVisual
extends Node3D

## Tapered 3D cue stick with baked hard-rock maple shaft, Irish linen wrap,
## rosewood butt/forearm PBR textures, positioned accurately behind the cue ball.

const TABLE_TEX_DIR := "res://assets/textures/table/"

var _ball_radius: float = 0.028575
var _stick_pivot: Node3D = null
var _strike_offset: float = 0.0
var _striking: bool = false
var _strike_timer: float = 0.0
var _strike_start_pull: float = 0.0
var _strike_duration: float = 0.085
var _smooth_elev: float = 3.0
var _elev_initialized: bool = false


func setup(ball_radius: float) -> void:
	_ball_radius = ball_radius
	for child in get_children():
		child.queue_free()

	_stick_pivot = Node3D.new()
	_stick_pivot.name = "CueStickPivot"
	add_child(_stick_pivot)

	# Local +Z points back away from the cue ball toward the shooter;
	# tip face sits exactly at local Z = 0.
	var leather_mat := _mat(Color(0.22, 0.44, 0.66), 0.86, 0.0) # Chalked blue tip
	var ferrule_mat := _mat(Color(0.95, 0.94, 0.90), 0.22, 0.0)
	ferrule_mat.clearcoat_enabled = true
	ferrule_mat.clearcoat = 0.35

	var maple_mat := StandardMaterial3D.new()
	maple_mat.albedo_color = Color(1.0, 1.0, 1.0)
	maple_mat.albedo_texture = load(TABLE_TEX_DIR + "maple_albedo.png")
	maple_mat.normal_enabled = true
	maple_mat.normal_texture = load(TABLE_TEX_DIR + "maple_normal.png")
	maple_mat.normal_scale = 0.35
	maple_mat.roughness = 0.26
	maple_mat.metallic = 0.0
	maple_mat.clearcoat_enabled = true
	maple_mat.clearcoat = 0.45
	maple_mat.clearcoat_roughness = 0.14
	maple_mat.uv1_scale = Vector3(1.0, 2.2, 1.0)

	var joint_mat := _mat(Color(0.84, 0.72, 0.40), 0.20, 0.88)

	var butt_mat := StandardMaterial3D.new()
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
	wrap_mat.albedo_color = Color(0.11, 0.11, 0.13)
	wrap_mat.normal_enabled = true
	wrap_mat.normal_texture = load(TABLE_TEX_DIR + "linen_wrap_normal.png")
	wrap_mat.normal_scale = 0.70
	wrap_mat.roughness = 0.82
	wrap_mat.metallic = 0.0
	wrap_mat.uv1_scale = Vector3(1.0, 2.4, 1.0)

	var bumper_mat := _mat(Color(0.06, 0.06, 0.07), 0.78, 0.0)

	var z := 0.0
	z = _add_segment("Tip", 0.0063, 0.0064, 0.008, z, leather_mat)
	z = _add_segment("Ferrule", 0.0064, 0.0066, 0.022, z, ferrule_mat)
	z = _add_segment("Shaft", 0.0066, 0.0106, 0.700, z, maple_mat)
	z = _add_segment("Joint", 0.0106, 0.0108, 0.016, z, joint_mat)
	z = _add_segment("Forearm", 0.0108, 0.0132, 0.280, z, butt_mat)
	z = _add_segment("Wrap", 0.0132, 0.0148, 0.280, z, wrap_mat)
	z = _add_segment("ButtCap", 0.0148, 0.0162, 0.160, z, butt_mat)
	_add_segment("Bumper", 0.0156, 0.0148, 0.016, z, bumper_mat)


func trigger_strike(pullback: float) -> void:
	_striking = true
	_strike_timer = 0.0
	_strike_start_pull = pullback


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

	if _striking:
		_strike_timer += delta
		var t := clampf(_strike_timer / _strike_duration, 0.0, 1.0)
		# Crisp acceleration forward into the cue ball + gentle follow-through.
		_strike_offset = lerpf(_strike_start_pull, -0.055, t * t)
		if t >= 1.0:
			_striking = false
			visible_now = false
		else:
			visible_now = true
	else:
		var target_pull := 0.025 + clampf(power_ratio, 0.0, 1.0) * 0.28
		_strike_offset = lerpf(_strike_offset, target_pull, clampf(delta * 18.0, 0.0, 1.0))

	var was_visible := visible
	visible = visible_now
	if not visible_now:
		return

	if not _elev_initialized or (not was_visible and not _striking):
		_smooth_elev = elevation_deg
		_elev_initialized = true
	elif not _striking:
		_smooth_elev = lerpf(_smooth_elev, elevation_deg, clampf(delta * 18.0, 0.0, 1.0))

	var elev := deg_to_rad(clampf(_smooth_elev, 0.0, 72.0))
	var u_horiz := Vector3(cos(aim_yaw), 0.0, sin(aim_yaw))
	var r_vec := Vector3(-sin(aim_yaw), 0.0, cos(aim_yaw))
	var u_c := (u_horiz * cos(elev) - Vector3.UP * sin(elev)).normalized()
	var y_c := (u_horiz * sin(elev) + Vector3.UP * cos(elev)).normalized()

	var am := tip_x * _ball_radius
	var bm := tip_y * _ball_radius
	var cm := sqrt(maxf(0.0, _ball_radius * _ball_radius - am * am - bm * bm))

	# Contact point on back hemisphere of cue ball, pulled back along -u_c.
	var tip_pos := cue_pos - u_c * (cm + _strike_offset) + r_vec * am + y_c * bm
	var back_dir := -u_c
	_stick_pivot.position = tip_pos
	_stick_pivot.basis = Basis(r_vec, y_c, back_dir).orthonormalized()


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
