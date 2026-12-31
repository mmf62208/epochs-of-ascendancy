extends SceneTree

## MODS-LOADER-1. Isolated XDG user:// so real player mods cannot leak in.
## (a) no mods = identical data vs a raw parse
## (b) one enabled test mod overrides a value
## (c) two mods in order: last wins
## (d) a disabled mod does not apply
## Fix R1: blocked use_province_data_dir + province layers; duplicate ids;
## duplicate load-order; symlink jail; _patch keyed upsert (no-key items ignored).
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessModsLoader1Test.gd

const RULES_PATH := "res://data/production/production_line_rules.json"
const NATIONS_PATH := "res://data/nations/nation_tags1.json"
const DECISIONS_PATH := "res://data/decisions/opening_1936.json"
const TECH_START_PATH := "res://data/technology/starting/1936.json"
const TRAITS_PATH := "res://data/leaders/traits.json"
const SCENARIO_RULES := "res://data/scenarios/campaign_rules_1936.json"
const TEMPLATE_PATH := "res://data/unit_templates/ger_armor_1936.json"
const TREE_PATH := "res://data/technology/trees/support_radio.json"
const IDENTITY_PATHS: PackedStringArray = [
	RULES_PATH,
	NATIONS_PATH,
	DECISIONS_PATH,
	TECH_START_PATH,
	TRAITS_PATH,
	SCENARIO_RULES,
	TEMPLATE_PATH,
	TREE_PATH,
]

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessModsLoader1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessModsLoader1Test: ", msg)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_reset()
	_case_a_identity()
	_case_b_override()
	_case_c_last_wins()
	_case_d_disabled()
	_case_merge_ops()
	_case_blocked_data_dir()
	_case_blocked_layers()
	_case_duplicate_mod_id()
	_case_duplicate_load_order()
	_case_symlink_jail()
	_finish(t0)


func _reset() -> void:
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()


func _wipe_mods() -> void:
	var abs_mods := ProjectSettings.globalize_path("user://mods")
	if not abs_mods.is_empty():
		OS.execute("rm", PackedStringArray(["-rf", abs_mods]), [], true)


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
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func _write_mod(mod_id: String, name: String, overlay_rel: String, overlay: Dictionary, extra_manifest: Dictionary = {}) -> void:
	var root := "user://mods/%s" % mod_id
	var man := {
		"id": mod_id,
		"name": name,
		"version": "1.0.0",
	}
	for k in extra_manifest.keys():
		man[k] = extra_manifest[k]
	_write_json(root.path_join("mod.json"), man)
	_write_json(root.path_join("data").path_join(overlay_rel), overlay)


func _write_load_order(rows: Array) -> void:
	_write_json("user://mods/load_order.json", {"mods": rows})


func _stringify(v: Variant) -> String:
	return JSON.stringify(v)


func _load_dict(path: String) -> Dictionary:
	return JsonDataLoader.load_dict(path, false)


func _touched(path: String) -> PackedStringArray:
	return ModManager.mods_that_touched(path)


func _case_a_identity() -> void:
	_wipe_mods()
	_reset()
	if ModManager.has_enabled_mods():
		_fail("case a has_enabled_mods true with empty user://mods")
		return
	var ok := true
	for path in IDENTITY_PATHS:
		if not FileAccess.file_exists(path):
			_fail("case a missing %s" % path)
			ok = false
			continue
		var via_loader: Variant = JsonDataLoader.load_variant(path, false)
		var via_raw: Variant = _raw_parse(path)
		if _stringify(via_loader) != _stringify(via_raw):
			_fail("case a mismatch %s" % path)
			ok = false
	if ok:
		_pass("case a no mods = identical data (%d files)" % IDENTITY_PATHS.size())


func _case_b_override() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"test_override",
		"Test Override",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 77}},
	)
	_write_load_order([{"id": "test_override", "enabled": true}])
	_reset()
	var loaded: Dictionary = _load_dict(RULES_PATH)
	var tooling: Variant = loaded.get("tooling", {})
	var got := 0
	if typeof(tooling) == TYPE_DICTIONARY:
		got = int((tooling as Dictionary).get("max_efficiency", 0))
	var raw: Variant = _raw_parse(RULES_PATH)
	var base_eff := 100
	if typeof(raw) == TYPE_DICTIONARY:
		var bt: Variant = (raw as Dictionary).get("tooling", {})
		if typeof(bt) == TYPE_DICTIONARY:
			base_eff = int((bt as Dictionary).get("max_efficiency", 100))
	if base_eff == 77:
		_fail("case b base data already 77 — pick another field")
		return
	if got != 77:
		_fail("case b expected overlay max_efficiency=77 got %d" % got)
		return
	var touches := _touched(RULES_PATH)
	if touches.size() != 1 or touches[0] != "test_override":
		_fail("case b provenance touches=%s" % str(touches))
		return
	if not ModManager.has_enabled_mods():
		_fail("case b has_enabled_mods false")
		return
	_pass("case b enabled mod overrides tooling.max_efficiency 77")


