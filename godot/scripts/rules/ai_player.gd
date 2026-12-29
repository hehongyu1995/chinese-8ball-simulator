class_name AiPlayer
extends RefCounted

## Three-difficulty physics-backed Chinese 8-Ball AI decision engine.
## Supports incremental per-frame evaluation via native C++20 SimBridge,
## smart ball-in-hand placement, break/direct/bank/combo/safety tactics,
## position-play lookahead, and human-like execution noise injection.

const DIFFICULTY_PROFILES: Dictionary = {
	"easy": {
		"yaw_sigma_deg": 0.18,
		"speed_rel_sigma": 0.075,
		"tip_sigma": 0.016,
		"lookahead": 0,
		"allow_bank": false,
		"allow_combo": false,
		"allow_safety": false,
		"max_candidates": 24,
		"min_think_sec": 0.55,
		"bih_pos_jitter": 0.025,
	},
	"medium": {
		"yaw_sigma_deg": 0.10,
		"speed_rel_sigma": 0.045,
		"tip_sigma": 0.010,
		"lookahead": 1,
		"allow_bank": true,
		"allow_combo": true,
		"allow_safety": false,
		"max_candidates": 34,
		"min_think_sec": 0.90,
		"bih_pos_jitter": 0.02,
	},
	"hard": {
		"yaw_sigma_deg": 0.045,
		"speed_rel_sigma": 0.022,
		"tip_sigma": 0.006,
		"lookahead": 2,
		"allow_bank": true,
		"allow_combo": true,
		"allow_safety": true,
		"max_candidates": 56,
		"min_think_sec": 1.05,
		"bih_pos_jitter": 0.0,
	},
}

const POCKET_NAMES: Array[String] = [
	"左上底袋",
	"上中袋",
	"右上底袋",
	"左下底袋",
	"下中袋",
	"右下底袋",
]

const DEFAULT_STYLE_PROFILE: Dictionary = {
	"aggression": 1.0,
	"safety_bias": 1.0,
	"bank_bonus": 1.0,
	"position_weight": 1.0,
}

var _rng := RandomNumberGenerator.new()

# Incremental thinking session state.
var _thinking: bool = false
var _bridge: SimBridge = null
var _eval_state: Dictionary = {}
var _snapshot: Dictionary = {}
var _difficulty: String = "medium"
var _profile: Dictionary = {}
var _style_profile: Dictionary = {}

var _geom: Dictionary = {}
var _physics_cfg: Dictionary = {}
var _ball_r: float = 0.028575
var _ball_mass: float = 0.17
var _hx: float = 1.270
var _hz: float = 0.635
var _corner_opening: float = 0.085
var _pockets: Array[Dictionary] = []
var _think_physics_revision_seq: int = 0
var _invalidated_by_revision: bool = false

var _my_side: int = MatchMode.Side.AI
var _my_group: int = MatchMode.Group.OPEN
var _opp_group: int = MatchMode.Group.OPEN
var _table_open: bool = true
var _is_break: bool = false
var _is_on_eight: bool = false
var _my_target_ids: Array[int] = []
var _opp_target_ids: Array[int] = []

var _used_ball_in_hand: bool = false
var _ball_in_hand_pos: Vector3 = Vector3.ZERO

var _candidates: Array[Dictionary] = []
var _top_evaluated: Array[Dictionary] = []
var _refine_enqueued: bool = false
var _cursor: int = 0
var _evaluated_count: int = 0
var _best_score: float = -INF
var _best_candidate: Dictionary = {}
var _result: Dictionary = {}


func _init() -> void:
	_rng.randomize()


func set_seed(seed_val: int) -> void:
	_rng.seed = seed_val


func is_thinking() -> bool:
	return _thinking


func get_progress() -> float:
	if not _thinking:
		return 1.0 if not _result.is_empty() else 0.0
	if _candidates.is_empty():
		return 1.0
	return clampf(float(_cursor) / float(_candidates.size()), 0.0, 1.0)


func get_result() -> Dictionary:
	return _result.duplicate(true)


func get_think_physics_revision_seq() -> int:
	return _think_physics_revision_seq


func has_physics_revision_changed() -> bool:
	if _bridge == null:
		return false
	return _get_bridge_physics_revision_seq() != _think_physics_revision_seq


func begin_think(
	bridge: SimBridge,
	state: Dictionary,
	match_snapshot: Dictionary,
	difficulty: String,
	style_profile: Dictionary = {}
) -> void:
	_bridge = bridge
	_snapshot = match_snapshot.duplicate(true)
	_difficulty = difficulty if DIFFICULTY_PROFILES.has(difficulty) else "medium"
	_profile = (DIFFICULTY_PROFILES[_difficulty] as Dictionary).duplicate(true)
	_style_profile = _normalize_style_profile(style_profile)

	_eval_state = state.duplicate(true)
	_candidates.clear()
	_top_evaluated.clear()
	_refine_enqueued = false
	_invalidated_by_revision = false
	_cursor = 0
	_evaluated_count = 0
	_best_score = -INF
	_best_candidate = {}
	_result = {}
	_used_ball_in_hand = false
	_ball_in_hand_pos = Vector3.ZERO

	_load_physics_config()
	_load_geometry()
	_parse_match_context()

	if bool(_snapshot.get("ball_in_hand_required", false)) and not _is_break:
		_choose_ball_in_hand()

	_generate_candidates()
	_thinking = true
	if _candidates.is_empty():
		_finalize_result()


func step_think(max_sims: int = 4) -> bool:
	if not _thinking:
		return true

	# Invalidate and restart cleanly if table/equipment physics changed mid-search.
	if _bridge != null and _get_bridge_physics_revision_seq() != _think_physics_revision_seq:
		_invalidated_by_revision = true
		_candidates.clear()
		_top_evaluated.clear()
		_refine_enqueued = false
		_cursor = 0
		_evaluated_count = 0
		_best_score = -INF
		_best_candidate = {}
		_load_physics_config()
		_load_geometry()
		_generate_candidates()
		if _candidates.is_empty():
			_finalize_result()
			return true
		return false

	var budget := maxi(1, max_sims)
	var done_this_step := 0
	while _cursor < _candidates.size() and done_this_step < budget:
		var cand: Dictionary = _candidates[_cursor]
		_cursor += 1
		done_this_step += 1
		_evaluate_candidate(cand)

	if _cursor >= _candidates.size():
		if not _refine_enqueued:
			_refine_enqueued = true
			_enqueue_top_refinements()
			if _cursor < _candidates.size():
				return false
		_finalize_result()
		return true
	return false


func solve_immediately(
	bridge: SimBridge,
	state: Dictionary,
	match_snapshot: Dictionary,
	difficulty: String,
	style_profile: Dictionary = {}
) -> Dictionary:
	begin_think(bridge, state, match_snapshot, difficulty, style_profile)
	while _thinking:
		step_think(16)
	return get_result()


