extends SceneTree

## Standalone comprehensive unit test suite for Track 5:
## Neon Rush 90s (NeonRushMode) & ProgressStore backward-compatible neon_rush persistence.

var _failures: int = 0


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		_failures += 1
	else:
		print("[PASS] " + msg)


func _assert_near(a: float, b: float, eps: float, msg: String) -> void:
	if absf(a - b) > eps:
		push_error("ASSERT FAILED: %s (got %.4f, expected %.4f)" % [msg, a, b])
		_failures += 1
	else:
		print("[PASS] " + msg)


func _make_ball(bid: int, x: float, y: float, st: String = "stationary") -> Dictionary:
	return {
		"id": bid,
		"pos": [x, 0.028575, y],
		"vel": [0.0, 0.0, 0.0],
		"omega": [0.0, 0.0, 0.0],
		"quat": [0.0, 0.0, 0.0, 1.0],
		"state": st,
	}


func _clone_balls_potting(balls: Array, pot_ids: Array[int]) -> Array:
	var out: Array = []
	for b_var in balls:
		if b_var is Dictionary:
			var b := (b_var as Dictionary).duplicate(true)
			var bid := int(b.get("id", -1))
			if pot_ids.has(bid):
				b["state"] = "pocketed"
			out.append(b)
	return out


func _make_pot_summary(
	ball_id: int,
	kind: String = "jaw_kiss",
	first_hit_id: int = -1,
	scratch: bool = false
) -> Dictionary:
	var hit_id := first_hit_id if first_hit_id > 0 else ball_id
	var events: Array = []
	events.append({"time": 0.10, "type": "ball_ball", "ball_a": 0, "ball_b": hit_id})
	match kind:
		"jaw_kiss":
			events.append({"time": 0.25, "type": "ball_jaw", "ball_a": ball_id, "ball_b": -1})
		"jaw_rattle":
			events.append({"time": 0.22, "type": "ball_jaw", "ball_a": ball_id, "ball_b": -1})
			events.append({"time": 0.26, "type": "ball_jaw", "ball_a": ball_id, "ball_b": -1})
		"bank":
			events.append({"time": 0.20, "type": "ball_cushion", "ball_a": ball_id, "ball_b": -1})
		"multi_bank":
			events.append({"time": 0.18, "type": "ball_cushion", "ball_a": ball_id, "ball_b": -1})
			events.append({"time": 0.24, "type": "ball_cushion", "ball_a": ball_id, "ball_b": -1})
		"combo":
			var helper := 99 if ball_id != 99 else 98
			events[0] = {"time": 0.10, "type": "ball_ball", "ball_a": 0, "ball_b": helper}
			events.append({"time": 0.18, "type": "ball_ball", "ball_a": helper, "ball_b": ball_id})
		"clean_swish":
			pass
	events.append({"time": 0.35, "type": "ball_pocketed", "ball_a": ball_id, "ball_b": -1, "pocket_index": 2})
	if scratch:
		events.append({"time": 0.45, "type": "ball_pocketed", "ball_a": 0, "ball_b": -1, "pocket_index": 0})
	return {"duration": 0.60, "events": events}


func _get_alive_ids(balls: Array) -> Array[int]:
	var ids: Array[int] = []
	for b_var in balls:
		if b_var is Dictionary:
			var b := b_var as Dictionary
			var bid := int(b.get("id", -1))
			if bid > 0 and str(b.get("state", "stationary")) != "pocketed":
				ids.append(bid)
	ids.sort()
	return ids


func _init() -> void:
	print("=== Neon Rush 90s & ProgressStore Unit Tests ===")

	_test_start_run_and_geometry()
	_test_clock_and_moving_pause()
	_test_streak_multiplier_and_time_cap()
	_test_skill_bonuses_and_multi_pot()
	_test_no_early_eight_loss_and_rack_progression()
	_test_fouls_and_free_ball_in_hand()
	_test_overdrive_and_time_expiry()
	_test_street_rank_thresholds()
	_test_progress_store_neon_rush_and_migration()
	_test_sim_bridge_and_zero_tofu()

	print("=== Neon Rush Unit Tests Completed: %d failure(s) ===" % _failures)
	quit(0 if _failures == 0 else 1)


func _test_start_run_and_geometry() -> void:
	print("--- Test 1: Start Run, Determinism, BIH & 3-Tier Geometry ---")
	var m1 := NeonRushMode.new()
	_assert_true(not m1.is_active(), "Idle NeonRushMode is not active before start_run")
	_assert_true(m1.get_mode_id() == "neon_rush", "get_mode_id() returns 'neon_rush'")

	var started_payloads: Array = []
	m1.run_started.connect(func(info: Dictionary) -> void: started_payloads.append(info))

	var s1 := m1.start_run(4242)
	_assert_true(m1.is_active(), "is_active() is true after start_run()")
	_assert_true(started_payloads.size() == 1, "run_started signal emitted once")
	_assert_near(float(s1["time_left"]), 90.0, 1e-4, "Initial clock is 90.0s")
	_assert_true(int(s1["rack_index"]) == 1 and int(s1["rack_ball_count"]) == 6, "Rack 1 starts with 6 object balls")
	_assert_true(bool(s1["bih_available"]), "Rack 1 grants opening ball-in-hand")

	var balls1: Array = s1["balls"]
	_assert_true(balls1.size() == 7, "Rack 1 balls array has 7 balls (1 cue + 6 object)")
	var alive1 := _get_alive_ids(balls1)
	_assert_true(alive1.size() == 6 and alive1.has(8), "Rack 1 has 6 distinct object balls including 8-ball")

	var ver1 := GhostLayoutGenerator.verify_layout(s1["state"], EquipmentCatalog.DEFAULT_TABLE_ID, {}, null)
	_assert_true(bool(ver1["ok"]), "Rack 1 passes GhostLayoutGenerator 3-tier geometric verification")

	# Deterministic same seed vs different seed
	var m2 := NeonRushMode.new()
	var s2 := m2.start_run(4242)
	var m3 := NeonRushMode.new()
	var s3 := m3.start_run(9999)
	_assert_true(JSON.stringify(s1["balls"]) == JSON.stringify(s2["balls"]), "Identical seed produces identical rack layout")
	_assert_true(JSON.stringify(s1["balls"]) != JSON.stringify(s3["balls"]), "Different seed produces distinct rack layout")

	# BIH cue ball placement works before first shot, disabled after commit
	_assert_true(m1.set_cue_ball_position(Vector2(-0.55, 0.12)), "set_cue_ball_position succeeds while BIH available")
	m1.notify_shot_committed()
	_assert_true(not m1.set_cue_ball_position(Vector2(-0.40, 0.0)), "set_cue_ball_position rejected after shot committed")


