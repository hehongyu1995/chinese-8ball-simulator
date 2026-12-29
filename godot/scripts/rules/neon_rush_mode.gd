class_name NeonRushMode
extends GameMode

## Pure L3 rules engine and state machine for Chinese 8-Ball
## "Neon Rush 90s" (霓虹极速清台 90s) arcade speed-clear mode.
##
## Strictly zero UI/Node/rendering/audio dependencies.
## Driven purely by tick(delta, balls_moving) and evaluate_shot(summary, final_balls, callout_info).
## Reuses GhostLayoutGenerator for 3-tier geometrically verified racks (6 -> 7 -> 8 -> 9 balls).
## No early 8-ball loss rule: any object ball (including ball 8) is always legal,
## and clearing all object balls on the table completes the rack for +10s bonus!

enum Stage {
	IDLE = 0,
	PLAYING = 1,
	FINISHED = 2,
	ABORTED = 3,
}

# Core timing rules
const INITIAL_TIME_SEC := 90.0
const MAX_TIME_SEC := 120.0
const OVERDRIVE_THRESHOLD_SEC := 10.0
const OVERDRIVE_SCORE_MULTIPLIER := 1.5

# Time bonuses & penalties
const TIME_BONUS_POT := 3.0
const TIME_BONUS_TRICK := 2.0
const TIME_BONUS_RACK_CLEAR := 10.0
const TIME_PENALTY_FOUL := 5.0

# Scoring rules
const BASE_POT_SCORE := 100
const STREAK_MULTIPLIERS: Array[float] = [1.0, 1.5, 2.0, 3.0, 4.0, 5.0]
const SKILL_BONUS_CLEAN_SWISH := 50
const SKILL_BONUS_BANK := 150
const SKILL_BONUS_COMBO := 120
const SKILL_BONUS_MASSE := 150
const SKILL_BONUS_MULTI_POT_STEP := 80

# Trick shot kinds eligible for the extra +2.0s time bonus
const TRICK_TIME_BONUS_KINDS: Array[String] = [
	"bank",
	"multi_bank",
	"combo",
	"carom",
	"masse",
]

# Rack progression: 6 -> 7 -> 8 -> 9 -> 9...
const INITIAL_RACK_BALLS := 6
const MAX_RACK_BALLS := 9

# Street rank thresholds & ordering
const RANK_ORDER: Array[String] = ["C", "B", "A", "S", "S+"]
const RANK_S_PLUS_SCORE := 3800
const RANK_S_PLUS_RACKS := 2
const RANK_S_SCORE := 2500
const RANK_A_SCORE := 1500
const RANK_B_SCORE := 800

# Scheme B neon street accent colors (data-only for HUD/VFX consumption)
const COL_NEON_CYAN := Color(0.10, 0.92, 0.98)
const COL_NEON_MAGENTA := Color(0.98, 0.20, 0.68)
const COL_NEON_GOLD := Color(1.00, 0.84, 0.18)
const COL_NEON_LIME := Color(0.24, 0.96, 0.56)
const COL_NEON_OVERDRIVE := Color(1.00, 0.24, 0.42)
const COL_NEON_FOUL := Color(0.98, 0.30, 0.30)
const COL_NEON_SLATE := Color(0.66, 0.74, 0.86)

# Reactive signals for HUD, audio, VFX, and haptics wiring
signal run_started(start_info: Dictionary)
signal timer_updated(time_left: float, clock_paused: bool, is_overdrive: bool)
signal score_changed(total_score: int, delta_score: int, streak: int, multiplier: float)
signal time_bonus_applied(delta_sec: float, new_time_left: float, reason: String)
signal streak_changed(streak: int, multiplier: float, broken: bool)
signal rack_cleared(racks_cleared: int, next_rack_index: int, next_ball_count: int, bonus_sec: float, next_balls: Array)
signal foul_committed(reason: String, time_penalty_sec: float, new_time_left: float)
signal overdrive_entered(time_left: float)
signal overdrive_exited(time_left: float)
signal time_expired(result_summary: Dictionary)
signal run_finished(result_summary: Dictionary)

# Run identity & setup
var run_id: String = ""
var run_seed: int = 0
var table_id: String = EquipmentCatalog.DEFAULT_TABLE_ID
var rule_policy: Dictionary = {}
var _geometry: Dictionary = {}
var _run_counter: int = 0
var _rerack_nonce: int = 0

# Live run state
var stage: int = Stage.IDLE
var time_left: float = INITIAL_TIME_SEC
var clock_paused: bool = false
var is_overdrive: bool = false
var score: int = 0
var streak: int = 0
var max_streak: int = 0
var rack_index: int = 1
var current_rack_ball_count: int = INITIAL_RACK_BALLS
var racks_cleared: int = 0
var bih_available: bool = true

