class_name BestShotTracker
extends RefCounted

## Independent deep-copied best-shot snapshot tracker across multi-frame series
## (Tour, Custom PVE, Ghost Certified/Daily). Keeps the single highest-value legal
## potting shot of the current match/run completely isolated from live state mutations
## and sandbox entry/exit cycles.

const CALLOUT_RARITY_WEIGHTS := {
	"multi_bank": 1400.0,
	"masse": 1300.0,
	"carom": 950.0,
	"combo": 900.0,
	"bank": 850.0,
	"jaw_rattle": 520.0,
	"break_pot": 480.0,
	"clean_swish": 420.0,
	"jaw_kiss": 340.0,
}

var record: Dictionary = {}


func reset() -> void:
	record = {}


func has_record() -> bool:
	return not record.is_empty()


func get_record() -> Dictionary:
	return record.duplicate(true)


static func get_callout_rarity_weight(callout_type: String) -> float:
	var key := callout_type.strip_edges().to_lower()
	if CALLOUT_RARITY_WEIGHTS.has(key):
		return float(CALLOUT_RARITY_WEIGHTS[key])
	return 300.0


static func compute_weighted_score(callout_type: String, base_score: float = 0.0) -> float:
	return maxf(0.0, base_score) + get_callout_rarity_weight(callout_type)


func consider_shot(candidate: Dictionary) -> bool:
	if candidate.is_empty():
		return false

	# Reject fouls, scratches, sandbox, replays, AI shots, and non-potting strokes.
	if bool(candidate.get("is_foul", false)) or bool(candidate.get("scratched", false)):
		return false
	if bool(candidate.get("is_sandbox", false)) \
			or bool(candidate.get("is_replay", false)) \
			or bool(candidate.get("is_ai_shot", false)):
		return false
	if candidate.has("is_legal_pot") and not bool(candidate.get("is_legal_pot", true)):
		return false
	if candidate.has("pots_count") and int(candidate.get("pots_count", 1)) <= 0:
		return false

	var match_id := str(candidate.get("match_id", "")).strip_edges()
	var frame_index := int(candidate.get("frame_index", 0))
	var shot_index := int(candidate.get("shot_index", 0))
	var physics_revision := str(candidate.get("physics_revision", "")).strip_edges()
	var callout_type := str(candidate.get("callout_type", "")).strip_edges().to_lower()
	var callout_label := str(candidate.get("callout_label", "")).strip_edges()
	var table_id := str(candidate.get("table_id", "")).strip_edges()
	var cue_id := str(candidate.get("cue_id", "")).strip_edges()
	var tip_id := str(candidate.get("tip_id", "")).strip_edges()

	if match_id.is_empty() or frame_index <= 0 or shot_index <= 0:
		return false
	if physics_revision.is_empty() or callout_type.is_empty() or callout_type == "scratch":
		return false
	if table_id.is_empty() or cue_id.is_empty() or tip_id.is_empty():
		return false

	var pre_state_var: Variant = candidate.get("pre_shot_state", null)
	var exec_shot_var: Variant = candidate.get("executed_shot", null)
	var phys_prof_var: Variant = candidate.get("physics_profile", null)
	if not (pre_state_var is Dictionary) or (pre_state_var as Dictionary).is_empty() \
			or not (pre_state_var as Dictionary).has("balls"):
		return false
	if not (exec_shot_var is Dictionary) or (exec_shot_var as Dictionary).is_empty():
		return false
	if not (phys_prof_var is Dictionary) or (phys_prof_var as Dictionary).is_empty():
		return false

	var raw_score := float(candidate.get("score", 0.0))
	var weighted_score := raw_score if bool(candidate.get("score_is_weighted", false)) \
		else compute_weighted_score(callout_type, raw_score)

	if has_record():
		var current_best := float(record.get("score", -INF))
		if weighted_score <= current_best:
			return false

	record = {
		"match_id": match_id,
		"frame_index": frame_index,
		"shot_index": shot_index,
		"pre_shot_state": (pre_state_var as Dictionary).duplicate(true),
		"executed_shot": (exec_shot_var as Dictionary).duplicate(true),
		"physics_profile": (phys_prof_var as Dictionary).duplicate(true),
		"physics_revision": physics_revision,
		"callout_type": callout_type,
		"callout_label": callout_label if not callout_label.is_empty() else callout_type,
		"raw_score": raw_score,
		"score": weighted_score,
		"table_id": table_id,
		"cue_id": cue_id,
		"tip_id": tip_id,
	}
	return true


func export_snapshot() -> Dictionary:
	return {
		"has_record": has_record(),
		"record": record.duplicate(true),
	}


func restore_snapshot(snap: Dictionary) -> void:
	if snap.is_empty():
		record = {}
		return
	if snap.has("record"):
		var has_rec := bool(snap.get("has_record", true))
		var rec_var: Variant = snap.get("record", {})
		if has_rec and rec_var is Dictionary and not (rec_var as Dictionary).is_empty():
			record = (rec_var as Dictionary).duplicate(true)
		else:
			record = {}
		return
	# Support direct record dictionary restore as well.
	if snap.has("match_id") and snap.has("pre_shot_state"):
		record = snap.duplicate(true)
	else:
		record = {}
