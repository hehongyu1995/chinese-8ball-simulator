class_name MenuController
extends CanvasLayer

## 4K/HiDPI-ready UI layer hosting Main Menu, 4-Tier 15-Stage Roadmap,
## bottom-docked Sand-Table Briefing Panel, and Result/Coach Review Modal.

signal enter_free_play_requested()
signal enter_pve_match_requested(difficulty: String)
signal pve_rematch_requested(difficulty: String)
signal open_tour_select_requested()
signal neon_rush_requested()
signal open_profile_requested()
signal next_frame_requested()
signal retry_critical_miss_requested()
signal ghost_challenge_requested()
signal ghost_next_frame_requested()
signal ghost_continue_practice_requested()
signal ghost_retry_failed_in_practice_requested()
signal ghost_rematch_requested()
signal sandbox_mastered_return_requested()
signal sandbox_mastered_continue_requested()
signal best_shot_replay_requested()
signal open_lan_lobby_requested()
signal pvp_frame_ready_requested()
signal pvp_rematch_requested()
signal open_stage_select_requested()
signal back_to_main_menu_requested()
signal stage_selected(stage_index: int)
signal coach_guided_requested()
signal solo_start_requested()
signal retry_stage_requested()
signal next_stage_requested()
signal open_settings_requested()
signal open_diag_log_requested()
signal replay_briefing_voice_requested()
signal open_glossary_requested(term_ids: Array, focus_term_id: String)
signal open_encyclopedia_requested()
signal equipment_requested()
signal next_lobby_track_requested()

var _ui_font: Font = null
var _root: Control = null
var _main_menu_view: Control = null
var _stage_select_view: Control = null
var _briefing_view: Control = null
var _result_view: Control = null
var _match_result_view: Control = null
var _frame_result_view: Control = null
var _ghost_frame_result_view: Control = null
var _ghost_series_result_view: Control = null
var _sandbox_mastered_view: Control = null

var _tier_filter: String = "all"
var _cached_stages: Array = []
var _cached_store: ProgressStore = null
var _current_stage_idx: int = -1

# Dynamic widgets updated on open
var _main_vbox: VBoxContainer = null
var _main_cards_row: HBoxContainer = null
var _main_menu_cards: Array[PanelContainer] = []
var _equipment_summary_lbl: Label = null
var _hero_progress_lbl: Label = null
var _hero_master_lbl: Label = null
var _hero_tour_progress_lbl: Label = null
var _hero_pve_stats_lbl: Label = null
var _hero_pvp_stats_lbl: Label = null
var _hero_ghost_summary_lbl: Label = null
var _profile_btn: Button = null
var _cached_tour_cleared: int = 0
var _cached_rank_tier: int = 1
var _cached_rank_name: String = "初入球房"
var _stage_summary_lbl: Label = null
var _stage_grid: GridContainer = null
var _tier_buttons: Dictionary = {}
var _mastery_trial_enabled: bool = false
var _mastery_trial_btn: Button = null

var _brief_dock: PanelContainer = null
var _brief_badge_lbl: Label = null
var _brief_stars_lbl: Label = null
var _brief_terms_row: HBoxContainer = null
var _brief_story_lbl: Label = null
var _brief_recipe_lbl: Label = null
var _current_stage_glossary_ids: Array = []

var _res_title_lbl: Label = null
var _res_stars_lbl: Label = null
var _res_checklist_box: VBoxContainer = null
var _res_feedback_lbl: Label = null
var _res_btn_row: HBoxContainer = null

var _mres_title_lbl: Label = null
var _mres_meta_lbl: Label = null
var _mres_reason_lbl: Label = null
var _mres_left_hdr_lbl: Label = null
var _mres_right_hdr_lbl: Label = null
var _mres_player_summary_lbl: Label = null
var _mres_ai_summary_lbl: Label = null
var _mres_extra_box: VBoxContainer = null
var _mres_record_lbl: Label = null
var _mres_btn_row: HFlowContainer = null
var _mres_pvp_rematch_btn: Button = null

var _fres_title_lbl: Label = null
var _fres_score_lbl: Label = null
var _fres_reason_lbl: Label = null
var _fres_badge_lbl: Label = null
var _fres_next_lbl: Label = null
var _fres_next_btn: Button = null
var _fres_retry_miss_btn: Button = null
var _fres_exit_btn: Button = null
var _fres_is_pvp: bool = false
var _fres_next_frame_num: int = 2

var _gfres_title_lbl: Label = null
var _gfres_score_lbl: Label = null
var _gfres_progress_lbl: Label = null
var _gfres_reason_lbl: Label = null
var _gfres_rule_lbl: Label = null
var _gfres_btn_row: HBoxContainer = null

var _gsres_title_lbl: Label = null
var _gsres_score_lbl: Label = null
var _gsres_progress_lbl: Label = null
var _gsres_unlock_box: VBoxContainer = null
var _gsres_reason_lbl: Label = null
var _gsres_btn_row: HFlowContainer = null

var _sbm_title_lbl: Label = null
var _sbm_body_lbl: Label = null
var _sbm_return_btn: Button = null
var _sbm_continue_btn: Button = null

# Scheme B Mobile-only UI references (always null on macOS desktop).
var _mob_lobby_margin: MarginContainer = null
var _mob_right_col: VBoxContainer = null
var _mob_hero_card: PanelContainer = null
var _mob_brand_box: VBoxContainer = null
var _mob_rank_tier_lbl: Label = null
var _mob_rank_name_lbl: Label = null
var _mob_rank_tour_lbl: Label = null
var _mob_hero_stage_tag_lbl: Label = null
var _mob_hero_station_lbl: Label = null
var _mob_hero_opp_lbl: Label = null
var _mob_hero_quote_lbl: Label = null
var _mob_hero_portrait_rect: TextureRect = null
var _mob_eq_table_lbl: Label = null
var _mob_eq_cue_lbl: Label = null
var _mob_eq_tip_lbl: Label = null
var _mob_brief_stars_box: HBoxContainer = null
var _mob_res_stars_box: HBoxContainer = null
var _mob_portrait_tex_cache: Dictionary = {}
var _mob_jukebox_btn: Button = null
var _mob_jukebox_icon: TextureRect = null
var _mob_jukebox_title_lbl: Label = null
var _mob_jukebox_skip_lbl: Label = null
var _mob_jukebox_chevron: TextureRect = null
var _lobby_jukebox_text: String = "一杆惊江湖"
var _cached_lobby_track_info: Dictionary = {}
var _cached_lobby_is_vocal: bool = true


class _MobileLobbyBackdrop extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		focus_mode = Control.FOCUS_NONE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 2.0 or h <= 2.0:
			return
		# Silky GPU-interpolated right-side carbon gradient (zero banding, leaves 3D table clear on left).
		var gx0 := w * 0.42
		var c_zero := Color(0.035, 0.042, 0.065, 0.0)
		var c_mid := Color(0.035, 0.042, 0.065, 0.34)
		var c_full := Color(0.035, 0.042, 0.065, 0.84)
		var gx_mid := lerpf(gx0, w, 0.45)
		draw_polygon(
			PackedVector2Array([Vector2(gx0, 0.0), Vector2(gx_mid, 0.0), Vector2(gx_mid, h), Vector2(gx0, h)]),
			PackedColorArray([c_zero, c_mid, c_mid, c_zero])
		)
		draw_polygon(
			PackedVector2Array([Vector2(gx_mid, 0.0), Vector2(w, 0.0), Vector2(w, h), Vector2(gx_mid, h)]),
			PackedColorArray([c_mid, c_full, c_full, c_mid])
		)
		# Smooth bottom-left vignette behind brand wordmark.
		var bl_h := minf(210.0, h * 0.34)
		var bl_w := minf(600.0, w * 0.46)
		var c_bl := Color(0.035, 0.042, 0.065, 0.72)
		draw_polygon(
			PackedVector2Array([Vector2(0.0, h - bl_h), Vector2(bl_w, h - bl_h), Vector2(bl_w, h), Vector2(0.0, h)]),
			PackedColorArray([c_zero, c_zero, c_zero, c_bl])
		)
		# Smooth top utility shade.
		draw_polygon(
			PackedVector2Array([Vector2(0.0, 0.0), Vector2(w, 0.0), Vector2(w, 72.0), Vector2(0.0, 72.0)]),
			PackedColorArray([Color(0.035, 0.042, 0.065, 0.56), Color(0.035, 0.042, 0.065, 0.56), c_zero, c_zero])
		)
		# Far-left industrial techwear vertical accent trim.
		draw_rect(Rect2(0.0, 0.0, 4.0, h * 0.56), MobileUiTheme.NEON_LIME, true)
		draw_rect(Rect2(0.0, h * 0.56 + 6.0, 4.0, h * 0.22), MobileUiTheme.STREET_ORANGE, true)
		draw_rect(Rect2(0.0, h * 0.78 + 12.0, 4.0, h * 0.22), MobileUiTheme.CYBER_CYAN, true)


class _NeonAccentBar extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(260, 8)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 8.0 or h <= 2.0:
			return
		var sk := h * 0.85
		var segs := [
			[0.0, 0.56, MobileUiTheme.NEON_LIME],
			[0.59, 0.84, MobileUiTheme.CYBER_CYAN],
			[0.87, 0.96, MobileUiTheme.STREET_ORANGE],
		]
		for sg in segs:
			var x0 := float(sg[0]) * w
			var x1 := float(sg[1]) * w
			var col: Color = sg[2]
			var shadow_pts := PackedVector2Array([
				Vector2(x0 + sk + 2.0, 2.0),
				Vector2(x1 + sk + 2.0, 2.0),
				Vector2(x1 + 2.0, h + 2.0),
				Vector2(x0 + 2.0, h + 2.0),
			])
			draw_colored_polygon(shadow_pts, MobileUiTheme.SHADOW_HARD)
			var pts := PackedVector2Array([
				Vector2(x0 + sk, 0.0),
				Vector2(x1 + sk, 0.0),
				Vector2(x1, h),
				Vector2(x0, h),
			])
			draw_colored_polygon(pts, col)


class _PortraitFadeOverlay extends Control:
	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var w := size.x
		var h := size.y
		if w <= 2.0 or h <= 2.0:
			return
		var bg := MobileUiTheme.BG_PANEL
		var c_solid := Color(bg.r, bg.g, bg.b, 1.0)
		var c_mid := Color(bg.r, bg.g, bg.b, 0.52)
		var c_zero := Color(bg.r, bg.g, bg.b, 0.0)
		# Smooth GPU-interpolated horizontal left-to-right fade into dark carbon left column.
		var fw_mid := w * 0.24
		var fw_end := w * 0.60
		draw_polygon(
			PackedVector2Array([Vector2(0.0, 0.0), Vector2(fw_mid, 0.0), Vector2(fw_mid, h), Vector2(0.0, h)]),
			PackedColorArray([c_solid, c_mid, c_mid, c_solid])
		)
		draw_polygon(
			PackedVector2Array([Vector2(fw_mid, 0.0), Vector2(fw_end, 0.0), Vector2(fw_end, h), Vector2(fw_mid, h)]),
			PackedColorArray([c_mid, c_zero, c_zero, c_mid])
		)
		# Smooth bottom fade behind fluorescent lime CTA button.
		var by0 := h * 0.58
		draw_polygon(
			PackedVector2Array([Vector2(0.0, by0), Vector2(w, by0), Vector2(w, h), Vector2(0.0, h)]),
			PackedColorArray([c_zero, c_zero, Color(bg.r, bg.g, bg.b, 0.96), Color(bg.r, bg.g, bg.b, 0.96)])
		)
		# Crisp diagonal neon slash trim on far-right edge.
		var slash := PackedVector2Array([
			Vector2(w - 5.0, 0.0),
			Vector2(w, 0.0),
			Vector2(w, h * 0.34),
			Vector2(w - 5.0, h * 0.34 - 7.0),
		])
		draw_colored_polygon(slash, MobileUiTheme.STREET_ORANGE)


func _is_mobile_ui() -> bool:
	return MobileUiTheme.is_mobile_ui_active()


func _compute_mobile_safe_insets() -> Dictionary:
	var vp := get_viewport()
	var margin_l := 20.0
	var margin_r := 20.0
	var margin_t := 12.0
	var margin_b := 14.0
	if vp != null:
		var vp_size := vp.get_visible_rect().size
		if vp_size.x > 1.0 and vp_size.y > 1.0:
			var aspect := vp_size.x / vp_size.y
			if aspect >= 1.95:
				margin_l = 36.0
				margin_r = 36.0
			elif aspect >= 1.75:
				margin_l = 24.0
				margin_r = 24.0
			if DisplayServer.get_name() != "headless":
				var screen_sz := Vector2(DisplayServer.screen_get_size())
				var safe := DisplayServer.get_display_safe_area()
				if screen_sz.x > 1.0 and screen_sz.y > 1.0 and safe.size.x > 0 and safe.size.y > 0:
					var sx := vp_size.x / screen_sz.x
					var sy := vp_size.y / screen_sz.y
					var inset_l := maxf(0.0, float(safe.position.x) * sx)
					var inset_r := maxf(0.0, (screen_sz.x - float(safe.position.x + safe.size.x)) * sx)
					var inset_t := maxf(0.0, float(safe.position.y) * sy)
					var inset_b := maxf(0.0, (screen_sz.y - float(safe.position.y + safe.size.y)) * sy)
					var sym_h := minf(maxf(inset_l, inset_r) + 8.0, 96.0)
					margin_l = maxf(margin_l, sym_h if sym_h > 8.0 else inset_l + 8.0)
					margin_r = maxf(margin_r, sym_h if sym_h > 8.0 else inset_r + 8.0)
					margin_t = maxf(margin_t, inset_t + 8.0)
					margin_b = maxf(margin_b, inset_b + 8.0)
	return {
		"left": int(round(margin_l)),
		"right": int(round(margin_r)),
		"top": int(round(margin_t)),
		"bottom": int(round(margin_b)),
	}


func _populate_star_icons(box: HBoxContainer, stars: int, icon_px: int = 16) -> void:
	if box == null:
		return
	for ch in box.get_children():
		ch.queue_free()
	var s := clampi(stars, 0, 3)
	for i in range(3):
		var filled := (i < s)
		var icon_name := "star_fill" if filled else "star_empty"
		var tint := MobileUiTheme.NEON_LIME if filled else MobileUiTheme.TEXT_MUTED
		box.add_child(MobileUiTheme.make_icon_rect(icon_name, icon_px, tint))


func _load_mobile_portrait_tex(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _mob_portrait_tex_cache.has(path):
		return _mob_portrait_tex_cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var res := load(path)
	if res is Texture2D:
		_mob_portrait_tex_cache[path] = res
		return res as Texture2D
	return null


func _refresh_mobile_hero_tour_card() -> void:
	if not _is_mobile_ui() or _mob_hero_station_lbl == null:
		return
	var next_idx := clampi(_cached_tour_cleared, 0, TourCatalog.STATION_ORDER.size() - 1)
	var st_id := TourCatalog.STATION_ORDER[next_idx]
	var st := TourCatalog.get_station(st_id)
	var opp := OpponentCatalog.get_opponent_for_station(st_id)
	var table_id := str(st.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	var tbl := EquipmentCatalog.get_table(table_id)
	var overrides: Dictionary = tbl.get("table_spec_overrides", {})
	var pocket_mm := int(round(float(overrides.get("corner_opening", 0.085)) * 1000.0))

	if _mob_hero_stage_tag_lbl != null:
		if _cached_tour_cleared >= TourCatalog.STATION_ORDER.size():
			_mob_hero_stage_tag_lbl.text = "ALL CLEAR // %dMM" % pocket_mm
		else:
			_mob_hero_stage_tag_lbl.text = "STAGE 0%d // %dMM" % [next_idx + 1, pocket_mm]
	_mob_hero_station_lbl.text = str(st.get("name", "红星街边休闲厅"))
	var opp_name := str(opp.get("display_name", str(st.get("ai_character_name", "黄毛阿强"))))
	var opp_title := str(opp.get("title", "街球高手"))
	if _mob_hero_opp_lbl != null:
		_mob_hero_opp_lbl.text = "对手：%s · %s" % [opp_name, opp_title]
	if _mob_hero_quote_lbl != null:
		var q := str(opp.get("quote", "")).strip_edges()
		_mob_hero_quote_lbl.text = q if not q.is_empty() else str(st.get("subtitle", ""))
	if _mob_hero_portrait_rect != null:
		var pdir := str(opp.get("portrait_dir", ""))
		var tex := _load_mobile_portrait_tex(pdir + "taunt.png")
		if tex == null:
			tex = _load_mobile_portrait_tex(pdir + "idle.png")
		_mob_hero_portrait_rect.texture = tex


func _init() -> void:
	layer = 10


func _ready() -> void:
	_ui_font = _create_cjk_font()
	_root = Control.new()
	_root.name = "MenuRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)

	_build_main_menu()
	_build_stage_select()
	_build_sand_table_brief()
	_build_result_modal()
	_build_match_result_modal()
	_build_frame_result_modal()
	_build_ghost_frame_result_modal()
	_build_ghost_series_result_modal()
	_build_sandbox_mastered_modal()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	hide_all()


func hide_all() -> void:
	if _main_menu_view != null:
		_main_menu_view.visible = false
	if _stage_select_view != null:
		_stage_select_view.visible = false
	if _briefing_view != null:
		_briefing_view.visible = false
	if _result_view != null:
		_result_view.visible = false
	if _match_result_view != null:
		_match_result_view.visible = false
	if _frame_result_view != null:
		_frame_result_view.visible = false
	if _ghost_frame_result_view != null:
		_ghost_frame_result_view.visible = false
	if _ghost_series_result_view != null:
		_ghost_series_result_view.visible = false
	if _sandbox_mastered_view != null:
		_sandbox_mastered_view.visible = false


func is_main_menu_visible() -> bool:
	return _main_menu_view != null and _main_menu_view.visible


func is_stage_select_visible() -> bool:
	return _stage_select_view != null and _stage_select_view.visible


func is_briefing_visible() -> bool:
	return _briefing_view != null and _briefing_view.visible


func is_result_visible() -> bool:
	return _result_view != null and _result_view.visible


func is_match_result_visible() -> bool:
	return _match_result_view != null and _match_result_view.visible


func is_frame_result_visible() -> bool:
	return _frame_result_view != null and _frame_result_view.visible


func is_ghost_frame_result_visible() -> bool:
	return _ghost_frame_result_view != null and _ghost_frame_result_view.visible


func is_ghost_series_result_visible() -> bool:
	return _ghost_series_result_view != null and _ghost_series_result_view.visible


func is_sandbox_mastered_visible() -> bool:
	return _sandbox_mastered_view != null and _sandbox_mastered_view.visible


func is_blocking_input() -> bool:
	return (
		is_main_menu_visible()
		or is_stage_select_visible()
		or is_result_visible()
		or is_match_result_visible()
		or is_frame_result_visible()
		or is_ghost_frame_result_visible()
		or is_ghost_series_result_visible()
		or is_sandbox_mastered_visible()
	)


func is_mastery_trial_enabled() -> bool:
	return _mastery_trial_enabled


func set_mastery_trial_enabled(enabled: bool) -> void:
	_mastery_trial_enabled = enabled
	_refresh_mastery_trial_btn()


func set_equipment_summary(table_name: String, cue_name: String, tip_name: String) -> void:
	var t := table_name.strip_edges()
	var c := cue_name.strip_edges()
	var tp := tip_name.strip_edges()
	if t.is_empty():
		t = "星牌标准赛台"
	if c.is_empty():
		c = "经典硬枫木杆"
	if tp.is_empty():
		tp = "中硬皮头"
	if _is_mobile_ui():
		var t_short := t.split("(")[0].split("（")[0].strip_edges()
		var c_short := c.split("(")[0].split("（")[0].strip_edges()
		var tp_short := tp.split("(")[0].split("（")[0].strip_edges()
		if _mob_eq_table_lbl != null:
			_mob_eq_table_lbl.text = t_short if not t_short.is_empty() else t
		if _mob_eq_cue_lbl != null:
			_mob_eq_cue_lbl.text = c_short if not c_short.is_empty() else c
		if _mob_eq_tip_lbl != null:
			_mob_eq_tip_lbl.text = tp_short if not tp_short.is_empty() else tp
		if _equipment_summary_lbl != null:
			_equipment_summary_lbl.text = "%s · %s · %s" % [t, c, tp]
		return
	if _equipment_summary_lbl == null:
		return
	_equipment_summary_lbl.text = "◆ %s · %s · %s" % [t, c, tp]


func set_lobby_track_info(info: Dictionary, is_vocal: bool) -> void:
	_cached_lobby_track_info = info.duplicate()
	_cached_lobby_is_vocal = is_vocal
	var short_text := "爵士酒廊"
	if is_vocal:
		short_text = str(info.get("short_cn", "")).strip_edges()
		if short_text.is_empty():
			var full_cn := str(info.get("title_cn", "")).strip_edges()
			short_text = full_cn.split("·")[0].strip_edges() if not full_cn.is_empty() else "一杆惊江湖"
	_lobby_jukebox_text = short_text
	if _mob_jukebox_title_lbl != null:
		_mob_jukebox_title_lbl.text = short_text
	_refresh_mobile_jukebox_style()


func get_lobby_track_label_text() -> String:
	return _lobby_jukebox_text


func _refresh_mobile_jukebox_style() -> void:
	if _mob_jukebox_btn == null:
		return
	var accent := MobileUiTheme.NEON_LIME if _cached_lobby_is_vocal else MobileUiTheme.CYBER_CYAN
	var border_col := MobileUiTheme.NEON_LIME if _cached_lobby_is_vocal else MobileUiTheme.BORDER_STRONG
	var norm := MobileUiTheme.make_panel_style(Color(0.064, 0.078, 0.112, 0.94), border_col, 1, 0, 3, Vector2(3, 3))
	norm.border_width_left = 4
	norm.content_margin_left = 10
	norm.content_margin_right = 10
	norm.content_margin_top = 4
	norm.content_margin_bottom = 4
	var hov := MobileUiTheme.make_panel_style(MobileUiTheme.BG_ELEVATED, accent, 1, 0, 3, Vector2(3, 3))
	hov.border_width_left = 4
	hov.content_margin_left = 10
	hov.content_margin_right = 10
	hov.content_margin_top = 4
	hov.content_margin_bottom = 4
	var prs := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, accent, 1, 0, 3, Vector2(1, 1))
	prs.border_width_left = 4
	prs.content_margin_left = 10
	prs.content_margin_right = 10
	prs.content_margin_top = 4
	prs.content_margin_bottom = 4
	_mob_jukebox_btn.add_theme_stylebox_override("normal", norm)
	_mob_jukebox_btn.add_theme_stylebox_override("hover", hov)
	_mob_jukebox_btn.add_theme_stylebox_override("pressed", prs)
	_mob_jukebox_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	if _mob_jukebox_icon != null:
		_mob_jukebox_icon.modulate = accent
	if _mob_jukebox_title_lbl != null:
		_mob_jukebox_title_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY if _cached_lobby_is_vocal else MobileUiTheme.TEXT_SECONDARY)
	if _mob_jukebox_skip_lbl != null:
		_mob_jukebox_skip_lbl.add_theme_color_override("font_color", accent)
	if _mob_jukebox_chevron != null:
		_mob_jukebox_chevron.modulate = accent


