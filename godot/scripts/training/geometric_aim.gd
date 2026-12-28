class_name GeometricAim
extends RefCounted

## Pure 2D XZ geometric ray-casting for aiming overlays and pre-shot baseline analysis.
## NEVER calls SimBridge.preview_shot().

const EPS_TOUCH := 1e-5
const EPS_APPROACH := 1e-6
const EPS_NORMAL := 1e-7
const EPS_DISC := 1e-7
const EPS_TIE := 1e-6
const JAW_ARC_TOL := 0.05
const FALLBACK_RAY_LEN := 3.20
const ELEVATION_HIDE_DEG := 12.0
const AUTO_CLEARANCE_MAX_STRAIGHT_DEG := 38.0
const MASSE_SPIN_THRESHOLD := 0.08
const THIN_CUT_MIN_COS := 0.08
const THIN_CUT_FULL_COS := 0.22


static func compute_aim(
	cue_pos: Vector3,
	aim_yaw: float,
	geometry: Dictionary,
	state: Dictionary,
	elevation_deg: float = 0.0,
	target_stub_len: float = 0.16,
	tip_x: float = 0.0,
	is_auto_clearance: bool = false
) -> Dictionary:
	var r := float(geometry.get("ball_radius", 0.028575))
	if not is_finite(r) or r <= 1e-5:
		r = 0.028575

	var c := Vector2(cue_pos.x, cue_pos.z)
	var u := Vector2(cos(aim_yaw), sin(aim_yaw))
	if u.length_squared() < 1e-10 or not (is_finite(u.x) and is_finite(u.y)):
		u = Vector2.RIGHT
	else:
		u = u.normalized()

	var balls_raw: Array = state.get("balls", []) if state.has("balls") else []
	var segments_raw: Array = geometry.get("segments", []) if geometry.has("segments") else []
	var jaws_raw: Array = geometry.get("jaws", []) if geometry.has("jaws") else []
	var pockets_raw: Array = geometry.get("pockets", []) if geometry.has("pockets") else []

	# 1. Earliest ball-ball contact (2R inflated circles, excluding cue ball id == 0 and pocketed balls).
	var ball_hit := _raycast_balls(c, u, r, balls_raw, 0, -1)
	var has_ball_candidate := bool(ball_hit["hit"])
	var t_ball := float(ball_hit["t"])
	var hit_ball_id := int(ball_hit["ball_id"])
	var hit_ball_pos2 := ball_hit["ball_pos"] as Vector2

	# 2. Earliest straight cushion segment or valid jaw arc hit.
	var rail_hit := _raycast_rails_and_jaws(c, u, r, segments_raw, jaws_raw)
	var has_rail_candidate := bool(rail_hit["hit"])
	var t_rail := float(rail_hit["t"])
	var rail_kind := str(rail_hit["kind"])

	# 3. Pocket drop circle fallback so cue ray aimed straight into a pocket stops cleanly at throat.
	var pocket_hit := _raycast_pockets(c, u, pockets_raw)
	var has_pocket_candidate := bool(pocket_hit["hit"])
	var t_pocket := float(pocket_hit["t"])

	# Arbitrate ball vs cushion/jaw vs pocket.
	var has_ball_hit := false
	var hit_kind := "none"
	var hit_t := FALLBACK_RAY_LEN

	if has_ball_candidate and (not has_rail_candidate or t_ball <= t_rail + EPS_TIE):
		# Also confirm cue ball does not drop into a pocket strictly earlier than hitting ball.
		if not has_pocket_candidate or t_ball <= t_pocket + EPS_TIE:
			has_ball_hit = true
			hit_kind = "ball"
			hit_t = t_ball
		else:
			hit_kind = "none"
			hit_t = t_pocket
	elif has_rail_candidate:
		if not has_pocket_candidate or t_rail <= t_pocket + EPS_TIE:
			hit_kind = rail_kind
			hit_t = t_rail
		else:
			hit_kind = "none"
			hit_t = t_pocket
	elif has_pocket_candidate:
		hit_kind = "none"
		hit_t = t_pocket

	var cue_end_2d := c + u * hit_t
	var cue_end_pos := Vector3(cue_end_2d.x, r, cue_end_2d.y)

	if not has_ball_hit:
		return {
			"has_ball_hit": false,
			"hit_ball_id": -1,
			"hit_kind": hit_kind,
			"hit_t": hit_t,
			"cue_end_pos": cue_end_pos,
			"ghost_pos": Vector3.ZERO,
			"kiss_pos": Vector3.ZERO,
			"obj_center": Vector3.ZERO,
			"obj_dir": Vector3.ZERO,
			"cos_cut": 0.0,
			"show_target_stub": false,
			"target_stub_alpha": 0.0,
			"target_stub_end": Vector3.ZERO,
			"target_stub_clipped": false,
			"stub_hidden_reason": "",
		}

	# 4. Target ball geometric line of centers & anti-penetration short direction stub.
	var ghost_2d := cue_end_2d
	var ghost_pos := Vector3(ghost_2d.x, r, ghost_2d.y)
	var obj_center := Vector3(hit_ball_pos2.x, r, hit_ball_pos2.y)
	var kiss_pos := (ghost_pos + obj_center) * 0.5

	var line_vec := hit_ball_pos2 - ghost_2d
	var n_obj_2d := line_vec.normalized() if line_vec.length_squared() > 1e-12 else u
	var obj_dir := Vector3(n_obj_2d.x, 0.0, n_obj_2d.y)
	var cos_cut := clampf(u.dot(n_obj_2d), 0.0, 1.0)

	var max_stub := maxf(target_stub_len, 0.0)
	var stub_t := max_stub
	var stub_clipped := false

	if max_stub > 1e-6:
		# Secondary ray from hit_ball_pos2 along n_obj_2d; exclude cue ball (0) and hit_ball_id itself.
		var obs_t := INF
		var sec_ball := _raycast_balls(hit_ball_pos2, n_obj_2d, r, balls_raw, 0, hit_ball_id)
		if bool(sec_ball["hit"]):
			obs_t = minf(obs_t, float(sec_ball["t"]))

		var sec_rail := _raycast_rails_and_jaws(hit_ball_pos2, n_obj_2d, r, segments_raw, jaws_raw)
		if bool(sec_rail["hit"]):
			obs_t = minf(obs_t, float(sec_rail["t"]))

		var sec_pocket := _raycast_pockets(hit_ball_pos2, n_obj_2d, pockets_raw)
		if bool(sec_pocket["hit"]):
			obs_t = minf(obs_t, float(sec_pocket["t"]))

		if obs_t < max_stub - EPS_TIE:
			stub_t = maxf(0.0, obs_t)
			stub_clipped = true

	var stub_end_2d := hit_ball_pos2 + n_obj_2d * stub_t
	var target_stub_end := Vector3(stub_end_2d.x, r, stub_end_2d.y)
	var target_stub_alpha := clampf(
		(cos_cut - THIN_CUT_MIN_COS) / (THIN_CUT_FULL_COS - THIN_CUT_MIN_COS),
		0.0,
		1.0
	)
	var allow_straight_clearance := (
		is_auto_clearance
		and absf(tip_x) < MASSE_SPIN_THRESHOLD
		and elevation_deg <= AUTO_CLEARANCE_MAX_STRAIGHT_DEG
	)
	var elev_hides_stub := (elevation_deg > ELEVATION_HIDE_DEG) and (not allow_straight_clearance)
	var show_target_stub := (
		not elev_hides_stub
		and target_stub_alpha > 1e-4
		and stub_t > 1e-4
	)
	var stub_hidden_reason := ""
	if not show_target_stub:
		if elev_hides_stub:
			stub_hidden_reason = "elevated_masse"
		elif target_stub_alpha <= 1e-4:
			stub_hidden_reason = "thin_cut"
		elif stub_t <= 1e-4:
			stub_hidden_reason = "blocked_stub"

	return {
		"has_ball_hit": true,
		"hit_ball_id": hit_ball_id,
		"hit_kind": "ball",
		"hit_t": hit_t,
		"cue_end_pos": cue_end_pos,
		"ghost_pos": ghost_pos,
		"kiss_pos": kiss_pos,
		"obj_center": obj_center,
		"obj_dir": obj_dir,
		"cos_cut": cos_cut,
		"show_target_stub": show_target_stub,
		"target_stub_alpha": target_stub_alpha,
		"target_stub_end": target_stub_end,
		"target_stub_clipped": stub_clipped,
		"stub_hidden_reason": stub_hidden_reason,
	}


