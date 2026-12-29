class_name SandTableOverlay
extends Node3D

## 3D cloth-projected Target Zone + Sand-Table tactical briefing rings,
## conceptual attack arrows, and 4K screen-projected floating pill callouts.

const Y_ZONE := 0.0018
const Y_RING := 0.0020
const Y_ARROW := 0.0021

const COL_CUE := Color(0.96, 0.98, 1.0, 0.95)
const COL_TARGET := Color(1.0, 0.84, 0.28, 0.96)
const COL_HELPER := Color(1.0, 0.56, 0.16, 0.96)
const COL_OBSTACLE := Color(1.0, 0.26, 0.28, 0.96)
const COL_POCKET := Color(0.22, 0.98, 0.62, 0.96)
const COL_ZONE := Color(0.26, 0.92, 0.96, 0.96)

# Scheme B Neon Dual-Track Tactical Replay Overlay Colors
const COL_TACTICAL_ACTUAL := Color(0.109804, 0.909804, 1.0, 0.94)   # Cyber Cyan #1CE8FF
const COL_TACTICAL_IDEAL := Color(0.85098, 1.0, 0.247059, 0.96)     # Neon Lime  #D9FF3F
const TACTICAL_ACTUAL_WIDTH := 0.0115
const TACTICAL_IDEAL_WIDTH := 0.0125
const TACTICAL_RING_OUTER_MULT := 1.15
const TACTICAL_RING_INNER_MULT := 0.48

var _ball_radius: float = 0.028575
var _pockets_by_id: Dictionary = {}
var _zone_shader: Shader = null
var _ribbon_shader: Shader = null

var _zone_inst: MeshInstance3D = null
var _zone_mat: ShaderMaterial = null
var _rings_mesh: ImmediateMesh = null
var _rings_inst: MeshInstance3D = null
var _arrows_mesh: ImmediateMesh = null
var _arrows_inst: MeshInstance3D = null

# Scheme B tactical comparison layers (zero shadow, zero GPUParticles3D).
var _tactical_actual_mesh: ImmediateMesh = null
var _tactical_actual_inst: MeshInstance3D = null
var _tactical_ideal_mesh: ImmediateMesh = null
var _tactical_ideal_inst: MeshInstance3D = null
var _tactical_ring_mesh: ImmediateMesh = null
var _tactical_ring_inst: MeshInstance3D = null
var _tactical_visible: bool = false

var _briefing_active: bool = false
var _zone_visible: bool = false
var _active_markers: Dictionary = {}
var _active_camera: Camera3D = null
var _elapsed: float = 0.0

# 4K floating pill callout layer
var _callout_layer: CanvasLayer = null
var _callout_root: Control = null
var _callouts: Array[Dictionary] = [] # [{panel: PanelContainer, world_pos: Vector3, offset: Vector2}]
var _ui_font: Font = null


