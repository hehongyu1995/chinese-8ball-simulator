class_name BallManager
extends Node3D

## Manages 16 high-resolution 3D billiard balls using pre-baked 1024x512 Aramith Pro-Cup
## albedo maps, seamless micro-wear normal & roughness maps, and real-time contact AO export.

const BALL_TEX_DIR := "res://assets/textures/balls/"
const DROP_DURATION := 0.28
const DROP_GRAVITY := 9.81
const DROP_MIN_Y := -0.145

var _ball_radius: float = 0.028575
var _pockets: Array = []              # Array of {center: Vector2, drop_radius: float}
var _nodes: Dictionary = {}           # id (int) -> MeshInstance3D
var _materials: Dictionary = {}       # id (int) -> ShaderMaterial
var _ball_states: Dictionary = {}     # id (int) -> Dictionary
var _last_active: Dictionary = {}     # id (int) -> {pos, vel, omega, quat}
var _drop_anims: Dictionary = {}      # id (int) -> Dictionary
var _completed_drops: Dictionary = {} # id (int) -> bool
var _shared_sphere: SphereMesh = null
var _wear_strength: float = 1.0
var _cue_hot_level: float = 0.0
var _target_cue_hot_level: float = 0.0
var _ao_buffer: PackedVector4Array = PackedVector4Array()
var _ao_active_count: int = 0
var _spin_arrow_root: Node3D = null
var _spin_shaft: MeshInstance3D = null
var _spin_head: MeshInstance3D = null


func setup(ball_radius: float, pockets: Array = []) -> void:
	_ball_radius = ball_radius
	_pockets.clear()
	for p_var in pockets:
		if p_var is Dictionary:
			var p := p_var as Dictionary
			var c_arr: Array = p.get("center", [0.0, 0.0])
			_pockets.append({
				"center": Vector2(float(c_arr[0]), float(c_arr[1])),
				"drop_radius": float(p.get("drop_radius", 0.054)),
			})

	for child in get_children():
		child.queue_free()
	_nodes.clear()
	_materials.clear()
	_ball_states.clear()
	clear_drop_animations()

	_ao_buffer.resize(16)
	for i in range(16):
		_ao_buffer[i] = Vector4(0.0, -1.0, 0.0, 0.0)
	_ao_active_count = 0

	var is_mobile := GraphicsSettings.is_mobile_platform()
	_shared_sphere = SphereMesh.new()
	_shared_sphere.radius = ball_radius
	_shared_sphere.height = ball_radius * 2.0
	_shared_sphere.radial_segments = 32 if is_mobile else 64
	_shared_sphere.rings = 16 if is_mobile else 32

	var shader: Shader = load("res://shaders/ball_pbr.gdshader")
	var wear_norm: Texture2D = load(BALL_TEX_DIR + "ball_wear_normal.png")
	var wear_rough: Texture2D = load(BALL_TEX_DIR + "ball_wear_roughness.png")

	for bid in range(16):
		var mi := MeshInstance3D.new()
		mi.name = "Ball_%d" % bid
		mi.mesh = _shared_sphere

		var mat := ShaderMaterial.new()
		mat.shader = shader
		var albedo_tex: Texture2D = load("%sball_%d.png" % [BALL_TEX_DIR, bid])
		mat.set_shader_parameter("albedo_tex", albedo_tex)
		mat.set_shader_parameter("wear_normal_tex", wear_norm)
		mat.set_shader_parameter("wear_roughness_tex", wear_rough)
		# Unique deterministic golden-ratio UV offset per ball so micro-dings never repeat identically.
		var w_off := Vector2(
			fposmod(float(bid) * 0.6180339887, 1.0),
			fposmod(float(bid) * 0.3819660113 + 0.17, 1.0)
		)
		mat.set_shader_parameter("wear_uv_offset", w_off)
		mat.set_shader_parameter("wear_strength", _wear_strength)

		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		mi.visible = false
		add_child(mi)
		_nodes[bid] = mi
		_materials[bid] = mat

	_build_spin_arrow()


func set_wear_strength(strength: float) -> void:
	_wear_strength = clampf(strength, 0.0, 2.0)
	for bid in _materials.keys():
		var mat: ShaderMaterial = _materials[bid]
		if mat != null:
			mat.set_shader_parameter("wear_strength", _wear_strength)


func get_wear_strength() -> float:
	return _wear_strength


func set_cue_hot_level(level: float, instant: bool = false) -> void:
	_target_cue_hot_level = clampf(level, 0.0, 3.0)
	if instant:
		_cue_hot_level = _target_cue_hot_level
		_apply_cue_hot_uniform()


func get_cue_hot_level() -> float:
	return _target_cue_hot_level


func _apply_cue_hot_uniform() -> void:
	if _materials.has(0):
		var mat: ShaderMaterial = _materials[0]
		if mat != null:
			mat.set_shader_parameter("hot_level", _cue_hot_level)


