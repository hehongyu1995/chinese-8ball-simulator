class_name EquipmentCatalog
extends RefCounted

## Static catalog of playable tables, cues, and leather tips for Chinese 8-Ball.
## All differences are strictly physical parameters plus visual/audio/haptic feel;
## zero hidden aim or gesture cheats exist anywhere in this catalog.

const DEFAULT_TABLE_ID := "xingpai_pro"
const DEFAULT_CUE_ID := "maple_classic"
const DEFAULT_TIP_ID := "tip_medium"

const TABLE_ORDER: Array[String] = [
	"club_casual",
	"xingpai_pro",
	"joy_fast",
	"vintage_nap",
]

const CUE_ORDER: Array[String] = [
	"maple_classic",
	"ash_snooker",
	"carbon_ld",
	"heavy_power",
]

const TIP_ORDER: Array[String] = [
	"tip_soft",
	"tip_medium",
	"tip_hard",
]

const TABLES := {
	"club_casual": {
		"id": "club_casual",
		"name": "街边休闲厅",
		"subtitle": "宽松大袋 · 暖橄榄绿复古条纹呢",
		"feel_summary": "91mm 宽容袋口，台呢略慢稳重，适合轻松连杆与新手建立手感",
		"table_spec_overrides": {
			"corner_opening": 0.091,
			"side_opening": 0.093,
			"corner_jaw_radius": 0.042,
			"side_jaw_radius": 0.038,
		},
		"physics_overrides": {
			"mu_r": 0.018,
			"mu_s": 0.21,
			"mu_sp": 0.046,
			"mu_nap": 0.0,
			"e_c": 0.74,
			"mu_c": 0.18,
		},
		"visual": {
			"cloth_tex": "res://assets/textures/equipment/cloth_club_casual.png",
			"cloth_pattern_strength": 0.88,
			"wood_tex": "res://assets/textures/equipment/wood_walnut_casual.png",
			"base": Color(0.24, 0.48, 0.22),
			"edge": Color(0.16, 0.34, 0.14),
			"sheen": Color(0.30, 0.52, 0.24),
			"marking": Color(0.92, 0.94, 0.86),
			"cushion": Color(0.18, 0.42, 0.17),
			"lip": Color(0.08, 0.22, 0.08),
			"wood_tint": Color(0.95, 0.88, 0.80),
			"metal_color": Color(0.76, 0.66, 0.42),
		},
		"audio": {
			"cushion_pitch": 0.93,
			"roll_gain": 1.06,
		},
		"haptics": {
			"roll_density": 1.15,
		},
		"ratings": {
			"speed": 2,
			"pocket_tightness": 1,
			"cushion_bounce": 2,
			"nap_effect": 0,
		},
	},
	"xingpai_pro": {
		"id": "xingpai_pro",
		"name": "星牌标准赛台",
		"subtitle": "国标 85mm · 赛事翠绿星徽暗纹呢",
		"feel_summary": "标准中式八球竞技参数，库边与台速均衡，15 关教学与大赛基准台",
		"table_spec_overrides": {
			"corner_opening": 0.085,
			"side_opening": 0.087,
			"corner_jaw_radius": 0.045,
			"side_jaw_radius": 0.040,
		},
		"physics_overrides": {
			"mu_r": 0.015,
			"mu_s": 0.20,
			"mu_sp": 0.044,
			"mu_nap": 0.0,
			"e_c": 0.78,
			"mu_c": 0.20,
		},
		"visual": {
			"cloth_tex": "res://assets/textures/equipment/cloth_xingpai_pro.png",
			"cloth_pattern_strength": 0.88,
			"wood_tex": "res://assets/textures/table/rosewood_albedo.png",
			"base": Color(0.165, 0.565, 0.225),
			"edge": Color(0.115, 0.435, 0.165),
			"sheen": Color(0.28, 0.58, 0.24),
			"marking": Color(0.90, 0.94, 0.88),
			"cushion": Color(0.145, 0.505, 0.200),
			"lip": Color(0.068, 0.275, 0.105),
			"wood_tint": Color(0.96, 0.92, 0.88),
			"metal_color": Color(0.80, 0.82, 0.84),
		},
		"audio": {
			"cushion_pitch": 1.00,
			"roll_gain": 1.00,
		},
		"haptics": {
			"roll_density": 1.00,
		},
		"ratings": {
			"speed": 3,
			"pocket_tightness": 3,
			"cushion_bounce": 3,
			"nap_effect": 0,
		},
	},
	"joy_fast": {
		"id": "joy_fast",
		"name": "大师快呢赛台",
		"subtitle": "极速快呢 · 赛级钴蓝棱纹暗花呢",
		"feel_summary": "84mm 紧凑袋口，超低滚阻快呢 + 高弹新库，轻推跑全场、加塞吃库走位极灵敏",
		"table_spec_overrides": {
			"corner_opening": 0.084,
			"side_opening": 0.086,
			"corner_jaw_radius": 0.045,
			"side_jaw_radius": 0.040,
		},
		"physics_overrides": {
			"mu_r": 0.0115,
			"mu_s": 0.175,
			"mu_sp": 0.040,
			"mu_nap": 0.0,
			"e_c": 0.83,
			"mu_c": 0.24,
		},
		"visual": {
			"cloth_tex": "res://assets/textures/equipment/cloth_joy_fast.png",
			"cloth_pattern_strength": 0.88,
			"wood_tex": "res://assets/textures/equipment/wood_ebony_pro.png",
			"base": Color(0.075, 0.435, 0.585),
			"edge": Color(0.042, 0.275, 0.395),
			"sheen": Color(0.12, 0.38, 0.48),
			"marking": Color(0.86, 0.93, 0.96),
			"cushion": Color(0.062, 0.365, 0.495),
			"lip": Color(0.024, 0.165, 0.245),
			"wood_tint": Color(0.92, 0.94, 0.96),
			"metal_color": Color(0.84, 0.88, 0.92),
		},
		"audio": {
			"cushion_pitch": 1.07,
			"roll_gain": 0.88,
		},
		"haptics": {
			"roll_density": 0.82,
		},
		"ratings": {
			"speed": 5,
			"pocket_tightness": 4,
			"cushion_bounce": 5,
			"nap_effect": 0,
		},
	},
	"vintage_nap": {
		"id": "vintage_nap",
		"name": "复古绒呢紧袋馆",
		"subtitle": "81mm 偏紧袋 · 顺逆毛深墨菱格绒呢",
		"feel_summary": "严苛 81mm 偏紧袋口 + 真实顺逆毛（向置球点顺毛快、回拉逆毛粘），硬核控力考场",
		"table_spec_overrides": {
			"corner_opening": 0.081,
			"side_opening": 0.083,
			"corner_jaw_radius": 0.047,
			"side_jaw_radius": 0.042,
		},
		"physics_overrides": {
			"mu_r": 0.0165,
			"mu_s": 0.205,
			"mu_sp": 0.045,
			"mu_nap": 0.0015,
			"e_c": 0.75,
			"mu_c": 0.21,
		},
		"visual": {
			"cloth_tex": "res://assets/textures/equipment/cloth_vintage_nap.png",
			"cloth_pattern_strength": 0.90,
			"wood_tex": "res://assets/textures/equipment/wood_walnut_casual.png",
			"base": Color(0.10, 0.34, 0.26),
			"edge": Color(0.06, 0.21, 0.16),
			"sheen": Color(0.16, 0.40, 0.30),
			"marking": Color(0.88, 0.85, 0.74),
			"cushion": Color(0.085, 0.285, 0.215),
			"lip": Color(0.038, 0.145, 0.105),
			"wood_tint": Color(0.76, 0.64, 0.54),
			"metal_color": Color(0.82, 0.70, 0.38),
		},
		"audio": {
			"cushion_pitch": 0.95,
			"roll_gain": 1.08,
		},
		"haptics": {
			"roll_density": 1.12,
		},
		"ratings": {
			"speed": 2,
			"pocket_tightness": 5,
			"cushion_bounce": 2,
			"nap_effect": 4,
		},
	},
}

