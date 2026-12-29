class_name ShotCalloutHud
extends CanvasLayer

## Forza-Horizon-style Billiard Skill Chain & Shot Callout Overlay.
## Displays rolling skill score, radial multiplier ring (x1.0 -> x3.0),
## custom-drawn miniature Aramith billiard ball badge, skewed neon ribbon callout,
## and staggered multi-pot cascade chips (100% mouse/touch pass-through, zero-tofu UiFont).

signal callout_activated(callout: Dictionary, streak: int, hot_tier: int)

const MAX_HISTORY_CHIPS := 3
const CALLOUT_STAGGER_SEC := 0.62
const HOLD_DURATION_SEC := 3.4
const FADE_DURATION_SEC := 0.65

var _ui_font: Font = null
var _canvas: Control = null

var _streak_count: int = 0
var _chain_score: int = 0
var _display_score: float = 0.0
var _multiplier: float = 1.0
var _score_kick: float = 0.0
var _ring_progress: float = 0.0
var _target_ring_progress: float = 0.0

var _pending_queue: Array[Dictionary] = []
var _stagger_timer: float = 0.0

var _active_callout: Dictionary = {}
var _active_age: float = 0.0
var _active_alpha: float = 0.0
var _hold_timer: float = 0.0
var _history_chips: Array[Dictionary] = [] # [{callout, age, alpha}]
var _total_callouts_shown: int = 0
var _hot_pulse_t: float = 0.0


class _ForzaCanvas extends Control:
	var owner_hud: ShotCalloutHud = null

	func _draw() -> void:
		if owner_hud != null:
			owner_hud._draw_overlay(self)


func _init() -> void:
	layer = 8


func _ready() -> void:
	_ui_font = UiFont.get_font()
	_canvas = _ForzaCanvas.new()
	(_canvas as _ForzaCanvas).owner_hud = self
	_canvas.name = "ShotCalloutCanvas"
	_canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_canvas)


func reset_chain() -> void:
	_streak_count = 0
	_chain_score = 0
	_display_score = 0.0
	_multiplier = 1.0
	_ring_progress = 0.0
	_target_ring_progress = 0.0
	_pending_queue.clear()
	_stagger_timer = 0.0
	_active_callout = {}
	_active_alpha = 0.0
	_hold_timer = 0.0
	_history_chips.clear()
	if _canvas != null:
		_canvas.queue_redraw()
	callout_activated.emit(_active_callout.duplicate(true), _streak_count, get_hot_tier())


func break_streak_silently() -> void:
	# Called when a shot ends with zero pots (miss) — keeps any visible banner fading naturally,
	# resets streak multiplier cleanly for the next shot.
	_streak_count = 0
	_chain_score = 0
	_multiplier = 1.0
	_target_ring_progress = 0.0


func push_callout(callout: Dictionary) -> void:
	if callout.is_empty():
		return
	var entry := callout.duplicate(true)
	if _active_callout.is_empty() or _stagger_timer <= 0.0:
		_activate_callout(entry)
	else:
		_pending_queue.append(entry)


func get_streak_count() -> int:
	return _streak_count


func get_projected_streak_count() -> int:
	var projected := _streak_count
	for pending in _pending_queue:
		if bool(pending.get("is_scratch", false)):
			projected = 0
		else:
			projected += 1
	return projected


func get_chain_score() -> int:
	return _chain_score


func get_multiplier() -> float:
	return _multiplier


static func compute_hot_tier(streak: int) -> int:
	if streak >= 5:
		return 3
	elif streak >= 3:
		return 2
	elif streak == 2:
		return 1
	return 0


func get_hot_tier() -> int:
	return compute_hot_tier(_streak_count)


static func _is_scheme_b() -> bool:
	return MobileUiTheme.is_mobile_ui_active()


