class_name VrWorldUi
extends Node3D

## Crisp, zero-tofu 90Hz-optimized 3D spatial UI for Meta Quest 2 VR:
## 1) Always-visible floating Table Scoreboard (1152x384, throttled to max 2Hz redraws
##    except immediate on callout/banner/menu) with Frame-1 Chinese control guide.
## 2) Always-accessible Floating Quick Bar (1024x136) right below scoreboard; both
##    auto-flip to whichever long rail is opposite the player (with hysteresis).
## 3) Interactive 3D Floating Control Menu (880x770, toggled via Y/B/Menu 1.05m in
##    front of face, laser-clickable with Trigger).

signal menu_action_requested(action_id: String)

const BOARD_W_M := 1.10
const BOARD_H_M := 0.36
const BOARD_PX_W := 1152
const BOARD_PX_H := 384
const BOARD_REDRAW_INTERVAL := 0.50 # Max 2Hz normal telemetry redraws for 90Hz GPU budget

const QUICK_W_M := 1.18
const QUICK_H_M := 0.14
const QUICK_PX_W := 1024
const QUICK_PX_H := 136

const MENU_W_M := 0.86
const MENU_H_M := 0.75
const MENU_PX_W := 880
const MENU_PX_H := 770
const MENU_OPEN_DISTANCE_M := 1.05

const RAIL_UI_Z := 0.95
const SIDE_FLIP_HYSTERESIS_Z := 0.15

const CONTROLS_HINT_RIGHT := "右摇杆瞄准 · 按住右扳机后拉松手出杆 · A键站到白球后 · B键开菜单"
const CONTROLS_HINT_LEFT := "左摇杆瞄准 · 按住左扳机后拉松手出杆 · X键站到白球后 · Y键开菜单"
const CONTROLS_HINT_DUAL := "摇杆瞄准 · 按住扳机后拉松手出杆 · A/X站到白球后 · B/Y开菜单"
const CONTROLS_HINT_TEXT := CONTROLS_HINT_RIGHT

const MENU_ITEMS: Array[Dictionary] = [
	{"id": "free_play", "label": "自由练球 · 标准16球", "accent": Color(0.28, 0.90, 0.76)},
	{"id": "pve_medium", "label": "AI 实战对局 · 中等", "accent": Color(0.98, 0.78, 0.28)},
	{"id": "pve_hard", "label": "AI 实战对局 · 大师", "accent": Color(1.0, 0.46, 0.26)},
	{"id": "challenge_0", "label": "单球学院挑战", "accent": Color(0.42, 0.84, 1.0)},
	{"id": "toggle_cloth", "label": "切换台呢颜色（绿 / 蓝）", "accent": Color(0.36, 0.92, 0.56)},
	{"id": "toggle_coach", "label": "切换3D陪练（关/开）", "accent": Color(0.96, 0.68, 0.86)},
	{"id": "rerack", "label": "重新摆球", "accent": Color(0.86, 0.88, 0.94)},
	{"id": "reset_height", "label": "重置视角高度", "accent": Color(0.76, 0.84, 0.96)},
	{"id": "close_menu", "label": "回到球桌（关闭菜单）", "accent": Color(0.62, 0.70, 0.80)},
]

const QUICK_ITEMS: Array[Dictionary] = [
	{"id": "quick_snap", "label": "回第一人称", "accent": Color(0.30, 0.94, 0.78)},
	{"id": "quick_turn_left", "label": "左转", "accent": Color(0.44, 0.86, 1.0)},
	{"id": "quick_turn_right", "label": "右转", "accent": Color(0.44, 0.86, 1.0)},
	{"id": "quick_cycle_spin", "label": "中杆", "accent": Color(1.0, 0.78, 0.28)},
	{"id": "quick_cycle_height", "label": "标准", "accent": Color(0.72, 0.84, 1.0)},
	{"id": "rerack", "label": "重摆", "accent": Color(0.98, 0.62, 0.34)},
	{"id": "toggle_menu", "label": "菜单", "accent": Color(0.88, 0.92, 0.98)},
]

var _ui_font: Font = null

# Shared far-rail anchor (auto-flips between z = -0.95 and z = +0.95).
var _rail_ui_root: Node3D = null
var _ui_on_pos_z: bool = false

# Table scoreboard nodes.
var _board_root: Node3D = null
var _board_vp: SubViewport = null
var _board_canvas: Control = null
var _board_mesh: MeshInstance3D = null
var _board_dirty: bool = true
var _board_urgent_dirty: bool = true
var _board_redraw_accum: float = BOARD_REDRAW_INTERVAL
var board_redraw_count: int = 0

# Always-accessible Floating Quick Bar nodes.
var _quick_root: Node3D = null
var _quick_vp: SubViewport = null
var _quick_canvas: Control = null
var _quick_mesh: MeshInstance3D = null
var _quick_dirty: bool = true
var _quick_hovered_idx: int = -1
var _quick_button_rects: Array[Rect2] = []
var _quick_spin_label: String = "中杆"
var _quick_height_label: String = "标准"