func set_rank_badge(tier: int, rank_name: String, tour_cleared: int = 0) -> void:
	_cached_rank_tier = maxi(1, tier)
	_cached_rank_name = rank_name.strip_edges() if not rank_name.strip_edges().is_empty() else "初入球房"
	_cached_tour_cleared = clampi(tour_cleared, 0, 5)
	if _is_mobile_ui():
		if _mob_rank_tier_lbl != null:
			_mob_rank_tier_lbl.text = "L%d" % _cached_rank_tier
		if _mob_rank_name_lbl != null:
			_mob_rank_name_lbl.text = _cached_rank_name
		if _mob_rank_tour_lbl != null:
			_mob_rank_tour_lbl.text = "%d/5 站" % _cached_tour_cleared
		if _hero_tour_progress_lbl != null:
			_hero_tour_progress_lbl.text = "踢馆进度 %d / 5 站" % _cached_tour_cleared
		_refresh_mobile_hero_tour_card()
		return
	if _profile_btn != null:
		_profile_btn.text = "◆ L%d %s" % [_cached_rank_tier, _cached_rank_name]
	if _hero_tour_progress_lbl != null:
		_hero_tour_progress_lbl.text = "踢馆进度 %d / 5 站" % _cached_tour_cleared


static func get_all_static_ui_strings() -> Array[String]:
	return [
		"◉ 幽灵清台 & 自由练球",
		"抢 3 幽灵认证 · 每日挑战 · 自由物理沙盒",
		"幽灵认证：未认证 · 今日挑战待战",
		"▶ 幽灵清台",
		"进入自由练球",
		"▶ 最佳神球回放",
		"★ 最佳神球：",
		"◆ 本局清台成功!",
		"◆ 本局断杆 · 幽灵拿 1 局",
		"◆ 练习局断杆",
		"◆ 练习局清台成功!",
		"▶ 进入第 2 局",
		"▶ 继续第 2 局（开新阵）",
		"重打关键失误杆",
		"单杆沙盒练此球",
		"规则：幽灵模式需一杆连续清完台面所有球（含黑八）才算赢本局，未进球即失 1 局。",
		"提示：练习局不计认证胜负，可继续打完残局或重新开局。",
		"★ 此杆已掌握（连进 3 / 3）!",
		"你已连续 3 次打进刚才失误的那一杆！\n单杆练习沙盒仅用于反复练习同一杆，不会推进正式对局或改变比分。",
		"▶ 返回原对局继续",
		"▶ 返回幽灵挑战继续",
		"留在沙盒再练几杆",
		"▶ 继续打完本局",
		"再来一局",
		"返回幽灵大厅",
		"返回菜单",
		"返回主菜单",
		"★ 幽灵认证通关!",
		"◆ 每日幽灵首战告捷!",
		"本次挑战未通关",
		"▶ 练习模式重练失败局",
		"再来一场",
		"离开房间",
		"结束返回菜单",
		"对手赢下本局",
		"◆ 本局拿下！",
		"第 2 局将由 对手 开球",
		"▶ 准备进入第 2 局",
		"点击「准备进入第 2 局」，双方就绪后自动开球",
		"★ 双方已就绪，正在开球…",
		"★ 双方已就绪，第 2 局马上开球…",
		"✓ 已准备（等待对手…）",
		"你已准备第 2 局，等待对手播放完毕并准备…",
		"▶ 对手已就绪 · 进入第 2 局",
		"对手已准备就绪，等你点击进入第 2 局！",
		"一杆惊江湖",
		"八方清台",
		"爵士酒廊",
		"切歌",
	]


func set_ghost_summary(summary_text: String) -> void:
	if _hero_ghost_summary_lbl == null:
		return
	var txt := summary_text.strip_edges()
	if _is_mobile_ui():
		txt = MobileUiTheme.sanitize_mobile_text(txt)
		txt = txt.replace("幽灵认证：", "")
		_hero_ghost_summary_lbl.text = txt if not txt.is_empty() else "未认证 · 今日待战"
		return
	_hero_ghost_summary_lbl.text = txt if not txt.is_empty() else "幽灵认证：未认证 · 今日挑战待战"


func update_progress(
	progress_summary: Dictionary,
	pve_stats: Dictionary = {},
	pvp_stats: Dictionary = {},
	ghost_summary: Dictionary = {}
) -> void:
	var comp := int(progress_summary.get("completed_count", 0))
	var tot := int(progress_summary.get("total_stages", 15))
	var stars := int(progress_summary.get("total_stars", 0))
	var max_s := int(progress_summary.get("max_stars", 45))
	var master_cnt := int(progress_summary.get("master_count", 0))
	var is_mob := _is_mobile_ui()
	if _hero_progress_lbl != null:
		if is_mob:
			_hero_progress_lbl.text = "%d / %d 关" % [comp, tot]
		else:
			_hero_progress_lbl.text = "已完成 %d / %d 关   ★ %d / %d" % [comp, tot, stars, max_s]
	if _hero_master_lbl != null:
		if is_mob:
			_hero_master_lbl.text = "大师金章 %d/%d" % [master_cnt, tot]
		else:
			_hero_master_lbl.text = "★ 大师金章 %d / %d" % [master_cnt, tot]
	if _hero_pve_stats_lbl != null:
		var wins := int(pve_stats.get("wins", 0))
		var losses := int(pve_stats.get("losses", 0))
		_hero_pve_stats_lbl.text = ("战绩 %d胜 %d负" % [wins, losses]) if is_mob else ("对战战绩：%d 胜 · %d 负" % [wins, losses])
	if pve_stats.has("tour_cleared_count"):
		_cached_tour_cleared = clampi(int(pve_stats.get("tour_cleared_count", 0)), 0, 5)
	if _hero_tour_progress_lbl != null:
		_hero_tour_progress_lbl.text = "踢馆进度 %d / 5 站" % _cached_tour_cleared
	if is_mob:
		if _mob_rank_tier_lbl != null:
			_mob_rank_tier_lbl.text = "L%d" % _cached_rank_tier
		if _mob_rank_name_lbl != null:
			_mob_rank_name_lbl.text = _cached_rank_name
		if _mob_rank_tour_lbl != null:
			_mob_rank_tour_lbl.text = "%d/5 站" % _cached_tour_cleared
		_refresh_mobile_hero_tour_card()
	elif _profile_btn != null:
		_profile_btn.text = "◆ L%d %s" % [_cached_rank_tier, _cached_rank_name]
	if _hero_pvp_stats_lbl != null:
		var pvp_wins := int(pvp_stats.get("wins", 0))
		var pvp_losses := int(pvp_stats.get("losses", 0))
		_hero_pvp_stats_lbl.text = ("同网约战 · %d胜 %d负" % [pvp_wins, pvp_losses]) if is_mob else ("联机战绩：%d 胜 · %d 负" % [pvp_wins, pvp_losses])
	_apply_ghost_summary_dict(ghost_summary, progress_summary)


func _apply_ghost_summary_dict(ghost_summary: Dictionary, progress_summary: Dictionary = {}) -> void:
	if _hero_ghost_summary_lbl == null:
		return
	var is_mob := _is_mobile_ui()
	var g_dict := ghost_summary
	if g_dict.is_empty() and progress_summary.has("ghost_summary") and progress_summary["ghost_summary"] is Dictionary:
		g_dict = progress_summary["ghost_summary"] as Dictionary
	var direct_txt := str(g_dict.get("summary_text", "")).strip_edges()
	if not direct_txt.is_empty():
		if is_mob:
			direct_txt = MobileUiTheme.sanitize_mobile_text(direct_txt).replace("幽灵认证：", "")
		_hero_ghost_summary_lbl.text = direct_txt
		return
	var max_cert := int(g_dict.get("max_certified_balls", progress_summary.get("ghost_max_certified", 0)))
	var has_daily_pending := bool(g_dict.get("daily_pending", progress_summary.get("daily_pending", true)))
	var cert_part := ("最高 %d 球" % max_cert) if max_cert > 0 else "未认证"
	var daily_part := "今日待战" if (is_mob and has_daily_pending) else ("今日已战" if is_mob else ("今日挑战待战" if has_daily_pending else "今日已挑战"))
	_hero_ghost_summary_lbl.text = ("%s · %s" % [cert_part, daily_part]) if is_mob else ("幽灵认证：%s · %s" % [cert_part, daily_part])


func show_main_menu(
	progress_summary: Dictionary,
	pve_stats: Dictionary = {},
	pvp_stats: Dictionary = {},
	ghost_summary: Dictionary = {}
) -> void:
	hide_all()
	update_progress(progress_summary, pve_stats, pvp_stats, ghost_summary)
	_update_responsive_layout()
	if _main_menu_view != null:
		_main_menu_view.visible = true


func show_stage_select(stages: Array, store: ProgressStore) -> void:
	hide_all()
	_cached_stages = stages
	_cached_store = store
	_tier_filter = "all"
	_update_responsive_layout()
	_rebuild_stage_grid()
	if _stage_select_view != null:
		_stage_select_view.visible = true


func show_sand_table_brief(stage: Dictionary, best_stars: int, mastery_trial: bool = false) -> void:
	hide_all()
	_update_responsive_layout()
	_current_stage_idx = int(stage.get("index", 0))
	_current_stage_glossary_ids = (stage.get("glossary_ids", []) as Array).duplicate()
	var is_mob := _is_mobile_ui()
	if _brief_badge_lbl != null:
		var m_suffix := (" · 大师试炼" if is_mob else " · ★ 大师试炼") if mastery_trial else ""
		_brief_badge_lbl.text = "%s · %s %s%s" % [
			str(stage.get("tier_label", "")),
			str(stage.get("id", "")),
			str(stage.get("title", "")),
			m_suffix,
		]
	if is_mob and _mob_brief_stars_box != null:
		_populate_star_icons(_mob_brief_stars_box, best_stars, 18)
	elif _brief_stars_lbl != null:
		_brief_stars_lbl.text = _format_stars(best_stars)
	_rebuild_brief_term_pills()
	var story := str(stage.get("story_hook", ""))
	if _brief_story_lbl != null:
		_brief_story_lbl.visible = not story.is_empty()
		_brief_story_lbl.text = "目标：" + story
	if _brief_recipe_lbl != null:
		if mastery_trial:
			_brief_recipe_lbl.text = "打法：大师试炼已折叠处方提示 · 禁用物理透视过关可获大师金章"
			_brief_recipe_lbl.add_theme_color_override("font_color", MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.84, 0.34))
		else:
			_brief_recipe_lbl.text = "打法：" + str(stage.get("coach_recipe", ""))
			_brief_recipe_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(0.46, 0.96, 0.74))
	if _briefing_view != null:
		_briefing_view.visible = true


func _rebuild_brief_term_pills() -> void:
	if _brief_terms_row == null:
		return
	for ch in _brief_terms_row.get_children():
		ch.queue_free()
	var entries := BilliardGlossary.get_entries_for_ids(_current_stage_glossary_ids)
	_brief_terms_row.visible = not entries.is_empty()
	if entries.is_empty():
		return
	var is_mob := _is_mobile_ui()
	_brief_terms_row.add_child(_make_label("本关黑话：" if is_mob else "本关黑话（点开秒懂）：", 13, MobileUiTheme.CYBER_CYAN if is_mob else Color(1.0, 0.84, 0.40)))
	for entry in entries:
		var tid := str(entry.get("id", ""))
		var stitle := str(entry.get("short_title", tid))
		var captured_ids := _current_stage_glossary_ids.duplicate()
		var captured_tid := tid
		if is_mob:
			var mpill := MobileUiTheme.make_icon_button("book", stitle, "dark", 13)
			mpill.focus_mode = Control.FOCUS_NONE
			mpill.pressed.connect(func() -> void:
				open_glossary_requested.emit(captured_ids, captured_tid)
			)
			_brief_terms_row.add_child(mpill)
		else:
			var pill := _make_std_button("◆ 什么是「%s」？" % stitle, func() -> void:
				open_glossary_requested.emit(captured_ids, captured_tid)
			)
			pill.add_theme_font_size_override("font_size", 13)
			pill.add_theme_color_override("font_color", Color(1.0, 0.94, 0.76))
			var pst := StyleBoxFlat.new()
			pst.bg_color = Color(0.22, 0.16, 0.06, 0.94)
			pst.border_color = Color(0.98, 0.78, 0.30, 0.82)
			pst.set_border_width_all(1)
			pst.set_corner_radius_all(14)
			pst.content_margin_left = 12
			pst.content_margin_right = 12
			pst.content_margin_top = 4
			pst.content_margin_bottom = 4
			pill.add_theme_stylebox_override("normal", pst)
			var phv := pst.duplicate() as StyleBoxFlat
			phv.bg_color = pst.bg_color.lightened(0.14)
			pill.add_theme_stylebox_override("hover", phv)
			pill.add_theme_stylebox_override("pressed", phv)
			_brief_terms_row.add_child(pill)


func show_stage_result(stage: Dictionary, eval_res: Dictionary, has_next: bool) -> void:
	hide_all()
	var outcome := str(eval_res.get("outcome", "failed"))
	var passed := (outcome == "passed")
	var stars := int(eval_res.get("stars", 0))
	var master_awarded := bool(eval_res.get("master_awarded", false))
	var is_mob := _is_mobile_ui()

	if _res_title_lbl != null:
		if passed and master_awarded:
			_res_title_lbl.text = ("%s · %s %s" % ["荣获大师金章！", str(stage.get("id", "")), str(stage.get("title", ""))]) if is_mob else ("★ 荣获大师金章！· %s %s" % [str(stage.get("id", "")), str(stage.get("title", ""))])
			_res_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.86, 0.28))
		else:
			_res_title_lbl.text = ("挑战成功！· %s %s" % [str(stage.get("id", "")), str(stage.get("title", ""))]) if passed else ("差一点！再试一杆 · %s" % str(stage.get("id", "")))
			_res_title_lbl.add_theme_color_override("font_color", (MobileUiTheme.NEON_LIME if passed else MobileUiTheme.STREET_ORANGE) if is_mob else (Color(0.32, 0.96, 0.68) if passed else Color(1.0, 0.72, 0.34)))
	if is_mob and _mob_res_stars_box != null:
		_populate_star_icons(_mob_res_stars_box, stars if passed else 0, 28)
	elif _res_stars_lbl != null:
		_res_stars_lbl.text = _format_stars(stars) if passed else "☆☆☆"
		_res_stars_lbl.add_theme_color_override("font_color", Color(1.0, 0.84, 0.24) if passed else Color(0.45, 0.50, 0.56))

	if _res_checklist_box != null:
		for ch in _res_checklist_box.get_children():
			ch.queue_free()
		var checks: Array = eval_res.get("checklist", [])
		for c_var in checks:
			if c_var is Dictionary:
				var c := c_var as Dictionary
				var ok := bool(c.get("ok", false))
				if is_mob:
					var row := HBoxContainer.new()
					row.add_theme_constant_override("separation", 8)
					var ic_col := MobileUiTheme.SUCCESS_GREEN if ok else MobileUiTheme.DANGER_RED
					row.add_child(MobileUiTheme.make_icon_rect("check" if ok else "close", 16, ic_col))
					var clbl := _make_label(MobileUiTheme.sanitize_mobile_text(str(c.get("text", ""))), 14, ic_col)
					clbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
					clbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
					row.add_child(clbl)
					_res_checklist_box.add_child(row)
				else:
					var prefix := "✓ " if ok else "× "
					var col := Color(0.38, 0.95, 0.65) if ok else Color(1.0, 0.45, 0.42)
					_res_checklist_box.add_child(_make_label(prefix + str(c.get("text", "")), 14, col))

	if _res_feedback_lbl != null:
		var fb := str(eval_res.get("coach_feedback", ""))
		_res_feedback_lbl.text = MobileUiTheme.sanitize_mobile_text(fb) if is_mob else fb

	if _res_btn_row != null:
		for ch in _res_btn_row.get_children():
			ch.queue_free()
		if is_mob:
			if passed:
				if has_next:
					_res_btn_row.add_child(_make_mob_btn("chevron_right", "下一关", "lime", 15, func() -> void: next_stage_requested.emit()))
				_res_btn_row.add_child(_make_mob_btn("reset", "重打刷三星", "dark", 14, func() -> void: retry_stage_requested.emit()))
				_res_btn_row.add_child(_make_mob_btn("play", "教练示范", "cyan", 14, func() -> void: coach_guided_requested.emit()))
				_res_btn_row.add_child(_make_mob_btn("academy", "课程目录", "ghost", 14, func() -> void: open_stage_select_requested.emit()))
			else:
				_res_btn_row.add_child(_make_mob_btn("reset", "再来一杆", "lime", 15, func() -> void: retry_stage_requested.emit()))
				_res_btn_row.add_child(_make_mob_btn("play", "教练带我打", "orange", 14, func() -> void: coach_guided_requested.emit()))
				_res_btn_row.add_child(_make_mob_btn("academy", "课程目录", "ghost", 14, func() -> void: open_stage_select_requested.emit()))
		else:
			if passed:
				if has_next:
					_res_btn_row.add_child(_make_accent_button("下一关 →", Color(0.14, 0.58, 0.42), func() -> void: next_stage_requested.emit()))
				_res_btn_row.add_child(_make_std_button("重打刷三星 (R)", func() -> void: retry_stage_requested.emit()))
				_res_btn_row.add_child(_make_std_button("看教练示范", func() -> void: coach_guided_requested.emit()))
				_res_btn_row.add_child(_make_std_button("课程目录", func() -> void: open_stage_select_requested.emit()))
			else:
				_res_btn_row.add_child(_make_accent_button("再来一杆 (R)", Color(0.16, 0.52, 0.72), func() -> void: retry_stage_requested.emit()))
				_res_btn_row.add_child(_make_accent_button("教练带我打", Color(0.68, 0.48, 0.14), func() -> void: coach_guided_requested.emit()))
				_res_btn_row.add_child(_make_std_button("课程目录", func() -> void: open_stage_select_requested.emit()))

	if _result_view != null:
		_result_view.visible = true