static func get_hot_tier_label(tier: int, streak: int) -> String:
	var is_mob := _is_scheme_b()
	match tier:
		1:
			return ("手感升温 · %d连杆" % streak) if is_mob else ("◆ 手感升温 · %d连杆" % streak)
		2:
			return "手感火热 · 火球模式" if is_mob else "★ 手感火热 · 火球模式"
		3:
			return "蓝焰无双 · 无人能挡" if is_mob else "★ 蓝焰无双 · 无人能挡"
	return ""


static func get_hot_tier_color(tier: int) -> Color:
	if _is_scheme_b():
		match tier:
			1:
				return MobileUiTheme.NEON_LIME
			2:
				return MobileUiTheme.STREET_ORANGE
			3:
				return MobileUiTheme.CYBER_CYAN
		return MobileUiTheme.NEON_LIME
	match tier:
		1:
			return Color(1.0, 0.78, 0.22)
		2:
			return Color(1.0, 0.42, 0.10)
		3:
			return Color(0.32, 0.88, 1.0)
	return Color(0.14, 0.90, 0.68)


static func _map_scheme_b_accent(accent: Color, is_scratch: bool) -> Color:
	if is_scratch:
		return MobileUiTheme.HOT_MAGENTA
	if accent.g > 0.78 and accent.r < 0.45 and accent.b < 0.80:
		return MobileUiTheme.NEON_LIME
	if accent.b > 0.82 and accent.r < 0.55:
		return MobileUiTheme.CYBER_CYAN
	if accent.r > 0.82 and accent.b > 0.55:
		return MobileUiTheme.HOT_MAGENTA
	if accent.r > 0.82:
		return MobileUiTheme.STREET_ORANGE
	return MobileUiTheme.NEON_LIME


func get_total_callouts_shown() -> int:
	return _total_callouts_shown


func get_active_callout() -> Dictionary:
	return _active_callout.duplicate(true)


func get_pending_count() -> int:
	return _pending_queue.size()


func _activate_callout(entry: Dictionary) -> void:
	# Move previous active callout into subtle descending history cascade!
	if not _active_callout.is_empty() and _active_alpha > 0.15 and not bool(_active_callout.get("is_scratch", false)):
		_history_chips.push_front({
			"callout": _active_callout.duplicate(true),
			"age": 0.0,
		})
		while _history_chips.size() > MAX_HISTORY_CHIPS:
			_history_chips.pop_back()

	_active_callout = entry
	_active_age = 0.0
	_active_alpha = 1.0
	_hold_timer = HOLD_DURATION_SEC
	_stagger_timer = CALLOUT_STAGGER_SEC
	_total_callouts_shown += 1

	var is_scratch := bool(entry.get("is_scratch", false))
	if is_scratch:
		_streak_count = 0
		_chain_score = 0
		_display_score = 0.0
		_multiplier = 1.0
		_target_ring_progress = 0.0
		_ring_progress = 0.0
		_history_chips.clear()
		_score_kick = 1.0
	else:
		_streak_count += 1
		_multiplier = ShotCalloutClassifier.compute_multiplier(_streak_count)
		var base_pts := int(entry.get("points", 300))
		var awarded := int(round(float(base_pts) * _multiplier))
		entry["awarded_points"] = awarded
		_active_callout["awarded_points"] = awarded
		_chain_score += awarded
		_score_kick = 1.0
		_target_ring_progress = clampf(float(_streak_count) / 6.0, 0.18, 1.0)

	if _canvas != null:
		_canvas.queue_redraw()
	callout_activated.emit(_active_callout.duplicate(true), _streak_count, get_hot_tier())