func _test_clock_and_moving_pause() -> void:
	print("--- Test 2: 90s Clock Countdown & Balls-Moving Pause Fairness ---")
	var m := NeonRushMode.new()
	m.start_run(101)

	var timer_events: Array = []
	m.timer_updated.connect(func(tl: float, paused: bool, od: bool) -> void:
		timer_events.append({"tl": tl, "paused": paused, "od": od})
	)

	var t1 := m.tick(12.5, false)
	_assert_near(float(t1["time_left"]), 77.5, 1e-4, "Aiming phase deducts 12.5s (90.0 -> 77.5)")
	_assert_true(not bool(t1["clock_paused"]) and not bool(t1["is_overdrive"]), "Aiming phase not paused and not overdrive")

	# Moving balls must pause countdown completely!
	var t2 := m.tick(6.25, true)
	_assert_near(float(t2["time_left"]), 77.5, 1e-4, "Balls moving pauses clock (remains 77.5s)")
	_assert_near(float(t2["delta_applied"]), 0.0, 1e-4, "delta_applied is 0.0 while balls moving")
	_assert_true(bool(t2["clock_paused"]), "clock_paused is true while balls moving")

	var t3 := m.tick(2.5, false)
	_assert_near(float(t3["time_left"]), 75.0, 1e-4, "Resuming aiming phase deducts 2.5s (77.5 -> 75.0)")
	_assert_true(not bool(t3["clock_paused"]), "clock_paused clears once balls stop")
	_assert_true(timer_events.size() >= 3, "timer_updated emitted on countdown & pause transitions")

	var hud := m.get_hud_state()
	_assert_near(float(hud["time_left"]), 75.0, 1e-4, "get_hud_state() reflects 75.0s time_left")
	_assert_true(not bool(hud["clock_paused"]), "get_hud_state() reflects unpaused clock")


func _test_streak_multiplier_and_time_cap() -> void:
	print("--- Test 3: Streak Multiplier Ladder (1x..5x MAX), Miss Reset & 120s Time Cap ---")
	var m := NeonRushMode.new()
	m.start_run(202)
	# Drop clock to 50s so we observe exact +3.0s deltas first.
	m.tick(40.0, false)
	_assert_near(m.time_left, 50.0, 1e-4, "Clock set to 50.0s before streak test")

	var expected_mults: Array[float] = [1.0, 1.5, 2.0, 3.0, 4.0, 5.0, 5.0]
	var expected_pts: Array[int] = [100, 150, 200, 300, 400, 500, 500]
	var running_total := 0

	# Pots 1..7 across rack 1 (6 balls) + ball 1 of rack 2 using jaw_kiss (0 skill bonus).
	for step in range(7):
		var cur_balls: Array = m.current_state["balls"]
		var alive := _get_alive_ids(cur_balls)
		var target_id := alive[0]
		var post_balls := _clone_balls_potting(cur_balls, [target_id])
		var summary := _make_pot_summary(target_id, "jaw_kiss")
		var res := m.evaluate_shot(summary, post_balls)

		running_total += expected_pts[step]
		_assert_true(int(res["streak"]) == step + 1, "Step %d streak == %d" % [step + 1, step + 1])
		_assert_near(float(res["streak_multiplier"]), expected_mults[step], 1e-4, "Step %d multiplier == %.1fx" % [step + 1, expected_mults[step]])
		_assert_true(int(res["points_earned"]) == expected_pts[step], "Step %d regular pot points == %d" % [step + 1, expected_pts[step]])
		_assert_true(int(res["total_score"]) == running_total, "Step %d cumulative score == %d" % [step + 1, running_total])

		if step < 5:
			_assert_near(float(res["time_delta"]), 3.0, 1e-4, "Step %d regular pot time bonus == +3.0s" % (step + 1))
		elif step == 5:
			# 6th ball clears Rack 1: +3.0s pot + 10.0s rack clear = +13.0s!
			_assert_true(bool(res["rack_cleared"]), "Step 6 clears Rack 1")
			_assert_near(float(res["time_delta"]), 13.0, 1e-4, "Step 6 rack-clear time bonus == +13.0s")
		else:
			_assert_near(float(res["time_delta"]), 3.0, 1e-4, "Step 7 (Rack 2 ball 1) keeps 5x MAX & +3.0s")

	# Normal miss (legal contact, 0 potted) resets streak to 0 without time penalty or BIH.
	var before_miss_time := m.time_left
	var alive_now := _get_alive_ids(m.current_state["balls"])
	var miss_summary := {
		"duration": 0.5,
		"events": [{"time": 0.1, "type": "ball_ball", "ball_a": 0, "ball_b": alive_now[0]}],
	}
	var miss_res := m.evaluate_shot(miss_summary, m.current_state["balls"])
	_assert_true(str(miss_res["outcome"]) == "miss" and not bool(miss_res["foul"]), "Legal hit with 0 pots is normal miss (not foul)")
	_assert_true(int(miss_res["streak"]) == 0 and int(miss_res["max_streak"]) == 7, "Miss resets streak to 0 while preserving max_streak=7")
	_assert_near(float(miss_res["time_left"]), before_miss_time, 1e-4, "Normal miss incurs 0 time penalty")
	_assert_true(not bool(miss_res["bih_available"]), "Normal miss does not grant ball-in-hand")

	# Time cap above 90s up to 120.0s MAX!
	var m_cap := NeonRushMode.new()
	m_cap.start_run(203)
	# Start at 90s -> clear entire 6-ball rack (+3s * 5 + 13s = +28s => 118s), then pot 2 more balls (+6s => capped at 120.0s!)
	for _i in range(6):
		var cb: Array = m_cap.current_state["balls"]
		var al := _get_alive_ids(cb)
		m_cap.evaluate_shot(_make_pot_summary(al[0], "jaw_kiss"), _clone_balls_potting(cb, [al[0]]))
	_assert_near(m_cap.time_left, 118.0, 1e-4, "Time can exceed 90.0s (reached 118.0s after clearing Rack 1)")
	var cb2: Array = m_cap.current_state["balls"]
	var al2 := _get_alive_ids(cb2)
	var cap_res := m_cap.evaluate_shot(_make_pot_summary(al2[0], "jaw_kiss"), _clone_balls_potting(cb2, [al2[0]]))
	_assert_near(float(cap_res["time_left"]), 120.0, 1e-4, "Time caps strictly at 120.0s")
	_assert_true(bool(cap_res["time_capped"]), "time_capped flag set when bonus hits 120.0s ceiling")
	_assert_near(float(cap_res["time_delta"]), 2.0, 1e-4, "Actual time_delta reflects clamped +2.0s (118 -> 120)")


