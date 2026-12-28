class_name AimAssist
extends Node3D

## Studio 4K 3D aiming & shot-prediction overlay.
## - GEOMETRIC_PRO ("geometric_pro"): pure 2D XZ geometric ray + neutral ghost ring + 0.16m truncated stub (zero preview_shot calls).
## - SIGHT_LINE ("sight_line"): pure 2D XZ cue sight ray only (zero preview_shot calls).
## - PRO_NONE ("pro_none"): no aiming overlay (zero preview_shot calls).
## - PHYSICS_LAB ("physics_lab"): full C++ preview_shot physics trajectory & teaching aids.
## Also provides dedicated post-shot error comparison ribbon layers.

const _GeometricAim := preload("res://scripts/training/geometric_aim.gd")

const MODE_GEOMETRIC_PRO := "geometric_pro"
const MODE_SIGHT_LINE := "sight_line"
const MODE_PRO_NONE := "pro_none"
const MODE_PHYSICS_LAB := "physics_lab"

enum Level {
	GEOMETRIC_PRO = 0,
	SIGHT_LINE = 1,
	PRO_NONE = 2,
	PHYSICS_LAB = 3,
}

# Refined studio palette (high contrast on both Xingpai green and Joy blue cloth).
const COL_AIM_WHITE := Color(0.98, 0.99, 1.0, 0.94)
const COL_POCKET_MINT := Color(0.28, 1.0, 0.78, 0.96)
const COL_CONTACT_GOLD := Color(1.0, 0.80, 0.24, 0.94)
const COL_ARROW_GOLD := Color(1.0, 0.78, 0.24, 0.94)
const COL_SCRATCH_CORAL := Color(1.0, 0.28, 0.30, 0.94)
const COL_CUE_CYAN := Color(0.42, 0.86, 1.0, 0.82)
const COL_TANGENT_GOLD := Color(1.0, 0.88, 0.28, 0.80)
const COL_REF_WHITE := Color(1.0, 1.0, 1.0, 0.28)
const COL_GEO_RING := Color(0.96, 0.95, 0.90, 0.86)
const COL_GEO_KISS := Color(0.98, 0.92, 0.72, 0.92)
const COL_GEO_STUB := Color(0.98, 0.90, 0.66, 0.92)
const COL_ERR_GEO_GRAY := Color(0.76, 0.80, 0.86, 0.72)
const COL_ERR_ACTUAL_CUE := Color(0.24, 0.92, 1.0, 0.92)
const COL_ERR_ACTUAL_OBJ := Color(1.0, 0.64, 0.16, 0.94)

# Vertical offsets just above cloth (y = 0) with deterministic material render_priority.
const Y_STRAIGHT_REF := 0.0022
const Y_CUE_RUN := 0.0024
const Y_GHOST_RING := 0.0025
const Y_TANGENT := 0.0026
const Y_AIM_BEAM := 0.0028
const Y_OBJ_ARROW := 0.0030
const Y_POCKET_RING := 0.0032
const Y_KISS_DOT := 0.0034
const Y_ERR_GEO := 0.0036
const Y_ERR_CUE := 0.0038
const Y_ERR_OBJ := 0.0040

const _AIM_LAYER_KEYS := [
	"straight_ref",
	"cue_run",
	"landing_ring",
	"tangent",
	"ghost_ring",
	"aim_beam",
	"obj_arrow",
	"obj_head",
	"pocket_ring",
	"kiss_dot",
]
const _ERROR_LAYER_KEYS := [
	"err_geo_ref",
	"err_actual_cue",
	"err_actual_obj",
]

var level: int = Level.GEOMETRIC_PRO
var _ball_radius: float = 0.028575
var _pockets_by_id: Dictionary = {} # pocket_id (int) -> {center: Vector2, drop_radius: float}

var _ribbon_shader: Shader = null
var _ghost_shader: Shader = null
var _last_preview: Dictionary = {}
var _last_geometric: Dictionary = {}

# Layer mesh instances (kept as separate ImmediateMesh nodes so each gets exact shader uniforms & render_priority).
var _layers: Dictionary = {} # key -> {inst: MeshInstance3D, mesh: ImmediateMesh, mat: ShaderMaterial}
var _ghost_mesh_inst: MeshInstance3D = null
var _ghost_mat: ShaderMaterial = null


static func is_valid_mode_id(mode_id: String) -> bool:
	return (
		mode_id == MODE_GEOMETRIC_PRO
		or mode_id == MODE_SIGHT_LINE
		or mode_id == MODE_PRO_NONE
		or mode_id == MODE_PHYSICS_LAB
	)


static func mode_to_level(mode_id: String) -> int:
	match mode_id:
		MODE_GEOMETRIC_PRO:
			return Level.GEOMETRIC_PRO
		MODE_SIGHT_LINE:
			return Level.SIGHT_LINE
		MODE_PRO_NONE:
			return Level.PRO_NONE
		MODE_PHYSICS_LAB:
			return Level.PHYSICS_LAB
		_:
			return Level.GEOMETRIC_PRO


static func level_to_mode(lvl: int) -> String:
	match lvl:
		Level.GEOMETRIC_PRO:
			return MODE_GEOMETRIC_PRO
		Level.SIGHT_LINE:
			return MODE_SIGHT_LINE
		Level.PRO_NONE:
			return MODE_PRO_NONE
		Level.PHYSICS_LAB:
			return MODE_PHYSICS_LAB
		_:
			return MODE_GEOMETRIC_PRO


static func get_mode_display_name(mode_id: String) -> String:
	match mode_id:
		MODE_GEOMETRIC_PRO:
			return "实战短线"
		MODE_SIGHT_LINE:
			return "老炮准星"
		MODE_PRO_NONE:
			return "职业盲打"
		MODE_PHYSICS_LAB:
			return "物理透视"
		_:
			return "实战短线"


