class_name VrCueController
extends Node3D

## Zero-Nausea, Quest-Home-Stability VR billiard controller supporting Single
## Right-Controller, Single Left-Controller, and Dual Touch Controller play.
##
## Control Mapping:
## - Thumbstick Left/Right: Non-linear precision aim around cue ball ONLY —
##   XROrigin3D stays 100% statically anchored in world space (zero nausea, zero jitter!).
## - Hold Grip + Thumbstick: Cue-ball English / Spin (tip_x, tip_y); Stick Click resets tip.
## - Hold Trigger: Lock aim & show in-world Power Bar; pull physically back (0..0.30m)
##   OR push Thumbstick Down to dial power (0.5..10.5 m/s), push through or release >=0.04m
##   to shoot; release <0.04m safely cancels.
## - A (Right) / X (Left): Explicit 1-frame Comfort Snap right behind the cue ball.
## - B (Right) / Y (Left) / Menu: Toggle 3D Floating Menu 1.05m in front of face.
## - Quick Bar Laser: Shown ONLY when deliberately aiming up at Quick Bar, Menu, or BIH.

const MIN_POWER := 0.5
const MAX_POWER := 10.5
const MAX_PULL_M := 0.30
const MIN_PULL_FIRE_M := 0.04
const CANCEL_PULL_M := 0.04
const RATCHET_STEP_MPS := 0.60
const TRIGGER_PRESS_THRESH := 0.55
const TRIGGER_RELEASE_THRESH := 0.35
const GRIP_HOLD_THRESH := 0.45
const MENU_CLICK_THRESH := 0.60

const STICK_DEADZONE := 0.14
const AIM_MIN_RAD_PER_SEC := 0.18
const AIM_MAX_RAD_PER_SEC := 1.35
const DIST_ADJUST_SPEED_MPS := 0.55
const STICK_PULL_SPEED_MPS := 0.38
const SPIN_ADJUST_RATE := 0.85
const SPIN_DETENT_RADIUS := 0.065

var _session: VrSessionManager = null
var _world_ui: VrWorldUi = null
var _main: Node = null

# Lightweight 3D controller visuals (zero GPUParticles3D, zero shadow casters).
var _left_ring: MeshInstance3D = null
var _left_ring_mat: StandardMaterial3D = null
var _right_ring: MeshInstance3D = null
var _right_ring_mat: StandardMaterial3D = null
var _laser_beam: MeshInstance3D = null
var _laser_mat: StandardMaterial3D = null
var _laser_dot: MeshInstance3D = null
var _laser_dot_mat: StandardMaterial3D = null

# In-world glowing Shot Power Bar floating right above the cue ball while CHARGING.
var _power_bar_root: Node3D = null
var _power_bar_fill: MeshInstance3D = null
var _power_bar_fill_mat: StandardMaterial3D = null

# Per-hand controller trigger & button edge-detection states.
var _prev_trig_held: Dictionary = {"left": false, "right": false}
var _prev_menu_click: Dictionary = {"left": false, "right": false}
var _prev_r_a: bool = false
var _prev_r_b: bool = false
var _prev_l_x: bool = false
var _prev_l_y: bool = false
var _prev_l_stick_click: bool = false
var _prev_r_stick_click: bool = false
var _spin_in_center_detent: bool = true

# Optional headless test controller input overrides.
var _test_ctrl_inputs: Dictionary = {}

# Locked-rail stroke state (supports physical pull-back + thumbstick power fallback).
var _charging: bool = false
var _charging_hand_side: String = "left"
var _stroke_fired_this_hold: bool = false
var _locked_aim_dir: Vector3 = Vector3(1.0, 0.0, 0.0)
var _stroke_anchor_pos: Vector3 = Vector3.ZERO
var _physical_pullback_m: float = 0.0
var _stick_pullback_m: float = 0.0
var _current_pullback_m: float = 0.0
var _peak_phys_pullback_m: float = 0.0
var _prev_axis_proj: float = 0.0
var _smooth_fwd_vel: float = 0.0
var _peak_fwd_vel: float = 0.0
var _last_ratchet_bucket: int = 0
var _live_charge_speed: float = MIN_POWER


func setup(session: VrSessionManager, world_ui: VrWorldUi, main_node: Node) -> void:
	_session = session
	_world_ui = world_ui
	_main = main_node
	_build_visuals()


func set_test_controller_input(side: String, data: Dictionary) -> void:
	_test_ctrl_inputs[side] = data.duplicate(true)


func clear_test_controller_inputs() -> void:
	_test_ctrl_inputs.clear()


func is_two_handed_aiming() -> bool:
	return false


func is_charging_stroke() -> bool:
	return _charging


func is_laser_visible() -> bool:
	return _laser_beam != null and _laser_beam.visible


func get_current_pullback_m() -> float:
	return _current_pullback_m


func get_charging_hand_side() -> String:
	return _charging_hand_side


