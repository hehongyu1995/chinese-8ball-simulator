class_name SettingsMenu
extends CanvasLayer

## Modern 4K-ready translucent dark-glass PC game Graphics & Audio Settings modal.
## Centered at 980x640 so live lighting, wear, bloom & cloth changes remain visible around the edges.

signal settings_changed()
signal closed()
signal next_music_requested()

const TAB_TITLES: Array[String] = [
	"显示与抗锯齿",
	"光影与后期",
	"材质与特效",
	"音频设置",
]

var _ui_font: Font = null
var _root: Control = null
var _modal: PanelContainer = null
var _settings: GraphicsSettings = null
var _active_tab: int = 0
var _updating_ui: bool = false

var _preset_buttons: Dictionary = {} # preset_key -> Button
var _preset_status_lbl: Label = null
var _tab_buttons: Array[Button] = []
var _tab_scrolls: Array[ScrollContainer] = []
var _tab_pages: Array[Control] = []

# Segmented button groups: setting_key -> Array[{button: Button, value: Variant}]
var _option_groups: Dictionary = {}
# Audio sliders: setting_key -> {slider: HSlider, label: Label}
var _slider_groups: Dictionary = {}
var _music_track_lbl: Label = null


func _init() -> void:
	layer = 15


func _ready() -> void:
	_ui_font = _create_cjk_font()
	_build_ui()
	var vp := get_viewport()
	if vp != null:
		vp.size_changed.connect(_update_responsive_layout)
	_update_responsive_layout()
	_root.visible = false


func is_open() -> bool:
	return _root != null and _root.visible


func get_active_tab() -> int:
	return _active_tab


func get_tab_content(idx: int) -> Control:
	if idx < 0 or idx >= _tab_pages.size():
		return null
	return _tab_pages[idx]


func set_current_music_track(title_text: String) -> void:
	if _music_track_lbl != null:
		_music_track_lbl.text = title_text


func open(settings: GraphicsSettings) -> void:
	_settings = settings
	if _root == null:
		return
	_update_responsive_layout()
	_root.visible = true
	select_tab(_active_tab)
	refresh_from_settings()


func close(save: bool = true) -> void:
	if _root == null or not _root.visible:
		return
	if save and _settings != null:
		_settings.save_settings()
	_root.visible = false
	closed.emit()


func select_tab(tab_idx: int) -> void:
	_active_tab = clampi(tab_idx, 0, _tab_pages.size() - 1)
	for i in range(_tab_pages.size()):
		if i < _tab_scrolls.size():
			_tab_scrolls[i].visible = (i == _active_tab)
			_tab_pages[i].visible = true
		else:
			_tab_pages[i].visible = (i == _active_tab)
		_style_tab_button(_tab_buttons[i], i == _active_tab)


func select_preset(preset_name: String) -> void:
	if _settings == null:
		return
	_settings.apply_preset(preset_name)
	refresh_from_settings()
	settings_changed.emit()


func refresh_from_settings() -> void:
	if _settings == null:
		return
	_updating_ui = true

	if _preset_status_lbl != null:
		_preset_status_lbl.text = "当前预设：" + _settings.get_preset_label()

	for pkey in _preset_buttons.keys():
		var btn: Button = _preset_buttons[pkey]
		_style_pill_button(btn, pkey == _settings.preset, true)

	for skey in _option_groups.keys():
		var cur_val: Variant = _settings.get(skey)
		var items: Array = _option_groups[skey]
		for item in items:
			var b: Button = item["button"]
			var v: Variant = item["value"]
			var matched := false
			if v is float and cur_val is float:
				matched = is_equal_approx(float(v), float(cur_val))
			else:
				matched = (v == cur_val)
			_style_pill_button(b, matched, false)

	for skey in _slider_groups.keys():
		var sg: Dictionary = _slider_groups[skey]
		var val := float(_settings.get(skey))
		var sl: HSlider = sg["slider"]
		var lbl: Label = sg["label"]
		sl.value = val * 100.0
		lbl.text = "%d%%" % int(round(val * 100.0))

	_updating_ui = false


