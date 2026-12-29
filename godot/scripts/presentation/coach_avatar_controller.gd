class_name CoachAvatarController
extends Node3D

## Decoupled 3D billiard assistant coach presentation controller.
## Manages the rigged 42K-tri PBR avatar, 12 baked animations (7 lounge/reaction +
## 5 Chinese 8-Ball walk/stance/aim/shoot/exit clips), live damped Head/Neck LookAt,
## warm VIP portrait lighting, automatic camera/cue sightline avoidance,
## PVE AI walk-around & cue-shot state machine, lightweight dual-arm 2-Bone Analytic IK,
## and mobile FPS safeguards.
## Zero dependency on C++ physics (core/, gdext/, sim_bridge.gd).

const AVATAR_SCENE_PATH := "res://assets/models/coach/coach_avatar.glb"
const FLOOR_Y := TableBuilder.FLOOR_Y

const ANIM_IDLE_LOUNGE := "idle_lounge"
const ANIM_IDLE_WATCH := "idle_watch"
const ANIM_TALK := "react_talk"
const ANIM_CHEER := "react_cheer"
const ANIM_CELEBRATE := "react_celebrate"
const ANIM_TEASE := "react_tease"
const ANIM_NUDGE := "react_nudge"

const ANIM_WALK := "walk_cycle"
const ANIM_STANCE_ENTER := "billiard_stance_enter"
const ANIM_AIM_STROKE := "billiard_aim_stroke"
const ANIM_SHOOT := "billiard_shoot"
const ANIM_STANCE_EXIT := "billiard_stance_exit"

const LOOPING_ANIMS: Array[String] = [
	ANIM_IDLE_LOUNGE,
	ANIM_IDLE_WATCH,
	ANIM_TALK,
	ANIM_CELEBRATE,
	ANIM_WALK,
	ANIM_AIM_STROKE,
]

enum PveAction {
	NONE,
	WALKING,
	ENTERING_STANCE,
	AIMING,
	SHOOTING,
	EXITING_STANCE,
}

const VIP_SPOTS: Array[Vector3] = [
	Vector3(0.42, FLOOR_Y, -1.74),   # Spot 0: Primary hero spot (North-Center-Right, full headroom on 20:9 & 16:9!)
	Vector3(-0.68, FLOOR_Y, -1.74),  # Spot 1: North-Left
	Vector3(0.42, FLOOR_Y, 1.74),    # Spot 2: South-Center-Right
	Vector3(-0.68, FLOOR_Y, 1.74),   # Spot 3: South-Left
	Vector3(1.76, FLOOR_Y, -0.18),   # Spot 4: Sand-table tactical briefing hero spot (full uncropped figure beside right rail!)
]

# Table outer frame safety envelope (Xingpai wood frame outer edge is ~1.44m x ~0.80m).
const TABLE_FORBID_X := 1.45
const TABLE_FORBID_Z := 0.84
const PVE_STAND_X_SAFE := 1.49
const PVE_STAND_Z_SAFE := 0.89
const TABLE_SAFE_X := 1.62
const TABLE_SAFE_Z := 1.00
const TABLE_CORNER_X := 1.68
const TABLE_CORNER_Z := 1.06
const ROOM_LIMIT_X := 2.35
const ROOM_LIMIT_Z := 1.95

const PVE_WALK_SPEED := 1.08
const PVE_TURN_RATE := 8.5
const PVE_STAND_BACK_DIST := 0.84
const PVE_STAND_SIDE_OFFSET := 0.11   # Shifts pivot slightly left of cue axis so baked right-side cue line aligns dead-on!
const PVE_MAX_STRAIGHT_BACK_DIST := 1.32
const PVE_LEFT_HAND_MIN_Y := 0.022    # Keeps bridge wrist just above cloth surface y = 0.0 so palm/fingers cup the shaft cleanly.
const PVE_LEFT_HAND_Y_OFFSET := -0.012
const PVE_LEFT_RAY_MIN_D := 0.22
const PVE_LEFT_RAY_MAX_D := 0.80
const PVE_LEFT_REACH_RATIO := 0.88
const PVE_RIGHT_RAY_MIN_D := 0.82
const PVE_RIGHT_RAY_MAX_D := 1.24
const PVE_RIGHT_PREF_D := 0.98
const PVE_RIGHT_REACH_RATIO := 0.86
const PVE_MIN_HAND_GAP := 0.28        # Guarantees >= 0.24m separation between left bridge & right grip.
const PVE_STANCE_ENTER_FALLBACK_SEC := 0.85
const PVE_STANCE_EXIT_FALLBACK_SEC := 0.78

const CROSSFADE_SEC := 0.38
const MAX_HEAD_YAW_RAD := 0.66     # ~38 deg left/right
const MAX_HEAD_PITCH_DOWN := 0.34  # ~19.5 deg down toward table cloth
const MAX_HEAD_PITCH_UP := 0.22    # ~12.5 deg up toward camera
const EYE_HEIGHT := 1.60

var _enabled: bool = true
var _mode_hidden: bool = false
var _shadow_quality: int = 3
var _is_mobile: bool = false

var _avatar_pivot: Node3D = null
var _avatar_instance: Node3D = null
var _skeleton: Skeleton3D = null
var _mesh_instances: Array[MeshInstance3D] = []
var _anim_player: AnimationPlayer = null
var _key_light: SpotLight3D = null
var _rim_light: OmniLight3D = null

var _neck_bone_idx: int = -1
var _head_bone_idx: int = -1
var _upperarm_l_idx: int = -1
var _lowerarm_l_idx: int = -1
var _hand_l_idx: int = -1
var _upperarm_r_idx: int = -1
var _lowerarm_r_idx: int = -1
var _hand_r_idx: int = -1

var _available_anims: Array[String] = []
var _current_anim: String = ""
var _base_idle_anim: String = ANIM_IDLE_LOUNGE

var _context_mode: String = "menu" # "menu", "briefing", "aiming", "simulating", "result"
var _voice_speaking: bool = false
var _reaction_timer: float = 0.0
var _reaction_active: bool = false
var _reaction_looks_at_camera: bool = false
var _idle_variety_timer: float = 11.0

var _spot_index: int = 0
var _target_pos: Vector3 = VIP_SPOTS[0]
var _current_pos: Vector3 = VIP_SPOTS[0]
var _current_yaw: float = -0.23
var _camera_hidden: bool = false

var _focus_world: Vector3 = Vector3(0.0, 0.03, 0.0)
var _camera_world: Vector3 = Vector3(0.0, 1.6, 2.5)
var _look_yaw: float = 0.0
var _look_pitch: float = 0.0

