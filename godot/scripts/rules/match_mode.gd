class_name MatchMode
extends GameMode

## Standard CBSA Chinese 8-Ball two-player PVE match rules (Player vs AI Coach).
## Pure L3 rules layer decoupled from 3D rendering, audio, and UI presentation.

enum Side {
	PLAYER = 0,
	AI = 1,
}

enum Group {
	OPEN = 0,
	SOLIDS = 1,
	STRIPES = 2,
}

const SIDE_HOST := Side.PLAYER
const SIDE_GUEST := Side.AI

const DIFFICULTIES := ["easy", "medium", "hard"]

const COL_WIN := Color(0.18, 0.90, 0.56)
const COL_LOSS := Color(0.96, 0.30, 0.30)
const COL_FOUL := Color(0.98, 0.38, 0.32)
const COL_CLAIM := Color(1.0, 0.78, 0.24)
const COL_STREAK := Color(0.20, 0.88, 0.66)
const COL_INFO := Color(0.28, 0.84, 0.98)
const COL_TURN := Color(0.78, 0.85, 0.94)

var difficulty: String = "medium"
var is_pvp: bool = false
var pvp_aim_assist_mode: String = "geometric_pro"
var pvp_aim_assist_level: int = 0
var pvp_allow_top_down: bool = true
var pvp_table_model_id: String = "xingpai_pro"
var pvp_allow_custom_cue: bool = true
var host_name: String = "你"
var guest_name: String = "小妹"
var local_side: int = Side.PLAYER
var current_turn: int = Side.PLAYER
var breaker_side: int = Side.PLAYER
var is_break_shot: bool = true
var table_open: bool = true
var player_group: int = Group.OPEN
var ai_group: int = Group.OPEN
var ball_in_hand_required: bool = false
var match_over: bool = false
var winner_side: int = -1
var win_reason: String = ""
var last_turn_result: Dictionary = {}
var turn_index: int = 1
var player_streak: int = 0
var ai_streak: int = 0
var player_shots: int = 0
var ai_shots: int = 0
var player_fouls: int = 0
var ai_fouls: int = 0
var last_foul_reason: String = ""

# Multi-frame series state & unified rule policy (v1.3b).
var series: SeriesState = SeriesState.new()
var stage: int = SeriesState.MatchStage.PLAYING
var race_to: int = 1
var alternate_break: bool = true
var frame_index: int = 1
var player_frames: int = 0
var ai_frames: int = 0
var last_frame_winner_side: int = -1
var last_frame_win_reason: String = ""
var tour_station_id: String = ""
var tour_station_name: String = ""
var tour_rules_revision: int = 1
var ai_style_profile: Dictionary = {}
var rule_policy: Dictionary = {}
var used_no_top_down_all_match: bool = true
var used_pro_none_all_match: bool = true
var used_realistic_stroke_all_match: bool = false
var _realistic_stroke_tainted: bool = false

# Per-frame visit & run-out tracking (reset on each frame start).
var player_visits: int = 0
var ai_visits: int = 0
var player_frame_shots: int = 0
var ai_frame_shots: int = 0
var player_frame_fouls: int = 0
var ai_frame_fouls: int = 0
var player_first_visit_balls: Array[int] = []
var ai_first_visit_balls: Array[int] = []
var last_frame_break_and_run: bool = false
var last_frame_run_out: bool = false
var last_frame_full_run_out: bool = false
var frame_shot_index: int = 0
var _last_shooter_side: int = -1

# Full-match cumulative stats (reset on start_match / start_pvp_match only).
var player_pot_shots: int = 0
var ai_pot_shots: int = 0
var player_total_pots: int = 0
var ai_total_pots: int = 0
var player_best_streak: int = 0
var ai_best_streak: int = 0
var player_break_and_runs: int = 0
var player_run_outs: int = 0
var player_full_run_outs: int = 0


func _init() -> void:
	mode_name = "AI 对战"
	rule_policy = SessionRulePolicy.for_custom_pve("", true)


static func get_difficulty_display_name(diff: String) -> String:
	match diff:
		"easy":
			return "轻松 · 周末陪练"
		"medium":
			return "进阶 · 球房高手"
		"hard":
			return "大师 · 职业赛级"
		_:
			return "进阶 · 球房高手"


static func get_group_display_name(grp: int) -> String:
	match grp:
		Group.SOLIDS:
			return "全色 (1-7)"
		Group.STRIPES:
			return "花色 (9-15)"
		_:
			return "未分色"


static func is_solid(ball_id: int) -> bool:
	return ball_id >= 1 and ball_id <= 7


static func is_stripe(ball_id: int) -> bool:
	return ball_id >= 9 and ball_id <= 15


func get_mode_id() -> String:
	return "lan_pvp" if is_pvp else "pve_match"


func get_status_label() -> String:
	if is_pvp:
		return "局域网对战 · %s vs %s" % [host_name, guest_name]
	if not tour_station_id.is_empty():
		if race_to > 1:
			return "巡回赛 · %s (抢%d · %d:%d)" % [tour_station_name, race_to, player_frames, ai_frames]
		return "巡回赛 · %s" % tour_station_name
	if race_to > 1:
		return "%s · %s (抢%d · %d:%d)" % [mode_name, get_difficulty_display_name(difficulty), race_to, player_frames, ai_frames]
	return "%s · %s" % [mode_name, get_difficulty_display_name(difficulty)]


func get_hud_capabilities() -> Dictionary:
	var allowed_modes: Array = rule_policy.get("allowed_aim_modes", [])
	var allow_cycle := (not is_pvp) and (allowed_modes.is_empty() or allowed_modes.size() > 1)
	var allow_td := bool(rule_policy.get("allow_top_down", true if not is_pvp else pvp_allow_top_down))
	var allow_cue := bool(rule_policy.get("allow_cue_tip_change", true if not is_pvp else pvp_allow_custom_cue))
	return {
		"allow_rack_presets": false,
		"allow_ball_in_hand": false,
		"allow_undo": bool(rule_policy.get("allow_undo", false)),
		"allow_replay": not is_pvp,
		"allow_retry_sandbox": bool(rule_policy.get("allow_retry_sandbox", not is_pvp)),
		"allow_coach_demo": false,
		"allow_stage_select": false,
		"show_task_card": false,
		"allow_aim_assist_cycle": allow_cycle,
		"allow_top_down": allow_td,
		"allow_custom_cue": allow_cue,
		"is_pve_match": not is_pvp,
		"is_lan_pvp": is_pvp,
		"is_tour_match": (not is_pvp and not tour_station_id.is_empty()),
		"rule_policy": rule_policy.duplicate(true),
	}


