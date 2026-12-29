class_name GraphicsSettings
extends RefCounted

## Persistent JSON-backed graphics, display, material, VFX, and audio settings store.
## Defaults to "ultra" for immediate AAA showcase quality on Apple Silicon.

const DEFAULT_PATH := "user://graphics_settings.json"

const PRESET_ORDER: Array[String] = ["low", "medium", "high", "ultra"]

const PRESET_LABELS := {
	"low": "低 Low",
	"medium": "中 Medium",
	"high": "高 High",
	"ultra": "极致 Ultra",
	"custom": "自定义 Custom",
}

const GRAPHICS_KEYS: Array[String] = [
	"msaa_3d",
	"post_aa",
	"render_scale",
	"ssao",
	"ssil",
	"ssr",
	"reflection_probe",
	"shadow_quality",
	"glow",
	"tonemap",
	"debanding",
	"ball_wear",
	"contact_ao",
	"vfx_enabled",
]

const VALID_AIM_MODES: Array[String] = [
	"geometric_pro",
	"sight_line",
	"pro_none",
	"physics_lab",
]

const VALID_STROKE_MODES: Array[String] = [
	"classic",
	"realistic",
]

const VALID_DRAMATIC_CAM_MODES: Array[String] = [
	"off",
	"subtle",
	"cinematic",
]

const LOBBY_THEME_MODES: Array[String] = [
	"both",
	"jianghu",
	"memphis",
	"jazz",
]

const PRESETS := {
	"low": {
		"msaa_3d": 0,
		"post_aa": "off",
		"render_scale": 0.75,
		"ssao": "off",
		"ssil": false,
		"ssr": false,
		"reflection_probe": false,
		"shadow_quality": 0,
		"glow": "off",
		"tonemap": "filmic",
		"debanding": false,
		"ball_wear": 0.0,
		"contact_ao": false,
		"vfx_enabled": false,
	},
	"medium": {
		"msaa_3d": 1,
		"post_aa": "fxaa",
		"render_scale": 0.85,
		"ssao": "medium",
		"ssil": false,
		"ssr": false,
		"reflection_probe": true,
		"shadow_quality": 1,
		"glow": "soft",
		"tonemap": "agx",
		"debanding": true,
		"ball_wear": 0.5,
		"contact_ao": true,
		"vfx_enabled": true,
	},
	"high": {
		"msaa_3d": 2,
		"post_aa": "fxaa",
		"render_scale": 1.0,
		"ssao": "medium",
		"ssil": true,
		"ssr": false,
		"reflection_probe": true,
		"shadow_quality": 2,
		"glow": "soft",
		"tonemap": "agx",
		"debanding": true,
		"ball_wear": 1.0,
		"contact_ao": true,
		"vfx_enabled": true,
	},
	"ultra": {
		"msaa_3d": 2,
		"post_aa": "fxaa",
		"render_scale": 1.0,
		"ssao": "high",
		"ssil": true,
		"ssr": true,
		"reflection_probe": true,
		"shadow_quality": 3,
		"glow": "soft",
		"tonemap": "agx",
		"debanding": true,
		"ball_wear": 1.0,
		"contact_ao": true,
		"vfx_enabled": true,
	},
}

var _save_path: String = DEFAULT_PATH

# Preset
var preset: String = "ultra"

# Display & AA
var window_mode: String = "windowed"
var vsync: String = "enabled"
var fps_cap: int = 0
var msaa_3d: int = 2
var post_aa: String = "fxaa"
var render_scale: float = 1.0
var ui_scale: float = 1.0
var show_fps: bool = false

# Lighting & Post-FX
var ssao: String = "high"
var ssil: bool = true
var ssr: bool = true
var reflection_probe: bool = true
var shadow_quality: int = 3
var glow: String = "soft"
var tonemap: String = "agx"
var debanding: bool = true

