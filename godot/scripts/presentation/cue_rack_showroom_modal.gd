class_name CueRackShowroomModal
extends CanvasLayer

## AAA Interactive 3D Cue Rack Showroom & Macro Inspector ("3D 球杆架陈列室").
## Full-screen SubViewport 3D studio with a luxury solid-wood cue rack displaying all 4
## physical cues simultaneously, real-time 3D leather tip swapping, unprojected 3D cue
## nameplates, direct 3D cue tap-to-select & tap-again-to-inspect, and a dedicated
## 360-degree macro inspection mode with 4 detail camera presets (tip / shaft / joint / full).
##
## Strictly adheres to Mobile Vulkan 60 FPS redlines:
## - Isolated own_world_3d SubViewport with UPDATE_DISABLED whenever closed.
## - Zero shadow-casting Light3D, zero GPUParticles3D, 100% SHADOW_CASTING_SETTING_OFF.
## - Large mobile-first typography (body >= 15px, chips >= 14px, titles 22-26px, CTAs 17-20px).
## - Strictly zero Emoji; 100% NotoSansSC zero-tofu compliance.

signal loadout_confirmed(cue_id: String, tip_id: String)
signal closed()

const TABLE_TEX_DIR := "res://assets/textures/table/"
const EQUIP_TEX_DIR := "res://assets/textures/equipment/"

const INSPECT_PARTS: Array[String] = ["tip", "shaft", "joint", "full"]
const INSPECT_ZOOM_MIN := 0.55
const INSPECT_ZOOM_MAX := 1.90
const INSPECT_PITCH_LIMIT := 0.72

const SLOT_XS: Array[float] = [-0.45, -0.15, 0.15, 0.45]
const CUE_TOTAL_LENGTH := 1.482
const CUE_HALF_LENGTH := 0.741
const RACK_CUE_CENTER_Y := 0.870
const INSPECT_CENTER := Vector3(0.0, 0.96, 0.30)

const CUE_SHORT_NAMES := {
	"maple_classic": "经典枫木",
	"ash_snooker": "白蜡小头",
	"carbon_ld": "碳纤低偏",
	"heavy_power": "紫檀重杆",
}

const CUE_WEIGHT_TEXT := {
	"maple_classic": "19oz",
	"ash_snooker": "17.5oz",
	"carbon_ld": "19oz",
	"heavy_power": "21oz",
}

const CUE_TRAIT_TEXT := {
	"maple_classic": "标准让点",
	"ash_snooker": "细尖灵动",
	"carbon_ld": "极低让点",
	"heavy_power": "重杆炸堆",
}

const CUE_SHAFT_NOTES := {
	"maple_classic": "硬岩枫木原木前节 · 让点系数 0.065 · 温润扎实均衡反馈",
	"ash_snooker": "精选白蜡箭羽前节 · 让点系数 0.052 · 10.6mm 细前节避障更从容",
	"carbon_ld": "3K 斜纹碳纤前节 · 让点系数 0.028 · 强侧塞极低偏移干脆利落",
	"heavy_power": "深度烤枫加强前节 · 让点系数 0.074 · 强传力稳重穿透力极强",
}

const CUE_JOINT_NOTES := {
	"maple_classic": "四尖松石手工插角 · 黄铜中轮接牙 · 经典 19oz 平衡重心",
	"ash_snooker": "黑檀四面尖拼接工艺 · 复古黄铜接牙 · 17.5oz 轻巧灵动重心",
	"carbon_ld": "3K 碳纤赛博银尖 · 电光青科技双环 · 金属精工快速接牙",
	"heavy_power": "紫檀暗金云纹浮雕 · 重型鎏金接牙 · 21oz 沉稳冲球配重",
}

const TIP_SHORT_LABELS := {
	"tip_soft": "软 S · 咬球",
	"tip_medium": "中 M · 均衡",
	"tip_hard": "硬 H · 爆发",
}

const TIP_COMPACT_LABELS := {
	"tip_soft": "软 S",
	"tip_medium": "中 M",
	"tip_hard": "硬 H",
}

const PART_LABELS := {
	"tip": "皮头与先角",
	"shaft": "前节材质",
	"joint": "中轮接牙",
	"full": "全杆握把",
}

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------
var _cue_id: String = EquipmentCatalog.DEFAULT_CUE_ID
var _tip_id: String = EquipmentCatalog.DEFAULT_TIP_ID
var _browse_cue_id: String = EquipmentCatalog.DEFAULT_CUE_ID
var _locked: bool = false
var _lock_reason: String = ""
var _context_label: String = ""

var _inspect_mode: bool = false
var _inspect_part: String = "tip"
var _inspect_zoom: float = 1.0
var _target_zoom: float = 1.0
var _inspect_yaw: float = 0.0
var _inspect_pitch: float = 0.0
var _inspect_vel_yaw: float = 0.0
var _inspect_vel_pitch: float = 0.0
var _inspect_blend: float = 0.0

var _rack_spin_angle: float = 0.0
var _cam_pos_cur: Vector3 = Vector3(0.42, 0.90, 3.02)
var _cam_target_cur: Vector3 = Vector3(0.42, 0.86, 0.0)
var _cam_fov_cur: float = 35.0
var _cam_initialized: bool = false

# Touch & pointer state for direct 3D stage interaction
var _active_touches: Dictionary = {}
var _mouse_dragging: bool = false
var _pointer_down_pos: Vector2 = Vector2.ZERO
var _pointer_drag_dist: float = 0.0
var _prev_pinch_dist: float = 0.0
var _last_drag_pos: Vector2 = Vector2.ZERO

# ---------------------------------------------------------------------------
# 3D Scene Nodes
# ---------------------------------------------------------------------------
var _root: Control = null
var _vp_container: SubViewportContainer = null
var _sub_vp: SubViewport = null
var _world_root: Node3D = null
var _camera: Camera3D = null
var _macro_fill_light: OmniLight3D = null
var _rack_group: Node3D = null

var _cue_slots: Dictionary = {}          # cue_id -> {root, pivot, tip_mat, chalk_mat, halo_mat, slot_idx, focus_t}
var _tex_cache: Dictionary = {}

# ---------------------------------------------------------------------------
# 2D HUD Nodes
# ---------------------------------------------------------------------------
var _stage_input_layer: Control = null
var _nameplates_layer: Control = null
var _nameplate_cards: Dictionary = {}    # cue_id -> {panel, accent_bar, name_lbl, spec_lbl, badge_lbl}
var _rack_hint_pill: PanelContainer = null

# Overview Right Drawer
var _drawer_panel: PanelContainer = null
var _drawer_context_lbl: Label = null
var _drawer_lock_banner: PanelContainer = null
var _drawer_lock_lbl: Label = null
var _drawer_cue_name_lbl: Label = null
var _drawer_weight_chip: Label = null
var _drawer_diam_chip: Label = null
var _drawer_trait_chip: Label = null
var _drawer_feel_lbl: Label = null
var _stat_low_deflect: Dictionary = {}
var _stat_power: Dictionary = {}
var _stat_finesse: Dictionary = {}
var _drawer_tip_radius_lbl: Label = null
var _drawer_tip_btns: Dictionary = {}    # tip_id -> Button
var _drawer_tip_desc_lbl: Label = null
var _drawer_inspect_btn: Button = null
var _drawer_confirm_btn: Button = null

# Inspect Mode HUD
var _inspect_hud: Control = null
var _inspect_cue_name_lbl: Label = null
var _inspect_part_badge_lbl: Label = null
var _inspect_detail_lbl: Label = null
var _inspect_lock_chip: PanelContainer = null
var _inspect_zoom_lbl: Label = null
var _inspect_part_btns: Dictionary = {}  # part_id -> Button
var _inspect_tip_btns: Dictionary = {}   # tip_id -> Button
var _inspect_confirm_btn: Button = null


func _init() -> void:
	layer = 35
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	_build_root_and_viewport()
	_build_3d_studio()
	_build_overview_hud()
	_build_inspect_hud()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	_on_viewport_resized()
	_refresh_all_ui()
	_apply_tip_materials_to_all_cues(_tip_id)
	_update_rack_halo_materials()
	# Start closed with SubViewport rendering strictly disabled (zero gameplay overhead).
	_root.visible = false
	_sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED


# ---------------------------------------------------------------------------
# Public API Contract
# ---------------------------------------------------------------------------
func open_showroom(
	cue_id: String,
	tip_id: String,
	locked: bool = false,
	lock_reason: String = "",
	context_label: String = ""
) -> void:
	if _root == null:
		return
	var valid_cue := cue_id if EquipmentCatalog.is_valid_cue_id(cue_id) else EquipmentCatalog.DEFAULT_CUE_ID
	var valid_tip := tip_id if EquipmentCatalog.is_valid_tip_id(tip_id) else EquipmentCatalog.DEFAULT_TIP_ID
	_cue_id = valid_cue
	_browse_cue_id = valid_cue
	_tip_id = valid_tip
	_locked = locked
	_lock_reason = lock_reason.strip_edges()
	_context_label = context_label.strip_edges()

	_inspect_mode = false
	_inspect_part = "tip"
	_inspect_zoom = 1.0
	_target_zoom = 1.0
	_inspect_yaw = 0.0
	_inspect_pitch = 0.0
	_inspect_vel_yaw = 0.0
	_inspect_vel_pitch = 0.0
	_inspect_blend = 0.0
	_rack_spin_angle = 0.0
	_cam_initialized = false
	_active_touches.clear()
	_mouse_dragging = false

	_apply_tip_materials_to_all_cues(_tip_id)
	_update_rack_halo_materials()
	_root.visible = true
	_sub_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_on_viewport_resized()
	_refresh_all_ui()
	_snap_scene_to_current_state()


func close_showroom() -> void:
	if _root == null:
		return
	var was_open := _root.visible
	_root.visible = false
	if _sub_vp != null:
		_sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_active_touches.clear()
	_mouse_dragging = false
	if was_open:
		closed.emit()


func is_open() -> bool:
	return _root != null and _root.visible


func get_selected_loadout() -> Dictionary:
	return {
		"cue_id": _cue_id,
		"tip_id": _tip_id,
	}


func select_cue(cue_id: String) -> void:
	if not EquipmentCatalog.is_valid_cue_id(cue_id):
		return
	_browse_cue_id = cue_id
	if not _locked:
		_cue_id = cue_id
	_rack_spin_angle = 0.0
	_update_rack_halo_materials()
	_refresh_all_ui()


func select_tip(tip_id: String) -> void:
	if not EquipmentCatalog.is_valid_tip_id(tip_id):
		return
	if _locked:
		return
	_tip_id = tip_id
	_apply_tip_materials_to_all_cues(_tip_id)
	_refresh_all_ui()


func set_inspect_mode(inspect: bool, part_id: String = "tip") -> void:
	_inspect_mode = inspect
	if part_id in INSPECT_PARTS:
		_inspect_part = part_id
	elif _inspect_part not in INSPECT_PARTS:
		_inspect_part = "tip"
	if _inspect_mode:
		_target_zoom = 1.0
		_inspect_zoom = 1.0
		_inspect_yaw = 0.0
		_inspect_pitch = 0.0
		_inspect_vel_yaw = 0.0
		_inspect_vel_pitch = 0.0
	_refresh_all_ui()


func is_inspect_mode() -> bool:
	return _inspect_mode


func get_inspect_part() -> String:
	return _inspect_part


func set_inspect_zoom(zoom: float) -> void:
	var clamped := clampf(zoom if is_finite(zoom) else 1.0, INSPECT_ZOOM_MIN, INSPECT_ZOOM_MAX)
	_target_zoom = clamped
	_inspect_zoom = clamped
	_refresh_inspect_zoom_label()


func get_inspect_zoom() -> float:
	return _inspect_zoom


func rotate_inspect(delta_yaw: float, delta_pitch: float) -> void:
	if is_finite(delta_yaw):
		_inspect_yaw = wrapf(_inspect_yaw + delta_yaw, -PI, PI)
	if is_finite(delta_pitch):
		_inspect_pitch = clampf(_inspect_pitch + delta_pitch, -INSPECT_PITCH_LIMIT, INSPECT_PITCH_LIMIT)


func force_settle_camera_for_capture() -> void:
	## Immediately snaps camera, cues, and 3D nameplates to their steady-state poses.
	## Used by automated visual audit & deterministic screenshot capture.
	_snap_scene_to_current_state()
	_update_3d_nameplate_positions()


static func get_all_static_ui_strings() -> Array[String]:
	var out: Array[String] = [
		"3D CUE RACK // 球杆架",
		"返回",
		"本场已锁定配杆 · 可 360° 自由鉴赏",
		"点击球杆切换 · 再点当前杆放大特写",
		"单指点击球杆切换 · 再点当前杆进入 360° 微距特写",
		"低偏移",
		"传力爆发",
		"控球细腻",
		"皮头硬度 · 实时换装",
		"最大打点",
		"放大看细节",
		"确认装杆",
		"完成鉴赏",
		"已锁定",
		"当前装杆",
		"预览中",
		"返回球杆架",
		"上一支",
		"下一支",
		"重置",
		"全长 1482mm · 单指滑动 360° 翻转 · 双指捏合缩放",
		"球头 · 最大打点半径 · 弹性系数",
	]
	for k in CUE_SHORT_NAMES.keys():
		out.append(str(CUE_SHORT_NAMES[k]))
	for k in CUE_WEIGHT_TEXT.keys():
		out.append(str(CUE_WEIGHT_TEXT[k]))
	for k in CUE_TRAIT_TEXT.keys():
		out.append(str(CUE_TRAIT_TEXT[k]))
	for k in CUE_SHAFT_NOTES.keys():
		out.append(str(CUE_SHAFT_NOTES[k]))
	for k in CUE_JOINT_NOTES.keys():
		out.append(str(CUE_JOINT_NOTES[k]))
	for k in TIP_SHORT_LABELS.keys():
		out.append(str(TIP_SHORT_LABELS[k]))
	for k in TIP_COMPACT_LABELS.keys():
		out.append(str(TIP_COMPACT_LABELS[k]))
	for k in PART_LABELS.keys():
		out.append(str(PART_LABELS[k]))
	out.append_array(EquipmentCatalog.get_all_ui_strings())
	return out


