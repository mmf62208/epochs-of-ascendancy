extends SceneTree

## MODS-PRIORITY-1a. Top-of-list wins, field-level merge, conflict map,
## player overrides, save recording, never-crash fuzz.
##
##   TMPDIR=/workspace/tmp-eoa \
##   XDG_DATA_HOME=$TMPDIR/xdg-data XDG_CONFIG_HOME=$TMPDIR/xdg-config \
##   XDG_CACHE_HOME=$TMPDIR/xdg-cache \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessModsPriority1Test.gd

const RULES_PATH := "res://data/production/production_line_rules.json"
const COMBAT_PATH := "res://data/combat/combat_rules.json"
const NATIONS_PATH := "res://data/nations/nation_tags1.json"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessModsPriority1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessModsPriority1Test: ", msg)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	_case_top_wins()
	_case_field_merge()
	_case_same_field_conflict()
	_case_override_survives_reorder_restart()
	_case_chosen_removed_falls_back()
	_case_save_round_trip()
	_case_no_mods_save_omits_key()
	_case_nested_patch_choice()
	_case_malformed_mod_ids()
	_case_malformed_mixed_junk()
	_case_canonical_choice_compare()
	_case_conflicts_sorted()
	_case_stale_choice_prune()
	_case_malformed_mods_payload()
	_case_combat_rules_same_field()
	_case_combat_rules_field_merge()
	_case_combat_rules_schema_fallback()
	_case_fuzz_twenty()
	_finish(t0)


func _reset() -> void:
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()


func _wipe_mods() -> void:
	var abs_mods := ProjectSettings.globalize_path("user://mods")
	if not abs_mods.is_empty():
		OS.execute("rm", PackedStringArray(["-rf", abs_mods]), [], true)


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


func _write_load_order(rows: Array, choices: Dictionary = {}) -> void:
	var doc := {"mods": rows}
	if not choices.is_empty():
		doc["conflict_choices"] = choices
	_write_json("user://mods/load_order.json", doc)


func _load_dict(path: String) -> Dictionary:
	return JsonDataLoader.load_dict(path, false)


func _max_eff(loaded: Dictionary) -> int:
	var tooling: Variant = loaded.get("tooling", {})
	if typeof(tooling) == TYPE_DICTIONARY:
		return int((tooling as Dictionary).get("max_efficiency", 0))
	return 0


func _tooling_float(loaded: Dictionary, field: String) -> float:
	var tooling: Variant = loaded.get("tooling", {})
	if typeof(tooling) == TYPE_DICTIONARY:
		return float((tooling as Dictionary).get(field, 0.0))
	return 0.0


func _combat_float(loaded: Dictionary, field: String) -> float:
	return float(loaded.get(field, 0.0))


func _conflict_for_field(needle: String) -> Dictionary:
	for row in ModManager.get_conflicts():
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		var key := str(rec.get("key", ""))
		var label := str(rec.get("label", ""))
		if key.contains(needle) or label.contains(needle):
			return rec
	return {}


func _case_top_wins() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {"tooling": {"max_efficiency": 88}})
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var got := _max_eff(_load_dict(RULES_PATH))
	if got != 77:
		_fail("top-wins expected 77 got %d" % got)
		return
	var ids := ModManager.enabled_mod_ids()
	if ids.size() != 2 or ids[0] != "mod_first" or ids[1] != "mod_second":
		_fail("top-wins enabled order %s" % str(ids))
		return
	_pass("priority flip: top of list wins (77 over 88)")


func _case_field_merge() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_eff", "Eff", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_gain", "Gain", "production/production_line_rules.json", {"tooling": {"gain_per_unit": 0.91}})
	_write_load_order([
		{"id": "mod_eff", "enabled": true},
		{"id": "mod_gain", "enabled": true},
	])
	_reset()
	var loaded := _load_dict(RULES_PATH)
	var eff := _max_eff(loaded)
	var gain := _tooling_float(loaded, "gain_per_unit")
	if eff != 77:
		_fail("field-merge max_efficiency expected 77 got %d" % eff)
		return
	if abs(gain - 0.91) > 0.0001:
		_fail("field-merge gain_per_unit expected 0.91 got %s" % str(gain))
		return
	if not ModManager.get_conflicts().is_empty():
		_fail("field-merge should not report a same-field conflict: %s" % str(ModManager.get_conflicts()))
		return
	_pass("field-level merge: both distinct fields apply")


func _case_same_field_conflict() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {"tooling": {"max_efficiency": 88}})
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var _loaded := _load_dict(RULES_PATH)
	var row := _conflict_for_field("max_efficiency")
	if row.is_empty():
		_fail("same-field conflict not reported")
		return
	if str(row.get("winner", "")) != "mod_first":
		_fail("same-field winner expected mod_first got %s" % str(row.get("winner", "")))
		return
	var mods: PackedStringArray = row.get("mods", PackedStringArray())
	if mods.size() != 2 or mods[0] != "mod_first" or mods[1] != "mod_second":
		_fail("same-field mods order %s" % str(mods))
		return
	var values: Dictionary = row.get("values", {})
	if not values.has("mod_first") or not values.has("mod_second"):
		_fail("same-field missing value summaries %s" % str(values))
		return
	if str(row.get("label", "")).is_empty() or str(row.get("key", "")).is_empty():
		_fail("same-field missing key/label")
		return
	_pass("same-field conflict reported with top-of-list winner")


