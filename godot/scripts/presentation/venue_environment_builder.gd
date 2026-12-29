class_name VenueEnvironmentBuilder
extends RefCounted

## Builds 5 distinct 3D Chinese 8-Ball hall architectural environments and an
## upgraded tournament-grade Overhead Pro Light Fixture.
##
## Mobile Vulkan 60 FPS Guarantees (AGENTS.md):
## - ZERO added Light3D nodes and ZERO shadow-casting lights.
## - ZERO GPUParticles3D.
## - 100% SHADOW_CASTING_SETTING_OFF on all static hall & fixture meshes.
## - Merged ArrayMesh geometry grouped by material (~12 draw calls for entire hall).
## - ReflectionProbe bounds untouched (managed strictly by TableBuilder).

const TABLE_TEX_DIR := "res://assets/textures/table/"
const EQUIP_TEX_DIR := "res://assets/textures/equipment/"

const DEFAULT_VENUE_ID := "tour_2"

const ROOM_HX := 5.60
const ROOM_HZ := 4.50
const FLOOR_Y := -0.78
const CEIL_Y := 3.65
const CANOPY_Y := 1.29

const VENUE_ORDER: Array[String] = [
	"tour_1",
	"tour_2",
	"tour_3",
	"tour_4",
	"tour_5",
]

const VENUE_ALIASES := {
	"tour_1": "tour_1",
	"tour_1_casual": "tour_1",
	"club_casual": "tour_1",
	"casual": "tour_1",
	"street": "tour_1",
	"1": "tour_1",

	"tour_2": "tour_2",
	"tour_2_xingpai": "tour_2",
	"xingpai_pro": "tour_2",
	"xingpai": "tour_2",
	"classic": "tour_2",
	"default": "tour_2",
	"club": "tour_2",
	"2": "tour_2",

	"tour_3": "tour_3",
	"tour_3_joy_fast": "tour_3",
	"joy_fast": "tour_3",
	"joy": "tour_3",
	"fast": "tour_3",
	"arena": "tour_3",
	"3": "tour_3",

	"tour_4": "tour_4",
	"tour_4_vintage_nap": "tour_4",
	"vintage_nap": "tour_4",
	"vintage": "tour_4",
	"gentleman": "tour_4",
	"4": "tour_4",

	"tour_5": "tour_5",
	"tour_5_masters_final": "tour_5",
	"masters_final": "tour_5",
	"masters": "tour_5",
	"final": "tour_5",
	"championship": "tour_5",
	"5": "tour_5",
}

const VENUE_SPECS := {
	"tour_1": {
		"id": "tour_1",
		"name": "红星街边休闲厅",
		"style": "street_neon",
		"pattern_mode": 0,
		"wall_base": Color(0.40, 0.165, 0.135),
		"wall_dark": Color(0.17, 0.082, 0.072),
		"wall_roughness": 0.88,
		"wash_primary": Color(1.0, 0.48, 0.16),
		"wash_secondary": Color(0.58, 0.96, 0.20),
		"wash_strength": 0.34,
		"cove_strength": 0.30,
		"ceil_base": Color(0.13, 0.14, 0.125),
		"ceil_cove": Color(0.96, 0.48, 0.18),
		"floor_tint": Color(0.76, 0.78, 0.70),
		"dado_color": Color(0.19, 0.25, 0.18),
		"dado_use_wood_tex": false,
		"dado_roughness": 0.70,
		"struct_color": Color(0.15, 0.165, 0.165),
		"struct_roughness": 0.52,
		"struct_metallic": 0.52,
		"metal_color": Color(0.72, 0.60, 0.42),
		"metal_roughness": 0.34,
		"metal_metallic": 0.82,
		"sign_color": Color(0.12, 0.14, 0.125),
		"accent_primary": Color(1.0, 0.46, 0.12),
		"accent_primary_energy": 2.05,
		"accent_secondary": Color(0.64, 1.0, 0.22),
		"accent_secondary_energy": 1.85,
		"canopy_body": Color(0.11, 0.12, 0.125),
		"canopy_trim": Color(0.78, 0.56, 0.34),
		"canopy_accent": Color(1.0, 0.48, 0.15),
		"canopy_accent_energy": 1.65,
		"diffuser_color": Color(1.0, 0.94, 0.84),
		"diffuser_energy": 2.95,
		"spot_color": Color(1.0, 0.95, 0.88),
	},
	"tour_2": {
		"id": "tour_2",
		"name": "星牌标准俱乐部",
		"style": "xingpai_club",
		"pattern_mode": 1,
		"wall_base": Color(0.225, 0.215, 0.230),
		"wall_dark": Color(0.125, 0.118, 0.132),
		"wall_roughness": 0.82,
		"wash_primary": Color(1.0, 0.84, 0.56),
		"wash_secondary": Color(0.92, 0.76, 0.50),
		"wash_strength": 0.34,
		"cove_strength": 0.30,
		"ceil_base": Color(0.12, 0.125, 0.145),
		"ceil_cove": Color(1.0, 0.84, 0.58),
		"floor_tint": Color(0.92, 0.93, 0.95),
		"dado_color": Color(0.96, 0.88, 0.80),
		"dado_use_wood_tex": true,
		"dado_roughness": 0.42,
		"struct_color": Color(0.24, 0.16, 0.12),
		"struct_roughness": 0.46,
		"struct_metallic": 0.10,
		"metal_color": Color(0.90, 0.78, 0.50),
		"metal_roughness": 0.24,
		"metal_metallic": 0.86,
		"sign_color": Color(0.24, 0.16, 0.115),
		"accent_primary": Color(1.0, 0.85, 0.58),
		"accent_primary_energy": 1.75,
		"accent_secondary": Color(0.98, 0.82, 0.52),
		"accent_secondary_energy": 1.48,
		"canopy_body": Color(0.10, 0.105, 0.120),
		"canopy_trim": Color(0.90, 0.78, 0.50),
		"canopy_accent": Color(1.0, 0.84, 0.58),
		"canopy_accent_energy": 1.45,
		"diffuser_color": Color(1.0, 0.96, 0.90),
		"diffuser_energy": 3.00,
		"spot_color": Color(1.0, 0.96, 0.91),
	},
	"tour_3": {
		"id": "tour_3",
		"name": "大师快呢竞赛馆",
		"style": "joy_arena",
		"pattern_mode": 2,
		"wall_base": Color(0.175, 0.215, 0.285),
		"wall_dark": Color(0.095, 0.120, 0.168),
		"wall_roughness": 0.76,
		"wash_primary": Color(0.18, 0.58, 1.0),
		"wash_secondary": Color(0.24, 0.86, 1.0),
		"wash_strength": 0.34,
		"cove_strength": 0.32,
		"ceil_base": Color(0.10, 0.125, 0.170),
		"ceil_cove": Color(0.22, 0.70, 1.0),
		"floor_tint": Color(0.76, 0.85, 0.98),
		"dado_color": Color(0.145, 0.180, 0.245),
		"dado_use_wood_tex": false,
		"dado_roughness": 0.52,
		"struct_color": Color(0.155, 0.185, 0.235),
		"struct_roughness": 0.42,
		"struct_metallic": 0.48,
		"metal_color": Color(0.80, 0.86, 0.92),
		"metal_roughness": 0.22,
		"metal_metallic": 0.90,
		"sign_color": Color(0.11, 0.15, 0.22),
		"accent_primary": Color(0.18, 0.60, 1.0),
		"accent_primary_energy": 2.15,
		"accent_secondary": Color(0.30, 0.90, 1.0),
		"accent_secondary_energy": 1.95,
		"canopy_body": Color(0.11, 0.130, 0.165),
		"canopy_trim": Color(0.80, 0.86, 0.92),
		"canopy_accent": Color(0.26, 0.84, 1.0),
		"canopy_accent_energy": 1.85,
		"diffuser_color": Color(0.94, 0.98, 1.0),
		"diffuser_energy": 3.05,
		"spot_color": Color(0.95, 0.98, 1.0),
	},
	"tour_4": {
		"id": "tour_4",
		"name": "复古绒呢紧袋馆",
		"style": "vintage_parlor",
		"pattern_mode": 3,
		"wall_base": Color(0.120, 0.300, 0.235),
		"wall_dark": Color(0.060, 0.165, 0.128),
		"wall_roughness": 0.90,
		"wash_primary": Color(1.0, 0.74, 0.36),
		"wash_secondary": Color(0.94, 0.66, 0.30),
		"wash_strength": 0.34,
		"cove_strength": 0.28,
		"ceil_base": Color(0.098, 0.130, 0.112),
		"ceil_cove": Color(0.96, 0.70, 0.34),
		"floor_tint": Color(0.72, 0.80, 0.73),
		"dado_color": Color(0.74, 0.60, 0.48),
		"dado_use_wood_tex": true,
		"dado_roughness": 0.46,
		"struct_color": Color(0.21, 0.135, 0.095),
		"struct_roughness": 0.46,
		"struct_metallic": 0.08,
		"metal_color": Color(0.88, 0.70, 0.34),
		"metal_roughness": 0.26,
		"metal_metallic": 0.88,
		"sign_color": Color(0.10, 0.23, 0.18),
		"accent_primary": Color(1.0, 0.75, 0.36),
		"accent_primary_energy": 2.00,
		"accent_secondary": Color(1.0, 0.88, 0.58),
		"accent_secondary_energy": 2.20,
		"canopy_body": Color(0.125, 0.098, 0.078),
		"canopy_trim": Color(0.88, 0.70, 0.34),
		"canopy_accent": Color(1.0, 0.75, 0.36),
		"canopy_accent_energy": 1.55,
		"diffuser_color": Color(1.0, 0.93, 0.82),
		"diffuser_energy": 2.90,
		"spot_color": Color(1.0, 0.94, 0.85),
	},
	"tour_5": {
		"id": "tour_5",
		"name": "终极荣耀大师厅",
		"style": "masters_final",
		"pattern_mode": 4,
		"wall_base": Color(0.115, 0.125, 0.168),
		"wall_dark": Color(0.058, 0.064, 0.092),
		"wall_roughness": 0.72,
		"wash_primary": Color(1.0, 0.76, 0.26),
		"wash_secondary": Color(0.85, 0.74, 0.48),
		"wash_strength": 0.28,
		"cove_strength": 0.30,
		"ceil_base": Color(0.085, 0.092, 0.120),
		"ceil_cove": Color(1.0, 0.76, 0.28),
		"floor_tint": Color(0.70, 0.68, 0.66),
		"dado_color": Color(0.115, 0.122, 0.155),
		"dado_use_wood_tex": false,
		"dado_roughness": 0.42,
		"struct_color": Color(0.125, 0.132, 0.168),
		"struct_roughness": 0.36,
		"struct_metallic": 0.44,
		"metal_color": Color(0.96, 0.78, 0.36),
		"metal_roughness": 0.20,
		"metal_metallic": 0.92,
		"sign_color": Color(0.095, 0.102, 0.135),
		"accent_primary": Color(1.0, 0.76, 0.24),
		"accent_primary_energy": 2.25,
		"accent_secondary": Color(1.0, 0.90, 0.60),
		"accent_secondary_energy": 2.05,
		"canopy_body": Color(0.095, 0.100, 0.125),
		"canopy_trim": Color(0.96, 0.78, 0.36),
		"canopy_accent": Color(1.0, 0.78, 0.28),
		"canopy_accent_energy": 2.00,
		"diffuser_color": Color(1.0, 0.97, 0.90),
		"diffuser_energy": 3.10,
		"spot_color": Color(1.0, 0.96, 0.89),
	},
}

