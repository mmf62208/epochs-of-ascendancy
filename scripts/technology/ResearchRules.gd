class_name ResearchRules
extends RefCounted

const RULES_PATH := "res://data/technology/research_rules.json"
const ENV_KEY := "EOA_RESEARCH_SLOTS"

static var _loaded := false
static var _rules: Dictionary = {}
static var _loaded_generation: int = -1


static func enabled() -> bool:
	return OS.get_environment(ENV_KEY).strip_edges() == "1"


static func reset_cache_for_test() -> void:
	_loaded = false
	_rules = {}
	_loaded_generation = -1


static func rules() -> Dictionary:
	if not enabled():
		return {}
	_ensure_loaded()
	return _rules.duplicate(true)


static func early_extra_cost(node: Dictionary, year: int) -> float:
	if not enabled():
		return 0.0
	var cfg := rules()
	if typeof(cfg.get("early")) != TYPE_DICTIONARY:
		return 0.0
	if year < 1 or year > int((cfg["early"] as Dictionary).get("max_years", 0)):
		return 0.0
	var research: Variant = node.get("research", {})
	if typeof(research) == TYPE_DICTIONARY:
		var node_bands: Variant = (research as Dictionary).get("early_extra_cost_by_year", {})
		if typeof(node_bands) == TYPE_DICTIONARY and (node_bands as Dictionary).has(str(year)):
			return float((node_bands as Dictionary)[str(year)])
	var early: Dictionary = cfg.get("early", {})
	var category := ""
	if typeof(research) == TYPE_DICTIONARY:
		category = str((research as Dictionary).get("category", ""))
	var category_map: Variant = early.get("category_extra_cost_by_year", {})
	if typeof(category_map) == TYPE_DICTIONARY:
		var category_bands: Variant = (category_map as Dictionary).get(category, {})
		if typeof(category_bands) == TYPE_DICTIONARY and (category_bands as Dictionary).has(str(year)):
			return float((category_bands as Dictionary)[str(year)])
	var base_bands: Variant = early.get("extra_cost_by_year", {})
	if typeof(base_bands) == TYPE_DICTIONARY:
		return float((base_bands as Dictionary).get(str(year), 0.0))
	return 0.0


static func _ensure_loaded() -> void:
	var generation: int = JsonDataLoader.cache_generation()
	if _loaded and _loaded_generation == generation:
		return
	_loaded = true
	_loaded_generation = generation
	_rules = {}
	if not enabled():
		return
	var parsed := JsonDataLoader.load_dict(RULES_PATH, false)
	if parsed.is_empty():
		return
	var err := ModSchema.validate_base(RULES_PATH, parsed)
	if not err.is_empty():
		push_warning("ResearchRules: invalid research rules: %s" % err)
		return
	_rules = parsed.duplicate(true)
	_warn_deprecated_tree_key_once()


static func _warn_deprecated_tree_key_once() -> void:
	ModManager.ensure_scanned()
	if not ModManager.has_enabled_mods():
		return
	for entry in ModManager.technology_tree_mod_overlays():
		var overlay: Variant = JsonDataLoader.parse_file(str(entry["file_path"]), false)
		if _contains_deprecated_key(overlay):
			push_warning("ResearchRules: mod '%s' sets research.ahead_of_time_penalty_per_year, which is deprecated and ignored while EOA_RESEARCH_SLOTS is enabled" % str(entry["mod_id"]))
			return


static func _contains_deprecated_key(value: Variant) -> bool:
	if typeof(value) == TYPE_DICTIONARY:
		var d: Dictionary = value
		for key in d.keys():
			if str(key) == "ahead_of_time_penalty_per_year" or _contains_deprecated_key(d[key]):
				return true
	elif typeof(value) == TYPE_ARRAY:
		for item in value as Array:
			if _contains_deprecated_key(item):
				return true
	return false