func setup(ball_radius: float, pockets: Array, cam: Camera3D) -> void:
	_ball_radius = ball_radius
	_active_camera = cam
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
	_callouts.clear()
	_tactical_actual_mesh = null
	_tactical_actual_inst = null
	_tactical_ideal_mesh = null
	_tactical_ideal_inst = null
	_tactical_ring_mesh = null
	_tactical_ring_inst = null
	_tactical_visible = false

	_zone_shader = load("res://shaders/target_zone.gdshader")
	_ribbon_shader = load("res://shaders/aim_ribbon.gdshader")
	_ui_font = _create_cjk_font()

	# Cloth-projected Target Zone quad.
	var quad := PlaneMesh.new()
	quad.size = Vector2(1.0, 1.0)
	_zone_mat = ShaderMaterial.new()
	_zone_mat.shader = _zone_shader
	_zone_mat.render_priority = -1
	_zone_inst = MeshInstance3D.new()
	_zone_inst.name = "TargetZoneDisc"
	_zone_inst.mesh = quad
	_zone_inst.material_override = _zone_mat
	_zone_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_zone_inst.visible = false
	add_child(_zone_inst)

	# Pulsing highlight rings (solid ribbon shader).
	var ring_mat := ShaderMaterial.new()
	ring_mat.shader = _ribbon_shader
	ring_mat.render_priority = 0
	ring_mat.set_shader_parameter("dash_period", 0.0)
	ring_mat.set_shader_parameter("core_sharpness", 2.0)
	ring_mat.set_shader_parameter("edge_shadow", 0.34)
	ring_mat.set_shader_parameter("pulse_speed", 2.2)
	ring_mat.set_shader_parameter("core_boost", 0.28)
	ring_mat.set_shader_parameter("shape_mode", 0)
	_rings_mesh = ImmediateMesh.new()
	_rings_inst = MeshInstance3D.new()
	_rings_inst.name = "SandTableRings"
	_rings_inst.mesh = _rings_mesh
	_rings_inst.material_override = ring_mat
	_rings_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_rings_inst)

	# Conceptual dashed attack line (bank / combo / target -> pocket).
	var arrow_mat := ShaderMaterial.new()
	arrow_mat.shader = _ribbon_shader
	arrow_mat.render_priority = 1
	arrow_mat.set_shader_parameter("dash_period", 0.068)
	arrow_mat.set_shader_parameter("dash_duty", 0.56)
	arrow_mat.set_shader_parameter("core_sharpness", 2.0)
	arrow_mat.set_shader_parameter("edge_shadow", 0.30)
	arrow_mat.set_shader_parameter("pulse_speed", 2.0)
	arrow_mat.set_shader_parameter("core_boost", 0.24)
	arrow_mat.set_shader_parameter("shape_mode", 0)
	_arrows_mesh = ImmediateMesh.new()
	_arrows_inst = MeshInstance3D.new()
	_arrows_inst.name = "SandTableAttackLines"
	_arrows_inst.mesh = _arrows_mesh
	_arrows_inst.material_override = arrow_mat
	_arrows_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_arrows_inst)

	# Screen-projected floating pill tags.
	_callout_layer = CanvasLayer.new()
	_callout_layer.name = "SandTableCallouts"
	_callout_layer.layer = 5
	add_child(_callout_layer)

	_callout_root = Control.new()
	_callout_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_callout_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_callout_layer.add_child(_callout_root)

	_ensure_tactical_nodes()


func configure_stage(markers: Dictionary, briefing_active: bool) -> void:
	_active_markers = markers.duplicate(true)
	_briefing_active = briefing_active
	_update_zone_mesh()
	_rebuild_briefing_geometry()
	_rebuild_callouts()
	if _callout_layer != null:
		_callout_layer.visible = briefing_active


func set_briefing_active(active: bool) -> void:
	_briefing_active = active
	if _callout_layer != null:
		_callout_layer.visible = active
	if not active:
		if _rings_mesh != null:
			_rings_mesh.clear_surfaces()
		if _arrows_mesh != null:
			_arrows_mesh.clear_surfaces()
	else:
		_rebuild_briefing_geometry()
		_rebuild_callouts()


func _exit_tree() -> void:
	clear_tactical_comparison()


func clear() -> void:
	clear_all()


func clear_all() -> void:
	_briefing_active = false
	_zone_visible = false
	_active_markers = {}
	if _zone_inst != null:
		_zone_inst.visible = false
	if _rings_mesh != null:
		_rings_mesh.clear_surfaces()
	if _arrows_mesh != null:
		_arrows_mesh.clear_surfaces()
	_clear_callouts()
	if _callout_layer != null:
		_callout_layer.visible = false
	clear_tactical_comparison()