func _case_override_survives_reorder_restart() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {"tooling": {"max_efficiency": 88}})
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var _loaded := _load_dict(RULES_PATH)
	var row := _conflict_for_field("max_efficiency")
	var ck := str(row.get("key", ""))
	if ck.is_empty():
		_fail("override: no conflict key")
		return
	ModManager.set_conflict_choice(ck, "mod_second")
	JsonDataLoader.reset_fast_path()
	if _max_eff(_load_dict(RULES_PATH)) != 88:
		_fail("override not honored before restart")
		return
	# Restart: new scan from disk, same profile.
	_reset()
	if _max_eff(_load_dict(RULES_PATH)) != 88:
		_fail("override did not survive restart")
		return
	var after_restart := _conflict_for_field("max_efficiency")
	if str(after_restart.get("winner", "")) != "mod_second":
		_fail("override winner after restart %s" % str(after_restart.get("winner", "")))
		return
	# Reorder the list; choice must still pick mod_second.
	_write_load_order([
		{"id": "mod_second", "enabled": true},
		{"id": "mod_first", "enabled": true},
	], {ck: "mod_second"})
	_reset()
	if _max_eff(_load_dict(RULES_PATH)) != 88:
		_fail("override did not survive reorder")
		return
	_pass("override honored and survives reorder + restart")


func _case_chosen_removed_falls_back() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {"tooling": {"max_efficiency": 88}})
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var _loaded := _load_dict(RULES_PATH)
	var ck := str(_conflict_for_field("max_efficiency").get("key", ""))
	ModManager.set_conflict_choice(ck, "mod_second")
	JsonDataLoader.reset_fast_path()
	if _max_eff(_load_dict(RULES_PATH)) != 88:
		_fail("chosen-removed setup override failed")
		return
	var gone := ProjectSettings.globalize_path("user://mods/mod_second")
	OS.execute("rm", PackedStringArray(["-rf", gone]), [], true)
	_reset()
	var got := _max_eff(_load_dict(RULES_PATH))
	if got != 77:
		_fail("chosen-removed expected fallback 77 got %d" % got)
		return
	var notices := ModManager.notices()
	var saw_fallback := false
	for n in notices:
		if str(n).contains("gone or disabled") or str(n).contains("falling back") or str(n).contains("pruned stale"):
			saw_fallback = true
	if not saw_fallback:
		_fail("chosen-removed did not log fallback")
		return
	_pass("chosen mod removed falls back to top-of-list")


func _case_save_round_trip() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {"tooling": {"max_efficiency": 88}})
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var _loaded := _load_dict(RULES_PATH)
	var ck := str(_conflict_for_field("max_efficiency").get("key", ""))
	ModManager.set_conflict_choice(ck, "mod_second")
	var payload := ModManager.get_save_payload()
	var list: Array = payload.get("mods", [])
	if list.size() != 2:
		_fail("save payload mods size %s" % str(list))
		return
	if str((list[0] as Dictionary).get("id", "")) != "mod_first":
		_fail("save payload order %s" % str(list))
		return
	if not str((list[0] as Dictionary).get("version", "")).begins_with("1."):
		_fail("save payload missing version")
		return
	var choices: Dictionary = payload.get("conflict_choices", {})
	if str(choices.get(ck, "")) != "mod_second":
		_fail("save payload missing conflict choice")
		return
	if not ModManager.compare_save_mods(payload).is_empty():
		_fail("matching payload warned")
		return
	if not ModManager.compare_save_mods(null).is_empty():
		_fail("old save (null mods) warned")
		return
	if not ModManager.save_mismatch_warning().is_empty():
		_fail("old save left a stored warning")
		return
	var changed := {
		"mods": [{"id": "someone_else", "version": "9.9.9"}],
		"conflict_choices": {},
	}
	var warn := ModManager.compare_save_mods(changed)
	if warn.is_empty():
		_fail("mod-list-changed save did not warn")
		return
	if ModManager.save_mismatch_warning() != warn:
		_fail("stored mismatch warning mismatch")
		return
	var tree_root: Window = Engine.get_main_loop().root
	var sl: Node = tree_root.get_node_or_null("/root/SaveLoadManager")
	if sl == null:
		_fail("SaveLoadManager autoload missing")
		return
	if not sl.has_signal("mods_setup_mismatch"):
		_fail("SaveLoadManager missing mods_setup_mismatch signal")
		return
	if sl.has_method("_gather_save_data"):
		var gathered: Variant = sl.call("_gather_save_data")
		if typeof(gathered) != TYPE_DICTIONARY or not (gathered as Dictionary).has("mods"):
			_fail("gathered save missing mods key")
			return
		var gm: Variant = (gathered as Dictionary).get("mods", {})
		if typeof(gm) != TYPE_DICTIONARY:
			_fail("gathered mods payload not dict")
			return
		var gm_list: Variant = (gm as Dictionary).get("mods", [])
		if typeof(gm_list) != TYPE_ARRAY or (gm_list as Array).is_empty():
			_fail("gathered save mods list empty")
			return
		var first_row: Variant = (gm_list as Array)[0]
		if typeof(first_row) != TYPE_DICTIONARY or str((first_row as Dictionary).get("id", "")) != "mod_first":
			_fail("gathered save mods order %s" % str(gm))
			return
	_pass("conflict-choice save/load round-trip, changed warning, old-save no warning")


