class_name MobileUiTheme
extends RefCounted

## Scheme B ("Neon Street · Techwear Arcade", ZZZ x Streetball Art) Mobile UI Design System.
## Strictly scoped to Mobile / --mobile-preview UI presentation; never mutates desktop layouts.
## Zero-tofu typography via bundled NotoSansSC-Medium.otf FontVariations, hard-edge comic shadows,
## custom procedural slider grabbers, 3D mini billiard ball renderer, and 60 FPS Mobile shader factories.

# ---------------------------------------------------------------------------
# Color Palette Constants (ZZZ x Streetball Techwear)
# ---------------------------------------------------------------------------
const BG_VOID := Color("0A0B0F")
const BG_PANEL := Color("11141C")
const BG_CARD := Color("161A24")
const BG_ELEVATED := Color("1D2230")

const NEON_LIME := Color("D9FF3F")
const STREET_ORANGE := Color("FF5722")
const CYBER_CYAN := Color("1CE8FF")
const HOT_MAGENTA := Color("FF3B7F")

const TEXT_PRIMARY := Color("F8FAFC")
const TEXT_SECONDARY := Color("CBD5E1")
const TEXT_MUTED := Color("8B95A8")
const TEXT_DARK := Color("090A0E")

const SCRIM_MODAL := Color(0.035, 0.04, 0.06, 0.90)

const BORDER_SUBTLE := Color("2A3142")
const BORDER_STRONG := Color("3F4961")
const SHADOW_HARD := Color(0.0, 0.0, 0.0, 0.88)
const DANGER_RED := Color("FF385C")
const SUCCESS_GREEN := Color("3BFF8F")

# ---------------------------------------------------------------------------
# Asset Paths & Complete 32-Icon Manifest
# ---------------------------------------------------------------------------
const ICON_PATH_FMT := "res://assets/textures/ui/icons/ic_%s.png"
const SHADER_STREET_PANEL_PATH := "res://shaders/ui_street_panel.gdshader"
const SHADER_SKEW_FRAME_PATH := "res://shaders/ui_skew_frame.gdshader"

const ICON_NAMES: Array[String] = [
	"trophy",
	"ghost",
	"lan",
	"academy",
	"sandbox",
	"cue",
	"table",
	"tip",
	"gear",
	"book",
	"user",
	"menu",
	"replay",
	"cam_top",
	"cam_pro",
	"eye_crouch",
	"play",
	"close",
	"check",
	"lock",
	"star_fill",
	"star_empty",
	"flame",
	"bolt",
	"volume",
	"haptic",
	"reset",
	"info",
	"chevron_right",
	"calendar",
	"medal",
	"target",
]

# Authentic Chinese 8-Ball palette (0 = cue ball, 1..7 solids, 8 black, 9..15 stripes).
const _BALL_COLORS: Array[Color] = [
	Color(0.96, 0.95, 0.92),
	Color(0.95, 0.78, 0.12),
	Color(0.14, 0.36, 0.84),
	Color(0.86, 0.16, 0.16),
	Color(0.46, 0.16, 0.68),
	Color(0.95, 0.44, 0.10),
	Color(0.10, 0.56, 0.24),
	Color(0.54, 0.12, 0.16),
	Color(0.10, 0.10, 0.12),
	Color(0.95, 0.78, 0.12),
	Color(0.14, 0.36, 0.84),
	Color(0.86, 0.16, 0.16),
	Color(0.46, 0.16, 0.68),
	Color(0.95, 0.44, 0.10),
	Color(0.10, 0.56, 0.24),
	Color(0.54, 0.12, 0.16),
]

# ---------------------------------------------------------------------------
# Static Caches
# ---------------------------------------------------------------------------
static var _font_body: Font = null
static var _font_bold: FontVariation = null
static var _font_display_italic: FontVariation = null
static var _font_mono_num: FontVariation = null

static var _icon_cache: Dictionary = {}
static var _slider_tex_cache: Dictionary = {}
static var _shader_street_panel: Shader = null
static var _shader_skew_frame: Shader = null
static var _re_shortcut_hint: RegEx = null
static var _re_leading_glyph: RegEx = null


# ---------------------------------------------------------------------------
# Platform Helper
# ---------------------------------------------------------------------------
static func is_mobile_ui_active() -> bool:
	if GraphicsSettings.is_mobile_platform():
		return true
	var args := PackedStringArray()
	args.append_array(OS.get_cmdline_args())
	args.append_array(OS.get_cmdline_user_args())
	for a in args:
		if a == "--mobile-preview":
			return true
	return false


