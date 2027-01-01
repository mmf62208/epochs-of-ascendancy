extends SceneTree

## MODS-LOADER-1. Isolated XDG user:// so real player mods cannot leak in.
## (a) no mods = identical data vs a raw parse
## (b) one enabled test mod overrides a value
## (c) two mods in order: top of the list wins
## (d) a disabled mod does not apply
## Fix R1: blocked use_province_data_dir + province layers; duplicate ids;
## duplicate load-order; symlink jail; _patch keyed upsert (no-key items ignored).
## Fix R2: DirAccess jail (no realpath); extra province layers; _patch warnings;
## root _replace on scenarios blocked; invalid JSON skips the whole mod.
## Fix R3: data-folder jail; load_order enabled type-check; broken vs outside
## symlink; skip a mod folder that is a symlink to another mod.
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
	_case_c_top_wins()
	_case_d_disabled()
	_case_merge_ops()
	_case_blocked_data_dir()
	_case_blocked_layers()
	_case_duplicate_mod_id()
	_case_duplicate_load_order()
	_case_symlink_jail()
	_case_symlink_diraccess_unit()
	_case_patch_warnings()
	_case_ambiguous_patch()
	_case_root_replace_scenario()
	_case_invalid_json_skips_mod()
	_case_data_dir_symlink_outside()
	_case_enabled_not_bool()
	_case_broken_symlink()
	_case_symlinked_mod_folder()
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


func _case_c_top_wins() -> void:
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
	if got != 77:
		_fail("case c top-wins expected 77 got %d" % got)
		return
	var touches := _touched(RULES_PATH)
	if touches.size() != 2 or touches[0] != "mod_first" or touches[1] != "mod_second":
		_fail("case c provenance %s" % str(touches))
		return
	_pass("case c two mods top-of-list wins 77")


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
		_fail("case merge deep-merge scalar overlay-wins")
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
	var patch_warns := ModMerge.patch_warnings()
	var saw_keyless := false
	for w in patch_warns:
		if str(w).contains("keyless"):
			saw_keyless = true
	if not saw_keyless:
		_fail("case merge _patch keyless warning missing: %s" % str(patch_warns))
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
		"province_terrain_layer.json",
		"province_city_layer.json",
		"province_resources_layer.json",
		"super_regions.json",
		"project_sites.json",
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
		_pass("blocked province layers including terrain/city/resources/super_regions/project_sites")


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
	# MODS-UI-2: a duplicate load-order row is skipped with a warning, and the
	# first entry is kept, so the mod stays enabled and its overlay applies.
	var loaded: Variant = JsonDataLoader.load_variant(RULES_PATH, false)
	var got := -1
	if typeof(loaded) == TYPE_DICTIONARY and typeof((loaded as Dictionary).get("tooling")) == TYPE_DICTIONARY:
		got = int(((loaded as Dictionary)["tooling"] as Dictionary).get("max_efficiency", -1))
	if got != 77:
		_fail("duplicate load-order: first entry should stay applied (max_efficiency=77), got %d" % got)
		return
	if ModManager.enabled_mod_ids().find("once") < 0 or ModManager.skipped_mods().has("once"):
		_fail("duplicate load-order row disabled the mod: enabled=%s skipped=%s" % [str(ModManager.enabled_mod_ids()), str(ModManager.skipped_mods())])
		return
	var warned := false
	for issue in ModManager.load_order_issues():
		if typeof(issue) == TYPE_DICTIONARY and str((issue as Dictionary).get("reason", "")).contains("duplicate load-order"):
			warned = true
	if not warned:
		_fail("duplicate load-order warning missing: %s" % str(ModManager.load_order_issues()))
		return
	_pass("duplicate load-order row skipped with a warning; first entry kept")


