class_name GhostChallengeMode
extends GameMode

## Pure L3 rules engine for Chinese 8-Ball "Beat the Ghost" (幽灵清台) mode.
## Supports Practice, Certified Race-to-3, Daily First Run, and Daily Best runs.
## Strictly decoupled from rendering, audio, persistence, and UI presentation.

enum GhostSubMode {
	PRACTICE = 0,
	CERTIFIED = 1,
	DAILY_FIRST = 2,
	DAILY_BEST = 3,
}

enum GhostStage {
	PLAYING = 0,
	FRAME_RESULT = 1,
	SERIES_RESULT = 2,
	ABORTED = 3,
}

const COL_WIN := Color(0.18, 0.90, 0.56)
const COL_LOSS := Color(0.96, 0.30, 0.30)
const COL_FOUL := Color(0.98, 0.38, 0.32)
const COL_STREAK := Color(0.20, 0.88, 0.66)
const COL_INFO := Color(0.28, 0.84, 0.98)

var run_id: String = ""
var sub_mode: int = GhostSubMode.PRACTICE
var stage: int = GhostStage.PLAYING
var ball_count: int = 5
var table_id: String = EquipmentCatalog.DEFAULT_TABLE_ID
var cue_id: String = EquipmentCatalog.DEFAULT_CUE_ID
var tip_id: String = EquipmentCatalog.DEFAULT_TIP_ID
var race_to: int = 1
var frame_index: int = 1
var player_frames: int = 0
var ghost_frames: int = 0
var daily_id: String = ""
var seed_base: String = ""
var current_frame_seed: String = ""
var physics_revision: String = MatchPhysicsProfile.PHYSICS_REVISION
var rule_policy: Dictionary = {}

# Ball-in-hand is ONLY available before the first shot of each frame.
var bih_available: bool = true
var frame_shot_index: int = 0
var total_run_shots: int = 0
var cleared_in_frame: int = 0
var best_cleared_in_run: int = 0
var continued_after_miss: bool = false

# Monotonic degrade-only integrity flags for the entire run.
var used_sight_or_harder_all_run: bool = true
var used_pro_none_all_run: bool = true
var used_no_top_down_all_run: bool = true
var used_realistic_stroke_all_run: bool = false
var _realistic_stroke_tainted: bool = false

var last_frame_won: bool = false
var last_frame_reason: String = ""
var last_frame_failed_ball_idx: int = 0
var last_frame_start_state: Dictionary = {}
var last_failed_layout_state: Dictionary = {}
var last_failed_layout_meta: Dictionary = {}
var last_shot_result: Dictionary = {}
var run_won: bool = false
var run_over: bool = false

var initial_cue_pos: Vector2 = Vector2.ZERO
var last_layout_verification: Dictionary = {}
var frame_history: Array[Dictionary] = []


func _init() -> void:
	mode_name = "幽灵清台"
	rule_policy = SessionRulePolicy.for_ghost_practice(table_id)


static func get_sub_mode_name(mode_enum: int) -> String:
	match mode_enum:
		GhostSubMode.CERTIFIED:
			return "certified"
		GhostSubMode.DAILY_FIRST:
			return "daily_first"
		GhostSubMode.DAILY_BEST:
			return "daily_best"
		_:
			return "practice"


static func get_sub_mode_display_name(mode_enum: int) -> String:
	match mode_enum:
		GhostSubMode.CERTIFIED:
			return "认证抢局"
		GhostSubMode.DAILY_FIRST:
			return "每日首战"
		GhostSubMode.DAILY_BEST:
			return "每日刷分"
		_:
			return "练习清台"


static func parse_sub_mode(raw: Variant) -> int:
	if typeof(raw) == TYPE_INT or typeof(raw) == TYPE_FLOAT:
		return clampi(int(raw), GhostSubMode.PRACTICE, GhostSubMode.DAILY_BEST)
	var s := str(raw).strip_edges().to_lower()
	match s:
		"certified":
			return GhostSubMode.CERTIFIED
		"daily_first":
			return GhostSubMode.DAILY_FIRST
		"daily_best":
			return GhostSubMode.DAILY_BEST
		_:
			return GhostSubMode.PRACTICE


func get_mode_id() -> String:
	return "ghost_challenge"


func get_status_label() -> String:
	var sub_label := get_sub_mode_display_name(sub_mode)
	if race_to > 1:
		return "幽灵清台 · %s · %d球 (抢%d · %d:%d)" % [
			sub_label,
			ball_count,
			race_to,
			player_frames,
			ghost_frames,
		]
	return "幽灵清台 · %s · %d球" % [sub_label, ball_count]


