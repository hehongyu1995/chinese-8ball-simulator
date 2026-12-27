class_name CrashDiag
extends RefCounted

## Lightweight, decoupled crash diagnostics and breadcrumb logger.
## Buffers high-frequency breadcrumbs in RAM/OS page cache (non-blocking) and flushes
## explicitly on coarse lifecycle boundaries & shutdown, archiving previous session
## crashes + native stacktraces + Godot engine log tails with one-tap report export.

const TRACE_PATH := "user://crash_trace.log"
const NATIVE_CRASH_PATH := "user://native_crash.log"
const LAST_REPORT_PATH := "user://last_crash_report.txt"
const EXPORT_FILENAME := "Chinese8Ball_crash_log.txt"
const MAX_MEMORY_LINES := 200
const TAIL_TRACE_LINES := 80
const TAIL_LIVE_TRACE_LINES := 40
const TAIL_ENGINE_LOG_LINES := 100

static var _session_active: bool = false
static var _start_msec: int = 0
static var _trace_lines: PackedStringArray = PackedStringArray()
static var _trace_file: FileAccess = null
static var _last_crash_detected: bool = false
static var _last_crash_report: String = ""
static var _trace_path: String = TRACE_PATH
static var _native_path: String = NATIVE_CRASH_PATH
static var _report_path: String = LAST_REPORT_PATH
static var _is_custom_dir: bool = false
static var _native_handler_installed: bool = false


static func begin_session(sim_bridge: SimBridge = null, custom_dir: String = "") -> bool:
	close_trace_file()
	_session_active = false
	_trace_lines = PackedStringArray()
	_last_crash_detected = false
	_last_crash_report = ""
	_native_handler_installed = false

	if not custom_dir.is_empty():
		var dir := custom_dir.rstrip("/")
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
		_trace_path = dir + "/crash_trace.log"
		_native_path = dir + "/native_crash.log"
		_report_path = dir + "/last_crash_report.txt"
		_is_custom_dir = true
	else:
		_trace_path = TRACE_PATH
		_native_path = NATIVE_CRASH_PATH
		_report_path = LAST_REPORT_PATH
		_is_custom_dir = false

	var native_exists := FileAccess.file_exists(_native_path)
	var native_text := _read_text_file(_native_path) if native_exists else ""
	var prev_trace_text := _read_text_file(_trace_path) if FileAccess.file_exists(_trace_path) else ""
	var prev_last_line := _get_last_non_empty_line(prev_trace_text)
	var has_native_text := not native_text.strip_edges().is_empty()
	var unclean_trace := (
		not prev_last_line.is_empty()
		and not prev_last_line.contains("CLEAN_EXIT")
		and not prev_last_line.contains("APP_PAUSED")
	)
	var crashed := has_native_text or unclean_trace

	if crashed or native_exists:
		var report := _build_crash_report(native_text, prev_trace_text)
		_write_text_file(_report_path, report)
		_last_crash_report = report
		_last_crash_detected = true
		if native_exists:
			DirAccess.remove_absolute(ProjectSettings.globalize_path(_native_path))
	elif FileAccess.file_exists(_report_path):
		_last_crash_report = _read_text_file(_report_path)

	if sim_bridge != null and custom_dir.is_empty():
		_native_handler_installed = sim_bridge.install_crash_logger(ProjectSettings.globalize_path(_native_path))

	_trace_file = FileAccess.open(_trace_path, FileAccess.WRITE)
	_session_active = true
	_start_msec = Time.get_ticks_msec()

	var renderer := RenderingServer.get_current_rendering_method()
	var gpu := RenderingServer.get_video_adapter_name()
	var audio_drv := AudioServer.get_driver_name()
	var boot_detail := "os=%s %s model=%s renderer=%s gpu=%s audio=%s native_crash_handler=%s" % [
		OS.get_name(),
		OS.get_version(),
		OS.get_model_name(),
		renderer,
		gpu,
		audio_drv,
		str(_native_handler_installed),
	]
	mark("APP_BOOT", boot_detail, true)
	return _last_crash_detected


static func mark(tag: String, detail: String = "", flush_now: bool = false) -> void:
	if not _session_active:
		return
	var elapsed := maxi(0, Time.get_ticks_msec() - _start_msec)
	var suffix := "" if detail.is_empty() else " | " + detail
	var line := "[+%06dms] %s%s" % [elapsed, tag, suffix]
	_trace_lines.append(line)
	if _trace_lines.size() > MAX_MEMORY_LINES:
		_trace_lines = _trace_lines.slice(_trace_lines.size() - MAX_MEMORY_LINES)
	if _trace_file != null:
		_trace_file.store_line(line)
		if flush_now:
			_trace_file.flush()


static func mark_lifecycle(tag: String) -> void:
	mark(tag, "", true)


static func close_trace_file() -> void:
	if _trace_file != null:
		_trace_file.flush()
		_trace_file.close()
		_trace_file = null


static func has_unread_crash() -> bool:
	return _last_crash_detected


static func clear_unread_flag() -> void:
	_last_crash_detected = false


static func get_display_report() -> String:
	var sections := PackedStringArray()
	if not _last_crash_report.strip_edges().is_empty():
		sections.append(_last_crash_report.strip_edges())
	else:
		sections.append("=== LAST CRASH REPORT ===\n(no previous crash report archived)")

	var live_lines := _tail_packed_lines(_trace_lines, TAIL_LIVE_TRACE_LINES)
	var live_trace := "\n".join(live_lines) if not live_lines.is_empty() else "(no live breadcrumbs yet)"
	var live_section := "=== CURRENT SESSION LIVE TRACE ===\n%s\n\n--- Breadcrumbs (last %d lines) ---\n%s" % [
		_build_device_info(),
		TAIL_LIVE_TRACE_LINES,
		live_trace,
	]
	if not _is_custom_dir:
		var cur_log_info := _read_engine_log_tail("user://logs/godot.log", TAIL_ENGINE_LOG_LINES)
		live_section += "\n\n--- Current Godot Engine Log (%s, tail %d lines) ---\n%s" % [
			cur_log_info["source"],
			TAIL_ENGINE_LOG_LINES,
			cur_log_info["text"],
		]
	sections.append(live_section)
	return "\n\n".join(sections)


