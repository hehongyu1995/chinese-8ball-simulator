class_name ShotAnalysis
extends RefCounted

## Causally separated post-shot three-layer error analysis and verified correction hints.
## Zero-Emoji guarantee: uses only NotoSansSC-native symbols.

const _GeometricAim := preload("res://scripts/training/geometric_aim.gd")

const MAX_VERIFICATION_TRIALS := 2
const COMPLEX_ELEVATION_DEG := 12.0
const TACTICAL_PREVIEW_MAX_TIME := 2.6
const TACTICAL_MAX_CANDIDATE_PREVIEWS := 10
const VALID_EXECUTION_GRADES: Array[String] = ["S", "A", "B", "C"]


static func build_record(
	pre_shot_state: Dictionary,
	intended_input: Dictionary,
	executed_input: Dictionary,
	shot_summary: Dictionary,
	bridge: SimBridge,
	geometry: Dictionary,
	physics_profile_id: String = "xingpai_pro",
	physics_revision: String = "c8b-phys-1"
) -> Dictionary:
	var pre_state_copy := pre_shot_state.duplicate(true)
	var intended_copy := intended_input.duplicate(true)
	var executed_copy := executed_input.duplicate(true)

	var r := float(geometry.get("ball_radius", 0.028575))
	var cue_id := int(executed_copy.get("cue_ball_id", intended_copy.get("cue_ball_id", 0)))
	var intended_yaw := float(intended_copy.get("aim_yaw", executed_copy.get("aim_yaw", 0.0)))
	var executed_yaw := float(executed_copy.get("aim_yaw", intended_yaw))
	var tip_x := float(executed_copy.get("tip_x", 0.0))
	var tip_y := float(executed_copy.get("tip_y", 0.0))
	var elevation_deg := float(executed_copy.get("elevation_deg", 0.0))
	var user_elevation_deg := clampf(
		float(intended_copy.get("user_elevation_deg", executed_copy.get("user_elevation_deg", 3.0))),
		3.0,
		65.0
	)
	var speed := float(executed_copy.get("speed", 0.0))

	var cue_pos := _find_ball_pos(pre_state_copy, cue_id, r)
	var geo: Dictionary = _GeometricAim.compute_aim(cue_pos, executed_yaw, geometry, pre_state_copy, elevation_deg, 0.36)
	var has_geo_hit := bool(geo.get("has_ball_hit", false))
	var geometric_hit_ball_id := int(geo.get("hit_ball_id", -1))
	var geometric_contact_dir := geo.get("obj_dir", Vector3.ZERO) as Vector3
	var geometric_ghost_pos := geo.get("ghost_pos", Vector3.ZERO) as Vector3
	var geo_obj_center := geo.get("obj_center", Vector3.ZERO) as Vector3
	var cos_cut := float(geo.get("cos_cut", 0.0))

	# Parse shot_summary events chronologically.
	var events_raw: Array = shot_summary.get("events", []) if shot_summary.has("events") else []
	var duration := float(shot_summary.get("duration", 0.0))
	if duration <= 0.0 and bridge != null and bridge.is_ready():
		duration = bridge.get_last_shot_duration()

	var first_contact_ball_id := -1
	var first_contact_time := -1.0
	var cushions_before_first_contact := 0
	var pocketed_ball_ids: Array[int] = []
	var pocketed_object_ids: Array[int] = []
	var scratched := false
	var is_combo := false
	var obj_jaw_hits := 0
	var obj_cushion_hits := 0
	var next_obj_event_time := -1.0

	for ev_var in events_raw:
		if not (ev_var is Dictionary):
			continue
		var ev := ev_var as Dictionary
		var etype := str(ev.get("type", ""))
		var etime := float(ev.get("time", 0.0))
		var ba := int(ev.get("ball_a", -1))
		var bb := int(ev.get("ball_b", -1))

		if first_contact_ball_id < 0:
			if (etype == "ball_cushion" or etype == "ball_jaw") and ba == cue_id:
				cushions_before_first_contact += 1
			elif etype == "ball_ball" and (ba == cue_id or bb == cue_id):
				first_contact_ball_id = bb if ba == cue_id else ba
				first_contact_time = etime
		else:
			if etype == "ball_ball" and etime > first_contact_time + 1e-5:
				var involves_obj := (ba == first_contact_ball_id or bb == first_contact_ball_id)
				var involves_cue := (ba == cue_id or bb == cue_id)
				if involves_obj and not involves_cue:
					is_combo = true
					if next_obj_event_time < 0.0:
						next_obj_event_time = etime
			elif (etype == "ball_cushion" or etype == "ball_jaw") and ba == first_contact_ball_id:
				if etime >= first_contact_time - 1e-5:
					if etype == "ball_jaw":
						obj_jaw_hits += 1
					else:
						obj_cushion_hits += 1
					if next_obj_event_time < 0.0 and etime > first_contact_time + 1e-5:
						next_obj_event_time = etime

		if etype == "ball_pocketed" and ba >= 0:
			if not pocketed_ball_ids.has(ba):
				pocketed_ball_ids.append(ba)
			if ba == cue_id:
				scratched = true
			else:
				if not pocketed_object_ids.has(ba):
					pocketed_object_ids.append(ba)
				if ba == first_contact_ball_id and next_obj_event_time < 0.0 and etime > first_contact_time + 1e-5:
					next_obj_event_time = etime

	# If a different non-cue ball than first_contact_ball_id was pocketed, treat as combo/kiss shot.
	if first_contact_ball_id >= 0:
		for pid in pocketed_object_ids:
			if pid != first_contact_ball_id:
				is_combo = true
				break

	var target_pocketed := (first_contact_ball_id >= 0 and pocketed_object_ids.has(first_contact_ball_id))
	var any_object_pocketed := not pocketed_object_ids.is_empty()
	var rattled_jaw := (obj_jaw_hits >= 2) or (obj_jaw_hits >= 1 and not target_pocketed)
	var is_masse := elevation_deg > COMPLEX_ELEVATION_DEG
	var is_complex_shot := (cushions_before_first_contact > 0) or is_combo or is_masse

	# Sample initial cue ball launch direction and actual object ball departure direction.
	var initial_launch_dir := Vector3.ZERO
	var has_launch_dir := false
	var actual_object_dir := Vector3.ZERO
	var has_actual_object_dir := false
	var overlay_actual_cue_points: Array[Vector3] = []
	var overlay_actual_obj_points: Array[Vector3] = []

	if bridge != null and bridge.is_ready() and duration > 0.0:
		var t_launch := 0.008
		if first_contact_time >= 0.0 and first_contact_time <= 0.012:
			# Frozen or ultra-close ball: sample at t=0.0 which holds exact post-strike launch velocity.
			t_launch = 0.0
		elif duration < 0.008:
			t_launch = 0.0

		var launch_sample := bridge.sample_last_shot(t_launch)
		var launch_vel := _find_ball_vel(launch_sample, cue_id)
		var launch_xz := Vector3(launch_vel.x, 0.0, launch_vel.z)
		if launch_xz.length_squared() < 1e-8 and t_launch > 0.0:
			launch_sample = bridge.sample_last_shot(0.0)
			launch_vel = _find_ball_vel(launch_sample, cue_id)
			launch_xz = Vector3(launch_vel.x, 0.0, launch_vel.z)
		if launch_xz.length_squared() > 1e-8:
			initial_launch_dir = launch_xz.normalized()
			has_launch_dir = true

		# Build actual cue trajectory polyline for post-shot error overlay.
		var cue_end_t := minf(duration, 0.75)
		if first_contact_time > 0.002:
			cue_end_t = minf(first_contact_time, 1.20)
		overlay_actual_cue_points = _sample_ball_path(bridge, cue_id, 0.0, cue_end_t, 14, r)

		# Sample actual object ball departure velocity right after first contact.
		if first_contact_ball_id >= 0 and first_contact_time >= 0.0:
			var t_obj := first_contact_time + 0.008
			if next_obj_event_time > first_contact_time + 0.001:
				t_obj = minf(t_obj, (first_contact_time + next_obj_event_time) * 0.5)
			t_obj = minf(t_obj, duration)
			var obj_sample := bridge.sample_last_shot(t_obj)
			var obj_vel := _find_ball_vel(obj_sample, first_contact_ball_id)
			var obj_xz := Vector3(obj_vel.x, 0.0, obj_vel.z)
			if obj_xz.length_squared() < 1e-8 and t_obj + 0.010 <= duration:
				obj_sample = bridge.sample_last_shot(minf(first_contact_time + 0.018, duration))
				obj_vel = _find_ball_vel(obj_sample, first_contact_ball_id)
				obj_xz = Vector3(obj_vel.x, 0.0, obj_vel.z)
			if obj_xz.length_squared() > 1e-8:
				actual_object_dir = obj_xz.normalized()
				has_actual_object_dir = true

			var obj_end_t := minf(duration, first_contact_time + 0.45)
			if next_obj_event_time > first_contact_time + 0.004:
				obj_end_t = minf(obj_end_t, next_obj_event_time)
			if obj_end_t > first_contact_time + 0.002:
				overlay_actual_obj_points = _sample_ball_path(
					bridge, first_contact_ball_id, first_contact_time, obj_end_t, 12, r
				)

	var miscued := bool(shot_summary.get("miscued", false))
	var grip_factor := clampf(float(shot_summary.get("grip_factor", 1.0)), 0.0, 1.0)

	# Three causally separated signed angles (deg; + = right, - = left).
	var exec_yaw_deg := _wrap_angle_deg(executed_yaw - intended_yaw)
	var exec_yaw_dir := _dir_label_zh(exec_yaw_deg, 0.005)

	var executed_dir := Vector3(cos(executed_yaw), 0.0, sin(executed_yaw))
	var squirt_deg := NAN
	var squirt_valid := false
	var squirt_dir := "—"
	if has_launch_dir:
		squirt_deg = _signed_angle_deg_xz(executed_dir, initial_launch_dir)
		squirt_valid = not is_nan(squirt_deg)
		if squirt_valid:
			squirt_dir = _dir_label_zh(squirt_deg, 0.05)

	var contact_throw_deg := NAN
	var contact_throw_valid := false
	var contact_throw_dir := "—"
	if (
		not is_complex_shot
		and has_geo_hit
		and geometric_hit_ball_id >= 0
		and first_contact_ball_id == geometric_hit_ball_id
		and has_actual_object_dir
		and geometric_contact_dir.length_squared() > 1e-8
	):
		contact_throw_deg = _signed_angle_deg_xz(geometric_contact_dir, actual_object_dir)
		contact_throw_valid = not is_nan(contact_throw_deg)
		if contact_throw_valid:
			contact_throw_dir = _dir_label_zh(contact_throw_deg, 0.08)

	# Build overlay reference polylines for AimAssist.render_error_comparison().
	var cue_end_geo := geo.get("cue_end_pos", cue_pos + executed_dir * 0.80) as Vector3
	var overlay_geo_cue_points: Array[Vector3] = [cue_pos, cue_end_geo]
	var overlay_geo_obj_points: Array[Vector3] = []
	if has_geo_hit and geometric_contact_dir.length_squared() > 1e-8:
		var stub_end := geo.get("target_stub_end", geo_obj_center + geometric_contact_dir * 0.36) as Vector3
		if geo_obj_center.distance_to(stub_end) > 0.01:
			overlay_geo_obj_points = [geo_obj_center, stub_end]

	# Classify miss archetype when shot did not cleanly pocket a ball or scratched.
	var miss_archetype := ""
	if scratched or not any_object_pocketed:
		miss_archetype = _classify_miss_archetype(
			scratched,
			cushions_before_first_contact,
			obj_cushion_hits,
			rattled_jaw,
			tip_x,
			has_geo_hit,
			cos_cut,
			cue_pos,
			geo_obj_center,
			geometric_contact_dir,
			geometry
		)

	# Build concise factual Chinese diagnosis lines (Zero Emoji).
	var summary_lines: Array[String] = []
	if miscued:
		summary_lines.append("◆ 击点超出皮头抓合极限导致滑杆（抓合率 %d%%），已损失旋转与冲量，建议收回击点至安全环内或换软皮头。" % int(round(grip_factor * 100.0)))
	if absf(exec_yaw_deg) < 0.005:
		summary_lines.append("出杆指向：稳定（偏差 0.0°）")
	else:
		summary_lines.append("出杆指向：%s %.2f°（瞄准与实打夹角）" % [exec_yaw_dir, absf(exec_yaw_deg)])

	if squirt_valid:
		if absf(squirt_deg) < 0.05:
			summary_lines.append("杆头让点：无明显偏移（0.0°）")
		else:
			summary_lines.append("杆头让点：实测%s %.2f°（加塞偏转）" % [squirt_dir, absf(squirt_deg)])
	else:
		summary_lines.append("杆头让点：—")

	if is_complex_shot:
		summary_lines.append("复杂碰库或组合球 · 请结合慢放观察轨迹")
	elif contact_throw_valid:
		if absf(contact_throw_deg) < 0.08:
			summary_lines.append("碰撞抛偏：目标球按几何线出发（0.0°）")
		else:
			summary_lines.append("碰撞抛偏：目标球实测%s %.2f°" % [contact_throw_dir, absf(contact_throw_deg)])
	elif has_geo_hit and first_contact_ball_id != geometric_hit_ball_id:
		var actual_str := "未碰球" if first_contact_ball_id < 0 else ("%d 号" % first_contact_ball_id)
		summary_lines.append("首碰变化：几何预期 %d 号，实打首碰 %s" % [geometric_hit_ball_id, actual_str])
	elif first_contact_ball_id < 0:
		summary_lines.append("未命中目标球 · 请检查瞄准方向与击点")
	else:
		summary_lines.append("目标球离杆样本不足 · 请结合慢放观察")

	if scratched:
		summary_lines.append("结果：母球摔袋")
	elif target_pocketed:
		summary_lines.append("结果：%d 号目标球入袋" % first_contact_ball_id)
	elif rattled_jaw:
		summary_lines.append("结果：目标球晃袋未落")
	elif any_object_pocketed:
		summary_lines.append("结果：目标球入袋")

	var target_ball_id := first_contact_ball_id if first_contact_ball_id > 0 else geometric_hit_ball_id

	return {
		"physics_profile_id": physics_profile_id,
		"physics_revision": physics_revision,
		"pre_shot_state": pre_state_copy,
		"intended_input": intended_copy,
		"executed_input": executed_copy,
		"cue_ball_id": cue_id,
		"target_ball_id": target_ball_id,
		"speed": speed,
		"tip_x": tip_x,
		"tip_y": tip_y,
		"elevation_deg": elevation_deg,
		"user_elevation_deg": user_elevation_deg,
		"miscued": miscued,
		"grip_factor": grip_factor,
		"has_geometric_hit": has_geo_hit,
		"geometric_hit_ball_id": geometric_hit_ball_id,
		"geometric_contact_dir": geometric_contact_dir,
		"geometric_cue_pos": cue_pos,
		"geometric_ghost_pos": geometric_ghost_pos,
		"geometric_obj_pos": geo_obj_center,
		"cos_cut": cos_cut,
		"initial_launch_dir": initial_launch_dir,
		"has_launch_dir": has_launch_dir,
		"first_contact_ball_id": first_contact_ball_id,
		"first_contact_time": first_contact_time,
		"actual_object_dir": actual_object_dir,
		"has_actual_object_dir": has_actual_object_dir,
		"cushions_before_first_contact": cushions_before_first_contact,
		"is_combo": is_combo,
		"is_masse": is_masse,
		"is_complex_shot": is_complex_shot,
		"target_pocketed": target_pocketed,
		"any_object_pocketed": any_object_pocketed,
		"scratched": scratched,
		"rattled_jaw": rattled_jaw,
		"pocketed_ball_ids": pocketed_ball_ids,
		"exec_yaw_deg": exec_yaw_deg,
		"exec_yaw_dir": exec_yaw_dir,
		"squirt_deg": squirt_deg,
		"squirt_valid": squirt_valid,
		"squirt_dir": squirt_dir,
		"contact_throw_deg": contact_throw_deg,
		"contact_throw_valid": contact_throw_valid,
		"contact_throw_dir": contact_throw_dir,
		"miss_archetype": miss_archetype,
		"summary_lines": summary_lines,
		"overlay_geo_cue_points": overlay_geo_cue_points,
		"overlay_geo_obj_points": overlay_geo_obj_points,
		"overlay_actual_cue_points": overlay_actual_cue_points,
		"overlay_actual_obj_points": overlay_actual_obj_points,
	}