static func migrate_legacy_level(raw: Variant, allow_physics_lab: bool = false) -> String:
	if raw is String:
		var s := (raw as String).strip_edges().to_lower()
		match s:
			MODE_GEOMETRIC_PRO, "clean_pro":
				return MODE_GEOMETRIC_PRO
			MODE_SIGHT_LINE, "basic":
				return MODE_SIGHT_LINE
			MODE_PRO_NONE, "off":
				return MODE_PRO_NONE
			MODE_PHYSICS_LAB, "training":
				return MODE_PHYSICS_LAB if allow_physics_lab else MODE_GEOMETRIC_PRO
			_:
				return MODE_GEOMETRIC_PRO
	if raw is int or raw is float:
		var fv := float(raw)
		if not is_finite(fv):
			return MODE_GEOMETRIC_PRO
		var iv := int(round(fv))
		match iv:
			0:
				return MODE_GEOMETRIC_PRO
			1:
				return MODE_PHYSICS_LAB if allow_physics_lab else MODE_GEOMETRIC_PRO
			2:
				return MODE_SIGHT_LINE
			3:
				return MODE_PRO_NONE
			_:
				return MODE_GEOMETRIC_PRO
	return MODE_GEOMETRIC_PRO


func setup(ball_radius: float, pockets: Array = []) -> void:
	_ball_radius = ball_radius
	_pockets_by_id.clear()
	for p_var in pockets:
		if p_var is Dictionary:
			var p := p_var as Dictionary
			var pid := int(p.get("id", _pockets_by_id.size()))
			var c_arr: Array = p.get("center", [0.0, 0.0])
			if c_arr.size() >= 2:
				_pockets_by_id[pid] = {
					"center": Vector2(float(c_arr[0]), float(c_arr[1])),
					"drop_radius": float(p.get("drop_radius", 0.054)),
				}

	for child in get_children():
		child.queue_free()
	_layers.clear()

	_ribbon_shader = load("res://shaders/aim_ribbon.gdshader")
	_ghost_shader = load("res://shaders/ghost_ball.gdshader")

	# Layer stack sorted cleanly back-to-front by render_priority.
	_create_layer("straight_ref", "AimStraightRef", 0.040, 0.45, 2.0, 0.22, 0.0, 0.18, 0, 0)
	_create_layer("cue_run", "CuePostPath", 0.044, 0.48, 2.1, 0.36, 0.0, 0.24, 0, 1)
	_create_layer("landing_ring", "CueLandingRing", 0.0, 0.52, 2.0, 0.30, 0.0, 0.22, 0, 1)
	_create_layer("tangent", "TangentLine", 0.030, 0.50, 2.0, 0.32, 0.0, 0.24, 0, 2)
	_create_layer("ghost_ring", "GhostFootprintRing", 0.0, 0.52, 2.2, 0.36, 0.0, 0.26, 0, 3)
	_create_layer("aim_beam", "PrimaryAimBeam", 0.0, 0.52, 2.3, 0.40, 0.0, 0.30, 0, 4)
	_create_layer("obj_arrow", "ObjectArrowPath", 0.0, 0.52, 2.1, 0.40, 0.0, 0.28, 0, 5)
	_create_layer("obj_head", "ObjectArrowHead", 0.0, 0.52, 2.0, 0.40, 0.0, 0.28, 2, 5)
	_create_layer("pocket_ring", "TargetPocketRing", 0.0, 0.52, 2.0, 0.34, 1.8, 0.28, 0, 6)
	_create_layer("kiss_dot", "ContactKissDot", 0.0, 0.52, 2.0, 0.46, 0.0, 0.34, 1, 7)

	# Dedicated post-shot error comparison overlay layers (never mixed into realtime aiming).
	_create_layer("err_geo_ref", "ErrorGeoRef", 0.032, 0.46, 2.0, 0.28, 0.0, 0.20, 0, 9)
	_create_layer("err_actual_cue", "ErrorActualCue", 0.0, 0.52, 2.2, 0.38, 0.0, 0.28, 0, 10)
	_create_layer("err_actual_obj", "ErrorActualObj", 0.0, 0.52, 2.2, 0.40, 0.0, 0.30, 0, 11)

	# Translucent Fresnel ghost ball sphere.
	var sphere := SphereMesh.new()
	sphere.radius = _ball_radius
	sphere.height = _ball_radius * 2.0
	sphere.radial_segments = 32
	sphere.rings = 20

	_ghost_mat = ShaderMaterial.new()
	_ghost_mat.shader = _ghost_shader
	_ghost_mat.render_priority = 8
	_ghost_mat.set_shader_parameter("rim_color", Color(0.92, 0.98, 1.0, 0.90))
	_ghost_mat.set_shader_parameter("core_alpha", 0.06)

	_ghost_mesh_inst = MeshInstance3D.new()
	_ghost_mesh_inst.name = "GhostBall"
	_ghost_mesh_inst.mesh = sphere
	_ghost_mesh_inst.material_override = _ghost_mat
	_ghost_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost_mesh_inst.visible = false
	add_child(_ghost_mesh_inst)


func _create_layer(
	key: String,
	node_name: String,
	dash_period: float,
	dash_duty: float,
	core_sharpness: float,
	edge_shadow: float,
	pulse_speed: float,
	core_boost: float,
	shape_mode: int,
	priority: int
) -> void:
	var mat := ShaderMaterial.new()
	mat.shader = _ribbon_shader
	mat.render_priority = priority
	mat.set_shader_parameter("dash_period", dash_period)
	mat.set_shader_parameter("dash_duty", dash_duty)
	mat.set_shader_parameter("core_sharpness", core_sharpness)
	mat.set_shader_parameter("edge_shadow", edge_shadow)
	mat.set_shader_parameter("pulse_speed", pulse_speed)
	mat.set_shader_parameter("core_boost", core_boost)
	mat.set_shader_parameter("shape_mode", shape_mode)

	var mesh := ImmediateMesh.new()
	var inst := MeshInstance3D.new()
	inst.name = node_name
	inst.mesh = mesh
	inst.material_override = mat
	inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(inst)

	_layers[key] = {
		"inst": inst,
		"mesh": mesh,
		"mat": mat,
	}


func get_mode_id() -> String:
	return level_to_mode(level)


func set_mode_id(mode_id: String) -> String:
	var resolved := mode_id if is_valid_mode_id(mode_id) else MODE_GEOMETRIC_PRO
	set_level(mode_to_level(resolved))
	return get_mode_id()


func cycle_level(allow_physics_lab: bool = true) -> int:
	if allow_physics_lab:
		level = (level + 1) % 4
	else:
		if level >= Level.PRO_NONE:
			level = Level.GEOMETRIC_PRO
		else:
			level += 1
	if level == Level.PRO_NONE:
		clear()
	return level


func set_level(new_level: int) -> int:
	level = clampi(new_level, 0, 3)
	if level == Level.PRO_NONE:
		clear()
	return level