func show_match_result(match_snapshot: Dictionary, pve_stats: Dictionary) -> void:
	hide_all()
	_mres_pvp_rematch_btn = null
	var is_mob := _is_mobile_ui()
	var winner_side := int(match_snapshot.get("winner_side", -1))
	var player_won := (winner_side == MatchMode.Side.PLAYER)
	var diff := str(match_snapshot.get("difficulty", "medium"))
	var diff_label := str(match_snapshot.get("difficulty_label", MatchMode.get_difficulty_display_name(diff)))
	var win_reason := str(match_snapshot.get("win_reason", ""))
	var rounds := maxi(1, int(match_snapshot.get("turn_index", 1)) - 1)

	var opp_name := ""
	var tour_st_id := str(match_snapshot.get("tour_station_id", "")).strip_edges()
	if not tour_st_id.is_empty():
		var opp_meta := OpponentCatalog.get_opponent_for_station(tour_st_id)
		opp_name = str(opp_meta.get("short_name", opp_meta.get("display_name", ""))).strip_edges()
	if opp_name.is_empty():
		var snap_opp := str(match_snapshot.get("opponent_name", match_snapshot.get("guest_name", ""))).strip_edges()
		if not snap_opp.is_empty() and snap_opp != "小妹":
			opp_name = snap_opp
	var right_hdr_name := opp_name if not opp_name.is_empty() else "陪练小妹"
	var lose_opp_name := opp_name if not opp_name.is_empty() else "小妹"

	if _mres_left_hdr_lbl != null:
		_mres_left_hdr_lbl.text = "我"
	if _mres_right_hdr_lbl != null:
		_mres_right_hdr_lbl.text = right_hdr_name

	if _mres_title_lbl != null:
		if is_mob:
			_mres_title_lbl.text = "本局胜利！" if player_won else ("%s拿下本局" % lose_opp_name)
			_mres_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if player_won else MobileUiTheme.STREET_ORANGE)
		else:
			_mres_title_lbl.text = "◆ 本局胜利！" if player_won else ("%s拿下本局" % lose_opp_name)
			_mres_title_lbl.add_theme_color_override("font_color", Color(0.32, 0.96, 0.68) if player_won else Color(1.0, 0.72, 0.34))
	var race_to := int(match_snapshot.get("race_to", 1))
	var p_frames := int(match_snapshot.get("player_frames", -1))
	var a_frames := int(match_snapshot.get("ai_frames", -1))
	if _mres_meta_lbl != null:
		if race_to > 1 and p_frames >= 0 and a_frames >= 0:
			_mres_meta_lbl.text = "总局分 %d : %d（抢 %d 局）  ·  难度：%s  ·  总杆：%d" % [p_frames, a_frames, race_to, diff_label, rounds]
		else:
			_mres_meta_lbl.text = "难度：%s   ·   总杆回合：%d" % [diff_label, rounds]
	if _mres_reason_lbl != null:
		_mres_reason_lbl.text = MobileUiTheme.sanitize_mobile_text(win_reason) if is_mob else win_reason
		_mres_reason_lbl.add_theme_color_override("font_color", Color(0.92, 0.97, 0.94) if player_won else Color(1.0, 0.86, 0.72))

	_populate_mres_extras(match_snapshot)

	if _mres_player_summary_lbl != null:
		var p_grp := str(match_snapshot.get("player_group_label", "未分色"))
		var p_shots := int(match_snapshot.get("player_shots", 0))
		var p_fouls := int(match_snapshot.get("player_fouls", 0))
		_mres_player_summary_lbl.text = "球组：%s\n击球：%d 杆\n犯规：%d 次" % [p_grp, p_shots, p_fouls]

	if _mres_ai_summary_lbl != null:
		var a_grp := str(match_snapshot.get("ai_group_label", "未分色"))
		var a_shots := int(match_snapshot.get("ai_shots", 0))
		var a_fouls := int(match_snapshot.get("ai_fouls", 0))
		_mres_ai_summary_lbl.text = "球组：%s\n击球：%d 杆\n犯规：%d 次" % [a_grp, a_shots, a_fouls]

	if _mres_record_lbl != null:
		var diff_w := 0
		var diff_l := 0
		var by_diff: Variant = pve_stats.get("by_difficulty", null)
		if by_diff is Dictionary and (by_diff as Dictionary).has(diff):
			var entry := (by_diff as Dictionary)[diff] as Dictionary
			diff_w = int(entry.get("wins", 0))
			diff_l = int(entry.get("losses", 0))
		else:
			diff_w = int(pve_stats.get("wins", 0))
			diff_l = int(pve_stats.get("losses", 0))
		_mres_record_lbl.text = "本难度战绩：%d 胜 · %d 负" % [diff_w, diff_l]

	if _mres_btn_row != null:
		for ch in _mres_btn_row.get_children():
			ch.queue_free()
		if is_mob:
			_mres_btn_row.add_child(_make_mob_btn("play", "再来一局", "lime", 15, func() -> void:
				pve_rematch_requested.emit(diff)
			))
			var alt_defs := [
				["easy", "切换轻松", "dark"],
				["medium", "挑战进阶", "cyan"],
				["hard", "挑战大师", "orange"],
			]
			for alt in alt_defs:
				var alt_diff: String = alt[0]
				if alt_diff == diff:
					continue
				var captured_diff := alt_diff
				_mres_btn_row.add_child(_make_mob_btn("target", str(alt[1]), str(alt[2]), 14, func() -> void:
					pve_rematch_requested.emit(captured_diff)
				))
			if bool(match_snapshot.get("can_replay_best_shot", false)):
				_mres_btn_row.add_child(_make_mob_btn("flame", "最佳神球回放", "cyan", 14, func() -> void:
					best_shot_replay_requested.emit()
				))
			if bool(match_snapshot.get("has_critical_miss", false)):
				_mres_btn_row.add_child(_make_mob_btn("reset", "重打关键失误杆", "orange", 14, func() -> void:
					retry_critical_miss_requested.emit()
				))
			_mres_btn_row.add_child(_make_mob_btn("menu", "返回主菜单", "ghost", 14, func() -> void:
				back_to_main_menu_requested.emit()
			))
		else:
			var rematch_btn := _make_accent_button("再来一局", Color(0.14, 0.58, 0.42), func() -> void:
				pve_rematch_requested.emit(diff)
			)
			_mres_btn_row.add_child(rematch_btn)

			var alt_defs := [
				["easy", "切换轻松"],
				["medium", "挑战进阶"],
				["hard", "挑战大师"],
			]
			for alt in alt_defs:
				var alt_diff: String = alt[0]
				if alt_diff == diff:
					continue
				var alt_label: String = alt[1]
				var captured_diff := alt_diff
				var alt_col := Color(0.16, 0.46, 0.62)
				if alt_diff == "medium":
					alt_col = Color(0.62, 0.44, 0.14)
				elif alt_diff == "hard":
					alt_col = Color(0.58, 0.22, 0.24)
				_mres_btn_row.add_child(_make_accent_button(alt_label, alt_col, func() -> void:
					pve_rematch_requested.emit(captured_diff)
				))

			if bool(match_snapshot.get("can_replay_best_shot", false)):
				var best_btn := _make_accent_button("▶ 最佳神球回放", Color(0.10, 0.50, 0.68), func() -> void:
					best_shot_replay_requested.emit()
				)
				var bs_st := best_btn.get_theme_stylebox("normal") as StyleBoxFlat
				if bs_st != null:
					bs_st.border_color = Color(1.0, 0.82, 0.30, 0.88)
					bs_st.set_border_width_all(2)
				_mres_btn_row.add_child(best_btn)

			if bool(match_snapshot.get("has_critical_miss", false)):
				_mres_btn_row.add_child(_make_accent_button("重打关键失误杆", Color(0.56, 0.38, 0.12), func() -> void:
					retry_critical_miss_requested.emit()
				))

			_mres_btn_row.add_child(_make_std_button("返回主菜单", func() -> void:
				back_to_main_menu_requested.emit()
			))

	if _match_result_view != null:
		_match_result_view.visible = true


func show_frame_result_modal(info: Dictionary) -> void:
	hide_all()
	var is_mob := _is_mobile_ui()
	var is_pvp := bool(info.get("is_pvp", false))
	_fres_is_pvp = is_pvp
	var player_won := bool(info.get("player_won", false))
	var p_frames := int(info.get("player_frames", 0))
	var a_frames := int(info.get("ai_frames", 0))
	if is_pvp:
		var local_side := int(info.get("local_side", 0))
		if info.has("winner_side"):
			player_won = (int(info.get("winner_side", -1)) == local_side)
		if info.has("local_frames"):
			p_frames = int(info.get("local_frames", p_frames))
		elif local_side == 1 and info.has("ai_frames"):
			var tmp_f := p_frames
			p_frames = a_frames
			a_frames = tmp_f
		if info.has("remote_frames"):
			a_frames = int(info.get("remote_frames", a_frames))
	elif info.has("winner_side"):
		player_won = (int(info.get("winner_side", -1)) == MatchMode.Side.PLAYER)
	var win_reason := str(info.get("win_reason", info.get("reason", "")))
	var race_to := maxi(1, int(info.get("race_to", 2)))
	var next_frame_num := int(info.get("next_frame", p_frames + a_frames + 1))
	_fres_next_frame_num = next_frame_num
	var opp_name := str(info.get("opponent_name", "对手")).strip_edges()
	if opp_name.is_empty():
		opp_name = "对手"
	var next_breaker := str(info.get("next_breaker_name", "")).strip_edges()
	if next_breaker.is_empty():
		var nb_side := int(info.get("next_breaker_side", 0))
		var my_side := int(info.get("local_side", MatchMode.Side.PLAYER)) if is_pvp else MatchMode.Side.PLAYER
		next_breaker = "你" if nb_side == my_side else opp_name

	if _fres_title_lbl != null:
		if is_mob:
			_fres_title_lbl.text = "本局拿下！" if player_won else ("%s赢下本局" % opp_name)
			_fres_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if player_won else MobileUiTheme.STREET_ORANGE)
		else:
			_fres_title_lbl.text = "◆ 本局拿下！" if player_won else ("%s赢下本局" % opp_name)
			_fres_title_lbl.add_theme_color_override("font_color", Color(0.32, 0.96, 0.68) if player_won else Color(1.0, 0.72, 0.34))
	if _fres_score_lbl != null:
		_fres_score_lbl.text = "你  %d : %d  %s（抢 %d 局）" % [p_frames, a_frames, opp_name, race_to]
	if _fres_reason_lbl != null:
		_fres_reason_lbl.text = MobileUiTheme.sanitize_mobile_text(win_reason) if is_mob else win_reason
		_fres_reason_lbl.visible = not win_reason.is_empty()

	var badge_txt := str(info.get("clear_badge", "")).strip_edges()
	if badge_txt.is_empty():
		if bool(info.get("is_break_and_run", false)):
			badge_txt = "炸清！" if is_mob else "★ 炸清！"
		elif bool(info.get("is_run_out", false)):
			badge_txt = "接清！" if is_mob else "★ 接清！"
	elif is_mob:
		badge_txt = MobileUiTheme.sanitize_mobile_text(badge_txt)
	if _fres_badge_lbl != null:
		_fres_badge_lbl.text = badge_txt
		_fres_badge_lbl.visible = not badge_txt.is_empty()

	if is_pvp:
		if _fres_retry_miss_btn != null:
			_fres_retry_miss_btn.visible = false
		if _fres_exit_btn != null:
			_fres_exit_btn.text = "离开房间"
		if _fres_next_btn != null:
			_fres_next_btn.custom_minimum_size = Vector2(238, 42)
		update_pvp_frame_ready(
			bool(info.get("local_ready", false)),
			bool(info.get("peer_ready", false)),
			next_frame_num
		)
	else:
		if _fres_retry_miss_btn != null:
			_fres_retry_miss_btn.visible = true
			var has_miss := bool(info.get("has_critical_miss", false))
			_fres_retry_miss_btn.disabled = not has_miss
			if not is_mob:
				_fres_retry_miss_btn.add_theme_color_override("font_color", Color(0.98, 0.94, 0.80) if has_miss else Color(0.50, 0.56, 0.62))
		if _fres_exit_btn != null:
			_fres_exit_btn.text = "返回菜单" if is_mob else "结束返回菜单"
		if _fres_next_lbl != null:
			_fres_next_lbl.text = "第 %d 局将由 %s 开球" % [next_frame_num, next_breaker]
			_fres_next_lbl.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN if is_mob else Color(0.68, 0.92, 1.0))
		if _fres_next_btn != null:
			_fres_next_btn.custom_minimum_size = Vector2(166, 42)
			_fres_next_btn.text = ("进入第 %d 局" % next_frame_num) if is_mob else ("▶ 进入第 %d 局" % next_frame_num)
			_fres_next_btn.disabled = false
			if is_mob:
				MobileUiTheme.style_cta_button(_fres_next_btn, "lime", 15)
			else:
				_apply_accent_button_style(_fres_next_btn, Color(0.14, 0.58, 0.42), false, Color(0.46, 0.86, 0.72))

	if _frame_result_view != null:
		_frame_result_view.visible = true


func update_pvp_frame_ready(local_ready: bool, peer_ready: bool, next_frame: int = 2) -> void:
	var is_mob := _is_mobile_ui()
	var use_next := maxi(2, next_frame)
	_fres_next_frame_num = use_next
	var btn_text := ("准备进入第 %d 局" % use_next) if is_mob else ("▶ 准备进入第 %d 局" % use_next)
	var btn_col := Color(0.10, 0.56, 0.46)
	var border_col := btn_col.lightened(0.34)
	var btn_dis := false
	var mob_variant := "lime"
	var status_text := "点击「准备进入第 %d 局」，双方就绪后自动开球" % use_next
	var status_col := MobileUiTheme.CYBER_CYAN if is_mob else Color(0.68, 0.92, 1.0)

	if local_ready and peer_ready:
		btn_text = "双方已就绪，正在开球…" if is_mob else "★ 双方已就绪，正在开球…"
		btn_col = Color(0.12, 0.52, 0.42)
		border_col = Color(0.38, 0.96, 0.74)
		btn_dis = true
		mob_variant = "cyan"
		status_text = ("双方已就绪，第 %d 局马上开球…" % use_next) if is_mob else ("★ 双方已就绪，第 %d 局马上开球…" % use_next)
		status_col = MobileUiTheme.NEON_LIME if is_mob else Color(0.38, 0.96, 0.74)
	elif local_ready and not peer_ready:
		btn_text = "已准备（等待对手…）" if is_mob else "✓ 已准备（等待对手…）"
		btn_col = Color(0.18, 0.30, 0.38)
		border_col = btn_col.lightened(0.18)
		btn_dis = true
		mob_variant = "dark"
		status_text = "你已准备第 %d 局，等待对手播放完毕并准备…" % use_next
		status_col = MobileUiTheme.STREET_ORANGE if is_mob else Color(1.0, 0.84, 0.32)
	elif not local_ready and peer_ready:
		btn_text = ("对手已就绪 · 进入第 %d 局" % use_next) if is_mob else ("▶ 对手已就绪 · 进入第 %d 局" % use_next)
		btn_col = Color(0.20, 0.60, 0.34)
		border_col = Color(1.0, 0.84, 0.30)
		btn_dis = false
		mob_variant = "lime"
		status_text = "对手已准备就绪，等你点击进入第 %d 局！" % use_next
		status_col = MobileUiTheme.NEON_LIME if is_mob else Color(0.38, 0.96, 0.74)

	if _fres_next_btn != null:
		_fres_next_btn.text = btn_text
		_fres_next_btn.disabled = btn_dis
		if is_mob:
			MobileUiTheme.style_cta_button(_fres_next_btn, mob_variant, 15)
		else:
			_apply_accent_button_style(_fres_next_btn, btn_col, btn_dis, border_col)
	if _fres_next_lbl != null:
		_fres_next_lbl.text = status_text
		_fres_next_lbl.add_theme_color_override("font_color", status_col)


func _apply_accent_button_style(btn: Button, base_col: Color, is_disabled: bool, border_col: Color) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = base_col
	normal.border_color = border_col
	normal.set_border_width_all(2 if (border_col.r > 0.85 and border_col.g > 0.75 and not is_disabled) else 1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("disabled", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = base_col if is_disabled else base_col.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	var fcol := Color(0.76, 0.86, 0.92) if is_disabled else Color(0.98, 0.99, 1.0)
	btn.add_theme_color_override("font_color", fcol)
	btn.add_theme_color_override("font_hover_color", fcol)
	btn.add_theme_color_override("font_pressed_color", fcol)
	btn.add_theme_color_override("font_disabled_color", fcol)


func _populate_mres_extras(match_snapshot: Dictionary) -> void:
	if _mres_extra_box == null:
		return
	var is_mob := _is_mobile_ui()
	for ch in _mres_extra_box.get_children():
		_mres_extra_box.remove_child(ch)
		ch.queue_free()

	var items: Array[String] = []
	if match_snapshot.has("pot_rate") or match_snapshot.has("player_pot_rate"):
		var pr := float(match_snapshot.get("pot_rate", match_snapshot.get("player_pot_rate", 0.0)))
		items.append("进球杆 %.1f%%" % (pr * 100.0 if pr <= 1.0 else pr))
	if match_snapshot.has("max_run") or match_snapshot.has("player_max_run"):
		var mr := int(match_snapshot.get("max_run", match_snapshot.get("player_max_run", 0)))
		items.append("最高连杆 %d" % mr)
	var badge := str(match_snapshot.get("clear_badge", "")).strip_edges()
	if badge.is_empty():
		if bool(match_snapshot.get("is_break_and_run", false)):
			badge = "炸清" if is_mob else "★ 炸清"
		elif bool(match_snapshot.get("is_run_out", false)):
			badge = "接清" if is_mob else "★ 接清"
	elif is_mob:
		badge = MobileUiTheme.sanitize_mobile_text(badge)
	if not badge.is_empty():
		items.append(badge)

	if not items.is_empty():
		var hl_lbl := _make_label(" · ".join(items), 13, MobileUiTheme.CYBER_CYAN if is_mob else Color(0.76, 0.94, 1.0))
		hl_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_mres_extra_box.add_child(hl_lbl)

	var rank_up := str(match_snapshot.get("rank_up_text", "")).strip_edges()
	if rank_up.is_empty() and not str(match_snapshot.get("promoted_rank_name", "")).strip_edges().is_empty():
		rank_up = ("段位晋升：%s" if is_mob else "★ 段位晋升：%s") % str(match_snapshot.get("promoted_rank_name", ""))
	elif is_mob:
		rank_up = MobileUiTheme.sanitize_mobile_text(rank_up)
	if not rank_up.is_empty():
		var rp := _make_scheme_or_glass_panel(MobileUiTheme.BG_ELEVATED, MobileUiTheme.NEON_LIME, Color(0.22, 0.16, 0.04, 0.94), Color(1.0, 0.82, 0.30, 0.85), 8, 6)
		var r_lbl := _make_label(rank_up, 13, MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.90, 0.44))
		r_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		rp.add_child(r_lbl)
		_mres_extra_box.add_child(rp)

	if bool(match_snapshot.get("can_replay_best_shot", false)):
		var bs_lbl_txt := str(match_snapshot.get("best_shot_label", "")).strip_edges()
		if not bs_lbl_txt.is_empty():
			var bs_lbl := _make_label(("最佳神球：%s" if is_mob else "★ 最佳神球：%s") % bs_lbl_txt, 13, MobileUiTheme.CYBER_CYAN if is_mob else Color(0.46, 0.94, 1.0))
			bs_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			_mres_extra_box.add_child(bs_lbl)

	_mres_extra_box.visible = (_mres_extra_box.get_child_count() > 0)


func show_ghost_frame_result(info: Dictionary) -> void:
	hide_all()
	var is_mob := _is_mobile_ui()
	var cleared := bool(info.get("player_won", info.get("cleared", false)))
	var is_practice := bool(info.get("is_practice", false))
	var p_frames := int(info.get("player_frames", 0))
	var g_frames := int(info.get("ghost_frames", info.get("ai_frames", 0)))
	var race_to := maxi(1, int(info.get("race_to", 3)))
	var balls_cleared := int(info.get("balls_cleared", info.get("cleared_balls", 0)))
	var total_balls := maxi(1, int(info.get("total_balls", info.get("ball_count", 3))))
	var next_frame_num := int(info.get("next_frame", p_frames + g_frames + 1))
	var miss_reason := str(info.get("miss_reason", info.get("win_reason", info.get("reason", "")))).strip_edges()

	if _gfres_title_lbl != null:
		if is_mob:
			if is_practice:
				_gfres_title_lbl.text = "练习局清台成功!" if cleared else "练习局断杆"
			else:
				_gfres_title_lbl.text = "本局清台成功!" if cleared else "本局断杆 · 幽灵拿 1 局"
			_gfres_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if cleared else MobileUiTheme.STREET_ORANGE)
		else:
			if is_practice:
				_gfres_title_lbl.text = "◆ 练习局清台成功!" if cleared else "◆ 练习局断杆"
			else:
				_gfres_title_lbl.text = "◆ 本局清台成功!" if cleared else "◆ 本局断杆 · 幽灵拿 1 局"
			_gfres_title_lbl.add_theme_color_override("font_color", Color(0.32, 0.96, 0.68) if cleared else Color(1.0, 0.72, 0.34))

	if _gfres_score_lbl != null:
		if is_practice:
			_gfres_score_lbl.text = "单局自由练习"
			_gfres_score_lbl.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN if is_mob else Color(0.46, 0.90, 1.0))
		else:
			_gfres_score_lbl.text = "你  %d : %d  幽灵（抢 %d 局）" % [p_frames, g_frames, race_to]
			_gfres_score_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.86, 0.32))

	if _gfres_progress_lbl != null:
		_gfres_progress_lbl.text = "本局已清 %d / %d 球" % [balls_cleared, total_balls]

	if _gfres_reason_lbl != null:
		_gfres_reason_lbl.text = MobileUiTheme.sanitize_mobile_text(miss_reason) if is_mob else miss_reason
		_gfres_reason_lbl.visible = not miss_reason.is_empty()

	if _gfres_rule_lbl != null:
		if cleared:
			_gfres_rule_lbl.visible = false
		elif is_practice:
			_gfres_rule_lbl.text = "提示：练习局不计认证胜负，可继续打完残局或重新开局。"
			_gfres_rule_lbl.visible = true
		else:
			_gfres_rule_lbl.text = "规则：幽灵模式需一杆连续清完台面所有球（含黑八）才算赢本局，未进球即失 1 局。"
			_gfres_rule_lbl.visible = true

	if _gfres_btn_row != null:
		for ch in _gfres_btn_row.get_children():
			ch.queue_free()
		if is_mob:
			if is_practice:
				if not cleared:
					_gfres_btn_row.add_child(_make_mob_btn("play", "继续打完本局", "lime", 14, func() -> void:
						ghost_continue_practice_requested.emit()
					))
				_gfres_btn_row.add_child(_make_mob_btn("reset", "再来一局", "cyan", 14, func() -> void:
					ghost_rematch_requested.emit()
				))
				_gfres_btn_row.add_child(_make_mob_btn("menu", "返回菜单", "ghost", 14, func() -> void:
					back_to_main_menu_requested.emit()
				))
			else:
				_gfres_btn_row.add_child(_make_mob_btn("play", "继续第 %d 局" % next_frame_num, "lime", 15, func() -> void:
					ghost_next_frame_requested.emit()
				))
				var has_miss := bool(info.get("has_critical_miss", false))
				var retry_m := _make_mob_btn("target", "单杆沙盒练此球", "orange", 14, func() -> void:
					retry_critical_miss_requested.emit()
				)
				retry_m.disabled = not has_miss
				_gfres_btn_row.add_child(retry_m)
				_gfres_btn_row.add_child(_make_mob_btn("menu", "返回菜单", "ghost", 14, func() -> void:
					back_to_main_menu_requested.emit()
				))
		elif is_practice:
			if not cleared:
				var cont_btn := _make_accent_button("▶ 继续打完本局", Color(0.14, 0.56, 0.42), func() -> void:
					ghost_continue_practice_requested.emit()
				)
				cont_btn.custom_minimum_size = Vector2(152, 40)
				_gfres_btn_row.add_child(cont_btn)
			var again_btn := _make_accent_button("再来一局", Color(0.12, 0.48, 0.68), func() -> void:
				ghost_rematch_requested.emit()
			)
			again_btn.custom_minimum_size = Vector2(118, 40)
			_gfres_btn_row.add_child(again_btn)
			var back_btn := _make_std_button("返回菜单", func() -> void:
				back_to_main_menu_requested.emit()
			)
			back_btn.custom_minimum_size = Vector2(108, 40)
			_gfres_btn_row.add_child(back_btn)
		else:
			var next_btn := _make_accent_button("▶ 继续第 %d 局（开新阵）" % next_frame_num, Color(0.14, 0.58, 0.42), func() -> void:
				ghost_next_frame_requested.emit()
			)
			next_btn.custom_minimum_size = Vector2(218, 40)
			_gfres_btn_row.add_child(next_btn)

			var has_miss := bool(info.get("has_critical_miss", false))
			var retry_btn := _make_accent_button("单杆沙盒练此球", Color(0.56, 0.38, 0.12), func() -> void:
				retry_critical_miss_requested.emit()
			)
			retry_btn.custom_minimum_size = Vector2(158, 40)
			retry_btn.disabled = not has_miss
			retry_btn.add_theme_color_override("font_color", Color(0.98, 0.94, 0.80) if has_miss else Color(0.50, 0.56, 0.62))
			_gfres_btn_row.add_child(retry_btn)

			var exit_btn := _make_std_button("返回菜单", func() -> void:
				back_to_main_menu_requested.emit()
			)
			exit_btn.custom_minimum_size = Vector2(108, 40)
			_gfres_btn_row.add_child(exit_btn)

	if _ghost_frame_result_view != null:
		_ghost_frame_result_view.visible = true


