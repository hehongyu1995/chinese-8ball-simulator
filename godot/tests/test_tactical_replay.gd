extends SceneTree

## Standalone verification suite for Track 7 (WT11):
## - ShotAnalysis.build_tactical_comparison (dual-track comparison, zero preview pollution, grades & Chinese advice)
## - SandTableOverlay neon dual-track 3D rendering (Scheme B #1CE8FF vs #D9FF3F, y=ball_r*0.25, zero shadows, cleanup)
## - ReplayController independent user speed scale, pause/single-frame step & silent seek_normalized
## - Zero-Tofu & Zero-Emoji compliance across all new strings and scripts

var _failures: int = 0
var _passes: int = 0
var _collected_advice: Array[String] = []


func _init() -> void:
	call_deferred("_run_all")


func _assert_true(cond: bool, msg: String) -> void:
	if cond:
		_passes += 1
		print("[PASS] ", msg)
	else:
		_failures += 1
		push_error("[FAIL] " + msg)
		print("[FAIL] ", msg)


func _run_all() -> void:
	print("=== Tactical Dual-Track & Frame-Stepped Replay Test Suite ===")

	var sb := SimBridge.new()
	_assert_true(sb.initialize(), "SimBridge initializes C++20 physics engine")
	var geom := sb.get_table_geometry()
	var r := float(geom.get("ball_radius", 0.028575))

	_test_shot_analysis_tactical_comparison(sb, geom, r)
	_test_sand_table_neon_dual_track(sb, geom, r)
	_test_replay_controller_speed_step_seek(sb, r)
	_test_zero_tofu_and_zero_emoji()

	await process_frame
	print("=== Tactical Replay Summary: %d passed, %d failure(s) ===" % [_passes, _failures])
	quit(0 if _failures == 0 else 1)


func _make_ball(bid: int, x: float, r: float, z: float) -> Dictionary:
	return {
		"id": bid,
		"pos": [x, r, z],
		"vel": [0.0, 0.0, 0.0],
		"omega": [0.0, 0.0, 0.0],
		"quat": [0.0, 0.0, 0.0, 1.0],
		"state": "stationary",
	}


func _find_pocket_center(geom: Dictionary, pocket_id: int) -> Vector2:
	for p_var in geom.get("pockets", []):
		if p_var is Dictionary:
			var pk := p_var as Dictionary
			if int(pk.get("id", -1)) == pocket_id:
				var c: Array = pk.get("center", [0.0, 0.0])
				if c.size() >= 2:
					return Vector2(float(c[0]), float(c[1]))
	return Vector2(1.27, -0.635)


func _ideal_cut_yaw(cue_xz: Vector2, obj_xz: Vector2, pocket_xz: Vector2, r: float) -> float:
	var want_dir := (pocket_xz - obj_xz).normalized()
	var ghost := obj_xz - want_dir * (2.0 * r)
	var to_ghost := ghost - cue_xz
	return atan2(to_ghost.y, to_ghost.x)


