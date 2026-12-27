class_name GhostLayoutGenerator
extends RefCounted

## Deterministic 3-tier geometrically verified layout generator for Chinese 8-Ball
## Ghost Run-Out mode (2..10 balls across all 4 EquipmentCatalog tables).
##
## Coordinate convention:
##   - C++ / 2D plane: Vector2(x, y) where x in [-length/2, +length/2], y in [-width/2, +width/2].
##   - Godot 3D / state["balls"] pos: [x, ball_radius, y].
##
## Zero UI / rendering / audio dependencies. Safe on macOS & Android with identical seed outputs.

const LAYOUT_GEN_VERSION := "ghost-gen-v1"
const MIN_BALL_COUNT := 2
const MAX_BALL_COUNT := 10
const GHOST_OBJECT_IDS: Array[int] = [1, 2, 3, 4, 5, 6, 7, 9, 10]
const DAILY_TABLES: Array[String] = ["xingpai_pro", "joy_fast", "vintage_nap"]
const DAILY_BALL_COUNTS: Array[int] = [4, 5, 6]

const MAX_RANDOM_ATTEMPTS := 64
const MAX_BALL_PLACE_RETRIES := 40

# Tier 1 geometric thresholds (in multiples of ball_radius R).
const CUSHION_MIN_R := 2.2
const PAIRWISE_MIN_R := 3.2
const POCKET_CLEAR_EXTRA_R := 1.45

# Tier 2 geometric thresholds.
const CORRIDOR_BLOCK_R := 2.02
const GHOST_CUSHION_MIN_R := 1.12
const GHOST_POCKET_EXTRA_R := 0.50
const GHOST_OTHER_BALL_MIN_R := 2.08
const BIH_CUE_CUSHION_MIN_R := 1.50
const BIH_CUE_BALL_MIN_R := 3.00
const BIH_CUE_POCKET_EXTRA_R := 1.50
const MIN_COS_CUT := 0.52 # ~58.7 deg max cut angle

# Tier 3 spatial spread threshold.
const MIN_X_SPAN_RATIO := 0.35

const EPS := 1e-5

# Pre-designed conservative well-spaced coordinates in normalized table ratios
# (x_ratio in [-1, 1] scaled by half_l, y_ratio in [-1, 1] scaled by half_w).
# Slot 0..8 are ordinary object balls in GHOST_OBJECT_IDS order; 8-ball has its own anchor.
const FALLBACK_EIGHT_RATIO := Vector2(0.58, -0.40)
const FALLBACK_ORDINARY_RATIOS: Array[Vector2] = [
	Vector2(-0.50, -0.40), # id 1 -> clean shot to top-left corner
	Vector2(0.50, 0.42),   # id 2 -> clean shot to bottom-right corner
	Vector2(-0.50, 0.42),  # id 3 -> clean shot to bottom-left corner
	Vector2(0.04, -0.44),  # id 4 -> straight shot to top-mid side pocket
	Vector2(-0.04, 0.44),  # id 5 -> straight shot to bottom-mid side pocket
	Vector2(0.28, -0.06),  # id 6 -> open center-right
	Vector2(-0.28, 0.24),  # id 7 -> open center-left (clear of cue->slot0 line)
	Vector2(0.76, 0.04),   # id 9 -> open right-end
	Vector2(-0.76, 0.02),  # id 10 -> open left-end
]


static func get_target_ball_ids(ball_count: int) -> Array[int]:
	var n := clampi(ball_count, MIN_BALL_COUNT, MAX_BALL_COUNT)
	var ids: Array[int] = GHOST_OBJECT_IDS.slice(0, n - 1)
	ids.append(8)
	return ids


static func table_has_nap(table_id: String) -> bool:
	var t := EquipmentCatalog.get_table(table_id)
	var phys: Dictionary = t.get("physics_overrides", {})
	return absf(float(phys.get("mu_nap", 0.0))) > 1e-6


static func fnv1a_32(text: String) -> int:
	var h: int = 2166136261 # 0x811c9dc5
	var bytes: PackedByteArray = text.to_utf8_buffer()
	for i in range(bytes.size()):
		h = ((h ^ int(bytes[i])) * 16777619) & 0xFFFFFFFF
	return h


