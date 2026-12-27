class_name CameraRig
extends Camera3D

## Smooth damped 3-mode camera rig with smart broadcast post-shot framing.
## Never chases the moving cue ball during a shot!

enum Mode {
	AIM = 0,
	TOP_DOWN = 1,
	ORBIT = 2,
}

enum PostShotPolicy {
	SMART_OVERVIEW = 0,
	STAY_STILL = 1,
	TOP_DOWN = 2,
}

const IMPACT_HOLD_OVERVIEW := 0.18
const IMPACT_HOLD_SIMPLE := 0.15

var mode: int = Mode.AIM
var post_shot_policy: int = PostShotPolicy.SMART_OVERVIEW

# Per-mode interactive parameters.
var aim_pitch_deg: float = 17.0
var aim_yaw_offset: float = 0.0
var aim_distance: float = 1.28

var top_height: float = 2.68

var orbit_yaw: float = -0.65
var orbit_pitch_deg: float = 34.0
var orbit_distance: float = 2.85

var _prev_non_top_mode: int = Mode.AIM
var _target_pos := Vector3(-1.8, 0.55, 0.0)
var _target_look := Vector3(0.0, 0.03, 0.0)
var _current_pos := Vector3(-1.8, 0.55, 0.0)
var _current_look := Vector3(0.0, 0.03, 0.0)
var _snapped := false

# Smart post-shot broadcast camera state.
var _shot_active: bool = false
var _shot_elapsed: float = 0.0
var _shot_anchor_pos := Vector3.ZERO
var _shot_anchor_look := Vector3.ZERO
var _shot_overview_pos := Vector3.ZERO
var _shot_aim_yaw: float = 0.0
var _shot_cue_origin := Vector3.ZERO
var _shot_smooth_focus := Vector3.ZERO
var _shot_orbit_active: bool = false
var _shot_orbit_yaw: float = 0.0
var _shot_orbit_pitch_deg: float = 34.0
var _shot_orbit_dist: float = 2.65
var _shot_up_blend: float = 0.0
var _menu_orbit_angle: float = -0.58


func update_menu_orbit(delta: float) -> void:
	var dt := clampf(delta, 0.0001, 0.1)
	_menu_orbit_angle += 0.13 * dt
	var pitch := deg_to_rad(33.0)
	var dist := 2.78
	var h := cos(pitch) * dist
	var v := sin(pitch) * dist
	_target_pos = Vector3(cos(_menu_orbit_angle) * h, v, sin(_menu_orbit_angle) * h)
	_target_look = Vector3(0.0, 0.02, 0.0)
	if not _snapped:
		_current_pos = _target_pos
		_current_look = _target_look
		_snapped = true
	else:
		var alpha := 1.0 - exp(-5.0 * dt)
		_current_pos = _current_pos.lerp(_target_pos, alpha)
		_current_look = _current_look.lerp(_target_look, alpha)
	_apply_look_safe(dt, false)


func update_sand_table(delta: float, instant: bool = false) -> void:
	var dt := clampf(delta, 0.0001, 0.1)
	# Elevated 3/4 tactical vantage putting the whole 9ft table cleanly above the bottom briefing dock.
	_target_pos = Vector3(0.0, 2.08, 1.52)
	_target_look = Vector3(0.0, -0.05, 0.08)
	if instant or not _snapped:
		_current_pos = _target_pos
		_current_look = _target_look
		_snapped = true
	else:
		var alpha := 1.0 - exp(-6.5 * dt)
		_current_pos = _current_pos.lerp(_target_pos, alpha)
		_current_look = _current_look.lerp(_target_look, alpha)
	_apply_look_safe(dt, false)


func set_mode(new_mode: int) -> void:
	mode = clampi(new_mode, 0, 2)
	if mode != Mode.TOP_DOWN:
		_prev_non_top_mode = mode
	if mode == Mode.AIM:
		aim_yaw_offset = 0.0
	_shot_orbit_active = false


func toggle_aim_topdown() -> int:
	if mode == Mode.TOP_DOWN:
		var restore := _prev_non_top_mode if _prev_non_top_mode != Mode.TOP_DOWN else Mode.AIM
		set_mode(restore)
	else:
		_prev_non_top_mode = mode
		set_mode(Mode.TOP_DOWN)
	return mode


func cycle_post_shot_policy(allow_top_down: bool = true) -> int:
	if not allow_top_down:
		if post_shot_policy == PostShotPolicy.SMART_OVERVIEW:
			post_shot_policy = PostShotPolicy.STAY_STILL
		else:
			post_shot_policy = PostShotPolicy.SMART_OVERVIEW
		return post_shot_policy
	post_shot_policy = (post_shot_policy + 1) % 3
	return post_shot_policy


