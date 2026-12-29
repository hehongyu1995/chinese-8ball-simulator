class_name OpponentPortraitWidget
extends CanvasLayer

## Japanese-arcade-inspired 2.5D Pseudo-3D Live-Portrait & Speech Bubble HUD Widget.
## Features:
##   - 2.5D depth-parallax fragment shader with radial expression morphing, breathing,
##     blinking, talking micro-deform, victory sheen, and mood grading (<0.1ms Vulkan Mobile)
##   - Distinct spring-physics choreography & pure-vector comic FX per expression
##   - Frosted dark-glass comic speech bubble with directional pointer & typewriter reveal
##   - Live 5-bar voice equalizer pill, AI turn glow border, safe-area mobile/desktop layout
##   - 100% mouse/touch pass-through (MOUSE_FILTER_IGNORE), Zero-Emoji UiFont, headless-safe

const SHADER_PATH := "res://shaders/live_portrait_25d.gdshader"
const VALID_EXPRESSIONS: Array[String] = ["idle", "taunt", "smug", "focus", "tilted", "rage"]
const TYPEWRITER_CPS := 28.0
const SPEECH_POST_VOICE_SEC := 1.2

# Cached resources across matches on this widget instance (freed cleanly on exit).
var _tex_cache: Dictionary = {}
var _fallback_portrait_tex: Texture2D = null
var _fallback_depth_tex: Texture2D = null

var _ui_font: Font = null
var _shader_res: Shader = null
var _shader_mat: ShaderMaterial = null

# Scene graph nodes (all MOUSE_FILTER_IGNORE).
var _root: Control = null
var _anchor: Control = null
var _card_pivot: Control = null
var _frame_bg: _FrameBackdropControl = null
var _portrait_rect: TextureRect = null
var _comic_fx: _ComicFxCanvas = null
var _nameplate: _NameplateControl = null
var _speech_wrap: Control = null
var _speech_bubble: _SpeechBubbleControl = null

# Opponent identity & loaded texture set.
var _active_opponent_id: String = ""
var _display_name: String = ""
var _title: String = ""
var _accent_color: Color = Color(1.0, 0.78, 0.22)
var _eye_center_uv: Vector2 = Vector2(0.55, 0.385)
var _expr_textures: Dictionary = {} # expr -> Texture2D
var _depth_texture: Texture2D = null
var _loaded_texture_count: int = 0
var _has_real_portrait_tex: bool = false

# Visibility & layout state.
var _logical_visible: bool = false
var _suppressed: bool = false
var _mobile_compact: bool = false
var _ai_turn_active: bool = false
var _overall_alpha: float = 0.0
var _portrait_size: float = 144.0
var _nameplate_h: float = 24.0
var _bubble_max_w: float = 300.0

# Expression & shader state.
var _current_expr: String = "idle"
var _prev_expr: String = "idle"
var _expr_blend: float = 1.0
var _expr_trans_elapsed: float = 0.0
var _expr_trans_dur: float = 0.24
var _hold_timer: float = 0.0
var _fx_age: float = 0.0

# Spring & motion state (second-order damped springs).
var _scale_x: float = 1.0
var _scale_y: float = 1.0
var _scale_vx: float = 0.0
var _scale_vy: float = 0.0
var _offset_x: float = 0.0
var _offset_y: float = 0.0
var _offset_vx: float = 0.0
var _offset_vy: float = 0.0
var _rot_deg: float = 0.0
var _rot_vel: float = 0.0

# Shake & sheen state.
var _shake_amp: float = 0.0
var _shake_timer: float = 0.0
var _shake_dur: float = 0.45
var _sheen_pos: float = -0.6
var _sheen_active: bool = false

# Continuous animation clocks.
var _time: float = 0.0
var _breath_phase: float = 0.0
var _blink_cooldown: float = 3.8
var _blink_phase: float = -1.0
var _blink_amount: float = 0.0
var _look_hint: Vector2 = Vector2.ZERO
var _tilt_xy: Vector2 = Vector2.ZERO

# Mood shader smoothed parameters.
var _rim_color_cur: Color = Color(1.0, 0.78, 0.22, 0.55)
var _rim_strength_cur: float = 0.45
var _mood_sat_cur: float = 1.0
var _mood_tint_cur: Vector3 = Vector3.ONE

# Voice reactivity state.
var _speaking: bool = false
var _voice_peak_target: float = 0.0
var _talk_amp: float = 0.0
var _eq_bars: PackedFloat32Array = PackedFloat32Array([0.15, 0.2, 0.15, 0.2, 0.15])

# Speech bubble state.
var _speech_visible: bool = false
var _speech_alpha: float = 0.0
var _speech_scale: float = 0.92
var _speech_scale_vel: float = 0.0
var _speech_full_text: String = ""
var _speech_reveal_chars: float = 0.0
var _speech_timer: float = 0.0
var _speech_accent_color: Color = Color(1.0, 0.78, 0.22)

# Reusable StyleBoxFlat instances (zero per-frame allocation in _draw()).
var _sb_rounded: StyleBoxFlat = null
var _sb_nameplate: StyleBoxFlat = null


# ---------------------------------------------------------------------------
# Inner Control A: Framed Dark-Glass Backdrop, Shadow & Active-Turn Rim
# ---------------------------------------------------------------------------
class _FrameBackdropControl extends Control:
	var owner_widget: OpponentPortraitWidget = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		focus_mode = Control.FOCUS_NONE

	func _draw() -> void:
		if owner_widget != null:
			owner_widget._draw_frame_backdrop(self)


# ---------------------------------------------------------------------------
# Inner Control B: Emotion-Specific Vector Comic FX Overlay
# ---------------------------------------------------------------------------
class _ComicFxCanvas extends Control:
	var owner_widget: OpponentPortraitWidget = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		focus_mode = Control.FOCUS_NONE

	func _draw() -> void:
		if owner_widget != null:
			owner_widget._draw_comic_fx(self)


# ---------------------------------------------------------------------------
# Inner Control C: Sleek Bottom Nameplate + Live 5-Bar Voice Equalizer
# ---------------------------------------------------------------------------
class _NameplateControl extends Control:
	var owner_widget: OpponentPortraitWidget = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		focus_mode = Control.FOCUS_NONE

	func _draw() -> void:
		if owner_widget != null:
			owner_widget._draw_nameplate(self)


# ---------------------------------------------------------------------------
# Inner Control D: Frosted Dark-Glass Comic Speech Bubble with Pointer Tail
# ---------------------------------------------------------------------------
class _SpeechBubbleControl extends Control:
	var owner_widget: OpponentPortraitWidget = null
	var body_label: Label = null

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		focus_mode = Control.FOCUS_NONE

	func _draw() -> void:
		if owner_widget != null:
			owner_widget._draw_speech_bubble(self)


func _init() -> void:
	layer = 7


func _ready() -> void:
	_ui_font = UiFont.get_font()
	_ensure_fallback_textures()
	_load_shader_resource()
	_build_ui()
	_apply_layout()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	_root.visible = false


func _on_viewport_size_changed() -> void:
	_apply_layout()


# ---------------------------------------------------------------------------
# Public API Contract
# ---------------------------------------------------------------------------

func show_opponent(opponent_profile: Dictionary) -> void:
	if _root == null:
		_ui_font = UiFont.get_font()
		_ensure_fallback_textures()
		_load_shader_resource()
		_build_ui()

	_active_opponent_id = str(opponent_profile.get("id", "unknown_opponent"))
	_display_name = str(opponent_profile.get("display_name", opponent_profile.get("short_name", "对手")))
	_title = str(opponent_profile.get("title", ""))

	var raw_accent: Variant = opponent_profile.get("accent_color", Color(1.0, 0.78, 0.22))
	if raw_accent is Color:
		_accent_color = raw_accent as Color
	elif raw_accent is String:
		_accent_color = Color.from_string(str(raw_accent), Color(1.0, 0.78, 0.22))
	else:
		_accent_color = Color(1.0, 0.78, 0.22)

	var raw_eye: Variant = opponent_profile.get("eye_center_uv", Vector2(0.55, 0.385))
	if raw_eye is Vector2:
		_eye_center_uv = raw_eye as Vector2
	else:
		_eye_center_uv = Vector2(0.55, 0.385)

	_load_opponent_textures(opponent_profile)

	_logical_visible = true
	_ai_turn_active = false
	_current_expr = "idle"
	_prev_expr = "idle"
	_expr_blend = 1.0
	_expr_trans_elapsed = _expr_trans_dur
	_hold_timer = 0.0
	_fx_age = 0.0
	_speaking = false
	_voice_peak_target = 0.0
	_talk_amp = 0.0
	_sheen_active = false
	_sheen_pos = -0.6
	_shake_timer = 0.0
	_shake_amp = 0.0
	_blink_phase = -1.0
	_blink_amount = 0.0
	_blink_cooldown = randf_range(2.8, 4.6)

	clear_speech()
	_speech_alpha = 0.0

	# Energetic Japanese-arcade spring pop-in!
	_scale_x = 0.74
	_scale_y = 0.74
	_scale_vx = 2.6
	_scale_vy = 2.6
	_offset_x = -14.0
	_offset_y = 6.0
	_offset_vx = 70.0
	_offset_vy = -24.0
	_rot_deg = -4.0
	_rot_vel = 18.0

	var idle_cfg := _get_emotion_config("idle")
	_rim_color_cur = _get_emotion_rim_color("idle")
	_rim_strength_cur = float(idle_cfg["rim_strength"])
	_mood_sat_cur = float(idle_cfg["sat"])
	_mood_tint_cur = idle_cfg["tint"] as Vector3

	_bind_shader_textures("idle", "idle")
	_push_shader_uniforms(0.0)
	_apply_layout()
	if not _suppressed:
		_root.visible = true
		_overall_alpha = maxf(_overall_alpha, 0.05)
		_root.modulate.a = _overall_alpha
	_queue_all_redraws()


