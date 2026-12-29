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
const MAX_SHAKE_OFFSET_M := 0.014
const MAX_SHAKE_ROLL_DEG := 0.45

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

# Independent temporary low crouch peek camera state (does not alter aim_pitch_deg default).
var _peek_crouch_active: bool = false
var _peek_crouch_blend: float = 0.0
var _peek_crouch_lift_deg: float = 0.0
var _default_near: float = 0.05

# Non-intrusive dramatic slow-mo focus blend state (v1.3e).
var _dramatic_active: bool = false
var _dramatic_target: Vector3 = Vector3.ZERO
var _dramatic_intensity: float = 0.0
var _dramatic_blend: float = 0.0
var _default_fov: float = 0.0
var _dramatic_fov_dirty: bool = false

# Non-intrusive impact trauma camera micro-shake (never mutates _current_pos/_target_pos/_dramatic_*).
var _shake_trauma: float = 0.0
var _shake_decay_rate: float = 0.0
var _shake_time: float = 0.0
var _shake_seed: float = 1.3719
var _last_shake_offset: Vector3 = Vector3.ZERO
var _last_shake_roll_rad: float = 0.0


func _ready() -> void:
	_default_near = near
	_default_fov = fov


func _process(delta: float) -> void:
	var dt := clampf(delta, 0.0, 0.1)
	if _shake_trauma > 0.0:
		_shake_time += dt
		_shake_trauma = maxf(0.0, _shake_trauma - _shake_decay_rate * dt)
		if _shake_trauma <= 0.0001:
			clear_trauma_shake()


func add_trauma_shake(intensity: float, duration: float = 0.22) -> void:
	if mode == Mode.TOP_DOWN:
		clear_trauma_shake()
		return
	var add_i := clampf(intensity, 0.0, 1.0)
	if add_i <= 0.0001:
		return
	var safe_dur := clampf(duration, 0.04, 2.0)
	var prev_trauma := _shake_trauma
	var remaining_prev := (prev_trauma / _shake_decay_rate) if (prev_trauma > 0.0001 and _shake_decay_rate > 0.001) else 0.0
	_shake_trauma = clampf(prev_trauma + add_i, 0.0, 1.0)
	var eff_dur := maxf(safe_dur, remaining_prev)
	_shake_decay_rate = _shake_trauma / eff_dur
	# Bump phase seed on each hit so frame-0 impulse is crisp and consecutive hits vary direction.
	_shake_seed = fmod(_shake_seed + 1.3719, 100.0)


func clear_trauma_shake() -> void:
	_shake_trauma = 0.0
	_shake_decay_rate = 0.0
	_shake_time = 0.0
	_last_shake_offset = Vector3.ZERO
	_last_shake_roll_rad = 0.0


func get_trauma_shake_intensity() -> float:
	return _shake_trauma


func set_dramatic_focus(active: bool, world_target: Vector3 = Vector3.ZERO, intensity: float = 0.0) -> void:
	var clamped := clampf(intensity, 0.0, 1.0)
	_dramatic_active = active and clamped > 0.001
	if _dramatic_active:
		_dramatic_target = world_target
		_dramatic_intensity = clamped
	else:
		_dramatic_intensity = 0.0


func clear_dramatic_focus(immediate: bool = false) -> void:
	_dramatic_active = false
	_dramatic_intensity = 0.0
	if immediate:
		_dramatic_blend = 0.0
		_restore_default_fov()


func is_dramatic_focus_active() -> bool:
	return _dramatic_active or _dramatic_blend > 0.001


func get_dramatic_blend() -> float:
	return _dramatic_blend


func _restore_default_fov() -> void:
	if _dramatic_fov_dirty and _default_fov > 0.0:
		fov = _default_fov
	_dramatic_fov_dirty = false


func set_peek_crouch(active: bool) -> void:
	_peek_crouch_active = active
	if not active:
		_peek_crouch_lift_deg = 0.0


func is_peek_crouch_active() -> bool:
	return _peek_crouch_active


func get_peek_crouch_blend() -> float:
	return _peek_crouch_blend


