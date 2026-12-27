class_name TableBuilder
extends Node3D

## Builds an authentic Xingpai-style 3D Chinese 8-ball table strictly from C++ `get_table_geometry()` JSON.

const TABLE_TEX_DIR := "res://assets/textures/table/"
const RAIL_BACK_DEPTH := 0.056
const RAIL_TUCK := 0.003
const FRAME_EXTRA_WIDTH := 0.074
const APRON_HEIGHT := 0.145
const FRAME_TOP_Y := 0.046
const FLOOR_Y := -0.78
const CUTOUT_SEGMENTS := 48
const PATCH_INWARD := 0.150

const CLOTH_THEMES := {
	"green": {
		"base": Color(0.165, 0.565, 0.225),
		"edge": Color(0.115, 0.435, 0.165),
		"sheen": Color(0.28, 0.58, 0.24),
		"marking": Color(0.90, 0.94, 0.88),
		"cushion": Color(0.145, 0.505, 0.200),
		"lip": Color(0.068, 0.275, 0.105),
	},
	"blue": {
		"base": Color(0.075, 0.435, 0.585),
		"edge": Color(0.042, 0.275, 0.395),
		"sheen": Color(0.10, 0.34, 0.42),
		"marking": Color(0.84, 0.91, 0.94),
		"cushion": Color(0.062, 0.365, 0.495),
		"lip": Color(0.024, 0.165, 0.245),
	},
}

var _canopy_root: Node3D = null
var _canopy_lights: Array[SpotLight3D] = []
var _reflection_probe: ReflectionProbe = null
var _cloth_mat: ShaderMaterial = null
var _cushion_mat: StandardMaterial3D = null
var _lip_mat: StandardMaterial3D = null
var _wood_mat: StandardMaterial3D = null
var _chrome_mat: StandardMaterial3D = null
var _built_geometry_sig: String = ""
var _table_model_id: String = "xingpai_pro"
var _active_table_profile: Dictionary = {}
var _using_table_pattern: bool = false
var _cloth_theme: String = "green"
var _reflection_probe_enabled: bool = true
var _shadow_quality: int = 3
var _contact_ao_enabled: bool = true
var _vr_low_spec_lighting: bool = false
var _last_ball_ao: PackedVector4Array = PackedVector4Array()
var _last_ball_ao_count: int = 0


func set_canopy_visible(vis: bool) -> void:
	if _canopy_root != null:
		_canopy_root.visible = vis


func set_reflection_probe_enabled(enabled: bool) -> void:
	_reflection_probe_enabled = enabled
	if _reflection_probe != null:
		_reflection_probe.visible = enabled


func is_reflection_probe_enabled() -> bool:
	return _reflection_probe_enabled


func set_vr_low_spec_lighting(enabled: bool) -> void:
	_vr_low_spec_lighting = enabled
	if enabled:
		for i in range(_canopy_lights.size()):
			var spot := _canopy_lights[i]
			if spot == null:
				continue
			if i == 1:
				spot.visible = true
				spot.shadow_enabled = false
				spot.light_energy = 2.55
				spot.spot_angle = 76.0
				spot.spot_range = 5.5
			else:
				spot.visible = false
				spot.shadow_enabled = false
		set_reflection_probe_enabled(false)
		set_contact_ao_enabled(false)
	else:
		for i in range(_canopy_lights.size()):
			var spot := _canopy_lights[i]
			if spot == null:
				continue
			spot.visible = true
			spot.light_energy = 1.65
			spot.spot_angle = 62.0
			spot.spot_range = 4.6
		set_shadow_quality(_shadow_quality)


func is_vr_low_spec_lighting() -> bool:
	return _vr_low_spec_lighting


func get_active_canopy_light_count() -> int:
	var count := 0
	for light in _canopy_lights:
		if light != null and light.visible:
			count += 1
	return count


func get_shadow_casting_light_count() -> int:
	var count := 0
	for light in _canopy_lights:
		if light != null and light.visible and light.shadow_enabled:
			count += 1
	return count


func set_shadow_quality(level: int) -> void:
	_shadow_quality = clampi(level, 0, 3)
	if _vr_low_spec_lighting:
		for light in _canopy_lights:
			if light != null:
				light.shadow_enabled = false
		return
	var is_mobile := GraphicsSettings.is_mobile_platform()
	for i in range(_canopy_lights.size()):
		var light := _canopy_lights[i]
		if light == null:
			continue
		var is_center := (i == 1)
		if is_mobile:
			match _shadow_quality:
				0:
					light.shadow_enabled = false
					light.shadow_blur = 0.75
				1:
					light.shadow_enabled = is_center
					light.shadow_blur = 0.90
				2:
					light.shadow_enabled = is_center
					light.shadow_blur = 1.15
				_:
					light.shadow_enabled = true
					light.shadow_blur = 1.25
		else:
			match _shadow_quality:
				0:
					light.shadow_enabled = is_center
					light.shadow_blur = 0.85
				1:
					light.shadow_enabled = is_center
					light.shadow_blur = 1.25
				2:
					light.shadow_enabled = true
					light.shadow_blur = 1.50
				_:
					light.shadow_enabled = true
					light.shadow_blur = 1.75


func get_shadow_quality() -> int:
	return _shadow_quality


func set_contact_ao_enabled(enabled: bool) -> void:
	_contact_ao_enabled = enabled
	if _cloth_mat != null:
		_cloth_mat.set_shader_parameter("contact_ao_enabled", 1.0 if enabled else 0.0)


func is_contact_ao_enabled() -> bool:
	return _contact_ao_enabled


func update_ball_contact_ao(positions: PackedVector4Array, active_count: int = -1) -> void:
	if _last_ball_ao.size() != 16:
		_last_ball_ao.resize(16)
	var count := 0
	var n := mini(positions.size(), 16)
	if active_count >= 0:
		count = clampi(active_count, 0, n)
		for i in range(count):
			_last_ball_ao[i] = positions[i]
	else:
		for i in range(n):
			var v := positions[i]
			if v.w > 0.01:
				_last_ball_ao[count] = v
				count += 1
	for i in range(count, 16):
		_last_ball_ao[i] = Vector4(0.0, -1.0, 0.0, 0.0)
	_last_ball_ao_count = count
	if _cloth_mat != null:
		_cloth_mat.set_shader_parameter("ball_ao_positions", _last_ball_ao)
		_cloth_mat.set_shader_parameter("ball_ao_count", _last_ball_ao_count)


func set_cloth_theme(theme_name: String) -> void:
	var key := theme_name.to_lower()
	if not CLOTH_THEMES.has(key):
		key = "green"
	var changed := (key != _cloth_theme) or _using_table_pattern
	_cloth_theme = key
	_using_table_pattern = false
	var pal: Dictionary = CLOTH_THEMES[key]
	if _cloth_mat != null:
		_cloth_mat.set_shader_parameter("cloth_pattern_strength", 0.0)
		_cloth_mat.set_shader_parameter("cloth_base", pal["base"])
		_cloth_mat.set_shader_parameter("cloth_edge", pal["edge"])
		_cloth_mat.set_shader_parameter("cloth_sheen", pal["sheen"])
		_cloth_mat.set_shader_parameter("marking_color", pal["marking"])
	if _cushion_mat != null:
		_cushion_mat.albedo_color = pal["cushion"]
	if _lip_mat != null:
		_lip_mat.albedo_color = pal["lip"]
	if changed and _reflection_probe != null and not _vr_low_spec_lighting:
		_rebuild_reflection_probe()


func get_cloth_theme() -> String:
	return _cloth_theme


func get_table_model_id() -> String:
	return _table_model_id


func apply_table_model(table_profile: Dictionary, geometry: Dictionary = {}) -> bool:
	if table_profile.is_empty():
		return false
	var prev_model_id := _table_model_id
	var was_patterned := _using_table_pattern
	var new_id := str(table_profile.get("id", _table_model_id)).strip_edges()
	if new_id.is_empty():
		new_id = "xingpai_pro"
	_table_model_id = new_id
	_active_table_profile = table_profile.duplicate(true)

	var rebuilt := false
	if not geometry.is_empty():
		var next_sig := _compute_geometry_sig(geometry)
		if next_sig != _built_geometry_sig or _cloth_mat == null:
			build(geometry)
			rebuilt = true

	if not rebuilt:
		_apply_table_visuals(_active_table_profile)
		var changed := (prev_model_id != _table_model_id) or not was_patterned
		if changed and _reflection_probe != null and not _vr_low_spec_lighting:
			_rebuild_reflection_probe()
	return true


func _compute_geometry_sig(geometry: Dictionary) -> String:
	return "%.6f|%.6f|%.6f|%.6f|%.6f|%.6f|%.6f" % [
		float(geometry.get("length", 2.540)),
		float(geometry.get("width", 1.270)),
		float(geometry.get("cushion_height", 0.03629)),
		float(geometry.get("corner_opening", 0.085)),
		float(geometry.get("side_opening", 0.087)),
		float(geometry.get("corner_jaw_radius", 0.045)),
		float(geometry.get("side_jaw_radius", 0.040)),
	]


