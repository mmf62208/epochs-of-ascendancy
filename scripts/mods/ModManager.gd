class_name ModManager
extends RefCounted

## Discovers mods under user://mods/, reads load_order.json, and layers
## JSON overlays onto base data. Bundled res://mods/ is never loaded.
## Fast path: missing user://mods or no enabled entries → has_enabled_mods() is false.
## MODS-PRIORITY-1: the first listed enabled mod (top of the load-order list)
## wins overlapping fields. Non-overlapping fields merge. Player conflict
## choices persist next to load order under user://mods.

const USER_MODS_DIR := "user://mods/"
const LOAD_ORDER_NAME := "load_order.json"
const MANIFEST_NAME := "mod.json"
const DATA_PREFIX := "res://data/"
const DATA_DIR_FIELD := "use_province_data_dir"
## Province ID layers loaded through ScenarioLoader._load_json_dict. Overlaying
## them can add or remap IDs; geometry itself is not routed through JsonDataLoader.
const BLOCKED_LAYER_FILES: PackedStringArray = [
	"province_adjacency.json",
	"province_states.json",
	"strategic_regions.json",
	"strategic_regions_scaffold.json",
	"province_economy_layer.json",
	"hierarchy_scaffold.json",
	"province_terrain_layer.json",
	"province_city_layer.json",
	"province_resources_layer.json",
	"super_regions.json",
	"project_sites.json",
]
const JAIL_LINK_DEPTH := 8
## Folder names, load_order ids, manifest ids, choice values, save rows.
const MOD_ID_PATTERN := "^[a-z0-9_\\-]{1,64}$"
const MOD_ID_MAX_LEN := 64

## Optional gate: Callable(mod_id, res_path, overlay_value) -> String
## Empty = accept this overlay. Non-empty = skip overlay (and, if skip_mod_on_overlay_error,
## disable the rest of that mod). Used by MODS-SCHEMA-1.
static var overlay_check: Callable = Callable()
static var skip_mod_on_overlay_error: bool = false

static var _scanned: bool = false
static var _enabled_ids: PackedStringArray = PackedStringArray()
static var _manifests: Dictionary = {} # id -> Dictionary
static var _mod_roots: Dictionary = {} # id -> user:// path
static var _overlays: Dictionary = {} # res://data/... path -> Array[{mod_id, file_path}]
static var _file_touches: Dictionary = {} # res:// path -> PackedStringArray of mod ids
static var _skipped: Dictionary = {} # mod_id -> reason
static var _notices: PackedStringArray = PackedStringArray()
static var _logged: bool = false
static var _conflict_choices: Dictionary = {} # conflict_key -> chosen mod_id
static var _conflicts: Array = [] # internal rows (include raw values)
static var _save_mismatch: String = ""
static var _last_scan_msec: int = 0
static var _load_order_rows: Array = [] # last parsed mods[] for rewrite
static var _installed_ids: Dictionary = {} # discovered (installed) mod id -> true
static var _load_order_issues: Array = [] # {index: int, reason: String} skipped rows / whole-file reject


static func reset_for_test() -> void:
	_scanned = false
	_enabled_ids = PackedStringArray()
	_manifests = {}
	_mod_roots = {}
	_overlays = {}
	_file_touches = {}
	_skipped = {}
	_notices = PackedStringArray()
	_logged = false
	_conflict_choices = {}
	_conflicts = []
	_save_mismatch = ""
	_last_scan_msec = 0
	_load_order_rows = []
	_installed_ids = {}
	_load_order_issues = []
	overlay_check = Callable()
	skip_mod_on_overlay_error = false
	ModMerge.clear_patch_warnings()


static func user_mods_dir() -> String:
	return USER_MODS_DIR


static func ensure_scanned() -> void:
	if _scanned:
		return
	_scanned = true
	_enabled_ids = PackedStringArray()
	_manifests = {}
	_mod_roots = {}
	_overlays = {}
	_file_touches = {}
	_skipped = {}
	_notices = PackedStringArray()
	_conflicts = []
	_save_mismatch = ""
	_conflict_choices = {}
	_load_order_rows = []
	_installed_ids = {}
	_load_order_issues = []
	ModSchema.bind_to_mod_manager()
	if not DirAccess.dir_exists_absolute(_abs_user_mods()):
		_log_startup()
		return
	var t0 := Time.get_ticks_msec()
	_scan_and_resolve()
	_rebuild_conflicts()
	_last_scan_msec = Time.get_ticks_msec() - t0
	_log_startup()


static func has_enabled_mods() -> bool:
	ensure_scanned()
	return not _enabled_ids.is_empty()


static func enabled_mod_ids() -> PackedStringArray:
	ensure_scanned()
	return _enabled_ids.duplicate()


static func skipped_mods() -> Dictionary:
	ensure_scanned()
	return _skipped.duplicate()


static func load_order_issues() -> Array:
	ensure_scanned()
	var out: Array = []
	for row in _load_order_issues:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		out.append({
			"index": int(rec.get("index", -1)),
			"reason": str(rec.get("reason", "")),
		})
	return out


static func notices() -> PackedStringArray:
	ensure_scanned()
	return _notices.duplicate()


static func file_touches() -> Dictionary:
	ensure_scanned()
	return _file_touches.duplicate()


static func mods_that_touched(res_path: String) -> PackedStringArray:
	ensure_scanned()
	var key := _normalize_res_path(res_path)
	if _file_touches.has(key):
		return (_file_touches[key] as PackedStringArray).duplicate()
	return PackedStringArray()


static func last_scan_msec() -> int:
	ensure_scanned()
	return _last_scan_msec


static func get_conflicts() -> Array:
	ensure_scanned()
	var out: Array = []
	for row in _conflicts:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		out.append({
			"key": str(rec.get("key", "")),
			"label": str(rec.get("label", "")),
			"mods": (rec.get("mods", PackedStringArray()) as PackedStringArray).duplicate(),
			"values": (rec.get("summaries", {}) as Dictionary).duplicate(true),
			"winner": str(rec.get("winner", "")),
		})
	return out


static func conflict_choices() -> Dictionary:
	ensure_scanned()
	return _conflict_choices.duplicate(true)


