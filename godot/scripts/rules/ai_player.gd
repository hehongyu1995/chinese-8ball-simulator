class_name AiPlayer
extends RefCounted

## Physics-backed Chinese 8-Ball AI decision engine with 5-opponent signature styles.
## Supports incremental per-frame evaluation via native C++20 SimBridge,
## smart ball-in-hand placement, 2-step shape lookahead, snooker safety solver,
## physics-calibrated bank/combo deadlock breaker, and human-like execution noise.

const DIFFICULTY_PROFILES: Dictionary = {
	"easy": {
		"yaw_sigma_deg": 0.18,
		"speed_rel_sigma": 0.075,
		"tip_sigma": 0.016,
		"lookahead": 0,
		"allow_bank": false,
		"allow_combo": false,
		"allow_safety": false,
		"max_candidates": 22,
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
		"max_candidates": 30,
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
		"max_candidates": 40,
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

const DEFAULT_OPPONENT_STYLE: Dictionary = {
	"aggression": 0.70,
	"power_bias": 1.00,
	"safety_threshold": 0.30,
	"shape_weight": 0.80,
	"snooker_weight": 0.50,
	"bank_combo_weight": 0.70,
	"side_pocket_bonus": 1.00,
	"long_pot_bonus": 1.00,
}

const RICH_STYLE_KEYS: Array[String] = [
	"power_bias",
	"safety_threshold",
	"shape_weight",
	"snooker_weight",
	"bank_combo_weight",
	"side_pocket_bonus",
	"long_pot_bonus",
]

const SHOT_INTENTS: Array[String] = [
	"direct_pot",
	"power_cut",
	"shape_play",
	"snooker_safety",
	"bank_shot",
	"combo_shot",
	"break",
]

var _rng := RandomNumberGenerator.new()

# Persistent opponent style override set via set_opponent_style().
var _configured_opponent_style: Dictionary = {}

# Incremental thinking session state.
var _thinking: bool = false
var _bridge: SimBridge = null
var _eval_state: Dictionary = {}
var _snapshot: Dictionary = {}
var _difficulty: String = "medium"
var _profile: Dictionary = {}
var _style_profile: Dictionary = {}
var _opponent_style: Dictionary = {}
var _using_explicit_opponent_style: bool = false

# Effective capability flags resolved from difficulty + opponent_style.
var _eff_lookahead: int = 0
var _eff_allow_bank: bool = false
var _eff_allow_combo: bool = false
var _eff_allow_safety: bool = false
var _max_total_evals: int = 44
var _wave1_count: int = 10
var _think_start_msec: int = 0
var _think_compute_usec: int = 0
var _active_ball_map_cache: Dictionary = {}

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
var _top_bank_combo: Array[Dictionary] = []
var _refine_enqueued: bool = false
var _cursor: int = 0
var _evaluated_count: int = 0
var _best_score: float = -INF
var _best_candidate: Dictionary = {}
var _result: Dictionary = {}


func _init() -> void:
	_rng.randomize()
	_opponent_style = DEFAULT_OPPONENT_STYLE.duplicate(true)
	_style_profile = DEFAULT_STYLE_PROFILE.duplicate(true)


func set_seed(seed_val: int) -> void:
	_rng.seed = seed_val


func set_opponent_style(style: Dictionary) -> void:
	if style.is_empty():
		_configured_opponent_style = {}
		return
	var unwrapped := _unwrap_style_dict(style)
	_configured_opponent_style = _normalize_opponent_style(unwrapped)


func get_opponent_style() -> Dictionary:
	if not _opponent_style.is_empty():
		return _opponent_style.duplicate(true)
	if not _configured_opponent_style.is_empty():
		return _configured_opponent_style.duplicate(true)
	return DEFAULT_OPPONENT_STYLE.duplicate(true)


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
	style_profile: Dictionary = {},
	opponent_style: Dictionary = {}
) -> void:
	_think_start_msec = Time.get_ticks_msec()
	_think_compute_usec = 0
	var _t0_usec := Time.get_ticks_usec()
	_bridge = bridge
	_snapshot = match_snapshot.duplicate(true)
	_difficulty = difficulty if DIFFICULTY_PROFILES.has(difficulty) else "medium"
	_profile = (DIFFICULTY_PROFILES[_difficulty] as Dictionary).duplicate(true)
	_resolve_styles_and_capabilities(style_profile, opponent_style, _snapshot)

	_eval_state = state.duplicate(true)
	_candidates.clear()
	_top_evaluated.clear()
	_top_bank_combo.clear()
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

	_active_ball_map_cache = _get_active_ball_map(_eval_state)
	_generate_candidates()
	_think_compute_usec += Time.get_ticks_usec() - _t0_usec
	_thinking = true
	if _candidates.is_empty():
		_finalize_result()


func step_think(max_sims: int = 4) -> bool:
	if not _thinking:
		return true

	var _step_t0 := Time.get_ticks_usec()
	# Invalidate and restart cleanly if table/equipment physics changed mid-search.
	if _bridge != null and _get_bridge_physics_revision_seq() != _think_physics_revision_seq:
		_invalidated_by_revision = true
		_candidates.clear()
		_top_evaluated.clear()
		_top_bank_combo.clear()
		_refine_enqueued = false
		_cursor = 0
		_evaluated_count = 0
		_best_score = -INF
		_best_candidate = {}
		_load_physics_config()
		_load_geometry()
		_active_ball_map_cache = _get_active_ball_map(_eval_state)
		_generate_candidates()
		_think_compute_usec += Time.get_ticks_usec() - _step_t0
		if _candidates.is_empty():
			_finalize_result()
			return true
		return false

	var budget := maxi(1, max_sims)
	var done_this_step := 0
	var soft_compute_cap_usec := 92000
	var min_before_cap := maxi(10, _wave1_count)
	while _cursor < _candidates.size() and done_this_step < budget:
		var cand: Dictionary = _candidates[_cursor]
		_cursor += 1
		done_this_step += 1
		_evaluate_candidate(cand)
		if _evaluated_count >= min_before_cap and not _best_candidate.is_empty() and bool(_best_candidate.get("is_legal", false)):
			if _think_compute_usec + (Time.get_ticks_usec() - _step_t0) >= soft_compute_cap_usec:
				_cursor = _candidates.size()
				break

	_think_compute_usec += Time.get_ticks_usec() - _step_t0

	if _cursor >= _candidates.size():
		if not _refine_enqueued:
			_refine_enqueued = true
			if _think_compute_usec < 78000:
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
	style_profile: Dictionary = {},
	opponent_style: Dictionary = {}
) -> Dictionary:
	begin_think(bridge, state, match_snapshot, difficulty, style_profile, opponent_style)
	while _thinking:
		step_think(16)
	return get_result()


func choose_shot(
	bridge: SimBridge,
	state: Dictionary,
	match_snapshot: Dictionary,
	difficulty: String = "medium",
	opponent_style: Dictionary = {}
) -> Dictionary:
	return solve_immediately(bridge, state, match_snapshot, difficulty, {}, opponent_style)