# PVE AI shot choreography & dual-arm 2-Bone Analytic IK state.
var _pve_action: PveAction = PveAction.NONE
var _pve_waypoints: Array[Vector3] = []
var _pve_target_pos: Vector3 = VIP_SPOTS[0]
var _pve_stance_yaw: float = 0.0
var _pve_state_timer: float = 0.0
var _pve_turn_timer: float = 0.0
var _pve_ik_active: bool = false
var _ik_weight: float = 0.0
var _pve_use_cue_ray: bool = false
var _pve_cue_tip_world: Vector3 = Vector3.ZERO
var _pve_cue_back_dir: Vector3 = Vector3.BACK
var _pve_left_hand_world: Vector3 = Vector3.ZERO
var _pve_right_hand_world: Vector3 = Vector3.ZERO
var _pve_last_d_left: float = 0.24
var _pve_last_d_right: float = 0.98


func _ready() -> void:
	# Run after AnimationPlayer (priority 0) so procedural Head/Neck LookAt and 2-Bone Arm IK layer cleanly on top.
	process_priority = 40
	_is_mobile = GraphicsSettings.is_mobile_platform()
	_build_avatar_rig()
	_apply_visibility_and_lighting()


func _build_avatar_rig() -> void:
	_avatar_pivot = Node3D.new()
	_avatar_pivot.name = "CoachPivot"
	_avatar_pivot.position = _current_pos
	_avatar_pivot.rotation.y = _current_yaw
	add_child(_avatar_pivot)

	if ResourceLoader.exists(AVATAR_SCENE_PATH):
		var packed := load(AVATAR_SCENE_PATH) as PackedScene
		if packed != null:
			var inst := packed.instantiate()
			if inst is Node3D:
				_avatar_instance = inst as Node3D
				_avatar_instance.name = "CoachModel"
				_avatar_pivot.add_child(_avatar_instance)
				_discover_avatar_nodes(_avatar_instance)
				_configure_animations()
				_apply_shadow_policy()
				_play_anim(ANIM_IDLE_LOUNGE, 0.0)
	else:
		push_warning("CoachAvatarController: Missing model at " + AVATAR_SCENE_PATH)

	# Hollywood 35-deg front beauty-dish portrait key spotlight (eliminates harsh overhead eye shadows, 0 shadow-map cost).
	_key_light = SpotLight3D.new()
	_key_light.name = "CoachLoungeKey"
	_key_light.light_color = Color(1.0, 0.96, 0.92)
	_key_light.light_energy = 2.75
	_key_light.spot_range = 4.5
	_key_light.spot_angle = 54.0
	_key_light.spot_attenuation = 1.15
	_key_light.shadow_enabled = false
	_avatar_pivot.add_child(_key_light)
	_key_light.look_at_from_position(Vector3(0.58, 1.98, 1.42), Vector3(0.0, 1.32, 0.0), Vector3.UP)

	# Soft front-left neutral beauty fill + subtle upper hair separation (zero shadow-map cost).
	_rim_light = OmniLight3D.new()
	_rim_light.name = "CoachLoungeRim"
	_rim_light.position = Vector3(-0.55, 1.62, 1.05)
	_rim_light.light_color = Color(0.94, 0.96, 1.0)
	_rim_light.light_energy = 0.62
	_rim_light.omni_range = 2.8
	_rim_light.omni_attenuation = 1.35
	_rim_light.shadow_enabled = false
	_avatar_pivot.add_child(_rim_light)


func _discover_avatar_nodes(node: Node) -> void:
	if node is Skeleton3D and _skeleton == null:
		_skeleton = node as Skeleton3D
		_neck_bone_idx = _skeleton.find_bone("neck_01")
		_head_bone_idx = _skeleton.find_bone("Head")
		_upperarm_l_idx = _skeleton.find_bone("upperarm_l")
		_lowerarm_l_idx = _skeleton.find_bone("lowerarm_l")
		_hand_l_idx = _skeleton.find_bone("hand_l")
		_upperarm_r_idx = _skeleton.find_bone("upperarm_r")
		_lowerarm_r_idx = _skeleton.find_bone("lowerarm_r")
		_hand_r_idx = _skeleton.find_bone("hand_r")
	elif node is AnimationPlayer and _anim_player == null:
		_anim_player = node as AnimationPlayer
		_anim_player.animation_finished.connect(_on_animation_finished)
	elif node is MeshInstance3D:
		_mesh_instances.append(node as MeshInstance3D)
	for child in node.get_children():
		_discover_avatar_nodes(child)


func _configure_animations() -> void:
	_available_anims.clear()
	if _anim_player == null:
		return
	# Godot's glTF importer strips trailing "_cycle" suffixes as a loop hint ("walk_cycle" -> "walk").
	# Restore canonical "walk_cycle" name in the default library so API & clips stay 100% consistent.
	if _anim_player.has_animation_library(""):
		var default_lib := _anim_player.get_animation_library("")
		if default_lib != null and default_lib.has_animation("walk") and not default_lib.has_animation(ANIM_WALK):
			default_lib.rename_animation("walk", ANIM_WALK)
	for raw_name in _anim_player.get_animation_list():
		var aname := str(raw_name)
		_available_anims.append(aname)
		var anim := _anim_player.get_animation(aname)
		if anim != null:
			anim.loop_mode = Animation.LOOP_LINEAR if aname in LOOPING_ANIMS else Animation.LOOP_NONE


func set_avatar_enabled(enabled: bool) -> void:
	_enabled = enabled
	_apply_visibility_and_lighting()


func is_avatar_enabled() -> bool:
	return _enabled


func set_mode_hidden(hidden: bool) -> void:
	if _mode_hidden == hidden:
		return
	_mode_hidden = hidden
	if _mode_hidden:
		cancel_pve_action(true)
	_apply_visibility_and_lighting()


func is_mode_hidden() -> bool:
	return _mode_hidden


func is_effectively_enabled() -> bool:
	return _enabled and (not _mode_hidden)


func set_quality_profile(shadow_quality: int, is_mobile: bool) -> void:
	_shadow_quality = clampi(shadow_quality, 0, 3)
	_is_mobile = is_mobile
	_apply_shadow_policy()


func is_loaded() -> bool:
	return _avatar_instance != null and _skeleton != null and _anim_player != null


func get_skeleton_bone_count() -> int:
	return _skeleton.get_bone_count() if _skeleton != null else 0


func get_available_animations() -> Array[String]:
	return _available_anims.duplicate()


func get_current_animation() -> String:
	return _current_anim


func get_active_spot_index() -> int:
	return _spot_index


func get_avatar_world_pos() -> Vector3:
	if _avatar_pivot != null and _avatar_pivot.is_inside_tree():
		return _avatar_pivot.global_position
	return _current_pos


func get_pve_action_name() -> String:
	match _pve_action:
		PveAction.WALKING:
			return "WALKING"
		PveAction.ENTERING_STANCE:
			return "ENTERING_STANCE"
		PveAction.AIMING:
			return "AIMING"
		PveAction.SHOOTING:
			return "SHOOTING"
		PveAction.EXITING_STANCE:
			return "EXITING_STANCE"
		_:
			return "NONE"