func get_level_name() -> String:
	return get_mode_display_name(get_mode_id())


func shows_spin_arrow() -> bool:
	return level == Level.PHYSICS_LAB


func uses_physics_preview() -> bool:
	return level == Level.PHYSICS_LAB


func get_last_preview() -> Dictionary:
	return _last_preview


func get_last_geometric() -> Dictionary:
	return _last_geometric


func get_stub_hidden_reason_text() -> String:
	if level != Level.GEOMETRIC_PRO:
		return ""
	if not bool(_last_geometric.get("has_ball_hit", false)):
		return ""
	if bool(_last_geometric.get("show_target_stub", false)):
		return ""
	match str(_last_geometric.get("stub_hidden_reason", "")):
		"elevated_masse":
			return "高抬扎杆 · 球路会弯，已隐藏直线箭头"
		"thin_cut":
			return "极薄切角 · 目标箭头已渐隐"
		_:
			return ""


func get_layer_mesh(key: String) -> ImmediateMesh:
	if _layers.has(key):
		return _layers[key]["mesh"] as ImmediateMesh
	return null


func is_ghost_visible() -> bool:
	return _ghost_mesh_inst != null and _ghost_mesh_inst.visible


func clear() -> void:
	for key in _AIM_LAYER_KEYS:
		if _layers.has(key):
			var m := _layers[key]["mesh"] as ImmediateMesh
			if m != null:
				m.clear_surfaces()
	if _ghost_mesh_inst != null:
		_ghost_mesh_inst.visible = false


func clear_error_comparison() -> void:
	for key in _ERROR_LAYER_KEYS:
		if _layers.has(key):
			var m := _layers[key]["mesh"] as ImmediateMesh
			if m != null:
				m.clear_surfaces()


func render_error_comparison(analysis: Dictionary) -> void:
	if _layers.is_empty():
		return
	clear_error_comparison()
	if analysis.is_empty():
		return

	# 1. Pre-shot pure geometric reference (dashed neutral gray).
	var geo_cue_pts := _to_vec3_array_flexible(analysis.get("overlay_geo_cue_points", []))
	if geo_cue_pts.size() < 2:
		var gc: Variant = analysis.get("geometric_cue_pos", null)
		var gg: Variant = analysis.get("geometric_ghost_pos", null)
		if gc is Vector3 and gg is Vector3 and (gc as Vector3).distance_to(gg as Vector3) > 0.01:
			geo_cue_pts = [gc as Vector3, gg as Vector3]
	if geo_cue_pts.size() >= 2:
		var trimmed_geo := _trim_polyline_start(geo_cue_pts, _ball_radius * 0.95)
		if trimmed_geo.size() >= 2:
			_emit_ribbon("err_geo_ref", trimmed_geo, Y_ERR_GEO, 0.0075, COL_ERR_GEO_GRAY, 0.72, 0.56)

	# 2. Actual cue ball launch trajectory (solid bright cyan).
	var act_cue_pts := _to_vec3_array_flexible(analysis.get("overlay_actual_cue_points", []))
	if act_cue_pts.size() < 2:
		var gc2: Variant = analysis.get("geometric_cue_pos", null)
		var ld: Variant = analysis.get("initial_launch_dir", null)
		if gc2 is Vector3 and ld is Vector3 and (ld as Vector3).length_squared() > 1e-8:
			var p0 := gc2 as Vector3
			var d0 := (ld as Vector3).normalized()
			act_cue_pts = [p0, p0 + d0 * 0.65]
	if act_cue_pts.size() >= 2:
		var trimmed_act_cue := _trim_polyline_start(act_cue_pts, _ball_radius * 0.95)
		if trimmed_act_cue.size() >= 2:
			_emit_ribbon("err_actual_cue", trimmed_act_cue, Y_ERR_CUE, 0.0090, COL_ERR_ACTUAL_CUE, 0.92, 0.78)

	# 3. Actual object ball departure trajectory (solid bright orange-gold).
	var act_obj_pts := _to_vec3_array_flexible(analysis.get("overlay_actual_obj_points", []))
	if act_obj_pts.size() < 2:
		var oc: Variant = analysis.get("geometric_obj_pos", null)
		var od: Variant = analysis.get("actual_object_dir", null)
		if oc is Vector3 and od is Vector3 and (od as Vector3).length_squared() > 1e-8:
			var op0 := oc as Vector3
			var od0 := (od as Vector3).normalized()
			act_obj_pts = [op0, op0 + od0 * 0.45]
	if act_obj_pts.size() >= 2:
		var trimmed_act_obj := _trim_polyline_start(act_obj_pts, _ball_radius * 0.95)
		if trimmed_act_obj.size() >= 2:
			_emit_ribbon("err_actual_obj", trimmed_act_obj, Y_ERR_OBJ, 0.0095, COL_ERR_ACTUAL_OBJ, 0.94, 0.76)