func _case_c_last_wins() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"mod_first",
		"First",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 77}},
	)
	_write_mod(
		"mod_second",
		"Second",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 88}},
	)
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var loaded: Dictionary = _load_dict(RULES_PATH)
	var tooling: Variant = loaded.get("tooling", {})
	var got := 0
	if typeof(tooling) == TYPE_DICTIONARY:
		got = int((tooling as Dictionary).get("max_efficiency", 0))
	if got != 88:
		_fail("case c last-wins expected 88 got %d" % got)
		return
	var touches := _touched(RULES_PATH)
	if touches.size() != 2 or touches[0] != "mod_first" or touches[1] != "mod_second":
		_fail("case c provenance %s" % str(touches))
		return
	_pass("case c two mods last-wins 88")


func _case_d_disabled() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"mod_on",
		"On",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 77}},
	)
	_write_mod(
		"mod_off",
		"Off",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 11}},
	)
	_write_load_order([
		{"id": "mod_on", "enabled": true},
		{"id": "mod_off", "enabled": false},
	])
	_reset()
	var loaded: Dictionary = _load_dict(RULES_PATH)
	var tooling: Variant = loaded.get("tooling", {})
	var got := 0
	if typeof(tooling) == TYPE_DICTIONARY:
		got = int((tooling as Dictionary).get("max_efficiency", 0))
	if got != 77:
		_fail("case d disabled mod applied; expected 77 got %d" % got)
		return
	var ids := ModManager.enabled_mod_ids()
	if ids.size() != 1 or ids[0] != "mod_on":
		_fail("case d enabled_mod_ids=%s" % str(ids))
		return
	_pass("case d disabled mod does not apply")


func _case_merge_ops() -> void:
	var base := {
		"tags": [
			{"tag": "GER", "name": "Germany"},
			{"tag": "FRA", "name": "France"},
		],
		"note": "x",
	}
	var overlay := {
		"note": "y",
		"tags": {
			"_merge_by": "tag",
			"_remove": ["FRA"],
			"_append": [
				{"tag": "GER", "name": "German Reich"},
				{"tag": "ITA", "name": "Italy"},
			],
		},
	}
	var merged: Variant = ModMerge.merge(base, overlay)
	if typeof(merged) != TYPE_DICTIONARY:
		_fail("case merge root not dict")
		return
	var d: Dictionary = merged
	if str(d.get("note", "")) != "y":
		_fail("case merge deep-merge scalar last-wins")
		return
	var tags: Variant = d.get("tags", [])
	if typeof(tags) != TYPE_ARRAY or (tags as Array).size() != 2:
		_fail("case merge tags size=%s" % str(tags))
		return
	var ger_name := ""
	var has_ita := false
	var has_fra := false
	for row in tags as Array:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var tag := str((row as Dictionary).get("tag", ""))
		if tag == "GER":
			ger_name = str((row as Dictionary).get("name", ""))
		elif tag == "ITA":
			has_ita = true
		elif tag == "FRA":
			has_fra = true
	if ger_name != "German Reich" or not has_ita or has_fra:
		_fail("case merge keyed upsert/remove failed ger=%s ita=%s fra=%s" % [ger_name, str(has_ita), str(has_fra)])
		return
	var replaced: Variant = ModMerge.merge(base, {"_replace": {"ok": true}})
	if typeof(replaced) != TYPE_DICTIONARY or not bool((replaced as Dictionary).get("ok", false)):
		_fail("case merge _replace")
		return
	var patched: Variant = ModMerge.merge(base, {
		"tags": {"_patch": [{"tag": "GER", "name": "German Reich"}, {"name": "Nameless"}]},
	})
	if typeof(patched) != TYPE_DICTIONARY:
		_fail("case merge _patch root")
		return
	var ptags: Variant = (patched as Dictionary).get("tags", [])
	if typeof(ptags) != TYPE_ARRAY or (ptags as Array).size() != 2:
		_fail("case merge _patch without _merge_by must keyed-upsert and ignore no-key items; size=%s" % str(ptags))
		return
	var pger := ""
	var pnameless := false
	for row in ptags as Array:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		if str(rec.get("tag", "")) == "GER":
			pger = str(rec.get("name", ""))
		if str(rec.get("name", "")) == "Nameless":
			pnameless = true
	if pger != "German Reich" or pnameless:
		_fail("case merge _patch ger=%s nameless=%s" % [pger, str(pnameless)])
		return
	_pass("case merge deep-merge / keyed append / remove / replace / _patch upsert")


func _skipped_reason(mod_id: String) -> String:
	var skipped: Dictionary = ModManager.skipped_mods()
	return str(skipped.get(mod_id, ""))


func _assert_identity(path: String, label: String) -> bool:
	var via_loader: Variant = JsonDataLoader.load_variant(path, false)
	var via_raw: Variant = _raw_parse(path)
	if _stringify(via_loader) != _stringify(via_raw):
		_fail("%s overlay applied; %s must stay base" % [label, path])
		return false
	return true


