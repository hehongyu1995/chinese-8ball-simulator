class_name ProgressStore
extends RefCounted

## Persistent atomic idempotent JSON store (v3) for Academy stars, PVE/PVP stats,
## tour progression, career stats, 9-kind callout codex, ghost placeholders,
## peak rank tier, equipped title, and per-station loadouts.
## Defaults to user://academy_progress.json; tests may supply an isolated path.

const DEFAULT_PATH := "user://academy_progress.json"
const SAVE_VERSION := 3
const PVE_DIFFICULTIES := ["easy", "medium", "hard"]
const MAX_SETTLED_EVENT_KEYS := 512
const CALLOUT_KINDS: Array[String] = [
	"clean_swish",
	"jaw_kiss",
	"jaw_rattle",
	"bank",
	"multi_bank",
	"combo",
	"carom",
	"masse",
	"break_pot",
]

var file_path: String = DEFAULT_PATH
var _stars_by_stage: Dictionary = {}
var _pve_stats: Dictionary = {}
var _pvp_stats: Dictionary = {"wins": 0, "losses": 0}
var _player_name: String = ""
var _master_cleared_stages: Dictionary = {}
var _miss_stats: Dictionary = {}
var _sandbox_mastered_count: int = 0
# v3 fields
var _settled_event_keys: Array[String] = []
var _settled_lookup: Dictionary = {}
var _tour_clears: Dictionary = {}
var _career_stats: Dictionary = {}
var _callout_codex: Dictionary = {}
var _ghost_records: Dictionary = {}
var _daily_ghost: Dictionary = {}
var _peak_rank_tier: int = 1
var _equipped_title: String = ""
var _station_last_loadout: Dictionary = {}
var _tour_briefing_seen: Dictionary = {}
var _neon_rush: Dictionary = {}


func _init(custom_path: String = DEFAULT_PATH) -> void:
	file_path = custom_path
	_reset_pve_stats()
	_reset_pvp_state()
	_reset_v2_state()
	_reset_v3_state()
	load_progress()


func _reset_pve_stats() -> void:
	_pve_stats.clear()
	for diff in PVE_DIFFICULTIES:
		_pve_stats[diff] = {"wins": 0, "losses": 0}


func _reset_pvp_state() -> void:
	_pvp_stats = {"wins": 0, "losses": 0}
	_player_name = ""


func _reset_v2_state() -> void:
	_master_cleared_stages.clear()
	_miss_stats.clear()
	_sandbox_mastered_count = 0


func _default_career_stats() -> Dictionary:
	return {
		"total_shots": 0,
		"pot_shots": 0,
		"total_pots": 0,
		"break_shots": 0,
		"total_fouls": 0,
		"best_streak": 0,
		"break_and_runs": 0,
		"run_outs": 0,
		"full_run_outs": 0,
	}


const DAILY_GHOST_STATUSES: Array[String] = [
	"not_started",
	"in_progress",
	"completed",
	"abandoned",
]
const MAX_GHOST_RECENT_RESULTS := 10
const MAX_NEON_RUSH_HISTORY := 10
const NEON_RUSH_RANKS: Array[String] = ["C", "B", "A", "S", "S+"]


func _default_neon_rush() -> Dictionary:
	var empty_history: Array[Dictionary] = []
	return {
		"best_score": 0,
		"best_rank": "",
		"best_pots": 0,
		"best_racks_cleared": 0,
		"best_streak": 0,
		"games_played": 0,
		"history": empty_history,
	}


static func _neon_rush_rank_tier(rank: String) -> int:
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


static func _sanitize_neon_rush_rank(raw: Variant, allow_empty: bool = false) -> String:
	var r := str(raw).strip_edges().to_upper()
	if NEON_RUSH_RANKS.has(r):
		return r
	return "" if allow_empty else "C"


static func _compute_neon_rush_rank_fallback(total_score: int, racks_cleared: int) -> String:
	if total_score >= 3800 and racks_cleared >= 2:
		return "S+"
	if total_score >= 2500:
		return "S"
	if total_score >= 1500:
		return "A"
	if total_score >= 800:
		return "B"
	return "C"


func _sanitize_neon_rush_history_entry(raw: Dictionary) -> Dictionary:
	var score_val := maxi(0, int(raw.get("score", 0)))
	var racks_val := maxi(0, int(raw.get("racks_cleared", 0)))
	var rank_raw := str(raw.get("rank", "")).strip_edges().to_upper()
	var rank_val := rank_raw if NEON_RUSH_RANKS.has(rank_raw) else _compute_neon_rush_rank_fallback(score_val, racks_val)
	return {
		"run_id": str(raw.get("run_id", "")).strip_edges(),
		"score": score_val,
		"rank": rank_val,
		"pots": maxi(0, int(raw.get("pots", raw.get("pots_total", 0)))),
		"racks_cleared": racks_val,
		"max_streak": maxi(0, int(raw.get("max_streak", raw.get("best_streak", 0)))),
		"trick_shots": maxi(0, int(raw.get("trick_shots", raw.get("trick_shots_total", 0)))),
		"fouls": maxi(0, int(raw.get("fouls", raw.get("fouls_total", 0)))),
		"shots": maxi(0, int(raw.get("shots", raw.get("shots_total", 0)))),
		"table_id": str(raw.get("table_id", EquipmentCatalog.DEFAULT_TABLE_ID)).strip_edges(),
		"timestamp_unix": maxi(0, int(raw.get("timestamp_unix", raw.get("finished_at_unix", 0)))),
	}


func _sanitize_neon_rush(raw: Dictionary) -> Dictionary:
	var hist: Array[Dictionary] = []
	var raw_hist: Variant = raw.get("history", [])
	if raw_hist is Array:
		for item in (raw_hist as Array):
			if item is Dictionary:
				hist.append(_sanitize_neon_rush_history_entry(item as Dictionary))
				if hist.size() >= MAX_NEON_RUSH_HISTORY:
					break
	return {
		"best_score": maxi(0, int(raw.get("best_score", 0))),
		"best_rank": _sanitize_neon_rush_rank(raw.get("best_rank", ""), true),
		"best_pots": maxi(0, int(raw.get("best_pots", 0))),
		"best_racks_cleared": maxi(0, int(raw.get("best_racks_cleared", 0))),
		"best_streak": maxi(0, int(raw.get("best_streak", 0))),
		"games_played": maxi(0, int(raw.get("games_played", 0))),
		"history": hist,
	}


func _default_daily_ghost() -> Dictionary:
	return {
		"last_date": "",
		"first_try_done": false,
		"first_try_won": false,
		"first_try_status": "not_started",
		"first_try_frames_won": 0,
		"first_try_frames_lost": 0,
		"first_try_best_cleared": 0,
		"first_try_resume_snapshot": {},
		"best_shots": 0,
		"best_won": false,
		"best_frames_won": 0,
		"best_frames_lost": 0,
		"best_cleared": 0,
		"best_attempts": 0,
		"streak_days": 0,
		"completed_days": 0,
		"last_win_date": "",
	}


