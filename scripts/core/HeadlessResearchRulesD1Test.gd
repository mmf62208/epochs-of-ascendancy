extends SceneTree

## RS-D1 data/schema/loader coverage. Fixtures live only under isolated user://mods.

const RULES_PATH := "res://data/technology/research_rules.json"
const TREE_PATH := "res://data/technology/trees/support_radio.json"
const PROD_PATH := "res://data/production/production_line_rules.json"
var _failures := 0
var _old_switch := ""
var _old_switch_present := false
var _env_saved := false


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessResearchRulesD1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessResearchRulesD1Test: ", msg)


func _restore_environment() -> void:
	if not _env_saved:
		return
	if _old_switch_present:
		OS.set_environment("EOA_RESEARCH_SLOTS", _old_switch)
	else:
		OS.unset_environment("EOA_RESEARCH_SLOTS")
	_env_saved = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		_restore_environment()


func _run() -> void:
	_old_switch_present = OS.has_environment("EOA_RESEARCH_SLOTS")
	_old_switch = OS.get_environment("EOA_RESEARCH_SLOTS")
	_env_saved = true
	_run_body()
	_restore_environment()
	_write_json("user://mods/load_order.json", {"mods": []})
	_reset()
	print("HeadlessResearchRulesD1Test: RESULT=", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)


func _run_body() -> void:
	_case_switch_off_schema_guard()
	OS.set_environment("EOA_RESEARCH_SLOTS", "")
	_write_json("user://mods/load_order.json", {"mods": []})
	_reset()
	if not ResearchRules.rules().is_empty():
		_fail("switch-off loader returned data")
	else:
		_pass("unset/off switch returns empty without loading")
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	_reset()
	_case_base()
	_case_direct_invalids()
	_case_nested_type_safety()
	_case_deterministic_errors()
	_case_cross_checks()
	_case_overlay_loader()
	_case_legacy_differential()
	_case_tree_schema()


func _case_switch_off_schema_guard() -> void:
	var tree: Variant = _raw(TREE_PATH)
	var valid_overlay := {"legacy_node": {"requirements": "legacy metadata", "unlocks": ["legacy unlock"]}}
	var invalid_overlay := {"bad_node": {"requirements": [], "unlocks": "wrong"}}
	for switch_value in ["__unset__", "0"]:
		if switch_value == "__unset__":
			OS.unset_environment("EOA_RESEARCH_SLOTS")
		else:
			OS.set_environment("EOA_RESEARCH_SLOTS", switch_value)
		_reset()
		_write_tree_mod("rsd1_off_valid_%s" % switch_value, valid_overlay)
		_write_tree_mod("rsd1_off_invalid_%s" % switch_value, invalid_overlay)
		_write_json("user://mods/load_order.json", {"mods": [
			{"id": "rsd1_off_valid_%s" % switch_value, "enabled": true},
			{"id": "rsd1_off_invalid_%s" % switch_value, "enabled": true},
		]})

		var direct_error := ModSchema.validate_base(TREE_PATH, tree)
		var overlay_error := ModSchema.check_overlay("rsd1_off_direct", TREE_PATH, valid_overlay)
		var loaded: Dictionary = JsonDataLoader.load_dict(TREE_PATH, false)
		var rules: Dictionary = ResearchRules.rules()
		var applied: Variant = ModManager.apply_to_path(TREE_PATH, tree)
		var trace := ModSchema.loaded_schemas_for_test()
		if not direct_error.is_empty() or not overlay_error.is_empty():
			_fail("switch-off %s rejected legacy tree in direct validation" % switch_value)
		if not loaded.has("legacy_node") or typeof(applied) != TYPE_DICTIONARY or not (applied as Dictionary).has("legacy_node"):
			_fail("switch-off %s did not apply valid legacy tree overlay through loaders" % switch_value)
		if not ModManager.skipped_mods().has("rsd1_off_invalid_%s" % switch_value):
			_fail("switch-off %s did not reject invalid legacy tree overlay" % switch_value)
		if not rules.is_empty():
			_fail("switch-off %s loaded research rules" % switch_value)
		if not trace.has("technology_tree"):
			_fail("switch-off %s did not load the legacy technology_tree schema" % switch_value)
		if trace.has("technology_tree_research_slots"):
			_fail("switch-off %s opened technology_tree_research_slots.json" % switch_value)
		else:
			_pass("switch-off %s never opens research-slots schema" % switch_value)

	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	_reset()
	if not ModSchema.validate_base(TREE_PATH, tree).is_empty():
		_fail("positive control rejected technology tree")
	var enabled_trace := ModSchema.loaded_schemas_for_test()
	if not enabled_trace.has("technology_tree_research_slots"):
		_fail("positive control did not open technology_tree_research_slots.json")
	else:
		_pass("switch-on positive control observes research-slots schema")


