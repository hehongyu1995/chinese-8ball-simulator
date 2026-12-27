class_name ChallengeMode
extends GameMode

## Polymorphic Academy Challenge Mode supporting single-shot and multi-shot stages,
## guided coach mode, smart physics-based Chinese coach feedback, and star persistence.

var active_stage: Dictionary = {}
var progress_store: ProgressStore = null
var step_index: int = 0
var shots_taken: int = 0
var guided_mode: bool = false
var attempt_count: int = 0
var total_jaw_hits: int = 0
var last_eval_result: Dictionary = {}
var mastery_trial: bool = false
var _master_used_physics_lab: bool = false


func _init(store: ProgressStore = null) -> void:
	mode_name = "教学挑战"
	progress_store = store if store != null else ProgressStore.new()


func get_mode_id() -> String:
	return "challenge"


func get_status_label() -> String:
	if active_stage.is_empty():
		return "教学挑战"
	return "挑战 · %s %s" % [str(active_stage.get("id", "")), str(active_stage.get("title", ""))]


func get_hud_capabilities() -> Dictionary:
	return {
		"allow_rack_presets": false,
		"allow_ball_in_hand": false,
		"allow_undo": true,
		"allow_coach_demo": true,
		"allow_stage_select": true,
		"show_task_card": true,
		"allow_aim_assist_cycle": true,
	}


func start_stage(stage: Dictionary, keep_guided: bool = false) -> Dictionary:
	active_stage = stage.duplicate(true)
	step_index = 0
	shots_taken = 0
	shot_count = 0
	total_jaw_hits = 0
	attempt_count += 1
	last_scratched = false
	last_summary = {}
	last_eval_result = {}
	_master_used_physics_lab = false
	if not keep_guided:
		guided_mode = false
	current_state = {"balls": active_stage.get("balls", []).duplicate(true)}
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func reset_stage(preserve_guided: bool = true) -> Dictionary:
	return start_stage(active_stage, preserve_guided)


func set_guided_mode(enabled: bool) -> void:
	guided_mode = enabled


func set_mastery_trial(enabled: bool) -> void:
	mastery_trial = enabled
	if enabled:
		_master_used_physics_lab = false


func record_master_eligibility(used_physics_lab: bool) -> void:
	if used_physics_lab:
		_master_used_physics_lab = true


func is_master_eligible() -> bool:
	return mastery_trial and not _master_used_physics_lab