func get_ik_weight() -> float:
	return _ik_weight


func get_hand_world_pos(is_left: bool) -> Vector3:
	var idx := _hand_l_idx if is_left else _hand_r_idx
	if _skeleton != null and idx >= 0:
		var xf := _skeleton.global_transform if _skeleton.is_inside_tree() else _avatar_pivot.global_transform
		return xf * _skeleton.get_bone_global_pose(idx).origin
	return _pve_left_hand_world if is_left else _pve_right_hand_world


func get_pve_ik_anchor_distances() -> Vector2:
	return Vector2(_pve_last_d_left, _pve_last_d_right)


func start_pve_approach(cue_pos: Vector3, aim_yaw: float, focus_pos: Vector3) -> void:
	_focus_world = focus_pos
	_reaction_active = false
	_reaction_timer = 0.0
	_reaction_looks_at_camera = false
	_pve_ik_active = false
	_pve_use_cue_ray = false
	_pve_state_timer = 0.0
	_pve_turn_timer = 0.0

	var target_spot := _compute_pve_stand_spot(cue_pos, aim_yaw)
	_pve_target_pos = target_spot
	_target_pos = target_spot

	# Face cleanly toward the shot direction (or blended slightly toward cue ball if forced to side rail).
	var fwd := Vector3(cos(aim_yaw), 0.0, sin(aim_yaw))
	var to_cue := Vector3(cue_pos.x - target_spot.x, 0.0, cue_pos.z - target_spot.z)
	var face_dir := fwd
	if to_cue.length() > 0.25:
		var cue_dir := to_cue.normalized()
		# Keep aligned with shot direction when behind cue; lean facing angle gently if standing off-axis.
		var side_dot := cue_dir.dot(fwd)
		if side_dot < 0.82:
			face_dir = fwd.lerp(cue_dir, clampf((0.82 - side_dot) * 0.75, 0.0, 0.45)).normalized()
	_pve_stance_yaw = atan2(face_dir.x, face_dir.z)

	var dist_xz := Vector2(_current_pos.x, _current_pos.z).distance_to(Vector2(target_spot.x, target_spot.z))
	if dist_xz < 0.09:
		_pve_waypoints.clear()
		_enter_pve_stance()
	else:
		_pve_waypoints = _plan_table_perimeter_path(_current_pos, target_spot)
		_pve_action = PveAction.WALKING
		_play_anim(ANIM_WALK, 0.22)


func is_pve_ready_to_aim() -> bool:
	return _pve_action == PveAction.AIMING


func set_pve_cue_targets(
	left_hand_world: Vector3,
	right_hand_world: Vector3,
	focus_pos: Vector3,
	active: bool
) -> void:
	_pve_use_cue_ray = false
	_pve_left_hand_world = left_hand_world
	_pve_right_hand_world = right_hand_world
	_focus_world = focus_pos
	_pve_ik_active = active


func set_pve_cue_ray(
	tip_world: Vector3,
	shaft_back_dir: Vector3,
	focus_pos: Vector3,
	active: bool
) -> void:
	_pve_use_cue_ray = true
	_pve_cue_tip_world = tip_world
	_pve_cue_back_dir = shaft_back_dir.normalized() if shaft_back_dir.length_squared() > 1e-8 else Vector3.BACK
	_focus_world = focus_pos
	_pve_ik_active = active


func trigger_pve_shoot() -> void:
	if _pve_action == PveAction.NONE or _pve_action == PveAction.EXITING_STANCE:
		return
	_pve_action = PveAction.SHOOTING
	_pve_state_timer = 0.0
	_play_anim(ANIM_SHOOT, 0.08)


func end_pve_shot() -> void:
	_pve_ik_active = false
	if _pve_action == PveAction.NONE:
		return
	_pve_waypoints.clear()
	_pve_action = PveAction.EXITING_STANCE
	_pve_state_timer = 0.0
	_play_anim(ANIM_STANCE_EXIT, 0.18)


func cancel_pve_action(instant_idle: bool = false) -> void:
	_pve_action = PveAction.NONE
	_pve_waypoints.clear()
	_pve_ik_active = false
	_pve_use_cue_ray = false
	_ik_weight = 0.0
	_pve_state_timer = 0.0
	_pve_turn_timer = 0.0
	_target_pos = VIP_SPOTS[_spot_index]
	if _anim_player != null:
		_play_anim(_base_idle_anim, 0.0 if instant_idle else 0.25)


func set_app_context(mode_name: String) -> void:
	if _context_mode == mode_name:
		return
	_context_mode = mode_name
	if _pve_action != PveAction.NONE:
		match _context_mode:
			"menu", "briefing":
				cancel_pve_action(false)
			_:
				return
	match _context_mode:
		"menu":
			_base_idle_anim = ANIM_IDLE_LOUNGE
			_reaction_active = false
			_reaction_timer = 0.0
			_select_spot(0, true)
			_play_anim(ANIM_IDLE_LOUNGE, CROSSFADE_SEC)
		"briefing":
			_base_idle_anim = ANIM_IDLE_LOUNGE
			_select_spot(4, true)
			if not _reaction_active:
				_play_anim(ANIM_TALK if _voice_speaking else ANIM_IDLE_LOUNGE, CROSSFADE_SEC)
		"aiming":
			_base_idle_anim = ANIM_IDLE_WATCH
			_idle_variety_timer = randf_range(9.0, 14.0)
			if _spot_index == 4:
				_select_spot(0, true)
			if not _reaction_active:
				_play_anim(_base_idle_anim, CROSSFADE_SEC)
		"simulating":
			_base_idle_anim = ANIM_IDLE_LOUNGE
			if not _reaction_active:
				_play_anim(ANIM_IDLE_LOUNGE, 0.30)
		"result":
			_base_idle_anim = ANIM_IDLE_LOUNGE
			if not _reaction_active:
				_play_anim(ANIM_IDLE_LOUNGE, CROSSFADE_SEC)


func notify_voice_speaking(speaking: bool) -> void:
	if _voice_speaking == speaking:
		return
	_voice_speaking = speaking
	if not is_effectively_enabled() or _anim_player == null or _pve_action != PveAction.NONE:
		return
	if _context_mode == "briefing" and not _reaction_active:
		_play_anim(ANIM_TALK if speaking else ANIM_IDLE_LOUNGE, CROSSFADE_SEC)