func _process(delta: float) -> void:
	var dt := clampf(delta, 0.0001, 0.1)
	var needs_redraw := false

	if _streak_count >= 2:
		_hot_pulse_t += dt
		needs_redraw = true

	if _stagger_timer > 0.0:
		_stagger_timer = maxf(0.0, _stagger_timer - dt)
		if _stagger_timer <= 0.0 and not _pending_queue.is_empty():
			var next_entry: Dictionary = _pending_queue.pop_front()
			_activate_callout(next_entry)
			needs_redraw = true

	if not _active_callout.is_empty():
		_active_age += dt
		_hold_timer -= dt
		if _hold_timer <= 0.0:
			var over := -_hold_timer
			_active_alpha = clampf(1.0 - over / FADE_DURATION_SEC, 0.0, 1.0)
			if _active_alpha <= 0.001:
				_active_callout = {}
				_history_chips.clear()
		else:
			_active_alpha = 1.0
		needs_redraw = true

	if absf(_display_score - float(_chain_score)) > 0.5:
		_display_score = lerpf(_display_score, float(_chain_score), 1.0 - exp(-10.0 * dt))
		if absf(_display_score - float(_chain_score)) <= 1.0:
			_display_score = float(_chain_score)
		needs_redraw = true

	if _score_kick > 0.001:
		_score_kick = maxf(0.0, _score_kick - dt * 3.8)
		needs_redraw = true

	if absf(_ring_progress - _target_ring_progress) > 0.002:
		_ring_progress = lerpf(_ring_progress, _target_ring_progress, 1.0 - exp(-7.5 * dt))
		needs_redraw = true

	if not _history_chips.is_empty():
		var kept: Array[Dictionary] = []
		for chip in _history_chips:
			chip["age"] = float(chip["age"]) + dt
			if float(chip["age"]) < 2.6:
				kept.append(chip)
		_history_chips = kept
		needs_redraw = true

	if needs_redraw and _canvas != null:
		_canvas.queue_redraw()