func _on_option_selected(skey: String, value: Variant) -> void:
	if _updating_ui or _settings == null:
		return
	_settings.set_value(skey, value)
	refresh_from_settings()
	settings_changed.emit()


func _on_slider_changed(skey: String, pct_value: float) -> void:
	if _updating_ui or _settings == null:
		return
	var norm := clampf(pct_value / 100.0, 0.0, 1.0)
	_settings.set_value(skey, norm)
	if _slider_groups.has(skey):
		var lbl: Label = (_slider_groups[skey] as Dictionary)["label"]
		lbl.text = "%d%%" % int(round(norm * 100.0))
	settings_changed.emit()


func _on_reset_defaults() -> void:
	if _settings == null:
		return
	_settings.reset_defaults()
	refresh_from_settings()
	settings_changed.emit()


func _build_ui() -> void:
	_root = Control.new()
	_root.name = "SettingsRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	# Light translucent edge scrim so user clearly sees live 3D table behind and around the modal.
	var scrim := ColorRect.new()
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.color = Color(0.015, 0.025, 0.040, 0.28)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(center)

	var modal := PanelContainer.new()
	_modal = modal
	modal.name = "SettingsModal"
	modal.custom_minimum_size = Vector2(980, 640)
	modal.mouse_filter = Control.MOUSE_FILTER_STOP
	var mstyle := StyleBoxFlat.new()
	mstyle.bg_color = Color(0.042, 0.066, 0.098, 0.90)
	mstyle.border_color = Color(0.30, 0.72, 0.86, 0.65)
	mstyle.set_border_width_all(1)
	mstyle.set_corner_radius_all(14)
	mstyle.content_margin_left = 24
	mstyle.content_margin_right = 24
	mstyle.content_margin_top = 18
	mstyle.content_margin_bottom = 18
	modal.add_theme_stylebox_override("panel", mstyle)
	center.add_child(modal)

	var main_vbox := VBoxContainer.new()
	main_vbox.add_theme_constant_override("separation", 12)
	modal.add_child(main_vbox)

	# Top header bar: Title + 4 preset buttons + live status pill.
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	main_vbox.add_child(hdr)

	var title := _make_label("◆ 图形与系统设置", 22, Color(0.96, 0.98, 1.0))
	hdr.add_child(title)

	var hdr_sp := Control.new()
	hdr_sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hdr.add_child(hdr_sp)

	var preset_defs := [
		["low", "低 Low"],
		["medium", "中 Medium"],
		["high", "高 High"],
		["ultra", "极致 Ultra"],
	]
	for pd in preset_defs:
		var pkey: String = pd[0]
		var btn := _make_base_button(pd[1], 13)
		btn.custom_minimum_size = Vector2(96, 32)
		btn.pressed.connect(func() -> void: select_preset(pkey))
		_preset_buttons[pkey] = btn
		hdr.add_child(btn)

	var status_pill := PanelContainer.new()
	var sp_style := StyleBoxFlat.new()
	sp_style.bg_color = Color(0.08, 0.14, 0.20, 0.92)
	sp_style.border_color = Color(0.34, 0.86, 0.74, 0.60)
	sp_style.set_border_width_all(1)
	sp_style.set_corner_radius_all(8)
	sp_style.content_margin_left = 10
	sp_style.content_margin_right = 10
	sp_style.content_margin_top = 4
	sp_style.content_margin_bottom = 4
	status_pill.add_theme_stylebox_override("panel", sp_style)
	hdr.add_child(status_pill)

	_preset_status_lbl = _make_label("当前预设：极致 Ultra", 13, Color(0.42, 0.96, 0.78))
	status_pill.add_child(_preset_status_lbl)

	# 4 category tabs.
	var tab_bar := HBoxContainer.new()
	tab_bar.add_theme_constant_override("separation", 8)
	main_vbox.add_child(tab_bar)

	_tab_buttons.clear()
	for i in range(TAB_TITLES.size()):
		var tbtn := _make_base_button(TAB_TITLES[i], 15)
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.custom_minimum_size = Vector2(0, 38)
		var idx := i
		tbtn.pressed.connect(func() -> void: select_tab(idx))
		_tab_buttons.append(tbtn)
		tab_bar.add_child(tbtn)

	main_vbox.add_child(HSeparator.new())

	# Tab body container.
	var body_panel := PanelContainer.new()
	body_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var bstyle := StyleBoxFlat.new()
	bstyle.bg_color = Color(0.032, 0.050, 0.075, 0.72)
	bstyle.border_color = Color(0.24, 0.42, 0.56, 0.35)
	bstyle.set_border_width_all(1)
	bstyle.set_corner_radius_all(10)
	bstyle.content_margin_left = 18
	bstyle.content_margin_right = 18
	bstyle.content_margin_top = 14
	bstyle.content_margin_bottom = 14
	body_panel.add_theme_stylebox_override("panel", bstyle)
	main_vbox.add_child(body_panel)

	var pages_holder := Control.new()
	pages_holder.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pages_holder.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body_panel.add_child(pages_holder)

	_tab_scrolls.clear()
	_tab_pages.clear()
	_tab_pages.append(_build_display_tab(pages_holder))
	_tab_pages.append(_build_lighting_tab(pages_holder))
	_tab_pages.append(_build_materials_tab(pages_holder))
	_tab_pages.append(_build_audio_tab(pages_holder))

	# Footer row.
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 12)
	main_vbox.add_child(footer)

	var reset_btn := _make_base_button("恢复默认", 14)
	reset_btn.custom_minimum_size = Vector2(126, 38)
	_style_pill_button(reset_btn, false, false)
	reset_btn.pressed.connect(_on_reset_defaults)
	footer.add_child(reset_btn)

	var hint_lbl := _make_label("所有画质与音效修改实时生效 — 可直接观察四周 3D 球台效果", 13, Color(0.68, 0.80, 0.88))
	hint_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	footer.add_child(hint_lbl)

	var save_btn := _make_accent_button("保存并关闭 (Esc)", Color(0.14, 0.56, 0.44))
	save_btn.custom_minimum_size = Vector2(180, 38)
	save_btn.pressed.connect(func() -> void: close(true))
	footer.add_child(save_btn)

	select_tab(0)


