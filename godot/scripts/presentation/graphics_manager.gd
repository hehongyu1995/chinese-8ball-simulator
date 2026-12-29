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
var _music_mgr: MusicManager = null
var _coach_avatar: CoachAvatarController = null
var _haptics_mgr: HapticsManager = null
var _vr_coach_enabled: bool = false


func set_vr_coach_enabled(enabled: bool) -> void:
	_vr_coach_enabled = enabled


func is_vr_coach_enabled() -> bool:
	return _vr_coach_enabled


func setup(
	world_env: WorldEnvironment,
	table_builder: TableBuilder,
	ball_manager: BallManager,
	vfx_manager: VfxManager,
	audio: ProceduralAudio,
	hud: HudController,
	voice_mgr: VoiceManager = null,
	music_mgr: MusicManager = null,
	coach_avatar: CoachAvatarController = null,
	haptics_mgr: HapticsManager = null
) -> void:
	_world_env = world_env
	_table_builder = table_builder
	_ball_manager = ball_manager
	_vfx_manager = vfx_manager
	_audio = audio
	_hud = hud
	_voice_mgr = voice_mgr
	_music_mgr = music_mgr
	_coach_avatar = coach_avatar
	_haptics_mgr = haptics_mgr


static func compute_effective_3d_scale(requested_scale: float, screen_size: Vector2i, is_mobile: bool) -> float:
	if not is_mobile:
		return clampf(requested_scale, 0.5, 1.0)
	var short_edge := mini(screen_size.x, screen_size.y)
	if short_edge <= 0:
		short_edge = 1080
	var dpi_cap := clampf(960.0 / float(maxi(short_edge, 720)), 0.55, 1.0)
	return clampf(requested_scale * dpi_cap, 0.45, 1.0)


func apply_all(s: GraphicsSettings, force_vr: bool = false) -> void:
	if s == null:
		return

	var is_headless := (DisplayServer.get_name() == "headless")
	var vp := get_viewport()
	var is_vr := force_vr or (vp != null and vp.use_xr) or GraphicsSettings.is_vr_platform()
	var is_mobile := (not is_vr) and GraphicsSettings.is_mobile_platform()

	# 1. Viewport anti-aliasing, scaling & debanding.
	if vp != null:
		if is_vr:
			# On-chip GMEM 4x MSAA eliminates sub-pixel binocular edge shimmering
			# in Quest 2 VR with minimal bandwidth overhead on Adreno 650.
			vp.msaa_3d = Viewport.MSAA_4X
			vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			vp.use_taa = false
			vp.scaling_3d_scale = 1.0
			vp.use_debanding = false
		else:
			vp.msaa_3d = clampi(s.msaa_3d, Viewport.MSAA_DISABLED, Viewport.MSAA_8X) as Viewport.MSAA
			match s.post_aa:
				"fxaa":
					if is_mobile and s.msaa_3d > 0:
						vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
					else:
						vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
					vp.use_taa = false
				"taa":
					vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
					vp.use_taa = true
				_:
					vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
					vp.use_taa = false
			var screen_sz := Vector2i(1920, 1080)
			if not is_headless:
				screen_sz = DisplayServer.screen_get_size()
			else:
				screen_sz = Vector2i(vp.get_visible_rect().size)
			vp.scaling_3d_scale = compute_effective_3d_scale(s.render_scale, screen_sz, is_mobile)
			if is_mobile:
				vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			vp.use_debanding = s.debanding

	# 2. DisplayServer window mode, VSync, UI scale (skip safely in headless, mobile & VR).
	if is_vr:
		if not is_headless:
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
		Engine.max_fps = 0
	else:
		if not is_headless and not is_mobile:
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
	if is_vr:
		shadow_q = RenderingServer.SHADOW_QUALITY_SOFT_LOW
	elif is_mobile:
		if s.shadow_quality >= 2:
			shadow_q = RenderingServer.SHADOW_QUALITY_SOFT_MEDIUM
		else:
			shadow_q = RenderingServer.SHADOW_QUALITY_SOFT_LOW
	else:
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
		if is_vr:
			env.background_mode = Environment.BG_COLOR
			env.background_color = Color(0.055, 0.075, 0.105)
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(0.82, 0.86, 0.92)
			env.ambient_light_energy = 0.48
			env.ssao_enabled = false
			env.ssil_enabled = false
			env.ssr_enabled = false
			env.glow_enabled = false
			env.adjustment_enabled = false
			env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			env.tonemap_exposure = 1.0
		else:
			if env.sky != null:
				env.background_mode = Environment.BG_SKY
			env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			env.ambient_light_color = Color(0.72, 0.78, 0.86)
			env.ambient_light_energy = 0.24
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

			if s.glow == "off" or (is_mobile and s.preset == "low"):
				env.glow_enabled = false
			elif s.glow == "strong":
				env.glow_enabled = true
				env.glow_normalized = true
				env.glow_intensity = 0.55
				env.glow_bloom = 0.12 if is_mobile else 0.16
				env.glow_hdr_threshold = 1.02
				env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
			else:
				env.glow_enabled = true
				env.glow_normalized = true
				env.glow_intensity = 0.28 if is_mobile else 0.32
				env.glow_bloom = 0.05 if is_mobile else 0.08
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
		if is_vr:
			_table_builder.set_vr_low_spec_lighting(true)
			_table_builder.set_cloth_theme(s.cloth_theme)
		else:
			_table_builder.set_vr_low_spec_lighting(false)
			_table_builder.set_reflection_probe_enabled(s.reflection_probe)
			_table_builder.set_shadow_quality(s.shadow_quality)
			_table_builder.set_contact_ao_enabled(s.contact_ao)
			_table_builder.set_cloth_theme(s.cloth_theme)

	if _ball_manager != null:
		_ball_manager.set_wear_strength(0.0 if is_vr else s.ball_wear)

	if _vfx_manager != null:
		_vfx_manager.set_vfx_enabled(false if is_vr else s.vfx_enabled)

	if _audio != null:
		_audio.set_volumes(s.master_volume, s.sfx_volume, s.roll_volume)

	if _voice_mgr != null:
		_voice_mgr.set_voice_settings(s.voice_enabled, s.voice_volume, s.voice_space)

	if _music_mgr != null:
		_music_mgr.set_music_settings(s.music_enabled, s.music_volume)
		_music_mgr.set_dynamic_music_enabled(s.dynamic_hot_music)
		_music_mgr.set_lobby_theme_mode(s.lobby_theme_mode)

	if _coach_avatar != null:
		if is_vr:
			_coach_avatar.set_avatar_enabled(_vr_coach_enabled)
			_coach_avatar.set_quality_profile(0, true)
		else:
			_coach_avatar.set_avatar_enabled(s.show_coach_avatar)
			_coach_avatar.set_quality_profile(s.shadow_quality, is_mobile)

	if _hud != null:
		_hud.set_fps_visible(s.show_fps)
		_hud.set_ui_scale_label(s.ui_scale)
		_hud.set_cloth_theme_label(s.cloth_theme)

	if _haptics_mgr != null:
		_haptics_mgr.set_haptics_settings(s.haptics_strength, s.haptics_roll_enabled)
