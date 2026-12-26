# scripts/ui/NotificationPreferences.gd
## Player toast duration / manual-dismiss. Lives in user:// so it does not
## touch campaign save or simulation determinism.
class_name NotificationPreferences
extends RefCounted

const PATH := "user://notification_prefs.json"
## Doubled from the previous news-toast default of 6s.
const DEFAULT_DURATION_SEC := 12.0
## Doubled from the previous show_toast default of 3s.
const DEFAULT_SIMPLE_DURATION_SEC := 6.0
const MIN_DURATION_SEC := 3.0
const MAX_DURATION_SEC := 30.0
const DEFAULT_AUTO_PAUSE_RESEARCH := false

static var _cache: Dictionary = {}
static var _loaded: bool = false


static func duration_sec() -> float:
	_ensure_loaded()
	return clampf(float(_cache.get("duration_sec", DEFAULT_DURATION_SEC)), MIN_DURATION_SEC, MAX_DURATION_SEC)


static func manual_dismiss() -> bool:
	_ensure_loaded()
	return bool(_cache.get("manual_dismiss", false))


static func set_duration_sec(value: float) -> void:
	_ensure_loaded()
	_cache["duration_sec"] = clampf(value, MIN_DURATION_SEC, MAX_DURATION_SEC)
	_save()


static func set_manual_dismiss(on: bool) -> void:
	_ensure_loaded()
	_cache["manual_dismiss"] = on
	_save()


static func auto_pause_on_research_complete() -> bool:
	_ensure_loaded()
	return bool(_cache.get("auto_pause_on_research_complete", DEFAULT_AUTO_PAUSE_RESEARCH))


static func set_auto_pause_on_research_complete(on: bool) -> void:
	_ensure_loaded()
	_cache["auto_pause_on_research_complete"] = on
	_save()


static func reload_from_disk() -> void:
	_loaded = false
	_ensure_loaded()


static func reset_for_test() -> void:
	_cache = {
		"duration_sec": DEFAULT_DURATION_SEC,
		"manual_dismiss": false,
		"auto_pause_on_research_complete": DEFAULT_AUTO_PAUSE_RESEARCH,
	}
	_loaded = true


static func effective_news_duration() -> float:
	if manual_dismiss():
		return -1.0
	return duration_sec()


static func effective_simple_duration(_requested_sec: float) -> float:
	if manual_dismiss():
		return -1.0
	# Settings slider is the player-facing timer for every HUD toast.
	return duration_sec()


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_cache = {
		"duration_sec": DEFAULT_DURATION_SEC,
		"manual_dismiss": false,
		"auto_pause_on_research_complete": DEFAULT_AUTO_PAUSE_RESEARCH,
	}
	if not FileAccess.file_exists(PATH):
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		return
	var txt := f.get_as_text()
	f.close()
	var parser := JSON.new()
	if parser.parse(txt) != OK or not (parser.data is Dictionary):
		return
	var data: Dictionary = parser.data
	if data.has("duration_sec"):
		_cache["duration_sec"] = clampf(float(data.get("duration_sec", DEFAULT_DURATION_SEC)), MIN_DURATION_SEC, MAX_DURATION_SEC)
	if data.has("manual_dismiss"):
		_cache["manual_dismiss"] = bool(data.get("manual_dismiss", false))
	if data.has("auto_pause_on_research_complete"):
		_cache["auto_pause_on_research_complete"] = bool(
			data.get("auto_pause_on_research_complete", DEFAULT_AUTO_PAUSE_RESEARCH)
		)


static func _save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_cache, "  "))
	f.close()
