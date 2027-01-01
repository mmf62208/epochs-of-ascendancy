extends SceneTree

## RS-D1 data/schema/loader coverage. Fixtures live only under isolated user://mods.

const RULES_PATH := "res://data/technology/research_rules.json"
const TREE_PATH := "res://data/technology/trees/support_radio.json"
const PROD_PATH := "res://data/production/production_line_rules.json"
var _failures := 0
var _old_switch := ""


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessResearchRulesD1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessResearchRulesD1Test: ", msg)


func _run() -> void:
	_old_switch = OS.get_environment("EOA_RESEARCH_SLOTS")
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
	_case_overlay_loader()
	_case_tree_schema()
	OS.set_environment("EOA_RESEARCH_SLOTS", _old_switch)
	_write_json("user://mods/load_order.json", {"mods": []})
	_reset()
	print("HeadlessResearchRulesD1Test: RESULT=", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)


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
	# Two valid mods: independent fields and later same-field priority.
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
	if float(conflict["early"]["extra_cost_by_year"]["1"]) != 0.9:
		_fail("same-field conflict did not follow later loader priority")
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
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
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