static func compute_aim_angular_speed(stick_x: float) -> float:
	var ax := absf(stick_x)
	if ax <= STICK_DEADZONE:
		return 0.0
	var norm := clampf((ax - STICK_DEADZONE) / (1.0 - STICK_DEADZONE), 0.0, 1.0)
	var curved := pow(norm, 2.2)
	var mag := lerpf(AIM_MIN_RAD_PER_SEC, AIM_MAX_RAD_PER_SEC, curved) * minf(1.0, norm * 2.5)
	return signf(stick_x) * mag


static func map_pullback_to_speed(pullback_m: float, min_power: float = MIN_POWER, max_power: float = MAX_POWER) -> float:
	var t := clampf(pullback_m / MAX_PULL_M, 0.0, 1.0)
	# Blended linear-quadratic curve gives surgical soft touch at low pullback
	# and full break power at 0.30 m pullback.
	var shaped := lerpf(t, t * t, 0.35)
	return clampf(lerpf(min_power, max_power, shaped), min_power, max_power)


static func compute_push_through_speed(
	peak_pullback_m: float,
	peak_forward_vel_mps: float,
	min_power: float = MIN_POWER,
	max_power: float = MAX_POWER
) -> float:
	var pull_speed := map_pullback_to_speed(peak_pullback_m, min_power, max_power)
	var vel_speed := clampf(peak_forward_vel_mps * 3.8, min_power, max_power)
	return clampf(pull_speed * 0.55 + vel_speed * 0.45, min_power, max_power)


static func compute_power_bar_color(ratio: float) -> Color:
	var r := clampf(ratio, 0.0, 1.0)
	if r < 0.45:
		return Color(0.24, 0.94, 0.68).lerp(Color(1.0, 0.84, 0.24), r / 0.45)
	return Color(1.0, 0.84, 0.24).lerp(Color(1.0, 0.28, 0.16), (r - 0.45) / 0.55)


func _build_visuals() -> void:
	if _session == null:
		return

	if _session.left_controller != null and _left_ring == null:
		var l_torus := TorusMesh.new()
		l_torus.outer_radius = 0.015
		l_torus.inner_radius = 0.011
		l_torus.rings = 16
		l_torus.ring_segments = 8
		_left_ring_mat = _make_unshaded_mat(Color(0.32, 0.88, 0.96, 0.38))
		_left_ring = MeshInstance3D.new()
		_left_ring.name = "VrLeftBridgeRing"
		_left_ring.mesh = l_torus
		_left_ring.material_override = _left_ring_mat
		_left_ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		_left_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_session.left_controller.add_child(_left_ring)

	if _session.right_controller != null and _right_ring == null:
		var r_torus := TorusMesh.new()
		r_torus.outer_radius = 0.015
		r_torus.inner_radius = 0.011
		r_torus.rings = 16
		r_torus.ring_segments = 8
		_right_ring_mat = _make_unshaded_mat(Color(0.96, 0.84, 0.42, 0.38))
		_right_ring = MeshInstance3D.new()
		_right_ring.name = "VrRightGripRing"
		_right_ring.mesh = r_torus
		_right_ring.material_override = _right_ring_mat
		_right_ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		_right_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_session.right_controller.add_child(_right_ring)

	if _laser_beam == null:
		var cyl := CylinderMesh.new()
		cyl.top_radius = 0.0020
		cyl.bottom_radius = 0.0024
		cyl.height = 1.0
		cyl.radial_segments = 8
		_laser_mat = _make_unshaded_mat(Color(0.45, 0.94, 1.0, 0.85))
		_laser_beam = MeshInstance3D.new()
		_laser_beam.name = "VrLaserBeam"
		_laser_beam.mesh = cyl
		_laser_beam.material_override = _laser_mat
		_laser_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_laser_beam.visible = false
		add_child(_laser_beam)

	if _laser_dot == null:
		var sph := SphereMesh.new()
		sph.radius = 0.010
		sph.height = 0.020
		sph.radial_segments = 10
		sph.rings = 6
		_laser_dot_mat = _make_unshaded_mat(Color(0.82, 0.98, 1.0, 0.95))
		_laser_dot = MeshInstance3D.new()
		_laser_dot.name = "VrLaserDot"
		_laser_dot.mesh = sph
		_laser_dot.material_override = _laser_dot_mat
		_laser_dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_laser_dot.visible = false
		add_child(_laser_dot)

	if _power_bar_root == null:
		_power_bar_root = Node3D.new()
		_power_bar_root.name = "VrShotPowerBar"
		_power_bar_root.visible = false
		add_child(_power_bar_root)

		var bg_box := BoxMesh.new()
		bg_box.size = Vector3(0.32, 0.020, 0.014)
		var bg_mi := MeshInstance3D.new()
		bg_mi.name = "PowerBarBg"
		bg_mi.mesh = bg_box
		bg_mi.material_override = _make_unshaded_mat(Color(0.05, 0.08, 0.12, 0.86))
		bg_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_power_bar_root.add_child(bg_mi)

		var fill_box := BoxMesh.new()
		fill_box.size = Vector3(0.30, 0.014, 0.016)
		_power_bar_fill_mat = _make_unshaded_mat(Color(0.28, 0.96, 0.70, 0.96))
		_power_bar_fill = MeshInstance3D.new()
		_power_bar_fill.name = "PowerBarFill"
		_power_bar_fill.mesh = fill_box
		_power_bar_fill.material_override = _power_bar_fill_mat
		_power_bar_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_power_bar_root.add_child(_power_bar_fill)