func show_sandbox_mastered_modal(info: Dictionary = {}) -> void:
	hide_all()
	var is_mob := _is_mobile_ui()
	var hits := maxi(1, int(info.get("hits", info.get("consecutive_hits", 3))))
	var target := maxi(hits, int(info.get("target", 3)))
	var return_label := str(info.get("return_label", "")).strip_edges()
	if return_label.is_empty():
		return_label = "返回原对局继续" if is_mob else "▶ 返回原对局继续"
	elif is_mob:
		return_label = MobileUiTheme.sanitize_mobile_text(return_label)

	if _sbm_title_lbl != null:
		_sbm_title_lbl.text = ("此杆已掌握（连进 %d / %d）!" if is_mob else "★ 此杆已掌握（连进 %d / %d）!") % [hits, target]
	if _sbm_body_lbl != null:
		_sbm_body_lbl.text = (
			"你已连续 %d 次打进刚才失误的那一杆！\n"
			+ "单杆练习沙盒仅用于反复练习同一杆，不会推进正式对局或改变比分。"
		) % hits
	if _sbm_return_btn != null:
		_sbm_return_btn.text = return_label

	if _sandbox_mastered_view != null:
		_sandbox_mastered_view.visible = true


func show_ghost_series_result(info: Dictionary) -> void:
	hide_all()
	var is_mob := _is_mobile_ui()
	var player_won := bool(info.get("player_won", false))
	var mode := str(info.get("mode", "certified")).to_lower()
	var ball_count := maxi(1, int(info.get("ball_count", 3)))
	var p_frames := int(info.get("player_frames", 0))
	var g_frames := int(info.get("ghost_frames", info.get("ai_frames", 0)))
	var race_to := maxi(1, int(info.get("race_to", 3)))
	var best_cleared := int(info.get("best_frame_cleared", info.get("max_cleared", 0)))
	var miss_summary := str(info.get("miss_summary", info.get("reason", ""))).strip_edges()

	var headline := str(info.get("headline", "")).strip_edges()
	if headline.is_empty():
		if player_won:
			if mode == "daily_first":
				headline = "每日幽灵首战告捷!" if is_mob else "◆ 每日幽灵首战告捷!"
			elif mode == "daily_best":
				headline = "今日最佳挑战通关!" if is_mob else "◆ 今日最佳挑战通关!"
			else:
				headline = ("%d 球幽灵认证通关!" if is_mob else "★ %d 球幽灵认证通关!") % ball_count
		else:
			headline = "本次挑战未通关"
	elif is_mob:
		headline = MobileUiTheme.sanitize_mobile_text(headline)

	if _gsres_title_lbl != null:
		_gsres_title_lbl.text = headline
		_gsres_title_lbl.add_theme_color_override("font_color", (MobileUiTheme.NEON_LIME if player_won else MobileUiTheme.STREET_ORANGE) if is_mob else (Color(1.0, 0.86, 0.28) if player_won else Color(1.0, 0.68, 0.36)))

	if _gsres_score_lbl != null:
		_gsres_score_lbl.text = "最终比分  %d : %d（抢 %d 局）" % [p_frames, g_frames, race_to]

	if _gsres_progress_lbl != null:
		_gsres_progress_lbl.text = "单局最高清球：%d / %d 球" % [best_cleared, ball_count]

	if _gsres_unlock_box != null:
		for ch in _gsres_unlock_box.get_children():
			_gsres_unlock_box.remove_child(ch)
			ch.queue_free()
		var unlock_lines: Array[String] = []
		for key in ["unlock_text", "rank_up_text", "honor_text", "daily_summary_text"]:
			var val := str(info.get(key, "")).strip_edges()
			if not val.is_empty():
				unlock_lines.append(MobileUiTheme.sanitize_mobile_text(val) if is_mob else val)
		if info.has("best_shot_label") and bool(info.get("can_replay_best_shot", false)):
			var bs_txt := str(info.get("best_shot_label", "")).strip_edges()
			if not bs_txt.is_empty():
				unlock_lines.append(("最佳神球：%s" if is_mob else "★ 最佳神球：%s") % bs_txt)
		for line in unlock_lines:
			var rp := _make_scheme_or_glass_panel(MobileUiTheme.BG_ELEVATED, MobileUiTheme.NEON_LIME, Color(0.20, 0.15, 0.04, 0.94), Color(1.0, 0.82, 0.30, 0.80), 8, 6)
			var rl := _make_label(line, 13, MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.90, 0.44))
			rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			rp.add_child(rl)
			_gsres_unlock_box.add_child(rp)
		_gsres_unlock_box.visible = not unlock_lines.is_empty()

	if _gsres_reason_lbl != null:
		_gsres_reason_lbl.text = MobileUiTheme.sanitize_mobile_text(miss_summary) if is_mob else miss_summary
		_gsres_reason_lbl.visible = not miss_summary.is_empty()

	if _gsres_btn_row != null:
		for ch in _gsres_btn_row.get_children():
			ch.queue_free()
		if is_mob:
			if bool(info.get("can_replay_best_shot", false)):
				_gsres_btn_row.add_child(_make_mob_btn("flame", "最佳神球回放", "cyan", 14, func() -> void:
					best_shot_replay_requested.emit()
				))
			if not player_won and bool(info.get("has_failed_layout", false)):
				_gsres_btn_row.add_child(_make_mob_btn("reset", "练习重练失败局", "orange", 14, func() -> void:
					ghost_retry_failed_in_practice_requested.emit()
				))
			_gsres_btn_row.add_child(_make_mob_btn("play", "再来一场", "lime", 15, func() -> void:
				ghost_rematch_requested.emit()
			))
			_gsres_btn_row.add_child(_make_mob_btn("ghost", "幽灵大厅", "dark", 14, func() -> void:
				ghost_challenge_requested.emit()
			))
			_gsres_btn_row.add_child(_make_mob_btn("menu", "主菜单", "ghost", 14, func() -> void:
				back_to_main_menu_requested.emit()
			))
		else:
			if bool(info.get("can_replay_best_shot", false)):
				var bs_btn := _make_accent_button("▶ 最佳神球回放", Color(0.10, 0.50, 0.68), func() -> void:
					best_shot_replay_requested.emit()
				)
				var bs_st := bs_btn.get_theme_stylebox("normal") as StyleBoxFlat
				if bs_st != null:
					bs_st.border_color = Color(1.0, 0.82, 0.30, 0.88)
					bs_st.set_border_width_all(2)
				_gsres_btn_row.add_child(bs_btn)

			if not player_won and bool(info.get("has_failed_layout", false)):
				var retry_failed_btn := _make_accent_button("▶ 练习模式重练失败局", Color(0.64, 0.42, 0.12), func() -> void:
					ghost_retry_failed_in_practice_requested.emit()
				)
				_gsres_btn_row.add_child(retry_failed_btn)

			_gsres_btn_row.add_child(_make_accent_button("再来一场", Color(0.14, 0.56, 0.42), func() -> void:
				ghost_rematch_requested.emit()
			))
			_gsres_btn_row.add_child(_make_std_button("返回幽灵大厅", func() -> void:
				ghost_challenge_requested.emit()
			))
			_gsres_btn_row.add_child(_make_std_button("返回主菜单", func() -> void:
				back_to_main_menu_requested.emit()
			))

	if _ghost_series_result_view != null:
		_ghost_series_result_view.visible = true


func show_pvp_match_result(
	match_snapshot: Dictionary,
	pvp_stats: Dictionary,
	local_ready: bool = false,
	peer_ready: bool = false
) -> void:
	hide_all()
	var is_mob := _is_mobile_ui()
	var winner_side := int(match_snapshot.get("winner_side", -1))
	var local_side := int(match_snapshot.get("local_side", 0))
	var local_won := (winner_side == local_side)
	var win_reason := str(match_snapshot.get("win_reason", ""))
	var rounds := maxi(1, int(match_snapshot.get("turn_index", 1)) - 1)
	var local_name := str(match_snapshot.get("local_name", "我"))
	var remote_name := str(match_snapshot.get("remote_name", "对手"))

	if _mres_left_hdr_lbl != null:
		_mres_left_hdr_lbl.text = local_name
	if _mres_right_hdr_lbl != null:
		_mres_right_hdr_lbl.text = remote_name

	if _mres_title_lbl != null:
		if is_mob:
			_mres_title_lbl.text = "联机胜利！" if local_won else "对手拿下本局"
			_mres_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if local_won else MobileUiTheme.STREET_ORANGE)
		else:
			_mres_title_lbl.text = "◆ 联机胜利！" if local_won else "对手拿下本局"
			_mres_title_lbl.add_theme_color_override("font_color", Color(0.32, 0.96, 0.68) if local_won else Color(1.0, 0.72, 0.34))
	if _mres_meta_lbl != null:
		_mres_meta_lbl.text = "模式：局域网 PVP   ·   总杆回合：%d" % rounds
	if _mres_reason_lbl != null:
		_mres_reason_lbl.text = MobileUiTheme.sanitize_mobile_text(win_reason) if is_mob else win_reason
		_mres_reason_lbl.add_theme_color_override("font_color", Color(0.92, 0.97, 0.94) if local_won else Color(1.0, 0.86, 0.72))

	_populate_mres_extras(match_snapshot)

	var is_local_p0 := (local_side == 0)
	if _mres_player_summary_lbl != null:
		var l_grp := str(match_snapshot.get("local_group_label", match_snapshot.get("player_group_label" if is_local_p0 else "ai_group_label", "未分色")))
		var l_shots := int(match_snapshot.get("local_shots", match_snapshot.get("player_shots" if is_local_p0 else "ai_shots", 0)))
		var l_fouls := int(match_snapshot.get("local_fouls", match_snapshot.get("player_fouls" if is_local_p0 else "ai_fouls", 0)))
		_mres_player_summary_lbl.text = "球组：%s\n击球：%d 杆\n犯规：%d 次" % [l_grp, l_shots, l_fouls]

	if _mres_ai_summary_lbl != null:
		var r_grp := str(match_snapshot.get("remote_group_label", match_snapshot.get("ai_group_label" if is_local_p0 else "player_group_label", "未分色")))
		var r_shots := int(match_snapshot.get("remote_shots", match_snapshot.get("ai_shots" if is_local_p0 else "player_shots", 0)))
		var r_fouls := int(match_snapshot.get("remote_fouls", match_snapshot.get("ai_fouls" if is_local_p0 else "player_fouls", 0)))
		_mres_ai_summary_lbl.text = "球组：%s\n击球：%d 杆\n犯规：%d 次" % [r_grp, r_shots, r_fouls]

	if _mres_record_lbl != null:
		var w := int(pvp_stats.get("wins", 0))
		var l := int(pvp_stats.get("losses", 0))
		_mres_record_lbl.text = "联机总战绩：%d 胜 · %d 负" % [w, l]

	if _mres_btn_row != null:
		for ch in _mres_btn_row.get_children():
			ch.queue_free()
		if is_mob:
			_mres_pvp_rematch_btn = _make_mob_btn("play", "再来一局", "lime", 15, func() -> void:
				pvp_rematch_requested.emit()
			)
			_mres_pvp_rematch_btn.custom_minimum_size = Vector2(210, 44)
			_mres_btn_row.add_child(_mres_pvp_rematch_btn)
			update_pvp_rematch_status(local_ready, peer_ready)

			var back_m := _make_mob_btn("menu", "返回主菜单", "ghost", 14, func() -> void:
				back_to_main_menu_requested.emit()
			)
			back_m.custom_minimum_size = Vector2(130, 44)
			_mres_btn_row.add_child(back_m)
		else:
			_mres_pvp_rematch_btn = _make_accent_button("再来一局", Color(0.14, 0.58, 0.42), func() -> void:
				pvp_rematch_requested.emit()
			)
			_mres_pvp_rematch_btn.custom_minimum_size = Vector2(210, 42)
			_mres_btn_row.add_child(_mres_pvp_rematch_btn)
			update_pvp_rematch_status(local_ready, peer_ready)

			var back_btn := _make_std_button("返回主菜单", func() -> void:
				back_to_main_menu_requested.emit()
			)
			back_btn.custom_minimum_size = Vector2(126, 42)
			_mres_btn_row.add_child(back_btn)

	if _match_result_view != null:
		_match_result_view.visible = true


