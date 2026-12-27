class_name ProgressStore
extends RefCounted

## Persistent JSON store for Academy challenge star ratings and PVE match win/loss stats.
## Defaults to user://academy_progress.json; tests may supply an isolated path.

const DEFAULT_PATH := "user://academy_progress.json"
const PVE_DIFFICULTIES := ["easy", "medium", "hard"]

var file_path: String = DEFAULT_PATH
var _stars_by_stage: Dictionary = {}
var _pve_stats: Dictionary = {}
var _pvp_stats: Dictionary = {"wins": 0, "losses": 0}
var _player_name: String = ""
var _master_cleared_stages: Dictionary = {}
var _miss_stats: Dictionary = {}
var _sandbox_mastered_count: int = 0


func _init(custom_path: String = DEFAULT_PATH) -> void:
	file_path = custom_path
	_reset_pve_stats()
	_reset_pvp_state()
	_reset_v2_state()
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


func load_progress() -> void:
	_stars_by_stage.clear()
	_reset_pve_stats()
	_reset_pvp_state()
	_reset_v2_state()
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


func save_progress() -> bool:
	var payload := {
		"version": 2,
		"stars": _stars_by_stage,
		"pve_stats": _pve_stats,
		"pvp_stats": _pvp_stats,
		"player_name": _player_name,
		"master_cleared_stages": _master_cleared_stages,
		"miss_stats": _miss_stats,
		"sandbox_mastered_count": _sandbox_mastered_count,
	}
	var f := FileAccess.open(file_path, FileAccess.WRITE)
	if f == null:
		push_warning("ProgressStore: failed to write " + file_path)
		return false
	f.store_string(JSON.stringify(payload, "\t"))
	f.close()
	return true


func record_stage_stars(stage_id: String, stars: int) -> bool:
	var clamped := clampi(stars, 0, 3)
	var prev := int(_stars_by_stage.get(stage_id, 0))
	if clamped > prev:
		_stars_by_stage[stage_id] = clamped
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


func clear_all(delete_file: bool = false) -> void:
	_stars_by_stage.clear()
	_reset_pve_stats()
	_reset_pvp_state()
	_reset_v2_state()
	if delete_file and FileAccess.file_exists(file_path):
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
