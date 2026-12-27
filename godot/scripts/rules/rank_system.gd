class_name RankSystem
extends RefCounted

## Pure-static 6-tier progression rank calculator, independent honor badges,
## and 9-kind skill callout codex metadata. Consumes ProgressStore via stable
## IDs only — never parses Chinese display text for rule checks.

const STATION_1 := "tour_1_casual"
const STATION_2 := "tour_2_xingpai"
const STATION_3 := "tour_3_joy_fast"
const STATION_4 := "tour_4_vintage_nap"
const STATION_5 := "tour_5_masters_final"

const GHOST_TIER_3 := "3"
const GHOST_TIER_4 := "4"
const GHOST_TIER_5 := "5"
const GHOST_TIER_6 := "6"
const GHOST_TIER_8 := "8"
const GHOST_TIER_10 := "10"

const PRO_OR_FAST_TABLES: Array[String] = ["xingpai_pro", "joy_fast", "vintage_nap"]
const FAST_OR_TIGHT_TABLES: Array[String] = ["joy_fast", "vintage_nap"]
const TIGHT_TABLE := "vintage_nap"

const CALLOUT_MEDAL_THRESHOLDS: Array[int] = [1, 5, 20]
const CALLOUT_MEDAL_LABELS: Array[String] = ["未获章", "铜章", "银章", "金章"]

const RANK_NAMES: Array[String] = [
	"",
	"初入球房",
	"街边熟手",
	"球房常客",
	"城市球手",
	"省级劲旅",
	"中八大师",
]

const HONOR_DEFS: Array[Dictionary] = [
	{
		"id": "no_assist_clear",
		"title": "无辅清台大师",
		"desc": "任意踢馆站或幽灵认证以全程职业盲打通关",
	},
	{
		"id": "no_top_down_champ",
		"title": "禁俯视冠军",
		"desc": "第 4 站或第 5 站以全程禁俯视拟真视角通关",
	},
	{
		"id": "academy_all_master",
		"title": "学院全金章",
		"desc": "15 关教学学院全部获得大师金章（≥ 15）",
	},
	{
		"id": "break_and_run_hunter",
		"title": "炸清猎手",
		"desc": "正式生涯累计达成至少 1 次炸清",
	},
	{
		"id": "ghost_8_slayer",
		"title": "幽灵终结者",
		"desc": "通过 8 球幽灵认证挑战",
	},
	{
		"id": "ghost_10_master",
		"title": "十球清台大师",
		"desc": "通过 10 球幽灵认证挑战",
	},
	{
		"id": "realistic_stroke_master",
		"title": "拟真出杆大师",
		"desc": "以拟真直拉出杆通关任意踢馆站或幽灵认证",
	},
]

const CALLOUT_META := {
	"clean_swish": {
		"title": "空心入袋",
		"desc": "零碰袋角 · 丝滑直进",
		"thresholds": [1, 5, 20],
		"accent": Color(0.14, 0.90, 0.68),
	},
	"jaw_kiss": {
		"title": "擦角进袋",
		"desc": "轻蹭袋角 · 稳稳入袋",
		"thresholds": [1, 5, 20],
		"accent": Color(0.30, 0.80, 0.88),
	},
	"jaw_rattle": {
		"title": "晃袋险进",
		"desc": "连撞袋角 ≥ 2 次 · 极限落袋",
		"thresholds": [1, 5, 20],
		"accent": Color(0.98, 0.56, 0.32),
	},
	"bank": {
		"title": "一库翻袋",
		"desc": "镜像弹库 · 一库入袋",
		"thresholds": [1, 5, 20],
		"accent": Color(1.0, 0.66, 0.18),
	},
	"multi_bank": {
		"title": "折线神球",
		"desc": "多库反射 · 连续翻袋",
		"thresholds": [1, 5, 20],
		"accent": Color(1.0, 0.34, 0.68),
	},
	"combo": {
		"title": "隔山打牛",
		"desc": "借力传球 · 组合入袋",
		"thresholds": [1, 5, 20],
		"accent": Color(0.24, 0.84, 1.0),
	},
	"carom": {
		"title": "借力折射",
		"desc": "二次碰球或一库解球进袋",
		"thresholds": [1, 5, 20],
		"accent": Color(0.42, 0.66, 1.0),
	},
	"masse": {
		"title": "香蕉弧线",
		"desc": "高抬扎杆 · 绕障弧线入袋",
		"thresholds": [1, 5, 20],
		"accent": Color(0.76, 0.38, 1.0),
	},
	"break_pot": {
		"title": "开球炸进",
		"desc": "开球冲袋 · 强势开局",
		"thresholds": [1, 5, 20],
		"accent": Color(1.0, 0.62, 0.16),
	},
}