static func verify_correction_hint(bridge: SimBridge, record: Dictionary) -> String:
	if record.is_empty():
		return ""
	if bool(record.get("miscued", false)):
		var gf_pct := int(round(clampf(float(record.get("grip_factor", 1.0)), 0.0, 1.0) * 100.0))
		return "◆ 击点超出皮头抓合极限导致滑杆（抓合率 %d%%），已损失旋转与冲量，建议收回击点至安全环内或换软皮头。" % gf_pct
	if bridge == null or not bridge.is_ready():
		return ""
	if bool(record.get("is_complex_shot", true)):
		return ""
	if bool(record.get("target_pocketed", false)) or bool(record.get("any_object_pocketed", false)):
		return ""
	if bool(record.get("scratched", false)):
		return ""

	var pre_state: Variant = record.get("pre_shot_state", null)
	var exec_input: Variant = record.get("executed_input", null)
	if not (pre_state is Dictionary) or not (exec_input is Dictionary):
		return ""
	var state_dict := pre_state as Dictionary
	var input_dict := exec_input as Dictionary
	if state_dict.is_empty() or input_dict.is_empty():
		return ""

	var target_id := int(record.get("first_contact_ball_id", -1))
	if target_id <= 0:
		target_id = int(record.get("geometric_hit_ball_id", -1))
	if target_id <= 0:
		return ""

	var base_yaw := float(input_dict.get("aim_yaw", 0.0))
	var candidates := _build_correction_candidates_deg(bridge, record, base_yaw, target_id)
	var trials := 0

	for delta_deg in candidates:
		if trials >= MAX_VERIFICATION_TRIALS:
			break
		if absf(delta_deg) < 0.08:
			continue
		trials += 1

		var trial_input := input_dict.duplicate(true)
		trial_input["aim_yaw"] = base_yaw + deg_to_rad(delta_deg)
		var pv := bridge.preview_shot(state_dict, trial_input, 2.2, "analysis")
		if pv.is_empty():
			continue
		var will_pocket := bool(pv.get("will_pocket_object", false))
		var will_scratch := bool(pv.get("will_scratch", false))
		var first_id := int(pv.get("first_contact_ball_id", -1))
		if will_pocket and (not will_scratch) and first_id == target_id:
			var dir_zh := "右" if delta_deg > 0.0 else "左"
			return "实测微向%s让约 %.1f° 可稳定入袋" % [dir_zh, absf(delta_deg)]

	return ""


