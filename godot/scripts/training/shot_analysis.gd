class_name ShotAnalysis
extends RefCounted

## Causally separated post-shot three-layer error analysis and verified correction hints.
## Zero-Emoji guarantee: uses only NotoSansSC-native symbols.

const _GeometricAim := preload("res://scripts/training/geometric_aim.gd")

const MAX_VERIFICATION_TRIALS := 2
const COMPLEX_ELEVATION_DEG := 12.0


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
