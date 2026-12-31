extends SceneTree

## COMBAT-RULES-MOD-1. Combat rules load through JsonDataLoader, so a mod can
## override them. Isolated XDG user:// so real player mods cannot leak in.
## (a) no mods: CombatRules.rules() = defaults merged with the raw base file
## (b) one enabled mod overrides exactly one combat_rules value; the rest stay
## (c) mods folder removed again: back to the base value
## (d) bad overlays: the mod is skipped and logged, rules equal base
## Must FAIL on 0eef94b5 (CombatRules reads the file directly) and PASS on the tip.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessCombatRulesMod1Test.gd

const RULES_PATH := "res://data/combat/combat_rules.json"
const OVERRIDE_KEY := "defense_bonus_ceiling"
const OVERRIDE_VALUE := 0.42

var _failures := 0
var _rules_scr: Script = null


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessCombatRulesMod1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessCombatRulesMod1Test: ", msg)


func _run() -> void:
	_rules_scr = load("res://scripts/combat/CombatRules.gd") as Script
	if _rules_scr == null:
		_fail("CombatRules.gd missing")
		_finish()
		return
	if not _rules_scr.has_method("reset_cache_for_test"):
		print("  [NOTE] HeadlessCombatRulesMod1Test: CombatRules has no reset_cache_for_test")
	_wipe_mods()
	_reset()
	var base := _loaded_rules()
	var raw: Variant = _raw_parse(RULES_PATH)
	if typeof(raw) != TYPE_DICTIONARY:
		_fail("base combat_rules.json did not parse")
		_finish()
		return
	var raw_d: Dictionary = raw
	if ModManager.has_enabled_mods():
		_fail("case a: has_enabled_mods true with no mods")
	var base_ok := true
	for k in raw_d.keys():
		if not base.has(k) or _canon(base[k]) != _canon(raw_d[k]):
			_fail("case a: %s differs from base file" % str(k))
			base_ok = false
	if absf(float(base.get(OVERRIDE_KEY, -1.0)) - float(raw_d.get(OVERRIDE_KEY, -2.0))) > 0.000001:
		base_ok = false
	if JsonDataLoader.covered_family_for(RULES_PATH) != "combat":
		_fail("covered_family_for(%s) = %s (want combat)" % [RULES_PATH, JsonDataLoader.covered_family_for(RULES_PATH)])
		base_ok = false
	if base_ok:
		_pass("case a no mods: CombatRules matches base file (%d keys, %s=%.2f)" % [raw_d.size(), OVERRIDE_KEY, float(base.get(OVERRIDE_KEY, -1.0))])

	# (b) one mod overrides exactly one value.
	_wipe_mods()
	_write_mod("crm_ceiling", {OVERRIDE_KEY: OVERRIDE_VALUE})
	_write_json("user://mods/load_order.json", {"mods": [{"id": "crm_ceiling", "enabled": true}]})
	_reset()
	var modded := _loaded_rules()
	var via_loader: Dictionary = JsonDataLoader.load_dict(RULES_PATH, false)
	print("  [INFO] modded=%s loader=%s base=%s enabled=%s touched=%s" % [
		str(modded.get(OVERRIDE_KEY)), str(via_loader.get(OVERRIDE_KEY)), str(base.get(OVERRIDE_KEY)),
		str(ModManager.has_enabled_mods()), str(ModManager.mods_that_touched(RULES_PATH)),
	])
	if absf(float(via_loader.get(OVERRIDE_KEY, -1.0)) - OVERRIDE_VALUE) > 0.000001:
		_fail("case b: JsonDataLoader did not apply the overlay (%s=%s)" % [OVERRIDE_KEY, str(via_loader.get(OVERRIDE_KEY))])
	if absf(float(modded.get(OVERRIDE_KEY, -1.0)) - OVERRIDE_VALUE) > 0.000001:
		_fail("case b: CombatRules %s=%s, want mod value %.2f" % [OVERRIDE_KEY, str(modded.get(OVERRIDE_KEY)), OVERRIDE_VALUE])
	var changed: Array = []
	var keys: Dictionary = {}
	for k in base.keys():
		keys[k] = true
	for k in modded.keys():
		keys[k] = true
	for k in keys.keys():
		if not base.has(k) or not modded.has(k) or _canon(base[k]) != _canon(modded[k]):
			changed.append(str(k))
	changed.sort()
	if changed != [OVERRIDE_KEY]:
		_fail("case b: changed keys %s (want only %s)" % [str(changed), OVERRIDE_KEY])
	elif absf(float(modded.get(OVERRIDE_KEY, -1.0)) - OVERRIDE_VALUE) <= 0.000001:
		_pass("case b one mod: %s %.2f -> %.2f, every other key unchanged (%d keys)" % [
			OVERRIDE_KEY, float(base.get(OVERRIDE_KEY, -1.0)), OVERRIDE_VALUE, keys.size(),
		])
	var touches := ModManager.mods_that_touched(RULES_PATH)
	if touches.size() != 1 or str(touches[0]) != "crm_ceiling":
		_fail("case b: provenance touches=%s" % str(touches))

	# The ceiling is used by evaluate: stacked defense clamps to the mod value.
	if bool(_rules_scr.call("enabled")):
		var stacked: Dictionary = _rules_scr.call("evaluate", {
			"attacker_power": 100.0, "defender_power": 100.0, "planning": 0.0,
			"entrenchment": 1.0, "supply_attacker": 1.0, "supply_defender": 1.0,
			"stance": "press", "day_index": 0, "terrain": "mountains",
			"ground_hard": true, "rhine_kind": "unbridged", "fort_level": 0.0,
		})
		if absf(float(stacked.get("defender_power", -1.0)) - 100.0 * (1.0 + OVERRIDE_VALUE)) > 0.02:
			_fail("case b: evaluate defender %.4f, want %.4f from mod ceiling" % [float(stacked.get("defender_power", -1.0)), 100.0 * (1.0 + OVERRIDE_VALUE)])
		else:
			_pass("case b evaluate clamps stacked defense with the mod ceiling (def %.2f)" % float(stacked.get("defender_power", -1.0)))

	# (c) no mods again.
	_wipe_mods()
	_reset()
	var again := _loaded_rules()
	if _canon(again) != _canon(base):
		_fail("case c: after removing the mod, CombatRules differs from the no-mods load")
	else:
		_pass("case c mods removed: CombatRules equals the no-mods base again")
	_case_bad_overlays(base)
	_finish()