func _default_tour_record() -> Dictionary:
	return {
		"cleared": false,
		"wins": 0,
		"attempts": 0,
		"best_margin": 0,
		"no_top_down_clear": false,
		"pro_none_clear": false,
		"realistic_stroke_clear": false,
		"rules_revision": 1,
	}


func _default_ghost_record() -> Dictionary:
	var empty_tables: Array[String] = []
	var empty_hard: Array[String] = []
	var empty_recent: Array = []
	return {
		"certified": false,
		"best_for": 0,
		"best_against": 0,
		"tables_cleared": empty_tables,
		"pro_none_clear": false,
		"realistic_stroke_clear": false,
		"sight_line_or_harder_tables": empty_hard,
		"best_cleared": 0,
		"total_frames": 0,
		"won_frames": 0,
		"recent_10_results": empty_recent,
		"fail_ball_hist": {},
	}


func _sanitize_ghost_recent(raw: Variant) -> Array:
	var out: Array = []
	if not (raw is Array):
		return out
	for item in (raw as Array):
		out.append(bool(item))
	while out.size() > MAX_GHOST_RECENT_RESULTS:
		out.pop_front()
	return out


func _sanitize_fail_ball_hist(raw: Variant) -> Dictionary:
	var out: Dictionary = {}
	if not (raw is Dictionary):
		return out
	var d := raw as Dictionary
	for k in d.keys():
		var idx := str(k).strip_edges().to_int()
		var cnt := maxi(0, int(d[k]))
		if idx >= 1 and idx <= 10 and cnt > 0:
			out[str(idx)] = cnt
	return out


func _sanitize_ghost_record(raw: Dictionary) -> Dictionary:
	return {
		"certified": bool(raw.get("certified", false)),
		"best_for": maxi(0, int(raw.get("best_for", 0))),
		"best_against": maxi(0, int(raw.get("best_against", 0))),
		"tables_cleared": _sanitize_string_array(raw.get("tables_cleared", [])),
		"pro_none_clear": bool(raw.get("pro_none_clear", false)),
		"realistic_stroke_clear": bool(raw.get("realistic_stroke_clear", false)),
		"sight_line_or_harder_tables": _sanitize_string_array(raw.get("sight_line_or_harder_tables", [])),
		"best_cleared": maxi(0, int(raw.get("best_cleared", 0))),
		"total_frames": maxi(0, int(raw.get("total_frames", 0))),
		"won_frames": maxi(0, int(raw.get("won_frames", 0))),
		"recent_10_results": _sanitize_ghost_recent(raw.get("recent_10_results", [])),
		"fail_ball_hist": _sanitize_fail_ball_hist(raw.get("fail_ball_hist", {})),
	}


func _sanitize_daily_ghost(raw: Dictionary) -> Dictionary:
	var first_done := bool(raw.get("first_try_done", false))
	var raw_status := str(raw.get("first_try_status", "")).strip_edges()
	if not DAILY_GHOST_STATUSES.has(raw_status):
		raw_status = "completed" if first_done else "not_started"
	var snap_var: Variant = raw.get("first_try_resume_snapshot", {})
	var snap: Dictionary = (snap_var as Dictionary).duplicate(true) if snap_var is Dictionary else {}
	if raw_status == "completed" or raw_status == "abandoned":
		snap = {}
	return {
		"last_date": str(raw.get("last_date", "")).strip_edges(),
		"first_try_done": first_done,
		"first_try_won": bool(raw.get("first_try_won", false)),
		"first_try_status": raw_status,
		"first_try_frames_won": maxi(0, int(raw.get("first_try_frames_won", 0))),
		"first_try_frames_lost": maxi(0, int(raw.get("first_try_frames_lost", 0))),
		"first_try_best_cleared": maxi(0, int(raw.get("first_try_best_cleared", 0))),
		"first_try_resume_snapshot": snap,
		"best_shots": maxi(0, int(raw.get("best_shots", 0))),
		"best_won": bool(raw.get("best_won", false)),
		"best_frames_won": maxi(0, int(raw.get("best_frames_won", 0))),
		"best_frames_lost": maxi(0, int(raw.get("best_frames_lost", 0))),
		"best_cleared": maxi(0, int(raw.get("best_cleared", 0))),
		"best_attempts": maxi(0, int(raw.get("best_attempts", 0))),
		"streak_days": maxi(0, int(raw.get("streak_days", 0))),
		"completed_days": maxi(0, int(raw.get("completed_days", 0))),
		"last_win_date": str(raw.get("last_win_date", "")).strip_edges(),
	}


func _copy_daily_ghost_dict(src: Dictionary) -> Dictionary:
	return _sanitize_daily_ghost(src)


func _rollover_daily_if_needed(daily_id: String) -> void:
	var cid := daily_id.strip_edges()
	if str(_daily_ghost.get("last_date", "")) == cid:
		return
	var kept_streak := maxi(0, int(_daily_ghost.get("streak_days", 0)))
	var kept_completed := maxi(0, int(_daily_ghost.get("completed_days", 0)))
	var kept_last_win := str(_daily_ghost.get("last_win_date", "")).strip_edges()
	var fresh := _default_daily_ghost()
	fresh["last_date"] = cid
	fresh["streak_days"] = kept_streak
	fresh["completed_days"] = kept_completed
	fresh["last_win_date"] = kept_last_win
	_daily_ghost = fresh


func _apply_daily_best_update(won: bool, best_cleared: int, frames_won: int, frames_lost: int, shots_used: int) -> void:
	var fw := maxi(0, frames_won)
	var fl := maxi(0, frames_lost)
	var bc := maxi(0, best_cleared)
	var su := maxi(0, shots_used)
	var prev_won := bool(_daily_ghost.get("best_won", false))
	var prev_fw := maxi(0, int(_daily_ghost.get("best_frames_won", 0)))
	var prev_fl := maxi(0, int(_daily_ghost.get("best_frames_lost", 0)))
	var prev_shots := maxi(0, int(_daily_ghost.get("best_shots", 0)))
	var prev_cleared := maxi(0, int(_daily_ghost.get("best_cleared", 0)))

	_daily_ghost["best_attempts"] = maxi(0, int(_daily_ghost.get("best_attempts", 0))) + 1
	_daily_ghost["best_cleared"] = maxi(prev_cleared, bc)

	if won:
		var better := false
		if not prev_won:
			better = true
		elif (fw - fl) > (prev_fw - prev_fl):
			better = true
		elif (fw - fl) == (prev_fw - prev_fl) and su > 0 and (prev_shots == 0 or su < prev_shots):
			better = true
		if better:
			_daily_ghost["best_won"] = true
			_daily_ghost["best_frames_won"] = fw
			_daily_ghost["best_frames_lost"] = fl
			if su > 0:
				_daily_ghost["best_shots"] = su
	elif not prev_won:
		var better_loss := (
			fw > prev_fw
			or (fw == prev_fw and bc >= prev_cleared and (fl < prev_fl or (prev_fw == 0 and prev_fl == 0)))
		)
		if better_loss:
			_daily_ghost["best_frames_won"] = fw
			_daily_ghost["best_frames_lost"] = fl
			if su > 0 and (prev_shots == 0 or su < prev_shots):
				_daily_ghost["best_shots"] = su