func _apply_table_visuals(table_profile: Dictionary) -> void:
	var vis_var: Variant = table_profile.get("visual", {})
	if not (vis_var is Dictionary):
		return
	var vis: Dictionary = vis_var
	if _cloth_mat != null:
		if vis.has("base"):
			_cloth_mat.set_shader_parameter("cloth_base", vis["base"])
		if vis.has("edge"):
			_cloth_mat.set_shader_parameter("cloth_edge", vis["edge"])
		if vis.has("sheen"):
			_cloth_mat.set_shader_parameter("cloth_sheen", vis["sheen"])
		if vis.has("marking"):
			_cloth_mat.set_shader_parameter("marking_color", vis["marking"])
		var cloth_tex_path := str(vis.get("cloth_tex", ""))
		var pattern_tex: Texture2D = null
		if not cloth_tex_path.is_empty() and ResourceLoader.exists(cloth_tex_path):
			pattern_tex = load(cloth_tex_path) as Texture2D
		if pattern_tex != null:
			var strength := clampf(float(vis.get("cloth_pattern_strength", 0.88)), 0.0, 1.0)
			_cloth_mat.set_shader_parameter("cloth_pattern_tex", pattern_tex)
			_cloth_mat.set_shader_parameter("cloth_pattern_strength", strength)
			_using_table_pattern = strength > 0.001
		else:
			_cloth_mat.set_shader_parameter("cloth_pattern_strength", 0.0)
			_using_table_pattern = false
	if _cushion_mat != null and vis.has("cushion"):
		_cushion_mat.albedo_color = vis["cushion"]
	if _lip_mat != null and vis.has("lip"):
		_lip_mat.albedo_color = vis["lip"]
	if _wood_mat != null:
		var wood_tex_path := str(vis.get("wood_tex", ""))
		if not wood_tex_path.is_empty() and ResourceLoader.exists(wood_tex_path):
			var wtex := load(wood_tex_path) as Texture2D
			if wtex != null:
				_wood_mat.albedo_texture = wtex
		if vis.has("wood_tint"):
			_wood_mat.albedo_color = vis["wood_tint"]
	if _chrome_mat != null and vis.has("metal_color"):
		_chrome_mat.albedo_color = vis["metal_color"]


func build(geometry: Dictionary) -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_canopy_root = null
	_canopy_lights.clear()
	_reflection_probe = null

	var L := float(geometry.get("length", 2.540))
	var W := float(geometry.get("width", 1.270))
	var hx := L * 0.5
	var hz := W * 0.5
	var h_c := float(geometry.get("cushion_height", 0.03629))
	var ball_r := float(geometry.get("ball_radius", 0.028575))
	var head_spot: Array = geometry.get("head_spot", [-0.635, 0.028575, 0.0])
	var foot_spot: Array = geometry.get("foot_spot", [0.635, 0.028575, 0.0])
	var segments: Array = geometry.get("segments", [])
	var jaws: Array = geometry.get("jaws", [])
	var pockets: Array = geometry.get("pockets", [])

	var cloth_norm: Texture2D = load(TABLE_TEX_DIR + "cloth_normal.png")
	_cloth_mat = _make_cloth_material(hx, hz, float(head_spot[0]), float(foot_spot[0]), ball_r, cloth_norm)
	_cushion_mat = _make_felt_material(CLOTH_THEMES["green"]["cushion"], 0.86, 0.22, cloth_norm)
	_lip_mat = _make_felt_material(CLOTH_THEMES["green"]["lip"], 0.92, 0.08, null)
	set_cloth_theme(_cloth_theme)
	set_contact_ao_enabled(_contact_ao_enabled)
	if _last_ball_ao.size() == 16:
		_cloth_mat.set_shader_parameter("ball_ao_positions", _last_ball_ao)
		_cloth_mat.set_shader_parameter("ball_ao_count", _last_ball_ao_count)

	_wood_mat = _make_rosewood_material()
	var apron_light_mat := _make_standard_material(Color(0.75, 0.76, 0.74), 0.36, 0.22, 0.16)
	var apron_dark_mat := _make_standard_material(Color(0.08, 0.06, 0.055), 0.58, 0.05, 0.05)
	_chrome_mat = _make_standard_material(Color(0.80, 0.82, 0.84), 0.24, 0.88, 0.22)
	var pocket_dark_mat := _make_standard_material(Color(0.012, 0.012, 0.015), 0.96, 0.0, 0.0)
	pocket_dark_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	var sight_mat := _make_standard_material(Color(0.94, 0.90, 0.78), 0.20, 0.15, 0.45)
	var leather_cream_mat := _make_leather_material()
	var net_mat := _make_pocket_net_material()

	_build_cloth_bed_and_slate_lips(hx, hz, pockets, _cloth_mat, _lip_mat)
	_build_cushions(segments, h_c, _cushion_mat)
	_build_jaws(jaws, pockets, hx, hz, h_c, _cushion_mat)
	_build_pockets(pockets, hx, hz, pocket_dark_mat, leather_cream_mat, net_mat)
	_build_outer_frame_and_rails(hx, hz, _wood_mat, apron_light_mat, apron_dark_mat, _chrome_mat, sight_mat)
	_build_legs(hx, hz, apron_light_mat, _chrome_mat, _wood_mat)
	_build_room_environment(hx, hz, _wood_mat)
	_build_overhead_canopy(hx, hz)
	if not _active_table_profile.is_empty():
		_apply_table_visuals(_active_table_profile)
	_build_reflection_probe()
	_built_geometry_sig = _compute_geometry_sig(geometry)


func _make_cloth_material(
	hx: float,
	hz: float,
	head_x: float,
	foot_x: float,
	ball_r: float,
	cloth_norm: Texture2D
) -> ShaderMaterial:
	var shader: Shader = load("res://shaders/cloth.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("half_length", hx)
	mat.set_shader_parameter("half_width", hz)
	mat.set_shader_parameter("head_spot_x", head_x)
	mat.set_shader_parameter("foot_spot_x", foot_x)
	mat.set_shader_parameter("ball_ao_radius", ball_r)
	mat.set_shader_parameter("cloth_normal_tex", cloth_norm)
	mat.set_shader_parameter("cloth_normal_depth", 0.30)
	mat.set_shader_parameter("cloth_pattern_strength", 0.0)
	mat.set_shader_parameter("contact_ao_enabled", 1.0 if _contact_ao_enabled else 0.0)
	var zeros := PackedVector4Array()
	zeros.resize(16)
	for i in range(16):
		zeros[i] = Vector4(0.0, -1.0, 0.0, 0.0)
	mat.set_shader_parameter("ball_ao_positions", zeros)
	mat.set_shader_parameter("ball_ao_count", 0)
	return mat


func _make_pocket_net_material() -> ShaderMaterial:
	var shader: Shader = load("res://shaders/pocket_net.gdshader")
	var mat := ShaderMaterial.new()
	mat.shader = shader
	return mat


func _make_felt_material(col: Color, rough: float, rim_strength: float, cloth_norm: Texture2D = null) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = 0.0
	if cloth_norm != null:
		mat.normal_enabled = true
		mat.normal_texture = cloth_norm
		mat.normal_scale = 0.35
		mat.uv1_scale = Vector3(12.0, 12.0, 1.0)
	if rim_strength > 0.0:
		mat.rim_enabled = true
		mat.rim = rim_strength
		mat.rim_tint = 0.35
	return mat


func _make_rosewood_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 1.0)
	mat.albedo_texture = load(TABLE_TEX_DIR + "rosewood_albedo.png")
	mat.normal_enabled = true
	mat.normal_texture = load(TABLE_TEX_DIR + "rosewood_normal.png")
	mat.normal_scale = 0.45
	mat.roughness = 1.0
	mat.roughness_texture = load(TABLE_TEX_DIR + "rosewood_roughness.png")
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.uv1_scale = Vector3(1.15, 1.0, 1.0)
	mat.metallic = 0.0
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.58
	mat.clearcoat_roughness = 0.14
	return mat


func _make_leather_material() -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 1.0, 1.0)
	mat.albedo_texture = load(TABLE_TEX_DIR + "leather_albedo.png")
	mat.normal_enabled = true
	mat.normal_texture = load(TABLE_TEX_DIR + "leather_normal.png")
	mat.normal_scale = 0.60
	mat.roughness = 1.0
	mat.roughness_texture = load(TABLE_TEX_DIR + "leather_roughness.png")
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_RED
	mat.uv1_scale = Vector3(4.0, 4.0, 1.0)
	mat.metallic = 0.0
	mat.clearcoat_enabled = true
	mat.clearcoat = 0.18
	mat.clearcoat_roughness = 0.30
	return mat


func _make_standard_material(col: Color, rough: float, metal: float, clearcoat: float) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	if clearcoat > 0.0:
		mat.clearcoat_enabled = true
		mat.clearcoat = clearcoat
		mat.clearcoat_roughness = 0.18
	return mat


func _build_cloth_bed_and_slate_lips(
	hx: float,
	hz: float,
	pockets: Array,
	cloth_mat: Material,
	lip_mat: Material
) -> void:
	# Watertight analytical 9-patch cloth partition with exact 48-segment circular cutouts
	# centered on every C++ pocket.center with radius pocket.drop_radius.
	var cx_in := hx - PATCH_INWARD
	var cz_in := hz - PATCH_INWARD
	var sx_half := PATCH_INWARD
	var bx := hx + RAIL_BACK_DEPTH
	var bz := hz + RAIL_BACK_DEPTH

	var cloth_st := SurfaceTool.new()
	cloth_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var lip_st := SurfaceTool.new()
	lip_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Flat rectangular cloth panels cleanly adjoining the 6 radial pocket patches.
	_add_cloth_rect(cloth_st, -cx_in, cx_in, -cz_in, cz_in, hx, hz)     # Center playing surface
	_add_cloth_rect(cloth_st, -bx, -cx_in, -cz_in, cz_in, hx, hz)       # Head strip
	_add_cloth_rect(cloth_st, cx_in, bx, -cz_in, cz_in, hx, hz)         # Foot strip
	_add_cloth_rect(cloth_st, -cx_in, -sx_half, -bz, -cz_in, hx, hz)    # Top-left strip
	_add_cloth_rect(cloth_st, sx_half, cx_in, -bz, -cz_in, hx, hz)      # Top-right strip
	_add_cloth_rect(cloth_st, -cx_in, -sx_half, cz_in, bz, hx, hz)      # Bottom-left strip
	_add_cloth_rect(cloth_st, sx_half, cx_in, cz_in, bz, hx, hz)        # Bottom-right strip

	for p_var in pockets:
		if not (p_var is Dictionary):
			continue
		var p := p_var as Dictionary
		var kind := str(p.get("kind", "corner"))
		var c: Array = p.get("center", [0.0, 0.0])
		var px := float(c[0])
		var pz := float(c[1])
		var r_drop := float(p.get("drop_radius", 0.054))

		# Define exact patch bounds shared with adjacent flat cloth panels.
		var x0: float
		var x1: float
		var z0: float
		var z1: float
		if kind == "side":
			x0 = -sx_half
			x1 = sx_half
			if pz < 0.0:
				z0 = -maxf(bz, absf(pz) + r_drop + 0.018)
				z1 = -cz_in
			else:
				z0 = cz_in
				z1 = maxf(bz, absf(pz) + r_drop + 0.018)
		else:
			if px < 0.0:
				x0 = -maxf(bx, absf(px) + r_drop + 0.018)
				x1 = -cx_in
			else:
				x0 = cx_in
				x1 = maxf(bx, absf(px) + r_drop + 0.018)
			if pz < 0.0:
				z0 = -maxf(bz, absf(pz) + r_drop + 0.018)
				z1 = -cz_in
			else:
				z0 = cz_in
				z1 = maxf(bz, absf(pz) + r_drop + 0.018)

		_add_pocket_radial_patch(cloth_st, Vector2(px, pz), r_drop, x0, x1, z0, z1, hx, hz, bx, bz)
		_add_slate_lip_ring(lip_st, Vector2(px, pz), r_drop)

	cloth_st.generate_tangents()
	var cloth_mi := MeshInstance3D.new()
	cloth_mi.name = "ClothBed"
	cloth_mi.mesh = cloth_st.commit()
	cloth_mi.material_override = cloth_mat
	cloth_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(cloth_mi)

	var lip_mi := MeshInstance3D.new()
	lip_mi.name = "SlateLips"
	lip_mi.mesh = lip_st.commit()
	lip_mi.material_override = lip_mat
	lip_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lip_mi)