# Telemetry & stats
var pots_total: int = 0
var pot_shots_total: int = 0
var shots_total: int = 0
var trick_shots_total: int = 0
var multi_pot_shots_total: int = 0
var overdrive_pots_total: int = 0
var fouls_total: int = 0
var elapsed_aiming_sec: float = 0.0
var elapsed_moving_sec: float = 0.0
var total_time_bonus_sec: float = 0.0
var total_time_penalty_sec: float = 0.0
var finish_reason: String = "idle"
var finished_at_unix: int = 0

# Latest event snapshot for HUD banners
var initial_cue_pos: Vector2 = Vector2.ZERO
var last_layout_verification: Dictionary = {}
var last_shot_result: Dictionary = {}
var last_event_text: String = ""
var last_event_color: Color = COL_NEON_CYAN
var last_time_delta: float = 0.0
var last_score_delta: int = 0


func _init() -> void:
	mode_name = "霓虹极速清台"
	rule_policy = SessionRulePolicy.for_custom_pve(table_id, true)


func get_mode_id() -> String:
	return "neon_rush"


func get_status_label() -> String:
	var od_tag := " · OVERDRIVE" if is_overdrive else ""
	return "霓虹极速清台 · 第 %d 桌 (%d球) · %.1fs%s" % [
		rack_index,
		current_rack_ball_count,
		time_left,
		od_tag,
	]


func get_hud_capabilities() -> Dictionary:
	return {
		"allow_rack_presets": false,
		"allow_ball_in_hand": bih_available and is_active(),
		"allow_undo": false,
		"allow_replay": false,
		"allow_retry_sandbox": false,
		"allow_coach_demo": false,
		"allow_stage_select": false,
		"show_task_card": false,
		"allow_aim_assist_cycle": true,
		"allow_top_down": true,
		"allow_custom_cue": true,
		"is_neon_rush": true,
		"rule_policy": rule_policy.duplicate(true),
	}


func set_geometry(geometry: Dictionary) -> void:
	if not geometry.is_empty():
		_geometry = geometry.duplicate(true)


func set_table_id(p_table_id: String) -> void:
	table_id = p_table_id if EquipmentCatalog.is_valid_table_id(p_table_id) else EquipmentCatalog.DEFAULT_TABLE_ID
	rule_policy = SessionRulePolicy.for_custom_pve(table_id, true)


func is_active() -> bool:
	return stage == Stage.PLAYING


static func get_rack_ball_count(p_rack_index: int) -> int:
	var idx := maxi(1, p_rack_index)
	return mini(INITIAL_RACK_BALLS + (idx - 1), MAX_RACK_BALLS)


static func get_streak_multiplier(p_streak: int) -> float:
	if p_streak <= 1:
		return STREAK_MULTIPLIERS[0]
	var idx := mini(p_streak - 1, STREAK_MULTIPLIERS.size() - 1)
	return STREAK_MULTIPLIERS[idx]


static func compute_rank(total_score: int, p_racks_cleared: int) -> String:
	if total_score >= RANK_S_PLUS_SCORE and p_racks_cleared >= RANK_S_PLUS_RACKS:
		return "S+"
	if total_score >= RANK_S_SCORE:
		return "S"
	if total_score >= RANK_A_SCORE:
		return "A"
	if total_score >= RANK_B_SCORE:
		return "B"
	return "C"


static func get_rank_tier_value(rank: String) -> int:
	match rank.strip_edges().to_upper():
		"C":
			return 1
		"B":
			return 2
		"A":
			return 3
		"S":
			return 4
		"S+":
			return 5
		_:
			return 0


static func get_rank_title(rank: String) -> String:
	match rank.strip_edges().to_upper():
		"S+":
			return "霓虹球王"
		"S":
			return "街头清台王"
		"A":
			return "夜场连杆手"
		"B":
			return "霓虹新秀"
		_:
			return "街头热身"


static func get_rank_color(rank: String) -> Color:
	match rank.strip_edges().to_upper():
		"S+":
			return COL_NEON_GOLD
		"S":
			return COL_NEON_MAGENTA
		"A":
			return COL_NEON_CYAN
		"B":
			return COL_NEON_LIME
		_:
			return COL_NEON_SLATE


static func get_skill_bonus_for_kind(kind: String) -> int:
	match kind.strip_edges().to_lower():
		"clean_swish":
			return SKILL_BONUS_CLEAN_SWISH
		"bank", "multi_bank":
			return SKILL_BONUS_BANK
		"combo", "carom":
			return SKILL_BONUS_COMBO
		"masse":
			return SKILL_BONUS_MASSE
		_:
			return 0


static func is_trick_time_bonus_kind(kind: String) -> bool:
	return TRICK_TIME_BONUS_KINDS.has(kind.strip_edges().to_lower())


