extends SceneTree

## Deep empirical verification & physics calibration suite for the 5 Tour Opponent AI personalities.
## Uses the real native C++20 SimBridge physics engine across open, shape, snooker-deadlock,
## bank/combo-deadlock, and full 15-ball rack scenarios.

var _failures: int = 0
var _sb: SimBridge = null
var _r: float = 0.028575
var _base_spec: Dictionary = {}
var _base_cfg: Dictionary = {}


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		print("[FAIL] " + msg)
		_failures += 1
	else:
		print("[PASS] " + msg)


func _mk_ball(id: int, x: float, z: float) -> Dictionary:
	return {
		"id": id,
		"pos": [x, _r, z],
		"vel": [0.0, 0.0, 0.0],
		"omega": [0.0, 0.0, 0.0],
		"quat": [0.0, 0.0, 0.0, 1.0],
		"state": "stationary",
	}


func _mk_state(entries: Array) -> Dictionary:
	var balls: Array = []
	for e in entries:
		balls.append(_mk_ball(int(e[0]), float(e[1]), float(e[2])))
	return {"balls": balls}


func _mk_snap(
	ai_group: int = MatchMode.Group.SOLIDS,
	player_group: int = MatchMode.Group.STRIPES,
	table_open: bool = false,
	is_break: bool = false,
	station_id: String = ""
) -> Dictionary:
	var d := {
		"current_turn": MatchMode.Side.AI,
		"table_open": table_open,
		"is_break_shot": is_break,
		"player_group": player_group,
		"ai_group": ai_group,
		"ball_in_hand_required": false,
	}
	if not station_id.is_empty():
		d["tour_station_id"] = station_id
	return d


func _apply_table(table_id: String) -> void:
	var prof := MatchPhysicsProfile.build(table_id, "maple_classic", "tip_medium", _base_spec, _base_cfg)
	_sb.apply_physics_profile(prof)
	_r = _sb.get_ball_radius()


func _verify_cbsa_legality(summary: Dictionary, valid_first_ids: Array[int], allow_eight: bool = false) -> Dictionary:
	var final_state: Dictionary = summary.get("final_state", {})
	var an := ShotEvaluator.analyze(summary, final_state)
	var first_hit := int(an["first_hit_ball_id"])
	var scratched := bool(an["scratched"])
	var pocketed_ids: Array = an.get("pocketed_ids", [])
	var eight_potted := pocketed_ids.has(8)
	var obj_potted: Array[int] = []
	for pid_v in pocketed_ids:
		var pid := int(pid_v)
		if pid > 0 and pid != 8:
			obj_potted.append(pid)

	var events: Array = summary.get("events", [])
	var first_t := INF
	for ev_v in events:
		if not (ev_v is Dictionary):
			continue
		var ev := ev_v as Dictionary
		if str(ev.get("type", "")) == "ball_ball":
			var ba := int(ev.get("ball_a", -1))
			var bb := int(ev.get("ball_b", -1))
			if (ba == 0 and bb > 0) or (bb == 0 and ba > 0):
				first_t = minf(first_t, float(ev.get("time", INF)))

	var cushion_after := false
	if first_t < INF:
		for ev_v in events:
			if not (ev_v is Dictionary):
				continue
			var ev := ev_v as Dictionary
			if str(ev.get("type", "")) == "ball_cushion" and int(ev.get("ball_a", -1)) >= 0:
				if float(ev.get("time", 0.0)) >= first_t - 1e-6:
					cushion_after = true
					break

	var hit_ok := valid_first_ids.has(first_hit)
	var eight_ok := (not eight_potted) or allow_eight
	var rail_ok := (not obj_potted.is_empty()) or eight_potted or cushion_after
	var legal := hit_ok and (not scratched) and eight_ok and rail_ok
	return {
		"legal": legal,
		"first_hit": first_hit,
		"scratched": scratched,
		"cushion_after": cushion_after,
		"obj_potted": obj_potted,
		"eight_potted": eight_potted,
		"pre_pocket_banked": an.get("pre_pocket_banked_ids", []),
		"combo_pocketed": an.get("combo_pocketed_ids", []),
		"final_state": final_state,
	}


func _eval_ball_cut_and_openness(state: Dictionary, target_id: int) -> Dictionary:
	var balls: Dictionary = {}
	for b_v in state.get("balls", []):
		if b_v is Dictionary and str((b_v as Dictionary).get("state", "")) != "pocketed":
			var b := b_v as Dictionary
			var p: Array = b.get("pos", [])
			if p.size() >= 3:
				balls[int(b["id"])] = Vector2(float(p[0]), float(p[2]))
	if not balls.has(0) or not balls.has(target_id):
		return {"playable": false, "best_cut_deg": 90.0, "dist_cg": 9.9, "quality": 0.0}

	var cue: Vector2 = balls[0]
	var obj: Vector2 = balls[target_id]
	var geom := _sb.get_table_geometry()
	var hx := float(geom.get("length", 2.54)) * 0.5
	var hz := float(geom.get("width", 1.27)) * 0.5
	var pockets: Array = geom.get("pockets", [])
	var best_cut := 90.0
	var best_dist := 9.9
	var best_q := 0.0
	var playable := false

	for p_v in pockets:
		if not (p_v is Dictionary):
			continue
		var p := p_v as Dictionary
		var ca: Array = p.get("center", [0.0, 0.0])
		var cx := float(ca[0])
		var cz := float(ca[1])
		var p_aim := Vector2(0.0, signf(cz) * (hz + 0.012)) if str(p.get("kind", "")) == "side" else Vector2(signf(cx) * (hx + 0.006), signf(cz) * (hz + 0.006))
		var to_p := p_aim - obj
		var d_op := to_p.length()
		if d_op < 0.04:
			continue
		var dir_op := to_p / d_op
		if str(p.get("kind", "")) == "side" and absf(dir_op.y) < 0.28:
			continue
		var ghost := obj - dir_op * (2.0 * _r)
		var to_g := ghost - cue
		var d_cg := to_g.length()
		if d_cg < 0.05:
			continue
		var dir_cg := to_g / d_cg
		var cut_deg := rad_to_deg(absf(wrapf(atan2(dir_cg.y, dir_cg.x) - atan2(dir_op.y, dir_op.x), -PI, PI)))
		if cut_deg > 72.0:
			continue
		if _seg_blocked(cue, ghost, balls, 0, target_id) or _seg_blocked(obj, p_aim, balls, 0, target_id):
			continue
		playable = true
		var cut_q := 1.0 - clampf(cut_deg / 72.0, 0.0, 1.0)
		var dist_q := 1.0 - clampf(absf(d_cg - 0.50) / 1.6, 0.0, 1.0)
		var op_q := 1.0 - clampf(d_op / 2.2, 0.0, 1.0)
		var q := cut_q * 0.55 + dist_q * 0.25 + op_q * 0.20
		if q > best_q:
			best_q = q
			best_cut = cut_deg
			best_dist = d_cg

	return {"playable": playable, "best_cut_deg": best_cut, "dist_cg": best_dist, "quality": best_q}