func start_match(
	diff: String = "medium",
	starter: int = Side.PLAYER,
	p_race_to: int = 1,
	p_alternate_break: bool = true,
	p_tour_station: Dictionary = {},
	p_custom_policy: Dictionary = {}
) -> Dictionary:
	is_pvp = false
	pvp_aim_assist_mode = "geometric_pro"
	pvp_aim_assist_level = 0
	pvp_allow_top_down = true
	pvp_table_model_id = "xingpai_pro"
	pvp_allow_custom_cue = true
	host_name = "你"
	guest_name = "小妹"
	local_side = Side.PLAYER

	var eff_race := p_race_to
	var eff_alt := p_alternate_break
	if not p_tour_station.is_empty():
		tour_station_id = str(p_tour_station.get("id", ""))
		tour_station_name = str(p_tour_station.get("name", ""))
		tour_rules_revision = int(p_tour_station.get("station_rules_revision", 1))
		var opp_meta := OpponentCatalog.get_opponent_for_station(tour_station_id)
		var opp_name := str(opp_meta.get("short_name", opp_meta.get("display_name", ""))).strip_edges()
		if opp_name.is_empty():
			opp_name = str(p_tour_station.get("ai_persona_name", "")).strip_edges()
		if not opp_name.is_empty():
			guest_name = opp_name
		var st_diff := str(p_tour_station.get("difficulty", diff))
		difficulty = st_diff if DIFFICULTIES.has(st_diff) else (diff if DIFFICULTIES.has(diff) else "medium")
		if p_tour_station.has("race_to"):
			eff_race = int(p_tour_station.get("race_to", p_race_to))
		if p_tour_station.has("alternate_break"):
			eff_alt = bool(p_tour_station.get("alternate_break", p_alternate_break))
		var st_style: Variant = p_tour_station.get("ai_style_profile", {})
		ai_style_profile = (st_style as Dictionary).duplicate(true) if st_style is Dictionary else {}
		rule_policy = p_custom_policy.duplicate(true) if not p_custom_policy.is_empty() else SessionRulePolicy.for_tour_station(p_tour_station)
		mode_name = "中八巡回赛"
	else:
		tour_station_id = ""
		tour_station_name = ""
		tour_rules_revision = 1
		difficulty = diff if DIFFICULTIES.has(diff) else "medium"
		ai_style_profile = {}
		rule_policy = p_custom_policy.duplicate(true) if not p_custom_policy.is_empty() else SessionRulePolicy.for_custom_pve("", true)
		mode_name = "AI 对战"

	var start_side := Side.AI if starter == Side.AI else Side.PLAYER
	series.reset_series(eff_race, start_side, eff_alt)
	_sync_from_series()
	_reset_match_cumulative_stats()
	_reset_frame_state(series.compute_breaker_for_frame(series.frame_index))

	if sim_bridge != null:
		current_state = sim_bridge.get_rack_state("chinese_8ball")
	else:
		current_state = {}
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func start_pvp_match(
	p_host_name: String,
	p_guest_name: String,
	starter: int = Side.PLAYER,
	p_local_side: int = Side.PLAYER,
	initial_state: Dictionary = {},
	p_aim_assist_level: Variant = "geometric_pro",
	p_allow_top_down: bool = true,
	p_table_model_id: String = "xingpai_pro",
	p_allow_custom_cue: bool = true,
	p_race_to: int = 1,
	p_alternate_break: bool = true,
	p_match_id: String = ""
) -> Dictionary:
	is_pvp = true
	pvp_aim_assist_mode = _resolve_pvp_aim_mode(p_aim_assist_level)
	pvp_aim_assist_level = LanProtocol.aim_mode_to_level(pvp_aim_assist_mode)
	pvp_allow_top_down = p_allow_top_down
	pvp_table_model_id = _resolve_pvp_table_model(p_table_model_id)
	pvp_allow_custom_cue = p_allow_custom_cue
	tour_station_id = ""
	tour_station_name = ""
	tour_rules_revision = 1
	ai_style_profile = {}
	rule_policy = SessionRulePolicy.for_lan_pvp(
		pvp_aim_assist_mode,
		pvp_allow_top_down,
		pvp_table_model_id,
		pvp_allow_custom_cue
	)
	mode_name = "局域网对战"
	var clean_host := p_host_name.strip_edges()
	var clean_guest := p_guest_name.strip_edges()
	host_name = clean_host if not clean_host.is_empty() else "房主"
	guest_name = clean_guest if not clean_guest.is_empty() else "客队"
	local_side = Side.AI if p_local_side == Side.AI else Side.PLAYER
	var start_side := Side.AI if starter == Side.AI else Side.PLAYER

	series.reset_series(maxi(1, p_race_to), start_side, p_alternate_break, p_match_id)
	_sync_from_series()
	_reset_match_cumulative_stats()
	_reset_frame_state(start_side)

	if not initial_state.is_empty() and initial_state.has("balls"):
		current_state = initial_state.duplicate(true)
	elif sim_bridge != null:
		current_state = sim_bridge.get_rack_state("chinese_8ball")
	else:
		current_state = {}
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func advance_frame() -> Dictionary:
	if series.stage != SeriesState.MatchStage.FRAME_RESULT:
		return {}
	if not series.advance_frame():
		return {}
	_sync_from_series()
	var next_breaker := series.compute_breaker_for_frame(series.frame_index)
	_reset_frame_state(next_breaker)

	if sim_bridge != null:
		current_state = sim_bridge.get_rack_state("chinese_8ball")
	else:
		current_state = {}
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func advance_pvp_frame(
	next_frame_index: int,
	next_breaker_side: int,
	initial_state: Dictionary
) -> Dictionary:
	if not is_pvp:
		return {}
	if stage != SeriesState.MatchStage.FRAME_RESULT or series.stage != SeriesState.MatchStage.FRAME_RESULT:
		return {}
	if next_frame_index != frame_index + 1:
		return {}
	var clean_breaker := Side.AI if next_breaker_side == Side.AI else Side.PLAYER
	series.frame_index = next_frame_index
	series.stage = SeriesState.MatchStage.PLAYING
	_sync_from_series()
	_reset_frame_state(clean_breaker)

	if not initial_state.is_empty() and initial_state.has("balls"):
		current_state = initial_state.duplicate(true)
	elif sim_bridge != null:
		current_state = sim_bridge.get_rack_state("chinese_8ball")
	else:
		current_state = initial_state.duplicate(true)
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func abort_match(reason: String = "") -> void:
	series.abort(reason)
	_sync_from_series()


func record_session_assist_used(mode_id: String) -> void:
	if mode_id != "pro_none":
		used_pro_none_all_match = false


func record_top_down_used() -> void:
	used_no_top_down_all_match = false


func record_stroke_mode_used(is_realistic: bool) -> void:
	if not is_realistic:
		used_realistic_stroke_all_match = false
		_realistic_stroke_tainted = true
	elif not _realistic_stroke_tainted:
		used_realistic_stroke_all_match = true


func _sync_from_series() -> void:
	stage = series.stage
	race_to = series.race_to
	alternate_break = series.alternate_break
	frame_index = series.frame_index
	player_frames = series.player_frames
	ai_frames = series.ai_frames
	last_frame_winner_side = series.last_frame_winner_side
	last_frame_win_reason = series.last_frame_win_reason
	match_over = series.is_match_result()
	winner_side = series.match_winner_side
	win_reason = series.match_win_reason


func _reset_match_cumulative_stats() -> void:
	player_shots = 0
	ai_shots = 0
	player_fouls = 0
	ai_fouls = 0
	shot_count = 0
	player_pot_shots = 0
	ai_pot_shots = 0
	player_total_pots = 0
	ai_total_pots = 0
	player_best_streak = 0
	ai_best_streak = 0
	player_break_and_runs = 0
	player_run_outs = 0
	player_full_run_outs = 0
	used_no_top_down_all_match = true
	used_pro_none_all_match = true
	used_realistic_stroke_all_match = false
	_realistic_stroke_tainted = false