func show_tactical_comparison(
	actual_pts: PackedVector3Array,
	ideal_pts: PackedVector3Array,
	target_pos: Vector3
) -> void:
	_ensure_tactical_nodes()
	clear_tactical_comparison()

	var clean_actual := _sanitize_packed_points(actual_pts)
	var clean_ideal := _sanitize_packed_points(ideal_pts)
	if clean_actual.size() < 2 and clean_ideal.size() < 2:
		return

	var y_tactical := _ball_radius * 0.25

	if clean_actual.size() >= 2 and _tactical_actual_mesh != null and _tactical_actual_inst != null:
		_tactical_actual_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		_append_polyline_ribbon(_tactical_actual_mesh, clean_actual, y_tactical, TACTICAL_ACTUAL_WIDTH, COL_TACTICAL_ACTUAL)
		_tactical_actual_mesh.surface_end()
		_tactical_actual_inst.visible = true

	if clean_ideal.size() >= 2 and _tactical_ideal_mesh != null and _tactical_ideal_inst != null:
		_tactical_ideal_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		_append_polyline_ribbon(_tactical_ideal_mesh, clean_ideal, y_tactical, TACTICAL_IDEAL_WIDTH, COL_TACTICAL_IDEAL)
		_tactical_ideal_mesh.surface_end()
		_tactical_ideal_inst.visible = true

	if is_finite(target_pos.x) and is_finite(target_pos.z) and _tactical_ring_mesh != null and _tactical_ring_inst != null:
		_tactical_ring_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		_append_ring(
			_tactical_ring_mesh,
			target_pos.x,
			target_pos.z,
			_ball_radius * TACTICAL_RING_OUTER_MULT,
			0.0085,
			COL_TACTICAL_IDEAL,
			y_tactical,
			44
		)
		_append_ring(
			_tactical_ring_mesh,
			target_pos.x,
			target_pos.z,
			_ball_radius * TACTICAL_RING_INNER_MULT,
			0.0052,
			Color(COL_TACTICAL_IDEAL.r, COL_TACTICAL_IDEAL.g, COL_TACTICAL_IDEAL.b, 0.86),
			y_tactical,
			32
		)
		_tactical_ring_mesh.surface_end()
		_tactical_ring_inst.visible = true

	_tactical_visible = true


func clear_tactical_comparison() -> void:
	_tactical_visible = false
	if _tactical_actual_mesh != null:
		_tactical_actual_mesh.clear_surfaces()
	if _tactical_actual_inst != null:
		_tactical_actual_inst.visible = false
	if _tactical_ideal_mesh != null:
		_tactical_ideal_mesh.clear_surfaces()
	if _tactical_ideal_inst != null:
		_tactical_ideal_inst.visible = false
	if _tactical_ring_mesh != null:
		_tactical_ring_mesh.clear_surfaces()
	if _tactical_ring_inst != null:
		_tactical_ring_inst.visible = false


func is_tactical_comparison_visible() -> bool:
	return _tactical_visible


func _ensure_tactical_nodes() -> void:
	if _ribbon_shader == null:
		_ribbon_shader = load("res://shaders/aim_ribbon.gdshader")

	if _tactical_actual_inst == null or not is_instance_valid(_tactical_actual_inst):
		var actual_mat := ShaderMaterial.new()
		actual_mat.shader = _ribbon_shader
		actual_mat.render_priority = 12
		actual_mat.set_shader_parameter("dash_period", 0.0)
		actual_mat.set_shader_parameter("core_sharpness", 2.3)
		actual_mat.set_shader_parameter("edge_shadow", 0.42)
		actual_mat.set_shader_parameter("pulse_speed", 0.0)
		actual_mat.set_shader_parameter("core_boost", 0.32)
		actual_mat.set_shader_parameter("shape_mode", 0)
		_tactical_actual_mesh = ImmediateMesh.new()
		_tactical_actual_inst = MeshInstance3D.new()
		_tactical_actual_inst.name = "TacticalActualTrack"
		_tactical_actual_inst.mesh = _tactical_actual_mesh
		_tactical_actual_inst.material_override = actual_mat
		_tactical_actual_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tactical_actual_inst.visible = false
		add_child(_tactical_actual_inst)

	if _tactical_ideal_inst == null or not is_instance_valid(_tactical_ideal_inst):
		var ideal_mat := ShaderMaterial.new()
		ideal_mat.shader = _ribbon_shader
		ideal_mat.render_priority = 13
		ideal_mat.set_shader_parameter("dash_period", 0.064)
		ideal_mat.set_shader_parameter("dash_duty", 0.54)
		ideal_mat.set_shader_parameter("core_sharpness", 2.1)
		ideal_mat.set_shader_parameter("edge_shadow", 0.40)
		ideal_mat.set_shader_parameter("pulse_speed", 1.8)
		ideal_mat.set_shader_parameter("core_boost", 0.34)
		ideal_mat.set_shader_parameter("shape_mode", 0)
		_tactical_ideal_mesh = ImmediateMesh.new()
		_tactical_ideal_inst = MeshInstance3D.new()
		_tactical_ideal_inst.name = "TacticalIdealTrack"
		_tactical_ideal_inst.mesh = _tactical_ideal_mesh
		_tactical_ideal_inst.material_override = ideal_mat
		_tactical_ideal_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tactical_ideal_inst.visible = false
		add_child(_tactical_ideal_inst)

	if _tactical_ring_inst == null or not is_instance_valid(_tactical_ring_inst):
		var ring_mat := ShaderMaterial.new()
		ring_mat.shader = _ribbon_shader
		ring_mat.render_priority = 14
		ring_mat.set_shader_parameter("dash_period", 0.0)
		ring_mat.set_shader_parameter("core_sharpness", 2.2)
		ring_mat.set_shader_parameter("edge_shadow", 0.38)
		ring_mat.set_shader_parameter("pulse_speed", 2.6)
		ring_mat.set_shader_parameter("core_boost", 0.34)
		ring_mat.set_shader_parameter("shape_mode", 0)
		_tactical_ring_mesh = ImmediateMesh.new()
		_tactical_ring_inst = MeshInstance3D.new()
		_tactical_ring_inst.name = "TacticalTargetMarker"
		_tactical_ring_inst.mesh = _tactical_ring_mesh
		_tactical_ring_inst.material_override = ring_mat
		_tactical_ring_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_tactical_ring_inst.visible = false
		add_child(_tactical_ring_inst)


