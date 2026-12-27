class_name VrHandTracker
extends Node3D

## Native OpenXR Bare-Hand Tracking & 90Hz MultiMesh Hand Skeleton Renderer.
## Queries Godot 4.7 XRHandTracker (/user/hand_tracker/left & right), computes
## ergonomic Quest-style smoothed pointing rays, hysteresis-filtered Index/Middle
## pinch gestures, and renders both 26-joint / 21-bone hands in only 4 draw calls
## (zero GPUParticles3D, zero shadow casters).

const JOINT_COUNT := 26
const BONE_COUNT := 21

const PINCH_ENGAGE_DIST := 0.025
const PINCH_RELEASE_DIST := 0.039
const PINCH_STRENGTH_FAR := 0.055
const PINCH_STRENGTH_NEAR := 0.020

const AIM_SHOULDER_WEIGHT := 0.65
const AIM_WRIST_WEIGHT := 0.35

const BASE_JOINT_RADIUS := 0.0085

# 21 anatomical bone segments connecting the 26 OpenXR hand joints.
const BONE_PAIRS: Array[Vector2i] = [
	# Wrist to Palm
	Vector2i(XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_PALM),
	# Thumb (4)
	Vector2i(XRHandTracker.HAND_JOINT_WRIST, XRHandTracker.HAND_JOINT_THUMB_METACARPAL),
	Vector2i(XRHandTracker.HAND_JOINT_THUMB_METACARPAL, XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL),
	Vector2i(XRHandTracker.HAND_JOINT_THUMB_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL),
	Vector2i(XRHandTracker.HAND_JOINT_THUMB_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_THUMB_TIP),
	# Index (4)
	Vector2i(XRHandTracker.HAND_JOINT_INDEX_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL),
	Vector2i(XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE),
	Vector2i(XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_INTERMEDIATE, XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL),
	Vector2i(XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP),
	# Middle (4)
	Vector2i(XRHandTracker.HAND_JOINT_MIDDLE_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL),
	Vector2i(XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE),
	Vector2i(XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_INTERMEDIATE, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL),
	Vector2i(XRHandTracker.HAND_JOINT_MIDDLE_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP),
	# Ring (4)
	Vector2i(XRHandTracker.HAND_JOINT_RING_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL),
	Vector2i(XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE),
	Vector2i(XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_INTERMEDIATE, XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL),
	Vector2i(XRHandTracker.HAND_JOINT_RING_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_RING_FINGER_TIP),
	# Pinky (4)
	Vector2i(XRHandTracker.HAND_JOINT_PINKY_FINGER_METACARPAL, XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL),
	Vector2i(XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_PROXIMAL, XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE),
	Vector2i(XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_INTERMEDIATE, XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL),
	Vector2i(XRHandTracker.HAND_JOINT_PINKY_FINGER_PHALANX_DISTAL, XRHandTracker.HAND_JOINT_PINKY_FINGER_TIP),
]

var _states: Dictionary = {
	"left": _make_empty_state(),
	"right": _make_empty_state(),
}

var _aim_initialized: Dictionary = {"left": false, "right": false}
var _test_overrides: Dictionary = {}
var _injected_this_frame: Dictionary = {"left": false, "right": false}

# 4 MultiMeshInstance3D draw calls total (26 joints + 21 bones per hand) + 2 pinch orbs.
var _joint_mmi: Dictionary = {}
var _bone_mmi: Dictionary = {}
var _pinch_orb: Dictionary = {}
var _pinch_orb_mat: Dictionary = {}


func _ready() -> void:
	_build_hand_visuals("left", Color(0.56, 0.90, 1.0, 0.78), Color(0.36, 0.76, 0.94, 0.64), Color(0.22, 0.98, 1.0, 0.96))
	_build_hand_visuals("right", Color(1.0, 0.90, 0.68, 0.80), Color(0.94, 0.76, 0.44, 0.66), Color(1.0, 0.76, 0.16, 0.96))