static func set_conflict_choice(conflict_key: String, mod_id: String) -> void:
	ensure_scanned()
	var key := conflict_key.strip_edges()
	if key.is_empty():
		return
	var chosen := mod_id.strip_edges()
	if chosen.is_empty():
		_conflict_choices.erase(key)
	elif not is_valid_mod_id(chosen):
		_note("ModManager: ignored conflict choice with invalid mod id")
		push_warning("ModManager: ignored conflict choice with invalid mod id")
		return
	else:
		_conflict_choices[key] = chosen
	_write_profile()
	_resolve_conflict_winners()
	JsonDataLoader.reset_fast_path()


static func get_save_payload() -> Dictionary:
	ensure_scanned()
	var rows: Array = []
	for mod_id in _enabled_ids:
		var man: Dictionary = _manifests.get(mod_id, {})
		var row := {"id": mod_id}
		var ver := str(man.get("version", "")).strip_edges()
		if not ver.is_empty():
			row["version"] = ver
		rows.append(row)
	# Disabled-but-installed choices stay in load_order.json, not in saves.
	var choices: Dictionary = {}
	for k in _conflict_choices.keys():
		var mid := str(_conflict_choices[k]).strip_edges()
		if _index_of(_enabled_ids, mid) < 0 or _skipped.has(mid):
			continue
		if not is_valid_mod_id(mid):
			continue
		choices[str(k)] = mid
	return {
		"mods": rows,
		"conflict_choices": choices,
	}


static func save_mismatch_warning() -> String:
	return _save_mismatch


## Compare a save's recorded mods payload to the current setup.
## `recorded == null` means an old save with no mods field — no warning.
static func compare_save_mods(recorded: Variant) -> String:
	_save_mismatch = ""
	if recorded == null:
		return ""
	ensure_scanned()
	var current := get_save_payload()
	var rec_mods: Array = []
	var rec_choices: Dictionary = {}
	if typeof(recorded) == TYPE_DICTIONARY:
		var d: Dictionary = recorded
		if d.has("mods"):
			var m: Variant = d.get("mods")
			if typeof(m) != TYPE_ARRAY:
				_save_mismatch = "Save recorded a mods payload this session cannot read."
				push_warning("ModManager: %s" % _save_mismatch)
				_note("ModManager: %s" % _save_mismatch)
				return _save_mismatch
			rec_mods = m
		var c: Variant = d.get("conflict_choices", {})
		if d.has("conflict_choices") and typeof(c) != TYPE_DICTIONARY:
			_save_mismatch = "Save recorded a mods payload this session cannot read."
			push_warning("ModManager: %s" % _save_mismatch)
			_note("ModManager: %s" % _save_mismatch)
			return _save_mismatch
		if typeof(c) == TYPE_DICTIONARY:
			rec_choices = c
	else:
		_save_mismatch = "Save recorded a mods payload this session cannot read."
		push_warning("ModManager: %s" % _save_mismatch)
		_note("ModManager: %s" % _save_mismatch)
		return _save_mismatch
	var cur_mods: Array = current.get("mods", [])
	var cur_choices: Dictionary = current.get("conflict_choices", {})
	if _mods_list_canon(rec_mods) != _mods_list_canon(cur_mods) or _variant_canon(rec_choices) != _variant_canon(cur_choices):
		_save_mismatch = "This save was made with a different mod list or conflict choices than the current setup."
		push_warning("ModManager: %s" % _save_mismatch)
		_note("ModManager: %s" % _save_mismatch)
	return _save_mismatch


static func _mods_list_canon(rows: Array) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			parts.append(str(row))
			continue
		var rec: Dictionary = row
		var id := str(rec.get("id", ""))
		var ver := str(rec.get("version", ""))
		parts.append("%s@%s" % [id, ver])
	return "|".join(parts)


## Sorted-key recursive equality for Dictionaries (JSON.stringify is insertion-order).
static func _variant_canon(value: Variant) -> String:
	var t := typeof(value)
	if t == TYPE_DICTIONARY:
		var d: Dictionary = value
		var keys: PackedStringArray = PackedStringArray()
		for k in d.keys():
			keys.append(str(k))
		keys.sort()
		var parts: PackedStringArray = PackedStringArray()
		for ks in keys:
			var found: Variant = null
			if d.has(ks):
				found = d[ks]
			else:
				for ok in d.keys():
					if str(ok) == ks:
						found = d[ok]
						break
			parts.append("%s:%s" % [ks, _variant_canon(found)])
		return "{%s}" % ",".join(parts)
	if t == TYPE_ARRAY:
		var parts_a: PackedStringArray = PackedStringArray()
		for item in value as Array:
			parts_a.append(_variant_canon(item))
		return "[%s]" % ",".join(parts_a)
	return JSON.stringify(value)


## `^[a-z0-9_\-]{1,64}$`. Rejects `..`, `/`, `\`, absolute paths, empty, non-strings.
static func is_valid_mod_id(value: Variant) -> bool:
	if typeof(value) != TYPE_STRING:
		return false
	var s: String = value
	var n := s.length()
	if n < 1 or n > MOD_ID_MAX_LEN:
		return false
	if s.contains("..") or s.contains("/") or s.contains("\\"):
		return false
	if s.begins_with("/") or (n >= 2 and s.substr(1, 1) == ":"):
		return false
	for i in range(n):
		var ch := s.unicode_at(i)
		var is_az := ch >= 97 and ch <= 122
		var is_digit := ch >= 48 and ch <= 57
		if not is_az and not is_digit and ch != 95 and ch != 45:
			return false
	return true


static func listed_mods() -> Array:
	ensure_scanned()
	var out: Array = []
	for row in _load_order_rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		var id_v: Variant = rec.get("id", null)
		if typeof(id_v) != TYPE_STRING or not is_valid_mod_id(id_v):
			continue
		var mod_id: String = id_v
		var enabled_flag := true
		if rec.has("enabled"):
			var enabled_v: Variant = rec.get("enabled")
			if typeof(enabled_v) != TYPE_BOOL:
				continue
			enabled_flag = enabled_v == true
		var man: Dictionary = _manifests.get(mod_id, {})
		out.append({
			"id": mod_id,
			"name": str(man.get("name", mod_id)),
			"version": str(man.get("version", "")),
			"enabled": enabled_flag,
			"skipped": _skipped.has(mod_id),
			"reason": str(_skipped.get(mod_id, "")),
		})
	return out