func update_overlay(cue_pos: Vector3, aim_yaw: float, bridge: SimBridge, state: Dictionary, shot_input: Dictionary) -> void:
	if _layers.is_empty():
		return
	clear()

	if level == Level.PRO_NONE:
		_last_preview = {}
		_last_geometric = {}
		return

	var aim_dir := Vector3(cos(aim_yaw), 0.0, sin(aim_yaw))
	if aim_dir.length_squared() < 1e-6:
		aim_dir = Vector3.RIGHT
	else:
		aim_dir = aim_dir.normalized()

	# Pure geometric modes: strictly ZERO calls to bridge.preview_shot().
	if level == Level.GEOMETRIC_PRO or level == Level.SIGHT_LINE:
		_last_preview = {}
		var geom: Dictionary = bridge.get_table_geometry() if (bridge != null and bridge.is_ready()) else {}
		var elev := float(shot_input.get("elevation_deg", 0.0))
		var tip_x := float(shot_input.get("tip_x", 0.0))
		var is_auto_clear := bool(shot_input.get("is_auto_clearance", false))
		var geo: Dictionary = _GeometricAim.compute_aim(cue_pos, aim_yaw, geom, state, elev, 0.16, tip_x, is_auto_clear)
		_last_geometric = geo
		if level == Level.SIGHT_LINE:
			_render_sight_line(cue_pos, aim_dir, geo)
		else:
			_render_geometric_pro(cue_pos, aim_dir, geo)
		return

	# PHYSICS_LAB mode: full C++ physics preview with caller_tag="realtime_aim".
	_last_geometric = {}
	var preview: Dictionary = {}
	if bridge != null and bridge.is_ready() and not state.is_empty():
		preview = bridge.preview_shot(state, shot_input, 2.2, "realtime_aim")

	_last_preview = preview
	if preview.is_empty():
		_render_fallback_beam(cue_pos, aim_dir)
		return

	var is_training := true
	var cue_pts := _to_vec3_array(preview.get("cue_points", []))
	var obj_pts := _to_vec3_array(preview.get("object_points", []))
	var first_obj_id := int(preview.get("first_contact_ball_id", -1))
	var will_pocket := bool(preview.get("will_pocket_object", false))
	var will_scratch := bool(preview.get("will_scratch", false))
	var has_contact := (first_obj_id >= 0)

	var accent_col := COL_CONTACT_GOLD
	if will_scratch:
		accent_col = COL_SCRATCH_CORAL
	elif will_pocket:
		accent_col = COL_POCKET_MINT

	var ghost_pos := Vector3.ZERO
	var has_ghost := false
	if has_contact:
		var g_arr: Array = preview.get("ghost_ball_pos", [])
		if g_arr.size() == 3:
			ghost_pos = Vector3(float(g_arr[0]), _ball_radius, float(g_arr[2]))
			has_ghost = true

	# 1. Primary cue aim beam (cue front rim -> exact ghost_ball_pos, or 1st rail + 0.40m fading stub).
	if has_ghost:
		var split := _split_cue_points_at_ghost(cue_pts, ghost_pos)
		var pre_pts := _trim_polyline_start(split["pre"] as Array[Vector3], _ball_radius * 0.95)
		if pre_pts.size() >= 2:
			_emit_ribbon("aim_beam", pre_pts, Y_AIM_BEAM, 0.011, COL_AIM_WHITE, 0.94, 0.94)
		elif cue_pos.distance_to(ghost_pos) > _ball_radius * 1.05:
			var fallback_pre: Array[Vector3] = [cue_pos + aim_dir * (_ball_radius * 0.95), ghost_pos]
			_emit_ribbon("aim_beam", fallback_pre, Y_AIM_BEAM, 0.011, COL_AIM_WHITE, 0.94, 0.94)

		# 2. Fresnel ghost ball + cloth footprint ring + exact contact kiss dot.
		_ghost_mesh_inst.position = ghost_pos
		_ghost_mesh_inst.visible = true
		var rim_col := Color(accent_col.r, accent_col.g, accent_col.b, 0.92)
		_ghost_mat.set_shader_parameter("rim_color", rim_col)
		_ghost_mat.set_shader_parameter("core_alpha", 0.08 if will_scratch else 0.06)

		var ring_pts := _build_circle_points(ghost_pos.x, ghost_pos.z, _ball_radius, 48)
		_emit_ribbon("ghost_ring", ring_pts, Y_GHOST_RING, 0.0045, accent_col, 0.90, 0.90, true)

		var obj_center := _resolve_contact_object_center(obj_pts, first_obj_id, state)
		if obj_center["found"]:
			var oc := obj_center["pos"] as Vector3
			var kiss := (ghost_pos + oc) * 0.5
			_emit_quad_marker("kiss_dot", kiss, Vector3.RIGHT, Y_KISS_DOT, 0.0086, 0.0086, accent_col, 0.98)

		# 3. Target pocket highlight ring (only when pocketing object ball and not scratching).
		var target_pocket_id := -1
		if will_pocket and not will_scratch:
			target_pocket_id = _find_pocket_for_ball(preview.get("pocketed_balls", []), first_obj_id)
			if target_pocket_id >= 0 and _pockets_by_id.has(target_pocket_id):
				var pk: Dictionary = _pockets_by_id[target_pocket_id]
				var pc := pk["center"] as Vector2
				var dr := float(pk["drop_radius"])
				var pk_ring := _build_circle_points(pc.x, pc.y, dr, 56)
				_emit_ribbon("pocket_ring", pk_ring, Y_POCKET_RING, 0.011, COL_POCKET_MINT, 0.92, 0.92, true)

		# 4. Object ball trajectory arrow (trimmed cleanly past object ball rim, truncated max 1.85m / 1 rail + 0.38m).
		_render_object_arrow(obj_pts, obj_center, will_pocket, target_pocket_id)

		# 5. Cue ball post-contact position path (visually subordinate dashed sky-cyan, or coral on scratch).
		var cue_max_len := 1.55 if is_training else 0.85
		var cue_post_bounce := 0.55 if is_training else 0.32
		var post_raw := split["post"] as Array[Vector3]
		var post_res := _truncate_polyline(post_raw, cue_max_len, 1, cue_post_bounce)
		var post_pts := post_res["points"] as Array[Vector3]
		var post_len := _polyline_length_xz(post_pts)
		var cue_col := COL_SCRATCH_CORAL if will_scratch else COL_CUE_CYAN
		if post_pts.size() >= 2 and post_len > 0.012:
			_emit_ribbon("cue_run", post_pts, Y_CUE_RUN, 0.0075, cue_col, cue_col.a, 0.0)
			# Small landing ring when cue ball comes to rest inside preview length without scratching.
			if not bool(post_res["truncated"]) and not will_scratch and post_len >= 0.025:
				var end_pt := post_pts[-1]
				var land_pts := _build_circle_points(end_pt.x, end_pt.z, _ball_radius * 0.55, 32)
				_emit_ribbon("landing_ring", land_pts, Y_CUE_RUN, 0.0040, COL_CUE_CYAN, 0.68, 0.68, true)

		# 6. Physics lab extras: 90° tangent separation indicator + squirt/swerve straight reference.
		if is_training:
			var t_arr: Array = preview.get("tangent_dir", [])
			if t_arr.size() == 3:
				var tan_dir := Vector3(float(t_arr[0]), 0.0, float(t_arr[2]))
				if tan_dir.length_squared() > 1e-6:
					tan_dir = tan_dir.normalized()
					var tan_pts: Array[Vector3] = [
						ghost_pos - tan_dir * 0.10,
						ghost_pos + tan_dir * 0.26,
					]
					_emit_ribbon("tangent", tan_pts, Y_TANGENT, 0.0055, COL_TANGENT_GOLD, 0.80, 0.72)

			var tip_x := absf(float(shot_input.get("tip_x", 0.0)))
			var elev := float(shot_input.get("elevation_deg", 3.0))
			if tip_x > 0.04 or elev > 10.0:
				var straight_len := clampf((ghost_pos - cue_pos).length() + 0.08, 0.20, 2.40)
				var ref_pts: Array[Vector3] = [
					cue_pos + aim_dir * (_ball_radius * 0.95),
					cue_pos + aim_dir * straight_len,
				]
				_emit_ribbon("straight_ref", ref_pts, Y_STRAIGHT_REF, 0.0045, COL_REF_WHITE, 0.28, 0.18)
	else:
		# No object ball hit: terminate primary beam cleanly at 1st rail + short fading 0.40m stub.
		var trimmed := _trim_polyline_start(cue_pts, _ball_radius * 0.95)
		var res := _truncate_polyline(trimmed, 3.4, 1, 0.40)
		var beam_pts := res["points"] as Array[Vector3]
		var bounce_dist := float(res["bounce_dist"])
		if beam_pts.size() >= 2:
			var beam_col := COL_SCRATCH_CORAL if will_scratch else COL_AIM_WHITE
			if bounce_dist >= 0.0:
				_emit_ribbon("aim_beam", beam_pts, Y_AIM_BEAM, 0.011, beam_col, 0.94, 0.0, false, bounce_dist)
			else:
				_emit_ribbon("aim_beam", beam_pts, Y_AIM_BEAM, 0.011, beam_col, 0.94, 0.84)
		else:
			_render_fallback_beam(cue_pos, aim_dir)

		if is_training:
			var tip_x := absf(float(shot_input.get("tip_x", 0.0)))
			var elev := float(shot_input.get("elevation_deg", 3.0))
			if tip_x > 0.04 or elev > 10.0:
				var ref_pts: Array[Vector3] = [
					cue_pos + aim_dir * (_ball_radius * 0.95),
					cue_pos + aim_dir * 1.40,
				]
				_emit_ribbon("straight_ref", ref_pts, Y_STRAIGHT_REF, 0.0045, COL_REF_WHITE, 0.28, 0.18)