static func _build_correction_candidates_deg(
	bridge: SimBridge,
	record: Dictionary,
	base_yaw: float,
	target_id: int
) -> Array[float]:
	var out: Array[float] = []
	var squirt_valid := bool(record.get("squirt_valid", false))
	var squirt_deg := float(record.get("squirt_deg", NAN))
	var throw_valid := bool(record.get("contact_throw_valid", false))
	var throw_deg := float(record.get("contact_throw_deg", NAN))

	var has_squirt := squirt_valid and not is_nan(squirt_deg) and absf(squirt_deg) >= 0.25

	# 1. Geometric ghost-ball alignment toward the closest forward pocket for target_id.
	var geom := bridge.get_table_geometry()
	var r := float(geom.get("ball_radius", 0.028575))
	var pre_state := record.get("pre_shot_state", {}) as Dictionary
	var cue_id := int(record.get("cue_ball_id", 0))
	var cue_pos := _find_ball_pos(pre_state, cue_id, r)
	var obj_pos := _find_ball_pos(pre_state, target_id, r)
	var c2 := Vector2(cue_pos.x, cue_pos.z)
	var b2 := Vector2(obj_pos.x, obj_pos.z)
	var ref_obj_dir := record.get("geometric_contact_dir", Vector3.ZERO) as Vector3
	if ref_obj_dir.length_squared() < 1e-8:
		ref_obj_dir = record.get("actual_object_dir", Vector3.ZERO) as Vector3
	var ref_dir2 := Vector2(ref_obj_dir.x, ref_obj_dir.z)

	var geo_delta := NAN
	if ref_dir2.length_squared() > 1e-8 and geom.has("pockets"):
		ref_dir2 = ref_dir2.normalized()
		var best_abs := INF
		for p_var in geom["pockets"]:
			if not (p_var is Dictionary):
				continue
			var pk := p_var as Dictionary
			var pc_arr: Variant = pk.get("center", null)
			if not (pc_arr is Array) or (pc_arr as Array).size() < 2:
				continue
			var pc := Vector2(float((pc_arr as Array)[0]), float((pc_arr as Array)[1]))
			var to_pk := pc - b2
			if to_pk.length_squared() < 1e-6:
				continue
			var want_dir := to_pk.normalized()
			if want_dir.dot(ref_dir2) < 0.80:
				continue
			var ghost_want := b2 - want_dir * (2.0 * r)
			var cue_to_ghost := ghost_want - c2
			if cue_to_ghost.length_squared() < 1e-6:
				continue
			var ideal_yaw := atan2(cue_to_ghost.y, cue_to_ghost.x)
			var delta_deg := _wrap_angle_deg(ideal_yaw - base_yaw)
			if absf(delta_deg) <= 2.4 and absf(delta_deg) < best_abs:
				best_abs = absf(delta_deg)
				geo_delta = delta_deg

	# 2. Prioritize squirt+SIT partial cancellation (~0.80x) and full squirt compensation when English is used.
	if has_squirt:
		var base_geo := 0.0 if is_nan(geo_delta) else geo_delta
		_append_distinct_delta(out, clampf(base_geo - squirt_deg * 0.80, -2.4, 2.4))
		_append_distinct_delta(out, clampf(base_geo - squirt_deg, -2.4, 2.4))
	elif not is_nan(geo_delta) and absf(geo_delta) >= 0.12:
		_append_distinct_delta(out, geo_delta)

	# 3. Fallback small probes (+0.5 / -0.5 or +1.2 / -1.2) biased by throw direction if available.
	if out.size() < MAX_VERIFICATION_TRIALS:
		if throw_valid and not is_nan(throw_deg) and absf(throw_deg) >= 0.20:
			_append_distinct_delta(out, clampf(-throw_deg, -1.2, 1.2))
		_append_distinct_delta(out, 0.5)
		_append_distinct_delta(out, -0.5)
		_append_distinct_delta(out, 1.2)
		_append_distinct_delta(out, -1.2)

	if out.size() > MAX_VERIFICATION_TRIALS:
		out.resize(MAX_VERIFICATION_TRIALS)
	return out


static func _append_distinct_delta(arr: Array[float], deg: float) -> void:
	if is_nan(deg) or absf(deg) < 0.08:
		return
	for existing in arr:
		if absf(existing - deg) < 0.15:
			return
	arr.append(deg)


static func _classify_miss_archetype(
	scratched: bool,
	cushions_before_first_contact: int,
	obj_cushion_hits: int,
	rattled_jaw: bool,
	tip_x: float,
	has_geo_hit: bool,
	cos_cut: float,
	cue_pos: Vector3,
	obj_pos: Vector3,
	obj_dir: Vector3,
	geometry: Dictionary
) -> String:
	if scratched:
		return "scratch"
	if cushions_before_first_contact > 0:
		return "bank_shot"
	if has_geo_hit and obj_cushion_hits > 0 and not rattled_jaw and _is_bank_direction(obj_pos, obj_dir, geometry):
		return "bank_shot"
	if absf(tip_x) >= 0.25:
		return "english_spin"
	if has_geo_hit and cos_cut < 0.45:
		return "thin_cut"
	if _is_near_rail(cue_pos, geometry, 0.095) or (has_geo_hit and _is_near_rail(obj_pos, geometry, 0.095)):
		return "rail_shot"
	if has_geo_hit and cos_cut >= 0.92 and cue_pos.distance_to(obj_pos) >= 1.10:
		return "long_straight"
	return "general"


static func _is_bank_direction(obj_pos: Vector3, obj_dir: Vector3, geometry: Dictionary) -> bool:
	var dir2 := Vector2(obj_dir.x, obj_dir.z)
	if dir2.length_squared() < 1e-8 or not geometry.has("pockets"):
		return false
	dir2 = dir2.normalized()
	var o2 := Vector2(obj_pos.x, obj_pos.z)
	for p_var in geometry["pockets"]:
		if not (p_var is Dictionary):
			continue
		var pk := p_var as Dictionary
		var c_arr: Variant = pk.get("center", null)
		if not (c_arr is Array) or (c_arr as Array).size() < 2:
			continue
		var pc := Vector2(float((c_arr as Array)[0]), float((c_arr as Array)[1]))
		var to_pk := pc - o2
		var proj := to_pk.dot(dir2)
		if proj <= 0.0:
			continue
		var perp_sq := to_pk.length_squared() - proj * proj
		if perp_sq < 0.18 * 0.18:
			return false
	return true


static func _is_near_rail(pos: Vector3, geometry: Dictionary, margin: float) -> bool:
	var length := float(geometry.get("length", 2.54))
	var width := float(geometry.get("width", 1.27))
	var hx := length * 0.5
	var hz := width * 0.5
	return (
		absf(pos.x) >= hx - margin
		or absf(pos.z) >= hz - margin
	)


static func _sample_ball_path(
	bridge: SimBridge,
	ball_id: int,
	t_start: float,
	t_end: float,
	steps: int,
	r: float
) -> Array[Vector3]:
	var pts: Array[Vector3] = []
	if t_end <= t_start + 1e-5 or steps < 2:
		return pts
	for i in range(steps):
		var frac := float(i) / float(steps - 1)
		var t := lerpf(t_start, t_end, frac)
		var sample := bridge.sample_last_shot(t)
		var p := _find_ball_pos(sample, ball_id, r)
		if is_finite(p.x) and is_finite(p.z):
			if pts.is_empty() or Vector2(p.x - pts[-1].x, p.z - pts[-1].z).length_squared() > 1e-7:
				pts.append(Vector3(p.x, r, p.z))
	return pts


static func _find_ball_pos(state: Dictionary, ball_id: int, default_y: float) -> Vector3:
	for b_var in state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if int(b.get("id", -1)) == ball_id:
			var p: Variant = b.get("pos", null)
			if p is Array and (p as Array).size() >= 3:
				var a := p as Array
				return Vector3(float(a[0]), default_y, float(a[2]))
			if p is Vector3:
				var v := p as Vector3
				return Vector3(v.x, default_y, v.z)
	return Vector3(0.0, default_y, 0.0)


static func _find_ball_vel(sample: Dictionary, ball_id: int) -> Vector3:
	for b_var in sample.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if int(b.get("id", -1)) == ball_id:
			var v: Variant = b.get("vel", null)
			if v is Array and (v as Array).size() >= 3:
				var a := v as Array
				return Vector3(float(a[0]), float(a[1]), float(a[2]))
			if v is Vector3:
				return v as Vector3
	return Vector3.ZERO


static func _signed_angle_deg_xz(ref_dir: Vector3, actual_dir: Vector3) -> float:
	var r2 := Vector2(ref_dir.x, ref_dir.z)
	var a2 := Vector2(actual_dir.x, actual_dir.z)
	if r2.length_squared() < 1e-10 or a2.length_squared() < 1e-10:
		return NAN
	r2 = r2.normalized()
	a2 = a2.normalized()
	var cross_v := r2.x * a2.y - r2.y * a2.x
	var dot_v := clampf(r2.dot(a2), -1.0, 1.0)
	return rad_to_deg(atan2(cross_v, dot_v))


static func _wrap_angle_deg(rad_diff: float) -> float:
	return rad_to_deg(wrapf(rad_diff + PI, 0.0, TAU) - PI)


static func _dir_label_zh(deg: float, eps: float = 0.08) -> String:
	if is_nan(deg):
		return "—"
	if absf(deg) < eps:
		return "笔直"
	return "右偏" if deg > 0.0 else "左偏"