static var _wall_shader_cache: Shader = null
static var _ceiling_shader_cache: Shader = null
static var _diffuser_shader_cache: Shader = null
static var _emissive_shader_cache: Shader = null


static func normalize_venue_id(raw_id: String) -> String:
	var key := raw_id.strip_edges().to_lower()
	if VENUE_ALIASES.has(key):
		return str(VENUE_ALIASES[key])
	return DEFAULT_VENUE_ID


static func venue_id_for_table_id(table_id: String) -> String:
	return normalize_venue_id(table_id)


static func is_valid_venue_id(raw_id: String) -> bool:
	return VENUE_ALIASES.has(raw_id.strip_edges().to_lower())


static func get_all_venue_ids() -> Array[String]:
	return VENUE_ORDER.duplicate()


static func get_venue_spec(venue_id: String) -> Dictionary:
	var cid := normalize_venue_id(venue_id)
	return (VENUE_SPECS[cid] as Dictionary).duplicate(true)


static func get_spot_tint(venue_id: String) -> Color:
	var cid := normalize_venue_id(venue_id)
	var spec: Dictionary = VENUE_SPECS[cid]
	return spec.get("spot_color", Color(1.0, 0.96, 0.91))


static func get_floor_tint(venue_id: String) -> Color:
	var cid := normalize_venue_id(venue_id)
	var spec: Dictionary = VENUE_SPECS[cid]
	return spec.get("floor_tint", Color(0.92, 0.93, 0.95))


static func build_lounge_enclosure(
	lounge: Node3D,
	venue_id: String,
	wood_mat: Material = null
) -> String:
	var cid := normalize_venue_id(venue_id)
	var spec: Dictionary = VENUE_SPECS[cid]
	_clear_children(lounge)

	var wall_mat := _make_wall_material(spec)
	var ceil_mat := _make_ceiling_material(spec)
	var dado_mat := _make_dado_material(spec, wood_mat)
	var struct_mat := _make_standard_mat(
		spec["struct_color"],
		float(spec["struct_roughness"]),
		float(spec["struct_metallic"]),
		0.14,
		0.34
	)
	var metal_mat := _make_standard_mat(
		spec["metal_color"],
		float(spec["metal_roughness"]),
		float(spec["metal_metallic"]),
		0.24,
		0.26
	)
	var sign_mat := _make_standard_mat(spec["sign_color"], 0.56, 0.18, 0.12, 0.30)
	var cue_shaft_mat := _make_standard_mat(Color(0.88, 0.79, 0.64), 0.34, 0.02, 0.16, 0.26)
	var accent_primary_mat := _make_emissive_mat(spec["accent_primary"], float(spec["accent_primary_energy"]))
	var accent_secondary_mat := _make_emissive_mat(spec["accent_secondary"], float(spec["accent_secondary_energy"]))

	# 1. Single-sided inward-facing perimeter ceiling & 4 walls (preserves exact smoke_test node names).
	var wall_h := CEIL_Y - FLOOR_Y
	var wall_cy := (CEIL_Y + FLOOR_Y) * 0.5

	var ceil_pm := PlaneMesh.new()
	ceil_pm.size = Vector2(ROOM_HX * 2.0, ROOM_HZ * 2.0)
	var ceil_mi := MeshInstance3D.new()
	ceil_mi.name = "LoungeCeiling"
	ceil_mi.mesh = ceil_pm
	ceil_mi.position = Vector3(0.0, CEIL_Y, 0.0)
	ceil_mi.rotation_degrees = Vector3(180.0, 0.0, 0.0)
	ceil_mi.material_override = ceil_mat
	ceil_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lounge.add_child(ceil_mi)

	var wall_specs := [
		["WallNorth", Vector2(ROOM_HX * 2.0, wall_h), Vector3(0.0, wall_cy, -ROOM_HZ), Vector3(90.0, 0.0, 0.0)],
		["WallSouth", Vector2(ROOM_HX * 2.0, wall_h), Vector3(0.0, wall_cy, ROOM_HZ), Vector3(-90.0, 0.0, 0.0)],
		["WallWest", Vector2(wall_h, ROOM_HZ * 2.0), Vector3(-ROOM_HX, wall_cy, 0.0), Vector3(0.0, 0.0, -90.0)],
		["WallEast", Vector2(wall_h, ROOM_HZ * 2.0), Vector3(ROOM_HX, wall_cy, 0.0), Vector3(0.0, 0.0, 90.0)],
	]
	for ws in wall_specs:
		var pm := PlaneMesh.new()
		pm.size = ws[1] as Vector2
		var wmi := MeshInstance3D.new()
		wmi.name = str(ws[0])
		wmi.mesh = pm
		wmi.position = ws[2] as Vector3
		wmi.rotation_degrees = ws[3] as Vector3
		wmi.material_override = wall_mat
		wmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lounge.add_child(wmi)

	# 2. Merged architectural SurfaceTool builders (minimizes Mobile Vulkan draw calls!).
	var st_dado := SurfaceTool.new()
	var st_struct := SurfaceTool.new()
	var st_metal := SurfaceTool.new()
	var st_shaft := SurfaceTool.new()
	var st_sign := SurfaceTool.new()
	var st_acc1 := SurfaceTool.new()
	var st_acc2 := SurfaceTool.new()
	for st in [st_dado, st_struct, st_metal, st_shaft, st_sign, st_acc1, st_acc2]:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var style := str(spec.get("style", "xingpai_club"))

	# 2a. Grounded arena carpet border frame & perimeter dado/wainscot/frieze/rafters.
	_build_floor_runner_border(st_struct, st_metal, st_acc1, style)
	_build_common_wall_architecture(st_dado, st_struct, st_metal, st_acc1, style)
	_build_wall_cue_racks(st_dado, st_struct, st_metal, st_shaft, style)
	_build_perimeter_ceiling_architecture(st_struct, st_metal, st_acc1, style)

	# 2b. Venue-specific signature wall bays, lighting fixtures & sculptural pilasters.
	match style:
		"street_neon":
			_build_tour1_street_details(st_struct, st_metal, st_sign, st_acc1, st_acc2)
		"xingpai_club":
			_build_tour2_xingpai_details(st_dado, st_struct, st_metal, st_sign, st_acc1, st_acc2)
		"joy_arena":
			_build_tour3_joy_details(st_struct, st_metal, st_sign, st_acc1, st_acc2)
		"vintage_parlor":
			_build_tour4_vintage_details(st_dado, st_struct, st_metal, st_sign, st_acc1, st_acc2)
		"masters_final":
			_build_tour5_masters_details(st_struct, st_metal, st_sign, st_acc1, st_acc2)

	# 3. Commit merged meshes (strictly SHADOW_CASTING_SETTING_OFF).
	_commit_mesh_if_nonempty(lounge, "VenueDadoWood", st_dado, dado_mat)
	_commit_mesh_if_nonempty(lounge, "VenueStructure", st_struct, struct_mat)
	_commit_mesh_if_nonempty(lounge, "VenueMetalTrim", st_metal, metal_mat)
	_commit_mesh_if_nonempty(lounge, "VenueCueShafts", st_shaft, cue_shaft_mat)
	_commit_mesh_if_nonempty(lounge, "VenueSignBoard", st_sign, sign_mat)
	_commit_mesh_if_nonempty(lounge, "VenueAccentPrimary", st_acc1, accent_primary_mat)
	_commit_mesh_if_nonempty(lounge, "VenueAccentSecondary", st_acc2, accent_secondary_mat)

	return cid