# ---------------------------------------------------------------------------
# Typography System (Zero APK Bloat, 100% Zero-Tofu via FontVariation)
# ---------------------------------------------------------------------------
static func get_body_font() -> Font:
	if _font_body == null:
		_font_body = UiFont.get_font()
	return _font_body


static func get_bold_font() -> Font:
	if _font_bold == null:
		var fv := FontVariation.new()
		fv.base_font = get_body_font()
		fv.variation_embolden = 0.38
		_font_bold = fv
	return _font_bold


static func get_display_italic_font() -> Font:
	if _font_display_italic == null:
		var fv := FontVariation.new()
		fv.base_font = get_body_font()
		fv.variation_embolden = 0.50
		fv.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(-0.14, 1.0), Vector2.ZERO)
		_font_display_italic = fv
	return _font_display_italic


static func get_mono_num_font() -> Font:
	if _font_mono_num == null:
		var fv := FontVariation.new()
		fv.base_font = get_body_font()
		fv.variation_embolden = 0.32
		fv.spacing_glyph = -1
		fv.spacing_space = -1
		_font_mono_num = fv
	return _font_mono_num


# ---------------------------------------------------------------------------
# Vector Icon Loader & Controls
# ---------------------------------------------------------------------------
static func get_icon(icon_name: String) -> Texture2D:
	if icon_name.is_empty():
		return null
	if _icon_cache.has(icon_name):
		return _icon_cache[icon_name] as Texture2D
	var path := ICON_PATH_FMT % icon_name
	if not ResourceLoader.exists(path):
		return null
	var tex := load(path) as Texture2D
	if tex != null:
		_icon_cache[icon_name] = tex
	return tex


static func make_icon_rect(icon_name: String, size_px: int = 20, tint: Color = TEXT_PRIMARY) -> TextureRect:
	var tr := TextureRect.new()
	tr.texture = get_icon(icon_name)
	tr.custom_minimum_size = Vector2(size_px, size_px)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.modulate = tint
	tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return tr


static func make_icon_button(icon_name: String, label_text: String, style_variant: String = "dark", font_size: int = 15) -> Button:
	var btn := Button.new()
	btn.text = sanitize_mobile_text(label_text)
	style_cta_button(btn, style_variant, font_size)
	var tex := get_icon(icon_name)
	if tex != null:
		btn.icon = tex
		btn.expand_icon = false
		btn.add_theme_constant_override("icon_max_width", maxi(14, int(round(float(font_size) * 1.25))))
		btn.add_theme_constant_override("h_separation", 8 if not btn.text.is_empty() else 0)
	return btn


# ---------------------------------------------------------------------------
# Scheme B Tactile Style Factories (Hard-Edge Shadow + Chamfered Bevel)
# ---------------------------------------------------------------------------
static func make_panel_style(
	bg_color: Color = BG_PANEL,
	border_color: Color = BORDER_STRONG,
	border_width: int = 2,
	top_accent_width: int = 0,
	corner: int = 4,
	shadow_offset: Vector2 = Vector2(4, 4)
) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.set_border_width_all(maxi(0, border_width))
	if top_accent_width > 0:
		sb.border_width_top = top_accent_width
	sb.set_corner_radius_all(maxi(0, corner))
	# corner_detail = 1 produces crisp 45-deg industrial chamfers instead of mushy round pills.
	sb.corner_detail = 1
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 0.75
	if shadow_offset.length_squared() > 0.01:
		sb.shadow_color = SHADOW_HARD
		sb.shadow_size = 1
		sb.shadow_offset = shadow_offset
	else:
		sb.shadow_size = 0
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 10
	sb.content_margin_bottom = 10
	return sb


static func make_skew_tag_style(bg_color: Color = NEON_LIME, border_color: Color = TEXT_DARK) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg_color
	sb.border_color = border_color
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(2)
	sb.corner_detail = 1
	sb.skew = Vector2(0.18, 0.0)
	sb.anti_aliasing = true
	sb.anti_aliasing_size = 0.75
	sb.shadow_color = SHADOW_HARD
	sb.shadow_size = 1
	sb.shadow_offset = Vector2(3, 3)
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


