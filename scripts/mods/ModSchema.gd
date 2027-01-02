class_name ModSchema
extends RefCounted

## Compact JSON Schema subset for EOA data families. No extra dependencies.
## Overlay mode: required keys are not enforced (partial patches); op-dicts
## (`_replace` / `_append` / `_remove` / `_patch` / `_merge_by`) are allowed
## where an object or array is expected. Base mode enforces `required`.

const SCHEMA_DIR := "res://data/schemas/"

static var _cache: Dictionary = {} # id -> Dictionary schema
static var _known_nation_tags: Dictionary = {}
static var _technology_index: Dictionary = {}


static func reset_for_test() -> void:
	_cache.clear()
	_technology_index.clear()


static func loaded_schemas_for_test() -> Array:
	return _cache.keys()


static func bind_to_mod_manager() -> void:
	ModManager.overlay_check = Callable(ModSchema, "check_overlay")
	ModManager.skip_mod_on_overlay_error = true


static func schema_id_for_path(res_path: String) -> String:
	var p := res_path.replace("\\", "/")
	if p.ends_with("/mod.json"):
		return "mod_manifest"
	if p.ends_with("/load_order.json"):
		return "load_order"
	if p.begins_with("res://data/nations/"):
		return "nations"
	if p.begins_with("res://data/decisions/"):
		return "decisions"
	if p.begins_with("res://data/agents/"):
		return "missions"
	if p.begins_with("res://data/national/"):
		return "spirits"
	if p.begins_with("res://data/modules/"):
		return "module"
	if p.begins_with("res://data/unit_templates/"):
		return "unit_template"
	if p.begins_with("res://data/technology/starting/"):
		return "technology_starting"
	if p == "res://data/technology/research_rules.json":
		return "technology_research_rules"
	if p.begins_with("res://data/technology/"):
		return "technology_tree"
	if p.begins_with("res://data/production/"):
		return "production"
	if p == "res://data/combat/combat_rules.json":
		return "combat_rules"
	if p.begins_with("res://data/scenarios/"):
		if p.ends_with("campaign_rules_1936.json"):
			return "campaign_rules"
		return "scenario"
	if p.begins_with("res://data/leaders/"):
		if p.ends_with("traits.json") or p.ends_with("leader_traits.json"):
			return "leader_traits"
		if p.ends_with("doctrine_training_paths.json"):
			return "doctrine_paths"
		return "leaders"
	return ""


static func check_overlay(_mod_id: String, res_path: String, overlay: Variant) -> String:
	var sid := schema_id_for_path(res_path)
	if sid.is_empty():
		return "unknown target file %s (no schema for this path; family not covered)" % res_path
	var schema := _schema_for_path(res_path, sid)
	if schema.is_empty():
		return "missing schema '%s' for %s" % [sid, res_path]
	var err := validate(overlay, schema, "$", true, schema)
	if not err.is_empty():
		return err
	# Keyless / non-object / ambiguous _patch: merge against the base file (not
	# load_variant) and treat warnings as validation errors that skip the mod.
	var base: Variant = JsonDataLoader.parse_file(res_path, false)
	if base == null:
		return ""
	ModMerge.clear_patch_warnings()
	var merged: Variant = ModMerge.merge(base, overlay)
	var warns := ModMerge.patch_warnings()
	if not warns.is_empty():
		return "mod '%s' file '%s': %s" % [_mod_id, res_path, warns[0]]
	# COMBAT-RULES-MOD-1: an operator on a scalar (e.g. _append on a number) passes
	# the overlay check but changes the merged type. Reject that for combat rules.
	if sid == "combat_rules":
		var merged_err := validate(merged, schema, "$", false, schema)
		if not merged_err.is_empty():
			return "mod %s file %s: %s" % [_mod_id, res_path, merged_err]
	if sid == "technology_research_rules":
		var research_err := validate(merged, schema, "$", false, schema)
		if research_err.is_empty():
			research_err = semantic_validate_research_rules(merged)
		if not research_err.is_empty():
			return "mod %s file %s: %s" % [_mod_id, res_path, research_err]
	if sid == "technology_tree" and _research_slots_enabled():
		var tree_err := semantic_validate_technology_tree(merged)
		if not tree_err.is_empty():
			return "mod %s file %s: %s" % [_mod_id, res_path, tree_err]
	return ""