# ---------------------------------------------------------------------------
# Frame Update & Animation
# ---------------------------------------------------------------------------
func _process(delta: float) -> void:
	if _root == null or not _root.visible:
		return
	var dt := clampf(delta, 0.0, 0.05)

	# Smooth blend between Rack Overview (0.0) and Inspect Detail (1.0).
	var target_blend := 1.0 if _inspect_mode else 0.0
	_inspect_blend = lerpf(_inspect_blend, target_blend, clampf(dt * 8.5, 0.0, 1.0))
	if absf(_inspect_blend - target_blend) < 0.002:
		_inspect_blend = target_blend

	# Smooth inspect zoom & rotational inertia.
	_inspect_zoom = lerpf(_inspect_zoom, _target_zoom, clampf(dt * 12.0, 0.0, 1.0))
	if not _mouse_dragging and _active_touches.is_empty():
		if absf(_inspect_vel_yaw) > 0.0005 or absf(_inspect_vel_pitch) > 0.0005:
			rotate_inspect(_inspect_vel_yaw * dt, _inspect_vel_pitch * dt)
			var damp := exp(-7.5 * dt)
			_inspect_vel_yaw *= damp
			_inspect_vel_pitch *= damp
		else:
			_inspect_vel_yaw = 0.0
			_inspect_vel_pitch = 0.0

	# Continuous gentle showcase turntable spin for the selected cue on the rack.
	if _inspect_blend < 0.95:
		_rack_spin_angle = wrapf(_rack_spin_angle + dt * 0.58, -PI, PI)

	_update_3d_scene_transforms(dt)
	_update_camera_transform(dt)
	_update_3d_nameplate_positions()


func _unhandled_input(event: InputEvent) -> void:
	if not is_open():
		return
	if event is InputEventKey and event.pressed and not event.echo:
		var kev := event as InputEventKey
		if kev.keycode == KEY_ESCAPE:
			if _inspect_mode:
				set_inspect_mode(false)
			else:
				close_showroom()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# 1. Root & Isolated SubViewport Setup
# ---------------------------------------------------------------------------
func _build_root_and_viewport() -> void:
	_root = Control.new()
	_root.name = "CueRackShowroomRoot"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	# Solid dark backdrop behind SubViewport as safety fallback.
	var bg := ColorRect.new()
	bg.name = "BackdropFill"
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(0.035, 0.042, 0.058, 1.0)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(bg)

	_vp_container = SubViewportContainer.new()
	_vp_container.name = "ShowroomViewportContainer"
	_vp_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vp_container.stretch = true
	_vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_vp_container)

	_sub_vp = SubViewport.new()
	_sub_vp.name = "ShowroomSubViewport"
	_sub_vp.own_world_3d = true
	_sub_vp.transparent_bg = false
	_sub_vp.msaa_3d = Viewport.MSAA_2X
	_sub_vp.use_debanding = true
	_sub_vp.gui_disable_input = true
	_sub_vp.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_vp_container.add_child(_sub_vp)

	# Interactive 3D touch/mouse capture layer (sits under buttons & drawer).
	_stage_input_layer = Control.new()
	_stage_input_layer.name = "StageGestureLayer"
	_stage_input_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_stage_input_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	_stage_input_layer.gui_input.connect(_on_stage_gui_input)
	_root.add_child(_stage_input_layer)

	# Unprojected 3D cue nameplates layer (overview mode).
	_nameplates_layer = Control.new()
	_nameplates_layer.name = "CueNameplatesLayer"
	_nameplates_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_nameplates_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_nameplates_layer)


