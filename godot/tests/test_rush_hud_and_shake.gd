extends SceneTree

## Standalone verification test for NeonRushHud (Scheme B) & CameraRig trauma micro-shake.

var _failures: int = 0


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		_failures += 1
	else:
		print("[PASS] " + msg)


var _ran: bool = false


func _process(_delta: float) -> bool:
	if _ran:
		return true
	_ran = true
	print("=== Test: NeonRushHud (Scheme B) + CameraRig Trauma Shake ===")
	_test_neon_rush_hud()
	_test_camera_trauma_shake()

	if _failures > 0:
		push_error("FAILED with %d failure(s)." % _failures)
		quit(1)
	else:
		print("=== ALL PASS (0 failure(s)) ===")
		quit(0)
	return true


func _test_neon_rush_hud() -> void:
	var hud := NeonRushHud.new()
	root.add_child(hud)

	_assert_true(hud.layer == 9, "NeonRushHud layer == 9 (above ShotCalloutHud=8, below MenuController=10)")
	_assert_true(not hud.is_rush_active(), "NeonRushHud starts inactive")
	_assert_true(not hud.is_result_visible(), "NeonRushHud result card starts hidden")

	# Activate HUD and update normal state.
	hud.set_rush_active(true)
	_assert_true(hud.is_rush_active(), "set_rush_active(true) activates top HUD")
	hud.update_rush_state({
		"time_left": 84.62,
		"score": 2450,
		"multiplier": 2.5,
		"streak": 4,
		"rack_index": 2,
		"balls_left": 7,
		"overdrive": false,
		"balls_moving": true,
		"best_score": 12000,
	})
	for _i in range(25):
		hud._process(0.05)

	var timer_lbl := hud.find_child("TimerLabel", true, false) as Label
	var paused_badge := hud.find_child("PausedBadge", true, false) as Control
	var od_strip := hud.find_child("OverdriveStrip", true, false) as Control
	var mult_lbl := hud.find_child("MultiplierLabel", true, false) as Label
	var rack_lbl := hud.find_child("RackBallsLabel", true, false) as Label
	var streak_chip := hud.find_child("StreakChip", true, false) as Control

	_assert_true(timer_lbl != null and timer_lbl.text == "01:24.6", "Timer formats 84.62s -> '01:24.6' (got '%s')" % (timer_lbl.text if timer_lbl != null else "null"))
	_assert_true(paused_badge != null and paused_badge.visible, "PAUSED badge visible when balls_moving == true")
	_assert_true(od_strip != null and not od_strip.visible, "OVERDRIVE strip hidden when overdrive == false")
	_assert_true(mult_lbl != null and mult_lbl.text == "×2.5", "Multiplier label shows '×2.5'")
	_assert_true(rack_lbl != null and rack_lbl.text == "第 2 桌 · 余 7 球", "Rack label shows '第 2 桌 · 余 7 球'")
	_assert_true(streak_chip != null and streak_chip.visible, "Streak chip visible for streak == 4")

	# Trigger OVERDRIVE + MAX x5.0 multiplier + resume timer.
	hud.update_rush_state({
		"time_left": 8.4,
		"score": 15800,
		"multiplier": 5.0,
		"streak": 8,
		"rack_index": 3,
		"balls_left": 3,
		"overdrive": true,
		"balls_moving": false,
		"best_score": 12000,
	})
	for _i in range(10):
		hud._process(0.05)

	_assert_true(timer_lbl.text == "00:08.4", "Overdrive timer shows '00:08.4'")
	_assert_true(not paused_badge.visible, "PAUSED badge hidden when balls_moving == false")
	_assert_true(od_strip.visible, "OVERDRIVE strip visible when overdrive == true")
	_assert_true(mult_lbl.text == "×5.0 MAX", "Multiplier shows '×5.0 MAX' at 5.0x")

	# Floating time-delta popups (+3s lime, +10s cyan, -5s magenta).
	hud.show_time_delta(3.0)
	_assert_true(hud.get_last_delta_text() == "+3.0s", "show_time_delta(+3.0) formats '+3.0s'")
	hud.show_time_delta(10.0, "清台狂潮")
	_assert_true(hud.get_last_delta_text() == "+10.0s 清台狂潮", "show_time_delta(+10.0, '清台狂潮') formats cleanly")
	hud.show_time_delta(-5.0, "犯规")
	_assert_true(hud.get_last_delta_text() == "-5.0s 犯规", "show_time_delta(-5.0, '犯规') formats cleanly")
	_assert_true(hud.get_active_delta_count() == 3, "Three active time-delta popups tracked")

	# Advance past lifetime so popups expire cleanly.
	for _i in range(40):
		hud._process(0.05)
	_assert_true(hud.get_active_delta_count() == 0, "Time-delta popups auto-expire cleanly after lifetime")

	# Result card S+ / S / A / B / C grades + signals.
	var retry_count := [0]
	var exit_count := [0]
	hud.retry_requested.connect(func() -> void: retry_count[0] += 1)
	hud.exit_to_menu_requested.connect(func() -> void: exit_count[0] += 1)

	for grade in ["C", "B", "A", "S", "S+"]:
		hud.show_rush_result({
			"score": 24800,
			"grade": grade,
			"pots": 27,
			"racks_cleared": 2,
			"best_streak": 11,
			"is_new_best": (grade == "S+"),
			"best_score": 24800,
			"duration_played": 112.0,
		})
		hud._process(0.1)
		_assert_true(hud.is_result_visible() and hud.get_last_grade() == grade, "Result card renders grade '%s'" % grade)

	var retry_btn := hud.find_child("RetryButton", true, false) as Button
	var exit_btn := hud.find_child("ExitButton", true, false) as Button
	_assert_true(retry_btn != null and exit_btn != null, "Result card exposes RetryButton and ExitButton")

	retry_btn.pressed.emit()
	_assert_true(retry_count[0] == 1 and not hud.is_result_visible(), "Retry CTA emits retry_requested and hides result card")

	hud.show_rush_result({
		"score": 18200,
		"grade": "S",
		"pots": 20,
		"racks_cleared": 1,
		"best_streak": 8,
		"is_new_best": false,
		"best_score": 24800,
		"duration_played": 96.0,
	})
	exit_btn.pressed.emit()
	_assert_true(exit_count[0] == 1 and not hud.is_result_visible(), "Exit CTA emits exit_to_menu_requested and hides result card")

	# Deactivating rush HUD auto-hides result card and clears deltas.
	hud.show_rush_result({"score": 9000, "grade": "A", "pots": 12, "racks_cleared": 0, "best_streak": 5, "is_new_best": false, "best_score": 10000, "duration_played": 90.0})
	hud.show_time_delta(3.0, "连进")
	hud.set_rush_active(false)
	_assert_true(not hud.is_rush_active() and not hud.is_result_visible() and hud.get_active_delta_count() == 0, "set_rush_active(false) cleans up result card and active deltas")

	# Zero-Tofu & forbidden character audit on all NeonRushHud display texts.
	var all_texts := hud.collect_all_ui_texts()
	var combined := "\n".join(all_texts)
	var missing := UiFont.find_missing_chars(combined)
	_assert_true(missing.is_empty(), "UiFont.find_missing_chars == 0 across all NeonRushHud texts (missing=%d)" % missing.size())
	var forbidden := ["◆", "★", "◎", "(Esc)", "(ESC)"]
	var found_forbidden := false
	for bad in forbidden:
		if combined.find(bad) != -1:
			found_forbidden = true
			push_error("Forbidden token found in NeonRushHud: " + bad)
	_assert_true(not found_forbidden, "NeonRushHud contains 0 forbidden symbols/shortcut hints")

	hud.queue_free()