func _test_skill_bonuses_and_multi_pot() -> void:
	print("--- Test 4: Skill Shot Bonuses (+50/+150/+120/+80*(n-1)) & Trick +2.0s ---")
	var m := NeonRushMode.new()
	m.start_run(303)
	m.tick(40.0, false) # 50.0s

	# 1) Clean swish (streak 1 -> 1.0x): base 100 + 50 = 150, +3.0s
	var cb: Array = m.current_state["balls"]
	var al := _get_alive_ids(cb)
	var r_swish := m.evaluate_shot(_make_pot_summary(al[0], "clean_swish"), _clone_balls_potting(cb, [al[0]]))
	_assert_true(int(r_swish["skill_bonus"]) == 50 and int(r_swish["points_earned"]) == 150, "Clean swish gives +50 skill bonus (150 total at 1x)")
	_assert_near(float(r_swish["time_delta"]), 3.0, 1e-4, "Clean swish awards +3.0s regular pot time")

	# 2) Bank shot (streak 2 -> 1.5x): base 150 + 150 = 300, +5.0s (+3.0s + 2.0s trick)
	cb = m.current_state["balls"]
	al = _get_alive_ids(cb)
	var r_bank := m.evaluate_shot(_make_pot_summary(al[0], "bank"), _clone_balls_potting(cb, [al[0]]))
	_assert_true(int(r_bank["skill_bonus"]) == 150 and int(r_bank["points_earned"]) == 300, "Bank shot gives +150 skill bonus (150 base + 150 = 300 at 1.5x)")
	_assert_true(bool(r_bank["is_trick_shot"]), "Bank shot flagged as trick shot")
	_assert_near(float(r_bank["time_delta"]), 5.0, 1e-4, "Bank trick shot awards +5.0s (+3.0s pot + 2.0s trick)")

	# 3) Combo shot (streak 3 -> 2.0x): base 200 + 120 = 320, +5.0s
	cb = m.current_state["balls"]
	al = _get_alive_ids(cb)
	var r_combo := m.evaluate_shot(_make_pot_summary(al[0], "combo"), _clone_balls_potting(cb, [al[0]]))
	_assert_true(int(r_combo["skill_bonus"]) == 120 and int(r_combo["points_earned"]) == 320, "Combo shot gives +120 skill bonus (200 base + 120 = 320 at 2x)")
	_assert_true(bool(r_combo["is_trick_shot"]), "Combo shot flagged as trick shot")
	_assert_near(float(r_combo["time_delta"]), 5.0, 1e-4, "Combo trick shot awards +5.0s")

	# 4) Multi-pot of 3 balls in one shot (streak 4 -> 3.0x), using explicit callout_info!
	# Remaining 3 balls -> also clears Rack 1!
	cb = m.current_state["balls"]
	al = _get_alive_ids(cb)
	_assert_true(al.size() == 3, "3 balls remaining before 3-ball multi-pot test")
	var multi_summary := {
		"duration": 0.9,
		"events": [
			{"time": 0.10, "type": "ball_ball", "ball_a": 0, "ball_b": al[0]},
			{"time": 0.25, "type": "ball_pocketed", "ball_a": al[0], "ball_b": -1, "pocket_index": 0},
			{"time": 0.35, "type": "ball_pocketed", "ball_a": al[1], "ball_b": -1, "pocket_index": 2},
			{"time": 0.45, "type": "ball_pocketed", "ball_a": al[2], "ball_b": -1, "pocket_index": 5},
		],
	}
	var multi_callout := {"kinds": ["clean_swish", "combo", "jaw_kiss"]}
	var r_multi := m.evaluate_shot(multi_summary, _clone_balls_potting(cb, al), multi_callout)
	# base = 100 * 3 * 3.0 = 900; skill = 50 + 120 + 0 = 170; multi_pot_bonus = 80 * (3-1) = 160 -> 1230
	_assert_true(int(r_multi["base_points"]) == 900, "3-ball multi-pot at 3x has base_points == 900")
	_assert_true(int(r_multi["skill_bonus"]) == 170, "3-ball multi-pot skill_bonus == 170 (50+120+0)")
	_assert_true(int(r_multi["multi_pot_bonus"]) == 160, "3-ball multi-pot bonus == 160 (80*(3-1))")
	_assert_true(int(r_multi["points_earned"]) == 1230, "3-ball multi-pot total points == 1230")
	# Time: 3.0 * 3 (pots) + 2.0 (combo trick) + 10.0 (rack clear) = +21.0s!
	_assert_true(bool(r_multi["rack_cleared"]), "3-ball multi-pot cleared final 3 balls of Rack 1")
	_assert_near(float(r_multi["time_delta"]), 21.0, 1e-4, "3-ball trick rack-clear awards +21.0s (9+2+10)")


