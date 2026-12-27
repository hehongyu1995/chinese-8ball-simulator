class_name VrSessionManager
extends Node3D

## Manages the Meta Quest 2 / OpenXR 90Hz session in LOCAL eye-level reference
## space with Quest-Home-grade statically anchored XROrigin3D (zero smooth
## artificial camera orbit/translation), single-shot initial alignment, explicit
## discrete Comfort Teleport (A/X snap & Quick Bar turn), Touch controllers
## (Single-Left, Single-Right, or Dual), height presets, and controller haptics.

const FIRST_PERSON_EYE_Y := 0.56 # 56 cm above billiard cloth (y = 0.0)
const DEFAULT_FLOOR_Y := TableBuilder.FLOOR_Y
const MIN_HEIGHT_OFFSET := -0.25
const MAX_HEIGHT_OFFSET := 0.35
const DEFAULT_SHOT_DISTANCE := 0.92
const MIN_SHOT_DISTANCE := 0.68
const MAX_SHOT_DISTANCE := 1.45
const VR_RENDER_TARGET_MULTIPLIER := 1.0
const VR_FOVEATION_LEVEL := 1 # Gentle LOW foveation (razor-sharp across full lens)

const WALK_SPEED_MPS := 1.60
const HEIGHT_ADJUST_SPEED := 0.45
const WALK_DEADZONE := 0.16
const SNAP_TURN_DEG := 30.0
const SNAP_TURN_TRIGGER := 0.62
const SNAP_TURN_RELEASE := 0.30
const TABLE_CLEARANCE_M := 0.35
const ROOM_BOUND_X := 4.20
const ROOM_BOUND_Z := 3.20

const HEIGHT_PRESETS: Array[Dictionary] = [
	{"offset": 0.0, "short_label": "标准", "full_label": "标准视角 (+0.56m)"},
	{"offset": -0.16, "short_label": "低姿", "full_label": "贴杆低姿 (+0.40m)"},
	{"offset": 0.24, "short_label": "高视", "full_label": "高视观察 (+0.80m)"},
]

signal vr_session_started(refresh_rate: float)
signal height_offset_changed(offset_m: float)
signal first_person_realign_requested()

var xr_interface: XRInterface = null
var xr_origin: XROrigin3D = null
var xr_camera: XRCamera3D = null
var left_controller: XRController3D = null
var right_controller: XRController3D = null
var hand_tracker: VrHandTracker = null

var vr_active: bool = false
var target_refresh_rate: float = 90.0
var render_target_size_multiplier: float = VR_RENDER_TARGET_MULTIPLIER
var foveation_enabled: bool = false
var foveation_level: int = VR_FOVEATION_LEVEL
var foveation_dynamic: bool = true
var preferred_play_area_mode: int = XRInterface.XR_PLAY_AREA_SITTING
var table_half_x: float = 1.270
var table_half_z: float = 0.635

var _height_offset: float = 0.0
var _height_preset_idx: int = 0
var _preferred_shot_dist: float = DEFAULT_SHOT_DISTANCE
var _active_orbit_dist: float = DEFAULT_SHOT_DISTANCE
var _pending_first_person_align: bool = true
var _align_frames_remaining: int = 1
var _initial_align_done: bool = false
var _session_begun_aligned: bool = false
var _align_identity_wait_used: bool = false
var _snap_turn_latched: bool = false
var _test_ctrl_active: Dictionary = {}
var _seen_live_ctrl: Dictionary = {"left": false, "right": false}
var _ctrl_diag_timer: float = 0.0
var _ctrl_diag_prints: int = 0

# Telemetry for automated smoke tests & diagnostics.
var haptic_pulse_count: int = 0
var last_haptic_hand: String = ""
var last_haptic_amplitude: float = 0.0


func _ready() -> void:
	_ensure_rig()