static func _parse_iso_date_noon_unix(date_str: String) -> int:
	var s := date_str.strip_edges()
	var parts := s.split("-")
	if parts.size() != 3:
		return -1
	if not parts[0].is_valid_int() or not parts[1].is_valid_int() or not parts[2].is_valid_int():
		return -1
	var y := parts[0].to_int()
	var m := parts[1].to_int()
	var d := parts[2].to_int()
	if y < 2000 or m < 1 or m > 12 or d < 1 or d > 31:
		return -1
	return Time.get_unix_time_from_datetime_dict({
		"year": y,
		"month": m,
		"day": d,
		"hour": 12,
		"minute": 0,
		"second": 0,
	})


static func _are_consecutive_dates(prev_date: String, curr_date: String) -> bool:
	var u_prev := _parse_iso_date_noon_unix(prev_date)
	var u_curr := _parse_iso_date_noon_unix(curr_date)
	if u_prev < 0 or u_curr < 0:
		return false
	return int(round(float(u_curr - u_prev) / 86400.0)) == 1


func _reset_v3_state() -> void:
	_settled_event_keys.clear()
	_settled_lookup.clear()
	_tour_clears.clear()
	_career_stats = _default_career_stats()
	_callout_codex.clear()
	for kind in CALLOUT_KINDS:
		_callout_codex[kind] = {"discovered": false, "formal_count": 0}
	_ghost_records.clear()
	_daily_ghost = _default_daily_ghost()
	_peak_rank_tier = 1
	_equipped_title = ""
	_station_last_loadout.clear()
	_tour_briefing_seen.clear()
	_neon_rush = _default_neon_rush()


func _sanitize_string_array(raw: Variant) -> Array[String]:
	var out: Array[String] = []
	if not (raw is Array):
		return out
	var seen: Dictionary = {}
	for item in (raw as Array):
		var s := str(item).strip_edges()
		if s.is_empty() or seen.has(s):
			continue
		seen[s] = true
		out.append(s)
	return out


func _add_settled_key_internal(key: String) -> bool:
	var k := key.strip_edges()
	if k.is_empty() or _settled_lookup.has(k):
		return false
	_settled_event_keys.append(k)
	_settled_lookup[k] = true
	while _settled_event_keys.size() > MAX_SETTLED_EVENT_KEYS:
		var evicted: String = _settled_event_keys.pop_front()
		_settled_lookup.erase(evicted)
	return true


func _refresh_peak_rank_tier_no_save() -> void:
	var rs_script := load("res://scripts/rules/rank_system.gd") as GDScript
	if rs_script == null:
		return
	var computed: int = int(rs_script.call("compute_tier_for_store", self))
	if computed > _peak_rank_tier:
		_peak_rank_tier = clampi(computed, 1, 6)


func load_progress() -> void:
	_stars_by_stage.clear()
	_reset_pve_stats()
	_reset_pvp_state()
	_reset_v2_state()
	_reset_v3_state()
	if not FileAccess.file_exists(file_path):
		return
	var f := FileAccess.open(file_path, FileAccess.READ)
	if f == null:
		return
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		return
	var data := parsed as Dictionary
	var raw_stars: Variant = data.get("stars", {})
	if raw_stars is Dictionary:
		for k in (raw_stars as Dictionary).keys():
			_stars_by_stage[str(k)] = clampi(int((raw_stars as Dictionary)[k]), 0, 3)

	var raw_pve: Variant = data.get("pve_stats", null)
	if raw_pve is Dictionary:
		var pve_dict := raw_pve as Dictionary
		for diff in PVE_DIFFICULTIES:
			var entry_var: Variant = pve_dict.get(diff, null)
			if entry_var is Dictionary:
				var entry := entry_var as Dictionary
				_pve_stats[diff] = {
					"wins": maxi(0, int(entry.get("wins", 0))),
					"losses": maxi(0, int(entry.get("losses", 0))),
				}

	var raw_pvp: Variant = data.get("pvp_stats", null)
	if raw_pvp is Dictionary:
		var pvp_dict := raw_pvp as Dictionary
		_pvp_stats = {
			"wins": maxi(0, int(pvp_dict.get("wins", 0))),
			"losses": maxi(0, int(pvp_dict.get("losses", 0))),
		}

	var raw_name: Variant = data.get("player_name", "")
	if raw_name is String:
		_player_name = LanProtocol.sanitize_nickname(str(raw_name), "")

	var raw_master: Variant = data.get("master_cleared_stages", null)
	if raw_master is Dictionary:
		var master_dict := raw_master as Dictionary
		for k in master_dict.keys():
			if bool(master_dict[k]):
				_master_cleared_stages[str(k)] = true

	var raw_misses: Variant = data.get("miss_stats", null)
	if raw_misses is Dictionary:
		var miss_dict := raw_misses as Dictionary
		for k in miss_dict.keys():
			var key := str(k).strip_edges()
			var cnt := maxi(0, int(miss_dict[k]))
			if not key.is_empty() and cnt > 0:
				_miss_stats[key] = cnt

	_sandbox_mastered_count = maxi(0, int(data.get("sandbox_mastered_count", 0)))

	# v3 fields (backward-compatible defaults for v1/v2 saves)
	var raw_settled: Variant = data.get("settled_event_keys", null)
	if raw_settled is Array:
		for item in (raw_settled as Array):
			_add_settled_key_internal(str(item))

	var raw_tour: Variant = data.get("tour_clears", null)
	if raw_tour is Dictionary:
		var tour_dict := raw_tour as Dictionary
		for k in tour_dict.keys():
			var sid := str(k).strip_edges()
			var entry_var: Variant = tour_dict[k]
			if sid.is_empty() or not (entry_var is Dictionary):
				continue
			var entry := entry_var as Dictionary
			_tour_clears[sid] = {
				"cleared": bool(entry.get("cleared", false)),
				"wins": maxi(0, int(entry.get("wins", 0))),
				"attempts": maxi(0, int(entry.get("attempts", 0))),
				"best_margin": maxi(0, int(entry.get("best_margin", 0))),
				"no_top_down_clear": bool(entry.get("no_top_down_clear", false)),
				"pro_none_clear": bool(entry.get("pro_none_clear", false)),
				"realistic_stroke_clear": bool(entry.get("realistic_stroke_clear", false)),
				"rules_revision": maxi(1, int(entry.get("rules_revision", 1))),
			}

	var raw_career: Variant = data.get("career_stats", null)
	if raw_career is Dictionary:
		var c_dict := raw_career as Dictionary
		for field in _career_stats.keys():
			_career_stats[field] = maxi(0, int(c_dict.get(field, 0)))

	var raw_codex: Variant = data.get("callout_codex", null)
	if raw_codex is Dictionary:
		var codex_dict := raw_codex as Dictionary
		for kind in CALLOUT_KINDS:
			var entry_var: Variant = codex_dict.get(kind, null)
			if entry_var is Dictionary:
				var entry := entry_var as Dictionary
				var fcnt := maxi(0, int(entry.get("formal_count", 0)))
				_callout_codex[kind] = {
					"discovered": bool(entry.get("discovered", false)) or fcnt > 0,
					"formal_count": fcnt,
				}

	var raw_ghosts: Variant = data.get("ghost_records", null)
	if raw_ghosts is Dictionary:
		var g_dict := raw_ghosts as Dictionary
		for k in g_dict.keys():
			var tkey := str(k).strip_edges()
			var entry_var: Variant = g_dict[k]
			if tkey.is_empty() or not (entry_var is Dictionary):
				continue
			_ghost_records[tkey] = _sanitize_ghost_record(entry_var as Dictionary)

	var raw_daily: Variant = data.get("daily_ghost", null)
	if raw_daily is Dictionary:
		_daily_ghost = _sanitize_daily_ghost(raw_daily as Dictionary)

	_peak_rank_tier = clampi(int(data.get("peak_rank_tier", 1)), 1, 6)

	var raw_title: Variant = data.get("equipped_title", "")
	if raw_title is String:
		_equipped_title = LanProtocol.sanitize_nickname(str(raw_title), "")

	var raw_loadout: Variant = data.get("station_last_loadout", null)
	if raw_loadout is Dictionary:
		var l_dict := raw_loadout as Dictionary
		for k in l_dict.keys():
			var sid := str(k).strip_edges()
			var entry_var: Variant = l_dict[k]
			if sid.is_empty() or not (entry_var is Dictionary):
				continue
			var entry := entry_var as Dictionary
			_station_last_loadout[sid] = {
				"cue_id": str(entry.get("cue_id", "")).strip_edges(),
				"tip_id": str(entry.get("tip_id", "")).strip_edges(),
			}

	var raw_briefing: Variant = data.get("tour_briefing_seen", null)
	if raw_briefing is Dictionary:
		var b_dict := raw_briefing as Dictionary
		for k in b_dict.keys():
			var sid := str(k).strip_edges()
			if not sid.is_empty() and bool(b_dict[k]):
				_tour_briefing_seen[sid] = true

	var raw_neon_rush: Variant = data.get("neon_rush", null)
	if raw_neon_rush is Dictionary:
		_neon_rush = _sanitize_neon_rush(raw_neon_rush as Dictionary)


