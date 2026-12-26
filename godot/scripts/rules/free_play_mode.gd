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
