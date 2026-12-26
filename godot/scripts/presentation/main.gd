extends Node3D

## Root orchestrator for Chinese 8-Ball Simulator.
## Strictly decoupled above pure C++20 physics (core/, gdext/, sim_bridge.gd):
## drives Menu, FreePlayMode, ChallengeMode, SandTableOverlay, Coach Demo, & Replay.

const MIN_POWER := 0.5
const MAX_POWER := 10.5
const MAX_TIP_RADIUS := 0.80
const SETTLE_DURATION := 0.55
const COACH_DEMO_PREP_DURATION := 1.35
const COACH_DEMO_GAP_DURATION := 0.90
const UI_SCALES: Array[float] = [0.85, 1.0, 1.15, 1.30]

enum AppMode {
	MENU,
	FREE_PLAY,
	CHALLENGE,
}

enum PlayPhase {
	SAND_TABLE_BRIEF,
	AIMING,
	CHARGING,
	COACH_DEMO_PREP,
	COACH_DEMO_WAIT,
	SIMULATING,
	SETTLING,
	BALL_IN_HAND,
	RESULT,
}

var sim_bridge: SimBridge = SimBridge.new()
var progress_store: ProgressStore = ProgressStore.new()
var graphics_settings: GraphicsSettings = GraphicsSettings.new()
var free_play_mode: FreePlayMode = FreePlayMode.new()
var challenge_mode: ChallengeMode = null
var active_mode: GameMode = null
var game_mode: GameMode = null # Alias pointing to active_mode for compatibility.
var shot_history: ShotHistory = ShotHistory.new()
var replay_ctrl: ReplayController = ReplayController.new()

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var table_builder: TableBuilder = $TableBuilder
@onready var ball_manager: BallManager = $BallManager
@onready var cue_visual: CueVisual = $CueVisual
@onready var aim_assist: AimAssist = $AimAssist
@onready var sand_table: SandTableOverlay = $SandTableOverlay
@onready var vfx: VfxManager = $VfxManager
@onready var camera_rig: CameraRig = $CameraRig
@onready var hud: HudController = $HudController
@onready var menu_ctrl: MenuController = $MenuController
@onready var settings_menu: SettingsMenu = $SettingsMenu
@onready var audio: ProceduralAudio = $ProceduralAudio
@onready var voice: VoiceManager = $VoiceManager
@onready var graphics_mgr: GraphicsManager = $GraphicsManager

var _stages: Array[Dictionary] = []
var _current_stage_idx: int = 0
var app_mode: int = AppMode.MENU
var phase: int = PlayPhase.AIMING
var current_state: Dictionary = {}

# Shot parameters.
var aim_yaw: float = 0.0
var tip_x: float = 0.0
var tip_y: float = 0.0
var user_elevation_deg: float = 3.0
var min_elevation_deg: float = 0.0
var effective_elevation_deg: float = 3.0
var _blocker_type: String = "none"
var _blocker_ball_id: int = -1
var preset_power: float = 3.8
var charge_power: float = 0.8

# Coach demo state machine.
var _demo_active: bool = false
var _demo_step: int = 0
var _demo_prep_timer: float = 0.0
var _demo_wait_timer: float = 0.0
var _demo_target_shot: Dictionary = {}
var _demo_start_yaw: float = 0.0
var _demo_start_tx: float = 0.0
var _demo_start_ty: float = 0.0
var _demo_start_elev: float = 3.0
var _demo_start_power: float = 2.5
var _is_coach_demo_playback: bool = false
var _pending_result_eval: Dictionary = {}

# Input & lifecycle state.
var _lmb_dragging: bool = false
var _rmb_dragging: bool = false
var _preview_dirty: bool = true
var _charge_mouse_moved: bool = false
var _charge_hold_time: float = 0.0
var _settle_timer: float = 0.0
var _last_contact_pos: Vector3 = Vector3.ZERO
var _has_last_contact_pos: bool = false
var _last_target_ball_id: int = -1
var _cue_pos_at_shot: Vector3 = Vector3.ZERO
var _ui_scale_index: int = 1
var _last_shot_summary_text: String = "等待击球 — 按住 Space 后拉松手出杆"
var _bih_preview_mesh: MeshInstance3D = null
var _bih_preview_mat: StandardMaterial3D = null
var _bih_pos: Vector3 = Vector3(-0.635, 0.028575, 0.0)
var _bih_valid: bool = false
var _saved_state_for_replay: Dictionary = {}
var _pending_shot_summary: Dictionary = {}
var _aim_idle_timer: float = 0.0
var _idle_nudge_count: int = 0
var _idle_next_threshold: float = 20.0
var _last_miss_voice_time_sec: float = -100.0


func _ready() -> void:
	if not sim_bridge.initialize():
		hud.show_banner("GDExtension 初始化失败: " + sim_bridge.last_error, Color(1.0, 0.35, 0.35), 10.0)
		return

	_stages = ChallengeCatalog.get_all_stages()
	challenge_mode = ChallengeMode.new(progress_store)
	free_play_mode.setup(sim_bridge)
	challenge_mode.setup(sim_bridge)
	active_mode = free_play_mode
	game_mode = free_play_mode

	var geom := sim_bridge.get_table_geometry()
	var ball_r := sim_bridge.get_ball_radius()

	table_builder.build(geom)
	ball_manager.setup(ball_r, geom.get("pockets", []))
	cue_visual.setup(ball_r)
	aim_assist.setup(ball_r, geom.get("pockets", []))
	sand_table.setup(ball_r, geom.get("pockets", []), camera_rig)
	_build_ball_in_hand_preview(ball_r)

	graphics_mgr.setup(world_env, table_builder, ball_manager, vfx, audio, hud, voice)
	_sync_ui_scale_index_from_settings()
	graphics_mgr.apply_all(graphics_settings)

	replay_ctrl.event_triggered.connect(_on_replay_event)
	replay_ctrl.playback_finished.connect(_on_playback_finished)

	hud.tip_changed.connect(_on_hud_tip_changed)
	hud.tip_reset_requested.connect(_reset_tip)
	hud.elevation_changed.connect(_on_hud_elevation_changed)
	hud.power_changed.connect(_on_hud_power_changed)
	hud.action_requested.connect(_on_hud_action)
	hud.set_ui_scale_label(UI_SCALES[_ui_scale_index])
	hud.set_cloth_theme_label(table_builder.get_cloth_theme())

	menu_ctrl.enter_free_play_requested.connect(enter_free_play)
	menu_ctrl.open_stage_select_requested.connect(open_stage_select)
	menu_ctrl.back_to_main_menu_requested.connect(enter_main_menu)
	menu_ctrl.stage_selected.connect(func(idx: int) -> void: start_challenge_stage(idx, true))
	menu_ctrl.coach_guided_requested.connect(start_coach_guided)
	menu_ctrl.solo_start_requested.connect(start_challenge_solo)
	menu_ctrl.retry_stage_requested.connect(retry_challenge_stage)
	menu_ctrl.next_stage_requested.connect(func() -> void: start_challenge_stage(_current_stage_idx + 1, true))
	menu_ctrl.open_settings_requested.connect(open_settings_menu)
	menu_ctrl.replay_briefing_voice_requested.connect(_replay_current_stage_briefing)

	settings_menu.settings_changed.connect(_on_graphics_settings_changed)
	settings_menu.closed.connect(_on_settings_menu_closed)

	enter_main_menu()


# ---------------------------------------------------------------------------
# High-Level App & Mode Transitions
# ---------------------------------------------------------------------------

func enter_main_menu() -> void:
	_cancel_active_actions()
	voice.stop_voice()
	_reset_aim_idle_timer()
	app_mode = AppMode.MENU
	active_mode = free_play_mode
	game_mode = free_play_mode
	phase = PlayPhase.AIMING
	sand_table.clear_all()
	aim_assist.clear()
	hud.set_coach_guide(false)
	hud.set_hud_visible(false)

	# Show iconic 16-ball rack on live gently orbiting Xingpai table.
	current_state = free_play_mode.load_preset("chinese_8ball")
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	camera_rig.update_menu_orbit(0.016)
	table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
	menu_ctrl.show_main_menu(progress_store.get_summary(_stages.size()))