func get_hud_capabilities() -> Dictionary:
	var allowed_modes: Array = rule_policy.get("allowed_aim_modes", [])
	var allow_cycle := allowed_modes.is_empty() or allowed_modes.size() > 1
	return {
		"allow_rack_presets": false,
		"allow_ball_in_hand": bih_available and stage == GhostStage.PLAYING,
		"allow_undo": bool(rule_policy.get("allow_undo", sub_mode == GhostSubMode.PRACTICE)),
		"allow_replay": true,
		"allow_retry_sandbox": bool(rule_policy.get("allow_retry_sandbox", true)),
		"allow_coach_demo": false,
		"allow_stage_select": false,
		"show_task_card": false,
		"allow_aim_assist_cycle": allow_cycle,
		"allow_top_down": bool(rule_policy.get("allow_top_down", true)),
		"allow_custom_cue": bool(rule_policy.get("allow_cue_tip_change", true)),
		"is_ghost_challenge": true,
		"rule_policy": rule_policy.duplicate(true),
	}


func start_run(cfg: Dictionary, geometry: Dictionary) -> Dictionary:
	sub_mode = parse_sub_mode(cfg.get("sub_mode", GhostSubMode.PRACTICE))
	ball_count = clampi(
		int(cfg.get("ball_count", 5)),
		GhostLayoutGenerator.MIN_BALL_COUNT,
		GhostLayoutGenerator.MAX_BALL_COUNT
	)

	var req_table := str(cfg.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID))
	table_id = req_table if EquipmentCatalog.is_valid_table_id(req_table) else EquipmentCatalog.DEFAULT_TABLE_ID
	var req_cue := str(cfg.get("cue_id", EquipmentCatalog.DEFAULT_CUE_ID))
	cue_id = req_cue if EquipmentCatalog.is_valid_cue_id(req_cue) else EquipmentCatalog.DEFAULT_CUE_ID
	var req_tip := str(cfg.get("tip_id", EquipmentCatalog.DEFAULT_TIP_ID))
	tip_id = req_tip if EquipmentCatalog.is_valid_tip_id(req_tip) else EquipmentCatalog.DEFAULT_TIP_ID

	var req_rev := str(cfg.get("physics_revision", MatchPhysicsProfile.PHYSICS_REVISION)).strip_edges()
	physics_revision = req_rev if not req_rev.is_empty() else MatchPhysicsProfile.PHYSICS_REVISION

	daily_id = str(cfg.get("daily_id", "")).strip_edges()
	if _is_daily_sub_mode() and daily_id.is_empty():
		daily_id = GhostLayoutGenerator.get_local_daily_id()

	var default_race := 1 if sub_mode == GhostSubMode.PRACTICE else 3
	race_to = clampi(int(cfg.get("race_to", default_race)), 1, 5)

	var req_run_id := str(cfg.get("run_id", "")).strip_edges()
	if not req_run_id.is_empty():
		run_id = req_run_id
	elif sub_mode == GhostSubMode.DAILY_FIRST:
		run_id = "daily_first_%s" % daily_id
	else:
		run_id = "ghost_%s_%d_%x" % [
			get_sub_mode_name(sub_mode),
			int(Time.get_unix_time_from_system()),
			randi(),
		]

	var req_seed_base := str(cfg.get("seed_base", "")).strip_edges()
	if not req_seed_base.is_empty():
		seed_base = req_seed_base
	elif _is_daily_sub_mode():
		seed_base = "%s|%s|%s|%s" % [
			daily_id,
			GhostLayoutGenerator.LAYOUT_GEN_VERSION,
			physics_revision,
			table_id,
		]
	else:
		seed_base = "%s|%s|%d" % [run_id, table_id, ball_count]

	var req_policy: Variant = cfg.get("rule_policy", {})
	if req_policy is Dictionary and not (req_policy as Dictionary).is_empty():
		rule_policy = (req_policy as Dictionary).duplicate(true)
	else:
		match sub_mode:
			GhostSubMode.PRACTICE:
				rule_policy = SessionRulePolicy.for_ghost_practice(table_id)
			GhostSubMode.CERTIFIED:
				rule_policy = SessionRulePolicy.for_ghost_certified(
					table_id,
					ball_count,
					str(cfg.get("max_aim_mode", ""))
				)
			_:
				var allowed_var: Variant = cfg.get("allowed_aim_modes", [])
				var allowed_arr: Array = allowed_var if allowed_var is Array else []
				if allowed_arr.is_empty():
					var spec := GhostLayoutGenerator.get_daily_spec(daily_id, physics_revision)
					allowed_arr = spec.get("allowed_aim_modes", [])
				rule_policy = SessionRulePolicy.for_ghost_daily(table_id, allowed_arr)

	stage = GhostStage.PLAYING
	frame_index = 1
	player_frames = 0
	ghost_frames = 0
	frame_shot_index = 0
	total_run_shots = 0
	shot_count = 0
	cleared_in_frame = 0
	best_cleared_in_run = 0
	continued_after_miss = false
	used_sight_or_harder_all_run = true
	used_pro_none_all_run = true
	used_no_top_down_all_run = true
	used_realistic_stroke_all_run = false
	_realistic_stroke_tainted = false
	last_frame_won = false
	last_frame_reason = ""
	last_frame_failed_ball_idx = 0
	last_failed_layout_state = {}
	last_failed_layout_meta = {}
	last_shot_result = {}
	last_summary = {}
	last_scratched = false
	run_won = false
	run_over = false
	frame_history.clear()

	if cfg.has("initial_aim_mode"):
		record_session_aim_mode(str(cfg.get("initial_aim_mode", "")))
	if cfg.has("initial_realistic_stroke"):
		record_stroke_mode_used(bool(cfg.get("initial_realistic_stroke", false)))

	var custom_state_var: Variant = cfg.get("custom_start_state", {})
	if custom_state_var is Dictionary and not (custom_state_var as Dictionary).is_empty() \
			and (custom_state_var as Dictionary).has("balls"):
		current_state = (custom_state_var as Dictionary).duplicate(true)
		current_frame_seed = str(cfg.get("custom_seed_str", "%s|custom" % seed_base))
		initial_cue_pos = _extract_cue_pos_2d(current_state)
		var alive_objs := _get_alive_object_ids(current_state)
		if alive_objs.size() >= GhostLayoutGenerator.MIN_BALL_COUNT \
				and alive_objs.size() <= GhostLayoutGenerator.MAX_BALL_COUNT:
			ball_count = alive_objs.size()
		last_layout_verification = GhostLayoutGenerator.verify_layout(
			current_state, table_id, geometry, sim_bridge
		)
	else:
		_generate_current_frame_layout(geometry)

	bih_available = true
	last_frame_start_state = current_state.duplicate(true)
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func notify_first_shot_committed() -> void:
	bih_available = false