static func build_overhead_fixture(
	canopy_root: Node3D,
	hx: float,
	_hz: float,
	venue_id: String
) -> String:
	var cid := normalize_venue_id(venue_id)
	var spec: Dictionary = VENUE_SPECS[cid]
	_clear_children(canopy_root)
	canopy_root.position = Vector3(0.0, CANOPY_Y, 0.0)

	var body_mat := _make_standard_mat(spec["canopy_body"], 0.34, 0.78, 0.14, 0.30)
	var trim_mat := _make_standard_mat(spec["canopy_trim"], 0.24, 0.88, 0.26, 0.28)
	var rod_mat := _make_standard_mat(Color(0.14, 0.15, 0.17), 0.30, 0.85, 0.12, 0.26)
	var accent_mat := _make_emissive_mat(spec["canopy_accent"], float(spec["canopy_accent_energy"]))
	var diffuser_mat := _make_diffuser_material(spec["diffuser_color"], float(spec["diffuser_energy"]))

	var st_body := SurfaceTool.new()
	var st_trim := SurfaceTool.new()
	var st_rods := SurfaceTool.new()
	var st_accent := SurfaceTool.new()
	for st in [st_body, st_trim, st_rods, st_accent]:
		st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# Tournament-scale beveled trapezoid hood (~2.14m x 0.64m over a 2.54m x 1.27m 9ft table).
	# Bottom lip rests at y = CANOPY_Y - 0.056 = 1.234m (strictly above 1.20m aim-camera auto-hide line!).
	var bot_len := hx * 1.68
	var bot_wid := 0.64
	var top_len := bot_len - 0.30
	var top_wid := 0.42
	var y_bot := -0.056
	var y_top := 0.064
	var bezel_w := 0.054
	var recess_h := 0.048

	# 1. Hollow beveled trapezoidal light hood (outer sloped skirts, bottom bezel flange, inner reflector walls, top cap).
	_append_hollow_trapezoid_hood(
		st_body,
		Vector2(bot_len, bot_wid),
		Vector2(top_len, top_wid),
		Vector2(bot_len - bezel_w * 2.0, bot_wid - bezel_w * 2.0),
		y_bot,
		y_top,
		recess_h
	)

	# 3 matte-dark transverse anti-glare louvers splitting diffuser into 4 crisp tournament LED bays.
	var inner_len := bot_len - bezel_w * 2.0
	var inner_wid := bot_wid - bezel_w * 2.0
	for lx_frac in [-0.25, 0.0, 0.25]:
		var lx := inner_len * float(lx_frac)
		_append_box(
			st_body,
			Vector3(lx, y_bot + recess_h * 0.46, 0.0),
			Vector3(0.024, recess_h * 0.86, inner_wid + 0.008)
		)
	# Thin longitudinal spine louver along center for architectural rigidity.
	_append_box(
		st_body,
		Vector3(0.0, y_bot + recess_h * 0.62, 0.0),
		Vector3(inner_len + 0.008, 0.016, 0.015)
	)

	# Sleek top heat-sink ribs on upper hood deck.
	for rz in [-0.11, 0.0, 0.11]:
		_append_box(
			st_body,
			Vector3(0.0, y_top + 0.013, float(rz)),
			Vector3(top_len * 0.84, 0.026, 0.022)
		)

	# 2. Venue-themed metallic outer trim frame around lower trapezoid edge + top crown ring.
	var trim_t := 0.018
	var trim_h := 0.020
	for sz in [-1.0, 1.0]:
		_append_box(
			st_trim,
			Vector3(0.0, y_bot + trim_h * 0.5, float(sz) * (bot_wid * 0.5 + trim_t * 0.35)),
			Vector3(bot_len + trim_t * 1.4, trim_h, trim_t)
		)
		_append_box(
			st_trim,
			Vector3(0.0, y_top - 0.008, float(sz) * (top_wid * 0.5 + 0.006)),
			Vector3(top_len + 0.014, 0.016, 0.014)
		)
	for sx in [-1.0, 1.0]:
		_append_box(
			st_trim,
			Vector3(float(sx) * (bot_len * 0.5 + trim_t * 0.35), y_bot + trim_h * 0.5, 0.0),
			Vector3(trim_t, trim_h, bot_wid + trim_t * 0.7)
		)
		_append_box(
			st_trim,
			Vector3(float(sx) * (top_len * 0.5 + 0.006), y_top - 0.008, 0.0),
			Vector3(0.014, 0.016, top_wid + 0.014)
		)

	# 3. Subtle venue-tinted emissive pinstripe right along the mid-skirt of the trapezoid hood.
	var mid_y := lerpf(y_bot, y_top, 0.44)
	var mid_len := lerpf(bot_len, top_len, 0.44)
	var mid_wid := lerpf(bot_wid, top_wid, 0.44)
	for sz in [-1.0, 1.0]:
		_append_box(
			st_accent,
			Vector3(0.0, mid_y, float(sz) * (mid_wid * 0.5 + 0.007)),
			Vector3(mid_len * 0.92, 0.012, 0.010)
		)
	for sx in [-1.0, 1.0]:
		_append_box(
			st_accent,
			Vector3(float(sx) * (mid_len * 0.5 + 0.007), mid_y, 0.0),
			Vector3(0.010, 0.012, mid_wid * 0.84)
		)

	# 4. Twin vertical steel suspension rods + collars + subtle dark upper ceiling mount I-beam.
	# Attached to OverheadCanopy so set_overhead_fixture_visible(false) hides everything cleanly in TOP_DOWN!
	var ceil_local_y := CEIL_Y - CANOPY_Y
	var beam_local_y := ceil_local_y - 0.12
	var rod_xs := [-0.70, 0.70]
	for rx_v in rod_xs:
		var rx := float(rx_v)
		_append_cylinder(st_rods, Vector3(rx, y_top, 0.0), Vector3(rx, beam_local_y, 0.0), 0.013, 0.013, 10)
		# Lower flanged collar on hood top.
		_append_cylinder(st_trim, Vector3(rx, y_top, 0.0), Vector3(rx, y_top + 0.046, 0.0), 0.034, 0.025, 12)
		# Mid-height architectural turnbuckle sleeve on suspension rod.
		var mid_rod_y := lerpf(y_top, beam_local_y, 0.42)
		_append_cylinder(st_trim, Vector3(rx, mid_rod_y - 0.04, 0.0), Vector3(rx, mid_rod_y + 0.04, 0.0), 0.020, 0.020, 10)
		# Upper mounting canopy rose plate at structural ceiling beam.
		_append_cylinder(st_trim, Vector3(rx, beam_local_y - 0.045, 0.0), Vector3(rx, beam_local_y + 0.02, 0.0), 0.038, 0.052, 12)
		# Slim lateral stabilizer diagonal struts near hood attachment.
		for sz in [-1.0, 1.0]:
			_append_cylinder(
				st_rods,
				Vector3(rx, y_top + 0.014, float(sz) * 0.145),
				Vector3(rx, y_top + 0.21, 0.0),
				0.006,
				0.006,
				6
			)

	# Subtle dark upper structural mounting beam directly above the twin rods (visual ceiling tie-in).
	_append_box(st_body, Vector3(0.0, beam_local_y + 0.04, 0.0), Vector3(bot_len + 0.62, 0.12, 0.15))
	_append_box(st_body, Vector3(0.0, beam_local_y - 0.024, 0.0), Vector3(bot_len + 0.72, 0.024, 0.24))
	_append_box(st_body, Vector3(0.0, beam_local_y + 0.104, 0.0), Vector3(bot_len + 0.72, 0.024, 0.24))

	_commit_mesh_if_nonempty(canopy_root, "FixtureHousing", st_body, body_mat)
	_commit_mesh_if_nonempty(canopy_root, "FixtureTrim", st_trim, trim_mat)
	_commit_mesh_if_nonempty(canopy_root, "FixtureSuspension", st_rods, rod_mat)
	_commit_mesh_if_nonempty(canopy_root, "FixtureAccentGlow", st_accent, accent_mat)

	# 5. Recessed frosted softbox diffuser panel facing downward (-Y).
	var diff_pm := PlaneMesh.new()
	diff_pm.size = Vector2(inner_len - 0.008, inner_wid - 0.008)
	var diff_mi := MeshInstance3D.new()
	diff_mi.name = "FixtureDiffuser"
	diff_mi.mesh = diff_pm
	diff_mi.position = Vector3(0.0, y_bot + recess_h - 0.004, 0.0)
	diff_mi.rotation_degrees = Vector3(180.0, 0.0, 0.0)
	diff_mi.material_override = diffuser_mat
	diff_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	canopy_root.add_child(diff_mi)

	return cid


# ==============================================================================
# Shared Architectural Builders (Floor Runner, Wainscot, Cue Racks, Ceiling)
# ==============================================================================

static func _build_floor_runner_border(
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_acc1: SurfaceTool,
	style: String
) -> void:
	# Subtle flat 4mm architectural inlaid court frame around the playing table on the carpet.
	var fx := 2.48
	var fz := 1.76
	var outer_w := 0.075
	var inner_w := 0.022
	var y_base := FLOOR_Y + 0.002
	var y_inlay := FLOOR_Y + 0.004

	for sz in [-1.0, 1.0]:
		_append_box(st_struct, Vector3(0.0, y_base, float(sz) * fz), Vector3(fx * 2.0 + outer_w, 0.004, outer_w))
		_append_box(st_metal, Vector3(0.0, y_inlay, float(sz) * (fz - 0.045)), Vector3(fx * 2.0 - 0.06, 0.003, inner_w))
	for sx in [-1.0, 1.0]:
		_append_box(st_struct, Vector3(float(sx) * fx, y_base, 0.0), Vector3(outer_w, 0.004, fz * 2.0 - outer_w))
		_append_box(st_metal, Vector3(float(sx) * (fx - 0.045), y_inlay, 0.0), Vector3(inner_w, 0.003, fz * 2.0 - 0.11))

	if style == "joy_arena" or style == "masters_final":
		for sx in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				_append_box(st_acc1, Vector3(float(sx) * (fx - 0.24), y_inlay + 0.001, float(sz) * fz), Vector3(0.46, 0.004, 0.018))
				_append_box(st_acc1, Vector3(float(sx) * fx, y_inlay + 0.001, float(sz) * (fz - 0.22)), Vector3(0.018, 0.004, 0.42))


static func _build_common_wall_architecture(
	st_dado: SurfaceTool,
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_acc1: SurfaceTool,
	style: String
) -> void:
	# Carefully calibrated vertical composition so ALL hero features sit cleanly uncropped
	# inside the 20:9 / 1600x720 Aim View viewport (visible far-wall band: y = -0.78 .. +1.78m)!
	# - Baseboard:        y = -0.78 .. -0.64 (h = 0.14)
	# - Wainscot / Dado:  y = -0.64 .. +0.20 (h = 0.84)
	# - Chair Rail Ledge: y = +0.20 .. +0.26 (h = 0.06)
	# - Hero Mid-Wall:    y = +0.26 .. +1.72 (prime gameplay sightline!)
	# - Upper Frieze/Cove:y = +2.04 .. +2.26 (h = 0.22)
	var base_y := FLOOR_Y + 0.07
	var dado_y := FLOOR_Y + 0.14 + 0.42
	var rail_y := FLOOR_Y + 0.14 + 0.84 + 0.03
	var cove_y := 2.12

	for wall_idx in range(4):
		var span := (ROOM_HX * 2.0) if wall_idx < 2 else (ROOM_HZ * 2.0)
		var half_span := span * 0.5

		# Continuous stepped baseboard & wainscot dado band.
		_append_wall_box(st_struct, wall_idx, 0.0, base_y, 0.032, span - 0.06, 0.14, 0.064)
		_append_wall_box(st_dado, wall_idx, 0.0, dado_y, 0.022, span - 0.04, 0.84, 0.044)
		_append_wall_box(st_dado, wall_idx, 0.0, rail_y, 0.042, span - 0.04, 0.060, 0.084)
		# Crisp metallic reveal trim tucked beneath the chair rail.
		_append_wall_box(st_metal, wall_idx, 0.0, rail_y - 0.038, 0.046, span - 0.08, 0.016, 0.022)

		# Recessed wainscot vertical stiles giving genuine 3D paneling relief along the lower wall.
		var stile_step := 1.12 if wall_idx < 2 else 1.08
		var count := int(floor((span - 0.6) / stile_step))
		for i in range(count + 1):
			var u := -half_span + 0.35 + (span - 0.70) * (float(i) / float(maxi(count, 1)))
			_append_wall_box(st_struct, wall_idx, u, dado_y, 0.040, 0.062, 0.82, 0.026)

		# Upper frieze valance & recessed indirect cove channel.
		_append_wall_box(st_struct, wall_idx, 0.0, cove_y, 0.055, span - 0.06, 0.12, 0.11)
		_append_wall_box(st_metal, wall_idx, 0.0, cove_y - 0.068, 0.062, span - 0.08, 0.018, 0.028)
		var cove_bar_h := 0.028 if style != "vintage_parlor" else 0.022
		_append_wall_box(st_acc1, wall_idx, 0.0, cove_y + 0.072, 0.036, span - 0.36, cove_bar_h, 0.024)

		# Full-height structural pilasters framing the 3 architectural bays on every wall.
		var pilaster_us := _get_pilaster_positions(wall_idx)
		for pu_v in pilaster_us:
			var pu := float(pu_v)
			_append_wall_box(st_struct, wall_idx, pu, (FLOOR_Y + CEIL_Y) * 0.5, 0.078, 0.24, CEIL_Y - FLOOR_Y - 0.04, 0.156)
			_append_wall_box(st_struct, wall_idx, pu, FLOOR_Y + 0.14, 0.105, 0.30, 0.28, 0.21)
			_append_wall_box(st_struct, wall_idx, pu, CEIL_Y - 0.16, 0.110, 0.32, 0.22, 0.22)
			_append_wall_box(st_metal, wall_idx, pu, rail_y, 0.100, 0.27, 0.034, 0.19)
			_append_wall_box(st_metal, wall_idx, pu, cove_y, 0.100, 0.27, 0.034, 0.19)