# ---------------------------------------------------------------------------
# 2. 3D Luxury Billiard Showroom Studio & High-Precision Cues
# ---------------------------------------------------------------------------
func _build_3d_studio() -> void:
	_world_root = Node3D.new()
	_world_root.name = "ShowroomStudioWorld"
	_sub_vp.add_child(_world_root)

	# Studio WorldEnvironment with bright softbox procedural sky for brass & lacquer reflections.
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.042, 0.048, 0.068)
	var sky := Sky.new()
	var sky_mat := ProceduralSkyMaterial.new()
	sky_mat.sky_top_color = Color(0.36, 0.42, 0.54)
	sky_mat.sky_horizon_color = Color(0.28, 0.30, 0.36)
	sky_mat.ground_horizon_color = Color(0.14, 0.14, 0.17)
	sky_mat.ground_bottom_color = Color(0.06, 0.07, 0.09)
	sky_mat.sky_curve = 0.28
	sky_mat.sun_angle_max = 32.0
	sky.sky_material = sky_mat
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	env.ambient_light_sky_contribution = 0.52
	env.ambient_light_energy = 0.52
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.04
	env.glow_enabled = true
	env.glow_intensity = 0.28
	env.glow_bloom = 0.08
	env.glow_hdr_threshold = 1.95

	var world_env := WorldEnvironment.new()
	world_env.name = "StudioEnvironment"
	world_env.environment = env
	_world_root.add_child(world_env)

	# Studio 3-Point + Macro Lighting (STRICTLY zero shadow_enabled lights!).
	var key_light := DirectionalLight3D.new()
	key_light.name = "StudioKeyLight"
	key_light.light_color = Color(1.0, 0.96, 0.90)
	key_light.light_energy = 1.24
	key_light.shadow_enabled = false
	key_light.rotation_degrees = Vector3(-30.0, 34.0, 0.0)
	_world_root.add_child(key_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.name = "StudioCyanRimLight"
	rim_light.light_color = Color(0.28, 0.86, 1.0)
	rim_light.light_energy = 0.92
	rim_light.shadow_enabled = false
	rim_light.rotation_degrees = Vector3(-16.0, -140.0, 0.0)
	_world_root.add_child(rim_light)

	var warm_fill := OmniLight3D.new()
	warm_fill.name = "StudioWarmFill"
	warm_fill.light_color = Color(1.0, 0.86, 0.68)
	warm_fill.light_energy = 0.82
	warm_fill.omni_range = 6.5
	warm_fill.omni_attenuation = 1.20
	warm_fill.shadow_enabled = false
	warm_fill.position = Vector3(-0.85, 1.15, 1.75)
	_world_root.add_child(warm_fill)

	_macro_fill_light = OmniLight3D.new()
	_macro_fill_light.name = "StudioMacroFill"
	_macro_fill_light.light_color = Color(0.96, 0.97, 1.0)
	_macro_fill_light.light_energy = 0.72
	_macro_fill_light.omni_range = 4.5
	_macro_fill_light.omni_attenuation = 1.15
	_macro_fill_light.shadow_enabled = false
	_macro_fill_light.position = Vector3(0.55, 1.40, 1.35)
	_world_root.add_child(_macro_fill_light)

	# Studio Camera
	_camera = Camera3D.new()
	_camera.name = "ShowroomCamera"
	_camera.fov = 35.0
	_camera.near = 0.02
	_camera.far = 25.0
	_camera.current = true
	_world_root.add_child(_camera)

	# Architectural Backdrop & Vertical Cue Rack
	_build_architectural_backdrop()
	_build_solid_wood_cue_rack()

	# Build all 4 physical 3D cues
	for i in range(EquipmentCatalog.CUE_ORDER.size()):
		var cid := EquipmentCatalog.CUE_ORDER[i]
		_build_cue_slot(cid, i)


func _build_architectural_backdrop() -> void:
	var arch := Node3D.new()
	arch.name = "ArchitecturalBackdrop"
	_world_root.add_child(arch)

	# Deep charcoal architectural back wall.
	var back_wall_mat := StandardMaterial3D.new()
	back_wall_mat.albedo_color = Color(0.028, 0.033, 0.046)
	back_wall_mat.roughness = 0.82
	back_wall_mat.metallic = 0.06
	_add_box(arch, "BackWall", Vector3(6.6, 3.8, 0.08), Vector3(0.35, 1.25, -0.78), back_wall_mat)

	# Dark brushed slate showroom floor with subtle reflection sheen.
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_color = Color(0.038, 0.044, 0.058)
	floor_mat.roughness = 0.36
	floor_mat.metallic = 0.14
	floor_mat.clearcoat_enabled = true
	floor_mat.clearcoat = 0.25
	floor_mat.clearcoat_roughness = 0.22
	_add_box(arch, "ShowroomFloor", Vector3(6.6, 0.04, 4.4), Vector3(0.35, -0.02, 0.85), floor_mat)

	# Vertical fluted dark walnut architectural slats (rich low-key billiard lounge rhythm).
	var slat_mat := StandardMaterial3D.new()
	slat_mat.albedo_color = Color(0.15, 0.105, 0.078)
	var walnut_tex := _load_tex(EQUIP_TEX_DIR + "wood_walnut_casual.png")
	if walnut_tex != null:
		slat_mat.albedo_texture = walnut_tex
	slat_mat.roughness = 0.54
	slat_mat.clearcoat_enabled = true
	slat_mat.clearcoat = 0.14
	for i in range(27):
		var sx := -2.05 + float(i) * 0.18
		_add_box(arch, "WallSlat_%d" % i, Vector3(0.052, 2.80, 0.042), Vector3(sx, 1.25, -0.72), slat_mat)

	# Subtle wide-framed architectural LED strips (softened so inspected cues remain undisputed hero).
	var cyan_led := StandardMaterial3D.new()
	cyan_led.albedo_color = Color(0.12, 0.50, 0.64)
	cyan_led.emission_enabled = true
	cyan_led.emission = Color(0.08, 0.66, 0.84)
	cyan_led.emission_energy_multiplier = 0.48
	cyan_led.roughness = 0.28

	var warm_led := StandardMaterial3D.new()
	warm_led.albedo_color = Color(0.82, 0.70, 0.50)
	warm_led.emission_enabled = true
	warm_led.emission = Color(0.92, 0.76, 0.50)
	warm_led.emission_energy_multiplier = 0.52
	warm_led.roughness = 0.28

	_add_box(arch, "AccentStripLeftCyan", Vector3(0.009, 2.15, 0.014), Vector3(-1.52, 1.08, -0.69), cyan_led)
	_add_box(arch, "AccentStripRightCyan", Vector3(0.009, 2.15, 0.014), Vector3(1.52, 1.08, -0.69), cyan_led)
	_add_box(arch, "AccentStripFloorWarm", Vector3(3.04, 0.010, 0.014), Vector3(0.0, 0.03, -0.69), warm_led)


func _build_solid_wood_cue_rack() -> void:
	_rack_group = Node3D.new()
	_rack_group.name = "SolidWoodCueRack"
	_world_root.add_child(_rack_group)

	var ebony_mat := StandardMaterial3D.new()
	ebony_mat.albedo_color = Color(0.32, 0.30, 0.28)
	var ebony_tex := _load_tex(EQUIP_TEX_DIR + "wood_ebony_pro.png")
	if ebony_tex != null:
		ebony_mat.albedo_texture = ebony_tex
	ebony_mat.roughness = 0.32
	ebony_mat.clearcoat_enabled = true
	ebony_mat.clearcoat = 0.42
	ebony_mat.clearcoat_roughness = 0.16

	var walnut_mat := StandardMaterial3D.new()
	walnut_mat.albedo_color = Color(0.68, 0.50, 0.36)
	var walnut_tex := _load_tex(EQUIP_TEX_DIR + "wood_walnut_casual.png")
	if walnut_tex != null:
		walnut_mat.albedo_texture = walnut_tex
	walnut_mat.roughness = 0.28
	walnut_mat.clearcoat_enabled = true
	walnut_mat.clearcoat = 0.55
	walnut_mat.clearcoat_roughness = 0.14

	var brass_mat := StandardMaterial3D.new()
	brass_mat.albedo_color = Color(0.88, 0.74, 0.38)
	brass_mat.metallic = 0.88
	brass_mat.roughness = 0.22
	brass_mat.clearcoat_enabled = true
	brass_mat.clearcoat = 0.30

	var steel_mat := StandardMaterial3D.new()
	steel_mat.albedo_color = Color(0.14, 0.16, 0.20)
	steel_mat.metallic = 0.76
	steel_mat.roughness = 0.34

	var felt_mat := StandardMaterial3D.new()
	felt_mat.albedo_color = Color(0.08, 0.22, 0.17)
	felt_mat.roughness = 0.92

	# 1. Heavy tiered walnut & ebony base plinth (generous 15% wider spacing for 4 cues).
	_add_box(_rack_group, "RackPlinthLower", Vector3(1.44, 0.056, 0.36), Vector3(0.0, 0.028, -0.02), ebony_mat)
	_add_box(_rack_group, "RackPlinthUpper", Vector3(1.34, 0.058, 0.29), Vector3(0.0, 0.084, -0.02), walnut_mat)
	_add_box(_rack_group, "RackBaseBrassTrim", Vector3(1.35, 0.010, 0.012), Vector3(0.0, 0.105, 0.125), brass_mat)

	# 2. Twin matte black-gold industrial side columns.
	for side_i in [-1, 1]:
		var sx := float(side_i) * 0.64
		var sname := "Left" if side_i < 0 else "Right"
		_add_box(_rack_group, "Pillar_" + sname, Vector3(0.044, 1.63, 0.052), Vector3(sx, 0.915, -0.06), steel_mat)
		_add_box(_rack_group, "PillarBrassFoot_" + sname, Vector3(0.056, 0.026, 0.064), Vector3(sx, 0.125, -0.06), brass_mat)
		_add_box(_rack_group, "PillarBrassMid_" + sname, Vector3(0.052, 0.020, 0.060), Vector3(sx, 1.22, -0.06), brass_mat)
		_add_box(_rack_group, "PillarBrassTop_" + sname, Vector3(0.056, 0.026, 0.064), Vector3(sx, 1.70, -0.06), brass_mat)

	# 3. Structural mid brass tie-bar & upper solid walnut shaft-rest crossbar.
	_add_box(_rack_group, "MidBrassTieRod", Vector3(1.28, 0.016, 0.018), Vector3(0.0, 0.56, -0.09), brass_mat)
	_add_box(_rack_group, "UpperWalnutBeam", Vector3(1.34, 0.054, 0.088), Vector3(0.0, 1.22, -0.075), walnut_mat)
	_add_box(_rack_group, "UpperBeamBrassInlay", Vector3(1.28, 0.008, 0.008), Vector3(0.0, 1.22, -0.028), brass_mat)

	# 4. Overhead gallery light canopy & warm-white LED tube illuminating all 4 tips & ferrules!
	_add_box(_rack_group, "TopCanopyHood", Vector3(1.40, 0.048, 0.22), Vector3(0.0, 1.745, 0.01), steel_mat)
	_add_box(_rack_group, "TopCanopyBrassLip", Vector3(1.41, 0.010, 0.012), Vector3(0.0, 1.725, 0.122), brass_mat)
	var tube_mat := StandardMaterial3D.new()
	tube_mat.albedo_color = Color(1.0, 0.98, 0.92)
	tube_mat.emission_enabled = true
	tube_mat.emission = Color(1.0, 0.96, 0.86)
	tube_mat.emission_energy_multiplier = 2.5
	tube_mat.roughness = 0.15
	_add_box(_rack_group, "TopLightDiffuserTube", Vector3(1.22, 0.014, 0.036), Vector3(0.0, 1.716, 0.045), tube_mat)

	# 5. Four recessed butt cups, neon-lime focus halo rings, and upper felt U-cradles.
	for i in range(EquipmentCatalog.CUE_ORDER.size()):
		var cid := EquipmentCatalog.CUE_ORDER[i]
		var sx := SLOT_XS[i]

		# Brass butt cup bezel & recessed felt well.
		var cup_mesh := CylinderMesh.new()
		cup_mesh.top_radius = 0.038
		cup_mesh.bottom_radius = 0.042
		cup_mesh.height = 0.016
		cup_mesh.radial_segments = 28
		_add_mesh(_rack_group, "ButtCupBrass_%d" % i, cup_mesh, Vector3(sx, 0.121, 0.0), brass_mat)

		var well_mesh := CylinderMesh.new()
		well_mesh.top_radius = 0.028
		well_mesh.bottom_radius = 0.028
		well_mesh.height = 0.018
		well_mesh.radial_segments = 24
		_add_mesh(_rack_group, "ButtCupFelt_%d" % i, well_mesh, Vector3(sx, 0.122, 0.0), felt_mat)

		# Focus Neon-Lime Halo Ring (#D9FF3F) around the butt cup.
		var halo_mat := StandardMaterial3D.new()
		halo_mat.albedo_color = Color(0.20, 0.24, 0.30)
		halo_mat.emission_enabled = true
		halo_mat.emission = MobileUiTheme.NEON_LIME
		halo_mat.emission_energy_multiplier = 0.0
		halo_mat.roughness = 0.25
		var halo_mesh := TorusMesh.new()
		halo_mesh.inner_radius = 0.043
		halo_mesh.outer_radius = 0.052
		halo_mesh.rings = 32
		halo_mesh.ring_segments = 12
		_add_mesh(_rack_group, "FocusHaloRing_%s" % cid, halo_mesh, Vector3(sx, 0.119, 0.0), halo_mat)

		# Upper U-cradle arms (left/right walnut ears + emerald felt lining).
		_add_box(_rack_group, "CradleEarL_%d" % i, Vector3(0.016, 0.038, 0.054), Vector3(sx - 0.021, 1.22, -0.022), walnut_mat)
		_add_box(_rack_group, "CradleEarR_%d" % i, Vector3(0.016, 0.038, 0.054), Vector3(sx + 0.021, 1.22, -0.022), walnut_mat)
		_add_box(_rack_group, "CradleFelt_%d" % i, Vector3(0.028, 0.040, 0.032), Vector3(sx, 1.22, -0.030), felt_mat)

		_cue_slots[cid] = {
			"slot_idx": i,
			"halo_mat": halo_mat,
			"focus_t": 0.0,
		}


func _build_cue_slot(cue_id: String, slot_idx: int) -> void:
	var cue_profile := EquipmentCatalog.get_cue(cue_id)
	var cue_vis: Dictionary = cue_profile.get("visual", {})

	var slot_root := Node3D.new()
	slot_root.name = "CueSlot_" + cue_id
	slot_root.position = Vector3(SLOT_XS[slot_idx], RACK_CUE_CENTER_Y, -0.01)
	_world_root.add_child(slot_root)

	var cue_pivot := Node3D.new()
	cue_pivot.name = "CuePivot_" + cue_id
	slot_root.add_child(cue_pivot)

	var r_tip := clampf(float(cue_vis.get("tip_radius", 0.0063)), 0.0040, 0.0100)
	var r_butt := clampf(float(cue_vis.get("butt_radius", 0.0162)), r_tip + 0.0040, 0.0220)
	var is_carbon := (cue_id == "carbon_ld")
	var is_brass_ferrule := (cue_id == "ash_snooker" or cue_id == "heavy_power")

	# Materials
	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color(0.22, 0.46, 0.70)
	tip_mat.roughness = 0.78
	tip_mat.metallic = 0.0

	var chalk_mat := StandardMaterial3D.new()
	chalk_mat.albedo_color = Color(0.42, 0.68, 0.88)
	chalk_mat.roughness = 0.94
	chalk_mat.metallic = 0.0

	var pad_mat := StandardMaterial3D.new()
	pad_mat.albedo_color = Color(0.68, 0.14, 0.12) if not is_carbon else Color(0.08, 0.76, 0.88)
	pad_mat.roughness = 0.45

	var ferrule_color: Color = cue_vis.get("ferrule_color", Color(0.95, 0.94, 0.90))
	var ferrule_metal := clampf(float(cue_vis.get("ferrule_metallic", 0.88 if is_brass_ferrule else 0.0)), 0.0, 1.0)
	var ferrule_mat := StandardMaterial3D.new()
	# Slight ivory attenuation on resin ferrules preserves sculptural cylindrical shading under macro key light.
	ferrule_mat.albedo_color = ferrule_color if ferrule_metal > 0.5 else ferrule_color.darkened(0.09)
	ferrule_mat.metallic = ferrule_metal
	ferrule_mat.roughness = 0.18 if ferrule_metal > 0.5 else 0.24
	ferrule_mat.clearcoat_enabled = true
	ferrule_mat.clearcoat = 0.52
	ferrule_mat.clearcoat_roughness = 0.12

	var seam_mat := StandardMaterial3D.new()
	seam_mat.albedo_color = Color(0.06, 0.06, 0.08)
	seam_mat.roughness = 0.30

	var shaft_mat := StandardMaterial3D.new()
	shaft_mat.albedo_color = cue_vis.get("shaft_tint", Color(1.0, 1.0, 1.0))
	var shaft_tex_path := str(cue_vis.get("shaft_tex", TABLE_TEX_DIR + "maple_albedo.png"))
	var shaft_tex := _load_tex(shaft_tex_path)
	if shaft_tex != null:
		shaft_mat.albedo_texture = shaft_tex
	var maple_nrm := _load_tex(TABLE_TEX_DIR + "maple_normal.png")
	if maple_nrm != null:
		shaft_mat.normal_enabled = true
		shaft_mat.normal_texture = maple_nrm
		shaft_mat.normal_scale = 0.12 if is_carbon else 0.28
	shaft_mat.roughness = clampf(float(cue_vis.get("shaft_roughness", 0.26)), 0.14, 0.55)
	shaft_mat.metallic = 0.14 if is_carbon else 0.0
	shaft_mat.clearcoat_enabled = true
	shaft_mat.clearcoat = 0.48 if is_carbon else 0.56
	shaft_mat.clearcoat_roughness = 0.14
	shaft_mat.uv1_scale = Vector3(2.0, 14.0, 1.0) if is_carbon else Vector3(1.0, 2.8, 1.0)

	var joint_color: Color = cue_vis.get("joint_color", Color(0.84, 0.72, 0.40))
	var joint_mat := StandardMaterial3D.new()
	joint_mat.albedo_color = joint_color
	joint_mat.metallic = 0.90
	joint_mat.roughness = 0.17
	joint_mat.clearcoat_enabled = true
	joint_mat.clearcoat = 0.40

	var accent_ring_mat := StandardMaterial3D.new()
	if is_carbon:
		accent_ring_mat.albedo_color = MobileUiTheme.CYBER_CYAN
		accent_ring_mat.emission_enabled = true
		accent_ring_mat.emission = MobileUiTheme.CYBER_CYAN
		accent_ring_mat.emission_energy_multiplier = 1.15
		accent_ring_mat.metallic = 0.45
		accent_ring_mat.roughness = 0.18
	elif cue_id == "heavy_power":
		accent_ring_mat.albedo_color = Color(0.95, 0.78, 0.34)
		accent_ring_mat.metallic = 0.92
		accent_ring_mat.roughness = 0.18
	elif cue_id == "ash_snooker":
		accent_ring_mat.albedo_color = Color(0.90, 0.74, 0.32)
		accent_ring_mat.metallic = 0.88
		accent_ring_mat.roughness = 0.20
	else:
		accent_ring_mat.albedo_color = Color(0.24, 0.72, 0.68)
		accent_ring_mat.metallic = 0.35
		accent_ring_mat.roughness = 0.22
		accent_ring_mat.clearcoat_enabled = true
		accent_ring_mat.clearcoat = 0.60

	var butt_mat := StandardMaterial3D.new()
	var butt_tex_path := str(cue_vis.get("butt_tex", ""))
	var butt_tex := _load_tex(butt_tex_path)
	if butt_tex != null:
		butt_mat.albedo_texture = butt_tex
		butt_mat.albedo_color = cue_vis.get("butt_tint", Color(1.0, 1.0, 1.0))
	else:
		butt_mat.albedo_color = Color(0.45, 0.25, 0.18)
	if maple_nrm != null:
		butt_mat.normal_enabled = true
		butt_mat.normal_texture = maple_nrm
		butt_mat.normal_scale = 0.08 if is_carbon else 0.16
	butt_mat.roughness = 0.22 if not is_carbon else 0.24
	butt_mat.metallic = 0.12 if is_carbon else 0.02
	butt_mat.clearcoat_enabled = true
	butt_mat.clearcoat = 0.76
	butt_mat.clearcoat_roughness = 0.08
	butt_mat.uv1_scale = Vector3(1.0, 1.0, 1.0)

	var wrap_mat := StandardMaterial3D.new()
	wrap_mat.albedo_color = cue_vis.get("wrap_color", Color(0.11, 0.11, 0.13))
	var linen_nrm := _load_tex(TABLE_TEX_DIR + "linen_wrap_normal.png")
	if linen_nrm != null:
		wrap_mat.normal_enabled = true
		wrap_mat.normal_texture = linen_nrm
		wrap_mat.normal_scale = 0.85
	wrap_mat.roughness = 0.84
	wrap_mat.metallic = 0.0
	wrap_mat.uv1_scale = Vector3(2.0, 8.5, 1.0)

	var bumper_mat := StandardMaterial3D.new()
	bumper_mat.albedo_color = Color(0.06, 0.06, 0.075)
	bumper_mat.roughness = 0.78

	# Radius interpolation along cue length t in [0.0 (tip) .. 1.0 (butt)].
	var r_at := func(y_from_tip: float) -> float:
		var t := clampf(y_from_tip / CUE_TOTAL_LENGTH, 0.0, 1.0)
		return lerpf(r_tip, r_butt, t)

	# Build segments from Tip (+CUE_HALF_LENGTH) down to Bumper (-CUE_HALF_LENGTH).
	var d := 0.0

	# 1. Domed multi-layer leather tip (0.009m total: dome crown + laminated side wall + micro layer rings + fiber pad).
	var tip_dome_mesh := _make_domed_tip_mesh(r_tip, 0.0032, 0.0046, 32, 7)
	_add_mesh(cue_pivot, "TipSideWall", tip_dome_mesh["side"], Vector3(0.0, CUE_HALF_LENGTH - 0.0078, 0.0), tip_mat)
	_add_mesh(cue_pivot, "TipChalkCrown", tip_dome_mesh["crown"], Vector3(0.0, CUE_HALF_LENGTH - 0.0078, 0.0), chalk_mat)
	# Subtle pressed-leather lamination micro-rings for macro tactile authenticity.
	var lam_mat := StandardMaterial3D.new()
	lam_mat.albedo_color = Color(0.08, 0.12, 0.20)
	lam_mat.roughness = 0.85
	_add_cue_tube(cue_pivot, "TipLamRing1", r_tip * 1.004, r_tip * 1.004, 0.00045, 0.0045, lam_mat)
	_add_cue_tube(cue_pivot, "TipLamRing2", r_tip * 1.004, r_tip * 1.004, 0.00045, 0.0061, lam_mat)
	d = 0.0078
	d = _add_cue_tube(cue_pivot, "TipFiberPad", r_at.call(d) * 1.01, r_at.call(d + 0.0014) * 1.01, 0.0014, d, pad_mat)

	# 2. Ferrule (0.021m) + subtle seam collar (0.0016m).
	d = _add_cue_tube(cue_pivot, "Ferrule", r_at.call(d), r_at.call(d + 0.021), 0.021, d, ferrule_mat)
	d = _add_cue_tube(cue_pivot, "FerruleSeam", r_at.call(d) * 1.005, r_at.call(d + 0.0016) * 1.005, 0.0016, d, seam_mat)

	# 3. Tapered Shaft (0.692m) + upper joint trim ring (0.003m).
	d = _add_cue_tube(cue_pivot, "Shaft", r_at.call(d), r_at.call(d + 0.692), 0.692, d, shaft_mat)
	d = _add_cue_tube(cue_pivot, "JointRingUpper", r_at.call(d) * 1.02, r_at.call(d + 0.0035) * 1.02, 0.0035, d, seam_mat)
	d = _add_cue_tube(cue_pivot, "JointAccentTop", r_at.call(d) * 1.025, r_at.call(d + 0.0030) * 1.025, 0.0030, d, accent_ring_mat)

	# 4. Precision Metallic Joint Collar (0.018m) + lower accent rings.
	d = _add_cue_tube(cue_pivot, "JointCollar", r_at.call(d) * 1.03, r_at.call(d + 0.018) * 1.03, 0.018, d, joint_mat)
	d = _add_cue_tube(cue_pivot, "JointAccentBot", r_at.call(d) * 1.025, r_at.call(d + 0.0030) * 1.025, 0.0030, d, accent_ring_mat)
	d = _add_cue_tube(cue_pivot, "JointRingLower", r_at.call(d) * 1.02, r_at.call(d + 0.0035) * 1.02, 0.0035, d, seam_mat)

	# 5. Forearm with full 0..1 V inlay texture mapping (0.278m).
	d = _add_cue_tube(cue_pivot, "Forearm", r_at.call(d), r_at.call(d + 0.278), 0.278, d, butt_mat)
	d = _add_cue_tube(cue_pivot, "WrapRingTop", r_at.call(d) * 1.015, r_at.call(d + 0.0030) * 1.015, 0.0030, d, accent_ring_mat)

	# 6. Irish Linen Wrap (0.272m).
	d = _add_cue_tube(cue_pivot, "LinenWrap", r_at.call(d), r_at.call(d + 0.272), 0.272, d, wrap_mat)
	d = _add_cue_tube(cue_pivot, "WrapRingBot", r_at.call(d) * 1.015, r_at.call(d + 0.0030) * 1.015, 0.0030, d, accent_ring_mat)

	# 7. Butt Sleeve (0.145m) + Butt Cap Collar (0.011m).
	d = _add_cue_tube(cue_pivot, "ButtSleeve", r_at.call(d), r_at.call(d + 0.145), 0.145, d, butt_mat)
	var cap_mat := ferrule_mat if not is_carbon else joint_mat
	d = _add_cue_tube(cue_pivot, "ButtCapCollar", r_at.call(d), r_at.call(d + 0.011), 0.011, d, cap_mat)

	# 8. Rubber Bumper (remaining length ~0.016m) with closed bottom cap.
	var rem := maxf(0.012, CUE_TOTAL_LENGTH - d)
	_add_cue_tube(cue_pivot, "Bumper", r_butt * 0.96, r_butt * 0.88, rem, d, bumper_mat, true)

	var slot_info: Dictionary = _cue_slots.get(cue_id, {})
	slot_info["root"] = slot_root
	slot_info["pivot"] = cue_pivot
	slot_info["tip_mat"] = tip_mat
	slot_info["chalk_mat"] = chalk_mat
	slot_info["slot_idx"] = slot_idx
	_cue_slots[cue_id] = slot_info


func _add_cue_tube(
	parent: Node3D,
	seg_name: String,
	r_top: float,
	r_bot: float,
	height: float,
	dist_from_tip: float,
	mat: Material,
	cap_bottom: bool = false
) -> float:
	var mesh := _make_tapered_tube_mesh(r_top, r_bot, height, 32, cap_bottom)
	var y_center := CUE_HALF_LENGTH - dist_from_tip - height * 0.5
	_add_mesh(parent, seg_name, mesh, Vector3(0.0, y_center, 0.0), mat)
	return dist_from_tip + height


func _make_tapered_tube_mesh(
	r_top: float,
	r_bot: float,
	height: float,
	radial_segs: int = 32,
	cap_bottom: bool = false
) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var half_h := height * 0.5
	var slope_y := (r_bot - r_top) / maxf(height, 1e-5)

	for i in range(radial_segs):
		var u0 := float(i) / float(radial_segs)
		var u1 := float(i + 1) / float(radial_segs)
		var a0 := u0 * TAU
		var a1 := u1 * TAU
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)

		var n0 := Vector3(c0, slope_y, s0).normalized()
		var n1 := Vector3(c1, slope_y, s1).normalized()

		var p_t0 := Vector3(c0 * r_top, half_h, s0 * r_top)
		var p_t1 := Vector3(c1 * r_top, half_h, s1 * r_top)
		var p_b0 := Vector3(c0 * r_bot, -half_h, s0 * r_bot)
		var p_b1 := Vector3(c1 * r_bot, -half_h, s1 * r_bot)

		# Godot front-face is CW from outside: (v2 - v0) x (v1 - v0) points outward.
		st.set_normal(n0)
		st.set_uv(Vector2(u0, 0.0))
		st.add_vertex(p_t0)

		st.set_normal(n0)
		st.set_uv(Vector2(u0, 1.0))
		st.add_vertex(p_b0)

		st.set_normal(n1)
		st.set_uv(Vector2(u1, 0.0))
		st.add_vertex(p_t1)

		st.set_normal(n1)
		st.set_uv(Vector2(u1, 0.0))
		st.add_vertex(p_t1)

		st.set_normal(n0)
		st.set_uv(Vector2(u0, 1.0))
		st.add_vertex(p_b0)

		st.set_normal(n1)
		st.set_uv(Vector2(u1, 1.0))
		st.add_vertex(p_b1)

	if cap_bottom:
		var center := Vector3(0.0, -half_h, 0.0)
		for i in range(radial_segs):
			var a0 := (float(i) / float(radial_segs)) * TAU
			var a1 := (float(i + 1) / float(radial_segs)) * TAU
			var p0 := Vector3(cos(a0) * r_bot, -half_h, sin(a0) * r_bot)
			var p1 := Vector3(cos(a1) * r_bot, -half_h, sin(a1) * r_bot)
			st.set_normal(Vector3.DOWN)
			st.set_uv(Vector2(0.5, 0.5))
			st.add_vertex(center)
			st.set_normal(Vector3.DOWN)
			st.set_uv(Vector2(0.5 + 0.5 * cos(a1), 0.5 + 0.5 * sin(a1)))
			st.add_vertex(p1)
			st.set_normal(Vector3.DOWN)
			st.set_uv(Vector2(0.5 + 0.5 * cos(a0), 0.5 + 0.5 * sin(a0)))
			st.add_vertex(p0)

	st.generate_tangents()
	return st.commit()


