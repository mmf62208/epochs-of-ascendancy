extends SceneTree

## MODS-SCHEMA-1. Isolated XDG user://.
## valid overlay applies; broken mods each produce a specific skip error;
## base data validates against shipped schemas.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessModsSchema1Test.gd

const RULES_PATH := "res://data/production/production_line_rules.json"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessModsSchema1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessModsSchema1Test: ", msg)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_case_valid_overlay()
	_case_bad_json()
	_case_type_mismatch()
	_case_unknown_target()
	_case_missing_manifest()
	_case_missing_dep()
	_case_cycle()
	_case_base_validates()
	_finish(t0)


func _reset() -> void:
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()
	ModSchema.reset_for_test()


func _raw_parse(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


func _write_json(path: String, data: Variant) -> void:
	var parent := path.get_base_dir()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(parent))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_fail("could not write %s" % path)
		return
	if typeof(data) == TYPE_STRING:
		f.store_string(data as String)
	else:
		f.store_string(JSON.stringify(data, "\t"))
	f.close()


func _write_mod(mod_id: String, name: String, overlay_rel: String, overlay: Variant, extra: Dictionary = {}) -> void:
	var root := "user://mods/%s" % mod_id
	var man := {
		"id": mod_id,
		"name": name,
		"version": "1.0.0",
	}
	for k in extra.keys():
		man[k] = extra[k]
	_write_json(root.path_join("mod.json"), man)
	if not overlay_rel.is_empty():
		_write_json(root.path_join("data").path_join(overlay_rel), overlay)


func _write_load_order(rows: Array) -> void:
	_write_json("user://mods/load_order.json", {"mods": rows})


func _skip_reason(mod_id: String) -> String:
	var skipped: Dictionary = ModManager.skipped_mods()
	return str(skipped.get(mod_id, ""))


func _notices_blob() -> String:
	return " ".join(ModManager.notices())


func _case_valid_overlay() -> void:
	_reset()
	_write_mod(
		"schema_ok",
		"Schema OK",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 77}},
	)
	_write_load_order([{"id": "schema_ok", "enabled": true}])
	_reset()
	var loaded := JsonDataLoader.load_dict(RULES_PATH, false)
	var tooling: Variant = loaded.get("tooling", {})
	var got := 0
	if typeof(tooling) == TYPE_DICTIONARY:
		got = int((tooling as Dictionary).get("max_efficiency", 0))
	if got != 77:
		_fail("valid mod did not apply max_efficiency=77 got %d" % got)
		return
	if not _skip_reason("schema_ok").is_empty():
		_fail("valid mod skipped: %s" % _skip_reason("schema_ok"))
		return
	_pass("valid mod overlay applies")


func _case_bad_json() -> void:
	_reset()
	_write_mod("bad_json", "Bad JSON", "", {})
	var path := "user://mods/bad_json/data/production/production_line_rules.json"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string("{ this is not json")
	f.close()
	_write_load_order([{"id": "bad_json", "enabled": true}])
	_reset()
	var loaded := JsonDataLoader.load_dict(RULES_PATH, false)
	var raw: Variant = _raw_parse(RULES_PATH)
	if JSON.stringify(loaded) != JSON.stringify(raw):
		_fail("bad JSON mod still changed base data")
		return
	var reason := _skip_reason("bad_json")
	if reason.findn("JSON") < 0:
		_fail("bad JSON expected skip mentioning JSON, got '%s'" % reason)
		return
	if _notices_blob().findn("bad_json") < 0:
		_fail("bad JSON not in notices")
		return
	_pass("broken JSON skipped with JSON error")