static func set_mod_enabled(mod_id: String, enabled: bool) -> void:
	if not is_valid_mod_id(mod_id):
		_note("ModManager: ignored set_mod_enabled with invalid id")
		push_warning("ModManager: ignored set_mod_enabled with invalid id")
		return
	ensure_scanned()
	var want: String = mod_id
	var found := false
	for i in range(_load_order_rows.size()):
		var row: Variant = _load_order_rows[i]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		if str(rec.get("id", "")) != want:
			continue
		rec["enabled"] = enabled
		_load_order_rows[i] = rec
		found = true
	if not found:
		_load_order_rows.append({"id": want, "enabled": enabled})
	_write_profile()
	rescan()


static func rescan() -> void:
	_scanned = false
	_logged = false
	JsonDataLoader.reset_fast_path()
	ensure_scanned()


## Log-only. The in-game toast used to fire during the loading screen and
## omitted the skip reason. MODS-PRIORITY-1b shows ModsPostLoadNotice after
## the loading screen instead.
static func emit_player_notices() -> void:
	ensure_scanned()
	if _skipped.is_empty() and _conflicts.is_empty() and _load_order_issues.is_empty():
		return
	var parts: PackedStringArray = PackedStringArray()
	for k in _skipped.keys():
		parts.append("%s — %s" % [str(k), str(_skipped[k])])
	for issue in _load_order_issues:
		if typeof(issue) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = issue
		parts.append("load-order row %s — %s" % [str(rec.get("index", -1)), str(rec.get("reason", ""))])
	var body := "\n".join(parts)
	if not body.is_empty():
		print("ModManager: player notice: %s" % body)
	if not _conflicts.is_empty():
		print("ModManager: %d conflict(s) — top of the list wins unless you pick another" % _conflicts.size())


static func post_load_should_notify() -> bool:
	ensure_scanned()
	return not _skipped.is_empty() or not _conflicts.is_empty() or not _save_mismatch.is_empty() or not _load_order_issues.is_empty()


static func apply_to_path(res_path: String, base: Variant) -> Variant:
	ensure_scanned()
	if _enabled_ids.is_empty():
		return base
	var key := _normalize_res_path(res_path)
	if not _overlays.has(key):
		return base
	var merged: Variant = base
	if typeof(merged) == TYPE_DICTIONARY:
		merged = (merged as Dictionary).duplicate(true)
	elif typeof(merged) == TYPE_ARRAY:
		merged = (merged as Array).duplicate(true)
	var layers: Array = _overlays[key]
	# Lowest priority first so the top of the load-order list overwrites
	# overlapping fields; non-overlapping fields from lower mods remain.
	var applied_set: Dictionary = {}
	var research_priority := key == "res://data/technology/research_rules.json" and OS.get_environment("EOA_RESEARCH_SLOTS").strip_edges() == "1"
	var research_layers: Array = []
	var i := layers.size() - 1
	while i >= 0:
		var layer: Variant = layers[i]
		i -= 1
		if typeof(layer) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = layer
		var mod_id := str(rec.get("mod_id", ""))
		if mod_id.is_empty() or _skipped.has(mod_id):
			continue
		var overlay_path := str(rec.get("file_path", ""))
		var overlay: Variant = _parse_overlay_file(mod_id, overlay_path)
		if overlay == null:
			_fallback_log(mod_id, key, "$", "invalid JSON — skipped overlay, using next valid / base")
			_skip_mod(mod_id, "invalid JSON in %s" % key)
			continue
		var blocked := blocked_overlay_reason(key, overlay)
		if not blocked.is_empty():
			_fallback_log(mod_id, key, "$", blocked)
			_skip_mod(mod_id, blocked)
			continue
		if overlay_check.is_valid():
			var err := str(overlay_check.call(mod_id, key, overlay))
			if not err.is_empty():
				_skip_overlay(mod_id, key, err)
				_fallback_log(mod_id, key, "$", err)
				if skip_mod_on_overlay_error:
					_skip_mod(mod_id, err)
				continue
		ModMerge.clear_patch_warnings()
		var candidate: Variant = ModMerge.merge(merged, overlay)
		var pwarns := ModMerge.patch_warnings()
		if skip_mod_on_overlay_error and not pwarns.is_empty():
			_skip_mod(mod_id, "mod '%s' file '%s': %s" % [mod_id, key, pwarns[0]])
			_fallback_log(mod_id, key, "$", str(pwarns[0]))
			continue
		for w in pwarns:
			var warn_msg := "ModManager: mod '%s' file '%s': %s" % [mod_id, key, w]
			_note(warn_msg)
			push_warning(warn_msg)
		if candidate == null:
			_fallback_log(mod_id, key, "$", "merge returned empty — kept previous valid value")
			continue
		if research_priority:
			research_layers.append({"mod_id": mod_id, "overlay": overlay})
			continue
		merged = candidate
		applied_set[mod_id] = true
	if research_priority:
		var resolved: Dictionary = _resolve_research_rules(key, base, research_layers)
		merged = resolved["merged"]
		applied_set = resolved["applied"]
	var applied: PackedStringArray = PackedStringArray()
	for mod_id in _enabled_ids:
		if applied_set.has(mod_id):
			applied.append(mod_id)
	if not applied.is_empty():
		_file_touches[key] = applied
	if research_priority:
		return merged
	merged = _apply_conflict_winners(key, merged)
	return merged


## Accept enabled research-rule overlays from highest priority to lowest, so a
## lower-priority mod cannot cause an incompatible higher-priority mod to be skipped.
## Layers arrive lowest priority first, as in the normal merge loop.
static func _resolve_research_rules(key: String, base: Variant, layers: Array) -> Dictionary:
	var accepted: Array = []
	var applied: Dictionary = {}
	var merged: Variant = base
	if typeof(base) == TYPE_DICTIONARY:
		merged = (base as Dictionary).duplicate(true)
	var i := layers.size() - 1
	while i >= 0:
		var entry: Dictionary = layers[i]
		i -= 1
		var mod_id := str(entry["mod_id"])
		if _skipped.has(mod_id):
			continue
		var trial_layers: Array = [entry]
		trial_layers.append_array(accepted)
		var trial_applied: Dictionary = applied.duplicate()
		trial_applied[mod_id] = true
		var trial: Variant = base
		for layer in trial_layers:
			trial = ModMerge.merge(trial, (layer as Dictionary)["overlay"])
		var err := ""
		if typeof(trial) != TYPE_DICTIONARY:
			err = "$: expected object"
		else:
			trial = (trial as Dictionary).duplicate(true)
			trial = _apply_research_conflict_winners(key, trial, trial_applied)
			err = ModSchema.validate_base(key, trial)
		if not err.is_empty():
			_skip_mod(mod_id, "mod '%s' file '%s': %s" % [mod_id, key, err])
			continue
		accepted = trial_layers
		applied = trial_applied
		merged = trial
	return {"merged": merged, "applied": applied}