func _make_domed_tip_mesh(
	radius: float,
	dome_h: float,
	wall_h: float,
	radial_segs: int = 32,
	dome_rings: int = 7
) -> Dictionary:
	## Builds a realistic 2-part domed leather tip:
	## - "side": cylindrical pressed-cowhide wall + lower dome shoulder (takes leather tip material).
	## - "crown": upper spherical strike crown (takes subtle chalk-dusted crown material).
	var st_side := SurfaceTool.new()
	st_side.begin(Mesh.PRIMITIVE_TRIANGLES)
	var st_crown := SurfaceTool.new()
	st_crown.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Cylindrical laminated side wall from y = 0.0 to y = wall_h.
	for i in range(radial_segs):
		var u0 := float(i) / float(radial_segs)
		var u1 := float(i + 1) / float(radial_segs)
		var a0 := u0 * TAU
		var a1 := u1 * TAU
		var c0 := cos(a0)
		var s0 := sin(a0)
		var c1 := cos(a1)
		var s1 := sin(a1)
		var n0 := Vector3(c0, 0.0, s0)
		var n1 := Vector3(c1, 0.0, s1)
		var p_b0 := Vector3(c0 * radius, 0.0, s0 * radius)
		var p_b1 := Vector3(c1 * radius, 0.0, s1 * radius)
		var p_t0 := Vector3(c0 * radius * 0.985, wall_h, s0 * radius * 0.985)
		var p_t1 := Vector3(c1 * radius * 0.985, wall_h, s1 * radius * 0.985)

		st_side.set_normal(n0)
		st_side.set_uv(Vector2(u0, 0.0))
		st_side.add_vertex(p_t0)
		st_side.set_normal(n0)
		st_side.set_uv(Vector2(u0, 1.0))
		st_side.add_vertex(p_b0)
		st_side.set_normal(n1)
		st_side.set_uv(Vector2(u1, 0.0))
		st_side.add_vertex(p_t1)

		st_side.set_normal(n1)
		st_side.set_uv(Vector2(u1, 0.0))
		st_side.add_vertex(p_t1)
		st_side.set_normal(n0)
		st_side.set_uv(Vector2(u0, 1.0))
		st_side.add_vertex(p_b0)
		st_side.set_normal(n1)
		st_side.set_uv(Vector2(u1, 1.0))
		st_side.add_vertex(p_b1)

	# Spherical dome rings from phi = 0 (shoulder) to phi = PI/2 (apex).
	var crown_split_ring := 2
	for r_i in range(dome_rings):
		var phi0 := (float(r_i) / float(dome_rings)) * (PI * 0.5)
		var phi1 := (float(r_i + 1) / float(dome_rings)) * (PI * 0.5)
		var rad0 := radius * 0.985 * cos(phi0)
		var rad1 := radius * 0.985 * cos(phi1)
		var y0 := wall_h + dome_h * sin(phi0)
		var y1 := wall_h + dome_h * sin(phi1)
		var target_st := st_side if r_i < crown_split_ring else st_crown

		for i in range(radial_segs):
			var u0 := float(i) / float(radial_segs)
			var u1 := float(i + 1) / float(radial_segs)
			var a0 := u0 * TAU
			var a1 := u1 * TAU
			var c0 := cos(a0)
			var s0 := sin(a0)
			var c1 := cos(a1)
			var s1 := sin(a1)

			var p00 := Vector3(c0 * rad0, y0, s0 * rad0)
			var p10 := Vector3(c1 * rad0, y0, s1 * rad0)
			var p01 := Vector3(c0 * rad1, y1, s0 * rad1)
			var p11 := Vector3(c1 * rad1, y1, s1 * rad1)

			var n00 := Vector3(c0 * cos(phi0), sin(phi0) * 1.4, s0 * cos(phi0)).normalized()
			var n10 := Vector3(c1 * cos(phi0), sin(phi0) * 1.4, s1 * cos(phi0)).normalized()
			var n01 := Vector3(c0 * cos(phi1), sin(phi1) * 1.4, s0 * cos(phi1)).normalized()
			var n11 := Vector3(c1 * cos(phi1), sin(phi1) * 1.4, s1 * cos(phi1)).normalized()

			if r_i < dome_rings - 1:
				target_st.set_normal(n01)
				target_st.set_uv(Vector2(u0, float(r_i + 1) / float(dome_rings)))
				target_st.add_vertex(p01)
				target_st.set_normal(n00)
				target_st.set_uv(Vector2(u0, float(r_i) / float(dome_rings)))
				target_st.add_vertex(p00)
				target_st.set_normal(n11)
				target_st.set_uv(Vector2(u1, float(r_i + 1) / float(dome_rings)))
				target_st.add_vertex(p11)

			target_st.set_normal(n11)
			target_st.set_uv(Vector2(u1, float(r_i + 1) / float(dome_rings)))
			target_st.add_vertex(p11)
			target_st.set_normal(n00)
			target_st.set_uv(Vector2(u0, float(r_i) / float(dome_rings)))
			target_st.add_vertex(p00)
			target_st.set_normal(n10)
			target_st.set_uv(Vector2(u1, float(r_i) / float(dome_rings)))
			target_st.add_vertex(p10)

	return {
		"side": st_side.commit(),
		"crown": st_crown.commit(),
	}


func _add_box(parent: Node3D, node_name: String, sz: Vector3, pos: Vector3, mat: Material) -> MeshInstance3D:
	var bm := BoxMesh.new()
	bm.size = sz
	return _add_mesh(parent, node_name, bm, pos, mat)


func _add_mesh(parent: Node3D, node_name: String, mesh: Mesh, pos: Vector3, mat: Material) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.position = pos
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


func _load_tex(path: String) -> Texture2D:
	if path.is_empty():
		return null
	if _tex_cache.has(path):
		return _tex_cache[path] as Texture2D
	if not ResourceLoader.exists(path):
		return null
	var t := load(path) as Texture2D
	if t != null:
		_tex_cache[path] = t
	return t


func _apply_tip_materials_to_all_cues(tip_id: String) -> void:
	var tip_profile := EquipmentCatalog.get_tip(tip_id)
	var tip_vis: Dictionary = tip_profile.get("visual", {})
	var base_col: Color = tip_vis.get("color", Color(0.22, 0.44, 0.66))

	var rough := 0.78
	var cc := 0.08
	var crown_col := Color(0.46, 0.74, 0.94)
	match tip_id:
		"tip_soft":
			rough = 0.92
			cc = 0.0
			crown_col = Color(0.32, 0.64, 0.96)
		"tip_hard":
			rough = 0.40
			cc = 0.42
			crown_col = Color(0.34, 0.36, 0.44)
		_:
			rough = 0.74
			cc = 0.12
			crown_col = Color(0.46, 0.74, 0.92)

	for cid in _cue_slots.keys():
		var info: Dictionary = _cue_slots[cid]
		var tmat := info.get("tip_mat") as StandardMaterial3D
		if tmat != null:
			tmat.albedo_color = base_col
			tmat.roughness = rough
			tmat.clearcoat_enabled = cc > 0.01
			tmat.clearcoat = cc
			tmat.clearcoat_roughness = 0.20
		var cmat := info.get("chalk_mat") as StandardMaterial3D
		if cmat != null:
			cmat.albedo_color = crown_col
			cmat.roughness = clampf(rough + 0.12, 0.45, 0.96)