static func _make_empty_state() -> Dictionary:
	return {
		"tracked": false,
		"wrist_world": Vector3.ZERO,
		"palm_world": Vector3.ZERO,
		"index_tip_world": Vector3.ZERO,
		"thumb_tip_world": Vector3.ZERO,
		"middle_tip_world": Vector3.ZERO,
		"pinch_mid_world": Vector3.ZERO,
		"aim_origin_world": Vector3.ZERO,
		"aim_dir_world": Vector3(0.0, 0.0, -1.0),
		"index_pinch": false,
		"index_pinch_strength": 0.0,
		"index_pinch_just_pressed": false,
		"index_pinch_just_released": false,
		"middle_pinch": false,
		"middle_pinch_just_pressed": false,
		"middle_pinch_just_released": false,
	}


func _build_hand_visuals(side: String, joint_col: Color, bone_col: Color, orb_col: Color) -> void:
	if _joint_mmi.has(side):
		return
	var prefix := "LeftHand" if side == "left" else "RightHand"

	# 1. Joint spheres MultiMesh (26 instances, low-poly 8x4 sphere, zero shadows).
	var joint_sphere := SphereMesh.new()
	joint_sphere.radius = BASE_JOINT_RADIUS
	joint_sphere.height = BASE_JOINT_RADIUS * 2.0
	joint_sphere.radial_segments = 8
	joint_sphere.rings = 4

	var j_mm := MultiMesh.new()
	j_mm.transform_format = MultiMesh.TRANSFORM_3D
	j_mm.mesh = joint_sphere
	j_mm.instance_count = JOINT_COUNT

	var j_mmi := MultiMeshInstance3D.new()
	j_mmi.name = prefix + "Joints"
	j_mmi.multimesh = j_mm
	j_mmi.material_override = _make_translucent_mat(joint_col)
	j_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	j_mmi.visible = false
	add_child(j_mmi)
	_joint_mmi[side] = j_mmi

	# 2. Finger bones MultiMesh (21 instances, 6-sided cylinder, zero shadows).
	var bone_cyl := CylinderMesh.new()
	bone_cyl.top_radius = 0.0050
	bone_cyl.bottom_radius = 0.0058
	bone_cyl.height = 1.0
	bone_cyl.radial_segments = 6
	bone_cyl.rings = 1

	var b_mm := MultiMesh.new()
	b_mm.transform_format = MultiMesh.TRANSFORM_3D
	b_mm.mesh = bone_cyl
	b_mm.instance_count = BONE_COUNT

	var b_mmi := MultiMeshInstance3D.new()
	b_mmi.name = prefix + "Bones"
	b_mmi.multimesh = b_mm
	b_mmi.material_override = _make_translucent_mat(bone_col)
	b_mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b_mmi.visible = false
	add_child(b_mmi)
	_bone_mmi[side] = b_mmi

	# 3. Glowing pinch-feedback orb at thumb-index midpoint.
	var orb_mesh := SphereMesh.new()
	orb_mesh.radius = 0.011
	orb_mesh.height = 0.022
	orb_mesh.radial_segments = 10
	orb_mesh.rings = 6

	var orb_mat := _make_translucent_mat(orb_col)
	var orb_mi := MeshInstance3D.new()
	orb_mi.name = prefix + "PinchOrb"
	orb_mi.mesh = orb_mesh
	orb_mi.material_override = orb_mat
	orb_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	orb_mi.visible = false
	add_child(orb_mi)
	_pinch_orb[side] = orb_mi
	_pinch_orb_mat[side] = orb_mat


func _make_translucent_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col
	m.no_depth_test = false
	return m


func is_hand_tracked(side: String) -> bool:
	var st: Dictionary = _states.get(side, {})
	return bool(st.get("tracked", false))


func get_hand_state(side: String) -> Dictionary:
	return _states.get(side, _make_empty_state())


func get_multimesh_count() -> int:
	return _joint_mmi.size() + _bone_mmi.size()