static func _apply_research_conflict_winners(res_path: String, merged: Variant, accepted: Dictionary) -> Variant:
	var out: Variant = merged
	for row in _conflicts:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		if str(rec.get("res_path", "")) != res_path:
			continue
		var winner := str(rec.get("winner", ""))
		var raw_map: Dictionary = rec.get("raw", {})
		if not accepted.has(winner):
			winner = ""
			for mod_id in rec.get("mods", PackedStringArray()):
				var candidate_id := str(mod_id)
				if accepted.has(candidate_id) and raw_map.has(candidate_id) and _write_is_valid(raw_map[candidate_id]):
					winner = candidate_id
					break
		if winner.is_empty() or not raw_map.has(winner):
			continue
		out = ModConflict.apply_leaf(out, str(rec.get("record", "")), str(rec.get("field", "")), raw_map[winner])
	return out


static func technology_tree_mod_overlays() -> Array:
	ensure_scanned()
	var out: Array = []
	for path in _overlays.keys():
		if str(path).begins_with(DATA_PREFIX + "technology/trees/"):
			for layer in _overlays[path] as Array:
				var mod_id := str((layer as Dictionary).get("mod_id", ""))
				if not _skipped.has(mod_id):
					out.append({"mod_id": mod_id, "file_path": str((layer as Dictionary).get("file_path", ""))})
	return out


static func _scan_and_resolve() -> void:
	var discovered: Dictionary = {}
	_discover_mod_folders(discovered)
	_installed_ids = {}
	for inst_id in discovered.keys():
		_installed_ids[str(inst_id)] = true
	var order_ids: PackedStringArray = PackedStringArray()
	var enabled_set: Dictionary = {}
	_read_load_order(order_ids, enabled_set, discovered)
	var resolved: PackedStringArray = _order_enabled(order_ids, enabled_set, discovered)
	for mod_id in resolved:
		if _skipped.has(mod_id):
			continue
		if not discovered.has(mod_id):
			_skip_mod(mod_id, "listed in load_order.json but folder is missing")
			continue
		var rec: Dictionary = discovered[mod_id]
		var manifest: Dictionary = rec.get("manifest", {})
		var missing := _missing_dependency(mod_id, manifest, enabled_set, discovered)
		if not missing.is_empty():
			_skip_mod(mod_id, "missing dependency '%s'" % missing)
			continue
		_manifests[mod_id] = manifest
		_mod_roots[mod_id] = str(rec.get("root", ""))
		_enabled_ids.append(mod_id)
		_index_overlays(mod_id, str(rec.get("root", "")))


static func _discover_mod_folders(discovered: Dictionary) -> void:
	var dir := DirAccess.open(USER_MODS_DIR)
	if dir == null:
		return
	var names := _sorted_child_names(dir)
	var by_id_folders: Dictionary = {} # id -> Array of folder names
	var pending: Dictionary = {} # id -> rec
	for name in names:
		if not is_valid_mod_id(name):
			if name != LOAD_ORDER_NAME:
				_note("ModManager: skipped folder '%s': invalid mod id" % name)
			continue
		var root := USER_MODS_DIR.path_join(name)
		if dir.is_link(name):
			var link_reason := _jail_skip_reason(root)
			if link_reason.is_empty():
				link_reason = "symlinked mod folder"
			_skip_mod(name, link_reason)
			continue
		var abs_root := ProjectSettings.globalize_path(root)
		if not DirAccess.dir_exists_absolute(abs_root):
			continue
		var root_reason := _jail_skip_reason(root)
		if not root_reason.is_empty():
			_skip_mod(name, root_reason)
			continue
		var manifest_path := root.path_join(MANIFEST_NAME)
		if not FileAccess.file_exists(manifest_path):
			_note("Mod folder '%s' has no mod.json — ignored" % name)
			continue
		var man_reason := _jail_skip_reason(manifest_path)
		if not man_reason.is_empty():
			_skip_mod(name, man_reason)
			continue
		var manifest: Variant = _parse_json_file(manifest_path)
		if typeof(manifest) != TYPE_DICTIONARY:
			_skip_mod(name, "mod.json is not a JSON object")
			continue
		var man: Dictionary = manifest
		var man_err := ModSchema.validate(man, ModSchema.load_schema("mod_manifest"), "mod.json", false, ModSchema.load_schema("mod_manifest"))
		if not man_err.is_empty():
			_skip_mod(name, "missing manifest fields: %s" % man_err)
			continue
		var man_id_v: Variant = man.get("id", null)
		if typeof(man_id_v) != TYPE_STRING or not is_valid_mod_id(man_id_v):
			_skip_mod(name, "mod.json id is invalid")
			continue
		var mod_id: String = man_id_v
		if str(man.get("name", "")).strip_edges().is_empty() or str(man.get("version", "")).strip_edges().is_empty():
			_skip_mod(mod_id, "mod.json missing name or version")
			continue
		if not by_id_folders.has(mod_id):
			by_id_folders[mod_id] = []
		(by_id_folders[mod_id] as Array).append(name)
		pending[name] = {"root": root, "manifest": man, "folder": name, "id": mod_id}
	var dup_ids: Dictionary = {}
	for mod_id in by_id_folders.keys():
		var folders: Array = by_id_folders[mod_id]
		if folders.size() > 1:
			dup_ids[mod_id] = true
			var folder_list := PackedStringArray()
			for folder_name in folders:
				folder_list.append(str(folder_name))
			_skip_mod(str(mod_id), "duplicate mod id '%s' in folders %s" % [str(mod_id), ", ".join(folder_list)])
	for name in pending.keys():
		var rec: Dictionary = pending[name]
		var mod_id := str(rec.get("id", ""))
		if dup_ids.has(mod_id) or _skipped.has(mod_id):
			continue
		discovered[mod_id] = rec