func _sanitize_packed_points(raw: PackedVector3Array) -> Array[Vector3]:
	var clean: Array[Vector3] = []
	for p in raw:
		if not (is_finite(p.x) and is_finite(p.z)):
			continue
		if clean.is_empty():
			clean.append(p)
		else:
			var prev := clean[clean.size() - 1]
			if Vector2(p.x - prev.x, p.z - prev.z).length() >= 1e-4:
				clean.append(p)
	return clean


func is_briefing_active() -> bool:
	return _briefing_active


func get_callout_count() -> int:
	return _callouts.size()


func is_zone_visible() -> bool:
	return _zone_inst != null and _zone_inst.visible


func _process(delta: float) -> void:
	_elapsed += delta
	if _briefing_active and _rings_inst != null:
		var pulse := 1.0 + 0.04 * sin(_elapsed * 3.8)
		_rings_inst.scale = Vector3(1.0, 1.0, 1.0)
		if _zone_inst != null and _zone_visible:
			var zone: Dictionary = _active_markers.get("target_zone", {})
			var outer_r := float(zone.get("outer_radius", 0.22))
			_zone_inst.scale = Vector3(outer_r * 2.0, 1.0, outer_r * 2.0)
		var _unused := pulse
		_update_callout_positions()


func _update_zone_mesh() -> void:
	var zone: Dictionary = _active_markers.get("target_zone", {})
	var enabled := bool(zone.get("enabled", false))
	_zone_visible = enabled
	if _zone_inst == null:
		return
	_zone_inst.visible = enabled
	if not enabled:
		return
	var zpos: Vector2 = zone.get("pos", Vector2.ZERO)
	var outer_r := maxf(float(zone.get("outer_radius", 0.22)), 0.06)
	var bull_r := clampf(float(zone.get("bullseye_radius", 0.10)), 0.02, outer_r * 0.85)
	_zone_inst.position = Vector3(zpos.x, Y_ZONE, zpos.y)
	_zone_inst.scale = Vector3(outer_r * 2.0, 1.0, outer_r * 2.0)
	_zone_mat.set_shader_parameter("bullseye_ratio", bull_r / outer_r)