static func get_rank_name(tier: int) -> String:
	var idx := clampi(tier, 1, 6)
	return RANK_NAMES[idx]


static func get_callout_meta(kind: String) -> Dictionary:
	var k := kind.strip_edges()
	if not CALLOUT_META.has(k):
		return {}
	var src: Dictionary = CALLOUT_META[k]
	return {
		"kind": k,
		"title": str(src["title"]),
		"desc": str(src["desc"]),
		"thresholds": CALLOUT_MEDAL_THRESHOLDS.duplicate(),
		"accent": src["accent"],
	}


static func compute_tier_for_store(store: ProgressStore) -> int:
	if store == null:
		return 1
	var total_stars := _get_total_stars(store)
	var ghosts := store.get_ghost_records()
	return _compute_raw_tier(store, ghosts, total_stars)


static func compute_rank_summary(store: ProgressStore) -> Dictionary:
	var total_stars := 0
	var ghosts: Dictionary = {}
	var stored_peak := 1
	var computed_tier := 1
	if store != null:
		total_stars = _get_total_stars(store)
		ghosts = store.get_ghost_records()
		stored_peak = store.get_peak_rank_tier()
		computed_tier = _compute_raw_tier(store, ghosts, total_stars)

	var peak_tier := clampi(maxi(computed_tier, stored_peak), 1, 6)
	var tier := peak_tier
	var next_tier := mini(6, tier + 1) if tier < 6 else 6
	var next_name := get_rank_name(next_tier) if tier < 6 else ""
	var requirements: Array[Dictionary] = []
	if tier < 6:
		requirements = _build_requirements_for_tier(tier + 1, store, ghosts, total_stars)

	var honors := _evaluate_honors(store, ghosts)
	var unlocked_titles: Array[String] = []
	for h in honors:
		if bool(h.get("unlocked", false)):
			unlocked_titles.append(str(h.get("title", "")))

	return {
		"tier": tier,
		"peak_tier": peak_tier,
		"name": get_rank_name(tier),
		"next_tier": next_tier,
		"next_name": next_name,
		"requirements": requirements,
		"honors": honors,
		"unlocked_titles": unlocked_titles,
		"total_stars": total_stars,
	}


static func get_all_ui_strings() -> Array[String]:
	var out: Array[String] = []
	for i in range(1, RANK_NAMES.size()):
		out.append(RANK_NAMES[i])
	for label in CALLOUT_MEDAL_LABELS:
		out.append(label)
	for h in HONOR_DEFS:
		out.append(str(h["title"]))
		out.append(str(h["desc"]))
	for k in ProgressStore.CALLOUT_KINDS:
		var meta: Dictionary = CALLOUT_META.get(k, {})
		if not meta.is_empty():
			out.append(str(meta["title"]))
			out.append(str(meta["desc"]))
	# Static requirement templates for Tiers 2..6
	out.append("通关第 1 站「街边休闲厅」")
	out.append("任意球台完成 3 球幽灵认证")
	out.append("教学学院总星数 ≥ 15")
	out.append("通关第 2 站「星牌标准赛台」")
	out.append("在星牌 / 大师快呢 / 复古绒呢完成 4 球幽灵认证")
	out.append("通关第 3 站「大师快呢赛台」")
	out.append("在大师快呢 / 复古绒呢完成 5 球幽灵认证")
	out.append("通关第 4 站「复古绒呢紧袋馆」")
	out.append("在复古绒呢紧袋馆以老炮准星或职业盲打完成 6 球幽灵认证")
	out.append("通关第 5 站「总决赛」（唯一入口）")
	return out


