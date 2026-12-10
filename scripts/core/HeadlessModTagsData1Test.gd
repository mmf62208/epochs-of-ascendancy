extends SceneTree

## MOD-TAGS-DATA-1: nation tag lists load from data/diplomacy/nation_tag_lists.json.
## Fails on a build that still has only the old constants (no accessors, no file).
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessModTagsData1Test.gd

const LISTS_PATH := "res://data/diplomacy/nation_tag_lists.json"
const CHI_NOTE := "CHI is absent from world_full on purpose for now; adding China to world_full is a separate later decision (OP, Dec 10 2026)."
const OLD_DEMOCRACY: Array = ["FRA", "ENG", "USA"]
const OLD_EXTRA: Array = ["POL", "CHI"]
const OLD_PREF_KEYS: Array = ["GER", "FRA", "SOV", "JAP", "USA", "ITA", "ENG", "POL"]
const OLD_PREFS: Dictionary = {
	"GER": ["FRA", "POL", "SOV"],
	"FRA": ["GER", "ITA"],
	"SOV": ["POL", "GER"],
	"JAP": ["CHI", "SOV"],
	"USA": ["JAP"],
	"ITA": ["FRA"],
	"ENG": ["GER"],
	"POL": ["GER", "SOV"],
}
const OWNERSHIP_YEARS: Array = ["1910", "1918", "1936", "1945", "2026"]

var _failures: int = 0
var _ai: GDScript
var _war: GDScript


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	await process_frame
	if not _api_present():
		_finish(t0)
		return
	_test_load_matches_old_constants()
	_test_schema()
	_test_chi_union()
	_test_behaviour()
	_finish(t0)


func _api_present() -> bool:
	_ai = load("res://scripts/combat/LandBattleAi.gd") as GDScript
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	if _ai == null or _war == null:
		_fail("LandBattleAi or WarStateDomain script missing")
		return false
	var missing: PackedStringArray = PackedStringArray()
	for name in ["democracy_tags", "declare_extra_targets", "preferred_foes", "nation_tag_lists_schema_error", "nation_tag_lists_error_for_path", "nation_tag_lists_error_for_text", "tag_in_world_full", "tag_in_shipped_scenarios", "world_full_tag_count", "shipped_scenario_tag_count", "shipped_scenario_tag_sources"]:
		if not _script_has(_ai, name):
			missing.append("LandBattleAi." + name)
	for name2 in ["democracy_tags", "declare_extra_targets"]:
		if not _script_has(_war, name2):
			missing.append("WarStateDomain." + name2)
	if not missing.is_empty():
		_fail("accessors/data file are not on this build: %s" % ", ".join(missing))
		return false
	if not FileAccess.file_exists(LISTS_PATH):
		_fail("missing data file %s" % LISTS_PATH)
		return false
	_pass("accessors and %s are present" % LISTS_PATH)
	return true


func _test_load_matches_old_constants() -> void:
	var demos_v: Variant = _war.call("democracy_tags")
	var extra_v: Variant = _war.call("declare_extra_targets")
	if not _arrays_equal(demos_v, OLD_DEMOCRACY, "WarStateDomain.democracy_tags"):
		return
	if not _arrays_equal(extra_v, OLD_EXTRA, "WarStateDomain.declare_extra_targets"):
		return
	var ai_demos_v: Variant = _ai.call("democracy_tags")
	var ai_extra_v: Variant = _ai.call("declare_extra_targets")
	if not _arrays_equal(ai_demos_v, OLD_DEMOCRACY, "LandBattleAi.democracy_tags"):
		return
	if not _arrays_equal(ai_extra_v, OLD_EXTRA, "LandBattleAi.declare_extra_targets"):
		return
	if not _prefs_match_old():
		return
	var mutated_v: Variant = _ai.call("preferred_foes", "GER")
	if not (mutated_v is Array):
		_fail("preferred_foes(GER) did not return an array")
		return
	var mutated: Array = mutated_v
	mutated.append("ZZZ")
	var again: Variant = _ai.call("preferred_foes", "GER")
	if again is Array and (again as Array).has("ZZZ"):
		_fail("preferred_foes cache was mutated by the caller")
		return
	var demos_mut_v: Variant = _war.call("democracy_tags")
	if not (demos_mut_v is Array):
		_fail("democracy_tags did not return an array for the mutation check")
		return
	var demos_mut: Array = demos_mut_v
	demos_mut.append("ZZZ")
	var demos_again: Variant = _war.call("democracy_tags")
	if demos_again is Array and (demos_again as Array).has("ZZZ"):
		_fail("democracy_tags cache was mutated by the caller")
		return
	if not _file_matches_accessors():
		return
	_pass("lists match the old constants, in order, and callers cannot mutate the cache")