func _test_shot_analysis_tactical_comparison(sb: SimBridge, geom: Dictionary, r: float) -> void:
	print("--- 1. ShotAnalysis.build_tactical_comparison & Preview Isolation ---")

	# Calibrated top-right corner pocket throat aim point (matches Chinese 8-ball rounded jaw).
	var hx := float(geom.get("length", 2.540)) * 0.5
	var hz := float(geom.get("width", 1.270)) * 0.5
	var corner_pk := Vector2(hx + 0.006, -(hz + 0.006))

	# Textbook ~36-deg cut shot into top-right corner pocket + a rail ball near post-contact path.
	var cue_xz := Vector2(-0.25, -0.30)
	var obj_xz := Vector2(0.55, -0.22)
	var pre_state := {
		"balls": [
			_make_ball(0, cue_xz.x, r, cue_xz.y),
			_make_ball(1, obj_xz.x, r, obj_xz.y),
			_make_ball(2, 0.30, r, 0.45),
		]
	}

	var geo_yaw := _ideal_cut_yaw(cue_xz, obj_xz, corner_pk, r)
	var to_obj_yaw := atan2(obj_xz.y - cue_xz.y, obj_xz.x - cue_xz.x)
	# Shift toward object center = thicker hit; shift away = thinner hit.
	var toward_thick_sign := 1.0 if wrapf(to_obj_yaw - geo_yaw + PI, 0.0, TAU) - PI >= 0.0 else -1.0

	# 1a. Realistic thick miss (~0.55 deg cue_yaw too thick -> ~9 deg off pocket).
	var thick_yaw := geo_yaw + deg_to_rad(0.55 * toward_thick_sign)
	var thick_input := {"cue_ball_id": 0, "aim_yaw": thick_yaw, "speed": 2.8, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 2.0}
	var thick_sum := sb.simulate_shot(pre_state, thick_input)
	var thick_rec := ShotAnalysis.build_record(pre_state, thick_input, thick_input, thick_sum, sb, geom)

	# Snapshot last_shot before build_tactical_comparison to prove zero C++ last_shot_ mutation.
	var sample_before := sb.sample_last_shot(0.25)
	sb.reset_preview_counts()
	var thick_cmp := ShotAnalysis.build_tactical_comparison(thick_rec, sb, geom)
	var sample_after := sb.sample_last_shot(0.25)
	_collected_advice.append(str(thick_cmp.get("advice", "")))

	var thick_actual: PackedVector3Array = thick_cmp.get("actual_pts", PackedVector3Array())
	var thick_ideal: PackedVector3Array = thick_cmp.get("ideal_pts", PackedVector3Array())
	var thick_target_pos: Vector3 = thick_cmp.get("target_pos", Vector3.ZERO)
	var thick_diverge := false
	if thick_actual.size() >= 2 and thick_ideal.size() >= 2:
		thick_diverge = thick_actual[thick_actual.size() - 1].distance_to(thick_ideal[thick_ideal.size() - 1]) > 0.04

	_assert_true(
		bool(thick_cmp.get("valid", false))
		and bool(thick_cmp.get("ideal_verified", false))
		and not bool(thick_rec.get("target_pocketed", true))
		and thick_actual.size() >= 2
		and thick_ideal.size() >= 2
		and thick_diverge
		and is_finite(thick_target_pos.x) and is_finite(thick_target_pos.z)
		and str(thick_cmp.get("thickness_bias", "")) == "thick"
		and ShotAnalysis.VALID_EXECUTION_GRADES.has(str(thick_cmp.get("execution_grade", "")))
		and str(thick_cmp.get("execution_grade", "")) in ["B", "C"]
		and not str(thick_cmp.get("advice", "")).is_empty(),
		"1a Thick miss tactical comparison verified (bias=%s, delta=%.2f deg, grade=%s, advice=%s)" % [
			str(thick_cmp.get("thickness_bias", "")),
			float(thick_cmp.get("aim_delta_deg", 0.0)),
			str(thick_cmp.get("execution_grade", "")),
			str(thick_cmp.get("advice", "")),
		]
	)
	_assert_true(
		sb.realtime_aim_preview_count == 0
		and sb.analysis_preview_count > 0
		and JSON.stringify(sample_before) == JSON.stringify(sample_after),
		"1b build_tactical_comparison zero-pollution (rt=%d, an=%d, last_shot_preserved=%s)" % [
			sb.realtime_aim_preview_count,
			sb.analysis_preview_count,
			str(JSON.stringify(sample_before) == JSON.stringify(sample_after)),
		]
	)

	# 1c. Realistic thin miss (~0.55 deg cue_yaw too thin -> still contacts ball #1, misses thin).
	var thin_yaw := geo_yaw - deg_to_rad(0.55 * toward_thick_sign)
	var thin_input := {"cue_ball_id": 0, "aim_yaw": thin_yaw, "speed": 2.8, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 2.0}
	var thin_sum := sb.simulate_shot(pre_state, thin_input)
	var thin_rec := ShotAnalysis.build_record(pre_state, thin_input, thin_input, thin_sum, sb, geom)
	sb.reset_preview_counts()
	var thin_cmp := ShotAnalysis.build_tactical_comparison(thin_rec, sb, geom)
	_collected_advice.append(str(thin_cmp.get("advice", "")))
	_assert_true(
		bool(thin_cmp.get("valid", false))
		and bool(thin_cmp.get("ideal_verified", false))
		and str(thin_cmp.get("thickness_bias", "")) == "thin"
		and sb.realtime_aim_preview_count == 0
		and str(thin_cmp.get("advice", "")).contains("偏薄"),
		"1c Thin miss detects thin bias & Chinese advice (bias=%s, rt=%d, advice=%s)" % [
			str(thin_cmp.get("thickness_bias", "")),
			sb.realtime_aim_preview_count,
			str(thin_cmp.get("advice", "")),
		]
	)

	# 1d. Clean controlled pot vs blasted overpowered pot (positioning comparison).
	var ideal_input_from_solver: Dictionary = thick_cmp.get("ideal_input", {})
	var clean_pot_input := ideal_input_from_solver.duplicate(true)
	var clean_sum := sb.simulate_shot(pre_state, clean_pot_input)
	var clean_rec := ShotAnalysis.build_record(pre_state, clean_pot_input, clean_pot_input, clean_sum, sb, geom)
	sb.reset_preview_counts()
	var clean_cmp := ShotAnalysis.build_tactical_comparison(clean_rec, sb, geom)
	_collected_advice.append(str(clean_cmp.get("advice", "")))

	var blast_input := clean_pot_input.duplicate(true)
	blast_input["speed"] = 5.4
	blast_input["tip_y"] = 0.45
	var blast_sum := sb.simulate_shot(pre_state, blast_input)
	var blast_rec := ShotAnalysis.build_record(pre_state, blast_input, blast_input, blast_sum, sb, geom)
	sb.reset_preview_counts()
	var blast_cmp := ShotAnalysis.build_tactical_comparison(blast_rec, sb, geom)
	_collected_advice.append(str(blast_cmp.get("advice", "")))

	_assert_true(
		bool(clean_rec.get("target_pocketed", false))
		and str(clean_cmp.get("comparison_focus", "")) == "position"
		and str(clean_cmp.get("execution_grade", "")) in ["S", "A"]
		and int(clean_cmp.get("execution_score", 0)) >= 78
		and sb.realtime_aim_preview_count == 0,
		"1d Clean controlled pot scores %s (%d) with position focus (advice=%s)" % [
			str(clean_cmp.get("execution_grade", "")),
			int(clean_cmp.get("execution_score", 0)),
			str(clean_cmp.get("advice", "")),
		]
	)
	_assert_true(
		bool(blast_cmp.get("valid", false))
		and float(blast_cmp.get("speed_delta", 0.0)) > 1.0
		and int(blast_cmp.get("execution_score", 100)) <= int(clean_cmp.get("execution_score", 0))
		and str(blast_cmp.get("advice", "")).contains("速度偏大")
		and sb.realtime_aim_preview_count == 0,
		"1e Overpowered shot flags excess speed (speed_delta=%.2f, grade=%s, advice=%s)" % [
			float(blast_cmp.get("speed_delta", 0.0)),
			str(blast_cmp.get("execution_grade", "")),
			str(blast_cmp.get("advice", "")),
		]
	)

	# 1f. Miscue, scratch, empty record, and null-bridge graceful fallbacks.
	var miscue_rec := thick_rec.duplicate(true)
	miscue_rec["miscued"] = true
	miscue_rec["grip_factor"] = 0.42
	var miscue_cmp := ShotAnalysis.build_tactical_comparison(miscue_rec, sb, geom)
	_collected_advice.append(str(miscue_cmp.get("advice", "")))

	var scratch_rec := thick_rec.duplicate(true)
	scratch_rec["scratched"] = true
	scratch_rec["target_pocketed"] = false
	var scratch_cmp := ShotAnalysis.build_tactical_comparison(scratch_rec, sb, geom)
	_collected_advice.append(str(scratch_cmp.get("advice", "")))

	var empty_cmp := ShotAnalysis.build_tactical_comparison({}, sb, geom)
	var null_bridge_cmp := ShotAnalysis.build_tactical_comparison(thick_rec, null, geom)
	_collected_advice.append(str(empty_cmp.get("advice", "")))
	_collected_advice.append(str(null_bridge_cmp.get("advice", "")))

	_assert_true(
		str(miscue_cmp.get("execution_grade", "")) == "C"
		and str(miscue_cmp.get("advice", "")).contains("滑杆")
		and str(scratch_cmp.get("execution_grade", "")) == "C"
		and str(scratch_cmp.get("comparison_focus", "")) == "scratch"
		and not bool(empty_cmp.get("valid", true))
		and bool(null_bridge_cmp.get("valid", false))
		and (null_bridge_cmp.get("actual_pts", PackedVector3Array()) as PackedVector3Array).size() >= 2
		and (null_bridge_cmp.get("ideal_pts", PackedVector3Array()) as PackedVector3Array).size() >= 2,
		"1f Miscue, scratch, empty record & null-bridge fallbacks verified cleanly"
	)

	# 1g. Legacy build_record + verify_correction_hint compatibility & zero realtime_aim count.
	sb.reset_preview_counts()
	var legacy_hint := ShotAnalysis.verify_correction_hint(sb, thick_rec)
	_assert_true(
		sb.realtime_aim_preview_count == 0
		and thick_rec.has("exec_yaw_deg")
		and thick_rec.has("squirt_valid")
		and thick_rec.has("contact_throw_valid"),
		"1g Legacy ShotAnalysis.build_record & verify_correction_hint preserved (rt=%d, hint='%s')" % [
			sb.realtime_aim_preview_count,
			legacy_hint,
		]
	)