func _case_no_mods_save_omits_key() -> void:
	_wipe_mods()
	_reset()
	var tree_root: Window = Engine.get_main_loop().root
	var sl: Node = tree_root.get_node_or_null("/root/SaveLoadManager")
	if sl == null or not sl.has_method("_gather_save_data"):
		_fail("no-mods save: SaveLoadManager missing")
		return
	var gathered_v: Variant = sl.call("_gather_save_data")
	if typeof(gathered_v) != TYPE_DICTIONARY:
		_fail("no-mods save: gather not dict")
		return
	var gathered: Dictionary = gathered_v
	if gathered.has("mods"):
		_fail("no-mods save should omit mods key, got %s" % str(gathered.get("mods")))
		return
	var without: Dictionary = gathered.duplicate(true)
	without.erase("mods")
	var hash_scr: Script = load("res://scripts/core/SaveStateHash.gd") as Script
	if hash_scr == null or not hash_scr.has_method("state_hash"):
		_fail("no-mods save: SaveStateHash missing")
		return
	var h_live: String = str(hash_scr.call("state_hash", gathered))
	var h_without: String = str(hash_scr.call("state_hash", without))
	if h_live != h_without:
		_fail("no-mods save hash %s != hash without the feature %s" % [h_live, h_without])
		return
	var with_empty: Dictionary = gathered.duplicate(true)
	with_empty["mods"] = {"mods": [], "conflict_choices": {}}
	var h_empty_key: String = str(hash_scr.call("state_hash", with_empty))
	if h_empty_key == h_live:
		_fail("empty mods payload must not hash the same as omitting the key")
		return
	var section_keys: Array = gathered.keys()
	if section_keys.has("mods"):
		_fail("no-mods save sections still include mods")
		return
	print("HeadlessModsPriority1Test: no-mods save hash=%s (equals hash without feature; empty mods key would be %s; sections=%d)" % [h_live, h_empty_key, section_keys.size()])
	# Leftover choices with zero ENABLED mods must still omit the key (M4).
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_write_load_order(
		[{"id": "mod_first", "enabled": false}],
		{"res://data/production/production_line_rules.json||tooling.max_efficiency": "mod_first"}
	)
	_reset()
	var leftover_v: Variant = sl.call("_gather_save_data")
	if typeof(leftover_v) != TYPE_DICTIONARY or (leftover_v as Dictionary).has("mods"):
		_fail("no-enabled-mods save should omit mods key even with leftover choices, got %s" % str((leftover_v as Dictionary).get("mods") if typeof(leftover_v) == TYPE_DICTIONARY else leftover_v))
		return
	_pass("no-mods save omits mods key; hash equals hash without the feature")


func _tag_record(loaded: Dictionary, tag: String) -> Dictionary:
	var tags: Variant = loaded.get("tags", [])
	if typeof(tags) != TYPE_ARRAY:
		return {}
	for row in tags as Array:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		if str(rec.get("tag", "")) == tag:
			return rec
	return {}


func _tag_stats(loaded: Dictionary, tag: String, field: String) -> Variant:
	var rec := _tag_record(loaded, tag)
	var stats: Variant = rec.get("stats", {})
	if typeof(stats) != TYPE_DICTIONARY:
		return null
	return (stats as Dictionary).get(field, null)


func _escape_canary_paths() -> PackedStringArray:
	var userdata := ProjectSettings.globalize_path("user://").replace("\\", "/").rstrip("/")
	var out := PackedStringArray()
	out.append(userdata.path_join("pwned"))
	out.append(userdata.path_join("eoa-r2-mod-id-escape-canary"))
	var parent := userdata.get_base_dir()
	if not parent.is_empty():
		out.append(parent.path_join("eoa-r2-mod-id-escape-canary"))
		out.append(parent.path_join("pwned"))
	return out


func _any_escape_touched() -> String:
	for p in _escape_canary_paths():
		if FileAccess.file_exists(p) or DirAccess.dir_exists_absolute(p):
			return p
	return ""


func _assert_nested_choice(before: Dictionary, loaded: Dictionary, ck: String) -> String:
	var alpha_v: Variant = _tag_stats(loaded, "UKR", "alpha")
	var beta_v: Variant = _tag_stats(loaded, "UKR", "beta")
	if typeof(alpha_v) != TYPE_INT and typeof(alpha_v) != TYPE_FLOAT:
		return "alpha expected 20 got %s" % str(alpha_v)
	if abs(float(alpha_v) - 20.0) > 0.0001:
		return "alpha expected 20 got %s" % str(alpha_v)
	if typeof(beta_v) != TYPE_INT and typeof(beta_v) != TYPE_FLOAT:
		return "beta sibling expected 30 got %s" % str(beta_v)
	if abs(float(beta_v) - 30.0) > 0.0001:
		return "beta sibling expected 30 got %s" % str(beta_v)
	var rec_after := _tag_record(loaded, "UKR")
	var rec_before := _tag_record(before, "UKR")
	if rec_after.get("name", "") != rec_before.get("name", "") or str(rec_after.get("name", "")) != "Ukraine":
		return "UKR name should stay Ukraine got %s" % str(rec_after.get("name", ""))
	if rec_after.get("color", "") != rec_before.get("color", ""):
		return "UKR color changed from %s to %s" % [str(rec_before.get("color", "")), str(rec_after.get("color", ""))]
	var row := _conflict_for_field("stats.alpha")
	if row.is_empty():
		return "nested leaf conflict not reported (key=%s conflicts=%s)" % [ck, str(ModManager.get_conflicts())]
	if str(row.get("winner", "")) != "nest_b":
		return "nested winner expected nest_b got %s" % str(row.get("winner", ""))
	return ""