func _rebuild_briefing_geometry() -> void:
	if _rings_mesh == null or _arrows_mesh == null:
		return
	_rings_mesh.clear_surfaces()
	_arrows_mesh.clear_surfaces()
	if not _briefing_active or _active_markers.is_empty():
		return

	var state: Dictionary = _active_markers.get("state", {})
	var ball_pos := _extract_ball_positions(state)
	var target_ids: Array = _active_markers.get("target_ball_ids", [])
	var helper_ids: Array = _active_markers.get("helper_ball_ids", [])
	var obstacle_ids: Array = _active_markers.get("obstacle_ball_ids", [])
	var pocket_ids: Array = _active_markers.get("pocket_ids", [])
	var step_pockets: Array = _active_markers.get("step_pockets", [])
	var require_bank := bool(_active_markers.get("require_bank", false))
	var require_combo := bool(_active_markers.get("require_combo", false))
	var bank_rail_z := float(_active_markers.get("bank_rail_z", -0.635))

	# Rings around balls and pockets.
	_rings_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
	if ball_pos.has(0):
		var cp: Vector3 = ball_pos[0]
		_append_ring(_rings_mesh, cp.x, cp.z, _ball_radius * 1.65, 0.009, COL_CUE, Y_RING, 40)

	for tid_var in target_ids:
		var tid := int(tid_var)
		if ball_pos.has(tid):
			var tp: Vector3 = ball_pos[tid]
			_append_ring(_rings_mesh, tp.x, tp.z, _ball_radius * 1.85, 0.011, COL_TARGET, Y_RING, 44)

	for hid_var in helper_ids:
		var hid := int(hid_var)
		if ball_pos.has(hid):
			var hp: Vector3 = ball_pos[hid]
			_append_ring(_rings_mesh, hp.x, hp.z, _ball_radius * 1.75, 0.010, COL_HELPER, Y_RING, 40)

	for oid_var in obstacle_ids:
		var oid := int(oid_var)
		if ball_pos.has(oid):
			var op: Vector3 = ball_pos[oid]
			_append_ring(_rings_mesh, op.x, op.z, _ball_radius * 1.78, 0.011, COL_OBSTACLE, Y_RING, 40)

	for pid_var in pocket_ids:
		var pid := int(pid_var)
		if _pockets_by_id.has(pid):
			var pk: Dictionary = _pockets_by_id[pid]
			var pc: Vector2 = pk["center"]
			var dr: float = float(pk["drop_radius"])
			_append_ring(_rings_mesh, pc.x, pc.y, dr * 1.30, 0.014, COL_POCKET, Y_RING, 48)
	_rings_mesh.surface_end()

	# Conceptual attack arrows (dashed ribbon).
	var has_arrow := false
	var arrow_paths: Array = []
	if require_combo and not helper_ids.is_empty() and not target_ids.is_empty():
		var hid := int(helper_ids[0])
		var tid := int(target_ids[0])
		if ball_pos.has(hid) and ball_pos.has(tid):
			arrow_paths.append({"pts": [ball_pos[hid], ball_pos[tid]], "col": COL_HELPER})
			has_arrow = true

	if require_bank and not target_ids.is_empty() and not pocket_ids.is_empty():
		var tid := int(target_ids[0])
		var pid := int(pocket_ids[0])
		if ball_pos.has(tid) and _pockets_by_id.has(pid):
			var tp: Vector3 = ball_pos[tid]
			var pc: Vector2 = _pockets_by_id[pid]["center"]
			# Mirror target pocket across bank_rail_z to find geometric bank bounce point.
			var mirror_z := 2.0 * bank_rail_z - pc.y
			var denom := mirror_z - tp.z
			var t_hit := 0.5
			if absf(denom) > 1e-4:
				t_hit = clampf((bank_rail_z - tp.z) / denom, 0.1, 0.9)
			var bx := lerpf(tp.x, pc.x, t_hit)
			var bank_pt := Vector3(bx, Y_ARROW, bank_rail_z)
			arrow_paths.append({"pts": [tp, bank_pt, Vector3(pc.x, Y_ARROW, pc.y)], "col": COL_TARGET})
			has_arrow = true
	else:
		# Direct target -> pocket conceptual dashed line(s).
		for i in range(target_ids.size()):
			var tid := int(target_ids[i])
			var pid := -1
			if not step_pockets.is_empty():
				pid = int(step_pockets[mini(i, step_pockets.size() - 1)])
			elif not pocket_ids.is_empty():
				pid = int(pocket_ids[0])
			if ball_pos.has(tid) and _pockets_by_id.has(pid):
				var tp: Vector3 = ball_pos[tid]
				var pc: Vector2 = _pockets_by_id[pid]["center"]
				arrow_paths.append({"pts": [tp, Vector3(pc.x, Y_ARROW, pc.y)], "col": COL_TARGET if i == 0 else COL_POCKET})
				has_arrow = true

	if has_arrow:
		_arrows_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLES)
		for entry in arrow_paths:
			var pts: Array = entry["pts"]
			var col: Color = entry["col"]
			_append_polyline_ribbon(_arrows_mesh, pts, Y_ARROW, 0.011, col)
		_arrows_mesh.surface_end()