# Materials & VFX
var ball_wear: float = 1.0
var contact_ao: bool = true
var vfx_enabled: bool = true
var cloth_theme: String = "green"
var table_model_id: String = EquipmentCatalog.DEFAULT_TABLE_ID
var cue_model_id: String = EquipmentCatalog.DEFAULT_CUE_ID
var tip_model_id: String = EquipmentCatalog.DEFAULT_TIP_ID
var show_coach_avatar: bool = true
var aim_assist_mode: String = "geometric_pro"

# Stroke & Realistic Physics Preferences (non-graphics; never mutates preset)
var stroke_mode: String = "classic"
var miscue_enabled: bool = false
var thumb_arc_left_hand: bool = false
var thumb_arc_profile: Dictionary = {}
var dramatic_cam_mode: String = "subtle"

# Audio
var master_volume: float = 1.0
var sfx_volume: float = 1.0
var roll_volume: float = 1.0
var voice_enabled: bool = true
var voice_volume: float = 1.0
var voice_space: String = "hall"
var music_enabled: bool = true
var music_volume: float = 0.45
var dynamic_hot_music: bool = true
var lobby_theme_mode: String = "both"
var haptics_strength: String = "medium"
var haptics_roll_enabled: bool = true


func _init(path: String = DEFAULT_PATH) -> void:
	_save_path = path
	reset_defaults()
	load_settings()


static func is_mobile_platform() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("android") or OS.has_feature("ios")


static func is_vr_platform() -> bool:
	if OS.has_feature("quest_vr"):
		return true
	var xr := XRServer.find_interface("OpenXR")
	if xr != null and xr.is_initialized():
		return true
	for a in OS.get_cmdline_args():
		if a == "--vr-preview":
			return true
	for a in OS.get_cmdline_user_args():
		if a == "--vr-preview":
			return true
	return false


static func migrate_aim_assist_mode(raw_val: Variant) -> String:
	if raw_val is String:
		var s := (raw_val as String).strip_edges().to_lower()
		if VALID_AIM_MODES.has(s):
			return s
		match s:
			"clean_pro", "training", "0", "1":
				return "geometric_pro"
			"basic", "2":
				return "sight_line"
			"off", "3":
				return "pro_none"
			_:
				return "geometric_pro"
	if typeof(raw_val) == TYPE_INT or typeof(raw_val) == TYPE_FLOAT:
		var f := float(raw_val)
		var iv := int(f)
		if is_equal_approx(f, float(iv)):
			match iv:
				0, 1:
					return "geometric_pro"
				2:
					return "sight_line"
				3:
					return "pro_none"
	return "geometric_pro"


static func normalize_lobby_theme_mode(raw_val: Variant) -> String:
	var s := str(raw_val).strip_edges().to_lower()
	if LOBBY_THEME_MODES.has(s):
		return s
	return "both"


func get_save_path() -> String:
	return _save_path


func reset_defaults() -> void:
	window_mode = "windowed"
	vsync = "enabled"
	ui_scale = 1.0
	show_fps = false
	cloth_theme = "green"
	table_model_id = EquipmentCatalog.DEFAULT_TABLE_ID
	cue_model_id = EquipmentCatalog.DEFAULT_CUE_ID
	tip_model_id = EquipmentCatalog.DEFAULT_TIP_ID
	show_coach_avatar = true
	aim_assist_mode = "geometric_pro"
	stroke_mode = "classic"
	miscue_enabled = false
	thumb_arc_left_hand = false
	thumb_arc_profile = {}
	dramatic_cam_mode = "subtle"
	master_volume = 1.0
	sfx_volume = 1.0
	roll_volume = 1.0
	voice_enabled = true
	voice_volume = 1.0
	voice_space = "hall"
	music_enabled = true
	music_volume = 0.45
	dynamic_hot_music = true
	lobby_theme_mode = "both"
	haptics_strength = "medium"
	haptics_roll_enabled = true
	if is_mobile_platform():
		fps_cap = 60
		apply_preset("high")
	else:
		fps_cap = 0
		apply_preset("ultra")