static func style_cta_button(btn: Button, variant: String = "lime", font_size: int = 16) -> void:
	if btn == null:
		return

	var v := variant.to_lower()
	var bg_norm := BG_ELEVATED
	var bg_hover := BG_ELEVATED.lightened(0.10)
	var bg_press := BG_CARD
	var border_norm := BORDER_STRONG
	var border_hover := NEON_LIME
	var fg_norm := TEXT_PRIMARY
	var fg_hover := TEXT_PRIMARY
	var fg_press := TEXT_PRIMARY
	var shadow_off := Vector2(3, 3)
	var use_display_font := false
	var bottom_bevel := 3

	match v:
		"lime":
			bg_norm = NEON_LIME
			bg_hover = Color("E6FF75")
			bg_press = Color("B8DB2B")
			border_norm = Color("F5FFB8")
			border_hover = Color("FFFFFF")
			fg_norm = TEXT_DARK
			fg_hover = TEXT_DARK
			fg_press = TEXT_DARK
			shadow_off = Vector2(4, 4)
			use_display_font = true
		"orange":
			bg_norm = STREET_ORANGE
			bg_hover = Color("FF7345")
			bg_press = Color("D94315")
			border_norm = Color("FFA585")
			border_hover = Color("FFD0BF")
			fg_norm = TEXT_PRIMARY
			fg_hover = TEXT_PRIMARY
			fg_press = TEXT_PRIMARY
			shadow_off = Vector2(4, 4)
			use_display_font = true
		"cyan":
			bg_norm = CYBER_CYAN
			bg_hover = Color("5AF0FF")
			bg_press = Color("0EC2DB")
			border_norm = Color("A8F7FF")
			border_hover = Color("FFFFFF")
			fg_norm = TEXT_DARK
			fg_hover = TEXT_DARK
			fg_press = TEXT_DARK
			shadow_off = Vector2(4, 4)
			use_display_font = true
		"magenta":
			bg_norm = HOT_MAGENTA
			bg_hover = Color("FF669B")
			bg_press = Color("D42463")
			border_norm = Color("FF9EC0")
			border_hover = Color("FFD1E2")
			fg_norm = TEXT_PRIMARY
			fg_hover = TEXT_PRIMARY
			fg_press = TEXT_PRIMARY
			shadow_off = Vector2(4, 4)
			use_display_font = true
		"ghost":
			bg_norm = Color(0.09, 0.11, 0.16, 0.62)
			bg_hover = Color(0.14, 0.17, 0.24, 0.86)
			bg_press = Color(0.07, 0.08, 0.12, 0.92)
			border_norm = Color(0.28, 0.34, 0.46, 0.88)
			border_hover = CYBER_CYAN
			fg_norm = TEXT_SECONDARY
			fg_hover = TEXT_PRIMARY
			fg_press = CYBER_CYAN
			shadow_off = Vector2(2, 2)
			bottom_bevel = 2
		"danger":
			bg_norm = Color("36101B")
			bg_hover = Color("4F1627")
			bg_press = Color("240911")
			border_norm = DANGER_RED
			border_hover = Color("FF7A94")
			fg_norm = Color("FF7A94")
			fg_hover = TEXT_PRIMARY
			fg_press = Color("FF5C7C")
			shadow_off = Vector2(3, 3)
			use_display_font = true
		_:
			# "dark" high-contrast carbon button
			bg_norm = BG_ELEVATED
			bg_hover = Color("262D40")
			bg_press = BG_PANEL
			border_norm = BORDER_STRONG
			border_hover = NEON_LIME
			fg_norm = TEXT_PRIMARY
			fg_hover = NEON_LIME
			fg_press = TEXT_PRIMARY
			shadow_off = Vector2(3, 3)

	var pad_h := maxi(12, int(round(float(font_size) * 0.95)))
	var pad_v := maxi(7, int(round(float(font_size) * 0.50)))

	var sb_norm := make_panel_style(bg_norm, border_norm, 2, 0, 4, shadow_off)
	sb_norm.border_width_bottom = bottom_bevel
	sb_norm.content_margin_left = pad_h
	sb_norm.content_margin_right = pad_h
	sb_norm.content_margin_top = pad_v
	sb_norm.content_margin_bottom = pad_v

	var sb_hover := make_panel_style(bg_hover, border_hover, 2, 0, 4, shadow_off + Vector2(1, 1))
	sb_hover.border_width_bottom = bottom_bevel
	sb_hover.content_margin_left = pad_h
	sb_hover.content_margin_right = pad_h
	sb_hover.content_margin_top = pad_v
	sb_hover.content_margin_bottom = pad_v

	# Pressed state collapses shadow and shifts content downward for crisp tactile click feedback.
	var sb_press := make_panel_style(bg_press, border_hover, 2, 0, 4, Vector2(1, 1))
	sb_press.border_width_bottom = 2
	sb_press.content_margin_left = pad_h + 1
	sb_press.content_margin_right = maxi(4, pad_h - 1)
	sb_press.content_margin_top = pad_v + 2
	sb_press.content_margin_bottom = maxi(3, pad_v - 2)

	var sb_disabled := make_panel_style(Color("131720"), Color("232A3A"), 1, 0, 4, Vector2.ZERO)
	sb_disabled.content_margin_left = pad_h
	sb_disabled.content_margin_right = pad_h
	sb_disabled.content_margin_top = pad_v
	sb_disabled.content_margin_bottom = pad_v

	var sb_focus := StyleBoxEmpty.new()

	btn.add_theme_stylebox_override("normal", sb_norm)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_press)
	btn.add_theme_stylebox_override("disabled", sb_disabled)
	btn.add_theme_stylebox_override("focus", sb_focus)

	var font_res := get_display_italic_font() if use_display_font else get_bold_font()
	btn.add_theme_font_override("font", font_res)
	btn.add_theme_font_size_override("font_size", font_size)

	var fg_disabled := Color("556075")
	btn.add_theme_color_override("font_color", fg_norm)
	btn.add_theme_color_override("font_hover_color", fg_hover)
	btn.add_theme_color_override("font_pressed_color", fg_press)
	btn.add_theme_color_override("font_focus_color", fg_norm)
	btn.add_theme_color_override("font_disabled_color", fg_disabled)

	btn.add_theme_color_override("icon_normal_color", fg_norm)
	btn.add_theme_color_override("icon_hover_color", fg_hover)
	btn.add_theme_color_override("icon_pressed_color", fg_press)
	btn.add_theme_color_override("icon_focus_color", fg_norm)
	btn.add_theme_color_override("icon_disabled_color", fg_disabled)


