class_name ShotCalloutClassifier
extends RefCounted

## Pure-rules physics classifier converting C++20 ShotSummary events + shot input
## into Forza-Horizon-style billiard skill callouts (type, Chinese name, subtitle,
## points, badge accent color, voice clip id, and authentic billiard ball palette).
## 100% decoupled from rendering & audio — reusable across FreePlay, Challenge, and Arcade.

const BALL_COLORS: Array[Color] = [
	Color(0.96, 0.95, 0.92), # 0: Cue ball (ivory white)
	Color(0.95, 0.78, 0.12), # 1: Yellow
	Color(0.14, 0.36, 0.84), # 2: Blue
	Color(0.86, 0.16, 0.16), # 3: Red
	Color(0.46, 0.16, 0.68), # 4: Purple
	Color(0.95, 0.44, 0.10), # 5: Orange
	Color(0.10, 0.56, 0.24), # 6: Green
	Color(0.54, 0.12, 0.16), # 7: Maroon
	Color(0.10, 0.10, 0.12), # 8: Black 8
	Color(0.95, 0.78, 0.12), # 9: Yellow stripe
	Color(0.14, 0.36, 0.84), # 10: Blue stripe
	Color(0.86, 0.16, 0.16), # 11: Red stripe
	Color(0.46, 0.16, 0.68), # 12: Purple stripe
	Color(0.95, 0.44, 0.10), # 13: Orange stripe
	Color(0.10, 0.56, 0.24), # 14: Green stripe
	Color(0.54, 0.12, 0.16), # 15: Maroon stripe
]

const POCKET_NAMES: Array[String] = [
	"左上底袋",
	"上中袋",
	"右上底袋",
	"左下底袋",
	"下中袋",
	"右下底袋",
]


static func get_ball_color(ball_id: int) -> Color:
	if ball_id >= 0 and ball_id < BALL_COLORS.size():
		return BALL_COLORS[ball_id]
	return Color(0.85, 0.88, 0.92)


static func is_striped_ball(ball_id: int) -> bool:
	return ball_id >= 9 and ball_id <= 15


static func get_ball_label(ball_id: int) -> String:
	if ball_id == 0:
		return "母球"
	if ball_id == 8:
		return "黑八"
	return "%d 号球" % ball_id


static func get_pocket_name(pocket_idx: int) -> String:
	if pocket_idx >= 0 and pocket_idx < POCKET_NAMES.size():
		return POCKET_NAMES[pocket_idx]
	return "球袋"