func update_pvp_rematch_status(local_ready: bool, peer_ready: bool) -> void:
	if _mres_pvp_rematch_btn == null:
		return
	var text := "再来一局"
	var col := Color(0.14, 0.58, 0.42)
	var mob_variant := "lime"
	var dis := false
	if local_ready and peer_ready:
		text = "双方已就绪，正在开局…"
		col = Color(0.14, 0.58, 0.42)
		mob_variant = "cyan"
		dis = true
	elif local_ready:
		text = "已请求再战，等待对方…"
		col = Color(0.18, 0.34, 0.44)
		mob_variant = "dark"
		dis = true
	elif peer_ready:
		text = "对方请求再战 · 点击开局"
		col = Color(0.14, 0.58, 0.78)
		mob_variant = "cyan"
		dis = false

	_mres_pvp_rematch_btn.text = text
	_mres_pvp_rematch_btn.disabled = dis
	if _is_mobile_ui():
		MobileUiTheme.style_cta_button(_mres_pvp_rematch_btn, mob_variant, 15)
		return
	var normal := StyleBoxFlat.new()
	normal.bg_color = col
	normal.border_color = col.lightened(0.18 if dis else 0.34)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	_mres_pvp_rematch_btn.add_theme_stylebox_override("normal", normal)
	_mres_pvp_rematch_btn.add_theme_stylebox_override("disabled", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = col if dis else col.lightened(0.12)
	_mres_pvp_rematch_btn.add_theme_stylebox_override("hover", hover)
	_mres_pvp_rematch_btn.add_theme_stylebox_override("pressed", hover)
	var fcol := Color(0.76, 0.86, 0.92) if dis else Color(0.98, 0.99, 1.0)
	_mres_pvp_rematch_btn.add_theme_color_override("font_color", fcol)
	_mres_pvp_rematch_btn.add_theme_color_override("font_disabled_color", fcol)


func _build_main_menu() -> void:
	if _is_mobile_ui():
		_build_main_menu_mobile()
		return
	_main_menu_view = Control.new()
	_main_menu_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main_menu_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_main_menu_view)

	# Subtle radial vignette dark scrim so the live orbiting Xingpai table gleams behind crisp typography.
	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.02, 0.035, 0.055, 0.42)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_main_menu_view.add_child(scrim)

	# Compact top-right profile rank badge button.
	_profile_btn = _make_accent_button("◆ L1 初入球房", Color(0.10, 0.16, 0.24), func() -> void:
		open_profile_requested.emit()
	)
	_profile_btn.name = "MainMenuProfileBtn"
	_profile_btn.anchor_left = 1.0
	_profile_btn.anchor_right = 1.0
	_profile_btn.anchor_top = 0.0
	_profile_btn.anchor_bottom = 0.0
	_profile_btn.offset_left = -202
	_profile_btn.offset_right = -24
	_profile_btn.offset_top = 18
	_profile_btn.offset_bottom = 54
	var pb_st := StyleBoxFlat.new()
	pb_st.bg_color = Color(0.068, 0.098, 0.138, 0.90)
	pb_st.border_color = Color(0.96, 0.78, 0.30, 0.72)
	pb_st.set_border_width_all(1)
	pb_st.set_corner_radius_all(18)
	pb_st.content_margin_left = 14
	pb_st.content_margin_right = 14
	pb_st.content_margin_top = 6
	pb_st.content_margin_bottom = 6
	_profile_btn.add_theme_stylebox_override("normal", pb_st)
	var pb_hv := pb_st.duplicate() as StyleBoxFlat
	pb_hv.bg_color = pb_st.bg_color.lightened(0.12)
	_profile_btn.add_theme_stylebox_override("hover", pb_hv)
	_profile_btn.add_theme_stylebox_override("pressed", pb_hv)
	_profile_btn.add_theme_color_override("font_color", Color(1.0, 0.90, 0.56))
	_main_menu_view.add_child(_profile_btn)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main_menu_view.add_child(center)

	var vbox := VBoxContainer.new()
	_main_vbox = vbox
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_theme_constant_override("separation", 20)
	center.add_child(vbox)

	# Title block.
	var title_box := VBoxContainer.new()
	title_box.alignment = BoxContainer.ALIGNMENT_CENTER
	title_box.add_theme_constant_override("separation", 8)
	vbox.add_child(title_box)

	var title := _make_label("中式八球物理学院", 46, Color(0.97, 0.98, 1.0))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_box.add_child(title)

	var sub := _make_label("高拟真 C++20 物理引擎 · 星牌圆弧袋口 · 15 关进阶课程", 17, Color(0.76, 0.88, 0.94))
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_box.add_child(sub)

	var eq_center := CenterContainer.new()
	eq_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_box.add_child(eq_center)
	var eq_pill := _make_glass_panel(Color(0.048, 0.095, 0.128, 0.82), Color(0.96, 0.78, 0.30, 0.48), 14, 10)
	eq_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var eq_st := eq_pill.get_theme_stylebox("panel") as StyleBoxFlat
	if eq_st != null:
		eq_st.content_margin_left = 14
		eq_st.content_margin_right = 14
		eq_st.content_margin_top = 4
		eq_st.content_margin_bottom = 4
	_equipment_summary_lbl = _make_label("◆ 星牌标准赛台 · 经典硬枫木杆 · 中硬皮头", 13, Color(0.98, 0.90, 0.64))
	_equipment_summary_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	eq_pill.add_child(_equipment_summary_lbl)
	eq_center.add_child(eq_pill)

	# Four equal-height dark-glass mode cards (1x4 responsive row).
	var cards_row := HBoxContainer.new()
	cards_row.alignment = BoxContainer.ALIGNMENT_CENTER
	cards_row.add_theme_constant_override("separation", 14)
	_main_cards_row = cards_row
	_main_menu_cards.clear()
	vbox.add_child(cards_row)

	# Card 1: Academy Challenges.
	var card_ch := _make_glass_panel(Color(0.048, 0.078, 0.112, 0.90), Color(0.28, 0.84, 0.72, 0.65), 14, 16)
	card_ch.custom_minimum_size = Vector2(280, 254)
	_main_menu_cards.append(card_ch)
	cards_row.add_child(card_ch)
	var ch_v := VBoxContainer.new()
	ch_v.add_theme_constant_override("separation", 8)
	card_ch.add_child(ch_v)
	ch_v.add_child(_make_label("◎ 单球教学挑战", 19, Color(0.98, 0.99, 1.0)))
	var ch_desc := _make_label("初级基本杆法 · 吃库加塞 · 贴库抬杆\n翻袋组合 · 三大经典绝杀名场面", 13, Color(0.76, 0.86, 0.92))
	ch_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	ch_v.add_child(ch_desc)
	_hero_progress_lbl = _make_label("已完成 0 / 15 关   ★ 0 / 45", 14, Color(1.0, 0.84, 0.28))
	ch_v.add_child(_hero_progress_lbl)
	_hero_master_lbl = _make_label("★ 大师金章 0 / 15", 13, Color(1.0, 0.78, 0.32))
	ch_v.add_child(_hero_master_lbl)
	var spacer1 := Control.new()
	spacer1.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ch_v.add_child(spacer1)
	var btn_ch := _make_accent_button("进入课程路线", Color(0.14, 0.58, 0.44), func() -> void: open_stage_select_requested.emit())
	btn_ch.custom_minimum_size = Vector2(0, 42)
	ch_v.add_child(btn_ch)

	# Card 2: Tour Challenge & PVE AI Match (keeps quick 3-tier buttons intact).
	var card_pve := _make_glass_panel(Color(0.068, 0.060, 0.044, 0.92), Color(0.98, 0.78, 0.28, 0.85), 14, 15)
	var pve_style := card_pve.get_theme_stylebox("panel") as StyleBoxFlat
	if pve_style != null:
		pve_style.set_border_width_all(2)
	card_pve.custom_minimum_size = Vector2(280, 274)
	_main_menu_cards.append(card_pve)
	cards_row.add_child(card_pve)
	var pve_v := VBoxContainer.new()
	pve_v.add_theme_constant_override("separation", 6)
	card_pve.add_child(pve_v)
	pve_v.add_child(_make_label("◆ 球房踢馆 & AI 对战", 18, Color(1.0, 0.92, 0.62)))
	var pve_desc := _make_label("5 站球房巡回挑战 · 自定义场地抢局", 12, Color(0.90, 0.86, 0.76))
	pve_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pve_v.add_child(pve_desc)
	_hero_tour_progress_lbl = _make_label("踢馆进度 0 / 5 站", 13, Color(0.46, 0.96, 0.78))
	pve_v.add_child(_hero_tour_progress_lbl)
	_hero_pve_stats_lbl = _make_label("对战战绩：0 胜 · 0 负", 13, Color(1.0, 0.82, 0.34))
	pve_v.add_child(_hero_pve_stats_lbl)
	var btn_tour := _make_accent_button("▶ 球房踢馆", Color(0.72, 0.48, 0.12), func() -> void:
		open_tour_select_requested.emit()
	)
	btn_tour.custom_minimum_size = Vector2(0, 38)
	pve_v.add_child(btn_tour)
	var spacer_pve := Control.new()
	spacer_pve.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pve_v.add_child(spacer_pve)
	pve_v.add_child(_make_label("快速对战：", 11, Color(0.84, 0.80, 0.70)))
	var pve_quick_row := HBoxContainer.new()
	pve_quick_row.add_theme_constant_override("separation", 6)
	pve_v.add_child(pve_quick_row)
	var diff_defs := [
		["easy", "轻松", Color(0.14, 0.48, 0.34)],
		["medium", "进阶", Color(0.66, 0.44, 0.12)],
		["hard", "大师", Color(0.58, 0.20, 0.22)],
	]
	for dd in diff_defs:
		var d_key: String = dd[0]
		var d_btn := _make_accent_button(dd[1], dd[2], func() -> void:
			enter_pve_match_requested.emit(d_key)
		)
		d_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		d_btn.custom_minimum_size = Vector2(0, 30)
		d_btn.add_theme_font_size_override("font_size", 13)
		var d_st := d_btn.get_theme_stylebox("normal") as StyleBoxFlat
		if d_st != null:
			d_st.content_margin_left = 6
			d_st.content_margin_right = 6
			d_st.content_margin_top = 4
			d_st.content_margin_bottom = 4
			var d_hv := d_st.duplicate() as StyleBoxFlat
			d_hv.bg_color = (dd[2] as Color).lightened(0.12)
			d_btn.add_theme_stylebox_override("hover", d_hv)
			d_btn.add_theme_stylebox_override("pressed", d_hv)
		pve_quick_row.add_child(d_btn)

	# Card 3: LAN PVP Match.
	var card_pvp := _make_glass_panel(Color(0.042, 0.082, 0.126, 0.92), Color(0.26, 0.86, 1.0, 0.85), 14, 16)
	var pvp_style := card_pvp.get_theme_stylebox("panel") as StyleBoxFlat
	if pvp_style != null:
		pvp_style.set_border_width_all(2)
	card_pvp.custom_minimum_size = Vector2(280, 254)
	_main_menu_cards.append(card_pvp)
	cards_row.add_child(card_pvp)
	var pvp_v := VBoxContainer.new()
	pvp_v.add_theme_constant_override("separation", 8)
	card_pvp.add_child(pvp_v)
	pvp_v.add_child(_make_label("★ 局域网联机 PVP", 19, Color(0.56, 0.94, 1.0)))
	var pvp_desc := _make_label("同 Wi-Fi / 热点好友对战\n自动发现 · IP 直连 · 语音提醒", 13, Color(0.78, 0.90, 0.96))
	pvp_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	pvp_v.add_child(pvp_desc)
	_hero_pvp_stats_lbl = _make_label("联机战绩：0 胜 · 0 负", 14, Color(0.42, 0.90, 1.0))
	pvp_v.add_child(_hero_pvp_stats_lbl)
	var spacer_pvp := Control.new()
	spacer_pvp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pvp_v.add_child(spacer_pvp)
	var btn_pvp := _make_accent_button("进入联机大厅", Color(0.10, 0.56, 0.78), func() -> void: open_lan_lobby_requested.emit())
	btn_pvp.custom_minimum_size = Vector2(0, 42)
	pvp_v.add_child(btn_pvp)

	# Card 4: Playing the Ghost & Free Play.
	var card_fp := _make_glass_panel(Color(0.048, 0.078, 0.112, 0.90), Color(0.32, 0.68, 0.94, 0.65), 14, 15)
	card_fp.custom_minimum_size = Vector2(280, 274)
	_main_menu_cards.append(card_fp)
	cards_row.add_child(card_fp)
	var fp_v := VBoxContainer.new()
	fp_v.add_theme_constant_override("separation", 7)
	card_fp.add_child(fp_v)
	fp_v.add_child(_make_label("◉ 幽灵清台 & 自由练球", 18, Color(0.98, 0.99, 1.0)))
	var fp_desc := _make_label("抢 3 幽灵认证 · 每日挑战 · 自由物理沙盒", 12, Color(0.76, 0.86, 0.92))
	fp_desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fp_v.add_child(fp_desc)
	_hero_ghost_summary_lbl = _make_label("幽灵认证：未认证 · 今日挑战待战", 12, Color(1.0, 0.86, 0.36))
	_hero_ghost_summary_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	fp_v.add_child(_hero_ghost_summary_lbl)
	var spacer2 := Control.new()
	spacer2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	fp_v.add_child(spacer2)
	var btn_ghost := _make_accent_button("▶ 幽灵清台", Color(0.10, 0.54, 0.66), func() -> void: ghost_challenge_requested.emit())
	btn_ghost.custom_minimum_size = Vector2(0, 38)
	var bg_st := btn_ghost.get_theme_stylebox("normal") as StyleBoxFlat
	if bg_st != null:
		bg_st.border_color = Color(1.0, 0.82, 0.30, 0.86)
		bg_st.set_border_width_all(2)
	fp_v.add_child(btn_ghost)
	var btn_fp := _make_accent_button("进入自由练球", Color(0.16, 0.44, 0.68), func() -> void: enter_free_play_requested.emit())
	btn_fp.custom_minimum_size = Vector2(0, 36)
	fp_v.add_child(btn_fp)

	# Sleek graphics, audio & crash diagnostics entries directly below the two mode cards.
	var util_row := HBoxContainer.new()
	util_row.alignment = BoxContainer.ALIGNMENT_CENTER
	util_row.add_theme_constant_override("separation", 12)
	vbox.add_child(util_row)
	var btn_settings := _make_accent_button("◆ 图形与系统设置 (F10)", Color(0.11, 0.17, 0.24), func() -> void: open_settings_requested.emit())
	btn_settings.custom_minimum_size = Vector2(246, 40)
	util_row.add_child(btn_settings)
	var btn_equipment := _make_accent_button("◆ 球房器材", Color(0.16, 0.34, 0.28), func() -> void: equipment_requested.emit())
	btn_equipment.custom_minimum_size = Vector2(148, 40)
	util_row.add_child(btn_equipment)
	var btn_glossary_home := _make_accent_button("◆ 台球黑话图鉴", Color(0.12, 0.26, 0.34), func() -> void: open_encyclopedia_requested.emit())
	btn_glossary_home.custom_minimum_size = Vector2(168, 40)
	util_row.add_child(btn_glossary_home)
	var btn_diag := _make_accent_button("⚠ 诊断日志", Color(0.18, 0.14, 0.20), func() -> void: open_diag_log_requested.emit())
	btn_diag.custom_minimum_size = Vector2(142, 40)
	util_row.add_child(btn_diag)