func apply_preset(preset_name: String) -> void:
	var key := preset_name.to_lower()
	if not PRESETS.has(key):
		return
	var p: Dictionary = PRESETS[key]
	msaa_3d = int(p["msaa_3d"])
	post_aa = str(p["post_aa"])
	render_scale = float(p["render_scale"])
	ssao = str(p["ssao"])
	ssil = bool(p["ssil"])
	ssr = bool(p["ssr"])
	reflection_probe = bool(p["reflection_probe"])
	shadow_quality = int(p["shadow_quality"])
	glow = str(p["glow"])
	tonemap = str(p["tonemap"])
	debanding = bool(p["debanding"])
	ball_wear = float(p["ball_wear"])
	contact_ao = bool(p["contact_ao"])
	vfx_enabled = bool(p["vfx_enabled"])
	preset = key


func set_value(key: String, value: Variant) -> void:
	match key:
		"preset":
			var ps := str(value).to_lower()
			if PRESETS.has(ps):
				apply_preset(ps)
		"window_mode":
			var wm := str(value).to_lower()
			if wm in ["windowed", "borderless", "fullscreen"]:
				window_mode = wm
		"vsync":
			var vs := str(value).to_lower()
			if vs in ["enabled", "disabled", "adaptive"]:
				vsync = vs
		"fps_cap":
			var fc := int(value)
			if fc in [0, 60, 120, 144]:
				fps_cap = fc
		"msaa_3d":
			msaa_3d = clampi(int(value), 0, 3)
		"post_aa":
			var paa := str(value).to_lower()
			if paa in ["off", "fxaa", "taa"]:
				post_aa = paa
		"render_scale":
			render_scale = _snap_float(float(value), [0.75, 0.85, 1.0], 1.0)
		"ui_scale":
			ui_scale = _snap_float(float(value), [0.85, 1.0, 1.15, 1.30], 1.0)
		"show_fps":
			show_fps = bool(value)
		"ssao":
			var sa := str(value).to_lower()
			if sa in ["off", "medium", "high"]:
				ssao = sa
		"ssil":
			ssil = bool(value)
		"ssr":
			ssr = bool(value)
		"reflection_probe":
			reflection_probe = bool(value)
		"shadow_quality":
			shadow_quality = clampi(int(value), 0, 3)
		"glow":
			var gl := str(value).to_lower()
			if gl in ["off", "soft", "strong"]:
				glow = gl
		"tonemap":
			var tm := str(value).to_lower()
			if tm in ["agx", "aces", "filmic"]:
				tonemap = tm
		"debanding":
			debanding = bool(value)
		"ball_wear":
			ball_wear = _snap_float(float(value), [0.0, 0.5, 1.0, 1.4], 1.0)
		"contact_ao":
			contact_ao = bool(value)
		"vfx_enabled":
			vfx_enabled = bool(value)
		"cloth_theme":
			var ct := str(value).to_lower()
			if ct in ["green", "blue"]:
				cloth_theme = ct
		"table_model_id":
			var tmid := str(value).strip_edges().to_lower()
			table_model_id = tmid if EquipmentCatalog.is_valid_table_id(tmid) else EquipmentCatalog.DEFAULT_TABLE_ID
		"cue_model_id":
			var cmid := str(value).strip_edges().to_lower()
			cue_model_id = cmid if EquipmentCatalog.is_valid_cue_id(cmid) else EquipmentCatalog.DEFAULT_CUE_ID
		"tip_model_id":
			var tipid := str(value).strip_edges().to_lower()
			tip_model_id = tipid if EquipmentCatalog.is_valid_tip_id(tipid) else EquipmentCatalog.DEFAULT_TIP_ID
		"show_coach_avatar":
			show_coach_avatar = bool(value)
		"aim_assist_mode", "aim_assist_level":
			aim_assist_mode = migrate_aim_assist_mode(value)
		"stroke_mode":
			var sm := str(value).strip_edges().to_lower()
			if VALID_STROKE_MODES.has(sm):
				stroke_mode = sm
		"miscue_enabled":
			miscue_enabled = bool(value)
		"thumb_arc_left_hand":
			thumb_arc_left_hand = bool(value)
			if not thumb_arc_profile.is_empty():
				thumb_arc_profile["left_hand_mirror"] = thumb_arc_left_hand
		"thumb_arc_profile":
			thumb_arc_profile = _sanitize_thumb_arc_profile(value)
		"dramatic_cam_mode":
			var dm := str(value).strip_edges().to_lower()
			if VALID_DRAMATIC_CAM_MODES.has(dm):
				dramatic_cam_mode = dm
		"master_volume":
			master_volume = clampf(float(value), 0.0, 1.0)
		"sfx_volume":
			sfx_volume = clampf(float(value), 0.0, 1.0)
		"roll_volume":
			roll_volume = clampf(float(value), 0.0, 1.0)
		"voice_enabled":
			voice_enabled = bool(value)
		"voice_volume":
			voice_volume = clampf(float(value), 0.0, 1.0)
		"voice_space":
			var sp := str(value).to_lower()
			if sp in ["hall", "dry"]:
				voice_space = sp
		"music_enabled":
			music_enabled = bool(value)
		"music_volume":
			music_volume = clampf(float(value), 0.0, 1.0)
		"dynamic_hot_music":
			dynamic_hot_music = bool(value)
		"lobby_theme_mode":
			lobby_theme_mode = normalize_lobby_theme_mode(value)
		"haptics_strength":
			var hs := str(value).to_lower()
			if hs in ["off", "light", "medium", "strong"]:
				haptics_strength = hs
		"haptics_roll_enabled":
			haptics_roll_enabled = bool(value)

	if key in GRAPHICS_KEYS:
		preset = detect_preset()