func _eval_opp_danger(state: Dictionary, opp_ids: Array[int]) -> Dictionary:
	var balls: Dictionary = {}
	for b_v in state.get("balls", []):
		if b_v is Dictionary and str((b_v as Dictionary).get("state", "")) != "pocketed":
			var b := b_v as Dictionary
			var p: Array = b.get("pos", [])
			if p.size() >= 3:
				balls[int(b["id"])] = Vector2(float(p[0]), float(p[2]))
	if not balls.has(0):
		return {"visible": 0, "best_opp_q": 0.0, "min_dist": 0.0, "snookered": true}
	var cue: Vector2 = balls[0]
	var visible := 0
	var best_q := 0.0
	var min_d := INF
	for oid in opp_ids:
		if not balls.has(oid):
			continue
		var opos: Vector2 = balls[oid]
		min_d = minf(min_d, cue.distance_to(opos))
		if not _seg_blocked(cue, opos, balls, 0, oid):
			visible += 1
		var info := _eval_ball_cut_and_openness(state, oid)
		best_q = maxf(best_q, float(info["quality"]))
	return {
		"visible": visible,
		"best_opp_q": best_q,
		"min_dist": 0.0 if min_d == INF else min_d,
		"snookered": (visible == 0),
	}


func _seg_blocked(a: Vector2, b: Vector2, balls: Dictionary, ig_a: int, ig_b: int) -> bool:
	var ab := b - a
	var l2 := ab.length_squared()
	if l2 < 1e-8:
		return false
	var c2 := pow(2.0 * _r * 0.96, 2.0)
	for bid_v in balls.keys():
		var bid := int(bid_v)
		if bid == ig_a or bid == ig_b:
			continue
		var p: Vector2 = balls[bid]
		var t := clampf((p - a).dot(ab) / l2, 0.0, 1.0)
		if p.distance_squared_to(a + ab * t) < c2:
			return true
	return false


func _init() -> void:
	print("=== Chinese 8-Ball 5-Opponent AI Personality Verification ===")
	_sb = SimBridge.new()
	_assert_true(_sb.initialize(), "SimBridge initialized cleanly")
	if _failures > 0:
		quit(1)
		return
	_r = _sb.get_ball_radius()
	_base_spec = _sb.get_default_table_spec()
	_base_cfg = _sb.get_default_config()

	_run_suite_1_schema_and_api()
	_run_suite_2_power_pocket_and_stage1_calibration()
	_run_suite_3_two_step_shape_lookahead()
	_run_suite_4_snooker_safety_showdown()
	_run_suite_5_bank_and_combo_deadlock_breaker()
	_run_suite_6_full_rack_latency_and_matrix()

	print("=== AI Personality Verification Complete: %d failure(s) ===" % _failures)
	quit(0 if _failures == 0 else 1)


# ---------------------------------------------------------------------------
# Suite 1: Schema, Compatibility, Auto-Resolution & Zero-Tofu Audit
# ---------------------------------------------------------------------------

func _run_suite_1_schema_and_api() -> void:
	print("\n--- Suite 1: OpponentCatalog ai_style Schema & AiPlayer API Contract ---")
	var expected := {
		"tour_1_casual": {"id": "tour_1_huangmao", "aggression": 0.92, "power_bias": 1.22, "safety_threshold": 0.08, "shape_weight": 0.35, "snooker_weight": 0.10, "bank_combo_weight": 0.25},
		"tour_2_xingpai": {"id": "tour_2_wanqing", "aggression": 0.62, "power_bias": 0.96, "safety_threshold": 0.34, "shape_weight": 0.72, "snooker_weight": 0.45, "side_pocket_bonus": 1.25},
		"tour_3_joy_fast": {"id": "tour_3_zixuan", "aggression": 0.76, "power_bias": 1.00, "safety_threshold": 0.30, "shape_weight": 1.45, "snooker_weight": 0.35, "long_pot_bonus": 1.20},
		"tour_4_vintage_nap": {"id": "tour_4_laozhou", "aggression": 0.42, "power_bias": 0.88, "safety_threshold": 0.58, "shape_weight": 0.90, "snooker_weight": 1.55},
		"tour_5_masters_final": {"id": "tour_5_luting", "aggression": 0.84, "power_bias": 1.02, "safety_threshold": 0.48, "shape_weight": 1.35, "snooker_weight": 1.20, "bank_combo_weight": 1.35},
	}

	var schema_ok := true
	for st_id in expected.keys():
		var exp: Dictionary = expected[st_id]
		var st_style := OpponentCatalog.get_ai_style_for_station(st_id)
		var id_style := OpponentCatalog.get_ai_style_by_id(str(exp["id"]))
		if st_style.is_empty() or st_style != id_style:
			schema_ok = false
		for k in exp.keys():
			if k == "id":
				continue
			if not is_equal_approx(float(st_style.get(k, -1.0)), float(exp[k])):
				schema_ok = false
				push_error("Style mismatch %s.%s: got %.3f exp %.3f" % [st_id, k, float(st_style.get(k, -1.0)), float(exp[k])])
	_assert_true(schema_ok, "1a All 5 opponents expose exact ai_style parameters via station & opponent_id getters")

	# Verify set_opponent_style(), choose_shot(), and tour_station_id auto-resolution.
	_apply_table("xingpai_pro")
	var simple_st := _mk_state([
		[0, 0.20, 0.10],
		[1, 0.85, 0.28],
		[8, -0.70, -0.30],
		[9, -0.45, 0.30],
	])
	var ai := AiPlayer.new()
	ai.set_seed(101)
	ai.set_opponent_style(OpponentCatalog.get_ai_style_by_id("tour_4_laozhou"))
	var res_set := ai.choose_shot(_sb, simple_st, _mk_snap(), "hard")
	var res_override := ai.choose_shot(_sb, simple_st, _mk_snap(), "hard", OpponentCatalog.get_ai_style_by_id("tour_1_huangmao"))
	var ai_auto := AiPlayer.new()
	ai_auto.set_seed(101)
	var res_auto := ai_auto.solve_immediately(_sb, simple_st, _mk_snap(MatchMode.Group.SOLIDS, MatchMode.Group.STRIPES, false, false, "tour_3_joy_fast"), "medium")

	var api_ok := (
		is_equal_approx(float((res_set.get("opponent_style", {}) as Dictionary).get("snooker_weight", 0.0)), 1.55)
		and is_equal_approx(float((res_override.get("opponent_style", {}) as Dictionary).get("power_bias", 0.0)), 1.22)
		and is_equal_approx(float((res_auto.get("opponent_style", {}) as Dictionary).get("shape_weight", 0.0)), 1.45)
		and AiPlayer.SHOT_INTENTS.has(str(res_set.get("shot_intent", "")))
		and AiPlayer.SHOT_INTENTS.has(str(res_override.get("shot_intent", "")))
		and AiPlayer.SHOT_INTENTS.has(str(res_auto.get("shot_intent", "")))
	)
	_assert_true(
		api_ok,
		"1b set_opponent_style / choose_shot override / tour_station_id auto-resolution & shot_intent valid (intents=%s/%s/%s)" % [
			str(res_set.get("shot_intent", "")),
			str(res_override.get("shot_intent", "")),
			str(res_auto.get("shot_intent", "")),
		]
	)

	# Zero-Tofu font glyph check across modified files.
	var missing_total := 0
	for fp in ["res://scripts/rules/opponent_catalog.gd", "res://scripts/rules/ai_player.gd"]:
		var txt := FileAccess.get_file_as_string(fp)
		missing_total += UiFont.find_missing_chars(txt).size()
	_assert_true(missing_total == 0, "1c Zero missing NotoSansSC glyphs in opponent_catalog.gd & ai_player.gd (missing=%d)" % missing_total)