func _case_symlink_jail() -> void:
	_wipe_mods()
	_reset()
	var outside := OS.get_cache_dir().path_join("eoa-mod-jail-outside")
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
	if DirAccess.dir_exists_absolute(dest) or FileAccess.file_exists(dest):
		DirAccess.remove_absolute(dest)
	var mods_dir := DirAccess.open("user://mods")
	if mods_dir == null:
		_fail("symlink jail could not open user://mods")
		return
	var link_err := mods_dir.create_link(outside.path_join("evil_mod"), "evil_link")
	if link_err != OK:
		_fail("symlink jail DirAccess.create_link failed err=%s" % str(link_err))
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


func _case_symlink_diraccess_unit() -> void:
	_wipe_mods()
	_reset()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://mods"))
	var jail := ProjectSettings.globalize_path("user://mods")
	var inside := jail.path_join("ok.txt")
	var inside_file := FileAccess.open(inside, FileAccess.WRITE)
	if inside_file == null:
		_fail("DirAccess jail unit: could not write inside file")
		return
	inside_file.store_string("ok")
	inside_file.close()
	if not ModManager.path_inside_user_mods("user://mods/ok.txt"):
		_fail("DirAccess jail unit: inside file refused")
		return
	var outside := OS.get_cache_dir().path_join("eoa-mod-jail-outside-r2")
	DirAccess.make_dir_recursive_absolute(outside)
	var secret := outside.path_join("secret.json")
	var secret_file := FileAccess.open(secret, FileAccess.WRITE)
	if secret_file == null:
		_fail("DirAccess jail unit: could not write outside file")
		return
	secret_file.store_string("{}")
	secret_file.close()
	var dir := DirAccess.open("user://mods")
	if dir == null:
		_fail("DirAccess jail unit: could not open user://mods")
		return
	var err := dir.create_link(secret, "evil.json")
	if err != OK:
		_fail("DirAccess jail unit: create_link failed err=%s" % str(err))
		return
	if not dir.is_link("evil.json"):
		_fail("DirAccess jail unit: is_link false after create_link")
		return
	var target := str(dir.read_link("evil.json"))
	if target.is_empty():
		_fail("DirAccess jail unit: read_link empty")
		return
	if ModManager.path_inside_user_mods("user://mods/evil.json"):
		_fail("DirAccess jail unit: outside link treated as inside (target=%s)" % target)
		return
	var err2 := dir.create_link(inside, "alias.txt")
	if err2 != OK:
		_fail("DirAccess jail unit: inside alias create_link failed err=%s" % str(err2))
		return
	if not ModManager.path_inside_user_mods("user://mods/alias.txt"):
		_fail("DirAccess jail unit: inside alias refused")
		return
	_pass("DirAccess jail unit: is_link/read_link, outside refused, inside alias allowed")


func _case_patch_warnings() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"warn_patch",
		"Warn Patch",
		"nations/nation_tags1.json",
		{"tags": {"_patch": [{"name": "Nameless"}]}},
	)
	_write_load_order([{"id": "warn_patch", "enabled": true}])
	_reset()
	if not _assert_identity(NATIONS_PATH, "keyless _patch"):
		return
	var notices := ModManager.notices()
	var saw_mod := false
	var saw_file := false
	var saw_keyless := false
	for n in notices:
		var s := str(n)
		if s.contains("warn_patch"):
			saw_mod = true
		if s.contains("nation_tags1.json"):
			saw_file = true
		if s.contains("keyless"):
			saw_keyless = true
	if not saw_mod or not saw_file or not saw_keyless:
		_fail("keyless _patch warning/skip missing notices=%s" % str(notices))
		return
	_pass("keyless _patch logs warning with mod and file")