func _draw_overlay(c: Control) -> void:
	if _ui_font == null:
		return

	var sz := c.size
	if sz.x < 100.0 or sz.y < 100.0:
		return

	var is_mob := _is_scheme_b()
	var disp_font: Font = MobileUiTheme.get_display_italic_font() if is_mob else _ui_font
	var bold_font: Font = MobileUiTheme.get_bold_font() if is_mob else _ui_font

	var is_compact := (sz.y < 800.0)
	var sc := 0.88 if is_compact else 1.02
	var cx := sz.x * 0.5
	var hot_tier := get_hot_tier()

	# When the main Forza banner has faded out but player is on a Hot-Hand streak (>=2),
	# show a sleek compact persistent combo status pill cleanly below the scoreboard.
	if _active_callout.is_empty() or _active_alpha <= 0.01:
		if hot_tier >= 1 and _chain_score > 0:
			var pill_y := clampf(sz.y * 0.132, 92.0, 114.0) if is_mob else clampf(sz.y * 0.068, 44.0, 90.0)
			_draw_persistent_hot_pill(c, cx, pill_y, sc, hot_tier)
		return

	var base_y := clampf(sz.y * 0.132, 92.0, 116.0) if is_mob else clampf(sz.y * 0.072, 46.0, 96.0)
	var a := _active_alpha

	var is_scratch := bool(_active_callout.get("is_scratch", false))
	var raw_accent: Color = _active_callout.get("accent", Color(0.14, 0.90, 0.68))
	var accent: Color = _map_scheme_b_accent(raw_accent, is_scratch) if is_mob else raw_accent

	# Spring pop-in scale & slide offset (0.0s -> 0.24s punchy overshoot!)
	var t_pop := clampf(_active_age / 0.24, 0.0, 1.0)
	var pop_scale := 1.0
	if t_pop < 0.65:
		var u := t_pop / 0.65
		pop_scale = lerpf(0.74, 1.07, 1.0 - pow(1.0 - u, 3.0))
	else:
		var u := (t_pop - 0.65) / 0.35
		pop_scale = lerpf(1.07, 1.0, u * u * (3.0 - 2.0 * u))
	var slide_y := lerpf(-16.0, 0.0, 1.0 - pow(1.0 - t_pop, 3.0))
	var y_top := base_y + slide_y

	# ------------------------------------------------------------------
	# 1. Forza-Horizon Style Rolling Score + Radial Multiplier Ring + Hot-Hand Badge (top row)
	# ------------------------------------------------------------------
	if not is_scratch and _chain_score > 0:
		var score_str := _format_comma_int(int(round(_display_score)))
		var score_fs := int(round((38.0 + _score_kick * 5.0) * sc))
		var mult_str := "×%.1f" % _multiplier
		var mult_fs := int(round(17.5 * sc))
		var score_sz := disp_font.get_string_size(score_str, HORIZONTAL_ALIGNMENT_LEFT, -1, score_fs)
		var ring_r := 25.5 * sc
		var gap := 16.0 * sc

		var hot_txt := get_hot_tier_label(hot_tier, _streak_count)
		var hot_fs := int(round(14.5 * sc))
		var hot_w := 0.0
		var hot_gap := 0.0
		var hot_sz := Vector2.ZERO
		var hot_ic_extra := (18.0 * sc) if is_mob else 0.0
		if hot_tier >= 1 and not hot_txt.is_empty():
			hot_sz = bold_font.get_string_size(hot_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, hot_fs)
			hot_w = hot_sz.x + 26.0 * sc + hot_ic_extra
			hot_gap = 14.0 * sc

		var total_w := score_sz.x + gap + ring_r * 2.0 + hot_gap + hot_w
		var score_x := cx - total_w * 0.5
		var score_y := y_top + 24.0 * sc

		# Hard comic black drop shadow behind score digits.
		var sh_off := 3.0 if is_mob else 2.0
		c.draw_string(disp_font, Vector2(score_x + sh_off, score_y + sh_off), score_str, HORIZONTAL_ALIGNMENT_LEFT, -1, score_fs, Color(0.0, 0.0, 0.0, (0.85 if is_mob else 0.58) * a))
		var score_col := MobileUiTheme.NEON_LIME if is_mob else Color(0.99, 1.0, 1.0)
		c.draw_string(disp_font, Vector2(score_x, score_y), score_str, HORIZONTAL_ALIGNMENT_LEFT, -1, score_fs, Color(score_col.r, score_col.g, score_col.b, a))

		# Glowing circular multiplier progress ring (heats up with Hot-Hand tier!).
		var ring_col := get_hot_tier_color(hot_tier) if hot_tier >= 1 else accent
		var ring_center := Vector2(score_x + score_sz.x + gap + ring_r, score_y - 13.0 * sc)
		if is_mob:
			c.draw_circle(ring_center + Vector2(3.0, 3.0), ring_r, Color(0.0, 0.0, 0.0, 0.72 * a))
		c.draw_circle(ring_center, ring_r, Color(0.06, 0.07, 0.11, (0.92 if is_mob else 0.66) * a))
		c.draw_arc(ring_center, ring_r, 0.0, TAU, 36, Color(1.0, 1.0, 1.0, 0.20 * a), 3.2 * sc, true)
		var arc_end := -PI * 0.5 + TAU * clampf(_ring_progress, 0.12, 1.0)
		c.draw_arc(ring_center, ring_r, -PI * 0.5, arc_end, 40, Color(ring_col.r, ring_col.g, ring_col.b, 0.98 * a), 4.2 * sc, true)

		var m_sz := disp_font.get_string_size(mult_str, HORIZONTAL_ALIGNMENT_LEFT, -1, mult_fs)
		c.draw_string(
			disp_font,
			Vector2(ring_center.x - m_sz.x * 0.5, ring_center.y + m_sz.y * 0.30),
			mult_str,
			HORIZONTAL_ALIGNMENT_LEFT,
			-1,
			mult_fs,
			Color(0.99, 1.0, 1.0, a)
		)

		# Inline skewed Hot-Hand Fireball badge beside multiplier ring!
		if hot_tier >= 1 and hot_w > 0.0:
			var h_col := get_hot_tier_color(hot_tier)
			var h_pulse := 0.88 + 0.12 * sin(_hot_pulse_t * 7.5)
			var hx := ring_center.x + ring_r + hot_gap
			var hh := 26.0 * sc
			var hy := ring_center.y - hh * 0.5
			var h_skew := 8.0 * sc
			if is_mob:
				c.draw_colored_polygon(_make_skew_quad(hx + 3.0, hy + 3.0, hot_w, hh, h_skew), Color(0.0, 0.0, 0.0, 0.84 * a))
			else:
				var h_glow := _make_skew_quad(hx - 2.0, hy - 2.0, hot_w + 4.0, hh + 4.0, h_skew)
				c.draw_colored_polygon(h_glow, Color(h_col.r, h_col.g, h_col.b, 0.32 * h_pulse * a))
			var h_bg := _make_skew_quad(hx, hy, hot_w, hh, h_skew)
			c.draw_colored_polygon(h_bg, Color(0.067, 0.078, 0.110, 0.95 * a))
			var h_bar := _make_skew_quad(hx, hy, 5.5 * sc, hh, h_skew)
			c.draw_colored_polygon(h_bar, Color(h_col.r, h_col.g, h_col.b, 0.98 * a))
			var text_off_x := 14.0 * sc
			if is_mob:
				var ic_tex := MobileUiTheme.get_icon("flame" if hot_tier >= 2 else "bolt")
				if ic_tex != null:
					var ic_sz := 14.0 * sc
					c.draw_texture_rect(ic_tex, Rect2(hx + 12.0 * sc, hy + (hh - ic_sz) * 0.5, ic_sz, ic_sz), false, Color(h_col.r, h_col.g, h_col.b, a))
				text_off_x = 30.0 * sc
			c.draw_string(
				bold_font,
				Vector2(hx + text_off_x, hy + hh * 0.5 + hot_sz.y * 0.30),
				hot_txt,
				HORIZONTAL_ALIGNMENT_LEFT,
				-1,
				hot_fs,
				Color(h_col.r, h_col.g, h_col.b, a)
			)

	# ------------------------------------------------------------------
	# 2. Skewed Forza Skill Ribbon + Miniature Ball Badge + "+500" Score Wing
	# ------------------------------------------------------------------
	var ball_id := int(_active_callout.get("ball_id", 0))
	var ball_lbl := str(_active_callout.get("ball_label", ""))
	var title_txt := str(_active_callout.get("title", ""))
	if is_mob:
		title_txt = MobileUiTheme.sanitize_mobile_text(title_txt)
		ball_lbl = MobileUiTheme.sanitize_mobile_text(ball_lbl)
	var main_txt := ("%s · %s" % [title_txt, ball_lbl]) if not is_scratch else title_txt
	var pts := int(_active_callout.get("points", 0))
	var pts_txt := ("+%d" % pts) if (pts > 0 and not is_scratch) else "连杆清零"

	var ribbon_h := 38.0 * sc * pop_scale
	var skew := 13.0 * sc
	var title_fs := int(round(19.5 * sc * pop_scale))
	var pts_fs := int(round(16.5 * sc * pop_scale))
	var title_sz := disp_font.get_string_size(main_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, title_fs)
	var pts_sz := disp_font.get_string_size(pts_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, pts_fs)

	var ball_r := 14.0 * sc * pop_scale
	var left_pad := 18.0 * sc + ball_r * 2.0 + 10.0 * sc
	var main_w := left_pad + title_sz.x + 20.0 * sc
	var wing_w := pts_sz.x + 26.0 * sc
	var full_w := main_w + wing_w
	var rx := cx - full_w * 0.5
	var ry := y_top + (42.0 if (not is_scratch and _chain_score > 0) else 10.0) * sc

	# Hard comic drop shadow behind skewed ribbon.
	var shadow_poly := _make_skew_quad(rx + (5.0 if is_mob else 3.0), ry + (5.0 if is_mob else 4.0), full_w, ribbon_h, skew)
	c.draw_colored_polygon(shadow_poly, Color(0.0, 0.0, 0.0, (0.86 if is_mob else 0.45) * a))

	# Main vibrant Forza / Scheme B parallelogram ribbon.
	var main_poly := _make_skew_quad(rx, ry, main_w, ribbon_h, skew)
	c.draw_colored_polygon(main_poly, Color(accent.r, accent.g, accent.b, (0.98 if is_mob else 0.94) * a))

	# Subtle animated white shimmer sweep across the ribbon during first 0.55s!
	if _active_age < 0.58:
		var sh_t := _active_age / 0.58
		var sh_x := lerpf(rx, rx + main_w - 36.0 * sc, sh_t)
		var sh_poly := _make_skew_quad(sh_x, ry, 36.0 * sc, ribbon_h, skew)
		c.draw_colored_polygon(sh_poly, Color(1.0, 1.0, 1.0, 0.28 * (1.0 - sh_t) * a))

	# Right dark-carbon score wing ("+500").
	var wing_poly := _make_skew_quad(rx + main_w, ry, wing_w, ribbon_h, skew)
	c.draw_colored_polygon(wing_poly, Color(0.067, 0.078, 0.110, (0.96 if is_mob else 0.90) * a))

	if is_mob:
		# Crisp razor top-edge neon border highlight across whole ribbon.
		c.draw_line(
			Vector2(rx + skew, ry),
			Vector2(rx + full_w + skew, ry),
			Color(1.0, 1.0, 1.0, 0.72 * a),
			1.6,
			true
		)

	# Draw miniature authentic billiard ball inside left end of ribbon!
	var ball_center := Vector2(rx + 18.0 * sc + ball_r, ry + ribbon_h * 0.5)
	if is_mob and a > 0.92:
		MobileUiTheme.make_billiard_ball_draw(c, ball_center, ball_r, ball_id, false)
	else:
		_draw_mini_ball(c, ball_center, ball_r, ball_id, a)

	# Ribbon text (high-contrast crisp dark ink on bright lime/cyan, white on orange/magenta).
	var lum := accent.r * 0.299 + accent.g * 0.587 + accent.b * 0.114
	var txt_col := Color(0.035, 0.04, 0.055, a) if lum > 0.56 else Color(0.99, 1.0, 1.0, a)
	var text_y := ry + ribbon_h * 0.5 + title_sz.y * 0.30
	c.draw_string(disp_font, Vector2(rx + left_pad, text_y), main_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, title_fs, txt_col)

	var pts_col := (MobileUiTheme.NEON_LIME if not is_scratch else MobileUiTheme.DANGER_RED) if is_mob else (Color(0.99, 1.0, 1.0) if not is_scratch else Color(1.0, 0.62, 0.62))
	pts_col.a = a
	var pts_x := rx + main_w + (wing_w - pts_sz.x) * 0.5 - 2.0
	c.draw_string(disp_font, Vector2(pts_x, ry + ribbon_h * 0.5 + pts_sz.y * 0.30), pts_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, pts_fs, pts_col)

	# Subtitle directly below ribbon (e.g., "零碰袋角 · 丝滑直入右上底袋").
	var sub_txt := str(_active_callout.get("subtitle", ""))
	if is_mob:
		sub_txt = MobileUiTheme.sanitize_mobile_text(sub_txt)
	if not sub_txt.is_empty():
		var sub_fs := int(round(13.5 * sc))
		var sub_sz := bold_font.get_string_size(sub_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_fs)
		var sub_x := cx - sub_sz.x * 0.5
		var sub_y := ry + ribbon_h + 18.0 * sc
		var pill_rect := Rect2(sub_x - 12.0, sub_y - sub_sz.y + 1.0, sub_sz.x + 24.0, sub_sz.y + 5.0)
		if is_mob:
			c.draw_rect(Rect2(pill_rect.position + Vector2(3.0, 3.0), pill_rect.size), Color(0.0, 0.0, 0.0, 0.72 * a), true)
			c.draw_rect(pill_rect, Color(0.067, 0.078, 0.110, 0.92 * a), true)
			c.draw_rect(pill_rect, Color(accent.r, accent.g, accent.b, 0.62 * a), false, 1.2)
		else:
			c.draw_rect(pill_rect, Color(0.03, 0.05, 0.08, 0.58 * a), true)
		c.draw_string(bold_font, Vector2(sub_x, sub_y), sub_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sub_fs, Color(0.96, 0.98, 1.0, 0.98 * a))

	# ------------------------------------------------------------------
	# 3. Multi-Pot Cascade Chips (compact stacked badges for rapid 2-3 ball pots!)
	# ------------------------------------------------------------------
	var chip_y := ry + ribbon_h + 31.0 * sc
	for idx in range(_history_chips.size()):
		var chip: Dictionary = _history_chips[idx]
		var c_age := float(chip["age"])
		var c_alpha := clampf(1.0 - maxf(0.0, c_age - 1.4) / 1.2, 0.0, 1.0) * a * 0.85
		if c_alpha <= 0.02:
			continue
		var co: Dictionary = chip["callout"]
		var c_acc: Color = co.get("accent", accent)
		if is_mob:
			c_acc = _map_scheme_b_accent(c_acc, bool(co.get("is_scratch", false)))
		var c_bid := int(co.get("ball_id", 0))
		var c_t := str(co.get("title", ""))
		var c_bl := str(co.get("ball_label", ""))
		if is_mob:
			c_t = MobileUiTheme.sanitize_mobile_text(c_t)
			c_bl = MobileUiTheme.sanitize_mobile_text(c_bl)
		var c_line := "%s · %s  +%d" % [c_t, c_bl, int(co.get("points", 0))]
		var cfs := int(round(12.5 * sc))
		var csz := bold_font.get_string_size(c_line, HORIZONTAL_ALIGNMENT_LEFT, -1, cfs)
		var ch_h := 22.0 * sc
		var ch_w := csz.x + 40.0 * sc
		var ch_x := cx - ch_w * 0.5
		if is_mob:
			c.draw_colored_polygon(_make_skew_quad(ch_x + 3.0, chip_y + 3.0, ch_w, ch_h, 7.0 * sc), Color(0.0, 0.0, 0.0, 0.72 * c_alpha))
		var ch_poly := _make_skew_quad(ch_x, chip_y, ch_w, ch_h, 7.0 * sc)
		c.draw_colored_polygon(ch_poly, Color(0.067, 0.078, 0.110, (0.92 if is_mob else 0.78) * c_alpha))
		var bar_poly := _make_skew_quad(ch_x, chip_y, 5.0 * sc, ch_h, 7.0 * sc)
		c.draw_colored_polygon(bar_poly, Color(c_acc.r, c_acc.g, c_acc.b, 0.96 * c_alpha))
		_draw_mini_ball(c, Vector2(ch_x + 17.0 * sc, chip_y + ch_h * 0.5), 8.0 * sc, c_bid, c_alpha)
		c.draw_string(bold_font, Vector2(ch_x + 29.0 * sc, chip_y + ch_h * 0.5 + csz.y * 0.30), c_line, HORIZONTAL_ALIGNMENT_LEFT, -1, cfs, Color(0.95, 0.97, 1.0, c_alpha))
		chip_y += ch_h + 4.0 * sc