func export_full_snapshot() -> Dictionary:
	return {
		"mode_name": mode_name,
		"active_stage": active_stage.duplicate(true),
		"step_index": step_index,
		"shots_taken": shots_taken,
		"guided_mode": guided_mode,
		"attempt_count": attempt_count,
		"total_jaw_hits": total_jaw_hits,
		"last_eval_result": last_eval_result.duplicate(true),
		"mastery_trial": mastery_trial,
		"master_used_physics_lab": _master_used_physics_lab,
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
	var st_var: Variant = snap.get("active_stage", {})
	active_stage = (st_var as Dictionary).duplicate(true) if st_var is Dictionary else {}
	step_index = int(snap.get("step_index", step_index))
	shots_taken = int(snap.get("shots_taken", shots_taken))
	guided_mode = bool(snap.get("guided_mode", guided_mode))
	attempt_count = int(snap.get("attempt_count", attempt_count))
	total_jaw_hits = int(snap.get("total_jaw_hits", total_jaw_hits))
	var ler_var: Variant = snap.get("last_eval_result", {})
	last_eval_result = (ler_var as Dictionary).duplicate(true) if ler_var is Dictionary else {}
	mastery_trial = bool(snap.get("mastery_trial", mastery_trial))
	_master_used_physics_lab = bool(snap.get("master_used_physics_lab", _master_used_physics_lab))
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


func get_active_target_ball_id() -> int:
	var targets: Array = active_stage.get("target_ball_ids", [])
	if targets.is_empty():
		return -1
	var idx := clampi(step_index, 0, targets.size() - 1)
	return int(targets[idx])


func get_active_required_pocket_id() -> int:
	var step_pockets: Array = active_stage.get("step_pockets", [])
	if not step_pockets.is_empty():
		var idx := clampi(step_index, 0, step_pockets.size() - 1)
		return int(step_pockets[idx])
	return int(active_stage.get("required_pocket_id", -1))


func get_active_coach_shot() -> Dictionary:
	var shots: Array = active_stage.get("coach_shots", [])
	if shots.is_empty():
		return {}
	var idx := clampi(step_index, 0, shots.size() - 1)
	return (shots[idx] as Dictionary).duplicate(true)


func get_active_coach_caption() -> String:
	var captions: Array = active_stage.get("coach_demo_captions", [])
	if captions.is_empty():
		return ""
	var idx := clampi(step_index, 0, captions.size() - 1)
	return str(captions[idx])


func get_total_steps() -> int:
	var targets: Array = active_stage.get("target_ball_ids", [])
	return maxi(1, targets.size())


func get_best_stars() -> int:
	if active_stage.is_empty() or progress_store == null:
		return 0
	return progress_store.get_stage_stars(str(active_stage.get("id", "")))


func get_sand_table_markers() -> Dictionary:
	if active_stage.is_empty():
		return {}
	var targets: Array = active_stage.get("target_ball_ids", [])
	var step_pockets: Array = active_stage.get("step_pockets", [])
	var req_pocket := get_active_required_pocket_id()
	var pocket_ids: Array[int] = []
	if not step_pockets.is_empty():
		for p in step_pockets:
			var pid := int(p)
			if pid >= 0 and not pocket_ids.has(pid):
				pocket_ids.append(pid)
	elif req_pocket >= 0:
		pocket_ids.append(req_pocket)

	var helper_ids: Array[int] = []
	for h in active_stage.get("helper_ball_ids", []):
		helper_ids.append(int(h))

	var obstacle_ids: Array[int] = []
	for o in active_stage.get("obstacle_ball_ids", []):
		obstacle_ids.append(int(o))

	var target_ids: Array[int] = []
	for t in targets:
		target_ids.append(int(t))

	return {
		"state": current_state,
		"cue_ball_id": 0,
		"target_ball_ids": target_ids,
		"active_target_id": get_active_target_ball_id(),
		"helper_ball_ids": helper_ids,
		"obstacle_ball_ids": obstacle_ids,
		"pocket_ids": pocket_ids,
		"active_pocket_id": req_pocket,
		"require_bank": bool(active_stage.get("require_bank", false)),
		"require_combo": bool(active_stage.get("require_combo", false)),
		"target_zone": active_stage.get("target_zone", {}),
		"bank_rail_z": float(active_stage.get("bank_rail_z", -0.635)),
		"coach_shots": active_stage.get("coach_shots", []),
		"step_index": step_index,
		"step_pockets": step_pockets,
	}


func get_task_card_info() -> Dictionary:
	if active_stage.is_empty():
		return {}
	var total_steps := get_total_steps()
	var active_target := get_active_target_ball_id()
	var req_pocket := get_active_required_pocket_id()
	var step_label := ""
	if total_steps > 1:
		step_label = "第 %d/%d 杆" % [step_index + 1, total_steps]
	var obj_parts: Array[String] = []
	if active_target > 0:
		if req_pocket >= 0:
			obj_parts.append("打进 %d 号 → %s" % [active_target, _pocket_name(req_pocket)])
		else:
			obj_parts.append("打进 %d 号球" % active_target)
	if bool(active_stage.get("require_bank", false)):
		obj_parts.append("需一库翻袋")
	if bool(active_stage.get("require_combo", false)):
		obj_parts.append("需传球组合进袋")
	var req_cush := int(active_stage.get("require_cue_cushions", 0))
	if req_cush > 0:
		obj_parts.append("母球至少吃 %d 库" % req_cush)
	var zone: Dictionary = active_stage.get("target_zone", {})
	if bool(zone.get("enabled", false)):
		if bool(active_stage.get("require_zone_for_pass", false)):
			obj_parts.append("母球停入走位区")
		else:
			obj_parts.append("三星：停入内金圈")
	return {
		"id": str(active_stage.get("id", "")),
		"tier_label": str(active_stage.get("tier_label", "")),
		"title": str(active_stage.get("title", "")),
		"skill_tag": str(active_stage.get("skill_tag", "")),
		"step_label": step_label,
		"objective": " · ".join(obj_parts),
		"coach_tip": str(active_stage.get("coach_recipe", "")),
		"guided_mode": guided_mode,
		"best_stars": get_best_stars(),
		"mastery_trial": mastery_trial,
		"master_cleared": (progress_store != null and progress_store.is_stage_master_cleared(str(active_stage.get("id", "")))),
		"master_eligible": is_master_eligible(),
		"recipe_collapsed_default": mastery_trial,
	}


func on_shot_completed(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	last_summary = summary
	current_state = final_state.duplicate(true)
	shot_count += 1
	shots_taken += 1
	var analysis := ShotEvaluator.analyze(summary, final_state)
	last_scratched = bool(analysis["scratched"])
	_sync_potted_ids(current_state)
	return current_state.duplicate(true)


func evaluate_player_shot(summary: Dictionary, final_state: Dictionary) -> Dictionary:
	var analysis := ShotEvaluator.analyze(summary, final_state)
	var scratched := bool(analysis["scratched"])
	var pocketed_ids: Array = analysis["pocketed_ids"]
	var first_hit := int(analysis["first_hit_ball_id"])
	var pre_banked: Array = analysis["pre_pocket_banked_ids"]
	var combo_pocketed: Array = analysis["combo_pocketed_ids"]
	var cue_cushions := int(analysis["cue_cushion_hits"])
	var jaw_hits: Array = analysis["jaw_hit_ball_ids"]
	var ball_positions: Dictionary = analysis["ball_positions"]

	if not jaw_hits.is_empty():
		total_jaw_hits += jaw_hits.size()

	var target_id := get_active_target_ball_id()
	var req_pocket := get_active_required_pocket_id()
	var forbid_pockets: Array = active_stage.get("forbid_pocket_ids", [])
	var forbid_first_hits: Array = active_stage.get("forbid_hit_first_ids", [])
	var require_bank := bool(active_stage.get("require_bank", false))
	var require_combo := bool(active_stage.get("require_combo", false))
	var require_cue_cushions := int(active_stage.get("require_cue_cushions", 0))
	var require_zone_for_pass := bool(active_stage.get("require_zone_for_pass", false))
	var max_shots := int(active_stage.get("max_shots", 1))
	var total_steps := get_total_steps()
	var zone: Dictionary = active_stage.get("target_zone", {})
	var zone_enabled := bool(zone.get("enabled", false))
	var zone_pos: Vector2 = zone.get("pos", Vector2.ZERO)
	var outer_r := float(zone.get("outer_radius", 0.22))
	var bull_r := float(zone.get("bullseye_radius", 0.10))

	var cue_dist := -1.0
	var in_outer_zone := false
	var in_bullseye := false
	if zone_enabled and not scratched and ball_positions.has(0):
		var cp: Vector3 = ball_positions[0]
		cue_dist = Vector2(cp.x, cp.z).distance_to(zone_pos)
		in_outer_zone = cue_dist <= outer_r
		in_bullseye = cue_dist <= bull_r

	var checklist: Array[Dictionary] = []

	# Hard checks for fouls.
	var forbidden_hit := forbid_first_hits.has(first_hit)
	var forbidden_potted_id := -1
	for fpid_var in forbid_pockets:
		var fpid := int(fpid_var)
		if pocketed_ids.has(fpid):
			forbidden_potted_id = fpid
			break

	# Multi-shot step handling (e.g. H3: 2-shot run-out!).
	var is_intermediate_step := (step_index < total_steps - 1)
	var target_pocketed := pocketed_ids.has(target_id)
	var target_pocket_actual := ShotEvaluator.get_pocket_for_ball(analysis, target_id)
	var wrong_pocket := (target_pocketed and req_pocket >= 0 and target_pocket_actual != req_pocket)

	if is_intermediate_step:
		# Protect later target balls from being prematurely sunk on intermediate step.
		var future_target_sunk := -1
		var targets: Array = active_stage.get("target_ball_ids", [])
		for ti in range(step_index + 1, targets.size()):
			var fid := int(targets[ti])
			if pocketed_ids.has(fid):
				future_target_sunk = fid
				break

		var step_ok := target_pocketed and not wrong_pocket and not scratched and not forbidden_hit and forbidden_potted_id < 0 and future_target_sunk < 0 and shots_taken <= max_shots
		checklist.append({"ok": target_pocketed and not wrong_pocket, "text": "打进 %d 号球%s" % [target_id, ("（%s）" % _pocket_name(req_pocket)) if req_pocket >= 0 else ""]})
		checklist.append({"ok": not scratched, "text": "母球不摔袋"})
		if future_target_sunk > 0:
			checklist.append({"ok": false, "text": "不可提前误进 %d 号球" % future_target_sunk})

		if step_ok:
			step_index += 1
			var next_target := get_active_target_ball_id()
			var next_pocket := get_active_required_pocket_id()
			var step_banner := "漂亮！%d号球进袋，还剩最后一颗 %d 号球（%s）绝杀！" % [target_id, next_target, _pocket_name(next_pocket)]
			var mid_res := {
				"outcome": "next_step",
				"stars": 0,
				"checklist": checklist,
				"coach_feedback": step_banner,
				"cue_dist_to_zone": cue_dist,
				"banner": step_banner,
				"next_state": final_state.duplicate(true),
				"analysis": analysis,
			}
			last_eval_result = mid_res
			return mid_res
		else:
			var fail_fb := _build_failure_feedback(analysis, target_id, req_pocket, wrong_pocket, forbidden_hit, forbidden_potted_id, require_bank, require_combo, require_cue_cushions, require_zone_for_pass, cue_dist, outer_r, future_target_sunk)
			var fail_res := {
				"outcome": "failed",
				"stars": 0,
				"checklist": checklist,
				"coach_feedback": fail_fb,
				"cue_dist_to_zone": cue_dist,
				"analysis": analysis,
			}
			last_eval_result = fail_res
			return fail_res

	# Final-step evaluation (covers all 1-shot stages AND final shot of multi-shot stages).
	var target_ok := target_pocketed and not wrong_pocket
	var no_scratch_ok := not scratched
	var no_forbid_hit_ok := not forbidden_hit
	var no_forbid_pot_ok := (forbidden_potted_id < 0)
	var bank_ok := (not require_bank) or pre_banked.has(target_id)
	var combo_ok := (not require_combo) or combo_pocketed.has(target_id)
	var cush_ok := (cue_cushions >= require_cue_cushions)
	var zone_pass_ok := (not require_zone_for_pass) or in_outer_zone
	var shots_ok := shots_taken <= max_shots

	checklist.append({"ok": target_ok, "text": "打进 %d 号球%s" % [target_id, ("（%s）" % _pocket_name(req_pocket)) if req_pocket >= 0 else ""]})
	checklist.append({"ok": no_scratch_ok, "text": "母球不摔袋"})
	if not forbid_first_hits.is_empty():
		checklist.append({"ok": no_forbid_hit_ok, "text": "绕开障碍球不先撞"})
	if not forbid_pockets.is_empty():
		checklist.append({"ok": no_forbid_pot_ok, "text": "不误进障碍球"})
	if require_bank:
		checklist.append({"ok": bank_ok, "text": "目标球先碰库再进袋（翻袋）"})
	if require_combo:
		checklist.append({"ok": combo_ok, "text": "通过借力传球组合进袋"})
	if require_cue_cushions > 0:
		checklist.append({"ok": cush_ok, "text": "母球吃库 ≥ %d 次（实际 %d）" % [require_cue_cushions, cue_cushions]})
	if zone_enabled:
		if require_zone_for_pass:
			checklist.append({"ok": in_outer_zone, "text": "母球停入走位区（差 %.1f cm）" % maxf(0.0, (cue_dist - outer_r) * 100.0) if cue_dist >= 0.0 and not in_outer_zone else "母球停入走位区"})
		else:
			checklist.append({"ok": in_outer_zone, "text": "二星：母球停入外圈走位区"})
		checklist.append({"ok": in_bullseye, "text": "三星：母球精准停入内金圈"})
	elif total_steps > 1:
		checklist.append({"ok": total_jaw_hits == 0, "text": "三星：两连清台零撞袋角"})

	var passed := target_ok and no_scratch_ok and no_forbid_hit_ok and no_forbid_pot_ok and bank_ok and combo_ok and cush_ok and zone_pass_ok and shots_ok

	var stars := 0
	var master_awarded := false
	if passed:
		stars = 1
		if zone_enabled:
			if in_bullseye:
				stars = 3
			elif in_outer_zone:
				stars = 2
			else:
				stars = 1
		elif total_steps > 1:
			# Multi-shot run-out without mandatory zone: clean 0-jaw finish = 3 stars, else 2 stars.
			stars = 3 if total_jaw_hits == 0 else 2
		else:
			stars = 3 if jaw_hits.is_empty() else 2

		if progress_store != null:
			var sid := str(active_stage.get("id", ""))
			progress_store.record_stage_stars(sid, stars)
			if mastery_trial and not _master_used_physics_lab:
				progress_store.record_stage_master_clear(sid)
				master_awarded = true

	var feedback := ""
	if passed:
		feedback = _build_pass_feedback(stars, zone_enabled, cue_dist, bull_r, jaw_hits, cue_cushions, require_cue_cushions, require_bank, require_combo, total_steps)
	else:
		feedback = _build_failure_feedback(analysis, target_id, req_pocket, wrong_pocket, forbidden_hit, forbidden_potted_id, require_bank, require_combo, require_cue_cushions, require_zone_for_pass, cue_dist, outer_r, -1)

	var res := {
		"outcome": "passed" if passed else "failed",
		"stars": stars,
		"master_awarded": master_awarded,
		"checklist": checklist,
		"coach_feedback": feedback,
		"cue_dist_to_zone": cue_dist,
		"analysis": analysis,
	}
	last_eval_result = res
	return res


func _build_pass_feedback(stars: int, zone_enabled: bool, cue_dist: float, bull_r: float, jaw_hits: Array, cue_cushions: int, require_cue_cushions: int, require_bank: bool, require_combo: bool, total_steps: int) -> String:
	if stars == 3:
		if total_steps > 1:
			return "教科书级连清绝杀！两杆零撞袋角，稳稳收官三星满星！"
		if require_bank:
			return "翻袋线路毫厘不差，走位稳稳落入内金圈！满分三星！"
		if require_combo:
			return "借力传球精准入袋，母球控制完美落入内金圈！满分三星！"
		if require_cue_cushions >= 2 and cue_cushions >= 2:
			return "惊艳的两库绝杀走位！吃库 %d 次精准钻进内金圈！" % cue_cushions
		if zone_enabled and cue_dist >= 0.0:
			return "太漂亮了！进球干脆，母球距金圈中心仅 %.1f cm，拿下三星！" % (cue_dist * 100.0)
		return "完美击球，干脆落袋！拿下三星满星！"
	if stars == 2:
		if zone_enabled and cue_dist >= 0.0:
			return "已进入走位外圈，再微调 %.1f cm 就能落入三星内金圈！" % maxf(0.0, (cue_dist - bull_r) * 100.0)
		if not jaw_hits.is_empty():
			return "目标球进袋，但轻微蹭了袋角，把线路瞄得更正一些可拿三星！"
		return "漂亮过关！两连清台成功，再稳住袋口中心线可冲击三星！"
	return "顺利通关！下一杆试着把力度和塞点再控精细一些，让母球停进走位区拿更高星级。"


func _build_failure_feedback(
	analysis: Dictionary,
	target_id: int,
	req_pocket: int,
	wrong_pocket: bool,
	forbidden_hit: bool,
	forbidden_potted_id: int,
	require_bank: bool,
	require_combo: bool,
	require_cue_cushions: int,
	require_zone_for_pass: bool,
	cue_dist: float,
	outer_r: float,
	future_target_sunk: int
) -> String:
	var scratched := bool(analysis["scratched"])
	var pocketed_ids: Array = analysis["pocketed_ids"]
	var first_hit := int(analysis["first_hit_ball_id"])
	var pre_banked: Array = analysis["pre_pocket_banked_ids"]
	var combo_pocketed: Array = analysis["combo_pocketed_ids"]
	var cue_cushions := int(analysis["cue_cushion_hits"])
	var jaw_hits: Array = analysis["jaw_hit_ball_ids"]

	if scratched:
		return "母球摔袋了！适当微调击球点（高低杆或侧塞）并收一点力度，避开袋口自然线。"
	if forbidden_hit:
		return "先撞到了障碍球 %d 号！请抬高杆角并加侧塞（扎杆弧线）绕过障碍球。" % first_hit
	if forbidden_potted_id > 0:
		return "误将 %d 号障碍球打进了！注意调整反弹角度与力度，避开障碍球线路。" % forbidden_potted_id
	if future_target_sunk > 0:
		return "提前误进了 %d 号球！请按顺序先清 %d 号球并控制母球走位。" % [future_target_sunk, target_id]
	if first_hit < 0:
		return "母球空杆未碰到任何目标球，先确认瞄准方向或点击「教练带我打」参考线路。"
	if wrong_pocket:
		var actual_p := ShotEvaluator.get_pocket_for_ball(analysis, target_id)
		return "%d 号球进了%s，本关要求打进%s！" % [target_id, _pocket_name(actual_p), _pocket_name(req_pocket)]
	if not pocketed_ids.has(target_id):
		if jaw_hits.has(target_id):
			return "差一点！%d 号球撞到星牌圆弧袋角弹出，把切角再校得更正或稍降力度。" % target_id
		return "%d 号球未能进袋（先撞到 %d 号球）。建议看清假想球切点或点击「教练带我打」。" % [target_id, first_hit]
	if require_bank and not pre_banked.has(target_id):
		return "%d 号球需要【先碰库反弹】再进袋，直接进袋不算翻袋成功哦！" % target_id
	if require_combo and not combo_pocketed.has(target_id):
		return "需要借助传球球碰撞 %d 号球形成组合进袋！" % target_id
	if cue_cushions < require_cue_cushions:
		return "母球只吃了 %d 库（本关要求至少 %d 库），请适当加大力度或调整塞点角度。" % [cue_cushions, require_cue_cushions]
	if require_zone_for_pass and cue_dist >= 0.0:
		return "球进得很准！但母球距走位外圈还差 %.1f cm，再微调高低杆/侧塞和力度即可过关。" % maxf(0.0, (cue_dist - outer_r) * 100.0)
	return "差一点点，再试一杆！"


static func _pocket_name(idx: int) -> String:
	match idx:
		0:
			return "左上底袋"
		1:
			return "上中袋"
		2:
			return "右上底袋"
		3:
			return "左下底袋"
		4:
			return "下中袋"
		5:
			return "右下底袋"
		_:
			return "任意袋口"