static func _get_total_stars(store: ProgressStore) -> int:
	if store == null:
		return 0
	var summary := store.get_summary(15)
	return maxi(0, int(summary.get("total_stars", 0)))


static func _get_ghost_entry(ghosts: Dictionary, tier_key: String) -> Dictionary:
	var raw: Variant = ghosts.get(tier_key, null)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


static func _is_ghost_certified(ghosts: Dictionary, tier_key: String) -> bool:
	var entry := _get_ghost_entry(ghosts, tier_key)
	return bool(entry.get("certified", false))


static func _ghost_cleared_any_table(ghosts: Dictionary, tier_key: String, allowed_tables: Array[String], require_sight_or_harder: bool = false) -> bool:
	var entry := _get_ghost_entry(ghosts, tier_key)
	if not bool(entry.get("certified", false)):
		return false
	var field := "sight_line_or_harder_tables" if require_sight_or_harder else "tables_cleared"
	var raw_tables: Variant = entry.get(field, [])
	if not (raw_tables is Array):
		return false
	for item in (raw_tables as Array):
		if allowed_tables.has(str(item)):
			return true
	return false


static func _compute_raw_tier(store: ProgressStore, ghosts: Dictionary, total_stars: int) -> int:
	if store.is_tour_station_cleared(STATION_5):
		return 6
	if store.is_tour_station_cleared(STATION_4) or _ghost_cleared_any_table(ghosts, GHOST_TIER_6, [TIGHT_TABLE], true):
		return 5
	if store.is_tour_station_cleared(STATION_3) or _ghost_cleared_any_table(ghosts, GHOST_TIER_5, FAST_OR_TIGHT_TABLES, false):
		return 4
	if store.is_tour_station_cleared(STATION_2) or _ghost_cleared_any_table(ghosts, GHOST_TIER_4, PRO_OR_FAST_TABLES, false):
		return 3
	if store.is_tour_station_cleared(STATION_1) or _is_ghost_certified(ghosts, GHOST_TIER_3) or total_stars >= 15:
		return 2
	return 1