static func _build_wall_cue_racks(
	st_dado: SurfaceTool,
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_shaft: SurfaceTool,
	style: String
) -> void:
	# Mount 4 authentic 3D wall cue racks in the side bays (1 per wall) holding 5 tapered cues each.
	# Calibrated height y = 0.28 .. 1.62m so the ENTIRE rack & all 5 cue tips sit cleanly uncropped in Aim View!
	var rack_placements := [
		[0, -3.76], # North-Left bay
		[1, -3.76], # South-Right (world +X) bay
		[2, -3.01], # West-South bay
		[3, -3.01], # East-North bay
	]
	for rp in rack_placements:
		var wall_idx := int(rp[0])
		var center_u := float(rp[1])
		var rack_w := 0.78
		var rack_bot := 0.28
		var rack_top := 1.60
		var rack_cy := (rack_bot + rack_top) * 0.5

		# Backing board & side stiles.
		_append_wall_box(st_dado, wall_idx, center_u, rack_cy, 0.022, rack_w, rack_top - rack_bot, 0.036)
		_append_wall_box(st_struct, wall_idx, center_u - rack_w * 0.48, rack_cy, 0.036, 0.042, rack_top - rack_bot + 0.04, 0.056)
		_append_wall_box(st_struct, wall_idx, center_u + rack_w * 0.48, rack_cy, 0.036, 0.042, rack_top - rack_bot + 0.04, 0.056)

		# Bottom butt rest shelf + metallic bumper strip + top retaining clip rail.
		_append_wall_box(st_struct, wall_idx, center_u, rack_bot + 0.026, 0.068, rack_w + 0.06, 0.048, 0.115)
		_append_wall_box(st_metal, wall_idx, center_u, rack_bot + 0.052, 0.098, rack_w - 0.04, 0.012, 0.014)
		_append_wall_box(st_struct, wall_idx, center_u, rack_top - 0.055, 0.056, rack_w + 0.04, 0.048, 0.088)
		_append_wall_box(st_metal, wall_idx, center_u, rack_top - 0.055, 0.102, rack_w - 0.06, 0.018, 0.016)

		# 5 standing 3D tapered billiard cues (butt + butt cap + joint ring + maple/ash shaft + ferrule).
		for ci in range(5):
			var u_cue := center_u + (float(ci) - 2.0) * 0.135
			var butt_p0 := _wall_to_world(wall_idx, u_cue, rack_bot + 0.052, 0.074)
			var joint_p := _wall_to_world(wall_idx, u_cue, rack_bot + 0.66, 0.070)
			var tip_p := _wall_to_world(wall_idx, u_cue, rack_top + 0.04, 0.066)
			_append_cylinder(st_struct, butt_p0, joint_p, 0.016, 0.0115, 7)
			_append_cylinder(st_metal, butt_p0, butt_p0 + Vector3(0.0, 0.026, 0.0), 0.0165, 0.0162, 7)
			_append_cylinder(st_metal, joint_p - Vector3(0.0, 0.014, 0.0), joint_p + Vector3(0.0, 0.014, 0.0), 0.0125, 0.0122, 7)
			_append_cylinder(st_shaft, joint_p, tip_p, 0.0112, 0.0062, 7)
			if style == "vintage_parlor" or style == "masters_final":
				_append_cylinder(st_metal, tip_p - Vector3(0.0, 0.020, 0.0), tip_p, 0.0068, 0.0064, 6)


static func _build_perimeter_ceiling_architecture(
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_acc1: SurfaceTool,
	style: String
) -> void:
	# Architectural ceiling soffit & perimeter structural rafters at y = 3.36 .. 3.64m.
	# Central opening (|x| < 3.10m and |z| < 2.35m) stays 100% CLEAR of fixed ceiling beams
	# so TOP_DOWN camera (up to top_height = 4.30m) is completely unobstructed when OverheadCanopy hides!
	var beam_y := CEIL_Y - 0.14
	var beam_h := 0.26
	var beam_w := 0.24
	var soffit_depth_z := 1.15
	var soffit_depth_x := 1.35
	var ring_x := ROOM_HX - soffit_depth_x
	var ring_z := ROOM_HZ - soffit_depth_z

	# Clean mitered rectangular perimeter coffer ring (zero protruding corner overlap!).
	for sz in [-1.0, 1.0]:
		var bz := float(sz) * ring_z
		_append_box(st_struct, Vector3(0.0, beam_y, bz), Vector3(ring_x * 2.0 + beam_w, beam_h, beam_w))
		_append_box(st_metal, Vector3(0.0, beam_y - beam_h * 0.5 - 0.008, bz), Vector3(ring_x * 2.0 + 0.06, 0.016, 0.055))
	for sx in [-1.0, 1.0]:
		var bx := float(sx) * ring_x
		_append_box(st_struct, Vector3(bx, beam_y, 0.0), Vector3(beam_w, beam_h, ring_z * 2.0 - beam_w))
		_append_box(st_metal, Vector3(bx, beam_y - beam_h * 0.5 - 0.008, 0.0), Vector3(0.055, 0.016, ring_z * 2.0 - 0.06))

	# Outer bay cross-rafters bridging inner pilasters & coffer corners cleanly to perimeter walls.
	for ux in [-ring_x, -2.08, 2.08, ring_x]:
		for sz in [-1.0, 1.0]:
			var z_mid := float(sz) * (ring_z + soffit_depth_z * 0.5)
			_append_box(st_struct, Vector3(float(ux), beam_y + 0.02, z_mid), Vector3(0.18, beam_h * 0.82, soffit_depth_z))
	for uz in [-ring_z, -1.68, 1.68, ring_z]:
		for sx in [-1.0, 1.0]:
			var x_mid := float(sx) * (ring_x + soffit_depth_x * 0.5)
			_append_box(st_struct, Vector3(x_mid, beam_y + 0.02, float(uz)), Vector3(soffit_depth_x, beam_h * 0.82, 0.18))

	# Inner ceiling coffer halo accent strip.
	var halo_y := beam_y - beam_h * 0.42
	var halo_z := ring_z - beam_w * 0.5 - 0.008
	var halo_x := ring_x - beam_w * 0.5 - 0.008
	if style == "joy_arena" or style == "masters_final" or style == "xingpai_club" or style == "street_neon":
		for sz in [-1.0, 1.0]:
			_append_box(st_acc1, Vector3(0.0, halo_y, float(sz) * halo_z), Vector3(halo_x * 2.0, 0.022, 0.018))
		for sx in [-1.0, 1.0]:
			_append_box(st_acc1, Vector3(float(sx) * halo_x, halo_y, 0.0), Vector3(0.018, 0.022, halo_z * 2.0))


# ==============================================================================
# 5 Venue Signature Detail Builders (Calibrated for Full Uncropped Aim Framing!)
# ==============================================================================

static func _build_tour1_street_details(
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_sign: SurfaceTool,
	st_acc1: SurfaceTool,
	st_acc2: SurfaceTool
) -> void:
	# 红星街边休闲厅:
	# - Exposed vintage brick wall + industrial dark steel brackets
	# - Street Neon Signboard (outer warm-orange neon border + acid-lime geometric billiard rack triangle & side neon bars)
	# - Vertical acid-lime neon accent tubes on inner pilasters + caged amber wall sconces
	for wall_idx in range(4):
		var is_long := wall_idx < 2
		var pil_us := _get_pilaster_positions(wall_idx)

		# Vertical acid-lime neon tubes clipped along inner pilasters.
		for pi in [1, 2]:
			var pu := float(pil_us[pi])
			_append_wall_box(st_struct, wall_idx, pu, 1.12, 0.165, 0.056, 1.44, 0.026)
			_append_wall_box(st_acc2, wall_idx, pu, 1.12, 0.182, 0.024, 1.36, 0.020)

		# Center Hero Bay Street Neon Signboard (y = 0.72 .. 1.56m -> completely uncropped in Aim View!).
		var sign_w := 2.48 if is_long else 2.04
		var sign_h := 0.82
		var sign_cy := 1.14
		_append_wall_box(st_sign, wall_idx, 0.0, sign_cy, 0.032, sign_w, sign_h, 0.044)
		_append_wall_box(st_struct, wall_idx, 0.0, sign_cy + sign_h * 0.5 + 0.02, 0.048, sign_w + 0.12, 0.04, 0.072)
		_append_wall_box(st_struct, wall_idx, 0.0, sign_cy - sign_h * 0.5 - 0.02, 0.048, sign_w + 0.12, 0.04, 0.072)
		# Outer warm-orange neon tube rectangular border.
		var t_neon := 0.028
		_append_wall_box(st_acc1, wall_idx, 0.0, sign_cy + sign_h * 0.44, 0.068, sign_w - 0.08, t_neon, 0.024)
		_append_wall_box(st_acc1, wall_idx, 0.0, sign_cy - sign_h * 0.44, 0.068, sign_w - 0.08, t_neon, 0.024)
		_append_wall_box(st_acc1, wall_idx, -(sign_w * 0.5 - 0.055), sign_cy, 0.068, t_neon, sign_h - 0.08, 0.024)
		_append_wall_box(st_acc1, wall_idx, (sign_w * 0.5 - 0.055), sign_cy, 0.068, t_neon, sign_h - 0.08, 0.024)

		# Center Neon Billiard Rack Triangle Emblem (acid-lime neon tubes) + flanking warm-orange speed bars!
		var tri_bot_y := sign_cy - 0.21
		var tri_top_y := sign_cy + 0.23
		var tri_hw := 0.28
		var p_top := _wall_to_world(wall_idx, 0.0, tri_top_y, 0.072)
		var p_bl := _wall_to_world(wall_idx, -tri_hw, tri_bot_y, 0.072)
		var p_br := _wall_to_world(wall_idx, tri_hw, tri_bot_y, 0.072)
		_append_cylinder(st_acc2, p_top, p_bl, 0.015, 0.015, 6)
		_append_cylinder(st_acc2, p_top, p_br, 0.015, 0.015, 6)
		_append_cylinder(st_acc2, p_bl, p_br, 0.015, 0.015, 6)
		# Neon 8-ball center dot inside triangle + flanking street neon double bars.
		_append_wall_box(st_acc1, wall_idx, 0.0, sign_cy - 0.04, 0.072, 0.085, 0.085, 0.022)
		for su in [-1.0, 1.0]:
			var bar_u := float(su) * (sign_w * 0.30)
			_append_wall_box(st_acc2, wall_idx, bar_u, sign_cy + 0.08, 0.068, sign_w * 0.24, 0.024, 0.020)
			_append_wall_box(st_acc1, wall_idx, bar_u, sign_cy - 0.08, 0.068, sign_w * 0.20, 0.022, 0.020)
		# Industrial metal mounting brackets on sign corners.
		for su in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				_append_wall_box(st_metal, wall_idx, float(su) * (sign_w * 0.46), sign_cy + float(sy) * (sign_h * 0.44), 0.062, 0.09, 0.09, 0.036)

		# Side bay industrial wall sconce (+u side) & neon light over cue rack (-u side).
		var side_u := 3.76 if is_long else 3.01
		_append_wall_box(st_struct, wall_idx, side_u, 1.24, 0.052, 0.56, 0.24, 0.078)
		_append_wall_box(st_metal, wall_idx, side_u, 1.37, 0.088, 0.60, 0.035, 0.13)
		_append_wall_box(st_acc1, wall_idx, side_u, 1.24, 0.098, 0.44, 0.11, 0.036)
		_append_wall_box(st_struct, wall_idx, -side_u, 1.72, 0.048, 0.90, 0.048, 0.065)
		_append_wall_box(st_acc1, wall_idx, -side_u, 1.68, 0.068, 0.80, 0.024, 0.022)