static func covered_roots() -> PackedStringArray:
	return PackedStringArray([
		"res://data/nations",
		"res://data/scenarios",
		"res://data/technology",
		"res://data/modules",
		"res://data/unit_templates",
		"res://data/leaders",
		"res://data/decisions",
		"res://data/production",
		"res://data/combat",
		"res://data/agents",
		"res://data/national",
	])


static func validate_all_base_files() -> PackedStringArray:
	var errors := PackedStringArray()
	for root in covered_roots():
		_walk_base_dir(root, errors)
	return errors


static func _walk_base_dir(abs_dir: String, errors: PackedStringArray) -> void:
	var dir := DirAccess.open(abs_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var child := abs_dir.path_join(name)
		if dir.current_is_dir():
			_walk_base_dir(child, errors)
		elif name.ends_with(".json") and not (".example." in name):
			var sid := schema_id_for_path(child)
			if sid.is_empty():
				name = dir.get_next()
				continue
			var parsed: Variant = JsonDataLoader.parse_file(child, false)
			if parsed == null:
				errors.append("%s: failed to parse base JSON" % child)
			else:
				var err := validate_base(child, parsed)
				if not err.is_empty():
					errors.append("%s: %s" % [child, err])
		name = dir.get_next()
	dir.list_dir_end()


static func validate_base(res_path: String, value: Variant) -> String:
	var sid := schema_id_for_path(res_path)
	if sid.is_empty():
		return "unknown target file %s" % res_path
	var schema := _schema_for_path(res_path, sid)
	if schema.is_empty():
		return "missing schema '%s'" % sid
	var err := validate(value, schema, "$", false, schema)
	if err.is_empty() and schema_id_for_path(res_path) == "technology_research_rules":
		err = semantic_validate_research_rules(value)
	if err.is_empty() and schema_id_for_path(res_path) == "technology_tree" and _research_slots_enabled():
		err = semantic_validate_technology_tree(value)
	return err


static func _schema_for_path(res_path: String, sid: String) -> Dictionary:
	if sid == "technology_tree" and _research_slots_enabled():
		return load_schema("technology_tree_research_slots")
	return load_schema(sid)


static func _research_slots_enabled() -> bool:
	return OS.get_environment("EOA_RESEARCH_SLOTS").strip_edges() == "1"


static func semantic_validate_technology_tree(value: Variant) -> String:
	if typeof(value) != TYPE_DICTIONARY:
		return "$: technology tree must be an object"
	var rules_limit := -1
	var tree: Dictionary = value as Dictionary
	for node_id in _sorted_keys(tree):
		var raw: Variant = tree[node_id]
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var node: Dictionary = raw as Dictionary
		var research: Variant = node.get("research", {})
		if typeof(research) != TYPE_DICTIONARY:
			return "$.%s.research: expected object" % str(node_id)
		var research_row: Dictionary = research as Dictionary
		if research_row.has("early_extra_cost_by_year"):
			var node_overrides: Variant = research_row["early_extra_cost_by_year"]
			if typeof(node_overrides) != TYPE_DICTIONARY:
				return "$.%s.research.early_extra_cost_by_year: expected object" % str(node_id)
			for year_key in _sorted_keys(node_overrides as Dictionary):
				var cost_value: Variant = (node_overrides as Dictionary)[year_key]
				if typeof(cost_value) != TYPE_INT and typeof(cost_value) != TYPE_FLOAT:
					return "$.%s.research.early_extra_cost_by_year.%s: expected number" % [str(node_id), str(year_key)]
				if float(cost_value) < 0.0:
					return "$.%s.research.early_extra_cost_by_year.%s: expected >= 0" % [str(node_id), str(year_key)]
				if rules_limit < 0:
					var rules_raw: Variant = JsonDataLoader.parse_file("res://data/technology/research_rules.json", false)
					var rules_data: Dictionary = rules_raw as Dictionary if typeof(rules_raw) == TYPE_DICTIONARY else {}
					var early_data: Variant = rules_data.get("early", {})
					rules_limit = 2
					if typeof(early_data) == TYPE_DICTIONARY and _is_integer((early_data as Dictionary).get("max_years")):
						rules_limit = int((early_data as Dictionary).get("max_years"))
				if not _canonical_positive_year(str(year_key)) or int(str(year_key)) > rules_limit:
					return "$.%s.research.early_extra_cost_by_year: invalid year key '%s'" % [str(node_id), str(year_key)]
		var unlocks: Variant = node.get("unlocks", [])
		if typeof(unlocks) != TYPE_ARRAY:
			return "$.%s.unlocks: expected array" % str(node_id)
		for unlock in unlocks as Array:
			if typeof(unlock) == TYPE_DICTIONARY and str((unlock as Dictionary).get("type", "")) == "research_slot" and str((unlock as Dictionary).get("cost_ref", "")) != "slots.cost":
				return "$.%s.unlocks: research_slot cost_ref must be slots.cost" % str(node_id)
	return _cross_check_starting_technology_ids()


static func semantic_validate_research_rules(value: Variant) -> String:
	if typeof(value) != TYPE_DICTIONARY:
		return "$: research rules must be an object"
	var root: Dictionary = value as Dictionary
	var early: Variant = root.get("early")
	if typeof(early) != TYPE_DICTIONARY:
		return "$.early: expected object"
	var e: Dictionary = early as Dictionary
	if not _is_integer(e.get("max_years")) or not _is_integer(e.get("visibility_years")):
		return "$.early.max_years/visibility_years: expected integer values"
	var max_years := int(e.get("max_years", -1))
	var visibility := int(e.get("visibility_years", -1))
	if max_years > visibility:
		return "$.early.max_years: must be <= visibility_years"
	var bands: Variant = e.get("extra_cost_by_year")
	if typeof(bands) != TYPE_DICTIONARY:
		return "$.early.extra_cost_by_year: expected object"
	for year in range(1, max_years + 1):
		if not (bands as Dictionary).has(str(year)):
			return "$.early.extra_cost_by_year: year bands must be contiguous through %d" % max_years
	var band_map: Dictionary = bands as Dictionary
	for key in _sorted_keys(band_map):
		if not _canonical_positive_year(str(key)) or int(str(key)) > max_years:
			return "$.early.extra_cost_by_year: invalid year key '%s'" % str(key)
	var categories := ["armor", "air", "naval", "industry", "electronics", "land_doctrine", "land", "strategic", "space"]
	var category_map: Variant = e.get("category_extra_cost_by_year")
	if typeof(category_map) != TYPE_DICTIONARY:
		return "$.early.category_extra_cost_by_year: expected object"
	var category_rows: Dictionary = category_map as Dictionary
	for category in _sorted_keys(category_rows):
		if str(category) not in categories:
			return "$.early.category_extra_cost_by_year: unknown category '%s'" % str(category)
		var overrides: Variant = category_rows[category]
		if typeof(overrides) != TYPE_DICTIONARY:
			return "$.early.category_extra_cost_by_year.%s: expected object" % str(category)
		for year_key in _sorted_keys(overrides as Dictionary):
			if not _canonical_positive_year(str(year_key)) or int(str(year_key)) > max_years:
				return "$.early.category_extra_cost_by_year.%s: invalid year key '%s'" % [str(category), str(year_key)]
	var discounts: Variant = root.get("discounts")
	if typeof(discounts) != TYPE_DICTIONARY:
		return "$.discounts: expected object"
	var diffusion: Variant = (discounts as Dictionary).get("diffusion")
	if typeof(diffusion) != TYPE_DICTIONARY:
		return "$.discounts.diffusion: expected object"
	var d: Dictionary = diffusion as Dictionary
	for threshold in ["min_completers", "high_adoption", "very_high_adoption"]:
		if not _is_integer(d.get(threshold)):
			return "$.discounts.diffusion.%s: expected integer" % threshold
	if int(d.get("min_completers", -1)) > int(d.get("high_adoption", -1)) or int(d.get("high_adoption", -1)) > int(d.get("very_high_adoption", -1)):
		return "$.discounts.diffusion: completer thresholds must be ordered"
	var catch_up: Variant = (discounts as Dictionary).get("catch_up")
	if typeof(catch_up) != TYPE_DICTIONARY:
		return "$.discounts.catch_up: expected object"
	var catch_rows: Dictionary = catch_up as Dictionary
	var known_by: Variant = catch_rows.get("known_by")
	if typeof(known_by) != TYPE_DICTIONARY:
		return "$.discounts.catch_up.known_by: expected object"
	for year_key in _sorted_keys(known_by as Dictionary):
		if not _canonical_positive_year(str(year_key)):
			return "$.discounts.catch_up.known_by: invalid year key '%s'" % str(year_key)
	var exclude_kinds: Variant = catch_rows.get("exclude_node_kinds")
	if typeof(exclude_kinds) != TYPE_ARRAY:
		return "$.discounts.catch_up.exclude_node_kinds: expected array"
	var slots: Variant = root.get("slots")
	if typeof(slots) != TYPE_DICTIONARY:
		return "$.slots: expected object"
	var third: Variant = (slots as Dictionary).get("third")
	if typeof(third) != TYPE_DICTIONARY:
		return "$.slots.third: expected object"
	var third_row: Dictionary = third as Dictionary
	var routes: Variant = third_row.get("routes")
	if typeof(routes) != TYPE_ARRAY or (routes as Array).is_empty():
		return "$.slots.third.routes: must be nonempty"
	var seen_routes: Dictionary = {}
	for route in routes as Array:
		if typeof(route) != TYPE_STRING:
			return "$.slots.third.routes: expected string route"
		if seen_routes.has(str(route)):
			return "$.slots.third.routes: routes must be unique"
		seen_routes[str(route)] = true
	if typeof(third_row.get("tie_break")) != TYPE_STRING:
		return "$.slots.third.tie_break: expected string"
	if not seen_routes.has(str(third_row.get("tie_break", ""))):
		return "$.slots.third.tie_break: must be in routes"
	var ai: Variant = root.get("ai")
	if typeof(ai) != TYPE_DICTIONARY:
		return "$.ai: expected object"
	var ai_row: Dictionary = ai as Dictionary
	if typeof(ai_row.get("slot_route_by_default")) != TYPE_STRING:
		return "$.ai.slot_route_by_default: expected string"
	if not seen_routes.has(str(ai_row.get("slot_route_by_default", ""))):
		return "$.ai.slot_route_by_default: must be in slots.third.routes"
	var earliest: Variant = third_row.get("earliest_non_opening")
	if typeof(earliest) != TYPE_DICTIONARY:
		return "$.slots.third.earliest_non_opening: expected object"
	for year_key in _sorted_keys(earliest as Dictionary):
		if not _canonical_positive_year(str(year_key)):
			return "$.slots.third.earliest_non_opening: invalid year key '%s'" % str(year_key)
	var eligibility: Variant = third_row.get("eligibility")
	if typeof(eligibility) != TYPE_DICTIONARY:
		return "$.slots.third.eligibility: expected object"
	for year_key in _sorted_keys(eligibility as Dictionary):
		if not _canonical_positive_year(str(year_key)):
			return "$.slots.third.eligibility: invalid year key '%s'" % str(year_key)
	for date_key in _sorted_keys(earliest as Dictionary):
		var date: Variant = (earliest as Dictionary)[date_key]
		if typeof(date) != TYPE_STRING:
			return "$.slots.third.earliest_non_opening.%s: expected date string" % str(date_key)
		if not _valid_date(str(date)):
			return "$.slots.third.earliest_non_opening: invalid calendar date '%s'" % str(date)
	var caps_raw: Variant = (slots as Dictionary).get("caps")
	if typeof(caps_raw) != TYPE_DICTIONARY:
		return "$.slots.caps: expected object"
	var caps: Dictionary = caps_raw as Dictionary
	var override_raw: Variant = caps.get("overrides")
	if typeof(override_raw) != TYPE_DICTIONARY:
		return "$.slots.caps.overrides: expected object"
	var override_map: Dictionary = override_raw as Dictionary
	for tag in _sorted_keys(override_map):
		if not _known_nation_tag(str(tag)):
			return "$.slots.caps.overrides: unknown nation tag '%s'" % str(tag)
		var override_value: Variant = override_map[tag]
		if typeof(override_value) != TYPE_DICTIONARY:
			return "$.slots.caps.overrides.%s: expected object" % str(tag)
		var override_row: Dictionary = override_value as Dictionary
		var from_year: Variant = override_row.get("from_year")
		if typeof(from_year) != TYPE_DICTIONARY:
			return "$.slots.caps.overrides.%s.from_year: expected object" % str(tag)
		for year_key in _sorted_keys(from_year as Dictionary):
			if not _canonical_positive_year(str(year_key)):
				return "$.slots.caps.overrides.%s.from_year: invalid year key '%s'" % [str(tag), str(year_key)]
	var earliest_slots: Variant = caps.get("earliest_year_by_slot")
	if typeof(earliest_slots) != TYPE_DICTIONARY:
		return "$.slots.caps.earliest_year_by_slot: expected object"
	for year_key in _sorted_keys(earliest_slots as Dictionary):
		if not _canonical_positive_year(str(year_key)):
			return "$.slots.caps.earliest_year_by_slot: invalid year key '%s'" % str(year_key)
	var cross_err := _cross_check_research_rule_ids(root)
	if not cross_err.is_empty():
		return cross_err
	return _cross_check_excluded_node_kinds(exclude_kinds as Array)


static func _is_integer(value: Variant) -> bool:
	# JSON numbers are parsed as floats.
	if typeof(value) == TYPE_INT:
		return true
	if typeof(value) == TYPE_FLOAT:
		var number: float = value
		return is_finite(number) and number == floor(number)
	return false


static func _sorted_keys(value: Dictionary) -> Array:
	var keys: Array = value.keys()
	keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	return keys


static func cross_check_research_rule_ids(ids: Array, field_path: String = "technology ID cross-check") -> String:
	var index := _load_technology_index()
	var known: Dictionary = index.get("ids", {}) as Dictionary
	for raw_id in ids:
		if typeof(raw_id) != TYPE_STRING:
			return "%s: expected string technology ID" % field_path
		var tech_id: String = raw_id as String
		if not known.has(tech_id) and tech_id not in PENDING_RS_D2_TECH_IDS:
			return "%s: unknown technology ID '%s' (not found in technology trees or starting-tech data)" % [field_path, tech_id]
	return ""


# The two third-slot routes are added to the tree by RS-D2. Remove this exception in that slice.
const PENDING_RS_D2_TECH_IDS := ["research_institutes_1936", "national_research_council"]


static func _cross_check_research_rule_ids(root: Dictionary) -> String:
	var slots_raw: Variant = root.get("slots")
	if typeof(slots_raw) != TYPE_DICTIONARY:
		return "$.slots: expected object"
	var third_raw: Variant = (slots_raw as Dictionary).get("third")
	if typeof(third_raw) != TYPE_DICTIONARY:
		return "$.slots.third: expected object"
	var third: Dictionary = third_raw as Dictionary
	var routes_raw: Variant = third.get("routes")
	if typeof(routes_raw) != TYPE_ARRAY:
		return "$.slots.third.routes: expected array"
	var err := cross_check_research_rule_ids(routes_raw as Array, "$.slots.third.routes")
	if not err.is_empty():
		return err
	err = cross_check_research_rule_ids([third.get("tie_break")], "$.slots.third.tie_break")
	if not err.is_empty():
		return err
	var ai_raw: Variant = root.get("ai")
	if typeof(ai_raw) != TYPE_DICTIONARY:
		return "$.ai: expected object"
	err = cross_check_research_rule_ids([(ai_raw as Dictionary).get("slot_route_by_default")], "$.ai.slot_route_by_default")
	if not err.is_empty():
		return err
	return _cross_check_starting_technology_ids()

static func _cross_check_excluded_node_kinds(raw_kinds: Array) -> String:
	var index := _load_technology_index()
	var kinds: Dictionary = index.get("node_kinds", {}) as Dictionary
	for raw_kind in raw_kinds:
		if typeof(raw_kind) != TYPE_STRING:
			return "$.discounts.catch_up.exclude_node_kinds: expected string node kind"
		var kind: String = raw_kind as String
		if not kinds.has(kind):
			return "$.discounts.catch_up.exclude_node_kinds: unknown node kind '%s'" % kind
	return ""


static func _cross_check_starting_technology_ids() -> String:
	var index := _load_technology_index()
	var known: Dictionary = index.get("ids", {}) as Dictionary
	var starting: Dictionary = index.get("starting_ids", {}) as Dictionary
	for tech_id in _sorted_keys(starting):
		if not known.has(str(tech_id)):
			return "technology starting data: unknown technology ID '%s'" % str(tech_id)
	return ""


static func _load_technology_index() -> Dictionary:
	if not _technology_index.is_empty():
		return _technology_index
	var ids: Dictionary = {}
	var kinds: Dictionary = {}
	var starting_ids: Dictionary = {}
	var tree_paths: Array = _technology_json_paths("res://data/technology/trees")
	for path_variant in tree_paths:
		var path: String = path_variant as String
		var parsed: Variant = JsonDataLoader.parse_file(path, false)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		for node_key in _sorted_keys(parsed as Dictionary):
			var node_raw: Variant = (parsed as Dictionary)[node_key]
			if typeof(node_raw) != TYPE_DICTIONARY:
				continue
			var node: Dictionary = node_raw as Dictionary
			var node_id: String = str(node.get("id", node_key))
			if not node_id.is_empty():
				ids[node_id] = true
			var node_kind: Variant = node.get("node_kind")
			if typeof(node_kind) == TYPE_STRING:
				kinds[node_kind as String] = true
	for path_variant in _technology_json_paths("res://data/technology/starting"):
		var path: String = path_variant as String
		var parsed: Variant = JsonDataLoader.parse_file(path, false)
		if typeof(parsed) != TYPE_DICTIONARY:
			continue
		var root: Dictionary = parsed as Dictionary
		var defaults: Variant = root.get("defaults")
		if typeof(defaults) == TYPE_DICTIONARY:
			_add_starting_ids((defaults as Dictionary).get("completed"), starting_ids)
		var countries: Variant = root.get("countries")
		if typeof(countries) == TYPE_DICTIONARY:
			for country in _sorted_keys(countries as Dictionary):
				var country_raw: Variant = (countries as Dictionary)[country]
				if typeof(country_raw) == TYPE_DICTIONARY:
					_add_starting_ids((country_raw as Dictionary).get("completed"), starting_ids)
	_technology_index = {"ids": ids, "node_kinds": kinds, "starting_ids": starting_ids}
	return _technology_index


static func _add_starting_ids(raw: Variant, target: Dictionary) -> void:
	if typeof(raw) != TYPE_ARRAY:
		return
	for item in raw as Array:
		if typeof(item) == TYPE_STRING:
			target[item as String] = true


static func _technology_json_paths(root: String) -> Array:
	var paths: Array = []
	var dir := DirAccess.open(root)
	if dir == null:
		return paths
	var names: Array = []
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if not name.begins_with("."):
			names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	names.sort()
	for entry_name in names:
		var path: String = root.path_join(entry_name)
		if entry_name.ends_with(".example.json"):
			continue
		if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path)):
			paths.append_array(_technology_json_paths(path))
		elif entry_name.ends_with(".json"):
			paths.append(path)
	return paths


