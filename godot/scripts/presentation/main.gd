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
const FREE_PRESET_CYCLE: Array[String] = ["chinese_8ball", "practice_cuts", "sandbox_two_ball"]
const VR_SPIN_PRESETS: Array[Dictionary] = [
	{"label": "中杆", "tx": 0.0, "ty": 0.0},
	{"label": "高杆", "tx": 0.0, "ty": 0.58},
	{"label": "低杆", "tx": 0.0, "ty": -0.58},
	{"label": "左塞", "tx": -0.56, "ty": 0.0},
	{"label": "右塞", "tx": 0.56, "ty": 0.0},
]

enum AppMode {
	MENU,
	FREE_PLAY,
	CHALLENGE,
	PVE_MATCH,
	LAN_PVP,
	GHOST_CHALLENGE,
	NEON_RUSH,
}

enum PlayPhase {
	SAND_TABLE_BRIEF,
	AIMING,
	CHARGING,
	COACH_DEMO_PREP,
	COACH_DEMO_WAIT,
	AI_THINKING,
	AI_AIMING,
	AI_STRIKING,
	REMOTE_WAIT,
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
var match_mode: MatchMode = MatchMode.new()
var ghost_mode: GhostChallengeMode = GhostChallengeMode.new()
var neon_rush_mode: NeonRushMode = NeonRushMode.new()
var ai_player: AiPlayer = AiPlayer.new()
var active_mode: GameMode = null
var game_mode: GameMode = null # Alias pointing to active_mode for compatibility.
var shot_history: ShotHistory = ShotHistory.new()
var replay_ctrl: ReplayController = ReplayController.new()
var shot_sandbox: ShotPracticeSandbox = ShotPracticeSandbox.new()
var best_shot_tracker: BestShotTracker = BestShotTracker.new()
var stroke_calibrator: StrokeCalibrator = StrokeCalibrator.new()
var dramatic_cam: DramaticCameraDirector = DramaticCameraDirector.new()

@onready var world_env: WorldEnvironment = $WorldEnvironment
@onready var table_builder: TableBuilder = $TableBuilder
@onready var ball_manager: BallManager = $BallManager
@onready var cue_visual: CueVisual = $CueVisual
@onready var aim_assist: AimAssist = $AimAssist
@onready var sand_table: SandTableOverlay = $SandTableOverlay
@onready var vfx: VfxManager = $VfxManager
@onready var coach_avatar: CoachAvatarController = $CoachAvatar
@onready var camera_rig: CameraRig = $CameraRig
@onready var hud: HudController = $HudController
@onready var mobile_ctrl: MobileControls = $MobileControls
@onready var opponent_portrait: OpponentPortraitWidget = $OpponentPortraitWidget
@onready var shot_callout_hud: ShotCalloutHud = $ShotCalloutHud
@onready var input_router: InputRouter = $InputRouter
@onready var menu_ctrl: MenuController = $MenuController
@onready var settings_menu: SettingsMenu = $SettingsMenu
@onready var lan_lobby: LanLobbyModal = $LanLobbyModal
@onready var glossary_modal: GlossaryModal = $GlossaryModal
@onready var crash_modal: CrashReportModal = $CrashReportModal
@onready var audio: ProceduralAudio = $ProceduralAudio
@onready var voice: VoiceManager = $VoiceManager
@onready var music: MusicManager = $MusicManager
@onready var haptics: HapticsManager = $HapticsManager
@onready var graphics_mgr: GraphicsManager = $GraphicsManager
@onready var lan_discovery: LanDiscovery = $LanDiscovery
@onready var lan_session: LanSession = $LanSession

var _stages: Array[Dictionary] = []
var _current_stage_idx: int = 0
var app_mode: int = AppMode.MENU
var phase: int = PlayPhase.AIMING
var is_mobile_mode: bool = false
var is_vr_mode: bool = false
var vr_session: VrSessionManager = null
var vr_cue_ctrl: VrCueController = null
var vr_world_ui: VrWorldUi = null
var _vr_spin_preset_idx: int = 0
var current_state: Dictionary = {}

# Shot parameters.
var aim_yaw: float = 0.0
var tip_x: float = 0.0
var tip_y: float = 0.0
var user_elevation_deg: float = 3.0
var min_elevation_deg: float = 0.0
var effective_elevation_deg: float = 3.0
var _ai_elevation_deg: float = 3.0
var _pending_sandbox_mastered: bool = false
var _last_aim_stub_hint: String = ""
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
var _hud_dirty: bool = true
var _sim_hud_accum_t: float = 0.0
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
var _bih_ring_mesh: MeshInstance3D = null
var _bih_ring_mat: StandardMaterial3D = null
var _bih_pulse_time: float = 0.0
var _bih_last_haptic_ms: int = 0
var _bih_pos: Vector3 = Vector3(-0.635, 0.028575, 0.0)
var _bih_valid: bool = false
var _bih_mandatory: bool = false
var _ai_think_elapsed: float = 0.0
var _ai_aim_elapsed: float = 0.0
var _ai_strike_elapsed: float = 0.0
var _ai_plan: Dictionary = {}
var _ai_focus_pos: Vector3 = Vector3.ZERO
var _ai_turn_result: Dictionary = {}
var _ai_end_shot_timer: float = -1.0
var _ai_end_shot_pending: bool = false
var _pending_match_over: bool = false
var _ai_cue_power_ratio: float = 0.0
var _ai_shot_in_flight: bool = false
var _ai_early_miss_time: float = -1.0
var _ai_miss_voiced_this_shot: bool = false
var _saved_state_for_replay: Dictionary = {}
var _pending_shot_summary: Dictionary = {}
var _last_shot_input: Dictionary = {}
var _shot_pots_in_stroke: int = 0
var _shot_had_object_pot: bool = false
var _shot_scratched: bool = false
var _shot_is_opening_break: bool = false
var _shot_callouts: Array[Dictionary] = []
var _shot_hot_tier_upgraded: bool = false
var _announced_hot_tier: int = 0
var _visual_hot_tier: int = 0
var _aim_idle_timer: float = 0.0
var _idle_nudge_count: int = 0
var _idle_next_threshold: float = 20.0
var _last_miss_voice_time_sec: float = -100.0

# LAN PVP multiplayer state.
var _pvp_local_side: int = MatchMode.SIDE_HOST
var _pvp_match_seq: int = 0
var _pvp_shot_seq: int = 0
var _pvp_awaiting_shot_commit: bool = false
var _pvp_pending_commit: Dictionary = {}
var _pvp_shot_by_local: bool = true
var _pvp_rtt_ms: int = -1
var _remote_aim_target_yaw: float = 0.0
var _remote_aim_yaw: float = 0.0
var _remote_aim_target_elev: float = 3.0
var _remote_aim_elev: float = 3.0
var _remote_aim_tip_x: float = 0.0
var _remote_aim_tip_y: float = 0.0
var _remote_aim_target_power_ratio: float = 0.0
var _remote_aim_power_ratio: float = 0.0
var _remote_aim_charging: bool = false
var _remote_bih_active: bool = false
var _remote_bih_pos: Vector3 = Vector3(-0.635, 0.028575, 0.0)
var _remote_bih_valid: bool = true
var _remote_aim_has_data: bool = false
var _remote_hud_status: String = ""

# Unified SessionRulePolicy, progression modals & multi-frame series state (v1.3b).
var tour_select_modal: TourSelectModal = null
var pre_match_modal: PreMatchModal = null
var profile_modal: ProfileModal = null
var ghost_select_modal: GhostSelectModal = null
var neon_rush_hud: NeonRushHud = null
var _neon_rush_best_score: int = 0
var _neon_rush_result_shown: bool = false
var _boot_completed: bool = false
var _suppress_modal_close_sfx: bool = false
var active_rule_policy: Dictionary = SessionRulePolicy.for_free_play()
var _saved_session_prefs: Dictionary = {}
var _is_warmup_free_play: bool = false
var _last_pve_launch_config: Dictionary = {}
var _last_ghost_launch_config: Dictionary = {}
var _last_failed_ghost_layout: Dictionary = {}
var _critical_miss_record: Dictionary = {}
var _pending_frame_over: bool = false
var _pending_frame_result_info: Dictionary = {}
var _pending_ghost_frame_over: bool = false
var _pending_ghost_series_over: bool = false
var _pending_ghost_frame_info: Dictionary = {}
var _pending_ghost_series_info: Dictionary = {}
var _pending_rank_up_text: String = ""
var _last_match_result_snapshot: Dictionary = {}
var _non_formal_shot_seq: int = 0
var _session_run_id: String = ""

# Cross-frame best-shot standalone replay state (zero-contamination).
var _best_shot_replay_active: bool = false
var _best_shot_replay_suspend: Dictionary = {}
var _best_shot_replay_hold_timer: float = -1.0

# Equipment workshop & mode isolation state.
var equipment_modal: EquipmentModal = null
var cue_rack_showroom: CueRackShowroomModal = null
var _cue_rack_caller: String = ""
var _cue_rack_just_confirmed: bool = false
var _active_table_id: String = EquipmentCatalog.DEFAULT_TABLE_ID
var _active_cue_id: String = EquipmentCatalog.DEFAULT_CUE_ID
var _active_tip_id: String = EquipmentCatalog.DEFAULT_TIP_ID
var _active_profile_hash: String = ""
var _pvp_local_cue_id: String = EquipmentCatalog.DEFAULT_CUE_ID
var _pvp_local_tip_id: String = EquipmentCatalog.DEFAULT_TIP_ID
var _last_applied_cloth_theme: String = "green"

# Peek crouch, post-shot causal error review & sandbox lifecycle token guards.
var _peek_crouch_active: bool = false
var _last_pre_shot_state: Dictionary = {}
var _last_intended_shot: Dictionary = {}
var _last_executed_shot: Dictionary = {}
var _pending_pvp_intended_shot: Dictionary = {}
var _last_shot_was_local_player: bool = false
var last_shot_analysis: Dictionary = {}
var _error_review_active: bool = false
var _effective_realistic_stroke: bool = false
var _effective_miscue_enabled: bool = false
var _settle_token: Dictionary = {}
var _playback_token: Dictionary = {}
var _ai_turn_token: Dictionary = {}
var _ai_end_shot_token: Dictionary = {}
var _demo_token: Dictionary = {}


func _ready() -> void:
	if not sim_bridge.initialize():
		hud.show_banner("GDExtension 初始化失败: " + sim_bridge.last_error, Color(1.0, 0.35, 0.35), 10.0)
		return

	_session_run_id = "%x_%x" % [Time.get_ticks_usec(), randi()]

	if DisplayServer.get_name() != "headless":
		CrashDiag.begin_session(sim_bridge)

	_stages = ChallengeCatalog.get_all_stages()
	challenge_mode = ChallengeMode.new(progress_store)
	free_play_mode.setup(sim_bridge)
	challenge_mode.setup(sim_bridge)
	match_mode.setup(sim_bridge)
	ghost_mode.setup(sim_bridge)
	neon_rush_mode.setup(sim_bridge)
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

	graphics_mgr.setup(world_env, table_builder, ball_manager, vfx, audio, hud, voice, music, coach_avatar, haptics)
	if mobile_ctrl != null and haptics != null:
		mobile_ctrl.haptic_vernier_tick.connect(haptics.play_vernier_tick)
		mobile_ctrl.haptic_power_bow_tick.connect(haptics.play_power_bow_tick)
		mobile_ctrl.haptic_power_bow_max.connect(haptics.play_power_bow_max)
		mobile_ctrl.haptic_cancel_zone.connect(haptics.play_cancel_zone_enter)
		mobile_ctrl.haptic_ui_tap.connect(haptics.play_ui_tap)
	music.track_changed.connect(func(info: Dictionary) -> void:
		settings_menu.set_current_music_track(music.get_current_track_display())
		if menu_ctrl != null:
			menu_ctrl.set_lobby_track_info(info, music.is_lobby_vocal_active())
	)
	_sync_ui_scale_index_from_settings()
	_last_applied_cloth_theme = graphics_settings.cloth_theme
	graphics_mgr.apply_all(graphics_settings)
	aim_assist.set_mode_id(graphics_settings.aim_assist_mode)
	stroke_calibrator.import_profile(graphics_settings.thumb_arc_profile)
	stroke_calibrator.set_left_hand_mirror(graphics_settings.thumb_arc_left_hand)
	dramatic_cam.set_mode(graphics_settings.dramatic_cam_mode)
	music.set_lobby_theme_mode(graphics_settings.lobby_theme_mode)
	if app_mode == AppMode.MENU:
		music.set_lobby_mode(true, true)
	music.start_playback()
	settings_menu.set_current_music_track(music.get_current_track_display())
	if menu_ctrl != null:
		menu_ctrl.set_lobby_track_info(music.get_current_track_info(), music.is_lobby_vocal_active())

	equipment_modal = EquipmentModal.new()
	equipment_modal.name = "EquipmentModal"
	add_child(equipment_modal)
	equipment_modal.equipment_applied.connect(_on_equipment_applied)
	equipment_modal.open_cue_rack_requested.connect(_on_equipment_open_cue_rack)
	equipment_modal.closed.connect(_on_equipment_closed)

	cue_rack_showroom = CueRackShowroomModal.new()
	cue_rack_showroom.name = "CueRackShowroomModal"
	add_child(cue_rack_showroom)
	cue_rack_showroom.loadout_confirmed.connect(_on_cue_rack_loadout_confirmed)
	cue_rack_showroom.closed.connect(_on_cue_rack_closed)

	tour_select_modal = TourSelectModal.new()
	tour_select_modal.name = "TourSelectModal"
	add_child(tour_select_modal)
	tour_select_modal.tour_station_selected.connect(open_pre_match_for_tour)
	tour_select_modal.custom_pve_selected.connect(open_pre_match_for_custom_pve)
	tour_select_modal.closed.connect(_on_secondary_modal_closed)

	pre_match_modal = PreMatchModal.new()
	pre_match_modal.name = "PreMatchModal"
	add_child(pre_match_modal)
	pre_match_modal.match_confirmed.connect(_launch_from_pre_match)
	pre_match_modal.practice_table_requested.connect(_start_warmup_free_play)
	pre_match_modal.open_cue_rack_requested.connect(_on_pre_match_open_cue_rack)
	pre_match_modal.closed.connect(_on_secondary_modal_closed)

	profile_modal = ProfileModal.new()
	profile_modal.name = "ProfileModal"
	add_child(profile_modal)
	profile_modal.title_selected.connect(_on_title_selected)
	profile_modal.weakness_drill_requested.connect(start_weakness_drill)
	profile_modal.closed.connect(_on_secondary_modal_closed)

	ghost_select_modal = GhostSelectModal.new()
	ghost_select_modal.name = "GhostSelectModal"
	add_child(ghost_select_modal)
	ghost_select_modal.certified_start_requested.connect(_on_ghost_certified_start_requested)
	ghost_select_modal.daily_first_start_requested.connect(_on_ghost_daily_first_start_requested)
	ghost_select_modal.daily_first_abandon_requested.connect(_on_ghost_daily_first_abandon_requested)
	ghost_select_modal.daily_best_start_requested.connect(_on_ghost_daily_best_start_requested)
	ghost_select_modal.practice_start_requested.connect(_on_ghost_practice_start_requested)
	ghost_select_modal.closed.connect(_on_secondary_modal_closed)

	neon_rush_hud = NeonRushHud.new()
	neon_rush_hud.name = "NeonRushHud"
	add_child(neon_rush_hud)
	neon_rush_hud.retry_requested.connect(func() -> void: enter_neon_rush())
	neon_rush_hud.exit_to_menu_requested.connect(func() -> void: enter_main_menu())

	_apply_equipment_internal(
		graphics_settings.table_model_id,
		graphics_settings.cue_model_id,
		graphics_settings.tip_model_id,
		false
	)

	replay_ctrl.event_triggered.connect(_on_replay_event)
	replay_ctrl.playback_finished.connect(_on_playback_finished)
	if shot_callout_hud != null:
		shot_callout_hud.callout_activated.connect(_on_shot_callout_activated)

	hud.tip_changed.connect(_on_hud_tip_changed)
	hud.tip_reset_requested.connect(_reset_tip)
	hud.elevation_changed.connect(_on_hud_elevation_changed)
	hud.power_changed.connect(_on_hud_power_changed)
	hud.action_requested.connect(_on_hud_action)
	hud.peek_crouch_changed.connect(_on_peek_crouch_changed)
	hud.set_ui_scale_label(UI_SCALES[_ui_scale_index])
	hud.set_cloth_theme_label(table_builder.get_cloth_theme())

	menu_ctrl.enter_free_play_requested.connect(enter_free_play)
	menu_ctrl.enter_pve_match_requested.connect(enter_pve_match)
	menu_ctrl.pve_rematch_requested.connect(_on_pve_rematch_requested)
	menu_ctrl.open_tour_select_requested.connect(open_tour_select_modal)
	menu_ctrl.neon_rush_requested.connect(func() -> void: enter_neon_rush())
	menu_ctrl.open_profile_requested.connect(open_profile_modal)
	menu_ctrl.next_frame_requested.connect(advance_match_frame)
	menu_ctrl.retry_critical_miss_requested.connect(enter_critical_miss_sandbox)
	menu_ctrl.sandbox_mastered_return_requested.connect(_on_sandbox_mastered_return_requested)
	menu_ctrl.sandbox_mastered_continue_requested.connect(_on_sandbox_mastered_continue_requested)
	menu_ctrl.ghost_challenge_requested.connect(func() -> void: open_ghost_select_modal(-1))
	menu_ctrl.ghost_next_frame_requested.connect(advance_ghost_frame)
	menu_ctrl.ghost_continue_practice_requested.connect(continue_ghost_practice_after_miss)
	menu_ctrl.ghost_retry_failed_in_practice_requested.connect(_on_ghost_retry_failed_in_practice_requested)
	menu_ctrl.ghost_rematch_requested.connect(_on_ghost_rematch_requested)
	menu_ctrl.best_shot_replay_requested.connect(play_best_shot_replay)
	menu_ctrl.open_lan_lobby_requested.connect(open_lan_lobby)
	menu_ctrl.pvp_frame_ready_requested.connect(_on_pvp_frame_ready_requested)
	menu_ctrl.pvp_rematch_requested.connect(_on_pvp_rematch_requested)
	menu_ctrl.open_stage_select_requested.connect(open_stage_select)
	menu_ctrl.back_to_main_menu_requested.connect(enter_main_menu)
	menu_ctrl.stage_selected.connect(func(idx: int) -> void: start_challenge_stage(idx, true, menu_ctrl.is_mastery_trial_enabled()))
	menu_ctrl.coach_guided_requested.connect(start_coach_guided)
	menu_ctrl.solo_start_requested.connect(start_challenge_solo)
	menu_ctrl.retry_stage_requested.connect(retry_challenge_stage)
	menu_ctrl.next_stage_requested.connect(func() -> void: start_challenge_stage(_current_stage_idx + 1, true, challenge_mode.mastery_trial if challenge_mode != null else false))
	menu_ctrl.open_settings_requested.connect(open_settings_menu)
	menu_ctrl.open_diag_log_requested.connect(func() -> void: open_crash_diag_modal(false))
	menu_ctrl.replay_briefing_voice_requested.connect(_replay_current_stage_briefing)
	menu_ctrl.open_glossary_requested.connect(open_stage_glossary)
	menu_ctrl.open_encyclopedia_requested.connect(func() -> void: open_glossary_encyclopedia(""))
	menu_ctrl.equipment_requested.connect(open_equipment_modal)
	menu_ctrl.next_lobby_track_requested.connect(_on_next_lobby_track_requested)

	if lan_discovery != null:
		lan_discovery.rooms_updated.connect(_on_lan_rooms_updated)

	if lan_lobby != null:
		lan_lobby.nickname_changed.connect(_on_lan_nickname_changed)
		lan_lobby.create_room_v4_requested.connect(_on_lan_create_room_v4_requested)
		lan_lobby.join_room_requested.connect(_on_lan_join_room_requested)
		lan_lobby.lobby_rules_v4_changed.connect(_on_lan_lobby_rules_v4_changed)
		lan_lobby.start_match_requested.connect(_on_lan_start_match_requested)
		lan_lobby.leave_room_requested.connect(_on_lan_leave_room_requested)
		lan_lobby.refresh_scan_requested.connect(_on_lan_refresh_scan_requested)
		lan_lobby.closed.connect(_on_lan_lobby_closed)

	if lan_session != null:
		lan_session.set_local_player_title(progress_store.get_equipped_title())
		lan_session.state_changed.connect(_on_lan_session_state_changed)
		lan_session.peer_joined.connect(_on_lan_peer_joined)
		lan_session.lobby_config_updated.connect(_on_lan_lobby_config_updated)
		lan_session.match_started.connect(_on_lan_match_started)
		lan_session.remote_aim_received.connect(_on_lan_remote_aim_received)
		lan_session.bih_committed.connect(_on_lan_bih_committed)
		lan_session.shot_requested_with_equipment.connect(_on_lan_shot_requested_with_equipment)
		lan_session.shot_committed.connect(_on_lan_shot_committed)
		lan_session.frame_ready_state_changed.connect(_on_lan_frame_ready_state_changed)
		lan_session.frame_next_received.connect(_on_lan_frame_next_received)
		lan_session.rematch_state_changed.connect(_on_lan_rematch_state_changed)
		lan_session.rules_sync_state_changed.connect(_on_lan_rules_sync_state_changed)
		lan_session.rtt_updated.connect(_on_lan_rtt_updated)
		lan_session.error_occurred.connect(_on_lan_error_occurred)
		lan_session.peer_disconnected.connect(_on_lan_peer_disconnected)

	settings_menu.settings_changed.connect(_on_graphics_settings_changed)
	settings_menu.closed.connect(_on_settings_menu_closed)
	settings_menu.next_music_requested.connect(_on_next_music_requested)
	settings_menu.stroke_mode_changed.connect(_on_stroke_mode_changed)
	settings_menu.miscue_enabled_changed.connect(_on_miscue_enabled_changed)
	settings_menu.thumb_arc_left_hand_changed.connect(_on_thumb_arc_left_hand_changed)
	settings_menu.thumb_arc_calibrated.connect(_on_thumb_arc_calibrated)
	settings_menu.thumb_arc_reset_requested.connect(_on_thumb_arc_reset_requested)
	settings_menu.dramatic_cam_mode_changed.connect(_on_dramatic_cam_mode_changed)
	glossary_modal.closed.connect(_on_secondary_modal_closed)
	crash_modal.closed.connect(_on_secondary_modal_closed)

	_connect_input_router()
	input_router.bind_mobile_controls(mobile_ctrl)
	_sync_stroke_and_miscue_runtime()

	var want_mobile := GraphicsSettings.is_mobile_platform()
	if not want_mobile:
		var all_args := PackedStringArray()
		all_args.append_array(OS.get_cmdline_args())
		all_args.append_array(OS.get_cmdline_user_args())
		for a in all_args:
			if a == "--mobile-preview":
				want_mobile = true
				break

	vr_session = VrSessionManager.new()
	vr_session.name = "VrSessionManager"
	add_child(vr_session)
	vr_session.configure_table_bounds(float(geom.get("length", 2.540)), float(geom.get("width", 1.270)))

	if vr_session.try_activate_vr():
		_activate_vr_mode()
	else:
		enter_main_menu()
		set_mobile_mode(want_mobile)
	_boot_completed = true


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			_persist_daily_first_if_active()
			if lan_discovery != null:
				lan_discovery.stop_browsing()
			if lan_session != null and lan_session.state != LanSession.State.IDLE:
				lan_session.leave_room(true)
			CrashDiag.mark_lifecycle("CLEAN_EXIT")
		NOTIFICATION_APPLICATION_PAUSED:
			CrashDiag.mark_lifecycle("APP_PAUSED")
			if music != null:
				music.set_app_paused(true)
		NOTIFICATION_APPLICATION_RESUMED:
			CrashDiag.mark_lifecycle("APP_RESUMED")
			if music != null:
				music.set_app_paused(false)


func set_mobile_mode(enabled: bool) -> void:
	is_mobile_mode = enabled
	if input_router != null:
		input_router.set_source_mode(InputRouter.SourceMode.MOBILE if enabled else InputRouter.SourceMode.DESKTOP)
	if mobile_ctrl != null:
		mobile_ctrl.set_active(enabled)
		if active_mode != null:
			mobile_ctrl.apply_capabilities(_build_effective_hud_capabilities())
	if hud != null:
		hud.set_mobile_compact(enabled)
	if opponent_portrait != null:
		opponent_portrait.set_mobile_compact(enabled)
	_hud_dirty = true
	_sync_tour_coach_and_portrait()
	_sync_mobile_and_input_state()


func _connect_input_router() -> void:
	if input_router == null:
		return
	input_router.aim_yaw_delta.connect(_on_intent_aim_yaw_delta)
	input_router.aim_point_screen.connect(_on_intent_aim_point_screen)
	input_router.orbit_drag.connect(_on_intent_orbit_drag)
	input_router.zoom_delta.connect(_on_intent_zoom_delta)
	input_router.charge_started.connect(_on_intent_charge_started)
	input_router.charge_updated.connect(_on_intent_charge_updated)
	input_router.charge_released.connect(_on_intent_charge_released)
	input_router.charge_cancelled.connect(_on_intent_charge_cancelled)
	input_router.tip_delta.connect(_on_intent_tip_delta)
	input_router.tip_changed.connect(_on_hud_tip_changed)
	input_router.tip_reset.connect(_reset_tip)
	input_router.elevation_delta.connect(_on_intent_elevation_delta)
	input_router.elevation_changed.connect(_on_hud_elevation_changed)
	input_router.power_delta.connect(_on_intent_power_delta)
	input_router.action_requested.connect(_on_hud_action)
	input_router.bih_moved.connect(_on_intent_bih_moved)
	input_router.bih_confirm.connect(_on_intent_bih_confirm)
	input_router.bih_cancel.connect(_on_intent_bih_cancel)
	input_router.peek_crouch_changed.connect(_on_peek_crouch_changed)


# ---------------------------------------------------------------------------
# High-Level App & Mode Transitions
# ---------------------------------------------------------------------------

func _cleanup_pve_state() -> void:
	if hud != null:
		hud.set_match_hud_visible(false)
	if mobile_ctrl != null:
		mobile_ctrl.set_ai_turn_locked(false)
		mobile_ctrl.set_bih_cancel_allowed(true)
	if coach_avatar != null:
		coach_avatar.cancel_pve_action(true)
		coach_avatar.set_mode_hidden(false)
	if opponent_portrait != null:
		opponent_portrait.hide_portrait()
	_hide_ball_in_hand_visuals()
	_bih_mandatory = false
	_ai_think_elapsed = 0.0
	_ai_aim_elapsed = 0.0
	_ai_strike_elapsed = 0.0
	_ai_plan = {}
	_ai_focus_pos = Vector3.ZERO
	_ai_turn_result = {}
	_ai_end_shot_timer = -1.0
	_ai_end_shot_pending = false
	_pending_match_over = false
	_pending_frame_over = false
	_pending_frame_result_info = {}
	_pending_rank_up_text = ""
	_last_match_result_snapshot = {}
	_ai_cue_power_ratio = 0.0
	_ai_shot_in_flight = false


func _cleanup_ghost_state() -> void:
	_pending_ghost_frame_over = false
	_pending_ghost_series_over = false
	_pending_ghost_frame_info = {}
	_pending_ghost_series_info = {}


func _cleanup_neon_rush_state() -> void:
	if neon_rush_mode != null and neon_rush_mode.is_active():
		neon_rush_mode.abort_run()
	if neon_rush_hud != null:
		neon_rush_hud.set_rush_active(false)
	_neon_rush_result_shown = false


func _play_ui_open_fx() -> void:
	if not _boot_completed:
		return
	if audio != null:
		audio.play_ui_open()
	if haptics != null:
		haptics.pulse_ui_tab()


func _play_ui_confirm_fx() -> void:
	if not _boot_completed:
		return
	if audio != null:
		audio.play_ui_confirm()
	if haptics != null:
		haptics.pulse_ui_confirm()


func _play_ui_match_start_fx() -> void:
	if not _boot_completed:
		return
	if audio != null:
		audio.play_ui_match_start()
	if haptics != null:
		haptics.pulse_ui_confirm()


func _play_ui_back_fx() -> void:
	if not _boot_completed:
		return
	if audio != null:
		audio.play_ui_back()
	if haptics != null:
		haptics.pulse_ui_back()


func _play_ui_unlock_fx() -> void:
	if audio != null:
		audio.play_ui_unlock_stinger()


func _on_secondary_modal_closed() -> void:
	if _boot_completed and not _suppress_modal_close_sfx:
		_play_ui_back_fx()
	_sync_mobile_and_input_state()


func _persist_daily_first_if_active() -> void:
	if app_mode != AppMode.GHOST_CHALLENGE or ghost_mode == null or progress_store == null:
		return
	if ghost_mode.sub_mode != GhostChallengeMode.GhostSubMode.DAILY_FIRST:
		return
	if ghost_mode.stage == GhostChallengeMode.GhostStage.SERIES_RESULT or ghost_mode.stage == GhostChallengeMode.GhostStage.ABORTED:
		return
	if ghost_mode.daily_id.is_empty():
		return
	progress_store.update_daily_first_progress(
		ghost_mode.daily_id,
		ghost_mode.player_frames,
		ghost_mode.ghost_frames,
		ghost_mode.best_cleared_in_run,
		ghost_mode.export_full_snapshot()
	)


func _is_ai_turn_phase() -> bool:
	return phase == PlayPhase.AI_THINKING or phase == PlayPhase.AI_AIMING or phase == PlayPhase.AI_STRIKING


func _is_remote_turn_locked() -> bool:
	if shot_sandbox.active:
		return false
	return (
		phase == PlayPhase.REMOTE_WAIT
		or (app_mode == AppMode.LAN_PVP and (_pvp_awaiting_shot_commit or match_mode.current_turn != _pvp_local_side))
	)


func _is_any_modal_open() -> bool:
	return (
		(settings_menu != null and settings_menu.is_open())
		or (glossary_modal != null and glossary_modal.is_open())
		or (crash_modal != null and crash_modal.is_open())
		or (lan_lobby != null and lan_lobby.is_open())
		or (cue_rack_showroom != null and cue_rack_showroom.is_open())
		or (equipment_modal != null and equipment_modal.is_open())
		or (tour_select_modal != null and tour_select_modal.is_open())
		or (pre_match_modal != null and pre_match_modal.is_open())
		or (profile_modal != null and profile_modal.is_open())
		or (ghost_select_modal != null and ghost_select_modal.is_open())
	)


func _backup_session_prefs_if_needed() -> void:
	if not _saved_session_prefs.is_empty():
		return
	_saved_session_prefs = {
		"aim_assist_mode": aim_assist.get_mode_id() if aim_assist != null else graphics_settings.aim_assist_mode,
		"table_id": _active_table_id,
		"cue_id": _active_cue_id,
		"tip_id": _active_tip_id,
		"camera_mode": camera_rig.mode if camera_rig != null else CameraRig.Mode.AIM,
		"post_shot_policy": camera_rig.post_shot_policy if camera_rig != null else CameraRig.PostShotPolicy.SMART_OVERVIEW,
	}


func _restore_session_prefs_if_saved(restore_camera_mode: bool = false) -> void:
	if _saved_session_prefs.is_empty():
		return
	var saved := _saved_session_prefs.duplicate(true)
	_saved_session_prefs = {}
	var saved_aim := str(saved.get("aim_assist_mode", graphics_settings.aim_assist_mode))
	if aim_assist != null and AimAssist.is_valid_mode_id(saved_aim):
		aim_assist.set_mode_id(saved_aim)
	if camera_rig != null:
		camera_rig.post_shot_policy = clampi(int(saved.get("post_shot_policy", camera_rig.post_shot_policy)), 0, 2)
		if restore_camera_mode:
			camera_rig.set_mode(clampi(int(saved.get("camera_mode", CameraRig.Mode.AIM)), 0, 2))
	var st_id := str(saved.get("table_id", graphics_settings.table_model_id))
	var sc_id := str(saved.get("cue_id", graphics_settings.cue_model_id))
	var stp_id := str(saved.get("tip_id", graphics_settings.tip_model_id))
	if st_id != _active_table_id or sc_id != _active_cue_id or stp_id != _active_tip_id:
		_apply_equipment_internal(st_id, sc_id, stp_id, false)


func _get_personal_table_id() -> String:
	var tid := str(_saved_session_prefs.get("table_id", _active_table_id))
	return tid if EquipmentCatalog.is_valid_table_id(tid) else EquipmentCatalog.DEFAULT_TABLE_ID


func _get_personal_cue_id() -> String:
	var cid := str(_saved_session_prefs.get("cue_id", _active_cue_id))
	return cid if EquipmentCatalog.is_valid_cue_id(cid) else EquipmentCatalog.DEFAULT_CUE_ID


func _get_personal_tip_id() -> String:
	var tpid := str(_saved_session_prefs.get("tip_id", _active_tip_id))
	return tpid if EquipmentCatalog.is_valid_tip_id(tpid) else EquipmentCatalog.DEFAULT_TIP_ID


func get_active_rule_policy() -> Dictionary:
	return active_rule_policy.duplicate(true)


func _apply_rule_policy(policy: Dictionary, preferred_aim: String = "") -> void:
	active_rule_policy = policy.duplicate(true) if not policy.is_empty() else SessionRulePolicy.for_free_play()
	if aim_assist != null:
		var req_aim := preferred_aim if not preferred_aim.is_empty() else aim_assist.get_mode_id()
		var norm_aim := SessionRulePolicy.normalize_aim_mode(active_rule_policy, req_aim)
		aim_assist.set_mode_id(norm_aim)
	if camera_rig != null and not bool(active_rule_policy.get("allow_top_down", true)):
		camera_rig.enforce_no_top_down()
	_sync_stroke_and_miscue_runtime(true, true)


func _get_active_tip_grip_limit() -> float:
	var tip_data := EquipmentCatalog.get_tip(_active_tip_id)
	var phys_ov: Variant = tip_data.get("physics_overrides", {})
	if phys_ov is Dictionary and (phys_ov as Dictionary).has("max_tip_offset"):
		return clampf(float((phys_ov as Dictionary)["max_tip_offset"]), 0.50, 0.90)
	return MAX_TIP_RADIUS


func _compute_effective_realistic_stroke() -> bool:
	if graphics_settings == null:
		return false
	if app_mode == AppMode.CHALLENGE:
		return false
	return (
		graphics_settings.stroke_mode == StrokeCalibrator.MODE_REALISTIC
		and bool(active_rule_policy.get("allow_realistic_stroke", true))
	)


func _compute_effective_miscue_enabled() -> bool:
	if graphics_settings == null:
		return false
	if app_mode == AppMode.CHALLENGE or app_mode == AppMode.LAN_PVP:
		return false
	return (
		graphics_settings.miscue_enabled
		and bool(active_rule_policy.get("allow_miscue", true))
	)


func _sync_stroke_and_miscue_runtime(sync_physics: bool = true, force_sync_physics: bool = false) -> void:
	var eff_realistic := _compute_effective_realistic_stroke()
	var eff_miscue := _compute_effective_miscue_enabled()
	_effective_realistic_stroke = eff_realistic
	_effective_miscue_enabled = eff_miscue

	if input_router != null:
		input_router.set_stroke_calibrator(stroke_calibrator, eff_realistic)

	var tip_grip := _get_active_tip_grip_limit()
	if hud != null:
		hud.set_realistic_stroke_indicator(eff_realistic)
		hud.set_strike_tip_limits(tip_grip, eff_miscue)
	if mobile_ctrl != null:
		mobile_ctrl.set_strike_tip_limits(tip_grip, eff_miscue)

	_clamp_tip()

	if sync_physics and sim_bridge != null and sim_bridge.is_ready():
		var cur_cfg := sim_bridge.get_active_physics_config()
		var cur_miscue := bool(cur_cfg.get("enable_miscue", false))
		var is_busy := (
			not force_sync_physics
			and (
				phase == PlayPhase.SIMULATING
				or _is_ai_turn_phase()
				or _ai_shot_in_flight
				or _demo_active
				or _best_shot_replay_active
			)
		)
		if cur_miscue != eff_miscue and not is_busy:
			cur_cfg["enable_miscue"] = eff_miscue
			sim_bridge.set_config(cur_cfg)
			if not sim_bridge.active_physics_profile.is_empty():
				var prof_cfg: Variant = sim_bridge.active_physics_profile.get("physics_config", {})
				if prof_cfg is Dictionary:
					(prof_cfg as Dictionary)["enable_miscue"] = eff_miscue
			_preview_dirty = true


func _collect_dramatic_critical_ball_ids(state_dict: Dictionary) -> Array[int]:
	var ids: Array[int] = [8]
	if app_mode == AppMode.CHALLENGE and challenge_mode != null and not challenge_mode.active_stage.is_empty():
		var tgt_var: Variant = challenge_mode.active_stage.get("target_balls", [])
		if tgt_var is Array:
			for tid_v in (tgt_var as Array):
				var tid := int(tid_v)
				if tid > 0 and not ids.has(tid):
					ids.append(tid)
	elif app_mode == AppMode.GHOST_CHALLENGE:
		var alive_obj: Array[int] = []
		for b_var in state_dict.get("balls", []):
			if b_var is Dictionary and str((b_var as Dictionary).get("state", "stationary")) != "pocketed":
				var bid := int((b_var as Dictionary).get("id", -1))
				if bid > 0 and not alive_obj.has(bid):
					alive_obj.append(bid)
		if alive_obj.size() == 1 and not ids.has(alive_obj[0]):
			ids.append(alive_obj[0])
	return ids


func _begin_dramatic_playback(state_for_context: Dictionary, is_replay_mode: bool, is_lan_live_mode: bool) -> void:
	if dramatic_cam == null or sim_bridge == null:
		return
	var crit_ids := _collect_dramatic_critical_ball_ids(state_for_context)
	dramatic_cam.begin_shot(sim_bridge.get_table_geometry(), {
		"is_replay": is_replay_mode,
		"is_lan_live": is_lan_live_mode,
		"critical_ball_ids": crit_ids,
		"allow_camera_zoom": (not is_vr_mode and camera_rig != null and camera_rig.mode != CameraRig.Mode.TOP_DOWN),
	})
	if replay_ctrl != null:
		replay_ctrl.set_dramatic_scale(1.0)
		replay_ctrl.set_paused(false)
	if camera_rig != null:
		camera_rig.clear_dramatic_focus(true)


func set_stroke_feel_settings(stroke_mode: String, miscue_enabled: bool, dramatic_mode: String) -> void:
	if graphics_settings != null:
		graphics_settings.set_stroke_mode(stroke_mode, false)
		graphics_settings.set_miscue_enabled(miscue_enabled, false)
		graphics_settings.set_dramatic_cam_mode(dramatic_mode, false)
	if dramatic_cam != null:
		dramatic_cam.set_mode(graphics_settings.dramatic_cam_mode if graphics_settings != null else dramatic_mode)
	_sync_stroke_and_miscue_runtime()


func get_stroke_calibrator() -> StrokeCalibrator:
	return stroke_calibrator


func get_dramatic_camera_director() -> DramaticCameraDirector:
	return dramatic_cam


func get_replay_controller() -> ReplayController:
	return replay_ctrl


func skip_active_playback() -> int:
	if dramatic_cam != null:
		dramatic_cam.request_skip()
		dramatic_cam.end_shot()
	if camera_rig != null:
		camera_rig.clear_dramatic_focus(true)
	if replay_ctrl == null:
		return 0
	replay_ctrl.set_dramatic_scale(1.0)
	replay_ctrl.set_paused(false)
	if phase != PlayPhase.SIMULATING or not replay_ctrl.playing:
		return 0
	return replay_ctrl.skip_to_end(true)


func _is_top_down_allowed() -> bool:
	if shot_sandbox.active:
		return bool(active_rule_policy.get("allow_top_down", true))
	var policy_ok := bool(active_rule_policy.get("allow_top_down", true))
	var caps_ok := true
	if active_mode != null:
		caps_ok = bool(active_mode.get_hud_capabilities().get("allow_top_down", true))
	return policy_ok and caps_ok


func _record_top_down_if_playing() -> void:
	if shot_sandbox.active or _best_shot_replay_active:
		return
	if (app_mode == AppMode.PVE_MATCH or app_mode == AppMode.LAN_PVP) and match_mode != null and match_mode.stage == SeriesState.MatchStage.PLAYING:
		match_mode.record_top_down_used()
	elif app_mode == AppMode.GHOST_CHALLENGE and ghost_mode != null and ghost_mode.stage == GhostChallengeMode.GhostStage.PLAYING:
		ghost_mode.record_top_down_used()


func _build_effective_hud_capabilities() -> Dictionary:
	var caps := active_mode.get_hud_capabilities().duplicate(true) if active_mode != null else {}
	var allowed_modes: Array = active_rule_policy.get("allowed_aim_modes", [])
	if not allowed_modes.is_empty():
		caps["allow_aim_assist_cycle"] = bool(caps.get("allow_aim_assist_cycle", true)) and (allowed_modes.size() > 1)
	caps["allow_top_down"] = bool(caps.get("allow_top_down", true)) and bool(active_rule_policy.get("allow_top_down", true))
	if not bool(active_rule_policy.get("allow_undo", true)):
		caps["allow_undo"] = false
	caps["rule_policy"] = active_rule_policy.duplicate(true)
	return caps


func _save_and_lock_challenge_equipment() -> void:
	_backup_session_prefs_if_needed()
	_apply_equipment_internal(
		EquipmentCatalog.DEFAULT_TABLE_ID,
		EquipmentCatalog.DEFAULT_CUE_ID,
		EquipmentCatalog.DEFAULT_TIP_ID,
		false
	)


func get_active_equipment() -> Dictionary:
	return {
		"table_id": _active_table_id,
		"cue_id": _active_cue_id,
		"tip_id": _active_tip_id,
		"profile_hash": _active_profile_hash,
		"physics_revision_seq": sim_bridge.physics_revision_seq if sim_bridge != null else 0,
	}


func apply_equipment_selection(
	table_id: String,
	cue_id: String,
	tip_id: String,
	persist: bool = true
) -> Dictionary:
	if (
		phase == PlayPhase.SIMULATING
		or phase == PlayPhase.SETTLING
		or phase == PlayPhase.CHARGING
		or _is_ai_turn_phase()
		or _ai_shot_in_flight
		or _demo_active
		or _pvp_awaiting_shot_commit
		or shot_sandbox.active
	):
		return {"ok": false, "error": "busy"}
	return _apply_equipment_internal(table_id, cue_id, tip_id, persist)


func _apply_equipment_internal(
	table_id: String,
	cue_id: String,
	tip_id: String,
	persist: bool = true
) -> Dictionary:
	if sim_bridge == null or not sim_bridge.is_ready():
		return {"ok": false, "error": "engine_not_initialized"}
	var profile := MatchPhysicsProfile.build(
		table_id,
		cue_id,
		tip_id,
		sim_bridge.get_default_table_spec(),
		sim_bridge.get_default_config(),
		"",
		"",
		_compute_effective_miscue_enabled()
	)
	var res := sim_bridge.apply_physics_profile(profile)
	if not bool(res.get("ok", false)):
		var err_msg := str(res.get("error", "apply_physics_profile_failed"))
		if hud != null:
			hud.show_banner("器材参数应用失败：%s" % err_msg, Color(1.0, 0.42, 0.36), 2.4)
		return {"ok": false, "error": err_msg}

	var geom: Dictionary = res.get("geometry", sim_bridge.get_table_geometry())
	var table_p: Dictionary = profile.get("table_profile", {})
	var cue_p: Dictionary = profile.get("cue_profile", {})
	var tip_p: Dictionary = profile.get("tip_profile", {})

	if table_builder != null:
		table_builder.apply_table_model(table_p, geom)
		if not _is_tour_match() and app_mode != AppMode.NEON_RUSH:
			table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(str(profile.get("table_id", table_id))))
		if is_vr_mode:
			table_builder.set_vr_low_spec_lighting(true)
		else:
			table_builder.set_vr_low_spec_lighting(false)
			table_builder.set_reflection_probe_enabled(graphics_settings.reflection_probe)
			table_builder.set_shadow_quality(graphics_settings.shadow_quality)
			table_builder.set_contact_ao_enabled(graphics_settings.contact_ao)
		if camera_rig != null:
			table_builder.set_overhead_fixture_visible(true if is_vr_mode else (camera_rig.mode != CameraRig.Mode.TOP_DOWN and camera_rig.global_position.y < 1.20))

	if cue_visual != null:
		cue_visual.apply_equipment(cue_p, tip_p)

	if aim_assist != null:
		aim_assist.clear()
		aim_assist.setup(sim_bridge.get_ball_radius(), geom.get("pockets", []))

	if audio != null:
		audio.set_equipment_audio_profile(
			table_p.get("audio", {}),
			cue_p.get("audio", {}),
			tip_p.get("audio", {})
		)

	if haptics != null:
		haptics.set_equipment_haptics_profile(
			table_p.get("haptics", {}),
			cue_p.get("haptics", {}),
			tip_p.get("haptics", {})
		)

	if menu_ctrl != null:
		menu_ctrl.set_equipment_summary(
			str(table_p.get("name", "")),
			str(cue_p.get("name", "")),
			str(tip_p.get("name", ""))
		)

	_active_table_id = str(profile.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	_active_cue_id = str(profile.get("cue_id", EquipmentCatalog.DEFAULT_CUE_ID))
	_active_tip_id = str(profile.get("tip_id", EquipmentCatalog.DEFAULT_TIP_ID))
	_active_profile_hash = str(profile.get("profile_hash", ""))
	if graphics_settings != null:
		_last_applied_cloth_theme = graphics_settings.cloth_theme

	if persist and graphics_settings != null:
		graphics_settings.set_value("table_model_id", _active_table_id)
		graphics_settings.set_value("cue_model_id", _active_cue_id)
		graphics_settings.set_value("tip_model_id", _active_tip_id)
		graphics_settings.save_settings()

	_sync_ball_contact_ao()
	_sync_stroke_and_miscue_runtime(false)
	_update_cue_clearance()
	_preview_dirty = true
	_hud_dirty = true
	return {
		"ok": true,
		"error": "",
		"table_id": _active_table_id,
		"cue_id": _active_cue_id,
		"tip_id": _active_tip_id,
		"profile_hash": _active_profile_hash,
		"physics_revision_seq": sim_bridge.physics_revision_seq,
	}


func open_equipment_modal() -> void:
	if equipment_modal == null:
		return
	if shot_sandbox.active:
		hud.show_banner("练杆沙盒内不可更换器材，请先返回原局", Color(1.0, 0.76, 0.32), 2.0)
		return
	if (
		phase == PlayPhase.SIMULATING
		or phase == PlayPhase.SETTLING
		or phase == PlayPhase.CHARGING
		or _is_ai_turn_phase()
		or _ai_shot_in_flight
		or _demo_active
		or _pvp_awaiting_shot_commit
	):
		hud.show_banner("击球进行中，请等待停球后再更换器材", Color(1.0, 0.76, 0.32), 1.8)
		return

	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()

	var lock_table := false
	var lock_cue_tip := false
	var lock_reason := ""
	var show_table_id := _active_table_id
	var show_cue_id := _active_cue_id
	var show_tip_id := _active_tip_id

	var pol_allow_eq := bool(active_rule_policy.get("allow_equipment_change", true))
	var pol_allow_cue := bool(active_rule_policy.get("allow_cue_tip_change", true))
	var pol_locked_table := str(active_rule_policy.get("locked_table_id", ""))

	match app_mode:
		AppMode.CHALLENGE:
			lock_table = true
			lock_cue_tip = true
			lock_reason = "单球教学学院锁定标准赛台与标准赛杆以保证示范精度"
		AppMode.PVE_MATCH:
			lock_table = (not pol_allow_eq) or (not pol_locked_table.is_empty()) or true
			lock_cue_tip = not pol_allow_cue
			if not match_mode.tour_station_id.is_empty():
				lock_reason = "踢馆赛已锁定本站球台，可自由更换球杆与皮头"
			else:
				lock_reason = "对局中已锁定当前球台，可自由更换球杆与皮头"
		AppMode.GHOST_CHALLENGE:
			lock_table = true
			lock_cue_tip = not pol_allow_cue
			if lock_cue_tip:
				lock_reason = "幽灵认证/每日挑战已锁定本场球台与球杆皮头"
			else:
				lock_reason = "幽灵练习已锁定当前球台，可自由更换球杆与皮头"
		AppMode.NEON_RUSH:
			lock_table = true
			lock_cue_tip = not pol_allow_cue
			lock_reason = "霓虹极速清台进行中已锁定赛台，可更换球杆与皮头"
		AppMode.LAN_PVP:
			lock_table = true
			show_table_id = match_mode.pvp_table_model_id
			if match_mode.pvp_allow_custom_cue and pol_allow_cue:
				lock_cue_tip = false
				show_cue_id = _pvp_local_cue_id
				show_tip_id = _pvp_local_tip_id
				lock_reason = "联机房主已锁定本局球台，可自由更换个人球杆与皮头"
			else:
				lock_cue_tip = true
				show_cue_id = EquipmentCatalog.DEFAULT_CUE_ID
				show_tip_id = EquipmentCatalog.DEFAULT_TIP_ID
				lock_reason = "本局房主锁定统一标准赛台与统一标准杆"
		_:
			if not pol_allow_eq or not pol_locked_table.is_empty():
				lock_table = true
				lock_cue_tip = not pol_allow_cue
				lock_reason = "同规则试台已锁定本站球台，可自由更换球杆与皮头"

	equipment_modal.open_modal(show_table_id, show_cue_id, show_tip_id, lock_table, lock_cue_tip, lock_reason)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func close_equipment_modal() -> void:
	if equipment_modal != null and equipment_modal.is_open():
		equipment_modal.close_modal()


func open_cue_rack_showroom(
	cue_id: String,
	tip_id: String,
	locked: bool = false,
	lock_reason: String = "",
	context_label: String = "",
	caller: String = "direct"
) -> void:
	if cue_rack_showroom == null:
		return
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()
	_cue_rack_caller = caller
	_cue_rack_just_confirmed = false
	cue_rack_showroom.open_showroom(cue_id, tip_id, locked, lock_reason, context_label)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func _on_pre_match_open_cue_rack(
	cue_id: String,
	tip_id: String,
	locked: bool,
	lock_reason: String,
	context_label: String
) -> void:
	open_cue_rack_showroom(cue_id, tip_id, locked, lock_reason, context_label, "pre_match")


func _on_equipment_open_cue_rack(
	cue_id: String,
	tip_id: String,
	locked: bool,
	lock_reason: String,
	context_label: String
) -> void:
	open_cue_rack_showroom(cue_id, tip_id, locked, lock_reason, context_label, "equipment")


func _on_cue_rack_loadout_confirmed(cue_id: String, tip_id: String) -> void:
	_cue_rack_just_confirmed = true
	_play_ui_confirm_fx()
	var caller := _cue_rack_caller
	_cue_rack_caller = ""
	if caller == "pre_match" and pre_match_modal != null:
		pre_match_modal.apply_cue_tip_selection(cue_id, tip_id)
	elif caller == "equipment" and equipment_modal != null:
		equipment_modal.apply_cue_tip_selection(cue_id, tip_id)
	else:
		_on_equipment_applied(_active_table_id, cue_id, tip_id)
	_sync_mobile_and_input_state()


func _on_cue_rack_closed() -> void:
	if not _suppress_modal_close_sfx and not _cue_rack_just_confirmed:
		_play_ui_back_fx()
	_cue_rack_just_confirmed = false
	_cue_rack_caller = ""
	_sync_mobile_and_input_state()


func _on_equipment_applied(table_id: String, cue_id: String, tip_id: String) -> void:
	if app_mode == AppMode.CHALLENGE:
		hud.show_banner("单球教学学院锁定标准赛台与标准赛杆", Color(1.0, 0.78, 0.34), 1.8)
		return
	var pol_allow_eq := bool(active_rule_policy.get("allow_equipment_change", true))
	var pol_allow_cue := bool(active_rule_policy.get("allow_cue_tip_change", true))
	var pol_locked_table := str(active_rule_policy.get("locked_table_id", ""))
	if not pol_allow_cue:
		hud.show_banner("当前规则已锁定球杆与皮头，不可更换", Color(1.0, 0.78, 0.34), 1.8)
		return

	var target_table := table_id
	var target_cue := cue_id
	var target_tip := tip_id
	var should_persist := (pol_allow_eq and pol_locked_table.is_empty() and not _is_warmup_free_play and app_mode != AppMode.PVE_MATCH and app_mode != AppMode.LAN_PVP and app_mode != AppMode.GHOST_CHALLENGE and app_mode != AppMode.NEON_RUSH)

	if not pol_allow_eq or not pol_locked_table.is_empty() or app_mode == AppMode.PVE_MATCH or app_mode == AppMode.GHOST_CHALLENGE or app_mode == AppMode.NEON_RUSH:
		target_table = _active_table_id
	if app_mode == AppMode.LAN_PVP:
		target_table = match_mode.pvp_table_model_id
		should_persist = false
		if not match_mode.pvp_allow_custom_cue:
			hud.show_banner("本局锁定统一标准杆，不可更换", Color(1.0, 0.78, 0.34), 1.8)
			return
		_pvp_local_cue_id = target_cue if EquipmentCatalog.is_valid_cue_id(target_cue) else EquipmentCatalog.DEFAULT_CUE_ID
		_pvp_local_tip_id = target_tip if EquipmentCatalog.is_valid_tip_id(target_tip) else EquipmentCatalog.DEFAULT_TIP_ID
		target_cue = _pvp_local_cue_id
		target_tip = _pvp_local_tip_id
		if phase == PlayPhase.REMOTE_WAIT:
			var c_data := EquipmentCatalog.get_cue(target_cue)
			var tp_data := EquipmentCatalog.get_tip(target_tip)
			hud.show_banner("已预约新杆：%s · %s（下回合生效）" % [str(c_data.get("name", "")), str(tp_data.get("name", ""))], Color(0.42, 0.94, 0.78), 2.4)
			return

	var res := apply_equipment_selection(target_table, target_cue, target_tip, should_persist)
	if bool(res.get("ok", false)):
		if audio != null:
			audio.play_ui_confirm()
		if haptics != null:
			haptics.pulse_ui_confirm()
		if app_mode == AppMode.PVE_MATCH and not match_mode.tour_station_id.is_empty():
			progress_store.set_station_loadout(match_mode.tour_station_id, _active_cue_id, _active_tip_id)
		var t_name := str(EquipmentCatalog.get_table(_active_table_id).get("name", ""))
		var c_name := str(EquipmentCatalog.get_cue(_active_cue_id).get("name", ""))
		var tp_name := str(EquipmentCatalog.get_tip(_active_tip_id).get("name", ""))
		hud.show_banner("✓ 已应用器材：%s · %s · %s" % [t_name, c_name, tp_name], Color(0.38, 0.96, 0.72), 2.6)
	else:
		hud.show_banner("当前无法更换器材，请稍后再试", Color(1.0, 0.72, 0.32), 1.8)


func _on_equipment_closed() -> void:
	if _boot_completed and not _suppress_modal_close_sfx:
		_play_ui_back_fx()
	_sync_mobile_and_input_state()


func _abort_sandbox_if_active() -> void:
	_pending_sandbox_mastered = false
	if menu_ctrl != null and menu_ctrl.is_sandbox_mastered_visible():
		menu_ctrl.hide_all()
	if shot_sandbox.active:
		shot_sandbox.exit_sandbox()
	if hud != null:
		hud.set_sandbox_state(false, 0, false, false)
	if mobile_ctrl != null:
		mobile_ctrl.set_sandbox_hud_state(false, 0, false, false)


func _get_challenge_task_card_info() -> Dictionary:
	if challenge_mode == null:
		return {}
	var info := challenge_mode.get_task_card_info()
	if bool(info.get("recipe_collapsed_default", false)):
		info["coach_tip"] = "大师试炼已折叠处方 · 禁物理透视通关获金章"
	return info


func _cleanup_pvp_runtime_state() -> void:
	_pvp_awaiting_shot_commit = false
	_pvp_pending_commit = {}
	_pvp_shot_by_local = true
	_pvp_rtt_ms = -1
	_remote_aim_has_data = false
	_remote_aim_charging = false
	_remote_bih_active = false
	_remote_hud_status = ""


func _leave_lan_if_active(send_bye: bool = true) -> void:
	if lan_discovery != null:
		lan_discovery.stop_browsing()
	if lan_session != null and lan_session.state != LanSession.State.IDLE:
		lan_session.leave_room(send_bye)
	if lan_lobby != null and lan_lobby.is_open():
		_suppress_modal_close_sfx = true
		lan_lobby.close()
		_suppress_modal_close_sfx = false


func _format_pvp_rtt() -> String:
	if _pvp_rtt_ms < 0:
		return ""
	return "%dms" % _pvp_rtt_ms


func _get_coach_world_pos() -> Vector3:
	if coach_avatar != null and coach_avatar.is_effectively_enabled():
		return coach_avatar.get_avatar_world_pos()
	return Vector3.ZERO


func _is_tour_match() -> bool:
	return app_mode == AppMode.PVE_MATCH and match_mode != null and not match_mode.tour_station_id.is_empty()


func _get_active_tour_opponent() -> Dictionary:
	if not _is_tour_match():
		return {}
	return OpponentCatalog.get_opponent_for_station(match_mode.tour_station_id)


func _get_pve_opponent_short_name() -> String:
	if _is_tour_match():
		var opp := _get_active_tour_opponent()
		var sn := str(opp.get("short_name", "")).strip_edges()
		if not sn.is_empty():
			return sn
		var st := TourCatalog.get_station(match_mode.tour_station_id)
		var pn := str(st.get("ai_persona_name", "")).strip_edges()
		if not pn.is_empty():
			return pn
		return "对手"
	return "小妹"


func _sync_tour_coach_and_portrait() -> void:
	var is_tour := _is_tour_match()
	var hide_coach := (
		is_tour
		or app_mode == AppMode.NEON_RUSH
		or (app_mode == AppMode.MENU and (is_mobile_mode or MobileUiTheme.is_mobile_ui_active()))
	)
	if coach_avatar != null:
		coach_avatar.set_mode_hidden(hide_coach)
	if opponent_portrait != null:
		if is_tour:
			var opp := _get_active_tour_opponent()
			if not opp.is_empty() and bool(opp.get("has_live_portrait", false)):
				opponent_portrait.set_suppressed_for_overlay(false)
				opponent_portrait.show_opponent(opp)
				opponent_portrait.set_mobile_compact(is_mobile_mode)
			else:
				opponent_portrait.hide_portrait()
		else:
			opponent_portrait.hide_portrait()


func _compute_ai_early_miss_time(summary: Dictionary) -> float:
	if not _is_tour_match() or shot_sandbox.active or match_mode == null or match_mode.is_break_shot:
		return -1.0
	if str(_ai_plan.get("shot_intent", "")) == "snooker_safety":
		return -1.0
	var duration := float(summary.get("duration", 0.0))
	if duration <= 0.35:
		return -1.0

	var potted_raw: Array = summary.get("potted_balls", [])
	var scratched := false
	var potted_legal := false
	for bv in potted_raw:
		var bid := int(bv)
		if bid == 8:
			# 8-ball ends the frame -> let frame/match result voice handle it at shot end.
			return -1.0
		if bid == 0:
			scratched = true
		elif bid >= 1 and bid <= 15:
			var is_solid := (bid >= 1 and bid <= 7)
			if match_mode.ai_group == MatchMode.Group.SOLIDS:
				if is_solid:
					potted_legal = true
			elif match_mode.ai_group == MatchMode.Group.STRIPES:
				if not is_solid:
					potted_legal = true
			else:
				potted_legal = true

	if not scratched and potted_legal:
		return -1.0

	var events: Array = summary.get("events", [])
	var t_miss := -1.0
	if scratched:
		for ev_v in events:
			if not (ev_v is Dictionary):
				continue
			var ev := ev_v as Dictionary
			if str(ev.get("type", "")) == "ball_pocketed" and int(ev.get("ball_a", -1)) == 0:
				t_miss = float(ev.get("time", duration))
				break
	else:
		var t_hit := -1.0
		var target_id := -1
		for ev_v in events:
			if not (ev_v is Dictionary):
				continue
			var ev := ev_v as Dictionary
			if str(ev.get("type", "")) == "ball_ball":
				var a := int(ev.get("ball_a", -1))
				var b := int(ev.get("ball_b", -1))
				if a == 0 or b == 0:
					t_hit = float(ev.get("time", 0.0))
					target_id = b if a == 0 else a
					break
		if target_id > 0:
			for ev_v in events:
				if not (ev_v is Dictionary):
					continue
				var ev := ev_v as Dictionary
				var et := str(ev.get("type", ""))
				var etime := float(ev.get("time", 0.0))
				if etime <= t_hit:
					continue
				if int(ev.get("ball_a", -1)) == target_id and (et == "ball_jaw" or et == "ball_cushion"):
					t_miss = etime + (0.12 if et == "ball_jaw" else 0.15)
					break
			if t_miss < 0.0:
				t_miss = minf(duration, t_hit + 0.85)
		else:
			for ev_v in events:
				if not (ev_v is Dictionary):
					continue
				var ev := ev_v as Dictionary
				var et := str(ev.get("type", ""))
				if int(ev.get("ball_a", -1)) == 0 and (et == "ball_jaw" or et == "ball_cushion"):
					t_miss = float(ev.get("time", 0.0)) + 0.10
					break
			if t_miss < 0.0:
				t_miss = minf(duration, 0.70)

	if t_miss < 0.0:
		return -1.0
	t_miss = maxf(0.15, t_miss)
	if t_miss >= duration - 0.05:
		return -1.0
	return t_miss


func _play_tour_opponent_event(
	event_name: String,
	queue_mode: bool = false,
	fallback_expr: String = "",
	hold_sec: float = 0.0
) -> bool:
	var opp := _get_active_tour_opponent()
	if opp.is_empty():
		return false
	var info := voice.play_opponent_event(str(opp.get("id", "")), event_name, queue_mode)
	if not info.is_empty():
		if opponent_portrait != null and bool(opp.get("has_live_portrait", false)):
			var expr := str(info.get("expression", fallback_expr))
			var sub := str(info.get("subtitle", ""))
			if not sub.is_empty():
				opponent_portrait.show_speech(sub, expr, maxf(3.8, hold_sec))
			elif not expr.is_empty():
				opponent_portrait.set_expression(expr, hold_sec)
		return true
	return false


func _update_opponent_portrait_frame() -> void:
	if opponent_portrait == null:
		return
	if not _is_tour_match():
		return
	var suppress_p := (
		_is_any_modal_open()
		or _best_shot_replay_active
		or shot_sandbox.active
		or is_vr_mode
		or (app_mode == AppMode.MENU)
		or (phase == PlayPhase.RESULT)
		or (is_mobile_mode and _error_review_active)
	)
	opponent_portrait.set_suppressed_for_overlay(suppress_p)
	if opponent_portrait.is_portrait_visible():
		if voice != null:
			opponent_portrait.set_voice_state(voice.is_speaking(), voice.get_voice_peak_level())
		var look_x := clampf(sin(aim_yaw) * 0.55, -0.75, 0.75)
		var look_y := 0.14 if (phase == PlayPhase.SIMULATING or phase == PlayPhase.SETTLING) else 0.0
		opponent_portrait.set_look_hint(look_x, look_y)


func _close_progression_modals() -> void:
	var prev_sup := _suppress_modal_close_sfx
	_suppress_modal_close_sfx = true
	if cue_rack_showroom != null and cue_rack_showroom.is_open():
		cue_rack_showroom.close_showroom()
	if pre_match_modal != null and pre_match_modal.is_open():
		pre_match_modal.close_modal()
	if tour_select_modal != null and tour_select_modal.is_open():
		tour_select_modal.close_modal()
	if profile_modal != null and profile_modal.is_open():
		profile_modal.close_modal()
	if ghost_select_modal != null and ghost_select_modal.is_open():
		ghost_select_modal.close_modal()
	_suppress_modal_close_sfx = prev_sup


func _build_ghost_summary_for_menu() -> Dictionary:
	var ov := progress_store.get_ghost_overview()
	var today_id := GhostLayoutGenerator.get_local_daily_id()
	var daily := progress_store.get_daily_ghost_for_date(today_id)
	var first_status := str(daily.get("first_try_status", "not_started"))
	return {
		"max_certified_balls": int(ov.get("highest_certified_tier", 0)),
		"daily_pending": (first_status == "not_started" or first_status == "in_progress"),
		"daily_streak_days": int(daily.get("streak_days", 0)),
		"daily_cleared_days": int(daily.get("completed_days", 0)),
	}


func _sync_local_player_title_to_lan() -> void:
	if lan_session == null or progress_store == null:
		return
	lan_session.set_local_player_title(progress_store.get_equipped_title())
	if lan_lobby != null and lan_lobby.is_open():
		var is_h := lan_session.is_host()
		var h_title := lan_session.local_player_title if is_h else lan_session.remote_player_title
		var g_title := lan_session.remote_player_title if is_h else lan_session.local_player_title
		lan_lobby.set_room_player_titles(h_title, g_title)


func _refresh_menu_progression_ui() -> void:
	if menu_ctrl == null or progress_store == null:
		return
	var rank := RankSystem.compute_rank_summary(progress_store)
	menu_ctrl.set_rank_badge(
		int(rank.get("tier", 1)),
		str(rank.get("name", "初入球房")),
		progress_store.get_tour_cleared_count()
	)
	var gs := _build_ghost_summary_for_menu()
	var max_cert := int(gs.get("max_certified_balls", 0))
	var daily_pending := bool(gs.get("daily_pending", true))
	var cert_part := ("最高 %d 球" % max_cert) if max_cert > 0 else "未认证"
	var daily_part := "今日挑战待战" if daily_pending else "今日已挑战"
	menu_ctrl.set_ghost_summary("幽灵认证：%s · %s" % [cert_part, daily_part])


func get_rank_summary() -> Dictionary:
	return RankSystem.compute_rank_summary(progress_store)


func open_tour_select_modal(initial_tab: int = 0) -> void:
	if tour_select_modal == null:
		return
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()
	var rank := RankSystem.compute_rank_summary(progress_store)
	var rank_tier := int(rank.get("tier", 1))
	var clears := progress_store.get_all_tour_clears()
	var stations_view: Array = []
	for st in TourCatalog.get_all_stations():
		var sid := str(st.get("id", ""))
		var rec := progress_store.get_tour_station_record(sid)
		var t_data := EquipmentCatalog.get_table(str(st.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID)))
		var view := st.duplicate(true)
		view["table_name"] = str(t_data.get("name", ""))
		view["unlocked"] = TourCatalog.is_station_unlocked(sid, clears, rank_tier)
		view["cleared"] = bool(rec.get("cleared", false))
		view["wins"] = int(rec.get("wins", 0))
		view["attempts"] = int(rec.get("attempts", 0))
		view["best_margin"] = int(rec.get("best_margin", 0))
		stations_view.append(view)
	tour_select_modal.open_modal(stations_view, initial_tab, _get_personal_table_id())
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func open_profile_modal(initial_tab: int = 0) -> void:
	if profile_modal == null:
		return
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()

	var raw_rank := RankSystem.compute_rank_summary(progress_store)
	var rank_tier := int(raw_rank.get("tier", 1))
	var ui_reqs: Array = []
	for r_var in (raw_rank.get("requirements", []) as Array):
		if r_var is Dictionary:
			var rd := (r_var as Dictionary).duplicate(true)
			rd["ok"] = bool(rd.get("done", false))
			ui_reqs.append(rd)

	var ui_badges: Array = []
	for h_var in (raw_rank.get("honors", []) as Array):
		if h_var is Dictionary:
			var hd := h_var as Dictionary
			ui_badges.append({
				"id": str(hd.get("id", "")),
				"name": str(hd.get("title", "")),
				"hint": str(hd.get("desc", "")),
				"unlocked": bool(hd.get("unlocked", false)),
			})

	var unlocked_titles: Array[String] = []
	for t_i in range(1, rank_tier + 1):
		var rn := RankSystem.get_rank_name(t_i)
		if not rn.is_empty() and not unlocked_titles.has(rn):
			unlocked_titles.append(rn)
	for ut_var in (raw_rank.get("unlocked_titles", []) as Array):
		var uts := str(ut_var).strip_edges()
		if not uts.is_empty() and not unlocked_titles.has(uts):
			unlocked_titles.append(uts)

	var rank_view := raw_rank.duplicate(true)
	rank_view["is_max_rank"] = (rank_tier >= 6)
	rank_view["requirements"] = ui_reqs
	rank_view["badges"] = ui_badges
	rank_view["unlocked_titles"] = unlocked_titles

	var raw_career := progress_store.get_career_stats()
	var pve_s := progress_store.get_pve_stats()
	var pvp_s := progress_store.get_pvp_stats()
	var career_view := raw_career.duplicate(true)
	career_view["pot_rate"] = float(raw_career.get("pot_shot_rate", 0.0))
	career_view["max_run"] = int(raw_career.get("best_streak", 0))
	career_view["break_and_run"] = int(raw_career.get("break_and_runs", 0))
	career_view["run_out"] = int(raw_career.get("run_outs", 0))
	career_view["wins"] = int(pve_s.get("wins", 0))
	career_view["pvp_wins"] = int(pvp_s.get("wins", 0))

	var raw_codex := progress_store.get_callout_codex()
	var codex_view: Dictionary = {}
	var callout_metas: Array = []
	for kind in ProgressStore.CALLOUT_KINDS:
		var meta := RankSystem.get_callout_meta(kind)
		callout_metas.append({
			"id": kind,
			"name": str(meta.get("title", kind)),
			"desc": str(meta.get("desc", "")),
		})
		var centry: Dictionary = raw_codex.get(kind, {"discovered": false, "formal_count": 0})
		var m_tier := progress_store.get_callout_medal_tier(kind)
		var tier_str := ""
		match m_tier:
			1:
				tier_str = "bronze"
			2:
				tier_str = "silver"
			3:
				tier_str = "gold"
		codex_view[kind] = {
			"discovered": bool(centry.get("discovered", false)),
			"count": int(centry.get("formal_count", 0)),
			"formal_count": int(centry.get("formal_count", 0)),
			"tier": tier_str,
		}

	var eq_title := progress_store.get_equipped_title()
	if eq_title.is_empty():
		eq_title = str(raw_rank.get("name", "初入球房"))

	var profile_data := {
		"rank_summary": rank_view,
		"career_stats": career_view,
		"callout_codex": codex_view,
		"callout_metas": callout_metas,
		"equipped_title": eq_title,
		"tour_cleared_count": progress_store.get_tour_cleared_count(),
		"master_clear_count": progress_store.get_master_clear_count(),
		"sandbox_mastered_count": progress_store.get_sandbox_mastered_count(),
		"ghost_summary": _build_ghost_summary_for_menu(),
		"weakness_items": progress_store.get_weakness_report(5),
	}
	profile_modal.open_modal(profile_data)
	profile_modal.select_tab(initial_tab)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func _on_title_selected(title_text: String) -> void:
	progress_store.set_equipped_title(title_text)
	_sync_local_player_title_to_lan()
	_refresh_menu_progression_ui()


func open_pre_match_for_tour(station_id: String) -> bool:
	if pre_match_modal == null or not TourCatalog.is_valid_station_id(station_id):
		return false
	if tour_select_modal != null and tour_select_modal.is_open():
		_suppress_modal_close_sfx = true
		tour_select_modal.close_modal()
		_suppress_modal_close_sfx = false
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()

	var st := TourCatalog.get_station(station_id)
	var saved_lo := progress_store.get_station_loadout(station_id)
	var cue_id := str(saved_lo.get("cue_id", ""))
	if not EquipmentCatalog.is_valid_cue_id(cue_id):
		cue_id = _get_personal_cue_id()
	var tip_id := str(saved_lo.get("tip_id", ""))
	if not EquipmentCatalog.is_valid_tip_id(tip_id):
		tip_id = _get_personal_tip_id()

	var is_repeat := progress_store.has_seen_station_briefing(station_id)
	var is_station_5 := (station_id == "tour_5_masters_final" or int(st.get("index", 0)) == 5)
	var context := {
		"mode_kind": "tour",
		"station_id": station_id,
		"title": "◆ %s · %s" % [str(st.get("venue_tag", "")), str(st.get("name", ""))],
		"subtitle": str(st.get("subtitle", "")),
		"table_id": str(st.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID)),
		"cue_id": cue_id,
		"tip_id": tip_id,
		"lock_table": true,
		"is_repeat": is_repeat,
		"diff_summary": str(st.get("diff_from_prev", "")),
		"rule_summary": str(st.get("rule_highlight", "")),
		"ai_summary": "%s — %s" % [str(st.get("ai_persona_name", "")), str(st.get("ai_persona_desc", ""))],
		"cue_advice": str(st.get("cue_advice", "")),
		"allow_warmup_trial": is_station_5,
		"warmup_aim_mode": str(st.get("default_aim_mode", "sight_line")),
		"warmup_allow_top_down": bool(st.get("allow_top_down", true)),
	}
	pre_match_modal.open_modal(context)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()
	return true


func open_pre_match_for_custom_pve(config: Dictionary) -> bool:
	if pre_match_modal == null:
		return false
	if tour_select_modal != null and tour_select_modal.is_open():
		_suppress_modal_close_sfx = true
		tour_select_modal.close_modal()
		_suppress_modal_close_sfx = false
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()

	var req_table := str(config.get("table_id", _get_personal_table_id()))
	var table_id := req_table if EquipmentCatalog.is_valid_table_id(req_table) else EquipmentCatalog.DEFAULT_TABLE_ID
	var diff := str(config.get("difficulty", "medium"))
	if not MatchMode.DIFFICULTIES.has(diff):
		diff = "medium"
	var race_to := clampi(int(config.get("race_to", 1)), 1, 5)
	var allow_td := bool(config.get("allow_top_down", true))
	var cue_id := _get_personal_cue_id()
	var tip_id := _get_personal_tip_id()
	var t_data := EquipmentCatalog.get_table(table_id)
	var race_str := "单局定胜负" if race_to <= 1 else ("抢 %d 局 · 交替开球" % race_to)
	var td_str := "允许俯视视角" if allow_td else "全程禁用俯视（拟真视角）"

	var context := {
		"mode_kind": "custom_pve",
		"table_id": table_id,
		"difficulty": diff,
		"race_to": race_to,
		"alternate_break": bool(config.get("alternate_break", true)),
		"allow_top_down": allow_td,
		"cue_id": cue_id,
		"tip_id": tip_id,
		"lock_table": true,
		"is_repeat": false,
		"title": "◆ 自由约战 · 战前选杆",
		"subtitle": "%s · %s · %s" % [str(t_data.get("name", "")), MatchMode.get_difficulty_display_name(diff), race_str],
		"diff_summary": str(t_data.get("feel_summary", "")),
		"rule_summary": "竞技规则（关闭物理透视）· %s · %s" % [race_str, td_str],
		"ai_summary": "对手强度：%s" % MatchMode.get_difficulty_display_name(diff),
		"cue_advice": "根据台速与袋口尺寸自由搭配前节与皮头硬度。",
		"allow_warmup_trial": false,
	}
	pre_match_modal.open_modal(context)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()
	return true


func _launch_from_pre_match(launch_config: Dictionary) -> void:
	if pre_match_modal != null and pre_match_modal.is_open():
		_suppress_modal_close_sfx = true
		pre_match_modal.close_modal()
		_suppress_modal_close_sfx = false
	var mode_kind := str(launch_config.get("mode_kind", "custom_pve"))
	var cue_id := str(launch_config.get("cue_id", ""))
	var tip_id := str(launch_config.get("tip_id", ""))
	if mode_kind == "tour":
		var sid := str(launch_config.get("station_id", ""))
		if TourCatalog.is_valid_station_id(sid):
			progress_store.mark_station_briefing_seen(sid)
			progress_store.set_station_loadout(sid, cue_id, tip_id)
			start_tour_station(sid, cue_id, tip_id)
	elif mode_kind == "ghost":
		start_ghost_run(launch_config)
	else:
		start_custom_pve_match(launch_config)


func _start_warmup_free_play(table_id: String, aim_mode: String, allow_top_down: bool) -> void:
	CrashDiag.mark("ENTER_WARMUP_FREE_PLAY", table_id, true)
	var pre_loadout := pre_match_modal.get_current_loadout() if pre_match_modal != null else {}
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	best_shot_tracker.reset()
	_clear_post_shot_analysis_ui(true)
	_leave_lan_if_active(true)
	_backup_session_prefs_if_needed()
	_reset_hot_hand_chain(true)
	voice.stop_voice()
	_reset_aim_idle_timer()
	_critical_miss_record = {}

	var clean_table := table_id if EquipmentCatalog.is_valid_table_id(table_id) else _get_personal_table_id()
	var req_cue := str(pre_loadout.get("cue_id", _get_personal_cue_id()))
	var req_tip := str(pre_loadout.get("tip_id", _get_personal_tip_id()))
	var clean_cue := req_cue if EquipmentCatalog.is_valid_cue_id(req_cue) else _get_personal_cue_id()
	var clean_tip := req_tip if EquipmentCatalog.is_valid_tip_id(req_tip) else _get_personal_tip_id()
	_apply_equipment_internal(clean_table, clean_cue, clean_tip, false)

	var hardcore_modes := (aim_mode == AimAssist.MODE_SIGHT_LINE or aim_mode == AimAssist.MODE_PRO_NONE)
	var allowed_modes: Array[String] = SessionRulePolicy.HARDCORE_AIM_MODES.duplicate() if hardcore_modes else SessionRulePolicy.COMPETITIVE_AIM_MODES.duplicate()
	var def_aim := aim_mode if allowed_modes.has(aim_mode) else allowed_modes[0]
	var warmup_policy := {
		"policy_id": "warmup_free_play:%s" % clean_table,
		"allowed_aim_modes": allowed_modes,
		"default_aim_mode": def_aim,
		"allow_top_down": allow_top_down,
		"allow_equipment_change": false,
		"allow_cue_tip_change": true,
		"allow_undo": true,
		"allow_retry_sandbox": true,
		"allow_physics_lab": false,
		"persist_aim_changes": false,
		"locked_table_id": clean_table,
	}

	_is_warmup_free_play = true
	app_mode = AppMode.FREE_PLAY
	active_mode = free_play_mode
	game_mode = free_play_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()
	_apply_rule_policy(warmup_policy, def_aim)

	sand_table.clear_all()
	menu_ctrl.hide_all()
	var caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.apply_capabilities(caps)

	camera_rig.set_mode(CameraRig.Mode.AIM)
	load_rack_preset("chinese_8ball")
	if table_builder != null:
		table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	_play_ui_match_start_fx()
	var t_name := str(EquipmentCatalog.get_table(clean_table).get("name", ""))
	hud.show_banner("◆ 同规则试台：%s · 熟悉台速与视角后可随时开赛" % t_name, Color(0.38, 0.94, 0.86), 3.0)
	_sync_mobile_and_input_state()


func enter_main_menu(keep_lan: bool = false) -> void:
	var was_lan_pvp := (app_mode == AppMode.LAN_PVP)
	var was_in_menu := (app_mode == AppMode.MENU)
	if was_lan_pvp and match_mode != null and (match_mode.stage == SeriesState.MatchStage.PLAYING or match_mode.stage == SeriesState.MatchStage.FRAME_RESULT):
		match_mode.abort_match("已离开房间")
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	best_shot_tracker.reset()
	_restore_session_prefs_if_saved(was_lan_pvp)
	active_rule_policy = SessionRulePolicy.for_free_play()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	_clear_post_shot_analysis_ui(true)
	if not keep_lan:
		_leave_lan_if_active(true)
	_reset_hot_hand_chain(true)
	voice.stop_voice()
	_reset_aim_idle_timer()
	app_mode = AppMode.MENU
	active_mode = free_play_mode
	game_mode = free_play_mode
	phase = PlayPhase.AIMING
	if music != null:
		music.set_lobby_mode(true)
	_sync_tour_coach_and_portrait()
	_sync_stroke_and_miscue_runtime()
	sand_table.clear_all()
	aim_assist.clear()
	hud.set_coach_guide(false)
	hud.set_hud_visible(false)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)

	# Show iconic 16-ball rack on live gently orbiting Xingpai table.
	if table_builder != null:
		table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
	current_state = free_play_mode.load_preset("chinese_8ball")
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	camera_rig.update_menu_orbit(0.016)
	table_builder.set_overhead_fixture_visible(camera_rig.global_position.y < 1.20)
	_refresh_menu_progression_ui()
	var prog_summary := progress_store.get_summary(_stages.size())
	prog_summary["master_count"] = progress_store.get_master_clear_count()
	var pve_summary := progress_store.get_pve_stats()
	pve_summary["tour_cleared_count"] = progress_store.get_tour_cleared_count()
	menu_ctrl.show_main_menu(
		prog_summary,
		pve_summary,
		progress_store.get_pvp_stats(),
		_build_ghost_summary_for_menu()
	)
	if menu_ctrl != null and music != null:
		menu_ctrl.set_lobby_track_info(music.get_current_track_info(), music.is_lobby_vocal_active())
	if not was_in_menu:
		_play_ui_back_fx()
	_sync_mobile_and_input_state()


func enter_free_play() -> void:
	CrashDiag.mark("ENTER_FREE_PLAY", "", true)
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	best_shot_tracker.reset()
	_restore_session_prefs_if_saved(false)
	active_rule_policy = SessionRulePolicy.for_free_play()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	_clear_post_shot_analysis_ui(true)
	_leave_lan_if_active(true)
	_reset_hot_hand_chain(true)
	voice.stop_voice()
	_reset_aim_idle_timer()
	app_mode = AppMode.FREE_PLAY
	active_mode = free_play_mode
	game_mode = free_play_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()
	_sync_stroke_and_miscue_runtime()
	sand_table.clear_all()
	menu_ctrl.hide_all()
	var caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.apply_capabilities(caps)

	camera_rig.set_mode(CameraRig.Mode.AIM)
	if table_builder != null:
		table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
	load_rack_preset("chinese_8ball")
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	_play_ui_match_start_fx()
	hud.show_banner("自由练球模式 — 下拉右侧力度条出杆" if is_mobile_mode else "自由练球模式 — 按住 Space 后拉松手击球", Color(0.45, 0.90, 1.0), 2.4)
	_sync_mobile_and_input_state()
	if is_vr_mode:
		_enforce_vr_2d_hidden()
		if vr_session != null:
			vr_session.snap_behind_cue_ball(_get_cue_pos(), aim_yaw)
		_notify_vr_banner("高清稳像 90Hz 模式 · 右摇杆瞄准 · 按住右扳机后拉松手出杆 · A键瞬移站位 · B键菜单", Color(0.45, 0.90, 1.0), 4.2)


func enter_pve_match(difficulty: String = "medium") -> void:
	start_custom_pve_match({
		"difficulty": difficulty,
		"race_to": 1,
		"alternate_break": true,
		"allow_top_down": true,
		"table_id": _get_personal_table_id(),
		"cue_id": _get_personal_cue_id(),
		"tip_id": _get_personal_tip_id(),
		"starter": MatchMode.Side.PLAYER,
	})


func start_tour_station(
	station_id: String,
	cue_id: String = "",
	tip_id: String = "",
	starter: int = MatchMode.Side.PLAYER
) -> bool:
	if not TourCatalog.is_valid_station_id(station_id):
		return false
	var st := TourCatalog.get_station(station_id)
	var saved_lo := progress_store.get_station_loadout(station_id)
	var eff_cue := cue_id
	if not EquipmentCatalog.is_valid_cue_id(eff_cue):
		eff_cue = str(saved_lo.get("cue_id", ""))
	if not EquipmentCatalog.is_valid_cue_id(eff_cue):
		eff_cue = _get_personal_cue_id()
	var eff_tip := tip_id
	if not EquipmentCatalog.is_valid_tip_id(eff_tip):
		eff_tip = str(saved_lo.get("tip_id", ""))
	if not EquipmentCatalog.is_valid_tip_id(eff_tip):
		eff_tip = _get_personal_tip_id()
	var table_id := str(st.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	var policy := SessionRulePolicy.for_tour_station(st)
	_last_pve_launch_config = {
		"mode_kind": "tour",
		"station_id": station_id,
		"table_id": table_id,
		"cue_id": eff_cue,
		"tip_id": eff_tip,
		"starter": starter,
	}
	return _start_pve_match_internal(
		str(st.get("difficulty", "medium")),
		starter,
		int(st.get("race_to", 1)),
		bool(st.get("alternate_break", true)),
		st,
		policy,
		table_id,
		eff_cue,
		eff_tip
	)


func start_custom_pve_match(cfg: Dictionary) -> bool:
	var diff := str(cfg.get("difficulty", "medium"))
	if not MatchMode.DIFFICULTIES.has(diff):
		diff = "medium"
	var race_to := clampi(int(cfg.get("race_to", 1)), 1, 5)
	var alt_break := bool(cfg.get("alternate_break", true))
	var allow_td := bool(cfg.get("allow_top_down", true))
	var starter := MatchMode.Side.AI if int(cfg.get("starter", MatchMode.Side.PLAYER)) == MatchMode.Side.AI else MatchMode.Side.PLAYER
	var req_table := str(cfg.get("table_id", ""))
	var table_id := req_table if EquipmentCatalog.is_valid_table_id(req_table) else _get_personal_table_id()
	var req_cue := str(cfg.get("cue_id", ""))
	var cue_id := req_cue if EquipmentCatalog.is_valid_cue_id(req_cue) else _get_personal_cue_id()
	var req_tip := str(cfg.get("tip_id", ""))
	var tip_id := req_tip if EquipmentCatalog.is_valid_tip_id(req_tip) else _get_personal_tip_id()
	var policy := SessionRulePolicy.for_custom_pve(table_id, allow_td)
	_last_pve_launch_config = {
		"mode_kind": "custom_pve",
		"difficulty": diff,
		"race_to": race_to,
		"alternate_break": alt_break,
		"allow_top_down": allow_td,
		"table_id": table_id,
		"cue_id": cue_id,
		"tip_id": tip_id,
		"starter": starter,
	}
	return _start_pve_match_internal(
		diff,
		starter,
		race_to,
		alt_break,
		{},
		policy,
		table_id,
		cue_id,
		tip_id
	)


func _on_pve_rematch_requested(difficulty: String) -> void:
	if not _last_pve_launch_config.is_empty() and difficulty == match_mode.difficulty:
		var kind := str(_last_pve_launch_config.get("mode_kind", ""))
		if kind == "tour":
			var sid := str(_last_pve_launch_config.get("station_id", ""))
			if TourCatalog.is_valid_station_id(sid):
				start_tour_station(
					sid,
					str(_last_pve_launch_config.get("cue_id", "")),
					str(_last_pve_launch_config.get("tip_id", "")),
					int(_last_pve_launch_config.get("starter", MatchMode.Side.PLAYER))
				)
				return
		elif kind == "custom_pve":
			start_custom_pve_match(_last_pve_launch_config)
			return
	enter_pve_match(difficulty)


func _start_pve_match_internal(
	difficulty: String,
	starter: int,
	race_to: int,
	alternate_break: bool,
	tour_station: Dictionary,
	policy: Dictionary,
	table_id: String,
	cue_id: String,
	tip_id: String
) -> bool:
	CrashDiag.mark("ENTER_PVE_MATCH", "%s race=%d st=%s" % [difficulty, race_to, str(tour_station.get("id", ""))], true)
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	best_shot_tracker.reset()
	_clear_post_shot_analysis_ui(true)
	_leave_lan_if_active(true)
	_backup_session_prefs_if_needed()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	shot_sandbox.invalidate_tokens()

	if table_id != _active_table_id or cue_id != _active_cue_id or tip_id != _active_tip_id:
		_apply_equipment_internal(table_id, cue_id, tip_id, false)

	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	voice.stop_voice()

	app_mode = AppMode.PVE_MATCH
	active_mode = match_mode
	game_mode = match_mode
	if music != null:
		music.set_lobby_mode(false)
	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}
	_pending_result_eval = {}
	_pending_match_over = false
	_pending_frame_over = false
	_pending_frame_result_info = {}
	_pending_rank_up_text = ""
	_last_match_result_snapshot = {}
	_bih_mandatory = false

	current_state = match_mode.start_match(
		difficulty,
		starter,
		race_to,
		alternate_break,
		tour_station,
		policy
	)
	if table_builder != null:
		if not match_mode.tour_station_id.is_empty():
			table_builder.apply_venue_theme(match_mode.tour_station_id)
		else:
			table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
	_sync_tour_coach_and_portrait()
	_reset_aim_idle_timer()
	_apply_rule_policy(match_mode.rule_policy)
	_play_ui_match_start_fx()
	match_mode.record_stroke_mode_used(_effective_realistic_stroke)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	aim_yaw = _compute_default_aim_yaw(current_state)
	preset_power = 7.8
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true
	var station_name := match_mode.tour_station_name
	if not station_name.is_empty():
		_last_shot_summary_text = "球房踢馆 · %s（抢%d）— %s开球" % [station_name, match_mode.race_to, "你先" if match_mode.current_turn == MatchMode.Side.PLAYER else "对手先"]
	else:
		_last_shot_summary_text = "陪练小妹对战 (%s) — %s开球" % [MatchMode.get_difficulty_display_name(match_mode.difficulty), "你先" if match_mode.current_turn == MatchMode.Side.PLAYER else "对手先"]

	menu_ctrl.hide_all()
	sand_table.clear_all()
	var caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	hud.set_match_hud_visible(true)
	hud.update_match_hud(match_mode.get_match_snapshot())
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.apply_capabilities(caps)
		mobile_ctrl.set_ai_turn_locked(match_mode.current_turn == MatchMode.Side.AI)
		mobile_ctrl.set_bih_cancel_allowed(true)

	if _is_tour_match():
		if opponent_portrait != null and opponent_portrait.is_portrait_visible():
			opponent_portrait.set_ai_turn_active(match_mode.current_turn == MatchMode.Side.AI)
		_play_tour_opponent_event("start", false, "taunt", 4.6)
	else:
		if coach_avatar != null and coach_avatar.is_effectively_enabled():
			coach_avatar.cancel_pve_action(true)
			coach_avatar.set_app_context("aiming")
			coach_avatar.trigger_reaction("talk")
		voice.play_pve_start(match_mode.difficulty)

	var pve_start_txt := ""
	if not station_name.is_empty():
		var race_tag := "单局决胜" if match_mode.race_to <= 1 else ("抢 %d 局" % match_mode.race_to)
		pve_start_txt = "◆ %s · %s · %s" % [station_name, race_tag, "你先开球！" if match_mode.current_turn == MatchMode.Side.PLAYER else "对手先开球"]
	else:
		pve_start_txt = "陪练小妹对战 (%s) · %s" % [MatchMode.get_difficulty_display_name(match_mode.difficulty), "你先开球！" if match_mode.current_turn == MatchMode.Side.PLAYER else "对手先开球"]

	if match_mode.current_turn == MatchMode.Side.AI:
		camera_rig.set_mode(CameraRig.Mode.ORBIT)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
		hud.show_banner(pve_start_txt, Color(0.98, 0.80, 0.28), 2.8)
		_begin_ai_turn()
	else:
		phase = PlayPhase.AIMING
		camera_rig.set_mode(CameraRig.Mode.AIM)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
		hud.show_banner(pve_start_txt, Color(0.98, 0.80, 0.28), 2.8)
		_refresh_hud()
		_sync_mobile_and_input_state()

	if is_vr_mode:
		_enforce_vr_2d_hidden()
		if vr_session != null:
			vr_session.snap_behind_cue_ball(_get_cue_pos(), aim_yaw)
		_notify_vr_banner(pve_start_txt, Color(0.98, 0.80, 0.28), 3.2)
	return true


func advance_match_frame() -> bool:
	if app_mode != AppMode.PVE_MATCH or match_mode.stage != SeriesState.MatchStage.FRAME_RESULT:
		return false
	if shot_sandbox.active:
		return false
	var next_state := match_mode.advance_frame()
	if next_state.is_empty():
		return false

	_cancel_active_actions()
	shot_sandbox.invalidate_tokens()
	_ai_turn_token = {}
	_ai_end_shot_token = {}
	_ai_end_shot_pending = false
	_ai_end_shot_timer = -1.0
	_pending_frame_over = false
	_pending_frame_result_info = {}
	_pending_match_over = false
	_critical_miss_record = {}
	_clear_post_shot_analysis_ui(true)
	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	voice.stop_voice()
	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}

	current_state = next_state.duplicate(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	_apply_rule_policy(active_rule_policy)

	aim_yaw = _compute_default_aim_yaw(current_state)
	preset_power = 7.8
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true

	menu_ctrl.hide_all()
	var caps := _build_effective_hud_capabilities()
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	hud.set_match_hud_visible(true)
	hud.update_match_hud(match_mode.get_match_snapshot())
	if mobile_ctrl != null:
		mobile_ctrl.apply_capabilities(caps)
		mobile_ctrl.set_bih_cancel_allowed(true)

	if _is_tour_match():
		_sync_tour_coach_and_portrait()
		if opponent_portrait != null and opponent_portrait.is_portrait_visible():
			opponent_portrait.set_ai_turn_active(match_mode.current_turn == MatchMode.Side.AI)
			opponent_portrait.set_expression("focus" if match_mode.current_turn == MatchMode.Side.AI else "idle", 0.0, false)
	elif coach_avatar != null:
		coach_avatar.cancel_pve_action(true)
		coach_avatar.set_app_context("aiming")

	if match_mode.current_turn == MatchMode.Side.AI:
		camera_rig.set_mode(CameraRig.Mode.ORBIT)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		hud.show_banner("第 %d 局开始 · 对手开球" % match_mode.frame_index, Color(1.0, 0.82, 0.32), 2.4)
		_begin_ai_turn()
	else:
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
		phase = PlayPhase.AIMING
		camera_rig.set_mode(CameraRig.Mode.AIM)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		hud.show_banner("第 %d 局开始 · 你来开球！" % match_mode.frame_index, Color(0.36, 0.96, 0.72), 2.4)

	table_builder.set_canopy_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	_refresh_hud()
	_sync_mobile_and_input_state()
	return true


# ---------------------------------------------------------------------------
# Ghost Challenge Mode ("Beat the Ghost"), Weakness Drills & Best-Shot Replay
# ---------------------------------------------------------------------------

func open_ghost_select_modal(initial_tab: int = -1) -> void:
	if ghost_select_modal == null:
		return
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()

	var tiers_list: Array = []
	var max_cert := 0
	for bc in GhostSelectModal.CERTIFIED_BALL_COUNTS:
		var st := progress_store.get_ghost_tier_stats(str(bc))
		var is_cert := bool(st.get("certified", false))
		if is_cert:
			max_cert = maxi(max_cert, bc)
		var item: Dictionary = {
			"ball_count": bc,
			"certified": is_cert,
			"cleared_tables": st.get("tables_cleared", []),
			"attempts": int(st.get("total_frames", 0)),
			"most_common_miss_ball": int(st.get("most_common_fail_ball", 0)),
		}
		if int(st.get("recent_10_count", 0)) > 0:
			item["recent_rate"] = float(st.get("recent_10_rate", 0.0))
		tiers_list.append(item)

	var daily_id := GhostLayoutGenerator.get_local_daily_id()
	var daily_spec := GhostLayoutGenerator.get_daily_spec(daily_id)
	var daily_rec := progress_store.get_daily_ghost_for_date(daily_id)
	var raw_status := str(daily_rec.get("first_try_status", "not_started"))
	var ui_status := "pending"
	match raw_status:
		"in_progress":
			ui_status = "in_progress"
		"completed":
			ui_status = "won" if bool(daily_rec.get("first_try_won", false)) else "lost"
		"abandoned":
			ui_status = "abandoned"
		_:
			ui_status = "pending"

	var daily_table_id := str(daily_spec.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	var daily_table_name := str(EquipmentCatalog.get_table(daily_table_id).get("name", "星牌标准赛台"))
	var best_attempts := int(daily_rec.get("best_attempts", 0))
	var best_score_str := "—"
	if best_attempts > 0:
		best_score_str = "%d:%d" % [
			int(daily_rec.get("best_frames_won", 0)),
			int(daily_rec.get("best_frames_lost", 0)),
		]

	var daily_data := {
		"daily_id": daily_id,
		"table_id": daily_table_id,
		"table_name": daily_table_name,
		"ball_count": int(daily_spec.get("ball_count", 5)),
		"race_to": int(daily_spec.get("race_to", 3)),
		"seed_version": str(daily_spec.get("layout_gen_version", GhostLayoutGenerator.LAYOUT_GEN_VERSION)),
		"first_status": ui_status,
		"first_player_frames": int(daily_rec.get("first_try_frames_won", 0)),
		"first_ghost_frames": int(daily_rec.get("first_try_frames_lost", 0)),
		"first_best_cleared": int(daily_rec.get("first_try_best_cleared", 0)),
		"streak_days": int(daily_rec.get("streak_days", 0)),
		"total_cleared_days": int(daily_rec.get("completed_days", 0)),
		"best_score": best_score_str,
		"best_cleared": int(daily_rec.get("best_cleared", 0)),
		"attempts": best_attempts,
	}

	var has_failed := (
		not _last_failed_ghost_layout.is_empty()
		and _last_failed_ghost_layout.get("state", {}) is Dictionary
		and not (_last_failed_ghost_layout.get("state", {}) as Dictionary).is_empty()
	)
	var failed_summary := ""
	var failed_bc := 5
	var failed_tid := _get_personal_table_id()
	if has_failed:
		failed_bc = int(_last_failed_ghost_layout.get("ball_count", 5))
		failed_tid = str(_last_failed_ghost_layout.get("table_id", failed_tid))
		var ft_name := str(EquipmentCatalog.get_table(failed_tid).get("name", ""))
		var f_ball := int(_last_failed_ghost_layout.get("failed_ball_idx", 0))
		if f_ball > 0:
			failed_summary = "上次断局：%s · %d 球幽灵（断在第 %d 球）" % [ft_name, failed_bc, f_ball]
		else:
			failed_summary = "上次断局：%s · %d 球幽灵（点击一键复盘原球阵）" % [ft_name, failed_bc]

	var modal_data := {
		"max_certified_balls": max_cert,
		"default_table_id": _get_personal_table_id(),
		"certified_tiers": tiers_list,
		"daily": daily_data,
		"has_last_failed_layout": has_failed,
		"last_failed_ball_count": failed_bc,
		"last_failed_table_id": failed_tid,
		"last_failed_summary": failed_summary,
	}
	ghost_select_modal.open_modal(modal_data, initial_tab)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func _on_ghost_certified_start_requested(cfg: Dictionary) -> void:
	if ghost_select_modal != null and ghost_select_modal.is_open():
		_suppress_modal_close_sfx = true
		ghost_select_modal.close_modal()
		_suppress_modal_close_sfx = false
	if pre_match_modal == null:
		return
	var bc := clampi(int(cfg.get("ball_count", 3)), GhostLayoutGenerator.MIN_BALL_COUNT, GhostLayoutGenerator.MAX_BALL_COUNT)
	var tid := str(cfg.get("table_id", _get_personal_table_id()))
	if not EquipmentCatalog.is_valid_table_id(tid):
		tid = EquipmentCatalog.DEFAULT_TABLE_ID
	var max_aim := str(cfg.get("max_aim_mode", "geometric_pro"))
	var pm_cfg := {
		"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED,
		"ball_count": bc,
		"table_id": tid,
		"cue_id": _get_personal_cue_id(),
		"tip_id": _get_personal_tip_id(),
		"race_to": 3,
		"max_aim_mode": max_aim,
	}
	pre_match_modal.open_for_ghost(pm_cfg)
	_sync_mobile_and_input_state()


func _on_ghost_daily_first_start_requested(daily_id: String, resume: bool) -> void:
	if ghost_select_modal != null and ghost_select_modal.is_open():
		_suppress_modal_close_sfx = true
		ghost_select_modal.close_modal()
		_suppress_modal_close_sfx = false
	var cid := daily_id.strip_edges()
	if cid.is_empty():
		cid = GhostLayoutGenerator.get_local_daily_id()
	var daily_rec := progress_store.get_daily_ghost_for_date(cid)
	var status := str(daily_rec.get("first_try_status", "not_started"))
	var snap_var: Variant = daily_rec.get("first_try_resume_snapshot", {})
	if resume and status == "in_progress" and snap_var is Dictionary and not (snap_var as Dictionary).is_empty():
		resume_daily_first_ghost(cid)
		return
	if status == "completed" or status == "abandoned" or bool(daily_rec.get("first_try_done", false)):
		hud.show_banner("今日首战已结算，请尝试冲刺今日最佳", Color(1.0, 0.78, 0.34), 2.4)
		return
	if pre_match_modal == null:
		return
	var spec := GhostLayoutGenerator.get_daily_spec(cid)
	var pm_cfg := {
		"sub_mode": GhostChallengeMode.GhostSubMode.DAILY_FIRST,
		"daily_id": cid,
		"ball_count": int(spec.get("ball_count", 5)),
		"table_id": str(spec.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID)),
		"cue_id": _get_personal_cue_id(),
		"tip_id": _get_personal_tip_id(),
		"race_to": int(spec.get("race_to", 3)),
		"allowed_aim_modes": spec.get("allowed_aim_modes", []),
	}
	pre_match_modal.open_for_ghost(pm_cfg)
	_sync_mobile_and_input_state()


func _on_ghost_daily_first_abandon_requested(daily_id: String) -> void:
	var cid := daily_id.strip_edges()
	if cid.is_empty():
		cid = GhostLayoutGenerator.get_local_daily_id()
	if progress_store.abandon_daily_first_attempt(cid):
		_refresh_menu_progression_ui()
		if hud != null:
			hud.show_banner("已放弃今日首战 · 可继续冲刺今日最佳", Color(1.0, 0.72, 0.36), 2.4)
	open_ghost_select_modal(1)


func _on_ghost_daily_best_start_requested(daily_id: String) -> void:
	if ghost_select_modal != null and ghost_select_modal.is_open():
		_suppress_modal_close_sfx = true
		ghost_select_modal.close_modal()
		_suppress_modal_close_sfx = false
	if pre_match_modal == null:
		return
	var cid := daily_id.strip_edges()
	if cid.is_empty():
		cid = GhostLayoutGenerator.get_local_daily_id()
	var spec := GhostLayoutGenerator.get_daily_spec(cid)
	var pm_cfg := {
		"sub_mode": GhostChallengeMode.GhostSubMode.DAILY_BEST,
		"daily_id": cid,
		"ball_count": int(spec.get("ball_count", 5)),
		"table_id": str(spec.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID)),
		"cue_id": _get_personal_cue_id(),
		"tip_id": _get_personal_tip_id(),
		"race_to": int(spec.get("race_to", 3)),
		"allowed_aim_modes": spec.get("allowed_aim_modes", []),
	}
	pre_match_modal.open_for_ghost(pm_cfg)
	_sync_mobile_and_input_state()


func _on_ghost_practice_start_requested(cfg: Dictionary) -> void:
	if ghost_select_modal != null and ghost_select_modal.is_open():
		_suppress_modal_close_sfx = true
		ghost_select_modal.close_modal()
		_suppress_modal_close_sfx = false
	var run_cfg := {
		"sub_mode": GhostChallengeMode.GhostSubMode.PRACTICE,
		"ball_count": clampi(int(cfg.get("ball_count", 4)), GhostLayoutGenerator.MIN_BALL_COUNT, GhostLayoutGenerator.MAX_BALL_COUNT),
		"table_id": str(cfg.get("table_id", _get_personal_table_id())),
		"cue_id": _get_personal_cue_id(),
		"tip_id": _get_personal_tip_id(),
		"race_to": 1,
	}
	if bool(cfg.get("use_last_failed", false)) and not _last_failed_ghost_layout.is_empty():
		var f_state: Variant = _last_failed_ghost_layout.get("state", {})
		if f_state is Dictionary and not (f_state as Dictionary).is_empty():
			run_cfg["custom_start_state"] = (f_state as Dictionary).duplicate(true)
			run_cfg["table_id"] = str(_last_failed_ghost_layout.get("table_id", run_cfg["table_id"]))
			run_cfg["ball_count"] = int(_last_failed_ghost_layout.get("ball_count", run_cfg["ball_count"]))
			run_cfg["custom_seed_str"] = str(_last_failed_ghost_layout.get("seed_str", ""))
	start_ghost_run(run_cfg)


func _on_ghost_retry_failed_in_practice_requested() -> void:
	_on_ghost_practice_start_requested({"use_last_failed": true})


func _on_ghost_rematch_requested() -> void:
	if not _last_ghost_launch_config.is_empty():
		var rem_cfg := _last_ghost_launch_config.duplicate(true)
		var sub := GhostChallengeMode.parse_sub_mode(rem_cfg.get("sub_mode", GhostChallengeMode.GhostSubMode.PRACTICE))
		if sub == GhostChallengeMode.GhostSubMode.DAILY_FIRST:
			rem_cfg["sub_mode"] = GhostChallengeMode.GhostSubMode.DAILY_BEST
		rem_cfg.erase("run_id")
		start_ghost_run(rem_cfg)
		return
	open_ghost_select_modal(0)


func start_ghost_run(cfg: Dictionary) -> bool:
	if sim_bridge == null or not sim_bridge.is_ready():
		return false
	var sub := GhostChallengeMode.parse_sub_mode(cfg.get("sub_mode", GhostChallengeMode.GhostSubMode.PRACTICE))
	var daily_id := str(cfg.get("daily_id", "")).strip_edges()
	var daily_spec: Dictionary = {}
	if sub == GhostChallengeMode.GhostSubMode.DAILY_FIRST or sub == GhostChallengeMode.GhostSubMode.DAILY_BEST:
		if daily_id.is_empty():
			daily_id = GhostLayoutGenerator.get_local_daily_id()
		daily_spec = GhostLayoutGenerator.get_daily_spec(daily_id)
		if sub == GhostChallengeMode.GhostSubMode.DAILY_FIRST:
			var existing := progress_store.get_daily_ghost_for_date(daily_id)
			var cur_status := str(existing.get("first_try_status", "not_started"))
			if cur_status == "completed" or cur_status == "abandoned" or bool(existing.get("first_try_done", false)):
				if hud != null:
					hud.show_banner("今日首战已结算，请挑战今日最佳", Color(1.0, 0.76, 0.32), 2.4)
				return false
			var snap_v: Variant = existing.get("first_try_resume_snapshot", {})
			if cur_status == "in_progress" and snap_v is Dictionary and not (snap_v as Dictionary).is_empty():
				return resume_daily_first_ghost(daily_id)

	CrashDiag.mark("ENTER_GHOST_CHALLENGE", "sub=%d" % sub, true)
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	_clear_post_shot_analysis_ui(true)
	_leave_lan_if_active(true)
	_backup_session_prefs_if_needed()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	best_shot_tracker.reset()
	shot_sandbox.invalidate_tokens()

	var req_table := str(daily_spec.get("table_id", cfg.get("table_id", _get_personal_table_id())))
	var table_id := req_table if EquipmentCatalog.is_valid_table_id(req_table) else EquipmentCatalog.DEFAULT_TABLE_ID
	var req_cue := str(cfg.get("cue_id", _get_personal_cue_id()))
	var cue_id := req_cue if EquipmentCatalog.is_valid_cue_id(req_cue) else EquipmentCatalog.DEFAULT_CUE_ID
	var req_tip := str(cfg.get("tip_id", _get_personal_tip_id()))
	var tip_id := req_tip if EquipmentCatalog.is_valid_tip_id(req_tip) else EquipmentCatalog.DEFAULT_TIP_ID

	if table_id != _active_table_id or cue_id != _active_cue_id or tip_id != _active_tip_id:
		_apply_equipment_internal(table_id, cue_id, tip_id, false)

	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	voice.stop_voice()

	var run_cfg := cfg.duplicate(true)
	run_cfg["sub_mode"] = sub
	run_cfg["table_id"] = table_id
	run_cfg["cue_id"] = cue_id
	run_cfg["tip_id"] = tip_id
	if not daily_spec.is_empty():
		run_cfg["daily_id"] = daily_id
		run_cfg["ball_count"] = int(daily_spec.get("ball_count", 5))
		run_cfg["race_to"] = int(daily_spec.get("race_to", 3))
		run_cfg["allowed_aim_modes"] = daily_spec.get("allowed_aim_modes", [])
	elif not run_cfg.has("race_to"):
		run_cfg["race_to"] = 1 if sub == GhostChallengeMode.GhostSubMode.PRACTICE else 3

	app_mode = AppMode.GHOST_CHALLENGE
	active_mode = ghost_mode
	game_mode = ghost_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()
	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}
	_pending_result_eval = {}
	_bih_mandatory = false

	current_state = ghost_mode.start_run(run_cfg, sim_bridge.get_table_geometry())
	_apply_rule_policy(ghost_mode.rule_policy)
	ghost_mode.record_session_aim_mode(aim_assist.get_mode_id())
	ghost_mode.record_stroke_mode_used(_effective_realistic_stroke)

	# Astra Contract 5: Immediately persist DAILY_FIRST before shot 1 to prevent quit-scumming.
	if ghost_mode.sub_mode == GhostChallengeMode.GhostSubMode.DAILY_FIRST:
		progress_store.begin_daily_first_attempt(
			ghost_mode.daily_id,
			daily_spec,
			ghost_mode.export_full_snapshot()
		)
		_refresh_menu_progression_ui()

	_last_ghost_launch_config = run_cfg.duplicate(true)
	_last_ghost_launch_config.erase("custom_start_state")

	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	var target_yaw: Variant = _compute_nearest_ghost_target_yaw(current_state)
	aim_yaw = float(target_yaw) if target_yaw != null else _compute_default_aim_yaw(current_state)
	preset_power = 3.6
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true
	_last_shot_summary_text = ghost_mode.get_status_label() + " · 首杆自由球可按 B 摆位"

	menu_ctrl.hide_all()
	sand_table.clear_all()
	var caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	hud.set_match_hud_visible(true)
	hud.update_ghost_hud(ghost_mode.get_ghost_snapshot())
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.set_ai_turn_locked(false)
		mobile_ctrl.set_bih_cancel_allowed(true)
		mobile_ctrl.apply_capabilities(caps)

	if coach_avatar != null:
		coach_avatar.cancel_pve_action(true)
		coach_avatar.set_app_context("aiming")
		coach_avatar.trigger_reaction("talk")

	phase = PlayPhase.AIMING
	if table_builder != null:
		table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	_play_ui_match_start_fx()

	var start_msg := "◆ %s · 仅首杆可摆自由球（B/摆球），连续清台击败幽灵！" % ghost_mode.get_status_label()
	hud.show_banner(start_msg, Color(0.38, 0.94, 0.80), 3.4)
	_refresh_hud()
	_sync_mobile_and_input_state()
	return true


func resume_daily_first_ghost(daily_id: String = "") -> bool:
	if sim_bridge == null or not sim_bridge.is_ready():
		return false
	var cid := daily_id.strip_edges()
	if cid.is_empty():
		cid = GhostLayoutGenerator.get_local_daily_id()
	var daily_rec := progress_store.get_daily_ghost_for_date(cid)
	if str(daily_rec.get("first_try_status", "not_started")) != "in_progress":
		return false
	var snap_var: Variant = daily_rec.get("first_try_resume_snapshot", {})
	if not (snap_var is Dictionary) or (snap_var as Dictionary).is_empty():
		return false
	var snap := snap_var as Dictionary
	if not (snap.get("current_state", {}) is Dictionary) or (snap.get("current_state", {}) as Dictionary).is_empty():
		return false

	CrashDiag.mark("RESUME_DAILY_GHOST", cid, true)
	_stop_best_shot_replay_silent()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	_clear_post_shot_analysis_ui(true)
	_leave_lan_if_active(true)
	_backup_session_prefs_if_needed()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	best_shot_tracker.reset()
	shot_sandbox.invalidate_tokens()
	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	voice.stop_voice()

	ghost_mode.restore_full_snapshot(snap)
	var locked_t := ghost_mode.table_id if EquipmentCatalog.is_valid_table_id(ghost_mode.table_id) else EquipmentCatalog.DEFAULT_TABLE_ID
	var locked_c := ghost_mode.cue_id if EquipmentCatalog.is_valid_cue_id(ghost_mode.cue_id) else EquipmentCatalog.DEFAULT_CUE_ID
	var locked_tp := ghost_mode.tip_id if EquipmentCatalog.is_valid_tip_id(ghost_mode.tip_id) else EquipmentCatalog.DEFAULT_TIP_ID
	if locked_t != _active_table_id or locked_c != _active_cue_id or locked_tp != _active_tip_id:
		_apply_equipment_internal(locked_t, locked_c, locked_tp, false)

	app_mode = AppMode.GHOST_CHALLENGE
	active_mode = ghost_mode
	game_mode = ghost_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()
	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}
	_pending_result_eval = {}
	_bih_mandatory = false

	_apply_rule_policy(ghost_mode.rule_policy)
	ghost_mode.record_session_aim_mode(aim_assist.get_mode_id())
	ghost_mode.record_stroke_mode_used(_effective_realistic_stroke)

	current_state = ghost_mode.current_state.duplicate(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	var target_yaw: Variant = _compute_nearest_ghost_target_yaw(current_state)
	aim_yaw = float(target_yaw) if target_yaw != null else _compute_default_aim_yaw(current_state)
	preset_power = 3.6
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true
	_last_shot_summary_text = ghost_mode.get_status_label()

	_last_ghost_launch_config = {
		"sub_mode": GhostChallengeMode.GhostSubMode.DAILY_BEST,
		"daily_id": ghost_mode.daily_id,
		"ball_count": ghost_mode.ball_count,
		"table_id": locked_t,
		"cue_id": locked_c,
		"tip_id": locked_tp,
		"race_to": ghost_mode.race_to,
	}

	menu_ctrl.hide_all()
	sand_table.clear_all()
	var caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.set_ai_turn_locked(false)
		mobile_ctrl.set_bih_cancel_allowed(true)
		mobile_ctrl.apply_capabilities(caps)

	if table_builder != null:
		table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	_play_ui_match_start_fx()

	if ghost_mode.stage == GhostChallengeMode.GhostStage.FRAME_RESULT:
		phase = PlayPhase.RESULT
		hud.set_match_hud_visible(false)
		_pending_ghost_frame_info = _build_ghost_frame_result_info(ghost_mode.last_shot_result)
		menu_ctrl.show_ghost_frame_result(_pending_ghost_frame_info)
	else:
		phase = PlayPhase.AIMING
		hud.set_match_hud_visible(true)
		hud.update_ghost_hud(ghost_mode.get_ghost_snapshot())
		hud.show_banner(
			"◆ 已续战今日幽灵首战 · 第 %d 局（你 %d:%d 幽灵）" % [ghost_mode.frame_index, ghost_mode.player_frames, ghost_mode.ghost_frames],
			Color(0.38, 0.94, 0.80),
			3.0
		)
	_refresh_hud()
	_sync_mobile_and_input_state()
	return true


func advance_ghost_frame() -> bool:
	if app_mode != AppMode.GHOST_CHALLENGE or ghost_mode.stage != GhostChallengeMode.GhostStage.FRAME_RESULT:
		return false
	if shot_sandbox.active or _best_shot_replay_active:
		return false
	var next_state := ghost_mode.advance_frame(sim_bridge.get_table_geometry())
	if next_state.is_empty():
		return false

	_cancel_active_actions()
	shot_sandbox.invalidate_tokens()
	_cleanup_ghost_state()
	_critical_miss_record = {}
	_clear_post_shot_analysis_ui(true)
	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	voice.stop_voice()
	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}

	current_state = next_state.duplicate(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	_apply_rule_policy(ghost_mode.rule_policy)
	ghost_mode.record_session_aim_mode(aim_assist.get_mode_id())
	ghost_mode.record_stroke_mode_used(_effective_realistic_stroke)

	if ghost_mode.sub_mode == GhostChallengeMode.GhostSubMode.DAILY_FIRST:
		progress_store.update_daily_first_progress(
			ghost_mode.daily_id,
			ghost_mode.player_frames,
			ghost_mode.ghost_frames,
			ghost_mode.best_cleared_in_run,
			ghost_mode.export_full_snapshot()
		)

	var target_yaw: Variant = _compute_nearest_ghost_target_yaw(current_state)
	aim_yaw = float(target_yaw) if target_yaw != null else _compute_default_aim_yaw(current_state)
	preset_power = 3.6
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true
	_last_shot_summary_text = ghost_mode.get_status_label()

	menu_ctrl.hide_all()
	var caps := _build_effective_hud_capabilities()
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	hud.set_match_hud_visible(true)
	hud.update_ghost_hud(ghost_mode.get_ghost_snapshot())
	if mobile_ctrl != null:
		mobile_ctrl.apply_capabilities(caps)
		mobile_ctrl.set_ai_turn_locked(false)
		mobile_ctrl.set_bih_cancel_allowed(true)

	phase = PlayPhase.AIMING
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_canopy_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	hud.show_banner("第 %d 局开始 · 首杆自由球可摆位！" % ghost_mode.frame_index, Color(0.36, 0.96, 0.72), 2.4)
	_refresh_hud()
	_sync_mobile_and_input_state()
	return true


func continue_ghost_practice_after_miss() -> bool:
	if app_mode != AppMode.GHOST_CHALLENGE or shot_sandbox.active or _best_shot_replay_active:
		return false
	if not ghost_mode.continue_after_miss_in_practice():
		return false

	_cancel_active_actions()
	_cleanup_ghost_state()
	current_state = ghost_mode.current_state.duplicate(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	var target_yaw: Variant = _compute_nearest_ghost_target_yaw(current_state)
	if target_yaw != null:
		aim_yaw = float(target_yaw)
	_update_cue_clearance()
	_preview_dirty = true

	menu_ctrl.hide_all()
	var caps := _build_effective_hud_capabilities()
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	hud.set_match_hud_visible(true)
	hud.update_ghost_hud(ghost_mode.get_ghost_snapshot())
	if mobile_ctrl != null:
		mobile_ctrl.apply_capabilities(caps)
		mobile_ctrl.set_ai_turn_locked(false)

	phase = PlayPhase.AIMING
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	hud.show_banner("继续打完残局（本次不计正式认证）", Color(0.42, 0.90, 1.0), 2.4)
	_refresh_hud()
	_sync_mobile_and_input_state()
	return true


func get_ghost_snapshot() -> Dictionary:
	if ghost_mode == null:
		return {}
	return ghost_mode.get_ghost_snapshot()


func _compute_nearest_ghost_target_yaw(state: Dictionary) -> Variant:
	var cue_pos := Vector2.ZERO
	var found_cue := false
	var ordinary_pts: Array[Vector2] = []
	var eight_pt: Variant = null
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
		elif bid == 8:
			eight_pt = pt
		elif bid > 0:
			ordinary_pts.append(pt)
	if not found_cue:
		return null
	var pool: Array[Vector2] = ordinary_pts
	if pool.is_empty() and eight_pt is Vector2:
		pool = [eight_pt as Vector2]
	if pool.is_empty():
		return null
	var best_pt := pool[0]
	var best_d2 := INF
	for pt in pool:
		var d2 := cue_pos.distance_squared_to(pt)
		if d2 > 1e-6 and d2 < best_d2:
			best_d2 = d2
			best_pt = pt
	if best_d2 == INF:
		return null
	var d := best_pt - cue_pos
	return atan2(d.y, d.x)


func _build_ghost_frame_result_info(g_res: Dictionary) -> Dictionary:
	var is_prac := (ghost_mode.sub_mode == GhostChallengeMode.GhostSubMode.PRACTICE)
	var rem_ids := ghost_mode.get_remaining_object_ids()
	var frame_won := bool(g_res.get("frame_won", ghost_mode.last_frame_won))
	var prac_finished := is_prac and (frame_won or rem_ids.is_empty())
	return {
		"player_won": prac_finished if is_prac else frame_won,
		"cleared": prac_finished if is_prac else frame_won,
		"is_practice": is_prac,
		"player_frames": ghost_mode.player_frames,
		"ghost_frames": ghost_mode.ghost_frames,
		"race_to": ghost_mode.race_to,
		"balls_cleared": ghost_mode.cleared_in_frame,
		"total_balls": ghost_mode.ball_count,
		"next_frame": ghost_mode.frame_index + 1,
		"miss_reason": str(g_res.get("banner_text", ghost_mode.last_frame_reason)),
		"has_critical_miss": not _critical_miss_record.is_empty(),
	}


func _settle_and_build_ghost_series_info() -> Dictionary:
	var prev_rank := RankSystem.compute_rank_summary(progress_store)
	var prev_tier := int(prev_rank.get("tier", 1))
	var prev_honors_map: Dictionary = {}
	for h_var in (prev_rank.get("honors", []) as Array):
		if h_var is Dictionary:
			var hd := h_var as Dictionary
			prev_honors_map[str(hd.get("id", ""))] = bool(hd.get("unlocked", false))

	var mode_str := GhostChallengeMode.get_sub_mode_name(ghost_mode.sub_mode)
	var unlock_text := ""
	var daily_summary_text := ""

	if ghost_mode.sub_mode == GhostChallengeMode.GhostSubMode.CERTIFIED:
		if ghost_mode.run_won and ghost_mode.is_certified_eligible():
			var recorded := progress_store.record_ghost_certified(
				"%s|cert_end" % ghost_mode.run_id,
				str(ghost_mode.ball_count),
				ghost_mode.table_id,
				ghost_mode.player_frames,
				ghost_mode.ghost_frames,
				ghost_mode.used_pro_none_all_run,
				ghost_mode.used_sight_or_harder_all_run,
				ghost_mode.used_realistic_stroke_all_run
			)
			if recorded:
				var t_name := str(EquipmentCatalog.get_table(ghost_mode.table_id).get("name", ""))
				unlock_text = "★ 已认证：%d 球幽灵 · %s（%d:%d）" % [
					ghost_mode.ball_count,
					t_name,
					ghost_mode.player_frames,
					ghost_mode.ghost_frames,
				]
	elif ghost_mode.sub_mode == GhostChallengeMode.GhostSubMode.DAILY_FIRST:
		progress_store.complete_daily_first_attempt(
			"%s|daily_end" % ghost_mode.run_id,
			ghost_mode.daily_id,
			ghost_mode.run_won,
			ghost_mode.best_cleared_in_run,
			ghost_mode.player_frames,
			ghost_mode.ghost_frames,
			ghost_mode.total_run_shots
		)
		var d_after := progress_store.get_daily_ghost_for_date(ghost_mode.daily_id)
		daily_summary_text = "今日首战已结算 · 首战连胜 %d 天 · 累计通关 %d 天" % [
			int(d_after.get("streak_days", 0)),
			int(d_after.get("completed_days", 0)),
		]
	elif ghost_mode.sub_mode == GhostChallengeMode.GhostSubMode.DAILY_BEST:
		progress_store.record_daily_best_attempt(
			ghost_mode.daily_id,
			ghost_mode.run_won,
			ghost_mode.best_cleared_in_run,
			ghost_mode.player_frames,
			ghost_mode.ghost_frames,
			ghost_mode.total_run_shots
		)
		var d_best := progress_store.get_daily_ghost_for_date(ghost_mode.daily_id)
		daily_summary_text = "今日最佳已更新 · 最高清球 %d/%d · 总挑战 %d 场" % [
			int(d_best.get("best_cleared", 0)),
			ghost_mode.ball_count,
			int(d_best.get("best_attempts", 0)),
		]

	var new_rank := RankSystem.compute_rank_summary(progress_store)
	var new_tier := int(new_rank.get("tier", 1))
	var rank_up_text := ""
	if new_tier > prev_tier:
		rank_up_text = "★ 段位晋升：L%d %s！" % [new_tier, str(new_rank.get("name", ""))]

	var new_honors: Array[String] = []
	for h_var in (new_rank.get("honors", []) as Array):
		if h_var is Dictionary:
			var hd := h_var as Dictionary
			var hid := str(hd.get("id", ""))
			if bool(hd.get("unlocked", false)) and not bool(prev_honors_map.get(hid, false)):
				new_honors.append(str(hd.get("title", "")))
	var honor_text := ("★ 解锁新荣誉：" + " · ".join(new_honors)) if not new_honors.is_empty() else ""

	if not unlock_text.is_empty() or not rank_up_text.is_empty() or not honor_text.is_empty():
		_play_ui_unlock_fx()

	_refresh_menu_progression_ui()

	var can_bs := best_shot_tracker.has_record() and not _is_best_shot_replay_blocked_by_lan()
	var bs_label := str(best_shot_tracker.get_record().get("callout_label", "")) if can_bs else ""
	var has_failed := not _last_failed_ghost_layout.is_empty()
	var miss_summary := ""
	if not ghost_mode.run_won and not ghost_mode.last_frame_reason.is_empty():
		miss_summary = ghost_mode.last_frame_reason

	return {
		"player_won": ghost_mode.run_won,
		"mode": mode_str,
		"ball_count": ghost_mode.ball_count,
		"player_frames": ghost_mode.player_frames,
		"ghost_frames": ghost_mode.ghost_frames,
		"race_to": ghost_mode.race_to,
		"best_frame_cleared": ghost_mode.best_cleared_in_run,
		"unlock_text": unlock_text,
		"rank_up_text": rank_up_text,
		"honor_text": honor_text,
		"daily_summary_text": daily_summary_text,
		"miss_summary": miss_summary,
		"can_replay_best_shot": can_bs,
		"best_shot_label": bs_label,
		"has_failed_layout": has_failed,
	}


func start_weakness_drill(archetype_id: String, _drill_cfg: Dictionary = {}) -> bool:
	if sim_bridge == null or not sim_bridge.is_ready():
		return false
	var norm_id := archetype_id.strip_edges()
	if norm_id == "side_spin_squirt":
		norm_id = "english_spin"
	if norm_id.is_empty():
		norm_id = "general"

	if app_mode != AppMode.FREE_PLAY or _is_warmup_free_play:
		enter_free_play()
	else:
		_stop_best_shot_replay_silent()
		_close_progression_modals()
		_abort_sandbox_if_active()
		_cancel_active_actions()
		_clear_post_shot_analysis_ui(true)
		_reset_hot_hand_chain(true)
		if music != null:
			music.set_lobby_mode(false)

	var drill := WeaknessDrillCatalog.build_drill_state(norm_id, sim_bridge.get_table_geometry())
	var balls_var: Variant = drill.get("balls", [])
	if not (balls_var is Array) or (balls_var as Array).is_empty():
		return false

	var drill_state := {"balls": (balls_var as Array).duplicate(true)}
	current_state = drill_state.duplicate(true)
	free_play_mode.current_state = current_state.duplicate(true)
	free_play_mode._sync_potted_ids(current_state)
	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}

	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	aim_yaw = float(drill.get("recommended_aim_yaw", _compute_default_aim_yaw(current_state)))
	tip_x = clampf(float(drill.get("recommended_tip_x", 0.0)), -MAX_TIP_RADIUS, MAX_TIP_RADIUS)
	tip_y = clampf(float(drill.get("recommended_tip_y", 0.0)), -MAX_TIP_RADIUS, MAX_TIP_RADIUS)
	user_elevation_deg = 3.0
	preset_power = 3.6
	_update_cue_clearance()
	_preview_dirty = true

	var d_title := str(drill.get("title", "专项球阵"))
	var d_tip := str(drill.get("coaching_tip", ""))
	_last_shot_summary_text = "弱点专项练 · %s" % d_title
	phase = PlayPhase.AIMING
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_canopy_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	hud.show_banner("◆ 弱点专项练 · %s：%s" % [d_title, d_tip], Color(0.38, 0.94, 0.86), 4.2)
	_refresh_hud()
	_sync_mobile_and_input_state()
	return true


# ---------------------------------------------------------------------------
# Cross-Frame Best-Shot Standalone Replay (Astra Contract 3: Zero Pollution)
# ---------------------------------------------------------------------------

func _consider_best_shot(summary: Dictionary, match_id: String, frame_idx: int, shot_idx: int) -> bool:
	if shot_sandbox.active or _best_shot_replay_active or _is_coach_demo_playback or replay_ctrl.is_replay:
		return false
	if not _last_shot_was_local_player or _last_pre_shot_state.is_empty() or _last_executed_shot.is_empty():
		return false
	if sim_bridge == null or not sim_bridge.is_ready():
		return false

	var callouts := _resolve_shot_callouts(summary)
	var best_kind := ""
	var best_title := ""
	var best_raw_pts := 0.0
	var best_weighted := -INF
	var valid_pots := 0
	for co in callouts:
		var k := str(co.get("kind", "")).strip_edges().to_lower()
		if k.is_empty() or k == "scratch":
			continue
		valid_pots += 1
		var pts := float(co.get("points", 0.0))
		var w := BestShotTracker.compute_weighted_score(k, pts)
		if w > best_weighted:
			best_weighted = w
			best_kind = k
			best_raw_pts = pts
			var meta := RankSystem.get_callout_meta(k)
			best_title = str(meta.get("title", co.get("title", k)))
	if best_kind.is_empty() or valid_pots <= 0:
		return false

	var label := "第%d局 · %s" % [maxi(1, frame_idx), best_title]
	return best_shot_tracker.consider_shot({
		"match_id": match_id,
		"frame_index": maxi(1, frame_idx),
		"shot_index": maxi(1, shot_idx),
		"pre_shot_state": _last_pre_shot_state,
		"executed_shot": _last_executed_shot,
		"physics_profile": sim_bridge.get_active_physics_profile(),
		"physics_revision": MatchPhysicsProfile.PHYSICS_REVISION,
		"callout_type": best_kind,
		"callout_label": label,
		"score": best_raw_pts,
		"table_id": _active_table_id,
		"cue_id": _active_cue_id,
		"tip_id": _active_tip_id,
		"is_foul": false,
		"scratched": false,
		"is_sandbox": false,
		"is_replay": false,
		"is_ai_shot": false,
		"is_legal_pot": true,
		"pots_count": valid_pots,
	})


func _is_best_shot_replay_blocked_by_lan() -> bool:
	if app_mode == AppMode.LAN_PVP:
		if lan_session != null and (
			lan_session.is_connected_to_peer()
			or lan_session.state == LanSession.State.IN_MATCH
			or lan_session.state == LanSession.State.LOBBY_CONNECTED
			or lan_session.state == LanSession.State.HOSTING_WAITING
		):
			return true
		if match_mode != null and not match_mode.match_over:
			return true
	return false


func is_best_shot_replay_active() -> bool:
	return _best_shot_replay_active


func get_best_shot_record() -> Dictionary:
	return best_shot_tracker.get_record()


func _apply_temporary_physics_profile_for_replay(profile: Dictionary) -> bool:
	if sim_bridge == null or not sim_bridge.is_ready() or profile.is_empty():
		return false
	var res := sim_bridge.apply_physics_profile(profile)
	if not bool(res.get("ok", false)):
		return false
	var geom: Dictionary = res.get("geometry", sim_bridge.get_table_geometry())
	var table_p: Dictionary = profile.get("table_profile", {})
	var cue_p: Dictionary = profile.get("cue_profile", {})
	var tip_p: Dictionary = profile.get("tip_profile", {})
	if table_builder != null and not table_p.is_empty():
		table_builder.apply_table_model(table_p, geom)
	if cue_visual != null and not cue_p.is_empty():
		cue_visual.apply_equipment(cue_p, tip_p)
	if aim_assist != null:
		aim_assist.clear()
		aim_assist.setup(sim_bridge.get_ball_radius(), geom.get("pockets", []))
	return true


func play_best_shot_replay() -> bool:
	if _best_shot_replay_active or shot_sandbox.active:
		return false
	if not best_shot_tracker.has_record():
		return false
	if _is_best_shot_replay_blocked_by_lan():
		return false
	if sim_bridge == null or not sim_bridge.is_ready():
		return false

	var rec := best_shot_tracker.get_record()
	var pre_state: Variant = rec.get("pre_shot_state", {})
	var exec_shot: Variant = rec.get("executed_shot", {})
	var rec_profile: Variant = rec.get("physics_profile", {})
	if not (pre_state is Dictionary) or (pre_state as Dictionary).is_empty():
		return false
	if not (exec_shot is Dictionary) or (exec_shot as Dictionary).is_empty():
		return false
	if not (rec_profile is Dictionary) or (rec_profile as Dictionary).is_empty():
		return false

	var return_modal_kind := "none"
	var return_modal_payload: Dictionary = {}
	if menu_ctrl != null:
		if menu_ctrl.is_ghost_series_result_visible():
			return_modal_kind = "ghost_series_result"
			return_modal_payload = _pending_ghost_series_info.duplicate(true)
		elif menu_ctrl.is_ghost_frame_result_visible():
			return_modal_kind = "ghost_frame_result"
			return_modal_payload = _pending_ghost_frame_info.duplicate(true)
		elif menu_ctrl.is_match_result_visible():
			return_modal_kind = "match_result"
			return_modal_payload = _last_match_result_snapshot.duplicate(true)
		elif menu_ctrl.is_frame_result_visible():
			return_modal_kind = "frame_result"
			return_modal_payload = _pending_frame_result_info.duplicate(true)

	var mode_snap: Dictionary = {}
	if active_mode != null and active_mode.has_method("export_full_snapshot"):
		mode_snap = active_mode.call("export_full_snapshot")

	_best_shot_replay_suspend = {
		"app_mode": app_mode,
		"mode_id": active_mode.get_mode_id() if active_mode != null else "free_play",
		"phase": phase,
		"current_state": current_state.duplicate(true),
		"mode_snapshot": mode_snap,
		"active_physics_profile": sim_bridge.get_active_physics_profile(),
		"equipment": get_active_equipment(),
		"active_rule_policy": active_rule_policy.duplicate(true),
		"aim_assist_mode": aim_assist.get_mode_id() if aim_assist != null else AimAssist.MODE_GEOMETRIC_PRO,
		"camera_mode": camera_rig.mode if camera_rig != null else CameraRig.Mode.AIM,
		"post_shot_policy": camera_rig.post_shot_policy if camera_rig != null else CameraRig.PostShotPolicy.SMART_OVERVIEW,
		"aim_yaw": aim_yaw,
		"preset_power": preset_power,
		"tip_x": tip_x,
		"tip_y": tip_y,
		"user_elevation_deg": user_elevation_deg,
		"match_hud_visible": hud.is_match_hud_visible() if hud != null else false,
		"hud_visible": hud._root.visible if (hud != null and hud._root != null) else false,
		"return_modal_kind": return_modal_kind,
		"return_modal_payload": return_modal_payload,
		"last_shot_summary_text": _last_shot_summary_text,
		"pending_shot_summary": _pending_shot_summary.duplicate(true),
		"last_shot_input": _last_shot_input.duplicate(true),
		"last_shot_analysis": last_shot_analysis.duplicate(true),
		"critical_miss_record": _critical_miss_record.duplicate(true),
		"last_contact_pos": _last_contact_pos,
		"has_last_contact_pos": _has_last_contact_pos,
	}

	_cancel_active_actions()
	_best_shot_replay_active = true
	_best_shot_replay_hold_timer = -1.0

	if not _apply_temporary_physics_profile_for_replay(rec_profile as Dictionary):
		stop_best_shot_replay()
		return false

	var replay_summary := sim_bridge.simulate_shot(pre_state as Dictionary, exec_shot as Dictionary)
	if replay_summary.is_empty() or replay_summary.has("error"):
		stop_best_shot_replay()
		return false

	if menu_ctrl != null:
		menu_ctrl.hide_all()
	if hud != null:
		hud.set_match_hud_visible(false)
		hud.set_hud_visible(false)
		hud.set_best_shot_replay_banner(true, str(rec.get("callout_label", "")))

	ball_manager.clear_drop_animations()
	ball_manager.apply_state(pre_state as Dictionary, false)
	_sync_ball_contact_ao()
	aim_assist.clear()

	var shot_dict := exec_shot as Dictionary
	var shot_yaw := float(shot_dict.get("aim_yaw", 0.0))
	var shot_speed := float(shot_dict.get("speed", 3.5))
	var shot_tx := float(shot_dict.get("tip_x", 0.0))
	var shot_ty := float(shot_dict.get("tip_y", 0.0))
	var cue_pos := _get_cue_pos()
	var focus_target := cue_pos + Vector3(cos(shot_yaw), 0.0, sin(shot_yaw)) * 0.90
	_last_contact_pos = focus_target
	_has_last_contact_pos = true

	audio.play_cue_strike(shot_speed, cue_pos)
	_emit_strike_chalk_vfx(cue_pos, shot_yaw, shot_speed, shot_tx, shot_ty)
	camera_rig.begin_shot(cue_pos, shot_yaw, focus_target)
	phase = PlayPhase.SIMULATING
	_playback_token = shot_sandbox.make_token()
	_begin_dramatic_playback(pre_state as Dictionary, true, false)
	replay_ctrl.start(replay_summary, true)
	_sync_mobile_and_input_state()
	return true


func stop_best_shot_replay() -> bool:
	if not _best_shot_replay_active:
		return false
	var snap := _best_shot_replay_suspend.duplicate(true)
	_best_shot_replay_suspend = {}
	_best_shot_replay_active = false
	_best_shot_replay_hold_timer = -1.0

	replay_ctrl.stop()
	if dramatic_cam != null:
		dramatic_cam.end_shot()
	audio.stop_rolling()
	if haptics != null:
		haptics.stop_rolling()
	camera_rig.end_shot()
	camera_rig.clear_dramatic_focus(true)
	if hud != null:
		hud.set_best_shot_replay_banner(false)

	var saved_profile: Variant = snap.get("active_physics_profile", {})
	var eq_var: Variant = snap.get("equipment", {})
	if saved_profile is Dictionary and not (saved_profile as Dictionary).is_empty():
		var prof := saved_profile as Dictionary
		var res := sim_bridge.apply_physics_profile(prof)
		var geom: Dictionary = res.get("geometry", sim_bridge.get_table_geometry())
		var table_p: Dictionary = prof.get("table_profile", {})
		var cue_p: Dictionary = prof.get("cue_profile", {})
		var tip_p: Dictionary = prof.get("tip_profile", {})
		if table_builder != null and not table_p.is_empty():
			table_builder.apply_table_model(table_p, geom)
		if cue_visual != null and not cue_p.is_empty():
			cue_visual.apply_equipment(cue_p, tip_p)
		if aim_assist != null:
			aim_assist.clear()
			aim_assist.setup(sim_bridge.get_ball_radius(), geom.get("pockets", []))
		if audio != null:
			audio.set_equipment_audio_profile(table_p.get("audio", {}), cue_p.get("audio", {}), tip_p.get("audio", {}))
		if haptics != null:
			haptics.set_equipment_haptics_profile(table_p.get("haptics", {}), cue_p.get("haptics", {}), tip_p.get("haptics", {}))
	if eq_var is Dictionary:
		var eq_d := eq_var as Dictionary
		_active_table_id = str(eq_d.get("table_id", _active_table_id))
		_active_cue_id = str(eq_d.get("cue_id", _active_cue_id))
		_active_tip_id = str(eq_d.get("tip_id", _active_tip_id))
		_active_profile_hash = str(eq_d.get("profile_hash", _active_profile_hash))

	app_mode = int(snap.get("app_mode", app_mode))
	var mode_id := str(snap.get("mode_id", ""))
	match mode_id:
		"challenge":
			active_mode = challenge_mode
			game_mode = challenge_mode
		"pve_match", "lan_pvp":
			active_mode = match_mode
			game_mode = match_mode
		"ghost_challenge":
			active_mode = ghost_mode
			game_mode = ghost_mode
		_:
			active_mode = free_play_mode
			game_mode = free_play_mode

	var mode_snap: Variant = snap.get("mode_snapshot", {})
	if mode_snap is Dictionary and active_mode != null and active_mode.has_method("restore_full_snapshot"):
		active_mode.call("restore_full_snapshot", mode_snap as Dictionary)

	var cs_v: Variant = snap.get("current_state", {})
	if cs_v is Dictionary and not (cs_v as Dictionary).is_empty():
		current_state = (cs_v as Dictionary).duplicate(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	var rp_v: Variant = snap.get("active_rule_policy", {})
	if rp_v is Dictionary and not (rp_v as Dictionary).is_empty():
		active_rule_policy = (rp_v as Dictionary).duplicate(true)
	_sync_stroke_and_miscue_runtime()
	if aim_assist != null:
		aim_assist.set_mode_id(str(snap.get("aim_assist_mode", AimAssist.MODE_GEOMETRIC_PRO)))
	if camera_rig != null:
		camera_rig.post_shot_policy = clampi(int(snap.get("post_shot_policy", camera_rig.post_shot_policy)), 0, 2)
		camera_rig.set_mode(clampi(int(snap.get("camera_mode", CameraRig.Mode.AIM)), 0, 2))

	aim_yaw = float(snap.get("aim_yaw", aim_yaw))
	preset_power = float(snap.get("preset_power", preset_power))
	tip_x = float(snap.get("tip_x", 0.0))
	tip_y = float(snap.get("tip_y", 0.0))
	user_elevation_deg = clampf(float(snap.get("user_elevation_deg", 3.0)), 3.0, 65.0)
	_update_cue_clearance()

	phase = int(snap.get("phase", PlayPhase.RESULT))
	_last_shot_summary_text = str(snap.get("last_shot_summary_text", _last_shot_summary_text))
	var pss_v: Variant = snap.get("pending_shot_summary", {})
	_pending_shot_summary = (pss_v as Dictionary).duplicate(true) if pss_v is Dictionary else {}
	var lsi_v: Variant = snap.get("last_shot_input", {})
	_last_shot_input = (lsi_v as Dictionary).duplicate(true) if lsi_v is Dictionary else {}
	var lsa_v: Variant = snap.get("last_shot_analysis", {})
	last_shot_analysis = (lsa_v as Dictionary).duplicate(true) if lsa_v is Dictionary else {}
	var cmr_v: Variant = snap.get("critical_miss_record", {})
	_critical_miss_record = (cmr_v as Dictionary).duplicate(true) if cmr_v is Dictionary else {}
	var lcp_v: Variant = snap.get("last_contact_pos", Vector3.ZERO)
	if lcp_v is Vector3:
		_last_contact_pos = lcp_v as Vector3
	_has_last_contact_pos = bool(snap.get("has_last_contact_pos", false))

	if hud != null:
		hud.set_hud_visible(bool(snap.get("hud_visible", false)))
		hud.set_match_hud_visible(bool(snap.get("match_hud_visible", false)))

	var ret_kind := str(snap.get("return_modal_kind", "none"))
	var ret_payload_v: Variant = snap.get("return_modal_payload", {})
	var ret_payload: Dictionary = (ret_payload_v as Dictionary).duplicate(true) if ret_payload_v is Dictionary else {}
	if menu_ctrl != null:
		match ret_kind:
			"ghost_series_result":
				_pending_ghost_series_info = ret_payload
				menu_ctrl.show_ghost_series_result(ret_payload)
			"ghost_frame_result":
				_pending_ghost_frame_info = ret_payload
				menu_ctrl.show_ghost_frame_result(ret_payload)
			"match_result":
				_last_match_result_snapshot = ret_payload
				menu_ctrl.show_match_result(ret_payload, progress_store.get_pve_stats())
			"frame_result":
				_pending_frame_result_info = ret_payload
				menu_ctrl.show_frame_result_modal(ret_payload)

	_preview_dirty = true
	_hud_dirty = true
	_sync_tour_coach_and_portrait()
	_sync_mobile_and_input_state()
	return true


func _stop_best_shot_replay_silent() -> void:
	if _best_shot_replay_active:
		stop_best_shot_replay()
		if menu_ctrl != null:
			menu_ctrl.hide_all()


# ---------------------------------------------------------------------------
# Neon Rush 90s Arcade Mode ("霓虹极速清台 90s")
# ---------------------------------------------------------------------------

func enter_neon_rush(seed: int = 0) -> void:
	if sim_bridge == null or not sim_bridge.is_ready():
		return
	CrashDiag.mark("ENTER_NEON_RUSH", "seed=%d" % seed, true)
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	best_shot_tracker.reset()
	_clear_post_shot_analysis_ui(true)
	_leave_lan_if_active(true)
	_backup_session_prefs_if_needed()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	shot_sandbox.invalidate_tokens()
	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	voice.stop_voice()

	app_mode = AppMode.NEON_RUSH
	active_mode = neon_rush_mode
	game_mode = neon_rush_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()

	if table_builder != null:
		table_builder.apply_venue_theme("tour_3")

	var rush_policy := SessionRulePolicy.for_neon_rush(_active_table_id)
	_apply_rule_policy(rush_policy)

	var geom := sim_bridge.get_table_geometry()
	var start_info := neon_rush_mode.start_run(seed, geom, _active_table_id)
	var state_var: Variant = start_info.get("state", neon_rush_mode.current_state)
	current_state = (state_var as Dictionary).duplicate(true) if state_var is Dictionary else neon_rush_mode.current_state.duplicate(true)
	_neon_rush_best_score = int(progress_store.get_neon_rush_stats().get("best_score", 0))
	_neon_rush_result_shown = false

	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}
	_pending_result_eval = {}
	_bih_mandatory = false

	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	var target_yaw: Variant = _compute_nearest_object_ball_yaw(current_state)
	aim_yaw = float(target_yaw) if target_yaw != null else _compute_default_aim_yaw(current_state)
	preset_power = 3.8
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true
	_last_shot_summary_text = neon_rush_mode.get_status_label()

	menu_ctrl.hide_all()
	sand_table.clear_all()
	var caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	hud.set_match_hud_visible(false)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.set_ai_turn_locked(false)
		mobile_ctrl.set_bih_cancel_allowed(true)
		mobile_ctrl.apply_capabilities(caps)

	if neon_rush_hud != null:
		neon_rush_hud.set_rush_active(true)
		_push_neon_rush_hud_state(false)

	phase = PlayPhase.AIMING
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	if table_builder != null:
		table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	_play_ui_match_start_fx()
	if hud != null and hud.has_method("hide_banner"):
		hud.hide_banner()
	_refresh_hud()
	_sync_mobile_and_input_state()


func _push_neon_rush_hud_state(balls_moving: bool) -> void:
	if neon_rush_hud == null or neon_rush_mode == null:
		return
	var hs := neon_rush_mode.get_hud_state()
	neon_rush_hud.update_rush_state({
		"time_left": float(hs.get("time_left", neon_rush_mode.time_left)),
		"score": int(hs.get("score", neon_rush_mode.score)),
		"multiplier": float(hs.get("multiplier", 1.0)),
		"streak": int(hs.get("streak", neon_rush_mode.streak)),
		"rack_index": int(hs.get("rack_index", neon_rush_mode.rack_index)),
		"balls_left": int(hs.get("remaining_balls", 0)),
		"overdrive": bool(hs.get("is_overdrive", neon_rush_mode.is_overdrive)),
		"balls_moving": balls_moving,
		"best_score": maxi(_neon_rush_best_score, neon_rush_mode.score),
	})


func _complete_neon_rush_run() -> void:
	if _neon_rush_result_shown or neon_rush_mode == null:
		return
	_neon_rush_result_shown = true
	_cancel_active_actions()
	phase = PlayPhase.RESULT
	aim_assist.clear()
	var summary := neon_rush_mode.get_result_summary()
	var rec_res := progress_store.record_neon_rush_result(summary)
	var stats_d: Dictionary = rec_res.get("stats", progress_store.get_neon_rush_stats())
	_neon_rush_best_score = int(stats_d.get("best_score", _neon_rush_best_score))
	var hud_summary := {
		"score": int(summary.get("score", 0)),
		"grade": str(summary.get("rank", "C")),
		"pots": int(summary.get("pots", 0)),
		"racks_cleared": int(summary.get("racks_cleared", 0)),
		"best_streak": int(summary.get("best_streak", summary.get("max_streak", 0))),
		"is_new_best": bool(rec_res.get("is_new_best_score", false)),
		"best_score": _neon_rush_best_score,
		"duration_played": float(summary.get("elapsed_aiming_sec", 0.0)) + float(summary.get("elapsed_moving_sec", 0.0)),
	}
	_push_neon_rush_hud_state(false)
	if neon_rush_hud != null:
		neon_rush_hud.show_rush_result(hud_summary)
	_play_ui_unlock_fx()
	if haptics != null:
		haptics.pulse_ui_confirm()
	_sync_mobile_and_input_state()


func _handle_neon_rush_shot_finished(summary: Dictionary) -> void:
	var nr_final_state: Dictionary = summary.get("final_state", {})
	if nr_final_state.is_empty():
		nr_final_state = _last_simulated_final_state()
	if nr_final_state.is_empty():
		nr_final_state = current_state
	var nr_balls_var: Variant = nr_final_state.get("balls", [])
	var nr_final_balls: Array = nr_balls_var as Array if nr_balls_var is Array else []
	var nr_callout_info := {
		"callouts": _shot_callouts.duplicate(true),
		"shot_input": _last_shot_input.duplicate(true),
	}
	var nr_res := neon_rush_mode.evaluate_shot(summary, nr_final_balls, nr_callout_info)
	var res_state_var: Variant = nr_res.get("state", neon_rush_mode.current_state)
	current_state = (res_state_var as Dictionary).duplicate(true) if res_state_var is Dictionary else neon_rush_mode.current_state.duplicate(true)
	var next_rack_balls_var: Variant = nr_res.get("next_rack_balls", [])
	var next_rack_balls: Array = next_rack_balls_var as Array if next_rack_balls_var is Array else []
	if not next_rack_balls.is_empty():
		current_state = {"balls": next_rack_balls.duplicate(true)}
		neon_rush_mode.current_state = current_state.duplicate(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_build_shot_summary_text(summary)

	var nr_foul := bool(nr_res.get("foul", false))
	var nr_pots := int(nr_res.get("pot_count", 0))
	var nr_rack_cleared := bool(nr_res.get("rack_cleared", false))
	if nr_foul or nr_pots <= 0 or bool(nr_res.get("scratched", false)):
		_reset_hot_hand_chain(false)

	var nr_time_delta := float(nr_res.get("time_delta", 0.0))
	if not is_zero_approx(nr_time_delta):
		var delta_reason := ""
		if nr_rack_cleared:
			delta_reason = "清台狂潮"
		elif nr_foul:
			delta_reason = "犯规"
		elif bool(nr_res.get("is_trick_shot", false)):
			delta_reason = "神球加时"
		elif nr_pots > 0:
			delta_reason = "进球"
		if neon_rush_hud != null:
			neon_rush_hud.show_time_delta(nr_time_delta, delta_reason)
		if nr_time_delta > 0.0 and audio != null:
			audio.play_rush_bonus()

	var nr_caps := _build_effective_hud_capabilities()
	hud.apply_capabilities(nr_caps)
	if mobile_ctrl != null:
		mobile_ctrl.apply_capabilities(nr_caps)
	_push_neon_rush_hud_state(false)

	if bool(nr_res.get("run_over", false)) or not neon_rush_mode.is_active():
		_complete_neon_rush_run()
		return

	camera_rig.end_shot()
	user_elevation_deg = 3.0
	var next_yaw_nr: Variant = _compute_nearest_object_ball_yaw(current_state)
	if next_yaw_nr != null:
		aim_yaw = float(next_yaw_nr)
	if nr_foul and neon_rush_mode.bih_available:
		_update_cue_clearance()
		if not is_vr_mode and _is_top_down_allowed():
			camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)
			if table_builder != null:
				table_builder.set_overhead_fixture_visible(false)
		_enter_ball_in_hand(false, true)
	else:
		phase = PlayPhase.AIMING
		_reset_aim_idle_timer()
		if nr_rack_cleared:
			camera_rig.set_mode(CameraRig.Mode.AIM)
			camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
			if table_builder != null:
				table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
		_update_cue_clearance()
		_preview_dirty = true
		_refresh_hud()


func open_stage_select() -> void:
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	best_shot_tracker.reset()
	_restore_session_prefs_if_saved(false)
	active_rule_policy = SessionRulePolicy.for_free_play()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	_clear_post_shot_analysis_ui(true)
	_leave_lan_if_active(true)
	_reset_hot_hand_chain(true)
	voice.stop_voice()
	_reset_aim_idle_timer()
	app_mode = AppMode.MENU
	if music != null:
		music.set_lobby_mode(true)
	_sync_tour_coach_and_portrait()
	sand_table.clear_all()
	aim_assist.clear()
	hud.set_coach_guide(false)
	hud.set_hud_visible(false)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
	menu_ctrl.show_stage_select(_stages, progress_store)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func start_challenge_stage(stage_idx: int, show_sand_table: bool = true, mastery_trial: bool = false) -> void:
	if _stages.is_empty():
		return
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	best_shot_tracker.reset()
	_clear_post_shot_analysis_ui(true)
	_leave_lan_if_active(true)
	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	_current_stage_idx = clampi(stage_idx, 0, _stages.size() - 1)
	var stage: Dictionary = _stages[_current_stage_idx]
	CrashDiag.mark("ENTER_STAGE", "%s brief=%s master=%s" % [str(stage.get("id", "")), str(show_sand_table), str(mastery_trial)], true)

	_backup_session_prefs_if_needed()
	_save_and_lock_challenge_equipment()

	app_mode = AppMode.CHALLENGE
	active_mode = challenge_mode
	game_mode = challenge_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()
	challenge_mode.set_mastery_trial(mastery_trial)
	var acad_policy := SessionRulePolicy.for_academy(mastery_trial)
	_apply_rule_policy(acad_policy, AimAssist.MODE_GEOMETRIC_PRO if mastery_trial else AimAssist.MODE_PHYSICS_LAB)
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

	var ch_caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(ch_caps)
	hud.update_task_card(_get_challenge_task_card_info())
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.apply_capabilities(ch_caps)
	_last_shot_summary_text = "准备挑战：%s %s" % [str(stage.get("id", "")), str(stage.get("title", ""))]

	sand_table.configure_stage(challenge_mode.get_sand_table_markers(), show_sand_table)
	aim_assist.clear()

	if show_sand_table:
		phase = PlayPhase.SAND_TABLE_BRIEF
		hud.set_hud_visible(false)
		if table_builder != null:
			table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
		camera_rig.update_sand_table(0.016, true)
		table_builder.set_overhead_fixture_visible(camera_rig.global_position.y < 1.20)
		menu_ctrl.show_sand_table_brief(stage, challenge_mode.get_best_stars(), mastery_trial)
		CrashDiag.mark("PLAY_BRIEFING", str(stage.get("id", "")))
		voice.play_stage_briefing(str(stage.get("id", "")))
		if coach_avatar != null:
			coach_avatar.set_app_context("briefing")
			coach_avatar.trigger_reaction("talk")
		_sync_mobile_and_input_state()
	else:
		voice.stop_voice()
		menu_ctrl.hide_all()
		phase = PlayPhase.AIMING
		hud.set_hud_visible(true)
		if table_builder != null:
			table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
		camera_rig.set_mode(CameraRig.Mode.AIM)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
		_refresh_hud()
		if is_vr_mode:
			_enforce_vr_2d_hidden()
			if vr_session != null:
				vr_session.snap_behind_cue_ball(_get_cue_pos(), aim_yaw)
			_notify_vr_banner("单球学院：%s %s" % [str(stage.get("id", "")), str(stage.get("title", ""))], Color(0.42, 0.88, 1.0), 3.0)


func start_coach_guided() -> void:
	if _stages.is_empty():
		return
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_clear_post_shot_analysis_ui(true)
	_reset_hot_hand_chain(true)
	voice.stop_voice()
	_reset_aim_idle_timer()
	var stage: Dictionary = _stages[_current_stage_idx]
	CrashDiag.mark("START_COACH_GUIDED", str(stage.get("id", "")))
	_save_and_lock_challenge_equipment()
	app_mode = AppMode.CHALLENGE
	active_mode = challenge_mode
	game_mode = challenge_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()
	current_state = challenge_mode.start_stage(stage, false)
	challenge_mode.set_guided_mode(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_apply_stage_start_aim(stage)

	menu_ctrl.hide_all()
	sand_table.configure_stage(challenge_mode.get_sand_table_markers(), false)
	var ch_caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(ch_caps)
	hud.update_task_card(_get_challenge_task_card_info())
	hud.set_hud_visible(true)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.apply_capabilities(ch_caps)
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)

	_begin_coach_demo_step(0)
	_play_ui_match_start_fx()
	_sync_mobile_and_input_state()


func start_challenge_solo() -> void:
	if _stages.is_empty():
		return
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_clear_post_shot_analysis_ui(true)
	voice.stop_voice()
	_reset_aim_idle_timer()
	var stage: Dictionary = _stages[_current_stage_idx]
	CrashDiag.mark("START_CHALLENGE_SOLO", str(stage.get("id", "")))
	app_mode = AppMode.CHALLENGE
	active_mode = challenge_mode
	game_mode = challenge_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()
	challenge_mode.set_guided_mode(false)
	_apply_stage_start_aim(stage)
	_update_cue_clearance()
	_preview_dirty = true

	menu_ctrl.hide_all()
	sand_table.set_briefing_active(false)
	var ch_caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(ch_caps)
	hud.update_task_card(_get_challenge_task_card_info())
	hud.set_hud_visible(true)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.apply_capabilities(ch_caps)
	phase = PlayPhase.AIMING
	camera_rig.set_mode(CameraRig.Mode.AIM)
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	table_builder.set_overhead_fixture_visible(camera_rig.global_position.y < 1.20)
	_play_ui_match_start_fx()
	hud.show_banner("独立实战：下拉右侧力度条出杆" if is_mobile_mode else "独立实战：瞄准后按住 Space 后拉松手击球", Color(0.45, 0.94, 0.72), 2.0)
	_refresh_hud()


func retry_challenge_stage() -> void:
	if _stages.is_empty() or app_mode != AppMode.CHALLENGE:
		return
	var keep_guided := challenge_mode.guided_mode
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_clear_post_shot_analysis_ui(true)
	_reset_hot_hand_chain(true)
	voice.stop_voice()
	_reset_aim_idle_timer()
	var stage: Dictionary = _stages[_current_stage_idx]
	CrashDiag.mark("RETRY_STAGE", str(stage.get("id", "")))
	current_state = challenge_mode.reset_stage(keep_guided)
	challenge_mode.set_guided_mode(keep_guided)
	if challenge_mode.mastery_trial:
		aim_assist.set_mode_id(AimAssist.MODE_GEOMETRIC_PRO)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_apply_stage_start_aim(stage)
	_update_cue_clearance()
	_preview_dirty = true
	_pending_result_eval = {}

	menu_ctrl.hide_all()
	sand_table.configure_stage(challenge_mode.get_sand_table_markers(), false)
	var ch_caps := _build_effective_hud_capabilities()
	hud.apply_capabilities(ch_caps)
	hud.update_task_card(_get_challenge_task_card_info())
	hud.set_hud_visible(true)
	if mobile_ctrl != null:
		mobile_ctrl.apply_capabilities(ch_caps)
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
	_demo_token = shot_sandbox.make_token()
	phase = PlayPhase.COACH_DEMO_PREP
	hud.update_task_card(_get_challenge_task_card_info())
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
	_playback_token = shot_sandbox.make_token()
	if dramatic_cam != null:
		dramatic_cam.end_shot()
	camera_rig.clear_dramatic_focus(true)
	replay_ctrl.set_dramatic_scale(1.0)
	replay_ctrl.start(summary, false)


func _finish_coach_demo_to_player() -> void:
	_demo_active = false
	_is_coach_demo_playback = false
	camera_rig.end_shot()
	audio.stop_rolling()
	if haptics != null:
		haptics.stop_rolling()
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
	hud.update_task_card(_get_challenge_task_card_info())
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
			var ctx := float(cshot.get("tip_x", 0.0))
			var cty := float(cshot.get("tip_y", 0.0))
			var cspd := float(cshot.get("speed", 3.0))
			hud.set_coach_guide(true, ctx, cty, cspd)
			if mobile_ctrl != null:
				mobile_ctrl.set_coach_guide(true, ctx, cty, cspd)
			return
	hud.set_coach_guide(false)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)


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
	_set_peek_crouch(false)
	replay_ctrl.stop()
	if dramatic_cam != null:
		dramatic_cam.end_shot()
	audio.stop_rolling()
	if haptics != null:
		haptics.stop_rolling()
		haptics.stop_power_bow_hold()
	camera_rig.end_shot()
	camera_rig.clear_dramatic_focus(true)
	_demo_active = false
	_is_coach_demo_playback = false
	_demo_prep_timer = 0.0
	_demo_wait_timer = 0.0
	_settle_timer = 0.0
	_settle_token = {}
	_playback_token = {}
	_demo_token = {}
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()
	_hide_ball_in_hand_visuals()


# ---------------------------------------------------------------------------
# Free-Play Rack Presets & Core Shot Lifecycle
# ---------------------------------------------------------------------------

func load_rack_preset(preset_name: String) -> void:
	_abort_sandbox_if_active()
	_set_peek_crouch(false)
	_clear_post_shot_analysis_ui(true)
	replay_ctrl.stop()
	replay_ctrl.duration = 0.0
	audio.stop_rolling()
	if haptics != null:
		haptics.stop_rolling()
	camera_rig.end_shot()
	_reset_hot_hand_chain(true)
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
	_hide_ball_in_hand_visuals()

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


func _begin_ai_turn() -> void:
	if app_mode != AppMode.PVE_MATCH or match_mode.stage != SeriesState.MatchStage.PLAYING:
		return
	_set_peek_crouch(false)
	if _error_review_active:
		_error_review_active = false
		aim_assist.clear_error_comparison()
	phase = PlayPhase.AI_THINKING
	_ai_turn_token = shot_sandbox.make_token()
	_ai_think_elapsed = 0.0
	_ai_aim_elapsed = 0.0
	_ai_strike_elapsed = 0.0
	_ai_plan = {}
	_ai_elevation_deg = 3.0
	_ai_cue_power_ratio = 0.0
	_lmb_dragging = false
	_reset_aim_idle_timer()
	aim_assist.clear()
	_set_aim_stub_hint_all("")
	_hide_ball_in_hand_visuals()
	if input_router != null:
		input_router.reset_transient_state()
	if mobile_ctrl != null:
		mobile_ctrl.set_ai_turn_locked(true)
	_refresh_post_shot_ui_state()
	if opponent_portrait != null and opponent_portrait.is_portrait_visible():
		opponent_portrait.set_ai_turn_active(true)
	var ai_snap := match_mode.get_match_snapshot()
	if not match_mode.tour_station_id.is_empty():
		ai_snap["tour_station_id"] = match_mode.tour_station_id
	var opp_style := OpponentCatalog.get_ai_style_for_station(match_mode.tour_station_id) if not match_mode.tour_station_id.is_empty() else {}
	hud.update_match_hud(ai_snap, "%s思考中…" % _get_pve_opponent_short_name())
	ai_player.begin_think(
		sim_bridge,
		current_state,
		ai_snap,
		match_mode.difficulty,
		match_mode.ai_style_profile,
		opp_style
	)
	_refresh_hud()


func trigger_shot(custom_speed: float = -1.0, from_ai: bool = false) -> Dictionary:
	if not sim_bridge.is_ready() or current_state.is_empty():
		return {}
	if _best_shot_replay_active:
		return {}
	if phase == PlayPhase.SIMULATING or phase == PlayPhase.COACH_DEMO_PREP or phase == PlayPhase.COACH_DEMO_WAIT or phase == PlayPhase.SAND_TABLE_BRIEF or phase == PlayPhase.RESULT:
		return {}
	if _is_ai_turn_phase() and not from_ai:
		return {}
	if not shot_sandbox.active and (app_mode == AppMode.PVE_MATCH or app_mode == AppMode.LAN_PVP):
		if match_mode.stage != SeriesState.MatchStage.PLAYING:
			return {}
	if not shot_sandbox.active and app_mode == AppMode.GHOST_CHALLENGE:
		if ghost_mode.stage != GhostChallengeMode.GhostStage.PLAYING:
			return {}
	if not shot_sandbox.active and app_mode == AppMode.NEON_RUSH:
		if not neon_rush_mode.is_active():
			return {}
	if app_mode == AppMode.LAN_PVP and not shot_sandbox.active:
		return _trigger_lan_pvp_shot(custom_speed, from_ai)
	if phase == PlayPhase.SETTLING:
		_finish_settling()

	_set_peek_crouch(false)
	if _error_review_active:
		_error_review_active = false
		aim_assist.clear_error_comparison()
		_refresh_post_shot_ui_state()

	var speed := preset_power if custom_speed < 0.0 else clampf(custom_speed, MIN_POWER, MAX_POWER)
	CrashDiag.mark("TRIGGER_SHOT_START", "spd=%.2f yaw=%.3f tx=%.2f ty=%.2f ai=%s sb=%s" % [speed, aim_yaw, tip_x, tip_y, str(from_ai), str(shot_sandbox.active)], true)
	_update_cue_clearance()
	var stroke_res: Dictionary = {}
	if not from_ai and input_router != null:
		stroke_res = input_router.consume_last_stroke_result()
	var intended_shot := build_shot_input(speed)
	if from_ai:
		intended_shot["elevation_deg"] = _ai_elevation_deg
	var shot_input := intended_shot.duplicate(true)
	var apply_realistic_yaw := (
		not from_ai
		and not shot_sandbox.active
		and not _is_coach_demo_playback
		and _effective_realistic_stroke
		and app_mode != AppMode.CHALLENGE
	)
	if apply_realistic_yaw and not stroke_res.is_empty():
		var yaw_err := float(stroke_res.get("yaw_error_rad", 0.0))
		if is_finite(yaw_err):
			shot_input["aim_yaw"] = float(intended_shot["aim_yaw"]) + yaw_err

	if not from_ai and not shot_sandbox.active:
		var hist_shot := intended_shot.duplicate(true)
		hist_shot["user_elevation_deg"] = user_elevation_deg
		shot_history.push(current_state, hist_shot)
		if app_mode == AppMode.CHALLENGE and challenge_mode != null:
			challenge_mode.record_master_eligibility(aim_assist.uses_physics_preview())
		if app_mode == AppMode.PVE_MATCH and match_mode != null:
			match_mode.record_session_assist_used(aim_assist.get_mode_id())
			match_mode.record_stroke_mode_used(_effective_realistic_stroke)
			if camera_rig != null and (camera_rig.mode == CameraRig.Mode.TOP_DOWN or camera_rig.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN):
				match_mode.record_top_down_used()
		elif app_mode == AppMode.GHOST_CHALLENGE and ghost_mode != null:
			ghost_mode.record_session_aim_mode(aim_assist.get_mode_id())
			ghost_mode.record_stroke_mode_used(_effective_realistic_stroke)
			if camera_rig != null and (camera_rig.mode == CameraRig.Mode.TOP_DOWN or camera_rig.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN):
				ghost_mode.record_top_down_used()
			if ghost_mode.bih_available:
				ghost_mode.notify_first_shot_committed()
				var g_caps := _build_effective_hud_capabilities()
				if hud != null:
					hud.apply_capabilities(g_caps)
					hud.update_ghost_hud(ghost_mode.get_ghost_snapshot())
				if mobile_ctrl != null:
					mobile_ctrl.apply_capabilities(g_caps)
		elif app_mode == AppMode.NEON_RUSH and neon_rush_mode != null:
			if neon_rush_mode.bih_available:
				neon_rush_mode.notify_first_shot_committed()
				var nr_caps := _build_effective_hud_capabilities()
				if hud != null:
					hud.apply_capabilities(nr_caps)
				if mobile_ctrl != null:
					mobile_ctrl.apply_capabilities(nr_caps)
		_last_pre_shot_state = current_state.duplicate(true)
		_last_intended_shot = intended_shot.duplicate(true)
		_last_intended_shot["user_elevation_deg"] = user_elevation_deg
		_last_executed_shot = shot_input.duplicate(true)
		_last_executed_shot["user_elevation_deg"] = user_elevation_deg
		_last_shot_was_local_player = true
	elif from_ai:
		_last_shot_was_local_player = false
	preset_power = speed

	var summary := sim_bridge.simulate_shot(current_state, shot_input)
	CrashDiag.mark("SIMULATE_SHOT_END", "dur=%.2f err=%s" % [sim_bridge.get_last_shot_duration(), str(summary.get("error", ""))])
	if summary.is_empty() or summary.has("error"):
		return summary

	_is_coach_demo_playback = false
	_ai_shot_in_flight = from_ai
	_cue_pos_at_shot = _get_cue_pos()
	var preview_target := _cue_pos_at_shot + Vector3(cos(aim_yaw), 0.0, sin(aim_yaw)) * 0.90
	_last_target_ball_id = -1
	if from_ai:
		preview_target = _ai_focus_pos
		_last_target_ball_id = int(_ai_plan.get("target_ball_id", -1))
	elif aim_assist.uses_physics_preview():
		var pv := aim_assist.get_last_preview()
		if not pv.is_empty() and int(pv.get("first_contact_ball_id", -1)) > 0:
			_last_target_ball_id = int(pv.get("first_contact_ball_id", -1))
			var g_arr: Variant = pv.get("ghost_ball_pos", [])
			if g_arr is Array and (g_arr as Array).size() >= 3:
				var ga := g_arr as Array
				preview_target = Vector3(float(ga[0]), float(ga[1]), float(ga[2]))
	else:
		var geo := aim_assist.get_last_geometric()
		if bool(geo.get("has_ball_hit", false)):
			_last_target_ball_id = int(geo.get("hit_ball_id", -1))
			var g_pos_var: Variant = geo.get("ghost_pos", null)
			if g_pos_var is Vector3:
				preview_target = g_pos_var as Vector3
	_last_contact_pos = preview_target
	_has_last_contact_pos = true

	_pending_shot_summary = summary.duplicate(true)
	_last_shot_input = shot_input.duplicate(true)
	_shot_pots_in_stroke = 0
	_shot_had_object_pot = false
	_shot_scratched = false
	_shot_callouts.clear()
	_shot_hot_tier_upgraded = false
	_shot_is_opening_break = (
		not shot_sandbox.active
		and (
			(app_mode == AppMode.FREE_PLAY and active_mode.shot_count == 0 and free_play_mode.active_preset == "chinese_8ball")
			or (app_mode == AppMode.PVE_MATCH and match_mode.is_break_shot and not from_ai)
		)
	)
	voice.reset_queued_sequence()
	_ai_early_miss_time = -1.0
	_ai_miss_voiced_this_shot = false
	if not from_ai:
		voice.stop_voice()
	elif _is_tour_match():
		_ai_early_miss_time = _compute_ai_early_miss_time(summary)
	_reset_aim_idle_timer()
	if not from_ai:
		var pull := 0.025 + clampf((speed - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0) * 0.28
		cue_visual.trigger_strike(pull)
	CrashDiag.mark("AUDIO_CUE_STRIKE", "spd=%.2f" % speed)
	var shot_miscued := bool(summary.get("miscued", false))
	var shot_grip := clampf(float(summary.get("grip_factor", 1.0)), 0.0, 1.0)
	if shot_miscued:
		audio.play_miscue(speed, shot_grip, _cue_pos_at_shot)
		if haptics != null and not from_ai:
			haptics.play_miscue_haptic(clampf(1.0 - shot_grip * 0.45, 0.35, 1.0))
		if hud != null and not from_ai:
			hud.show_banner(
				"◆ 滑杆！击点超皮头极限（抓合 %d%%）" % int(round(shot_grip * 100.0)),
				Color(1.0, 0.56, 0.28),
				2.6
			)
	else:
		audio.play_cue_strike(speed, _cue_pos_at_shot)
		if haptics != null and not from_ai:
			haptics.play_cue_strike(speed)
		if speed >= 7.8 and camera_rig != null and not is_vr_mode:
			var break_imp := clampf((speed - 6.0) / 4.5, 0.0, 1.0)
			camera_rig.add_trauma_shake(clampf(break_imp * 0.38, 0.15, 0.42), 0.18)
	CrashDiag.mark("VFX_CHALK")
	_emit_strike_chalk_vfx(_cue_pos_at_shot, aim_yaw, speed, tip_x, tip_y)
	aim_assist.clear()
	_hide_ball_in_hand_visuals()
	camera_rig.begin_shot(_cue_pos_at_shot, aim_yaw, preview_target)
	phase = PlayPhase.SIMULATING
	_sim_hud_accum_t = 0.0
	_playback_token = shot_sandbox.make_token()
	_begin_dramatic_playback(current_state, false, false)
	replay_ctrl.start(summary, false)
	_refresh_hud()
	return summary


func start_replay() -> void:
	if app_mode == AppMode.LAN_PVP and not shot_sandbox.active:
		hud.show_banner("联机对战中不可回放", Color(0.98, 0.76, 0.36), 1.4)
		return
	if app_mode == AppMode.NEON_RUSH and not shot_sandbox.active:
		hud.show_banner("极速清台模式不可回放", Color(0.98, 0.76, 0.36), 1.4)
		return
	if not replay_ctrl.has_recording() or phase == PlayPhase.CHARGING or phase == PlayPhase.COACH_DEMO_PREP or _is_ai_turn_phase() or _is_remote_turn_locked():
		hud.show_banner("暂无可回放的击球记录", Color(0.98, 0.76, 0.36), 1.5)
		return
	var replay_summary := _pending_shot_summary if not _pending_shot_summary.is_empty() else active_mode.last_summary
	if replay_summary.is_empty():
		hud.show_banner("暂无可回放的击球记录", Color(0.98, 0.76, 0.36), 1.5)
		return
	_set_peek_crouch(false)
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase != PlayPhase.SIMULATING:
		_saved_state_for_replay = current_state.duplicate(true)
	phase = PlayPhase.SIMULATING
	_sim_hud_accum_t = 0.0
	aim_assist.clear()
	_hide_ball_in_hand_visuals()
	ball_manager.clear_drop_animations()
	camera_rig.begin_shot(_cue_pos_at_shot, aim_yaw, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
	_playback_token = shot_sandbox.make_token()
	_begin_dramatic_playback(_saved_state_for_replay, true, false)
	replay_ctrl.start(replay_summary, true)
	_refresh_hud()
	hud.show_banner("回放上一杆 (%.2fx)" % replay_ctrl.get_speed(), Color(0.55, 0.85, 1.0), 1.5)


func undo_last_shot() -> void:
	if shot_sandbox.active:
		reset_sandbox_attempt()
		return
	if app_mode == AppMode.PVE_MATCH or app_mode == AppMode.LAN_PVP or app_mode == AppMode.NEON_RUSH:
		return
	if app_mode == AppMode.GHOST_CHALLENGE:
		if ghost_mode.sub_mode != GhostChallengeMode.GhostSubMode.PRACTICE or not bool(active_rule_policy.get("allow_undo", false)):
			return
	if app_mode == AppMode.CHALLENGE:
		retry_challenge_stage()
		return
	if shot_history.is_empty():
		hud.show_banner("没有可撤销的击球", Color(0.98, 0.76, 0.36), 1.4)
		return
	_set_peek_crouch(false)
	_clear_post_shot_analysis_ui(true)
	replay_ctrl.stop()
	if dramatic_cam != null:
		dramatic_cam.end_shot()
	audio.stop_rolling()
	if haptics != null:
		haptics.stop_rolling()
	camera_rig.end_shot()
	camera_rig.clear_dramatic_focus(true)
	_reset_hot_hand_chain(true)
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


func _find_valid_bih_fallback(ball_r: float) -> Vector3:
	var head_spot := Vector2(-0.635, 0.0)
	if sim_bridge != null:
		var geom := sim_bridge.get_table_geometry()
		var arr: Array = geom.get("head_spot", [-0.635, ball_r, 0.0])
		if arr.size() >= 3:
			head_spot = Vector2(float(arr[0]), float(arr[2]))
	var offsets_x := [0.0, -0.10, 0.10, -0.22, 0.22, 0.45, -0.45]
	var offsets_z := [0.0, 0.12, -0.12, 0.26, -0.26, 0.40, -0.40]
	for ox in offsets_x:
		for oz in offsets_z:
			var cx := head_spot.x + float(ox)
			var cz := head_spot.y + float(oz)
			if sim_bridge.is_valid_ball_placement(current_state, 0, cx, cz):
				return Vector3(cx, ball_r, cz)
	return Vector3(head_spot.x, ball_r, head_spot.y)


func _enter_ball_in_hand(mandatory: bool = false, from_playback_finish: bool = false) -> void:
	if from_playback_finish:
		replay_ctrl.stop()
	elif phase == PlayPhase.SIMULATING or _is_ai_turn_phase():
		return
	_set_peek_crouch(false)
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	_bih_mandatory = mandatory
	_bih_pulse_time = 0.0
	phase = PlayPhase.BALL_IN_HAND
	aim_assist.clear()
	if mobile_ctrl != null:
		mobile_ctrl.set_bih_cancel_allowed(not mandatory)

	var r := sim_bridge.get_ball_radius()
	var cpos := _get_cue_pos()
	var clamped_start := _clamp_bih_xz(cpos.x, cpos.z, r)
	var start_pos := Vector3(clamped_start.x, r, clamped_start.y)
	var cue_is_pocketed := (ball_manager.get_ball_motion_state(0) == "pocketed")
	if cue_is_pocketed or not sim_bridge.is_valid_ball_placement(current_state, 0, start_pos.x, start_pos.z):
		start_pos = _find_valid_bih_fallback(r)
	var start_valid := sim_bridge.is_valid_ball_placement(current_state, 0, start_pos.x, start_pos.z)
	_apply_bih_visuals(start_pos, start_valid)

	if mandatory:
		if is_mobile_mode:
			hud.show_banner("获得自由球！拖动摆放白球，点击底部「确认摆球」", Color(0.42, 0.96, 0.68), 3.0)
		else:
			hud.show_banner("获得自由球！移动鼠标选位，左键点击确认摆放", Color(0.42, 0.96, 0.68), 3.0)
	else:
		if is_mobile_mode:
			hud.show_banner("拖动调整白球位置，点击底部「确认摆球」", Color(0.45, 0.95, 0.58), 2.5)
		else:
			if DisplayServer.get_name() != "headless":
				_update_ball_in_hand_cursor(get_viewport().get_mouse_position())
			hud.show_banner("自由摆球模式：移动鼠标选位，左键确认 (B/Esc取消)", Color(0.45, 0.95, 0.58), 2.5)
	_refresh_hud()


func _cancel_ball_in_hand() -> void:
	if phase != PlayPhase.BALL_IN_HAND:
		return
	if _bih_mandatory:
		hud.show_banner("对方犯规！请先点击/确认合法位置摆放自由球", Color(1.0, 0.72, 0.30), 2.2)
		return
	phase = PlayPhase.AIMING
	_hide_ball_in_hand_visuals()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	if app_mode == AppMode.NEON_RUSH and camera_rig.mode == CameraRig.Mode.TOP_DOWN:
		camera_rig.set_mode(CameraRig.Mode.AIM)
		if table_builder != null:
			table_builder.set_overhead_fixture_visible(true)
	_preview_dirty = true
	hud.show_banner("已退出自由摆球模式", Color(0.75, 0.88, 0.96), 1.2)
	_refresh_hud()


func toggle_ball_in_hand() -> void:
	if phase == PlayPhase.BALL_IN_HAND:
		_cancel_ball_in_hand()
		return
	if not bool(active_mode.get_hud_capabilities().get("allow_ball_in_hand", false)):
		return
	_enter_ball_in_hand(false)


func toggle_cloth_theme() -> String:
	var next := "blue" if table_builder.get_cloth_theme() == "green" else "green"
	graphics_settings.set_value("cloth_theme", next)
	_last_applied_cloth_theme = next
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
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()
	settings_menu.open(graphics_settings)
	settings_menu.sync_stroke_and_feel_settings(
		graphics_settings.stroke_mode,
		graphics_settings.miscue_enabled,
		graphics_settings.thumb_arc_profile,
		graphics_settings.thumb_arc_left_hand,
		graphics_settings.dramatic_cam_mode
	)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func open_crash_diag_modal(auto_crash_alert: bool = false) -> void:
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()
	if crash_modal != null:
		crash_modal.open(CrashDiag.get_display_report(), auto_crash_alert)
	_sync_mobile_and_input_state()


func open_stage_glossary(term_ids: Array = [], focus_term_id: String = "") -> void:
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()
	var ids := term_ids
	var st_title := ""
	if app_mode == AppMode.CHALLENGE and _current_stage_idx >= 0 and _current_stage_idx < _stages.size():
		var st: Dictionary = _stages[_current_stage_idx]
		st_title = "%s · %s" % [str(st.get("id", "")), str(st.get("title", ""))]
		if ids.is_empty():
			ids = (st.get("glossary_ids", []) as Array).duplicate()
	if glossary_modal != null:
		if ids.is_empty():
			glossary_modal.open_encyclopedia(focus_term_id)
		else:
			glossary_modal.open_for_stage(st_title, ids, focus_term_id)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func open_glossary_encyclopedia(focus_term_id: String = "") -> void:
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()
	if glossary_modal != null:
		glossary_modal.open_encyclopedia(focus_term_id)
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func toggle_settings_menu() -> void:
	if (
		_best_shot_replay_active
		or (lan_lobby != null and lan_lobby.is_open())
		or (cue_rack_showroom != null and cue_rack_showroom.is_open())
		or (equipment_modal != null and equipment_modal.is_open())
		or (tour_select_modal != null and tour_select_modal.is_open())
		or (pre_match_modal != null and pre_match_modal.is_open())
		or (profile_modal != null and profile_modal.is_open())
		or (ghost_select_modal != null and ghost_select_modal.is_open())
	):
		return
	if settings_menu.is_open():
		settings_menu.close(true)
	else:
		open_settings_menu()


# ---------------------------------------------------------------------------
# LAN PVP Lobby, Authoritative Match Flow & Dual-End Synchronization
# ---------------------------------------------------------------------------

func open_lan_lobby() -> void:
	if lan_lobby == null or lan_discovery == null or lan_session == null:
		return
	_set_peek_crouch(false)
	_lmb_dragging = false
	_rmb_dragging = false
	if input_router != null:
		input_router.reset_transient_state()
	var nick := progress_store.get_player_name()
	if nick.is_empty():
		nick = "台球手"
	lan_session.set_local_player_title(progress_store.get_equipped_title())
	var local_ip := LanProtocol.get_primary_lan_ip()
	lan_lobby.open(nick, local_ip)
	lan_discovery.clear_rooms()
	lan_discovery.start_browsing()
	lan_lobby.set_rooms(lan_discovery.get_discovered_rooms())
	_play_ui_open_fx()
	_sync_mobile_and_input_state()


func _on_lan_rooms_updated(rooms: Array) -> void:
	if lan_lobby != null:
		lan_lobby.set_rooms(rooms)


func _on_lan_nickname_changed(nick: String) -> void:
	progress_store.set_player_name(nick)


func _on_lan_create_room_v4_requested(cfg: Dictionary) -> void:
	_on_lan_create_room_requested(
		str(cfg.get("nickname", "")),
		str(cfg.get("room_name", "")),
		str(cfg.get("starter_policy", "host")),
		cfg.get("aim_assist_mode", "geometric_pro"),
		bool(cfg.get("allow_top_down", true)),
		str(cfg.get("table_model_id", LanProtocol.DEFAULT_TABLE_MODEL)),
		bool(cfg.get("allow_custom_cue", true)),
		int(cfg.get("race_to", LanProtocol.DEFAULT_RACE_TO)),
		bool(cfg.get("alternate_break", true))
	)


func _on_lan_create_room_requested(
	nick: String,
	room_name: String,
	starter_policy: String,
	aim_assist_mode: Variant = "geometric_pro",
	allow_top_down: bool = true,
	table_model_id: String = LanProtocol.DEFAULT_TABLE_MODEL,
	allow_custom_cue: bool = true,
	race_to: int = LanProtocol.DEFAULT_RACE_TO,
	alternate_break: bool = true
) -> void:
	if lan_session == null or lan_lobby == null or lan_discovery == null:
		return
	progress_store.set_player_name(nick)
	lan_discovery.stop_browsing()
	var res := lan_session.host_room(
		nick,
		room_name,
		starter_policy,
		LanProtocol.DEFAULT_GAME_PORT,
		true,
		LanProtocol.DEFAULT_DISCOVERY_PORT,
		aim_assist_mode,
		allow_top_down,
		table_model_id,
		allow_custom_cue,
		race_to,
		alternate_break
	)
	if bool(res.get("ok", false)):
		lan_session.set_local_player_title(progress_store.get_equipped_title())
		lan_lobby.set_local_ip(str(res.get("ip", LanProtocol.get_primary_lan_ip())))
		lan_lobby.show_room_view(
			true,
			lan_session.room_name,
			lan_session.host_ip,
			lan_session.host_port,
			lan_session.local_name,
			"",
			lan_session.starter_policy,
			lan_session.aim_assist_mode,
			lan_session.allow_top_down,
			lan_session.table_model_id,
			lan_session.allow_custom_cue,
			lan_session.local_player_title,
			"",
			lan_session.race_to,
			lan_session.alternate_break
		)
		lan_lobby.set_room_player_titles(lan_session.local_player_title, "")
		lan_lobby.set_rules_synced(false)
	else:
		lan_discovery.start_browsing()
		lan_lobby.show_browse_view(
			str(res.get("error", "无法创建局域网房间")),
			LanLobbyModal.ERROR_STATUS_COLOR
		)


func _on_lan_join_room_requested(ip: String, port: int, nick: String) -> void:
	if lan_session == null or lan_lobby == null:
		return
	progress_store.set_player_name(nick)
	lan_session.set_local_player_title(progress_store.get_equipped_title())
	lan_lobby.show_connecting("%s:%d" % [ip, port])
	if not lan_session.join_room(ip, port, nick):
		lan_lobby.show_browse_view(
			"无法连接到房主 %s:%d" % [ip, port],
			LanLobbyModal.ERROR_STATUS_COLOR
		)


func _on_lan_starter_policy_changed(policy: String) -> void:
	if lan_session != null:
		lan_session.set_lobby_starter_policy(policy)


func _on_lan_lobby_rules_v4_changed(cfg: Dictionary) -> void:
	_on_lan_lobby_rules_changed(
		str(cfg.get("starter_policy", "host")),
		cfg.get("aim_assist_mode", "geometric_pro"),
		bool(cfg.get("allow_top_down", true)),
		str(cfg.get("table_model_id", LanProtocol.DEFAULT_TABLE_MODEL)),
		bool(cfg.get("allow_custom_cue", true)),
		int(cfg.get("race_to", LanProtocol.DEFAULT_RACE_TO)),
		bool(cfg.get("alternate_break", true))
	)


func _on_lan_lobby_rules_changed(
	starter_policy: String,
	aim_assist_mode: Variant,
	allow_top_down: bool,
	table_model_id: String = LanProtocol.DEFAULT_TABLE_MODEL,
	allow_custom_cue: bool = true,
	race_to: int = -1,
	alternate_break: Variant = null
) -> void:
	if lan_session != null:
		lan_session.set_lobby_rules(
			starter_policy,
			aim_assist_mode,
			allow_top_down,
			table_model_id,
			allow_custom_cue,
			race_to,
			alternate_break
		)


func _on_lan_rules_sync_state_changed(confirmed: bool, _profile_hash: String) -> void:
	if lan_lobby != null:
		lan_lobby.set_rules_synced(confirmed)


func _on_lan_start_match_requested() -> void:
	if lan_session == null or not lan_session.is_host() or not lan_session.is_connected_to_peer():
		return
	var starter_side := MatchMode.SIDE_HOST
	match lan_session.starter_policy:
		"guest":
			starter_side = MatchMode.SIDE_GUEST
		"random":
			starter_side = MatchMode.SIDE_HOST if (randi() % 2 == 0) else MatchMode.SIDE_GUEST
		_:
			starter_side = MatchMode.SIDE_HOST
	_pvp_match_seq += 1
	var initial_state := sim_bridge.get_rack_state("chinese_8ball")
	if not lan_session.send_match_start(starter_side, initial_state, _pvp_match_seq):
		if lan_lobby != null:
			lan_lobby.set_status("开局同步失败，请检查局域网连接", LanLobbyModal.ERROR_STATUS_COLOR)
		return
	enter_lan_pvp_match({
		"match_id": lan_session.match_id,
		"starter_side": starter_side,
		"initial_state": initial_state,
		"match_seq": _pvp_match_seq,
		"host_name": lan_session.local_name,
		"guest_name": lan_session.peer_name,
		"aim_assist_mode": lan_session.aim_assist_mode,
		"aim_assist_level": lan_session.aim_assist_level,
		"allow_top_down": lan_session.allow_top_down,
		"table_model_id": lan_session.table_model_id,
		"allow_custom_cue": lan_session.allow_custom_cue,
		"race_to": lan_session.race_to,
		"alternate_break": lan_session.alternate_break,
	})


func _on_lan_leave_room_requested() -> void:
	if lan_session != null and lan_session.state != LanSession.State.IDLE:
		lan_session.leave_room(true)
	if lan_lobby != null and lan_lobby.is_open() and lan_discovery != null:
		lan_lobby.set_local_ip(LanProtocol.get_primary_lan_ip())
		lan_discovery.clear_rooms()
		lan_discovery.start_browsing()
		lan_lobby.set_rooms(lan_discovery.get_discovered_rooms())
		lan_lobby.show_browse_view("已离开房间，正在扫描局域网房间…", LanLobbyModal.DEFAULT_STATUS_COLOR)


func _on_lan_refresh_scan_requested() -> void:
	if lan_discovery == null or lan_lobby == null:
		return
	lan_discovery.clear_rooms()
	lan_discovery.start_browsing()
	lan_lobby.set_local_ip(LanProtocol.get_primary_lan_ip())
	lan_lobby.set_rooms(lan_discovery.get_discovered_rooms())
	lan_lobby.set_status("● 已刷新局域网房间扫描…", LanLobbyModal.CYAN_ACCENT)


func _on_lan_lobby_closed() -> void:
	if lan_discovery != null:
		lan_discovery.stop_browsing()
	if lan_session != null and lan_session.state != LanSession.State.IN_MATCH and lan_session.state != LanSession.State.IDLE:
		lan_session.leave_room(true)
	if _boot_completed and not _suppress_modal_close_sfx:
		_play_ui_back_fx()
	_sync_mobile_and_input_state()


func _refresh_lan_lobby_room_view() -> void:
	if lan_lobby == null or not lan_lobby.is_open() or lan_session == null:
		return
	if lan_session.state == LanSession.State.HOSTING_WAITING or lan_session.state == LanSession.State.LOBBY_CONNECTED:
		var is_h := lan_session.is_host()
		var h_nick := lan_session.local_name if is_h else lan_session.peer_name
		var g_nick := lan_session.peer_name if is_h else lan_session.local_name
		var h_title := lan_session.local_player_title if is_h else lan_session.remote_player_title
		var g_title := lan_session.remote_player_title if is_h else lan_session.local_player_title
		lan_lobby.show_room_view(
			is_h,
			lan_session.room_name,
			lan_session.host_ip,
			lan_session.host_port,
			h_nick,
			g_nick,
			lan_session.starter_policy,
			lan_session.aim_assist_mode,
			lan_session.allow_top_down,
			lan_session.table_model_id,
			lan_session.allow_custom_cue,
			h_title,
			g_title,
			lan_session.race_to,
			lan_session.alternate_break
		)
		lan_lobby.update_room_rules(
			lan_session.starter_policy,
			lan_session.aim_assist_mode,
			lan_session.allow_top_down,
			lan_session.table_model_id,
			lan_session.allow_custom_cue,
			lan_session.race_to,
			lan_session.alternate_break
		)
		lan_lobby.set_room_player_titles(h_title, g_title)
		var rules_ok := lan_session.peer_rules_confirmed and lan_session.peer_confirmed_hash == lan_session.profile_hash
		lan_lobby.set_rules_synced(rules_ok)


func _on_lan_session_state_changed(new_state: int) -> void:
	if new_state == LanSession.State.HOSTING_WAITING or new_state == LanSession.State.LOBBY_CONNECTED:
		_refresh_lan_lobby_room_view()


func _on_lan_peer_joined(_peer_name: String) -> void:
	if lan_session != null and lan_session.is_guest() and lan_discovery != null:
		lan_discovery.stop_browsing()
	_refresh_lan_lobby_room_view()


func _on_lan_lobby_config_updated(_cfg: Dictionary) -> void:
	_refresh_lan_lobby_room_view()


func _on_lan_match_started(payload: Dictionary) -> void:
	enter_lan_pvp_match(payload)


func _on_lan_rtt_updated(rtt_ms: int) -> void:
	_pvp_rtt_ms = rtt_ms
	if app_mode == AppMode.LAN_PVP and hud != null and hud.is_match_hud_visible():
		hud.update_match_hud(match_mode.get_match_snapshot(), _remote_hud_status, _format_pvp_rtt())


func _on_lan_error_occurred(msg: String) -> void:
	if lan_lobby != null and lan_lobby.is_open():
		if lan_session == null or lan_session.state == LanSession.State.IDLE or lan_session.state == LanSession.State.DISCONNECTED:
			if lan_discovery != null:
				lan_discovery.start_browsing()
			lan_lobby.show_browse_view(msg, LanLobbyModal.ERROR_STATUS_COLOR)
		else:
			lan_lobby.set_status(msg, LanLobbyModal.ERROR_STATUS_COLOR)
	elif hud != null:
		hud.show_banner(msg, Color(1.0, 0.42, 0.36), 3.0)


func _on_lan_peer_disconnected(reason: String) -> void:
	var clean_reason := reason.strip_edges()
	if clean_reason.is_empty():
		clean_reason = "连接中断"

	if app_mode == AppMode.LAN_PVP:
		if match_mode != null:
			match_mode.abort_match(clean_reason)
		_cancel_active_actions()
		shot_sandbox.invalidate_tokens()
		_cleanup_pve_state()
		_cleanup_pvp_runtime_state()
		_remote_hud_status = ""
		_pvp_pending_commit.clear()
		if menu_ctrl != null:
			menu_ctrl.hide_all()
		if lan_session != null:
			lan_session.leave_room(false)
		_restore_session_prefs_if_saved(true)
		enter_main_menu(false)
		open_lan_lobby()
		if lan_lobby != null:
			lan_lobby.show_browse_view(
				"对手已断开连接：%s" % clean_reason,
				LanLobbyModal.ERROR_STATUS_COLOR
			)
		return

	if lan_lobby != null and lan_lobby.is_open():
		if lan_session != null and lan_session.is_host():
			var saved_nick := lan_session.local_name
			var saved_room := lan_session.room_name
			var saved_policy := lan_session.starter_policy
			var saved_aim_mode := lan_session.aim_assist_mode
			var saved_allow_td := lan_session.allow_top_down
			var saved_table_model := lan_session.table_model_id
			var saved_allow_custom_cue := lan_session.allow_custom_cue
			var saved_race_to := lan_session.race_to
			var saved_alt_break := lan_session.alternate_break
			var saved_port := lan_session.host_port if lan_session.host_port > 0 else LanProtocol.DEFAULT_GAME_PORT
			var rehost := lan_session.host_room(
				saved_nick,
				saved_room,
				saved_policy,
				saved_port,
				true,
				LanProtocol.DEFAULT_DISCOVERY_PORT,
				saved_aim_mode,
				saved_allow_td,
				saved_table_model,
				saved_allow_custom_cue,
				saved_race_to,
				saved_alt_break
			)
			if bool(rehost.get("ok", false)):
				lan_lobby.show_room_view(
					true,
					lan_session.room_name,
					lan_session.host_ip,
					lan_session.host_port,
					lan_session.local_name,
					"",
					lan_session.starter_policy,
					lan_session.aim_assist_mode,
					lan_session.allow_top_down,
					lan_session.table_model_id,
					lan_session.allow_custom_cue,
					lan_session.local_player_title,
					"",
					lan_session.race_to,
					lan_session.alternate_break
				)
				lan_lobby.set_room_player_titles(lan_session.local_player_title, "")
				lan_lobby.set_rules_synced(false)
				lan_lobby.set_status("对手已离开房间，继续等待新对手加入", LanLobbyModal.GOLD_ACCENT)
				return
		if lan_session != null:
			lan_session.leave_room(false)
		if lan_discovery != null:
			lan_discovery.clear_rooms()
			lan_discovery.start_browsing()
			lan_lobby.set_rooms(lan_discovery.get_discovered_rooms())
		lan_lobby.show_browse_view(
			"连接已断开：%s" % clean_reason,
			LanLobbyModal.ERROR_STATUS_COLOR
		)


func enter_lan_pvp_match(payload: Dictionary) -> void:
	CrashDiag.mark("ENTER_LAN_PVP", "", true)
	_stop_best_shot_replay_silent()
	_persist_daily_first_if_active()
	_close_progression_modals()
	_abort_sandbox_if_active()
	_cancel_active_actions()
	_cleanup_pve_state()
	_cleanup_ghost_state()
	_cleanup_neon_rush_state()
	_cleanup_pvp_runtime_state()
	best_shot_tracker.reset()
	_clear_post_shot_analysis_ui(true)
	_backup_session_prefs_if_needed()
	_is_warmup_free_play = false
	_critical_miss_record = {}
	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	voice.stop_voice()

	if lan_discovery != null:
		lan_discovery.stop_browsing()
	if lan_lobby != null and lan_lobby.is_open():
		_suppress_modal_close_sfx = true
		lan_lobby.close()
		_suppress_modal_close_sfx = false

	app_mode = AppMode.LAN_PVP
	active_mode = match_mode
	game_mode = match_mode
	if music != null:
		music.set_lobby_mode(false)
	_sync_tour_coach_and_portrait()
	shot_history.clear()
	_pending_shot_summary = {}
	_saved_state_for_replay = {}
	_pending_result_eval = {}
	_pending_match_over = false
	_pending_frame_over = false
	_bih_mandatory = false
	_pvp_shot_seq = 0
	_pvp_local_side = lan_session.get_local_side() if lan_session != null else MatchMode.SIDE_HOST
	if lan_session != null and lan_session.rtt_ms > 0:
		_pvp_rtt_ms = lan_session.rtt_ms

	var fallback_host := "房主"
	var fallback_guest := "客队"
	if lan_session != null:
		if lan_session.is_host():
			fallback_host = lan_session.local_name
			fallback_guest = lan_session.peer_name
		else:
			fallback_host = lan_session.peer_name
			fallback_guest = lan_session.local_name

	var h_name := str(payload.get("host_name", fallback_host))
	var g_name := str(payload.get("guest_name", fallback_guest))
	var starter_side := int(payload.get("starter_side", MatchMode.SIDE_HOST))
	var init_state_var: Variant = payload.get("initial_state", {})
	var init_state: Dictionary = init_state_var if init_state_var is Dictionary else {}
	if payload.has("match_seq"):
		_pvp_match_seq = int(payload.get("match_seq", _pvp_match_seq))

	var default_aim_mode := lan_session.aim_assist_mode if lan_session != null else AimAssist.MODE_GEOMETRIC_PRO
	var default_allow_td := lan_session.allow_top_down if lan_session != null else true
	var raw_aim: Variant = payload.get("aim_assist_mode", null)
	if raw_aim == null and payload.has("rules") and payload["rules"] is Dictionary:
		raw_aim = (payload["rules"] as Dictionary).get("aim_assist_mode", null)
	if raw_aim == null and payload.has("aim_assist_level"):
		raw_aim = payload["aim_assist_level"]
	var aim_mode := default_aim_mode
	if raw_aim is String:
		var valid_m := LanProtocol.validate_network_aim_mode(raw_aim)
		if not valid_m.is_empty():
			aim_mode = valid_m
	elif typeof(raw_aim) == TYPE_INT or typeof(raw_aim) == TYPE_FLOAT:
		var conv_m := LanProtocol.aim_level_to_mode(int(raw_aim))
		if not conv_m.is_empty():
			aim_mode = conv_m
	var allow_td := bool(payload.get("allow_top_down", default_allow_td))
	var default_table_id := lan_session.table_model_id if lan_session != null else LanProtocol.DEFAULT_TABLE_MODEL
	var default_allow_cue := lan_session.allow_custom_cue if lan_session != null else true
	var raw_table: Variant = payload.get("table_model_id", null)
	if raw_table == null and payload.has("rules") and payload["rules"] is Dictionary:
		raw_table = (payload["rules"] as Dictionary).get("table_model_id", null)
	var pvp_table_id := LanProtocol.validate_network_table_model(raw_table)
	if pvp_table_id.is_empty():
		pvp_table_id = default_table_id
	var raw_allow_cue: Variant = payload.get("allow_custom_cue", null)
	if raw_allow_cue == null and payload.has("rules") and payload["rules"] is Dictionary:
		raw_allow_cue = (payload["rules"] as Dictionary).get("allow_custom_cue", null)
	var allow_custom_cue := bool(raw_allow_cue) if raw_allow_cue != null else default_allow_cue

	var default_race_to := lan_session.race_to if lan_session != null else LanProtocol.DEFAULT_RACE_TO
	var default_alt_break := lan_session.alternate_break if lan_session != null else true
	var raw_race: Variant = payload.get("race_to", null)
	if raw_race == null and payload.has("rules") and payload["rules"] is Dictionary:
		raw_race = (payload["rules"] as Dictionary).get("race_to", null)
	var pvp_race_to := LanProtocol.validate_network_race_to(raw_race) if raw_race != null else -1
	if pvp_race_to < 0:
		pvp_race_to = default_race_to
	var raw_alt_break: Variant = payload.get("alternate_break", null)
	if raw_alt_break == null and payload.has("rules") and payload["rules"] is Dictionary:
		raw_alt_break = (payload["rules"] as Dictionary).get("alternate_break", null)
	var pvp_alt_break := bool(raw_alt_break) if raw_alt_break != null else default_alt_break
	var pvp_match_id := str(payload.get("match_id", "")).strip_edges()
	if pvp_match_id.is_empty() and lan_session != null:
		pvp_match_id = lan_session.match_id

	current_state = match_mode.start_pvp_match(
		h_name,
		g_name,
		starter_side,
		_pvp_local_side,
		init_state,
		aim_mode,
		allow_td,
		pvp_table_id,
		allow_custom_cue,
		pvp_race_to,
		pvp_alt_break,
		pvp_match_id
	)
	if match_mode.pvp_allow_custom_cue:
		_pvp_local_cue_id = _get_personal_cue_id()
		_pvp_local_tip_id = _get_personal_tip_id()
	else:
		_pvp_local_cue_id = EquipmentCatalog.DEFAULT_CUE_ID
		_pvp_local_tip_id = EquipmentCatalog.DEFAULT_TIP_ID
	_apply_equipment_internal(
		match_mode.pvp_table_model_id,
		_pvp_local_cue_id,
		_pvp_local_tip_id,
		false
	)
	_apply_rule_policy(match_mode.rule_policy, match_mode.pvp_aim_assist_mode)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	var def_yaw := _compute_default_aim_yaw(current_state)
	aim_yaw = def_yaw
	preset_power = 7.8
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true

	_remote_aim_yaw = def_yaw
	_remote_aim_target_yaw = def_yaw
	_remote_aim_elev = 3.0
	_remote_aim_target_elev = 3.0
	_remote_aim_tip_x = 0.0
	_remote_aim_tip_y = 0.0
	_remote_aim_power_ratio = 0.0
	_remote_aim_target_power_ratio = 0.0
	_remote_aim_charging = false
	_remote_bih_active = false
	_remote_aim_has_data = false

	menu_ctrl.hide_all()
	sand_table.clear_all()
	var caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	hud.set_match_hud_visible(true)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.apply_capabilities(caps)
		mobile_ctrl.set_bih_cancel_allowed(true)

	if coach_avatar != null:
		coach_avatar.cancel_pve_action(true)
		coach_avatar.set_app_context("aiming")
		coach_avatar.trigger_reaction("talk")

	var local_starts := (match_mode.current_turn == _pvp_local_side)
	var opp_name := match_mode.guest_name if _pvp_local_side == MatchMode.SIDE_HOST else match_mode.host_name
	var rules_tag := LanProtocol.format_room_rules_short(
		match_mode.pvp_aim_assist_mode,
		allow_td,
		match_mode.pvp_table_model_id,
		match_mode.pvp_allow_custom_cue,
		match_mode.race_to
	)
	_last_shot_summary_text = "局域网对战 (%s vs %s) · %s — %s先开球" % [
		match_mode.host_name,
		match_mode.guest_name,
		rules_tag,
		"你" if local_starts else opp_name,
	]

	if local_starts:
		phase = PlayPhase.AIMING
		_remote_hud_status = ""
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
		camera_rig.set_mode(CameraRig.Mode.AIM)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		voice.play_pvp_match_start(true)
		if haptics != null:
			haptics.play_turn_notify(false)
		hud.show_banner("★ 联机对战开始！你先开球 · 规则：%s" % rules_tag, Color(0.32, 0.96, 0.72), 3.4)
	else:
		phase = PlayPhase.REMOTE_WAIT
		_remote_hud_status = "等待对手开球"
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(true)
		aim_assist.clear()
		camera_rig.set_mode(CameraRig.Mode.ORBIT)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		voice.play_pvp_match_start(false)
		hud.show_banner("◆ 联机对战开始！等待 %s 先开球 · 规则：%s" % [opp_name, rules_tag], Color(1.0, 0.82, 0.32), 3.4)

	hud.update_match_hud(match_mode.get_match_snapshot(), _remote_hud_status, _format_pvp_rtt())
	if table_builder != null:
		table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
		table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	if _boot_completed and audio != null:
		audio.play_ui_match_start()
	_refresh_hud()
	_sync_mobile_and_input_state()


func _build_local_aim_sync_payload() -> Dictionary:
	var active_pwr := charge_power if phase == PlayPhase.CHARGING else preset_power
	var pwr_ratio := clampf((active_pwr - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0)
	return {
		"aim_yaw": aim_yaw,
		"tip_x": tip_x,
		"tip_y": tip_y,
		"elevation_deg": effective_elevation_deg,
		"power_ratio": pwr_ratio,
		"charging": phase == PlayPhase.CHARGING,
		"bih_active": phase == PlayPhase.BALL_IN_HAND,
		"bih_pos": [_bih_pos.x, _bih_pos.y, _bih_pos.z],
		"bih_valid": _bih_valid,
	}


func _on_lan_remote_aim_received(aim_data: Dictionary) -> void:
	if app_mode != AppMode.LAN_PVP or match_mode.stage != SeriesState.MatchStage.PLAYING:
		return
	_remote_aim_has_data = true
	_remote_aim_target_yaw = float(aim_data.get("aim_yaw", _remote_aim_target_yaw))
	_remote_aim_tip_x = clampf(float(aim_data.get("tip_x", 0.0)), -MAX_TIP_RADIUS, MAX_TIP_RADIUS)
	_remote_aim_tip_y = clampf(float(aim_data.get("tip_y", 0.0)), -MAX_TIP_RADIUS, MAX_TIP_RADIUS)
	_remote_aim_target_elev = clampf(float(aim_data.get("elevation_deg", 3.0)), 3.0, 65.0)
	_remote_aim_target_power_ratio = clampf(float(aim_data.get("power_ratio", 0.0)), 0.0, 1.0)
	_remote_aim_charging = bool(aim_data.get("charging", false))
	_remote_bih_active = bool(aim_data.get("bih_active", false))
	var pos_var: Variant = aim_data.get("bih_pos", null)
	if pos_var is Array and (pos_var as Array).size() >= 3:
		var arr := pos_var as Array
		_remote_bih_pos = Vector3(float(arr[0]), float(arr[1]), float(arr[2]))
	_remote_bih_valid = bool(aim_data.get("bih_valid", true))


func _on_lan_bih_committed(payload: Dictionary) -> void:
	if app_mode != AppMode.LAN_PVP or match_mode.stage != SeriesState.MatchStage.PLAYING:
		return
	var r := sim_bridge.get_ball_radius()
	var pos := Vector3(-0.635, r, 0.0)
	var pos_vec_var: Variant = payload.get("pos_vec", null)
	if pos_vec_var is Vector3:
		pos = pos_vec_var as Vector3
	else:
		var pos_arr_var: Variant = payload.get("pos", null)
		if pos_arr_var is Array and (pos_arr_var as Array).size() >= 3:
			var pa := pos_arr_var as Array
			pos = Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
	var clamped := _clamp_bih_xz(pos.x, pos.z, r)
	pos = Vector3(clamped.x, r, clamped.y)
	if not sim_bridge.is_valid_ball_placement(current_state, 0, pos.x, pos.z):
		pos = _find_valid_bih_fallback(r)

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
	match_mode.current_state = current_state.duplicate(true)
	match_mode.ball_in_hand_required = false
	_remote_bih_active = false
	_hide_ball_in_hand_visuals()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	_remote_hud_status = "等待对手瞄准"
	hud.update_match_hud(match_mode.get_match_snapshot(), _remote_hud_status, _format_pvp_rtt())


func _evaluate_pvp_shot_authoritative(shot_input: Dictionary, pre_state: Dictionary) -> Dictionary:
	var summary := sim_bridge.simulate_shot(pre_state, shot_input)
	if summary.is_empty() or summary.has("error"):
		return {"error": str(summary.get("error", "simulate_shot failed"))}
	var final_state_var: Variant = summary.get("final_state", {})
	var final_state: Dictionary = final_state_var if final_state_var is Dictionary else {}
	if final_state.is_empty():
		final_state = _last_simulated_final_state()
	if final_state.is_empty():
		final_state = pre_state.duplicate(true)

	var tmp_mode := MatchMode.new()
	tmp_mode.setup(sim_bridge)
	tmp_mode.start_pvp_match(
		match_mode.host_name,
		match_mode.guest_name,
		match_mode.breaker_side,
		match_mode.local_side,
		pre_state,
		match_mode.pvp_aim_assist_mode,
		match_mode.pvp_allow_top_down,
		match_mode.pvp_table_model_id,
		match_mode.pvp_allow_custom_cue,
		match_mode.race_to,
		match_mode.alternate_break,
		match_mode.series.match_id
	)
	tmp_mode.import_authoritative_state(match_mode.export_authoritative_state(), pre_state)
	var turn_res := tmp_mode.evaluate_turn(summary, final_state)
	return {
		"summary": summary,
		"final_state": tmp_mode.current_state.duplicate(true),
		"turn_result": turn_res.duplicate(true),
		"match_state": tmp_mode.export_authoritative_state(),
	}


func _trigger_lan_pvp_shot(custom_speed: float, from_ai: bool) -> Dictionary:
	if from_ai or phase == PlayPhase.REMOTE_WAIT or _pvp_awaiting_shot_commit:
		return {}
	if match_mode.stage != SeriesState.MatchStage.PLAYING:
		return {}
	if match_mode.current_turn != _pvp_local_side:
		return {}
	if phase == PlayPhase.SETTLING:
		_finish_settling()

	var speed := preset_power if custom_speed < 0.0 else clampf(custom_speed, MIN_POWER, MAX_POWER)
	CrashDiag.mark("PVP_TRIGGER_SHOT", "spd=%.2f yaw=%.3f host=%s" % [speed, aim_yaw, str(lan_session != null and lan_session.is_host())], true)
	_update_cue_clearance()
	var stroke_res: Dictionary = {}
	if input_router != null:
		stroke_res = input_router.consume_last_stroke_result()
	var intended_shot := build_shot_input(speed)
	if from_ai:
		intended_shot["elevation_deg"] = _ai_elevation_deg
	var shot_input := intended_shot.duplicate(true)
	if _effective_realistic_stroke and not stroke_res.is_empty():
		var yaw_err := float(stroke_res.get("yaw_error_rad", 0.0))
		if is_finite(yaw_err):
			shot_input["aim_yaw"] = float(intended_shot["aim_yaw"]) + yaw_err
	_pending_pvp_intended_shot = intended_shot.duplicate(true)
	_pending_pvp_intended_shot["user_elevation_deg"] = user_elevation_deg
	preset_power = speed
	match_mode.record_session_assist_used(aim_assist.get_mode_id())
	match_mode.record_stroke_mode_used(_effective_realistic_stroke)
	if camera_rig != null and (camera_rig.mode == CameraRig.Mode.TOP_DOWN or camera_rig.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN):
		match_mode.record_top_down_used()
	if lan_session != null:
		lan_session.send_aim_sync(_build_local_aim_sync_payload(), true)

	var local_cue := _pvp_local_cue_id if match_mode.pvp_allow_custom_cue else EquipmentCatalog.DEFAULT_CUE_ID
	var local_tip := _pvp_local_tip_id if match_mode.pvp_allow_custom_cue else EquipmentCatalog.DEFAULT_TIP_ID

	if lan_session != null and lan_session.is_host():
		if _active_table_id != match_mode.pvp_table_model_id or _active_cue_id != local_cue or _active_tip_id != local_tip:
			_apply_equipment_internal(match_mode.pvp_table_model_id, local_cue, local_tip, false)
		var auth := _evaluate_pvp_shot_authoritative(shot_input, current_state)
		if auth.has("error"):
			hud.show_banner("击球模拟失败，请重试", Color(1.0, 0.42, 0.36), 1.8)
			return auth
		_pvp_shot_seq += 1
		var auth_final: Dictionary = auth["final_state"]
		var auth_turn_res: Dictionary = auth["turn_result"]
		var auth_match_state: Dictionary = auth["match_state"]
		_pvp_pending_commit = {
			"shot_input": shot_input.duplicate(true),
			"final_state": auth_final,
			"turn_result": auth_turn_res,
			"match_state": auth_match_state,
			"shot_seq": _pvp_shot_seq,
			"cue_id": local_cue,
			"tip_id": local_tip,
		}
		lan_session.send_shot_commit(shot_input, auth_final, auth_turn_res, auth_match_state, _pvp_shot_seq, local_cue, local_tip)
		_start_pvp_shot_playback(shot_input, auth["summary"] as Dictionary, true)
		return auth["summary"] as Dictionary

	if lan_session != null and lan_session.is_guest():
		_pvp_awaiting_shot_commit = true
		aim_assist.clear()
		if not lan_session.send_shot_request(shot_input, match_mode.turn_index, local_cue, local_tip):
			_pvp_awaiting_shot_commit = false
			hud.show_banner("发送击球请求失败，请检查局域网连接", Color(1.0, 0.42, 0.36), 2.0)
			return {}
		_sync_mobile_and_input_state()
		return {"queued": true}

	return {}


func _on_lan_shot_requested(shot_input: Dictionary, turn_index: int) -> void:
	_on_lan_shot_requested_with_equipment(
		shot_input,
		turn_index,
		EquipmentCatalog.DEFAULT_CUE_ID,
		EquipmentCatalog.DEFAULT_TIP_ID
	)


func _on_lan_shot_requested_with_equipment(
	shot_input: Dictionary,
	_turn_index: int,
	remote_cue_id: String,
	remote_tip_id: String
) -> void:
	if app_mode != AppMode.LAN_PVP or lan_session == null or not lan_session.is_host():
		return
	if match_mode.stage != SeriesState.MatchStage.PLAYING:
		return
	if phase != PlayPhase.REMOTE_WAIT:
		return
	if match_mode.current_turn != MatchMode.SIDE_GUEST:
		return

	var auth_cue := remote_cue_id if match_mode.pvp_allow_custom_cue else EquipmentCatalog.DEFAULT_CUE_ID
	var auth_tip := remote_tip_id if match_mode.pvp_allow_custom_cue else EquipmentCatalog.DEFAULT_TIP_ID
	if not EquipmentCatalog.is_valid_cue_id(auth_cue):
		auth_cue = EquipmentCatalog.DEFAULT_CUE_ID
	if not EquipmentCatalog.is_valid_tip_id(auth_tip):
		auth_tip = EquipmentCatalog.DEFAULT_TIP_ID

	_apply_equipment_internal(match_mode.pvp_table_model_id, auth_cue, auth_tip, false)

	var clean_shot := {
		"cue_ball_id": 0,
		"aim_yaw": float(shot_input.get("aim_yaw", _remote_aim_yaw)),
		"speed": clampf(float(shot_input.get("speed", 3.0)), MIN_POWER, MAX_POWER),
		"tip_x": clampf(float(shot_input.get("tip_x", 0.0)), -MAX_TIP_RADIUS, MAX_TIP_RADIUS),
		"tip_y": clampf(float(shot_input.get("tip_y", 0.0)), -MAX_TIP_RADIUS, MAX_TIP_RADIUS),
		"elevation_deg": clampf(float(shot_input.get("elevation_deg", 3.0)), 3.0, 65.0),
	}
	var auth := _evaluate_pvp_shot_authoritative(clean_shot, current_state)
	if auth.has("error"):
		return
	_pvp_shot_seq += 1
	var auth_final: Dictionary = auth["final_state"]
	var auth_turn_res: Dictionary = auth["turn_result"]
	var auth_match_state: Dictionary = auth["match_state"]
	_pvp_pending_commit = {
		"shot_input": clean_shot.duplicate(true),
		"final_state": auth_final,
		"turn_result": auth_turn_res,
		"match_state": auth_match_state,
		"shot_seq": _pvp_shot_seq,
		"cue_id": auth_cue,
		"tip_id": auth_tip,
	}
	lan_session.send_shot_commit(clean_shot, auth_final, auth_turn_res, auth_match_state, _pvp_shot_seq, auth_cue, auth_tip)
	_start_pvp_shot_playback(clean_shot, auth["summary"] as Dictionary, false)


func _on_lan_shot_committed(payload: Dictionary) -> void:
	if app_mode != AppMode.LAN_PVP or lan_session == null or not lan_session.is_guest():
		return
	if match_mode.stage != SeriesState.MatchStage.PLAYING:
		return
	_pvp_awaiting_shot_commit = false
	_pvp_pending_commit = payload.duplicate(true)
	var commit_cue := str(payload.get("cue_id", EquipmentCatalog.DEFAULT_CUE_ID))
	var commit_tip := str(payload.get("tip_id", EquipmentCatalog.DEFAULT_TIP_ID))
	if not match_mode.pvp_allow_custom_cue:
		commit_cue = EquipmentCatalog.DEFAULT_CUE_ID
		commit_tip = EquipmentCatalog.DEFAULT_TIP_ID
	if not EquipmentCatalog.is_valid_cue_id(commit_cue):
		commit_cue = EquipmentCatalog.DEFAULT_CUE_ID
	if not EquipmentCatalog.is_valid_tip_id(commit_tip):
		commit_tip = EquipmentCatalog.DEFAULT_TIP_ID
	_apply_equipment_internal(match_mode.pvp_table_model_id, commit_cue, commit_tip, false)

	var shot_in_var: Variant = payload.get("shot_input", {})
	var shot_in: Dictionary = shot_in_var if shot_in_var is Dictionary else {}
	var summary := sim_bridge.simulate_shot(current_state, shot_in)
	if summary.is_empty() or summary.has("error"):
		_apply_pvp_post_shot_commit({})
		return
	var is_local_shooter := (match_mode.current_turn == _pvp_local_side)
	_start_pvp_shot_playback(shot_in, summary, is_local_shooter)


func _start_pvp_shot_playback(shot_input: Dictionary, summary: Dictionary, is_local_shooter: bool) -> void:
	_set_peek_crouch(false)
	if _error_review_active:
		_error_review_active = false
		aim_assist.clear_error_comparison()
		_refresh_post_shot_ui_state()
	_is_coach_demo_playback = false
	_ai_shot_in_flight = false
	_pvp_shot_by_local = is_local_shooter
	_remote_bih_active = false
	_hide_ball_in_hand_visuals()

	if is_local_shooter:
		_last_pre_shot_state = current_state.duplicate(true)
		_last_intended_shot = _pending_pvp_intended_shot.duplicate(true) if not _pending_pvp_intended_shot.is_empty() else shot_input.duplicate(true)
		if not _last_intended_shot.has("user_elevation_deg"):
			_last_intended_shot["user_elevation_deg"] = user_elevation_deg
		_pending_pvp_intended_shot.clear()
		_last_executed_shot = shot_input.duplicate(true)
		_last_executed_shot["user_elevation_deg"] = float(_last_intended_shot.get("user_elevation_deg", user_elevation_deg))
		_last_shot_was_local_player = true
	else:
		_pending_pvp_intended_shot.clear()
		_last_shot_was_local_player = false

	var shot_yaw := float(shot_input.get("aim_yaw", aim_yaw if is_local_shooter else _remote_aim_yaw))
	var shot_speed := clampf(float(shot_input.get("speed", preset_power)), MIN_POWER, MAX_POWER)
	var shot_tx := float(shot_input.get("tip_x", 0.0))
	var shot_ty := float(shot_input.get("tip_y", 0.0))
	var shot_elev := clampf(float(shot_input.get("elevation_deg", 3.0)), 3.0, 65.0)

	_cue_pos_at_shot = _get_cue_pos()
	var preview_target := _cue_pos_at_shot + Vector3(cos(shot_yaw), 0.0, sin(shot_yaw)) * 0.90
	_last_target_ball_id = -1
	if is_local_shooter:
		if aim_assist.uses_physics_preview():
			var pv := aim_assist.get_last_preview()
			if not pv.is_empty() and int(pv.get("first_contact_ball_id", -1)) > 0:
				_last_target_ball_id = int(pv.get("first_contact_ball_id", -1))
				var g_arr: Variant = pv.get("ghost_ball_pos", [])
				if g_arr is Array and (g_arr as Array).size() >= 3:
					var ga := g_arr as Array
					preview_target = Vector3(float(ga[0]), float(ga[1]), float(ga[2]))
		else:
			var geo := aim_assist.get_last_geometric()
			if bool(geo.get("has_ball_hit", false)):
				_last_target_ball_id = int(geo.get("hit_ball_id", -1))
				var g_pos_var: Variant = geo.get("ghost_pos", null)
				if g_pos_var is Vector3:
					preview_target = g_pos_var as Vector3
	_last_contact_pos = preview_target
	_has_last_contact_pos = true

	_pending_shot_summary = summary.duplicate(true)
	_last_shot_input = shot_input.duplicate(true)
	_shot_pots_in_stroke = 0
	_shot_had_object_pot = false
	_shot_scratched = false
	_shot_callouts.clear()
	_shot_hot_tier_upgraded = false
	_shot_is_opening_break = (match_mode.is_break_shot and is_local_shooter)

	voice.reset_queued_sequence()
	if is_local_shooter:
		voice.stop_voice()
	_reset_aim_idle_timer()

	var ratio := clampf((shot_speed - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0)
	if not is_local_shooter:
		cue_visual.update_transform(true, _cue_pos_at_shot, shot_yaw, shot_elev, shot_tx, shot_ty, ratio, 0.0)
	var pull := 0.025 + ratio * 0.28
	cue_visual.trigger_strike(pull)
	audio.play_cue_strike(shot_speed, _cue_pos_at_shot)
	if haptics != null and is_local_shooter:
		haptics.play_cue_strike(shot_speed)
	if shot_speed >= 7.8 and camera_rig != null and not is_vr_mode:
		var pvp_break_imp := clampf((shot_speed - 6.0) / 4.5, 0.0, 1.0)
		camera_rig.add_trauma_shake(clampf(pvp_break_imp * 0.38, 0.15, 0.42), 0.18)
	_emit_strike_chalk_vfx(_cue_pos_at_shot, shot_yaw, shot_speed, shot_tx, shot_ty)
	aim_assist.clear()
	camera_rig.begin_shot(_cue_pos_at_shot, shot_yaw, preview_target)
	phase = PlayPhase.SIMULATING
	_sim_hud_accum_t = 0.0
	_playback_token = shot_sandbox.make_token()
	_begin_dramatic_playback(current_state, false, true)
	replay_ctrl.start(summary, false)
	_refresh_hud()


func _apply_pvp_post_shot_commit(summary: Dictionary) -> void:
	var commit := _pvp_pending_commit
	_pvp_pending_commit = {}
	var auth_match_state_var: Variant = commit.get("match_state", {})
	var auth_match_state: Dictionary = auth_match_state_var if auth_match_state_var is Dictionary else {}
	var auth_final_var: Variant = commit.get("final_state", {})
	var auth_final: Dictionary = auth_final_var if auth_final_var is Dictionary else {}
	var auth_turn_var: Variant = commit.get("turn_result", {})
	var auth_turn_res: Dictionary = auth_turn_var if auth_turn_var is Dictionary else {}

	if not auth_match_state.is_empty():
		match_mode.import_authoritative_state(auth_match_state, auth_final, auth_turn_res)
		current_state = match_mode.current_state.duplicate(true)
	else:
		var fallback_final: Dictionary = summary.get("final_state", {})
		if fallback_final.is_empty():
			fallback_final = _last_simulated_final_state()
		if fallback_final.is_empty():
			fallback_final = current_state
		current_state = match_mode.on_shot_completed(summary, fallback_final)

	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	if not summary.is_empty():
		_build_shot_summary_text(summary)

	var turn_res: Dictionary = match_mode.last_turn_result
	var shooter := int(turn_res.get("shooter", _pvp_local_side if _pvp_shot_by_local else (1 - _pvp_local_side)))
	var next_turn := int(turn_res.get("next_turn", match_mode.current_turn))
	var foul := bool(turn_res.get("foul", false))
	var match_over := bool(turn_res.get("match_over", match_mode.match_over))
	var bih_req := bool(turn_res.get("ball_in_hand_required", match_mode.ball_in_hand_required))
	var legal_pots: Array = turn_res.get("legal_pots", [])

	if shooter == _pvp_local_side:
		if legal_pots.is_empty() or foul or _shot_scratched or match_mode.last_scratched:
			_reset_hot_hand_chain(false)

	var snap := match_mode.get_match_snapshot()
	var b_text := str(turn_res.get("banner_text", ""))
	var b_col: Color = turn_res.get("banner_color", Color(0.42, 0.90, 0.98))

	_finalize_post_shot_analysis(summary)
	if shooter == _pvp_local_side:
		_settle_shot_progress_event(summary, true, turn_res, shooter)

	if match_mode.stage == SeriesState.MatchStage.FRAME_RESULT:
		var frame_win_side := int(turn_res.get("frame_winner_side", match_mode.last_frame_winner_side))
		var local_won_frame := (frame_win_side == _pvp_local_side)
		var local_name := match_mode.host_name if _pvp_local_side == MatchMode.SIDE_HOST else match_mode.guest_name
		var opp_name := match_mode.guest_name if _pvp_local_side == MatchMode.SIDE_HOST else match_mode.host_name
		var local_frames := match_mode.player_frames if _pvp_local_side == MatchMode.SIDE_HOST else match_mode.ai_frames
		var remote_frames := match_mode.ai_frames if _pvp_local_side == MatchMode.SIDE_HOST else match_mode.player_frames
		var next_f := match_mode.frame_index + 1
		var next_breaker := match_mode.series.compute_breaker_for_frame(next_f)
		var is_bnr := bool(turn_res.get("is_break_and_run", false))
		var is_ro := bool(turn_res.get("is_run_out", false))
		var is_fro := bool(turn_res.get("is_full_run_out", false))
		var clear_badge := ""
		if local_won_frame:
			if is_bnr:
				clear_badge = "★ 炸清！"
			elif is_fro:
				clear_badge = "★ 全接清！"
			elif is_ro:
				clear_badge = "★ 接清！"
		_remote_hud_status = ""
		hud.update_match_hud(snap, "", _format_pvp_rtt())
		if not b_text.is_empty():
			hud.show_banner(b_text, b_col, 3.0)
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
			mobile_ctrl.set_bih_cancel_allowed(true)
		if coach_avatar != null:
			coach_avatar.trigger_reaction("cheer" if local_won_frame else "tease")
		voice.play_pvp_result(local_won_frame)
		var l_ready := lan_session != null and lan_session.local_frame_ready and lan_session.frame_ready_for_frame == match_mode.frame_index
		var p_ready := lan_session != null and lan_session.peer_frame_ready and lan_session.frame_ready_for_frame == match_mode.frame_index
		_pending_frame_result_info = {
			"is_pvp": true,
			"local_side": _pvp_local_side,
			"player_won": local_won_frame,
			"winner_side": frame_win_side,
			"player_frames": match_mode.player_frames,
			"ai_frames": match_mode.ai_frames,
			"local_frames": local_frames,
			"remote_frames": remote_frames,
			"race_to": match_mode.race_to,
			"frame_index": match_mode.frame_index,
			"next_frame": next_f,
			"next_breaker_side": next_breaker,
			"next_breaker_name": "你" if next_breaker == _pvp_local_side else opp_name,
			"local_name": local_name,
			"remote_name": opp_name,
			"opponent_name": opp_name,
			"win_reason": str(turn_res.get("frame_win_reason", match_mode.last_frame_win_reason)),
			"is_break_and_run": is_bnr and local_won_frame,
			"is_run_out": is_ro and local_won_frame,
			"clear_badge": clear_badge,
			"has_critical_miss": false,
			"local_ready": l_ready,
			"peer_ready": p_ready,
		}
		_pending_frame_over = true
		_pending_match_over = false
		phase = PlayPhase.SETTLING
		_settle_timer = 1.05
		_settle_token = shot_sandbox.make_token()
		_refresh_hud()
		return

	if match_over or match_mode.stage == SeriesState.MatchStage.MATCH_RESULT:
		var local_won := (int(turn_res.get("winner_side", match_mode.winner_side)) == _pvp_local_side)
		progress_store.record_pvp_result(local_won)
		_remote_hud_status = ""
		hud.update_match_hud(snap, "", _format_pvp_rtt())
		if not b_text.is_empty():
			hud.show_banner(b_text, b_col, 3.0)
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
			mobile_ctrl.set_bih_cancel_allowed(true)
		if coach_avatar != null:
			coach_avatar.trigger_reaction("celebrate" if local_won else "tease")
		voice.play_pvp_result(local_won)
		_pending_frame_over = false
		_pending_match_over = true
		phase = PlayPhase.SETTLING
		_settle_timer = 1.25
		_settle_token = shot_sandbox.make_token()
		_refresh_hud()
		return

	if next_turn == _pvp_local_side:
		var local_cue := _pvp_local_cue_id if match_mode.pvp_allow_custom_cue else EquipmentCatalog.DEFAULT_CUE_ID
		var local_tip := _pvp_local_tip_id if match_mode.pvp_allow_custom_cue else EquipmentCatalog.DEFAULT_TIP_ID
		if _active_table_id != match_mode.pvp_table_model_id or _active_cue_id != local_cue or _active_tip_id != local_tip:
			_apply_equipment_internal(match_mode.pvp_table_model_id, local_cue, local_tip, false)
		_remote_hud_status = ""
		hud.update_match_hud(snap, "", _format_pvp_rtt())
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
		var turn_banner := ""
		if shooter == _pvp_local_side:
			if not b_text.is_empty():
				hud.show_banner(b_text, b_col, 2.8)
			_queue_coach_pot_reaction(summary, false)
		else:
			voice.play_pvp_your_turn(bih_req)
			if haptics != null:
				haptics.play_turn_notify(bih_req)
			if coach_avatar != null:
				coach_avatar.trigger_reaction("cheer" if bih_req else "talk")
			var foul_reason := str(turn_res.get("foul_reason", ""))
			if bih_req:
				turn_banner = ("★ 轮到你了！对方%s · 获得自由球" % foul_reason) if not foul_reason.is_empty() else "★ 轮到你了！对方犯规获得自由球"
			else:
				turn_banner = "★ 轮到你了！轮到你出杆"

		camera_rig.end_shot()
		user_elevation_deg = 3.0
		if bih_req:
			replay_ctrl.stop()
			phase = PlayPhase.AIMING
			_update_cue_clearance()
			if not is_vr_mode:
				if _is_top_down_allowed():
					camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)
					table_builder.set_canopy_visible(false)
					_record_top_down_if_playing()
				else:
					camera_rig.set_mode(CameraRig.Mode.ORBIT)
					table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
			_enter_ball_in_hand(true, true)
			if not turn_banner.is_empty():
				hud.show_banner(turn_banner, Color(0.32, 0.98, 0.72), 3.2)
		else:
			camera_rig.set_mode(CameraRig.Mode.AIM)
			phase = PlayPhase.AIMING
			_reset_aim_idle_timer()
			var next_yaw_local: Variant = _compute_nearest_legal_target_yaw(_pvp_local_side)
			if next_yaw_local != null:
				aim_yaw = float(next_yaw_local)
			_update_cue_clearance()
			_preview_dirty = true
			if not turn_banner.is_empty():
				hud.show_banner(turn_banner, Color(0.32, 0.98, 0.72), 3.0)
			_refresh_hud()
	else:
		if not b_text.is_empty():
			hud.show_banner(b_text, b_col, 2.8)
		if shooter == _pvp_local_side:
			if foul or _shot_scratched or match_mode.last_scratched:
				voice.queue_pvp_opp_turn()
			else:
				voice.play_pvp_opp_turn()
		camera_rig.end_shot()
		_set_peek_crouch(false)
		phase = PlayPhase.REMOTE_WAIT
		_remote_aim_charging = false
		_remote_aim_power_ratio = 0.0
		_remote_aim_target_power_ratio = 0.0
		_remote_bih_active = false
		_remote_hud_status = "等待对手…"
		var opp_side := 1 - _pvp_local_side
		var opp_yaw: Variant = _compute_nearest_legal_target_yaw(opp_side)
		if opp_yaw != null:
			_remote_aim_yaw = float(opp_yaw)
			_remote_aim_target_yaw = float(opp_yaw)
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(true)
		aim_assist.clear()
		if camera_rig.mode == CameraRig.Mode.AIM:
			camera_rig.set_mode(CameraRig.Mode.ORBIT)
		hud.update_match_hud(snap, _remote_hud_status, _format_pvp_rtt())
		_refresh_hud()


func _on_pvp_frame_ready_requested() -> void:
	request_lan_frame_ready()


func request_lan_frame_ready() -> bool:
	if app_mode != AppMode.LAN_PVP or lan_session == null or not lan_session.is_connected_to_peer():
		return false
	if match_mode == null or match_mode.stage != SeriesState.MatchStage.FRAME_RESULT:
		return false
	if phase == PlayPhase.SIMULATING:
		return false
	if phase == PlayPhase.SETTLING and _pending_frame_over:
		_finish_settling()
	var ok := lan_session.send_frame_ready(match_mode.frame_index)
	if not ok:
		return false
	if menu_ctrl != null and menu_ctrl.is_frame_result_visible():
		menu_ctrl.update_pvp_frame_ready(
			lan_session.local_frame_ready,
			lan_session.peer_frame_ready,
			match_mode.frame_index + 1
		)
	if lan_session.is_host():
		_try_host_advance_pvp_frame()
	return true


func get_lan_series_state() -> Dictionary:
	var sess_mid := lan_session.match_id if lan_session != null else ""
	var mode_mid := match_mode.series.match_id if (match_mode != null and match_mode.series != null) else ""
	var resolved_mid := mode_mid if not mode_mid.is_empty() else sess_mid
	var cur_frame := match_mode.frame_index if match_mode != null else (lan_session.frame_index if lan_session != null else 1)
	var l_ready := (
		lan_session != null
		and lan_session.local_frame_ready
		and lan_session.frame_ready_for_frame == cur_frame
	)
	var p_ready := (
		lan_session != null
		and lan_session.peer_frame_ready
		and lan_session.frame_ready_for_frame == cur_frame
	)
	return {
		"match_id": resolved_mid,
		"race_to": match_mode.race_to if match_mode != null else (lan_session.race_to if lan_session != null else 1),
		"frame_index": cur_frame,
		"shot_index": lan_session.shot_index if lan_session != null else 0,
		"stage": match_mode.stage if match_mode != null else SeriesState.MatchStage.PLAYING,
		"player_frames": match_mode.player_frames if match_mode != null else 0,
		"ai_frames": match_mode.ai_frames if match_mode != null else 0,
		"local_ready": l_ready,
		"peer_ready": p_ready,
		"stale_rejected": lan_session.stale_packets_rejected if lan_session != null else 0,
		"breaker_side": match_mode.breaker_side if match_mode != null else 0,
	}


func _on_lan_frame_ready_state_changed(completed_frame_index: int, local_ready: bool, peer_ready: bool) -> void:
	if app_mode != AppMode.LAN_PVP:
		return
	if not _pending_frame_result_info.is_empty():
		_pending_frame_result_info["local_ready"] = local_ready
		_pending_frame_result_info["peer_ready"] = peer_ready
	if menu_ctrl != null and menu_ctrl.is_frame_result_visible():
		menu_ctrl.update_pvp_frame_ready(local_ready, peer_ready, completed_frame_index + 1)
	if lan_session != null and lan_session.is_host() and local_ready and peer_ready:
		_try_host_advance_pvp_frame()


func _try_host_advance_pvp_frame() -> bool:
	if app_mode != AppMode.LAN_PVP:
		return false
	if lan_session == null or not lan_session.is_host() or not lan_session.is_connected_to_peer():
		return false
	if match_mode == null or match_mode.stage != SeriesState.MatchStage.FRAME_RESULT:
		return false
	if phase == PlayPhase.SIMULATING:
		return false
	if not lan_session.are_both_frame_ready():
		return false

	var next_frame := match_mode.frame_index + 1
	var next_breaker := match_mode.series.compute_breaker_for_frame(next_frame)
	var fresh_rack := sim_bridge.get_rack_state("chinese_8ball")
	if not lan_session.send_frame_next(next_frame, next_breaker, fresh_rack, match_mode.player_frames, match_mode.ai_frames):
		return false
	var advanced_state := match_mode.advance_pvp_frame(next_frame, next_breaker, fresh_rack)
	if advanced_state.is_empty():
		return false
	_apply_lan_new_frame_visuals(next_frame, next_breaker)
	return true


func _on_lan_frame_next_received(payload: Dictionary) -> void:
	if app_mode != AppMode.LAN_PVP or lan_session == null or not lan_session.is_guest():
		return
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	var next_frame := int(payload.get("frame_index", match_mode.frame_index + 1))
	var next_breaker := 1 if int(payload.get("breaker_side", 0)) == 1 else 0
	var init_state_var: Variant = payload.get("initial_state", {})
	var initial_state: Dictionary = init_state_var if init_state_var is Dictionary else {}
	if payload.has("host_frames"):
		var hf := maxi(0, int(payload.get("host_frames", match_mode.player_frames)))
		if hf > match_mode.player_frames:
			match_mode.series.player_frames = hf
			match_mode.player_frames = hf
	if payload.has("guest_frames"):
		var gf := maxi(0, int(payload.get("guest_frames", match_mode.ai_frames)))
		if gf > match_mode.ai_frames:
			match_mode.series.ai_frames = gf
			match_mode.ai_frames = gf
	var advanced_state := match_mode.advance_pvp_frame(next_frame, next_breaker, initial_state)
	if advanced_state.is_empty():
		return
	_apply_lan_new_frame_visuals(next_frame, next_breaker)


func _apply_lan_new_frame_visuals(next_frame: int, next_breaker: int) -> void:
	_cancel_active_actions()
	shot_sandbox.invalidate_tokens()
	_pending_frame_over = false
	_pending_frame_result_info = {}
	_pending_match_over = false
	_pending_shot_summary = {}
	_saved_state_for_replay = {}
	_pvp_awaiting_shot_commit = false
	_pvp_pending_commit = {}
	_pvp_shot_by_local = true
	_pvp_shot_seq = 0
	_bih_mandatory = false
	_critical_miss_record = {}
	_clear_post_shot_analysis_ui(true)
	_reset_hot_hand_chain(true)
	_reset_aim_idle_timer()
	voice.stop_voice()
	shot_history.clear()

	var local_cue := _pvp_local_cue_id if match_mode.pvp_allow_custom_cue else EquipmentCatalog.DEFAULT_CUE_ID
	var local_tip := _pvp_local_tip_id if match_mode.pvp_allow_custom_cue else EquipmentCatalog.DEFAULT_TIP_ID
	if _active_table_id != match_mode.pvp_table_model_id or _active_cue_id != local_cue or _active_tip_id != local_tip:
		_apply_equipment_internal(match_mode.pvp_table_model_id, local_cue, local_tip, false)
	_apply_rule_policy(match_mode.rule_policy, match_mode.pvp_aim_assist_mode)

	current_state = match_mode.current_state.duplicate(true)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	var def_yaw := _compute_default_aim_yaw(current_state)
	aim_yaw = def_yaw
	preset_power = 7.8
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true

	_remote_aim_yaw = def_yaw
	_remote_aim_target_yaw = def_yaw
	_remote_aim_elev = 3.0
	_remote_aim_target_elev = 3.0
	_remote_aim_tip_x = 0.0
	_remote_aim_tip_y = 0.0
	_remote_aim_power_ratio = 0.0
	_remote_aim_target_power_ratio = 0.0
	_remote_aim_charging = false
	_remote_bih_active = false
	_remote_aim_has_data = false

	menu_ctrl.hide_all()
	sand_table.clear_all()
	var caps := _build_effective_hud_capabilities()
	hud.set_coach_guide(false)
	hud.apply_capabilities(caps)
	hud.set_hud_visible(true)
	hud.set_match_hud_visible(true)
	if mobile_ctrl != null:
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.apply_capabilities(caps)
		mobile_ctrl.set_bih_cancel_allowed(true)

	if coach_avatar != null:
		coach_avatar.cancel_pve_action(true)
		coach_avatar.set_app_context("aiming")
		coach_avatar.trigger_reaction("talk")

	var local_breaks := (next_breaker == _pvp_local_side)
	var opp_name := match_mode.guest_name if _pvp_local_side == MatchMode.SIDE_HOST else match_mode.host_name
	var local_f := match_mode.player_frames if _pvp_local_side == MatchMode.SIDE_HOST else match_mode.ai_frames
	var remote_f := match_mode.ai_frames if _pvp_local_side == MatchMode.SIDE_HOST else match_mode.player_frames
	_last_shot_summary_text = "局域网对战 第 %d 局 (%d:%d · 抢%d) — %s开球" % [
		next_frame,
		local_f,
		remote_f,
		match_mode.race_to,
		"你" if local_breaks else opp_name,
	]

	if local_breaks:
		phase = PlayPhase.AIMING
		_remote_hud_status = ""
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
		camera_rig.set_mode(CameraRig.Mode.AIM)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		voice.play_pvp_your_turn(false)
		if haptics != null:
			haptics.play_turn_notify(false)
		hud.show_banner("★ 第 %d 局开始！轮到你开球（%d : %d）" % [next_frame, local_f, remote_f], Color(0.32, 0.96, 0.72), 3.0)
	else:
		phase = PlayPhase.REMOTE_WAIT
		_remote_hud_status = "等待对手开球"
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(true)
		aim_assist.clear()
		camera_rig.set_mode(CameraRig.Mode.ORBIT)
		camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
		voice.play_pvp_opp_turn()
		hud.show_banner("◆ 第 %d 局开始！等待 %s 开球（%d : %d）" % [next_frame, opp_name, local_f, remote_f], Color(1.0, 0.82, 0.32), 3.0)

	hud.update_match_hud(match_mode.get_match_snapshot(), _remote_hud_status, _format_pvp_rtt())
	if table_builder != null:
		table_builder.apply_venue_theme(VenueEnvironmentBuilder.venue_id_for_table_id(_active_table_id))
		table_builder.set_overhead_fixture_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
	if _boot_completed and audio != null:
		audio.play_ui_match_start()
	_refresh_hud()
	_sync_mobile_and_input_state()


func _on_pvp_rematch_requested() -> void:
	if app_mode != AppMode.LAN_PVP or lan_session == null or not lan_session.is_connected_to_peer():
		return
	lan_session.send_rematch_vote(true)


func _on_lan_rematch_state_changed(local_ready: bool, peer_ready: bool) -> void:
	if menu_ctrl != null:
		menu_ctrl.update_pvp_rematch_status(local_ready, peer_ready)
	if app_mode == AppMode.LAN_PVP and local_ready and peer_ready and lan_session != null and lan_session.is_host():
		var next_starter := 1 - match_mode.series.first_breaker_side
		lan_session.reset_rematch_votes()
		_pvp_match_seq += 1
		var initial_state := sim_bridge.get_rack_state("chinese_8ball")
		if lan_session.send_match_start(next_starter, initial_state, _pvp_match_seq):
			enter_lan_pvp_match({
				"match_id": lan_session.match_id,
				"starter_side": next_starter,
				"initial_state": initial_state,
				"match_seq": _pvp_match_seq,
				"host_name": lan_session.local_name,
				"guest_name": lan_session.peer_name,
				"aim_assist_mode": lan_session.aim_assist_mode,
				"aim_assist_level": lan_session.aim_assist_level,
				"allow_top_down": lan_session.allow_top_down,
				"table_model_id": lan_session.table_model_id,
				"allow_custom_cue": lan_session.allow_custom_cue,
				"race_to": lan_session.race_to,
				"alternate_break": lan_session.alternate_break,
			})


func _on_graphics_settings_changed() -> void:
	var cloth_changed := (graphics_settings.cloth_theme != _last_applied_cloth_theme)
	_last_applied_cloth_theme = graphics_settings.cloth_theme
	_sync_ui_scale_index_from_settings()
	graphics_mgr.apply_all(graphics_settings)
	if music != null:
		music.set_lobby_theme_mode(graphics_settings.lobby_theme_mode)
		if menu_ctrl != null:
			menu_ctrl.set_lobby_track_info(music.get_current_track_info(), music.is_lobby_vocal_active())
	if not cloth_changed and table_builder != null and sim_bridge != null and sim_bridge.is_ready():
		var active_prof := sim_bridge.get_active_physics_profile()
		var table_p: Variant = active_prof.get("table_profile", {})
		if table_p is Dictionary and not (table_p as Dictionary).is_empty():
			table_builder.apply_table_model(table_p as Dictionary)
			_sync_ball_contact_ao()


func _on_settings_menu_closed() -> void:
	graphics_settings.save_settings()
	if _boot_completed and not _suppress_modal_close_sfx:
		_play_ui_back_fx()
	_sync_mobile_and_input_state()


func _on_next_music_requested() -> void:
	if music == null:
		return
	if not graphics_settings.music_enabled:
		graphics_settings.set_value("music_enabled", true)
		graphics_mgr.apply_all(graphics_settings)
		if settings_menu != null and settings_menu.is_open():
			settings_menu.refresh_from_settings()
		graphics_settings.save_settings()
	if app_mode == AppMode.MENU and music.is_lobby_vocal_active():
		music.next_lobby_track()
	else:
		music.next_track()
	hud.show_banner("♪ 正在播放：" + music.get_current_track_display(), Color(0.98, 0.86, 0.50), 2.2)


func _on_next_lobby_track_requested() -> void:
	if music == null:
		return
	if not graphics_settings.music_enabled:
		graphics_settings.set_value("music_enabled", true)
		graphics_mgr.apply_all(graphics_settings)
		if settings_menu != null and settings_menu.is_open():
			settings_menu.refresh_from_settings()
		graphics_settings.save_settings()
	music.next_lobby_track()
	if audio != null:
		audio.play_ui_tab()
	if haptics != null:
		haptics.pulse_ui_tab()


func _on_stroke_mode_changed(mode: String) -> void:
	graphics_settings.set_stroke_mode(mode)
	_sync_stroke_and_miscue_runtime()


func _on_miscue_enabled_changed(enabled: bool) -> void:
	graphics_settings.set_miscue_enabled(enabled)
	_sync_stroke_and_miscue_runtime()


func _on_thumb_arc_left_hand_changed(left_hand: bool) -> void:
	graphics_settings.set_thumb_arc_left_hand(left_hand)
	stroke_calibrator.set_left_hand_mirror(left_hand)


func _on_thumb_arc_calibrated(profile: Dictionary) -> void:
	graphics_settings.set_thumb_arc_profile(profile)
	stroke_calibrator.import_profile(profile)


func _on_thumb_arc_reset_requested() -> void:
	graphics_settings.reset_thumb_arc_profile()
	stroke_calibrator.reset_calibration()


func _on_dramatic_cam_mode_changed(mode: String) -> void:
	graphics_settings.set_dramatic_cam_mode(mode)
	dramatic_cam.set_mode(mode)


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
		var ao_arr := ball_manager.get_ball_ao_array()
		table_builder.update_ball_contact_ao(ao_arr, ball_manager.get_ball_ao_active_count())


func _emit_strike_chalk_vfx(cue_pos: Vector3, yaw: float, speed: float, tx: float, ty: float) -> void:
	if vfx == null:
		return
	var aim_dir := Vector3(cos(yaw), 0.0, sin(yaw))
	var ball_r := sim_bridge.get_ball_radius()
	var chalk_pos := cue_pos - aim_dir * (ball_r * 0.92) + Vector3(0.0, ty * ball_r * 0.5, 0.0)
	var spin_mag := Vector2(tx, ty).length()
	vfx.emit_chalk_puff(chalk_pos, aim_dir, speed, spin_mag)
	var power_ratio := clampf((speed - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0)
	var spin_norm := clampf(spin_mag / MAX_TIP_RADIUS, 0.0, 1.0)
	vfx.spawn_chalk_burst(chalk_pos, aim_dir, power_ratio, spin_norm)


# ---------------------------------------------------------------------------
# Per-Frame Simulation, Coach Demo, Camera & Overlays
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if music != null and voice != null:
		music.set_voice_ducking(voice.is_speaking())
	if coach_avatar != null and voice != null:
		coach_avatar.notify_voice_speaking(voice.is_speaking())
	if not sim_bridge.is_ready():
		return

	_update_opponent_portrait_frame()

	if is_vr_mode:
		if vr_session != null and vr_session.consume_pending_first_person_align():
			vr_session.snap_behind_cue_ball(vr_get_cue_ball_pos(), aim_yaw)
		if vr_cue_ctrl != null:
			vr_cue_ctrl.update_vr(delta)
		_sync_vr_world_ui(delta)

	if haptics != null and phase != PlayPhase.CHARGING:
		haptics.stop_power_bow_hold()

	if app_mode == AppMode.MENU and not _best_shot_replay_active:
		_set_aim_stub_hint_all("")
		audio.stop_rolling()
		camera_rig.update_menu_orbit(delta)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(false, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, 0.0, delta)
		if coach_avatar != null:
			coach_avatar.set_app_context("menu")
			coach_avatar.update_tracking(camera_rig.global_position, _get_cue_pos(), aim_yaw, Vector3.ZERO, false)
		return

	if _best_shot_replay_active:
		_set_aim_stub_hint_all("")
		if phase == PlayPhase.SIMULATING:
			var bt := replay_ctrl.advance(delta)
			if _best_shot_replay_active and phase == PlayPhase.SIMULATING:
				var bsample := sim_bridge.sample_last_shot(bt)
				if not bsample.is_empty():
					var b_eff_spd := replay_ctrl.get_effective_speed()
					ball_manager.apply_state(bsample, false, true, delta * b_eff_spd)
					_sync_ball_contact_ao()
					if dramatic_cam != null:
						var bd_res := dramatic_cam.update_frame(delta, replay_ctrl.physics_time, bsample.get("balls", []))
						replay_ctrl.set_dramatic_scale(float(bd_res.get("time_scale", 1.0)))
						camera_rig.set_dramatic_focus(
							bool(bd_res.get("active", false)),
							bd_res.get("focus_pos", Vector3.ZERO) as Vector3,
							float(bd_res.get("focus_intensity", 0.0))
						)
					var bmetrics := _compute_active_focus_and_speed(bsample)
					audio.update_rolling(float(bmetrics["total_speed"]), replay_ctrl.get_effective_speed())
					camera_rig.update_shot_camera(delta, bmetrics["focus"] as Vector3)
				else:
					camera_rig.update_shot_camera(delta, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
		else:
			audio.stop_rolling()
			if haptics != null:
				haptics.stop_rolling()
			camera_rig.update_shot_camera(delta, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
			if _best_shot_replay_hold_timer > 0.0:
				_best_shot_replay_hold_timer -= delta
				if _best_shot_replay_hold_timer <= 0.0:
					stop_best_shot_replay()
		table_builder.set_overhead_fixture_visible(true if is_vr_mode else (camera_rig.mode != CameraRig.Mode.TOP_DOWN and camera_rig.global_position.y < 1.20))
		cue_visual.update_transform(false, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, 0.0, delta)
		return

	if phase == PlayPhase.SAND_TABLE_BRIEF:
		_set_aim_stub_hint_all("")
		audio.stop_rolling()
		camera_rig.update_sand_table(delta, false)
		table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(false, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, 0.0, delta)
		if coach_avatar != null:
			coach_avatar.set_app_context("briefing")
			coach_avatar.update_tracking(camera_rig.global_position, _get_cue_pos(), aim_yaw, Vector3.ZERO, false)
		return

	if phase == PlayPhase.COACH_DEMO_PREP:
		_set_aim_stub_hint_all("")
		if not _demo_token.is_empty() and not shot_sandbox.is_token_valid(_demo_token):
			return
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
		_set_aim_stub_hint_all("")
		if not _demo_token.is_empty() and not shot_sandbox.is_token_valid(_demo_token):
			return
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
		_set_aim_stub_hint_all("")
		audio.stop_rolling()
		if not is_vr_mode:
			camera_rig.update_shot_camera(delta, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO)
		table_builder.set_canopy_visible(true if is_vr_mode else camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(false, _get_cue_pos(), aim_yaw, effective_elevation_deg, tip_x, tip_y, 0.0, delta)
		if coach_avatar != null:
			coach_avatar.set_app_context("result")
			coach_avatar.update_tracking(_get_active_viewer_pos(), _get_cue_pos(), aim_yaw, _last_contact_pos if _has_last_contact_pos else Vector3.ZERO, false)
		return

	if phase == PlayPhase.AI_THINKING:
		_set_aim_stub_hint_all("")
		if app_mode != AppMode.PVE_MATCH or match_mode.stage != SeriesState.MatchStage.PLAYING:
			return
		if not _ai_turn_token.is_empty() and not shot_sandbox.is_token_valid(_ai_turn_token):
			return
		audio.stop_rolling()
		_sync_input_router_context()
		_ai_think_elapsed += delta
		var think_done := ai_player.step_think(4)
		var cue_pos_t := _get_cue_pos()
		var coach_w_t := _get_coach_world_pos()
		if not is_vr_mode:
			camera_rig.update_ai_watch(coach_w_t, cue_pos_t, aim_yaw, delta)
			table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(false, cue_pos_t, aim_yaw, _ai_elevation_deg, tip_x, tip_y, 0.0, delta)
		if coach_avatar != null:
			coach_avatar.update_tracking(_get_active_viewer_pos(), cue_pos_t, aim_yaw, cue_pos_t, false)
		if think_done and _ai_think_elapsed >= 0.55:
			_ai_plan = ai_player.get_result()
			if bool(_ai_plan.get("used_ball_in_hand", false)):
				current_state = (_ai_plan.get("updated_state", current_state) as Dictionary).duplicate(true)
				match_mode.current_state = current_state.duplicate(true)
				match_mode.ball_in_hand_required = false
				ball_manager.apply_state(current_state, false)
				_sync_ball_contact_ao()
			var shot_in: Dictionary = _ai_plan.get("shot_input", {})
			aim_yaw = float(shot_in.get("aim_yaw", aim_yaw))
			tip_x = float(shot_in.get("tip_x", 0.0))
			tip_y = float(shot_in.get("tip_y", 0.0))
			_ai_elevation_deg = clampf(float(shot_in.get("elevation_deg", 3.0)), 3.0, 65.0)
			preset_power = clampf(float(shot_in.get("cue_speed_mps", shot_in.get("speed", 3.0))), MIN_POWER, MAX_POWER)
			_update_cue_clearance()
			_ai_elevation_deg = clampf(maxf(_ai_elevation_deg, min_elevation_deg), 3.0, 65.0)
			var cue_pos_now := _get_cue_pos()
			var tgt_id := int(_ai_plan.get("target_ball_id", -1))
			if tgt_id > 0 and ball_manager.get_ball_motion_state(tgt_id) != "pocketed":
				_ai_focus_pos = ball_manager.get_ball_position(tgt_id)
			else:
				_ai_focus_pos = cue_pos_now + Vector3(cos(aim_yaw), 0.0, sin(aim_yaw)) * 0.8
			if coach_avatar != null and coach_avatar.is_effectively_enabled():
				coach_avatar.start_pve_approach(cue_pos_now, aim_yaw, _ai_focus_pos)
			var opp_short := _get_pve_opponent_short_name()
			hud.show_banner("%s：%s" % [opp_short, str(_ai_plan.get("plan_summary", "准备出杆"))], Color(0.98, 0.78, 0.36), 2.2)
			hud.update_match_hud(match_mode.get_match_snapshot(), ("%s瞄准中" % opp_short) if _is_tour_match() else "小妹走位中")
			_ai_aim_elapsed = 0.0
			_ai_cue_power_ratio = 0.0
			phase = PlayPhase.AI_AIMING
			_refresh_hud()
		elif _hud_dirty:
			_refresh_hud()
		return

	if phase == PlayPhase.AI_AIMING:
		_set_aim_stub_hint_all("")
		if app_mode != AppMode.PVE_MATCH or match_mode.stage != SeriesState.MatchStage.PLAYING:
			return
		if not _ai_turn_token.is_empty() and not shot_sandbox.is_token_valid(_ai_turn_token):
			return
		audio.stop_rolling()
		_sync_input_router_context()
		var cue_pos_a := _get_cue_pos()
		var coach_w_a := _get_coach_world_pos()
		if not is_vr_mode:
			camera_rig.update_ai_watch(coach_w_a, cue_pos_a, aim_yaw, delta)
			table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		var ready_to_aim := (coach_avatar == null or not coach_avatar.is_effectively_enabled() or coach_avatar.is_pve_ready_to_aim())
		if ready_to_aim:
			if _ai_aim_elapsed <= 0.0:
				hud.update_match_hud(match_mode.get_match_snapshot(), "%s出杆中" % _get_pve_opponent_short_name())
			_ai_aim_elapsed += delta
			if _ai_aim_elapsed <= 0.95:
				_ai_cue_power_ratio = 0.14 + 0.10 * sin(_ai_aim_elapsed * TAU / 0.55)
			else:
				var pull_t := clampf((_ai_aim_elapsed - 0.95) / 0.50, 0.0, 1.0)
				var target_ratio := clampf((preset_power - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.18, 0.92)
				var base_ratio := 0.14 + 0.10 * sin(0.95 * TAU / 0.55)
				_ai_cue_power_ratio = lerpf(base_ratio, target_ratio, pull_t * pull_t * (3.0 - 2.0 * pull_t))
			cue_visual.update_transform(true, cue_pos_a, aim_yaw, _ai_elevation_deg, tip_x, tip_y, _ai_cue_power_ratio, delta)
			if coach_avatar != null and coach_avatar.is_effectively_enabled():
				coach_avatar.set_pve_cue_ray(
					cue_visual.get_tip_world_pos(),
					cue_visual.get_shaft_back_dir(),
					_ai_focus_pos,
					true
				)
				coach_avatar.update_tracking(_get_active_viewer_pos(), cue_pos_a, aim_yaw, _ai_focus_pos, false)
			if _ai_aim_elapsed >= 1.45:
				phase = PlayPhase.AI_STRIKING
				_ai_strike_elapsed = 0.0
				if coach_avatar != null and coach_avatar.is_effectively_enabled():
					coach_avatar.trigger_pve_shoot()
				cue_visual.trigger_strike(0.025 + _ai_cue_power_ratio * 0.28)
				_refresh_hud()
		else:
			cue_visual.update_transform(false, cue_pos_a, aim_yaw, _ai_elevation_deg, tip_x, tip_y, 0.0, delta)
			if coach_avatar != null and coach_avatar.is_effectively_enabled():
				coach_avatar.update_tracking(_get_active_viewer_pos(), cue_pos_a, aim_yaw, _ai_focus_pos, false)
		if _hud_dirty:
			_refresh_hud()
		return

	if phase == PlayPhase.AI_STRIKING:
		_set_aim_stub_hint_all("")
		if app_mode != AppMode.PVE_MATCH or match_mode.stage != SeriesState.MatchStage.PLAYING:
			return
		if not _ai_turn_token.is_empty() and not shot_sandbox.is_token_valid(_ai_turn_token):
			return
		audio.stop_rolling()
		_sync_input_router_context()
		_ai_strike_elapsed += delta
		var cue_pos_s := _get_cue_pos()
		var coach_w_s := _get_coach_world_pos()
		if not is_vr_mode:
			camera_rig.update_ai_watch(coach_w_s, cue_pos_s, aim_yaw, delta)
			table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
		cue_visual.update_transform(true, cue_pos_s, aim_yaw, _ai_elevation_deg, tip_x, tip_y, _ai_cue_power_ratio, delta)
		if coach_avatar != null and coach_avatar.is_effectively_enabled():
			coach_avatar.set_pve_cue_ray(
				cue_visual.get_tip_world_pos(),
				cue_visual.get_shaft_back_dir(),
				_ai_focus_pos,
				true
			)
			coach_avatar.update_tracking(_get_active_viewer_pos(), cue_pos_s, aim_yaw, _ai_focus_pos, false)
		if _ai_strike_elapsed >= 0.085:
			_ai_end_shot_timer = 0.35
			_ai_end_shot_pending = true
			_ai_end_shot_token = shot_sandbox.make_token()
			trigger_shot(preset_power, true)
		elif _hud_dirty:
			_refresh_hud()
		return

	if phase == PlayPhase.REMOTE_WAIT:
		_set_aim_stub_hint_all("")
		audio.stop_rolling()
		if haptics != null:
			haptics.stop_rolling()
		_sync_input_router_context()
		var sm := 1.0 - exp(-14.0 * delta)
		_remote_aim_yaw = lerp_angle(_remote_aim_yaw, _remote_aim_target_yaw, sm)
		_remote_aim_elev = lerpf(_remote_aim_elev, _remote_aim_target_elev, sm)
		_remote_aim_power_ratio = lerpf(_remote_aim_power_ratio, _remote_aim_target_power_ratio, sm)

		var next_status := "等待对手瞄准"
		var watch_cue_pos := _get_cue_pos()
		if _remote_bih_active:
			next_status = "对手摆自由球"
			watch_cue_pos = _remote_bih_pos
			_apply_bih_visuals(_remote_bih_pos, _remote_bih_valid)
			_bih_pulse_time += delta
			if _bih_ring_mesh != null and _bih_ring_mesh.visible:
				var pulse_r := 1.0 + 0.08 * sin(_bih_pulse_time * 5.0)
				_bih_ring_mesh.scale = Vector3(pulse_r, 0.22, pulse_r)
			cue_visual.update_transform(false, _remote_bih_pos, _remote_aim_yaw, _remote_aim_elev, _remote_aim_tip_x, _remote_aim_tip_y, 0.0, delta)
		else:
			if _bih_ring_mesh != null and _bih_ring_mesh.visible:
				_hide_ball_in_hand_visuals()
				ball_manager.apply_state(current_state, false)
				_sync_ball_contact_ao()
			next_status = "对手蓄力中" if _remote_aim_charging else "等待对手瞄准"
			var disp_remote_ratio := _remote_aim_power_ratio if _remote_aim_charging else 0.08
			cue_visual.update_transform(true, watch_cue_pos, _remote_aim_yaw, _remote_aim_elev, _remote_aim_tip_x, _remote_aim_tip_y, disp_remote_ratio, delta)

		if next_status != _remote_hud_status:
			_remote_hud_status = next_status
			hud.update_match_hud(match_mode.get_match_snapshot(), _remote_hud_status, _format_pvp_rtt())

		if not is_vr_mode:
			camera_rig.update_camera(watch_cue_pos, _remote_aim_yaw, delta, false, _remote_aim_elev)
			table_builder.set_canopy_visible(camera_rig.mode != CameraRig.Mode.TOP_DOWN and camera_rig.global_position.y < 1.20)
		if coach_avatar != null:
			coach_avatar.set_app_context("aiming")
			coach_avatar.update_tracking(_get_active_viewer_pos(), watch_cue_pos, _remote_aim_yaw, watch_cue_pos, false)
		if _hud_dirty:
			_refresh_hud()
		return

	_sync_input_router_context()
	if not is_vr_mode:
		input_router.process_continuous_input(delta)

	if app_mode == AppMode.NEON_RUSH and neon_rush_mode != null and neon_rush_mode.is_active():
		var rush_blocked_by_ui := _is_any_modal_open() or (menu_ctrl != null and menu_ctrl.is_blocking_input())
		if not rush_blocked_by_ui:
			var rush_moving := (phase == PlayPhase.SIMULATING or phase == PlayPhase.SETTLING)
			var prev_rush_t := neon_rush_mode.time_left
			var tick_res := neon_rush_mode.tick(delta, rush_moving)
			var cur_rush_t := neon_rush_mode.time_left
			if not rush_moving and neon_rush_mode.is_active() and cur_rush_t > 0.0 and cur_rush_t <= NeonRushMode.OVERDRIVE_THRESHOLD_SEC:
				if int(floor(cur_rush_t)) < int(floor(prev_rush_t)):
					if audio != null:
						audio.play_rush_tick(true)
					if haptics != null:
						haptics.pulse_rush_countdown(true)
			_push_neon_rush_hud_state(rush_moving)
			if bool(tick_res.get("time_expired", false)) or not neon_rush_mode.is_active():
				_complete_neon_rush_run()
				return

	if phase == PlayPhase.CHARGING and haptics != null:
		var bow_ratio := 0.0
		if is_mobile_mode and mobile_ctrl != null:
			bow_ratio = mobile_ctrl.get_active_bow_pull_ratio()
		else:
			bow_ratio = clampf((charge_power - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0)
		haptics.update_power_bow_hold(bow_ratio, delta)
	elif haptics != null:
		haptics.stop_power_bow_hold()

	var aiming_now := (phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING)
	var modal_open := _is_any_modal_open()
	var player_can_idle := (
		not shot_sandbox.active
		and not _best_shot_replay_active
		and (
			app_mode == AppMode.FREE_PLAY
			or app_mode == AppMode.CHALLENGE
			or (app_mode == AppMode.GHOST_CHALLENGE and ghost_mode.stage == GhostChallengeMode.GhostStage.PLAYING)
			or (app_mode == AppMode.PVE_MATCH and match_mode.current_turn == MatchMode.Side.PLAYER)
			or (app_mode == AppMode.LAN_PVP and match_mode.current_turn == _pvp_local_side and phase == PlayPhase.AIMING and not _pvp_awaiting_shot_commit)
		)
	)
	if player_can_idle and phase == PlayPhase.AIMING and not _demo_active and not modal_open:
		_aim_idle_timer += delta
		if _idle_nudge_count < 3 and _aim_idle_timer >= _idle_next_threshold and not voice.is_speaking():
			if _is_tour_match():
				if _play_tour_opponent_event("idle_taunt", false, "taunt", 4.5):
					_idle_nudge_count += 1
					_idle_next_threshold = _aim_idle_timer + (24.0 if _idle_nudge_count == 1 else 28.0)
			elif voice.play_idle_nudge():
				if coach_avatar != null and coach_avatar.is_effectively_enabled():
					coach_avatar.trigger_reaction("nudge")
				_idle_nudge_count += 1
				_idle_next_threshold = _aim_idle_timer + (28.0 if _idle_nudge_count == 1 else 32.0)

	if aiming_now and _preview_dirty:
		_update_cue_clearance()
		_hud_dirty = true

	var coach_focus := _get_cue_pos()
	var cue_speed_now := 0.0
	if phase == PlayPhase.SIMULATING:
		if _ai_end_shot_pending and _ai_end_shot_timer > 0.0:
			if not _ai_end_shot_token.is_empty() and not shot_sandbox.is_token_valid(_ai_end_shot_token):
				_ai_end_shot_pending = false
				_ai_end_shot_timer = -1.0
			else:
				_ai_end_shot_timer -= delta
				if _ai_end_shot_timer <= 0.0:
					_ai_end_shot_pending = false
					if coach_avatar != null:
						coach_avatar.end_pve_shot()
		var t := replay_ctrl.advance(delta)
		if phase == PlayPhase.SIMULATING and not replay_ctrl.is_replay and _ai_shot_in_flight and not _ai_miss_voiced_this_shot and _ai_early_miss_time >= 0.0:
			if replay_ctrl.physics_time >= _ai_early_miss_time:
				_ai_miss_voiced_this_shot = true
				_ai_early_miss_time = -1.0
				if _is_tour_match():
					if opponent_portrait != null:
						opponent_portrait.set_ai_turn_active(false)
					_play_tour_opponent_event("ai_miss", false, "rage", 4.6)
		if phase == PlayPhase.SIMULATING:
			var sample := sim_bridge.sample_last_shot(t)
			if not sample.is_empty():
				var eff_spd := replay_ctrl.get_effective_speed()
				ball_manager.apply_state(sample, aim_assist.shows_spin_arrow(), true, delta * eff_spd)
				_sync_ball_contact_ao()
				if dramatic_cam != null and not _is_coach_demo_playback:
					var d_res := dramatic_cam.update_frame(delta, replay_ctrl.physics_time, sample.get("balls", []))
					replay_ctrl.set_dramatic_scale(float(d_res.get("time_scale", 1.0)))
					camera_rig.set_dramatic_focus(
						bool(d_res.get("active", false)),
						d_res.get("focus_pos", Vector3.ZERO) as Vector3,
						float(d_res.get("focus_intensity", 0.0))
					)
				var metrics := _compute_active_focus_and_speed(sample)
				coach_focus = metrics["focus"] as Vector3
				cue_speed_now = float(metrics.get("cue_speed", 0.0))
				audio.update_rolling(float(metrics["total_speed"]), replay_ctrl.get_effective_speed())
				if haptics != null and not replay_ctrl.is_replay and not _is_coach_demo_playback:
					haptics.update_rolling(float(metrics["total_speed"]), delta)
				camera_rig.update_shot_camera(delta, coach_focus)
			else:
				coach_focus = _last_contact_pos if _has_last_contact_pos else Vector3.ZERO
				camera_rig.update_shot_camera(delta, coach_focus)
	else:
		audio.stop_rolling()
		if haptics != null:
			haptics.stop_rolling()
		if phase == PlayPhase.SETTLING:
			_settle_timer -= delta
			coach_focus = _last_contact_pos if _has_last_contact_pos else Vector3.ZERO
			camera_rig.update_shot_camera(delta, coach_focus)
			if _settle_timer <= 0.0:
				if _settle_token.is_empty() or shot_sandbox.is_token_valid(_settle_token):
					_finish_settling()
		else:
			if _peek_crouch_active:
				if phase == PlayPhase.AIMING and camera_rig.mode == CameraRig.Mode.AIM and not modal_open and not is_vr_mode:
					camera_rig.update_peek_occlusion(current_state.get("balls", []), _get_cue_pos(), aim_yaw)
				else:
					_set_peek_crouch(false)
			var cam_cue_pos := _bih_pos if phase == PlayPhase.BALL_IN_HAND else _get_cue_pos()
			camera_rig.update_camera(cam_cue_pos, aim_yaw, delta, false, effective_elevation_deg)

	if phase == PlayPhase.BALL_IN_HAND and _bih_ring_mesh != null and _bih_ring_mesh.visible:
		_bih_pulse_time += delta
		var pulse := 1.0 + 0.08 * sin(_bih_pulse_time * 5.0)
		_bih_ring_mesh.scale = Vector3(pulse, 0.22, pulse)

	table_builder.set_overhead_fixture_visible(true if is_vr_mode else (camera_rig.mode != CameraRig.Mode.TOP_DOWN and camera_rig.global_position.y < 1.20))

	var cue_pos := _bih_pos if phase == PlayPhase.BALL_IN_HAND else _get_cue_pos()
	if vfx != null and vfx.get_cue_hot_tier() > 0:
		vfx.update_cue_fire_position(cue_pos, cue_speed_now)
	if coach_avatar != null:
		coach_avatar.set_app_context("simulating" if (phase == PlayPhase.SIMULATING or phase == PlayPhase.SETTLING) else "aiming")
		coach_avatar.update_tracking(_get_active_viewer_pos(), cue_pos, aim_yaw, coach_focus, aiming_now)
	var active_power := charge_power if phase == PlayPhase.CHARGING else preset_power
	var power_ratio := clampf((active_power - MIN_POWER) / (MAX_POWER - MIN_POWER), 0.0, 1.0)
	cue_visual.update_transform(aiming_now, cue_pos, aim_yaw, effective_elevation_deg, tip_x, tip_y, power_ratio, delta)

	if aiming_now and _preview_dirty and not _error_review_active:
		_preview_dirty = false
		var preview_shot := build_shot_input(active_power)
		preview_shot["is_auto_clearance"] = (user_elevation_deg <= 3.5 and min_elevation_deg > 3.5)
		aim_assist.update_overlay(cue_pos, aim_yaw, sim_bridge, current_state, preview_shot)
		if aim_assist.uses_physics_preview():
			var pv := aim_assist.get_last_preview()
			if bool(pv.get("will_scratch", false)):
				hud.show_banner("⚠ 警告：当前线路母球可能摔袋!", Color(1.0, 0.36, 0.36), 0.35)
	if aiming_now and not modal_open and not _error_review_active:
		_set_aim_stub_hint_all(aim_assist.get_stub_hidden_reason_text())
	else:
		_set_aim_stub_hint_all("")

	if not shot_sandbox.active and app_mode == AppMode.LAN_PVP and lan_session != null and not _pvp_awaiting_shot_commit and (phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING or phase == PlayPhase.BALL_IN_HAND):
		lan_session.send_aim_sync(_build_local_aim_sync_payload(), false)

	if phase == PlayPhase.SIMULATING:
		if not is_mobile_mode:
			_sim_hud_accum_t += delta
			if _sim_hud_accum_t >= 0.10:
				_sim_hud_accum_t = 0.0
				_refresh_hud()
	elif _hud_dirty:
		_refresh_hud()


func _compute_active_focus_and_speed(sample: Dictionary) -> Dictionary:
	var weighted_sum := Vector3.ZERO
	var total_w := 0.0
	var total_speed := 0.0
	var cue_speed := 0.0
	for b_var in sample.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var vel_arr: Array = b.get("vel", [0.0, 0.0, 0.0])
		var spd := Vector2(float(vel_arr[0]), float(vel_arr[2])).length()
		total_speed += spd
		var bid := int(b.get("id", -1))
		if bid == 0:
			cue_speed = spd
		if spd > 0.06:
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
	return {"focus": focus, "total_speed": total_speed, "cue_speed": cue_speed}


# ---------------------------------------------------------------------------
# Unified Input Routing & Semantic Intent Handlers
# ---------------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if is_vr_mode:
		return
	if _best_shot_replay_active:
		if event is InputEventKey:
			var bkev := event as InputEventKey
			if bkev.pressed and not bkev.echo:
				if bkev.keycode == KEY_SPACE and dramatic_cam != null and dramatic_cam.active:
					dramatic_cam.request_skip()
					replay_ctrl.set_dramatic_scale(1.0)
					camera_rig.clear_dramatic_focus(false)
					var bvp_sp := get_viewport()
					if bvp_sp != null:
						bvp_sp.set_input_as_handled()
				elif bkev.keycode == KEY_ESCAPE:
					if phase == PlayPhase.SIMULATING and replay_ctrl.playing:
						skip_active_playback()
					stop_best_shot_replay()
					var bvp := get_viewport()
					if bvp != null:
						bvp.set_input_as_handled()
		elif event is InputEventScreenTouch:
			var bstev := event as InputEventScreenTouch
			if bstev.pressed and dramatic_cam != null and dramatic_cam.active:
				dramatic_cam.request_skip()
				replay_ctrl.set_dramatic_scale(1.0)
				camera_rig.clear_dramatic_focus(false)
				var bvp_t := get_viewport()
				if bvp_t != null:
					bvp_t.set_input_as_handled()
		return
	_sync_input_router_context()
	if phase == PlayPhase.SIMULATING and not _is_any_modal_open():
		if event is InputEventKey:
			var skev := event as InputEventKey
			if skev.pressed and not skev.echo:
				if skev.keycode == KEY_SPACE and dramatic_cam != null and dramatic_cam.active:
					dramatic_cam.request_skip()
					replay_ctrl.set_dramatic_scale(1.0)
					camera_rig.clear_dramatic_focus(false)
					var svp_sp := get_viewport()
					if svp_sp != null:
						svp_sp.set_input_as_handled()
					return
				elif skev.keycode == KEY_ESCAPE and replay_ctrl.is_replay:
					skip_active_playback()
					var svp_esc := get_viewport()
					if svp_esc != null:
						svp_esc.set_input_as_handled()
					return
		elif event is InputEventScreenTouch:
			var sstev := event as InputEventScreenTouch
			if sstev.pressed and dramatic_cam != null and dramatic_cam.active:
				dramatic_cam.request_skip()
				replay_ctrl.set_dramatic_scale(1.0)
				camera_rig.clear_dramatic_focus(false)
				var svp_t := get_viewport()
				if svp_t != null:
					svp_t.set_input_as_handled()
				return
	if event is InputEventKey:
		var kev := event as InputEventKey
		if kev.pressed and not kev.echo and kev.keycode == KEY_ESCAPE:
			var modal_open := _is_any_modal_open()
			if not modal_open and (_is_ai_turn_phase() or phase == PlayPhase.REMOTE_WAIT):
				open_settings_menu()
				var vp := get_viewport()
				if vp != null:
					vp.set_input_as_handled()
				return
	if input_router != null:
		input_router.process_raw_input(event)


func _sync_input_router_context() -> void:
	if input_router == null:
		return
	var settings_open := _is_any_modal_open()
	var local_can_aim := (phase == PlayPhase.AIMING) and not _pvp_awaiting_shot_commit
	var local_can_charge := (phase == PlayPhase.CHARGING) and not _pvp_awaiting_shot_commit
	input_router.update_context(
		app_mode == AppMode.MENU,
		phase == PlayPhase.SAND_TABLE_BRIEF,
		phase == PlayPhase.RESULT,
		phase == PlayPhase.COACH_DEMO_PREP or phase == PlayPhase.COACH_DEMO_WAIT or _demo_active,
		settings_open,
		local_can_aim,
		local_can_charge,
		phase == PlayPhase.SETTLING,
		phase == PlayPhase.BALL_IN_HAND,
		camera_rig.mode == CameraRig.Mode.AIM
	)


func _sync_mobile_and_input_state() -> void:
	_sync_input_router_context()
	var settings_open := _is_any_modal_open()
	if menu_ctrl != null and not is_vr_mode:
		var suppress_menu_under_modal := (
			(is_mobile_mode or MobileUiTheme.is_mobile_ui_active())
			and app_mode == AppMode.MENU
			and settings_open
		)
		menu_ctrl.visible = not suppress_menu_under_modal
	if mobile_ctrl == null:
		return
	var sandbox_mastered_open := (shot_sandbox.active and menu_ctrl != null and menu_ctrl.is_sandbox_mastered_visible())
	var gameplay_visible := (
		not _best_shot_replay_active
		and (
			app_mode == AppMode.FREE_PLAY
			or app_mode == AppMode.CHALLENGE
			or app_mode == AppMode.PVE_MATCH
			or app_mode == AppMode.LAN_PVP
			or app_mode == AppMode.GHOST_CHALLENGE
			or app_mode == AppMode.NEON_RUSH
		)
		and phase != PlayPhase.SAND_TABLE_BRIEF
		and (phase != PlayPhase.RESULT or sandbox_mastered_open)
		and not settings_open
	)
	var can_shoot := (
		gameplay_visible
		and not sandbox_mastered_open
		and (
			shot_sandbox.active
			or (
				not _demo_active
				and not _is_ai_turn_phase()
				and not _is_remote_turn_locked()
				and not _pending_match_over
				and not _pending_frame_over
				and not _pending_ghost_frame_over
				and not _pending_ghost_series_over
				and not ((app_mode == AppMode.PVE_MATCH or app_mode == AppMode.LAN_PVP) and match_mode.stage != SeriesState.MatchStage.PLAYING)
				and not (app_mode == AppMode.GHOST_CHALLENGE and ghost_mode.stage != GhostChallengeMode.GhostStage.PLAYING)
				and not (app_mode == AppMode.NEON_RUSH and (neon_rush_mode == null or not neon_rush_mode.is_active()))
				and not (app_mode == AppMode.PVE_MATCH and match_mode.current_turn == MatchMode.Side.AI)
			)
		)
		and (
			phase == PlayPhase.AIMING
			or phase == PlayPhase.CHARGING
			or (phase == PlayPhase.SETTLING and (shot_sandbox.active or _pending_result_eval.is_empty()))
		)
	)
	var is_bih := gameplay_visible and phase == PlayPhase.BALL_IN_HAND
	mobile_ctrl.set_phase_state(
		gameplay_visible,
		can_shoot,
		is_bih,
		camera_rig.mode == CameraRig.Mode.AIM,
		camera_rig.get_mode_name(),
		aim_assist.get_level_name(),
		free_play_mode.get_preset_display_name()
	)


func _on_intent_aim_yaw_delta(delta_rad: float) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING:
		aim_yaw += delta_rad
		_preview_dirty = true


func _on_intent_aim_point_screen(screen_pos: Vector2) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase == PlayPhase.AIMING:
		_point_aim_at_screen_pos(screen_pos)


func _on_intent_orbit_drag(relative: Vector2) -> void:
	camera_rig.handle_orbit_drag(relative)


func _on_intent_zoom_delta(steps: float) -> void:
	camera_rig.handle_zoom(steps)


func _on_intent_charge_started(initial_power: float) -> void:
	if _is_ai_turn_phase() or _is_remote_turn_locked():
		return
	if phase == PlayPhase.COACH_DEMO_PREP or phase == PlayPhase.COACH_DEMO_WAIT or phase == PlayPhase.SIMULATING or phase == PlayPhase.SAND_TABLE_BRIEF or phase == PlayPhase.RESULT or phase == PlayPhase.BALL_IN_HAND or phase == PlayPhase.REMOTE_WAIT:
		return
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase == PlayPhase.AIMING:
		_set_peek_crouch(false)
		if _error_review_active:
			_error_review_active = false
			aim_assist.clear_error_comparison()
			_refresh_post_shot_ui_state()
		phase = PlayPhase.CHARGING
		_reset_aim_idle_timer()
		_charge_mouse_moved = is_mobile_mode
		_charge_hold_time = 0.0
		charge_power = clampf(initial_power, MIN_POWER, MAX_POWER)
		_preview_dirty = true
		_refresh_hud()


func _on_intent_charge_updated(power_mps: float, manual_drag: bool) -> void:
	if phase != PlayPhase.CHARGING:
		return
	_charge_mouse_moved = manual_drag
	charge_power = clampf(power_mps, MIN_POWER, MAX_POWER)
	_preview_dirty = true
	_refresh_hud()


func _on_intent_charge_released(power_mps: float) -> void:
	if phase != PlayPhase.CHARGING:
		return
	var pwr := clampf(power_mps, MIN_POWER, MAX_POWER)
	phase = PlayPhase.AIMING
	trigger_shot(pwr)


func _on_intent_charge_cancelled() -> void:
	if phase != PlayPhase.CHARGING:
		return
	phase = PlayPhase.AIMING
	if haptics != null:
		haptics.stop_power_bow_hold()
	_charge_mouse_moved = false
	_charge_hold_time = 0.0
	_preview_dirty = true
	hud.show_banner("已取消出杆蓄力", Color(0.85, 0.90, 0.95), 1.2)
	_refresh_hud()


func _on_intent_tip_delta(dx: float, dy: float) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING:
		tip_x += dx
		tip_y += dy
		_clamp_tip()
		_preview_dirty = true


func _on_intent_elevation_delta(delta_deg: float) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING:
		if delta_deg > 0.0:
			var base_elev := maxf(user_elevation_deg, effective_elevation_deg)
			user_elevation_deg = clampf(base_elev + delta_deg, 3.0, 65.0)
		else:
			user_elevation_deg = clampf(user_elevation_deg + delta_deg, 3.0, 65.0)
		_preview_dirty = true


func _on_intent_power_delta(delta_mps: float) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase == PlayPhase.AIMING:
		preset_power = clampf(preset_power + delta_mps, MIN_POWER, MAX_POWER)
		_preview_dirty = true


func _on_intent_bih_moved(screen_pos: Vector2) -> void:
	if phase == PlayPhase.BALL_IN_HAND:
		_update_ball_in_hand_cursor(screen_pos)


func _on_intent_bih_confirm() -> void:
	if phase != PlayPhase.BALL_IN_HAND:
		return
	if _bih_valid:
		_commit_ball_in_hand(_bih_pos)
	else:
		hud.show_banner("此处不可摆球（重叠或靠近库边/袋口）", Color(1.0, 0.42, 0.36), 1.3)


func _on_intent_bih_cancel() -> void:
	if phase == PlayPhase.BALL_IN_HAND:
		_cancel_ball_in_hand()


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
	sphere.radius = ball_r * 1.05
	sphere.height = ball_r * 2.10
	_bih_preview_mat = StandardMaterial3D.new()
	_bih_preview_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bih_preview_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bih_preview_mat.albedo_color = Color(1.0, 0.22, 0.22, 0.52)
	_bih_preview_mesh = MeshInstance3D.new()
	_bih_preview_mesh.name = "BallInHandPreview"
	_bih_preview_mesh.mesh = sphere
	_bih_preview_mesh.material_override = _bih_preview_mat
	_bih_preview_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bih_preview_mesh.visible = false
	add_child(_bih_preview_mesh)

	var ring := TorusMesh.new()
	ring.outer_radius = ball_r * 2.15
	ring.inner_radius = ball_r * 1.55
	ring.rings = 32
	ring.ring_segments = 12
	_bih_ring_mat = StandardMaterial3D.new()
	_bih_ring_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_bih_ring_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_bih_ring_mat.albedo_color = Color(0.18, 1.0, 0.56, 0.92)
	_bih_ring_mesh = MeshInstance3D.new()
	_bih_ring_mesh.name = "BallInHandRing"
	_bih_ring_mesh.mesh = ring
	_bih_ring_mesh.material_override = _bih_ring_mat
	_bih_ring_mesh.scale = Vector3(1.0, 0.22, 1.0)
	_bih_ring_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_bih_ring_mesh.visible = false
	add_child(_bih_ring_mesh)


func _hide_ball_in_hand_visuals() -> void:
	if _bih_preview_mesh != null:
		_bih_preview_mesh.visible = false
	if _bih_ring_mesh != null:
		_bih_ring_mesh.visible = false


func _clamp_bih_xz(x: float, z: float, ball_r: float) -> Vector2:
	var geom := sim_bridge.get_table_geometry() if sim_bridge != null else {}
	var half_len := float(geom.get("table_half_length", float(geom.get("length", 2.540)) * 0.5))
	var half_wid := float(geom.get("table_half_width", float(geom.get("width", 1.270)) * 0.5))
	var margin := ball_r + 0.004
	var max_x := maxf(0.05, half_len - margin)
	var max_z := maxf(0.05, half_wid - margin)
	return Vector2(clampf(x, -max_x, max_x), clampf(z, -max_z, max_z))


func _apply_bih_visuals(pos: Vector3, valid: bool) -> void:
	_bih_pos = pos
	_bih_valid = valid
	ball_manager.set_cue_ball_preview_transform(_bih_pos, true)
	_sync_ball_contact_ao()
	if _bih_ring_mesh != null:
		_bih_ring_mesh.position = Vector3(_bih_pos.x, 0.004, _bih_pos.z)
		_bih_ring_mesh.visible = true
		if _bih_ring_mat != null:
			_bih_ring_mat.albedo_color = Color(0.18, 1.0, 0.56, 0.92) if _bih_valid else Color(1.0, 0.24, 0.24, 0.95)
	if _bih_preview_mesh != null:
		_bih_preview_mesh.position = _bih_pos
		_bih_preview_mesh.visible = not _bih_valid
		if _bih_preview_mat != null:
			_bih_preview_mat.albedo_color = Color(1.0, 0.22, 0.22, 0.52)
	if mobile_ctrl != null:
		mobile_ctrl.set_bih_valid(_bih_valid)


func _update_ball_in_hand_cursor(screen_pos: Vector2) -> void:
	var r := sim_bridge.get_ball_radius()
	var plane := Plane(Vector3.UP, r)
	var origin := camera_rig.project_ray_origin(screen_pos)
	var dir := camera_rig.project_ray_normal(screen_pos)
	var hit: Variant = plane.intersects_ray(origin, dir)
	var target_xz: Vector2
	if hit is Vector3:
		var hp := hit as Vector3
		target_xz = _clamp_bih_xz(hp.x, hp.z, r)
	else:
		var far_pt := origin + Vector3(dir.x, 0.0, dir.z) * 4.0
		target_xz = _clamp_bih_xz(far_pt.x, far_pt.z, r)
	var prev_valid := _bih_valid
	var new_pos := Vector3(target_xz.x, r, target_xz.y)
	var new_valid := sim_bridge.is_valid_ball_placement(current_state, 0, new_pos.x, new_pos.z)
	_apply_bih_visuals(new_pos, new_valid)
	if is_mobile_mode and new_valid and not prev_valid and haptics != null:
		var now_ms := Time.get_ticks_msec()
		if now_ms - _bih_last_haptic_ms >= 90:
			_bih_last_haptic_ms = now_ms
			haptics.play_ui_tap()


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
	var was_mandatory := _bih_mandatory
	_bih_mandatory = false
	phase = PlayPhase.AIMING
	_hide_ball_in_hand_visuals()
	if app_mode == AppMode.PVE_MATCH:
		match_mode.ball_in_hand_required = false
		if mobile_ctrl != null:
			mobile_ctrl.set_bih_cancel_allowed(true)
		hud.update_match_hud(match_mode.get_match_snapshot())
		var next_yaw: Variant = _compute_nearest_legal_target_yaw(MatchMode.Side.PLAYER)
		if next_yaw != null:
			aim_yaw = float(next_yaw)
		if was_mandatory:
			camera_rig.set_mode(CameraRig.Mode.AIM)
	elif app_mode == AppMode.LAN_PVP:
		match_mode.ball_in_hand_required = false
		if mobile_ctrl != null:
			mobile_ctrl.set_bih_cancel_allowed(true)
		if lan_session != null:
			lan_session.send_bih_commit(pos, current_state)
		hud.update_match_hud(match_mode.get_match_snapshot(), "", _format_pvp_rtt())
		var next_yaw_pvp: Variant = _compute_nearest_legal_target_yaw(_pvp_local_side)
		if next_yaw_pvp != null:
			aim_yaw = float(next_yaw_pvp)
		if was_mandatory:
			camera_rig.set_mode(CameraRig.Mode.AIM)
	elif app_mode == AppMode.GHOST_CHALLENGE and not shot_sandbox.active:
		ghost_mode.set_cue_ball_position(Vector2(pos.x, pos.z))
		current_state = ghost_mode.current_state.duplicate(true)
		hud.update_ghost_hud(ghost_mode.get_ghost_snapshot())
		var next_yaw_g: Variant = _compute_nearest_ghost_target_yaw(current_state)
		if next_yaw_g != null:
			aim_yaw = float(next_yaw_g)
	elif app_mode == AppMode.NEON_RUSH and not shot_sandbox.active:
		neon_rush_mode.set_cue_ball_position(Vector2(pos.x, pos.z))
		current_state = neon_rush_mode.current_state.duplicate(true)
		if mobile_ctrl != null:
			mobile_ctrl.set_bih_cancel_allowed(true)
		var next_yaw_nr: Variant = _compute_nearest_object_ball_yaw(current_state)
		if next_yaw_nr != null:
			aim_yaw = float(next_yaw_nr)
		if was_mandatory or camera_rig.mode == CameraRig.Mode.TOP_DOWN:
			camera_rig.set_mode(CameraRig.Mode.AIM)
			if table_builder != null:
				table_builder.set_overhead_fixture_visible(true)
		_push_neon_rush_hud_state(false)
	_update_cue_clearance()
	_preview_dirty = true
	_refresh_hud()
	hud.show_banner("已摆放母球", Color(0.45, 0.95, 0.58), 1.2)


# ---------------------------------------------------------------------------
# Replay & Shot Completion Evaluation
# ---------------------------------------------------------------------------

func _on_replay_event(ev: Dictionary) -> void:
	if not _playback_token.is_empty() and not shot_sandbox.is_token_valid(_playback_token):
		return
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

	var live_haptics := (haptics != null and not replay_ctrl.is_replay and not _is_coach_demo_playback)
	var vr_haptics := (is_vr_mode and vr_session != null and not replay_ctrl.is_replay and not _is_coach_demo_playback)
	match ev_type:
		"ball_ball":
			audio.play_ball_hit(imp, pos)
			if live_haptics:
				haptics.play_ball_hit(imp)
			if vr_haptics and imp >= 0.08:
				vr_session.pulse_hand("both", 165.0, clampf(imp * 0.45, 0.12, 0.72), 0.035)
			if vfx != null and imp >= 0.48:
				vfx.spawn_ball_impact(pos, imp, _visual_hot_tier)
			if camera_rig != null and not is_vr_mode and not _is_coach_demo_playback and imp >= 0.72:
				camera_rig.add_trauma_shake(clampf(imp * 0.45, 0.15, 0.65), 0.22)
			if vfx != null and not replay_ctrl.is_replay and not _is_coach_demo_playback and not _ai_shot_in_flight and not (app_mode == AppMode.LAN_PVP and not _pvp_shot_by_local) and _visual_hot_tier >= 2:
				var ba := int(ev.get("ball_a", -1))
				var bb := int(ev.get("ball_b", -1))
				if ba == 0 or bb == 0:
					vfx.emit_hot_impact_burst(pos, _visual_hot_tier)
		"ball_cushion":
			audio.play_cushion(imp, pos)
			if live_haptics:
				haptics.play_cushion(imp)
			if vr_haptics and imp >= 0.10:
				vr_session.pulse_hand("right", 110.0, clampf(imp * 0.32, 0.10, 0.48), 0.030)
		"ball_jaw":
			if dramatic_cam != null:
				dramatic_cam.notify_past_jaw_hit(int(ev.get("ball_a", -1)), float(ev.get("time", replay_ctrl.physics_time)))
			audio.play_jaw(imp, pos)
			if live_haptics:
				haptics.play_jaw(imp)
			if vr_haptics and imp >= 0.10:
				vr_session.pulse_hand("right", 150.0, clampf(imp * 0.35, 0.10, 0.50), 0.025)
		"ball_pocketed":
			var p_ball := int(ev.get("ball_a", -1))
			var p_idx := int(ev.get("pocket_index", -1))
			var p_time := float(ev.get("time", replay_ctrl.current_time))
			CrashDiag.mark("EVENT_POCKET", "ball=%d,pocket=%d" % [p_ball, p_idx])
			audio.play_pocket(pos)
			if vr_haptics:
				vr_session.pulse_hand("both", 95.0 if p_ball == 0 else 185.0, 0.65 if p_ball == 0 else 0.45, 0.080 if p_ball == 0 else 0.055)
			if not replay_ctrl.is_replay and not _is_coach_demo_playback:
				_handle_live_ball_pocketed_callout(p_ball, p_idx, p_time)
			if p_ball > 0:
				var pocket_pos := Vector3(pos.x, 0.0, pos.z)
				if sim_bridge != null and p_idx >= 0:
					var pockets_arr: Array = sim_bridge.get_table_geometry().get("pockets", [])
					if p_idx < pockets_arr.size() and pockets_arr[p_idx] is Dictionary:
						var pc_arr: Array = (pockets_arr[p_idx] as Dictionary).get("center", [])
						if pc_arr.size() >= 2:
							pocket_pos = Vector3(float(pc_arr[0]), 0.0, float(pc_arr[1]))
				var ring_tier := _resolve_pocket_vfx_tier(p_ball, p_idx, p_time)
				if vfx != null:
					vfx.spawn_pocket_neon_ring(pocket_pos, ring_tier)
				if live_haptics:
					if ring_tier == "eight_ball" or ring_tier == "skill":
						haptics.pulse_pocket_skill(ring_tier == "eight_ball")
					else:
						haptics.play_pocket(false)
			elif live_haptics:
				haptics.play_pocket(true)


func _resolve_pocket_vfx_tier(ball_id: int, pocket_index: int, pocket_time: float) -> String:
	if ball_id == 8:
		return "eight_ball"
	var matched_co: Dictionary = {}
	for i in range(_shot_callouts.size() - 1, -1, -1):
		var co: Dictionary = _shot_callouts[i]
		if int(co.get("ball_id", -1)) == ball_id:
			matched_co = co
			break
	if matched_co.is_empty() and not _pending_shot_summary.is_empty():
		matched_co = ShotCalloutClassifier.classify_pocket_event(
			_pending_shot_summary,
			ball_id,
			pocket_index,
			pocket_time,
			_last_shot_input,
			_shot_is_opening_break,
			maxi(1, _shot_pots_in_stroke)
		)
	var kind := str(matched_co.get("kind", "")).strip_edges().to_lower()
	var tier_num := int(matched_co.get("tier", 1))
	if kind in ["bank", "multi_bank", "combo", "carom", "masse", "break_pot"] or tier_num >= 3:
		return "skill"
	return "normal"


func _on_playback_finished(was_replay: bool) -> void:
	if dramatic_cam != null:
		dramatic_cam.end_shot()
	if camera_rig != null:
		camera_rig.clear_dramatic_focus(true)
	if replay_ctrl != null:
		replay_ctrl.set_dramatic_scale(1.0)
	if _best_shot_replay_active:
		replay_ctrl.stop()
		audio.stop_rolling()
		if haptics != null:
			haptics.stop_rolling()
		var bs_final := _last_simulated_final_state()
		if not bs_final.is_empty():
			ball_manager.apply_state(bs_final, false)
			_sync_ball_contact_ao()
		phase = PlayPhase.SETTLING
		_best_shot_replay_hold_timer = 1.0
		return

	if not _playback_token.is_empty() and not shot_sandbox.is_token_valid(_playback_token):
		return
	replay_ctrl.stop()
	CrashDiag.mark("PLAYBACK_FINISHED_START", "replay=%s coach=%s sb=%s" % [str(was_replay), str(_is_coach_demo_playback), str(shot_sandbox.active)], true)
	audio.stop_rolling()
	if haptics != null:
		haptics.stop_rolling()
	if was_replay:
		if not _saved_state_for_replay.is_empty():
			current_state = _saved_state_for_replay.duplicate(true)
		ball_manager.apply_state(current_state, false)
		_sync_ball_contact_ao()
		camera_rig.end_shot()
		phase = PlayPhase.AIMING
		_preview_dirty = true
		_refresh_post_shot_ui_state()
		_refresh_hud()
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
			_demo_token = shot_sandbox.make_token()
			hud.show_banner("教练示范衔接下一杆…", Color(1.0, 0.84, 0.28), COACH_DEMO_GAP_DURATION)
		else:
			_finish_coach_demo_to_player()
		return

	# Dedicated isolated "Retry This Shot" practice sandbox completion branch.
	# Strictly NEVER mutates active_mode, streaks, scores, AI turns, or LAN state!
	if shot_sandbox.active:
		var sb_summary := _pending_shot_summary
		var sb_final: Dictionary = sb_summary.get("final_state", {})
		if sb_final.is_empty():
			sb_final = _last_simulated_final_state()
		if not sb_final.is_empty():
			current_state = sb_final.duplicate(true)
			ball_manager.apply_state(current_state, false)
			_sync_ball_contact_ao()
		var sb_eval := shot_sandbox.evaluate_sandbox_shot(sb_summary)
		if bool(sb_eval.get("just_mastered", false)):
			_pending_sandbox_mastered = true
			progress_store.record_sandbox_mastered()
			hud.show_banner("★ 此杆已掌握！可点「返回原局」继续", Color(1.0, 0.86, 0.28), 3.6)
			if coach_avatar != null and coach_avatar.is_effectively_enabled():
				coach_avatar.trigger_reaction("celebrate")
		else:
			var sb_ok := bool(sb_eval.get("success", false))
			var sb_col := Color(0.36, 0.96, 0.68) if sb_ok else (Color(1.0, 0.42, 0.36) if bool(sb_eval.get("scratched", false)) else Color(0.98, 0.82, 0.38))
			hud.show_banner(str(sb_eval.get("message", "")), sb_col, 2.4)
			if coach_avatar != null and coach_avatar.is_effectively_enabled():
				coach_avatar.trigger_reaction("cheer" if sb_ok else "talk")
		_sync_sandbox_hud_ui()
		phase = PlayPhase.SETTLING
		_settle_timer = SETTLE_DURATION
		_settle_token = shot_sandbox.make_token()
		_refresh_hud()
		return

	if _ai_end_shot_pending:
		_ai_end_shot_pending = false
		_ai_end_shot_timer = -1.0
		if coach_avatar != null:
			coach_avatar.end_pve_shot()

	var summary := _pending_shot_summary if not _pending_shot_summary.is_empty() else active_mode.last_summary
	if app_mode == AppMode.LAN_PVP:
		_apply_pvp_post_shot_commit(summary)
		return
	if app_mode == AppMode.NEON_RUSH:
		_handle_neon_rush_shot_finished(summary)
		return
	var final_state: Dictionary = summary.get("final_state", {})
	if final_state.is_empty():
		final_state = _last_simulated_final_state()
	if final_state.is_empty():
		final_state = current_state

	var was_ai_shot := _ai_shot_in_flight or (app_mode == AppMode.PVE_MATCH and match_mode.current_turn == MatchMode.Side.AI)
	current_state = active_mode.on_shot_completed(summary, final_state)
	CrashDiag.mark("ON_SHOT_COMPLETED_DONE")
	ball_manager.apply_state(current_state, false)
	CrashDiag.mark("BALL_APPLY_FINAL_DONE")
	_sync_ball_contact_ao()
	_build_shot_summary_text(summary)

	# Cool down the Hot-Hand combo fireball cleanly if player didn't pot an object ball or scratched.
	if not (app_mode == AppMode.PVE_MATCH and was_ai_shot):
		if not _shot_had_object_pot or _shot_scratched or active_mode.last_scratched:
			_reset_hot_hand_chain(false)

	if app_mode == AppMode.PVE_MATCH:
		_ai_shot_in_flight = false
		var turn_res: Dictionary = match_mode.last_turn_result
		_ai_turn_result = turn_res.duplicate(true)
		var shooter := int(turn_res.get("shooter", MatchMode.Side.PLAYER))
		var next_turn := int(turn_res.get("next_turn", MatchMode.Side.PLAYER))
		var foul := bool(turn_res.get("foul", false))
		var pot_happened := bool(turn_res.get("pot_happened", false))
		var frame_over := bool(turn_res.get("frame_over", false))
		var match_over := bool(turn_res.get("match_over", false))
		var snap := match_mode.get_match_snapshot()

		if shooter == MatchMode.Side.PLAYER:
			_finalize_post_shot_analysis(summary)
			_settle_shot_progress_event(summary, true, turn_res, shooter)
			if not foul and pot_happened:
				_consider_best_shot(summary, match_mode.series.match_id, match_mode.frame_index, match_mode.frame_shot_index)
			if (foul or not pot_happened) and not last_shot_analysis.is_empty():
				_critical_miss_record = last_shot_analysis.duplicate(true)

		hud.update_match_hud(snap)
		var b_text := str(turn_res.get("banner_text", ""))
		if not b_text.is_empty():
			var b_col: Color = turn_res.get("banner_color", Color(0.42, 0.90, 0.98))
			hud.show_banner(b_text, b_col, 2.8)
			_notify_vr_banner(b_text, b_col, 3.0)

		if frame_over or match_over:
			_ai_end_shot_pending = false
			_ai_end_shot_timer = -1.0
			_ai_turn_token = {}
			_ai_end_shot_token = {}
			shot_sandbox.invalidate_tokens()

			var frame_win_side := int(turn_res.get("frame_winner_side", match_mode.last_frame_winner_side))
			var is_bnr := bool(turn_res.get("is_break_and_run", false))
			var is_ro := bool(turn_res.get("is_run_out", false))
			var is_fro := bool(turn_res.get("is_full_run_out", false))
			if frame_win_side == MatchMode.Side.PLAYER and (is_bnr or is_ro or is_fro):
				progress_store.record_frame_honors(
					"%s|%d|honors" % [match_mode.series.match_id, match_mode.frame_index],
					is_bnr,
					is_ro,
					is_fro
				)
				_play_ui_unlock_fx()

			if mobile_ctrl != null:
				mobile_ctrl.set_ai_turn_locked(false)
				mobile_ctrl.set_bih_cancel_allowed(true)

			if match_mode.stage == SeriesState.MatchStage.FRAME_RESULT:
				var frame_player_won := (frame_win_side == MatchMode.Side.PLAYER)
				if _is_tour_match():
					if opponent_portrait != null:
						opponent_portrait.set_ai_turn_active(false)
					_play_tour_opponent_event(
						"win_player" if frame_player_won else "win_ai",
						false,
						"rage" if frame_player_won else "smug",
						5.0
					)
				else:
					if coach_avatar != null and coach_avatar.is_effectively_enabled():
						coach_avatar.end_pve_shot()
						coach_avatar.trigger_reaction("cheer" if frame_player_won else "celebrate")
					voice.play_pve_result(frame_player_won)

				var next_f := match_mode.frame_index + 1
				var next_breaker := match_mode.series.compute_breaker_for_frame(next_f)
				var opp_name := _get_pve_opponent_short_name()
				var clear_badge := ""
				if frame_player_won:
					if is_bnr:
						clear_badge = "★ 炸清！"
					elif is_fro:
						clear_badge = "★ 全接清！"
					elif is_ro:
						clear_badge = "★ 接清！"
				_pending_frame_result_info = {
					"player_won": frame_player_won,
					"winner_side": frame_win_side,
					"win_reason": str(turn_res.get("frame_win_reason", match_mode.last_frame_win_reason)),
					"player_frames": match_mode.player_frames,
					"ai_frames": match_mode.ai_frames,
					"race_to": match_mode.race_to,
					"next_frame": next_f,
					"next_breaker_side": next_breaker,
					"next_breaker_name": "你" if next_breaker == MatchMode.Side.PLAYER else opp_name,
					"opponent_name": opp_name,
					"is_break_and_run": is_bnr and frame_player_won,
					"is_run_out": is_ro and frame_player_won,
					"clear_badge": clear_badge,
					"has_critical_miss": not _critical_miss_record.is_empty(),
				}
				_pending_frame_over = true
				_pending_match_over = false
				phase = PlayPhase.SETTLING
				_settle_timer = 1.65 if (_is_tour_match() and not _get_active_tour_opponent().is_empty()) else 1.05
				_settle_token = shot_sandbox.make_token()
				_refresh_hud()
				return

			var player_won := (int(turn_res.get("winner_side", match_mode.winner_side)) == MatchMode.Side.PLAYER)
			var old_tier := int(RankSystem.compute_rank_summary(progress_store).get("tier", 1))
			if not match_mode.tour_station_id.is_empty():
				progress_store.record_tour_match_result(
					"%s|tour_end" % match_mode.series.match_id,
					match_mode.tour_station_id,
					player_won,
					abs(match_mode.player_frames - match_mode.ai_frames),
					match_mode.used_no_top_down_all_match,
					match_mode.used_pro_none_all_match,
					match_mode.tour_rules_revision,
					match_mode.used_realistic_stroke_all_match
				)
			progress_store.record_pve_result(match_mode.difficulty, player_won)
			var new_rank := RankSystem.compute_rank_summary(progress_store)
			var new_tier := int(new_rank.get("tier", 1))
			if new_tier > old_tier:
				_pending_rank_up_text = "★ 段位晋升：L%d %s！" % [new_tier, str(new_rank.get("name", ""))]
				_refresh_menu_progression_ui()
			else:
				_pending_rank_up_text = ""

			if (player_won and not match_mode.tour_station_id.is_empty()) or not _pending_rank_up_text.is_empty():
				_play_ui_unlock_fx()

			if _is_tour_match():
				if opponent_portrait != null:
					opponent_portrait.set_ai_turn_active(false)
				_play_tour_opponent_event(
					"win_player" if player_won else "win_ai",
					false,
					"rage" if player_won else "smug",
					5.0
				)
			else:
				if coach_avatar != null and coach_avatar.is_effectively_enabled():
					coach_avatar.end_pve_shot()
					coach_avatar.trigger_reaction("celebrate" if not player_won else "cheer")
				voice.play_pve_result(player_won)
			_pending_frame_over = false
			_pending_match_over = true
			phase = PlayPhase.SETTLING
			_settle_timer = 1.65 if (_is_tour_match() and not _get_active_tour_opponent().is_empty()) else 1.25
			_settle_token = shot_sandbox.make_token()
			_refresh_hud()
			return

		if next_turn == MatchMode.Side.PLAYER:
			if mobile_ctrl != null:
				mobile_ctrl.set_ai_turn_locked(false)
			if shooter == MatchMode.Side.PLAYER:
				if _is_tour_match():
					var cur_streak := maxi(
						match_mode.player_streak,
						shot_callout_hud.get_streak_count() if shot_callout_hud != null else 0
					)
					var is_notable_pot := (cur_streak >= 2 or _shot_pots_in_stroke >= 2)
					if not is_notable_pot:
						var p_callouts := _resolve_shot_callouts(summary)
						for co in p_callouts:
							var kind := str(co.get("kind", ""))
							var tier := int(co.get("tier", 0))
							var pts := int(co.get("points", 0))
							if kind in ["bank", "multi_bank", "combo", "carom", "masse", "break_pot"] or tier >= 3 or pts >= 700:
								is_notable_pot = true
								break
					if is_notable_pot:
						_play_tour_opponent_event("player_great", true, "tilted", 4.0)
					elif opponent_portrait != null and opponent_portrait.is_portrait_visible():
						opponent_portrait.set_expression("tilted", 2.2)
				else:
					_queue_coach_pot_reaction(summary, false)
			else:
				if _is_tour_match():
					if opponent_portrait != null:
						opponent_portrait.set_ai_turn_active(false)
					if not _ai_miss_voiced_this_shot:
						_play_tour_opponent_event("ai_miss", false, "rage", 4.6)
				else:
					if coach_avatar != null and coach_avatar.is_effectively_enabled():
						coach_avatar.end_pve_shot()
						coach_avatar.trigger_reaction("tease")
					voice.play_pve_ai_miss()
				_ai_early_miss_time = -1.0
				_ai_miss_voiced_this_shot = false

			camera_rig.end_shot()
			user_elevation_deg = 3.0
			if shooter != MatchMode.Side.PLAYER:
				tip_x = 0.0
				tip_y = 0.0
				_ai_elevation_deg = 3.0
			if bool(turn_res.get("ball_in_hand_required", false)):
				replay_ctrl.stop()
				phase = PlayPhase.AIMING
				_update_cue_clearance()
				if not is_vr_mode:
					if _is_top_down_allowed():
						camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)
						table_builder.set_canopy_visible(false)
						_record_top_down_if_playing()
					else:
						camera_rig.set_mode(CameraRig.Mode.ORBIT)
						table_builder.set_canopy_visible(camera_rig.global_position.y < 1.20)
				_enter_ball_in_hand(true, true)
				if is_vr_mode:
					_notify_vr_banner("获得自由球！射线选位，按扳机确认摆放", Color(0.42, 0.96, 0.68), 4.0)
			else:
				phase = PlayPhase.AIMING
				_reset_aim_idle_timer()
				var next_yaw_p: Variant = _compute_nearest_legal_target_yaw(MatchMode.Side.PLAYER)
				if next_yaw_p != null:
					aim_yaw = float(next_yaw_p)
				_update_cue_clearance()
				_preview_dirty = true
				_refresh_hud()
			if shooter != MatchMode.Side.PLAYER:
				_refresh_post_shot_ui_state()
		else:
			if _is_tour_match():
				if opponent_portrait != null:
					opponent_portrait.set_ai_turn_active(true)
				if shooter == MatchMode.Side.PLAYER and foul:
					_play_tour_opponent_event("player_foul", false, "smug", 4.4)
				elif shooter == MatchMode.Side.PLAYER and not foul:
					_play_tour_opponent_event("ai_turn", false, "taunt", 3.8)
				else:
					_play_tour_opponent_event("ai_pot", true, "smug", 4.2)
			else:
				if shooter == MatchMode.Side.PLAYER and foul:
					voice.play_pve_player_foul()
				elif shooter == MatchMode.Side.PLAYER and not foul:
					voice.play_pve_ai_turn()
				else:
					voice.queue_pve_ai_pot()
			camera_rig.end_shot()
			_begin_ai_turn()
		return

	if app_mode == AppMode.GHOST_CHALLENGE:
		var g_res: Dictionary = ghost_mode.last_shot_result
		var g_sub := ghost_mode.sub_mode
		var g_foul := bool(g_res.get("foul", false))
		var g_scratched := bool(g_res.get("scratched", false))
		var g_cont_miss := bool(g_res.get("continued_after_miss", false))
		var g_frame_over := bool(g_res.get("frame_over", false))
		var g_frame_won := bool(g_res.get("frame_won", false))
		var g_outcome := str(g_res.get("outcome", ""))
		var g_potted_ord: Array = g_res.get("potted_ordinary", [])
		var g_eight_potted := bool(g_res.get("eight_potted", false))

		if g_foul or g_scratched or (g_potted_ord.is_empty() and not g_eight_potted):
			_reset_hot_hand_chain(false)

		_finalize_post_shot_analysis(summary)

		# Astra Contract 4: Ghost shot settlement (never count_career; strict formal/miss gating).
		var g_event_key := "%s|f%d|s%d|p" % [ghost_mode.run_id, ghost_mode.frame_index, ghost_mode.frame_shot_index]
		var g_callout_formal := (
			g_sub == GhostChallengeMode.GhostSubMode.CERTIFIED
			or g_sub == GhostChallengeMode.GhostSubMode.DAILY_FIRST
		) and not g_cont_miss
		var g_record_miss := (g_sub != GhostChallengeMode.GhostSubMode.PRACTICE) and not g_cont_miss
		var g_miss_arch := ""
		if g_record_miss and not last_shot_analysis.is_empty():
			g_miss_arch = str(last_shot_analysis.get("miss_archetype", "")).strip_edges()
		var g_callouts := _collect_valid_shot_callouts(summary)
		if not g_callouts.is_empty() or not g_miss_arch.is_empty():
			progress_store.record_formal_shot_event(g_event_key, {
				"count_career": false,
				"callouts": g_callouts,
				"callout_formal": g_callout_formal,
				"miss_archetype": g_miss_arch,
			})

		# Best-Shot Tracker for Certified & Daily Ghost runs (legal non-early-8 potting shots).
		if (
			g_sub != GhostChallengeMode.GhostSubMode.PRACTICE
			and not g_cont_miss
			and not g_foul
			and not g_scratched
			and g_outcome != "early_eight"
			and (not g_potted_ord.is_empty() or g_eight_potted)
		):
			_consider_best_shot(summary, ghost_mode.run_id, ghost_mode.frame_index, ghost_mode.frame_shot_index)

		var g_caps := _build_effective_hud_capabilities()
		hud.apply_capabilities(g_caps)
		hud.update_ghost_hud(ghost_mode.get_ghost_snapshot())
		if mobile_ctrl != null:
			mobile_ctrl.apply_capabilities(g_caps)

		var gb_text := str(g_res.get("banner_text", ""))
		if not gb_text.is_empty():
			var gb_col: Color = g_res.get("banner_color", Color(0.42, 0.90, 0.98))
			hud.show_banner(gb_text, gb_col, 2.8)

		if g_frame_over:
			if not g_frame_won and not g_cont_miss:
				_last_failed_ghost_layout = {
					"state": ghost_mode.last_frame_start_state.duplicate(true),
					"table_id": ghost_mode.table_id,
					"ball_count": ghost_mode.ball_count,
					"failed_ball_idx": int(g_res.get("failed_ball_idx", ghost_mode.last_frame_failed_ball_idx)),
					"seed_str": ghost_mode.current_frame_seed,
				}
				if not last_shot_analysis.is_empty():
					_critical_miss_record = last_shot_analysis.duplicate(true)

			if g_sub == GhostChallengeMode.GhostSubMode.CERTIFIED and not g_cont_miss:
				progress_store.record_ghost_frame_outcome(
					"%s|f%d|outcome" % [ghost_mode.run_id, ghost_mode.frame_index],
					str(ghost_mode.ball_count),
					g_frame_won,
					ghost_mode.cleared_in_frame,
					int(g_res.get("failed_ball_idx", 0))
				)

			if g_frame_won:
				_queue_coach_pot_reaction(summary, true)
			elif g_scratched:
				voice.play_scratch()
				if coach_avatar != null:
					coach_avatar.trigger_reaction("tease")
			elif not g_cont_miss:
				var g_an := ShotEvaluator.analyze(summary, final_state)
				var g_jaw := not (g_an.get("jaw_hit_ball_ids", []) as Array).is_empty()
				var g_whiff := int(g_an.get("first_hit_ball_id", -1)) < 0
				voice.play_miss(g_jaw, g_whiff)
				if coach_avatar != null:
					coach_avatar.trigger_reaction("tease")

			if g_sub == GhostChallengeMode.GhostSubMode.PRACTICE or ghost_mode.stage == GhostChallengeMode.GhostStage.FRAME_RESULT:
				if g_sub == GhostChallengeMode.GhostSubMode.DAILY_FIRST:
					progress_store.update_daily_first_progress(
						ghost_mode.daily_id,
						ghost_mode.player_frames,
						ghost_mode.ghost_frames,
						ghost_mode.best_cleared_in_run,
						ghost_mode.export_full_snapshot()
					)
				_pending_ghost_frame_info = _build_ghost_frame_result_info(g_res)
				_pending_ghost_frame_over = true
				_pending_ghost_series_over = false
				phase = PlayPhase.SETTLING
				_settle_timer = 1.0
				_settle_token = shot_sandbox.make_token()
				_refresh_hud()
				return

			if ghost_mode.stage == GhostChallengeMode.GhostStage.SERIES_RESULT:
				_pending_ghost_series_info = _settle_and_build_ghost_series_info()
				_pending_ghost_frame_over = false
				_pending_ghost_series_over = true
				phase = PlayPhase.SETTLING
				_settle_timer = 1.15
				_settle_token = shot_sandbox.make_token()
				_refresh_hud()
				return

		# Ongoing frame (player potted legally or continuing practice)
		if not g_potted_ord.is_empty():
			_queue_coach_pot_reaction(summary, false)
		phase = PlayPhase.SETTLING
		_settle_timer = SETTLE_DURATION
		_settle_token = shot_sandbox.make_token()
		_refresh_hud()
		return

	if app_mode == AppMode.CHALLENGE:
		CrashDiag.mark("CHALLENGE_EVAL_START")
		var eval_res := challenge_mode.evaluate_player_shot(summary, final_state)
		var outcome := str(eval_res.get("outcome", "failed"))
		CrashDiag.mark("CHALLENGE_EVAL_DONE", "outcome=%s,stars=%d" % [outcome, int(eval_res.get("stars", 0))])
		if outcome == "next_step":
			CrashDiag.mark("VOICE_EVENT_START", "next_step_pot")
			_queue_coach_pot_reaction(summary, false)
			CrashDiag.mark("VOICE_EVENT_DONE", "next_step_pot")
			current_state = (eval_res.get("next_state", final_state) as Dictionary).duplicate(true)
			ball_manager.apply_state(current_state, false)
			_sync_ball_contact_ao()
			hud.update_task_card(_get_challenge_task_card_info())
			_apply_guided_markers()
			hud.show_banner(str(eval_res.get("banner", "漂亮！继续下一杆")), Color(0.36, 0.96, 0.68), 3.0)
			phase = PlayPhase.SETTLING
			_settle_timer = SETTLE_DURATION
			_settle_token = shot_sandbox.make_token()
			_finalize_post_shot_analysis(summary)
			_settle_shot_progress_event(summary, false)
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
			if bool(eval_res.get("master_awarded", false)):
				_play_ui_unlock_fx()
				hud.show_banner("★ 恭喜荣获大师无辅金章！（%s %s）" % [str(stage_now.get("id", "")), str(stage_now.get("title", ""))], Color(1.0, 0.86, 0.24), 4.0)
			CrashDiag.mark("VOICE_EVENT_START", "passed_great" if is_great_stage else "passed_pot")
			_queue_coach_pot_reaction(summary, is_great_stage)
			CrashDiag.mark("VOICE_EVENT_DONE", "passed_great" if is_great_stage else "passed_pot")
		else:
			var analysis: Dictionary = eval_res.get("analysis", ShotEvaluator.analyze(summary, final_state))
			if bool(analysis.get("scratched", false)):
				CrashDiag.mark("VOICE_EVENT_START", "scratch")
				voice.play_scratch()
				if coach_avatar != null:
					coach_avatar.trigger_reaction("tease")
				CrashDiag.mark("VOICE_EVENT_DONE", "scratch")
			else:
				var jaw_hit := not (analysis.get("jaw_hit_ball_ids", []) as Array).is_empty()
				var whiff := int(analysis.get("first_hit_ball_id", -1)) < 0
				CrashDiag.mark("VOICE_EVENT_START", "miss")
				voice.play_miss(jaw_hit, whiff)
				if coach_avatar != null:
					coach_avatar.trigger_reaction("tease")
				CrashDiag.mark("VOICE_EVENT_DONE", "miss")
		_pending_result_eval = eval_res
		phase = PlayPhase.SETTLING
		_settle_timer = SETTLE_DURATION
		_settle_token = shot_sandbox.make_token()
		_finalize_post_shot_analysis(summary)
		_settle_shot_progress_event(summary, false)
		_refresh_hud()
		return

	CrashDiag.mark("VOICE_EVENT_START", "free_play")
	_trigger_free_play_post_shot_voice(summary, final_state)
	CrashDiag.mark("VOICE_EVENT_DONE", "free_play")
	phase = PlayPhase.SETTLING
	_settle_timer = SETTLE_DURATION
	_settle_token = shot_sandbox.make_token()
	_finalize_post_shot_analysis(summary)
	_settle_shot_progress_event(summary, false)
	if active_mode.last_scratched:
		hud.show_banner("母球摔袋！已自动复位至开球线", Color(1.0, 0.45, 0.35), 2.5)
	_refresh_hud()


func _finish_settling() -> void:
	if phase != PlayPhase.SETTLING or _best_shot_replay_active:
		return
	if not _settle_token.is_empty() and not shot_sandbox.is_token_valid(_settle_token):
		return
	CrashDiag.mark("SETTLE_FINISH", "app_mode=%d has_pending=%s sb=%s" % [app_mode, str(not _pending_result_eval.is_empty()), str(shot_sandbox.active)])
	_settle_timer = 0.0
	_settle_token = {}

	if shot_sandbox.active:
		if _pending_sandbox_mastered:
			_pending_sandbox_mastered = false
			camera_rig.end_shot()
			phase = PlayPhase.RESULT
			aim_assist.clear()
			_set_aim_stub_hint_all("")
			var ret_lbl := "▶ 返回原局继续"
			if app_mode == AppMode.GHOST_CHALLENGE:
				ret_lbl = "▶ 返回幽灵挑战继续"
			elif app_mode == AppMode.PVE_MATCH or app_mode == AppMode.LAN_PVP:
				ret_lbl = "▶ 返回对局继续"
			if menu_ctrl != null:
				menu_ctrl.show_sandbox_mastered_modal({
					"hits": shot_sandbox.consecutive_hits,
					"target": ShotPracticeSandbox.MASTERY_STREAK,
					"return_label": ret_lbl,
				})
			_sync_sandbox_hud_ui()
			_refresh_hud()
			_sync_mobile_and_input_state()
			return
		current_state = shot_sandbox.get_pre_shot_state()
		ball_manager.clear_drop_animations()
		ball_manager.apply_state(current_state, false)
		_sync_ball_contact_ao()
		camera_rig.end_shot()
		phase = PlayPhase.AIMING
		_update_cue_clearance()
		_preview_dirty = true
		_refresh_hud()
		return

	if app_mode == AppMode.LAN_PVP and _pending_frame_over:
		_pending_frame_over = false
		phase = PlayPhase.RESULT
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
			mobile_ctrl.set_bih_cancel_allowed(true)
		hud.set_match_hud_visible(false)
		var l_ready := lan_session != null and lan_session.local_frame_ready and lan_session.frame_ready_for_frame == match_mode.frame_index
		var p_ready := lan_session != null and lan_session.peer_frame_ready and lan_session.frame_ready_for_frame == match_mode.frame_index
		_pending_frame_result_info["local_ready"] = l_ready
		_pending_frame_result_info["peer_ready"] = p_ready
		menu_ctrl.show_frame_result_modal(_pending_frame_result_info)
		menu_ctrl.update_pvp_frame_ready(l_ready, p_ready, match_mode.frame_index + 1)
		_refresh_post_shot_ui_state()
		_sync_mobile_and_input_state()
		return

	if app_mode == AppMode.LAN_PVP and _pending_match_over:
		_pending_match_over = false
		phase = PlayPhase.RESULT
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
			mobile_ctrl.set_bih_cancel_allowed(true)
		hud.set_match_hud_visible(false)
		var l_ready := lan_session.local_rematch_ready if lan_session != null else false
		var p_ready := lan_session.peer_rematch_ready if lan_session != null else false
		menu_ctrl.show_pvp_match_result(
			match_mode.get_match_snapshot(),
			progress_store.get_pvp_stats(),
			l_ready,
			p_ready
		)
		_refresh_post_shot_ui_state()
		_sync_mobile_and_input_state()
		return

	if app_mode == AppMode.PVE_MATCH and _pending_frame_over:
		_pending_frame_over = false
		phase = PlayPhase.RESULT
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
			mobile_ctrl.set_bih_cancel_allowed(true)
		hud.set_match_hud_visible(false)
		menu_ctrl.show_frame_result_modal(_pending_frame_result_info)
		_refresh_post_shot_ui_state()
		_sync_mobile_and_input_state()
		return

	if app_mode == AppMode.PVE_MATCH and _pending_match_over:
		_pending_match_over = false
		phase = PlayPhase.RESULT
		if mobile_ctrl != null:
			mobile_ctrl.set_ai_turn_locked(false)
			mobile_ctrl.set_bih_cancel_allowed(true)
		hud.set_match_hud_visible(false)
		if is_vr_mode:
			var snap_over := match_mode.get_match_snapshot()
			var won := int(snap_over.get("winner_side", -1)) == MatchMode.Side.PLAYER
			var opp_vr_name := _get_pve_opponent_short_name()
			_notify_vr_banner("★ 恭喜获胜！按 B/Y 或从菜单再来一局" if won else ("◆ %s险胜！按 B/Y 或从菜单再战" % opp_vr_name), Color(0.36, 0.98, 0.68) if won else Color(1.0, 0.66, 0.30), 6.0)
			if vr_world_ui != null and vr_session != null:
				vr_world_ui.open_menu(vr_session.get_head_world_transform())
		else:
			var snap_res := match_mode.get_match_snapshot()
			var p_shots_m := int(snap_res.get("player_shots", 0))
			var p_pot_shots_m := int(snap_res.get("player_pot_shots", 0))
			snap_res["pot_rate"] = (float(p_pot_shots_m) / float(p_shots_m)) if p_shots_m > 0 else 0.0
			snap_res["max_run"] = int(snap_res.get("player_best_streak", 0))
			snap_res["is_break_and_run"] = int(snap_res.get("player_break_and_runs", 0)) > 0
			snap_res["is_run_out"] = int(snap_res.get("player_run_outs", 0)) > 0
			snap_res["has_critical_miss"] = not _critical_miss_record.is_empty()
			var can_bs_pve := best_shot_tracker.has_record() and not _is_best_shot_replay_blocked_by_lan()
			snap_res["can_replay_best_shot"] = can_bs_pve
			if can_bs_pve:
				snap_res["best_shot_label"] = str(best_shot_tracker.get_record().get("callout_label", ""))
			if not _pending_rank_up_text.is_empty():
				snap_res["rank_up_text"] = _pending_rank_up_text
			_last_match_result_snapshot = snap_res.duplicate(true)
			menu_ctrl.show_match_result(snap_res, progress_store.get_pve_stats())
		_refresh_post_shot_ui_state()
		_sync_mobile_and_input_state()
		return

	if app_mode == AppMode.GHOST_CHALLENGE and _pending_ghost_frame_over:
		_pending_ghost_frame_over = false
		phase = PlayPhase.RESULT
		hud.set_match_hud_visible(false)
		menu_ctrl.show_ghost_frame_result(_pending_ghost_frame_info)
		_refresh_post_shot_ui_state()
		_sync_mobile_and_input_state()
		return

	if app_mode == AppMode.GHOST_CHALLENGE and _pending_ghost_series_over:
		_pending_ghost_series_over = false
		phase = PlayPhase.RESULT
		hud.set_match_hud_visible(false)
		menu_ctrl.show_ghost_series_result(_pending_ghost_series_info)
		_refresh_post_shot_ui_state()
		_sync_mobile_and_input_state()
		return

	if app_mode == AppMode.CHALLENGE and not _pending_result_eval.is_empty():
		var eval_res := _pending_result_eval
		_pending_result_eval = {}
		phase = PlayPhase.RESULT
		hud.update_task_card(_get_challenge_task_card_info())
		var stage: Dictionary = _stages[_current_stage_idx]
		var has_next := (_current_stage_idx + 1) < _stages.size()
		if is_vr_mode:
			var passed := str(eval_res.get("outcome", "")) == "passed"
			var stars := int(eval_res.get("stars", 0))
			_notify_vr_banner(
				"★ 挑战过关！评分 %d 星 · 按 B/Y 打开菜单" % stars if passed else "◆ 挑战未达标 · 按 B/Y 菜单重试",
				Color(0.36, 0.98, 0.68) if passed else Color(1.0, 0.62, 0.34),
				5.5
			)
		else:
			CrashDiag.mark("SHOW_STAGE_RESULT_START", str(stage.get("id", "")))
			menu_ctrl.show_stage_result(stage, eval_res, has_next)
			CrashDiag.mark("SHOW_STAGE_RESULT_END", str(stage.get("id", "")))
		_refresh_post_shot_ui_state()
		_sync_mobile_and_input_state()
		return

	phase = PlayPhase.AIMING
	_reset_aim_idle_timer()
	camera_rig.end_shot()

	if app_mode != AppMode.CHALLENGE:
		user_elevation_deg = 3.0

	var cue_now := _get_cue_pos()
	var target_pocketed := (_last_target_ball_id > 0 and active_mode.potted_ids.has(_last_target_ball_id))
	var cue_moved := cue_now.distance_to(_cue_pos_at_shot) >= 0.12
	if target_pocketed or cue_moved or active_mode.last_scratched:
		var next_yaw: Variant = (
			_compute_nearest_ghost_target_yaw(current_state)
			if app_mode == AppMode.GHOST_CHALLENGE
			else _compute_nearest_object_ball_yaw(current_state)
		)
		if next_yaw != null:
			aim_yaw = float(next_yaw)

	_update_cue_clearance()
	_preview_dirty = true
	_refresh_post_shot_ui_state()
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
	if _is_ai_turn_phase() or _is_remote_turn_locked():
		return
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	tip_x = tx
	tip_y = ty
	_clamp_tip()
	_preview_dirty = true
	_hud_dirty = true


func _reset_tip() -> void:
	if _is_ai_turn_phase() or _is_remote_turn_locked():
		return
	var was_manual_elev := user_elevation_deg > 3.5
	tip_x = 0.0
	tip_y = 0.0
	user_elevation_deg = 3.0
	_update_cue_clearance()
	_preview_dirty = true
	_hud_dirty = true
	var msg := "击球点与杆角已回中" if was_manual_elev else "击球点已回中"
	hud.show_banner(msg, Color(0.75, 0.90, 1.0), 0.9)


func _on_hud_elevation_changed(deg: float) -> void:
	if _is_ai_turn_phase() or _is_remote_turn_locked():
		return
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	user_elevation_deg = clampf(deg, 3.0, 65.0)
	_preview_dirty = true
	_hud_dirty = true


func _on_hud_power_changed(speed_mps: float) -> void:
	if _is_ai_turn_phase() or _is_remote_turn_locked():
		return
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	preset_power = clampf(speed_mps, MIN_POWER, MAX_POWER)
	_preview_dirty = true
	_hud_dirty = true


func _on_hud_action(action: String) -> void:
	var caps := _build_effective_hud_capabilities()
	match action:
		"toggle_settings":
			toggle_settings_menu()
		"open_equipment":
			open_equipment_modal()
		"open_glossary":
			open_stage_glossary()
		"stop_best_shot_replay":
			stop_best_shot_replay()
		"close_settings":
			if cue_rack_showroom != null and cue_rack_showroom.is_open():
				cue_rack_showroom.close_showroom()
			elif pre_match_modal != null and pre_match_modal.is_open():
				pre_match_modal.close_modal()
			elif ghost_select_modal != null and ghost_select_modal.is_open():
				ghost_select_modal.close_modal()
			elif profile_modal != null and profile_modal.is_open():
				profile_modal.close_modal()
			elif tour_select_modal != null and tour_select_modal.is_open():
				tour_select_modal.close_modal()
			elif equipment_modal != null and equipment_modal.is_open():
				close_equipment_modal()
			elif glossary_modal != null and glossary_modal.is_open():
				glossary_modal.close()
			elif settings_menu != null and settings_menu.is_open():
				settings_menu.close(true)
		"retry_result":
			if app_mode == AppMode.CHALLENGE:
				retry_challenge_stage()
		"skip_coach_demo":
			if _demo_active:
				_finish_coach_demo_to_player()
		"skip_settling":
			if phase == PlayPhase.SETTLING:
				_finish_settling()
		"shoot":
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			if phase == PlayPhase.AIMING:
				trigger_shot(preset_power)
		"toggle_camera":
			if not _is_top_down_allowed():
				hud.show_banner("本场规则已禁用俯视视角", Color(1.0, 0.72, 0.32), 1.6)
				return
			_set_peek_crouch(false)
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.toggle_aim_topdown()
			if camera_rig.mode == CameraRig.Mode.TOP_DOWN:
				_record_top_down_if_playing()
			table_builder.set_overhead_fixture_visible(camera_rig.mode != CameraRig.Mode.TOP_DOWN)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
			_hud_dirty = true
			_sync_mobile_and_input_state()
		"cam_aim":
			_set_peek_crouch(false)
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.set_mode(CameraRig.Mode.AIM)
			table_builder.set_overhead_fixture_visible(true)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
			_hud_dirty = true
			_sync_mobile_and_input_state()
		"cam_top_down":
			if not _is_top_down_allowed():
				hud.show_banner("本场规则已禁用俯视视角", Color(1.0, 0.72, 0.32), 1.6)
				return
			_set_peek_crouch(false)
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)
			_record_top_down_if_playing()
			table_builder.set_overhead_fixture_visible(false)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
			_hud_dirty = true
			_sync_mobile_and_input_state()
		"cam_orbit":
			_set_peek_crouch(false)
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.set_mode(CameraRig.Mode.ORBIT)
			table_builder.set_overhead_fixture_visible(camera_rig.global_position.y < 1.20)
			hud.show_banner(camera_rig.get_mode_name(), Color(0.55, 0.88, 1.0), 1.1)
			_hud_dirty = true
			_sync_mobile_and_input_state()
		"cycle_shot_cam":
			if phase == PlayPhase.SETTLING:
				_finish_settling()
			camera_rig.cycle_post_shot_policy(_is_top_down_allowed())
			if camera_rig.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN:
				_record_top_down_if_playing()
			_hud_dirty = true
			hud.show_banner("击球后镜头：" + camera_rig.get_post_shot_policy_name(), Color(0.55, 0.88, 1.0), 1.3)
		"undo":
			if shot_sandbox.active:
				reset_sandbox_attempt()
			else:
				undo_last_shot()
		"replay": start_replay()
		"speed_down":
			var sp := replay_ctrl.cycle_speed_down()
			_hud_dirty = true
			hud.show_banner("回放倍速：%.2fx" % sp, Color(0.55, 0.88, 1.0), 1.1)
		"speed_up":
			var sp := replay_ctrl.cycle_speed_up()
			_hud_dirty = true
			hud.show_banner("回放倍速：%.2fx" % sp, Color(0.55, 0.88, 1.0), 1.1)
		"assist":
			cycle_aim_assist()
		"toggle_error_review":
			toggle_error_review()
		"enter_retry_sandbox":
			enter_retry_sandbox()
		"sandbox_reset_shot":
			reset_sandbox_attempt()
		"sandbox_toggle_physics_lab":
			toggle_sandbox_physics_lab()
		"exit_retry_sandbox":
			exit_retry_sandbox()
		"ball_in_hand":
			if not shot_sandbox.active and bool(caps.get("allow_ball_in_hand", false)):
				toggle_ball_in_hand()
		"toggle_cloth": toggle_cloth_theme()
		"next_music": _on_next_music_requested()
		"ui_scale": cycle_ui_scale()
		"open_settings": open_settings_menu()
		"toggle_help":
			if not is_mobile_mode:
				hud.toggle_help()
		"preset_8ball":
			if not shot_sandbox.active and bool(caps.get("allow_rack_presets", false)):
				load_rack_preset("chinese_8ball")
		"preset_cuts":
			if not shot_sandbox.active and bool(caps.get("allow_rack_presets", false)):
				load_rack_preset("practice_cuts")
		"preset_two":
			if not shot_sandbox.active and bool(caps.get("allow_rack_presets", false)):
				load_rack_preset("sandbox_two_ball")
		"cycle_free_preset":
			if not shot_sandbox.active and bool(caps.get("allow_rack_presets", false)):
				var idx := FREE_PRESET_CYCLE.find(free_play_mode.active_preset)
				var next_preset := FREE_PRESET_CYCLE[(idx + 1) % FREE_PRESET_CYCLE.size()]
				load_rack_preset(next_preset)
		"coach_demo":
			if not shot_sandbox.active and bool(caps.get("allow_coach_demo", false)):
				start_coach_guided()
		"stage_select": open_stage_select()
		"main_menu": enter_main_menu()


# ---------------------------------------------------------------------------
# Aim Assist Mode Isolation, Peek Crouch, Causal Error Review & Retry Sandbox
# ---------------------------------------------------------------------------

func _set_aim_stub_hint_all(text: String) -> void:
	var cleaned := text.strip_edges()
	if cleaned == _last_aim_stub_hint:
		return
	_last_aim_stub_hint = cleaned
	if hud != null:
		hud.set_aim_stub_hint(cleaned)
	if mobile_ctrl != null:
		mobile_ctrl.set_aim_stub_hint(cleaned)


func _format_aim_assist_banner(mode_id: String, in_sandbox: bool = false) -> String:
	var prefix := "沙盒辅助瞄准：" if in_sandbox else "辅助瞄准："
	match mode_id:
		AimAssist.MODE_GEOMETRIC_PRO:
			return prefix + "实战短线（母球线 + 目标短箭头）"
		AimAssist.MODE_SIGHT_LINE:
			return prefix + "老炮准星（仅母球方向线，无目标箭头）"
		AimAssist.MODE_PRO_NONE:
			return prefix + "职业盲打（纯实景无辅助线）"
		AimAssist.MODE_PHYSICS_LAB:
			return prefix + "物理透视（完整物理落点预演）"
		_:
			return prefix + aim_assist.get_level_name()


func cycle_aim_assist() -> String:
	if shot_sandbox.active:
		if phase == PlayPhase.SETTLING:
			_finish_settling()
		aim_assist.cycle_level(true)
		shot_sandbox.sandbox_aim_mode = aim_assist.get_mode_id()
		_preview_dirty = true
		_hud_dirty = true
		_sync_sandbox_hud_ui()
		hud.show_banner(_format_aim_assist_banner(aim_assist.get_mode_id(), true), Color(0.55, 0.95, 0.72), 1.6)
		_sync_mobile_and_input_state()
		return aim_assist.get_level_name()

	var allowed_modes: Array = active_rule_policy.get("allowed_aim_modes", [])
	var caps := _build_effective_hud_capabilities()
	if allowed_modes.size() <= 1 or not bool(caps.get("allow_aim_assist_cycle", true)):
		hud.show_banner("本场规则已锁定辅助线：%s" % aim_assist.get_level_name(), Color(1.0, 0.72, 0.32), 1.6)
		return aim_assist.get_level_name()

	if phase == PlayPhase.SETTLING:
		_finish_settling()

	var next_mode := SessionRulePolicy.next_allowed_aim_mode(active_rule_policy, aim_assist.get_mode_id())
	aim_assist.set_mode_id(next_mode)
	if app_mode == AppMode.GHOST_CHALLENGE and ghost_mode != null and ghost_mode.stage == GhostChallengeMode.GhostStage.PLAYING:
		ghost_mode.record_session_aim_mode(next_mode)
	if bool(active_rule_policy.get("persist_aim_changes", false)):
		graphics_settings.set_value("aim_assist_mode", aim_assist.get_mode_id())
		graphics_settings.save_settings()
	_preview_dirty = true
	_hud_dirty = true
	hud.show_banner(_format_aim_assist_banner(aim_assist.get_mode_id(), false), Color(0.55, 0.95, 0.72), 1.6)
	_sync_mobile_and_input_state()
	return aim_assist.get_level_name()


func _on_peek_crouch_changed(active: bool) -> void:
	if active:
		var allowed := (
			app_mode != AppMode.MENU
			and phase == PlayPhase.AIMING
			and camera_rig.mode == CameraRig.Mode.AIM
			and not _is_any_modal_open()
			and not _demo_active
			and not _is_ai_turn_phase()
			and not _is_remote_turn_locked()
			and not is_vr_mode
		)
		if not allowed:
			_set_peek_crouch(false)
			return
	_set_peek_crouch(active)


func _set_peek_crouch(active: bool) -> void:
	if _peek_crouch_active == active:
		if not active:
			if camera_rig != null and camera_rig.is_peek_crouch_active():
				camera_rig.set_peek_crouch(false)
			if hud != null:
				hud.set_peek_crouch_state(false)
		return
	_peek_crouch_active = active
	if camera_rig != null:
		camera_rig.set_peek_crouch(active)
	if hud != null:
		hud.set_peek_crouch_state(active)


func _is_active_lan_match() -> bool:
	if app_mode != AppMode.LAN_PVP:
		return false
	return not match_mode.match_over


func _is_settled_stable_for_sandbox() -> bool:
	if app_mode == AppMode.MENU or _best_shot_replay_active:
		return false
	if shot_sandbox.active:
		return false
	if _demo_active or _is_coach_demo_playback or replay_ctrl.playing:
		return false
	if phase == PlayPhase.SIMULATING or phase == PlayPhase.SETTLING or phase == PlayPhase.CHARGING:
		return false
	if phase == PlayPhase.SAND_TABLE_BRIEF or phase == PlayPhase.COACH_DEMO_PREP or phase == PlayPhase.COACH_DEMO_WAIT:
		return false
	if _is_ai_turn_phase() or _ai_shot_in_flight:
		return false
	if phase == PlayPhase.REMOTE_WAIT or _pvp_awaiting_shot_commit:
		return false
	if _pending_match_over or _pending_frame_over or _pending_ghost_frame_over or _pending_ghost_series_over or not _pending_result_eval.is_empty():
		return false
	return phase == PlayPhase.AIMING or phase == PlayPhase.BALL_IN_HAND or phase == PlayPhase.RESULT


func _can_enter_retry_sandbox_now() -> bool:
	return shot_sandbox.can_enter(_is_active_lan_match(), _is_settled_stable_for_sandbox(), last_shot_analysis)


func _collect_valid_shot_callouts(summary: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var callouts := _resolve_shot_callouts(summary)
	for co in callouts:
		var kind := str(co.get("kind", "")).strip_edges()
		if kind == "scratch" or kind.is_empty():
			continue
		if ProgressStore.CALLOUT_KINDS.has(kind):
			out.append(kind)
	return out


func _settle_shot_progress_event(
	summary: Dictionary,
	is_formal: bool,
	turn_res: Dictionary = {},
	shooter: int = 0
) -> void:
	if shot_sandbox.active or progress_store == null:
		return
	var callouts := _collect_valid_shot_callouts(summary)
	var miss_arch := ""
	if _last_shot_was_local_player and not last_shot_analysis.is_empty():
		miss_arch = str(last_shot_analysis.get("miss_archetype", "")).strip_edges()
	if is_formal:
		var m_id := str(turn_res.get("match_id", match_mode.series.match_id))
		var f_idx := int(turn_res.get("frame_index", match_mode.frame_index))
		var s_idx := int(turn_res.get("shot_index", match_mode.frame_shot_index))
		var event_key := "%s|%d|%d|%d" % [m_id, f_idx, s_idx, shooter]
		var pot_happened := bool(turn_res.get("pot_happened", false))
		var legal_pots: Array = turn_res.get("legal_pots", [])
		var pots_in_shot := legal_pots.size() if pot_happened else 0
		var is_foul := bool(turn_res.get("foul", false))
		var streak := match_mode.player_streak if shooter == MatchMode.Side.PLAYER else match_mode.ai_streak
		progress_store.record_formal_shot_event(event_key, {
			"count_career": true,
			"pot_happened": pot_happened,
			"pots_in_shot": pots_in_shot,
			"is_break": _shot_is_opening_break,
			"is_foul": is_foul,
			"streak": streak,
			"callouts": callouts,
			"callout_formal": true,
			"miss_archetype": miss_arch,
		})
	else:
		if callouts.is_empty() and miss_arch.is_empty():
			return
		_non_formal_shot_seq += 1
		var mode_tag := active_mode.get_mode_id() if active_mode != null else "free_play"
		var nf_key := "nf|%s|%s|%d" % [_session_run_id, mode_tag, _non_formal_shot_seq]
		progress_store.record_formal_shot_event(nf_key, {
			"count_career": false,
			"callouts": callouts,
			"callout_formal": false,
			"miss_archetype": miss_arch,
		})


func _finalize_post_shot_analysis(summary: Dictionary) -> void:
	if shot_sandbox.active or not _last_shot_was_local_player:
		return
	if _last_pre_shot_state.is_empty() or summary.is_empty():
		return
	last_shot_analysis = ShotAnalysis.build_record(
		_last_pre_shot_state,
		_last_intended_shot,
		_last_executed_shot,
		summary,
		sim_bridge,
		sim_bridge.get_table_geometry()
	)
	_error_review_active = false
	if aim_assist != null:
		aim_assist.clear_error_comparison()
	_refresh_post_shot_ui_state()


func _clear_post_shot_analysis_ui(clear_record: bool = true) -> void:
	_error_review_active = false
	if aim_assist != null:
		aim_assist.clear_error_comparison()
	if clear_record:
		last_shot_analysis = {}
		_last_pre_shot_state = {}
		_last_intended_shot = {}
		_last_executed_shot = {}
		_last_shot_was_local_player = false
	if hud != null:
		if clear_record:
			hud.clear_post_shot_analysis()
		else:
			hud.set_post_shot_analysis(last_shot_analysis, false, _can_enter_retry_sandbox_now())
	if mobile_ctrl != null:
		if clear_record:
			mobile_ctrl.set_post_shot_actions_visible(false, false, false)
		else:
			mobile_ctrl.set_post_shot_actions_visible(not last_shot_analysis.is_empty(), _can_enter_retry_sandbox_now(), false)


func _refresh_post_shot_ui_state() -> void:
	if shot_sandbox.active:
		if hud != null:
			hud.clear_post_shot_analysis()
		if mobile_ctrl != null:
			mobile_ctrl.set_post_shot_actions_visible(false, false, false)
		return
	var has_rec := not last_shot_analysis.is_empty()
	var can_retry := _can_enter_retry_sandbox_now()
	if hud != null:
		if has_rec:
			hud.set_post_shot_analysis(last_shot_analysis, _error_review_active, can_retry)
		else:
			hud.clear_post_shot_analysis()
	if mobile_ctrl != null:
		if _error_review_active and has_rec:
			mobile_ctrl.set_post_shot_actions_visible(false, false, true)
		else:
			mobile_ctrl.set_post_shot_actions_visible(has_rec, can_retry, false)


func toggle_error_review() -> bool:
	if shot_sandbox.active or last_shot_analysis.is_empty():
		_error_review_active = false
		if aim_assist != null:
			aim_assist.clear_error_comparison()
		_preview_dirty = true
		_refresh_post_shot_ui_state()
		return false
	_error_review_active = not _error_review_active
	if _error_review_active:
		if not last_shot_analysis.has("correction_tip"):
			last_shot_analysis["correction_tip"] = ShotAnalysis.verify_correction_hint(sim_bridge, last_shot_analysis)
		if aim_assist != null:
			aim_assist.clear()
			aim_assist.render_error_comparison(last_shot_analysis)
	else:
		if aim_assist != null:
			aim_assist.clear_error_comparison()
		_preview_dirty = true
	_refresh_post_shot_ui_state()
	return _error_review_active


func is_in_retry_sandbox() -> bool:
	return shot_sandbox.active


func get_sandbox_token() -> Dictionary:
	return shot_sandbox.make_token()


func enter_critical_miss_sandbox() -> bool:
	if shot_sandbox.active or _best_shot_replay_active:
		return false
	var allowed_mode := false
	if app_mode == AppMode.PVE_MATCH:
		allowed_mode = (match_mode.stage == SeriesState.MatchStage.FRAME_RESULT or match_mode.stage == SeriesState.MatchStage.MATCH_RESULT)
	elif app_mode == AppMode.GHOST_CHALLENGE:
		allowed_mode = (ghost_mode.stage == GhostChallengeMode.GhostStage.FRAME_RESULT or ghost_mode.stage == GhostChallengeMode.GhostStage.SERIES_RESULT)
	if not allowed_mode:
		return false
	if _critical_miss_record.is_empty():
		return false
	if not shot_sandbox.can_enter(false, _is_settled_stable_for_sandbox(), _critical_miss_record):
		return false
	return _enter_retry_sandbox_with_record(_critical_miss_record.duplicate(true))


func enter_retry_sandbox() -> bool:
	if not _can_enter_retry_sandbox_now():
		return false
	return _enter_retry_sandbox_with_record(last_shot_analysis.duplicate(true))


func _enter_retry_sandbox_with_record(record: Dictionary) -> bool:
	_pending_sandbox_mastered = false
	_set_peek_crouch(false)

	var mode_snap: Dictionary = {}
	if active_mode != null and active_mode.has_method("export_full_snapshot"):
		mode_snap = active_mode.call("export_full_snapshot")

	var suspended_snapshot := {
		"app_mode": app_mode,
		"mode_id": active_mode.get_mode_id() if active_mode != null else "free_play",
		"mode_snapshot": mode_snap,
		"match_stage": match_mode.stage if match_mode != null else SeriesState.MatchStage.PLAYING,
		"current_state": current_state.duplicate(true),
		"phase": phase,
		"aim_yaw": aim_yaw,
		"preset_power": preset_power,
		"tip_x": tip_x,
		"tip_y": tip_y,
		"user_elevation_deg": user_elevation_deg,
		"elevation_deg": effective_elevation_deg,
		"aim_assist_mode": aim_assist.get_mode_id(),
		"rule_policy": active_rule_policy.duplicate(true),
		"camera_mode": camera_rig.mode,
		"streak_count": shot_callout_hud.get_streak_count() if shot_callout_hud != null else 0,
		"chain_score": shot_callout_hud.get_chain_score() if shot_callout_hud != null else 0,
		"hot_tier": shot_callout_hud.get_hot_tier() if shot_callout_hud != null else 0,
		"announced_hot_tier": _announced_hot_tier,
		"visual_hot_tier": _visual_hot_tier,
		"ai_turn_pending": (app_mode == AppMode.PVE_MATCH and match_mode.stage == SeriesState.MatchStage.PLAYING and match_mode.current_turn == MatchMode.Side.AI),
		"frame_result_visible": menu_ctrl.is_frame_result_visible() if menu_ctrl != null else false,
		"frame_result_info": _pending_frame_result_info.duplicate(true),
		"match_result_visible": menu_ctrl.is_match_result_visible() if menu_ctrl != null else false,
		"match_result_snapshot": _last_match_result_snapshot.duplicate(true),
		"ghost_frame_result_visible": menu_ctrl.is_ghost_frame_result_visible() if menu_ctrl != null else false,
		"ghost_frame_result_info": _pending_ghost_frame_info.duplicate(true),
		"ghost_series_result_visible": menu_ctrl.is_ghost_series_result_visible() if menu_ctrl != null else false,
		"ghost_series_result_info": _pending_ghost_series_info.duplicate(true),
		"last_failed_ghost_layout": _last_failed_ghost_layout.duplicate(true),
		"best_shot_snapshot": best_shot_tracker.export_snapshot(),
		"stage_result_visible": menu_ctrl.is_result_visible() if menu_ctrl != null else false,
		"stage_eval_result": challenge_mode.last_eval_result.duplicate(true) if challenge_mode != null else {},
		"match_hud_visible": hud.is_match_hud_visible() if hud != null else false,
		"bih_mandatory": _bih_mandatory,
		"last_shot_analysis": last_shot_analysis.duplicate(true),
		"critical_miss_record": _critical_miss_record.duplicate(true),
		"last_shot_summary_text": _last_shot_summary_text,
		"last_pre_shot_state": _last_pre_shot_state.duplicate(true),
		"last_intended_shot": _last_intended_shot.duplicate(true),
		"last_executed_shot": _last_executed_shot.duplicate(true),
		"equipment": get_active_equipment(),
	}

	var res := shot_sandbox.enter(record, suspended_snapshot, aim_assist.get_mode_id())
	if not bool(res.get("ok", false)):
		return false

	active_rule_policy = SessionRulePolicy.for_sandbox(str(res.get("aim_mode", aim_assist.get_mode_id())))
	_cancel_active_actions()
	_sync_stroke_and_miscue_runtime()
	_error_review_active = false
	if aim_assist != null:
		aim_assist.clear_error_comparison()
		aim_assist.clear()
	if menu_ctrl != null:
		menu_ctrl.hide_all()
	if hud != null:
		hud.set_hud_visible(true)
		hud.set_match_hud_visible(false)
		hud.update_task_card({})
		hud.set_coach_guide(false)
		hud.clear_post_shot_analysis()
	if mobile_ctrl != null:
		mobile_ctrl.set_ai_turn_locked(false)
		mobile_ctrl.set_coach_guide(false)
		mobile_ctrl.set_post_shot_actions_visible(false, false, false)

	_apply_sandbox_shot_setup(res)
	_sync_sandbox_hud_ui()
	hud.show_banner("◆ 已进入单杆练习沙盒（不影响原局比分）：反复练同一杆，连进 3 次掌握，点上方「返回原局」继续", Color(0.98, 0.84, 0.36), 3.6)
	_refresh_hud()
	_sync_mobile_and_input_state()
	return true


func _on_sandbox_mastered_return_requested() -> void:
	exit_retry_sandbox()


func _on_sandbox_mastered_continue_requested() -> void:
	_pending_sandbox_mastered = false
	if menu_ctrl != null:
		menu_ctrl.hide_all()
	if shot_sandbox.active:
		reset_sandbox_attempt()


func reset_sandbox_attempt() -> bool:
	if not shot_sandbox.active:
		return false
	_set_peek_crouch(false)
	var res := shot_sandbox.reset_attempt()
	if not bool(res.get("ok", false)):
		return false
	_cancel_active_actions()
	_apply_sandbox_shot_setup(res)
	_sync_sandbox_hud_ui()
	hud.show_banner("已重摆此杆", Color(0.98, 0.88, 0.45), 1.4)
	_refresh_hud()
	_sync_mobile_and_input_state()
	return true


func toggle_sandbox_physics_lab() -> String:
	if not shot_sandbox.active:
		return aim_assist.get_mode_id()
	var next_mode := shot_sandbox.toggle_physics_lab()
	aim_assist.set_mode_id(next_mode)
	_preview_dirty = true
	_hud_dirty = true
	_sync_sandbox_hud_ui()
	hud.show_banner("沙盒辅助线：" + aim_assist.get_level_name(), Color(0.45, 0.92, 1.0), 1.4)
	_sync_mobile_and_input_state()
	return next_mode


func exit_retry_sandbox() -> bool:
	_pending_sandbox_mastered = false
	if menu_ctrl != null and menu_ctrl.is_sandbox_mastered_visible():
		menu_ctrl.hide_all()
	if not shot_sandbox.active:
		return false
	_set_peek_crouch(false)
	var res := shot_sandbox.exit_sandbox()
	if not bool(res.get("ok", false)):
		return false
	_cancel_active_actions()
	var snap: Dictionary = res.get("suspended_snapshot", {})
	_restore_from_sandbox_snapshot(snap)
	return true


func _apply_sandbox_shot_setup(res: Dictionary) -> void:
	var pre_state_var: Variant = res.get("pre_shot_state", {})
	if pre_state_var is Dictionary:
		current_state = (pre_state_var as Dictionary).duplicate(true)
	var pre_in_var: Variant = res.get("pre_shot_input", {})
	if pre_in_var is Dictionary:
		var pre_in := pre_in_var as Dictionary
		aim_yaw = float(pre_in.get("aim_yaw", aim_yaw))
		tip_x = float(pre_in.get("tip_x", 0.0))
		tip_y = float(pre_in.get("tip_y", 0.0))
		user_elevation_deg = clampf(float(pre_in.get("user_elevation_deg", 3.0)), 3.0, 65.0)
		preset_power = clampf(float(pre_in.get("speed", preset_power)), MIN_POWER, MAX_POWER)
	aim_assist.set_mode_id(str(res.get("aim_mode", shot_sandbox.sandbox_aim_mode)))
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()
	phase = PlayPhase.AIMING
	camera_rig.end_shot()
	camera_rig.set_mode(CameraRig.Mode.AIM)
	_update_cue_clearance()
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	_preview_dirty = true


func _sync_sandbox_hud_ui() -> void:
	var lab_on := (aim_assist.get_mode_id() == AimAssist.MODE_PHYSICS_LAB)
	if hud != null:
		hud.set_sandbox_state(shot_sandbox.active, shot_sandbox.consecutive_hits, shot_sandbox.mastered, lab_on)
	if mobile_ctrl != null:
		mobile_ctrl.set_sandbox_hud_state(shot_sandbox.active, shot_sandbox.consecutive_hits, shot_sandbox.mastered, lab_on)


func _restore_from_sandbox_snapshot(snap: Dictionary) -> void:
	app_mode = int(snap.get("app_mode", app_mode))
	var mode_id := str(snap.get("mode_id", ""))
	match mode_id:
		"challenge":
			active_mode = challenge_mode
			game_mode = challenge_mode
		"pve_match", "lan_pvp":
			active_mode = match_mode
			game_mode = match_mode
		"ghost_challenge":
			active_mode = ghost_mode
			game_mode = ghost_mode
		_:
			active_mode = free_play_mode
			game_mode = free_play_mode

	var mode_snap_var: Variant = snap.get("mode_snapshot", {})
	if mode_snap_var is Dictionary and active_mode != null and active_mode.has_method("restore_full_snapshot"):
		active_mode.call("restore_full_snapshot", mode_snap_var as Dictionary)

	var cs_var: Variant = snap.get("current_state", {})
	if cs_var is Dictionary and not (cs_var as Dictionary).is_empty():
		current_state = (cs_var as Dictionary).duplicate(true)
	var eq_var: Variant = snap.get("equipment", {})
	if eq_var is Dictionary and not (eq_var as Dictionary).is_empty():
		var eq_d := eq_var as Dictionary
		var eq_t := str(eq_d.get("table_id", _active_table_id))
		var eq_c := str(eq_d.get("cue_id", _active_cue_id))
		var eq_tp := str(eq_d.get("tip_id", _active_tip_id))
		if eq_t != _active_table_id or eq_c != _active_cue_id or eq_tp != _active_tip_id:
			_apply_equipment_internal(eq_t, eq_c, eq_tp, false)
	ball_manager.clear_drop_animations()
	ball_manager.apply_state(current_state, false)
	_sync_ball_contact_ao()

	aim_yaw = float(snap.get("aim_yaw", aim_yaw))
	preset_power = float(snap.get("preset_power", preset_power))
	tip_x = float(snap.get("tip_x", 0.0))
	tip_y = float(snap.get("tip_y", 0.0))
	user_elevation_deg = clampf(float(snap.get("user_elevation_deg", snap.get("elevation_deg", 3.0))), 3.0, 65.0)
	_update_cue_clearance()

	var rp_var: Variant = snap.get("rule_policy", {})
	if rp_var is Dictionary and not (rp_var as Dictionary).is_empty():
		active_rule_policy = (rp_var as Dictionary).duplicate(true)
	else:
		active_rule_policy = SessionRulePolicy.for_free_play()
	_sync_stroke_and_miscue_runtime()

	aim_assist.set_mode_id(str(snap.get("aim_assist_mode", AimAssist.MODE_GEOMETRIC_PRO)))
	aim_assist.clear_error_comparison()

	_announced_hot_tier = int(snap.get("announced_hot_tier", 0))
	_visual_hot_tier = int(snap.get("visual_hot_tier", 0))
	if shot_callout_hud != null:
		var s_cnt := int(snap.get("streak_count", 0))
		var c_score := int(snap.get("chain_score", 0))
		shot_callout_hud._streak_count = s_cnt
		shot_callout_hud._chain_score = c_score
		shot_callout_hud._display_score = float(c_score)
		shot_callout_hud._multiplier = ShotCalloutClassifier.compute_multiplier(s_cnt) if s_cnt > 0 else 1.0
		var rp := clampf(float(s_cnt) / 6.0, 0.18, 1.0) if s_cnt > 0 else 0.0
		shot_callout_hud._ring_progress = rp
		shot_callout_hud._target_ring_progress = rp
		if shot_callout_hud._canvas != null:
			shot_callout_hud._canvas.queue_redraw()
	if ball_manager != null:
		ball_manager.set_cue_hot_level(float(_visual_hot_tier), true)
	if vfx != null:
		vfx.set_cue_hot_tier(_visual_hot_tier, _get_cue_pos())
	if music != null:
		music.set_hot_tier(_visual_hot_tier, true)

	var lsa_var: Variant = snap.get("last_shot_analysis", {})
	last_shot_analysis = (lsa_var as Dictionary).duplicate(true) if lsa_var is Dictionary else {}
	var cmr_var: Variant = snap.get("critical_miss_record", {})
	_critical_miss_record = (cmr_var as Dictionary).duplicate(true) if cmr_var is Dictionary else {}
	var fri_var: Variant = snap.get("frame_result_info", {})
	_pending_frame_result_info = (fri_var as Dictionary).duplicate(true) if fri_var is Dictionary else {}
	var mrs_var: Variant = snap.get("match_result_snapshot", {})
	_last_match_result_snapshot = (mrs_var as Dictionary).duplicate(true) if mrs_var is Dictionary else {}
	var gfri_var: Variant = snap.get("ghost_frame_result_info", {})
	_pending_ghost_frame_info = (gfri_var as Dictionary).duplicate(true) if gfri_var is Dictionary else {}
	var gsri_var: Variant = snap.get("ghost_series_result_info", {})
	_pending_ghost_series_info = (gsri_var as Dictionary).duplicate(true) if gsri_var is Dictionary else {}
	var lfgl_var: Variant = snap.get("last_failed_ghost_layout", {})
	if lfgl_var is Dictionary and not (lfgl_var as Dictionary).is_empty():
		_last_failed_ghost_layout = (lfgl_var as Dictionary).duplicate(true)
	var bss_var: Variant = snap.get("best_shot_snapshot", {})
	if bss_var is Dictionary:
		best_shot_tracker.restore_snapshot(bss_var as Dictionary)
	_last_shot_summary_text = str(snap.get("last_shot_summary_text", _last_shot_summary_text))
	var lps_var: Variant = snap.get("last_pre_shot_state", {})
	_last_pre_shot_state = (lps_var as Dictionary).duplicate(true) if lps_var is Dictionary else {}
	var lis_var: Variant = snap.get("last_intended_shot", {})
	_last_intended_shot = (lis_var as Dictionary).duplicate(true) if lis_var is Dictionary else {}
	var les_var: Variant = snap.get("last_executed_shot", {})
	_last_executed_shot = (les_var as Dictionary).duplicate(true) if les_var is Dictionary else {}
	_error_review_active = false

	if hud != null:
		hud.set_sandbox_state(false, 0, false, false)
	if mobile_ctrl != null:
		mobile_ctrl.set_sandbox_hud_state(false, 0, false, false)

	var caps := _build_effective_hud_capabilities()
	if hud != null:
		hud.apply_capabilities(caps)
	if mobile_ctrl != null:
		mobile_ctrl.apply_capabilities(caps)

	var showed_modal := false
	if app_mode == AppMode.CHALLENGE:
		hud.update_task_card(_get_challenge_task_card_info())
		_apply_guided_markers()
		if bool(snap.get("stage_result_visible", false)):
			phase = PlayPhase.RESULT
			var stage: Dictionary = _stages[_current_stage_idx]
			var eval_res: Dictionary = snap.get("stage_eval_result", challenge_mode.last_eval_result)
			menu_ctrl.show_stage_result(stage, eval_res, (_current_stage_idx + 1) < _stages.size())
			showed_modal = true
		else:
			phase = PlayPhase.AIMING
	elif app_mode == AppMode.PVE_MATCH:
		if match_mode.stage == SeriesState.MatchStage.FRAME_RESULT or bool(snap.get("frame_result_visible", false)):
			phase = PlayPhase.RESULT
			hud.set_match_hud_visible(false)
			if mobile_ctrl != null:
				mobile_ctrl.set_ai_turn_locked(false)
			menu_ctrl.show_frame_result_modal(_pending_frame_result_info)
			showed_modal = true
		elif match_mode.stage == SeriesState.MatchStage.MATCH_RESULT or bool(snap.get("match_result_visible", false)) or match_mode.match_over:
			phase = PlayPhase.RESULT
			hud.set_match_hud_visible(false)
			if mobile_ctrl != null:
				mobile_ctrl.set_ai_turn_locked(false)
			var m_snap := _last_match_result_snapshot if not _last_match_result_snapshot.is_empty() else match_mode.get_match_snapshot()
			menu_ctrl.show_match_result(m_snap, progress_store.get_pve_stats())
			showed_modal = true
		else:
			hud.set_match_hud_visible(true)
			hud.update_match_hud(match_mode.get_match_snapshot())
			if match_mode.stage == SeriesState.MatchStage.PLAYING and bool(snap.get("ai_turn_pending", false)):
				_begin_ai_turn()
			else:
				var rest_p := int(snap.get("phase", PlayPhase.AIMING))
				if rest_p == PlayPhase.BALL_IN_HAND:
					_enter_ball_in_hand(bool(snap.get("bih_mandatory", true)), false)
				else:
					phase = PlayPhase.AIMING
	elif app_mode == AppMode.GHOST_CHALLENGE:
		if ghost_mode.stage == GhostChallengeMode.GhostStage.FRAME_RESULT or bool(snap.get("ghost_frame_result_visible", false)):
			phase = PlayPhase.RESULT
			hud.set_match_hud_visible(false)
			menu_ctrl.show_ghost_frame_result(_pending_ghost_frame_info)
			showed_modal = true
		elif ghost_mode.stage == GhostChallengeMode.GhostStage.SERIES_RESULT or bool(snap.get("ghost_series_result_visible", false)):
			phase = PlayPhase.RESULT
			hud.set_match_hud_visible(false)
			if ghost_mode.sub_mode == GhostChallengeMode.GhostSubMode.PRACTICE:
				menu_ctrl.show_ghost_frame_result(_pending_ghost_frame_info)
			else:
				menu_ctrl.show_ghost_series_result(_pending_ghost_series_info)
			showed_modal = true
		else:
			hud.set_match_hud_visible(true)
			hud.update_ghost_hud(ghost_mode.get_ghost_snapshot())
			var g_rest_p := int(snap.get("phase", PlayPhase.AIMING))
			if g_rest_p == PlayPhase.BALL_IN_HAND and ghost_mode.bih_available:
				_enter_ball_in_hand(false, false)
			else:
				phase = PlayPhase.AIMING
	elif app_mode == AppMode.LAN_PVP:
		if bool(snap.get("match_result_visible", false)) or match_mode.match_over:
			phase = PlayPhase.RESULT
			hud.set_match_hud_visible(false)
			var l_ready := lan_session.local_rematch_ready if lan_session != null else false
			var p_ready := lan_session.peer_rematch_ready if lan_session != null else false
			menu_ctrl.show_pvp_match_result(match_mode.get_match_snapshot(), progress_store.get_pvp_stats(), l_ready, p_ready)
			showed_modal = true
		else:
			phase = PlayPhase.AIMING
	else:
		var fp_p := int(snap.get("phase", PlayPhase.AIMING))
		if fp_p == PlayPhase.BALL_IN_HAND:
			_enter_ball_in_hand(false, false)
		else:
			phase = PlayPhase.AIMING

	camera_rig.end_shot()
	camera_rig.set_mode(int(snap.get("camera_mode", CameraRig.Mode.AIM)))
	if not _is_top_down_allowed():
		camera_rig.enforce_no_top_down()
	camera_rig.update_camera(_get_cue_pos(), aim_yaw, 0.016, true, effective_elevation_deg)
	_preview_dirty = true
	_sync_tour_coach_and_portrait()
	_refresh_post_shot_ui_state()
	_refresh_hud()
	_sync_mobile_and_input_state()
	if not showed_modal:
		hud.show_banner("已返回原局", Color(0.45, 0.92, 0.78), 1.6)


# ---------------------------------------------------------------------------
# Forza-Style Shot Callouts & NBA-Jam "Hot Hand" Combo Fireball
# ---------------------------------------------------------------------------

func _reset_hot_hand_chain(clear_hud: bool = true) -> void:
	var prev_visual_tier := _visual_hot_tier
	_announced_hot_tier = 0
	_visual_hot_tier = 0
	if clear_hud:
		_shot_callouts.clear()
		_shot_hot_tier_upgraded = false
	if not clear_hud and prev_visual_tier >= 2 and audio != null:
		audio.play_hot_cooldown_stinger()
	if music != null:
		music.set_hot_tier(0, clear_hud)
	if shot_callout_hud != null:
		if clear_hud:
			shot_callout_hud.reset_chain()
		else:
			shot_callout_hud.break_streak_silently()
	if ball_manager != null:
		ball_manager.set_cue_hot_level(0.0, clear_hud)
	if vfx != null:
		vfx.set_cue_hot_tier(0)


func _handle_live_ball_pocketed_callout(ball_id: int, pocket_index: int, pocket_time: float) -> void:
	if shot_sandbox.active:
		return
	if shot_callout_hud == null:
		return
	if app_mode == AppMode.PVE_MATCH and (_ai_shot_in_flight or match_mode.current_turn == MatchMode.Side.AI):
		return
	if app_mode == AppMode.LAN_PVP and not _pvp_shot_by_local:
		return
	if ball_id == 0:
		_shot_scratched = true
		_shot_hot_tier_upgraded = false
		var scratch_co := ShotCalloutClassifier.classify_pocket_event(
			_pending_shot_summary, 0, pocket_index, pocket_time, _last_shot_input, false, 0
		)
		shot_callout_hud.push_callout(scratch_co)
		if _visual_hot_tier >= 2 and audio != null:
			audio.play_hot_cooldown_stinger()
		_announced_hot_tier = 0
		_visual_hot_tier = 0
		if ball_manager != null:
			ball_manager.set_cue_hot_level(0.0)
		if vfx != null:
			vfx.set_cue_hot_tier(0)
		if music != null:
			music.set_hot_tier(0, false)
		return

	if ball_id <= 0:
		return

	_shot_pots_in_stroke += 1
	_shot_had_object_pot = true

	var callout := ShotCalloutClassifier.classify_pocket_event(
		_pending_shot_summary,
		ball_id,
		pocket_index,
		pocket_time,
		_last_shot_input,
		_shot_is_opening_break,
		_shot_pots_in_stroke
	)
	_shot_callouts.append(callout)
	shot_callout_hud.push_callout(callout)

	# Enqueue announcer voice immediately in strict pot order (so announcer ALWAYS finishes
	# cleanly before the female coach reaction queued at shot completion!).
	var vid := str(callout.get("voice_id", ""))
	if not vid.is_empty():
		voice.enqueue_callout(vid)

	# Check Hot-Hand tier milestone based on projected streak (handles rapid 2-3 ball multi-pots!).
	var proj_streak := shot_callout_hud.get_projected_streak_count()
	var proj_tier := ShotCalloutHud.compute_hot_tier(proj_streak)
	if proj_tier > _announced_hot_tier:
		if proj_tier == 2:
			voice.enqueue_callout("callout_on_fire")
		elif proj_tier >= 3:
			voice.enqueue_callout("callout_unstoppable")
		if proj_tier >= 2:
			_shot_hot_tier_upgraded = true
		_announced_hot_tier = proj_tier


func _on_shot_callout_activated(callout: Dictionary, streak: int, hot_tier: int) -> void:
	if is_vr_mode and vr_world_ui != null:
		vr_world_ui.show_callout(callout, streak, hot_tier)
	if callout.is_empty():
		return
	var is_scratch := bool(callout.get("is_scratch", false))
	if is_scratch:
		if _visual_hot_tier >= 2 and audio != null:
			audio.play_hot_cooldown_stinger()
		_visual_hot_tier = 0
		if ball_manager != null:
			ball_manager.set_cue_hot_level(0.0)
		if vfx != null:
			vfx.set_cue_hot_tier(0)
		if music != null:
			music.set_hot_tier(0, false)
		return

	if audio != null:
		audio.play_callout_chime(int(callout.get("tier", 1)), streak)
		if hot_tier > _visual_hot_tier:
			audio.play_hot_ignition_stinger(hot_tier)

	var cue_pos := _get_cue_pos()
	if ball_manager != null:
		ball_manager.set_cue_hot_level(float(hot_tier))
	if vfx != null:
		vfx.set_cue_hot_tier(hot_tier, cue_pos)
		if hot_tier > _visual_hot_tier and hot_tier >= 2:
			vfx.emit_hot_impact_burst(cue_pos, hot_tier)
	if haptics != null and hot_tier > _visual_hot_tier and hot_tier >= 2:
		haptics.play_hot_ignition(hot_tier)
	if is_vr_mode and vr_session != null and hot_tier > _visual_hot_tier and hot_tier >= 2:
		vr_session.pulse_hand("both", 200.0, 0.72 if hot_tier == 2 else 0.90, 0.14)
	if music != null:
		music.set_hot_tier(hot_tier, false)
	_visual_hot_tier = hot_tier


# ---------------------------------------------------------------------------
# Voiceover & Idle Nudge Helpers
# ---------------------------------------------------------------------------

func _reset_aim_idle_timer() -> void:
	_aim_idle_timer = 0.0
	_idle_nudge_count = 0
	_idle_next_threshold = 16.0 if not _get_active_tour_opponent().is_empty() else 20.0


func _replay_current_stage_briefing() -> void:
	if _stages.is_empty() or _current_stage_idx < 0 or _current_stage_idx >= _stages.size():
		return
	var stage: Dictionary = _stages[_current_stage_idx]
	var sid := str(stage.get("id", ""))
	if not sid.is_empty():
		voice.play_stage_briefing(sid)
		if coach_avatar != null:
			coach_avatar.trigger_reaction("talk")


func _resolve_shot_callouts(summary: Dictionary) -> Array[Dictionary]:
	if not _shot_callouts.is_empty():
		return _shot_callouts
	return ShotCalloutClassifier.classify_shot_pockets(summary, _last_shot_input, _shot_is_opening_break)


func _queue_coach_pot_reaction(summary: Dictionary, force_great: bool = false) -> String:
	if _is_tour_match():
		return ""
	var callouts := _resolve_shot_callouts(summary)
	var cat := ShotCalloutClassifier.select_coach_pot_category(callouts, force_great, _shot_hot_tier_upgraded)
	if cat.is_empty():
		cat = "great" if force_great else "generic"
	voice.queue_pot_for_category(cat)
	if coach_avatar != null:
		coach_avatar.trigger_reaction("celebrate" if cat in ["great", "bank", "combo", "hot"] else "cheer")
	return cat


func _trigger_free_play_post_shot_voice(summary: Dictionary, final_state: Dictionary) -> void:
	var analysis := ShotEvaluator.analyze(summary, final_state)
	if bool(analysis.get("scratched", false)):
		voice.play_scratch()
		if coach_avatar != null:
			coach_avatar.trigger_reaction("tease")
		return

	var pocketed_ids: Array = analysis.get("pocketed_ids", [])
	var obj_pocketed: Array[int] = []
	for pid_var in pocketed_ids:
		var pid := int(pid_var)
		if pid > 0:
			obj_pocketed.append(pid)

	if not obj_pocketed.is_empty():
		_queue_coach_pot_reaction(summary, false)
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
			if coach_avatar != null:
				coach_avatar.trigger_reaction("tease")
	elif jaw_hit:
		if now_sec - _last_miss_voice_time_sec >= 7.0:
			if voice.play_miss(true, false):
				_last_miss_voice_time_sec = now_sec
				if coach_avatar != null:
					coach_avatar.trigger_reaction("tease")
	else:
		if now_sec - _last_miss_voice_time_sec >= 12.0 and randf() < 0.45:
			if voice.play_miss(false, false):
				_last_miss_voice_time_sec = now_sec
				if coach_avatar != null:
					coach_avatar.trigger_reaction("tease")


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _clamp_tip() -> void:
	var max_r := 0.94 if _effective_miscue_enabled else _get_active_tip_grip_limit()
	var v := Vector2(tip_x, tip_y)
	if v.length() > max_r:
		v = v.normalized() * max_r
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


func _compute_nearest_legal_target_yaw(side: int) -> Variant:
	if match_mode == null:
		return _compute_nearest_object_ball_yaw(current_state)
	var legal_ids := match_mode.get_remaining_balls(side)
	if legal_ids.is_empty():
		return _compute_nearest_object_ball_yaw(current_state)
	var cue_pos := Vector2.ZERO
	var found_cue := false
	for b_var in current_state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		if int(b.get("id", -1)) == 0:
			var p: Array = b.get("pos", [0.0, 0.0, 0.0])
			cue_pos = Vector2(float(p[0]), float(p[2]))
			found_cue = true
			break
	if not found_cue:
		return null
	var best_pt := Vector2.ZERO
	var best_dist_sq := INF
	for b_var in current_state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		if not legal_ids.has(bid):
			continue
		var p: Array = b.get("pos", [0.0, 0.0, 0.0])
		var pt := Vector2(float(p[0]), float(p[2]))
		var d2 := cue_pos.distance_squared_to(pt)
		if d2 > 1e-6 and d2 < best_dist_sq:
			best_dist_sq = d2
			best_pt = pt
	if best_dist_sq == INF:
		return _compute_nearest_object_ball_yaw(current_state)
	var d := best_pt - cue_pos
	return atan2(d.y, d.x)


func _refresh_hud() -> void:
	_hud_dirty = false
	var activity := ""
	if phase == PlayPhase.BALL_IN_HAND:
		activity = "状态：自由摆球中（左键放置）"
	elif phase == PlayPhase.COACH_DEMO_PREP:
		activity = "状态：教练准备示范中…"
	elif phase == PlayPhase.COACH_DEMO_WAIT:
		activity = "状态：教练示范衔接下一杆…"
	elif phase == PlayPhase.AI_THINKING:
		activity = "状态：%s思考中…" % (_get_pve_opponent_short_name() if _is_tour_match() else "陪练小妹")
	elif phase == PlayPhase.AI_AIMING:
		activity = "状态：%s瞄准中…" % _get_pve_opponent_short_name() if _is_tour_match() else "状态：陪练小妹走位瞄准中…"
	elif phase == PlayPhase.AI_STRIKING:
		activity = "状态：%s出杆中…" % (_get_pve_opponent_short_name() if _is_tour_match() else "陪练小妹")
	elif phase == PlayPhase.REMOTE_WAIT:
		activity = "状态：%s" % (_remote_hud_status if not _remote_hud_status.is_empty() else "等待对手操作…")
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
	var disp_elev := _ai_elevation_deg if _is_ai_turn_phase() else effective_elevation_deg
	hud.update_controls_state(tip_x, tip_y, disp_elev, disp_power, phase == PlayPhase.CHARGING, pwr_label, min_elevation_deg, _blocker_type, _blocker_ball_id)
	if mobile_ctrl != null:
		mobile_ctrl.update_controls_state(tip_x, tip_y, disp_elev, disp_power, phase == PlayPhase.CHARGING, min_elevation_deg, _blocker_type, _blocker_ball_id)
	_sync_mobile_and_input_state()


# ---------------------------------------------------------------------------
# Quest 2 VR OpenXR Integration & Gameplay Bridge
# ---------------------------------------------------------------------------

func _activate_vr_mode() -> void:
	is_vr_mode = true
	is_mobile_mode = false
	if camera_rig != null:
		camera_rig.current = false
	_enforce_vr_2d_hidden()

	vr_world_ui = VrWorldUi.new()
	vr_world_ui.name = "VrWorldUi"
	add_child(vr_world_ui)
	vr_world_ui.set_target_refresh_rate(vr_session.target_refresh_rate)
	vr_world_ui.menu_action_requested.connect(_on_vr_menu_action)

	vr_cue_ctrl = VrCueController.new()
	vr_cue_ctrl.name = "VrCueController"
	add_child(vr_cue_ctrl)
	vr_cue_ctrl.setup(vr_session, vr_world_ui, self)

	# Default 3D coach avatar OFF in VR low-spec mode (saves 42k skinned triangles for 90Hz).
	graphics_mgr.set_vr_coach_enabled(false)
	vr_world_ui.set_coach_avatar_enabled(false)
	graphics_mgr.apply_all(graphics_settings)
	_apply_equipment_internal(
		graphics_settings.table_model_id,
		graphics_settings.cue_model_id,
		graphics_settings.tip_model_id,
		false
	)
	enter_free_play()
	_enforce_vr_2d_hidden()


func _enforce_vr_2d_hidden() -> void:
	if not is_vr_mode:
		return
	if hud != null:
		hud.visible = false
	if mobile_ctrl != null:
		mobile_ctrl.set_active(false)
		mobile_ctrl.visible = false
	if menu_ctrl != null:
		menu_ctrl.visible = false
	if settings_menu != null:
		settings_menu.visible = false
	if equipment_modal != null:
		equipment_modal.visible = false
	if cue_rack_showroom != null:
		cue_rack_showroom.visible = false
	if tour_select_modal != null:
		tour_select_modal.visible = false
	if pre_match_modal != null:
		pre_match_modal.visible = false
	if profile_modal != null:
		profile_modal.visible = false
	if ghost_select_modal != null:
		ghost_select_modal.visible = false
	if glossary_modal != null:
		glossary_modal.visible = false
	if shot_callout_hud != null:
		shot_callout_hud.visible = false
	if neon_rush_hud != null:
		neon_rush_hud.visible = false
	if opponent_portrait != null:
		opponent_portrait.hide_portrait()
	if crash_modal != null:
		crash_modal.visible = false
	if camera_rig != null:
		camera_rig.current = false
	if vr_session != null and vr_session.xr_camera != null:
		vr_session.xr_camera.current = true


func _get_active_viewer_pos() -> Vector3:
	if is_vr_mode and vr_session != null:
		return vr_session.get_head_world_position()
	return camera_rig.global_position


func _notify_vr_banner(text: String, col: Color = Color(0.45, 0.92, 1.0), duration: float = 2.6) -> void:
	if is_vr_mode and vr_world_ui != null:
		vr_world_ui.show_banner(text, col, duration)


func _sync_vr_world_ui(delta: float) -> void:
	if vr_world_ui == null:
		return
	if vr_session != null:
		vr_world_ui.update_viewer_side(vr_session.get_head_world_position())
		vr_world_ui.set_input_mode_label(vr_session.get_input_mode_label())
		vr_world_ui.set_quick_labels(vr_get_spin_short_label(), vr_session.get_height_preset_short_label())
	var disp_power := charge_power if phase == PlayPhase.CHARGING else preset_power
	var mode_cn := "自由练球"
	var match_line := ""
	if app_mode == AppMode.PVE_MATCH and match_mode != null:
		mode_cn = "AI 实战对局"
		var snap := match_mode.get_match_snapshot()
		var opp_vr_lbl := _get_pve_opponent_short_name()
		var turn_cn := "我方回合" if int(snap.get("current_turn", 0)) == MatchMode.Side.PLAYER else ("%s回合" % opp_vr_lbl)
		var p_rem: int = (snap.get("player_remaining", []) as Array).size()
		var ai_rem: int = (snap.get("ai_remaining", []) as Array).size()
		match_line = "◆ %s  ·  我方剩 %d 球  |  %s剩 %d 球" % [turn_cn, p_rem, opp_vr_lbl, ai_rem]
	elif app_mode == AppMode.CHALLENGE:
		mode_cn = "单球学院挑战"
		if _current_stage_idx >= 0 and _current_stage_idx < _stages.size():
			var st: Dictionary = _stages[_current_stage_idx]
			match_line = "◆ %s · %s" % [str(st.get("id", "")), str(st.get("title", ""))]
	vr_world_ui.update_telemetry(
		mode_cn,
		active_mode.shot_count if active_mode != null else 0,
		disp_power,
		phase == PlayPhase.CHARGING,
		tip_x,
		tip_y,
		effective_elevation_deg,
		aim_assist.get_level_name(),
		table_builder.get_cloth_theme(),
		match_line
	)
	vr_world_ui.tick(delta)


func vr_get_spin_short_label() -> String:
	if tip_y > 0.12:
		return "高杆"
	if tip_y < -0.12:
		return "低杆"
	if tip_x < -0.12:
		return "左塞"
	if tip_x > 0.12:
		return "右塞"
	return "中杆"


func vr_cycle_spin_preset() -> String:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	_vr_spin_preset_idx = (_vr_spin_preset_idx + 1) % VR_SPIN_PRESETS.size()
	var preset: Dictionary = VR_SPIN_PRESETS[_vr_spin_preset_idx]
	tip_x = float(preset.get("tx", 0.0))
	tip_y = float(preset.get("ty", 0.0))
	_clamp_tip()
	_preview_dirty = true
	_hud_dirty = true
	var lbl := str(preset.get("label", "中杆"))
	_notify_vr_banner("击球点切换为：%s" % lbl, Color(1.0, 0.82, 0.32), 1.8)
	return lbl


func _on_vr_menu_action(action_id: String) -> void:
	if action_id == "toggle_menu":
		if vr_world_ui != null and vr_session != null:
			vr_world_ui.toggle_menu(vr_session.get_head_world_transform())
		return

	if vr_world_ui != null and vr_world_ui.is_menu_open():
		vr_world_ui.close_menu()

	match action_id:
		"quick_snap":
			if vr_session != null:
				vr_session.snap_behind_cue_ball(vr_get_cue_ball_pos(), aim_yaw)
			_notify_vr_banner("已站位到母球后方", Color(0.32, 0.94, 0.78), 1.6)
		"quick_turn_left":
			if vr_session != null:
				vr_session.orbit_around_cue_ball(vr_get_cue_ball_pos(), deg_to_rad(30.0))
			_notify_vr_banner("向左绕台 30°", Color(0.45, 0.88, 1.0), 1.4)
		"quick_turn_right":
			if vr_session != null:
				vr_session.orbit_around_cue_ball(vr_get_cue_ball_pos(), deg_to_rad(-30.0))
			_notify_vr_banner("向右绕台 30°", Color(0.45, 0.88, 1.0), 1.4)
		"quick_cycle_spin":
			vr_cycle_spin_preset()
		"quick_cycle_height":
			if vr_session != null:
				var h_lbl := vr_session.cycle_height_preset()
				_notify_vr_banner("站姿切换：%s" % h_lbl, Color(0.72, 0.86, 1.0), 1.8)
		"free_play":
			enter_free_play()
		"pve_medium":
			enter_pve_match("medium")
		"pve_hard":
			enter_pve_match("hard")
		"challenge_0":
			start_challenge_stage(0, false)
		"toggle_cloth":
			var next := toggle_cloth_theme()
			_notify_vr_banner("台呢切换为：%s" % ("星牌经典翠绿" if next == "green" else "乔氏赛场湖蓝"), Color(0.42, 0.94, 0.72), 2.2)
		"toggle_coach":
			var next_coach := not graphics_mgr.is_vr_coach_enabled()
			graphics_mgr.set_vr_coach_enabled(next_coach)
			graphics_mgr.apply_all(graphics_settings)
			if vr_world_ui != null:
				vr_world_ui.set_coach_avatar_enabled(next_coach)
			_notify_vr_banner("3D陪练已开启" if next_coach else "3D陪练已关闭（流畅90Hz）", Color(0.45, 0.92, 1.0), 2.2)
		"rerack":
			vr_quick_rerack()
		"reset_height":
			if vr_session != null:
				vr_session.reset_height_offset()
				vr_session.snap_behind_cue_ball(vr_get_cue_ball_pos(), aim_yaw)
			_notify_vr_banner("第一人称视角高度已重置 (+0.56m)", Color(0.55, 0.88, 1.0), 2.0)
		"close_menu":
			pass


func vr_can_player_aim() -> bool:
	if app_mode == AppMode.MENU:
		return false
	if _demo_active or _is_ai_turn_phase() or _pending_match_over or _pending_frame_over:
		return false
	if app_mode == AppMode.PVE_MATCH and match_mode != null and (match_mode.stage != SeriesState.MatchStage.PLAYING or match_mode.current_turn == MatchMode.Side.AI):
		return false
	return phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING or (phase == PlayPhase.SETTLING and _pending_result_eval.is_empty())


func vr_is_ball_in_hand() -> bool:
	return phase == PlayPhase.BALL_IN_HAND


func vr_get_cue_ball_pos() -> Vector3:
	return _bih_pos if phase == PlayPhase.BALL_IN_HAND else _get_cue_pos()


func vr_get_aim_yaw() -> float:
	return aim_yaw


func vr_get_ball_radius() -> float:
	return sim_bridge.get_ball_radius() if sim_bridge != null else 0.028575


func vr_set_aim(new_yaw: float, new_elev_deg: float = -1.0) -> void:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase != PlayPhase.AIMING:
		return
	aim_yaw = new_yaw
	if new_elev_deg >= 0.0:
		user_elevation_deg = clampf(new_elev_deg, 3.0, 25.0)
	_preview_dirty = true


func vr_adjust_tip(dx: float, dy: float) -> Vector2:
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase == PlayPhase.AIMING or phase == PlayPhase.CHARGING:
		tip_x += dx
		tip_y += dy
		_clamp_tip()
		_preview_dirty = true
		_hud_dirty = true
	return Vector2(tip_x, tip_y)


func vr_reset_tip() -> void:
	_reset_tip()
	_notify_vr_banner("击球点已回中", Color(0.68, 0.90, 1.0), 1.4)


func vr_begin_charge(initial_speed: float) -> bool:
	if not vr_can_player_aim():
		return false
	if phase == PlayPhase.SETTLING:
		_finish_settling()
	if phase != PlayPhase.AIMING:
		return false
	phase = PlayPhase.CHARGING
	_reset_aim_idle_timer()
	_charge_mouse_moved = true
	_charge_hold_time = 0.0
	charge_power = clampf(initial_speed, MIN_POWER, MAX_POWER)
	_preview_dirty = true
	_hud_dirty = true
	return true


func vr_update_charge(speed_mps: float) -> void:
	if phase != PlayPhase.CHARGING:
		return
	charge_power = clampf(speed_mps, MIN_POWER, MAX_POWER)
	_preview_dirty = true
	_hud_dirty = true


func vr_fire_shot(speed_mps: float) -> Dictionary:
	if phase == PlayPhase.CHARGING:
		phase = PlayPhase.AIMING
	return trigger_shot(clampf(speed_mps, MIN_POWER, MAX_POWER))


func vr_cancel_charge() -> void:
	if phase != PlayPhase.CHARGING:
		return
	phase = PlayPhase.AIMING
	_charge_mouse_moved = false
	_charge_hold_time = 0.0
	_preview_dirty = true
	_hud_dirty = true
	_notify_vr_banner("已取消出杆", Color(0.80, 0.88, 0.96), 1.2)


func vr_update_ball_in_hand_world(world_pos: Vector3) -> bool:
	if phase != PlayPhase.BALL_IN_HAND:
		return false
	var r := vr_get_ball_radius()
	var clamped_xz := _clamp_bih_xz(world_pos.x, world_pos.z, r)
	var new_pos := Vector3(clamped_xz.x, r, clamped_xz.y)
	var valid := sim_bridge.is_valid_ball_placement(current_state, 0, new_pos.x, new_pos.z)
	_apply_bih_visuals(new_pos, valid)
	return valid


func vr_confirm_ball_in_hand() -> bool:
	if phase != PlayPhase.BALL_IN_HAND:
		return false
	if _bih_valid:
		_commit_ball_in_hand(_bih_pos)
		_notify_vr_banner("自由球已摆放", Color(0.42, 0.96, 0.68), 1.6)
		return true
	_notify_vr_banner("此处不可摆球（重叠或靠近库边）", Color(1.0, 0.42, 0.36), 1.6)
	return false


func vr_cancel_ball_in_hand() -> void:
	if phase != PlayPhase.BALL_IN_HAND:
		return
	_cancel_ball_in_hand()
	if not _bih_mandatory:
		_notify_vr_banner("已退出自由摆球", Color(0.75, 0.88, 0.96), 1.4)


func vr_cycle_aim_assist() -> String:
	var nm := cycle_aim_assist()
	_notify_vr_banner("辅助线：" + nm, Color(0.55, 0.95, 0.72), 1.8)
	return nm


func vr_quick_rerack() -> void:
	if app_mode == AppMode.CHALLENGE:
		retry_challenge_stage()
		if is_vr_mode:
			_enforce_vr_2d_hidden()
			if vr_session != null:
				vr_session.snap_behind_cue_ball(_get_cue_pos(), aim_yaw)
			_notify_vr_banner("已重置当前关卡", Color(0.98, 0.86, 0.42), 1.8)
	elif app_mode == AppMode.PVE_MATCH:
		enter_pve_match(match_mode.difficulty)
	else:
		load_rack_preset(free_play_mode.active_preset)
		if is_vr_mode and vr_session != null:
			vr_session.snap_behind_cue_ball(_get_cue_pos(), aim_yaw)
		_notify_vr_banner("已重新摆球", Color(0.45, 0.94, 0.72), 1.8)
