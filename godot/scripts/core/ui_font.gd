class_name UiFont
extends RefCounted

## Centralized zero-tofu CJK + Latin + Punctuation + Symbol UI font provider.
## Uses bundled SIL OFL 1.1 NotoSansSC-Medium.otf (30,890 glyphs) so ASCII runs
## like "(CIT)" and adjacent Chinese fullwidth punctuation "（）「」【】" always
## shape inside one unified FontFile — preventing Android/HyperOS [FF09] tofu boxes.

const PRIMARY_FONT_PATH := "res://assets/fonts/NotoSansSC-Medium.otf"

static var _cached_font: Font = null
static var _cached_font_file: FontFile = null


static func get_font() -> Font:
	if _cached_font != null:
		return _cached_font

	if ResourceLoader.exists(PRIMARY_FONT_PATH):
		var ff := load(PRIMARY_FONT_PATH) as FontFile
		if ff != null:
			ff.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
			ff.generate_mipmaps = false
			ff.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_AUTO
			_cached_font_file = ff
			_cached_font = ff
			return _cached_font

	# Headless or missing-asset safety fallback.
	var sys := SystemFont.new()
	sys.font_names = PackedStringArray([
		"Noto Sans CJK SC",
		"Noto Sans SC",
		"PingFang SC",
		"Hiragino Sans GB",
		"MiSans",
		"Microsoft YaHei",
		"Droid Sans Fallback",
	])
	_cached_font = sys
	return _cached_font


static func get_font_file() -> FontFile:
	get_font()
	return _cached_font_file


static func has_char(codepoint: int) -> bool:
	var f := get_font()
	if f == null:
		return false
	return f.has_char(codepoint)


static func find_missing_chars(text: String) -> PackedInt32Array:
	var missing := PackedInt32Array()
	var seen := {}
	var f := get_font()
	if f == null:
		return missing
	for i in range(text.length()):
		var cp := text.unicode_at(i)
		if cp < 0x20:
			continue
		if seen.has(cp):
			continue
		seen[cp] = true
		if not f.has_char(cp):
			missing.append(cp)
	return missing