func _update_rack_halo_materials() -> void:
	for cid_v in _cue_slots.keys():
		var cid := str(cid_v)
		var info: Dictionary = _cue_slots[cid]
		var hmat := info.get("halo_mat") as StandardMaterial3D
		if hmat == null:
			continue
		var is_sel: bool = (cid == _browse_cue_id)
		if is_sel:
			hmat.albedo_color = MobileUiTheme.NEON_LIME
			hmat.emission = MobileUiTheme.NEON_LIME
			hmat.emission_energy_multiplier = 2.6
		else:
			hmat.albedo_color = Color(0.18, 0.22, 0.28)
			hmat.emission = Color(0.10, 0.40, 0.48)
			hmat.emission_energy_multiplier = 0.15


# ---------------------------------------------------------------------------
# 3. 3D Transforms & Camera Choreography
# ---------------------------------------------------------------------------
func _snap_scene_to_current_state() -> void:
	_inspect_blend = 1.0 if _inspect_mode else 0.0
	for cid_v in _cue_slots.keys():
		var cid := str(cid_v)
		var info: Dictionary = _cue_slots[cid]
		info["focus_t"] = 1.0 if cid == _browse_cue_id else 0.0
	_update_3d_scene_transforms(1.0)
	_cam_initialized = false
	_update_camera_transform(1.0)


func _update_3d_scene_transforms(dt: float) -> void:
	var b := _inspect_blend
	var ease_b := b * b * (3.0 - 2.0 * b)

	# Slide the wood rack smoothly backward and hide once fully in inspect mode.
	if _rack_group != null:
		_rack_group.position = Vector3(0.0, 0.0, lerpf(0.0, -1.65, ease_b))
		_rack_group.visible = (ease_b < 0.92)

	for cid in EquipmentCatalog.CUE_ORDER:
		if not _cue_slots.has(cid):
			continue
		var info: Dictionary = _cue_slots[cid]
		var slot_root := info.get("root") as Node3D
		var cue_pivot := info.get("pivot") as Node3D
		var idx := int(info.get("slot_idx", 0))
		if slot_root == null or cue_pivot == null:
			continue

		var is_sel := (cid == _browse_cue_id)
		var target_focus := 1.0 if is_sel else 0.0
		var ft := float(info.get("focus_t", 0.0))
		ft = lerpf(ft, target_focus, clampf(dt * 9.5, 0.0, 1.0))
		info["focus_t"] = ft

		# Rack overview pose
		var rack_pos := Vector3(
			SLOT_XS[idx],
			RACK_CUE_CENTER_Y + ft * 0.036,
			lerpf(-0.015, 0.145, ft)
		)
		var rack_basis := Basis.from_euler(Vector3(
			lerpf(deg_to_rad(-3.2), 0.0, ft),
			_rack_spin_angle * ft,
			0.0
		))

		if is_sel:
			# Inspect pose: hero horizontal (+12 deg tilt, tip toward right-upper) + user 360 roll & pitch.
			var inspect_pos := INSPECT_CENTER
			var base_hero := Basis(Vector3.BACK, deg_to_rad(-78.0))
			var pitch_b := Basis(Vector3.RIGHT, _inspect_pitch)
			var roll_b := Basis(Vector3.UP, _inspect_yaw)
			var inspect_basis := (pitch_b * base_hero * roll_b).orthonormalized()

			slot_root.position = rack_pos.lerp(inspect_pos, ease_b)
			cue_pivot.basis = rack_basis.slerp(inspect_basis, ease_b)
			slot_root.visible = true
		else:
			# Non-selected cues retreat cleanly with the rack in inspect mode.
			slot_root.position = rack_pos + Vector3(0.0, 0.0, lerpf(0.0, -1.65, ease_b))
			cue_pivot.basis = rack_basis
			slot_root.visible = (ease_b < 0.85)


func _compute_camera_targets() -> Dictionary:
	var vp_sz := _get_viewport_size()
	var aspect := clampf(vp_sz.x / maxf(vp_sz.y, 1.0), 1.25, 2.60)

	# Overview camera: mathematically offset right so the wider 4-cue rack centers cleanly in left 62% stage!
	var ov_fov := 35.0
	var ov_dist := 3.24
	var vis_h := 2.0 * ov_dist * tan(deg_to_rad(ov_fov * 0.5))
	var vis_w := vis_h * aspect
	var stage_shift_x := vis_w * 0.188
	var ov_target := Vector3(stage_shift_x, 0.88, 0.0)
	var ov_pos := Vector3(stage_shift_x * 0.92, 0.94, ov_dist)

	# Inspect camera: compute exact world target along the hero-tilted cue axis!
	var hero_dir := Vector3(sin(deg_to_rad(78.0)), cos(deg_to_rad(78.0)), 0.0) # (+0.978, +0.208, 0)
	var local_y := 0.0
	var base_dist := 1.68
	var azim_deg := 10.0
	var elev_deg := 8.0
	var ins_fov := 30.0
	var target_y_bias := -0.02

	match _inspect_part:
		"tip":
			local_y = 0.712
			base_dist = 0.165
			azim_deg = 24.0
			elev_deg = 13.0
			target_y_bias = -0.004
		"shaft":
			local_y = 0.36
			base_dist = 0.42
			azim_deg = 22.0
			elev_deg = 11.0
			target_y_bias = -0.010
		"joint":
			local_y = -0.105
			base_dist = 0.38
			azim_deg = 16.0
			elev_deg = 9.0
			target_y_bias = -0.010
		_:
			# "full"
			local_y = -0.02
			base_dist = 1.76 if aspect < 1.95 else 1.54
			azim_deg = 9.0
			elev_deg = 7.0
			target_y_bias = -0.040

	var zoomed_dist := base_dist / clampf(_inspect_zoom, INSPECT_ZOOM_MIN, INSPECT_ZOOM_MAX)
	var ins_target := INSPECT_CENTER + hero_dir * local_y + Vector3(0.0, target_y_bias, 0.0)
	var az := deg_to_rad(azim_deg)
	var el := deg_to_rad(elev_deg)
	var cam_offset := Vector3(
		sin(az) * cos(el),
		sin(el),
		cos(az) * cos(el)
	) * zoomed_dist
	var ins_pos := ins_target + cam_offset

	var b := _inspect_blend
	var ease_b := b * b * (3.0 - 2.0 * b)
	return {
		"pos": ov_pos.lerp(ins_pos, ease_b),
		"target": ov_target.lerp(ins_target, ease_b),
		"fov": lerpf(ov_fov, ins_fov, ease_b),
	}


func _update_camera_transform(dt: float) -> void:
	if _camera == null:
		return
	var goal := _compute_camera_targets()
	var g_pos: Vector3 = goal["pos"]
	var g_tgt: Vector3 = goal["target"]
	var g_fov: float = float(goal["fov"])

	if not _cam_initialized:
		_cam_pos_cur = g_pos
		_cam_target_cur = g_tgt
		_cam_fov_cur = g_fov
		_cam_initialized = true
	else:
		var k := clampf(dt * 11.0, 0.0, 1.0)
		_cam_pos_cur = _cam_pos_cur.lerp(g_pos, k)
		_cam_target_cur = _cam_target_cur.lerp(g_tgt, k)
		_cam_fov_cur = lerpf(_cam_fov_cur, g_fov, k)

	_camera.fov = _cam_fov_cur
	_camera.position = _cam_pos_cur
	if _cam_pos_cur.distance_squared_to(_cam_target_cur) > 1e-6:
		_camera.look_at(_cam_target_cur, Vector3.UP)

	# Keep macro fill light at a controlled distance so ivory ferrules & pale maple never blow out.
	if _macro_fill_light != null:
		var view_back := (_cam_pos_cur - _cam_target_cur).normalized()
		var macro_pos := _cam_target_cur + view_back * 0.65 + Vector3(-0.32, 0.36, 0.18)
		var rack_pos := Vector3(0.55, 1.40, 1.35)
		_macro_fill_light.position = rack_pos.lerp(macro_pos, _inspect_blend)
		_macro_fill_light.light_energy = lerpf(0.72, 0.46, _inspect_blend)