func _make_unshaded_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = col
	m.no_depth_test = false
	return m


func _read_ctrl_float(ctrl: XRController3D, side: String, input_name: String) -> float:
	if _test_ctrl_inputs.has(side):
		var d: Dictionary = _test_ctrl_inputs[side]
		if d.has(input_name):
			return float(d[input_name])
	return ctrl.get_float(input_name) if ctrl != null else 0.0


func _read_ctrl_button(ctrl: XRController3D, side: String, btn_name: String) -> bool:
	if _test_ctrl_inputs.has(side):
		var d: Dictionary = _test_ctrl_inputs[side]
		if d.has(btn_name):
			return bool(d[btn_name])
	return ctrl.is_button_pressed(btn_name) if ctrl != null else false


func _read_ctrl_vec2(ctrl: XRController3D, side: String, input_name: String) -> Vector2:
	if _test_ctrl_inputs.has(side):
		var d: Dictionary = _test_ctrl_inputs[side]
		if d.has(input_name):
			return d[input_name] as Vector2
	return ctrl.get_vector2(input_name) if ctrl != null else Vector2.ZERO


func _read_ctrl_pos(ctrl: XRController3D, side: String) -> Vector3:
	if _test_ctrl_inputs.has(side):
		var d: Dictionary = _test_ctrl_inputs[side]
		if d.has("pos"):
			return d["pos"] as Vector3
	return ctrl.global_position if ctrl != null else Vector3.ZERO


func _read_ctrl_dir(ctrl: XRController3D, side: String) -> Vector3:
	if _test_ctrl_inputs.has(side):
		var d: Dictionary = _test_ctrl_inputs[side]
		if d.has("dir"):
			var v: Vector3 = d["dir"] as Vector3
			return v.normalized() if v.length_squared() > 1e-6 else Vector3(0.0, 0.0, -1.0)
	return (-ctrl.global_basis.z).normalized() if ctrl != null else Vector3(0.0, 0.0, -1.0)


func _build_hand_source(side: String) -> Dictionary:
	var bare := _session.uses_bare_hand(side)
	var ctrl := _session.left_controller if side == "left" else _session.right_controller
	var use_ctrl := _session.uses_controller(side)

	if use_ctrl and ctrl != null:
		var trig := _read_ctrl_float(ctrl, side, "trigger")
		var grip := _read_ctrl_float(ctrl, side, "grip")
		var stick := _read_ctrl_vec2(ctrl, side, "primary")
		var prev_held := bool(_prev_trig_held.get(side, false))
		var held := prev_held
		if not held and trig >= TRIGGER_PRESS_THRESH:
			held = true
		elif held and trig < TRIGGER_RELEASE_THRESH:
			held = false
		var just_pressed := held and not prev_held
		var just_released := (not held) and prev_held
		_prev_trig_held[side] = held

		var raw_click := _read_ctrl_button(ctrl, side, "trigger_click") or trig >= MENU_CLICK_THRESH
		var prev_click := bool(_prev_menu_click.get(side, false))
		var menu_click := raw_click and not prev_click
		_prev_menu_click[side] = raw_click

		var pos := _read_ctrl_pos(ctrl, side)
		var dir := _read_ctrl_dir(ctrl, side)
		return {
			"side": side,
			"active": true,
			"is_bare_hand": false,
			"pos": pos,
			"ray_origin": pos,
			"ray_dir": dir,
			"primary_held": held,
			"primary_just_pressed": just_pressed,
			"primary_just_released": just_released,
			"menu_click": menu_click,
			"middle_just_pressed": false,
			"trig": trig,
			"grip": grip,
			"stick": stick,
		}

	if bare and _session.hand_tracker != null:
		var hs := _session.hand_tracker.get_hand_state(side)
		_prev_trig_held[side] = false
		_prev_menu_click[side] = false
		return {
			"side": side,
			"active": true,
			"is_bare_hand": true,
			"pos": hs.get("pinch_mid_world", Vector3.ZERO),
			"ray_origin": hs.get("aim_origin_world", Vector3.ZERO),
			"ray_dir": hs.get("aim_dir_world", Vector3(0.0, 0.0, -1.0)),
			"primary_held": bool(hs.get("index_pinch", false)),
			"primary_just_pressed": bool(hs.get("index_pinch_just_pressed", false)),
			"primary_just_released": bool(hs.get("index_pinch_just_released", false)),
			"menu_click": bool(hs.get("index_pinch_just_pressed", false)),
			"middle_just_pressed": bool(hs.get("middle_pinch_just_pressed", false)),
			"trig": float(hs.get("index_pinch_strength", 0.0)),
			"grip": 0.0,
			"stick": Vector2.ZERO,
		}

	_prev_trig_held[side] = false
	_prev_menu_click[side] = false
	return {
		"side": side,
		"active": false,
		"is_bare_hand": false,
		"pos": Vector3.ZERO,
		"ray_origin": Vector3.ZERO,
		"ray_dir": Vector3(0.0, 0.0, -1.0),
		"primary_held": false,
		"primary_just_pressed": false,
		"primary_just_released": false,
		"menu_click": false,
		"middle_just_pressed": false,
		"trig": 0.0,
		"grip": 0.0,
		"stick": Vector2.ZERO,
	}