func _case_nested_patch_choice() -> void:
	_wipe_mods()
	_reset()
	var overlay_a := {"tags": {"_patch": [{"tag": "UKR", "stats": {"alpha": 10}}]}}
	var overlay_b := {"tags": {"_patch": [{"tag": "UKR", "stats": {"alpha": 20}}]}}
	var overlay_c := {"tags": {"_patch": [{"tag": "UKR", "stats": {"beta": 30}}]}}
	var writes: Array = ModConflict.collect_writes(overlay_a)
	var saw_leaf := false
	for w in writes:
		if typeof(w) != TYPE_DICTIONARY:
			continue
		var wr: Dictionary = w
		if str(wr.get("record", "")) == "UKR" and str(wr.get("field", "")).ends_with("stats.alpha"):
			saw_leaf = true
	if not saw_leaf:
		_fail("collect_writes must emit UKR|…|stats.alpha leaf, got %s" % str(writes))
		return
	_write_mod("nest_a", "Nest A", "nations/nation_tags1.json", overlay_a)
	_write_mod("nest_b", "Nest B", "nations/nation_tags1.json", overlay_b)
	_write_mod("nest_c", "Nest C", "nations/nation_tags1.json", overlay_c)
	_write_load_order([
		{"id": "nest_a", "enabled": true},
		{"id": "nest_b", "enabled": true},
		{"id": "nest_c", "enabled": true},
	])
	_reset()
	var _loaded := _load_dict(NATIONS_PATH)
	var row := _conflict_for_field("stats.alpha")
	if row.is_empty():
		_fail("nested _patch: expected conflict on stats.alpha, conflicts=%s" % str(ModManager.get_conflicts()))
		return
	var ck := str(row.get("key", ""))
	if not ck.contains("UKR") or not ck.ends_with("stats.alpha"):
		_fail("nested conflict key should be file|UKR|…stats.alpha, got %s" % ck)
		return
	var before := _load_dict(NATIONS_PATH)
	ModManager.set_conflict_choice(ck, "nest_b")
	JsonDataLoader.reset_fast_path()
	var after := _load_dict(NATIONS_PATH)
	var err := _assert_nested_choice(before, after, ck)
	if not err.is_empty():
		_fail("nested _patch choose B: %s" % err)
		return
	_write_load_order([
		{"id": "nest_b", "enabled": true},
		{"id": "nest_a", "enabled": true},
		{"id": "nest_c", "enabled": true},
	], {ck: "nest_b"})
	_reset()
	var again := _load_dict(NATIONS_PATH)
	err = _assert_nested_choice(before, again, ck)
	if not err.is_empty():
		_fail("nested _patch after reorder: %s" % err)
		return
	_pass("nested keyed _patch: choose B leaf, C sibling kept, survives reorder")


func _case_malformed_mod_ids() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_ok", "Ok", "production/production_line_rules.json", {"tooling": {"max_efficiency": 71}})
	var bad_ids: Array = ["..", "../escape", "foo/bar", "foo\\bar", "/tmp/eoa-r2-mod-id-escape-canary", "", "ModUpper", "has space"]
	var rows: Array = [{"id": "mod_ok", "enabled": true}]
	for bid in bad_ids:
		rows.append({"id": bid, "enabled": true})
	rows.append({"id": 123, "enabled": true})
	rows.append({"id": null, "enabled": true})
	rows.append({"id": "mod_nonbool", "enabled": 1})
	rows.append({"id": "mod_strbool", "enabled": "true"})
	_write_json("user://mods/mod_nonbool/mod.json", {"id": "mod_nonbool", "name": "NB", "version": "1.0.0"})
	_write_json("user://mods/mod_strbool/mod.json", {"id": "mod_strbool", "name": "SB", "version": "1.0.0"})
	_write_load_order(rows, {
		"k1": "../escape",
		"k2": "mod_ok",
		123: "mod_ok",
	})
	_reset()
	ModManager.ensure_scanned()
	var enabled: PackedStringArray = ModManager.enabled_mod_ids()
	if enabled.size() != 1 or enabled[0] != "mod_ok":
		_fail("malformed ids: enabled should be only mod_ok, got %s" % str(enabled))
		return
	var touched := _any_escape_touched()
	if not touched.is_empty():
		_fail("malformed ids touched filesystem outside user://mods: %s" % touched)
		return
	var mods_abs := ProjectSettings.globalize_path("user://mods")
	if DirAccess.dir_exists_absolute(mods_abs.path_join("..").path_join("pwned")):
		_fail("malformed ids created pwned outside mods")
		return
	ModManager.set_mod_enabled("../escape", true)
	ModManager.set_mod_enabled("/tmp/eoa-r2-mod-id-escape-canary", true)
	ModManager.set_mod_enabled("..", true)
	touched = _any_escape_touched()
	if not touched.is_empty():
		_fail("set_mod_enabled invalid id touched %s" % touched)
		return
	enabled = ModManager.enabled_mod_ids()
	if enabled.size() != 1 or enabled[0] != "mod_ok":
		_fail("set_mod_enabled invalid id changed enabled set: %s" % str(enabled))
		return
	var listed: Array = ModManager.listed_mods()
	for row in listed:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		if not ModManager.is_valid_mod_id(rec.get("id", null)):
			_fail("listed_mods leaked invalid id %s" % str(rec.get("id")))
			return
		if rec.has("enabled") and typeof(rec.get("enabled")) != TYPE_BOOL:
			_fail("listed_mods coerced non-bool enabled for %s" % str(rec.get("id")))
			return
	_write_json("user://mods/bad_manifest/mod.json", {"id": "../escape", "name": "Bad", "version": "1.0.0"})
	_reset()
	ModManager.ensure_scanned()
	touched = _any_escape_touched()
	if not touched.is_empty():
		_fail("bad mod.json id touched %s" % touched)
		return
	if not ModManager.is_valid_mod_id("mod_ok"):
		_fail("is_valid_mod_id rejected a legal id")
		return
	if ModManager.is_valid_mod_id("..") or ModManager.is_valid_mod_id("../x") or ModManager.is_valid_mod_id("a/b") or ModManager.is_valid_mod_id("a\\b") or ModManager.is_valid_mod_id("/tmp/x") or ModManager.is_valid_mod_id("") or ModManager.is_valid_mod_id(1) or ModManager.is_valid_mod_id(null):
		_fail("is_valid_mod_id accepted a malformed value")
		return
	_pass("malformed load_order / manifest / choice ids skipped; no FS escape")