func _prefs_match_old() -> bool:
	for key_v in OLD_PREF_KEYS:
		var key := str(key_v)
		var got: Variant = _ai.call("preferred_foes", key)
		var exp_v: Variant = OLD_PREFS.get(key, [])
		if not (exp_v is Array):
			_fail("old prefs for %s are not an array" % key)
			return false
		if not _arrays_equal(got, exp_v, "preferred_foes(%s)" % key):
			return false
	var bel: Variant = _ai.call("preferred_foes", "BEL")
	if not (bel is Array) or (bel as Array).size() != 0:
		_fail("preferred_foes(BEL) want [] got %s" % str(bel))
		return false
	return true


func _file_matches_accessors() -> bool:
	var text := FileAccess.get_file_as_string(LISTS_PATH)
	var parsed: Variant = JSON.parse_string(text)
	if not (parsed is Dictionary):
		_fail("shipped file did not parse as an object")
		return false
	var body: Dictionary = parsed
	if not _arrays_equal(body.get("democracy_tags"), OLD_DEMOCRACY, "file democracy_tags"):
		return false
	if not _arrays_equal(body.get("declare_extra_targets"), OLD_EXTRA, "file declare_extra_targets"):
		return false
	var prefs_v: Variant = body.get("preferred_foes", {})
	if not (prefs_v is Dictionary):
		_fail("file preferred_foes is not an object")
		return false
	var prefs: Dictionary = prefs_v
	var keys: Array = prefs.keys()
	if not _arrays_equal(keys, OLD_PREF_KEYS, "file preferred_foes key order"):
		return false
	for key_v2 in keys:
		var key2 := str(key_v2)
		if not _arrays_equal(prefs[key2], OLD_PREFS.get(key2, []), "file preferred_foes.%s" % key2):
			return false
		if not _arrays_equal(_ai.call("preferred_foes", key2), prefs[key2], "accessor vs file %s" % key2):
			return false
	return true


func _test_schema() -> void:
	var shipped := str(_ai.call("nation_tag_lists_error_for_path", LISTS_PATH))
	if not shipped.is_empty():
		_fail("shipped file schema: %s" % shipped)
		return
	_pass("shipped file schema ok")
	var missing_path := "res://data/diplomacy/nation_tag_lists_missing.json"
	var missing := str(_ai.call("nation_tag_lists_error_for_path", missing_path))
	var missing_want := "nation_tag_lists: missing file %s" % missing_path
	print("MOD_TAGS missing_file_error=%s" % missing)
	if missing != missing_want:
		_fail("missing file error got %s" % missing)
	var invalid := str(_ai.call("nation_tag_lists_error_for_text", "{", LISTS_PATH))
	var invalid_want := "nation_tag_lists: %s is not valid JSON" % LISTS_PATH
	print("MOD_TAGS invalid_json_error=%s" % invalid)
	if invalid != invalid_want:
		_fail("invalid json error got %s" % invalid)
	var unreadable_label := "nation_tag_lists: unreadable file %s" % LISTS_PATH
	print("MOD_TAGS unreadable_file_error=%s" % unreadable_label)
	_expect_schema({"declare_extra_targets": [], "preferred_foes": {}}, "missing key democracy_tags")
	_expect_schema({"democracy_tags": "FRA", "declare_extra_targets": [], "preferred_foes": {}}, "democracy_tags is not an array")
	_expect_schema({"democracy_tags": [1], "declare_extra_targets": [], "preferred_foes": {}}, "democracy_tags element 0 is not a string")
	_expect_schema({"democracy_tags": ["fra"], "declare_extra_targets": [], "preferred_foes": {}}, "is not an upper-case 3-letter tag")
	_expect_schema({"democracy_tags": ["XXX"], "declare_extra_targets": [], "preferred_foes": {}}, "tag XXX is not in the shipped scenario tag union")
	var chi_ok: Dictionary = {
		"democracy_tags": ["FRA"],
		"declare_extra_targets": ["CHI"],
		"preferred_foes": {"JAP": ["CHI"]},
	}
	var chi_err := str(_ai.call("nation_tag_lists_schema_error", chi_ok, LISTS_PATH))
	if not chi_err.is_empty():
		_fail("CHI should pass schema, got %s" % chi_err)
	else:
		_pass("CHI passes the shipped-scenario union check")