func _case_blocked_data_dir() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"bad_data_dir",
		"Bad Data Dir",
		"scenarios/world_accurate.json",
		{"use_province_data_dir": "provinces_world_full"},
	)
	_write_load_order([{"id": "bad_data_dir", "enabled": true}])
	_reset()
	if not _assert_identity("res://data/scenarios/world_accurate.json", "use_province_data_dir"):
		return
	var reason := _skipped_reason("bad_data_dir")
	if not reason.contains("use_province_data_dir"):
		_fail("use_province_data_dir skip reason missing: '%s'" % reason)
		return
	_pass("blocked use_province_data_dir")


func _case_blocked_layers() -> void:
	_wipe_mods()
	var layers := PackedStringArray([
		"province_adjacency.json",
		"province_states.json",
		"strategic_regions.json",
		"province_economy_layer.json",
		"hierarchy_scaffold.json",
	])
	var ok := true
	for fname in layers:
		_reset()
		var mid := "bad_layer_%s" % fname.get_basename()
		_write_mod(
			mid,
			"Bad Layer",
			"provinces_world_accurate/%s" % fname,
			{"1": {"hack": true}},
		)
		_write_load_order([{"id": mid, "enabled": true}])
		_reset()
		var path := "res://data/provinces_world_accurate/%s" % fname
		if FileAccess.file_exists(path) and not _assert_identity(path, fname):
			ok = false
			continue
		var reason := _skipped_reason(mid)
		if not reason.contains(fname) or not reason.contains("province IDs are not moddable"):
			_fail("blocked layer %s skip reason missing: '%s'" % [fname, reason])
			ok = false
	if ok:
		_pass("blocked province layers adjacency/states/regions/economy/hierarchy_scaffold")


func _case_duplicate_mod_id() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"dup_folder_a",
		"Dup A",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 77}},
		{"id": "dup_id"},
	)
	_write_mod(
		"dup_folder_b",
		"Dup B",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 88}},
		{"id": "dup_id"},
	)
	_write_load_order([{"id": "dup_id", "enabled": true}])
	_reset()
	if not _assert_identity(RULES_PATH, "duplicate mod id"):
		return
	var reason := _skipped_reason("dup_id")
	if not reason.contains("duplicate mod id"):
		_fail("duplicate mod id skip reason missing: '%s'" % reason)
		return
	if ModManager.enabled_mod_ids().size() != 0:
		_fail("duplicate mod id still enabled %s" % str(ModManager.enabled_mod_ids()))
		return
	_pass("duplicate mod id rejected")


func _case_duplicate_load_order() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"once",
		"Once",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 77}},
	)
	_write_load_order([
		{"id": "once", "enabled": true},
		{"id": "once", "enabled": true},
	])
	_reset()
	if not _assert_identity(RULES_PATH, "duplicate load-order"):
		return
	var reason := _skipped_reason("once")
	if not reason.contains("duplicate load-order"):
		_fail("duplicate load-order skip reason missing: '%s'" % reason)
		return
	_pass("duplicate load-order entry rejected")


func _case_symlink_jail() -> void:
	_wipe_mods()
	_reset()
	var outside := "/tmp/eoa-mod-jail-outside"
	DirAccess.make_dir_recursive_absolute(outside.path_join("evil_mod/data/production"))
	var man := FileAccess.open(outside.path_join("evil_mod/mod.json"), FileAccess.WRITE)
	if man == null:
		_fail("symlink jail could not write outside mod.json")
		return
	man.store_string(JSON.stringify({"id": "evil_link", "name": "Evil", "version": "1.0.0"}, "\t"))
	man.close()
	var overlay := FileAccess.open(outside.path_join("evil_mod/data/production/production_line_rules.json"), FileAccess.WRITE)
	if overlay == null:
		_fail("symlink jail could not write outside overlay")
		return
	overlay.store_string(JSON.stringify({"tooling": {"max_efficiency": 13}}, "\t"))
	overlay.close()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://mods"))
	var dest := ProjectSettings.globalize_path("user://mods/evil_link")
	OS.execute("rm", PackedStringArray(["-rf", dest]), [], true)
	var code := OS.execute("ln", PackedStringArray(["-s", outside.path_join("evil_mod"), dest]), [], true)
	if code != 0:
		_fail("symlink jail ln -s failed code=%d" % code)
		return
	_write_load_order([{"id": "evil_link", "enabled": true}])
	_reset()
	if not _assert_identity(RULES_PATH, "symlink jail"):
		return
	var skipped: Dictionary = ModManager.skipped_mods()
	var notices := ModManager.notices()
	var found := false
	for k in skipped.keys():
		if str(skipped[k]).contains("symlink") and str(skipped[k]).contains("outside"):
			found = true
	if not found:
		for n in notices:
			if str(n).contains("symlink") and str(n).contains("outside"):
				found = true
	if not found:
		_fail("symlink jail skip missing skipped=%s notices=%s" % [str(skipped), str(notices)])
		return
	_pass("symlink pointing outside user://mods refused")


func _finish(t0: int) -> void:
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessModsLoader1Test: seconds=%.3f" % sec)
	print("HeadlessModsLoader1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessModsLoader1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)