static func _normalize_style_profile(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in DEFAULT_STYLE_PROFILE.keys():
		var def_val := float(DEFAULT_STYLE_PROFILE[k])
		out[k] = clampf(float(raw.get(k, def_val)), 0.1, 2.5)
	return out


# ---------------------------------------------------------------------------
# Geometry & match context setup
# ---------------------------------------------------------------------------

func _get_bridge_physics_revision_seq() -> int:
	if _bridge == null:
		return 0
	if _bridge.has_method("get_physics_revision_seq"):
		return int(_bridge.call("get_physics_revision_seq"))
	var prop_val: Variant = _bridge.get("physics_revision_seq")
	if typeof(prop_val) == TYPE_INT or typeof(prop_val) == TYPE_FLOAT:
		return int(prop_val)
	return 0


func _load_physics_config() -> void:
	_physics_cfg = {
		"k_squirt": 0.065,
		"max_tip_offset": 0.80,
		"mu_r": 0.015,
		"mu_nap": 0.0,
		"e_tip": 0.72,
		"cue_mass": 0.54,
	}
	_think_physics_revision_seq = _get_bridge_physics_revision_seq()
	if _bridge == null:
		return
	var raw_cfg: Dictionary = {}
	if _bridge.has_method("get_active_physics_config"):
		var active_var: Variant = _bridge.call("get_active_physics_config")
		if active_var is Dictionary and not (active_var as Dictionary).is_empty():
			raw_cfg = active_var as Dictionary
	if raw_cfg.is_empty():
		raw_cfg = _bridge.get_default_config()
	for k in raw_cfg.keys():
		_physics_cfg[k] = raw_cfg[k]


func _load_geometry() -> void:
	_pockets.clear()
	if _bridge != null:
		_geom = _bridge.get_table_geometry().duplicate(true)
		_ball_r = _bridge.get_ball_radius()
	else:
		_geom = {}
		_ball_r = 0.028575

	_hx = float(_geom.get("length", 2.540)) * 0.5
	_hz = float(_geom.get("width", 1.270)) * 0.5
	_ball_mass = float(_geom.get("ball_mass", 0.17))

	var raw_pockets: Array = _geom.get("pockets", [])
	if raw_pockets.is_empty():
		var defaults := [
			{"id": 0, "kind": "corner", "center": [-_hx - 0.030, -_hz - 0.030], "opening": 0.085},
			{"id": 1, "kind": "side", "center": [0.0, -_hz - 0.082], "opening": 0.087},
			{"id": 2, "kind": "corner", "center": [_hx + 0.030, -_hz - 0.030], "opening": 0.085},
			{"id": 3, "kind": "corner", "center": [-_hx - 0.030, _hz + 0.030], "opening": 0.085},
			{"id": 4, "kind": "side", "center": [0.0, _hz + 0.082], "opening": 0.087},
			{"id": 5, "kind": "corner", "center": [_hx + 0.030, _hz + 0.030], "opening": 0.085},
		]
		for p in defaults:
			_pockets.append(p)
	else:
		for p_var in raw_pockets:
			if p_var is Dictionary:
				_pockets.append((p_var as Dictionary).duplicate(true))

	_corner_opening = float(_geom.get("corner_opening", 0.085))
	if not _geom.has("corner_opening"):
		for p in _pockets:
			if str(p.get("kind", "")) == "corner" and p.has("opening"):
				_corner_opening = float(p["opening"])
				break


func _parse_match_context() -> void:
	_my_side = int(_snapshot.get("current_turn", MatchMode.Side.AI))
	_table_open = bool(_snapshot.get("table_open", true))
	_is_break = bool(_snapshot.get("is_break_shot", false))
	var p_grp := int(_snapshot.get("player_group", MatchMode.Group.OPEN))
	var a_grp := int(_snapshot.get("ai_group", MatchMode.Group.OPEN))
	if _my_side == MatchMode.Side.PLAYER:
		_my_group = p_grp
		_opp_group = a_grp
	else:
		_my_group = a_grp
		_opp_group = p_grp

	_my_target_ids = _extract_targets_from_state(_eval_state, _table_open, _my_group)
	_opp_target_ids = _extract_targets_from_state(_eval_state, _table_open, _opp_group)
	_is_on_eight = (not _table_open) and (_my_target_ids.size() == 1 and _my_target_ids[0] == 8)


func _extract_targets_from_state(state: Dictionary, open_table: bool, grp: int) -> Array[int]:
	var ids: Array[int] = []
	var has_eight := false
	var balls: Array = state.get("balls", [])
	for b_var in balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		if bid <= 0:
			continue
		if bid == 8:
			has_eight = true
			continue
		if open_table or grp == MatchMode.Group.OPEN:
			ids.append(bid)
		elif grp == MatchMode.Group.SOLIDS and MatchMode.is_solid(bid):
			ids.append(bid)
		elif grp == MatchMode.Group.STRIPES and MatchMode.is_stripe(bid):
			ids.append(bid)
	ids.sort()
	if ids.is_empty() and not open_table and grp != MatchMode.Group.OPEN and has_eight:
		ids.append(8)
	return ids


# ---------------------------------------------------------------------------
# Ball-in-hand smart placement
# ---------------------------------------------------------------------------

func _choose_ball_in_hand() -> void:
	if _bridge == null:
		return

	var active_balls := _get_active_ball_map(_eval_state)
	var jitter := float(_profile.get("bih_pos_jitter", 0.0))
	var best_pos := Vector2(-0.635, 0.0)
	var best_bih_score := -INF
	var found_any := false

	var standoffs := [0.32, 0.52, 0.24]
	for tid in _my_target_ids:
		if not active_balls.has(tid):
			continue
		var obj_pos: Vector2 = active_balls[tid]
		for p in _pockets:
			var pidx := int(p.get("id", 0))
			var p_aim := _get_pocket_aim_point(p)
			var to_p := p_aim - obj_pos
			var dist_op := to_p.length()
			if dist_op < 0.05:
				continue
			var dir_op := to_p / dist_op
			if str(p.get("kind", "")) == "side" and absf(dir_op.y) < 0.30:
				continue
			var obj_blockers := _count_segment_blockers(obj_pos, p_aim, active_balls, 0, tid)
			if obj_blockers > 0:
				continue

			for standoff_var in standoffs:
				var standoff := float(standoff_var)
				var raw_pos := obj_pos - dir_op * standoff
				var perp := Vector2(-dir_op.y, dir_op.x)
				var try_pos := raw_pos
				if jitter > 0.0:
					try_pos = raw_pos + perp * _rng.randf_range(-jitter, jitter) + dir_op * _rng.randf_range(-jitter * 0.5, jitter * 0.5)

				var chosen := try_pos
				if not _bridge.is_valid_ball_placement(_eval_state, 0, chosen.x, chosen.y):
					chosen = raw_pos
					if not _bridge.is_valid_ball_placement(_eval_state, 0, chosen.x, chosen.y):
						continue

				var ghost := obj_pos - dir_op * (2.0 * _ball_r)
				var cue_blockers := _count_segment_blockers(chosen, ghost, active_balls, 0, tid)
				if cue_blockers > 0:
					continue

				# Prefer comfortable medium standoff, shorter object-to-pocket run, away from cushions.
				var margin_x := _hx - absf(chosen.x)
				var margin_z := _hz - absf(chosen.y)
				var rail_clearance := minf(margin_x, margin_z)
				var score := 100.0 - dist_op * 42.0 - absf(standoff - 0.36) * 28.0 + minf(rail_clearance, 0.22) * 80.0
				if str(p.get("kind", "")) == "corner":
					score += 10.0
				if score > best_bih_score:
					best_bih_score = score
					best_pos = chosen
					found_any = true

	# Fallback scan near head spot & table grid if all direct pocket lines are obstructed.
	if not found_any:
		var head_arr: Array = _geom.get("head_spot", [-0.635, _ball_r, 0.0])
		var hx0 := float(head_arr[0]) if head_arr.size() >= 3 else -0.635
		var hz0 := float(head_arr[2]) if head_arr.size() >= 3 else 0.0
		var scan_x := [hx0, hx0 - 0.16, hx0 + 0.16, 0.0, -0.35, 0.35, -0.90, 0.75]
		var scan_z := [hz0, 0.0, 0.18, -0.18, 0.34, -0.34, 0.48, -0.48]
		for sx in scan_x:
			for sz in scan_z:
				if _bridge.is_valid_ball_placement(_eval_state, 0, float(sx), float(sz)):
					var pt := Vector2(float(sx), float(sz))
					var line_bonus := 0.0
					for tid in _my_target_ids:
						if active_balls.has(tid) and _count_segment_blockers(pt, active_balls[tid], active_balls, 0, tid) == 0:
							line_bonus = 50.0
							break
					var sc := line_bonus - pt.distance_to(Vector2(hx0, hz0)) * 5.0
					if sc > best_bih_score:
						best_bih_score = sc
						best_pos = pt
						found_any = true

	if found_any:
		_set_cue_ball_pos(_eval_state, best_pos.x, best_pos.y)
		_used_ball_in_hand = true
		_ball_in_hand_pos = Vector3(best_pos.x, _ball_r, best_pos.y)


# ---------------------------------------------------------------------------
# Candidate generation
# ---------------------------------------------------------------------------

func _generate_candidates() -> void:
	var active_balls := _get_active_ball_map(_eval_state)
	if not active_balls.has(0):
		return
	var cue_pos: Vector2 = active_balls[0]

	if _is_break:
		_generate_break_candidates(cue_pos, active_balls)
		return

	var max_cands := int(_profile.get("max_candidates", 32))
	var allow_bank := bool(_profile.get("allow_bank", false))
	var allow_combo := bool(_profile.get("allow_combo", false))
	var allow_safety := bool(_profile.get("allow_safety", false))

	var direct_cands := _build_direct_candidates(cue_pos, active_balls)
	var bank_cands: Array[Dictionary] = []
	if allow_bank:
		bank_cands = _build_bank_candidates(cue_pos, active_balls)
	var combo_cands: Array[Dictionary] = []
	if allow_combo:
		combo_cands = _build_combo_candidates(cue_pos, active_balls)
	var safety_cands := _build_safety_and_escape_candidates(cue_pos, active_balls, allow_safety)

	# Reserve budget so safety/escape and bank/combo candidates are never starved out.
	var reserve_safety := mini(safety_cands.size(), 8 if allow_safety else 4)
	var reserve_bank := mini(bank_cands.size(), 4 if allow_bank else 0)
	var reserve_combo := mini(combo_cands.size(), 3 if allow_combo else 0)
	var direct_budget := maxi(4, max_cands - reserve_safety - reserve_bank - reserve_combo)

	for i in range(mini(direct_cands.size(), direct_budget)):
		_candidates.append(direct_cands[i])
	for i in range(reserve_bank):
		_candidates.append(bank_cands[i])
	for i in range(reserve_combo):
		_candidates.append(combo_cands[i])
	for i in range(reserve_safety):
		_candidates.append(safety_cands[i])

	# Fill any unused budget with remaining direct or safety candidates.
	var next_d := mini(direct_cands.size(), direct_budget)
	while _candidates.size() < max_cands and next_d < direct_cands.size():
		_candidates.append(direct_cands[next_d])
		next_d += 1
	var next_s := reserve_safety
	while _candidates.size() < max_cands and next_s < safety_cands.size():
		_candidates.append(safety_cands[next_s])
		next_s += 1


func _generate_break_candidates(cue_pos: Vector2, active_balls: Dictionary) -> void:
	var foot_arr: Array = _geom.get("foot_spot", [0.635, _ball_r, 0.0])
	var foot_pos := Vector2(float(foot_arr[0]), float(foot_arr[2])) if foot_arr.size() >= 3 else Vector2(0.635, 0.0)

	# Locate apex ball closest to foot spot.
	var apex_id := -1
	var apex_pos := foot_pos
	var best_d := INF
	for bid_var in active_balls.keys():
		var bid := int(bid_var)
		if bid <= 0:
			continue
		var p: Vector2 = active_balls[bid]
		var d := p.distance_to(foot_pos)
		if d < best_d:
			best_d = d
			apex_id = bid
			apex_pos = p

	var base_yaw := atan2(apex_pos.y - cue_pos.y, apex_pos.x - cue_pos.x)
	var speeds: Array[float] = [8.2, 8.6]
	if _difficulty == "easy":
		speeds = [7.9, 8.3]
	elif _difficulty == "hard":
		speeds = [8.8, 9.2]

	var yaw_offsets := [0.0, 0.012, -0.012, 0.022]
	var tips := [Vector2(0.0, -0.15), Vector2(0.0, 0.0)]
	var max_cands := mini(int(_profile.get("max_candidates", 12)), 10)

	for spd in speeds:
		for dyaw in yaw_offsets:
			for tip in tips:
				if _candidates.size() >= max_cands:
					return
				_candidates.append({
					"shot": _make_shot_dict(wrapf(base_yaw + float(dyaw), -PI, PI), spd, tip.x, tip.y, 3.0),
					"target_ball_id": apex_id,
					"target_pocket_index": -1,
					"shot_kind": "break",
					"cut_angle": 0.0,
					"geo_score": 100.0,
				})


func _build_direct_candidates(cue_pos: Vector2, active_balls: Dictionary) -> Array[Dictionary]:
	var opps: Array[Dictionary] = []
	var max_cut := deg_to_rad(76.0)

	for tid in _my_target_ids:
		if not active_balls.has(tid):
			continue
		var obj_pos: Vector2 = active_balls[tid]
		for p in _pockets:
			var pidx := int(p.get("id", 0))
			var p_aim := _get_pocket_aim_point(p)
			var to_p := p_aim - obj_pos
			var dist_op := to_p.length()
			if dist_op < 0.03:
				continue
			var dir_op := to_p / dist_op
			if str(p.get("kind", "")) == "side" and absf(dir_op.y) < 0.24:
				continue

			var ghost := obj_pos - dir_op * (2.0 * _ball_r)
			if absf(ghost.x) > _hx - _ball_r * 0.45 or absf(ghost.y) > _hz - _ball_r * 0.45:
				continue

			var to_g := ghost - cue_pos
			var dist_cg := to_g.length()
			if dist_cg < 0.015:
				continue
			var dir_cg := to_g / dist_cg
			var aim_yaw := atan2(dir_cg.y, dir_cg.x)
			var pot_yaw := atan2(dir_op.y, dir_op.x)
			var cut_rad := absf(_angle_diff(aim_yaw, pot_yaw))
			if cut_rad > max_cut:
				continue

			var b_cg := _count_segment_blockers(cue_pos, ghost, active_balls, 0, tid)
			var b_op := _count_segment_blockers(obj_pos, p_aim, active_balls, 0, tid)
			if b_cg + b_op >= 2:
				continue

			var geo_score := 200.0 - cut_rad * 115.0 - dist_cg * 28.0 - dist_op * 36.0 - float(b_cg) * 95.0 - float(b_op) * 110.0
			if str(p.get("kind", "")) == "side":
				geo_score -= (1.0 - absf(dir_op.y)) * 35.0
			opps.append({
				"tid": tid,
				"pidx": pidx,
				"aim_yaw": aim_yaw,
				"cut_rad": cut_rad,
				"dist_cg": dist_cg,
				"dist_op": dist_op,
				"geo_score": geo_score,
			})

	opps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["geo_score"]) > float(b["geo_score"])
	)

	var out: Array[Dictionary] = []
	var top_limit := 12 if _difficulty == "easy" else (12 if _difficulty == "medium" else 14)
	for idx in range(mini(opps.size(), top_limit)):
		var opp := opps[idx]
		var tid := int(opp["tid"])
		var pidx := int(opp["pidx"])
		var aim_yaw := float(opp["aim_yaw"])
		var cut_rad := float(opp["cut_rad"])
		var dist_cg := float(opp["dist_cg"])
		var dist_op := float(opp["dist_op"])
		var base_spd := _scale_speed_for_cloth(
			clampf(1.30 + dist_cg * 0.85 + dist_op * 1.15 + cut_rad * 0.85, 1.55, 5.2),
			aim_yaw,
			_physics_cfg,
			_ball_mass
		)

		var variants: Array[Dictionary] = []
		if _difficulty == "easy":
			variants.append({"spd": base_spd, "tx": 0.0, "ty": 0.0})
			if idx < 6:
				variants.append({"spd": clampf(base_spd * 0.85, 1.2, 4.8), "tx": 0.0, "ty": 0.0})
		elif _difficulty == "medium":
			variants.append({"spd": base_spd, "tx": 0.0, "ty": 0.0})
			if idx < 6:
				variants.append({"spd": clampf(base_spd * 1.12, 1.4, 6.2), "tx": 0.0, "ty": 0.42})
				variants.append({"spd": clampf(base_spd * 1.15, 1.4, 6.2), "tx": 0.0, "ty": -0.40})
		else:
			# Hard: rich speed + follow/draw/side-spin position variants.
			variants.append({"spd": base_spd, "tx": 0.0, "ty": 0.0})
			if idx < 7:
				variants.append({"spd": clampf(base_spd * 0.84, 1.1, 5.2), "tx": 0.0, "ty": 0.0})
				variants.append({"spd": clampf(base_spd * 1.14, 1.4, 6.4), "tx": 0.0, "ty": 0.52})
				variants.append({"spd": clampf(base_spd * 1.18, 1.5, 6.5), "tx": 0.0, "ty": -0.50})
			if idx < 4:
				variants.append({"spd": clampf(base_spd * 1.06, 1.35, 6.0), "tx": 0.30, "ty": 0.12})
				variants.append({"spd": clampf(base_spd * 1.06, 1.35, 6.0), "tx": -0.30, "ty": 0.12})

		for v in variants:
			var tx := float(v["tx"])
			var ty := float(v["ty"])
			# Physics-coherent squirt compensation matching core/src/cue_impact.cpp.
			var squirt := _estimate_squirt_rad(tx, ty, _physics_cfg)
			var comp_yaw := wrapf(aim_yaw - squirt, -PI, PI)
			out.append({
				"shot": _make_shot_dict(comp_yaw, float(v["spd"]), tx, ty, 3.0),
				"target_ball_id": tid,
				"target_pocket_index": pidx,
				"shot_kind": "direct",
				"cut_angle": cut_rad,
				"geo_score": float(opp["geo_score"]),
			})
	return out