static func _build_tour2_xingpai_details(
	st_dado: SurfaceTool,
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_sign: SurfaceTool,
	st_acc1: SurfaceTool,
	st_acc2: SurfaceTool
) -> void:
	# 星牌标准俱乐部 (Default Classic):
	# - Rich walnut paneling + warm champagne-gold trim lines & central diamond crest + warm cove sconces
	for wall_idx in range(4):
		var is_long := wall_idx < 2
		var pil_us := _get_pilaster_positions(wall_idx)

		# Vertical brushed champagne-gold center inlays on all pilasters.
		for pu_v in pil_us:
			var pu := float(pu_v)
			_append_wall_box(st_metal, wall_idx, pu, 1.12, 0.160, 0.034, 1.68, 0.016)

		# Center Hero Bay: Framed warm walnut architectural feature panel (y = 0.66 .. 1.60m -> fully uncropped!).
		var panel_w := 2.72 if is_long else 2.22
		var panel_h := 0.94
		var panel_cy := 1.13
		_append_wall_box(st_sign, wall_idx, 0.0, panel_cy, 0.028, panel_w, panel_h, 0.044)
		# Walnut vertical architectural slats + subtle champagne inlay ribs inside center panel.
		var rib_count := 11 if is_long else 9
		for ri in range(rib_count):
			var ru := -panel_w * 0.44 + panel_w * 0.88 * (float(ri) / float(rib_count - 1))
			_append_wall_box(st_dado, wall_idx, ru, panel_cy, 0.050, 0.056, panel_h - 0.14, 0.026)
			if ri % 2 == 1:
				_append_wall_box(st_metal, wall_idx, ru, panel_cy, 0.065, 0.012, panel_h - 0.24, 0.010)
		# Champagne-gold full perimeter frame + warm indirect top/bottom architectural grazing light!
		_append_wall_box(st_metal, wall_idx, 0.0, panel_cy + panel_h * 0.5, 0.068, panel_w + 0.12, 0.038, 0.072)
		_append_wall_box(st_metal, wall_idx, 0.0, panel_cy - panel_h * 0.5, 0.068, panel_w + 0.12, 0.038, 0.072)
		_append_wall_box(st_metal, wall_idx, -panel_w * 0.5, panel_cy, 0.064, 0.034, panel_h + 0.04, 0.062)
		_append_wall_box(st_metal, wall_idx, panel_w * 0.5, panel_cy, 0.064, 0.034, panel_h + 0.04, 0.062)
		_append_wall_box(st_acc1, wall_idx, 0.0, panel_cy + panel_h * 0.5 + 0.028, 0.050, panel_w - 0.08, 0.024, 0.022)
		_append_wall_box(st_acc2, wall_idx, 0.0, panel_cy - panel_h * 0.5 - 0.028, 0.050, panel_w - 0.08, 0.022, 0.022)

		# Classic Xingpai-inspired brushed champagne-gold central diamond crest & flanking trim lines!
		var d_r := 0.20
		var pt_t := _wall_to_world(wall_idx, 0.0, panel_cy + d_r, 0.074)
		var pt_b := _wall_to_world(wall_idx, 0.0, panel_cy - d_r, 0.074)
		var pt_l := _wall_to_world(wall_idx, -d_r * 1.15, panel_cy, 0.074)
		var pt_r := _wall_to_world(wall_idx, d_r * 1.15, panel_cy, 0.074)
		_append_cylinder(st_metal, pt_t, pt_r, 0.016, 0.016, 6)
		_append_cylinder(st_metal, pt_r, pt_b, 0.016, 0.016, 6)
		_append_cylinder(st_metal, pt_b, pt_l, 0.016, 0.016, 6)
		_append_cylinder(st_metal, pt_l, pt_t, 0.016, 0.016, 6)
		_append_wall_box(st_acc1, wall_idx, 0.0, panel_cy, 0.076, 0.09, 0.09, 0.016)
		for su in [-1.0, 1.0]:
			_append_wall_box(st_metal, wall_idx, float(su) * (panel_w * 0.28), panel_cy, 0.072, panel_w * 0.28, 0.024, 0.018)

		# Side bay classic horizontal bronze-baffle wall sconce (+u side) & picture light over cue rack (-u side).
		var side_u := 3.76 if is_long else 3.01
		_append_wall_box(st_struct, wall_idx, side_u, 1.24, 0.048, 1.48, 0.082, 0.076)
		_append_wall_box(st_metal, wall_idx, side_u, 1.24, 0.088, 1.44, 0.026, 0.018)
		_append_wall_box(st_acc1, wall_idx, side_u, 1.296, 0.042, 1.38, 0.028, 0.024)
		_append_wall_box(st_acc2, wall_idx, side_u, 1.186, 0.042, 1.38, 0.020, 0.020)
		_append_wall_box(st_metal, wall_idx, -side_u, 1.72, 0.068, 0.72, 0.032, 0.088)
		_append_wall_box(st_acc1, wall_idx, -side_u, 1.696, 0.062, 0.64, 0.018, 0.020)


static func _build_tour3_joy_details(
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_sign: SurfaceTool,
	st_acc1: SurfaceTool,
	st_acc2: SurfaceTool
) -> void:
	# 大师快呢竞赛馆:
	# - Deep rock-grey slate + titanium + continuous dual-tier cobalt/cyan horizontal arena stream bands
	# - Modern arena competition media board with crisp geometric speed chevrons & vertical light fins
	for wall_idx in range(4):
		var is_long := wall_idx < 2
		var span := (ROOM_HX * 2.0) if is_long else (ROOM_HZ * 2.0)
		var pil_us := _get_pilaster_positions(wall_idx)

		# Full-height vertical cobalt light blades recessed in every pilaster.
		for pu_v in pil_us:
			var pu := float(pu_v)
			_append_wall_box(st_struct, wall_idx, pu, 1.16, 0.165, 0.12, 1.88, 0.036)
			_append_wall_box(st_acc1, wall_idx, pu, 1.16, 0.186, 0.030, 1.78, 0.018)
			_append_wall_box(st_metal, wall_idx, pu - 0.055, 1.16, 0.175, 0.014, 1.84, 0.024)
			_append_wall_box(st_metal, wall_idx, pu + 0.055, 1.16, 0.175, 0.014, 1.84, 0.024)

		# Continuous dual-tier horizontal arena stream light bands sweeping all 4 walls.
		_append_wall_box(st_acc1, wall_idx, 0.0, 0.34, 0.052, span - 0.24, 0.026, 0.022)
		_append_wall_box(st_acc2, wall_idx, 0.0, 1.92, 0.052, span - 0.24, 0.024, 0.022)

		# Center Hero Bay: High-tech competition arena media backdrop frame (y = 0.64 .. 1.60m -> fully uncropped!).
		var board_w := 2.86 if is_long else 2.30
		var board_h := 0.96
		var board_cy := 1.12
		_append_wall_box(st_sign, wall_idx, 0.0, board_cy, 0.034, board_w, board_h, 0.054)
		_append_wall_box(st_metal, wall_idx, 0.0, board_cy + board_h * 0.5, 0.068, board_w + 0.14, 0.032, 0.048)
		_append_wall_box(st_metal, wall_idx, 0.0, board_cy - board_h * 0.5, 0.068, board_w + 0.14, 0.032, 0.048)
		# Recessed titanium horizontal louver bars inside media board so it reads as an architectural display.
		for ly in [-0.14, 0.0, 0.14]:
			_append_wall_box(st_struct, wall_idx, 0.0, board_cy + float(ly), 0.064, board_w * 0.80, 0.028, 0.024)
		# Crisp horizontal cyan speed-bars & angled arena speed chevrons (`< === >`).
		_append_wall_box(st_acc2, wall_idx, 0.0, board_cy + 0.32, 0.070, board_w * 0.88, 0.024, 0.018)
		_append_wall_box(st_acc1, wall_idx, 0.0, board_cy - 0.32, 0.070, board_w * 0.88, 0.024, 0.018)
		_append_wall_box(st_acc2, wall_idx, 0.0, board_cy, 0.076, board_w * 0.34, 0.026, 0.018)
		for su in [-1.0, 1.0]:
			var sx := float(su)
			_append_wall_box(st_acc2, wall_idx, sx * (board_w * 0.45), board_cy, 0.072, 0.030, board_h * 0.68, 0.022)
			_append_wall_box(st_struct, wall_idx, sx * (board_w * 0.53), board_cy, 0.074, 0.085, board_h + 0.12, 0.095)
			# Dynamic chevron wing bars flanking center speed bar.
			var c_tip := _wall_to_world(wall_idx, sx * (board_w * 0.34), board_cy, 0.078)
			var c_top := _wall_to_world(wall_idx, sx * (board_w * 0.25), board_cy + 0.18, 0.078)
			var c_bot := _wall_to_world(wall_idx, sx * (board_w * 0.25), board_cy - 0.18, 0.078)
			_append_cylinder(st_acc1, c_tip, c_top, 0.014, 0.014, 6)
			_append_cylinder(st_acc1, c_tip, c_bot, 0.014, 0.014, 6)

		# Side bay modern vertical arena light louver fins (+u bay) & cue rack header light (-u bay).
		var side_u := 3.76 if is_long else 3.01
		for offset_u in [-0.46, 0.0, 0.46]:
			_append_wall_box(st_struct, wall_idx, side_u + float(offset_u), 1.08, 0.058, 0.072, 1.04, 0.075)
			_append_wall_box(st_acc1, wall_idx, side_u + float(offset_u), 1.08, 0.098, 0.022, 0.92, 0.018)
		_append_wall_box(st_acc2, wall_idx, -side_u, 1.70, 0.064, 0.84, 0.022, 0.020)