static func hash_seed(seed_str: String) -> int:
	var hi: int = fnv1a_32(seed_str + "|hi|v1")
	var lo: int = fnv1a_32(seed_str + "|lo|v1")
	# MixAvalanche on 32-bit halves without ever overflowing signed 64-bit int.
	hi = ((hi ^ (hi >> 16)) * 2246822519) & 0x7FFFFFFF
	lo = ((lo ^ (lo >> 15)) * 3266489917) & 0xFFFFFFFF
	var combined: int = (hi << 32) | lo
	if combined == 0:
		combined = 1337
	return combined


static func get_local_daily_id() -> String:
	var d: Dictionary = Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [
		int(d.get("year", 2026)),
		int(d.get("month", 1)),
		int(d.get("day", 1)),
	]


static func make_daily_seed(
	daily_id: String,
	table_id: String,
	frame_index: int,
	physics_revision: String = MatchPhysicsProfile.PHYSICS_REVISION
) -> String:
	var rev := physics_revision.strip_edges()
	if rev.is_empty():
		rev = MatchPhysicsProfile.PHYSICS_REVISION
	return "%s|%s|%s|%s|%d" % [
		daily_id,
		LAYOUT_GEN_VERSION,
		rev,
		table_id,
		maxi(1, frame_index),
	]


static func get_daily_spec(
	daily_id: String,
	physics_revision: String = MatchPhysicsProfile.PHYSICS_REVISION
) -> Dictionary:
	var rev := physics_revision.strip_edges()
	if rev.is_empty():
		rev = MatchPhysicsProfile.PHYSICS_REVISION
	var h_table: int = fnv1a_32("daily_table|%s|%s" % [daily_id, LAYOUT_GEN_VERSION])
	var h_balls: int = fnv1a_32("daily_balls|%s|%s" % [daily_id, LAYOUT_GEN_VERSION])
	var table_id: String = DAILY_TABLES[h_table % DAILY_TABLES.size()]
	var ball_count: int = DAILY_BALL_COUNTS[h_balls % DAILY_BALL_COUNTS.size()]
	var allowed_aim_modes: Array[String]
	if table_id == "vintage_nap" and ball_count >= 6:
		allowed_aim_modes = ["sight_line", "pro_none"]
	else:
		allowed_aim_modes = ["geometric_pro", "sight_line", "pro_none"]
	return {
		"daily_id": daily_id,
		"table_id": table_id,
		"ball_count": ball_count,
		"race_to": 3,
		"allowed_aim_modes": allowed_aim_modes,
		"physics_revision": rev,
		"layout_gen_version": LAYOUT_GEN_VERSION,
	}


