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
var _test_gset: GraphicsSettings = null
var _host_main: Node = null
var _guest_main: Node = null
var _host_iso_store: ProgressStore = null
var _guest_iso_store: ProgressStore = null
var _host_iso_gfx: GraphicsSettings = null
var _guest_iso_gfx: GraphicsSettings = null
var _lan_scene: PackedScene = null
var _s34_host_main: Node = null
var _s34_guest_main: Node = null
var _s34_host_store: ProgressStore = null
var _s34_guest_store: ProgressStore = null
var _s34_host_gfx: GraphicsSettings = null
var _s34_guest_gfx: GraphicsSettings = null
var _boot_lobby_vocal_active: bool = false
var _boot_lobby_track_id: String = ""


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
		_boot_lobby_vocal_active = _pending_root.music != null and _pending_root.music.is_lobby_vocal_active()
		_boot_lobby_track_id = str(_pending_root.music.get_current_track_info().get("id", "")) if _pending_root.music != null else ""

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
		var roll_total_frames := int(roll_wav.data.size() / 2) if roll_wav != null else 0
		_assert_true(
			roll_wav != null
			and roll_wav.loop_mode == AudioStreamWAV.LOOP_FORWARD
			and roll_wav.loop_end == 88198
			and roll_wav.loop_end < roll_total_frames,
			"cloth_roll_loop.wav configured for safe in-bounds LOOP_FORWARD (loop_end=%d < total=%d, fmt=%d)" % [roll_wav.loop_end if roll_wav else -1, roll_total_frames, roll_wav.format if roll_wav else -1]
		)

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
		_pending_root.sim_bridge.reset_preview_counts()
		_assert_true(
			assist.level == AimAssist.Level.GEOMETRIC_PRO
			and assist.get_mode_id() == AimAssist.MODE_GEOMETRIC_PRO
			and assist.get_level_name() == "实战短线"
			and not assist.uses_physics_preview()
			and not assist.shows_spin_arrow(),
			"Default AimAssist level is GEOMETRIC_PRO (实战短线) without physics preview"
		)
		var lv1 := assist.cycle_level()
		_assert_true(
			lv1 == AimAssist.Level.SIGHT_LINE
			and assist.get_mode_id() == AimAssist.MODE_SIGHT_LINE
			and assist.get_level_name() == "老炮准星"
			and not assist.uses_physics_preview()
			and not assist.shows_spin_arrow(),
			"Cycle 1 -> SIGHT_LINE (老炮准星)"
		)
		var lv2 := assist.cycle_level()
		_assert_true(
			lv2 == AimAssist.Level.PRO_NONE
			and assist.get_mode_id() == AimAssist.MODE_PRO_NONE
			and assist.get_level_name() == "职业盲打"
			and not assist.uses_physics_preview()
			and not assist.shows_spin_arrow(),
			"Cycle 2 -> PRO_NONE (职业盲打)"
		)
		var lv3 := assist.cycle_level()
		_assert_true(
			lv3 == AimAssist.Level.PHYSICS_LAB
			and assist.get_mode_id() == AimAssist.MODE_PHYSICS_LAB
			and assist.get_level_name() == "物理透视"
			and assist.uses_physics_preview()
			and assist.shows_spin_arrow(),
			"Cycle 3 -> PHYSICS_LAB (物理透视) with physics preview & spin arrow"
		)
		var lv4 := assist.cycle_level()
		_assert_true(
			lv4 == AimAssist.Level.GEOMETRIC_PRO
			and assist.get_mode_id() == AimAssist.MODE_GEOMETRIC_PRO
			and not assist.uses_physics_preview()
			and not assist.shows_spin_arrow(),
			"Cycle 4 -> GEOMETRIC_PRO (实战短线)"
		)

		# Verify default GEOMETRIC_PRO on sandbox_two_ball: neutral stub/ring/kiss, NO TargetPocketRing/cue_run/GhostBall, ZERO preview_shot calls!
		_pending_root.load_rack_preset("sandbox_two_ball")
		_pending_root.aim_yaw = PI * 0.25
		var cue_2: Vector3 = _pending_root.ball_manager.get_ball_position(0)
		_pending_root.sim_bridge.reset_preview_counts()
		assist.update_overlay(cue_2, PI * 0.25, _pending_root.sim_bridge, _pending_root.current_state, _pending_root.build_shot_input(3.0))
		_assert_true(
			_pending_root.sim_bridge.realtime_aim_preview_count == 0
			and not assist.is_ghost_visible()
			and assist.get_layer_mesh("aim_beam").get_surface_count() > 0
			and assist.get_layer_mesh("ghost_ring").get_surface_count() > 0
			and assist.get_layer_mesh("kiss_dot").get_surface_count() > 0
			and assist.get_layer_mesh("obj_arrow").get_surface_count() > 0
			and assist.get_layer_mesh("pocket_ring").get_surface_count() == 0
			and assist.get_layer_mesh("cue_run").get_surface_count() == 0,
			"GEOMETRIC_PRO renders neutral short stub with zero preview_shot, no GhostBall, no TargetPocketRing, no cue_run"
		)

		# Verify SIGHT_LINE mode renders ONLY aim_beam (zero preview_shot).
		assist.set_mode_id(AimAssist.MODE_SIGHT_LINE)
		assist.update_overlay(cue_2, PI * 0.25, _pending_root.sim_bridge, _pending_root.current_state, _pending_root.build_shot_input(3.0))
		_assert_true(
			_pending_root.sim_bridge.realtime_aim_preview_count == 0
			and assist.get_layer_mesh("aim_beam").get_surface_count() > 0
			and assist.get_layer_mesh("ghost_ring").get_surface_count() == 0
			and assist.get_layer_mesh("obj_arrow").get_surface_count() == 0
			and assist.get_layer_mesh("cue_run").get_surface_count() == 0
			and assist.get_layer_mesh("pocket_ring").get_surface_count() == 0
			and not assist.is_ghost_visible(),
			"SIGHT_LINE mode renders aim_beam only with zero preview_shot"
		)

		# Verify PRO_NONE mode renders completely empty (zero preview_shot).
		assist.set_mode_id(AimAssist.MODE_PRO_NONE)
		assist.update_overlay(cue_2, PI * 0.25, _pending_root.sim_bridge, _pending_root.current_state, _pending_root.build_shot_input(3.0))
		var pro_none_empty := not assist.is_ghost_visible()
		for pnk in ["aim_beam", "ghost_ring", "kiss_dot", "obj_arrow", "obj_head", "pocket_ring", "cue_run", "tangent", "straight_ref"]:
			if assist.get_layer_mesh(pnk).get_surface_count() != 0:
				pro_none_empty = false
		_assert_true(
			_pending_root.sim_bridge.realtime_aim_preview_count == 0 and pro_none_empty,
			"PRO_NONE mode renders zero layers with zero preview_shot"
		)

		# Verify PHYSICS_LAB mode renders full 7 layers + Fresnel GhostBall + TargetPocketRing on zero-spin pocket shot.
		assist.set_mode_id(AimAssist.MODE_PHYSICS_LAB)
		assist.update_overlay(cue_2, PI * 0.25, _pending_root.sim_bridge, _pending_root.current_state, _pending_root.build_shot_input(3.0))
		_assert_true(assist.is_ghost_visible(), "PHYSICS_LAB shows Fresnel GhostBall on sandbox_two_ball")
		var pocket_ring_m := assist.get_layer_mesh("pocket_ring")
		_assert_true(pocket_ring_m != null and pocket_ring_m.get_surface_count() > 0, "PHYSICS_LAB renders TargetPocketRing when object ball pockets")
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
		_assert_true(all_layers_valid and nan_count == 0, "All 7 PHYSICS_LAB ribbon/marker layers emit valid non-NaN triangle meshes on sandbox_two_ball (nans=%d)" % nan_count)
		# Verify PHYSICS_LAB mode emits 90-deg tangent + straight cue-axis reference when side spin active.
		var spin_shot: Dictionary = _pending_root.build_shot_input(3.0)
		spin_shot["tip_x"] = 0.35
		assist.update_overlay(cue_2, PI * 0.25, _pending_root.sim_bridge, _pending_root.current_state, spin_shot)
		var tan_m := assist.get_layer_mesh("tangent")
		var ref_m := assist.get_layer_mesh("straight_ref")
		_assert_true(tan_m != null and tan_m.get_surface_count() > 0, "PHYSICS_LAB mode renders 90-deg tangent indicator")
		_assert_true(ref_m != null and ref_m.get_surface_count() > 0, "PHYSICS_LAB mode renders straight cue-axis reference when side spin active")

		# Verify chinese_8ball 16-ball rack break in PHYSICS_LAB truncates post-contact cue path cleanly (no spaghetti!).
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
		assist.set_mode_id(AimAssist.MODE_GEOMETRIC_PRO)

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
			rprobe != null and not rprobe.box_projection and rprobe.ambient_mode == ReflectionProbe.AMBIENT_DISABLED and rprobe.update_mode == ReflectionProbe.UPDATE_ONCE,
			"TableBuilder has table-scoped ReflectionProbe (box_projection=false, AMBIENT_DISABLED, UPDATE_ONCE)"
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
				v_expected == 89 and v_loaded == v_expected and v_missing.is_empty(),
				"All %d OGG voice samples (54 coach + 13 callout + 12 PVE + 10 LAN PVP) loaded cleanly (got %d, missing=%s)" % [v_expected, v_loaded, str(v_missing)]
			)
			var pvp_clips: Array[String] = [
				"pvp_your_turn_1", "pvp_your_turn_2", "pvp_your_turn_3", "pvp_your_turn_bih",
				"pvp_opp_turn_1", "pvp_opp_turn_2",
				"pvp_match_start_you", "pvp_match_start_opp",
				"pvp_win", "pvp_lose",
			]
			var pvp_missing: Array[String] = []
			for pcid in pvp_clips:
				if not vm._clips.has(pcid):
					pvp_missing.append(pcid)
			_assert_true(
				pvp_missing.is_empty(),
				"All 10 pvp_*.ogg clips loaded into VoiceManager (missing=%s)" % str(pvp_missing)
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
			_assert_true(
				vm.play_pvp_match_start(true) and vm.last_played_id == "pvp_match_start_you"
				and vm.play_pvp_match_start(false) and vm.last_played_id == "pvp_match_start_opp"
				and vm.play_pvp_your_turn(false) and VoiceManager.PVP_YOUR_TURN_POOL.has(vm.last_played_id)
				and vm.play_pvp_your_turn(true) and vm.last_played_id == "pvp_your_turn_bih"
				and vm.queue_pvp_your_turn(false) and VoiceManager.PVP_YOUR_TURN_POOL.has(vm.last_played_id)
				and vm.queue_pvp_your_turn(true) and vm.last_played_id == "pvp_your_turn_bih"
				and vm.play_pvp_opp_turn() and VoiceManager.PVP_OPP_TURN_POOL.has(vm.last_played_id)
				and vm.queue_pvp_opp_turn() and VoiceManager.PVP_OPP_TURN_POOL.has(vm.last_played_id)
				and vm.play_pvp_result(true) and vm.last_played_id == "pvp_win"
				and vm.play_pvp_result(false) and vm.last_played_id == "pvp_lose",
				"All VoiceManager PVP methods route cleanly (match_start, your_turn, your_turn_bih, queue_*, opp_turn, result)"
			)

			# Aiming idle nudge fires after advancing _aim_idle_timer past 20s.
			_pending_root._reset_aim_idle_timer()
			_pending_root._aim_idle_timer = 19.95
			vm.last_played_id = ""
			_pending_root._process(0.1)
			_assert_true(
				_pending_root._idle_nudge_count == 1 and VoiceManager.IDLE_POOL.has(vm.last_played_id),
				"Aiming idle nudge fires cleanly after 20s (count=%d, clip=%s)" % [_pending_root._idle_nudge_count, vm.last_played_id]
			)

			# Verify SettingsMenu Audio tab builds cleanly with all 13 controls (incl. BGM, Dynamic Hot BGM, Lobby Vocal Theme & Haptics).
			var audio_page: Control = smenu._tab_pages[3]
			_assert_true(
				audio_page.get_child_count() == 13
				and smenu._slider_groups.has("master_volume")
				and smenu._slider_groups.has("sfx_volume")
				and smenu._slider_groups.has("roll_volume")
				and smenu._slider_groups.has("voice_volume")
				and smenu._slider_groups.has("music_volume")
				and smenu._option_groups.has("voice_enabled")
				and smenu._option_groups.has("voice_space")
				and smenu._option_groups.has("music_enabled")
				and smenu._option_groups.has("dynamic_hot_music")
				and smenu._option_groups.has("lobby_theme_mode")
				and smenu._option_groups.has("haptics_strength")
				and smenu._option_groups.has("haptics_roll_enabled"),
				"SettingsMenu Audio tab contains all 13 audio/voice/BGM/dynamic/lobby/haptics controls (rows=%d)" % audio_page.get_child_count()
			)

		# ------------------------------------------------------------------
		# 14. MobileControls, InputRouter & Cross-Platform Adaptation Audit
		# ------------------------------------------------------------------
		print("--- MobileControls, InputRouter & Cross-Platform Audit ---")
		var mc: MobileControls = _pending_root.mobile_ctrl
		var ir: InputRouter = _pending_root.input_router
		_assert_true(mc != null and mc.layer == 6, "main.tscn has MobileControls child node on CanvasLayer 6")
		_assert_true(ir != null, "main.tscn has InputRouter intermediate adapter node")
		_assert_true(
			not _pending_root.is_mobile_mode
			and not mc.is_active()
			and not _pending_root.hud.is_mobile_compact()
			and ir.get_source_mode() == InputRouter.SourceMode.DESKTOP,
			"Desktop boots cleanly in DESKTOP mode with MobileControls inactive and full PC HUD"
		)

		# Switch into Mobile Mode cleanly in Free-Play.
		_pending_root.enter_free_play()
		_pending_root.set_mobile_mode(true)
		_assert_true(
			_pending_root.is_mobile_mode
			and mc.is_active()
			and _pending_root.hud.is_mobile_compact()
			and ir.get_source_mode() == InputRouter.SourceMode.MOBILE
			and not _pending_root.hud._top_left_panel.visible
			and not _pending_root.hud._help_panel.visible
			and not _pending_root.hud._bottom_center_panel.visible
			and not _pending_root.hud._bottom_right_panel.visible,
			"set_mobile_mode(true) activates MobileControls, switches InputRouter to MOBILE, and hides desktop-only HUD panels"
		)
		_assert_true(
			mc._btn_preset.visible and mc._btn_bih.visible and not mc._btn_stages.visible and not mc._btn_coach.visible,
			"MobileControls shows Free-Play top buttons and hides Challenge buttons in Free-Play"
		)

		# Verify InputRouter isolates desktop mouse input while in MOBILE mode.
		var pre_iso_yaw: float = _pending_root.aim_yaw
		var pre_iso_dist: float = _pending_root.camera_rig.aim_distance
		var mb_down := InputEventMouseButton.new()
		mb_down.button_index = MOUSE_BUTTON_LEFT
		mb_down.pressed = true
		_pending_root._unhandled_input(mb_down)
		var mm_drag := InputEventMouseMotion.new()
		mm_drag.relative = Vector2(120.0, 0.0)
		_pending_root._unhandled_input(mm_drag)
		var mw_up := InputEventMouseButton.new()
		mw_up.button_index = MOUSE_BUTTON_WHEEL_UP
		mw_up.pressed = true
		_pending_root._unhandled_input(mw_up)
		_assert_true(
			is_equal_approx(_pending_root.aim_yaw, pre_iso_yaw)
			and is_equal_approx(_pending_root.camera_rig.aim_distance, pre_iso_dist),
			"InputRouter blocks desktop mouse input while active source is MOBILE"
		)

		# Verify cycle_free_preset cycles chinese_8ball -> practice_cuts -> sandbox_two_ball.
		_assert_true(_pending_root.free_play_mode.active_preset == "chinese_8ball", "Free-Play starts on chinese_8ball")
		mc.action_requested.emit("cycle_free_preset")
		_assert_true(_pending_root.free_play_mode.active_preset == "practice_cuts", "cycle_free_preset advances to practice_cuts")
		mc.action_requested.emit("cycle_free_preset")
		_assert_true(_pending_root.free_play_mode.active_preset == "sandbox_two_ball", "cycle_free_preset advances to sandbox_two_ball")

		# Verify Vernier fine-aim wheel routes cleanly via InputRouter to aim_yaw.
		var yaw_before_vernier: float = _pending_root.aim_yaw
		mc.simulate_vernier_drag(100.0)
		var expected_yaw := yaw_before_vernier + 100.0 * MobileControls.VERNIER_YAW_SENS
		_assert_true(
			is_equal_approx(_pending_root.aim_yaw, expected_yaw),
			"Vernier fine-aim updates aim_yaw accurately via InputRouter (got %.5f, expected %.5f)" % [_pending_root.aim_yaw, expected_yaw]
		)

		# Verify real Godot InputEventScreenTouch + InputEventScreenDrag routing on Vernier, PowerGauge swipe-left-to-cancel, and 2-finger pinch zoom.
		var v_center := mc._vernier.get_global_rect().get_center()
		var yaw_pre_touch: float = _pending_root.aim_yaw
		var vt0 := InputEventScreenTouch.new()
		vt0.index = 0
		vt0.pressed = true
		vt0.position = v_center
		mc._input(vt0)
		var vd0 := InputEventScreenDrag.new()
		vd0.index = 0
		vd0.position = v_center + Vector2(0.0, 40.0)
		vd0.relative = Vector2(0.0, 40.0)
		mc._input(vd0)
		var vt1 := InputEventScreenTouch.new()
		vt1.index = 0
		vt1.pressed = false
		vt1.position = v_center + Vector2(0.0, 40.0)
		mc._input(vt1)
		_assert_true(
			is_equal_approx(_pending_root.aim_yaw, yaw_pre_touch + 40.0 * MobileControls.VERNIER_YAW_SENS),
			"Real InputEventScreenTouch/Drag on VernierWheel updates aim_yaw cleanly"
		)

		# Power gauge out-of-bounds swipe-left-to-cancel via real ScreenTouch/Drag.
		var pg_start := mc._power_gauge.get_global_rect().get_center()
		var pt0 := InputEventScreenTouch.new()
		pt0.index = 0
		pt0.pressed = true
		pt0.position = pg_start
		mc._input(pt0)
		var pd_pull := InputEventScreenDrag.new()
		pd_pull.index = 0
		pd_pull.position = pg_start + Vector2(0.0, 120.0)
		mc._input(pd_pull)
		_assert_true(_pending_root.phase == _pending_root.PlayPhase.CHARGING and mc._cancel_badge.visible, "Real ScreenDrag on PullPowerGauge enters CHARGING and reveals cancel badge")
		var pd_cancel := InputEventScreenDrag.new()
		pd_cancel.index = 0
		pd_cancel.position = pg_start + Vector2(-88.0, 120.0)
		mc._input(pd_cancel)
		var pt1 := InputEventScreenTouch.new()
		pt1.index = 0
		pt1.pressed = false
		pt1.position = pg_start + Vector2(-88.0, 120.0)
		mc._input(pt1)
		_assert_true(
			_pending_root.phase == _pending_root.PlayPhase.AIMING and not mc._cancel_badge.visible,
			"Real out-of-bounds left swipe on PullPowerGauge cancels charge cleanly"
		)

		# Open-table 2-finger pinch zoom via real ScreenTouch/Drag.
		var dist_pre_pinch: float = _pending_root.camera_rig.aim_distance
		var ot0 := InputEventScreenTouch.new()
		ot0.index = 0
		ot0.pressed = true
		ot0.position = Vector2(600.0, 400.0)
		mc._unhandled_input(ot0)
		var ot1 := InputEventScreenTouch.new()
		ot1.index = 1
		ot1.pressed = true
		ot1.position = Vector2(800.0, 400.0)
		mc._unhandled_input(ot1)
		var od1 := InputEventScreenDrag.new()
		od1.index = 1
		od1.position = Vector2(900.0, 400.0)
		mc._unhandled_input(od1)
		ot0.pressed = false
		mc._unhandled_input(ot0)
		ot1.pressed = false
		mc._unhandled_input(ot1)
		_assert_true(
			_pending_root.camera_rig.aim_distance < dist_pre_pinch - 0.05,
			"Real 2-finger open-table pinch zooms CameraRig cleanly (%.2f -> %.2f)" % [dist_pre_pinch, _pending_root.camera_rig.aim_distance]
		)

		# Verify Spin & Elevation Popover opens, updates tip_x/tip_y & elevation, resets, and closes.
		mc.open_spin_popover()
		_assert_true(mc.is_spin_popover_open(), "Spin & Elevation popover opens cleanly")
		mc._popover_strike_pad.tip_edited.emit(0.32, -0.24)
		mc.elevation_changed.emit(18.0)
		_assert_true(
			is_equal_approx(_pending_root.tip_x, 0.32)
			and is_equal_approx(_pending_root.tip_y, -0.24)
			and is_equal_approx(_pending_root.user_elevation_deg, 18.0),
			"Spin popover updates tip_x/tip_y and user_elevation_deg cleanly via InputRouter"
		)
		mc.tip_reset_requested.emit()
		_assert_true(
			is_equal_approx(_pending_root.tip_x, 0.0) and is_equal_approx(_pending_root.tip_y, 0.0),
			"Spin popover reset returns tip_x/tip_y to (0, 0)"
		)
		mc.close_spin_popover()
		_assert_true(not mc.is_spin_popover_open(), "Spin & Elevation popover closes cleanly")

		# Verify Ball-in-Hand bar visibility & cancel flow on mobile.
		mc.action_requested.emit("ball_in_hand")
		_assert_true(
			_pending_root.phase == _pending_root.PlayPhase.BALL_IN_HAND
			and mc._bih_bar.visible
			and not mc._vernier.visible
			and not mc._right_shoot_box.visible,
			"Mobile Ball-in-Hand shows confirmation bar and hides aiming widgets"
		)
		mc.bih_cancel_requested.emit()
		_assert_true(
			_pending_root.phase == _pending_root.PlayPhase.AIMING
			and not mc._bih_bar.visible
			and mc._vernier.visible
			and mc._right_shoot_box.visible,
			"Mobile Ball-in-Hand cancel returns cleanly to AIMING"
		)

		# Verify Pull-Back Power Gauge drag + cancel returns to AIMING without firing.
		_pending_root.aim_yaw = PI * 0.25
		var shots_before_cancel: int = _pending_root.active_mode.shot_count
		mc.simulate_power_drag(0.55, true, true)
		_assert_true(
			_pending_root.phase == _pending_root.PlayPhase.AIMING
			and _pending_root.active_mode.shot_count == shots_before_cancel,
			"Power gauge drag+cancel returns cleanly to AIMING without firing"
		)

		# Verify Pull-Back Power Gauge drag + release fires a real C++ shot and hides aiming controls during roll.
		mc.simulate_power_drag(0.45, false, true)
		_assert_true(
			_pending_root.phase == _pending_root.PlayPhase.SIMULATING
			and _pending_root.sim_bridge.get_last_shot_duration() > 0.1
			and not mc._vernier.visible
			and not mc._right_shoot_box.visible,
			"Power gauge drag+release fires real C++ shot and hides aiming bars while rolling"
		)

		# Verify Challenge Sand-Table briefing hides mobile aiming controls & solo mode shows Challenge buttons.
		_pending_root.start_challenge_stage(0, true)
		_assert_true(
			not mc._root.visible and not mc._vernier.visible,
			"MobileControls hides cleanly during Challenge Sand-Table briefing"
		)
		_pending_root.start_challenge_solo()
		_assert_true(
			mc._root.visible
			and mc._vernier.visible
			and mc._right_shoot_box.visible
			and mc._btn_stages.visible
			and mc._btn_coach.visible
			and not mc._btn_preset.visible
			and not mc._btn_bih.visible,
			"MobileControls shows Challenge buttons & aiming widgets in Challenge solo play"
		)

		# Verify set_mobile_mode(false) restores desktop mode cleanly with zero residual state.
		_pending_root.enter_free_play()
		_pending_root.set_mobile_mode(false)
		_assert_true(
			not _pending_root.is_mobile_mode
			and not mc.is_active()
			and not _pending_root.hud.is_mobile_compact()
			and ir.get_source_mode() == InputRouter.SourceMode.DESKTOP
			and _pending_root.hud._top_left_panel.visible
			and _pending_root.hud._bottom_center_panel.visible
			and _pending_root.hud._bottom_right_panel.visible,
			"set_mobile_mode(false) cleanly restores full desktop HUD and InputRouter DESKTOP mode"
		)

		# ------------------------------------------------------------------
		# 15. CrashDiag & CrashReportModal Isolated Audit
		# ------------------------------------------------------------------
		print("--- CrashDiag & CrashReportModal Audit ---")
		var diag_dir := "user://test_crash_diag"
		var diag_global := ProjectSettings.globalize_path(diag_dir)
		DirAccess.make_dir_recursive_absolute(diag_global)

		# Session 1: simulate a pocket-drop crash (no CLEAN_EXIT + mock native_crash.log).
		var s1_crashed := CrashDiag.begin_session(null, diag_dir)
		_assert_true(not s1_crashed, "CrashDiag fresh session 1 detects no prior crash")
		CrashDiag.mark("EVENT_POCKET", "ball=1,pocket=5")
		CrashDiag.close_trace_file()
		var mock_native := FileAccess.open(diag_dir + "/native_crash.log", FileAccess.WRITE)
		_assert_true(mock_native != null, "Mock native_crash.log created in isolated dir")
		if mock_native != null:
			mock_native.store_string("SIGNAL 11 (SIGSEGV) fault_addr=0xdeadbeef\n#0 pc 0x0001234 libbilliards_gdext.so\n")
			mock_native.flush()
			mock_native.close()

		# Session 2: detects crash, archives native backtrace & breadcrumbs, clears native_crash.log.
		var s2_crashed := CrashDiag.begin_session(null, diag_dir)
		_assert_true(s2_crashed and CrashDiag.has_unread_crash(), "CrashDiag session 2 detects prior crash & sets unread flag")
		var diag_report := CrashDiag.get_display_report()
		_assert_true(
			diag_report.contains("EVENT_POCKET")
			and diag_report.contains("ball=1,pocket=5")
			and diag_report.contains("SIGSEGV")
			and diag_report.contains("libbilliards_gdext.so"),
			"CrashDiag report includes both EVENT_POCKET breadcrumb and native SIGSEGV backtrace"
		)
		_assert_true(not FileAccess.file_exists(diag_dir + "/native_crash.log"), "CrashDiag archives and removes native_crash.log after crash detection")

		# Verify CrashReportModal opens, renders report, copies cleanly (headless-safe), and closes.
		var cmodal: CrashReportModal = _pending_root.crash_modal
		_assert_true(cmodal != null and cmodal.layer == 20, "main.tscn has CrashReportModal on CanvasLayer 20")
		if cmodal != null:
			cmodal.open(diag_report, true)
			_assert_true(cmodal.is_open() and cmodal._text_edit.text.contains("EVENT_POCKET"), "CrashReportModal opens and displays diagnostic report")
			cmodal._on_copy_pressed()
			_assert_true(cmodal._status_lbl.text.contains("已"), "CrashReportModal copy action sets feedback status")
			cmodal.close()
			_assert_true(not cmodal.is_open() and not CrashDiag.has_unread_crash(), "CrashReportModal closes cleanly and clears unread crash flag")

		# Session 3: after CLEAN_EXIT, session 3 must NOT falsely report a crash.
		CrashDiag.mark_lifecycle("CLEAN_EXIT")
		var s3_crashed := CrashDiag.begin_session(null, diag_dir)
		_assert_true(not s3_crashed and not CrashDiag.has_unread_crash(), "CrashDiag session 3 after CLEAN_EXIT reports no crash")
		CrashDiag.close_trace_file()
		CrashDiag._session_active = false

		# Clean up isolated crash diagnostics test directory.
		for fname in ["crash_trace.log", "native_crash.log", "last_crash_report.txt"]:
			var fp := ProjectSettings.globalize_path(diag_dir + "/" + fname)
			if FileAccess.file_exists(fp):
				DirAccess.remove_absolute(fp)
		DirAccess.remove_absolute(diag_global)

		# ------------------------------------------------------------------
		# 16. MusicManager Lounge Jazz BGM Audit
		# ------------------------------------------------------------------
		print("--- MusicManager Lounge Jazz BGM Audit ---")
		var mm: MusicManager = _pending_root.music
		_assert_true(mm != null, "main.tscn has MusicManager child node")
		if mm != null:
			var m_loaded: int = mm.get_loaded_track_count()
			var m_expected: int = mm.get_expected_track_count()
			var m_missing: Array[String] = mm.get_missing_tracks()
			_assert_true(
				m_expected == 4 and m_loaded == m_expected and m_missing.is_empty(),
				"All %d OGG BGM tracks loaded cleanly (got %d, missing=%s)" % [m_expected, m_loaded, str(m_missing)]
			)
			var all_non_loop := true
			for st_var in mm._streams:
				if st_var is AudioStreamOggVorbis and (st_var as AudioStreamOggVorbis).loop:
					all_non_loop = false
			_assert_true(all_non_loop, "All 4 loaded AudioStreamOggVorbis BGM tracks have loop == false")

			# Starts on velvet_break.
			var first_info: Dictionary = mm.get_current_track_info()
			_assert_true(
				str(first_info.get("id", "")) == "velvet_break"
				and mm.get_current_track_display() == "丝绒夜幕 · 醇厚萨克斯 (Velvet Break - Late Night Sax)",
				"MusicManager starts on velvet_break (%s)" % mm.get_current_track_display()
			)

			# Zero missing NotoSansSC glyphs across all 4 new Lounge track Chinese titles.
			var lounge_glyph_missing := 0
			for trk_entry in MusicManager.TRACKS:
				lounge_glyph_missing += UiFont.find_missing_chars(str(trk_entry.get("title_cn", ""))).size()
			_assert_true(
				lounge_glyph_missing == 0,
				"All 4 TRACKS Chinese titles have 0 missing NotoSansSC glyphs (missing=%d)" % lounge_glyph_missing
			)

			# Verify track_changed signal, 4 unique tracks per cycle, and zero back-to-back repeats across wrap.
			var sig_count := [0]
			var on_trk := func(_info: Dictionary) -> void: sig_count[0] += 1
			mm.track_changed.connect(on_trk)

			var cycle1_seen: Dictionary = {str(first_info.get("id", "")): true}
			var prev_id := str(first_info.get("id", ""))
			var no_repeat := true
			for _k in range(4):
				var next_info: Dictionary = mm.next_track()
				var nid := str(next_info.get("id", ""))
				if nid == prev_id:
					no_repeat = false
				if _k < 3:
					cycle1_seen[nid] = true
				prev_id = nid
			mm.track_changed.disconnect(on_trk)
			_assert_true(
				cycle1_seen.size() == 4 and no_repeat and sig_count[0] == 4,
				"4 consecutive next_track() calls cover all 4 unique tracks with zero back-to-back repeats & emit track_changed x4 (unique=%d, no_repeat=%s, emits=%d)" % [cycle1_seen.size(), str(no_repeat), sig_count[0]]
			)

			# Music settings persist cleanly without mutating graphics preset ('ultra').
			gset.apply_preset("ultra")
			gset.set_value("music_enabled", false)
			gset.set_value("music_volume", 0.30)
			gmgr.apply_all(gset)
			var m_cfg_off: Dictionary = mm.get_music_settings()
			_assert_true(
				gset.preset == "ultra"
				and not bool(m_cfg_off.get("enabled", true))
				and is_equal_approx(float(m_cfg_off.get("volume", -1.0)), 0.30),
				"Music settings sync cleanly without altering 'ultra' preset"
			)
			_assert_true(gset.save_settings(), "GraphicsSettings saves music settings to isolated JSON")
			var gset_m_reload := GraphicsSettings.new(TEST_GFX_PATH)
			_assert_true(
				gset_m_reload.preset == "ultra"
				and not gset_m_reload.music_enabled
				and is_equal_approx(gset_m_reload.music_volume, 0.30),
				"GraphicsSettings reloads music settings without altering 'ultra' preset"
			)

			# Voice ducking ramp down (fast dip) and gentle release in _process().
			mm.set_voice_ducking(true)
			_assert_true(mm.is_voice_ducking(), "set_voice_ducking(true) sets ducking state")
			mm._process(0.1)
			var duck_mid_down := mm.get_duck_db()
			_assert_true(duck_mid_down < -2.0 and duck_mid_down > -7.6, "Voice ducking dips fast in _process(0.1) (got %.2f dB)" % duck_mid_down)
			mm._process(0.5)
			_assert_true(is_equal_approx(mm.get_duck_db(), -7.5), "Voice ducking settles at -7.5 dB (got %.2f dB)" % mm.get_duck_db())

			mm.set_voice_ducking(false)
			_assert_true(not mm.is_voice_ducking(), "set_voice_ducking(false) clears ducking state")
			mm._process(0.1)
			var duck_mid_up := mm.get_duck_db()
			_assert_true(duck_mid_up > -7.5 and duck_mid_up < -5.5, "Voice ducking releases gently in _process(0.1) (got %.2f dB)" % duck_mid_up)
			mm._process(1.0)
			_assert_true(is_equal_approx(mm.get_duck_db(), 0.0), "Voice ducking returns cleanly to 0.0 dB (got %.2f dB)" % mm.get_duck_db())

			# App pause/resume lifecycle state.
			mm.set_app_paused(true)
			_assert_true(mm.is_app_paused(), "set_app_paused(true) pauses MusicManager state")
			mm.set_app_paused(false)
			_assert_true(not mm.is_app_paused(), "set_app_paused(false) resumes MusicManager state")

			# settings_menu.next_music_requested re-enables music, advances track, and updates label & banner.
			var pre_skip_id := str(mm.get_current_track_info().get("id", ""))
			smenu.next_music_requested.emit()
			var post_skip_id := str(mm.get_current_track_info().get("id", ""))
			_assert_true(
				gset.music_enabled
				and post_skip_id != pre_skip_id
				and smenu._music_track_lbl.text == mm.get_current_track_display()
				and _pending_root.hud._banner_label.text.contains("正在播放"),
				"settings_menu.next_music_requested re-enables BGM, skips track, updates label & banner"
			)

			# KEY_N routes cleanly via InputRouter -> next_music.
			var pre_n_id := str(mm.get_current_track_info().get("id", ""))
			var n_ev := InputEventKey.new()
			n_ev.keycode = KEY_N
			n_ev.pressed = true
			_pending_root._unhandled_input(n_ev)
			var post_n_id := str(mm.get_current_track_info().get("id", ""))
			_assert_true(
				post_n_id != pre_n_id and _pending_root.hud._banner_label.text.contains("正在播放"),
				"KEY_N skips to next BGM track and shows banner (%s -> %s)" % [pre_n_id, post_n_id]
			)

			# Restore music defaults for clean teardown.
			gset.set_value("music_enabled", true)
			gset.set_value("music_volume", 0.45)
			gmgr.apply_all(gset)

		# ------------------------------------------------------------------
		# 17. Mobile + Desktop GPU/CPU Performance Optimization Audit
		# ------------------------------------------------------------------
		print("--- Section 17: GPU + CPU Performance Optimization Audit ---")

		# 17a. VfxManager uses CPUParticles3D exclusively (zero GPUParticles3D compute passes)
		# and enforces burst rate-limiting without breaking normal emission.
		var vfx_cpu_count := 0
		var vfx_gpu_count := 0
		for vchild in _pending_root.vfx.get_children():
			if vchild is CPUParticles3D:
				vfx_cpu_count += 1
			elif vchild is GPUParticles3D:
				vfx_gpu_count += 1
		_assert_true(
			vfx_gpu_count == 0 and vfx_cpu_count == 13,
			"VfxManager uses CPUParticles3D exclusively including CueFirePlume & CueFireBurst (cpu=%d, gpu=%d)" % [vfx_cpu_count, vfx_gpu_count]
		)
		_pending_root.vfx.set_vfx_enabled(true)
		_pending_root.vfx._recent_impact_times_ms.clear()
		_pending_root.vfx._last_impact_emit_ms = -1000
		_pending_root.vfx._last_impact_impulse = 0.0
		var burst_base: int = _pending_root.vfx.total_impact_emissions
		for bi in range(6):
			_pending_root.vfx.emit_impact_burst(Vector3(0.1 * float(bi), 0.03, 0.0), 0.60 + 0.10 * float(bi))
		var burst_delta: int = _pending_root.vfx.total_impact_emissions - burst_base
		_assert_true(
			burst_delta == VfxManager.IMPACT_MAX_PER_WINDOW,
			"VfxManager impact burst window caps rapid multi-ball collisions cleanly (emitted=%d/%d)" % [burst_delta, VfxManager.IMPACT_MAX_PER_WINDOW]
		)

		# 17b. TableBuilder shadow caster pruning (non-ball static geometry OFF, Ball_0 ON).
		var tb: TableBuilder = _pending_root.table_builder
		var non_casters_ok := true
		for cname in ["RoomFloor", "StraightCushions", "RoundedJawArcs", "PocketNets", "LeatherCastings"]:
			var cnode := tb.get_node_or_null(cname) as GeometryInstance3D
			if cnode == null or cnode.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				non_casters_ok = false
				push_error("Expected SHADOW_CASTING_SETTING_OFF on TableBuilder/" + cname)
		var rails_root := tb.get_node_or_null("BallReturnRails")
		var rail_meshes := 0
		if rails_root != null:
			for rch in rails_root.get_children():
				if rch is GeometryInstance3D:
					rail_meshes += 1
					if (rch as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
						non_casters_ok = false
		var wells_node := tb.get_node_or_null("PocketWells")
		if wells_node != null:
			for wch in wells_node.get_children():
				if wch is GeometryInstance3D and (wch as GeometryInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					non_casters_ok = false
		var ball0_node := _pending_root.ball_manager.get_node_or_null("Ball_0") as GeometryInstance3D
		_assert_true(
			non_casters_ok and rail_meshes > 0 and ball0_node != null and ball0_node.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON,
			"TableBuilder prunes all non-ball shadow casters (rails=%d) while Ball_0 keeps SHADOW_CASTING_SETTING_ON" % rail_meshes
		)

		# 17c. BallManager packed AO + cloth.gdshader ball_ao_count tracks active visible ball count accurately.
		_pending_root.enter_free_play()
		_pending_root.load_rack_preset("sandbox_two_ball")
		var two_ao_count: int = _pending_root.ball_manager.get_ball_ao_active_count()
		var two_shader_count: int = int(tb._cloth_mat.get_shader_parameter("ball_ao_count"))
		var two_ao_arr: PackedVector4Array = _pending_root.ball_manager.get_ball_ao_array()
		var two_packed_ok := (two_ao_arr.size() == 16 and two_ao_arr[0].w > 0.5 and two_ao_arr[1].w > 0.5 and is_equal_approx(two_ao_arr[2].w, 0.0))
		_assert_true(
			two_ao_count == 2 and two_shader_count == 2 and two_packed_ok,
			"Packed contact AO reports ball_ao_count=2 on sandbox_two_ball (bm=%d, shader=%d)" % [two_ao_count, two_shader_count]
		)
		_pending_root.load_rack_preset("chinese_8ball")
		var full_ao_count: int = _pending_root.ball_manager.get_ball_ao_active_count()
		var full_shader_count: int = int(tb._cloth_mat.get_shader_parameter("ball_ao_count"))
		_assert_true(
			full_ao_count == 16 and full_shader_count == 16,
			"Packed contact AO reports ball_ao_count=16 on chinese_8ball (bm=%d, shader=%d)" % [full_ao_count, full_shader_count]
		)

		# 17d. GraphicsManager.compute_effective_3d_scale normalizes mobile 2K/OLED while leaving desktop 100% untouched.
		var mob_med_scale := GraphicsManager.compute_effective_3d_scale(0.85, Vector2i(3200, 1440), true)
		var desk_4k_scale := GraphicsManager.compute_effective_3d_scale(1.0, Vector2i(3840, 2160), false)
		_assert_true(
			mob_med_scale < 0.60 and absf(mob_med_scale - 0.566667) < 0.005,
			"Mobile 3200x1440 Medium effective 3D scale normalized to ~0.5667 (got %.4f)" % mob_med_scale
		)
		_assert_true(
			is_equal_approx(desk_4k_scale, 1.0),
			"Desktop 3840x2160 effective 3D scale remains exact 1.0 (got %.4f)" % desk_4k_scale
		)

		# 17e. ProceduralAudio cushion & jaw burst throttling caps spikes without blocking normal hits.
		var pa: ProceduralAudio = _pending_root.audio
		pa._recent_cushion_times_ms.clear()
		pa._last_cushion_time_ms = -1000
		pa._last_cushion_impulse = 0.0
		pa.play_cushion(0.60, Vector3.ZERO)
		var cush_after_one: int = pa._recent_cushion_times_ms.size()
		pa.play_cushion(0.35, Vector3.ZERO) # Weaker hit within 8ms -> dropped
		var cush_after_weak: int = pa._recent_cushion_times_ms.size()
		pa.play_cushion(0.80, Vector3.ZERO)
		pa.play_cushion(0.95, Vector3.ZERO)
		pa.play_cushion(1.10, Vector3.ZERO) # 4th hit in 25ms -> capped at 3
		var cush_after_burst: int = pa._recent_cushion_times_ms.size()
		_assert_true(
			cush_after_one == 1 and cush_after_weak == 1 and cush_after_burst == 3,
			"ProceduralAudio cushion burst limiter accepts normal hit, drops weaker echo, and caps at 3/25ms (1->%d, weak->%d, burst->%d)" % [cush_after_one, cush_after_weak, cush_after_burst]
		)

		pa._recent_jaw_times_ms.clear()
		pa._last_jaw_time_ms = -1000
		pa._last_jaw_impulse = 0.0
		pa.play_jaw(0.55, Vector3.ZERO)
		pa.play_jaw(0.30, Vector3.ZERO)
		pa.play_jaw(0.75, Vector3.ZERO)
		pa.play_jaw(0.90, Vector3.ZERO)
		pa.play_jaw(1.05, Vector3.ZERO)
		_assert_true(
			pa._recent_jaw_times_ms.size() == 3,
			"ProceduralAudio jaw burst limiter caps rapid multi-jaw collisions at 3/25ms (got %d)" % pa._recent_jaw_times_ms.size()
		)

		# 17f. CrashDiag buffered mark(..., false) archives cleanly on close_trace_file().
		var perf_diag_dir := "user://test_crash_diag_perf"
		var perf_diag_global := ProjectSettings.globalize_path(perf_diag_dir)
		DirAccess.make_dir_recursive_absolute(perf_diag_global)
		CrashDiag.begin_session(null, perf_diag_dir)
		CrashDiag.mark("BUFFERED_BREADCRUMB", "non_blocking=true", false)
		CrashDiag.close_trace_file()
		var buf_crashed := CrashDiag.begin_session(null, perf_diag_dir)
		var buf_report := CrashDiag.get_display_report()
		_assert_true(
			buf_crashed and buf_report.contains("BUFFERED_BREADCRUMB") and buf_report.contains("non_blocking=true"),
			"CrashDiag buffered mark() archives cleanly when close_trace_file() flushes"
		)
		CrashDiag.close_trace_file()
		CrashDiag._session_active = false
		for fname in ["crash_trace.log", "native_crash.log", "last_crash_report.txt"]:
			var fp := ProjectSettings.globalize_path(perf_diag_dir + "/" + fname)
			if FileAccess.file_exists(fp):
				DirAccess.remove_absolute(fp)
		DirAccess.remove_absolute(perf_diag_global)

		# 18. 3D Coach Avatar Rig, Animations, Reactions, Sightline Avoidance & Settings Toggle
		var coach: CoachAvatarController = _pending_root.coach_avatar
		_assert_true(coach != null and coach.is_loaded(), "3D CoachAvatarController loaded coach_avatar.glb cleanly")
		_assert_true(coach.get_skeleton_bone_count() == 23, "CoachAvatar Skeleton3D has 23 humanoid bones (got %d)" % coach.get_skeleton_bone_count())
		var anims := coach.get_available_animations()
		var has_core_anims := (
			anims.size() == 12
			and anims.has("idle_lounge") and anims.has("idle_watch") and anims.has("react_talk")
			and anims.has("react_cheer") and anims.has("react_tease") and anims.has("react_nudge")
			and anims.has("react_celebrate")
			and anims.has("walk_cycle") and anims.has("billiard_stance_enter")
			and anims.has("billiard_aim_stroke") and anims.has("billiard_shoot")
			and anims.has("billiard_stance_exit")
		)
		_assert_true(has_core_anims, "CoachAvatar exposes all 12 animation clips (7 lounge/reaction + 5 billiard, got %d)" % anims.size())
		coach.trigger_reaction("cheer")
		var cheer_anim := coach.get_current_animation()
		coach.trigger_reaction("tease")
		var tease_anim := coach.get_current_animation()
		coach.trigger_reaction("nudge")
		var nudge_anim := coach.get_current_animation()
		_assert_true(
			cheer_anim == "react_cheer" and tease_anim == "react_tease" and nudge_anim == "react_nudge",
			"CoachAvatar reaction state triggers react_cheer/react_tease/react_nudge cleanly (%s/%s/%s)" % [cheer_anim, tease_anim, nudge_anim]
		)
		# Verify automatic sightline repositioning away from obstructing camera at North-Right spot
		coach.set_app_context("aiming")
		coach.update_tracking(Vector3(0.35, 0.60, -1.40), Vector3(-0.4, 0.03, 0.0), 0.0, Vector3.ZERO, true)
		_assert_true(
			coach.get_active_spot_index() != 0,
			"CoachAvatar repositions away when camera occupies primary North-Right spot (spot=%d)" % coach.get_active_spot_index()
		)
		# Verify Settings toggle & persistence for show_coach_avatar without breaking preset detection
		var preset_before := gset.preset
		gset.set_value("show_coach_avatar", false)
		_pending_root.graphics_mgr.apply_all(gset)
		var off_ok := (not coach.is_avatar_enabled() and gset.preset == preset_before)
		gset.save_settings()
		var coach_gset_reload := GraphicsSettings.new(gset.get_save_path())
		var persist_ok := (coach_gset_reload.show_coach_avatar == false)
		gset.set_value("show_coach_avatar", true)
		_pending_root.graphics_mgr.apply_all(gset)
		_assert_true(
			off_ok and persist_ok and coach.is_avatar_enabled(),
			"show_coach_avatar setting toggles CoachAvatar cleanly, persists to JSON, and preserves preset"
		)

		# 18b. ReflectionProbe stays scoped to table (excludes 3D coach), disables box_projection/ambient spill,
		#      and re-bakes cleanly whenever cloth_theme changes between green and blue!
		tb.set_cloth_theme("green")
		var rp_green: ReflectionProbe = tb._reflection_probe
		tb.set_cloth_theme("blue")
		var rp_blue: ReflectionProbe = tb._reflection_probe
		_assert_true(
			rp_green != null and rp_blue != null and rp_blue != rp_green,
			"TableBuilder rebuilds ReflectionProbe on cloth_theme switch so cubemap never stays stale green"
		)
		_assert_true(
			not rp_blue.box_projection and rp_blue.ambient_mode == ReflectionProbe.AMBIENT_DISABLED and rp_blue.size.z < 2.0 and rp_blue.intensity <= 0.50,
			"ReflectionProbe disables box_projection & ambient override, keeps subtle intensity (%.2f), and excludes 3D coach (size.z=%.2f)" % [rp_blue.intensity, rp_blue.size.z]
		)

		# 19. Unified Bundled CJK Font (Zero-Tofu Audit) & Interactive Billiard Glossary Modal
		var ufont := UiFont.get_font_file()
		_assert_true(ufont != null, "UiFont loads bundled OFL NotoSansSC-Medium.otf cleanly")
		_assert_true(
			UiFont.has_char(0xFF08) and UiFont.has_char(0xFF09) and UiFont.find_missing_chars("齿轮摩擦（CIT）越会把目标球「带厚」").is_empty(),
			"UiFont natively maps U+FF08/U+FF09 and mixed Latin+CJK punctuation with zero tofu"
		)
		var all_gloss := BilliardGlossary.get_all_entries()
		_assert_true(all_gloss.size() >= 20, "BilliardGlossary provides >=20 deep slang & physics entries (got %d)" % all_gloss.size())
		var gloss_missing_total := 0
		var gloss_fields_ok := true
		for g_entry in all_gloss:
			for fkey in ["short_title", "title", "slang", "plain_meaning", "physics_deep_dive", "real_table_tip"]:
				var txt := str(g_entry.get(fkey, ""))
				if txt.is_empty():
					gloss_fields_ok = false
				gloss_missing_total += UiFont.find_missing_chars(txt).size()
		var stage_gloss_ok := true
		for st_dict in ChallengeCatalog.get_all_stages():
			var gids: Array = st_dict.get("glossary_ids", [])
			if gids.is_empty() or BilliardGlossary.get_entries_for_ids(gids).size() != gids.size():
				stage_gloss_ok = false
			for skey in ["tier_label", "title", "skill_tag", "story_hook", "coach_recipe"]:
				gloss_missing_total += UiFont.find_missing_chars(str(st_dict.get(skey, ""))).size()
		_assert_true(
			gloss_fields_ok and stage_gloss_ok and gloss_missing_total == 0,
			"All 15 stages & %d glossary entries resolve cleanly with 0 missing glyphs in NotoSansSC" % all_gloss.size()
		)
		var gmodal: GlossaryModal = _pending_root.glossary_modal
		_assert_true(gmodal != null and not gmodal.is_open(), "GlossaryModal mounted cleanly and closed initially")
		_pending_root.start_challenge_stage(5, true) # L6 (thin_thick + cit_throw)
		_pending_root.open_stage_glossary(["thin_thick", "cit_throw"], "cit_throw")
		var opened_stage_ok := (gmodal.is_open() and gmodal.get_active_term_id() == "cit_throw" and not gmodal.is_encyclopedia_mode())
		_pending_root.open_glossary_encyclopedia("running_english")
		var opened_enc_ok := (gmodal.is_open() and gmodal.is_encyclopedia_mode() and gmodal.get_active_term_id() == "running_english")
		gmodal.close()
		_assert_true(
			opened_stage_ok and opened_enc_ok and not gmodal.is_open(),
			"GlossaryModal opens focused on L6 CIT term, switches to Encyclopedia mode, and closes cleanly"
		)

		# ------------------------------------------------------------------
		# 20. Forza Shot Callouts, Multi-Pot Cascade, NBA-Jam Fireball Combo
		#     & Strict Two-Stage Sequential Announcer -> Coach Voice Queue
		# ------------------------------------------------------------------
		print("--- Section 20: Shot Callouts, Hot-Hand Fireball & Two-Stage Voice Queue ---")
		var sc_hud: ShotCalloutHud = _pending_root.shot_callout_hud
		_assert_true(sc_hud != null and sc_hud.layer == 8, "main.tscn mounts ShotCalloutHud cleanly on CanvasLayer 8")

		# 20a. Pure-rules ShotCalloutClassifier covers all 9 pot modes + scratch + multi-pot!
		var sum_clean := {"events": [
			{"time": 0.20, "type": "ball_ball", "ball_a": 0, "ball_b": 1},
			{"time": 0.65, "type": "ball_pocketed", "ball_a": 1, "pocket_index": 2},
		]}
		var c_clean := ShotCalloutClassifier.classify_pocket_event(sum_clean, 1, 2, 0.65, {}, false, 1)
		_assert_true(c_clean["kind"] == "clean_swish" and c_clean["title"] == "空心入袋" and c_clean["voice_id"] == "callout_clean_swish", "Classifier detects clean_swish (%s)" % str(c_clean["kind"]))

		var sum_kiss := {"events": [
			{"time": 0.20, "type": "ball_ball", "ball_a": 0, "ball_b": 2},
			{"time": 0.58, "type": "ball_jaw", "ball_a": 2},
			{"time": 0.68, "type": "ball_pocketed", "ball_a": 2, "pocket_index": 0},
		]}
		var c_kiss := ShotCalloutClassifier.classify_pocket_event(sum_kiss, 2, 0, 0.68, {}, false, 1)
		_assert_true(c_kiss["kind"] == "jaw_kiss" and c_kiss["voice_id"] == "callout_jaw_kiss", "Classifier detects jaw_kiss (%s)" % str(c_kiss["kind"]))

		var sum_rattle := {"events": [
			{"time": 0.20, "type": "ball_ball", "ball_a": 0, "ball_b": 3},
			{"time": 0.55, "type": "ball_jaw", "ball_a": 3},
			{"time": 0.62, "type": "ball_jaw", "ball_a": 3},
			{"time": 0.72, "type": "ball_pocketed", "ball_a": 3, "pocket_index": 5},
		]}
		var c_rattle := ShotCalloutClassifier.classify_pocket_event(sum_rattle, 3, 5, 0.72, {}, false, 1)
		_assert_true(c_rattle["kind"] == "jaw_rattle" and c_rattle["voice_id"] == "callout_jaw_rattle", "Classifier detects jaw_rattle (%s)" % str(c_rattle["kind"]))

		var sum_bank := {"events": [
			{"time": 0.20, "type": "ball_ball", "ball_a": 0, "ball_b": 12},
			{"time": 0.50, "type": "ball_cushion", "ball_a": 12},
			{"time": 0.95, "type": "ball_pocketed", "ball_a": 12, "pocket_index": 3},
		]}
		var c_bank := ShotCalloutClassifier.classify_pocket_event(sum_bank, 12, 3, 0.95, {}, false, 1)
		_assert_true(c_bank["kind"] == "bank" and c_bank["title"] == "一库翻袋" and c_bank["voice_id"] == "callout_bank" and ShotCalloutClassifier.is_striped_ball(12), "Classifier detects 1-cushion bank on striped ball 12 (%s)" % str(c_bank["kind"]))

		var sum_mbank := {"events": [
			{"time": 0.20, "type": "ball_ball", "ball_a": 0, "ball_b": 7},
			{"time": 0.45, "type": "ball_cushion", "ball_a": 7},
			{"time": 0.78, "type": "ball_cushion", "ball_a": 7},
			{"time": 1.10, "type": "ball_pocketed", "ball_a": 7, "pocket_index": 4},
		]}
		var c_mbank := ShotCalloutClassifier.classify_pocket_event(sum_mbank, 7, 4, 1.10, {}, false, 1)
		_assert_true(c_mbank["kind"] == "multi_bank" and c_mbank["voice_id"] == "callout_multi_bank", "Classifier detects >=2-cushion multi_bank (%s)" % str(c_mbank["kind"]))

		var sum_combo := {"events": [
			{"time": 0.15, "type": "ball_ball", "ball_a": 0, "ball_b": 4},
			{"time": 0.30, "type": "ball_ball", "ball_a": 4, "ball_b": 9},
			{"time": 0.65, "type": "ball_pocketed", "ball_a": 9, "pocket_index": 2},
		]}
		var c_combo := ShotCalloutClassifier.classify_pocket_event(sum_combo, 9, 2, 0.65, {}, false, 1)
		_assert_true(c_combo["kind"] == "combo" and c_combo["title"] == "隔山打牛" and c_combo["voice_id"] == "callout_combo", "Classifier detects combo pot (%s)" % str(c_combo["kind"]))

		var c_masse := ShotCalloutClassifier.classify_pocket_event(sum_clean, 8, 2, 0.65, {"elevation_deg": 32.0, "tip_x": 0.60}, false, 1)
		_assert_true(c_masse["kind"] == "masse" and c_masse["ball_label"] == "黑八" and c_masse["voice_id"] == "callout_masse", "Classifier detects masse curve pot on Black 8 (%s)" % str(c_masse["kind"]))

		var c_break := ShotCalloutClassifier.classify_pocket_event(sum_clean, 5, 1, 0.65, {}, true, 1)
		_assert_true(c_break["kind"] == "break_pot" and c_break["voice_id"] == "callout_break_pot", "Classifier detects opening break_pot (%s)" % str(c_break["kind"]))

		var c_double := ShotCalloutClassifier.classify_pocket_event(sum_clean, 6, 1, 0.80, {}, false, 2)
		var c_triple := ShotCalloutClassifier.classify_pocket_event(sum_clean, 10, 5, 0.95, {}, false, 3)
		_assert_true(c_double["voice_id"] == "callout_double" and c_triple["voice_id"] == "callout_triple", "Classifier escalates multi-pot voices (2nd=callout_double, 3rd=callout_triple)")

		var c_scratch := ShotCalloutClassifier.classify_pocket_event(sum_clean, 0, 0, 0.90, {}, false, 0)
		_assert_true(bool(c_scratch["is_scratch"]) and c_scratch["kind"] == "scratch", "Classifier detects cue ball scratch cleanly")

		# 20b. Zero-tofu check across EVERY callout title, subtitle, and Hot-Hand badge string!
		var callout_glyph_missing := 0
		for co_item in [c_clean, c_kiss, c_rattle, c_bank, c_mbank, c_combo, c_masse, c_break, c_double, c_triple, c_scratch]:
			callout_glyph_missing += UiFont.find_missing_chars(str(co_item["title"])).size()
			callout_glyph_missing += UiFont.find_missing_chars(str(co_item["subtitle"])).size()
			callout_glyph_missing += UiFont.find_missing_chars(str(co_item["ball_label"])).size()
		for htier in [1, 2, 3]:
			callout_glyph_missing += UiFont.find_missing_chars(ShotCalloutHud.get_hot_tier_label(htier, htier + 2)).size()
		_assert_true(callout_glyph_missing == 0, "All Forza callout titles, subtitles & Hot-Hand badges have 0 missing NotoSansSC glyphs")

		# 20c. Live 3-ball multi-pot cascade -> Fireball Tier 2 ignition -> 5-pot Blue Supernova Tier 3 -> Two-Stage Voice Order -> Miss Reset!
		_pending_root.enter_free_play()
		_pending_root.voice.reset_queued_sequence()
		_pending_root._pending_shot_summary = sum_bank.duplicate(true)
		_pending_root._last_shot_input = {"elevation_deg": 3.0, "tip_x": 0.0}
		_pending_root._shot_pots_in_stroke = 0
		_pending_root._shot_had_object_pot = false
		_pending_root._shot_scratched = false
		_pending_root._shot_is_opening_break = false
		var hot_burst_before: int = _pending_root.vfx.total_hot_burst_emissions

		# Pot 3 balls rapidly in one stroke!
		_pending_root._handle_live_ball_pocketed_callout(12, 3, 0.95) # 1st -> callout_bank
		_pending_root._handle_live_ball_pocketed_callout(6, 1, 1.15)  # 2nd -> callout_double
		_pending_root._handle_live_ball_pocketed_callout(10, 5, 1.30) # 3rd -> callout_triple + projected Tier 2 -> callout_on_fire!
		# Coach reaction queued after shot ends:
		_pending_root.voice.queue_great()

		# Step ShotCalloutHud so all 3 staggered banners pop cleanly & ignite Fireball Tier 2 on Ball_0!
		for _st in range(18):
			sc_hud._process(0.10)
			_pending_root.ball_manager._process(0.10)

		var seq: Array[String] = _pending_root.voice.last_queued_sequence
		var order_ok := (
			seq.size() == 5
			and seq[0] == "callout_bank"
			and seq[1] == "callout_double"
			and seq[2] == "callout_triple"
			and seq[3] == "callout_on_fire"
			and VoiceManager.GREAT_POOL.has(seq[4])
		)
		_assert_true(
			order_ok,
			"Strict 2-stage sequential voice queue plays ALL announcer callouts FIRST, then coach reaction LAST (%s)" % str(seq)
		)
		_assert_true(
			sc_hud.get_streak_count() == 3
			and is_equal_approx(sc_hud.get_multiplier(), 1.5)
			and sc_hud.get_hot_tier() == 2
			and is_equal_approx(_pending_root.ball_manager.get_cue_hot_level(), 2.0)
			and _pending_root.vfx.get_cue_hot_tier() == 2
			and _pending_root.vfx.total_hot_burst_emissions > hot_burst_before,
			"3-ball streak activates x1.5 multiplier, Tier 2 Fireball on Ball_0 & CPUParticles3D flame burst (streak=%d, hot=%.1f, vfx_tier=%d)" % [sc_hud.get_streak_count(), _pending_root.ball_manager.get_cue_hot_level(), _pending_root.vfx.get_cue_hot_tier()]
		)

		# Extend streak to 5 pots -> Tier 3 Blue Plasma Supernova (x2.5 + callout_unstoppable)!
		_pending_root._shot_pots_in_stroke = 0
		_pending_root._handle_live_ball_pocketed_callout(1, 2, 0.50)
		_pending_root._handle_live_ball_pocketed_callout(2, 0, 0.70)
		for _st2 in range(14):
			sc_hud._process(0.10)
			_pending_root.ball_manager._process(0.10)
		_assert_true(
			sc_hud.get_streak_count() == 5
			and is_equal_approx(sc_hud.get_multiplier(), 2.5)
			and sc_hud.get_hot_tier() == 3
			and is_equal_approx(_pending_root.ball_manager.get_cue_hot_level(), 3.0)
			and _pending_root.vfx.get_cue_hot_tier() == 3
			and _pending_root.voice.last_queued_sequence.has("callout_unstoppable"),
			"5-ball streak escalates to Tier 3 Blue Plasma Supernova (x2.5 + callout_unstoppable)"
		)

		# Scratch immediately extinguishes fireball & resets streak to 0 cleanly!
		_pending_root._handle_live_ball_pocketed_callout(0, 0, 0.90)
		for _st3 in range(10):
			sc_hud._process(0.10)
			_pending_root.ball_manager._process(0.10)
		_assert_true(
			sc_hud.get_streak_count() == 0
			and sc_hud.get_hot_tier() == 0
			and is_equal_approx(_pending_root.ball_manager.get_cue_hot_level(), 0.0)
			and _pending_root.vfx.get_cue_hot_tier() == 0,
			"Cue ball scratch extinguishes fireball & resets streak/multiplier cleanly"
		)

		# 20d. Single-Source-of-Truth Announcer <-> Coach Contextual Pot Alignment Regression!
		var sum_carom := {"events": [
			{"time": 0.15, "type": "ball_ball", "ball_a": 0, "ball_b": 6},
			{"time": 0.28, "type": "ball_ball", "ball_a": 6, "ball_b": 11},
			{"time": 0.65, "type": "ball_pocketed", "ball_a": 6, "pocket_index": 2},
		]}
		var c_carom := ShotCalloutClassifier.classify_pocket_event(sum_carom, 6, 2, 0.65, {}, false, 1)
		_assert_true(c_carom["kind"] == "carom" and c_carom["voice_id"] == "callout_carom", "Classifier detects carom pot (%s)" % str(c_carom["kind"]))

		# Verify same-timestamp ball_jaw/ball_cushion boundary (t_ev <= pocket_time + 1e-5) & classify_shot_pockets.
		var sum_same_ts_jaw := {"events": [
			{"time": 0.20, "type": "ball_ball", "ball_a": 0, "ball_b": 2},
			{"time": 0.68, "type": "ball_jaw", "ball_a": 2},
			{"time": 0.68, "type": "ball_pocketed", "ball_a": 2, "pocket_index": 0},
		]}
		var shot_pockets := ShotCalloutClassifier.classify_shot_pockets(sum_same_ts_jaw)
		_assert_true(
			shot_pockets.size() == 1 and str(shot_pockets[0].get("kind", "")) == "jaw_kiss",
			"classify_shot_pockets counts same-timestamp ball_jaw as jaw_kiss (count=%d, kind=%s)" % [shot_pockets.size(), str(shot_pockets[0].get("kind", "")) if not shot_pockets.is_empty() else "none"]
		)

		# Verify select_coach_pot_category priority across all 9 kinds + multi-pot + force_great + hot_tier_upgraded + fallbacks.
		var cat_map_ok := (
			ShotCalloutClassifier.select_coach_pot_category([c_clean]) == "clean"
			and ShotCalloutClassifier.select_coach_pot_category([c_kiss]) == "jaw_kiss"
			and ShotCalloutClassifier.select_coach_pot_category([c_rattle]) == "jaw_rattle"
			and ShotCalloutClassifier.select_coach_pot_category([c_bank]) == "bank"
			and ShotCalloutClassifier.select_coach_pot_category([c_mbank]) == "bank"
			and ShotCalloutClassifier.select_coach_pot_category([c_combo]) == "combo"
			and ShotCalloutClassifier.select_coach_pot_category([c_carom]) == "combo"
			and ShotCalloutClassifier.select_coach_pot_category([c_masse]) == "great"
			and ShotCalloutClassifier.select_coach_pot_category([c_break]) == "break_pot"
			and ShotCalloutClassifier.select_coach_pot_category([c_kiss, c_rattle]) == "great"
			and ShotCalloutClassifier.select_coach_pot_category([c_kiss], true, false) == "great"
			and ShotCalloutClassifier.select_coach_pot_category([c_bank], true, true) == "bank"
			and ShotCalloutClassifier.select_coach_pot_category([c_kiss], false, true) == "hot"
			and ShotCalloutClassifier.select_coach_pot_category([c_clean], false, true) == "hot"
			and ShotCalloutClassifier.select_coach_pot_category([c_clean], true, true) == "great"
			and ShotCalloutClassifier.select_coach_pot_category([c_scratch]) == ""
			and ShotCalloutClassifier.select_coach_pot_category([]) == ""
			and ShotCalloutClassifier.select_coach_pot_category([{"ball_id": 1, "kind": "custom_unknown", "is_scratch": false}]) == "generic"
		)
		_assert_true(
			cat_map_ok,
			"ShotCalloutClassifier.select_coach_pot_category maps all 9 pot kinds, multi-pot, force_great, hot_tier_upgraded & fallbacks accurately"
		)

		# Verify VoiceManager play_pot_for_category & queue_pot_for_category route to every dedicated pool.
		var pool_routing_ok := true
		var expected_cat_pools := {
			"clean": VoiceManager.POT_CLEAN_POOL,
			"jaw_kiss": VoiceManager.POT_JAW_KISS_POOL,
			"jaw_rattle": VoiceManager.POT_JAW_RATTLE_POOL,
			"bank": VoiceManager.POT_BANK_POOL,
			"combo": VoiceManager.POT_COMBO_POOL,
			"break_pot": VoiceManager.POT_BREAK_POOL,
			"hot": VoiceManager.POT_HOT_POOL,
			"great": VoiceManager.GREAT_POOL,
			"generic": VoiceManager.POT_GENERIC_POOL,
		}
		for cat_key in expected_cat_pools.keys():
			var exp_pool: Array[String] = expected_cat_pools[cat_key]
			if not vm.play_pot_for_category(cat_key) or not exp_pool.has(vm.last_played_id):
				pool_routing_ok = false
			if not vm.queue_pot_for_category(cat_key) or not exp_pool.has(vm.last_played_id):
				pool_routing_ok = false
		_assert_true(
			pool_routing_ok
			and not VoiceManager.POT_GENERIC_POOL.has("pot_1")
			and not VoiceManager.POT_GENERIC_POOL.has("pot_3")
			and not VoiceManager.POT_GENERIC_POOL.has("pot_6"),
			"VoiceManager play/queue_pot_for_category routes cleanly to all 9 dedicated pools and POT_GENERIC_POOL excludes clean-swish lines"
		)

		# Regression: 12 consecutive jaw_kiss & 12 consecutive jaw_rattle Free-Play shots must NEVER play pot_1/pot_3/pot_6!
		_pending_root.enter_free_play()
		var swish_forbidden: Array[String] = ["pot_1", "pot_3", "pot_6"]
		var kiss_swish_leaks := 0
		var kiss_order_ok := true
		for _ki in range(12):
			_pending_root._reset_hot_hand_chain(true)
			_pending_root.voice.reset_queued_sequence()
			_pending_root._pending_shot_summary = sum_kiss.duplicate(true)
			_pending_root._last_shot_input = {"elevation_deg": 3.0, "tip_x": 0.0}
			_pending_root._shot_pots_in_stroke = 0
			_pending_root._shot_had_object_pot = false
			_pending_root._shot_scratched = false
			_pending_root._shot_is_opening_break = false
			_pending_root._shot_callouts.clear()
			_pending_root._shot_hot_tier_upgraded = false
			_pending_root._handle_live_ball_pocketed_callout(2, 0, 0.68)
			_pending_root._trigger_free_play_post_shot_voice(sum_kiss, {})
			var kseq: Array[String] = _pending_root.voice.last_queued_sequence
			if kseq.size() != 2 or kseq[0] != "callout_jaw_kiss" or not VoiceManager.POT_JAW_KISS_POOL.has(kseq[1]):
				kiss_order_ok = false
			for cid in kseq:
				if swish_forbidden.has(cid):
					kiss_swish_leaks += 1
		_assert_true(
			kiss_order_ok and kiss_swish_leaks == 0,
			"12 consecutive jaw_kiss Free-Play pots strictly emit [callout_jaw_kiss, pot_jaw_kiss_*] with 0 clean-swish leaks (leaks=%d)" % kiss_swish_leaks
		)

		var rattle_swish_leaks := 0
		var rattle_order_ok := true
		for _ri in range(12):
			_pending_root._reset_hot_hand_chain(true)
			_pending_root.voice.reset_queued_sequence()
			_pending_root._pending_shot_summary = sum_rattle.duplicate(true)
			_pending_root._last_shot_input = {"elevation_deg": 3.0, "tip_x": 0.0}
			_pending_root._shot_pots_in_stroke = 0
			_pending_root._shot_had_object_pot = false
			_pending_root._shot_scratched = false
			_pending_root._shot_is_opening_break = false
			_pending_root._shot_callouts.clear()
			_pending_root._shot_hot_tier_upgraded = false
			_pending_root._handle_live_ball_pocketed_callout(3, 5, 0.72)
			_pending_root._trigger_free_play_post_shot_voice(sum_rattle, {})
			var rseq: Array[String] = _pending_root.voice.last_queued_sequence
			if rseq.size() != 2 or rseq[0] != "callout_jaw_rattle" or not VoiceManager.POT_JAW_RATTLE_POOL.has(rseq[1]):
				rattle_order_ok = false
			for cid in rseq:
				if swish_forbidden.has(cid):
					rattle_swish_leaks += 1
		_assert_true(
			rattle_order_ok and rattle_swish_leaks == 0,
			"12 consecutive jaw_rattle Free-Play pots strictly emit [callout_jaw_rattle, pot_jaw_rattle_*] with 0 clean-swish leaks (leaks=%d)" % rattle_swish_leaks
		)

		# Verify clean_swish -> POT_CLEAN_POOL, bank -> POT_BANK_POOL, combo -> POT_COMBO_POOL end-to-end!
		var e2e_specs: Array[Dictionary] = [
			{"sum": sum_clean, "ball": 1, "pocket": 2, "t": 0.65, "ann": "callout_clean_swish", "pool": VoiceManager.POT_CLEAN_POOL},
			{"sum": sum_bank, "ball": 12, "pocket": 3, "t": 0.95, "ann": "callout_bank", "pool": VoiceManager.POT_BANK_POOL},
			{"sum": sum_combo, "ball": 9, "pocket": 2, "t": 0.65, "ann": "callout_combo", "pool": VoiceManager.POT_COMBO_POOL},
		]
		var e2e_all_ok := true
		for spec in e2e_specs:
			_pending_root._reset_hot_hand_chain(true)
			_pending_root.voice.reset_queued_sequence()
			_pending_root._pending_shot_summary = (spec["sum"] as Dictionary).duplicate(true)
			_pending_root._last_shot_input = {"elevation_deg": 3.0, "tip_x": 0.0}
			_pending_root._shot_pots_in_stroke = 0
			_pending_root._shot_had_object_pot = false
			_pending_root._shot_scratched = false
			_pending_root._shot_is_opening_break = false
			_pending_root._shot_callouts.clear()
			_pending_root._shot_hot_tier_upgraded = false
			_pending_root._handle_live_ball_pocketed_callout(int(spec["ball"]), int(spec["pocket"]), float(spec["t"]))
			_pending_root._trigger_free_play_post_shot_voice(spec["sum"] as Dictionary, {})
			var eseq: Array[String] = _pending_root.voice.last_queued_sequence
			var epool: Array[String] = spec["pool"]
			if eseq.size() != 2 or eseq[0] != str(spec["ann"]) or not epool.has(eseq[1]):
				e2e_all_ok = false
		_assert_true(
			e2e_all_ok,
			"End-to-end Free-Play voice alignment routes clean_swish -> POT_CLEAN_POOL, bank -> POT_BANK_POOL, combo -> POT_COMBO_POOL"
		)

		# Verify fallback path when _shot_callouts is empty still classifies via ShotCalloutClassifier.
		_pending_root._reset_hot_hand_chain(true)
		_pending_root.voice.reset_queued_sequence()
		_pending_root._last_shot_input = {"elevation_deg": 3.0, "tip_x": 0.0}
		_pending_root._shot_is_opening_break = false
		_pending_root._shot_callouts.clear()
		_pending_root._shot_hot_tier_upgraded = false
		var fallback_cat: String = _pending_root._queue_coach_pot_reaction(sum_rattle, false)
		_assert_true(
			fallback_cat == "jaw_rattle" and VoiceManager.POT_JAW_RATTLE_POOL.has(_pending_root.voice.last_played_id),
			"_queue_coach_pot_reaction fallback classifies via ShotCalloutClassifier when _shot_callouts is empty (%s -> %s)" % [fallback_cat, _pending_root.voice.last_played_id]
		)

		# ------------------------------------------------------------------
		# 21. Adaptive 4-Tier Dynamic BGM, Stingers & Settings Audit
		# ------------------------------------------------------------------
		print("--- Section 21: Adaptive 4-Tier Dynamic BGM, Stingers & Settings Audit ---")

		# 21a. Settings default, live toggle on MusicManager, isolated JSON persistence without mutating preset, and zero-tofu glyph check.
		gset.apply_preset("ultra")
		gset.set_value("dynamic_hot_music", true)
		gmgr.apply_all(gset)
		_assert_true(
			gset.dynamic_hot_music and mm.is_dynamic_music_enabled() and gset.preset == "ultra",
			"dynamic_hot_music defaults to true, syncs to MusicManager, and keeps 'ultra' preset"
		)
		gset.set_value("dynamic_hot_music", false)
		gmgr.apply_all(gset)
		_assert_true(
			not gset.dynamic_hot_music and not mm.is_dynamic_music_enabled() and gset.preset == "ultra",
			"dynamic_hot_music toggles live to false without altering 'ultra' preset"
		)
		_assert_true(gset.save_settings(), "GraphicsSettings saves dynamic_hot_music to isolated JSON")
		var gset_dyn_reload := GraphicsSettings.new(TEST_GFX_PATH)
		_assert_true(
			not gset_dyn_reload.dynamic_hot_music and gset_dyn_reload.preset == "ultra",
			"GraphicsSettings reloads dynamic_hot_music=false cleanly without altering 'ultra' preset"
		)
		gset.set_value("dynamic_hot_music", true)
		gmgr.apply_all(gset)

		var dyn_glyph_missing := 0
		for h_tier_key in [1, 2, 3]:
			var h_entry: Dictionary = MusicManager.HOT_TRACKS[h_tier_key]
			dyn_glyph_missing += UiFont.find_missing_chars(str(h_entry.get("title_cn", ""))).size()
		dyn_glyph_missing += UiFont.find_missing_chars("火热动态配乐").size()
		dyn_glyph_missing += UiFont.find_missing_chars("连进升温与蓝焰无双时自动切入动感配乐，失误后平滑回归爵士").size()
		_assert_true(
			dyn_glyph_missing == 0,
			"All HOT_TRACKS Chinese titles & dynamic BGM settings copy have 0 missing NotoSansSC glyphs (missing=%d)" % dyn_glyph_missing
		)

		# 21b. Verify MusicManager expects & loads all 3 looping dynamic hot OGG tracks cleanly.
		var hot_expected: int = mm.get_expected_hot_track_count()
		var hot_loaded: int = mm.get_loaded_hot_track_count()
		var hot_missing: Array[String] = mm.get_missing_hot_tracks()
		_assert_true(
			hot_expected == 3 and hot_loaded == 3 and hot_missing.is_empty(),
			"All %d dynamic hot OGG tracks loaded cleanly (got %d, missing=%s)" % [hot_expected, hot_loaded, str(hot_missing)]
		)
		var all_hot_loop := true
		for h_tier_key in [1, 2, 3]:
			var hs: Variant = mm._hot_streams.get(h_tier_key, null)
			if hs == null or (hs is AudioStreamOggVorbis and not (hs as AudioStreamOggVorbis).loop):
				all_hot_loop = false
		_assert_true(all_hot_loop, "All 3 loaded dynamic hot AudioStreamOggVorbis tracks have loop == true")

		# 21c. Verify MusicManager 4-tier escalation (0 -> 1 -> 2 -> 3), disable override, re-enable restore, and cooldown (3 -> 0).
		mm.set_hot_tier(0, true)
		var t0_info := mm.get_current_track_info()
		mm.set_hot_tier(1, false)
		var t1_ok := (mm.get_hot_tier() == 1 and str(mm.get_current_track_info().get("id", "")) == "hot_heating_up")
		mm.set_hot_tier(2, false)
		var t2_ok := (mm.get_hot_tier() == 2 and str(mm.get_current_track_info().get("id", "")) == "hot_fireball")
		mm.set_hot_tier(3, false)
		var t3_ok := (mm.get_hot_tier() == 3 and str(mm.get_current_track_info().get("id", "")) == "hot_blue_supernova" and int(mm.get_current_track_info().get("tier", -1)) == 3)
		_assert_true(
			int(t0_info.get("tier", -1)) == 0 and t1_ok and t2_ok and t3_ok,
			"MusicManager escalates cleanly across Tiers 0 -> 1 -> 2 -> 3 and updates get_current_track_info() (tier=%d, id=%s)" % [mm.get_hot_tier(), str(mm.get_current_track_info().get("id", ""))]
		)

		mm.set_dynamic_music_enabled(false)
		var disabled_ok := (mm.get_hot_tier() == 0 and mm.get_requested_hot_tier() == 3 and int(mm.get_current_track_info().get("tier", -1)) == 0)
		mm.set_dynamic_music_enabled(true)
		var reenabled_ok := (mm.get_hot_tier() == 3 and str(mm.get_current_track_info().get("id", "")) == "hot_blue_supernova")
		mm.set_hot_tier(0, false)
		var cooled_ok := (mm.get_hot_tier() == 0 and mm.get_requested_hot_tier() == 0 and int(mm.get_current_track_info().get("tier", -1)) == 0)
		_assert_true(
			disabled_ok and reenabled_ok and cooled_ok,
			"Disabling dynamic_hot_music forces Lounge Tier 0, re-enabling restores requested Tier 3, and cooldown returns to Tier 0"
		)

		# 21d. Verify ProceduralAudio pre-baked all 4 stingers (LOOP_DISABLED, 22050 Hz mono 16-bit PCM).
		var stingers_ok := true
		for st_wav in [pa._sfx_ignite_t1, pa._sfx_ignite_t2, pa._sfx_ignite_t3, pa._sfx_hot_cooldown]:
			if not (st_wav is AudioStreamWAV):
				stingers_ok = false
				continue
			var w := st_wav as AudioStreamWAV
			if w.loop_mode != AudioStreamWAV.LOOP_DISABLED or w.format != AudioStreamWAV.FORMAT_16_BITS or w.mix_rate != 22050 or w.stereo or w.data.size() < 4000:
				stingers_ok = false
		_assert_true(stingers_ok, "ProceduralAudio pre-baked all 4 hot ignition/cooldown stingers cleanly (LOOP_DISABLED, 22050 Hz mono 16-bit)")

		# 21e. Verify main.gd live streak integration: 3-ball Fireball & 5-ball Blue Supernova ignite stingers + adaptive BGM, and miss/scratch cools back to Tier 0!
		_pending_root.enter_free_play()
		_pending_root._pending_shot_summary = sum_bank.duplicate(true)
		_pending_root._last_shot_input = {"elevation_deg": 3.0, "tip_x": 0.0}
		_pending_root._shot_pots_in_stroke = 0
		_pending_root._shot_had_object_pot = false
		_pending_root._shot_scratched = false
		_pending_root._shot_is_opening_break = false
		var stinger_base: int = pa.total_stinger_plays

		# 3-ball streak -> Tier 1 (2nd pot) + Tier 2 Fireball (3rd pot)
		_pending_root._handle_live_ball_pocketed_callout(12, 3, 0.95)
		_pending_root._handle_live_ball_pocketed_callout(6, 1, 1.15)
		_pending_root._handle_live_ball_pocketed_callout(10, 5, 1.30)
		for _d1 in range(18):
			sc_hud._process(0.10)
		var fireball_bgm_ok := (
			mm.get_hot_tier() == 2
			and pa.total_stinger_plays == stinger_base + 2
			and pa.last_stinger_id == "ignite_t2"
		)

		# Extend to 5-ball streak -> Tier 3 Blue Supernova
		_pending_root._shot_pots_in_stroke = 0
		_pending_root._handle_live_ball_pocketed_callout(1, 2, 0.50)
		_pending_root._handle_live_ball_pocketed_callout(2, 0, 0.70)
		for _d2 in range(14):
			sc_hud._process(0.10)
		var supernova_bgm_ok := (
			mm.get_hot_tier() == 3
			and pa.total_stinger_plays == stinger_base + 3
			and pa.last_stinger_id == "ignite_t3"
		)

		# Miss (silent chain break) -> cooldown stinger + Lounge Tier 0
		_pending_root._reset_hot_hand_chain(false)
		var miss_cool_ok := (
			mm.get_hot_tier() == 0
			and pa.total_stinger_plays == stinger_base + 4
			and pa.last_stinger_id == "hot_cooldown"
		)

		# Re-ignite to Tier 2 and verify scratch also cools BGM to Tier 0 + plays cooldown stinger once!
		_pending_root._shot_pots_in_stroke = 0
		_pending_root._handle_live_ball_pocketed_callout(12, 3, 0.40)
		_pending_root._handle_live_ball_pocketed_callout(6, 1, 0.60)
		_pending_root._handle_live_ball_pocketed_callout(10, 5, 0.80)
		for _d3 in range(18):
			sc_hud._process(0.10)
		var pre_scratch_stingers: int = pa.total_stinger_plays
		_pending_root._handle_live_ball_pocketed_callout(0, 0, 1.10)
		for _d4 in range(10):
			sc_hud._process(0.10)
		var scratch_cool_ok := (
			mm.get_hot_tier() == 0
			and pa.total_stinger_plays == pre_scratch_stingers + 1
			and pa.last_stinger_id == "hot_cooldown"
		)
		_assert_true(
			fireball_bgm_ok and supernova_bgm_ok and miss_cool_ok and scratch_cool_ok,
			"main.gd drives ignition stingers + adaptive BGM on Fireball (T2) & Supernova (T3) and cools cleanly on miss & scratch (fb=%s, sn=%s, miss=%s, scr=%s)" % [str(fireball_bgm_ok), str(supernova_bgm_ok), str(miss_cool_ok), str(scratch_cool_ok)]
		)

		# ------------------------------------------------------------------
		# 22. PVE MatchMode, 3-Tier AiPlayer, Coach 12-Anim + 2-Bone IK,
		#     89 Voices (incl. 10 LAN PVP) & End-to-End Integration Audit
		# ------------------------------------------------------------------
		print("--- Section 22: PVE MatchMode, 3-Tier AiPlayer, Coach 12-Anim IK & E2E Audit ---")

		# 22a. MatchMode core CBSA Chinese 8-Ball rules matrix.
		var mm_rule := MatchMode.new()
		mm_rule.setup(sb)
		var r_state := mm_rule.start_match("medium", MatchMode.Side.PLAYER)
		_assert_true(
			mm_rule.is_break_shot and mm_rule.table_open and mm_rule.current_turn == MatchMode.Side.PLAYER and (r_state.get("balls", []) as Array).size() == 16,
			"MatchMode.start_match initializes 16-ball open break state for PLAYER"
		)

		# Break foul (<4 cushions, no pot) -> AI gets ball-in-hand.
		var brk_foul_sum := {"events": [
			{"time": 0.10, "type": "ball_ball", "ball_a": 0, "ball_b": 1},
			{"time": 0.30, "type": "ball_cushion", "ball_a": 1},
			{"time": 0.35, "type": "ball_cushion", "ball_a": 2},
		]}
		var brk_foul_res := mm_rule.evaluate_turn(brk_foul_sum, r_state)
		_assert_true(
			bool(brk_foul_res["foul"]) and bool(brk_foul_res["ball_in_hand_required"]) and int(brk_foul_res["next_turn"]) == MatchMode.Side.AI and mm_rule.table_open and not mm_rule.is_break_shot,
			"MatchMode detects break foul (<4 cushions) and awards AI ball-in-hand"
		)

		# Legal break with 8-ball pocketed -> 8-ball respotted on table & shooter keeps turn!
		var r_state2 := mm_rule.start_match("medium", MatchMode.Side.PLAYER)
		var state_brk_8 := r_state2.duplicate(true)
		var b_arr2: Array = state_brk_8["balls"]
		for bi in range(b_arr2.size()):
			var bd: Dictionary = b_arr2[bi]
			if int(bd["id"]) == 8:
				bd["state"] = "pocketed"
				b_arr2[bi] = bd
		state_brk_8["balls"] = b_arr2
		var brk_8_sum := {"events": [
			{"time": 0.10, "type": "ball_ball", "ball_a": 0, "ball_b": 1},
			{"time": 0.40, "type": "ball_pocketed", "ball_a": 8, "pocket_index": 2},
		]}
		var brk_8_res := mm_rule.evaluate_turn(brk_8_sum, state_brk_8)
		_assert_true(
			not bool(brk_8_res["foul"]) and not bool(brk_8_res["match_over"]) and mm_rule.is_eight_on_table() and int(brk_8_res["next_turn"]) == MatchMode.Side.PLAYER,
			"MatchMode respots 8-ball on legal break pot and keeps player's turn"
		)

		# Open-table legal solid pot claims SOLIDS for PLAYER, STRIPES for AI.
		var state_claim := mm_rule.current_state.duplicate(true)
		var b_claim: Array = state_claim["balls"]
		for bi in range(b_claim.size()):
			var bd: Dictionary = b_claim[bi]
			if int(bd["id"]) == 1:
				bd["state"] = "pocketed"
				b_claim[bi] = bd
		state_claim["balls"] = b_claim
		var claim_sum := {"events": [
			{"time": 0.12, "type": "ball_ball", "ball_a": 0, "ball_b": 1},
			{"time": 0.45, "type": "ball_pocketed", "ball_a": 1, "pocket_index": 2},
		]}
		var claim_res := mm_rule.evaluate_turn(claim_sum, state_claim)
		_assert_true(
			bool(claim_res["just_claimed_group"]) and not mm_rule.table_open and mm_rule.player_group == MatchMode.Group.SOLIDS and mm_rule.ai_group == MatchMode.Group.STRIPES and int(claim_res["next_turn"]) == MatchMode.Side.PLAYER,
			"MatchMode claims SOLIDS/STRIPES on open-table pot and keeps turn"
		)

		# Premature 8-ball pot before clearing solids -> immediate loss (AI wins).
		var state_early8 := mm_rule.current_state.duplicate(true)
		var b_e8: Array = state_early8["balls"]
		for bi in range(b_e8.size()):
			var bd: Dictionary = b_e8[bi]
			if int(bd["id"]) == 8:
				bd["state"] = "pocketed"
				b_e8[bi] = bd
		state_early8["balls"] = b_e8
		var early8_sum := {"events": [
			{"time": 0.12, "type": "ball_ball", "ball_a": 0, "ball_b": 2},
			{"time": 0.50, "type": "ball_pocketed", "ball_a": 8, "pocket_index": 5},
		]}
		var early8_res := mm_rule.evaluate_turn(early8_sum, state_early8)
		_assert_true(
			bool(early8_res["match_over"]) and int(early8_res["winner_side"]) == MatchMode.Side.AI,
			"MatchMode awards instant win to opponent on premature 8-ball pot"
		)

		# Cleared solids + clean 8-ball pot -> PLAYER wins cleanly!
		mm_rule.start_match("hard", MatchMode.Side.PLAYER)
		mm_rule.is_break_shot = false
		mm_rule.table_open = false
		mm_rule.player_group = MatchMode.Group.SOLIDS
		mm_rule.ai_group = MatchMode.Group.STRIPES
		var state_win8 := {"balls": [
			{"id": 0, "pos": [-0.30, ball_r, 0.0], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 8, "pos": [1.20, ball_r, 0.58], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "pocketed"},
			{"id": 9, "pos": [-0.80, ball_r, -0.30], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
		]}
		mm_rule.current_state = {"balls": [
			{"id": 0, "pos": [-0.30, ball_r, 0.0], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 8, "pos": [0.75, ball_r, 0.25], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 9, "pos": [-0.80, ball_r, -0.30], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
		]}
		var win8_sum := {"events": [
			{"time": 0.14, "type": "ball_ball", "ball_a": 0, "ball_b": 8},
			{"time": 0.55, "type": "ball_pocketed", "ball_a": 8, "pocket_index": 5},
		]}
		var win8_res := mm_rule.evaluate_turn(win8_sum, state_win8)
		_assert_true(
			bool(win8_res["match_over"]) and int(win8_res["winner_side"]) == MatchMode.Side.PLAYER and not bool(win8_res["foul"]),
			"MatchMode awards clean victory to PLAYER when potting black 8 after clearing group"
		)

		# 22b. AiPlayer 3-tier statistical accuracy ordering (hard < medium < easy error) + incremental step_think + BIH.
		var ai_test := AiPlayer.new()
		var ai_cut_state := {"balls": [
			{"id": 0, "pos": [0.10, ball_r, 0.15], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 1, "pos": [0.78, ball_r, 0.22], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 8, "pos": [-0.70, ball_r, -0.30], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 9, "pos": [-0.50, ball_r, 0.35], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
		]}
		var ai_snap := {
			"current_turn": MatchMode.Side.AI,
			"table_open": false,
			"is_break_shot": false,
			"player_group": MatchMode.Group.STRIPES,
			"ai_group": MatchMode.Group.SOLIDS,
			"ball_in_hand_required": false,
		}
		# Verify incremental frame-sliced search completes cleanly.
		ai_test.set_seed(2026)
		ai_test.begin_think(sb, ai_cut_state, ai_snap, "hard")
		var step_iters := 0
		while ai_test.is_thinking() and step_iters < 64:
			ai_test.step_think(4)
			step_iters += 1
		var inc_res := ai_test.get_result()
		_assert_true(
			not ai_test.is_thinking() and step_iters >= 1 and bool(inc_res.get("expected_pot", false)) and int(inc_res.get("target_ball_id", -1)) == 1,
			"AiPlayer incremental step_think(4) finishes cleanly & finds winning cut on ball 1 (steps=%d, evals=%d)" % [step_iters, int(inc_res.get("evaluated_count", 0))]
		)

		# Measure mean execution angular error across 24 deterministic trials per tier.
		var mean_err := {"easy": 0.0, "medium": 0.0, "hard": 0.0}
		for diff_k in ["easy", "medium", "hard"]:
			var total_deg := 0.0
			var n_trials := 24
			for ti in range(n_trials):
				ai_test.set_seed(7000 + ti * 13)
				var tr := ai_test.solve_immediately(sb, ai_cut_state, ai_snap, diff_k)
				var s_in: Dictionary = tr.get("shot_input", {})
				var i_in: Dictionary = tr.get("ideal_shot_input", {})
				var d_rad := absf(wrapf(float(s_in.get("aim_yaw", 0.0)) - float(i_in.get("aim_yaw", 0.0)), -PI, PI))
				total_deg += rad_to_deg(d_rad)
			mean_err[diff_k] = total_deg / float(n_trials)
		_assert_true(
			float(mean_err["hard"]) < float(mean_err["medium"]) and float(mean_err["medium"]) < float(mean_err["easy"]),
			"AiPlayer 3-tier angular error strictly ordered: hard (%.3f deg) < medium (%.3f deg) < easy (%.3f deg)" % [float(mean_err["hard"]), float(mean_err["medium"]), float(mean_err["easy"])]
		)

		# Verify AiPlayer smart Ball-in-Hand placement produces a valid spot.
		var ai_bih_snap := ai_snap.duplicate(true)
		ai_bih_snap["ball_in_hand_required"] = true
		ai_test.set_seed(4242)
		var bih_ai_res := ai_test.solve_immediately(sb, ai_cut_state, ai_bih_snap, "medium")
		var bih_p3: Vector3 = bih_ai_res.get("ball_in_hand_pos", Vector3.ZERO)
		_assert_true(
			bool(bih_ai_res.get("used_ball_in_hand", false)) and sb.is_valid_ball_placement(ai_cut_state, 0, bih_p3.x, bih_p3.z),
			"AiPlayer smart ball-in-hand selects valid legal cue placement (%.2f, %.2f)" % [bih_p3.x, bih_p3.z]
		)

		# 22c. CoachAvatarController perimeter walk (zero table forbid intrusion), dual-arm 2-Bone IK & cancel.
		coach.cancel_pve_action(true)
		coach.set_app_context("menu") # resets cleanly to North VIP Spot 0 (z = -1.74)
		var cue_south := Vector3(-0.35, ball_r, 0.35)
		var yaw_south := -PI * 0.45
		var focus_south := Vector3(-0.20, ball_r, -0.35)
		coach.start_pve_approach(cue_south, yaw_south, focus_south)
		var forbid_breaches := 0
		var walk_steps := 0
		while not coach.is_pve_ready_to_aim() and walk_steps < 220:
			coach._process(0.05)
			walk_steps += 1
			var cp := coach.get_avatar_world_pos()
			if absf(cp.x) < CoachAvatarController.TABLE_FORBID_X - 0.02 and absf(cp.z) < CoachAvatarController.TABLE_FORBID_Z - 0.02:
				forbid_breaches += 1
		_assert_true(
			coach.is_pve_ready_to_aim() and forbid_breaches == 0,
			"CoachAvatar walks around table perimeter with 0 table-forbid breaches and enters AIMING (steps=%d, breaches=%d)" % [walk_steps, forbid_breaches]
		)

		var cv: CueVisual = _pending_root.cue_visual
		cv.update_transform(true, cue_south, yaw_south, 4.5, 0.0, 0.0, 0.25, 0.016)
		var tip_w := cv.get_tip_world_pos()
		var back_d := cv.get_shaft_back_dir()
		coach.set_pve_cue_ray(tip_w, back_d, focus_south, true)
		if coach._anim_player != null:
			coach._anim_player.play(CoachAvatarController.ANIM_AIM_STROKE, 0.0)
			coach._anim_player.advance(0.25)
		for _ik_i in range(10):
			if coach._anim_player != null:
				coach._anim_player.advance(0.05)
			coach._process(0.05)
		var ik_w := coach.get_ik_weight()
		var hand_l_w := coach.get_hand_world_pos(true)
		var proj_t := clampf((hand_l_w - tip_w).dot(back_d), 0.0, 1.48)
		var hand_l_axis_dist := hand_l_w.distance_to(tip_w + back_d * proj_t)
		var anchors := coach.get_pve_ik_anchor_distances()
		coach.trigger_pve_shoot()
		var shoot_act := coach.get_pve_action_name()
		coach.cancel_pve_action(true)
		_assert_true(
			ik_w > 0.5 and hand_l_axis_dist < 0.035 and (anchors.y - anchors.x) >= 0.24 and shoot_act == "SHOOTING" and coach.get_pve_action_name() == "NONE" and is_equal_approx(coach.get_ik_weight(), 0.0),
			"CoachAvatar dynamic ray-sliding 2-Bone IK locks hand_l onto shaft (w=%.2f, dist=%.4fm, dL=%.2f, dR=%.2f), triggers SHOOTING & cancels cleanly" % [ik_w, hand_l_axis_dist, anchors.x, anchors.y]
		)

		# 22d. VoiceManager 12 PVE coach voice routing audit.
		var pve_voice_ok := (
			vm.play_pve_start("easy") and vm.last_played_id == "pve_start_easy"
			and vm.play_pve_start("medium") and vm.last_played_id == "pve_start_medium"
			and vm.play_pve_start("hard") and vm.last_played_id == "pve_start_hard"
			and vm.play_pve_ai_turn() and VoiceManager.PVE_AI_TURN_POOL.has(vm.last_played_id)
			and vm.queue_pve_ai_pot() and VoiceManager.PVE_AI_POT_POOL.has(vm.last_played_id)
			and vm.play_pve_ai_miss() and VoiceManager.PVE_AI_MISS_POOL.has(vm.last_played_id)
			and vm.play_pve_player_foul() and VoiceManager.PVE_PLAYER_FOUL_POOL.has(vm.last_played_id)
			and vm.play_pve_result(true) and vm.last_played_id == "pve_win_player"
			and vm.play_pve_result(false) and vm.last_played_id == "pve_win_ai"
		)
		_assert_true(pve_voice_ok, "VoiceManager routes all 12 PVE match clips cleanly")

		# 22e. main.gd End-to-End PVE Integration (isolated ProgressStore).
		var orig_store: ProgressStore = _pending_root.progress_store
		var pve_store_path := "user://test_pve_progress.json"
		var pve_store := ProgressStore.new(pve_store_path)
		pve_store.clear_all(true)
		_pending_root.progress_store = pve_store

		_pending_root.enter_pve_match("medium")
		_assert_true(
			_pending_root.app_mode == _pending_root.AppMode.PVE_MATCH
			and _pending_root.hud.is_match_hud_visible()
			and _pending_root.phase == _pending_root.PlayPhase.AIMING
			and not mc.is_ai_turn_locked(),
			"main.gd enter_pve_match('medium') activates PVE_MATCH, shows MatchScoreboardHud & unlocks player turn"
		)

		# Mandatory Ball-in-Hand cannot be cancelled via Esc/cancel until placed.
		_pending_root._enter_ball_in_hand(true)
		var bih_entered: bool = (_pending_root.phase == _pending_root.PlayPhase.BALL_IN_HAND and _pending_root._bih_mandatory and not mc.is_bih_cancel_allowed())
		_pending_root._cancel_ball_in_hand()
		var bih_refused_cancel: bool = (_pending_root.phase == _pending_root.PlayPhase.BALL_IN_HAND and _pending_root._bih_mandatory)
		_pending_root._on_intent_bih_confirm()
		var bih_committed: bool = (_pending_root.phase == _pending_root.PlayPhase.AIMING and not _pending_root._bih_mandatory and mc.is_bih_cancel_allowed())
		_assert_true(
			bih_entered and bih_refused_cancel and bih_committed,
			"PVE mandatory Ball-in-Hand blocks cancel and restores AIMING cleanly upon valid placement"
		)

		# Full AI turn state machine: AI_THINKING -> AI_AIMING (walk + IK) -> AI_STRIKING -> SIMULATING!
		_pending_root.match_mode.current_turn = MatchMode.Side.AI
		_pending_root.match_mode.is_break_shot = false
		_pending_root.match_mode.table_open = false
		_pending_root.match_mode.player_group = MatchMode.Group.STRIPES
		_pending_root.match_mode.ai_group = MatchMode.Group.SOLIDS
		_pending_root.current_state = ai_cut_state.duplicate(true)
		_pending_root.match_mode.current_state = ai_cut_state.duplicate(true)
		_pending_root.ball_manager.apply_state(_pending_root.current_state, false)
		_pending_root._begin_ai_turn()
		var ai_started_ok: bool = (_pending_root.phase == _pending_root.PlayPhase.AI_THINKING and mc.is_ai_turn_locked())
		# Player trigger_shot must be blocked while AI is thinking/aiming.
		var blocked_shot: Dictionary = _pending_root.trigger_shot(4.0)
		var saw_ai_aiming := false
		var saw_ai_ik := false
		var saw_ai_striking := false
		var saw_ai_simulating := false
		for _ai_f in range(180):
			_pending_root._process(0.08)
			coach._process(0.08)
			if _pending_root.phase == _pending_root.PlayPhase.AI_AIMING:
				saw_ai_aiming = true
				if coach.get_ik_weight() > 0.5:
					saw_ai_ik = true
			elif _pending_root.phase == _pending_root.PlayPhase.AI_STRIKING:
				saw_ai_striking = true
			elif _pending_root.phase == _pending_root.PlayPhase.SIMULATING:
				saw_ai_simulating = true
				break
		_assert_true(
			ai_started_ok and blocked_shot.is_empty() and saw_ai_aiming and saw_ai_ik and saw_ai_striking and saw_ai_simulating,
			"main.gd AI turn flows AI_THINKING -> AI_AIMING(IK) -> AI_STRIKING -> SIMULATING while blocking player shots (aim=%s, ik=%s, strk=%s, sim=%s)" % [str(saw_ai_aiming), str(saw_ai_ik), str(saw_ai_striking), str(saw_ai_simulating)]
		)

		# Match-over flow -> ProgressStore.record_pve_result + MenuController.show_match_result + JSON reload.
		_pending_root.replay_ctrl.stop()
		_pending_root.match_mode.current_turn = MatchMode.Side.PLAYER
		_pending_root.match_mode.is_break_shot = false
		_pending_root.match_mode.table_open = false
		_pending_root.match_mode.player_group = MatchMode.Group.SOLIDS
		_pending_root.match_mode.ai_group = MatchMode.Group.STRIPES
		_pending_root.match_mode.current_state = {"balls": [
			{"id": 0, "pos": [-0.30, ball_r, 0.0], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 8, "pos": [0.75, ball_r, 0.25], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 9, "pos": [-0.80, ball_r, -0.30], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
		]}
		_pending_root._ai_shot_in_flight = false
		_pending_root._pending_shot_summary = {
			"events": win8_sum["events"],
			"final_state": state_win8,
		}
		_pending_root._on_playback_finished(false)
		_pending_root._finish_settling()
		var pve_reloaded := ProgressStore.new(pve_store_path)
		var med_stats := pve_reloaded.get_pve_stats("medium")
		_assert_true(
			_pending_root.phase == _pending_root.PlayPhase.RESULT
			and _pending_root.menu_ctrl.is_match_result_visible()
			and not _pending_root.hud.is_match_hud_visible()
			and int(med_stats.get("wins", 0)) == 1
			and int(med_stats.get("losses", 0)) == 0,
			"PVE match-over hides MatchScoreboardHud, persists win in ProgressStore & displays MatchResultModal cleanly (med_wins=%d)" % int(med_stats.get("wins", 0))
		)

		# Clean exit from PVE -> Free Play disables Match HUD, AI lock, and Coach PVE action.
		_pending_root.enter_free_play()
		_assert_true(
			_pending_root.app_mode == _pending_root.AppMode.FREE_PLAY
			and not _pending_root.hud.is_match_hud_visible()
			and not _pending_root.menu_ctrl.is_match_result_visible()
			and not mc.is_ai_turn_locked()
			and mc.is_bih_cancel_allowed()
			and coach.get_pve_action_name() == "NONE",
			"Switching PVE -> Free Play cleanly hides MatchScoreboardHud, clears AI lock & resets Coach PVE state"
		)

		pve_store.clear_all(true)
		_pending_root.progress_store = orig_store

		# 22f. Zero-Tofu NotoSansSC Glyph Audit across all PVE UI copy.
		var pve_copy_samples: Array[String] = [
			MatchMode.get_difficulty_display_name("easy"),
			MatchMode.get_difficulty_display_name("medium"),
			MatchMode.get_difficulty_display_name("hard"),
			MatchMode.get_group_display_name(MatchMode.Group.OPEN),
			MatchMode.get_group_display_name(MatchMode.Group.SOLIDS),
			MatchMode.get_group_display_name(MatchMode.Group.STRIPES),
			"◆ 陪练小妹对战",
			"标准中式八球双人对局 · 三档物理 AI",
			"自动分色 · 自由球 · 小妹亲自上台执杆",
			"对战战绩：1 胜 · 0 负",
			"● 轻松 · 周末陪练",
			"◆ 进阶 · 球房高手",
			"★ 大师 · 职业赛级",
			"◆ 本局胜利！",
			"小妹拿下本局",
			"再来一局",
			"切换轻松",
			"挑战进阶",
			"挑战大师",
			"返回主菜单",
			"我 · 全色",
			"小妹 · 花色",
			"你的回合",
			"摆放自由球",
			"小妹思考中…",
			"小妹走位中",
			"小妹出杆中",
			"本局结束",
			"对方犯规！请先点击/确认合法位置摆放自由球",
			"陪练小妹对战 (进阶 · 球房高手) · 你先开球！",
			"全力冲球开局",
			"直攻黑八右上底袋",
			"尝试一库翻袋攻左下底袋",
			"借力组合传球攻上中袋",
			"轻推防守藏球",
			"稳健解球过渡",
			"拖动台面摆放白球",
			"此处不可摆球（重叠/靠袋）",
			"✓ 确认摆球",
			str(brk_foul_res.get("banner_text", "")),
			str(brk_8_res.get("banner_text", "")),
			str(claim_res.get("banner_text", "")),
			str(early8_res.get("banner_text", "")),
			str(win8_res.get("banner_text", "")),
		]
		var pve_glyph_missing := 0
		for p_txt in pve_copy_samples:
			pve_glyph_missing += UiFont.find_missing_chars(p_txt).size()
		_assert_true(
			pve_glyph_missing == 0,
			"All PVE UI copy across MatchMode/AiPlayer/MenuController/HudController/main.gd has 0 missing NotoSansSC glyphs (missing=%d)" % pve_glyph_missing
		)

		# 22g. Regression: Real AI scratch foul playback finish -> Mandatory BIH (no SIMULATING deadlock, real Ball_0 visible, clamped drag, confirm -> AIM & shootable!)
		_pending_root.enter_pve_match("medium")
		_pending_root.match_mode.current_turn = MatchMode.Side.AI
		_pending_root.match_mode.is_break_shot = false
		_pending_root.match_mode.table_open = false
		_pending_root.match_mode.player_group = MatchMode.Group.SOLIDS
		_pending_root.match_mode.ai_group = MatchMode.Group.STRIPES
		var pre_ai_foul_state := {"balls": [
			{"id": 0, "pos": [0.10, ball_r, 0.05], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 1, "pos": [0.55, ball_r, 0.20], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 8, "pos": [0.75, ball_r, -0.18], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 9, "pos": [0.35, ball_r, -0.25], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
		]}
		var post_ai_scratch_state := {"balls": [
			{"id": 0, "pos": [1.24, ball_r, 0.60], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "pocketed"},
			{"id": 1, "pos": [0.55, ball_r, 0.20], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 8, "pos": [0.75, ball_r, -0.18], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
			{"id": 9, "pos": [0.35, ball_r, -0.25], "vel": [0, 0, 0], "omega": [0, 0, 0], "quat": [0, 0, 0, 1], "state": "stationary"},
		]}
		_pending_root.current_state = pre_ai_foul_state.duplicate(true)
		_pending_root.match_mode.current_state = pre_ai_foul_state.duplicate(true)
		_pending_root.ball_manager.apply_state(pre_ai_foul_state, false)
		_pending_root.phase = _pending_root.PlayPhase.SIMULATING
		_pending_root._ai_shot_in_flight = true
		_pending_root._pending_shot_summary = {
			"events": [
				{"time": 0.12, "type": "ball_ball", "ball_a": 0, "ball_b": 9},
				{"time": 0.45, "type": "ball_pocketed", "ball_a": 0, "pocket_index": 5},
			],
			"final_state": post_ai_scratch_state,
		}
		_pending_root._on_playback_finished(false)

		var bih_ball0_node: MeshInstance3D = _pending_root.ball_manager._nodes[0]
		_assert_true(
			_pending_root.phase == _pending_root.PlayPhase.BALL_IN_HAND
			and _pending_root._bih_mandatory == true
			and _pending_root.camera_rig.mode == CameraRig.Mode.TOP_DOWN
			and bih_ball0_node.visible == true
			and _pending_root._bih_ring_mesh != null
			and _pending_root._bih_ring_mesh.visible == true
			and _pending_root._bih_valid == true
			and mc.is_bih_valid() == true,
			"AI scratch _on_playback_finished(false) transitions cleanly out of SIMULATING -> BALL_IN_HAND (TOP_DOWN, real Ball_0 & ring visible, phase=%d)" % _pending_root.phase
		)

		# Snap camera into TOP_DOWN & verify canopy stays hidden even mid-transition.
		_pending_root.camera_rig.update_camera(_pending_root._bih_pos, _pending_root.aim_yaw, 0.016, true, _pending_root.effective_elevation_deg)
		_pending_root._process(0.05)
		_assert_true(
			_pending_root.table_builder._canopy_root != null and not _pending_root.table_builder._canopy_root.visible,
			"Table canopy remains hidden immediately in TOP_DOWN Ball-in-Hand"
		)

		# Dragging far off-screen / outside rail must clamp cue ball inside table and keep Ball_0 + ring visible.
		var bih_t_geom := sb.get_table_geometry()
		var max_bx := float(bih_t_geom.get("length", 2.540)) * 0.5 - ball_r
		var max_bz := float(bih_t_geom.get("width", 1.270)) * 0.5 - ball_r
		_pending_root._update_ball_in_hand_cursor(Vector2(-4000.0, -4000.0))
		var clamped_pos: Vector3 = _pending_root._bih_pos
		_assert_true(
			bih_ball0_node.visible == true
			and _pending_root._bih_ring_mesh.visible == true
			and absf(clamped_pos.x) <= max_bx + 0.0005
			and absf(clamped_pos.z) <= max_bz + 0.0005
			and _pending_root.ball_manager.get_ball_position(0).distance_to(clamped_pos) < 0.0005,
			"Off-screen BIH drag clamps real Ball_0 inside table bounds and stays visible (pos=%s)" % str(clamped_pos)
		)

		# Dragging onto an overlapping object ball (ball 1 at 0.55, 0.20) must mark BIH invalid & update MobileControls bar.
		var overlap_screen: Vector2 = _pending_root.camera_rig.unproject_position(Vector3(0.55, ball_r, 0.20))
		_pending_root._update_ball_in_hand_cursor(overlap_screen)
		_assert_true(
			not _pending_root._bih_valid
			and not mc.is_bih_valid()
			and _pending_root._bih_preview_mesh.visible == true
			and bih_ball0_node.visible == true,
			"Dragging BIH over occupied ball marks placement invalid, shows red alert dome & syncs MobileControls invalid hint"
		)

		# Dragging to a clean legal table spot syncs Ball_0 precisely with _bih_pos & enables confirm.
		var target_bih := Vector3(-0.35, ball_r, 0.20)
		var legal_screen: Vector2 = _pending_root.camera_rig.unproject_position(target_bih)
		_pending_root._update_ball_in_hand_cursor(legal_screen)
		var synced_pos: Vector3 = _pending_root._bih_pos
		_assert_true(
			_pending_root._bih_valid == true
			and mc.is_bih_valid() == true
			and _pending_root._bih_preview_mesh.visible == false
			and _pending_root._bih_ring_mesh.visible == true
			and synced_pos.distance_to(target_bih) < 0.03
			and _pending_root.ball_manager.get_ball_position(0).distance_to(synced_pos) < 0.0005,
			"Dragging BIH to legal spot syncs real Ball_0 exactly with _bih_pos (%s) & hides red alert dome" % str(synced_pos)
		)

		# Confirm BIH -> returns to AIMING + Mode.AIM, hides ring, keeps Ball_0 at placed spot, and allows normal shooting!
		_pending_root._on_intent_bih_confirm()
		var after_confirm_pos: Vector3 = _pending_root.ball_manager.get_ball_position(0)
		var confirm_ok: bool = (
			_pending_root.phase == _pending_root.PlayPhase.AIMING
			and _pending_root.camera_rig.mode == CameraRig.Mode.AIM
			and _pending_root._bih_ring_mesh.visible == false
			and _pending_root._bih_preview_mesh.visible == false
			and after_confirm_pos.distance_to(synced_pos) < 0.001
		)
		var post_bih_shot: Dictionary = _pending_root.trigger_shot(2.4)
		var post_shot_ok: bool = (not post_bih_shot.is_empty() and not post_bih_shot.has("error") and _pending_root.phase == _pending_root.PlayPhase.SIMULATING)
		_pending_root.replay_ctrl.stop()
		_pending_root.enter_free_play()
		_assert_true(
			confirm_ok and post_shot_ok,
			"Confirming BIH restores AIMING + Mode.AIM, hides BIH ring, preserves placed cue position & allows normal shooting (confirm=%s, shot=%s)" % [str(confirm_ok), str(post_shot_ok)]
		)

		# ------------------------------------------------------------------
		# 23. Android Linear HapticsManager, Vernier Gear Ticks,
		#     Impulse Mapping, Roll-Yield & Settings Audit
		# ------------------------------------------------------------------
		print("--- Section 23: Android Linear HapticsManager, Vernier Gear Ticks, Impulse Mapping, Roll-Yield & Settings Audit ---")
		var hm: HapticsManager = _pending_root.haptics
		_assert_true(hm != null, "main.tscn mounts HapticsManager child node cleanly")
		if hm != null:
			# 23a. Defaults & non-graphics settings persistence (must preserve 'ultra' preset).
			gset.apply_preset("ultra")
			gset.set_value("haptics_strength", "medium")
			gset.set_value("haptics_roll_enabled", true)
			gmgr.apply_all(gset)
			var hcfg_def: Dictionary = hm.get_haptics_settings()
			_assert_true(
				gset.haptics_strength == "medium"
				and gset.haptics_roll_enabled == true
				and str(hcfg_def.get("strength", "")) == "medium"
				and bool(hcfg_def.get("roll_enabled", false)) == true
				and hm.get_backend_mode() == "none",
				"HapticsManager defaults cleanly to strength='medium', roll_enabled=true, backend='none' on desktop headless"
			)

			gset.set_value("haptics_strength", "strong")
			gset.set_value("haptics_roll_enabled", false)
			gmgr.apply_all(gset)
			var hcfg_mod: Dictionary = hm.get_haptics_settings()
			_assert_true(
				gset.preset == "ultra"
				and str(gset.get_value("haptics_strength")) == "strong"
				and bool(gset.get_value("haptics_roll_enabled")) == false
				and str(hcfg_mod.get("strength", "")) == "strong"
				and bool(hcfg_mod.get("roll_enabled", true)) == false,
				"Changing haptics_strength/haptics_roll_enabled syncs to HapticsManager without altering 'ultra' preset"
			)
			_assert_true(gset.save_settings(), "GraphicsSettings saves haptics settings to isolated JSON")
			var gset_h_reload := GraphicsSettings.new(TEST_GFX_PATH)
			_assert_true(
				gset_h_reload.preset == "ultra"
				and gset_h_reload.haptics_strength == "strong"
				and gset_h_reload.haptics_roll_enabled == false,
				"GraphicsSettings reloads haptics settings cleanly without altering 'ultra' preset"
			)
			# Restore defaults for deterministic physics & gesture checks.
			gset.set_value("haptics_strength", "medium")
			gset.set_value("haptics_roll_enabled", true)
			gmgr.apply_all(gset)

			# 23b. Deterministic Vernier tick primitives & 18ms throttling (major preempts minor).
			hm.reset_telemetry()
			hm._test_clock_ms = 1000
			var v_minor_ok := hm.play_vernier_tick(false)
			var v_minor_prim := hm.last_primitive_name
			var v_minor_scale := hm.last_scale
			hm._test_clock_ms = 1008
			var v_minor_drop := hm.play_vernier_tick(false)
			hm._test_clock_ms = 1010
			var v_major_preempt := hm.play_vernier_tick(true)
			var v_major_prim := hm.last_primitive_name
			var v_major_scale := hm.last_scale
			hm._test_clock_ms = 1016
			var v_major_drop := hm.play_vernier_tick(true)
			_assert_true(
				v_minor_ok and v_minor_prim == "LOW_TICK" and is_equal_approx(v_minor_scale, 0.22)
				and not v_minor_drop
				and v_major_preempt and v_major_prim == "TICK" and is_equal_approx(v_major_scale, 0.44)
				and not v_major_drop
				and hm.throttled_drop_count == 2,
				"Vernier ticks emit LOW_TICK(0.22) / TICK(0.44), enforce 18ms throttle, and allow major to preempt minor"
			)

			# 23c. Ball hit 4-tier cross-primitive impulse grading, strict monotonicity & 28ms high-impulse preemption.
			hm._test_clock_ms = 2000
			var bh_ignore := hm.play_ball_hit(0.02)
			var bh_t1_ok := hm.play_ball_hit(0.08)
			var bh_t1_prim := hm.last_primitive_name
			var bh_t1_scale := hm.last_scale
			var bh_t1_steps := hm.last_step_count
			hm._test_clock_ms = 2040
			var bh_t2_ok := hm.play_ball_hit(0.24)
			var bh_t2_prim := hm.last_primitive_name
			var bh_t2_scale := hm.last_scale
			var bh_t2_steps := hm.last_step_count
			var drops_pre_bh := hm.throttled_drop_count
			hm._test_clock_ms = 2050
			var bh_weak_drop := hm.play_ball_hit(0.26)
			hm._test_clock_ms = 2055
			var bh_t3_preempt := hm.play_ball_hit(0.55)
			var bh_t3_prim := hm.last_primitive_name
			var bh_t3_scale := hm.last_scale
			var bh_t3_steps := hm.last_step_count
			hm._test_clock_ms = 2100
			var bh_t4_ok := hm.play_ball_hit(1.10)
			var bh_t4_prim := hm.last_primitive_name
			var bh_t4_scale := hm.last_scale
			var bh_t4_steps := hm.last_step_count
			_assert_true(
				not bh_ignore
				and bh_t1_ok and bh_t1_prim == "LOW_TICK" and bh_t1_scale < 0.22 and bh_t1_steps == 1
				and bh_t2_ok and bh_t2_prim == "TICK" and bh_t2_scale > 0.22 and bh_t2_scale < 0.52 and bh_t2_steps == 1
				and not bh_weak_drop and hm.throttled_drop_count == drops_pre_bh + 1
				and bh_t3_preempt and bh_t3_prim == "CLICK" and bh_t3_scale > 0.55 and bh_t3_scale < 0.95 and bh_t3_steps == 1
				and bh_t4_ok and bh_t4_prim == "CLICK" and bh_t4_scale >= 0.90 and bh_t4_steps == 2
				and bh_t1_scale < bh_t2_scale and bh_t2_scale < bh_t3_scale and bh_t3_scale < bh_t4_scale,
				"play_ball_hit 4-tier cross-primitive scales strictly (%.3f[LOW_TICK] < %.3f[TICK] < %.3f[CLICK] < %.3f[CLICK+THUD 2-step]) with 28ms high-impulse preemption" % [bh_t1_scale, bh_t2_scale, bh_t3_scale, bh_t4_scale]
			)

			# 23d. Cushion & Jaw light/heavy grading + 7-step Pocket rail-roll + 4-step Scratch + Hot Ignition + Cancel/UI.
			hm._test_clock_ms = 3000
			var cush_lo_ok := hm.play_cushion(0.12) and hm.last_primitive_name == "LOW_TICK"
			var cush_lo_scale := hm.last_scale
			hm._test_clock_ms = 3050
			var cush_hi_ok := hm.play_cushion(1.15) and hm.last_primitive_name == "THUD"
			var cush_hi_scale := hm.last_scale
			hm._test_clock_ms = 3100
			var jaw_lo_ok := hm.play_jaw(0.10) and hm.last_primitive_name == "LOW_TICK"
			var jaw_lo_scale := hm.last_scale
			hm._test_clock_ms = 3150
			var jaw_hi_ok := hm.play_jaw(0.75) and hm.last_primitive_name == "TICK"
			var jaw_hi_scale := hm.last_scale
			hm._test_clock_ms = 3200
			var pot_ok := hm.play_pocket(false) and hm.last_primitive_name == "TICK" and hm.last_step_count == 7
			hm._test_clock_ms = 3300
			var scratch_ok := hm.play_pocket(true) and hm.last_primitive_name == "THUD" and hm.last_step_count == 4
			hm._test_clock_ms = 3400
			var hot_ok := hm.play_hot_ignition(3) and hm.last_primitive_name == "QUICK_RISE" and hm.last_step_count == 2
			hm._test_clock_ms = 3500
			var notch_compat_ok := hm.play_power_notch(0.50) and hm.last_primitive_name == "TICK"
			hm._test_clock_ms = 3600
			var cancel_ok := hm.play_cancel_zone_enter() and hm.last_primitive_name == "THUD"
			hm._test_clock_ms = 3700
			var tap_ok := hm.play_ui_tap() and hm.last_primitive_name == "TICK"
			_assert_true(
				cush_lo_ok and cush_hi_ok and cush_hi_scale > cush_lo_scale
				and jaw_lo_ok and jaw_hi_ok and jaw_hi_scale > jaw_lo_scale
				and pot_ok and scratch_ok and hot_ok and notch_compat_ok and cancel_ok and tap_ok,
				"Cushion (LOW_TICK %.2f -> THUD %.2f), Jaw (LOW_TICK %.2f -> TICK %.2f), Pocket (7-step TICK rail-roll), Scratch (4-step THUD), Hot/Cancel/UI map cleanly" % [cush_lo_scale, cush_hi_scale, jaw_lo_scale, jaw_hi_scale]
			)

			# 23e. Bow-draw 3-tier tension curve, release easing, max-draw detent, full-draw hold pulse, non-linear ratchet & 3-tier cue strike.
			hm.reset_telemetry()
			hm._test_clock_ms = 3800
			var bow_lo_ok := hm.play_power_bow_tick(0.18, true) and hm.last_primitive_name == "LOW_TICK" and hm.last_step_count == 1
			var bow_lo_scale := hm.last_scale
			hm._test_clock_ms = 3840
			var bow_mid_ok := hm.play_power_bow_tick(0.55, true) and hm.last_primitive_name == "TICK" and hm.last_step_count == 1
			var bow_mid_scale := hm.last_scale
			hm._test_clock_ms = 3880
			var bow_hi_ok := hm.play_power_bow_tick(0.90, true) and hm.last_primitive_name == "CLICK" and hm.last_step_count == 2
			var bow_hi_scale := hm.last_scale
			hm._test_clock_ms = 3920
			var bow_rel_ok := hm.play_power_bow_tick(0.90, false) and hm.last_primitive_name == "LOW_TICK" and hm.last_step_count == 1
			var bow_rel_scale := hm.last_scale
			hm._test_clock_ms = 3960
			var bow_max_ok := hm.play_power_bow_max() and hm.last_primitive_name == "QUICK_RISE" and hm.last_step_count == 2
			hm._test_clock_ms = 4020
			var bow_max_throttled := not hm.play_power_bow_max()
			var hold_mid_silent := not hm.update_power_bow_hold(0.50, 0.30) and hm.bow_hold_pulse_count == 0
			var hold_hi_fired := hm.update_power_bow_hold(0.95, 0.20) and hm.bow_hold_pulse_count == 1 and hm.last_primitive_name == "LOW_TICK"
			hm.stop_power_bow_hold()

			var idx0 := MobileControls.PullPowerGauge.compute_bow_tick_index(0.0)
			var idx35 := MobileControls.PullPowerGauge.compute_bow_tick_index(0.35)
			var idx72 := MobileControls.PullPowerGauge.compute_bow_tick_index(0.72)
			var idx100 := MobileControls.PullPowerGauge.compute_bow_tick_index(1.0)
			var dens_lo := float(idx35 - idx0) / 0.35
			var dens_mid := float(idx72 - idx35) / 0.37
			var dens_hi := float(idx100 - idx72) / 0.28
			var ratchet_dense_ok := (dens_hi > dens_mid and dens_mid > dens_lo)

			hm._test_clock_ms = 4100
			var cs_lo_ok := hm.play_cue_strike(1.2) and hm.last_primitive_name == "TICK" and hm.last_step_count == 1
			var cs_lo_scale := hm.last_scale
			hm._test_clock_ms = 4150
			var cs_mid_ok := hm.play_cue_strike(5.5) and hm.last_primitive_name == "CLICK" and hm.last_step_count == 1
			var cs_mid_scale := hm.last_scale
			hm._test_clock_ms = 4200
			var cs_hi_ok := hm.play_cue_strike(9.5) and hm.last_primitive_name == "CLICK" and hm.last_step_count == 2
			var cs_hi_scale := hm.last_scale
			_assert_true(
				bow_lo_ok and bow_mid_ok and bow_hi_ok and bow_rel_ok and bow_hi_scale > bow_rel_scale
				and bow_lo_scale < bow_mid_scale and bow_mid_scale < bow_hi_scale
				and bow_max_ok and bow_max_throttled
				and hold_mid_silent and hold_hi_fired
				and ratchet_dense_ok
				and cs_lo_ok and cs_mid_ok and cs_hi_ok and cs_lo_scale < cs_mid_scale and cs_mid_scale < cs_hi_scale,
				"Bow-draw (%.2f[LOW_TICK]<%.2f[TICK]<%.2f[CLICK+THUD], rel=%.2f, max=2-step, hold=%d, dens=%.1f<%.1f<%.1f) & 3-tier cue strike (%.2f<%.2f<%.2f) verified" % [bow_lo_scale, bow_mid_scale, bow_hi_scale, bow_rel_scale, hm.bow_hold_pulse_count, dens_lo, dens_mid, dens_hi, cs_lo_scale, cs_mid_scale, cs_hi_scale]
			)

			# 23f. Post-impact 140ms roll-yield, high-speed cloth roll pulses, and slow-speed silence.
			hm._test_clock_ms = 4500
			hm.play_ball_hit(1.0)
			var rolls_before := hm.roll_pulse_count
			hm._test_clock_ms = 4550 # 50ms < 140ms yield window
			var roll_yielded := not hm.update_rolling(4.0, 0.06)
			hm._test_clock_ms = 4670 # 170ms > 140ms yield window
			var roll_fired := false
			for _ri in range(4):
				hm._test_clock_ms += 60
				if hm.update_rolling(4.0, 0.06):
					roll_fired = true
			var rolls_after_fast := hm.roll_pulse_count
			hm._test_clock_ms += 100
			var roll_slow_silent := not hm.update_rolling(0.5, 0.20) and hm.roll_pulse_count == rolls_after_fast
			_assert_true(
				roll_yielded and rolls_after_fast > rolls_before and roll_fired and hm.last_primitive_name == "LOW_TICK" and roll_slow_silent,
				"update_rolling yields for 140ms after impact, fires LOW_TICK pulses at high speed (pulses=%d), and stays silent at 0.5 m/s" % (rolls_after_fast - rolls_before)
			)

			# 23g. strength = "off" suppresses every haptic call cleanly.
			hm.set_haptics_settings("off", true)
			hm._test_clock_ms = 5500
			var off_all_false := (
				not hm.play_vernier_tick(true)
				and not hm.play_power_notch(0.8)
				and not hm.play_power_bow_tick(0.9, true)
				and not hm.play_power_bow_max()
				and not hm.update_power_bow_hold(0.95, 0.30)
				and not hm.play_cancel_zone_enter()
				and not hm.play_cue_strike(7.0)
				and not hm.play_ball_hit(2.0)
				and not hm.play_cushion(1.5)
				and not hm.play_jaw(1.0)
				and not hm.play_pocket(false)
				and not hm.play_hot_ignition(3)
				and not hm.update_rolling(4.5, 0.20)
				and not hm.play_ui_tap()
			)
			_assert_true(off_all_false, "haptics_strength='off' cleanly suppresses all haptic API calls")
			hm.set_haptics_settings("medium", true)
			hm._test_clock_ms = -1

			# 23h. MobileControls VernierWheel & PullPowerGauge bow signals wired live into HapticsManager (zero double-trigger).
			var vernier_ticks: Array[bool] = []
			var on_vtick := func(is_major: bool) -> void: vernier_ticks.append(is_major)
			mc.haptic_vernier_tick.connect(on_vtick)
			hm.reset_telemetry()
			hm._test_clock_ms = 6000
			mc._vernier._raw_scroll = 0.0
			mc._vernier._last_tick_bucket = 0
			for _vi in range(5):
				hm._test_clock_ms += 25
				mc._vernier.apply_drag_delta(10.0)
			mc.haptic_vernier_tick.disconnect(on_vtick)
			_assert_true(
				vernier_ticks.size() == 5
				and vernier_ticks[0] == false
				and vernier_ticks[4] == true
				and hm.total_events_fired == 5
				and hm.last_primitive_name == "TICK",
				"MobileControls VernierWheel drag emits minor/major haptic_vernier_tick signals wired live to HapticsManager (%s)" % str(vernier_ticks)
			)

			var bow_max_hits: Array[int] = [0]
			var on_bow_max := func() -> void: bow_max_hits[0] += 1
			mc.haptic_power_bow_max.connect(on_bow_max)
			hm.reset_telemetry()
			hm._test_clock_ms = 7000
			mc._power_gauge._begin_drag(Vector2(43.0, 50.0))
			mc._power_gauge._mouse_dragging = true
			# Pull progressively across low -> mid -> high -> full bow (99%+).
			var pull_ratios_test: Array[float] = [0.15, 0.45, 0.85, 0.995]
			var active_ratio_at_max := 0.0
			for pr in pull_ratios_test:
				hm._test_clock_ms += 45
				mc._power_gauge._update_drag(Vector2(43.0, 50.0 + pr * MobileControls.PullPowerGauge.PULL_TRAVEL_PX))
			active_ratio_at_max = mc.get_active_bow_pull_ratio()
			mc._power_gauge.cancel_active_drag(false)
			mc.haptic_power_bow_max.disconnect(on_bow_max)
			hm._test_clock_ms = -1
			_assert_true(
				bow_max_hits[0] == 1
				and active_ratio_at_max >= 0.985
				and hm.total_events_fired == 5
				and hm.last_event_kind == "power_bow_max"
				and hm.last_primitive_name == "QUICK_RISE"
				and hm.last_step_count == 2
				and is_equal_approx(mc.get_active_bow_pull_ratio(), 0.0),
				"PullPowerGauge live drag emits single-fired bow ticks + bow_max_reached into HapticsManager (events=%d, max_hits=%d, peak_r=%.3f)" % [hm.total_events_fired, bow_max_hits[0], active_ratio_at_max]
			)

		# 23h. export_presets.cfg vibrate permission & Zero-Tofu NotoSansSC check on new haptics UI copy.
		var presets_txt := FileAccess.get_file_as_string("res://export_presets.cfg")
		_assert_true(
			presets_txt.contains("permissions/vibrate=true") and presets_txt.contains("gradle_build/use_gradle_build=false"),
			"export_presets.cfg enables permissions/vibrate=true with zero Gradle build dependency"
		)
		var haptics_copy_samples: Array[String] = [
			"线性触感反馈",
			"安卓线性马达碰撞、微调齿轮与蓄力手感",
			"关闭", "轻柔", "标准", "强劲",
			"滚球台呢微震",
			"高速滚球时叠加极轻低频滚布颗粒触感",
			"开启",
		]
		var haptics_glyph_missing := 0
		for h_txt in haptics_copy_samples:
			haptics_glyph_missing += UiFont.find_missing_chars(h_txt).size()
		_assert_true(
			haptics_glyph_missing == 0,
			"All new Haptics Settings UI strings have 0 missing NotoSansSC glyphs (missing=%d)" % haptics_glyph_missing
		)

		# ------------------------------------------------------------------
		# 24. Quest 2 VR Crisp 90Hz GPU Profile, Zero-Nausea Static World
		#     Stability, Single-Right / Single-Left Controller & High-Res UI Audit
		# ------------------------------------------------------------------
		print("--- Section 24: Quest 2 VR Crisp 90Hz & Zero-Nausea Comfort Audit ---")

		# 24a. Desktop/headless must NOT report VR platform and preserves 'ultra' preset.
		gset.apply_preset("ultra")
		gmgr.apply_all(gset, false)
		_assert_true(
			not GraphicsSettings.is_vr_platform()
			and not _pending_root.is_vr_mode
			and _pending_root.camera_rig.current == true
			and gset.preset == "ultra",
			"Desktop/headless keeps is_vr_platform() == false, is_vr_mode == false, CameraRig active, and 'ultra' preset untouched"
		)

		# 24b. Crisp Quest 2 VR 90Hz GPU Profile (MSAA_4X + 1.0x Native + Low Foveation) & Desktop/Mobile Zero-Regression!
		var vrs: VrSessionManager = _pending_root.vr_session
		var vp_vr := _pending_root.get_viewport()
		var env_vr: Environment = _pending_root.world_env.environment
		gmgr.set_vr_coach_enabled(false)
		gmgr.apply_all(gset, true)
		var vr_gpu_profile_ok: bool = (
			vp_vr != null
			and vp_vr.msaa_3d == Viewport.MSAA_4X
			and vp_vr.screen_space_aa == Viewport.SCREEN_SPACE_AA_DISABLED
			and not vp_vr.use_taa
			and not vp_vr.use_debanding
			and is_equal_approx(vp_vr.scaling_3d_scale, 1.0)
			and env_vr != null
			and env_vr.background_mode == Environment.BG_COLOR
			and env_vr.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR
			and is_equal_approx(env_vr.ambient_light_energy, 0.48)
			and not env_vr.ssao_enabled
			and not env_vr.ssil_enabled
			and not env_vr.ssr_enabled
			and not env_vr.glow_enabled
			and not env_vr.adjustment_enabled
			and env_vr.tonemap_mode == Environment.TONE_MAPPER_LINEAR
			and is_equal_approx(env_vr.tonemap_exposure, 1.0)
			and tb.is_vr_low_spec_lighting()
			and tb.get_active_canopy_light_count() == 1
			and tb.get_shadow_casting_light_count() == 0
			and not tb.is_reflection_probe_enabled()
			and not tb.is_contact_ao_enabled()
			and not coach.is_avatar_enabled()
			and not _pending_root.vfx.is_vfx_enabled()
			and is_equal_approx(_pending_root.ball_manager.get_wear_strength(), 0.0)
			and is_equal_approx(vrs.render_target_size_multiplier, 1.0)
			and vrs.foveation_level == 1
			and vrs.foveation_dynamic == true
		)
		_assert_true(
			vr_gpu_profile_ok,
			"Crisp VR 90Hz profile enforces MSAA_4X, rt_mult=1.0, foveation_level=1(dynamic), 1 shadowless spotlight, BG_COLOR, LINEAR tonemap, adjustment=false, probe=off, AO=off, coach=off"
		)

		# Restore desktop 'ultra' profile and confirm zero regression on desktop & mobile preset definitions.
		gmgr.apply_all(gset, false)
		var desktop_restored_ok: bool = (
			gset.preset == "ultra"
			and not tb.is_vr_low_spec_lighting()
			and tb.get_active_canopy_light_count() == 3
			and tb.get_shadow_casting_light_count() == 3
			and tb.is_reflection_probe_enabled()
			and tb.is_contact_ao_enabled()
			and env_vr.background_mode == Environment.BG_SKY
			and env_vr.adjustment_enabled == true
			and env_vr.tonemap_mode == Environment.TONE_MAPPER_AGX
			and coach.is_avatar_enabled() == true
			and int(GraphicsSettings.PRESETS["high"]["shadow_quality"]) == 2
			and int(GraphicsSettings.PRESETS["ultra"]["shadow_quality"]) == 3
		)
		_assert_true(
			desktop_restored_ok,
			"Desktop 'ultra' & mobile 'high' graphics profiles restore 100% untouched after Crisp VR 90Hz check"
		)

		# 24c. Quest-Home Static LOCAL Rig (+0.56m), Single-Shot Initial Align (never 8-frame head-fighting!), & Discrete Comfort Teleports.
		_assert_true(
			vrs != null
			and not vrs.is_vr_active()
			and vrs.xr_origin != null
			and is_equal_approx(VrSessionManager.FIRST_PERSON_EYE_Y, 0.56)
			and is_equal_approx(vrs.xr_origin.position.y, 0.56)
			and vrs.preferred_play_area_mode == XRInterface.XR_PLAY_AREA_SITTING
			and is_equal_approx(vrs.render_target_size_multiplier, 1.0)
			and vrs._align_frames_remaining == 1
			and vrs.xr_camera != null
			and not vrs.xr_camera.current
			and vrs.left_controller != null
			and vrs.left_controller.tracker == "left_hand"
			and vrs.right_controller != null
			and vrs.right_controller.tracker == "right_hand",
			"VrSessionManager initializes LOCAL eye-level XROrigin3D (+0.56m), rt_mult=1.0, single-shot align (_align_frames_remaining=1), inactive headless XRCamera3D & controllers"
		)
		_assert_true(
			is_equal_approx(VrSessionManager._pick_preferred_refresh_rate([72.0, 80.0, 90.0]), 90.0)
			and is_equal_approx(VrSessionManager._pick_preferred_refresh_rate([72.0, 80.0]), 80.0)
			and is_equal_approx(VrSessionManager._pick_preferred_refresh_rate([72.0]), 72.0),
			"VrSessionManager selects 90Hz first with clean 80Hz / 72Hz fallback"
		)

		# Simulate real off-center & rotated LOCAL head pose -> discrete snap_behind_cue_ball places eyes at exact Y=0.56m facing +X!
		vrs.reset_height_offset()
		vrs.xr_camera.transform = Transform3D(Basis(Vector3.UP, 0.68), Vector3(0.16, -0.24, 0.12))
		vrs.snap_behind_cue_ball(Vector3(-0.635, ball_r, 0.0), 0.0)
		var eye_world_xf: Transform3D = vrs.xr_camera.global_transform
		var eye_pos: Vector3 = eye_world_xf.origin
		var eye_fwd: Vector3 = -eye_world_xf.basis.z
		vrs.xr_camera.transform = Transform3D.IDENTITY
		vrs.snap_behind_cue_ball(Vector3(-0.635, ball_r, 0.0), 0.0)
		var pos_before_orbit: Vector3 = vrs.xr_origin.position
		vrs.orbit_around_cue_ball(Vector3(-0.635, ball_r, 0.0), deg_to_rad(30.0))
		var pos_after_orbit: Vector3 = vrs.xr_origin.position
		var rail_clamped: Vector2 = VrSessionManager.clamp_xz_outside_table(Vector2(0.10, 0.10), 1.27, 0.635)
		vrs.pulse_hand("right", 160.0, 0.5, 0.03)
		_assert_true(
			eye_pos.x < -1.45
			and absf(eye_pos.z) < 0.01
			and absf(eye_pos.y - 0.56) < 0.002
			and eye_fwd.dot(Vector3(1.0, 0.0, 0.0)) > 0.99
			and pos_before_orbit.distance_to(pos_after_orbit) > 0.30
			and absf(pos_after_orbit.y - 0.56) < 0.005
			and (absf(rail_clamped.x) >= 1.27 + 0.34 or absf(rail_clamped.y) >= 0.635 + 0.34)
			and vrs.haptic_pulse_count == 1,
			"LOCAL discrete snap_behind_cue_ball compensates real head pose to exact Y=%.2fm & discrete orbit_around_cue_ball steps cleanly" % eye_pos.y
		)

		# Verify strictly single-shot initial align (even if 8 requested!), 1-frame IDENTITY settle wait in active VR, & NO yank on session_focussed!
		vrs.request_first_person_align(8)
		var clamped_to_one := (vrs._align_frames_remaining == 1)
		var align_1 := vrs.consume_pending_first_person_align()
		var align_2 := vrs.consume_pending_first_person_align()

		vrs.vr_active = true
		vrs.xr_camera.transform = Transform3D.IDENTITY
		vrs.request_first_person_align()
		var settle_wait_frame := (not vrs.consume_pending_first_person_align()) and vrs.is_first_person_align_pending()
		var settle_snap_once := vrs.consume_pending_first_person_align() and (not vrs.is_first_person_align_pending())
		var settle_done := not vrs.consume_pending_first_person_align()
		vrs._on_openxr_session_focussed()
		var focus_no_yank := not vrs.is_first_person_align_pending()
		vrs.vr_active = false

		vrs.reset_height_offset()
		var h1 := vrs.cycle_height_preset()
		var off1 := vrs.get_height_offset()
		var h2 := vrs.cycle_height_preset()
		var off2 := vrs.get_height_offset()
		var h3 := vrs.cycle_height_preset()
		var off3 := vrs.get_height_offset()
		_assert_true(
			clamped_to_one and align_1 and not align_2
			and settle_wait_frame and settle_snap_once and settle_done and focus_no_yank
			and h1.contains("低姿") and is_equal_approx(off1, -0.16)
			and h2.contains("高视") and is_equal_approx(off2, 0.24)
			and h3.contains("标准") and is_equal_approx(off3, 0.0)
			and is_equal_approx(vrs.xr_origin.position.y, 0.56),
			"Single-shot align (_align_frames_remaining=1), 1-frame IDENTITY settle wait, zero focus-yank & LOCAL height presets (%.2f -> %.2f -> %.2f) verified" % [off1, off2, off3]
		)

		# 24d. Crisp High-Res VrWorldUi SubViewports (1152x384 / 1024x136 / 880x770), Anisotropic Filtering, 2Hz Throttle & 1.05m Menu Click.
		var vr_ui := VrWorldUi.new()
		vr_ui.name = "TestVrWorldUi"
		_pending_root.add_child(vr_ui)
		var vr_cue := VrCueController.new()
		vr_cue.name = "TestVrCueController"
		_pending_root.add_child(vr_cue)
		vr_cue.setup(vrs, vr_ui, _pending_root)

		var board_mat := vr_ui._board_mesh.material_override as StandardMaterial3D
		var quick_mat := vr_ui._quick_mesh.material_override as StandardMaterial3D
		var menu_mat := vr_ui._menu_mesh.material_override as StandardMaterial3D
		var vp_sizes_ok := (
			vr_ui._board_vp.size == Vector2i(1152, 384)
			and vr_ui._quick_vp.size == Vector2i(1024, 136)
			and vr_ui._menu_vp.size == Vector2i(880, 770)
			and board_mat != null and board_mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			and quick_mat != null and quick_mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			and menu_mat != null and menu_mat.texture_filter == BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
			and vr_ui.get_controls_hint_text() == VrWorldUi.CONTROLS_HINT_RIGHT
			and VrWorldUi.CONTROLS_HINT_RIGHT.contains("A键站到白球后")
		)
		# Initial tick draws frame 1 immediately.
		vr_ui.tick(0.016)
		var draws_after_init := vr_ui.board_redraw_count
		# Repeated telemetry changes within < 0.50s must be throttled (0 extra redraws!).
		for _ti in range(5):
			vr_ui.update_telemetry("自由练球", _ti + 1, 3.0 + float(_ti) * 0.5, false, 0.0, 0.0, 3.0, "专业简洁", "green")
			vr_ui.tick(0.05)
		var draws_throttled := vr_ui.board_redraw_count
		# Passing the 0.50s interval triggers exactly 1 throttled redraw.
		vr_ui.tick(0.30)
		var draws_after_half_sec := vr_ui.board_redraw_count
		# Urgent shot callout bypasses the 2Hz throttle immediately!
		vr_ui.show_callout({"title": "空心入袋", "points": 300, "is_scratch": false}, 3, 2)
		vr_ui.tick(0.016)
		var draws_after_callout := vr_ui.board_redraw_count

		var head_xf := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.56, 1.50))
		vr_ui.open_menu(head_xf)
		var menu_dist := vr_ui._menu_root.global_position.distance_to(Vector3(head_xf.origin.x, vr_ui._menu_root.global_position.y, head_xf.origin.z))
		var ray_hit := vr_ui.intersect_menu_ray(head_xf.origin, -head_xf.basis.z)
		var clicked_actions: Array[String] = []
		vr_ui.menu_action_requested.connect(func(aid: String) -> void: clicked_actions.append(aid))
		vr_ui.set_menu_hover_uv(Vector2(0.5, 0.15), true)
		var click_ok := vr_ui.click_hovered_button()
		vr_ui.close_menu()
		_assert_true(
			vp_sizes_ok
			and draws_after_init == 1
			and draws_throttled == 1
			and draws_after_half_sec == 2
			and draws_after_callout == 3
			and absf(menu_dist - 1.05) < 0.02
			and bool(ray_hit.get("hit", false))
			and click_ok
			and clicked_actions == ["free_play"]
			and not vr_ui.is_menu_open(),
			"VrWorldUi enforces 1152x384/1024x136/880x770 SubViewports, anisotropic filtering, 2Hz throttle (1->1->2->3), zero-nausea hint & 1.05m Menu click"
		)

		# 24e. Zero-Nausea Static World Comfort Regression + Subtle Rings + Single Right-Controller Full Flow!
		var l_torus := vr_cue._left_ring.mesh as TorusMesh
		var r_torus := vr_cue._right_ring.mesh as TorusMesh
		var subtle_rings_ok := (
			l_torus != null and r_torus != null
			and l_torus.outer_radius <= 0.0155 and l_torus.inner_radius <= 0.0115
			and r_torus.outer_radius <= 0.0155 and r_torus.inner_radius <= 0.0115
			and vr_cue._left_ring_mat.albedo_color.a <= 0.40
			and vr_cue._right_ring_mat.albedo_color.a <= 0.40
		)
		_assert_true(
			subtle_rings_ok,
			"Controller rings shrunk to sleek non-distracting radius (outer=%.3fm, inner=%.3fm, idle alpha=%.2f)" % [r_torus.outer_radius, r_torus.inner_radius, vr_cue._right_ring_mat.albedo_color.a]
		)

		_pending_root.enter_free_play()
		_pending_root.aim_yaw = 0.0
		_pending_root.tip_x = 0.0
		_pending_root.tip_y = 0.0
		vrs.clear_test_controller_overrides()
		vrs.hand_tracker.clear_test_overrides()
		vrs.set_test_controller_active("left", false)
		vrs.set_test_controller_active("right", true)
		vrs.reset_height_offset()
		vrs.snap_behind_cue_ball(_pending_root.vr_get_cue_ball_pos(), 0.0)
		vr_cue.clear_test_controller_inputs()

		# Wildly wave Right Controller -> aim_yaw MUST NOT change & laser MUST stay hidden!
		var wild_poses: Array[Dictionary] = [
			{"pos": Vector3(-1.10, 0.35, 0.25), "dir": Vector3(0.6, -0.5, -0.5).normalized(), "primary": Vector2.ZERO},
			{"pos": Vector3(-0.30, 0.40, -0.35), "dir": Vector3(-0.7, -0.4, 0.6).normalized(), "primary": Vector2.ZERO},
			{"pos": Vector3(-0.85, 0.28, 0.45), "dir": Vector3(0.2, -0.8, -0.5).normalized(), "primary": Vector2.ZERO},
			{"pos": Vector3(-1.25, 0.42, -0.15), "dir": Vector3(0.9, -0.3, 0.2).normalized(), "primary": Vector2.ZERO},
		]
		var laser_leaked := false
		for wp in wild_poses:
			vr_cue.set_test_controller_input("right", wp)
			vr_cue.update_vr(0.016, true)
			if vr_cue.is_laser_visible():
				laser_leaked = true
		var passive_zero_spin: bool = is_equal_approx(_pending_root.aim_yaw, 0.0) and not laser_leaked

		# Non-linear precision aim curve sanity check.
		var spd_dead := VrCueController.compute_aim_angular_speed(0.10)
		var spd_nudge := VrCueController.compute_aim_angular_speed(0.32)
		var spd_full := VrCueController.compute_aim_angular_speed(1.0)
		var spd_left := VrCueController.compute_aim_angular_speed(-1.0)
		var aim_curve_ok := (
			is_equal_approx(spd_dead, 0.0)
			and spd_nudge > 0.05 and spd_nudge < 0.25
			and is_equal_approx(spd_full, 1.35)
			and is_equal_approx(spd_left, -1.35)
		)

		# ZERO-NAUSEA ASSERTION: Right Thumbstick Left/Right AND Up/Down MUST rotate aim_yaw cleanly
		# WITHOUT moving XROrigin3D.position or XROrigin3D.rotation by even 1e-5!
		var orig_pos_pre_r := vrs.xr_origin.position
		var orig_rot_pre_r := vrs.xr_origin.rotation
		for _si in range(12):
			vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "primary": Vector2(0.85, 0.0)})
			vr_cue.update_vr(0.025, true)
		var yaw_after_r_stick: float = _pending_root.aim_yaw
		var pos_drift_lr := orig_pos_pre_r.distance_to(vrs.xr_origin.position)
		var rot_drift_lr := orig_rot_pre_r.distance_to(vrs.xr_origin.rotation)
		for _ui in range(12):
			vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "primary": Vector2(0.0, 0.90)})
			vr_cue.update_vr(0.025, true)
		var pos_drift_ud := orig_pos_pre_r.distance_to(vrs.xr_origin.position)
		var rot_drift_ud := orig_rot_pre_r.distance_to(vrs.xr_origin.rotation)
		var static_world_r_ok := (pos_drift_lr < 1e-5 and rot_drift_lr < 1e-5 and pos_drift_ud < 1e-5 and rot_drift_ud < 1e-5)

		# Right Grip + Right Stick adjusts English/Spin (still 100% static world!), Stick Click resets tip to (0, 0)!
		var yaw_before_r_spin: float = _pending_root.aim_yaw
		for _spi in range(10):
			vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "grip": 0.95, "primary": Vector2(0.85, 0.75)})
			vr_cue.update_vr(0.025, true)
		var r_spin_moved_ok: bool = (
			_pending_root.tip_x > 0.08 and _pending_root.tip_y > 0.08
			and is_equal_approx(_pending_root.aim_yaw, yaw_before_r_spin)
			and orig_pos_pre_r.distance_to(vrs.xr_origin.position) < 1e-5
		)
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "grip": 0.0, "primary": Vector2.ZERO, "primary_click": true})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "primary_click": false})
		vr_cue.update_vr(0.016, true)
		var r_spin_reset_ok: bool = (is_equal_approx(_pending_root.tip_x, 0.0) and is_equal_approx(_pending_root.tip_y, 0.0))

		# Right A button cleanly performs 1 discrete Comfort Snap behind the cue ball facing the new aim_yaw!
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "ax_button": true})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "ax_button": false})
		vr_cue.update_vr(0.016, true)
		var r_a_snapped_ok := (
			orig_pos_pre_r.distance_to(vrs.xr_origin.position) > 0.15
			and (-vrs.xr_origin.basis.z).dot(Vector3(cos(yaw_after_r_stick), 0.0, sin(yaw_after_r_stick))) > 0.99
		)

		# Right B button opens Menu at 1.05m & Right Trigger clicks button 0!
		clicked_actions.clear()
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, 0.0, 0.0), "by_button": true})
		vr_cue.update_vr(0.016, true)
		var r_b_opened := vr_ui.is_menu_open()
		var r_btn0_pos := vr_ui.get_menu_button_world_center(0)
		var r_ctrl_o := vrs.get_head_world_position() + Vector3(0.0, -0.10, 0.0)
		var r_ray_to_btn0 := (r_btn0_pos - r_ctrl_o).normalized()
		vr_cue.set_test_controller_input("right", {"pos": r_ctrl_o, "dir": r_ray_to_btn0, "by_button": false, "trigger": 0.90, "trigger_click": true})
		vr_cue.update_vr(0.016, true)
		var r_menu_click_ok := (vr_cue.is_laser_visible() and clicked_actions == ["free_play"])
		vr_cue.set_test_controller_input("right", {"pos": r_ctrl_o, "dir": r_ray_to_btn0, "by_button": true, "trigger": 0.0, "trigger_click": false})
		vr_cue.update_vr(0.016, true)
		var r_b_closed := not vr_ui.is_menu_open()

		# Right Trigger physical pullback+release AND seated stick-power fire!
		_pending_root.enter_free_play()
		_pending_root.aim_yaw = 0.0
		var r_hap_pre := vrs.haptic_pulse_count
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.016, true)
		var r_chg_started := (vr_cue.is_charging_stroke() and vr_cue.get_charging_hand_side() == "right")
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.16, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.16, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.0})
		vr_cue.update_vr(0.016, true)
		var r_phys_fire_ok: bool = (_pending_root.phase == _pending_root.PlayPhase.SIMULATING and vrs.haptic_pulse_count > r_hap_pre and vrs.last_haptic_hand == "right")
		_pending_root.replay_ctrl.stop()
		_pending_root.enter_free_play()
		_pending_root.aim_yaw = 0.0

		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90, "primary": Vector2.ZERO})
		vr_cue.update_vr(0.016, true)
		for _rpi in range(12):
			vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90, "primary": Vector2(0.0, -0.95)})
			vr_cue.update_vr(0.03, true)
		var r_stick_pull_m := vr_cue.get_current_pullback_m()
		vr_cue.set_test_controller_input("right", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.0, "primary": Vector2.ZERO})
		vr_cue.update_vr(0.016, true)
		var r_stick_fire_ok: bool = (r_stick_pull_m >= 0.10 and _pending_root.phase == _pending_root.PlayPhase.SIMULATING)
		_pending_root.replay_ctrl.stop()
		vr_cue.clear_test_controller_inputs()
		_assert_true(
			passive_zero_spin and aim_curve_ok and yaw_after_r_stick > 0.15 and static_world_r_ok
			and r_spin_moved_ok and r_spin_reset_ok and r_a_snapped_ok
			and r_b_opened and r_menu_click_ok and r_b_closed
			and r_chg_started and r_phys_fire_ok and r_stick_fire_ok,
			"Single Right-Controller verified: 0 passive drift, stick aims (yaw=%.2f) with 0.0000m world drift, Grip+Stick English, A discrete snap, B menu click & Trigger phys/stick fire (%.2fm)" % [yaw_after_r_stick, r_stick_pull_m]
		)

		# 24f. Single Left-Controller Full Flow (Static World, Safe <4cm Cancel, Push-Through, Seated Stick-Power, X Snap, Y Menu) + Zero Auto-Yank After Shot/Replay/BIH!
		_pending_root.enter_free_play()
		_pending_root.aim_yaw = 0.0
		vrs.set_test_controller_active("left", true)
		vrs.set_test_controller_active("right", false)
		vrs.snap_behind_cue_ball(_pending_root.vr_get_cue_ball_pos(), 0.0)
		vr_cue.clear_test_controller_inputs()

		# Left Stick aim must ALSO keep XROrigin3D 100% static!
		var orig_pos_pre_l := vrs.xr_origin.position
		var orig_rot_pre_l := vrs.xr_origin.rotation
		for _lsi in range(10):
			vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.2, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "primary": Vector2(0.85, 0.0)})
			vr_cue.update_vr(0.025, true)
		var l_static_aim_ok: bool = (
			float(_pending_root.aim_yaw) > 0.12
			and orig_pos_pre_l.distance_to(vrs.xr_origin.position) < 1e-5
			and orig_rot_pre_l.distance_to(vrs.xr_origin.rotation) < 1e-5
		)
		_pending_root.aim_yaw = 0.0

		# Pullback curve & push-through math check (0..0.30m -> 0.5..10.5 m/s).
		var s0 := VrCueController.map_pullback_to_speed(0.0)
		var s1 := VrCueController.map_pullback_to_speed(0.04)
		var s2 := VrCueController.map_pullback_to_speed(0.15)
		var s3 := VrCueController.map_pullback_to_speed(0.30)
		var push_soft := VrCueController.compute_push_through_speed(0.15, 0.45)
		var push_hard := VrCueController.compute_push_through_speed(0.15, 2.20)
		var curve_ok := (is_equal_approx(s0, 0.5) and is_equal_approx(s3, 10.5) and s0 < s1 and s1 < s2 and s2 < s3 and push_hard > push_soft)

		# 1) Safe <0.04m pullback cancel.
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.016, true)
		var chg_started := (vr_cue.is_charging_stroke() and vr_cue.get_charging_hand_side() == "left")
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.02, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.02, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.0})
		vr_cue.update_vr(0.016, true)
		var safe_cancel_ok: bool = (not vr_cue.is_charging_stroke() and _pending_root.phase == _pending_root.PlayPhase.AIMING)

		# 2) Physical pullback 16cm + release -> real C++ shot + left haptics!
		var haptics_pre := vrs.haptic_pulse_count
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.16, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.16, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.0})
		vr_cue.update_vr(0.016, true)
		var phys_release_ok: bool = (_pending_root.phase == _pending_root.PlayPhase.SIMULATING and vrs.haptic_pulse_count > haptics_pre and vrs.last_haptic_hand == "left")
		_pending_root.replay_ctrl.stop()
		_pending_root.enter_free_play()
		_pending_root.aim_yaw = 0.0

		# 3) Physical push-through strike while holding Trigger.
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.20, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-0.96, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90})
		vr_cue.update_vr(0.04, true)
		var phys_push_ok: bool = (_pending_root.phase == _pending_root.PlayPhase.SIMULATING and not vr_cue.is_charging_stroke())
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-0.96, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.0})
		vr_cue.update_vr(0.016, true)
		_pending_root.replay_ctrl.stop()
		_pending_root.enter_free_play()
		_pending_root.aim_yaw = 0.0

		# 4) Seated Thumbstick Power Fallback (Trigger held + stationary hand + Stick Down -> release fires!).
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90, "primary": Vector2.ZERO})
		vr_cue.update_vr(0.016, true)
		for _pi in range(12):
			vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.90, "primary": Vector2(0.0, -0.95)})
			vr_cue.update_vr(0.03, true)
		var stick_pull_m := vr_cue.get_current_pullback_m()
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.00, 0.35, 0.0), "dir": Vector3(1.0, -0.2, 0.0), "trigger": 0.0, "primary": Vector2.ZERO})
		vr_cue.update_vr(0.016, true)
		var stick_fire_ok: bool = (stick_pull_m >= 0.10 and _pending_root.phase == _pending_root.PlayPhase.SIMULATING)
		_pending_root.replay_ctrl.stop()
		_pending_root.enter_free_play()
		_pending_root.aim_yaw = 0.0

		# 5) X button discrete Comfort Snap + Y button opens Menu & Left Trigger laser clicks button 0!
		vrs.xr_origin.position = Vector3(2.0, 0.9, 1.5)
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.0, 0.35, 0.0), "dir": Vector3(1.0, 0.0, 0.0), "ax_button": true})
		vr_cue.update_vr(0.016, true)
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.0, 0.35, 0.0), "dir": Vector3(1.0, 0.0, 0.0), "ax_button": false})
		vr_cue.update_vr(0.016, true)
		var x_recenter_ok := (vrs.xr_origin.position.x < -1.45 and absf(vrs.xr_origin.position.y - 0.56) < 0.005)

		clicked_actions.clear()
		vr_cue.set_test_controller_input("left", {"pos": Vector3(-1.0, 0.35, 0.0), "dir": Vector3(1.0, 0.0, 0.0), "by_button": true})
		vr_cue.update_vr(0.016, true)
		var y_opened := vr_ui.is_menu_open()
		var btn0_pos := vr_ui.get_menu_button_world_center(0)
		var ctrl_o := vrs.get_head_world_position() + Vector3(0.0, -0.10, 0.0)
		var ray_to_btn0 := (btn0_pos - ctrl_o).normalized()
		vr_cue.set_test_controller_input("left", {"pos": ctrl_o, "dir": ray_to_btn0, "by_button": false, "trigger": 0.90, "trigger_click": true})
		vr_cue.update_vr(0.016, true)
		var menu_laser_on := vr_cue.is_laser_visible()
		vr_cue.set_test_controller_input("left", {"pos": ctrl_o, "dir": ray_to_btn0, "by_button": true, "trigger": 0.0, "trigger_click": false})
		vr_cue.update_vr(0.016, true)
		var y_closed := not vr_ui.is_menu_open()
		vr_cue.clear_test_controller_inputs()

		# 6) main.gd MUST NOT auto-yank XROrigin3D after shot settle, replay end, or BIH confirm in VR!
		_pending_root.is_vr_mode = true
		var anchor_pos := Vector3(1.35, 0.56, 1.15)
		var anchor_rot := Vector3(0.0, 0.42, 0.0)
		vrs.xr_origin.position = anchor_pos
		vrs.xr_origin.rotation = anchor_rot
		_pending_root.phase = _pending_root.PlayPhase.SETTLING
		_pending_root._finish_settling()
		var no_yank_settle := (vrs.xr_origin.position.distance_to(anchor_pos) < 1e-5 and vrs.xr_origin.rotation.distance_to(anchor_rot) < 1e-5)
		_pending_root._on_playback_finished(true)
		var no_yank_replay := (vrs.xr_origin.position.distance_to(anchor_pos) < 1e-5 and vrs.xr_origin.rotation.distance_to(anchor_rot) < 1e-5)
		_pending_root.toggle_ball_in_hand()
		_pending_root.vr_update_ball_in_hand_world(Vector3(-0.40, ball_r, 0.12))
		_pending_root.vr_confirm_ball_in_hand()
		var no_yank_bih := (vrs.xr_origin.position.distance_to(anchor_pos) < 1e-5 and vrs.xr_origin.rotation.distance_to(anchor_rot) < 1e-5)
		_pending_root.is_vr_mode = false

		_assert_true(
			l_static_aim_ok and curve_ok and chg_started and safe_cancel_ok and phys_release_ok and phys_push_ok and stick_fire_ok
			and x_recenter_ok and y_opened and menu_laser_on and clicked_actions == ["free_play"] and y_closed
			and no_yank_settle and no_yank_replay and no_yank_bih,
			"Single Left-Controller (static aim, safe cancel, phys/push/stick fire %.2fm, X snap, Y menu) & zero post-shot/replay/BIH auto-yank verified" % stick_pull_m
		)

		# 24g. VrWorldUi auto-side-flipping & Quick Bar upward-ray clicks!
		vr_ui.update_viewer_side(Vector3(0.0, 0.56, 1.20))
		var side_neg := not vr_ui.is_rail_ui_on_pos_z()
		vr_ui.update_viewer_side(Vector3(0.0, 0.56, -0.80))
		var side_pos := vr_ui.is_rail_ui_on_pos_z()
		vr_ui.update_viewer_side(Vector3(0.0, 0.56, 0.05))
		var side_hyst := vr_ui.is_rail_ui_on_pos_z()
		vr_ui.update_viewer_side(Vector3(0.0, 0.56, 1.20))
		var side_back := not vr_ui.is_rail_ui_on_pos_z()

		vrs.set_test_controller_active("left", true)
		vrs.set_test_controller_active("right", false)
		clicked_actions.clear()
		for q_idx in [0, 3, 4, 6]:
			var q_center := vr_ui.get_quick_button_world_center(q_idx)
			var hand_o := Vector3(q_center.x, 0.35, 0.40)
			var ray_d := (q_center - hand_o).normalized()
			vr_cue.set_test_controller_input("left", {"pos": hand_o, "dir": ray_d, "trigger": 0.90, "trigger_click": true})
			vr_cue.update_vr(0.016, true)
			vr_cue.set_test_controller_input("left", {"pos": hand_o, "dir": ray_d, "trigger": 0.0, "trigger_click": false})
			vr_cue.update_vr(0.016, true)
		var spin_lbl_1: String = _pending_root.vr_cycle_spin_preset()
		_pending_root._on_vr_menu_action("quick_cycle_height")
		var main_h_after: float = vrs.get_height_offset()
		vrs.reset_height_offset()
		vr_cue.clear_test_controller_inputs()
		vrs.clear_test_controller_overrides()
		_assert_true(
			side_neg and side_pos and side_hyst and side_back
			and clicked_actions == ["quick_snap", "quick_cycle_spin", "quick_cycle_height", "toggle_menu"]
			and spin_lbl_1 == "高杆"
			and is_equal_approx(main_h_after, -0.16),
			"VrWorldUi auto-flips rails with hysteresis & Quick Bar upward-ray clicks dispatch %s cleanly (spin=%s, h=%.2f)" % [str(clicked_actions), spin_lbl_1, main_h_after]
		)

		# 24h. Main VR gameplay bridge (charge/cancel/fire/BIH) & Input Mode labels.
		_pending_root.enter_free_play()
		var vr_chg_ok: bool = _pending_root.vr_begin_charge(0.5)
		_pending_root.vr_update_charge(4.2)
		var vr_chg_active: bool = (_pending_root.phase == _pending_root.PlayPhase.CHARGING and is_equal_approx(_pending_root.charge_power, 4.2))
		_pending_root.vr_cancel_charge()
		var vr_cancel_ok: bool = (_pending_root.phase == _pending_root.PlayPhase.AIMING)
		_pending_root.vr_begin_charge(0.5)
		_pending_root.vr_update_charge(3.6)
		var vr_shot_res: Dictionary = _pending_root.vr_fire_shot(3.6)
		var vr_fire_ok: bool = (not vr_shot_res.is_empty() and not vr_shot_res.has("error") and _pending_root.phase == _pending_root.PlayPhase.SIMULATING)
		_pending_root.replay_ctrl.stop()
		_pending_root.enter_free_play()
		_pending_root.toggle_ball_in_hand()
		var vr_bih_valid: bool = _pending_root.vr_update_ball_in_hand_world(Vector3(-0.45, ball_r, 0.15))
		var vr_bih_ok: bool = _pending_root.vr_confirm_ball_in_hand()
		var vr_bih_pos_ok: bool = _pending_root.vr_get_cue_ball_pos().distance_to(Vector3(-0.45, ball_r, 0.15)) < 0.002
		_pending_root.enter_free_play()
		vrs.set_test_controller_active("left", true)
		vrs.set_test_controller_active("right", false)
		var lbl_single_l := vrs.get_input_mode_label()
		vrs.set_test_controller_active("left", false)
		vrs.set_test_controller_active("right", true)
		var lbl_single_r := vrs.get_input_mode_label()
		vrs.set_test_controller_active("left", true)
		var lbl_dual := vrs.get_input_mode_label()
		vrs.clear_test_controller_overrides()
		_assert_true(
			vr_chg_ok and vr_chg_active and vr_cancel_ok and vr_fire_ok and vr_bih_valid and vr_bih_ok and vr_bih_pos_ok
			and lbl_single_l == "单左手柄" and lbl_single_r == "单右手柄" and lbl_dual == "手柄模式",
			"Main VR bridge (charge/cancel/fire/BIH) & controller mode labels (%s / %s / %s) verified" % [lbl_single_l, lbl_single_r, lbl_dual]
		)

		# 24i. Zero-Tofu & Zero-Emoji audit across ALL godot/scripts/vr/*.gd files and static VR UI strings.
		var vr_missing_glyphs := 0
		var vr_emoji_count := 0
		for ui_s in VrWorldUi.get_all_static_ui_strings():
			vr_missing_glyphs += UiFont.find_missing_chars(ui_s).size()
		for vr_path in [
			"res://scripts/vr/vr_hand_tracker.gd",
			"res://scripts/vr/vr_session_manager.gd",
			"res://scripts/vr/vr_cue_controller.gd",
			"res://scripts/vr/vr_world_ui.gd",
		]:
			var src := FileAccess.get_file_as_string(vr_path)
			vr_missing_glyphs += UiFont.find_missing_chars(src).size()
			for ci in range(src.length()):
				var cp := src.unicode_at(ci)
				if cp >= 0x1F000 or (cp >= 0x2600 and cp <= 0x27BF and cp != 0x2605 and cp != 0x2606 and cp != 0x2713):
					vr_emoji_count += 1
		_assert_true(
			vr_missing_glyphs == 0 and vr_emoji_count == 0,
			"All godot/scripts/vr/*.gd files & VR UI strings pass Zero-Tofu (missing=%d) and Zero-Emoji (emojis=%d)" % [vr_missing_glyphs, vr_emoji_count]
		)

		# 24j. Zero GPUParticles3D anywhere in the scene tree (including all VR nodes).
		var total_gpu_particles := 0
		var stack: Array[Node] = [_pending_root]
		while not stack.is_empty():
			var cur: Node = stack.pop_back()
			if cur is GPUParticles3D:
				total_gpu_particles += 1
			for ch in cur.get_children():
				stack.append(ch)
		_assert_true(
			total_gpu_particles == 0,
			"Zero GPUParticles3D nodes exist anywhere in the scene tree including VR subsystems (found=%d)" % total_gpu_particles
		)

		vr_cue.queue_free()
		vr_ui.queue_free()
		_test_gset = gset

		# ------------------------------------------------------------------
		# 25. LAN PVP Multiplayer (Protocol, Discovery, Session,
		#     Authoritative Sync, Turn Voice/Haptics, UI & Zero-Tofu)
		# ------------------------------------------------------------------
		print("--- Section 25: LAN PVP Multiplayer Audit ---")

		# 25a. LanProtocol unit tests.
		var msg_a := LanProtocol.encode_message("ping", {"ts": 1234})
		var msg_b := LanProtocol.encode_message("pong", {"ts": 5678})
		var sticky := PackedByteArray()
		sticky.append_array(msg_a)
		sticky.append_array(msg_b)
		var ext_sticky := LanProtocol.extract_frames(sticky)
		var sticky_frames: Array = ext_sticky["frames"]
		var sticky_ok := (
			str(ext_sticky["error"]).is_empty()
			and (ext_sticky["remaining"] as PackedByteArray).is_empty()
			and sticky_frames.size() == 2
			and str((sticky_frames[0] as Dictionary)["t"]) == "ping"
			and int(((sticky_frames[0] as Dictionary)["p"] as Dictionary)["ts"]) == 1234
			and str((sticky_frames[1] as Dictionary)["t"]) == "pong"
			and int(((sticky_frames[1] as Dictionary)["p"] as Dictionary)["ts"]) == 5678
		)

		var split_idx := msg_a.size() - 3
		var part1 := msg_a.slice(0, split_idx)
		var part2 := msg_a.slice(split_idx, msg_a.size())
		var ext_half1 := LanProtocol.extract_frames(part1)
		var half_buf := PackedByteArray()
		half_buf.append_array(ext_half1["remaining"] as PackedByteArray)
		half_buf.append_array(part2)
		var ext_half2 := LanProtocol.extract_frames(half_buf)
		var half_ok := (
			str(ext_half1["error"]).is_empty()
			and (ext_half1["frames"] as Array).is_empty()
			and str(ext_half2["error"]).is_empty()
			and (ext_half2["frames"] as Array).size() == 1
			and str(((ext_half2["frames"] as Array)[0] as Dictionary)["t"]) == "ping"
		)

		var zero_len_buf := PackedByteArray([0, 0, 0, 0])
		var over_len := LanProtocol.MAX_FRAME_BYTES + 1
		var over_len_buf := PackedByteArray([
			(over_len >> 24) & 0xFF,
			(over_len >> 16) & 0xFF,
			(over_len >> 8) & 0xFF,
			over_len & 0xFF,
		])
		var bad_json_body := "{bad".to_utf8_buffer()
		var bad_json_buf := PackedByteArray([0, 0, 0, bad_json_body.size()])
		bad_json_buf.append_array(bad_json_body)
		var reject_framing_ok := (
			LanProtocol.encode_message("").is_empty()
			and not str(LanProtocol.extract_frames(zero_len_buf)["error"]).is_empty()
			and not str(LanProtocol.extract_frames(over_len_buf)["error"]).is_empty()
			and not str(LanProtocol.extract_frames(bad_json_buf)["error"]).is_empty()
		)

		var ipv4_ok := (
			LanProtocol.is_valid_ipv4("127.0.0.1")
			and LanProtocol.is_valid_ipv4("192.168.1.10")
			and LanProtocol.is_valid_ipv4("0.0.0.0")
			and LanProtocol.is_valid_ipv4("255.255.255.255")
			and not LanProtocol.is_valid_ipv4("")
			and not LanProtocol.is_valid_ipv4("192.168.01.1")
			and not LanProtocol.is_valid_ipv4("256.0.0.1")
			and not LanProtocol.is_valid_ipv4("1.2.3")
			and not LanProtocol.is_valid_ipv4("a.b.c.d")
			and not LanProtocol.is_valid_ipv4("1.2.3.4.5")
			and LanProtocol.is_private_lan_ipv4("192.168.1.5")
			and LanProtocol.is_private_lan_ipv4("10.0.0.1")
			and LanProtocol.is_private_lan_ipv4("172.16.0.1")
			and LanProtocol.is_private_lan_ipv4("172.31.255.254")
			and not LanProtocol.is_private_lan_ipv4("172.15.0.1")
			and not LanProtocol.is_private_lan_ipv4("172.32.0.1")
			and not LanProtocol.is_private_lan_ipv4("8.8.8.8")
			and not LanProtocol.is_private_lan_ipv4("127.0.0.1")
		)

		var ep_pure := LanProtocol.parse_host_endpoint("192.168.1.105")
		var ep_port := LanProtocol.parse_host_endpoint("192.168.1.105:19850")
		var ep_fw := LanProtocol.parse_host_endpoint("192.168.1.105：19852")
		var ep_bad1 := LanProtocol.parse_host_endpoint("")
		var ep_bad2 := LanProtocol.parse_host_endpoint("192.168.1.105:0")
		var ep_bad3 := LanProtocol.parse_host_endpoint("192.168.1.105:70000")
		var ep_bad4 := LanProtocol.parse_host_endpoint("192.168.1.105:abc")
		var ep_bad5 := LanProtocol.parse_host_endpoint("1.2.3.4:1:2")
		var ep_bad6 := LanProtocol.parse_host_endpoint("999.1.1.1")
		var ep_ok := (
			bool(ep_pure["ok"]) and str(ep_pure["ip"]) == "192.168.1.105" and int(ep_pure["port"]) == LanProtocol.DEFAULT_GAME_PORT
			and bool(ep_port["ok"]) and str(ep_port["ip"]) == "192.168.1.105" and int(ep_port["port"]) == 19850
			and bool(ep_fw["ok"]) and str(ep_fw["ip"]) == "192.168.1.105" and int(ep_fw["port"]) == 19852
			and not bool(ep_bad1["ok"]) and not bool(ep_bad2["ok"]) and not bool(ep_bad3["ok"])
			and not bool(ep_bad4["ok"]) and not bool(ep_bad5["ok"]) and not bool(ep_bad6["ok"])
		)

		var nick_clean := LanProtocol.sanitize_nickname("  🔥台球王🏆  ")
		var nick_long := LanProtocol.sanitize_nickname("一二三四五六七八九十甲乙丙丁")
		var nick_sym := LanProtocol.sanitize_nickname("★高手")
		var nick_fb := LanProtocol.sanitize_nickname("🔥🏆", "台球手")
		var nick_ok := (
			nick_clean == "台球王"
			and nick_long.length() == 12
			and nick_sym == "★高手"
			and nick_fb == "台球手"
		)
		var rules_ok := (
			LanProtocol.PROTOCOL_VERSION == 2
			and LanProtocol.clamp_aim_assist_level(-5) == 0
			and LanProtocol.clamp_aim_assist_level(0) == 0
			and LanProtocol.clamp_aim_assist_level(2) == 2
			and LanProtocol.clamp_aim_assist_level(3) == 3
			and LanProtocol.clamp_aim_assist_level(9) == 3
			and LanProtocol.get_aim_assist_label(0) == "实战短线"
			and LanProtocol.get_aim_assist_label(1) == "老炮准星"
			and LanProtocol.get_aim_assist_label(2) == "职业盲打"
			and LanProtocol.get_aim_assist_label(3) == "物理透视"
			and LanProtocol.get_aim_assist_label(99) == "物理透视"
			and LanProtocol.validate_network_aim_mode("geometric_pro") == "geometric_pro"
			and LanProtocol.validate_network_aim_mode("sight_line") == "sight_line"
			and LanProtocol.validate_network_aim_mode("pro_none") == "pro_none"
			and LanProtocol.validate_network_aim_mode("physics_lab") == "physics_lab"
			and LanProtocol.validate_network_aim_mode("clean_pro") == ""
			and LanProtocol.validate_network_aim_mode(0) == ""
			and LanProtocol.format_room_rules_short("geometric_pro", true) == "实战短线 · 允许俯视"
			and LanProtocol.format_room_rules_short("pro_none", false) == "职业盲打 · 禁俯视"
			and LanProtocol.format_room_rules_short("physics_lab", true) == "物理透视 · 允许俯视"
		)
		_assert_true(
			sticky_ok and half_ok and reject_framing_ok and ipv4_ok and ep_ok and nick_ok and rules_ok,
			"25a LanProtocol verified (sticky=%s, half=%s, reject=%s, ipv4=%s, endpoint=%s, nick=%s, rules=%s)" % [str(sticky_ok), str(half_ok), str(reject_framing_ok), str(ipv4_ok), str(ep_ok), str(nick_ok), str(rules_ok)]
		)

		# 25b. LanDiscovery UDP loopback test on non-default port 29847.
		var test_disc_port := 29847
		var disc_browser := LanDiscovery.new()
		var disc_adv := LanDiscovery.new()
		var disc_events: Array[int] = []
		disc_browser.rooms_updated.connect(func(rooms: Array) -> void: disc_events.append(rooms.size()))
		var browse_ok := disc_browser.start_browsing(test_disc_port)
		var adv_ok := disc_adv.start_advertising({
			"room_id": "test_room_25b",
			"room_name": "测试球房25b",
			"host_name": "房主测试",
			"port": 29848,
			"state": "waiting",
			"players": 1,
			"aim_assist_mode": "pro_none",
			"allow_top_down": false,
		}, test_disc_port, ["127.0.0.1"])
		var found_room := {}
		for _di in range(40):
			disc_browser.poll(0.02)
			disc_adv.poll(0.02)
			var list := disc_browser.get_discovered_rooms()
			for r_d in list:
				if str(r_d.get("room_id", "")) == "test_room_25b":
					found_room = r_d
					break
			if not found_room.is_empty():
				break
			OS.delay_msec(10)
		var fields_ok := (
			not found_room.is_empty()
			and str(found_room.get("room_name", "")) == "测试球房25b"
			and str(found_room.get("host_name", "")) == "房主测试"
			and int(found_room.get("port", 0)) == 29848
			and str(found_room.get("state", "")) == "waiting"
			and int(found_room.get("players", 0)) == 1
			and str(found_room.get("aim_assist_mode", "")) == "pro_none"
			and int(found_room.get("aim_assist_level", -1)) == 2
			and bool(found_room.get("allow_top_down", true)) == false
			and not str(found_room.get("profile_hash", "")).is_empty()
			and LanProtocol.is_valid_ipv4(str(found_room.get("ip", "")))
		)
		var events_before_upd := disc_events.size()
		disc_adv.update_room_info({
			"room_id": "test_room_25b",
			"room_name": "测试球房25b",
			"host_name": "房主测试",
			"port": 29848,
			"state": "waiting",
			"players": 1,
			"aim_assist_mode": "physics_lab",
			"allow_top_down": true,
		})
		var rules_upd_ok := false
		for _dru in range(40):
			disc_browser.poll(0.02)
			disc_adv.poll(0.02)
			for r_d in disc_browser.get_discovered_rooms():
				if (
					str(r_d.get("room_id", "")) == "test_room_25b"
					and str(r_d.get("aim_assist_mode", "")) == "physics_lab"
					and int(r_d.get("aim_assist_level", -1)) == 3
					and bool(r_d.get("allow_top_down", false)) == true
				):
					rules_upd_ok = true
					break
			if rules_upd_ok:
				break
			OS.delay_msec(10)
		var sig_rules_upd_ok := disc_events.size() > events_before_upd
		var events_before_play_upd := disc_events.size()
		disc_adv.update_room_info({
			"room_id": "test_room_25b",
			"room_name": "测试球房25b",
			"host_name": "房主测试",
			"port": 29848,
			"state": "playing",
			"players": 2,
			"aim_assist_mode": "physics_lab",
			"allow_top_down": false,
		})
		var upd_ok := false
		for _du in range(40):
			disc_browser.poll(0.02)
			disc_adv.poll(0.02)
			for r_d in disc_browser.get_discovered_rooms():
				if (
					str(r_d.get("room_id", "")) == "test_room_25b"
					and int(r_d.get("players", 0)) == 2
					and str(r_d.get("state", "")) == "playing"
					and str(r_d.get("aim_assist_mode", "")) == "physics_lab"
					and int(r_d.get("aim_assist_level", -1)) == 3
					and bool(r_d.get("allow_top_down", true)) == false
				):
					upd_ok = true
					break
			if upd_ok:
				break
			OS.delay_msec(10)
		var sig_upd_ok := sig_rules_upd_ok and (disc_events.size() > events_before_play_upd)
		disc_adv.stop_advertising()
		disc_browser.stop_browsing()
		var port_probe := PacketPeerUDP.new()
		var rebind_ok := (port_probe.bind(test_disc_port, "*") == OK)
		port_probe.close()
		var disc_clean_ok := (not disc_adv.is_advertising() and not disc_browser.is_browsing() and rebind_ok)
		disc_adv.free()
		disc_browser.free()
		_assert_true(
			browse_ok and adv_ok and fields_ok and rules_upd_ok and upd_ok and sig_upd_ok and disc_clean_ok,
			"25b LanDiscovery UDP loopback verified on port %d (fields=%s, rules_upd=%s, upd=%s, sig=%s, clean=%s)" % [test_disc_port, str(fields_ok), str(rules_upd_ok), str(upd_ok), str(sig_upd_ok), str(disc_clean_ok)]
		)

		# 25c. LanSession dual loopback protocol test on port 29848.
		var test_game_port := 29848
		var s_host := LanSession.new()
		var s_guest := LanSession.new()
		var s_extra := LanSession.new()
		var host_joined_names: Array[String] = []
		var guest_joined_names: Array[String] = []
		var guest_lobby_cfgs: Array[Dictionary] = []
		var extra_errors: Array[String] = []
		var guest_aim_count := [0]
		var host_rtt_hits := [0]
		var host_rematch_pair: Array = [false, false]
		var guest_rematch_pair: Array = [false, false]
		var host_disc_reasons: Array[String] = []

		s_host.peer_joined.connect(func(n: String) -> void: host_joined_names.append(n))
		s_guest.peer_joined.connect(func(n: String) -> void: guest_joined_names.append(n))
		s_guest.lobby_config_updated.connect(func(cfg: Dictionary) -> void: guest_lobby_cfgs.append(cfg.duplicate(true)))
		s_extra.error_occurred.connect(func(m: String) -> void: extra_errors.append(m))
		s_guest.remote_aim_received.connect(func(_d: Dictionary) -> void: guest_aim_count[0] += 1)
		s_host.rtt_updated.connect(func(_ms: int) -> void: host_rtt_hits[0] += 1)
		s_host.rematch_state_changed.connect(func(l: bool, p: bool) -> void:
			host_rematch_pair[0] = l
			host_rematch_pair[1] = p
		)
		s_guest.rematch_state_changed.connect(func(l: bool, p: bool) -> void:
			guest_rematch_pair[0] = l
			guest_rematch_pair[1] = p
		)
		s_host.peer_disconnected.connect(func(r: String) -> void: host_disc_reasons.append(r))

		var h_res := s_host.host_room(
			"房主甲",
			"测试联机室",
			"host",
			test_game_port,
			false,
			LanProtocol.DEFAULT_DISCOVERY_PORT,
			"pro_none",
			false
		)
		var h_port := int(h_res.get("port", 0))
		var g_join_ok := s_guest.join_room("127.0.0.1", h_port, "客队乙")
		for _hi in range(60):
			s_host.poll(0.02)
			s_guest.poll(0.02)
			if s_host.state == LanSession.State.LOBBY_CONNECTED and s_guest.state == LanSession.State.LOBBY_CONNECTED and s_host.peer_rules_confirmed:
				break
			OS.delay_msec(10)
		var handshake_ok := (
			bool(h_res.get("ok", false)) and g_join_ok
			and s_host.state == LanSession.State.LOBBY_CONNECTED
			and s_guest.state == LanSession.State.LOBBY_CONNECTED
			and host_joined_names == ["客队乙"]
			and guest_joined_names == ["房主甲"]
			and s_guest.aim_assist_mode == "pro_none"
			and s_guest.aim_assist_level == 2
			and s_guest.allow_top_down == false
			and s_host.peer_rules_confirmed
			and s_host.peer_confirmed_hash == s_host.profile_hash
		)

		var cfg_count_before := guest_lobby_cfgs.size()
		s_host.set_lobby_rules("guest", "physics_lab", false)
		var reset_confirm_ok := (not s_host.peer_rules_confirmed)
		var blocked_before_ack := (not s_host.send_match_start(0, {"balls": []}, 1))
		for _ci in range(40):
			s_host.poll(0.02)
			s_guest.poll(0.02)
			if guest_lobby_cfgs.size() > cfg_count_before and s_host.peer_rules_confirmed:
				break
			OS.delay_msec(10)
		var last_cfg: Dictionary = guest_lobby_cfgs[guest_lobby_cfgs.size() - 1] if not guest_lobby_cfgs.is_empty() else {}
		var rules_sync_ok := (
			reset_confirm_ok
			and blocked_before_ack
			and s_host.peer_rules_confirmed
			and guest_lobby_cfgs.size() > cfg_count_before
			and s_host.starter_policy == "guest"
			and s_host.aim_assist_mode == "physics_lab"
			and s_host.aim_assist_level == 3
			and s_host.allow_top_down == false
			and s_guest.starter_policy == "guest"
			and s_guest.aim_assist_mode == "physics_lab"
			and s_guest.aim_assist_level == 3
			and s_guest.allow_top_down == false
			and str(last_cfg.get("starter_policy", "")) == "guest"
			and str(last_cfg.get("aim_assist_mode", "")) == "physics_lab"
			and int(last_cfg.get("aim_assist_level", -1)) == 3
			and bool(last_cfg.get("allow_top_down", true)) == false
		)

		# Second client must be rejected with "房间已满".
		s_extra.join_room("127.0.0.1", h_port, "路人丙")
		for _ei in range(40):
			s_host.poll(0.02)
			s_guest.poll(0.02)
			s_extra.poll(0.02)
			if not extra_errors.is_empty():
				break
			OS.delay_msec(10)
		var full_reject_ok := (
			not extra_errors.is_empty()
			and str(extra_errors[0]).contains("房间已满")
			and s_host.state == LanSession.State.LOBBY_CONNECTED
			and s_guest.state == LanSession.State.LOBBY_CONNECTED
		)

		# Aim throttling (15Hz) + forced sync.
		var match_start_ok := s_host.send_match_start(0, {"balls": []}, 1)
		for _mi in range(40):
			s_host.poll(0.02)
			s_guest.poll(0.02)
			if s_guest.state == LanSession.State.IN_MATCH:
				break
			OS.delay_msec(5)
		guest_aim_count[0] = 0
		for _ai in range(10):
			s_host.poll(0.01)
			s_host.send_aim_sync({"aim_yaw": 0.1 * float(_ai)}, false)
			s_guest.poll(0.01)
			OS.delay_msec(5)
		var throttled_cnt: int = guest_aim_count[0]
		s_host.send_aim_sync({"aim_yaw": 1.23}, true)
		for _af in range(20):
			s_host.poll(0.01)
			s_guest.poll(0.01)
			if guest_aim_count[0] > throttled_cnt:
				break
			OS.delay_msec(5)
		var aim_throttle_ok: bool = (match_start_ok and throttled_cnt >= 1 and throttled_cnt <= 3 and int(guest_aim_count[0]) == throttled_cnt + 1)

		# Heartbeat RTT ping -> pong.
		s_host.poll(s_host.heartbeat_interval_sec + 0.1)
		for _ri in range(40):
			s_guest.poll(0.02)
			s_host.poll(0.02)
			if int(host_rtt_hits[0]) > 0:
				break
			OS.delay_msec(10)
		var rtt_ok: bool = (int(host_rtt_hits[0]) > 0 and s_host.rtt_ms >= 0)

		# Rematch mutual vote.
		s_host.send_rematch_vote(true)
		s_guest.send_rematch_vote(true)
		for _vi in range(40):
			s_host.poll(0.02)
			s_guest.poll(0.02)
			if bool(host_rematch_pair[0]) and bool(host_rematch_pair[1]) and bool(guest_rematch_pair[0]) and bool(guest_rematch_pair[1]):
				break
			OS.delay_msec(5)
		var rematch_ok := (
			bool(host_rematch_pair[0]) and bool(host_rematch_pair[1])
			and bool(guest_rematch_pair[0]) and bool(guest_rematch_pair[1])
		)

		# Graceful leave notification.
		s_guest.leave_room(true)
		for _li in range(40):
			s_host.poll(0.02)
			if not host_disc_reasons.is_empty():
				break
			OS.delay_msec(5)
		var leave_ok := (not host_disc_reasons.is_empty())

		# Protocol version mismatch rejection.
		var s_ver_host := LanSession.new()
		var vh_res := s_ver_host.host_room("版本房主", "版本测试", "host", 29851, false)
		var vh_port := int(vh_res.get("port", 0))
		var raw_cli := StreamPeerTCP.new()
		raw_cli.connect_to_host("127.0.0.1", vh_port)
		var ver_sent := false
		var ver_reject_msg := ""
		var ver_buf := PackedByteArray()
		for _vmi in range(60):
			s_ver_host.poll(0.02)
			raw_cli.poll()
			if raw_cli.get_status() == StreamPeerTCP.STATUS_CONNECTED:
				if not ver_sent:
					ver_sent = true
					raw_cli.put_data(LanProtocol.encode_message("hello", {"proto": LanProtocol.PROTOCOL_VERSION + 99, "name": "旧版"}))
				var avail := raw_cli.get_available_bytes()
				if avail > 0:
					var d_res := raw_cli.get_data(avail)
					if int(d_res[0]) == OK:
						ver_buf.append_array(d_res[1] as PackedByteArray)
						var v_ext := LanProtocol.extract_frames(ver_buf)
						ver_buf = v_ext["remaining"]
						for vf in (v_ext["frames"] as Array):
							if str((vf as Dictionary).get("t", "")) == "reject":
								ver_reject_msg = str(((vf as Dictionary).get("p", {}) as Dictionary).get("reason", ""))
								break
			if not ver_reject_msg.is_empty():
				break
			OS.delay_msec(10)
		var ver_mismatch_ok := (
			(ver_reject_msg.contains("版本不兼容") or ver_reject_msg.contains("版本不匹配"))
			and s_ver_host.state == LanSession.State.HOSTING_WAITING
		)
		raw_cli.disconnect_from_host()

		s_ver_host.leave_room(false)
		s_extra.leave_room(false)
		s_guest.leave_room(false)
		s_host.leave_room(false)
		s_ver_host.free()
		s_extra.free()
		s_guest.free()
		s_host.free()
		_assert_true(
			handshake_ok and rules_sync_ok and full_reject_ok and ver_mismatch_ok and aim_throttle_ok and rtt_ok and rematch_ok and leave_ok,
			"25c LanSession loopback verified (hs=%s, rules=%s, full=%s, ver=%s, aim=%s[%d], rtt=%s, rematch=%s, leave=%s)" % [
				str(handshake_ok), str(rules_sync_ok), str(full_reject_ok), str(ver_mismatch_ok),
				str(aim_throttle_ok), throttled_cnt, str(rtt_ok), str(rematch_ok), str(leave_ok)
			]
		)

		# 25d. MatchMode PVP rules & authoritative sync + ProgressStore PVP stats/nickname.
		var mm_host := MatchMode.new()
		mm_host.setup(sb)
		var pvp_init_st := mm_host.start_pvp_match("房主甲", "客队乙", MatchMode.SIDE_HOST, MatchMode.SIDE_HOST)
		var mm_guest := MatchMode.new()
		mm_guest.setup(sb)
		mm_guest.start_pvp_match("房主甲", "客队乙", MatchMode.SIDE_HOST, MatchMode.SIDE_GUEST, pvp_init_st)
		var g_snap_0 := mm_guest.get_match_snapshot()
		var pvp_start_ok := (
			mm_host.get_mode_id() == "lan_pvp"
			and mm_guest.get_mode_id() == "lan_pvp"
			and bool(g_snap_0.get("is_pvp", false))
			and str(g_snap_0.get("local_name", "")) == "客队乙"
			and str(g_snap_0.get("remote_name", "")) == "房主甲"
			and bool(g_snap_0.get("is_local_turn", true)) == false
			and int(g_snap_0.get("local_side", -1)) == MatchMode.SIDE_GUEST
		)
		# Mutate authoritative state on Host via a break foul and round-trip into Guest.
		var h_foul_res := mm_host.evaluate_turn({"events": [{"time": 0.1, "type": "ball_ball", "ball_a": 0, "ball_b": 1}]}, pvp_init_st)
		var auth_export := mm_host.export_authoritative_state()
		mm_guest.import_authoritative_state(auth_export, mm_host.current_state, h_foul_res)
		var guest_reexport := mm_guest.export_authoritative_state()
		var roundtrip_ok := (auth_export == guest_reexport)
		# Switch back to PVE mode and verify zero contamination.
		mm_host.start_match("medium")
		var restore_pve_ok := (
			mm_host.get_mode_id() == "pve_match"
			and not mm_host.is_pvp
			and mm_host.host_name == "你"
			and mm_host.guest_name == "小妹"
			and mm_host.local_side == MatchMode.Side.PLAYER
		)

		# Isolated ProgressStore PVP stats, nickname sanitization & backward compatibility.
		var pvp_store_path := "user://test_pvp_progress.json"
		var ps_pvp := ProgressStore.new(pvp_store_path)
		ps_pvp.clear_all(true)
		ps_pvp.set_player_name("🔥台球高手🏆")
		ps_pvp.record_pvp_result(true)
		ps_pvp.record_pvp_result(false)
		ps_pvp.record_pvp_result(true)
		var ps_pvp_reload := ProgressStore.new(pvp_store_path)
		var pvp_st_d := ps_pvp_reload.get_pvp_stats()
		var ps_new_ok := (
			int(pvp_st_d.get("wins", -1)) == 2
			and int(pvp_st_d.get("losses", -1)) == 1
			and ps_pvp_reload.get_player_name() == "台球高手"
		)
		var leg_f := FileAccess.open(pvp_store_path, FileAccess.WRITE)
		if leg_f != null:
			leg_f.store_string(JSON.stringify({"version": 1, "stars": {"L1": 3}}))
			leg_f.close()
		var ps_legacy := ProgressStore.new(pvp_store_path)
		var leg_st := ps_legacy.get_pvp_stats()
		var ps_legacy_ok := (
			ps_legacy.get_stage_stars("L1") == 3
			and int(leg_st.get("wins", -1)) == 0
			and int(leg_st.get("losses", -1)) == 0
			and ps_legacy.get_player_name() == ""
		)
		ps_legacy.clear_all(true)
		_assert_true(
			pvp_start_ok and roundtrip_ok and restore_pve_ok and ps_new_ok and ps_legacy_ok,
			"25d MatchMode PVP sync & ProgressStore verified (start=%s, rt=%s, pve=%s, stats=%s, legacy=%s)" % [
				str(pvp_start_ok), str(roundtrip_ok), str(restore_pve_ok), str(ps_new_ok), str(ps_legacy_ok)
			]
		)

		# Prepare dual Main instances for Section 25e (runs at _frames == 6 after _ready settles).
		_lan_scene = load("res://scenes/main.tscn")
		if _lan_scene != null:
			_host_iso_store = ProgressStore.new("user://test_lan_host_progress.json")
			_host_iso_store.clear_all(true)
			_guest_iso_store = ProgressStore.new("user://test_lan_guest_progress.json")
			_guest_iso_store.clear_all(true)
			_host_iso_gfx = GraphicsSettings.new("user://test_lan_host_gfx.json")
			_host_iso_gfx.delete_file()
			_guest_iso_gfx = GraphicsSettings.new("user://test_lan_guest_gfx.json")
			_guest_iso_gfx.delete_file()

			_host_main = _lan_scene.instantiate()
			_host_main.name = "TestLanHostMain"
			_guest_main = _lan_scene.instantiate()
			_guest_main.name = "TestLanGuestMain"
			root.add_child(_host_main)
			root.add_child(_guest_main)
			_host_main.progress_store = _host_iso_store
			_host_main.graphics_settings = _host_iso_gfx
			_guest_main.progress_store = _guest_iso_store
			_guest_main.graphics_settings = _guest_iso_gfx
		return false

	elif _frames == 6:
		# 25e. End-to-end dual Main instance LAN PVP loopback test.
		var hm_n: Node = _host_main
		var gm_n: Node = _guest_main
		_assert_true(hm_n != null and gm_n != null, "25e dual Main instances instantiated cleanly")
		if hm_n != null and gm_n != null:
			var h_sess: LanSession = hm_n.lan_session
			var g_sess: LanSession = gm_n.lan_session
			var h_host_res := h_sess.host_room("房主甲", "双端测试房", "host", 29850, false)
			var dual_port := int(h_host_res.get("port", 0))
			g_sess.join_room("127.0.0.1", dual_port, "挑战乙")
			for _di in range(60):
				h_sess.poll(0.02)
				g_sess.poll(0.02)
				if h_sess.state == LanSession.State.LOBBY_CONNECTED and g_sess.state == LanSession.State.LOBBY_CONNECTED and h_sess.peer_rules_confirmed:
					break
				OS.delay_msec(10)

			# Step 1: Host starts match -> both enter LAN_PVP.
			hm_n._on_lan_start_match_requested()
			for _si in range(60):
				h_sess.poll(0.02)
				g_sess.poll(0.02)
				if gm_n.app_mode == gm_n.AppMode.LAN_PVP:
					break
				OS.delay_msec(10)
			var step1_ok: bool = (
				hm_n.app_mode == hm_n.AppMode.LAN_PVP
				and gm_n.app_mode == gm_n.AppMode.LAN_PVP
				and hm_n.phase == hm_n.PlayPhase.AIMING
				and hm_n.voice.last_played_id == "pvp_match_start_you"
				and hm_n.haptics.last_event_kind == "turn_notify"
				and not hm_n.mobile_ctrl.is_ai_turn_locked()
				and gm_n.phase == gm_n.PlayPhase.REMOTE_WAIT
				and gm_n.voice.last_played_id == "pvp_match_start_opp"
				and gm_n.mobile_ctrl.is_ai_turn_locked()
			)
			_assert_true(
				step1_ok,
				"25e-1 Dual Main start_match -> Host AIMING (%s/%s) & Guest REMOTE_WAIT (%s, locked=%s)" % [
					hm_n.voice.last_played_id, hm_n.haptics.last_event_kind,
					gm_n.voice.last_played_id, str(gm_n.mobile_ctrl.is_ai_turn_locked())
				]
			)

			# Step 2: Host plays deliberate empty whiff foul -> Guest gets BIH + voice + turn_notify!
			hm_n.haptics.reset_telemetry()
			gm_n.haptics.reset_telemetry()
			hm_n.aim_yaw = PI
			hm_n.trigger_shot(1.2)
			for _wi in range(60):
				h_sess.poll(0.02)
				g_sess.poll(0.02)
				if gm_n.phase == gm_n.PlayPhase.SIMULATING:
					break
				OS.delay_msec(10)
			var both_sim_1: bool = (hm_n.phase == hm_n.PlayPhase.SIMULATING and gm_n.phase == gm_n.PlayPhase.SIMULATING)
			hm_n.replay_ctrl.stop()
			gm_n.replay_ctrl.stop()
			hm_n._on_playback_finished(false)
			gm_n._on_playback_finished(false)
			var balls_match_1 := _balls_state_close(hm_n.current_state, gm_n.current_state, 0.001)
			var step2_ok: bool = (
				both_sim_1
				and balls_match_1
				and hm_n.phase == hm_n.PlayPhase.REMOTE_WAIT
				and gm_n.phase == gm_n.PlayPhase.BALL_IN_HAND
				and gm_n._bih_mandatory
				and gm_n.voice.last_played_id == "pvp_your_turn_bih"
				and gm_n.haptics.last_event_kind == "turn_notify"
				and not gm_n.mobile_ctrl.is_ai_turn_locked()
			)
			_assert_true(
				step2_ok,
				"25e-2 Host whiff foul -> Guest BIH synced (sim=%s, match=%s, phase=%d, mand=%s, voice=%s, hap=%s)" % [
					str(both_sim_1), str(balls_match_1), gm_n.phase,
					str(gm_n._bih_mandatory), gm_n.voice.last_played_id, gm_n.haptics.last_event_kind
				]
			)

			# Step 3: Guest confirms BIH -> Host receives bih_commit -> Guest fires legal shot via shot_request -> Host shot_commit!
			var br_pvp: float = gm_n.sim_bridge.get_ball_radius()
			gm_n._bih_pos = Vector3(-0.635, br_pvp, 0.22)
			gm_n._bih_valid = gm_n.sim_bridge.is_valid_ball_placement(gm_n.current_state, 0, gm_n._bih_pos.x, gm_n._bih_pos.z)
			gm_n._on_intent_bih_confirm()
			for _bi in range(60):
				g_sess.poll(0.02)
				h_sess.poll(0.02)
				if hm_n.ball_manager.get_ball_position(0).distance_to(gm_n._bih_pos) < 0.005:
					break
				OS.delay_msec(10)
			var bih_synced: bool = (hm_n.ball_manager.get_ball_position(0).distance_to(gm_n._bih_pos) < 0.005)
			gm_n.aim_yaw = 0.0
			gm_n.trigger_shot(3.2)
			for _qi in range(80):
				g_sess.poll(0.02)
				h_sess.poll(0.02)
				if hm_n.phase == hm_n.PlayPhase.SIMULATING and gm_n.phase == gm_n.PlayPhase.SIMULATING:
					break
				OS.delay_msec(10)
			var both_sim_2: bool = (hm_n.phase == hm_n.PlayPhase.SIMULATING and gm_n.phase == gm_n.PlayPhase.SIMULATING)
			hm_n.replay_ctrl.stop()
			gm_n.replay_ctrl.stop()
			hm_n._on_playback_finished(false)
			gm_n._on_playback_finished(false)
			var balls_match_2 := _balls_state_close(hm_n.current_state, gm_n.current_state, 0.001)
			_assert_true(
				bih_synced and both_sim_2 and balls_match_2,
				"25e-3 Guest BIH confirm & shot_request -> Host shot_commit synced cleanly (bih=%s, sim=%s, match=%s)" % [
					str(bih_synced), str(both_sim_2), str(balls_match_2)
				]
			)

			# Step 4: Mid-match disconnect leaves surviving Host unlocked & cleanly out of LAN_PVP.
			g_sess.leave_room(true)
			for _xi in range(60):
				h_sess.poll(0.02)
				if hm_n.app_mode != hm_n.AppMode.LAN_PVP:
					break
				OS.delay_msec(10)
			var disc_clean_ok: bool = (
				hm_n.app_mode != hm_n.AppMode.LAN_PVP
				and hm_n.phase != hm_n.PlayPhase.REMOTE_WAIT
				and not hm_n.mobile_ctrl.is_ai_turn_locked()
			)
			_assert_true(
				disc_clean_ok,
				"25e-4 Mid-match peer disconnect exits LAN_PVP cleanly without deadlock (mode=%d, phase=%d, locked=%s)" % [
					hm_n.app_mode, hm_n.phase, str(hm_n.mobile_ctrl.is_ai_turn_locked())
				]
			)

			# Step 5: Hardcore competitive fairness rules (aim_assist=PRO_NONE, allow_top_down=false)
			# lock HUD/mobile controls, intercept camera/assist actions, switch BIH to ORBIT,
			# and restore singleplayer preferences on exit.
			hm_n.enter_main_menu()
			gm_n.enter_main_menu()
			hm_n.aim_assist.set_level(AimAssist.Level.PHYSICS_LAB)
			gm_n.aim_assist.set_level(AimAssist.Level.PHYSICS_LAB)
			hm_n.camera_rig.post_shot_policy = CameraRig.PostShotPolicy.TOP_DOWN
			gm_n.camera_rig.post_shot_policy = CameraRig.PostShotPolicy.TOP_DOWN
			hm_n.camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)
			gm_n.camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)

			var hc_host_res := h_sess.host_room(
				"房主甲",
				"硬核公平房",
				"host",
				29852,
				false,
				LanProtocol.DEFAULT_DISCOVERY_PORT,
				"pro_none",
				false
			)
			var hc_port := int(hc_host_res.get("port", 0))
			g_sess.join_room("127.0.0.1", hc_port, "挑战乙")
			for _hci in range(60):
				h_sess.poll(0.02)
				g_sess.poll(0.02)
				if h_sess.state == LanSession.State.LOBBY_CONNECTED and g_sess.state == LanSession.State.LOBBY_CONNECTED and h_sess.peer_rules_confirmed:
					break
				OS.delay_msec(10)
			hm_n._on_lan_start_match_requested()
			for _hcs in range(60):
				h_sess.poll(0.02)
				g_sess.poll(0.02)
				if gm_n.app_mode == gm_n.AppMode.LAN_PVP:
					break
				OS.delay_msec(10)

			var h_caps: Dictionary = hm_n.match_mode.get_hud_capabilities()
			var g_caps: Dictionary = gm_n.match_mode.get_hud_capabilities()
			var hc_enter_ok: bool = (
				hm_n.app_mode == hm_n.AppMode.LAN_PVP
				and gm_n.app_mode == gm_n.AppMode.LAN_PVP
				and hm_n.aim_assist.level == AimAssist.Level.PRO_NONE
				and gm_n.aim_assist.level == AimAssist.Level.PRO_NONE
				and hm_n.aim_assist.get_mode_id() == "pro_none"
				and gm_n.aim_assist.get_mode_id() == "pro_none"
				and hm_n.camera_rig.mode != CameraRig.Mode.TOP_DOWN
				and gm_n.camera_rig.mode != CameraRig.Mode.TOP_DOWN
				and hm_n.camera_rig.post_shot_policy != CameraRig.PostShotPolicy.TOP_DOWN
				and gm_n.camera_rig.post_shot_policy != CameraRig.PostShotPolicy.TOP_DOWN
				and not bool(h_caps.get("allow_aim_assist_cycle", true))
				and not bool(h_caps.get("allow_top_down", true))
				and not bool(h_caps.get("allow_replay", true))
				and not bool(g_caps.get("allow_aim_assist_cycle", true))
				and not bool(g_caps.get("allow_top_down", true))
				and not bool(g_caps.get("allow_replay", true))
			)
			var hc_ui_ok: bool = (
				hm_n.mobile_ctrl._btn_assist.visible == false
				and hm_n.mobile_ctrl._btn_camera.visible == false
				and hm_n.mobile_ctrl._btn_replay.visible == false
				and gm_n.mobile_ctrl._btn_assist.visible == false
				and gm_n.mobile_ctrl._btn_camera.visible == false
				and gm_n.mobile_ctrl._btn_replay.visible == false
				and hm_n.hud._btn_assist.disabled == true
				and hm_n.hud._btn_camera.disabled == true
				and gm_n.hud._btn_assist.disabled == true
				and gm_n.hud._btn_camera.disabled == true
			)

			hm_n._on_hud_action("assist")
			hm_n._on_hud_action("toggle_camera")
			hm_n._on_hud_action("cam_top_down")
			for _hc_c in range(4):
				hm_n._on_hud_action("cycle_shot_cam")
			var hc_intercept_ok: bool = (
				hm_n.aim_assist.level == AimAssist.Level.PRO_NONE
				and hm_n.camera_rig.mode != CameraRig.Mode.TOP_DOWN
				and hm_n.camera_rig.post_shot_policy != CameraRig.PostShotPolicy.TOP_DOWN
			)

			# Host deliberate whiff foul -> Guest BIH must use ORBIT (never TOP_DOWN).
			hm_n.aim_yaw = PI
			hm_n.trigger_shot(1.2)
			for _hcw in range(60):
				h_sess.poll(0.02)
				g_sess.poll(0.02)
				if gm_n.phase == gm_n.PlayPhase.SIMULATING:
					break
				OS.delay_msec(10)
			hm_n.replay_ctrl.stop()
			gm_n.replay_ctrl.stop()
			hm_n._on_playback_finished(false)
			gm_n._on_playback_finished(false)
			var hc_bih_orbit_ok: bool = (
				gm_n.phase == gm_n.PlayPhase.BALL_IN_HAND
				and gm_n.camera_rig.mode == CameraRig.Mode.ORBIT
			)

			# Return to main menu -> singleplayer preferences restored on both sides.
			hm_n.enter_main_menu()
			gm_n.enter_main_menu()
			var hc_restore_ok: bool = (
				hm_n.aim_assist.level == AimAssist.Level.PHYSICS_LAB
				and gm_n.aim_assist.level == AimAssist.Level.PHYSICS_LAB
				and hm_n.camera_rig.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN
				and gm_n.camera_rig.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN
			)
			_assert_true(
				hc_enter_ok and hc_ui_ok and hc_intercept_ok and hc_bih_orbit_ok and hc_restore_ok,
				"25e-5 Hardcore LAN rules verified (enter=%s, ui=%s, intercept=%s, bih_orbit=%s, restore=%s)" % [
					str(hc_enter_ok), str(hc_ui_ok), str(hc_intercept_ok),
					str(hc_bih_orbit_ok), str(hc_restore_ok)
				]
			)

			hm_n._leave_lan_if_active(false)
			gm_n._leave_lan_if_active(false)
			hm_n.queue_free()
			gm_n.queue_free()
			_host_main = null
			_guest_main = null
		if _host_iso_store != null:
			_host_iso_store.clear_all(true)
		if _guest_iso_store != null:
			_guest_iso_store.clear_all(true)
		if _host_iso_gfx != null:
			_host_iso_gfx.delete_file()
		if _guest_iso_gfx != null:
			_guest_iso_gfx.delete_file()

		# 25f. LAN UI strings Zero-Tofu, Zero-Emoji & Zero GPUParticles3D regression.
		var lan_missing_glyphs := 0
		var lan_emoji_count := 0
		for s_ui in LanLobbyModal.get_all_static_ui_strings():
			lan_missing_glyphs += UiFont.find_missing_chars(s_ui).size()
		for l_path in [
			"res://scripts/net/lan_protocol.gd",
			"res://scripts/net/lan_discovery.gd",
			"res://scripts/net/lan_session.gd",
			"res://scripts/presentation/lan_lobby_modal.gd",
		]:
			var l_src := FileAccess.get_file_as_string(l_path)
			lan_missing_glyphs += UiFont.find_missing_chars(l_src).size()
			lan_emoji_count += _count_disallowed_emojis(l_src)
		for l_ui_path in [
			"res://scripts/presentation/menu_controller.gd",
			"res://scripts/presentation/hud_controller.gd",
		]:
			var ui_src := FileAccess.get_file_as_string(l_ui_path)
			for line in ui_src.split("\n"):
				if line.contains("局域网") or line.contains("联机") or line.contains("PVP") or line.contains("pvp") or line.contains("等待对手") or line.contains("再来一局"):
					lan_missing_glyphs += UiFont.find_missing_chars(line).size()
					lan_emoji_count += _count_disallowed_emojis(line)
		_assert_true(
			lan_missing_glyphs == 0 and lan_emoji_count == 0,
			"25f All LAN scripts & UI strings pass Zero-Tofu (missing=%d) and Zero-Emoji (emojis=%d)" % [lan_missing_glyphs, lan_emoji_count]
		)

		var lan_gpu_particles := 0
		var lan_stack: Array[Node] = [_pending_root]
		while not lan_stack.is_empty():
			var cur_n: Node = lan_stack.pop_back()
			if cur_n is GPUParticles3D:
				lan_gpu_particles += 1
			for ch_n in cur_n.get_children():
				lan_stack.append(ch_n)
		_assert_true(
			lan_gpu_particles == 0,
			"25f Zero GPUParticles3D nodes exist anywhere in scene tree incl. LAN nodes (found=%d)" % lan_gpu_particles
		)

		# ------------------------------------------------------------------
		# 26. v1.3a Pure Geometric Aim, Peek Crouch & Mastery Trial Audit
		# ------------------------------------------------------------------
		print("--- Section 26: v1.3a GeometricAim, Peek Crouch & Mastery Trial ---")
		var sb: SimBridge = _pending_root.sim_bridge
		var v13_orig_store: ProgressStore = _pending_root.progress_store
		var v13_iso_store := ProgressStore.new("user://test_v13a_progress.json")
		v13_iso_store.clear_all(true)
		_pending_root.progress_store = v13_iso_store

		var v13_gfx: GraphicsSettings = _pending_root.graphics_settings
		v13_gfx.apply_preset("ultra")
		v13_gfx.set_value("aim_assist_mode", "geometric_pro")
		_pending_root.enter_free_play()
		_pending_root.load_rack_preset("sandbox_two_ball")
		_pending_root.aim_yaw = PI * 0.25

		var v13_geom: Dictionary = sb.get_table_geometry()
		var v13_r := float(v13_geom.get("ball_radius", 0.028575))
		var v13_hx := float(v13_geom.get("length", 2.540)) * 0.5
		var v13_hz := float(v13_geom.get("width", 1.270)) * 0.5

		# 26a. Non-physics_lab real-time aim + HUD update keeps realtime_aim_preview_count == 0.
		var rt_zero_ok := true
		for mode_id in ["geometric_pro", "sight_line", "pro_none"]:
			sb.reset_preview_counts()
			_pending_root.aim_assist.set_mode_id(mode_id)
			_pending_root.aim_assist.update_overlay(
				_pending_root.ball_manager.get_ball_position(0),
				_pending_root.aim_yaw,
				sb,
				_pending_root.current_state,
				_pending_root.build_shot_input(3.0)
			)
			_pending_root._refresh_hud()
			if sb.realtime_aim_preview_count != 0:
				rt_zero_ok = false
				push_error("Mode %s called preview_shot realtime_aim %d times!" % [mode_id, sb.realtime_aim_preview_count])
		_assert_true(rt_zero_ok, "26a Non-physics_lab modes (geometric_pro/sight_line/pro_none) have realtime_aim_preview_count == 0")

		# 26b. GeometricAim edge cases.
		var touch_state := {"balls": [
			{"id": 0, "pos": [0.0, v13_r, 0.0], "state": "stationary"},
			{"id": 1, "pos": [2.0 * v13_r, v13_r, 0.0], "state": "stationary"},
		]}
		var geo_in := GeometricAim.compute_aim(Vector3(0.0, v13_r, 0.0), 0.0, v13_geom, touch_state, 0.0)
		var geo_out := GeometricAim.compute_aim(Vector3(0.0, v13_r, 0.0), PI, v13_geom, touch_state, 0.0)
		var edge_touch_ok := (
			bool(geo_in["has_ball_hit"]) and int(geo_in["hit_ball_id"]) == 1 and float(geo_in["hit_t"]) <= 1e-4
			and not bool(geo_out["has_ball_hit"])
		)

		var rail_frozen_st := {"balls": [
			{"id": 0, "pos": [-v13_hx + v13_r, v13_r, -0.35], "state": "stationary"},
		]}
		var geo_rail_par := GeometricAim.compute_aim(Vector3(-v13_hx + v13_r, v13_r, -0.35), PI * 0.5, v13_geom, rail_frozen_st, 0.0)
		var geo_rail_out := GeometricAim.compute_aim(Vector3(-0.50, v13_r, -v13_hz + v13_r), 0.0, v13_geom, {"balls": [{"id": 0, "pos": [-0.50, v13_r, -v13_hz + v13_r], "state": "stationary"}]}, 0.0)
		var edge_rail_par_ok := (
			not bool(geo_rail_par["has_ball_hit"])
			and float(geo_rail_par["hit_t"]) > 0.7
			and float(geo_rail_out["hit_t"]) > 0.35
		)

		var tie_state := {"balls": [
			{"id": 0, "pos": [0.0, v13_r, 0.0], "state": "stationary"},
			{"id": 7, "pos": [0.50, v13_r, 0.0], "state": "stationary"},
			{"id": 3, "pos": [0.50, v13_r, 0.0], "state": "stationary"},
		]}
		var geo_tie := GeometricAim.compute_aim(Vector3(0.0, v13_r, 0.0), 0.0, v13_geom, tie_state, 0.0)
		var edge_tie_ok := (bool(geo_tie["has_ball_hit"]) and int(geo_tie["hit_ball_id"]) == 3)

		var jaw_occ_st := {"balls": [
			{"id": 0, "pos": [v13_hx - 0.14, v13_r, v13_hz - 0.14], "state": "stationary"},
			{"id": 1, "pos": [v13_hx - 0.02, v13_r, v13_hz - 0.02], "state": "stationary"},
		]}
		var geo_jaw := GeometricAim.compute_aim(Vector3(v13_hx - 0.14, v13_r, v13_hz - 0.14), PI * 0.25, v13_geom, jaw_occ_st, 0.0)
		var edge_jaw_ok := (str(geo_jaw["hit_kind"]) != "ball" or float(geo_jaw["hit_t"]) > 0.0)

		var self_stub_st := {"balls": [
			{"id": 0, "pos": [0.0, v13_r, 0.0], "state": "stationary"},
			{"id": 2, "pos": [0.35, v13_r, 0.0], "state": "stationary"},
		]}
		var geo_stub := GeometricAim.compute_aim(Vector3(0.0, v13_r, 0.0), 0.0, v13_geom, self_stub_st, 0.0, 0.16)
		var stub_len := (geo_stub["obj_center"] as Vector3).distance_to(geo_stub["target_stub_end"] as Vector3)
		var edge_stub_ok := (bool(geo_stub["show_target_stub"]) and not bool(geo_stub["target_stub_clipped"]) and absf(stub_len - 0.16) < 0.005)

		var thin_off_z := 2.0 * v13_r * sqrt(1.0 - 0.12 * 0.12)
		var thin_st := {"balls": [
			{"id": 0, "pos": [0.0, v13_r, 0.0], "state": "stationary"},
			{"id": 1, "pos": [0.40, v13_r, thin_off_z], "state": "stationary"},
		]}
		var geo_thin := GeometricAim.compute_aim(Vector3(0.0, v13_r, 0.0), 0.0, v13_geom, thin_st, 0.0)
		var edge_thin_ok := (
			bool(geo_thin["has_ball_hit"])
			and float(geo_thin["cos_cut"]) < 0.22
			and float(geo_thin["target_stub_alpha"]) < 0.99
		)
		var geo_elev := GeometricAim.compute_aim(Vector3(0.0, v13_r, 0.0), 0.0, v13_geom, self_stub_st, 15.0)
		var edge_elev_ok := (bool(geo_elev["has_ball_hit"]) and not bool(geo_elev["show_target_stub"]))
		_assert_true(
			edge_touch_ok and edge_rail_par_ok and edge_tie_ok and edge_jaw_ok and edge_stub_ok and edge_thin_ok and edge_elev_ok,
			"26b GeometricAim edge cases passed (touch=%s, rail_par=%s, tie=%s, jaw=%s, stub=%s, thin=%s, elev=%s)" % [
				str(edge_touch_ok), str(edge_rail_par_ok), str(edge_tie_ok), str(edge_jaw_ok),
				str(edge_stub_ok), str(edge_thin_ok), str(edge_elev_ok)
			]
		)

		# 26c. Zero-spin flat differential vs C++ preview_shot: same first_contact_ball_id & ghost pos delta < 1.5mm.
		var diff_angles := [0.0, 0.08, -0.11]
		var diff_ok := true
		var max_ghost_err_mm := 0.0
		var diff_state := {
			"balls": [
				{"id": 0, "pos": [-0.65, v13_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "stationary"},
				{"id": 1, "pos": [0.15, v13_r, 0.03], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "stationary"},
			]
		}
		for dyaw in diff_angles:
			var g_d := GeometricAim.compute_aim(Vector3(-0.65, v13_r, 0.0), dyaw, v13_geom, diff_state, 0.0)
			var p_d := sb.preview_shot(diff_state, {
				"cue_ball_id": 0, "aim_yaw": dyaw, "speed": 3.0, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 0.0
			}, 1.5, "analysis")
			var g_id := int(g_d["hit_ball_id"])
			var p_id := int(p_d.get("first_contact_ball_id", -1))
			if g_id != p_id:
				diff_ok = false
			if g_id > 0 and p_d.has("ghost_ball_pos"):
				var pa: Array = p_d["ghost_ball_pos"]
				var p_ghost := Vector3(float(pa[0]), v13_r, float(pa[2]))
				var err_mm := (g_d["ghost_pos"] as Vector3).distance_to(p_ghost) * 1000.0
				max_ghost_err_mm = maxf(max_ghost_err_mm, err_mm)
				if err_mm >= 1.5:
					diff_ok = false
		_assert_true(diff_ok, "26c GeometricAim vs C++ preview_shot zero-spin flat delta < 1.5mm (max=%.3f mm)" % max_ghost_err_mm)

		# 26d. CameraRig independent temporary peek crouch (17 deg -> ~10 deg, occluder lift, restores cleanly).
		var v13_cam: CameraRig = _pending_root.camera_rig
		v13_cam.set_mode(CameraRig.Mode.AIM)
		v13_cam.aim_pitch_deg = 17.0
		var saved_pitch := v13_cam.aim_pitch_deg
		var cue_p: Vector3 = _pending_root.ball_manager.get_ball_position(0)
		v13_cam.set_peek_crouch(false)
		v13_cam.update_camera(cue_p, 0.0, 0.016, true, 3.0)
		var base_y := v13_cam.global_position.y
		v13_cam.set_peek_crouch(true)
		v13_cam.update_peek_occlusion([], cue_p, 0.0)
		v13_cam.update_camera(cue_p, 0.0, 0.016, true, 3.0)
		var crouch_y := v13_cam.global_position.y
		v13_cam.update_peek_occlusion([{"id": 5, "pos": [cue_p.x - 0.25, v13_r, cue_p.z], "state": "stationary"}], cue_p, 0.0)
		v13_cam.update_camera(cue_p, 0.0, 0.016, true, 3.0)
		var occ_y := v13_cam.global_position.y
		v13_cam.set_peek_crouch(false)
		v13_cam.update_camera(cue_p, 0.0, 0.016, true, 3.0)
		var restored_y := v13_cam.global_position.y
		_assert_true(
			crouch_y < base_y - 0.08
			and occ_y > crouch_y + 0.02
			and is_equal_approx(v13_cam.aim_pitch_deg, saved_pitch)
			and absf(restored_y - base_y) < 0.005,
			"26d CameraRig peek crouch lowers/lifts/restores cleanly (base=%.3f, crouch=%.3f, occ=%.3f, rest=%.3f)" % [base_y, crouch_y, occ_y, restored_y]
		)

		# 26e. ChallengeMode 2nd-run Mastery Trial (non-physics_lab + recipe collapsed -> master badge!).
		var st_l1: Dictionary = ChallengeCatalog.get_all_stages()[0]
		var cm_m := ChallengeMode.new(v13_iso_store)
		cm_m.setup(sb)
		cm_m.set_mastery_trial(true)
		var l1_state := cm_m.start_stage(st_l1, false)
		var l1_card := cm_m.get_task_card_info()
		cm_m.record_master_eligibility(false)
		var l1_sum := sb.simulate_shot(l1_state, (st_l1["coach_shots"] as Array)[0])
		var l1_eval := cm_m.evaluate_player_shot(l1_sum, l1_sum.get("final_state", {}))
		# Also confirm using physics_lab blocks master badge on L2.
		var st_l2: Dictionary = ChallengeCatalog.get_all_stages()[1]
		cm_m.set_mastery_trial(true)
		var l2_state := cm_m.start_stage(st_l2, false)
		cm_m.record_master_eligibility(true)
		var l2_sum := sb.simulate_shot(l2_state, (st_l2["coach_shots"] as Array)[0])
		var l2_eval := cm_m.evaluate_player_shot(l2_sum, l2_sum.get("final_state", {}))
		_assert_true(
			bool(l1_card.get("recipe_collapsed_default", false))
			and str(l1_eval.get("outcome", "")) == "passed"
			and bool(l1_eval.get("master_awarded", false))
			and v13_iso_store.is_stage_master_cleared(str(st_l1["id"]))
			and not bool(l2_eval.get("master_awarded", false))
			and not v13_iso_store.is_stage_master_cleared(str(st_l2["id"])),
			"26e Mastery trial awards master badge without physics_lab and blocks it when physics_lab used"
		)

		# ------------------------------------------------------------------
		# 27. v1.3a Causal ShotAnalysis & ShotPracticeSandbox Zero-Pollution
		# ------------------------------------------------------------------
		print("--- Section 27: v1.3a ShotAnalysis & Retry Sandbox Audit ---")
		var an_pre_state := {
			"balls": [
				{"id": 0, "pos": [-0.65, v13_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "stationary"},
				{"id": 1, "pos": [0.25, v13_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "stationary"},
			]
		}
		var an_intended := {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 3.6, "tip_x": 0.45, "tip_y": 0.0, "elevation_deg": 2.0}
		var an_executed := {"cue_ball_id": 0, "aim_yaw": 0.015, "speed": 3.6, "tip_x": 0.45, "tip_y": 0.0, "elevation_deg": 2.0}
		var an_sum := sb.simulate_shot(an_pre_state, an_executed)
		var an_rec := ShotAnalysis.build_record(an_pre_state, an_intended, an_executed, an_sum, sb, v13_geom)
		var an_complex_sum := {"events": [
			{"time": 0.1, "type": "ball_cushion", "ball_a": 0, "ball_b": -1},
			{"time": 0.3, "type": "ball_ball", "ball_a": 0, "ball_b": 1},
		], "duration": 0.6}
		var an_complex_rec := ShotAnalysis.build_record(an_pre_state, an_intended, an_executed, an_complex_sum, sb, v13_geom)
		sb.reset_preview_counts()
		var _hint := ShotAnalysis.verify_correction_hint(sb, an_rec)
		var hint_isolation_ok := (sb.realtime_aim_preview_count == 0 and sb.analysis_preview_count >= 0)
		_assert_true(
			absf(float(an_rec.get("exec_yaw_deg", 0.0))) > 0.5
			and bool(an_rec.get("squirt_valid", false))
			and bool(an_rec.get("contact_throw_valid", false))
			and bool(an_complex_rec.get("is_complex_shot", false))
			and not bool(an_complex_rec.get("contact_throw_valid", true))
			and hint_isolation_ok,
			"27a ShotAnalysis 3-layer decomposition, complex downgrade & preview counter isolation verified (exec=%.2f, squirt=%.2f, rt=%d, an=%d)" % [
				float(an_rec.get("exec_yaw_deg", 0.0)),
				float(an_rec.get("squirt_deg", 0.0)),
				sb.realtime_aim_preview_count,
				sb.analysis_preview_count
			]
		)

		# 27b. Sandbox entry guard checks (reject playing / active LAN).
		var guard_sb := ShotPracticeSandbox.new()
		var reject_guards_ok := (
			not guard_sb.can_enter(true, true, an_rec)
			and not guard_sb.can_enter(false, false, an_rec)
			and guard_sb.can_enter(false, true, an_rec)
		)
		_assert_true(reject_guards_ok, "27b ShotPracticeSandbox rejects entry during active LAN or unstable phase")

		# 27c. Two full enter/shoot/reset/toggle-lab/mastery/exit cycles with zero pollution & token invalidation.
		_pending_root.enter_free_play()
		_pending_root.load_rack_preset("sandbox_two_ball")
		_pending_root.aim_assist.set_mode_id("geometric_pro")
		v13_gfx.apply_preset("ultra")
		v13_gfx.set_value("aim_assist_mode", "geometric_pro")
		_pending_root.aim_yaw = PI * 0.25
		_pending_root.trigger_shot(2.8)
		_pending_root.replay_ctrl.stop()
		_pending_root._on_playback_finished(false)
		_pending_root._finish_settling()

		var orig_state_snap: Dictionary = _pending_root.current_state.duplicate(true)
		var orig_streak: int = _pending_root.shot_callout_hud.get_streak_count()
		var orig_score: int = _pending_root.shot_callout_hud.get_chain_score()
		var orig_stars: int = v13_iso_store.get_summary(15)["total_stars"]
		var orig_pve: Dictionary = v13_iso_store.get_pve_stats()
		var orig_gfx_mode: String = v13_gfx.aim_assist_mode
		var orig_preset: String = v13_gfx.preset
		var orig_shots_cnt: int = _pending_root.active_mode.shot_count

		var two_rounds_ok := true
		var token_inval_ok := true
		for _rnd in range(2):
			if not _pending_root.enter_retry_sandbox():
				two_rounds_ok = false
				break
			var tok_enter: Dictionary = _pending_root.get_sandbox_token()
			var lab_mode: String = _pending_root.toggle_sandbox_physics_lab()
			if lab_mode != AimAssist.MODE_PHYSICS_LAB:
				two_rounds_ok = false
			if not _pending_root.reset_sandbox_attempt():
				two_rounds_ok = false
			if _pending_root.shot_sandbox.is_token_valid(tok_enter):
				token_inval_ok = false
			var tok_reset: Dictionary = _pending_root.get_sandbox_token()
			for _hit_i in range(3):
				var sb_ev: Dictionary = _pending_root.shot_sandbox.evaluate_sandbox_shot({"events": [{"type": "ball_pocketed", "ball_a": _pending_root.shot_sandbox.get_target_ball_id()}]})
				if _hit_i == 2 and not bool(sb_ev.get("mastered", false)):
					two_rounds_ok = false
			if not _pending_root.exit_retry_sandbox():
				two_rounds_ok = false
			if _pending_root.shot_sandbox.is_token_valid(tok_reset):
				token_inval_ok = false

		var zero_pollution_ok: bool = (
			_balls_state_close(orig_state_snap, _pending_root.current_state, 0.0005)
			and _pending_root.shot_callout_hud.get_streak_count() == orig_streak
			and _pending_root.shot_callout_hud.get_chain_score() == orig_score
			and int(v13_iso_store.get_summary(15)["total_stars"]) == orig_stars
			and v13_iso_store.get_pve_stats() == orig_pve
			and v13_gfx.aim_assist_mode == orig_gfx_mode
			and v13_gfx.preset == orig_preset
			and _pending_root.aim_assist.get_mode_id() == "geometric_pro"
			and _pending_root.active_mode.shot_count == orig_shots_cnt
			and not _pending_root.is_in_retry_sandbox()
		)
		_assert_true(
			two_rounds_ok and token_inval_ok and zero_pollution_ok,
			"27c Retry sandbox 2 full rounds zero-pollution & token invalidation passed (rounds=%s, tok=%s, clean=%s)" % [
				str(two_rounds_ok), str(token_inval_ok), str(zero_pollution_ok)
			]
		)

		# ------------------------------------------------------------------
		# 28. v1.3a Forward Compatibility, Legacy Migration & Strict LAN v2
		# ------------------------------------------------------------------
		print("--- Section 28: v1.3a Migration, ProgressStore v2 & Strict LAN v2 ---")
		# 28a. Legacy aim_assist_mode/level migration (idempotent, never silently enters physics_lab, preserves preset=='ultra').
		var mig_ok := (
			GraphicsSettings.migrate_aim_assist_mode(0) == "geometric_pro"
			and GraphicsSettings.migrate_aim_assist_mode(1) == "geometric_pro"
			and GraphicsSettings.migrate_aim_assist_mode(2) == "sight_line"
			and GraphicsSettings.migrate_aim_assist_mode(3) == "pro_none"
			and GraphicsSettings.migrate_aim_assist_mode("clean_pro") == "geometric_pro"
			and GraphicsSettings.migrate_aim_assist_mode("training") == "geometric_pro"
			and GraphicsSettings.migrate_aim_assist_mode("basic") == "sight_line"
			and GraphicsSettings.migrate_aim_assist_mode("off") == "pro_none"
			and GraphicsSettings.migrate_aim_assist_mode("bogus_mode") == "geometric_pro"
			and GraphicsSettings.migrate_aim_assist_mode(GraphicsSettings.migrate_aim_assist_mode("training")) == "geometric_pro"
		)
		var g_mig := GraphicsSettings.new("user://test_v13a_mig_gfx.json")
		g_mig.delete_file()
		g_mig.apply_preset("ultra")
		g_mig.from_dict({"aim_assist_level": 1})
		var mig_ultra_ok := (g_mig.aim_assist_mode == "geometric_pro" and g_mig.preset == "ultra")
		g_mig.delete_file()
		_assert_true(mig_ok and mig_ultra_ok, "28a Legacy aim assist migration idempotent, safe from physics_lab, preserves ultra preset")

		# 28b. ProgressStore v1 -> v2 migration + master_cleared / miss_stats / sandbox_mastered persistence.
		var ps_v2_path := "user://test_v13a_ps_v2.json"
		var f_v1 := FileAccess.open(ps_v2_path, FileAccess.WRITE)
		if f_v1 != null:
			f_v1.store_string(JSON.stringify({"version": 1, "stars": {"L1": 3, "L2": 2}}))
			f_v1.close()
		var ps_v2 := ProgressStore.new(ps_v2_path)
		var v1_kept := (ps_v2.get_stage_stars("L1") == 3 and ps_v2.get_stage_stars("L2") == 2 and ps_v2.get_master_clear_count() == 0)
		ps_v2.record_stage_master_clear("L1")
		ps_v2.record_miss_archetype("thin_cut")
		ps_v2.record_miss_archetype("thin_cut")
		ps_v2.record_miss_archetype("english_spin")
		ps_v2.record_sandbox_mastered()
		var ps_v2_reload := ProgressStore.new(ps_v2_path)
		var top_miss := ps_v2_reload.get_top_miss_archetypes(2)
		var v2_persist_ok := (
			ps_v2_reload.is_stage_master_cleared("L1")
			and ps_v2_reload.get_master_clear_count() == 1
			and ps_v2_reload.get_sandbox_mastered_count() == 1
			and top_miss.size() == 2
			and str(top_miss[0]["id"]) == "thin_cut"
			and int(top_miss[0]["count"]) == 2
		)
		ps_v2_reload.clear_all(true)
		_assert_true(v1_kept and v2_persist_ok, "28b ProgressStore v1->v2 migration & master/miss/sandbox persistence verified")

		# 28c. LAN v2 strict rejection on snapshot/discovery/TCP handshake.
		var base_rules := LanProtocol.build_canonical_rules("geometric_pro", true)
		var base_hash := LanProtocol.compute_profile_hash(base_rules)
		var bad_mode_str := base_rules.duplicate(true)
		bad_mode_str["aim_assist_mode"] = "turbo_laser"
		var bad_mode_int := base_rules.duplicate(true)
		bad_mode_int["aim_assist_mode"] = 0
		var bad_phys := base_rules.duplicate(true)
		bad_phys["physics_revision"] = "legacy-0"
		var bad_cap := base_rules.duplicate(true)
		bad_cap["required_capabilities"] = ["unknown_future_cap"]
		var bad_hash := base_rules.duplicate(true)
		bad_hash["profile_hash"] = "0000000000000000"
		var snap_reject_ok := (
			bool(LanProtocol.validate_rules_snapshot(base_rules.merged({"profile_hash": base_hash}, true))["ok"])
			and not bool(LanProtocol.validate_rules_snapshot(bad_mode_str)["ok"])
			and not bool(LanProtocol.validate_rules_snapshot(bad_mode_int)["ok"])
			and not bool(LanProtocol.validate_rules_snapshot(bad_phys)["ok"])
			and not bool(LanProtocol.validate_rules_snapshot(bad_cap)["ok"])
			and not bool(LanProtocol.validate_rules_snapshot(bad_hash)["ok"])
		)

		# Discovery strictly ignores forged/unknown beacon packets.
		var v2_disc_port := 29857
		var v2_browser := LanDiscovery.new()
		v2_browser.start_browsing(v2_disc_port)
		var raw_udp := PacketPeerUDP.new()
		raw_udp.set_dest_address("127.0.0.1", v2_disc_port)
		raw_udp.put_packet(JSON.stringify({
			"magic": LanProtocol.DISCOVERY_MAGIC,
			"proto": 2,
			"protocol_version": 2,
			"room_id": "forged_bad_mode",
			"room_name": "非法房",
			"host_name": "黑客",
			"port": 29860,
			"physics_revision": LanProtocol.PHYSICS_REVISION,
			"rules_schema_version": LanProtocol.RULES_SCHEMA_VERSION,
			"required_capabilities": LanProtocol.SUPPORTED_CAPABILITIES,
			"aim_assist_mode": "turbo_laser",
			"allow_top_down": true,
		}).to_utf8_buffer())
		raw_udp.put_packet(JSON.stringify({
			"magic": LanProtocol.DISCOVERY_MAGIC,
			"proto": 2,
			"protocol_version": 2,
			"room_id": "forged_bad_hash",
			"room_name": "篡改房",
			"host_name": "黑客",
			"port": 29861,
			"physics_revision": LanProtocol.PHYSICS_REVISION,
			"rules_schema_version": LanProtocol.RULES_SCHEMA_VERSION,
			"required_capabilities": LanProtocol.SUPPORTED_CAPABILITIES,
			"aim_assist_mode": "geometric_pro",
			"allow_top_down": true,
			"profile_hash": "deadbeefdeadbeef",
		}).to_utf8_buffer())
		for _fb_i in range(10):
			v2_browser.poll(0.02)
			OS.delay_msec(5)
		var disc_reject_ok := v2_browser.get_discovered_rooms().is_empty()
		raw_udp.close()
		v2_browser.stop_browsing()
		v2_browser.free()

		# TCP hello rejection of v1 legacy client + missing capabilities + wrong physics_revision.
		var v2_host := LanSession.new()
		var v2_hres := v2_host.host_room("V2房主", "严格校验房", "host", 29862, false, LanProtocol.DEFAULT_DISCOVERY_PORT, "geometric_pro", true)
		var v2_port := int(v2_hres.get("port", 0))
		var v1_reject_ok := _raw_tcp_hello_rejected(v2_host, v2_port, {"proto": 1, "name": "V1旧客"})
		var phys_reject_ok := _raw_tcp_hello_rejected(v2_host, v2_port, {
			"proto": 2, "protocol_version": 2, "name": "坏物理", "physics_revision": "old-phys",
			"rules_schema_version": 2, "supported_capabilities": LanProtocol.SUPPORTED_CAPABILITIES,
		})
		var cap_reject_ok := _raw_tcp_hello_rejected(v2_host, v2_port, {
			"proto": 2, "protocol_version": 2, "name": "缺能力", "physics_revision": LanProtocol.PHYSICS_REVISION,
			"rules_schema_version": 2, "supported_capabilities": [],
		})
		v2_host.leave_room(false)
		v2_host.free()

		_assert_true(
			snap_reject_ok and disc_reject_ok and v1_reject_ok and phys_reject_ok and cap_reject_ok,
			"28c Strict LAN v2 rejects invalid mode/phys/cap/hash & v1 clients (snap=%s, disc=%s, v1=%s, phys=%s, cap=%s)" % [
				str(snap_reject_ok), str(disc_reject_ok), str(v1_reject_ok), str(phys_reject_ok), str(cap_reject_ok)
			]
		)

		# 28d. Modifying lobby rules resets peer_rules_confirmed until matching rules_ack arrives.
		var ack_host := LanSession.new()
		var ack_guest := LanSession.new()
		var ah_res := ack_host.host_room("ACK房主", "确认测试房", "host", 29863, false, LanProtocol.DEFAULT_DISCOVERY_PORT, "geometric_pro", true)
		var ah_port := int(ah_res.get("port", 0))
		ack_guest.join_room("127.0.0.1", ah_port, "ACK客队")
		for _aki in range(60):
			ack_host.poll(0.02)
			ack_guest.poll(0.02)
			if ack_host.peer_rules_confirmed:
				break
			OS.delay_msec(10)
		var init_acked := ack_host.peer_rules_confirmed
		ack_host.set_lobby_rules("host", "sight_line", false)
		var cleared_after_edit := not ack_host.peer_rules_confirmed
		var blocked_unacked := not ack_host.send_match_start(0, {"balls": []}, 1)
		for _aki2 in range(60):
			ack_host.poll(0.02)
			ack_guest.poll(0.02)
			if ack_host.peer_rules_confirmed:
				break
			OS.delay_msec(10)
		var reacked_ok := (ack_host.peer_rules_confirmed and ack_host.peer_confirmed_hash == ack_host.profile_hash)
		var start_after_reack := ack_host.send_match_start(0, {"balls": []}, 1)
		ack_guest.leave_room(false)
		ack_host.leave_room(false)
		ack_guest.free()
		ack_host.free()
		_assert_true(
			init_acked and cleared_after_edit and blocked_unacked and reacked_ok and start_after_reack,
			"28d Rules edit resets peer_rules_confirmed & blocks match_start until new rules_ack arrives"
		)

		# ------------------------------------------------------------------
		# 29. v1.3c Multi-Table, Cue, Tip & Custom Texture Full Regression
		# ------------------------------------------------------------------
		print("--- Section 29: v1.3c Equipment Catalog, Physics Snapshot, Textures, AI & LAN v2 ---")

		# 29a. Catalog completeness (4x4x3 = 48 combos, zero 'stability' cheats),
		#      13 custom textures loadable as Texture2D with compress/mode=2, Zero-Tofu & Zero-Emoji.
		var eq_tables := EquipmentCatalog.get_all_tables()
		var eq_cues := EquipmentCatalog.get_all_cues()
		var eq_tips := EquipmentCatalog.get_all_tips()
		var eq_combo_count := 0
		var eq_no_stability := true
		for t_d in eq_tables:
			var t_json := JSON.stringify(t_d)
			if t_json.contains("stability"):
				eq_no_stability = false
			for c_d in eq_cues:
				var c_json := JSON.stringify(c_d)
				if c_json.contains("stability"):
					eq_no_stability = false
				for tp_d in eq_tips:
					var tp_json := JSON.stringify(tp_d)
					if tp_json.contains("stability"):
						eq_no_stability = false
					eq_combo_count += 1
		_assert_true(
			eq_tables.size() == 4 and eq_cues.size() == 4 and eq_tips.size() == 3 and eq_combo_count == 48 and eq_no_stability,
			"29a Catalog has 4 tables x 4 cues x 3 tips (48 combos) with zero stability cheat keys"
		)

		var eq_tex_dir := "res://assets/textures/equipment/"
		var eq_png_files: Array[String] = []
		var da_eq := DirAccess.open(eq_tex_dir)
		if da_eq != null:
			da_eq.list_dir_begin()
			var fn := da_eq.get_next()
			while not fn.is_empty():
				if not da_eq.current_is_dir() and fn.ends_with(".png"):
					eq_png_files.append(fn)
				fn = da_eq.get_next()
			da_eq.list_dir_end()
		eq_png_files.sort()

		var eq_tex_loaded_ok := (eq_png_files.size() == 13)
		var eq_tex_etc2_ok := (eq_png_files.size() == 13)
		var eq_tex_bad_list: Array[String] = []
		for fn in eq_png_files:
			var res_path := eq_tex_dir + fn
			var loaded_tex: Variant = ResourceLoader.load(res_path)
			if not (loaded_tex is Texture2D):
				eq_tex_loaded_ok = false
				eq_tex_bad_list.append("load:" + fn)
			var imp_path := res_path + ".import"
			if not FileAccess.file_exists(imp_path):
				eq_tex_etc2_ok = false
				eq_tex_bad_list.append("missing_import:" + fn)
			else:
				var imp_txt := FileAccess.get_file_as_string(imp_path)
				if not imp_txt.contains("compress/mode=2"):
					eq_tex_etc2_ok = false
					eq_tex_bad_list.append("mode:" + fn)
		_assert_true(
			eq_png_files.size() == 13 and eq_tex_loaded_ok and eq_tex_etc2_ok,
			"29a All 13 custom equipment textures load as Texture2D with compress/mode=2 (count=%d, issues=%s)" % [
				eq_png_files.size(), ",".join(eq_tex_bad_list)
			]
		)

		var eq_missing_glyphs := 0
		var eq_emoji_count := 0
		var eq_all_ui_strings: Array[String] = []
		eq_all_ui_strings.append_array(EquipmentCatalog.get_all_ui_strings())
		eq_all_ui_strings.append_array(EquipmentModal.get_all_static_ui_strings())
		for s in eq_all_ui_strings:
			eq_missing_glyphs += UiFont.find_missing_chars(s).size()
			eq_emoji_count += _count_disallowed_emojis(s)
		_assert_true(
			eq_missing_glyphs == 0 and eq_emoji_count == 0,
			"29a EquipmentCatalog & EquipmentModal UI strings pass Zero-Tofu (missing=%d) & Zero-Emoji (emojis=%d)" % [
				eq_missing_glyphs, eq_emoji_count
			]
		)

		# 29b. Atomic physics snapshot, measured physical differences, rollback on invalid table_spec,
		#      and exact restore determinism (< 1e-6) with zero preset pollution.
		v13_gfx.apply_preset("ultra")
		var eq_base_spec := sb.get_default_table_spec()
		var eq_base_cfg := sb.get_default_config()
		var eq_std_profile := MatchPhysicsProfile.build_standard(eq_base_spec, eq_base_cfg)
		sb.apply_physics_profile(eq_std_profile)

		var eq_det_state := {
			"balls": [
				{"id": 0, "state": "stationary", "pos": [-0.55, v13_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
				{"id": 1, "state": "stationary", "pos": [0.45, v13_r, 0.08], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
			]
		}
		var eq_det_shot := {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 2.4, "tip_x": 0.25, "tip_y": 0.0, "elevation_deg": 3.0}
		var eq_base_res := sb.simulate_shot(eq_det_state, eq_det_shot)
		var eq_base_final: Dictionary = eq_base_res.get("final_state", {})

		# Pure single-cue-ball rolling test states (unobstructed straight roll).
		var eq_roll_state_px := {
			"balls": [
				{"id": 0, "state": "stationary", "pos": [-0.85, v13_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
			]
		}
		var eq_roll_state_nx := {
			"balls": [
				{"id": 0, "state": "stationary", "pos": [0.85, v13_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
			]
		}
		var eq_roll_state_ctr := {
			"balls": [
				{"id": 0, "state": "stationary", "pos": [0.0, v13_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
			]
		}
		var eq_roll_shot_px := {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 0.48, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 2.0}
		var eq_roll_shot_nx := {"cue_ball_id": 0, "aim_yaw": PI, "speed": 0.48, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 2.0}
		var eq_squirt_shot := {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 2.5, "tip_x": 0.60, "tip_y": 0.0, "elevation_deg": 3.0}

		# club_casual (91mm corner opening)
		var p_club := MatchPhysicsProfile.build("club_casual", "maple_classic", "tip_medium", eq_base_spec, eq_base_cfg)
		var ap_club := sb.apply_physics_profile(p_club)
		var club_corner := float((ap_club.get("geometry", {}) as Dictionary).get("corner_opening", 0.0))
		var club_roll := sb.simulate_shot(eq_roll_state_px, eq_roll_shot_px)
		var club_x := float(((club_roll["final_state"]["balls"] as Array)[0]["pos"] as Array)[0]) - (-0.85)
		# Measure maple_classic right-English deflection.
		sb.simulate_shot(eq_roll_state_ctr, eq_squirt_shot)
		var sq_maple_s := sb.sample_last_shot(0.08)
		var sq_maple_z := absf(float(((sq_maple_s["balls"] as Array)[0]["pos"] as Array)[2]))

		# joy_fast (mu_r = 0.0115) + carbon_ld (k_squirt = 0.028)
		var p_joy := MatchPhysicsProfile.build("joy_fast", "carbon_ld", "tip_medium", eq_base_spec, eq_base_cfg)
		var ap_joy := sb.apply_physics_profile(p_joy)
		var joy_corner := float((ap_joy.get("geometry", {}) as Dictionary).get("corner_opening", 0.0))
		var joy_roll := sb.simulate_shot(eq_roll_state_px, eq_roll_shot_px)
		var joy_x := float(((joy_roll["final_state"]["balls"] as Array)[0]["pos"] as Array)[0]) - (-0.85)
		sb.simulate_shot(eq_roll_state_ctr, eq_squirt_shot)
		var sq_carbon_s := sb.sample_last_shot(0.08)
		var sq_carbon_z := absf(float(((sq_carbon_s["balls"] as Array)[0]["pos"] as Array)[2]))

		# vintage_nap (81mm + mu_nap = 0.0015)
		var p_nap := MatchPhysicsProfile.build("vintage_nap", "maple_classic", "tip_medium", eq_base_spec, eq_base_cfg)
		var ap_nap := sb.apply_physics_profile(p_nap)
		var nap_corner := float((ap_nap.get("geometry", {}) as Dictionary).get("corner_opening", 0.0))
		var nap_roll_px := sb.simulate_shot(eq_roll_state_px, eq_roll_shot_px)
		var nap_roll_nx := sb.simulate_shot(eq_roll_state_nx, eq_roll_shot_nx)
		var nap_dist_px := float(((nap_roll_px["final_state"]["balls"] as Array)[0]["pos"] as Array)[0]) - (-0.85)
		var nap_dist_nx := 0.85 - float(((nap_roll_nx["final_state"]["balls"] as Array)[0]["pos"] as Array)[0])

		var eq_phys_ok := (
			bool(ap_club["ok"]) and bool(ap_joy["ok"]) and bool(ap_nap["ok"])
			and is_equal_approx(club_corner, 0.091)
			and is_equal_approx(joy_corner, 0.084)
			and is_equal_approx(nap_corner, 0.081)
			and joy_x > club_x + 0.25
			and sq_carbon_z < sq_maple_z * 0.65
			and nap_dist_px > nap_dist_nx + 0.10
		)
		_assert_true(
			eq_phys_ok,
			"29b Geometry & physics diffs real (corner=%.3f/%.3f/%.3f, joy_x=%.3f>club_x=%.3f, sq_c=%.5f<sq_m=%.5f, nap+=%.3f>nap-=%.3f)" % [
				club_corner, joy_corner, nap_corner, joy_x, club_x, sq_carbon_z, sq_maple_z, nap_dist_px, nap_dist_nx
			]
		)

		# Verify invalid table_spec triggers atomic rollback without polluting vintage_nap geometry/config.
		var bad_spec_profile := p_nap.duplicate(true)
		var bad_spec_dict := (bad_spec_profile["table_spec"] as Dictionary).duplicate(true)
		bad_spec_dict["corner_opening"] = 0.050
		bad_spec_profile["table_spec"] = bad_spec_dict
		var bad_ap := sb.apply_physics_profile(bad_spec_profile)
		var after_rb_corner := float(sb.get_table_geometry().get("corner_opening", 0.0))
		var after_rb_mu_nap := float(sb.get_active_physics_config().get("mu_nap", 0.0))
		var rollback_ok := (
			not bool(bad_ap["ok"])
			and is_equal_approx(after_rb_corner, 0.081)
			and is_equal_approx(after_rb_mu_nap, 0.0015)
		)
		_assert_true(
			rollback_ok,
			"29b Invalid table_spec triggers atomic rollback preserving prior geometry (corner=%.3f, mu_nap=%.4f)" % [
				after_rb_corner, after_rb_mu_nap
			]
		)

		# Restore standard set & verify final ball positions match default baseline (< 1e-6) and ultra preset untouched.
		sb.apply_physics_profile(eq_std_profile)
		var eq_restored_res := sb.simulate_shot(eq_det_state, eq_det_shot)
		var eq_restored_final: Dictionary = eq_restored_res.get("final_state", {})
		var eq_exact_restore := _balls_state_close(eq_base_final, eq_restored_final, 1e-6)
		_assert_true(
			eq_exact_restore and v13_gfx.preset == "ultra",
			"29b Restored standard profile matches baseline (<1e-6) & preserves preset=='ultra'"
		)

		# 29c. 3D table/cue/tip swap invariants (zero GPUParticles3D, zero extra shadow lights),
		#      academy standard lock & restore, AI adaptation, and LAN v2 equipment enforcement.
		_pending_root.enter_free_play()
		var base_shadow_lights := 0
		var sl_stack: Array[Node] = [_pending_root]
		while not sl_stack.is_empty():
			var sn: Node = sl_stack.pop_back()
			if sn is Light3D and (sn as Light3D).shadow_enabled:
				base_shadow_lights += 1
			for ch_s in sn.get_children():
				sl_stack.append(ch_s)

		var swap_all_ok := true
		for tid in EquipmentCatalog.TABLE_ORDER:
			var sr: Dictionary = _pending_root.apply_equipment_selection(tid, "maple_classic", "tip_medium", false)
			if not bool(sr.get("ok", false)) or _pending_root.table_builder.get_table_model_id() != tid:
				swap_all_ok = false
		for cid in EquipmentCatalog.CUE_ORDER:
			var sr: Dictionary = _pending_root.apply_equipment_selection("xingpai_pro", cid, "tip_medium", false)
			if not bool(sr.get("ok", false)) or _pending_root.cue_visual.get_cue_id() != cid:
				swap_all_ok = false
		for tpid in EquipmentCatalog.TIP_ORDER:
			var sr: Dictionary = _pending_root.apply_equipment_selection("xingpai_pro", "maple_classic", tpid, false)
			if not bool(sr.get("ok", false)) or _pending_root.cue_visual.get_tip_id() != tpid:
				swap_all_ok = false

		var eq_gpu_particles := 0
		var eq_shadow_lights := 0
		var eq_stack: Array[Node] = [_pending_root]
		while not eq_stack.is_empty():
			var en: Node = eq_stack.pop_back()
			if en is GPUParticles3D:
				eq_gpu_particles += 1
			elif en is Light3D and (en as Light3D).shadow_enabled:
				eq_shadow_lights += 1
			for ch_e in en.get_children():
				eq_stack.append(ch_e)
		_assert_true(
			swap_all_ok and eq_gpu_particles == 0 and eq_shadow_lights == base_shadow_lights,
			"29c All 4 tables / 4 cues / 3 tips swap cleanly (gpu_p=%d, shadows=%d==%d)" % [
				eq_gpu_particles, eq_shadow_lights, base_shadow_lights
			]
		)

		# Academy locks to standard set and restores personal equipment on exit.
		_pending_root.apply_equipment_selection("joy_fast", "carbon_ld", "tip_hard", false)
		_pending_root.start_challenge_stage(0, false, false)
		var ac_locked: Dictionary = _pending_root.get_active_equipment()
		var ac_lock_ok := (
			str(ac_locked.get("table_id", "")) == EquipmentCatalog.DEFAULT_TABLE_ID
			and str(ac_locked.get("cue_id", "")) == EquipmentCatalog.DEFAULT_CUE_ID
			and str(ac_locked.get("tip_id", "")) == EquipmentCatalog.DEFAULT_TIP_ID
			and is_equal_approx(float(sb.get_table_geometry().get("corner_opening", 0.0)), 0.085)
		)
		_pending_root.enter_free_play()
		var ac_restored: Dictionary = _pending_root.get_active_equipment()
		var ac_restore_ok := (
			str(ac_restored.get("table_id", "")) == "joy_fast"
			and str(ac_restored.get("cue_id", "")) == "carbon_ld"
			and str(ac_restored.get("tip_id", "")) == "tip_hard"
			and is_equal_approx(float(sb.get_table_geometry().get("corner_opening", 0.0)), 0.084)
		)
		_assert_true(
			ac_lock_ok and ac_restore_ok,
			"29c Academy auto-locks standard kit & restores personal kit on exit (lock=%s, restore=%s)" % [
				str(ac_lock_ok), str(ac_restore_ok)
			]
		)

		# AI adaptation on joy_fast+carbon_ld+tip_hard and vintage_nap+heavy_power+tip_soft.
		var ai_test_state := {
			"balls": [
				{"id": 0, "state": "stationary", "pos": [-0.45, v13_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
				{"id": 1, "state": "stationary", "pos": [0.55, v13_r, 0.30], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
				{"id": 9, "state": "stationary", "pos": [0.40, v13_r, -0.25], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
				{"id": 8, "state": "stationary", "pos": [0.15, v13_r, 0.05], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
			]
		}
		var ai_snap := {
			"current_turn": MatchMode.Side.AI,
			"table_open": true,
			"is_break_shot": false,
			"player_group": MatchMode.Group.OPEN,
			"ai_group": MatchMode.Group.OPEN,
			"ball_in_hand_required": false,
		}
		var ai_combos := [
			["joy_fast", "carbon_ld", "tip_hard"],
			["vintage_nap", "heavy_power", "tip_soft"],
		]
		var ai_all_ok := true
		var ai_diag_parts: Array[String] = []
		for combo in ai_combos:
			var t_id := str(combo[0])
			var c_id := str(combo[1])
			var tp_id := str(combo[2])
			sb.apply_physics_profile(MatchPhysicsProfile.build(t_id, c_id, tp_id, eq_base_spec, eq_base_cfg))
			var ai_inst := AiPlayer.new()
			ai_inst.set_seed(20261227)
			var t0_ms := Time.get_ticks_msec()
			var ai_res := ai_inst.solve_immediately(sb, ai_test_state, ai_snap, "medium")
			var dt_ms := Time.get_ticks_msec() - t0_ms
			var si: Dictionary = ai_res.get("shot_input", {})
			var spd := float(si.get("speed", 0.0))
			var yaw_ok := not is_nan(float(si.get("aim_yaw", NAN)))
			var sim_r := sb.simulate_shot(ai_test_state, si)
			var first_hit_id := -1
			var first_hit_t := INF
			for ev_v in (sim_r.get("events", []) as Array):
				if ev_v is Dictionary and str((ev_v as Dictionary).get("type", "")) == "ball_ball":
					var ev_d := ev_v as Dictionary
					var ba := int(ev_d.get("ball_a", -1))
					var bb := int(ev_d.get("ball_b", -1))
					var tev := float(ev_d.get("time", INF))
					if (ba == 0 and bb > 0) or (bb == 0 and ba > 0):
						if tev < first_hit_t:
							first_hit_t = tev
							first_hit_id = bb if ba == 0 else ba
			var combo_ok := (not si.is_empty() and yaw_ok and spd > 0.1 and dt_ms < 5000 and (first_hit_id == 1 or first_hit_id == 9))
			if not combo_ok:
				ai_all_ok = false
			ai_diag_parts.append("%s+%s:hit=%d,%dms" % [t_id, c_id, first_hit_id, dt_ms])
		_assert_true(
			ai_all_ok,
			"29c AiPlayer produces legal first-contact shots on custom kits (%s)" % ["; ".join(ai_diag_parts)]
		)

		# LAN PVP v2 equipment strict validation, table-change ack reset, cue normalization, & exit restore.
		var eq_rules_base := LanProtocol.build_canonical_rules("geometric_pro", true, LanProtocol.PHYSICS_REVISION, LanProtocol.RULES_SCHEMA_VERSION, LanProtocol.SUPPORTED_CAPABILITIES, "joy_fast", false)
		var eq_bad_tbl := eq_rules_base.duplicate(true)
		eq_bad_tbl["table_model_id"] = "mars_arena"
		var eq_lan_snap_ok := (
			bool(LanProtocol.validate_rules_snapshot(eq_rules_base.merged({"profile_hash": LanProtocol.compute_profile_hash(eq_rules_base)}, true))["ok"])
			and not bool(LanProtocol.validate_rules_snapshot(eq_bad_tbl)["ok"])
			and LanProtocol.validate_network_cue_model("plasma_cue").is_empty()
			and LanProtocol.validate_network_tip_model("diamond_tip").is_empty()
		)

		var eq_host := LanSession.new()
		var eq_guest := LanSession.new()
		var eq_bad_host := eq_host.host_room("房主", "非法台", "host", 29870, false, LanProtocol.DEFAULT_DISCOVERY_PORT, "geometric_pro", true, "mars_arena", true)
		var eq_bad_host_rejected := not bool(eq_bad_host.get("ok", true))
		var eq_hres := eq_host.host_room("房主", "器材房", "host", 29871, false, LanProtocol.DEFAULT_DISCOVERY_PORT, "geometric_pro", true, "xingpai_pro", false)
		var eq_port := int(eq_hres.get("port", 0))
		eq_guest.join_room("127.0.0.1", eq_port, "客队")
		for _eqi in range(60):
			eq_host.poll(0.02)
			eq_guest.poll(0.02)
			if eq_host.peer_rules_confirmed:
				break
			OS.delay_msec(10)
		var eq_init_ack := eq_host.peer_rules_confirmed
		eq_host.set_lobby_rules("host", "geometric_pro", true, "vintage_nap", false)
		var eq_tbl_reset_ok := not eq_host.peer_rules_confirmed
		for _eqi2 in range(60):
			eq_host.poll(0.02)
			eq_guest.poll(0.02)
			if eq_host.peer_rules_confirmed:
				break
			OS.delay_msec(10)
		var eq_reack_ok := eq_host.peer_rules_confirmed and eq_host.table_model_id == "vintage_nap"
		var eq_started := eq_host.send_match_start(1, {"balls": []}, 1)
		for _eqi3 in range(40):
			eq_host.poll(0.02)
			eq_guest.poll(0.02)
			if eq_guest.state == LanSession.State.IN_MATCH:
				break
			OS.delay_msec(10)
		# Guest requests custom cue while allow_custom_cue=false -> normalized to standard maple_classic + tip_medium.
		var eq_norm_box := {"cue": "", "tip": "", "got": false}
		eq_host.shot_requested_with_equipment.connect(func(_si: Dictionary, _ti: int, c_id: String, tp_id: String) -> void:
			eq_norm_box["cue"] = c_id
			eq_norm_box["tip"] = tp_id
			eq_norm_box["got"] = true
		)
		var eq_req_sent := eq_guest.send_shot_request(eq_det_shot, 1, "carbon_ld", "tip_hard")
		for _eqi4 in range(40):
			eq_host.poll(0.02)
			eq_guest.poll(0.02)
			if bool(eq_norm_box["got"]):
				break
			OS.delay_msec(10)
		var eq_cue_norm_ok := (
			eq_req_sent
			and bool(eq_norm_box["got"])
			and str(eq_norm_box["cue"]) == LanProtocol.DEFAULT_CUE_MODEL
			and str(eq_norm_box["tip"]) == LanProtocol.DEFAULT_TIP_MODEL
		)
		eq_guest.leave_room(false)
		eq_host.leave_room(false)
		eq_guest.free()
		eq_host.free()

		# Main scene LAN PVP entry applies room table & standard cue override, and leaving restores personal kit.
		_pending_root.apply_equipment_selection("joy_fast", "carbon_ld", "tip_hard", false)
		_pending_root.enter_lan_pvp_match({
			"starter_side": MatchMode.SIDE_HOST,
			"initial_state": ai_test_state,
			"host_name": "房主",
			"guest_name": "客队",
			"aim_assist_mode": "geometric_pro",
			"allow_top_down": true,
			"table_model_id": "vintage_nap",
			"allow_custom_cue": false,
		})
		var pvp_eq_active: Dictionary = _pending_root.get_active_equipment()
		var pvp_eq_lock_ok := (
			str(pvp_eq_active.get("table_id", "")) == "vintage_nap"
			and str(pvp_eq_active.get("cue_id", "")) == EquipmentCatalog.DEFAULT_CUE_ID
			and str(pvp_eq_active.get("tip_id", "")) == EquipmentCatalog.DEFAULT_TIP_ID
		)
		_pending_root.enter_main_menu(false)
		var pvp_eq_restored: Dictionary = _pending_root.get_active_equipment()
		var pvp_eq_restore_ok := (
			str(pvp_eq_restored.get("table_id", "")) == "joy_fast"
			and str(pvp_eq_restored.get("cue_id", "")) == "carbon_ld"
			and str(pvp_eq_restored.get("tip_id", "")) == "tip_hard"
		)
		_pending_root.apply_equipment_selection(
			EquipmentCatalog.DEFAULT_TABLE_ID,
			EquipmentCatalog.DEFAULT_CUE_ID,
			EquipmentCatalog.DEFAULT_TIP_ID,
			false
		)

		_assert_true(
			eq_lan_snap_ok and eq_bad_host_rejected and eq_init_ack and eq_tbl_reset_ok and eq_reack_ok and eq_started and eq_cue_norm_ok and pvp_eq_lock_ok and pvp_eq_restore_ok,
			"29c LAN v2 equipment enforcement & restore (snap=%s, bad_h=%s, init=%s, rst=%s, reack=%s, start=%s, norm=%s, lock=%s, rest=%s)" % [
				str(eq_lan_snap_ok), str(eq_bad_host_rejected), str(eq_init_ack), str(eq_tbl_reset_ok),
				str(eq_reack_ok), str(eq_started), str(eq_cue_norm_ok), str(pvp_eq_lock_ok), str(pvp_eq_restore_ok)
			]
		)

		_pending_root.progress_store = v13_orig_store
		v13_iso_store.clear_all(true)

		# ------------------------------------------------------------------
		# 30. v1.3b-1 Tour, Series Lifecycle, SessionRulePolicy & AI Styles
		# ------------------------------------------------------------------
		print("--- Section 30: v1.3b-1 Tour, Series Lifecycle, SessionRulePolicy & AI Styles ---")

		# 30a. Multi-frame race_to=2 (2:0, 2:1, 0:2, 1:2) & race_to=3 (3:2 deciding 5th frame)
		#      plus strict alternating break formula (first_breaker + (frame_index - 1)) % 2.
		var s30a_ok := true
		var r2_paths := [
			{"seq": [0, 0], "win": 0, "pf": 2, "af": 0},
			{"seq": [0, 1, 0], "win": 0, "pf": 2, "af": 1},
			{"seq": [1, 1], "win": 1, "pf": 0, "af": 2},
			{"seq": [1, 0, 1], "win": 1, "pf": 1, "af": 2},
		]
		for p_def in r2_paths:
			var ser := SeriesState.new()
			ser.reset_series(2, 0, true)
			var seq: Array = p_def["seq"]
			for i in range(seq.size()):
				var st_after := ser.record_frame_finish(int(seq[i]), "test")
				var is_last := (i == seq.size() - 1)
				if is_last:
					if st_after != SeriesState.MatchStage.MATCH_RESULT:
						s30a_ok = false
				else:
					if st_after != SeriesState.MatchStage.FRAME_RESULT:
						s30a_ok = false
					if not ser.advance_frame():
						s30a_ok = false
			if ser.match_winner_side != int(p_def["win"]) or ser.player_frames != int(p_def["pf"]) or ser.ai_frames != int(p_def["af"]):
				s30a_ok = false

		# race_to = 3 deciding 5th frame (2:2 -> FRAME_RESULT -> 3:2 -> MATCH_RESULT)
		var ser3 := SeriesState.new()
		ser3.reset_series(3, 1, true)
		var r3_seq := [1, 0, 1, 0, 0]
		for i in range(r3_seq.size()):
			var exp_breaker := (1 + i) % 2
			if ser3.compute_breaker_for_frame(ser3.frame_index) != exp_breaker:
				s30a_ok = false
			var st3 := ser3.record_frame_finish(int(r3_seq[i]), "decider")
			if i < r3_seq.size() - 1:
				if st3 != SeriesState.MatchStage.FRAME_RESULT:
					s30a_ok = false
				if not ser3.advance_frame():
					s30a_ok = false
			else:
				if st3 != SeriesState.MatchStage.MATCH_RESULT or ser3.match_winner_side != 0 or ser3.player_frames != 3 or ser3.ai_frames != 2 or ser3.frame_index != 5:
					s30a_ok = false

		# Verify strict alternating break in both SeriesState and MatchMode for first_breaker=PLAYER and AI.
		var alt_ok := true
		for fb_v in [MatchMode.Side.PLAYER, MatchMode.Side.AI]:
			var fb: int = int(fb_v)
			var mm_alt := MatchMode.new()
			mm_alt.sim_bridge = sb
			mm_alt.start_match("medium", fb, 3, true)
			for f_i in range(1, 6):
				var exp_b: int = (fb + (f_i - 1)) % 2
				if mm_alt.frame_index != f_i or mm_alt.breaker_side != exp_b or mm_alt.current_turn != exp_b:
					alt_ok = false
				if mm_alt.series.compute_breaker_for_frame(f_i) != exp_b:
					alt_ok = false
				# Alternate frame winners so race_to=3 reaches frame 5.
				if f_i < 5:
					var w := 0 if (f_i % 2 == 1) else 1
					mm_alt.series.record_frame_finish(w, "alt_test")
					mm_alt._sync_from_series()
					if mm_alt.stage != SeriesState.MatchStage.FRAME_RESULT:
						alt_ok = false
					if mm_alt.advance_frame().is_empty():
						alt_ok = false
		_assert_true(
			s30a_ok and alt_ok,
			"30a Multi-frame race_to=2 (2:0/2:1/0:2/1:2), race_to=3 (3:2) & strict alternating break verified"
		)

		# 30b. CBSA break-and-run (both paths), run-out / full run-out, and negative boundaries.
		# Path 1: Break pots solid 1, single visit clears 2..7 + 8-ball -> break_and_run == true.
		var mm_bnr1 := MatchMode.new()
		mm_bnr1.sim_bridge = sb
		mm_bnr1.start_match("medium", MatchMode.Side.PLAYER, 1, true)
		mm_bnr1.evaluate_turn(_mk_summary(1, [1], [1, 2, 3, 4]), _mk_rack_state([1]))
		mm_bnr1.evaluate_turn(_mk_summary(2, [2, 3, 4, 5, 6, 7], [2]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7]))
		var bnr1_res := mm_bnr1.evaluate_turn(_mk_summary(8, [8], [8]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7, 8]))
		var bnr1_ok := (bool(bnr1_res.get("is_break_and_run", false)) and mm_bnr1.last_frame_break_and_run and not mm_bnr1.last_frame_run_out)

		# Path 2: Break pots ONLY 8-ball (respotted, no foul, keeps turn), then single visit clears 1..7 + 8 -> break_and_run == true.
		var mm_bnr2 := MatchMode.new()
		mm_bnr2.sim_bridge = sb
		mm_bnr2.start_match("medium", MatchMode.Side.PLAYER, 1, true)
		var brk8_res := mm_bnr2.evaluate_turn(_mk_summary(1, [8], [1, 2, 3, 4]), _mk_rack_state([8]))
		var brk8_kept := (not bool(brk8_res.get("foul", true)) and bool(brk8_res.get("kept_turn", false)) and mm_bnr2.is_eight_on_table())
		mm_bnr2.evaluate_turn(_mk_summary(1, [1, 2, 3, 4, 5, 6, 7], [1]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7]))
		var bnr2_res := mm_bnr2.evaluate_turn(_mk_summary(8, [8], [8]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7, 8]))
		var bnr2_ok := (brk8_kept and bool(bnr2_res.get("is_break_and_run", false)) and mm_bnr2.last_frame_break_and_run)

		# Path 3: AI breaks dry (1 visit), player first visit clears all 7 solids + 8 -> full_run_out == true, run_out == true, break_and_run == false.
		var mm_ro := MatchMode.new()
		mm_ro.sim_bridge = sb
		mm_ro.start_match("medium", MatchMode.Side.AI, 1, true)
		mm_ro.evaluate_turn(_mk_summary(1, [], [1, 2, 3, 4]), _mk_rack_state([]))
		mm_ro.evaluate_turn(_mk_summary(1, [1, 2, 3, 4, 5, 6, 7], [1]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7]))
		var ro_res := mm_ro.evaluate_turn(_mk_summary(8, [8], [8]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7, 8]))
		var ro_ok := (
			bool(ro_res.get("is_run_out", false))
			and bool(ro_res.get("is_full_run_out", false))
			and not bool(ro_res.get("is_break_and_run", true))
			and mm_ro.player_run_outs == 1
			and mm_ro.player_full_run_outs == 1
		)

		# Negative 1: AI pots 8-ball early (forfeit win for player) -> neither break_and_run nor run_out.
		var mm_neg1 := MatchMode.new()
		mm_neg1.sim_bridge = sb
		mm_neg1.start_match("medium", MatchMode.Side.AI, 1, true)
		mm_neg1.evaluate_turn(_mk_summary(1, [], [1, 2, 3, 4]), _mk_rack_state([]))
		mm_neg1.evaluate_turn(_mk_summary(1, [1], [1]), _mk_rack_state([1])) # Player claims solids
		mm_neg1.evaluate_turn(_mk_summary(2, [], [2]), _mk_rack_state([1])) # Player misses -> AI turn
		var neg1_res := mm_neg1.evaluate_turn(_mk_summary(9, [8], [9]), _mk_rack_state([1, 8])) # AI illegally pots 8
		var neg1_ok := (
			int(neg1_res.get("frame_winner_side", -1)) == MatchMode.Side.PLAYER
			and not bool(neg1_res.get("is_break_and_run", true))
			and not bool(neg1_res.get("is_run_out", true))
		)

		# Negative 2: Player commits a foul before clearing -> neither break_and_run nor run_out.
		var mm_neg2 := MatchMode.new()
		mm_neg2.sim_bridge = sb
		mm_neg2.start_match("medium", MatchMode.Side.PLAYER, 1, true)
		mm_neg2.evaluate_turn(_mk_summary(1, [], [1, 2, 3, 4], true), _mk_rack_state([])) # Break scratch foul
		mm_neg2.evaluate_turn(_mk_summary(9, [], [9]), _mk_rack_state([])) # AI dry legal shot -> player turn
		mm_neg2.evaluate_turn(_mk_summary(1, [1, 2, 3, 4, 5, 6, 7], [1]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7]))
		var neg2_res := mm_neg2.evaluate_turn(_mk_summary(8, [8], [8]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7, 8]))
		var neg2_ok := (
			not bool(neg2_res.get("is_break_and_run", true))
			and not bool(neg2_res.get("is_run_out", true))
		)

		# Negative 3: Player clears across 2 separate visits -> neither break_and_run nor run_out.
		var mm_neg3 := MatchMode.new()
		mm_neg3.sim_bridge = sb
		mm_neg3.start_match("medium", MatchMode.Side.PLAYER, 1, true)
		mm_neg3.evaluate_turn(_mk_summary(1, [1], [1, 2, 3, 4]), _mk_rack_state([1])) # Player visit 1
		mm_neg3.evaluate_turn(_mk_summary(2, [], [2]), _mk_rack_state([1])) # Player misses
		mm_neg3.evaluate_turn(_mk_summary(9, [], [9]), _mk_rack_state([1])) # AI misses
		mm_neg3.evaluate_turn(_mk_summary(2, [2, 3, 4, 5, 6, 7], [2]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7])) # Player visit 2
		var neg3_res := mm_neg3.evaluate_turn(_mk_summary(8, [8], [8]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7, 8]))
		var neg3_ok := (
			not bool(neg3_res.get("is_break_and_run", true))
			and not bool(neg3_res.get("is_run_out", true))
		)

		_assert_true(
			bnr1_ok and bnr2_ok and ro_ok and neg1_ok and neg2_ok and neg3_ok,
			"30b CBSA break-and-run (2 paths), full run-out & negative boundaries (bnr1=%s, bnr2=%s, ro=%s, n1=%s, n2=%s, n3=%s)" % [
				str(bnr1_ok), str(bnr2_ok), str(ro_ok), str(neg1_ok), str(neg2_ok), str(neg3_ok)
			]
		)

		# 30c. SessionRulePolicy zero-bypass (stations 4 & 5) & lossless exit restore.
		var s30_iso_path := "user://test_v13b1_s30_progress.json"
		var s30_orig_store: ProgressStore = _pending_root.progress_store
		var s30_iso_store := ProgressStore.new(s30_iso_path)
		s30_iso_store.clear_all(true)
		_pending_root.progress_store = s30_iso_store

		v13_gfx.apply_preset("ultra")
		_pending_root.enter_free_play()
		_pending_root.aim_assist.set_mode_id("geometric_pro")
		_pending_root.apply_equipment_selection("joy_fast", "carbon_ld", "tip_hard", false)
		_pending_root.camera_rig.post_shot_policy = CameraRig.PostShotPolicy.TOP_DOWN
		_pending_root.camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)

		# Station 4: whitelist ["sight_line", "pro_none"], geometric_pro & physics_lab blocked.
		var st4_started: bool = _pending_root.start_tour_station("tour_4_vintage_nap")
		var st4_pol: Dictionary = _pending_root.get_active_rule_policy()
		var st4_wl_ok := (
			st4_started
			and SessionRulePolicy.is_aim_mode_allowed(st4_pol, "sight_line")
			and SessionRulePolicy.is_aim_mode_allowed(st4_pol, "pro_none")
			and not SessionRulePolicy.is_aim_mode_allowed(st4_pol, "geometric_pro")
			and not SessionRulePolicy.is_aim_mode_allowed(st4_pol, "physics_lab")
			and SessionRulePolicy.normalize_aim_mode(st4_pol, "geometric_pro") == "sight_line"
			and SessionRulePolicy.normalize_aim_mode(st4_pol, "physics_lab") == "sight_line"
		)
		var st4_cycle_ok := true
		for _ci in range(5):
			_pending_root.cycle_aim_assist()
			var cur_m: String = _pending_root.aim_assist.get_mode_id()
			if cur_m != "sight_line" and cur_m != "pro_none":
				st4_cycle_ok = false

		# Station 5: no top-down + hardcore whitelist + BIH falls back to ORBIT.
		var st5_started: bool = _pending_root.start_tour_station("tour_5_masters_final")
		var st5_pol: Dictionary = _pending_root.get_active_rule_policy()
		var st5_init_no_td: bool = (
			st5_started
			and not bool(st5_pol.get("allow_top_down", true))
			and _pending_root.camera_rig.mode != CameraRig.Mode.TOP_DOWN
			and _pending_root.camera_rig.post_shot_policy != CameraRig.PostShotPolicy.TOP_DOWN
		)
		_pending_root._on_hud_action("cam_top_down")
		var st5_block_td1: bool = (_pending_root.camera_rig.mode != CameraRig.Mode.TOP_DOWN)
		_pending_root._on_hud_action("toggle_camera")
		var st5_block_td2: bool = (_pending_root.camera_rig.mode != CameraRig.Mode.TOP_DOWN)
		# Trigger BIH handoff on AI foul in Station 5 -> camera must fall back to ORBIT (never TOP_DOWN).
		_pending_root.match_mode.current_turn = MatchMode.Side.AI
		_pending_root.match_mode.is_break_shot = true
		var ai_foul_sum := _mk_summary(1, [], [1, 2, 3, 4], true)
		var ai_foul_state := _mk_rack_state([])
		ai_foul_sum["final_state"] = ai_foul_state
		_pending_root.current_state = ai_foul_state.duplicate(true)
		_pending_root._playback_token = {}
		_pending_root._pending_shot_summary = ai_foul_sum
		_pending_root._ai_shot_in_flight = true
		_pending_root._on_playback_finished(false)
		var st5_bih_orbit_ok: bool = (
			_pending_root.phase == _pending_root.PlayPhase.BALL_IN_HAND
			and _pending_root.camera_rig.mode == CameraRig.Mode.ORBIT
		)

		# Exit to main menu and verify full lossless restore of aim, equipment, post_shot_policy, and ultra preset.
		_pending_root.enter_main_menu(false)
		var restored_eq30: Dictionary = _pending_root.get_active_equipment()
		var restore30_ok: bool = (
			_pending_root.aim_assist.get_mode_id() == "geometric_pro"
			and str(restored_eq30.get("table_id", "")) == "joy_fast"
			and str(restored_eq30.get("cue_id", "")) == "carbon_ld"
			and str(restored_eq30.get("tip_id", "")) == "tip_hard"
			and _pending_root.camera_rig.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN
			and v13_gfx.preset == "ultra"
		)
		_assert_true(
			st4_wl_ok and st4_cycle_ok and st5_init_no_td and st5_block_td1 and st5_block_td2 and st5_bih_orbit_ok and restore30_ok,
			"30c SessionRulePolicy blocks bypass & restores prefs (st4=%s/%s, st5=%s/%s/%s/bih=%s, rest=%s)" % [
				str(st4_wl_ok), str(st4_cycle_ok), str(st5_init_no_td), str(st5_block_td1),
				str(st5_block_td2), str(st5_bih_orbit_ok), str(restore30_ok)
			]
		)

		# 30d. FRAME_RESULT sandbox isolation (2x enter/exit) & idempotent advance_match_frame().
		_pending_root.start_tour_station("tour_2_xingpai") # race_to = 2
		var pre_miss_state := _mk_rack_state([])
		_pending_root._critical_miss_record = {
			"pre_shot_state": pre_miss_state,
			"intended_shot": {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 2.5, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 3.0},
			"executed_shot": {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 2.5, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 3.0},
			"miss_archetype": "thin_cut",
		}
		_pending_root.match_mode.evaluate_turn(_mk_summary(1, [1], [1, 2, 3, 4]), _mk_rack_state([1])) # Break pots 1 (table still open)
		_pending_root.match_mode.evaluate_turn(_mk_summary(2, [2, 3, 4, 5, 6, 7], [2]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7])) # Claim & clear solids
		_pending_root.match_mode.evaluate_turn(_mk_summary(8, [8], [8]), _mk_rack_state([1, 2, 3, 4, 5, 6, 7, 8])) # Legally win frame 1 (1:0)
		_pending_root._pending_frame_result_info = {
			"player_won": true, "winner_side": 0, "win_reason": "测试单局胜利",
			"player_frames": 1, "ai_frames": 0, "race_to": 2,
			"next_frame": 2, "next_breaker_side": 1, "next_breaker_name": "攻守均衡派",
			"opponent_name": "攻守均衡派", "has_critical_miss": true,
		}
		_pending_root.phase = _pending_root.PlayPhase.RESULT
		_pending_root.hud.set_match_hud_visible(false)
		_pending_root.menu_ctrl.show_frame_result_modal(_pending_root._pending_frame_result_info)

		var pve_before_sb := s30_iso_store.get_pve_stats()
		var sb_cycles_ok := true
		for _cyc in range(2):
			var entered_sb: bool = _pending_root.enter_critical_miss_sandbox()
			if not entered_sb or not _pending_root.is_in_retry_sandbox():
				sb_cycles_ok = false
			if _pending_root.match_mode.player_frames != 1 or _pending_root.match_mode.ai_frames != 0:
				sb_cycles_ok = false
			if _pending_root._is_ai_turn_phase():
				sb_cycles_ok = false
			if not _pending_root.exit_retry_sandbox():
				sb_cycles_ok = false
			if _pending_root.is_in_retry_sandbox():
				sb_cycles_ok = false
			if _pending_root.match_mode.stage != SeriesState.MatchStage.FRAME_RESULT:
				sb_cycles_ok = false
			if not _pending_root.menu_ctrl.is_frame_result_visible():
				sb_cycles_ok = false
		var pve_after_sb := s30_iso_store.get_pve_stats()
		var no_stat_dup: bool = (int(pve_after_sb["wins"]) == int(pve_before_sb["wins"]) and int(pve_after_sb["losses"]) == int(pve_before_sb["losses"]))

		var adv1_ok: bool = _pending_root.advance_match_frame()
		var adv2_blocked: bool = not _pending_root.advance_match_frame()
		var adv_state_ok: bool = (
			_pending_root.match_mode.frame_index == 2
			and _pending_root.match_mode.stage == SeriesState.MatchStage.PLAYING
			and _pending_root.match_mode.breaker_side == MatchMode.Side.AI
		)
		_pending_root.enter_main_menu(false)
		_assert_true(
			sb_cycles_ok and no_stat_dup and adv1_ok and adv2_blocked and adv_state_ok,
			"30d FRAME_RESULT sandbox 2x enter/exit isolated & advance_match_frame idempotent (sb=%s, stats=%s, adv=%s/%s/%s)" % [
				str(sb_cycles_ok), str(no_stat_dup), str(adv1_ok), str(adv2_blocked), str(adv_state_ok)
			]
		)

		# 30e. AiPlayer style profile weighting (defensive Station 4 vs aggressive Station 1/2) & latency.
		var eq_base_spec30 := sb.get_default_table_spec()
		var eq_base_cfg30 := sb.get_default_config()
		sb.apply_physics_profile(MatchPhysicsProfile.build_standard(eq_base_spec30, eq_base_cfg30))
		var style_state := {
			"balls": [
				{"id": 0, "state": "stationary", "pos": [-0.80, v13_r, 0.35], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
				{"id": 1, "state": "stationary", "pos": [0.60, v13_r, -0.35], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
				{"id": 9, "state": "stationary", "pos": [0.25, v13_r, -0.10], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
				{"id": 8, "state": "stationary", "pos": [0.05, v13_r, 0.20], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
			]
		}
		var style_snap := {
			"current_turn": MatchMode.Side.AI,
			"table_open": false,
			"is_break_shot": false,
			"player_group": MatchMode.Group.SOLIDS,
			"ai_group": MatchMode.Group.STRIPES,
			"ball_in_hand_required": false,
		}
		var st4_style: Dictionary = TourCatalog.get_station("tour_4_vintage_nap").get("ai_style_profile", {})
		var st1_style: Dictionary = TourCatalog.get_station("tour_1_casual").get("ai_style_profile", {})
		var ai_def := AiPlayer.new()
		ai_def.set_seed(1337)
		var ai_agg := AiPlayer.new()
		ai_agg.set_seed(1337)
		var t_def0 := Time.get_ticks_msec()
		var res_def := ai_def.solve_immediately(sb, style_state, style_snap, "hard", st4_style)
		var dt_def := Time.get_ticks_msec() - t_def0
		var t_agg0 := Time.get_ticks_msec()
		var res_agg := ai_agg.solve_immediately(sb, style_state, style_snap, "hard", st1_style)
		var dt_agg := Time.get_ticks_msec() - t_agg0

		# Directly compare safety scoring output on identical state under defensive vs aggressive profiles.
		var safe_cand := {"shot_kind": "safety", "cut_angle": 0.0}
		var safe_sum := _mk_summary(9, [], [9])
		var safe_an := ShotEvaluator.analyze(safe_sum, style_state)
		var sc_safe_def := float(ai_def._score_simulation(safe_cand, safe_sum, style_state, safe_an)["score"])
		var sc_safe_agg := float(ai_agg._score_simulation(safe_cand, safe_sum, style_state, safe_an)["score"])
		var style_ok := (
			not (res_def.get("shot_input", {}) as Dictionary).is_empty()
			and not (res_agg.get("shot_input", {}) as Dictionary).is_empty()
			and sc_safe_def > sc_safe_agg + 100.0
			and dt_def < 5000
			and dt_agg < 5000
		)
		_assert_true(
			style_ok,
			"30e AiPlayer defensive style boosts safety score (def=%.1f > agg=%.1f, dt=%d/%dms)" % [
				sc_safe_def, sc_safe_agg, dt_def, dt_agg
			]
		)

		_pending_root.progress_store = s30_orig_store
		s30_iso_store.clear_all(true)

		# ------------------------------------------------------------------
		# 31. v1.3b-1 ProgressStore v3, RankSystem & Compliance Audit
		# ------------------------------------------------------------------
		print("--- Section 31: v1.3b-1 ProgressStore v3, RankSystem & Compliance Audit ---")

		# 31a. v1 & v2 -> v3 lossless migration, atomic write (no .tmp left), event idempotency & 512 ledger cap.
		var p_v1 := "user://test_v13b1_mig_v1.json"
		var fv1 := FileAccess.open(p_v1, FileAccess.WRITE)
		if fv1 != null:
			fv1.store_string(JSON.stringify({"version": 1, "stars": {"L1": 3, "L3": 2}}))
			fv1.close()
		var ps_m1 := ProgressStore.new(p_v1)
		var mig_v1_ok := (ps_m1.get_stage_stars("L1") == 3 and ps_m1.get_stage_stars("L3") == 2 and ps_m1.get_peak_rank_tier() == 1)
		ps_m1.clear_all(true)

		var p_v2 := "user://test_v13b1_mig_v2.json"
		var fv2 := FileAccess.open(p_v2, FileAccess.WRITE)
		if fv2 != null:
			fv2.store_string(JSON.stringify({
				"version": 2,
				"stars": {"L1": 3, "L2": 3, "L5": 2},
				"pve_stats": {"easy": {"wins": 2, "losses": 1}, "medium": {"wins": 4, "losses": 0}, "hard": {"wins": 1, "losses": 2}},
				"pvp_stats": {"wins": 3, "losses": 1},
				"player_name": "测试球手",
				"master_cleared_stages": {"L1": true, "L2": true},
				"miss_stats": {"thin_cut": 5, "english_spin": 2},
				"sandbox_mastered_count": 7,
			}))
			fv2.close()
		var ps_m2 := ProgressStore.new(p_v2)
		var v2_saved := ps_m2.save_progress()
		var no_tmp_left := not FileAccess.file_exists(p_v2 + ".tmp")
		var ps_m2_re := ProgressStore.new(p_v2)
		var mig_v2_ok := (
			v2_saved
			and no_tmp_left
			and ps_m2_re.get_stage_stars("L1") == 3
			and ps_m2_re.get_stage_stars("L5") == 2
			and int(ps_m2_re.get_pve_stats("medium")["wins"]) == 4
			and int(ps_m2_re.get_pvp_stats()["wins"]) == 3
			and ps_m2_re.get_player_name() == "测试球手"
			and ps_m2_re.get_master_clear_count() == 2
			and ps_m2_re.get_sandbox_mastered_count() == 7
			and str(ps_m2_re.get_top_miss_archetypes(1)[0]["id"]) == "thin_cut"
		)

		# Event idempotency (duplicate submission rejected, counters untouched).
		var ev_shot_1 := ps_m2_re.record_formal_shot_event("m_dup|1|1|0", {
			"count_career": true, "pot_happened": true, "pots_in_shot": 2,
			"is_break": false, "is_foul": false, "streak": 3, "callouts": ["bank"],
		})
		var ev_shot_2 := ps_m2_re.record_formal_shot_event("m_dup|1|1|0", {
			"count_career": true, "pot_happened": true, "pots_in_shot": 2,
			"is_break": false, "is_foul": false, "streak": 3, "callouts": ["bank"],
		})
		var ev_hon_1 := ps_m2_re.record_frame_honors("m_dup|1|honors", true, false, false)
		var ev_hon_2 := ps_m2_re.record_frame_honors("m_dup|1|honors", true, false, false)
		var ev_tour_1 := ps_m2_re.record_tour_match_result("m_dup|tour_end", "tour_1_casual", true, 1, true, true, 1)
		var ev_tour_2 := ps_m2_re.record_tour_match_result("m_dup|tour_end", "tour_1_casual", true, 1, true, true, 1)
		var career_dup := ps_m2_re.get_career_stats()
		var t1_rec := ps_m2_re.get_tour_station_record("tour_1_casual")
		var idemp_ok := (
			ev_shot_1 and not ev_shot_2
			and ev_hon_1 and not ev_hon_2
			and ev_tour_1 and not ev_tour_2
			and int(career_dup["total_shots"]) == 1
			and int(career_dup["total_pots"]) == 2
			and int(career_dup["break_and_runs"]) == 1
			and int(t1_rec["wins"]) == 1
			and int(t1_rec["attempts"]) == 1
			and int(ps_m2_re.get_callout_codex()["bank"]["formal_count"]) == 1
		)
		# Verify 512 ledger cap evicts oldest while preserving newest.
		for k_idx in range(520):
			ps_m2_re.mark_settled_event("cap_evt_%d" % k_idx)
		var cap_ok := (not ps_m2_re.has_settled_event("cap_evt_0") and ps_m2_re.has_settled_event("cap_evt_519"))
		ps_m2_re.clear_all(true)
		_assert_true(
			mig_v1_ok and mig_v2_ok and idemp_ok and cap_ok,
			"31a ProgressStore v1/v2->v3 migration, atomic write, idempotency & 512 cap (v1=%s, v2=%s, idemp=%s, cap=%s)" % [
				str(mig_v1_ok), str(mig_v2_ok), str(idemp_ok), str(cap_ok)
			]
		)

		# 31b. 9-kind callout codex: discovered (practice) vs formal_count bronze/silver/gold seals.
		var p_cdx := "user://test_v13b1_codex.json"
		var ps_cdx := ProgressStore.new(p_cdx)
		ps_cdx.clear_all(true)
		ps_cdx.record_callout("masse", false)
		var cdx_prac: Dictionary = ps_cdx.get_callout_codex()["masse"]
		var prac_sep_ok := (bool(cdx_prac["discovered"]) and int(cdx_prac["formal_count"]) == 0 and ps_cdx.get_callout_medal_tier("masse") == 0)
		ps_cdx.record_callout("masse", true)
		var bronze_ok := (ps_cdx.get_callout_medal_tier("masse") == 1)
		for _mi in range(4):
			ps_cdx.record_callout("masse", true)
		var silver_ok := (ps_cdx.get_callout_medal_tier("masse") == 2)
		for _gi in range(15):
			ps_cdx.record_callout("masse", true)
		var gold_ok := (ps_cdx.get_callout_medal_tier("masse") == 3 and int(ps_cdx.get_callout_codex()["masse"]["formal_count"]) == 20)
		var nine_kinds_ok := (ProgressStore.CALLOUT_KINDS.size() == 9 and ps_cdx.get_callout_codex().size() == 9)
		ps_cdx.clear_all(true)
		_assert_true(
			prac_sep_ok and bronze_ok and silver_ok and gold_ok and nine_kinds_ok,
			"31b 9-kind codex separates discovered vs formal bronze/silver/gold seals"
		)

		# 31c. RankSystem L1->L6 anti-shortcut (wide club_casual cannot jump past L2), monotonic peak_rank_tier, 6 honors.
		var p_rk := "user://test_v13b1_rank.json"
		var ps_rk := ProgressStore.new(p_rk)
		ps_rk.clear_all(true)
		var t_l1 := int(RankSystem.compute_rank_summary(ps_rk)["tier"])
		# Grinding only wide club_casual (station 1 + ghosts 3/4/5/6 on club_casual) must stay capped at L2!
		ps_rk.record_tour_match_result("rk|t1", "tour_1_casual", true, 1, false, false, 1)
		ps_rk.record_ghost_certified("rk|g3", "3", "club_casual", 3, 0, false, false)
		ps_rk.record_ghost_certified("rk|g4", "4", "club_casual", 4, 0, false, false)
		ps_rk.record_ghost_certified("rk|g5", "5", "club_casual", 5, 0, false, false)
		ps_rk.record_ghost_certified("rk|g6", "6", "club_casual", 6, 0, true, true)
		var t_wide_cap := int(RankSystem.compute_rank_summary(ps_rk)["tier"])
		# Step-by-step legal progression L2 -> L3 -> L4 -> L5 -> L6.
		ps_rk.record_tour_match_result("rk|t2", "tour_2_xingpai", true, 2, false, false, 1)
		var t_l3 := int(RankSystem.compute_rank_summary(ps_rk)["tier"])
		ps_rk.record_tour_match_result("rk|t3", "tour_3_joy_fast", true, 2, false, false, 1)
		var t_l4 := int(RankSystem.compute_rank_summary(ps_rk)["tier"])
		ps_rk.record_tour_match_result("rk|t4", "tour_4_vintage_nap", true, 3, true, true, 1)
		var t_l5 := int(RankSystem.compute_rank_summary(ps_rk)["tier"])
		ps_rk.record_tour_match_result("rk|t5", "tour_5_masters_final", true, 3, true, true, 1)
		var t_l6 := int(RankSystem.compute_rank_summary(ps_rk)["tier"])
		# Peak rank monotonic non-decreasing check.
		var downgrade_rejected := not ps_rk.update_peak_rank_tier(2)
		var peak_kept := (ps_rk.get_peak_rank_tier() == 6 and int(RankSystem.compute_rank_summary(ps_rk)["peak_tier"]) == 6)

		# Verify Tour 5 reaches L6 BEFORE unlocking realistic_stroke_master (non-gating check).
		var t_l6_no_rs := (t_l6 == 6)
		# Verify all 7 independent honor badges unlock + equipped title switching.
		ps_rk.record_frame_honors("rk|bnr", true, false, false)
		ps_rk.record_ghost_certified("rk|g8", "8", "vintage_nap", 8, 0, false, true, false)
		ps_rk.record_ghost_certified("rk|g10", "10", "vintage_nap", 10, 0, false, true, true)
		for st_i in range(1, 16):
			ps_rk.record_stage_master_clear("L%d" % st_i)
		var honors_list: Array = RankSystem.compute_rank_summary(ps_rk).get("honors", [])
		var all_7_honors := (honors_list.size() == 7)
		var has_rs_honor := false
		for h_item in honors_list:
			var hd := h_item as Dictionary
			if str(hd.get("id", "")) == "realistic_stroke_master" and bool(hd.get("unlocked", false)):
				has_rs_honor = true
			if not bool(hd.get("unlocked", false)):
				all_7_honors = false
		all_7_honors = all_7_honors and has_rs_honor
		ps_rk.set_equipped_title("无辅清台大师")
		var title_ok := (ProgressStore.new(p_rk).get_equipped_title() == "无辅清台大师")
		ps_rk.clear_all(true)
		_assert_true(
			t_l1 == 1 and t_wide_cap == 2 and t_l3 == 3 and t_l4 == 4 and t_l5 == 5 and t_l6_no_rs
			and downgrade_rejected and peak_kept and all_7_honors and title_ok,
			"31c RankSystem L1->L6 anti-shortcut, monotonic peak & 7 honors (tiers=%d/%d/%d/%d/%d/%d, honors=%d/all=%s/rs=%s, title=%s)" % [
				t_l1, t_wide_cap, t_l3, t_l4, t_l5, t_l6, honors_list.size(), str(all_7_honors), str(has_rs_honor), str(title_ok)
			]
		)

		# 31d. Zero-Tofu / Zero-Emoji audit on v1.3b-1 scripts, zero GPUParticles3D, & LAN schema 3 zero-regression.
		var b1_ui_strings: Array[String] = []
		b1_ui_strings.append_array(TourCatalog.get_all_ui_strings())
		b1_ui_strings.append_array(RankSystem.get_all_ui_strings())
		b1_ui_strings.append_array(TourSelectModal.get_all_static_ui_strings())
		b1_ui_strings.append_array(PreMatchModal.get_all_static_ui_strings())
		b1_ui_strings.append_array(ProfileModal.get_all_static_ui_strings())
		var b1_missing := 0
		var b1_emojis := 0
		var b1_missing_samples: Array[String] = []
		for s in b1_ui_strings:
			var m_arr := UiFont.find_missing_chars(s)
			if not m_arr.is_empty():
				b1_missing += m_arr.size()
				for mc in m_arr:
					if b1_missing_samples.size() < 6:
						b1_missing_samples.append(str(mc))
			b1_emojis += _count_disallowed_emojis(s)

		# Also scan all non-comment string literals inside menu_controller.gd & hud_controller.gd for Zero-Tofu.
		var mh_missing := 0
		var mh_files := [
			"res://scripts/presentation/menu_controller.gd",
			"res://scripts/presentation/hud_controller.gd",
			"res://scripts/presentation/tour_select_modal.gd",
			"res://scripts/presentation/pre_match_modal.gd",
			"res://scripts/presentation/profile_modal.gd",
		]
		for mp in mh_files:
			var mtxt := FileAccess.get_file_as_string(mp)
			for mc in UiFont.find_missing_chars(mtxt):
				mh_missing += 1
				if b1_missing_samples.size() < 8:
					b1_missing_samples.append(str(mc))

		var s31_gpu_count := 0
		var s31_stack: Array[Node] = [_pending_root]
		while not s31_stack.is_empty():
			var n31: Node = s31_stack.pop_back()
			if n31 is GPUParticles3D:
				s31_gpu_count += 1
			for ch31 in n31.get_children():
				s31_stack.append(ch31)

		var lan_mm := MatchMode.new()
		lan_mm.sim_bridge = sb
		lan_mm.start_pvp_match("房主", "客队", MatchMode.Side.PLAYER, MatchMode.Side.PLAYER, {}, "geometric_pro", true, "xingpai_pro", true)
		var lan_v3_ok := (
			LanProtocol.RULES_SCHEMA_VERSION == 4
			and LanProtocol.SUPPORTED_CAPABILITIES.has("race_to_v1")
			and LanProtocol.PHYSICS_REVISION == "c8b-phys-2"
			and lan_mm.race_to == 1
			and lan_mm.is_pvp
		)

		_assert_true(
			b1_missing == 0 and mh_missing == 0 and b1_emojis == 0 and s31_gpu_count == 0 and lan_v3_ok,
			"31d Compliance & LAN v3 zero-regression (ui_miss=%d, file_miss=%d, emojis=%d, gpu_p=%d, lan_v3=%s, samples=%s)" % [
				b1_missing, mh_missing, b1_emojis, s31_gpu_count, str(lan_v3_ok), ",".join(b1_missing_samples)
			]
		)

		# ------------------------------------------------------------------
		# 32. v1.3b-2 Ghost Run-Out: 3-Tier Geometry, Exact Rules,
		#     Daily Dual-Track Anti-Scum & 6-Tier Rank Alternate Paths
		# ------------------------------------------------------------------
		print("--- Section 32: v1.3b-2 Ghost Run-Out Geometry, Rules, Daily & Rank ---")

		# 32a. Target ball IDs (zero duplicate 8-ball), 4 tables x N=2..10 random & fallback verify, vintage_nap & determinism.
		var ids_ok := true
		var ids_n2 := GhostLayoutGenerator.get_target_ball_ids(2)
		var ids_n8 := GhostLayoutGenerator.get_target_ball_ids(8)
		var ids_n9 := GhostLayoutGenerator.get_target_ball_ids(9)
		var ids_n10 := GhostLayoutGenerator.get_target_ball_ids(10)
		if ids_n2 != [1, 8] or ids_n8 != [1, 2, 3, 4, 5, 6, 7, 8] or ids_n9 != [1, 2, 3, 4, 5, 6, 7, 9, 8] or ids_n10 != [1, 2, 3, 4, 5, 6, 7, 9, 10, 8]:
			ids_ok = false
		for n_chk in range(2, 11):
			var arr := GhostLayoutGenerator.get_target_ball_ids(n_chk)
			if arr.size() != n_chk or arr[arr.size() - 1] != 8:
				ids_ok = false
			var seen_id: Dictionary = {}
			var count_8 := 0
			for bid in arr:
				if seen_id.has(bid):
					ids_ok = false
				seen_id[bid] = true
				if bid == 8:
					count_8 += 1
			if count_8 != 1:
				ids_ok = false

		var s32_tables: Array[String] = ["club_casual", "xingpai_pro", "joy_fast", "vintage_nap"]
		var nap_flag_ok := (
			GhostLayoutGenerator.table_has_nap("vintage_nap")
			and not GhostLayoutGenerator.table_has_nap("club_casual")
			and not GhostLayoutGenerator.table_has_nap("xingpai_pro")
			and not GhostLayoutGenerator.table_has_nap("joy_fast")
		)
		var rand_matrix_ok := true
		var fb_matrix_ok := true
		var s32_fail_notes: Array[String] = []
		var base_spec_32 := sb.get_default_table_spec()
		var base_cfg_32 := sb.get_default_config()
		for tid in s32_tables:
			var t_prof := MatchPhysicsProfile.build(tid, EquipmentCatalog.DEFAULT_CUE_ID, EquipmentCatalog.DEFAULT_TIP_ID, base_spec_32, base_cfg_32)
			sb.apply_physics_profile(t_prof)
			var t_geom := sb.get_table_geometry()
			for n_b in range(2, 11):
				var seed_s := "s32_test|%s|%d" % [tid, n_b]
				var gen_res := GhostLayoutGenerator.generate_layout(n_b, tid, seed_s, t_geom, sb)
				var g_ver := GhostLayoutGenerator.verify_layout(gen_res.get("state", {}), tid, t_geom, sb)
				if not bool(gen_res.get("ok", false)) or not bool(g_ver.get("ok", false)):
					rand_matrix_ok = false
					if s32_fail_notes.size() < 4:
						s32_fail_notes.append("rnd:%s:%d:%s" % [tid, n_b, ",".join(g_ver.get("reasons", []))])
				for my in [false, true]:
					var fb_st := GhostLayoutGenerator.get_fallback_template_state(n_b, tid, bool(my), t_geom)
					var fb_v := GhostLayoutGenerator.verify_layout(fb_st, tid, t_geom, sb)
					if not bool(fb_v.get("ok", false)):
						fb_matrix_ok = false
						if s32_fail_notes.size() < 4:
							s32_fail_notes.append("fb:%s:%d:my=%s:%s" % [tid, n_b, str(my), ",".join(fb_v.get("reasons", []))])

		# Determinism check across identical daily seed parameters.
		var det_prof := MatchPhysicsProfile.build("xingpai_pro", EquipmentCatalog.DEFAULT_CUE_ID, EquipmentCatalog.DEFAULT_TIP_ID, base_spec_32, base_cfg_32)
		sb.apply_physics_profile(det_prof)
		var det_geom := sb.get_table_geometry()
		var det_seed := GhostLayoutGenerator.make_daily_seed("2026-12-27", "xingpai_pro", 2, MatchPhysicsProfile.PHYSICS_REVISION)
		var det_a := GhostLayoutGenerator.generate_layout(5, "xingpai_pro", det_seed, det_geom, sb)
		var det_b := GhostLayoutGenerator.generate_layout(5, "xingpai_pro", det_seed, det_geom, sb)
		var det_ok := _balls_state_close(det_a.get("state", {}), det_b.get("state", {}), 1e-6)
		sb.apply_physics_profile(MatchPhysicsProfile.build_standard(base_spec_32, base_cfg_32))

		_assert_true(
			ids_ok and nap_flag_ok and rand_matrix_ok and fb_matrix_ok and det_ok,
			"32a GhostLayoutGenerator IDs, 4x9 random/fallback verify, nap & determinism (ids=%s, nap=%s, rnd=%s, fb=%s, det=%s, notes=%s)" % [
				str(ids_ok), str(nap_flag_ok), str(rand_matrix_ok), str(fb_matrix_ok), str(det_ok), ";".join(s32_fail_notes)
			]
		)

		# 32b. Exact GhostChallengeMode rule order, first-shot BIH lock, practice continuation & race-to-3 lifecycle.
		var gm_t := GhostChallengeMode.new()
		gm_t.sim_bridge = sb
		var s32_r := 0.028575
		var mk_g_state := func(ids_alive: Array, cue_xz: Vector2 = Vector2(-0.50, 0.0)) -> Dictionary:
			var arr: Array = [{
				"id": 0, "state": "stationary", "pos": [cue_xz.x, s32_r, cue_xz.y],
				"vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0],
			}]
			var idx_i := 0
			for bid_v in ids_alive:
				var bid := int(bid_v)
				arr.append({
					"id": bid, "state": "stationary",
					"pos": [0.10 + float(idx_i) * 0.20, s32_r, -0.20 + float(idx_i % 2) * 0.40],
					"vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0],
				})
				idx_i += 1
			return {"balls": arr}

		# First-shot BIH movable multiple times, then locked permanently after shot 1.
		gm_t.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.PRACTICE, "ball_count": 3, "table_id": "xingpai_pro", "custom_start_state": mk_g_state.call([1, 2, 8])}, base_spec_32)
		var bih_init_ok := (
			gm_t.bih_available
			and gm_t.set_cue_ball_position(Vector2(-0.40, 0.15))
			and gm_t.set_cue_ball_position(Vector2(-0.30, -0.10))
		)
		var shot1_pre := gm_t.current_state.duplicate(true)
		var shot1_post: Dictionary = mk_g_state.call([2, 8], Vector2(-0.15, 0.0))
		var shot1_res := gm_t.evaluate_shot_outcome(shot1_pre, _mk_summary(1, [1], []), shot1_post)
		var bih_locked_ok := (
			not gm_t.bih_available
			and not gm_t.set_cue_ball_position(Vector2(-0.20, 0.20))
			and str(shot1_res.get("outcome", "")) == "continue"
			and not bool(shot1_res.get("frame_over", true))
		)

		# Early 8-ball (both ordinary + 8 in same shot) -> loss.
		gm_t.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED, "ball_count": 3, "table_id": "xingpai_pro", "custom_start_state": mk_g_state.call([1, 2, 8])}, base_spec_32)
		var early8_g := gm_t.evaluate_shot_outcome(gm_t.current_state.duplicate(true), _mk_summary(1, [1, 8], []), mk_g_state.call([2]))
		var early8_g_ok := (bool(early8_g["frame_over"]) and not bool(early8_g["frame_won"]) and str(early8_g["outcome"]) == "early_eight")

		# No-hit foul -> loss.
		gm_t.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED, "ball_count": 3, "table_id": "xingpai_pro", "custom_start_state": mk_g_state.call([1, 2, 8])}, base_spec_32)
		var nohit_g := gm_t.evaluate_shot_outcome(gm_t.current_state.duplicate(true), _mk_summary(-1, [], [0]), gm_t.current_state.duplicate(true))
		var nohit_g_ok := (bool(nohit_g["frame_over"]) and not bool(nohit_g["frame_won"]) and bool(nohit_g["foul"]))

		# Scratch foul -> loss.
		gm_t.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED, "ball_count": 3, "table_id": "xingpai_pro", "custom_start_state": mk_g_state.call([1, 2, 8])}, base_spec_32)
		var scr_g := gm_t.evaluate_shot_outcome(gm_t.current_state.duplicate(true), _mk_summary(1, [1], [], true), mk_g_state.call([2, 8]))
		var scr_g_ok := (bool(scr_g["frame_over"]) and not bool(scr_g["frame_won"]) and bool(scr_g["foul"]))

		# Touching 8-ball first while ordinary balls remain -> loss.
		gm_t.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED, "ball_count": 3, "table_id": "xingpai_pro", "custom_start_state": mk_g_state.call([1, 2, 8])}, base_spec_32)
		var hit8_g := gm_t.evaluate_shot_outcome(gm_t.current_state.duplicate(true), _mk_summary(8, [1], []), mk_g_state.call([2, 8]))
		var hit8_g_ok := (bool(hit8_g["frame_over"]) and not bool(hit8_g["frame_won"]) and bool(hit8_g["foul"]))

		# Clear ordinary -> legal 8-ball win.
		gm_t.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED, "ball_count": 2, "table_id": "xingpai_pro", "custom_start_state": mk_g_state.call([1, 8])}, base_spec_32)
		gm_t.evaluate_shot_outcome(gm_t.current_state.duplicate(true), _mk_summary(1, [1], []), mk_g_state.call([8]))
		var win8_g := gm_t.evaluate_shot_outcome(gm_t.current_state.duplicate(true), _mk_summary(8, [8], []), mk_g_state.call([]))
		var win8_g_ok := (bool(win8_g["frame_over"]) and bool(win8_g["frame_won"]) and str(win8_g["outcome"]) == "frame_cleared")

		# Practice miss -> continue_after_miss_in_practice() locks out BIH & certification permanently.
		gm_t.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.PRACTICE, "ball_count": 3, "table_id": "xingpai_pro", "custom_start_state": mk_g_state.call([1, 2, 8])}, base_spec_32)
		gm_t.evaluate_shot_outcome(gm_t.current_state.duplicate(true), _mk_summary(1, [], [1]), mk_g_state.call([1, 2, 8]))
		var cont_ok := (
			gm_t.continue_after_miss_in_practice()
			and gm_t.continued_after_miss
			and not gm_t.bih_available
			and not gm_t.is_certified_eligible()
			and gm_t.stage == GhostChallengeMode.GhostStage.PLAYING
		)

		# Certified race-to-3 (3:1): PLAYING -> FRAME_RESULT -> advance_frame (idempotent) -> SERIES_RESULT.
		gm_t.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED, "ball_count": 2, "table_id": "xingpai_pro", "race_to": 3}, base_spec_32)
		var g_seq: Array[bool] = [true, false, true, true]
		var series_flow_ok := true
		for fi in range(g_seq.size()):
			var won_f: bool = g_seq[fi]
			if gm_t.stage != GhostChallengeMode.GhostStage.PLAYING:
				series_flow_ok = false
			if won_f:
				var st_only8: Dictionary = mk_g_state.call([8])
				gm_t.current_state = st_only8.duplicate(true)
				gm_t.evaluate_shot_outcome(st_only8, _mk_summary(8, [8], []), mk_g_state.call([]))
			else:
				gm_t.evaluate_shot_outcome(gm_t.current_state.duplicate(true), _mk_summary(-1, [], [0]), gm_t.current_state.duplicate(true))
			if fi < g_seq.size() - 1:
				if gm_t.stage != GhostChallengeMode.GhostStage.FRAME_RESULT:
					series_flow_ok = false
				if gm_t.advance_frame(base_spec_32).is_empty():
					series_flow_ok = false
				if not gm_t.advance_frame(base_spec_32).is_empty():
					series_flow_ok = false # Must be idempotent while PLAYING
			else:
				if gm_t.stage != GhostChallengeMode.GhostStage.SERIES_RESULT or not gm_t.run_over or not gm_t.run_won:
					series_flow_ok = false
				if gm_t.player_frames != 3 or gm_t.ghost_frames != 1:
					series_flow_ok = false

		_assert_true(
			bih_init_ok and bih_locked_ok and early8_g_ok and nohit_g_ok and scr_g_ok and hit8_g_ok and win8_g_ok and cont_ok and series_flow_ok,
			"32b Ghost rules, BIH lock, practice continue & race-to-3 (bih=%s/%s, e8=%s, nh=%s, scr=%s, h8=%s, w8=%s, cont=%s, ser=%s)" % [
				str(bih_init_ok), str(bih_locked_ok), str(early8_g_ok), str(nohit_g_ok),
				str(scr_g_ok), str(hit8_g_ok), str(win8_g_ok), str(cont_ok), str(series_flow_ok)
			]
		)

		# 32c. Daily Ghost dual-track anti-scum & lossless resume.
		var s32_orig_store: ProgressStore = _pending_root.progress_store
		var s32_iso_store := ProgressStore.new("user://test_v13b2_s32_progress.json")
		s32_iso_store.clear_all(true)
		_pending_root.progress_store = s32_iso_store

		var d_id := GhostLayoutGenerator.get_local_daily_id()
		var started_df: bool = _pending_root.start_ghost_run({
			"sub_mode": GhostChallengeMode.GhostSubMode.DAILY_FIRST,
			"daily_id": d_id,
			"cue_id": "carbon_ld",
			"tip_id": "tip_hard",
		})
		var df_saved_state: Dictionary = _pending_root.current_state.duplicate(true)
		var df_rec1 := s32_iso_store.get_daily_ghost_for_date(d_id)
		var df_persist_ok := (
			started_df
			and str(df_rec1.get("first_try_status", "")) == "in_progress"
			and not (df_rec1.get("first_try_resume_snapshot", {}) as Dictionary).is_empty()
		)
		_pending_root.enter_main_menu(false)
		var dup_begin_rejected := not s32_iso_store.begin_daily_first_attempt(d_id, {}, {})
		_pending_root.apply_equipment_selection("club_casual", "maple_classic", "tip_soft", false)
		var resumed_ok: bool = _pending_root.resume_daily_first_ghost(d_id)
		var res_eq: Dictionary = _pending_root.get_active_equipment()
		var resume_lossless_ok := (
			resumed_ok
			and _balls_state_close(_pending_root.current_state, df_saved_state, 1e-5)
			and str(res_eq.get("cue_id", "")) == "carbon_ld"
			and str(res_eq.get("tip_id", "")) == "tip_hard"
		)
		_pending_root.enter_main_menu(false)
		var abandon_ok := s32_iso_store.abandon_daily_first_attempt(d_id)
		var df_after_ab := s32_iso_store.get_daily_ghost_for_date(d_id)
		var abandon_locked_ok := (
			abandon_ok
			and str(df_after_ab.get("first_try_status", "")) == "abandoned"
			and bool(df_after_ab.get("first_try_done", false))
			and not s32_iso_store.begin_daily_first_attempt(d_id, {}, {})
		)

		# Verify daily_best never mutates settled first-try fields / streak_days / completed_days.
		var s32_iso_daily2 := ProgressStore.new("user://test_v13b2_s32_daily2.json")
		s32_iso_daily2.clear_all(true)
		var d_id2 := "2026-12-27"
		s32_iso_daily2.begin_daily_first_attempt(d_id2, {}, {})
		var comp_ok := s32_iso_daily2.complete_daily_first_attempt("df2|end", d_id2, true, 5, 3, 1, 14)
		var before_best := s32_iso_daily2.get_daily_ghost_for_date(d_id2)
		s32_iso_daily2.record_daily_best_attempt(d_id2, false, 2, 0, 3, 9)
		s32_iso_daily2.record_daily_best_attempt(d_id2, true, 5, 3, 0, 11)
		var after_best := s32_iso_daily2.get_daily_ghost_for_date(d_id2)
		var dual_track_ok := (
			comp_ok
			and str(after_best["first_try_status"]) == str(before_best["first_try_status"])
			and bool(after_best["first_try_won"]) == bool(before_best["first_try_won"])
			and int(after_best["streak_days"]) == int(before_best["streak_days"])
			and int(after_best["completed_days"]) == int(before_best["completed_days"])
			and int(after_best["best_attempts"]) == int(before_best["best_attempts"]) + 2
			and int(after_best["best_frames_lost"]) == 0
			and int(after_best["best_shots"]) == 11
		)
		s32_iso_daily2.clear_all(true)
		_pending_root.progress_store = s32_orig_store
		s32_iso_store.clear_all(true)

		_assert_true(
			df_persist_ok and dup_begin_rejected and resume_lossless_ok and abandon_locked_ok and dual_track_ok,
			"32c Daily Ghost dual-track anti-scum & resume (persist=%s, dup_rej=%s, resume=%s, abandon=%s, dual=%s)" % [
				str(df_persist_ok), str(dup_begin_rejected), str(resume_lossless_ok), str(abandon_locked_ok), str(dual_track_ok)
			]
		)

		# 32d. RankSystem Ghost alternate promotion ladder (L2 wide cap, L3/L4/L5) & 8/10-ball honors.
		var ps_g_rk := ProgressStore.new("user://test_v13b2_ghost_rank.json")
		ps_g_rk.clear_all(true)
		ps_g_rk.record_ghost_certified("gr|c3", "3", "club_casual", 3, 0, false, false)
		ps_g_rk.record_ghost_certified("gr|c4", "4", "club_casual", 3, 0, false, false)
		ps_g_rk.record_ghost_certified("gr|c5", "5", "club_casual", 3, 0, false, false)
		ps_g_rk.record_ghost_certified("gr|c6", "6", "club_casual", 3, 0, true, true)
		var gr_l2_cap := int(RankSystem.compute_rank_summary(ps_g_rk)["tier"])
		ps_g_rk.record_ghost_certified("gr|x4", "4", "xingpai_pro", 3, 1, false, false)
		var gr_l3 := int(RankSystem.compute_rank_summary(ps_g_rk)["tier"])
		ps_g_rk.record_ghost_certified("gr|j5", "5", "joy_fast", 3, 1, false, false)
		var gr_l4 := int(RankSystem.compute_rank_summary(ps_g_rk)["tier"])
		ps_g_rk.record_ghost_certified("gr|v6", "6", "vintage_nap", 3, 2, false, true)
		var gr_l5 := int(RankSystem.compute_rank_summary(ps_g_rk)["tier"])
		ps_g_rk.record_ghost_certified("gr|g8", "8", "xingpai_pro", 3, 1, false, false)
		ps_g_rk.record_ghost_certified("gr|g10", "10", "joy_fast", 3, 2, false, false)
		var gr_titles: Array = RankSystem.compute_rank_summary(ps_g_rk).get("unlocked_titles", [])
		var gr_honors_ok := (gr_titles.has("幽灵终结者") and gr_titles.has("十球清台大师"))
		ps_g_rk.clear_all(true)
		_assert_true(
			gr_l2_cap == 2 and gr_l3 == 3 and gr_l4 == 4 and gr_l5 == 5 and gr_honors_ok,
			"32d RankSystem Ghost alt ladder & honors (tiers=%d/%d/%d/%d, honors=%s)" % [
				gr_l2_cap, gr_l3, gr_l4, gr_l5, str(gr_honors_ok)
			]
		)

		# ------------------------------------------------------------------
		# 33. v1.3b-2 Best-Shot Zero-Pollution Replay, Weakness Drills,
		#     LAN v3 Title Compat & Compliance Audit
		# ------------------------------------------------------------------
		print("--- Section 33: v1.3b-2 Best-Shot Replay, Weakness Drills, LAN Title & Audit ---")

		# 33a. Cross-table Best-Shot standalone replay (zero pollution + LAN guard + invalid rejections).
		var s33_orig_store: ProgressStore = _pending_root.progress_store
		var s33_iso_store := ProgressStore.new("user://test_v13b2_s33_progress.json")
		s33_iso_store.clear_all(true)
		_pending_root.progress_store = s33_iso_store

		v13_gfx.apply_preset("ultra")
		var joy_prof := MatchPhysicsProfile.build("joy_fast", "carbon_ld", "tip_hard", base_spec_32, base_cfg_32)
		sb.apply_physics_profile(joy_prof)
		var bs_state := {"balls": [
			{"id": 0, "state": "stationary", "pos": [-0.30, s32_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
			{"id": 1, "state": "stationary", "pos": [0.25, s32_r, 0.0], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
		]}
		var bs_shot := {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 3.0, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 3.0}
		var bs_base_cand := {
			"match_id": "m_bs_33", "frame_index": 1, "shot_index": 2,
			"pre_shot_state": bs_state, "executed_shot": bs_shot,
			"physics_profile": joy_prof, "physics_revision": MatchPhysicsProfile.PHYSICS_REVISION,
			"callout_type": "bank", "callout_label": "第1局 · 一库翻袋",
			"score": 300.0, "table_id": "joy_fast", "cue_id": "carbon_ld", "tip_id": "tip_hard",
			"is_legal_pot": true, "pots_count": 1,
		}
		var rej_foul := bs_base_cand.duplicate(true)
		rej_foul["is_foul"] = true
		var rej_sb := bs_base_cand.duplicate(true)
		rej_sb["is_sandbox"] = true
		var rej_rep := bs_base_cand.duplicate(true)
		rej_rep["is_replay"] = true
		var rej_ai := bs_base_cand.duplicate(true)
		rej_ai["is_ai_shot"] = true
		var tracker_t := BestShotTracker.new()
		var bs_reject_ok := (
			not tracker_t.consider_shot(rej_foul)
			and not tracker_t.consider_shot(rej_sb)
			and not tracker_t.consider_shot(rej_rep)
			and not tracker_t.consider_shot(rej_ai)
			and tracker_t.consider_shot(bs_base_cand)
		)

		# Switch active session to vintage_nap Ghost Practice and record baseline before replay.
		_pending_root.start_ghost_run({
			"sub_mode": GhostChallengeMode.GhostSubMode.PRACTICE,
			"ball_count": 4,
			"table_id": "vintage_nap",
			"cue_id": "maple_classic",
			"tip_id": "tip_soft",
		})
		_pending_root.best_shot_tracker.reset()
		var bs_accepted: bool = _pending_root.best_shot_tracker.consider_shot(bs_base_cand)
		var pre_eq: Dictionary = _pending_root.get_active_equipment()
		var pre_prof: Dictionary = sb.get_active_physics_profile()
		var pre_state: Dictionary = _pending_root.current_state.duplicate(true)
		var pre_ghost_snap: Dictionary = _pending_root.get_ghost_snapshot()
		var pre_career: Dictionary = s33_iso_store.get_career_stats()
		var pre_bs_rec: Dictionary = _pending_root.get_best_shot_record()

		var entered_bs: bool = _pending_root.play_best_shot_replay()
		var active_during_bs: bool = _pending_root.is_best_shot_replay_active() and _pending_root.hud.is_best_shot_replay_banner_visible()
		var stopped_bs: bool = _pending_root.stop_best_shot_replay()
		var inactive_after_bs: bool = not _pending_root.is_best_shot_replay_active() and not _pending_root.hud.is_best_shot_replay_banner_visible()

		var post_eq: Dictionary = _pending_root.get_active_equipment()
		var post_prof: Dictionary = sb.get_active_physics_profile()
		var post_ghost_snap: Dictionary = _pending_root.get_ghost_snapshot()
		var post_career: Dictionary = s33_iso_store.get_career_stats()
		var post_bs_rec: Dictionary = _pending_root.get_best_shot_record()
		var zero_poll_ok := (
			str(post_eq.get("table_id", "")) == str(pre_eq.get("table_id", ""))
			and str(post_eq.get("table_id", "")) == "vintage_nap"
			and str(post_prof.get("profile_hash", "")) == str(pre_prof.get("profile_hash", ""))
			and _balls_state_close(_pending_root.current_state, pre_state, 1e-5)
			and int(post_ghost_snap.get("player_frames", -1)) == int(pre_ghost_snap.get("player_frames", -2))
			and int(post_ghost_snap.get("ghost_frames", -1)) == int(pre_ghost_snap.get("ghost_frames", -2))
			and int(post_career.get("total_shots", -1)) == int(pre_career.get("total_shots", -2))
			and str(post_bs_rec.get("match_id", "")) == str(pre_bs_rec.get("match_id", ""))
			and v13_gfx.preset == "ultra"
		)

		# LAN active match guard rejects play_best_shot_replay().
		var saved_app_mode: int = _pending_root.app_mode
		var saved_match_over: bool = _pending_root.match_mode.match_over
		_pending_root.app_mode = _pending_root.AppMode.LAN_PVP
		_pending_root.match_mode.match_over = false
		var lan_guard_ok: bool = not _pending_root.play_best_shot_replay()
		_pending_root.app_mode = saved_app_mode
		_pending_root.match_mode.match_over = saved_match_over

		_assert_true(
			bs_reject_ok and bs_accepted and entered_bs and active_during_bs and stopped_bs and inactive_after_bs and zero_poll_ok and lan_guard_ok,
			"33a Best-Shot cross-table replay zero pollution & LAN guard (rej=%s, play=%s/%s, stop=%s/%s, zp=%s, lan=%s)" % [
				str(bs_reject_ok), str(entered_bs), str(active_during_bs),
				str(stopped_bs), str(inactive_after_bs), str(zero_poll_ok), str(lan_guard_ok)
			]
		)

		# 33b. WeaknessDrillCatalog (7 archetypes x 2 tables), start_weakness_drill & 3-tab ProfileModal.
		var drills_valid_ok := true
		var drill_fail_notes: Array[String] = []
		for tid_d in ["xingpai_pro", "vintage_nap"]:
			var d_prof := MatchPhysicsProfile.build(tid_d, EquipmentCatalog.DEFAULT_CUE_ID, EquipmentCatalog.DEFAULT_TIP_ID, base_spec_32, base_cfg_32)
			sb.apply_physics_profile(d_prof)
			var d_geom := sb.get_table_geometry()
			for aid in WeaknessDrillCatalog.ARCHETYPE_ORDER:
				var dr := WeaknessDrillCatalog.build_drill_state(aid, d_geom)
				var dr_state := {"balls": dr.get("balls", [])}
				for b_v in (dr.get("balls", []) as Array):
					var bd := b_v as Dictionary
					var bp: Array = bd.get("pos", [0.0, s32_r, 0.0])
					if not sb.is_valid_ball_placement(dr_state, int(bd.get("id", -1)), float(bp[0]), float(bp[2])):
						drills_valid_ok = false
						if drill_fail_notes.size() < 4:
							drill_fail_notes.append("%s:%s:b%d" % [tid_d, aid, int(bd.get("id", -1))])
		sb.apply_physics_profile(MatchPhysicsProfile.build_standard(base_spec_32, base_cfg_32))

		var expected_thin := WeaknessDrillCatalog.build_drill_state("thin_cut", sb.get_table_geometry())
		var drill_launched: bool = _pending_root.start_weakness_drill("thin_cut")
		var drill_state_ok: bool = (
			drill_launched
			and _pending_root.app_mode == _pending_root.AppMode.FREE_PLAY
			and absf(_pending_root.aim_yaw - float(expected_thin.get("recommended_aim_yaw", 0.0))) < 1e-4
			and _balls_state_close(_pending_root.current_state, {"balls": expected_thin.get("balls", [])}, 1e-4)
		)

		# ProfileModal 3-tab switch with empty and non-empty weakness_items.
		var pm: ProfileModal = _pending_root.profile_modal
		var pm_ok := (pm != null)
		if pm != null:
			_pending_root.open_profile_modal(0)
			for tab_i in [0, 1, 2]:
				pm.select_tab(tab_i)
			pm_ok = pm_ok and pm.is_open()
			s33_iso_store.record_miss_archetype("thin_cut")
			s33_iso_store.record_miss_archetype("thin_cut")
			s33_iso_store.record_miss_archetype("bank_shot")
			_pending_root.open_profile_modal(2)
			for tab_j in [2, 1, 0, 2]:
				pm.select_tab(tab_j)
			pm_ok = pm_ok and pm.is_open()
			pm.close_modal()
		_pending_root.enter_main_menu(false)
		_pending_root.progress_store = s33_orig_store
		s33_iso_store.clear_all(true)

		_assert_true(
			drills_valid_ok and drill_state_ok and pm_ok,
			"33b WeaknessDrillCatalog 7x2 valid, start_weakness_drill & 3-tab ProfileModal (valid=%s, launch=%s, pm=%s, notes=%s)" % [
				str(drills_valid_ok), str(drill_state_ok), str(pm_ok), ";".join(drill_fail_notes)
			]
		)

		# 33c. LAN v3 player_title backward compatibility.
		var hello_with_title := LanProtocol.make_hello("玩家A", "炸清猎手")
		var hello_legacy := hello_with_title.duplicate(true)
		hello_legacy.erase("player_title")
		var badge_with := LanLobbyModal.format_player_badge("玩家A", "炸清猎手")
		var badge_no := LanLobbyModal.format_player_badge("玩家A", "")
		var lan_title_ok := (
			LanProtocol.RULES_SCHEMA_VERSION == 4
			and LanProtocol.PHYSICS_REVISION == "c8b-phys-2"
			and str(hello_with_title.get("player_title", "")) == "炸清猎手"
			and LanProtocol.sanitize_player_title(hello_legacy.get("player_title", "")) == ""
			and badge_with == "玩家A · 「炸清猎手」"
			and badge_no == "玩家A"
		)
		_assert_true(
			lan_title_ok,
			"33c LAN v3 player_title handshake & legacy compatibility verified (badge='%s' / '%s')" % [badge_with, badge_no]
		)

		# 33d. Full v1.3b-2 Zero-Tofu / Zero-Emoji compliance & GPUParticles3D == 0.
		var b2_strings: Array[String] = []
		b2_strings.append_array(GhostSelectModal.get_all_static_ui_strings())
		b2_strings.append_array(WeaknessDrillCatalog.get_all_ui_strings())
		b2_strings.append_array(ProfileModal.get_all_static_ui_strings())
		b2_strings.append_array(PreMatchModal.get_all_static_ui_strings())
		b2_strings.append_array(MenuController.get_all_static_ui_strings())
		var b2_missing := 0
		var b2_emojis := 0
		var b2_samples: Array[String] = []
		for s2 in b2_strings:
			for mc2 in UiFont.find_missing_chars(s2):
				b2_missing += 1
				if b2_samples.size() < 6:
					b2_samples.append(str(mc2))
			b2_emojis += _count_disallowed_emojis(s2)

		var b2_file_missing := 0
		var b2_files := [
			"res://scripts/presentation/ghost_select_modal.gd",
			"res://scripts/rules/weakness_drill_catalog.gd",
			"res://scripts/presentation/profile_modal.gd",
			"res://scripts/presentation/pre_match_modal.gd",
			"res://scripts/presentation/menu_controller.gd",
			"res://scripts/presentation/hud_controller.gd",
			"res://scripts/rules/ghost_challenge_mode.gd",
		]
		for fp2 in b2_files:
			var ftxt2 := FileAccess.get_file_as_string(fp2)
			for mc3 in UiFont.find_missing_chars(ftxt2):
				b2_file_missing += 1
				if b2_samples.size() < 8:
					b2_samples.append(str(mc3))

		var s33_gpu_count := 0
		var s33_stack: Array[Node] = [_pending_root]
		while not s33_stack.is_empty():
			var n33: Node = s33_stack.pop_back()
			if n33 is GPUParticles3D:
				s33_gpu_count += 1
			for ch33 in n33.get_children():
				s33_stack.append(ch33)

		_assert_true(
			b2_missing == 0 and b2_file_missing == 0 and b2_emojis == 0 and s33_gpu_count == 0,
			"33d v1.3b-2 Compliance audit (ui_miss=%d, file_miss=%d, emojis=%d, gpu_p=%d, samples=%s)" % [
				b2_missing, b2_file_missing, b2_emojis, s33_gpu_count, ",".join(b2_samples)
			]
		)

		# ------------------------------------------------------------------
		# 34. v1.3b-3 LAN v4 Race-to Series, Stale Packet Rejection & Barrier
		# ------------------------------------------------------------------
		print("--- Section 34: v1.3b-3 LAN v4 Race-to Series & Barrier ---")

		# 34a. Schema 4 protocol, capability checks, invalid rules rejection, hash reset & UDP discovery passthrough.
		var s34_proto_ok := (
			LanProtocol.RULES_SCHEMA_VERSION == 4
			and LanProtocol.SUPPORTED_CAPABILITIES.has("race_to_v1")
		)
		var s34_bad_race_ok := true
		for bad_r in [0, 4, 99]:
			var bad_snap := LanProtocol.build_canonical_rules(
				"geometric_pro", true, LanProtocol.PHYSICS_REVISION, 4,
				LanProtocol.SUPPORTED_CAPABILITIES, "xingpai_pro", true, bad_r, true
			)
			if bool(LanProtocol.validate_rules_snapshot(bad_snap)["ok"]):
				s34_bad_race_ok = false
		var bad_alt_snap := LanProtocol.build_canonical_rules(
			"geometric_pro", true, LanProtocol.PHYSICS_REVISION, 4,
			LanProtocol.SUPPORTED_CAPABILITIES, "xingpai_pro", true, 3, true
		)
		bad_alt_snap["alternate_break"] = "yes"
		var s34_bad_alt_ok := not bool(LanProtocol.validate_rules_snapshot(bad_alt_snap)["ok"])
		var valid_r1 := LanProtocol.build_canonical_rules(
			"geometric_pro", true, LanProtocol.PHYSICS_REVISION, 4,
			LanProtocol.SUPPORTED_CAPABILITIES, "xingpai_pro", true, 1, true
		)
		var valid_r3 := LanProtocol.build_canonical_rules(
			"geometric_pro", true, LanProtocol.PHYSICS_REVISION, 4,
			LanProtocol.SUPPORTED_CAPABILITIES, "xingpai_pro", true, 3, true
		)
		var s34_hash_ok := (
			bool(LanProtocol.validate_rules_snapshot(valid_r1)["ok"])
			and bool(LanProtocol.validate_rules_snapshot(valid_r3)["ok"])
			and LanProtocol.compute_profile_hash(valid_r1) != LanProtocol.compute_profile_hash(valid_r3)
		)

		var h34a := LanSession.new()
		var g34a := LanSession.new()
		h34a.set_process(false)
		g34a.set_process(false)
		var hr34a := h34a.host_room("房主34a", "v4协议房", "host", 29855, false, LanProtocol.DEFAULT_DISCOVERY_PORT, "geometric_pro", true, "xingpai_pro", true, 1, true)
		var p34a := int(hr34a.get("port", 0))
		var hello_s3 := LanProtocol.make_hello("旧版客", "", LanProtocol.PHYSICS_REVISION, 3, LanProtocol.SUPPORTED_CAPABILITIES)
		var rej_s3 := _raw_tcp_hello_rejected(h34a, p34a, hello_s3)
		var caps_no_race: Array[String] = ["aim_mode_str_v2", "equipment_v1"]
		var hello_nocap := LanProtocol.make_hello("缺能客", "", LanProtocol.PHYSICS_REVISION, 4, caps_no_race)
		var rej_nocap := _raw_tcp_hello_rejected(h34a, p34a, hello_nocap)

		g34a.join_room("127.0.0.1", p34a, "新版客")
		for _i34a in range(60):
			h34a.poll(0.02)
			g34a.poll(0.02)
			if h34a.state == LanSession.State.LOBBY_CONNECTED and h34a.peer_rules_confirmed:
				break
			OS.delay_msec(10)
		var confirmed_before := h34a.peer_rules_confirmed
		var hash_before := h34a.profile_hash
		var changed_r3 := h34a.set_lobby_rules("host", "geometric_pro", true, "xingpai_pro", true, 3, true)
		var reset_ok := (not h34a.peer_rules_confirmed) and (h34a.profile_hash != hash_before)
		var blocked_start := not h34a.send_match_start(0, _mk_rack_state([]), 1)
		for _i34a2 in range(60):
			h34a.poll(0.02)
			g34a.poll(0.02)
			if h34a.peer_rules_confirmed and g34a.race_to == 3:
				break
			OS.delay_msec(10)
		var reack_start_ok := h34a.peer_rules_confirmed and g34a.race_to == 3 and h34a.send_match_start(0, _mk_rack_state([]), 1)
		h34a.leave_room(false)
		g34a.leave_room(false)
		h34a.free()
		g34a.free()

		var disc34_port := 29857
		var disc34_b := LanDiscovery.new()
		var disc34_a := LanDiscovery.new()
		disc34_b.start_browsing(disc34_port)
		disc34_a.start_advertising({
			"room_id": "s34_race3_room",
			"room_name": "抢3测试房",
			"host_name": "房主34",
			"port": 29858,
			"state": "waiting",
			"players": 1,
			"aim_assist_mode": "geometric_pro",
			"allow_top_down": true,
			"table_model_id": "xingpai_pro",
			"allow_custom_cue": true,
			"race_to": 3,
			"alternate_break": false,
		}, disc34_port, ["127.0.0.1"])
		var disc34_found := {}
		for _d34 in range(40):
			disc34_b.poll(0.02)
			disc34_a.poll(0.02)
			for r34 in disc34_b.get_discovered_rooms():
				if str(r34.get("room_id", "")) == "s34_race3_room":
					disc34_found = r34
					break
			if not disc34_found.is_empty():
				break
			OS.delay_msec(10)
		var disc34_ok := (
			not disc34_found.is_empty()
			and int(disc34_found.get("race_to", -1)) == 3
			and bool(disc34_found.get("alternate_break", true)) == false
		)
		disc34_a.stop_advertising()
		disc34_b.stop_browsing()
		disc34_a.free()
		disc34_b.free()

		_assert_true(
			s34_proto_ok and s34_bad_race_ok and s34_bad_alt_ok and s34_hash_ok and rej_s3 and rej_nocap
			and confirmed_before and changed_r3 and reset_ok and blocked_start and reack_start_ok and disc34_ok,
			"34a LAN v4 schema/rules/handshake/discovery (proto=%s, bad_r=%s, bad_alt=%s, hash=%s, rej_s3=%s, rej_cap=%s, reset=%s, blk=%s, reack=%s, disc=%s)" % [
				str(s34_proto_ok), str(s34_bad_race_ok), str(s34_bad_alt_ok), str(s34_hash_ok),
				str(rej_s3), str(rej_nocap), str(reset_ok), str(blocked_start), str(reack_start_ok), str(disc34_ok)
			]
		)

		# 34b. 3-level identity stale/duplicate packet rejection & idempotent frame_ready barrier.
		var h34b := LanSession.new()
		var g34b := LanSession.new()
		h34b.set_process(false)
		g34b.set_process(false)
		var hr34b := h34b.host_room("房主34b", "迟到包房", "host", 29860, false, LanProtocol.DEFAULT_DISCOVERY_PORT, "geometric_pro", true, "xingpai_pro", true, 2, true)
		var p34b := int(hr34b.get("port", 0))
		g34b.join_room("127.0.0.1", p34b, "挑战34b")
		for _i34b in range(60):
			h34b.poll(0.02)
			g34b.poll(0.02)
			if h34b.peer_rules_confirmed:
				break
			OS.delay_msec(10)
		h34b.send_match_start(0, _mk_rack_state([]), 1)
		for _i34b2 in range(60):
			h34b.poll(0.02)
			g34b.poll(0.02)
			if g34b.state == LanSession.State.IN_MATCH:
				break
			OS.delay_msec(10)

		var spy := {
			"aim": 0, "bih": 0, "shot_req": 0, "shot_com": 0,
			"g_fready": 0, "h_fready": 0, "fnext": 0,
		}
		g34b.remote_aim_received.connect(func(_d: Dictionary) -> void: spy["aim"] = int(spy["aim"]) + 1)
		g34b.bih_committed.connect(func(_d: Dictionary) -> void: spy["bih"] = int(spy["bih"]) + 1)
		g34b.shot_committed.connect(func(_d: Dictionary) -> void: spy["shot_com"] = int(spy["shot_com"]) + 1)
		g34b.frame_next_received.connect(func(_d: Dictionary) -> void: spy["fnext"] = int(spy["fnext"]) + 1)
		g34b.frame_ready_state_changed.connect(func(_fi: int, _lr: bool, _pr: bool) -> void: spy["g_fready"] = int(spy["g_fready"]) + 1)
		h34b.shot_requested.connect(func(_si: Dictionary, _ti: int) -> void: spy["shot_req"] = int(spy["shot_req"]) + 1)
		h34b.frame_ready_state_changed.connect(func(_fi: int, _lr: bool, _pr: bool) -> void: spy["h_fready"] = int(spy["h_fready"]) + 1)

		var g_stale0 := g34b.stale_packets_rejected
		var h_stale0 := h34b.stale_packets_rejected
		# Guest stale injections (6 packets)
		g34b._handle_frame("shot_commit", {"match_id": "WRONG_MID", "frame_index": 1, "shot_index": 1, "physics_revision": g34b.physics_revision, "profile_hash": g34b.profile_hash})
		g34b._handle_frame("shot_commit", {"match_id": g34b.match_id, "frame_index": 2, "shot_index": 1, "physics_revision": g34b.physics_revision, "profile_hash": g34b.profile_hash})
		g34b._handle_frame("shot_commit", {"match_id": g34b.match_id, "frame_index": 1, "shot_index": 0, "physics_revision": g34b.physics_revision, "profile_hash": g34b.profile_hash})
		g34b._handle_frame("aim_sync", {"match_id": g34b.match_id, "frame_index": 0, "shot_index": 0, "yaw": 0.5})
		g34b._handle_frame("bih_commit", {"match_id": g34b.match_id, "frame_index": 99, "shot_index": 0, "pos": [0.0, 0.0285, 0.0]})
		g34b._handle_frame("frame_next", {"match_id": g34b.match_id, "frame_index": 3, "breaker_side": 1, "physics_revision": g34b.physics_revision, "profile_hash": g34b.profile_hash})
		# Host stale injections (3 packets)
		h34b._handle_frame("shot_request", {"match_id": h34b.match_id, "frame_index": 1, "shot_index": 5, "physics_revision": h34b.physics_revision, "profile_hash": h34b.profile_hash, "shot_input": {}})
		h34b._handle_frame("shot_request", {"match_id": h34b.match_id, "frame_index": 2, "shot_index": 0, "physics_revision": h34b.physics_revision, "profile_hash": h34b.profile_hash, "shot_input": {}})
		h34b._handle_frame("shot_request", {"match_id": "BAD_MID", "frame_index": 1, "shot_index": 0, "physics_revision": h34b.physics_revision, "profile_hash": h34b.profile_hash, "shot_input": {}})

		var g_delta := g34b.stale_packets_rejected - g_stale0
		var h_delta := h34b.stale_packets_rejected - h_stale0
		var no_spurious_cb := (
			int(spy["aim"]) == 0 and int(spy["bih"]) == 0
			and int(spy["shot_req"]) == 0 and int(spy["shot_com"]) == 0 and int(spy["fnext"]) == 0
		)
		# Duplicate frame_ready idempotency
		var gr1 := g34b.send_frame_ready(1)
		var gr2 := g34b.send_frame_ready(1)
		for _fr34 in range(30):
			g34b.poll(0.02)
			h34b.poll(0.02)
			if h34b.peer_frame_ready:
				break
			OS.delay_msec(10)
		var hr1 := h34b.send_frame_ready(1)
		var hr2 := h34b.send_frame_ready(1)
		var s34_idemp_ok := (
			gr1 and gr2 and hr1 and hr2
			and int(spy["g_fready"]) == 1
			and int(spy["h_fready"]) == 2 # 1 for peer_ready + 1 for local_ready
			and h34b.are_both_frame_ready()
		)
		h34b.leave_room(false)
		g34b.leave_room(false)
		h34b.free()
		g34b.free()
		_assert_true(
			g_delta == 6 and h_delta == 3 and no_spurious_cb and s34_idemp_ok,
			"34b Stale packet rejection & idempotent barrier (g_rej=%d, h_rej=%d, no_cb=%s, idemp=%s, gf=%d, hf=%d)" % [
				g_delta, h_delta, str(no_spurious_cb), str(s34_idemp_ok), int(spy["g_fready"]), int(spy["h_fready"])
			]
		)

		# Instantiate dual Main nodes for Section 34c & 34d (executed at _frames == 8).
		if _lan_scene == null:
			_lan_scene = load("res://scenes/main.tscn")
		if _lan_scene != null:
			_s34_host_store = ProgressStore.new("user://test_s34_host_progress.json")
			_s34_host_store.clear_all(true)
			_s34_guest_store = ProgressStore.new("user://test_s34_guest_progress.json")
			_s34_guest_store.clear_all(true)
			_s34_host_gfx = GraphicsSettings.new("user://test_s34_host_gfx.json")
			_s34_host_gfx.delete_file()
			_s34_guest_gfx = GraphicsSettings.new("user://test_s34_guest_gfx.json")
			_s34_guest_gfx.delete_file()

			_s34_host_main = _lan_scene.instantiate()
			_s34_host_main.name = "TestS34HostMain"
			_s34_guest_main = _lan_scene.instantiate()
			_s34_guest_main.name = "TestS34GuestMain"
			root.add_child(_s34_host_main)
			root.add_child(_s34_guest_main)
			_s34_host_main.progress_store = _s34_host_store
			_s34_host_main.graphics_settings = _s34_host_gfx
			_s34_guest_main.progress_store = _s34_guest_store
			_s34_guest_main.graphics_settings = _s34_guest_gfx
		return false

	elif _frames == 8:
		# 34c. Dual real main.tscn Race-to-2 full flow with asymmetric ready barriers & breaker alternation.
		var hm34: Node = _s34_host_main
		var gm34: Node = _s34_guest_main
		var strict_locked_ok := false
		var abort_clean_ok := false
		var prefs_restored_ok := false
		_assert_true(hm34 != null and gm34 != null, "34c dual Main instances instantiated cleanly")
		if hm34 != null and gm34 != null:
			var hs34: LanSession = hm34.lan_session
			var gs34: LanSession = gm34.lan_session
			var res34 := hs34.host_room(
				"房主34", "抢2联机房", "host", 29864, false,
				LanProtocol.DEFAULT_DISCOVERY_PORT, "geometric_pro", true, "xingpai_pro", true, 2, true
			)
			var port34 := int(res34.get("port", 0))
			gs34.join_room("127.0.0.1", port34, "客队34")
			for _i34c0 in range(60):
				hs34.poll(0.02)
				gs34.poll(0.02)
				if hs34.state == LanSession.State.LOBBY_CONNECTED and hs34.peer_rules_confirmed:
					break
				OS.delay_msec(10)
			hm34._on_lan_start_match_requested()
			for _i34c1 in range(60):
				hs34.poll(0.02)
				gs34.poll(0.02)
				if gm34.app_mode == gm34.AppMode.LAN_PVP:
					break
				OS.delay_msec(10)

			var g34_geom: Dictionary = hm34.sim_bridge.get_table_geometry()
			var r34: float = hm34.sim_bridge.get_ball_radius()
			var p34_list: Array = g34_geom.get("pockets", [])
			var px := 1.270
			var pz := 0.635
			for pv in p34_list:
				if pv is Dictionary:
					var pd := pv as Dictionary
					if float(pd.get("x", 0.0)) > 1.0 and float(pd.get("z", 0.0)) > 0.4:
						px = float(pd.get("x", px))
						pz = float(pd.get("z", pz))
						break
			var dir_pk := Vector3(1.0, 0.0, 1.0).normalized()
			var yaw_pk := atan2(dir_pk.z, dir_pk.x)
			var b8_pos := Vector3(px, r34, pz) - dir_pk * 0.14
			var cb_pos := Vector3(px, r34, pz) - dir_pk * 0.30

			# Helper to place both real Main nodes in identical legal 8-ball finish state.
			var setup_8ball_finish := func(turn_side: int) -> void:
				var st_fin := _mk_rack_state([1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15])
				var bs_arr: Array = st_fin.get("balls", [])
				for bi in range(bs_arr.size()):
					var bd: Dictionary = bs_arr[bi]
					var bid := int(bd.get("id", -1))
					if bid == 0:
						bd["pos"] = [cb_pos.x, r34, cb_pos.z]
						bd["state"] = "stationary"
					elif bid == 8:
						bd["pos"] = [b8_pos.x, r34, b8_pos.z]
						bd["state"] = "stationary"
					bs_arr[bi] = bd
				st_fin["balls"] = bs_arr
				for nd in [hm34, gm34]:
					nd.current_state = st_fin.duplicate(true)
					nd.match_mode.current_state = st_fin.duplicate(true)
					nd.match_mode.is_break_shot = false
					nd.match_mode.table_open = false
					nd.match_mode.player_group = MatchMode.Group.SOLIDS
					nd.match_mode.ai_group = MatchMode.Group.STRIPES
					nd.match_mode.current_turn = turn_side
					nd.match_mode.ball_in_hand_required = false
					nd.ball_manager.apply_state(nd.current_state, false)

			# Frame 1: Host breaks & wins (1:0). Case A: Guest ready first while Host still SIMULATING.
			setup_8ball_finish.call(0)
			hm34.aim_yaw = yaw_pk
			hm34.trigger_shot(3.2)
			for _f1w in range(80):
				hs34.poll(0.02)
				gs34.poll(0.02)
				if hm34.phase == hm34.PlayPhase.SIMULATING and gm34.phase == gm34.PlayPhase.SIMULATING:
					break
				OS.delay_msec(10)
			var host_sim_blocked: bool = (hm34.phase == hm34.PlayPhase.SIMULATING) and (not bool(hm34.request_lan_frame_ready()))
			gm34.replay_ctrl.stop()
			gm34._on_playback_finished(false)
			gm34._finish_settling()
			var g_ready_f1: bool = bool(gm34.request_lan_frame_ready())
			for _f1r in range(40):
				gs34.poll(0.02)
				hs34.poll(0.02)
				if hs34.peer_frame_ready:
					break
				OS.delay_msec(10)
			var no_early_f1: bool = (
				hm34.match_mode.frame_index == 1
				and gm34.match_mode.frame_index == 1
				and bool(gm34.get_lan_series_state()["local_ready"])
			)
			hm34.replay_ctrl.stop()
			hm34._on_playback_finished(false)
			hm34._finish_settling()
			var h_sees_peer_f1 := bool(hm34.get_lan_series_state()["peer_ready"])
			var h_ready_f1: bool = bool(hm34.request_lan_frame_ready())
			for _f1n in range(60):
				hs34.poll(0.02)
				gs34.poll(0.02)
				if hm34.match_mode.frame_index == 2 and gm34.match_mode.frame_index == 2:
					break
				OS.delay_msec(10)
			var case_a_ok: bool = (
				host_sim_blocked and g_ready_f1 and no_early_f1 and h_sees_peer_f1 and h_ready_f1
				and hm34.match_mode.frame_index == 2 and gm34.match_mode.frame_index == 2
				and hm34.match_mode.breaker_side == 1 and gm34.match_mode.breaker_side == 1
				and gm34.phase == gm34.PlayPhase.AIMING and hm34.phase == hm34.PlayPhase.REMOTE_WAIT
				and hm34.match_mode.player_frames == 1 and gm34.match_mode.player_frames == 1
			)

			# Frame 2: Guest breaks & wins (1:1). Case B: Host ready first, Guest ready second.
			setup_8ball_finish.call(1)
			gm34.aim_yaw = yaw_pk
			gm34.trigger_shot(3.2)
			for _f2w in range(80):
				gs34.poll(0.02)
				hs34.poll(0.02)
				if hm34.phase == hm34.PlayPhase.SIMULATING and gm34.phase == gm34.PlayPhase.SIMULATING:
					break
				OS.delay_msec(10)
			hm34.replay_ctrl.stop()
			hm34._on_playback_finished(false)
			hm34._finish_settling()
			var h_ready_f2: bool = bool(hm34.request_lan_frame_ready())
			for _f2r in range(40):
				hs34.poll(0.02)
				gs34.poll(0.02)
				if gs34.peer_frame_ready:
					break
				OS.delay_msec(10)
			var no_early_f2: bool = (
				hm34.match_mode.frame_index == 2
				and gm34.match_mode.frame_index == 2
				and bool(hm34.get_lan_series_state()["local_ready"])
			)
			gm34.replay_ctrl.stop()
			gm34._on_playback_finished(false)
			gm34._finish_settling()
			var g_sees_peer_f2 := bool(gm34.get_lan_series_state()["peer_ready"])
			var g_ready_f2: bool = bool(gm34.request_lan_frame_ready())
			for _f2n in range(60):
				gs34.poll(0.02)
				hs34.poll(0.02)
				if hm34.match_mode.frame_index == 3 and gm34.match_mode.frame_index == 3:
					break
				OS.delay_msec(10)
			var case_b_ok: bool = (
				h_ready_f2 and no_early_f2 and g_sees_peer_f2 and g_ready_f2
				and hm34.match_mode.frame_index == 3 and gm34.match_mode.frame_index == 3
				and hm34.match_mode.breaker_side == 0 and gm34.match_mode.breaker_side == 0
				and hm34.phase == hm34.PlayPhase.AIMING and gm34.phase == gm34.PlayPhase.REMOTE_WAIT
				and hm34.match_mode.player_frames == 1 and hm34.match_mode.ai_frames == 1
				and gm34.match_mode.player_frames == 1 and gm34.match_mode.ai_frames == 1
			)

			# Frame 3: Host breaks & wins -> 2:1 MATCH_RESULT, best-shot replay blocked in active LAN.
			setup_8ball_finish.call(0)
			hm34.aim_yaw = yaw_pk
			hm34.trigger_shot(3.2)
			for _f3w in range(80):
				hs34.poll(0.02)
				gs34.poll(0.02)
				if hm34.phase == hm34.PlayPhase.SIMULATING and gm34.phase == gm34.PlayPhase.SIMULATING:
					break
				OS.delay_msec(10)
			hm34.replay_ctrl.stop()
			gm34.replay_ctrl.stop()
			hm34._on_playback_finished(false)
			gm34._on_playback_finished(false)
			hm34._finish_settling()
			gm34._finish_settling()

			var sample_bs := {
				"match_id": hs34.match_id,
				"frame_index": 3,
				"shot_index": 1,
				"physics_revision": LanProtocol.PHYSICS_REVISION,
				"callout_type": "bank_shot",
				"callout_label": "翻袋",
				"table_id": "xingpai_pro",
				"cue_id": "maple_classic",
				"tip_id": "tip_medium",
				"pre_shot_state": _mk_rack_state([]),
				"executed_shot": {"cue_ball_id": 0, "aim_yaw": 0.0, "speed": 3.0, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 3.0},
				"physics_profile": hm34.sim_bridge.get_active_physics_profile(),
				"score": 100.0,
				"is_legal_pot": true,
				"pots_count": 1,
			}
			hm34.best_shot_tracker.consider_shot(sample_bs)
			gm34.best_shot_tracker.consider_shot(sample_bs)
			var bs_blocked: bool = (
				bool(hm34.best_shot_tracker.has_record())
				and bool(gm34.best_shot_tracker.has_record())
				and not bool(hm34.play_best_shot_replay())
				and not bool(gm34.play_best_shot_replay())
			)
			var final_match_ok: bool = (
				hm34.match_mode.stage == SeriesState.MatchStage.MATCH_RESULT
				and gm34.match_mode.stage == SeriesState.MatchStage.MATCH_RESULT
				and hm34.match_mode.player_frames == 2 and hm34.match_mode.ai_frames == 1
				and gm34.match_mode.player_frames == 2 and gm34.match_mode.ai_frames == 1
				and hm34.match_mode.winner_side == 0 and gm34.match_mode.winner_side == 0
				and bs_blocked
			)
			_assert_true(
				case_a_ok and case_b_ok and final_match_ok,
				"34c Dual Main race-to-2 flow & asymmetric barriers (case_a=%s, case_b=%s, final=%s, bs_blk=%s, h=%d:%d, g=%d:%d)" % [
					str(case_a_ok), str(case_b_ok), str(final_match_ok), str(bs_blocked),
					hm34.match_mode.player_frames, hm34.match_mode.ai_frames,
					gm34.match_mode.player_frames, gm34.match_mode.ai_frames
				]
			)

			# 34d. Mid-match disconnect ABORTED cleanup, personal prefs restoration & compliance audit.
			hm34._leave_lan_if_active(false)
			gm34._leave_lan_if_active(false)
			hm34.graphics_settings.apply_preset("ultra")
			hm34.enter_main_menu()
			gm34.enter_main_menu()
			hm34.aim_assist.set_mode_id("physics_lab")
			hm34._apply_equipment_internal("club_casual", "carbon_ld", "tip_hard", false)
			hm34.camera_rig.post_shot_policy = CameraRig.PostShotPolicy.TOP_DOWN
			hm34.camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)

			var strict_res := hs34.host_room(
				"房主34", "严苛抢3房", "host", 29866, false,
				LanProtocol.DEFAULT_DISCOVERY_PORT, "sight_line", false, "vintage_nap", false, 3, true
			)
			var strict_port := int(strict_res.get("port", 0))
			gs34.join_room("127.0.0.1", strict_port, "客队34")
			for _i34d0 in range(60):
				hs34.poll(0.02)
				gs34.poll(0.02)
				if hs34.peer_rules_confirmed:
					break
				OS.delay_msec(10)
			hm34._on_lan_start_match_requested()
			for _i34d1 in range(60):
				hs34.poll(0.02)
				gs34.poll(0.02)
				if gm34.app_mode == gm34.AppMode.LAN_PVP:
					break
				OS.delay_msec(10)
			strict_locked_ok = (
				hm34.aim_assist.get_mode_id() == "sight_line"
				and hm34._active_table_id == "vintage_nap"
				and hm34._active_cue_id == EquipmentCatalog.DEFAULT_CUE_ID
				and hm34._active_tip_id == EquipmentCatalog.DEFAULT_TIP_ID
				and hm34.camera_rig.mode != CameraRig.Mode.TOP_DOWN
				and hm34.match_mode.race_to == 3
			)
			gs34.leave_room(true)
			for _i34d2 in range(60):
				hs34.poll(0.02)
				if hm34.app_mode != hm34.AppMode.LAN_PVP:
					break
				OS.delay_msec(10)
			abort_clean_ok = (
				hm34.match_mode.stage == SeriesState.MatchStage.ABORTED
				and hm34.lan_session.state == LanSession.State.IDLE
				and hm34.phase != hm34.PlayPhase.REMOTE_WAIT
				and not hm34.mobile_ctrl.is_ai_turn_locked()
			)
			prefs_restored_ok = (
				hm34.aim_assist.get_mode_id() == "physics_lab"
				and hm34._active_table_id == "club_casual"
				and hm34._active_cue_id == "carbon_ld"
				and hm34._active_tip_id == "tip_hard"
				and hm34.camera_rig.mode == CameraRig.Mode.TOP_DOWN
				and hm34.camera_rig.post_shot_policy == CameraRig.PostShotPolicy.TOP_DOWN
				and hm34.graphics_settings.preset == "ultra"
			)

			hm34._leave_lan_if_active(false)
			gm34._leave_lan_if_active(false)
			hm34.queue_free()
			gm34.queue_free()
			_s34_host_main = null
			_s34_guest_main = null
		if _s34_host_store != null:
			_s34_host_store.clear_all(true)
		if _s34_guest_store != null:
			_s34_guest_store.clear_all(true)
		if _s34_host_gfx != null:
			_s34_host_gfx.delete_file()
		if _s34_guest_gfx != null:
			_s34_guest_gfx.delete_file()

		var s34_strings: Array[String] = []
		s34_strings.append_array(LanLobbyModal.get_all_static_ui_strings())
		s34_strings.append_array(MenuController.get_all_static_ui_strings())
		var s34_missing := 0
		var s34_emojis := 0
		var s34_samples: Array[String] = []
		for s34_t in s34_strings:
			for mc34 in UiFont.find_missing_chars(s34_t):
				s34_missing += 1
				if s34_samples.size() < 6:
					s34_samples.append(str(mc34))
			s34_emojis += _count_disallowed_emojis(s34_t)
		for s34_fp in [
			"res://scripts/presentation/lan_lobby_modal.gd",
			"res://scripts/presentation/menu_controller.gd",
			"res://scripts/presentation/hud_controller.gd",
		]:
			var s34_src := FileAccess.get_file_as_string(s34_fp)
			for mc34f in UiFont.find_missing_chars(s34_src):
				s34_missing += 1
				if s34_samples.size() < 6:
					s34_samples.append(str(mc34f))
			if s34_fp.ends_with("lan_lobby_modal.gd"):
				s34_emojis += _count_disallowed_emojis(s34_src)
			else:
				for ln34 in s34_src.split("\n"):
					if (
						ln34.contains("局域网") or ln34.contains("联机")
						or ln34.contains("PVP") or ln34.contains("pvp")
						or ln34.contains("抢") or ln34.contains("准备进入第")
						or ln34.contains("对手已就绪") or ln34.contains("等待对手")
						or ln34.contains("再来一局") or ln34.contains("离开房间")
						or ln34.contains("frame_ready") or ln34.contains("frame_result")
						or ln34.contains("series")
					):
						s34_emojis += _count_disallowed_emojis(ln34)
		var s34_gpu := 0
		var s34_stack: Array[Node] = [_pending_root]
		while not s34_stack.is_empty():
			var n34: Node = s34_stack.pop_back()
			if n34 is GPUParticles3D:
				s34_gpu += 1
			for ch34 in n34.get_children():
				s34_stack.append(ch34)

		_assert_true(
			strict_locked_ok and abort_clean_ok and prefs_restored_ok
			and s34_missing == 0 and s34_emojis == 0 and s34_gpu == 0,
			"34d Strict disconnect ABORTED, prefs restore & compliance (lock=%s, abort=%s, restore=%s, miss=%d, emojis=%d, gpu_p=%d, samples=%s)" % [
				str(strict_locked_ok), str(abort_clean_ok), str(prefs_restored_ok),
				s34_missing, s34_emojis, s34_gpu, ",".join(s34_samples)
			]
		)

		return false

	elif _frames == 9:
		# ------------------------------------------------------------------
		# 35. v1.3d Realistic Straight-Pull, Continuous-Grip Miscue & 7th Honor
		# ------------------------------------------------------------------
		print("--- Section 35: v1.3d Realistic Stroke, Miscue & Thumb Arc ---")
		var sb35: SimBridge = _pending_root.sim_bridge
		var orig_gset35: GraphicsSettings = _pending_root.graphics_settings
		var orig_store35: ProgressStore = _pending_root.progress_store

		# 35a. StrokeCalibrator calibration, mirror, cancel reset, lift-off trim & P95 bounds.
		var cal := StrokeCalibrator.new()
		cal.begin_stroke(Vector2(100, 100), 200.0, true)
		cal.record_sample(Vector2(145, 220), 20, false)
		cal.record_sample(Vector2(150, 280), 40, false)
		var classic_res := cal.finish_stroke(4.5, false)
		var classic_ok := (
			float(classic_res.get("yaw_error_rad", 1.0)) == 0.0
			and float(classic_res.get("yaw_error_deg", 1.0)) == 0.0
			and not classic_res.has("tip_x_error")
		)

		# 3-pull natural thumb arc calibration: lat(s) = 0.14 * s^2
		cal.start_calibration()
		var cal_ok := true
		var last_cal_res := {}
		for _t in range(3):
			var pull_pts: Array = []
			for si in range(11):
				var s_frac := float(si) / 10.0
				pull_pts.append({"s": s_frac, "lat": 0.14 * s_frac * s_frac, "t": si * 18})
			last_cal_res = cal.record_calibration_pull(pull_pts, 180.0)
			if not bool(last_cal_res.get("ok", false)):
				cal_ok = false
		cal_ok = cal_ok and bool(last_cal_res.get("completed", false)) and cal.calibrated

		# Replaying the exact learned arc produces 0.0 deg residual yaw and no tip_x_error.
		cal.begin_stroke(Vector2(0, 0), 200.0, true)
		for si in range(11):
			var s_frac := float(si) / 10.0
			var px := 200.0 * (0.14 * s_frac * s_frac)
			var py := 200.0 * s_frac
			cal.record_sample(Vector2(px, py), si * 16, false)
		var same_arc_res := cal.finish_stroke(3.5, true)
		var same_arc_ok := (
			absf(float(same_arc_res.get("yaw_error_deg", 99.0))) == 0.0
			and absf(float(same_arc_res.get("residual_norm", 99.0))) < 0.01
			and not same_arc_res.has("tip_x_error")
		)

		# Left-hand mirror exact negation.
		var right_s50 := cal.sample_baseline_x(0.5)
		var right_s100 := cal.sample_baseline_x(1.0)
		cal.set_left_hand_mirror(true)
		var mirror_ok := (
			right_s50 > 0.01
			and is_equal_approx(cal.sample_baseline_x(0.5), -right_s50)
			and is_equal_approx(cal.sample_baseline_x(1.0), -right_s100)
		)
		cal.set_left_hand_mirror(false)

		# Cancel zone wipes pre-cancel sample history completely.
		cal.begin_stroke(Vector2(0, 0), 200.0, true)
		cal.record_sample(Vector2(90, 120), 10, false)
		cal.record_sample(Vector2(95, 160), 20, false)
		var c_info := cal.record_sample(Vector2(0, 20), 30, true)
		var post_cancel_res := cal.finish_stroke(3.5, true)
		var cancel_wipe_ok := (
			str(c_info.get("quality", "")) == "cancelled"
			and int(post_cancel_res.get("sample_count", -1)) == 0
			and float(post_cancel_res.get("yaw_error_deg", 99.0)) == 0.0
		)

		# Lift-off isolated spike trimmed cleanly.
		var cal_trim := StrokeCalibrator.new()
		cal_trim.begin_stroke(Vector2(0, 0), 200.0, true)
		for si in range(6):
			cal_trim.record_sample(Vector2(0.0, float(si) * 30.0), si * 20, false)
		# Isolated sharp jump > 0.06 normalized within <= 28 ms.
		cal_trim.record_sample(Vector2(36.0, 154.0), 116, false)
		var trim_res := cal_trim.finish_stroke(4.0, true)
		var trim_ok := (
			bool(trim_res.get("outlier_trimmed", false))
			and absf(float(trim_res.get("yaw_error_deg", 99.0))) < 0.01
		)

		# Statistical P95 calibration (calibrated touch, natural human sigma = 0.115) & hard caps.
		var rng := RandomNumberGenerator.new()
		rng.seed = 20261227
		var errs_30: Array[float] = []
		var errs_55: Array[float] = []
		for _ni in range(240):
			var u1 := maxf(1e-6, rng.randf())
			var u2 := rng.randf()
			var z := sqrt(-2.0 * log(u1)) * cos(TAU * u2)
			var d_lat := z * 0.115
			errs_30.append(absf(cal.evaluate_residual_deg(d_lat, 3.0, true)))
			errs_55.append(absf(cal.evaluate_residual_deg(d_lat, 5.5, true)))
		errs_30.sort()
		errs_55.sort()
		var p95_idx := int(floor(0.95 * float(errs_30.size() - 1)))
		var p95_30 := errs_30[p95_idx]
		var p95_55 := errs_55[p95_idx]
		var extreme_deg := absf(cal.evaluate_residual_deg(0.95, 8.0, true))
		var break_pw := StrokeCalibrator.compute_power_weight(7.2)
		var bounds_ok := (
			p95_30 >= 0.01 and p95_30 <= 0.06
			and p95_55 >= 0.06 and p95_55 <= 0.14
			and extreme_deg <= 0.32 + 1e-6
			and is_equal_approx(break_pw, 1.0)
		)
		_assert_true(
			classic_ok and cal_ok and same_arc_ok and mirror_ok and cancel_wipe_ok and trim_ok and bounds_ok,
			"35a StrokeCalibrator bounds/cal/mirror/cancel/trim (classic=%s, cal=%s, same=%s, mir=%s, cancel=%s, trim=%s, p95_3=%.4f, p95_5.5=%.4f, ext=%.4f, bpw=%.2f)" % [
				str(classic_ok), str(cal_ok), str(same_arc_ok), str(mirror_ok),
				str(cancel_wipe_ok), str(trim_ok), p95_30, p95_55, extreme_deg, break_pw
			]
		)

		# 35b. Real main.tscn C++ continuous-grip miscue chain & Academy stage safety clamp.
		var s35_gfx := GraphicsSettings.new("user://test_s35_runtime_gfx.json")
		s35_gfx.delete_file()
		var s35_store := ProgressStore.new("user://test_s35_runtime_progress.json")
		s35_store.clear_all(true)
		_pending_root.graphics_settings = s35_gfx
		_pending_root.progress_store = s35_store
		_pending_root.enter_free_play()
		_pending_root.set_stroke_feel_settings("realistic", true, "subtle")
		var cfg_on: Dictionary = sb35.get_active_physics_config()
		var miscue_on_cfg := bool(cfg_on.get("enable_miscue", false))
		_pending_root._on_hud_tip_changed(0.90, 0.0)
		var tip_before_shot: float = _pending_root.tip_x
		var tip_over_ok: bool = (tip_before_shot >= 0.89)
		var trig_miscue: Dictionary = _pending_root.trigger_shot(4.5)
		var miscue_shot_ok := (
			bool(trig_miscue.get("miscued", false))
			and float(trig_miscue.get("grip_factor", 1.0)) < 1.0
		)
		_pending_root.skip_active_playback()
		_pending_root._finalize_post_shot_analysis(trig_miscue)
		var analysis_lines: Array = _pending_root.last_shot_analysis.get("summary_lines", [])
		var analysis_miscue_ok := (
			not analysis_lines.is_empty()
			and str(analysis_lines[0]).contains("滑杆")
		)
		# Enter Academy Stage 1 -> must force enable_miscue=false, effective_realistic=false, clamp tip!
		_pending_root.start_challenge_stage(0, false, false)
		var acad_cfg: Dictionary = sb35.get_active_physics_config()
		var acad_tip_len := Vector2(_pending_root.tip_x, _pending_root.tip_y).length()
		var acad_safe_ok: bool = (
			bool(acad_cfg.get("enable_miscue", true)) == false
			and not bool(_pending_root._effective_realistic_stroke)
			and acad_tip_len <= float(_pending_root._get_active_tip_grip_limit()) + 1e-3
		)
		_assert_true(
			miscue_on_cfg and tip_over_ok and miscue_shot_ok and analysis_miscue_ok and acad_safe_ok,
			"35b main.tscn miscue chain & Academy clamp (cfg=%s, tip=%.2f, misc=%s, gf=%.2f, ana=%s, acad=%s, acad_r=%.2f)" % [
				str(miscue_on_cfg), tip_before_shot, str(miscue_shot_ok),
				float(trig_miscue.get("grip_factor", 1.0)), str(analysis_miscue_ok), str(acad_safe_ok), acad_tip_len
			]
		)

		# 35c. InputRouter / MobileControls realistic stroke yaw & monotonic honor tracking.
		_pending_root.enter_free_play()
		_pending_root.set_stroke_feel_settings("realistic", false, "off")
		_pending_root.get_stroke_calibrator().reset_calibration()
		_pending_root._on_hud_tip_changed(0.20, 0.0)
		var ir: InputRouter = _pending_root.input_router
		var mc: MobileControls = _pending_root.mobile_ctrl
		var prev_src := ir.get_source_mode()
		ir.set_source_mode(InputRouter.SourceMode.MOBILE)
		mc.set_active(true)
		mc.set_ai_turn_locked(false)
		mc.set_phase_state(true, true, false, true, "瞄准", "实战", "标准")
		var intended_yaw_35c: float = _pending_root.aim_yaw
		var intended_tx_35c: float = _pending_root.tip_x
		# Drive an off-axis rightward pull (positive X avoids left-swipe cancel zone).
		# Releasing the gauge triggers main.gd's real shot pipeline end-to-end.
		var pg: Control = mc._power_gauge
		pg.handle_screen_touch(7, true, Vector2(30, 30))
		for pi in range(1, 8):
			var frac := float(pi) / 7.0
			pg._update_drag(Vector2(30.0 + frac * 78.0, 30.0 + frac * 170.0))
		pg.handle_screen_touch(7, false, Vector2(108, 200))
		var shot_res_35c: Dictionary = _pending_root._pending_shot_summary
		var exec_yaw_35c := float(_pending_root._last_executed_shot.get("aim_yaw", intended_yaw_35c))
		var exec_tx_35c := float(_pending_root._last_executed_shot.get("tip_x", intended_tx_35c))
		var yaw_diff_35c := absf(exec_yaw_35c - intended_yaw_35c)
		var mobile_real_ok: bool = (
			_pending_root.phase == _pending_root.PlayPhase.SIMULATING
			and not shot_res_35c.is_empty()
			and yaw_diff_35c > 0.0
			and yaw_diff_35c <= deg_to_rad(0.32) + 1e-5
			and is_equal_approx(exec_tx_35c, intended_tx_35c)
		)
		_pending_root.skip_active_playback()

		# Classic mode and keyboard KEY_ENTER produce strictly 0.0 deg yaw error.
		_pending_root.set_stroke_feel_settings("classic", false, "off")
		ir.set_source_mode(InputRouter.SourceMode.DESKTOP)
		var enter_ev := InputEventKey.new()
		enter_ev.keycode = KEY_ENTER
		enter_ev.pressed = true
		ir._handle_key_event(enter_ev)
		var enter_sr := ir.consume_last_stroke_result()
		var classic_enter_ok := enter_sr.is_empty()

		# Restore input router source.
		ir.set_source_mode(prev_src)

		# Monotonic honor tracking in MatchMode & GhostChallengeMode + ProgressStore unlock.
		var mm35 := MatchMode.new()
		mm35.sim_bridge = sb35
		mm35.start_match("easy", MatchMode.Side.PLAYER, 1, true)
		mm35.record_stroke_mode_used(true)
		var mm_t1: bool = mm35.used_realistic_stroke_all_match
		mm35.record_stroke_mode_used(false)
		mm35.record_stroke_mode_used(true)
		var mm_snap: Dictionary = mm35.export_full_snapshot()
		var mm35_copy := MatchMode.new()
		mm35_copy.sim_bridge = sb35
		mm35_copy.restore_full_snapshot(mm_snap)
		var mm_mono_ok: bool = (mm_t1 and (not mm35.used_realistic_stroke_all_match) and (not mm35_copy.used_realistic_stroke_all_match))

		var gm35 := GhostChallengeMode.new()
		gm35.sim_bridge = sb35
		gm35.start_run({"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED, "ball_count": 3, "table_id": "xingpai_pro"}, sb35.get_table_geometry())
		gm35.record_stroke_mode_used(true)
		var gm_t1: bool = gm35.used_realistic_stroke_all_run
		gm35.record_stroke_mode_used(false)
		gm35.record_stroke_mode_used(true)
		var gm_snap: Dictionary = gm35.export_full_snapshot()
		var gm35_copy := GhostChallengeMode.new()
		gm35_copy.sim_bridge = sb35
		gm35_copy.restore_full_snapshot(gm_snap)
		var gm_mono_ok: bool = (gm_t1 and (not gm35.used_realistic_stroke_all_run) and (not gm35_copy.used_realistic_stroke_all_run))

		var s35_rs_store := ProgressStore.new("user://test_s35_rs_honor.json")
		s35_rs_store.clear_all(true)
		s35_rs_store.record_tour_match_result("s35|tour1_rs", "tour_1_casual", true, 1, false, false, 1, true)
		var rs_unlocked: bool = (RankSystem.compute_rank_summary(s35_rs_store).get("unlocked_titles", []) as Array).has("拟真出杆大师")
		s35_rs_store.clear_all(true)
		_assert_true(
			mobile_real_ok and classic_enter_ok and mm_mono_ok and gm_mono_ok and rs_unlocked,
			"35c InputRouter/MobileControls realistic yaw & monotonic honors (mob=%s dy=%.4f°, ent=%s, mm=%s, gm=%s, rs=%s)" % [
				str(mobile_real_ok), rad_to_deg(yaw_diff_35c), str(classic_enter_ok),
				str(mm_mono_ok), str(gm_mono_ok), str(rs_unlocked)
			]
		)

		# 35d. Non-graphics settings persistence & SettingsMenu Tab 5 + built-in 3-pull calibration.
		var p_s35d := "user://test_s35d_gfx.json"
		var gs_w := GraphicsSettings.new(p_s35d)
		gs_w.delete_file()
		gs_w.apply_preset("ultra")
		var test_arc := {
			"version": 1,
			"calibrated": true,
			"left_hand_mirror": true,
			"baseline_knots": [0.0, 0.03, 0.06, 0.09, 0.12],
		}
		gs_w.set_stroke_mode("realistic", false)
		gs_w.set_miscue_enabled(true, false)
		gs_w.set_thumb_arc_left_hand(true, false)
		gs_w.set_thumb_arc_profile(test_arc, false)
		gs_w.set_dramatic_cam_mode("cinematic", true)
		var gs_r := GraphicsSettings.new(p_s35d)
		var s35d_persist_ok := (
			gs_r.preset == "ultra"
			and gs_r.stroke_mode == "realistic"
			and gs_r.miscue_enabled == true
			and gs_r.thumb_arc_left_hand == true
			and bool(gs_r.thumb_arc_profile.get("calibrated", false))
			and gs_r.dramatic_cam_mode == "cinematic"
		)
		gs_r.delete_file()

		var sm35: SettingsMenu = _pending_root.settings_menu
		var sm_tabs_ok := (
			SettingsMenu.TAB_TITLES.size() == 5
			and SettingsMenu.TAB_TITLES[4] == "手感与操控"
			and sm35 != null
			and sm35.get_tab_content(3) != null
			and sm35.get_tab_content(3).get_child_count() == 13
		)
		var sm_cal_ok := false
		if sm35 != null:
			sm35.open(s35_gfx)
			sm35.select_tab(4)
			sm35.open_thumb_calibration()
			var cal_open := sm35.is_thumb_calibration_open()
			var r_cal := {}
			for _ci in range(3):
				var pts35: Array = []
				for ki in range(10):
					var sf := float(ki) / 9.0
					pts35.append({"s": sf, "lat": 0.08 * sf * sf, "t": ki * 20})
				r_cal = sm35.record_calibration_pull_samples(pts35, 180.0)
			sm_cal_ok = (
				cal_open
				and bool(r_cal.get("completed", false))
				and bool(r_cal.get("profile", {}).get("calibrated", false))
			)
			sm35.close_thumb_calibration()
			sm35.close(false)
		_assert_true(
			s35d_persist_ok and sm_tabs_ok and sm_cal_ok,
			"35d Non-graphics settings & SettingsMenu Tab 5 (persist=%s, tabs=%s, audio_rows=%d, cal=%s)" % [
				str(s35d_persist_ok), str(sm_tabs_ok),
				sm35.get_tab_content(3).get_child_count() if sm35 != null and sm35.get_tab_content(3) != null else -1,
				str(sm_cal_ok)
			]
		)

		# ------------------------------------------------------------------
		# 36. v1.3e Non-Spoiler Dramatic Slow-Mo, 3-Clock Replay & Compliance
		# ------------------------------------------------------------------
		print("--- Section 36: v1.3e Dramatic Slow-Mo, 3-Clock & Compliance ---")

		# 36a. Real C++ twin anti-spoiler test (pocketed A vs missed jaw B both trigger!).
		var geom36 := sb35.get_table_geometry()
		var r36 := sb35.get_ball_radius()
		var pk_center := Vector2(1.270, 0.635)
		for pv in geom36.get("pockets", []):
			if pv is Dictionary:
				var c_arr: Array = (pv as Dictionary).get("center", [0.0, 0.0])
				if float(c_arr[0]) > 1.0 and float(c_arr[1]) > 0.4:
					pk_center = Vector2(float(c_arr[0]), float(c_arr[1]))
					break
		var dir_to_pk := Vector2(1.0, 1.0).normalized()
		var b8_2d := pk_center - dir_to_pk * 0.28
		var cb_2d := pk_center - dir_to_pk * 0.56
		var twin_state := {
			"balls": [
				{"id": 0, "state": "stationary", "pos": [cb_2d.x, r36, cb_2d.y], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
				{"id": 8, "state": "stationary", "pos": [b8_2d.x, r36, b8_2d.y], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0]},
			]
		}
		var base_yaw36 := atan2(dir_to_pk.y, dir_to_pk.x)
		var shot_a_in := {"cue_ball_id": 0, "aim_yaw": base_yaw36, "speed": 1.8, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 3.0}
		var sum_a := sb35.simulate_shot(twin_state, shot_a_in)
		var a_pocketed := false
		for ev in sum_a.get("events", []):
			if ev is Dictionary and str((ev as Dictionary).get("type", "")) == "ball_pocketed" and int((ev as Dictionary).get("ball_a", -1)) == 8:
				a_pocketed = true
		var dir_a := DramaticCameraDirector.new()
		dir_a.set_mode("cinematic")
		dir_a.begin_shot(geom36, {"is_replay": false, "is_lan_live": false, "critical_ball_ids": [8]})
		var a_ev_idx := 0
		var a_evs: Array = sum_a.get("events", [])
		var t_sim := 0.0
		var dur_a := float(sum_a.get("duration", 1.5))
		while t_sim <= dur_a:
			while a_ev_idx < a_evs.size() and float((a_evs[a_ev_idx] as Dictionary).get("time", 0.0)) <= t_sim:
				var eav := a_evs[a_ev_idx] as Dictionary
				if str(eav.get("type", "")) == "ball_jaw":
					dir_a.notify_past_jaw_hit(int(eav.get("ball_a", -1)), float(eav.get("time", 0.0)))
				a_ev_idx += 1
			var samp_a := sb35.sample_last_shot(t_sim)
			dir_a.update_frame(1.0 / 60.0, t_sim, samp_a.get("balls", []))
			t_sim += 1.0 / 60.0
		var a_triggered := dir_a.triggered_this_shot

		# Sweep tiny offset to find real C++ Shot B at identical speed that misses pocket / hits jaw.
		var b_found := false
		var b_triggered := false
		var b_offset_deg := 0.0
		for off_step in [2.5, 3.0, 3.5, 4.0, 4.5, 5.0, 6.0]:
			var shot_b_in := {"cue_ball_id": 0, "aim_yaw": base_yaw36 + deg_to_rad(off_step), "speed": 1.8, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 3.0}
			var sum_b := sb35.simulate_shot(twin_state, shot_b_in)
			var b_pot := false
			for ev in sum_b.get("events", []):
				if ev is Dictionary and str((ev as Dictionary).get("type", "")) == "ball_pocketed" and int((ev as Dictionary).get("ball_a", -1)) == 8:
					b_pot = true
			if b_pot:
				continue
			var dir_b := DramaticCameraDirector.new()
			dir_b.set_mode("cinematic")
			dir_b.begin_shot(geom36, {"is_replay": false, "is_lan_live": false, "critical_ball_ids": [8]})
			var b_ev_idx := 0
			var b_evs: Array = sum_b.get("events", [])
			var tb := 0.0
			var dur_b := float(sum_b.get("duration", 1.5))
			while tb <= dur_b:
				while b_ev_idx < b_evs.size() and float((b_evs[b_ev_idx] as Dictionary).get("time", 0.0)) <= tb:
					var ebv := b_evs[b_ev_idx] as Dictionary
					if str(ebv.get("type", "")) == "ball_jaw":
						dir_b.notify_past_jaw_hit(int(ebv.get("ball_a", -1)), float(ebv.get("time", 0.0)))
					b_ev_idx += 1
				var samp_b := sb35.sample_last_shot(tb)
				dir_b.update_frame(1.0 / 60.0, tb, samp_b.get("balls", []))
				tb += 1.0 / 60.0
			if dir_b.triggered_this_shot:
				b_found = true
				b_triggered = true
				b_offset_deg = off_step
				break

		# Mode speed presets + future ball_jaw non-leak + past ball_jaw triggers jaw_cliffhanger.
		var dir_m := DramaticCameraDirector.new()
		dir_m.set_mode("subtle")
		dir_m.begin_shot(geom36, {"is_replay": false, "is_lan_live": false})
		var sc_subtle := is_equal_approx(dir_m.get_target_time_scale(), 0.55)
		dir_m.set_mode("cinematic")
		var sc_cine := is_equal_approx(dir_m.get_target_time_scale(), 0.45)
		dir_m.set_mode("off")
		var sc_off := is_equal_approx(dir_m.get_target_time_scale(), 1.0)
		dir_m.set_mode("cinematic")
		dir_m.begin_shot(geom36, {"is_replay": true, "is_lan_live": false})
		var sc_replay := is_equal_approx(dir_m.get_target_time_scale(), 0.22)
		dir_m.begin_shot(geom36, {"is_replay": false, "is_lan_live": true})
		var sc_lan := is_equal_approx(dir_m.get_target_time_scale(), 0.70)

		var dir_jaw := DramaticCameraDirector.new()
		dir_jaw.set_mode("cinematic")
		dir_jaw.begin_shot(geom36, {"is_replay": false, "is_lan_live": false, "critical_ball_ids": [8]})
		var jball_pos := pk_center - dir_to_pk * 0.14
		var j_sample := [{"id": 3, "state": "sliding", "pos": [jball_pos.x, r36, jball_pos.y], "vel": [0.25, 0.0, 0.15]}]
		# Future jaw event at t=0.50 MUST NOT trigger at t=0.20.
		dir_jaw.notify_past_jaw_hit(3, 0.50)
		dir_jaw.update_frame(1.0 / 60.0, 0.20, j_sample)
		var no_future_leak := not dir_jaw.triggered_this_shot
		# Once physics_time reaches 0.55 (>= 0.50), jaw_cliffhanger MUST trigger.
		dir_jaw.update_frame(1.0 / 60.0, 0.55, j_sample)
		var past_jaw_ok := (dir_jaw.triggered_this_shot and dir_jaw.trigger_reason == "jaw_cliffhanger")
		_assert_true(
			a_pocketed and a_triggered and b_found and b_triggered
			and sc_subtle and sc_cine and sc_replay and sc_lan and sc_off
			and no_future_leak and past_jaw_ok,
			"36a Twin anti-spoiler & mode scales (a_pot=%s/trig=%s, b_miss=%s/trig=%s@%.1f°, scales=%s/%s/%s/%s/%s, jaw=%s/%s)" % [
				str(a_pocketed), str(a_triggered), str(b_found), str(b_triggered), b_offset_deg,
				str(sc_subtle), str(sc_cine), str(sc_replay), str(sc_lan), str(sc_off),
				str(no_future_leak), str(past_jaw_ok)
			]
		)

		# 36b. ReplayController 3-clock isolation, silent skip & single playback_finished.
		var rc36 := ReplayController.new()
		var rc_spy := {"events": 0, "finished": 0}
		rc36.event_triggered.connect(func(_e: Dictionary) -> void: rc_spy["events"] = int(rc_spy["events"]) + 1)
		rc36.playback_finished.connect(func(_r: bool) -> void:
			rc_spy["finished"] = int(rc_spy["finished"]) + 1
			rc36.skip_to_end(true) # Re-entrant skip MUST be ignored!
		)
		rc36.start({
			"duration": 2.0,
			"events": [
				{"type": "ball_ball", "time": 0.25},
				{"type": "ball_cushion", "time": 0.65},
				{"type": "ball_jaw", "time": 1.05},
				{"type": "ball_pocketed", "time": 1.45},
			]
		}, false)
		rc36.set_dramatic_scale(0.50)
		rc36.advance(0.40)
		var clk1_ok := (
			is_equal_approx(rc36.physics_time, 0.20)
			and is_equal_approx(rc36.playback_time, 0.40)
			and is_equal_approx(rc36.match_logic_time, 0.40)
		)
		rc36.set_paused(true)
		rc36.advance(0.30)
		var clk2_ok := (
			is_equal_approx(rc36.physics_time, 0.20)
			and is_equal_approx(rc36.playback_time, 0.40)
			and is_equal_approx(rc36.match_logic_time, 0.70)
		)
		rc36.set_paused(false)
		var ev_before_skip := int(rc_spy["events"])
		var skipped1 := rc36.skip_to_end(true)
		var skipped2 := rc36.skip_to_end(true)
		var rc_skip_ok := (
			ev_before_skip == 0
			and skipped1 == 4
			and skipped2 == 0
			and int(rc_spy["events"]) == 0
			and int(rc_spy["finished"]) == 1
		)
		_assert_true(
			clk1_ok and clk2_ok and rc_skip_ok,
			"36b ReplayController 3-clock & silent skip (clk1=%s, clk2=%s, skip=%d/%d, ev=%d, fin=%d)" % [
				str(clk1_ok), str(clk2_ok), skipped1, skipped2, int(rc_spy["events"]), int(rc_spy["finished"])
			]
		)

		# 36c. Real main.tscn dramatic slow-mo, CameraRig focus & full reset on double skip.
		_pending_root.enter_free_play()
		_pending_root.set_stroke_feel_settings("classic", false, "cinematic")
		_pending_root.camera_rig.set_mode(CameraRig.Mode.AIM)
		var base_fov36: float = _pending_root.camera_rig.fov
		_pending_root.current_state = twin_state.duplicate(true)
		_pending_root.ball_manager.apply_state(_pending_root.current_state, false)
		_pending_root.aim_yaw = base_yaw36
		var fin_spy36 := {"count": 0}
		var rc_main: ReplayController = _pending_root.get_replay_controller()
		var cb_fin := func(_r: bool) -> void: fin_spy36["count"] = int(fin_spy36["count"]) + 1
		rc_main.playback_finished.connect(cb_fin)
		_pending_root.trigger_shot(1.8)
		var main_dramatic_hit := false
		var main_rig_active := false
		for _step36 in range(90):
			_pending_root._process(1.0 / 60.0)
			if _pending_root.get_dramatic_camera_director().active and _pending_root.camera_rig.is_dramatic_focus_active():
				main_dramatic_hit = true
				main_rig_active = true
				break
		_pending_root.skip_active_playback()
		_pending_root.skip_active_playback()
		rc_main.playback_finished.disconnect(cb_fin)
		var main_reset_ok: bool = (
			not _pending_root.get_dramatic_camera_director().active
			and float(_pending_root.camera_rig.get_dramatic_blend()) == 0.0
			and is_equal_approx(float(_pending_root.camera_rig.fov), base_fov36)
			and int(fin_spy36["count"]) == 1
		)
		_assert_true(
			main_dramatic_hit and main_rig_active and main_reset_ok,
			"36c main.tscn dramatic focus & clean reset (hit=%s, rig=%s, reset=%s, fov=%.2f/%.2f, fin=%d)" % [
				str(main_dramatic_hit), str(main_rig_active), str(main_reset_ok),
				_pending_root.camera_rig.fov, base_fov36, int(fin_spy36["count"])
			]
		)

		# Restore original settings/store & delete isolated test files.
		_pending_root.graphics_settings = orig_gset35
		_pending_root.progress_store = orig_store35
		s35_gfx.delete_file()
		s35_store.clear_all(true)

		# 36d. Full v1.3d + v1.3e Zero-Tofu, Zero-Emoji & GPUParticles3D == 0 audit.
		var de_strings: Array[String] = []
		de_strings.append_array(SettingsMenu.get_all_static_ui_strings())
		de_strings.append_array(ProfileModal.get_all_static_ui_strings())
		de_strings.append_array(RankSystem.get_all_ui_strings())
		for dm_id in DramaticCameraDirector.VALID_MODES:
			de_strings.append(DramaticCameraDirector.get_mode_display_name(dm_id))
		var de_missing := 0
		var de_emojis := 0
		var de_samples: Array[String] = []
		for ds in de_strings:
			for mc36 in UiFont.find_missing_chars(ds):
				de_missing += 1
				if de_samples.size() < 6:
					de_samples.append(str(mc36))
			de_emojis += _count_disallowed_emojis(ds)
		var de_files := [
			"res://scripts/presentation/settings_menu.gd",
			"res://scripts/presentation/profile_modal.gd",
			"res://scripts/presentation/dramatic_camera_director.gd",
			"res://scripts/rules/rank_system.gd",
			"res://scripts/training/shot_analysis.gd",
		]
		for dfp in de_files:
			var dtxt := FileAccess.get_file_as_string(dfp)
			for mc36f in UiFont.find_missing_chars(dtxt):
				de_missing += 1
				if de_samples.size() < 8:
					de_samples.append(str(mc36f))
			de_emojis += _count_disallowed_emojis(dtxt)
		var s36_gpu := 0
		var s36_stack: Array[Node] = [_pending_root]
		while not s36_stack.is_empty():
			var n36: Node = s36_stack.pop_back()
			if n36 is GPUParticles3D:
				s36_gpu += 1
			for ch36 in n36.get_children():
				s36_stack.append(ch36)
		_assert_true(
			de_missing == 0 and de_emojis == 0 and s36_gpu == 0,
			"36d v1.3d+v1.3e Compliance audit (miss=%d, emojis=%d, gpu_p=%d, samples=%s)" % [
				de_missing, de_emojis, s36_gpu, ",".join(de_samples)
			]
		)

		# =====================================================================
		# Section 37: v1.3.3 Real-Device 4 Fixes Regression
		#   37a: High-elevation transparent cue + camera lifts over cue butt
		#   37b: Elevation never sticks (rotate drop, AI isolation, sandbox & reset)
		#   37c: Aim target stub predictability (auto-clearance vs elevated masse)
		#   37d: Ghost single-shot sandbox 3/3 mastery modal & compliance audit
		# =====================================================================
		print("--- Section 37: v1.3.3 Real-Device 4 Fixes Regression ---")
		var orig_store37: ProgressStore = _pending_root.progress_store
		var s37_store := ProgressStore.new("user://test_v133_s37_store.json")
		s37_store.clear_all(true)
		_pending_root.progress_store = s37_store

		# 37a. CueVisual ghost transparency + CameraRig lift over butt at 27 deg.
		_pending_root.enter_free_play()
		_pending_root.camera_rig.set_mode(CameraRig.Mode.AIM)
		_pending_root.camera_rig.aim_pitch_deg = 17.0
		_pending_root.camera_rig.aim_distance = 1.28
		var r37: float = _pending_root.sim_bridge.get_ball_radius()
		var cue_p37 := Vector3(0.0, r37, 0.0)
		_pending_root.cue_visual.update_transform(false, cue_p37, 0.0, 3.0, 0.0, 0.0, 0.1, 0.016)
		_pending_root.cue_visual.update_transform(true, cue_p37, 0.0, 3.0, 0.0, 0.0, 0.1, 0.016)
		var alpha_flat: float = _pending_root.cue_visual.get_current_cue_alpha()
		_pending_root.cue_visual.update_transform(false, cue_p37, 0.0, 27.0, 0.0, 0.0, 0.1, 0.016)
		_pending_root.cue_visual.update_transform(true, cue_p37, 0.0, 27.0, 0.0, 0.0, 0.1, 0.016)
		var alpha_high: float = _pending_root.cue_visual.get_current_cue_alpha()

		_pending_root.camera_rig.update_camera(cue_p37, 0.0, 0.016, true, 27.0)
		var d27: Vector3 = _pending_root.camera_rig.global_position - cue_p37
		var cam_elev_27: float = rad_to_deg(atan2(d27.y, maxf(0.001, Vector2(d27.x, d27.z).length())))
		_pending_root.camera_rig.update_camera(cue_p37, 0.0, 0.016, true, 3.0)
		var d3: Vector3 = _pending_root.camera_rig.global_position - cue_p37
		var cam_elev_3: float = rad_to_deg(atan2(d3.y, maxf(0.001, Vector2(d3.x, d3.z).length())))
		_assert_true(
			is_equal_approx(alpha_flat, 1.0) and alpha_high <= 0.25 and cam_elev_27 >= 35.0 and cam_elev_3 < 25.0,
			"37a High-elev transparent cue & camera over butt (a3=%.2f, a27=%.2f, cam27=%.1f deg, cam3=%.1f deg)" % [
				alpha_flat, alpha_high, cam_elev_27, cam_elev_3
			]
		)

		# 37b. Elevation never sticks: blocker behind -> rotate drops -> sandbox non-pollution -> AI isolation -> reset_tip.
		var s37_blocker_state := _mk_rack_state([2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 15])
		for bi in range((s37_blocker_state["balls"] as Array).size()):
			var bd: Dictionary = (s37_blocker_state["balls"] as Array)[bi]
			match int(bd.get("id", -1)):
				0:
					bd["pos"] = [0.0, r37, 0.0]
					bd["state"] = "stationary"
				14:
					bd["pos"] = [-0.072, r37, 0.0]
					bd["state"] = "stationary"
				1:
					bd["pos"] = [0.42, r37, 0.0]
					bd["state"] = "stationary"
		_pending_root.current_state = s37_blocker_state.duplicate(true)
		_pending_root.active_mode.current_state = _pending_root.current_state.duplicate(true)
		_pending_root.ball_manager.apply_state(_pending_root.current_state, false)
		_pending_root.aim_yaw = 0.0
		_pending_root.tip_x = 0.0
		_pending_root.tip_y = 0.0
		_pending_root.user_elevation_deg = 3.0
		_pending_root._preview_dirty = true
		_pending_root._process(0.016)
		var blk_eff: float = _pending_root.effective_elevation_deg
		var blk_user: float = _pending_root.user_elevation_deg

		# Rotate ~135 deg away from blocker into open cloth -> must drop back to <= 3.5 deg immediately.
		_pending_root._on_intent_aim_yaw_delta(PI * 0.75)
		_pending_root._process(0.016)
		var rot_eff: float = _pending_root.effective_elevation_deg
		var rot_user: float = _pending_root.user_elevation_deg

		# Shoot from blocker angle (auto-lifted >= 20 deg, user == 3.0), enter & exit sandbox -> user_elevation_deg stays 3.0.
		_pending_root.aim_yaw = 0.0
		_pending_root.user_elevation_deg = 3.0
		_pending_root._preview_dirty = true
		_pending_root._process(0.016)
		_pending_root.trigger_shot(2.2)
		_pending_root.skip_active_playback()
		_pending_root._finish_settling()
		var sb_entered_37: bool = _pending_root.enter_retry_sandbox()
		var sb_user_in: float = _pending_root.user_elevation_deg
		var sb_eff_in: float = _pending_root.effective_elevation_deg
		_pending_root._on_intent_aim_yaw_delta(PI * 0.75)
		_pending_root._process(0.016)
		var sb_eff_rot: float = _pending_root.effective_elevation_deg
		var sb_exited_37: bool = _pending_root.exit_retry_sandbox()
		var sb_user_out: float = _pending_root.user_elevation_deg

		# Manual lift + _reset_tip() must also drop elevation to 3.0.
		_pending_root.user_elevation_deg = 24.0
		_pending_root._reset_tip()
		var reset_user_ok: bool = is_equal_approx(_pending_root.user_elevation_deg, 3.0)

		# AI turn isolation: AI plans elevation_deg = 27.0 and misses -> player receives user_elevation_deg == 3.0, eff <= 3.5.
		_pending_root.enter_pve_match("easy")
		var s37_pve_state := _mk_rack_state([2, 3, 4, 5, 6, 7, 10, 11, 12, 13, 14, 15])
		for bi in range((s37_pve_state["balls"] as Array).size()):
			var bd: Dictionary = (s37_pve_state["balls"] as Array)[bi]
			match int(bd.get("id", -1)):
				0:
					bd["pos"] = [0.0, r37, 0.0]
					bd["state"] = "stationary"
				1:
					bd["pos"] = [0.55, r37, 0.0]
					bd["state"] = "stationary"
				9:
					bd["pos"] = [-0.55, r37, 0.0]
					bd["state"] = "stationary"
				8:
					bd["pos"] = [0.55, r37, 0.32]
					bd["state"] = "stationary"
		_pending_root.current_state = s37_pve_state.duplicate(true)
		_pending_root.match_mode.current_state = _pending_root.current_state.duplicate(true)
		_pending_root.match_mode.is_break_shot = false
		_pending_root.match_mode.current_turn = MatchMode.Side.AI
		_pending_root.ball_manager.apply_state(_pending_root.current_state, false)
		_pending_root.user_elevation_deg = 3.0
		_pending_root._begin_ai_turn()
		_pending_root._ai_plan = {
			"shot_input": {
				"aim_yaw": PI * 0.5,
				"speed": 1.6,
				"tip_x": 0.25,
				"tip_y": -0.20,
				"elevation_deg": 27.0,
			},
			"target_ball_id": 9,
			"plan_summary": "test_elev_27",
		}
		_pending_root._ai_elevation_deg = 27.0
		_pending_root.aim_yaw = PI * 0.5
		_pending_root.tip_x = 0.25
		_pending_root.tip_y = -0.20
		var ai_kept_player_user_3: bool = is_equal_approx(_pending_root.user_elevation_deg, 3.0)
		_pending_root.trigger_shot(1.6, true)
		_pending_root.skip_active_playback()
		var after_ai_player_turn: bool = (_pending_root.match_mode.current_turn == MatchMode.Side.PLAYER)
		var after_ai_user_3: bool = is_equal_approx(_pending_root.user_elevation_deg, 3.0)
		var after_ai_eff_flat: bool = (_pending_root.effective_elevation_deg <= 3.5)
		var after_ai_tip_clean: bool = (is_equal_approx(_pending_root.tip_x, 0.0) and is_equal_approx(_pending_root.tip_y, 0.0))

		_assert_true(
			blk_eff >= 20.0 and is_equal_approx(blk_user, 3.0)
			and rot_eff <= 3.5 and is_equal_approx(rot_user, 3.0)
			and sb_entered_37 and sb_exited_37 and is_equal_approx(sb_user_in, 3.0) and sb_eff_in >= 20.0
			and sb_eff_rot <= 3.5 and is_equal_approx(sb_user_out, 3.0) and reset_user_ok
			and ai_kept_player_user_3 and after_ai_player_turn and after_ai_user_3 and after_ai_eff_flat and after_ai_tip_clean,
			"37b Elevation never sticks (blk=%.1f/u=%.1f, rot=%.1f, sb=%.1f->%.1f/u=%.1f->%.1f, ai_ok=%s/%s/u=%.1f/eff=%.1f)" % [
				blk_eff, blk_user, rot_eff, sb_eff_in, sb_eff_rot, sb_user_in, sb_user_out,
				str(ai_kept_player_user_3), str(after_ai_player_turn), _pending_root.user_elevation_deg, _pending_root.effective_elevation_deg
			]
		)

		# 37c. Aim target stub predictability (auto-clearance straight vs elevated masse with spin).
		_pending_root.enter_free_play()
		_pending_root.aim_assist.set_mode_id(AimAssist.MODE_GEOMETRIC_PRO)
		_pending_root.current_state = s37_blocker_state.duplicate(true)
		_pending_root.active_mode.current_state = _pending_root.current_state.duplicate(true)
		_pending_root.ball_manager.apply_state(_pending_root.current_state, false)
		_pending_root.aim_yaw = 0.0
		_pending_root.tip_x = 0.0
		_pending_root.tip_y = 0.0
		_pending_root.user_elevation_deg = 3.0
		_pending_root._preview_dirty = true
		_pending_root._process(0.016)
		var s37_geo_auto: Dictionary = _pending_root.aim_assist.get_last_geometric()
		var auto_stub_shown: bool = bool(s37_geo_auto.get("show_target_stub", false))
		var auto_hint_empty: bool = _pending_root.aim_assist.get_stub_hidden_reason_text().is_empty()

		_pending_root.tip_x = 0.30
		_pending_root.user_elevation_deg = 18.0
		_pending_root._preview_dirty = true
		_pending_root._process(0.016)
		var s37_geo_masse: Dictionary = _pending_root.aim_assist.get_last_geometric()
		var masse_stub_hidden: bool = not bool(s37_geo_masse.get("show_target_stub", true))
		var masse_hint: String = _pending_root.aim_assist.get_stub_hidden_reason_text()
		var masse_hint_ok: bool = (not masse_hint.is_empty() and masse_hint.contains("高抬扎杆"))
		_assert_true(
			auto_stub_shown and auto_hint_empty and masse_stub_hidden and masse_hint_ok,
			"37c Aim stub predictability (auto_stub=%s, auto_hint_empty=%s, masse_hidden=%s, hint='%s')" % [
				str(auto_stub_shown), str(auto_hint_empty), str(masse_stub_hidden), masse_hint
			]
		)

		# 37d. Ghost single-shot sandbox 3/3 mastery modal + zero-pollution return + compliance audit.
		_pending_root.start_ghost_run({
			"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED,
			"ball_count": 3,
			"table_id": "xingpai_pro",
		})
		var s37_ghost_state := _mk_rack_state([4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15])
		# Top-right corner pocket is near (1.27, -0.635); place ball 1 directly in front of pocket and cue straight behind it.
		var pk_tr := Vector2(1.27, -0.635)
		var obj1_2d := pk_tr + Vector2(-0.18, 0.18)
		var line_dir := (pk_tr - obj1_2d).normalized()
		var cue_g_2d := obj1_2d - line_dir * 0.34
		var pot_yaw37 := atan2(line_dir.y, line_dir.x)
		for bi in range((s37_ghost_state["balls"] as Array).size()):
			var bd: Dictionary = (s37_ghost_state["balls"] as Array)[bi]
			match int(bd.get("id", -1)):
				0:
					bd["pos"] = [cue_g_2d.x, r37, cue_g_2d.y]
					bd["state"] = "stationary"
				1:
					bd["pos"] = [obj1_2d.x, r37, obj1_2d.y]
					bd["state"] = "stationary"
				2:
					bd["pos"] = [-0.45, r37, 0.25]
					bd["state"] = "stationary"
				3:
					bd["pos"] = [-0.25, r37, -0.25]
					bd["state"] = "stationary"
				8:
					bd["pos"] = [0.15, r37, 0.30]
					bd["state"] = "stationary"
		_pending_root.current_state = s37_ghost_state.duplicate(true)
		_pending_root.ghost_mode.current_state = _pending_root.current_state.duplicate(true)
		_pending_root.ghost_mode.last_frame_start_state = _pending_root.current_state.duplicate(true)
		_pending_root.ball_manager.apply_state(_pending_root.current_state, false)
		_pending_root.phase = _pending_root.PlayPhase.AIMING
		_pending_root.tip_x = 0.0
		_pending_root.tip_y = 0.0
		_pending_root.user_elevation_deg = 3.0
		# Deliberately graze ball 1 off-line so target_ball_id == 1 is recorded and the Ghost frame fails.
		_pending_root.aim_yaw = pot_yaw37 + deg_to_rad(6.0)
		_pending_root._preview_dirty = true
		_pending_root._process(0.016)
		_pending_root.trigger_shot(2.4)
		_pending_root.skip_active_playback()
		_pending_root._finish_settling()
		var ghost_failed_modal_up: bool = _pending_root.menu_ctrl.is_ghost_frame_result_visible()
		var ghost_pf_before: int = _pending_root.ghost_mode.player_frames
		var ghost_gf_before: int = _pending_root.ghost_mode.ghost_frames
		var ghost_sb_entered: bool = _pending_root.enter_critical_miss_sandbox()
		# Pot target ball 1 three times in a row inside sandbox.
		for _pot_i in range(3):
			_pending_root.aim_yaw = pot_yaw37
			_pending_root.tip_x = 0.0
			_pending_root.tip_y = 0.0
			_pending_root.user_elevation_deg = 3.0
			_pending_root._preview_dirty = true
			_pending_root._process(0.016)
			_pending_root.trigger_shot(3.0)
			_pending_root.skip_active_playback()
			_pending_root._finish_settling()
		var mastered_modal_up: bool = _pending_root.menu_ctrl.is_sandbox_mastered_visible()
		var mastered_hits: int = _pending_root.shot_sandbox.consecutive_hits
		_pending_root.menu_ctrl.sandbox_mastered_return_requested.emit()
		var sb_closed_after: bool = (not _pending_root.shot_sandbox.active and not _pending_root.menu_ctrl.is_sandbox_mastered_visible())
		var ghost_res_restored: bool = _pending_root.menu_ctrl.is_ghost_frame_result_visible()
		var ghost_scores_unchanged: bool = (
			_pending_root.ghost_mode.player_frames == ghost_pf_before
			and _pending_root.ghost_mode.ghost_frames == ghost_gf_before
		)

		var s37_new_strings: Array[String] = [
			"击球点与杆角已回中",
			"击球点已回中",
			"辅助瞄准：实战短线（母球线 + 目标短箭头）",
			"辅助瞄准：老炮准星（仅母球方向线，无目标箭头）",
			"辅助瞄准：职业盲打（纯实景无辅助线）",
			"辅助瞄准：物理透视（完整物理落点预演）",
			"◆ 已进入单杆练习沙盒（不影响原局比分）：反复练同一杆，连进 3 次掌握，点上方「返回原局」继续",
			"★ 此杆已掌握（连进 3 / 3）!",
			"你已连续 3 次打进刚才失误的那一杆！",
			"单杆练习沙盒仅用于反复练习同一杆，不会推进正式对局或改变比分。",
			"▶ 返回幽灵挑战继续",
			"▶ 返回对局继续",
			"▶ 返回原局继续",
			"留在沙盒再练几杆",
			"高抬扎杆 · 球路会弯，已隐藏直线箭头",
			"极薄切角 · 目标箭头已渐隐",
			"★ 已掌握 (3/3)！点右侧返回",
			"◆ 单杆练习沙盒（反复练同一杆）· 连进 0/3",
		]
		var s37_files := [
			"res://scripts/presentation/main.gd",
			"res://scripts/presentation/cue_visual.gd",
			"res://scripts/presentation/camera_rig.gd",
			"res://scripts/training/geometric_aim.gd",
			"res://scripts/training/aim_assist.gd",
			"res://scripts/presentation/menu_controller.gd",
			"res://scripts/presentation/hud_controller.gd",
			"res://scripts/presentation/mobile_controls.gd",
			"res://scripts/training/shot_analysis.gd",
			"res://scripts/training/shot_practice_sandbox.gd",
		]
		var s37_emoji_clean_files := [
			"res://scripts/presentation/cue_visual.gd",
			"res://scripts/presentation/camera_rig.gd",
			"res://scripts/training/geometric_aim.gd",
			"res://scripts/training/aim_assist.gd",
			"res://scripts/presentation/hud_controller.gd",
			"res://scripts/presentation/mobile_controls.gd",
			"res://scripts/training/shot_analysis.gd",
			"res://scripts/training/shot_practice_sandbox.gd",
		]
		var s37_missing := 0
		var s37_emojis := 0
		var s37_samples: Array[String] = []
		for ns37 in s37_new_strings:
			for mcs in UiFont.find_missing_chars(ns37):
				s37_missing += 1
				if s37_samples.size() < 8:
					s37_samples.append(str(mcs))
			s37_emojis += _count_disallowed_emojis(ns37)
		for fp37 in s37_files:
			var txt37 := FileAccess.get_file_as_string(fp37)
			for mc37 in UiFont.find_missing_chars(txt37):
				s37_missing += 1
				if s37_samples.size() < 8:
					s37_samples.append(str(mc37))
		for efp37 in s37_emoji_clean_files:
			s37_emojis += _count_disallowed_emojis(FileAccess.get_file_as_string(efp37))
		var s37_gpu := 0
		var s37_stack: Array[Node] = [_pending_root]
		while not s37_stack.is_empty():
			var n37: Node = s37_stack.pop_back()
			if n37 is GPUParticles3D:
				s37_gpu += 1
			for ch37 in n37.get_children():
				s37_stack.append(ch37)

		_pending_root.progress_store = orig_store37
		s37_store.clear_all(true)

		_assert_true(
			ghost_failed_modal_up and ghost_sb_entered and mastered_modal_up and mastered_hits == 3
			and sb_closed_after and ghost_res_restored and ghost_scores_unchanged
			and s37_missing == 0 and s37_emojis == 0 and s37_gpu == 0,
			"37d Ghost sandbox 3/3 mastered modal & compliance (fail_m=%s, enter=%s, mast_m=%s, hits=%d, closed=%s, rest=%s, zero_pol=%s, miss=%d, emj=%d, gpu=%d, samp=%s)" % [
				str(ghost_failed_modal_up), str(ghost_sb_entered), str(mastered_modal_up), mastered_hits,
				str(sb_closed_after), str(ghost_res_restored), str(ghost_scores_unchanged),
				s37_missing, s37_emojis, s37_gpu, ",".join(s37_samples)
			]
		)

		# 38. Complete 5-Opponent Career Tour Roster Integration (5 Opponents, 30 Expressions + 5 Depth Maps,
		#     95 Opponent Voice Clips, TourSelectModal/PreMatchModal Roster UI, Coach Hiding Across All 5 Stations).
		var orig_store38: ProgressStore = _pending_root.progress_store
		var s38_store := ProgressStore.new("user://test_progress_s38_tour_opp.json")
		s38_store.clear_all(true)
		_pending_root.progress_store = s38_store
		var saved_v_cfg38: Dictionary = _pending_root.voice.get_voice_settings()
		_pending_root.voice.set_voice_settings(true, 1.0, "hall")

		var expected_roster38: Array[Dictionary] = [
			{"station": "tour_1_casual", "id": "tour_1_huangmao", "prefix": "t1_", "name": "黄毛阿强"},
			{"station": "tour_2_xingpai", "id": "tour_2_wanqing", "prefix": "t2_", "name": "苏晚晴"},
			{"station": "tour_3_joy_fast", "id": "tour_3_zixuan", "prefix": "t3_", "name": "林子轩"},
			{"station": "tour_4_vintage_nap", "id": "tour_4_laozhou", "prefix": "t4_", "name": "周爷"},
			{"station": "tour_5_masters_final", "id": "tour_5_luting", "prefix": "t5_", "name": "陆霆"},
		]

		# 38a. OpponentCatalog 5-opponent schema, Zero-Tofu / Zero-Emoji audit, and 30 expression + 5 depth .import checks.
		var all_opps38: Array[Dictionary] = OpponentCatalog.get_all_opponents()
		var opp_map38: Dictionary = {}
		for o_item in all_opps38:
			opp_map38[str(o_item.get("id", ""))] = o_item
		var roster_schema_ok := (all_opps38.size() == 5)
		var total_lines38 := 0
		var expr_vram_ok_cnt := 0
		var depth_lossless_ok_cnt := 0
		var schema_fail_notes: Array[String] = []
		for r_entry in expected_roster38:
			var oid: String = str(r_entry["id"])
			var st_id: String = str(r_entry["station"])
			if not opp_map38.has(oid):
				roster_schema_ok = false
				schema_fail_notes.append("missing:" + oid)
				continue
			var o_prof: Dictionary = opp_map38[oid]
			var o_by_st: Dictionary = OpponentCatalog.get_opponent_for_station(st_id)
			if str(o_by_st.get("id", "")) != oid:
				roster_schema_ok = false
				schema_fail_notes.append("st_mismatch:" + st_id)
			var o_exprs: Array = o_prof.get("expressions", [])
			var o_lines: Array = o_prof.get("voice_lines", [])
			total_lines38 += o_lines.size()
			var o_quote := str(o_prof.get("quote", "")).strip_edges()
			var o_tags: Array = o_prof.get("archetype_tags", [])
			var tags_valid := (not o_tags.is_empty())
			for tv38 in o_tags:
				if str(tv38).strip_edges().is_empty():
					tags_valid = false
			var o_stats: Dictionary = o_prof.get("stats", {})
			var stats_valid := true
			for sk38 in ["accuracy", "offense", "position", "defense"]:
				if not o_stats.has(sk38):
					stats_valid = false
				else:
					var sv38 := int(o_stats[sk38])
					if sv38 < 1 or sv38 > 100:
						stats_valid = false
			if o_exprs.size() != 6 or o_lines.size() != 19 or o_quote.is_empty() or not tags_valid or not stats_valid:
				roster_schema_ok = false
				schema_fail_notes.append("%s(e=%d,l=%d,q=%s,t=%s,s=%s)" % [
					oid, o_exprs.size(), o_lines.size(), str(not o_quote.is_empty()), str(tags_valid), str(stats_valid)
				])
			for expr_name38 in ["idle", "focus", "taunt", "smug", "tilted", "rage"]:
				var imp_txt := FileAccess.get_file_as_string("res://assets/textures/portraits/%s/%s.png.import" % [oid, expr_name38])
				if imp_txt.contains("compress/mode=2") and imp_txt.contains("mipmaps/generate=true"):
					expr_vram_ok_cnt += 1
				else:
					schema_fail_notes.append("vram:%s/%s" % [oid, expr_name38])
			var depth_imp_txt := FileAccess.get_file_as_string("res://assets/textures/portraits/%s/depth.png.import" % oid)
			if depth_imp_txt.contains("compress/mode=0"):
				depth_lossless_ok_cnt += 1
			else:
				schema_fail_notes.append("depth:%s" % oid)

		var s38_missing := 0
		var s38_emojis := 0
		var s38_samples: Array[String] = []
		var s38_ui_batches: Array = [
			OpponentCatalog.get_all_ui_strings(),
			TourCatalog.get_all_ui_strings(),
			TourSelectModal.get_all_static_ui_strings(),
			PreMatchModal.get_all_static_ui_strings(),
		]
		for batch38 in s38_ui_batches:
			for ui_str38 in (batch38 as Array):
				var s_txt := str(ui_str38)
				for mc38 in UiFont.find_missing_chars(s_txt):
					s38_missing += 1
					if s38_samples.size() < 8:
						s38_samples.append(str(mc38))
				s38_emojis += _count_disallowed_emojis(s_txt)
		for fp38 in [
			"res://scripts/rules/opponent_catalog.gd",
			"res://scripts/rules/tour_catalog.gd",
			"res://scripts/presentation/opponent_portrait_widget.gd",
			"res://scripts/presentation/tour_select_modal.gd",
			"res://scripts/presentation/pre_match_modal.gd",
		]:
			var src38 := FileAccess.get_file_as_string(fp38)
			for mc38f in UiFont.find_missing_chars(src38):
				s38_missing += 1
				if s38_samples.size() < 8:
					s38_samples.append(str(mc38f))
			s38_emojis += _count_disallowed_emojis(src38)
		_assert_true(
			roster_schema_ok
			and total_lines38 == 95
			and s38_missing == 0
			and s38_emojis == 0
			and expr_vram_ok_cnt == 30
			and depth_lossless_ok_cnt == 5,
			"38a 5-opponent roster schema, zero-tofu/emoji & 30+5 portrait .import (opps=%d, lines=%d/95, miss=%d, emj=%d, expr_vram=%d/30, depth=%d/5, notes=%s, samp=%s)" % [
				all_opps38.size(), total_lines38, s38_missing, s38_emojis,
				expr_vram_ok_cnt, depth_lossless_ok_cnt, ",".join(schema_fail_notes), ",".join(s38_samples)
			]
		)

		# 38b. VoiceManager loads all 95/95 opponent clips (19/19 each) + keeps 89/89 base clips intact + routes all 9 events with anti-repeat across all 5 opponents.
		var base_loaded38: int = _pending_root.voice.get_loaded_sample_count()
		var base_expected38: int = _pending_root.voice.get_expected_sample_count()
		var total_opp_loaded38 := 0
		var total_opp_missing38 := 0
		var per_opp_19_ok := true
		var all_9_events_ok := true
		var anti_repeat_ok := true
		var voice_fail_notes: Array[String] = []
		var s38_events: Array[String] = [
			"start", "idle_taunt", "ai_turn", "ai_pot", "ai_miss",
			"player_foul", "player_great", "win_ai", "win_player"
		]
		var s38_multi_events: Array[String] = [
			"start", "idle_taunt", "ai_turn", "ai_pot", "ai_miss", "player_foul", "player_great"
		]
		for r_entry in expected_roster38:
			var oid: String = str(r_entry["id"])
			var pfx: String = str(r_entry["prefix"])
			var ld_cnt: int = _pending_root.voice.get_opponent_loaded_count(oid)
			var miss_arr: Array[String] = _pending_root.voice.get_opponent_missing_samples(oid)
			total_opp_loaded38 += ld_cnt
			total_opp_missing38 += miss_arr.size()
			if ld_cnt != 19 or not miss_arr.is_empty():
				per_opp_19_ok = false
				voice_fail_notes.append("%s:%d/19(m=%d)" % [oid, ld_cnt, miss_arr.size()])
			for ev38 in s38_events:
				var ev_info: Dictionary = _pending_root.voice.play_opponent_event(oid, ev38, false)
				var ev_cid := str(ev_info.get("id", ""))
				if ev_info.is_empty() or not bool(ev_info.get("played", false)) or str(ev_info.get("subtitle", "")).is_empty() or not ev_cid.begins_with(pfx):
					all_9_events_ok = false
					voice_fail_notes.append("ev:%s/%s" % [oid, ev38])
			for multi_ev38 in s38_multi_events:
				var pick_a := str(_pending_root.voice.play_opponent_event(oid, multi_ev38, false).get("id", ""))
				var pick_b := str(_pending_root.voice.play_opponent_event(oid, multi_ev38, false).get("id", ""))
				if pick_a.is_empty() or pick_b.is_empty() or pick_a == pick_b:
					anti_repeat_ok = false
					voice_fail_notes.append("rep:%s/%s(%s)" % [oid, multi_ev38, pick_a])
		_assert_true(
			total_opp_loaded38 == 95 and total_opp_missing38 == 0 and per_opp_19_ok
			and base_loaded38 == 89 and base_expected38 == 89
			and all_9_events_ok and anti_repeat_ok,
			"38b VoiceManager 95/95 opponent clips + 89/89 base + 9-event anti-repeat across all 5 opponents (opp=%d/95, miss=%d, base=%d/%d, ev9=%s, norep=%s, notes=%s)" % [
				total_opp_loaded38, total_opp_missing38, base_loaded38, base_expected38,
				str(all_9_events_ok), str(anti_repeat_ok), ",".join(voice_fail_notes)
			]
		)

		# 38c. Stage 1 AiPlayer empirical pot rate on club_casual (91mm) across 12 playable open/medium layouts >= 55%.
		var st1_meta38: Dictionary = TourCatalog.get_station("tour_1_casual")
		_pending_root.start_tour_station("tour_1_casual")
		var ai38 := AiPlayer.new()
		ai38.set_seed(3801)
		var r38: float = _pending_root.sim_bridge.get_ball_radius()
		var s38_layouts: Array[Dictionary] = [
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
		var s38_pots := 0
		var s38_trials := s38_layouts.size()
		for lay38 in s38_layouts:
			var pk2: Vector2 = lay38["pk"]
			var ob2: Vector2 = pk2 + (lay38["ob_off"] as Vector2)
			var to_pk := (pk2 - ob2).normalized()
			var shot_dir := to_pk.rotated(deg_to_rad(float(lay38["cut_deg"])))
			var cue2 := ob2 - shot_dir * float(lay38["dist"])
			cue2.x = clampf(cue2.x, -1.12, 1.12)
			cue2.y = clampf(cue2.y, -0.50, 0.50)
			var st_lay := _mk_rack_state([2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15])
			for bi38 in range((st_lay["balls"] as Array).size()):
				var bd38: Dictionary = (st_lay["balls"] as Array)[bi38]
				match int(bd38.get("id", -1)):
					0:
						bd38["pos"] = [cue2.x, r38, cue2.y]
						bd38["state"] = "stationary"
					1:
						bd38["pos"] = [ob2.x, r38, ob2.y]
						bd38["state"] = "stationary"
					8:
						var e_x := -0.85 if ob2.x > 0.0 else 0.85
						var e_z := 0.42 if ob2.y < 0.0 else -0.42
						bd38["pos"] = [e_x, r38, e_z]
						bd38["state"] = "stationary"
			var snap38 := {
				"current_turn": MatchMode.Side.AI,
				"ai_group": MatchMode.Group.SOLIDS,
				"player_group": MatchMode.Group.STRIPES,
				"table_open": false,
				"is_break_shot": false,
				"ball_in_hand_required": false,
				"ai_remaining_ids": [1],
				"player_remaining_ids": [9],
			}
			ai38.begin_think(_pending_root.sim_bridge, st_lay, snap38, "easy", st1_meta38.get("ai_style_profile", {}))
			while not ai38.step_think(64):
				pass
			var plan38 := ai38.get_result()
			var sim38: Dictionary = _pending_root.sim_bridge.simulate_shot(st_lay, plan38.get("shot_input", {}))
			var potted_1 := false
			var scratched_0 := false
			for ev_s38 in sim38.get("events", []):
				if ev_s38 is Dictionary and str((ev_s38 as Dictionary).get("type", "")) == "ball_pocketed":
					var b_id38 := int((ev_s38 as Dictionary).get("ball_a", -1))
					if b_id38 == 1:
						potted_1 = true
					elif b_id38 == 0:
						scratched_0 = true
			if potted_1 and not scratched_0:
				s38_pots += 1
		var s38_pot_rate := float(s38_pots) / float(maxi(1, s38_trials))
		_assert_true(
			s38_pot_rate >= 0.55,
			"38c Stage 1 AiPlayer empirical pot rate on club_casual >= 55%% (potted=%d/%d = %.1f%%)" % [
				s38_pots, s38_trials, s38_pot_rate * 100.0
			]
		)

		# 38d. ALL 5 Tour stations hide 3D Coach (surviving GraphicsManager.apply_all), activate matching OpponentPortraitWidget
		#      with 7 textures, play matching t<1..5>_start_* (never pve_start_*), show non-empty speech bubble, & set coach pos to ZERO.
		#      Also verify Stage 1 live reactions (ai_pot, ai_miss, idle_taunt, win_player).
		var gset38 := GraphicsSettings.new()
		gset38.show_coach_avatar = true
		var all5_tour_ok := true
		var tour5_fail_notes: Array[String] = []
		var st1_reactions_ok := false
		for r_entry in expected_roster38:
			var st_id: String = str(r_entry["station"])
			var oid: String = str(r_entry["id"])
			var pfx: String = str(r_entry["prefix"])
			var disp_name: String = str(r_entry["name"])
			_pending_root.voice.last_played_id = ""
			var st_started: bool = _pending_root.start_tour_station(st_id)
			var coach_hid: bool = (
				_pending_root.coach_avatar.is_mode_hidden()
				and not _pending_root.coach_avatar.is_effectively_enabled()
			)
			_pending_root.graphics_mgr.apply_all(gset38)
			var coach_hid_after_gfx: bool = (
				_pending_root.coach_avatar.is_mode_hidden()
				and not _pending_root.coach_avatar.is_effectively_enabled()
			)
			var p_dbg38: Dictionary = _pending_root.opponent_portrait.get_debug_state()
			var port_ok: bool = (
				_pending_root.opponent_portrait.is_portrait_visible()
				and str(p_dbg38.get("opponent_id", "")) == oid
				and int(p_dbg38.get("loaded_textures", 0)) == 7
				and not str(p_dbg38.get("speech_text", "")).is_empty()
			)
			var start_v_ok: bool = (
				_pending_root.voice.last_played_id.begins_with("%s:%sstart_" % [oid, pfx])
				and not _pending_root.voice.last_played_id.begins_with("pve_start_")
			)
			var pos_zero_ok: bool = (_pending_root._get_coach_world_pos() == Vector3.ZERO)
			var hud_title_ok: bool = (
				_pending_root.hud._match_ai_title_lbl != null
				and _pending_root.hud._match_ai_title_lbl.text.contains(disp_name)
				and not _pending_root.hud._match_ai_title_lbl.text.contains("小妹")
			)
			if not (st_started and coach_hid and coach_hid_after_gfx and port_ok and start_v_ok and pos_zero_ok and hud_title_ok):
				all5_tour_ok = false
				tour5_fail_notes.append("%s(s=%s,c=%s/%s,p=%s[%s:%d],v=%s[%s],z=%s,h=%s)" % [
					st_id, str(st_started), str(coach_hid), str(coach_hid_after_gfx),
					str(port_ok), str(p_dbg38.get("opponent_id", "")), int(p_dbg38.get("loaded_textures", 0)),
					str(start_v_ok), _pending_root.voice.last_played_id, str(pos_zero_ok), str(hud_title_ok)
				])
			if st_id == "tour_1_casual":
				var ev_pot_ok: bool = _pending_root._play_tour_opponent_event("ai_pot", true, "smug", 4.2)
				var expr_pot_ok: bool = (
					_pending_root.opponent_portrait.get_current_expression() == "smug"
					and _pending_root.voice.last_played_id.begins_with("tour_1_huangmao:t1_pot_")
				)
				var ev_miss_ok: bool = _pending_root._play_tour_opponent_event("ai_miss", false, "rage", 4.6)
				var expr_miss_ok: bool = (
					_pending_root.opponent_portrait.get_current_expression() in ["rage", "tilted"]
					and _pending_root.voice.last_played_id.begins_with("tour_1_huangmao:t1_miss_")
				)
				var ev_taunt_ok: bool = _pending_root._play_tour_opponent_event("idle_taunt", false, "taunt", 4.5)
				var expr_taunt_ok: bool = (
					_pending_root.opponent_portrait.get_current_expression() == "taunt"
					and _pending_root.voice.last_played_id.begins_with("tour_1_huangmao:t1_taunt_")
				)
				var ev_winp_ok: bool = _pending_root._play_tour_opponent_event("win_player", false, "rage", 5.0)
				var expr_winp_ok: bool = (
					_pending_root.opponent_portrait.get_current_expression() == "rage"
					and _pending_root.voice.last_played_id == "tour_1_huangmao:t1_lose"
				)
				st1_reactions_ok = (
					ev_pot_ok and expr_pot_ok and ev_miss_ok and expr_miss_ok
					and ev_taunt_ok and expr_taunt_ok and ev_winp_ok and expr_winp_ok
				)
		_assert_true(
			all5_tour_ok and st1_reactions_ok,
			"38d All 5 Tour stations hide Coach, activate 7-tex live portrait & t1..t5 voices + Stage 1 reactions (all5=%s, st1_rx=%s, notes=%s)" % [
				str(all5_tour_ok), str(st1_reactions_ok), ",".join(tour5_fail_notes)
			]
		)

		# 38e. TourSelectModal renders 5 station cards with opponent portrait TextureRects & 4-stat bars;
		#      PreMatchModal shows opponent avatar panel for Tour stations and hides it for Custom PVE & Ghost.
		_pending_root.open_tour_select_modal(0)
		var ts_open38: bool = _pending_root.tour_select_modal.is_open()
		var ts_cards38: Array = _pending_root.tour_select_modal._tour_list.get_children()
		var ts_5_cards_ok: bool = (ts_cards38.size() == 5)
		var ts_portraits_ok_cnt := 0
		var ts_stats_ok_cnt := 0
		for card_n38 in ts_cards38:
			var has_portrait_tr := false
			var found_stat_labels: Dictionary = {}
			var c_stack: Array[Node] = [card_n38]
			while not c_stack.is_empty():
				var cn: Node = c_stack.pop_back()
				if cn is TextureRect and (cn as TextureRect).texture != null:
					has_portrait_tr = true
				elif cn is Label:
					var lt := (cn as Label).text
					if lt in ["准度", "进攻", "走位", "防守"]:
						found_stat_labels[lt] = true
				for c_ch in cn.get_children():
					c_stack.append(c_ch)
			if has_portrait_tr:
				ts_portraits_ok_cnt += 1
			if found_stat_labels.size() == 4:
				ts_stats_ok_cnt += 1
		_pending_root.tour_select_modal.close_modal()

		var pm_tour_opened: bool = _pending_root.open_pre_match_for_tour("tour_2_xingpai")
		var pm_tour_panel_vis: bool = (
			_pending_root.pre_match_modal.is_open()
			and _pending_root.pre_match_modal._opp_card_panel.visible
			and _pending_root.pre_match_modal._opp_name_lbl.text == "苏晚晴"
			and _pending_root.pre_match_modal._opp_stats_grid.get_child_count() == 4
		)
		var pm_tour_has_avatar_tex := false
		for av_ch in _pending_root.pre_match_modal._opp_avatar_holder.get_children():
			if av_ch is TextureRect and (av_ch as TextureRect).texture != null:
				pm_tour_has_avatar_tex = true

		var pm_pve_opened: bool = _pending_root.open_pre_match_for_custom_pve({
			"table_id": "xingpai_pro",
			"difficulty": "medium",
			"race_to": 2,
			"allow_top_down": true,
		})
		var pm_pve_panel_hidden: bool = (
			_pending_root.pre_match_modal.is_open()
			and not _pending_root.pre_match_modal._opp_card_panel.visible
		)

		_pending_root.pre_match_modal.open_for_ghost({
			"sub_mode": GhostChallengeMode.GhostSubMode.CERTIFIED,
			"table_id": "xingpai_pro",
			"ball_count": 5,
			"race_to": 3,
		})
		var pm_ghost_panel_hidden: bool = (
			_pending_root.pre_match_modal.is_open()
			and not _pending_root.pre_match_modal._opp_card_panel.visible
		)
		_pending_root.pre_match_modal.close_modal()

		_assert_true(
			ts_open38 and ts_5_cards_ok and ts_portraits_ok_cnt == 5 and ts_stats_ok_cnt == 5
			and pm_tour_opened and pm_tour_panel_vis and pm_tour_has_avatar_tex
			and pm_pve_opened and pm_pve_panel_hidden and pm_ghost_panel_hidden,
			"38e TourSelectModal 5 portraits+4-stat bars & PreMatchModal Tour/PVE/Ghost avatar toggle (ts=%s/%d/p=%d/s=%d, pm_tour=%s/%s/tex=%s, pm_pve_hid=%s, pm_ghost_hid=%s)" % [
				str(ts_open38), ts_cards38.size(), ts_portraits_ok_cnt, ts_stats_ok_cnt,
				str(pm_tour_opened), str(pm_tour_panel_vis), str(pm_tour_has_avatar_tex),
				str(pm_pve_panel_hidden), str(pm_ghost_panel_hidden)
			]
		)

		# 38f. Returning to Free Play, Tutorial Challenge, Custom PVE, LAN PVP, and Main Menu restores 3D Coach & hides portrait.
		_pending_root.enter_free_play()
		var fp_ok38: bool = (not _pending_root.coach_avatar.is_mode_hidden() and not _pending_root.opponent_portrait.is_portrait_visible())

		_pending_root.start_challenge_stage(0, false)
		var ch_ok38: bool = (not _pending_root.coach_avatar.is_mode_hidden() and not _pending_root.opponent_portrait.is_portrait_visible())

		_pending_root.voice.last_played_id = ""
		_pending_root.enter_pve_match("medium")
		var custom_pve_ok38: bool = (
			not _pending_root.coach_avatar.is_mode_hidden()
			and not _pending_root.opponent_portrait.is_portrait_visible()
			and _pending_root.voice.last_played_id == "pve_start_medium"
		)

		_pending_root.enter_lan_pvp_match({
			"host_name": "Host38",
			"guest_name": "Guest38",
			"starter_side": MatchMode.SIDE_HOST,
			"race_to": 1,
		})
		var lan_ok38: bool = (not _pending_root.coach_avatar.is_mode_hidden() and not _pending_root.opponent_portrait.is_portrait_visible())

		_pending_root.enter_main_menu()
		var menu_ok38: bool = (not _pending_root.coach_avatar.is_mode_hidden() and not _pending_root.opponent_portrait.is_portrait_visible())

		_pending_root.voice.set_voice_settings(
			bool(saved_v_cfg38.get("enabled", true)),
			float(saved_v_cfg38.get("volume", 1.0)),
			str(saved_v_cfg38.get("space", "hall"))
		)
		_pending_root.graphics_mgr.apply_all(_pending_root.graphics_settings)
		_pending_root.progress_store = orig_store38
		s38_store.clear_all(true)

		_assert_true(
			fp_ok38 and ch_ok38 and custom_pve_ok38 and lan_ok38 and menu_ok38,
			"38f Non-tour modes restore 3D Coach & hide opponent portrait (fp=%s, ch=%s, pve=%s, lan=%s, menu=%s)" % [
				str(fp_ok38), str(ch_ok38), str(custom_pve_ok38), str(lan_ok38), str(menu_ok38)
			]
		)

		# ------------------------------------------------------------------
		# 39. v1.4.0 Full Bus Integration Regression Gate
		# ------------------------------------------------------------------
		print("--- Section 39: v1.4.0 Full Bus Integration Regression Gate ---")
		var orig_store39: ProgressStore = _pending_root.progress_store
		var s39_store := ProgressStore.new("user://test_progress_s39_v140.json")
		s39_store.clear_all(true)
		_pending_root.progress_store = s39_store

		# 39a. MobileUiTheme 32 icons + 2 street textures + Zero-Tofu & Zero-Emoji across all v1.4.0 strings/scripts.
		var icons_ok39 := 0
		for ic_name39 in MobileUiTheme.ICON_NAMES:
			if MobileUiTheme.get_icon(ic_name39) != null:
				icons_ok39 += 1
		var tex_half39: Texture2D = load("res://assets/textures/ui/street_halftone.png") as Texture2D
		var tex_haz39: Texture2D = load("res://assets/textures/ui/street_hazard_strip.png") as Texture2D
		var s39_missing := 0
		var s39_emojis := 0
		var s39_samples: Array[String] = []
		var s39_ui_strings: Array[String] = []
		for u_nr in NeonRushMode.get_all_ui_strings():
			s39_ui_strings.append(u_nr)
		if _pending_root.neon_rush_hud != null:
			for u_nh in _pending_root.neon_rush_hud.collect_all_ui_texts():
				s39_ui_strings.append(u_nh)
		for qc_p in LanProtocol.get_quick_chat_presets():
			s39_ui_strings.append(str((qc_p as Dictionary).get("text", "")))
		for g_ent in BilliardGlossary.get_all_entries():
			var gd39 := g_ent as Dictionary
			for gk39 in ["short_title", "title", "slang", "plain_meaning", "physics_deep_dive", "real_table_tip"]:
				s39_ui_strings.append(str(gd39.get(gk39, "")))
		for d_id39 in WeaknessDrillCatalog.ARCHETYPE_ORDER:
			var dd39 := WeaknessDrillCatalog.get_archetype_def(d_id39)
			for dk39 in ["title", "diagnosis", "desc", "drill_title", "coaching_tip"]:
				s39_ui_strings.append(str(dd39.get(dk39, "")))
		for s_txt39 in s39_ui_strings:
			for mc39 in UiFont.find_missing_chars(s_txt39):
				s39_missing += 1
				if s39_samples.size() < 8:
					s39_samples.append(str(mc39))
			s39_emojis += _count_disallowed_emojis(s_txt39)
		for fp39 in [
			"res://scripts/core/mobile_ui_theme.gd",
			"res://scripts/presentation/venue_environment_builder.gd",
			"res://scripts/rules/neon_rush_mode.gd",
			"res://scripts/presentation/neon_rush_hud.gd",
			"res://scripts/rules/session_rule_policy.gd",
			"res://scripts/rules/weakness_drill_catalog.gd",
			"res://scripts/rules/billiard_glossary.gd",
		]:
			var src39 := FileAccess.get_file_as_string(fp39)
			for mc39f in UiFont.find_missing_chars(src39):
				s39_missing += 1
				if s39_samples.size() < 8:
					s39_samples.append(str(mc39f))
			s39_emojis += _count_disallowed_emojis(src39)
		_assert_true(
			MobileUiTheme.ICON_NAMES.size() == 32 and icons_ok39 == 32
			and tex_half39 != null and tex_haz39 != null
			and s39_missing == 0 and s39_emojis == 0,
			"39a MobileUiTheme 32/32 icons + 2 textures + Zero-Tofu/Zero-Emoji (icons=%d/32, half=%s, haz=%s, miss=%d, emj=%d, samp=%s)" % [
				icons_ok39, str(tex_half39 != null), str(tex_haz39 != null), s39_missing, s39_emojis, ",".join(s39_samples)
			]
		)

		# 39b. TableBuilder 5-station 3D venues (tour_1..tour_5), 0 added shadow lights, 0 GPUParticles3D,
		#      overhead fixture TOP_DOWN visibility, mobile lobby coach hide + zero modal ghosting, and AI 5-style wiring.
		var base_shadow_lights39: int = _pending_root.table_builder.get_shadow_casting_light_count()
		var venues_ok39 := true
		var venue_shadow_ok39 := true
		var venue_gpu39 := 0
		var tour_st_ids39: Array[String] = TourCatalog.STATION_ORDER
		var expected_v39: Array[String] = ["tour_1", "tour_2", "tour_3", "tour_4", "tour_5"]
		for vi39 in range(tour_st_ids39.size()):
			_pending_root.start_tour_station(tour_st_ids39[vi39])
			if _pending_root.table_builder.get_venue_theme() != expected_v39[vi39]:
				venues_ok39 = false
			if _pending_root.table_builder.get_shadow_casting_light_count() > base_shadow_lights39:
				venue_shadow_ok39 = false
			var lounge_n39: Node = _pending_root.table_builder.get_node_or_null("LoungeEnclosure")
			var canopy_n39: Node = _pending_root.table_builder.get_node_or_null("OverheadCanopy")
			for sub_root39 in [lounge_n39, canopy_n39]:
				if sub_root39 == null:
					continue
				var v_stack39: Array[Node] = [sub_root39]
				while not v_stack39.is_empty():
					var vn39: Node = v_stack39.pop_back()
					if vn39 is GPUParticles3D:
						venue_gpu39 += 1
					if vn39 is Light3D:
						venue_shadow_ok39 = false
					for vch39 in vn39.get_children():
						v_stack39.append(vch39)
		# Verify Station 4 AI personality wiring passes tour_station_id / Zhou Ye's high snooker_weight.
		_pending_root.start_tour_station("tour_4_vintage_nap")
		_pending_root._begin_ai_turn()
		var ai_s4_style39: Dictionary = _pending_root.ai_player.get_opponent_style()
		var ai_style_wired39: bool = float(ai_s4_style39.get("snooker_weight", 0.0)) >= 1.50

		# Verify overhead fixture TOP_DOWN toggle.
		_pending_root.enter_free_play()
		_pending_root._on_hud_action("cam_top_down")
		var ov_hid_td39: bool = not _pending_root.table_builder.is_overhead_fixture_visible()
		_pending_root._on_hud_action("cam_aim")
		var ov_vis_aim39: bool = _pending_root.table_builder.is_overhead_fixture_visible()
		_pending_root.table_builder.set_overhead_fixture_visible(false)
		var ov_set_f39: bool = not _pending_root.table_builder.is_overhead_fixture_visible()
		_pending_root.table_builder.set_overhead_fixture_visible(true)
		var ov_set_t39: bool = _pending_root.table_builder.is_overhead_fixture_visible()

		# Verify mobile lobby coach hiding + zero modal ghosting + restore on desktop/gameplay.
		_pending_root.set_mobile_mode(true)
		_pending_root.enter_main_menu()
		var mob_menu_coach_hid39: bool = _pending_root.coach_avatar.is_mode_hidden()
		_pending_root.open_tour_select_modal(0)
		var mob_modal_no_ghost39: bool = not _pending_root.menu_ctrl.visible
		_pending_root.tour_select_modal.close_modal()
		var mob_menu_restored39: bool = _pending_root.menu_ctrl.visible
		_pending_root.enter_free_play()
		var mob_fp_coach_vis39: bool = not _pending_root.coach_avatar.is_mode_hidden()
		_pending_root.set_mobile_mode(false)
		_pending_root.enter_main_menu()
		var desk_menu_coach_vis39: bool = not _pending_root.coach_avatar.is_mode_hidden()

		_assert_true(
			venues_ok39 and venue_shadow_ok39 and venue_gpu39 == 0
			and ov_hid_td39 and ov_vis_aim39 and ov_set_f39 and ov_set_t39
			and ai_style_wired39
			and mob_menu_coach_hid39 and mob_modal_no_ghost39 and mob_menu_restored39
			and mob_fp_coach_vis39 and desk_menu_coach_vis39,
			"39b 5-station venues, overhead TOP_DOWN hide, AI 5-style wiring & mobile lobby coach/anti-ghost (v=%s, sh=%s, gpu=%d, ov=%s/%s/%s/%s, ai=%.2f, mob=%s/%s/%s/%s/%s)" % [
				str(venues_ok39), str(venue_shadow_ok39), venue_gpu39,
				str(ov_hid_td39), str(ov_vis_aim39), str(ov_set_f39), str(ov_set_t39),
				float(ai_s4_style39.get("snooker_weight", 0.0)),
				str(mob_menu_coach_hid39), str(mob_modal_no_ghost39), str(mob_menu_restored39),
				str(mob_fp_coach_vis39), str(desk_menu_coach_vis39)
			]
		)

		# 39c. Neon Rush 90s end-to-end: start, tick, pot bonus, rack clear, countdown tick, timeout record & clean exit.
		_pending_root.enter_neon_rush(3901)
		var nr_started39: bool = (
			_pending_root.app_mode == _pending_root.AppMode.NEON_RUSH
			and _pending_root.neon_rush_mode.is_active()
			and _pending_root.neon_rush_hud != null
			and _pending_root.neon_rush_hud.is_rush_active()
			and _pending_root.coach_avatar.is_mode_hidden()
			and _pending_root.table_builder.get_venue_theme() == "tour_3"
			and str(_pending_root.get_active_rule_policy().get("policy_id", "")) == "neon_rush"
			and is_equal_approx(_pending_root.neon_rush_mode.time_left, 90.0)
		)
		# Tick 1.5s while aiming (decreases timer) and 1.0s while moving (pauses timer).
		_pending_root._process(1.5)
		var nr_tick_aim_ok39: bool = absf(_pending_root.neon_rush_mode.time_left - 88.5) < 0.05
		var nr_t_before_move39: float = _pending_root.neon_rush_mode.time_left
		_pending_root.neon_rush_mode.tick(1.0, true)
		var nr_tick_pause_ok39: bool = absf(_pending_root.neon_rush_mode.time_left - nr_t_before_move39) < 0.001

		# Simulate potting 1 object ball (+3.0s bonus) then clearing the rest of rack 1 (+10.0s rack clear -> rack 2).
		var nr_balls_r1: Array = (_pending_root.current_state.get("balls", []) as Array).duplicate(true)
		var nr_obj_ids39: Array[int] = []
		for nb39 in nr_balls_r1:
			if nb39 is Dictionary and int((nb39 as Dictionary).get("id", -1)) > 0:
				nr_obj_ids39.append(int((nb39 as Dictionary).get("id", -1)))
		var first_pot_id39: int = nr_obj_ids39[0] if not nr_obj_ids39.is_empty() else 1
		var after_pot1_balls39: Array = []
		for nb39 in nr_balls_r1:
			var d39 := (nb39 as Dictionary).duplicate(true)
			if int(d39.get("id", -1)) == first_pot_id39:
				d39["state"] = "pocketed"
			after_pot1_balls39.append(d39)
		var pot1_sum39 := _mk_summary(first_pot_id39, [first_pot_id39], [])
		pot1_sum39["final_state"] = {"balls": after_pot1_balls39}
		var t_pre_pot1: float = _pending_root.neon_rush_mode.time_left
		_pending_root._handle_neon_rush_shot_finished(pot1_sum39)
		var nr_pot_bonus_ok39: bool = (
			_pending_root.neon_rush_mode.score >= 100
			and _pending_root.neon_rush_mode.time_left > t_pre_pot1 + 2.5
			and _pending_root.audio.last_ui_sfx_id == "rush_bonus"
			and not _pending_root.neon_rush_hud.get_last_delta_text().is_empty()
		)

		# Clear all remaining object balls in rack 1 -> seamless rack 2 with 7 object balls + BIH available.
		var rem_ids39: Array = []
		var cleared_balls39: Array = []
		for nb39 in (_pending_root.current_state.get("balls", []) as Array):
			var d39 := (nb39 as Dictionary).duplicate(true)
			var bid39 := int(d39.get("id", -1))
			if bid39 > 0 and str(d39.get("state", "")) != "pocketed":
				rem_ids39.append(bid39)
				d39["state"] = "pocketed"
			cleared_balls39.append(d39)
		var clear_sum39 := _mk_summary(int(rem_ids39[0]) if not rem_ids39.is_empty() else 1, rem_ids39, [])
		clear_sum39["final_state"] = {"balls": cleared_balls39}
		_pending_root._handle_neon_rush_shot_finished(clear_sum39)
		var nr_rack_clear_ok39: bool = (
			_pending_root.neon_rush_mode.racks_cleared == 1
			and _pending_root.neon_rush_mode.rack_index == 2
			and _pending_root.neon_rush_mode.current_rack_ball_count == 7
			and _pending_root.neon_rush_mode.bih_available
		)

		# Cross final-10s boundary and expire timer -> urgent tick + record_neon_rush_result + result modal + unlock stinger.
		_pending_root.neon_rush_mode.time_left = 9.05
		_pending_root._process(0.10)
		var nr_urgent_tick_ok39: bool = (
			_pending_root.audio.last_ui_sfx_id == "rush_tick_urgent"
			and _pending_root.haptics.last_event_kind == "rush_countdown_urgent"
		)
		_pending_root.neon_rush_mode.time_left = 0.04
		_pending_root._process(0.10)
		var nr_stats39: Dictionary = s39_store.get_neon_rush_stats()
		var nr_finish_ok39: bool = (
			not _pending_root.neon_rush_mode.is_active()
			and _pending_root.neon_rush_hud.is_result_visible()
			and _pending_root.audio.last_ui_sfx_id == "ui_unlock_stinger"
			and int(nr_stats39.get("games_played", 0)) == 1
			and int(nr_stats39.get("best_score", 0)) == _pending_root.neon_rush_mode.score
		)

		# Exit to main menu -> zero Neon Rush residual state and venue restored.
		_pending_root.enter_main_menu()
		var nr_clean_exit39: bool = (
			_pending_root.app_mode == _pending_root.AppMode.MENU
			and not _pending_root.neon_rush_hud.is_rush_active()
			and not _pending_root.neon_rush_hud.is_result_visible()
			and not _pending_root.neon_rush_mode.is_active()
			and _pending_root.table_builder.get_venue_theme() == VenueEnvironmentBuilder.venue_id_for_table_id(_pending_root._active_table_id)
		)
		_assert_true(
			nr_started39 and nr_tick_aim_ok39 and nr_tick_pause_ok39
			and nr_pot_bonus_ok39 and nr_rack_clear_ok39 and nr_urgent_tick_ok39
			and nr_finish_ok39 and nr_clean_exit39,
			"39c Neon Rush 90s end-to-end (start=%s, tick=%s/%s, pot=%s, clear=%s, urg=%s, fin=%s, exit=%s)" % [
				str(nr_started39), str(nr_tick_aim_ok39), str(nr_tick_pause_ok39),
				str(nr_pot_bonus_ok39), str(nr_rack_clear_ok39), str(nr_urgent_tick_ok39),
				str(nr_finish_ok39), str(nr_clean_exit39)
			]
		)

		# 39d. CameraRig trauma shake, ProceduralAudio UI SFX, VfxManager pocket neon ring & full-tree GPUParticles3D == 0.
		_pending_root.enter_free_play()
		_pending_root.camera_rig.set_mode(CameraRig.Mode.AIM)
		_pending_root.camera_rig.add_trauma_shake(0.55, 0.22)
		var shake_added39: bool = _pending_root.camera_rig.get_trauma_shake_intensity() > 0.40
		for _sh_i in range(6):
			_pending_root.camera_rig._process(0.05)
		var shake_decayed39: bool = _pending_root.camera_rig.get_trauma_shake_intensity() <= 0.001
		_pending_root.camera_rig.set_mode(CameraRig.Mode.TOP_DOWN)
		_pending_root.camera_rig.add_trauma_shake(0.60, 0.22)
		var shake_td_suppressed39: bool = _pending_root.camera_rig.get_trauma_shake_intensity() <= 0.001
		_pending_root.camera_rig.set_mode(CameraRig.Mode.AIM)

		var ui_sfx_pre39: int = _pending_root.audio.total_ui_sfx_plays
		_pending_root.audio.play_ui_confirm()
		var ui_sfx_ok39: bool = (
			_pending_root.audio.total_ui_sfx_plays > ui_sfx_pre39
			and _pending_root.audio.last_ui_sfx_id == "ui_confirm"
		)

		var ring_pre39: int = _pending_root.vfx.total_pocket_ring_emissions
		var chalk_pre39: int = _pending_root.vfx.total_chalk_burst_emissions
		_pending_root.vfx.spawn_chalk_burst(Vector3(-0.6, 0.03, 0.0), Vector3(1.0, 0.0, 0.0), 0.80, 0.50)
		_pending_root.vfx.spawn_pocket_neon_ring(Vector3(1.27, 0.0, -0.635), "normal")
		_pending_root.vfx.spawn_pocket_neon_ring(Vector3(0.0, 0.0, -0.635), "skill")
		_pending_root.vfx.spawn_pocket_neon_ring(Vector3(1.27, 0.0, 0.635), "eight_ball")
		var vfx_street_ok39: bool = (
			_pending_root.vfx.total_chalk_burst_emissions == chalk_pre39 + 1
			and _pending_root.vfx.total_pocket_ring_emissions == ring_pre39 + 3
			and _pending_root.vfx.last_pocket_ring_tier == "eight_ball"
		)
		var full_tree_gpu39 := 0
		var s39_stack: Array[Node] = [_pending_root]
		while not s39_stack.is_empty():
			var n39: Node = s39_stack.pop_back()
			if n39 is GPUParticles3D:
				full_tree_gpu39 += 1
			for ch39 in n39.get_children():
				s39_stack.append(ch39)
		_assert_true(
			shake_added39 and shake_decayed39 and shake_td_suppressed39
			and ui_sfx_ok39 and vfx_street_ok39 and full_tree_gpu39 == 0,
			"39d Trauma shake, UI confirm SFX, street pocket rings/chalk & full-tree GPUParticles3D == 0 (sh=%s/%s/%s, sfx=%s, vfx=%s, gpu=%d)" % [
				str(shake_added39), str(shake_decayed39), str(shake_td_suppressed39),
				str(ui_sfx_ok39), str(vfx_street_ok39), full_tree_gpu39
			]
		)

		# 39e. Tactical comparison, WeaknessDrillCatalog (12), BilliardGlossary (36), LanProtocol quick-chat (8).
		var geom39: Dictionary = _pending_root.sim_bridge.get_table_geometry()
		var r39: float = _pending_root.sim_bridge.get_ball_radius()
		var tac_state39 := {
			"balls": [
				{"id": 0, "pos": [-0.25, r39, -0.30], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "stationary"},
				{"id": 1, "pos": [0.55, r39, -0.22], "vel": [0.0, 0.0, 0.0], "omega": [0.0, 0.0, 0.0], "quat": [0.0, 0.0, 0.0, 1.0], "state": "stationary"},
			]
		}
		var tac_in39 := {"cue_ball_id": 0, "aim_yaw": 0.12, "speed": 2.8, "tip_x": 0.0, "tip_y": 0.0, "elevation_deg": 2.0}
		var tac_sum39: Dictionary = _pending_root.sim_bridge.simulate_shot(tac_state39, tac_in39)
		var tac_rec39 := ShotAnalysis.build_record(tac_state39, tac_in39, tac_in39, tac_sum39, _pending_root.sim_bridge, geom39)
		_pending_root.sim_bridge.reset_preview_counts()
		var tac_cmp39 := ShotAnalysis.build_tactical_comparison(tac_rec39, _pending_root.sim_bridge, geom39)
		var tac_ok39: bool = (
			bool(tac_cmp39.get("valid", false))
			and (tac_cmp39.get("actual_pts", PackedVector3Array()) as PackedVector3Array).size() >= 2
			and (tac_cmp39.get("ideal_pts", PackedVector3Array()) as PackedVector3Array).size() >= 2
			and not str(tac_cmp39.get("advice", "")).is_empty()
			and _pending_root.sim_bridge.realtime_aim_preview_count == 0
		)
		var drills_ok39: bool = (WeaknessDrillCatalog.ARCHETYPE_ORDER.size() == 12)
		for d_id39 in WeaknessDrillCatalog.ARCHETYPE_ORDER:
			var d_built39 := WeaknessDrillCatalog.build_drill_state(d_id39, geom39)
			if (d_built39.get("balls", []) as Array).size() < 2:
				drills_ok39 = false
		var gloss_entries39 := BilliardGlossary.get_all_entries()
		var gloss_ids39: Dictionary = {}
		for ge39 in gloss_entries39:
			gloss_ids39[str((ge39 as Dictionary).get("id", ""))] = true
		var gloss_ok39: bool = (gloss_entries39.size() == 36 and gloss_ids39.size() == 36)
		var qc_presets39 := LanProtocol.get_quick_chat_presets()
		var qc_ok39: bool = (qc_presets39.size() == 8)
		for qcp39 in qc_presets39:
			var qval39 := LanProtocol.validate_quick_chat_payload({"preset_id": str((qcp39 as Dictionary).get("id", ""))})
			if not bool(qval39.get("ok", false)):
				qc_ok39 = false

		_pending_root.progress_store = orig_store39
		s39_store.clear_all(true)
		_pending_root.enter_main_menu()

		_assert_true(
			tac_ok39 and drills_ok39 and gloss_ok39 and qc_ok39,
			"39e Tactical comparison, 12 weakness drills, 36 glossary entries & 8 LAN quick-chat presets (tac=%s, drills=%s[%d], gloss=%s[%d], qc=%s[%d])" % [
				str(tac_ok39), str(drills_ok39), WeaknessDrillCatalog.ARCHETYPE_ORDER.size(),
				str(gloss_ok39), gloss_entries39.size(), str(qc_ok39), qc_presets39.size()
			]
		)

		# ------------------------------------------------------------------
		# 40. v1.4.1 Lobby Vocal OST Jukebox Regression Gate
		# ------------------------------------------------------------------
		print("--- Section 40: v1.4.1 Lobby Vocal OST Jukebox Regression Gate ---")
		var mm40: MusicManager = _pending_root.music
		var mc40: MenuController = _pending_root.menu_ctrl
		var sm40: SettingsMenu = _pending_root.settings_menu
		var gm40: GraphicsManager = _pending_root.graphics_mgr
		var gs40: GraphicsSettings = _pending_root.graphics_settings

		# 40a. Lobby vocal OGG asset loading (2/2 non-looping), zero regression on 4 lounge + 3 hot, and AppMode.MENU boot activation.
		var lobby_all_non_loop40 := (mm40._lobby_streams.size() == 2)
		for lst40 in mm40._lobby_streams:
			if lst40 == null or (lst40 is AudioStreamOggVorbis and (lst40 as AudioStreamOggVorbis).loop):
				lobby_all_non_loop40 = false
		_assert_true(
			mm40.loaded_lobby_track_count == 2
			and mm40.get_expected_lobby_track_count() == 2
			and mm40.get_missing_lobby_tracks().is_empty()
			and mm40.loaded_track_count == 4
			and mm40.loaded_hot_track_count == 3
			and lobby_all_non_loop40
			and _boot_lobby_vocal_active
			and _boot_lobby_track_id == "lobby_jianghu",
			"40a Lobby OST loaded 2/2 non-looping + Lounge 4 + Hot 3 zero regression + Menu boot vocal active (lobby=%d, lounge=%d, hot=%d, nonloop=%s, boot=%s/%s)" % [
				mm40.loaded_lobby_track_count, mm40.loaded_track_count, mm40.loaded_hot_track_count,
				str(lobby_all_non_loop40), str(_boot_lobby_vocal_active), _boot_lobby_track_id
			]
		)

		# 40b. Menu re-entry activation, idempotency, next_lobby_track() & MenuController jukebox pill sync.
		gs40.apply_preset("ultra")
		gs40.set_value("music_enabled", true)
		gs40.set_value("lobby_theme_mode", "both")
		gm40.apply_all(gs40)
		_pending_root.enter_main_menu()
		var enter_vocal_ok40: bool = (
			mm40.is_lobby_vocal_active()
			and str(mm40.get_current_track_info().get("id", "")) == "lobby_jianghu"
			and mc40.get_lobby_track_label_text() == "一杆惊江湖"
		)
		var sig40 := [0]
		var on_trk40 := func(_info: Dictionary) -> void: sig40[0] += 1
		mm40.track_changed.connect(on_trk40)
		mm40.set_lobby_mode(true) # idempotent call -> 0 extra track_changed emits
		var idemp_ok40: bool = (sig40[0] == 0)

		mc40.next_lobby_track_requested.emit()
		var skip1_ok40: bool = (
			sig40[0] == 1
			and mm40.is_lobby_vocal_active()
			and str(mm40.get_current_track_info().get("id", "")) == "lobby_memphis"
			and mc40.get_lobby_track_label_text() == "八方清台"
			and sm40._music_track_lbl.text == mm40.get_current_track_display()
			and _pending_root.audio.last_ui_sfx_id == "ui_tab"
		)
		var skip2_info40: Dictionary = mm40.next_lobby_track()
		var skip2_ok40: bool = (
			sig40[0] == 2
			and str(skip2_info40.get("id", "")) == "lobby_jianghu"
			and mc40.get_lobby_track_label_text() == "一杆惊江湖"
		)
		mm40.track_changed.disconnect(on_trk40)
		_assert_true(
			enter_vocal_ok40 and idemp_ok40 and skip1_ok40 and skip2_ok40,
			"40b Lobby vocal activation, idempotency, next_lobby_track() & MenuController pill sync (enter=%s, idemp=%s, skip1=%s, skip2=%s, lbl=%s)" % [
				str(enter_vocal_ok40), str(idemp_ok40), str(skip1_ok40), str(skip2_ok40), mc40.get_lobby_track_label_text()
			]
		)

		# 40c. Gameplay mode isolation (FREE_PLAY / PVE_MATCH / NEON_RUSH / CHALLENGE / GHOST) never plays vocal themes; enter_main_menu restores vocal.
		_pending_root.enter_free_play()
		var fp_iso40: bool = (not mm40.is_lobby_vocal_active() and int(mm40.get_current_track_info().get("tier", -1)) == 0)
		_pending_root.enter_main_menu()
		var back1_ok40: bool = mm40.is_lobby_vocal_active()

		_pending_root.start_tour_station("tour_1_casual")
		var pve_iso40: bool = (not mm40.is_lobby_vocal_active())
		_pending_root.enter_main_menu()
		var back2_ok40: bool = mm40.is_lobby_vocal_active()

		_pending_root.enter_neon_rush(4001)
		var rush_iso40: bool = (not mm40.is_lobby_vocal_active())

		_pending_root.start_challenge_stage(0, false)
		var chal_iso40: bool = (not mm40.is_lobby_vocal_active())

		_pending_root.start_ghost_run({"sub_mode": GhostChallengeMode.GhostSubMode.PRACTICE, "ball_count": 3})
		var ghost_iso40: bool = (not mm40.is_lobby_vocal_active())

		_pending_root.enter_main_menu()
		var back3_ok40: bool = mm40.is_lobby_vocal_active()
		_assert_true(
			fp_iso40 and back1_ok40 and pve_iso40 and back2_ok40 and rush_iso40 and chal_iso40 and ghost_iso40 and back3_ok40,
			"40c All gameplay modes exit lobby vocal into lounge jazz & enter_main_menu restores vocal (fp=%s, b1=%s, pve=%s, b2=%s, rush=%s, chal=%s, ghost=%s, b3=%s)" % [
				str(fp_iso40), str(back1_ok40), str(pve_iso40), str(back2_ok40),
				str(rush_iso40), str(chal_iso40), str(ghost_iso40), str(back3_ok40)
			]
		)

		# 40d. GraphicsSettings.lobby_theme_mode 4-mode switching, persistence, reload, legacy default & preset == 'ultra' isolation.
		gs40.apply_preset("ultra")
		var modes_ok40 := true
		gs40.set_value("lobby_theme_mode", "jianghu")
		gm40.apply_all(gs40)
		if gs40.preset != "ultra" or not mm40.is_lobby_vocal_active() or str(mm40.get_current_track_info().get("id", "")) != "lobby_jianghu":
			modes_ok40 = false
		gs40.set_value("lobby_theme_mode", "memphis")
		gm40.apply_all(gs40)
		if gs40.preset != "ultra" or not mm40.is_lobby_vocal_active() or str(mm40.get_current_track_info().get("id", "")) != "lobby_memphis" or mc40.get_lobby_track_label_text() != "八方清台":
			modes_ok40 = false
		gs40.set_value("lobby_theme_mode", "jazz")
		gm40.apply_all(gs40)
		var jazz_ok40: bool = (
			gs40.preset == "ultra"
			and not mm40.is_lobby_vocal_active()
			and mc40.get_lobby_track_label_text() == "爵士酒廊"
		)
		# Clicking next_lobby_track() from 'jazz' smoothly re-activates vocal track & emits track_changed.
		var sig_jazz40 := [0]
		var on_j40 := func(_info: Dictionary) -> void: sig_jazz40[0] += 1
		mm40.track_changed.connect(on_j40)
		var from_jazz_info40: Dictionary = mm40.next_lobby_track()
		mm40.track_changed.disconnect(on_j40)
		var jazz_skip_ok40: bool = (
			sig_jazz40[0] == 1
			and mm40.is_lobby_vocal_active()
			and str(from_jazz_info40.get("id", "")).begins_with("lobby_")
		)
		# Save & reload 'memphis' cleanly without polluting 'ultra' preset.
		gs40.set_value("lobby_theme_mode", "memphis")
		var saved40: bool = gs40.save_settings()
		var gs40_reload := GraphicsSettings.new(TEST_GFX_PATH)
		var reload_ok40: bool = (
			saved40
			and gs40_reload.lobby_theme_mode == "memphis"
			and gs40_reload.preset == "ultra"
		)
		# Legacy config without lobby_theme_mode defaults cleanly to 'both' and keeps 'ultra'.
		var gs40_legacy := GraphicsSettings.new(TEST_GFX_PATH + ".legacy")
		gs40_legacy.delete_file()
		gs40_legacy.from_dict({"version": 1, "preset": "ultra", "music_enabled": true})
		var legacy_ok40: bool = (gs40_legacy.lobby_theme_mode == "both" and gs40_legacy.preset == "ultra")
		gs40_legacy.delete_file()
		# Reset defaults restores 'both'.
		gs40.reset_defaults()
		var reset_ok40: bool = (gs40.lobby_theme_mode == "both")
		gm40.apply_all(gs40)
		var opt_btns40: Array = sm40._option_groups.get("lobby_theme_mode", [])
		_assert_true(
			modes_ok40 and jazz_ok40 and jazz_skip_ok40 and reload_ok40 and legacy_ok40 and reset_ok40 and opt_btns40.size() == 4,
			"40d lobby_theme_mode 4 modes, save/reload, legacy fallback, reset & preset=='ultra' isolation (modes=%s, jazz=%s, jskip=%s, reload=%s, leg=%s, rst=%s, btns=%d)" % [
				str(modes_ok40), str(jazz_ok40), str(jazz_skip_ok40), str(reload_ok40),
				str(legacy_ok40), str(reset_ok40), opt_btns40.size()
			]
		)

		# 40e. Zero-Tofu & Zero-Emoji audit across all new v1.4.1 Lobby Jukebox strings.
		var s40_missing := 0
		var s40_emojis := 0
		var s40_samples: Array[String] = []
		var s40_texts: Array[String] = [
			"大厅人声主题曲",
			"主菜单播放原创人声主题曲，进入对局自动平滑切回纯音乐爵士",
			"双曲轮播",
			"一杆惊江湖",
			"八方清台",
			"仅纯爵士",
			"爵士酒廊",
			"切歌",
		]
		for lt40 in MusicManager.LOBBY_TRACKS:
			s40_texts.append(str((lt40 as Dictionary).get("title_cn", "")))
			s40_texts.append(str((lt40 as Dictionary).get("short_cn", "")))
		for t40 in s40_texts:
			for mc_c40 in UiFont.find_missing_chars(t40):
				s40_missing += 1
				if s40_samples.size() < 8:
					s40_samples.append(str(mc_c40))
			s40_emojis += _count_disallowed_emojis(t40)
		_assert_true(
			s40_missing == 0 and s40_emojis == 0,
			"40e All v1.4.1 Lobby Jukebox UI & track strings have 0 missing glyphs & 0 emojis (miss=%d, emj=%d, samp=%s)" % [
				s40_missing, s40_emojis, ",".join(s40_samples)
			]
		)

		# 40f. Tour opponent dynamic naming (no hardcoded "小妹" leaks) & immediate voice preemption on miss.
		_pending_root.start_tour_station("tour_1_casual")
		var match40f: MatchMode = _pending_root.match_mode
		var snap40 := match40f.get_match_snapshot()
		var tour_name_ok: bool = (
			match40f.guest_name == "阿强"
			and str(snap40.get("opponent_name", "")) == "阿强"
			and match40f._side_label(MatchMode.Side.AI) == "阿强"
		)
		var lose_snap40 := snap40.duplicate(true)
		lose_snap40["winner_side"] = MatchMode.Side.AI
		lose_snap40["win_reason"] = "阿强稳稳收掉黑八，拿下本局！"
		_pending_root.menu_ctrl.show_match_result(lose_snap40, _pending_root.progress_store.get_pve_stats())
		var mres_hdr_ok: bool = (_pending_root.menu_ctrl._mres_right_hdr_lbl.text == "阿强")
		var mres_title_txt: String = _pending_root.menu_ctrl._mres_title_lbl.text
		var mres_title_ok: bool = (mres_title_txt.contains("阿强") and not mres_title_txt.contains("小妹"))
		var vm40: VoiceManager = _pending_root.voice
		vm40.stop_voice(0.0)
		vm40._voice_queue.clear()
		vm40._voice_queue.append("tour_1_huangmao:t1_pot_1")
		var miss_info40 := vm40.play_opponent_event("tour_1_huangmao", "ai_miss", false)
		var preempt_ok40: bool = (
			bool(miss_info40.get("played", false))
			and vm40.get_queue_size() == 0
			and vm40.last_played_id.begins_with("tour_1_huangmao:t1_miss_")
		)
		vm40._voice_queue.clear()
		vm40._voice_queue.append("tour_1_huangmao:t1_pot_1")
		var pot_info40 := vm40.play_opponent_event("tour_1_huangmao", "ai_pot", true)
		var no_stack_ok40: bool = (
			bool(pot_info40.get("played", false))
			and vm40.get_queue_size() == 0
		)
		# Verify exact miss-moment timing helper (jaw miss cuts right at bounce; legal pot & 8-ball never trigger early miss).
		match40f.is_break_shot = false
		_pending_root._ai_plan = {"shot_intent": "direct_pot"}
		var jaw_miss_t40: float = _pending_root._compute_ai_early_miss_time({
			"duration": 2.8,
			"potted_balls": [],
			"events": [
				{"type": "ball_ball", "ball_a": 0, "ball_b": 3, "time": 0.35},
				{"type": "ball_jaw", "ball_a": 3, "time": 0.80},
			],
		})
		var pot_no_miss_t40: float = _pending_root._compute_ai_early_miss_time({
			"duration": 2.2,
			"potted_balls": [3],
			"events": [
				{"type": "ball_ball", "ball_a": 0, "ball_b": 3, "time": 0.35},
				{"type": "ball_pocketed", "ball_a": 3, "time": 0.82},
			],
		})
		var eight_no_miss_t40: float = _pending_root._compute_ai_early_miss_time({
			"duration": 2.0,
			"potted_balls": [8],
			"events": [],
		})
		var early_miss_ok40: bool = (
			absf(jaw_miss_t40 - 0.92) < 0.02
			and pot_no_miss_t40 < 0.0
			and eight_no_miss_t40 < 0.0
		)
		_pending_root.enter_main_menu()
		_assert_true(
			tour_name_ok and mres_hdr_ok and mres_title_ok and preempt_ok40 and no_stack_ok40 and early_miss_ok40,
			"40f Tour opponent dynamic naming (no XiaoMei leak), immediate miss voice preemption & exact miss-moment trigger (name=%s, hdr=%s, title='%s', preempt=%s, nostack=%s, early_t=%.2f)" % [
				str(tour_name_ok), str(mres_hdr_ok), mres_title_txt, str(preempt_ok40), str(no_stack_ok40), jaw_miss_t40
			]
		)

		print("--- Section 41: v1.4.2 3D Cue Rack Showroom & Mobile PreMatch/Equipment Bus Gate ---")

		# 41a. CueRackShowroomModal mounted at layer 35, closed SubViewport UPDATE_DISABLED -> open UPDATE_ALWAYS, 0 shadow lights, 0 GPUParticles3D.
		var rack41: CueRackShowroomModal = _pending_root.cue_rack_showroom
		var rack_mounted41: bool = (rack41 != null and rack41.layer == 35 and not rack41.is_open())
		var rack_vp41: SubViewport = rack41.find_child("CueRackSubViewport", true, false) as SubViewport
		if rack_vp41 == null and rack41 != null:
			var vp_stack41: Array[Node] = [rack41]
			while not vp_stack41.is_empty():
				var cur_n: Node = vp_stack41.pop_back()
				if cur_n is SubViewport:
					rack_vp41 = cur_n as SubViewport
					break
				for ch_n in cur_n.get_children():
					vp_stack41.append(ch_n)
		var closed_disabled41: bool = (rack_vp41 != null and rack_vp41.render_target_update_mode == SubViewport.UPDATE_DISABLED)
		var rack_shadow_lights41 := 0
		var rack_shadow_meshes41 := 0
		var rack_gpu_p41 := 0
		if rack41 != null:
			var scan41: Array[Node] = [rack41]
			while not scan41.is_empty():
				var nd: Node = scan41.pop_back()
				if nd is Light3D and (nd as Light3D).shadow_enabled:
					rack_shadow_lights41 += 1
				elif nd is MeshInstance3D and (nd as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
					rack_shadow_meshes41 += 1
				elif nd is GPUParticles3D:
					rack_gpu_p41 += 1
				for ch in nd.get_children():
					scan41.append(ch)
		_assert_true(
			rack_mounted41 and closed_disabled41 and rack_shadow_lights41 == 0 and rack_shadow_meshes41 == 0 and rack_gpu_p41 == 0,
			"41a CueRackShowroomModal layer=35, closed UPDATE_DISABLED, 0 shadow lights, 0 shadow meshes, 0 GPUParticles3D (mnt=%s, dis=%s, sl=%d, sm=%d, gpu=%d)" % [
				str(rack_mounted41), str(closed_disabled41), rack_shadow_lights41, rack_shadow_meshes41, rack_gpu_p41
			]
		)

		# 41b. End-to-end PreMatchModal -> open_cue_rack_requested -> CueRackShowroomModal inspect/select -> loadout_confirmed -> PreMatchModal synced.
		_pending_root.open_pre_match_for_tour("tour_2_xingpai")
		var pm41: PreMatchModal = _pending_root.pre_match_modal
		pm41.open_cue_rack_requested.emit("maple_classic", "tip_medium", false, "", "战前出战选杆")
		var open_active41: bool = (
			rack41.is_open()
			and _pending_root._is_any_modal_open()
			and rack_vp41 != null
			and rack_vp41.render_target_update_mode == SubViewport.UPDATE_ALWAYS
		)
		rack41.select_cue("carbon_ld")
		rack41.select_tip("tip_soft")
		rack41.set_inspect_mode(true, "tip")
		rack41.set_inspect_zoom(1.45)
		rack41.rotate_inspect(0.5, 0.2)
		var inspect_ok41: bool = (
			rack41.is_inspect_mode()
			and rack41.get_inspect_part() == "tip"
			and absf(rack41.get_inspect_zoom() - 1.45) < 0.05
		)
		rack41.loadout_confirmed.emit("carbon_ld", "tip_soft")
		rack41.close_showroom()
		var pm_lo41 := pm41.get_current_loadout()
		var pm_synced41: bool = (
			str(pm_lo41.get("cue_id", "")) == "carbon_ld"
			and str(pm_lo41.get("tip_id", "")) == "tip_soft"
			and not rack41.is_open()
			and rack_vp41 != null
			and rack_vp41.render_target_update_mode == SubViewport.UPDATE_DISABLED
		)
		pm41.close_modal()
		_assert_true(
			open_active41 and inspect_ok41 and pm_synced41,
			"41b PreMatchModal <-> CueRackShowroomModal end-to-end open/inspect/confirm sync & auto-disable on close (open=%s, insp=%s, sync=%s)" % [
				str(open_active41), str(inspect_ok41), str(pm_synced41)
			]
		)

		# 41c. End-to-end EquipmentModal <-> CueRackShowroomModal sync + ESC closes showroom before EquipmentModal.
		_pending_root.open_equipment_modal()
		var eq41: EquipmentModal = _pending_root.equipment_modal
		eq41.open_cue_rack_requested.emit("maple_classic", "tip_medium", false, "", "器材工坊 · 3D 球杆架")
		var eq_rack_open41: bool = rack41.is_open()
		rack41.select_cue("heavy_power")
		rack41.select_tip("tip_hard")
		rack41.loadout_confirmed.emit("heavy_power", "tip_hard")
		rack41.close_showroom()
		var eq_sel41 := eq41.get_selected_equipment()
		var eq_synced41: bool = (
			str(eq_sel41.get("cue_id", "")) == "heavy_power"
			and str(eq_sel41.get("tip_id", "")) == "tip_hard"
		)
		# Verify ESC/close_settings closes showroom first while keeping EquipmentModal open.
		eq41.open_cue_rack_requested.emit("heavy_power", "tip_hard", false, "", "器材工坊 · 3D 球杆架")
		_pending_root._on_hud_action("close_settings")
		var esc_layer_ok41: bool = (not rack41.is_open() and eq41.is_open())
		eq41.close_modal()
		_assert_true(
			eq_rack_open41 and eq_synced41 and esc_layer_ok41,
			"41c EquipmentModal <-> CueRackShowroomModal sync & layered ESC close order (open=%s, sync=%s, esc=%s)" % [
				str(eq_rack_open41), str(eq_synced41), str(esc_layer_ok41)
			]
		)

		# 41d. Zero-Tofu & Zero-Emoji audit across CueRackShowroomModal + updated PreMatchModal + EquipmentModal + full-tree GPUParticles3D == 0.
		var s41_missing := 0
		var s41_emojis := 0
		var s41_samples: Array[String] = []
		var s41_pool: Array[String] = []
		s41_pool.append_array(CueRackShowroomModal.get_all_static_ui_strings())
		s41_pool.append_array(PreMatchModal.get_all_static_ui_strings())
		s41_pool.append_array(EquipmentModal.get_all_static_ui_strings())
		for t41 in s41_pool:
			for ch41 in UiFont.find_missing_chars(t41):
				s41_missing += 1
				if s41_samples.size() < 8:
					s41_samples.append(str(ch41))
			s41_emojis += _count_disallowed_emojis(t41)
		var tree_gpu41 := 0
		var tscan41: Array[Node] = [_pending_root]
		while not tscan41.is_empty():
			var tn: Node = tscan41.pop_back()
			if tn is GPUParticles3D:
				tree_gpu41 += 1
			for ch in tn.get_children():
				tscan41.append(ch)
		_assert_true(
			s41_missing == 0 and s41_emojis == 0 and tree_gpu41 == 0,
			"41d v1.4.2 CueRack/PreMatch/Equipment Zero-Tofu (miss=%d, samp=%s), Zero-Emoji (emj=%d) & full-tree GPUParticles3D == 0 (gpu=%d)" % [
				s41_missing, ",".join(s41_samples), s41_emojis, tree_gpu41
			]
		)

		# Clean up isolated test settings file.
		if _test_gset != null:
			_test_gset.delete_file()

		_pending_root.queue_free()
		_pending_root = null
		print("=== Smoke test complete: %d failure(s) ===" % _failures)
		quit(_failures)
		return true

	return false


func _balls_state_close(state_a: Dictionary, state_b: Dictionary, tol: float) -> bool:
	var balls_a: Array = state_a.get("balls", [])
	var balls_b: Array = state_b.get("balls", [])
	if balls_a.size() != balls_b.size() or balls_a.is_empty():
		return false
	var map_b: Dictionary = {}
	for bv in balls_b:
		if bv is Dictionary:
			map_b[int((bv as Dictionary).get("id", -1))] = bv
	for av in balls_a:
		if not (av is Dictionary):
			return false
		var da := av as Dictionary
		var bid := int(da.get("id", -1))
		if not map_b.has(bid):
			return false
		var db := map_b[bid] as Dictionary
		if str(da.get("state", "")) != str(db.get("state", "")):
			return false
		var pa: Array = da.get("pos", [0.0, 0.0, 0.0])
		var pb: Array = db.get("pos", [0.0, 0.0, 0.0])
		var va := Vector3(float(pa[0]), float(pa[1]), float(pa[2]))
		var vb := Vector3(float(pb[0]), float(pb[1]), float(pb[2]))
		if va.distance_to(vb) > tol:
			return false
	return true


func _count_disallowed_emojis(src: String) -> int:
	var count := 0
	for ci in range(src.length()):
		var cp := src.unicode_at(ci)
		if cp >= 0x1F000 or (cp >= 0x2600 and cp <= 0x27BF and cp != 0x2605 and cp != 0x2606 and cp != 0x2713):
			count += 1
	return count


func _raw_tcp_hello_rejected(host: LanSession, port: int, hello_payload: Dictionary) -> bool:
	var cli := StreamPeerTCP.new()
	if cli.connect_to_host("127.0.0.1", port) != OK:
		return false
	var sent := false
	var rejected := false
	var buf := PackedByteArray()
	for _i in range(50):
		host.poll(0.02)
		cli.poll()
		if cli.get_status() == StreamPeerTCP.STATUS_CONNECTED:
			if not sent:
				sent = true
				cli.put_data(LanProtocol.encode_message("hello", hello_payload))
			var avail := cli.get_available_bytes()
			if avail > 0:
				var d := cli.get_data(avail)
				if int(d[0]) == OK:
					buf.append_array(d[1] as PackedByteArray)
					var ext := LanProtocol.extract_frames(buf)
					buf = ext["remaining"]
					for fr in (ext["frames"] as Array):
						if str((fr as Dictionary).get("t", "")) == "reject":
							rejected = true
							break
		if rejected:
			break
		OS.delay_msec(10)
	cli.disconnect_from_host()
	return rejected and host.state == LanSession.State.HOSTING_WAITING


func _mk_rack_state(potted_ids: Array) -> Dictionary:
	var r := 0.028575
	var balls: Array = []
	for bid in range(16):
		var is_pot := potted_ids.has(bid)
		var px := -0.635 if bid == 0 else (-0.2 + float(bid % 5) * 0.14)
		var pz := 0.0 if bid == 0 else (-0.30 + float(bid / 5) * 0.16)
		balls.append({
			"id": bid,
			"state": "pocketed" if is_pot else "stationary",
			"pos": [px, -0.05 if is_pot else r, pz],
			"vel": [0.0, 0.0, 0.0],
			"omega": [0.0, 0.0, 0.0],
			"quat": [0.0, 0.0, 0.0, 1.0],
		})
	return {"balls": balls}


func _mk_summary(
	first_hit_id: int,
	potted_ids: Array,
	cushion_ball_ids: Array,
	scratch: bool = false
) -> Dictionary:
	var events: Array = []
	var t := 0.10
	if first_hit_id > 0:
		events.append({"type": "ball_ball", "time": t, "ball_a": 0, "ball_b": first_hit_id})
		t += 0.08
	for cid in cushion_ball_ids:
		events.append({"type": "ball_cushion", "time": t, "ball_a": int(cid), "ball_b": -1})
		t += 0.04
	for pid in potted_ids:
		events.append({"type": "ball_pocketed", "time": t, "ball_a": int(pid), "ball_b": -1, "pocket_index": 0})
		t += 0.05
	if scratch:
		events.append({"type": "ball_pocketed", "time": t, "ball_a": 0, "ball_b": -1, "pocket_index": 3})
		t += 0.05
	return {"duration": t + 0.2, "events": events}