static func _raycast_balls(
	origin: Vector2,
	dir: Vector2,
	r: float,
	balls_raw: Array,
	exclude_id_a: int,
	exclude_id_b: int
) -> Dictionary:
	var rad := 2.0 * r
	var rad_sq := rad * rad
	var touch_rad_sq := (rad + EPS_TOUCH) * (rad + EPS_TOUCH)

	var best_hit := false
	var best_t := INF
	var best_id := -1
	var best_pos := Vector2.ZERO

	for b_var in balls_raw:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		if bid == exclude_id_a or bid == exclude_id_b or bid < 0:
			continue
		if str(b.get("state", "stationary")) == "pocketed":
			continue

		var b_pos := _extract_ball_xz(b.get("pos", null))
		if not (is_finite(b_pos.x) and is_finite(b_pos.y)):
			continue

		var dp := b_pos - origin
		var dist_sq := dp.length_squared()
		var proj := dp.dot(dir)
		var cand_t := -1.0

		if dist_sq <= touch_rad_sq:
			# Frozen / slightly overlapping ball: only register hit when aiming INTO the ball.
			if proj > EPS_APPROACH:
				cand_t = 0.0
			else:
				continue
		else:
			if proj <= 0.0:
				continue
			var disc := proj * proj - (dist_sq - rad_sq)
			if disc < -EPS_DISC:
				continue
			cand_t = maxf(0.0, proj - sqrt(maxf(0.0, disc)))

		if cand_t < 0.0:
			continue

		if (not best_hit) or (cand_t < best_t - EPS_TIE) or (absf(cand_t - best_t) <= EPS_TIE and bid < best_id):
			best_hit = true
			best_t = cand_t
			best_id = bid
			best_pos = b_pos

	return {
		"hit": best_hit,
		"t": best_t,
		"ball_id": best_id,
		"ball_pos": best_pos,
	}