static func style_tab_button(btn: Button, active: bool, accent: Color = NEON_LIME) -> void:
	if btn == null:
		return

	var sb_norm: StyleBoxFlat
	var sb_hover: StyleBoxFlat
	var sb_press: StyleBoxFlat
	var fg_norm: Color
	var fg_hover: Color

	if active:
		var active_bg := BG_ELEVATED.lerp(accent, 0.14)
		sb_norm = make_panel_style(active_bg, accent, 1, 0, 3, Vector2(2, 2))
		sb_norm.border_width_bottom = 3
		sb_hover = make_panel_style(active_bg.lightened(0.06), accent.lightened(0.18), 1, 0, 3, Vector2(2, 2))
		sb_hover.border_width_bottom = 3
		sb_press = make_panel_style(active_bg.darkened(0.08), accent, 1, 0, 3, Vector2(1, 1))
		sb_press.border_width_bottom = 3
		fg_norm = accent
		fg_hover = TEXT_PRIMARY
	else:
		sb_norm = make_panel_style(BG_CARD, BORDER_SUBTLE, 1, 0, 3, Vector2.ZERO)
		sb_hover = make_panel_style(BG_ELEVATED, BORDER_STRONG, 1, 0, 3, Vector2(1, 1))
		sb_press = make_panel_style(BG_PANEL, accent, 1, 0, 3, Vector2.ZERO)
		fg_norm = TEXT_MUTED
		fg_hover = TEXT_PRIMARY

	for sb in [sb_norm, sb_hover, sb_press]:
		sb.content_margin_left = 12
		sb.content_margin_right = 12
		sb.content_margin_top = 7
		sb.content_margin_bottom = 7

	btn.add_theme_stylebox_override("normal", sb_norm)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_press)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_font_override("font", get_bold_font())
	btn.add_theme_color_override("font_color", fg_norm)
	btn.add_theme_color_override("font_hover_color", fg_hover)
	btn.add_theme_color_override("font_pressed_color", accent)
	btn.add_theme_color_override("font_focus_color", fg_norm)
	btn.add_theme_color_override("icon_normal_color", fg_norm)
	btn.add_theme_color_override("icon_hover_color", fg_hover)
	btn.add_theme_color_override("icon_pressed_color", accent)


static func style_slider(slider: HSlider, accent: Color = CYBER_CYAN) -> void:
	if slider == null:
		return

	var track := StyleBoxFlat.new()
	track.bg_color = BG_VOID
	track.border_color = BORDER_STRONG
	track.set_border_width_all(1)
	track.set_corner_radius_all(2)
	track.corner_detail = 1
	track.content_margin_top = 4
	track.content_margin_bottom = 4

	var fill := StyleBoxFlat.new()
	fill.bg_color = accent
	fill.border_color = accent.lightened(0.30)
	fill.set_border_width_all(1)
	fill.set_corner_radius_all(2)
	fill.corner_detail = 1
	fill.content_margin_top = 4
	fill.content_margin_bottom = 4

	var fill_hi := fill.duplicate() as StyleBoxFlat
	fill_hi.bg_color = accent.lightened(0.16)
	fill_hi.border_color = Color.WHITE

	slider.add_theme_stylebox_override("slider", track)
	slider.add_theme_stylebox_override("grabber_area", fill)
	slider.add_theme_stylebox_override("grabber_area_highlight", fill_hi)
	slider.add_theme_icon_override("grabber", _get_slider_grabber_texture(accent, false, false))
	slider.add_theme_icon_override("grabber_highlight", _get_slider_grabber_texture(accent, true, false))
	slider.add_theme_icon_override("grabber_disabled", _get_slider_grabber_texture(TEXT_MUTED, false, true))
	slider.custom_minimum_size.y = maxf(slider.custom_minimum_size.y, 28.0)


