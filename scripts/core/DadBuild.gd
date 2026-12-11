# scripts/core/DadBuild.gd
## One switch for the one-nation "dad build". Static only: no autoload, no scene tree.
## Default off. Callers that pass the full nation/era list get that same list back
## when the switch is off, so a normal build does not read this file.
class_name DadBuild
extends RefCounted

const PATH := "res://data/settings/dad_build.json"
const ALLOWED_ERAS: Array[int] = [1918, 1936, 2026]

static var _loaded: bool = false
static var _ok: bool = false
static var _nations: Array[String] = []
static var _eras: Array[int] = []
static var _default_nation: String = ""
static var _error: String = ""


static func is_on() -> bool:
	if OS.has_feature("dad_build"):
		return true
	if bool(ProjectSettings.get_setting("eoa/dad_build", false)):
		return true
	return OS.get_environment("EOA_DAD_BUILD").strip_edges() == "1"


## Full list when the switch is off. When on, the full list filtered to the file, in full's order.
static func title_nations(full: Array) -> Array:
	if not is_on():
		return full
	_ensure()
	if not _ok:
		return []
	var out: Array = []
	for item in full:
		var tag := str(item).strip_edges().to_upper()
		if _nations.has(tag):
			out.append(tag)
	return out


## Full list when the switch is off. When on, years from the file that are also in full, in full's order.
static func eras(full: Array) -> Array:
	if not is_on():
		return full
	_ensure()
	if not _ok:
		return []
	var out: Array = []
	for item in full:
		var year := int(item)
		if _eras.has(year):
			out.append(year)
	return out


## "GER" when the switch is off. Never substitutes GER when the file failed to load.
static func default_nation() -> String:
	if not is_on():
		return "GER"
	_ensure()
	if not _ok:
		return ""
	return _default_nation


## True when off. When on, true if any dad nation has a first-session guide spec.
static func shows_tutorial() -> bool:
	if not is_on():
		return true
	_ensure()
	if not _ok:
		return false
	return not guide_nations().is_empty()


## Dad-list nations that have a guide spec. Empty when the switch is off or the file failed.
static func guide_nations() -> Array[String]:
	var out: Array[String] = []
	if not is_on():
		return out
	_ensure()
	if not _ok:
		return out
	var domain := load("res://scripts/core/TutorialGuideDomain.gd") as GDScript
	if domain == null or not domain.has_method("has_guide_for"):
		if _nations.has("GER"):
			out.append("GER")
		return out
	for tag in _nations:
		if bool(domain.call("has_guide_for", tag, true)):
			out.append(tag)
	return out


## False when the switch is off. Surfaces: systems, trade_market, more, signal_graph, debug, tutorial.
static func hide(surface: String) -> bool:
	if not is_on():
		return false
	var key := surface.strip_edges().to_lower()
	if key == "tutorial":
		return not shows_tutorial()
	return (
		key == "systems"
		or key == "system_toggles"
		or key == "trade"
		or key == "trade_market"
		or key == "more"
		or key == "nav_overflow"
		or key == "signal_graph"
		or key == "f11"
		or key == "debug"
		or key == "dev_menu"
	)


## Empty string when doc is valid. Otherwise "PATH: problem" and push_error. No GER substitute, no ok-empty list.
static func schema_error(doc: Variant) -> String:
	var problem := _schema_problem(doc)
	if problem.is_empty():
		return ""
	return _fail_msg(problem)


## Same text the loader uses when a path is absent. Empty when the file exists.
static func missing_file_error(path: String) -> String:
	if FileAccess.file_exists(path):
		return ""
	var msg := "%s: file missing" % path
	push_error(msg)
	return msg


## Parse text the way the loader does. Empty when the text is a valid dad_build document.
static func json_text_error(text: String) -> String:
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		return _fail_msg("invalid JSON")
	return schema_error(parsed)


static func load_error() -> String:
	_ensure()
	return _error


static func reset_for_test() -> void:
	_loaded = false
	_ok = false
	_nations = []
	_eras = []
	_default_nation = ""
	_error = ""


static func _fail_msg(problem: String) -> String:
	var msg := "%s: %s" % [PATH, problem]
	push_error(msg)
	return msg


static func _ensure() -> void:
	if _loaded:
		return
	_loaded = true
	_ok = false
	_nations = []
	_eras = []
	_default_nation = ""
	_error = ""
	if not FileAccess.file_exists(PATH):
		_error = _fail_msg("file missing")
		return
	var f := FileAccess.open(PATH, FileAccess.READ)
	if f == null:
		_error = _fail_msg("file unreadable")
		return
	var text := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		_error = _fail_msg("invalid JSON")
		return
	var problem := _schema_problem(parsed)
	if not problem.is_empty():
		_error = _fail_msg(problem)
		return
	_apply_valid(parsed as Dictionary)


static func _apply_valid(doc: Dictionary) -> void:
	_nations = []
	var nations: Array = doc["nations"]
	for item in nations:
		_nations.append(str(item).strip_edges().to_upper())
	_eras = []
	var eras: Array = doc["eras"]
	for item in eras:
		_eras.append(int(item))
	_default_nation = str(doc["default_nation"]).strip_edges().to_upper()
	_ok = true
	_error = ""


static func _schema_problem(doc: Variant) -> String:
	if not (doc is Dictionary):
		return "root is not an object"
	var d: Dictionary = doc
	if not d.has("nations"):
		return "missing key 'nations'"
	if not d.has("eras"):
		return "missing key 'eras'"
	if not d.has("default_nation"):
		return "missing key 'default_nation'"
	var nations_v: Variant = d["nations"]
	if not (nations_v is Array):
		return "nations is not an array"
	var eras_v: Variant = d["eras"]
	if not (eras_v is Array):
		return "eras is not an array"
	var nations: Array = nations_v
	if nations.is_empty():
		return "nations is empty"
	var eras: Array = eras_v
	if eras.is_empty():
		return "eras is empty"
	var known: Array[String] = _known_title_tags()
	if known.is_empty():
		return "LIVING_TITLE_NATIONS unavailable"
	var normalized: Array[String] = []
	for item in nations:
		if not (item is String):
			return "nations entry is not a string"
		var tag := str(item).strip_edges().to_upper()
		if tag.is_empty() or not known.has(tag):
			return "nation '%s' is not in LIVING_TITLE_NATIONS" % tag
		normalized.append(tag)
	var def_v: Variant = d["default_nation"]
	if not (def_v is String):
		return "default_nation is not a string"
	var def := str(def_v).strip_edges().to_upper()
	if not normalized.has(def):
		return "default_nation '%s' is not in nations" % def
	for era_v in eras:
		var era_n := _whole_number(era_v)
		if era_n < 0:
			return "eras entry is not a number"
		if not ALLOWED_ERAS.has(era_n):
			return "era %d is not in [1918, 1936, 2026]" % era_n
	return ""


static func _known_title_tags() -> Array[String]:
	var out: Array[String] = []
	var scr := load("res://scripts/ui/LivingTitleBoot.gd") as GDScript
	if scr == null:
		return out
	var raw: Variant = scr.get_script_constant_map().get("LIVING_TITLE_NATIONS", [])
	if not (raw is Array):
		return out
	for item in raw as Array:
		var tag := str(item).strip_edges().to_upper()
		if not tag.is_empty():
			out.append(tag)
	return out


static func _whole_number(v: Variant) -> int:
	var t: int = typeof(v)
	if t == TYPE_INT:
		return int(v)
	if t == TYPE_FLOAT:
		var f: float = float(v)
		if is_nan(f) or is_inf(f) or f != floor(f):
			return -1
		return int(f)
	return -1