func clear_test_overrides() -> void:
	_test_overrides.clear()
	_injected_this_frame["left"] = false
	_injected_this_frame["right"] = false
	for side in ["left", "right"]:
		_reset_untracked_hand(side)


func inject_test_hand_state(
	side: String,
	tracked: bool,
	params: Dictionary = {},
	delta: float = 0.016,
	head_transform: Transform3D = Transform3D.IDENTITY
) -> void:
	if side != "left" and side != "right":
		return
	var entry := params.duplicate(true)
	entry["tracked"] = tracked
	_test_overrides[side] = entry
	_injected_this_frame[side] = true
	_update_hand_from_test_override(side, entry, clampf(delta, 0.001, 0.05), head_transform)


func update_tracking(delta: float, head_transform: Transform3D) -> void:
	var dt := clampf(delta, 0.001, 0.05)
	for side in ["left", "right"]:
		if bool(_injected_this_frame.get(side, false)):
			_injected_this_frame[side] = false
			continue
		if _test_overrides.has(side):
			_update_hand_from_test_override(side, _test_overrides[side] as Dictionary, dt, head_transform)
		else:
			_update_hand_from_openxr(side, dt, head_transform)


func _update_hand_from_openxr(side: String, dt: float, head_transform: Transform3D) -> void:
	var tracker_name := &"/user/hand_tracker/left" if side == "left" else &"/user/hand_tracker/right"
	var raw_tracker: Variant = XRServer.get_tracker(tracker_name)
	if not (raw_tracker is XRHandTracker):
		_reset_untracked_hand(side)
		return

	var tracker := raw_tracker as XRHandTracker
	if not tracker.has_tracking_data:
		_reset_untracked_hand(side)
		return

	# Exclude controller-synthesized skeletons so Touch controllers stay in controller mode.
	var src := tracker.hand_tracking_source
	if src == XRHandTracker.HAND_TRACKING_SOURCE_CONTROLLER or src == XRHandTracker.HAND_TRACKING_SOURCE_NOT_TRACKED:
		_reset_untracked_hand(side)
		return

	var pos_flag := XRHandTracker.HAND_JOINT_FLAG_POSITION_VALID
	var wrist_valid := (tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_WRIST) & pos_flag) != 0
	var thumb_valid := (tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_THUMB_TIP) & pos_flag) != 0
	var index_valid := (tracker.get_hand_joint_flags(XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP) & pos_flag) != 0
	if not (wrist_valid and thumb_valid and index_valid):
		_reset_untracked_hand(side)
		return

	var local_positions: Array[Vector3] = []
	var local_valid: Array[bool] = []
	var local_radii: Array[float] = []
	local_positions.resize(JOINT_COUNT)
	local_valid.resize(JOINT_COUNT)
	local_radii.resize(JOINT_COUNT)

	for j in range(JOINT_COUNT):
		var flags := tracker.get_hand_joint_flags(j)
		var is_v := (flags & pos_flag) != 0
		local_valid[j] = is_v
		if is_v:
			local_positions[j] = tracker.get_hand_joint_transform(j).origin
			var r := tracker.get_hand_joint_radius(j)
			local_radii[j] = clampf(r if r > 0.001 else BASE_JOINT_RADIUS, 0.005, 0.020)
		else:
			local_positions[j] = Vector3.ZERO
			local_radii[j] = BASE_JOINT_RADIUS

	var xf := global_transform if is_inside_tree() else Transform3D.IDENTITY
	var wrist_w := xf * local_positions[XRHandTracker.HAND_JOINT_WRIST]
	var palm_w := xf * (local_positions[XRHandTracker.HAND_JOINT_PALM] if local_valid[XRHandTracker.HAND_JOINT_PALM] else local_positions[XRHandTracker.HAND_JOINT_WRIST])
	var thumb_w := xf * local_positions[XRHandTracker.HAND_JOINT_THUMB_TIP]
	var index_w := xf * local_positions[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP]
	var middle_w := xf * (local_positions[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP] if local_valid[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP] else (local_positions[XRHandTracker.HAND_JOINT_THUMB_TIP] + Vector3(0.0, 0.09, 0.0)))
	var idx_prox_w := xf * (local_positions[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL] if local_valid[XRHandTracker.HAND_JOINT_INDEX_FINGER_PHALANX_PROXIMAL] else local_positions[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP])

	_apply_hand_state(side, wrist_w, palm_w, idx_prox_w, index_w, thumb_w, middle_w, Vector3.ZERO, dt, head_transform)
	_update_skeleton_visuals(side, local_positions, local_valid, local_radii)