func hide_portrait() -> void:
	_logical_visible = false
	_hold_timer = 0.0
	_speaking = false
	_voice_peak_target = 0.0
	_talk_amp = 0.0
	_ai_turn_active = false
	clear_speech()


func is_portrait_visible() -> bool:
	return _logical_visible and not _suppressed


func get_active_opponent_id() -> String:
	return _active_opponent_id


func get_current_expression() -> String:
	return _current_expr


func set_expression(expr: String, hold_sec: float = 0.0, force_impulse: bool = true) -> void:
	var target := _normalize_expression(expr)
	var changed := target != _current_expr

	if changed:
		_prev_expr = _current_expr
		_current_expr = target
		_expr_blend = 0.0
		_expr_trans_elapsed = 0.0
		_expr_trans_dur = _get_transition_duration(target)
		_fx_age = 0.0
		_bind_shader_textures(_prev_expr, _current_expr)
	elif force_impulse:
		_fx_age = 0.0

	if hold_sec > 0.0:
		_hold_timer = hold_sec
	else:
		_hold_timer = 0.0

	if changed or force_impulse:
		_trigger_emotion_impulse(target)

	_speech_accent_color = _get_emotion_rim_color(_current_expr)
	_push_shader_uniforms(_compute_trans_pulse())
	_queue_all_redraws()


func show_speech(subtitle: String, expr: String = "", duration_sec: float = 3.8) -> void:
	var clean_text := subtitle.strip_edges()
	if clean_text.is_empty():
		clear_speech()
		return

	var eff_dur := maxf(duration_sec, 1.5)
	if not expr.is_empty():
		set_expression(expr, maxf(eff_dur, 2.2), true)

	_speech_full_text = clean_text
	_speech_reveal_chars = 0.0
	_speech_visible = true
	_speech_timer = eff_dur
	_speech_accent_color = _get_emotion_rim_color(_current_expr)

	# Crisp spring pop-in on the comic bubble.
	_speech_scale = 0.86
	_speech_scale_vel = 2.4

	_update_speech_bubble_layout()
	if _speech_bubble != null and _speech_bubble.body_label != null:
		_speech_bubble.body_label.text = _speech_full_text
		_speech_bubble.body_label.visible_characters = 0
	if _speech_wrap != null:
		_speech_wrap.visible = true
		_speech_wrap.modulate.a = maxf(_speech_alpha, 0.08)
	_queue_all_redraws()


func clear_speech() -> void:
	_speech_visible = false
	_speech_full_text = ""
	_speech_reveal_chars = 0.0
	_speech_timer = 0.0
	if _speech_bubble != null and _speech_bubble.body_label != null:
		_speech_bubble.body_label.text = ""
		_speech_bubble.body_label.visible_characters = -1
	_queue_all_redraws()


func set_ai_turn_active(active: bool) -> void:
	if _ai_turn_active == active:
		return
	_ai_turn_active = active
	if _logical_visible and _hold_timer <= 0.0 and (_current_expr == "idle" or _current_expr == "focus"):
		set_expression("focus" if active else "idle", 0.0, true)
	_queue_all_redraws()


func set_voice_state(speaking: bool, peak_level: float) -> void:
	var was_speaking := _speaking
	_speaking = speaking
	_voice_peak_target = clampf(peak_level, 0.0, 1.0)
	if was_speaking and not speaking and _speech_visible:
		# Reveal full text and hold cleanly for 1.2s after voice finishes.
		_speech_reveal_chars = float(_speech_full_text.length())
		if _speech_bubble != null and _speech_bubble.body_label != null:
			_speech_bubble.body_label.visible_characters = -1
		_speech_timer = SPEECH_POST_VOICE_SEC


func set_look_hint(norm_x: float, norm_y: float) -> void:
	_look_hint = Vector2(clampf(norm_x, -1.0, 1.0), clampf(norm_y, -1.0, 1.0))


func set_mobile_compact(enabled: bool) -> void:
	if _mobile_compact == enabled:
		return
	_mobile_compact = enabled
	_apply_layout()
	_queue_all_redraws()


func set_suppressed_for_overlay(suppressed: bool) -> void:
	if _suppressed == suppressed:
		return
	_suppressed = suppressed
	if not _suppressed and _logical_visible and _root != null:
		_root.visible = true
	_queue_all_redraws()


func get_debug_state() -> Dictionary:
	return {
		"visible": is_portrait_visible(),
		"logical_visible": _logical_visible,
		"suppressed": _suppressed,
		"opponent_id": _active_opponent_id,
		"expression": _current_expr,
		"prev_expression": _prev_expr,
		"expr_blend": _expr_blend,
		"speech_visible": _speech_visible,
		"speech_text": _speech_full_text,
		"talk_amp": _talk_amp,
		"tilt_xy": _tilt_xy,
		"has_shader": _shader_mat != null and _shader_mat.shader != null,
		"loaded_textures": _loaded_texture_count,
		"ai_turn_active": _ai_turn_active,
		"mobile_compact": _mobile_compact,
	}


# ---------------------------------------------------------------------------
# UI Construction & Responsive Layout
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	_sb_rounded = StyleBoxFlat.new()
	_sb_nameplate = StyleBoxFlat.new()

	_root = Control.new()
	_root.name = "OpponentPortraitRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.focus_mode = Control.FOCUS_NONE
	add_child(_root)

	_anchor = Control.new()
	_anchor.name = "PortraitAnchor"
	_anchor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_anchor.focus_mode = Control.FOCUS_NONE
	_root.add_child(_anchor)

	_card_pivot = Control.new()
	_card_pivot.name = "CardPivot"
	_card_pivot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_pivot.focus_mode = Control.FOCUS_NONE
	_anchor.add_child(_card_pivot)

	_frame_bg = _FrameBackdropControl.new()
	_frame_bg.name = "FrameBackdrop"
	_frame_bg.owner_widget = self
	_card_pivot.add_child(_frame_bg)

	_portrait_rect = TextureRect.new()
	_portrait_rect.name = "PortraitSurface"
	_portrait_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_rect.focus_mode = Control.FOCUS_NONE
	_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_rect.stretch_mode = TextureRect.STRETCH_SCALE
	_portrait_rect.texture = _fallback_portrait_tex
	if _shader_res != null:
		_shader_mat = ShaderMaterial.new()
		_shader_mat.shader = _shader_res
		_portrait_rect.material = _shader_mat
	_card_pivot.add_child(_portrait_rect)

	_comic_fx = _ComicFxCanvas.new()
	_comic_fx.name = "ComicFxOverlay"
	_comic_fx.owner_widget = self
	_card_pivot.add_child(_comic_fx)

	_nameplate = _NameplateControl.new()
	_nameplate.name = "Nameplate"
	_nameplate.owner_widget = self
	_card_pivot.add_child(_nameplate)

	_speech_wrap = Control.new()
	_speech_wrap.name = "SpeechBubbleWrap"
	_speech_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_speech_wrap.focus_mode = Control.FOCUS_NONE
	_speech_wrap.visible = false
	_anchor.add_child(_speech_wrap)

	_speech_bubble = _SpeechBubbleControl.new()
	_speech_bubble.name = "SpeechBubble"
	_speech_bubble.owner_widget = self
	_speech_wrap.add_child(_speech_bubble)

	var lbl := Label.new()
	lbl.name = "SpeechBodyLabel"
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.focus_mode = Control.FOCUS_NONE
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font() if _is_scheme_b() else _ui_font)
	lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY if _is_scheme_b() else Color(0.95, 0.97, 1.0, 0.98))
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.65))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	lbl.add_theme_constant_override("line_spacing", 2)
	_speech_bubble.add_child(lbl)
	_speech_bubble.body_label = lbl


func _compute_mobile_safe_left() -> float:
	var vp := get_viewport()
	if vp == null:
		return 36.0
	var vp_size := vp.get_visible_rect().size
	if vp_size.x <= 1.0 or vp_size.y <= 1.0:
		return 36.0

	var aspect := vp_size.x / vp_size.y
	var margin_l := 16.0
	if aspect >= 1.95:
		margin_l = 36.0
	elif aspect >= 1.75:
		margin_l = 22.0

	if DisplayServer.get_name() != "headless":
		var screen_sz := Vector2(DisplayServer.screen_get_size())
		var safe := DisplayServer.get_display_safe_area()
		if screen_sz.x > 1.0 and screen_sz.y > 1.0 and safe.size.x > 0 and safe.size.y > 0:
			var sx := vp_size.x / screen_sz.x
			var inset_l := maxf(0.0, float(safe.position.x) * sx)
			var inset_r := maxf(0.0, (screen_sz.x - float(safe.position.x + safe.size.x)) * sx)
			var sym_h := minf(maxf(inset_l, inset_r) + 8.0, 96.0)
			margin_l = maxf(margin_l, sym_h if sym_h > 8.0 else inset_l + 8.0)

	return margin_l