# Floating menu nodes.
var _menu_root: Node3D = null
var _menu_vp: SubViewport = null
var _menu_canvas: Control = null
var _menu_mesh: MeshInstance3D = null
var _menu_open: bool = false
var _menu_dirty: bool = true
var _hovered_idx: int = -1
var _menu_button_rects: Array[Rect2] = []
var _coach_avatar_enabled: bool = false

# Live scoreboard telemetry state.
var _target_hz: int = 90
var _live_fps: int = 90
var _fps_accum_t: float = 0.0
var _input_mode_label: String = "单右手柄"
var _mode_label: String = "自由练球"
var _shot_count: int = 0
var _power_mps: float = 3.8
var _is_charging: bool = false
var _tip_x: float = 0.0
var _tip_y: float = 0.0
var _elev_deg: float = 3.0
var _assist_label: String = "专业简洁"
var _cloth_label: String = "星牌翠绿"
var _match_line: String = ""
var _banner_text: String = "高清稳像 90Hz 模式 · 右摇杆瞄准 · 按住右扳机后拉松手出杆 · A键瞬移站位 · B键菜单"
var _banner_color: Color = Color(0.45, 0.92, 1.0)
var _banner_timer: float = 5.0
var _callout_title: String = ""
var _callout_sub: String = ""
var _callout_color: Color = Color(1.0, 0.82, 0.28)
var _callout_timer: float = 0.0
var _hot_tier: int = 0
var _streak_count: int = 0


class _BoardCanvas extends Control:
	var owner_ui: VrWorldUi = null

	func _draw() -> void:
		if owner_ui != null:
			owner_ui._draw_scoreboard(self)


class _QuickBarCanvas extends Control:
	var owner_ui: VrWorldUi = null

	func _draw() -> void:
		if owner_ui != null:
			owner_ui._draw_quick_bar(self)


class _MenuCanvas extends Control:
	var owner_ui: VrWorldUi = null

	func _draw() -> void:
		if owner_ui != null:
			owner_ui._draw_menu(self)


func _ready() -> void:
	_ui_font = UiFont.get_font()
	_compute_menu_button_rects()
	_compute_quick_button_rects()
	_build_rail_anchor()
	_build_scoreboard()
	_build_quick_bar()
	_build_floating_menu()


func _compute_menu_button_rects() -> void:
	_menu_button_rects.clear()
	var pad_x := 40.0
	var btn_w := float(MENU_PX_W) - pad_x * 2.0
	var top_y := 88.0
	var btn_h := 60.0
	var gap := 8.5
	for i in range(MENU_ITEMS.size()):
		var y := top_y + float(i) * (btn_h + gap)
		_menu_button_rects.append(Rect2(pad_x, y, btn_w, btn_h))


func _compute_quick_button_rects() -> void:
	_quick_button_rects.clear()
	var n := QUICK_ITEMS.size()
	var pad_x := 16.0
	var pad_y := 16.0
	var gap := 12.0
	var btn_w := (float(QUICK_PX_W) - pad_x * 2.0 - gap * float(n - 1)) / float(n)
	var btn_h := float(QUICK_PX_H) - pad_y * 2.0
	for i in range(n):
		var x := pad_x + float(i) * (btn_w + gap)
		_quick_button_rects.append(Rect2(x, pad_y, btn_w, btn_h))


func _make_screen_mat(tex: Texture2D) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	m.albedo_texture = tex
	return m


func _build_rail_anchor() -> void:
	if _rail_ui_root != null:
		return
	_rail_ui_root = Node3D.new()
	_rail_ui_root.name = "VrRailUiAnchor"
	_rail_ui_root.position = Vector3(0.0, 0.0, -RAIL_UI_Z)
	_rail_ui_root.rotation_degrees = Vector3(0.0, 0.0, 0.0)
	add_child(_rail_ui_root)


func _build_scoreboard() -> void:
	if _board_root != null:
		return
	_build_rail_anchor()
	_board_root = Node3D.new()
	_board_root.name = "VrTableScoreboard"
	_board_root.position = Vector3(0.0, 0.88, 0.0)
	_board_root.rotation_degrees = Vector3(-12.0, 0.0, 0.0)
	_rail_ui_root.add_child(_board_root)

	_board_vp = SubViewport.new()
	_board_vp.name = "ScoreboardViewport"
	_board_vp.size = Vector2i(BOARD_PX_W, BOARD_PX_H)
	_board_vp.transparent_bg = true
	_board_vp.disable_3d = true
	_board_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_board_root.add_child(_board_vp)

	var canvas := _BoardCanvas.new()
	canvas.owner_ui = self
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_board_vp.add_child(canvas)
	_board_canvas = canvas

	var quad := QuadMesh.new()
	quad.size = Vector2(BOARD_W_M, BOARD_H_M)
	var mat := _make_screen_mat(_board_vp.get_texture())

	_board_mesh = MeshInstance3D.new()
	_board_mesh.name = "ScoreboardQuad"
	_board_mesh.mesh = quad
	_board_mesh.material_override = mat
	_board_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_board_root.add_child(_board_mesh)