func _test_no_early_eight_loss_and_rack_progression() -> void:
	print("--- Test 5: Early 8-Ball Legal & Auto Rack Upgrade (6 -> 7 -> 8 -> 9 -> 9) ---")
	var m := NeonRushMode.new()
	m.start_run(404)

	var rack_signals: Array = []
	m.rack_cleared.connect(func(cleared_cnt: int, next_idx: int, next_balls_cnt: int, bonus_s: float, next_b: Array) -> void:
		rack_signals.append({
			"cleared": cleared_cnt,
			"next_idx": next_idx,
			"next_balls_cnt": next_balls_cnt,
			"bonus_s": bonus_s,
			"arr_len": next_b.size(),
		})
	)

	# Pot ball 8 FIRST while 5 other colored balls remain on table!
	var cb: Array = m.current_state["balls"]
	var r_early8 := m.evaluate_shot(_make_pot_summary(8, "clean_swish"), _clone_balls_potting(cb, [8]))
	_assert_true(not bool(r_early8["foul"]) and m.is_active(), "Early 8-ball pot is NOT a foul and does NOT end run")
	_assert_true(int(r_early8["points_earned"]) == 150 and int(r_early8["streak"]) == 1, "Early 8-ball pot awards full score & streak")
	_assert_true(not bool(r_early8["rack_cleared"]) and (r_early8["remaining_object_ids"] as Array).size() == 5, "5 colored balls remain after early 8-ball pot")

	# Clear remaining 5 colored balls -> Rack 1 cleared -> auto-upgrades to Rack 2 (7 balls)!
	for i in range(5):
		cb = m.current_state["balls"]
		var al := _get_alive_ids(cb)
		var res := m.evaluate_shot(_make_pot_summary(al[0], "jaw_kiss"), _clone_balls_potting(cb, [al[0]]))
		if i == 4:
			_assert_true(bool(res["rack_cleared"]), "Clearing final colored ball completes Rack 1 even though 8-ball fell first")
			_assert_true(int(res["rack_index"]) == 2 and int(res["rack_ball_count"]) == 7, "Rack 1 clear auto-advances to Rack 2 (7 balls)")
			_assert_true((res["next_rack_balls"] as Array).size() == 8, "next_rack_balls has 8 entries (1 cue + 7 object)")
			_assert_true(bool(res["bih_available"]), "New Rack 2 grants free opening ball-in-hand")

	_assert_true(rack_signals.size() == 1 and int(rack_signals[0]["next_balls_cnt"]) == 7, "rack_cleared signal fired with Rack 2 = 7 balls")

	# Clear Rack 2 leaving ball 8 for LAST -> Rack 2 cleared -> auto-upgrades to Rack 3 (8 balls)!
	var r2_alive := _get_alive_ids(m.current_state["balls"])
	var r2_order: Array[int] = []
	for bid in r2_alive:
		if bid != 8:
			r2_order.append(bid)
	r2_order.append(8)
	for bid in r2_order:
		cb = m.current_state["balls"]
		var res2 := m.evaluate_shot(_make_pot_summary(bid, "jaw_kiss"), _clone_balls_potting(cb, [bid]))
		if bid == 8:
			_assert_true(bool(res2["rack_cleared"]) and int(res2["racks_cleared"]) == 2, "Potting 8-ball last clears Rack 2")
			_assert_true(int(res2["rack_index"]) == 3 and int(res2["rack_ball_count"]) == 8, "Rack 2 clear auto-advances to Rack 3 (8 balls)")
			_assert_true((res2["next_rack_balls"] as Array).size() == 9, "Rack 3 balls array has 9 entries (1 cue + 8 object)")

	# Verify build_next_rack_balls() progression: Rack 3 (8) -> Rack 4 (9) -> Rack 5 (9 cap)
	var b4 := m.build_next_rack_balls()
	_assert_true(m.rack_index == 4 and m.current_rack_ball_count == 9 and b4.size() == 10, "build_next_rack_balls() advances to Rack 4 (9 object + 1 cue)")
	var ver4 := GhostLayoutGenerator.verify_layout({"balls": b4}, EquipmentCatalog.DEFAULT_TABLE_ID, {}, null)
	_assert_true(bool(ver4["ok"]), "Rack 4 (9 balls) passes 3-tier verification")

	var b5 := m.build_next_rack_balls()
	_assert_true(m.rack_index == 5 and m.current_rack_ball_count == 9 and b5.size() == 10, "build_next_rack_balls() caps Rack 5 at 9 object balls")