static func _normalize_style_profile(raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for k in DEFAULT_STYLE_PROFILE.keys():
		var def_val := float(DEFAULT_STYLE_PROFILE[k])
		out[k] = clampf(float(raw.get(k, def_val)), 0.1, 2.5)
	return out


static func _unwrap_style_dict(raw: Dictionary) -> Dictionary:
	if raw.has("ai_style") and raw["ai_style"] is Dictionary:
		return raw["ai_style"] as Dictionary
	return raw


static func _has_rich_style_keys(raw: Dictionary) -> bool:
	if raw.is_empty():
		return false
	if raw.has("ai_style") and raw["ai_style"] is Dictionary:
		return true
	for k in RICH_STYLE_KEYS:
		if raw.has(k):
			return true
	return false


static func _normalize_opponent_style(raw: Dictionary) -> Dictionary:
	var src := _unwrap_style_dict(raw)
	return {
		"aggression": clampf(float(src.get("aggression", DEFAULT_OPPONENT_STYLE["aggression"])), 0.10, 1.50),
		"power_bias": clampf(float(src.get("power_bias", DEFAULT_OPPONENT_STYLE["power_bias"])), 0.72, 1.45),
		"safety_threshold": clampf(float(src.get("safety_threshold", DEFAULT_OPPONENT_STYLE["safety_threshold"])), 0.00, 0.90),
		"shape_weight": clampf(float(src.get("shape_weight", DEFAULT_OPPONENT_STYLE["shape_weight"])), 0.00, 2.20),
		"snooker_weight": clampf(float(src.get("snooker_weight", DEFAULT_OPPONENT_STYLE["snooker_weight"])), 0.00, 2.20),
		"bank_combo_weight": clampf(float(src.get("bank_combo_weight", DEFAULT_OPPONENT_STYLE["bank_combo_weight"])), 0.00, 2.20),
		"side_pocket_bonus": clampf(float(src.get("side_pocket_bonus", DEFAULT_OPPONENT_STYLE["side_pocket_bonus"])), 0.65, 1.65),
		"long_pot_bonus": clampf(float(src.get("long_pot_bonus", DEFAULT_OPPONENT_STYLE["long_pot_bonus"])), 0.65, 1.65),
	}


static func _legacy_style_to_opponent_style(legacy: Dictionary) -> Dictionary:
	var agg_l := float(legacy.get("aggression", 1.0))
	var safe_l := float(legacy.get("safety_bias", 1.0))
	var bank_l := float(legacy.get("bank_bonus", 1.0))
	var pos_l := float(legacy.get("position_weight", 1.0))
	var snooker_w := clampf(0.55 * safe_l + maxf(0.0, safe_l - 1.0) * 1.45, 0.05, 1.90)
	var safe_thr := clampf(0.30 + (safe_l - 1.0) * 0.58, 0.05, 0.74)
	return {
		"aggression": clampf(0.70 * agg_l, 0.20, 1.10),
		"power_bias": 1.00,
		"safety_threshold": safe_thr,
		"shape_weight": clampf(0.80 * pos_l, 0.15, 1.80),
		"snooker_weight": snooker_w,
		"bank_combo_weight": clampf(0.70 * bank_l, 0.10, 1.70),
		"side_pocket_bonus": 1.00,
		"long_pot_bonus": 1.00,
	}


func _resolve_styles_and_capabilities(
	style_profile: Dictionary,
	opponent_style: Dictionary,
	snapshot: Dictionary
) -> void:
	_using_explicit_opponent_style = false
	var rich_src: Dictionary = {}

	if not opponent_style.is_empty():
		rich_src = _unwrap_style_dict(opponent_style)
		_using_explicit_opponent_style = true
	elif _has_rich_style_keys(style_profile):
		rich_src = _unwrap_style_dict(style_profile)
		_using_explicit_opponent_style = true
	elif not _configured_opponent_style.is_empty():
		rich_src = _configured_opponent_style
		_using_explicit_opponent_style = true
	else:
		var snap_oid := str(snapshot.get("opponent_id", ""))
		var snap_sid := str(snapshot.get("tour_station_id", ""))
		if not snap_oid.is_empty():
			var by_id := OpponentCatalog.get_ai_style_by_id(snap_oid)
			if not by_id.is_empty():
				rich_src = by_id
				_using_explicit_opponent_style = true
		elif not snap_sid.is_empty():
			var by_st := OpponentCatalog.get_ai_style_for_station(snap_sid)
			if not by_st.is_empty():
				rich_src = by_st
				_using_explicit_opponent_style = true

	if _using_explicit_opponent_style:
		_opponent_style = _normalize_opponent_style(rich_src)
		# Keep legacy style_profile synchronized for callers reading result["style_profile"].
		_style_profile = _normalize_style_profile({
			"aggression": float(_opponent_style["aggression"]) / 0.70,
			"safety_bias": maxf(0.15, float(_opponent_style["snooker_weight"]) / 0.65),
			"bank_bonus": maxf(0.20, float(_opponent_style["bank_combo_weight"]) / 0.70),
			"position_weight": maxf(0.20, float(_opponent_style["shape_weight"]) / 0.80),
		})
	else:
		_style_profile = _normalize_style_profile(style_profile)
		_opponent_style = _legacy_style_to_opponent_style(_style_profile)

	# Resolve effective tactical capabilities from difficulty + opponent personality.
	_eff_lookahead = int(_profile.get("lookahead", 0))
	_eff_allow_bank = bool(_profile.get("allow_bank", false))
	_eff_allow_combo = bool(_profile.get("allow_combo", false))
	_eff_allow_safety = bool(_profile.get("allow_safety", false))

	var shape_w := float(_opponent_style["shape_weight"])
	var snooker_w := float(_opponent_style["snooker_weight"])
	var safe_thr := float(_opponent_style["safety_threshold"])
	var bank_w := float(_opponent_style["bank_combo_weight"])

	if _using_explicit_opponent_style:
		if shape_w >= 1.15:
			_eff_lookahead = maxi(_eff_lookahead, 2)
		elif shape_w >= 0.65:
			_eff_lookahead = maxi(_eff_lookahead, 1)
		if snooker_w >= 0.35 or safe_thr >= 0.28:
			_eff_allow_safety = true
		if bank_w >= 0.50:
			_eff_allow_bank = true
			_eff_allow_combo = true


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
		"e_c": 0.78,
		"mu_c": 0.20,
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
	var side_bonus := float(_opponent_style.get("side_pocket_bonus", 1.0))
	var best_pos := Vector2(-0.635, 0.0)
	var best_bih_score := -INF
	var found_any := false

	var standoffs := [0.34, 0.52, 0.24]
	for tid in _my_target_ids:
		if not active_balls.has(tid):
			continue
		var obj_pos: Vector2 = active_balls[tid]
		for p in _pockets:
			var p_aim := _get_pocket_aim_point(p)
			var to_p := p_aim - obj_pos
			var dist_op := to_p.length()
			if dist_op < 0.05:
				continue
			var dir_op := to_p / dist_op
			var is_side := (str(p.get("kind", "")) == "side")
			if is_side and absf(dir_op.y) < 0.30:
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

				var margin_x := _hx - absf(chosen.x)
				var margin_z := _hz - absf(chosen.y)
				var rail_clearance := minf(margin_x, margin_z)
				var score := 100.0 - dist_op * 42.0 - absf(standoff - 0.36) * 28.0 + minf(rail_clearance, 0.22) * 80.0
				if is_side:
					score += (side_bonus - 1.0) * 60.0
				else:
					score += 10.0
				if score > best_bih_score:
					best_bih_score = score
					best_pos = chosen
					found_any = true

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
# Candidate generation & style-driven budget allocation
# ---------------------------------------------------------------------------

func _generate_candidates() -> void:
	var active_balls := _get_active_ball_map(_eval_state)
	if not active_balls.has(0):
		return
	var cue_pos: Vector2 = active_balls[0]

	if _is_break:
		_generate_break_candidates(cue_pos, active_balls)
		return

	var ball_count := active_balls.size()
	var base_max := int(_profile.get("max_candidates", 30))
	var shape_w := float(_opponent_style["shape_weight"])
	var snooker_w := float(_opponent_style["snooker_weight"])
	var bank_w := float(_opponent_style["bank_combo_weight"])

	# Adjust budget cleanly by opponent specialty while respecting strict < 120ms budget.
	if _using_explicit_opponent_style:
		if shape_w >= 1.25 or snooker_w >= 1.20 or bank_w >= 1.20:
			base_max = maxi(base_max, 36 if _difficulty == "medium" else 42)
	if ball_count >= 12:
		base_max = mini(base_max, 18 if _difficulty == "hard" else (16 if _difficulty == "medium" else 14))
	elif ball_count >= 9:
		base_max = mini(base_max, 26 if _difficulty == "hard" else (22 if _difficulty == "medium" else 18))
	_max_total_evals = base_max + 4

	var direct_pack := _build_direct_candidates(cue_pos, active_balls)
	var direct_cands: Array[Dictionary] = direct_pack["candidates"]
	var clear_direct_count := int(direct_pack["clear_count"])
	var is_deadlock := (clear_direct_count == 0)

	var bank_cands: Array[Dictionary] = []
	if _eff_allow_bank:
		bank_cands = _build_bank_candidates(cue_pos, active_balls, is_deadlock)
	var combo_cands: Array[Dictionary] = []
	if _eff_allow_combo:
		combo_cands = _build_combo_candidates(cue_pos, active_balls, is_deadlock)
	var safety_cands := _build_safety_and_escape_candidates(cue_pos, active_balls, _eff_allow_safety, is_deadlock)

	# Style-adaptive slot allocation so specialists never starve their signature options.
	var want_safety := 4
	if _eff_allow_safety:
		if is_deadlock:
			want_safety = 16 if snooker_w >= 1.20 else (10 if snooker_w >= 0.70 else 7)
		else:
			want_safety = 12 if snooker_w >= 1.20 else (8 if snooker_w >= 0.80 else 5)

	var want_bank := 0
	var want_combo := 0
	if _eff_allow_bank:
		if is_deadlock:
			want_bank = 10 if bank_w >= 1.15 else (6 if bank_w >= 0.65 else 4)
		else:
			want_bank = 5 if bank_w >= 1.15 else 2
	if _eff_allow_combo:
		if is_deadlock:
			want_combo = 9 if bank_w >= 1.15 else (5 if bank_w >= 0.65 else 3)
		else:
			want_combo = 4 if bank_w >= 1.15 else 2

	if ball_count >= 12:
		want_safety = mini(want_safety, 6 if snooker_w >= 1.15 else 3)
		want_bank = mini(want_bank, 3 if bank_w >= 1.15 else 2)
		want_combo = mini(want_combo, 3 if bank_w >= 1.15 else 2)

	var reserve_safety := mini(safety_cands.size(), want_safety)
	var reserve_bank := mini(bank_cands.size(), want_bank)
	var reserve_combo := mini(combo_cands.size(), want_combo)
	var direct_budget := maxi(4 if not is_deadlock else 2, base_max - reserve_safety - reserve_bank - reserve_combo)
	var n_dir := mini(direct_cands.size(), direct_budget)

	# Compact personality-ordered Wave 1 (<= 10 sims) so every tactical category
	# (direct, combo, bank, snooker safety) is guaranteed to run before any soft time cap.
	var w1_d := 0
	var w1_b := 0
	var w1_c := 0
	var w1_s := 0
	if is_deadlock and bank_w >= 1.15:
		w1_c = mini(reserve_combo, 3)
		w1_b = mini(reserve_bank, 3)
		w1_s = mini(reserve_safety, 3)
		w1_d = mini(n_dir, 1)
		for i in range(w1_c):
			_candidates.append(combo_cands[i])
		for i in range(w1_b):
			_candidates.append(bank_cands[i])
		for i in range(w1_s):
			_candidates.append(safety_cands[i])
		for i in range(w1_d):
			_candidates.append(direct_cands[i])
	elif snooker_w >= 1.20:
		w1_d = mini(n_dir, 3)
		w1_s = mini(reserve_safety, 5)
		w1_c = mini(reserve_combo, 1)
		w1_b = mini(reserve_bank, 1)
		for i in range(w1_d):
			_candidates.append(direct_cands[i])
		for i in range(w1_s):
			_candidates.append(safety_cands[i])
		for i in range(w1_c):
			_candidates.append(combo_cands[i])
		for i in range(w1_b):
			_candidates.append(bank_cands[i])
	else:
		w1_d = mini(n_dir, 4)
		w1_c = mini(reserve_combo, 2)
		w1_b = mini(reserve_bank, 2)
		w1_s = mini(reserve_safety, 2)
		for i in range(w1_d):
			_candidates.append(direct_cands[i])
		for i in range(w1_c):
			_candidates.append(combo_cands[i])
		for i in range(w1_b):
			_candidates.append(bank_cands[i])
		for i in range(w1_s):
			_candidates.append(safety_cands[i])
	_wave1_count = _candidates.size()

	# Wave 2: remaining reserved slots, ordered by specialist priority.
	if is_deadlock and bank_w >= 1.15:
		for i in range(w1_b, reserve_bank):
			_candidates.append(bank_cands[i])
		for i in range(w1_c, reserve_combo):
			_candidates.append(combo_cands[i])
		for i in range(w1_s, reserve_safety):
			_candidates.append(safety_cands[i])
		for i in range(w1_d, n_dir):
			_candidates.append(direct_cands[i])
	elif snooker_w >= 1.20:
		for i in range(w1_s, reserve_safety):
			_candidates.append(safety_cands[i])
		for i in range(w1_d, n_dir):
			_candidates.append(direct_cands[i])
		for i in range(w1_b, reserve_bank):
			_candidates.append(bank_cands[i])
		for i in range(w1_c, reserve_combo):
			_candidates.append(combo_cands[i])
	else:
		for i in range(w1_d, n_dir):
			_candidates.append(direct_cands[i])
		for i in range(w1_b, reserve_bank):
			_candidates.append(bank_cands[i])
		for i in range(w1_c, reserve_combo):
			_candidates.append(combo_cands[i])
		for i in range(w1_s, reserve_safety):
			_candidates.append(safety_cands[i])

	# Backfill any leftover capacity up to base_max.
	var next_d := n_dir
	var next_b := reserve_bank
	var next_c := reserve_combo
	var next_s := reserve_safety
	if is_deadlock and bank_w >= 1.15:
		while _candidates.size() < base_max and next_b < bank_cands.size():
			_candidates.append(bank_cands[next_b])
			next_b += 1
		while _candidates.size() < base_max and next_c < combo_cands.size():
			_candidates.append(combo_cands[next_c])
			next_c += 1
	if is_deadlock and snooker_w >= 1.15:
		while _candidates.size() < base_max and next_s < safety_cands.size():
			_candidates.append(safety_cands[next_s])
			next_s += 1
	while _candidates.size() < base_max and next_d < direct_cands.size():
		_candidates.append(direct_cands[next_d])
		next_d += 1
	while _candidates.size() < base_max and next_s < safety_cands.size():
		_candidates.append(safety_cands[next_s])
		next_s += 1
	while _candidates.size() < base_max and next_b < bank_cands.size():
		_candidates.append(bank_cands[next_b])
		next_b += 1
	while _candidates.size() < base_max and next_c < combo_cands.size():
		_candidates.append(combo_cands[next_c])
		next_c += 1


func _generate_break_candidates(cue_pos: Vector2, active_balls: Dictionary) -> void:
	var foot_arr: Array = _geom.get("foot_spot", [0.635, _ball_r, 0.0])
	var foot_pos := Vector2(float(foot_arr[0]), float(foot_arr[2])) if foot_arr.size() >= 3 else Vector2(0.635, 0.0)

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
	var power_bias := float(_opponent_style.get("power_bias", 1.0))
	var break_scale := clampf(1.0 + (power_bias - 1.0) * 0.35, 0.90, 1.08)
	var speeds: Array[float] = [8.2 * break_scale, 8.6 * break_scale]
	if _difficulty == "easy":
		speeds = [7.9 * break_scale, 8.3 * break_scale]
	elif _difficulty == "hard":
		speeds = [8.7 * break_scale, 9.1 * break_scale]

	var yaw_offsets := [0.0, 0.012, -0.012]
	var tips := [Vector2(0.0, -0.15), Vector2(0.0, 0.0)]
	var max_cands := 6

	for spd in speeds:
		var clamped_spd := clampf(float(spd), 7.2, 9.5)
		for dyaw in yaw_offsets:
			for tip in tips:
				if _candidates.size() >= max_cands:
					return
				_candidates.append({
					"shot": _make_shot_dict(wrapf(base_yaw + float(dyaw), -PI, PI), clamped_spd, tip.x, tip.y, 3.0),
					"target_ball_id": apex_id,
					"target_pocket_index": -1,
					"shot_kind": "break",
					"cut_angle": 0.0,
					"dist_cg": cue_pos.distance_to(apex_pos),
					"dist_op": 0.0,
					"nominal_spd": clamped_spd,
					"pocket_kind": "",
					"geo_score": 100.0,
				})


func _build_direct_candidates(cue_pos: Vector2, active_balls: Dictionary) -> Dictionary:
	var opps: Array[Dictionary] = []
	var max_cut := deg_to_rad(76.0)
	var power_bias := float(_opponent_style["power_bias"])
	var shape_w := float(_opponent_style["shape_weight"])
	var side_bonus := float(_opponent_style["side_pocket_bonus"])
	var long_bonus := float(_opponent_style["long_pot_bonus"])
	var clear_count := 0

	for tid in _my_target_ids:
		if not active_balls.has(tid):
			continue
		var obj_pos: Vector2 = active_balls[tid]
		for p in _pockets:
			var pidx := int(p.get("id", 0))
			var p_kind := str(p.get("kind", "corner"))
			var p_aim := _get_pocket_aim_point(p)
			var to_p := p_aim - obj_pos
			var dist_op := to_p.length()
			if dist_op < 0.03:
				continue
			var dir_op := to_p / dist_op
			if p_kind == "side" and absf(dir_op.y) < 0.24:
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
			if b_cg == 0 and b_op == 0 and cut_rad <= deg_to_rad(64.0):
				clear_count += 1

			var total_dist := dist_cg + dist_op
			var long_factor := clampf((total_dist - 0.95) / 1.25, 0.0, 1.0)
			var dist_pen_scale := clampf(1.0 - (long_bonus - 1.0) * 0.45, 0.65, 1.25)
			var geo_score := (
				200.0
				- cut_rad * 115.0
				- dist_cg * 28.0 * dist_pen_scale
				- dist_op * 36.0 * dist_pen_scale
				- float(b_cg) * 95.0
				- float(b_op) * 110.0
			)
			if p_kind == "side":
				geo_score -= (1.0 - absf(dir_op.y)) * 35.0
				if absf(dir_op.y) >= 0.34:
					geo_score += (side_bonus - 1.0) * 145.0
			geo_score += (long_bonus - 1.0) * long_factor * 155.0

			opps.append({
				"tid": tid,
				"pidx": pidx,
				"pocket_kind": p_kind,
				"aim_yaw": aim_yaw,
				"cut_rad": cut_rad,
				"dist_cg": dist_cg,
				"dist_op": dist_op,
				"geo_score": geo_score,
				"blockers": b_cg + b_op,
			})

	opps.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["geo_score"]) > float(b["geo_score"])
	)

	var out: Array[Dictionary] = []
	var top_limit := 10 if _difficulty == "easy" else (11 if _difficulty == "medium" else 12)
	for idx in range(mini(opps.size(), top_limit)):
		var opp := opps[idx]
		var tid := int(opp["tid"])
		var pidx := int(opp["pidx"])
		var p_kind := str(opp["pocket_kind"])
		var aim_yaw := float(opp["aim_yaw"])
		var cut_rad := float(opp["cut_rad"])
		var dist_cg := float(opp["dist_cg"])
		var dist_op := float(opp["dist_op"])
		var nominal_spd := _scale_speed_for_cloth(
			clampf(1.30 + dist_cg * 0.85 + dist_op * 1.15 + cut_rad * 0.85, 1.55, 5.2),
			aim_yaw,
			_physics_cfg,
			_ball_mass
		)
		var total_dist_dir := dist_cg + dist_op
		var eff_power_bias := power_bias
		if eff_power_bias < 0.94 and total_dist_dir > 1.45:
			eff_power_bias = lerpf(eff_power_bias, 0.96, clampf((total_dist_dir - 1.45) / 0.80, 0.0, 1.0))
		var styled_spd := clampf(nominal_spd * eff_power_bias, 1.25, 6.45)

		var variants: Array[Dictionary] = []
		if shape_w >= 1.15:
			# Precision shape specialists (Lin Zixuan, Lu Ting): rich spin/speed palette on top targets.
			variants.append({"spd": styled_spd, "tx": 0.0, "ty": 0.0})
			if idx < 4:
				variants.append({"spd": clampf(nominal_spd * 0.78, 1.15, 4.7), "tx": 0.0, "ty": 0.0})
				variants.append({"spd": clampf(nominal_spd * 1.22, 1.50, 6.2), "tx": 0.0, "ty": 0.0})
				variants.append({"spd": clampf(nominal_spd * 0.96, 1.25, 5.2), "tx": 0.0, "ty": -0.24})
				variants.append({"spd": clampf(nominal_spd * 1.10, 1.40, 5.9), "tx": 0.0, "ty": 0.50})
				variants.append({"spd": clampf(nominal_spd * 1.18, 1.50, 6.2), "tx": 0.0, "ty": -0.52})
			if idx < 2 and active_balls.size() <= 9:
				variants.append({"spd": clampf(nominal_spd * 1.04, 1.35, 5.6), "tx": 0.28, "ty": 0.14})
				variants.append({"spd": clampf(nominal_spd * 1.04, 1.35, 5.6), "tx": -0.28, "ty": 0.14})
		elif _eff_lookahead >= 1:
			# Balanced / Defensive players (Su Wanqing, Zhou Ye, default medium/hard).
			variants.append({"spd": styled_spd, "tx": 0.0, "ty": 0.0})
			if absf(power_bias - 1.0) >= 0.06 and idx < 5:
				variants.append({"spd": nominal_spd, "tx": 0.0, "ty": 0.0})
			if idx < 5:
				variants.append({"spd": clampf(nominal_spd * 0.83, 1.15, 4.8), "tx": 0.0, "ty": 0.0})
				variants.append({"spd": clampf(styled_spd * 1.10, 1.40, 6.0), "tx": 0.0, "ty": 0.44})
				variants.append({"spd": clampf(styled_spd * 1.14, 1.45, 6.1), "tx": 0.0, "ty": -0.42})
			if _eff_lookahead >= 2 and idx < 2:
				variants.append({"spd": clampf(styled_spd * 1.04, 1.35, 5.8), "tx": 0.28, "ty": 0.12})
				variants.append({"spd": clampf(styled_spd * 1.04, 1.35, 5.8), "tx": -0.28, "ty": 0.12})
		else:
			# Power-first / easy style (Huangmao Aqiang & default easy).
			variants.append({"spd": styled_spd, "tx": 0.0, "ty": 0.0})
			if absf(power_bias - 1.0) >= 0.08 and idx < 6:
				variants.append({"spd": nominal_spd, "tx": 0.0, "ty": 0.0})
			elif idx < 6:
				variants.append({"spd": clampf(nominal_spd * 0.85, 1.20, 4.8), "tx": 0.0, "ty": 0.0})
			if power_bias >= 1.14 and idx < 4:
				variants.append({"spd": clampf(nominal_spd * minf(power_bias * 1.06, 1.32), 1.85, 6.5), "tx": 0.0, "ty": 0.16})

		for v in variants:
			var tx := float(v["tx"])
			var ty := float(v["ty"])
			var squirt := _estimate_squirt_rad(tx, ty, _physics_cfg)
			var comp_yaw := wrapf(aim_yaw - squirt, -PI, PI)
			out.append({
				"shot": _make_shot_dict(comp_yaw, float(v["spd"]), tx, ty, 3.0),
				"target_ball_id": tid,
				"target_pocket_index": pidx,
				"shot_kind": "direct",
				"cut_angle": cut_rad,
				"dist_cg": dist_cg,
				"dist_op": dist_op,
				"nominal_spd": nominal_spd,
				"pocket_kind": p_kind,
				"geo_score": float(opp["geo_score"]),
			})
	return {"candidates": out, "clear_count": clear_count}


