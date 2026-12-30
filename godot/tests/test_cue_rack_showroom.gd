extends SceneTree

## Comprehensive automated verification & real-GPU screenshot capture suite for
## CueRackShowroomModal (3D Cue Rack Showroom & Macro Inspector).
##
## Run headless assertions:
##   godot --headless --path godot --script res://tests/test_cue_rack_showroom.gd
##
## Run real Mobile Vulkan/Metal GPU assertions + 4 high-res screenshots:
##   godot --path godot --rendering-method mobile --windowed --resolution 1600x720 \
##     --script res://tests/test_cue_rack_showroom.gd -- --capture-screenshots --mobile-preview

const SCREENSHOT_DIR := "/tmp/ui_audit_2026/cue_rack_v142"

var _failures: int = 0
var _capture_mode: bool = false
var _modal: CueRackShowroomModal = null
var _phase: int = 0
var _wait_frames: int = 0
var _confirmed_events: Array[Dictionary] = []
var _closed_count: int = 0


func _assert_true(cond: bool, msg: String) -> void:
	if not cond:
		push_error("ASSERT FAILED: " + msg)
		_failures += 1
	else:
		print("[PASS] " + msg)


func _is_emoji_codepoint(cp: int) -> bool:
	return (
		(cp >= 0x1F300 and cp <= 0x1FAFF)
		or (cp >= 0x2600 and cp <= 0x27BF)
		or cp == 0xFE0F
	)


func _find_subviewport(node: Node) -> SubViewport:
	if node is SubViewport:
		return node as SubViewport
	for ch in node.get_children():
		var found := _find_subviewport(ch)
		if found != null:
			return found
	return null