# ---------------------------------------------------------------------------
# 4. Mode 1 UI: Overview Right Drawer & 3D Unprojected Nameplates
# ---------------------------------------------------------------------------
func _build_overview_hud() -> void:
	# Build 4 unprojected 3D cue nameplate cards.
	for cid in EquipmentCatalog.CUE_ORDER:
		_build_cue_nameplate_card(cid)

	# Subtle bottom-left interaction hint pill (15px bold).
	_rack_hint_pill = PanelContainer.new()
	_rack_hint_pill.name = "RackHintPill"
	_rack_hint_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var hsb := MobileUiTheme.make_panel_style(
		Color(0.06, 0.075, 0.11, 0.86),
		MobileUiTheme.BORDER_STRONG,
		1, 0, 4, Vector2(2, 2)
	)
	hsb.content_margin_left = 14
	hsb.content_margin_right = 14
	hsb.content_margin_top = 8
	hsb.content_margin_bottom = 8
	_rack_hint_pill.add_theme_stylebox_override("panel", hsb)
	var hlbl := Label.new()
	hlbl.text = "点击球杆切换 · 再点当前杆放大特写"
	hlbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	hlbl.add_theme_font_size_override("font_size", 15)
	hlbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	_rack_hint_pill.add_child(hlbl)
	_root.add_child(_rack_hint_pill)

	# Right-Side Large-Typography Equipment Drawer (~38% screen width).
	_drawer_panel = PanelContainer.new()
	_drawer_panel.name = "OverviewDetailsDrawer"
	_drawer_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var dsb := MobileUiTheme.make_panel_style(
		Color(0.068, 0.080, 0.112, 0.95),
		MobileUiTheme.BORDER_STRONG,
		2, 4, 5, Vector2(5, 5)
	)
	dsb.border_color = MobileUiTheme.BORDER_STRONG
	dsb.content_margin_left = 20
	dsb.content_margin_right = 20
	dsb.content_margin_top = 16
	dsb.content_margin_bottom = 16
	_drawer_panel.add_theme_stylebox_override("panel", dsb)
	_drawer_panel.material = MobileUiTheme.create_street_panel_material(
		MobileUiTheme.NEON_LIME, 0.032, 0.028, 0.10, 0.18, 0.08
	)
	_root.add_child(_drawer_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 13)
	_drawer_panel.add_child(vbox)

	# Row 1: Skew street tag + optional context + big Return button.
	var hdr := HBoxContainer.new()
	hdr.add_theme_constant_override("separation", 10)
	hdr.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(hdr)

	var tag_pc := PanelContainer.new()
	tag_pc.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(MobileUiTheme.NEON_LIME, MobileUiTheme.TEXT_DARK))
	var tag_lbl := Label.new()
	tag_lbl.text = "3D CUE RACK // 球杆架"
	tag_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	tag_lbl.add_theme_font_size_override("font_size", 14)
	tag_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_DARK)
	tag_pc.add_child(tag_lbl)
	hdr.add_child(tag_pc)

	_drawer_context_lbl = Label.new()
	_drawer_context_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_drawer_context_lbl.add_theme_font_size_override("font_size", 14)
	_drawer_context_lbl.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN)
	_drawer_context_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_context_lbl.clip_text = true
	hdr.add_child(_drawer_context_lbl)

	var close_btn := MobileUiTheme.make_icon_button("close", "返回", "dark", 17)
	close_btn.custom_minimum_size = Vector2(96, 42)
	close_btn.pressed.connect(close_showroom)
	hdr.add_child(close_btn)

	# Optional Lock Banner (visible only when locked == true).
	_drawer_lock_banner = PanelContainer.new()
	_drawer_lock_banner.name = "DrawerLockBanner"
	var lsb := MobileUiTheme.make_panel_style(
		Color(0.22, 0.11, 0.06, 0.92),
		MobileUiTheme.STREET_ORANGE,
		2, 0, 3, Vector2.ZERO
	)
	lsb.content_margin_left = 12
	lsb.content_margin_right = 12
	lsb.content_margin_top = 7
	lsb.content_margin_bottom = 7
	_drawer_lock_banner.add_theme_stylebox_override("panel", lsb)
	var lock_hb := HBoxContainer.new()
	lock_hb.add_theme_constant_override("separation", 8)
	lock_hb.add_child(MobileUiTheme.make_icon_rect("lock", 18, MobileUiTheme.STREET_ORANGE))
	_drawer_lock_lbl = Label.new()
	_drawer_lock_lbl.text = "本场已锁定配杆 · 可 360° 自由鉴赏"
	_drawer_lock_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_drawer_lock_lbl.add_theme_font_size_override("font_size", 15)
	_drawer_lock_lbl.add_theme_color_override("font_color", Color("FFB899"))
	_drawer_lock_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_lock_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lock_hb.add_child(_drawer_lock_lbl)
	_drawer_lock_banner.add_child(lock_hb)
	_drawer_lock_banner.visible = false
	vbox.add_child(_drawer_lock_banner)

	# Row 2: Cue Title (27px Display Italic).
	_drawer_cue_name_lbl = Label.new()
	_drawer_cue_name_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_drawer_cue_name_lbl.add_theme_font_size_override("font_size", 27)
	_drawer_cue_name_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	_drawer_cue_name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(_drawer_cue_name_lbl)

	# Row 3: 3 High-Contrast Spec Chips (15px Bold).
	var chip_row := HBoxContainer.new()
	chip_row.add_theme_constant_override("separation", 8)
	vbox.add_child(chip_row)
	_drawer_weight_chip = _make_spec_chip(chip_row, MobileUiTheme.NEON_LIME)
	_drawer_diam_chip = _make_spec_chip(chip_row, MobileUiTheme.CYBER_CYAN)
	_drawer_trait_chip = _make_spec_chip(chip_row, MobileUiTheme.STREET_ORANGE)

	# Row 4: Concise Feel Summary (17px readable body).
	_drawer_feel_lbl = Label.new()
	_drawer_feel_lbl.add_theme_font_override("font", MobileUiTheme.get_body_font())
	_drawer_feel_lbl.add_theme_font_size_override("font_size", 17)
	_drawer_feel_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	_drawer_feel_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_drawer_feel_lbl.custom_minimum_size = Vector2(0, 54)
	vbox.add_child(_drawer_feel_lbl)

	vbox.add_child(_make_neon_divider())

	# Row 5: 3 Chunky Neon Segmented Energy Bars (17px labels!).
	var stats_box := VBoxContainer.new()
	stats_box.add_theme_constant_override("separation", 11)
	vbox.add_child(stats_box)
	_stat_low_deflect = _make_large_stat_bar(stats_box, "低偏移", MobileUiTheme.CYBER_CYAN)
	_stat_power = _make_large_stat_bar(stats_box, "传力爆发", MobileUiTheme.STREET_ORANGE)
	_stat_finesse = _make_large_stat_bar(stats_box, "控球细腻", MobileUiTheme.NEON_LIME)

	vbox.add_child(_make_neon_divider())

	# Row 6: Real-Time Leather Tip Selector Section.
	var tip_hdr := HBoxContainer.new()
	tip_hdr.add_theme_constant_override("separation", 8)
	vbox.add_child(tip_hdr)

	var tip_title := Label.new()
	tip_title.text = "皮头硬度 · 实时换装"
	tip_title.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	tip_title.add_theme_font_size_override("font_size", 17)
	tip_title.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	tip_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tip_hdr.add_child(tip_title)

	_drawer_tip_radius_lbl = Label.new()
	_drawer_tip_radius_lbl.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	_drawer_tip_radius_lbl.add_theme_font_size_override("font_size", 16)
	_drawer_tip_radius_lbl.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN)
	tip_hdr.add_child(_drawer_tip_radius_lbl)

	var tip_btn_row := HBoxContainer.new()
	tip_btn_row.add_theme_constant_override("separation", 8)
	vbox.add_child(tip_btn_row)
	for tid in EquipmentCatalog.TIP_ORDER:
		var tbtn := Button.new()
		tbtn.text = str(TIP_SHORT_LABELS.get(tid, tid))
		tbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tbtn.custom_minimum_size = Vector2(0, 52)
		tbtn.icon = _make_tip_swatch_icon(tid, 17)
		tbtn.add_theme_constant_override("h_separation", 6)
		tbtn.pressed.connect(func() -> void: select_tip(tid))
		tip_btn_row.add_child(tbtn)
		_drawer_tip_btns[tid] = tbtn

	_drawer_tip_desc_lbl = Label.new()
	_drawer_tip_desc_lbl.add_theme_font_override("font", MobileUiTheme.get_body_font())
	_drawer_tip_desc_lbl.add_theme_font_size_override("font_size", 16)
	_drawer_tip_desc_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	_drawer_tip_desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_drawer_tip_desc_lbl.custom_minimum_size = Vector2(0, 48)
	vbox.add_child(_drawer_tip_desc_lbl)

	# Sleek interactive gesture hint strip balancing lower drawer rhythm.
	var op_hint_panel := PanelContainer.new()
	op_hint_panel.name = "DrawerOperationHintStrip"
	op_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ohsb := MobileUiTheme.make_panel_style(
		Color(0.09, 0.12, 0.18, 0.82),
		Color(0.11, 0.72, 0.86, 0.45),
		1, 0, 4, Vector2.ZERO
	)
	ohsb.border_width_left = 3
	ohsb.content_margin_left = 12
	ohsb.content_margin_right = 12
	ohsb.content_margin_top = 9
	ohsb.content_margin_bottom = 9
	op_hint_panel.add_theme_stylebox_override("panel", ohsb)
	var oh_hb := HBoxContainer.new()
	oh_hb.add_theme_constant_override("separation", 8)
	oh_hb.alignment = BoxContainer.ALIGNMENT_BEGIN
	oh_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	oh_hb.add_child(MobileUiTheme.make_icon_rect("info", 18, MobileUiTheme.CYBER_CYAN))
	var oh_lbl := Label.new()
	oh_lbl.text = "单指点击球杆切换 · 再点当前杆进入 360° 微距特写"
	oh_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	oh_lbl.add_theme_font_size_override("font_size", 15)
	oh_lbl.add_theme_color_override("font_color", Color("C8E8F2"))
	oh_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	oh_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	oh_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	oh_hb.add_child(oh_lbl)
	op_hint_panel.add_child(oh_hb)
	vbox.add_child(op_hint_panel)

	# Push bottom CTA row cleanly to drawer footer.
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(spacer)

	# Row 7: Dual High-Impact Bottom Action Buttons.
	var cta_row := HBoxContainer.new()
	cta_row.add_theme_constant_override("separation", 12)
	vbox.add_child(cta_row)

	_drawer_inspect_btn = MobileUiTheme.make_icon_button("target", "放大看细节", "cyan", 18)
	_drawer_inspect_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_inspect_btn.custom_minimum_size = Vector2(0, 56)
	_drawer_inspect_btn.pressed.connect(func() -> void: set_inspect_mode(true, "tip"))
	cta_row.add_child(_drawer_inspect_btn)

	_drawer_confirm_btn = MobileUiTheme.make_icon_button("check", "确认装杆", "lime", 20)
	_drawer_confirm_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_drawer_confirm_btn.custom_minimum_size = Vector2(0, 56)
	_drawer_confirm_btn.pressed.connect(_on_confirm_pressed)
	cta_row.add_child(_drawer_confirm_btn)


func _build_cue_nameplate_card(cue_id: String) -> void:
	var pc := PanelContainer.new()
	pc.name = "CueNameplate_" + cue_id
	pc.custom_minimum_size = Vector2(178, 62)
	pc.mouse_filter = Control.MOUSE_FILTER_STOP
	pc.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_on_cue_clicked(cue_id)
			get_viewport().set_input_as_handled()
		elif ev is InputEventScreenTouch and (ev as InputEventScreenTouch).pressed:
			_on_cue_clicked(cue_id)
			get_viewport().set_input_as_handled()
	)
	_nameplates_layer.add_child(pc)

	var hb := HBoxContainer.new()
	hb.add_theme_constant_override("separation", 8)
	hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pc.add_child(hb)

	var accent_bar := ColorRect.new()
	accent_bar.custom_minimum_size = Vector2(5, 0)
	accent_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	accent_bar.color = MobileUiTheme.BORDER_STRONG
	accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(accent_bar)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 2)
	vb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hb.add_child(vb)

	var top_hb := HBoxContainer.new()
	top_hb.add_theme_constant_override("separation", 6)
	top_hb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(top_hb)

	var name_lbl := Label.new()
	name_lbl.text = str(CUE_SHORT_NAMES.get(cue_id, cue_id))
	name_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	name_lbl.add_theme_font_size_override("font_size", 17)
	name_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hb.add_child(name_lbl)

	var badge_lbl := Label.new()
	badge_lbl.text = ""
	badge_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	badge_lbl.add_theme_font_size_override("font_size", 14)
	badge_lbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME)
	badge_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_hb.add_child(badge_lbl)

	var cue_profile := EquipmentCatalog.get_cue(cue_id)
	var r_tip_mm := float((cue_profile.get("visual", {}) as Dictionary).get("tip_radius", 0.0063)) * 2000.0
	var spec_lbl := Label.new()
	spec_lbl.text = "%s · %.1fmm" % [str(CUE_WEIGHT_TEXT.get(cue_id, "19oz")), r_tip_mm]
	spec_lbl.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	spec_lbl.add_theme_font_size_override("font_size", 14)
	spec_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	spec_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(spec_lbl)

	_nameplate_cards[cue_id] = {
		"panel": pc,
		"accent_bar": accent_bar,
		"name_lbl": name_lbl,
		"spec_lbl": spec_lbl,
		"badge_lbl": badge_lbl,
	}


# ---------------------------------------------------------------------------
# 5. Mode 2 UI: 3D Macro Detail Inspect HUD (Unobstructed Center Stage)
# ---------------------------------------------------------------------------
func _build_inspect_hud() -> void:
	_inspect_hud = Control.new()
	_inspect_hud.name = "InspectDetailHud"
	_inspect_hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_inspect_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inspect_hud.visible = false
	_root.add_child(_inspect_hud)

	# Top-Left Cue & Part Technical Info Card (560px wide, clean single-line technical readout).
	var tl_card := PanelContainer.new()
	tl_card.name = "InspectInfoCard"
	tl_card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	tl_card.position = Vector2(20, 18)
	tl_card.custom_minimum_size = Vector2(560, 0)
	tl_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tsb := MobileUiTheme.make_panel_style(
		Color(0.06, 0.075, 0.11, 0.86),
		MobileUiTheme.BORDER_STRONG,
		2, 3, 4, Vector2(3, 3)
	)
	tsb.content_margin_left = 16
	tsb.content_margin_right = 16
	tsb.content_margin_top = 12
	tsb.content_margin_bottom = 12
	tl_card.add_theme_stylebox_override("panel", tsb)
	_inspect_hud.add_child(tl_card)

	var tl_vb := VBoxContainer.new()
	tl_vb.add_theme_constant_override("separation", 6)
	tl_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_card.add_child(tl_vb)

	var tl_top := HBoxContainer.new()
	tl_top.add_theme_constant_override("separation", 10)
	tl_top.alignment = BoxContainer.ALIGNMENT_BEGIN
	tl_top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tl_vb.add_child(tl_top)

	_inspect_cue_name_lbl = Label.new()
	_inspect_cue_name_lbl.add_theme_font_override("font", MobileUiTheme.get_display_italic_font())
	_inspect_cue_name_lbl.add_theme_font_size_override("font_size", 22)
	_inspect_cue_name_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	tl_top.add_child(_inspect_cue_name_lbl)

	var part_pill := PanelContainer.new()
	part_pill.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(MobileUiTheme.CYBER_CYAN, MobileUiTheme.TEXT_DARK))
	_inspect_part_badge_lbl = Label.new()
	_inspect_part_badge_lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	_inspect_part_badge_lbl.add_theme_font_size_override("font_size", 14)
	_inspect_part_badge_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_DARK)
	part_pill.add_child(_inspect_part_badge_lbl)
	tl_top.add_child(part_pill)

	_inspect_lock_chip = PanelContainer.new()
	_inspect_lock_chip.add_theme_stylebox_override("panel", MobileUiTheme.make_skew_tag_style(MobileUiTheme.STREET_ORANGE, MobileUiTheme.TEXT_DARK))
	var lcl := Label.new()
	lcl.text = "已锁定"
	lcl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	lcl.add_theme_font_size_override("font_size", 14)
	lcl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	_inspect_lock_chip.add_child(lcl)
	_inspect_lock_chip.visible = false
	tl_top.add_child(_inspect_lock_chip)

	_inspect_detail_lbl = Label.new()
	_inspect_detail_lbl.add_theme_font_override("font", MobileUiTheme.get_body_font())
	_inspect_detail_lbl.add_theme_font_size_override("font_size", 15)
	_inspect_detail_lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
	_inspect_detail_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inspect_detail_lbl.custom_minimum_size = Vector2(540, 0)
	tl_vb.add_child(_inspect_detail_lbl)

	# Top-Right Navigation Cluster (< Prev | Next > | Return to Rack).
	var tr_bar := HBoxContainer.new()
	tr_bar.name = "InspectTopRightBar"
	tr_bar.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	tr_bar.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	tr_bar.offset_left = -460
	tr_bar.offset_right = -20
	tr_bar.offset_top = 18
	tr_bar.offset_bottom = 66
	tr_bar.alignment = BoxContainer.ALIGNMENT_END
	tr_bar.add_theme_constant_override("separation", 10)
	_inspect_hud.add_child(tr_bar)

	var prev_btn := Button.new()
	prev_btn.text = "< 上一支"
	MobileUiTheme.style_cta_button(prev_btn, "dark", 16)
	prev_btn.custom_minimum_size = Vector2(104, 46)
	prev_btn.pressed.connect(func() -> void: _cycle_cue(-1))
	tr_bar.add_child(prev_btn)

	var next_btn := Button.new()
	next_btn.text = "下一支 >"
	MobileUiTheme.style_cta_button(next_btn, "dark", 16)
	next_btn.custom_minimum_size = Vector2(104, 46)
	next_btn.pressed.connect(func() -> void: _cycle_cue(1))
	tr_bar.add_child(next_btn)

	var back_rack_btn := MobileUiTheme.make_icon_button("cue", "返回球杆架", "cyan", 17)
	back_rack_btn.custom_minimum_size = Vector2(148, 46)
	back_rack_btn.pressed.connect(func() -> void: set_inspect_mode(false))
	tr_bar.add_child(back_rack_btn)

	# Right-Edge Vertical Floating Zoom & Reset Controls (+ / 1.0x / - / 重置).
	var zoom_box := VBoxContainer.new()
	zoom_box.name = "InspectZoomPanel"
	zoom_box.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	zoom_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	zoom_box.offset_left = -82
	zoom_box.offset_right = -20
	zoom_box.offset_top = -124
	zoom_box.offset_bottom = 116
	zoom_box.add_theme_constant_override("separation", 10)
	_inspect_hud.add_child(zoom_box)

	var zin_btn := Button.new()
	zin_btn.text = "+"
	MobileUiTheme.style_cta_button(zin_btn, "dark", 24)
	zin_btn.custom_minimum_size = Vector2(60, 52)
	zin_btn.pressed.connect(func() -> void: set_inspect_zoom(_target_zoom + 0.25))
	zoom_box.add_child(zin_btn)

	var z_pill := PanelContainer.new()
	var zsb := MobileUiTheme.make_panel_style(Color(0.06, 0.08, 0.12, 0.90), MobileUiTheme.CYBER_CYAN, 1, 0, 3, Vector2.ZERO)
	zsb.content_margin_left = 6
	zsb.content_margin_right = 6
	zsb.content_margin_top = 6
	zsb.content_margin_bottom = 6
	z_pill.add_theme_stylebox_override("panel", zsb)
	_inspect_zoom_lbl = Label.new()
	_inspect_zoom_lbl.text = "1.0x"
	_inspect_zoom_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_inspect_zoom_lbl.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	_inspect_zoom_lbl.add_theme_font_size_override("font_size", 15)
	_inspect_zoom_lbl.add_theme_color_override("font_color", MobileUiTheme.CYBER_CYAN)
	z_pill.add_child(_inspect_zoom_lbl)
	zoom_box.add_child(z_pill)

	var zout_btn := Button.new()
	zout_btn.text = "-"
	MobileUiTheme.style_cta_button(zout_btn, "dark", 24)
	zout_btn.custom_minimum_size = Vector2(60, 52)
	zout_btn.pressed.connect(func() -> void: set_inspect_zoom(_target_zoom - 0.25))
	zoom_box.add_child(zout_btn)

	var reset_btn := Button.new()
	reset_btn.text = "重置"
	MobileUiTheme.style_cta_button(reset_btn, "ghost", 15)
	reset_btn.custom_minimum_size = Vector2(60, 44)
	reset_btn.pressed.connect(_reset_inspect_camera)
	zoom_box.add_child(reset_btn)

	# Bottom Compact Console Bar (4 Parts | 3 Quick Tips | Confirm CTA).
	var bot_center := CenterContainer.new()
	bot_center.name = "InspectBottomDock"
	bot_center.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_center.offset_top = -84
	bot_center.offset_bottom = -16
	bot_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inspect_hud.add_child(bot_center)

	var bot_panel := PanelContainer.new()
	var bsb := MobileUiTheme.make_panel_style(
		Color(0.06, 0.075, 0.11, 0.92),
		MobileUiTheme.BORDER_STRONG,
		2, 2, 5, Vector2(4, 4)
	)
	bsb.content_margin_left = 14
	bsb.content_margin_right = 14
	bsb.content_margin_top = 10
	bsb.content_margin_bottom = 10
	bot_panel.add_theme_stylebox_override("panel", bsb)
	bot_center.add_child(bot_panel)

	var bot_hb := HBoxContainer.new()
	bot_hb.add_theme_constant_override("separation", 10)
	bot_hb.alignment = BoxContainer.ALIGNMENT_CENTER
	bot_panel.add_child(bot_hb)

	# 4 Part Preset Switchers (16px bold).
	for pid in INSPECT_PARTS:
		var pbtn := Button.new()
		pbtn.text = str(PART_LABELS.get(pid, pid))
		pbtn.custom_minimum_size = Vector2(118, 48)
		pbtn.pressed.connect(func() -> void: set_inspect_mode(true, pid))
		bot_hb.add_child(pbtn)
		_inspect_part_btns[pid] = pbtn

	bot_hb.add_child(_make_vertical_divider())

	# 3 Quick Tip Swappers (15px bold with leather color icon).
	for tid in EquipmentCatalog.TIP_ORDER:
		var tbtn := Button.new()
		tbtn.text = str(TIP_COMPACT_LABELS.get(tid, tid))
		tbtn.custom_minimum_size = Vector2(88, 48)
		tbtn.icon = _make_tip_swatch_icon(tid, 15)
		tbtn.add_theme_constant_override("h_separation", 6)
		tbtn.pressed.connect(func() -> void: select_tip(tid))
		bot_hb.add_child(tbtn)
		_inspect_tip_btns[tid] = tbtn

	bot_hb.add_child(_make_vertical_divider())

	# Confirm CTA (18px Display Italic).
	_inspect_confirm_btn = MobileUiTheme.make_icon_button("check", "确认装杆", "lime", 18)
	_inspect_confirm_btn.custom_minimum_size = Vector2(150, 48)
	_inspect_confirm_btn.pressed.connect(_on_confirm_pressed)
	bot_hb.add_child(_inspect_confirm_btn)