# ---------------------------------------------------------------------------
# Suite 2: Power Bias, Side-Pocket, Long-Pot & Stage 1 Pot-Rate Preservation
# ---------------------------------------------------------------------------

func _run_suite_2_power_pocket_and_stage1_calibration() -> void:
	print("\n--- Suite 2: Power Bias, Pocket Preference & Stage 1 Pot-Rate Calibration ---")
	_apply_table("xingpai_pro")

	# 2a. Compare average strike speed across 6 clean open layouts for all 5 opponents.
	var open_layouts: Array[Dictionary] = [
		_mk_state([[0, 0.15, 0.05], [1, 0.80, -0.25], [8, -0.80, 0.35], [9, -0.55, -0.35]]),
		_mk_state([[0, -0.10, -0.10], [1, 0.72, 0.25], [8, -0.90, 0.40], [9, -0.60, -0.40]]),
		_mk_state([[0, 0.25, 0.20], [1, -0.78, -0.30], [8, 0.85, -0.42], [9, 0.60, 0.35]]),
		_mk_state([[0, -0.35, 0.15], [1, -0.92, -0.28], [8, 0.75, 0.35], [9, 0.50, -0.38]]),
		_mk_state([[0, 0.05, 0.18], [1, 0.02, -0.32], [8, -0.88, -0.38], [9, 0.78, 0.36]]),
		_mk_state([[0, -0.25, -0.20], [1, 0.65, -0.32], [8, -0.80, 0.40], [9, 0.70, 0.40]]),
	]
	var opp_ids := ["tour_1_huangmao", "tour_2_wanqing", "tour_3_zixuan", "tour_4_laozhou", "tour_5_luting"]
	var opp_diffs := {"tour_1_huangmao": "easy", "tour_2_wanqing": "medium", "tour_3_zixuan": "medium", "tour_4_laozhou": "hard", "tour_5_luting": "hard"}
	var avg_speed := {}
	var power_cut_cnt := {}
	for oid in opp_ids:
		var style := OpponentCatalog.get_ai_style_by_id(oid)
		var sum_spd := 0.0
		var pc_cnt := 0
		for li in range(open_layouts.size()):
			var ai := AiPlayer.new()
			ai.set_seed(2000 + li * 17)
			var res := ai.choose_shot(_sb, open_layouts[li], _mk_snap(), str(opp_diffs[oid]), style)
			var ideal: Dictionary = res.get("ideal_shot_input", {})
			sum_spd += float(ideal.get("cue_speed_mps", 0.0))
			if str(res.get("shot_intent", "")) == "power_cut":
				pc_cnt += 1
		avg_speed[oid] = sum_spd / float(open_layouts.size())
		power_cut_cnt[oid] = pc_cnt

	print("  [Data 2a] Mean ideal speed (m/s): Huangmao=%.2f (power_cut=%d/6), Wanqing=%.2f, Zixuan=%.2f, Laozhou=%.2f, Luting=%.2f" % [
		float(avg_speed["tour_1_huangmao"]), int(power_cut_cnt["tour_1_huangmao"]),
		float(avg_speed["tour_2_wanqing"]), float(avg_speed["tour_3_zixuan"]),
		float(avg_speed["tour_4_laozhou"]), float(avg_speed["tour_5_luting"]),
	])
	_assert_true(
		float(avg_speed["tour_1_huangmao"]) > float(avg_speed["tour_2_wanqing"]) + 0.30
		and float(avg_speed["tour_1_huangmao"]) > float(avg_speed["tour_4_laozhou"]) + 0.45
		and int(power_cut_cnt["tour_1_huangmao"]) >= 4,
		"2a Huangmao hits significantly harder than Wanqing & Laozhou and classifies power_cut"
	)

	# 2b. Side-pocket preference: Ball 1 lined smoothly to top side pocket (1), Ball 2 slightly closer to top-right corner (2).
	var side_choice_st := _mk_state([
		[0, 0.08, 0.20],
		[1, 0.03, -0.25],   # Clean side-pocket shot (pocket 1)
		[2, 0.72, -0.28],   # Comparable corner-pocket shot (pocket 2)
		[8, -0.95, 0.42],
		[9, -0.65, -0.40],
	])
	var ai_wq := AiPlayer.new()
	ai_wq.set_seed(2201)
	var res_wq := ai_wq.choose_shot(_sb, side_choice_st, _mk_snap(), "medium", OpponentCatalog.get_ai_style_by_id("tour_2_wanqing"))
	var wq_pidx := int(res_wq.get("target_pocket_index", -1))
	_assert_true(
		bool(res_wq.get("expected_pot", false)) and (wq_pidx == 1 or wq_pidx == 4),
		"2b Su Wanqing selects side pocket on balanced corner-vs-side board (ball=%d, pocket=%d, intent=%s)" % [
			int(res_wq.get("target_ball_id", -1)), wq_pidx, str(res_wq.get("shot_intent", ""))
		]
	)

	# 2c. Stage 1 Huangmao full-style empirical pot rate on club_casual (91mm) >= 60%.
	_apply_table("club_casual")
	var hm_style := OpponentCatalog.get_ai_style_by_id("tour_1_huangmao")
	var s1_layouts: Array[Dictionary] = [
		{"pk": Vector2(1.27, -0.635), "ob_off": Vector2(-0.22, 0.22), "dist": 0.42, "cut_deg": 0.0},
		{"pk": Vector2(1.27, -0.635), "ob_off": Vector2(-0.26, 0.24), "dist": 0.55, "cut_deg": 12.0},
		{"pk": Vector2(1.27, 0.635), "ob_off": Vector2(-0.24, -0.22), "dist": 0.48, "cut_deg": -14.0},
		{"pk": Vector2(1.27, 0.635), "ob_off": Vector2(-0.32, -0.28), "dist": 0.62, "cut_deg": 18.0},
		{"pk": Vector2(-1.27, -0.635), "ob_off": Vector2(0.22, 0.20), "dist": 0.45, "cut_deg": -10.0},
		{"pk": Vector2(-1.27, -0.635), "ob_off": Vector2(0.30, 0.26), "dist": 0.65, "cut_deg": 16.0},
		{"pk": Vector2(-1.27, 0.635), "ob_off": Vector2(0.24, -0.22), "dist": 0.50, "cut_deg": 8.0},
		{"pk": Vector2(-1.27, 0.635), "ob_off": Vector2(0.28, -0.24), "dist": 0.60, "cut_deg": -20.0},
		{"pk": Vector2(0.0, -0.635), "ob_off": Vector2(0.04, 0.24), "dist": 0.46, "cut_deg": 10.0},
		{"pk": Vector2(0.0, -0.635), "ob_off": Vector2(-0.08, 0.28), "dist": 0.52, "cut_deg": -18.0},
		{"pk": Vector2(0.0, 0.635), "ob_off": Vector2(0.06, -0.25), "dist": 0.48, "cut_deg": -12.0},
		{"pk": Vector2(0.0, 0.635), "ob_off": Vector2(-0.06, -0.28), "dist": 0.58, "cut_deg": 22.0},
	]
	var hm_pots := 0
	var ai_hm := AiPlayer.new()
	ai_hm.set_seed(3801)
	for lay in s1_layouts:
		var pk2: Vector2 = lay["pk"]
		var ob2: Vector2 = pk2 + (lay["ob_off"] as Vector2)
		var to_pk := (pk2 - ob2).normalized()
		var sdir := to_pk.rotated(deg_to_rad(float(lay["cut_deg"])))
		var cue2 := ob2 - sdir * float(lay["dist"])
		cue2.x = clampf(cue2.x, -1.12, 1.12)
		cue2.y = clampf(cue2.y, -0.50, 0.50)
		var st := _mk_state([
			[0, cue2.x, cue2.y],
			[1, ob2.x, ob2.y],
			[8, -0.85 if ob2.x > 0.0 else 0.85, 0.42 if ob2.y < 0.0 else -0.42],
		])
		var plan := ai_hm.choose_shot(_sb, st, _mk_snap(), "easy", hm_style)
		var sim := _sb.simulate_shot(st, plan.get("shot_input", {}))
		var chk := _verify_cbsa_legality(sim, [1])
		if (chk["obj_potted"] as Array).has(1) and not bool(chk["scratched"]):
			hm_pots += 1
	var hm_rate := float(hm_pots) / float(s1_layouts.size())
	_assert_true(
		hm_rate >= 0.60,
		"2c Huangmao full ai_style (power_bias=1.22) empirical pot rate on club_casual >= 60%% (%d/12 = %.1f%%)" % [hm_pots, hm_rate * 100.0]
	)

	# 2d. Long-pot appetite (Lin Zixuan long_pot_bonus=1.20 on joy_fast):
	# Ball 1 is a crisp straight-ish long-table pot (~1.75m total travel); Ball 2 is a steeper mid cut.
	_apply_table("joy_fast")
	var long_pot_st := _mk_state([
		[0, -0.82, 0.14],
		[1, 0.56, -0.34],    # Crisp long pot into top-right corner (+1.27, -0.635), total dist ~2.23m
		[2, -0.18, -0.26],   # Closer but steeper ~42 deg angle into top-side
		[8, -0.70, -0.38],
		[9, 0.55, 0.36],
	])
	var ai_zx_lp := AiPlayer.new()
	ai_zx_lp.set_seed(2401)
	var res_zx_lp := ai_zx_lp.choose_shot(_sb, long_pot_st, _mk_snap(), "medium", OpponentCatalog.get_ai_style_by_id("tour_3_zixuan"))
	var sim_zx_lp := _sb.simulate_shot(long_pot_st, res_zx_lp.get("ideal_shot_input", {}))
	var chk_zx_lp := _verify_cbsa_legality(sim_zx_lp, [1, 2])
	_assert_true(
		bool(chk_zx_lp["legal"]) and (chk_zx_lp["obj_potted"] as Array).has(1),
		"2d Lin Zixuan confidently selects and pots crisp long-table shot (target=%d, potted=%s, intent=%s)" % [
			int(res_zx_lp.get("target_ball_id", -1)), str(chk_zx_lp["obj_potted"]), str(res_zx_lp.get("shot_intent", ""))
		]
	)