func _build_quick_bar() -> void:
	if _quick_root != null:
		return
	_build_rail_anchor()
	_quick_root = Node3D.new()
	_quick_root.name = "VrFloatingQuickBar"
	_quick_root.position = Vector3(0.0, 0.59, 0.03)
	_quick_root.rotation_degrees = Vector3(-16.0, 0.0, 0.0)
	_rail_ui_root.add_child(_quick_root)

	_quick_vp = SubViewport.new()
	_quick_vp.name = "QuickBarViewport"
	_quick_vp.size = Vector2i(QUICK_PX_W, QUICK_PX_H)
	_quick_vp.transparent_bg = true
	_quick_vp.disable_3d = true
	_quick_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_quick_root.add_child(_quick_vp)

	var canvas := _QuickBarCanvas.new()
	canvas.owner_ui = self
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_quick_vp.add_child(canvas)
	_quick_canvas = canvas

	var quad := QuadMesh.new()
	quad.size = Vector2(QUICK_W_M, QUICK_H_M)
	var mat := _make_screen_mat(_quick_vp.get_texture())

	_quick_mesh = MeshInstance3D.new()
	_quick_mesh.name = "QuickBarQuad"
	_quick_mesh.mesh = quad
	_quick_mesh.material_override = mat
	_quick_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_quick_root.add_child(_quick_mesh)


func _build_floating_menu() -> void:
	if _menu_root != null:
		return
	_menu_root = Node3D.new()
	_menu_root.name = "VrFloatingMenu"
	_menu_root.visible = false
	add_child(_menu_root)

	_menu_vp = SubViewport.new()
	_menu_vp.name = "MenuViewport"
	_menu_vp.size = Vector2i(MENU_PX_W, MENU_PX_H)
	_menu_vp.transparent_bg = true
	_menu_vp.disable_3d = true
	_menu_vp.render_target_update_mode = SubViewport.UPDATE_ONCE
	_menu_root.add_child(_menu_vp)

	var canvas := _MenuCanvas.new()
	canvas.owner_ui = self
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_menu_vp.add_child(canvas)
	_menu_canvas = canvas

	var quad := QuadMesh.new()
	quad.size = Vector2(MENU_W_M, MENU_H_M)
	var mat := _make_screen_mat(_menu_vp.get_texture())

	_menu_mesh = MeshInstance3D.new()
	_menu_mesh.name = "FloatingMenuQuad"
	_menu_mesh.mesh = quad
	_menu_mesh.material_override = mat
	_menu_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_menu_root.add_child(_menu_mesh)


func set_target_refresh_rate(hz: float) -> void:
	_target_hz = int(round(hz))
	_mark_board_dirty(true)


func set_input_mode_label(label: String) -> void:
	if label != _input_mode_label:
		_input_mode_label = label
		_mark_board_dirty(false)


func set_coach_avatar_enabled(enabled: bool) -> void:
	if enabled != _coach_avatar_enabled:
		_coach_avatar_enabled = enabled
		_mark_menu_dirty()


func set_quick_labels(spin_label: String, height_label: String) -> void:
	if spin_label != _quick_spin_label or height_label != _quick_height_label:
		_quick_spin_label = spin_label
		_quick_height_label = height_label
		_mark_quick_dirty()


func is_rail_ui_on_pos_z() -> bool:
	return _ui_on_pos_z


func update_viewer_side(head_pos: Vector3) -> void:
	if _rail_ui_root == null:
		return
	var next_on_pos_z := _ui_on_pos_z
	if not _ui_on_pos_z and head_pos.z < -SIDE_FLIP_HYSTERESIS_Z:
		next_on_pos_z = true
	elif _ui_on_pos_z and head_pos.z > SIDE_FLIP_HYSTERESIS_Z:
		next_on_pos_z = false
	if next_on_pos_z != _ui_on_pos_z:
		_ui_on_pos_z = next_on_pos_z
		if _ui_on_pos_z:
			_rail_ui_root.position = Vector3(0.0, 0.0, RAIL_UI_Z)
			_rail_ui_root.rotation_degrees = Vector3(0.0, 180.0, 0.0)
		else:
			_rail_ui_root.position = Vector3(0.0, 0.0, -RAIL_UI_Z)
			_rail_ui_root.rotation_degrees = Vector3(0.0, 0.0, 0.0)
		if _quick_hovered_idx != -1:
			_quick_hovered_idx = -1
			_mark_quick_dirty()


func is_menu_open() -> bool:
	return _menu_open


func open_menu(head_transform: Transform3D) -> void:
	_menu_open = true
	_hovered_idx = -1
	if _menu_root != null:
		var fwd := -head_transform.basis.z
		fwd.y = 0.0
		if fwd.length_squared() < 1e-5:
			fwd = Vector3(1.0, 0.0, 0.0)
		else:
			fwd = fwd.normalized()
		var pos := head_transform.origin + fwd * MENU_OPEN_DISTANCE_M
		pos.y = clampf(head_transform.origin.y - 0.04, 0.36, 1.35)
		_menu_root.global_position = pos
		var to_head := Vector3(head_transform.origin.x - pos.x, 0.0, head_transform.origin.z - pos.z)
		if to_head.length_squared() > 1e-5:
			to_head = to_head.normalized()
			var right_v := Vector3.UP.cross(to_head).normalized()
			_menu_root.basis = Basis(right_v, Vector3.UP, to_head).orthonormalized()
		_menu_root.visible = true
	_mark_menu_dirty()
	_mark_board_dirty(true)