static func _get_slider_grabber_texture(accent: Color, highlighted: bool, disabled: bool) -> ImageTexture:
	var key := "%s_%d_%d" % [accent.to_html(false), 1 if highlighted else 0, 1 if disabled else 0]
	if _slider_tex_cache.has(key):
		return _slider_tex_cache[key] as ImageTexture

	# 22x26 industrial chamfered hexagonal prism grabber with AA edges, bright rim & neon core slit.
	const W := 22
	const H := 26
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var cx := float(W - 1) * 0.5
	var cy := float(H - 1) * 0.5
	var body_col := Color("2A3142") if disabled else (BG_ELEVATED.lightened(0.14) if highlighted else BG_ELEVATED)
	var rim_col := Color("465066") if disabled else (Color.WHITE if highlighted else accent)
	var core_col := Color("465066") if disabled else (accent.lightened(0.30) if highlighted else accent)

	for y in range(H):
		for x in range(W):
			var dx := absf(float(x) - cx)
			var dy := absf(float(y) - cy)
			# Octagonal/chamfered industrial diamond-pill SDF (pixel units).
			var d_rect := maxf(dx - 6.8, dy - 9.2)
			var d_chamfer := (dx + dy) * 0.70710678 - 9.6
			var sdf := maxf(d_rect, d_chamfer)

			# Drop shadow shifted (+1.5, +1.5).
			var sdx := absf(float(x) - (cx + 1.4))
			var sdy := absf(float(y) - (cy + 1.4))
			var s_sdf := maxf(maxf(sdx - 6.8, sdy - 9.2), (sdx + sdy) * 0.70710678 - 9.6)
			var shadow_a := (1.0 - _smoothstep(-0.7, 0.9, s_sdf)) * 0.65

			var col := Color(0.0, 0.0, 0.0, shadow_a)
			var outer_a := 1.0 - _smoothstep(-0.65, 0.65, sdf)
			if outer_a > 0.001:
				var inner_a := 1.0 - _smoothstep(-0.65, 0.65, sdf + 2.0)
				# Subtle vertical metallic gradient on body.
				var shade := clampf(1.0 - (float(y) / float(H)) * 0.28, 0.70, 1.08)
				var fill_c := Color(body_col.r * shade, body_col.g * shade, body_col.b * shade, 1.0)
				var px_c := rim_col.lerp(fill_c, inner_a)

				# Crisp vertical neon center slit.
				var slit_sdf := maxf(dx - 1.35, dy - 4.6)
				var slit_a := (1.0 - _smoothstep(-0.55, 0.55, slit_sdf)) * inner_a
				px_c = px_c.lerp(core_col, slit_a)

				col = Color(
					lerpf(col.r, px_c.r, outer_a),
					lerpf(col.g, px_c.g, outer_a),
					lerpf(col.b, px_c.b, outer_a),
					maxf(col.a, outer_a)
				)
			img.set_pixel(x, y, col)

	var tex := ImageTexture.create_from_image(img)
	_slider_tex_cache[key] = tex
	return tex


static func style_line_edit(le: LineEdit, accent: Color = CYBER_CYAN) -> void:
	if le == null:
		return

	var sb_norm := make_panel_style(BG_VOID, BORDER_STRONG, 2, 0, 4, Vector2.ZERO)
	sb_norm.content_margin_left = 12
	sb_norm.content_margin_right = 12
	sb_norm.content_margin_top = 8
	sb_norm.content_margin_bottom = 8

	var sb_focus := make_panel_style(BG_VOID, accent, 2, 0, 4, Vector2(2, 2))
	sb_focus.content_margin_left = 12
	sb_focus.content_margin_right = 12
	sb_focus.content_margin_top = 8
	sb_focus.content_margin_bottom = 8

	var sb_ro := make_panel_style(BG_CARD, BORDER_SUBTLE, 1, 0, 4, Vector2.ZERO)
	sb_ro.content_margin_left = 12
	sb_ro.content_margin_right = 12
	sb_ro.content_margin_top = 8
	sb_ro.content_margin_bottom = 8

	le.add_theme_stylebox_override("normal", sb_norm)
	le.add_theme_stylebox_override("focus", sb_focus)
	le.add_theme_stylebox_override("read_only", sb_ro)
	le.add_theme_font_override("font", get_bold_font())
	le.add_theme_color_override("font_color", TEXT_PRIMARY)
	le.add_theme_color_override("font_placeholder_color", TEXT_MUTED)
	le.add_theme_color_override("font_uneditable_color", TEXT_SECONDARY)
	le.add_theme_color_override("caret_color", accent)
	le.add_theme_color_override("selection_color", Color(accent.r, accent.g, accent.b, 0.35))


