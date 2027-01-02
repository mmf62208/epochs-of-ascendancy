class_name JsonDataLoader
extends RefCounted

## Central JSON-load choke point. With no enabled mods (the default) this is a
## thin parse of the on-disk file — base data is never written. When mods are
## enabled, overlays from user://mods/<id>/data/... are merged in listed
## load-order: the first (top) enabled mod wins overlapping fields.

static var _fast_no_mods: bool = false
static var _cache_generation: int = 0


static func reset_fast_path() -> void:
	_fast_no_mods = false
	_cache_generation += 1


## Monotonic token for consumers that cache data loaded through this class.
## Keeping this here avoids making ModManager depend statically on those
## consumers (which would create a cyclic script-load dependency).
static func cache_generation() -> int:
	return _cache_generation


static func load_dict(path: String, warn_missing: bool = true) -> Dictionary:
	var parsed: Variant = load_variant(path, warn_missing)
	if typeof(parsed) == TYPE_DICTIONARY:
		return parsed as Dictionary
	return {}


static func load_variant(path: String, warn_missing: bool = true) -> Variant:
	if _fast_no_mods:
		return parse_file(path, warn_missing)
	ModManager.ensure_scanned()
	if not ModManager.has_enabled_mods():
		_fast_no_mods = true
		return parse_file(path, warn_missing)
	var base: Variant = parse_file(path, warn_missing)
	return ModManager.apply_to_path(path, base)


static func parse_file(path: String, warn_missing: bool = true) -> Variant:
	if not FileAccess.file_exists(path):
		if warn_missing:
			push_warning("JsonDataLoader: missing %s" % path)
		return null
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		if warn_missing:
			push_warning("JsonDataLoader: could not open %s" % path)
		return null
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	var err := json.parse(text)
	if err != OK:
		if warn_missing:
			push_warning("JsonDataLoader: failed to parse %s: %s" % [path, json.get_error_message()])
		return null
	return json.data


## Covered families (routed callers). See docs/MODDING.md for the not-yet list.
static func covered_family_for(path: String) -> String:
	var p := path.replace("\\", "/")
	if p.begins_with("res://data/nations/"):
		return "nations"
	if p.begins_with("res://data/scenarios/"):
		return "scenarios"
	if p.begins_with("res://data/technology/"):
		return "technology"
	if p.begins_with("res://data/modules/") or p.begins_with("res://data/unit_templates/"):
		return "units_equipment"
	if p.begins_with("res://data/leaders/"):
		return "leaders"
	if p.begins_with("res://data/decisions/"):
		return "decisions"
	if p.begins_with("res://data/agents/") or p.begins_with("res://data/national/"):
		return "events_adjacent"
	if p.begins_with("res://data/production/"):
		return "production"
	if p.begins_with("res://data/combat/"):
		return "combat"
	if p.begins_with("res://data/"):
		return "data_other"
	return ""