func _case_ambiguous_patch() -> void:
	ModMerge.clear_patch_warnings()
	var base := {
		"tags": [
			{"tag": "FRA", "id": 10, "name": "France"},
			{"tag": "GER", "id": 1, "name": "Germany"},
		],
	}
	var merged: Variant = ModMerge.merge(base, {
		"tags": {"_patch": [{"tag": "FRA", "id": 1, "name": "Nope"}]},
	})
	if typeof(merged) != TYPE_DICTIONARY:
		_fail("ambiguous _patch root not dict")
		return
	var tags: Variant = (merged as Dictionary).get("tags", [])
	if typeof(tags) != TYPE_ARRAY or (tags as Array).size() != 2:
		_fail("ambiguous _patch changed size %s" % str(tags))
		return
	var fra := ""
	var ger := ""
	for row in tags as Array:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		if str(rec.get("tag", "")) == "FRA":
			fra = str(rec.get("name", ""))
		elif str(rec.get("tag", "")) == "GER":
			ger = str(rec.get("name", ""))
	if fra != "France" or ger != "Germany":
		_fail("ambiguous _patch edited the wrong row fra=%s ger=%s" % [fra, ger])
		return
	var warns := ModMerge.patch_warnings()
	var saw := false
	for w in warns:
		if str(w).contains("ambiguous"):
			saw = true
	if not saw:
		_fail("ambiguous _patch warning missing: %s" % str(warns))
		return
	_pass("ambiguous _patch matching different rows is dropped")


func _case_root_replace_scenario() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"root_replace",
		"Root Replace",
		"scenarios/world_accurate.json",
		{"_replace": {"name": "hacked"}},
	)
	_write_load_order([{"id": "root_replace", "enabled": true}])
	_reset()
	if not _assert_identity("res://data/scenarios/world_accurate.json", "root _replace"):
		return
	var reason := _skipped_reason("root_replace")
	if not reason.contains("_replace"):
		_fail("root _replace skip reason missing: '%s'" % reason)
		return
	_pass("blocked root _replace on scenario file")


func _case_invalid_json_skips_mod() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"bad_json",
		"Bad JSON",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 13}},
	)
	var parent := "user://mods/bad_json/data/unit_templates"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(parent))
	var raw := FileAccess.open(parent.path_join("ger_armor_1936.json"), FileAccess.WRITE)
	if raw == null:
		_fail("invalid JSON could not write overlay")
		return
	raw.store_string("{ this is not json")
	raw.close()
	_write_load_order([{"id": "bad_json", "enabled": true}])
	_reset()
	if not _assert_identity(RULES_PATH, "invalid JSON"):
		return
	if not _assert_identity(TEMPLATE_PATH, "invalid JSON template"):
		return
	var reason := _skipped_reason("bad_json")
	if not reason.contains("invalid JSON"):
		_fail("invalid JSON skip reason missing: '%s'" % reason)
		return
	_pass("invalid JSON skips whole mod")


func _case_data_dir_symlink_outside() -> void:
	_wipe_mods()
	_reset()
	var outside := OS.get_cache_dir().path_join("eoa-mod-data-root-outside")
	DirAccess.make_dir_recursive_absolute(outside.path_join("production"))
	var overlay := FileAccess.open(outside.path_join("production/production_line_rules.json"), FileAccess.WRITE)
	if overlay == null:
		_fail("data-root jail could not write outside overlay")
		return
	overlay.store_string(JSON.stringify({"tooling": {"max_efficiency": 13}}, "\t"))
	overlay.close()
	_write_json("user://mods/data_out/mod.json", {
		"id": "data_out",
		"name": "Data Out",
		"version": "1.0.0",
	})
	var mod_dir := DirAccess.open("user://mods/data_out")
	if mod_dir == null:
		_fail("data-root jail could not open mod folder")
		return
	var link_err := mod_dir.create_link(outside, "data")
	if link_err != OK:
		_fail("data-root jail create_link failed err=%s" % str(link_err))
		return
	_write_load_order([{"id": "data_out", "enabled": true}])
	_reset()
	if not _assert_identity(RULES_PATH, "data-root symlink"):
		return
	var reason := _skipped_reason("data_out")
	if not reason.contains("symlink") or not reason.contains("outside"):
		_fail("data-root symlink skip reason missing: '%s'" % reason)
		return
	_pass("mod data folder symlink pointing outside user://mods refused")