func _draw_persistent_hot_pill(c: Control, cx: float, y: float, sc: float, hot_tier: int) -> void:
	var is_mob := _is_scheme_b()
	var pill_font: Font = MobileUiTheme.get_bold_font() if is_mob else _ui_font
	var h_col := get_hot_tier_color(hot_tier)
	var pulse := 0.84 + 0.16 * sin(_hot_pulse_t * 6.0)
	var txt := "%s  |  %s 分 · ×%.1f" % [get_hot_tier_label(hot_tier, _streak_count), _format_comma_int(_chain_score), _multiplier]
	var fs := int(round(13.5 * sc))
	var tsz := pill_font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
	var ph := 26.0 * sc
	var ic_extra := (18.0 * sc) if is_mob else 0.0
	var pw := tsz.x + 30.0 * sc + ic_extra
	var px := cx - pw * 0.5
	var skew := 8.0 * sc
	if is_mob:
		c.draw_colored_polygon(_make_skew_quad(px + 3.0, y + 3.0, pw, ph, skew), Color(0.0, 0.0, 0.0, 0.82))
	else:
		c.draw_colored_polygon(_make_skew_quad(px - 2.0, y - 2.0, pw + 4.0, ph + 4.0, skew), Color(h_col.r, h_col.g, h_col.b, 0.24 * pulse))
	c.draw_colored_polygon(_make_skew_quad(px, y, pw, ph, skew), Color(0.067, 0.078, 0.110, 0.94 if is_mob else 0.84))
	c.draw_colored_polygon(_make_skew_quad(px, y, 5.5 * sc, ph, skew), Color(h_col.r, h_col.g, h_col.b, 0.98))
	var text_off := 15.0 * sc
	if is_mob:
		var ic_tex := MobileUiTheme.get_icon("flame" if hot_tier >= 2 else "bolt")
		if ic_tex != null:
			var ic_sz := 14.0 * sc
			c.draw_texture_rect(ic_tex, Rect2(px + 13.0 * sc, y + (ph - ic_sz) * 0.5, ic_sz, ic_sz), false, h_col)
		text_off = 31.0 * sc
	c.draw_string(pill_font, Vector2(px + text_off, y + ph * 0.5 + tsz.y * 0.30), txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0.97, 0.98, 1.0, 0.96))