func _pulse_if_controller(side: String, freq: float, amp: float, dur: float) -> void:
	if _session != null and _session.uses_controller(side):
		_session.pulse_hand(side, freq, amp, dur)


func update_vr(delta: float, force_for_test: bool = false) -> void:
	if _session == null or _main == null:
		return
	if not force_for_test and not _session.is_vr_active():
		return
	var dt := clampf(delta, 0.0001, 0.05)

	if _session.hand_tracker != null:
		_session.hand_tracker.update_tracking(dt, _session.get_head_world_transform())
	_session.log_controller_diag(dt)

	var l_ctrl := _session.left_controller
	var r_ctrl := _session.right_controller
	if l_ctrl == null or r_ctrl == null:
		return

	var left_src := _build_hand_source("left")
	var right_src := _build_hand_source("right")

	var l_use_ctrl := bool(left_src["active"]) and not bool(left_src["is_bare_hand"])
	var r_use_ctrl := bool(right_src["active"]) and not bool(right_src["is_bare_hand"])
	var single_left := l_use_ctrl and not r_use_ctrl
	var single_right := r_use_ctrl and not l_use_ctrl

	if _left_ring != null:
		_left_ring.visible = l_use_ctrl
	if _right_ring != null:
		_right_ring.visible = r_use_ctrl

	# Face buttons & thumbstick clicks.
	var r_a := _read_ctrl_button(r_ctrl, "right", "ax_button") if r_use_ctrl else false
	var r_b := _read_ctrl_button(r_ctrl, "right", "by_button") if r_use_ctrl else false
	var l_x := _read_ctrl_button(l_ctrl, "left", "ax_button") if l_use_ctrl else false
	var l_y := (_read_ctrl_button(l_ctrl, "left", "by_button") or _read_ctrl_button(l_ctrl, "left", "menu_button")) if l_use_ctrl else false
	var l_stick_click := _read_ctrl_button(l_ctrl, "left", "primary_click") if l_use_ctrl else false
	var r_stick_click := _read_ctrl_button(r_ctrl, "right", "primary_click") if r_use_ctrl else false

	var r_a_pressed := r_a and not _prev_r_a
	var r_b_pressed := r_b and not _prev_r_b
	var l_x_pressed := l_x and not _prev_l_x
	var l_y_pressed := l_y and not _prev_l_y
	var l_stick_clicked := l_stick_click and not _prev_l_stick_click
	var r_stick_clicked := r_stick_click and not _prev_r_stick_click

	_prev_r_a = r_a
	_prev_r_b = r_b
	_prev_l_x = l_x
	_prev_l_y = l_y
	_prev_l_stick_click = l_stick_click
	_prev_r_stick_click = r_stick_click

	# 1. Y (Left) / B (Right) / Menu Button -> Toggle 3D Floating Menu 1.05m in front of face.
	var toggle_menu_pressed := (
		l_y_pressed
		or r_b_pressed
		or (bool(left_src["is_bare_hand"]) and bool(left_src["middle_just_pressed"]))
	)
	if toggle_menu_pressed and _world_ui != null:
		if _charging:
			_cancel_stroke(false)
		_world_ui.toggle_menu(_session.get_head_world_transform())
		_pulse_if_controller("left" if (l_y_pressed or single_left) else "right", 150.0, 0.25, 0.025)

	var menu_open := (_world_ui != null and _world_ui.is_menu_open())
	var can_aim := bool(_main.call("vr_can_player_aim"))
	var is_bih := bool(_main.call("vr_is_ball_in_hand"))

	# 2. 3D Floating Menu laser interaction (bright cyan ray + Trigger to click).
	if menu_open:
		_hide_power_bar()
		if _world_ui != null:
			_world_ui.set_quick_bar_hover_uv(Vector2(-1.0, -1.0), false)
		_process_menu_laser(right_src, left_src, single_left)
		_update_ring_colors(false, false, single_left)
		return

	# 3. X (Left) / A (Right) -> Instant First-Person Recenter behind the cue ball.
	var recenter_pressed := (
		l_x_pressed
		or r_a_pressed
		or (bool(right_src["is_bare_hand"]) and bool(right_src["middle_just_pressed"]))
	)
	if recenter_pressed:
		var cue_pos_r: Vector3 = _main.call("vr_get_cue_ball_pos")
		var yaw_r := float(_main.call("vr_get_aim_yaw"))
		_session.snap_behind_cue_ball(cue_pos_r, yaw_r)
		_pulse_if_controller("left" if (l_x_pressed or single_left) else "right", 145.0, 0.24, 0.025)

	# 4. Quick Bar laser ONLY when NOT charging and deliberately aiming UP at the Quick Bar.
	if not _charging and _world_ui != null:
		if _process_quick_bar_laser(right_src, left_src, single_left):
			_hide_power_bar()
			_update_ring_colors(false, false, single_left)
			return

	# Determine primary stroke/BIH controller:
	# - Single-Left mode: Left Controller
	# - Single-Right or Dual mode: Right Controller
	var primary_src: Dictionary = right_src
	if single_left or (not bool(right_src["active"]) and bool(left_src["active"])):
		primary_src = left_src

	# 5. Ball-in-Hand raycast placement.
	if is_bih:
		_hide_power_bar()
		if _charging:
			_cancel_stroke(false)
		_process_ball_in_hand(primary_src)
		_update_ring_colors(false, false, single_left)
		return

	# 6. Aiming & Locked-Rail Shooting (ZERO passive hand-ray aiming on table!).
	if not can_aim:
		if _charging:
			_cancel_stroke(false)
		_hide_laser()
		_hide_power_bar()
		_update_ring_colors(false, false, single_left)
		return

	# 6a. Stick Click resets cue-ball English/Spin to center (0, 0).
	if (l_stick_clicked or r_stick_clicked) and not _charging:
		_main.call("vr_reset_tip")
		_spin_in_center_detent = true
		_pulse_if_controller("left" if l_stick_clicked else "right", 170.0, 0.30, 0.025)

	# 6b. Locked-Rail Stroke state machine (Trigger Hold + Physical Pull-Back OR Stick Power).
	var stroke_src: Dictionary = primary_src
	if _charging:
		stroke_src = left_src if _charging_hand_side == "left" else right_src

	if not bool(stroke_src["active"]):
		if _charging:
			_cancel_stroke(false)
	else:
		var held := bool(stroke_src["primary_held"])
		var just_pressed := bool(stroke_src["primary_just_pressed"])
		var just_released := bool(stroke_src["primary_just_released"])

		if just_pressed and not _charging:
			_begin_stroke(stroke_src)
		elif _charging and held:
			var charge_stick := _pick_power_stick(left_src, right_src, single_left, single_right)
			_update_stroke(stroke_src, charge_stick, dt)
		elif just_released:
			if _stroke_fired_this_hold:
				_stroke_fired_this_hold = false
			elif _charging:
				_finish_stroke_on_release()

	# 6c. Locked First-Person Thumbstick Aiming / Lean Distance / Grip+Stick English
	# ONLY when not mid-stroke; moving controller in mid-air NEVER rotates the cue!
	var spin_mode := false
	if not _charging:
		_hide_laser()
		_hide_power_bar()
		spin_mode = _process_thumbstick_controls(left_src, right_src, single_left, single_right, dt)
	else:
		_hide_laser()
		_update_power_bar_visual()

	_update_ring_colors(spin_mode, _charging, single_left)