func close_menu() -> void:
	_menu_open = false
	_hovered_idx = -1
	if _menu_root != null:
		_menu_root.visible = false
	_mark_menu_dirty()


func toggle_menu(head_transform: Transform3D) -> bool:
	if _menu_open:
		close_menu()
	else:
		open_menu(head_transform)
	return _menu_open


func _intersect_quad_ray(root_node: Node3D, width_m: float, height_m: float, ray_origin: Vector3, ray_dir: Vector3, max_dist: float) -> Dictionary:
	if root_node == null or not root_node.visible:
		return {"hit": false}
	var inv := root_node.global_transform.affine_inverse()
	var loc_o := inv * ray_origin
	var loc_d := (inv.basis * ray_dir).normalized()
	if absf(loc_d.z) < 1e-5:
		return {"hit": false}
	var t := -loc_o.z / loc_d.z
	if t <= 0.05 or t > max_dist:
		return {"hit": false}
	var loc_hit := loc_o + loc_d * t
	if absf(loc_hit.x) > width_m * 0.5 or absf(loc_hit.y) > height_m * 0.5:
		return {"hit": false}
	var u := (loc_hit.x / width_m) + 0.5
	var v := 0.5 - (loc_hit.y / height_m)
	return {
		"hit": true,
		"world_pos": root_node.global_transform * loc_hit,
		"uv": Vector2(clampf(u, 0.0, 1.0), clampf(v, 0.0, 1.0)),
		"distance": t,
	}


func intersect_menu_ray(ray_origin: Vector3, ray_dir: Vector3) -> Dictionary:
	if not _menu_open:
		return {"hit": false}
	return _intersect_quad_ray(_menu_root, MENU_W_M, MENU_H_M, ray_origin, ray_dir, 4.5)


func intersect_quick_bar_ray(ray_origin: Vector3, ray_dir: Vector3) -> Dictionary:
	return _intersect_quad_ray(_quick_root, QUICK_W_M, QUICK_H_M, ray_origin, ray_dir, 5.5)


func get_quick_bar_world_center() -> Vector3:
	if _quick_root != null and _quick_root.is_inside_tree():
		return _quick_root.global_position
	return Vector3(0.0, 0.59, RAIL_UI_Z if _ui_on_pos_z else -RAIL_UI_Z)


func get_quick_button_world_center(idx: int) -> Vector3:
	if _quick_root == null or idx < 0 or idx >= _quick_button_rects.size():
		return get_quick_bar_world_center()
	var r := _quick_button_rects[idx]
	var u := (r.position.x + r.size.x * 0.5) / float(QUICK_PX_W)
	var v := (r.position.y + r.size.y * 0.5) / float(QUICK_PX_H)
	var loc := Vector3((u - 0.5) * QUICK_W_M, (0.5 - v) * QUICK_H_M, 0.0)
	return _quick_root.global_transform * loc


func get_menu_button_world_center(idx: int) -> Vector3:
	if _menu_root == null or idx < 0 or idx >= _menu_button_rects.size():
		return _menu_root.global_position if _menu_root != null else Vector3.ZERO
	var r := _menu_button_rects[idx]
	var u := (r.position.x + r.size.x * 0.5) / float(MENU_PX_W)
	var v := (r.position.y + r.size.y * 0.5) / float(MENU_PX_H)
	var loc := Vector3((u - 0.5) * MENU_W_M, (0.5 - v) * MENU_H_M, 0.0)
	return _menu_root.global_transform * loc


func set_menu_hover_uv(uv: Vector2, is_hit: bool) -> int:
	var next_idx := -1
	if is_hit:
		var px := Vector2(uv.x * float(MENU_PX_W), uv.y * float(MENU_PX_H))
		for i in range(_menu_button_rects.size()):
			if _menu_button_rects[i].has_point(px):
				next_idx = i
				break
	if next_idx != _hovered_idx:
		_hovered_idx = next_idx
		_mark_menu_dirty()
	return _hovered_idx


func set_quick_bar_hover_uv(uv: Vector2, is_hit: bool) -> int:
	var next_idx := -1
	if is_hit:
		var px := Vector2(uv.x * float(QUICK_PX_W), uv.y * float(QUICK_PX_H))
		for i in range(_quick_button_rects.size()):
			if _quick_button_rects[i].has_point(px):
				next_idx = i
				break
	if next_idx != _quick_hovered_idx:
		_quick_hovered_idx = next_idx
		_mark_quick_dirty()
	return _quick_hovered_idx


func click_hovered_button() -> bool:
	if not _menu_open or _hovered_idx < 0 or _hovered_idx >= MENU_ITEMS.size():
		return false
	var action_id := str(MENU_ITEMS[_hovered_idx].get("id", ""))
	if action_id.is_empty():
		return false
	menu_action_requested.emit(action_id)
	return true