static func generate_layout(
	ball_count: int,
	table_id: String,
	seed_str: String,
	geometry: Dictionary,
	bridge: SimBridge = null
) -> Dictionary:
	var n := clampi(ball_count, MIN_BALL_COUNT, MAX_BALL_COUNT)
	var tid := table_id if EquipmentCatalog.is_valid_table_id(table_id) else EquipmentCatalog.DEFAULT_TABLE_ID
	var g := _extract_geom(geometry)
	var r: float = g["r"]
	var half_l: float = g["half_l"]
	var half_w: float = g["half_w"]
	var pockets: Array = g["pockets"]

	var target_ids := get_target_ball_ids(n)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash_seed("%s|%s|%s|%d" % [LAYOUT_GEN_VERSION, seed_str, tid, n])

	var margin_x: float = half_l - (CUSHION_MIN_R + 0.35) * r
	var margin_y: float = half_w - (CUSHION_MIN_R + 0.35) * r
	var pair_min_sq: float = pow((PAIRWISE_MIN_R + 0.15) * r, 2.0)

	for _attempt in range(MAX_RANDOM_ATTEMPTS):
		var obj_map: Dictionary = {} # int id -> Vector2
		var placed_ok := true

		# Place 8-ball first in an open zone away from extreme rails to maximize pocket windows.
		var eight_ok := false
		for _er in range(MAX_BALL_PLACE_RETRIES):
			var ex := rng.randf_range(-margin_x * 0.88, margin_x * 0.88)
			var ey := rng.randf_range(-margin_y * 0.82, margin_y * 0.82)
			var ep := Vector2(ex, ey)
			if _is_clear_of_pockets(ep, pockets, r, POCKET_CLEAR_EXTRA_R + 0.10):
				obj_map[8] = ep
				eight_ok = true
				break
		if not eight_ok:
			continue

		# Place ordinary object balls with mild left/right stratification when N >= 4.
		var ordinary_count := n - 1
		for idx in range(ordinary_count):
			var bid := target_ids[idx]
			var ball_ok := false
			for _br in range(MAX_BALL_PLACE_RETRIES):
				var bx: float
				if n >= 4:
					if idx % 2 == 0:
						bx = rng.randf_range(-margin_x, margin_x * 0.15)
					else:
						bx = rng.randf_range(-margin_x * 0.15, margin_x)
				else:
					bx = rng.randf_range(-margin_x, margin_x)
				var by := rng.randf_range(-margin_y, margin_y)
				var bp := Vector2(bx, by)
				if not _is_clear_of_pockets(bp, pockets, r, POCKET_CLEAR_EXTRA_R + 0.10):
					continue
				var too_close := false
				for existing_pos in obj_map.values():
					if bp.distance_squared_to(existing_pos as Vector2) < pair_min_sq:
						too_close = true
						break
				if too_close:
					continue
				obj_map[bid] = bp
				ball_ok = true
				break
			if not ball_ok:
				placed_ok = false
				break

		if not placed_ok:
			continue

		# Quick Tier 3 spatial spread pre-check before heavier corridor checks.
		if n >= 4 and not _check_spatial_spread(obj_map, g["length"]):
			continue

		# Pick a Tier-1/Tier-2/Tier-3 compliant initial BIH cue ball position.
		var cue_pick := _find_best_initial_cue_pos(obj_map, target_ids, g, bridge)
		if not bool(cue_pick["found"]):
			continue

		var cue_pos: Vector2 = cue_pick["cue_pos"]
		var state := _build_state_dict(cue_pos, target_ids, obj_map, r)
		var ver := verify_layout(state, tid, geometry, bridge)
		if bool(ver["ok"]):
			return {
				"ok": true,
				"used_fallback": false,
				"ball_count": n,
				"table_id": tid,
				"seed_str": seed_str,
				"layout_gen_version": LAYOUT_GEN_VERSION,
				"state": state,
				"initial_cue_pos": cue_pos,
				"open_playable_ids": ver["open_playable_ids"],
				"eight_playable_pockets": int(ver["eight_playable_pockets"]),
				"verification": ver,
			}

	# Deterministic pre-verified fallback template (strictly respects mu_nap mirror rules).
	var mirror_y: bool = (rng.randi() % 2) == 1
	var mirror_x: bool = ((rng.randi() % 2) == 1) if not table_has_nap(tid) else false
	var fb_state := _build_fallback_template_state_internal(n, tid, mirror_x, mirror_y, geometry, bridge)
	var fb_ver := verify_layout(fb_state, tid, geometry, bridge)
	var fb_cue := _extract_cue_pos_2d(fb_state)

	return {
		"ok": bool(fb_ver["ok"]),
		"used_fallback": true,
		"ball_count": n,
		"table_id": tid,
		"seed_str": seed_str,
		"layout_gen_version": LAYOUT_GEN_VERSION,
		"state": fb_state,
		"initial_cue_pos": fb_cue,
		"open_playable_ids": fb_ver["open_playable_ids"],
		"eight_playable_pockets": int(fb_ver["eight_playable_pockets"]),
		"verification": fb_ver,
	}


static func get_fallback_template_state(
	ball_count: int,
	table_id: String,
	mirror_y: bool,
	geometry: Dictionary
) -> Dictionary:
	var n := clampi(ball_count, MIN_BALL_COUNT, MAX_BALL_COUNT)
	var tid := table_id if EquipmentCatalog.is_valid_table_id(table_id) else EquipmentCatalog.DEFAULT_TABLE_ID
	# Public helper always preserves X orientation (safe for all tables including vintage_nap).
	return _build_fallback_template_state_internal(n, tid, false, mirror_y, geometry, null)