func _apply_layout() -> void:
	if _anchor == null or _card_pivot == null:
		return

	var left_x := 20.0
	var top_y := 204.0
	var bubble_gap := 12.0

	if _mobile_compact:
		left_x = _compute_mobile_safe_left()
		top_y = 70.0
		_portrait_size = 114.0
		_nameplate_h = 22.0
		bubble_gap = 8.0
		_bubble_max_w = 296.0
		var vp := get_viewport()
		if vp != null:
			var vp_w := vp.get_visible_rect().size.x
			if vp_w > 100.0:
				# Keep cleanly left of MatchScoreboardHud on narrow viewports while holding 296px on 1600x720+.
				var avail := maxf(184.0, vp_w * 0.31 - 24.0)
				_bubble_max_w = minf(296.0, avail)
	else:
		left_x = 20.0
		var vp_d := get_viewport()
		var vp_h := vp_d.get_visible_rect().size.y if vp_d != null else 900.0
		if vp_h > 100.0 and vp_h < 780.0:
			top_y = 236.0
			_portrait_size = 114.0
			_nameplate_h = 22.0
		else:
			top_y = 244.0
			_portrait_size = 136.0
			_nameplate_h = 24.0
		bubble_gap = 12.0
		_bubble_max_w = 328.0

	var card_w := _portrait_size
	var card_h := _portrait_size + _nameplate_h

	_anchor.position = Vector2(left_x, top_y)
	_anchor.size = Vector2(card_w + bubble_gap + _bubble_max_w + 16.0, card_h + 24.0)

	_card_pivot.position = Vector2.ZERO
	_card_pivot.size = Vector2(card_w, card_h)
	_card_pivot.pivot_offset = Vector2(card_w * 0.5, card_h * 0.5)

	# Extra bleed margin on backdrop & comic FX so drop-shadow and anime FX marks never clip.
	_frame_bg.position = Vector2(-12.0, -12.0)
	_frame_bg.size = Vector2(card_w + 24.0, card_h + 24.0)

	var inset := 2.0
	_portrait_rect.position = Vector2(inset, inset)
	_portrait_rect.size = Vector2(_portrait_size - inset * 2.0, _portrait_size - inset * 2.0)

	_comic_fx.position = Vector2(-18.0, -18.0)
	_comic_fx.size = Vector2(card_w + 36.0, _portrait_size + 36.0)

	_nameplate.position = Vector2(0.0, _portrait_size)
	_nameplate.size = Vector2(card_w, _nameplate_h)

	_speech_wrap.position = Vector2(card_w + bubble_gap, 4.0 if _mobile_compact else 8.0)
	_update_speech_bubble_layout()


func _update_speech_bubble_layout() -> void:
	if _speech_bubble == null or _speech_bubble.body_label == null:
		return

	var lbl := _speech_bubble.body_label
	var font_sz := 12 if _mobile_compact else 13
	lbl.add_theme_font_size_override("font_size", font_sz)

	var tail_w := 9.0
	var pad_l := tail_w + 12.0
	var pad_r := 11.0
	var pad_t := 22.0 if _mobile_compact else 24.0 # Space for compact speaker header inside bubble
	var pad_b := 7.0 if _mobile_compact else 8.0

	var inner_max_w := maxf(120.0, _bubble_max_w - pad_l - pad_r)
	var measured := Vector2(120.0, float(font_sz) * 1.4)
	if _ui_font != null and not _speech_full_text.is_empty():
		var single := _ui_font.get_string_size(_speech_full_text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_sz)
		var target_w := minf(inner_max_w, maxf(108.0, single.x + 8.0))
		measured = _ui_font.get_multiline_string_size(
			_speech_full_text,
			HORIZONTAL_ALIGNMENT_LEFT,
			target_w,
			font_sz,
			-1,
			TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_GRAPHEME_BOUND
		)
		measured.x = maxf(measured.x, target_w)
		# Small CJK descender buffer without bloated bottom whitespace.
		measured.y += 2.0

	var bubble_w := clampf(measured.x + pad_l + pad_r, 140.0, _bubble_max_w)
	var bubble_h := clampf(measured.y + pad_t + pad_b, 48.0, 128.0 if _mobile_compact else 148.0)

	_speech_wrap.size = Vector2(bubble_w, bubble_h)
	_speech_wrap.pivot_offset = Vector2(0.0, minf(26.0, bubble_h * 0.45))

	_speech_bubble.position = Vector2.ZERO
	_speech_bubble.size = Vector2(bubble_w, bubble_h)

	lbl.position = Vector2(pad_l, pad_t)
	lbl.size = Vector2(bubble_w - pad_l - pad_r, bubble_h - pad_t - pad_b + 4.0)


# ---------------------------------------------------------------------------
# Asset Loading & Headless Safety Fallbacks
# ---------------------------------------------------------------------------

func _load_shader_resource() -> void:
	if _shader_res != null:
		return
	if ResourceLoader.exists(SHADER_PATH):
		_shader_res = load(SHADER_PATH) as Shader


func _ensure_fallback_textures() -> void:
	if _fallback_portrait_tex == null:
		var img := Image.create(8, 8, false, Image.FORMAT_RGBA8)
		img.fill(Color(0.09, 0.12, 0.18, 1.0))
		_fallback_portrait_tex = ImageTexture.create_from_image(img)

	if _fallback_depth_tex == null:
		# Smooth procedural bust depth silhouette so 2.5D parallax still behaves cleanly pre-bake.
		var sz := 64
		var dimg := Image.create(sz, sz, false, Image.FORMAT_L8)
		for y in range(sz):
			var ny := float(y) / float(sz - 1)
			for x in range(sz):
				var nx := float(x) / float(sz - 1)
				var head_d := Vector2((nx - 0.52) / 0.24, (ny - 0.36) / 0.26).length()
				var head_val := clampf(1.0 - smoothstep(0.55, 1.15, head_d), 0.0, 1.0) * 0.95
				var torso_d := Vector2((nx - 0.50) / 0.42, (ny - 0.84) / 0.30).length()
				var torso_val := clampf(1.0 - smoothstep(0.45, 1.10, torso_d), 0.0, 1.0) * 0.74
				var v := clampf(maxf(head_val, torso_val), 0.05, 1.0)
				dimg.set_pixel(x, y, Color(v, v, v, 1.0))
		_fallback_depth_tex = ImageTexture.create_from_image(dimg)