static func style_scroll_container(sc: ScrollContainer, accent: Color = NEON_LIME) -> void:
	if sc == null:
		return

	var track := StyleBoxFlat.new()
	track.bg_color = Color(BG_VOID.r, BG_VOID.g, BG_VOID.b, 0.72)
	track.set_corner_radius_all(2)
	track.corner_detail = 1
	track.content_margin_left = 2
	track.content_margin_right = 2
	track.content_margin_top = 2
	track.content_margin_bottom = 2

	var grab := StyleBoxFlat.new()
	grab.bg_color = BORDER_STRONG
	grab.set_corner_radius_all(2)
	grab.corner_detail = 1

	var grab_hi := StyleBoxFlat.new()
	grab_hi.bg_color = accent
	grab_hi.set_corner_radius_all(2)
	grab_hi.corner_detail = 1

	var grab_press := StyleBoxFlat.new()
	grab_press.bg_color = accent.lightened(0.20)
	grab_press.set_corner_radius_all(2)
	grab_press.corner_detail = 1

	for bar in [sc.get_v_scroll_bar(), sc.get_h_scroll_bar()]:
		if bar == null:
			continue
		bar.add_theme_stylebox_override("scroll", track)
		bar.add_theme_stylebox_override("scroll_focus", track)
		bar.add_theme_stylebox_override("grabber", grab)
		bar.add_theme_stylebox_override("grabber_highlight", grab_hi)
		bar.add_theme_stylebox_override("grabber_pressed", grab_press)


# ---------------------------------------------------------------------------
# Composite Scheme B Widgets (Stat Energy Gauge & Badge Pill)
# ---------------------------------------------------------------------------
static func make_stat_bar(label_text: String, value: int, max_val: int = 5, fill_color: Color = NEON_LIME) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_CENTER

	var safe_max := maxi(1, max_val)
	var clamped_val := clampi(value, 0, safe_max)

	var lbl := Label.new()
	lbl.text = sanitize_mobile_text(label_text)
	lbl.custom_minimum_size = Vector2(46, 0)
	lbl.add_theme_font_override("font", get_bold_font())
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", TEXT_SECONDARY)
	row.add_child(lbl)

	var seg_count := safe_max if safe_max <= 10 else 10
	var filled_segs := clamped_val if safe_max <= 10 else int(round(float(clamped_val) / float(safe_max) * float(seg_count)))

	var bar_box := HBoxContainer.new()
	bar_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_box.add_theme_constant_override("separation", 3)
	bar_box.custom_minimum_size = Vector2(64, 11)
	row.add_child(bar_box)

	var sb_on := StyleBoxFlat.new()
	sb_on.bg_color = fill_color
	sb_on.border_color = fill_color.lightened(0.35)
	sb_on.border_width_top = 1
	sb_on.set_corner_radius_all(1)
	sb_on.corner_detail = 1
	sb_on.skew = Vector2(0.18, 0.0)

	var sb_off := StyleBoxFlat.new()
	sb_off.bg_color = BG_VOID
	sb_off.border_color = BORDER_SUBTLE
	sb_off.set_border_width_all(1)
	sb_off.set_corner_radius_all(1)
	sb_off.corner_detail = 1
	sb_off.skew = Vector2(0.18, 0.0)

	for i in range(seg_count):
		var seg := Panel.new()
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.size_flags_vertical = Control.SIZE_EXPAND_FILL
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		seg.add_theme_stylebox_override("panel", sb_on if i < filled_segs else sb_off)
		bar_box.add_child(seg)

	var num_lbl := Label.new()
	num_lbl.text = ("%d/%d" % [clamped_val, safe_max]) if safe_max <= 10 else str(clamped_val)
	num_lbl.custom_minimum_size = Vector2(30, 0)
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	num_lbl.add_theme_font_override("font", get_mono_num_font())
	num_lbl.add_theme_font_size_override("font_size", 12)
	num_lbl.add_theme_color_override("font_color", fill_color)
	row.add_child(num_lbl)

	return row