func _pick_power_stick(left_src: Dictionary, right_src: Dictionary, single_left: bool, single_right: bool) -> Vector2:
	var l_stick: Vector2 = left_src["stick"] if bool(left_src["active"]) and not bool(left_src["is_bare_hand"]) else Vector2.ZERO
	var r_stick: Vector2 = right_src["stick"] if bool(right_src["active"]) and not bool(right_src["is_bare_hand"]) else Vector2.ZERO
	if single_left:
		return l_stick
	if single_right:
		return r_stick
	return l_stick if absf(l_stick.y) >= absf(r_stick.y) else r_stick


func _process_thumbstick_controls(
	left_src: Dictionary,
	right_src: Dictionary,
	single_left: bool,
	single_right: bool,
	dt: float
) -> bool:
	var l_ctrl_ok := bool(left_src["active"]) and not bool(left_src["is_bare_hand"])
	var r_ctrl_ok := bool(right_src["active"]) and not bool(right_src["is_bare_hand"])
	if not l_ctrl_ok and not r_ctrl_ok:
		return false

	var l_stick: Vector2 = left_src["stick"] if l_ctrl_ok else Vector2.ZERO
	var r_stick: Vector2 = right_src["stick"] if r_ctrl_ok else Vector2.ZERO
	var l_grip := l_ctrl_ok and float(left_src["grip"]) >= GRIP_HOLD_THRESH
	var r_grip := r_ctrl_ok and float(right_src["grip"]) >= GRIP_HOLD_THRESH

	# Hold Grip + Thumbstick -> Cue-ball English / Spin adjustment!
	if l_grip or r_grip:
		var spin_side := "left" if (l_grip and (single_left or not r_grip or l_stick.length_squared() >= r_stick.length_squared())) else "right"
		var spin_stick := l_stick if spin_side == "left" else r_stick
		if spin_stick.length() > STICK_DEADZONE:
			var tip_v: Vector2 = _main.call("vr_adjust_tip", spin_stick.x * SPIN_ADJUST_RATE * dt, spin_stick.y * SPIN_ADJUST_RATE * dt)
			var now_center := (tip_v.length() <= SPIN_DETENT_RADIUS)
			if now_center and not _spin_in_center_detent:
				_main.call("vr_reset_tip")
				_pulse_if_controller(spin_side, 180.0, 0.28, 0.022)
			_spin_in_center_detent = now_center
		return true

	# Otherwise: Primary Thumbstick Left/Right rotates aim_yaw ONLY around the cue ball.
	# NEVER move or rotate XROrigin3D during thumbstick aiming (100% static world,
	# zero motion sickness, zero jitter!). Up/Down stays idle outside Grip/Trigger.
	var active_stick := Vector2.ZERO
	if single_left:
		active_stick = l_stick
	elif single_right:
		active_stick = r_stick
	else:
		active_stick = l_stick if l_stick.length_squared() >= r_stick.length_squared() else r_stick

	var yaw_rate := compute_aim_angular_speed(active_stick.x)
	if absf(yaw_rate) > 1e-5:
		var current_yaw := float(_main.call("vr_get_aim_yaw"))
		var next_yaw := wrapf(current_yaw + yaw_rate * dt, -PI, PI)
		_main.call("vr_set_aim", next_yaw, -1.0)

	return false


