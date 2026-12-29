class_name TourCatalog
extends RefCounted

## Static 5-station Chinese 8-Ball Career Tour catalog.
## Each station binds a real physical table preset, race-to-N series format,
## AI difficulty + play-style weighting profile, explicit aim-assist whitelist,
## and honest physics-based cue/tip guidance (zero hidden accuracy modifiers).

const STATION_ORDER: Array[String] = [
	"tour_1_casual",
	"tour_2_xingpai",
	"tour_3_joy_fast",
	"tour_4_vintage_nap",
	"tour_5_masters_final",
]

const STATIONS := {
	"tour_1_casual": {
		"id": "tour_1_casual",
		"index": 1,
		"name": "红星街边休闲厅",
		"subtitle": "91mm 宽容慢台 · 单局定胜负",
		"venue_tag": "第一站 · 街头热身",
		"table_id": "club_casual",
		"race_to": 1,
		"alternate_break": true,
		"difficulty": "easy",
		"ai_style_profile": {
			"aggression": 1.35,
			"safety_bias": 0.20,
			"bank_bonus": 0.85,
			"position_weight": 0.90,
		},
		"opponent_id": "tour_1_huangmao",
		"ai_character_name": "黄毛阿强",
		"allowed_aim_modes": ["geometric_pro", "sight_line", "pro_none"],
		"default_aim_mode": "geometric_pro",
		"allow_top_down": true,
		"station_rules_revision": 1,
		"unlock_prev_station_id": "",
		"unlock_min_rank_tier": 1,
		"diff_from_prev": "巡回赛首站：91mm 宽容袋口配偏慢绒呢，适合熟悉实战短线与中八分色规则。",
		"rule_highlight": "竞技规则：关闭物理透视，可选实战短线 / 老炮准星 / 职业盲打，允许俯视看线。",
		"ai_persona_name": "黄毛阿强 · 莽撞快攻手",
		"ai_persona_desc": "红星厅黄毛快攻手，准头不赖、见球就莽，连杆起来很唬人，但爱上头冲难球，稳稳抓漏即可反杀。",
		"cue_advice": "慢台滚阻偏高，经典硬枫木杆配中硬皮头即可；长台推球略微加一成力道避免走短。",
		"unlock_hint": "初始已解锁",
	},
	"tour_2_xingpai": {
		"id": "tour_2_xingpai",
		"index": 2,
		"name": "星牌标准俱乐部",
		"subtitle": "85mm 国标赛台 · 抢 2 交替开球",
		"venue_tag": "第二站 · 俱乐部赛",
		"table_id": "xingpai_pro",
		"race_to": 2,
		"alternate_break": true,
		"difficulty": "medium",
		"ai_style_profile": {
			"aggression": 1.00,
			"safety_bias": 1.00,
			"bank_bonus": 1.00,
			"position_weight": 1.00,
		},
		"opponent_id": "tour_2_wanqing",
		"ai_character_name": "苏晚晴",
		"allowed_aim_modes": ["geometric_pro", "sight_line", "pro_none"],
		"default_aim_mode": "geometric_pro",
		"allow_top_down": true,
		"station_rules_revision": 1,
		"unlock_prev_station_id": "tour_1_casual",
		"unlock_min_rank_tier": 2,
		"diff_from_prev": "袋口由 91mm 收紧至国标 85mm，台速更均衡，赛制升级为抢 2 交替开球。",
		"rule_highlight": "抢 2 赛制：率先赢下 2 局夺冠，每局轮流开球，需兼顾进攻与局势衔接。",
		"ai_persona_name": "苏晚晴 · 攻守均衡派",
		"ai_persona_desc": "星牌俱乐部冰美式御姐，攻守节奏优雅犀利，嘴毒心细，绝不放过任何空门。",
		"cue_advice": "标准赛台库边弹性适中，枫木杆或碳纤低偏移杆配中硬皮头都很顺手；加塞前留意让点偏移。",
		"unlock_hint": "通关第一站或段位达到 L2 解锁",
	},
	"tour_3_joy_fast": {
		"id": "tour_3_joy_fast",
		"index": 3,
		"name": "大师快呢竞赛馆",
		"subtitle": "84mm 极速快呢 · 抢 2 交替开球",
		"venue_tag": "第三站 · 快呢争霸",
		"table_id": "joy_fast",
		"race_to": 2,
		"alternate_break": true,
		"difficulty": "medium",
		"ai_style_profile": {
			"aggression": 1.25,
			"safety_bias": 0.75,
			"bank_bonus": 1.10,
			"position_weight": 1.35,
		},
		"opponent_id": "tour_3_zixuan",
		"ai_character_name": "林子轩",
		"allowed_aim_modes": ["geometric_pro", "sight_line", "pro_none"],
		"default_aim_mode": "geometric_pro",
		"allow_top_down": true,
		"station_rules_revision": 1,
		"unlock_prev_station_id": "tour_2_xingpai",
		"unlock_min_rank_tier": 3,
		"diff_from_prev": "切换 84mm 极速快呢与高弹库边，母球滑行距离显著拉长、吃库旋转更敏感。",
		"rule_highlight": "快台控力考场：维持抢 2 交替开球，允许实战短线与俯视视角，切忌大力猛推跑过头。",
		"ai_persona_name": "林子轩 · 长台走位快枪",
		"ai_persona_desc": "极速快呢馆几何学霸，长台强攻配毫米级连续走位，抓到好球型一口气清台。",
		"cue_advice": "极速快呢低滚阻适合碳纤低偏移杆或轻巧白蜡杆配软/中皮头，小力加塞更容易控住母球停点。",
		"unlock_hint": "通关第二站或段位达到 L3 解锁",
	},
	"tour_4_vintage_nap": {
		"id": "tour_4_vintage_nap",
		"index": 4,
		"name": "复古绒呢紧袋馆",
		"subtitle": "81mm 顺逆毛紧袋 · 抢 3 交替开球",
		"venue_tag": "第四站 · 硬核考场",
		"table_id": "vintage_nap",
		"race_to": 3,
		"alternate_break": true,
		"difficulty": "hard",
		"ai_style_profile": {
			"aggression": 0.75,
			"safety_bias": 1.45,
			"bank_bonus": 0.90,
			"position_weight": 1.25,
		},
		"opponent_id": "tour_4_laozhou",
		"ai_character_name": "周爷",
		"allowed_aim_modes": ["sight_line", "pro_none"],
		"default_aim_mode": "sight_line",
		"allow_top_down": true,
		"station_rules_revision": 1,
		"unlock_prev_station_id": "tour_3_joy_fast",
		"unlock_min_rank_tier": 4,
		"diff_from_prev": "81mm 严苛紧袋 + 真实顺逆毛绒呢，升级为抢 3 长盘，并禁用实战短线辅助。",
		"rule_highlight": "新增限制：仅允许老炮准星或职业盲打（保留俯视），顺毛快、逆毛粘需实时调整力度。",
		"ai_persona_name": "周爷 · 控局防守大师",
		"ai_persona_desc": "保温杯不离手的复古球房老炮，吃透顺逆毛紧袋，最爱做贴库死斯诺克折磨对手。",
		"cue_advice": "81mm 紧袋容错极小且存在顺逆毛阻力差，白蜡小头杆便于近障细微让球，软皮头可增大极限拉杆打点半径。",
		"unlock_hint": "通关第三站或段位达到 L4 解锁",
	},
	"tour_5_masters_final": {
		"id": "tour_5_masters_final",
		"index": 5,
		"name": "中八大师总决赛",
		"subtitle": "81mm 顺逆毛赛台 · 抢 3 禁俯视",
		"venue_tag": "终极站 · 大师决赛",
		"table_id": "vintage_nap",
		"race_to": 3,
		"alternate_break": true,
		"difficulty": "hard",
		"ai_style_profile": {
			"aggression": 1.20,
			"safety_bias": 1.10,
			"bank_bonus": 1.15,
			"position_weight": 1.35,
		},
		"opponent_id": "tour_5_luting",
		"ai_character_name": "陆霆",
		"allowed_aim_modes": ["sight_line", "pro_none"],
		"default_aim_mode": "sight_line",
		"allow_top_down": false,
		"station_rules_revision": 1,
		"unlock_prev_station_id": "tour_4_vintage_nap",
		"unlock_min_rank_tier": 5,
		"diff_from_prev": "延续 81mm 顺逆毛紧袋与抢 3 赛制，新增禁俯视拟真视角，对手转为强攻清台型。",
		"rule_highlight": "终极限制：仅允许老炮准星 / 职业盲打，且全程禁用俯视视角，完全依托第一人称环绕看线。",
		"ai_persona_name": "陆霆 · 清台终结者",
		"ai_persona_desc": "中八总决赛冷峻冠军，兼具铁血防守与爆发清台实力，决赛台漏一次球就可能被清台。",
		"cue_advice": "强侧塞走位可选碳纤低偏移杆减少让点偏差，冲球炸堆可换重型杆配硬皮头提升初速传递。",
		"unlock_hint": "通关第四站或段位达到 L5 解锁",
	},
}