func _get_cushion_mirror_factor() -> float:
	var e_c := float(_physics_cfg.get("e_c", 0.78))
	return clampf(0.80 / maxf(e_c - 0.03, 0.55), 0.96, 1.18)


func _build_bank_candidates(cue_pos: Vector2, active_balls: Dictionary, is_deadlock: bool) -> Array[Dictionary]:
	var bank_w := float(_opponent_style["bank_combo_weight"])
	var power_bias := float(_opponent_style["power_bias"])
	var max_cut := deg_to_rad(66.0 if (bank_w >= 1.10 or is_deadlock) else 62.0)
	var k_nom := _get_cushion_mirror_factor()

	var rails := [
		{"axis": "z", "val": -_hz + _ball_r},
		{"axis": "z", "val": _hz - _ball_r},
		{"axis": "x", "val": -_hx + _ball_r},
		{"axis": "x", "val": _hx - _ball_r},
	]

	var raw_banks: Array[Dictionary] = []
	for tid in _my_target_ids:
		if not active_balls.has(tid):
			continue
		var obj_pos: Vector2 = active_balls[tid]
		for p in _pockets:
			var pidx := int(p.get("id", 0))
			var p_kind := str(p.get("kind", "corner"))
			var p_aim := _get_pocket_aim_point(p)
			for rail in rails:
				var axis := str(rail["axis"])
				var wall := float(rail["val"])
				if axis == "z" and signf(p_aim.y) == signf(wall):
					continue
				if axis == "x" and signf(p_aim.x) == signf(wall):
					continue

				var mirrored := Vector2(p_aim.x, wall + (wall - p_aim.y) * k_nom) if axis == "z" else Vector2(wall + (wall - p_aim.x) * k_nom, p_aim.y)
				var to_m := mirrored - obj_pos
				var dist_m := to_m.length()
				if dist_m < 0.25 or dist_m > 3.35:
					continue
				var dir_m := to_m / dist_m

				var denom := dir_m.y if axis == "z" else dir_m.x
				if absf(denom) < 1e-4:
					continue
				var t_hit := ((wall - obj_pos.y) / denom) if axis == "z" else ((wall - obj_pos.x) / denom)
				if t_hit <= 0.04 or t_hit >= dist_m - 0.04:
					continue
				var bounce_pt := obj_pos + dir_m * t_hit
				if axis == "z":
					if absf(bounce_pt.x) > _hx - 0.11 or absf(bounce_pt.x) < 0.085:
						continue
				else:
					if absf(bounce_pt.y) > _hz - 0.11:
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
				if _count_segment_blockers(bounce_pt, p_aim, active_balls, 0, tid) > 0:
					continue

				# Avoid extreme oblique entry into side pocket after bounce.
				if p_kind == "side":
					var ret_dir := (p_aim - bounce_pt).normalized()
					if absf(ret_dir.y) < 0.32:
						continue

				var geo_score := 120.0 - cut_rad * 92.0 - dist_m * 22.0 - dist_cg * 18.0
				raw_banks.append({
					"tid": tid,
					"pidx": pidx,
					"pocket_kind": p_kind,
					"obj_pos": obj_pos,
					"p_aim": p_aim,
					"axis": axis,
					"wall": wall,
					"dist_cg": dist_cg,
					"dist_m": dist_m,
					"cut_rad": cut_rad,
					"aim_yaw": aim_yaw,
					"geo_score": geo_score,
				})

	raw_banks.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["geo_score"]) > float(b["geo_score"])
	)

	var out: Array[Dictionary] = []
	var expand_factors := (bank_w >= 1.10 or is_deadlock)
	var limit := 5 if expand_factors else 4
	for i in range(mini(raw_banks.size(), limit)):
		var b: Dictionary = raw_banks[i]
		var factors: Array[float] = [k_nom]
		if expand_factors and i < 3:
			factors = [k_nom, k_nom * 0.91, k_nom * 1.09]
		for kf in factors:
			var axis := str(b["axis"])
			var wall := float(b["wall"])
			var obj_pos: Vector2 = b["obj_pos"]
			var p_aim: Vector2 = b["p_aim"]
			var mirrored := Vector2(p_aim.x, wall + (wall - p_aim.y) * kf) if axis == "z" else Vector2(wall + (wall - p_aim.x) * kf, p_aim.y)
			var to_m := mirrored - obj_pos
			var dist_m := to_m.length()
			if dist_m < 0.20:
				continue
			var dir_m := to_m / dist_m
			var ghost := obj_pos - dir_m * (2.0 * _ball_r)
			if absf(ghost.x) > _hx - _ball_r * 0.45 or absf(ghost.y) > _hz - _ball_r * 0.45:
				continue
			var to_g := ghost - cue_pos
			var dist_cg := to_g.length()
			if dist_cg < 0.04:
				continue
			var dir_cg := to_g / dist_cg
			var aim_yaw := atan2(dir_cg.y, dir_cg.x)
			var cut_rad := absf(_angle_diff(aim_yaw, atan2(dir_m.y, dir_m.x)))
			if cut_rad > max_cut + 0.05:
				continue
			var nominal_spd := _scale_speed_for_cloth(
				clampf(2.15 + dist_m * 0.68 + dist_cg * 0.52 + cut_rad * 0.55, 2.35, 4.75),
				aim_yaw,
				_physics_cfg,
				_ball_mass
			)
			var styled_spd := clampf(nominal_spd * clampf(power_bias, 0.92, 1.12), 2.1, 5.1)
			out.append({
				"shot": _make_shot_dict(aim_yaw, styled_spd, 0.0, 0.0, 3.0),
				"target_ball_id": int(b["tid"]),
				"target_pocket_index": int(b["pidx"]),
				"shot_kind": "bank",
				"cut_angle": cut_rad,
				"dist_cg": dist_cg,
				"dist_op": dist_m,
				"nominal_spd": nominal_spd,
				"pocket_kind": str(b["pocket_kind"]),
				"geo_score": float(b["geo_score"]) - absf(kf - k_nom) * 30.0,
			})
	return out