func _ensure_rig() -> void:
	if xr_origin != null:
		return

	xr_origin = XROrigin3D.new()
	xr_origin.name = "XROrigin3D"
	xr_origin.world_scale = 1.0
	xr_origin.position = Vector3(-1.85, FIRST_PERSON_EYE_Y, 0.0)
	xr_origin.rotation = Vector3(0.0, aim_yaw_to_origin_rot_y(0.0), 0.0)
	add_child(xr_origin)

	xr_camera = XRCamera3D.new()
	xr_camera.name = "XRCamera3D"
	xr_camera.near = 0.04
	xr_camera.far = 36.0
	xr_camera.current = false
	xr_origin.add_child(xr_camera)

	left_controller = XRController3D.new()
	left_controller.name = "LeftController"
	left_controller.tracker = "left_hand"
	left_controller.pose = "aim"
	xr_origin.add_child(left_controller)

	right_controller = XRController3D.new()
	right_controller.name = "RightController"
	right_controller.tracker = "right_hand"
	right_controller.pose = "aim"
	xr_origin.add_child(right_controller)

	hand_tracker = VrHandTracker.new()
	hand_tracker.name = "VrHandTracker"
	xr_origin.add_child(hand_tracker)


func configure_table_bounds(table_length: float, table_width: float) -> void:
	table_half_x = maxf(0.50, table_length * 0.5)
	table_half_z = maxf(0.30, table_width * 0.5)


func try_activate_vr() -> bool:
	_ensure_rig()
	if vr_active:
		return true

	var xri := XRServer.find_interface("OpenXR")
	if xri == null:
		return false

	# Set full 1.0x native render target multiplier BEFORE OpenXR swapchain
	# allocation so Quest 2 renders razor-sharp native stereo frames from frame 0.
	render_target_size_multiplier = VR_RENDER_TARGET_MULTIPLIER
	if "render_target_size_multiplier" in xri:
		xri.set("render_target_size_multiplier", VR_RENDER_TARGET_MULTIPLIER)

	if not xri.is_initialized():
		if not xri.initialize():
			return false

	xr_interface = xri
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)

	var vp := get_viewport()
	if vp != null:
		vp.use_xr = true

	_configure_refresh_rate_and_foveation()
	_configure_play_area()
	if xr_interface.has_signal("session_begun") and not xr_interface.is_connected("session_begun", _on_openxr_session_begun):
		xr_interface.connect("session_begun", _on_openxr_session_begun)
	if xr_interface.has_signal("session_focussed") and not xr_interface.is_connected("session_focussed", _on_openxr_session_focussed):
		xr_interface.connect("session_focussed", _on_openxr_session_focussed)

	xr_camera.current = true
	vr_active = true
	_initial_align_done = false
	_session_begun_aligned = false
	request_first_person_align(1)
	reset_to_default_spawn()
	print("[VR] OpenXR LOCAL eye-level activated (hz=%.1f, rt_mult=%.2f, foveation=%s, fov_lvl=%d)" % [
		target_refresh_rate, render_target_size_multiplier, str(foveation_enabled), foveation_level
	])
	vr_session_started.emit(target_refresh_rate)
	return true


func _on_openxr_session_begun() -> void:
	_configure_refresh_rate_and_foveation()
	_configure_play_area()
	print("[VR] OpenXR session_begun (hz=%.1f, rt_mult=%.2f, fov_lvl=%d, LOCAL eye-level)" % [
		target_refresh_rate, render_target_size_multiplier, foveation_level
	])
	vr_session_started.emit(target_refresh_rate)
	if not _session_begun_aligned:
		_session_begun_aligned = true
		request_first_person_align(1)
		first_person_realign_requested.emit()


func _on_openxr_session_focussed() -> void:
	_configure_refresh_rate_and_foveation()
	_configure_play_area()
	print("[VR] OpenXR session_focussed (hz=%.1f, rt_mult=%.2f, aligned=%s)" % [
		target_refresh_rate, render_target_size_multiplier, str(_initial_align_done)
	])
	# Never yank the player's world anchor on focus resume once initial align succeeded.
	if not _initial_align_done and not _pending_first_person_align:
		request_first_person_align(1)
		first_person_realign_requested.emit()


func is_vr_active() -> bool:
	return vr_active


func request_first_person_align(_frames: int = 1) -> void:
	# Strictly single-shot initial align (never multi-frame head-fighting!).
	_pending_first_person_align = true
	_align_frames_remaining = 1
	_align_identity_wait_used = false


func is_first_person_align_pending() -> bool:
	return _pending_first_person_align