func _expect_schema(data: Dictionary, needle: String) -> void:
	var err := str(_ai.call("nation_tag_lists_schema_error", data, LISTS_PATH))
	print("MOD_TAGS schema_error needle=%s got=%s" % [needle, err])
	if err.is_empty():
		_fail("schema accepted bad input (%s)" % needle)
	elif err.find(needle) < 0 or err.find(LISTS_PATH) < 0:
		_fail("schema error for %s was %s" % [needle, err])
	else:
		_pass("schema rejects %s" % needle)


func _test_chi_union() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/combat/LandBattleAi.gd")
	if src.find(CHI_NOTE) < 0:
		_fail("missing code comment: %s" % CHI_NOTE)
	else:
		_pass(CHI_NOTE)
	var chi_full: bool = bool(_ai.call("tag_in_world_full", "CHI"))
	var chi_union: bool = bool(_ai.call("tag_in_shipped_scenarios", "CHI"))
	var fra_full: bool = bool(_ai.call("tag_in_world_full", "FRA"))
	var xxx_union: bool = bool(_ai.call("tag_in_shipped_scenarios", "XXX"))
	var n_full: int = int(_ai.call("world_full_tag_count"))
	var n_union: int = int(_ai.call("shipped_scenario_tag_count"))
	var sources_v: Variant = _ai.call("shipped_scenario_tag_sources")
	print("MOD_TAGS union=%d world_full=%d chi_in_union=%s chi_in_world_full=%s" % [n_union, n_full, chi_union, chi_full])
	if sources_v is PackedStringArray:
		for path_v in sources_v:
			print("MOD_TAGS source %s" % str(path_v))
	elif sources_v is Array:
		for path_v2 in sources_v:
			print("MOD_TAGS source %s" % str(path_v2))
	else:
		_fail("tag sources did not return an array (%s)" % str(sources_v))
		return
	if chi_full:
		_fail("CHI is in the world_full-only tag set")
	elif not chi_union:
		_fail("CHI is not in the shipped scenario union")
	elif not fra_full:
		_fail("FRA missing from world_full tags")
	elif xxx_union:
		_fail("XXX was treated as a shipped tag")
	elif n_full != 17 or n_union != 125:
		_fail("tag counts world_full=%d union=%d (want 17 and 125)" % [n_full, n_union])
	elif not _sources_cover_years(sources_v):
		_fail("tag sources did not include every ownership year")
	else:
		_pass("CHI is not in world_full (%d tags) and is in the union (%d tags)" % [n_full, n_union])


func _sources_cover_years(sources_v: Variant) -> bool:
	var blob := ""
	if sources_v is PackedStringArray:
		for path_v in sources_v:
			blob += str(path_v) + "\n"
	elif sources_v is Array:
		for path_v2 in sources_v:
			blob += str(path_v2) + "\n"
	if blob.find("res://data/scenarios/world_full.json") < 0:
		return false
	if blob.find("res://data/scenarios/world_accurate.json") < 0:
		return false
	for year_v in OWNERSHIP_YEARS:
		var year := str(year_v)
		var full_name := "res://data/provinces_world_full/province_ownership_%s.json" % year
		var acc_name := "res://data/provinces_world_accurate/province_ownership_%s.json" % year
		if blob.find(full_name) < 0 or blob.find(acc_name) < 0:
			return false
	return true