func _build_bank_candidates(cue_pos: Vector2, active_balls: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var max_cut := deg_to_rad(62.0)

	# 4 cushion reflection planes (center-of-ball bounce line).
	var rails := [
		{"axis": "z", "val": -_hz + _ball_r},
		{"axis": "z", "val": _hz - _ball_r},
		{"axis": "x", "val": -_hx + _ball_r},
		{"axis": "x", "val": _hx - _ball_r},
	]

	for tid in _my_target_ids:
		if not active_balls.has(tid):
			continue
		var obj_pos: Vector2 = active_balls[tid]
		for p in _pockets:
			var pidx := int(p.get("id", 0))
			var p_aim := _get_pocket_aim_point(p)
			for rail in rails:
				var axis := str(rail["axis"])
				var wall := float(rail["val"])
				var mirrored := Vector2.ZERO
				# Calibrated against C++20 rolling-ball cushion restitution + friction (~1.06).
				const BANK_RESTITUTION_FACTOR := 1.06
				if axis == "z":
					# Only mirror pockets on the opposite side of the rail.
					if signf(p_aim.y) == signf(wall):
						continue
					mirrored = Vector2(p_aim.x, wall + (wall - p_aim.y) * BANK_RESTITUTION_FACTOR)
				else:
					if signf(p_aim.x) == signf(wall):
						continue
					mirrored = Vector2(wall + (wall - p_aim.x) * BANK_RESTITUTION_FACTOR, p_aim.y)

				var to_m := mirrored - obj_pos
				var dist_m := to_m.length()
				if dist_m < 0.25 or dist_m > 3.2:
					continue
				var dir_m := to_m / dist_m

				# Compute bounce point on the cushion and ensure it misses pocket openings.
				var t_hit := ((wall - obj_pos.y) / dir_m.y) if axis == "z" else ((wall - obj_pos.x) / dir_m.x)
				if t_hit <= 0.04 or t_hit >= dist_m - 0.04:
					continue
				var bounce_pt := obj_pos + dir_m * t_hit
				if axis == "z":
					if absf(bounce_pt.x) > _hx - 0.12 or absf(bounce_pt.x) < 0.10:
						continue
				else:
					if absf(bounce_pt.y) > _hz - 0.12:
						continue

				var ghost := obj_pos - dir_m * (2.0 * _ball_r)
				if absf(ghost.x) > _hx - _ball_r * 0.5 or absf(ghost.y) > _hz - _ball_r * 0.5:
					continue
				var to_g := ghost - cue_pos
				var dist_cg := to_g.length()
				if dist_cg < 0.04:
					continue
				var dir_cg := to_g / dist_cg
				var aim_yaw := atan2(dir_cg.y, dir_cg.x)
				var cut_rad := absf(_angle_diff(aim_yaw, atan2(dir_m.y, dir_m.x)))
				if cut_rad > max_cut:
					continue
				if _count_segment_blockers(cue_pos, ghost, active_balls, 0, tid) > 0:
					continue
				if _count_segment_blockers(obj_pos, bounce_pt, active_balls, 0, tid) > 0:
					continue

				var spd := _scale_speed_for_cloth(
					clampf(2.4 + dist_m * 0.65 + dist_cg * 0.55, 2.6, 4.6),
					aim_yaw,
					_physics_cfg,
					_ball_mass
				)
				var geo_score := 110.0 - cut_rad * 95.0 - dist_m * 24.0 - dist_cg * 20.0
				out.append({
					"shot": _make_shot_dict(aim_yaw, spd, 0.0, 0.0, 3.0),
					"target_ball_id": tid,
					"target_pocket_index": pidx,
					"shot_kind": "bank",
					"cut_angle": cut_rad,
					"geo_score": geo_score,
				})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["geo_score"]) > float(b["geo_score"])
	)
	return out