func _cloth_uv(x: float, z: float, hx: float, hz: float) -> Vector2:
	return Vector2((x + hx) / (2.0 * hx), (z + hz) / (2.0 * hz))


func _add_cloth_rect(st: SurfaceTool, x0: float, x1: float, z0: float, z1: float, hx: float, hz: float) -> void:
	var p00 := Vector3(x0, 0.0, z0)
	var p10 := Vector3(x1, 0.0, z0)
	var p11 := Vector3(x1, 0.0, z1)
	var p01 := Vector3(x0, 0.0, z1)
	_add_up_tri(st, p00, p10, p11, _cloth_uv(x0, z0, hx, hz), _cloth_uv(x1, z0, hx, hz), _cloth_uv(x1, z1, hx, hz))
	_add_up_tri(st, p00, p11, p01, _cloth_uv(x0, z0, hx, hz), _cloth_uv(x1, z1, hx, hz), _cloth_uv(x0, z1, hx, hz))


func _add_pocket_radial_patch(
	st: SurfaceTool,
	center: Vector2,
	r_drop: float,
	x0: float,
	x1: float,
	z0: float,
	z1: float,
	hx: float,
	hz: float,
	bx: float,
	bz: float
) -> void:
	# Collect 48 uniform circle angles plus exact angles toward the 4 patch rectangle corners
	# (plus seam corners on the inner cushion-back edges) so flat panel borders join with zero gaps.
	var angles: Array[float] = []
	for i in range(CUTOUT_SEGMENTS):
		angles.append(float(i) * TAU / float(CUTOUT_SEGMENTS))

	var key_pts: Array[Vector2] = [
		Vector2(x0, z0),
		Vector2(x1, z0),
		Vector2(x1, z1),
		Vector2(x0, z1),
		Vector2(clampf(x0, -bx, bx), clampf(z0, -bz, bz)),
		Vector2(clampf(x1, -bx, bx), clampf(z0, -bz, bz)),
		Vector2(clampf(x1, -bx, bx), clampf(z1, -bz, bz)),
		Vector2(clampf(x0, -bx, bx), clampf(z1, -bz, bz)),
	]
	for kp in key_pts:
		var dv := kp - center
		if dv.length_squared() > 1e-8:
			var ang := fposmod(atan2(dv.y, dv.x), TAU)
			var duplicate := false
			for ex in angles:
				var diff := absf(ang - ex)
				if diff < 0.002 or absf(diff - TAU) < 0.002:
					duplicate = true
					break
			if not duplicate:
				angles.append(ang)

	angles.sort()
	var n := angles.size()
	var inner_pts: Array[Vector2] = []
	var outer_pts: Array[Vector2] = []
	for ang in angles:
		var dir := Vector2(cos(ang), sin(ang))
		inner_pts.append(center + dir * r_drop)
		var t := _ray_box_distance(center, dir, x0, x1, z0, z1)
		var op := center + dir * t
		# Clamp outer backing rays behind cushion line so cloth never pokes out past wood rail corners.
		if absf(op.x) > bx + 0.001 or absf(op.y) > bz + 0.001:
			var t_max := r_drop + 0.016
			if t > t_max:
				op = center + dir * t_max
		outer_pts.append(op)

	for i in range(n):
		var j := (i + 1) % n
		var i0 := inner_pts[i]
		var i1 := inner_pts[j]
		var o0 := outer_pts[i]
		var o1 := outer_pts[j]
		_add_up_tri(
			st,
			Vector3(i0.x, 0.0, i0.y),
			Vector3(o0.x, 0.0, o0.y),
			Vector3(o1.x, 0.0, o1.y),
			_cloth_uv(i0.x, i0.y, hx, hz),
			_cloth_uv(o0.x, o0.y, hx, hz),
			_cloth_uv(o1.x, o1.y, hx, hz)
		)
		_add_up_tri(
			st,
			Vector3(i0.x, 0.0, i0.y),
			Vector3(o1.x, 0.0, o1.y),
			Vector3(i1.x, 0.0, i1.y),
			_cloth_uv(i0.x, i0.y, hx, hz),
			_cloth_uv(o1.x, o1.y, hx, hz),
			_cloth_uv(i1.x, i1.y, hx, hz)
		)


func _ray_box_distance(origin: Vector2, dir: Vector2, x0: float, x1: float, z0: float, z1: float) -> float:
	var best_t := INF
	if dir.x > 1e-8:
		best_t = minf(best_t, (x1 - origin.x) / dir.x)
	elif dir.x < -1e-8:
		best_t = minf(best_t, (x0 - origin.x) / dir.x)
	if dir.y > 1e-8:
		best_t = minf(best_t, (z1 - origin.y) / dir.y)
	elif dir.y < -1e-8:
		best_t = minf(best_t, (z0 - origin.y) / dir.y)
	return maxf(best_t, 0.0)


func _add_slate_lip_ring(st: SurfaceTool, center: Vector2, r_drop: float) -> void:
	# Quarter-round cloth-wrapped slate edge descending cleanly from exact r_drop (y = 0.0).
	var lip_profile: Array[Vector2] = [
		Vector2(r_drop, 0.0),
		Vector2(r_drop - 0.0010, -0.0014),
		Vector2(r_drop - 0.0019, -0.0044),
		Vector2(r_drop - 0.0022, -0.026),
	]
	var lip_normals: Array[Vector2] = [
		Vector2(0.0, 1.0),
		Vector2(-0.62, 0.78).normalized(),
		Vector2(-0.92, 0.39).normalized(),
		Vector2(-1.0, 0.0),
	]

	for i in range(CUTOUT_SEGMENTS):
		var a0 := float(i) * TAU / float(CUTOUT_SEGMENTS)
		var a1 := float(i + 1) * TAU / float(CUTOUT_SEGMENTS)
		var d0 := Vector2(cos(a0), sin(a0))
		var d1 := Vector2(cos(a1), sin(a1))
		for k in range(lip_profile.size() - 1):
			var p00 := lip_profile[k]
			var p01 := lip_profile[k + 1]
			var n0 := lip_normals[k]
			var n1 := lip_normals[k + 1]
			var v00 := Vector3(center.x + d0.x * p00.x, p00.y, center.y + d0.y * p00.x)
			var v10 := Vector3(center.x + d1.x * p00.x, p00.y, center.y + d1.y * p00.x)
			var v11 := Vector3(center.x + d1.x * p01.x, p01.y, center.y + d1.y * p01.x)
			var v01 := Vector3(center.x + d0.x * p01.x, p01.y, center.y + d0.y * p01.x)
			var vn00 := Vector3(d0.x * n0.x, n0.y, d0.y * n0.x).normalized()
			var vn10 := Vector3(d1.x * n0.x, n0.y, d1.y * n0.x).normalized()
			var vn11 := Vector3(d1.x * n1.x, n1.y, d1.y * n1.x).normalized()
			var vn01 := Vector3(d0.x * n1.x, n1.y, d0.y * n1.x).normalized()
			_add_oriented_smooth_quad(st, v00, v10, v11, v01, vn00, vn10, vn11, vn01)


func _cushion_profile(h_c: float) -> Array[Vector2]:
	# Wide plush Xingpai felt-wrapped cushion shoulder:
	# Point 0 is the exact physics cushion nose line at (0.0, h_c).
	return [
		Vector2(0.0,    h_c),             # 0: Exact nose contact line
		Vector2(0.002,  h_c - 0.0035),    # 1: Subtle nose radius bottom
		Vector2(0.019,  0.0035),          # 2: Crisp angled undercut bevel
		Vector2(RAIL_BACK_DEPTH, 0.0),    # 3: Back bottom resting on slate
		Vector2(RAIL_BACK_DEPTH, h_c + 0.010), # 4: Wide felt back top meeting wooden rail (56 mm)
		Vector2(0.018,  h_c + 0.010),     # 5: Flat/gently crowned felt cushion top
		Vector2(0.006,  h_c + 0.0075),    # 6: Rounded top bevel approaching nose
		Vector2(0.0015, h_c + 0.0035),    # 7: Soft shoulder curve into nose
	]