func enforce_no_top_down() -> void:
	if mode == Mode.TOP_DOWN:
		set_mode(Mode.AIM)
	if post_shot_policy == PostShotPolicy.TOP_DOWN:
		post_shot_policy = PostShotPolicy.SMART_OVERVIEW


func get_post_shot_policy_name() -> String:
	match post_shot_policy:
		PostShotPolicy.SMART_OVERVIEW:
			return "智能跟拍"
		PostShotPolicy.STAY_STILL:
			return "原地观球"
		PostShotPolicy.TOP_DOWN:
			return "俯视观球"
		_:
			return "智能跟拍"


func get_mode_name() -> String:
	match mode:
		Mode.AIM:
			return "瞄准视角 (1)"
		Mode.TOP_DOWN:
			return "俯视战术 (2)"
		Mode.ORBIT:
			return "自由环绕 (3)"
		_:
			return "瞄准视角"


func is_shot_active() -> bool:
	return _shot_active


func begin_shot(cue_pos: Vector3, aim_yaw: float, preview_target: Vector3) -> void:
	_shot_active = true
	_shot_elapsed = 0.0
	_shot_anchor_pos = _current_pos
	_shot_anchor_look = _current_look
	_shot_aim_yaw = aim_yaw
	_shot_cue_origin = cue_pos
	_shot_orbit_active = false
	_shot_smooth_focus = _clamp_focus(preview_target)

	# Keep overview camera on the shooter's side of the table to prevent jarring flips.
	var side_vec := Vector3(_shot_anchor_pos.x, 0.0, _shot_anchor_pos.z)
	if side_vec.length_squared() < 0.04:
		side_vec = Vector3(-cos(aim_yaw), 0.0, -sin(aim_yaw))
	else:
		side_vec = side_vec.normalized()
	_shot_overview_pos = Vector3(side_vec.x * 2.28, 1.48, side_vec.z * 2.28)


func update_shot_camera(delta: float, active_focus: Vector3) -> void:
	var dt := clampf(delta, 0.0001, 0.1)
	_shot_elapsed += dt
	var focus := _clamp_focus(active_focus)
	var focus_alpha := 1.0 - exp(-3.5 * dt)
	_shot_smooth_focus = _shot_smooth_focus.lerp(focus, focus_alpha)

	var pos_rate := 3.2
	var look_rate := 3.2
	var wants_top_up := false

	if mode == Mode.TOP_DOWN:
		_target_pos = Vector3(0.0, top_height, 0.001)
		_target_look = Vector3(0.0, 0.0, 0.0)
		pos_rate = 8.5
		look_rate = 8.5
		wants_top_up = true
	elif mode == Mode.ORBIT:
		var pitch_o := deg_to_rad(orbit_pitch_deg)
		var h_o := cos(pitch_o) * orbit_distance
		var v_o := sin(pitch_o) * orbit_distance
		_target_pos = Vector3(cos(orbit_yaw) * h_o, v_o, sin(orbit_yaw) * h_o)
		_target_look = Vector3(0.0, 0.03, 0.0)
		pos_rate = 10.0
		look_rate = 10.0
	elif _shot_orbit_active:
		var pitch_s := deg_to_rad(_shot_orbit_pitch_deg)
		var h_s := cos(pitch_s) * _shot_orbit_dist
		var v_s := sin(pitch_s) * _shot_orbit_dist
		_target_pos = Vector3(cos(_shot_orbit_yaw) * h_s, v_s, sin(_shot_orbit_yaw) * h_s)
		_target_look = Vector3(0.0, 0.03, 0.0)
		pos_rate = 10.0
		look_rate = 10.0
	else:
		match post_shot_policy:
			PostShotPolicy.STAY_STILL:
				_target_pos = _shot_anchor_pos
				_target_look = _shot_anchor_look if _shot_elapsed <= IMPACT_HOLD_SIMPLE else _shot_smooth_focus
				pos_rate = 12.0
				look_rate = 3.2
			PostShotPolicy.TOP_DOWN:
				if _shot_elapsed <= IMPACT_HOLD_SIMPLE:
					_target_pos = _shot_anchor_pos
					_target_look = _shot_anchor_look
					pos_rate = 12.0
					look_rate = 12.0
				else:
					_target_pos = Vector3(0.0, top_height, 0.001)
					_target_look = Vector3(0.0, 0.0, 0.0)
					pos_rate = 3.8
					look_rate = 3.8
					wants_top_up = true
			_:  # PostShotPolicy.SMART_OVERVIEW
				if _shot_elapsed <= IMPACT_HOLD_OVERVIEW:
					_target_pos = _shot_anchor_pos
					_target_look = _shot_anchor_look
					pos_rate = 12.0
					look_rate = 12.0
				else:
					_target_pos = _shot_overview_pos
					_target_look = _shot_smooth_focus
					pos_rate = 3.2
					look_rate = 3.4

	if not _snapped:
		_current_pos = _target_pos
		_current_look = _target_look
		_snapped = true
	else:
		_current_pos = _current_pos.lerp(_target_pos, 1.0 - exp(-pos_rate * dt))
		_current_look = _current_look.lerp(_target_look, 1.0 - exp(-look_rate * dt))

	_apply_look_safe(dt, wants_top_up)


