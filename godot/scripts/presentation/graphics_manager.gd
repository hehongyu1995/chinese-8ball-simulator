class_name GraphicsManager
extends Node

## Applies GraphicsSettings live to Godot 4.7 Forward+ Viewport, DisplayServer,
## RenderingServer, WorldEnvironment, TableBuilder, BallManager, VfxManager,
## ProceduralAudio, and HudController (100% headless-safe).

var _world_env: WorldEnvironment = null
var _table_builder: TableBuilder = null
var _ball_manager: BallManager = null
var _vfx_manager: VfxManager = null
var _audio: ProceduralAudio = null
var _hud: HudController = null
var _voice_mgr: VoiceManager = null


func setup(
	world_env: WorldEnvironment,
	table_builder: TableBuilder,
	ball_manager: BallManager,
	vfx_manager: VfxManager,
	audio: ProceduralAudio,
	hud: HudController,
	voice_mgr: VoiceManager = null
) -> void:
	_world_env = world_env
	_table_builder = table_builder
	_ball_manager = ball_manager
	_vfx_manager = vfx_manager
	_audio = audio
	_hud = hud
	_voice_mgr = voice_mgr


func apply_all(s: GraphicsSettings) -> void:
	if s == null:
		return

	var is_headless := (DisplayServer.get_name() == "headless")

	# 1. Viewport anti-aliasing, scaling & debanding.
	var vp := get_viewport()
	if vp != null:
		vp.msaa_3d = clampi(s.msaa_3d, Viewport.MSAA_DISABLED, Viewport.MSAA_8X) as Viewport.MSAA
		match s.post_aa:
			"fxaa":
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
				vp.use_taa = false
			"taa":
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
				vp.use_taa = true
			_:
				vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
				vp.use_taa = false
		vp.scaling_3d_scale = clampf(s.render_scale, 0.5, 1.0)
		vp.use_debanding = s.debanding

	# 2. DisplayServer window mode, VSync, UI scale (skip safely in headless).
	if not is_headless:
		match s.window_mode:
			"borderless":
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
			"fullscreen":
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
			_:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

		match s.vsync:
			"disabled":
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			"adaptive":
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ADAPTIVE)
			_:
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)

		var win := get_window()
		if win != null:
			win.content_scale_factor = clampf(s.ui_scale, 0.75, 1.50)

	Engine.max_fps = maxi(0, s.fps_cap)

	# 3. RenderingServer soft shadow filter quality.
	var shadow_q: RenderingServer.ShadowQuality = RenderingServer.SHADOW_QUALITY_SOFT_ULTRA
	match s.shadow_quality:
		0:
			shadow_q = RenderingServer.SHADOW_QUALITY_SOFT_LOW
		1:
			shadow_q = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
		2:
			shadow_q = RenderingServer.SHADOW_QUALITY_SOFT_HIGH
		_:
			shadow_q = RenderingServer.SHADOW_QUALITY_SOFT_ULTRA
	RenderingServer.positional_soft_shadow_filter_set_quality(shadow_q)
	RenderingServer.directional_soft_shadow_filter_set_quality(shadow_q)

	# 4. WorldEnvironment post-processing & tonemapping.
	if _world_env != null and _world_env.environment != null:
		var env := _world_env.environment
		match s.ssao:
			"off":
				env.ssao_enabled = false
			"medium":
				env.ssao_enabled = true
				env.ssao_radius = 0.20
				env.ssao_intensity = 1.05
				env.ssao_power = 1.5
				env.ssao_detail = 0.45
			_:
				env.ssao_enabled = true
				env.ssao_radius = 0.22
				env.ssao_intensity = 1.35
				env.ssao_power = 1.6
				env.ssao_detail = 0.65

		env.ssil_enabled = s.ssil
		env.ssil_radius = 0.70
		env.ssil_intensity = 0.55
		env.ssil_normal_rejection = 1.0

		env.ssr_enabled = s.ssr
		env.ssr_max_steps = 48
		env.ssr_fade_in = 0.15
		env.ssr_fade_out = 1.8
		env.ssr_depth_tolerance = 0.08

		match s.glow:
			"off":
				env.glow_enabled = false
			"strong":
				env.glow_enabled = true
				env.glow_normalized = true
				env.glow_intensity = 0.55
				env.glow_bloom = 0.16
				env.glow_hdr_threshold = 1.02
				env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
			_:
				env.glow_enabled = true
				env.glow_normalized = true
				env.glow_intensity = 0.32
				env.glow_bloom = 0.08
				env.glow_hdr_threshold = 1.15
				env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN

		match s.tonemap:
			"aces":
				env.tonemap_mode = Environment.TONE_MAPPER_ACES
				env.tonemap_exposure = 1.00
			"filmic":
				env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
				env.tonemap_exposure = 1.06
			_:
				env.tonemap_mode = Environment.TONE_MAPPER_AGX
				env.tonemap_exposure = 1.04

		env.adjustment_enabled = true
		env.adjustment_contrast = 1.05
		env.adjustment_saturation = 1.04

	# 5. Scene subsystems: Table, Balls, VFX, Audio, HUD.
	if _table_builder != null:
		_table_builder.set_reflection_probe_enabled(s.reflection_probe)
		_table_builder.set_shadow_quality(s.shadow_quality)
		_table_builder.set_contact_ao_enabled(s.contact_ao)
		_table_builder.set_cloth_theme(s.cloth_theme)

	if _ball_manager != null:
		_ball_manager.set_wear_strength(s.ball_wear)

	if _vfx_manager != null:
		_vfx_manager.set_vfx_enabled(s.vfx_enabled)

	if _audio != null:
		_audio.set_volumes(s.master_volume, s.sfx_volume, s.roll_volume)

	if _voice_mgr != null:
		_voice_mgr.set_voice_settings(s.voice_enabled, s.voice_volume, s.voice_space)

	if _hud != null:
		_hud.set_fps_visible(s.show_fps)
		_hud.set_ui_scale_label(s.ui_scale)
		_hud.set_cloth_theme_label(s.cloth_theme)