func consume_pending_first_person_align() -> bool:
	if not _pending_first_person_align:
		return false
	# Wait 1 short settle frame ONLY if live OpenXR camera still reports IDENTITY.
	if vr_active and xr_camera != null and xr_camera.transform == Transform3D.IDENTITY and not _align_identity_wait_used:
		_align_identity_wait_used = true
		return false
	_align_frames_remaining = maxi(0, _align_frames_remaining - 1)
	if _align_frames_remaining <= 0:
		_pending_first_person_align = false
		_initial_align_done = true
	return true


func set_test_controller_active(side: String, active: Variant) -> void:
	if active == null:
		_test_ctrl_active.erase(side)
	else:
		_test_ctrl_active[side] = bool(active)


func clear_test_controller_overrides() -> void:
	_test_ctrl_active.clear()


func is_controller_active(side: String) -> bool:
	if _test_ctrl_active.has(side):
		return bool(_test_ctrl_active[side])
	var ctrl := left_controller if side == "left" else right_controller
	if ctrl == null:
		return false
	if ctrl.get_is_active() or ctrl.get_has_tracking_data():
		_seen_live_ctrl[side] = true
		return true
	if (
		ctrl.get_float("trigger") > 0.05
		or ctrl.get_float("grip") > 0.05
		or ctrl.get_vector2("primary").length_squared() > 0.01
		or ctrl.is_button_pressed("ax_button")
		or ctrl.is_button_pressed("by_button")
		or ctrl.is_button_pressed("primary_click")
	):
		_seen_live_ctrl[side] = true
		return true
	return bool(_seen_live_ctrl.get(side, false))


func log_controller_diag(delta: float) -> void:
	if not vr_active or _ctrl_diag_prints >= 8:
		return
	_ctrl_diag_timer += delta
	if _ctrl_diag_timer < 1.5:
		return
	_ctrl_diag_timer = 0.0
	_ctrl_diag_prints += 1
	var r := right_controller
	var l := left_controller
	print("[VR-CTRL] mode=%s | R(act=%s trk=%s seen=%s stick=%s trig=%.2f A=%s B=%s) | L(act=%s trk=%s seen=%s)" % [
		get_input_mode_label(),
		str(r.get_is_active()) if r else "null",
		str(r.get_has_tracking_data()) if r else "null",
		str(_seen_live_ctrl["right"]),
		str(r.get_vector2("primary")) if r else "null",
		r.get_float("trigger") if r else 0.0,
		str(r.is_button_pressed("ax_button")) if r else "null",
		str(r.is_button_pressed("by_button")) if r else "null",
		str(l.get_is_active()) if l else "null",
		str(l.get_has_tracking_data()) if l else "null",
		str(_seen_live_ctrl["left"]),
	])


func uses_bare_hand(side: String) -> bool:
	return hand_tracker != null and hand_tracker.is_hand_tracked(side)


func uses_controller(side: String) -> bool:
	return is_controller_active(side) and not uses_bare_hand(side)


func is_single_left_controller_mode() -> bool:
	return (
		uses_controller("left")
		and not uses_controller("right")
		and not uses_bare_hand("right")
		and not uses_bare_hand("left")
	)


func is_single_right_controller_mode() -> bool:
	return (
		uses_controller("right")
		and not uses_controller("left")
		and not uses_bare_hand("left")
		and not uses_bare_hand("right")
	)


func get_input_mode_label() -> String:
	var ctrl_l := uses_controller("left")
	var ctrl_r := uses_controller("right")
	var bare_l := uses_bare_hand("left")
	var bare_r := uses_bare_hand("right")
	if ctrl_l and not ctrl_r and not bare_r:
		return "单左手柄"
	if ctrl_r and not ctrl_l and not bare_l:
		return "单右手柄"
	if (bare_l or bare_r) and (ctrl_l or ctrl_r):
		return "手+柄混用"
	if bare_l or bare_r:
		return "裸手追踪"
	return "手柄模式"


func get_height_offset() -> float:
	return _height_offset


func get_target_eye_y() -> float:
	return FIRST_PERSON_EYE_Y + _height_offset


func get_preferred_shot_distance() -> float:
	return _preferred_shot_dist


func set_preferred_shot_distance(dist_m: float) -> void:
	_preferred_shot_dist = clampf(dist_m, MIN_SHOT_DISTANCE, MAX_SHOT_DISTANCE)
	_active_orbit_dist = _preferred_shot_dist