static func get_all_ui_strings() -> Array[String]:
	var strings: Array[String] = [
		"霓虹极速清台",
		"霓虹球王",
		"街头清台王",
		"夜场连杆手",
		"霓虹新秀",
		"街头热身",
		"开局 90 秒 · 首杆手摆白球，极速连清冲榜！",
		"狂潮清台！+10.0s · 下一桌球数升级",
		"母球摔袋犯规 -5.0s · 连杆重置，立即自由球！",
		"空杆未碰球犯规 -5.0s · 连杆重置，立即自由球！",
		"未能进球 · 连杆中断",
		"OVERDRIVE 绝杀时刻 · 得分 ×1.5！",
		"时间耗尽 · 本局结算",
		"空心入袋",
		"翻袋神球",
		"传球神球",
		"弧线神球",
		"一杆多进",
	]
	return strings


func start_run(
	seed: int = 0,
	geometry: Dictionary = {},
	p_table_id: String = ""
) -> Dictionary:
	if not geometry.is_empty():
		_geometry = geometry.duplicate(true)
	elif _geometry.is_empty() and sim_bridge != null and sim_bridge.is_ready():
		_geometry = sim_bridge.get_table_geometry().duplicate(true)

	if not p_table_id.is_empty():
		set_table_id(p_table_id)

	_run_counter += 1
	_rerack_nonce = 0
	if seed != 0:
		run_seed = seed
	else:
		run_seed = int(abs(hash("nr|%d|%d|%d" % [
			int(Time.get_unix_time_from_system()),
			int(Time.get_ticks_usec()),
			_run_counter,
		])))
		if run_seed == 0:
			run_seed = 9001 + _run_counter

	run_id = "neon_rush_%d_%d_%d" % [
		int(Time.get_unix_time_from_system()),
		_run_counter,
		run_seed & 0xFFFF,
	]

	stage = Stage.PLAYING
	time_left = INITIAL_TIME_SEC
	clock_paused = false
	is_overdrive = false
	score = 0
	streak = 0
	max_streak = 0
	rack_index = 1
	current_rack_ball_count = get_rack_ball_count(rack_index)
	racks_cleared = 0
	bih_available = true

	pots_total = 0
	pot_shots_total = 0
	shots_total = 0
	shot_count = 0
	trick_shots_total = 0
	multi_pot_shots_total = 0
	overdrive_pots_total = 0
	fouls_total = 0
	elapsed_aiming_sec = 0.0
	elapsed_moving_sec = 0.0
	total_time_bonus_sec = 0.0
	total_time_penalty_sec = 0.0
	finish_reason = "in_progress"
	finished_at_unix = 0

	last_summary = {}
	last_scratched = false
	last_shot_result = {}
	last_event_text = "开局 90 秒 · 首杆手摆白球，极速连清冲榜！"
	last_event_color = COL_NEON_CYAN
	last_time_delta = 0.0
	last_score_delta = 0

	var rack_balls := _generate_rack_balls_for_index(rack_index, 0)
	var start_info := {
		"run_id": run_id,
		"seed": run_seed,
		"table_id": table_id,
		"rack_index": rack_index,
		"rack_ball_count": current_rack_ball_count,
		"balls": rack_balls.duplicate(true),
		"state": current_state.duplicate(true),
		"initial_cue_pos": initial_cue_pos,
		"bih_available": bih_available,
		"time_left": time_left,
		"hud_state": get_hud_state(),
	}
	run_started.emit(start_info.duplicate(true))
	timer_updated.emit(time_left, clock_paused, is_overdrive)
	return start_info


func notify_first_shot_committed() -> void:
	bih_available = false


func notify_shot_committed() -> void:
	bih_available = false


func set_cue_ball_position(pos_2d: Vector2) -> bool:
	if not bih_available or not is_active():
		return false
	var balls: Array = current_state.get("balls", [])
	for i in range(balls.size()):
		if not (balls[i] is Dictionary):
			continue
		var b: Dictionary = balls[i]
		if int(b.get("id", -1)) == 0:
			var r := _get_ball_radius()
			var pos_arr: Variant = b.get("pos", null)
			if pos_arr is Array and (pos_arr as Array).size() >= 3:
				r = float((pos_arr as Array)[1])
			b["pos"] = [pos_2d.x, r, pos_2d.y]
			b["vel"] = [0.0, 0.0, 0.0]
			b["omega"] = [0.0, 0.0, 0.0]
			b["state"] = "stationary"
			balls[i] = b
			current_state["balls"] = balls
			return true
	return false


