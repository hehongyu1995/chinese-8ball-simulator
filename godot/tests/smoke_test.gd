extends SceneTree

## Headless end-to-end smoke test verifying GDExtension C ABI + all methods + audio assets + smart camera + HUD controls + main.tscn.

const TEST_GFX_PATH := "user://test_graphics_settings.json"

var _failures: int = 0


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		_failures += 1
	else:
		print("[PASS] " + msg)


func _init() -> void:
	print("=== Godot 4.7.2 Chinese 8-Ball Smoke Test ===")

	# 1. Verify BilliardsEngine GDExtension class exists and instantiates.
	_assert_true(ClassDB.class_exists(&"BilliardsEngine"), "BilliardsEngine class registered in ClassDB")
	if _failures > 0:
		quit(1)
		return

	var eng: Variant = ClassDB.instantiate(&"BilliardsEngine")
	_assert_true(eng is RefCounted, "BilliardsEngine instantiates as RefCounted")

	# 2. Exercise all 11 exposed methods.
	var version := str(eng.call(&"get_version"))
	print("Engine version: ", version)
	_assert_true(not version.is_empty(), "get_version() returned non-empty string")

	var geom_json := str(eng.call(&"get_table_geometry_json"))
	var geom: Variant = JSON.parse_string(geom_json)
	_assert_true(geom is Dictionary, "get_table_geometry_json() valid JSON")
	if geom is Dictionary:
		var gd := geom as Dictionary
		_assert_true((gd.get("segments", []) as Array).size() == 6, "Table geometry has 6 straight cushions")
		_assert_true((gd.get("jaws", []) as Array).size() == 12, "Table geometry has 12 rounded jaw arcs")
		_assert_true((gd.get("pockets", []) as Array).size() == 6, "Table geometry has 6 pocket circles")

	var cfg_json := str(eng.call(&"get_default_config_json"))
	var cfg: Variant = JSON.parse_string(cfg_json)
	_assert_true(cfg is Dictionary, "get_default_config_json() valid JSON")
	_assert_true(bool(eng.call(&"set_config_json", cfg_json)), "set_config_json() accepts default config")
	_assert_true(not bool(eng.call(&"set_config_json", "{invalid json")), "set_config_json() rejects bad JSON")

	var rack_json := str(eng.call(&"get_rack_state_json", "chinese_8ball"))
	var rack: Variant = JSON.parse_string(rack_json)
	_assert_true(rack is Dictionary and (rack["balls"] as Array).size() == 16, "get_rack_state_json('chinese_8ball') returns 16 balls")

	var two_json := str(eng.call(&"get_rack_state_json", "sandbox_two_ball"))
	var two: Variant = JSON.parse_string(two_json)
	_assert_true(two is Dictionary and (two["balls"] as Array).size() == 2, "get_rack_state_json('sandbox_two_ball') returns 2 balls")

	_assert_true(bool(eng.call(&"is_valid_ball_placement", rack_json, 0, -0.5, 0.25)), "is_valid_ball_placement accepts open spot")
	_assert_true(not bool(eng.call(&"is_valid_ball_placement", rack_json, 0, 1.26, 0.0)), "is_valid_ball_placement rejects rail overlap")

	# Shot aiming straight into the 2-ball corner pocket setup.
	var shot_json := JSON.stringify({
		"cue_ball_id": 0,
		"aim_yaw": PI * 0.25,
		"speed": 3.0,
		"tip_x": 0.0,
		"tip_y": 0.0,
		"elevation_deg": 3.0,
	})
	var preview_json := str(eng.call(&"preview_shot_json", two_json, shot_json, 2.0))
	var preview: Variant = JSON.parse_string(preview_json)
	_assert_true(preview is Dictionary, "preview_shot_json() valid JSON")
	if preview is Dictionary:
		_assert_true(int(preview.get("first_contact_ball_id", -1)) == 1, "preview detects contact with ball 1")
		_assert_true(bool(preview.get("will_pocket_object", false)), "preview predicts corner pocket drop")

	var summary_json := str(eng.call(&"simulate_shot_json", two_json, shot_json))
	var summary: Variant = JSON.parse_string(summary_json)
	_assert_true(summary is Dictionary and not (summary as Dictionary).has("error"), "simulate_shot_json() succeeded")

	var dur := float(eng.call(&"get_last_shot_duration"))
	_assert_true(dur > 0.2, "get_last_shot_duration() > 0.2s (got %.3f)" % dur)

	var sample_json := str(eng.call(&"sample_last_shot_json", dur * 0.5))
	var sample: Variant = JSON.parse_string(sample_json)
	_assert_true(sample is Dictionary and (sample["balls"] as Array).size() == 2, "sample_last_shot_json() valid 2-ball sample")

	# Test break stability via GDExtension too.
	var break_shot := JSON.stringify({
		"cue_ball_id": 0,
		"aim_yaw": 0.0,
		"speed": 9.5,
		"tip_x": 0.0,
		"tip_y": 0.0,
		"elevation_deg": 2.0,
	})
	var break_summary: Variant = JSON.parse_string(str(eng.call(&"simulate_shot_json", rack_json, break_shot)))
	_assert_true(break_summary is Dictionary and not (break_summary as Dictionary).has("error"), "16-ball break simulate_shot_json() succeeded")

	# Direct 11th-method audit: compute_cue_clearance_json.
	var r_ball := float((geom as Dictionary).get("ball_radius", 0.028575))
	var hx_t := float((geom as Dictionary).get("length", 2.540)) * 0.5
	var center_state := JSON.stringify({"balls": [{"id": 0, "pos": [0.0, r_ball, 0.0], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"}]})
	var rail_state := JSON.stringify({"balls": [{"id": 0, "pos": [-hx_t + r_ball, r_ball, 0.0], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"}]})
	var ball_blk_state := JSON.stringify({"balls": [
		{"id": 0, "pos": [0.0, r_ball, 0.0], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
		{"id": 1, "pos": [-0.10, r_ball, 0.0], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
	]})
	var shot_px := JSON.stringify({"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 2.5, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 0.0})
	var shot_pz := JSON.stringify({"cue_ball_id": 0, "aim_yaw": PI * 0.5, "speed": 2.5, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 0.0})

	var clr_center: Dictionary = JSON.parse_string(str(eng.call(&"compute_cue_clearance_json", center_state, shot_px)))
	var clr_rail: Dictionary = JSON.parse_string(str(eng.call(&"compute_cue_clearance_json", rail_state, shot_px)))
	var clr_par: Dictionary = JSON.parse_string(str(eng.call(&"compute_cue_clearance_json", rail_state, shot_pz)))
	var clr_blk: Dictionary = JSON.parse_string(str(eng.call(&"compute_cue_clearance_json", ball_blk_state, shot_px)))
	_assert_true(float(clr_center.get("min_elevation_deg", 99.0)) < 3.0, "compute_cue_clearance_json center open < 3.0 deg (got %.2f)" % float(clr_center.get("min_elevation_deg", 99.0)))
	_assert_true(str(clr_rail.get("blocker_type", "")) == "rail" and float(clr_rail.get("min_elevation_deg", 0.0)) > 20.0, "compute_cue_clearance_json frozen rail -> rail > 20 deg (got %.2f)" % float(clr_rail.get("min_elevation_deg", 0.0)))
	_assert_true(float(clr_par.get("min_elevation_deg", 99.0)) < 5.0, "compute_cue_clearance_json parallel along rail < 5.0 deg (got %.2f)" % float(clr_par.get("min_elevation_deg", 99.0)))
	_assert_true(str(clr_blk.get("blocker_type", "")) == "ball" and int(clr_blk.get("blocker_ball_id", -1)) == 1 and float(clr_blk.get("min_elevation_deg", 0.0)) > 15.0, "compute_cue_clearance_json ball blocker -> ball #1 > 15 deg (got %.2f)" % float(clr_blk.get("min_elevation_deg", 0.0)))

	# 3. Load and instantiate res://scenes/main.tscn cleanly and exercise new polish features!
	var scene: PackedScene = load("res://scenes/main.tscn")
	_assert_true(scene != null, "main.tscn loads cleanly")
	if scene != null:
		var root_node := scene.instantiate()
		root.add_child(root_node)
		_pending_root = root_node
		return

	quit(_failures)


var _pending_root: Node = null
var _frames: int = 0
var _pre_shot_cam_pos: Vector3 = Vector3.ZERO


func _process(_delta: float) -> bool:
	_frames += 1
	if _pending_root == null:
		return false

	if _frames == 2:
		_assert_true(_pending_root.sim_bridge.is_ready(), "main.tscn SimBridge initialized")

		# 0. Verify app boots cleanly into AppMode.MENU with Main Menu visible & gameplay HUD hidden.
		_assert_true(_pending_root.app_mode == _pending_root.AppMode.MENU, "App boots into AppMode.MENU")
		_assert_true(_pending_root.menu_ctrl.is_main_menu_visible(), "Main Menu visible on boot")
		_assert_true(not _pending_root.hud._root.visible, "Gameplay HUD hidden while on Main Menu")

		# Isolate graphics settings persistence on _pending_root FIRST so smoke test
		# checks fresh defaults deterministically and never depends on or mutates user settings.
		var iso_gfx := GraphicsSettings.new(TEST_GFX_PATH)
		iso_gfx.delete_file()
		iso_gfx.reset_defaults()
		_pending_root.graphics_settings = iso_gfx
		_pending_root._sync_ui_scale_index_from_settings()
		_pending_root.graphics_mgr.apply_all(iso_gfx)

		var init_env: Environment = _pending_root.world_env.environment
		_assert_true(init_env != null, "WorldEnvironment has valid Environment resource")
		if init_env != null:
			_assert_true(
				init_env.tonemap_mode == Environment.TONE_MAPPER_AGX
				and init_env.ssao_enabled
				and init_env.ssil_enabled
				and init_env.ssr_enabled
				and init_env.glow_enabled,
				"WorldEnvironment defaults to AgX + SSAO + SSIL + SSR + Glow enabled (ultra preset)"
			)

		_pending_root.enter_free_play()
		_assert_true(_pending_root.app_mode == _pending_root.AppMode.FREE_PLAY, "enter_free_play() switches to AppMode.FREE_PLAY")
		_assert_true(not _pending_root.menu_ctrl.is_main_menu_visible(), "Main Menu hides in Free-Play")
		_assert_true(_pending_root.hud._root.visible, "Gameplay HUD visible in Free-Play")

		# Verify all 20 mastered CC0 WAV audio assets load cleanly.
		var loaded: int = _pending_root.audio.get_loaded_sample_count()
		var expected: int = _pending_root.audio.get_expected_sample_count()
		var missing: Array[String] = _pending_root.audio.get_missing_samples()
		_assert_true(loaded == expected and missing.is_empty(), "All %d WAV audio samples loaded cleanly (got %d, missing=%s)" % [expected, loaded, str(missing)])
		var roll_wav: AudioStreamWAV = _pending_root.audio._sfx_roll
		_assert_true(roll_wav != null and roll_wav.loop_mode == AudioStreamWAV.LOOP_FORWARD and roll_wav.loop_end == 88200, "cloth_roll_loop.wav configured for exact seamless LOOP_FORWARD (loop_end=%d, fmt=%d)" % [roll_wav.loop_end if roll_wav else -1, roll_wav.format if roll_wav else -1])

		# Verify canopy starts visible at aim height (< 1.20 m).
		var canopy: Node3D = _pending_root.table_builder.get_node_or_null("OverheadCanopy")
		_assert_true(canopy != null and canopy.visible, "OverheadCanopy visible in low Aim View")

		# Verify UI scale cycling (1.0 -> 1.15 -> 1.30 -> 0.85 -> 1.0).
		var s0: float = _pending_root.get_ui_scale()
		var s1: float = _pending_root.cycle_ui_scale()
		var s2: float = _pending_root.cycle_ui_scale()
		var s3: float = _pending_root.cycle_ui_scale()
		var s4: float = _pending_root.cycle_ui_scale()
		_assert_true(is_equal_approx(s0, 1.0) and is_equal_approx(s1, 1.15) and is_equal_approx(s2, 1.30) and is_equal_approx(s3, 0.85) and is_equal_approx(s4, 1.0), "UI scale cycles cleanly (100 -> 115 -> 130 -> 85 -> 100)")

		# Verify V post-shot camera policy cycling.
		var cam: CameraRig = _pending_root.camera_rig
		_assert_true(cam.post_shot_policy == CameraRig.PostShotPolicy.SMART_OVERVIEW, "Default post-shot policy is SMART_OVERVIEW")
		var v_ev := InputEventKey.new()
		v_ev.keycode = KEY_V
		v_ev.pressed = true
		_pending_root._unhandled_input(v_ev)
		_assert_true(cam.post_shot_policy == CameraRig.PostShotPolicy.STAY_STILL, "V cycles to STAY_STILL")
		_pending_root._unhandled_input(v_ev)
		_assert_true(cam.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN, "V cycles to TOP_DOWN")
		_pending_root._unhandled_input(v_ev)
		_assert_true(cam.post_shot_policy == CameraRig.PostShotPolicy.SMART_OVERVIEW, "V cycles back to SMART_OVERVIEW")

		# Verify Tab toggles AIM <-> TOP_DOWN and remembers ORBIT.
		var tab_ev := InputEventKey.new()
		tab_ev.keycode = KEY_TAB
		tab_ev.pressed = true
		_pending_root._unhandled_input(tab_ev)
		_assert_true(cam.mode == CameraRig.Mode.TOP_DOWN, "Tab switches AIM -> TOP_DOWN")
		_pending_root._unhandled_input(tab_ev)
		_assert_true(cam.mode == CameraRig.Mode.AIM, "Tab switches TOP_DOWN -> AIM")
		cam.set_mode(CameraRig.Mode.ORBIT)
		_pending_root._unhandled_input(tab_ev)
		_assert_true(cam.mode == CameraRig.Mode.TOP_DOWN, "Tab switches ORBIT -> TOP_DOWN")
		_pending_root._unhandled_input(tab_ev)
		_assert_true(cam.mode == CameraRig.Mode.ORBIT, "Tab restores TOP_DOWN -> ORBIT")
		cam.set_mode(CameraRig.Mode.AIM)
		cam.update_camera(_pending_root.ball_manager.get_ball_position(0), _pending_root.aim_yaw, 0.016, true)

		# Fire a shot and verify smart post-shot broadcast camera framing (never chases cue ball!).
		_pre_shot_cam_pos = cam.global_position
		var res: Dictionary = _pending_root.call("trigger_shot", 4.0)
		_assert_true(not res.is_empty() and not res.has("error"), "main.tscn trigger_shot(4.0) succeeded")
		_assert_true(cam.is_shot_active(), "CameraRig entered shot-active mode on trigger_shot(4.0)")

	elif _frames == 4:
		var cam: CameraRig = _pending_root.camera_rig
		_assert_true(_pending_root.replay_ctrl.playing or _pending_root.sim_bridge.get_last_shot_duration() > 0.0, "main.tscn playback active after shot")
		var sample: Dictionary = _pending_root.sim_bridge.sample_last_shot(0.1)
		_assert_true(sample.has("balls"), "main.tscn sample_last_shot(0.1) returned balls")

		# Step smart post-shot camera through impact hold and elevated overview transition.
		var cue_now: Vector3 = _pending_root.ball_manager.get_ball_position(0)
		cam.update_shot_camera(0.05, Vector3(0.4, 0.03, 0.0))
		_assert_true(cam.global_position.distance_to(_pre_shot_cam_pos) < 0.05, "Camera holds steady during initial impact beat")

		for _i in range(12):
			cam.update_shot_camera(0.10, Vector3(0.6, 0.03, 0.0))
		_pending_root.table_builder.set_canopy_visible(cam.global_position.y < 1.20)
		var canopy: Node3D = _pending_root.table_builder.get_node_or_null("OverheadCanopy")
		_assert_true(cam.global_position.y >= 1.20, "Smart overview rises above 1.20 m (got %.2f m)" % cam.global_position.y)
		_assert_true(canopy != null and not canopy.visible, "OverheadCanopy hides automatically when elevated")
		_assert_true(cam.global_position.x < -1.20, "Smart overview stays on shooter side instead of chasing cue ball (x=%.2f)" % cam.global_position.x)
		_assert_true(cam.global_position.distance_to(cue_now) > 1.30, "Camera does not jump onto cue ball during playback (dist=%.2f)" % cam.global_position.distance_to(cue_now))

		# Verify TOP_DOWN hides canopy as well.
		cam.set_mode(CameraRig.Mode.TOP_DOWN)
		cam.update_camera(cue_now, _pending_root.aim_yaw, 0.016, true)
		_pending_root.table_builder.set_canopy_visible(cam.global_position.y < 1.20)
		_assert_true(canopy != null and not canopy.visible, "OverheadCanopy hides automatically in TOP_DOWN view")

		# 4. Zero Pocket Mouth Obstruction Audit on LeatherCastings.
		var geom: Dictionary = _pending_root.sim_bridge.get_table_geometry()
		var hx := float(geom.get("length", 2.540)) * 0.5
		var hz := float(geom.get("width", 1.270)) * 0.5
		var pockets: Array = geom.get("pockets", [])
		var leather_mi: MeshInstance3D = _pending_root.table_builder.get_node_or_null("LeatherCastings")
		_assert_true(leather_mi != null and leather_mi.mesh != null, "LeatherCastings mesh exists")
		if leather_mi != null and leather_mi.mesh != null:
			var bad_verts := 0
			var l_verts := leather_mi.mesh.get_faces()
			for v in l_verts:
				if absf(v.x) < hx - 0.008 and absf(v.z) < hz - 0.008:
					bad_verts += 1
			_assert_true(bad_verts == 0, "Zero LeatherCastings vertices intrude onto playable field (found %d)" % bad_verts)
		_assert_true(_pending_root.table_builder.get_node_or_null("PocketCollar_0") == null, "Legacy 360-deg PocketCollar_0 removed")
		_assert_true(_pending_root.table_builder.get_node_or_null("CornerCap_1_1") == null, "Legacy square CornerCap_1_1 removed")

		# 5. Exact Circular Slate Cutout & PocketNets Depth Audit.
		var lips_mi: MeshInstance3D = _pending_root.table_builder.get_node_or_null("SlateLips")
		_assert_true(lips_mi != null and lips_mi.mesh != null, "SlateLips mesh exists")
		if lips_mi != null and lips_mi.mesh != null:
			var lip_verts := lips_mi.mesh.get_faces()
			var max_err := 0.0
			var all_pockets_covered := true
			for p_var in pockets:
				var p := p_var as Dictionary
				var c_arr: Array = p.get("center", [0.0, 0.0])
				var pc := Vector2(float(c_arr[0]), float(c_arr[1]))
				var r_drop := float(p.get("drop_radius", 0.054))
				var count := 0
				for v in lip_verts:
					var d := Vector2(v.x, v.z).distance_to(pc)
					if d < r_drop + 0.015:
						count += 1
						max_err = maxf(max_err, absf(d - r_drop))
				if count < 48:
					all_pockets_covered = false
			_assert_true(all_pockets_covered and max_err <= 0.004, "All 6 SlateLips rings match C++ drop_radius within 4mm (max_err=%.4f m)" % max_err)

		var nets_mi: MeshInstance3D = _pending_root.table_builder.get_node_or_null("PocketNets")
		_assert_true(nets_mi != null and nets_mi.mesh != null, "PocketNets mesh exists")
		if nets_mi != null and nets_mi.mesh != null:
			var min_y := INF
			for v in nets_mi.mesh.get_faces():
				min_y = minf(min_y, v.y)
			_assert_true(min_y < -0.10, "PocketNets extend below y = -0.10 m (min_y=%.3f m)" % min_y)

		# 6. Cloth Theme Switching ("green" default -> "blue" -> "green").
		_assert_true(_pending_root.table_builder.get_cloth_theme() == "green", "Default cloth theme is Xingpai green")
		_pending_root.toggle_cloth_theme()
		_assert_true(_pending_root.table_builder.get_cloth_theme() == "blue", "toggle_cloth_theme() switches to blue")
		var m_ev := InputEventKey.new()
		m_ev.keycode = KEY_M
		m_ev.pressed = true
		_pending_root._unhandled_input(m_ev)
		_assert_true(_pending_root.table_builder.get_cloth_theme() == "green", "KEY_M switches back to green")

		# 7. Realistic Ball Pocket-Drop Animation on sandbox_two_ball corner pocket 5.
		var ball_r: float = _pending_root.sim_bridge.get_ball_radius()
		_pending_root.load_rack_preset("sandbox_two_ball")
		_pending_root.aim_yaw = PI * 0.25
		var drop_sum: Dictionary = _pending_root.trigger_shot(3.0)
		_assert_true(not drop_sum.is_empty() and not drop_sum.has("error"), "sandbox_two_ball corner shot simulated cleanly")
		var bm: BallManager = _pending_root.ball_manager
		var dur_2: float = _pending_root.sim_bridge.get_last_shot_duration()
		var ball1_node: MeshInstance3D = bm.get_node_or_null("Ball_1")
		var saw_pocketed_anim := false
		var min_drop_y := ball_r
		var t_step := 0.0
		while t_step <= dur_2:
			var smp: Dictionary = _pending_root.sim_bridge.sample_last_shot(t_step)
			bm.apply_state(smp, false, true, 0.02)
			if bm.get_ball_motion_state(1) == "pocketed" and ball1_node != null and ball1_node.visible:
				min_drop_y = minf(min_drop_y, ball1_node.position.y)
				if ball1_node.position.y < 0.025:
					saw_pocketed_anim = true
			t_step += 0.02
		# Advance past 0.28s drop duration to confirm Ball_1 hides cleanly.
		var final_smp: Dictionary = _pending_root.sim_bridge.sample_last_shot(dur_2)
		for _j in range(20):
			bm.apply_state(final_smp, false, true, 0.02)
		_assert_true(saw_pocketed_anim, "Ball_1 stays visible and drops below y = 0.025 m when pocketed (min_y=%.4f m)" % min_drop_y)
		_assert_true(ball1_node != null and not ball1_node.visible, "Ball_1 hides cleanly once drop animation finishes")

		# 8. Studio 4K AimAssist Shaders, 4-Mode Cycling & Ribbon Geometry Audit.
		var ribbon_shader: Shader = load("res://shaders/aim_ribbon.gdshader")
		var ghost_shader: Shader = load("res://shaders/ghost_ball.gdshader")
		_assert_true(ribbon_shader != null, "aim_ribbon.gdshader loads cleanly")
		_assert_true(ghost_shader != null, "ghost_ball.gdshader loads cleanly")

		var assist: AimAssist = _pending_root.aim_assist
		_assert_true(assist.level == AimAssist.Level.CLEAN_PRO and assist.get_level_name() == "简洁实战", "Default AimAssist level is CLEAN_PRO (简洁实战)")
		var lv1 := assist.cycle_level()
		_assert_true(lv1 == AimAssist.Level.TRAINING and assist.get_level_name() == "教学详解" and assist.shows_spin_arrow() and assist.uses_physics_preview(), "Cycle 1 -> TRAINING (教学详解) with spin arrow")
		var lv2 := assist.cycle_level()
		_assert_true(lv2 == AimAssist.Level.BASIC and assist.get_level_name() == "基础瞄准" and not assist.shows_spin_arrow() and not assist.uses_physics_preview(), "Cycle 2 -> BASIC (基础瞄准)")
		var lv3 := assist.cycle_level()
		_assert_true(lv3 == AimAssist.Level.OFF and assist.get_level_name() == "关闭", "Cycle 3 -> OFF (关闭)")
		var lv4 := assist.cycle_level()
		_assert_true(lv4 == AimAssist.Level.CLEAN_PRO and not assist.shows_spin_arrow() and assist.uses_physics_preview(), "Cycle 4 -> CLEAN_PRO (简洁实战)")

		# Verify sandbox_two_ball pocketed shot renders crisp triangle ribbons, kiss dot, ghost ball & pocket ring with zero NaNs.
		_pending_root.load_rack_preset("sandbox_two_ball")
		_pending_root.aim_yaw = PI * 0.25
		var cue_2: Vector3 = _pending_root.ball_manager.get_ball_position(0)
		assist.update_overlay(cue_2, PI * 0.25, _pending_root.sim_bridge, _pending_root.current_state, _pending_root.build_shot_input(3.0))
		_assert_true(assist.is_ghost_visible(), "CLEAN_PRO shows Fresnel GhostBall on sandbox_two_ball")
		var pocket_ring_m := assist.get_layer_mesh("pocket_ring")
		_assert_true(pocket_ring_m != null and pocket_ring_m.get_surface_count() > 0, "CLEAN_PRO renders TargetPocketRing when object ball pockets")
		var required_layers := ["aim_beam", "ghost_ring", "kiss_dot", "obj_arrow", "obj_head", "pocket_ring", "cue_run"]
		var all_layers_valid := true
		var nan_count := 0
		for lkey in required_layers:
			var lm := assist.get_layer_mesh(lkey)
			if lm == null or lm.get_surface_count() == 0:
				all_layers_valid = false
				push_error("Missing or empty AimAssist layer: " + lkey)
				continue
			var faces := lm.get_faces()
			if faces.size() == 0 or faces.size() % 3 != 0:
				all_layers_valid = false
			for fv in faces:
				if not (is_finite(fv.x) and is_finite(fv.y) and is_finite(fv.z)):
					nan_count += 1
		_assert_true(all_layers_valid and nan_count == 0, "All 7 CLEAN_PRO ribbon/marker layers emit valid non-NaN triangle meshes on sandbox_two_ball (nans=%d)" % nan_count)

		# Verify TRAINING mode emits tangent + straight reference when English is applied.
		assist.cycle_level() # -> TRAINING
		var spin_shot: Dictionary = _pending_root.build_shot_input(3.0)
		spin_shot["tip_x"] = 0.35
		assist.update_overlay(cue_2, PI * 0.25, _pending_root.sim_bridge, _pending_root.current_state, spin_shot)
		var tan_m := assist.get_layer_mesh("tangent")
		var ref_m := assist.get_layer_mesh("straight_ref")
		_assert_true(tan_m != null and tan_m.get_surface_count() > 0, "TRAINING mode renders 90-deg tangent indicator")
		_assert_true(ref_m != null and ref_m.get_surface_count() > 0, "TRAINING mode renders straight cue-axis reference when side spin active")

		# Verify BASIC mode renders only aim beam + ghost ring (no object arrow, no cue run, no ghost sphere).
		assist.cycle_level() # -> BASIC
		assist.update_overlay(cue_2, PI * 0.25, _pending_root.sim_bridge, _pending_root.current_state, _pending_root.build_shot_input(3.0))
		_assert_true(assist.get_layer_mesh("aim_beam").get_surface_count() > 0 and assist.get_layer_mesh("ghost_ring").get_surface_count() > 0, "BASIC mode renders aim beam + subtle ghost ring")
		_assert_true(assist.get_layer_mesh("obj_arrow").get_surface_count() == 0 and assist.get_layer_mesh("cue_run").get_surface_count() == 0 and not assist.is_ghost_visible(), "BASIC mode hides object arrow, cue run, and ghost sphere")

		# Verify chinese_8ball 16-ball rack break truncates post-contact cue path cleanly (no spaghetti!).
		assist.cycle_level() # -> OFF
		assist.cycle_level() # -> CLEAN_PRO
		_pending_root.load_rack_preset("chinese_8ball")
		var cue_16: Vector3 = _pending_root.ball_manager.get_ball_position(0)
		assist.update_overlay(cue_16, 0.0, _pending_root.sim_bridge, _pending_root.current_state, _pending_root.build_shot_input(9.5))
		var cue_run_m := assist.get_layer_mesh("cue_run")
		var break_nans := 0
		var max_cue_run_len := 0.0
		if cue_run_m != null and cue_run_m.get_surface_count() > 0:
			var cr_faces := cue_run_m.get_faces()
			var min_x := INF
			var max_x := -INF
			var min_z := INF
			var max_z := -INF
			for fv in cr_faces:
				if not (is_finite(fv.x) and is_finite(fv.y) and is_finite(fv.z)):
					break_nans += 1
				min_x = minf(min_x, fv.x)
				max_x = maxf(max_x, fv.x)
				min_z = minf(min_z, fv.z)
				max_z = maxf(max_z, fv.z)
			max_cue_run_len = Vector2(max_x - min_x, max_z - min_z).length()
		_assert_true(break_nans == 0 and max_cue_run_len <= 0.92, "16-ball break cue_run cleanly truncated with zero NaNs (bbox_diag=%.3f m, nans=%d)" % [max_cue_run_len, break_nans])

		# 9. Main-scene Frozen-to-Rail Auto-Elevation, HUD Indicator & Elevated Swerve Preview.
		_pending_root.current_state = {
			"balls": [
				{"id": 0, "pos": [-1.2414, ball_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "stationary"},
			]
		}
		_pending_root.ball_manager.apply_state(_pending_root.current_state, false)
		_pending_root.aim_yaw = 0.0
		_pending_root.tip_x = 0.45
		_pending_root.tip_y = 0.0
		_pending_root.user_elevation_deg = 3.0
		_pending_root._update_cue_clearance()
		_pending_root._refresh_hud()
		var eff_elev: float = _pending_root.effective_elevation_deg
		var hud_elev_txt: String = _pending_root.hud._elev_label.text
		_assert_true(eff_elev > 20.0 and _pending_root._blocker_type == "rail", "main.tscn frozen-to-rail auto-raises effective_elevation_deg > 20 deg (got %.2f)" % eff_elev)
		_assert_true(hud_elev_txt.contains("贴库抬杆"), "HUD displays amber auto-lift label on rail clearance (got '%s')" % hud_elev_txt)

		var swerve_pv: Dictionary = _pending_root.sim_bridge.preview_shot(_pending_root.current_state, _pending_root.build_shot_input(2.5), 2.5)
		var cue_pts: Array = swerve_pv.get("cue_points", [])
		var max_swerve_z := 0.0
		for pt_var in cue_pts:
			if pt_var is Array and (pt_var as Array).size() >= 3:
				max_swerve_z = maxf(max_swerve_z, float((pt_var as Array)[2]))
		_assert_true(cue_pts.size() >= 5 and max_swerve_z > 0.02, "Elevated right-English rail preview curves right (max_z=%.4f m, pts=%d)" % [max_swerve_z, cue_pts.size()])

		# ------------------------------------------------------------------
		# 10. M2 Academy: ALL 15 Stages Real C++ 3-Star Physics Verification
		# ------------------------------------------------------------------
		print("--- M2 Academy 15-Stage Real C++ Verification ---")
		var test_store_path := "user://test_academy_progress.json"
		var test_store := ProgressStore.new(test_store_path)
		test_store.clear_all(true)
		var stages: Array[Dictionary] = ChallengeCatalog.get_all_stages()
		_assert_true(stages.size() == 15, "ChallengeCatalog has exactly 15 stages (got %d)" % stages.size())

		var tier_counts := {"beginner": 0, "intermediate": 0, "advanced": 0, "legendary": 0}
		for st in stages:
			var tk := str(st.get("tier", ""))
			tier_counts[tk] = int(tier_counts.get(tk, 0)) + 1
		_assert_true(
			int(tier_counts["beginner"]) == 4
			and int(tier_counts["intermediate"]) == 4
			and int(tier_counts["advanced"]) == 4
			and int(tier_counts["legendary"]) == 3,
			"Catalog tier breakdown is 4+4+4+3 (got %s)" % str(tier_counts)
		)

		var cm := ChallengeMode.new(test_store)
		cm.setup(_pending_root.sim_bridge)
		var sb: SimBridge = _pending_root.sim_bridge

		print("| ID | Title | Shots | Potted | Cue->Zone | Cush | Stars |")
		print("| :--- | :--- | :---: | :---: | :---: | :---: | :---: |")
		var l7_coach_cue := Vector2.ZERO
		var l8_coach_cue := Vector2.ZERO
		var l7_stage: Dictionary = {}
		var l8_stage: Dictionary = {}

		for st in stages:
			var sid := str(st["id"])
			var st_title := str(st["title"])
			var init_balls: Array = st["balls"]
			var init_state := {"balls": init_balls}
			var all_valid := true
			for b_var in init_balls:
				var b := b_var as Dictionary
				var bid := int(b["id"])
				var bp: Array = b["pos"]
				if not sb.is_valid_ball_placement(init_state, bid, float(bp[0]), float(bp[2])):
					all_valid = false
					push_error("Stage %s ball %d invalid placement at %s" % [sid, bid, str(bp)])
			_assert_true(all_valid, "Stage %s all initial balls valid placement" % sid)

			var cshots: Array = st["coach_shots"]
			if sid == "L9":
				var clr9 := sb.compute_cue_clearance(init_state, cshots[0])
				var min_el9 := float(clr9.get("min_elevation_deg", 0.0))
				_assert_true(str(clr9.get("blocker_type", "")) == "rail" and min_el9 >= 15.0, "L9 rail clearance detects rail >= 15 deg (got %.2f)" % min_el9)
				_assert_true(float((cshots[0] as Dictionary).get("elevation_deg", 0.0)) >= min_el9, "L9 coach elevation >= min_elevation_deg")

			var state_cur := cm.start_stage(st, false)
			var last_eval: Dictionary = {}
			var all_potted: Array[int] = []
			var total_cush := 0
			var shots_run := 0
			for si in range(cshots.size()):
				var sh: Dictionary = cshots[si]
				var sum_i := sb.simulate_shot(state_cur, sh)
				_assert_true(not sum_i.is_empty() and not sum_i.has("error"), "Stage %s shot %d simulated cleanly" % [sid, si + 1])
				var fs_i: Dictionary = sum_i.get("final_state", {})
				state_cur = cm.on_shot_completed(sum_i, fs_i)
				last_eval = cm.evaluate_player_shot(sum_i, fs_i)
				shots_run += 1
				var an_i: Dictionary = last_eval.get("analysis", {})
				for pid_v in an_i.get("pocketed_ids", []):
					var pid_i := int(pid_v)
					if pid_i > 0:
						all_potted.append(pid_i)
				total_cush += int(an_i.get("cue_cushion_hits", 0))

				if sid == "L7":
					l7_stage = st
					var bp7: Dictionary = an_i.get("ball_positions", {})
					if bp7.has(0):
						var p7: Vector3 = bp7[0]
						l7_coach_cue = Vector2(p7.x, p7.z)
				elif sid == "L8":
					l8_stage = st
					var bp8: Dictionary = an_i.get("ball_positions", {})
					if bp8.has(0):
						var p8: Vector3 = bp8[0]
						l8_coach_cue = Vector2(p8.x, p8.z)
				elif sid == "H1":
					_assert_true(int(an_i.get("first_hit_ball_id", -1)) != 14 and (an_i.get("pocketed_ids", []) as Array).has(8), "H1 swerves around obstacle 14 (first_hit=%d) and pots black 8" % int(an_i.get("first_hit_ball_id", -1)))
				elif sid == "H2":
					_assert_true(int(an_i.get("cue_cushion_hits", 0)) >= 2, "H2 hits >= 2 cue cushions (got %d)" % int(an_i.get("cue_cushion_hits", 0)))
				elif sid == "H3" and si == 0:
					_assert_true(str(last_eval.get("outcome", "")) == "next_step", "H3 Shot 1 advances cleanly to next_step (14 potted)")

			var stars_earned := int(last_eval.get("stars", 0))
			var outcome := str(last_eval.get("outcome", "failed"))
			var dist_z := float(last_eval.get("cue_dist_to_zone", -1.0))
			var dist_str := ("%.1fcm" % (dist_z * 100.0)) if dist_z >= 0.0 else "N/A"
			print("| %s | %s | %d | %s | %s | %d | %d★ |" % [sid, st_title, shots_run, str(all_potted), dist_str, total_cush, stars_earned])
			_assert_true(outcome == "passed" and stars_earned == 3, "Stage %s passes with 3 STARS (outcome=%s, stars=%d, fb='%s')" % [sid, outcome, stars_earned, str(last_eval.get("coach_feedback", ""))])

		# Spin-physics delta proof on L7 & L8 (English vs tip_x = 0 -> > 0.15 m).
		var l7_zero := ((l7_stage["coach_shots"] as Array)[0] as Dictionary).duplicate(true)
		l7_zero["tip_x"] = 0.0
		var l7z_res := sb.simulate_shot({"balls": l7_stage["balls"]}, l7_zero)
		var l7z_an := ShotEvaluator.analyze(l7z_res, l7z_res.get("final_state", {}))
		var l7z_p3: Vector3 = (l7z_an["ball_positions"] as Dictionary)[0]
		var l7_delta := l7_coach_cue.distance_to(Vector2(l7z_p3.x, l7z_p3.z))
		_assert_true(l7_delta > 0.15, "L7 running English changes final cue pos by > 0.15 m vs zero spin (delta=%.3f m)" % l7_delta)

		var l8_zero := ((l8_stage["coach_shots"] as Array)[0] as Dictionary).duplicate(true)
		l8_zero["tip_x"] = 0.0
		var l8z_res := sb.simulate_shot({"balls": l8_stage["balls"]}, l8_zero)
		var l8z_an := ShotEvaluator.analyze(l8z_res, l8z_res.get("final_state", {}))
		var l8z_p3: Vector3 = (l8z_an["ball_positions"] as Dictionary)[0]
		var l8_delta := l8_coach_cue.distance_to(Vector2(l8z_p3.x, l8z_p3.z))
		_assert_true(l8_delta > 0.15, "L8 check English changes final cue pos by > 0.15 m vs zero spin (delta=%.3f m)" % l8_delta)

		# ProgressStore persistence save/reload audit on isolated test file.
		var reloaded := ProgressStore.new(test_store_path)
		var sum_reload := reloaded.get_summary(15)
		_assert_true(int(sum_reload["completed_count"]) == 15 and int(sum_reload["total_stars"]) == 45, "ProgressStore persists & reloads 15/15 stages, 45/45 stars cleanly")
		reloaded.clear_all(true)

		# ------------------------------------------------------------------
		# 11. Interactive Sand-Table Briefing, Coach Demo & Clean Mode Switch
		# ------------------------------------------------------------------
		_pending_root.start_challenge_stage(2, true) # L3 Follow
		_assert_true(_pending_root.sand_table.is_briefing_active() and _pending_root.sand_table.get_callout_count() >= 3, "SandTableOverlay activates rings & >=3 callout pills on L3 (got %d)" % _pending_root.sand_table.get_callout_count())
		_assert_true(_pending_root.sand_table.is_zone_visible(), "TargetZone disc visible during Sand-Table briefing")
		_assert_true(_pending_root.menu_ctrl.is_briefing_visible(), "Sand-Table Briefing dock visible")
		_assert_true(_pending_root.camera_rig.global_position.y > 1.8, "Sand-Table camera elevated > 1.8m (got %.2f m)" % _pending_root.camera_rig.global_position.y)

		# Trigger Coach Guided Demo and step through prep + real simulation -> guided player turn.
		_pending_root.start_coach_guided()
		_assert_true(_pending_root.phase == _pending_root.PlayPhase.COACH_DEMO_PREP and _pending_root._demo_active, "start_coach_guided() enters COACH_DEMO_PREP")
		for _p in range(16):
			_pending_root._process(0.10)
		_assert_true(_pending_root.phase == _pending_root.PlayPhase.SIMULATING and _pending_root._is_coach_demo_playback, "Coach Demo transitions into real C++ shot playback")
		_pending_root._on_playback_finished(false)
		_assert_true(_pending_root.phase == _pending_root.PlayPhase.AIMING and _pending_root.challenge_mode.guided_mode, "Coach Demo resets cleanly to AIMING with guided_mode=true")
		_assert_true(_pending_root.hud._strike_pad.coach_guide_enabled, "StrikePad golden coach ring active in guided mode")

		# Verify clean bidirectional switching: Challenge -> Main Menu -> Free Play.
		_pending_root.enter_main_menu()
		_assert_true(_pending_root.app_mode == _pending_root.AppMode.MENU and not _pending_root.sand_table.is_zone_visible() and not _pending_root.hud._root.visible, "enter_main_menu() clears SandTable & hides HUD cleanly")
		_pending_root.enter_free_play()
		_assert_true(_pending_root.app_mode == _pending_root.AppMode.FREE_PLAY and _pending_root.hud._root.visible and not _pending_root.hud._strike_pad.coach_guide_enabled, "enter_free_play() clears coach guides & restores Free-Play HUD")

		# ------------------------------------------------------------------
		# 12. Stage B: 30 Baked PBR Textures, Lounge + ReflectionProbe,
		#     16-Ball Contact AO, VfxManager, GraphicsSettings & SettingsMenu
		# ------------------------------------------------------------------
		print("--- Stage B: PBR Pipeline, Lounge, Contact AO, VFX & Settings Audit ---")

		# 12a. Verify all 30 baked PBR PNG textures exist and load cleanly as Texture2D.
		var pbr_paths: Array[String] = []
		for bid in range(16):
			pbr_paths.append("res://assets/textures/balls/ball_%d.png" % bid)
		pbr_paths.append_array([
			"res://assets/textures/balls/ball_wear_normal.png",
			"res://assets/textures/balls/ball_wear_roughness.png",
			"res://assets/textures/table/rosewood_albedo.png",
			"res://assets/textures/table/rosewood_normal.png",
			"res://assets/textures/table/rosewood_roughness.png",
			"res://assets/textures/table/leather_albedo.png",
			"res://assets/textures/table/leather_normal.png",
			"res://assets/textures/table/leather_roughness.png",
			"res://assets/textures/table/cloth_normal.png",
			"res://assets/textures/table/maple_albedo.png",
			"res://assets/textures/table/maple_normal.png",
			"res://assets/textures/table/linen_wrap_normal.png",
			"res://assets/textures/table/carpet_albedo.png",
			"res://assets/textures/table/carpet_normal.png",
		])
		var pbr_ok_count := 0
		var pbr_missing: Array[String] = []
		for tp in pbr_paths:
			if ResourceLoader.exists(tp):
				var tres: Resource = load(tp)
				if tres is Texture2D and (tres as Texture2D).get_width() > 0:
					pbr_ok_count += 1
				else:
					pbr_missing.append(tp + " (invalid)")
			else:
				pbr_missing.append(tp)
		_assert_true(pbr_ok_count == 30 and pbr_missing.is_empty(), "All 30 baked PBR PNG textures load as valid Texture2D (loaded=%d, missing=%s)" % [pbr_ok_count, str(pbr_missing)])

		# 12b. Verify ReflectionProbe, Enclosed Lounge Walls & 16-Ball Cloth Contact AO.
		var rprobe: ReflectionProbe = _pending_root.table_builder.get_node_or_null("TableReflectionProbe")
		_assert_true(
			rprobe != null and rprobe.box_projection and rprobe.interior and rprobe.update_mode == ReflectionProbe.UPDATE_ONCE,
			"TableBuilder has ReflectionProbe (box_projection=true, interior=true, UPDATE_ONCE)"
		)
		var lounge_node: Node3D = _pending_root.table_builder.get_node_or_null("LoungeEnclosure")
		_assert_true(
			lounge_node != null
			and lounge_node.get_node_or_null("WallNorth") != null
			and lounge_node.get_node_or_null("WallSouth") != null
			and lounge_node.get_node_or_null("WallWest") != null
			and lounge_node.get_node_or_null("WallEast") != null
			and lounge_node.get_node_or_null("LoungeCeiling") != null,
			"TableBuilder builds enclosed modern billiard lounge (4 walls + ceiling)"
		)
		var ao_arr: PackedVector4Array = _pending_root.ball_manager.get_ball_ao_array()
		var ao_active_count := 0
		for v4 in ao_arr:
			if v4.w > 0.5:
				ao_active_count += 1
		_assert_true(ao_arr.size() == 16 and ao_active_count == 16, "BallManager exports 16 active ball contact AO entries on 16-ball rack (active=%d)" % ao_active_count)
		_pending_root.table_builder.update_ball_contact_ao(ao_arr)
		var cloth_mat: ShaderMaterial = _pending_root.table_builder._cloth_mat
		_assert_true(
			cloth_mat != null
			and is_equal_approx(float(cloth_mat.get_shader_parameter("contact_ao_enabled")), 1.0)
			and (cloth_mat.get_shader_parameter("ball_ao_positions") as PackedVector4Array).size() == 16,
			"cloth.gdshader receives 16-ball contact AO positions & contact_ao_enabled cleanly"
		)

		# 12c. Verify GraphicsSettings isolated save/reload + live switching across all 4 presets & custom knobs.
		var gset: GraphicsSettings = _pending_root.graphics_settings
		var gmgr: GraphicsManager = _pending_root.graphics_mgr
		var env_ref: Environment = _pending_root.world_env.environment
		var vp_ref: Viewport = _pending_root.get_viewport()

		gset.apply_preset("low")
		gmgr.apply_all(gset)
		_assert_true(
			gset.preset == "low"
			and not env_ref.ssao_enabled and not env_ref.ssil_enabled and not env_ref.ssr_enabled and not env_ref.glow_enabled
			and env_ref.tonemap_mode == Environment.TONE_MAPPER_FILMIC
			and vp_ref.msaa_3d == Viewport.MSAA_DISABLED
			and not _pending_root.table_builder.is_reflection_probe_enabled()
			and not _pending_root.table_builder.is_contact_ao_enabled()
			and is_equal_approx(_pending_root.ball_manager.get_wear_strength(), 0.0)
			and not _pending_root.vfx.is_vfx_enabled(),
			"GraphicsManager applies 'low' preset cleanly across all subsystems"
		)

		gset.apply_preset("medium")
		gmgr.apply_all(gset)
		_assert_true(
			gset.preset == "medium"
			and env_ref.ssao_enabled and not env_ref.ssil_enabled and not env_ref.ssr_enabled and env_ref.glow_enabled
			and env_ref.tonemap_mode == Environment.TONE_MAPPER_AGX
			and vp_ref.msaa_3d == Viewport.MSAA_2X
			and is_equal_approx(_pending_root.ball_manager.get_wear_strength(), 0.5),
			"GraphicsManager applies 'medium' preset cleanly"
		)

		gset.apply_preset("high")
		gmgr.apply_all(gset)
		_assert_true(
			gset.preset == "high"
			and env_ref.ssao_enabled and env_ref.ssil_enabled and not env_ref.ssr_enabled
			and vp_ref.msaa_3d == Viewport.MSAA_4X
			and _pending_root.table_builder.get_shadow_quality() == 2
			and is_equal_approx(_pending_root.ball_manager.get_wear_strength(), 1.0),
			"GraphicsManager applies 'high' preset cleanly"
		)

		gset.apply_preset("ultra")
		gmgr.apply_all(gset)
		_assert_true(
			gset.preset == "ultra"
			and env_ref.ssao_enabled and env_ref.ssil_enabled and env_ref.ssr_enabled and env_ref.glow_enabled
			and env_ref.tonemap_mode == Environment.TONE_MAPPER_AGX
			and _pending_root.table_builder.get_shadow_quality() == 3,
			"GraphicsManager applies 'ultra' preset cleanly"
		)

		# Custom ball_wear (0.0 / 1.4) + tonemap (aces / filmic / agx) + cloth_theme + isolated JSON reload.
		gset.set_value("ball_wear", 0.0)
		gmgr.apply_all(gset)
		_assert_true(gset.preset == "custom" and is_equal_approx(_pending_root.ball_manager.get_wear_strength(), 0.0), "Custom ball_wear=0.0 switches preset to 'custom' and updates balls")
		gset.set_value("ball_wear", 1.4)
		gset.set_value("tonemap", "aces")
		gset.set_value("cloth_theme", "blue")
		gset.set_value("show_fps", true)
		gset.set_value("master_volume", 0.72)
		gset.set_value("sfx_volume", 0.85)
		gset.set_value("roll_volume", 0.60)
		gmgr.apply_all(gset)
		_assert_true(
			is_equal_approx(_pending_root.ball_manager.get_wear_strength(), 1.4)
			and env_ref.tonemap_mode == Environment.TONE_MAPPER_ACES
			and _pending_root.table_builder.get_cloth_theme() == "blue"
			and _pending_root.hud.is_fps_visible(),
			"Live custom ball_wear=1.4, tonemap=aces, cloth_theme=blue, show_fps=true applied"
		)
		gset.set_value("tonemap", "filmic")
		gmgr.apply_all(gset)
		_assert_true(env_ref.tonemap_mode == Environment.TONE_MAPPER_FILMIC, "Live tonemap=filmic applied")
		gset.set_value("tonemap", "agx")
		gmgr.apply_all(gset)
		_assert_true(env_ref.tonemap_mode == Environment.TONE_MAPPER_AGX, "Live tonemap=agx restored")

		_assert_true(gset.save_settings(), "GraphicsSettings saves cleanly to isolated JSON path")
		var gset_reload := GraphicsSettings.new(TEST_GFX_PATH)
		_assert_true(
			gset_reload.preset == "custom"
			and is_equal_approx(gset_reload.ball_wear, 1.4)
			and gset_reload.cloth_theme == "blue"
			and gset_reload.show_fps
			and is_equal_approx(gset_reload.master_volume, 0.72)
			and is_equal_approx(gset_reload.sfx_volume, 0.85)
			and is_equal_approx(gset_reload.roll_volume, 0.60),
			"GraphicsSettings reloads persisted values cleanly from isolated JSON"
		)

		# 12d. Verify VfxManager chalk puff, impact burst threshold & live toggle.
		var vfx_mgr: VfxManager = _pending_root.vfx
		vfx_mgr.set_vfx_enabled(true)
		var c0 := vfx_mgr.total_chalk_emissions
		var i0 := vfx_mgr.total_impact_emissions
		vfx_mgr.emit_chalk_puff(Vector3(-0.6, 0.03, 0.0), Vector3(1.0, 0.0, 0.0), 6.5, 0.45)
		vfx_mgr.emit_impact_burst(Vector3(0.2, 0.03, 0.0), 0.20) # Below 0.48 threshold -> ignored
		vfx_mgr.emit_impact_burst(Vector3(0.2, 0.03, 0.0), 0.92) # Above 0.48 threshold -> emitted
		_assert_true(vfx_mgr.total_chalk_emissions == c0 + 1 and vfx_mgr.total_impact_emissions == i0 + 1, "VfxManager emits chalk puff & hard impact burst (>=0.48) cleanly")
		vfx_mgr.set_vfx_enabled(false)
		vfx_mgr.emit_chalk_puff(Vector3.ZERO, Vector3.RIGHT, 5.0, 0.0)
		vfx_mgr.emit_impact_burst(Vector3.ZERO, 1.0)
		_assert_true(not vfx_mgr.is_vfx_enabled() and vfx_mgr.total_chalk_emissions == c0 + 1 and vfx_mgr.total_impact_emissions == i0 + 1, "VfxManager set_vfx_enabled(false) suppresses ambient & burst emissions")
		vfx_mgr.set_vfx_enabled(true)

		# 12e. Verify SettingsMenu open, 4-tab switching, preset click, F10 & Esc close.
		var smenu: SettingsMenu = _pending_root.settings_menu
		_assert_true(not smenu.is_open(), "SettingsMenu closed initially")
		var f10_ev := InputEventKey.new()
		f10_ev.keycode = KEY_F10
		f10_ev.pressed = true
		_pending_root._unhandled_input(f10_ev)
		_assert_true(smenu.is_open(), "F10 opens SettingsMenu cleanly")
		var tabs_ok := true
		for ti in range(4):
			smenu.select_tab(ti)
			if smenu.get_active_tab() != ti:
				tabs_ok = false
		_assert_true(tabs_ok, "SettingsMenu switches cleanly across all 4 category tabs")
		smenu.select_preset("medium")
		_assert_true(gset.preset == "medium" and vp_ref.msaa_3d == Viewport.MSAA_2X, "SettingsMenu preset switch updates GraphicsSettings & GraphicsManager live")
		smenu.select_preset("ultra")
		_assert_true(gset.preset == "ultra" and env_ref.ssr_enabled, "SettingsMenu restores 'ultra' preset live")
		var esc_ev := InputEventKey.new()
		esc_ev.keycode = KEY_ESCAPE
		esc_ev.pressed = true
		_pending_root._unhandled_input(esc_ev)
		_assert_true(not smenu.is_open(), "Esc closes SettingsMenu cleanly")

		# ------------------------------------------------------------------
		# 13. VoiceManager, Voice Settings, Audio Tab & Idle Nudge Audit
		# ------------------------------------------------------------------
		print("--- VoiceManager & Voiceover Settings Audit ---")
		var vm: VoiceManager = _pending_root.voice
		_assert_true(vm != null, "main.tscn has VoiceManager child node")
		if vm != null:
			var v_loaded: int = vm.get_loaded_sample_count()
			var v_expected: int = vm.get_expected_sample_count()
			var v_missing: Array[String] = vm.get_missing_samples()
			_assert_true(
				v_expected == 40 and v_loaded == v_expected and v_missing.is_empty(),
				"All %d OGG voice samples loaded cleanly (got %d, missing=%s)" % [v_expected, v_loaded, str(v_missing)]
			)

			# Voice settings must persist cleanly without mutating graphics preset ("ultra").
			gset.apply_preset("ultra")
			gset.set_value("voice_enabled", false)
			gset.set_value("voice_volume", 0.55)
			gset.set_value("voice_space", "dry")
			gmgr.apply_all(gset)
			_assert_true(
				gset.preset == "ultra"
				and not gset.voice_enabled
				and is_equal_approx(gset.voice_volume, 0.55)
				and gset.voice_space == "dry",
				"Changing voice settings leaves graphics preset as 'ultra'"
			)
			var vm_cfg_off: Dictionary = vm.get_voice_settings()
			_assert_true(
				not bool(vm_cfg_off.get("enabled", true))
				and is_equal_approx(float(vm_cfg_off.get("volume", -1.0)), 0.55)
				and str(vm_cfg_off.get("space", "")) == "dry",
				"GraphicsManager syncs voice settings to VoiceManager"
			)
			_assert_true(gset.save_settings(), "GraphicsSettings saves voice settings to isolated JSON")
			var gset_v_reload := GraphicsSettings.new(TEST_GFX_PATH)
			_assert_true(
				gset_v_reload.preset == "ultra"
				and not gset_v_reload.voice_enabled
				and is_equal_approx(gset_v_reload.voice_volume, 0.55)
				and gset_v_reload.voice_space == "dry",
				"GraphicsSettings reloads voice settings without altering 'ultra' preset"
			)

			# Aiming idle nudge must respect voice_enabled = false.
			_pending_root.app_mode = _pending_root.AppMode.FREE_PLAY
			_pending_root.phase = _pending_root.PlayPhase.AIMING
			_pending_root._demo_active = false
			_pending_root._reset_aim_idle_timer()
			_pending_root._aim_idle_timer = 20.5
			vm.last_played_id = ""
			_pending_root._process(0.1)
			_assert_true(
				_pending_root._idle_nudge_count == 0 and vm.last_played_id.is_empty(),
				"Aiming idle nudge suppressed when voice_enabled = false"
			)

			# Re-enable voice and verify deterministic routing for every voice pool.
			gset.set_value("voice_enabled", true)
			gset.set_value("voice_volume", 1.0)
			gset.set_value("voice_space", "hall")
			gmgr.apply_all(gset)

			_assert_true(vm.play_stage_briefing("L1") and vm.last_played_id == "stage_L1", "play_stage_briefing('L1') routed to stage_L1")
			_assert_true(vm.play_pot() and VoiceManager.POT_POOL.has(vm.last_played_id), "play_pot() routed to POT_POOL (%s)" % vm.last_played_id)
			_assert_true(vm.play_great() and VoiceManager.GREAT_POOL.has(vm.last_played_id), "play_great() routed to GREAT_POOL (%s)" % vm.last_played_id)
			_assert_true(vm.play_scratch() and VoiceManager.SCRATCH_POOL.has(vm.last_played_id), "play_scratch() routed to SCRATCH_POOL (%s)" % vm.last_played_id)
			_assert_true(vm.play_miss(true, false) and VoiceManager.MISS_JAW_POOL.has(vm.last_played_id), "play_miss(true, false) routed to MISS_JAW_POOL (%s)" % vm.last_played_id)
			_assert_true(vm.play_miss(false, true) and VoiceManager.MISS_WHIFF_POOL.has(vm.last_played_id), "play_miss(false, true) routed to MISS_WHIFF_POOL (%s)" % vm.last_played_id)
			_assert_true(vm.play_idle_nudge() and VoiceManager.IDLE_POOL.has(vm.last_played_id), "play_idle_nudge() routed to IDLE_POOL (%s)" % vm.last_played_id)

			# Aiming idle nudge fires after advancing _aim_idle_timer past 20s.
			_pending_root._reset_aim_idle_timer()
			_pending_root._aim_idle_timer = 19.95
			vm.last_played_id = ""
			_pending_root._process(0.1)
			_assert_true(
				_pending_root._idle_nudge_count == 1 and VoiceManager.IDLE_POOL.has(vm.last_played_id),
				"Aiming idle nudge fires cleanly after 20s (count=%d, clip=%s)" % [_pending_root._idle_nudge_count, vm.last_played_id]
			)

			# Verify SettingsMenu Audio tab builds cleanly with all 6 controls.
			var audio_page: Control = smenu._tab_pages[3]
			_assert_true(
				audio_page.get_child_count() == 6
				and smenu._slider_groups.has("master_volume")
				and smenu._slider_groups.has("sfx_volume")
				and smenu._slider_groups.has("roll_volume")
				and smenu._slider_groups.has("voice_volume")
				and smenu._option_groups.has("voice_enabled")
				and smenu._option_groups.has("voice_space"),
				"SettingsMenu Audio tab contains all 6 audio/voice controls (rows=%d)" % audio_page.get_child_count()
			)

		# Clean up isolated test settings file.
		gset.delete_file()

		_pending_root.queue_free()
		_pending_root = null
		print("=== Smoke test complete: %d failure(s) ===" % _failures)
		quit(_failures)
		return true

	return false