static func verify_layout(
	state: Dictionary,
	table_id: String,
	geometry: Dictionary,
	bridge: SimBridge = null
) -> Dictionary:
	var g := _extract_geom(geometry)
	var r: float = g["r"]
	var half_l: float = g["half_l"]
	var half_w: float = g["half_w"]
	var length: float = g["length"]
	var pockets: Array = g["pockets"]

	var reasons: Array[String] = []
	var alive_map: Dictionary = {} # int id -> Vector2
	var obj_map: Dictionary = {}   # int id (>0) -> Vector2
	var seen_ids: Dictionary = {}
	var has_duplicate_id := false
	var has_cue := false
	var has_eight := false

	var balls: Array = state.get("balls", [])
	for b_var in balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		var bid := int(b.get("id", -1))
		if bid < 0:
			continue
		if seen_ids.has(bid):
			has_duplicate_id = true
		seen_ids[bid] = true
		if str(b.get("state", "stationary")) == "pocketed":
			continue
		var pos2 := _extract_ball_2d(b.get("pos", null))
		if not (is_finite(pos2.x) and is_finite(pos2.y)):
			reasons.append("non_finite_ball_%d" % bid)
			continue
		alive_map[bid] = pos2
		if bid == 0:
			has_cue = true
		else:
			obj_map[bid] = pos2
			if bid == 8:
				has_eight = true

	var n := obj_map.size()
	var tier1_ok := true
	if has_duplicate_id:
		tier1_ok = false
		reasons.append("duplicate_ball_id")
	if not has_cue:
		tier1_ok = false
		reasons.append("missing_cue_ball")
	if not has_eight:
		tier1_ok = false
		reasons.append("missing_eight_ball")
	if n < MIN_BALL_COUNT or n > MAX_BALL_COUNT:
		tier1_ok = false
		reasons.append("invalid_object_count_%d" % n)

	# Tier 1: bounds, SimBridge placement, cushion clearance >= 2.2R, pairwise >= 3.2R, pockets >= dr + 1.45R.
	var alive_ids: Array = alive_map.keys()
	var max_x_allowed := half_l - CUSHION_MIN_R * r + EPS
	var max_y_allowed := half_w - CUSHION_MIN_R * r + EPS
	var min_pair_dist := PAIRWISE_MIN_R * r - EPS

	for bid_var in alive_ids:
		var bid := int(bid_var)
		var p: Vector2 = alive_map[bid]
		if absf(p.x) > max_x_allowed or absf(p.y) > max_y_allowed:
			tier1_ok = false
			reasons.append("cushion_clearance_ball_%d" % bid)
		if not _is_clear_of_pockets(p, pockets, r, POCKET_CLEAR_EXTRA_R):
			tier1_ok = false
			reasons.append("pocket_hanging_ball_%d" % bid)
		if bridge != null and bridge.is_ready():
			if not bridge.is_valid_ball_placement(state, bid, p.x, p.y):
				tier1_ok = false
				reasons.append("bridge_placement_invalid_ball_%d" % bid)

	for i in range(alive_ids.size()):
		for j in range(i + 1, alive_ids.size()):
			var id_a := int(alive_ids[i])
			var id_b := int(alive_ids[j])
			var pa: Vector2 = alive_map[id_a]
			var pb: Vector2 = alive_map[id_b]
			if pa.distance_to(pb) < min_pair_dist:
				tier1_ok = false
				reasons.append("pairwise_too_close_%d_%d" % [id_a, id_b])

	# Tier 2: valid potting window + legal ghost position + BIH cue position per ball.
	var open_playable_ids: Array[int] = []
	var eight_open_pockets := 0
	var cue_has_direct_opening := false
	var cue_pos: Vector2 = alive_map.get(0, Vector2.ZERO)

	var obj_ids: Array = obj_map.keys()
	obj_ids.sort()
	for bid_var in obj_ids:
		var bid := int(bid_var)
		var b_pos: Vector2 = obj_map[bid]
		var valid_pockets_for_ball := 0
		var has_bih_shot := false

		for pk_var in pockets:
			var pk := pk_var as Dictionary
			var win := _evaluate_ball_pocket_window(bid, b_pos, pk, obj_map, g)
			if not bool(win["ok"]):
				continue
			valid_pockets_for_ball += 1

			if bid != 8:
				var ghost_pos: Vector2 = win["ghost_pos"]
				var dir_to_pocket: Vector2 = win["dir_to_pocket"]
				if not has_bih_shot:
					var bih_probe := _find_any_valid_bih_cue_for_window(
						bid, ghost_pos, dir_to_pocket, obj_map, g, false
					)
					if bool(bih_probe["found"]):
						has_bih_shot = true

				if has_cue and not cue_has_direct_opening:
					if _is_cue_shot_line_valid(cue_pos, bid, ghost_pos, dir_to_pocket, obj_map, g):
						cue_has_direct_opening = true

		if bid == 8:
			eight_open_pockets = valid_pockets_for_ball
		elif has_bih_shot:
			open_playable_ids.append(bid)

	open_playable_ids.sort()

	# Tier 3: opening quality, 8-ball openness, spatial distribution, and initial cue validity.
	var req_open := 1 if n == 2 else 2
	var open_count_ok := open_playable_ids.size() >= req_open
	var eight_ok := eight_open_pockets >= 1
	var spread_ok := true if n < 4 else _check_spatial_spread(obj_map, length)
	var cue_direct_ok := has_cue and cue_has_direct_opening

	var tier2_ok := open_count_ok and eight_ok
	var tier3_ok := open_count_ok and eight_ok and spread_ok and cue_direct_ok

	if not open_count_ok:
		reasons.append("insufficient_open_ordinary_%d_lt_%d" % [open_playable_ids.size(), req_open])
	if not eight_ok:
		reasons.append("eight_ball_no_open_pocket")
	if not spread_ok:
		reasons.append("spatial_spread_too_narrow")
	if not cue_direct_ok:
		reasons.append("initial_cue_no_direct_opening")

	return {
		"ok": tier1_ok and tier2_ok and tier3_ok,
		"tier1_ok": tier1_ok,
		"tier2_ok": tier2_ok,
		"tier3_ok": tier3_ok,
		"table_id": table_id,
		"ball_count": n,
		"open_playable_ids": open_playable_ids,
		"open_ordinary_count": open_playable_ids.size(),
		"eight_playable_pockets": eight_open_pockets,
		"spread_ok": spread_ok,
		"cue_direct_ok": cue_direct_ok,
		"reasons": reasons,
	}