static func _build_tour4_vintage_details(
	st_dado: SurfaceTool,
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_sign: SurfaceTool,
	st_acc1: SurfaceTool,
	st_acc2: SurfaceTool
) -> void:
	# 复古绒呢紧袋馆:
	# - Deep emerald velvet recessed wall bays framed in dark walnut boiserie picture-frame moldings
	# - Burnished antique brass double-arm wall sconce lanterns with warm glowing glass globes
	for wall_idx in range(4):
		var is_long := wall_idx < 2
		var pil_us := _get_pilaster_positions(wall_idx)

		for pu_v in pil_us:
			var pu := float(pu_v)
			_append_wall_box(st_metal, wall_idx, pu, 0.40, 0.104, 0.28, 0.024, 0.195)
			_append_wall_box(st_metal, wall_idx, pu, 1.88, 0.104, 0.28, 0.024, 0.195)
			_append_wall_box(st_dado, wall_idx, pu, 1.14, 0.160, 0.14, 1.40, 0.026)

		# Center Hero Bay: Ornate walnut boiserie frame + antique brass crest + twin glowing brass sconces (y = 0.56 .. 1.66m!).
		var frame_w := 2.66 if is_long else 2.14
		var frame_h := 1.08
		var frame_cy := 1.11
		var mould_t := 0.064
		_append_wall_box(st_struct, wall_idx, 0.0, frame_cy + frame_h * 0.5, 0.044, frame_w, mould_t, 0.058)
		_append_wall_box(st_struct, wall_idx, 0.0, frame_cy - frame_h * 0.5, 0.044, frame_w, mould_t, 0.058)
		_append_wall_box(st_struct, wall_idx, -frame_w * 0.5, frame_cy, 0.044, mould_t, frame_h + mould_t, 0.058)
		_append_wall_box(st_struct, wall_idx, frame_w * 0.5, frame_cy, 0.044, mould_t, frame_h + mould_t, 0.058)
		# Inner antique brass fillet frame.
		_append_wall_box(st_metal, wall_idx, 0.0, frame_cy + frame_h * 0.42, 0.036, frame_w - 0.22, 0.020, 0.024)
		_append_wall_box(st_metal, wall_idx, 0.0, frame_cy - frame_h * 0.42, 0.036, frame_w - 0.22, 0.020, 0.024)
		_append_wall_box(st_metal, wall_idx, -(frame_w * 0.5 - 0.11), frame_cy, 0.036, 0.020, frame_h - 0.18, 0.024)
		_append_wall_box(st_metal, wall_idx, (frame_w * 0.5 - 0.11), frame_cy, 0.036, 0.020, frame_h - 0.18, 0.024)

		# Center heritage emerald & brass club crest plaque with crossed-cue brass motif.
		_append_wall_box(st_sign, wall_idx, 0.0, frame_cy, 0.034, 0.72, 0.50, 0.040)
		_append_wall_box(st_metal, wall_idx, 0.0, frame_cy + 0.25, 0.056, 0.76, 0.026, 0.028)
		_append_wall_box(st_metal, wall_idx, 0.0, frame_cy - 0.25, 0.056, 0.76, 0.026, 0.028)
		_append_wall_box(st_metal, wall_idx, -0.37, frame_cy, 0.056, 0.026, 0.52, 0.028)
		_append_wall_box(st_metal, wall_idx, 0.37, frame_cy, 0.056, 0.026, 0.52, 0.028)
		var cc_tl := _wall_to_world(wall_idx, -0.22, frame_cy + 0.14, 0.062)
		var cc_br := _wall_to_world(wall_idx, 0.22, frame_cy - 0.14, 0.062)
		var cc_tr := _wall_to_world(wall_idx, 0.22, frame_cy + 0.14, 0.062)
		var cc_bl := _wall_to_world(wall_idx, -0.22, frame_cy - 0.14, 0.062)
		_append_cylinder(st_metal, cc_tl, cc_br, 0.011, 0.008, 6)
		_append_cylinder(st_metal, cc_tr, cc_bl, 0.011, 0.008, 6)

		# Twin antique brass wall sconce lanterns flanking center crest + one in +u side bay.
		var sconce_offset := 0.86 if is_long else 0.68
		var side_u := 3.76 if is_long else 3.01
		for su in [-sconce_offset, sconce_offset, side_u]:
			_append_vintage_brass_sconce(st_metal, st_acc1, st_acc2, wall_idx, float(su), 1.18)
		_append_wall_box(st_metal, wall_idx, -side_u, 1.70, 0.085, 0.68, 0.034, 0.095)
		_append_wall_box(st_acc1, wall_idx, -side_u, 1.676, 0.082, 0.58, 0.022, 0.022)


static func _append_vintage_brass_sconce(
	st_metal: SurfaceTool,
	st_acc1: SurfaceTool,
	st_acc2: SurfaceTool,
	wall_idx: int,
	u: float,
	y: float
) -> void:
	_append_wall_box(st_metal, wall_idx, u, y - 0.04, 0.024, 0.11, 0.26, 0.034)
	_append_wall_box(st_metal, wall_idx, u, y - 0.04, 0.078, 0.030, 0.030, 0.115)
	var base_p := _wall_to_world(wall_idx, u, y - 0.04, 0.125)
	var top_p := _wall_to_world(wall_idx, u, y + 0.18, 0.125)
	_append_cylinder(st_metal, base_p - Vector3(0.0, 0.045, 0.0), base_p + Vector3(0.0, 0.015, 0.0), 0.016, 0.042, 8)
	_append_cylinder(st_acc2, base_p + Vector3(0.0, 0.015, 0.0), top_p, 0.048, 0.058, 10)
	_append_cylinder(st_metal, top_p, top_p + Vector3(0.0, 0.028, 0.0), 0.062, 0.030, 10)
	_append_wall_box(st_acc1, wall_idx, u, y - 0.16, 0.046, 0.06, 0.022, 0.024)


static func _build_tour5_masters_details(
	st_struct: SurfaceTool,
	st_metal: SurfaceTool,
	st_sign: SurfaceTool,
	st_acc1: SurfaceTool,
	st_acc2: SurfaceTool
) -> void:
	# 终极荣耀大师厅 (Grand Masters Championship Main Stage):
	# - Deep obsidian-black fluted arena + 360° continuous warm-gold championship light bands
	# - Monumental stepped obsidian stage monolith pillars with gold edge-lit blades
	# - Grand nested warm-gold Championship Stage Portal & Diamond-Crown Trophy Emblem in Center Hero Bays
	for wall_idx in range(4):
		var is_long := wall_idx < 2
		var span := (ROOM_HX * 2.0) if is_long else (ROOM_HZ * 2.0)
		var pil_us := _get_pilaster_positions(wall_idx)

		# Continuous 360-degree warm-gold championship arena horizon bands (dado + frieze).
		_append_wall_box(st_acc1, wall_idx, 0.0, 0.31, 0.056, span - 0.18, 0.028, 0.024)
		_append_wall_box(st_acc2, wall_idx, 0.0, 1.94, 0.056, span - 0.18, 0.024, 0.024)

		# Monumental gold-trimmed championship monolith towers on all pilasters.
		for pu_v in pil_us:
			var pu := float(pu_v)
			_append_wall_box(st_struct, wall_idx, pu, 1.14, 0.185, 0.18, 2.04, 0.068)
			_append_wall_box(st_metal, wall_idx, pu, 1.14, 0.222, 0.048, 1.96, 0.018)
			_append_wall_box(st_acc1, wall_idx, pu - 0.105, 1.14, 0.165, 0.022, 1.88, 0.022)
			_append_wall_box(st_acc1, wall_idx, pu + 0.105, 1.14, 0.165, 0.022, 1.88, 0.022)

		# Center Hero Bay: Grand Masters Championship Stage Backdrop Portal (y = 0.56 .. 1.68m -> 100% uncropped!).
		var stage_w := 3.00 if is_long else 2.38
		var stage_h := 1.10
		var stage_cy := 1.12
		_append_wall_box(st_sign, wall_idx, 0.0, stage_cy, 0.042, stage_w, stage_h, 0.068)
		_append_wall_box(st_struct, wall_idx, 0.0, stage_cy, 0.072, stage_w * 0.72, stage_h * 0.76, 0.048)

		# Outer radiant warm-gold championship portal frame.
		var frame_t := 0.032
		_append_wall_box(st_acc1, wall_idx, 0.0, stage_cy + stage_h * 0.48, 0.088, stage_w - 0.06, frame_t, 0.026)
		_append_wall_box(st_acc1, wall_idx, 0.0, stage_cy - stage_h * 0.48, 0.088, stage_w - 0.06, frame_t, 0.026)
		_append_wall_box(st_acc1, wall_idx, -(stage_w * 0.5 - 0.04), stage_cy, 0.088, frame_t, stage_h - 0.04, 0.026)
		_append_wall_box(st_acc1, wall_idx, (stage_w * 0.5 - 0.04), stage_cy, 0.088, frame_t, stage_h - 0.04, 0.026)

		# Inner luminous Masters Diamond-Crown Championship Emblem + flanking brushed gold stage wings!
		var d_r := 0.28
		var em_t := _wall_to_world(wall_idx, 0.0, stage_cy + d_r, 0.106)
		var em_b := _wall_to_world(wall_idx, 0.0, stage_cy - d_r, 0.106)
		var em_l := _wall_to_world(wall_idx, -d_r * 1.35, stage_cy, 0.106)
		var em_r := _wall_to_world(wall_idx, d_r * 1.35, stage_cy, 0.106)
		_append_cylinder(st_acc2, em_t, em_r, 0.016, 0.016, 6)
		_append_cylinder(st_acc2, em_r, em_b, 0.016, 0.016, 6)
		_append_cylinder(st_acc2, em_b, em_l, 0.016, 0.016, 6)
		_append_cylinder(st_acc2, em_l, em_t, 0.016, 0.016, 6)
		# Inner nested brushed gold diamond core.
		var id_r := 0.14
		var im_t := _wall_to_world(wall_idx, 0.0, stage_cy + id_r, 0.108)
		var im_b := _wall_to_world(wall_idx, 0.0, stage_cy - id_r, 0.108)
		var im_l := _wall_to_world(wall_idx, -id_r * 1.35, stage_cy, 0.108)
		var im_r := _wall_to_world(wall_idx, id_r * 1.35, stage_cy, 0.108)
		_append_cylinder(st_metal, im_t, im_r, 0.014, 0.014, 6)
		_append_cylinder(st_metal, im_r, im_b, 0.014, 0.014, 6)
		_append_cylinder(st_metal, im_b, im_l, 0.014, 0.014, 6)
		_append_cylinder(st_metal, im_l, im_t, 0.014, 0.014, 6)
		# Flanking horizontal gold championship stage wings & vertical accent blades.
		for su in [-1.0, 1.0]:
			var sx := float(su)
			_append_wall_box(st_metal, wall_idx, sx * (stage_w * 0.30), stage_cy + 0.10, 0.104, stage_w * 0.24, 0.026, 0.022)
			_append_wall_box(st_metal, wall_idx, sx * (stage_w * 0.30), stage_cy - 0.10, 0.104, stage_w * 0.24, 0.026, 0.022)
			_append_wall_box(st_acc2, wall_idx, sx * (stage_w * 0.33), stage_cy, 0.106, stage_w * 0.16, 0.022, 0.020)
			_append_wall_box(st_metal, wall_idx, sx * (stage_w * 0.42), stage_cy, 0.104, 0.038, stage_h * 0.66, 0.026)

		# Side bay vertical gold championship stage light fins (+u side) & VIP cue rack crown (-u side).
		var side_u := 3.76 if is_long else 3.01
		for fin_off in [-0.52, 0.0, 0.52]:
			_append_wall_box(st_struct, wall_idx, side_u + float(fin_off), 1.08, 0.068, 0.084, 1.18, 0.088)
			_append_wall_box(st_acc1, wall_idx, side_u + float(fin_off), 1.08, 0.114, 0.024, 1.06, 0.020)
		_append_wall_box(st_acc2, wall_idx, -side_u, 1.70, 0.066, 0.86, 0.024, 0.022)


# ==============================================================================
# Wall Coordinate Helpers & Low-Level Merged Mesh Primitives
# ==============================================================================

static func _get_pilaster_positions(wall_idx: int) -> Array[float]:
	if wall_idx < 2:
		return [-5.44, -2.08, 2.08, 5.44]
	return [-4.34, -1.68, 1.68, 4.34]