static func export_report_to_file() -> Dictionary:
	var text := get_display_report()
	var dl_dir := OS.get_system_dir(OS.SYSTEM_DIR_DOWNLOADS)
	if not dl_dir.is_empty():
		var dl_path := dl_dir.path_join(EXPORT_FILENAME)
		if _write_text_file(dl_path, text):
			return {"ok": true, "path": dl_path, "is_downloads": true}

	var fallback_path := ProjectSettings.globalize_path(_report_path)
	if _write_text_file(_report_path, text):
		return {"ok": true, "path": fallback_path, "is_downloads": false}

	return {"ok": false, "path": "", "is_downloads": false}


static func _build_crash_report(native_text: String, prev_trace_text: String) -> String:
	var parts := PackedStringArray()
	parts.append("=== DEVICE & RUNTIME ===\n" + _build_device_info())

	var native_body := native_text.strip_edges()
	if native_body.is_empty():
		native_body = "(none captured)"
	parts.append("=== NATIVE CRASH BACKTRACE ===\n" + native_body)

	var trace_tail := _tail_text_lines(prev_trace_text, TAIL_TRACE_LINES)
	if trace_tail.is_empty():
		trace_tail = "(none captured)"
	parts.append("=== PREVIOUS SESSION BREADCRUMBS (tail %d lines) ===\n%s" % [TAIL_TRACE_LINES, trace_tail])

	if not _is_custom_dir:
		var eng_log := _find_previous_engine_log_tail(TAIL_ENGINE_LOG_LINES)
		parts.append("=== PREVIOUS GODOT ENGINE LOG (tail %d lines) ===\n[source: %s]\n%s" % [
			TAIL_ENGINE_LOG_LINES,
			eng_log["source"],
			eng_log["text"],
		])

	return "\n\n".join(parts)


static func _build_device_info() -> String:
	var ver_str := str(Engine.get_version_info().get("string", ""))
	var is_headless := (DisplayServer.get_name() == "headless")
	var screen_str := "(headless)" if is_headless else str(DisplayServer.screen_get_size())
	var safe_str := "(headless)" if is_headless else str(DisplayServer.get_display_safe_area())
	var lines := PackedStringArray([
		"timestamp: %s" % Time.get_datetime_string_from_system(false, true),
		"os: %s %s" % [OS.get_name(), OS.get_version()],
		"model: %s" % OS.get_model_name(),
		"godot: %s" % ver_str,
		"display_server: %s" % DisplayServer.get_name(),
		"renderer: %s" % RenderingServer.get_current_rendering_method(),
		"gpu: %s" % RenderingServer.get_video_adapter_name(),
		"audio_driver: %s" % AudioServer.get_driver_name(),
		"screen_size: %s" % screen_str,
		"safe_area: %s" % safe_str,
		"is_mobile_platform: %s" % str(GraphicsSettings.is_mobile_platform()),
		"native_crash_handler: %s" % str(_native_handler_installed),
	])
	return "\n".join(lines)


static func _find_previous_engine_log_tail(max_lines: int) -> Dictionary:
	var logs_dir := "user://logs"
	var da := DirAccess.open(logs_dir)
	if da != null:
		var best_prev_path := ""
		var best_prev_mtime := -1
		da.list_dir_begin()
		var fname := da.get_next()
		while not fname.is_empty():
			if not da.current_is_dir() and fname.ends_with(".log") and fname != "godot.log":
				var full_path := logs_dir.path_join(fname)
				var mtime := FileAccess.get_modified_time(full_path)
				if mtime > best_prev_mtime:
					best_prev_mtime = mtime
					best_prev_path = full_path
			fname = da.get_next()
		da.list_dir_end()
		if not best_prev_path.is_empty():
			return _read_engine_log_tail(best_prev_path, max_lines)

	return _read_engine_log_tail("user://logs/godot.log", max_lines)


static func _read_engine_log_tail(path: String, max_lines: int) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"source": path, "text": "(log file not found)"}
	var content := _read_text_file(path)
	var tail := _tail_text_lines(content, max_lines)
	if tail.is_empty():
		tail = "(log file empty)"
	return {"source": path, "text": tail}


static func _get_last_non_empty_line(text: String) -> String:
	var lines := text.split("\n")
	for i in range(lines.size() - 1, -1, -1):
		var stripped := lines[i].strip_edges()
		if not stripped.is_empty():
			return stripped
	return ""


static func _tail_text_lines(text: String, max_lines: int) -> String:
	if text.is_empty():
		return ""
	var raw_lines := text.replace("\r\n", "\n").split("\n")
	while raw_lines.size() > 0 and raw_lines[raw_lines.size() - 1].is_empty():
		raw_lines.remove_at(raw_lines.size() - 1)
	if raw_lines.is_empty():
		return ""
	return "\n".join(_tail_packed_lines(raw_lines, max_lines))


static func _tail_packed_lines(lines: PackedStringArray, max_lines: int) -> PackedStringArray:
	if max_lines <= 0 or lines.size() <= max_lines:
		return lines
	return lines.slice(lines.size() - max_lines)


static func _read_text_file(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


static func _write_text_file(path: String, text: String) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.flush()
	f.close()
	return true