func save_progress() -> bool:
	var payload := {
		"version": SAVE_VERSION,
		"stars": _stars_by_stage,
		"pve_stats": _pve_stats,
		"pvp_stats": _pvp_stats,
		"player_name": _player_name,
		"master_cleared_stages": _master_cleared_stages,
		"miss_stats": _miss_stats,
		"sandbox_mastered_count": _sandbox_mastered_count,
		"settled_event_keys": _settled_event_keys,
		"tour_clears": _tour_clears,
		"career_stats": _career_stats,
		"callout_codex": _callout_codex,
		"ghost_records": _ghost_records,
		"daily_ghost": _daily_ghost,
		"peak_rank_tier": _peak_rank_tier,
		"equipped_title": _equipped_title,
		"station_last_loadout": _station_last_loadout,
		"tour_briefing_seen": _tour_briefing_seen,
		"neon_rush": _neon_rush,
	}
	var json_text := JSON.stringify(payload, "\t")
	var tmp_path := file_path + ".tmp"
	var f := FileAccess.open(tmp_path, FileAccess.WRITE)
	if f != null:
		f.store_string(json_text)
		f.flush()
		f.close()
		var tmp_abs := ProjectSettings.globalize_path(tmp_path)
		var dst_abs := ProjectSettings.globalize_path(file_path)
		var err := DirAccess.rename_absolute(tmp_abs, dst_abs)
		if err == OK:
			return true
		if FileAccess.file_exists(tmp_path):
			DirAccess.remove_absolute(tmp_abs)

	var direct := FileAccess.open(file_path, FileAccess.WRITE)
	if direct == null:
		push_warning("ProgressStore: failed to write " + file_path)
		return false
	direct.store_string(json_text)
	direct.flush()
	direct.close()
	return true


func record_stage_stars(stage_id: String, stars: int) -> bool:
	var clamped := clampi(stars, 0, 3)
	var prev := int(_stars_by_stage.get(stage_id, 0))
	if clamped > prev:
		_stars_by_stage[stage_id] = clamped
		_refresh_peak_rank_tier_no_save()
		return save_progress()
	return false


func get_stage_stars(stage_id: String) -> int:
	return clampi(int(_stars_by_stage.get(stage_id, 0)), 0, 3)


func record_pve_result(difficulty: String, player_won: bool) -> void:
	var diff := difficulty if PVE_DIFFICULTIES.has(difficulty) else "medium"
	if not _pve_stats.has(diff):
		_pve_stats[diff] = {"wins": 0, "losses": 0}
	var entry := _pve_stats[diff] as Dictionary
	if player_won:
		entry["wins"] = int(entry.get("wins", 0)) + 1
	else:
		entry["losses"] = int(entry.get("losses", 0)) + 1
	_pve_stats[diff] = entry
	save_progress()


func get_pve_stats(difficulty: String = "") -> Dictionary:
	if not difficulty.is_empty():
		if _pve_stats.has(difficulty):
			var entry := _pve_stats[difficulty] as Dictionary
			return {
				"wins": int(entry.get("wins", 0)),
				"losses": int(entry.get("losses", 0)),
			}
		return {"wins": 0, "losses": 0}

	var total_wins := 0
	var total_losses := 0
	var by_diff: Dictionary = {}
	for diff in PVE_DIFFICULTIES:
		var entry := _pve_stats.get(diff, {"wins": 0, "losses": 0}) as Dictionary
		var w := int(entry.get("wins", 0))
		var l := int(entry.get("losses", 0))
		total_wins += w
		total_losses += l
		by_diff[diff] = {"wins": w, "losses": l}
	return {
		"wins": total_wins,
		"losses": total_losses,
		"by_difficulty": by_diff,
	}


func record_pvp_result(won: bool) -> void:
	if won:
		_pvp_stats["wins"] = int(_pvp_stats.get("wins", 0)) + 1
	else:
		_pvp_stats["losses"] = int(_pvp_stats.get("losses", 0)) + 1
	save_progress()


func get_pvp_stats() -> Dictionary:
	return {
		"wins": int(_pvp_stats.get("wins", 0)),
		"losses": int(_pvp_stats.get("losses", 0)),
	}


func get_player_name() -> String:
	return _player_name