func _test_fouls_and_free_ball_in_hand() -> void:
	print("--- Test 6: Fouls (-5.0s, Streak Reset to 1x, Immediate Free BIH, Safe Cue Respot) ---")
	var m := NeonRushMode.new()
	m.start_run(505)
	m.tick(30.0, false) # 60.0s

	var foul_events: Array = []
	m.foul_committed.connect(func(reason: String, pen: float, new_t: float) -> void:
		foul_events.append({"reason": reason, "pen": pen, "new_t": new_t})
	)

	# Build a 3-streak first (time: 60 -> 63 -> 66 -> 69)
	for _i in range(3):
		var cb: Array = m.current_state["balls"]
		var al := _get_alive_ids(cb)
		m.evaluate_shot(_make_pot_summary(al[0], "jaw_kiss"), _clone_balls_potting(cb, [al[0]]))
	_assert_true(m.streak == 3 and not m.bih_available, "Pre-foul state: streak=3 (2x), BIH=false")
	var pre_foul_score := m.score
	var pre_foul_time := m.time_left # 69.0s

	# 1) Cue ball scratch (also pots an object ball -> must score 0 and penalize -5.0s!)
	var cb_s: Array = m.current_state["balls"]
	var al_s := _get_alive_ids(cb_s)
	var scratch_summary := _make_pot_summary(al_s[0], "clean_swish", al_s[0], true)
	var r_scratch := m.evaluate_shot(scratch_summary, _clone_balls_potting(cb_s, [al_s[0], 0]))
	_assert_true(bool(r_scratch["foul"]) and bool(r_scratch["scratched"]), "Scratch detected as foul")
	_assert_true(int(r_scratch["points_earned"]) == 0 and m.score == pre_foul_score, "Scratch awards 0 points even if object ball dropped")
	_assert_true(int(r_scratch["streak"]) == 0 and absf(float(r_scratch["streak_multiplier"]) - 1.0) < 1e-4, "Scratch resets streak to 0 and multiplier to 1x")
	_assert_near(float(r_scratch["time_left"]), pre_foul_time - 5.0, 1e-4, "Scratch deducts exactly 5.0s (69 -> 64)")
	_assert_true(bool(r_scratch["bih_available"]), "Scratch immediately grants free ball-in-hand")
	_assert_true(m.set_cue_ball_position(Vector2(-0.30, 0.15)), "Player can immediately reposition cue ball after scratch")

	# Verify cue ball is stationary in current_state after scratch respot
	var cue_stationary := false
	for b_var in m.current_state["balls"]:
		if b_var is Dictionary and int((b_var as Dictionary).get("id", -1)) == 0:
			cue_stationary = str((b_var as Dictionary).get("state", "")) == "stationary"
	_assert_true(cue_stationary, "Scratched cue ball safely respotted as stationary")

	# 2) Air-ball no-hit foul
	var pre_nohit_time := m.time_left
	var nohit_summary := {"duration": 0.4, "events": []}
	var r_nohit := m.evaluate_shot(nohit_summary, m.current_state["balls"])
	_assert_true(bool(r_nohit["foul"]) and bool(r_nohit["no_hit"]), "Air-ball no-hit detected as foul")
	_assert_near(float(r_nohit["time_left"]), pre_nohit_time - 5.0, 1e-4, "No-hit foul deducts 5.0s")
	_assert_true(bool(r_nohit["bih_available"]), "No-hit foul grants free ball-in-hand")
	_assert_true(foul_events.size() == 2, "foul_committed signal emitted twice")

	# 3) Edge case: scratch while potting the LAST remaining object ball -> rerack without +10s or empty table!
	var cb_last: Array = m.current_state["balls"]
	var al_last := _get_alive_ids(cb_last)
	var all_plus_cue: Array[int] = [0]
	for bid in al_last:
		all_plus_cue.append(bid)
	var last_scratch_events: Array = [{"time": 0.10, "type": "ball_ball", "ball_a": 0, "ball_b": al_last[0]}]
	for idx in range(al_last.size()):
		last_scratch_events.append({"time": 0.2 + 0.05 * idx, "type": "ball_pocketed", "ball_a": al_last[idx], "ball_b": -1, "pocket_index": 2})
	last_scratch_events.append({"time": 0.45, "type": "ball_pocketed", "ball_a": 0, "ball_b": -1, "pocket_index": 0})
	var r_empty_guard := m.evaluate_shot({"duration": 0.6, "events": last_scratch_events}, _clone_balls_potting(cb_last, all_plus_cue))
	_assert_true(bool(r_empty_guard["reracked_after_foul"]), "Scratching on final object ball triggers safe rerack")
	_assert_true(not bool(r_empty_guard["rack_cleared"]) and m.racks_cleared == 0, "Scratch on final ball does NOT award rack clear")
	_assert_true((r_empty_guard["remaining_object_ids"] as Array).size() == 6, "Table is repopulated with 6 object balls (no empty-table softlock)")