static func get_tactical_ui_sample_strings() -> Array[String]:
	return [
		"暂无可分析击球记录",
		"击点越界引发滑杆（抓合率 50%），收回皮头击点至安全环内并放稳出杆即可恢复旋转控制",
		"母球发力偏大导致摔袋，减力至 2.0 m/s 并配合轻低杆可稳留安全走位区",
		"母球分离角直指袋口导致摔袋，微调瞄点与高低杆即可避开袋口并稳住走位",
		"出杆未触及 1 号目标球，瞄点需向右修正 1.4° 以对准进袋线",
		"母球未命中目标球，请重新确认瞄准线并放慢出杆节奏",
		"进袋干脆且母球停位精准（偏差 0.08m），出杆与走位节奏俱佳",
		"击球速度偏大（超出 1.5 m/s）导致走位越过中袋窗口，减力控速可稳停理想区",
		"击球速度偏大（超出 1.5 m/s）导致走位越过理想停位区，略减杆速可更好衔接下球",
		"目标球入袋但击球力度偏小，略加力至 2.2 m/s 可让母球走位更从容",
		"目标球晃袋入袋，瞄点向左微调 0.6° 可空心入袋并稳住母球走位",
		"目标球顺利入袋，母球停位偏离理想点 0.42m，微调高低杆可收窄走位误差",
		"目标球稳健入袋，保持中速出杆可进一步压缩母球停位偏差",
		"加塞让点偏转 1.2°，瞄点向右修正 1.0° 即可抵消偏转并稳健入袋",
		"出杆临门右偏 0.9° 导致偏线，稳住直拉并将瞄点向左修正 1.1° 即可入袋",
		"瞄点偏厚 1.4°，略向左让薄加右塞可顺带K开边球并稳健入袋",
		"瞄点偏厚 1.4°，略向左让薄并控制中速即可顺畅入袋并兼顾走位",
		"瞄点偏薄 1.4°，略向右吃厚并控制中速可稳定入袋并控制母球停位",
		"瞄点右偏 1.4°，向左微调并控制中速即可沿理想进袋线稳定落袋",
		"瞄点准确，但击球速度偏大（超出 1.8 m/s）导致袋口弹球，降速至 2.6 m/s 即可稳健入袋",
		"瞄点准确，但出杆力度偏小，加力至 2.4 m/s 即可送球入袋并兼顾走位",
		"目标球擦袋角弹出，放缓杆速并微调瞄点向袋心即可避免晃袋",
		"当前球路角度受限，建议降低击球速度或改选防守走位线",
	]