func _reset_frame_state(start_side: int) -> void:
	current_turn = start_side
	breaker_side = start_side
	is_break_shot = true
	table_open = true
	player_group = Group.OPEN
	ai_group = Group.OPEN
	ball_in_hand_required = false
	last_turn_result = {}
	turn_index = 1
	player_streak = 0
	ai_streak = 0
	last_foul_reason = ""
	last_scratched = false
	last_summary = {}
	player_visits = 0
	ai_visits = 0
	player_frame_shots = 0
	ai_frame_shots = 0
	player_frame_fouls = 0
	ai_frame_fouls = 0
	player_first_visit_balls.clear()
	ai_first_visit_balls.clear()
	last_frame_break_and_run = false
	last_frame_run_out = false
	last_frame_full_run_out = false
	frame_shot_index = 0
	_last_shooter_side = -1


func _reset_match_state(start_side: int) -> void:
	series.reset_series(1, start_side, true)
	_sync_from_series()
	_reset_match_cumulative_stats()
	_reset_frame_state(start_side)


func load_preset(_preset_name: String) -> Dictionary:
	if is_pvp:
		return start_pvp_match(
			host_name,
			guest_name,
			series.first_breaker_side,
			local_side,
			{},
			pvp_aim_assist_mode,
			pvp_allow_top_down,
			pvp_table_model_id,
			pvp_allow_custom_cue,
			race_to,
			alternate_break
		)
	var st := TourCatalog.get_station(tour_station_id) if not tour_station_id.is_empty() else {}
	return start_match(difficulty, series.first_breaker_side, race_to, alternate_break, st, rule_policy)


func get_group_remaining_ids(grp: int) -> Array[int]:
	var ids: Array[int] = []
	if grp != Group.SOLIDS and grp != Group.STRIPES:
		return ids
	var balls: Array = current_state.get("balls", [])
	for b_var in balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		if grp == Group.SOLIDS and is_solid(bid):
			ids.append(bid)
		elif grp == Group.STRIPES and is_stripe(bid):
			ids.append(bid)
	ids.sort()
	return ids


func is_eight_on_table() -> bool:
	var balls: Array = current_state.get("balls", [])
	for b_var in balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if int(b.get("id", -1)) == 8:
			return str(b.get("state", "")) != "pocketed"
	return false


func is_shooting_eight(side: int) -> bool:
	if table_open:
		return false
	var grp := player_group if side == Side.PLAYER else ai_group
	if grp == Group.OPEN:
		return false
	return get_group_remaining_ids(grp).is_empty()


func get_remaining_balls(side: int) -> Array[int]:
	var ids: Array[int] = []
	if table_open:
		var balls: Array = current_state.get("balls", [])
		for b_var in balls:
			if not (b_var is Dictionary):
				continue
			var b := b_var as Dictionary
			if str(b.get("state", "")) == "pocketed":
				continue
			var bid := int(b.get("id", -1))
			if is_solid(bid) or is_stripe(bid):
				ids.append(bid)
		ids.sort()
		return ids

	var grp := player_group if side == Side.PLAYER else ai_group
	var group_rem := get_group_remaining_ids(grp)
	if not group_rem.is_empty():
		return group_rem

	if is_eight_on_table():
		ids.append(8)
	return ids


func get_match_snapshot() -> Dictionary:
	var remote_side := Side.AI if local_side == Side.PLAYER else Side.PLAYER
	var local_grp := player_group if local_side == Side.PLAYER else ai_group
	var remote_grp := ai_group if local_side == Side.PLAYER else player_group
	return {
		"difficulty": difficulty,
		"difficulty_label": get_difficulty_display_name(difficulty),
		"current_turn": current_turn,
		"is_break_shot": is_break_shot,
		"table_open": table_open,
		"player_group": player_group,
		"ai_group": ai_group,
		"player_group_label": get_group_display_name(player_group),
		"ai_group_label": get_group_display_name(ai_group),
		"player_remaining_ids": get_remaining_balls(Side.PLAYER),
		"ai_remaining_ids": get_remaining_balls(Side.AI),
		"solids_remaining": get_group_remaining_ids(Group.SOLIDS),
		"stripes_remaining": get_group_remaining_ids(Group.STRIPES),
		"eight_on_table": is_eight_on_table(),
		"ball_in_hand_required": ball_in_hand_required,
		"match_over": match_over,
		"winner_side": winner_side,
		"win_reason": win_reason,
		"turn_index": turn_index,
		"player_streak": player_streak,
		"ai_streak": ai_streak,
		"player_shots": player_shots,
		"ai_shots": ai_shots,
		"player_fouls": player_fouls,
		"ai_fouls": ai_fouls,
		"last_foul_reason": last_foul_reason,
		"is_pvp": is_pvp,
		"pvp_aim_assist_mode": pvp_aim_assist_mode,
		"pvp_aim_assist_level": pvp_aim_assist_level,
		"pvp_allow_top_down": pvp_allow_top_down,
		"pvp_table_model_id": pvp_table_model_id,
		"pvp_allow_custom_cue": pvp_allow_custom_cue,
		"local_side": local_side,
		"host_name": host_name,
		"guest_name": guest_name,
		"opponent_name": guest_name,
		"local_name": host_name if local_side == Side.PLAYER else guest_name,
		"remote_name": guest_name if local_side == Side.PLAYER else host_name,
		"local_group": local_grp,
		"remote_group": remote_grp,
		"local_group_label": get_group_display_name(local_grp),
		"remote_group_label": get_group_display_name(remote_grp),
		"local_remaining_ids": get_remaining_balls(local_side),
		"remote_remaining_ids": get_remaining_balls(remote_side),
		"is_local_turn": (not match_over and stage == SeriesState.MatchStage.PLAYING and current_turn == local_side),
		"match_id": series.match_id,
		"stage": stage,
		"match_stage": stage,
		"race_to": race_to,
		"alternate_break": alternate_break,
		"frame_index": frame_index,
		"breaker_side": breaker_side,
		"player_frames": player_frames,
		"ai_frames": ai_frames,
		"last_frame_winner_side": last_frame_winner_side,
		"last_frame_win_reason": last_frame_win_reason,
		"tour_station_id": tour_station_id,
		"tour_station_name": tour_station_name,
		"tour_rules_revision": tour_rules_revision,
		"ai_style_profile": ai_style_profile.duplicate(true),
		"rule_policy": rule_policy.duplicate(true),
		"used_no_top_down_all_match": used_no_top_down_all_match,
		"used_pro_none_all_match": used_pro_none_all_match,
		"used_realistic_stroke_all_match": used_realistic_stroke_all_match,
		"player_visits": player_visits,
		"ai_visits": ai_visits,
		"player_frame_shots": player_frame_shots,
		"ai_frame_shots": ai_frame_shots,
		"player_frame_fouls": player_frame_fouls,
		"ai_frame_fouls": ai_frame_fouls,
		"player_pot_shots": player_pot_shots,
		"ai_pot_shots": ai_pot_shots,
		"player_total_pots": player_total_pots,
		"ai_total_pots": ai_total_pots,
		"player_best_streak": player_best_streak,
		"ai_best_streak": ai_best_streak,
		"player_break_and_runs": player_break_and_runs,
		"player_run_outs": player_run_outs,
		"player_full_run_outs": player_full_run_outs,
		"last_frame_break_and_run": last_frame_break_and_run,
		"last_frame_run_out": last_frame_run_out,
		"last_frame_full_run_out": last_frame_full_run_out,
		"frame_shot_index": frame_shot_index,
		"frame_history": series.to_dict().get("frame_history", []),
	}


