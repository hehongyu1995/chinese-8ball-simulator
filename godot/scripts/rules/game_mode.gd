class_name GameMode
extends RefCounted

## Base polymorphic capability-driven interface for game modes.
## Supports FreePlayMode, ChallengeMode, and future MatchMode / ArcadeMode drop-ins.

var mode_name: String = "Base Mode"
var sim_bridge: SimBridge = null
var current_state: Dictionary = {}
var shot_count: int = 0
var potted_ids: Array[int] = []
var last_summary: Dictionary = {}
var last_scratched: bool = false


func setup(bridge: SimBridge) -> void:
	sim_bridge = bridge


func get_mode_id() -> String:
	return "base"


func get_status_label() -> String:
	return mode_name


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


func get_sand_table_markers() -> Dictionary:
	return {}


func get_task_card_info() -> Dictionary:
	return {}


func load_preset(_preset_name: String) -> Dictionary:
	return current_state


func on_shot_completed(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	last_summary = summary
	current_state = final_state.duplicate(true)
	shot_count += 1
	_sync_potted_ids(current_state)
	return current_state


func _sync_potted_ids(state: Dictionary) -> void:
	potted_ids.clear()
	var balls: Array = state.get("balls", [])
	for b_var in balls:
		if b_var is Dictionary:
			var b := b_var as Dictionary
			var bid := int(b.get("id", -1))
			if bid > 0 and str(b.get("state", "")) == "pocketed":
				potted_ids.append(bid)
	potted_ids.sort()