func _pick_ui_pointer(right_src: Dictionary, left_src: Dictionary, single_left: bool, hit_fn: Callable, require_upward: bool = false) -> Dictionary:
	var first := left_src if single_left else right_src
	var second := right_src if single_left else left_src

	if bool(first["active"]):
		var dir1: Vector3 = first["ray_dir"]
		if not require_upward or dir1.y > -0.10:
			var h1: Dictionary = hit_fn.call(first["ray_origin"], dir1)
			if bool(h1.get("hit", false)):
				return {"src": first, "hit_info": h1}
	if bool(second["active"]):
		var dir2: Vector3 = second["ray_dir"]
		if not require_upward or dir2.y > -0.10:
			var h2: Dictionary = hit_fn.call(second["ray_origin"], dir2)
			if bool(h2.get("hit", false)):
				return {"src": second, "hit_info": h2}

	var fallback := first if bool(first["active"]) else second
	return {"src": fallback, "hit_info": {"hit": false}}


func _process_menu_laser(right_src: Dictionary, left_src: Dictionary, single_left: bool) -> void:
	var picked := _pick_ui_pointer(right_src, left_src, single_left, Callable(_world_ui, "intersect_menu_ray"), false)
	var src: Dictionary = picked["src"]
	var hit_info: Dictionary = picked["hit_info"]
	if not bool(src["active"]):
		_world_ui.set_menu_hover_uv(Vector2(-1.0, -1.0), false)
		_hide_laser()
		return

	var is_hit := bool(hit_info.get("hit", false))
	_world_ui.set_menu_hover_uv(hit_info.get("uv", Vector2(-1.0, -1.0)), is_hit)
	var ray_o: Vector3 = src["ray_origin"]
	var ray_d: Vector3 = src["ray_dir"]
	if is_hit:
		var hp: Vector3 = hit_info["world_pos"]
		_show_laser(ray_o, hp, Color(0.32, 0.96, 1.0, 0.94), true)
		if bool(src["menu_click"]):
			if _world_ui.click_hovered_button():
				_pulse_if_controller(str(src["side"]), 180.0, 0.32, 0.025)
	else:
		_show_laser(ray_o, ray_o + ray_d * 2.2, Color(0.42, 0.88, 1.0, 0.45), false)


func _process_quick_bar_laser(right_src: Dictionary, left_src: Dictionary, single_left: bool) -> bool:
	var picked := _pick_ui_pointer(right_src, left_src, single_left, Callable(_world_ui, "intersect_quick_bar_ray"), true)
	var src: Dictionary = picked["src"]
	var hit_info: Dictionary = picked["hit_info"]
	var is_hit := bool(src["active"]) and bool(hit_info.get("hit", false))
	_world_ui.set_quick_bar_hover_uv(hit_info.get("uv", Vector2(-1.0, -1.0)), is_hit)
	if not is_hit:
		return false

	var ray_o: Vector3 = src["ray_origin"]
	var hp: Vector3 = hit_info["world_pos"]
	_show_laser(ray_o, hp, Color(0.38, 0.96, 1.0, 0.92), true)
	if bool(src["menu_click"]):
		if _world_ui.click_hovered_quick_button():
			_pulse_if_controller(str(src["side"]), 180.0, 0.32, 0.025)
	return true


func _begin_stroke(stroke_src: Dictionary) -> void:
	if not bool(_main.call("vr_begin_charge", MIN_POWER)):
		return
	var yaw := float(_main.call("vr_get_aim_yaw"))
	_charging = true
	_charging_hand_side = str(stroke_src["side"])
	_stroke_fired_this_hold = false
	_locked_aim_dir = Vector3(cos(yaw), 0.0, sin(yaw)).normalized()
	_stroke_anchor_pos = stroke_src["pos"]
	_physical_pullback_m = 0.0
	_stick_pullback_m = 0.0
	_current_pullback_m = 0.0
	_peak_phys_pullback_m = 0.0
	_prev_axis_proj = 0.0
	_smooth_fwd_vel = 0.0
	_peak_fwd_vel = 0.0
	_last_ratchet_bucket = 0
	_live_charge_speed = MIN_POWER
	_pulse_if_controller(_charging_hand_side, 150.0, 0.24, 0.025)