func adjust_shot_distance(delta_m: float) -> float:
	_preferred_shot_dist = clampf(_preferred_shot_dist + delta_m, MIN_SHOT_DISTANCE, MAX_SHOT_DISTANCE)
	_active_orbit_dist = _preferred_shot_dist
	return _preferred_shot_dist


func get_height_preset_short_label() -> String:
	var idx := clampi(_height_preset_idx, 0, HEIGHT_PRESETS.size() - 1)
	return str(HEIGHT_PRESETS[idx].get("short_label", "标准"))


func _get_cam_local_y() -> float:
	return xr_camera.transform.origin.y if xr_camera != null else 0.0


func cycle_height_preset() -> String:
	_ensure_rig()
	_height_preset_idx = (_height_preset_idx + 1) % HEIGHT_PRESETS.size()
	var preset: Dictionary = HEIGHT_PRESETS[_height_preset_idx]
	_height_offset = clampf(float(preset.get("offset", 0.0)), MIN_HEIGHT_OFFSET, MAX_HEIGHT_OFFSET)
	if xr_origin != null:
		xr_origin.position.y = FIRST_PERSON_EYE_Y + _height_offset - _get_cam_local_y()
	height_offset_changed.emit(_height_offset)
	return str(preset.get("full_label", "标准视角 (+0.56m)"))


func reset_height_offset() -> void:
	_height_preset_idx = 0
	_height_offset = 0.0
	_preferred_shot_dist = DEFAULT_SHOT_DISTANCE
	_active_orbit_dist = DEFAULT_SHOT_DISTANCE
	if xr_origin != null:
		xr_origin.position.y = FIRST_PERSON_EYE_Y + _height_offset - _get_cam_local_y()
	height_offset_changed.emit(_height_offset)


func reset_to_default_spawn() -> void:
	_ensure_rig()
	xr_origin.position = Vector3(-1.85, FIRST_PERSON_EYE_Y + _height_offset - _get_cam_local_y(), 0.0)
	xr_origin.rotation = Vector3(0.0, aim_yaw_to_origin_rot_y(0.0), 0.0)


static func aim_yaw_to_origin_rot_y(aim_yaw: float) -> float:
	# Godot forward is -Z; rotate_y(theta) maps (0,0,-1) to (-sin(theta), 0, -cos(theta)).
	# Match (cos(aim_yaw), 0, sin(aim_yaw)) => theta = -PI/2 - aim_yaw.
	return wrapf(-PI * 0.5 - aim_yaw, -PI, PI)


func get_head_world_position() -> Vector3:
	if xr_camera != null and xr_camera.is_inside_tree():
		return xr_camera.global_position
	if xr_origin != null:
		var cam_loc := xr_camera.transform.origin if xr_camera != null else Vector3.ZERO
		return xr_origin.position + (xr_origin.basis * cam_loc)
	return Vector3(-1.85, FIRST_PERSON_EYE_Y + _height_offset, 0.0)


func get_head_world_transform() -> Transform3D:
	if xr_camera != null and xr_camera.is_inside_tree():
		return xr_camera.global_transform
	if xr_origin != null:
		var cam_loc := xr_camera.transform if xr_camera != null else Transform3D.IDENTITY
		return xr_origin.transform * cam_loc
	return Transform3D(Basis.IDENTITY, Vector3(-1.85, FIRST_PERSON_EYE_Y + _height_offset, 0.0))


func _get_camera_local_yaw() -> float:
	if xr_camera == null:
		return 0.0
	var cam_fwd_local := -xr_camera.transform.basis.z
	cam_fwd_local.y = 0.0
	if cam_fwd_local.length_squared() <= 1e-5:
		return 0.0
	cam_fwd_local = cam_fwd_local.normalized()
	return atan2(-cam_fwd_local.x, -cam_fwd_local.z)