func export_authoritative_state() -> Dictionary:
	return {
		"match_id": series.match_id,
		"stage": stage,
		"race_to": race_to,
		"alternate_break": alternate_break,
		"frame_index": frame_index,
		"first_breaker_side": series.first_breaker_side,
		"player_frames": player_frames,
		"ai_frames": ai_frames,
		"last_frame_winner_side": last_frame_winner_side,
		"last_frame_win_reason": last_frame_win_reason,
		"current_turn": current_turn,
		"breaker_side": breaker_side,
		"is_break_shot": is_break_shot,
		"table_open": table_open,
		"player_group": player_group,
		"ai_group": ai_group,
		"ball_in_hand_required": ball_in_hand_required,
		"match_over": match_over,
		"winner_side": winner_side,
		"win_reason": win_reason,
		"turn_index": turn_index,
		"player_streak": player_streak,
		"ai_streak": ai_streak,
		"player_shots": player_shots,
		"ai_shots": ai_shots,
		"player_fouls": player_fouls,
		"ai_fouls": ai_fouls,
		"last_foul_reason": last_foul_reason,
		"shot_count": shot_count,
		"last_scratched": last_scratched,
		"pvp_aim_assist_mode": pvp_aim_assist_mode,
		"pvp_aim_assist_level": pvp_aim_assist_level,
		"pvp_allow_top_down": pvp_allow_top_down,
		"pvp_table_model_id": pvp_table_model_id,
		"pvp_allow_custom_cue": pvp_allow_custom_cue,
	}


func import_authoritative_state(auth: Dictionary, state: Dictionary, turn_res: Dictionary = {}) -> void:
	current_turn = int(auth.get("current_turn", current_turn))
	breaker_side = int(auth.get("breaker_side", breaker_side))
	is_break_shot = bool(auth.get("is_break_shot", is_break_shot))
	table_open = bool(auth.get("table_open", table_open))
	player_group = int(auth.get("player_group", player_group))
	ai_group = int(auth.get("ai_group", ai_group))
	ball_in_hand_required = bool(auth.get("ball_in_hand_required", ball_in_hand_required))
	match_over = bool(auth.get("match_over", match_over))
	winner_side = int(auth.get("winner_side", winner_side))
	win_reason = str(auth.get("win_reason", win_reason))
	turn_index = int(auth.get("turn_index", turn_index))
	player_streak = int(auth.get("player_streak", player_streak))
	ai_streak = int(auth.get("ai_streak", ai_streak))
	player_shots = int(auth.get("player_shots", player_shots))
	ai_shots = int(auth.get("ai_shots", ai_shots))
	player_fouls = int(auth.get("player_fouls", player_fouls))
	ai_fouls = int(auth.get("ai_fouls", ai_fouls))
	last_foul_reason = str(auth.get("last_foul_reason", last_foul_reason))
	shot_count = int(auth.get("shot_count", shot_count))
	last_scratched = bool(auth.get("last_scratched", last_scratched))
	if auth.has("pvp_aim_assist_mode"):
		pvp_aim_assist_mode = _resolve_pvp_aim_mode(auth["pvp_aim_assist_mode"])
		pvp_aim_assist_level = LanProtocol.aim_mode_to_level(pvp_aim_assist_mode)
	elif auth.has("pvp_aim_assist_level"):
		pvp_aim_assist_mode = _resolve_pvp_aim_mode(auth["pvp_aim_assist_level"])
		pvp_aim_assist_level = LanProtocol.aim_mode_to_level(pvp_aim_assist_mode)
	if auth.has("pvp_allow_top_down"):
		pvp_allow_top_down = bool(auth.get("pvp_allow_top_down", pvp_allow_top_down))
	if auth.has("pvp_table_model_id"):
		pvp_table_model_id = _resolve_pvp_table_model(auth["pvp_table_model_id"])
	if auth.has("pvp_allow_custom_cue"):
		pvp_allow_custom_cue = bool(auth.get("pvp_allow_custom_cue", pvp_allow_custom_cue))

	if auth.has("match_id"):
		series.match_id = str(auth["match_id"])
	if auth.has("race_to"):
		series.race_to = clampi(int(auth["race_to"]), 1, 5)
	if auth.has("alternate_break"):
		series.alternate_break = bool(auth["alternate_break"])
	if auth.has("first_breaker_side"):
		series.first_breaker_side = 1 if int(auth["first_breaker_side"]) == 1 else 0
	if auth.has("frame_index"):
		series.frame_index = maxi(1, int(auth["frame_index"]))
	if auth.has("player_frames"):
		series.player_frames = maxi(0, int(auth["player_frames"]))
	if auth.has("ai_frames"):
		series.ai_frames = maxi(0, int(auth["ai_frames"]))
	if auth.has("last_frame_winner_side"):
		series.last_frame_winner_side = int(auth["last_frame_winner_side"])
	if auth.has("last_frame_win_reason"):
		series.last_frame_win_reason = str(auth["last_frame_win_reason"])
	if auth.has("stage"):
		series.stage = clampi(int(auth["stage"]), SeriesState.MatchStage.PLAYING, SeriesState.MatchStage.ABORTED)
		if series.stage == SeriesState.MatchStage.MATCH_RESULT:
			series.match_winner_side = winner_side
			series.match_win_reason = win_reason
		else:
			series.match_winner_side = -1
			series.match_win_reason = ""
		_sync_from_series()
	elif match_over and series.stage == SeriesState.MatchStage.PLAYING:
		series.record_frame_finish(winner_side, win_reason, {})
		_sync_from_series()
	else:
		_sync_from_series()

	if not state.is_empty():
		current_state = state.duplicate(true)
	_sync_potted_ids(current_state)

	if not turn_res.is_empty():
		var tr := turn_res.duplicate(true)
		var col_var: Variant = tr.get("banner_color", null)
		if col_var is Color:
			pass
		elif col_var is Array and (col_var as Array).size() >= 3:
			var arr := col_var as Array
			var alpha := float(arr[3]) if arr.size() >= 4 else 1.0
			tr["banner_color"] = Color(float(arr[0]), float(arr[1]), float(arr[2]), alpha)
		else:
			tr["banner_color"] = COL_TURN

		if is_pvp and match_over:
			tr["banner_color"] = COL_WIN if winner_side == local_side else COL_LOSS
		elif is_pvp and stage == SeriesState.MatchStage.FRAME_RESULT and last_frame_winner_side >= 0:
			tr["banner_color"] = COL_WIN if last_frame_winner_side == local_side else COL_LOSS

		for int_key in [
			"shooter",
			"shooter_side",
			"next_turn",
			"claimed_group",
			"winner_side",
			"match_winner_side",
			"frame_winner_side",
			"match_stage",
			"player_frames",
			"ai_frames",
			"race_to",
			"frame_index",
			"shot_index",
		]:
			if tr.has(int_key):
				tr[int_key] = int(tr[int_key])
		for arr_key in ["legal_pots", "obj_potted"]:
			if tr.has(arr_key) and tr[arr_key] is Array:
				var typed_ids: Array[int] = []
				for v in (tr[arr_key] as Array):
					typed_ids.append(int(v))
				tr[arr_key] = typed_ids
		if not tr.has("state") and not current_state.is_empty():
			tr["state"] = current_state.duplicate(true)
		last_turn_result = tr