func _case_malformed_mixed_junk() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {
		"tooling": {"max_efficiency": 77, "gain_per_unit": 0.25},
	})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {
		"tooling": {"max_efficiency": 88, "gain_per_day_idle_on_design": 0.05},
	})
	# Play malformed_mixed_junk: 2 valid mods among 11 malformed rows.
	# Index 1 is a number so a whole-file schema reject used to disable every mod.
	var rows: Array = [
		{"id": "mod_first", "enabled": true},
		123,
		"junk",
		null,
		true,
		[],
		{"id": "../escape", "enabled": true},
		{"id": "has space", "enabled": true},
		{"id": "mod_nonbool", "enabled": 1},
		{"enabled": true},
		{"id": 99, "enabled": true},
		{"id": "", "enabled": true},
		{"id": "mod_second", "enabled": true},
	]
	_write_load_order(rows)
	_reset()
	ModManager.ensure_scanned()
	var enabled: PackedStringArray = ModManager.enabled_mod_ids()
	if enabled.size() != 2 or enabled[0] != "mod_first" or enabled[1] != "mod_second":
		_fail("mixed junk: expected enabled [mod_first, mod_second], got %s" % str(enabled))
		return
	var loaded := _load_dict(RULES_PATH)
	if _max_eff(loaded) != 77:
		_fail("mixed junk: top-of-list max_efficiency expected 77 got %s" % str(_max_eff(loaded)))
		return
	if not is_equal_approx(_tooling_float(loaded, "gain_per_unit"), 0.25):
		_fail("mixed junk: mod_first gain_per_unit missing")
		return
	if not is_equal_approx(_tooling_float(loaded, "gain_per_day_idle_on_design"), 0.05):
		_fail("mixed junk: mod_second distinct field missing")
		return
	var issues: Array = ModManager.load_order_issues()
	if issues.size() != 11:
		_fail("mixed junk: expected 11 load_order issues, got %d %s" % [issues.size(), str(issues)])
		return
	var seen_idx: Dictionary = {}
	for issue in issues:
		if typeof(issue) != TYPE_DICTIONARY:
			_fail("mixed junk: issue is not an object")
			return
		var rec: Dictionary = issue
		var idx := int(rec.get("index", -99))
		var reason := str(rec.get("reason", ""))
		if idx < 1 or idx > 11:
			_fail("mixed junk: unexpected issue index %s" % str(idx))
			return
		if reason.strip_edges().is_empty():
			_fail("mixed junk: empty reason at row %d" % idx)
			return
		if seen_idx.has(idx):
			_fail("mixed junk: duplicate issue index %d" % idx)
			return
		seen_idx[idx] = true
	for want_i in range(1, 12):
		if not seen_idx.has(want_i):
			_fail("mixed junk: missing issue for row %d" % want_i)
			return
	for i in range(issues.size()):
		var ordered: Dictionary = issues[i]
		if int(ordered.get("index", -1)) != i + 1:
			_fail("mixed junk: load_order_issues not in row order at slot %d, got %s" % [i, str(issues)])
			return
	var row1 := str((issues[0] as Dictionary).get("reason", ""))
	if int((issues[0] as Dictionary).get("index", -1)) != 1 or row1.findn("object") < 0:
		_fail("mixed junk: row 1 should skip the number as non-object, got %s" % row1)
		return
	# Whole-file reject (unreadable JSON) is also player-visible and loads nothing.
	_wipe_mods()
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://mods"))
	var bad := FileAccess.open("user://mods/load_order.json", FileAccess.WRITE)
	if bad == null:
		_fail("mixed junk: could not write broken load_order.json")
		return
	bad.store_string("{not json")
	bad.close()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_reset()
	ModManager.ensure_scanned()
	if ModManager.has_enabled_mods():
		_fail("unreadable load_order.json still enabled mods %s" % str(ModManager.enabled_mod_ids()))
		return
	var file_issues: Array = ModManager.load_order_issues()
	if file_issues.is_empty():
		_fail("unreadable load_order.json produced no player-facing issues")
		return
	var file_reason := str((file_issues[0] as Dictionary).get("reason", ""))
	if file_reason.findn("invalid JSON") < 0:
		_fail("unreadable load_order.json reason missing, got %s" % file_reason)
		return
	_pass("malformed_mixed_junk: 2 valid mods load in order; 11 bad rows + unreadable file are player-facing")


func _case_canonical_choice_compare() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77, "gain_per_unit": 0.1}})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {"tooling": {"max_efficiency": 88, "gain_per_unit": 0.2}})
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var _loaded := _load_dict(RULES_PATH)
	var ck_a := str(_conflict_for_field("max_efficiency").get("key", ""))
	var ck_b := str(_conflict_for_field("gain_per_unit").get("key", ""))
	if ck_a.is_empty() or ck_b.is_empty():
		_fail("canonical compare: missing conflict keys")
		return
	ModManager.set_conflict_choice(ck_a, "mod_second")
	ModManager.set_conflict_choice(ck_b, "mod_first")
	var payload := ModManager.get_save_payload()
	var flipped: Dictionary = {"mods": payload.get("mods", []), "conflict_choices": {}}
	var choices_flip: Dictionary = {}
	choices_flip[ck_b] = "mod_first"
	choices_flip[ck_a] = "mod_second"
	flipped["conflict_choices"] = choices_flip
	if not ModManager.compare_save_mods(flipped).is_empty():
		_fail("canonical compare: equivalent choices with different key order warned")
		return
	_pass("compare_save_mods canonicalizes choice dicts")