static func build_tactical_comparison(
	record: Dictionary,
	sim_bridge,
	table_geom: Dictionary = {}
) -> Dictionary:
	var empty_pts := PackedVector3Array()
	if record.is_empty():
		return {
			"valid": false,
			"comparison_focus": "safety",
			"target_ball_id": -1,
			"actual_pts": empty_pts,
			"ideal_pts": empty_pts,
			"actual_cue_pts": empty_pts,
			"actual_obj_pts": empty_pts,
			"ideal_cue_pts": empty_pts,
			"ideal_obj_pts": empty_pts,
			"target_pos": Vector3.ZERO,
			"actual_cue_stop_pos": Vector3.ZERO,
			"ideal_pocket_pos": Vector3.ZERO,
			"ideal_pocket_id": -1,
			"ideal_verified": false,
			"ideal_input": {},
			"aim_delta_deg": 0.0,
			"aim_error_deg": 0.0,
			"thickness_bias": "on_line",
			"speed_delta": 0.0,
			"position_error_m": 0.0,
			"execution_grade": "C",
			"execution_score": 0,
			"advice": "暂无可分析击球记录",
		}

	var bridge_ready: bool = (
		sim_bridge != null
		and sim_bridge.has_method(&"is_ready")
		and bool(sim_bridge.call(&"is_ready"))
	)
	var geom := table_geom
	if geom.is_empty() and bridge_ready and sim_bridge.has_method(&"get_table_geometry"):
		var g_var: Variant = sim_bridge.call(&"get_table_geometry")
		if g_var is Dictionary:
			geom = g_var as Dictionary

	var r := float(geom.get("ball_radius", 0.028575))
	if not is_finite(r) or r <= 1e-5:
		r = 0.028575

	var pre_state: Dictionary = record.get("pre_shot_state", {}) if record.get("pre_shot_state", null) is Dictionary else {}
	var exec_input: Dictionary = record.get("executed_input", {}) if record.get("executed_input", null) is Dictionary else {}
	var intended_input: Dictionary = record.get("intended_input", exec_input) if record.get("intended_input", null) is Dictionary else exec_input

	var cue_id := int(record.get("cue_ball_id", exec_input.get("cue_ball_id", 0)))
	var base_yaw := float(exec_input.get("aim_yaw", intended_input.get("aim_yaw", 0.0)))
	var base_speed := float(exec_input.get("speed", record.get("speed", 2.4)))
	var base_tip_x := float(exec_input.get("tip_x", record.get("tip_x", 0.0)))
	var base_tip_y := float(exec_input.get("tip_y", record.get("tip_y", 0.0)))
	var base_elev := float(exec_input.get("elevation_deg", record.get("elevation_deg", 2.0)))

	var cue_pos := _find_ball_pos(pre_state, cue_id, r)
	var target_id := _resolve_tactical_target_id(record, pre_state, cue_id, cue_pos, base_yaw, r)
	var has_target := target_id > 0
	var obj_pos := _find_ball_pos(pre_state, target_id, r) if has_target else Vector3.ZERO

	var miscued := bool(record.get("miscued", false))
	var scratched := bool(record.get("scratched", false))
	var target_pocketed := bool(record.get("target_pocketed", false))
	var any_object_pocketed := bool(record.get("any_object_pocketed", false))
	var first_contact_ball_id := int(record.get("first_contact_ball_id", -1))

	# 1. Obtain actual trajectory strictly via analysis-only preview channel (NEVER realtime_aim, NEVER simulate_shot).
	var actual_pv: Dictionary = {}
	if bridge_ready and not pre_state.is_empty() and not exec_input.is_empty():
		var pv_var: Variant = sim_bridge.call(&"preview_shot", pre_state, exec_input, TACTICAL_PREVIEW_MAX_TIME, "analysis")
		if pv_var is Dictionary:
			actual_pv = pv_var as Dictionary

	var actual_cue_pts := _preview_pts_to_packed(actual_pv.get("cue_points", []), r)
	var actual_obj_pts := _preview_pts_to_packed(actual_pv.get("object_points", []), r)
	var actual_ghost_pos := _extract_pos3_or_default(actual_pv.get("ghost_ball_pos", null), r, record.get("geometric_ghost_pos", Vector3.ZERO) as Vector3)

	if actual_cue_pts.size() < 2:
		actual_cue_pts = _array_pts_to_packed(record.get("overlay_actual_cue_points", []), r)
	if actual_cue_pts.size() < 2:
		actual_cue_pts = _array_pts_to_packed(record.get("overlay_geo_cue_points", []), r)
	if actual_cue_pts.size() < 2:
		var fallback_dir := Vector3(cos(base_yaw), 0.0, sin(base_yaw))
		actual_cue_pts = PackedVector3Array([cue_pos, cue_pos + fallback_dir * 0.70])

	if actual_obj_pts.size() < 2:
		actual_obj_pts = _array_pts_to_packed(record.get("overlay_actual_obj_points", []), r)
	if actual_obj_pts.size() < 2 and has_target and first_contact_ball_id > 0:
		var rec_obj_dir := record.get("actual_object_dir", Vector3.ZERO) as Vector3
		if rec_obj_dir.length_squared() < 1e-8:
			rec_obj_dir = record.get("geometric_contact_dir", Vector3.ZERO) as Vector3
		if rec_obj_dir.length_squared() > 1e-8:
			var nd := Vector3(rec_obj_dir.x, 0.0, rec_obj_dir.z).normalized()
			actual_obj_pts = PackedVector3Array([obj_pos, obj_pos + nd * 0.48])

	var actual_cue_stop_pos := actual_cue_pts[actual_cue_pts.size() - 1] if actual_cue_pts.size() >= 1 else cue_pos

	# 2. Identify best geometric target pocket(s) & next ball context.
	var ref_obj_dir := record.get("actual_object_dir", Vector3.ZERO) as Vector3
	if ref_obj_dir.length_squared() < 1e-8:
		ref_obj_dir = record.get("geometric_contact_dir", Vector3.ZERO) as Vector3
	var pocket_candidates := _find_tactical_pockets(cue_pos, obj_pos, ref_obj_dir, geom, r) if has_target else []
	var next_ball_info := _find_next_target_ball(pre_state, cue_id, target_id, r)
	var has_next_ball := bool(next_ball_info.get("found", false))
	var next_ball_pos := next_ball_info.get("pos", Vector3(0.0, r, 0.0)) as Vector3

	# 3. Search for physics-verified ideal solution using strictly "analysis" preview channel.
	var ideal_verified := false
	var best_score := -INF
	var best_ideal_input: Dictionary = exec_input.duplicate(true)
	var best_ideal_pv: Dictionary = {}
	var best_pocket_id := -1
	var best_pocket_pos := Vector3.ZERO
	var best_ideal_yaw := base_yaw
	var best_ideal_speed := base_speed

	if has_target and not pocket_candidates.is_empty():
		var primary_pk: Dictionary = pocket_candidates[0]
		best_pocket_id = int(primary_pk.get("id", -1))
		best_pocket_pos = primary_pk.get("pos", Vector3.ZERO) as Vector3
		best_ideal_yaw = float(primary_pk.get("ideal_yaw", base_yaw))
		best_ideal_speed = _compute_ideal_speed(cue_pos, obj_pos, best_pocket_pos, float(primary_pk.get("cos_cut", 0.85)))

		if bridge_ready and not pre_state.is_empty():
			var cand_phases := _build_tactical_candidate_phases(
				cue_id,
				base_yaw,
				base_speed,
				base_tip_x,
				base_tip_y,
				base_elev,
				record,
				pocket_candidates,
				cue_pos,
				obj_pos,
				r,
				target_pocketed and not scratched and not miscued
			)
			var evaluated := 0
			for phase_idx in range(cand_phases.size()):
				if phase_idx > 0 and ideal_verified:
					break
				var phase_list: Array = cand_phases[phase_idx]
				for cand_entry in phase_list:
					if evaluated >= TACTICAL_MAX_CANDIDATE_PREVIEWS:
						break
					evaluated += 1
					var cand_input: Dictionary = cand_entry["input"]
					var cand_pk_id := int(cand_entry["pocket_id"])
					var cand_pk_pos := cand_entry["pocket_pos"] as Vector3
					var pv_res: Variant = sim_bridge.call(&"preview_shot", pre_state, cand_input, TACTICAL_PREVIEW_MAX_TIME, "analysis")
					if not (pv_res is Dictionary) or (pv_res as Dictionary).is_empty():
						continue
					var pv_dict := pv_res as Dictionary
					var will_pot := bool(pv_dict.get("will_pocket_object", false))
					var will_scr := bool(pv_dict.get("will_scratch", false))
					var fc_id := int(pv_dict.get("first_contact_ball_id", -1))
					if not will_pot or will_scr or fc_id != target_id:
						continue

					var sc := _score_tactical_candidate(
						pv_dict,
						cand_input,
						base_speed,
						has_next_ball,
						next_ball_pos,
						geom,
						r
					)
					if (not ideal_verified) or sc > best_score:
						ideal_verified = true
						best_score = sc
						best_ideal_input = cand_input.duplicate(true)
						best_ideal_pv = pv_dict
						best_pocket_id = cand_pk_id
						best_pocket_pos = cand_pk_pos
						best_ideal_yaw = float(cand_input.get("aim_yaw", best_ideal_yaw))
						best_ideal_speed = float(cand_input.get("speed", best_ideal_speed))

	# 4. Build ideal trajectories & ideal cue stop target_pos.
	var ideal_cue_pts := PackedVector3Array()
	var ideal_obj_pts := PackedVector3Array()
	var ideal_ghost_pos := Vector3.ZERO

	if ideal_verified and not best_ideal_pv.is_empty():
		ideal_cue_pts = _preview_pts_to_packed(best_ideal_pv.get("cue_points", []), r)
		ideal_obj_pts = _preview_pts_to_packed(best_ideal_pv.get("object_points", []), r)
		ideal_ghost_pos = _extract_pos3_or_default(best_ideal_pv.get("ghost_ball_pos", null), r, obj_pos)
	elif has_target and not pocket_candidates.is_empty():
		var pk0: Dictionary = pocket_candidates[0]
		ideal_ghost_pos = pk0.get("ghost_pos", obj_pos) as Vector3
		var pk0_pos := pk0.get("pos", obj_pos) as Vector3
		ideal_cue_pts = PackedVector3Array([cue_pos, ideal_ghost_pos])
		ideal_obj_pts = PackedVector3Array([obj_pos, pk0_pos])
		best_ideal_input["aim_yaw"] = best_ideal_yaw
		best_ideal_input["speed"] = best_ideal_speed
		best_ideal_input["tip_x"] = 0.0
		best_ideal_input["tip_y"] = 0.0
	else:
		ideal_cue_pts = actual_cue_pts.duplicate()
		ideal_obj_pts = actual_obj_pts.duplicate()
		ideal_ghost_pos = actual_ghost_pos

	if ideal_cue_pts.size() < 2:
		var idir := Vector3(cos(best_ideal_yaw), 0.0, sin(best_ideal_yaw))
		ideal_cue_pts = PackedVector3Array([cue_pos, cue_pos + idir * 0.70])

	var target_pos := ideal_cue_pts[ideal_cue_pts.size() - 1]
	if not is_finite(target_pos.x) or not is_finite(target_pos.z):
		target_pos = Vector3(cue_pos.x, r, cue_pos.z)

	# 5. Select primary comparison tracks (`actual_pts` vs `ideal_pts`) for SandTableOverlay.
	var comparison_focus := "potting"
	var actual_pts := PackedVector3Array()
	var ideal_pts := PackedVector3Array()

	if scratched:
		comparison_focus = "scratch"
		actual_pts = _truncate_packed_path(actual_cue_pts, 3.2)
		ideal_pts = _truncate_packed_path(ideal_cue_pts, 3.2)
	elif (target_pocketed or any_object_pocketed) and not miscued:
		comparison_focus = "position"
		actual_pts = _truncate_packed_path(actual_cue_pts, 3.2)
		ideal_pts = _truncate_packed_path(ideal_cue_pts, 3.2)
	elif has_target:
		comparison_focus = "potting"
		actual_pts = _build_combined_potting_path(actual_cue_pts, actual_ghost_pos, actual_obj_pts, 2.6)
		ideal_pts = _build_combined_potting_path(ideal_cue_pts, ideal_ghost_pos, ideal_obj_pts, 3.2)
	else:
		comparison_focus = "safety"
		actual_pts = _truncate_packed_path(actual_cue_pts, 2.8)
		ideal_pts = _truncate_packed_path(ideal_cue_pts, 2.8)

	if actual_pts.size() < 2:
		actual_pts = actual_cue_pts
	if ideal_pts.size() < 2:
		ideal_pts = ideal_cue_pts

	# 6. Compute quantified tactical error metrics, grade ("S"/"A"/"B"/"C") and Chinese advice.
	var aim_delta_deg := _wrap_angle_deg(best_ideal_yaw - base_yaw)
	var aim_error_deg := absf(aim_delta_deg)
	var thickness_bias := _compute_thickness_bias(cue_pos, obj_pos, base_yaw, best_ideal_yaw) if has_target else "on_line"
	var speed_delta := base_speed - best_ideal_speed
	var position_error_m := Vector2(actual_cue_stop_pos.x - target_pos.x, actual_cue_stop_pos.z - target_pos.z).length()

	var grade_res := _grade_tactical_execution(
		record,
		ideal_verified,
		aim_error_deg,
		speed_delta,
		best_ideal_speed,
		position_error_m
	)
	var execution_grade := str(grade_res.get("grade", "C"))
	var execution_score := int(grade_res.get("score", 50))

	var cluster_ball_id := _find_cluster_ball_near_path(pre_state, cue_id, target_id, ideal_cue_pts, geom, r)
	var advice := _build_tactical_advice(
		record,
		target_id,
		ideal_verified,
		aim_delta_deg,
		thickness_bias,
		speed_delta,
		best_ideal_speed,
		position_error_m,
		actual_cue_stop_pos,
		target_pos,
		best_ideal_input,
		execution_grade,
		cluster_ball_id,
		geom
	)

	return {
		"valid": true,
		"comparison_focus": comparison_focus,
		"target_ball_id": target_id,
		"actual_pts": actual_pts,
		"ideal_pts": ideal_pts,
		"actual_cue_pts": actual_cue_pts,
		"actual_obj_pts": actual_obj_pts,
		"ideal_cue_pts": ideal_cue_pts,
		"ideal_obj_pts": ideal_obj_pts,
		"target_pos": target_pos,
		"actual_cue_stop_pos": actual_cue_stop_pos,
		"ideal_pocket_pos": best_pocket_pos,
		"ideal_pocket_id": best_pocket_id,
		"ideal_verified": ideal_verified,
		"ideal_input": best_ideal_input,
		"aim_delta_deg": aim_delta_deg,
		"aim_error_deg": aim_error_deg,
		"thickness_bias": thickness_bias,
		"speed_delta": speed_delta,
		"position_error_m": position_error_m,
		"execution_grade": execution_grade,
		"execution_score": execution_score,
		"advice": advice,
	}


static func _resolve_tactical_target_id(
	record: Dictionary,
	pre_state: Dictionary,
	cue_id: int,
	cue_pos: Vector3,
	aim_yaw: float,
	r: float
) -> int:
	var tid := int(record.get("target_ball_id", -1))
	if tid > 0 and tid != cue_id and _ball_exists_unpocketed(pre_state, tid):
		return tid
	tid = int(record.get("first_contact_ball_id", -1))
	if tid > 0 and tid != cue_id and _ball_exists_unpocketed(pre_state, tid):
		return tid
	tid = int(record.get("geometric_hit_ball_id", -1))
	if tid > 0 and tid != cue_id and _ball_exists_unpocketed(pre_state, tid):
		return tid

	var aim_dir := Vector2(cos(aim_yaw), sin(aim_yaw))
	var c2 := Vector2(cue_pos.x, cue_pos.z)
	var best_id := -1
	var best_metric := -INF
	for b_var in pre_state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		if bid <= 0 or bid == cue_id:
			continue
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var bp := _find_ball_pos(pre_state, bid, r)
		var delta := Vector2(bp.x, bp.z) - c2
		var dist := delta.length()
		if dist < 1e-4:
			continue
		var align := (delta / dist).dot(aim_dir)
		var metric := align * 2.0 - dist * 0.25
		if metric > best_metric:
			best_metric = metric
			best_id = bid
	return best_id