static func make_badge_pill(text: String, bg: Color = NEON_LIME, fg: Color = TEXT_DARK, icon_name: String = "") -> PanelContainer:
	var pc := PanelContainer.new()
	pc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var border_col := bg.lightened(0.28) if bg.get_luminance() < 0.45 else TEXT_DARK
	pc.add_theme_stylebox_override("panel", make_skew_tag_style(bg, border_col))

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 5)
	hb.alignment = BoxContainer.ALIGNMENT_CENTER
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(hb)

	if not icon_name.is_empty():
		var tex := get_icon(icon_name)
		if tex != null:
			hb.add_child(make_icon_rect(icon_name, 13, fg))

	var lbl := Label.new()
	lbl.text = sanitize_mobile_text(text)
	lbl.add_theme_font_override("font", get_bold_font())
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", fg)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(lbl)

	return pc


# ---------------------------------------------------------------------------
# Mobile Text Sanitizer (Strips Desktop Key Hints & Legacy Bullet Prefixes)
# ---------------------------------------------------------------------------
static func sanitize_mobile_text(raw: String) -> String:
	if raw.is_empty():
		return ""
	if _re_shortcut_hint == null:
		_re_shortcut_hint = RegEx.new()
		_re_shortcut_hint.compile(
			"\\s*[\\(（\\[]\\s*(?:ESC|Esc|F1[0-2]|F[1-9]|SPACE|Space|TAB|Tab|ENTER|Enter|WASD|[A-Z])\\s*[\\)）\\]]"
		)
	if _re_leading_glyph == null:
		_re_leading_glyph = RegEx.new()
		_re_leading_glyph.compile("^[\\s◆●◉◎▶★☆·]+\\s*")

	var out := _re_shortcut_hint.sub(raw, "", true)
	out = _re_leading_glyph.sub(out, "", false)
	while out.find("  ") != -1:
		out = out.replace("  ", " ")
	return out.strip_edges()


# ---------------------------------------------------------------------------
# High-Legibility 3D Mini Billiard Ball Canvas Renderer (12px~18px+ crisp)
# ---------------------------------------------------------------------------
static func make_billiard_ball_draw(
	canvas: CanvasItem,
	center: Vector2,
	radius: float,
	ball_num: int,
	potted: bool = false
) -> void:
	if canvas == null or radius <= 0.5:
		return

	var base_col := _BALL_COLORS[ball_num] if (ball_num >= 0 and ball_num < _BALL_COLORS.size()) else Color(0.85, 0.88, 0.92)
	var is_stripe := (ball_num >= 9 and ball_num <= 15)
	var alpha := 0.30 if potted else 1.0

	# 1. Grounded offset drop shadow.
	if not potted:
		canvas.draw_circle(center + Vector2(radius * 0.14, radius * 0.22), radius * 1.02, Color(0.0, 0.0, 0.0, 0.55))
	else:
		# Recessed socket outline for already-potted balls.
		canvas.draw_circle(center, radius, Color(0.05, 0.06, 0.09, 0.65))

	# 2. Sphere base body + mathematically circle-clipped equatorial stripe band.
	if is_stripe:
		var ivory := Color(0.96, 0.95, 0.92, alpha)
		canvas.draw_circle(center, radius, ivory)
		var band_pts := _build_circle_band_polygon(center, radius * 0.985, radius * 0.48)
		if band_pts.size() >= 3:
			canvas.draw_colored_polygon(band_pts, Color(base_col.r, base_col.g, base_col.b, alpha))
	else:
		canvas.draw_circle(center, radius, Color(base_col.r, base_col.g, base_col.b, alpha))

	# 3. 3D spherical lower-right shading & soft upper-left bounce light.
	canvas.draw_arc(
		center + Vector2(radius * 0.06, radius * 0.06),
		radius * 0.78,
		0.15 * PI,
		0.90 * PI,
		14,
		Color(0.0, 0.0, 0.0, 0.28 * alpha),
		maxf(1.2, radius * 0.28),
		true
	)

	# 4. Number disc & crisp ball number (or Pro-Cup red dot for cue ball).
	if ball_num > 0:
		var disc_r := radius * 0.52
		canvas.draw_circle(center, disc_r, Color(0.98, 0.98, 0.96, alpha))
		if radius >= 6.0:
			var font := get_bold_font()
			var num_s := str(ball_num)
			var nfs := maxi(8, int(round(radius * (0.86 if ball_num < 10 else 0.70))))
			var nsz := font.get_string_size(num_s, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs)
			var baseline_y := center.y + nsz.y * 0.30
			canvas.draw_string(
				font,
				Vector2(center.x - nsz.x * 0.5, baseline_y),
				num_s,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				nfs,
				Color(0.06, 0.06, 0.08, alpha)
			)
	else:
		canvas.draw_circle(center + Vector2(radius * 0.24, radius * 0.12), radius * 0.19, Color(0.86, 0.16, 0.16, alpha))

	# 5. Crisp upper-left resin specular highlight (drawn over color, offset from center disc).
	canvas.draw_circle(center + Vector2(-radius * 0.34, -radius * 0.36), radius * 0.22, Color(1.0, 1.0, 1.0, 0.62 * alpha))
	canvas.draw_circle(center + Vector2(-radius * 0.42, -radius * 0.44), radius * 0.09, Color(1.0, 1.0, 1.0, 0.85 * alpha))

	# 6. Razor-sharp rim contour so light balls pop cleanly on dark cards.
	var rim_col := Color(0.45, 0.52, 0.64, 0.45) if potted else Color(0.03, 0.04, 0.06, 0.85)
	canvas.draw_arc(center, radius, 0.0, TAU, 24, rim_col, maxf(1.0, radius * 0.11), true)