func _test_overdrive_and_time_expiry() -> void:
	print("--- Test 7: Final 10s OVERDRIVE (x1.5 Score, Signals, Exit/Re-enter & Expiry) ---")
	var m := NeonRushMode.new()
	m.start_run(606)

	var od_enters: Array = []
	var od_exits: Array = []
	var expired_summaries: Array = []
	var finished_summaries: Array = []
	m.overdrive_entered.connect(func(tl: float) -> void: od_enters.append(tl))
	m.overdrive_exited.connect(func(tl: float) -> void: od_exits.append(tl))
	m.time_expired.connect(func(sum: Dictionary) -> void: expired_summaries.append(sum))
	m.run_finished.connect(func(sum: Dictionary) -> void: finished_summaries.append(sum))

	# Tick 79.0s -> 11.0s (not overdrive yet)
	var t_pre := m.tick(79.0, false)
	_assert_true(not bool(t_pre["is_overdrive"]) and od_enters.is_empty(), "At 11.0s, OVERDRIVE has not started")

	# Tick 1.5s -> 9.5s (enters OVERDRIVE!)
	var t_od := m.tick(1.5, false)
	_assert_true(bool(t_od["is_overdrive"]) and bool(t_od["overdrive_just_entered"]), "At 9.5s, OVERDRIVE enters cleanly")
	_assert_true(od_enters.size() == 1, "overdrive_entered emitted once")

	# Tick 1.0s more -> 8.5s (stays in OVERDRIVE, no duplicate signal)
	var t_od2 := m.tick(1.0, false)
	_assert_true(bool(t_od2["is_overdrive"]) and not bool(t_od2["overdrive_just_entered"]) and od_enters.size() == 1, "Staying in OVERDRIVE does not re-emit overdrive_entered")

	# Pot a clean_swish at 8.5s (streak 1, 1.0x): (100 + 50) * 1.5 = 225!
	# Time becomes 8.5 + 3.0 = 11.5s -> exits OVERDRIVE!
	var cb: Array = m.current_state["balls"]
	var al := _get_alive_ids(cb)
	var r_od_pot := m.evaluate_shot(_make_pot_summary(al[0], "clean_swish"), _clone_balls_potting(cb, [al[0]]))
	_assert_true(bool(r_od_pot["overdrive_active"]), "Shot taken at 8.5s receives OVERDRIVE active flag")
	_assert_near(float(r_od_pot["overdrive_multiplier"]), 1.5, 1e-4, "OVERDRIVE multiplier is 1.5x")
	_assert_true(int(r_od_pot["points_earned"]) == 225, "OVERDRIVE clean swish scores (100+50)*1.5 == 225")
	_assert_near(float(r_od_pot["time_left"]), 11.5, 1e-4, "Pot pushes clock to 11.5s")
	_assert_true(not m.is_overdrive and od_exits.size() == 1, "Crossing back above 10.0s exits OVERDRIVE & emits overdrive_exited")

	# Drop back to 4.0s -> re-enters OVERDRIVE!
	m.tick(7.5, false)
	_assert_true(m.is_overdrive and od_enters.size() == 2, "Re-entering <=10s re-triggers overdrive_entered")

	# Tick past 0 -> run finishes cleanly!
	var t_end := m.tick(5.0, false)
	_assert_near(float(t_end["time_left"]), 0.0, 1e-4, "Clock clamps at 0.0s on expiry")
	_assert_true(bool(t_end["time_expired"]) and not m.is_active(), "Run ends on time expiry")
	_assert_true(expired_summaries.size() == 1 and finished_summaries.size() == 1, "time_expired and run_finished signals each fire once")
	_assert_true(str(finished_summaries[0]["finish_reason"]) == "time_up", "Result summary records finish_reason='time_up'")
	_assert_true(int(finished_summaries[0]["overdrive_pots"]) == 1, "Result summary tracks overdrive_pots=1")

	# Post-finish calls are safe no-ops
	var score_after := m.score
	m.tick(2.0, false)
	var noop_res := m.evaluate_shot(_make_pot_summary(al[1], "clean_swish"), m.current_state["balls"])
	_assert_true(bool(noop_res.get("ignored", false)) and m.score == score_after and expired_summaries.size() == 1, "Post-finish tick/evaluate_shot are safe no-ops")


func _test_street_rank_thresholds() -> void:
	print("--- Test 8: Street Rank Grading (S+ / S / A / B / C) ---")
	_assert_true(NeonRushMode.compute_rank(3800, 2) == "S+", "3800 pts + 2 racks -> S+")
	_assert_true(NeonRushMode.compute_rank(5200, 3) == "S+", "5200 pts + 3 racks -> S+")
	_assert_true(NeonRushMode.compute_rank(4500, 1) == "S", "4500 pts + only 1 rack -> S (requires >=2 racks for S+)")
	_assert_true(NeonRushMode.compute_rank(3799, 4) == "S", "3799 pts + 4 racks -> S")
	_assert_true(NeonRushMode.compute_rank(2500, 0) == "S", "2500 pts + 0 racks -> S")
	_assert_true(NeonRushMode.compute_rank(2499, 2) == "A", "2499 pts -> A")
	_assert_true(NeonRushMode.compute_rank(1500, 0) == "A", "1500 pts -> A")
	_assert_true(NeonRushMode.compute_rank(1499, 0) == "B", "1499 pts -> B")
	_assert_true(NeonRushMode.compute_rank(800, 0) == "B", "800 pts -> B")
	_assert_true(NeonRushMode.compute_rank(799, 0) == "C", "799 pts -> C")
	_assert_true(NeonRushMode.compute_rank(0, 0) == "C", "0 pts -> C")