func _render_sight_line(cue_pos: Vector3, aim_dir: Vector3, geo: Dictionary) -> void:
	var cue_end := geo.get("cue_end_pos", cue_pos + aim_dir * 1.60) as Vector3
	var start_trim := _ball_radius * 0.95
	var seg_len := Vector2(cue_end.x - cue_pos.x, cue_end.z - cue_pos.z).length()
	if seg_len > start_trim + 0.006:
		var beam_pts: Array[Vector3] = [cue_pos + aim_dir * start_trim, cue_end]
		_emit_ribbon("aim_beam", beam_pts, Y_AIM_BEAM, 0.0105, COL_AIM_WHITE, 0.94, 0.88)


func _render_geometric_pro(cue_pos: Vector3, aim_dir: Vector3, geo: Dictionary) -> void:
	var cue_end := geo.get("cue_end_pos", cue_pos + aim_dir * 1.60) as Vector3
	var start_trim := _ball_radius * 0.95
	var seg_len := Vector2(cue_end.x - cue_pos.x, cue_end.z - cue_pos.z).length()
	if seg_len > start_trim + 0.006:
		var beam_pts: Array[Vector3] = [cue_pos + aim_dir * start_trim, cue_end]
		_emit_ribbon("aim_beam", beam_pts, Y_AIM_BEAM, 0.011, COL_AIM_WHITE, 0.94, 0.94)

	if not bool(geo.get("has_ball_hit", false)):
		return

	# Neutral white/soft-gold ghost ring & contact kiss dot (never green/red, no 3D ghost sphere).
	var ghost_pos := geo.get("ghost_pos", Vector3.ZERO) as Vector3
	var kiss_pos := geo.get("kiss_pos", Vector3.ZERO) as Vector3
	var ring_pts := _build_circle_points(ghost_pos.x, ghost_pos.z, _ball_radius, 48)
	_emit_ribbon("ghost_ring", ring_pts, Y_GHOST_RING, 0.0044, COL_GEO_RING, 0.86, 0.86, true)
	_emit_quad_marker("kiss_dot", kiss_pos, Vector3.RIGHT, Y_KISS_DOT, 0.0082, 0.0082, COL_GEO_KISS, 0.94)

	# Short truncated neutral gold-white geometric target direction stub (max 0.16m).
	if not bool(geo.get("show_target_stub", false)):
		return
	var alpha := clampf(float(geo.get("target_stub_alpha", 0.0)), 0.0, 1.0)
	if alpha <= 1e-4:
		return

	var obj_center := geo.get("obj_center", Vector3.ZERO) as Vector3
	var stub_end := geo.get("target_stub_end", Vector3.ZERO) as Vector3
	var obj_dir := geo.get("obj_dir", Vector3.ZERO) as Vector3
	if obj_dir.length_squared() < 1e-8:
		return
	obj_dir = Vector3(obj_dir.x, 0.0, obj_dir.z).normalized()

	var total_stub_len := Vector2(stub_end.x - obj_center.x, stub_end.z - obj_center.z).length()
	var vis_len := total_stub_len - start_trim
	if vis_len <= 0.006:
		return

	var stub_start := obj_center + obj_dir * start_trim
	var head_len := 0.032
	var head_w := 0.028
	var a_start := 0.92 * alpha
	var a_end := 0.62 * alpha

	if vis_len >= head_len + 0.012:
		var shaft_end := stub_end - obj_dir * (head_len * 0.36)
		var shaft_pts: Array[Vector3] = [stub_start, shaft_end]
		_emit_ribbon("obj_arrow", shaft_pts, Y_OBJ_ARROW, 0.011, COL_GEO_STUB, a_start, a_end)
		var head_center := Vector3(stub_end.x, Y_OBJ_ARROW, stub_end.z) - obj_dir * (head_len * 0.42)
		_emit_quad_marker("obj_head", head_center, obj_dir, Y_OBJ_ARROW, head_w, head_len, COL_GEO_STUB, maxf(a_end, 0.72 * alpha))
	else:
		# Clipped very close to an obstacle: draw short non-penetrating shaft only.
		var short_pts: Array[Vector3] = [stub_start, stub_end]
		_emit_ribbon("obj_arrow", short_pts, Y_OBJ_ARROW, 0.010, COL_GEO_STUB, a_start, a_end)