func _build_cushions(segments: Array, h_c: float, mat: Material) -> void:
	var profile := _cushion_profile(h_c)
	var prof_v: Array[float] = [0.0]
	var acc_v := 0.0
	for k in range(profile.size()):
		var kn := (k + 1) % profile.size()
		acc_v += profile[k].distance_to(profile[kn])
		prof_v.append(acc_v * 0.62)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for s_var in segments:
		if not (s_var is Dictionary):
			continue
		var s := s_var as Dictionary
		var a_arr: Array = s.get("a", [0.0, 0.0])
		var b_arr: Array = s.get("b", [0.0, 0.0])
		var n_arr: Array = s.get("normal", [0.0, 1.0])

		var a := Vector3(float(a_arr[0]), 0.0, float(a_arr[1]))
		var b := Vector3(float(b_arr[0]), 0.0, float(b_arr[1]))
		var seg_len := a.distance_to(b)
		var u_end := seg_len * 0.62
		var inward := Vector3(float(n_arr[0]), 0.0, float(n_arr[1])).normalized()
		var back := -inward

		var ring_a: Array[Vector3] = []
		var ring_b: Array[Vector3] = []
		for pt in profile:
			ring_a.append(a + back * pt.x + Vector3(0.0, pt.y, 0.0))
			ring_b.append(b + back * pt.x + Vector3(0.0, pt.y, 0.0))

		var seg_dir := (b - a).normalized()
		var count := profile.size()
		for i in range(count):
			var j := (i + 1) % count
			var prof_edge := (profile[j] - profile[i])
			var edge_3d := back * prof_edge.x + Vector3.UP * prof_edge.y
			var test_n := seg_dir.cross(edge_3d).normalized()
			if test_n.length_squared() < 1e-6:
				test_n = Vector3.UP
			var center_ring := Vector3(0.5 * (a.x + b.x), h_c * 0.55, 0.5 * (a.z + b.z)) + back * (RAIL_BACK_DEPTH * 0.45)
			var mid_face := 0.25 * (ring_a[i] + ring_b[i] + ring_b[j] + ring_a[j])
			var out_n := test_n if test_n.dot(mid_face - center_ring) >= 0.0 else -test_n
			var vi := prof_v[i]
			var vj := prof_v[i + 1]
			_add_oriented_uv_quad(
				st,
				ring_a[i], ring_b[i], ring_b[j], ring_a[j],
				Vector2(0.0, vi), Vector2(u_end, vi), Vector2(u_end, vj), Vector2(0.0, vj),
				out_n
			)

	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "StraightCushions"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_jaws(jaws: Array, pockets: Array, hx: float, hz: float, h_c: float, mat: Material) -> void:
	# Authentic Xingpai jaws:
	# - Corner: 45° rounded knuckle arc -> straight felt throat cheek into cream leather horseshoe.
	# - Side:   90° rounded knuckle arc -> straight felt throat cheek into cream leather horseshoe.
	# Inner profile offsets are safely clamped below jaw radius to avoid radial folding,
	# while the wide felt shoulder top bridges cleanly back to the straight wooden rail line.
	var profile := _cushion_profile(h_c)
	var top_y := h_c + 0.010

	var pocket_kind_by_id: Dictionary = {}
	for p_var in pockets:
		if p_var is Dictionary:
			var p := p_var as Dictionary
			pocket_kind_by_id[int(p.get("id", -1))] = str(p.get("kind", "corner"))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	for j_var in jaws:
		if not (j_var is Dictionary):
			continue
		var jaw := j_var as Dictionary
		var pid := int(jaw.get("pocket_index", 0))
		var kind := str(pocket_kind_by_id.get(pid, "corner"))
		var c_arr: Array = jaw.get("center", [0.0, 0.0])
		var cx := float(c_arr[0])
		var cz := float(c_arr[1])
		var rad := float(jaw.get("radius", 0.045))
		var a0 := float(jaw.get("start_angle", 0.0))
		var a1 := float(jaw.get("end_angle", 0.0))
		var turn := 1.0 if a1 >= a0 else -1.0

		var a_pinch: float
		var arc_steps: int
		var cheek_len: float
		if kind == "side":
			a_pinch = a1
			arc_steps = 24
			cheek_len = 0.040
		else:
			a_pinch = a0 + turn * (PI * 0.25)
			arc_steps = 20
			cheek_len = 0.060

		var max_inset := rad * 0.58
		var is_long_rail := (absf(cz) >= hz - 0.01)
		var rail_back_coord := (hz + RAIL_BACK_DEPTH) * signf(cz) if is_long_rail else (hx + RAIL_BACK_DEPTH) * signf(cx)

		var rings: Array = []
		var back_top_pts: Array[Vector3] = []
		var back_bot_pts: Array[Vector3] = []

		# Build rounded knuckle arc rings.
		for step in range(arc_steps + 1):
			var frac := float(step) / float(arc_steps)
			var ang := lerpf(a0, a_pinch, frac)
			var radial := Vector3(cos(ang), 0.0, sin(ang))
			var ring: Array[Vector3] = []
			for pt in profile:
				var inset := minf(pt.x, max_inset)
				var r_eff := rad - inset
				ring.append(Vector3(cx, 0.0, cz) + radial * r_eff + Vector3(0.0, pt.y, 0.0))
			rings.append(ring)

			var p5 := ring[5]
			if is_long_rail:
				var bz_pt := maxf(p5.z, rail_back_coord) if rail_back_coord > 0.0 else minf(p5.z, rail_back_coord)
				back_top_pts.append(Vector3(p5.x, top_y, bz_pt))
				back_bot_pts.append(Vector3(p5.x, 0.0, bz_pt))
			else:
				var bx_pt := maxf(p5.x, rail_back_coord) if rail_back_coord > 0.0 else minf(p5.x, rail_back_coord)
				back_top_pts.append(Vector3(bx_pt, top_y, p5.z))
				back_bot_pts.append(Vector3(bx_pt, 0.0, p5.z))

		# Continue straight back from a_pinch along the exact tangent chute direction.
		var pinch_radial := Vector3(cos(a_pinch), 0.0, sin(a_pinch))
		var chute_dir := Vector3(-sin(a_pinch) * turn, 0.0, cos(a_pinch) * turn).normalized()
		var cheek_steps := 4
		for cs in range(1, cheek_steps + 1):
			var d := cheek_len * float(cs) / float(cheek_steps)
			var shift := chute_dir * d
			var ring: Array[Vector3] = []
			for pt in profile:
				var inset := minf(pt.x, max_inset)
				var r_eff := rad - inset
				ring.append(Vector3(cx, 0.0, cz) + pinch_radial * r_eff + shift + Vector3(0.0, pt.y, 0.0))
			rings.append(ring)

			var p5 := ring[5]
			if is_long_rail:
				var bz_pt := maxf(p5.z, rail_back_coord) if rail_back_coord > 0.0 else minf(p5.z, rail_back_coord)
				back_top_pts.append(Vector3(p5.x, top_y, bz_pt))
				back_bot_pts.append(Vector3(p5.x, 0.0, bz_pt))
			else:
				var bx_pt := maxf(p5.x, rail_back_coord) if rail_back_coord > 0.0 else minf(p5.x, rail_back_coord)
				back_top_pts.append(Vector3(bx_pt, top_y, p5.z))
				back_bot_pts.append(Vector3(bx_pt, 0.0, p5.z))

		# Emit smooth jaw face, bevels, and throat cheek quads with continuous cloth UVs.
		var total_rings := rings.size()
		var p_count := profile.size()
		var prof_v: Array[float] = [0.0]
		var pv_acc := 0.0
		for k in range(p_count):
			var kn := (k + 1) % p_count
			pv_acc += profile[k].distance_to(profile[kn])
			prof_v.append(pv_acc * 0.62)
		var ring_u: Array[float] = [0.0]
		var ru_acc := 0.0
		for step in range(total_rings - 1):
			ru_acc += (rings[step][0] as Vector3).distance_to(rings[step + 1][0] as Vector3)
			ring_u.append(ru_acc * 0.62)

		for step in range(total_rings - 1):
			var r0: Array[Vector3] = rings[step]
			var r1: Array[Vector3] = rings[step + 1]
			var u0 := ring_u[step]
			var u1 := ring_u[step + 1]
			var c0 := Vector3.ZERO
			var c1 := Vector3.ZERO
			for k in range(p_count):
				c0 += r0[k]
				c1 += r1[k]
			c0 /= float(p_count)
			c1 /= float(p_count)
			var mid_center := 0.5 * (c0 + c1)
			for i in range(p_count):
				var j := (i + 1) % p_count
				var mid_face := 0.25 * (r0[i] + r1[i] + r1[j] + r0[j])
				var out_n := (mid_face - mid_center).normalized()
				var vi := prof_v[i]
				var vj := prof_v[i + 1]
				_add_oriented_uv_quad(
					st,
					r0[i], r0[j], r1[j], r1[i],
					Vector2(u0, vi), Vector2(u0, vj), Vector2(u1, vj), Vector2(u1, vi),
					out_n
				)

			# Continuous wide felt shoulder top bridging jaw bevel pt[5] straight to wooden rail line.
			var uv_r0 := Vector2(r0[5].x * 0.62, r0[5].z * 0.62)
			var uv_r1 := Vector2(r1[5].x * 0.62, r1[5].z * 0.62)
			var uv_b0 := Vector2(back_top_pts[step].x * 0.62, back_top_pts[step].z * 0.62)
			var uv_b1 := Vector2(back_top_pts[step + 1].x * 0.62, back_top_pts[step + 1].z * 0.62)
			_add_oriented_uv_tri(st, r0[5], back_top_pts[step], back_top_pts[step + 1], uv_r0, uv_b0, uv_b1, Vector3.UP)
			_add_oriented_uv_tri(st, r0[5], back_top_pts[step + 1], r1[5], uv_r0, uv_b1, uv_r1, Vector3.UP)

			# Close outer shoulder backing wall at wooden rail line.
			var rail_out_n := Vector3(0.0, 0.0, signf(rail_back_coord)) if is_long_rail else Vector3(signf(rail_back_coord), 0.0, 0.0)
			_add_oriented_uv_quad(
				st,
				back_top_pts[step], back_bot_pts[step], back_bot_pts[step + 1], back_top_pts[step + 1],
				Vector2(u0, 0.0), Vector2(u0, 0.03), Vector2(u1, 0.03), Vector2(u1, 0.0),
				rail_out_n
			)

		# Cap throat end cleanly inside the cream leather horseshoe.
		var end_ring: Array[Vector3] = rings[total_rings - 1]
		var end_center := Vector3.ZERO
		for pt_v in end_ring:
			end_center += pt_v
		end_center /= float(p_count)
		for i in range(p_count):
			var j := (i + 1) % p_count
			_add_oriented_uv_tri(
				st,
				end_center, end_ring[i], end_ring[j],
				Vector2(0.0, 0.0), Vector2(0.02, prof_v[i]), Vector2(0.02, prof_v[i + 1]),
				chute_dir
			)

	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = "RoundedJawArcs"
	mi.mesh = st.commit()
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_pockets(
	pockets: Array,
	hx: float,
	hz: float,
	dark_mat: Material,
	leather_cream_mat: Material,
	net_mat: Material
) -> void:
	var outer_x := hx + RAIL_BACK_DEPTH - RAIL_TUCK + FRAME_EXTRA_WIDTH
	var outer_z := hz + RAIL_BACK_DEPTH - RAIL_TUCK + FRAME_EXTRA_WIDTH
	var leather_st := SurfaceTool.new()
	leather_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var net_st := SurfaceTool.new()
	net_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var wells_root := Node3D.new()
	wells_root.name = "PocketWells"
	add_child(wells_root)

	for p_var in pockets:
		if not (p_var is Dictionary):
			continue
		var p := p_var as Dictionary
		var pid := int(p.get("id", 0))
		var kind := str(p.get("kind", "corner"))
		var c_arr: Array = p.get("center", [0.0, 0.0])
		var px := float(c_arr[0])
		var pz := float(c_arr[1])
		var r_drop := float(p.get("drop_radius", 0.054))

		# 1. Dark recessed shadow well behind the white woven cotton net.
		var well := CylinderMesh.new()
		well.top_radius = r_drop + 0.011
		well.bottom_radius = r_drop * 0.78
		well.height = 0.155
		well.radial_segments = 32
		well.cap_top = false
		well.cap_bottom = true
		var well_mi := MeshInstance3D.new()
		well_mi.name = "PocketWell_%d" % pid
		well_mi.mesh = well
		well_mi.position = Vector3(px, -0.090, pz)
		well_mi.material_override = dark_mat
		well_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wells_root.add_child(well_mi)

		# Solid dark circular bottom chute disc at bottom of net.
		var cap := CylinderMesh.new()
		cap.top_radius = r_drop * 0.80
		cap.bottom_radius = r_drop * 0.80
		cap.height = 0.008
		cap.radial_segments = 24
		var cap_mi := MeshInstance3D.new()
		cap_mi.mesh = cap
		cap_mi.position = Vector3(px, -0.163, pz)
		cap_mi.material_override = dark_mat
		cap_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		wells_root.add_child(cap_mi)

		# 2. Visible white woven diamond-mesh cotton pocket net funnel.
		_add_pocket_net_funnel(net_st, Vector2(px, pz), r_drop)

		# 3. Authentic U-shaped cream leather horseshoe casting (OUTER BACK ONLY — zero front obstruction!).
		var out_dir: Vector2
		var half_span: float
		var r_out: float
		if kind == "side":
			out_dir = Vector2(0.0, signf(pz))
			half_span = deg_to_rad(92.0)
			r_out = r_drop + 0.036
			_add_leather_horseshoe(leather_st, Vector2(px, pz), out_dir, half_span, r_drop * 0.98, r_out, false, 0.0, 0.0)
		else:
			out_dir = Vector2(signf(px), signf(pz)).normalized()
			half_span = deg_to_rad(96.0)
			r_out = maxf(outer_x - absf(px), outer_z - absf(pz)) + 0.002
			_add_leather_horseshoe(leather_st, Vector2(px, pz), out_dir, half_span, r_drop * 0.98, r_out, true, outer_x + 0.002, outer_z + 0.002)

	leather_st.generate_normals()
	leather_st.generate_tangents()
	var leather_mi := MeshInstance3D.new()
	leather_mi.name = "LeatherCastings"
	leather_mi.mesh = leather_st.commit()
	leather_mi.material_override = leather_cream_mat
	leather_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(leather_mi)

	var net_mi := MeshInstance3D.new()
	net_mi.name = "PocketNets"
	net_mi.mesh = net_st.commit()
	net_mi.material_override = net_mat
	net_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(net_mi)