static func _canonical_positive_year(raw: String) -> bool:
	return raw == str(int(raw)) and int(raw) > 0


static func _valid_date(raw: String) -> bool:
	if raw.length() != 10 or raw[4] != "-" or raw[7] != "-":
		return false
	var y := int(raw.substr(0, 4)); var m := int(raw.substr(5, 2)); var day := int(raw.substr(8, 2))
	if str(y).pad_zeros(4) != raw.substr(0, 4) or str(m).pad_zeros(2) != raw.substr(5, 2) or str(day).pad_zeros(2) != raw.substr(8, 2):
		return false
	if m < 1 or m > 12 or day < 1:
		return false
	var days := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
	if m == 2 and (y % 4 == 0 and (y % 100 != 0 or y % 400 == 0)):
		days[1] = 29
	return day <= days[m - 1]


static func _known_nation_tag(tag: String) -> bool:
	if tag.length() < 2 or tag.length() > 5 or tag != tag.to_upper() or not tag.is_valid_identifier():
		return false
	if _known_nation_tags.is_empty():
		for path in ["res://data/nations/nation_tags1.json", "res://data/scenarios/world_accurate.json", "res://data/scenarios/1936.json"]:
			var parsed: Variant = JsonDataLoader.parse_file(path, false)
			if typeof(parsed) != TYPE_DICTIONARY:
				continue
			var rows: Variant = (parsed as Dictionary).get("tags", (parsed as Dictionary).get("countries", []))
			if typeof(rows) != TYPE_ARRAY:
				continue
			for row in rows as Array:
				if typeof(row) == TYPE_DICTIONARY:
					_known_nation_tags[str((row as Dictionary).get("tag", ""))] = true
		var ownership: Variant = JsonDataLoader.parse_file("res://data/provinces_world_accurate/province_ownership_1936.json", false)
		if typeof(ownership) == TYPE_DICTIONARY and typeof((ownership as Dictionary).get("owners")) == TYPE_DICTIONARY:
			for owner in ((ownership as Dictionary)["owners"] as Dictionary).values():
				_known_nation_tags[str(owner)] = true
		var starting: Variant = JsonDataLoader.parse_file("res://data/technology/starting/1936.json", false)
		if typeof(starting) == TYPE_DICTIONARY and typeof((starting as Dictionary).get("countries")) == TYPE_DICTIONARY:
			for country in ((starting as Dictionary)["countries"] as Dictionary).keys():
				_known_nation_tags[str(country)] = true
	return _known_nation_tags.has(tag)