func _build_main_menu_mobile() -> void:
	_main_menu_view = Control.new()
	_main_menu_view.name = "MobileMainMenuView"
	_main_menu_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main_menu_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_main_menu_view)
	_main_menu_cards.clear()

	# Asymmetric dark-carbon gradient backdrop leaving the live 3D Xingpai table gleaming on left/center.
	var backdrop := _MobileLobbyBackdrop.new()
	backdrop.name = "MobileLobbyBackdrop"
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_main_menu_view.add_child(backdrop)

	_mob_lobby_margin = MarginContainer.new()
	_mob_lobby_margin.name = "MobileLobbySafeMargin"
	_mob_lobby_margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_mob_lobby_margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_main_menu_view.add_child(_mob_lobby_margin)

	var stage := Control.new()
	stage.name = "MobileLobbyStage"
	stage.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_lobby_margin.add_child(stage)

	# ------------------------------------------------------------------
	# 1. Top Industrial Techwear Utility Bar (Rank Nameplate + Icon Toolbar)
	# ------------------------------------------------------------------
	var top_row := HBoxContainer.new()
	top_row.name = "MobileTopBar"
	top_row.anchor_left = 0.0
	top_row.anchor_right = 1.0
	top_row.anchor_top = 0.0
	top_row.anchor_bottom = 0.0
	top_row.offset_top = 0
	top_row.offset_bottom = 46
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_theme_constant_override("separation", 12)
	stage.add_child(top_row)

	# Top-left Slanted Rank Nameplate Button -> open_profile_requested
	_profile_btn = Button.new()
	_profile_btn.name = "MainMenuProfileBtn"
	_profile_btn.text = ""
	_profile_btn.focus_mode = Control.FOCUS_NONE
	_profile_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_profile_btn.custom_minimum_size = Vector2(246, 44)
	var prof_norm := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME, 2, 0, 4, Vector2(3, 3))
	prof_norm.content_margin_left = 8
	prof_norm.content_margin_right = 12
	prof_norm.content_margin_top = 4
	prof_norm.content_margin_bottom = 4
	var prof_hov := MobileUiTheme.make_panel_style(MobileUiTheme.BG_ELEVATED, Color.WHITE, 2, 0, 4, Vector2(4, 4))
	prof_hov.content_margin_left = 8
	prof_hov.content_margin_right = 12
	prof_hov.content_margin_top = 4
	prof_hov.content_margin_bottom = 4
	_profile_btn.add_theme_stylebox_override("normal", prof_norm)
	_profile_btn.add_theme_stylebox_override("hover", prof_hov)
	_profile_btn.add_theme_stylebox_override("pressed", prof_hov)
	_profile_btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	_profile_btn.pressed.connect(func() -> void: open_profile_requested.emit())
	top_row.add_child(_profile_btn)

	var prof_hb := HBoxContainer.new()
	prof_hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	prof_hb.offset_left = 8
	prof_hb.offset_right = -10
	prof_hb.offset_top = 4
	prof_hb.offset_bottom = -4
	prof_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	prof_hb.add_theme_constant_override("separation", 8)
	prof_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_btn.add_child(prof_hb)

	var tier_pill := PanelContainer.new()
	tier_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tier_sb := MobileUiTheme.make_skew_tag_style(MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK)
	tier_sb.content_margin_left = 8
	tier_sb.content_margin_right = 8
	tier_sb.content_margin_top = 2
	tier_sb.content_margin_bottom = 2
	tier_sb.shadow_size = 0
	tier_pill.add_theme_stylebox_override("panel", tier_sb)
	prof_hb.add_child(tier_pill)
	_mob_rank_tier_lbl = Label.new()
	_mob_rank_tier_lbl.text = "L1"
	_mob_rank_tier_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_rank_tier_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_mob_rank_tier_lbl.add_theme_font_size_override("font_size", 15)
	_mob_rank_tier_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_DARK)
	tier_pill.add_child(_mob_rank_tier_lbl)

	_mob_rank_name_lbl = Label.new()
	_mob_rank_name_lbl.text = "初入球房"
	_mob_rank_name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_rank_name_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_mob_rank_name_lbl.add_theme_font_size_override("font_size", 14)
	_mob_rank_name_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	prof_hb.add_child(_mob_rank_name_lbl)

	var prof_sep := ColorRect.new()
	prof_sep.custom_minimum_size = Vector2(2, 18)
	prof_sep.color = MobileUiTheme.BORDER_STRONG
	prof_sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	prof_hb.add_child(prof_sep)

	prof_hb.add_child(MobileUiTheme.make_icon_rect("trophy", 15, MobileUiTheme.STREET_ORANGE))
	_mob_rank_tour_lbl = Label.new()
	_mob_rank_tour_lbl.text = "0/5 站"
	_mob_rank_tour_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_rank_tour_lbl.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	_mob_rank_tour_lbl.add_theme_font_size_override("font_size", 13)
	_mob_rank_tour_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	prof_hb.add_child(_mob_rank_tour_lbl)

	var top_sp := Control.new()
	top_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(top_sp)

	# Top-right Crisp Vector Icon Toolbar (zero (F10) / zero symbol prefixes)
	var tool_hb := HBoxContainer.new()
	tool_hb.name = "MobileTopToolbar"
	tool_hb.add_theme_constant_override("separation", 8)
	tool_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(tool_hb)

	# Scheme B Neon Lobby Jukebox Pill (ic_volume + Track Short Title + mini 切歌 cue)
	_mob_jukebox_btn = Button.new()
	_mob_jukebox_btn.name = "MobileLobbyJukeboxBtn"
	_mob_jukebox_btn.text = ""
	_mob_jukebox_btn.focus_mode = Control.FOCUS_NONE
	_mob_jukebox_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_mob_jukebox_btn.custom_minimum_size = Vector2(204, 42)
	_mob_jukebox_btn.pressed.connect(func() -> void: next_lobby_track_requested.emit())
	tool_hb.add_child(_mob_jukebox_btn)

	var jb_hb := HBoxContainer.new()
	jb_hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	jb_hb.offset_left = 12
	jb_hb.offset_right = -10
	jb_hb.offset_top = 4
	jb_hb.offset_bottom = -4
	jb_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	jb_hb.add_theme_constant_override("separation", 7)
	jb_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_jukebox_btn.add_child(jb_hb)

	_mob_jukebox_icon = MobileUiTheme.make_icon_rect("volume", 15, MobileUiTheme.NEON_LIME)
	jb_hb.add_child(_mob_jukebox_icon)

	_mob_jukebox_title_lbl = Label.new()
	_mob_jukebox_title_lbl.name = "MobileJukeboxTitleLabel"
	_mob_jukebox_title_lbl.text = _lobby_jukebox_text
	_mob_jukebox_title_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_jukebox_title_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_mob_jukebox_title_lbl.add_theme_font_size_override("font_size", 13)
	_mob_jukebox_title_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	jb_hb.add_child(_mob_jukebox_title_lbl)

	var jb_sep := ColorRect.new()
	jb_sep.custom_minimum_size = Vector2(1, 16)
	jb_sep.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	jb_sep.color = MobileUiTheme.BORDER_STRONG
	jb_sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	jb_hb.add_child(jb_sep)

	var jb_skip_hb := HBoxContainer.new()
	jb_skip_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	jb_skip_hb.add_theme_constant_override("separation", 2)
	jb_skip_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	jb_hb.add_child(jb_skip_hb)

	_mob_jukebox_skip_lbl = Label.new()
	_mob_jukebox_skip_lbl.text = "切歌"
	_mob_jukebox_skip_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_jukebox_skip_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_mob_jukebox_skip_lbl.add_theme_font_size_override("font_size", 11)
	_mob_jukebox_skip_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME)
	jb_skip_hb.add_child(_mob_jukebox_skip_lbl)

	_mob_jukebox_chevron = MobileUiTheme.make_icon_rect("chevron_right", 12, MobileUiTheme.NEON_LIME)
	jb_skip_hb.add_child(_mob_jukebox_chevron)

	_refresh_mobile_jukebox_style()

	var tb_eq := _make_mob_btn("cue", "器材", "dark", 14, func() -> void: equipment_requested.emit())
	tb_eq.custom_minimum_size = Vector2(88, 42)
	tool_hb.add_child(tb_eq)

	var tb_book := _make_mob_btn("book", "图鉴", "dark", 14, func() -> void: open_encyclopedia_requested.emit())
	tb_book.custom_minimum_size = Vector2(88, 42)
	tool_hb.add_child(tb_book)

	var tb_gear := _make_mob_btn("gear", "设置", "dark", 14, func() -> void: open_settings_requested.emit())
	tb_gear.custom_minimum_size = Vector2(88, 42)
	tool_hb.add_child(tb_gear)

	var tb_info := _make_mob_btn("info", "日志", "ghost", 14, func() -> void: open_diag_log_requested.emit())
	tb_info.custom_minimum_size = Vector2(84, 42)
	tool_hb.add_child(tb_info)

	# ------------------------------------------------------------------
	# 2. Bottom-Left Brand Wordmark & Equipment Nameplate Zone
	# ------------------------------------------------------------------
	_mob_brand_box = VBoxContainer.new()
	_mob_brand_box.name = "MobileBrandZone"
	_mob_brand_box.anchor_left = 0.0
	_mob_brand_box.anchor_right = 0.0
	_mob_brand_box.anchor_top = 1.0
	_mob_brand_box.anchor_bottom = 1.0
	_mob_brand_box.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_mob_brand_box.offset_left = 6
	_mob_brand_box.offset_right = 510
	_mob_brand_box.offset_bottom = -6
	_mob_brand_box.offset_top = -182
	_mob_brand_box.add_theme_constant_override("separation", 8)
	_mob_brand_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_mob_brand_box)

	var tag_row := HBoxContainer.new()
	tag_row.add_theme_constant_override("separation", 10)
	tag_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_brand_box.add_child(tag_row)
	tag_row.add_child(MobileUiTheme.make_badge_pill("CHINESE 8-BALL // PRO SIM", MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_PRIMARY, "bolt"))
	tag_row.add_child(MobileUiTheme.make_badge_pill("C++20 PHYSICS", MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN, ""))

	var brand_title := Label.new()
	brand_title.text = "街头八球踢馆"
	brand_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	brand_title.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	brand_title.add_theme_font_size_override("font_size", 50)
	brand_title.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	brand_title.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.94))
	brand_title.add_theme_constant_override("shadow_offset_x", 4)
	brand_title.add_theme_constant_override("shadow_offset_y", 4)
	brand_title.add_theme_color_override("font_outline_color", Color(0.04, 0.05, 0.08, 0.92))
	brand_title.add_theme_constant_override("outline_size", 4)
	_mob_brand_box.add_child(brand_title)

	var accent_bar := _NeonAccentBar.new()
	accent_bar.custom_minimum_size = Vector2(310, 7)
	accent_bar.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_mob_brand_box.add_child(accent_bar)

	# Slender auto-fitting clickable Equipment Nameplate strip (zero right-edge clipping!)
	var eq_panel := PanelContainer.new()
	eq_panel.name = "MobileEquipmentStrip"
	eq_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	eq_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var eq_sb := MobileUiTheme.make_panel_style(Color(0.055, 0.068, 0.098, 0.92), MobileUiTheme.CYBER_CYAN, 1, 0, 3, Vector2(3, 3))
	eq_sb.border_width_left = 4
	eq_sb.content_margin_left = 12
	eq_sb.content_margin_right = 14
	eq_sb.content_margin_top = 7
	eq_sb.content_margin_bottom = 7
	eq_panel.add_theme_stylebox_override("panel", eq_sb)
	eq_panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			equipment_requested.emit()
		elif ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed:
			equipment_requested.emit()
	)
	_mob_brand_box.add_child(eq_panel)

	var eq_hb := HBoxContainer.new()
	eq_hb.alignment = BoxContainer.ALIGNMENT_BEGIN
	eq_hb.add_theme_constant_override("separation", 8)
	eq_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	eq_panel.add_child(eq_hb)

	eq_hb.add_child(MobileUiTheme.make_icon_rect("table", 14, MobileUiTheme.CYBER_CYAN))
	_mob_eq_table_lbl = _make_mob_label("星牌标准赛台", 12, MobileUiTheme.TEXT_PRIMARY, true)
	eq_hb.add_child(_mob_eq_table_lbl)
	eq_hb.add_child(_make_mob_label("/", 12, MobileUiTheme.TEXT_MUTED, false))
	eq_hb.add_child(MobileUiTheme.make_icon_rect("cue", 14, MobileUiTheme.NEON_LIME))
	_mob_eq_cue_lbl = _make_mob_label("经典硬枫木杆", 12, MobileUiTheme.TEXT_SECONDARY, true)
	eq_hb.add_child(_mob_eq_cue_lbl)
	eq_hb.add_child(_make_mob_label("/", 12, MobileUiTheme.TEXT_MUTED, false))
	eq_hb.add_child(MobileUiTheme.make_icon_rect("tip", 14, MobileUiTheme.STREET_ORANGE))
	_mob_eq_tip_lbl = _make_mob_label("中硬皮头", 12, MobileUiTheme.TEXT_SECONDARY, true)
	eq_hb.add_child(_mob_eq_tip_lbl)

	# Keep hidden reference synced for legacy callers
	_equipment_summary_lbl = _make_mob_label("星牌标准赛台 · 经典硬枫木杆 · 中硬皮头", 12, MobileUiTheme.TEXT_SECONDARY, false)
	_equipment_summary_lbl.visible = false
	_mob_brand_box.add_child(_equipment_summary_lbl)

	# ------------------------------------------------------------------
	# 3. Right-Side Magazine Poster Core Column (Hero Tour Card + 2x2 Street Blocks)
	# ------------------------------------------------------------------
	_mob_right_col = VBoxContainer.new()
	_mob_right_col.name = "MobileRightPosterColumn"
	_mob_right_col.anchor_left = 1.0
	_mob_right_col.anchor_right = 1.0
	_mob_right_col.anchor_top = 0.0
	_mob_right_col.anchor_bottom = 1.0
	_mob_right_col.offset_left = -548
	_mob_right_col.offset_right = 0
	_mob_right_col.offset_top = 56
	_mob_right_col.offset_bottom = -2
	_mob_right_col.add_theme_constant_override("separation", 10)
	_mob_right_col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(_mob_right_col)

	# --- 3A. Upper Half: Large Hero Tour Poster Card with Live Next-Opponent Portrait ---
	_mob_hero_card = PanelContainer.new()
	_mob_hero_card.name = "MobileHeroTourPoster"
	_mob_hero_card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mob_hero_card.size_flags_stretch_ratio = 1.46
	_mob_hero_card.mouse_filter = Control.MOUSE_FILTER_STOP
	var hero_sb := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, MobileUiTheme.STREET_ORANGE, 2, 4, 4, Vector2(5, 5))
	hero_sb.content_margin_left = 0
	hero_sb.content_margin_right = 0
	hero_sb.content_margin_top = 0
	hero_sb.content_margin_bottom = 0
	_mob_hero_card.add_theme_stylebox_override("panel", hero_sb)
	_mob_right_col.add_child(_mob_hero_card)

	var hero_clip := Control.new()
	hero_clip.clip_contents = true
	hero_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hero_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_clip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_hero_card.add_child(hero_clip)

	# Lightweight Scheme B diagonal weave & neon top sheen backdrop
	var hero_tex_bg := ColorRect.new()
	hero_tex_bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hero_tex_bg.color = MobileUiTheme.BG_PANEL
	hero_tex_bg.material = MobileUiTheme.create_street_panel_material(MobileUiTheme.STREET_ORANGE, 0.045, 0.036, 0.16, 0.22, 0.12)
	hero_tex_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_clip.add_child(hero_tex_bg)

	# Right-embedded opponent portrait blending cleanly into card
	_mob_hero_portrait_rect = TextureRect.new()
	_mob_hero_portrait_rect.name = "HeroOpponentPortrait"
	_mob_hero_portrait_rect.anchor_left = 0.44
	_mob_hero_portrait_rect.anchor_right = 1.0
	_mob_hero_portrait_rect.anchor_top = 0.0
	_mob_hero_portrait_rect.anchor_bottom = 1.0
	_mob_hero_portrait_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_mob_hero_portrait_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_mob_hero_portrait_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_clip.add_child(_mob_hero_portrait_rect)

	var portrait_fade := _PortraitFadeOverlay.new()
	portrait_fade.anchor_left = 0.36
	portrait_fade.anchor_right = 1.0
	portrait_fade.anchor_top = 0.0
	portrait_fade.anchor_bottom = 1.0
	hero_clip.add_child(portrait_fade)

	var hero_pad := MarginContainer.new()
	hero_pad.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hero_pad.add_theme_constant_override("margin_left", 16)
	hero_pad.add_theme_constant_override("margin_right", 16)
	hero_pad.add_theme_constant_override("margin_top", 12)
	hero_pad.add_theme_constant_override("margin_bottom", 12)
	hero_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_clip.add_child(hero_pad)

	var hero_v := VBoxContainer.new()
	hero_v.add_theme_constant_override("separation", 6)
	hero_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_pad.add_child(hero_v)

	# Stage tag + Tour progress badge
	var hero_top_row := HBoxContainer.new()
	hero_top_row.add_theme_constant_override("separation", 8)
	hero_top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_v.add_child(hero_top_row)

	var stage_pill := PanelContainer.new()
	stage_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var st_sb := MobileUiTheme.make_skew_tag_style(MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_DARK)
	st_sb.content_margin_left = 10
	st_sb.content_margin_right = 10
	st_sb.content_margin_top = 3
	st_sb.content_margin_bottom = 3
	stage_pill.add_theme_stylebox_override("panel", st_sb)
	hero_top_row.add_child(stage_pill)

	_mob_hero_stage_tag_lbl = Label.new()
	_mob_hero_stage_tag_lbl.text = "STAGE 01 // 91MM"
	_mob_hero_stage_tag_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_hero_stage_tag_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_mob_hero_stage_tag_lbl.add_theme_font_size_override("font_size", 12)
	_mob_hero_stage_tag_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	stage_pill.add_child(_mob_hero_stage_tag_lbl)

	var prog_pill := PanelContainer.new()
	prog_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pr_sb := MobileUiTheme.make_panel_style(Color(0.05, 0.06, 0.09, 0.86), MobileUiTheme.BORDER_STRONG, 1, 0, 3, Vector2.ZERO)
	pr_sb.content_margin_left = 8
	pr_sb.content_margin_right = 8
	pr_sb.content_margin_top = 3
	pr_sb.content_margin_bottom = 3
	prog_pill.add_theme_stylebox_override("panel", pr_sb)
	hero_top_row.add_child(prog_pill)

	_hero_tour_progress_lbl = _make_mob_label("踢馆进度 0 / 5 站", 12, MobileUiTheme.NEON_LIME, true)
	prog_pill.add_child(_hero_tour_progress_lbl)

	# Left text column kept clear of opponent face
	var info_pad := MarginContainer.new()
	info_pad.add_theme_constant_override("margin_right", 178)
	info_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_v.add_child(info_pad)

	var info_v := VBoxContainer.new()
	info_v.add_theme_constant_override("separation", 4)
	info_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_pad.add_child(info_v)

	_mob_hero_station_lbl = Label.new()
	_mob_hero_station_lbl.text = "红星街边休闲厅"
	_mob_hero_station_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_hero_station_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_mob_hero_station_lbl.add_theme_font_size_override("font_size", 24)
	_mob_hero_station_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	_mob_hero_station_lbl.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.85))
	_mob_hero_station_lbl.add_theme_constant_override("shadow_offset_x", 2)
	_mob_hero_station_lbl.add_theme_constant_override("shadow_offset_y", 2)
	info_v.add_child(_mob_hero_station_lbl)

	_mob_hero_opp_lbl = _make_mob_label("对手：黄毛阿强 · 莽撞快攻手", 13, MobileUiTheme.NEON_LIME, true)
	info_v.add_child(_mob_hero_opp_lbl)

	_mob_hero_quote_lbl = _make_mob_label("只要大力出奇迹，台球厅就没有我轰不进的球！", 12, MobileUiTheme.TEXT_SECONDARY, false)
	_mob_hero_quote_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_mob_hero_quote_lbl.max_lines_visible = 2
	info_v.add_child(_mob_hero_quote_lbl)

	# Stats + Quick PVE compact bar
	var pve_meta_row := HBoxContainer.new()
	pve_meta_row.add_theme_constant_override("separation", 6)
	pve_meta_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_v.add_child(pve_meta_row)

	_hero_pve_stats_lbl = _make_mob_label("战绩 0胜 0负", 11, MobileUiTheme.TEXT_MUTED, true)
	pve_meta_row.add_child(_hero_pve_stats_lbl)

	var quick_row := HBoxContainer.new()
	quick_row.add_theme_constant_override("separation", 6)
	quick_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	info_v.add_child(quick_row)

	var quick_lbl := _make_mob_label("快战", 11, MobileUiTheme.TEXT_MUTED, true)
	quick_row.add_child(quick_lbl)
	for dd in [["easy", "轻松"], ["medium", "进阶"], ["hard", "大师"]]:
		var d_key: String = dd[0]
		var qbtn := Button.new()
		qbtn.text = dd[1]
		qbtn.focus_mode = Control.FOCUS_NONE
		qbtn.mouse_filter = Control.MOUSE_FILTER_STOP
		MobileUiTheme.style_cta_button(qbtn, "ghost", 12)
		qbtn.custom_minimum_size = Vector2(54, 26)
		var qn := qbtn.get_theme_stylebox("normal") as StyleBoxFlat
		if qn != null:
			qn.content_margin_left = 8
			qn.content_margin_right = 8
			qn.content_margin_top = 2
			qn.content_margin_bottom = 2
		qbtn.pressed.connect(func() -> void: enter_pve_match_requested.emit(d_key))
		quick_row.add_child(qbtn)

	var hero_sp := Control.new()
	hero_sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hero_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hero_v.add_child(hero_sp)

	# Giant Fluorescent Lime Main CTA Button: 踢馆开干 (centered icon + bold italic text!)
	var cta_btn := Button.new()
	cta_btn.name = "HeroTourCtaBtn"
	cta_btn.text = ""
	cta_btn.focus_mode = Control.FOCUS_NONE
	cta_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	MobileUiTheme.style_cta_button(cta_btn, "lime", 20)
	cta_btn.custom_minimum_size = Vector2(0, 52)
	cta_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cta_btn.pressed.connect(func() -> void: open_tour_select_requested.emit())
	hero_v.add_child(cta_btn)

	var cta_hb := HBoxContainer.new()
	cta_hb.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	cta_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	cta_hb.add_theme_constant_override("separation", 10)
	cta_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cta_btn.add_child(cta_hb)
	cta_hb.add_child(MobileUiTheme.make_icon_rect("play", 20, MobileUiTheme.TEXT_DARK))
	var cta_lbl := Label.new()
	cta_lbl.text = "踢馆开干"
	cta_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cta_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	cta_lbl.add_theme_font_size_override("font_size", 22)
	cta_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_DARK)
	cta_hb.add_child(cta_lbl)

	# --- 3B. Lower Half: Compact 2x2 Street Color-Block Mode Grid ---
	var grid_v := VBoxContainer.new()
	grid_v.name = "MobileModeGrid"
	grid_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid_v.size_flags_stretch_ratio = 1.0
	grid_v.add_theme_constant_override("separation", 10)
	grid_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mob_right_col.add_child(grid_v)

	# Row 1: 极速清台 90s + 幽灵清台
	var row1 := HBoxContainer.new()
	row1.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row1.add_theme_constant_override("separation", 10)
	row1.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid_v.add_child(row1)

	var tile_rush := _make_mob_mode_tile(
		"bolt", "极速清台 90s", "连杆加时 · 冲榜模式",
		MobileUiTheme.NEON_LIME, func() -> void: neon_rush_requested.emit(), false, "RUSH"
	)
	row1.add_child(tile_rush["btn"])

	var tile_ghost := _make_mob_mode_tile(
		"ghost", "幽灵清台", "未认证 · 今日待战",
		MobileUiTheme.CYBER_CYAN, func() -> void: ghost_challenge_requested.emit(), false, "GHOST"
	)
	_hero_ghost_summary_lbl = tile_ghost["sub"] as Label
	row1.add_child(tile_ghost["btn"])

	# Row 2: 好友联机 + Twin [教学学院 | 自由练球]
	var row2 := HBoxContainer.new()
	row2.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row2.add_theme_constant_override("separation", 10)
	row2.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grid_v.add_child(row2)

	var tile_lan := _make_mob_mode_tile(
		"lan", "好友联机", "同网约战 · 0胜 0负",
		MobileUiTheme.STREET_ORANGE, func() -> void: open_lan_lobby_requested.emit(), false, "PVP"
	)
	_hero_pvp_stats_lbl = tile_lan["sub"] as Label
	row2.add_child(tile_lan["btn"])

	var twin_row := HBoxContainer.new()
	twin_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	twin_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	twin_row.add_theme_constant_override("separation", 8)
	twin_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row2.add_child(twin_row)

	var tile_acad := _make_mob_mode_tile(
		"academy", "教学学院", "0 / 15 关",
		MobileUiTheme.HOT_MAGENTA, func() -> void: open_stage_select_requested.emit(), true, "15 STG"
	)
	_hero_progress_lbl = tile_acad["sub"] as Label
	twin_row.add_child(tile_acad["btn"])

	var tile_free := _make_mob_mode_tile(
		"sandbox", "自由练球", "物理沙盒",
		MobileUiTheme.CYBER_CYAN, func() -> void: enter_free_play_requested.emit(), true, "FREE"
	)
	twin_row.add_child(tile_free["btn"])

	# Keep master count label safely instantiated (hidden on compact home)
	_hero_master_lbl = _make_mob_label("大师金章 0/15", 11, MobileUiTheme.NEON_LIME, false)
	_hero_master_lbl.visible = false
	_mob_right_col.add_child(_hero_master_lbl)

	_refresh_mobile_hero_tour_card()


func _make_mob_mode_tile(
	icon_name: String,
	title_txt: String,
	sub_txt: String,
	accent: Color,
	cb: Callable,
	compact: bool = false,
	tech_code: String = ""
) -> Dictionary:
	var btn := Button.new()
	btn.text = ""
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	btn.material = MobileUiTheme.create_street_panel_material(accent, 0.032, 0.028, 0.0, 0.0, 0.07)

	var sb_n := MobileUiTheme.make_panel_style(MobileUiTheme.BG_CARD, MobileUiTheme.BORDER_STRONG, 2, 4, 4, Vector2(4, 4))
	sb_n.border_color = accent
	sb_n.border_width_left = 1
	sb_n.border_width_right = 1
	sb_n.border_width_bottom = 2
	sb_n.border_width_top = 4
	sb_n.content_margin_left = 0
	sb_n.content_margin_right = 0
	sb_n.content_margin_top = 0
	sb_n.content_margin_bottom = 0

	var sb_h := MobileUiTheme.make_panel_style(MobileUiTheme.BG_ELEVATED, Color.WHITE, 2, 4, 4, Vector2(5, 5))
	sb_h.border_color = accent.lightened(0.22)
	sb_h.border_width_top = 4
	sb_h.content_margin_left = 0
	sb_h.content_margin_right = 0
	sb_h.content_margin_top = 0
	sb_h.content_margin_bottom = 0

	var sb_p := MobileUiTheme.make_panel_style(MobileUiTheme.BG_PANEL, accent, 2, 4, 4, Vector2(1, 1))
	sb_p.border_width_top = 4
	sb_p.content_margin_left = 0
	sb_p.content_margin_right = 0
	sb_p.content_margin_top = 0
	sb_p.content_margin_bottom = 0

	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_p)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.pressed.connect(cb)

	var inner := MarginContainer.new()
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.add_theme_constant_override("margin_left", 10 if compact else 14)
	inner.add_theme_constant_override("margin_right", 10 if compact else 14)
	inner.add_theme_constant_override("margin_top", 10 if compact else 11)
	inner.add_theme_constant_override("margin_bottom", 8 if compact else 10)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(inner)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 3 if compact else 4)
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(v)

	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 6)
	hdr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(hdr)

	hdr.add_child(MobileUiTheme.make_icon_rect(icon_name, 20 if compact else 24, accent))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr.add_child(sp)
	if not tech_code.is_empty():
		var code_l := Label.new()
		code_l.text = tech_code
		code_l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		code_l.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
		code_l.add_theme_font_size_override("font_size", 10 if compact else 11)
		code_l.add_theme_color_override("font_color", Color(accent.r, accent.g, accent.b, 0.55))
		hdr.add_child(code_l)
	if not compact:
		hdr.add_child(MobileUiTheme.make_icon_rect("chevron_right", 13, MobileUiTheme.TEXT_MUTED))

	var sp_v := Control.new()
	sp_v.size_flags_vertical = Control.SIZE_EXPAND_FILL
	sp_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_child(sp_v)

	var tlbl := Label.new()
	tlbl.text = title_txt
	tlbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tlbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	tlbl.add_theme_font_size_override("font_size", 15 if compact else 18)
	tlbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	tlbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(tlbl)

	var slbl := _make_mob_label(sub_txt, 11 if compact else 12, accent if compact else MobileUiTheme.TEXT_SECONDARY, compact)
	slbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	v.add_child(slbl)

	return {"btn": btn, "title": tlbl, "sub": slbl}


func _make_mob_btn(icon_name: String, label_text: String, variant: String, font_size: int, cb: Callable) -> Button:
	var btn := MobileUiTheme.make_icon_button(icon_name, label_text, variant, font_size)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.pressed.connect(cb)
	return btn


func _make_mob_label(text: String, font_size: int, col: Color, bold: bool = false) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font() if bold else MobileUiTheme.get_body_font())
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_scheme_or_glass_panel(
	mob_bg: Color,
	mob_border: Color,
	desk_bg: Color,
	desk_border: Color,
	desk_radius: int,
	desk_pad: int,
	mob_top_accent: int = 0
) -> PanelContainer:
	if _is_mobile_ui():
		var panel := PanelContainer.new()
		panel.mouse_filter = Control.MOUSE_FILTER_STOP
		var sb := MobileUiTheme.make_panel_style(mob_bg, mob_border, 2, mob_top_accent, 4, Vector2(5, 5))
		sb.set_content_margin_all(maxi(12, desk_pad - 4))
		panel.add_theme_stylebox_override("panel", sb)
		return panel
	return _make_glass_panel(desk_bg, desk_border, desk_radius, desk_pad)