func trigger_reaction(kind: String) -> void:
	if _pve_action != PveAction.NONE:
		return
	var k := kind.to_lower()
	match k:
		"cheer", "pot":
			_reaction_active = true
			_reaction_timer = 2.5
			_reaction_looks_at_camera = true
			_play_anim(ANIM_CHEER, 0.25)
		"celebrate", "great":
			_reaction_active = true
			_reaction_timer = 2.6
			_reaction_looks_at_camera = true
			_play_anim(ANIM_CELEBRATE, 0.28)
		"tease", "scratch", "miss":
			_reaction_active = true
			_reaction_timer = 2.5
			_reaction_looks_at_camera = true
			_play_anim(ANIM_TEASE, 0.25)
		"nudge", "idle":
			_reaction_active = true
			_reaction_timer = 2.5
			_reaction_looks_at_camera = true
			_play_anim(ANIM_NUDGE, 0.25)
		"talk", "briefing":
			_reaction_active = false
			_reaction_timer = 0.0
			_reaction_looks_at_camera = true
			_play_anim(ANIM_TALK, CROSSFADE_SEC)
		_:
			_reaction_active = false
			_reaction_timer = 0.0
			_reaction_looks_at_camera = false
			_play_anim(_base_idle_anim, CROSSFADE_SEC)


func update_tracking(
	camera_pos: Vector3,
	cue_pos: Vector3,
	aim_yaw: float,
	focus_pos: Vector3,
	allow_reposition: bool
) -> void:
	_camera_world = camera_pos
	_focus_world = focus_pos

	if not is_effectively_enabled() or _avatar_pivot == null:
		return

	# During active PVE AI shot choreography, keep near-camera veil tighter and skip VIP spot shuffling.
	var pve_busy := (_pve_action != PveAction.NONE)
	if not pve_busy:
		var cue_dir := Vector3(cos(aim_yaw), 0.0, sin(aim_yaw))
		var current_blocked := _is_spot_obstructed(VIP_SPOTS[_spot_index], camera_pos, cue_pos, cue_dir)
		if allow_reposition and current_blocked and _context_mode != "menu" and _context_mode != "briefing":
			var best_idx := _choose_best_spot(camera_pos, cue_pos, cue_dir)
			if best_idx != _spot_index:
				_select_spot(best_idx, false)

	# Hard near-camera safety veil so user orbiting right into her never clips inside her mesh.
	var cam_dx := camera_pos.x - _current_pos.x
	var cam_dz := camera_pos.z - _current_pos.z
	var cam_dist_xz := sqrt(cam_dx * cam_dx + cam_dz * cam_dz)
	var hide_radius := 0.56 if pve_busy else 0.78
	var show_radius := 0.80 if pve_busy else 1.05
	if _camera_hidden:
		if cam_dist_xz > show_radius:
			_camera_hidden = false
			_apply_visibility_and_lighting()
	else:
		if cam_dist_xz < hide_radius:
			_camera_hidden = true
			_apply_visibility_and_lighting()


func _process(delta: float) -> void:
	if not is_effectively_enabled() or _avatar_pivot == null:
		return

	var dt := clampf(delta, 0.0001, 0.1)

	if _pve_action != PveAction.NONE:
		_process_pve_state(dt)
	else:
		_ik_weight = move_toward(_ik_weight, 0.0, 8.0 * dt)
		_process_companion_idle(dt)

	_apply_head_look_at(dt)
	if _ik_weight > 0.001:
		_apply_dual_arm_ik()


func _process_companion_idle(dt: float) -> void:
	# Smoothly glide to chosen VIP spot when repositioning across the table.
	var pos_alpha := 1.0 - exp(-5.0 * dt)
	_current_pos = _current_pos.lerp(_target_pos, pos_alpha)
	_avatar_pivot.position = _current_pos

	# Smoothly orient body toward table action center (or angled warmly toward camera during briefing).
	var body_target := Vector3(0.0, 0.0, 0.0)
	if _context_mode == "briefing":
		body_target = Vector3(0.35, 0.0, 1.35)
	elif _context_mode == "aiming" or _context_mode == "simulating":
		body_target = _focus_world * 0.55
	var to_body := body_target - _current_pos
	var desired_yaw := atan2(to_body.x, to_body.z)
	_current_yaw = lerp_angle(_current_yaw, desired_yaw, 1.0 - exp(-3.5 * dt))
	_avatar_pivot.rotation.y = _current_yaw

	# Manage reaction duration & subtle idle pose variety during aiming.
	if _reaction_active:
		_reaction_timer -= dt
		if _reaction_timer <= 0.0:
			_reaction_active = false
			_reaction_looks_at_camera = false
			var next_clip := ANIM_TALK if (_context_mode == "briefing" and _voice_speaking) else _base_idle_anim
			_play_anim(next_clip, CROSSFADE_SEC)
	elif _context_mode == "aiming":
		_idle_variety_timer -= dt
		if _idle_variety_timer <= 0.0:
			_idle_variety_timer = randf_range(10.0, 16.0)
			var alt := ANIM_IDLE_LOUNGE if _current_anim == ANIM_IDLE_WATCH else ANIM_IDLE_WATCH
			_base_idle_anim = alt
			_play_anim(alt, 0.55)


func _process_pve_state(dt: float) -> void:
	_pve_state_timer += dt

	match _pve_action:
		PveAction.WALKING:
			_ik_weight = move_toward(_ik_weight, 0.0, 10.0 * dt)
			if not _pve_waypoints.is_empty():
				var wp := _pve_waypoints[0]
				var delta_xz := Vector3(wp.x - _current_pos.x, 0.0, wp.z - _current_pos.z)
				var dist := delta_xz.length()
				var step := PVE_WALK_SPEED * dt
				if dist <= maxf(0.04, step):
					_current_pos = Vector3(wp.x, FLOOR_Y, wp.z)
					_pve_waypoints.remove_at(0)
				else:
					var dir := delta_xz / dist
					_current_pos += dir * step
					_current_pos.y = FLOOR_Y
					var walk_yaw := atan2(dir.x, dir.z)
					_current_yaw = lerp_angle(_current_yaw, walk_yaw, 1.0 - exp(-PVE_TURN_RATE * dt))
				_avatar_pivot.position = _current_pos
				_avatar_pivot.rotation.y = _current_yaw
			else:
				# Reached target standing point: smoothly align body yaw toward shot direction before leaning in.
				_pve_turn_timer += dt
				_current_pos = _current_pos.lerp(_pve_target_pos, 1.0 - exp(-10.0 * dt))
				_current_pos.y = FLOOR_Y
				_current_yaw = lerp_angle(_current_yaw, _pve_stance_yaw, 1.0 - exp(-9.0 * dt))
				_avatar_pivot.position = _current_pos
				_avatar_pivot.rotation.y = _current_yaw
				var yaw_err := absf(angle_difference(_current_yaw, _pve_stance_yaw))
				if yaw_err < 0.24 or _pve_turn_timer >= 0.35:
					_enter_pve_stance()

		PveAction.ENTERING_STANCE:
			_current_pos = _current_pos.lerp(_pve_target_pos, 1.0 - exp(-10.0 * dt))
			_current_pos.y = FLOOR_Y
			_current_yaw = lerp_angle(_current_yaw, _pve_stance_yaw, 1.0 - exp(-8.0 * dt))
			_avatar_pivot.position = _current_pos
			_avatar_pivot.rotation.y = _current_yaw

			# Ramp IK smoothly during the final ~40% of entering stance so hands settle onto the cue naturally.
			var want_ik := 0.0
			if _pve_ik_active and _pve_state_timer > 0.42:
				want_ik = clampf((_pve_state_timer - 0.42) / 0.36, 0.0, 1.0)
			_ik_weight = move_toward(_ik_weight, want_ik, 6.0 * dt)

			if _pve_state_timer >= PVE_STANCE_ENTER_FALLBACK_SEC:
				_transition_to_pve_aiming()

		PveAction.AIMING:
			_current_yaw = lerp_angle(_current_yaw, _pve_stance_yaw, 1.0 - exp(-6.0 * dt))
			_avatar_pivot.position = _current_pos
			_avatar_pivot.rotation.y = _current_yaw
			var target_w := 1.0 if _pve_ik_active else 0.0
			_ik_weight = move_toward(_ik_weight, target_w, 7.5 * dt)

		PveAction.SHOOTING:
			_avatar_pivot.position = _current_pos
			_avatar_pivot.rotation.y = _current_yaw
			# Keep right/left IK locked while cue stick is visibly striking through the cue ball.
			var target_w := 1.0 if _pve_ik_active else 0.0
			_ik_weight = move_toward(_ik_weight, target_w, 8.5 * dt)

		PveAction.EXITING_STANCE:
			_avatar_pivot.position = _current_pos
			_avatar_pivot.rotation.y = _current_yaw
			_ik_weight = move_toward(_ik_weight, 0.0, 8.5 * dt)
			if _pve_state_timer >= PVE_STANCE_EXIT_FALLBACK_SEC:
				_finish_pve_exit()


