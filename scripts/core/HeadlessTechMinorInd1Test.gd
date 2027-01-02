extends SceneTree

## EOA_TECH_MINOR_IND off (unset, empty, 0) and on.
## A fresh -s script does not resolve autoload names. Use the tree.
## Scenario spawn is new-campaign initialization, not a player command.

const SWITCH := "EOA_TECH_MINOR_IND"
const PART := "EOA_TECH_MINOR_IND_PART"
const SCENARIO := "world_accurate"
const MAJOR_COUNTS: Dictionary = {
	"USA": 15, "GER": 15, "ENG": 16, "FRA": 10,
	"SOV": 18, "ITA": 12, "JAP": 18, "POL": 3,
}
const THREE: Array[String] = [
	"ARG", "BEL", "BRA", "CHI", "FIN", "NLD", "PER", "POR", "SPA", "SWE", "TUR",
]
const SPOT: Dictionary = {
	"HUN": 2, "AUS": 2, "YUG": 2, "DNK": 2, "NOR": 2,
	"AFG": 2, "LIT": 2, "CHL": 1, "SAU": 1, "FIN": 3,
}

var _failures: int = 0
var _script_log = null


func _init() -> void:
	var log_scr := load("res://scripts/core/ReturnToTitleScriptErrorLog.gd") as GDScript
	if log_scr != null:
		_script_log = log_scr.new()
		OS.add_logger(_script_log)
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessTechMinorInd1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessTechMinorInd1Test: ", msg)


func _fm() -> Node:
	return root.get_node("FactoryManager")


func _am() -> Node:
	return root.get_node("AgentManager")


func _spawner_script() -> GDScript:
	return load("res://scripts/scenarios/ScenarioFactorySpawner.gd") as GDScript


func _json_script() -> GDScript:
	return load("res://scripts/core/JsonDataLoader.gd") as GDScript


func _schema_script() -> GDScript:
	return load("res://scripts/mods/ModSchema.gd") as GDScript