static func _ball_exists_unpocketed(state: Dictionary, ball_id: int) -> bool:
	for b_var in state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if int(b.get("id", -1)) == ball_id:
			return str(b.get("state", "stationary")) != "pocketed"
	return false


static func _get_calibrated_pocket_aim_point(pk: Dictionary, geom: Dictionary) -> Vector2:
	var c_arr: Variant = pk.get("center", null)
	if not (c_arr is Array) or (c_arr as Array).size() < 2:
		return Vector2.ZERO
	var cx := float((c_arr as Array)[0])
	var cz := float((c_arr as Array)[1])
	var hx := float(geom.get("length", 2.540)) * 0.5
	var hz := float(geom.get("width", 1.270)) * 0.5
	if str(pk.get("kind", "")) == "side" or absf(cx) < hx * 0.35:
		return Vector2(0.0, signf(cz) * (hz + 0.012))
	return Vector2(signf(cx) * (hx + 0.006), signf(cz) * (hz + 0.006))


static func _aim_yaw_for_object_dir(
	cue_pos: Vector3,
	obj_pos: Vector3,
	want_dir: Vector2,
	r: float
) -> float:
	var c2 := Vector2(cue_pos.x, cue_pos.z)
	var o2 := Vector2(obj_pos.x, obj_pos.z)
	var ghost2 := o2 - want_dir.normalized() * (2.0 * r)
	var c2g := ghost2 - c2
	if c2g.length_squared() < 1e-8:
		return 0.0
	return atan2(c2g.y, c2g.x)


static func _find_tactical_pockets(
	cue_pos: Vector3,
	obj_pos: Vector3,
	ref_obj_dir: Vector3,
	geom: Dictionary,
	r: float
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if not geom.has("pockets"):
		return out
	var c2 := Vector2(cue_pos.x, cue_pos.z)
	var o2 := Vector2(obj_pos.x, obj_pos.z)
	var ref2 := Vector2(ref_obj_dir.x, ref_obj_dir.z)
	var has_ref := ref2.length_squared() > 1e-8
	if has_ref:
		ref2 = ref2.normalized()

	for p_var in geom["pockets"]:
		if not (p_var is Dictionary):
			continue
		var pk := p_var as Dictionary
		var pc_arr: Variant = pk.get("center", null)
		if not (pc_arr is Array) or (pc_arr as Array).size() < 2:
			continue
		var pc := _get_calibrated_pocket_aim_point(pk, geom)
		var to_pk := pc - o2
		var dist_pk := to_pk.length()
		if dist_pk < 1e-4:
			continue
		var want_dir := to_pk / dist_pk
		if str(pk.get("kind", "")) == "side" and absf(want_dir.y) < 0.24:
			continue
		var ghost2 := o2 - want_dir * (2.0 * r)
		var c2g := ghost2 - c2
		var dist_c2g := c2g.length()
		if dist_c2g < 1e-4:
			continue
		var aim_dir := c2g / dist_c2g
		var cos_cut := aim_dir.dot(want_dir)
		if cos_cut < 0.14:
			continue

		var ref_align := want_dir.dot(ref2) if has_ref else 0.0
		var score := cos_cut * 3.0 - dist_pk * 0.65 - dist_c2g * 0.20
		if has_ref and ref_align > 0.50:
			score += ref_align * 4.2
		out.append({
			"id": int(pk.get("id", out.size())),
			"pos": Vector3(pc.x, r, pc.y),
			"ghost_pos": Vector3(ghost2.x, r, ghost2.y),
			"ideal_yaw": atan2(aim_dir.y, aim_dir.x),
			"cos_cut": cos_cut,
			"dist_pk": dist_pk,
			"score": score,
		})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["score"]) > float(b["score"])
	)
	if out.size() > 2:
		out.resize(2)
	return out


static func _find_next_target_ball(
	pre_state: Dictionary,
	cue_id: int,
	target_id: int,
	r: float
) -> Dictionary:
	var best_pos := Vector3(0.0, r, 0.0)
	var best_id := -1
	var best_dist := INF
	for b_var in pre_state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		if bid <= 0 or bid == cue_id or bid == target_id:
			continue
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var bp := _find_ball_pos(pre_state, bid, r)
		var d_center := Vector2(bp.x, bp.z).length()
		if d_center < best_dist:
			best_dist = d_center
			best_id = bid
			best_pos = bp
	return {
		"found": best_id > 0,
		"id": best_id,
		"pos": best_pos,
	}


static func _compute_ideal_speed(
	cue_pos: Vector3,
	obj_pos: Vector3,
	pocket_pos: Vector3,
	cos_cut: float
) -> float:
	var d1 := Vector2(obj_pos.x - cue_pos.x, obj_pos.z - cue_pos.z).length()
	var d2 := Vector2(pocket_pos.x - obj_pos.x, pocket_pos.z - obj_pos.z).length()
	var cut_rad := acos(clampf(cos_cut, 0.0, 1.0))
	var raw := 1.35 + d1 * 0.78 + d2 * 0.95 + cut_rad * 0.65
	return clampf(raw, 1.55, 3.60)


static func _build_tactical_candidate_phases(
	cue_id: int,
	base_yaw: float,
	base_speed: float,
	base_tip_x: float,
	base_tip_y: float,
	base_elev: float,
	record: Dictionary,
	pocket_candidates: Array[Dictionary],
	cue_pos: Vector3,
	obj_pos: Vector3,
	r: float,
	player_potted_cleanly: bool
) -> Array:
	var primary_phase: Array[Dictionary] = []
	var fallback_phase: Array[Dictionary] = []
	if pocket_candidates.is_empty():
		return [primary_phase, fallback_phase]

	var safe_elev := clampf(base_elev, 0.0, 6.0)
	var o2 := Vector2(obj_pos.x, obj_pos.z)
	var to_obj := o2 - Vector2(cue_pos.x, cue_pos.z)

	for pk_idx in range(pocket_candidates.size()):
		var pk: Dictionary = pocket_candidates[pk_idx]
		var pk_id := int(pk["id"])
		var pk_pos := pk["pos"] as Vector3
		var ideal_yaw := float(pk["ideal_yaw"])
		var cos_cut := float(pk["cos_cut"])
		var ctrl_speed := _compute_ideal_speed(cue_pos, obj_pos, pk_pos, cos_cut)

		var want_dir := (Vector2(pk_pos.x, pk_pos.z) - o2).normalized()
		var ideal_dir := Vector2(cos(ideal_yaw), sin(ideal_yaw))
		var cut_sign := 1.0 if _signed_angle_deg_2d(to_obj, ideal_dir) >= 0.0 else -1.0
		var sin_cut := sqrt(maxf(0.0, 1.0 - cos_cut * cos_cut))
		# CIT throws object ball toward undercut (+cut_sign); compensate want_dir by -cut_sign in object-ball space.
		var cit_obj_rad := -cut_sign * deg_to_rad(1.4) * sin_cut
		var cit_yaw := _aim_yaw_for_object_dir(cue_pos, obj_pos, want_dir.rotated(cit_obj_rad), r)

		# Phase 1: heart-of-pocket CIT-compensated & pure geometric candidates.
		primary_phase.append({
			"pocket_id": pk_id,
			"pocket_pos": pk_pos,
			"input": {
				"cue_ball_id": cue_id,
				"aim_yaw": cit_yaw,
				"speed": ctrl_speed,
				"tip_x": 0.0,
				"tip_y": 0.0,
				"elevation_deg": safe_elev,
			},
		})
		if absf(_wrap_angle_deg(cit_yaw - ideal_yaw)) > 0.03:
			primary_phase.append({
				"pocket_id": pk_id,
				"pocket_pos": pk_pos,
				"input": {
					"cue_ball_id": cue_id,
					"aim_yaw": ideal_yaw,
					"speed": ctrl_speed,
					"tip_x": 0.0,
					"tip_y": 0.0,
					"elevation_deg": safe_elev,
				},
			})

		if pk_idx == 0:
			# Controlled draw & follow positioning options on primary pocket.
			primary_phase.append({
				"pocket_id": pk_id,
				"pocket_pos": pk_pos,
				"input": {
					"cue_ball_id": cue_id,
					"aim_yaw": cit_yaw,
					"speed": clampf(ctrl_speed * 1.05, 1.55, 3.60),
					"tip_x": 0.0,
					"tip_y": -0.32,
					"elevation_deg": safe_elev,
				},
			})
			primary_phase.append({
				"pocket_id": pk_id,
				"pocket_pos": pk_pos,
				"input": {
					"cue_ball_id": cue_id,
					"aim_yaw": cit_yaw,
					"speed": clampf(ctrl_speed * 0.92, 1.45, 3.20),
					"tip_x": 0.0,
					"tip_y": 0.28,
					"elevation_deg": safe_elev,
				},
			})
			if player_potted_cleanly:
				primary_phase.append({
					"pocket_id": pk_id,
					"pocket_pos": pk_pos,
					"input": {
						"cue_ball_id": cue_id,
						"aim_yaw": base_yaw,
						"speed": base_speed,
						"tip_x": base_tip_x,
						"tip_y": base_tip_y,
						"elevation_deg": base_elev,
					},
				})
			var squirt_valid := bool(record.get("squirt_valid", false))
			var squirt_deg := float(record.get("squirt_deg", 0.0))
			if absf(base_tip_x) >= 0.18 and squirt_valid and not is_nan(squirt_deg):
				var safe_tx := clampf(base_tip_x, -0.40, 0.40)
				var comp_ratio := safe_tx / base_tip_x if absf(base_tip_x) > 1e-4 else 1.0
				primary_phase.append({
					"pocket_id": pk_id,
					"pocket_pos": pk_pos,
					"input": {
						"cue_ball_id": cue_id,
						"aim_yaw": cit_yaw - deg_to_rad(squirt_deg * comp_ratio * 0.85),
						"speed": ctrl_speed,
						"tip_x": safe_tx,
						"tip_y": clampf(base_tip_y, -0.35, 0.35),
						"elevation_deg": safe_elev,
					},
				})

		# Phase 2 fallback probes in object-ball departure space (distance-invariant across table).
		for obj_off_deg in [-1.8, 1.8, -3.5, 3.5]:
			var probe_yaw := _aim_yaw_for_object_dir(cue_pos, obj_pos, want_dir.rotated(deg_to_rad(obj_off_deg)), r)
			fallback_phase.append({
				"pocket_id": pk_id,
				"pocket_pos": pk_pos,
				"input": {
					"cue_ball_id": cue_id,
					"aim_yaw": probe_yaw,
					"speed": ctrl_speed,
					"tip_x": 0.0,
					"tip_y": 0.0,
					"elevation_deg": safe_elev,
				},
			})

	return [primary_phase, fallback_phase]