static func _build_circle_band_polygon(center: Vector2, r: float, half_band_h: float) -> PackedVector2Array:
	var h := clampf(half_band_h, 0.1, r * 0.96)
	var half_angle := asin(clampf(h / r, -1.0, 1.0))
	var pts := PackedVector2Array()
	const STEPS := 8
	# Right circular arc from -half_angle to +half_angle.
	for i in range(STEPS + 1):
		var a := lerpf(-half_angle, half_angle, float(i) / float(STEPS))
		pts.append(center + Vector2(cos(a) * r, sin(a) * r))
	# Left circular arc from PI - half_angle to PI + half_angle.
	for i in range(STEPS + 1):
		var a := lerpf(PI - half_angle, PI + half_angle, float(i) / float(STEPS))
		pts.append(center + Vector2(cos(a) * r, sin(a) * r))
	return pts


# ---------------------------------------------------------------------------
# Lightweight 60 FPS Mobile Shader Material Factories
# ---------------------------------------------------------------------------
static func create_street_panel_material(
	accent: Color = NEON_LIME,
	stripe_alpha: float = 0.045,
	dot_alpha: float = 0.038,
	sheen_strength: float = 0.16,
	sheen_speed: float = 0.22,
	top_glow_strength: float = 0.08
) -> ShaderMaterial:
	if _shader_street_panel == null and ResourceLoader.exists(SHADER_STREET_PANEL_PATH):
		_shader_street_panel = load(SHADER_STREET_PANEL_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _shader_street_panel
	mat.set_shader_parameter("sheen_color", Color(accent.r, accent.g, accent.b, 1.0))
	mat.set_shader_parameter("sheen_strength", clampf(sheen_strength, 0.0, 0.8))
	mat.set_shader_parameter("sheen_speed", maxf(0.0, sheen_speed))
	mat.set_shader_parameter("stripe_alpha", clampf(stripe_alpha, 0.0, 0.25))
	mat.set_shader_parameter("dot_alpha", clampf(dot_alpha, 0.0, 0.25))
	mat.set_shader_parameter("top_glow_color", Color(accent.r, accent.g, accent.b, 1.0))
	mat.set_shader_parameter("top_glow_strength", clampf(top_glow_strength, 0.0, 0.45))
	return mat


static func create_skew_material(
	skew_x: float = 0.14,
	border_px: float = 2.0,
	border_color: Color = NEON_LIME,
	accent_top_color: Color = Color(0.851, 1.0, 0.247, 0.0),
	accent_top_px: float = 3.0
) -> ShaderMaterial:
	if _shader_skew_frame == null and ResourceLoader.exists(SHADER_SKEW_FRAME_PATH):
		_shader_skew_frame = load(SHADER_SKEW_FRAME_PATH) as Shader
	var mat := ShaderMaterial.new()
	mat.shader = _shader_skew_frame
	mat.set_shader_parameter("skew_x", clampf(skew_x, -0.35, 0.35))
	mat.set_shader_parameter("border_px", maxf(0.0, border_px))
	mat.set_shader_parameter("border_color", border_color)
	mat.set_shader_parameter("accent_top_color", accent_top_color)
	mat.set_shader_parameter("accent_top_px", maxf(0.0, accent_top_px))
	return mat


static func _smoothstep(edge0: float, edge1: float, x: float) -> float:
	if is_equal_approx(edge0, edge1):
		return 0.0 if x < edge0 else 1.0
	var t := clampf((x - edge0) / (edge1 - edge0), 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)