func _case_bad_overlays(base: Dictionary) -> void:
	var cases: Array = [
		["wrong_type", {"defense_bonus_ceiling": "hot"}, "$.defense_bonus_ceiling"],
		["null_value", {"stance_press_mult": null}, "$.stance_press_mult"],
		["unknown_key", {"defense_bonus_celing": 0.3}, "unexpected field"],
		["append_object", {"terrain_stretch": {"_append": [2.0]}}, "operator _append is not allowed on object"],
		["append_root", {"_append": [{"fort_bonus": 1.0}]}, "operator _append is not allowed on object"],
		["append_number", {"fort_bonus": {"_append": [1.0]}}, "$.fort_bonus"],
		["bad_terrain", {"terrain_defense_bonus": {"forest": "high"}}, "$.terrain_defense_bonus.forest"],
		["bad_array", {"hard_ground_terrains": [3]}, "$.hard_ground_terrains"],
		["root_array", [1, 2, 3], "expected"],
		["invalid_json", "{ this is not json ", "invalid JSON"],
	]
	var before := _failures
	for c_v in cases:
		var c: Array = c_v
		var label := str(c[0])
		var mid := "crm_bad_%s" % label
		_wipe_mods()
		var root := "user://mods/%s" % mid
		_write_json(root.path_join("mod.json"), {"id": mid, "name": mid, "version": "1.0.0"})
		var op := root.path_join("data/combat/combat_rules.json")
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(op.get_base_dir()))
		var f := FileAccess.open(op, FileAccess.WRITE)
		if f == null:
			_fail("case d %s: could not write overlay" % label)
			continue
		if label == "invalid_json":
			f.store_string(str(c[1]))
		else:
			f.store_string(JSON.stringify(c[1]))
		f.close()
		_write_json("user://mods/load_order.json", {"mods": [{"id": mid, "enabled": true}]})
		_reset()
		var got := _loaded_rules()
		var via := JsonDataLoader.load_dict(RULES_PATH, false)
		var reason := str(ModManager.skipped_mods().get(mid, ""))
		var ok := true
		if reason.is_empty() or reason.find(str(c[2])) < 0:
			_fail("case d %s: skip reason '%s' (want it to contain '%s')" % [label, reason, str(c[2])])
			ok = false
		var logged := false
		for note in ModManager.notices():
			if str(note).find(mid) >= 0 and str(note).find("skipped") >= 0:
				logged = true
		if not logged:
			_fail("case d %s: no skip notice for %s" % [label, mid])
			ok = false
		if _canon(got) != _canon(base):
			_fail("case d %s: CombatRules differs from base" % label)
			ok = false
		if _canon(via) != _canon(_raw_parse(RULES_PATH)):
			_fail("case d %s: loader data differs from base" % label)
			ok = false
		if not ModManager.mods_that_touched(RULES_PATH).is_empty():
			_fail("case d %s: skipped mod still touched the file" % label)
			ok = false
		if bool(_rules_scr.call("enabled")):
			_rules_scr.call("evaluate", {
				"attacker_power": 100.0, "defender_power": 100.0, "planning": 0.0,
				"entrenchment": 1.0, "supply_attacker": 1.0, "supply_defender": 1.0,
				"stance": "press", "day_index": 0, "terrain": "forest",
				"ground_hard": true, "rhine_kind": "unbridged", "fort_level": 0.0,
			})
			_rules_scr.call("terrain_stretch", "forest")
		if ok:
			print("  [INFO] case d %s: skipped (%s), rules = base" % [label, reason])
	_wipe_mods()
	_reset()
	_loaded_rules()
	if _failures == before:
		_pass("case d bad overlays: %d mods skipped and logged, rules equal base" % cases.size())