func _render_fallback_beam(cue_pos: Vector3, aim_dir: Vector3) -> void:
	var pts: Array[Vector3] = [
		cue_pos + aim_dir * (_ball_radius * 0.95),
		cue_pos + aim_dir * 1.60,
	]
	_emit_ribbon("aim_beam", pts, Y_AIM_BEAM, 0.011, COL_AIM_WHITE, 0.90, 0.30)


func _render_object_arrow(obj_pts: Array[Vector3], obj_center: Dictionary, will_pocket: bool, target_pocket_id: int) -> void:
	if obj_pts.size() < 2:
		return

	var work_pts: Array[Vector3] = []
	for p in obj_pts:
		work_pts.append(p)

	# Snap final tip cleanly to the pocket drop_radius rim when object ball pockets.
	if will_pocket and target_pocket_id >= 0 and _pockets_by_id.has(target_pocket_id):
		var pk: Dictionary = _pockets_by_id[target_pocket_id]
		var pc := pk["center"] as Vector2
		var dr := float(pk["drop_radius"])
		var last := Vector2(work_pts[-1].x, work_pts[-1].z)
		var to_pk := pc - last
		var dist_pk := to_pk.length()
		if dist_pk > 1e-4 and dist_pk < 0.25:
			var rim_target := pc - (to_pk / dist_pk) * (dr * 0.88)
			if to_pk.dot(rim_target - last) > 0.0:
				work_pts.append(Vector3(rim_target.x, _ball_radius, rim_target.y))

	# Trim start cleanly past object ball exit rim, then enforce max 1.85m / 1 rail + 0.38m tail.
	var trimmed := _trim_polyline_start(work_pts, _ball_radius * 0.95)
	var trunc_res := _truncate_polyline(trimmed, 1.85, 1, 0.38)
	var arrow_pts := trunc_res["points"] as Array[Vector3]
	if arrow_pts.size() < 2:
		# Very close pocketed ball: draw crisp chevron just outside the object ball rim.
		if obj_center["found"]:
			var d := Vector2(work_pts[-1].x - work_pts[0].x, work_pts[-1].z - work_pts[0].z)
			if d.length_squared() > 1e-8:
				var d3 := Vector3(d.x, 0.0, d.y).normalized()
				var tip := (obj_center["pos"] as Vector3) + d3 * (_ball_radius * 1.45)
				var col_short := COL_POCKET_MINT if will_pocket else COL_ARROW_GOLD
				_emit_quad_marker("obj_head", tip - d3 * 0.017, d3, Y_OBJ_ARROW, 0.040, 0.044, col_short, 0.96)
		return

	var obj_col := COL_POCKET_MINT if will_pocket else COL_ARROW_GOLD
	var a_start := 0.96 if will_pocket else 0.94
	var a_end := 0.96 if will_pocket else 0.50

	var last_p := arrow_pts[-1]
	var head_dir := _last_segment_dir(arrow_pts)
	var head_len := 0.044
	var head_w := 0.038

	# Shorten shaft slightly back from arrowhead tip so shaft joins smoothly inside the chevron notch.
	var shaft_pts := _trim_polyline_end(arrow_pts, head_len * 0.38)
	if shaft_pts.size() >= 2 and _polyline_length_xz(shaft_pts) > 0.008:
		_emit_ribbon("obj_arrow", shaft_pts, Y_OBJ_ARROW, 0.013, obj_col, a_start, a_end)

	# Sleek SDF chevron arrowhead aligned with final segment direction (tip lands right at last_p).
	if head_dir.length_squared() > 1e-6:
		var head_center := Vector3(last_p.x, Y_OBJ_ARROW, last_p.z) - head_dir * (head_len * 0.40)
		var head_alpha := maxf(a_end, 0.72)
		_emit_quad_marker("obj_head", head_center, head_dir, Y_OBJ_ARROW, head_w, head_len, obj_col, head_alpha)


func _resolve_contact_object_center(obj_pts: Array[Vector3], obj_id: int, state: Dictionary) -> Dictionary:
	if obj_pts.size() >= 1:
		return {"found": true, "pos": Vector3(obj_pts[0].x, _ball_radius, obj_pts[0].z)}
	for b_var in state.get("balls", []):
		if b_var is Dictionary:
			var b := b_var as Dictionary
			if int(b.get("id", -1)) == obj_id:
				var p: Array = b.get("pos", [])
				if p.size() == 3:
					return {"found": true, "pos": Vector3(float(p[0]), _ball_radius, float(p[2]))}
	return {"found": false, "pos": Vector3.ZERO}


func _find_pocket_for_ball(pocketed_raw: Variant, ball_id: int) -> int:
	if not (pocketed_raw is Array):
		return -1
	for item in pocketed_raw as Array:
		if item is Dictionary:
			var d := item as Dictionary
			if int(d.get("ball_id", -1)) == ball_id:
				return int(d.get("pocket_index", -1))
	return -1


# ---------------------------------------------------------------------------
# Path Splitting, Trimming & Truncation Helpers
# ---------------------------------------------------------------------------

func _split_cue_points_at_ghost(pts: Array[Vector3], ghost: Vector3) -> Dictionary:
	var pre: Array[Vector3] = []
	var post: Array[Vector3] = []
	if pts.is_empty():
		return {"pre": pre, "post": post}
	if pts.size() == 1:
		pre.append(pts[0])
		pre.append(ghost)
		post.append(ghost)
		return {"pre": pre, "post": post}

	var g2 := Vector2(ghost.x, ghost.z)
	var best_seg := 0
	var best_dist_sq := INF

	# Scan sequentially and lock onto the first pass through ghost_ball_pos.
	for i in range(pts.size() - 1):
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[i + 1].x, pts[i + 1].z)
		var ab := b - a
		var len_sq := ab.length_squared()
		var t := 0.0
		if len_sq > 1e-10:
			t = clampf((g2 - a).dot(ab) / len_sq, 0.0, 1.0)
		var closest := a + ab * t
		var d2 := closest.distance_squared_to(g2)
		if d2 < best_dist_sq:
			best_dist_sq = d2
			best_seg = i
			if d2 < 1e-6:
				break

	for i in range(best_seg + 1):
		pre.append(pts[i])
	if pre.is_empty() or Vector2(pre[-1].x, pre[-1].z).distance_squared_to(g2) > 1e-8:
		pre.append(ghost)
	else:
		pre[-1] = ghost

	post.append(ghost)
	for i in range(best_seg + 1, pts.size()):
		if i > best_seg + 1 or Vector2(pts[i].x, pts[i].z).distance_squared_to(g2) > 1e-8:
			post.append(pts[i])

	return {"pre": pre, "post": post}