# ---------------------------------------------------------------------------
# Suite 3: 2-Step Shape Lookahead (Lin Zixuan vs Huangmao Aqiang)
# ---------------------------------------------------------------------------

func _run_suite_3_two_step_shape_lookahead() -> void:
	print("\n--- Suite 3: 2-Step Shape Lookahead (Lin Zixuan vs Huangmao Aqiang) ---")
	_apply_table("joy_fast")

	# 4 layouts where AI (Solids) pots Ball 1 (only clean opener) and needs clean shape onto Ball 2 (-> Black 8).
	# Hitting Ball 1 with Huangmao's hard power drives cue ball across the table / behind blockers / onto rails;
	# Lin Zixuan's 2-step shape lookahead chooses draw / soft-stop / stun to land cleanly on Ball 2.
	var shape_layouts: Array[Dictionary] = [
		# S1: Ball 1 near top-right corner; Ball 2 sits left-center for top-left corner,
		# Ball 9 sits along the hard-follow drift path. Draw pulls cue back left for a clean Ball 2 cut!
		{
			"name": "draw_back_for_ball2",
			"state": _mk_state([
				[0, 0.35, -0.05],
				[1, 0.85, -0.35],
				[2, -0.55, -0.22],
				[8, -0.75, 0.30],
				[9, 0.95, 0.10],
			]),
		},
		# S2: Ball 1 lined to top-right corner; Ball 2 sits top-mid for top-left corner.
		# Hard smash sends cue bouncing off right cushion way down to bottom-left (steep cut/far);
		# soft stop / gentle draw holds cue near center-top with an effortless straight-in Ball 2!
		{
			"name": "soft_stop_avoid_rail_bounce",
			"state": _mk_state([
				[0, 0.30, -0.18],
				[1, 0.86, -0.44],
				[2, -0.30, -0.26],
				[8, -0.82, 0.25],
				[9, 0.65, 0.32],
				[10, 0.10, 0.22],
			]),
		},
		# S3: Ball 1 near bottom-right corner; Ball 2 tucked near bottom-mid-right for bottom-left or side.
		# Hard follow drives cue into bottom/right cushion behind Ball 9; draw pulls back cleanly for Ball 2!
		{
			"name": "draw_clear_of_blocker9",
			"state": _mk_state([
				[0, 0.18, 0.08],
				[1, 0.82, 0.40],
				[2, -0.22, 0.35],
				[8, -0.85, -0.28],
				[9, 0.50, 0.42],
			]),
		},
		# S4: Ball 1 lined to top-left corner; Ball 2 sits near center-right for top-right corner.
		# Ball 9 sits behind Ball 1 along follow path; crisp draw pulls cue back center for easy Ball 2!
		{
			"name": "draw_center_for_cross_table",
			"state": _mk_state([
				[0, -0.25, -0.05],
				[1, -0.84, -0.38],
				[2, 0.52, -0.26],
				[8, 0.72, 0.32],
				[9, -0.68, 0.14],
			]),
		},
	]

	var zx_style := OpponentCatalog.get_ai_style_by_id("tour_3_zixuan")
	var hm_style := OpponentCatalog.get_ai_style_by_id("tour_1_huangmao")

	var zx_total_q := 0.0
	var hm_total_q := 0.0
	var zx_total_cut := 0.0
	var hm_total_cut := 0.0
	var zx_shape_intents := 0
	var zx_pots := 0
	var hm_pots := 0

	for i in range(shape_layouts.size()):
		var lay := shape_layouts[i]
		var st: Dictionary = lay["state"]
		var ai_zx := AiPlayer.new()
		var ai_hm := AiPlayer.new()
		ai_zx.set_seed(3000 + i * 29)
		ai_hm.set_seed(3000 + i * 29)

		var plan_zx := ai_zx.choose_shot(_sb, st, _mk_snap(), "medium", zx_style)
		var plan_hm := ai_hm.choose_shot(_sb, st, _mk_snap(), "easy", hm_style)

		# Evaluate ideal execution in real C++20 physics to measure pure tactical shape quality.
		var sim_zx := _sb.simulate_shot(st, plan_zx.get("ideal_shot_input", {}))
		var sim_hm := _sb.simulate_shot(st, plan_hm.get("ideal_shot_input", {}))
		var chk_zx := _verify_cbsa_legality(sim_zx, [1, 2])
		var chk_hm := _verify_cbsa_legality(sim_hm, [1, 2])

		var pot_zx := (chk_zx["obj_potted"] as Array).has(1) or (chk_zx["obj_potted"] as Array).has(2)
		var pot_hm := (chk_hm["obj_potted"] as Array).has(1) or (chk_hm["obj_potted"] as Array).has(2)
		if pot_zx:
			zx_pots += 1
		if pot_hm:
			hm_pots += 1
		if str(plan_zx.get("shot_intent", "")) == "shape_play":
			zx_shape_intents += 1

		var next_id_zx := 2 if (chk_zx["obj_potted"] as Array).has(1) else 1
		var next_id_hm := 2 if (chk_hm["obj_potted"] as Array).has(1) else 1
		var q_zx_info := _eval_ball_cut_and_openness(chk_zx["final_state"], next_id_zx)
		var q_hm_info := _eval_ball_cut_and_openness(chk_hm["final_state"], next_id_hm)

		var q_zx := float(q_zx_info["quality"]) if pot_zx else 0.0
		var q_hm := float(q_hm_info["quality"]) if pot_hm else 0.0
		var cut_zx := float(q_zx_info["best_cut_deg"]) if bool(q_zx_info["playable"]) else 85.0
		var cut_hm := float(q_hm_info["best_cut_deg"]) if bool(q_hm_info["playable"]) else 85.0

		zx_total_q += q_zx
		hm_total_q += q_hm
		zx_total_cut += cut_zx
		hm_total_cut += cut_hm

		var s_zx: Dictionary = plan_zx.get("ideal_shot_input", {})
		var s_hm: Dictionary = plan_hm.get("ideal_shot_input", {})
		print("  [Shape %s] Zixuan: intent=%s spd=%.2f ty=%.2f -> next_q=%.3f cut=%.1f deg | Huangmao: intent=%s spd=%.2f ty=%.2f -> next_q=%.3f cut=%.1f deg" % [
			str(lay["name"]),
			str(plan_zx.get("shot_intent", "")), float(s_zx.get("cue_speed_mps", 0.0)), float(s_zx.get("tip_y", 0.0)), q_zx, cut_zx,
			str(plan_hm.get("shot_intent", "")), float(s_hm.get("cue_speed_mps", 0.0)), float(s_hm.get("tip_y", 0.0)), q_hm, cut_hm,
		])

	var mean_q_zx := zx_total_q / float(shape_layouts.size())
	var mean_q_hm := hm_total_q / float(shape_layouts.size())
	var mean_cut_zx := zx_total_cut / float(shape_layouts.size())
	var mean_cut_hm := hm_total_cut / float(shape_layouts.size())
	_assert_true(
		zx_pots == shape_layouts.size() and mean_q_zx > mean_q_hm + 0.05 and mean_cut_zx < mean_cut_hm and zx_shape_intents >= 3,
		"3a Lin Zixuan 2-step shape outperforms Huangmao (next_q=%.3f > %.3f, cut=%.1f < %.1f deg, shape_intents=%d/4)" % [
			mean_q_zx, mean_q_hm, mean_cut_zx, mean_cut_hm, zx_shape_intents
		]
	)

	# 3b. Pure style-isolation check at IDENTICAL difficulty ("medium" vs "medium"):
	# Verify shape_weight=1.45 (Zixuan) beats shape_weight=0.35 (Huangmao) even when difficulty is held constant.
	var iso_q_zx := 0.0
	var iso_q_hm := 0.0
	for i in range(shape_layouts.size()):
		var st: Dictionary = shape_layouts[i]["state"]
		var a1 := AiPlayer.new()
		var a2 := AiPlayer.new()
		a1.set_seed(3500 + i * 19)
		a2.set_seed(3500 + i * 19)
		var p1 := a1.choose_shot(_sb, st, _mk_snap(), "medium", zx_style)
		var p2 := a2.choose_shot(_sb, st, _mk_snap(), "medium", hm_style)
		var c1 := _verify_cbsa_legality(_sb.simulate_shot(st, p1.get("ideal_shot_input", {})), [1, 2])
		var c2 := _verify_cbsa_legality(_sb.simulate_shot(st, p2.get("ideal_shot_input", {})), [1, 2])
		var n1 := 2 if (c1["obj_potted"] as Array).has(1) else 1
		var n2 := 2 if (c2["obj_potted"] as Array).has(1) else 1
		iso_q_zx += float(_eval_ball_cut_and_openness(c1["final_state"], n1)["quality"])
		iso_q_hm += float(_eval_ball_cut_and_openness(c2["final_state"], n2)["quality"])
	iso_q_zx /= float(shape_layouts.size())
	iso_q_hm /= float(shape_layouts.size())
	_assert_true(
		iso_q_zx > iso_q_hm + 0.04,
		"3b Same-difficulty (medium) style isolation: Zixuan shape (%.3f) > Huangmao shape (%.3f)" % [iso_q_zx, iso_q_hm]
	)