static func _read_load_order(order_ids: PackedStringArray, enabled_set: Dictionary, discovered: Dictionary) -> void:
	var path := USER_MODS_DIR.path_join(LOAD_ORDER_NAME)
	if not FileAccess.file_exists(path):
		# Default: nothing enabled even if folders exist.
		return
	var order_reason := _jail_skip_reason(path)
	if not order_reason.is_empty():
		_reject_load_order_file("load_order.json %s — no mods enabled" % order_reason)
		return
	var parsed: Variant = _parse_json_file(path)
	if parsed == null:
		_reject_load_order_file("load_order.json is invalid JSON — no mods enabled")
		return
	if typeof(parsed) != TYPE_DICTIONARY:
		_reject_load_order_file("load_order.json is not a JSON object — no mods enabled")
		return
	var doc: Dictionary = parsed
	var rows: Variant = doc.get("mods", [])
	if not doc.has("mods"):
		rows = []
	if typeof(rows) != TYPE_ARRAY:
		_reject_load_order_file("load_order.json schema: $.mods: expected array, found %s — no mods enabled" % _found_json(rows))
		return
	_ingest_conflict_choices(doc.get("conflict_choices", {}))
	var seen: Dictionary = {}
	_load_order_rows = []
	var row_list: Array = rows as Array
	for i in range(row_list.size()):
		var row: Variant = row_list[i]
		if typeof(row) != TYPE_DICTIONARY:
			_add_load_order_issue(i, "row is not an object (found %s)" % _found_json(row))
			continue
		var rec: Dictionary = row
		var id_v: Variant = rec.get("id", null)
		if typeof(id_v) != TYPE_STRING or not is_valid_mod_id(id_v):
			_add_load_order_issue(i, "invalid id (%s)" % _found_json(id_v))
			continue
		var mod_id: String = id_v
		if rec.has("enabled") and typeof(rec.get("enabled")) != TYPE_BOOL:
			var enabled_reason := "load_order 'enabled' must be a boolean (found %s)" % _found_json(rec.get("enabled"))
			_add_load_order_issue(i, enabled_reason)
			_skip_mod(mod_id, enabled_reason)
			continue
		if seen.has(mod_id):
			var dup_reason := "duplicate load-order entry for '%s' (kept the first entry)" % mod_id
			_add_load_order_issue(i, dup_reason)
			continue
		seen[mod_id] = true
		order_ids.append(mod_id)
		_load_order_rows.append(rec.duplicate(true))
		var enabled_flag := true
		if rec.has("enabled"):
			enabled_flag = rec.get("enabled") == true
		if enabled_flag and not _skipped.has(mod_id):
			enabled_set[mod_id] = true
	# Folders not listed stay disabled.


static func _reject_load_order_file(reason: String) -> void:
	_note(reason)
	_add_load_order_issue(-1, reason)


static func _add_load_order_issue(index: int, reason: String) -> void:
	_load_order_issues.append({"index": index, "reason": reason})
	if index >= 0:
		_note("ModManager: skipped load_order row %s: %s" % [str(index), reason])


static func _found_json(value: Variant) -> String:
	var vt := typeof(value)
	match vt:
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "boolean %s" % str(value)
		TYPE_INT:
			return "integer %s" % str(value)
		TYPE_FLOAT:
			return "number %s" % str(value)
		TYPE_STRING:
			return "string %s" % JSON.stringify(value)
		TYPE_ARRAY:
			return "array"
		TYPE_DICTIONARY:
			return "object"
	return "value"


static func _order_enabled(
	order_ids: PackedStringArray,
	enabled_set: Dictionary,
	discovered: Dictionary,
) -> PackedStringArray:
	var wanted: PackedStringArray = PackedStringArray()
	for mod_id in order_ids:
		if enabled_set.has(mod_id):
			wanted.append(mod_id)
	var by_id: Dictionary = {}
	for mod_id in wanted:
		if discovered.has(mod_id):
			by_id[mod_id] = discovered[mod_id]
	# Skip cycle members only. Do not reorder: the listed order is priority
	# (top of the list wins overlapping fields).
	var cycle_ids := _cycle_members(wanted, by_id)
	if not cycle_ids.is_empty():
		var reason := "load-order cycle: %s" % ", ".join(cycle_ids)
		for mod_id in cycle_ids:
			_skip_mod(mod_id, reason)
	var out: PackedStringArray = PackedStringArray()
	for mod_id in wanted:
		if _index_of(cycle_ids, mod_id) < 0:
			out.append(mod_id)
	return out


static func _cycle_members(wanted: PackedStringArray, by_id: Dictionary) -> PackedStringArray:
	var indeg: Dictionary = {}
	var adj: Dictionary = {} # id -> Array of dependents
	for mod_id in wanted:
		indeg[mod_id] = 0
		adj[mod_id] = []
	for mod_id in wanted:
		if not by_id.has(mod_id):
			continue
		var man: Dictionary = (by_id[mod_id] as Dictionary).get("manifest", {})
		var afters: Array = _string_list(man.get("load_after", []))
		afters.append_array(_string_list(man.get("dependencies", [])))
		for dep in afters:
			var dep_id := str(dep)
			if not indeg.has(dep_id):
				continue
			(adj[dep_id] as Array).append(mod_id)
			indeg[mod_id] = int(indeg[mod_id]) + 1
	var queue: PackedStringArray = PackedStringArray()
	for mod_id in wanted:
		if int(indeg.get(mod_id, 0)) == 0:
			queue.append(mod_id)
	var resolved: PackedStringArray = PackedStringArray()
	while not queue.is_empty():
		var n := queue[0]
		queue.remove_at(0)
		resolved.append(n)
		for nxt in adj.get(n, []) as Array:
			var nxt_id := str(nxt)
			indeg[nxt_id] = int(indeg[nxt_id]) - 1
			if int(indeg[nxt_id]) == 0:
				queue.append(nxt_id)
	var cycle_ids: PackedStringArray = PackedStringArray()
	if resolved.size() != wanted.size():
		for mod_id in wanted:
			if _index_of(resolved, mod_id) < 0:
				cycle_ids.append(mod_id)
	return cycle_ids


static func _missing_dependency(
	_mod_id: String,
	manifest: Dictionary,
	enabled_set: Dictionary,
	discovered: Dictionary,
) -> String:
	var deps := _string_list(manifest.get("dependencies", []))
	for dep in deps:
		var dep_id := str(dep)
		if not enabled_set.has(dep_id) or not discovered.has(dep_id) or _skipped.has(dep_id):
			return dep_id
	return ""