func tick(delta: float, balls_moving: bool) -> Dictionary:
	if not is_active():
		return {
			"active": false,
			"stage": stage,
			"time_left": time_left,
			"delta_applied": 0.0,
			"clock_paused": false,
			"is_overdrive": false,
			"overdrive_just_entered": false,
			"overdrive_just_exited": false,
			"time_expired": stage == Stage.FINISHED,
			"hud_state": get_hud_state(),
		}

	var dt := maxf(0.0, delta)
	var prev_paused := clock_paused
	var prev_time := time_left
	var overdrive_just_entered := false
	var overdrive_just_exited := false
	var delta_applied := 0.0

	if balls_moving:
		clock_paused = true
		elapsed_moving_sec += dt
	else:
		clock_paused = false
		if dt > 0.0:
			var new_time := maxf(0.0, time_left - dt)
			delta_applied = prev_time - new_time
			time_left = new_time
			elapsed_aiming_sec += delta_applied

	var expired_now := false
	if time_left <= 0.0:
		time_left = 0.0
		expired_now = true
		_finish_run("time_up")
	else:
		var od_change := _sync_overdrive_state()
		overdrive_just_entered = bool(od_change["entered"])
		overdrive_just_exited = bool(od_change["exited"])
		if delta_applied > 0.0 or clock_paused != prev_paused or overdrive_just_entered or overdrive_just_exited:
			timer_updated.emit(time_left, clock_paused, is_overdrive)

	return {
		"active": is_active(),
		"stage": stage,
		"time_left": time_left,
		"delta_applied": delta_applied,
		"clock_paused": clock_paused,
		"is_overdrive": is_overdrive,
		"overdrive_just_entered": overdrive_just_entered,
		"overdrive_just_exited": overdrive_just_exited,
		"time_expired": expired_now,
		"hud_state": get_hud_state(),
	}