func _build_combo_candidates(cue_pos: Vector2, active_balls: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _is_on_eight or _my_target_ids.size() < 2:
		return out

	var max_cut_a := deg_to_rad(56.0)
	var max_cut_b := deg_to_rad(48.0)

	for id_a in _my_target_ids:
		if id_a == 8 or not active_balls.has(id_a):
			continue
		var pos_a: Vector2 = active_balls[id_a]
		for id_b in _my_target_ids:
			if id_b == id_a or id_b == 8 or not active_balls.has(id_b):
				continue
			var pos_b: Vector2 = active_balls[id_b]
			if pos_a.distance_to(pos_b) > 1.35:
				continue

			for p in _pockets:
				var pidx := int(p.get("id", 0))
				var p_aim := _get_pocket_aim_point(p)
				var to_p := p_aim - pos_b
				var dist_bp := to_p.length()
				if dist_bp < 0.04 or dist_bp > 1.6:
					continue
				var dir_bp := to_p / dist_bp
				var ghost_b := pos_b - dir_bp * (2.0 * _ball_r)
				var to_gb := ghost_b - pos_a
				var dist_ab := to_gb.length()
				if dist_ab < 0.015:
					continue
				var dir_ab := to_gb / dist_ab
				var cut_b := absf(_angle_diff(atan2(dir_ab.y, dir_ab.x), atan2(dir_bp.y, dir_bp.x)))
				if cut_b > max_cut_b:
					continue

				var ghost_a := pos_a - dir_ab * (2.0 * _ball_r)
				if absf(ghost_a.x) > _hx - _ball_r * 0.5 or absf(ghost_a.y) > _hz - _ball_r * 0.5:
					continue
				var to_ga := ghost_a - cue_pos
				var dist_cg := to_ga.length()
				if dist_cg < 0.04:
					continue
				var dir_cg := to_ga / dist_cg
				var aim_yaw := atan2(dir_cg.y, dir_cg.x)
				var cut_a := absf(_angle_diff(aim_yaw, atan2(dir_ab.y, dir_ab.x)))
				if cut_a > max_cut_a:
					continue

				if _count_segment_blockers(cue_pos, ghost_a, active_balls, 0, id_a) > 0:
					continue
				if _count_segment_blockers(pos_a, ghost_b, active_balls, id_a, id_b) > 0:
					continue
				if _count_segment_blockers(pos_b, p_aim, active_balls, id_b, id_a) > 0:
					continue

				var spd := _scale_speed_for_cloth(
					clampf(2.1 + (dist_cg + dist_ab + dist_bp) * 0.72, 2.3, 4.4),
					aim_yaw,
					_physics_cfg,
					_ball_mass
				)
				var geo_score := 120.0 - (cut_a + cut_b) * 85.0 - (dist_cg + dist_ab + dist_bp) * 22.0
				out.append({
					"shot": _make_shot_dict(aim_yaw, spd, 0.0, 0.0, 3.0),
					"target_ball_id": id_b,
					"target_pocket_index": pidx,
					"shot_kind": "combo",
					"cut_angle": maxf(cut_a, cut_b),
					"geo_score": geo_score,
				})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["geo_score"]) > float(b["geo_score"])
	)
	return out