func _load_texture_cached(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var res := load(path)
	if res is Texture2D:
		_tex_cache[path] = res
		return res as Texture2D
	return null


func _load_opponent_textures(profile: Dictionary) -> void:
	_expr_textures.clear()
	_loaded_texture_count = 0
	_has_real_portrait_tex = false

	var pdir := str(profile.get("portrait_dir", ""))
	if not pdir.is_empty() and not pdir.ends_with("/"):
		pdir += "/"

	var exprs_var: Variant = profile.get("expressions", VALID_EXPRESSIONS)
	var expr_list: Array = exprs_var if exprs_var is Array else VALID_EXPRESSIONS

	for expr_var in expr_list:
		var e := str(expr_var).strip_edges().to_lower()
		if e.is_empty() or pdir.is_empty():
			continue
		var tex := _load_texture_cached(pdir + e + ".png")
		if tex != null:
			_expr_textures[e] = tex
			_loaded_texture_count += 1
			_has_real_portrait_tex = true

	var depth_path := str(profile.get("depth_map_path", ""))
	if depth_path.is_empty() and not pdir.is_empty():
		depth_path = pdir + "depth.png"
	var d_tex := _load_texture_cached(depth_path)
	if d_tex != null:
		_depth_texture = d_tex
		_loaded_texture_count += 1
	else:
		_depth_texture = _fallback_depth_tex


func _get_expr_texture(expr: String) -> Texture2D:
	if _expr_textures.has(expr):
		return _expr_textures[expr] as Texture2D
	if _expr_textures.has("idle"):
		return _expr_textures["idle"] as Texture2D
	for k in _expr_textures.keys():
		return _expr_textures[k] as Texture2D
	return _fallback_portrait_tex


func _bind_shader_textures(prev_expr: String, curr_expr: String) -> void:
	var tex_prev := _get_expr_texture(prev_expr)
	var tex_curr := _get_expr_texture(curr_expr)
	if _portrait_rect != null:
		_portrait_rect.texture = tex_curr
	if _shader_mat != null:
		_shader_mat.set_shader_parameter("tex_prev", tex_prev)
		_shader_mat.set_shader_parameter("tex_curr", tex_curr)
		_shader_mat.set_shader_parameter("tex_depth", _depth_texture if _depth_texture != null else _fallback_depth_tex)


# ---------------------------------------------------------------------------
# Emotion Choreography & Shader Parameters
# ---------------------------------------------------------------------------

func _normalize_expression(expr: String) -> String:
	var clean := expr.strip_edges().to_lower()
	if VALID_EXPRESSIONS.has(clean):
		return clean
	return "idle"


func _get_transition_duration(expr: String) -> float:
	match expr:
		"rage":
			return 0.22
		"taunt":
			return 0.23
		"focus":
			return 0.24
		"smug":
			return 0.26
		"tilted":
			return 0.28
	return 0.26


func _is_scheme_b() -> bool:
	return MobileUiTheme.is_mobile_ui_active()


func _get_emotion_rim_color(expr: String) -> Color:
	if _is_scheme_b():
		match expr:
			"taunt":
				return Color(MobileUiTheme.HOT_MAGENTA.r, MobileUiTheme.HOT_MAGENTA.g, MobileUiTheme.HOT_MAGENTA.b, 0.85)
			"smug":
				return Color(MobileUiTheme.NEON_LIME.r, MobileUiTheme.NEON_LIME.g, MobileUiTheme.NEON_LIME.b, 0.90)
			"focus":
				return Color(MobileUiTheme.CYBER_CYAN.r, MobileUiTheme.CYBER_CYAN.g, MobileUiTheme.CYBER_CYAN.b, 0.86)
			"tilted":
				return Color(0.38, 0.56, 0.90, 0.72)
			"rage":
				return Color(MobileUiTheme.DANGER_RED.r, MobileUiTheme.DANGER_RED.g, MobileUiTheme.DANGER_RED.b, 0.95)
		return Color(MobileUiTheme.STREET_ORANGE.r, MobileUiTheme.STREET_ORANGE.g, MobileUiTheme.STREET_ORANGE.b, 0.84)
	match expr:
		"taunt":
			return Color(1.0, 0.44, 0.62, 0.65)
		"smug":
			return Color(1.0, 0.82, 0.24, 0.72)
		"focus":
			return Color(0.26, 0.86, 1.0, 0.66)
		"tilted":
			return Color(0.42, 0.62, 0.90, 0.56)
		"rage":
			return Color(1.0, 0.22, 0.20, 0.88)
	# Idle: subtle cyan-gold blend anchored to opponent accent.
	return Color(
		lerpf(_accent_color.r, 0.48, 0.22),
		lerpf(_accent_color.g, 0.88, 0.22),
		lerpf(_accent_color.b, 0.92, 0.22),
		0.52
	)


func _get_emotion_config(expr: String) -> Dictionary:
	match expr:
		"taunt":
			return {
				"tilt": Vector2(0.65, -0.10),
				"sway": Vector2(0.14, 0.08),
				"breath_rate": 2.35,
				"scale": Vector2(1.02, 1.02),
				"offset": Vector2(2.0, -1.5),
				"rot": 3.5,
				"sat": 1.08,
				"tint": Vector3(1.03, 0.99, 0.96),
				"rim_strength": 0.72,
				"allow_blink": true,
			}
		"smug":
			return {
				"tilt": Vector2(-0.34, -0.22),
				"sway": Vector2(0.16, 0.09),
				"breath_rate": 2.15,
				"scale": Vector2(1.02, 1.03),
				"offset": Vector2(0.0, -3.5),
				"rot": -1.4,
				"sat": 1.12,
				"tint": Vector3(1.05, 1.01, 0.93),
				"rim_strength": 0.82,
				"allow_blink": false,
			}
		"focus":
			return {
				"tilt": Vector2(0.0, 0.08),
				"sway": Vector2(0.07, 0.04),
				"breath_rate": 2.60,
				"scale": Vector2(1.05, 1.05),
				"offset": Vector2(0.0, 0.0),
				"rot": 0.0,
				"sat": 0.96,
				"tint": Vector3(0.95, 1.00, 1.05),
				"rim_strength": 0.68,
				"allow_blink": true,
			}
		"tilted":
			return {
				"tilt": Vector2(-0.18, 0.42),
				"sway": Vector2(0.10, 0.06),
				"breath_rate": 1.35,
				"scale": Vector2(0.97, 0.97),
				"offset": Vector2(-1.5, 7.0),
				"rot": -3.2,
				"sat": 0.80,
				"tint": Vector3(0.88, 0.93, 1.02),
				"rim_strength": 0.48,
				"allow_blink": false,
			}
		"rage":
			return {
				"tilt": Vector2(0.12, -0.18),
				"sway": Vector2(0.12, 0.06),
				"breath_rate": 3.80,
				"scale": Vector2(1.09, 1.09),
				"offset": Vector2(0.0, -2.0),
				"rot": 1.6,
				"sat": 1.18,
				"tint": Vector3(1.08, 0.92, 0.90),
				"rim_strength": 1.10,
				"allow_blink": false,
			}
	return {
		"tilt": Vector2(0.0, 0.0),
		"sway": Vector2(0.22, 0.14),
		"breath_rate": 2.00,
		"scale": Vector2(1.0, 1.0),
		"offset": Vector2(0.0, 0.0),
		"rot": 0.0,
		"sat": 1.00,
		"tint": Vector3(1.0, 1.0, 1.0),
		"rim_strength": 0.45,
		"allow_blink": true,
	}


func _trigger_emotion_impulse(expr: String) -> void:
	match expr:
		"taunt":
			# Snappy squash-stretch + mischievous tilt impulse.
			_scale_x = 1.08
			_scale_y = 0.93
			_scale_vx = -0.55
			_scale_vy = 0.95
			_offset_vx += 42.0
			_offset_vy -= 26.0
			_rot_vel += 34.0
		"smug":
			# Buoyant upward spring pop + golden diagonal victory light sweep!
			_scale_x = 0.93
			_scale_y = 1.09
			_scale_vx = 0.90
			_scale_vy = -0.60
			_offset_vy -= 68.0
			_rot_vel -= 14.0
			_sheen_active = true
			_sheen_pos = -0.55
		"focus":
			# Brisk tactical zoom-in punch.
			_scale_vx += 0.95
			_scale_vy += 0.95
			_rot_vel = 0.0
		"tilted":
			# Heavy downward slump impulse.
			_scale_x = 1.04
			_scale_y = 0.94
			_scale_vx = -0.45
			_scale_vy = 0.35
			_offset_vy += 76.0
			_rot_vel -= 28.0
		"rage":
			# Violent forward snap + damped horizontal shake (11px over 0.45s)!
			_scale_x = 1.15
			_scale_y = 1.12
			_scale_vx = -0.45
			_scale_vy = -0.35
			_offset_vy -= 32.0
			_shake_amp = 11.0
			_shake_dur = 0.45
			_shake_timer = _shake_dur
		_:
			_scale_vx += 0.25
			_scale_vy += 0.25


func _compute_trans_pulse() -> float:
	if _expr_blend >= 0.999:
		return 0.0
	return sin(_expr_blend * PI)


func _push_shader_uniforms(trans_pulse: float) -> void:
	if _shader_mat == null:
		return
	var breath_val := sin(_breath_phase)
	_shader_mat.set_shader_parameter("expr_blend", _expr_blend)
	_shader_mat.set_shader_parameter("trans_pulse", trans_pulse)
	_shader_mat.set_shader_parameter("tilt_xy", _tilt_xy)
	_shader_mat.set_shader_parameter("breath", breath_val)
	_shader_mat.set_shader_parameter("blink_amount", _blink_amount)
	_shader_mat.set_shader_parameter("eye_center_uv", _eye_center_uv)
	_shader_mat.set_shader_parameter("talk_amp", _talk_amp)
	_shader_mat.set_shader_parameter("rim_color", _rim_color_cur)
	_shader_mat.set_shader_parameter("rim_strength", _rim_strength_cur)
	_shader_mat.set_shader_parameter("sheen_pos", _sheen_pos)
	_shader_mat.set_shader_parameter("mood_sat", _mood_sat_cur)
	_shader_mat.set_shader_parameter("mood_tint", _mood_tint_cur)
	_shader_mat.set_shader_parameter("corner_radius", 0.032 if _is_scheme_b() else (0.095 if _mobile_compact else 0.085))


# ---------------------------------------------------------------------------
# Per-Frame Update Loop (Zero-Cost When Hidden)
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _root == null:
		return

	var dt := minf(delta, 0.05)
	var target_alpha := 1.0 if (_logical_visible and not _suppressed) else 0.0
	if not _logical_visible and _overall_alpha <= 0.001:
		if _root.visible:
			_root.visible = false
		return

	var fade_rate := 8.5 if target_alpha > _overall_alpha else 7.0
	_overall_alpha = move_toward(_overall_alpha, target_alpha, fade_rate * dt)
	if _overall_alpha <= 0.001 and target_alpha <= 0.0:
		_root.visible = false
		_root.modulate.a = 0.0
		return
	if not _root.visible:
		_root.visible = true
	_root.modulate.a = _overall_alpha

	_time += dt
	_fx_age += dt

	# Hold timer auto-relax back to resting expression ("focus" during AI turn, else "idle").
	if _hold_timer > 0.0:
		_hold_timer -= dt
		if _hold_timer <= 0.0:
			_hold_timer = 0.0
			var rest_expr := "focus" if _ai_turn_active else "idle"
			if _current_expr != rest_expr:
				set_expression(rest_expr, 0.0, false)

	# Expression shader morph progression.
	if _expr_blend < 1.0:
		_expr_trans_elapsed += dt
		var t_norm := clampf(_expr_trans_elapsed / maxf(_expr_trans_dur, 0.05), 0.0, 1.0)
		# Smooth cubic ease-out for silky morph.
		_expr_blend = 1.0 - pow(1.0 - t_norm, 2.2)
		if t_norm >= 1.0:
			_expr_blend = 1.0

	var cfg := _get_emotion_config(_current_expr)

	# Breathing clock.
	_breath_phase = fposmod(_breath_phase + dt * float(cfg["breath_rate"]), TAU)

	# Natural procedural eye-blink on idle/taunt/focus.
	if bool(cfg["allow_blink"]) and _expr_blend >= 0.95:
		if _blink_phase >= 0.0:
			_blink_phase += dt / 0.145
			if _blink_phase >= 1.0:
				_blink_phase = -1.0
				_blink_amount = 0.0
				_blink_cooldown = randf_range(3.4, 5.6)
			else:
				_blink_amount = sin(_blink_phase * PI)
		else:
			_blink_amount = move_toward(_blink_amount, 0.0, dt * 8.0)
			_blink_cooldown -= dt
			if _blink_cooldown <= 0.0:
				_blink_phase = 0.0
	else:
		_blink_phase = -1.0
		_blink_amount = move_toward(_blink_amount, 0.0, dt * 10.0)

	# Voice amplitude envelope & 5-bar equalizer animation.
	var target_talk := 0.0
	if _speaking:
		if _voice_peak_target > 0.02:
			target_talk = clampf(_voice_peak_target, 0.12, 1.0)
		else:
			# Natural syllabic modulation fallback when peak metering is unavailable.
			target_talk = 0.28 + 0.24 * absf(sin(_time * 11.5)) + 0.14 * absf(sin(_time * 19.3 + 0.8))
	var talk_rate := 18.0 if target_talk > _talk_amp else 10.5
	_talk_amp = lerpf(_talk_amp, target_talk, clampf(talk_rate * dt, 0.0, 1.0))

	for i in range(5):
		var target_bar := 0.14
		if _talk_amp > 0.03:
			var wave := 0.42 + 0.58 * absf(sin(_time * (8.5 + float(i) * 2.7) + float(i) * 1.15))
			var center_w := 1.0 - absf(float(i) - 2.0) * 0.16
			target_bar = clampf(0.18 + _talk_amp * wave * center_w * 0.92, 0.14, 1.0)
		_eq_bars[i] = lerpf(_eq_bars[i], target_bar, clampf(16.0 * dt, 0.0, 1.0))

	# 2.5D head tilt target (emotion pose + figure-8 idle sway + subtle table look hint).
	var base_tilt: Vector2 = cfg["tilt"] as Vector2
	var sway_amp: Vector2 = cfg["sway"] as Vector2
	var fig8 := Vector2(sin(_time * 0.85), sin(_time * 1.70) * 0.65) * sway_amp
	var talk_tilt := Vector2(sin(_time * 7.2) * 0.06, -absf(sin(_time * 10.4)) * 0.08) * _talk_amp
	var target_tilt := Vector2(
		clampf(base_tilt.x + fig8.x + _look_hint.x * 0.34 + talk_tilt.x, -1.0, 1.0),
		clampf(base_tilt.y + fig8.y + _look_hint.y * 0.24 + talk_tilt.y, -1.0, 1.0)
	)
	_tilt_xy = _tilt_xy.lerp(target_tilt, clampf(6.5 * dt, 0.0, 1.0))

	# Diagonal victory sheen sweep.
	if _sheen_active:
		_sheen_pos += dt * 3.1
		if _sheen_pos >= 1.58:
			_sheen_active = false
			_sheen_pos = -0.6

	# Smooth mood grading & rim color transitions.
	var target_rim := _get_emotion_rim_color(_current_expr)
	var target_rim_str := float(cfg["rim_strength"])
	if _ai_turn_active and _current_expr != "rage":
		target_rim_str = maxf(target_rim_str, 0.72 + 0.14 * sin(_time * 4.5))
	var mood_lerp := clampf(7.5 * dt, 0.0, 1.0)
	_rim_color_cur = _rim_color_cur.lerp(target_rim, mood_lerp)
	_rim_strength_cur = lerpf(_rim_strength_cur, target_rim_str, mood_lerp)
	_mood_sat_cur = lerpf(_mood_sat_cur, float(cfg["sat"]), mood_lerp)
	_mood_tint_cur = _mood_tint_cur.lerp(cfg["tint"] as Vector3, mood_lerp)

	# Second-order spring choreography for card scale, offset & rotation.
	var target_scale: Vector2 = cfg["scale"] as Vector2
	var target_off: Vector2 = cfg["offset"] as Vector2
	var target_rot: float = float(cfg["rot"])

	var talk_bob_y := -absf(sin(_time * 12.2)) * 2.8 * _talk_amp
	var talk_scale_kick := _talk_amp * 0.018

	var k_s := 190.0
	var c_s := 16.5
	_scale_vx += (-k_s * (_scale_x - (target_scale.x + talk_scale_kick)) - c_s * _scale_vx) * dt
	_scale_vy += (-k_s * (_scale_y - (target_scale.y + talk_scale_kick)) - c_s * _scale_vy) * dt
	_scale_x = clampf(_scale_x + _scale_vx * dt, 0.65, 1.25)
	_scale_y = clampf(_scale_y + _scale_vy * dt, 0.65, 1.25)

	var k_p := 165.0
	var c_p := 15.0
	_offset_vx += (-k_p * (_offset_x - target_off.x) - c_p * _offset_vx) * dt
	_offset_vy += (-k_p * (_offset_y - (target_off.y + talk_bob_y)) - c_p * _offset_vy) * dt
	_offset_x += _offset_vx * dt
	_offset_y += _offset_vy * dt

	var k_r := 150.0
	var c_r := 14.5
	_rot_vel += (-k_r * (_rot_deg - target_rot) - c_r * _rot_vel) * dt
	_rot_deg = clampf(_rot_deg + _rot_vel * dt, -14.0, 14.0)

	# Damped rage horizontal shake.
	var shake_x := 0.0
	var shake_y := 0.0
	if _shake_timer > 0.0:
		_shake_timer = maxf(0.0, _shake_timer - dt)
		var env := pow(_shake_timer / maxf(_shake_dur, 0.01), 1.45)
		shake_x = sin(_time * 52.0) * _shake_amp * env
		shake_y = cos(_time * 43.0) * (_shake_amp * 0.25) * env
	elif _current_expr == "rage":
		# Subtle residual simmering tremor while holding rage.
		shake_x = sin(_time * 38.0) * 1.15

	if _card_pivot != null:
		_card_pivot.position = Vector2(_offset_x + shake_x, _offset_y + shake_y)
		_card_pivot.scale = Vector2(_scale_x, _scale_y)
		_card_pivot.rotation_degrees = _rot_deg

	# Push updated uniforms to the 2.5D shader.
	_push_shader_uniforms(_compute_trans_pulse())

	# Speech bubble typewriter, spring scale, hold countdown & smooth fade.
	_update_speech_state(dt)

	# Redraw lightweight 2D vector overlays.
	_queue_all_redraws()


func _update_speech_state(dt: float) -> void:
	if _speech_wrap == null:
		return

	if _speech_visible:
		var total_len := _speech_full_text.length()
		if _speech_reveal_chars < float(total_len):
			_speech_reveal_chars = minf(float(total_len), _speech_reveal_chars + TYPEWRITER_CPS * dt)
			if _speech_bubble != null and _speech_bubble.body_label != null:
				var vis_n := int(floor(_speech_reveal_chars))
				_speech_bubble.body_label.visible_characters = -1 if vis_n >= total_len else vis_n

		# Keep bubble alive while speaking; otherwise count down smoothly.
		if _speaking:
			_speech_timer = maxf(_speech_timer, SPEECH_POST_VOICE_SEC)
		else:
			_speech_timer -= dt
			if _speech_timer <= 0.0:
				_speech_visible = false

	var target_sp_alpha := 1.0 if _speech_visible else 0.0
	var sp_fade := 10.5 if target_sp_alpha > _speech_alpha else 5.5
	_speech_alpha = move_toward(_speech_alpha, target_sp_alpha, sp_fade * dt)

	# Spring pop-in scale for speech bubble.
	_speech_scale_vel += (-210.0 * (_speech_scale - 1.0) - 17.5 * _speech_scale_vel) * dt
	_speech_scale = clampf(_speech_scale + _speech_scale_vel * dt, 0.78, 1.12)

	if _speech_alpha <= 0.002 and not _speech_visible:
		_speech_wrap.visible = false
	else:
		_speech_wrap.visible = true
		_speech_wrap.modulate.a = _speech_alpha
		_speech_wrap.scale = Vector2(_speech_scale, _speech_scale)


func _queue_all_redraws() -> void:
	if _frame_bg != null:
		_frame_bg.queue_redraw()
	if _comic_fx != null:
		_comic_fx.queue_redraw()
	if _nameplate != null:
		_nameplate.queue_redraw()
	if _speech_bubble != null and _speech_wrap != null and _speech_wrap.visible:
		_speech_bubble.queue_redraw()


# ---------------------------------------------------------------------------
# Custom 2D Vector Drawing Helpers (Pure CanvasItem _draw(), Zero Emoji)
# ---------------------------------------------------------------------------

func _draw_rounded_rect(ctrl: Control, rect: Rect2, radius: float, fill: Color, border_col: Color = Color(0, 0, 0, 0), border_w: float = 0.0, chamfer: bool = false) -> void:
	if _sb_rounded == null:
		_sb_rounded = StyleBoxFlat.new()
	_sb_rounded.bg_color = fill
	var r := int(round(radius))
	_sb_rounded.set_corner_radius_all(r)
	_sb_rounded.corner_detail = 1 if chamfer else 8
	if border_w > 0.0 and border_col.a > 0.001:
		var bw := int(maxf(1.0, round(border_w)))
		_sb_rounded.set_border_width_all(bw)
		_sb_rounded.border_color = border_col
	else:
		_sb_rounded.set_border_width_all(0)
	ctrl.draw_style_box(_sb_rounded, rect)


func _draw_frame_backdrop(ctrl: Control) -> void:
	var pad := 12.0
	var card_w := _portrait_size
	var card_h := _portrait_size + _nameplate_h
	if _is_scheme_b():
		var frame_col := MobileUiTheme.STREET_ORANGE
		if _ai_turn_active:
			frame_col = MobileUiTheme.NEON_LIME
		elif _current_expr == "rage":
			frame_col = MobileUiTheme.DANGER_RED
		elif _current_expr == "focus":
			frame_col = MobileUiTheme.CYBER_CYAN
		elif _current_expr == "smug":
			frame_col = MobileUiTheme.NEON_LIME
		elif _current_expr == "taunt":
			frame_col = MobileUiTheme.HOT_MAGENTA

		# Crisp hard-edge comic black drop shadow.
		_draw_rounded_rect(ctrl, Rect2(pad + 4.0, pad + 4.0, card_w + 2.0, card_h + 2.0), 4.0, MobileUiTheme.SHADOW_HARD, Color(0, 0, 0, 0), 0.0, true)

		# Subtle pulsing outer neon frame on AI turn or rage.
		if _ai_turn_active:
			var tp := 0.55 + 0.45 * sin(_time * 4.8)
			_draw_rounded_rect(ctrl, Rect2(pad - 3.5, pad - 3.5, card_w + 7.0, card_h + 7.0), 5.0, Color(frame_col.r, frame_col.g, frame_col.b, 0.24 + 0.18 * tp), Color(0, 0, 0, 0), 0.0, true)
		elif _current_expr == "rage":
			var rp := 0.5 + 0.5 * sin(_time * 16.0)
			_draw_rounded_rect(ctrl, Rect2(pad - 3.0, pad - 3.0, card_w + 6.0, card_h + 6.0), 5.0, Color(frame_col.r, frame_col.g, frame_col.b, 0.22 + 0.18 * rp), Color(0, 0, 0, 0), 0.0, true)

		# Chamfered carbon body & 2px high-contrast techwear border + 3px neon top rail.
		_draw_rounded_rect(ctrl, Rect2(pad - 2.0, pad - 2.0, card_w + 4.0, card_h + 4.0), 4.0, MobileUiTheme.BG_PANEL, frame_col, 2.0, true)
		ctrl.draw_rect(Rect2(pad, pad - 2.0, card_w, 3.0), frame_col, true)

		if not _has_real_portrait_tex:
			var cx := pad + card_w * 0.5
			var head_y := pad + _portrait_size * 0.38
			var head_r := _portrait_size * 0.18
			ctrl.draw_circle(Vector2(cx, head_y), head_r, Color(frame_col.r, frame_col.g, frame_col.b, 0.34))
			var sh_rect := Rect2(cx - _portrait_size * 0.30, pad + _portrait_size * 0.62, _portrait_size * 0.60, _portrait_size * 0.32)
			_draw_rounded_rect(ctrl, sh_rect, 8.0, Color(frame_col.r, frame_col.g, frame_col.b, 0.24), Color(0, 0, 0, 0), 0.0, true)
		return

	var cr := 11.0 if _mobile_compact else 13.0

	# Soft layered drop shadow behind portrait card.
	_draw_rounded_rect(ctrl, Rect2(pad - 2.0, pad + 3.0, card_w + 4.0, card_h + 4.0), cr + 2.0, Color(0.0, 0.0, 0.0, 0.36))
	_draw_rounded_rect(ctrl, Rect2(pad + 1.0, pad + 5.0, card_w + 1.0, card_h + 2.0), cr + 1.0, Color(0.0, 0.0, 0.0, 0.28))

	# Active AI turn halo glow (gold/cyan pulsing rim).
	var glow_col := _rim_color_cur
	if _ai_turn_active:
		var turn_pulse := 0.55 + 0.45 * sin(_time * 4.8)
		var turn_col := Color(1.0, 0.80, 0.26, 0.26 + 0.22 * turn_pulse)
		_draw_rounded_rect(ctrl, Rect2(pad - 4.0, pad - 4.0, card_w + 8.0, card_h + 8.0), cr + 4.0, turn_col)
		glow_col = Color(1.0, 0.82, 0.30, 0.92)
	elif _current_expr == "rage":
		var rage_pulse := 0.5 + 0.5 * sin(_time * 16.0)
		_draw_rounded_rect(ctrl, Rect2(pad - 3.0, pad - 3.0, card_w + 6.0, card_h + 6.0), cr + 3.0, Color(1.0, 0.20, 0.18, 0.22 + 0.18 * rage_pulse))

	# Dark-glass card body & outer precision bezel.
	var border_col := Color(glow_col.r, glow_col.g, glow_col.b, 0.86 if _ai_turn_active else 0.56)
	_draw_rounded_rect(ctrl, Rect2(pad - 1.5, pad - 1.5, card_w + 3.0, card_h + 3.0), cr + 1.0, Color(0.06, 0.09, 0.14, 0.92), border_col, 2.0)

	# Stylized fallback bust silhouette when running headless or before PNG portraits exist.
	if not _has_real_portrait_tex:
		var cx := pad + card_w * 0.5
		var head_y := pad + _portrait_size * 0.38
		var head_r := _portrait_size * 0.18
		ctrl.draw_circle(Vector2(cx, head_y), head_r, Color(_accent_color.r, _accent_color.g, _accent_color.b, 0.34))
		var sh_rect := Rect2(cx - _portrait_size * 0.30, pad + _portrait_size * 0.62, _portrait_size * 0.60, _portrait_size * 0.32)
		_draw_rounded_rect(ctrl, sh_rect, 18.0, Color(_accent_color.r, _accent_color.g, _accent_color.b, 0.24))


func _draw_nameplate(ctrl: Control) -> void:
	var w := ctrl.size.x
	var h := ctrl.size.y
	if w <= 4.0 or h <= 4.0:
		return

	if _is_scheme_b():
		if _sb_nameplate == null:
			_sb_nameplate = StyleBoxFlat.new()
		var bar_accent := MobileUiTheme.NEON_LIME if _ai_turn_active else MobileUiTheme.STREET_ORANGE
		_sb_nameplate.bg_color = Color(0.039, 0.043, 0.059, 0.97)
		_sb_nameplate.corner_radius_top_left = 0
		_sb_nameplate.corner_radius_top_right = 0
		_sb_nameplate.corner_radius_bottom_left = 3
		_sb_nameplate.corner_radius_bottom_right = 3
		_sb_nameplate.corner_detail = 1
		_sb_nameplate.border_width_left = 0
		_sb_nameplate.border_width_right = 0
		_sb_nameplate.border_width_bottom = 0
		_sb_nameplate.border_width_top = 2
		_sb_nameplate.border_color = bar_accent
		ctrl.draw_style_box(_sb_nameplate, Rect2(0.0, 0.0, w, h))

		# Slanted street-tech neon indicator slash on left edge.
		var slash_pts := PackedVector2Array([
			Vector2(6.5, 5.0),
			Vector2(11.0, 5.0),
			Vector2(8.5, h - 4.0),
			Vector2(4.0, h - 4.0),
		])
		ctrl.draw_colored_polygon(slash_pts, bar_accent)

		# Bold italic opponent display name.
		var name_str_m := _display_name if not _display_name.is_empty() else "对手"
		var df := MobileUiTheme.get_display_italic_font()
		if df != null:
			var fsz := 12
			var asc := df.get_ascent(fsz)
			var desc := df.get_descent(fsz)
			var text_y_m := h * 0.5 + (asc - desc) * 0.5 - 0.5
			ctrl.draw_string(df, Vector2(15.0, text_y_m), name_str_m, HORIZONTAL_ALIGNMENT_LEFT, w - 44.0, fsz, MobileUiTheme.TEXT_PRIMARY)

		# Live 5-bar fluorescent NEON_LIME equalizer bars with crisp dark slots.
		var eq_w_m := 24.0
		var eq_x_m := w - eq_w_m - 6.0
		var bar_w_m := 2.8
		var bar_gap_m := (eq_w_m - bar_w_m * 5.0) / 4.0
		var max_bh_m := h - 7.0
		var eq_c_m := MobileUiTheme.NEON_LIME if (_talk_amp > 0.04 or _ai_turn_active) else Color(MobileUiTheme.NEON_LIME.r, MobileUiTheme.NEON_LIME.g, MobileUiTheme.NEON_LIME.b, 0.34)
		for i in range(5):
			var bh := maxf(2.6, max_bh_m * _eq_bars[i])
			var bx := eq_x_m + float(i) * (bar_w_m + bar_gap_m)
			var by := h - 3.5 - bh
			ctrl.draw_rect(Rect2(bx, 3.5, bar_w_m, max_bh_m), Color(0.14, 0.17, 0.24, 0.65), true)
			ctrl.draw_rect(Rect2(bx, by, bar_w_m, bh), eq_c_m, true)
		return

	# Sleek bottom nameplate docked seamlessly under portrait.
	if _sb_nameplate == null:
		_sb_nameplate = StyleBoxFlat.new()
	_sb_nameplate.bg_color = Color(0.05, 0.08, 0.13, 0.95)
	_sb_nameplate.corner_radius_top_left = 0
	_sb_nameplate.corner_radius_top_right = 0
	_sb_nameplate.corner_radius_bottom_left = 10 if _mobile_compact else 12
	_sb_nameplate.corner_radius_bottom_right = 10 if _mobile_compact else 12
	_sb_nameplate.corner_detail = 8
	_sb_nameplate.border_width_left = 0
	_sb_nameplate.border_width_right = 0
	_sb_nameplate.border_width_bottom = 0
	_sb_nameplate.border_width_top = 1
	_sb_nameplate.border_color = Color(_rim_color_cur.r, _rim_color_cur.g, _rim_color_cur.b, 0.48)
	ctrl.draw_style_box(_sb_nameplate, Rect2(0.0, 0.0, w, h))

	# Left status accent pip (pulses brightly on AI turn or speaking).
	var pip_col := Color(1.0, 0.82, 0.24, 1.0) if _ai_turn_active else _accent_color
	var pip_r := 3.0 if _mobile_compact else 3.4
	if _ai_turn_active or _talk_amp > 0.08:
		var glow_r := pip_r + 2.2 + 1.2 * sin(_time * 6.0)
		ctrl.draw_circle(Vector2(10.0, h * 0.5), glow_r, Color(pip_col.r, pip_col.g, pip_col.b, 0.26))
	ctrl.draw_circle(Vector2(10.0, h * 0.5), pip_r, pip_col)

	# Character name (zero emoji, UiFont).
	var name_str := _display_name if not _display_name.is_empty() else "对手"
	if _ui_font != null:
		var fsize := 11 if _mobile_compact else 12
		var ascent := _ui_font.get_ascent(fsize)
		var text_y := (h + ascent) * 0.5 - 2.0
		var max_name_w := w - 44.0
		ctrl.draw_string(
			_ui_font,
			Vector2(17.5, text_y),
			name_str,
			HORIZONTAL_ALIGNMENT_LEFT,
			max_name_w,
			fsize,
			Color(0.96, 0.98, 1.0, 0.98)
		)

	# Live 5-bar voice equalizer pill on the right of the nameplate.
	var eq_w := 22.0 if _mobile_compact else 26.0
	var eq_x := w - eq_w - 7.0
	var bar_w := 2.4 if _mobile_compact else 2.8
	var bar_gap := (eq_w - bar_w * 5.0) / 4.0
	var max_bar_h := h - 8.0
	var eq_col := Color(0.32, 0.92, 1.0, 0.95) if _ai_turn_active else Color(1.0, 0.80, 0.28, 0.95)
	if _talk_amp <= 0.04:
		eq_col.a = 0.28
	for i in range(5):
		var bh := maxf(2.2, max_bar_h * _eq_bars[i])
		var bx := eq_x + float(i) * (bar_w + bar_gap)
		var by := (h - bh) * 0.5
		ctrl.draw_rect(Rect2(bx, by, bar_w, bh), eq_col, true)


func _draw_comic_fx(ctrl: Control) -> void:
	var pad := 18.0
	var s := _portrait_size
	var tr := Vector2(pad + s, pad) # Top-right corner of portrait frame

	match _current_expr:
		"taunt":
			_draw_fx_taunt(ctrl, tr, pad, s)
		"smug":
			_draw_fx_smug(ctrl, tr, pad, s)
		"focus":
			_draw_fx_focus(ctrl, pad, s)
		"tilted":
			_draw_fx_tilted(ctrl, tr, pad, s)
		"rage":
			_draw_fx_rage(ctrl, tr, pad, s)
		_:
			# Subtle turn indicator tag on idle if AI turn somehow active.
			if _ai_turn_active:
				_draw_fx_turn_corners(ctrl, pad, s, Color(1.0, 0.82, 0.26, 0.72))

	# Crisp thin inner specular rim line along top edge of portrait.
	ctrl.draw_line(
		Vector2(pad + 12.0, pad + 1.0),
		Vector2(pad + s - 12.0, pad + 1.0),
		Color(1.0, 1.0, 1.0, 0.22),
		1.2,
		true
	)


func _draw_fx_taunt(ctrl: Control, tr: Vector2, _pad: float, _s: float) -> void:
	# Mischievous animated corner chevrons + playful wave (~) in magenta-amber.
	var bob := sin(_time * 7.5) * 2.5
	var pulse := 0.72 + 0.28 * sin(_time * 9.0)
	var col_a := Color(1.0, 0.45, 0.62, 0.92 * pulse)
	var col_b := Color(1.0, 0.78, 0.26, 0.88 * pulse)
	var origin := tr + Vector2(-8.0, 8.0 + bob)

	# Double snappy chevrons >>
	for idx in range(2):
		var ox := origin.x - 10.0 + float(idx) * 8.0
		var oy := origin.y - 4.0
		var c := col_b if idx == 0 else col_a
		var pts := PackedVector2Array([
			Vector2(ox - 4.0, oy - 5.5),
			Vector2(ox + 2.5, oy),
			Vector2(ox - 4.0, oy + 5.5),
		])
		ctrl.draw_polyline(pts, c, 2.2, true)

	# Playful sine squiggle (~) below chevrons.
	var wave_pts := PackedVector2Array()
	for i in range(9):
		var t := float(i) / 8.0
		var wx := origin.x - 14.0 + t * 20.0
		var wy := origin.y + 11.0 + sin(t * TAU + _time * 8.0) * 2.6
		wave_pts.append(Vector2(wx, wy))
	ctrl.draw_polyline(wave_pts, col_a, 2.0, true)


func _draw_fx_smug(ctrl: Control, tr: Vector2, _pad: float, _s: float) -> void:
	# Rotating 4-point golden vector star sparkles on top-right corner!
	var stars := [
		{"off": Vector2(-6.0, 4.0), "r": 10.5, "speed": 1.6, "phase": 0.0, "col": Color(1.0, 0.90, 0.36, 0.96)},
		{"off": Vector2(-24.0, -2.0), "r": 6.5, "speed": -2.2, "phase": 1.4, "col": Color(1.0, 0.98, 0.78, 0.92)},
		{"off": Vector2(4.0, 22.0), "r": 5.5, "speed": 2.5, "phase": 2.8, "col": Color(1.0, 0.80, 0.24, 0.88)},
	]
	for st in stars:
		var phase: float = float(st["phase"])
		var tw := 0.58 + 0.42 * sin(_time * 5.2 + phase)
		var r: float = float(st["r"]) * (0.78 + 0.28 * tw)
		var center: Vector2 = tr + (st["off"] as Vector2)
		var ang: float = _time * float(st["speed"]) + phase
		var col: Color = st["col"] as Color
		col.a *= tw
		_draw_four_point_star(ctrl, center, r, r * 0.24, ang, col)


func _draw_four_point_star(ctrl: Control, center: Vector2, outer_r: float, inner_r: float, angle: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for i in range(8):
		var a := angle + float(i) * (PI * 0.25)
		var rad := outer_r if (i % 2 == 0) else inner_r
		pts.append(center + Vector2(cos(a), sin(a)) * rad)
	ctrl.draw_colored_polygon(pts, col)
	# Crisp white core glint.
	ctrl.draw_circle(center, maxf(1.2, inner_r * 0.65), Color(1.0, 1.0, 1.0, col.a * 0.9))


func _draw_fx_focus(ctrl: Control, pad: float, s: float) -> void:
	# Crisp animated steel-cyan corner targeting brackets around frame.
	var breath_in := 2.0 * sin(_time * 4.2)
	var col := Color(0.28, 0.88, 1.0, 0.88)
	_draw_fx_turn_corners(ctrl, pad + breath_in * 0.5, s - breath_in, col)


func _draw_fx_turn_corners(ctrl: Control, pad: float, s: float, col: Color) -> void:
	var seg := 14.0 if _mobile_compact else 18.0
	var w := 2.2
	var tl := Vector2(pad - 3.0, pad - 3.0)
	var tr := Vector2(pad + s + 3.0, pad - 3.0)
	var bl := Vector2(pad - 3.0, pad + s + 3.0)
	var br := Vector2(pad + s + 3.0, pad + s + 3.0)

	ctrl.draw_polyline(PackedVector2Array([tl + Vector2(0, seg), tl, tl + Vector2(seg, 0)]), col, w, true)
	ctrl.draw_polyline(PackedVector2Array([tr + Vector2(-seg, 0), tr, tr + Vector2(0, seg)]), col, w, true)
	ctrl.draw_polyline(PackedVector2Array([bl + Vector2(0, -seg), bl, bl + Vector2(seg, 0)]), col, w, true)
	ctrl.draw_polyline(PackedVector2Array([br + Vector2(-seg, 0), br, br + Vector2(0, -seg)]), col, w, true)


func _draw_fx_tilted(ctrl: Control, tr: Vector2, pad: float, s: float) -> void:
	# Gloomy vertical top shade lines (anime depression bars).
	var line_count := 6
	for i in range(line_count):
		var lx := pad + 14.0 + float(i) * ((s - 28.0) / float(line_count - 1))
		var len_y := (18.0 + float(i % 3) * 6.0) + sin(_time * 2.2 + float(i)) * 2.5
		ctrl.draw_line(
			Vector2(lx, pad + 3.0),
			Vector2(lx, pad + 3.0 + len_y),
			Color(0.32, 0.44, 0.72, 0.48),
			1.6,
			true
		)

	# Animated glossy anime blue sweat-drop sliding slowly down right temple.
	var drop_cycle := fposmod(_fx_age * 0.55, 1.0)
	var drop_y := tr.y + 14.0 + drop_cycle * 14.0
	var drop_x := tr.x - 12.0
	var drop_alpha := sin(drop_cycle * PI) * 0.92
	if drop_alpha > 0.05:
		var drop_pts := PackedVector2Array([
			Vector2(drop_x, drop_y - 8.5),
			Vector2(drop_x + 4.8, drop_y + 1.0),
			Vector2(drop_x + 3.4, drop_y + 5.8),
			Vector2(drop_x, drop_y + 7.2),
			Vector2(drop_x - 3.4, drop_y + 5.8),
			Vector2(drop_x - 4.8, drop_y + 1.0),
		])
		ctrl.draw_colored_polygon(drop_pts, Color(0.42, 0.80, 1.0, drop_alpha))
		ctrl.draw_polyline(drop_pts, Color(0.14, 0.34, 0.62, drop_alpha), 1.3, true)
		ctrl.draw_circle(Vector2(drop_x - 1.4, drop_y + 1.6), 1.5, Color(1.0, 1.0, 1.0, drop_alpha * 0.88))


func _draw_fx_rage(ctrl: Control, tr: Vector2, pad: float, s: float) -> void:
	# Pulsing anime red cross-vein anger mark at top-right corner!
	var pulse := 1.0 + 0.16 * sin(_time * 18.0)
	var center := tr + Vector2(-10.0, 12.0)
	var rad := 8.5 * pulse
	var col := Color(1.0, 0.22, 0.20, 0.96)
	var hi := Color(1.0, 0.72, 0.52, 0.82)

	# 4 curved right-angle arcs forming the classic manga anger vein mark.
	var offsets := [
		{"dir": Vector2(-1.0, -1.0), "a0": 0.12, "a1": PI * 0.5 - 0.12},
		{"dir": Vector2(1.0, -1.0), "a0": PI * 0.5 + 0.12, "a1": PI - 0.12},
		{"dir": Vector2(1.0, 1.0), "a0": PI + 0.12, "a1": PI * 1.5 - 0.12},
		{"dir": Vector2(-1.0, 1.0), "a0": PI * 1.5 + 0.12, "a1": TAU - 0.12},
	]
	for item in offsets:
		var d: Vector2 = item["dir"] as Vector2
		var arc_c := center + d * (rad * 0.88)
		ctrl.draw_arc(arc_c, rad * 0.68, float(item["a0"]), float(item["a1"]), 8, col, 2.8, true)
		ctrl.draw_arc(arc_c, rad * 0.68, float(item["a0"]), float(item["a1"]), 8, hi, 1.0, true)

	# Jagged crimson shock ticks bursting around top-left and top-right corners.
	var tick_pulse := 0.65 + 0.35 * sin(_time * 24.0)
	var tick_col := Color(1.0, 0.32, 0.22, 0.88 * tick_pulse)
	var tl := Vector2(pad, pad)
	var bursts := [
		[tl + Vector2(-4.0, 6.0), tl + Vector2(-12.0, 2.0)],
		[tl + Vector2(2.0, -4.0), tl + Vector2(-4.0, -12.0)],
		[tl + Vector2(12.0, -4.0), tl + Vector2(14.0, -12.0)],
		[tr + Vector2(5.0, 6.0), tr + Vector2(13.0, 3.0)],
		[tr + Vector2(4.0, 18.0), tr + Vector2(11.0, 20.0)],
	]
	for seg in bursts:
		ctrl.draw_line(seg[0] as Vector2, seg[1] as Vector2, tick_col, 2.0, true)
	# Subtle top-edge crimson energy accent line.
	ctrl.draw_line(Vector2(pad + 8.0, pad + 2.0), Vector2(pad + s - 8.0, pad + 2.0), Color(1.0, 0.26, 0.22, 0.45 * tick_pulse), 2.0, true)


func _draw_speech_bubble(ctrl: Control) -> void:
	var w := ctrl.size.x
	var h := ctrl.size.y
	if w <= 16.0 or h <= 16.0:
		return

	var tail_w := 9.0
	var body_rect := Rect2(tail_w, 0.0, w - tail_w, h)
	if _is_scheme_b():
		var sb_accent := Color(_speech_accent_color.r, _speech_accent_color.g, _speech_accent_color.b, 0.96)
		var bg_m := Color(MobileUiTheme.BG_PANEL.r, MobileUiTheme.BG_PANEL.g, MobileUiTheme.BG_PANEL.b, 0.96)
		# Crisp hard-edge comic black shadow.
		_draw_rounded_rect(ctrl, Rect2(body_rect.position.x + 4.0, body_rect.position.y + 4.0, body_rect.size.x, body_rect.size.y), 4.0, MobileUiTheme.SHADOW_HARD, Color(0, 0, 0, 0), 0.0, true)
		# Chamfered carbon bubble body with 2px neon street border + 3px top accent bar.
		_draw_rounded_rect(ctrl, body_rect, 4.0, bg_m, sb_accent, 2.0, true)
		ctrl.draw_rect(Rect2(body_rect.position.x + 2.0, 1.0, body_rect.size.x - 4.0, 3.0), sb_accent, true)

		# Sharp comic pointer triangle pointing left toward portrait.
		var tail_y_m := clampf(h * 0.38, 18.0, 34.0)
		var tri_m := PackedVector2Array([
			Vector2(0.0, tail_y_m),
			Vector2(tail_w + 2.0, tail_y_m - 6.5),
			Vector2(tail_w + 2.0, tail_y_m + 6.5),
		])
		ctrl.draw_colored_polygon(tri_m, bg_m)
		ctrl.draw_line(tri_m[0], tri_m[1], sb_accent, 2.0, true)
		ctrl.draw_line(tri_m[0], tri_m[2], sb_accent, 2.0, true)

		# Bold vertical neon street stripe on left edge.
		ctrl.draw_rect(Rect2(tail_w + 4.0, 7.0, 3.5, h - 14.0), sb_accent, true)

		# Bold speaker header tag at top of bubble.
		var bf := MobileUiTheme.get_bold_font()
		if bf != null:
			var header_m := _display_name
			if not _title.is_empty():
				header_m = "%s · %s" % [_display_name, _title]
			ctrl.draw_string(
				bf,
				Vector2(tail_w + 13.0, 17.0),
				header_m,
				HORIZONTAL_ALIGNMENT_LEFT,
				w - tail_w - 24.0,
				11,
				sb_accent
			)
		return

	var cr := 10.0

	# Drop shadow.
	_draw_rounded_rect(ctrl, Rect2(body_rect.position.x + 1.0, body_rect.position.y + 3.0, body_rect.size.x, body_rect.size.y), cr, Color(0.0, 0.0, 0.0, 0.36))

	# Frosted dark-glass body with subtle emotion-tinted outline.
	var bg_col := Color(0.06, 0.09, 0.14, 0.92)
	var outline_col := Color(_speech_accent_color.r, _speech_accent_color.g, _speech_accent_color.b, 0.56)
	_draw_rounded_rect(ctrl, body_rect, cr, bg_col, outline_col, 1.5)

	# Left directional pointer triangle pointing cleanly toward portrait face.
	var tail_y := clampf(h * 0.38, 18.0, 34.0)
	var tri := PackedVector2Array([
		Vector2(0.0, tail_y),
		Vector2(tail_w + 1.5, tail_y - 6.5),
		Vector2(tail_w + 1.5, tail_y + 6.5),
	])
	ctrl.draw_colored_polygon(tri, bg_col)
	ctrl.draw_line(tri[0], tri[1], outline_col, 1.5, true)
	ctrl.draw_line(tri[0], tri[2], outline_col, 1.5, true)

	# Emotion-colored vertical accent stripe inside left edge.
	var stripe_col := Color(_speech_accent_color.r, _speech_accent_color.g, _speech_accent_color.b, 0.92)
	ctrl.draw_rect(Rect2(tail_w + 4.0, 8.0, 3.0, h - 16.0), stripe_col, true)

	# Compact speaker header tag at top of bubble (zero emoji).
	if _ui_font != null:
		var tag_sz := 10 if _mobile_compact else 11
		var header := _display_name
		if not _title.is_empty():
			header = "%s · %s" % [_display_name, _title]
		ctrl.draw_string(
			_ui_font,
			Vector2(tail_w + 12.0, 16.0 if _mobile_compact else 17.5),
			header,
			HORIZONTAL_ALIGNMENT_LEFT,
			w - tail_w - 24.0,
			tag_sz,
			Color(_speech_accent_color.r, _speech_accent_color.g, _speech_accent_color.b, 0.95)
		)