func _trim_polyline_start(pts: Array[Vector3], trim_dist: float) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if pts.size() < 2 or trim_dist <= 1e-5:
		for p in pts:
			out.append(p)
		return out

	var remaining := trim_dist
	var started := false
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg_len := Vector2(b.x - a.x, b.z - a.z).length()
		if not started:
			if seg_len <= 1e-5:
				continue
			if seg_len > remaining:
				var frac := remaining / seg_len
				out.append(a.lerp(b, frac))
				out.append(b)
				started = true
			else:
				remaining -= seg_len
		else:
			out.append(b)
	return out


func _trim_polyline_end(pts: Array[Vector3], trim_dist: float) -> Array[Vector3]:
	if pts.size() < 2 or trim_dist <= 1e-5:
		return pts.duplicate()
	var rev: Array[Vector3] = []
	for i in range(pts.size() - 1, -1, -1):
		rev.append(pts[i])
	var trimmed_rev := _trim_polyline_start(rev, trim_dist)
	var out: Array[Vector3] = []
	for i in range(trimmed_rev.size() - 1, -1, -1):
		out.append(trimmed_rev[i])
	return out


func _truncate_polyline(pts: Array[Vector3], max_len: float, max_bounces: int, post_bounce_len: float) -> Dictionary:
	var out: Array[Vector3] = []
	if pts.is_empty():
		return {"points": out, "truncated": false, "bounce_dist": -1.0}
	out.append(pts[0])
	if pts.size() == 1 or max_len <= 1e-4:
		return {"points": out, "truncated": pts.size() > 1, "bounce_dist": -1.0}

	var acc_len := 0.0
	var prev_dir := Vector2.ZERO
	var has_prev_dir := false
	var bounce_count := 0
	var post_bounce_acc := 0.0
	var first_bounce_dist := -1.0
	var truncated := false

	for i in range(1, pts.size()):
		var a := out[-1]
		var b := pts[i]
		var seg2 := Vector2(b.x - a.x, b.z - a.z)
		var seg_len := seg2.length()
		if seg_len < 1e-4:
			continue
		var cur_dir := seg2 / seg_len

		# Detect crisp rail bounces / direction reversals over segments >= 8 mm.
		if has_prev_dir and seg_len >= 0.008:
			if prev_dir.dot(cur_dir) < 0.72:
				if bounce_count >= max_bounces:
					truncated = true
					break
				bounce_count += 1
				if first_bounce_dist < 0.0:
					first_bounce_dist = acc_len
				if post_bounce_len <= 1e-4:
					truncated = true
					break
				post_bounce_acc = 0.0

		var allow_len := max_len - acc_len
		if bounce_count > 0:
			allow_len = minf(allow_len, post_bounce_len - post_bounce_acc)

		if allow_len <= 1e-4:
			truncated = true
			break

		if seg_len > allow_len:
			var frac := allow_len / seg_len
			out.append(a.lerp(b, frac))
			acc_len += allow_len
			truncated = true
			break

		out.append(b)
		acc_len += seg_len
		if bounce_count > 0:
			post_bounce_acc += seg_len
		if seg_len >= 0.008:
			prev_dir = cur_dir
			has_prev_dir = true

	return {"points": out, "truncated": truncated, "bounce_dist": first_bounce_dist}


# ---------------------------------------------------------------------------
# Flat XZ Triangle Ribbon Mesh Builders (zero NaNs, upward +Y winding)
# ---------------------------------------------------------------------------

func _emit_ribbon(
	layer_key: String,
	raw_pts: Array[Vector3],
	y_val: float,
	width: float,
	col: Color,
	alpha_start: float,
	alpha_end: float,
	closed: bool = false,
	fade_start_dist: float = -1.0
) -> void:
	if not _layers.has(layer_key) or width <= 1e-5:
		return
	var mesh := _layers[layer_key]["mesh"] as ImmediateMesh
	if mesh == null:
		return

	# Clean degenerate points so normals/tangents never divide by zero.
	var pts: Array[Vector3] = []
	for p in raw_pts:
		if not (is_finite(p.x) and is_finite(p.z)):
			continue
		var flat := Vector3(p.x, y_val, p.z)
		if pts.is_empty() or Vector2(flat.x - pts[-1].x, flat.z - pts[-1].z).length_squared() > 1e-8:
			pts.append(flat)

	if closed and pts.size() >= 3:
		if Vector2(pts[0].x - pts[-1].x, pts[0].z - pts[-1].z).length_squared() <= 1e-8:
			pts.remove_at(pts.size() - 1)
	if pts.size() < 2 or (closed and pts.size() < 3):
		return

	var n := pts.size()
	var seg_count := n if closed else (n - 1)
	var dists: Array[float] = [0.0]
	for i in range(seg_count):
		var a := pts[i]
		var b := pts[(i + 1) % n]
		dists.append(dists[-1] + Vector2(b.x - a.x, b.z - a.z).length())

	var total_len := dists[-1]
	if total_len < 1e-4:
		return

	# Mitered XZ perpendicular normals clamped to prevent spikes on sharp rail bounces.
	var half_w := width * 0.5
	var sides: Array[Vector3] = []
	sides.resize(n)
	for i in range(n):
		var has_prev := closed or i > 0
		var has_next := closed or i < (n - 1)
		var n_prev := Vector3.ZERO
		var n_next := Vector3.ZERO
		if has_prev:
			var p_prev := pts[(i - 1 + n) % n]
			var d_prev := Vector3(pts[i].x - p_prev.x, 0.0, pts[i].z - p_prev.z)
			if d_prev.length_squared() > 1e-10:
				d_prev = d_prev.normalized()
				n_prev = Vector3(-d_prev.z, 0.0, d_prev.x)
		if has_next:
			var p_next := pts[(i + 1) % n]
			var d_next := Vector3(p_next.x - pts[i].x, 0.0, p_next.z - pts[i].z)
			if d_next.length_squared() > 1e-10:
				d_next = d_next.normalized()
				n_next = Vector3(-d_next.z, 0.0, d_next.x)

		var miter := Vector3.ZERO
		var ref_n := n_next if n_next.length_squared() > 0.5 else n_prev
		if n_prev.length_squared() > 0.5 and n_next.length_squared() > 0.5:
			miter = n_prev + n_next
			if miter.length_squared() < 1e-4:
				miter = ref_n
			else:
				miter = miter.normalized()
		else:
			miter = ref_n

		var denom := maxf(absf(miter.dot(ref_n)), 0.48)
		var scale := clampf(1.0 / denom, 1.0, 1.85)
		sides[i] = miter * (half_w * scale)

	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(seg_count):
		var idx0 := i
		var idx1 := (i + 1) % n
		var p0 := pts[idx0]
		var p1 := pts[idx1]
		var d0 := dists[i]
		var d1 := dists[i + 1]
		var v0 := d0 / total_len
		var v1 := d1 / total_len
		var a0 := _sample_ribbon_alpha(d0, total_len, alpha_start, alpha_end, fade_start_dist)
		var a1 := _sample_ribbon_alpha(d1, total_len, alpha_start, alpha_end, fade_start_dist)
		var c0 := Color(col.r, col.g, col.b, a0)
		var c1 := Color(col.r, col.g, col.b, a1)

		var l0 := p0 - sides[idx0]
		var r0 := p0 + sides[idx0]
		var l1 := p1 - sides[idx1]
		var r1 := p1 + sides[idx1]

		# Upward (+Y) winding: (L0, R0, L1), (R0, R1, L1).
		_add_ribbon_vert(mesh, l0, Vector2(0.0, v0), Vector2(d0, 0.0), c0)
		_add_ribbon_vert(mesh, r0, Vector2(1.0, v0), Vector2(d0, 0.0), c0)
		_add_ribbon_vert(mesh, l1, Vector2(0.0, v1), Vector2(d1, 0.0), c1)

		_add_ribbon_vert(mesh, r0, Vector2(1.0, v0), Vector2(d0, 0.0), c0)
		_add_ribbon_vert(mesh, r1, Vector2(1.0, v1), Vector2(d1, 0.0), c1)
		_add_ribbon_vert(mesh, l1, Vector2(0.0, v1), Vector2(d1, 0.0), c1)
	mesh.surface_end()