func _update_hand_from_test_override(side: String, entry: Dictionary, dt: float, head_transform: Transform3D) -> void:
	if not bool(entry.get("tracked", false)):
		_reset_untracked_hand(side)
		return

	var wrist_w: Vector3 = entry.get("wrist_world", Vector3(0.0, 0.40, 0.0))
	var palm_w: Vector3 = entry.get("palm_world", wrist_w + Vector3(0.0, 0.0, -0.05))
	var thumb_w: Vector3 = entry.get("thumb_tip_world", palm_w + Vector3(-0.02, 0.0, -0.04))
	var index_w: Vector3 = entry.get("index_tip_world", palm_w + Vector3(0.02, 0.0, -0.06))
	var middle_w: Vector3 = entry.get("middle_tip_world", palm_w + Vector3(0.0, 0.06, -0.06))
	var idx_prox_w: Vector3 = entry.get("index_proximal_world", wrist_w.lerp(index_w, 0.55))
	var explicit_dir: Vector3 = entry.get("aim_dir_world", Vector3.ZERO)

	_apply_hand_state(side, wrist_w, palm_w, idx_prox_w, index_w, thumb_w, middle_w, explicit_dir, dt, head_transform)

	# Populate lightweight synthetic skeleton transforms so visuals stay valid in tests too.
	var inv_xf := global_transform.affine_inverse() if is_inside_tree() else Transform3D.IDENTITY
	var w_loc := inv_xf * wrist_w
	var p_loc := inv_xf * palm_w
	var t_loc := inv_xf * thumb_w
	var i_loc := inv_xf * index_w
	var m_loc := inv_xf * middle_w

	var local_positions: Array[Vector3] = []
	var local_valid: Array[bool] = []
	var local_radii: Array[float] = []
	local_positions.resize(JOINT_COUNT)
	local_valid.resize(JOINT_COUNT)
	local_radii.resize(JOINT_COUNT)
	for j in range(JOINT_COUNT):
		local_valid[j] = true
		local_positions[j] = p_loc
		local_radii[j] = BASE_JOINT_RADIUS
	local_positions[XRHandTracker.HAND_JOINT_WRIST] = w_loc
	local_positions[XRHandTracker.HAND_JOINT_PALM] = p_loc
	local_positions[XRHandTracker.HAND_JOINT_THUMB_TIP] = t_loc
	local_positions[XRHandTracker.HAND_JOINT_INDEX_FINGER_TIP] = i_loc
	local_positions[XRHandTracker.HAND_JOINT_MIDDLE_FINGER_TIP] = m_loc
	_update_skeleton_visuals(side, local_positions, local_valid, local_radii)