const CUES := {
	"maple_classic": {
		"id": "maple_classic",
		"name": "经典硬枫木杆 (19oz)",
		"subtitle": "四尖松石插角 · 标准让点基准",
		"feel_summary": "传统硬枫木前节，手感温润均衡，加塞让点真实自然",
		"physics_overrides": {
			"cue_mass": 0.54,
			"k_squirt": 0.065,
			"cue_tip_radius": 0.0063,
			"cue_butt_radius": 0.0162,
		},
		"visual": {
			"shaft_tex": "res://assets/textures/table/maple_albedo.png",
			"shaft_tint": Color(1.0, 0.98, 0.95),
			"shaft_roughness": 0.26,
			"butt_tex": "res://assets/textures/equipment/cue_butt_maple_inlay.png",
			"butt_tint": Color(1.0, 1.0, 1.0),
			"joint_color": Color(0.84, 0.72, 0.40),
			"ferrule_color": Color(0.95, 0.94, 0.90),
			"wrap_color": Color(0.11, 0.11, 0.13),
			"tip_radius": 0.0063,
			"butt_radius": 0.0162,
		},
		"audio": {
			"cue_pitch": 1.00,
		},
		"haptics": {
			"sharpness": 1.00,
		},
		"ratings": {
			"low_deflection": 2,
			"power_transfer": 3,
			"finesse": 3,
		},
	},
	"ash_snooker": {
		"id": "ash_snooker",
		"name": "英式白蜡小头杆 (17.5oz)",
		"subtitle": "白蜡箭羽纹 · 黑檀拼接细尖头",
		"feel_summary": "10.6mm 细前节与轻巧杆身，小力推球精准灵动，近障避让空间更大",
		"physics_overrides": {
			"cue_mass": 0.49,
			"k_squirt": 0.052,
			"cue_tip_radius": 0.0053,
			"cue_butt_radius": 0.0154,
		},
		"visual": {
			"shaft_tex": "res://assets/textures/equipment/cue_shaft_ash.png",
			"shaft_tint": Color(0.98, 0.95, 0.88),
			"shaft_roughness": 0.30,
			"butt_tex": "res://assets/textures/equipment/cue_butt_ebony_splice.png",
			"butt_tint": Color(1.0, 1.0, 1.0),
			"joint_color": Color(0.88, 0.74, 0.32),
			"ferrule_color": Color(0.86, 0.74, 0.36),
			"wrap_color": Color(0.08, 0.07, 0.07),
			"tip_radius": 0.0053,
			"butt_radius": 0.0154,
		},
		"audio": {
			"cue_pitch": 1.05,
		},
		"haptics": {
			"sharpness": 1.08,
		},
		"ratings": {
			"low_deflection": 3,
			"power_transfer": 2,
			"finesse": 5,
		},
	},
	"carbon_ld": {
		"id": "carbon_ld",
		"name": "黑科技碳纤低偏移杆 (19oz)",
		"subtitle": "3K 斜纹碳纤 · 电光青科技环",
		"feel_summary": "极低加塞让点偏移，强左右塞几乎指哪打哪，反馈干脆清脆",
		"physics_overrides": {
			"cue_mass": 0.54,
			"k_squirt": 0.028,
			"cue_tip_radius": 0.0061,
			"cue_butt_radius": 0.0160,
		},
		"visual": {
			"shaft_tex": "res://assets/textures/equipment/cue_shaft_carbon.png",
			"shaft_tint": Color(0.92, 0.94, 0.98),
			"shaft_roughness": 0.34,
			"butt_tex": "res://assets/textures/equipment/cue_butt_carbon_cyber.png",
			"butt_tint": Color(1.0, 1.0, 1.0),
			"joint_color": Color(0.78, 0.84, 0.90),
			"ferrule_color": Color(0.96, 0.97, 0.99),
			"wrap_color": Color(0.07, 0.09, 0.12),
			"tip_radius": 0.0061,
			"butt_radius": 0.0160,
		},
		"audio": {
			"cue_pitch": 1.09,
		},
		"haptics": {
			"sharpness": 1.18,
		},
		"ratings": {
			"low_deflection": 5,
			"power_transfer": 4,
			"finesse": 4,
		},
	},
	"heavy_power": {
		"id": "heavy_power",
		"name": "紫檀云纹重型杆 (21oz)",
		"subtitle": "烤枫前节 · 紫檀暗金云纹后把",
		"feel_summary": "21oz 沉稳重杆，冲球炸堆与长台穿透力极强，强侧塞需提前预留让点",
		"physics_overrides": {
			"cue_mass": 0.61,
			"k_squirt": 0.074,
			"cue_tip_radius": 0.0066,
			"cue_butt_radius": 0.0168,
		},
		"visual": {
			"shaft_tex": "res://assets/textures/equipment/cue_shaft_roasted.png",
			"shaft_tint": Color(1.0, 0.98, 0.95),
			"shaft_roughness": 0.25,
			"butt_tex": "res://assets/textures/equipment/cue_butt_dragon_rosewood.png",
			"butt_tint": Color(1.0, 1.0, 1.0),
			"joint_color": Color(0.90, 0.74, 0.34),
			"ferrule_color": Color(0.84, 0.68, 0.30),
			"ferrule_metallic": 0.85,
			"wrap_color": Color(0.14, 0.06, 0.05),
			"tip_radius": 0.0066,
			"butt_radius": 0.0168,
		},
		"audio": {
			"cue_pitch": 0.93,
		},
		"haptics": {
			"sharpness": 0.88,
		},
		"ratings": {
			"low_deflection": 1,
			"power_transfer": 5,
			"finesse": 2,
		},
	},
}