func get_value(key: String) -> Variant:
	return get(key)


func set_stroke_mode(mode: String, auto_save: bool = true) -> void:
	set_value("stroke_mode", mode)
	if auto_save:
		save_settings()


func set_miscue_enabled(enabled: bool, auto_save: bool = true) -> void:
	set_value("miscue_enabled", enabled)
	if auto_save:
		save_settings()


func set_thumb_arc_profile(profile: Dictionary, auto_save: bool = true) -> void:
	set_value("thumb_arc_profile", profile)
	if auto_save:
		save_settings()


func set_thumb_arc_left_hand(left_hand: bool, auto_save: bool = true) -> void:
	set_value("thumb_arc_left_hand", left_hand)
	if auto_save:
		save_settings()


func reset_thumb_arc_profile(auto_save: bool = true) -> void:
	thumb_arc_profile = {}
	if auto_save:
		save_settings()


func set_dramatic_cam_mode(mode: String, auto_save: bool = true) -> void:
	set_value("dramatic_cam_mode", mode)
	if auto_save:
		save_settings()


func detect_preset() -> String:
	for pname in PRESET_ORDER:
		var p: Dictionary = PRESETS[pname]
		if (
			msaa_3d == int(p["msaa_3d"])
			and post_aa == str(p["post_aa"])
			and is_equal_approx(render_scale, float(p["render_scale"]))
			and ssao == str(p["ssao"])
			and ssil == bool(p["ssil"])
			and ssr == bool(p["ssr"])
			and reflection_probe == bool(p["reflection_probe"])
			and shadow_quality == int(p["shadow_quality"])
			and glow == str(p["glow"])
			and tonemap == str(p["tonemap"])
			and debanding == bool(p["debanding"])
			and is_equal_approx(ball_wear, float(p["ball_wear"]))
			and contact_ao == bool(p["contact_ao"])
			and vfx_enabled == bool(p["vfx_enabled"])
		):
			return pname
	return "custom"


func get_preset_label() -> String:
	return str(PRESET_LABELS.get(preset, "自定义 Custom"))