func _apply_hand_state(
	side: String,
	wrist_w: Vector3,
	palm_w: Vector3,
	idx_prox_w: Vector3,
	index_w: Vector3,
	thumb_w: Vector3,
	middle_w: Vector3,
	explicit_dir: Vector3,
	dt: float,
	head_transform: Transform3D
) -> void:
	var st: Dictionary = _states[side]
	var prev_idx_pinch := bool(st.get("index_pinch", false))
	var prev_mid_pinch := bool(st.get("middle_pinch", false))

	var pinch_mid := (thumb_w + index_w) * 0.5
	var idx_dist := thumb_w.distance_to(index_w)
	var mid_dist := thumb_w.distance_to(middle_w)

	# Pinch hysteresis: engage < 2.5cm, release > 3.9cm (zero flicker).
	var idx_pinch := prev_idx_pinch
	if not idx_pinch and idx_dist < PINCH_ENGAGE_DIST:
		idx_pinch = true
	elif idx_pinch and idx_dist > PINCH_RELEASE_DIST:
		idx_pinch = false

	var mid_pinch := prev_mid_pinch
	if not mid_pinch and mid_dist < PINCH_ENGAGE_DIST:
		mid_pinch = true
	elif mid_pinch and mid_dist > PINCH_RELEASE_DIST:
		mid_pinch = false

	var idx_strength := clampf((PINCH_STRENGTH_FAR - idx_dist) / (PINCH_STRENGTH_FAR - PINCH_STRENGTH_NEAR), 0.0, 1.0)

	# Ergonomic Quest-style pointing ray: 65% shoulder->pinch_mid + 35% wrist->index_proximal.
	var raw_dir := explicit_dir
	if raw_dir.length_squared() > 1e-6:
		raw_dir = raw_dir.normalized()
	else:
		var side_sign := -1.0 if side == "left" else 1.0
		var head_pos := head_transform.origin
		var head_right := head_transform.basis.x.normalized()
		var shoulder_pos := head_pos + head_right * (0.18 * side_sign) + Vector3(0.0, -0.22, 0.0)
		var shoulder_vec := pinch_mid - shoulder_pos
		var shoulder_dir := shoulder_vec.normalized() if shoulder_vec.length_squared() > 1e-6 else (-head_transform.basis.z.normalized())
		var wrist_vec := idx_prox_w - wrist_w
		var wrist_dir := wrist_vec.normalized() if wrist_vec.length_squared() > 1e-6 else shoulder_dir
		var blended := shoulder_dir * AIM_SHOULDER_WEIGHT + wrist_dir * AIM_WRIST_WEIGHT
		raw_dir = blended.normalized() if blended.length_squared() > 1e-6 else shoulder_dir

	var prev_origin: Vector3 = st.get("aim_origin_world", pinch_mid)
	var prev_dir: Vector3 = st.get("aim_dir_world", raw_dir)
	var smooth_origin := pinch_mid
	var smooth_dir := raw_dir
	if bool(_aim_initialized.get(side, false)):
		var ang := prev_dir.angle_to(raw_dir)
		var dir_rate := lerpf(9.0, 26.0, clampf(ang / 0.25, 0.0, 1.0))
		var dir_alpha := 1.0 - exp(-dir_rate * dt)
		var lerped_dir := prev_dir.lerp(raw_dir, dir_alpha)
		smooth_dir = lerped_dir.normalized() if lerped_dir.length_squared() > 1e-6 else raw_dir

		var pos_dist := prev_origin.distance_to(pinch_mid)
		var pos_rate := lerpf(12.0, 30.0, clampf(pos_dist / 0.12, 0.0, 1.0))
		smooth_origin = prev_origin.lerp(pinch_mid, 1.0 - exp(-pos_rate * dt))
	else:
		_aim_initialized[side] = true

	st["tracked"] = true
	st["wrist_world"] = wrist_w
	st["palm_world"] = palm_w
	st["index_tip_world"] = index_w
	st["thumb_tip_world"] = thumb_w
	st["middle_tip_world"] = middle_w
	st["pinch_mid_world"] = pinch_mid
	st["aim_origin_world"] = smooth_origin
	st["aim_dir_world"] = smooth_dir
	st["index_pinch"] = idx_pinch
	st["index_pinch_strength"] = idx_strength
	st["index_pinch_just_pressed"] = idx_pinch and not prev_idx_pinch
	st["index_pinch_just_released"] = (not idx_pinch) and prev_idx_pinch
	st["middle_pinch"] = mid_pinch
	st["middle_pinch_just_pressed"] = mid_pinch and not prev_mid_pinch
	st["middle_pinch_just_released"] = (not mid_pinch) and prev_mid_pinch

	_update_pinch_orb_visual(side, pinch_mid, idx_pinch, idx_strength)