func _build_safety_and_escape_candidates(cue_pos: Vector2, active_balls: Dictionary, allow_safety: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var clear_targets: Array[Dictionary] = []

	for tid in _my_target_ids:
		if not active_balls.has(tid):
			continue
		var obj_pos: Vector2 = active_balls[tid]
		var dist := cue_pos.distance_to(obj_pos)
		var blockers := _count_segment_blockers(cue_pos, obj_pos, active_balls, 0, tid)
		clear_targets.append({"tid": tid, "pos": obj_pos, "dist": dist, "blockers": blockers})

	clear_targets.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a["blockers"]) != int(b["blockers"]):
			return int(a["blockers"]) < int(b["blockers"])
		return float(a["dist"]) < float(b["dist"])
	)

	var has_direct_hit := false
	for entry in clear_targets:
		var tid := int(entry["tid"])
		var obj_pos: Vector2 = entry["pos"]
		var dist := float(entry["dist"])
		var blockers := int(entry["blockers"])
		if blockers == 0:
			has_direct_hit = true
			var base_yaw := atan2(obj_pos.y - cue_pos.y, obj_pos.x - cue_pos.x)
			# Solid center push to drive object ball to a rail (guarantees legal hit + cushion).
			var push_spd := _scale_speed_for_cloth(
				clampf(1.85 + dist * 0.75, 1.9, 3.6),
				base_yaw,
				_physics_cfg,
				_ball_mass
			)
			out.append({
				"shot": _make_shot_dict(base_yaw, push_spd, 0.0, 0.0, 3.0),
				"target_ball_id": tid,
				"target_pocket_index": -1,
				"shot_kind": "safety" if allow_safety else "fallback",
				"cut_angle": 0.0,
				"geo_score": 40.0 - dist * 10.0,
			})
			if allow_safety:
				# Thin grazing safety cuts to leave cue ball distant / behind blockers.
				var edge_angle := clampf(asin(clampf((1.72 * _ball_r) / maxf(dist, 0.08), 0.0, 0.92)), 0.04, 0.42)
				for sgn in [-1.0, 1.0]:
					var graze_yaw := wrapf(base_yaw + float(sgn) * edge_angle, -PI, PI)
					var graze_spd := _scale_speed_for_cloth(
						clampf(1.65 + dist * 0.55, 1.7, 3.1),
						graze_yaw,
						_physics_cfg,
						_ball_mass
					)
					out.append({
						"shot": _make_shot_dict(graze_yaw, graze_spd, 0.0, -0.15, 3.0),
						"target_ball_id": tid,
						"target_pocket_index": -1,
						"shot_kind": "safety",
						"cut_angle": deg_to_rad(45.0),
						"geo_score": 45.0 - dist * 8.0,
					})
			if out.size() >= (7 if allow_safety else 3):
				break

	# If snookered (no clear direct line to any legal ball), add 1-cushion kick escape candidates!
	if not has_direct_hit or allow_safety:
		var kick_rails := [
			{"axis": "z", "val": -_hz + _ball_r},
			{"axis": "z", "val": _hz - _ball_r},
			{"axis": "x", "val": -_hx + _ball_r},
			{"axis": "x", "val": _hx - _ball_r},
		]
		var kick_limit := 16 if not has_direct_hit else 4
		var kick_added := 0
		# Cushion restitution + rolling friction yields ~1.06 effective mirror factor.
		# When fully snookered, fan finely around the calibrated kick angle to guarantee a clean hit.
		var angle_fans: Array[float] = [0.0]
		if not has_direct_hit:
			angle_fans = [0.0, -0.012, 0.012, -0.028, 0.028, -0.055, 0.055]
		for entry in clear_targets:
			var tid := int(entry["tid"])
			var obj_pos: Vector2 = entry["pos"]
			for rail in kick_rails:
				var axis := str(rail["axis"])
				var wall := float(rail["val"])
				var mirrored := Vector2(obj_pos.x, wall + (wall - obj_pos.y) * 1.06) if axis == "z" else Vector2(wall + (wall - obj_pos.x) * 1.06, obj_pos.y)
				var to_m := mirrored - cue_pos
				var dist_m := to_m.length()
				if dist_m < 0.20:
					continue
				var dir_m := to_m / dist_m
				var t_hit := ((wall - cue_pos.y) / dir_m.y) if axis == "z" else ((wall - cue_pos.x) / dir_m.x)
				if t_hit <= 0.04 or t_hit >= dist_m - 0.04:
					continue
				var bounce_pt := cue_pos + dir_m * t_hit
				if _count_segment_blockers(cue_pos, bounce_pt, active_balls, 0, tid) > 0:
					continue
				if _count_segment_blockers(bounce_pt, obj_pos, active_balls, 0, tid) > 0:
					continue
				var base_kick_yaw := atan2(dir_m.y, dir_m.x)
				var kick_spd := _scale_speed_for_cloth(
					clampf(2.5 + dist_m * 0.72, 2.7, 4.6),
					base_kick_yaw,
					_physics_cfg,
					_ball_mass
				)
				for dyaw in angle_fans:
					out.append({
						"shot": _make_shot_dict(wrapf(base_kick_yaw + dyaw, -PI, PI), kick_spd, 0.0, 0.0, 3.0),
						"target_ball_id": tid,
						"target_pocket_index": -1,
						"shot_kind": "safety" if allow_safety else "fallback",
						"cut_angle": 0.0,
						"geo_score": 30.0 - dist_m * 8.0 - absf(dyaw) * 100.0,
					})
					kick_added += 1
					if kick_added >= kick_limit:
						break
				if kick_added >= kick_limit:
					break
			if kick_added >= kick_limit:
				break

	# Ultimate safety net if everything was completely blocked.
	if out.is_empty() and not clear_targets.is_empty():
		var fallback_entry := clear_targets[0]
		var obj_pos: Vector2 = fallback_entry["pos"]
		var yaw := atan2(obj_pos.y - cue_pos.y, obj_pos.x - cue_pos.x)
		out.append({
			"shot": _make_shot_dict(yaw, 2.8, 0.0, 0.0, 3.0),
			"target_ball_id": int(fallback_entry["tid"]),
			"target_pocket_index": -1,
			"shot_kind": "fallback",
			"cut_angle": 0.0,
			"geo_score": 0.0,
		})

	return out


# ---------------------------------------------------------------------------
# Physics simulation & multi-factor scoring
# ---------------------------------------------------------------------------

func _evaluate_candidate(cand: Dictionary) -> void:
	if _bridge == null:
		return

	var shot: Dictionary = (cand["shot"] as Dictionary).duplicate(true)
	# Enforce physical 3D cue clearance before simulating (extra 1.2 deg / min 4.5 deg margin clears corner pocket leather cleanly).
	var clr := _bridge.compute_cue_clearance(_eval_state, shot)
	var min_elev := float(clr.get("min_elevation_deg", 0.0))
	shot["elevation_deg"] = maxf(float(shot.get("elevation_deg", 3.0)), maxf(min_elev + 1.2, 4.5))
	cand["shot"] = shot

	var summary := _bridge.simulate_shot(_eval_state, shot)
	_evaluated_count += 1
	if summary.is_empty() or summary.has("error"):
		return

	var final_state: Dictionary = summary.get("final_state", {})
	var analysis := ShotEvaluator.analyze(summary, final_state)
	var score_info := _score_simulation(cand, summary, final_state, analysis)
	var score := float(score_info["score"])
	cand["score"] = score
	cand["expected_pot"] = bool(score_info["expected_pot"])
	cand["is_legal"] = bool(score_info["is_legal"])
	cand["actual_pocket_index"] = int(score_info["pocket_index"])
	cand["actual_pot_ball_id"] = int(score_info["pot_ball_id"])

	if score > _best_score:
		_best_score = score
		_best_candidate = cand

	_record_top_candidate(cand)


func _record_top_candidate(cand: Dictionary) -> void:
	if _is_break or bool(cand.get("is_refinement", false)):
		return
	var kind := str(cand.get("shot_kind", ""))
	if kind != "direct" and kind != "bank" and kind != "combo":
		return
	if not bool(cand.get("is_legal", false)):
		return
	_top_evaluated.append(cand)
	_top_evaluated.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a.get("score", -INF)) > float(b.get("score", -INF))
	)
	if _top_evaluated.size() > 2:
		_top_evaluated.resize(2)


func _enqueue_top_refinements() -> void:
	if _is_break or _top_evaluated.is_empty():
		return
	var is_tight_pocket := _corner_opening <= 0.083
	for i in range(mini(_top_evaluated.size(), 2)):
		var cand: Dictionary = _top_evaluated[i]
		var shot: Dictionary = cand.get("shot", {})
		if shot.is_empty():
			continue
		var tx := float(shot.get("tip_x", 0.0))
		var ty := float(shot.get("tip_y", 0.0))
		var tip_mag := sqrt(tx * tx + ty * ty)
		var is_large_tip := tip_mag >= 0.25 or absf(tx) >= 0.20
		var needs_cit_center := (not bool(cand.get("expected_pot", false))) or float(cand.get("cut_angle", 0.0)) >= deg_to_rad(8.0)
		if not is_tight_pocket and not is_large_tip and not needs_cit_center:
			continue
		var base_yaw := float(shot.get("aim_yaw", 0.0))
		var spd := float(shot.get("cue_speed_mps", shot.get("speed", 2.5)))
		var elev := float(shot.get("elevation_deg", 3.0))
		for dyaw in [-0.005, 0.005]:
			var refined := cand.duplicate(true)
			refined["shot"] = _make_shot_dict(wrapf(base_yaw + float(dyaw), -PI, PI), spd, tx, ty, elev)
			refined["is_refinement"] = true
			_candidates.append(refined)