func _run() -> void:
	OS.set_environment("EOA_AI_PRODUCTION", "")
	OS.set_environment("EOA_AI_RESEARCH", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	var part := OS.get_environment(PART).strip_edges()
	if part.is_empty() or part == "off":
		await _test_off()
	if part.is_empty() or part == "on":
		await _test_on()
	var script_errors: int = int(_script_log.script_errors) if _script_log != null else -1
	if script_errors != 0:
		_fail("script_errors=%d %s" % [script_errors, " | ".join(_script_log.samples) if _script_log != null else "logger missing"])
	var ok := _failures == 0
	print("HeadlessTechMinorInd1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, " script_errors=", script_errors, ")")
	print("HeadlessTechMinorInd1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _engine_ready() -> bool:
	var text := FileAccess.get_file_as_string("res://scripts/scenarios/ScenarioFactorySpawner.gd")
	return text.find("static func minor_factory_count") >= 0


func _set_switch(mode: String) -> void:
	if mode == "unset":
		OS.unset_environment(SWITCH)
	else:
		OS.set_environment(SWITCH, mode)


func _clear_factories() -> void:
	_fm().call("apply_save_data", {})


func _clear_agents() -> void:
	var agents := _am()
	if agents != null and agents.has_method("clear_all_agents"):
		agents.call("clear_all_agents")


func _load_variant(path: String) -> Dictionary:
	var parsed: Variant = _json_script().call("load_variant", path, false)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


func _scenario() -> Dictionary:
	return _load_variant("res://data/scenarios/%s.json" % SCENARIO)


func _rules_from_file() -> Dictionary:
	var raw: Variant = _scenario().get("minor_factory_bootstrap", {})
	if typeof(raw) != TYPE_DICTIONARY:
		return {}
	return raw


func _new_loader(board: Dictionary) -> Node:
	var loader := (load("res://scripts/core/ScenarioLoader.gd") as GDScript).new() as Node
	loader.set("provinces", board)
	loader.set("current_scenario_name", SCENARIO)
	loader.set("current_province_data_dir", "provinces_world_accurate")
	return loader


func _load_board() -> Dictionary:
	var own := _load_variant("res://data/provinces_world_accurate/province_ownership_1936.json")
	var econ := _load_variant("res://data/provinces_world_accurate/province_economy_layer.json")
	var owners_v: Variant = own.get("owners", {})
	var rows_v: Variant = econ.get("provinces", {})
	var board: Dictionary = {}
	if typeof(owners_v) != TYPE_DICTIONARY or typeof(rows_v) != TYPE_DICTIONARY:
		return board
	var owners: Dictionary = owners_v
	var rows: Dictionary = rows_v
	for key in owners.keys():
		var pid := int(str(key))
		if pid <= 0 or pid >= 950000:
			continue
		var tag := str(owners[key]).strip_edges().to_upper()
		if tag.is_empty():
			continue
		var row_v: Variant = rows.get(str(pid), {})
		var row: Dictionary = row_v as Dictionary if typeof(row_v) == TYPE_DICTIONARY else {}
		var province: Resource = (load("res://scripts/data/Province.gd") as GDScript).new() as Resource
		province.set("id", pid)
		province.set("owner_tag", tag)
		province.set("controller_tag", tag)
		province.set("factories", int(row.get("factories", 0)))
		province.set("population", int(row.get("population", row.get("pop", 100000))))
		province.set("is_sea", false)
		province.set("domain", "land")
		board[pid] = province
	return board


func _stats(board: Dictionary) -> Dictionary:
	return _spawner_script().call("owner_economy_stats", board)


func _listed(data: Dictionary) -> Dictionary:
	return _spawner_script().call("listed_country_tags", data)


func _standard_counts() -> Dictionary:
	var counts: Dictionary = {}
	var facs: Variant = _fm().get("factories")
	if typeof(facs) != TYPE_DICTIONARY:
		return counts
	for fid in (facs as Dictionary).keys():
		var factory: Variant = (facs as Dictionary)[fid]
		if factory == null:
			continue
		if str(factory.get("factory_type")) != "standard":
			continue
		var tag := str(factory.get("owner_tag")).strip_edges().to_upper()
		counts[tag] = int(counts.get(tag, 0)) + 1
	return counts


func _ids_for(tag: String) -> Array:
	var ids: Array = []
	var facs: Variant = _fm().get("factories")
	if typeof(facs) != TYPE_DICTIONARY:
		return ids
	for fid in (facs as Dictionary).keys():
		var factory: Variant = (facs as Dictionary)[fid]
		if factory == null:
			continue
		if str(factory.get("owner_tag")).strip_edges().to_upper() != tag:
			continue
		if str(factory.get("factory_type")) != "standard":
			continue
		ids.append(int(factory.get("factory_id")))
	ids.sort()
	return ids


func _provinces_for(tag: String) -> Dictionary:
	var seen: Dictionary = {}
	var facs: Variant = _fm().get("factories")
	if typeof(facs) != TYPE_DICTIONARY:
		return seen
	for fid in (facs as Dictionary).keys():
		var factory: Variant = (facs as Dictionary)[fid]
		if factory == null:
			continue
		if str(factory.get("owner_tag")).strip_edges().to_upper() != tag:
			continue
		if str(factory.get("factory_type")) != "standard":
			continue
		seen[int(factory.get("province_id"))] = true
	return seen


func _agent_count(tag: String) -> int:
	var got: Variant = _am().call("get_agents_for_country", tag)
	if got is Array:
		return (got as Array).size()
	return -1


func _production_count(tag: String) -> int:
	var n := 0
	var facs: Variant = _fm().get("factories")
	if typeof(facs) != TYPE_DICTIONARY:
		return 0
	for fid in (facs as Dictionary).keys():
		var factory: Variant = (facs as Dictionary)[fid]
		if factory == null:
			continue
		if str(factory.get("owner_tag")).strip_edges().to_upper() != tag:
			continue
		if str(factory.get("factory_type")) == "shipyard":
			continue
		if bool(_fm().call("is_resource_plant", factory)):
			continue
		n += 1
	return n


func _spawn(loader: Variant) -> void:
	var spawner := _spawner_script().new() as Node
	spawner.call("spawn_factories_for_scenario", SCENARIO, loader)


func _assert_major_standards(where: String) -> void:
	var counts := _standard_counts()
	var total := 0
	for tag in MAJOR_COUNTS.keys():
		var got := int(counts.get(tag, 0))
		total += got
		if got != int(MAJOR_COUNTS[tag]):
			_fail("%s %s standard factories=%d expected=%d" % [where, tag, got, int(MAJOR_COUNTS[tag])])
	if total != 107:
		_fail("%s major standard total=%d expected=107" % [where, total])
	else:
		_pass("%s major standard factories 107" % where)


func _test_off() -> void:
	var board := _load_board()
	if board.is_empty():
		_fail("off board failed to load")
		return
	var data := _scenario()
	var modes: Array[String] = ["unset", "", "0"]
	for mode in modes:
		_set_switch(mode)
		_clear_factories()
		_clear_agents()
		var loader := _new_loader(board)
		seed(424242)
		var before := randi()
		seed(424242)
		_spawn(loader)
		var after := randi()
		var label := "unset" if mode == "unset" else ("empty" if mode.is_empty() else mode)
		if before != after:
			_fail("off %s spawn changed RNG" % label)
		else:
			_pass("off %s spawn left RNG unchanged" % label)
		_assert_major_standards("off %s" % label)
		var counts := _standard_counts()
		if int(counts.get("TUR", 0)) != 0 or int(counts.get("CHL", 0)) != 0:
			_fail("off %s created minor factories %s" % [label, str(counts)])
		else:
			_pass("off %s created no minor factories" % label)
		var saved: Variant = _fm().call("get_save_data")
		if not (saved is Dictionary):
			_fail("off %s save data missing" % label)
		else:
			var key_set: Dictionary = {}
			for key in (saved as Dictionary).keys():
				key_set[str(key)] = true
			if key_set.size() != 2 or not key_set.has("factories") or not key_set.has("province_to_factories"):
				_fail("off %s save keys %s" % [label, str(key_set.keys())])
			else:
				_pass("off %s save keys unchanged" % label)
		_clear_agents()
		await loader.call("_apply_starting_agents", data)
		if _agent_count("TUR") != 0 or _agent_count("SWE") != 0 or _agent_count("CHL") != 0:
			_fail("off %s recruited minor agents" % label)
		else:
			_pass("off %s recruited no minor agents" % label)
		if _agent_count("ENG") != 6 or _agent_count("POL") != 2 or _agent_count("ITA") != 6:
			_fail("off %s major agents ENG=%d POL=%d ITA=%d" % [label, _agent_count("ENG"), _agent_count("POL"), _agent_count("ITA")])
		else:
			_pass("off %s major agents unchanged" % label)
	_set_switch("unset")


func _test_on() -> void:
	if not _engine_ready():
		_fail("bootstrap is not in this build")
		return
	_test_boundaries()
	_test_schema()
	await _test_on_world()


func _rules() -> Dictionary:
	return {
		"high_economy_factories": 60,
		"high_population": 2000000,
		"high_count": 3,
		"mid_economy_factories": 30,
		"mid_count": 2,
		"low_count": 1,
	}


func _count(fac: int, pop: int, rules: Dictionary) -> int:
	return int(_spawner_script().call("minor_factory_count", fac, pop, rules))


func _test_boundaries() -> void:
	var rules := _rules()
	var cases: Array = [
		[59, 2000000, 2],
		[60, 1999999, 2],
		[60, 2000000, 3],
		[29, 99999999, 1],
		[30, 0, 2],
		[0, 0, 1],
	]
	var bad := false
	for item in cases:
		var row: Array = item
		var got := _count(int(row[0]), int(row[1]), rules)
		if got != int(row[2]):
			_fail("boundary fac=%d pop=%d got=%d expected=%d" % [int(row[0]), int(row[1]), got, int(row[2])])
			bad = true
	if not bad:
		_pass("threshold boundaries 59/60 and 29/30")
	var missing := rules.duplicate()
	missing.erase("high_count")
	if _count(100, 9000000, missing) != 0:
		_fail("missing rule field did not skip")
	else:
		_pass("missing rule field skips")
	var negative := rules.duplicate()
	negative["low_count"] = -1
	if _count(0, 0, negative) != 0:
		_fail("negative rule did not skip")
	else:
		_pass("negative rule skips")
	var wrong := rules.duplicate()
	wrong["mid_count"] = "2"
	if _count(30, 0, wrong) != 0:
		_fail("string rule did not skip")
	else:
		_pass("wrong-type rule skips")
	var file_rules := _rules_from_file()
	if file_rules.is_empty():
		_fail("scenario is missing minor_factory_bootstrap")
	elif _count(60, 2000000, file_rules) != 3 or _count(30, 0, file_rules) != 2 or _count(29, 0, file_rules) != 1:
		_fail("file rules did not match 3/2/1 thresholds")
	else:
		_pass("file rules drive 3/2/1")


func _test_schema() -> void:
	var schema_scr := _schema_script()
	schema_scr.call("reset_for_test")
	var schema: Dictionary = schema_scr.call("load_schema", "scenario")
	var props_v: Variant = schema.get("properties", {})
	if typeof(props_v) != TYPE_DICTIONARY or not (props_v as Dictionary).has("minor_factory_bootstrap"):
		_fail("scenario schema has no minor_factory_bootstrap")
		return
	var prop: Dictionary = (props_v as Dictionary)["minor_factory_bootstrap"]
	var good := _rules()
	var good_err := str(schema_scr.call("validate", good, prop, "$.minor_factory_bootstrap", false, schema))
	if not good_err.is_empty():
		_fail("valid bootstrap rejected: %s" % good_err)
	else:
		_pass("valid bootstrap object accepted")
	var extra := good.duplicate()
	extra["surprise"] = 1
	var extra_err := str(schema_scr.call("validate", extra, prop, "$.minor_factory_bootstrap", false, schema))
	if extra_err.is_empty():
		_fail("unknown bootstrap field was accepted")
	else:
		_pass("unknown bootstrap field rejected")
	var neg := good.duplicate()
	neg["high_count"] = -3
	var neg_err := str(schema_scr.call("validate", neg, prop, "$.minor_factory_bootstrap", false, schema))
	if neg_err.is_empty():
		_fail("negative bootstrap field was accepted")
	else:
		_pass("negative bootstrap field rejected")
	var typed := good.duplicate()
	typed["high_population"] = "2000000"
	var type_err := str(schema_scr.call("validate", typed, prop, "$.minor_factory_bootstrap", false, schema))
	if type_err.is_empty():
		_fail("string bootstrap field was accepted")
	else:
		_pass("string bootstrap field rejected")
	var partial := {"low_count": 1}
	var partial_err := str(schema_scr.call("validate", partial, prop, "$.minor_factory_bootstrap", false, schema))
	if partial_err.is_empty():
		_fail("partial bootstrap object was accepted")
	else:
		_pass("partial bootstrap object rejected")
	for path in ["res://data/scenarios/world_accurate.json", "res://data/scenarios/1936.json"]:
		var body := _load_variant(path)
		var err := str(schema_scr.call("validate", body, schema, "$", false, schema))
		if not err.is_empty():
			_fail("%s failed scenario schema: %s" % [path, err])
		else:
			_pass("%s passes scenario schema" % path)


func _test_on_world() -> void:
	var board := _load_board()
	var data := _scenario()
	var rules := _rules_from_file()
	if board.is_empty() or rules.is_empty():
		_fail("on world missing board or rules")
		return
	var engine_board: Dictionary = _spawner_script().call("load_world_accurate_owner_board")
	if engine_board.size() != board.size():
		_fail("engine board size %d != test board %d" % [engine_board.size(), board.size()])
	else:
		_pass("engine and test boards match (%d provinces)" % board.size())
	var loader := _new_loader(board)
	_set_switch("unset")
	_clear_factories()
	_clear_agents()
	_spawn(loader)
	var off_ids: Dictionary = {}
	for major_tag in MAJOR_COUNTS.keys():
		off_ids[major_tag] = _ids_for(str(major_tag))
	var off_save: Dictionary = (_fm().call("get_save_data") as Dictionary).duplicate(true)
	_set_switch("1")
	_spawn(loader)
	_assert_major_standards("on")
	for tag in MAJOR_COUNTS.keys():
		var now: Array = _ids_for(str(tag))
		var prev: Array = off_ids.get(tag, [])
		if str(now) != str(prev):
			_fail("on changed %s factory ids" % tag)
		else:
			_pass("on kept %s factory ids" % tag)
	var stats: Dictionary = _stats(board)
	var listed: Dictionary = _listed(data)
	var anach: Array = _spawner_script().call("anachronism_tags")
	var counts := _standard_counts()
	var threes: Array[String] = []
	var y1937: Array[String] = []
	var day0: Array[String] = []
	var added := 0
	var minor_capitals_ok := true
	var spawner := _spawner_script().new() as Node
	var starting := _load_variant("res://data/technology/starting/1936.json")
	for key in stats.keys():
		var tag := str(key)
		if listed.has(tag) or tag in anach:
			continue
		var row: Dictionary = stats[tag]
		var expect := _count(int(row.get("factories", 0)), int(row.get("population", 0)), rules)
		var got := int(counts.get(tag, 0))
		if got != expect:
			_fail("%s factories=%d expected=%d" % [tag, got, expect])
			minor_capitals_ok = false
		added += got
		if expect == 3:
			threes.append(tag)
		var prod := _production_count(tag)
		var pop := int(row.get("population", 0))
		var slots := _slots_for(tag, starting)
		if slots < 3 and _qualifies_day0(prod, pop):
			day0.append(tag)
		if slots < 3 and _qualifies_1937(prod, pop) and not _qualifies_day0(prod, pop):
			y1937.append(tag)
		var places := _provinces_for(tag)
		var capital := int(spawner.call("resolve_minor_capital", tag, loader, board))
		if got > 0 and (places.size() != 1 or not places.has(capital)):
			_fail("%s factories not all at capital %d places=%s" % [tag, capital, str(places.keys())])
			minor_capitals_ok = false
		if capital <= 0:
			_fail("%s has no owned-land capital" % tag)
			minor_capitals_ok = false
	threes.sort()
	y1937.sort()
	day0.sort()
	if _join_tags(threes) != _join_tags(THREE):
		_fail("three-factory nations %s" % _join_tags(threes))
	else:
		_pass("three-factory nations match SIM-20")
	for spot_tag in SPOT.keys():
		if int(counts.get(spot_tag, -1)) != int(SPOT[spot_tag]):
			_fail("spot %s=%s expected=%s" % [spot_tag, str(counts.get(spot_tag, -1)), str(SPOT[spot_tag])])
	if minor_capitals_ok:
		_pass("minor factories are standard factories at each capital")
	var expect_1937: Array[String] = THREE.duplicate()
	expect_1937.append("POL")
	expect_1937.sort()
	var pol_pop := 0
	if stats.has("POL"):
		pol_pop = int((stats["POL"] as Dictionary).get("population", 0))
	if _slots_for("POL", starting) < 3 and _qualifies_1937(_production_count("POL"), pol_pop) and not _qualifies_day0(_production_count("POL"), pol_pop):
		y1937.append("POL")
		y1937.sort()
	var ita_pop := 0
	if stats.has("ITA") and stats["ITA"] is Dictionary:
		ita_pop = int((stats["ITA"] as Dictionary).get("population", 0))
	if _qualifies_day0(_production_count("ITA"), ita_pop) and _slots_for("ITA", starting) < 3:
		day0.append("ITA")
		day0.sort()
	for major in ["USA", "GER", "ENG", "FRA", "SOV", "JAP"]:
		if major in day0 or major in y1937:
			_fail("%s was counted as a sub-3-slot qualifier" % major)
	if _join_tags(day0) != "ITA":
		_fail("day-0 qualifiers %s" % _join_tags(day0))
	else:
		_pass("day-0 slot-3 qualifier is ITA only")
	if _join_tags(y1937) != _join_tags(expect_1937):
		_fail("1937 qualifiers %s" % _join_tags(y1937))
	else:
		_pass("1937 qualifiers are the 11 minors plus POL")
	print("HeadlessTechMinorInd1Test: ON_SUMMARY added=%d threes=%s day0=%s y1937=%s" % [added, ",".join(threes), ",".join(day0), ",".join(y1937)])
	await loader.call("_apply_starting_agents", data)
	if _agent_count("ENG") != 6 or _agent_count("POL") != 2 or _agent_count("ITA") != 6:
		_fail("on major agents ENG=%d POL=%d ITA=%d" % [_agent_count("ENG"), _agent_count("POL"), _agent_count("ITA")])
	else:
		_pass("on major agents unchanged")
	var agent_bad := false
	var minor_agents := 0
	for key2 in stats.keys():
		var tag2 := str(key2)
		if listed.has(tag2) or tag2 in anach:
			continue
		var n := _agent_count(tag2)
		if n != 1:
			_fail("%s agents=%d expected=1" % [tag2, n])
			agent_bad = true
		else:
			minor_agents += 1
			var roster: Variant = _am().call("get_agents_for_country", tag2)
			if roster is Array and not (roster as Array).is_empty():
				var agent: Variant = (roster as Array)[0]
				var skill := int(agent.get("technology"))
				# AgentGenerator rolls 2-7, then one specialty may add 3, capped at 10.
				if skill < 2 or skill > 10:
					_fail("%s agent technology=%d" % [tag2, skill])
					agent_bad = true
	if not agent_bad:
		_pass("minors received one usable agent (%d)" % minor_agents)
	var first_agents := _agent_count("TUR")
	await loader.call("_apply_starting_agents", data)
	if _agent_count("ENG") != 6 or _agent_count("POL") != 2 or _agent_count("TUR") != first_agents:
		_fail("second agent apply duplicated rosters ENG=%d TUR=%d" % [_agent_count("ENG"), _agent_count("TUR")])
	else:
		_pass("second agent apply did not duplicate rosters")
	var before_ids := _ids_for("TUR")
	var snap: Dictionary = _fm().call("get_save_data")
	_fm().call("apply_save_data", snap)
	_fm().call("apply_save_data", snap)
	if str(_ids_for("TUR")) != str(before_ids) or int(_standard_counts().get("ENG", 0)) != 16:
		_fail("save/load duplicated or dropped factories")
	else:
		_pass("save/load twice kept factory ids")
	if not off_save.is_empty():
		_fm().call("apply_save_data", off_save)
		if int(_standard_counts().get("TUR", 0)) != 0 or int(_standard_counts().get("ENG", 0)) != 16:
			_fail("old save gained minor factories or lost majors")
		else:
			_pass("old save loaded without backfill")
	var baseline: Dictionary = {}
	_spawn(loader)
	for tag3 in ["ENG", "TUR", "CHL", "FIN", "POL"]:
		baseline[tag3] = _ids_for(tag3)
	_fm().call("register_factories_for_province", 710047, "BEL", 1)
	_spawn(loader)
	var ids_ok := true
	for tag4 in baseline.keys():
		if str(_ids_for(str(tag4))) != str(baseline[tag4]):
			_fail("second campaign changed %s ids" % tag4)
			ids_ok = false
	if ids_ok:
		_pass("second campaign recreated the same factory ids")
	_clear_factories()
	_fm().call("register_factories_for_province", 710001, "CHL", 1)
	var only: Node = _spawner_script().new() as Node
	only.call("bootstrap_minor_factories", SCENARIO, data, loader, _fm())
	if int(_standard_counts().get("CHL", 0)) != 1:
		_fail("pre-seeded CHL was not skipped (%d)" % int(_standard_counts().get("CHL", 0)))
	else:
		_pass("nation that already has a factory is skipped")
	if int(_standard_counts().get("TUR", 0)) != 3:
		_fail("bootstrap did not fill TUR while skipping CHL")
	_clear_agents()
	_am().call("recruit_agent", "TUR", true)
	var recruited: int = int(_spawner_script().call("grant_minor_starting_agents", SCENARIO, loader, data))
	if _agent_count("TUR") != 1:
		_fail("grant added a second TUR agent")
	elif recruited < 1:
		_fail("grant recruited nobody for the other minors")
	else:
		_pass("grant leaves an existing minor agent in place")
	_test_fallback_placement(loader, board, data)
	var loader_tur := _ids_for("TUR")
	_clear_factories()
	_spawn(null)
	if str(_ids_for("TUR")) != str(loader_tur):
		_fail("null-loader TUR ids differ from the loader path")
	elif int(_standard_counts().get("FIN", 0)) != 3 or int(_standard_counts().get("ENG", 0)) != 16:
		_fail("null-loader counts FIN=%d ENG=%d" % [int(_standard_counts().get("FIN", 0)), int(_standard_counts().get("ENG", 0))])
	else:
		_pass("null-loader spawn matches loader capitals and counts")
	_set_switch("unset")


## Play fix round 1: fallback placement. Expected province is computed here from the
## raw 1936 ownership and economy JSON, not from the spawner resolver.
const FALLBACK_SPOT: Array[String] = ["BRA", "PER", "AFG", "SAU", "YEM", "BOL", "CHL", "MEX"]


func _expected_developed_pid(tag: String) -> int:
	var own := _load_variant("res://data/provinces_world_accurate/province_ownership_1936.json")
	var econ := _load_variant("res://data/provinces_world_accurate/province_economy_layer.json")
	var owners: Dictionary = own.get("owners", {})
	var rows: Dictionary = econ.get("provinces", {})
	var best := -1
	var best_rank: Array[int] = [-1, -1, -1]
	var pids: Array[int] = []
	for key in owners.keys():
		var pid := int(str(key))
		if pid <= 0 or pid >= 950000:
			continue
		if str(owners[key]).strip_edges().to_upper() != tag:
			continue
		pids.append(pid)
	pids.sort()
	for pid in pids:
		var row_v: Variant = rows.get(str(pid), {})
		var row: Dictionary = row_v as Dictionary if typeof(row_v) == TYPE_DICTIONARY else {}
		var rank: Array[int] = [
			int(row.get("infrastructure", 0)),
			int(row.get("development_level", 0)),
			int(row.get("population", 0)),
		]
		var better := false
		for i in range(3):
			if rank[i] != best_rank[i]:
				better = rank[i] > best_rank[i]
				break
		if best < 0 or better:
			best = pid
			best_rank = rank
	return best


func _owned_capital_pid(tag: String, loader: Node, board: Dictionary) -> int:
	if loader == null or not (loader.get("countries") is Dictionary):
		return -1
	var countries: Dictionary = loader.get("countries")
	if not countries.has(tag):
		return -1
	var entry: Variant = countries[tag]
	var cap := -1
	if entry is Dictionary:
		cap = int((entry as Dictionary).get("capital_province_id", -1))
	elif entry is Object and entry != null:
		cap = int((entry as Object).get("capital_province_id"))
	if cap <= 0 or not board.has(cap):
		return -1
	var province: Variant = board[cap]
	if province == null or bool(province.get("is_sea")):
		return -1
	if str(province.get("owner_tag")).strip_edges().to_upper() != tag:
		return -1
	return cap


func _placement_bits(tags: Array[String]) -> String:
	var bits: PackedStringArray = PackedStringArray()
	for tag in tags:
		var places := _provinces_for(tag)
		bits.append("%s@%s" % [tag, str(places.keys())])
	return ", ".join(bits)


func _test_fallback_placement(loader: Node, board: Dictionary, data: Dictionary) -> void:
	var spawner := _spawner_script().new() as Node
	_set_switch("1")
	_clear_factories()
	_spawn(loader)
	var loader_places: Dictionary = {}
	for tag in FALLBACK_SPOT:
		loader_places[tag] = _provinces_for(tag)
	var bad := false
	for tag in FALLBACK_SPOT:
		var places: Dictionary = loader_places[tag]
		var expect := _expected_developed_pid(tag)
		var capital := _owned_capital_pid(tag, loader, board)
		var ok := places.size() == 1 and (places.has(expect) or (capital > 0 and places.has(capital)))
		if tag in ["BRA", "PER"] and (places.has(902885) or places.has(903294)):
			ok = false
		if not ok:
			_fail("%s fallback placement %s expected capital %d or top-developed %d" % [tag, str(places.keys()), capital, expect])
			bad = true
		else:
			print("HeadlessTechMinorInd1Test: PLACEMENT %s places=%s top_developed=%d capital=%d" % [tag, str(places.keys()), expect, capital])
	if not bad:
		_pass("fallback minors BRA/PER and spot minors sit at the capital or top-developed province")
	print("HeadlessTechMinorInd1Test: PLACEMENT_LOADER ", _placement_bits(FALLBACK_SPOT))
	_clear_factories()
	_spawn(null)
	var null_bad := false
	for tag in FALLBACK_SPOT:
		if str(_provinces_for(tag).keys()) != str((loader_places[tag] as Dictionary).keys()):
			_fail("null-loader %s placement %s differs from loader %s" % [tag, str(_provinces_for(tag).keys()), str((loader_places[tag] as Dictionary).keys())])
			null_bad = true
	print("HeadlessTechMinorInd1Test: PLACEMENT_NULL ", _placement_bits(FALLBACK_SPOT))
	if not null_bad:
		_pass("null-loader fallback placement matches the loader path")
	# Switch off: no minor factories, and the off save is the same before and after the on runs.
	_set_switch("unset")
	_clear_factories()
	_spawn(loader)
	var counts := _standard_counts()
	var off_bad := false
	for tag in FALLBACK_SPOT:
		if tag == "MEX":
			continue
		if int(counts.get(tag, 0)) != 0:
			_fail("switch off created %s factories=%d" % [tag, int(counts.get(tag, 0))])
			off_bad = true
	_assert_major_standards("off after placement")
	if not off_bad:
		_pass("switch off leaves fallback minors without new factories")
	spawner.free()
	_set_switch("1")
	_clear_factories()
	_spawn(loader)


func _join_tags(tags: Variant) -> String:
	var copy := PackedStringArray()
	if tags is Array:
		for item in tags as Array:
			copy.append(str(item))
	copy.sort()
	return ",".join(copy)


func _slots_for(tag: String, starting: Dictionary) -> int:
	var defaults: Dictionary = starting.get("defaults", {}) if starting.get("defaults") is Dictionary else {}
	var slots := int(defaults.get("research_slots", 2))
	var countries: Dictionary = starting.get("countries", {}) if starting.get("countries") is Dictionary else {}
	if countries.has(tag) and countries[tag] is Dictionary:
		var row: Dictionary = countries[tag]
		if row.has("research_slots"):
			return int(row["research_slots"])
	return slots


func _qualifies_day0(factories: int, population: int) -> bool:
	return (factories >= 8 and population >= 4000000) or factories >= 10


func _qualifies_1937(factories: int, population: int) -> bool:
	return (factories >= 3 and population >= 2000000) or factories >= 6