func update_peek_occlusion(balls: Array, cue_pos: Vector3, aim_yaw: float) -> void:
	var yaw := aim_yaw + aim_yaw_offset
	var back_dir := Vector2(-cos(yaw), -sin(yaw))
	var right_dir := Vector2(-back_dir.y, back_dir.x)
	var cue_xz := Vector2(cue_pos.x, cue_pos.z)
	var occluded := false

	for b_var in balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if int(b.get("id", -1)) == 0:
			continue
		if str(b.get("state", "")) == "pocketed" or bool(b.get("pocketed", false)):
			continue
		var pos_val: Variant = b.get("pos", null)
		var ball_xz := Vector2.ZERO
		if pos_val is Array and (pos_val as Array).size() >= 3:
			var arr := pos_val as Array
			ball_xz = Vector2(float(arr[0]), float(arr[2]))
		elif pos_val is Vector3:
			var v3 := pos_val as Vector3
			ball_xz = Vector2(v3.x, v3.z)
		elif pos_val is Vector2:
			ball_xz = pos_val as Vector2
		else:
			continue

		var rel := ball_xz - cue_xz
		var dist := rel.length()
		if dist <= 0.02 or dist >= 0.55:
			continue
		var along := rel.dot(back_dir)
		if along <= 0.02 or along >= 0.55:
			continue
		var lateral := absf(rel.dot(right_dir))
		if lateral < 0.055:
			occluded = true
			break

	_peek_crouch_lift_deg = 2.2 if occluded else 0.0


func _restore_default_near() -> void:
	_peek_crouch_blend = 0.0
	if not is_equal_approx(near, _default_near):
		near = _default_near