# ---------------------------------------------------------------------------
# 6. UI Refresh, Layout & 3D Nameplate Projection
# ---------------------------------------------------------------------------
func _on_viewport_resized() -> void:
	if _root == null:
		return
	var vp_sz := _get_viewport_size()
	if _sub_vp != null:
		var sw := maxi(640, int(round(vp_sz.x)))
		var sh := maxi(360, int(round(vp_sz.y)))
		if _sub_vp.size != Vector2i(sw, sh):
			_sub_vp.size = Vector2i(sw, sh)

	if _drawer_panel != null:
		var dw := clampf(vp_sz.x * 0.375, 496.0, 610.0)
		var margin := 14.0
		# Anchor strictly to top+bottom+right edges so autowrap labels can NEVER push CTAs offscreen!
		_drawer_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
		_drawer_panel.offset_left = -dw - margin
		_drawer_panel.offset_right = -margin
		_drawer_panel.offset_top = margin
		_drawer_panel.offset_bottom = -margin

	if _rack_hint_pill != null:
		_rack_hint_pill.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
		_rack_hint_pill.grow_vertical = Control.GROW_DIRECTION_BEGIN
		_rack_hint_pill.offset_left = 20.0
		_rack_hint_pill.offset_bottom = -16.0
		_rack_hint_pill.offset_top = -56.0

	_update_3d_nameplate_positions()


func _refresh_all_ui() -> void:
	if _root == null:
		return

	var cue_profile := EquipmentCatalog.get_cue(_browse_cue_id)
	var cue_vis: Dictionary = cue_profile.get("visual", {})
	var cue_ratings: Dictionary = cue_profile.get("ratings", {})
	var tip_profile := EquipmentCatalog.get_tip(_tip_id)
	var tip_phys: Dictionary = tip_profile.get("physics_overrides", {})

	var r_tip_mm := float(cue_vis.get("tip_radius", 0.0063)) * 2000.0
	var weight_s := str(CUE_WEIGHT_TEXT.get(_browse_cue_id, "19oz"))
	var trait_s := str(CUE_TRAIT_TEXT.get(_browse_cue_id, "标准均衡"))

	# Toggle Overview vs Inspect HUD visibility.
	var show_overview := not _inspect_mode
	if _drawer_panel != null:
		_drawer_panel.visible = show_overview
	if _nameplates_layer != null:
		_nameplates_layer.visible = show_overview
	if _rack_hint_pill != null:
		_rack_hint_pill.visible = show_overview
	if _inspect_hud != null:
		_inspect_hud.visible = _inspect_mode

	# Overview Drawer content.
	if _drawer_context_lbl != null:
		_drawer_context_lbl.text = _context_label
	if _drawer_lock_banner != null:
		_drawer_lock_banner.visible = _locked
	if _drawer_lock_lbl != null:
		_drawer_lock_lbl.text = _lock_reason if not _lock_reason.is_empty() else "本场已锁定配杆 · 可 360° 自由鉴赏"
	if _drawer_cue_name_lbl != null:
		_drawer_cue_name_lbl.text = str(cue_profile.get("name", _browse_cue_id))
	if _drawer_weight_chip != null:
		_drawer_weight_chip.text = weight_s
	if _drawer_diam_chip != null:
		_drawer_diam_chip.text = "%.1fmm 球头" % r_tip_mm
	if _drawer_trait_chip != null:
		_drawer_trait_chip.text = trait_s
	if _drawer_feel_lbl != null:
		_drawer_feel_lbl.text = str(cue_profile.get("feel_summary", ""))

	_set_large_stat_bar_value(_stat_low_deflect, int(cue_ratings.get("low_deflection", 3)), 5)
	_set_large_stat_bar_value(_stat_power, int(cue_ratings.get("power_transfer", 3)), 5)
	_set_large_stat_bar_value(_stat_finesse, int(cue_ratings.get("finesse", 3)), 5)

	var max_off := float(tip_phys.get("max_tip_offset", 0.80))
	var e_tip := float(tip_phys.get("e_tip", 0.72))
	if _drawer_tip_radius_lbl != null:
		_drawer_tip_radius_lbl.text = "最大打点 %.2fR" % max_off
	if _drawer_tip_desc_lbl != null:
		_drawer_tip_desc_lbl.text = str(tip_profile.get("feel_summary", ""))

	# Tip selector button states (drawer + inspect bar).
	for tid in EquipmentCatalog.TIP_ORDER:
		var is_active := (tid == _tip_id)
		var dbtn := _drawer_tip_btns.get(tid) as Button
		if dbtn != null:
			dbtn.disabled = _locked
			_style_selector_button(dbtn, is_active, MobileUiTheme.CYBER_CYAN, 16, _locked)
		var ibtn := _inspect_tip_btns.get(tid) as Button
		if ibtn != null:
			ibtn.disabled = _locked
			_style_selector_button(ibtn, is_active, MobileUiTheme.CYBER_CYAN, 15, _locked)

	# Confirm CTA text (unlocked vs locked).
	var cta_text := "完成鉴赏" if _locked else "确认装杆"
	var cta_variant := "dark" if _locked else "lime"
	if _drawer_confirm_btn != null:
		_drawer_confirm_btn.text = cta_text
		MobileUiTheme.style_cta_button(_drawer_confirm_btn, cta_variant, 20)
	if _inspect_confirm_btn != null:
		_inspect_confirm_btn.text = cta_text
		MobileUiTheme.style_cta_button(_inspect_confirm_btn, cta_variant, 18)

	# Inspect HUD content.
	if _inspect_cue_name_lbl != null:
		_inspect_cue_name_lbl.text = str(cue_profile.get("name", _browse_cue_id))
	if _inspect_part_badge_lbl != null:
		_inspect_part_badge_lbl.text = str(PART_LABELS.get(_inspect_part, "皮头与先角"))
	if _inspect_lock_chip != null:
		_inspect_lock_chip.visible = _locked
	if _inspect_detail_lbl != null:
		match _inspect_part:
			"tip":
				_inspect_detail_lbl.text = "%.1fmm 球头 · %s · 最大打点半径 %.2fR · 弹性 %.2f" % [
					r_tip_mm, str(tip_profile.get("name", "")), max_off, e_tip
				]
			"shaft":
				_inspect_detail_lbl.text = str(CUE_SHAFT_NOTES.get(_browse_cue_id, ""))
			"joint":
				_inspect_detail_lbl.text = str(CUE_JOINT_NOTES.get(_browse_cue_id, ""))
			_:
				_inspect_detail_lbl.text = "全长 1482mm · %s · 单指滑动 360° 翻转 · 双指捏合缩放" % weight_s

	for pid in INSPECT_PARTS:
		var pbtn := _inspect_part_btns.get(pid) as Button
		if pbtn != null:
			_style_selector_button(pbtn, pid == _inspect_part, MobileUiTheme.NEON_LIME, 16, false)

	_refresh_inspect_zoom_label()
	_refresh_nameplate_styles()


func _refresh_inspect_zoom_label() -> void:
	if _inspect_zoom_lbl != null:
		_inspect_zoom_lbl.text = "%.1fx" % _target_zoom


func _refresh_nameplate_styles() -> void:
	for cid in EquipmentCatalog.CUE_ORDER:
		if not _nameplate_cards.has(cid):
			continue
		var card: Dictionary = _nameplate_cards[cid]
		var pc := card["panel"] as PanelContainer
		var bar := card["accent_bar"] as ColorRect
		var nlbl := card["name_lbl"] as Label
		var slbl := card["spec_lbl"] as Label
		var blbl := card["badge_lbl"] as Label
		var is_sel := (cid == _browse_cue_id)
		var is_equipped := (cid == _cue_id)

		if is_sel:
			var sb := MobileUiTheme.make_panel_style(
				Color(0.08, 0.11, 0.14, 0.94),
				MobileUiTheme.NEON_LIME,
				2, 0, 4, Vector2(3, 3)
			)
			sb.content_margin_left = 10
			sb.content_margin_right = 12
			sb.content_margin_top = 8
			sb.content_margin_bottom = 8
			pc.add_theme_stylebox_override("panel", sb)
			bar.color = MobileUiTheme.NEON_LIME
			nlbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME)
			slbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
			if _locked:
				blbl.text = "当前" if is_equipped else "预览"
				blbl.add_theme_color_override("font_color", MobileUiTheme.STREET_ORANGE if is_equipped else MobileUiTheme.CYBER_CYAN)
			else:
				blbl.text = "已选"
				blbl.add_theme_color_override("font_color", MobileUiTheme.NEON_LIME)
		else:
			var sb := MobileUiTheme.make_panel_style(
				Color(0.055, 0.068, 0.095, 0.86),
				MobileUiTheme.BORDER_STRONG,
				1, 0, 4, Vector2(2, 2)
			)
			sb.content_margin_left = 10
			sb.content_margin_right = 12
			sb.content_margin_top = 8
			sb.content_margin_bottom = 8
			pc.add_theme_stylebox_override("panel", sb)
			bar.color = MobileUiTheme.STREET_ORANGE if (_locked and is_equipped) else MobileUiTheme.BORDER_STRONG
			nlbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
			slbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_SECONDARY)
			blbl.text = "锁定" if (_locked and is_equipped) else ""
			blbl.add_theme_color_override("font_color", MobileUiTheme.STREET_ORANGE)