func _make_skew_quad(x: float, y: float, w: float, h: float, skew: float) -> PackedVector2Array:
	return PackedVector2Array([
		Vector2(x + skew, y),
		Vector2(x + w + skew, y),
		Vector2(x + w, y + h),
		Vector2(x, y + h),
	])


func _draw_mini_ball(c: Control, center: Vector2, r: float, ball_id: int, alpha: float) -> void:
	var base_col := ShotCalloutClassifier.get_ball_color(ball_id)
	var is_stripe := ShotCalloutClassifier.is_striped_ball(ball_id)

	# Outer rim shadow.
	c.draw_circle(center, r + 1.4, Color(0.02, 0.03, 0.05, 0.75 * alpha))
	if is_stripe:
		# Ivory sphere + vivid equatorial color band!
		c.draw_circle(center, r, Color(0.96, 0.95, 0.92, alpha))
		var band_h := r * 0.92
		c.draw_rect(Rect2(center.x - r * 0.90, center.y - band_h * 0.5, r * 1.80, band_h), Color(base_col.r, base_col.g, base_col.b, alpha), true)
	else:
		c.draw_circle(center, r, Color(base_col.r, base_col.g, base_col.b, alpha))

	# Crisp specular dot.
	c.draw_circle(center + Vector2(-r * 0.34, -r * 0.34), r * 0.24, Color(1.0, 1.0, 1.0, 0.55 * alpha))

	if ball_id > 0:
		# Classic white number disc + centered ball number.
		c.draw_circle(center, r * 0.54, Color(0.98, 0.98, 0.97, alpha))
		var num_s := str(ball_id)
		var nfs := maxi(9, int(round(r * (0.90 if ball_id < 10 else 0.74))))
		var nsz := _ui_font.get_string_size(num_s, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs)
		c.draw_string(_ui_font, Vector2(center.x - nsz.x * 0.5, center.y + nsz.y * 0.31), num_s, HORIZONTAL_ALIGNMENT_LEFT, -1, nfs, Color(0.06, 0.06, 0.08, alpha))
	else:
		# Pro-Cup red dot on cue ball.
		c.draw_circle(center + Vector2(r * 0.20, r * 0.12), r * 0.20, Color(0.86, 0.16, 0.16, alpha))


func _format_comma_int(val: int) -> String:
	var s := str(maxi(0, val))
	if s.length() <= 3:
		return s
	var out := ""
	var count := 0
	for i in range(s.length() - 1, -1, -1):
		if count > 0 and count % 3 == 0:
			out = "," + out
		out = s[i] + out
		count += 1
	return out