func _test_camera_trauma_shake() -> void:
	var cam := CameraRig.new()
	root.add_child(cam)
	cam.set_mode(CameraRig.Mode.AIM)
	var cue_pos := Vector3(-0.635, 0.028575, 0.0)
	cam.update_camera(cue_pos, 0.0, 0.016, true, 3.0)
	var base_pos := cam.global_position
	var base_basis := cam.global_transform.basis

	_assert_true(is_zero_approx(cam.get_trauma_shake_intensity()), "CameraRig starts with 0.0 trauma")

	# Ignore non-positive intensities.
	cam.add_trauma_shake(0.0, 0.22)
	cam.add_trauma_shake(-0.5, 0.22)
	_assert_true(is_zero_approx(cam.get_trauma_shake_intensity()), "Non-positive trauma calls ignored")

	# Add & clamp stacking <= 1.0.
	cam.add_trauma_shake(0.45, 0.22)
	_assert_true(absf(cam.get_trauma_shake_intensity() - 0.45) < 0.001, "add_trauma_shake(0.45) sets trauma to 0.45")
	cam.add_trauma_shake(0.90, 0.22)
	_assert_true(absf(cam.get_trauma_shake_intensity() - 1.0) < 0.001, "Additive trauma clamps strictly at 1.0")

	# Sample over multiple frames and verify strict world-offset <= 0.014m, roll <= 0.45 deg, orthonormal basis, zero base drift.
	var max_offset_seen := 0.0
	var max_roll_deg_seen := 0.0
	var all_orthonormal := true
	for _step in range(12):
		cam._process(0.016)
		cam.update_camera(cue_pos, 0.0, 0.016, true, 3.0)
		var off_len := (cam.global_position - base_pos).length()
		max_offset_seen = maxf(max_offset_seen, off_len)

		# Measure relative roll angle around camera forward axis.
		var rel_basis := base_basis.inverse() * cam.global_transform.basis
		var roll_deg := absf(rad_to_deg(atan2(rel_basis.x.y, rel_basis.x.x)))
		max_roll_deg_seen = maxf(max_roll_deg_seen, roll_deg)

		var det := cam.global_transform.basis.determinant()
		if absf(det - 1.0) > 1e-3:
			all_orthonormal = false

	_assert_true(max_offset_seen > 0.0005, "Trauma shake produces visible micro-offset (max=%.5fm)" % max_offset_seen)
	_assert_true(max_offset_seen <= 0.0141, "Trauma shake world offset bounded <= 0.014m (max=%.5fm)" % max_offset_seen)
	_assert_true(max_roll_deg_seen <= 0.46, "Trauma shake roll bounded <= 0.45 deg (max=%.3f deg)" % max_roll_deg_seen)
	_assert_true(all_orthonormal, "Camera basis remains orthonormal during trauma shake")

	# Let trauma decay completely to 0 and confirm exact return to base_pos.
	for _step in range(30):
		cam._process(0.016)
	cam.update_camera(cue_pos, 0.0, 0.016, true, 3.0)
	_assert_true(is_zero_approx(cam.get_trauma_shake_intensity()), "Trauma decays completely to 0.0")
	_assert_true((cam.global_position - base_pos).length() < 1e-5, "Camera returns to exact base_pos after decay (zero drift)")

	# Verify clear_trauma_shake() immediate reset.
	cam.add_trauma_shake(0.85, 0.30)
	_assert_true(cam.get_trauma_shake_intensity() > 0.8, "Trauma active before clear")
	cam.clear_trauma_shake()
	_assert_true(is_zero_approx(cam.get_trauma_shake_intensity()), "clear_trauma_shake() zeroes immediately")

	# Verify auto-zero in TOP_DOWN, update_menu_orbit, and end_shot().
	cam.add_trauma_shake(0.9, 0.25)
	cam.set_mode(CameraRig.Mode.TOP_DOWN)
	_assert_true(is_zero_approx(cam.get_trauma_shake_intensity()), "TOP_DOWN mode auto-zeroes trauma shake")

	cam.set_mode(CameraRig.Mode.AIM)
	cam.add_trauma_shake(0.8, 0.25)
	cam.update_menu_orbit(0.016)
	_assert_true(is_zero_approx(cam.get_trauma_shake_intensity()), "update_menu_orbit() auto-zeroes trauma shake")

	cam.begin_shot(cue_pos, 0.0, Vector3.ZERO)
	cam.add_trauma_shake(0.95, 0.30)
	cam.update_shot_camera(0.016, Vector3.ZERO)
	_assert_true(cam.get_trauma_shake_intensity() > 0.8, "Trauma shake active during shot camera")
	cam.end_shot()
	_assert_true(is_zero_approx(cam.get_trauma_shake_intensity()), "end_shot() auto-zeroes trauma shake")

	# Verify DramaticCameraDirector state is completely unpolluted by trauma shake.
	cam.set_dramatic_focus(true, Vector3(0.5, 0.03, 0.2), 0.75)
	cam.add_trauma_shake(0.9, 0.25)
	cam._process(0.016)
	cam.update_camera(cue_pos, 0.0, 0.016, false, 3.0)
	_assert_true(cam.is_dramatic_focus_active() and cam.get_dramatic_blend() > 0.0, "Trauma shake does not pollute or cancel dramatic focus")
	cam.clear_dramatic_focus(true)
	cam.clear_trauma_shake()

	cam.queue_free()