func on_shot_completed(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	evaluate_turn(summary, final_state)
	return current_state.duplicate(true)


func evaluate_turn(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	if series.stage != SeriesState.MatchStage.PLAYING:
		return last_turn_result.duplicate(true)

	last_summary = summary
	shot_count += 1
	frame_shot_index += 1

	var shooter := current_turn
	var opponent := Side.AI if shooter == Side.PLAYER else Side.PLAYER
	if shooter == Side.PLAYER:
		player_shots += 1
		player_frame_shots += 1
	else:
		ai_shots += 1
		ai_frame_shots += 1

	var shooter_group_before := player_group if shooter == Side.PLAYER else ai_group

	var analysis := ShotEvaluator.analyze(summary, final_state)
	var first_hit := int(analysis["first_hit_ball_id"])
	var scratched := bool(analysis["scratched"])
	last_scratched = scratched

	# Extract time-ordered pocketed balls (non-cue object balls + 8-ball flag).
	var raw_potted: Array = (analysis.get("pocketed_balls", []) as Array).duplicate(true)
	raw_potted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("time", 0.0)) < float(b.get("time", 0.0))
	)
	var obj_potted: Array[int] = []
	var eight_potted := false
	for entry_var in raw_potted:
		if not (entry_var is Dictionary):
			continue
		var bid := int((entry_var as Dictionary).get("id", -1))
		if bid == 8:
			eight_potted = true
		elif bid > 0 and not obj_potted.has(bid):
			obj_potted.append(bid)

	# Reconstruct exact pre-shot object balls on table for visit & run-out accounting.
	var pre_shot_obj_balls: Array[int] = _collect_pre_shot_object_balls(final_state, obj_potted)
	if _last_shooter_side != shooter:
		if shooter == Side.PLAYER:
			player_visits += 1
			if player_visits == 1:
				player_first_visit_balls = pre_shot_obj_balls.duplicate()
		else:
			ai_visits += 1
			if ai_visits == 1:
				ai_first_visit_balls = pre_shot_obj_balls.duplicate()
	_last_shooter_side = shooter

	# Inspect raw events for exact cushion-after-first-hit and break-cushion counts.
	var events: Array = summary.get("events", [])
	var first_cue_hit_time := INF
	var break_cushion_obj_ids: Array[int] = []
	for ev_var in events:
		if not (ev_var is Dictionary):
			continue
		var ev := ev_var as Dictionary
		var t_ev := float(ev.get("time", 0.0))
		var ev_type := str(ev.get("type", ""))
		var ba := int(ev.get("ball_a", -1))
		var bb := int(ev.get("ball_b", -1))
		if ev_type == "ball_ball":
			if (ba == 0 and bb > 0) or (bb == 0 and ba > 0):
				if t_ev < first_cue_hit_time:
					first_cue_hit_time = t_ev
		elif ev_type == "ball_cushion":
			if ba > 0 and not break_cushion_obj_ids.has(ba):
				break_cushion_obj_ids.append(ba)

	var any_cushion_after_first_hit := false
	if first_cue_hit_time < INF:
		for ev_var in events:
			if not (ev_var is Dictionary):
				continue
			var ev := ev_var as Dictionary
			if str(ev.get("type", "")) == "ball_cushion":
				var t_ev := float(ev.get("time", 0.0))
				var ba := int(ev.get("ball_a", -1))
				if ba >= 0 and t_ev >= first_cue_hit_time - 1e-6:
					any_cushion_after_first_hit = true
					break

	# Determine shooter_was_on_eight strictly from pre-shot group status:
	# balls of shooter's group on table before this shot = (still on table in final_state) U (potted this shot).
	var shooter_was_on_eight := false
	if not table_open and shooter_group_before != Group.OPEN:
		var pre_shot_group_count := 0
		for pid in pre_shot_obj_balls:
			if _ball_belongs_to_group(pid, shooter_group_before):
				pre_shot_group_count += 1
		shooter_was_on_eight = (pre_shot_group_count == 0)

	# Commit final state before any respotting adjustments.
	current_state = final_state.duplicate(true)

	var foul := false
	var foul_reason := ""
	var just_claimed_group := false
	var claimed_group := Group.OPEN
	var legal_pots: Array[int] = []
	var kept_turn := false
	var next_turn := opponent
	var banner_text := ""
	var banner_color := COL_TURN
	var break_eight_respotted := false
	var frame_over := false
	var frame_winner_this_shot := -1
	var frame_reason_this_shot := ""

	if is_break_shot:
		# Count non-cue object balls that hit a cushion OR were pocketed on the break.
		var break_driven_ids: Array[int] = break_cushion_obj_ids.duplicate()
		for pid in obj_potted:
			if not break_driven_ids.has(pid):
				break_driven_ids.append(pid)
		if eight_potted and not break_driven_ids.has(8):
			break_driven_ids.append(8)
		var break_cushioned_count := break_driven_ids.size()

		# CBSA Chinese 8-Ball: 8-ball potted on break is ALWAYS respotted on the foot spot.
		if eight_potted:
			_respot_eight_ball()
			break_eight_respotted = true

		if scratched:
			foul = true
			foul_reason = "母球摔袋犯规"
		elif obj_potted.is_empty() and not eight_potted and break_cushioned_count < 4:
			foul = true
			foul_reason = "开球未达 4 颗球吃库犯规"

		# Break shot always ends break phase and keeps table open.
		is_break_shot = false
		table_open = true

		if foul:
			if scratched:
				_respot_cue_ball()
			ball_in_hand_required = true
			kept_turn = false
			next_turn = opponent
			last_foul_reason = foul_reason
			_record_foul(shooter)
			_reset_streak(shooter)
			banner_text = "%s：%s · %s获得自由球" % [_side_label(shooter), foul_reason, _side_label(opponent)]
			banner_color = COL_FOUL
		else:
			last_foul_reason = ""
			ball_in_hand_required = false
			for pid in obj_potted:
				legal_pots.append(pid)
			if not legal_pots.is_empty() or break_eight_respotted:
				kept_turn = true
				next_turn = shooter
				_increment_streak(shooter)
				if break_eight_respotted and legal_pots.is_empty():
					banner_text = "%s开球进黑八（已重摆置球点）· 继续击球" % _side_label(shooter)
					banner_color = COL_INFO
				else:
					var extra := "（黑八重摆）" if break_eight_respotted else ""
					banner_text = "%s开球打进 %s%s · 球局开放继续击球" % [_side_label(shooter), _format_ball_list(legal_pots), extra]
					banner_color = COL_STREAK
			else:
				kept_turn = false
				next_turn = opponent
				_reset_streak(shooter)
				banner_text = "%s合法开球 · 轮到%s击球" % [_side_label(shooter), _side_label(opponent)]
				banner_color = COL_TURN
	else:
		# Regular shot evaluation.
		if first_hit < 0:
			foul = true
			foul_reason = "母球摔袋犯规" if scratched else "空杆未碰目标球"
		elif table_open:
			if first_hit == 8:
				foul = true
				foul_reason = "开放球局不能先碰黑八"
		elif shooter_was_on_eight:
			if first_hit != 8:
				foul = true
				foul_reason = "未先碰黑八犯规"
		else:
			if not _ball_belongs_to_group(first_hit, shooter_group_before):
				foul = true
				foul_reason = "首撞错球犯规"

		if not foul and obj_potted.is_empty() and not eight_potted and first_hit > 0 and not any_cushion_after_first_hit:
			foul = true
			foul_reason = "击球后无球进袋且无球吃库"

		if scratched:
			foul = true
			if foul_reason.is_empty():
				foul_reason = "母球摔袋犯规"

		# 8-ball pocketed takes highest priority (decides current frame immediately).
		if eight_potted:
			frame_over = true
			ball_in_hand_required = false
			kept_turn = false
			var is_opponent_forfeit := false
			if not shooter_was_on_eight:
				foul = true
				is_opponent_forfeit = true
				if foul_reason.is_empty():
					foul_reason = "未清台误进黑八"
				last_foul_reason = foul_reason
				_record_foul(shooter)
				_reset_streak(shooter)
				frame_winner_this_shot = opponent
				if is_pvp:
					frame_reason_this_shot = "%s 误进黑八，%s 获胜" % [_side_label(shooter), _side_label(opponent)]
				else:
					var ai_lbl := _side_label(Side.AI)
					frame_reason_this_shot = ("误进黑八，%s获胜" % ai_lbl) if shooter == Side.PLAYER else ("%s误进黑八，你获胜" % ai_lbl)
			elif foul:
				is_opponent_forfeit = true
				last_foul_reason = foul_reason
				_record_foul(shooter)
				_reset_streak(shooter)
				frame_winner_this_shot = opponent
				if is_pvp:
					frame_reason_this_shot = "%s 打进黑八同时犯规，%s 获胜" % [_side_label(shooter), _side_label(opponent)]
				else:
					var ai_lbl2 := _side_label(Side.AI)
					frame_reason_this_shot = ("打进黑八同时犯规，%s获胜" % ai_lbl2) if shooter == Side.PLAYER else ("%s打进黑八同时犯规，你获胜" % ai_lbl2)
			else:
				last_foul_reason = ""
				legal_pots.append(8)
				_increment_streak(shooter)
				frame_winner_this_shot = shooter
				if is_pvp:
					frame_reason_this_shot = "黑八精准落袋，%s 赢得本局！" % _side_label(shooter)
				else:
					frame_reason_this_shot = "黑八精准落袋，你赢得本局！" if shooter == Side.PLAYER else ("%s稳稳收掉黑八，拿下本局！" % _side_label(Side.AI))

			if scratched:
				_respot_cue_ball()

			_finish_frame(frame_winner_this_shot, frame_reason_this_shot, shooter, is_opponent_forfeit)
			next_turn = frame_winner_this_shot
			banner_text = frame_reason_this_shot
			var win_ref_side := local_side if is_pvp else Side.PLAYER
			banner_color = COL_WIN if frame_winner_this_shot == win_ref_side else COL_LOSS
		else:
			# Open-table group claiming on legal object-ball pot.
			if table_open and not foul and not obj_potted.is_empty():
				var first_pot_id := obj_potted[0]
				claimed_group = Group.SOLIDS if is_solid(first_pot_id) else Group.STRIPES
				var opp_group := Group.STRIPES if claimed_group == Group.SOLIDS else Group.SOLIDS
				if shooter == Side.PLAYER:
					player_group = claimed_group
					ai_group = opp_group
				else:
					ai_group = claimed_group
					player_group = opp_group
				table_open = false
				just_claimed_group = true

			var active_group := claimed_group if just_claimed_group else shooter_group_before
			if not foul:
				for pid in obj_potted:
					if active_group == Group.OPEN or _ball_belongs_to_group(pid, active_group):
						legal_pots.append(pid)

			if foul:
				if scratched:
					_respot_cue_ball()
				ball_in_hand_required = true
				kept_turn = false
				next_turn = opponent
				last_foul_reason = foul_reason
				_record_foul(shooter)
				_reset_streak(shooter)
				banner_text = "%s：%s · %s获得自由球" % [_side_label(shooter), foul_reason, _side_label(opponent)]
				banner_color = COL_FOUL
			elif not legal_pots.is_empty():
				ball_in_hand_required = false
				kept_turn = true
				next_turn = shooter
				last_foul_reason = ""
				_increment_streak(shooter)
				if just_claimed_group:
					banner_text = "%s锁定%s · 继续击球" % [_side_label(shooter), get_group_display_name(claimed_group)]
					banner_color = COL_CLAIM
				else:
					banner_text = "%s打进 %s · 继续击球" % [_side_label(shooter), _format_ball_list(legal_pots)]
					banner_color = COL_STREAK
			else:
				ball_in_hand_required = false
				kept_turn = false
				next_turn = opponent
				last_foul_reason = ""
				_reset_streak(shooter)
				banner_text = "未进目标球 · 轮到%s击球" % _side_label(opponent)
				banner_color = COL_TURN

	var pot_happened := (not foul and not legal_pots.is_empty())
	if pot_happened:
		if shooter == Side.PLAYER:
			player_pot_shots += 1
			player_total_pots += legal_pots.size()
		else:
			ai_pot_shots += 1
			ai_total_pots += legal_pots.size()

	if not frame_over and not match_over:
		current_turn = next_turn
	turn_index += 1
	_sync_potted_ids(current_state)

	last_turn_result = {
		"match_id": series.match_id,
		"shooter": shooter,
		"shooter_side": shooter,
		"next_turn": next_turn,
		"kept_turn": kept_turn,
		"foul": foul,
		"foul_reason": foul_reason,
		"ball_in_hand_required": ball_in_hand_required,
		"just_claimed_group": just_claimed_group,
		"claimed_group": claimed_group,
		"match_stage": stage,
		"frame_over": frame_over,
		"frame_winner_side": frame_winner_this_shot,
		"frame_win_reason": frame_reason_this_shot,
		"match_over": match_over,
		"winner_side": winner_side,
		"match_winner_side": winner_side,
		"win_reason": win_reason,
		"player_frames": player_frames,
		"ai_frames": ai_frames,
		"race_to": race_to,
		"frame_index": frame_index,
		"shot_index": frame_shot_index,
		"is_break_and_run": last_frame_break_and_run if frame_over else false,
		"is_run_out": last_frame_run_out if frame_over else false,
		"is_full_run_out": last_frame_full_run_out if frame_over else false,
		"pot_happened": pot_happened,
		"legal_pots": legal_pots,
		"obj_potted": obj_potted,
		"eight_potted": eight_potted,
		"scratched": scratched,
		"banner_text": banner_text,
		"banner_color": banner_color,
		"state": current_state.duplicate(true),
	}
	return last_turn_result