static func _build_fallback_template_state_internal(
	ball_count: int,
	table_id: String,
	mirror_x: bool,
	mirror_y: bool,
	geometry: Dictionary,
	bridge: SimBridge
) -> Dictionary:
	var g := _extract_geom(geometry)
	var r: float = g["r"]
	var half_l: float = g["half_l"]
	var half_w: float = g["half_w"]
	var sx := -1.0 if (mirror_x and not table_has_nap(table_id)) else 1.0
	var sy := -1.0 if mirror_y else 1.0

	var target_ids := get_target_ball_ids(ball_count)
	var obj_map: Dictionary = {}

	var ordinary_count := ball_count - 1
	for i in range(ordinary_count):
		var bid := target_ids[i]
		var ratio: Vector2 = FALLBACK_ORDINARY_RATIOS[i]
		obj_map[bid] = Vector2(ratio.x * half_l * sx, ratio.y * half_w * sy)

	obj_map[8] = Vector2(
		FALLBACK_EIGHT_RATIO.x * half_l * sx,
		FALLBACK_EIGHT_RATIO.y * half_w * sy
	)

	var cue_pick := _find_best_initial_cue_pos(obj_map, target_ids, g, bridge)
	var cue_pos := Vector2(-0.18 * half_l * sx, -0.01 * half_w * sy)
	if bool(cue_pick["found"]):
		cue_pos = cue_pick["cue_pos"]

	return _build_state_dict(cue_pos, target_ids, obj_map, r)


static func _find_best_initial_cue_pos(
	obj_map: Dictionary,
	target_ids: Array[int],
	g: Dictionary,
	bridge: SimBridge
) -> Dictionary:
	var pockets: Array = g["pockets"]
	var r: float = g["r"]
	var best_found := false
	var best_score := -INF
	var best_pos := Vector2.ZERO

	for bid in target_ids:
		if bid == 8 or not obj_map.has(bid):
			continue
		var b_pos: Vector2 = obj_map[bid]
		for pk_var in pockets:
			var pk := pk_var as Dictionary
			var win := _evaluate_ball_pocket_window(bid, b_pos, pk, obj_map, g)
			if not bool(win["ok"]):
				continue
			var ghost_pos: Vector2 = win["ghost_pos"]
			var dir_to_pocket: Vector2 = win["dir_to_pocket"]
			var probe := _find_any_valid_bih_cue_for_window(
				bid, ghost_pos, dir_to_pocket, obj_map, g, true
			)
			if not bool(probe["found"]):
				continue
			var cand_pos: Vector2 = probe["cue_pos"]
			if bridge != null and bridge.is_ready():
				var tmp_state := _build_state_dict(cand_pos, target_ids, obj_map, r)
				if not bridge.is_valid_ball_placement(tmp_state, 0, cand_pos.x, cand_pos.y):
					continue
			var score: float = float(probe["score"])
			if score > best_score:
				best_score = score
				best_pos = cand_pos
				best_found = true

	return {
		"found": best_found,
		"cue_pos": best_pos,
		"score": best_score,
	}