func _build_combo_candidates(cue_pos: Vector2, active_balls: Dictionary, is_deadlock: bool) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if _is_on_eight or _my_target_ids.size() < 2:
		return out

	var bank_w := float(_opponent_style["bank_combo_weight"])
	var power_bias := float(_opponent_style["power_bias"])
	var enhanced := (bank_w >= 1.10 or is_deadlock)
	var max_cut_a := deg_to_rad(60.0 if enhanced else 56.0)
	var max_cut_b := deg_to_rad(52.0 if enhanced else 48.0)
	var max_pair_dist := 1.55 if enhanced else 1.35

	var raw_combos: Array[Dictionary] = []
	for id_a in _my_target_ids:
		if id_a == 8 or not active_balls.has(id_a):
			continue
		var pos_a: Vector2 = active_balls[id_a]
		for id_b in _my_target_ids:
			if id_b == id_a or id_b == 8 or not active_balls.has(id_b):
				continue
			var pos_b: Vector2 = active_balls[id_b]
			if pos_a.distance_to(pos_b) > max_pair_dist:
				continue

			for p in _pockets:
				var pidx := int(p.get("id", 0))
				var p_kind := str(p.get("kind", "corner"))
				var p_aim := _get_pocket_aim_point(p)
				var to_p := p_aim - pos_b
				var dist_bp := to_p.length()
				if dist_bp < 0.04 or dist_bp > 1.75:
					continue
				var dir_bp := to_p / dist_bp
				if p_kind == "side" and absf(dir_bp.y) < 0.28:
					continue

				var ghost_b := pos_b - dir_bp * (2.0 * _ball_r)
				var to_gb := ghost_b - pos_a
				var dist_ab := to_gb.length()
				if dist_ab < 0.015:
					continue
				var dir_ab := to_gb / dist_ab
				var signed_cut_b := _angle_diff(atan2(dir_ab.y, dir_ab.x), atan2(dir_bp.y, dir_bp.x))
				var cut_b := absf(signed_cut_b)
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
				var signed_cut_a := _angle_diff(aim_yaw, atan2(dir_ab.y, dir_ab.x))
				var cut_a := absf(signed_cut_a)
				if cut_a > max_cut_a:
					continue

				if _count_segment_blockers(cue_pos, ghost_a, active_balls, 0, id_a) > 0:
					continue
				if _count_segment_blockers(pos_a, ghost_b, active_balls, id_a, id_b) > 0:
					continue
				if _count_segment_blockers(pos_b, p_aim, active_balls, id_b, id_a) > 0:
					continue

				var geo_score := 125.0 - (cut_a + cut_b) * 82.0 - (dist_cg + dist_ab + dist_bp) * 20.0
				raw_combos.append({
					"id_a": id_a,
					"id_b": id_b,
					"pidx": pidx,
					"pocket_kind": p_kind,
					"aim_yaw": aim_yaw,
					"cut_a": cut_a,
					"cut_b": cut_b,
					"signed_cut_a": signed_cut_a,
					"signed_cut_b": signed_cut_b,
					"dist_cg": dist_cg,
					"dist_ab": dist_ab,
					"dist_bp": dist_bp,
					"geo_score": geo_score,
				})

	raw_combos.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["geo_score"]) > float(b["geo_score"])
	)

	var limit := 4 if enhanced else 3
	for i in range(mini(raw_combos.size(), limit)):
		var c: Dictionary = raw_combos[i]
		var aim_yaw := float(c["aim_yaw"])
		var dist_cg := float(c["dist_cg"])
		var dist_ab := float(c["dist_ab"])
		var dist_bp := float(c["dist_bp"])
		var nominal_spd := _scale_speed_for_cloth(
			clampf(2.05 + (dist_cg + dist_ab + dist_bp) * 0.72, 2.25, 4.55),
			aim_yaw,
			_physics_cfg,
			_ball_mass
		)
		var styled_spd := clampf(nominal_spd * clampf(power_bias, 0.94, 1.12), 2.1, 4.9)

		var yaw_trials: Array[float] = [0.0]
		if enhanced and i < 2:
			# Probe analytical CIT throw compensation for double ball-ball contacts.
			var cit_dir := -signf(float(c["signed_cut_b"])) if absf(float(c["signed_cut_b"])) > 0.04 else -signf(float(c["signed_cut_a"]))
			if absf(cit_dir) < 0.5:
				cit_dir = 1.0
			yaw_trials = [0.0, cit_dir * 0.015, -cit_dir * 0.012]

		for dyaw in yaw_trials:
			out.append({
				"shot": _make_shot_dict(wrapf(aim_yaw + dyaw, -PI, PI), styled_spd, 0.0, 0.0, 3.0),
				"target_ball_id": int(c["id_b"]),
				"target_pocket_index": int(c["pidx"]),
				"shot_kind": "combo",
				"cut_angle": maxf(float(c["cut_a"]), float(c["cut_b"])),
				"combo_cut_b": float(c["cut_b"]),
				"combo_dist_ab": dist_ab,
				"dist_cg": dist_cg,
				"dist_op": dist_ab + dist_bp,
				"nominal_spd": nominal_spd,
				"pocket_kind": str(c["pocket_kind"]),
				"geo_score": float(c["geo_score"]) - absf(dyaw) * 120.0,
			})

	return out