func _case_type_mismatch() -> void:
	_reset()
	_write_mod(
		"bad_type",
		"Bad Type",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": "hot"}},
	)
	_write_load_order([{"id": "bad_type", "enabled": true}])
	_reset()
	var loaded := JsonDataLoader.load_dict(RULES_PATH, false)
	var tooling: Variant = loaded.get("tooling", {})
	var got := 0
	if typeof(tooling) == TYPE_DICTIONARY:
		got = int((tooling as Dictionary).get("max_efficiency", 0))
	if got == 0:
		_fail("type-mismatch case could not read base efficiency")
		return
	var reason := _skip_reason("bad_type")
	if reason.findn("max_efficiency") < 0 or reason.findn("number") < 0:
		_fail("type mismatch expected path+number, got '%s'" % reason)
		return
	if reason.findn("string") < 0 and reason.findn("hot") < 0:
		_fail("type mismatch expected found string, got '%s'" % reason)
		return
	_pass("type mismatch skipped with path expected vs found")


func _case_unknown_target() -> void:
	_reset()
	_write_mod(
		"unknown_file",
		"Unknown File",
		"not_a_family/nope.json",
		{"x": 1},
	)
	_write_load_order([{"id": "unknown_file", "enabled": true}])
	_reset()
	JsonDataLoader.load_dict(RULES_PATH, false)
	var reason := _skip_reason("unknown_file")
	if reason.findn("unknown target") < 0:
		_fail("unknown target expected, got '%s'" % reason)
		return
	_pass("unknown target file skipped")


func _case_missing_manifest() -> void:
	_reset()
	var root := "user://mods/no_name"
	_write_json(root.path_join("mod.json"), {"id": "no_name", "version": "1.0.0"})
	_write_json(
		root.path_join("data/production/production_line_rules.json"),
		{"tooling": {"max_efficiency": 12}},
	)
	_write_load_order([{"id": "no_name", "enabled": true}])
	_reset()
	JsonDataLoader.load_dict(RULES_PATH, false)
	var reason := _skip_reason("no_name")
	if reason.findn("name") < 0:
		_fail("missing manifest name expected, got '%s'" % reason)
		return
	_pass("missing manifest field skipped")


func _case_missing_dep() -> void:
	_reset()
	_write_mod(
		"needs_dep",
		"Needs Dep",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 33}},
		{"dependencies": ["does_not_exist"]},
	)
	_write_load_order([{"id": "needs_dep", "enabled": true}])
	_reset()
	JsonDataLoader.load_dict(RULES_PATH, false)
	var reason := _skip_reason("needs_dep")
	if reason.findn("missing dependency") < 0 or reason.findn("does_not_exist") < 0:
		_fail("missing dependency expected, got '%s'" % reason)
		return
	_pass("missing dependency skipped")


func _case_cycle() -> void:
	_reset()
	_write_mod(
		"cyc_a",
		"Cycle A",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 41}},
		{"dependencies": ["cyc_b"]},
	)
	_write_mod(
		"cyc_b",
		"Cycle B",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 42}},
		{"dependencies": ["cyc_a"]},
	)
	_write_load_order([
		{"id": "cyc_a", "enabled": true},
		{"id": "cyc_b", "enabled": true},
	])
	_reset()
	JsonDataLoader.load_dict(RULES_PATH, false)
	var ra := _skip_reason("cyc_a")
	var rb := _skip_reason("cyc_b")
	if ra.findn("cycle") < 0 or rb.findn("cycle") < 0:
		_fail("cycle expected, got a='%s' b='%s'" % [ra, rb])
		return
	_pass("load-order cycle skipped")


func _case_base_validates() -> void:
	_reset()
	var errors := ModSchema.validate_all_base_files()
	if not errors.is_empty():
		var shown := mini(errors.size(), 8)
		var blob := ""
		for i in range(shown):
			blob += "\n    " + errors[i]
		_fail("base data schema mismatches (%d):%s" % [errors.size(), blob])
		return
	_pass("base data validates against shipped schemas")


func _finish(t0: int) -> void:
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessModsSchema1Test: seconds=%.3f" % sec)
	print("HeadlessModsSchema1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessModsSchema1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)