static func load_schema(schema_id: String) -> Dictionary:
	if _cache.has(schema_id):
		return _cache[schema_id] as Dictionary
	var path := SCHEMA_DIR.path_join("%s.json" % schema_id)
	if not FileAccess.file_exists(path):
		_cache[schema_id] = {}
		return {}
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		push_error("ModSchema: failed to parse %s" % path)
		_cache[schema_id] = {}
		return {}
	_cache[schema_id] = json.data
	return json.data as Dictionary


static func validate(
	value: Variant,
	schema: Dictionary,
	json_path: String,
	overlay_mode: bool,
	root: Dictionary,
) -> String:
	schema = _resolve_ref(schema, root)
	if overlay_mode and ModMerge.is_op_dict(value):
		return _validate_op_dict(value as Dictionary, schema, json_path, overlay_mode, root)

	var type_err := _check_type(value, schema, json_path)
	if not type_err.is_empty():
		return type_err

	if schema.has("enum") and typeof(schema["enum"]) == TYPE_ARRAY:
		if not _enum_ok(value, schema["enum"]):
			return "%s: expected one of %s, found %s" % [json_path, str(schema["enum"]), _found(value)]

	if typeof(value) == TYPE_DICTIONARY:
		return _validate_object(value as Dictionary, schema, json_path, overlay_mode, root)
	if typeof(value) == TYPE_ARRAY:
		return _validate_array(value as Array, schema, json_path, overlay_mode, root)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return _validate_number(value, schema, json_path)
	return ""