func _build_stage_select() -> void:
	var is_mob := _is_mobile_ui()
	_stage_select_view = Control.new()
	_stage_select_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage_select_view.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(_stage_select_view)

	var bg := ColorRect.new()
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.035, 0.04, 0.06, 0.94) if is_mob else Color(0.025, 0.042, 0.068, 0.82)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_stage_select_view.add_child(bg)

	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var ins := _compute_mobile_safe_insets() if is_mob else {"left": 42, "right": 42, "top": 28, "bottom": 26}
	margin.add_theme_constant_override("margin_left", int(ins["left"]))
	margin.add_theme_constant_override("margin_right", int(ins["right"]))
	margin.add_theme_constant_override("margin_top", int(ins["top"]) + (4 if is_mob else 0))
	margin.add_theme_constant_override("margin_bottom", int(ins["bottom"]))
	_stage_select_view.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 10 if is_mob else 14)
	margin.add_child(vbox)

	# Top bar.
	var top_bar := HBoxContainer.new()
	top_bar.add_theme_constant_override("separation", 12 if is_mob else 16)
	vbox.add_child(top_bar)

	if is_mob:
		top_bar.add_child(MobileUiTheme.make_icon_rect("academy", 24, MobileUiTheme.NEON_LIME))
		var mtitle := Label.new()
		mtitle.text = "15 关进阶课程"
		mtitle.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
		mtitle.add_theme_font_size_override("font_size", 24)
		mtitle.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
		top_bar.add_child(mtitle)
	else:
		var title := _make_label("15 关进阶课程目录（全关卡已解锁）", 26, Color(0.96, 0.98, 1.0))
		top_bar.add_child(title)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_child(sp)
	if is_mob:
		var sum_hb := HBoxContainer.new()
		sum_hb.add_theme_constant_override("separation", 6)
		sum_hb.alignment = BoxContainer.ALIGNMENT_CENTER
		sum_hb.add_child(MobileUiTheme.make_icon_rect("star_fill", 16, MobileUiTheme.NEON_LIME))
		_stage_summary_lbl = _make_mob_label("已完成 0/15 · 0/45 星", 14, MobileUiTheme.NEON_LIME, true)
		sum_hb.add_child(_stage_summary_lbl)
		top_bar.add_child(sum_hb)
		top_bar.add_child(_make_mob_btn("book", "黑话图鉴", "dark", 14, func() -> void: open_encyclopedia_requested.emit()))
		top_bar.add_child(_make_mob_btn("close", "返回", "ghost", 14, func() -> void: back_to_main_menu_requested.emit()))
	else:
		_stage_summary_lbl = _make_label("已完成 0/15 · ★ 0/45", 17, Color(1.0, 0.84, 0.28))
		top_bar.add_child(_stage_summary_lbl)
		var btn_enc := _make_accent_button("◆ 台球黑话图鉴", Color(0.14, 0.38, 0.50), func() -> void: open_encyclopedia_requested.emit())
		top_bar.add_child(btn_enc)
		top_bar.add_child(_make_std_button("返回主菜单", func() -> void: back_to_main_menu_requested.emit()))

	# Tier filter tabs.
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 8)
	vbox.add_child(tabs)
	var tier_defs := (
		[
			["all", "全部 15 关"],
			["beginner", "初级 L1-L4"],
			["intermediate", "中级 L5-L8"],
			["advanced", "高级 L9-L12"],
			["legendary", "传奇 H1-H3"],
		] if is_mob else [
			["all", "全部 15 关"],
			["beginner", "● 初级 (L1-L4)"],
			["intermediate", "● 中级 (L5-L8)"],
			["advanced", "● 高级 (L9-L12)"],
			["legendary", "★ 传奇名局 (H1-H3)"],
		]
	)
	for td in tier_defs:
		var tkey: String = td[0]
		var btn := _make_std_button(td[1], func() -> void:
			_tier_filter = tkey
			_rebuild_stage_grid()
		)
		btn.custom_minimum_size = Vector2(114 if is_mob else 138, 36 if is_mob else 34)
		_tier_buttons[tkey] = btn
		tabs.add_child(btn)

	var tabs_sp := Control.new()
	tabs_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tabs.add_child(tabs_sp)

	if is_mob:
		_mastery_trial_btn = _make_mob_btn("medal", "大师试炼：关", "dark", 13, func() -> void:
			_mastery_trial_enabled = not _mastery_trial_enabled
			_refresh_mastery_trial_btn()
		)
		_mastery_trial_btn.custom_minimum_size = Vector2(176, 36)
	else:
		_mastery_trial_btn = _make_std_button("☆ 大师试炼（无物理透视）", func() -> void:
			_mastery_trial_enabled = not _mastery_trial_enabled
			_refresh_mastery_trial_btn()
		)
		_mastery_trial_btn.custom_minimum_size = Vector2(218, 34)
	tabs.add_child(_mastery_trial_btn)
	_refresh_mastery_trial_btn()

	# Compact scrollable 5-column card grid (fits all 15 cards inside 1440×810 cleanly!).
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	if is_mob:
		MobileUiTheme.style_scroll_container(scroll, MobileUiTheme.NEON_LIME)
	vbox.add_child(scroll)

	_stage_grid = GridContainer.new()
	_stage_grid.columns = 5
	_stage_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stage_grid.add_theme_constant_override("h_separation", 12)
	_stage_grid.add_theme_constant_override("v_separation", 12)
	scroll.add_child(_stage_grid)


func _rebuild_stage_grid() -> void:
	if _stage_grid == null:
		return
	var is_mob := _is_mobile_ui()
	for ch in _stage_grid.get_children():
		ch.queue_free()

	for tkey in _tier_buttons.keys():
		var b: Button = _tier_buttons[tkey]
		if is_mob:
			MobileUiTheme.style_tab_button(b, tkey == _tier_filter, MobileUiTheme.NEON_LIME)
		else:
			var style := StyleBoxFlat.new()
			if tkey == _tier_filter:
				style.bg_color = Color(0.16, 0.52, 0.46, 0.96)
				style.border_color = Color(0.36, 0.96, 0.78, 0.90)
			else:
				style.bg_color = Color(0.09, 0.13, 0.18, 0.88)
				style.border_color = Color(0.28, 0.42, 0.52, 0.55)
			style.set_border_width_all(1)
			style.set_corner_radius_all(7)
			b.add_theme_stylebox_override("normal", style)

	var total := _cached_stages.size()
	if _cached_store != null and _stage_summary_lbl != null:
		var sm := _cached_store.get_summary(total)
		var m_cnt := _cached_store.get_master_clear_count()
		if is_mob:
			_stage_summary_lbl.text = "%d/%d 关 · %d/%d 星 · 金章 %d" % [
				int(sm["completed_count"]),
				int(sm["total_stages"]),
				int(sm["total_stars"]),
				int(sm["max_stars"]),
				m_cnt,
			]
		else:
			_stage_summary_lbl.text = "已完成 %d/%d · ★ %d/%d · ★ 大师金章 %d/%d" % [
				int(sm["completed_count"]),
				int(sm["total_stages"]),
				int(sm["total_stars"]),
				int(sm["max_stars"]),
				m_cnt,
				int(sm["total_stages"]),
			]
	_refresh_mastery_trial_btn()

	# Highlight first uncompleted stage as "推荐下一关".
	var recommended_id := ""
	if _cached_store != null:
		for st_var in _cached_stages:
			var st := st_var as Dictionary
			var sid := str(st.get("id", ""))
			if _cached_store.get_stage_stars(sid) == 0:
				recommended_id = sid
				break

	for st_var in _cached_stages:
		var st := st_var as Dictionary
		var tier := str(st.get("tier", "beginner"))
		if _tier_filter != "all" and tier != _tier_filter:
			continue
		var sid := str(st.get("id", ""))
		var sidx := int(st.get("index", 0))
		var stars := _cached_store.get_stage_stars(sid) if _cached_store != null else 0
		var is_master := _cached_store.is_stage_master_cleared(sid) if _cached_store != null else false
		var is_rec := (sid == recommended_id)
		_stage_grid.add_child(_make_stage_card(st, sidx, stars, is_rec, is_master))


func _refresh_mastery_trial_btn() -> void:
	if _mastery_trial_btn == null:
		return
	if _is_mobile_ui():
		if _mastery_trial_enabled:
			_mastery_trial_btn.text = "大师试炼：开启"
			MobileUiTheme.style_cta_button(_mastery_trial_btn, "orange", 13)
		else:
			_mastery_trial_btn.text = "大师试炼：关闭"
			MobileUiTheme.style_cta_button(_mastery_trial_btn, "dark", 13)
		return
	var st := StyleBoxFlat.new()
	if _mastery_trial_enabled:
		_mastery_trial_btn.text = "★ 大师试炼：开启（无物理透视）"
		st.bg_color = Color(0.46, 0.32, 0.08, 0.96)
		st.border_color = Color(1.0, 0.84, 0.28, 0.95)
		_mastery_trial_btn.add_theme_color_override("font_color", Color(1.0, 0.96, 0.80))
	else:
		_mastery_trial_btn.text = "☆ 大师试炼（无物理透视）"
		st.bg_color = Color(0.09, 0.13, 0.18, 0.88)
		st.border_color = Color(0.36, 0.48, 0.58, 0.60)
		_mastery_trial_btn.add_theme_color_override("font_color", Color(0.84, 0.92, 0.98))
	st.set_border_width_all(1)
	st.set_corner_radius_all(7)
	st.content_margin_left = 10
	st.content_margin_right = 10
	st.content_margin_top = 4
	st.content_margin_bottom = 4
	_mastery_trial_btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.10)
	_mastery_trial_btn.add_theme_stylebox_override("hover", hv)
	_mastery_trial_btn.add_theme_stylebox_override("pressed", hv)


func _make_stage_card(stage: Dictionary, stage_idx: int, stars: int, is_recommended: bool, is_master_cleared: bool = false) -> Button:
	var is_mob := _is_mobile_ui()
	var tier := str(stage.get("tier", "beginner"))
	var accent := MobileUiTheme.SUCCESS_GREEN if is_mob else Color(0.28, 0.86, 0.54)
	match tier:
		"intermediate":
			accent = MobileUiTheme.CYBER_CYAN if is_mob else Color(0.96, 0.78, 0.24)
		"advanced":
			accent = MobileUiTheme.STREET_ORANGE if is_mob else Color(0.96, 0.36, 0.34)
		"legendary":
			accent = MobileUiTheme.HOT_MAGENTA if is_mob else Color(1.0, 0.74, 0.18)

	var btn := Button.new()
	btn.custom_minimum_size = Vector2(226 if is_mob else 246, 154 if is_mob else 178)
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.pressed.connect(func() -> void: stage_selected.emit(stage_idx))

	if is_mob:
		var m_border := MobileUiTheme.NEON_LIME if is_recommended else accent
		var m_norm := MobileUiTheme.make_panel_style(MobileUiTheme.BG_CARD, m_border, 2 if is_recommended else 1, 4, 4, Vector2(3, 3))
		m_norm.border_color = m_border
		var m_hov := MobileUiTheme.make_panel_style(MobileUiTheme.BG_ELEVATED, Color.WHITE, 2, 4, 4, Vector2(4, 4))
		m_hov.border_color = accent
		btn.add_theme_stylebox_override("normal", m_norm)
		btn.add_theme_stylebox_override("hover", m_hov)
		btn.add_theme_stylebox_override("pressed", m_hov)
		btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	else:
		var normal := StyleBoxFlat.new()
		normal.bg_color = Color(0.055, 0.088, 0.125, 0.92) if tier != "legendary" else Color(0.095, 0.075, 0.048, 0.94)
		normal.border_color = Color(0.32, 0.98, 0.82, 0.95) if is_recommended else Color(accent.r, accent.g, accent.b, 0.55)
		normal.set_border_width_all(2 if is_recommended else 1)
		normal.set_corner_radius_all(10)
		normal.set_content_margin_all(12)
		btn.add_theme_stylebox_override("normal", normal)

		var hover := normal.duplicate() as StyleBoxFlat
		hover.bg_color = normal.bg_color.lightened(0.08)
		hover.border_color = Color(accent.r, accent.g, accent.b, 0.95)
		btn.add_theme_stylebox_override("hover", hover)
		btn.add_theme_stylebox_override("pressed", hover)

	var inner := VBoxContainer.new()
	inner.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 12
	inner.offset_top = 12 if is_mob else 10
	inner.offset_right = -12
	inner.offset_bottom = -10
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_theme_constant_override("separation", 5)
	btn.add_child(inner)

	var top_r := HBoxContainer.new()
	top_r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(top_r)

	var code_lbl := Label.new()
	code_lbl.text = str(stage.get("id", ""))
	code_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	code_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	code_lbl.add_theme_font_size_override("font_size", 18)
	code_lbl.add_theme_color_override("font_color", accent)
	top_r.add_child(code_lbl)
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_r.add_child(sp)
	if is_mob:
		var stars_row := HBoxContainer.new()
		stars_row.add_theme_constant_override("separation", 2)
		stars_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_populate_star_icons(stars_row, stars, 14)
		top_r.add_child(stars_row)
	else:
		var st_lbl := _make_label(_format_stars(stars), 16, Color(1.0, 0.84, 0.24) if stars > 0 else Color(0.42, 0.48, 0.54))
		top_r.add_child(st_lbl)

	var title_lbl := _make_mob_label(str(stage.get("title", "")), 14, MobileUiTheme.TEXT_PRIMARY, true) if is_mob else _make_label(str(stage.get("title", "")), 15, Color(0.95, 0.97, 1.0))
	title_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inner.add_child(title_lbl)

	var tag_lbl := _make_label(str(stage.get("skill_tag", "")), 12, MobileUiTheme.TEXT_SECONDARY if is_mob else Color(0.72, 0.84, 0.92))
	tag_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inner.add_child(tag_lbl)

	var vsp := Control.new()
	vsp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vsp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(vsp)

	if is_mob:
		var foot_hb := HBoxContainer.new()
		foot_hb.add_theme_constant_override("separation", 5)
		foot_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		inner.add_child(foot_hb)
		if is_master_cleared:
			foot_hb.add_child(MobileUiTheme.make_icon_rect("medal", 13, MobileUiTheme.NEON_LIME))
			foot_hb.add_child(_make_mob_label("大师金章已获", 11, MobileUiTheme.NEON_LIME, true))
		elif is_recommended:
			foot_hb.add_child(MobileUiTheme.make_icon_rect("play", 12, MobileUiTheme.NEON_LIME))
			foot_hb.add_child(_make_mob_label("推荐下一关", 11, MobileUiTheme.NEON_LIME, true))
		elif tier == "legendary":
			foot_hb.add_child(MobileUiTheme.make_icon_rect("trophy", 12, MobileUiTheme.HOT_MAGENTA))
			foot_hb.add_child(_make_mob_label("传奇名局复刻", 11, MobileUiTheme.HOT_MAGENTA, true))
		else:
			foot_hb.add_child(_make_mob_label("点击进入沙盘", 11, MobileUiTheme.TEXT_MUTED, false))
	else:
		if is_master_cleared:
			inner.add_child(_make_label("★ 大师金章已获", 12, Color(1.0, 0.86, 0.28)))
		elif is_recommended:
			var rec := _make_label("★ 推荐下一关", 12, Color(0.32, 0.98, 0.82))
			inner.add_child(rec)
		elif tier == "legendary":
			var leg := _make_label("★ 传奇名局复刻", 12, Color(1.0, 0.80, 0.26))
			inner.add_child(leg)
		else:
			inner.add_child(_make_label("点击进入沙盘", 12, Color(0.58, 0.72, 0.82)))

	return btn


func _build_sand_table_brief() -> void:
	var is_mob := _is_mobile_ui()
	_briefing_view = Control.new()
	_briefing_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_briefing_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_briefing_view)

	# Docked cleanly along the bottom edge so the ENTIRE central 3D table stays unobstructed!
	var dock := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN,
		Color(0.042, 0.068, 0.098, 0.93), Color(0.30, 0.78, 0.88, 0.65),
		12, 16, 3
	)
	_brief_dock = dock
	dock.anchor_left = 0.5
	dock.anchor_right = 0.5
	dock.anchor_top = 1.0
	dock.anchor_bottom = 1.0
	dock.grow_vertical = Control.GROW_DIRECTION_BEGIN
	dock.offset_left = -590
	dock.offset_right = 590
	dock.offset_top = -172
	dock.offset_bottom = -14
	_briefing_view.add_child(dock)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 18 if is_mob else 20)
	dock.add_child(hbox)

	# Left text briefing column (clean, spacious, zero jargon overload!).
	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 6 if is_mob else 8)
	hbox.add_child(text_col)

	var hdr_row := HBoxContainer.new()
	hdr_row.add_theme_constant_override("separation", 10 if is_mob else 12)
	text_col.add_child(hdr_row)
	_brief_badge_lbl = Label.new()
	_brief_badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_brief_badge_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_brief_badge_lbl.add_theme_font_size_override("font_size", 18 if is_mob else 19)
	_brief_badge_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.98, 0.99, 1.0))
	hdr_row.add_child(_brief_badge_lbl)
	if is_mob:
		_mob_brief_stars_box = HBoxContainer.new()
		_mob_brief_stars_box.add_theme_constant_override("separation", 3)
		_mob_brief_stars_box.alignment = BoxContainer.ALIGNMENT_CENTER
		_populate_star_icons(_mob_brief_stars_box, 0, 16)
		hdr_row.add_child(_mob_brief_stars_box)
		_brief_stars_lbl = _make_label("", 12, MobileUiTheme.TEXT_MUTED)
		_brief_stars_lbl.visible = false
		hdr_row.add_child(_brief_stars_lbl)
	else:
		_brief_stars_lbl = _make_label("☆☆☆", 16, Color(1.0, 0.84, 0.24))
		hdr_row.add_child(_brief_stars_lbl)
	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr_sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hdr_row.add_child(hdr_sp)
	if is_mob:
		var btn_rv_m := _make_mob_btn("volume", "重听讲解", "dark", 13, func() -> void: replay_briefing_voice_requested.emit())
		hdr_row.add_child(btn_rv_m)
	else:
		var btn_replay_voice := _make_std_button("♫ 重听讲解", func() -> void: replay_briefing_voice_requested.emit())
		btn_replay_voice.add_theme_font_size_override("font_size", 13)
		btn_replay_voice.add_theme_color_override("font_color", Color(0.92, 0.98, 1.0))
		var rv_style := StyleBoxFlat.new()
		rv_style.bg_color = Color(0.10, 0.28, 0.38, 0.94)
		rv_style.border_color = Color(0.36, 0.82, 0.96, 0.72)
		rv_style.set_border_width_all(1)
		rv_style.set_corner_radius_all(7)
		rv_style.content_margin_left = 10
		rv_style.content_margin_right = 10
		rv_style.content_margin_top = 4
		rv_style.content_margin_bottom = 4
		btn_replay_voice.add_theme_stylebox_override("normal", rv_style)
		var rv_hover := rv_style.duplicate() as StyleBoxFlat
		rv_hover.bg_color = rv_style.bg_color.lightened(0.12)
		btn_replay_voice.add_theme_stylebox_override("hover", rv_hover)
		btn_replay_voice.add_theme_stylebox_override("pressed", rv_hover)
		hdr_row.add_child(btn_replay_voice)

	# Interactive clickable slang pills row ("本关黑话（点开秒懂）").
	_brief_terms_row = HBoxContainer.new()
	_brief_terms_row.add_theme_constant_override("separation", 8)
	text_col.add_child(_brief_terms_row)

	# Concise 2-line plain-language briefing (easy to read at a glance!).
	_brief_story_lbl = _make_label("", 14, MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.86, 0.94, 0.98))
	_brief_story_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(_brief_story_lbl)

	_brief_recipe_lbl = _make_label("", 14, MobileUiTheme.NEON_LIME if is_mob else Color(0.46, 0.96, 0.74))
	_brief_recipe_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text_col.add_child(_brief_recipe_lbl)

	# Right action button column.
	var btn_col := VBoxContainer.new()
	btn_col.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_col.custom_minimum_size = Vector2(224, 0)
	btn_col.add_theme_constant_override("separation", 8)
	hbox.add_child(btn_col)

	if is_mob:
		var btn_coach_m := _make_mob_btn("play", "教练带我打", "orange", 15, func() -> void: coach_guided_requested.emit())
		btn_coach_m.custom_minimum_size = Vector2(0, 38)
		btn_col.add_child(btn_coach_m)

		var btn_solo_m := _make_mob_btn("target", "自己直接打", "lime", 15, func() -> void: solo_start_requested.emit())
		btn_solo_m.custom_minimum_size = Vector2(0, 38)
		btn_col.add_child(btn_solo_m)

		var sub_m_row := HBoxContainer.new()
		sub_m_row.add_theme_constant_override("separation", 8)
		btn_col.add_child(sub_m_row)
		var btn_terms_m := _make_mob_btn("book", "名词", "dark", 13, func() -> void:
			open_glossary_requested.emit(_current_stage_glossary_ids.duplicate(), "")
		)
		btn_terms_m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub_m_row.add_child(btn_terms_m)
		var btn_back_m := _make_mob_btn("academy", "目录", "ghost", 13, func() -> void: open_stage_select_requested.emit())
		btn_back_m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub_m_row.add_child(btn_back_m)
	else:
		var btn_coach := _make_accent_button("▶ 教练带我打", Color(0.68, 0.46, 0.14), func() -> void: coach_guided_requested.emit())
		btn_coach.custom_minimum_size = Vector2(0, 38)
		btn_col.add_child(btn_coach)

		var btn_solo := _make_accent_button("◉ 我自己直接打", Color(0.14, 0.56, 0.42), func() -> void: solo_start_requested.emit())
		btn_solo.custom_minimum_size = Vector2(0, 38)
		btn_col.add_child(btn_solo)

		var sub_btn_row := HBoxContainer.new()
		sub_btn_row.add_theme_constant_override("separation", 8)
		btn_col.add_child(sub_btn_row)
		var btn_terms := _make_std_button("◆ 名词精讲", func() -> void:
			open_glossary_requested.emit(_current_stage_glossary_ids.duplicate(), "")
		)
		btn_terms.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub_btn_row.add_child(btn_terms)
		var btn_back := _make_std_button("返回目录", func() -> void: open_stage_select_requested.emit())
		btn_back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sub_btn_row.add_child(btn_back)