const TIPS := {
	"tip_soft": {
		"id": "tip_soft",
		"name": "软皮头 (S · 极限咬球)",
		"subtitle": "高抓球摩擦 · 最大打点半径 0.84R",
		"feel_summary": "柔韧咬球包裹感强，适合细腻低杆与极端强塞走位，击打声低沉绵厚",
		"physics_overrides": {
			"e_tip": 0.67,
			"max_tip_offset": 0.84,
		},
		"visual": {
			"color": Color(0.14, 0.34, 0.62),
		},
		"audio": {
			"cue_pitch": 0.94,
		},
		"haptics": {
			"sharpness": 0.86,
		},
		"ratings": {
			"spin_bite": 5,
			"power_transfer": 2,
			"control_margin": 5,
		},
	},
	"tip_medium": {
		"id": "tip_medium",
		"name": "中硬皮头 (M · 赛级均衡)",
		"subtitle": "均衡弹性 · 最大打点半径 0.80R",
		"feel_summary": "咬球与传力黄金平衡，比赛与教学标准配置，各类杆法稳定可靠",
		"physics_overrides": {
			"e_tip": 0.72,
			"max_tip_offset": 0.80,
		},
		"visual": {
			"color": Color(0.22, 0.44, 0.66),
		},
		"audio": {
			"cue_pitch": 1.00,
		},
		"haptics": {
			"sharpness": 1.00,
		},
		"ratings": {
			"spin_bite": 3,
			"power_transfer": 3,
			"control_margin": 3,
		},
	},
	"tip_hard": {
		"id": "tip_hard",
		"name": "硬皮头 (H · 晶石爆裂)",
		"subtitle": "清脆高弹 · 最大打点半径 0.74R",
		"feel_summary": "高恢复系数直传爆发力，冲球与长台定位利落，极端边缘加塞需防滑杆",
		"physics_overrides": {
			"e_tip": 0.78,
			"max_tip_offset": 0.74,
		},
		"visual": {
			"color": Color(0.18, 0.16, 0.20),
		},
		"audio": {
			"cue_pitch": 1.08,
		},
		"haptics": {
			"sharpness": 1.16,
		},
		"ratings": {
			"spin_bite": 2,
			"power_transfer": 5,
			"control_margin": 2,
		},
	},
}