func snap_behind_cue_ball(cue_pos: Vector3, aim_yaw: float, dist_behind: float = -1.0) -> void:
	_ensure_rig()
	var aim_dir_2d := Vector2(cos(aim_yaw), sin(aim_yaw))
	if aim_dir_2d.length_squared() < 1e-6:
		aim_dir_2d = Vector2(1.0, 0.0)
	else:
		aim_dir_2d = aim_dir_2d.normalized()

	var back_dir := -aim_dir_2d
	var req_dist := _preferred_shot_dist if dist_behind < 0.0 else dist_behind
	var min_clear_dist := _compute_rail_clear_distance(Vector2(cue_pos.x, cue_pos.z), back_dir)
	var eff_dist := clampf(maxf(req_dist, min_clear_dist), 0.78, 1.85)
	_active_orbit_dist = eff_dist

	var target_head_xz := Vector2(cue_pos.x, cue_pos.z) + back_dir * eff_dist
	target_head_xz.x = clampf(target_head_xz.x, -ROOM_BOUND_X, ROOM_BOUND_X)
	target_head_xz.y = clampf(target_head_xz.y, -ROOM_BOUND_Z, ROOM_BOUND_Z)

	# Explicit discrete 1-frame Comfort Teleport directly behind the cue ball.
	# Only triggered by initial spawn or explicit user A/X / Quick Bar action.
	# Compensate for player's real LOCAL head pose (position + yaw) inside XROrigin3D so
	# eyes ALWAYS land directly behind the cue ball at exact FIRST_PERSON_EYE_Y + _height_offset.
	var cam_local := xr_camera.transform if xr_camera != null else Transform3D.IDENTITY
	var cam_local_yaw := _get_camera_local_yaw()
	var desired_origin_rot_y := wrapf(aim_yaw_to_origin_rot_y(aim_yaw) - cam_local_yaw, -PI, PI)
	xr_origin.rotation = Vector3(0.0, desired_origin_rot_y, 0.0)

	var head_offset_world := xr_origin.basis * cam_local.origin
	xr_origin.position = Vector3(
		target_head_xz.x - head_offset_world.x,
		FIRST_PERSON_EYE_Y + _height_offset - cam_local.origin.y,
		target_head_xz.y - head_offset_world.z
	)


func orbit_around_cue_ball(cue_pos: Vector3, delta_yaw_rad: float) -> void:
	_ensure_rig()
	var head_before := get_head_world_position()
	var offset_xz := Vector2(head_before.x - cue_pos.x, head_before.z - cue_pos.z)
	if offset_xz.length() < 0.45:
		var fwd := -get_head_world_transform().basis.z
		var fwd_2d := Vector2(fwd.x, fwd.z)
		if fwd_2d.length_squared() < 1e-5:
			fwd_2d = Vector2(1.0, 0.0)
		else:
			fwd_2d = fwd_2d.normalized()
		offset_xz = -fwd_2d * DEFAULT_SHOT_DISTANCE

	var c := cos(delta_yaw_rad)
	var s := sin(delta_yaw_rad)
	# Godot rotate_y(+theta) maps (x, z) -> (x*cos + z*sin, -x*sin + z*cos).
	var rot_xz := Vector2(offset_xz.x * c + offset_xz.y * s, -offset_xz.x * s + offset_xz.y * c)
	var target_head_xz := Vector2(
		clampf(cue_pos.x + rot_xz.x, -ROOM_BOUND_X, ROOM_BOUND_X),
		clampf(cue_pos.z + rot_xz.y, -ROOM_BOUND_Z, ROOM_BOUND_Z)
	)

	var cam_local := xr_camera.transform if xr_camera != null else Transform3D.IDENTITY
	xr_origin.rotate_y(delta_yaw_rad)
	var head_offset_world := xr_origin.basis * cam_local.origin
	xr_origin.position = Vector3(
		target_head_xz.x - head_offset_world.x,
		FIRST_PERSON_EYE_Y + _height_offset - cam_local.origin.y,
		target_head_xz.y - head_offset_world.z
	)


func update_locomotion(delta: float, lock_left_stick: bool = false, lock_right_stick: bool = false) -> void:
	if not vr_active or xr_origin == null or xr_camera == null:
		return
	var dt := clampf(delta, 0.0, 0.05)

	var single_left := is_single_left_controller_mode()

	if not lock_left_stick and left_controller != null and uses_controller("left"):
		var l_stick := left_controller.get_vector2("primary")
		var l_grip_held := single_left and (left_controller.get_float("grip") >= 0.45)
		if l_grip_held:
			_apply_turn_and_height_stick(l_stick, dt, "left")
		else:
			if single_left and absf(l_stick.x) <= SNAP_TURN_RELEASE:
				_snap_turn_latched = false
			_apply_walk_stick(l_stick, dt)

	if not single_left and not lock_right_stick and right_controller != null and uses_controller("right"):
		var r_stick := right_controller.get_vector2("primary")
		_apply_turn_and_height_stick(r_stick, dt, "right")