func _reset() -> void:
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()
	ModSchema.reset_for_test()
	ResearchRules.reset_cache_for_test()


func _raw(path: String) -> Variant:
	return JsonDataLoader.parse_file(path, false)


func _write_json(path: String, value: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_fail("could not write fixture %s" % path)
		return
	var text := JSON.stringify(value, "\t")
	if typeof(value) == TYPE_STRING:
		text = value as String
	f.store_string(text)
	f.close()


func _write_mod(mod_id: String, research_overlay: Variant, extra_overlay: Variant = null) -> void:
	var root := "user://mods/%s" % mod_id
	_write_json(root.path_join("mod.json"), {"id": mod_id, "name": mod_id, "version": "1.0.0"})
	_write_json(root.path_join("data/technology/research_rules.json"), research_overlay)
	if extra_overlay != null:
		_write_json(root.path_join("data/production/production_line_rules.json"), extra_overlay)
	_write_json("user://mods/load_order.json", {"mods": [{"id": mod_id, "enabled": true}]})


func _write_tree_mod(mod_id: String, tree_overlay: Variant) -> void:
	var root := "user://mods/%s" % mod_id
	_write_json(root.path_join("mod.json"), {"id": mod_id, "name": mod_id, "version": "1.0.0"})
	_write_json(root.path_join("data/technology/trees/support_radio.json"), tree_overlay)
	_write_json("user://mods/load_order.json", {"mods": [{"id": mod_id, "enabled": true}]})


func _case_base() -> void:
	var raw: Variant = _raw(RULES_PATH)
	if typeof(raw) != TYPE_DICTIONARY:
		_fail("base research rules did not parse")
		return
	var err := ModSchema.validate_base(RULES_PATH, raw)
	if not err.is_empty():
		_fail("base rules rejected: %s" % err)
	var got := ResearchRules.rules()
	if _canon(got) != _canon(raw):
		_fail("loaded base rules differ from exact base file")
	if int(got.get("early", {}).get("max_years", -1)) != 2 or float(got.get("early", {}).get("extra_cost_by_year", {}).get("1", -1)) != 0.5 or float(got.get("early", {}).get("extra_cost_by_year", {}).get("2", -1)) != 1.5:
		_fail("exact early values do not match")
	if ModSchema.schema_id_for_path(RULES_PATH) != "technology_research_rules" or ModSchema.schema_id_for_path(TREE_PATH) != "technology_tree":
		_fail("technology path schema mapping is wrong")
	# The new rules file keeps its own schema in both modes; only existing trees use the legacy schema.
	OS.set_environment("EOA_RESEARCH_SLOTS", "")
	if not ModSchema.validate_base(RULES_PATH, raw).is_empty():
		_fail("new research rules base was rejected with switch off")
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	if (raw as Dictionary).get("discounts", {}).get("catch_up", {}).get("exclude_node_kinds", []) != ["project"]:
		_fail("base catch-up must exclude only project nodes")
	var node := {"research": {"category": "armor", "early_extra_cost_by_year": {"1": 0.25}}}
	if absf(ResearchRules.early_extra_cost(node, 1) - 0.25) > 0.0001 or absf(ResearchRules.early_extra_cost({"research": {"category": "armor"}}, 1) - 0.5) > 0.0001:
		_fail("early-cost precedence helper is wrong")
	else:
		_pass("base exact values, schema mapping, cache, and precedence helper")
	var cached := ResearchRules.rules()
	cached["early"]["max_years"] = 0
	if int(ResearchRules.rules()["early"]["max_years"]) != 2:
		_fail("rules() exposed mutable cache")


func _case_direct_invalids() -> void:
	var base: Dictionary = (_raw(RULES_PATH) as Dictionary).duplicate(true)
	var cases: Array = []
	var bad := base.duplicate(true); bad["slots"]["third"]["routes"] = ["bad_route"]; cases.append(["route", bad])
	bad = base.duplicate(true); bad["early"]["category_extra_cost_by_year"] = {"unknown": {"1": 0.2}}; cases.append(["category", bad])
	bad = base.duplicate(true); bad["slots"]["caps"]["overrides"] = {"NOT!": {"base": 2, "from_year": {}}}; cases.append(["nation", bad])
	bad = base.duplicate(true); bad["chief_scientist"]["mission_id"] = "nope"; cases.append(["mission", bad])
	bad = base.duplicate(true); bad["early"]["max_years"] = "2"; cases.append(["wrong type", bad])
	bad = base.duplicate(true); bad["early"]["extra_cost_by_year"]["1"] = null; cases.append(["null", bad])
	bad = base.duplicate(true); bad["unexpected"] = 1; cases.append(["unknown field", bad])
	bad = base.duplicate(true); bad["early"]["extra_cost_by_year"]["1"] = -1; cases.append(["negative early cost", bad])
	bad = base.duplicate(true); bad["slots"]["cost"]["lab_factories"] = -1; cases.append(["negative slots", bad])
	bad = base.duplicate(true); bad["slots"]["third"]["eligibility"]["1936"][0]["min_factories"] = -1; cases.append(["negative factories", bad])
	bad = base.duplicate(true); bad["discounts"]["reverse_engineering"] = 0.61; cases.append(["discount", bad])
	bad = base.duplicate(true); bad["agent_caps"]["max_yearly_share"] = 0.16; cases.append(["agent cap", bad])
	bad = base.duplicate(true); bad["early"]["max_years"] = 2; bad["early"]["visibility_years"] = 1; cases.append(["window", bad])
	bad = base.duplicate(true); bad["early"]["extra_cost_by_year"].erase("2"); cases.append(["missing band", bad])
	bad = base.duplicate(true); bad["early"]["extra_cost_by_year"]["3"] = 0.1; cases.append(["gapped band", bad])
	bad = base.duplicate(true); bad["early"]["category_extra_cost_by_year"] = {"armor": {"3": 0.1}}; cases.append(["category beyond", bad])
	bad = base.duplicate(true); bad["slots"]["third"]["earliest_non_opening"]["1936"] = "1936-02-30"; cases.append(["invalid date", bad])
	var minor := base.duplicate(true)
	minor["slots"]["caps"]["overrides"] = {"CZE": {"base": 3, "from_year": {}}, "CAN": {"base": 3, "from_year": {}}}
	var minor_err := ModSchema.validate_base(RULES_PATH, minor)
	if not minor_err.is_empty():
		_fail("valid minor nation overrides rejected: %s" % minor_err)
	for row in cases:
		var err := ModSchema.validate_base(RULES_PATH, row[1])
		if err.is_empty():
			_fail("direct invalid case accepted: %s" % row[0])
	_pass("direct malformed, range, ID, band, and date mutations reject")


func _nested_overlay(path: String, value: Variant) -> Dictionary:
	var parts := path.split(".")
	var result: Dictionary = {}
	var current: Dictionary = result
	for i in range(parts.size() - 1):
		var child: Dictionary = {}
		current[parts[i]] = child
		current = child
	current[parts[parts.size() - 1]] = value
	return result


func _case_nested_type_safety() -> void:
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	var base: Dictionary = (_raw(RULES_PATH) as Dictionary).duplicate(true)
	var paths: Array = [
		"early", "early.extra_cost_by_year", "early.category_extra_cost_by_year",
		"early.category_extra_cost_by_year.armor", "discounts", "discounts.diffusion",
		"discounts.catch_up", "discounts.catch_up.known_by", "slots", "slots.third",
		"slots.third.eligibility", "slots.third.earliest_non_opening", "slots.caps",
		"slots.caps.overrides", "slots.caps.overrides.USA",
		"slots.caps.overrides.USA.from_year", "slots.caps.earliest_year_by_slot", "ai"
	]
	var checked := 0
	for path_value in paths:
		var path: String = path_value
		for bad in [[], "bad", 3, null]:
			var value: Dictionary = base.duplicate(true)
			var parts := path.split(".")
			var current: Dictionary = value
			for i in range(parts.size() - 1):
				current = current[parts[i]] as Dictionary
			current[parts[parts.size() - 1]] = bad
			var overlay := _nested_overlay(path, bad)
			var results: Array = [
				ModSchema.semantic_validate_research_rules(value),
				ModSchema.validate_base(RULES_PATH, value),
				ModSchema.check_overlay("nested_%d" % checked, RULES_PATH, overlay)
			]
			for result in results:
				var err: String = result
				if err.is_empty() or err.find("$." + parts[0]) < 0:
					_fail("malformed nested value at %s (%s) was not rejected readably: '%s'" % [path, str(bad), err])
			checked += 1

	var scalar_paths: Array = ["early.max_years", "early.visibility_years", "discounts.diffusion.min_completers", "discounts.diffusion.high_adoption", "discounts.diffusion.very_high_adoption", "slots.third.earliest_non_opening.1936"]
	for path_value in scalar_paths:
		var path: String = path_value
		for bad in [[], {}, null]:
			var value: Dictionary = base.duplicate(true)
			var parts := path.split(".")
			var current: Dictionary = value
			for i in range(parts.size() - 1):
				current = current[parts[i]] as Dictionary
			current[parts[parts.size() - 1]] = bad
			if ModSchema.semantic_validate_research_rules(value).is_empty():
				_fail("malformed scalar at %s was accepted" % path)

	var manager_cases: Array = [[], "bad", 3, null]
	for i in range(manager_cases.size()):
		var mod_id := "rsd1_nested_%d" % i
		_write_mod(mod_id, {"discounts": {"catch_up": {"known_by": manager_cases[i]}}}, {"tooling": {"max_efficiency": 99}})
		_reset()
		OS.set_environment("EOA_RESEARCH_SLOTS", "1")
		var loaded: Dictionary = ResearchRules.rules()
		var reason := str(ModManager.skipped_mods().get(mod_id, ""))
		if not reason.contains("discounts.catch_up.known_by"):
			_fail("ModManager did not skip malformed nested overlay %d with a reason: '%s'" % [i, reason])
		if _canon(loaded) != _canon(base):
			_fail("malformed nested overlay %d changed loaded research rules" % i)
	_pass("nested research-rule type mutations reject safely in direct, base, overlay and ModManager paths")


func _case_deterministic_errors() -> void:
	var first: Dictionary = {"early": {"extra_cost_by_year": {"2": "bad", "1": "bad"}}}
	var second: Dictionary = {"early": {"extra_cost_by_year": {"1": "bad", "2": "bad"}}}
	var first_err := ModSchema.check_overlay("order_a", RULES_PATH, first)
	var second_err := ModSchema.check_overlay("order_b", RULES_PATH, second)
	if first_err.is_empty() or first_err != second_err:
		_fail("reversed research-rule keys produced different first errors")
	var base: Dictionary = (_raw(RULES_PATH) as Dictionary).duplicate(true)
	var semantic_a: Dictionary = base.duplicate(true)
	var semantic_b: Dictionary = base.duplicate(true)
	semantic_a["early"]["category_extra_cost_by_year"] = {"unknown_z": {}, "unknown_a": {}}
	semantic_b["early"]["category_extra_cost_by_year"] = {"unknown_a": {}, "unknown_z": {}}
	var sem_a := ModSchema.semantic_validate_research_rules(semantic_a)
	var sem_b := ModSchema.semantic_validate_research_rules(semantic_b)
	if sem_a != "$.early.category_extra_cost_by_year: unknown category 'unknown_a'" or sem_a != sem_b:
		_fail("reversed semantic keys produced different first errors: '%s' / '%s'" % [sem_a, sem_b])
	semantic_a = base.duplicate(true)
	semantic_b = base.duplicate(true)
	semantic_a["slots"]["third"]["earliest_non_opening"] = {"1937": "1937-02-30", "1936": "1936-02-30"}
	semantic_b["slots"]["third"]["earliest_non_opening"] = {"1936": "1936-02-30", "1937": "1937-02-30"}
	if ModSchema.semantic_validate_research_rules(semantic_a) != ModSchema.semantic_validate_research_rules(semantic_b) or ModSchema.semantic_validate_research_rules(semantic_a).is_empty():
		_fail("reversed date keys produced different first errors")
	var node_a := {"z": {"research": {"early_extra_cost_by_year": {"4": 0.1, "3": 0.1}}}, "a": {"unlocks": [{"type": "research_slot", "cost_ref": "bad"}]}}
	var node_b := {"a": {"unlocks": [{"type": "research_slot", "cost_ref": "bad"}]}, "z": {"research": {"early_extra_cost_by_year": {"3": 0.1, "4": 0.1}}}}
	var node_err_a := ModSchema.semantic_validate_technology_tree(node_a)
	var node_err_b := ModSchema.semantic_validate_technology_tree(node_b)
	if node_err_a.is_empty() or node_err_a != node_err_b:
		_fail("reversed technology nodes produced different semantic errors")
	var tree_a: Dictionary = {"z_node": {"research": {"base_cost_days": "bad"}}, "a_node": {"research": {"base_cost_days": "bad"}}}
	var tree_b: Dictionary = {"a_node": {"research": {"base_cost_days": "bad"}}, "z_node": {"research": {"base_cost_days": "bad"}}}
	var tree_err_a := ModSchema.check_overlay("tree_order_a", TREE_PATH, tree_a)
	var tree_err_b := ModSchema.check_overlay("tree_order_b", TREE_PATH, tree_b)
	if tree_err_a.is_empty() or tree_err_a != tree_err_b:
		_fail("reversed technology-tree keys produced different first errors")
	else:
		_pass("enabled validation reports deterministic first errors")


func _case_cross_checks() -> void:
	if not ModSchema.cross_check_research_rule_ids(["radio_i"]).is_empty():
		_fail("known technology ID cross-check was rejected")
	if ModSchema.cross_check_research_rule_ids(["not_a_real_technology"]).is_empty():
		_fail("unknown technology ID cross-check was accepted")
	if not ModSchema.cross_check_research_rule_ids(["research_institutes_1936", "national_research_council"]).is_empty():
		_fail("temporary RS-D2 route exceptions were rejected")
	var rules_with_unknown: Dictionary = (_raw(RULES_PATH) as Dictionary).duplicate(true)
	rules_with_unknown["slots"]["third"]["routes"] = ["not_a_real_technology"]
	rules_with_unknown["slots"]["third"]["tie_break"] = "not_a_real_technology"
	rules_with_unknown["ai"]["slot_route_by_default"] = "not_a_real_technology"
	var unknown_reason := ModSchema.semantic_validate_research_rules(rules_with_unknown)
	if not unknown_reason.contains("$.slots.third.routes: unknown technology ID 'not_a_real_technology'"):
		_fail("rules with unknown technology ID were not rejected with a reason: '%s'" % unknown_reason)
	if ModSchema.validate_base(RULES_PATH, rules_with_unknown).is_empty():
		_fail("base validation accepted an unknown technology ID")
	if ModSchema.check_overlay("unknown_tech", RULES_PATH, {"slots": {"third": {"routes": ["not_a_real_technology"]}}}).is_empty():
		_fail("overlay validation accepted an unknown technology ID")
	if ModSchema.check_overlay("unknown_kind", RULES_PATH, {"discounts": {"catch_up": {"exclude_node_kinds": ["missing_kind"]}}}).is_empty():
		_fail("overlay validation accepted an unknown node kind")
	var base: Dictionary = _raw(RULES_PATH) as Dictionary
	var valid_kinds: Dictionary = base.duplicate(true)
	valid_kinds["discounts"]["catch_up"]["exclude_node_kinds"] = ["project", "research"]
	if not ModSchema.semantic_validate_research_rules(valid_kinds).is_empty():
		_fail("valid node-kind exclusions were rejected")
	var invalid_kinds: Dictionary = base.duplicate(true)
	invalid_kinds["discounts"]["catch_up"]["exclude_node_kinds"] = ["missing_kind"]
	if ModSchema.semantic_validate_research_rules(invalid_kinds).is_empty():
		_fail("unknown node-kind exclusion was accepted")
	else:
		_pass("technology ID and node-kind cross-checks reject unknown data")


func _case_legacy_differential() -> void:
	OS.set_environment("EOA_RESEARCH_SLOTS", "")
	var legacy: Dictionary = _legacy_tree_schema()
	var paths: Array = _tree_paths("res://data/technology/trees")
	for path_value in paths:
		var path: String = path_value as String
		var value: Variant = _raw(path)
		var expected := ModSchema.validate(value, legacy, "$", false, legacy)
		var actual := ModSchema.validate_base(path, value)
		if expected != actual:
			_fail("legacy differential mismatch for %s: %s != %s" % [path, expected, actual])
	var overlays: Array = [
		{"legacy": {"research": {"base_cost_days": "legacy"}, "unlocks": ["x", 3, null, {"wrong": []}]}},
		{"legacy": {"prerequisites": ["ok"], "unlocks": [null, {"type": 3}]}},
		{"legacy": {"prerequisites": "wrong", "unlocks": ["ok"]}},
		{"legacy": {"research": [], "unlocks": ["ok"]}},
		{"legacy": {"research": {"base_cost_days": "bad"}, "prerequisites": [3]}}
	]
	for overlay in overlays:
		var expected_overlay := ModSchema.validate(overlay, legacy, "$", true, legacy)
		var actual_overlay := ModSchema.check_overlay("legacy_diff", TREE_PATH, overlay)
		if expected_overlay != actual_overlay:
			_fail("legacy overlay differential mismatch: %s != %s" % [expected_overlay, actual_overlay])
	for fixture in overlays + [{"legacy": null}, {"legacy": []}, []]:
		var expected_base := ModSchema.validate(fixture, legacy, "$", false, legacy)
		var actual_base := ModSchema.validate_base(TREE_PATH, fixture)
		if expected_base != actual_base:
			_fail("legacy base fixture differential mismatch: %s != %s" % [expected_base, actual_base])
	_pass("switch-off base trees and nested legacy overlays match independent legacy schema")


func _legacy_tree_schema() -> Dictionary:
	return {"$id": "technology_tree", "type": "object", "additionalProperties": {"$ref": "#/$defs/node"}, "$defs": {"node": {"type": "object", "additionalProperties": true, "properties": {
		"id": {"type": "string"}, "name": {"type": "string"}, "domain": {"type": "string"}, "tree_id": {"type": "string"}, "node_kind": {"type": "string"},
		"column": {"type": "number"}, "row": {"type": "number"}, "tier": {"type": "number"}, "era_min": {"type": "number"}, "era_max": {"type": "number"},
		"prerequisites": {"type": "array", "items": {"type": "string"}}, "research": {"type": "object", "additionalProperties": true}, "unlocks": {"type": "array"},
		"ui": {"type": "object", "additionalProperties": true}
	}}}}


func _tree_paths(root: String) -> Array:
	var result: Array = []
	var dir := DirAccess.open(root)
	if dir == null:
		return result
	dir.list_dir_begin()
	var name: String = dir.get_next()
	while not name.is_empty():
		if not name.begins_with("."):
			var path: String = root.path_join(name)
			if DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(path)):
				result.append_array(_tree_paths(path))
			elif name.ends_with(".json") and not name.ends_with(".example.json"):
				result.append(path)
		name = dir.get_next()
	dir.list_dir_end()
	result.sort()
	return result