static func _wall_to_world(wall_idx: int, u: float, y: float, inset: float) -> Vector3:
	match wall_idx:
		0: # North (z = -ROOM_HZ), inward +Z, +u = +X
			return Vector3(u, y, -ROOM_HZ + inset)
		1: # South (z = +ROOM_HZ), inward -Z, +u = -X
			return Vector3(-u, y, ROOM_HZ - inset)
		2: # West (x = -ROOM_HX), inward +X, +u = -Z
			return Vector3(-ROOM_HX + inset, y, -u)
		_: # East (x = +ROOM_HX), inward -X, +u = +Z
			return Vector3(ROOM_HX - inset, y, u)


static func _append_wall_box(
	st: SurfaceTool,
	wall_idx: int,
	u: float,
	y: float,
	inset: float,
	w_u: float,
	h_y: float,
	d_in: float
) -> void:
	var center := _wall_to_world(wall_idx, u, y, inset)
	var size := Vector3(w_u, h_y, d_in) if wall_idx < 2 else Vector3(d_in, h_y, w_u)
	_append_box(st, center, size)


static func _append_box(st: SurfaceTool, center: Vector3, size: Vector3) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var hz := size.z * 0.5
	var x0 := center.x - hx
	var x1 := center.x + hx
	var y0 := center.y - hy
	var y1 := center.y + hy
	var z0 := center.z - hz
	var z1 := center.z + hz

	_add_flat_quad(st, Vector3(x0, y1, z0), Vector3(x1, y1, z0), Vector3(x1, y1, z1), Vector3(x0, y1, z1), Vector3.UP, Vector2(size.x, size.z))
	_add_flat_quad(st, Vector3(x0, y0, z1), Vector3(x1, y0, z1), Vector3(x1, y0, z0), Vector3(x0, y0, z0), Vector3.DOWN, Vector2(size.x, size.z))
	_add_flat_quad(st, Vector3(x0, y0, z1), Vector3(x0, y1, z1), Vector3(x1, y1, z1), Vector3(x1, y0, z1), Vector3(0.0, 0.0, 1.0), Vector2(size.x, size.y))
	_add_flat_quad(st, Vector3(x1, y0, z0), Vector3(x1, y1, z0), Vector3(x0, y1, z0), Vector3(x0, y0, z0), Vector3(0.0, 0.0, -1.0), Vector2(size.x, size.y))
	_add_flat_quad(st, Vector3(x1, y0, z1), Vector3(x1, y1, z1), Vector3(x1, y1, z0), Vector3(x1, y0, z0), Vector3(1.0, 0.0, 0.0), Vector2(size.z, size.y))
	_add_flat_quad(st, Vector3(x0, y0, z0), Vector3(x0, y1, z0), Vector3(x0, y1, z1), Vector3(x0, y0, z1), Vector3(-1.0, 0.0, 0.0), Vector2(size.z, size.y))


static func _append_hollow_trapezoid_hood(
	st: SurfaceTool,
	outer_bot: Vector2,
	outer_top: Vector2,
	inner_bot: Vector2,
	y_bot: float,
	y_top: float,
	recess_h: float
) -> void:
	var obx := outer_bot.x * 0.5
	var obz := outer_bot.y * 0.5
	var otx := outer_top.x * 0.5
	var otz := outer_top.y * 0.5
	var ibx := inner_bot.x * 0.5
	var ibz := inner_bot.y * 0.5
	var y_rec := y_bot + recess_h

	var ob := [
		Vector3(-obx, y_bot, -obz),
		Vector3(obx, y_bot, -obz),
		Vector3(obx, y_bot, obz),
		Vector3(-obx, y_bot, obz),
	]
	var ot := [
		Vector3(-otx, y_top, -otz),
		Vector3(otx, y_top, -otz),
		Vector3(otx, y_top, otz),
		Vector3(-otx, y_top, otz),
	]
	var ib := [
		Vector3(-ibx, y_bot, -ibz),
		Vector3(ibx, y_bot, -ibz),
		Vector3(ibx, y_bot, ibz),
		Vector3(-ibx, y_bot, ibz),
	]
	var ir := [
		Vector3(-ibx, y_rec, -ibz),
		Vector3(ibx, y_rec, -ibz),
		Vector3(ibx, y_rec, ibz),
		Vector3(-ibx, y_rec, ibz),
	]

	var side_out_hints := [
		Vector3(0.0, 0.35, -1.0).normalized(),
		Vector3(1.0, 0.35, 0.0).normalized(),
		Vector3(0.0, 0.35, 1.0).normalized(),
		Vector3(-1.0, 0.35, 0.0).normalized(),
	]
	var inner_in_hints := [
		Vector3(0.0, 0.0, 1.0),
		Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, -1.0),
		Vector3(1.0, 0.0, 0.0),
	]

	for i in range(4):
		var j := (i + 1) % 4
		var edge_a: Vector3 = ob[j] - ob[i]
		var edge_b: Vector3 = ot[i] - ob[i]
		var out_n := edge_a.cross(edge_b).normalized()
		if out_n.dot(side_out_hints[i]) < 0.0:
			out_n = -out_n
		_add_flat_quad(st, ob[i], ob[j], ot[j], ot[i], out_n, Vector2(edge_a.length(), edge_b.length()))
		_add_flat_quad(st, ob[i], ob[j], ib[j], ib[i], Vector3.DOWN, Vector2(edge_a.length(), 0.06))
		_add_flat_quad(st, ib[i], ib[j], ir[j], ir[i], inner_in_hints[i], Vector2(edge_a.length(), recess_h))

	_add_flat_quad(st, ot[0], ot[1], ot[2], ot[3], Vector3.UP, outer_top)