func _apply_walk_stick(stick: Vector2, dt: float) -> void:
	var mag := stick.length()
	if mag <= WALK_DEADZONE:
		return
	var norm_mag := clampf((mag - WALK_DEADZONE) / (1.0 - WALK_DEADZONE), 0.0, 1.0)
	var curved := pow(norm_mag, 1.35)
	var dir_2d := stick / mag

	var cam_xf := xr_camera.global_transform
	var fwd := -cam_xf.basis.z
	fwd.y = 0.0
	if fwd.length_squared() > 1e-5:
		fwd = fwd.normalized()
	else:
		fwd = Vector3(1.0, 0.0, 0.0)
	var right := Vector3(-fwd.z, 0.0, fwd.x)

	var move_world := (fwd * dir_2d.y + right * dir_2d.x) * (curved * WALK_SPEED_MPS * dt)
	var head_now := xr_camera.global_position
	var next_head_xz := Vector2(head_now.x + move_world.x, head_now.z + move_world.z)
	var clamped_head_xz := clamp_xz_outside_table(next_head_xz, table_half_x, table_half_z)
	xr_origin.position.x += clamped_head_xz.x - head_now.x
	xr_origin.position.z += clamped_head_xz.y - head_now.z


func _apply_turn_and_height_stick(stick: Vector2, dt: float, haptic_hand: String) -> void:
	if not _snap_turn_latched:
		if absf(stick.x) >= SNAP_TURN_TRIGGER:
			_snap_turn_latched = true
			var turn_sign := -1.0 if stick.x > 0.0 else 1.0
			_snap_turn_around_head(deg_to_rad(SNAP_TURN_DEG) * turn_sign)
			pulse_hand(haptic_hand, 140.0, 0.16, 0.020)
	elif absf(stick.x) <= SNAP_TURN_RELEASE:
		_snap_turn_latched = false

	if absf(stick.y) > 0.22 and absf(stick.y) > absf(stick.x) * 1.15:
		var h_norm := signf(stick.y) * ((absf(stick.y) - 0.22) / 0.78)
		var next_h := clampf(_height_offset + h_norm * HEIGHT_ADJUST_SPEED * dt, MIN_HEIGHT_OFFSET, MAX_HEIGHT_OFFSET)
		if not is_equal_approx(next_h, _height_offset):
			_height_offset = next_h
			xr_origin.position.y = FIRST_PERSON_EYE_Y + _height_offset - _get_cam_local_y()
			height_offset_changed.emit(_height_offset)


func _snap_turn_around_head(delta_yaw_rad: float) -> void:
	if xr_origin == null or xr_camera == null:
		return
	var head_before := xr_camera.global_position
	xr_origin.rotate_y(delta_yaw_rad)
	var head_after := xr_camera.global_position
	xr_origin.position.x += (head_before.x - head_after.x)
	xr_origin.position.z += (head_before.z - head_after.z)


static func clamp_xz_outside_table(pos_xz: Vector2, half_x: float, half_z: float) -> Vector2:
	var rx := clampf(pos_xz.x, -ROOM_BOUND_X, ROOM_BOUND_X)
	var rz := clampf(pos_xz.y, -ROOM_BOUND_Z, ROOM_BOUND_Z)
	var bx := half_x + TABLE_CLEARANCE_M
	var bz := half_z + TABLE_CLEARANCE_M
	if absf(rx) < bx and absf(rz) < bz:
		var push_x := bx - absf(rx)
		var push_z := bz - absf(rz)
		if push_x < push_z:
			rx = bx * (1.0 if rx >= 0.0 else -1.0)
		else:
			rz = bz * (1.0 if rz >= 0.0 else -1.0)
	return Vector2(rx, rz)


func _compute_rail_clear_distance(origin_xz: Vector2, dir_xz: Vector2) -> float:
	var bx := table_half_x + TABLE_CLEARANCE_M + 0.06
	var bz := table_half_z + TABLE_CLEARANCE_M + 0.06
	if absf(origin_xz.x) >= bx or absf(origin_xz.y) >= bz:
		return 0.0
	var t_exit := INF
	if dir_xz.x > 1e-5:
		t_exit = minf(t_exit, (bx - origin_xz.x) / dir_xz.x)
	elif dir_xz.x < -1e-5:
		t_exit = minf(t_exit, (-bx - origin_xz.x) / dir_xz.x)
	if dir_xz.y > 1e-5:
		t_exit = minf(t_exit, (bz - origin_xz.y) / dir_xz.y)
	elif dir_xz.y < -1e-5:
		t_exit = minf(t_exit, (-bz - origin_xz.y) / dir_xz.y)
	if t_exit == INF:
		return DEFAULT_SHOT_DISTANCE
	return maxf(0.0, t_exit)