func end_shot() -> void:
	_shot_active = false
	_shot_orbit_active = false


func handle_orbit_drag(relative: Vector2) -> void:
	var sens := 0.0065
	if _shot_active and mode == Mode.AIM:
		if not _shot_orbit_active:
			_shot_orbit_active = true
			var offset := _current_pos - Vector3(0.0, 0.03, 0.0)
			_shot_orbit_dist = clampf(offset.length(), 1.15, 5.20)
			_shot_orbit_yaw = atan2(offset.z, offset.x)
			var horiz := Vector2(offset.x, offset.z).length()
			_shot_orbit_pitch_deg = clampf(rad_to_deg(atan2(offset.y, maxf(0.001, horiz))), 10.0, 82.0)
		_shot_orbit_yaw -= relative.x * sens
		_shot_orbit_pitch_deg = clampf(_shot_orbit_pitch_deg + relative.y * 0.18, 10.0, 82.0)
	elif mode == Mode.AIM:
		aim_yaw_offset -= relative.x * sens
		aim_pitch_deg = clampf(aim_pitch_deg + relative.y * 0.16, 6.0, 62.0)
	elif mode == Mode.ORBIT:
		orbit_yaw -= relative.x * sens
		orbit_pitch_deg = clampf(orbit_pitch_deg + relative.y * 0.18, 10.0, 82.0)


func handle_zoom(delta_steps: float) -> void:
	if _shot_active and mode == Mode.AIM:
		if _shot_orbit_active:
			_shot_orbit_dist = clampf(_shot_orbit_dist - delta_steps * 0.24, 1.15, 5.20)
		elif post_shot_policy == PostShotPolicy.TOP_DOWN:
			top_height = clampf(top_height - delta_steps * 0.22, 1.45, 4.30)
		else:
			var horiz := Vector2(_shot_overview_pos.x, _shot_overview_pos.z)
			var len_h := horiz.length()
			if len_h > 0.01:
				var new_len := clampf(len_h - delta_steps * 0.18, 1.65, 3.60)
				horiz = horiz.normalized() * new_len
				_shot_overview_pos.x = horiz.x
				_shot_overview_pos.z = horiz.y
		return

	if mode == Mode.AIM:
		aim_distance = clampf(aim_distance - delta_steps * 0.14, 0.62, 2.55)
	elif mode == Mode.TOP_DOWN:
		top_height = clampf(top_height - delta_steps * 0.22, 1.45, 4.30)
	elif mode == Mode.ORBIT:
		orbit_distance = clampf(orbit_distance - delta_steps * 0.24, 1.15, 5.20)


func update_camera(cue_pos: Vector3, aim_yaw: float, delta: float, instant: bool = false, cue_elevation_deg: float = 3.0) -> void:
	var dt := clampf(delta, 0.0001, 0.1)
	if mode == Mode.AIM:
		var yaw := aim_yaw + aim_yaw_offset
		var fwd := Vector3(cos(yaw), 0.0, sin(yaw))
		var eff_pitch_deg := maxf(aim_pitch_deg, clampf(cue_elevation_deg * 0.75, 6.0, 56.0))
		var pitch := deg_to_rad(eff_pitch_deg)
		var horiz := cos(pitch) * aim_distance
		var vert := sin(pitch) * aim_distance + 0.06
		_target_pos = cue_pos - fwd * horiz + Vector3(0.0, vert, 0.0)
		_target_look = cue_pos + fwd * 0.62 + Vector3(0.0, -0.02, 0.0)
	elif mode == Mode.TOP_DOWN:
		_target_pos = Vector3(0.0, top_height, 0.001)
		_target_look = Vector3(0.0, 0.0, 0.0)
	else:
		var pitch_o := deg_to_rad(orbit_pitch_deg)
		var h_o := cos(pitch_o) * orbit_distance
		var v_o := sin(pitch_o) * orbit_distance
		_target_pos = Vector3(cos(orbit_yaw) * h_o, v_o, sin(orbit_yaw) * h_o)
		_target_look = Vector3(0.0, 0.03, 0.0)

	if instant or not _snapped:
		_current_pos = _target_pos
		_current_look = _target_look
		_shot_up_blend = 1.0 if mode == Mode.TOP_DOWN else 0.0
		_snapped = true
	else:
		var alpha := 1.0 - exp(-11.0 * dt)
		_current_pos = _current_pos.lerp(_target_pos, alpha)
		_current_look = _current_look.lerp(_target_look, alpha)

	_apply_look_safe(dt, mode == Mode.TOP_DOWN)