func _reset_untracked_hand(side: String) -> void:
	var st: Dictionary = _states[side]
	var prev_idx := bool(st.get("index_pinch", false))
	var prev_mid := bool(st.get("middle_pinch", false))
	st["tracked"] = false
	st["index_pinch"] = false
	st["index_pinch_strength"] = 0.0
	st["index_pinch_just_pressed"] = false
	st["index_pinch_just_released"] = prev_idx
	st["middle_pinch"] = false
	st["middle_pinch_just_pressed"] = false
	st["middle_pinch_just_released"] = prev_mid
	_aim_initialized[side] = false

	if _joint_mmi.has(side):
		(_joint_mmi[side] as MultiMeshInstance3D).visible = false
	if _bone_mmi.has(side):
		(_bone_mmi[side] as MultiMeshInstance3D).visible = false
	if _pinch_orb.has(side):
		(_pinch_orb[side] as MeshInstance3D).visible = false


func _update_skeleton_visuals(
	side: String,
	local_positions: Array[Vector3],
	local_valid: Array[bool],
	local_radii: Array[float]
) -> void:
	if not _joint_mmi.has(side) or not _bone_mmi.has(side):
		return
	var j_mmi := _joint_mmi[side] as MultiMeshInstance3D
	var b_mmi := _bone_mmi[side] as MultiMeshInstance3D
	var j_mm := j_mmi.multimesh
	var b_mm := b_mmi.multimesh

	for j in range(JOINT_COUNT):
		if local_valid[j]:
			var s := clampf(local_radii[j] / BASE_JOINT_RADIUS, 0.55, 1.65)
			j_mm.set_instance_transform(j, Transform3D(Basis.IDENTITY.scaled(Vector3(s, s, s)), local_positions[j]))
		else:
			j_mm.set_instance_transform(j, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))

	for bi in range(BONE_COUNT):
		var pair := BONE_PAIRS[bi]
		var a := pair.x
		var b := pair.y
		if local_valid[a] and local_valid[b]:
			var pa := local_positions[a]
			var pb := local_positions[b]
			var diff := pb - pa
			var length := diff.length()
			if length > 0.002:
				var dir := diff / length
				var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
				var x_axis := up_ref.cross(dir).normalized()
				var z_axis := dir.cross(x_axis).normalized()
				var basis := Basis(x_axis, dir * length, z_axis)
				b_mm.set_instance_transform(bi, Transform3D(basis, (pa + pb) * 0.5))
			else:
				b_mm.set_instance_transform(bi, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))
		else:
			b_mm.set_instance_transform(bi, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO))

	j_mmi.visible = true
	b_mmi.visible = true


func _update_pinch_orb_visual(side: String, pinch_mid_world: Vector3, active: bool, strength: float) -> void:
	if not _pinch_orb.has(side):
		return
	var orb := _pinch_orb[side] as MeshInstance3D
	var mat := _pinch_orb_mat[side] as StandardMaterial3D
	if strength < 0.10 and not active:
		orb.visible = false
		return

	var inv_xf := global_transform.affine_inverse() if is_inside_tree() else Transform3D.IDENTITY
	orb.position = inv_xf * pinch_mid_world
	var sc := lerpf(0.45, 1.35, 1.0 if active else strength)
	orb.scale = Vector3(sc, sc, sc)
	if side == "right":
		mat.albedo_color = Color(1.0, 0.84, 0.22, 0.98) if active else Color(1.0, 0.82, 0.42, 0.45 + strength * 0.40)
	else:
		mat.albedo_color = Color(0.24, 0.98, 1.0, 0.98) if active else Color(0.38, 0.88, 1.0, 0.45 + strength * 0.40)
	orb.visible = true