func _build_display_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 10)
	_add_option_row(box, "显示模式", "切换窗口化、无边框或独占全屏", "window_mode", [
		["窗口", "windowed"],
		["无边框全屏", "borderless"],
		["独占全屏", "fullscreen"],
	])
	_add_option_row(box, "垂直同步 VSync", "消除画面撕裂，自适应模式兼顾低延迟", "vsync", [
		["开启", "enabled"],
		["关闭", "disabled"],
		["自适应", "adaptive"],
	])
	_add_option_row(box, "帧率上限 FPS Cap", "限制最高渲染帧率以降低功耗与发热", "fps_cap", [
		["不限", 0],
		["60 FPS", 60],
		["120 FPS", 120],
		["144 FPS", 144],
	])
	_add_option_row(box, "多重采样 MSAA 3D", "硬件几何边缘抗锯齿（推荐 4x）", "msaa_3d", [
		["关闭", 0],
		["2x", 1],
		["4x", 2],
		["8x", 3],
	])
	_add_option_row(box, "后期抗锯齿 Post-AA", "平滑高光与细线锯齿（FXAA / TAA）", "post_aa", [
		["关闭", "off"],
		["FXAA", "fxaa"],
		["TAA", "taa"],
	])
	_add_option_row(box, "3D 渲染比例", "降低内部 3D 分辨率可大幅提升帧率", "render_scale", [
		["75%", 0.75],
		["85%", 0.85],
		["100% 原生", 1.0],
	])
	_add_option_row(box, "界面缩放 UI Scale", "适配 2K / 4K HiDPI 显示器界面大小", "ui_scale", [
		["85%", 0.85],
		["100%", 1.0],
		["115%", 1.15],
		["130%", 1.30],
	])
	_add_option_row(box, "实时帧率显示", "在屏幕右上角显示轻量 FPS 计数", "show_fps", [
		["关闭", false],
		["开启", true],
	])
	return box


