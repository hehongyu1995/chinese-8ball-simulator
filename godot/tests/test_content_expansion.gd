extends SceneTree

## Independent physics-solvability & Zero-Tofu verification suite for WT13:
##   1. WeaknessDrillCatalog (12 archetypes): backward compatibility of original 7,
##      strict placement legality & non-overlap on both 85mm (xingpai_pro) and
##      81mm (vintage_nap) tables, and full C++20 SimBridge simulation verification
##      of all 5 new advanced drills (target ball pocketed in target pocket, zero scratch,
##      plus drill-specific physics checks: draw brake vs follow scratch, bank cushion,
##      K-ball rail rebound + cluster breakup, and directional nap rolling delta).
##   2. BilliardGlossary (21 -> 36 entries): backward compatibility of original 21 IDs,
##      strictly >= 36 unique IDs, all categories valid, non-empty required fields.
##   3. Zero-Tofu & Zero-Emoji compliance via UiFont.find_missing_chars == 0 across
##      both catalogs' UI strings and full source files.

var _passed := 0
var _failed := 0


func _init() -> void:
	call_deferred("_run")


func _assert_true(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
		print("[PASS] ", msg)
	else:
		_failed += 1
		push_error("[FAIL] " + msg)
		print("[FAIL] ", msg)


func _count_disallowed_emojis(text: String) -> int:
	var count := 0
	for i in range(text.length()):
		var cp := text.unicode_at(i)
		if (cp >= 0x1F300 and cp <= 0x1FAFF) or (cp >= 0x2600 and cp <= 0x27BF):
			count += 1
	return count


func _simulate_and_inspect(sb: SimBridge, balls: Array, shot: Dictionary, target_id: int) -> Dictionary:
	var state := {"balls": balls}
	var res := sb.simulate_shot(state, shot)
	if res.has("error"):
		return {"error": str(res["error"])}
	var events: Array = res.get("events", [])
	var final_state: Dictionary = res.get("final_state", {})
	var potted_target := false
	var target_pocket := -1
	var scratched := false
	var scratch_pocket := -1
	var target_cushions := 0
	var cue_cushions := 0
	var cue_hit_balls: Array[int] = []
	for ev_v in events:
		var ev: Dictionary = ev_v
		var t := str(ev.get("type", ""))
		if t == "ball_pocketed":
			var bid := int(ev.get("ball_a", -1))
			var pid := int(ev.get("pocket_index", -1))
			if bid == 0:
				scratched = true
				scratch_pocket = pid
			if bid == target_id:
				potted_target = true
				target_pocket = pid
		elif t == "ball_cushion":
			var bid := int(ev.get("ball_a", -1))
			if bid == target_id:
				target_cushions += 1
			elif bid == 0:
				cue_cushions += 1
		elif t == "ball_ball":
			var a := int(ev.get("ball_a", -1))
			var b := int(ev.get("ball_b", -1))
			if a == 0 and not cue_hit_balls.has(b):
				cue_hit_balls.append(b)
			elif b == 0 and not cue_hit_balls.has(a):
				cue_hit_balls.append(a)
	var final_balls := {}
	for fb_v in (final_state.get("balls", []) as Array):
		var fb: Dictionary = fb_v
		var fp: Array = fb["pos"]
		final_balls[int(fb["id"])] = {
			"pos": Vector2(float(fp[0]), float(fp[2])),
			"state": str(fb["state"]),
		}
	return {
		"error": "",
		"potted_target": potted_target,
		"target_pocket": target_pocket,
		"scratched": scratched,
		"scratch_pocket": scratch_pocket,
		"target_cushions": target_cushions,
		"cue_cushions": cue_cushions,
		"cue_hit_balls": cue_hit_balls,
		"final_balls": final_balls,
	}


func _run() -> void:
	print("=== WT13 Content Expansion Verification Suite ===")

	# ------------------------------------------------------------------
	# 1. SimBridge initialization
	# ------------------------------------------------------------------
	var sb := SimBridge.new()
	var sim_ok := sb.initialize()
	_assert_true(sim_ok, "SimBridge initialized cleanly (version=%s)" % sb.get_version())
	if not sim_ok:
		_finish()
		return

	var base_spec := sb.get_default_table_spec()
	var base_cfg := sb.get_default_config()

	# ------------------------------------------------------------------
	# 2. WeaknessDrillCatalog backward compatibility & 12-item catalog checks
	# ------------------------------------------------------------------
	var orig_7: Array[String] = [
		"thin_cut",
		"english_spin",
		"long_straight",
		"rail_shot",
		"bank_shot",
		"scratch",
		"general",
	]
	var new_5: Array[String] = [
		"rail_draw_stop",
		"long_thin_cut",
		"k_ball_cluster",
		"middle_bank",
		"nap_speed_control",
	]

	_assert_true(
		WeaknessDrillCatalog.ARCHETYPE_ORDER.size() == 12,
		"WeaknessDrillCatalog.ARCHETYPE_ORDER expanded from 7 to 12 (got %d)" % WeaknessDrillCatalog.ARCHETYPE_ORDER.size()
	)

	var orig_order_ok := true
	for i in range(orig_7.size()):
		if i >= WeaknessDrillCatalog.ARCHETYPE_ORDER.size() or WeaknessDrillCatalog.ARCHETYPE_ORDER[i] != orig_7[i]:
			orig_order_ok = false
			break
	_assert_true(orig_order_ok, "WeaknessDrillCatalog preserves original 7 archetype IDs in exact order")

	var new_present_ok := true
	for nid in new_5:
		if not WeaknessDrillCatalog.ARCHETYPE_ORDER.has(nid):
			new_present_ok = false
		var def := WeaknessDrillCatalog.get_archetype_def(nid)
		if str(def.get("id", "")) != nid or str(def.get("coaching_tip", "")).strip_edges().is_empty():
			new_present_ok = false
	_assert_true(new_present_ok, "All 5 new high-priority Chinese 8-Ball drill archetypes registered with tips")

	# ------------------------------------------------------------------
	# 3. Placement & non-overlap validation across ALL 12 archetypes x 2 tables
	# ------------------------------------------------------------------
	var table_ids := ["xingpai_pro", "vintage_nap"]
	var placement_ok := true
	var placement_errors: Array[String] = []
	for tid in table_ids:
		var prof := MatchPhysicsProfile.build(tid, EquipmentCatalog.DEFAULT_CUE_ID, EquipmentCatalog.DEFAULT_TIP_ID, base_spec, base_cfg)
		sb.apply_physics_profile(prof)
		var geom := sb.get_table_geometry()
		var ball_r := float(geom.get("ball_radius", 0.028575))
		for aid in WeaknessDrillCatalog.ARCHETYPE_ORDER:
			var dr := WeaknessDrillCatalog.build_drill_state(aid, geom)
			var balls: Array = dr.get("balls", [])
			var st := {"balls": balls}
			if balls.size() < 2:
				placement_ok = false
				placement_errors.append("%s:%s:too_few_balls" % [tid, aid])
				continue
			for i in range(balls.size()):
				var bi: Dictionary = balls[i]
				var pi: Array = bi["pos"]
				var xi := float(pi[0])
				var zi := float(pi[2])
				if not sb.is_valid_ball_placement(st, int(bi["id"]), xi, zi):
					placement_ok = false
					placement_errors.append("%s:%s:invalid_b%d" % [tid, aid, int(bi["id"])])
				for j in range(i + 1, balls.size()):
					var bj: Dictionary = balls[j]
					var pj: Array = bj["pos"]
					var d := Vector2(xi, zi).distance_to(Vector2(float(pj[0]), float(pj[2])))
					if d < 2.0 * ball_r + 1e-4:
						placement_ok = false
						placement_errors.append("%s:%s:overlap_%d_%d" % [tid, aid, int(bi["id"]), int(bj["id"])])

	_assert_true(
		placement_ok,
		"All 12 WeaknessDrillCatalog archetypes pass legal placement & zero-overlap on 85mm & 81mm (%s)" % (
			"OK" if placement_errors.is_empty() else "; ".join(placement_errors)
		)
	)

	# ------------------------------------------------------------------
	# 4. C++20 SimBridge real physics solvability verification for all 5 new drills
	#    on BOTH xingpai_pro (85mm) AND vintage_nap (81mm)
	# ------------------------------------------------------------------
	var nap_cue_end := {}
	for tid in table_ids:
		var prof := MatchPhysicsProfile.build(tid, EquipmentCatalog.DEFAULT_CUE_ID, EquipmentCatalog.DEFAULT_TIP_ID, base_spec, base_cfg)
		sb.apply_physics_profile(prof)
		var geom := sb.get_table_geometry()

		for nid in new_5:
			var dr := WeaknessDrillCatalog.build_drill_state(nid, geom)
			var balls: Array = dr.get("balls", [])
			var target_id := int(dr.get("target_ball_id", 1))
			var target_pk := int(dr.get("target_pocket_id", -1))
			var ref_shot: Dictionary = dr.get("reference_shot", {})
			var sim := _simulate_and_inspect(sb, balls, ref_shot, target_id)
			var shot_ok: bool = (
				str(sim.get("error", "")) == ""
				and bool(sim.get("potted_target", false))
				and (not bool(sim.get("scratched", true)))
				and (target_pk < 0 or int(sim.get("target_pocket", -1)) == target_pk)
			)
			_assert_true(
				shot_ok,
				"SimBridge [%s] %s: target b%d potted in pk%d (actual=%d), scratch=%s" % [
					tid, nid, target_id, target_pk, int(sim.get("target_pocket", -1)), str(sim.get("scratched", true))
				]
			)

			# Drill-specific physical authenticity checks:
			if nid == "rail_draw_stop":
				# Confirm follow without draw actually scratches in middle pocket 1!
				var follow_shot := ref_shot.duplicate(true)
				follow_shot["tip_y"] = 0.35
				var sim_fol := _simulate_and_inspect(sb, balls, follow_shot, target_id)
				_assert_true(
					bool(sim_fol.get("scratched", false)) and int(sim_fol.get("scratch_pocket", -1)) == 1,
					"SimBridge [%s] rail_draw_stop authenticity: follow scratches in middle pk1 (actual=%d)" % [
						tid, int(sim_fol.get("scratch_pocket", -1))
					]
				)
			elif nid == "k_ball_cluster":
				# Confirm cue ball hits >=1 cushion and breaks apart cluster (b2/b3 moves > 0.15m)
				var init_b3 := Vector2.ZERO
				for b_v in balls:
					var bd: Dictionary = b_v
					if int(bd["id"]) == 3:
						var p3: Array = bd["pos"]
						init_b3 = Vector2(float(p3[0]), float(p3[2]))
				var fin_balls: Dictionary = sim.get("final_balls", {})
				var end_b3: Vector2 = fin_balls[3]["pos"] if fin_balls.has(3) else init_b3
				var disp_b3 := init_b3.distance_to(end_b3)
				_assert_true(
					int(sim.get("cue_cushions", 0)) >= 1 and disp_b3 >= 0.15,
					"SimBridge [%s] k_ball_cluster authenticity: cue_cushions=%d, cluster b3 displacement=%.2fm" % [
						tid, int(sim.get("cue_cushions", 0)), disp_b3
					]
				)
			elif nid == "middle_bank":
				# Confirm target ball genuinely banks off >=1 cushion into top-middle pocket 1
				_assert_true(
					int(sim.get("target_cushions", 0)) >= 1 and int(sim.get("target_pocket", -1)) == 1,
					"SimBridge [%s] middle_bank authenticity: target_cushions=%d -> middle pk1" % [
						tid, int(sim.get("target_cushions", 0))
					]
				)
			elif nid == "nap_speed_control":
				# Confirm black 8 stays stationary (unpocketed) and record cue ball final pos to compare nap delta
				var fin_balls: Dictionary = sim.get("final_balls", {})
				var b8_safe: bool = fin_balls.has(8) and str(fin_balls[8]["state"]) == "stationary"
				_assert_true(
					b8_safe,
					"SimBridge [%s] nap_speed_control authenticity: black 8 stays safe on table" % tid
				)
				if fin_balls.has(0):
					nap_cue_end[tid] = fin_balls[0]["pos"]

	# Confirm real directional-nap distance difference between xingpai_pro (isotropic) and vintage_nap (mu_nap=0.0015)
	if nap_cue_end.has("xingpai_pro") and nap_cue_end.has("vintage_nap"):
		var nap_delta: float = (nap_cue_end["xingpai_pro"] as Vector2).distance_to(nap_cue_end["vintage_nap"] as Vector2)
		_assert_true(
			nap_delta >= 0.10,
			"SimBridge nap_speed_control exhibits genuine nap speed delta between 85mm & 81mm (delta=%.3fm)" % nap_delta
		)

	# Restore standard physics profile
	sb.apply_physics_profile(MatchPhysicsProfile.build_standard(base_spec, base_cfg))

	# ------------------------------------------------------------------
	# 5. BilliardGlossary (21 -> 36 entries) completeness & uniqueness checks
	# ------------------------------------------------------------------
	var entries := BilliardGlossary.get_all_entries()
	_assert_true(
		entries.size() >= 36,
		"BilliardGlossary expanded to >= 36 entries (got %d)" % entries.size()
	)

	var orig_21_ids: Array[String] = [
		"stop_shot", "follow_shot", "draw_shot", "scratch_foul",
		"cut_shot", "ghost_ball", "thin_thick", "arc_pocket", "side_pocket",
		"cit_throw", "running_english", "check_english", "deflection_squirt",
		"sit_throw", "frozen_rail", "swerve_curve",
		"bank_shot", "combo_shot", "masse_shot", "position_play", "run_out",
	]
	var seen_ids := {}
	var dup_ids: Array[String] = []
	var invalid_fields: Array[String] = []
	var valid_cats := BilliardGlossary.CATEGORY_ORDER
	var gloss_strings: Array[String] = []

	for e in entries:
		var eid := str(e.get("id", "")).strip_edges()
		if eid.is_empty():
			invalid_fields.append("empty_id")
		elif seen_ids.has(eid):
			dup_ids.append(eid)
		else:
			seen_ids[eid] = true
		var cat := str(e.get("category", ""))
		if not valid_cats.has(cat):
			invalid_fields.append("%s:bad_cat(%s)" % [eid, cat])
		for req_k in ["short_title", "title", "slang", "plain_meaning", "physics_deep_dive", "real_table_tip"]:
			var val := str(e.get(req_k, "")).strip_edges()
			if val.is_empty():
				invalid_fields.append("%s:empty_%s" % [eid, req_k])
			else:
				gloss_strings.append(val)

	var orig_21_ok := true
	for oid in orig_21_ids:
		if not seen_ids.has(oid):
			orig_21_ok = false
			break

	_assert_true(dup_ids.is_empty(), "BilliardGlossary IDs are 100%% unique (dups=%s)" % str(dup_ids))
	_assert_true(orig_21_ok, "BilliardGlossary preserves all 21 original entry IDs")
	_assert_true(invalid_fields.is_empty(), "All %d BilliardGlossary entries have valid categories & non-empty fields (%s)" % [entries.size(), str(invalid_fields)])

	# ------------------------------------------------------------------
	# 6. Zero-Tofu & Zero-Emoji audit via UiFont.find_missing_chars == 0
	# ------------------------------------------------------------------
	var all_ui_strings: Array[String] = []
	all_ui_strings.append_array(WeaknessDrillCatalog.get_all_ui_strings())
	all_ui_strings.append_array(gloss_strings)

	var missing_ui := 0
	var emoji_ui := 0
	var missing_samples: Array[String] = []
	for s in all_ui_strings:
		for cp in UiFont.find_missing_chars(s):
			missing_ui += 1
			if missing_samples.size() < 8:
				missing_samples.append("U+%04X('%s')" % [cp, char(cp)])
		emoji_ui += _count_disallowed_emojis(s)

	var missing_files := 0
	var emoji_files := 0
	for fp in [
		"res://scripts/rules/weakness_drill_catalog.gd",
		"res://scripts/rules/billiard_glossary.gd",
	]:
		var ftxt := FileAccess.get_file_as_string(fp)
		for cp in UiFont.find_missing_chars(ftxt):
			missing_files += 1
			if missing_samples.size() < 12:
				missing_samples.append("file:U+%04X('%s')" % [cp, char(cp)])
		emoji_files += _count_disallowed_emojis(ftxt)

	_assert_true(
		missing_ui == 0 and missing_files == 0 and emoji_ui == 0 and emoji_files == 0,
		"Zero-Tofu & Zero-Emoji audit passed (missing_ui=%d, missing_files=%d, emoji=%d/%d, samples=%s)" % [
			missing_ui, missing_files, emoji_ui, emoji_files, str(missing_samples)
		]
	)

	_finish()


func _finish() -> void:
	print("=== WT13 Summary: %d passed, %d failure(s) ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)