func to_dict() -> Dictionary:
	return {
		"version": 1,
		"preset": preset,
		"window_mode": window_mode,
		"vsync": vsync,
		"fps_cap": fps_cap,
		"msaa_3d": msaa_3d,
		"post_aa": post_aa,
		"render_scale": render_scale,
		"ui_scale": ui_scale,
		"show_fps": show_fps,
		"ssao": ssao,
		"ssil": ssil,
		"ssr": ssr,
		"reflection_probe": reflection_probe,
		"shadow_quality": shadow_quality,
		"glow": glow,
		"tonemap": tonemap,
		"debanding": debanding,
		"ball_wear": ball_wear,
		"contact_ao": contact_ao,
		"vfx_enabled": vfx_enabled,
		"cloth_theme": cloth_theme,
		"table_model_id": table_model_id,
		"cue_model_id": cue_model_id,
		"tip_model_id": tip_model_id,
		"show_coach_avatar": show_coach_avatar,
		"aim_assist_mode": aim_assist_mode,
		"stroke_mode": stroke_mode,
		"miscue_enabled": miscue_enabled,
		"thumb_arc_left_hand": thumb_arc_left_hand,
		"thumb_arc_profile": thumb_arc_profile.duplicate(true),
		"dramatic_cam_mode": dramatic_cam_mode,
		"master_volume": master_volume,
		"sfx_volume": sfx_volume,
		"roll_volume": roll_volume,
		"voice_enabled": voice_enabled,
		"voice_volume": voice_volume,
		"voice_space": voice_space,
		"music_enabled": music_enabled,
		"music_volume": music_volume,
		"dynamic_hot_music": dynamic_hot_music,
		"lobby_theme_mode": lobby_theme_mode,
		"haptics_strength": haptics_strength,
		"haptics_roll_enabled": haptics_roll_enabled,
	}


func from_dict(d: Dictionary) -> void:
	if d.has("preset"):
		var ps := str(d["preset"]).to_lower()
		if PRESETS.has(ps):
			apply_preset(ps)
	for k in [
		"window_mode", "vsync", "fps_cap", "msaa_3d", "post_aa",
		"render_scale", "ui_scale", "show_fps",
		"ssao", "ssil", "ssr", "reflection_probe", "shadow_quality",
		"glow", "tonemap", "debanding",
		"ball_wear", "contact_ao", "vfx_enabled", "cloth_theme",
		"table_model_id", "cue_model_id", "tip_model_id",
		"show_coach_avatar",
		"stroke_mode", "miscue_enabled", "thumb_arc_profile", "thumb_arc_left_hand", "dramatic_cam_mode",
		"master_volume", "sfx_volume", "roll_volume",
		"voice_enabled", "voice_volume", "voice_space",
		"music_enabled", "music_volume", "dynamic_hot_music", "lobby_theme_mode",
		"haptics_strength", "haptics_roll_enabled",
	]:
		if d.has(k):
			set_value(k, d[k])
	if d.has("aim_assist_mode"):
		aim_assist_mode = migrate_aim_assist_mode(d["aim_assist_mode"])
	elif d.has("aim_assist_level"):
		aim_assist_mode = migrate_aim_assist_mode(d["aim_assist_level"])
	preset = detect_preset()


func load_settings() -> bool:
	if not FileAccess.file_exists(_save_path):
		return false
	var f := FileAccess.open(_save_path, FileAccess.READ)
	if f == null:
		return false
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		from_dict(parsed as Dictionary)
		return true
	return false


func save_settings() -> bool:
	var f := FileAccess.open(_save_path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(JSON.stringify(to_dict(), "\t"))
	f.close()
	return true


func delete_file() -> void:
	if FileAccess.file_exists(_save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(_save_path))


func _snap_float(v: float, allowed: Array, fallback: float) -> float:
	var best := fallback
	var best_diff := INF
	for a_var in allowed:
		var a := float(a_var)
		var diff := absf(v - a)
		if diff < best_diff:
			best_diff = diff
			best = a
	return best


func _sanitize_thumb_arc_profile(raw: Variant) -> Dictionary:
	if not (raw is Dictionary):
		return {}
	var d := raw as Dictionary
	if d.is_empty():
		return {}
	return StrokeCalibrator.sanitize_profile_dict(d)
