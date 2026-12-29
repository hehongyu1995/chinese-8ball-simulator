extends SceneTree

## Standalone verification test for Track 6 (WT10):
##   - ball_pbr.gdshader & cloth.gdshader uniform compatibility & mobile-safe single-pass compliance
##   - CueVisual high-elevation ghost transparency, high-power micro-tremor (<= 0.6mm), and follow-through damp
##   - BallManager smooth pocket-drop descent/scale exit, quaternion stability, zero material leak & shadow/particle redlines

var _failures: int = 0


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		_failures += 1
	else:
		print("[PASS] " + msg)


func _has_uniform(shader: Shader, uniform_name: String) -> bool:
	for u in shader.get_shader_uniform_list():
		if u is Dictionary and str((u as Dictionary).get("name", "")) == uniform_name:
			return true
	return false


func _count_forbidden_nodes(node: Node, counts: Dictionary) -> void:
	if node is GPUParticles3D:
		counts["gpu_particles"] = int(counts.get("gpu_particles", 0)) + 1
	if node is Light3D:
		counts["lights"] = int(counts.get("lights", 0)) + 1
	for ch in node.get_children():
		_count_forbidden_nodes(ch, counts)


func _init() -> void:
	print("=== Track 6 (WT10) PBR Ball / Cloth / CueVisual / BallManager Self-Test ===")

	# 1. Shader compilation, uniform compatibility & single-pass Vulkan Mobile compliance.
	var ball_shader := load("res://shaders/ball_pbr.gdshader") as Shader
	var cloth_shader := load("res://shaders/cloth.gdshader") as Shader
	_assert_true(ball_shader != null and not ball_shader.code.is_empty(), "ball_pbr.gdshader loads cleanly")
	_assert_true(cloth_shader != null and not cloth_shader.code.is_empty(), "cloth.gdshader loads cleanly")

	if ball_shader != null:
		var ball_req_uniforms := [
			"albedo_tex", "wear_normal_tex", "wear_roughness_tex",
			"wear_uv_offset", "wear_uv_scale", "wear_strength",
			"base_roughness", "base_clearcoat", "base_clearcoat_roughness",
			"hot_level", "rim_sheen_strength", "glaze_depth_strength",
		]
		var missing_ball_u: Array[String] = []
		for u in ball_req_uniforms:
			if not _has_uniform(ball_shader, u):
				missing_ball_u.append(u)
		_assert_true(missing_ball_u.is_empty(), "ball_pbr.gdshader exposes all required + new uniforms (missing=%s)" % str(missing_ball_u))
		var ball_code := ball_shader.code
		_assert_true(
			not ball_code.contains("hint_screen_texture") and not ball_code.contains("hint_depth_texture"),
			"ball_pbr.gdshader is single-pass mobile-safe (no screen/depth backbuffer sampling)"
		)

	if cloth_shader != null:
		var cloth_req_uniforms := [
			"cloth_base", "cloth_edge", "cloth_sheen", "marking_color",
			"half_length", "half_width", "head_spot_x", "foot_spot_x",
			"cloth_normal_tex", "cloth_normal_depth",
			"cloth_pattern_tex", "cloth_pattern_strength",
			"nap_direction", "nap_strength", "edge_vignette_strength",
			"ball_ao_positions", "ball_ao_count", "ball_ao_radius", "contact_ao_enabled",
		]
		var missing_cloth_u: Array[String] = []
		for u in cloth_req_uniforms:
			if not _has_uniform(cloth_shader, u):
				missing_cloth_u.append(u)
		_assert_true(missing_cloth_u.is_empty(), "cloth.gdshader exposes all required + new uniforms (missing=%s)" % str(missing_cloth_u))
		var cloth_code := cloth_shader.code
		_assert_true(
			not cloth_code.contains("hint_screen_texture") and not cloth_code.contains("hint_depth_texture"),
			"cloth.gdshader is single-pass mobile-safe (no screen/depth backbuffer sampling)"
		)

	# Mount test meshes with both ShaderMaterials to ensure runtime binding works cleanly.
	var test_root := Node3D.new()
	test_root.name = "PbrPolishTestRoot"
	root.add_child(test_root)

	var bmat := ShaderMaterial.new()
	bmat.shader = ball_shader
	bmat.set_shader_parameter("hot_level", 2.5)
	bmat.set_shader_parameter("rim_sheen_strength", 0.42)
	bmat.set_shader_parameter("glaze_depth_strength", 0.36)
	var cmat := ShaderMaterial.new()
	cmat.shader = cloth_shader
	cmat.set_shader_parameter("nap_direction", Vector2(1.0, 0.0))
	cmat.set_shader_parameter("nap_strength", 0.44)
	cmat.set_shader_parameter("edge_vignette_strength", 0.46)
	_assert_true(
		is_equal_approx(float(bmat.get_shader_parameter("hot_level")), 2.5)
		and is_equal_approx(float(cmat.get_shader_parameter("nap_strength")), 0.44),
		"ShaderMaterial parameters bind cleanly for ball_pbr and cloth shaders"
	)

	# 2. CueVisual: high-elevation ghost transparency, tension micro-tremor (<= 0.6mm), follow-through damp & NaN safety.
	var cv := CueVisual.new()
	test_root.add_child(cv)
	cv.setup(0.028575)
	var cue_pos := Vector3(-0.635, 0.028575, 0.0)

	# 2a. High-elevation (> 10.5 deg) ghost alpha preservation vs flat opaque.
	cv.update_transform(false, cue_pos, 0.0, 3.0, 0.0, 0.0, 0.10, 0.016)
	cv.update_transform(true, cue_pos, 0.0, 3.0, 0.0, 0.0, 0.10, 0.016)
	var alpha_flat := cv.get_current_cue_alpha()
	cv.update_transform(false, cue_pos, 0.0, 27.0, 0.0, 0.0, 0.10, 0.016)
	cv.update_transform(true, cue_pos, 0.0, 27.0, 0.0, 0.0, 0.10, 0.016)
	var alpha_high := cv.get_current_cue_alpha()
	_assert_true(
		is_equal_approx(alpha_flat, 1.0) and absf(alpha_high - 0.22) <= 0.03,
		"CueVisual preserves high-elev ghost alpha (flat=%.2f, 27deg=%.2f)" % [alpha_flat, alpha_high]
	)

	# 2b. Micro-tremor strictly zero at ratio <= 0.72, active & strictly <= 0.6mm at ratio > 0.72.
	cv.update_transform(true, cue_pos, 0.25, 3.0, 0.0, 0.0, 0.72, 0.016)
	var tremor_at_thresh := cv.get_last_tremor_offset().length()
	_assert_true(
		is_equal_approx(tremor_at_thresh, 0.0),
		"CueVisual micro-tremor is strictly zero at ratio=0.72 (len=%.6fm)" % tremor_at_thresh
	)

	var max_tremor_seen := 0.0
	var min_nonzero_seen := INF
	var tip_nan_count := 0
	for i in range(40):
		cv.update_transform(true, cue_pos, 0.25, 3.0, 0.1, -0.1, 0.96, 0.011)
		var off := cv.get_last_tremor_offset()
		var tip := cv.get_tip_world_pos()
		var back := cv.get_shaft_back_dir()
		if not (is_finite(off.x) and is_finite(off.y) and is_finite(off.z) and is_finite(tip.x) and is_finite(tip.y) and is_finite(tip.z) and is_finite(back.x)):
			tip_nan_count += 1
		var olen := off.length()
		max_tremor_seen = maxf(max_tremor_seen, olen)
		if olen > 1e-6:
			min_nonzero_seen = minf(min_nonzero_seen, olen)
	_assert_true(
		tip_nan_count == 0 and max_tremor_seen > 0.00010 and max_tremor_seen <= 0.00060,
		"CueVisual auto power_ratio=0.96 micro-tremor active, finite & <= 0.6mm (max=%.5fm, nans=%d)" % [max_tremor_seen, tip_nan_count]
	)

	# 2c. Safe set_charge_tension(ratio) API (including NaN / override / clear).
	cv.set_charge_tension(0.95)
	cv.update_transform(true, cue_pos, 0.0, 3.0, 0.0, 0.0, 0.15, 0.017)
	var explicit_t_len := cv.get_last_tremor_offset().length()
	cv.set_charge_tension(0.30)
	cv.update_transform(true, cue_pos, 0.0, 3.0, 0.0, 0.0, 0.95, 0.017)
	var explicit_low_len := cv.get_last_tremor_offset().length()
	cv.set_charge_tension(NAN)
	cv.update_transform(true, cue_pos, 0.0, 3.0, 0.0, 0.0, 0.20, 0.016)
	var after_nan_tip := cv.get_tip_world_pos()
	_assert_true(
		explicit_t_len > 0.00005 and explicit_t_len <= 0.00060
		and is_equal_approx(explicit_low_len, 0.0)
		and is_finite(after_nan_tip.x) and is_finite(after_nan_tip.y) and is_finite(after_nan_tip.z),
		"set_charge_tension() overrides safely, caps <= 0.6mm, and guards NaN (hi=%.5fm, lo=%.5fm)" % [explicit_t_len, explicit_low_len]
	)

	# 2d. Crisp strike acceleration + follow-through damp (strong shot follows deeper than soft shot).
	# Matches main.gd: during PlayPhase.SIMULATING, visible_now=false is passed while CueVisual stays visible until strike completes.
	cv.clear_charge_tension_override()
	cv.trigger_strike(0.06)
	var soft_min_off := INF
	for _s in range(25):
		cv.update_transform(false, cue_pos, 0.0, 3.0, 0.0, 0.0, 0.12, 0.010)
		soft_min_off = minf(soft_min_off, cv.get_strike_offset())
	var soft_done := (not cv.is_striking()) and (not cv.visible)

	cv.trigger_strike(0.305)
	var hard_min_off := INF
	var hard_saw_pos := false
	var hard_saw_neg := false
	var hard_saw_visible_while_striking := false
	var hard_nans := 0
	for _h in range(30):
		var was_striking := cv.is_striking()
		cv.update_transform(false, cue_pos, 0.0, 3.0, 0.0, 0.0, 1.0, 0.010)
		if was_striking and cv.is_striking() and cv.visible:
			hard_saw_visible_while_striking = true
		var so := cv.get_strike_offset()
		if not is_finite(so):
			hard_nans += 1
		if so > 0.01:
			hard_saw_pos = true
		if so < -0.02:
			hard_saw_neg = true
		hard_min_off = minf(hard_min_off, so)
	var hard_done := (not cv.is_striking()) and (not cv.visible)
	_assert_true(
		soft_done and hard_done and hard_saw_visible_while_striking and hard_nans == 0 and hard_saw_pos and hard_saw_neg and hard_min_off < soft_min_off - 0.025,
		"CueVisual strike passes contact with power-scaled follow-through damp & finishes cleanly (soft_min=%.4fm, hard_min=%.4fm)" % [soft_min_off, hard_min_off]
	)

	# Guard CueVisual against bad inputs (NaN delta/yaw/pos).
	cv.update_transform(true, Vector3(NAN, NAN, NAN), NAN, NAN, NAN, NAN, NAN, NAN)
	var safe_tip := cv.get_tip_world_pos()
	_assert_true(
		is_finite(safe_tip.x) and is_finite(safe_tip.y) and is_finite(safe_tip.z),
		"CueVisual remains finite under NaN inputs"
	)

	# 3. BallManager: zero material/node leak on re-setup, rotational stability, pocket-drop exit & redlines.
	var bm := BallManager.new()
	test_root.add_child(bm)
	var pockets := [
		{"center": [1.27, 0.635], "drop_radius": 0.054},
		{"center": [-1.27, -0.635], "drop_radius": 0.054},
	]
	bm.setup(0.028575, pockets)
	# Repeated setup() must remove old nodes synchronously (no @Ball_0@2 duplicates or leaks).
	bm.setup(0.028575, pockets)
	var ball_nodes_ok := (bm.get_child_count() == 17 and bm._materials.size() == 16)
	var shadow_ok := true
	for bid in range(16):
		var bn := bm.get_node_or_null("Ball_%d" % bid) as MeshInstance3D
		if bn == null or bn.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			shadow_ok = false
	var arrow_ok := (
		bm._spin_shaft != null and bm._spin_shaft.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		and bm._spin_head != null and bm._spin_head.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	_assert_true(
		ball_nodes_ok and shadow_ok and arrow_ok,
		"BallManager re-setup leaves zero leaks (children=%d, mats=%d) and respects shadow rules" % [bm.get_child_count(), bm._materials.size()]
	)

	# 3b. Quaternion hemisphere continuity & NaN sanitization.
	var q_pos := Quaternion(0.15, 0.35, -0.20, 0.90).normalized()
	var q_neg := -q_pos
	bm.apply_state({"balls": [
		{"id": 0, "pos": [0.0, 0.028575, 0.0], "vel": [1.0, 0.0, 0.0], "omega": [0.0, 0.0, -35.0], "quat": [q_pos.x, q_pos.y, q_pos.z, q_pos.w], "state": "rolling"},
	]}, false, false, 0.016)
	var b0_node := bm.get_node("Ball_0") as MeshInstance3D
	var q1 := b0_node.quaternion
	bm.apply_state({"balls": [
		{"id": 0, "pos": [0.02, 0.028575, 0.0], "vel": [1.0, 0.0, 0.0], "omega": [0.0, 0.0, -35.0], "quat": [q_neg.x, q_neg.y, q_neg.z, q_neg.w], "state": "rolling"},
	]}, false, false, 0.016)
	var q2 := b0_node.quaternion
	var hemi_ok := q1.dot(q2) > 0.999
	bm.apply_state({"balls": [
		{"id": 0, "pos": [NAN, 0.028575, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 0.0], "state": "stationary"},
	]}, false, false, 0.016)
	var nan_guard_ok := is_finite(b0_node.position.x) and is_equal_approx(b0_node.quaternion.length(), 1.0)
	_assert_true(
		hemi_ok and nan_guard_ok,
		"BallManager keeps quaternion hemisphere continuity (dot=%.4f) & sanitizes NaN/zero quats" % q1.dot(q2)
	)

	# 3c. Smooth pocket-drop descent + deep-well scale exit + clean scale restore.
	bm.apply_state({"balls": [
		{"id": 1, "pos": [1.24, 0.028575, 0.61], "vel": [1.2, 0.0, 0.9], "omega": [12.0, 4.0, -18.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "rolling"},
	]}, false, true, 0.016)
	var b1_node := bm.get_node("Ball_1") as MeshInstance3D
	var saw_deep_shrink := false
	var min_y_seen := 1.0
	var min_scale_seen := 1.0
	var drop_quat_ok := true
	for _d in range(18):
		bm.apply_state({"balls": [
			{"id": 1, "pos": [1.27, 0.028575, 0.635], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "pocketed"},
		]}, false, true, 0.02)
		if b1_node.visible:
			min_y_seen = minf(min_y_seen, b1_node.position.y)
			min_scale_seen = minf(min_scale_seen, b1_node.scale.x)
			if b1_node.position.y < -0.055 and b1_node.scale.x < 0.95:
				saw_deep_shrink = true
			if not is_equal_approx(b1_node.quaternion.length(), 1.0):
				drop_quat_ok = false
	var hidden_and_reset := (not b1_node.visible) and b1_node.scale.is_equal_approx(Vector3.ONE)
	_assert_true(
		saw_deep_shrink and min_y_seen < -0.10 and min_scale_seen >= 0.50 and min_scale_seen < 0.95 and drop_quat_ok and hidden_and_reset,
		"BallManager pocket drop smoothly descends (min_y=%.3fm), scales out deep in pocket (min_s=%.2f), keeps unit quat & resets scale cleanly" % [min_y_seen, min_scale_seen]
	)

	# 3d. Hot-level smooth ramp + instant reset preserves Ball_0 shader uniform.
	bm.set_cue_hot_level(3.0, false)
	for _hp in range(20):
		bm._process(0.05)
	var hot_ramped := float((bm._materials[0] as ShaderMaterial).get_shader_parameter("hot_level"))
	bm.set_cue_hot_level(0.0, true)
	var hot_reset := float((bm._materials[0] as ShaderMaterial).get_shader_parameter("hot_level"))
	_assert_true(
		hot_ramped > 2.85 and is_equal_approx(hot_reset, 0.0),
		"BallManager hot_level smoothly ramps to Tier 3 (%.2f) and resets cleanly (%.2f)" % [hot_ramped, hot_reset]
	)

	# 4. Performance redlines: zero GPUParticles3D and zero Light3D added under CueVisual or BallManager.
	var perf_counts := {"gpu_particles": 0, "lights": 0}
	_count_forbidden_nodes(cv, perf_counts)
	_count_forbidden_nodes(bm, perf_counts)
	_assert_true(
		int(perf_counts["gpu_particles"]) == 0 and int(perf_counts["lights"]) == 0,
		"Zero GPUParticles3D and zero extra Light3D under CueVisual & BallManager (%s)" % str(perf_counts)
	)

	# 5. Zero missing NotoSansSC glyphs in modified GDScript files.
	var missing_glyphs := 0
	for fpath in ["res://scripts/presentation/cue_visual.gd", "res://scripts/presentation/ball_manager.gd"]:
		var txt := FileAccess.get_file_as_string(fpath)
		missing_glyphs += UiFont.find_missing_chars(txt).size()
	_assert_true(missing_glyphs == 0, "Zero missing NotoSansSC glyphs in cue_visual.gd & ball_manager.gd (missing=%d)" % missing_glyphs)

	print("=== Result: %d failure(s) ===" % _failures)
	quit(1 if _failures > 0 else 0)