func _audit_3d_redlines(root: Node) -> Dictionary:
	var gpu_particles := 0
	var total_lights := 0
	var shadow_lights := 0
	var total_meshes := 0
	var shadow_casting_meshes := 0
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is GPUParticles3D:
			gpu_particles += 1
		elif n is Light3D:
			total_lights += 1
			if (n as Light3D).shadow_enabled:
				shadow_lights += 1
		elif n is MeshInstance3D:
			total_meshes += 1
			if (n as MeshInstance3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
				shadow_casting_meshes += 1
		for ch in n.get_children():
			stack.append(ch)
	return {
		"gpu_particles": gpu_particles,
		"total_lights": total_lights,
		"shadow_lights": shadow_lights,
		"total_meshes": total_meshes,
		"shadow_casting_meshes": shadow_casting_meshes,
	}


func _audit_min_font_sizes(root: Node) -> Dictionary:
	var min_size := 999
	var offenders: Array[String] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Label or n is Button:
			var ctrl := n as Control
			if ctrl.has_theme_font_size_override("font_size"):
				var fs := ctrl.get_theme_font_size("font_size")
				if fs < min_size:
					min_size = fs
				if fs < 14:
					offenders.append("%s (%dpx)" % [n.name, fs])
		for ch in n.get_children():
			stack.append(ch)
	return {
		"min_size": min_size,
		"offenders": offenders,
	}


func _init() -> void:
	var all_args := PackedStringArray()
	all_args.append_array(OS.get_cmdline_args())
	all_args.append_array(OS.get_cmdline_user_args())
	for a in all_args:
		if a == "--capture-screenshots":
			_capture_mode = true

	print("=== CueRackShowroomModal Verification Suite (capture=%s) ===" % str(_capture_mode))


func _process(_delta: float) -> bool:
	if _wait_frames > 0:
		_wait_frames -= 1
		return false

	match _phase:
		0:
			_modal = CueRackShowroomModal.new()
			_modal.loadout_confirmed.connect(func(cid: String, tid: String) -> void:
				_confirmed_events.append({"cue_id": cid, "tip_id": tid})
			)
			_modal.closed.connect(func() -> void:
				_closed_count += 1
			)
			root.add_child(_modal)
			_phase = 1
			_wait_frames = 2
			return false

		1:
			_run_functional_and_redline_tests()
			if _capture_mode:
				DirAccess.make_dir_recursive_absolute(SCREENSHOT_DIR)
				# Shot 1: Rack Overview with maple_classic & tip_medium
				_modal.open_showroom("maple_classic", "tip_medium", false, "", "自由练球 · 器材陈列")
				_modal.force_settle_camera_for_capture()
				_phase = 2
				_wait_frames = 6
				return false
			else:
				_finish_and_quit()
				return true

		2:
			_save_screenshot("01_rack_overview.png")
			# Shot 2: Tip & Ferrule Macro Close-Up (soft blue leather tip on maple cue!)
			_modal.select_cue("maple_classic")
			_modal.select_tip("tip_soft")
			_modal.set_inspect_mode(true, "tip")
			_modal.set_inspect_zoom(1.18)
			_modal.rotate_inspect(0.28, 0.08)
			_modal.force_settle_camera_for_capture()
			_phase = 3
			_wait_frames = 6
			return false

		3:
			_save_screenshot("02_inspect_tip_macro.png")
			# Shot 3: Carbon LD Joint Collar & Forearm Cyber Rings Close-Up!
			_modal.select_cue("carbon_ld")
			_modal.select_tip("tip_medium")
			_modal.set_inspect_mode(true, "joint")
			_modal.set_inspect_zoom(1.10)
			_modal.rotate_inspect(0.45, 0.06)
			_modal.force_settle_camera_for_capture()
			_phase = 4
			_wait_frames = 6
			return false

		4:
			_save_screenshot("03_inspect_joint_carbon.png")
			# Shot 4: Heavy Power Rosewood Dragon Full Hero View!
			_modal.select_cue("heavy_power")
			_modal.select_tip("tip_hard")
			_modal.set_inspect_mode(true, "full")
			_modal.set_inspect_zoom(1.06)
			_modal.rotate_inspect(0.35, 0.05)
			_modal.force_settle_camera_for_capture()
			_phase = 5
			_wait_frames = 6
			return false

		5:
			_save_screenshot("04_inspect_full_heavy.png")
			_modal.close_showroom()
			_finish_and_quit()
			return true

	return false


func _run_functional_and_redline_tests() -> void:
	# 1. Layer & initial closed SubViewport redline
	_assert_true(_modal.layer == 35, "CanvasLayer layer == 35")
	_assert_true(not _modal.is_open(), "Modal starts closed")
	var svp := _find_subviewport(_modal)
	_assert_true(svp != null, "Isolated SubViewport exists")
	if svp != null:
		_assert_true(svp.own_world_3d, "SubViewport uses own_world_3d = true")
		_assert_true(svp.msaa_3d == Viewport.MSAA_2X, "SubViewport uses MSAA_2X")
		_assert_true(
			svp.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"SubViewport starts with UPDATE_DISABLED when closed"
		)

	# 2. Open -> UPDATE_ALWAYS, Close -> UPDATE_DISABLED
	_modal.open_showroom("maple_classic", "tip_medium", false, "", "测试场景")
	_assert_true(_modal.is_open(), "open_showroom opens modal")
	if svp != null:
		_assert_true(
			svp.render_target_update_mode == SubViewport.UPDATE_ALWAYS,
			"SubViewport switches to UPDATE_ALWAYS when open"
		)

	# 3. All 4 cues & 3 tips switching + get_selected_loadout()
	for cid in EquipmentCatalog.CUE_ORDER:
		_modal.select_cue(cid)
		var lo := _modal.get_selected_loadout()
		_assert_true(str(lo.get("cue_id", "")) == cid, "select_cue updates loadout to %s" % cid)

	for tid in EquipmentCatalog.TIP_ORDER:
		_modal.select_tip(tid)
		var lo := _modal.get_selected_loadout()
		_assert_true(str(lo.get("tip_id", "")) == tid, "select_tip updates loadout to %s" % tid)

	# 4. Overview <-> Inspect mode, 4 part presets, rotation & zoom clamping
	_assert_true(not _modal.is_inspect_mode(), "Starts in RACK_OVERVIEW mode")
	for pid in ["tip", "shaft", "joint", "full"]:
		_modal.set_inspect_mode(true, pid)
		_assert_true(_modal.is_inspect_mode(), "set_inspect_mode(true, %s) activates inspect mode" % pid)
		_assert_true(_modal.get_inspect_part() == pid, "get_inspect_part() == %s" % pid)

	_modal.set_inspect_zoom(0.10)
	_assert_true(is_equal_approx(_modal.get_inspect_zoom(), 0.55), "Zoom clamps cleanly to min 0.55")
	_modal.set_inspect_zoom(4.50)
	_assert_true(is_equal_approx(_modal.get_inspect_zoom(), 1.90), "Zoom clamps cleanly to max 1.90")
	_modal.set_inspect_zoom(1.25)
	_assert_true(is_equal_approx(_modal.get_inspect_zoom(), 1.25), "Zoom sets exact mid value 1.25")
	_modal.rotate_inspect(0.85, 5.0)
	_assert_true(absf(_modal._inspect_pitch) <= CueRackShowroomModal.INSPECT_PITCH_LIMIT + 0.001, "Pitch rotation clamps safely")
	_modal.set_inspect_mode(false)
	_assert_true(not _modal.is_inspect_mode(), "Returns cleanly to RACK_OVERVIEW mode")

	# 5. Confirm signal emission in unlocked mode
	_confirmed_events.clear()
	_closed_count = 0
	_modal.select_cue("carbon_ld")
	_modal.select_tip("tip_soft")
	_modal._on_confirm_pressed()
	_assert_true(_confirmed_events.size() == 1, "Confirm emits loadout_confirmed once")
	if _confirmed_events.size() == 1:
		_assert_true(
			_confirmed_events[0]["cue_id"] == "carbon_ld" and _confirmed_events[0]["tip_id"] == "tip_soft",
			"loadout_confirmed payload matches (carbon_ld, tip_soft)"
		)
	_assert_true(not _modal.is_open() and _closed_count == 1, "Confirm closes modal and emits closed")
	if svp != null:
		_assert_true(
			svp.render_target_update_mode == SubViewport.UPDATE_DISABLED,
			"SubViewport returns to UPDATE_DISABLED on close"
		)

	# 6. Locked mode: allows browsing & 360 inspect, never mutates loadout, never emits loadout_confirmed
	_confirmed_events.clear()
	_closed_count = 0
	_modal.open_showroom("ash_snooker", "tip_hard", true, "巡回赛锁定本局配杆", "巡回赛")
	_modal.select_cue("heavy_power")
	_modal.select_tip("tip_soft")
	_modal.set_inspect_mode(true, "joint")
	_modal.rotate_inspect(1.1, 0.2)
	var locked_lo := _modal.get_selected_loadout()
	_assert_true(_modal.is_inspect_mode(), "Locked mode still allows 3D macro inspect")
	_assert_true(
		locked_lo["cue_id"] == "ash_snooker" and locked_lo["tip_id"] == "tip_hard",
		"Locked mode preserves original loadout despite browsing & tip clicks"
	)
	_modal._on_confirm_pressed()
	_assert_true(_confirmed_events.is_empty(), "Locked mode confirm does NOT emit loadout_confirmed")
	_assert_true(not _modal.is_open() and _closed_count == 1, "Locked mode confirm closes cleanly")

	# 7. Mobile Vulkan 60 FPS 3D Performance Redlines
	if svp != null:
		var perf := _audit_3d_redlines(svp)
		_assert_true(perf["total_lights"] >= 3, "Studio lighting rig present (%d lights)" % perf["total_lights"])
		_assert_true(perf["shadow_lights"] == 0, "Zero shadow-casting lights (found %d)" % perf["shadow_lights"])
		_assert_true(perf["gpu_particles"] == 0, "Zero GPUParticles3D (found %d)" % perf["gpu_particles"])
		_assert_true(perf["total_meshes"] >= 40, "High-detail 3D rack + 4 multi-segment cues present (%d meshes)" % perf["total_meshes"])
		_assert_true(
			perf["shadow_casting_meshes"] == 0,
			"100%% MeshInstance3D have SHADOW_CASTING_SETTING_OFF (offenders=%d)" % perf["shadow_casting_meshes"]
		)

	# 8. Zero-Tofu & Zero-Emoji UI String Audit
	var all_strings := CueRackShowroomModal.get_all_static_ui_strings()
	_assert_true(all_strings.size() >= 30, "get_all_static_ui_strings covers complete UI vocabulary (%d strings)" % all_strings.size())
	var joined := "\n".join(all_strings)
	var missing := UiFont.find_missing_chars(joined)
	_assert_true(missing.is_empty(), "Zero missing glyphs in NotoSansSC (missing=%d)" % missing.size())
	var emoji_hits := 0
	for i in range(joined.length()):
		if _is_emoji_codepoint(joined.unicode_at(i)):
			emoji_hits += 1
	_assert_true(emoji_hits == 0, "Zero Emoji codepoints in static UI strings (found %d)" % emoji_hits)

	# 9. Large Mobile-First Typography Audit (>= 14px everywhere!)
	var font_audit := _audit_min_font_sizes(_modal)
	_assert_true(
		int(font_audit["min_size"]) >= 14 and (font_audit["offenders"] as Array).is_empty(),
		"All UI font sizes >= 14px (min=%dpx, offenders=%s)" % [
			int(font_audit["min_size"]), str(font_audit["offenders"])
		]
	)


func _save_screenshot(filename: String) -> void:
	var img := root.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("Failed to capture viewport image for " + filename)
		_failures += 1
		return
	var out_path := SCREENSHOT_DIR.path_join(filename)
	var err := img.save_png(out_path)
	_assert_true(err == OK, "Saved screenshot %s (%dx%d)" % [out_path, img.get_width(), img.get_height()])


func _finish_and_quit() -> void:
	print("=== CueRackShowroomModal Test Finished: %d failure(s) ===" % _failures)
	quit(0 if _failures == 0 else 1)
