class_name ProgressStore
extends RefCounted

## Persistent JSON store for Academy challenge star ratings.
## Defaults to user://academy_progress.json; tests may supply an isolated path.

const DEFAULT_PATH := "user://academy_progress.json"

var file_path: String = DEFAULT_PATH
var _stars_by_stage: Dictionary = {}


func _init(custom_path: String = DEFAULT_PATH) -> void:
	file_path = custom_path
	load_progress()


func load_progress() -> void:
	_stars_by_stage.clear()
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
	var raw_stars: Variant = (parsed as Dictionary).get("stars", {})
	if raw_stars is Dictionary:
		for k in (raw_stars as Dictionary).keys():
			_stars_by_stage[str(k)] = clampi(int((raw_stars as Dictionary)[k]), 0, 3)


func save_progress() -> bool:
	var payload := {
		"version": 1,
		"stars": _stars_by_stage,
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


func clear_all(delete_file: bool = false) -> void:
	_stars_by_stage.clear()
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