func enter_free_play() -> void:
	_cancel_active_actions()
	voice.stop_voice()
	_reset_aim_idle_timer()
	app_mode = AppMode.FREE_PLAY
	active_mode = free_play_mode
	game_mode = free_play_mode
	sand_table.clear_all()
	menu_ctrl.hide_all()
	hud.set_coach_guide(false)
	hud.apply_capabilities(free_play_mode.get_hud_capabilities())
	hud.set_hud_visible(true)

	camera_rig.set_mode(CameraRig.Mode.AIM)
	load_rack_preset("chinese_8ball")
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
	hud.show_banner("自由练球模式 — 按住 Space 后拉松手击球", Color(0.45, 0.90, 1.0), 2.4)


func open_stage_select() -> void:
	_cancel_active_actions()
	voice.stop_voice()
	_reset_aim_idle_timer()
	app_mode = AppMode.MENU
	sand_table.clear_all()
	aim_assist.clear()
	hud.set_coach_guide(false)
	hud.set_hud_visible(false)
	menu_ctrl.show_stage_select(_stages, progress_store)


func start_challenge_stage(stage_idx: int, show_sand_table: bool = true) -> void:
	if _stages.is_empty():
		return
	_cancel_active_actions()
	_reset_aim_idle_timer()
	_current_stage_idx = clampi(stage_idx, 0, _stages.size() - 1)
	var stage: Dictionary = _stages[_current_stage_idx]

	app_mode = AppMode.CHALLENGE
	active_mode = challenge_mode
	game_mode = challenge_mode
	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}
	_pending_result_eval = {}

	current_state = challenge_mode.start_stage(stage, false)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_apply_stage_start_aim(stage)
	_update_cue_clearance()
	_preview_dirty = true

	hud.set_coach_guide(false)
	hud.apply_capabilities(challenge_mode.get_hud_capabilities())
	hud.update_task_card(challenge_mode.get_task_card_info())
	_last_shot_summary_text = "准备挑战：%s %s" % [str(stage.get("id", "")), str(stage.get("title", ""))]

	sand_table.configure_stage(challenge_mode.get_sand_table_markers(), show_sand_table)
	aim_assist.clear()

	if show_sand_table:
		phase = PlayPhase.SAND_TABLE_BRIEF
		hud.set_hud_visible(false)
		camera_rig.update_sand_table(0.016, true)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		menu_ctrl.show_sand_table_brief(stage, challenge_mode.get_best_stars())
		voice.play_stage_briefing(str(stage.get("id", "")))
	else:
		voice.stop_voice()
		phase = PlayPhase.AIMING
		hud.set_hud_visible(true)
		camera_rig.set_mode(CameraRig.Mode.AIM)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		_refresh_hud()


func start_coach_guided() -> void:
	if _stages.is_empty():
		return
	_cancel_active_actions()
	voice.stop_voice()
	_reset_aim_idle_timer()
	var stage: Dictionary = _stages[_current_stage_idx]
	app_mode = AppMode.CHALLENGE
	active_mode = challenge_mode
	game_mode = challenge_mode
	current_state = challenge_mode.start_stage(stage, false)
	challenge_mode.set_guided_mode(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_apply_stage_start_aim(stage)

	menu_ctrl.hide_all()
	sand_table.configure_stage(challenge_mode.get_sand_table_markers(), false)
	hud.set_coach_guide(false)
	hud.apply_capabilities(challenge_mode.get_hud_capabilities())
	hud.update_task_card(challenge_mode.get_task_card_info())
	hud.set_hud_visible(true)
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)

	_begin_coach_demo_step(0)


func start_challenge_solo() -> void:
	if _stages.is_empty():
		return
	_cancel_active_actions()
	voice.stop_voice()
	_reset_aim_idle_timer()
	var stage: Dictionary = _stages[_current_stage_idx]
	app_mode = AppMode.CHALLENGE
	active_mode = challenge_mode
	game_mode = challenge_mode
	challenge_mode.set_guided_mode(false)
	_apply_stage_start_aim(stage)
	_update_cue_clearance()
	_preview_dirty = true

	menu_ctrl.hide_all()
	sand_table.set_briefing_active(false)
	hud.set_coach_guide(false)
	hud.apply_capabilities(challenge_mode.get_hud_capabilities())
	hud.update_task_card(challenge_mode.get_task_card_info())
	hud.set_hud_visible(true)
	phase = PlayPhase.AIMING
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
	hud.show_banner("独立实战：瞄准后按住 Space 后拉松手击球", Color(0.45, 0.94, 0.72), 2.0)
	_refresh_hud()


func retry_challenge_stage() -> void:
	if _stages.is_empty() or app_mode != AppMode.CHALLENGE:
		return
	var keep_guided := challenge_mode.guided_mode
	_cancel_active_actions()
	voice.stop_voice()
	_reset_aim_idle_timer()
	var stage: Dictionary = _stages[_current_stage_idx]
	current_state = challenge_mode.reset_stage(keep_guided)
	challenge_mode.set_guided_mode(keep_guided)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_apply_stage_start_aim(stage)
	_update_cue_clearance()
	_preview_dirty = true
	_pending_result_eval = {}

	menu_ctrl.hide_all()
	sand_table.configure_stage(challenge_mode.get_sand_table_markers(), false)
	hud.apply_capabilities(challenge_mode.get_hud_capabilities())
	hud.update_task_card(challenge_mode.get_task_card_info())
	hud.set_hud_visible(true)
	_apply_guided_markers()
	phase = PlayPhase.AIMING
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	hud.show_banner("已重置本关（%s %s）" % [str(stage.get("id", "")), str(stage.get("title", ""))], Color(0.98, 0.88, 0.45), 1.6)
	_refresh_hud()


func _begin_coach_demo_step(step_idx: int) -> void:
	challenge_mode.step_index = step_idx
	var cshot := challenge_mode.get_active_coach_shot()
	if cshot.is_empty():
		_finish_coach_demo_to_player()
		return
	_demo_active = true
	_demo_step = step_idx
	_demo_target_shot = cshot
	_demo_start_yaw = aim_yaw
	_demo_start_tx = tip_x
	_demo_start_ty = tip_y
	_demo_start_elev = user_elevation_deg
	_demo_start_power = preset_power
	_demo_prep_timer = COACH_DEMO_PREP_DURATION
	phase = PlayPhase.COACH_DEMO_PREP
	hud.update_task_card(challenge_mode.get_task_card_info())
	var caption := challenge_mode.get_active_coach_caption()
	if caption.is_empty():
		caption = "教练示范：请留意瞄准线、击球点与力度"
	hud.show_banner(caption, Color(1.0, 0.84, 0.28), COACH_DEMO_PREP_DURATION + 2.5)
	_preview_dirty = true