func _case_conflicts_sorted() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77, "gain_per_unit": 0.1}})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {"tooling": {"max_efficiency": 88, "gain_per_unit": 0.2}})
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var _loaded := _load_dict(RULES_PATH)
	var keys_a: PackedStringArray = PackedStringArray()
	for row in ModManager.get_conflicts():
		if typeof(row) == TYPE_DICTIONARY:
			keys_a.append(str((row as Dictionary).get("key", "")))
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()
	var _loaded2 := _load_dict(RULES_PATH)
	var keys_b: PackedStringArray = PackedStringArray()
	for row in ModManager.get_conflicts():
		if typeof(row) == TYPE_DICTIONARY:
			keys_b.append(str((row as Dictionary).get("key", "")))
	if keys_a != keys_b:
		_fail("get_conflicts not stable: %s vs %s" % [str(keys_a), str(keys_b)])
		return
	var sorted_copy: PackedStringArray = keys_a.duplicate()
	sorted_copy.sort()
	if keys_a != sorted_copy:
		_fail("get_conflicts not sorted by key: %s" % str(keys_a))
		return
	_pass("get_conflicts sorted by resource path then key")


func _case_stale_choice_prune() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", "production/production_line_rules.json", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", "production/production_line_rules.json", {"tooling": {"max_efficiency": 88}})
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
	])
	_reset()
	var _loaded := _load_dict(RULES_PATH)
	var ck := str(_conflict_for_field("max_efficiency").get("key", ""))
	ModManager.set_conflict_choice(ck, "mod_second")
	# Disable chosen mod: choice stays in load_order, excluded from save payload, no prune warn.
	_write_load_order([
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": false},
	], {ck: "mod_second"})
	_reset()
	var _loaded_dis := _load_dict(RULES_PATH)
	var lo_dis: Variant = _parse_user_load_order()
	if typeof(lo_dis) != TYPE_DICTIONARY:
		_fail("stale prune: load_order missing after disable")
		return
	var ch_dis: Variant = (lo_dis as Dictionary).get("conflict_choices", {})
	if typeof(ch_dis) != TYPE_DICTIONARY or str((ch_dis as Dictionary).get(ck, "")) != "mod_second":
		_fail("disabled-mod choice should survive in load_order.json, got %s" % str(ch_dis))
		return
	var payload_dis := ModManager.get_save_payload()
	var pchoices: Dictionary = payload_dis.get("conflict_choices", {})
	if pchoices.has(ck):
		_fail("disabled-mod choice leaked into save payload")
		return
	var saw_disable_warn := false
	for n in ModManager.notices():
		if str(n).contains("pruned stale"):
			saw_disable_warn = true
	if saw_disable_warn:
		_fail("disabled-mod choice should not warn/prune")
		return
	# Uninstall chosen mod: prune once.
	OS.execute("rm", PackedStringArray(["-rf", ProjectSettings.globalize_path("user://mods/mod_second")]), [], true)
	_reset()
	var _loaded_gone := _load_dict(RULES_PATH)
	var lo_gone: Variant = _parse_user_load_order()
	var ch_gone: Dictionary = {}
	if typeof(lo_gone) == TYPE_DICTIONARY:
		var cg: Variant = (lo_gone as Dictionary).get("conflict_choices", {})
		if typeof(cg) == TYPE_DICTIONARY:
			ch_gone = cg
	if ch_gone.has(ck):
		_fail("uninstalled-mod choice should be pruned from load_order.json, still %s" % str(ch_gone))
		return
	var saw_prune := false
	for n in ModManager.notices():
		if str(n).contains("pruned stale"):
			saw_prune = true
	if not saw_prune:
		_fail("uninstall prune did not warn: %s" % str(ModManager.notices()))
		return
	_pass("stale choices pruned when uninstalled; disabled-but-installed kept silently")


func _parse_user_load_order() -> Variant:
	var path := "user://mods/load_order.json"
	if not FileAccess.file_exists(path):
		return null
	var txt := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(txt) != OK:
		return null
	return json.data


func _case_malformed_mods_payload() -> void:
	_wipe_mods()
	_reset()
	var warn := ModManager.compare_save_mods({"mods": "nope"})
	if warn.is_empty() or warn.findn("cannot read") < 0:
		_fail("malformed mods field should be unreadable, got '%s'" % warn)
		return
	var warn2 := ModManager.compare_save_mods({"mods": 1})
	if warn2.is_empty():
		_fail("numeric mods field should be unreadable")
		return
	if not ModManager.compare_save_mods(null).is_empty():
		_fail("null mods (old save) should not warn")
		return
	_pass("malformed mods payload is unreadable (one warning)")