func _build_safety_and_escape_candidates(
	cue_pos: Vector2,
	active_balls: Dictionary,
	allow_safety: bool,
	is_deadlock: bool
) -> Array[Dictionary]:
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

	var unblocked_targets: Array[Dictionary] = []
	for entry in clear_targets:
		if int(entry["blockers"]) == 0:
			unblocked_targets.append(entry)
	var has_direct_hit := not unblocked_targets.is_empty()

	var snooker_w := float(_opponent_style["snooker_weight"])
	var mu_r := maxf(0.008, float(_physics_cfg.get("mu_r", 0.015)))

	# S1: Active Snooker-Behind-Shield candidates (hide cue ball behind blocker relative to opp balls).
	if allow_safety and has_direct_hit:
		var snooker_cands := _generate_snooker_hide_candidates(cue_pos, active_balls, unblocked_targets, mu_r)
		var max_hide := 10 if (snooker_w >= 1.20 or is_deadlock) else 5
		for i in range(mini(snooker_cands.size(), max_hide)):
			out.append(snooker_cands[i])

	# S2: Rail-freeze & separation safeties (drive target to cushion while parking cue far / tight to rail).
	var opp_centroid := _compute_ball_group_centroid(active_balls, _opp_target_ids)
	var max_s2_targets := 3 if (allow_safety and (snooker_w >= 1.15 or is_deadlock)) else 2
	for t_idx in range(mini(unblocked_targets.size(), max_s2_targets)):
		var entry: Dictionary = unblocked_targets[t_idx]
		var tid := int(entry["tid"])
		var obj_pos: Vector2 = entry["pos"]
		var dist := float(entry["dist"])
		var base_yaw := atan2(obj_pos.y - cue_pos.y, obj_pos.x - cue_pos.x)
		var to_obj_dir := Vector2(cos(base_yaw), sin(base_yaw))

		# Solid center push to drive target ball to a rail (guarantees legal contact + cushion).
		var dist_to_rail := _ray_distance_to_cushion(obj_pos, to_obj_dir)
		var push_raw := clampf(sqrt(2.0 * mu_r * 9.81 * (dist + dist_to_rail + 0.35)) * 1.15, 1.75, 3.6)
		var push_spd := _scale_speed_for_cloth(push_raw, base_yaw, _physics_cfg, _ball_mass)
		out.append({
			"shot": _make_shot_dict(base_yaw, push_spd, 0.0, -0.25 if allow_safety else 0.0, 3.0),
			"target_ball_id": tid,
			"target_pocket_index": -1,
			"shot_kind": "safety" if allow_safety else "fallback",
			"cut_angle": 0.0,
			"dist_cg": dist,
			"dist_op": dist_to_rail,
			"nominal_spd": push_spd,
			"pocket_kind": "",
			"geo_score": 48.0 - dist * 8.0,
		})

		if allow_safety:
			# Medium & thin deflection cuts that separate cue ball toward the opposite end / cushion away from opponent.
			var cut_fracs: Array[float] = [1.72]
			if snooker_w >= 1.10 or is_deadlock:
				cut_fracs = [1.55, 1.82]
			for frac in cut_fracs:
				var edge_ang := clampf(asin(clampf((frac * _ball_r) / maxf(dist, 0.08), 0.0, 0.94)), 0.04, 0.48)
				for sgn in [-1.0, 1.0]:
					var graze_yaw := wrapf(base_yaw + float(sgn) * edge_ang, -PI, PI)
					var graze_dir := Vector2(cos(graze_yaw), sin(graze_yaw))
					var ghost_est := obj_pos - graze_dir * (2.0 * _ball_r * clampf(cos(edge_ang), 0.3, 1.0))
					var cue_rail_d := _ray_distance_to_cushion(ghost_est, graze_dir)
					var sep_bonus := 0.0
					if opp_centroid.length_squared() > 1e-6:
						var away_dir := (cue_pos - opp_centroid).normalized()
						sep_bonus = clampf(graze_dir.dot(away_dir), -1.0, 1.0) * 18.0
					# Pick speed so cue ball glides firmly to the rail (ensures legal cushion + rail freeze).
					var raw_g_spd := clampf(sqrt(2.0 * mu_r * 9.81 * (dist + cue_rail_d + 0.22)) * 1.12, 1.55, 3.25)
					var graze_spd := _scale_speed_for_cloth(raw_g_spd, graze_yaw, _physics_cfg, _ball_mass)
					out.append({
						"shot": _make_shot_dict(graze_yaw, graze_spd, 0.0, -0.12, 3.0),
						"target_ball_id": tid,
						"target_pocket_index": -1,
						"shot_kind": "safety",
						"cut_angle": deg_to_rad(50.0),
						"dist_cg": dist,
						"dist_op": cue_rail_d,
						"nominal_spd": graze_spd,
						"pocket_kind": "",
						"geo_score": 55.0 + sep_bonus - dist * 6.0,
					})

			# Cushion-tap safety: if target is near a rail, gently nudge it onto the rail while keeping cue tight/distant.
			var obj_rail_clear := minf(_hx - absf(obj_pos.x), _hz - absf(obj_pos.y))
			if obj_rail_clear < 0.36:
				var soft_spd := _scale_speed_for_cloth(
					clampf(sqrt(2.0 * mu_r * 9.81 * (dist + obj_rail_clear + 0.25)) * 1.25, 1.35, 2.35),
					base_yaw,
					_physics_cfg,
					_ball_mass
				)
				out.append({
					"shot": _make_shot_dict(base_yaw, soft_spd, 0.0, -0.35, 3.0),
					"target_ball_id": tid,
					"target_pocket_index": -1,
					"shot_kind": "safety",
					"cut_angle": 0.0,
					"dist_cg": dist,
					"dist_op": obj_rail_clear,
					"nominal_spd": soft_spd,
					"pocket_kind": "",
					"geo_score": 60.0 - obj_rail_clear * 25.0,
				})

	# S3: 1-cushion kick escapes when fully snookered (or extra rail-hide kicks for defensive masters).
	if not has_direct_hit or (allow_safety and is_deadlock):
		var k_nom := _get_cushion_mirror_factor()
		var kick_rails := [
			{"axis": "z", "val": -_hz + _ball_r},
			{"axis": "z", "val": _hz - _ball_r},
			{"axis": "x", "val": -_hx + _ball_r},
			{"axis": "x", "val": _hx - _ball_r},
		]
		var kick_limit := 14 if not has_direct_hit else 3
		var kick_added := 0
		var angle_fans: Array[float] = [0.0]
		if not has_direct_hit:
			angle_fans = [0.0, -0.012, 0.012, -0.028, 0.028, -0.055, 0.055]
		for entry in clear_targets:
			var tid := int(entry["tid"])
			var obj_pos: Vector2 = entry["pos"]
			for rail in kick_rails:
				var axis := str(rail["axis"])
				var wall := float(rail["val"])
				var mirrored := Vector2(obj_pos.x, wall + (wall - obj_pos.y) * k_nom) if axis == "z" else Vector2(wall + (wall - obj_pos.x) * k_nom, obj_pos.y)
				var to_m := mirrored - cue_pos
				var dist_m := to_m.length()
				if dist_m < 0.20:
					continue
				var dir_m := to_m / dist_m
				var denom := dir_m.y if axis == "z" else dir_m.x
				if absf(denom) < 1e-4:
					continue
				var t_hit := ((wall - cue_pos.y) / denom) if axis == "z" else ((wall - cue_pos.x) / denom)
				if t_hit <= 0.04 or t_hit >= dist_m - 0.04:
					continue
				var bounce_pt := cue_pos + dir_m * t_hit
				if _count_segment_blockers(cue_pos, bounce_pt, active_balls, 0, tid) > 0:
					continue
				if _count_segment_blockers(bounce_pt, obj_pos, active_balls, 0, tid) > 0:
					continue
				var base_kick_yaw := atan2(dir_m.y, dir_m.x)
				var kick_spd := _scale_speed_for_cloth(
					clampf(2.45 + dist_m * 0.72, 2.65, 4.6),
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
						"dist_cg": dist_m,
						"dist_op": 0.0,
						"nominal_spd": kick_spd,
						"pocket_kind": "",
						"geo_score": 32.0 - dist_m * 8.0 - absf(dyaw) * 100.0,
					})
					kick_added += 1
					if kick_added >= kick_limit:
						break
				if kick_added >= kick_limit:
					break
			if kick_added >= kick_limit:
				break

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
			"dist_cg": float(fallback_entry["dist"]),
			"dist_op": 0.0,
			"nominal_spd": 2.8,
			"pocket_kind": "",
			"geo_score": 0.0,
		})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["geo_score"]) > float(b["geo_score"])
	)
	return _deduplicate_candidates(out)


func _generate_snooker_hide_candidates(
	cue_pos: Vector2,
	active_balls: Dictionary,
	unblocked_targets: Array[Dictionary],
	mu_r: float
) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var opp_list: Array[int] = _opp_target_ids.duplicate()
	if opp_list.is_empty():
		return out

	# Prioritize up to 3 most threatening opponent balls (closest to table center/pockets).
	var opp_ranked: Array[Dictionary] = []
	for oid in opp_list:
		if not active_balls.has(oid):
			continue
		var opos: Vector2 = active_balls[oid]
		var min_pd := INF
		for p in _pockets:
			var d := opos.distance_to(_get_pocket_aim_point(p))
			if d < min_pd:
				min_pd = d
		opp_ranked.append({"id": oid, "pos": opos, "pdist": min_pd})
	opp_ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["pdist"]) < float(b["pdist"])
	)
	var key_opps: Array[Dictionary] = []
	for i in range(mini(opp_ranked.size(), 3)):
		key_opps.append(opp_ranked[i])

	# All active non-cue balls are candidate shields (8-ball and neutral/own balls work great).
	var shield_ids: Array[int] = []
	for bid_var in active_balls.keys():
		var bid := int(bid_var)
		if bid > 0:
			shield_ids.append(bid)

	for t_i in range(mini(unblocked_targets.size(), 3)):
		var t_entry: Dictionary = unblocked_targets[t_i]
		var tid := int(t_entry["tid"])
		var t_pos: Vector2 = t_entry["pos"]

		for sid in shield_ids:
			if sid == tid or not active_balls.has(sid):
				continue
			var s_pos: Vector2 = active_balls[sid]

			for o_entry in key_opps:
				var oid := int(o_entry["id"])
				if oid == tid or oid == sid:
					continue
				var o_pos: Vector2 = o_entry["pos"]
				var from_o := s_pos - o_pos
				var dist_os := from_o.length()
				if dist_os < 0.08:
					continue
				var shadow_dir := from_o / dist_os
				var shadow_pt := s_pos + shadow_dir * 0.17
				if absf(shadow_pt.x) > _hx - 0.045 or absf(shadow_pt.y) > _hz - 0.045:
					continue
				if _is_point_occupied(shadow_pt, active_balls, 0, 2.25 * _ball_r):
					continue
				if _count_segment_blockers(shadow_pt, o_pos, active_balls, 0, oid) == 0:
					continue

				# Solve elastic tangent deflection off target ball T toward shadow_pt.
				var to_shadow := shadow_pt - t_pos
				var dist_ts := to_shadow.length()
				if dist_ts < 0.08 or dist_ts > 2.20:
					continue
				var u_want := to_shadow / dist_ts
				var normals := [Vector2(-u_want.y, u_want.x), Vector2(u_want.y, -u_want.x)]

				for n_vec in normals:
					var n: Vector2 = n_vec
					var ghost := t_pos - n * (2.0 * _ball_r)
					if absf(ghost.x) > _hx - _ball_r * 0.45 or absf(ghost.y) > _hz - _ball_r * 0.45:
						continue
					var to_g := ghost - cue_pos
					var dist_cg := to_g.length()
					if dist_cg < 0.04:
						continue
					var dir_cg := to_g / dist_cg
					var cos_cut := dir_cg.dot(n)
					if cos_cut < 0.18 or cos_cut > 0.96:
						continue
					if dir_cg.dot(u_want) <= 0.05:
						continue
					if _count_segment_blockers(cue_pos, ghost, active_balls, 0, tid) > 0:
						continue
					if _count_segment_blockers(ghost, shadow_pt, active_balls, 0, tid) > 0:
						continue

					var sin_cut := sqrt(maxf(0.06, 1.0 - cos_cut * cos_cut))
					var dist_t_rail := _ray_distance_to_cushion(t_pos, n)
					# Speed for cue to rest near shadow_pt AND target ball to hit a rail (legal cushion).
					var v_cue_after := sqrt(2.0 * mu_r * 9.81 * dist_ts)
					var v_imp_hide := v_cue_after / sin_cut
					var v_t_rail := sqrt(2.0 * mu_r * 9.81 * (dist_t_rail + 0.18))
					var v_imp_rail := v_t_rail / maxf(cos_cut, 0.22)
					var v_imp := maxf(v_imp_hide, v_imp_rail * 0.92)
					var raw_spd := clampf(sqrt(v_imp * v_imp + 2.0 * mu_r * 9.81 * dist_cg), 1.30, 4.30)
					var aim_yaw := atan2(dir_cg.y, dir_cg.x)
					var spd := _scale_speed_for_cloth(raw_spd, aim_yaw, _physics_cfg, _ball_mass)

					# Score by how many opponent balls are hidden from shadow_pt and legal rail ease.
					var hidden_count := 0
					for chk_o in key_opps:
						var chk_id := int(chk_o["id"])
						if _count_segment_blockers(shadow_pt, chk_o["pos"], active_balls, 0, chk_id) > 0:
							hidden_count += 1
					var hide_geo := 95.0 + float(hidden_count) * 45.0 - absf(v_imp_hide - v_imp_rail) * 18.0 - dist_t_rail * 14.0
					if sid == 8:
						hide_geo += 14.0

					out.append({
						"shot": _make_shot_dict(aim_yaw, spd, 0.0, -0.18, 3.0),
						"target_ball_id": tid,
						"target_pocket_index": -1,
						"shot_kind": "safety",
						"safety_subkind": "snooker_hide",
						"cut_angle": acos(clampf(cos_cut, -1.0, 1.0)),
						"dist_cg": dist_cg,
						"dist_op": dist_t_rail,
						"nominal_spd": spd,
						"pocket_kind": "",
						"geo_score": hide_geo,
					})
					# If driving T to the rail requires extra pace, also probe a draw-braking variant
					# so the cue ball brakes into shadow_pt instead of overrunning past the shield ball.
					if v_imp_rail > v_imp_hide * 1.15:
						out.append({
							"shot": _make_shot_dict(aim_yaw, spd, 0.0, -0.45, 3.0),
							"target_ball_id": tid,
							"target_pocket_index": -1,
							"shot_kind": "safety",
							"safety_subkind": "snooker_hide_draw",
							"cut_angle": acos(clampf(cos_cut, -1.0, 1.0)),
							"dist_cg": dist_cg,
							"dist_op": dist_t_rail,
							"nominal_spd": spd,
							"pocket_kind": "",
							"geo_score": hide_geo + 4.0,
						})

	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return float(a["geo_score"]) > float(b["geo_score"])
	)
	return out