func _collect_pre_shot_object_balls(final_state: Dictionary, obj_potted: Array[int]) -> Array[int]:
	var ids: Array[int] = []
	var src_balls: Array = final_state.get("balls", [])
	if src_balls.is_empty():
		src_balls = current_state.get("balls", [])
	for b_var in src_balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		if (is_solid(bid) or is_stripe(bid)) and not ids.has(bid):
			ids.append(bid)
	for pid in obj_potted:
		if (is_solid(pid) or is_stripe(pid)) and not ids.has(pid):
			ids.append(pid)
	ids.sort()
	return ids


func _finish_frame(
	win_side: int,
	reason: String,
	shooter_side: int,
	is_opponent_forfeit: bool
) -> void:
	last_frame_break_and_run = false
	last_frame_run_out = false
	last_frame_full_run_out = false

	if not is_opponent_forfeit and win_side == shooter_side:
		var win_visits := player_visits if win_side == Side.PLAYER else ai_visits
		var opp_visits := ai_visits if win_side == Side.PLAYER else player_visits
		var win_fouls := player_frame_fouls if win_side == Side.PLAYER else ai_frame_fouls
		var win_group := player_group if win_side == Side.PLAYER else ai_group
		var first_balls: Array[int] = player_first_visit_balls if win_side == Side.PLAYER else ai_first_visit_balls

		if win_side == breaker_side:
			if opp_visits == 0 and win_visits == 1 and win_fouls == 0:
				last_frame_break_and_run = true
		else:
			if win_visits == 1 and win_fouls == 0:
				last_frame_run_out = true
				if win_group == Group.SOLIDS or win_group == Group.STRIPES:
					var all_seven_present := true
					var start_id := 1 if win_group == Group.SOLIDS else 9
					for bid in range(start_id, start_id + 7):
						if not first_balls.has(bid):
							all_seven_present = false
							break
					if all_seven_present:
						last_frame_full_run_out = true

	if win_side == Side.PLAYER:
		if last_frame_break_and_run:
			player_break_and_runs += 1
		if last_frame_run_out:
			player_run_outs += 1
		if last_frame_full_run_out:
			player_full_run_outs += 1

	var frame_meta := {
		"shooter_side": shooter_side,
		"is_opponent_forfeit": is_opponent_forfeit,
		"is_break_and_run": last_frame_break_and_run,
		"is_run_out": last_frame_run_out,
		"is_full_run_out": last_frame_full_run_out,
		"player_visits": player_visits,
		"ai_visits": ai_visits,
		"player_frame_shots": player_frame_shots,
		"ai_frame_shots": ai_frame_shots,
		"player_frame_fouls": player_frame_fouls,
		"ai_frame_fouls": ai_frame_fouls,
	}
	series.record_frame_finish(win_side, reason, frame_meta)
	_sync_from_series()