func _enter_pve_stance() -> void:
	_pve_action = PveAction.ENTERING_STANCE
	_pve_state_timer = 0.0
	_play_anim(ANIM_STANCE_ENTER, 0.22)


func _transition_to_pve_aiming() -> void:
	if _pve_action != PveAction.ENTERING_STANCE:
		return
	_pve_action = PveAction.AIMING
	_pve_state_timer = 0.0
	_play_anim(ANIM_AIM_STROKE, 0.18)


func _finish_pve_exit() -> void:
	if _pve_action != PveAction.EXITING_STANCE:
		return
	_pve_action = PveAction.NONE
	_pve_state_timer = 0.0
	_pve_ik_active = false
	_ik_weight = 0.0
	_target_pos = _current_pos
	_play_anim(_base_idle_anim, 0.28)


func _apply_head_look_at(dt: float) -> void:
	if _skeleton == null or _head_bone_idx < 0 or _anim_player == null or not _anim_player.is_playing():
		return

	var look_target := _focus_world
	var max_yaw := MAX_HEAD_YAW_RAD
	var max_down := MAX_HEAD_PITCH_DOWN
	var max_up := MAX_HEAD_PITCH_UP
	var eye_h := EYE_HEIGHT

	if _pve_action == PveAction.ENTERING_STANCE or _pve_action == PveAction.AIMING or _pve_action == PveAction.SHOOTING:
		# Subtle micro-tracking down the shot line while preserving the baked sighting posture.
		max_yaw = 0.22
		max_down = 0.12
		max_up = 0.10
		eye_h = 1.14
	elif _pve_action == PveAction.WALKING:
		max_yaw = 0.36
		max_down = 0.20
		max_up = 0.12
	elif _reaction_active and _reaction_looks_at_camera:
		look_target = _camera_world
	elif _context_mode == "menu" or _context_mode == "briefing":
		look_target = _camera_world.lerp(Vector3(0.0, 0.15, 0.0), 0.25)

	var local_target := _avatar_pivot.to_local(look_target)
	var rel := local_target - Vector3(0.0, eye_h, 0.0)
	var desired_yaw := 0.0
	var desired_pitch := 0.0
	if rel.z > 0.15:
		desired_yaw = clampf(atan2(rel.x, rel.z), -max_yaw, max_yaw)
		var horiz := sqrt(rel.x * rel.x + rel.z * rel.z)
		desired_pitch = clampf(atan2(-rel.y, maxf(0.25, horiz)), -max_up, max_down)

	var alpha := 1.0 - exp(-5.5 * dt)
	_look_yaw = lerpf(_look_yaw, desired_yaw, alpha)
	_look_pitch = lerpf(_look_pitch, desired_pitch, alpha)

	if _neck_bone_idx >= 0:
		var q_neck := Quaternion(Vector3.UP, _look_yaw * 0.35) * Quaternion(Vector3.RIGHT, _look_pitch * 0.35)
		var base_neck := _skeleton.get_bone_pose_rotation(_neck_bone_idx)
		_skeleton.set_bone_pose_rotation(_neck_bone_idx, (base_neck * q_neck).normalized())

	var q_head := Quaternion(Vector3.UP, _look_yaw * 0.65) * Quaternion(Vector3.RIGHT, _look_pitch * 0.65)
	var base_head := _skeleton.get_bone_pose_rotation(_head_bone_idx)
	_skeleton.set_bone_pose_rotation(_head_bone_idx, (base_head * q_head).normalized())