func _deduplicate_candidates(cands: Array[Dictionary]) -> Array[Dictionary]:
	var kept: Array[Dictionary] = []
	for c in cands:
		var s: Dictionary = c.get("shot", {})
		var yaw := float(s.get("aim_yaw", 0.0))
		var spd := float(s.get("cue_speed_mps", 0.0))
		var ty := float(s.get("tip_y", 0.0))
		var dup := false
		for k in kept:
			var ks: Dictionary = k.get("shot", {})
			if absf(_angle_diff(yaw, float(ks.get("aim_yaw", 0.0)))) < 0.015 \
					and absf(spd - float(ks.get("cue_speed_mps", 0.0))) < 0.25 \
					and absf(ty - float(ks.get("tip_y", 0.0))) < 0.12:
				dup = true
				break
		if not dup:
			kept.append(c)
	return kept


# ---------------------------------------------------------------------------
# Physics simulation & multi-factor scoring
# ---------------------------------------------------------------------------

func _evaluate_candidate(cand: Dictionary) -> void:
	if _bridge == null:
		return

	var shot: Dictionary = (cand["shot"] as Dictionary).duplicate(true)
	if _needs_cue_clearance_check(shot):
		var clr := _bridge.compute_cue_clearance(_eval_state, shot)
		var min_elev := float(clr.get("min_elevation_deg", 0.0))
		shot["elevation_deg"] = maxf(float(shot.get("elevation_deg", 3.0)), maxf(min_elev + 1.2, 4.5))
	else:
		shot["elevation_deg"] = maxf(float(shot.get("elevation_deg", 3.0)), 4.5)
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
	cand["shape_score"] = float(score_info.get("shape_score", 0.0))
	cand["safety_score"] = float(score_info.get("safety_score", 0.0))
	cand["pot_confidence"] = float(score_info.get("pot_confidence", 0.0))
	cand["actual_bank_pot"] = bool(score_info.get("actual_bank_pot", false))
	cand["actual_combo_pot"] = bool(score_info.get("actual_combo_pot", false))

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

	if kind == "bank" or kind == "combo":
		_top_bank_combo.append(cand)
		_top_bank_combo.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return float(a.get("geo_score", -INF)) > float(b.get("geo_score", -INF))
		)
		if _top_bank_combo.size() > 2:
			_top_bank_combo.resize(2)


func _enqueue_top_refinements() -> void:
	if _is_break or _evaluated_count >= _max_total_evals:
		return
	# Protect frame-time budget on heavy multi-ball tables.
	if Time.get_ticks_msec() - _think_start_msec >= 95:
		return

	var remaining_budget := _max_total_evals - _evaluated_count
	var is_tight_pocket := _corner_opening <= 0.083

	# Standard CIT/spin centering refinement on top direct/bank/combo candidates.
	for i in range(mini(_top_evaluated.size(), 2)):
		if remaining_budget < 2:
			break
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
		var kind := str(cand.get("shot_kind", "direct"))
		var step_rad := 0.014 if ((kind == "bank" or kind == "combo") and not bool(cand.get("expected_pot", false))) else 0.005
		for dyaw in [-step_rad, step_rad]:
			var refined := cand.duplicate(true)
			refined["shot"] = _make_shot_dict(wrapf(base_yaw + float(dyaw), -PI, PI), spd, tx, ty, elev)
			refined["is_refinement"] = true
			_candidates.append(refined)
			remaining_budget -= 1

	# Bank/Combo specialist micro-sweep if no clean pot found yet and top bank/combo narrowly missed.
	var bank_w := float(_opponent_style["bank_combo_weight"])
	var has_pot := bool(_best_candidate.get("expected_pot", false))
	if not has_pot and bank_w >= 1.10 and remaining_budget >= 2 and not _top_bank_combo.is_empty():
		var bc: Dictionary = _top_bank_combo[0]
		var shot: Dictionary = bc.get("shot", {})
		if not shot.is_empty():
			var base_yaw := float(shot.get("aim_yaw", 0.0))
			var spd := float(shot.get("cue_speed_mps", shot.get("speed", 2.8)))
			var elev := float(shot.get("elevation_deg", 3.0))
			for dyaw in [-0.022, 0.022]:
				var refined := bc.duplicate(true)
				refined["shot"] = _make_shot_dict(wrapf(base_yaw + float(dyaw), -PI, PI), spd, 0.0, 0.0, elev)
				refined["is_refinement"] = true
				_candidates.append(refined)
				remaining_budget -= 1
				if remaining_budget <= 0:
					break