static func _find_any_valid_bih_cue_for_window(
	target_id: int,
	ghost_pos: Vector2,
	dir_to_pocket: Vector2,
	obj_map: Dictionary,
	g: Dictionary,
	strict_tier1: bool
) -> Dictionary:
	var r: float = g["r"]
	var half_l: float = g["half_l"]
	var half_w: float = g["half_w"]
	var pockets: Array = g["pockets"]

	var cush_margin := (CUSHION_MIN_R + 0.05) * r if strict_tier1 else BIH_CUE_CUSHION_MIN_R * r
	var ball_margin := (PAIRWISE_MIN_R + 0.05) * r if strict_tier1 else BIH_CUE_BALL_MIN_R * r
	var pocket_extra := maxf(POCKET_CLEAR_EXTRA_R + 0.05, BIH_CUE_POCKET_EXTRA_R) if strict_tier1 else BIH_CUE_POCKET_EXTRA_R

	var angle_offsets: Array[float] = [0.0, 0.18, -0.18, 0.36, -0.36, 0.56, -0.56, 0.78, -0.78, 0.96, -0.96]
	var dists: Array[float] = [0.38, 0.52, 0.28, 0.68, 0.22, 0.88, 1.05]

	var back_dir := -dir_to_pocket
	var best_found := false
	var best_score := -INF
	var best_pos := Vector2.ZERO

	for ang in angle_offsets:
		var cand_dir := back_dir.rotated(ang)
		var cos_cut := (-cand_dir).dot(dir_to_pocket)
		if cos_cut < MIN_COS_CUT:
			continue
		for dist in dists:
			var cp := ghost_pos + cand_dir * dist
			if absf(cp.x) > half_l - cush_margin or absf(cp.y) > half_w - cush_margin:
				continue
			if not _is_clear_of_pockets(cp, pockets, r, pocket_extra):
				continue
			var ball_clear := true
			for ob_id_var in obj_map.keys():
				var ob_pos: Vector2 = obj_map[int(ob_id_var)]
				if cp.distance_to(ob_pos) < ball_margin:
					ball_clear = false
					break
			if not ball_clear:
				continue
			if not _is_cue_shot_line_valid(cp, target_id, ghost_pos, dir_to_pocket, obj_map, g):
				continue
			if not strict_tier1:
				return {"found": true, "cue_pos": cp, "score": cos_cut}
			# Prefer straight/gentle-cut, mid-distance, center-table cue placements.
			var dist_score := 1.0 - absf(dist - 0.42) * 0.75
			var score := cos_cut * 2.0 + dist_score
			if score > best_score:
				best_score = score
				best_pos = cp
				best_found = true

	return {
		"found": best_found,
		"cue_pos": best_pos,
		"score": best_score,
	}