func _rebuild_callouts() -> void:
	_clear_callouts()
	if not _briefing_active or _callout_root == null or _active_markers.is_empty():
		return

	var state: Dictionary = _active_markers.get("state", {})
	var ball_pos := _extract_ball_positions(state)
	var target_ids: Array = _active_markers.get("target_ball_ids", [])
	var helper_ids: Array = _active_markers.get("helper_ball_ids", [])
	var obstacle_ids: Array = _active_markers.get("obstacle_ball_ids", [])
	var pocket_ids: Array = _active_markers.get("pocket_ids", [])
	var zone: Dictionary = _active_markers.get("target_zone", {})

	if ball_pos.has(0):
		_add_callout("母球", COL_CUE, ball_pos[0] + Vector3(0.0, 0.06, 0.0), Vector2(0.0, -28.0))

	for i in range(target_ids.size()):
		var tid := int(target_ids[i])
		if ball_pos.has(tid):
			var label := ("目标 %d号" % tid) if target_ids.size() == 1 else ("第%d球 %d号" % [i + 1, tid])
			_add_callout(label, COL_TARGET, ball_pos[tid] + Vector3(0.0, 0.07, 0.0), Vector2(0.0, -34.0))

	for hid_var in helper_ids:
		var hid := int(hid_var)
		if ball_pos.has(hid):
			_add_callout("借力 %d号" % hid, COL_HELPER, ball_pos[hid] + Vector3(0.0, 0.07, 0.0), Vector2(0.0, -32.0))

	for oid_var in obstacle_ids:
		var oid := int(oid_var)
		if ball_pos.has(oid):
			_add_callout("障碍 %d号" % oid, COL_OBSTACLE, ball_pos[oid] + Vector3(0.0, 0.07, 0.0), Vector2(0.0, -34.0))

	for pid_var in pocket_ids:
		var pid := int(pid_var)
		if _pockets_by_id.has(pid):
			var pc: Vector2 = _pockets_by_id[pid]["center"]
			_add_callout("目标袋", COL_POCKET, Vector3(pc.x, 0.05, pc.y), Vector2(0.0, -30.0))

	if bool(zone.get("enabled", false)):
		var zp: Vector2 = zone.get("pos", Vector2.ZERO)
		_add_callout("走位区", COL_ZONE, Vector3(zp.x, 0.03, zp.y), Vector2(0.0, 12.0))

	_update_callout_positions()


func _add_callout(text: String, dot_col: Color, world_pos: Vector3, screen_offset: Vector2) -> void:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.045, 0.068, 0.098, 0.88)
	style.border_color = Color(dot_col.r, dot_col.g, dot_col.b, 0.72)
	style.set_border_width_all(1)
	style.set_corner_radius_all(11)
	style.content_margin_left = 9
	style.content_margin_right = 10
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	panel.add_theme_stylebox_override("panel", style)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 6)
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(hbox)

	var dot := ColorRect.new()
	dot.custom_minimum_size = Vector2(8, 8)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dot.color = dot_col
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(dot)

	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(0.95, 0.97, 1.0))
	hbox.add_child(lbl)

	_callout_root.add_child(panel)
	_callouts.append({
		"panel": panel,
		"world_pos": world_pos,
		"offset": screen_offset,
	})


func _clear_callouts() -> void:
	for entry in _callouts:
		var p: PanelContainer = entry["panel"]
		if is_instance_valid(p):
			p.queue_free()
	_callouts.clear()


func _update_callout_positions() -> void:
	if _active_camera == null:
		return
	var placed_rects: Array[Rect2] = []
	for entry in _callouts:
		var panel: PanelContainer = entry["panel"]
		if not is_instance_valid(panel):
			continue
		var wp: Vector3 = entry["world_pos"]
		if _active_camera.is_position_behind(wp):
			panel.visible = false
			continue
		var sp := _active_camera.unproject_position(wp) + (entry["offset"] as Vector2)
		var psz := panel.get_combined_minimum_size()
		var pos := sp - Vector2(psz.x * 0.5, psz.y * 0.5)
		var rect := Rect2(pos, psz)

		# Simple anti-overlap nudge upward if colliding with a previously placed pill.
		for _iter in range(5):
			var hit := false
			for pr in placed_rects:
				if rect.intersects(pr.grow(4.0)):
					pos.y = pr.position.y - psz.y - 6.0
					rect = Rect2(pos, psz)
					hit = true
					break
			if not hit:
				break

		var vp_sz := get_viewport().get_visible_rect().size
		pos.x = clampf(pos.x, 12.0, maxf(12.0, vp_sz.x - psz.x - 12.0))
		pos.y = clampf(pos.y, 12.0, maxf(12.0, vp_sz.y - psz.y - 190.0))
		panel.position = pos
		panel.visible = true
		placed_rects.append(Rect2(pos, psz))