func _build_result_modal() -> void:
	var is_mob := _is_mobile_ui()
	_result_view = Control.new()
	_result_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_result_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_result_view)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if is_mob else Color(0.02, 0.03, 0.05, 0.55)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_result_view.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_result_view.add_child(center)

	var card := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME,
		Color(0.045, 0.072, 0.105, 0.96), Color(0.36, 0.72, 0.88, 0.72),
		14, 24, 4
	)
	card.custom_minimum_size = Vector2(540, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	_res_title_lbl = Label.new()
	_res_title_lbl.text = "挑战成功！"
	_res_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_res_title_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_res_title_lbl.add_theme_font_size_override("font_size", 24)
	_res_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(0.32, 0.96, 0.68))
	vbox.add_child(_res_title_lbl)

	if is_mob:
		var stars_center := CenterContainer.new()
		vbox.add_child(stars_center)
		_mob_res_stars_box = HBoxContainer.new()
		_mob_res_stars_box.add_theme_constant_override("separation", 8)
		_populate_star_icons(_mob_res_stars_box, 3, 28)
		stars_center.add_child(_mob_res_stars_box)
		_res_stars_lbl = _make_label("", 12, MobileUiTheme.TEXT_MUTED)
		_res_stars_lbl.visible = false
		vbox.add_child(_res_stars_lbl)
	else:
		_res_stars_lbl = _make_label("★★★", 34, Color(1.0, 0.84, 0.24))
		_res_stars_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		vbox.add_child(_res_stars_lbl)

	_res_checklist_box = VBoxContainer.new()
	_res_checklist_box.add_theme_constant_override("separation", 5)
	vbox.add_child(_res_checklist_box)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	vbox.add_child(_make_mob_label("教练复盘点评", 14, MobileUiTheme.CYBER_CYAN, true) if is_mob else _make_label("教练复盘点评", 14, Color(0.46, 0.88, 1.0)))
	_res_feedback_lbl = _make_label("", 14, MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.92, 0.95, 0.98))
	_res_feedback_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_res_feedback_lbl)

	_res_btn_row = HBoxContainer.new()
	_res_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_res_btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(_res_btn_row)


func _build_match_result_modal() -> void:
	var is_mob := _is_mobile_ui()
	_match_result_view = Control.new()
	_match_result_view.name = "MatchResultModal"
	_match_result_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_match_result_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_match_result_view)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if is_mob else Color(0.02, 0.03, 0.05, 0.58)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_match_result_view.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_match_result_view.add_child(center)

	var card := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME,
		Color(0.045, 0.072, 0.105, 0.96), Color(0.96, 0.78, 0.30, 0.78),
		14, 24, 4
	)
	if not is_mob:
		var c_st := card.get_theme_stylebox("panel") as StyleBoxFlat
		if c_st != null:
			c_st.set_border_width_all(2)
	card.custom_minimum_size = Vector2(680, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	_mres_title_lbl = Label.new()
	_mres_title_lbl.text = "本局胜利！" if is_mob else "◆ 本局胜利！"
	_mres_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mres_title_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_mres_title_lbl.add_theme_font_size_override("font_size", 28)
	_mres_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(0.32, 0.96, 0.68))
	vbox.add_child(_mres_title_lbl)

	_mres_meta_lbl = _make_label("", 14, MobileUiTheme.TEXT_SECONDARY if is_mob else Color(0.76, 0.88, 0.95))
	_mres_meta_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_mres_meta_lbl)

	_mres_reason_lbl = _make_label("", 15, MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.94, 0.97, 1.0))
	_mres_reason_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_mres_reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_mres_reason_lbl)

	var compare_row := HBoxContainer.new()
	compare_row.add_theme_constant_override("separation", 14)
	vbox.add_child(compare_row)

	var p_box := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_CARD, MobileUiTheme.NEON_LIME,
		Color(0.04, 0.09, 0.08, 0.90), Color(0.28, 0.88, 0.64, 0.55),
		10, 14, 3
	)
	p_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	compare_row.add_child(p_box)
	var p_v := VBoxContainer.new()
	p_v.add_theme_constant_override("separation", 6)
	p_box.add_child(p_v)
	_mres_left_hdr_lbl = _make_mob_label("我", 16, MobileUiTheme.NEON_LIME, true) if is_mob else _make_label("我", 16, Color(0.36, 0.96, 0.72))
	p_v.add_child(_mres_left_hdr_lbl)
	_mres_player_summary_lbl = _make_label("", 14, MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.90, 0.96, 0.94))
	p_v.add_child(_mres_player_summary_lbl)

	var a_box := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_CARD, MobileUiTheme.STREET_ORANGE,
		Color(0.09, 0.07, 0.04, 0.90), Color(0.96, 0.74, 0.28, 0.55),
		10, 14, 3
	)
	a_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	compare_row.add_child(a_box)
	var a_v := VBoxContainer.new()
	a_v.add_theme_constant_override("separation", 6)
	a_box.add_child(a_v)
	_mres_right_hdr_lbl = _make_mob_label("陪练小妹", 16, MobileUiTheme.STREET_ORANGE, true) if is_mob else _make_label("陪练小妹", 16, Color(1.0, 0.82, 0.36))
	a_v.add_child(_mres_right_hdr_lbl)
	_mres_ai_summary_lbl = _make_label("", 14, MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.96, 0.93, 0.88))
	a_v.add_child(_mres_ai_summary_lbl)

	_mres_extra_box = VBoxContainer.new()
	_mres_extra_box.add_theme_constant_override("separation", 6)
	_mres_extra_box.visible = false
	vbox.add_child(_mres_extra_box)

	_mres_record_lbl = _make_mob_label("本难度战绩：0 胜 · 0 负", 15, MobileUiTheme.CYBER_CYAN, true) if is_mob else _make_label("本难度战绩：0 胜 · 0 负", 15, Color(1.0, 0.84, 0.30))
	_mres_record_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_mres_record_lbl)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	_mres_btn_row = HFlowContainer.new()
	_mres_btn_row.alignment = FlowContainer.ALIGNMENT_CENTER
	_mres_btn_row.add_theme_constant_override("h_separation", 8)
	_mres_btn_row.add_theme_constant_override("v_separation", 8)
	vbox.add_child(_mres_btn_row)


func _build_frame_result_modal() -> void:
	var is_mob := _is_mobile_ui()
	_frame_result_view = Control.new()
	_frame_result_view.name = "FrameResultModal"
	_frame_result_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame_result_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_frame_result_view)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if is_mob else Color(0.014, 0.024, 0.040, 0.62)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_frame_result_view.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame_result_view.add_child(center)

	var card := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_PANEL, MobileUiTheme.STREET_ORANGE,
		Color(0.042, 0.068, 0.102, 0.96), Color(0.96, 0.78, 0.30, 0.82),
		14, 24, 4
	)
	if not is_mob:
		var c_st := card.get_theme_stylebox("panel") as StyleBoxFlat
		if c_st != null:
			c_st.set_border_width_all(2)
	card.custom_minimum_size = Vector2(584, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	_fres_title_lbl = Label.new()
	_fres_title_lbl.text = "本局拿下！" if is_mob else "◆ 本局拿下！"
	_fres_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fres_title_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_fres_title_lbl.add_theme_font_size_override("font_size", 26)
	_fres_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(0.32, 0.96, 0.68))
	vbox.add_child(_fres_title_lbl)

	_fres_score_lbl = Label.new()
	_fres_score_lbl.text = "你  1 : 0  对手（抢 2 局）"
	_fres_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fres_score_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_fres_score_lbl.add_theme_font_size_override("font_size", 28 if is_mob else 30)
	_fres_score_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.86, 0.32))
	vbox.add_child(_fres_score_lbl)

	_fres_reason_lbl = _make_label("", 14, MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.88, 0.95, 0.98))
	_fres_reason_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fres_reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_fres_reason_lbl)

	_fres_badge_lbl = _make_mob_label("", 15, MobileUiTheme.STREET_ORANGE, true) if is_mob else _make_label("", 15, Color(1.0, 0.84, 0.28))
	_fres_badge_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fres_badge_lbl.visible = false
	vbox.add_child(_fres_badge_lbl)

	var sep := HSeparator.new()
	vbox.add_child(sep)

	_fres_next_lbl = _make_label("第 2 局将由 对手 开球", 14, MobileUiTheme.CYBER_CYAN if is_mob else Color(0.68, 0.92, 1.0))
	_fres_next_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_fres_next_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_fres_next_lbl)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(btn_row)

	if is_mob:
		_fres_next_btn = _make_mob_btn("play", "进入第 2 局", "lime", 15, func() -> void:
			if _fres_is_pvp:
				pvp_frame_ready_requested.emit()
			else:
				next_frame_requested.emit()
		)
		_fres_next_btn.custom_minimum_size = Vector2(166, 42)
		btn_row.add_child(_fres_next_btn)

		_fres_retry_miss_btn = _make_mob_btn("target", "单杆沙盒练此球", "orange", 14, func() -> void:
			retry_critical_miss_requested.emit()
		)
		_fres_retry_miss_btn.custom_minimum_size = Vector2(160, 42)
		btn_row.add_child(_fres_retry_miss_btn)

		_fres_exit_btn = _make_mob_btn("menu", "返回菜单", "ghost", 14, func() -> void:
			back_to_main_menu_requested.emit()
		)
		_fres_exit_btn.custom_minimum_size = Vector2(124, 42)
		btn_row.add_child(_fres_exit_btn)
	else:
		_fres_next_btn = _make_accent_button("▶ 进入第 2 局", Color(0.14, 0.58, 0.42), func() -> void:
			if _fres_is_pvp:
				pvp_frame_ready_requested.emit()
			else:
				next_frame_requested.emit()
		)
		_fres_next_btn.custom_minimum_size = Vector2(156, 40)
		btn_row.add_child(_fres_next_btn)

		_fres_retry_miss_btn = _make_accent_button("单杆沙盒练此球", Color(0.56, 0.38, 0.12), func() -> void:
			retry_critical_miss_requested.emit()
		)
		_fres_retry_miss_btn.custom_minimum_size = Vector2(158, 40)
		btn_row.add_child(_fres_retry_miss_btn)

		_fres_exit_btn = _make_std_button("结束返回菜单", func() -> void:
			back_to_main_menu_requested.emit()
		)
		_fres_exit_btn.custom_minimum_size = Vector2(126, 40)
		btn_row.add_child(_fres_exit_btn)


func _build_ghost_frame_result_modal() -> void:
	var is_mob := _is_mobile_ui()
	_ghost_frame_result_view = Control.new()
	_ghost_frame_result_view.name = "GhostFrameResultModal"
	_ghost_frame_result_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ghost_frame_result_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_ghost_frame_result_view)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if is_mob else Color(0.014, 0.024, 0.040, 0.62)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_ghost_frame_result_view.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost_frame_result_view.add_child(center)

	var card := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_PANEL, MobileUiTheme.CYBER_CYAN,
		Color(0.042, 0.068, 0.102, 0.96), Color(0.26, 0.86, 1.0, 0.82),
		14, 24, 4
	)
	if not is_mob:
		var c_st := card.get_theme_stylebox("panel") as StyleBoxFlat
		if c_st != null:
			c_st.set_border_width_all(2)
	card.custom_minimum_size = Vector2(600, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	_gfres_title_lbl = Label.new()
	_gfres_title_lbl.text = "本局清台成功!" if is_mob else "◆ 本局清台成功!"
	_gfres_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gfres_title_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_gfres_title_lbl.add_theme_font_size_override("font_size", 26)
	_gfres_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(0.32, 0.96, 0.68))
	vbox.add_child(_gfres_title_lbl)

	_gfres_score_lbl = Label.new()
	_gfres_score_lbl.text = "你  1 : 0  幽灵（抢 3 局）"
	_gfres_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gfres_score_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_gfres_score_lbl.add_theme_font_size_override("font_size", 26 if is_mob else 28)
	_gfres_score_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.86, 0.32))
	vbox.add_child(_gfres_score_lbl)

	_gfres_progress_lbl = _make_label("本局已清 0 / 3 球", 15, MobileUiTheme.CYBER_CYAN if is_mob else Color(0.76, 0.92, 1.0))
	_gfres_progress_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_gfres_progress_lbl)

	_gfres_reason_lbl = _make_label("", 14, MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.92, 0.95, 0.98))
	_gfres_reason_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gfres_reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_gfres_reason_lbl)

	_gfres_rule_lbl = _make_label("", 12, MobileUiTheme.TEXT_SECONDARY if is_mob else Color(1.0, 0.84, 0.44))
	_gfres_rule_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gfres_rule_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gfres_rule_lbl.visible = false
	vbox.add_child(_gfres_rule_lbl)

	vbox.add_child(HSeparator.new())

	_gfres_btn_row = HBoxContainer.new()
	_gfres_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_gfres_btn_row.add_theme_constant_override("separation", 10)
	vbox.add_child(_gfres_btn_row)


func _build_ghost_series_result_modal() -> void:
	var is_mob := _is_mobile_ui()
	_ghost_series_result_view = Control.new()
	_ghost_series_result_view.name = "GhostSeriesResultModal"
	_ghost_series_result_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_ghost_series_result_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_ghost_series_result_view)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if is_mob else Color(0.014, 0.024, 0.040, 0.66)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_ghost_series_result_view.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost_series_result_view.add_child(center)

	var card := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME,
		Color(0.042, 0.068, 0.102, 0.96), Color(0.96, 0.78, 0.30, 0.86),
		14, 24, 4
	)
	if not is_mob:
		var c_st := card.get_theme_stylebox("panel") as StyleBoxFlat
		if c_st != null:
			c_st.set_border_width_all(2)
	card.custom_minimum_size = Vector2(680, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	_gsres_title_lbl = Label.new()
	_gsres_title_lbl.text = "幽灵认证通关!" if is_mob else "★ 幽灵认证通关!"
	_gsres_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gsres_title_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_gsres_title_lbl.add_theme_font_size_override("font_size", 27)
	_gsres_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.86, 0.28))
	vbox.add_child(_gsres_title_lbl)

	_gsres_score_lbl = Label.new()
	_gsres_score_lbl.text = "最终比分  3 : 1（抢 3 局）"
	_gsres_score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gsres_score_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_gsres_score_lbl.add_theme_font_size_override("font_size", 24 if is_mob else 26)
	_gsres_score_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.96, 0.98, 1.0))
	vbox.add_child(_gsres_score_lbl)

	_gsres_progress_lbl = _make_label("单局最高清球：0 / 3 球", 15, MobileUiTheme.CYBER_CYAN if is_mob else Color(0.46, 0.92, 1.0))
	_gsres_progress_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(_gsres_progress_lbl)

	_gsres_unlock_box = VBoxContainer.new()
	_gsres_unlock_box.add_theme_constant_override("separation", 6)
	_gsres_unlock_box.visible = false
	vbox.add_child(_gsres_unlock_box)

	_gsres_reason_lbl = _make_label("", 13, MobileUiTheme.TEXT_SECONDARY if is_mob else Color(0.86, 0.92, 0.96))
	_gsres_reason_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_gsres_reason_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_gsres_reason_lbl)

	vbox.add_child(HSeparator.new())

	_gsres_btn_row = HFlowContainer.new()
	_gsres_btn_row.alignment = FlowContainer.ALIGNMENT_CENTER
	_gsres_btn_row.add_theme_constant_override("h_separation", 8)
	_gsres_btn_row.add_theme_constant_override("v_separation", 8)
	vbox.add_child(_gsres_btn_row)


func _build_sandbox_mastered_modal() -> void:
	var is_mob := _is_mobile_ui()
	_sandbox_mastered_view = Control.new()
	_sandbox_mastered_view.name = "SandboxMasteredModal"
	_sandbox_mastered_view.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_sandbox_mastered_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_sandbox_mastered_view)

	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = MobileUiTheme.SCRIM_MODAL if is_mob else Color(0.014, 0.024, 0.040, 0.64)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_sandbox_mastered_view.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sandbox_mastered_view.add_child(center)

	var card := _make_scheme_or_glass_panel(
		MobileUiTheme.BG_PANEL, MobileUiTheme.NEON_LIME,
		Color(0.048, 0.068, 0.098, 0.96), Color(1.0, 0.82, 0.30, 0.90),
		14, 24, 4
	)
	if not is_mob:
		var c_st := card.get_theme_stylebox("panel") as StyleBoxFlat
		if c_st != null:
			c_st.set_border_width_all(2)
	card.custom_minimum_size = Vector2(560, 0)
	center.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	card.add_child(vbox)

	_sbm_title_lbl = Label.new()
	_sbm_title_lbl.text = "此杆已掌握（连进 3 / 3）!" if is_mob else "★ 此杆已掌握（连进 3 / 3）!"
	_sbm_title_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sbm_title_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font() if is_mob else _ui_font)
	_sbm_title_lbl.add_theme_font_size_override("font_size", 26)
	_sbm_title_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME if is_mob else Color(1.0, 0.86, 0.28))
	vbox.add_child(_sbm_title_lbl)

	_sbm_body_lbl = _make_label(
		"你已连续 3 次打进刚才失误的那一杆！\n单杆练习沙盒仅用于反复练习同一杆，不会推进正式对局或改变比分。",
		14,
		MobileUiTheme.TEXT_PRIMARY if is_mob else Color(0.92, 0.96, 1.0)
	)
	_sbm_body_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sbm_body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_sbm_body_lbl)

	vbox.add_child(HSeparator.new())

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 12)
	vbox.add_child(btn_row)

	if is_mob:
		_sbm_return_btn = _make_mob_btn("play", "返回原对局继续", "lime", 15, func() -> void:
			sandbox_mastered_return_requested.emit()
		)
		_sbm_return_btn.custom_minimum_size = Vector2(220, 44)
		btn_row.add_child(_sbm_return_btn)

		_sbm_continue_btn = _make_mob_btn("reset", "留在沙盒再练几杆", "dark", 14, func() -> void:
			sandbox_mastered_continue_requested.emit()
		)
		_sbm_continue_btn.custom_minimum_size = Vector2(174, 44)
		btn_row.add_child(_sbm_continue_btn)
	else:
		_sbm_return_btn = _make_accent_button("▶ 返回原对局继续", Color(0.14, 0.58, 0.42), func() -> void:
			sandbox_mastered_return_requested.emit()
		)
		_sbm_return_btn.custom_minimum_size = Vector2(226, 44)
		btn_row.add_child(_sbm_return_btn)

		_sbm_continue_btn = _make_std_button("留在沙盒再练几杆", func() -> void:
			sandbox_mastered_continue_requested.emit()
		)
		_sbm_continue_btn.custom_minimum_size = Vector2(168, 44)
		btn_row.add_child(_sbm_continue_btn)


func _format_stars(stars: int) -> String:
	var s := clampi(stars, 0, 3)
	return "★".repeat(s) + "☆".repeat(3 - s)


func _make_glass_panel(bg_col: Color, border_col: Color, radius: int, pad: int) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = bg_col
	style.border_color = border_col
	style.set_border_width_all(1)
	style.set_corner_radius_all(radius)
	style.set_content_margin_all(pad)
	panel.add_theme_stylebox_override("panel", style)
	return panel


func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_std_button(text: String, cb: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.focus_mode = Control.FOCUS_NONE
	if _ui_font != null:
		btn.add_theme_font_override("font", _ui_font)
	btn.add_theme_font_size_override("font_size", 14)
	btn.pressed.connect(cb)
	return btn


func _make_accent_button(text: String, base_col: Color, cb: Callable) -> Button:
	var btn := _make_std_button(text, cb)
	var normal := StyleBoxFlat.new()
	normal.bg_color = base_col
	normal.border_color = base_col.lightened(0.32)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8
	btn.add_theme_stylebox_override("normal", normal)

	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = base_col.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	return btn


func _update_responsive_layout() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var vp_sz := vp.get_visible_rect().size
	var vp_w := vp_sz.x
	if vp_w < 100.0:
		return
	if _is_mobile_ui():
		var ins := _compute_mobile_safe_insets()
		if _mob_lobby_margin != null:
			_mob_lobby_margin.add_theme_constant_override("margin_left", int(ins["left"]))
			_mob_lobby_margin.add_theme_constant_override("margin_right", int(ins["right"]))
			_mob_lobby_margin.add_theme_constant_override("margin_top", int(ins["top"]))
			_mob_lobby_margin.add_theme_constant_override("margin_bottom", int(ins["bottom"]))
		if _mob_right_col != null:
			var col_w := clampf(vp_w * 0.355, 468.0, 564.0)
			_mob_right_col.offset_left = -int(round(col_w))
			_mob_right_col.offset_right = 0
		if _brief_dock != null:
			var dock_w_m := minf(1140.0, vp_w - float(int(ins["left"]) + int(ins["right"])))
			_brief_dock.offset_left = -dock_w_m * 0.5
			_brief_dock.offset_right = dock_w_m * 0.5
		if _stage_grid != null:
			_stage_grid.columns = 5 if vp_w >= 1340.0 else 4
		return
	if _main_vbox != null:
		_main_vbox.add_theme_constant_override("separation", 14 if vp_sz.y < 760.0 else 20)
	if _brief_dock != null:
		var dock_w := minf(1180.0, vp_w - 84.0)
		_brief_dock.offset_left = -dock_w * 0.5
		_brief_dock.offset_right = dock_w * 0.5
	if _stage_grid != null:
		_stage_grid.columns = 5 if vp_w >= 1200.0 else 4
	if not _main_menu_cards.is_empty():
		var card_w := clampf((vp_w - 120.0) / 4.0, 232.0, 286.0)
		for card in _main_menu_cards:
			if card != null:
				card.custom_minimum_size = Vector2(card_w, 274.0)


func _create_cjk_font() -> Font:
	return UiFont.get_font()