func _score_simulation(cand: Dictionary, summary: Dictionary, final_state: Dictionary, analysis: Dictionary) -> Dictionary:
	var first_hit := int(analysis["first_hit_ball_id"])
	var scratched := bool(analysis["scratched"])
	var jaw_hits: Array = analysis["jaw_hit_ball_ids"]
	var pre_pocket_banked: Array = analysis.get("pre_pocket_banked_ids", [])
	var combo_pocketed: Array = analysis.get("combo_pocketed_ids", [])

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
		var win_score := 2600.0
		if not jaw_hits.has(8):
			win_score += 140.0
		var cut_rad_8 := float(cand.get("cut_angle", 0.0))
		win_score += (1.0 - clampf(cut_rad_8 / (PI * 0.5), 0.0, 1.0)) * 130.0
		return {
			"score": win_score,
			"expected_pot": true,
			"is_legal": true,
			"pocket_index": ShotEvaluator.get_pocket_for_ball(analysis, 8),
			"pot_ball_id": 8,
			"pot_confidence": 0.95,
			"actual_bank_pot": pre_pocket_banked.has(8),
			"actual_combo_pot": combo_pocketed.has(8),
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

	var aggression := float(_opponent_style["aggression"])
	var power_bias := float(_opponent_style["power_bias"])
	var safety_threshold := float(_opponent_style["safety_threshold"])
	var shape_weight := float(_opponent_style["shape_weight"])
	var snooker_weight := float(_opponent_style["snooker_weight"])
	var bank_combo_weight := float(_opponent_style["bank_combo_weight"])
	var side_pocket_bonus := float(_opponent_style["side_pocket_bonus"])
	var long_pot_bonus := float(_opponent_style["long_pot_bonus"])
	var shot_kind := str(cand.get("shot_kind", "direct"))

	if not my_pots.is_empty():
		var primary_pot := my_pots[0]
		var primary_pocket := ShotEvaluator.get_pocket_for_ball(analysis, primary_pot)
		var actual_bank_pot := (shot_kind == "bank") or pre_pocket_banked.has(primary_pot)
		var actual_combo_pot := (shot_kind == "combo") or (combo_pocketed.has(primary_pot) and primary_pot != first_hit)

		var jaw_penalty := 0.0
		for pid in my_pots:
			if jaw_hits.has(pid):
				jaw_penalty += 55.0

		var cut_rad := float(cand.get("cut_angle", 0.0))
		var cut_ratio := clampf(cut_rad / (PI * 0.5), 0.0, 1.0)
		var dist_cg := float(cand.get("dist_cg", 0.6))
		var dist_op := float(cand.get("dist_op", 0.6))
		var total_dist := dist_cg + dist_op

		# Real-world execution success confidence under physical margin & pocket tightness.
		var pot_conf := 1.0 - pow(cut_ratio, 1.35) * 0.78
		pot_conf *= clampf(1.0 - maxf(0.0, total_dist - 0.75) * 0.18, 0.48, 1.0)
		if jaw_penalty > 0.0:
			pot_conf *= 0.64
		if _corner_opening <= 0.083:
			pot_conf *= (1.0 - cut_ratio * 0.14)
		if actual_bank_pot:
			pot_conf *= 0.54
		elif actual_combo_pot:
			var c_cut_b := float(cand.get("combo_cut_b", cut_rad))
			var c_dist_ab := float(cand.get("combo_dist_ab", 0.5))
			var combo_mult := clampf(0.84 - (c_cut_b / (PI * 0.5)) * 0.42 - c_dist_ab * 0.16, 0.36, 0.84)
			pot_conf *= combo_mult
		pot_conf = clampf(pot_conf, 0.08, 0.98)

		var score := 1280.0 + float(my_pots.size() - 1) * 320.0 - float(opp_pots.size()) * 190.0
		var risk_factor := clampf(1.65 - aggression, 0.55, 1.50)
		score -= jaw_penalty * risk_factor
		if jaw_penalty == 0.0:
			score += 80.0
		score += (1.0 - cut_ratio) * 140.0

		# Aggression and bank/combo appetite.
		if actual_bank_pot or actual_combo_pot:
			score += (bank_combo_weight - 0.70) * 400.0
			score += (aggression - 0.70) * 200.0
		else:
			score += (aggression - 0.70) * 260.0

		# Side-pocket specialist bonus (Su Wanqing: 1.25).
		if primary_pocket == 1 or primary_pocket == 4:
			score += (side_pocket_bonus - 1.0) * 340.0

		# Long-pot specialist bonus (Lin Zixuan: 1.20, Lu Ting: 1.15).
		var long_factor := clampf((total_dist - 0.95) / 1.25, 0.0, 1.0)
		score += (long_pot_bonus - 1.0) * long_factor * 280.0

		# Power-bias speed preference (Huangmao hard power vs Zhou Ye / Wanqing soft touch).
		var shot_dict: Dictionary = cand.get("shot", {})
		var shot_spd := float(shot_dict.get("cue_speed_mps", shot_dict.get("speed", 2.5)))
		var nom_spd := maxf(1.0, float(cand.get("nominal_spd", 2.5)))
		var spd_ratio := clampf(shot_spd / nom_spd, 0.65, 1.55)
		if absf(power_bias - 1.0) > 0.02:
			var align := 1.0 - clampf(absf(spd_ratio - power_bias) / 0.40, 0.0, 1.0)
			score += align * absf(power_bias - 1.0) * 340.0
			if power_bias > 1.08 and spd_ratio > 1.08 and jaw_penalty == 0.0:
				score += (power_bias - 1.0) * 165.0
			elif power_bias < 0.94 and spd_ratio < 0.95:
				score += (1.0 - power_bias) * 145.0

		# Run-out progress bonus.
		var next_my_targets := _extract_targets_from_state(final_state, effective_open, effective_group)
		score += float(maxi(0, 8 - next_my_targets.size())) * 22.0

		# 2-Step Shape Lookahead score (+0 .. +500), scaled by shape_weight.
		# Discount hypothetical next-shot shape when the current shot is low-confidence.
		var eff_threshold := safety_threshold
		if actual_bank_pot or actual_combo_pot:
			eff_threshold = clampf(safety_threshold - (bank_combo_weight - 0.80) * 0.44, 0.05, 0.85)
		var pos_score := 0.0
		if _eff_lookahead >= 1 and not next_my_targets.is_empty():
			pos_score = _evaluate_next_shot_position(
				final_state,
				next_my_targets,
				_eff_lookahead,
				effective_open,
				effective_group
			)
			var shape_conf_scale := 1.0 if pot_conf >= eff_threshold else clampf(pot_conf / maxf(eff_threshold, 0.30), 0.25, 1.0)
			score += pos_score * shape_weight * shape_conf_scale

		# Safety-threshold confidence gating: conservative players refuse risky cuts/banks for snookers.
		if _eff_allow_safety and pot_conf < eff_threshold:
			var deficit := eff_threshold - pot_conf
			score -= deficit * (1200.0 + snooker_weight * 920.0)
			if _eff_lookahead >= 1 and not next_my_targets.is_empty() and pos_score < 110.0:
				score -= (110.0 - pos_score) * snooker_weight * 1.35

		return {
			"score": score,
			"expected_pot": true,
			"is_legal": true,
			"pocket_index": primary_pocket,
			"pot_ball_id": primary_pot,
			"shape_score": pos_score,
			"safety_score": 0.0,
			"pot_confidence": pot_conf,
			"actual_bank_pot": actual_bank_pot,
			"actual_combo_pot": actual_combo_pot,
		}

	# No legal pot, but legal hit + cushion achieved.
	var safe_score := 100.0 - float(opp_pots.size()) * 280.0
	var raw_safety := 0.0
	if _eff_allow_safety:
		var next_opp_targets := _extract_targets_from_state(final_state, _table_open, _opp_group)
		raw_safety = _evaluate_safety_score(final_state, next_opp_targets)
		safe_score += raw_safety * snooker_weight
		if safety_threshold >= 0.40:
			safe_score += (safety_threshold - 0.30) * 760.0
			var lockdown_ramp := clampf((raw_safety - 140.0) / 140.0, 0.0, 1.0)
			safe_score += lockdown_ramp * snooker_weight * 250.0
	else:
		var final_map := _get_active_ball_map(final_state)
		if final_map.has(0):
			var cp: Vector2 = final_map[0]
			safe_score += clampf((_hx - absf(cp.x)) * 20.0, 0.0, 25.0) * maxf(0.15, snooker_weight)

	return {
		"score": safe_score,
		"expected_pot": false,
		"is_legal": true,
		"pocket_index": -1,
		"pot_ball_id": -1,
		"shape_score": 0.0,
		"safety_score": raw_safety,
		"pot_confidence": 0.0,
		"actual_bank_pot": false,
		"actual_combo_pot": false,
	}


# ---------------------------------------------------------------------------
# 2-Step Shape Lookahead Evaluator (Lin Zixuan & Lu Ting)
# ---------------------------------------------------------------------------

func _evaluate_next_shot_position(
	final_state: Dictionary,
	next_targets: Array[int],
	lookahead: int,
	_effective_open: bool = false,
	_effective_group: int = MatchMode.Group.OPEN
) -> float:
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
		var need_step3 := (lookahead >= 2) and (tid != 8)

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
			if absf(ghost.x) > _hx - _ball_r * 0.45 or absf(ghost.y) > _hz - _ball_r * 0.45:
				continue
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

			# Ideal cut curve: clean 0-18 deg shots excel; penalize steep angles sharply.
			var cut_factor := 1.0 - clampf(cut_rad / max_cut, 0.0, 1.0)
			if need_step3:
				var cut_deg := rad_to_deg(cut_rad)
				if cut_deg <= 18.0:
					cut_factor = 1.0 - (cut_deg / 18.0) * 0.04
				else:
					cut_factor = clampf(0.96 - (cut_deg - 18.0) / 52.0, 0.0, 0.96)

			# Ideal cue-to-object standoff: sweet spot 0.26m..0.82m.
			var dist_factor := 1.0
			if dist_cg < 0.22:
				dist_factor = clampf(dist_cg / 0.22, 0.35, 1.0)
			elif dist_cg > 0.80:
				dist_factor = 1.0 - clampf((dist_cg - 0.80) / 1.55, 0.0, 0.85)
			var op_factor := 1.0 - clampf(dist_op / 2.25, 0.0, 1.0)

			var q := cut_factor * 0.48 + dist_factor * 0.28 + op_factor * 0.24

			# Penalize cue ball tucked right in front of another ball along the cue-butt ray.
			var butt_check_pt := cue_pos - dir_cg * 0.22
			if _count_segment_blockers(cue_pos, butt_check_pt, active, 0, tid) > 0:
				q *= 0.72

			# True 2-step analytical lookahead: evaluate natural tangent cue-ball drift to ball 3 / 8-ball.
			if need_step3 and q > 0.28:
				var q3 := _evaluate_step3_continuation(ghost, dir_cg, dir_op, tid, next_targets, active)
				q = q * 0.72 + q3 * 0.28

			if q > best_for_ball:
				best_for_ball = q

		if best_for_ball > 0.24:
			playable_count += 1
		if best_for_ball > best_q:
			second_q = best_q
			best_q = best_for_ball
		elif best_for_ball > second_q:
			second_q = best_for_ball

	# Penalize cue ball frozen against a cushion.
	var rail_clear := minf(_hx - absf(cue_pos.x), _hz - absf(cue_pos.y))
	var rail_bonus := clampf((rail_clear - _ball_r) / 0.14, 0.0, 1.0) * 48.0

	if lookahead == 1:
		return clampf(best_q * 350.0 + rail_bonus, 0.0, 420.0)

	# Lookahead == 2: strong reward for primary 2-step line + backup option + cluster control.
	var centroid := Vector2.ZERO
	var cnt := 0
	for tid in next_targets:
		if active.has(tid):
			centroid += active[tid]
			cnt += 1
	var cluster_bonus := 0.0
	if cnt > 0:
		centroid /= float(cnt)
		cluster_bonus = clampf(1.0 - cue_pos.distance_to(centroid) / 1.85, 0.0, 1.0) * 52.0
	var multi_bonus := second_q * 92.0 + minf(float(playable_count), 3.0) * 14.0
	return clampf(best_q * 315.0 + multi_bonus + cluster_bonus + rail_bonus, 0.0, 500.0)


func _evaluate_step3_continuation(
	ghost_2: Vector2,
	dir_cg2: Vector2,
	dir_op2: Vector2,
	ball2_id: int,
	next_targets: Array[int],
	active: Dictionary
) -> float:
	var step3_ids: Array[int] = []
	for tid in next_targets:
		if tid != ball2_id and active.has(tid):
			step3_ids.append(tid)
	# If ball2 is our last group ball, chain directly onto Black 8!
	if step3_ids.is_empty() and ball2_id != 8 and active.has(8):
		step3_ids.append(8)
	if step3_ids.is_empty():
		return 0.65

	# Predict natural post-Shot-2 cue resting zones along tangent line (stun vs medium drift).
	var tang := dir_cg2 - dir_op2 * dir_cg2.dot(dir_op2)
	var landings: Array[Vector2] = []
	if tang.length() > 0.06:
		var t_dir := tang.normalized()
		landings.append(_clamp_to_table(ghost_2 + t_dir * 0.22))
		landings.append(_clamp_to_table(ghost_2 + t_dir * 0.46))
	else:
		landings.append(_clamp_to_table(ghost_2))
		landings.append(_clamp_to_table(ghost_2 + dir_cg2 * 0.28))

	var best_q3 := 0.0
	var max_cut3 := deg_to_rad(66.0)
	var checked := 0
	for b3 in step3_ids:
		if checked >= 3:
			break
		checked += 1
		var pos3: Vector2 = active[b3]
		for p3 in _pockets:
			var p_aim3 := _get_pocket_aim_point(p3)
			var to_p3 := p_aim3 - pos3
			var dist_op3 := to_p3.length()
			if dist_op3 < 0.04:
				continue
			var dir_op3 := to_p3 / dist_op3
			if str(p3.get("kind", "")) == "side" and absf(dir_op3.y) < 0.28:
				continue
			if _count_segment_blockers_ignore3(pos3, p_aim3, active, 0, ball2_id, b3) > 0:
				continue
			var ghost3 := pos3 - dir_op3 * (2.0 * _ball_r)
			for c2 in landings:
				var to_g3 := ghost3 - c2
				var d_cg3 := to_g3.length()
				if d_cg3 < 0.06:
					continue
				var dir_cg3 := to_g3 / d_cg3
				var cut3 := absf(_angle_diff(atan2(dir_cg3.y, dir_cg3.x), atan2(dir_op3.y, dir_op3.x)))
				if cut3 > max_cut3:
					continue
				if _count_segment_blockers_ignore3(c2, ghost3, active, 0, ball2_id, b3) > 0:
					continue
				var q3 := (1.0 - cut3 / max_cut3) * 0.62 + (1.0 - clampf((d_cg3 + dist_op3) / 2.6, 0.0, 1.0)) * 0.38
				if q3 > best_q3:
					best_q3 = q3
	return best_q3


# ---------------------------------------------------------------------------
# Snooker Safety Evaluator (Zhou Ye & Lu Ting)
# ---------------------------------------------------------------------------

func _evaluate_safety_score(final_state: Dictionary, opp_targets: Array[int]) -> float:
	var active := _get_active_ball_map(final_state)
	if not active.has(0) or opp_targets.is_empty():
		return 0.0
	var cue_pos: Vector2 = active[0]
	var max_cut := deg_to_rad(72.0)

	var best_opp_pot_ease := 0.0
	var opp_playable_pots := 0
	var center_visible_count := 0
	var edge_visible_count := 0
	var total_checked := 0
	var min_dist_to_opp := INF

	for tid in opp_targets:
		if not active.has(tid):
			continue
		total_checked += 1
		var obj_pos: Vector2 = active[tid]
		var to_obj := obj_pos - cue_pos
		var d_co := to_obj.length()
		if d_co < min_dist_to_opp:
			min_dist_to_opp = d_co

		var center_clear := (_count_segment_blockers(cue_pos, obj_pos, active, 0, tid) == 0)
		if center_clear:
			center_visible_count += 1
			edge_visible_count += 1
		elif d_co > 0.05:
			# Check both left & right grazing edges to distinguish complete full-ball snookers.
			var dir_co := to_obj / d_co
			var perp := Vector2(-dir_co.y, dir_co.x)
			var left_clear := (_count_segment_blockers(cue_pos, obj_pos + perp * (_ball_r * 0.90), active, 0, tid) == 0)
			var right_clear := (_count_segment_blockers(cue_pos, obj_pos - perp * (_ball_r * 0.90), active, 0, tid) == 0)
			if left_clear or right_clear:
				edge_visible_count += 1

		for p in _pockets:
			var p_aim := _get_pocket_aim_point(p)
			var to_p := p_aim - obj_pos
			var dist_op := to_p.length()
			if dist_op < 0.04:
				continue
			var dir_op := to_p / dist_op
			if str(p.get("kind", "")) == "side" and absf(dir_op.y) < 0.24:
				continue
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
			if ease > 0.22:
				opp_playable_pots += 1
			if ease > best_opp_pot_ease:
				best_opp_pot_ease = ease

	if total_checked == 0:
		return 0.0

	var score := 0.0
	# Complete full-ball snooker (zero center AND zero edge lines): maximum defensive jackpot!
	if edge_visible_count == 0:
		score += 245.0
	elif center_visible_count == 0:
		# Center blocked, at most a sliver edge visible.
		score += 185.0
	else:
		var blocked_ratio := float(total_checked - center_visible_count) / float(total_checked)
		score += blocked_ratio * 65.0

	# Deny clean potting angles to the opponent.
	score += (1.0 - clampf(best_opp_pot_ease, 0.0, 1.0)) * 155.0
	if opp_playable_pots == 0:
		score += 48.0

	# Long separation distance makes even open shots much harder.
	if min_dist_to_opp < INF:
		score += clampf(min_dist_to_opp / 1.85, 0.0, 1.0) * 45.0

	# Cushion-freeze bonus: parking cue ball tight against a rail restricts bridge & spin.
	var rail_clear := minf(_hx - absf(cue_pos.x), _hz - absf(cue_pos.y))
	if rail_clear < 0.095 and best_opp_pot_ease < 0.55:
		var tight_factor := clampf((0.095 - rail_clear) / 0.065, 0.0, 1.0)
		score += tight_factor * 42.0

	return clampf(score, 0.0, 480.0)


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
			"shape_score": 0.0,
			"safety_score": 0.0,
			"pot_confidence": 0.0,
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
	if expected_pot:
		if bool(_best_candidate.get("actual_bank_pot", false)):
			shot_kind = "bank"
		elif bool(_best_candidate.get("actual_combo_pot", false)):
			shot_kind = "combo"
		elif shot_kind == "safety" or shot_kind == "fallback":
			shot_kind = "direct"
	elif shot_kind != "break" and shot_kind != "safety" and shot_kind != "fallback":
		shot_kind = "safety" if _eff_allow_safety else "fallback"

	var shot_intent := _classify_shot_intent(_best_candidate, shot_kind, expected_pot, ideal_shot, cut_angle)
	var noisy_shot := _apply_execution_noise(ideal_shot, cut_angle, shot_kind, bool(_best_candidate.get("is_legal", false)))
	var think_ms := maxi(0, Time.get_ticks_msec() - _think_start_msec)

	_result = {
		"shot_input": noisy_shot,
		"ideal_shot_input": ideal_shot,
		"ball_in_hand_pos": _ball_in_hand_pos,
		"used_ball_in_hand": _used_ball_in_hand,
		"updated_state": _eval_state.duplicate(true),
		"target_ball_id": target_ball_id,
		"target_pocket_index": target_pocket_idx,
		"shot_kind": shot_kind,
		"shot_intent": shot_intent,
		"plan_summary": _build_plan_summary(shot_kind, shot_intent, target_ball_id, target_pocket_idx),
		"expected_pot": expected_pot,
		"expected_shape_score": float(_best_candidate.get("shape_score", 0.0)),
		"expected_safety_score": float(_best_candidate.get("safety_score", 0.0)),
		"expected_pot_confidence": float(_best_candidate.get("pot_confidence", 0.0)),
		"evaluated_count": _evaluated_count,
		"think_time_ms": think_ms,
		"physics_revision_seq": _think_physics_revision_seq,
		"invalidated_by_revision": _invalidated_by_revision,
		"style_profile": _style_profile.duplicate(true),
		"opponent_style": _opponent_style.duplicate(true),
	}


func _classify_shot_intent(
	cand: Dictionary,
	shot_kind: String,
	expected_pot: bool,
	ideal_shot: Dictionary,
	cut_angle: float
) -> String:
	if _is_break or shot_kind == "break":
		return "break"
	if expected_pot:
		if shot_kind == "bank":
			return "bank_shot"
		if shot_kind == "combo":
			return "combo_shot"

		var spd := float(ideal_shot.get("cue_speed_mps", ideal_shot.get("speed", 2.5)))
		var nom_spd := maxf(1.0, float(cand.get("nominal_spd", 2.5)))
		var spd_ratio := spd / nom_spd
		var tx := absf(float(ideal_shot.get("tip_x", 0.0)))
		var ty := absf(float(ideal_shot.get("tip_y", 0.0)))
		var cut_deg := rad_to_deg(cut_angle)
		var shape_w := float(_opponent_style["shape_weight"])
		var power_bias := float(_opponent_style["power_bias"])
		var shape_score := float(cand.get("shape_score", 0.0))

		# High-precision position-play intent when shape lookahead drove spin/speed selection.
		if shape_w >= 1.10 and shape_score >= 165.0 and (tx >= 0.14 or ty >= 0.18 or spd_ratio <= 0.94 or shape_score >= 280.0):
			return "shape_play"
		# Power-cut intent for high-velocity / aggressive cut attacks.
		if (power_bias >= 1.10 and spd_ratio >= 1.06) or (spd >= 3.35 and cut_deg >= 20.0) or (spd >= 3.90):
			return "power_cut"
		if shape_w >= 0.70 and shape_score >= 240.0 and (tx >= 0.18 or ty >= 0.25):
			return "shape_play"
		return "direct_pot"

	# Non-potting shots: distinguish intentional snooker safety vs aggressive power attempt.
	var snooker_w := float(_opponent_style["snooker_weight"])
	var power_bias := float(_opponent_style["power_bias"])
	var aggression := float(_opponent_style["aggression"])
	var safety_score := float(cand.get("safety_score", 0.0))
	if shot_kind == "safety" or safety_score >= 140.0 or snooker_w >= 0.35:
		return "snooker_safety"
	if power_bias >= 1.10 and aggression >= 0.80:
		return "power_cut"
	return "snooker_safety"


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
	var min_spd_mult := 0.94 if is_defensive else 0.45
	var max_spd_mult := 1.14 if is_defensive else 1.35
	var spd_mult := clampf(1.0 + _rand_gaussian() * speed_rel_sigma * noise_scale, min_spd_mult, max_spd_mult)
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

	# For safety/fallback shots that legally contacted a ball, prevent noise from causing a whiff foul.
	if is_defensive and ideal_was_legal and _bridge != null:
		var preview := _bridge.preview_shot(_eval_state, out_shot, 1.5, "ai")
		var first_id := int(preview.get("first_contact_ball_id", -1))
		var valid_contact := first_id > 0 and ((_table_open and first_id != 8) or _my_target_ids.has(first_id))
		if not valid_contact:
			out_shot = _make_shot_dict(wrapf(ideal_yaw + yaw_delta * 0.25, -PI, PI), maxf(out_spd, ideal_spd), out_tx * 0.5, out_ty * 0.5, ideal_elev)

	if _bridge != null:
		var clr := _bridge.compute_cue_clearance(_eval_state, out_shot)
		var min_elev := float(clr.get("min_elevation_deg", 0.0))
		out_shot["elevation_deg"] = maxf(float(out_shot.get("elevation_deg", 3.0)), maxf(min_elev + 1.2, 4.5))

	return out_shot


func _build_plan_summary(shot_kind: String, shot_intent: String, target_ball_id: int, pocket_idx: int) -> String:
	var ball_txt := "黑八" if target_ball_id == 8 else (" %d 号球" % target_ball_id if target_ball_id > 0 else "目标球")
	var pocket_txt := POCKET_NAMES[pocket_idx] if (pocket_idx >= 0 and pocket_idx < POCKET_NAMES.size()) else ""
	match shot_intent:
		"break":
			return "全力冲球开局"
		"bank_shot":
			if not pocket_txt.is_empty():
				return "一库翻袋攻%s" % pocket_txt
			return "尝试一库翻袋"
		"combo_shot":
			if not pocket_txt.is_empty():
				return "借力传球攻%s" % pocket_txt
			return "借力组合传球"
		"snooker_safety":
			return "贴库藏球做斯诺克"
		"shape_play":
			if not pocket_txt.is_empty():
				return "精准控力叫位攻%s%s" % [ball_txt, pocket_txt]
			return "精准控力叫位进攻"
		"power_cut":
			if not pocket_txt.is_empty():
				return "大力强攻%s%s" % [ball_txt, pocket_txt]
			return "大力强攻%s" % ball_txt
		_:
			if shot_kind == "direct":
				if not pocket_txt.is_empty():
					return "直攻%s%s" % [ball_txt, pocket_txt]
				return "直攻%s" % ball_txt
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


func _needs_cue_clearance_check(shot: Dictionary) -> bool:
	if not _active_ball_map_cache.has(0):
		return true
	var cue_pos: Vector2 = _active_ball_map_cache[0]
	var rail_clear := minf(_hx - absf(cue_pos.x), _hz - absf(cue_pos.y))
	if rail_clear < 0.09:
		return true
	var yaw := float(shot.get("aim_yaw", 0.0))
	var back_dir := Vector2(-cos(yaw), -sin(yaw))
	var seg_a := cue_pos + back_dir * 0.03
	var seg_b := cue_pos + back_dir * 1.45
	var ab := seg_b - seg_a
	var l2 := ab.length_squared()
	var env_sq := 0.11 * 0.11
	for bid_var in _active_ball_map_cache.keys():
		var bid := int(bid_var)
		if bid == 0:
			continue
		var bp: Vector2 = _active_ball_map_cache[bid]
		var t := clampf((bp - seg_a).dot(ab) / l2, 0.0, 1.0)
		if bp.distance_squared_to(seg_a + ab * t) < env_sq:
			return true
	return false


func _clamp_to_table(pt: Vector2) -> Vector2:
	var mx := _hx - _ball_r - 0.01
	var mz := _hz - _ball_r - 0.01
	return Vector2(clampf(pt.x, -mx, mx), clampf(pt.y, -mz, mz))


func _compute_ball_group_centroid(active_balls: Dictionary, ids: Array[int]) -> Vector2:
	var sum := Vector2.ZERO
	var cnt := 0
	for bid in ids:
		if active_balls.has(bid):
			sum += active_balls[bid]
			cnt += 1
	return (sum / float(cnt)) if cnt > 0 else Vector2.ZERO


func _is_point_occupied(pt: Vector2, active_balls: Dictionary, ignore_id: int, min_dist: float) -> bool:
	var min_sq := min_dist * min_dist
	for bid_var in active_balls.keys():
		var bid := int(bid_var)
		if bid == ignore_id:
			continue
		var bp: Vector2 = active_balls[bid]
		if pt.distance_squared_to(bp) < min_sq:
			return true
	return false


func _ray_distance_to_cushion(origin: Vector2, dir: Vector2) -> float:
	var max_x := _hx - _ball_r
	var max_z := _hz - _ball_r
	var best_t := 3.0
	if absf(dir.x) > 1e-5:
		var wall_x := max_x if dir.x > 0.0 else -max_x
		var tx := (wall_x - origin.x) / dir.x
		if tx > 0.0 and tx < best_t:
			best_t = tx
	if absf(dir.y) > 1e-5:
		var wall_z := max_z if dir.y > 0.0 else -max_z
		var tz := (wall_z - origin.y) / dir.y
		if tz > 0.0 and tz < best_t:
			best_t = tz
	return clampf(best_t, 0.02, 3.0)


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


func _count_segment_blockers_ignore3(
	a: Vector2,
	b: Vector2,
	active_balls: Dictionary,
	ignore_a: int,
	ignore_b: int,
	ignore_c: int
) -> int:
	var ab := b - a
	var ab_len_sq := ab.length_squared()
	if ab_len_sq < 1e-8:
		return 0
	var clearance := 2.0 * _ball_r * 0.96
	var clearance_sq := clearance * clearance
	var count := 0
	for bid_var in active_balls.keys():
		var bid := int(bid_var)
		if bid == ignore_a or bid == ignore_b or bid == ignore_c:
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