func _test_behaviour() -> void:
	var hook := load("res://scripts/ui/PlayNextHook.gd") as GDScript
	if hook == null or not _script_has(hook, "score_chip_target"):
		_fail("PlayNextHook.score_chip_target missing")
		return
	var usa_demo: bool = bool(_war.call("_is_democracy", "USA"))
	var ger_demo: bool = bool(_war.call("_is_democracy", "GER"))
	var pool_chi: bool = bool(_war.call("_declare_pool_ok", "CHI"))
	var pool_pol: bool = bool(_war.call("_declare_pool_ok", "POL"))
	var pool_usa: bool = bool(_war.call("_declare_pool_ok", "USA"))
	var pool_xxx: bool = bool(_war.call("_declare_pool_ok", "XXX"))
	print("MOD_TAGS democracy USA=%s GER=%s pool CHI=%s POL=%s USA=%s XXX=%s" % [usa_demo, ger_demo, pool_chi, pool_pol, pool_usa, pool_xxx])
	if usa_demo != true or ger_demo != false:
		_fail("democracy USA=%s GER=%s" % [usa_demo, ger_demo])
	elif pool_chi != true or pool_pol != true or pool_usa != true or pool_xxx != false:
		_fail("declare pool CHI=%s POL=%s USA=%s XXX=%s" % [pool_chi, pool_pol, pool_usa, pool_xxx])
	else:
		_pass("democracy and declare pool match the old lists")
	var opp_fra: Dictionary = {"tag": "GER", "defender_tag": "FRA", "defender_power": 80.0}
	var opp_bel: Dictionary = {"tag": "GER", "defender_tag": "BEL", "defender_power": 80.0}
	var opp_chi: Dictionary = {"tag": "JAP", "defender_tag": "CHI", "defender_power": 80.0}
	var opp_jfra: Dictionary = {"tag": "JAP", "defender_tag": "FRA", "defender_power": 80.0}
	var ger_fra: float = float(_ai.call("score_opportunity", opp_fra))
	var ger_bel: float = float(_ai.call("score_opportunity", opp_bel))
	var jap_chi: float = float(_ai.call("score_opportunity", opp_chi))
	var jap_fra: float = float(_ai.call("score_opportunity", opp_jfra))
	print("MOD_TAGS score ger_fra=%s ger_bel=%s jap_chi=%s jap_fra=%s" % [ger_fra, ger_bel, jap_chi, jap_fra])
	if not is_equal_approx(ger_fra - ger_bel, 2.5) or ger_fra <= ger_bel:
		_fail("GER preferred FRA score %s vs BEL %s" % [ger_fra, ger_bel])
	elif not is_equal_approx(jap_chi - jap_fra, 2.5) or jap_chi <= jap_fra:
		_fail("JAP preferred CHI score %s vs FRA %s" % [jap_chi, jap_fra])
	else:
		_pass("score_opportunity preferred bonus is 2.5")
	var c_fra: float = float(hook.call("score_chip_target", "GER", "FRA"))
	var c_pol: float = float(hook.call("score_chip_target", "GER", "POL"))
	var c_sov: float = float(hook.call("score_chip_target", "GER", "SOV"))
	var c_bel: float = float(hook.call("score_chip_target", "GER", "BEL"))
	var c_chi: float = float(hook.call("score_chip_target", "JAP", "CHI"))
	var c_jsov: float = float(hook.call("score_chip_target", "JAP", "SOV"))
	print("MOD_TAGS chip GER/FRA=%s GER/POL=%s GER/SOV=%s GER/BEL=%s JAP/CHI=%s JAP/SOV=%s" % [c_fra, c_pol, c_sov, c_bel, c_chi, c_jsov])
	if not is_equal_approx(c_fra, 1.0) or not is_equal_approx(c_pol, 0.8) or not is_equal_approx(c_sov, 0.6):
		_fail("chip preferred scores %s %s %s" % [c_fra, c_pol, c_sov])
	elif not is_equal_approx(c_bel, 0.42):
		_fail("chip non-preferred %s" % c_bel)
	elif not is_equal_approx(c_chi, 1.0) or not is_equal_approx(c_jsov, 0.8):
		_fail("chip JAP CHI=%s SOV=%s" % [c_chi, c_jsov])
	elif c_fra <= c_pol or c_pol <= c_sov or c_sov <= c_bel:
		_fail("chip order collapsed")
	else:
		_pass("PlayNextHook preferred-foe scores keep index order")


func _arrays_equal(got: Variant, expected: Variant, label: String) -> bool:
	if not (expected is Array):
		_fail("%s expected value is not an array (%s)" % [label, str(expected)])
		return false
	if not (got is Array):
		_fail("%s did not return an array (%s)" % [label, str(got)])
		return false
	var arr: Array = got
	var want: Array = expected
	if arr.size() != want.size():
		_fail("%s size %d want %d (%s)" % [label, arr.size(), want.size(), str(arr)])
		return false
	for i in want.size():
		if str(arr[i]) != str(want[i]):
			_fail("%s[%d]=%s want %s" % [label, i, str(arr[i]), str(want[i])])
			return false
	return true


func _script_has(scr: GDScript, method_name: String) -> bool:
	for m in scr.get_script_method_list():
		if typeof(m) == TYPE_DICTIONARY and str((m as Dictionary).get("name", "")) == method_name:
			return true
	return false


func _finish(t0: int) -> void:
	var ok := _failures == 0
	print("HeadlessModTagsData1Test: wall_ms=%d" % (Time.get_ticks_msec() - t0))
	print("HeadlessModTagsData1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessModTagsData1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessModTagsData1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessModTagsData1Test: ", msg)