func set_player_name(p_name: String) -> void:
	_player_name = LanProtocol.sanitize_nickname(p_name, "")
	save_progress()


func record_stage_master_clear(stage_id: String) -> bool:
	var key := stage_id.strip_edges()
	if key.is_empty():
		return false
	if bool(_master_cleared_stages.get(key, false)):
		return false
	_master_cleared_stages[key] = true
	return save_progress()


func is_stage_master_cleared(stage_id: String) -> bool:
	return bool(_master_cleared_stages.get(stage_id, false))


func get_master_clear_count() -> int:
	var count := 0
	for k in _master_cleared_stages.keys():
		if bool(_master_cleared_stages[k]):
			count += 1
	return count


func record_miss_archetype(archetype: String) -> void:
	var key := archetype.strip_edges()
	if key.is_empty():
		return
	_miss_stats[key] = maxi(0, int(_miss_stats.get(key, 0))) + 1
	save_progress()


func get_top_miss_archetypes(limit: int = 3) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for k in _miss_stats.keys():
		var cnt := int(_miss_stats[k])
		if cnt > 0:
			list.append({"id": str(k), "count": cnt})
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca := int(a["count"])
		var cb := int(b["count"])
		if ca != cb:
			return ca > cb
		return str(a["id"]) < str(b["id"])
	)
	var max_items := maxi(0, limit)
	if list.size() > max_items:
		list.resize(max_items)
	return list


func record_sandbox_mastered() -> void:
	_sandbox_mastered_count += 1
	save_progress()


func get_sandbox_mastered_count() -> int:
	return _sandbox_mastered_count


# --- v3: Idempotent event ledger ---

func has_settled_event(event_key: String) -> bool:
	var key := event_key.strip_edges()
	if key.is_empty():
		return false
	return _settled_lookup.has(key)


func mark_settled_event(event_key: String) -> bool:
	if not _add_settled_key_internal(event_key):
		return false
	save_progress()
	return true


# --- v3: Tour clears ---

func record_tour_match_result(
	event_key: String,
	station_id: String,
	won: bool,
	frame_margin: int = 1,
	no_top_down: bool = false,
	pro_none: bool = false,
	rules_revision: int = 1,
	realistic_stroke_used: bool = false
) -> bool:
	var sid := station_id.strip_edges()
	if sid.is_empty():
		return false
	if not _add_settled_key_internal(event_key):
		return false

	var entry: Dictionary = get_tour_station_record(sid)
	entry["attempts"] = int(entry.get("attempts", 0)) + 1
	entry["rules_revision"] = maxi(int(entry.get("rules_revision", 1)), maxi(1, rules_revision))
	if won:
		entry["cleared"] = true
		entry["wins"] = int(entry.get("wins", 0)) + 1
		var margin := maxi(1, frame_margin)
		entry["best_margin"] = maxi(int(entry.get("best_margin", 0)), margin)
		if no_top_down:
			entry["no_top_down_clear"] = true
		if pro_none:
			entry["pro_none_clear"] = true
		if realistic_stroke_used:
			entry["realistic_stroke_clear"] = true
	_tour_clears[sid] = entry
	_refresh_peak_rank_tier_no_save()
	save_progress()
	return true


func get_tour_station_record(station_id: String) -> Dictionary:
	var sid := station_id.strip_edges()
	var raw: Variant = _tour_clears.get(sid, null)
	if raw is Dictionary:
		var entry := raw as Dictionary
		return {
			"cleared": bool(entry.get("cleared", false)),
			"wins": maxi(0, int(entry.get("wins", 0))),
			"attempts": maxi(0, int(entry.get("attempts", 0))),
			"best_margin": maxi(0, int(entry.get("best_margin", 0))),
			"no_top_down_clear": bool(entry.get("no_top_down_clear", false)),
			"pro_none_clear": bool(entry.get("pro_none_clear", false)),
			"realistic_stroke_clear": bool(entry.get("realistic_stroke_clear", false)),
			"rules_revision": maxi(1, int(entry.get("rules_revision", 1))),
		}
	return _default_tour_record()


func get_all_tour_clears() -> Dictionary:
	var out: Dictionary = {}
	for k in _tour_clears.keys():
		var sid := str(k)
		out[sid] = get_tour_station_record(sid)
	return out


func is_tour_station_cleared(station_id: String) -> bool:
	var rec := get_tour_station_record(station_id)
	return bool(rec.get("cleared", false))


func get_tour_cleared_count() -> int:
	var count := 0
	for k in _tour_clears.keys():
		var raw: Variant = _tour_clears[k]
		if raw is Dictionary and bool((raw as Dictionary).get("cleared", false)):
			count += 1
	return count


# --- v3: Formal career stats & atomic shot event settlement ---

func record_formal_shot_event(event_key: String, data: Dictionary) -> bool:
	if not _add_settled_key_internal(event_key):
		return false

	var count_career := bool(data.get("count_career", false))
	if count_career:
		_career_stats["total_shots"] = int(_career_stats.get("total_shots", 0)) + 1
		if bool(data.get("pot_happened", false)):
			_career_stats["pot_shots"] = int(_career_stats.get("pot_shots", 0)) + 1
		var pots_in_shot := maxi(0, int(data.get("pots_in_shot", 0)))
		_career_stats["total_pots"] = int(_career_stats.get("total_pots", 0)) + pots_in_shot
		if bool(data.get("is_break", false)):
			_career_stats["break_shots"] = int(_career_stats.get("break_shots", 0)) + 1
		if bool(data.get("is_foul", false)):
			_career_stats["total_fouls"] = int(_career_stats.get("total_fouls", 0)) + 1
		var streak := maxi(0, int(data.get("streak", 0)))
		if streak > int(_career_stats.get("best_streak", 0)):
			_career_stats["best_streak"] = streak

	var callout_formal := bool(data.get("callout_formal", count_career))
	var raw_callouts: Variant = data.get("callouts", [])
	if raw_callouts is Array:
		for co_var in (raw_callouts as Array):
			record_callout(str(co_var), callout_formal, false)

	var miss_arch := str(data.get("miss_archetype", "")).strip_edges()
	if not miss_arch.is_empty():
		_miss_stats[miss_arch] = maxi(0, int(_miss_stats.get(miss_arch, 0))) + 1

	save_progress()
	return true


func record_frame_honors(event_key: String, is_break_and_run: bool, is_run_out: bool, is_full_run_out: bool) -> bool:
	if not _add_settled_key_internal(event_key):
		return false
	if is_break_and_run:
		_career_stats["break_and_runs"] = int(_career_stats.get("break_and_runs", 0)) + 1
	if is_run_out:
		_career_stats["run_outs"] = int(_career_stats.get("run_outs", 0)) + 1
	if is_full_run_out:
		_career_stats["full_run_outs"] = int(_career_stats.get("full_run_outs", 0)) + 1
	_refresh_peak_rank_tier_no_save()
	save_progress()
	return true