func _apply_dual_arm_ik() -> void:
	if _skeleton == null or _ik_weight <= 0.001:
		return
	var w := clampf(_ik_weight, 0.0, 1.0)

	var left_target_w := _pve_left_hand_world
	var right_target_w := _pve_right_hand_world

	if _pve_use_cue_ray:
		var tip_w := _pve_cue_tip_world
		var back_dir := _pve_cue_back_dir
		var left_origin := tip_w + Vector3(0.0, PVE_LEFT_HAND_Y_OFFSET, 0.0)

		var d_left := PVE_LEFT_RAY_MIN_D
		var left_metrics := _get_arm_metrics_world(_upperarm_l_idx, _lowerarm_l_idx, _hand_l_idx)
		if not left_metrics.is_empty():
			var s_l: Vector3 = left_metrics["shoulder"]
			var r_reach_l := float(left_metrics["total_len"]) * PVE_LEFT_REACH_RATIO
			d_left = _solve_ray_sphere_d(
				left_origin,
				back_dir,
				s_l,
				r_reach_l,
				PVE_LEFT_RAY_MIN_D,
				PVE_LEFT_RAY_MAX_D,
				true
			)

		var r_min := maxf(d_left + PVE_MIN_HAND_GAP, PVE_RIGHT_RAY_MIN_D)
		var r_max := PVE_RIGHT_RAY_MAX_D
		var d_right := clampf(PVE_RIGHT_PREF_D, r_min, r_max)
		var right_metrics := _get_arm_metrics_world(_upperarm_r_idx, _lowerarm_r_idx, _hand_r_idx)
		if not right_metrics.is_empty():
			var s_r: Vector3 = right_metrics["shoulder"]
			var r_reach_r := float(right_metrics["total_len"]) * PVE_RIGHT_REACH_RATIO
			d_right = _solve_ray_sphere_d(
				tip_w,
				back_dir,
				s_r,
				r_reach_r,
				r_min,
				r_max,
				false,
				clampf(PVE_RIGHT_PREF_D, r_min, r_max)
			)

		_pve_last_d_left = d_left
		_pve_last_d_right = d_right
		left_target_w = left_origin + back_dir * d_left
		right_target_w = tip_w + back_dir * d_right
		_pve_left_hand_world = left_target_w
		_pve_right_hand_world = right_target_w

	# Left bridge arm: enforce cloth height floor (y >= 0.022) so bridge hand cups cleanly under shaft with zero cloth clipping.
	left_target_w.y = maxf(left_target_w.y, PVE_LEFT_HAND_MIN_Y)
	_solve_two_bone_arm_ik(
		_upperarm_l_idx,
		_lowerarm_l_idx,
		_hand_l_idx,
		left_target_w,
		Vector3(0.85, -0.22, -0.10),   # Natural outward-left, slightly down pole in skeleton space (+X = left)
		w
	)

	# Right grip arm: natural outward-right, elevated pendulum elbow pole (-X = right, +Y = up, -Z = back).
	right_target_w.y = maxf(right_target_w.y, PVE_LEFT_HAND_MIN_Y)
	_solve_two_bone_arm_ik(
		_upperarm_r_idx,
		_lowerarm_r_idx,
		_hand_r_idx,
		right_target_w,
		Vector3(-0.45, 0.80, -0.45),
		w
	)


func _get_arm_metrics_world(upper_idx: int, lower_idx: int, hand_idx: int) -> Dictionary:
	if _skeleton == null or upper_idx < 0 or lower_idx < 0 or hand_idx < 0:
		return {}
	var xf := _skeleton.global_transform if _skeleton.is_inside_tree() else _avatar_pivot.global_transform
	var s_w := xf * _skeleton.get_bone_global_pose(upper_idx).origin
	var e_w := xf * _skeleton.get_bone_global_pose(lower_idx).origin
	var w_w := xf * _skeleton.get_bone_global_pose(hand_idx).origin
	var total_len := s_w.distance_to(e_w) + e_w.distance_to(w_w)
	if total_len < 0.10:
		return {}
	return {"shoulder": s_w, "total_len": total_len}


func _solve_ray_sphere_d(
	origin: Vector3,
	dir: Vector3,
	center: Vector3,
	radius: float,
	d_min: float,
	d_max: float,
	prefer_min: bool,
	pref_d: float = -1.0
) -> float:
	if d_min >= d_max:
		return d_min
	var m := origin - center
	var b := m.dot(dir)
	var d_closest := -b
	var h_sq := maxf(0.0, m.length_squared() - b * b)
	var disc := radius * radius - h_sq
	if disc >= 0.0:
		var half_chord := sqrt(disc)
		var d_enter := d_closest - half_chord
		var d_exit := d_closest + half_chord
		if d_exit >= d_min and d_enter <= d_max:
			var lo := maxf(d_min, d_enter)
			var hi := minf(d_max, d_exit)
			if prefer_min:
				return lo
			if pref_d >= 0.0:
				return clampf(pref_d, lo, hi)
			return clampf(d_closest, lo, hi)
	return clampf(d_closest, d_min, d_max)


func _solve_two_bone_arm_ik(
	upper_idx: int,
	lower_idx: int,
	hand_idx: int,
	target_world: Vector3,
	pole_bias_skel: Vector3,
	weight: float
) -> void:
	if upper_idx < 0 or lower_idx < 0 or hand_idx < 0:
		return

	var g_up := _skeleton.get_bone_global_pose(upper_idx)
	var g_lo := _skeleton.get_bone_global_pose(lower_idx)
	var g_ha := _skeleton.get_bone_global_pose(hand_idx)

	var s_pos := g_up.origin
	var e_cur := g_lo.origin
	var w_cur := g_ha.origin

	var l1 := s_pos.distance_to(e_cur)
	var l2 := e_cur.distance_to(w_cur)
	if l1 < 0.05 or l2 < 0.05:
		return

	var target_skel := _skeleton.to_local(target_world) if _skeleton.is_inside_tree() else _avatar_pivot.to_local(target_world)
	var to_t := target_skel - s_pos
	var raw_d := to_t.length()
	if raw_d < 1e-5:
		return

	var d_min := absf(l1 - l2) + 0.03
	var d_max := (l1 + l2) * 0.96
	var d := clampf(raw_d, d_min, d_max)
	var u := to_t / raw_d
	var t_clamped := s_pos + u * d

	# Blend current animated elbow outward direction with anatomical pole bias for twist-free stability.
	var cur_mid := s_pos.lerp(w_cur, 0.5)
	var cur_bend := e_cur - cur_mid
	var pole := pole_bias_skel.normalized()
	if cur_bend.length_squared() > 1e-5:
		pole = (cur_bend.normalized() * 0.65 + pole * 0.35).normalized()

	var p := pole - u * pole.dot(u)
	if p.length_squared() < 1e-5:
		p = pole_bias_skel - u * pole_bias_skel.dot(u)
	if p.length_squared() < 1e-5:
		p = u.cross(Vector3.UP)
		if p.length_squared() < 1e-5:
			p = u.cross(Vector3.RIGHT)
	p = p.normalized()

	# Law of Cosines for exact target elbow position.
	var cos_a := clampf((l1 * l1 + d * d - l2 * l2) / (2.0 * l1 * d), -1.0, 1.0)
	var x := l1 * cos_a
	var h := sqrt(maxf(0.0, l1 * l1 - x * x))
	var e_target := s_pos + u * x + p * h

	# Step 1: Rotate upperarm in skeleton space so (e_cur - s_pos) aligns with (e_target - s_pos).
	var d1_cur := (e_cur - s_pos).normalized()
	var d1_tgt := (e_target - s_pos).normalized()
	var q1_skel := Quaternion.IDENTITY.slerp(_shortest_arc_quat(d1_cur, d1_tgt), weight).normalized()

	var up_parent_idx := _skeleton.get_bone_parent(upper_idx)
	var q_up_parent := _skeleton.get_bone_global_pose(up_parent_idx).basis.orthonormalized().get_rotation_quaternion() if up_parent_idx >= 0 else Quaternion.IDENTITY
	var q1_local_delta := (q_up_parent.inverse() * q1_skel * q_up_parent).normalized()
	var q1_base := _skeleton.get_bone_pose_rotation(upper_idx)
	_skeleton.set_bone_pose_rotation(upper_idx, (q1_local_delta * q1_base).normalized())

	# Step 2: Re-read updated elbow/wrist poses and rotate lowerarm to hit t_clamped exactly.
	var g_up_new := _skeleton.get_bone_global_pose(upper_idx)
	var e_now := _skeleton.get_bone_global_pose(lower_idx).origin
	var w_now := _skeleton.get_bone_global_pose(hand_idx).origin

	var d2_cur := (w_now - e_now).normalized()
	var d2_tgt := (t_clamped - e_now).normalized()
	var q2_skel := Quaternion.IDENTITY.slerp(_shortest_arc_quat(d2_cur, d2_tgt), weight).normalized()

	var q_lo_parent := g_up_new.basis.orthonormalized().get_rotation_quaternion()
	var q2_local_delta := (q_lo_parent.inverse() * q2_skel * q_lo_parent).normalized()
	var q2_base := _skeleton.get_bone_pose_rotation(lower_idx)
	_skeleton.set_bone_pose_rotation(lower_idx, (q2_local_delta * q2_base).normalized())