func on_shot_completed(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	var final_balls_var: Variant = final_state.get("balls", [])
	var final_balls: Array = final_balls_var as Array if final_balls_var is Array else []
	evaluate_shot(summary, final_balls, {})
	return current_state.duplicate(true)


func evaluate_shot(
	summary: Dictionary,
	final_balls: Array,
	callout_info: Dictionary = {}
) -> Dictionary:
	if not is_active():
		var snap := last_shot_result.duplicate(true)
		snap["ignored"] = true
		snap["active"] = false
		snap["hud_state"] = get_hud_state()
		return snap

	bih_available = false
	shots_total += 1
	shot_count += 1
	last_summary = summary.duplicate(true)

	# Build authoritative post-shot state dictionary.
	var final_state := _resolve_final_state(summary, final_balls)
	var analysis := ShotEvaluator.analyze(summary, final_state)
	var first_hit := int(analysis["first_hit_ball_id"])
	var scratched := bool(analysis["scratched"]) or _is_cue_ball_pocketed(final_state)
	last_scratched = scratched

	var pocketed_object_ids: Array[int] = []
	for pid_var in analysis.get("pocketed_ids", []):
		var pid := int(pid_var)
		if pid > 0 and not pocketed_object_ids.has(pid):
			pocketed_object_ids.append(pid)

	current_state = final_state.duplicate(true)
	_sync_potted_ids(current_state)

	# Determine Overdrive state at shot resolution BEFORE applying this shot's time delta.
	var overdrive_active_for_shot := is_overdrive
	var overdrive_mult := OVERDRIVE_SCORE_MULTIPLIER if overdrive_active_for_shot else 1.0

	# Check fouls: cue ball scratch OR air-ball no-hit (no early-8-ball penalty!).
	var is_no_hit := (not scratched) and (first_hit < 0) and pocketed_object_ids.is_empty()
	var is_foul := scratched or is_no_hit

	var outcome := "miss"
	var foul_reason := ""
	var base_points := 0
	var skill_bonus := 0
	var multi_pot_bonus := 0
	var points_earned := 0
	var streak_mult := 1.0
	var effective_mult := 1.0
	var is_trick_shot := false
	var matched_callout_kinds: Array[String] = []
	var raw_time_delta := 0.0
	var actual_time_delta := 0.0
	var time_capped := false
	var did_clear_rack := false
	var reracked_after_foul := false
	var next_rack_balls: Array = []
	var streak_broken := false

	if is_foul:
		fouls_total += 1
		var had_streak := streak > 0
		streak = 0
		streak_broken = had_streak
		streak_mult = get_streak_multiplier(0)
		effective_mult = streak_mult
		bih_available = true

		if scratched:
			outcome = "foul_scratch"
			foul_reason = "母球摔袋犯规 -5.0s · 连杆重置，立即自由球！"
			_respot_cue_ball_safely()
		else:
			outcome = "foul_no_hit"
			foul_reason = "空杆未碰球犯规 -5.0s · 连杆重置，立即自由球！"

		# Guard against an empty table if the last object ball fell on a scratch shot.
		if _get_alive_object_ids(current_state).is_empty():
			_rerack_nonce += 1
			next_rack_balls = _generate_rack_balls_for_index(rack_index, _rerack_nonce)
			reracked_after_foul = true

		var old_t := time_left
		raw_time_delta = -TIME_PENALTY_FOUL
		time_left = maxf(0.0, time_left - TIME_PENALTY_FOUL)
		actual_time_delta = time_left - old_t
		total_time_penalty_sec += absf(actual_time_delta)

		last_event_text = foul_reason
		last_event_color = COL_NEON_FOUL
		last_time_delta = actual_time_delta
		last_score_delta = 0

		streak_changed.emit(streak, streak_mult, streak_broken)
		foul_committed.emit(foul_reason, TIME_PENALTY_FOUL, time_left)
		time_bonus_applied.emit(actual_time_delta, time_left, outcome)

		if time_left <= 0.0:
			_finish_run("time_up")
		else:
			_sync_overdrive_state()
			timer_updated.emit(time_left, clock_paused, is_overdrive)

	elif not pocketed_object_ids.is_empty():
		var pot_count := pocketed_object_ids.size()
		pots_total += pot_count
		pot_shots_total += 1
		streak += 1
		max_streak = maxi(max_streak, streak)
		streak_mult = get_streak_multiplier(streak)
		effective_mult = streak_mult * overdrive_mult

		# Extract callout kinds for skill scoring and trick time bonus.
		matched_callout_kinds = _extract_callout_kinds(summary, pocketed_object_ids, callout_info)
		for kind in matched_callout_kinds:
			skill_bonus += get_skill_bonus_for_kind(kind)
			if is_trick_time_bonus_kind(kind):
				is_trick_shot = true
		if bool(callout_info.get("is_trick", false)):
			is_trick_shot = true

		if is_trick_shot:
			trick_shots_total += 1
		if pot_count >= 2:
			multi_pot_shots_total += 1
			multi_pot_bonus = SKILL_BONUS_MULTI_POT_STEP * (pot_count - 1)
		if overdrive_active_for_shot:
			overdrive_pots_total += 1

		base_points = int(round(float(BASE_POT_SCORE * pot_count) * streak_mult))
		var pre_overdrive_points := base_points + skill_bonus + multi_pot_bonus
		points_earned = int(round(float(pre_overdrive_points) * overdrive_mult))
		score += points_earned

		# Compute time bonus: +3.0s per legally potted ball, +2.0s trick bonus, +10.0s rack clear.
		raw_time_delta = TIME_BONUS_POT * float(pot_count)
		if is_trick_shot:
			raw_time_delta += TIME_BONUS_TRICK

		var remaining_after := _get_alive_object_ids(current_state)
		if remaining_after.is_empty():
			did_clear_rack = true
			racks_cleared += 1
			raw_time_delta += TIME_BONUS_RACK_CLEAR
			outcome = "rack_cleared"
		else:
			outcome = "pot"

		var old_t := time_left
		var uncapped_t := time_left + raw_time_delta
		time_capped = uncapped_t > MAX_TIME_SEC + 1e-6
		time_left = clampf(uncapped_t, 0.0, MAX_TIME_SEC)
		actual_time_delta = time_left - old_t
		total_time_bonus_sec += maxf(0.0, actual_time_delta)

		last_time_delta = actual_time_delta
		last_score_delta = points_earned

		if did_clear_rack:
			next_rack_balls = build_next_rack_balls()
			last_event_text = "狂潮清台！+10.0s · 第 %d 桌 (%d球)" % [rack_index, current_rack_ball_count]
			last_event_color = COL_NEON_GOLD
		else:
			last_event_text = _build_pot_banner(pot_count, matched_callout_kinds, points_earned, actual_time_delta, overdrive_active_for_shot)
			last_event_color = COL_NEON_OVERDRIVE if overdrive_active_for_shot else (COL_NEON_MAGENTA if is_trick_shot else COL_NEON_CYAN)

		score_changed.emit(score, points_earned, streak, effective_mult)
		streak_changed.emit(streak, streak_mult, false)
		time_bonus_applied.emit(actual_time_delta, time_left, outcome)

		if did_clear_rack:
			rack_cleared.emit(
				racks_cleared,
				rack_index,
				current_rack_ball_count,
				TIME_BONUS_RACK_CLEAR,
				next_rack_balls.duplicate(true)
			)

		_sync_overdrive_state()
		timer_updated.emit(time_left, clock_paused, is_overdrive)

	else:
		# Legal hit, 0 balls potted -> normal miss, resets streak without time penalty or BIH.
		outcome = "miss"
		var had_streak := streak > 0
		streak = 0
		streak_broken = had_streak
		streak_mult = get_streak_multiplier(0)
		effective_mult = streak_mult * overdrive_mult
		last_event_text = "未能进球 · 连杆中断"
		last_event_color = COL_NEON_SLATE
		last_time_delta = 0.0
		last_score_delta = 0
		if streak_broken:
			streak_changed.emit(streak, streak_mult, true)

	last_shot_result = {
		"run_id": run_id,
		"shot_index": shots_total,
		"outcome": outcome,
		"foul": is_foul,
		"foul_reason": foul_reason,
		"scratched": scratched,
		"no_hit": is_no_hit,
		"first_hit_ball_id": first_hit,
		"pocketed_ids": pocketed_object_ids,
		"pot_count": pocketed_object_ids.size(),
		"callout_kinds": matched_callout_kinds,
		"is_trick_shot": is_trick_shot,
		"overdrive_active": overdrive_active_for_shot,
		"base_points": base_points,
		"skill_bonus": skill_bonus,
		"multi_pot_bonus": multi_pot_bonus,
		"streak": streak,
		"max_streak": max_streak,
		"streak_broken": streak_broken,
		"streak_multiplier": streak_mult,
		"overdrive_multiplier": overdrive_mult,
		"effective_multiplier": effective_mult,
		"points_earned": points_earned,
		"total_score": score,
		"time_delta": actual_time_delta,
		"time_bonus_raw": raw_time_delta,
		"time_capped": time_capped,
		"time_left": time_left,
		"rack_cleared": did_clear_rack,
		"racks_cleared": racks_cleared,
		"reracked_after_foul": reracked_after_foul,
		"rack_index": rack_index,
		"rack_ball_count": current_rack_ball_count,
		"next_rack_balls": next_rack_balls.duplicate(true),
		"bih_available": bih_available,
		"remaining_object_ids": _get_alive_object_ids(current_state),
		"is_overdrive": is_overdrive,
		"active": is_active(),
		"run_over": not is_active(),
		"banner_text": last_event_text,
		"banner_color": last_event_color,
		"state": current_state.duplicate(true),
		"hud_state": get_hud_state(),
		"result_summary": get_result_summary() if not is_active() else {},
	}
	return last_shot_result.duplicate(true)


func build_next_rack_balls() -> Array:
	rack_index += 1
	current_rack_ball_count = get_rack_ball_count(rack_index)
	_rerack_nonce = 0
	bih_available = true
	return _generate_rack_balls_for_index(rack_index, 0)


func abort_run() -> Dictionary:
	if is_active():
		_finish_run("aborted")
	return get_result_summary()


func get_hud_state() -> Dictionary:
	var remaining_ids := _get_alive_object_ids(current_state)
	var cur_mult := get_streak_multiplier(streak)
	var next_mult := get_streak_multiplier(streak + 1)
	var od_mult := OVERDRIVE_SCORE_MULTIPLIER if is_overdrive else 1.0
	return {
		"run_id": run_id,
		"active": is_active(),
		"stage": stage,
		"stage_name": _stage_name(stage),
		"time_left": time_left,
		"max_time": MAX_TIME_SEC,
		"initial_time": INITIAL_TIME_SEC,
		"clock_paused": clock_paused,
		"is_overdrive": is_overdrive,
		"overdrive_multiplier": od_mult,
		"score": score,
		"streak": streak,
		"max_streak": max_streak,
		"multiplier": cur_mult,
		"next_multiplier": next_mult,
		"effective_multiplier": cur_mult * od_mult,
		"rack_index": rack_index,
		"rack_ball_count": current_rack_ball_count,
		"racks_cleared": racks_cleared,
		"remaining_balls": remaining_ids.size(),
		"remaining_ball_ids": remaining_ids,
		"pots_total": pots_total,
		"trick_shots_total": trick_shots_total,
		"fouls_total": fouls_total,
		"shots_total": shots_total,
		"bih_available": bih_available,
		"current_rank": compute_rank(score, racks_cleared),
		"last_event_text": last_event_text,
		"last_event_color": last_event_color,
		"last_time_delta": last_time_delta,
		"last_score_delta": last_score_delta,
	}


func get_result_summary() -> Dictionary:
	var rank := compute_rank(score, racks_cleared)
	var accuracy := (float(pot_shots_total) / float(shots_total)) if shots_total > 0 else 0.0
	var ts := finished_at_unix if finished_at_unix > 0 else int(Time.get_unix_time_from_system())
	return {
		"run_id": run_id,
		"seed": run_seed,
		"table_id": table_id,
		"score": score,
		"rank": rank,
		"rank_title": get_rank_title(rank),
		"rank_color": get_rank_color(rank),
		"pots": pots_total,
		"racks_cleared": racks_cleared,
		"max_streak": max_streak,
		"best_streak": max_streak,
		"trick_shots": trick_shots_total,
		"multi_pot_shots": multi_pot_shots_total,
		"overdrive_pots": overdrive_pots_total,
		"fouls": fouls_total,
		"shots": shots_total,
		"pot_shots": pot_shots_total,
		"accuracy": accuracy,
		"time_left": time_left,
		"elapsed_aiming_sec": elapsed_aiming_sec,
		"elapsed_moving_sec": elapsed_moving_sec,
		"total_time_bonus_sec": total_time_bonus_sec,
		"total_time_penalty_sec": total_time_penalty_sec,
		"finish_reason": finish_reason,
		"finished_at_unix": ts,
		"timestamp_unix": ts,
	}


func _generate_rack_balls_for_index(p_rack_index: int, nonce: int) -> Array:
	var n := get_rack_ball_count(p_rack_index)
	current_rack_ball_count = n
	var seed_str := "neon_rush|%d|rack:%d" % [run_seed, p_rack_index]
	if nonce > 0:
		seed_str += "|rerack:%d" % nonce

	var geom := _geometry
	if geom.is_empty() and sim_bridge != null and sim_bridge.is_ready():
		geom = sim_bridge.get_table_geometry()

	var gen := GhostLayoutGenerator.generate_layout(n, table_id, seed_str, geom, sim_bridge)
	current_state = (gen.get("state", {}) as Dictionary).duplicate(true)
	var cue_v: Variant = gen.get("initial_cue_pos", Vector2.ZERO)
	initial_cue_pos = cue_v as Vector2 if cue_v is Vector2 else _extract_cue_pos_2d(current_state)
	var ver_v: Variant = gen.get("verification", {})
	last_layout_verification = (ver_v as Dictionary).duplicate(true) if ver_v is Dictionary else {}
	_sync_potted_ids(current_state)
	var balls_var: Variant = current_state.get("balls", [])
	return (balls_var as Array).duplicate(true) if balls_var is Array else []


func _resolve_final_state(summary: Dictionary, final_balls: Array) -> Dictionary:
	if not final_balls.is_empty():
		return {"balls": final_balls.duplicate(true)}

	# Defensive fallback if caller passed an empty Array: mark pocketed balls from summary.
	var fallback_state := current_state.duplicate(true)
	var pocketed_lookup: Dictionary = {}
	for ev_var in summary.get("events", []):
		if ev_var is Dictionary and str((ev_var as Dictionary).get("type", "")) == "ball_pocketed":
			var bid := int((ev_var as Dictionary).get("ball_a", -1))
			if bid >= 0:
				pocketed_lookup[bid] = true
	var balls: Array = fallback_state.get("balls", [])
	for i in range(balls.size()):
		if balls[i] is Dictionary:
			var b: Dictionary = balls[i]
			var bid := int(b.get("id", -1))
			if pocketed_lookup.has(bid):
				b["state"] = "pocketed"
				balls[i] = b
	fallback_state["balls"] = balls
	return fallback_state


func _extract_callout_kinds(
	summary: Dictionary,
	pocketed_object_ids: Array[int],
	callout_info: Dictionary
) -> Array[String]:
	var kinds: Array[String] = []
	if pocketed_object_ids.is_empty():
		return kinds

	# 1. Explicit pre-classified callouts list: {"callouts": [dict, ...]}
	var raw_callouts: Variant = callout_info.get("callouts", null)
	if raw_callouts is Array and not (raw_callouts as Array).is_empty():
		for co_var in (raw_callouts as Array):
			if co_var is Dictionary:
				var co := co_var as Dictionary
				if bool(co.get("is_scratch", false)) or int(co.get("ball_id", 1)) == 0:
					continue
				var k := str(co.get("kind", "")).strip_edges().to_lower()
				if not k.is_empty():
					kinds.append(k)
		if not kinds.is_empty():
			return kinds

	# 2. Explicit kind list: {"kinds": ["bank", "clean_swish"]}
	var raw_kinds: Variant = callout_info.get("kinds", null)
	if raw_kinds is Array and not (raw_kinds as Array).is_empty():
		for kv in (raw_kinds as Array):
			var k := str(kv).strip_edges().to_lower()
			if not k.is_empty():
				kinds.append(k)
		if not kinds.is_empty():
			return kinds

	# 3. Single explicit kind dict: {"kind": "bank"}
	var single_kind := str(callout_info.get("kind", "")).strip_edges().to_lower()
	if not single_kind.is_empty():
		kinds.append(single_kind)
		if pocketed_object_ids.size() > 1:
			var auto_rest := ShotCalloutClassifier.classify_shot_pockets(summary)
			for i in range(1, mini(auto_rest.size(), pocketed_object_ids.size())):
				kinds.append(str(auto_rest[i].get("kind", "")).strip_edges().to_lower())
		return kinds

	# 4. Auto-classify via ShotCalloutClassifier (forwarding optional shot_input).
	var shot_input_var: Variant = callout_info.get("shot_input", {})
	var shot_input: Dictionary = shot_input_var as Dictionary if shot_input_var is Dictionary else {}
	var classified := ShotCalloutClassifier.classify_shot_pockets(summary, shot_input, false)
	for co in classified:
		var k := str(co.get("kind", "")).strip_edges().to_lower()
		if not k.is_empty():
			kinds.append(k)
	return kinds


func _sync_overdrive_state() -> Dictionary:
	var should_be_overdrive := is_active() and time_left > 0.0 and time_left <= OVERDRIVE_THRESHOLD_SEC + 1e-6
	var entered := false
	var exited := false
	if should_be_overdrive and not is_overdrive:
		is_overdrive = true
		entered = true
		overdrive_entered.emit(time_left)
	elif not should_be_overdrive and is_overdrive:
		is_overdrive = false
		exited = true
		overdrive_exited.emit(time_left)
	return {"entered": entered, "exited": exited}


func _finish_run(reason: String) -> void:
	if stage == Stage.FINISHED or stage == Stage.ABORTED:
		return
	var was_overdrive := is_overdrive
	is_overdrive = false
	clock_paused = false
	finish_reason = reason
	finished_at_unix = int(Time.get_unix_time_from_system())
	stage = Stage.ABORTED if reason == "aborted" else Stage.FINISHED

	if was_overdrive:
		overdrive_exited.emit(time_left)
	if reason == "time_up":
		last_event_text = "时间耗尽 · 本局结算"
		last_event_color = COL_NEON_GOLD

	timer_updated.emit(time_left, false, false)
	var summary := get_result_summary()
	if reason == "time_up":
		time_expired.emit(summary.duplicate(true))
	run_finished.emit(summary.duplicate(true))


func _build_pot_banner(
	pot_count: int,
	kinds: Array[String],
	points_earned: int,
	time_delta: float,
	od_active: bool
) -> String:
	var tag := "进球"
	if pot_count >= 2:
		tag = "一杆 %d 进" % pot_count
	elif kinds.has("masse"):
		tag = "弧线神球"
	elif kinds.has("multi_bank") or kinds.has("bank"):
		tag = "翻袋神球"
	elif kinds.has("combo") or kinds.has("carom"):
		tag = "传球神球"
	elif kinds.has("clean_swish"):
		tag = "空心入袋"

	var od_str := " · OVERDRIVE ×1.5" if od_active else ""
	return "%s +%d 分 · +%.1fs · %d 连杆%s" % [tag, points_earned, time_delta, streak, od_str]


func _get_ball_radius() -> float:
	if not _geometry.is_empty():
		return float(_geometry.get("ball_radius", 0.028575))
	if sim_bridge != null and sim_bridge.is_ready():
		return sim_bridge.get_ball_radius()
	return 0.028575


func _respot_cue_ball_safely() -> void:
	var r := _get_ball_radius()
	var base_x := -0.635
	var base_z := 0.0
	var geom := _geometry
	if geom.is_empty() and sim_bridge != null and sim_bridge.is_ready():
		geom = sim_bridge.get_table_geometry()
	var hs_var: Variant = geom.get("head_spot", null)
	if hs_var is Array and (hs_var as Array).size() >= 3:
		base_x = float((hs_var as Array)[0])
		base_z = float((hs_var as Array)[2])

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
					var pa: Variant = b.get("pos", null)
					if pa is Array and (pa as Array).size() >= 3:
						var p2 := Vector2(float((pa as Array)[0]), float((pa as Array)[2]))
						if Vector2(cx, cz).distance_to(p2) < 2.2 * r:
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
	var updated := false
	for i in range(balls.size()):
		if balls[i] is Dictionary and int((balls[i] as Dictionary).get("id", -1)) == 0:
			var b: Dictionary = balls[i]
			b["pos"] = [target_x, r, target_z]
			b["vel"] = [0.0, 0.0, 0.0]
			b["omega"] = [0.0, 0.0, 0.0]
			b["quat"] = [0.0, 0.0, 0.0, 1.0]
			b["state"] = "stationary"
			balls[i] = b
			updated = true
			break
	if not updated:
		balls.push_front({
			"id": 0,
			"pos": [target_x, r, target_z],
			"vel": [0.0, 0.0, 0.0],
			"omega": [0.0, 0.0, 0.0],
			"quat": [0.0, 0.0, 0.0, 1.0],
			"state": "stationary",
		})
	current_state["balls"] = balls


static func _stage_name(s: int) -> String:
	match s:
		Stage.PLAYING:
			return "playing"
		Stage.FINISHED:
			return "finished"
		Stage.ABORTED:
			return "aborted"
		_:
			return "idle"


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