static func blocked_overlay_reason(res_path: String, overlay: Variant) -> String:
	var key := _normalize_res_path(res_path)
	var fname := key.get_file()
	for blocked in BLOCKED_LAYER_FILES:
		if fname == blocked:
			return "blocked overlay of province layer %s (province IDs are not moddable)" % fname
	if key.begins_with("res://data/scenarios/") and key.ends_with(".json"):
		if typeof(overlay) == TYPE_DICTIONARY and (overlay as Dictionary).has(ModMerge.OP_REPLACE):
			return "blocked root _replace on scenario file %s (would drop use_province_data_dir)" % key
		if _overlay_sets_data_dir(overlay):
			return "blocked change to use_province_data_dir in %s (would swap the province ID set)" % key
	return ""


static func _overlay_sets_data_dir(overlay: Variant) -> bool:
	if typeof(overlay) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = overlay
	if d.has(DATA_DIR_FIELD):
		return true
	if d.has(ModMerge.OP_REPLACE) and typeof(d[ModMerge.OP_REPLACE]) == TYPE_DICTIONARY:
		return (d[ModMerge.OP_REPLACE] as Dictionary).has(DATA_DIR_FIELD)
	return false


static func _sorted_child_names(dir: DirAccess) -> PackedStringArray:
	var names := PackedStringArray()
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if not name.begins_with("."):
			names.append(name)
		name = dir.get_next()
	dir.list_dir_end()
	names.sort()
	return names


## Public for tests. True when `user_path` (user:// or absolute) resolves, after
## following DirAccess symlinks, to a location inside user://mods. No OS.execute.
static func path_inside_user_mods(user_path: String) -> bool:
	return _path_inside_jail(user_path)


static func _path_inside_jail(user_path: String) -> bool:
	return _jail_skip_reason(user_path).is_empty()


## Empty = inside the jail. Otherwise a skip reason (broken vs outside).
static func _jail_skip_reason(user_path: String) -> String:
	var jail_res: Dictionary = _resolve_path(_to_abs(USER_MODS_DIR), 0)
	var jail := str(jail_res.get("resolved", ""))
	if jail.is_empty():
		jail = _normalize_abs(_to_abs(USER_MODS_DIR))
	if jail.is_empty():
		return "symlink points outside user://mods"
	var res: Dictionary = _resolve_path(_to_abs(user_path), 0)
	if bool(res.get("broken", false)):
		return "broken symlink"
	var resolved := str(res.get("resolved", ""))
	if resolved.is_empty():
		return "symlink points outside user://mods"
	if _abs_under_jail(resolved, jail):
		return ""
	return "symlink points outside user://mods"


static func _abs_under_jail(resolved: String, jail: String) -> bool:
	var a := resolved
	var b := jail
	if OS.get_name() == "Windows":
		a = a.to_lower()
		b = b.to_lower()
	if a == b:
		return true
	var prefix := b if b.ends_with("/") else b + "/"
	return a.begins_with(prefix)


static func _to_abs(user_path: String) -> String:
	var p := user_path.replace("\\", "/").strip_edges()
	if p.begins_with("user://") or p.begins_with("res://"):
		return ProjectSettings.globalize_path(p).replace("\\", "/")
	return p


## Follow every path component. `depth` counts symlink hops only (not parents).
## `{ "resolved": String, "broken": bool }` — broken when a link target is missing.
static func _resolve_path(abs_path: String, depth: int) -> Dictionary:
	var empty := {"resolved": "", "broken": false}
	var normalized := _normalize_abs(abs_path)
	if normalized.is_empty():
		return empty
	var parent := normalized.get_base_dir()
	var fname := normalized.get_file()
	if fname.is_empty():
		return {"resolved": normalized, "broken": false}
	var parent_res: Dictionary = _resolve_path(parent, depth)
	if bool(parent_res.get("broken", false)):
		return parent_res
	var resolved_parent := str(parent_res.get("resolved", ""))
	if resolved_parent.is_empty():
		return empty
	var dir := DirAccess.open(resolved_parent)
	if dir == null:
		return empty
	if not dir.is_link(fname):
		var joined := resolved_parent.path_join(fname)
		return {"resolved": _normalize_abs(joined), "broken": false}
	if depth > JAIL_LINK_DEPTH:
		return empty
	var target := str(dir.read_link(fname)).strip_edges().replace("\\", "/")
	if target.is_empty():
		return {"resolved": "", "broken": true}
	var next_path := target
	if not _is_absolute_fs_path(target):
		next_path = resolved_parent.path_join(target)
	var next_norm := _normalize_abs(next_path)
	if next_norm.is_empty():
		return {"resolved": "", "broken": true}
	if _link_target_missing(next_norm):
		return {"resolved": "", "broken": true}
	return _resolve_path(next_norm, depth + 1)


static func _link_target_missing(abs_path: String) -> bool:
	var parent := abs_path.get_base_dir()
	var fname := abs_path.get_file()
	var dir := DirAccess.open(parent)
	if dir == null:
		return true
	if dir.is_link(fname):
		return false
	if FileAccess.file_exists(abs_path):
		return false
	if DirAccess.dir_exists_absolute(abs_path):
		return false
	return true


static func _is_absolute_fs_path(path: String) -> bool:
	if path.begins_with("/"):
		return true
	if path.length() >= 2 and path.substr(1, 1) == ":":
		return true
	return false


static func _normalize_abs(path: String) -> String:
	var p := path.replace("\\", "/").strip_edges()
	if p.is_empty():
		return ""
	var parts: PackedStringArray = p.split("/")
	var out: PackedStringArray = PackedStringArray()
	for part in parts:
		if part == ".":
			continue
		if part == "":
			if out.is_empty():
				out.append("")
			continue
		if part == "..":
			if out.size() > 1:
				out.remove_at(out.size() - 1)
			elif out.size() == 1 and out[0] != "":
				out.remove_at(out.size() - 1)
			continue
		out.append(part)
	if out.is_empty():
		return ""
	if out.size() == 1 and out[0] == "":
		return "/"
	return "/".join(out)


static func _index_overlays(mod_id: String, root: String) -> void:
	var root_reason := _jail_skip_reason(root)
	if not root_reason.is_empty():
		_skip_mod(mod_id, root_reason)
		return
	var data_root := root.path_join("data")
	var root_dir := DirAccess.open(root)
	var data_is_link := root_dir != null and root_dir.is_link("data")
	var data_abs := ProjectSettings.globalize_path(data_root)
	if data_is_link or DirAccess.dir_exists_absolute(data_abs):
		var data_reason := _jail_skip_reason(data_root)
		if not data_reason.is_empty():
			_skip_mod(mod_id, data_reason)
			return
	if DirAccess.open(data_root) == null:
		return
	_walk_overlay_dir(mod_id, data_root, DATA_PREFIX)