func _execute_coach_demo_shot() -> void:
	aim_yaw = float(_demo_target_shot.get("aim_yaw", aim_yaw))
	tip_x = float(_demo_target_shot.get("tip_x", 0.0))
	tip_y = float(_demo_target_shot.get("tip_y", 0.0))
	user_elevation_deg = clampf(float(_demo_target_shot.get("elevation_deg", 3.0)), 3.0, 65.0)
	preset_power = float(_demo_target_shot.get("speed", 3.0))
	_update_cue_clearance()

	var summary := sim_bridge.simulate_shot(current_state, _demo_target_shot)
	if summary.is_empty() or summary.has("error"):
		_finish_coach_demo_to_player()
		return

	_is_coach_demo_playback = true
	_cue_pos_at_shot = _get_cue_pos()
	var preview_target := _cue_pos_at_shot + Vector3(cos(aim_yaw), 0.0, sin(aim_yaw)) * 0.90
	_last_contact_pos = preview_target
	_has_last_contact_pos = true
	_pending_shot_summary = summary.duplicate(true)

	var pull := 0.025 + clampf((preset_power - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0) * 0.28
	cue_visual.trigger_strike(pull)
	audio.play_cue_strike(preset_power, _cue_pos_at_shot)
	_emit_strike_chalk_vfx(_cue_pos_at_shot, aim_yaw, preset_power, tip_x, tip_y)
	aim_assist.clear()
	camera_rig.begin_shot(_cue_pos_at_shot, aim_yaw, preview_target)
	phase = PlayPhase.SIMULATING
	replay_ctrl.start(summary, false)


func _finish_coach_demo_to_player() -> void:
	_demo_active = false
	_is_coach_demo_playback = false
	camera_rig.end_shot()
	audio.stop_rolling()
	var stage: Dictionary = _stages[_current_stage_idx]
	current_state = challenge_mode.reset_stage(true)
	challenge_mode.set_guided_mode(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_apply_stage_start_aim(stage)
	_update_cue_clearance()
	_preview_dirty = true
	_apply_guided_markers()
	hud.update_task_card(challenge_mode.get_task_card_info())
	phase = PlayPhase.AIMING
	_reset_aim_idle_timer()
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	hud.show_banner("轮到你啦！参考金圈击球点与金标力度出杆", Color(0.36, 0.96, 0.68), 3.0)
	_refresh_hud()


func _apply_guided_markers() -> void:
	if app_mode == AppMode.CHALLENGE and challenge_mode != null and challenge_mode.guided_mode:
		var cshot := challenge_mode.get_active_coach_shot()
		if not cshot.is_empty():
			hud.set_coach_guide(
				true,
				float(cshot.get("tip_x", 0.0)),
				float(cshot.get("tip_y", 0.0)),
				float(cshot.get("speed", 3.0))
			)
			return
	hud.set_coach_guide(false)


func _apply_stage_start_aim(stage: Dictionary) -> void:
	aim_yaw = float(stage.get("recommended_aim_yaw", _compute_default_aim_yaw(current_state)))
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	preset_power = 3.0
	var cshots: Array = stage.get("coach_shots", [])
	if not cshots.is_empty():
		var c0: Dictionary = cshots[0]
		# Give player a comfortable starting elevation on rail-frozen / swerve stages only if rail auto-lifts.
		preset_power = clampf(float(c0.get("speed", 3.0)) * 0.92, MIN_POWER, MAX_POWER)


func _cancel_active_actions() -> void:
	replay_ctrl.stop()
	audio.stop_rolling()
	camera_rig.end_shot()
	_demo_active = false
	_is_coach_demo_playback = false
	_demo_prep_timer = 0.0
	_demo_wait_timer = 0.0
	_settle_timer = 0.0
	_lmb_dragging = false
	_rmb_dragging = false
	if _bih_preview_mesh != null:
		_bih_preview_mesh.visible = false


# ---------------------------------------------------------------------------
# Free-Play Rack Presets & Core Shot Lifecycle
# ---------------------------------------------------------------------------

func load_rack_preset(preset_name: String) -> void:
	replay_ctrl.stop()
	replay_ctrl.duration = 0.0
	audio.stop_rolling()
	camera_rig.end_shot()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}
	_has_last_contact_pos = false
	_last_target_ball_id = -1
	_settle_timer = 0.0
	shot_history.clear()
	phase = PlayPhase.AIMING
	current_state = free_play_mode.load_preset(preset_name)
	active_mode = free_play_mode
	game_mode = free_play_mode
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_bih_preview_mesh.visible = false

	aim_yaw = _compute_default_aim_yaw(current_state)
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	preset_power = 9.0 if preset_name == "chinese_8ball" else 3.2
	_last_shot_summary_text = "已加载：%s" % free_play_mode.get_preset_display_name()
	_update_cue_clearance()
	_preview_dirty = true
	_refresh_hud()
	hud.show_banner("已加载：" + free_play_mode.get_preset_display_name(), Color(0.45, 0.92, 0.72), 1.8)


func _update_cue_clearance() -> void:
	if not sim_bridge.is_ready() or current_state.is_empty():
		min_elevation_deg = 0.0
		_blocker_type = "none"
		_blocker_ball_id = -1
		effective_elevation_deg = clampf(user_elevation_deg, 3.0, 65.0)
		return
	var clearance_input := {
		"cue_ball_id": 0,
		"aim_yaw": aim_yaw,
		"speed": charge_power if phase == PlayPhase.CHARGING else preset_power,
		"tip_x": tip_x,
		"tip_y": tip_y,
		"elevation_deg": user_elevation_deg,
	}
	var res := sim_bridge.compute_cue_clearance(current_state, clearance_input)
	if res.is_empty() or res.has("error"):
		min_elevation_deg = 0.0
		_blocker_type = "none"
		_blocker_ball_id = -1
	else:
		min_elevation_deg = float(res.get("min_elevation_deg", 0.0))
		_blocker_type = str(res.get("blocker_type", "none"))
		_blocker_ball_id = int(res.get("blocker_ball_id", -1))
	effective_elevation_deg = clampf(maxf(user_elevation_deg, min_elevation_deg), 3.0, 65.0)


func build_shot_input(speed_mps: float) -> Dictionary:
	return {
		"cue_ball_id": 0,
		"aim_yaw": aim_yaw,
		"speed": clampf(speed_mps, MIN_POWER, MAX_POWER),
		"tip_x": tip_x,
		"tip_y": tip_y,
		"elevation_deg": effective_elevation_deg,
	}


func trigger_shot(custom_speed: float = -1.0) -> Dictionary:
	if not sim_bridge.is_ready() or current_state.is_empty():
		return {}
	if phase == PlayPhase.SIMULATING or phase == PlayPhase.COACH_DEMO_PREP or phase == PlayPhase.COACH_DEMO_WAIT or phase == PlayPhase.SAND_TABLE_BRIEF or phase == PlayPhase.RESULT:
		return {}
	if phase == PlayPhase.SETTLING:
		_finish_settling()

	var speed := preset_power if custom_speed < 0.0 else clampf(custom_speed, MIN_POWER, MAX_POWER)
	_update_cue_clearance()
	var shot_input := build_shot_input(speed)

	var hist_shot := shot_input.duplicate(true)
	hist_shot["user_elevation_deg"] = user_elevation_deg
	shot_history.push(current_state, hist_shot)
	preset_power = speed

	var summary := sim_bridge.simulate_shot(current_state, shot_input)
	if summary.is_empty() or summary.has("error"):
		return summary

	_is_coach_demo_playback = false
	_cue_pos_at_shot = _get_cue_pos()
	var pv := aim_assist.get_last_preview()
	var preview_target := _cue_pos_at_shot + Vector3(cos(aim_yaw), 0.0, sin(aim_yaw)) * 0.90
	_last_target_ball_id = -1
	if not pv.is_empty() and int(pv.get("first_contact_ball_id", -1)) > 0:
		_last_target_ball_id = int(pv.get("first_contact_ball_id", -1))
		var g_arr: Variant = pv.get("ghost_ball_pos", [])
		if g_arr is Array and (g_arr as Array).size() >= 3:
			var ga := g_arr as Array
			preview_target = Vector3(float(ga[0]), float(ga[1]), float(ga[2]))
	_last_contact_pos = preview_target
	_has_last_contact_pos = true

	_pending_shot_summary = summary.duplicate(true)
	voice.stop_voice()
	_reset_aim_idle_timer()
	var pull := 0.025 + clampf((speed - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0) * 0.28
	cue_visual.trigger_strike(pull)
	audio.play_cue_strike(speed, _cue_pos_at_shot)
	_emit_strike_chalk_vfx(_cue_pos_at_shot, aim_yaw, speed, tip_x, tip_y)
	aim_assist.clear()
	_bih_preview_mesh.visible = false
	camera_rig.begin_shot(_cue_pos_at_shot, aim_yaw, preview_target)
	phase = PlayPhase.SIMULATING
	replay_ctrl.start(summary, false)
	_refresh_hud()
	return summary


func start_replay() -> void:
	if not replay_ctrl.has_recording() or phase == PlayPhase.CHARGING or phase == PlayPhase.COACH_DEMO_PREP:
		hud.show_banner("暂无可回放的击球记录", Color(0.98, 0.76, 0.36), 1.5)
		return
	var replay_summary := _pending_shot_summary if not _pending_shot_summary.is_empty() else active_mode.last_summary
	if replay_summary.is_empty():
		hud.show_banner("暂无可回放的击球记录", Color(0.98, 0.76, 0.36), 1.5)
		return
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase != PlayPhase.SIMULATING:
		_saved_state_for_replay = current_state.duplicate(true)
	phase = PlayPhase.SIMULATING
	aim_assist.clear()
	_bih_preview_mesh.visible = false
	ball_manager.clear_drop_animations()
	camera_rig.begin_shot(_cue_pos_at_shot, aim_yaw, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
	replay_ctrl.start(replay_summary, true)
	hud.show_banner("回放上一杆 (%.2fx)" % replay_ctrl.get_speed(), Color(0.55, 0.85, 1.0), 1.5)


func undo_last_shot() -> void:
	if app_mode == AppMode.CHALLENGE:
		retry_challenge_stage()
		return
	if shot_history.is_empty():
		hud.show_banner("没有可撤销的击球", Color(0.98, 0.76, 0.36), 1.4)
		return
	replay_ctrl.stop()
	audio.stop_rolling()
	camera_rig.end_shot()
	_settle_timer = 0.0
	var entry := shot_history.pop()
	current_state = entry.get("state", current_state)
	var prev_shot: Dictionary = entry.get("shot_input", {})
	if not prev_shot.is_empty():
		aim_yaw = float(prev_shot.get("aim_yaw", aim_yaw))
		tip_x = float(prev_shot.get("tip_x", 0.0))
		tip_y = float(prev_shot.get("tip_y", 0.0))
		user_elevation_deg = clampf(float(prev_shot.get("user_elevation_deg", prev_shot.get("elevation_deg", 3.0))), 3.0, 65.0)
		preset_power = float(prev_shot.get("speed", preset_power))
	active_mode.current_state = current_state.duplicate(true)
	active_mode._sync_potted_ids(current_state)
	phase = PlayPhase.AIMING
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_update_cue_clearance()
	_preview_dirty = true
	hud.show_banner("已恢复上一杆击球前球局", Color(0.98, 0.88, 0.45), 1.6)
	_refresh_hud()


func toggle_ball_in_hand() -> void:
	if not bool(active_mode.get_hud_capabilities().get("allow_ball_in_hand", false)):
		return
	if phase == PlayPhase.SIMULATING:
		return
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase == PlayPhase.BALL_IN_HAND:
		phase = PlayPhase.AIMING
		_bih_preview_mesh.visible = false
		_preview_dirty = true
		hud.show_banner("已退出自由摆球模式", Color(0.75, 0.88, 0.96), 1.2)
	else:
		phase = PlayPhase.BALL_IN_HAND
		aim_assist.clear()
		_update_ball_in_hand_cursor(get_viewport().get_mouse_position())
		hud.show_banner("自由摆球模式：移动鼠标选位，左键确认 (B/Esc取消)", Color(0.45, 0.95, 0.58), 2.5)
	_refresh_hud()


func toggle_cloth_theme() -> String:
	var next := "blue" if table_builder.get_cloth_theme() == "green" else "green"
	graphics_settings.set_value("cloth_theme", next)
	graphics_mgr.apply_all(graphics_settings)
	graphics_settings.save_settings()
	var label := "星牌经典翠绿" if next == "green" else "乔氏赛场湖蓝"
	hud.show_banner("台呢：%s" % label, Color(0.45, 0.92, 0.65) if next == "green" else Color(0.40, 0.85, 1.0), 1.4)
	return next


func cycle_ui_scale() -> float:
	_ui_scale_index = (_ui_scale_index + 1) % UI_SCALES.size()
	var factor := UI_SCALES[_ui_scale_index]
	graphics_settings.set_value("ui_scale", factor)
	graphics_mgr.apply_all(graphics_settings)
	graphics_settings.save_settings()
	hud.show_banner("UI 缩放：%d%%" % int(round(factor * 100.0)), Color(0.55, 0.88, 1.0), 1.2)
	return factor


func get_ui_scale() -> float:
	return UI_SCALES[_ui_scale_index]


func open_settings_menu() -> void:
	_lmb_dragging = false
	_rmb_dragging = false
	settings_menu.open(graphics_settings)


func toggle_settings_menu() -> void:
	if settings_menu.is_open():
		settings_menu.close(true)
	else:
		open_settings_menu()


func _on_graphics_settings_changed() -> void:
	_sync_ui_scale_index_from_settings()
	graphics_mgr.apply_all(graphics_settings)


func _on_settings_menu_closed() -> void:
	graphics_settings.save_settings()


func _sync_ui_scale_index_from_settings() -> void:
	var best_idx := 1
	var best_diff := INF
	for i in range(UI_SCALES.size()):
		var diff := absf(UI_SCALES[i] - graphics_settings.ui_scale)
		if diff < best_diff:
			best_diff = diff
			best_idx = i
	_ui_scale_index = best_idx


func _sync_ball_contact_ao() -> void:
	if table_builder != null and ball_manager != null:
		table_builder.update_ball_contact_ao(ball_manager.get_ball_ao_array())


func _emit_strike_chalk_vfx(cue_pos: Vector3, yaw: float, speed: float, tx: float, ty: float) -> void:
	if vfx == null:
		return
	var aim_dir := Vector3(cos(yaw), 0.0, sin(yaw))
	var ball_r := sim_bridge.get_ball_radius()
	var chalk_pos := cue_pos - aim_dir * (ball_r * 0.92) + Vector3(0.0, ty * ball_r * 0.5, 0.0)
	vfx.emit_chalk_puff(chalk_pos, aim_dir, speed, Vector2(tx, ty).length())


# ---------------------------------------------------------------------------
# Per-Frame Simulation, Coach Demo, Camera & Overlays
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if not sim_bridge.is_ready():
		return

	if app_mode == AppMode.MENU:
		audio.stop_rolling()
		camera_rig.update_menu_orbit(delta)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(false, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, 0.0, delta)
		return

	if phase == PlayPhase.SAND_TABLE_BRIEF:
		audio.stop_rolling()
		camera_rig.update_sand_table(delta, false)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(false, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, 0.0, delta)
		return

	if phase == PlayPhase.COACH_DEMO_PREP:
		audio.stop_rolling()
		_demo_prep_timer -= delta
		var progress := clampf(1.0 - _demo_prep_timer / COACH_DEMO_PREP_DURATION, 0.0, 1.0)
		var eased := 1.0 - pow(1.0 - progress, 3.0)
		aim_yaw = lerp_angle(_demo_start_yaw, float(_demo_target_shot.get("aim_yaw", _demo_start_yaw)), eased)
		tip_x = lerpf(_demo_start_tx, float(_demo_target_shot.get("tip_x", 0.0)), eased)
		tip_y = lerpf(_demo_start_ty, float(_demo_target_shot.get("tip_y", 0.0)), eased)
		user_elevation_deg = lerpf(_demo_start_elev, float(_demo_target_shot.get("elevation_deg", 3.0)), eased)
		preset_power = lerpf(_demo_start_power, float(_demo_target_shot.get("speed", 3.0)), eased)
		_update_cue_clearance()
		_preview_dirty = true
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, delta, false, effective_elevation_deg)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		var demo_ratio := clampf((preset_power - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0)
		cue_visual.update_transform(true, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, demo_ratio, delta)
		aim_assist.update_overlay(_get_cue_pos(), aim_yaw, sim_bridge, current_state, build_shot_input(preset_power))
		_refresh_hud()
		if _demo_prep_timer <= 0.0:
			_execute_coach_demo_shot()
		return

	if phase == PlayPhase.COACH_DEMO_WAIT:
		audio.stop_rolling()
		_demo_wait_timer -= delta
		camera_rig.update_shot_camera(delta, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(false, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, 0.0, delta)
		if _demo_wait_timer <= 0.0:
			camera_rig.end_shot()
			camera_rig.set_mode(CameraRig.Mode.AIM)
			_begin_coach_demo_step(_demo_step + 1)
		return

	if phase == PlayPhase.RESULT:
		audio.stop_rolling()
		camera_rig.update_shot_camera(delta, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(false, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, 0.0, delta)
		return

	_process_continuous_keys(delta)

	if phase == PlayPhase.CHARGING:
		_charge_hold_time += delta
		if not _charge_mouse_moved and _charge_hold_time > 0.14:
			var ramp_rate := 2.8 if charge_power < 4.5 else 5.2
			charge_power = minf(MAX_POWER, charge_power + ramp_rate * delta)
			_preview_dirty = true

	var aiming_now := (phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING)
	if (app_mode == AppMode.FREE_PLAY or app_mode == AppMode.CHALLENGE) and phase == PlayPhase.AIMING and not _demo_active and (settings_menu == null or not settings_menu.is_open()):
		_aim_idle_timer += delta
		if _idle_nudge_count < 3 and _aim_idle_timer >= _idle_next_threshold and not voice.is_speaking():
			if voice.play_idle_nudge():
				_idle_nudge_count += 1
				_idle_next_threshold = _aim_idle_timer + (28.0 if _idle_nudge_count == 1 else 32.0)

	if aiming_now and _preview_dirty:
		_update_cue_clearance()

	if phase == PlayPhase.SIMULATING:
		var t := replay_ctrl.advance(delta)
		if phase == PlayPhase.SIMULATING:
			var sample := sim_bridge.sample_last_shot(t)
			if not sample.is_empty():
				ball_manager.apply_state(sample, aim_assist.shows_spin_arrow(), true, delta * replay_ctrl.get_speed())
				_sync_ball_contact_ao()
				var metrics := _compute_active_focus_and_speed(sample)
				audio.update_rolling(float(metrics["total_speed"]), replay_ctrl.get_speed())
				camera_rig.update_shot_camera(delta, metrics["focus"] as Vector3)
			else:
				camera_rig.update_shot_camera(delta, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
	else:
		audio.stop_rolling()
		if phase == PlayPhase.SETTLING:
			_settle_timer -= delta
			camera_rig.update_shot_camera(delta, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
			if _settle_timer <= 0.0:
				_finish_settling()
		else:
			camera_rig.update_camera(_get_cue_pos(), aim_yaw, delta, false, effective_elevation_deg)

	table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)

	var cue_pos := _get_cue_pos()
	var active_power := charge_power if phase == PlayPhase.CHARGING else preset_power
	var power_ratio := clampf((active_power - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0)
	cue_visual.update_transform(aiming_now, cue_pos, aim_yaw, effective_elevation_deg, tip_x, tip_y, power_ratio, delta)

	if aiming_now and _preview_dirty:
		_preview_dirty = false
		var preview_shot := build_shot_input(active_power)
		aim_assist.update_overlay(cue_pos, aim_yaw, sim_bridge, current_state, preview_shot)
		if aim_assist.uses_physics_preview():
			var pv := aim_assist.get_last_preview()
			if bool(pv.get("will_scratch", false)):
				hud.show_banner("⚠ 警告：当前线路母球可能摔袋!", Color(1.0, 0.36, 0.36), 0.35)

	_refresh_hud()


func _compute_active_focus_and_speed(sample: Dictionary) -> Dictionary:
	var weighted_sum := Vector3.ZERO
	var total_w := 0.0
	var total_speed := 0.0
	for b_var in sample.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var vel_arr: Array = b.get("vel", [0.0, 0.0, 0.0])
		var spd := Vector2(float(vel_arr[0]), float(vel_arr[2])).length()
		total_speed += spd
		if spd > 0.06:
			var bid := int(b.get("id", -1))
			var pos_arr: Array = b.get("pos", [0.0, 0.0, 0.0])
			var bp := Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
			var w := (1.0 if bid == 0 else 2.0) * clampf(spd, 0.2, 3.0)
			weighted_sum += bp * w
			total_w += w

	var focus := Vector3.ZERO
	if total_w > 0.001:
		focus = weighted_sum / total_w
	elif _has_last_contact_pos:
		focus = _last_contact_pos
	return {"focus": focus, "total_speed": total_speed}


# ---------------------------------------------------------------------------
# Input Handlers
# ---------------------------------------------------------------------------

func _process_continuous_keys(delta: float) -> void:
	if settings_menu != null and settings_menu.is_open():
		return
	if phase != PlayPhase.AIMING and phase != PlayPhase.CHARGING and phase != PlayPhase.SETTLING:
		return
	var fine := Input.is_key_pressed(KEY_SHIFT)
	var aim_speed := (0.20 if fine else 1.25) * delta

	if phase == PlayPhase.SETTLING:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_Q) or Input.is_key_pressed(KEY_Z) or Input.is_key_pressed(KEY_I) or Input.is_key_pressed(KEY_J) or Input.is_key_pressed(KEY_K) or Input.is_key_pressed(KEY_L):
			_finish_settling()

	if phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING:
		if Input.is_key_pressed(KEY_A):
			aim_yaw -= aim_speed
			_preview_dirty = true
		if Input.is_key_pressed(KEY_D):
			aim_yaw += aim_speed
			_preview_dirty = true

		var spin_rate := 0.85 * delta
		var changed_spin := false
		if Input.is_key_pressed(KEY_I):
			tip_y += spin_rate
			changed_spin = true
		if Input.is_key_pressed(KEY_K):
			tip_y -= spin_rate
			changed_spin = true
		if Input.is_key_pressed(KEY_J):
			tip_x -= spin_rate
			changed_spin = true
		if Input.is_key_pressed(KEY_L):
			tip_x += spin_rate
			changed_spin = true
		if changed_spin:
			_clamp_tip()
			_preview_dirty = true

		if Input.is_key_pressed(KEY_Q):
			var base_elev := maxf(user_elevation_deg, effective_elevation_deg)
			user_elevation_deg = clampf(base_elev + 28.0 * delta, 3.0, 65.0)
			_preview_dirty = true
		if Input.is_key_pressed(KEY_Z):
			user_elevation_deg = clampf(user_elevation_deg - 28.0 * delta, 3.0, 65.0)
			_preview_dirty = true

		if phase == PlayPhase.AIMING:
			if Input.is_key_pressed(KEY_W):
				preset_power = clampf(preset_power + 3.8 * delta, MIN_POWER, MAX_POWER)
				_preview_dirty = true
			if Input.is_key_pressed(KEY_S):
				preset_power = clampf(preset_power - 3.8 * delta, MIN_POWER, MAX_POWER)
				_preview_dirty = true


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		_handle_key_event(event as InputEventKey)
	elif event is InputEventMouseButton:
		_handle_mouse_button(event as InputEventMouseButton)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(event as InputEventMouseMotion)


func _handle_key_event(ev: InputEventKey) -> void:
	if ev.echo:
		return

	if ev.pressed and ev.keycode == KEY_F10:
		toggle_settings_menu()
		get_viewport().set_input_as_handled()
		return

	if settings_menu != null and settings_menu.is_open():
		if ev.pressed and ev.keycode == KEY_ESCAPE:
			settings_menu.close(true)
			get_viewport().set_input_as_handled()
		return

	if app_mode == AppMode.MENU or phase == PlayPhase.SAND_TABLE_BRIEF:
		return

	if phase == PlayPhase.RESULT:
		if ev.pressed and ev.keycode == KEY_R and app_mode == AppMode.CHALLENGE:
			retry_challenge_stage()
		return

	if ev.keycode == KEY_SPACE:
		if phase == PlayPhase.COACH_DEMO_PREP or phase == PlayPhase.COACH_DEMO_WAIT:
			return
		if ev.pressed:
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			if phase == PlayPhase.AIMING:
				phase = PlayPhase.CHARGING
				_reset_aim_idle_timer()
				_charge_mouse_moved = false
				_charge_hold_time = 0.0
				charge_power = 0.8
				_preview_dirty = true
		else:
			if phase == PlayPhase.CHARGING:
				var pwr := charge_power
				phase = PlayPhase.AIMING
				trigger_shot(pwr)
		return

	if not ev.pressed:
		return

	var caps := active_mode.get_hud_capabilities()

	match ev.keycode:
		KEY_ENTER, KEY_KP_ENTER:
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			if phase == PlayPhase.AIMING:
				trigger_shot(preset_power)
		KEY_ESCAPE:
			if _demo_active:
				_finish_coach_demo_to_player()
			elif phase == PlayPhase.CHARGING:
				phase = PlayPhase.AIMING
				_charge_mouse_moved = false
				_charge_hold_time = 0.0
				_preview_dirty = true
				hud.show_banner("已取消出杆蓄力", Color(0.85, 0.90, 0.95), 1.2)
			elif phase == PlayPhase.BALL_IN_HAND:
				toggle_ball_in_hand()
			elif phase == PlayPhase.SETTLING:
				_finish_settling()
		KEY_TAB:
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.toggle_aim_topdown()
			table_builder.set_canopy_visible(camera_rig.mode != CameraRig.Mode.TOP_DOWN and camera_rig.global_position.y < 1.20)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
			get_viewport().set_input_as_handled()
		KEY_V:
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.cycle_post_shot_policy()
			hud.show_banner("击球后镜头：" + camera_rig.get_post_shot_policy_name(), Color(0.55, 0.88, 1.0), 1.3)
		KEY_1:
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.set_mode(CameraRig.Mode.AIM)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
		KEY_2:
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)
			table_builder.set_canopy_visible(false)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
		KEY_3:
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.set_mode(CameraRig.Mode.ORBIT)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
		KEY_C:
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			_reset_tip()
		KEY_R:
			undo_last_shot()
		KEY_T:
			start_replay()
		KEY_BRACKETLEFT:
			var sp_d := replay_ctrl.cycle_speed_down()
			hud.show_banner("回放倍速：%.2fx" % sp_d, Color(0.55, 0.88, 1.0), 1.2)
		KEY_BRACKETRIGHT:
			var sp_u := replay_ctrl.cycle_speed_up()
			hud.show_banner("回放倍速：%.2fx" % sp_u, Color(0.55, 0.88, 1.0), 1.2)
		KEY_G:
			if bool(caps.get("allow_aim_assist_cycle", true)):
				if phase == PlayPhase.SETTLING:
					_finish_settling()
				aim_assist.cycle_level()
				_preview_dirty = true
				hud.show_banner("辅助线：" + aim_assist.get_level_name(), Color(0.55, 0.95, 0.72), 1.4)
		KEY_B:
			if bool(caps.get("allow_ball_in_hand", false)):
				toggle_ball_in_hand()
		KEY_M:
			toggle_cloth_theme()
		KEY_F1:
			if bool(caps.get("allow_rack_presets", false)):
				load_rack_preset("chinese_8ball")
		KEY_F2:
			if bool(caps.get("allow_rack_presets", false)):
				load_rack_preset("practice_cuts")
		KEY_F3:
			if bool(caps.get("allow_rack_presets", false)):
				load_rack_preset("sandbox_two_ball")
		KEY_F5:
			if bool(caps.get("allow_coach_demo", false)):
				start_coach_guided()
		KEY_H:
			hud.toggle_help()


func _handle_mouse_button(mb: InputEventMouseButton) -> void:
	if settings_menu != null and settings_menu.is_open():
		return
	if app_mode == AppMode.MENU or phase == PlayPhase.SAND_TABLE_BRIEF or phase == PlayPhase.RESULT:
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
		camera_rig.handle_zoom(1.0)
		return
	if mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
		camera_rig.handle_zoom(-1.0)
		return

	if mb.button_index == MOUSE_BUTTON_RIGHT:
		if mb.pressed and phase == PlayPhase.CHARGING:
			phase = PlayPhase.AIMING
			_charge_mouse_moved = false
			_charge_hold_time = 0.0
			_preview_dirty = true
			hud.show_banner("已取消出杆蓄力", Color(0.85, 0.90, 0.95), 1.2)
			return
		_rmb_dragging = mb.pressed
		return

	if mb.button_index == MOUSE_BUTTON_LEFT:
		if mb.pressed and phase == PlayPhase.SETTLING:
			_finish_settling()
		if phase == PlayPhase.BALL_IN_HAND and mb.pressed:
			_update_ball_in_hand_cursor(mb.position)
			if _bih_valid:
				_commit_ball_in_hand(_bih_pos)
			else:
				hud.show_banner("此处不可摆球（重叠或靠近库边/袋口）", Color(1.0, 0.42, 0.36), 1.3)
			return
		_lmb_dragging = mb.pressed
		if mb.pressed and phase == PlayPhase.AIMING and (camera_rig.mode == CameraRig.Mode.TOP_DOWN or camera_rig.mode == CameraRig.Mode.ORBIT):
			_point_aim_at_screen_pos(mb.position)


func _handle_mouse_motion(mm: InputEventMouseMotion) -> void:
	if settings_menu != null and settings_menu.is_open():
		return
	if app_mode == AppMode.MENU or phase == PlayPhase.SAND_TABLE_BRIEF or phase == PlayPhase.RESULT:
		return
	if phase == PlayPhase.BALL_IN_HAND:
		_update_ball_in_hand_cursor(mm.position)

	if _rmb_dragging:
		camera_rig.handle_orbit_drag(mm.relative)
		return

	if Input.is_key_pressed(KEY_E) and (phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING):
		tip_x += mm.relative.x * 0.005
		tip_y -= mm.relative.y * 0.005
		_clamp_tip()
		_preview_dirty = true
		return

	if phase == PlayPhase.CHARGING:
		if absf(mm.relative.y) > 0.5:
			_charge_mouse_moved = true
		charge_power = clampf(charge_power + mm.relative.y * 0.028, MIN_POWER, MAX_POWER)
		_preview_dirty = true
		return

	if _lmb_dragging and phase == PlayPhase.AIMING:
		if camera_rig.mode == CameraRig.Mode.TOP_DOWN or camera_rig.mode == CameraRig.Mode.ORBIT:
			_point_aim_at_screen_pos(mm.position)
		else:
			var fine := 0.15 if Input.is_key_pressed(KEY_SHIFT) else 1.0
			aim_yaw += mm.relative.x * 0.0042 * fine
			_preview_dirty = true


func _point_aim_at_screen_pos(screen_pos: Vector2) -> void:
	var r := sim_bridge.get_ball_radius()
	var plane := Plane(Vector3.UP, r)
	var origin := camera_rig.project_ray_origin(screen_pos)
	var dir := camera_rig.project_ray_normal(screen_pos)
	var hit: Variant = plane.intersects_ray(origin, dir)
	if hit is Vector3:
		var hp := hit as Vector3
		var cue_pos := _get_cue_pos()
		var d := Vector2(hp.x - cue_pos.x, hp.z - cue_pos.z)
		if d.length_squared() > 0.0004:
			aim_yaw = atan2(d.y, d.x)
			_preview_dirty = true


func _build_ball_in_hand_preview(ball_r: float) -> void:
	var sphere := SphereMesh.new()
	sphere.radius = ball_r * 1.02
	sphere.height = ball_r * 2.04
	_bih_preview_mat = StandardMaterial3D.new()
	_bih_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bih_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bih_preview_mat.albedo_color = Color(0.25, 0.95, 0.45, 0.55)
	_bih_preview_mesh = MeshInstance3D.new()
	_bih_preview_mesh.name = "BallInHandPreview"
	_bih_preview_mesh.mesh = sphere
	_bih_preview_mesh.material_override = _bih_preview_mat
	_bih_preview_mesh.visible = false
	add_child(_bih_preview_mesh)


func _update_ball_in_hand_cursor(screen_pos: Vector2) -> void:
	var r := sim_bridge.get_ball_radius()
	var plane := Plane(Vector3.UP, r)
	var origin := camera_rig.project_ray_origin(screen_pos)
	var dir := camera_rig.project_ray_normal(screen_pos)
	var hit: Variant = plane.intersects_ray(origin, dir)
	if hit is Vector3:
		var hp := hit as Vector3
		_bih_pos = Vector3(hp.x, r, hp.z)
		_bih_valid = sim_bridge.is_valid_ball_placement(current_state, 0, hp.x, hp.z)
		_bih_preview_mesh.position = _bih_pos
		_bih_preview_mesh.visible = true
		_bih_preview_mat.albedo_color = Color(0.25, 0.95, 0.45, 0.55) if _bih_valid else Color(1.0, 0.25, 0.25, 0.58)
	else:
		_bih_preview_mesh.visible = false
		_bih_valid = false


func _commit_ball_in_hand(pos: Vector3) -> void:
	var balls: Array = current_state.get("balls", [])
	for i in range(balls.size()):
		if balls[i] is Dictionary and int((balls[i] as Dictionary).get("id", -1)) == 0:
			var b: Dictionary = balls[i]
			b["pos"] = [pos.x, pos.y, pos.z]
			b["vel"] = [0.0, 0.0, 0.0]
			b["omega"] = [0.0, 0.0, 0.0]
			b["state"] = "stationary"
			balls[i] = b
			break
	current_state["balls"] = balls
	active_mode.current_state = current_state.duplicate(true)
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	phase = PlayPhase.AIMING
	_bih_preview_mesh.visible = false
	_update_cue_clearance()
	_preview_dirty = true
	hud.show_banner("已摆放母球", Color(0.45, 0.95, 0.58), 1.2)


# ---------------------------------------------------------------------------
# Replay & Shot Completion Evaluation
# ---------------------------------------------------------------------------

func _on_replay_event(ev: Dictionary) -> void:
	var ev_type := str(ev.get("type", ""))
	var imp := float(ev.get("impulse", 0.0))
	var pos := Vector3(0.0, sim_bridge.get_ball_radius(), 0.0)
	var pos_var: Variant = ev.get("pos", null)
	if pos_var is Array and (pos_var as Array).size() >= 3:
		var pa := pos_var as Array
		pos = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		if ev_type in ["ball_ball", "ball_cushion", "ball_jaw", "ball_pocketed"]:
			_last_contact_pos = pos
			_has_last_contact_pos = true

	match ev_type:
		"ball_ball":
			audio.play_ball_hit(imp, pos)
			if vfx != null and imp >= 0.48:
				vfx.emit_impact_burst(pos, imp)
		"ball_cushion":
			audio.play_cushion(imp, pos)
		"ball_jaw":
			audio.play_jaw(imp, pos)
		"ball_pocketed":
			audio.play_pocket(pos)


func _on_playback_finished(was_replay: bool) -> void:
	audio.stop_rolling()
	if was_replay:
		if not _saved_state_for_replay.is_empty():
			current_state = _saved_state_for_replay.duplicate(true)
		ball_manager.apply_state(current_state, false)
		_sync_ball_contact_ao()
		camera_rig.end_shot()
		phase = PlayPhase.AIMING
		_preview_dirty = true
		hud.show_banner("回放结束", Color(0.75, 0.88, 0.96), 1.1)
		return

	# Coach Demo playback path (does NOT record player progress or shot count).
	if _is_coach_demo_playback:
		_is_coach_demo_playback = false
		var demo_final: Dictionary = _pending_shot_summary.get("final_state", {})
		if demo_final.is_empty():
			demo_final = _last_simulated_final_state()
		if not demo_final.is_empty():
			current_state = demo_final.duplicate(true)
			ball_manager.apply_state(current_state, false)
			_sync_ball_contact_ao()
		var stage: Dictionary = _stages[_current_stage_idx]
		var cshots: Array = stage.get("coach_shots", [])
		if _demo_active and (_demo_step + 1) < cshots.size():
			phase = PlayPhase.COACH_DEMO_WAIT
			_demo_wait_timer = COACH_DEMO_GAP_DURATION
			hud.show_banner("教练示范衔接下一杆…", Color(1.0, 0.84, 0.28), COACH_DEMO_GAP_DURATION)
		else:
			_finish_coach_demo_to_player()
		return

	var summary := _pending_shot_summary if not _pending_shot_summary.is_empty() else active_mode.last_summary
	var final_state: Dictionary = summary.get("final_state", {})
	if final_state.is_empty():
		final_state = _last_simulated_final_state()
	if final_state.is_empty():
		final_state = current_state

	current_state = active_mode.on_shot_completed(summary, final_state)
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_build_shot_summary_text(summary)

	if app_mode == AppMode.CHALLENGE:
		var eval_res := challenge_mode.evaluate_player_shot(summary, final_state)
		var outcome := str(eval_res.get("outcome", "failed"))
		if outcome == "next_step":
			voice.play_pot()
			current_state = (eval_res.get("next_state", final_state) as Dictionary).duplicate(true)
			ball_manager.apply_state(current_state, false)
			_sync_ball_contact_ao()
			hud.update_task_card(challenge_mode.get_task_card_info())
			_apply_guided_markers()
			hud.show_banner(str(eval_res.get("banner", "漂亮！继续下一杆")), Color(0.36, 0.96, 0.68), 3.0)
			phase = PlayPhase.SETTLING
			_settle_timer = SETTLE_DURATION
			_refresh_hud()
			return
		elif outcome == "passed":
			var stage_now: Dictionary = challenge_mode.active_stage
			var stars_now := int(eval_res.get("stars", 0))
			var is_great_stage := (
				stars_now == 3
				or bool(stage_now.get("require_bank", false))
				or bool(stage_now.get("require_combo", false))
				or str(stage_now.get("tier", "")) == "legendary"
			)
			if is_great_stage:
				voice.play_great()
			else:
				voice.play_pot()
		else:
			var analysis: Dictionary = eval_res.get("analysis", ShotEvaluator.analyze(summary, final_state))
			if bool(analysis.get("scratched", false)):
				voice.play_scratch()
			else:
				var jaw_hit := not (analysis.get("jaw_hit_ball_ids", []) as Array).is_empty()
				var whiff := int(analysis.get("first_hit_ball_id", -1)) < 0
				voice.play_miss(jaw_hit, whiff)
		_pending_result_eval = eval_res
		phase = PlayPhase.SETTLING
		_settle_timer = SETTLE_DURATION
		_refresh_hud()
		return

	_trigger_free_play_post_shot_voice(summary, final_state)
	phase = PlayPhase.SETTLING
	_settle_timer = SETTLE_DURATION
	if active_mode.last_scratched:
		hud.show_banner("母球摔袋！已自动复位至开球线", Color(1.0, 0.45, 0.35), 2.5)
	_refresh_hud()


func _finish_settling() -> void:
	if phase != PlayPhase.SETTLING:
		return
	_settle_timer = 0.0

	if app_mode == AppMode.CHALLENGE and not _pending_result_eval.is_empty():
		var eval_res := _pending_result_eval
		_pending_result_eval = {}
		phase = PlayPhase.RESULT
		hud.update_task_card(challenge_mode.get_task_card_info())
		var stage: Dictionary = _stages[_current_stage_idx]
		var has_next := (_current_stage_idx + 1) < _stages.size()
		menu_ctrl.show_stage_result(stage, eval_res, has_next)
		return

	phase = PlayPhase.AIMING
	_reset_aim_idle_timer()
	camera_rig.end_shot()

	var cue_now := _get_cue_pos()
	var target_pocketed := (_last_target_ball_id > 0 and active_mode.potted_ids.has(_last_target_ball_id))
	var cue_moved := cue_now.distance_to(_cue_pos_at_shot) >= 0.12
	if target_pocketed or cue_moved or active_mode.last_scratched:
		var next_yaw: Variant = _compute_nearest_object_ball_yaw(current_state)
		if next_yaw != null:
			aim_yaw = float(next_yaw)

	_preview_dirty = true
	_refresh_hud()


func _last_simulated_final_state() -> Dictionary:
	var dur := sim_bridge.get_last_shot_duration()
	var sample := sim_bridge.sample_last_shot(dur)
	if sample.has("balls"):
		return {"balls": sample["balls"]}
	return {}


func _build_shot_summary_text(summary: Dictionary) -> void:
	if summary.is_empty():
		return
	var an := ShotEvaluator.analyze(summary, current_state)
	var dur := float(an["duration"])
	var first_hit := int(an["first_hit_ball_id"])
	var cues := int(an["cue_cushion_hits"])
	var jaws := (an["jaw_hit_ball_ids"] as Array).size()
	var pocketed: Array = an["pocketed_ids"]

	var hit_str := ("先击中 %d 号" % first_hit) if first_hit > 0 else "未击中目标球"
	var pot_str := ("进袋: %s" % str(pocketed)) if not pocketed.is_empty() else "无进袋"
	var scratch_str := " [母球摔袋]" if bool(an["scratched"]) else ""
	_last_shot_summary_text = "上一杆：%.2fs | %s | 母球碰库%d/袋角%d | %s%s" % [dur, hit_str, cues, jaws, pot_str, scratch_str]


# ---------------------------------------------------------------------------
# HUD Actions
# ---------------------------------------------------------------------------

func _on_hud_tip_changed(tx: float, ty: float) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	tip_x = tx
	tip_y = ty
	_clamp_tip()
	_preview_dirty = true


func _reset_tip() -> void:
	tip_x = 0.0
	tip_y = 0.0
	_preview_dirty = true
	hud.show_banner("击球点已回中", Color(0.75, 0.90, 1.0), 0.9)


func _on_hud_elevation_changed(deg: float) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	user_elevation_deg = clampf(deg, 3.0, 65.0)
	_preview_dirty = true


func _on_hud_power_changed(speed_mps: float) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	preset_power = clampf(speed_mps, MIN_POWER, MAX_POWER)
	_preview_dirty = true


func _on_hud_action(action: String) -> void:
	match action:
		"shoot":
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			if phase == PlayPhase.AIMING:
				trigger_shot(preset_power)
		"toggle_camera":
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.toggle_aim_topdown()
			table_builder.set_canopy_visible(camera_rig.mode != CameraRig.Mode.TOP_DOWN and camera_rig.global_position.y < 1.20)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
		"cycle_shot_cam":
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.cycle_post_shot_policy()
			hud.show_banner("击球后镜头：" + camera_rig.get_post_shot_policy_name(), Color(0.55, 0.88, 1.0), 1.3)
		"undo": undo_last_shot()
		"replay": start_replay()
		"speed_down":
			var sp := replay_ctrl.cycle_speed_down()
			hud.show_banner("回放倍速：%.2fx" % sp, Color(0.55, 0.88, 1.0), 1.1)
		"speed_up":
			var sp := replay_ctrl.cycle_speed_up()
			hud.show_banner("回放倍速：%.2fx" % sp, Color(0.55, 0.88, 1.0), 1.1)
		"assist":
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			aim_assist.cycle_level()
			_preview_dirty = true
			hud.show_banner("辅助线：" + aim_assist.get_level_name(), Color(0.55, 0.95, 0.72), 1.2)
		"ball_in_hand": toggle_ball_in_hand()
		"toggle_cloth": toggle_cloth_theme()
		"ui_scale": cycle_ui_scale()
		"open_settings": open_settings_menu()
		"preset_8ball": load_rack_preset("chinese_8ball")
		"preset_cuts": load_rack_preset("practice_cuts")
		"preset_two": load_rack_preset("sandbox_two_ball")
		"coach_demo": start_coach_guided()
		"stage_select": open_stage_select()
		"main_menu": enter_main_menu()


# ---------------------------------------------------------------------------
# Voiceover & Idle Nudge Helpers
# ---------------------------------------------------------------------------

func _reset_aim_idle_timer() -> void:
	_aim_idle_timer = 0.0
	_idle_nudge_count = 0
	_idle_next_threshold = 20.0


func _replay_current_stage_briefing() -> void:
	if _stages.is_empty() or _current_stage_idx < 0 or _current_stage_idx >= _stages.size():
		return
	var stage: Dictionary = _stages[_current_stage_idx]
	var sid := str(stage.get("id", ""))
	if not sid.is_empty():
		voice.play_stage_briefing(sid)


func _trigger_free_play_post_shot_voice(summary: Dictionary, final_state: Dictionary) -> void:
	var analysis := ShotEvaluator.analyze(summary, final_state)
	if bool(analysis.get("scratched", false)):
		voice.play_scratch()
		return

	var pocketed_ids: Array = analysis.get("pocketed_ids", [])
	var obj_pocketed: Array[int] = []
	for pid_var in pocketed_ids:
		var pid := int(pid_var)
		if pid > 0:
			obj_pocketed.append(pid)

	var pre_banked: Array = analysis.get("pre_pocket_banked_ids", [])
	var combo_pocketed: Array = analysis.get("combo_pocketed_ids", [])
	var special_pot := false
	for pid in obj_pocketed:
		if pre_banked.has(pid) or combo_pocketed.has(pid):
			special_pot = true
			break

	if obj_pocketed.size() >= 2 or special_pot:
		voice.play_great()
		return
	if obj_pocketed.size() == 1:
		voice.play_pot()
		return

	# Skip teasing on the opening break in standard 8-ball.
	if active_mode.shot_count == 1 and free_play_mode.active_preset == "chinese_8ball":
		return

	var whiff := int(analysis.get("first_hit_ball_id", -1)) < 0
	var jaw_hit := not (analysis.get("jaw_hit_ball_ids", []) as Array).is_empty()
	var now_sec := float(Time.get_ticks_msec()) * 0.001

	if whiff:
		if voice.play_miss(false, true):
			_last_miss_voice_time_sec = now_sec
	elif jaw_hit:
		if now_sec - _last_miss_voice_time_sec >= 7.0:
			if voice.play_miss(true, false):
				_last_miss_voice_time_sec = now_sec
	else:
		if now_sec - _last_miss_voice_time_sec >= 12.0 and randf() < 0.45:
			if voice.play_miss(false, false):
				_last_miss_voice_time_sec = now_sec


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _clamp_tip() -> void:
	var v := Vector2(tip_x, tip_y)
	if v.length() > MAX_TIP_RADIUS:
		v = v.normalized() * MAX_TIP_RADIUS
		tip_x = v.x
		tip_y = v.y


func _get_cue_pos() -> Vector3:
	return ball_manager.get_ball_position(0)


func _compute_default_aim_yaw(state: Dictionary) -> float:
	var cue_pos := Vector2(-0.635, 0.0)
	var first_obj := Vector2(0.635, 0.0)
	var found_obj := false
	for b_var in state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		var p: Array = b.get("pos", [0.0, 0.0, 0.0])
		if bid == 0:
			cue_pos = Vector2(float(p[0]), float(p[2]))
		elif not found_obj and bid > 0:
			first_obj = Vector2(float(p[0]), float(p[2]))
			found_obj = true
	var d := first_obj - cue_pos
	if d.length_squared() < 1e-6:
		return 0.0
	return atan2(d.y, d.x)


func _compute_nearest_object_ball_yaw(state: Dictionary) -> Variant:
	var cue_pos := Vector2.ZERO
	var found_cue := false
	var objs: Array[Vector2] = []
	for b_var in state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		var p: Array = b.get("pos", [0.0, 0.0, 0.0])
		var pt := Vector2(float(p[0]), float(p[2]))
		if bid == 0:
			cue_pos = pt
			found_cue = true
		elif bid > 0:
			objs.append(pt)
	if not found_cue or objs.is_empty():
		return null

	var best_pt := objs[0]
	var best_dist_sq := INF
	for pt in objs:
		var d2 := cue_pos.distance_squared_to(pt)
		if d2 > 1e-6 and d2 < best_dist_sq:
			best_dist_sq = d2
			best_pt = pt
	if best_dist_sq == INF:
		return null
	var d := best_pt - cue_pos
	return atan2(d.y, d.x)


func _refresh_hud() -> void:
	var activity := ""
	if phase == PlayPhase.BALL_IN_HAND:
		activity = "状态：自由摆球中（左键放置）"
	elif phase == PlayPhase.COACH_DEMO_PREP:
		activity = "状态：教练准备示范中…"
	elif phase == PlayPhase.COACH_DEMO_WAIT:
		activity = "状态：教练示范衔接下一杆…"
	elif phase == PlayPhase.SIMULATING:
		if _is_coach_demo_playback:
			activity = "状态：教练示范回放 %.2f / %.2fs" % [replay_ctrl.current_time, replay_ctrl.duration]
		else:
			activity = "状态：回放中 %.2f / %.2fs" % [replay_ctrl.current_time, replay_ctrl.duration] if replay_ctrl.is_replay else "状态：物理模拟中 %.2f / %.2fs" % [replay_ctrl.current_time, replay_ctrl.duration]
	elif phase == PlayPhase.SETTLING:
		activity = "状态：停球观察中（任意操作跳过）"

	hud.update_telemetry({
		"mode": active_mode.get_status_label(),
		"camera": camera_rig.get_mode_name(),
		"shot_camera": camera_rig.get_post_shot_policy_name(),
		"assist": aim_assist.get_level_name(),
		"playback_speed": replay_ctrl.get_speed(),
		"cue_state": ball_manager.get_ball_motion_state(0),
		"shot_count": active_mode.shot_count,
		"potted_ids": active_mode.potted_ids,
		"activity": activity,
		"last_shot_text": _last_shot_summary_text,
	})
	var disp_power := charge_power if phase == PlayPhase.CHARGING else preset_power
	var pwr_label := "预设力度 "
	if phase == PlayPhase.COACH_DEMO_PREP:
		pwr_label = "教练示范力度 "
	elif phase == PlayPhase.CHARGING:
		pwr_label = "手动拉杆中 " if _charge_mouse_moved else "蓄力中 "
	hud.update_controls_state(tip_x, tip_y, effective_elevation_deg, disp_power, phase == PlayPhase.CHARGING, pwr_label, min_elevation_deg, _blocker_type, _blocker_ball_id)
