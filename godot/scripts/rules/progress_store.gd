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


func _init(custom_path: String = DEFAULT_PATH) -> void:
	file_path = custom_path
	_reset_pve_stats()
	_reset_pvp_state()
	load_progress()


func _reset_pve_stats() -> void:
	_pve_stats.clear()
	for diff in PVE_DIFFICULTIES:
		_pve_stats[diff] = {"wins": 0, "losses": 0}


func _reset_pvp_state() -> void:
	_pvp_stats = {"wins": 0, "losses": 0}
	_player_name = ""


func load_progress() -> void:
	_stars_by_stage.clear()
	_reset_pve_stats()
	_reset_pvp_state()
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


func save_progress() -> bool:
	var payload := {
		"version": 1,
		"stars": _stars_by_stage,
		"pve_stats": _pve_stats,
		"pvp_stats": _pvp_stats,
		"player_name": _player_name,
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


func clear_all(delete_file: bool = false) -> void:
	_stars_by_stage.clear()
	_reset_pve_stats()
	_reset_pvp_state()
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