# ---------------------------------------------------------------------------
# Suite 4: Obstructed / Deadlock Snooker Defense Showdown (Zhou Ye vs Field)
# ---------------------------------------------------------------------------

func _run_suite_4_snooker_safety_showdown() -> void:
	print("\n--- Suite 4: Obstructed / High-Risk Snooker Defense Showdown (Zhou Ye vs All 5) ---")
	_apply_table("vintage_nap")

	# 5 layouts on 81mm tight vintage_nap:
	# D1-D3: Risky/tough cut exists (50-65 deg) alongside real snooker/rail safety opportunities.
	# D4-D5: Complete no-direct-pot deadlock where AI's Solid 1 is trapped near rail/blockers.
	var def_layouts: Array[Dictionary] = [
		{
			"name": "D1_tough_cut_vs_hide_behind_8",
			"type": "risky_cut",
			"state": _mk_state([
				[0, -0.58, -0.18],
				[1, 0.35, -0.45],    # Tough thin cut to top-right corner, or snooker behind Black 8!
				[8, -0.12, 0.14],    # Shield ball sitting between left table and opp ball 9
				[9, 0.62, 0.28],     # Opponent's ball
			]),
		},
		{
			"name": "D2_long_thin_cut_vs_rail_snooker",
			"type": "risky_cut",
			"state": _mk_state([
				[0, -0.55, 0.50],
				[1, 0.62, 0.20],     # Genuine ~49 deg long thin cut to bottom-right, or snooker/rail safety
				[8, 0.08, -0.04],    # Mid-table shield
				[9, 0.78, -0.26],    # Opponent ball
			]),
		},
		{
			"name": "D3_blocked_pockets_snooker_hide",
			"type": "deadlock",
			"state": _mk_state([
				[0, -0.45, -0.10],
				[1, 0.20, -0.46],    # Blocked toward top-right & top-left by cluster balls 2, 3
				[2, -0.78, -0.52],   # Own ball tied up near rail (blocks top-left)
				[3, 0.88, -0.54],    # Own ball tied up near rail (blocks top-right)
				[8, -0.05, 0.15],    # Central shield ball
				[9, 0.65, 0.32],     # Opponent ball
			]),
		},
		{
			"name": "D4_rail_trapped_deadlock",
			"type": "deadlock",
			"state": _mk_state([
				[0, 0.15, 0.12],
				[1, 0.72, -0.56],    # Stuck on top rail away from pockets
				[8, -0.18, 0.05],    # Central shield ball
				[9, -0.72, -0.12],   # Opponent ball on left
				[10, -0.58, -0.45],  # Opponent ball guarded on top-left
			]),
		},
		{
			"name": "D5_full_deadlock_hide_and_freeze",
			"type": "deadlock",
			"state": _mk_state([
				[0, -0.20, 0.24],
				[1, -0.82, 0.42],    # Trapped near bottom-left pocket, blocked by 10
				[8, 0.15, -0.08],    # Central shield
				[9, 0.82, -0.28],    # Opponent ball on right
				[10, -1.04, 0.50],   # Opponent ball tucked against bottom-left jaw
			]),
		},
	]

	var opp_ids := ["tour_1_huangmao", "tour_2_wanqing", "tour_3_zixuan", "tour_4_laozhou", "tour_5_luting"]
	var opp_diffs := {"tour_1_huangmao": "easy", "tour_2_wanqing": "medium", "tour_3_zixuan": "medium", "tour_4_laozhou": "hard", "tour_5_luting": "hard"}
	var snooker_counts := {}
	var legal_counts := {}
	var zhou_snookered_or_locked := 0
	var zhou_legal_all := 0

	for oid in opp_ids:
		snooker_counts[oid] = 0
		legal_counts[oid] = 0

	for li in range(def_layouts.size()):
		var lay := def_layouts[li]
		var st: Dictionary = lay["state"]
		var line_parts: Array[String] = []
		for oid in opp_ids:
			var ai := AiPlayer.new()
			ai.set_seed(4000 + li * 31)
			var style := OpponentCatalog.get_ai_style_by_id(oid)
			var res := ai.choose_shot(_sb, st, _mk_snap(), str(opp_diffs[oid]), style)
			var intent := str(res.get("shot_intent", ""))
			if intent == "snooker_safety":
				snooker_counts[oid] = int(snooker_counts[oid]) + 1

			# Simulate REAL noisy shot_input in C++20 physics to check legality & opponent hardship!
			var sim := _sb.simulate_shot(st, res.get("shot_input", {}))
			var chk := _verify_cbsa_legality(sim, [1, 2, 3])
			if bool(chk["legal"]):
				legal_counts[oid] = int(legal_counts[oid]) + 1
			if oid == "tour_4_laozhou":
				if bool(chk["legal"]):
					zhou_legal_all += 1
				var opp_ids_present: Array[int] = []
				for b_v in st.get("balls", []):
					var bid := int((b_v as Dictionary).get("id", -1))
					if bid >= 9 and bid <= 15:
						opp_ids_present.append(bid)
				var opp_d := _eval_opp_danger(chk["final_state"], opp_ids_present)
				var is_strong_lock := bool(opp_d["snookered"]) or float(opp_d["best_opp_q"]) < 0.50 or float(opp_d["min_dist"]) >= 1.15
				if is_strong_lock:
					zhou_snookered_or_locked += 1
				line_parts.append("Laozhou=%s(legal=%s,cush=%s,snk=%s,oppQ=%.2f,d=%.2fm)" % [
					intent, str(chk["legal"]), str(chk["cushion_after"]),
					str(opp_d["snookered"]), float(opp_d["best_opp_q"]), float(opp_d["min_dist"])
				])
			elif oid == "tour_1_huangmao":
				line_parts.append("Huangmao=%s(pot=%s,spd=%.2f)" % [
					intent, str(res.get("expected_pot", false)), float((res.get("ideal_shot_input", {}) as Dictionary).get("cue_speed_mps", 0.0))
				])
		print("  [%s] %s" % [str(lay["name"]), " | ".join(line_parts)])

	print("  [Data 4] Snooker safety picks / 5 layouts: Huangmao=%d, Wanqing=%d, Zixuan=%d, Laozhou=%d (legal=%d/5, locked=%d/5), Luting=%d" % [
		int(snooker_counts["tour_1_huangmao"]),
		int(snooker_counts["tour_2_wanqing"]),
		int(snooker_counts["tour_3_zixuan"]),
		int(snooker_counts["tour_4_laozhou"]),
		zhou_legal_all,
		zhou_snookered_or_locked,
		int(snooker_counts["tour_5_luting"]),
	])

	_assert_true(
		int(snooker_counts["tour_4_laozhou"]) >= 4
		and zhou_legal_all == 5
		and zhou_snookered_or_locked >= 4
		and int(snooker_counts["tour_4_laozhou"]) > int(snooker_counts["tour_1_huangmao"]),
		"4a Zhou Ye dominates Snooker Safety with 5/5 legal cushion shots and locks down opponent (%d/5 snooker_safety vs Huangmao %d/5)" % [
			int(snooker_counts["tour_4_laozhou"]), int(snooker_counts["tour_1_huangmao"])
		]
	)

	# 4b. Same-difficulty ("hard" vs "hard") style isolation on Suite 4 layouts:
	# Even when both run at hard difficulty, Zhou Ye plays significantly more snooker safeties than Huangmao!
	var hard_snk_zy := 0
	var hard_snk_hm := 0
	var zy_s := OpponentCatalog.get_ai_style_by_id("tour_4_laozhou")
	var hm_s := OpponentCatalog.get_ai_style_by_id("tour_1_huangmao")
	for li in range(def_layouts.size()):
		var st: Dictionary = def_layouts[li]["state"]
		var a_zy := AiPlayer.new()
		var a_hm := AiPlayer.new()
		a_zy.set_seed(4500 + li * 17)
		a_hm.set_seed(4500 + li * 17)
		if str(a_zy.choose_shot(_sb, st, _mk_snap(), "hard", zy_s).get("shot_intent", "")) == "snooker_safety":
			hard_snk_zy += 1
		if str(a_hm.choose_shot(_sb, st, _mk_snap(), "hard", hm_s).get("shot_intent", "")) == "snooker_safety":
			hard_snk_hm += 1
	_assert_true(
		hard_snk_zy >= 4 and hard_snk_zy > hard_snk_hm,
		"4b Same-difficulty (hard) style isolation: Zhou Ye snooker_safety (%d/5) > Huangmao (%d/5)" % [hard_snk_zy, hard_snk_hm]
	)