static func classify_pocket_event(
	summary: Dictionary,
	ball_id: int,
	pocket_index: int,
	pocket_time: float,
	shot_input: Dictionary = {},
	is_opening_break: bool = false,
	pot_order_in_shot: int = 1
) -> Dictionary:
	# Cue ball scratch callout (breaks skill chain!).
	if ball_id == 0:
		return {
			"ball_id": 0,
			"ball_label": "母球",
			"pocket_index": pocket_index,
			"pocket_name": get_pocket_name(pocket_index),
			"kind": "scratch",
			"title": "母球摔袋",
			"subtitle": "犯规 · 连杆倍率中断",
			"points": 0,
			"accent": Color(0.96, 0.28, 0.28),
			"tier": 0,
			"voice_id": "",
			"is_scratch": true,
			"is_eight_ball": false,
			"pot_order_in_shot": pot_order_in_shot,
			"cushions_before_pot": 0,
			"jaws_before_pot": 0,
		}

	var events: Array = summary.get("events", [])
	var cushions_before := 0
	var jaws_before := 0
	var first_hit_time := INF
	var first_hitter_id := -1
	var cue_hit_target := false
	var obj_hit_target_count := 0
	var cue_cushions_before_first_hit := 0

	for ev_var in events:
		if not (ev_var is Dictionary):
			continue
		var ev := ev_var as Dictionary
		var t_ev := float(ev.get("time", 0.0))
		if t_ev > pocket_time + 1e-5:
			break
		var ev_type := str(ev.get("type", ""))
		var ba := int(ev.get("ball_a", -1))
		var bb := int(ev.get("ball_b", -1))
		match ev_type:
			"ball_ball":
				if ba == ball_id or bb == ball_id:
					var other := bb if ba == ball_id else ba
					if t_ev < first_hit_time:
						first_hit_time = t_ev
						first_hitter_id = other
					if other == 0:
						cue_hit_target = true
					elif other > 0:
						obj_hit_target_count += 1
			"ball_cushion":
				if ba == ball_id and t_ev <= pocket_time + 1e-5:
					cushions_before += 1
				elif ba == 0 and t_ev < first_hit_time:
					cue_cushions_before_first_hit += 1
			"ball_jaw":
				if ba == ball_id and t_ev <= pocket_time + 1e-5:
					jaws_before += 1

	var elev := float(shot_input.get("elevation_deg", 3.0))
	var tip_x := float(shot_input.get("tip_x", 0.0))
	var is_masse := (elev >= 18.0 and absf(tip_x) >= 0.35)
	var is_combo := (first_hitter_id > 0) # Struck first by another object ball!
	var is_carom := (cue_hit_target and obj_hit_target_count > 0 and not is_combo)
	var is_kick := (cue_cushions_before_first_hit >= 1 and cue_hit_target)
	var is_eight := (ball_id == 8)
	var pname := get_pocket_name(pocket_index)

	var kind := "clean_swish"
	var title := "空心入袋"
	var subtitle := "零碰袋角 · 丝滑直进"
	var points := 500
	var accent := Color(0.14, 0.90, 0.68) # Forza Horizon mint-emerald
	var tier := 2
	var voice_id := "callout_clean_swish"

	if is_opening_break:
		kind = "break_pot"
		title = "开球炸进"
		subtitle = "开球冲袋 · %s" % pname
		points = 450
		accent = Color(1.0, 0.62, 0.16)
		tier = 2
		voice_id = "callout_break_pot"
	elif is_masse:
		kind = "masse"
		title = "香蕉弧线"
		subtitle = "高抬扎杆 %.0f° · 绕障入袋" % elev
		points = 1000
		accent = Color(0.76, 0.38, 1.0)
		tier = 4
		voice_id = "callout_masse"
	elif cushions_before >= 2:
		kind = "multi_bank"
		title = "折线神球"
		subtitle = "%d 库反射翻袋 · %s" % [cushions_before, pname]
		points = 1200 + (cushions_before - 2) * 300
		accent = Color(1.0, 0.34, 0.68)
		tier = 4
		voice_id = "callout_multi_bank"
	elif cushions_before == 1:
		kind = "bank"
		title = "一库翻袋"
		subtitle = "镜像弹库 · %s" % pname
		points = 800
		accent = Color(1.0, 0.66, 0.18)
		tier = 3
		voice_id = "callout_bank"
	elif is_combo:
		kind = "combo"
		title = "隔山打牛"
		subtitle = "借力传球 · 组合入袋"
		points = 750
		accent = Color(0.24, 0.84, 1.0)
		tier = 3
		voice_id = "callout_combo"
	elif is_carom or is_kick:
		kind = "carom"
		title = "借力折射"
		subtitle = ("一库解球进袋 · " if is_kick else "二次碰球折线 · ") + pname
		points = 700
		accent = Color(0.42, 0.66, 1.0)
		tier = 3
		voice_id = "callout_carom"
	elif jaws_before >= 2:
		kind = "jaw_rattle"
		title = "晃袋险进"
		subtitle = "连撞袋角 %d 次 · 极限落袋" % jaws_before
		points = 400
		accent = Color(0.98, 0.56, 0.32)
		tier = 1
		voice_id = "callout_jaw_rattle"
	elif jaws_before == 1:
		kind = "jaw_kiss"
		title = "擦角进袋"
		subtitle = "轻蹭袋角 · 稳稳入%s" % pname
		points = 350
		accent = Color(0.30, 0.80, 0.88)
		tier = 1
		voice_id = "callout_jaw_kiss"
	else:
		kind = "clean_swish"
		title = "空心入袋"
		subtitle = "零碰袋角 · 丝滑直入%s" % pname
		points = 500
		accent = Color(0.14, 0.90, 0.68)
		tier = 2
		voice_id = "callout_clean_swish"

	# Multi-pot combo within a single stroke adds exhilarating bonus points & special voice!
	if pot_order_in_shot == 2:
		points += 350
		subtitle = "一杆双响！· " + subtitle
		voice_id = "callout_double"
		tier = maxi(tier, 3)
	elif pot_order_in_shot >= 3:
		points += 600
		subtitle = "一杆 %d 连清！· %s" % [pot_order_in_shot, subtitle]
		voice_id = "callout_triple"
		tier = 4

	if is_eight:
		points += 250
		accent = Color(1.0, 0.80, 0.22)

	return {
		"ball_id": ball_id,
		"ball_label": get_ball_label(ball_id),
		"pocket_index": pocket_index,
		"pocket_name": pname,
		"kind": kind,
		"title": title,
		"subtitle": subtitle,
		"points": points,
		"accent": accent,
		"tier": tier,
		"voice_id": voice_id,
		"is_scratch": false,
		"is_eight_ball": is_eight,
		"pot_order_in_shot": pot_order_in_shot,
		"cushions_before_pot": cushions_before,
		"jaws_before_pot": jaws_before,
	}