func _test_progress_store_neon_rush_and_migration() -> void:
	print("--- Test 9: ProgressStore neon_rush Persistence, Cap, Idempotency & v1/v2/v3 Compatibility ---")
	var path_nr := "user://test_neon_rush_progress.json"
	var ps := ProgressStore.new(path_nr)
	ps.clear_all(true)

	var init_nr := ps.get_neon_rush_stats()
	_assert_true(
		int(init_nr["best_score"]) == 0
		and str(init_nr["best_rank"]) == ""
		and int(init_nr["best_pots"]) == 0
		and int(init_nr["best_racks_cleared"]) == 0
		and int(init_nr["best_streak"]) == 0
		and int(init_nr["games_played"]) == 0
		and (init_nr["history"] as Array).is_empty(),
		"Fresh ProgressStore initializes clean neon_rush defaults"
	)

	# Run 1 from a real NeonRushMode summary + idempotency verification
	var m := NeonRushMode.new()
	m.start_run(707)
	m.tick(85.0, false) # 5.0s left (OVERDRIVE)
	var cb: Array = m.current_state["balls"]
	var al := _get_alive_ids(cb)
	m.evaluate_shot(_make_pot_summary(al[0], "bank"), _clone_balls_potting(cb, [al[0]]))
	m.tick(20.0, false) # expires
	var sum1 := m.get_result_summary()

	var rec1 := ps.record_neon_rush_result(sum1)
	_assert_true(bool(rec1["recorded"]) and bool(rec1["saved"]) and not bool(rec1["duplicate"]), "record_neon_rush_result persists real NeonRushMode summary")
	_assert_true(not FileAccess.file_exists(path_nr + ".tmp"), "Atomic save leaves no .tmp file behind")

	var rec1_dup := ps.record_neon_rush_result(sum1)
	_assert_true(not bool(rec1_dup["recorded"]) and bool(rec1_dup["duplicate"]), "Duplicate submission with same run_id is rejected idempotently")
	_assert_true(int(ps.get_neon_rush_stats()["games_played"]) == 1, "Idempotent rejection keeps games_played == 1")

	# Record 11 more runs (total 12 games) covering C -> B -> A -> S -> S+ and verify 10-entry history cap!
	var synthetic_runs: Array[Dictionary] = [
		{"run_id": "nr_syn_02", "score": 900, "rank": "B", "pots": 7, "racks_cleared": 1, "max_streak": 3},
		{"run_id": "nr_syn_03", "score": 1650, "rank": "A", "pots": 10, "racks_cleared": 1, "max_streak": 5},
		{"run_id": "nr_syn_04", "score": 2900, "rank": "S", "pots": 14, "racks_cleared": 2, "max_streak": 6},
		{"run_id": "nr_syn_05", "score": 4150, "rank": "S+", "pots": 18, "racks_cleared": 3, "max_streak": 9},
		{"run_id": "nr_syn_06", "score": 1200, "rank": "B", "pots": 8, "racks_cleared": 1, "max_streak": 4},
		{"run_id": "nr_syn_07", "score": 500, "rank": "C", "pots": 4, "racks_cleared": 0, "max_streak": 2},
		{"run_id": "nr_syn_08", "score": 2600, "rank": "S", "pots": 13, "racks_cleared": 2, "max_streak": 7},
		{"run_id": "nr_syn_09", "score": 1900, "rank": "A", "pots": 11, "racks_cleared": 1, "max_streak": 5},
		{"run_id": "nr_syn_10", "score": 3100, "rank": "S", "pots": 15, "racks_cleared": 2, "max_streak": 8},
		{"run_id": "nr_syn_11", "score": 1100, "rank": "B", "pots": 6, "racks_cleared": 1, "max_streak": 3},
		{"run_id": "nr_syn_12", "score": 2200, "rank": "A", "pots": 12, "racks_cleared": 1, "max_streak": 6},
	]
	for run_d in synthetic_runs:
		var r := ps.record_neon_rush_result(run_d)
		_assert_true(bool(r["recorded"]), "Recorded synthetic run %s" % str(run_d["run_id"]))

	# Reload from disk into a completely fresh ProgressStore!
	var ps_reload := ProgressStore.new(path_nr)
	var st := ps_reload.get_neon_rush_stats()
	_assert_true(int(st["games_played"]) == 12, "Reloaded games_played == 12")
	_assert_true(int(st["best_score"]) == 4150, "Reloaded best_score == 4150")
	_assert_true(str(st["best_rank"]) == "S+", "Reloaded best_rank == 'S+' (never downgraded by later A/B/C runs)")
	_assert_true(int(st["best_pots"]) == 18, "Reloaded best_pots == 18")
	_assert_true(int(st["best_racks_cleared"]) == 3, "Reloaded best_racks_cleared == 3")
	_assert_true(int(st["best_streak"]) == 9, "Reloaded best_streak == 9")
	var hist: Array = st["history"]
	_assert_true(hist.size() == 10, "History capped cleanly at 10 most recent runs")
	_assert_true(str((hist[0] as Dictionary)["run_id"]) == "nr_syn_12", "Newest run (nr_syn_12) is at history[0]")
	_assert_true(str((hist[9] as Dictionary)["run_id"]) == "nr_syn_03", "Oldest kept run (nr_syn_03) is at history[9]")
	ps_reload.clear_all(true)

	# Backward compatibility: legacy v1, v2, and pre-neon-rush v3 save files load cleanly!
	var p_v1 := "user://test_nr_legacy_v1.json"
	var f1 := FileAccess.open(p_v1, FileAccess.WRITE)
	f1.store_string(JSON.stringify({"version": 1, "stars": {"L1": 3, "L2": 2}}))
	f1.close()
	var ps_v1 := ProgressStore.new(p_v1)
	_assert_true(
		ps_v1.get_stage_stars("L1") == 3
		and ps_v1.get_stage_stars("L2") == 2
		and int(ps_v1.get_neon_rush_stats()["games_played"]) == 0,
		"Legacy v1 save loads with stars intact and default neon_rush"
	)
	ps_v1.clear_all(true)

	var p_v2 := "user://test_nr_legacy_v2.json"
	var f2 := FileAccess.open(p_v2, FileAccess.WRITE)
	f2.store_string(JSON.stringify({
		"version": 2,
		"stars": {"L1": 3},
		"pve_stats": {"easy": {"wins": 3, "losses": 1}, "medium": {"wins": 2, "losses": 0}, "hard": {"wins": 0, "losses": 1}},
		"pvp_stats": {"wins": 4, "losses": 2},
		"player_name": "街头球手",
		"master_cleared_stages": {"L1": true},
		"sandbox_mastered_count": 5,
	}))
	f2.close()
	var ps_v2 := ProgressStore.new(p_v2)
	_assert_true(
		ps_v2.get_player_name() == "街头球手"
		and int(ps_v2.get_pve_stats("easy")["wins"]) == 3
		and int(ps_v2.get_pvp_stats()["wins"]) == 4
		and ps_v2.get_sandbox_mastered_count() == 5
		and int(ps_v2.get_neon_rush_stats()["games_played"]) == 0,
		"Legacy v2 save loads cleanly with all fields preserved & default neon_rush"
	)
	ps_v2.clear_all(true)

	var p_v3 := "user://test_nr_legacy_v3.json"
	var f3 := FileAccess.open(p_v3, FileAccess.WRITE)
	f3.store_string(JSON.stringify({
		"version": 3,
		"stars": {"L1": 3, "L15": 3},
		"career_stats": {"total_shots": 120, "pot_shots": 88, "total_pots": 95, "best_streak": 11},
		"peak_rank_tier": 4,
		"equipped_title": "清台高手",
		"tour_clears": {"tour_1_casual": {"cleared": true, "wins": 2, "attempts": 2, "best_margin": 2}},
	}))
	f3.close()
	var ps_v3 := ProgressStore.new(p_v3)
	ps_v3.record_neon_rush_result({"run_id": "nr_on_v3", "score": 1800, "pots": 10, "racks_cleared": 1, "max_streak": 5})
	var ps_v3_re := ProgressStore.new(p_v3)
	_assert_true(
		ps_v3_re.get_stage_stars("L15") == 3
		and int(ps_v3_re.get_career_stats()["total_pots"]) == 95
		and ps_v3_re.get_peak_rank_tier() == 4
		and ps_v3_re.get_equipped_title() == "清台高手"
		and ps_v3_re.is_tour_station_cleared("tour_1_casual")
		and int(ps_v3_re.get_neon_rush_stats()["best_score"]) == 1800
		and str(ps_v3_re.get_neon_rush_stats()["best_rank"]) == "A",
		"Legacy v3 save migrates seamlessly & preserves all v3 fields alongside new neon_rush stats"
	)
	ps_v3_re.clear_all(true)