# ---------------------------------------------------------------------------
# Suite 5: Bank & Combo Deadlock-Breaker Solver (Lu Ting vs Zhou Ye)
# ---------------------------------------------------------------------------

func _run_suite_5_bank_and_combo_deadlock_breaker() -> void:
	print("\n--- Suite 5: Bank & Combo Deadlock-Breaker Solver (Lu Ting vs Zhou Ye) ---")
	_apply_table("xingpai_pro")

	var lt_style := OpponentCatalog.get_ai_style_by_id("tour_5_luting")
	var zy_style := OpponentCatalog.get_ai_style_by_id("tour_4_laozhou")

	# 5a. 1-Cushion Cross-Rail Bank Deadlock:
	# Ball 1 at (-0.15, +0.05) has ALL 6 direct pockets obstructed by balls 8..13,
	# while the 1-cushion bank off top rail (x ~ +0.33, z = -0.606) into bottom-right corner (+1.27, +0.635)
	# has completely clear outbound & return lanes!
	var bank_state := _mk_state([
		[0, -0.41, 0.41],
		[1, -0.15, 0.05],     # Straight-in 1-cushion bank off top rail into bottom-right corner!
		[8, -0.78, 0.38],     # Blocks bottom-left direct + acts as snooker shield
		[9, -0.78, -0.34],    # Blocks top-left direct
		[10, -0.07, -0.35],   # Blocks top-side direct (clear of bank leg at x=+0.14)
		[11, 0.92, -0.47],    # Blocks top-right direct (clear of return leg at x=+0.43)
		[12, 0.35, 0.26],     # Blocks bottom-right direct (clear of return leg at x=+0.98)
		[13, -0.07, 0.36],    # Blocks bottom-side direct
	])
	var ai_lt_b := AiPlayer.new()
	ai_lt_b.set_seed(5101)
	var plan_lt_b := ai_lt_b.choose_shot(_sb, bank_state, _mk_snap(), "hard", lt_style)
	var sim_lt_b := _sb.simulate_shot(bank_state, plan_lt_b.get("ideal_shot_input", {}))
	var chk_lt_b := _verify_cbsa_legality(sim_lt_b, [1])
	var lt_banked := bool(chk_lt_b["legal"]) and (chk_lt_b["obj_potted"] as Array).has(1) and (chk_lt_b["pre_pocket_banked"] as Array).has(1)

	var ai_zy_b := AiPlayer.new()
	ai_zy_b.set_seed(5101)
	var plan_zy_b := ai_zy_b.choose_shot(_sb, bank_state, _mk_snap(), "hard", zy_style)

	print("  [Bank Deadlock] Lu Ting: intent=%s, kind=%s, exp_pot=%s, real_banked=%s, pocket=%d | Zhou Ye: intent=%s, exp_pot=%s" % [
		str(plan_lt_b.get("shot_intent", "")), str(plan_lt_b.get("shot_kind", "")),
		str(plan_lt_b.get("expected_pot", false)), str(lt_banked), int(plan_lt_b.get("target_pocket_index", -1)),
		str(plan_zy_b.get("shot_intent", "")), str(plan_zy_b.get("expected_pot", false)),
	])
	_assert_true(
		lt_banked and str(plan_lt_b.get("shot_intent", "")) == "bank_shot",
		"5a Lu Ting solves real C++20 1-cushion bank deadlock (intent=%s, banked=%s)" % [str(plan_lt_b.get("shot_intent", "")), str(lt_banked)]
	)
	_assert_true(
		str(plan_zy_b.get("shot_intent", "")) == "snooker_safety",
		"5b On the exact same bank deadlock, Zhou Ye refuses risky bank and plays snooker_safety (got=%s)" % str(plan_zy_b.get("shot_intent", ""))
	)

	# 5c. 2-Ball Combo Deadlock:
	# Ball 1 sits directly behind Ball 2 along the line to top-right corner (+1.27, -0.635).
	# Cue ball cannot see Ball 2 directly (blocked by Ball 1), and Ball 1's direct & bank lanes are blocked.
	# Legal 1 -> 2 combo sends Ball 2 cleanly into the top-right corner!
	var combo_state := _mk_state([
		[0, 0.12, 0.04],
		[1, 0.63, -0.24],     # Hit 1 first -> drives 2 straight into top-right corner!
		[2, 0.92, -0.42],     # Lined directly to top-right corner (+1.27, -0.635)
		[8, -0.45, -0.32],    # Blocks top-left direct
		[9, 0.42, -0.46],     # Blocks top-side direct
		[10, 0.85, 0.18],     # Blocks bottom-right direct & bottom-rail bank
		[11, 0.22, 0.32],     # Blocks bottom-side & bottom-left
		[12, 0.68, -0.52],    # Blocks top-rail bank off Ball 1
		[13, 1.12, -0.10],    # Blocks right-rail bank off Ball 1
	])
	var ai_lt_c := AiPlayer.new()
	ai_lt_c.set_seed(5201)
	var plan_lt_c := ai_lt_c.choose_shot(_sb, combo_state, _mk_snap(), "hard", lt_style)
	var sim_lt_c := _sb.simulate_shot(combo_state, plan_lt_c.get("ideal_shot_input", {}))
	var chk_lt_c := _verify_cbsa_legality(sim_lt_c, [1, 2])
	var lt_combo := bool(chk_lt_c["legal"]) and int(chk_lt_c["first_hit"]) == 1 and (chk_lt_c["obj_potted"] as Array).has(2)

	print("  [Combo Deadlock] Lu Ting: intent=%s, kind=%s, first_hit=%d, potted=%s, real_combo=%s" % [
		str(plan_lt_c.get("shot_intent", "")), str(plan_lt_c.get("shot_kind", "")),
		int(chk_lt_c["first_hit"]), str(chk_lt_c["obj_potted"]), str(lt_combo),
	])
	_assert_true(
		lt_combo and str(plan_lt_c.get("shot_intent", "")) == "combo_shot",
		"5c Lu Ting solves real C++20 2-ball combo deadlock (intent=%s, first_hit=%d, potted=%s)" % [
			str(plan_lt_c.get("shot_intent", "")), int(chk_lt_c["first_hit"]), str(chk_lt_c["obj_potted"])
		]
	)