static func is_valid_station_id(id: String) -> bool:
	return STATIONS.has(id)


static func get_station(id: String) -> Dictionary:
	if not STATIONS.has(id):
		return {}
	return (STATIONS[id] as Dictionary).duplicate(true)


static func get_all_stations() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for sid in STATION_ORDER:
		out.append((STATIONS[sid] as Dictionary).duplicate(true))
	return out


static func get_next_station_id(id: String) -> String:
	var idx := STATION_ORDER.find(id)
	if idx < 0 or idx + 1 >= STATION_ORDER.size():
		return ""
	return STATION_ORDER[idx + 1]


static func is_station_unlocked(
	station_id: String,
	tour_clears: Dictionary,
	rank_tier: int
) -> bool:
	if not STATIONS.has(station_id):
		return false
	var st: Dictionary = STATIONS[station_id]
	var prev_id := str(st.get("unlock_prev_station_id", ""))
	if prev_id.is_empty():
		return true
	var min_tier := int(st.get("unlock_min_rank_tier", 1))
	if rank_tier >= min_tier:
		return true
	if tour_clears.has(prev_id) and _is_clear_entry_passed(tour_clears[prev_id]):
		return true
	return false


static func get_all_ui_strings() -> Array[String]:
	var strings: Array[String] = []
	for sid in STATION_ORDER:
		var st: Dictionary = STATIONS[sid]
		for key in [
			"name",
			"subtitle",
			"venue_tag",
			"diff_from_prev",
			"rule_highlight",
			"ai_character_name",
			"ai_persona_name",
			"ai_persona_desc",
			"cue_advice",
			"unlock_hint",
		]:
			var s := str(st.get(key, ""))
			if not s.is_empty():
				strings.append(s)
	return strings


static func _is_clear_entry_passed(val: Variant) -> bool:
	if val is bool:
		return val
	if typeof(val) == TYPE_INT or typeof(val) == TYPE_FLOAT:
		return int(val) > 0
	if val is Dictionary:
		var d := val as Dictionary
		if bool(d.get("cleared", false)):
			return true
		if int(d.get("wins", 0)) > 0:
			return true
		if int(d.get("clear_count", 0)) > 0:
			return true
		if int(d.get("clears", 0)) > 0:
			return true
	return false