static func _evaluate_ball_pocket_window(
	ball_id: int,
	b_pos: Vector2,
	pocket: Dictionary,
	obj_map: Dictionary,
	g: Dictionary
) -> Dictionary:
	var r: float = g["r"]
	var half_l: float = g["half_l"]
	var half_w: float = g["half_w"]
	var pockets: Array = g["pockets"]
	var jaws: Array = g["jaws"]

	var pc := _extract_vec2(pocket.get("center", null))
	var dr := float(pocket.get("drop_radius", 0.050))
	var kind := str(pocket.get("kind", "corner"))
	var pk_id := int(pocket.get("id", -1))

	var inward: Vector2
	var pocket_aim: Vector2
	var min_approach_cos: float

	if kind == "side":
		var sy := -1.0 if pc.y < 0.0 else 1.0
		inward = Vector2(0.0, -sy)
		# Aim centered just inside the side pocket mouth past the rail line.
		pocket_aim = Vector2(pc.x, sy * (half_w + 0.014))
		min_approach_cos = 0.56
	else:
		var sx := -1.0 if pc.x < 0.0 else 1.0
		var sy := -1.0 if pc.y < 0.0 else 1.0
		inward = Vector2(-sx, -sy).normalized()
		# Shift inward along corner throat centerline to avoid grazing 81mm jaws.
		pocket_aim = pc + inward * (dr * 0.45)
		min_approach_cos = 0.36

	var to_pk := pocket_aim - b_pos
	var dist := to_pk.length()
	if dist < 2.5 * r:
		return {"ok": false}
	var dir_to_pocket := to_pk / dist

	if dir_to_pocket.dot(-inward) < min_approach_cos:
		return {"ok": false}

	# Verify ball->pocket_aim corridor does not clip the target pocket's rounded jaws.
	for j_var in jaws:
		if not (j_var is Dictionary):
			continue
		var jaw := j_var as Dictionary
		if int(jaw.get("pocket_index", -2)) != pk_id:
			continue
		var jc := _extract_vec2(jaw.get("center", null))
		var jr := float(jaw.get("radius", 0.0))
		if jr <= 0.0:
			continue
		var d_jaw := _dist_point_to_segment(jc, b_pos, pocket_aim)
		if d_jaw < jr + 0.96 * r:
			return {"ok": false}

	# Verify ball->pocket_aim swept corridor (width 2.02*R) is clear of all other object balls.
	var block_dist := CORRIDOR_BLOCK_R * r
	for ob_id_var in obj_map.keys():
		var ob_id := int(ob_id_var)
		if ob_id == ball_id:
			continue
		var ob_pos: Vector2 = obj_map[ob_id]
		if _dist_point_to_segment(ob_pos, b_pos, pocket_aim) < block_dist:
			return {"ok": false}

	# Ghost ball contact center behind target ball along pot line.
	var ghost_pos := b_pos - dir_to_pocket * (2.0 * r)
	if absf(ghost_pos.x) > half_l - GHOST_CUSHION_MIN_R * r + EPS:
		return {"ok": false}
	if absf(ghost_pos.y) > half_w - GHOST_CUSHION_MIN_R * r + EPS:
		return {"ok": false}
	if not _is_clear_of_pockets(ghost_pos, pockets, r, GHOST_POCKET_EXTRA_R):
		return {"ok": false}

	var ghost_other_min := GHOST_OTHER_BALL_MIN_R * r
	for ob_id_var in obj_map.keys():
		var ob_id := int(ob_id_var)
		if ob_id == ball_id:
			continue
		var ob_pos: Vector2 = obj_map[ob_id]
		if ghost_pos.distance_to(ob_pos) < ghost_other_min:
			return {"ok": false}

	return {
		"ok": true,
		"pocket_id": pk_id,
		"pocket_aim": pocket_aim,
		"dir_to_pocket": dir_to_pocket,
		"ghost_pos": ghost_pos,
	}


static func _is_cue_shot_line_valid(
	cue_pos: Vector2,
	target_id: int,
	ghost_pos: Vector2,
	dir_to_pocket: Vector2,
	obj_map: Dictionary,
	g: Dictionary
) -> bool:
	var r: float = g["r"]
	var to_ghost := ghost_pos - cue_pos
	var dist := to_ghost.length()
	if dist < 1.5 * r:
		return false
	var cue_dir := to_ghost / dist
	var cos_cut := cue_dir.dot(dir_to_pocket)
	if cos_cut < MIN_COS_CUT:
		return false

	var block_dist := CORRIDOR_BLOCK_R * r
	for ob_id_var in obj_map.keys():
		var ob_id := int(ob_id_var)
		if ob_id == target_id:
			continue
		var ob_pos: Vector2 = obj_map[ob_id]
		if _dist_point_to_segment(ob_pos, cue_pos, ghost_pos) < block_dist:
			return false
	return true