func _update_stroke(stroke_src: Dictionary, charge_stick: Vector2, dt: float) -> void:
	# 1. Physical Pull-Back along locked cue rail.
	var stroke_pos: Vector3 = stroke_src["pos"]
	var disp := stroke_pos - _stroke_anchor_pos
	var axis_proj := disp.dot(-_locked_aim_dir)
	var raw_fwd_vel := (_prev_axis_proj - axis_proj) / maxf(dt, 0.002)
	_prev_axis_proj = axis_proj
	_smooth_fwd_vel = lerpf(_smooth_fwd_vel, raw_fwd_vel, 1.0 - exp(-28.0 * dt))

	if axis_proj > _peak_phys_pullback_m:
		_peak_phys_pullback_m = axis_proj
	if _peak_phys_pullback_m >= MIN_PULL_FIRE_M and _smooth_fwd_vel > _peak_fwd_vel:
		_peak_fwd_vel = _smooth_fwd_vel
	_physical_pullback_m = clampf(axis_proj, 0.0, MAX_PULL_M)

	# 2. Thumbstick Power Fallback (for effortless seated play while holding Trigger).
	if absf(charge_stick.y) > STICK_DEADZONE:
		var y_norm := (absf(charge_stick.y) - STICK_DEADZONE) / (1.0 - STICK_DEADZONE)
		if charge_stick.y < 0.0:
			# Stick DOWN pulls cue back (increases power).
			_stick_pullback_m = clampf(_stick_pullback_m + y_norm * STICK_PULL_SPEED_MPS * dt, 0.0, MAX_PULL_M)
		else:
			# Stick UP eases cue forward (reduces power).
			_stick_pullback_m = clampf(_stick_pullback_m - y_norm * STICK_PULL_SPEED_MPS * dt, 0.0, MAX_PULL_M)

	_current_pullback_m = clampf(maxf(_physical_pullback_m, _stick_pullback_m), 0.0, MAX_PULL_M)
	_live_charge_speed = map_pullback_to_speed(_current_pullback_m)
	_main.call("vr_update_charge", _live_charge_speed)

	# Tactile ratchet ticks every 0.6 m/s while pulling back.
	var bucket := int(floor(_live_charge_speed / RATCHET_STEP_MPS))
	if bucket != _last_ratchet_bucket and _current_pullback_m > 0.015:
		_last_ratchet_bucket = bucket
		var ratio := clampf(_current_pullback_m / MAX_PULL_M, 0.0, 1.0)
		_pulse_if_controller(_charging_hand_side, 160.0 + ratio * 60.0, clampf(0.18 + ratio * 0.45, 0.18, 0.65), 0.022)

	# Physical Push-Through Strike: pulled physically back >= 4cm, then pushed forward past anchor!
	if (
		_peak_phys_pullback_m >= MIN_PULL_FIRE_M
		and _stick_pullback_m < MIN_PULL_FIRE_M
		and axis_proj <= 0.008
		and _smooth_fwd_vel >= 0.18
	):
		var fire_speed := compute_push_through_speed(_peak_phys_pullback_m, _peak_fwd_vel)
		_execute_stroke_fire(fire_speed)
		_stroke_fired_this_hold = true


func _finish_stroke_on_release() -> void:
	if _current_pullback_m >= CANCEL_PULL_M:
		var fire_speed := map_pullback_to_speed(_current_pullback_m)
		_execute_stroke_fire(fire_speed)
	elif _peak_phys_pullback_m >= MIN_PULL_FIRE_M and _smooth_fwd_vel >= 0.15:
		var fire_speed := map_pullback_to_speed(_peak_phys_pullback_m * 0.90)
		_execute_stroke_fire(fire_speed)
	else:
		_cancel_stroke(true)