func set_cue_ball_position(pos_2d: Vector2) -> bool:
	if not bih_available or stage != GhostStage.PLAYING:
		return false
	var balls: Array = current_state.get("balls", [])
	for i in range(balls.size()):
		if not (balls[i] is Dictionary):
			continue
		var b: Dictionary = balls[i]
		if int(b.get("id", -1)) == 0:
			var r := 0.028575
			var pos_arr: Variant = b.get("pos", null)
			if pos_arr is Array and (pos_arr as Array).size() >= 3:
				r = float((pos_arr as Array)[1])
			elif sim_bridge != null:
				r = sim_bridge.get_ball_radius()
			b["pos"] = [pos_2d.x, r, pos_2d.y]
			b["vel"] = [0.0, 0.0, 0.0]
			b["omega"] = [0.0, 0.0, 0.0]
			b["state"] = "stationary"
			balls[i] = b
			current_state["balls"] = balls
			return true
	return false


func on_shot_completed(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	var pre_state := current_state.duplicate(true)
	evaluate_shot_outcome(pre_state, summary, final_state)
	return current_state.duplicate(true)


func evaluate_shot_outcome(
	pre_shot_state: Dictionary,
	summary: Dictionary,
	final_state: Dictionary
) -> Dictionary:
	if stage != GhostStage.PLAYING:
		return last_shot_result.duplicate(true)

	# 1. Determine pre-shot alive object balls (strictly before this stroke).
	var effective_pre := pre_shot_state if not pre_shot_state.is_empty() else current_state
	var pre_ordinary: Array[int] = []
	var pre_eight_alive := false
	for b_var in effective_pre.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		if bid == 8:
			pre_eight_alive = true
		elif bid > 0 and not pre_ordinary.has(bid):
			pre_ordinary.append(bid)
	pre_ordinary.sort()

	# 2. Consume BIH immediately and advance shot counters.
	bih_available = false
	frame_shot_index += 1
	total_run_shots += 1
	shot_count += 1
	last_summary = summary.duplicate(true)

	var analysis := ShotEvaluator.analyze(summary, final_state)
	var first_hit := int(analysis["first_hit_ball_id"])
	var scratched := bool(analysis["scratched"])
	last_scratched = scratched

	var pocketed_ids: Array = analysis.get("pocketed_ids", [])
	var eight_potted := pocketed_ids.has(8)
	var potted_ordinary: Array[int] = []
	for pid_var in pocketed_ids:
		var pid := int(pid_var)
		if pid > 0 and pid != 8 and not potted_ordinary.has(pid):
			potted_ordinary.append(pid)
	potted_ordinary.sort()

	current_state = final_state.duplicate(true)
	_sync_potted_ids(current_state)

	# 3. Practice-only post-miss continuation mode (never counts as certified win).
	if continued_after_miss:
		if scratched:
			_respot_cue_ball_safely()
		var rem_after := _get_alive_object_ids(current_state)
		var practice_done := rem_after.is_empty()
		if practice_done:
			if player_frames >= race_to or ghost_frames >= race_to:
				stage = GhostStage.SERIES_RESULT
				run_over = true
			else:
				stage = GhostStage.FRAME_RESULT
				run_over = false
			run_won = false
		last_shot_result = {
			"run_id": run_id,
			"frame_index": frame_index,
			"shot_index": frame_shot_index,
			"outcome": "practice_finished" if practice_done else "practice_continue",
			"continued_after_miss": true,
			"foul": scratched,
			"scratched": scratched,
			"first_hit_ball_id": first_hit,
			"potted_ordinary": potted_ordinary,
			"eight_potted": eight_potted,
			"frame_over": practice_done,
			"frame_won": false,
			"failed_ball_idx": last_frame_failed_ball_idx,
			"stage": stage,
			"run_over": run_over,
			"run_won": false,
			"player_frames": player_frames,
			"ghost_frames": ghost_frames,
			"cleared_in_frame": cleared_in_frame,
			"remaining_object_ids": rem_after,
			"banner_text": "残局练完（不计认证）" if practice_done else "继续练球 · 剩余 %d 球" % rem_after.size(),
			"banner_color": COL_INFO,
			"state": current_state.duplicate(true),
		}
		return last_shot_result.duplicate(true)

	# 4. Foul / scratch / illegal first hit check (based strictly on pre-shot alive set).
	var is_foul := false
	var foul_reason := ""
	var outcome := ""

	if scratched:
		is_foul = true
		foul_reason = "母球摔袋犯规，幽灵拿下本局"
		outcome = "foul_scratch"
	elif first_hit < 0:
		is_foul = true
		foul_reason = "空杆未碰目标球，幽灵拿下本局"
		outcome = "foul_no_hit"
	elif not pre_ordinary.is_empty() and not pre_ordinary.has(first_hit):
		is_foul = true
		foul_reason = "普通球未清完先碰黑八犯规，幽灵拿下本局" if first_hit == 8 else "首撞非法目标球犯规，幽灵拿下本局"
		outcome = "foul_wrong_first_hit"
	elif pre_ordinary.is_empty() and pre_eight_alive and first_hit != 8:
		is_foul = true
		foul_reason = "收黑八阶段未先碰黑八犯规，幽灵拿下本局"
		outcome = "foul_wrong_first_hit"

	var frame_over := false
	var frame_won := false
	var banner_text := ""
	var banner_color := COL_INFO

	if is_foul:
		frame_over = true
		frame_won = false
		var fail_idx := clampi(cleared_in_frame + 1, 1, ball_count)
		_record_frame_finish(false, foul_reason, fail_idx)
		banner_text = foul_reason
		banner_color = COL_FOUL
	# 5. Early 8-ball pocketed (including ordinary ball + 8-ball in the same shot!).
	elif eight_potted and not pre_ordinary.is_empty():
		frame_over = true
		frame_won = false
		outcome = "early_eight"
		var reason := "普通球未清完提前进黑八，幽灵拿下本局"
		var fail_idx := clampi(cleared_in_frame + 1, 1, ball_count)
		_record_frame_finish(false, reason, fail_idx)
		banner_text = reason
		banner_color = COL_LOSS
	# 6. Legal 8-ball pot after all ordinary balls were already cleared before this shot.
	elif eight_potted and pre_ordinary.is_empty():
		frame_over = true
		frame_won = true
		outcome = "frame_cleared"
		cleared_in_frame = ball_count
		best_cleared_in_run = maxi(best_cleared_in_run, cleared_in_frame)
		var reason := "一杆清台！黑八稳稳落袋，你赢下本局！"
		_record_frame_finish(true, reason, 0)
		banner_text = reason
		banner_color = COL_WIN
	# 7. Legal ordinary ball(s) potted without foul -> keep shooting!
	elif not potted_ordinary.is_empty():
		frame_over = false
		frame_won = false
		outcome = "continue"
		var rem_now := _get_alive_object_ids(current_state)
		cleared_in_frame = clampi(ball_count - rem_now.size(), 0, ball_count)
		best_cleared_in_run = maxi(best_cleared_in_run, cleared_in_frame)
		if rem_now.size() == 1 and rem_now[0] == 8:
			banner_text = "普通球全清！稳稳收掉黑八即可清台"
		else:
			banner_text = "连清 %d/%d 球 · 继续击球" % [cleared_in_frame, ball_count]
		banner_color = COL_STREAK
	# 8. Legal hit, 0 balls potted -> normal miss, Ghost takes 1 frame!
	else:
		frame_over = true
		frame_won = false
		outcome = "miss"
		var reason := "未能进球断杆，幽灵拿下本局"
		var fail_idx := clampi(cleared_in_frame + 1, 1, ball_count)
		_record_frame_finish(false, reason, fail_idx)
		banner_text = reason
		banner_color = COL_LOSS

	last_shot_result = {
		"run_id": run_id,
		"frame_index": frame_index,
		"shot_index": frame_shot_index,
		"outcome": outcome,
		"continued_after_miss": false,
		"foul": is_foul,
		"foul_reason": foul_reason,
		"scratched": scratched,
		"first_hit_ball_id": first_hit,
		"potted_ordinary": potted_ordinary,
		"eight_potted": eight_potted,
		"frame_over": frame_over,
		"frame_won": frame_won,
		"failed_ball_idx": last_frame_failed_ball_idx if frame_over else 0,
		"stage": stage,
		"run_over": run_over,
		"run_won": run_won,
		"player_frames": player_frames,
		"ghost_frames": ghost_frames,
		"cleared_in_frame": cleared_in_frame,
		"best_cleared_in_run": best_cleared_in_run,
		"remaining_object_ids": _get_alive_object_ids(current_state),
		"banner_text": banner_text,
		"banner_color": banner_color,
		"state": current_state.duplicate(true),
	}
	return last_shot_result.duplicate(true)


func advance_frame(geometry: Dictionary) -> Dictionary:
	if stage != GhostStage.FRAME_RESULT:
		return {}
	frame_index += 1
	stage = GhostStage.PLAYING
	bih_available = true
	frame_shot_index = 0
	cleared_in_frame = 0
	last_scratched = false
	last_summary = {}
	last_shot_result = {}
	_generate_current_frame_layout(geometry)
	last_frame_start_state = current_state.duplicate(true)
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func continue_after_miss_in_practice() -> bool:
	if sub_mode != GhostSubMode.PRACTICE:
		return false
	if stage == GhostStage.PLAYING or stage == GhostStage.ABORTED:
		return false
	if _get_alive_object_ids(current_state).is_empty():
		return false
	continued_after_miss = true
	stage = GhostStage.PLAYING
	run_over = false
	run_won = false
	bih_available = false
	if _is_cue_ball_pocketed(current_state):
		_respot_cue_ball_safely()
	return true


func abort_run() -> void:
	stage = GhostStage.ABORTED
	run_over = false
	run_won = false


func record_session_aim_mode(mode_id: String) -> void:
	if mode_id != "pro_none":
		used_pro_none_all_run = false
	if mode_id != "pro_none" and mode_id != "sight_line":
		used_sight_or_harder_all_run = false


func record_top_down_used() -> void:
	used_no_top_down_all_run = false


func record_stroke_mode_used(is_realistic: bool) -> void:
	if not is_realistic:
		used_realistic_stroke_all_run = false
		_realistic_stroke_tainted = true
	elif not _realistic_stroke_tainted:
		used_realistic_stroke_all_run = true


func is_certified_eligible() -> bool:
	return sub_mode != GhostSubMode.PRACTICE and not continued_after_miss


func get_remaining_object_ids() -> Array[int]:
	return _get_alive_object_ids(current_state)


func get_ghost_snapshot() -> Dictionary:
	var hist_copy: Array[Dictionary] = []
	for item in frame_history:
		hist_copy.append(item.duplicate(true))
	return {
		"run_id": run_id,
		"sub_mode": sub_mode,
		"sub_mode_name": get_sub_mode_name(sub_mode),
		"sub_mode_label": get_sub_mode_display_name(sub_mode),
		"stage": stage,
		"ball_count": ball_count,
		"table_id": table_id,
		"cue_id": cue_id,
		"tip_id": tip_id,
		"race_to": race_to,
		"frame_index": frame_index,
		"player_frames": player_frames,
		"ghost_frames": ghost_frames,
		"daily_id": daily_id,
		"seed_base": seed_base,
		"current_frame_seed": current_frame_seed,
		"physics_revision": physics_revision,
		"rule_policy": rule_policy.duplicate(true),
		"bih_available": bih_available,
		"frame_shot_index": frame_shot_index,
		"total_run_shots": total_run_shots,
		"cleared_in_frame": cleared_in_frame,
		"best_cleared_in_run": best_cleared_in_run,
		"continued_after_miss": continued_after_miss,
		"is_certified_eligible": is_certified_eligible(),
		"used_sight_or_harder_all_run": used_sight_or_harder_all_run,
		"used_pro_none_all_run": used_pro_none_all_run,
		"used_no_top_down_all_run": used_no_top_down_all_run,
		"used_realistic_stroke_all_run": used_realistic_stroke_all_run,
		"last_frame_won": last_frame_won,
		"last_frame_reason": last_frame_reason,
		"last_frame_failed_ball_idx": last_frame_failed_ball_idx,
		"has_failed_layout": not last_failed_layout_state.is_empty(),
		"last_failed_layout_meta": last_failed_layout_meta.duplicate(true),
		"last_shot_result": last_shot_result.duplicate(true),
		"run_won": run_won,
		"run_over": run_over,
		"remaining_object_ids": _get_alive_object_ids(current_state),
		"initial_cue_pos": initial_cue_pos,
		"frame_history": hist_copy,
	}


func export_full_snapshot() -> Dictionary:
	var hist_copy: Array[Dictionary] = []
	for item in frame_history:
		hist_copy.append(item.duplicate(true))
	return {
		"mode_name": mode_name,
		"run_id": run_id,
		"sub_mode": sub_mode,
		"stage": stage,
		"ball_count": ball_count,
		"table_id": table_id,
		"cue_id": cue_id,
		"tip_id": tip_id,
		"race_to": race_to,
		"frame_index": frame_index,
		"player_frames": player_frames,
		"ghost_frames": ghost_frames,
		"daily_id": daily_id,
		"seed_base": seed_base,
		"current_frame_seed": current_frame_seed,
		"physics_revision": physics_revision,
		"rule_policy": rule_policy.duplicate(true),
		"bih_available": bih_available,
		"frame_shot_index": frame_shot_index,
		"total_run_shots": total_run_shots,
		"cleared_in_frame": cleared_in_frame,
		"best_cleared_in_run": best_cleared_in_run,
		"continued_after_miss": continued_after_miss,
		"used_sight_or_harder_all_run": used_sight_or_harder_all_run,
		"used_pro_none_all_run": used_pro_none_all_run,
		"used_no_top_down_all_run": used_no_top_down_all_run,
		"used_realistic_stroke_all_run": used_realistic_stroke_all_run,
		"_realistic_stroke_tainted": _realistic_stroke_tainted,
		"last_frame_won": last_frame_won,
		"last_frame_reason": last_frame_reason,
		"last_frame_failed_ball_idx": last_frame_failed_ball_idx,
		"last_frame_start_state": last_frame_start_state.duplicate(true),
		"last_failed_layout_state": last_failed_layout_state.duplicate(true),
		"last_failed_layout_meta": last_failed_layout_meta.duplicate(true),
		"last_shot_result": last_shot_result.duplicate(true),
		"run_won": run_won,
		"run_over": run_over,
		"initial_cue_pos": [initial_cue_pos.x, initial_cue_pos.y],
		"last_layout_verification": last_layout_verification.duplicate(true),
		"frame_history": hist_copy,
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
	run_id = str(snap.get("run_id", run_id))
	sub_mode = parse_sub_mode(snap.get("sub_mode", sub_mode))
	stage = clampi(int(snap.get("stage", stage)), GhostStage.PLAYING, GhostStage.ABORTED)
	ball_count = clampi(
		int(snap.get("ball_count", ball_count)),
		GhostLayoutGenerator.MIN_BALL_COUNT,
		GhostLayoutGenerator.MAX_BALL_COUNT
	)
	table_id = str(snap.get("table_id", table_id))
	cue_id = str(snap.get("cue_id", cue_id))
	tip_id = str(snap.get("tip_id", tip_id))
	race_to = clampi(int(snap.get("race_to", race_to)), 1, 5)
	frame_index = maxi(1, int(snap.get("frame_index", frame_index)))
	player_frames = maxi(0, int(snap.get("player_frames", player_frames)))
	ghost_frames = maxi(0, int(snap.get("ghost_frames", ghost_frames)))
	daily_id = str(snap.get("daily_id", daily_id))
	seed_base = str(snap.get("seed_base", seed_base))
	current_frame_seed = str(snap.get("current_frame_seed", current_frame_seed))
	physics_revision = str(snap.get("physics_revision", physics_revision))
	var rp_var: Variant = snap.get("rule_policy", {})
	rule_policy = (rp_var as Dictionary).duplicate(true) if rp_var is Dictionary else {}
	bih_available = bool(snap.get("bih_available", bih_available))
	frame_shot_index = maxi(0, int(snap.get("frame_shot_index", frame_shot_index)))
	total_run_shots = maxi(0, int(snap.get("total_run_shots", total_run_shots)))
	cleared_in_frame = maxi(0, int(snap.get("cleared_in_frame", cleared_in_frame)))
	best_cleared_in_run = maxi(0, int(snap.get("best_cleared_in_run", best_cleared_in_run)))
	continued_after_miss = bool(snap.get("continued_after_miss", continued_after_miss))
	used_sight_or_harder_all_run = bool(snap.get("used_sight_or_harder_all_run", used_sight_or_harder_all_run))
	used_pro_none_all_run = bool(snap.get("used_pro_none_all_run", used_pro_none_all_run))
	used_no_top_down_all_run = bool(snap.get("used_no_top_down_all_run", used_no_top_down_all_run))
	used_realistic_stroke_all_run = bool(snap.get("used_realistic_stroke_all_run", used_realistic_stroke_all_run))
	_realistic_stroke_tainted = bool(snap.get("_realistic_stroke_tainted", not used_realistic_stroke_all_run))
	last_frame_won = bool(snap.get("last_frame_won", last_frame_won))
	last_frame_reason = str(snap.get("last_frame_reason", last_frame_reason))
	last_frame_failed_ball_idx = maxi(0, int(snap.get("last_frame_failed_ball_idx", last_frame_failed_ball_idx)))

	var lfss_var: Variant = snap.get("last_frame_start_state", {})
	last_frame_start_state = (lfss_var as Dictionary).duplicate(true) if lfss_var is Dictionary else {}
	var lfls_var: Variant = snap.get("last_failed_layout_state", {})
	last_failed_layout_state = (lfls_var as Dictionary).duplicate(true) if lfls_var is Dictionary else {}
	var lflm_var: Variant = snap.get("last_failed_layout_meta", {})
	last_failed_layout_meta = (lflm_var as Dictionary).duplicate(true) if lflm_var is Dictionary else {}
	var lsr_var: Variant = snap.get("last_shot_result", {})
	last_shot_result = (lsr_var as Dictionary).duplicate(true) if lsr_var is Dictionary else {}

	run_over = (stage == GhostStage.SERIES_RESULT)
	run_won = bool(snap.get("run_won", false)) and run_over and (not continued_after_miss)

	var icp_var: Variant = snap.get("initial_cue_pos", null)
	if icp_var is Vector2:
		initial_cue_pos = icp_var as Vector2
	elif icp_var is Array and (icp_var as Array).size() >= 2:
		var arr := icp_var as Array
		initial_cue_pos = Vector2(float(arr[0]), float(arr[1]))

	var llv_var: Variant = snap.get("last_layout_verification", {})
	last_layout_verification = (llv_var as Dictionary).duplicate(true) if llv_var is Dictionary else {}

	frame_history.clear()
	var fh_var: Variant = snap.get("frame_history", [])
	if fh_var is Array:
		for item in (fh_var as Array):
			if item is Dictionary:
				frame_history.append((item as Dictionary).duplicate(true))

	var cs_var: Variant = snap.get("current_state", {})
	current_state = (cs_var as Dictionary).duplicate(true) if cs_var is Dictionary else {}
	potted_ids.clear()
	var pids_var: Variant = snap.get("potted_ids", [])
	if pids_var is Array:
		for pid in (pids_var as Array):
			potted_ids.append(int(pid))
	shot_count = maxi(0, int(snap.get("shot_count", shot_count)))
	last_scratched = bool(snap.get("last_scratched", last_scratched))
	var ls_var: Variant = snap.get("last_summary", {})
	last_summary = (ls_var as Dictionary).duplicate(true) if ls_var is Dictionary else {}


func _is_daily_sub_mode() -> bool:
	return sub_mode == GhostSubMode.DAILY_FIRST or sub_mode == GhostSubMode.DAILY_BEST


func _generate_current_frame_layout(geometry: Dictionary) -> void:
	if _is_daily_sub_mode():
		current_frame_seed = GhostLayoutGenerator.make_daily_seed(
			daily_id, table_id, frame_index, physics_revision
		)
	else:
		current_frame_seed = "%s|frame:%d" % [seed_base, frame_index]

	var res := GhostLayoutGenerator.generate_layout(
		ball_count, table_id, current_frame_seed, geometry, sim_bridge
	)
	current_state = (res.get("state", {}) as Dictionary).duplicate(true)
	var cue_v: Variant = res.get("initial_cue_pos", Vector2.ZERO)
	initial_cue_pos = cue_v as Vector2 if cue_v is Vector2 else _extract_cue_pos_2d(current_state)
	var ver_v: Variant = res.get("verification", {})
	last_layout_verification = (ver_v as Dictionary).duplicate(true) if ver_v is Dictionary else {}


func _record_frame_finish(won: bool, reason: String, failed_ball_idx: int) -> void:
	last_frame_won = won
	last_frame_reason = reason
	last_frame_failed_ball_idx = 0 if won else failed_ball_idx
	if won:
		player_frames += 1
	else:
		ghost_frames += 1
		last_failed_layout_state = last_frame_start_state.duplicate(true)
		last_failed_layout_meta = {
			"table_id": table_id,
			"ball_count": ball_count,
			"seed_str": current_frame_seed,
			"frame_index": frame_index,
			"failed_ball_idx": last_frame_failed_ball_idx,
			"reason": reason,
		}

	frame_history.append({
		"frame_index": frame_index,
		"seed_str": current_frame_seed,
		"won": won,
		"reason": reason,
		"cleared_in_frame": cleared_in_frame,
		"failed_ball_idx": last_frame_failed_ball_idx,
		"frame_shots": frame_shot_index,
		"player_frames_after": player_frames,
		"ghost_frames_after": ghost_frames,
	})

	if player_frames >= race_to or ghost_frames >= race_to:
		stage = GhostStage.SERIES_RESULT
		run_over = true
		run_won = (player_frames >= race_to) and (not continued_after_miss)
	else:
		stage = GhostStage.FRAME_RESULT
		run_over = false
		run_won = false


static func _get_alive_object_ids(state: Dictionary) -> Array[int]:
	var ids: Array[int] = []
	for b_var in state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		if bid > 0 and not ids.has(bid):
			ids.append(bid)
	ids.sort()
	return ids


static func _is_cue_ball_pocketed(state: Dictionary) -> bool:
	for b_var in state.get("balls", []):
		if b_var is Dictionary and int((b_var as Dictionary).get("id", -1)) == 0:
			return str((b_var as Dictionary).get("state", "stationary")) == "pocketed"
	return false


static func _extract_cue_pos_2d(state: Dictionary) -> Vector2:
	for b_var in state.get("balls", []):
		if b_var is Dictionary and int((b_var as Dictionary).get("id", -1)) == 0:
			var p: Variant = (b_var as Dictionary).get("pos", null)
			if p is Array and (p as Array).size() >= 3:
				return Vector2(float((p as Array)[0]), float((p as Array)[2]))
	return Vector2.ZERO


func _respot_cue_ball_safely() -> void:
	var r := 0.028575
	var base_x := -0.635
	var base_z := 0.0
	if sim_bridge != null and sim_bridge.is_ready():
		r = sim_bridge.get_ball_radius()
		var geom := sim_bridge.get_table_geometry()
		var hs: Array = geom.get("head_spot", [-0.635, r, 0.0])
		if hs.size() >= 3:
			base_x = float(hs[0])
			base_z = float(hs[2])

	var target_x := base_x
	var target_z := base_z
	var offsets_x: Array[float] = [0.0, -0.10, 0.10, -0.22, 0.22, 0.40, -0.40, 0.60]
	var offsets_z: Array[float] = [0.0, 0.10, -0.10, 0.22, -0.22, 0.36, -0.36]
	var found := false
	for ox in offsets_x:
		for oz in offsets_z:
			var cx := clampf(base_x + ox, -1.18, 1.18)
			var cz := clampf(base_z + oz, -0.54, 0.54)
			if sim_bridge != null and sim_bridge.is_ready():
				if sim_bridge.is_valid_ball_placement(current_state, 0, cx, cz):
					target_x = cx
					target_z = cz
					found = true
					break
			else:
				var clear := true
				for b_var in current_state.get("balls", []):
					if not (b_var is Dictionary):
						continue
					var b := b_var as Dictionary
					if int(b.get("id", -1)) == 0 or str(b.get("state", "")) == "pocketed":
						continue
					var pa: Array = b.get("pos", [0.0, r, 0.0])
					if pa.size() >= 3 and Vector2(cx, cz).distance_to(Vector2(float(pa[0]), float(pa[2]))) < 2.2 * r:
						clear = false
						break
				if clear:
					target_x = cx
					target_z = cz
					found = true
					break
		if found:
			break

	var balls: Array = current_state.get("balls", [])
	for i in range(balls.size()):
		if balls[i] is Dictionary and int((balls[i] as Dictionary).get("id", -1)) == 0:
			var b: Dictionary = balls[i]
			b["pos"] = [target_x, r, target_z]
			b["vel"] = [0.0, 0.0, 0.0]
			b["omega"] = [0.0, 0.0, 0.0]
			b["quat"] = [0.0, 0.0, 0.0, 1.0]
			b["state"] = "stationary"
			balls[i] = b
			break
	current_state["balls"] = balls