static func _validate_object(
	obj: Dictionary,
	schema: Dictionary,
	json_path: String,
	overlay_mode: bool,
	root: Dictionary,
) -> String:
	var props: Dictionary = schema.get("properties", {}) if typeof(schema.get("properties", {})) == TYPE_DICTIONARY else {}
	if not overlay_mode and schema.has("required") and typeof(schema["required"]) == TYPE_ARRAY:
		for req in schema["required"] as Array:
			var key := str(req)
			if not obj.has(key):
				return "%s: missing required field '%s'" % [json_path, key]
	var object_keys: Array = obj.keys()
	if root.get("$id", "") in ["technology_research_rules", "technology_tree_research_slots"]:
		object_keys.sort_custom(func(a: Variant, b: Variant) -> bool: return str(a) < str(b))
	for key in object_keys:
		var k := str(key)
		if k.begins_with("_"):
			continue
		var child_path := json_path + "." + k if json_path != "$" else "$." + k
		if json_path == "$":
			child_path = "$." + k
		if props.has(k) and typeof(props[k]) == TYPE_DICTIONARY:
			var pschema: Dictionary = props[k]
			if overlay_mode and bool(pschema.get("x-mod-forbidden", false)):
				return "%s: mods cannot change %s (would swap the province ID set)" % [child_path, k]
			var err := validate(obj[key], pschema, child_path, overlay_mode, root)
			if not err.is_empty():
				return err
			continue
		var addl: Variant = schema.get("additionalProperties", true)
		if typeof(addl) == TYPE_BOOL:
			if addl == false:
				return "%s: unexpected field '%s'" % [json_path, k]
		elif typeof(addl) == TYPE_DICTIONARY:
			var err2 := validate(obj[key], addl as Dictionary, child_path, overlay_mode, root)
			if not err2.is_empty():
				return err2
	return ""