func _test_sand_table_neon_dual_track(_sb: SimBridge, geom: Dictionary, r: float) -> void:
	print("--- 2. SandTableOverlay Scheme B Neon Dual-Track 3D Rendering ---")

	var host := Node3D.new()
	root.add_child(host)
	var cam := Camera3D.new()
	host.add_child(cam)
	cam.look_at_from_position(Vector3(0.0, 2.2, 1.4), Vector3.ZERO, Vector3.UP)

	var overlay := SandTableOverlay.new()
	host.add_child(overlay)
	overlay.setup(r, geom.get("pockets", []), cam)

	# 2a. Existing briefing overlay behavior untouched.
	var brief_state := {
		"balls": [
			_make_ball(0, -0.5, r, 0.0),
			_make_ball(1, 0.25, r, -0.15),
		]
	}
	overlay.configure_stage({
		"state": brief_state,
		"target_ball_ids": [1],
		"pocket_ids": [0],
		"target_zone": {"enabled": true, "pos": Vector2(0.0, 0.2), "outer_radius": 0.22, "bullseye_radius": 0.10},
	}, true)
	_assert_true(
		overlay.is_briefing_active()
		and overlay.get_callout_count() >= 3
		and overlay.is_zone_visible()
		and not overlay.is_tactical_comparison_visible(),
		"2a Existing SandTableOverlay briefing rings, zone & callout pills preserved (callouts=%d)" % overlay.get_callout_count()
	)

	# 2b. Show Scheme B neon dual-track lines (#1CE8FF actual solid vs #D9FF3F ideal dashed + stop ring).
	var actual_pts := PackedVector3Array([
		Vector3(-0.40, r, 0.05),
		Vector3(0.20, r, -0.12),
		Vector3(0.95, r, -0.25),
	])
	var ideal_pts := PackedVector3Array([
		Vector3(-0.40, r, 0.05),
		Vector3(0.22, r, -0.15),
		Vector3(1.22, r, -0.60),
	])
	var stop_pos := Vector3(0.18, r, 0.16)
	overlay.show_tactical_comparison(actual_pts, ideal_pts, stop_pos)

	var actual_inst := overlay.get_node_or_null("TacticalActualTrack") as MeshInstance3D
	var ideal_inst := overlay.get_node_or_null("TacticalIdealTrack") as MeshInstance3D
	var ring_inst := overlay.get_node_or_null("TacticalTargetMarker") as MeshInstance3D

	var meshes_present := (actual_inst != null and ideal_inst != null and ring_inst != null)
	var meshes_visible := meshes_present and actual_inst.visible and ideal_inst.visible and ring_inst.visible
	var surfaces_built := (
		meshes_present
		and (actual_inst.mesh as ImmediateMesh).get_surface_count() == 1
		and (ideal_inst.mesh as ImmediateMesh).get_surface_count() == 1
		and (ring_inst.mesh as ImmediateMesh).get_surface_count() == 1
	)

	var expected_y := r * 0.25
	var y_ok := false
	if surfaces_built:
		var a_y := actual_inst.mesh.get_aabb().position.y
		var i_y := ideal_inst.mesh.get_aabb().position.y
		var r_y := ring_inst.mesh.get_aabb().position.y
		y_ok = (
			absf(a_y - expected_y) < 1e-4
			and absf(i_y - expected_y) < 1e-4
			and absf(r_y - expected_y) < 1e-4
		)

	var shader_ok := false
	if meshes_present:
		var a_mat := actual_inst.material_override as ShaderMaterial
		var i_mat := ideal_inst.material_override as ShaderMaterial
		shader_ok = (
			a_mat != null
			and i_mat != null
			and is_equal_approx(float(a_mat.get_shader_parameter("dash_period")), 0.0)
			and float(i_mat.get_shader_parameter("dash_period")) > 0.01
		)

	# Full subtree audit: ZERO shadow casters, ZERO GPUParticles3D, ZERO Light3D.
	var shadow_casters := 0
	var gpu_particles := 0
	var extra_lights := 0
	var stack: Array[Node] = [overlay]
	while not stack.is_empty():
		var cur: Node = stack.pop_back()
		if cur is GeometryInstance3D:
			if (cur as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_casters += 1
		if cur is GPUParticles3D:
			gpu_particles += 1
		if cur is Light3D:
			extra_lights += 1
		for ch in cur.get_children():
			stack.append(ch)

	var colors_exact := (
		SandTableOverlay.COL_TACTICAL_ACTUAL.to_html(false).to_upper() == "1CE8FF"
		and SandTableOverlay.COL_TACTICAL_IDEAL.to_html(false).to_upper() == "D9FF3F"
	)

	_assert_true(
		overlay.is_tactical_comparison_visible()
		and meshes_visible
		and surfaces_built
		and y_ok
		and shader_ok
		and colors_exact,
		"2b Neon dual-track 3D lines & target stop ring rendered at y=ball_r*0.25 (actual=#%s solid, ideal=#%s dashed)" % [
			SandTableOverlay.COL_TACTICAL_ACTUAL.to_html(false).to_upper(),
			SandTableOverlay.COL_TACTICAL_IDEAL.to_html(false).to_upper(),
		]
	)
	_assert_true(
		shadow_casters == 0 and gpu_particles == 0 and extra_lights == 0,
		"2c SandTableOverlay zero shadow casters (%d), zero GPUParticles3D (%d), zero lights (%d)" % [
			shadow_casters, gpu_particles, extra_lights
		]
	)

	# 2d. clear_tactical_comparison() leaves zero residual surfaces.
	overlay.clear_tactical_comparison()
	var cleared_ok := (
		not overlay.is_tactical_comparison_visible()
		and not actual_inst.visible
		and not ideal_inst.visible
		and not ring_inst.visible
		and (actual_inst.mesh as ImmediateMesh).get_surface_count() == 0
		and (ideal_inst.mesh as ImmediateMesh).get_surface_count() == 0
		and (ring_inst.mesh as ImmediateMesh).get_surface_count() == 0
	)
	_assert_true(cleared_ok, "2d clear_tactical_comparison() hides and clears all 3 tactical surfaces with zero residue")

	# 2e. clear() clears both briefing and tactical comparison cleanly.
	overlay.show_tactical_comparison(actual_pts, ideal_pts, stop_pos)
	overlay.clear()
	_assert_true(
		not overlay.is_tactical_comparison_visible()
		and not overlay.is_briefing_active()
		and (actual_inst.mesh as ImmediateMesh).get_surface_count() == 0
		and (ideal_inst.mesh as ImmediateMesh).get_surface_count() == 0
		and (ring_inst.mesh as ImmediateMesh).get_surface_count() == 0,
		"2e clear() resets briefing + tactical comparison with zero residue"
	)

	# 2f. Empty input does not crash or activate visibility; removing from tree auto-clears.
	overlay.show_tactical_comparison(PackedVector3Array(), PackedVector3Array(), Vector3.ZERO)
	var empty_hidden := not overlay.is_tactical_comparison_visible()
	overlay.show_tactical_comparison(actual_pts, ideal_pts, stop_pos)
	host.remove_child(overlay)
	var exit_cleared := (
		not overlay.is_tactical_comparison_visible()
		and (actual_inst.mesh as ImmediateMesh).get_surface_count() == 0
	)
	overlay.free()
	root.remove_child(host)
	host.free()
	_assert_true(
		empty_hidden and exit_cleared,
		"2f Empty input stays hidden & _exit_tree() auto-clears tactical overlay"
	)


func _test_replay_controller_speed_step_seek(sb: SimBridge, r: float) -> void:
	print("--- 3. ReplayController Speed Scale, Pause/Single-Frame Step & Seek ---")

	# 3a. Independent user_speed_scale (0.25x / 0.5x / 1.0x / 1.5x) x dramatic_scale + 3-clock boundary.
	var rc := ReplayController.new()
	var preset_ok := true
	for sp in [0.25, 0.5, 1.0, 1.5]:
		rc.set_user_speed_scale(sp)
		if not is_equal_approx(rc.get_user_speed_scale(), sp) or not is_equal_approx(rc.get_speed(), sp):
			preset_ok = false
	rc.set_user_speed_scale(-5.0)
	var clamp_lo := is_equal_approx(rc.get_user_speed_scale(), ReplayController.MIN_USER_SPEED_SCALE)
	rc.set_user_speed_scale(99.0)
	var clamp_hi := is_equal_approx(rc.get_user_speed_scale(), ReplayController.MAX_USER_SPEED_SCALE)
	rc.set_user_speed_scale(NAN)
	var nan_safe := is_equal_approx(rc.get_user_speed_scale(), 1.0)
	_assert_true(
		preset_ok and clamp_lo and clamp_hi and nan_safe,
		"3a ReplayController supports 0.25x/0.5x/1.0x/1.5x user speed scales & safe clamping"
	)

	rc.start({"duration": 4.0, "events": []}, true)
	rc.set_user_speed_scale(0.25)
	rc.set_dramatic_scale(0.50)
	var eff_0125 := is_equal_approx(rc.get_effective_speed(), 0.125)
	rc.advance(0.80)
	var clk_025 := (
		is_equal_approx(rc.physics_time, 0.10)
		and is_equal_approx(rc.playback_time, 0.80)
		and is_equal_approx(rc.match_logic_time, 0.80)
	)
	rc.set_user_speed_scale(0.50)
	rc.set_dramatic_scale(1.0)
	rc.advance(0.60)
	var clk_050 := (
		is_equal_approx(rc.physics_time, 0.40)
		and is_equal_approx(rc.playback_time, 1.40)
		and is_equal_approx(rc.match_logic_time, 1.40)
	)
	rc.set_user_speed_scale(1.50)
	rc.advance(0.40)
	var clk_150 := (
		is_equal_approx(rc.physics_time, 1.00)
		and is_equal_approx(rc.playback_time, 1.80)
		and is_equal_approx(rc.match_logic_time, 1.80)
	)
	_assert_true(
		eff_0125 and clk_025 and clk_050 and clk_150,
		"3b User speed x dramatic slow-mo preserves 3-clock separation (phys=%.2f, play=%.2f, match=%.2f)" % [
			rc.physics_time, rc.playback_time, rc.match_logic_time
		]
	)

	# 3c. Pause + step_single_frame with real C++20 SimBridge snapshots & exact event delivery (0 missed, 0 dup).
	var step_state := {
		"balls": [
			_make_ball(0, -0.60, r, 0.0),
			_make_ball(1, 0.20, r, 0.0),
		]
	}
	var step_shot := {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 2.8, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 2.0}
	var sim_sum := sb.simulate_shot(step_state, step_shot)
	var rc_step := ReplayController.new()
	var fired_events: Array[Dictionary] = []
	var fin_counter := {"n": 0}
	rc_step.event_triggered.connect(func(ev: Dictionary) -> void: fired_events.append(ev.duplicate(true)))
	rc_step.playback_finished.connect(func(_r: bool) -> void: fin_counter["n"] = int(fin_counter["n"]) + 1)

	rc_step.set_sim_bridge(sb)
	rc_step.start({
		"duration": 1.0,
		"events": [
			{"type": "cue_strike", "time": 0.0},
			{"type": "ball_ball", "time": 0.15},
			{"type": "ball_cushion", "time": 0.45},
			{"type": "ball_jaw", "time": 0.72},
			{"type": "ball_pocketed", "time": 0.95},
		]
	}, true)
	# cue_strike at t=0.0 fired once during start().
	var start_ev_count := fired_events.size()
	rc_step.set_paused(true)
	var paused_check := rc_step.is_paused() and is_equal_approx(rc_step.get_effective_speed(), 0.0)
	rc_step.advance(0.25)
	var paused_clk_ok := (
		is_equal_approx(rc_step.physics_time, 0.0)
		and is_equal_approx(rc_step.playback_time, 0.0)
		and is_equal_approx(rc_step.match_logic_time, 0.25)
	)

	var first_snap := rc_step.step_single_frame(1.0 / 60.0)
	var first_cue_x := _extract_ball_x(first_snap.get("balls", []), 0)
	var step_count := 1
	var step_ball_moved := false
	while rc_step.physics_time < rc_step.duration - 1e-6 and step_count < 120:
		var snap := rc_step.step_single_frame(1.0 / 60.0)
		step_count += 1
		var cx := _extract_ball_x(snap.get("balls", []), 0)
		if absf(cx - first_cue_x) > 0.05:
			step_ball_moved = true

	# Extra steps at end must emit ZERO extra events and ZERO playback_finished.
	var ev_at_end := fired_events.size()
	var end_snap := rc_step.step_single_frame(1.0 / 60.0)
	var unique_types: Dictionary = {}
	for ev in fired_events:
		unique_types[str(ev.get("type", ""))] = int(unique_types.get(str(ev.get("type", "")), 0)) + 1
	var exact_once := (
		start_ev_count == 1
		and ev_at_end == 5
		and fired_events.size() == 5
		and unique_types.size() == 5
		and (end_snap.get("triggered_events", []) as Array).is_empty()
		and bool(end_snap.get("reached_end", false))
		and int(fin_counter["n"]) == 0
	)
	_assert_true(
		paused_check
		and paused_clk_ok
		and exact_once
		and step_ball_moved
		and rc_step.playback_time >= 0.99
		and rc_step.match_logic_time >= rc_step.playback_time,
		"3c Paused step_single_frame delivers all 5 events once (0 missed, 0 dup), advances playback_time & samples live ball positions"
	)

	# 3d. seek_normalized across 0.0..1.0 and out-of-range bounds: silent, zero settlement, clocks never rewind.
	var rc_seek := ReplayController.new()
	var seek_spy := {"ev": 0, "fin": 0}
	rc_seek.event_triggered.connect(func(_e: Dictionary) -> void: seek_spy["ev"] = int(seek_spy["ev"]) + 1)
	rc_seek.playback_finished.connect(func(_r: bool) -> void:
		seek_spy["fin"] = int(seek_spy["fin"]) + 1
		rc_seek.skip_to_end(true)
	)
	var real_dur := maxf(float(sim_sum.get("duration", 1.0)), 0.5)
	rc_seek.start({
		"duration": real_dur,
		"events": [
			{"type": "ball_ball", "time": real_dur * 0.25},
			{"type": "ball_cushion", "time": real_dur * 0.60},
			{"type": "ball_pocketed", "time": real_dur * 0.90},
		],
		"final_state": sim_sum.get("final_state", {}),
	}, false, sb)

	rc_seek.advance(0.10)
	var play_t_before := rc_seek.playback_time
	var match_t_before := rc_seek.match_logic_time
	var ev_before_seek := int(seek_spy["ev"])

	var s_end := rc_seek.seek_normalized(1.0)
	var s_over := rc_seek.seek_normalized(1.8)
	var s_mid := rc_seek.seek_normalized(0.25)
	var s_neg := rc_seek.seek_normalized(-0.4)
	var s_nan := rc_seek.seek_normalized(NAN)

	var x_start := _extract_ball_x(s_neg.get("balls", []), 0)
	var x_mid := _extract_ball_x(s_mid.get("balls", []), 0)
	var x_end := _extract_ball_x(s_end.get("balls", []), 0)
	var seek_balls_distinct := (absf(x_end - x_start) > 0.05) or (absf(x_mid - x_start) > 0.05)
	var mid_nearby := (s_mid.get("nearby_events", []) as Array).size() >= 1

	var seek_silent_ok := (
		bool(s_end.get("ok", false))
		and is_equal_approx(float(s_end.get("normalized_time", -1.0)), 1.0)
		and is_equal_approx(float(s_over.get("normalized_time", -1.0)), 1.0)
		and is_equal_approx(float(s_mid.get("normalized_time", -1.0)), 0.25)
		and is_equal_approx(float(s_neg.get("normalized_time", -1.0)), 0.0)
		and is_equal_approx(float(s_nan.get("normalized_time", -1.0)), 0.0)
		and is_equal_approx(rc_seek.playback_time, play_t_before)
		and is_equal_approx(rc_seek.match_logic_time, match_t_before)
		and int(seek_spy["ev"]) == ev_before_seek
		and int(seek_spy["fin"]) == 0
		and seek_balls_distinct
		and mid_nearby
	)
	_assert_true(
		seek_silent_ok,
		"3d seek_normalized(0..1 & bounds) updates snapshot & nearby_events silently without rewinding clocks or triggering settlement"
	)

	# 3e. After seeking back to 0.0, skip_to_end(true) still emits playback_finished EXACTLY ONCE.
	var skipped_cnt := rc_seek.skip_to_end(true)
	var skipped_again := rc_seek.skip_to_end(true)
	_assert_true(
		skipped_cnt == 3
		and skipped_again == 0
		and int(seek_spy["ev"]) == ev_before_seek
		and int(seek_spy["fin"]) == 1,
		"3e skip_to_end(true) after seek silently skips %d remaining events and emits playback_finished once (fin=%d)" % [
			skipped_cnt, int(seek_spy["fin"])
		]
	)


func _extract_ball_x(balls: Array, ball_id: int) -> float:
	for b_var in balls:
		if b_var is Dictionary and int((b_var as Dictionary).get("id", -1)) == ball_id:
			var p: Variant = (b_var as Dictionary).get("pos", null)
			if p is Array and (p as Array).size() >= 3:
				return float((p as Array)[0])
	return NAN


func _count_disallowed_emojis(text: String) -> int:
	var count := 0
	for i in range(text.length()):
		var cp := text.unicode_at(i)
		if (
			(cp >= 0x1F300 and cp <= 0x1FAFF)
			or (cp >= 0x2600 and cp <= 0x27BF and cp != 0x2605 and cp != 0x2606 and cp != 0x2713)
		):
			count += 1
	return count


func _test_zero_tofu_and_zero_emoji() -> void:
	print("--- 4. Zero-Tofu & Zero-Emoji Compliance Audit ---")

	var all_strings: Array[String] = []
	all_strings.append_array(ShotAnalysis.get_tactical_ui_sample_strings())
	all_strings.append_array(_collected_advice)

	var missing_total := 0
	var emoji_total := 0
	var missing_samples: Array[String] = []
	for s in all_strings:
		for cp in UiFont.find_missing_chars(s):
			missing_total += 1
			if missing_samples.size() < 8:
				missing_samples.append("U+%04X" % cp)
		emoji_total += _count_disallowed_emojis(s)

	var scripts_to_audit := [
		"res://scripts/training/shot_analysis.gd",
		"res://scripts/training/sand_table_overlay.gd",
		"res://scripts/training/replay_controller.gd",
	]
	for spath in scripts_to_audit:
		var txt := FileAccess.get_file_as_string(spath)
		emoji_total += _count_disallowed_emojis(txt)
		for cp in UiFont.find_missing_chars(txt):
			missing_total += 1
			if missing_samples.size() < 8:
				missing_samples.append("%s:U+%04X" % [spath.get_file(), cp])

	_assert_true(
		missing_total == 0 and emoji_total == 0,
		"4a Zero-Tofu & Zero-Emoji verified across all tactical strings & 3 scripts (missing=%d, emojis=%d, samples=%s)" % [
			missing_total, emoji_total, str(missing_samples)
		]
	)