static func _check_spatial_spread(obj_map: Dictionary, table_length: float) -> bool:
	if obj_map.size() < 4:
		return true
	var min_x := INF
	var max_x := -INF
	var has_left := false
	var has_right := false
	for pos_var in obj_map.values():
		var p := pos_var as Vector2
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
		if p.x < -0.05:
			has_left = true
		elif p.x > 0.05:
			has_right = true
	return (max_x - min_x) >= MIN_X_SPAN_RATIO * table_length and (has_left and has_right)


static func _is_clear_of_pockets(
	pos: Vector2,
	pockets: Array,
	r: float,
	extra_r: float
) -> bool:
	for pk_var in pockets:
		if not (pk_var is Dictionary):
			continue
		var pk := pk_var as Dictionary
		var pc := _extract_vec2(pk.get("center", null))
		var dr := float(pk.get("drop_radius", 0.054))
		if pos.distance_to(pc) < dr + extra_r * r - EPS:
			return false
	return true


static func _dist_point_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var ab_len_sq := ab.length_squared()
	if ab_len_sq <= 1e-12:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / ab_len_sq, 0.0, 1.0)
	var proj := a + ab * t
	return p.distance_to(proj)


static func _build_state_dict(
	cue_pos: Vector2,
	target_ids: Array[int],
	obj_map: Dictionary,
	r: float
) -> Dictionary:
	var balls: Array[Dictionary] = []
	balls.append(_make_ball_dict(0, cue_pos.x, cue_pos.y, r))
	for bid in target_ids:
		var bp: Vector2 = obj_map[bid]
		balls.append(_make_ball_dict(bid, bp.x, bp.y, r))
	return {"balls": balls}


static func _make_ball_dict(bid: int, x: float, y: float, r: float) -> Dictionary:
	return {
		"id": bid,
		"pos": [x, r, y],
		"vel": [0.0, 0.0, 0.0],
		"omega": [0.0, 0.0, 0.0],
		"quat": [0.0, 0.0, 0.0, 1.0],
		"state": "stationary",
	}


static func _extract_geom(geometry: Dictionary) -> Dictionary:
	var length := float(geometry.get("length", 2.54))
	var width := float(geometry.get("width", 1.27))
	var r := float(geometry.get("ball_radius", 0.028575))
	if not is_finite(length) or length <= 0.1:
		length = 2.54
	if not is_finite(width) or width <= 0.1:
		width = 1.27
	if not is_finite(r) or r <= 1e-4:
		r = 0.028575
	var half_l := length * 0.5
	var half_w := width * 0.5

	var pockets: Array = []
	var raw_pockets: Variant = geometry.get("pockets", [])
	if raw_pockets is Array and not (raw_pockets as Array).is_empty():
		pockets = raw_pockets as Array
	else:
		pockets = [
			{"id": 0, "kind": "corner", "center": [-half_l - 0.03, -half_w - 0.03], "drop_radius": 0.054},
			{"id": 1, "kind": "side", "center": [0.0, -half_w - 0.082], "drop_radius": 0.048},
			{"id": 2, "kind": "corner", "center": [half_l + 0.03, -half_w - 0.03], "drop_radius": 0.054},
			{"id": 3, "kind": "corner", "center": [-half_l - 0.03, half_w + 0.03], "drop_radius": 0.054},
			{"id": 4, "kind": "side", "center": [0.0, half_w + 0.082], "drop_radius": 0.048},
			{"id": 5, "kind": "corner", "center": [half_l + 0.03, half_w + 0.03], "drop_radius": 0.054},
		]

	var jaws: Array = []
	var raw_jaws: Variant = geometry.get("jaws", [])
	if raw_jaws is Array:
		jaws = raw_jaws as Array

	return {
		"length": length,
		"width": width,
		"half_l": half_l,
		"half_w": half_w,
		"r": r,
		"pockets": pockets,
		"jaws": jaws,
	}


static func _extract_cue_pos_2d(state: Dictionary) -> Vector2:
	var balls: Array = state.get("balls", [])
	for b_var in balls:
		if b_var is Dictionary and int((b_var as Dictionary).get("id", -1)) == 0:
			return _extract_ball_2d((b_var as Dictionary).get("pos", null))
	return Vector2.ZERO


static func _extract_ball_2d(raw: Variant) -> Vector2:
	if raw is Vector3:
		var v := raw as Vector3
		return Vector2(v.x, v.z)
	if raw is Vector2:
		return raw as Vector2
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