func _process(delta: float) -> void:
	if absf(_cue_hot_level - _target_cue_hot_level) > 0.002:
		var dt := clampf(delta, 0.0001, 0.1)
		_cue_hot_level = lerpf(_cue_hot_level, _target_cue_hot_level, 1.0 - exp(-6.5 * dt))
		if absf(_cue_hot_level - _target_cue_hot_level) <= 0.005:
			_cue_hot_level = _target_cue_hot_level
		_apply_cue_hot_uniform()


func get_ball_ao_array() -> PackedVector4Array:
	if _ao_buffer.size() != 16:
		_ao_buffer.resize(16)
	var count := 0
	var inv_h_span := 1.0 / maxf(_ball_radius * 2.5, 0.001)
	var inv_drop_span := 1.0 / maxf(_ball_radius + 0.015, 0.001)
	for bid in range(16):
		if _nodes.has(bid):
			var mi: MeshInstance3D = _nodes[bid]
			if mi.visible:
				var p := mi.position
				var drop_fade := clampf((p.y + 0.015) * inv_drop_span, 0.0, 1.0)
				var lift_fade := clampf(1.0 - maxf(0.0, p.y - _ball_radius) * inv_h_span, 0.0, 1.0)
				var combined_w := lift_fade * drop_fade * drop_fade
				if combined_w > 0.01:
					_ao_buffer[count] = Vector4(p.x, p.y, p.z, combined_w)
					count += 1
	for i in range(count, 16):
		_ao_buffer[i] = Vector4(0.0, -1.0, 0.0, 0.0)
	_ao_active_count = count
	return _ao_buffer


func get_ball_ao_active_count() -> int:
	return _ao_active_count


func clear_drop_animations() -> void:
	_last_active.clear()
	_drop_anims.clear()
	_completed_drops.clear()


func is_drop_animating(ball_id: int) -> bool:
	return _drop_anims.has(ball_id)


func _find_nearest_pocket(xz: Vector2) -> Dictionary:
	var best_idx := -1
	var best_d2 := INF
	for i in range(_pockets.size()):
		var p: Dictionary = _pockets[i]
		var d2 := xz.distance_squared_to(p["center"] as Vector2)
		if d2 < best_d2:
			best_d2 = d2
			best_idx = i
	if best_idx >= 0:
		return _pockets[best_idx]
	return {"center": xz, "drop_radius": 0.054}


func apply_state(state: Dictionary, show_spin_arrow: bool = false, animate_drops: bool = false, dt_scaled: float = 0.0) -> void:
	if not animate_drops:
		clear_drop_animations()

	var seen: Dictionary = {}
	var balls: Array = state.get("balls", [])
	var cue_omega := Vector3.ZERO
	var cue_pos := Vector3.ZERO
	var cue_active := false

	for b_var in balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		if not _nodes.has(bid):
			continue
		seen[bid] = true
		_ball_states[bid] = b

		var mi: MeshInstance3D = _nodes[bid]
		var st_name := str(b.get("state", "stationary"))
		var pos_arr: Array = b.get("pos", [0.0, _ball_radius, 0.0])
		var q_arr: Array = b.get("quat", [0.0, 0.0, 0.0, 1.0])
		var vel_arr: Array = b.get("vel", [0.0, 0.0, 0.0])
		var om_arr: Array = b.get("omega", [0.0, 0.0, 0.0])
		var pos := Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
		var vel := Vector3(float(vel_arr[0]), float(vel_arr[1]), float(vel_arr[2]))
		var om := Vector3(float(om_arr[0]), float(om_arr[1]), float(om_arr[2]))
		var q := Quaternion(float(q_arr[0]), float(q_arr[1]), float(q_arr[2]), float(q_arr[3]))
		if q.length_squared() < 1e-8:
			q = Quaternion.IDENTITY
		else:
			q = q.normalized()

		if st_name != "pocketed":
			_drop_anims.erase(bid)
			_completed_drops.erase(bid)
			_last_active[bid] = {
				"pos": pos,
				"vel": vel,
				"omega": om,
				"quat": q,
			}
			mi.position = pos
			mi.quaternion = q
			mi.visible = true

			if bid == 0:
				cue_omega = om
				cue_pos = pos
				cue_active = true
		else:
			if animate_drops and not _completed_drops.has(bid):
				if not _drop_anims.has(bid) and _last_active.has(bid):
					var last: Dictionary = _last_active[bid]
					var entry_pos: Vector3 = last["pos"]
					var pocket := _find_nearest_pocket(Vector2(entry_pos.x, entry_pos.z))
					_drop_anims[bid] = {
						"t": 0.0,
						"entry_pos": entry_pos,
						"pocket_center": pocket["center"],
						"drop_radius": float(pocket["drop_radius"]),
						"vel_xz": Vector2((last["vel"] as Vector3).x, (last["vel"] as Vector3).z),
						"omega": last["omega"],
						"quat": last["quat"],
					}
					_last_active.erase(bid)

				if _drop_anims.has(bid):
					var anim: Dictionary = _drop_anims[bid]
					var t := float(anim["t"]) + maxf(dt_scaled, 0.0)
					anim["t"] = t
					if t >= DROP_DURATION:
						_drop_anims.erase(bid)
						_completed_drops[bid] = true
						mi.visible = false
					else:
						var p_center: Vector2 = anim["pocket_center"]
						var r_drop := float(anim["drop_radius"])
						var entry: Vector3 = anim["entry_pos"]
						var entry_xz := Vector2(entry.x, entry.z)
						var v_xz: Vector2 = anim["vel_xz"]
						# Blend forward carry momentum into centering toward pocket well center.
						var carry := v_xz * (1.0 - exp(-10.0 * t)) * 0.08
						var pull := 1.0 - exp(-14.0 * t)
						var target_xz := (entry_xz + carry).lerp(p_center, pull)
						var max_off := maxf(0.004, r_drop - _ball_radius * 0.92)
						var off := target_xz - p_center
						if off.length() > max_off:
							target_xz = p_center + off.normalized() * max_off

						var y := maxf(DROP_MIN_Y, _ball_radius - 0.5 * DROP_GRAVITY * t * t)
						var anim_om: Vector3 = anim["omega"]
						var anim_q: Quaternion = anim["quat"]
						var om_len := anim_om.length()
						if om_len > 1e-4 and dt_scaled > 0.0:
							anim_q = (Quaternion(anim_om / om_len, om_len * dt_scaled) * anim_q).normalized()
							anim["quat"] = anim_q
						mi.position = Vector3(target_xz.x, y, target_xz.y)
						mi.quaternion = anim_q
						mi.visible = true
				else:
					mi.visible = false
			else:
				mi.position = pos
				mi.quaternion = q
				mi.visible = false

	for bid in _nodes.keys():
		if not seen.has(bid):
			(_nodes[bid] as MeshInstance3D).visible = false

	_update_spin_arrow(show_spin_arrow and cue_active, cue_pos, cue_omega)