func update_ai_watch(coach_pos: Vector3, cue_pos: Vector3, aim_yaw: float, delta: float, instant: bool = false) -> void:
	var dt := clampf(delta, 0.0001, 0.1)
	if mode == Mode.TOP_DOWN:
		_target_pos = Vector3(0.0, top_height, 0.001)
		_target_look = Vector3(0.0, 0.0, 0.0)
	elif mode == Mode.ORBIT:
		var pitch_o := deg_to_rad(orbit_pitch_deg)
		var h_o := cos(pitch_o) * orbit_distance
		var v_o := sin(pitch_o) * orbit_distance
		_target_pos = Vector3(cos(orbit_yaw) * h_o, v_o, sin(orbit_yaw) * h_o)
		_target_look = Vector3(0.0, 0.03, 0.0)
	else:
		var fwd := Vector3(cos(aim_yaw), 0.0, sin(aim_yaw))
		var right := Vector3(-sin(aim_yaw), 0.0, cos(aim_yaw))
		var side_ref := coach_pos if coach_pos.length_squared() > 0.01 else cue_pos
		var side_proj := right.dot(Vector3(side_ref.x, 0.0, side_ref.z))
		if absf(side_proj) < 0.04:
			side_proj = right.dot(Vector3(cue_pos.x, 0.0, cue_pos.z))
		var side_sign := 1.0 if side_proj >= 0.0 else -1.0

		var zoom_scale := clampf(aim_distance / 1.28, 0.72, 1.65)
		var elev_adj := clampf((aim_pitch_deg - 17.0) * 0.018, -0.45, 1.15)
		var base_offset := (-fwd * 1.75 + right * (1.15 * side_sign)) * zoom_scale
		base_offset = base_offset.rotated(Vector3.UP, aim_yaw_offset)

		_target_pos = Vector3(cue_pos.x, 0.0, cue_pos.z) + base_offset + Vector3(0.0, clampf(1.18 + elev_adj, 0.65, 2.35), 0.0)

		var table_focus := cue_pos.lerp(Vector3(0.0, 0.04, 0.0), 0.35)
		if coach_pos.length_squared() > 0.01 and coach_pos.distance_to(cue_pos) < 3.0:
			var coach_upper := Vector3(coach_pos.x, 0.34, coach_pos.z)
			_target_look = table_focus.lerp(coach_upper, 0.14)
		else:
			_target_look = table_focus

	if instant or not _snapped:
		_current_pos = _target_pos
		_current_look = _target_look
		_shot_up_blend = 1.0 if mode == Mode.TOP_DOWN else 0.0
		_snapped = true
	else:
		var rate := 8.5 if mode != Mode.AIM else 4.8
		var alpha := 1.0 - exp(-rate * dt)
		_current_pos = _current_pos.lerp(_target_pos, alpha)
		_current_look = _current_look.lerp(_target_look, alpha)

	_apply_look_safe(dt, mode == Mode.TOP_DOWN)


func _clamp_focus(pt: Vector3) -> Vector3:
	return Vector3(clampf(pt.x, -0.62, 0.62), 0.03, clampf(pt.z, -0.26, 0.26))


func _apply_look_safe(dt: float, wants_top_up: bool) -> void:
	global_position = _current_pos
	var delta_v := _current_look - _current_pos
	if delta_v.length_squared() < 1e-6:
		return
	var dir := delta_v.normalized()
	var near_vertical := absf(dir.dot(Vector3.UP)) > 0.94
	var target_blend := 1.0 if (wants_top_up or near_vertical) else 0.0
	_shot_up_blend = lerpf(_shot_up_blend, target_blend, 1.0 - exp(-8.0 * dt))

	var up_ref := Vector3.UP.lerp(Vector3(0.0, 0.0, -1.0), _shot_up_blend)
	if absf(up_ref.dot(dir)) > 0.985 or up_ref.length_squared() < 1e-5:
		up_ref = Vector3(0.0, 0.0, -1.0) if near_vertical else Vector3.UP
	else:
		up_ref = up_ref.normalized()

	look_at(_current_look, up_ref)