static func _walk_overlay_dir(mod_id: String, abs_dir: String, res_prefix: String) -> void:
	if _skipped.has(mod_id):
		return
	var dir := DirAccess.open(abs_dir)
	if dir == null:
		return
	var names := _sorted_child_names(dir)
	for name in names:
		if _skipped.has(mod_id):
			return
		var child := abs_dir.path_join(name)
		var child_reason := _jail_skip_reason(child)
		if not child_reason.is_empty():
			_skip_mod(mod_id, child_reason)
			return
		var abs_child := ProjectSettings.globalize_path(child)
		if DirAccess.dir_exists_absolute(abs_child):
			_walk_overlay_dir(mod_id, child, res_prefix.path_join(name))
			continue
		if not name.ends_with(".json"):
			continue
		var res_path := _normalize_res_path(res_prefix.path_join(name))
		var overlay: Variant = _parse_json_file(child)
		if overlay == null:
			_skip_mod(mod_id, "invalid JSON in %s" % res_path)
			return
		var blocked := blocked_overlay_reason(res_path, overlay)
		if not blocked.is_empty():
			_skip_mod(mod_id, blocked)
			return
		if not FileAccess.file_exists(res_path):
			_skip_mod(mod_id, "unknown target file %s (no base file at that path)" % res_path)
			return
		var sid := ModSchema.schema_id_for_path(res_path)
		if sid.is_empty():
			_skip_mod(mod_id, "unknown target file %s (family not covered by the loader schema)" % res_path)
			return
		if overlay_check.is_valid():
			var err := str(overlay_check.call(mod_id, res_path, overlay))
			if not err.is_empty():
				_skip_mod(mod_id, err)
				return
		if not _overlays.has(res_path):
			_overlays[res_path] = []
		(_overlays[res_path] as Array).append({
			"mod_id": mod_id,
			"file_path": child,
		})


static func _parse_overlay_file(mod_id: String, path: String) -> Variant:
	var parsed: Variant = _parse_json_file(path)
	if parsed == null:
		return null
	return parsed