static func classify_shot_pockets(
	summary: Dictionary,
	shot_input: Dictionary = {},
	is_opening_break: bool = false
) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var events: Array = summary.get("events", [])
	var pot_order := 0
	for ev_var in events:
		if not (ev_var is Dictionary):
			continue
		var ev := ev_var as Dictionary
		if str(ev.get("type", "")) != "ball_pocketed":
			continue
		var ball_id := int(ev.get("ball_a", -1))
		if ball_id <= 0:
			continue
		pot_order += 1
		var pocket_index := int(ev.get("pocket_index", -1))
		var pocket_time := float(ev.get("time", 0.0))
		result.append(classify_pocket_event(
			summary,
			ball_id,
			pocket_index,
			pocket_time,
			shot_input,
			is_opening_break,
			pot_order
		))
	return result


static func select_coach_pot_category(
	callouts: Array,
	force_great: bool = false,
	hot_tier_upgraded: bool = false
) -> String:
	var valid: Array[Dictionary] = []
	for co_var in callouts:
		if not (co_var is Dictionary):
			continue
		var co := co_var as Dictionary
		if bool(co.get("is_scratch", false)):
			continue
		if int(co.get("ball_id", 0)) <= 0:
			continue
		valid.append(co)

	if valid.is_empty():
		return ""

	var has_masse := false
	var has_bank := false
	var has_combo := false
	for co in valid:
		var k := str(co.get("kind", ""))
		if k == "masse":
			has_masse = true
		elif k == "bank" or k == "multi_bank":
			has_bank = true
		elif k == "combo" or k == "carom":
			has_combo = true

	if valid.size() >= 2 or has_masse:
		return "great"
	if has_bank:
		return "bank"
	if has_combo:
		return "combo"
	if force_great:
		return "great"
	if hot_tier_upgraded:
		return "hot"

	var single_kind := str(valid[0].get("kind", ""))
	match single_kind:
		"break_pot":
			return "break_pot"
		"jaw_rattle":
			return "jaw_rattle"
		"jaw_kiss":
			return "jaw_kiss"
		"clean_swish":
			return "clean"
		_:
			return "generic"


static func compute_multiplier(streak_count: int) -> float:
	if streak_count <= 1:
		return 1.0
	elif streak_count == 2:
		return 1.2
	elif streak_count == 3:
		return 1.5
	elif streak_count == 4:
		return 2.0
	elif streak_count == 5:
		return 2.5
	return 3.0
