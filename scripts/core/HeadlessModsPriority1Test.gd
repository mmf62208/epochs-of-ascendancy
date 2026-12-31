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
		if str(n).contains("gone or disabled") or str(n).contains("falling back"):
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
	_pass("no-mods save omits mods key; hash equals hash without the feature")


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