func _case_overlay_loader() -> void:
	_write_mod("rsd1_value", {"early": {"extra_cost_by_year": {"1": 0.75}}})
	_reset(); OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	var changed := ResearchRules.rules()
	if absf(float(changed["early"]["extra_cost_by_year"]["1"]) - 0.75) > 0.0001 or float(changed["early"]["extra_cost_by_year"]["2"]) != 1.5:
		_fail("valid overlay did not change only year 1")
	else:
		_pass("valid overlay applies and preserves year 2")
	var bads: Array = [["operator", {"discounts": {"reverse_engineering": {"_append": [0.2]}}}], ["wrong", {"early": {"extra_cost_by_year": {"1": "hot"}}}], ["negative", {"early": {"extra_cost_by_year": {"1": -1}}}], ["window", {"early": {"max_years": 2, "visibility_years": 1}}]]
	for row in bads:
		_write_mod("rsd1_bad_%s" % row[0], row[1], {"tooling": {"max_efficiency": 99}})
		_reset(); OS.set_environment("EOA_RESEARCH_SLOTS", "1")
		ResearchRules.rules()
		if not ModManager.skipped_mods().has("rsd1_bad_%s" % row[0]):
			_fail("invalid overlay did not skip whole mod: %s" % row[0])
		var prod_loaded := JsonDataLoader.load_dict(PROD_PATH, false)
		var prod_base: Variant = _raw(PROD_PATH)
		if _canon(prod_loaded) != _canon(prod_base):
			_fail("invalid research mod also changed its production overlay: %s" % row[0])
	# Two valid mods: independent fields and top-of-list same-field priority.
	_write_json("user://mods/rsd1_a/mod.json", {"id": "rsd1_a", "name": "a", "version": "1"})
	_write_json("user://mods/rsd1_a/data/technology/research_rules.json", {"agent_caps": {"max_talent_active": 4}})
	_write_json("user://mods/rsd1_b/mod.json", {"id": "rsd1_b", "name": "b", "version": "1"})
	_write_json("user://mods/rsd1_b/data/technology/research_rules.json", {"early": {"extra_cost_by_year": {"1": 0.8}}})
	_write_json("user://mods/load_order.json", {"mods": [{"id": "rsd1_a", "enabled": true}, {"id": "rsd1_b", "enabled": true}]})
	_reset(); OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	var both := ResearchRules.rules()
	if int(both["agent_caps"]["max_talent_active"]) != 4 or float(both["early"]["extra_cost_by_year"]["1"]) != 0.8:
		_fail("valid cumulative overlays did not both apply")
	else:
		_pass("cumulative overlays apply in normal priority order")
	_write_json("user://mods/rsd1_c/mod.json", {"id": "rsd1_c", "name": "c", "version": "1"})
	_write_json("user://mods/rsd1_c/data/technology/research_rules.json", {"early": {"extra_cost_by_year": {"1": 0.9}}})
	_write_json("user://mods/load_order.json", {"mods": [{"id": "rsd1_a", "enabled": true}, {"id": "rsd1_b", "enabled": true}, {"id": "rsd1_c", "enabled": true}]})
	_reset(); OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	var conflict := ResearchRules.rules()
	if float(conflict["early"]["extra_cost_by_year"]["1"]) != 0.8:
		_fail("same-field conflict did not follow top-of-list loader priority")
	# Each overlay is valid against the base; together they reverse the thresholds.
	_write_mod("rsd1_combo_a", {"discounts": {"diffusion": {"high_adoption": 3}}})
	_write_mod("rsd1_combo_b", {"discounts": {"diffusion": {"min_completers": 4}}})
	_write_json("user://mods/load_order.json", {"mods": [{"id": "rsd1_combo_a", "enabled": true}, {"id": "rsd1_combo_b", "enabled": true}]})
	_reset(); OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	var combo := ResearchRules.rules()
	if int(combo.get("discounts", {}).get("diffusion", {}).get("high_adoption", -1)) != 3 or int(combo.get("discounts", {}).get("diffusion", {}).get("min_completers", -1)) != 3 or ModManager.skipped_mods().has("rsd1_combo_a") or not ModManager.skipped_mods().has("rsd1_combo_b"):
		_fail("invalid cumulative combination did not skip later mod and preserve previous result")
	else:
		_pass("invalid cumulative combination skips only offending later mod")