func pulse_hand(hand: String, frequency: float, amplitude: float, duration_sec: float) -> void:
	var amp := clampf(amplitude, 0.0, 1.0)
	var dur := clampf(duration_sec, 0.005, 1.0)
	var freq := clampf(frequency, 0.0, 300.0)
	if amp <= 0.005:
		return

	haptic_pulse_count += 1
	last_haptic_hand = hand
	last_haptic_amplitude = amp

	if xr_interface == null or not xr_interface.is_initialized():
		return
	if hand == "both":
		xr_interface.trigger_haptic_pulse("haptic", &"left_hand", freq, amp, dur, 0.0)
		xr_interface.trigger_haptic_pulse("haptic", &"right_hand", freq, amp, dur, 0.0)
	elif hand == "left":
		xr_interface.trigger_haptic_pulse("haptic", &"left_hand", freq, amp, dur, 0.0)
	else:
		xr_interface.trigger_haptic_pulse("haptic", &"right_hand", freq, amp, dur, 0.0)


func _configure_refresh_rate_and_foveation() -> void:
	if xr_interface == null:
		return

	var chosen_rate := 90.0
	if xr_interface.has_method("get_available_display_refresh_rates"):
		var rates_var: Variant = xr_interface.call("get_available_display_refresh_rates")
		if rates_var is Array and not (rates_var as Array).is_empty():
			var rates: Array = rates_var as Array
			var picked := _pick_preferred_refresh_rate(rates)
			if picked > 0.0:
				chosen_rate = picked

	target_refresh_rate = chosen_rate
	if "display_refresh_rate" in xr_interface:
		xr_interface.set("display_refresh_rate", chosen_rate)
	Engine.physics_ticks_per_second = int(round(chosen_rate))

	# Full 1.0x native Quest 2 stereo resolution eliminates blur & sub-pixel shimmer.
	render_target_size_multiplier = VR_RENDER_TARGET_MULTIPLIER
	if "render_target_size_multiplier" in xr_interface:
		xr_interface.set("render_target_size_multiplier", VR_RENDER_TARGET_MULTIPLIER)

	# Gentle LOW dynamic foveation (level 1, dynamic=true) preserves razor clarity
	# across the full Quest 2 lens while staying comfortably locked at 90 FPS.
	foveation_enabled = false
	foveation_level = VR_FOVEATION_LEVEL
	foveation_dynamic = true
	if xr_interface.has_method("is_foveation_supported") and bool(xr_interface.call("is_foveation_supported")):
		if "foveation_level" in xr_interface:
			xr_interface.set("foveation_level", foveation_level)
		if "foveation_dynamic" in xr_interface:
			xr_interface.set("foveation_dynamic", foveation_dynamic)
		foveation_enabled = true


static func _pick_preferred_refresh_rate(rates: Array) -> float:
	for preferred in [90.0, 80.0, 72.0]:
		for r_var in rates:
			var r := float(r_var)
			if absf(r - preferred) <= 1.0:
				return r
	var best := 0.0
	for r_var in rates:
		var r := float(r_var)
		if r > best and r <= 90.5:
			best = r
	return best if best > 0.0 else float(rates[0])


func _configure_play_area() -> void:
	# In Godot OpenXR, XR_PLAY_AREA_SITTING selects XR_REFERENCE_SPACE_TYPE_LOCAL
	# (eye-level origin matching project.godot openxr/reference_space=1) and avoids
	# invalid STAGE transforms on Quest 2 without a floor guardian boundary.
	preferred_play_area_mode = XRInterface.XR_PLAY_AREA_SITTING
	if xr_interface == null:
		return
	if xr_interface.supports_play_area_mode(XRInterface.XR_PLAY_AREA_SITTING):
		xr_interface.set_play_area_mode(XRInterface.XR_PLAY_AREA_SITTING)