static func _score_tactical_candidate(
	pv: Dictionary,
	cand_input: Dictionary,
	base_speed: float,
	has_next_ball: bool,
	next_ball_pos: Vector3,
	geom: Dictionary,
	r: float
) -> float:
	var score := 100.0
	var cue_pts := _preview_pts_to_packed(pv.get("cue_points", []), r)
	var stop_pos := cue_pts[cue_pts.size() - 1] if cue_pts.size() >= 1 else Vector3(0.0, r, 0.0)
	var spd := float(cand_input.get("speed", 2.2))

	if has_next_ball:
		var d_next := Vector2(stop_pos.x - next_ball_pos.x, stop_pos.z - next_ball_pos.z).length()
		score -= absf(d_next - 0.48) * 18.0
		if d_next < 0.14:
			score -= 12.0
	else:
		var d_center := Vector2(stop_pos.x, stop_pos.z).length()
		score -= d_center * 14.0

	if _is_near_rail(stop_pos, geom, 0.09):
		score -= 10.0

	# Prefer calm, repeatable speeds over slamming the table.
	if spd > 3.4:
		score -= (spd - 3.4) * 11.0
	elif spd < 1.2:
		score -= (1.2 - spd) * 10.0

	# Slight preference for neutral / controlled spin & proximity to player's natural tempo when otherwise tied.
	var tip_mag := Vector2(float(cand_input.get("tip_x", 0.0)), float(cand_input.get("tip_y", 0.0))).length()
	score -= tip_mag * 3.0
	score -= minf(absf(spd - base_speed), 1.5) * 1.2
	return score


static func _preview_pts_to_packed(raw: Variant, r: float) -> PackedVector3Array:
	var pts := PackedVector3Array()
	if not (raw is Array):
		return pts
	for p_var in raw as Array:
		var v := Vector3.ZERO
		var ok := false
		if p_var is Array and (p_var as Array).size() >= 3:
			var a := p_var as Array
			v = Vector3(float(a[0]), r, float(a[2]))
			ok = is_finite(v.x) and is_finite(v.z)
		elif p_var is Vector3:
			var p3 := p_var as Vector3
			v = Vector3(p3.x, r, p3.z)
			ok = is_finite(v.x) and is_finite(v.z)
		if ok:
			if pts.is_empty() or Vector2(v.x - pts[pts.size() - 1].x, v.z - pts[pts.size() - 1].z).length_squared() > 1e-7:
				pts.append(v)
	return pts


static func _array_pts_to_packed(raw: Variant, r: float) -> PackedVector3Array:
	return _preview_pts_to_packed(raw, r)


static func _extract_pos3_or_default(raw: Variant, r: float, fallback: Vector3) -> Vector3:
	if raw is Array and (raw as Array).size() >= 3:
		var a := raw as Array
		var v := Vector3(float(a[0]), r, float(a[2]))
		if is_finite(v.x) and is_finite(v.z):
			return v
	elif raw is Vector3:
		var p3 := raw as Vector3
		if is_finite(p3.x) and is_finite(p3.z):
			return Vector3(p3.x, r, p3.z)
	return Vector3(fallback.x, r, fallback.z)


static func _build_combined_potting_path(
	cue_pts: PackedVector3Array,
	ghost_pos: Vector3,
	obj_pts: PackedVector3Array,
	max_obj_len: float
) -> PackedVector3Array:
	var out := PackedVector3Array()
	if cue_pts.is_empty():
		return _truncate_packed_path(obj_pts, max_obj_len)

	if obj_pts.size() >= 2:
		# Take cue path prefix up to ghost_pos, then smoothly transition through obj_pts.
		var g2 := Vector2(ghost_pos.x, ghost_pos.z)
		var best_idx := 0
		var best_d2 := INF
		for i in range(cue_pts.size()):
			var p2 := Vector2(cue_pts[i].x, cue_pts[i].z)
			var d2 := p2.distance_squared_to(g2)
			if d2 < best_d2:
				best_d2 = d2
				best_idx = i
				if d2 < 1e-6:
					break
		for i in range(best_idx + 1):
			_append_unique_pt(out, cue_pts[i])
		if is_finite(ghost_pos.x) and is_finite(ghost_pos.z):
			_append_unique_pt(out, ghost_pos)
		var trunc_obj := _truncate_packed_path(obj_pts, max_obj_len)
		for p in trunc_obj:
			_append_unique_pt(out, p)
		return out

	return _truncate_packed_path(cue_pts, max_obj_len)


static func _append_unique_pt(pts: PackedVector3Array, v: Vector3) -> void:
	if not (is_finite(v.x) and is_finite(v.z)):
		return
	if pts.is_empty() or Vector2(v.x - pts[pts.size() - 1].x, v.z - pts[pts.size() - 1].z).length_squared() > 1e-7:
		pts.append(v)


static func _truncate_packed_path(pts: PackedVector3Array, max_len: float) -> PackedVector3Array:
	if pts.size() <= 1 or max_len <= 0.0:
		return pts.duplicate()
	var out := PackedVector3Array()
	out.append(pts[0])
	var accum := 0.0
	for i in range(pts.size() - 1):
		var a := pts[i]
		var b := pts[i + 1]
		var seg := Vector2(b.x - a.x, b.z - a.z).length()
		if seg < 1e-5:
			continue
		if accum + seg >= max_len:
			var frac := (max_len - accum) / seg
			out.append(a.lerp(b, clampf(frac, 0.0, 1.0)))
			break
		accum += seg
		out.append(b)
	return out


static func _compute_thickness_bias(
	cue_pos: Vector3,
	obj_pos: Vector3,
	actual_yaw: float,
	ideal_yaw: float
) -> String:
	var delta_deg := _wrap_angle_deg(ideal_yaw - actual_yaw)
	if absf(delta_deg) < 0.25:
		return "on_line"
	var to_obj := Vector2(obj_pos.x - cue_pos.x, obj_pos.z - cue_pos.z)
	if to_obj.length_squared() < 1e-6:
		return "left" if delta_deg > 0.0 else "right"
	var actual_dir := Vector2(cos(actual_yaw), sin(actual_yaw))
	var ideal_dir := Vector2(cos(ideal_yaw), sin(ideal_yaw))
	var act_off := absf(_signed_angle_deg_2d(to_obj, actual_dir))
	var idl_off := absf(_signed_angle_deg_2d(to_obj, ideal_dir))
	if idl_off < 0.35:
		return "left" if delta_deg > 0.0 else "right"
	if act_off < idl_off - 0.15:
		return "thick"
	if act_off > idl_off + 0.15:
		return "thin"
	return "left" if delta_deg > 0.0 else "right"


static func _grade_tactical_execution(
	record: Dictionary,
	ideal_verified: bool,
	aim_error_deg: float,
	speed_delta: float,
	ideal_speed: float,
	position_error_m: float
) -> Dictionary:
	var miscued := bool(record.get("miscued", false))
	var scratched := bool(record.get("scratched", false))
	var target_pocketed := bool(record.get("target_pocketed", false))
	var any_object_pocketed := bool(record.get("any_object_pocketed", false))
	var rattled_jaw := bool(record.get("rattled_jaw", false))
	var first_contact := int(record.get("first_contact_ball_id", -1))
	var exec_err := absf(float(record.get("exec_yaw_deg", 0.0)))
	var speed_err_ratio := absf(speed_delta) / maxf(ideal_speed, 0.8)

	if miscued or scratched or first_contact < 0:
		var base_c := 24 if miscued else (28 if scratched else 20)
		return {"grade": "C", "score": base_c}

	if target_pocketed or any_object_pocketed:
		var raw_score := 98.0
		raw_score -= exec_err * 8.0
		raw_score -= position_error_m * 30.0
		raw_score -= speed_err_ratio * 16.0
		if rattled_jaw:
			raw_score -= 14.0
		var score_i := clampi(int(round(raw_score)), 60, 100)
		if (
			not rattled_jaw
			and exec_err <= 0.45
			and (not ideal_verified or (position_error_m <= 0.24 and speed_err_ratio <= 0.35 and aim_error_deg <= 1.2))
		):
			return {"grade": "S", "score": maxi(score_i, 90)}
		if exec_err <= 1.0 and (not ideal_verified or (position_error_m <= 0.48 and speed_err_ratio <= 0.65)):
			return {"grade": "A", "score": clampi(score_i, 78, 89)}
		return {"grade": "B", "score": clampi(score_i, 62, 77)}

	# Missed shot (non-scratch, contacted a ball).
	var target_id := int(record.get("target_ball_id", -1))
	var hit_right_ball := (target_id <= 0) or (first_contact == target_id)
	if hit_right_ball and (rattled_jaw or (ideal_verified and aim_error_deg <= 1.2 and exec_err <= 1.2)):
		var near_score := clampi(int(round(74.0 - aim_error_deg * 8.0)), 60, 76)
		return {"grade": "B", "score": near_score}

	var miss_score := clampi(int(round(56.0 - minf(aim_error_deg, 6.0) * 6.0)), 18, 58)
	return {"grade": "C", "score": miss_score}