static func _validate_array(
	arr: Array,
	schema: Dictionary,
	json_path: String,
	overlay_mode: bool,
	root: Dictionary,
) -> String:
	if not schema.has("items"):
		return ""
	var items_schema: Variant = schema["items"]
	if typeof(items_schema) != TYPE_DICTIONARY:
		return ""
	for i in range(arr.size()):
		var err := validate(arr[i], items_schema as Dictionary, "%s[%d]" % [json_path, i], overlay_mode, root)
		if not err.is_empty():
			return err
	return ""


static func _validate_number(value: Variant, schema: Dictionary, json_path: String) -> String:
	var n := float(value)
	if schema.has("minimum") and n < float(schema["minimum"]):
		return "%s: expected >= %s, found %s" % [json_path, str(schema["minimum"]), str(value)]
	if schema.has("maximum") and n > float(schema["maximum"]):
		return "%s: expected <= %s, found %s" % [json_path, str(schema["maximum"]), str(value)]
	return ""


static func _validate_op_dict(
	ops: Dictionary,
	schema: Dictionary,
	json_path: String,
	overlay_mode: bool,
	root: Dictionary,
) -> String:
	if ops.has(ModMerge.OP_REPLACE):
		return validate(ops[ModMerge.OP_REPLACE], schema, json_path + "._replace", overlay_mode, root)
	var want := str(schema.get("type", ""))
	var object_like := want == "object" or (
		want.is_empty() and schema.has("properties") and not schema.has("items")
	)
	if object_like:
		for op_key in [ModMerge.OP_APPEND, ModMerge.OP_PATCH, ModMerge.OP_REMOVE]:
			if ops.has(op_key):
				return "%s: operator %s is not allowed on object (would change type to array)" % [json_path, op_key]
	var items_schema: Dictionary = {}
	var items_raw: Variant = schema.get("items", null)
	if typeof(items_raw) == TYPE_DICTIONARY:
		items_schema = items_raw as Dictionary
	for op_key in [ModMerge.OP_APPEND, ModMerge.OP_PATCH]:
		if not ops.has(op_key):
			continue
		var spec: Variant = ops[op_key]
		var list: Array = spec as Array if typeof(spec) == TYPE_ARRAY else [spec]
		if not items_schema.is_empty():
			for i in range(list.size()):
				var err := validate(list[i], items_schema, "%s.%s[%d]" % [json_path, op_key, i], overlay_mode, root)
				if not err.is_empty():
					return err
	if ops.has(ModMerge.OP_MERGE_BY) and typeof(ops[ModMerge.OP_MERGE_BY]) != TYPE_STRING:
		return "%s._merge_by: expected string, found %s" % [json_path, _found(ops[ModMerge.OP_MERGE_BY])]
	return ""