func click_hovered_quick_button() -> bool:
	if _quick_hovered_idx < 0 or _quick_hovered_idx >= QUICK_ITEMS.size():
		return false
	var action_id := str(QUICK_ITEMS[_quick_hovered_idx].get("id", ""))
	if action_id.is_empty():
		return false
	menu_action_requested.emit(action_id)
	return true


func update_telemetry(
	mode_label: String,
	shot_count: int,
	power_mps: float,
	is_charging: bool,
	tip_x: float,
	tip_y: float,
	elev_deg: float,
	assist_label: String,
	cloth_theme: String,
	match_line: String = ""
) -> void:
	var cloth_cn := "星牌翠绿" if cloth_theme == "green" else "乔氏湖蓝"
	var changed := (
		mode_label != _mode_label
		or shot_count != _shot_count
		or absf(power_mps - _power_mps) > 0.08
		or is_charging != _is_charging
		or absf(tip_x - _tip_x) > 0.02
		or absf(tip_y - _tip_y) > 0.02
		or absf(elev_deg - _elev_deg) > 0.8
		or assist_label != _assist_label
		or cloth_cn != _cloth_label
		or match_line != _match_line
	)
	if not changed:
		return
	_mode_label = mode_label
	_shot_count = shot_count
	_power_mps = power_mps
	_is_charging = is_charging
	_tip_x = tip_x
	_tip_y = tip_y
	_elev_deg = elev_deg
	_assist_label = assist_label
	_cloth_label = cloth_cn
	_match_line = match_line
	_mark_board_dirty(false)


func show_banner(text: String, col: Color = Color(0.45, 0.92, 1.0), duration: float = 2.6) -> void:
	_banner_text = text
	_banner_color = col
	_banner_timer = maxf(0.5, duration)
	_mark_board_dirty(true)


func show_callout(callout: Dictionary, streak: int, hot_tier: int) -> void:
	if callout.is_empty():
		_callout_title = ""
		_callout_sub = ""
		_hot_tier = 0
		_streak_count = 0
		_mark_board_dirty(true)
		return
	_streak_count = streak
	_hot_tier = hot_tier
	var is_scratch := bool(callout.get("is_scratch", false))
	var title := str(callout.get("title", ""))
	var pts := int(callout.get("awarded_points", callout.get("points", 0)))
	if is_scratch:
		_callout_title = "◆ " + (title if not title.is_empty() else "母球摔袋")
		_callout_sub = "连杆中断"
		_callout_color = Color(1.0, 0.36, 0.32)
	else:
		var hot_lbl := ShotCalloutHud.get_hot_tier_label(hot_tier, streak)
		_callout_title = "★ %s  +%d" % [title, pts]
		_callout_sub = hot_lbl if not hot_lbl.is_empty() else ("连进 %d 球" % streak)
		_callout_color = ShotCalloutHud.get_hot_tier_color(hot_tier)
	_callout_timer = 4.0
	_mark_board_dirty(true)