func _score_simulation(cand: Dictionary, summary: Dictionary, final_state: Dictionary, analysis: Dictionary) -> Dictionary:
	var first_hit := int(analysis["first_hit_ball_id"])
	var scratched := bool(analysis["scratched"])
	var jaw_hits: Array = analysis["jaw_hit_ball_ids"]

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

	# Compute exact cushion-after-first-hit and break cushion count from raw events.
	var events: Array = summary.get("events", [])
	var first_cue_hit_t := INF
	var break_driven_ids: Array[int] = []
	for ev_var in events:
		if not (ev_var is Dictionary):
			continue
		var ev := ev_var as Dictionary
		var t_ev := float(ev.get("time", 0.0))
		var ev_type := str(ev.get("type", ""))
		var ba := int(ev.get("ball_a", -1))
		var bb := int(ev.get("ball_b", -1))
		if ev_type == "ball_ball" and ((ba == 0 and bb > 0) or (bb == 0 and ba > 0)):
			if t_ev < first_cue_hit_t:
				first_cue_hit_t = t_ev
		elif ev_type == "ball_cushion" and ba > 0:
			if not break_driven_ids.has(ba):
				break_driven_ids.append(ba)
	for pid in obj_potted:
		if not break_driven_ids.has(pid):
			break_driven_ids.append(pid)
	if eight_potted and not break_driven_ids.has(8):
		break_driven_ids.append(8)

	var any_cushion_after_hit := false
	if first_cue_hit_t < INF:
		for ev_var in events:
			if not (ev_var is Dictionary):
				continue
			var ev := ev_var as Dictionary
			if str(ev.get("type", "")) == "ball_cushion":
				if int(ev.get("ball_a", -1)) >= 0 and float(ev.get("time", 0.0)) >= first_cue_hit_t - 1e-6:
					any_cushion_after_hit = true
					break

	# Special break shot scoring.
	if _is_break:
		if scratched:
			return {"score": -5000.0, "expected_pot": false, "is_legal": false, "pocket_index": -1, "pot_ball_id": -1}
		var legal_break := (not obj_potted.is_empty()) or eight_potted or (break_driven_ids.size() >= 4)
		if not legal_break:
			return {"score": -2000.0 + float(break_driven_ids.size()) * 100.0, "expected_pot": false, "is_legal": false, "pocket_index": -1, "pot_ball_id": -1}
		var bscore := 600.0 + float(obj_potted.size()) * 700.0 + float(break_driven_ids.size()) * 35.0
		if eight_potted:
			bscore += 400.0
		var ball_pos: Dictionary = analysis.get("ball_positions", {})
		if ball_pos.has(0):
			var cp: Vector3 = ball_pos[0]
			bscore -= Vector2(cp.x, cp.z).length() * 120.0
		var first_pot := obj_potted[0] if not obj_potted.is_empty() else -1
		var pidx := ShotEvaluator.get_pocket_for_ball(analysis, first_pot) if first_pot > 0 else -1
		return {"score": bscore, "expected_pot": not obj_potted.is_empty(), "is_legal": true, "pocket_index": pidx, "pot_ball_id": first_pot}

	# Regular shot legality check.
	var valid_first_hit := false
	if first_hit > 0:
		if _table_open:
			valid_first_hit = (first_hit != 8)
		elif _is_on_eight:
			valid_first_hit = (first_hit == 8)
		else:
			valid_first_hit = _my_target_ids.has(first_hit)

	var no_cushion_foul := (obj_potted.is_empty() and not eight_potted and valid_first_hit and not any_cushion_after_hit)
	var foul := scratched or (not valid_first_hit) or no_cushion_foul

	# Hard penalties matching CBSA rules.
	if eight_potted and not _is_on_eight:
		return {"score": -10000.0, "expected_pot": false, "is_legal": false, "pocket_index": -1, "pot_ball_id": -1}
	if eight_potted and _is_on_eight and foul:
		return {"score": -10000.0, "expected_pot": false, "is_legal": false, "pocket_index": -1, "pot_ball_id": -1}
	if scratched:
		return {"score": -5000.0, "expected_pot": false, "is_legal": false, "pocket_index": -1, "pot_ball_id": -1}
	if not valid_first_hit:
		return {"score": -4000.0, "expected_pot": false, "is_legal": false, "pocket_index": -1, "pot_ball_id": -1}
	if no_cushion_foul:
		return {"score": -2500.0, "expected_pot": false, "is_legal": false, "pocket_index": -1, "pot_ball_id": -1}

	# Winning 8-ball pot!
	if eight_potted and _is_on_eight:
		var win_score := 2500.0
		if not jaw_hits.has(8):
			win_score += 120.0
		var cut_rad := float(cand.get("cut_angle", 0.0))
		win_score += (1.0 - clampf(cut_rad / (PI * 0.5), 0.0, 1.0)) * 120.0
		return {
			"score": win_score,
			"expected_pot": true,
			"is_legal": true,
			"pocket_index": ShotEvaluator.get_pocket_for_ball(analysis, 8),
			"pot_ball_id": 8,
		}

	# Classify potted balls by active/claimed group.
	var effective_group := _my_group
	var effective_open := _table_open
	if _table_open and not obj_potted.is_empty():
		effective_group = MatchMode.Group.SOLIDS if MatchMode.is_solid(obj_potted[0]) else MatchMode.Group.STRIPES
		effective_open = false

	var my_pots: Array[int] = []
	var opp_pots: Array[int] = []
	for pid in obj_potted:
		if effective_group == MatchMode.Group.OPEN:
			my_pots.append(pid)
		elif effective_group == MatchMode.Group.SOLIDS:
			if MatchMode.is_solid(pid):
				my_pots.append(pid)
			else:
				opp_pots.append(pid)
		else:
			if MatchMode.is_stripe(pid):
				my_pots.append(pid)
			else:
				opp_pots.append(pid)

	var lookahead := int(_profile.get("lookahead", 0))
	var allow_safety := bool(_profile.get("allow_safety", false))
	var aggression := float(_style_profile.get("aggression", 1.0))
	var safety_bias := float(_style_profile.get("safety_bias", 1.0))
	var bank_bonus := float(_style_profile.get("bank_bonus", 1.0))
	var position_weight := float(_style_profile.get("position_weight", 1.0))
	var shot_kind := str(cand.get("shot_kind", "direct"))

	if not my_pots.is_empty():
		var score := 1200.0 + float(my_pots.size() - 1) * 320.0 - float(opp_pots.size()) * 180.0
		# Prefer clean pots with lower cut angle for higher execution margin under noise.
		var jaw_penalty := 0.0
		for pid in my_pots:
			if jaw_hits.has(pid):
				jaw_penalty += 45.0
		var risk_factor := clampf(2.0 - aggression, 0.5, 1.8)
		score -= jaw_penalty * risk_factor
		var cut_rad := float(cand.get("cut_angle", 0.0))
		var cut_ratio := clampf(cut_rad / (PI * 0.5), 0.0, 1.0)
		score += (1.0 - cut_ratio) * 120.0

		# Style modulation separated strictly from difficulty execution noise.
		if shot_kind == "bank":
			score += (bank_bonus - 1.0) * 320.0
			if cut_ratio > 0.45:
				score -= (1.0 - aggression) * (cut_ratio - 0.45) * 420.0
		elif shot_kind == "combo":
			score += (aggression - 1.0) * 400.0
			if cut_ratio > 0.45:
				score -= (1.0 - aggression) * (cut_ratio - 0.45) * 650.0
		else:
			score += (aggression - 1.0) * 260.0
			if cut_ratio > 0.45:
				score -= (1.0 - aggression) * (cut_ratio - 0.45) * 650.0

		# Bonus for approaching run-out completion.
		var next_my_targets := _extract_targets_from_state(final_state, effective_open, effective_group)
		var remaining_bonus := float(maxi(0, 8 - next_my_targets.size())) * 22.0
		score += remaining_bonus

		# Position-play lookahead score (+0 .. +450), weighted by play style.
		var pos_score := 0.0
		if lookahead >= 1 and not next_my_targets.is_empty():
			pos_score = _evaluate_next_shot_position(final_state, next_my_targets, lookahead)
			score += pos_score * position_weight

		# Defensive specialists raise the attack threshold on tough/low-margin pots so
		# genuine snookers & tight rail safeties win over reckless low-percentage attacks.
		if allow_safety and safety_bias >= 1.25:
			var difficulty_risk := 0.0
			if cut_ratio > 0.40:
				difficulty_risk += (cut_ratio - 0.40) * 2500.0
			if jaw_penalty > 0.0:
				difficulty_risk += 420.0
			if shot_kind == "bank" or shot_kind == "combo":
				difficulty_risk += 420.0
			if lookahead >= 1 and pos_score < 120.0:
				difficulty_risk += (120.0 - pos_score) * 2.0
			score -= difficulty_risk * (safety_bias - 1.0) * 1.6

		var primary_pot := my_pots[0]
		return {
			"score": score,
			"expected_pot": true,
			"is_legal": true,
			"pocket_index": ShotEvaluator.get_pocket_for_ball(analysis, primary_pot),
			"pot_ball_id": primary_pot,
		}

	# No legal pot, but legal hit + cushion achieved.
	var safe_score := 100.0 - float(opp_pots.size()) * 260.0
	if allow_safety:
		var next_opp_targets := _extract_targets_from_state(final_state, _table_open, _opp_group)
		var raw_safety := _evaluate_safety_score(final_state, next_opp_targets)
		safe_score += raw_safety * safety_bias
		if safety_bias >= 1.25:
			safe_score += (safety_bias - 1.0) * 520.0
			if raw_safety >= 170.0:
				safe_score += (safety_bias - 1.0) * 680.0
	else:
		# Mild preference for leaving cue ball away from pockets.
		var final_map := _get_active_ball_map(final_state)
		if final_map.has(0):
			var cp: Vector2 = final_map[0]
			safe_score += clampf((_hx - absf(cp.x)) * 20.0, 0.0, 25.0) * safety_bias

	return {
		"score": safe_score,
		"expected_pot": false,
		"is_legal": true,
		"pocket_index": -1,
		"pot_ball_id": -1,
	}