func _build_lighting_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 10)
	_add_option_row(box, "环境光遮蔽 SSAO", "增强库边、球体与袋口角落立体纵深阴影", "ssao", [
		["关闭", "off"],
		["中 Medium", "medium"],
		["高 High", "high"],
	])
	_add_option_row(box, "间接光反弹 SSIL", "模拟翠绿/湖蓝台呢向球体与库边的漫反射溢色", "ssil", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "屏幕空间反射 SSR", "增强花梨木扶手、镀铬饰条与球面光泽反射", "ssr", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "球厅反射探针", "实时为 16 颗球反射顶棚灯带与球厅空间环境", "reflection_probe", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "软阴影质量", "控制多灯源投影数量与 PCF 柔边过滤精度", "shadow_quality", [
		["低", 0],
		["中", 1],
		["高", 2],
		["极致", 3],
	])
	_add_option_row(box, "HDR 柔和泛光 Glow", "为顶棚灯带、壁灯与球面高光增添影院级光晕", "glow", [
		["关闭", "off"],
		["柔和", "soft"],
		["强烈", "strong"],
	])
	_add_option_row(box, "电影色调映射 Tonemap", "AgX 保留鲜艳球色不偏色，ACES 对比更锐利", "tonemap", [
		["AgX (推荐)", "agx"],
		["ACES", "aces"],
		["Filmic", "filmic"],
	])
	_add_option_row(box, "色彩防色带 Debanding", "消除暗部渐变与灯光衰减区域的阶梯色带", "debanding", [
		["关闭", false],
		["开启", true],
	])
	return box


func _build_materials_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 16)
	_add_option_row(box, "球面磨损与细微划痕", "控制酚醛树脂球面的撞击微痕、划痕与清漆损耗", "ball_wear", [
		["全新 0%", 0.0],
		["轻微 50%", 0.5],
		["真实 100%", 1.0],
		["沧桑 140%", 1.4],
	])
	_add_option_row(box, "实时 16 球接触阴影 AO", "解析级球底柔和暗影，消除悬空感并随落袋渐隐", "contact_ao", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "巧克粉尘与光束浮尘", "出杆巧克轻雾、大力撞击微尘及顶灯微粒浮尘", "vfx_enabled", [
		["关闭", false],
		["开启", true],
	])
	_add_option_row(box, "球台台呢配色", "随时切换星牌经典翠绿 6811 或乔氏赛场湖蓝", "cloth_theme", [
		["星牌翠绿", "green"],
		["乔氏湖蓝", "blue"],
	])
	_add_option_row(box, "3D 陪练助教", "在球桌旁显示 3D 台球助教并同步互动动作与视线追踪", "show_coach_avatar", [
		["关闭", false],
		["开启", true],
	])
	return box