func _loaded_rules() -> Dictionary:
	if _rules_scr.has_method("reset_cache_for_test"):
		_rules_scr.call("reset_cache_for_test")
	var v: Variant = _rules_scr.call("rules")
	return v if v is Dictionary else {}


func _reset() -> void:
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()


func _wipe_mods() -> void:
	var abs_mods := ProjectSettings.globalize_path("user://mods")
	if not abs_mods.is_empty() and DirAccess.dir_exists_absolute(abs_mods):
		OS.execute("rm", PackedStringArray(["-rf", abs_mods]), [], true)


func _raw_parse(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


func _write_json(path: String, data: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_fail("could not write %s" % path)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func _write_mod(mod_id: String, overlay: Dictionary) -> void:
	var root := "user://mods/%s" % mod_id
	_write_json(root.path_join("mod.json"), {"id": mod_id, "name": mod_id, "version": "1.0.0"})
	_write_json(root.path_join("data/combat/combat_rules.json"), overlay)


func _canon(v: Variant) -> String:
	var t := typeof(v)
	if t == TYPE_DICTIONARY:
		var d: Dictionary = v
		var keys: Array = []
		for k in d.keys():
			keys.append(str(k))
		keys.sort()
		var parts: PackedStringArray = PackedStringArray()
		for k in keys:
			parts.append(JSON.stringify(str(k)) + ":" + _canon(d[k]))
		return "{" + ",".join(parts) + "}"
	if t == TYPE_ARRAY:
		var parts2: PackedStringArray = PackedStringArray()
		for x in v as Array:
			parts2.append(_canon(x))
		return "[" + ",".join(parts2) + "]"
	if t == TYPE_INT or t == TYPE_FLOAT:
		return "n" + str(float(v))
	return "t%d:%s" % [t, var_to_str(v)]


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessCombatRulesMod1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessCombatRulesMod1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