static func _append_cylinder(
	st: SurfaceTool,
	p0: Vector3,
	p1: Vector3,
	r0: float,
	r1: float,
	segs: int = 10
) -> void:
	var axis := p1 - p0
	var length := axis.length()
	if length < 1e-5:
		return
	var dir := axis / length
	var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.92 else Vector3.UP
	var tan_u := dir.cross(up_ref).normalized()
	var tan_v := dir.cross(tan_u).normalized()

	for i in range(segs):
		var a0 := float(i) * TAU / float(segs)
		var a1 := float(i + 1) * TAU / float(segs)
		var d0 := tan_u * cos(a0) + tan_v * sin(a0)
		var d1 := tan_u * cos(a1) + tan_v * sin(a1)
		var v00 := p0 + d0 * r0
		var v10 := p0 + d1 * r0
		var v11 := p1 + d1 * r1
		var v01 := p1 + d0 * r1
		var avg_n := (d0 + d1).normalized()
		var u0 := float(i) / float(segs)
		var u1 := float(i + 1) / float(segs)

		if (v10 - v00).cross(v11 - v00).dot(avg_n) <= 0.0:
			st.set_normal(d0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(v00)
			st.set_normal(d1); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(v10)
			st.set_normal(d1); st.set_uv(Vector2(u1, length)); st.add_vertex(v11)
			st.set_normal(d0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(v00)
			st.set_normal(d1); st.set_uv(Vector2(u1, length)); st.add_vertex(v11)
			st.set_normal(d0); st.set_uv(Vector2(u0, length)); st.add_vertex(v01)
		else:
			st.set_normal(d0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(v00)
			st.set_normal(d1); st.set_uv(Vector2(u1, length)); st.add_vertex(v11)
			st.set_normal(d1); st.set_uv(Vector2(u1, 0.0)); st.add_vertex(v10)
			st.set_normal(d0); st.set_uv(Vector2(u0, 0.0)); st.add_vertex(v00)
			st.set_normal(d0); st.set_uv(Vector2(u0, length)); st.add_vertex(v01)
			st.set_normal(d1); st.set_uv(Vector2(u1, length)); st.add_vertex(v11)


static func _add_flat_quad(
	st: SurfaceTool,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	d: Vector3,
	out_normal: Vector3,
	uv_size: Vector2
) -> void:
	var n := out_normal.normalized()
	var uv_a := Vector2(0.0, 0.0)
	var uv_b := Vector2(uv_size.x, 0.0)
	var uv_c := Vector2(uv_size.x, uv_size.y)
	var uv_d := Vector2(0.0, uv_size.y)
	st.set_normal(n)
	if (b - a).cross(c - a).dot(n) <= 0.0:
		st.set_uv(uv_a); st.add_vertex(a)
		st.set_uv(uv_b); st.add_vertex(b)
		st.set_uv(uv_c); st.add_vertex(c)
		st.set_uv(uv_a); st.add_vertex(a)
		st.set_uv(uv_c); st.add_vertex(c)
		st.set_uv(uv_d); st.add_vertex(d)
	else:
		st.set_uv(uv_a); st.add_vertex(a)
		st.set_uv(uv_c); st.add_vertex(c)
		st.set_uv(uv_b); st.add_vertex(b)
		st.set_uv(uv_a); st.add_vertex(a)
		st.set_uv(uv_d); st.add_vertex(d)
		st.set_uv(uv_c); st.add_vertex(c)


static func _commit_mesh_if_nonempty(
	parent: Node3D,
	node_name: String,
	st: SurfaceTool,
	mat: Material
) -> MeshInstance3D:
	var mesh := st.commit()
	if mesh == null or mesh.get_surface_count() == 0:
		return null
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


static func _clear_children(node: Node) -> void:
	if node == null:
		return
	for ch in node.get_children():
		node.remove_child(ch)
		ch.queue_free()


# ==============================================================================
# Materials & Lightweight Architectural Shaders (0 Extra Lights, 0 Texture Bloat)
# ==============================================================================

static func _make_standard_mat(
	col: Color,
	rough: float,
	metal: float,
	clearcoat: float,
	bounce_fill: float = 0.0
) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mat.metallic = metal
	if clearcoat > 0.0:
		mat.clearcoat_enabled = true
		mat.clearcoat = clearcoat
		mat.clearcoat_roughness = 0.22
	if bounce_fill > 0.001:
		# Subtle LDR architectural ambient bounce so pilasters/frames on walls facing away
		# from FillLight stay crisp and dimensional with 0 extra lights and 0 bloom.
		mat.emission_enabled = true
		mat.emission = col
		mat.emission_energy_multiplier = clampf(bounce_fill, 0.0, 0.40)
	return mat


static func _make_emissive_mat(col: Color, energy: float) -> ShaderMaterial:
	if _emissive_shader_cache == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec3 glow_color : source_color = vec3(1.0, 0.84, 0.58);
uniform float glow_energy = 1.8;

void fragment() {
	ALBEDO = glow_color * glow_energy;
}
"""
		_emissive_shader_cache = sh
	var mat := ShaderMaterial.new()
	mat.shader = _emissive_shader_cache
	mat.set_shader_parameter("glow_color", col)
	mat.set_shader_parameter("glow_energy", energy)
	return mat


static func _make_dado_material(spec: Dictionary, fallback_wood: Material) -> Material:
	if bool(spec.get("dado_use_wood_tex", false)):
		var mat := StandardMaterial3D.new()
		var base_tint: Color = spec.get("dado_color", Color(0.92, 0.86, 0.80))
		mat.albedo_color = base_tint
		var rose_path := TABLE_TEX_DIR + "rosewood_albedo.png"
		var rose_norm := TABLE_TEX_DIR + "rosewood_normal.png"
		if ResourceLoader.exists(rose_path):
			mat.albedo_texture = load(rose_path)
		if ResourceLoader.exists(rose_norm):
			mat.normal_enabled = true
			mat.normal_texture = load(rose_norm)
			mat.normal_scale = 0.35
		mat.uv1_scale = Vector3(0.65, 0.65, 1.0)
		mat.roughness = float(spec.get("dado_roughness", 0.44))
		mat.metallic = 0.0
		mat.clearcoat_enabled = true
		mat.clearcoat = 0.28
		mat.clearcoat_roughness = 0.24
		mat.emission_enabled = true
		mat.emission = Color(0.26, 0.15, 0.09) * base_tint
		mat.emission_energy_multiplier = 0.32
		return mat
	if fallback_wood != null and str(spec.get("id", "")) == "tour_2":
		return fallback_wood
	return _make_standard_mat(spec["dado_color"], float(spec["dado_roughness"]), 0.08, 0.10, 0.30)


static func _make_wall_material(spec: Dictionary) -> ShaderMaterial:
	if _wall_shader_cache == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform vec3 wall_base : source_color = vec3(0.18, 0.20, 0.24);
uniform vec3 wall_dark : source_color = vec3(0.09, 0.11, 0.14);
uniform vec3 wash_primary : source_color = vec3(1.0, 0.82, 0.54);
uniform vec3 wash_secondary : source_color = vec3(0.86, 0.72, 0.48);
uniform float wash_strength = 0.32;
uniform float cove_strength = 0.28;
uniform int pattern_mode = 1;
uniform float wall_roughness = 0.82;
uniform float room_hx = 5.60;
uniform float room_hz = 4.50;
uniform float floor_y = -0.78;
uniform float ceil_y = 3.65;

varying vec3 v_world_pos;
varying vec3 v_world_normal;

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	bool is_z_wall = abs(v_world_normal.z) > 0.5;
	float u = is_z_wall ? v_world_pos.x : v_world_pos.z;
	float half_span = is_z_wall ? room_hx : room_hz;
	float y = v_world_pos.y;
	float h = clamp((y - floor_y) / max(ceil_y - floor_y, 0.01), 0.0, 1.0);
	float side_u = is_z_wall ? 3.76 : 3.01;

	// 1. Procedural architectural wall surface pattern (zero extra textures).
	float pat = 0.55;
	float rough_mod = 0.0;
	if (pattern_mode == 0) {
		// Vintage exposed running-bond brick wall.
		float row = floor(y / 0.095);
		float col_u = u + mod(row, 2.0) * 0.125;
		float col = floor(col_u / 0.25);
		vec2 cell_uv = vec2(fract(col_u / 0.25), fract(y / 0.095));
		float mortar = step(0.055, cell_uv.x) * step(cell_uv.x, 0.945) * step(0.09, cell_uv.y) * step(cell_uv.y, 0.91);
		float brick_var = hash21(vec2(col, row)) * 0.36 + 0.64;
		pat = mix(0.16, brick_var, mortar);
		rough_mod = mix(0.08, -0.04, mortar);
	} else if (pattern_mode == 1) {
		// Classic club fluted architectural vertical ribbing & panel joints.
		float flute = 0.5 + 0.5 * cos(u * 42.0);
		float joint_y = smoothstep(0.015, 0.04, abs(fract(y * 0.85) - 0.5));
		pat = mix(0.42, 0.92, flute * 0.45 + 0.55) * mix(0.75, 1.0, joint_y);
	} else if (pattern_mode == 2) {
		// Modern arena ribbed concrete / acoustic wall panel seams.
		float panel_u = abs(fract(u * 0.72) - 0.5);
		float panel_y = abs(fract((y + 0.4) * 1.15) - 0.5);
		float seam = smoothstep(0.012, 0.032, panel_u) * smoothstep(0.012, 0.032, panel_y);
		float micro_rib = 0.5 + 0.5 * sin(y * 90.0);
		pat = mix(0.28, 0.84 + micro_rib * 0.10, seam);
		rough_mod = mix(0.12, -0.06, seam);
	} else if (pattern_mode == 3) {
		// Vintage gentlemen's club diamond-tufted velvet sheen.
		vec2 dv = vec2(u * 2.6, y * 2.6);
		vec2 rot = vec2(dv.x + dv.y, dv.x - dv.y);
		vec2 f = abs(fract(rot) - 0.5);
		float seam = smoothstep(0.025, 0.085, min(f.x, f.y));
		float puff = 1.0 - clamp(length(fract(rot) - 0.5) * 1.3, 0.0, 1.0);
		pat = mix(0.26, 0.78 + puff * 0.22, seam);
		rough_mod = -0.08 * puff;
	} else {
		// Masters final fluted obsidian acoustic monolith panels.
		float flute = 0.5 + 0.5 * sin(u * 54.0);
		float bay_seam = smoothstep(0.02, 0.06, abs(fract(u * 0.48) - 0.5));
		pat = mix(0.24, 0.80 + flute * 0.20, bay_seam);
		rough_mod = -0.10 * flute;
	}

	// Architectural corner & floor-junction AO for genuine room depth.
	float corner_t = clamp((abs(u) / max(half_span, 0.01) - 0.78) / 0.22, 0.0, 1.0);
	float corner_ao = 1.0 - 0.44 * corner_t * corner_t;
	float floor_ao = smoothstep(0.0, 0.14, h);
	float ceil_ao = 1.0 - 0.18 * smoothstep(0.92, 1.0, h);
	float ao = corner_ao * mix(0.62, 1.0, floor_ao) * ceil_ao;

	vec3 surf_col = mix(wall_dark, wall_base, pat);

	// 2. Baked-look architectural wall-washer illumination aligned with hero bay height y = 1.14m.
	float d_center = length(vec2(u * 0.55, (y - 1.14) * 0.92));
	float pool_center = exp(-d_center * d_center * 0.62);

	float d_side_l = length(vec2((u + side_u) * 0.78, (y - 1.18) * 1.05));
	float d_side_r = length(vec2((u - side_u) * 0.78, (y - 1.18) * 1.05));
	float pool_sides = exp(-d_side_l * d_side_l * 0.78) + exp(-d_side_r * d_side_r * 0.78);

	// Upper ceiling cove uplight gradient (y = 2.12 .. 3.55m).
	float cove_band = exp(-pow((y - 2.52) / 0.68, 2.0)) * smoothstep(2.02, 2.24, y);
	// Subtle dado horizon grazing wash (y = 0.24 .. 0.92m).
	float dado_grazing = exp(-pow((y - 0.38) / 0.40, 2.0)) * smoothstep(0.18, 0.30, y);
	// Soft room base fill so walls are never pitch-black dead void even on unlit East/South sides.
	float base_fill = 0.26 + 0.14 * smoothstep(0.15, 0.75, h);

	vec3 wash_light =
		wash_primary * (pool_center * 0.65 + pool_sides * 0.48 + dado_grazing * 0.28) * wash_strength +
		wash_secondary * (pool_center * 0.22 + cove_band * 0.88) * cove_strength;

	vec3 ambient_lift = surf_col * base_fill * ao;
	vec3 direct_wash = mix(surf_col * 1.45, vec3(0.28), 0.20) * wash_light * ao;

	ALBEDO = surf_col * ao;
	ROUGHNESS = clamp(wall_roughness + rough_mod, 0.32, 0.96);
	METALLIC = (pattern_mode == 4) ? 0.14 : ((pattern_mode == 2) ? 0.08 : 0.02);
	EMISSION = min(ambient_lift + direct_wash, vec3(0.55));
}
"""
		_wall_shader_cache = sh

	var mat := ShaderMaterial.new()
	mat.shader = _wall_shader_cache
	mat.set_shader_parameter("wall_base", spec["wall_base"])
	mat.set_shader_parameter("wall_dark", spec["wall_dark"])
	mat.set_shader_parameter("wash_primary", spec["wash_primary"])
	mat.set_shader_parameter("wash_secondary", spec["wash_secondary"])
	mat.set_shader_parameter("wash_strength", float(spec["wash_strength"]))
	mat.set_shader_parameter("cove_strength", float(spec["cove_strength"]))
	mat.set_shader_parameter("pattern_mode", int(spec["pattern_mode"]))
	mat.set_shader_parameter("wall_roughness", float(spec["wall_roughness"]))
	mat.set_shader_parameter("room_hx", ROOM_HX)
	mat.set_shader_parameter("room_hz", ROOM_HZ)
	mat.set_shader_parameter("floor_y", FLOOR_Y)
	mat.set_shader_parameter("ceil_y", CEIL_Y)
	return mat


static func _make_ceiling_material(spec: Dictionary) -> ShaderMaterial:
	if _ceiling_shader_cache == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform vec3 ceil_base : source_color = vec3(0.10, 0.11, 0.13);
uniform vec3 ceil_cove : source_color = vec3(1.0, 0.82, 0.56);
uniform float room_hx = 5.60;
uniform float room_hz = 4.50;

varying vec3 v_world_pos;

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 p = v_world_pos.xz;
	vec2 grid = abs(fract(p * 0.65) - 0.5);
	float seam = smoothstep(0.015, 0.04, min(grid.x, grid.y));
	vec3 col = ceil_base * mix(0.70, 1.05, seam);

	float nx = abs(p.x) / max(room_hx, 0.01);
	float nz = abs(p.y) / max(room_hz, 0.01);
	float edge_t = smoothstep(0.58, 1.0, max(nx, nz));

	float center_d = length(vec2(p.x / 1.95, p.y / 1.25));
	float center_bounce = exp(-center_d * center_d * 0.82) * 0.16;

	ALBEDO = col;
	ROUGHNESS = 0.88;
	METALLIC = 0.04;
	EMISSION = min(col * 0.42 + ceil_cove * (edge_t * 0.18 + center_bounce * 0.36), vec3(0.36));
}
"""
		_ceiling_shader_cache = sh

	var mat := ShaderMaterial.new()
	mat.shader = _ceiling_shader_cache
	mat.set_shader_parameter("ceil_base", spec["ceil_base"])
	mat.set_shader_parameter("ceil_cove", spec["ceil_cove"])
	mat.set_shader_parameter("room_hx", ROOM_HX)
	mat.set_shader_parameter("room_hz", ROOM_HZ)
	return mat


static func _make_diffuser_material(col: Color, energy: float) -> ShaderMaterial:
	if _diffuser_shader_cache == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, cull_back;

uniform vec3 diffuser_color : source_color = vec3(1.0, 0.96, 0.90);
uniform float diffuser_energy = 3.0;

void fragment() {
	// Frosted backlit tournament LED softbox: warm bright core with smooth bezel edge falloff.
	vec2 d = abs(UV - vec2(0.5)) * 2.0;
	float edge_falloff = (1.0 - 0.20 * d.x * d.x) * (1.0 - 0.24 * d.y * d.y);
	float tube = 0.92 + 0.08 * cos((UV.y - 0.5) * 12.566);
	ALBEDO = diffuser_color * diffuser_energy * edge_falloff * tube;
}
"""
		_diffuser_shader_cache = sh

	var mat := ShaderMaterial.new()
	mat.shader = _diffuser_shader_cache
	mat.set_shader_parameter("diffuser_color", col)
	mat.set_shader_parameter("diffuser_energy", energy)
	return mat