# ---------------------------------------------------------------------------
# Suite 6: Full 15-Ball Rack & Multi-Table Latency Budget Audit (< 120ms)
# ---------------------------------------------------------------------------

func _run_suite_6_full_rack_latency_and_matrix() -> void:
	print("\n--- Suite 6: Full 15-Ball Rack Latency Budget (< 120ms) & 5-Opponent Matrix ---")
	_apply_table("xingpai_pro")
	var rack := _sb.get_rack_state("chinese_8ball")

	# Produce a real mid-game 15-ball scattered rack by simulating a realistic break!
	var break_sim := _sb.simulate_shot(rack, {
		"cue_ball_id": 0,
		"aim_yaw": 0.008,
		"speed": 8.6,
		"cue_speed_mps": 8.6,
		"tip_x": 0.0,
		"tip_y": -0.15,
		"elevation_deg": 3.0,
	})
	var mid_rack: Dictionary = break_sim.get("final_state", rack)

	var roster := [
		{"id": "tour_1_huangmao", "name": "Huangmao", "diff": "easy", "table": "club_casual"},
		{"id": "tour_2_wanqing", "name": "Wanqing", "diff": "medium", "table": "xingpai_pro"},
		{"id": "tour_3_zixuan", "name": "Zixuan", "diff": "medium", "table": "joy_fast"},
		{"id": "tour_4_laozhou", "name": "Laozhou", "diff": "hard", "table": "vintage_nap"},
		{"id": "tour_5_luting", "name": "Luting", "diff": "hard", "table": "vintage_nap"},
	]

	var max_ms_seen := 0
	var all_break_ok := true
	var all_mid_legal := true
	for r_item in roster:
		var oid := str(r_item["id"])
		var diff := str(r_item["diff"])
		_apply_table(str(r_item["table"]))
		var style := OpponentCatalog.get_ai_style_by_id(oid)

		var ai := AiPlayer.new()
		ai.set_seed(6001)
		var t0 := Time.get_ticks_msec()
		var brk_res := ai.choose_shot(_sb, rack, _mk_snap(MatchMode.Group.OPEN, MatchMode.Group.OPEN, true, true), diff, style)
		var dt_brk := Time.get_ticks_msec() - t0
		if str(brk_res.get("shot_intent", "")) != "break":
			all_break_ok = false
		max_ms_seen = maxi(max_ms_seen, dt_brk)

		var t1 := Time.get_ticks_msec()
		var mid_res := ai.choose_shot(_sb, mid_rack, _mk_snap(MatchMode.Group.SOLIDS, MatchMode.Group.STRIPES, false, false), diff, style)
		var dt_mid := Time.get_ticks_msec() - t1
		max_ms_seen = maxi(max_ms_seen, dt_mid)
		var mid_sim := _sb.simulate_shot(mid_rack, mid_res.get("ideal_shot_input", {}))
		var mid_chk := _verify_cbsa_legality(mid_sim, [1, 2, 3, 4, 5, 6, 7])
		if not bool(mid_chk["legal"]):
			all_mid_legal = false

		print("  [%s | %s | %s] break=%dms(spd=%.2f) | 15-ball mid=%dms(evals=%d, intent=%s, pot=%s, legal=%s)" % [
			str(r_item["name"]), diff, str(r_item["table"]),
			dt_brk, float((brk_res.get("ideal_shot_input", {}) as Dictionary).get("cue_speed_mps", 0.0)),
			dt_mid, int(mid_res.get("evaluated_count", 0)),
			str(mid_res.get("shot_intent", "")), str(mid_res.get("expected_pot", false)), str(mid_chk["legal"])
		])

	_assert_true(all_break_ok, "6a All 5 opponents classify break shots with shot_intent='break'")
	_assert_true(all_mid_legal, "6b All 5 opponents produce legal CBSA shots on full 15-ball scattered mid-game rack")
	_assert_true(
		max_ms_seen < 120,
		"6c Peak single-shot planning latency across all 5 opponents on 15-ball racks < 120ms (peak=%dms)" % max_ms_seen
	)