func _add_leather_horseshoe(
	st: SurfaceTool,
	center: Vector2,
	out_dir: Vector2,
	half_span: float,
	r_in: float,
	r_out: float,
	is_corner: bool,
	outer_x_abs: float,
	outer_z_abs: float
) -> void:
	# Plump padded Xingpai cream leather horseshoe top + stitched seam groove + hanging leather boot skirt.
	# Normalized profile: (t_radial in [0..1] from inner to outer, y, extra_offset_m).
	var profile: Array[Vector3] = [
		Vector3(0.0,  -0.024, -0.001), # 0: inner well lining bottom
		Vector3(0.0,   0.012,  0.000), # 1: inner vertical wall
		Vector3(0.0,   0.040,  0.001), # 2: inner upper curve start
		Vector3(0.0,   0.050,  0.006), # 3: inner top crown
		Vector3(0.46,  0.053,  0.000), # 4: padded top crest (proud of wood rail)
		Vector3(1.0,   0.050, -0.008), # 5: outer top crown
		Vector3(1.0,   0.040,  0.000), # 6: outer upper lip
		Vector3(1.0,   0.010,  0.002), # 7: plump rim bottom
		Vector3(1.0,   0.002, -0.003), # 8: stitched welt groove
		Vector3(1.0,  -0.005,  0.001), # 9: skirt flare top
		Vector3(1.0,  -0.050, -0.002), # 10: hanging leather boot skirt bottom
		Vector3(1.0,  -0.050, -0.008), # 11: skirt inner return bottom
		Vector3(1.0,  -0.012, -0.008), # 12: skirt inner backing
	]

	var arc_steps := 28
	var base_ang := atan2(out_dir.y, out_dir.x)
	var rings: Array = []
	var ring_centers: Array[Vector3] = []
	var p_count := profile.size()

	# For corner pockets, extend outer tangent points cleanly to meet both straight mahogany rail ends
	# (exact radius = outer_x - px = outer_z - pz is tangent to both outer wood faces!).
	var sx := signf(out_dir.x)
	var sz := signf(out_dir.y)
	var corner_short_end := Vector2(sx * outer_x_abs, sz * (absf(center.y) - 0.052))
	var corner_long_end := Vector2(sx * (absf(center.x) - 0.052), sz * outer_z_abs)
	var tan_short := Vector2(sx * outer_x_abs, center.y)
	var tan_long := Vector2(center.x, sz * outer_z_abs)
	var ang_tan_short := atan2(tan_short.y - center.y, tan_short.x - center.x)
	var ang_tan_long := atan2(tan_long.y - center.y, tan_long.x - center.x)
	var d_tan_short := wrapf(ang_tan_short - base_ang, -PI, PI)
	var d_tan_long := wrapf(ang_tan_long - base_ang, -PI, PI)
	var short_at_neg := (d_tan_short < d_tan_long)

	for step in range(arc_steps + 1):
		var frac := float(step) / float(arc_steps)
		var d_ang := lerpf(-half_span, half_span, frac)
		var ang := base_ang + d_ang
		var radial2 := Vector2(cos(ang), sin(ang))
		var p_in := center + radial2 * r_in
		var p_out: Vector2
		if is_corner:
			if short_at_neg:
				if d_ang < d_tan_short:
					var t_s := clampf((d_tan_short - d_ang) / maxf(d_tan_short - (-half_span), 0.01), 0.0, 1.0)
					p_out = tan_short.lerp(corner_short_end, t_s)
				elif d_ang > d_tan_long:
					var t_l := clampf((d_ang - d_tan_long) / maxf(half_span - d_tan_long, 0.01), 0.0, 1.0)
					p_out = tan_long.lerp(corner_long_end, t_l)
				else:
					p_out = center + radial2 * r_out
			else:
				if d_ang < d_tan_long:
					var t_l := clampf((d_tan_long - d_ang) / maxf(d_tan_long - (-half_span), 0.01), 0.0, 1.0)
					p_out = tan_long.lerp(corner_long_end, t_l)
				elif d_ang > d_tan_short:
					var t_s := clampf((d_ang - d_tan_short) / maxf(half_span - d_tan_short, 0.01), 0.0, 1.0)
					p_out = tan_short.lerp(corner_short_end, t_s)
				else:
					p_out = center + radial2 * r_out
		else:
			p_out = center + radial2 * r_out

		var out_n2 := (p_out - p_in).normalized()
		var ring: Array[Vector3] = []
		var rc := Vector3.ZERO
		for pt in profile:
			var xz := p_in.lerp(p_out, pt.x) + out_n2 * pt.z
			var v := Vector3(xz.x, pt.y, xz.y)
			ring.append(v)
			rc += v
		rings.append(ring)
		ring_centers.append(rc / float(p_count))

	# Compute smooth arc-length UVs along the horseshoe sweep (u) and padded profile (v)
	# so pebbled cowhide leather grain wraps cleanly with zero stretching.
	var arc_u: Array[float] = [0.0]
	var u_acc := 0.0
	for step in range(arc_steps):
		u_acc += (rings[step][4] as Vector3).distance_to(rings[step + 1][4] as Vector3)
		arc_u.append(u_acc * 1.45)

	var prof_v: Array[float] = [0.0]
	var v_acc := 0.0
	var ref_ring: Array[Vector3] = rings[arc_steps / 2]
	for i in range(p_count):
		var j := (i + 1) % p_count
		v_acc += ref_ring[i].distance_to(ref_ring[j])
		prof_v.append(v_acc * 1.45)

	for step in range(arc_steps):
		var r0: Array[Vector3] = rings[step]
		var r1: Array[Vector3] = rings[step + 1]
		var mid_c := 0.5 * (ring_centers[step] + ring_centers[step + 1])
		var u0 := arc_u[step]
		var u1 := arc_u[step + 1]
		for i in range(p_count):
			var j := (i + 1) % p_count
			var mid_f := 0.25 * (r0[i] + r1[i] + r1[j] + r0[j])
			var out_n := (mid_f - mid_c).normalized()
			var vi := prof_v[i]
			var vj := prof_v[i + 1]
			_add_oriented_uv_quad(
				st,
				r0[i], r0[j], r1[j], r1[i],
				Vector2(u0, vi), Vector2(u0, vj), Vector2(u1, vj), Vector2(u1, vi),
				out_n
			)

	# Cap both horseshoe arm ends cleanly with valid UVs so no hollow backfaces ever show.
	var ang_start := base_ang - half_span
	var cap_n_start := Vector3(sin(ang_start), 0.0, -cos(ang_start)).normalized()
	var r_start: Array[Vector3] = rings[0]
	var c_start := ring_centers[0]
	for i in range(p_count):
		var j := (i + 1) % p_count
		_add_oriented_uv_tri(
			st,
			c_start, r_start[i], r_start[j],
			Vector2(0.0, 0.5),
			Vector2(0.12, prof_v[i]),
			Vector2(0.12, prof_v[i + 1]),
			cap_n_start
		)

	var ang_end := base_ang + half_span
	var cap_n_end := Vector3(-sin(ang_end), 0.0, cos(ang_end)).normalized()
	var r_end: Array[Vector3] = rings[arc_steps]
	var c_end := ring_centers[arc_steps]
	var u_last := arc_u[arc_steps]
	for i in range(p_count):
		var j := (i + 1) % p_count
		_add_oriented_uv_tri(
			st,
			c_end, r_end[i], r_end[j],
			Vector2(u_last, 0.5),
			Vector2(u_last - 0.12, prof_v[i]),
			Vector2(u_last - 0.12, prof_v[i + 1]),
			cap_n_end
		)