func _emit_quad_marker(
	layer_key: String,
	center: Vector3,
	fwd_dir: Vector3,
	y_val: float,
	width: float,
	length: float,
	col: Color,
	alpha: float
) -> void:
	if not _layers.has(layer_key) or width <= 1e-5 or length <= 1e-5:
		return
	var mesh := _layers[layer_key]["mesh"] as ImmediateMesh
	if mesh == null:
		return
	var fwd := Vector3(fwd_dir.x, 0.0, fwd_dir.z)
	if fwd.length_squared() < 1e-8 or not (is_finite(center.x) and is_finite(center.z)):
		return
	fwd = fwd.normalized()
	var right := Vector3(-fwd.z, 0.0, fwd.x)
	var c := Vector3(center.x, y_val, center.z)
	var hw := width * 0.5
	var hl := length * 0.5

	var l0 := c - right * hw - fwd * hl
	var r0 := c + right * hw - fwd * hl
	var l1 := c - right * hw + fwd * hl
	var r1 := c + right * hw + fwd * hl
	var vc := Color(col.r, col.g, col.b, alpha)

	mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	_add_ribbon_vert(mesh, l0, Vector2(0.0, 0.0), Vector2(0.0, 0.0), vc)
	_add_ribbon_vert(mesh, r0, Vector2(1.0, 0.0), Vector2(0.0, 0.0), vc)
	_add_ribbon_vert(mesh, l1, Vector2(0.0, 1.0), Vector2(length, 0.0), vc)

	_add_ribbon_vert(mesh, r0, Vector2(1.0, 0.0), Vector2(0.0, 0.0), vc)
	_add_ribbon_vert(mesh, r1, Vector2(1.0, 1.0), Vector2(length, 0.0), vc)
	_add_ribbon_vert(mesh, l1, Vector2(0.0, 1.0), Vector2(length, 0.0), vc)
	mesh.surface_end()


func _add_ribbon_vert(mesh: ImmediateMesh, pos: Vector3, uv: Vector2, uv2: Vector2, col: Color) -> void:
	mesh.surface_set_color(col)
	mesh.surface_set_uv(uv)
	mesh.surface_set_uv2(uv2)
	mesh.surface_add_vertex(pos)


func _sample_ribbon_alpha(dist: float, total_len: float, a_start: float, a_end: float, fade_start_dist: float) -> float:
	if fade_start_dist >= 0.0:
		if dist <= fade_start_dist:
			return a_start
		var span := maxf(total_len - fade_start_dist, 1e-4)
		return lerpf(a_start, a_end, clampf((dist - fade_start_dist) / span, 0.0, 1.0))
	return lerpf(a_start, a_end, clampf(dist / maxf(total_len, 1e-4), 0.0, 1.0))


func _build_circle_points(cx: float, cz: float, radius: float, segs: int) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	for i in range(segs):
		var ang := TAU * float(i) / float(segs)
		pts.append(Vector3(cx + cos(ang) * radius, 0.0, cz + sin(ang) * radius))
	return pts


func _last_segment_dir(pts: Array[Vector3]) -> Vector3:
	for i in range(pts.size() - 1, 0, -1):
		var d := Vector3(pts[i].x - pts[i - 1].x, 0.0, pts[i].z - pts[i - 1].z)
		if d.length_squared() > 1e-8:
			return d.normalized()
	return Vector3.ZERO


func _polyline_length_xz(pts: Array[Vector3]) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += Vector2(pts[i + 1].x - pts[i].x, pts[i + 1].z - pts[i].z).length()
	return total


func _to_vec3_array(raw: Variant) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not (raw is Array):
		return out
	for elem in raw as Array:
		if elem is Array and (elem as Array).size() == 3:
			var a := elem as Array
			out.append(Vector3(float(a[0]), float(a[1]), float(a[2])))
	return out


func _to_vec3_array_flexible(raw: Variant) -> Array[Vector3]:
	var out: Array[Vector3] = []
	if not (raw is Array):
		return out
	for elem in raw as Array:
		if elem is Vector3:
			out.append(elem as Vector3)
		elif elem is Array and (elem as Array).size() >= 3:
			var a := elem as Array
			out.append(Vector3(float(a[0]), float(a[1]), float(a[2])))
	return out