func _extract_ball_positions(state: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for b_var in state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		var p_arr: Array = b.get("pos", [0.0, 0.0, 0.0])
		if bid >= 0 and p_arr.size() >= 3:
			out[bid] = Vector3(float(p_arr[0]), float(p_arr[1]), float(p_arr[2]))
	return out


func _append_ring(mesh: ImmediateMesh, cx: float, cz: float, radius: float, width: float, col: Color, y_val: float, segs: int) -> void:
	var hw := width * 0.5
	var r_in := maxf(0.004, radius - hw)
	var r_out := radius + hw
	for i in range(segs):
		var a0 := TAU * float(i) / float(segs)
		var a1 := TAU * float(i + 1) / float(segs)
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)

		var i0 := Vector3(cx + c0 * r_in, y_val, cz + s0 * r_in)
		var o0 := Vector3(cx + c0 * r_out, y_val, cz + s0 * r_out)
		var i1 := Vector3(cx + c1 * r_in, y_val, cz + s1 * r_in)
		var o1 := Vector3(cx + c1 * r_out, y_val, cz + s1 * r_out)

		_add_vert(mesh, i0, Vector2(0.0, float(i) / segs), Vector2(0.0, 0.0), col)
		_add_vert(mesh, o0, Vector2(1.0, float(i) / segs), Vector2(0.0, 0.0), col)
		_add_vert(mesh, i1, Vector2(0.0, float(i + 1) / segs), Vector2(0.0, 0.0), col)

		_add_vert(mesh, o0, Vector2(1.0, float(i) / segs), Vector2(0.0, 0.0), col)
		_add_vert(mesh, o1, Vector2(1.0, float(i + 1) / segs), Vector2(0.0, 0.0), col)
		_add_vert(mesh, i1, Vector2(0.0, float(i + 1) / segs), Vector2(0.0, 0.0), col)


func _append_polyline_ribbon(mesh: ImmediateMesh, raw_pts: Array, y_val: float, width: float, col: Color) -> void:
	var hw := width * 0.5
	var dist_acc := 0.0
	for i in range(raw_pts.size() - 1):
		var a3: Vector3 = raw_pts[i]
		var b3: Vector3 = raw_pts[i + 1]
		var a := Vector3(a3.x, y_val, a3.z)
		var b := Vector3(b3.x, y_val, b3.z)
		var seg := b - a
		var slen := Vector2(seg.x, seg.z).length()
		if slen < 1e-4:
			continue
		var dir := Vector3(seg.x / slen, 0.0, seg.z / slen)
		var n := Vector3(-dir.z, 0.0, dir.x) * hw
		var d0 := dist_acc
		var d1 := dist_acc + slen
		dist_acc = d1

		_add_vert(mesh, a - n, Vector2(0.0, 0.0), Vector2(d0, 0.0), col)
		_add_vert(mesh, a + n, Vector2(1.0, 0.0), Vector2(d0, 0.0), col)
		_add_vert(mesh, b - n, Vector2(0.0, 1.0), Vector2(d1, 0.0), col)

		_add_vert(mesh, a + n, Vector2(1.0, 0.0), Vector2(d0, 0.0), col)
		_add_vert(mesh, b + n, Vector2(1.0, 1.0), Vector2(d1, 0.0), col)
		_add_vert(mesh, b - n, Vector2(0.0, 1.0), Vector2(d1, 0.0), col)


func _add_vert(mesh: ImmediateMesh, pos: Vector3, uv: Vector2, uv2: Vector2, col: Color) -> void:
	mesh.surface_set_color(col)
	mesh.surface_set_uv(uv)
	mesh.surface_set_uv2(uv2)
	mesh.surface_add_vertex(pos)


func _create_cjk_font() -> Font:
	return UiFont.get_font()