func get_career_stats() -> Dictionary:
	var out: Dictionary = {}
	for field in _career_stats.keys():
		out[field] = maxi(0, int(_career_stats[field]))
	var total_shots := int(out.get("total_shots", 0))
	var pot_shots := int(out.get("pot_shots", 0))
	out["pot_shot_rate"] = (float(pot_shots) / float(total_shots)) if total_shots > 0 else 0.0
	return out


# --- v3: 9-kind callout codex ---

func record_callout(kind: String, is_formal: bool = false, save_now: bool = true) -> void:
	var k := kind.strip_edges()
	if not CALLOUT_KINDS.has(k):
		return
	var entry: Dictionary = _callout_codex.get(k, {"discovered": false, "formal_count": 0}) as Dictionary
	entry["discovered"] = true
	if is_formal:
		entry["formal_count"] = maxi(0, int(entry.get("formal_count", 0))) + 1
	_callout_codex[k] = entry
	if save_now:
		save_progress()


func get_callout_codex() -> Dictionary:
	var out: Dictionary = {}
	for kind in CALLOUT_KINDS:
		var raw: Variant = _callout_codex.get(kind, null)
		if raw is Dictionary:
			var entry := raw as Dictionary
			var fcnt := maxi(0, int(entry.get("formal_count", 0)))
			out[kind] = {
				"discovered": bool(entry.get("discovered", false)) or fcnt > 0,
				"formal_count": fcnt,
			}
		else:
			out[kind] = {"discovered": false, "formal_count": 0}
	return out


func get_callout_medal_tier(kind: String) -> int:
	var k := kind.strip_edges()
	if not CALLOUT_KINDS.has(k):
		return 0
	var raw: Variant = _callout_codex.get(k, null)
	if not (raw is Dictionary):
		return 0
	var cnt := maxi(0, int((raw as Dictionary).get("formal_count", 0)))
	if cnt >= 20:
		return 3
	if cnt >= 5:
		return 2
	if cnt >= 1:
		return 1
	return 0


# --- v3: Ghost records & daily dual-track anti-scum persistence (v1.3b-2) ---

func get_ghost_records() -> Dictionary:
	var out: Dictionary = {}
	for k in _ghost_records.keys():
		var tkey := str(k)
		var raw: Variant = _ghost_records[k]
		if raw is Dictionary:
			out[tkey] = _sanitize_ghost_record(raw as Dictionary)
	return out


func record_ghost_certified(
	event_key: String,
	tier_key: String,
	table_id: String,
	score_for: int = 1,
	score_against: int = 0,
	pro_none: bool = false,
	sight_line_or_harder: bool = false,
	realistic_stroke_used: bool = false
) -> bool:
	var tk := tier_key.strip_edges()
	if tk.is_empty():
		return false
	if not _add_settled_key_internal(event_key):
		return false

	var entry: Dictionary = _default_ghost_record()
	var existing_var: Variant = _ghost_records.get(tk, null)
	if existing_var is Dictionary:
		entry = _sanitize_ghost_record(existing_var as Dictionary)

	var s_for := maxi(0, score_for)
	var s_against := maxi(0, score_against)
	var prev_for := int(entry["best_for"])
	var prev_against := int(entry["best_against"])
	var is_first := (not bool(entry["certified"]))
	if is_first or (s_for - s_against) > (prev_for - prev_against) or ((s_for - s_against) == (prev_for - prev_against) and s_for > prev_for):
		entry["best_for"] = s_for
		entry["best_against"] = s_against

	entry["certified"] = true
	var tid := table_id.strip_edges()
	if not tid.is_empty():
		var cleared_arr: Array[String] = entry["tables_cleared"]
		if not cleared_arr.has(tid):
			cleared_arr.append(tid)
		entry["tables_cleared"] = cleared_arr
		if sight_line_or_harder or pro_none:
			var hard_arr: Array[String] = entry["sight_line_or_harder_tables"]
			if not hard_arr.has(tid):
				hard_arr.append(tid)
			entry["sight_line_or_harder_tables"] = hard_arr
	if pro_none:
		entry["pro_none_clear"] = true
	if realistic_stroke_used:
		entry["realistic_stroke_clear"] = true

	_ghost_records[tk] = entry
	_refresh_peak_rank_tier_no_save()
	save_progress()
	return true


func record_ghost_frame_outcome(
	event_key: String,
	tier_key: String,
	won: bool,
	cleared_count: int,
	failed_ball_idx: int = 0
) -> bool:
	var tk := tier_key.strip_edges()
	if tk.is_empty():
		return false
	if not _add_settled_key_internal(event_key):
		return false

	var entry: Dictionary = _default_ghost_record()
	var existing_var: Variant = _ghost_records.get(tk, null)
	if existing_var is Dictionary:
		entry = _sanitize_ghost_record(existing_var as Dictionary)

	var cc := maxi(0, cleared_count)
	entry["best_cleared"] = maxi(int(entry.get("best_cleared", 0)), cc)
	entry["total_frames"] = int(entry.get("total_frames", 0)) + 1
	if won:
		entry["won_frames"] = int(entry.get("won_frames", 0)) + 1
	elif failed_ball_idx >= 1 and failed_ball_idx <= 10:
		var hist: Dictionary = entry["fail_ball_hist"]
		var fk := str(failed_ball_idx)
		hist[fk] = maxi(0, int(hist.get(fk, 0))) + 1
		entry["fail_ball_hist"] = hist

	var recent: Array = entry["recent_10_results"]
	recent.append(won)
	while recent.size() > MAX_GHOST_RECENT_RESULTS:
		recent.pop_front()
	entry["recent_10_results"] = recent

	_ghost_records[tk] = entry
	save_progress()
	return true


func get_ghost_tier_stats(tier_key: String) -> Dictionary:
	var tk := tier_key.strip_edges()
	var entry: Dictionary = _default_ghost_record()
	var raw: Variant = _ghost_records.get(tk, null)
	if raw is Dictionary:
		entry = _sanitize_ghost_record(raw as Dictionary)

	var recent: Array = entry["recent_10_results"]
	var r_count := recent.size()
	var r_wins := 0
	for item in recent:
		if bool(item):
			r_wins += 1
	var r_rate := (float(r_wins) / float(r_count)) if r_count > 0 else 0.0

	var hist: Dictionary = entry["fail_ball_hist"]
	var common_ball := 0
	var max_fail := 0
	for ball_i in range(1, 11):
		var cnt := maxi(0, int(hist.get(str(ball_i), 0)))
		if cnt > max_fail:
			max_fail = cnt
			common_ball = ball_i

	return {
		"tier_key": tk,
		"certified": bool(entry["certified"]),
		"tables_cleared": entry["tables_cleared"],
		"sight_line_or_harder_tables": entry["sight_line_or_harder_tables"],
		"pro_none_clear": bool(entry["pro_none_clear"]),
		"realistic_stroke_clear": bool(entry["realistic_stroke_clear"]),
		"best_for": int(entry["best_for"]),
		"best_against": int(entry["best_against"]),
		"best_cleared": int(entry["best_cleared"]),
		"total_frames": int(entry["total_frames"]),
		"won_frames": int(entry["won_frames"]),
		"recent_10_rate": r_rate,
		"recent_10_count": r_count,
		"most_common_fail_ball": common_ball,
	}