func _add_pocket_net_funnel(st: SurfaceTool, center: Vector2, r_drop: float) -> void:
	var segs := 32
	var rows := 12
	var r_top := r_drop * 0.96
	var r_bot := 0.029
	var y_top := -0.010
	var y_bot := -0.148

	for row in range(rows):
		var t0 := float(row) / float(rows)
		var t1 := float(row + 1) / float(rows)
		var y0 := lerpf(y_top, y_bot, t0)
		var y1 := lerpf(y_top, y_bot, t1)
		var r0 := lerpf(r_top, r_bot, pow(t0, 0.85))
		var r1 := lerpf(r_top, r_bot, pow(t1, 0.85))
		for s in range(segs):
			var u0 := float(s) / float(segs)
			var u1 := float(s + 1) / float(segs)
			var a0 := u0 * TAU
			var a1 := u1 * TAU
			var d0 := Vector2(cos(a0), sin(a0))
			var d1 := Vector2(cos(a1), sin(a1))
			var v00 := Vector3(center.x + d0.x * r0, y0, center.y + d0.y * r0)
			var v10 := Vector3(center.x + d1.x * r0, y0, center.y + d1.y * r0)
			var v11 := Vector3(center.x + d1.x * r1, y1, center.y + d1.y * r1)
			var v01 := Vector3(center.x + d0.x * r1, y1, center.y + d0.y * r1)
			var in_n := Vector3(-(d0.x + d1.x) * 0.5, 0.25, -(d0.y + d1.y) * 0.5).normalized()

			st.set_normal(in_n)
			st.set_uv(Vector2(u0, t0))
			st.add_vertex(v00)
			st.set_normal(in_n)
			st.set_uv(Vector2(u1, t0))
			st.add_vertex(v10)
			st.set_normal(in_n)
			st.set_uv(Vector2(u1, t1))
			st.add_vertex(v11)

			st.set_normal(in_n)
			st.set_uv(Vector2(u0, t0))
			st.add_vertex(v00)
			st.set_normal(in_n)
			st.set_uv(Vector2(u1, t1))
			st.add_vertex(v11)
			st.set_normal(in_n)
			st.set_uv(Vector2(u0, t1))
			st.add_vertex(v01)


func _build_outer_frame_and_rails(
	hx: float,
	hz: float,
	wood_mat: Material,
	apron_light_mat: Material,
	apron_dark_mat: Material,
	chrome_mat: Material,
	sight_mat: Material
) -> void:
	var inner_x := hx + RAIL_BACK_DEPTH - RAIL_TUCK
	var inner_z := hz + RAIL_BACK_DEPTH - RAIL_TUCK
	var rail_w := FRAME_EXTRA_WIDTH
	var outer_x := inner_x + rail_w
	var outer_z := inner_z + rail_w
	var top_h := 0.046

	# Clean mahogany top-rail beams with flush ends tucked seamlessly into the cream leather horseshoes.
	# No square CornerCap boxes!
	var long_gap_half := 0.062
	var corner_long_end_x := hx - 0.020
	var long_seg_len := corner_long_end_x - long_gap_half
	var long_cx := long_gap_half + long_seg_len * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_chamfered_rail_beam(
				"WoodRailLong_%d_%d" % [int(sx), int(sz)],
				long_seg_len,
				rail_w,
				top_h,
				Vector3(sx * long_cx, 0.0, sz * (inner_z + rail_w * 0.5)),
				true,
				sz,
				wood_mat
			)

	var corner_short_end_z := hz - 0.020
	var short_len := corner_short_end_z * 2.0
	for sx in [-1.0, 1.0]:
		_add_chamfered_rail_beam(
			"WoodRailShort_%d" % int(sx),
			short_len,
			rail_w,
			top_h,
			Vector3(sx * (inner_x + rail_w * 0.5), 0.0, 0.0),
			false,
			sx,
			wood_mat
		)

	# Modern Xingpai light brushed apron panels split around the 6 pockets so pocket wells remain hollow.
	var apron_inset := 0.018
	var apron_t := 0.036
	var apron_y := -APRON_HEIGHT * 0.5 + 0.002
	var ax := outer_x - apron_inset
	var az := outer_z - apron_inset

	var long_apron_start := 0.088
	var long_apron_end := hx - 0.045
	var long_apron_len := long_apron_end - long_apron_start
	var long_apron_cx := long_apron_start + long_apron_len * 0.5
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			_add_box(
				"ApronLong_%d_%d" % [int(sx), int(sz)],
				Vector3(long_apron_len, APRON_HEIGHT * 0.72, apron_t),
				Vector3(sx * long_apron_cx, -APRON_HEIGHT * 0.36, sz * (az - apron_t * 0.5)),
				apron_light_mat
			)
			# Lower satin-chrome accent strip running beneath the apron panel.
			_add_box(
				"ChromeTrimLong_%d_%d" % [int(sx), int(sz)],
				Vector3(long_apron_len, 0.016, apron_t + 0.008),
				Vector3(sx * long_apron_cx, -APRON_HEIGHT * 0.76, sz * (az - apron_t * 0.5)),
				chrome_mat
			)

	var short_apron_len := (hz - 0.045) * 2.0
	for sx in [-1.0, 1.0]:
		_add_box(
			"ApronShort_%d" % int(sx),
			Vector3(apron_t, APRON_HEIGHT * 0.72, short_apron_len),
			Vector3(sx * (ax - apron_t * 0.5), -APRON_HEIGHT * 0.36, 0.0),
			apron_light_mat
		)
		_add_box(
			"ChromeTrimShort_%d" % int(sx),
			Vector3(apron_t + 0.008, 0.016, short_apron_len),
			Vector3(sx * (ax - apron_t * 0.5), -APRON_HEIGHT * 0.76, 0.0),
			chrome_mat
		)

	# Solid recessed under-slate cabinet strictly inside pocket wells so all 6 pockets drop freely.
	_add_box(
		"TableUnderFloor",
		Vector3((hx - 0.04) * 2.0, 0.028, (hz - 0.04) * 2.0),
		Vector3(0.0, apron_y - 0.045, 0.0),
		apron_dark_mat
	)

	# Subtle chrome tubular ball-return guide rails beneath the apron (inspired by Xingpai photo 1).
	_build_ball_return_rails(hx, hz, ax, az, chrome_mat)

	# Pearl aiming diamonds flush on the top mahogany rails.
	var diamond_size := Vector3(0.0105, 0.002, 0.0105)
	var sight_y := FRAME_TOP_Y + 0.0008
	var L := hx * 2.0
	var W := hz * 2.0
	for i in range(1, 8):
		if i == 4:
			continue
		var dx := -hx + (float(i) / 8.0) * L
		for sz in [-1.0, 1.0]:
			var s_mi := _add_box("SightL_%d_%d" % [i, int(sz)], diamond_size, Vector3(dx, sight_y, sz * (inner_z + rail_w * 0.5)), sight_mat)
			s_mi.rotation_degrees = Vector3(0.0, 45.0, 0.0)
	for j in range(1, 4):
		var dz := -hz + (float(j) / 4.0) * W
		for sx in [-1.0, 1.0]:
			var s_mi := _add_box("SightS_%d_%d" % [j, int(sx)], diamond_size, Vector3(sx * (inner_x + rail_w * 0.5), sight_y, dz), sight_mat)
			s_mi.rotation_degrees = Vector3(0.0, 45.0, 0.0)