func _shortest_arc_quat(from_dir: Vector3, to_dir: Vector3) -> Quaternion:
	var a := from_dir.normalized()
	var b := to_dir.normalized()
	var d := clampf(a.dot(b), -1.0, 1.0)
	if d > 0.99999:
		return Quaternion.IDENTITY
	if d < -0.9999:
		var ortho := a.cross(Vector3.UP)
		if ortho.length_squared() < 1e-4:
			ortho = a.cross(Vector3.RIGHT)
		return Quaternion(ortho.normalized(), PI)
	var axis := a.cross(b)
	return Quaternion(axis.x, axis.y, axis.z, 1.0 + d).normalized()


func _compute_pve_stand_spot(cue_pos: Vector3, aim_yaw: float) -> Vector3:
	var fwd := Vector2(cos(aim_yaw), sin(aim_yaw))
	var right_2d := Vector2(-sin(aim_yaw), cos(aim_yaw))
	var cue_2d := Vector2(cue_pos.x, cue_pos.z)

	# Ideal stance anchor: behind cue ball along -fwd, shifted slightly left (-right_2d) so right shooting arm
	# and baked cue line align directly over the real cue stick.
	var anchor := cue_2d - right_2d * PVE_STAND_SIDE_OFFSET
	var ideal := anchor - fwd * PVE_STAND_BACK_DIST

	var chosen := ideal
	if _is_inside_pve_stand_box(chosen):
		# Try stepping straight back along -fwd until exiting the tight stance safe box if still within cue reach.
		var t_exit := _ray_exit_box_2d(anchor, -fwd, PVE_STAND_X_SAFE, PVE_STAND_Z_SAFE)
		var ray_spot := anchor - fwd * maxf(PVE_STAND_BACK_DIST, t_exit)
		if t_exit > 0.0 and t_exit <= PVE_MAX_STRAIGHT_BACK_DIST and not _is_inside_table_forbid(ray_spot):
			chosen = ray_spot
		else:
			chosen = _push_outside_pve_stand_safe(ideal)

	chosen.x = clampf(chosen.x, -ROOM_LIMIT_X, ROOM_LIMIT_X)
	chosen.y = clampf(chosen.y, -ROOM_LIMIT_Z, ROOM_LIMIT_Z)
	if _is_inside_pve_stand_box(chosen):
		chosen = _push_outside_pve_stand_safe(chosen)

	return Vector3(chosen.x, FLOOR_Y, chosen.y)


func _is_inside_table_forbid(p: Vector2) -> bool:
	return absf(p.x) < TABLE_FORBID_X and absf(p.y) < TABLE_FORBID_Z


func _is_inside_pve_stand_box(p: Vector2) -> bool:
	return absf(p.x) < PVE_STAND_X_SAFE - 0.002 and absf(p.y) < PVE_STAND_Z_SAFE - 0.002


func _push_outside_pve_stand_safe(p: Vector2) -> Vector2:
	var dx := PVE_STAND_X_SAFE - absf(p.x)
	var dz := PVE_STAND_Z_SAFE - absf(p.y)
	if dx <= dz:
		var sx := 1.0 if p.x >= 0.0 else -1.0
		return Vector2(sx * PVE_STAND_X_SAFE, clampf(p.y, -TABLE_CORNER_Z, TABLE_CORNER_Z))
	var sz := 1.0 if p.y >= 0.0 else -1.0
	return Vector2(clampf(p.x, -TABLE_CORNER_X, TABLE_CORNER_X), sz * PVE_STAND_Z_SAFE)


func _push_outside_table_safe(p: Vector2) -> Vector2:
	var dx := TABLE_SAFE_X - absf(p.x)
	var dz := TABLE_SAFE_Z - absf(p.y)
	if dx <= dz:
		var sx := 1.0 if p.x >= 0.0 else -1.0
		return Vector2(sx * TABLE_SAFE_X, clampf(p.y, -TABLE_CORNER_Z, TABLE_CORNER_Z))
	var sz := 1.0 if p.y >= 0.0 else -1.0
	return Vector2(clampf(p.x, -TABLE_CORNER_X, TABLE_CORNER_X), sz * TABLE_SAFE_Z)


func _ray_exit_box_2d(origin: Vector2, dir: Vector2, half_x: float, half_z: float) -> float:
	var t_exit := INF
	if absf(dir.x) > 1e-5:
		var tx := ((half_x if dir.x > 0.0 else -half_x) - origin.x) / dir.x
		if tx > 0.0:
			t_exit = minf(t_exit, tx)
	if absf(dir.y) > 1e-5:
		var tz := ((half_z if dir.y > 0.0 else -half_z) - origin.y) / dir.y
		if tz > 0.0:
			t_exit = minf(t_exit, tz)
	return t_exit if is_finite(t_exit) else -1.0


func _segment_hits_table_forbid(a: Vector2, b: Vector2) -> bool:
	var d := b - a
	var t_min := 0.0
	var t_max := 1.0

	if absf(d.x) < 1e-6:
		if absf(a.x) >= TABLE_FORBID_X:
			return false
	else:
		var tx1 := (-TABLE_FORBID_X - a.x) / d.x
		var tx2 := (TABLE_FORBID_X - a.x) / d.x
		t_min = maxf(t_min, minf(tx1, tx2))
		t_max = minf(t_max, maxf(tx1, tx2))
		if t_min > t_max:
			return false

	if absf(d.y) < 1e-6:
		if absf(a.y) >= TABLE_FORBID_Z:
			return false
	else:
		var ty1 := (-TABLE_FORBID_Z - a.y) / d.y
		var ty2 := (TABLE_FORBID_Z - a.y) / d.y
		t_min = maxf(t_min, minf(ty1, ty2))
		t_max = minf(t_max, maxf(ty1, ty2))
		if t_min > t_max:
			return false

	return t_max > 0.001 and t_min < 0.999