static func _build_requirements_for_tier(target_tier: int, store: ProgressStore, ghosts: Dictionary, total_stars: int) -> Array[Dictionary]:
	var reqs: Array[Dictionary] = []
	if store == null:
		return reqs
	match target_tier:
		2:
			var s1 := store.is_tour_station_cleared(STATION_1)
			var g3 := _is_ghost_certified(ghosts, GHOST_TIER_3)
			reqs.append({
				"id": "tour_1_casual",
				"label": "通关第 1 站「街边休闲厅」",
				"done": s1,
				"current": 1 if s1 else 0,
				"target": 1,
			})
			reqs.append({
				"id": "ghost_3_any",
				"label": "任意球台完成 3 球幽灵认证",
				"done": g3,
				"current": 1 if g3 else 0,
				"target": 1,
			})
			reqs.append({
				"id": "academy_stars_15",
				"label": "教学学院总星数 ≥ 15",
				"done": total_stars >= 15,
				"current": mini(total_stars, 15),
				"target": 15,
			})
		3:
			var s2 := store.is_tour_station_cleared(STATION_2)
			var g4 := _ghost_cleared_any_table(ghosts, GHOST_TIER_4, PRO_OR_FAST_TABLES, false)
			reqs.append({
				"id": "tour_2_xingpai",
				"label": "通关第 2 站「星牌标准赛台」",
				"done": s2,
				"current": 1 if s2 else 0,
				"target": 1,
			})
			reqs.append({
				"id": "ghost_4_pro",
				"label": "在星牌 / 大师快呢 / 复古绒呢完成 4 球幽灵认证",
				"done": g4,
				"current": 1 if g4 else 0,
				"target": 1,
			})
		4:
			var s3 := store.is_tour_station_cleared(STATION_3)
			var g5 := _ghost_cleared_any_table(ghosts, GHOST_TIER_5, FAST_OR_TIGHT_TABLES, false)
			reqs.append({
				"id": "tour_3_joy_fast",
				"label": "通关第 3 站「大师快呢赛台」",
				"done": s3,
				"current": 1 if s3 else 0,
				"target": 1,
			})
			reqs.append({
				"id": "ghost_5_fast",
				"label": "在大师快呢 / 复古绒呢完成 5 球幽灵认证",
				"done": g5,
				"current": 1 if g5 else 0,
				"target": 1,
			})
		5:
			var s4 := store.is_tour_station_cleared(STATION_4)
			var g6 := _ghost_cleared_any_table(ghosts, GHOST_TIER_6, [TIGHT_TABLE], true)
			reqs.append({
				"id": "tour_4_vintage_nap",
				"label": "通关第 4 站「复古绒呢紧袋馆」",
				"done": s4,
				"current": 1 if s4 else 0,
				"target": 1,
			})
			reqs.append({
				"id": "ghost_6_tight_sight",
				"label": "在复古绒呢紧袋馆以老炮准星或职业盲打完成 6 球幽灵认证",
				"done": g6,
				"current": 1 if g6 else 0,
				"target": 1,
			})
		6:
			var s5 := store.is_tour_station_cleared(STATION_5)
			reqs.append({
				"id": "tour_5_masters_final",
				"label": "通关第 5 站「总决赛」（唯一入口）",
				"done": s5,
				"current": 1 if s5 else 0,
				"target": 1,
			})
	return reqs


static func _evaluate_honors(store: ProgressStore, ghosts: Dictionary) -> Array[Dictionary]:
	var has_no_assist := false
	var has_no_top_down := false
	var has_realistic_stroke := false
	var master_count := 0
	var break_and_runs := 0
	if store != null:
		var all_clears := store.get_all_tour_clears()
		for sid_var in all_clears.keys():
			var rec_var: Variant = all_clears[sid_var]
			if rec_var is Dictionary:
				var rec := rec_var as Dictionary
				if bool(rec.get("pro_none_clear", false)):
					has_no_assist = true
				if bool(rec.get("cleared", false)) and bool(rec.get("realistic_stroke_clear", false)):
					has_realistic_stroke = true
		for tier_var in ghosts.keys():
			var g_var: Variant = ghosts[tier_var]
			if g_var is Dictionary:
				var g_rec := g_var as Dictionary
				if bool(g_rec.get("pro_none_clear", false)):
					has_no_assist = true
				if bool(g_rec.get("certified", false)) and bool(g_rec.get("realistic_stroke_clear", false)):
					has_realistic_stroke = true
		var s4 := store.get_tour_station_record(STATION_4)
		var s5 := store.get_tour_station_record(STATION_5)
		has_no_top_down = bool(s4.get("no_top_down_clear", false)) or bool(s5.get("no_top_down_clear", false))
		master_count = store.get_master_clear_count()
		var career := store.get_career_stats()
		break_and_runs = int(career.get("break_and_runs", 0))

	var status := {
		"no_assist_clear": has_no_assist,
		"no_top_down_champ": has_no_top_down,
		"academy_all_master": master_count >= 15,
		"break_and_run_hunter": break_and_runs >= 1,
		"ghost_8_slayer": _is_ghost_certified(ghosts, GHOST_TIER_8),
		"ghost_10_master": _is_ghost_certified(ghosts, GHOST_TIER_10),
		"realistic_stroke_master": has_realistic_stroke,
	}

	var out: Array[Dictionary] = []
	for def in HONOR_DEFS:
		var hid := str(def["id"])
		out.append({
			"id": hid,
			"title": str(def["title"]),
			"desc": str(def["desc"]),
			"unlocked": bool(status.get(hid, false)),
		})
	return out