func _case_enabled_not_bool() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"str_enabled",
		"String Enabled",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 13}},
	)
	_write_mod(
		"bool_enabled",
		"Bool Enabled",
		"nations/nation_tags1.json",
		{"tags": {"_patch": [{"tag": "GER", "name": "Patched GER"}]}},
	)
	_write_load_order([
		{"id": "str_enabled", "enabled": "yes"},
		{"id": "bool_enabled", "enabled": true},
	])
	_reset()
	if not _assert_identity(RULES_PATH, "enabled string"):
		return
	var reason := _skipped_reason("str_enabled")
	if not reason.contains("enabled") or not reason.contains("boolean"):
		_fail("enabled type skip reason missing: '%s'" % reason)
		return
	if _stringify(_load_dict(NATIONS_PATH)) == _stringify(_raw_parse(NATIONS_PATH)):
		_fail("boolean-enabled sibling did not apply after skipping string enabled")
		return
	var ids := ModManager.enabled_mod_ids()
	if ids.size() != 1 or str(ids[0]) != "bool_enabled":
		_fail("enabled type-check enabled_mod_ids=%s" % str(ids))
		return
	_pass("load_order enabled string skipped; boolean sibling still loads")


func _case_broken_symlink() -> void:
	_wipe_mods()
	_reset()
	_write_json("user://mods/broken_data/mod.json", {
		"id": "broken_data",
		"name": "Broken Data",
		"version": "1.0.0",
	})
	var mod_dir := DirAccess.open("user://mods/broken_data")
	if mod_dir == null:
		_fail("broken symlink could not open mod folder")
		return
	var missing := OS.get_cache_dir().path_join("eoa-mod-broken-missing-target")
	if DirAccess.dir_exists_absolute(missing):
		OS.execute("rm", PackedStringArray(["-rf", missing]), [], true)
	var link_err := mod_dir.create_link(missing, "data")
	if link_err != OK:
		_fail("broken symlink create_link failed err=%s" % str(link_err))
		return
	_write_load_order([{"id": "broken_data", "enabled": true}])
	_reset()
	if not _assert_identity(RULES_PATH, "broken symlink"):
		return
	var reason := _skipped_reason("broken_data")
	if not reason.contains("broken"):
		_fail("broken symlink reported as '%s' (want broken, not outside)" % reason)
		return
	if reason.contains("outside"):
		_fail("broken symlink still reported as outside: '%s'" % reason)
		return
	_pass("broken symlink reported as broken")


func _case_symlinked_mod_folder() -> void:
	_wipe_mods()
	_reset()
	_write_mod(
		"real_mod",
		"Real Mod",
		"production/production_line_rules.json",
		{"tooling": {"max_efficiency": 77}},
	)
	var mods_dir := DirAccess.open("user://mods")
	if mods_dir == null:
		_fail("symlinked mod folder could not open user://mods")
		return
	var real_abs := ProjectSettings.globalize_path("user://mods/real_mod")
	var link_err := mods_dir.create_link(real_abs, "alias_mod")
	if link_err != OK:
		_fail("symlinked mod folder create_link failed err=%s" % str(link_err))
		return
	_write_load_order([
		{"id": "real_mod", "enabled": true},
		{"id": "alias_mod", "enabled": true},
	])
	_reset()
	var via: Variant = _load_dict(RULES_PATH)
	var tooling: Variant = via.get("tooling", {})
	var max_eff := 0
	if typeof(tooling) == TYPE_DICTIONARY:
		max_eff = int((tooling as Dictionary).get("max_efficiency", 0))
	if max_eff != 77:
		_fail("symlinked mod folder: real mod did not apply max_efficiency=%s" % str(max_eff))
		return
	var alias_reason := _skipped_reason("alias_mod")
	if not alias_reason.contains("symlinked mod folder"):
		_fail("symlinked mod folder skip missing: skipped=%s" % str(ModManager.skipped_mods()))
		return
	var dup := _skipped_reason("real_mod")
	if dup.contains("duplicate"):
		_fail("symlinked mod folder treated as duplicate id: '%s'" % dup)
		return
	_pass("mod folder symlink to another mod skipped as symlinked mod folder")


func _finish(t0: int) -> void:
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessModsLoader1Test: seconds=%.3f" % sec)
	print("HeadlessModsLoader1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessModsLoader1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)