func _evaluate_next_shot_position(final_state: Dictionary, next_targets: Array[int], lookahead: int) -> float:
	var active := _get_active_ball_map(final_state)
	if not active.has(0) or next_targets.is_empty():
		return 0.0
	var cue_pos: Vector2 = active[0]
	var max_cut := deg_to_rad(72.0)

	var best_q := 0.0
	var second_q := 0.0
	var playable_count := 0

	for tid in next_targets:
		if not active.has(tid):
			continue
		var obj_pos: Vector2 = active[tid]
		var best_for_ball := 0.0
		for p in _pockets:
			var p_aim := _get_pocket_aim_point(p)
			var to_p := p_aim - obj_pos
			var dist_op := to_p.length()
			if dist_op < 0.04:
				continue
			var dir_op := to_p / dist_op
			if str(p.get("kind", "")) == "side" and absf(dir_op.y) < 0.28:
				continue
			var ghost := obj_pos - dir_op * (2.0 * _ball_r)
			var to_g := ghost - cue_pos
			var dist_cg := to_g.length()
			if dist_cg < 0.06:
				continue
			var dir_cg := to_g / dist_cg
			var cut_rad := absf(_angle_diff(atan2(dir_cg.y, dir_cg.x), atan2(dir_op.y, dir_op.x)))
			if cut_rad > max_cut:
				continue
			if _count_segment_blockers(cue_pos, ghost, active, 0, tid) > 0:
				continue
			if _count_segment_blockers(obj_pos, p_aim, active, 0, tid) > 0:
				continue

			var cut_factor := 1.0 - clampf(cut_rad / max_cut, 0.0, 1.0)
			var dist_factor := 1.0 - clampf(absf(dist_cg - 0.55) / 1.8, 0.0, 1.0)
			var op_factor := 1.0 - clampf(dist_op / 2.2, 0.0, 1.0)
			var q := cut_factor * 0.50 + dist_factor * 0.25 + op_factor * 0.25
			if q > best_for_ball:
				best_for_ball = q

		if best_for_ball > 0.20:
			playable_count += 1
		if best_for_ball > best_q:
			second_q = best_q
			best_q = best_for_ball
		elif best_for_ball > second_q:
			second_q = best_for_ball

	# Penalize cue ball frozen right against a cushion.
	var rail_clear := minf(_hx - absf(cue_pos.x), _hz - absf(cue_pos.y))
	var rail_bonus := clampf((rail_clear - _ball_r) / 0.14, 0.0, 1.0) * 45.0

	if lookahead == 1:
		return clampf(best_q * 340.0 + rail_bonus, 0.0, 400.0)

	# Lookahead == 2: reward best shot + backup option + center-of-remaining-cluster control.
	var centroid := Vector2.ZERO
	var cnt := 0
	for tid in next_targets:
		if active.has(tid):
			centroid += active[tid]
			cnt += 1
	var cluster_bonus := 0.0
	if cnt > 0:
		centroid /= float(cnt)
		cluster_bonus = clampf(1.0 - cue_pos.distance_to(centroid) / 1.8, 0.0, 1.0) * 55.0
	var multi_bonus := second_q * 90.0 + minf(float(playable_count), 3.0) * 14.0
	return clampf(best_q * 280.0 + multi_bonus + cluster_bonus + rail_bonus, 0.0, 450.0)


func _evaluate_safety_score(final_state: Dictionary, opp_targets: Array[int]) -> float:
	var active := _get_active_ball_map(final_state)
	if not active.has(0) or opp_targets.is_empty():
		return 0.0
	var cue_pos: Vector2 = active[0]
	var max_cut := deg_to_rad(72.0)

	var best_opp_pot_ease := 0.0
	var direct_visible_count := 0
	var min_dist_to_opp := INF

	for tid in opp_targets:
		if not active.has(tid):
			continue
		var obj_pos: Vector2 = active[tid]
		var d_co := cue_pos.distance_to(obj_pos)
		if d_co < min_dist_to_opp:
			min_dist_to_opp = d_co
		if _count_segment_blockers(cue_pos, obj_pos, active, 0, tid) == 0:
			direct_visible_count += 1
		for p in _pockets:
			var p_aim := _get_pocket_aim_point(p)
			var to_p := p_aim - obj_pos
			var dist_op := to_p.length()
			if dist_op < 0.04:
				continue
			var dir_op := to_p / dist_op
			var ghost := obj_pos - dir_op * (2.0 * _ball_r)
			var to_g := ghost - cue_pos
			var dist_cg := to_g.length()
			if dist_cg < 0.04:
				continue
			var dir_cg := to_g / dist_cg
			var cut_rad := absf(_angle_diff(atan2(dir_cg.y, dir_cg.x), atan2(dir_op.y, dir_op.x)))
			if cut_rad > max_cut:
				continue
			if _count_segment_blockers(cue_pos, ghost, active, 0, tid) > 0:
				continue
			if _count_segment_blockers(obj_pos, p_aim, active, 0, tid) > 0:
				continue
			var ease := (1.0 - clampf(cut_rad / max_cut, 0.0, 1.0)) * 0.65 + (1.0 - clampf((dist_cg + dist_op) / 3.2, 0.0, 1.0)) * 0.35
			if ease > best_opp_pot_ease:
				best_opp_pot_ease = ease

	var score := 0.0
	# Complete snooker (no direct line to any opponent target ball): huge safety bonus!
	if direct_visible_count == 0:
		score += 180.0
	# Opponent has no clean potting angle at all (or only very tough cuts).
	score += (1.0 - clampf(best_opp_pot_ease, 0.0, 1.0)) * 140.0
	# Distance separation bonus.
	if min_dist_to_opp < INF:
		score += clampf(min_dist_to_opp / 1.8, 0.0, 1.0) * 30.0
	return clampf(score, 0.0, 350.0)


# ---------------------------------------------------------------------------
# Human-like execution noise injection & final result packaging
# ---------------------------------------------------------------------------

func _finalize_result() -> void:
	_thinking = false

	if _best_candidate.is_empty():
		var fallback_shot := _make_shot_dict(0.0, 2.5, 0.0, 0.0, 3.0)
		_best_candidate = {
			"shot": fallback_shot,
			"target_ball_id": _my_target_ids[0] if not _my_target_ids.is_empty() else -1,
			"target_pocket_index": -1,
			"shot_kind": "fallback",
			"cut_angle": 0.0,
			"expected_pot": false,
			"is_legal": false,
		}

	var ideal_shot := (_best_candidate["shot"] as Dictionary).duplicate(true)
	var shot_kind := str(_best_candidate.get("shot_kind", "fallback"))
	var target_ball_id := int(_best_candidate.get("target_ball_id", -1))
	var actual_pot_id := int(_best_candidate.get("actual_pot_ball_id", -1))
	if actual_pot_id > 0:
		target_ball_id = actual_pot_id
	var target_pocket_idx := int(_best_candidate.get("actual_pocket_index", _best_candidate.get("target_pocket_index", -1)))
	var expected_pot := bool(_best_candidate.get("expected_pot", false))
	var cut_angle := float(_best_candidate.get("cut_angle", 0.0))

	# Align shot_kind label with actual simulated outcome.
	if expected_pot and (shot_kind == "safety" or shot_kind == "fallback"):
		shot_kind = "direct"
	elif not expected_pot and shot_kind != "break" and shot_kind != "safety" and shot_kind != "fallback":
		shot_kind = "safety" if bool(_profile.get("allow_safety", false)) else "fallback"

	var noisy_shot := _apply_execution_noise(ideal_shot, cut_angle, shot_kind, bool(_best_candidate.get("is_legal", false)))

	_result = {
		"shot_input": noisy_shot,
		"ideal_shot_input": ideal_shot,
		"ball_in_hand_pos": _ball_in_hand_pos,
		"used_ball_in_hand": _used_ball_in_hand,
		"updated_state": _eval_state.duplicate(true),
		"target_ball_id": target_ball_id,
		"target_pocket_index": target_pocket_idx,
		"shot_kind": shot_kind,
		"plan_summary": _build_plan_summary(shot_kind, target_ball_id, target_pocket_idx),
		"expected_pot": expected_pot,
		"evaluated_count": _evaluated_count,
		"physics_revision_seq": _think_physics_revision_seq,
		"invalidated_by_revision": _invalidated_by_revision,
		"style_profile": _style_profile.duplicate(true),
	}