static func _find_cluster_ball_near_path(
	pre_state: Dictionary,
	cue_id: int,
	target_id: int,
	cue_path: PackedVector3Array,
	geom: Dictionary,
	r: float
) -> int:
	if cue_path.size() < 2:
		return -1
	for b_var in pre_state.get("balls", []):
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		if bid <= 0 or bid == cue_id or bid == target_id:
			continue
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var bp := _find_ball_pos(pre_state, bid, r)
		if not _is_near_rail(bp, geom, 0.14):
			continue
		if _point_to_polyline_dist_xz(bp, cue_path) <= 0.18:
			return bid
	return -1


static func _point_to_polyline_dist_xz(pt: Vector3, poly: PackedVector3Array) -> float:
	if poly.is_empty():
		return INF
	var p2 := Vector2(pt.x, pt.z)
	if poly.size() == 1:
		return p2.distance_to(Vector2(poly[0].x, poly[0].z))
	var best := INF
	for i in range(poly.size() - 1):
		var a := Vector2(poly[i].x, poly[i].z)
		var b := Vector2(poly[i + 1].x, poly[i + 1].z)
		var ab := b - a
		var l2 := ab.length_squared()
		var t := 0.0 if l2 < 1e-10 else clampf((p2 - a).dot(ab) / l2, 0.0, 1.0)
		var d := p2.distance_to(a + ab * t)
		if d < best:
			best = d
	return best


static func _build_tactical_advice(
	record: Dictionary,
	target_id: int,
	ideal_verified: bool,
	aim_delta_deg: float,
	thickness_bias: String,
	speed_delta: float,
	ideal_speed: float,
	position_error_m: float,
	actual_cue_stop_pos: Vector3,
	target_pos: Vector3,
	ideal_input: Dictionary,
	execution_grade: String,
	cluster_ball_id: int,
	geom: Dictionary
) -> String:
	var miscued := bool(record.get("miscued", false))
	var scratched := bool(record.get("scratched", false))
	var target_pocketed := bool(record.get("target_pocketed", false))
	var any_object_pocketed := bool(record.get("any_object_pocketed", false))
	var rattled_jaw := bool(record.get("rattled_jaw", false))
	var first_contact := int(record.get("first_contact_ball_id", -1))
	var exec_yaw_deg := float(record.get("exec_yaw_deg", 0.0))
	var squirt_valid := bool(record.get("squirt_valid", false))
	var squirt_deg := float(record.get("squirt_deg", 0.0))
	var base_tip_x := float(record.get("tip_x", 0.0))
	var corr_dir := "右" if aim_delta_deg >= 0.0 else "左"
	var abs_delta := absf(aim_delta_deg)

	if miscued:
		var gf_pct := int(round(clampf(float(record.get("grip_factor", 1.0)), 0.0, 1.0) * 100.0))
		return "击点越界引发滑杆（抓合率 %d%%），收回皮头击点至安全环内并放稳出杆即可恢复旋转控制" % gf_pct

	if scratched:
		if ideal_verified and speed_delta > 0.45:
			var id_ty := float(ideal_input.get("tip_y", 0.0))
			var spin_hint := "低杆" if id_ty < -0.10 else ("高杆" if id_ty > 0.10 else "中杆")
			return "母球发力偏大导致摔袋，减力至 %.1f m/s 并配合轻%s可稳留安全走位区" % [ideal_speed, spin_hint]
		return "母球分离角直指袋口导致摔袋，微调瞄点与高低杆即可避开袋口并稳住走位"

	if first_contact < 0:
		if ideal_verified and target_id > 0:
			return "出杆未触及 %d 号目标球，瞄点需向%s修正 %.1f° 以对准进袋线" % [target_id, corr_dir, abs_delta]
		return "母球未命中目标球，请重新确认瞄准线并放慢出杆节奏"

	if target_pocketed or any_object_pocketed:
		if execution_grade == "S":
			return "进袋干脆且母球停位精准（偏差 %.2fm），出杆与走位节奏俱佳" % position_error_m
		if speed_delta > 0.60 and position_error_m > 0.28:
			var crossed_mid := (
				(actual_cue_stop_pos.x * target_pos.x < 0.0)
				or (absf(actual_cue_stop_pos.x) > 0.35 and absf(target_pos.x) <= 0.35)
				or _is_near_rail(actual_cue_stop_pos, geom, 0.12)
			)
			if crossed_mid:
				return "击球速度偏大（超出 %.1f m/s）导致走位越过中袋窗口，减力控速可稳停理想区" % speed_delta
			return "击球速度偏大（超出 %.1f m/s）导致走位越过理想停位区，略减杆速可更好衔接下球" % speed_delta
		if speed_delta < -0.50 and position_error_m > 0.28:
			return "目标球入袋但击球力度偏小，略加力至 %.1f m/s 可让母球走位更从容" % ideal_speed
		if rattled_jaw and ideal_verified and abs_delta >= 0.15:
			return "目标球晃袋入袋，瞄点向%s微调 %.1f° 可空心入袋并稳住母球走位" % [corr_dir, abs_delta]
		if position_error_m > 0.32:
			return "目标球顺利入袋，母球停位偏离理想点 %.2fm，微调高低杆可收窄走位误差" % position_error_m
		return "目标球稳健入袋，保持中速出杆可进一步压缩母球停位偏差"

	# Missed target ball (non-scratch, made contact).
	if squirt_valid and not is_nan(squirt_deg) and absf(squirt_deg) >= 0.45 and absf(base_tip_x) >= 0.25 and ideal_verified:
		return "加塞让点偏转 %.1f°，瞄点向%s修正 %.1f° 即可抵消偏转并稳健入袋" % [absf(squirt_deg), corr_dir, abs_delta]

	if absf(exec_yaw_deg) >= 0.65 and ideal_verified:
		var exec_dir := _dir_label_zh(exec_yaw_deg, 0.05)
		return "出杆临门%s %.1f° 导致偏线，稳住直拉并将瞄点向%s修正 %.1f° 即可入袋" % [exec_dir, absf(exec_yaw_deg), corr_dir, abs_delta]

	if ideal_verified:
		if abs_delta < 0.35:
			if speed_delta > 0.65:
				return "瞄点准确，但击球速度偏大（超出 %.1f m/s）导致袋口弹球，降速至 %.1f m/s 即可稳健入袋" % [speed_delta, ideal_speed]
			if speed_delta < -0.50:
				return "瞄点准确，但出杆力度偏小，加力至 %.1f m/s 即可送球入袋并兼顾走位" % ideal_speed

		var id_tx := float(ideal_input.get("tip_x", 0.0))
		var id_ty := float(ideal_input.get("tip_y", 0.0))
		var spin_clause := "并控制中速"
		if id_tx > 0.14:
			spin_clause = "加右塞"
		elif id_tx < -0.14:
			spin_clause = "加左塞"
		elif id_ty < -0.18:
			spin_clause = "配轻低杆"
		elif id_ty > 0.18:
			spin_clause = "配轻高杆"

		if thickness_bias == "thick":
			if cluster_ball_id > 0:
				return "瞄点偏厚 %.1f°，略向%s让薄%s可顺带K开边球并稳健入袋" % [abs_delta, corr_dir, spin_clause]
			return "瞄点偏厚 %.1f°，略向%s让薄%s即可顺畅入袋并兼顾走位" % [abs_delta, corr_dir, spin_clause]
		if thickness_bias == "thin":
			return "瞄点偏薄 %.1f°，略向%s吃厚%s可稳定入袋并控制母球停位" % [abs_delta, corr_dir, spin_clause]
		var err_side := "左偏" if aim_delta_deg > 0.0 else "右偏"
		return "瞄点%s %.1f°，向%s微调%s即可沿理想进袋线稳定落袋" % [err_side, abs_delta, corr_dir, spin_clause]

	if rattled_jaw:
		return "目标球擦袋角弹出，放缓杆速并微调瞄点向袋心即可避免晃袋"
	return "当前球路角度受限，建议降低击球速度或改选防守走位线"


static func _signed_angle_deg_2d(ref_v: Vector2, actual_v: Vector2) -> float:
	if ref_v.length_squared() < 1e-10 or actual_v.length_squared() < 1e-10:
		return 0.0
	var r2 := ref_v.normalized()
	var a2 := actual_v.normalized()
	var cross_v := r2.x * a2.y - r2.y * a2.x
	var dot_v := clampf(r2.dot(a2), -1.0, 1.0)
	return rad_to_deg(atan2(cross_v, dot_v))