func _ball_belongs_to_group(ball_id: int, grp: int) -> bool:
	if grp == Group.SOLIDS:
		return is_solid(ball_id)
	if grp == Group.STRIPES:
		return is_stripe(ball_id)
	return false


func _record_foul(side: int) -> void:
	if side == Side.PLAYER:
		player_fouls += 1
		player_frame_fouls += 1
	else:
		ai_fouls += 1
		ai_frame_fouls += 1


func _increment_streak(side: int) -> void:
	if side == Side.PLAYER:
		player_streak += 1
		player_best_streak = maxi(player_best_streak, player_streak)
	else:
		ai_streak += 1
		ai_best_streak = maxi(ai_best_streak, ai_streak)


func _reset_streak(side: int) -> void:
	if side == Side.PLAYER:
		player_streak = 0
	else:
		ai_streak = 0


func _side_label(side: int) -> String:
	if side == Side.PLAYER:
		return host_name if not host_name.is_empty() else "你"
	return guest_name if not guest_name.is_empty() else "小妹"


static func _side_name(side: int) -> String:
	return "你" if side == Side.PLAYER else "小妹"


static func _format_ball_list(ids: Array[int]) -> String:
	var parts: Array[String] = []
	for bid in ids:
		if bid == 8:
			parts.append("黑八")
		else:
			parts.append("%d 号" % bid)
	return "、".join(parts)


func _respot_cue_ball() -> void:
	var head_spot := Vector2(-0.635, 0.0)
	var r := 0.028575
	if sim_bridge != null:
		var geom := sim_bridge.get_table_geometry()
		var arr: Array = geom.get("head_spot", [-0.635, r, 0.0])
		if arr.size() >= 3:
			head_spot = Vector2(float(arr[0]), float(arr[2]))
		r = sim_bridge.get_ball_radius()
	_respot_ball_near(0, head_spot.x, head_spot.y, r)


func _respot_eight_ball() -> void:
	var foot_spot := Vector2(0.635, 0.0)
	var r := 0.028575
	if sim_bridge != null:
		var geom := sim_bridge.get_table_geometry()
		var arr: Array = geom.get("foot_spot", [0.635, r, 0.0])
		if arr.size() >= 3:
			foot_spot = Vector2(float(arr[0]), float(arr[2]))
		r = sim_bridge.get_ball_radius()
	_respot_ball_near(8, foot_spot.x, foot_spot.y, r)


func _respot_ball_near(ball_id: int, base_x: float, base_z: float, r: float) -> void:
	var target_x := base_x
	var target_z := base_z

	if sim_bridge != null and not sim_bridge.is_valid_ball_placement(current_state, ball_id, target_x, target_z):
		var found := false
		# For 8-ball on foot spot, CBSA shifts along the foot-rail axis first before lateral fallback.
		var offsets_x := [0.0, 0.06, -0.06, 0.12, -0.12, 0.20, -0.20, 0.32, -0.32, -0.50, 0.50]
		var offsets_z := [0.0, 0.07, -0.07, 0.14, -0.14, 0.24, -0.24, 0.36, -0.36]
		for ox in offsets_x:
			for oz in offsets_z:
				var cx := base_x + float(ox)
				var cz := base_z + float(oz)
				if sim_bridge.is_valid_ball_placement(current_state, ball_id, cx, cz):
					target_x = cx
					target_z = cz
					found = true
					break
			if found:
				break
		if not found:
			target_x = 0.0
			target_z = 0.0

	var balls: Array = current_state.get("balls", [])
	for i in range(balls.size()):
		if not (balls[i] is Dictionary):
			continue
		var b: Dictionary = balls[i]
		if int(b.get("id", -1)) == ball_id:
			b["pos"] = [target_x, r, target_z]
			b["vel"] = [0.0, 0.0, 0.0]
			b["omega"] = [0.0, 0.0, 0.0]
			b["quat"] = [0.0, 0.0, 0.0, 1.0]
			b["state"] = "stationary"
			balls[i] = b
			break
	current_state["balls"] = balls


func export_full_snapshot() -> Dictionary:
	return {
		"mode_name": mode_name,
		"difficulty": difficulty,
		"is_pvp": is_pvp,
		"pvp_aim_assist_mode": pvp_aim_assist_mode,
		"pvp_aim_assist_level": pvp_aim_assist_level,
		"pvp_allow_top_down": pvp_allow_top_down,
		"pvp_table_model_id": pvp_table_model_id,
		"pvp_allow_custom_cue": pvp_allow_custom_cue,
		"host_name": host_name,
		"guest_name": guest_name,
		"opponent_name": guest_name,
		"local_side": local_side,
		"current_turn": current_turn,
		"breaker_side": breaker_side,
		"is_break_shot": is_break_shot,
		"table_open": table_open,
		"player_group": player_group,
		"ai_group": ai_group,
		"ball_in_hand_required": ball_in_hand_required,
		"match_over": match_over,
		"winner_side": winner_side,
		"win_reason": win_reason,
		"last_turn_result": last_turn_result.duplicate(true),
		"turn_index": turn_index,
		"player_streak": player_streak,
		"ai_streak": ai_streak,
		"player_shots": player_shots,
		"ai_shots": ai_shots,
		"player_fouls": player_fouls,
		"ai_fouls": ai_fouls,
		"last_foul_reason": last_foul_reason,
		"current_state": current_state.duplicate(true),
		"potted_ids": potted_ids.duplicate(),
		"shot_count": shot_count,
		"last_scratched": last_scratched,
		"last_summary": last_summary.duplicate(true),
		"series": series.to_dict(),
		"tour_station_id": tour_station_id,
		"tour_station_name": tour_station_name,
		"tour_rules_revision": tour_rules_revision,
		"ai_style_profile": ai_style_profile.duplicate(true),
		"rule_policy": rule_policy.duplicate(true),
		"used_no_top_down_all_match": used_no_top_down_all_match,
		"used_pro_none_all_match": used_pro_none_all_match,
		"used_realistic_stroke_all_match": used_realistic_stroke_all_match,
		"_realistic_stroke_tainted": _realistic_stroke_tainted,
		"player_visits": player_visits,
		"ai_visits": ai_visits,
		"player_frame_shots": player_frame_shots,
		"ai_frame_shots": ai_frame_shots,
		"player_frame_fouls": player_frame_fouls,
		"ai_frame_fouls": ai_frame_fouls,
		"player_first_visit_balls": player_first_visit_balls.duplicate(),
		"ai_first_visit_balls": ai_first_visit_balls.duplicate(),
		"last_frame_break_and_run": last_frame_break_and_run,
		"last_frame_run_out": last_frame_run_out,
		"last_frame_full_run_out": last_frame_full_run_out,
		"frame_shot_index": frame_shot_index,
		"_last_shooter_side": _last_shooter_side,
		"player_pot_shots": player_pot_shots,
		"ai_pot_shots": ai_pot_shots,
		"player_total_pots": player_total_pots,
		"ai_total_pots": ai_total_pots,
		"player_best_streak": player_best_streak,
		"ai_best_streak": ai_best_streak,
		"player_break_and_runs": player_break_and_runs,
		"player_run_outs": player_run_outs,
		"player_full_run_outs": player_full_run_outs,
	}