func get_ghost_overview() -> Dictionary:
	var certified_count := 0
	var highest_tier := 0
	var total_frames := 0
	var total_wins := 0
	for k in _ghost_records.keys():
		var raw: Variant = _ghost_records[k]
		if not (raw is Dictionary):
			continue
		var entry := _sanitize_ghost_record(raw as Dictionary)
		total_frames += int(entry["total_frames"])
		total_wins += int(entry["won_frames"])
		if bool(entry["certified"]):
			certified_count += 1
			var t_num := str(k).strip_edges().to_int()
			if t_num > highest_tier:
				highest_tier = t_num
	return {
		"certified_tiers_count": certified_count,
		"highest_certified_tier": highest_tier,
		"total_ghost_frames": total_frames,
		"total_ghost_wins": total_wins,
	}


func get_daily_ghost() -> Dictionary:
	return _copy_daily_ghost_dict(_daily_ghost)


func get_daily_ghost_for_date(daily_id: String) -> Dictionary:
	var cid := daily_id.strip_edges()
	if not cid.is_empty() and str(_daily_ghost.get("last_date", "")) == cid:
		return _copy_daily_ghost_dict(_daily_ghost)
	var view := _default_daily_ghost()
	view["last_date"] = cid
	view["streak_days"] = maxi(0, int(_daily_ghost.get("streak_days", 0)))
	view["completed_days"] = maxi(0, int(_daily_ghost.get("completed_days", 0)))
	view["last_win_date"] = str(_daily_ghost.get("last_win_date", "")).strip_edges()
	return view


func begin_daily_first_attempt(daily_id: String, _spec: Dictionary = {}, resume_snapshot: Dictionary = {}) -> bool:
	var cid := daily_id.strip_edges()
	if cid.is_empty():
		return false
	_rollover_daily_if_needed(cid)
	var status := str(_daily_ghost.get("first_try_status", "not_started"))
	if status != "not_started" or bool(_daily_ghost.get("first_try_done", false)):
		return false
	_daily_ghost["first_try_status"] = "in_progress"
	_daily_ghost["first_try_done"] = false
	_daily_ghost["first_try_won"] = false
	_daily_ghost["first_try_frames_won"] = 0
	_daily_ghost["first_try_frames_lost"] = 0
	_daily_ghost["first_try_best_cleared"] = 0
	_daily_ghost["first_try_resume_snapshot"] = resume_snapshot.duplicate(true)
	save_progress()
	return true


func update_daily_first_progress(
	daily_id: String,
	frames_won: int,
	frames_lost: int,
	best_cleared: int,
	resume_snapshot: Dictionary
) -> void:
	var cid := daily_id.strip_edges()
	if cid.is_empty() or str(_daily_ghost.get("last_date", "")) != cid:
		return
	if str(_daily_ghost.get("first_try_status", "not_started")) != "in_progress":
		return
	_daily_ghost["first_try_frames_won"] = maxi(0, frames_won)
	_daily_ghost["first_try_frames_lost"] = maxi(0, frames_lost)
	_daily_ghost["first_try_best_cleared"] = maxi(
		maxi(0, int(_daily_ghost.get("first_try_best_cleared", 0))),
		maxi(0, best_cleared)
	)
	_daily_ghost["first_try_resume_snapshot"] = resume_snapshot.duplicate(true)
	save_progress()


func complete_daily_first_attempt(
	event_key: String,
	daily_id: String,
	won: bool,
	best_cleared: int,
	frames_won: int,
	frames_lost: int,
	shots_used: int
) -> bool:
	var cid := daily_id.strip_edges()
	if cid.is_empty():
		return false
	var ek := event_key.strip_edges()
	if ek.is_empty() or _settled_lookup.has(ek):
		return false
	if str(_daily_ghost.get("last_date", "")) == cid:
		var cur_status := str(_daily_ghost.get("first_try_status", "not_started"))
		if cur_status == "completed" or cur_status == "abandoned" or bool(_daily_ghost.get("first_try_done", false)):
			return false
	if not _add_settled_key_internal(ek):
		return false

	_rollover_daily_if_needed(cid)
	var bc := maxi(0, best_cleared)
	var fw := maxi(0, frames_won)
	var fl := maxi(0, frames_lost)
	_daily_ghost["first_try_done"] = true
	_daily_ghost["first_try_won"] = won
	_daily_ghost["first_try_status"] = "completed"
	_daily_ghost["first_try_frames_won"] = fw
	_daily_ghost["first_try_frames_lost"] = fl
	_daily_ghost["first_try_best_cleared"] = maxi(maxi(0, int(_daily_ghost.get("first_try_best_cleared", 0))), bc)
	_daily_ghost["first_try_resume_snapshot"] = {}

	if won:
		var last_win := str(_daily_ghost.get("last_win_date", "")).strip_edges()
		if last_win != cid:
			_daily_ghost["completed_days"] = maxi(0, int(_daily_ghost.get("completed_days", 0))) + 1
			if _are_consecutive_dates(last_win, cid):
				_daily_ghost["streak_days"] = maxi(0, int(_daily_ghost.get("streak_days", 0))) + 1
			else:
				_daily_ghost["streak_days"] = 1
			_daily_ghost["last_win_date"] = cid
	else:
		_daily_ghost["streak_days"] = 0

	_apply_daily_best_update(won, bc, fw, fl, shots_used)
	save_progress()
	return true


func abandon_daily_first_attempt(daily_id: String) -> bool:
	var cid := daily_id.strip_edges()
	if cid.is_empty():
		return false
	_rollover_daily_if_needed(cid)
	var cur_status := str(_daily_ghost.get("first_try_status", "not_started"))
	if cur_status == "completed" or cur_status == "abandoned" or bool(_daily_ghost.get("first_try_done", false)):
		return false
	_daily_ghost["first_try_done"] = true
	_daily_ghost["first_try_won"] = false
	_daily_ghost["first_try_status"] = "abandoned"
	_daily_ghost["first_try_resume_snapshot"] = {}
	_daily_ghost["streak_days"] = 0
	save_progress()
	return true


func record_daily_best_attempt(
	daily_id: String,
	won: bool,
	best_cleared: int,
	frames_won: int,
	frames_lost: int,
	shots_used: int
) -> void:
	var cid := daily_id.strip_edges()
	if cid.is_empty():
		return
	_rollover_daily_if_needed(cid)
	_apply_daily_best_update(won, best_cleared, frames_won, frames_lost, shots_used)
	save_progress()


# --- v3: Weakness report ---