static func is_valid_table_id(id: String) -> bool:
	return TABLES.has(id)


static func is_valid_cue_id(id: String) -> bool:
	return CUES.has(id)


static func is_valid_tip_id(id: String) -> bool:
	return TIPS.has(id)


static func get_table(id: String) -> Dictionary:
	var key := id if TABLES.has(id) else DEFAULT_TABLE_ID
	return (TABLES[key] as Dictionary).duplicate(true)


static func get_cue(id: String) -> Dictionary:
	var key := id if CUES.has(id) else DEFAULT_CUE_ID
	return (CUES[key] as Dictionary).duplicate(true)


static func get_tip(id: String) -> Dictionary:
	var key := id if TIPS.has(id) else DEFAULT_TIP_ID
	return (TIPS[key] as Dictionary).duplicate(true)


static func get_all_tables() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in TABLE_ORDER:
		out.append((TABLES[id] as Dictionary).duplicate(true))
	return out


static func get_all_cues() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in CUE_ORDER:
		out.append((CUES[id] as Dictionary).duplicate(true))
	return out


static func get_all_tips() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for id in TIP_ORDER:
		out.append((TIPS[id] as Dictionary).duplicate(true))
	return out


static func get_all_ui_strings() -> Array[String]:
	var strings: Array[String] = []
	for id in TABLE_ORDER:
		var t: Dictionary = TABLES[id]
		strings.append(str(t["name"]))
		strings.append(str(t["subtitle"]))
		strings.append(str(t["feel_summary"]))
	for id in CUE_ORDER:
		var c: Dictionary = CUES[id]
		strings.append(str(c["name"]))
		strings.append(str(c["subtitle"]))
		strings.append(str(c["feel_summary"]))
	for id in TIP_ORDER:
		var tip: Dictionary = TIPS[id]
		strings.append(str(tip["name"]))
		strings.append(str(tip["subtitle"]))
		strings.append(str(tip["feel_summary"]))
	return strings