func tick(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	_fps_accum_t += dt
	_board_redraw_accum += dt

	if _fps_accum_t >= BOARD_REDRAW_INTERVAL:
		_fps_accum_t = 0.0
		var fps_now := int(Engine.get_frames_per_second())
		if fps_now != _live_fps:
			_live_fps = fps_now
			_mark_board_dirty(false)

	if _banner_timer > 0.0:
		_banner_timer -= dt
		if _banner_timer <= 0.0:
			_banner_text = ""
			_mark_board_dirty(false)

	if _callout_timer > 0.0:
		_callout_timer -= dt
		if _callout_timer <= 0.0:
			_callout_title = ""
			_callout_sub = ""
			_mark_board_dirty(false)

	# Throttle Scoreboard SubViewport redraws to max 2Hz (0.5s), bypassing immediately
	# on shot callouts, banners, or menu opens so GPU fill stays razor low at 90Hz.
	if _board_dirty and _board_canvas != null and _board_vp != null:
		if _board_urgent_dirty or _board_redraw_accum >= BOARD_REDRAW_INTERVAL:
			_board_dirty = false
			_board_urgent_dirty = false
			_board_redraw_accum = 0.0
			board_redraw_count += 1
			_board_canvas.queue_redraw()
			_board_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	if _quick_dirty and _quick_canvas != null and _quick_vp != null:
		_quick_dirty = false
		_quick_canvas.queue_redraw()
		_quick_vp.render_target_update_mode = SubViewport.UPDATE_ONCE

	if _menu_dirty and _menu_canvas != null and _menu_vp != null:
		_menu_dirty = false
		_menu_canvas.queue_redraw()
		_menu_vp.render_target_update_mode = SubViewport.UPDATE_ONCE


func _mark_board_dirty(urgent: bool = false) -> void:
	_board_dirty = true
	if urgent:
		_board_urgent_dirty = true


func _mark_quick_dirty() -> void:
	_quick_dirty = true


func _mark_menu_dirty() -> void:
	_menu_dirty = true


func get_controls_hint_text() -> String:
	if _input_mode_label == "单左手柄":
		return CONTROLS_HINT_LEFT
	if _input_mode_label == "单右手柄":
		return CONTROLS_HINT_RIGHT
	return CONTROLS_HINT_DUAL


static func get_all_static_ui_strings() -> Array[String]:
	var out: Array[String] = [
		"中式八球 VR · 90Hz",
		"裸手追踪",
		"手+柄混用",
		"单左手柄",
		"单右手柄",
		"手柄模式",
		"自由练球",
		"AI 实战对局",
		"单球学院挑战",
		"星牌翠绿",
		"乔氏湖蓝",
		"出杆力度",
		"蓄力推杆中",
		"击球点",
		"中心",
		"中杆",
		"高杆",
		"低杆",
		"左塞",
		"右塞",
		"标准",
		"低姿",
		"高视",
		"标准视角 (+0.56m)",
		"贴杆低姿 (+0.40m)",
		"高视观察 (+0.80m)",
		"杆尾抬角",
		"辅助线",
		"高清稳像 90Hz 模式 · 右摇杆瞄准 · 按住右扳机后拉松手出杆 · A键瞬移站位 · B键菜单",
		"中式八球 VR · 控制菜单",
		"3D陪练：关闭（流畅90Hz）",
		"3D陪练：开启",
		CONTROLS_HINT_RIGHT,
		CONTROLS_HINT_LEFT,
		CONTROLS_HINT_DUAL,
		"母球摔袋",
		"连杆中断",
		"★ 空心入袋",
		"◆ 手感升温 · 2连杆",
		"★ 手感火热 · 火球模式",
		"★ 蓝焰无双 · 无人能挡",
		"获得自由球！射线选位，按扳机确认摆放",
	]
	for item in MENU_ITEMS:
		out.append(str(item.get("label", "")))
	for q_item in QUICK_ITEMS:
		out.append(str(q_item.get("label", "")))
	return out


func _describe_tip_cn() -> String:
	var parts: Array[String] = []
	if _tip_y > 0.12:
		parts.append("高杆")
	elif _tip_y < -0.12:
		parts.append("低杆")
	if _tip_x < -0.12:
		parts.append("左塞")
	elif _tip_x > 0.12:
		parts.append("右塞")
	if parts.is_empty():
		return "中心"
	return " · ".join(parts)


func _get_input_badge_color() -> Color:
	if _input_mode_label == "单左手柄" or _input_mode_label == "单右手柄":
		return Color(0.45, 0.90, 1.0)
	if _input_mode_label == "裸手追踪":
		return Color(0.30, 0.98, 0.82)
	if _input_mode_label == "手+柄混用":
		return Color(1.0, 0.82, 0.28)
	return Color(0.76, 0.86, 0.96)


func _draw_scoreboard(c: Control) -> void:
	var font := _ui_font if _ui_font != null else UiFont.get_font()
	var w := float(BOARD_PX_W)
	var h := float(BOARD_PX_H)

	# Dark-glass stadium card background (1152x384 razor-sharp layout).
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.08, 0.12, 0.90)
	bg.border_color = Color(0.28, 0.86, 0.96, 0.74) if _hot_tier < 2 else ShotCalloutHud.get_hot_tier_color(_hot_tier)
	bg.set_border_width_all(4)
	bg.set_corner_radius_all(24)
	c.draw_style_box(bg, Rect2(4.5, 4.5, w - 9.0, h - 9.0))

	# Top header bar (y = 15..72).
	c.draw_rect(Rect2(15.0, 15.0, w - 30.0, 57.0), Color(0.09, 0.14, 0.20, 0.92))
	c.draw_string(font, Vector2(30.0, 54.0), "中式八球 VR · %dHz" % _target_hz, HORIZONTAL_ALIGNMENT_LEFT, 318.0, 27, Color(0.96, 0.98, 1.0))

	var badge_col := _get_input_badge_color()
	var badge_box := StyleBoxFlat.new()
	badge_box.bg_color = Color(badge_col.r * 0.22, badge_col.g * 0.22, badge_col.b * 0.22, 0.94)
	badge_box.border_color = badge_col
	badge_box.set_border_width_all(3)
	badge_box.set_corner_radius_all(14)
	c.draw_style_box(badge_box, Rect2(354.0, 22.5, 144.0, 42.0))
	c.draw_string(font, Vector2(354.0, 52.5), _input_mode_label, HORIZONTAL_ALIGNMENT_CENTER, 144.0, 21, badge_col)

	c.draw_string(font, Vector2(513.0, 52.5), "◆ %s · %s" % [_mode_label, _cloth_label], HORIZONTAL_ALIGNMENT_LEFT, 336.0, 22, Color(0.55, 0.92, 0.82))
	var fps_col := Color(0.32, 0.98, 0.62) if _live_fps >= 68 else Color(1.0, 0.78, 0.28)
	c.draw_string(font, Vector2(w - 285.0, 52.5), "FPS: %d  出杆: %d" % [_live_fps, _shot_count], HORIZONTAL_ALIGNMENT_RIGHT, 258.0, 22, fps_col)

	# Left section: Cue-ball tip diagram (y = 81..315).
	var pad_center := Vector2(126.0, 177.0)
	var pad_r := 66.0
	c.draw_circle(pad_center, pad_r + 4.5, Color(0.14, 0.20, 0.26, 0.95))
	c.draw_circle(pad_center, pad_r, Color(0.95, 0.94, 0.90, 1.0))
	c.draw_line(pad_center + Vector2(-pad_r, 0.0), pad_center + Vector2(pad_r, 0.0), Color(0.30, 0.36, 0.42, 0.38), 2.2)
	c.draw_line(pad_center + Vector2(0.0, -pad_r), pad_center + Vector2(0.0, pad_r), Color(0.30, 0.36, 0.42, 0.38), 2.2)
	c.draw_arc(pad_center, pad_r * 0.80, 0.0, TAU, 48, Color(0.88, 0.24, 0.24, 0.72), 2.6, true)
	var dot_pos := pad_center + Vector2(_tip_x * pad_r, -_tip_y * pad_r)
	c.draw_circle(dot_pos, 9.8, Color(0.96, 0.20, 0.22, 0.98))
	c.draw_arc(dot_pos, 9.8, 0.0, TAU, 24, Color(1.0, 1.0, 1.0, 0.95), 2.4, true)
	c.draw_string(font, Vector2(21.0, 276.0), "击球点: %s" % _describe_tip_cn(), HORIZONTAL_ALIGNMENT_CENTER, 210.0, 21, Color(0.86, 0.92, 0.98))
	c.draw_string(font, Vector2(21.0, 307.5), "杆尾抬角 %.0f°" % _elev_deg, HORIZONTAL_ALIGNMENT_CENTER, 210.0, 19, Color(0.66, 0.78, 0.88))

	# Center-right section: Shot Power Gauge & Turn/Callout info (y = 81..315).
	var rx := 258.0
	var rw := w - rx - 33.0
	var pwr_title := "蓄力推杆中" if _is_charging else "出杆力度"
	var pwr_ratio := clampf((_power_mps - 0.5) / 10.0, 0.0, 1.0)
	var pwr_col := VrCueController.compute_power_bar_color(pwr_ratio)
	c.draw_string(font, Vector2(rx, 115.5), "%s  %.1f m/s" % [pwr_title, _power_mps], HORIZONTAL_ALIGNMENT_LEFT, 405.0, 27, pwr_col)
	c.draw_string(font, Vector2(rx + rw - 360.0, 114.0), "辅助线: %s" % _assist_label, HORIZONTAL_ALIGNMENT_RIGHT, 360.0, 22, Color(0.72, 0.86, 0.96))

	c.draw_rect(Rect2(rx, 130.5, rw, 27.0), Color(0.12, 0.17, 0.24, 0.95))
	c.draw_rect(Rect2(rx + 3.0, 133.5, maxf(7.5, (rw - 6.0) * pwr_ratio), 21.0), pwr_col)

	var ban_y := 171.0
	var ban_h := 138.0
	if not _match_line.is_empty():
		c.draw_rect(Rect2(rx, 168.0, rw, 45.0), Color(0.11, 0.16, 0.22, 0.88))
		c.draw_string(font, Vector2(rx + 18.0, 199.5), _match_line, HORIZONTAL_ALIGNMENT_LEFT, rw - 36.0, 22, Color(0.98, 0.88, 0.45))
		ban_y = 222.0
		ban_h = 87.0

	if not _callout_title.is_empty():
		var cbox := StyleBoxFlat.new()
		cbox.bg_color = Color(_callout_color.r * 0.22, _callout_color.g * 0.22, _callout_color.b * 0.22, 0.92)
		cbox.border_color = _callout_color
		cbox.set_border_width_all(3)
		cbox.set_corner_radius_all(15)
		c.draw_style_box(cbox, Rect2(rx, ban_y, rw, ban_h))
		c.draw_string(font, Vector2(rx + 24.0, ban_y + ban_h * 0.45), _callout_title, HORIZONTAL_ALIGNMENT_LEFT, rw - 48.0, 34 if ban_h > 105.0 else 27, _callout_color)
		if not _callout_sub.is_empty():
			c.draw_string(font, Vector2(rx + 24.0, ban_y + ban_h * 0.82), _callout_sub, HORIZONTAL_ALIGNMENT_LEFT, rw - 48.0, 22, Color(0.96, 0.98, 1.0))
	elif not _banner_text.is_empty():
		var bbox := StyleBoxFlat.new()
		bbox.bg_color = Color(0.08, 0.13, 0.19, 0.86)
		bbox.border_color = Color(_banner_color.r, _banner_color.g, _banner_color.b, 0.72)
		bbox.set_border_width_all(3)
		bbox.set_corner_radius_all(15)
		c.draw_style_box(bbox, Rect2(rx, ban_y + 9.0, rw, ban_h - 18.0))
		c.draw_string(font, Vector2(rx + 21.0, ban_y + ban_h * 0.56), _banner_text, HORIZONTAL_ALIGNMENT_LEFT, rw - 42.0, 22, _banner_color)

	# ALWAYS-VISIBLE Frame-1 bottom Chinese control guide footer strip (y = 321..369).
	c.draw_rect(Rect2(15.0, 321.0, w - 30.0, 48.0), Color(0.08, 0.15, 0.22, 0.95))
	c.draw_line(Vector2(15.0, 321.0), Vector2(w - 15.0, 321.0), Color(0.32, 0.88, 0.98, 0.55), 2.2)
	c.draw_string(font, Vector2(15.0, 354.0), get_controls_hint_text(), HORIZONTAL_ALIGNMENT_CENTER, w - 30.0, 22, Color(0.90, 0.96, 1.0))