func get_weakness_report(limit: int = 5) -> Array[Dictionary]:
	var total := 0
	var rows: Array[Dictionary] = []
	for k in _miss_stats.keys():
		var cnt := maxi(0, int(_miss_stats[k]))
		if cnt > 0:
			total += cnt
			rows.append({"id": str(k), "count": cnt})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var ca := int(a["count"])
		var cb := int(b["count"])
		if ca != cb:
			return ca > cb
		return str(a["id"]) < str(b["id"])
	)
	var max_items := maxi(0, limit)
	if rows.size() > max_items:
		rows.resize(max_items)
	var out: Array[Dictionary] = []
	for row in rows:
		var aid := str(row["id"])
		var cnt := int(row["count"])
		var def := WeaknessDrillCatalog.get_archetype_def(aid)
		out.append({
			"archetype_id": aid,
			"count": cnt,
			"ratio": (float(cnt) / float(total)) if total > 0 else 0.0,
			"title": str(def.get("title", "")),
			"desc": str(def.get("desc", "")),
			"drill_title": str(def.get("drill_title", "")),
			"coaching_tip": str(def.get("coaching_tip", "")),
			"recommended_stage_id": str(def.get("recommended_stage_id", "")),
		})
	return out


# --- v3: Peak rank, equipped title, station loadout & briefing memory ---

func get_peak_rank_tier() -> int:
	return clampi(_peak_rank_tier, 1, 6)


func update_peak_rank_tier(tier: int) -> bool:
	var clamped := clampi(tier, 1, 6)
	if clamped > _peak_rank_tier:
		_peak_rank_tier = clamped
		save_progress()
		return true
	return false


func get_equipped_title() -> String:
	return _equipped_title


func set_equipped_title(title: String) -> void:
	_equipped_title = LanProtocol.sanitize_nickname(title, "")
	save_progress()


func get_station_loadout(station_id: String) -> Dictionary:
	var sid := station_id.strip_edges()
	var raw: Variant = _station_last_loadout.get(sid, null)
	if raw is Dictionary:
		var entry := raw as Dictionary
		return {
			"cue_id": str(entry.get("cue_id", "")),
			"tip_id": str(entry.get("tip_id", "")),
		}
	return {"cue_id": "", "tip_id": ""}


func set_station_loadout(station_id: String, cue_id: String, tip_id: String) -> void:
	var sid := station_id.strip_edges()
	if sid.is_empty():
		return
	_station_last_loadout[sid] = {
		"cue_id": cue_id.strip_edges(),
		"tip_id": tip_id.strip_edges(),
	}
	save_progress()


func has_seen_station_briefing(station_id: String) -> bool:
	var sid := station_id.strip_edges()
	if sid.is_empty():
		return false
	return bool(_tour_briefing_seen.get(sid, false))


func mark_station_briefing_seen(station_id: String) -> void:
	var sid := station_id.strip_edges()
	if sid.is_empty() or bool(_tour_briefing_seen.get(sid, false)):
		return
	_tour_briefing_seen[sid] = true
	save_progress()


# --- Neon Rush 90s arcade mode persistence ---

func get_neon_rush_stats() -> Dictionary:
	return _sanitize_neon_rush(_neon_rush)


func record_neon_rush_result(summary: Dictionary) -> Dictionary:
	var event_key_raw := str(summary.get("event_key", "")).strip_edges()
	if event_key_raw.is_empty():
		event_key_raw = str(summary.get("run_id", "")).strip_edges()
	if not event_key_raw.is_empty():
		var ledger_key := "neon_rush:%s" % event_key_raw
		if not _add_settled_key_internal(ledger_key):
			return {
				"recorded": false,
				"duplicate": true,
				"saved": false,
				"is_new_best_score": false,
				"is_new_best_rank": false,
				"entry": {},
				"stats": get_neon_rush_stats(),
			}

	var entry := _sanitize_neon_rush_history_entry(summary)
	if int(entry["timestamp_unix"]) <= 0:
		entry["timestamp_unix"] = int(Time.get_unix_time_from_system())

	var score_val := int(entry["score"])
	var rank_val := str(entry["rank"])
	var pots_val := int(entry["pots"])
	var racks_val := int(entry["racks_cleared"])
	var streak_val := int(entry["max_streak"])

	var prev_best_score := maxi(0, int(_neon_rush.get("best_score", 0)))
	var prev_best_rank := _sanitize_neon_rush_rank(_neon_rush.get("best_rank", ""), true)
	var prev_best_pots := maxi(0, int(_neon_rush.get("best_pots", 0)))
	var prev_best_racks := maxi(0, int(_neon_rush.get("best_racks_cleared", 0)))
	var prev_best_streak := maxi(0, int(_neon_rush.get("best_streak", 0)))
	var prev_games := maxi(0, int(_neon_rush.get("games_played", 0)))

	var is_new_best_score := (prev_games == 0 and score_val > 0) or (score_val > prev_best_score)
	var is_new_best_rank := _neon_rush_rank_tier(rank_val) > _neon_rush_rank_tier(prev_best_rank)

	_neon_rush["best_score"] = maxi(prev_best_score, score_val)
	_neon_rush["best_rank"] = rank_val if is_new_best_rank else prev_best_rank
	_neon_rush["best_pots"] = maxi(prev_best_pots, pots_val)
	_neon_rush["best_racks_cleared"] = maxi(prev_best_racks, racks_val)
	_neon_rush["best_streak"] = maxi(prev_best_streak, streak_val)
	_neon_rush["games_played"] = prev_games + 1

	var hist: Array[Dictionary] = []
	var existing_hist: Variant = _neon_rush.get("history", [])
	hist.append(entry)
	if existing_hist is Array:
		for item in (existing_hist as Array):
			if hist.size() >= MAX_NEON_RUSH_HISTORY:
				break
			if item is Dictionary:
				hist.append(_sanitize_neon_rush_history_entry(item as Dictionary))
	_neon_rush["history"] = hist

	var saved := save_progress()
	return {
		"recorded": true,
		"duplicate": false,
		"saved": saved,
		"is_new_best_score": is_new_best_score,
		"is_new_best_rank": is_new_best_rank,
		"entry": entry.duplicate(true),
		"stats": get_neon_rush_stats(),
	}


func clear_all(delete_file: bool = false) -> void:
	_stars_by_stage.clear()
	_reset_pve_stats()
	_reset_pvp_state()
	_reset_v2_state()
	_reset_v3_state()
	if delete_file:
		var tmp_path := file_path + ".tmp"
		if FileAccess.file_exists(tmp_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(tmp_path))
		if FileAccess.file_exists(file_path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(file_path))


func get_summary(total_stages: int) -> Dictionary:
	var completed := 0
	var total_stars := 0
	for k in _stars_by_stage.keys():
		var s := int(_stars_by_stage[k])
		if s > 0:
			completed += 1
			total_stars += s
	return {
		"completed_count": completed,
		"total_stages": total_stages,
		"total_stars": total_stars,
		"max_stars": total_stages * 3,
	}