func _apply_execution_noise(ideal: Dictionary, cut_angle: float, shot_kind: String, ideal_was_legal: bool) -> Dictionary:
	var base_sigma_deg := float(_profile.get("yaw_sigma_deg", 0.58))
	var speed_rel_sigma := float(_profile.get("speed_rel_sigma", 0.075))
	var tip_sigma := float(_profile.get("tip_sigma", 0.08))

	var is_defensive := (shot_kind == "safety" or shot_kind == "fallback")
	var noise_scale := 0.5 if is_defensive else 1.0

	var ideal_yaw := float(ideal.get("aim_yaw", 0.0))
	var ideal_spd := float(ideal.get("cue_speed_mps", ideal.get("speed", 2.5)))
	var ideal_tx := float(ideal.get("tip_x", 0.0))
	var ideal_ty := float(ideal.get("tip_y", 0.0))
	var ideal_elev := float(ideal.get("elevation_deg", 3.0))

	var sigma_yaw := base_sigma_deg * noise_scale * (
		1.0
		+ 0.35 * sin(cut_angle)
		+ 0.12 * clampf(ideal_spd / 6.0, 0.0, 1.0)
		+ 0.25 * absf(ideal_tx)
	)

	var yaw_delta := deg_to_rad(_rand_gaussian() * sigma_yaw)
	var spd_mult := clampf(1.0 + _rand_gaussian() * speed_rel_sigma * noise_scale, 0.45, 1.35)
	var out_yaw := wrapf(ideal_yaw + yaw_delta, -PI, PI)
	var out_spd := clampf(ideal_spd * spd_mult, 0.7, 9.8)
	var out_tx := ideal_tx + _rand_gaussian() * tip_sigma * noise_scale
	var out_ty := ideal_ty + _rand_gaussian() * tip_sigma * noise_scale
	var max_tip := clampf(float(_physics_cfg.get("max_tip_offset", 0.80)) - 0.02, 0.50, 0.82)
	var tip_mag := sqrt(out_tx * out_tx + out_ty * out_ty)
	if tip_mag > max_tip:
		var s := max_tip / tip_mag
		out_tx *= s
		out_ty *= s

	var out_shot := _make_shot_dict(out_yaw, out_spd, out_tx, out_ty, ideal_elev)

	# For safety/fallback shots that were legally contacting a ball, prevent noise from causing a whiff foul.
	if is_defensive and ideal_was_legal and _bridge != null:
		var preview := _bridge.preview_shot(_eval_state, out_shot, 1.5, "ai")
		var first_id := int(preview.get("first_contact_ball_id", -1))
		var valid_contact := first_id > 0 and (_table_open and first_id != 8 or _my_target_ids.has(first_id))
		if not valid_contact:
			out_shot = _make_shot_dict(wrapf(ideal_yaw + yaw_delta * 0.25, -PI, PI), out_spd, out_tx * 0.5, out_ty * 0.5, ideal_elev)

	if _bridge != null:
		var clr := _bridge.compute_cue_clearance(_eval_state, out_shot)
		var min_elev := float(clr.get("min_elevation_deg", 0.0))
		out_shot["elevation_deg"] = maxf(float(out_shot.get("elevation_deg", 3.0)), maxf(min_elev + 1.2, 4.5))

	return out_shot


func _build_plan_summary(shot_kind: String, target_ball_id: int, pocket_idx: int) -> String:
	var ball_txt := "黑八" if target_ball_id == 8 else (" %d 号球" % target_ball_id if target_ball_id > 0 else "目标球")
	var pocket_txt := POCKET_NAMES[pocket_idx] if (pocket_idx >= 0 and pocket_idx < POCKET_NAMES.size()) else ""
	match shot_kind:
		"break":
			return "全力冲球开局"
		"direct":
			if not pocket_txt.is_empty():
				return "直攻%s%s" % [ball_txt, pocket_txt]
			return "直攻%s" % ball_txt
		"bank":
			if not pocket_txt.is_empty():
				return "尝试一库翻袋攻%s" % pocket_txt
			return "尝试一库翻袋"
		"combo":
			if not pocket_txt.is_empty():
				return "借力组合传球攻%s" % pocket_txt
			return "借力组合传球"
		"safety":
			return "轻推防守藏球"
		_:
			return "稳健解球过渡"


# ---------------------------------------------------------------------------
# Math & geometry helpers
# ---------------------------------------------------------------------------

func _rand_gaussian() -> float:
	var u1 := maxf(_rng.randf(), 1e-7)
	var u2 := _rng.randf()
	var z := sqrt(-2.0 * log(u1)) * cos(TAU * u2)
	return clampf(z, -3.0, 3.0)


func _make_shot_dict(yaw: float, speed_mps: float, tip_x: float, tip_y: float, elev_deg: float) -> Dictionary:
	return {
		"cue_ball_id": 0,
		"aim_yaw": yaw,
		"speed": speed_mps,
		"cue_speed_mps": speed_mps,
		"tip_x": tip_x,
		"tip_y": tip_y,
		"elevation_deg": elev_deg,
	}


func _get_pocket_aim_point(pocket: Dictionary) -> Vector2:
	var c_arr: Array = pocket.get("center", [0.0, 0.0])
	var cx := float(c_arr[0]) if c_arr.size() >= 2 else 0.0
	var cz := float(c_arr[1]) if c_arr.size() >= 2 else 0.0
	if str(pocket.get("kind", "")) == "side":
		return Vector2(0.0, signf(cz) * (_hz + 0.012))
	return Vector2(signf(cx) * (_hx + 0.006), signf(cz) * (_hz + 0.006))


func _get_active_ball_map(state: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var balls: Array = state.get("balls", [])
	for b_var in balls:
		if not (b_var is Dictionary):
			continue
		var b := b_var as Dictionary
		if str(b.get("state", "")) == "pocketed":
			continue
		var bid := int(b.get("id", -1))
		var p_arr: Array = b.get("pos", [])
		if bid >= 0 and p_arr.size() >= 3:
			out[bid] = Vector2(float(p_arr[0]), float(p_arr[2]))
	return out


func _set_cue_ball_pos(state: Dictionary, x: float, z: float) -> void:
	var balls: Array = state.get("balls", [])
	for i in range(balls.size()):
		if not (balls[i] is Dictionary):
			continue
		var b: Dictionary = balls[i]
		if int(b.get("id", -1)) == 0:
			b["pos"] = [x, _ball_r, z]
			b["vel"] = [0.0, 0.0, 0.0]
			b["omega"] = [0.0, 0.0, 0.0]
			b["quat"] = [0.0, 0.0, 0.0, 1.0]
			b["state"] = "stationary"
			balls[i] = b
			break
	state["balls"] = balls


func _count_segment_blockers(a: Vector2, b: Vector2, active_balls: Dictionary, ignore_a: int, ignore_b: int) -> int:
	var ab := b - a
	var ab_len_sq := ab.length_squared()
	if ab_len_sq < 1e-8:
		return 0
	var clearance := 2.0 * _ball_r * 0.96
	var clearance_sq := clearance * clearance
	var count := 0
	for bid_var in active_balls.keys():
		var bid := int(bid_var)
		if bid == ignore_a or bid == ignore_b:
			continue
		var p: Vector2 = active_balls[bid]
		var t := clampf((p - a).dot(ab) / ab_len_sq, 0.0, 1.0)
		var proj := a + ab * t
		if p.distance_squared_to(proj) < clearance_sq:
			count += 1
	return count


static func _estimate_squirt_rad(tx: float, ty: float, cfg: Dictionary) -> float:
	var max_offset := maxf(0.0, float(cfg.get("max_tip_offset", 0.80)))
	var a := tx
	var b := ty
	var norm := sqrt(a * a + b * b)
	if norm > max_offset and norm > 0.0:
		var scale := max_offset / norm
		a *= scale
		b *= scale
	var c := sqrt(maxf(0.0, 1.0 - a * a - b * b))
	var k_squirt := float(cfg.get("k_squirt", 0.065))
	return -atan(k_squirt * a * c)


static func _scale_speed_for_cloth(
	base_speed: float,
	aim_yaw: float,
	cfg: Dictionary,
	ball_mass: float = 0.17
) -> float:
	var mu_r := float(cfg.get("mu_r", 0.015))
	var mu_nap := float(cfg.get("mu_nap", 0.0))
	var e_tip := float(cfg.get("e_tip", 0.72))
	var cue_mass := maxf(0.20, float(cfg.get("cue_mass", 0.54)))
	var m := maxf(0.05, ball_mass)

	var mu_eff := maxf(0.003, mu_r - mu_nap * cos(aim_yaw))
	var cloth_scale := sqrt(clampf(mu_eff / 0.015, 0.55, 1.65))

	var ref_transfer := (1.0 + 0.72) / (1.0 + m / 0.54)
	var cur_transfer := (1.0 + e_tip) / (1.0 + m / cue_mass)
	var impulse_scale := clampf(ref_transfer / maxf(cur_transfer, 0.25), 0.75, 1.35)

	return clampf(base_speed * cloth_scale * impulse_scale, 0.75, 9.6)


static func _angle_diff(a: float, b: float) -> float:
	return wrapf(a - b, -PI, PI)