func _draw_quick_bar(c: Control) -> void:
	var font := _ui_font if _ui_font != null else UiFont.get_font()
	var w := float(QUICK_PX_W)
	var h := float(QUICK_PX_H)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.08, 0.12, 0.90)
	bg.border_color = Color(0.32, 0.86, 0.96, 0.65)
	bg.set_border_width_all(3)
	bg.set_corner_radius_all(18)
	c.draw_style_box(bg, Rect2(3.0, 3.0, w - 6.0, h - 6.0))

	for i in range(QUICK_ITEMS.size()):
		var item: Dictionary = QUICK_ITEMS[i]
		var rect: Rect2 = _quick_button_rects[i]
		var accent: Color = item.get("accent", Color(0.45, 0.88, 1.0))
		var hovered := (i == _quick_hovered_idx)
		var aid := str(item.get("id", ""))
		var label := str(item.get("label", ""))
		if aid == "quick_cycle_spin":
			label = _quick_spin_label
		elif aid == "quick_cycle_height":
			label = _quick_height_label

		var btn := StyleBoxFlat.new()
		btn.bg_color = Color(accent.r * 0.34, accent.g * 0.34, accent.b * 0.34, 0.98) if hovered else Color(0.11, 0.16, 0.23, 0.92)
		btn.border_color = accent if hovered else Color(accent.r, accent.g, accent.b, 0.56)
		btn.set_border_width_all(4 if hovered else 3)
		btn.set_corner_radius_all(16)
		c.draw_style_box(btn, rect)

		var txt_col := Color(1.0, 1.0, 1.0) if hovered else Color(0.92, 0.96, 1.0)
		var disp := ("▶ " + label) if hovered else label
		var fsize := 20 if disp.length() >= 6 else (22 if disp.length() >= 5 else 28)
		c.draw_string(
			font,
			Vector2(rect.position.x, rect.position.y + rect.size.y * 0.64),
			disp,
			HORIZONTAL_ALIGNMENT_CENTER,
			rect.size.x,
			fsize,
			txt_col
		)