func _execute_stroke_fire(speed_mps: float) -> void:
	_charging = false
	_physical_pullback_m = 0.0
	_stick_pullback_m = 0.0
	_current_pullback_m = 0.0
	_peak_phys_pullback_m = 0.0
	_hide_power_bar()
	var spd_norm := clampf((speed_mps - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0)
	var main_amp := clampf(0.35 + spd_norm * 0.60, 0.35, 0.95)
	var other_side := "right" if _charging_hand_side == "left" else "left"
	_pulse_if_controller(_charging_hand_side, 120.0 + spd_norm * 80.0, main_amp, 0.055)
	_pulse_if_controller(other_side, 100.0 + spd_norm * 50.0, main_amp * 0.52, 0.040)
	_main.call("vr_fire_shot", speed_mps)


func _cancel_stroke(with_haptic: bool) -> void:
	_charging = false
	_physical_pullback_m = 0.0
	_stick_pullback_m = 0.0
	_current_pullback_m = 0.0
	_peak_phys_pullback_m = 0.0
	_hide_power_bar()
	if _main != null:
		_main.call("vr_cancel_charge")
	if with_haptic:
		_pulse_if_controller(_charging_hand_side, 90.0, 0.14, 0.022)


func _process_ball_in_hand(primary_src: Dictionary) -> void:
	if not bool(primary_src["active"]):
		_hide_laser()
		return
	var ball_r := float(_main.call("vr_get_ball_radius"))
	var ray_origin: Vector3 = primary_src["ray_origin"]
	var ray_dir: Vector3 = primary_src["ray_dir"]
	var plane := Plane(Vector3.UP, ball_r)
	var hit: Variant = plane.intersects_ray(ray_origin, ray_dir)
	if hit is Vector3:
		var hp := hit as Vector3
		var valid_now := bool(_main.call("vr_update_ball_in_hand_world", hp))
		var col := Color(0.24, 0.98, 0.56, 0.90) if valid_now else Color(1.0, 0.30, 0.28, 0.90)
		_show_laser(ray_origin, hp, col, true)
	else:
		_show_laser(ray_origin, ray_origin + ray_dir * 2.0, Color(0.75, 0.85, 0.95, 0.45), false)

	if bool(primary_src["menu_click"]):
		if bool(_main.call("vr_confirm_ball_in_hand")):
			_pulse_if_controller(str(primary_src["side"]), 180.0, 0.36, 0.035)
		else:
			_pulse_if_controller(str(primary_src["side"]), 85.0, 0.30, 0.050)


func _show_laser(start_pos: Vector3, end_pos: Vector3, col: Color, show_dot: bool) -> void:
	if _laser_beam == null:
		return
	var diff := end_pos - start_pos
	var dist := diff.length()
	if dist < 0.01:
		_hide_laser()
		return
	var mid := (start_pos + end_pos) * 0.5
	var dir := diff / dist
	var up_ref := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.98 else Vector3.RIGHT
	var x_axis := up_ref.cross(dir).normalized()
	var z_axis := dir.cross(x_axis).normalized()
	_laser_beam.global_transform = Transform3D(Basis(x_axis, dir, z_axis), mid)
	_laser_beam.scale = Vector3(1.0, dist, 1.0)
	_laser_mat.albedo_color = col
	_laser_beam.visible = true

	if _laser_dot != null:
		_laser_dot.visible = show_dot
		if show_dot:
			_laser_dot.global_position = end_pos
			_laser_dot_mat.albedo_color = Color(col.r, col.g, col.b, minf(1.0, col.a + 0.15))


func _hide_laser() -> void:
	if _laser_beam != null:
		_laser_beam.visible = false
	if _laser_dot != null:
		_laser_dot.visible = false


func _update_power_bar_visual() -> void:
	if _power_bar_root == null or _main == null:
		return
	var cue_pos: Vector3 = _main.call("vr_get_cue_ball_pos")
	var ratio := clampf((_live_charge_speed - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.02, 1.0)
	# Float horizontally directly above the cue ball facing the First-Person player!
	var bar_pos := cue_pos + Vector3(0.0, 0.125, 0.0)
	var right_vec := Vector3(-_locked_aim_dir.z, 0.0, _locked_aim_dir.x).normalized()
	_power_bar_root.global_position = bar_pos
	_power_bar_root.basis = Basis(right_vec, Vector3.UP, -_locked_aim_dir).orthonormalized()
	_power_bar_root.visible = true

	if _power_bar_fill != null:
		_power_bar_fill.scale = Vector3(ratio, 1.0, 1.0)
		_power_bar_fill.position = Vector3(-0.15 * (1.0 - ratio), 0.0, 0.004)
		_power_bar_fill_mat.albedo_color = compute_power_bar_color(ratio)


func _hide_power_bar() -> void:
	if _power_bar_root != null:
		_power_bar_root.visible = false


func _update_ring_colors(spin_mode: bool, charging: bool, single_left: bool) -> void:
	if _left_ring_mat != null:
		if charging and _charging_hand_side == "left":
			var pcol := compute_power_bar_color(clampf(_current_pullback_m / MAX_PULL_M, 0.0, 1.0))
			_left_ring_mat.albedo_color = Color(pcol.r, pcol.g, pcol.b, 0.92)
		elif spin_mode:
			_left_ring_mat.albedo_color = Color(1.0, 0.48, 0.28, 0.92)
		elif single_left:
			_left_ring_mat.albedo_color = Color(0.96, 0.84, 0.42, 0.38)
		else:
			_left_ring_mat.albedo_color = Color(0.32, 0.88, 0.96, 0.38)
	if _right_ring_mat != null:
		if charging and _charging_hand_side == "right":
			var pcol := compute_power_bar_color(clampf(_current_pullback_m / MAX_PULL_M, 0.0, 1.0))
			_right_ring_mat.albedo_color = Color(pcol.r, pcol.g, pcol.b, 0.92)
		elif spin_mode:
			_right_ring_mat.albedo_color = Color(1.0, 0.48, 0.28, 0.92)
		else:
			_right_ring_mat.albedo_color = Color(0.96, 0.84, 0.42, 0.38)
