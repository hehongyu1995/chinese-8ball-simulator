class_name FreePlayMode
extends GameMode

## Free-Play mode: supports rack presets, potted-ball tracking, and auto-respot on scratch.

var active_preset: String = "chinese_8ball"


func _init() -> void:
	mode_name = "自由练习"


func get_mode_id() -> String:
	return "free_play"


func get_hud_capabilities() -> Dictionary:
	return {
		"allow_rack_presets": true,
		"allow_ball_in_hand": true,
		"allow_undo": true,
		"allow_coach_demo": false,
		"allow_stage_select": false,
		"show_task_card": false,
		"allow_aim_assist_cycle": true,
	}


func load_preset(preset_name: String) -> Dictionary:
	active_preset = preset_name
	last_scratched = false
	shot_count = 0
	last_summary = {}
	if sim_bridge != null:
		current_state = sim_bridge.get_rack_state(preset_name)
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func on_shot_completed(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	last_summary = summary
	current_state = final_state.duplicate(true)
	shot_count += 1
	last_scratched = false

	var balls: Array = current_state.get("balls", [])
	for i in range(balls.size()):
		if not (balls[i] is Dictionary):
			continue
		var b: Dictionary = balls[i]
		if int(b.get("id", -1)) == 0 and str(b.get("state", "")) == "pocketed":
			last_scratched = true
			_respot_cue_ball(b)
			balls[i] = b
			break

	current_state["balls"] = balls
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func get_preset_display_name() -> String:
	match active_preset:
		"chinese_8ball":
			return "中式八球开球阵"
		"practice_cuts":
			return "切球与加塞练习"
		"sandbox_two_ball":
			return "双球沙盒"
		_:
			return active_preset


func get_status_label() -> String:
	return "%s · %s" % [mode_name, get_preset_display_name()]


func export_full_snapshot() -> Dictionary:
	return {
		"mode_name": mode_name,
		"active_preset": active_preset,
		"current_state": current_state.duplicate(true),
		"potted_ids": potted_ids.duplicate(),
		"shot_count": shot_count,
		"last_scratched": last_scratched,
		"last_summary": last_summary.duplicate(true),
	}


func restore_full_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	mode_name = str(snap.get("mode_name", mode_name))
	active_preset = str(snap.get("active_preset", active_preset))
	var cs_var: Variant = snap.get("current_state", {})
	current_state = (cs_var as Dictionary).duplicate(true) if cs_var is Dictionary else {}
	potted_ids.clear()
	var pids_var: Variant = snap.get("potted_ids", [])
	if pids_var is Array:
		for pid in (pids_var as Array):
			potted_ids.append(int(pid))
	shot_count = int(snap.get("shot_count", shot_count))
	last_scratched = bool(snap.get("last_scratched", last_scratched))
	var ls_var: Variant = snap.get("last_summary", {})
	last_summary = (ls_var as Dictionary).duplicate(true) if ls_var is Dictionary else {}


func get_drill_state_for_archetype(archetype: String) -> Dictionary:
	var half_l := 1.270
	var half_w := 0.635
	var r := 0.028575
	if sim_bridge != null:
		var geom := sim_bridge.get_table_geometry()
		half_l = float(geom.get("length", 2.540)) * 0.5
		half_w = float(geom.get("width", 1.270)) * 0.5
		r = sim_bridge.get_ball_radius()

	var balls: Array = []
	match archetype.strip_edges().to_lower():
		"long_straight":
			# Long diagonal straight-in into top-right corner pocket (+half_l, -half_w).
			balls = [
				_make_drill_ball(0, -half_l * 0.60, half_w * 0.60, r),
				_make_drill_ball(1, half_l * 0.48, -half_w * 0.48, r),
			]
		"thin_cut":
			# Sharp thin cut into top-right corner pocket (+half_l, -half_w).
			balls = [
				_make_drill_ball(0, 0.04, -0.02, r),
				_make_drill_ball(1, half_l * 0.68, -half_w * 0.56, r),
			]
		"english_spin":
			# 3-ball cue-control drill: pocket 1 into top-right, hold/spin for shape on 2.
			balls = [
				_make_drill_ball(0, -0.34, 0.06, r),
				_make_drill_ball(1, half_l * 0.34, -half_w * 0.50, r),
				_make_drill_ball(2, half_l * 0.44, half_w * 0.50, r),
			]
		"rail_shot":
			# Rail-hugging shot down the top long cushion toward top-right corner pocket.
			var rail_z := -half_w + r + 0.012
			balls = [
				_make_drill_ball(0, -half_l * 0.44, rail_z + 0.020, r),
				_make_drill_ball(1, half_l * 0.32, rail_z, r),
			]
		"bank_shot":
			# Cross-table bank shot off the top cushion into lower-middle pocket (0, +half_w).
			balls = [
				_make_drill_ball(0, -0.22, half_w * 0.38, r),
				_make_drill_ball(1, 0.0, -half_w * 0.58, r),
			]
		_:
			balls = [
				_make_drill_ball(0, -half_l * 0.60, half_w * 0.60, r),
				_make_drill_ball(1, half_l * 0.48, -half_w * 0.48, r),
			]
	return {"balls": balls}


static func _make_drill_ball(ball_id: int, x: float, z: float, r: float) -> Dictionary:
	return {
		"id": ball_id,
		"pos": [x, r, z],
		"vel": [0.0, 0.0, 0.0],
		"omega": [0.0, 0.0, 0.0],
		"quat": [0.0, 0.0, 0.0, 1.0],
		"state": "stationary",
	}


func _respot_cue_ball(cue_ball: Dictionary) -> void:
	if sim_bridge == null:
		return
	var geom := sim_bridge.get_table_geometry()
	var head_arr: Array = geom.get("head_spot", [-0.635, 0.028575, 0.0])
	var r := sim_bridge.get_ball_radius()
	var target_x := float(head_arr[0])
	var target_z := float(head_arr[2])

	if not sim_bridge.is_valid_ball_placement(current_state, 0, target_x, target_z):
		var found := false
		var offsets_x := [0.0, -0.07, 0.07, -0.14, 0.14, -0.22, 0.22, 0.35, 0.50, 0.635]
		var offsets_z := [0.0, 0.08, -0.08, 0.16, -0.16, 0.26, -0.26, 0.38, -0.38]
		for ox in offsets_x:
			for oz in offsets_z:
				var cx := target_x + float(ox)
				var cz := target_z + float(oz)
				if sim_bridge.is_valid_ball_placement(current_state, 0, cx, cz):
					target_x = cx
					target_z = cz
					found = true
					break
			if found:
				break
		if not found:
			target_x = 0.0
			target_z = 0.0

	cue_ball["pos"] = [target_x, r, target_z]
	cue_ball["vel"] = [0.0, 0.0, 0.0]
	cue_ball["omega"] = [0.0, 0.0, 0.0]
	cue_ball["quat"] = [0.0, 0.0, 0.0, 1.0]
	cue_ball["state"] = "stationary"