func _case_combat_rules_same_field() -> void:
	_wipe_mods()
	_reset()
	_write_mod("crm_top", "Combat Top", "combat/combat_rules.json", {"defense_bonus_ceiling": 0.42})
	_write_mod("crm_bot", "Combat Bot", "combat/combat_rules.json", {"defense_bonus_ceiling": 0.51})
	_write_load_order([
		{"id": "crm_top", "enabled": true},
		{"id": "crm_bot", "enabled": true},
	])
	_reset()
	var loaded := _load_dict(COMBAT_PATH)
	if abs(_combat_float(loaded, "defense_bonus_ceiling") - 0.42) > 0.0001:
		_fail("combat same-field top-wins expected 0.42 got %s" % str(loaded.get("defense_bonus_ceiling")))
		return
	var row := _conflict_for_field("defense_bonus_ceiling")
	if row.is_empty():
		_fail("combat same-field conflict not reported")
		return
	if str(row.get("winner", "")) != "crm_top":
		_fail("combat same-field winner expected crm_top got %s" % str(row.get("winner", "")))
		return
	var ck := str(row.get("key", ""))
	if ck.is_empty():
		_fail("combat same-field missing conflict key")
		return
	ModManager.set_conflict_choice(ck, "crm_bot")
	JsonDataLoader.reset_fast_path()
	var after := _load_dict(COMBAT_PATH)
	if abs(_combat_float(after, "defense_bonus_ceiling") - 0.51) > 0.0001:
		_fail("combat override not honored expected 0.51 got %s" % str(after.get("defense_bonus_ceiling")))
		return
	if str(_conflict_for_field("defense_bonus_ceiling").get("winner", "")) != "crm_bot":
		_fail("combat override winner not crm_bot")
		return
	_pass("combat_rules same field: top wins, conflict reported, override honored")


func _case_combat_rules_field_merge() -> void:
	_wipe_mods()
	_reset()
	_write_mod("crm_ceil", "Ceil", "combat/combat_rules.json", {"defense_bonus_ceiling": 0.42})
	_write_mod("crm_fort", "Fort", "combat/combat_rules.json", {"fort_bonus": 0.11})
	_write_load_order([
		{"id": "crm_ceil", "enabled": true},
		{"id": "crm_fort", "enabled": true},
	])
	_reset()
	var loaded := _load_dict(COMBAT_PATH)
	if abs(_combat_float(loaded, "defense_bonus_ceiling") - 0.42) > 0.0001:
		_fail("combat field-merge ceiling expected 0.42 got %s" % str(loaded.get("defense_bonus_ceiling")))
		return
	if abs(_combat_float(loaded, "fort_bonus") - 0.11) > 0.0001:
		_fail("combat field-merge fort_bonus expected 0.11 got %s" % str(loaded.get("fort_bonus")))
		return
	if not ModManager.get_conflicts().is_empty():
		_fail("combat field-merge should not report a same-field conflict: %s" % str(ModManager.get_conflicts()))
		return
	_pass("combat_rules distinct fields: both apply")


func _case_combat_rules_schema_fallback() -> void:
	_wipe_mods()
	_reset()
	_write_mod("crm_bad", "Bad Combat", "combat/combat_rules.json", {"not_a_real_knob": 1})
	_write_mod("crm_fort", "Fort", "combat/combat_rules.json", {"fort_bonus": 0.11})
	_write_load_order([
		{"id": "crm_bad", "enabled": true},
		{"id": "crm_fort", "enabled": true},
	])
	_reset()
	var loaded := _load_dict(COMBAT_PATH)
	if abs(_combat_float(loaded, "defense_bonus_ceiling") - 0.60) > 0.0001:
		_fail("combat schema-fail should keep base ceiling 0.60 got %s" % str(loaded.get("defense_bonus_ceiling")))
		return
	if abs(_combat_float(loaded, "fort_bonus") - 0.11) > 0.0001:
		_fail("combat schema-fail should not drop sibling fort_bonus 0.11 got %s" % str(loaded.get("fort_bonus")))
		return
	var skipped: Dictionary = ModManager.skipped_mods()
	var reason := str(skipped.get("crm_bad", ""))
	if reason.is_empty():
		_fail("combat schema-fail overlay not skipped")
		return
	var logged := false
	for n in ModManager.notices():
		if str(n).contains("crm_bad"):
			logged = true
	if not logged:
		_fail("combat schema-fail not logged in notices: %s" % str(ModManager.notices()))
		return
	_pass("combat_rules strict schema fail: skipped, logged, sibling overlay applies, no crash")