func _add_chamfered_rail_beam(
	node_name: String,
	beam_len: float,
	rail_w: float,
	beam_h: float,
	pos: Vector3,
	along_x: bool,
	outer_sign: float,
	mat: Material
) -> void:
	var half_l := beam_len * 0.5
	var hw := rail_w * 0.5
	var ch := 0.007
	var y_top := FRAME_TOP_Y
	var y_bot := FRAME_TOP_Y - beam_h

	# Cross-section in (outward_w, y) — chamfered sleek outer top and bottom edge.
	var prof: Array[Vector2] = [
		Vector2(-hw,       y_bot),
		Vector2(hw - ch,   y_bot),
		Vector2(hw,        y_bot + ch),
		Vector2(hw,        y_top - ch),
		Vector2(hw - ch,   y_top),
		Vector2(-hw,       y_top),
	]

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r0: Array[Vector3] = []
	var r1: Array[Vector3] = []
	var center_0 := Vector3.ZERO
	var center_1 := Vector3.ZERO
	for pt in prof:
		var w_off := pt.x * outer_sign
		var v0 := Vector3(-half_l, pt.y, w_off) if along_x else Vector3(w_off, pt.y, -half_l)
		var v1 := Vector3(half_l, pt.y, w_off) if along_x else Vector3(w_off, pt.y, half_l)
		r0.append(v0)
		r1.append(v1)
		center_0 += v0
		center_1 += v1
	var p_count := prof.size()
	center_0 /= float(p_count)
	center_1 /= float(p_count)
	var mid_c := 0.5 * (center_0 + center_1)

	for i in range(p_count):
		var j := (i + 1) % p_count
		var mid_f := 0.25 * (r0[i] + r1[i] + r1[j] + r0[j])
		var out_n := (mid_f - mid_c).normalized()
		var v_i := float(i) / float(p_count)
		var v_j := float(i + 1) / float(p_count)
		var uv_0i := Vector2(0.0, v_i)
		var uv_1i := Vector2(beam_len, v_i)
		var uv_1j := Vector2(beam_len, v_j)
		var uv_0j := Vector2(0.0, v_j)
		_add_oriented_uv_quad(st, r0[i], r1[i], r1[j], r0[j], uv_0i, uv_1i, uv_1j, uv_0j, out_n)

	var end_n0 := Vector3(-1.0, 0.0, 0.0) if along_x else Vector3(0.0, 0.0, -1.0)
	var end_n1 := -end_n0
	for i in range(p_count):
		var j := (i + 1) % p_count
		var uv_c := Vector2(0.5, 0.5)
		var uv_i := Vector2(prof[i].x / maxf(rail_w, 0.01) + 0.5, prof[i].y / maxf(beam_h, 0.01) + 0.5)
		var uv_j := Vector2(prof[j].x / maxf(rail_w, 0.01) + 0.5, prof[j].y / maxf(beam_h, 0.01) + 0.5)
		_add_oriented_uv_tri(st, center_0, r0[i], r0[j], uv_c, uv_i, uv_j, end_n0)
		_add_oriented_uv_tri(st, center_1, r1[i], r1[j], uv_c, uv_i, uv_j, end_n1)

	st.generate_normals()
	st.generate_tangents()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)


func _build_ball_return_rails(hx: float, hz: float, ax: float, az: float, chrome_mat: Material) -> void:
	var rail_root := Node3D.new()
	rail_root.name = "BallReturnRails"
	add_child(rail_root)

	var tube_r := 0.007
	var rail_ys := [-0.156, -0.188]
	for ry in rail_ys:
		# Pair of straight long chrome tubes beneath both long aprons.
		for sz in [-1.0, 1.0]:
			var cyl := CylinderMesh.new()
			cyl.top_radius = tube_r
			cyl.bottom_radius = tube_r
			cyl.height = (hx - 0.02) * 2.0
			cyl.radial_segments = 10
			var mi := MeshInstance3D.new()
			mi.mesh = cyl
			mi.position = Vector3(0.0, ry, sz * (az - 0.028))
			mi.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			mi.material_override = chrome_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			rail_root.add_child(mi)

		# Curved corner catch cradle tubes under the 4 corner pocket exits.
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var corner_cyl := CylinderMesh.new()
				corner_cyl.top_radius = tube_r
				corner_cyl.bottom_radius = tube_r
				corner_cyl.height = 0.145
				corner_cyl.radial_segments = 10
				var c_mi := MeshInstance3D.new()
				c_mi.mesh = corner_cyl
				c_mi.position = Vector3(sx * (ax - 0.058), ry, sz * (az - 0.058))
				c_mi.rotation_degrees = Vector3(0.0, -45.0 * sx * sz, 90.0)
				c_mi.material_override = chrome_mat
				c_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				rail_root.add_child(c_mi)

		# Short-side connector tubes.
		for sx in [-1.0, 1.0]:
			var scyl := CylinderMesh.new()
			scyl.top_radius = tube_r
			scyl.bottom_radius = tube_r
			scyl.height = (hz - 0.02) * 2.0
			scyl.radial_segments = 10
			var smi := MeshInstance3D.new()
			smi.mesh = scyl
			smi.position = Vector3(sx * (ax - 0.028), ry, 0.0)
			smi.rotation_degrees = Vector3(90.0, 0.0, 0.0)
			smi.material_override = chrome_mat
			smi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			rail_root.add_child(smi)


func _build_legs(hx: float, hz: float, apron_light_mat: Material, chrome_mat: Material, wood_mat: Material) -> void:
	var leg_h := absf(FLOOR_Y) - APRON_HEIGHT * 0.80
	var leg_y := -APRON_HEIGHT * 0.80 - leg_h * 0.5
	var lx := hx - 0.16
	var lz := hz - 0.12

	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.082
			cyl.bottom_radius = 0.068
			cyl.height = leg_h
			cyl.radial_segments = 24
			var leg_mi := MeshInstance3D.new()
			leg_mi.name = "Leg_%d_%d" % [int(sx), int(sz)]
			leg_mi.mesh = cyl
			leg_mi.position = Vector3(sx * lx, leg_y, sz * lz)
			leg_mi.material_override = apron_light_mat
			leg_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(leg_mi)

			# Upper mahogany collar band.
			var collar := CylinderMesh.new()
			collar.top_radius = 0.090
			collar.bottom_radius = 0.086
			collar.height = 0.060
			collar.radial_segments = 24
			var collar_mi := MeshInstance3D.new()
			collar_mi.mesh = collar
			collar_mi.position = Vector3(sx * lx, -APRON_HEIGHT * 0.85, sz * lz)
			collar_mi.material_override = wood_mat
			collar_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(collar_mi)

			# Chrome leveling foot disc.
			var foot := CylinderMesh.new()
			foot.top_radius = 0.080
			foot.bottom_radius = 0.092
			foot.height = 0.042
			foot.radial_segments = 24
			var foot_mi := MeshInstance3D.new()
			foot_mi.mesh = foot
			foot_mi.position = Vector3(sx * lx, FLOOR_Y + 0.021, sz * lz)
			foot_mi.material_override = chrome_mat
			foot_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(foot_mi)


func _build_room_environment(_hx: float, _hz: float, wood_mat: Material) -> void:
	# Architectural dark charcoal-slate billiard lounge floor with baked tiled carpet PBR maps.
	var floor_mesh := PlaneMesh.new()
	floor_mesh.size = Vector2(18.0, 18.0)
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(1.0, 1.0, 1.0)
	floor_mat.albedo_texture = load(TABLE_TEX_DIR + "carpet_albedo.png")
	floor_mat.normal_enabled = true
	floor_mat.normal_texture = load(TABLE_TEX_DIR + "carpet_normal.png")
	floor_mat.normal_scale = 0.45
	floor_mat.uv1_scale = Vector3(16.0, 16.0, 1.0)
	floor_mat.roughness = 0.88
	floor_mat.metallic = 0.0
	var floor_mi := MeshInstance3D.new()
	floor_mi.name = "RoomFloor"
	floor_mi.mesh = floor_mesh
	floor_mi.position = Vector3(0.0, FLOOR_Y, 0.0)
	floor_mi.material_override = floor_mat
	floor_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(floor_mi)

	# Modern architectural billiard lounge enclosure well outside normal camera orbit range.
	# Single-sided inward-facing wall & ceiling planes enclose reflections and atmosphere
	# while staying transparent from outside if the user zooms way out in top-down/orbit.
	var lounge := Node3D.new()
	lounge.name = "LoungeEnclosure"
	add_child(lounge)

	var room_hx := 5.4
	var room_hz := 4.4
	var ceil_y := 3.2
	var wall_h := ceil_y - FLOOR_Y
	var wall_cy := (ceil_y + FLOOR_Y) * 0.5

	var wall_mat := _make_standard_material(Color(0.075, 0.085, 0.102), 0.86, 0.04, 0.0)
	var ceil_mat := _make_standard_material(Color(0.048, 0.054, 0.066), 0.92, 0.02, 0.0)
	var cove_mat := _make_standard_material(Color(0.042, 0.046, 0.052), 0.42, 0.65, 0.08)

	var led_mat := StandardMaterial3D.new()
	led_mat.albedo_color = Color(1.0, 0.86, 0.64)
	led_mat.emission_enabled = true
	led_mat.emission = Color(1.0, 0.82, 0.58)
	led_mat.emission_energy_multiplier = 1.6
	led_mat.roughness = 0.25

	# Ceiling (faces -Y).
	var ceil_pm := PlaneMesh.new()
	ceil_pm.size = Vector2(room_hx * 2.0, room_hz * 2.0)
	var ceil_mi := MeshInstance3D.new()
	ceil_mi.name = "LoungeCeiling"
	ceil_mi.mesh = ceil_pm
	ceil_mi.position = Vector3(0.0, ceil_y, 0.0)
	ceil_mi.rotation_degrees = Vector3(180.0, 0.0, 0.0)
	ceil_mi.material_override = ceil_mat
	ceil_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lounge.add_child(ceil_mi)

	# 4 inward-facing perimeter walls.
	var wall_specs := [
		["WallNorth", Vector2(room_hx * 2.0, wall_h), Vector3(0.0, wall_cy, -room_hz), Vector3(90.0, 0.0, 0.0)],
		["WallSouth", Vector2(room_hx * 2.0, wall_h), Vector3(0.0, wall_cy, room_hz), Vector3(-90.0, 0.0, 0.0)],
		["WallWest", Vector2(wall_h, room_hz * 2.0), Vector3(-room_hx, wall_cy, 0.0), Vector3(0.0, 0.0, -90.0)],
		["WallEast", Vector2(wall_h, room_hz * 2.0), Vector3(room_hx, wall_cy, 0.0), Vector3(0.0, 0.0, 90.0)],
	]
	for ws in wall_specs:
		var pm := PlaneMesh.new()
		pm.size = ws[1] as Vector2
		var wmi := MeshInstance3D.new()
		wmi.name = str(ws[0])
		wmi.mesh = pm
		wmi.position = ws[2] as Vector3
		wmi.rotation_degrees = ws[3] as Vector3
		wmi.material_override = wall_mat
		wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lounge.add_child(wmi)

	# Warm mahogany wainscot paneling & architectural chair-rail molding around perimeter.
	var wain_h := 0.88
	var wain_y := FLOOR_Y + wain_h * 0.5
	var trim_y := FLOOR_Y + wain_h + 0.028
	var sconce_y := 1.58

	for sz_v in [-1.0, 1.0]:
		var sz := float(sz_v)
		var wz := sz * (room_hz - 0.025)
		_add_lounge_box(lounge, "WainscotZ_%d" % int(sz), Vector3(room_hx * 2.0 - 0.04, wain_h, 0.032), Vector3(0.0, wain_y, wz), wood_mat)
		_add_lounge_box(lounge, "ChairRailZ_%d" % int(sz), Vector3(room_hx * 2.0 - 0.04, 0.056, 0.058), Vector3(0.0, trim_y, sz * (room_hz - 0.036)), wood_mat)
		# Indirect warm linear LED wall sconce bar + sleek dark architectural baffle.
		for sx_sv in [-2.6, 0.0, 2.6]:
			var sx_s := float(sx_sv)
			_add_lounge_box(lounge, "SconceCoveZ_%d_%d" % [int(sz), int(sx_s * 10)], Vector3(1.65, 0.068, 0.042), Vector3(sx_s, sconce_y, sz * (room_hz - 0.03)), cove_mat)
			_add_lounge_box(lounge, "SconceLedZ_%d_%d" % [int(sz), int(sx_s * 10)], Vector3(1.56, 0.026, 0.026), Vector3(sx_s, sconce_y + 0.042, sz * (room_hz - 0.024)), led_mat)

	for sx_v in [-1.0, 1.0]:
		var sx := float(sx_v)
		var wx := sx * (room_hx - 0.025)
		_add_lounge_box(lounge, "WainscotX_%d" % int(sx), Vector3(0.032, wain_h, room_hz * 2.0 - 0.04), Vector3(wx, wain_y, 0.0), wood_mat)
		_add_lounge_box(lounge, "ChairRailX_%d" % int(sx), Vector3(0.058, 0.056, room_hz * 2.0 - 0.04), Vector3(sx * (room_hx - 0.036), trim_y, 0.0), wood_mat)
		for sz_sv in [-1.85, 1.85]:
			var sz_s := float(sz_sv)
			_add_lounge_box(lounge, "SconceCoveX_%d_%d" % [int(sx), int(sz_s * 10)], Vector3(0.042, 0.068, 1.75), Vector3(sx * (room_hx - 0.03), sconce_y, sz_s), cove_mat)
			_add_lounge_box(lounge, "SconceLedX_%d_%d" % [int(sx), int(sz_s * 10)], Vector3(0.026, 0.026, 1.66), Vector3(sx * (room_hx - 0.024), sconce_y + 0.042, sz_s), led_mat)