func _draw_menu(c: Control) -> void:
	var font := _ui_font if _ui_font != null else UiFont.get_font()
	var w := float(MENU_PX_W)
	var h := float(MENU_PX_H)

	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.08, 0.12, 0.95)
	bg.border_color = Color(0.32, 0.88, 0.98, 0.88)
	bg.set_border_width_all(4)
	bg.set_corner_radius_all(28)
	c.draw_style_box(bg, Rect2(5.0, 5.0, w - 10.0, h - 10.0))

	c.draw_string(font, Vector2(0.0, 58.0), "★ 中式八球 VR · 控制菜单", HORIZONTAL_ALIGNMENT_CENTER, w, 33, Color(0.98, 0.94, 0.78))
	c.draw_line(Vector2(40.0, 74.0), Vector2(w - 40.0, 74.0), Color(0.32, 0.82, 0.92, 0.45), 2.0)

	for i in range(MENU_ITEMS.size()):
		var item: Dictionary = MENU_ITEMS[i]
		var rect: Rect2 = _menu_button_rects[i]
		var accent: Color = item.get("accent", Color(0.45, 0.88, 1.0))
		var hovered := (i == _hovered_idx)
		var aid := str(item.get("id", ""))
		var label := str(item.get("label", ""))
		if aid == "toggle_coach":
			label = "3D陪练：开启" if _coach_avatar_enabled else "3D陪练：关闭（流畅90Hz）"

		var btn := StyleBoxFlat.new()
		btn.bg_color = Color(accent.r * 0.28, accent.g * 0.28, accent.b * 0.28, 0.96) if hovered else Color(0.10, 0.15, 0.22, 0.92)
		btn.border_color = accent if hovered else Color(accent.r, accent.g, accent.b, 0.48)
		btn.set_border_width_all(4 if hovered else 3)
		btn.set_corner_radius_all(14)
		c.draw_style_box(btn, rect)

		var prefix := "▶ " if hovered else "◆ "
		var txt_col := Color(1.0, 1.0, 1.0) if hovered else Color(0.90, 0.94, 0.98)
		c.draw_string(
			font,
			Vector2(rect.position.x + 24.0, rect.position.y + 41.0),
			prefix + label,
			HORIZONTAL_ALIGNMENT_LEFT,
			rect.size.x - 48.0,
			26,
			txt_col
		)

	c.draw_rect(Rect2(24.0, h - 58.0, w - 48.0, 42.0), Color(0.08, 0.13, 0.19, 0.92))
	c.draw_string(font, Vector2(24.0, h - 30.0), get_controls_hint_text(), HORIZONTAL_ALIGNMENT_CENTER, w - 48.0, 18, Color(0.84, 0.94, 1.0))