func update_menu_orbit(delta: float) -> void:
	_peek_crouch_active = false
	_restore_default_near()
	clear_dramatic_focus(true)
	clear_trauma_shake()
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
	_peek_crouch_active = false
	_restore_default_near()
	clear_dramatic_focus(true)
	clear_trauma_shake()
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
	else:
		_peek_crouch_active = false
		_peek_crouch_lift_deg = 0.0
		_restore_default_near()
	_shot_orbit_active = false
	clear_dramatic_focus(true)
	if mode == Mode.TOP_DOWN:
		clear_trauma_shake()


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
	_peek_crouch_active = false
	_peek_crouch_lift_deg = 0.0
	_restore_default_near()
	clear_dramatic_focus(true)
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
	clear_dramatic_focus(true)
	clear_trauma_shake()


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
	var want_crouch := _peek_crouch_active and mode == Mode.AIM and not _shot_active
	var target_blend := 1.0 if want_crouch else 0.0
	if instant:
		_peek_crouch_blend = target_blend
	else:
		_peek_crouch_blend = lerpf(_peek_crouch_blend, target_blend, 1.0 - exp(-12.0 * dt))
		if absf(_peek_crouch_blend - target_blend) < 0.001:
			_peek_crouch_blend = target_blend

	var crouch_near := minf(_default_near, 0.025)
	near = lerpf(_default_near, crouch_near, _peek_crouch_blend)

	if mode == Mode.AIM:
		var yaw := aim_yaw + aim_yaw_offset
		var fwd := Vector3(cos(yaw), 0.0, sin(yaw))
		var crouch_pitch_deg := clampf(10.0 + _peek_crouch_lift_deg, 9.5, 13.5)
		var base_pitch_deg := lerpf(aim_pitch_deg, crouch_pitch_deg, _peek_crouch_blend)
		var elev_lift_t := clampf((cue_elevation_deg - 10.0) / 10.0, 0.0, 1.0)
		var eff_lift := elev_lift_t * (1.0 - _peek_crouch_blend)
		var eff_pitch_deg := maxf(base_pitch_deg, clampf(cue_elevation_deg * 0.75, 6.0, 56.0))
		var eff_distance := aim_distance * lerpf(1.0, 0.84, _peek_crouch_blend)
		var look_fwd := 0.62
		if eff_lift > 0.0:
			var over_cue_pitch := clampf(cue_elevation_deg + 9.0, 17.0, 62.0)
			var cue_clear_pitch := lerpf(clampf(cue_elevation_deg * 0.75, 6.0, 56.0), over_cue_pitch, eff_lift)
			eff_pitch_deg = maxf(base_pitch_deg, cue_clear_pitch)
			eff_distance *= (1.0 + 0.12 * eff_lift)
			look_fwd = lerpf(0.62, 0.74, eff_lift)
		var pitch := deg_to_rad(eff_pitch_deg)
		var horiz := cos(pitch) * eff_distance
		var vert := sin(pitch) * eff_distance + 0.06
		_target_pos = cue_pos - fwd * horiz + Vector3(0.0, vert, 0.0)
		_target_look = cue_pos + fwd * look_fwd + Vector3(0.0, -0.02, 0.0)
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
	_peek_crouch_active = false
	_restore_default_near()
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
	var allow_dramatic := (mode != Mode.TOP_DOWN) and (not wants_top_up)
	var target_dramatic := _dramatic_intensity if (_dramatic_active and allow_dramatic) else 0.0
	if not allow_dramatic and _dramatic_blend > 0.0:
		_dramatic_blend = 0.0
		_restore_default_fov()
	elif target_dramatic > 0.0 or _dramatic_blend > 0.0:
		var d_rate := 8.5 if target_dramatic > _dramatic_blend else 6.5
		_dramatic_blend = lerpf(_dramatic_blend, target_dramatic, 1.0 - exp(-d_rate * dt))
		if absf(_dramatic_blend - target_dramatic) < 0.0005:
			_dramatic_blend = target_dramatic

	var out_pos := _current_pos
	var out_look := _current_look

	if _dramatic_blend > 0.001 and allow_dramatic:
		if _default_fov <= 0.0:
			_default_fov = fov
		out_look = out_look.lerp(_dramatic_target, 0.65 * _dramatic_blend)
		var to_target := _dramatic_target - out_pos
		var dist := to_target.length()
		if dist > 0.72:
			var desired_advance := dist * (0.28 * _dramatic_blend)
			var max_advance := maxf(0.0, dist - 0.72)
			var advance := minf(desired_advance, max_advance)
			out_pos = out_pos + (to_target / dist) * advance
		out_pos.y = maxf(out_pos.y, 0.45)
		fov = clampf(_default_fov - 6.0 * _dramatic_blend, 20.0, 120.0)
		_dramatic_fov_dirty = true
	else:
		if _dramatic_blend <= 0.001 and target_dramatic == 0.0:
			_dramatic_blend = 0.0
		_restore_default_fov()

	global_position = out_pos
	var delta_v := out_look - out_pos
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

	look_at(out_look, up_ref)

	# Non-intrusive post-look trauma shake overlay (auto-zeroed in top-down views).
	if mode == Mode.TOP_DOWN or wants_top_up:
		if _shake_trauma > 0.0 or _last_shake_offset.length_squared() > 0.0 or absf(_last_shake_roll_rad) > 0.0:
			clear_trauma_shake()
		return

	if _shake_trauma > 0.0001:
		var shake := _shake_trauma * _shake_trauma
		var t := _shake_time + _shake_seed
		var nx := 0.62 * sin(t * 47.0 + 0.7) + 0.38 * sin(t * 89.3 + 2.1)
		var ny := 0.60 * sin(t * 53.7 + 1.9) + 0.40 * cos(t * 97.1 + 0.4)
		var nz := 0.55 * cos(t * 41.3 + 3.1) + 0.45 * sin(t * 79.7 + 1.3)
		var nr := 0.65 * sin(t * 61.9 + 2.6) + 0.35 * cos(t * 103.3 + 0.9)

		var local_off := Vector3(nx * 0.010, ny * 0.0085, nz * 0.004) * shake
		var local_len := local_off.length()
		if local_len > MAX_SHAKE_OFFSET_M:
			local_off = local_off * (MAX_SHAKE_OFFSET_M / local_len)

		var base_basis := global_transform.basis
		var world_off := base_basis.x * local_off.x + base_basis.y * local_off.y + base_basis.z * local_off.z
		if is_finite(world_off.x) and is_finite(world_off.y) and is_finite(world_off.z):
			_last_shake_offset = world_off
			global_position = out_pos + world_off
		else:
			_last_shake_offset = Vector3.ZERO

		var roll_deg := clampf(nr * MAX_SHAKE_ROLL_DEG * shake, -MAX_SHAKE_ROLL_DEG, MAX_SHAKE_ROLL_DEG)
		var roll_rad := deg_to_rad(roll_deg)
		var fwd_axis := global_transform.basis.z
		if is_finite(roll_rad) and fwd_axis.length_squared() > 1e-6:
			var rolled_basis := global_transform.basis.rotated(fwd_axis.normalized(), roll_rad).orthonormalized()
			if rolled_basis.determinant() > 0.5 and is_finite(rolled_basis.x.x) and is_finite(rolled_basis.y.y) and is_finite(rolled_basis.z.z):
				global_transform = Transform3D(rolled_basis, global_position)
				_last_shake_roll_rad = roll_rad
			else:
				_last_shake_roll_rad = 0.0
		else:
			_last_shake_roll_rad = 0.0
	else:
		_last_shake_offset = Vector3.ZERO
		_last_shake_roll_rad = 0.0