func _build_audio_tab(parent: Control) -> Control:
	var box := _make_tab_vbox(parent, 12)
	_add_slider_row(box, "主音量 Master", "控制全局所有台球音效与房间混响输出音量", "master_volume")
	_add_slider_row(box, "击球与碰撞音效 SFX", "控制出杆、球球清脆撞击、碰库与进袋声响", "sfx_volume")
	_add_slider_row(box, "台呢滚动声 Roll", "控制球体高速滑行与纯滚时的细微毛呢摩擦声", "roll_volume")
	_add_option_row(box, "陪练人声语音", "开启或关闭台球陪练小妹的教学讲解与实战互动语音", "voice_enabled", [
		["开启", true],
		["关闭", false],
	])
	_add_slider_row(box, "陪练语音音量", "独立调节陪练小妹讲解、夸奖与调侃语音音量", "voice_volume")
	_add_option_row(box, "语音空间质感", "球厅近场模拟真实桌边微混响融合音效，纯净干声极致贴耳", "voice_space", [
		["球厅近场", "hall"],
		["纯净干声", "dry"],
	])
	_add_option_row(box, "爵士背景音乐 BGM", "开启或关闭球厅爵士酒廊背景音乐自动轮播", "music_enabled", [
		["开启", true],
		["关闭", false],
	])
	_add_slider_row(box, "背景音乐音量", "独立调节爵士酒廊背景音乐音量（人声讲解时自动柔降）", "music_volume")
	_add_option_row(box, "火热动态配乐", "连进升温与蓝焰无双时自动切入动感配乐，失误后平滑回归爵士", "dynamic_hot_music", [
		["开启", true],
		["关闭", false],
	])
	_add_music_track_row(box)
	_add_option_row(box, "线性触感反馈", "安卓线性马达碰撞、微调齿轮与蓄力手感", "haptics_strength", [
		["关闭", "off"],
		["轻柔", "light"],
		["标准", "medium"],
		["强劲", "strong"],
	])
	_add_option_row(box, "滚球台呢微震", "高速滚球时叠加极轻低频滚布颗粒触感", "haptics_roll_enabled", [
		["关闭", false],
		["开启", true],
	])
	return box


func _add_music_track_row(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.custom_minimum_size = Vector2(0, 48)
	parent.add_child(row)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 2)
	row.add_child(left)

	left.add_child(_make_label("当前播放曲目", 14, Color(0.95, 0.97, 1.0)))
	_music_track_lbl = _make_label("丝绒夜幕 · 醇厚萨克斯 (Velvet Break - Late Night Sax)", 13, Color(0.98, 0.86, 0.56))
	left.add_child(_music_track_lbl)

	var skip_btn := _make_base_button("▶▶ 下一曲", 13)
	skip_btn.custom_minimum_size = Vector2(118, 34)
	skip_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_style_pill_button(skip_btn, false, false)
	skip_btn.pressed.connect(func() -> void: next_music_requested.emit())
	row.add_child(skip_btn)


func _make_tab_vbox(parent: Control, sep: int) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	_tab_scrolls.append(scroll)

	var box := VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", sep)
	scroll.add_child(box)
	return box


func _add_option_row(parent: VBoxContainer, title_text: String, desc_text: String, skey: String, options: Array) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	row.custom_minimum_size = Vector2(0, 40)
	parent.add_child(row)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 1)
	row.add_child(left)

	left.add_child(_make_label(title_text, 14, Color(0.95, 0.97, 1.0)))
	left.add_child(_make_label(desc_text, 12, Color(0.62, 0.74, 0.84)))

	var btn_group := HBoxContainer.new()
	btn_group.alignment = BoxContainer.ALIGNMENT_END
	btn_group.add_theme_constant_override("separation", 6)
	row.add_child(btn_group)

	var entries: Array = []
	for opt in options:
		var lbl_str: String = opt[0]
		var val: Variant = opt[1]
		var b := _make_base_button(lbl_str, 13)
		b.custom_minimum_size = Vector2(88 if options.size() >= 4 else 104, 32)
		var captured_val: Variant = val
		b.pressed.connect(func() -> void: _on_option_selected(skey, captured_val))
		btn_group.add_child(b)
		entries.append({"button": b, "value": val})
	_option_groups[skey] = entries