func set_cue_ball_preview_transform(pos: Vector3, visible_now: bool = true) -> void:
	if not _nodes.has(0):
		return
	var mi: MeshInstance3D = _nodes[0]
	mi.position = pos
	mi.visible = visible_now


func get_ball_position(ball_id: int) -> Vector3:
	if _nodes.has(ball_id):
		return (_nodes[ball_id] as MeshInstance3D).position
	return Vector3(-0.635, _ball_radius, 0.0)


func get_ball_motion_state(ball_id: int) -> String:
	if _ball_states.has(ball_id):
		return str((_ball_states[ball_id] as Dictionary).get("state", "stationary"))
	return "stationary"


func get_ball_data(ball_id: int) -> Dictionary:
	return _ball_states.get(ball_id, {})


func _build_spin_arrow() -> void:
	_spin_arrow_root = Node3D.new()
	_spin_arrow_root.name = "CueSpinArrow"
	_spin_arrow_root.visible = false
	add_child(_spin_arrow_root)

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.98, 0.36, 0.92, 0.92)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

	var shaft := CylinderMesh.new()
	shaft.top_radius = 0.0024
	shaft.bottom_radius = 0.0024
	shaft.height = 1.0
	_spin_shaft = MeshInstance3D.new()
	_spin_shaft.mesh = shaft
	_spin_shaft.material_override = mat
	_spin_shaft.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spin_arrow_root.add_child(_spin_shaft)

	var head := CylinderMesh.new()
	head.top_radius = 0.0
	head.bottom_radius = 0.0075
	head.height = 0.018
	_spin_head = MeshInstance3D.new()
	_spin_head.mesh = head
	_spin_head.material_override = mat
	_spin_head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_spin_arrow_root.add_child(_spin_head)


func _update_spin_arrow(enabled: bool, pos: Vector3, omega: Vector3) -> void:
	if _spin_arrow_root == null:
		return
	var mag := omega.length()
	if not enabled or mag < 4.0:
		_spin_arrow_root.visible = false
		return

	_spin_arrow_root.visible = true
	_spin_arrow_root.position = pos
	var dir := omega / mag
	var len_m := clampf(0.045 + mag * 0.00055, 0.05, 0.14)

	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var x_axis := up_ref.cross(dir).normalized()
	var z_axis := dir.cross(x_axis).normalized()
	_spin_arrow_root.basis = Basis(x_axis, dir, z_axis)

	_spin_shaft.scale = Vector3(1.0, len_m, 1.0)
	_spin_shaft.position = Vector3(0.0, len_m * 0.5, 0.0)
	_spin_head.position = Vector3(0.0, len_m + 0.008, 0.0)