func restore_full_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		return
	mode_name = str(snap.get("mode_name", mode_name))
	difficulty = str(snap.get("difficulty", difficulty))
	is_pvp = bool(snap.get("is_pvp", is_pvp))
	if snap.has("pvp_aim_assist_mode"):
		pvp_aim_assist_mode = _resolve_pvp_aim_mode(snap["pvp_aim_assist_mode"])
		pvp_aim_assist_level = LanProtocol.aim_mode_to_level(pvp_aim_assist_mode)
	elif snap.has("pvp_aim_assist_level"):
		pvp_aim_assist_mode = _resolve_pvp_aim_mode(snap["pvp_aim_assist_level"])
		pvp_aim_assist_level = LanProtocol.aim_mode_to_level(pvp_aim_assist_mode)
	pvp_allow_top_down = bool(snap.get("pvp_allow_top_down", pvp_allow_top_down))
	if snap.has("pvp_table_model_id"):
		pvp_table_model_id = _resolve_pvp_table_model(snap["pvp_table_model_id"])
	if snap.has("pvp_allow_custom_cue"):
		pvp_allow_custom_cue = bool(snap.get("pvp_allow_custom_cue", pvp_allow_custom_cue))
	host_name = str(snap.get("host_name", host_name))
	guest_name = str(snap.get("guest_name", guest_name))
	local_side = int(snap.get("local_side", local_side))
	current_turn = int(snap.get("current_turn", current_turn))
	breaker_side = int(snap.get("breaker_side", breaker_side))
	is_break_shot = bool(snap.get("is_break_shot", is_break_shot))
	table_open = bool(snap.get("table_open", table_open))
	player_group = int(snap.get("player_group", player_group))
	ai_group = int(snap.get("ai_group", ai_group))
	ball_in_hand_required = bool(snap.get("ball_in_hand_required", ball_in_hand_required))
	match_over = bool(snap.get("match_over", match_over))
	winner_side = int(snap.get("winner_side", winner_side))
	win_reason = str(snap.get("win_reason", win_reason))
	var ltr_var: Variant = snap.get("last_turn_result", {})
	last_turn_result = (ltr_var as Dictionary).duplicate(true) if ltr_var is Dictionary else {}
	turn_index = int(snap.get("turn_index", turn_index))
	player_streak = int(snap.get("player_streak", player_streak))
	ai_streak = int(snap.get("ai_streak", ai_streak))
	player_shots = int(snap.get("player_shots", player_shots))
	ai_shots = int(snap.get("ai_shots", ai_shots))
	player_fouls = int(snap.get("player_fouls", player_fouls))
	ai_fouls = int(snap.get("ai_fouls", ai_fouls))
	last_foul_reason = str(snap.get("last_foul_reason", last_foul_reason))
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

	var ser_var: Variant = snap.get("series", {})
	if ser_var is Dictionary and not (ser_var as Dictionary).is_empty():
		series.from_dict(ser_var as Dictionary)
		_sync_from_series()
	tour_station_id = str(snap.get("tour_station_id", tour_station_id))
	tour_station_name = str(snap.get("tour_station_name", tour_station_name))
	tour_rules_revision = int(snap.get("tour_rules_revision", tour_rules_revision))
	var asp_var: Variant = snap.get("ai_style_profile", {})
	ai_style_profile = (asp_var as Dictionary).duplicate(true) if asp_var is Dictionary else {}
	var rp_var: Variant = snap.get("rule_policy", {})
	rule_policy = (rp_var as Dictionary).duplicate(true) if rp_var is Dictionary else {}
	used_no_top_down_all_match = bool(snap.get("used_no_top_down_all_match", used_no_top_down_all_match))
	used_pro_none_all_match = bool(snap.get("used_pro_none_all_match", used_pro_none_all_match))
	used_realistic_stroke_all_match = bool(snap.get("used_realistic_stroke_all_match", used_realistic_stroke_all_match))
	_realistic_stroke_tainted = bool(snap.get("_realistic_stroke_tainted", not used_realistic_stroke_all_match))
	player_visits = int(snap.get("player_visits", player_visits))
	ai_visits = int(snap.get("ai_visits", ai_visits))
	player_frame_shots = int(snap.get("player_frame_shots", player_frame_shots))
	ai_frame_shots = int(snap.get("ai_frame_shots", ai_frame_shots))
	player_frame_fouls = int(snap.get("player_frame_fouls", player_frame_fouls))
	ai_frame_fouls = int(snap.get("ai_frame_fouls", ai_frame_fouls))
	player_first_visit_balls.clear()
	var pfvb_var: Variant = snap.get("player_first_visit_balls", [])
	if pfvb_var is Array:
		for bid in (pfvb_var as Array):
			player_first_visit_balls.append(int(bid))
	ai_first_visit_balls.clear()
	var afvb_var: Variant = snap.get("ai_first_visit_balls", [])
	if afvb_var is Array:
		for bid in (afvb_var as Array):
			ai_first_visit_balls.append(int(bid))
	last_frame_break_and_run = bool(snap.get("last_frame_break_and_run", last_frame_break_and_run))
	last_frame_run_out = bool(snap.get("last_frame_run_out", last_frame_run_out))
	last_frame_full_run_out = bool(snap.get("last_frame_full_run_out", last_frame_full_run_out))
	frame_shot_index = int(snap.get("frame_shot_index", frame_shot_index))
	_last_shooter_side = int(snap.get("_last_shooter_side", _last_shooter_side))
	player_pot_shots = int(snap.get("player_pot_shots", player_pot_shots))
	ai_pot_shots = int(snap.get("ai_pot_shots", ai_pot_shots))
	player_total_pots = int(snap.get("player_total_pots", player_total_pots))
	ai_total_pots = int(snap.get("ai_total_pots", ai_total_pots))
	player_best_streak = int(snap.get("player_best_streak", player_best_streak))
	ai_best_streak = int(snap.get("ai_best_streak", ai_best_streak))
	player_break_and_runs = int(snap.get("player_break_and_runs", player_break_and_runs))
	player_run_outs = int(snap.get("player_run_outs", player_run_outs))
	player_full_run_outs = int(snap.get("player_full_run_outs", player_full_run_outs))


static func _resolve_pvp_aim_mode(raw: Variant) -> String:
	if raw is String:
		var v := LanProtocol.validate_network_aim_mode(raw)
		if not v.is_empty():
			return v
	elif typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
		var v_i := LanProtocol.aim_level_to_mode(int(raw))
		if not v_i.is_empty():
			return v_i
	return "geometric_pro"


static func _resolve_pvp_table_model(raw: Variant) -> String:
	if raw is String:
		var v := LanProtocol.validate_network_table_model(raw)
		if not v.is_empty():
			return v
	return LanProtocol.DEFAULT_TABLE_MODEL