func _case_tree_schema() -> void:
	var tree: Variant = _raw(TREE_PATH)
	OS.set_environment("EOA_RESEARCH_SLOTS", "")
	if not ModSchema.validate_base(TREE_PATH, tree).is_empty():
		_fail("technology tree base rejected with switch off")
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	var err := ModSchema.validate_base(TREE_PATH, tree)
	if not err.is_empty():
		_fail("technology tree base rejected with switch on: %s" % err)
	var mutant: Dictionary = (tree as Dictionary).duplicate(true)
	for key in mutant.keys():
		if typeof(mutant[key]) == TYPE_DICTIONARY:
			mutant[key]["research"] = {"base_cost_days": "bad"}
			break
	if ModSchema.validate_base(TREE_PATH, mutant).is_empty():
		_fail("enabled tree schema accepted invalid research type")
	else:
		_pass("technology tree remains compatible and enforces new fields when enabled")
	var legacy_tree := {"legacy_node": {"requirements": "legacy metadata", "unlocks": ["legacy unlock"]}}
	OS.set_environment("EOA_RESEARCH_SLOTS", "")
	if not ModSchema.validate_base(TREE_PATH, legacy_tree).is_empty():
		_fail("switch-off technology tree validation changed legacy behavior")
	_write_tree_mod("rsd1_legacy_tree", {"legacy_node": {"requirements": "legacy metadata", "unlocks": ["legacy unlock", 3, null]}})
	_reset()
	var legacy_tree_loaded: Dictionary = JsonDataLoader.load_dict(TREE_PATH, false)
	var explicit_applied: Variant = ModManager.apply_to_path(TREE_PATH, tree)
	if not legacy_tree_loaded.has("legacy_node") or typeof(explicit_applied) != TYPE_DICTIONARY or not (explicit_applied as Dictionary).has("legacy_node") or ModManager.skipped_mods().has("rsd1_legacy_tree"):
		_fail("legacy-valid tree overlay was not applied through both loader paths")
	_write_tree_mod("rsd1_bad_tree", {"bad_node": {"requirements": [], "unlocks": "wrong"}})
	_reset()
	JsonDataLoader.load_dict(TREE_PATH, false)
	var bad_tree_reason: String = str(ModManager.skipped_mods().get("rsd1_bad_tree", ""))
	if not ModManager.skipped_mods().has("rsd1_bad_tree") or bad_tree_reason.find("$.bad_node.unlocks") < 0:
		_fail("invalid legacy tree overlay was not skipped with expected reason")
	var expected_bad_fixture := {"bad_node": {"requirements": [], "unlocks": "wrong"}}
	var legacy_schema := _legacy_tree_schema()
	var expected_bad := ModSchema.validate(expected_bad_fixture, legacy_schema, "$", true, legacy_schema)
	if expected_bad.is_empty() or not bad_tree_reason.contains(expected_bad):
		_fail("switch-off ModManager rejection differs from legacy validation: '%s'" % bad_tree_reason)
	if not ResearchRules.rules().is_empty():
		_fail("switch-off ModManager path loaded research rules")
	_pass("switch-off ModManager applies legacy trees and skips invalid trees")
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	_reset()
	if ModSchema.check_overlay("rsd1_legacy_tree", TREE_PATH, {"legacy_node": {"requirements": "legacy metadata", "unlocks": ["legacy unlock"]}}).is_empty():
		_fail("legacy-valid tree overlay was accepted when switch on")
	var node_tree := {"node": {"research": {"early_extra_cost_by_year": {"3": 0.2}}}}
	if ModSchema.validate_base(TREE_PATH, node_tree).is_empty():
		_fail("per-node early override beyond max_years was accepted")


func _canon(v: Variant) -> String:
	if typeof(v) == TYPE_DICTIONARY:
		var keys: Array = []
		for k in (v as Dictionary).keys(): keys.append(str(k))
		keys.sort()
		var out := PackedStringArray()
		for k in keys: out.append(JSON.stringify(k) + ":" + _canon((v as Dictionary)[k]))
		return "{" + ",".join(out) + "}"
	if typeof(v) == TYPE_ARRAY:
		var vals := PackedStringArray()
		for item in v as Array: vals.append(_canon(item))
		return "[" + ",".join(vals) + "]"
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT: return "n" + str(float(v))
	return "t%d:%s" % [typeof(v), var_to_str(v)]