static func _raycast_rails_and_jaws(
	origin: Vector2,
	dir: Vector2,
	r: float,
	segments_raw: Array,
	jaws_raw: Array
) -> Dictionary:
	var best_hit := false
	var best_t := INF
	var best_kind := "none"

	# Straight cushion segments (ball center plane is offset inward by R).
	for s_var in segments_raw:
		if not (s_var is Dictionary):
			continue
		var seg := s_var as Dictionary
		var a := _extract_vec2(seg.get("a", null))
		var b := _extract_vec2(seg.get("b", null))
		var n := _extract_vec2(seg.get("normal", null))
		if n.length_squared() < 1e-10:
			continue
		n = n.normalized()

		# Approach-only test: ignore parallel or outward rays (prevents frozen-to-rail lockup).
		var denom := dir.dot(n)
		if denom >= -EPS_NORMAL:
			continue

		var seg_vec := b - a
		var seg_len := float(seg.get("length", seg_vec.length()))
		if seg_len <= 1e-6:
			continue
		var seg_tan := seg_vec / seg_vec.length()

		var signed_dist := (origin - a).dot(n)
		var d_to_plane := signed_dist - r
		if d_to_plane < -1e-3:
			# Ball center is already behind this cushion plane (e.g., inside a pocket throat).
			continue

		var t := 0.0 if d_to_plane <= EPS_TOUCH else (d_to_plane / (-denom))
		var hit_pt := origin + dir * t
		var proj_s := (hit_pt - a).dot(seg_tan)
		if proj_s < -EPS_TOUCH or proj_s > seg_len + EPS_TOUCH:
			continue

		if (not best_hit) or (t < best_t - EPS_TIE):
			best_hit = true
			best_t = t
			best_kind = "cushion"

	# 12 rounded pocket jaw arcs (inflated radius jaw.radius + R, filtered to active arc span).
	for j_var in jaws_raw:
		if not (j_var is Dictionary):
			continue
		var jaw := j_var as Dictionary
		var jc := _extract_vec2(jaw.get("center", null))
		var jr := float(jaw.get("radius", 0.0))
		if jr <= 0.0:
			continue
		var start_ang := float(jaw.get("start_angle", 0.0))
		var end_ang := float(jaw.get("end_angle", 0.0))
		var has_arc_angles := jaw.has("start_angle") and jaw.has("end_angle")

		var rad := jr + r
		var rad_sq := rad * rad
		var touch_rad_sq := (rad + EPS_TOUCH) * (rad + EPS_TOUCH)
		var dp := jc - origin
		var dist_sq := dp.length_squared()
		var proj := dp.dot(dir)
		var cand_t := -1.0

		if dist_sq <= touch_rad_sq:
			# Frozen to jaw: only register hit if aiming INTO jaw center on the active arc face.
			if proj > EPS_APPROACH:
				cand_t = 0.0
			else:
				continue
		else:
			if proj <= 0.0:
				continue
			var disc := proj * proj - (dist_sq - rad_sq)
			if disc < -EPS_DISC:
				continue
			cand_t = maxf(0.0, proj - sqrt(maxf(0.0, disc)))

		if cand_t < 0.0:
			continue

		var hit_pt := origin + dir * cand_t
		if has_arc_angles:
			var hit_ang := atan2(hit_pt.y - jc.y, hit_pt.x - jc.x)
			if not _is_angle_in_arc(hit_ang, start_ang, end_ang, JAW_ARC_TOL):
				continue

		if (not best_hit) or (cand_t < best_t - EPS_TIE):
			best_hit = true
			best_t = cand_t
			best_kind = "jaw"

	return {
		"hit": best_hit,
		"t": best_t,
		"kind": best_kind,
	}