func _plan_table_perimeter_path(start_pos: Vector3, goal_pos: Vector3) -> Array[Vector3]:
	var s2 := Vector2(start_pos.x, start_pos.z)
	var g2 := Vector2(goal_pos.x, goal_pos.z)
	if _is_inside_table_forbid(s2):
		s2 = _push_outside_table_safe(s2)
	if not _segment_hits_table_forbid(s2, g2):
		return [Vector3(g2.x, FLOOR_Y, g2.y)]

	# 6-node visibility graph: 0=start, 1..4=outer safe corners, 5=goal.
	var pts: Array[Vector2] = [
		s2,
		Vector2(TABLE_CORNER_X, TABLE_CORNER_Z),
		Vector2(TABLE_CORNER_X, -TABLE_CORNER_Z),
		Vector2(-TABLE_CORNER_X, -TABLE_CORNER_Z),
		Vector2(-TABLE_CORNER_X, TABLE_CORNER_Z),
		g2,
	]
	var n := pts.size()
	var dists: Array[float] = []
	var prev: Array[int] = []
	var visited: Array[bool] = []
	dists.resize(n)
	prev.resize(n)
	visited.resize(n)
	for i in range(n):
		dists[i] = INF
		prev[i] = -1
		visited[i] = false
	dists[0] = 0.0

	for _step in range(n):
		var u := -1
		var best_d := INF
		for i in range(n):
			if not visited[i] and dists[i] < best_d:
				best_d = dists[i]
				u = i
		if u < 0 or u == n - 1:
			break
		visited[u] = true
		for v in range(n):
			if visited[v] or v == u:
				continue
			if not _segment_hits_table_forbid(pts[u], pts[v]):
				var nd := dists[u] + pts[u].distance_to(pts[v])
				if nd < dists[v]:
					dists[v] = nd
					prev[v] = u

	var rev: Array[Vector3] = []
	var cur := n - 1
	while cur > 0:
		rev.append(Vector3(pts[cur].x, FLOOR_Y, pts[cur].y))
		cur = prev[cur]
		if cur < 0:
			return [Vector3(g2.x, FLOOR_Y, g2.y)]
	rev.reverse()
	return rev


func _on_animation_finished(anim_name: StringName) -> void:
	var finished := str(anim_name)
	if _pve_action == PveAction.ENTERING_STANCE and finished == ANIM_STANCE_ENTER:
		_transition_to_pve_aiming()
		return
	if _pve_action == PveAction.EXITING_STANCE and finished == ANIM_STANCE_EXIT:
		_finish_pve_exit()
		return
	if _pve_action != PveAction.NONE:
		return

	if _reaction_active:
		_reaction_active = false
		_reaction_looks_at_camera = false
		var next_clip := ANIM_TALK if (_context_mode == "briefing" and _voice_speaking) else _base_idle_anim
		_play_anim(next_clip, CROSSFADE_SEC)


func _play_anim(anim_name: String, blend_sec: float) -> void:
	if _anim_player == null:
		return
	var chosen := anim_name
	if not _anim_player.has_animation(chosen):
		if _anim_player.has_animation(ANIM_IDLE_LOUNGE):
			chosen = ANIM_IDLE_LOUNGE
		elif not _available_anims.is_empty():
			chosen = _available_anims[0]
		else:
			return
	if _current_anim == chosen and _anim_player.is_playing() and chosen in LOOPING_ANIMS:
		return
	_current_anim = chosen
	_anim_player.play(chosen, blend_sec)


func _select_spot(idx: int, instant: bool) -> void:
	_spot_index = clampi(idx, 0, VIP_SPOTS.size() - 1)
	_target_pos = VIP_SPOTS[_spot_index]
	if instant:
		_current_pos = _target_pos
		if _avatar_pivot != null:
			_avatar_pivot.position = _current_pos


func _is_spot_obstructed(spot: Vector3, cam_pos: Vector3, cue_pos: Vector3, cue_dir: Vector3) -> bool:
	var s2 := Vector2(spot.x, spot.z)
	var c2 := Vector2(cam_pos.x, cam_pos.z)
	if s2.distance_to(c2) < 1.12:
		return true

	# Check rear cue stick shaft clearance (extends ~1.65m behind cue ball along -cue_dir).
	var q2 := Vector2(cue_pos.x, cue_pos.z)
	var back2 := Vector2(-cue_dir.x, -cue_dir.z).normalized()
	if _dist_point_segment_2d(s2, q2, q2 + back2 * 1.68) < 0.72:
		return true

	# Check direct sightline between camera and cue ball so she never blocks aiming view.
	if _dist_point_segment_2d(s2, c2, q2) < 0.58:
		return true

	return false


func _choose_best_spot(cam_pos: Vector3, cue_pos: Vector3, cue_dir: Vector3) -> int:
	var best_idx := 0
	var best_score := -1e9
	var c2 := Vector2(cam_pos.x, cam_pos.z)
	var q2 := Vector2(cue_pos.x, cue_pos.z)
	var back2 := Vector2(-cue_dir.x, -cue_dir.z).normalized()

	for i in range(4): # Gameplay spots 0..3 (Spot 4 is dedicated to Sand-Table briefing)
		var s2 := Vector2(VIP_SPOTS[i].x, VIP_SPOTS[i].z)
		var d_cam := s2.distance_to(c2)
		var d_cue := _dist_point_segment_2d(s2, q2, q2 + back2 * 1.68)
		var d_los := _dist_point_segment_2d(s2, c2, q2)
		var score := minf(d_cam, 3.2) + minf(d_cue, 2.0) * 1.4 + minf(d_los, 2.0) * 1.6
		if i == 0:
			score += 0.25 # Slight preference for hero North-Center-Right spot when clear.
		if _is_spot_obstructed(VIP_SPOTS[i], cam_pos, cue_pos, cue_dir):
			score -= 10.0
		if score > best_score:
			best_score = score
			best_idx = i
	return best_idx


func _dist_point_segment_2d(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-6:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _apply_shadow_policy() -> void:
	# Never run skinned-mesh shadow passes on mobile or Low/Medium presets (saves huge GPU skinning cost).
	var cast := (not _is_mobile) and (_shadow_quality >= 2)
	var mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for mi in _mesh_instances:
		if mi != null:
			mi.cast_shadow = mode


func _apply_visibility_and_lighting() -> void:
	var active_proc := is_effectively_enabled()
	var show_now := active_proc and (not _camera_hidden)
	if _avatar_pivot != null:
		_avatar_pivot.visible = show_now
	if _key_light != null:
		_key_light.visible = show_now
	if _rim_light != null:
		_rim_light.visible = show_now
	if _anim_player != null:
		if active_proc:
			if not _anim_player.is_playing():
				_play_anim(_current_anim if not _current_anim.is_empty() else ANIM_IDLE_LOUNGE, 0.0)
		else:
			_anim_player.pause()
	set_process(active_proc)