func _add_slider_row(parent: VBoxContainer, title_text: String, desc_text: String, skey: String) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	row.custom_minimum_size = Vector2(0, 56)
	parent.add_child(row)

	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.alignment = BoxContainer.ALIGNMENT_CENTER
	left.add_theme_constant_override("separation", 2)
	row.add_child(left)

	left.add_child(_make_label(title_text, 15, Color(0.95, 0.97, 1.0)))
	left.add_child(_make_label(desc_text, 12, Color(0.64, 0.76, 0.86)))

	var slider := HSlider.new()
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.value = 100.0
	slider.custom_minimum_size = Vector2(300, 28)
	slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	slider.focus_mode = Control.FOCUS_NONE
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.value_changed.connect(func(v: float) -> void: _on_slider_changed(skey, v))
	row.add_child(slider)

	var val_lbl := _make_label("100%", 15, Color(0.42, 0.94, 0.82))
	val_lbl.custom_minimum_size = Vector2(56, 0)
	val_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(val_lbl)

	_slider_groups[skey] = {"slider": slider, "label": val_lbl}


func _make_label(text: String, font_size: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _ui_font != null:
		lbl.add_theme_font_override("font", _ui_font)
	lbl.add_theme_font_size_override("font_size", font_size)
	lbl.add_theme_color_override("font_color", col)
	return lbl


func _make_base_button(text: String, font_size: int) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	if _ui_font != null:
		btn.add_theme_font_override("font", _ui_font)
	btn.add_theme_font_size_override("font_size", font_size)
	return btn


func _make_accent_button(text: String, base_col: Color) -> Button:
	var btn := _make_base_button(text, 14)
	var normal := StyleBoxFlat.new()
	normal.bg_color = base_col
	normal.border_color = base_col.lightened(0.32)
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(8)
	normal.content_margin_left = 14
	normal.content_margin_right = 14
	btn.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = base_col.lightened(0.12)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	return btn


func _style_tab_button(btn: Button, active: bool) -> void:
	var st := StyleBoxFlat.new()
	if active:
		st.bg_color = Color(0.14, 0.42, 0.56, 0.94)
		st.border_color = Color(0.38, 0.88, 0.98, 0.92)
		btn.add_theme_color_override("font_color", Color(0.98, 0.99, 1.0))
	else:
		st.bg_color = Color(0.075, 0.110, 0.155, 0.85)
		st.border_color = Color(0.24, 0.38, 0.48, 0.45)
		btn.add_theme_color_override("font_color", Color(0.76, 0.84, 0.92))
	st.set_border_width_all(1)
	st.set_corner_radius_all(8)
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.08)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)


func _style_pill_button(btn: Button, selected: bool, is_preset: bool) -> void:
	var st := StyleBoxFlat.new()
	if selected:
		st.bg_color = Color(0.14, 0.56, 0.46, 0.96) if is_preset else Color(0.16, 0.48, 0.66, 0.96)
		st.border_color = Color(0.38, 0.96, 0.78, 0.95) if is_preset else Color(0.42, 0.88, 1.0, 0.95)
		btn.add_theme_color_override("font_color", Color(0.99, 1.0, 1.0))
	else:
		st.bg_color = Color(0.082, 0.118, 0.165, 0.88)
		st.border_color = Color(0.25, 0.38, 0.48, 0.48)
		btn.add_theme_color_override("font_color", Color(0.78, 0.86, 0.93))
	st.set_border_width_all(1)
	st.set_corner_radius_all(7)
	st.content_margin_left = 8
	st.content_margin_right = 8
	btn.add_theme_stylebox_override("normal", st)
	var hv := st.duplicate() as StyleBoxFlat
	hv.bg_color = st.bg_color.lightened(0.10)
	btn.add_theme_stylebox_override("hover", hv)
	btn.add_theme_stylebox_override("pressed", hv)


func _update_responsive_layout() -> void:
	if _modal == null:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var vp_sz := vp.get_visible_rect().size
	if vp_sz.x < 100.0 or vp_sz.y < 100.0:
		return
	var mw := minf(980.0, vp_sz.x - 80.0)
	var mh := minf(640.0, vp_sz.y - 60.0)
	_modal.custom_minimum_size = Vector2(mw, mh)


func _create_cjk_font() -> Font:
	return UiFont.get_font()