static func _check_type(value: Variant, schema: Dictionary, json_path: String) -> String:
	if not schema.has("type"):
		return ""
	var want: Variant = schema["type"]
	var types: Array = want as Array if typeof(want) == TYPE_ARRAY else [want]
	for t in types:
		if _type_matches(value, str(t)):
			return ""
	return "%s: expected %s, found %s" % [json_path, str(want), _found(value)]


static func _type_matches(value: Variant, want: String) -> bool:
	var vt := typeof(value)
	match want:
		"object":
			return vt == TYPE_DICTIONARY
		"array":
			return vt == TYPE_ARRAY
		"string":
			return vt == TYPE_STRING
		"boolean":
			return vt == TYPE_BOOL
		"null":
			return vt == TYPE_NIL
		"integer":
			if vt == TYPE_INT:
				return true
			if vt == TYPE_FLOAT:
				return is_equal_approx(float(value), roundf(float(value)))
			return false
		"number":
			return vt == TYPE_INT or vt == TYPE_FLOAT
	return true


static func _found(value: Variant) -> String:
	var tn := _type_name(typeof(value))
	if typeof(value) == TYPE_STRING:
		return "string %s" % JSON.stringify(value)
	if typeof(value) == TYPE_BOOL:
		return "boolean %s" % str(value)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return "%s %s" % [tn, str(value)]
	return tn


static func _type_name(vt: int) -> String:
	match vt:
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "boolean"
		TYPE_INT:
			return "integer"
		TYPE_FLOAT:
			return "number"
		TYPE_STRING:
			return "string"
		TYPE_DICTIONARY:
			return "object"
		TYPE_ARRAY:
			return "array"
	return "type_%d" % vt


static func _enum_ok(value: Variant, options: Array) -> bool:
	for opt in options:
		if typeof(opt) == typeof(value) and opt == value:
			return true
		if str(opt) == str(value):
			return true
	return false


static func _resolve_ref(schema: Dictionary, root: Dictionary) -> Dictionary:
	if not schema.has("$ref"):
		return schema
	var ref := str(schema["$ref"])
	if not ref.begins_with("#/$defs/"):
		return schema
	var name := ref.substr(8)
	var defs: Variant = root.get("$defs", {})
	if typeof(defs) != TYPE_DICTIONARY:
		return schema
	var found: Variant = (defs as Dictionary).get(name, {})
	if typeof(found) != TYPE_DICTIONARY:
		return schema
	return found as Dictionary