static func _raycast_pockets(origin: Vector2, dir: Vector2, pockets_raw: Array) -> Dictionary:
	var best_hit := false
	var best_t := INF

	for p_var in pockets_raw:
		if not (p_var is Dictionary):
			continue
		var pk := p_var as Dictionary
		var pc := _extract_vec2(pk.get("center", null))
		var dr := float(pk.get("drop_radius", 0.0))
		if dr <= 1e-5:
			continue

		var dr_sq := dr * dr
		var touch_sq := (dr + EPS_TOUCH) * (dr + EPS_TOUCH)
		var dp := pc - origin
		var dist_sq := dp.length_squared()
		var proj := dp.dot(dir)
		var cand_t := -1.0

		if dist_sq <= touch_sq:
			if proj > EPS_APPROACH:
				cand_t = 0.0
			else:
				continue
		else:
			if proj <= 0.0:
				continue
			var disc := proj * proj - (dist_sq - dr_sq)
			if disc < -EPS_DISC:
				continue
			cand_t = maxf(0.0, proj - sqrt(maxf(0.0, disc)))

		if cand_t >= 0.0 and ((not best_hit) or cand_t < best_t):
			best_hit = true
			best_t = cand_t

	return {
		"hit": best_hit,
		"t": best_t,
	}


static func _is_angle_in_arc(angle: float, start_angle: float, end_angle: float, tol: float) -> bool:
	var lo := minf(start_angle, end_angle)
	var hi := maxf(start_angle, end_angle)
	var span := hi - lo
	if span >= TAU - 1e-5:
		return true
	var rel := fposmod(angle - lo, TAU)
	return rel <= (span + tol) or rel >= (TAU - tol)


static func _extract_ball_xz(raw: Variant) -> Vector2:
	if raw is Vector3:
		var v := raw as Vector3
		return Vector2(v.x, v.z)
	if raw is Array:
		var a := raw as Array
		if a.size() >= 3:
			return Vector2(float(a[0]), float(a[2]))
		if a.size() == 2:
			return Vector2(float(a[0]), float(a[1]))
	return Vector2(NAN, NAN)


static func _extract_vec2(raw: Variant) -> Vector2:
	if raw is Vector2:
		return raw as Vector2
	if raw is Vector3:
		var v := raw as Vector3
		return Vector2(v.x, v.z)
	if raw is Array:
		var a := raw as Array
		if a.size() >= 2:
			return Vector2(float(a[0]), float(a[1]))
	return Vector2.ZERO