func _add_lounge_box(parent: Node3D, node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _build_overhead_canopy(hx: float, _hz: float) -> void:
	var canopy_y := 1.48
	var shade_mat := _make_standard_material(Color(0.06, 0.07, 0.08), 0.35, 0.75, 0.1)
	var glow_mat := StandardMaterial3D.new()
	glow_mat.albedo_color = Color(1.0, 0.97, 0.92)
	glow_mat.emission_enabled = true
	glow_mat.emission = Color(1.0, 0.96, 0.88)
	glow_mat.emission_energy_multiplier = 4.2

	_canopy_root = Node3D.new()
	_canopy_root.name = "OverheadCanopy"
	_canopy_root.position = Vector3(0.0, canopy_y, 0.0)
	add_child(_canopy_root)

	var body := BoxMesh.new()
	body.size = Vector3(hx * 1.42, 0.065, 0.38)
	var body_mi := MeshInstance3D.new()
	body_mi.mesh = body
	body_mi.material_override = shade_mat
	body_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_canopy_root.add_child(body_mi)

	var diffuser := BoxMesh.new()
	diffuser.size = Vector3(hx * 1.34, 0.012, 0.30)
	var diff_mi := MeshInstance3D.new()
	diff_mi.mesh = diffuser
	diff_mi.position = Vector3(0.0, -0.032, 0.0)
	diff_mi.material_override = glow_mat
	diff_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_canopy_root.add_child(diff_mi)

	for sx in [-0.62, 0.62]:
		var rod := CylinderMesh.new()
		rod.top_radius = 0.008
		rod.bottom_radius = 0.008
		rod.height = 1.72
		var rod_mi := MeshInstance3D.new()
		rod_mi.mesh = rod
		rod_mi.position = Vector3(sx, 0.88, 0.0)
		rod_mi.material_override = shade_mat
		rod_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_canopy_root.add_child(rod_mi)

	_canopy_lights.clear()
	for lx in [-0.78, 0.0, 0.78]:
		var spot := SpotLight3D.new()
		spot.name = "CanopySpot_%d" % int(round(lx * 100.0))
		spot.position = Vector3(lx, canopy_y - 0.06, 0.0)
		spot.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		spot.light_color = Color(1.0, 0.96, 0.91)
		spot.light_energy = 1.65
		spot.spot_range = 4.6
		spot.spot_angle = 62.0
		spot.spot_attenuation = 1.15
		spot.shadow_bias = 0.008
		spot.shadow_normal_bias = 1.15
		spot.shadow_blur = 1.5
		add_child(spot)
		_canopy_lights.append(spot)
	if _vr_low_spec_lighting:
		set_vr_low_spec_lighting(true)
	else:
		set_shadow_quality(_shadow_quality)


func _rebuild_reflection_probe() -> void:
	if _reflection_probe != null and is_instance_valid(_reflection_probe):
		remove_child(_reflection_probe)
		_reflection_probe.queue_free()
		_reflection_probe = null
	_build_reflection_probe()


func _build_reflection_probe() -> void:
	_reflection_probe = ReflectionProbe.new()
	_reflection_probe.name = "TableReflectionProbe"
	# Tightly enclose only the playing table & balls so the 3D coach and room walls
	# never inherit cloth-colored reflections; disable box_projection & ambient override
	# to prevent sharp triangular cloth-color blotches on the varnished rosewood rails.
	_reflection_probe.position = Vector3(0.0, 0.72, 0.0)
	_reflection_probe.size = Vector3(2.90, 1.65, 1.62)
	_reflection_probe.box_projection = false
	_reflection_probe.interior = false
	_reflection_probe.enable_shadows = false
	_reflection_probe.intensity = 0.42
	_reflection_probe.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
	_reflection_probe.update_mode = ReflectionProbe.UPDATE_ONCE
	_reflection_probe.visible = _reflection_probe_enabled
	add_child(_reflection_probe)


func _add_box(node_name: String, size: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = size
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = bm
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


func _add_up_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, uv_a: Vector2, uv_b: Vector2, uv_c: Vector2) -> void:
	# Godot front-face winding is CW from outside: (b - a).cross(c - a).y < 0 means facing +Y.
	st.set_normal(Vector3.UP)
	if (b - a).cross(c - a).y <= 0.0:
		st.set_uv(uv_a)
		st.add_vertex(a)
		st.set_uv(uv_b)
		st.add_vertex(b)
		st.set_uv(uv_c)
		st.add_vertex(c)
	else:
		st.set_uv(uv_a)
		st.add_vertex(a)
		st.set_uv(uv_c)
		st.add_vertex(c)
		st.set_uv(uv_b)
		st.add_vertex(b)


func _add_oriented_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, out_normal: Vector3) -> void:
	if (b - a).cross(c - a).dot(out_normal) <= 0.0:
		st.add_vertex(a)
		st.add_vertex(b)
		st.add_vertex(c)
	else:
		st.add_vertex(a)
		st.add_vertex(c)
		st.add_vertex(b)


func _add_oriented_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, out_normal: Vector3) -> void:
	_add_oriented_tri(st, a, b, c, out_normal)
	_add_oriented_tri(st, a, c, d, out_normal)


func _add_oriented_uv_tri(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	uv_a: Vector2,
	uv_b: Vector2,
	uv_c: Vector2,
	out_normal: Vector3
) -> void:
	if (b - a).cross(c - a).dot(out_normal) <= 0.0:
		st.set_uv(uv_a); st.add_vertex(a)
		st.set_uv(uv_b); st.add_vertex(b)
		st.set_uv(uv_c); st.add_vertex(c)
	else:
		st.set_uv(uv_a); st.add_vertex(a)
		st.set_uv(uv_c); st.add_vertex(c)
		st.set_uv(uv_b); st.add_vertex(b)


func _add_oriented_uv_quad(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	uv_a: Vector2,
	uv_b: Vector2,
	uv_c: Vector2,
	uv_d: Vector2,
	out_normal: Vector3
) -> void:
	_add_oriented_uv_tri(st, a, b, c, uv_a, uv_b, uv_c, out_normal)
	_add_oriented_uv_tri(st, a, c, d, uv_a, uv_c, uv_d, out_normal)


func _add_oriented_smooth_quad(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	na: Vector3,
	nb: Vector3,
	nc: Vector3,
	nd: Vector3
) -> void:
	var avg_n := (na + nb + nc + nd).normalized()
	if (b - a).cross(c - a).dot(avg_n) <= 0.0:
		st.set_normal(na); st.add_vertex(a)
		st.set_normal(nb); st.add_vertex(b)
		st.set_normal(nc); st.add_vertex(c)
		st.set_normal(na); st.add_vertex(a)
		st.set_normal(nc); st.add_vertex(c)
		st.set_normal(nd); st.add_vertex(d)
	else:
		st.set_normal(na); st.add_vertex(a)
		st.set_normal(nc); st.add_vertex(c)
		st.set_normal(nb); st.add_vertex(b)
		st.set_normal(na); st.add_vertex(a)
		st.set_normal(nd); st.add_vertex(d)
		st.set_normal(nc); st.add_vertex(c)