static func _parse_json_file(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return null
	var text := f.get_as_text()
	f.close()
	if text.strip_edges().is_empty():
		return null
	var json := JSON.new()
	if json.parse(text) != OK:
		return null
	return json.data


static func _skip_mod(mod_id: String, reason: String) -> void:
	_skipped[mod_id] = reason
	var msg := "ModManager: skipped mod '%s': %s" % [mod_id, reason]
	_note(msg)
	push_error(msg)


static func _skip_overlay(mod_id: String, res_path: String, reason: String) -> void:
	var msg := "ModManager: skipped overlay mod='%s' file='%s': %s" % [mod_id, res_path, reason]
	_note(msg)
	push_error(msg)


static func _note(msg: String) -> void:
	_notices.append(msg)
	print(msg)


static func _log_startup() -> void:
	if _logged:
		return
	_logged = true
	if _enabled_ids.is_empty():
		print("ModManager: no mods enabled (default)")
		return
	var parts: PackedStringArray = PackedStringArray()
	for mod_id in _enabled_ids:
		var man: Dictionary = _manifests.get(mod_id, {})
		var ver := str(man.get("version", "?"))
		var nm := str(man.get("name", mod_id))
		parts.append("%s %s (%s)" % [mod_id, ver, nm])
	print("ModManager: loaded %d mod(s) in order: %s" % [_enabled_ids.size(), ", ".join(parts)])
	for mod_id in _skipped.keys():
		print("ModManager: skipped %s — %s" % [str(mod_id), str(_skipped[mod_id])])
	for issue in _load_order_issues:
		if typeof(issue) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = issue
		print("ModManager: load_order issue row=%s — %s" % [str(rec.get("index", -1)), str(rec.get("reason", ""))])
	var files := _overlays.size()
	print("ModManager: %d overlay file(s) indexed" % files)


static func _ingest_conflict_choices(raw: Variant) -> void:
	_conflict_choices = {}
	if typeof(raw) != TYPE_DICTIONARY:
		return
	var d: Dictionary = raw
	for k in d.keys():
		if typeof(k) != TYPE_STRING:
			_note("ModManager: skipped conflict_choices entry with non-string key")
			continue
		var key := str(k).strip_edges()
		var chosen_v: Variant = d[k]
		if typeof(chosen_v) != TYPE_STRING or not is_valid_mod_id(chosen_v):
			_note("ModManager: skipped conflict_choices entry with invalid mod id")
			continue
		if key.is_empty():
			continue
		_conflict_choices[key] = str(chosen_v)


static func _rebuild_conflicts() -> void:
	_conflicts = []
	var by_key: Dictionary = {} # key -> { mods: PackedStringArray, raw: Dictionary, res_path, record, field }
	for res_path in _overlays.keys():
		var layers: Array = _overlays[res_path]
		for layer in layers:
			if typeof(layer) != TYPE_DICTIONARY:
				continue
			var rec: Dictionary = layer
			var mod_id := str(rec.get("mod_id", ""))
			if mod_id.is_empty() or _skipped.has(mod_id):
				continue
			if _index_of(_enabled_ids, mod_id) < 0:
				continue
			var overlay: Variant = _parse_overlay_file(mod_id, str(rec.get("file_path", "")))
			if overlay == null:
				continue
			var writes: Array = ModConflict.collect_writes(overlay)
			for w in writes:
				if typeof(w) != TYPE_DICTIONARY:
					continue
				var wr: Dictionary = w
				var record_id := str(wr.get("record", ""))
				var field := str(wr.get("field", ""))
				var ck := ModConflict.make_key(str(res_path), record_id, field)
				if not by_key.has(ck):
					by_key[ck] = {
						"key": ck,
						"label": ModConflict.label_for(str(res_path), record_id, field),
						"res_path": str(res_path),
						"record": record_id,
						"field": field,
						"raw": {},
					}
				var bucket: Dictionary = by_key[ck]
				var raw_map: Dictionary = bucket.get("raw", {})
				raw_map[mod_id] = wr.get("value", null)
				bucket["raw"] = raw_map
	for ck in by_key.keys():
		var bucket: Dictionary = by_key[ck]
		var raw_map: Dictionary = bucket.get("raw", {})
		if raw_map.size() < 2:
			continue
		var canons: Dictionary = {}
		for mid in raw_map.keys():
			canons[ModConflict.canon(raw_map[mid])] = true
		if canons.size() < 2:
			continue
		var mods_pri := PackedStringArray()
		for mod_id in _enabled_ids:
			if raw_map.has(mod_id):
				mods_pri.append(mod_id)
		if mods_pri.size() < 2:
			continue
		var summaries: Dictionary = {}
		for mid in mods_pri:
			summaries[mid] = ModConflict.value_summary(raw_map[mid])
		bucket["mods"] = mods_pri
		bucket["summaries"] = summaries
		bucket["raw"] = raw_map
		_conflicts.append(bucket)
	_conflicts.sort_custom(Callable(ModManager, "_conflict_less"))
	_resolve_conflict_winners()
	if _prune_stale_choices():
		_write_profile()


static func _resolve_conflict_winners() -> void:
	for i in range(_conflicts.size()):
		var row: Dictionary = _conflicts[i]
		var key := str(row.get("key", ""))
		var mods_pri: PackedStringArray = row.get("mods", PackedStringArray())
		var raw_map: Dictionary = row.get("raw", {})
		var winner := _pick_winner(key, mods_pri, raw_map)
		row["winner"] = winner
		_conflicts[i] = row


static func _conflict_less(a: Variant, b: Variant) -> bool:
	var da: Dictionary = a if typeof(a) == TYPE_DICTIONARY else {}
	var db: Dictionary = b if typeof(b) == TYPE_DICTIONARY else {}
	var ra := str(da.get("res_path", ""))
	var rb := str(db.get("res_path", ""))
	if ra != rb:
		return ra < rb
	return str(da.get("key", "")) < str(db.get("key", ""))


static func _pick_winner(key: String, mods_pri: PackedStringArray, raw_map: Dictionary) -> String:
	var choice := str(_conflict_choices.get(key, "")).strip_edges()
	if not choice.is_empty():
		if _index_of(_enabled_ids, choice) >= 0 and not _skipped.has(choice) and raw_map.has(choice) and _write_is_valid(raw_map[choice]):
			return choice
		# Installed-but-disabled: keep the choice, exclude from the effective winner, no warn.
		var installed_disabled := _installed_ids.has(choice) and (_index_of(_enabled_ids, choice) < 0 or _skipped.has(choice))
		if not installed_disabled:
			var gone_msg := "conflict choice for %s pointed at '%s' which is gone or disabled — falling back to top-of-list" % [key, choice]
			_fallback_log(choice, key, key, gone_msg)
	for mod_id in mods_pri:
		if _skipped.has(mod_id):
			continue
		if not raw_map.has(mod_id):
			continue
		if not _write_is_valid(raw_map[mod_id]):
			_fallback_log(mod_id, key, key, "invalid value — trying next")
			continue
		return mod_id
	return ""


static func _write_is_valid(value: Variant) -> bool:
	return value != null


## Drop choices whose mod is uninstalled or whose conflict no longer exists.
## Keep installed-but-disabled choices silently. Returns true if load_order.json must be rewritten.
static func _prune_stale_choices() -> bool:
	var live_keys: Dictionary = {}
	for row in _conflicts:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var ck := str((row as Dictionary).get("key", ""))
		if not ck.is_empty():
			live_keys[ck] = true
	var dirty := false
	var keys: Array = _conflict_choices.keys()
	for key_v in keys:
		var key := str(key_v)
		var mid := str(_conflict_choices[key_v]).strip_edges()
		var installed: bool = _installed_ids.has(mid)
		var enabled_now := _index_of(_enabled_ids, mid) >= 0 and not _skipped.has(mid)
		if not installed:
			_conflict_choices.erase(key_v)
			_note("ModManager: pruned stale conflict choice for %s (mod '%s' is not installed)" % [key, mid])
			push_warning("ModManager: pruned stale conflict choice for %s (mod '%s' is not installed)" % [key, mid])
			dirty = true
			continue
		if not live_keys.has(key) and enabled_now:
			_conflict_choices.erase(key_v)
			_note("ModManager: pruned stale conflict choice for %s (conflict no longer exists)" % key)
			push_warning("ModManager: pruned stale conflict choice for %s (conflict no longer exists)" % key)
			dirty = true
	return dirty


static func _apply_conflict_winners(res_path: String, merged: Variant) -> Variant:
	var out: Variant = merged
	for row in _conflicts:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		if str(rec.get("res_path", "")) != res_path:
			continue
		var winner := str(rec.get("winner", ""))
		var raw_map: Dictionary = rec.get("raw", {})
		if winner.is_empty() or not raw_map.has(winner):
			continue
		out = ModConflict.apply_leaf(out, str(rec.get("record", "")), str(rec.get("field", "")), raw_map[winner])
	return out


static func _write_profile() -> void:
	var path := USER_MODS_DIR.path_join(LOAD_ORDER_NAME)
	var rows: Array = _load_order_rows
	if rows.is_empty():
		for mod_id in _enabled_ids:
			rows.append({"id": mod_id, "enabled": true})
	var doc := {
		"mods": rows,
		"conflict_choices": _conflict_choices.duplicate(true),
	}
	DirAccess.make_dir_recursive_absolute(_abs_user_mods())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		push_warning("ModManager: could not write %s" % path)
		return
	f.store_string(JSON.stringify(doc, "\t"))
	f.close()


static func _fallback_log(mod_id: String, res_path: String, json_path: String, reason: String) -> void:
	var msg := "ModManager: fallback mod='%s' file='%s' path='%s': %s" % [mod_id, res_path, json_path, reason]
	_note(msg)
	push_warning(msg)


static func _abs_user_mods() -> String:
	return ProjectSettings.globalize_path(USER_MODS_DIR)


static func _normalize_res_path(path: String) -> String:
	return path.replace("\\", "/").strip_edges()


static func _string_list(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for item in raw as Array:
		var s := str(item).strip_edges()
		if not s.is_empty():
			out.append(s)
	return out


static func _index_of(ids: PackedStringArray, needle: String) -> int:
	for i in range(ids.size()):
		if ids[i] == needle:
			return i
	return -1