func _case_fuzz_twenty() -> void:
	_wipe_mods()
	_reset()
	var rows: Array = []
	# 0–2 overlapping / complementary production fields
	_write_mod("fuzz_00", "Fuzz 00", "production/production_line_rules.json", {"tooling": {"max_efficiency": 11}})
	_write_mod("fuzz_01", "Fuzz 01", "production/production_line_rules.json", {"tooling": {"max_efficiency": 22}})
	_write_mod("fuzz_02", "Fuzz 02", "production/production_line_rules.json", {"tooling": {"gain_per_unit": 0.33}})
	rows.append({"id": "fuzz_00", "enabled": true})
	rows.append({"id": "fuzz_01", "enabled": true})
	rows.append({"id": "fuzz_02", "enabled": true})
	# 3 bad JSON
	_write_json("user://mods/fuzz_03/mod.json", {"id": "fuzz_03", "name": "Bad JSON", "version": "1.0.0"})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://mods/fuzz_03/data/production"))
	var bad := FileAccess.open("user://mods/fuzz_03/data/production/production_line_rules.json", FileAccess.WRITE)
	if bad != null:
		bad.store_string("{ not json")
		bad.close()
	rows.append({"id": "fuzz_03", "enabled": true})
	# 4 schema type error
	_write_mod("fuzz_04", "Type", "production/production_line_rules.json", {"tooling": {"max_efficiency": "hot"}})
	rows.append({"id": "fuzz_04", "enabled": true})
	# 5 unknown target
	_write_mod("fuzz_05", "Unknown", "no_such_family/ghost.json", {"x": 1})
	rows.append({"id": "fuzz_05", "enabled": true})
	# 6 dangling _patch key
	_write_mod("fuzz_06", "Dangle", "nations/nation_tags1.json", {"tags": {"_patch": [{"tag": "ZZZ", "name": "Ghost"}]}})
	rows.append({"id": "fuzz_06", "enabled": true})
	# 7 duplicate id of fuzz_00
	_write_json("user://mods/fuzz_07/mod.json", {"id": "fuzz_00", "name": "Dup", "version": "1.0.0"})
	_write_json("user://mods/fuzz_07/data/production/production_line_rules.json", {"tooling": {"max_efficiency": 99}})
	rows.append({"id": "fuzz_07", "enabled": true})
	# 8–9 cycle
	_write_mod("fuzz_08", "CycA", "production/production_line_rules.json", {"tooling": {"output_multiplier_at_zero": 0.5}}, {"dependencies": ["fuzz_09"]})
	_write_mod("fuzz_09", "CycB", "production/production_line_rules.json", {"tooling": {"output_multiplier_at_max": 1.1}}, {"dependencies": ["fuzz_08"]})
	rows.append({"id": "fuzz_08", "enabled": true})
	rows.append({"id": "fuzz_09", "enabled": true})
	# 10 symlink outside
	var outside := OS.get_cache_dir().path_join("eoa-fuzz-symlink-outside")
	DirAccess.make_dir_recursive_absolute(outside)
	_write_json("user://mods/fuzz_10/mod.json", {"id": "fuzz_10", "name": "Link", "version": "1.0.0"})
	var f10 := DirAccess.open("user://mods/fuzz_10")
	if f10 != null:
		f10.create_link(outside, "data")
	rows.append({"id": "fuzz_10", "enabled": true})
	# 11 missing dep
	_write_mod("fuzz_11", "NeedGhost", "production/production_line_rules.json", {"tooling": {"gain_per_day_idle_on_design": 0.01}}, {"dependencies": ["no_such_mod"]})
	rows.append({"id": "fuzz_11", "enabled": true})
	# 12 keyless patch
	_write_mod("fuzz_12", "Keyless", "nations/nation_tags1.json", {"tags": {"_patch": [{"name": "Nameless"}]}})
	rows.append({"id": "fuzz_12", "enabled": true})
	# 13 missing reference / empty overlay object still valid
	_write_mod("fuzz_13", "Emptyish", "production/production_line_rules.json", {"tooling": {}})
	rows.append({"id": "fuzz_13", "enabled": true})
	# 14 another nations field
	_write_mod("fuzz_14", "UkrName", "nations/nation_tags1.json", {"tags": {"_patch": [{"tag": "UKR", "name": "Ukra"}]}})
	rows.append({"id": "fuzz_14", "enabled": true})
	# 15 complementary nations field
	_write_mod("fuzz_15", "UkrColor", "nations/nation_tags1.json", {"tags": {"_patch": [{"tag": "UKR", "color": "#112233"}]}})
	rows.append({"id": "fuzz_15", "enabled": true})
	# 16 duplicate load-order id later
	_write_mod("fuzz_16", "Sixteen", "production/production_line_rules.json", {"retooling": {"min_penalty_days": 2}})
	rows.append({"id": "fuzz_16", "enabled": true})
	rows.append({"id": "fuzz_16", "enabled": true})
	# 17 invalid JSON nations
	_write_json("user://mods/fuzz_17/mod.json", {"id": "fuzz_17", "name": "Bad Nat", "version": "1.0.0"})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://mods/fuzz_17/data/nations"))
	var nbad := FileAccess.open("user://mods/fuzz_17/data/nations/nation_tags1.json", FileAccess.WRITE)
	if nbad != null:
		nbad.store_string("[")
		nbad.close()
	rows.append({"id": "fuzz_17", "enabled": true})
	# 18 valid extra tooling field
	_write_mod("fuzz_18", "ZeroMult", "production/production_line_rules.json", {"tooling": {"output_multiplier_at_zero": 0.5}})
	rows.append({"id": "fuzz_18", "enabled": true})
	# 19 broken symlink
	_write_json("user://mods/fuzz_19/mod.json", {"id": "fuzz_19", "name": "Broken", "version": "1.0.0"})
	var f19 := DirAccess.open("user://mods/fuzz_19")
	if f19 != null:
		f19.create_link("/this/does/not/exist/eoa-fuzz-missing", "data")
	rows.append({"id": "fuzz_19", "enabled": true})
	_write_load_order(rows)
	_reset()
	var t0 := Time.get_ticks_msec()
	ModManager.ensure_scanned()
	var scan_ms := ModManager.last_scan_msec()
	var rules: Dictionary = _load_dict(RULES_PATH)
	var nations: Dictionary = _load_dict(NATIONS_PATH)
	var elapsed := Time.get_ticks_msec() - t0
	if typeof(rules) != TYPE_DICTIONARY or rules.is_empty():
		_fail("fuzz: rules load empty")
		return
	if typeof(nations) != TYPE_DICTIONARY:
		_fail("fuzz: nations load failed")
		return
	print("HeadlessModsPriority1Test: fuzz scan_ms=%d apply_ms=%d conflicts=%d skipped=%d" % [
		scan_ms,
		elapsed,
		ModManager.get_conflicts().size(),
		ModManager.skipped_mods().size(),
	])
	if scan_ms > 500:
		_fail("fuzz: scan %d ms over 500 ms budget" % scan_ms)
		return
	_pass("fuzz 20 overlapping/broken mods: load completed, 0 crash")


func _finish(t0: int) -> void:
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessModsPriority1Test: seconds=%.3f last_scan_ms=%d" % [sec, ModManager.last_scan_msec()])
	print("HeadlessModsPriority1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessModsPriority1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)