func _test_sim_bridge_and_zero_tofu() -> void:
	print("--- Test 10: Real C++ SimBridge Integration & Zero-Tofu Glyph Audit ---")
	var bridge := SimBridge.new()
	var init_ok := bridge.initialize()
	_assert_true(init_ok, "SimBridge initializes C++20 BilliardsEngine")
	if init_ok:
		var m := NeonRushMode.new()
		m.setup(bridge)
		var start_res := m.start_run(888, bridge.get_table_geometry(), "joy_fast")
		var ver := GhostLayoutGenerator.verify_layout(start_res["state"], "joy_fast", bridge.get_table_geometry(), bridge)
		_assert_true(bool(ver["ok"]), "NeonRushMode layout on joy_fast passes C++ SimBridge 3-tier verification")

		# Execute a real C++ physics simulation on the generated rack and feed to evaluate_shot!
		var shot_in := {
			"cue_ball_id": 0,
			"aim_yaw": 0.0,
			"speed": 2.4,
			"tip_x": 0.0,
			"tip_y": 0.0,
			"elevation_deg": 3.0,
		}
		var sim_sum := bridge.simulate_shot(m.current_state, shot_in)
		_assert_true(not sim_sum.has("error"), "Real C++ simulate_shot succeeds on NeonRushMode rack")
		var dur := bridge.get_last_shot_duration()
		var final_st := bridge.sample_last_shot(dur)
		var eval_res := m.evaluate_shot(sim_sum, final_st.get("balls", []))
		_assert_true(int(eval_res["shot_index"]) == 1 and m.is_active(), "NeonRushMode evaluates real C++ ShotSummary cleanly")

	# Zero-Tofu font glyph check on all NeonRushMode Chinese UI strings.
	var missing_total := 0
	for s in NeonRushMode.get_all_ui_strings():
		var miss := UiFont.find_missing_chars(s)
		if not miss.is_empty():
			push_error("Missing glyphs in '%s': %s" % [s, str(miss)])
			missing_total += miss.size()
	_assert_true(missing_total == 0, "Zero-Tofu guarantee: all NeonRushMode UI strings have 0 missing glyphs in NotoSansSC")