func _update_3d_nameplate_positions() -> void:
	if _camera == null or _nameplates_layer == null or _inspect_mode:
		return
	var vp_sz := _get_viewport_size()
	var stage_right := (_drawer_panel.position.x - 14.0) if _drawer_panel != null else (vp_sz.x * 0.60)
	var base_y_low := vp_sz.y - 148.0
	var base_y_high := base_y_low - 82.0

	for i in range(EquipmentCatalog.CUE_ORDER.size()):
		var cid := EquipmentCatalog.CUE_ORDER[i]
		if not _nameplate_cards.has(cid) or not _cue_slots.has(cid):
			continue
		var card: Dictionary = _nameplate_cards[cid]
		var pc := card["panel"] as PanelContainer
		var slot_root := (_cue_slots[cid] as Dictionary).get("root") as Node3D
		if pc == null or slot_root == null:
			continue

		# Project the cue's lower butt point into screen coordinates.
		var anchor_3d := Vector3(slot_root.position.x, 0.22, slot_root.position.z)
		var proj := _camera.unproject_position(anchor_3d)
		# Convert SubViewport coords to root Control coords (identical when stretch=true).
		var card_w := maxf(pc.size.x, pc.custom_minimum_size.x)
		var card_h := maxf(pc.size.y, pc.custom_minimum_size.y)
		var px := clampf(proj.x - card_w * 0.5, 14.0, maxf(14.0, stage_right - card_w))
		# Stagger alternating slots vertically so adjacent 178px wide large-font cards NEVER overlap!
		var py := base_y_high if (i % 2 == 0) else base_y_low
		py = clampf(py, 24.0, maxf(24.0, vp_sz.y - card_h - 68.0))
		pc.position = Vector2(px, py)


# ---------------------------------------------------------------------------
# 7. Interactive 3D Gesture & Hit-Testing
# ---------------------------------------------------------------------------
func _on_stage_gui_input(event: InputEvent) -> void:
	if not is_open():
		return

	if _inspect_mode:
		_handle_inspect_input(event)
	else:
		_handle_rack_overview_input(event)


func _handle_rack_overview_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and mb.pressed:
			var hit := _hit_test_cue_on_rack(mb.position)
			if not hit.is_empty():
				_on_cue_clicked(hit)
				get_viewport().set_input_as_handled()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			var hit := _hit_test_cue_on_rack(st.position)
			if not hit.is_empty():
				_on_cue_clicked(hit)
				get_viewport().set_input_as_handled()


func _handle_inspect_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_active_touches[st.index] = st.position
			_inspect_vel_yaw = 0.0
			_inspect_vel_pitch = 0.0
			if _active_touches.size() == 2:
				var pts := _active_touches.values()
				_prev_pinch_dist = (pts[0] as Vector2).distance_to(pts[1] as Vector2)
		else:
			_active_touches.erase(st.index)
			_prev_pinch_dist = 0.0
		get_viewport().set_input_as_handled()
		return

	if event is InputEventScreenDrag:
		var sd := event as InputEventScreenDrag
		_active_touches[sd.index] = sd.position
		if _active_touches.size() == 2:
			var pts := _active_touches.values()
			var cur_dist := (pts[0] as Vector2).distance_to(pts[1] as Vector2)
			if _prev_pinch_dist > 12.0 and cur_dist > 12.0:
				var ratio := cur_dist / _prev_pinch_dist
				set_inspect_zoom(_target_zoom * ratio)
			_prev_pinch_dist = cur_dist
		elif _active_touches.size() == 1:
			var dyaw := sd.relative.x * 0.0115
			var dpitch := sd.relative.y * 0.0075
			rotate_inspect(dyaw, dpitch)
			_inspect_vel_yaw = clampf(dyaw * 42.0, -7.0, 7.0)
			_inspect_vel_pitch = clampf(dpitch * 42.0, -4.5, 4.5)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMagnifyGesture:
		var mg := event as InputEventMagnifyGesture
		set_inspect_zoom(_target_zoom * mg.factor)
		get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP and mb.pressed:
			set_inspect_zoom(_target_zoom + 0.14)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN and mb.pressed:
			set_inspect_zoom(_target_zoom - 0.14)
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_LEFT:
			_mouse_dragging = mb.pressed
			if mb.pressed:
				_pointer_down_pos = mb.position
				_last_drag_pos = mb.position
				_pointer_drag_dist = 0.0
				_inspect_vel_yaw = 0.0
				_inspect_vel_pitch = 0.0
			get_viewport().set_input_as_handled()
		return

	if event is InputEventMouseMotion and _mouse_dragging:
		var mm := event as InputEventMouseMotion
		var rel := mm.position - _last_drag_pos
		_last_drag_pos = mm.position
		_pointer_drag_dist += rel.length()
		var dyaw := rel.x * 0.0115
		var dpitch := rel.y * 0.0075
		rotate_inspect(dyaw, dpitch)
		_inspect_vel_yaw = clampf(dyaw * 42.0, -7.0, 7.0)
		_inspect_vel_pitch = clampf(dpitch * 42.0, -4.5, 4.5)
		get_viewport().set_input_as_handled()


func _hit_test_cue_on_rack(screen_pos: Vector2) -> String:
	if _camera == null:
		return ""
	var best_id := ""
	var best_dist := 46.0
	for cid in EquipmentCatalog.CUE_ORDER:
		if not _cue_slots.has(cid):
			continue
		var slot_root := (_cue_slots[cid] as Dictionary).get("root") as Node3D
		if slot_root == null or not slot_root.visible:
			continue
		var p_top := slot_root.global_position + Vector3(0.0, CUE_HALF_LENGTH, 0.0)
		var p_bot := slot_root.global_position - Vector3(0.0, CUE_HALF_LENGTH, 0.0)
		var s_top := _camera.unproject_position(p_top)
		var s_bot := _camera.unproject_position(p_bot)
		var d := _point_to_segment_dist(screen_pos, s_top, s_bot)
		if d < best_dist:
			best_dist = d
			best_id = cid
	return best_id


func _on_cue_clicked(cue_id: String) -> void:
	if cue_id == _browse_cue_id:
		set_inspect_mode(true, "tip")
	else:
		select_cue(cue_id)


func _cycle_cue(step: int) -> void:
	var idx := EquipmentCatalog.CUE_ORDER.find(_browse_cue_id)
	if idx < 0:
		idx = 0
	var next_idx := posmod(idx + step, EquipmentCatalog.CUE_ORDER.size())
	select_cue(EquipmentCatalog.CUE_ORDER[next_idx])


func _reset_inspect_camera() -> void:
	_target_zoom = 1.0
	_inspect_zoom = 1.0
	_inspect_yaw = 0.0
	_inspect_pitch = 0.0
	_inspect_vel_yaw = 0.0
	_inspect_vel_pitch = 0.0
	_refresh_inspect_zoom_label()


func _on_confirm_pressed() -> void:
	if _locked:
		close_showroom()
		return
	var final_cue := _cue_id
	var final_tip := _tip_id
	loadout_confirmed.emit(final_cue, final_tip)
	close_showroom()


# ---------------------------------------------------------------------------
# 8. UI Helper Factories (Mobile-First >= 14px Typography)
# ---------------------------------------------------------------------------
func _make_spec_chip(parent: HBoxContainer, accent: Color) -> Label:
	var pc := PanelContainer.new()
	var sb := MobileUiTheme.make_panel_style(
		MobileUiTheme.BG_ELEVATED.lerp(accent, 0.14),
		accent,
		1, 0, 3, Vector2.ZERO
	)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	pc.add_theme_stylebox_override("panel", sb)
	var lbl := Label.new()
	lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.add_theme_color_override("font_color", accent.lightened(0.20))
	pc.add_child(lbl)
	parent.add_child(pc)
	return lbl


func _make_large_stat_bar(parent: VBoxContainer, label_text: String, fill_color: Color) -> Dictionary:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	parent.add_child(row)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.custom_minimum_size = Vector2(84, 0)
	lbl.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	lbl.add_theme_font_size_override("font_size", 17)
	lbl.add_theme_color_override("font_color", MobileUiTheme.TEXT_PRIMARY)
	row.add_child(lbl)

	var bar_box := HBoxContainer.new()
	bar_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_box.add_theme_constant_override("separation", 5)
	bar_box.custom_minimum_size = Vector2(120, 18)
	row.add_child(bar_box)

	var segs: Array[Panel] = []
	for _i in range(5):
		var seg := Panel.new()
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		seg.size_flags_vertical = Control.SIZE_EXPAND_FILL
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar_box.add_child(seg)
		segs.append(seg)

	var num_lbl := Label.new()
	num_lbl.custom_minimum_size = Vector2(46, 0)
	num_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	num_lbl.add_theme_font_override("font", MobileUiTheme.get_mono_num_font())
	num_lbl.add_theme_font_size_override("font_size", 16)
	num_lbl.add_theme_color_override("font_color", fill_color)
	row.add_child(num_lbl)

	var sb_on := StyleBoxFlat.new()
	sb_on.bg_color = fill_color
	sb_on.border_color = fill_color.lightened(0.35)
	sb_on.border_width_top = 1
	sb_on.set_corner_radius_all(2)
	sb_on.corner_detail = 1
	sb_on.skew = Vector2(0.18, 0.0)

	var sb_off := StyleBoxFlat.new()
	sb_off.bg_color = MobileUiTheme.BG_VOID
	sb_off.border_color = MobileUiTheme.BORDER_SUBTLE
	sb_off.set_border_width_all(1)
	sb_off.set_corner_radius_all(2)
	sb_off.corner_detail = 1
	sb_off.skew = Vector2(0.18, 0.0)

	return {
		"segs": segs,
		"num_lbl": num_lbl,
		"sb_on": sb_on,
		"sb_off": sb_off,
	}


func _set_large_stat_bar_value(bar: Dictionary, val: int, max_val: int) -> void:
	if bar.is_empty():
		return
	var segs: Array = bar["segs"]
	var clamped := clampi(val, 0, max_val)
	for i in range(segs.size()):
		var p := segs[i] as Panel
		if p != null:
			p.add_theme_stylebox_override("panel", bar["sb_on"] if i < clamped else bar["sb_off"])
	var nl := bar["num_lbl"] as Label
	if nl != null:
		nl.text = "%d/%d" % [clamped, max_val]


func _style_selector_button(btn: Button, active: bool, accent: Color, font_size: int, is_disabled: bool) -> void:
	var bg := MobileUiTheme.BG_ELEVATED.lerp(accent, 0.20) if active else MobileUiTheme.BG_CARD
	var border := accent if active else MobileUiTheme.BORDER_STRONG
	var fg := accent.lightened(0.18) if active else MobileUiTheme.TEXT_SECONDARY
	if is_disabled and not active:
		bg = Color("10131B")
		border = Color("222838")
		fg = Color("5A657A")

	var sb := MobileUiTheme.make_panel_style(bg, border, 2 if active else 1, 0, 4, Vector2(2, 2) if active else Vector2.ZERO)
	if active:
		sb.border_width_bottom = 3
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8

	var sb_hover := sb.duplicate() as StyleBoxFlat
	sb_hover.bg_color = bg.lightened(0.08)
	sb_hover.border_color = accent

	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sb_hover)
	btn.add_theme_stylebox_override("pressed", sb_hover)
	btn.add_theme_stylebox_override("disabled", sb)
	btn.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	btn.add_theme_font_override("font", MobileUiTheme.get_bold_font())
	btn.add_theme_font_size_override("font_size", font_size)
	btn.add_theme_color_override("font_color", fg)
	btn.add_theme_color_override("font_hover_color", MobileUiTheme.TEXT_PRIMARY)
	btn.add_theme_color_override("font_pressed_color", accent)
	btn.add_theme_color_override("font_disabled_color", fg)
	btn.add_theme_color_override("icon_normal_color", Color.WHITE)
	btn.add_theme_color_override("icon_hover_color", Color.WHITE)
	btn.add_theme_color_override("icon_pressed_color", Color.WHITE)
	btn.add_theme_color_override("icon_disabled_color", Color(1, 1, 1, 0.75))


func _make_tip_swatch_icon(tip_id: String, px: int = 16) -> ImageTexture:
	var tip_profile := EquipmentCatalog.get_tip(tip_id)
	var col: Color = (tip_profile.get("visual", {}) as Dictionary).get("color", Color(0.22, 0.44, 0.66))
	var img := Image.create(px, px, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var c := float(px - 1) * 0.5
	var rad := c - 1.0
	for y in range(px):
		for x in range(px):
			var dx := float(x) - c
			var dy := float(y) - c
			var d := sqrt(dx * dx + dy * dy)
			if d <= rad + 0.6:
				var a := clampf((rad + 0.6 - d) / 1.1, 0.0, 1.0)
				if d > rad - 1.4:
					img.set_pixel(x, y, Color(0.92, 0.96, 1.0, a * 0.90))
				else:
					var hi := clampf(1.0 - ((dx + rad * 0.35) * (dx + rad * 0.35) + (dy + rad * 0.35) * (dy + rad * 0.35)) / (rad * rad * 0.8), 0.0, 1.0)
					var shade := col.lightened(hi * 0.45)
					img.set_pixel(x, y, Color(shade.r, shade.g, shade.b, a))
	return ImageTexture.create_from_image(img)


func _make_neon_divider() -> ColorRect:
	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(0, 2)
	div.color = Color(0.20, 0.25, 0.35, 0.80)
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return div


func _make_vertical_divider() -> ColorRect:
	var div := ColorRect.new()
	div.custom_minimum_size = Vector2(2, 34)
	div.color = Color(0.25, 0.31, 0.42, 0.85)
	div.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return div


func _get_viewport_size() -> Vector2:
	var vp := get_viewport()
	if vp != null:
		var sz := vp.get_visible_rect().size
		if sz.x > 10.0 and sz.y > 10.0:
			return sz
	return Vector2(1440.0, 810.0)


static func _point_to_segment_dist(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq < 1e-6:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)
