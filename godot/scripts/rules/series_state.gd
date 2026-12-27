class_name SeriesState
extends RefCounted

## Pure multi-frame race-to-N series state machine (Race to 1..5).
## Enforces idempotent frame completion, strict alternating-break calculation,
## clean stage transitions (PLAYING -> FRAME_RESULT -> PLAYING -> MATCH_RESULT),
## and full deep-copy serialization for sandbox snapshot/restore.

enum MatchStage {
	PLAYING = 0,
	FRAME_RESULT = 1,
	MATCH_RESULT = 2,
	ABORTED = 3,
}

var match_id: String = ""
var stage: int = MatchStage.PLAYING
var race_to: int = 1
var alternate_break: bool = true
var first_breaker_side: int = 0
var frame_index: int = 1
var player_frames: int = 0
var ai_frames: int = 0
var last_frame_winner_side: int = -1
var last_frame_win_reason: String = ""
var match_winner_side: int = -1
var match_win_reason: String = ""
var frame_history: Array[Dictionary] = []


func _init() -> void:
	reset_series(1, 0, true)


func reset_series(
	p_race_to: int,
	p_first_breaker: int,
	p_alternate_break: bool = true,
	p_match_id: String = ""
) -> void:
	race_to = clampi(p_race_to, 1, 5)
	first_breaker_side = 1 if p_first_breaker == 1 else 0
	alternate_break = p_alternate_break
	var clean_id := p_match_id.strip_edges()
	match_id = clean_id if not clean_id.is_empty() else ("m_%x_%x" % [Time.get_ticks_usec(), randi()])
	stage = MatchStage.PLAYING
	frame_index = 1
	player_frames = 0
	ai_frames = 0
	last_frame_winner_side = -1
	last_frame_win_reason = ""
	match_winner_side = -1
	match_win_reason = ""
	frame_history.clear()


func compute_breaker_for_frame(f_idx: int) -> int:
	if not alternate_break:
		return first_breaker_side
	return (first_breaker_side + (maxi(1, f_idx) - 1)) % 2


func record_frame_finish(frame_winner: int, reason: String, meta: Dictionary = {}) -> int:
	if stage != MatchStage.PLAYING:
		return stage

	var win_side := 1 if frame_winner == 1 else 0
	if win_side == 0:
		player_frames += 1
	else:
		ai_frames += 1

	last_frame_winner_side = win_side
	last_frame_win_reason = reason

	frame_history.append({
		"frame_index": frame_index,
		"breaker_side": compute_breaker_for_frame(frame_index),
		"winner_side": win_side,
		"reason": reason,
		"player_frames_after": player_frames,
		"ai_frames_after": ai_frames,
		"meta": meta.duplicate(true),
	})

	if player_frames >= race_to or ai_frames >= race_to:
		stage = MatchStage.MATCH_RESULT
		match_winner_side = win_side
		match_win_reason = reason
	else:
		stage = MatchStage.FRAME_RESULT

	return stage


func can_advance_frame() -> bool:
	return stage == MatchStage.FRAME_RESULT


func advance_frame() -> bool:
	if stage != MatchStage.FRAME_RESULT:
		return false
	frame_index += 1
	stage = MatchStage.PLAYING
	return true


func abort(reason: String = "") -> void:
	stage = MatchStage.ABORTED
	if not reason.is_empty() and match_win_reason.is_empty():
		match_win_reason = reason


func is_playing() -> bool:
	return stage == MatchStage.PLAYING


func is_frame_result() -> bool:
	return stage == MatchStage.FRAME_RESULT


func is_match_result() -> bool:
	return stage == MatchStage.MATCH_RESULT


func is_aborted() -> bool:
	return stage == MatchStage.ABORTED


func to_dict() -> Dictionary:
	var hist_copy: Array[Dictionary] = []
	for item in frame_history:
		hist_copy.append(item.duplicate(true))
	return {
		"match_id": match_id,
		"stage": stage,
		"race_to": race_to,
		"alternate_break": alternate_break,
		"first_breaker_side": first_breaker_side,
		"frame_index": frame_index,
		"player_frames": player_frames,
		"ai_frames": ai_frames,
		"last_frame_winner_side": last_frame_winner_side,
		"last_frame_win_reason": last_frame_win_reason,
		"match_winner_side": match_winner_side,
		"match_win_reason": match_win_reason,
		"frame_history": hist_copy,
	}


func from_dict(d: Dictionary) -> void:
	if d.is_empty():
		return
	match_id = str(d.get("match_id", match_id))
	var raw_stage := int(d.get("stage", MatchStage.PLAYING))
	stage = clampi(raw_stage, MatchStage.PLAYING, MatchStage.ABORTED)
	race_to = clampi(int(d.get("race_to", 1)), 1, 5)
	alternate_break = bool(d.get("alternate_break", true))
	first_breaker_side = 1 if int(d.get("first_breaker_side", 0)) == 1 else 0
	frame_index = maxi(1, int(d.get("frame_index", 1)))
	player_frames = maxi(0, int(d.get("player_frames", 0)))
	ai_frames = maxi(0, int(d.get("ai_frames", 0)))
	last_frame_winner_side = int(d.get("last_frame_winner_side", -1))
	last_frame_win_reason = str(d.get("last_frame_win_reason", ""))
	match_winner_side = int(d.get("match_winner_side", -1))
	match_win_reason = str(d.get("match_win_reason", ""))
	frame_history.clear()
	var raw_hist: Variant = d.get("frame_history", [])
	if raw_hist is Array:
		for item in (raw_hist as Array):
			if item is Dictionary:
				frame_history.append((item as Dictionary).duplicate(true))
