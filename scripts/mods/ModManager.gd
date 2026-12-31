class_name ModManager
extends RefCounted

## Discovers mods under user://mods/, reads load_order.json, and layers
## JSON overlays onto base data. Bundled res://mods/ is never loaded.
## Fast path: missing user://mods or no enabled entries → has_enabled_mods() is false.

const USER_MODS_DIR := "user://mods/"
const LOAD_ORDER_NAME := "load_order.json"
const MANIFEST_NAME := "mod.json"
const DATA_PREFIX := "res://data/"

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
	overlay_check = Callable()
	skip_mod_on_overlay_error = false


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
	ModSchema.bind_to_mod_manager()
	if not DirAccess.dir_exists_absolute(_abs_user_mods()):
		_log_startup()
		return
	_scan_and_resolve()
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


static func emit_player_notices() -> void:
	ensure_scanned()
	if _skipped.is_empty():
		return
	var parts: PackedStringArray = PackedStringArray()
	for k in _skipped.keys():
		parts.append("%s — %s" % [str(k), str(_skipped[k])])
	var body := "\n".join(parts)
	print("ModManager: player notice: %s" % body)
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var ui := tree.root.get_node_or_null("LeaderEventUI")
	if ui == null:
		return
	var first_id := str(_skipped.keys()[0])
	if ui.has_method("show_toast"):
		ui.call("show_toast", "Mod skipped: %s" % first_id, 10.0, true)
	if ui.has_method("post_news"):
		ui.call("post_news", "Broken mod skipped", body, "crisis", true)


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
	var applied: PackedStringArray = PackedStringArray()
	for layer in layers:
		if typeof(layer) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = layer
		var mod_id := str(rec.get("mod_id", ""))
		if mod_id.is_empty() or _skipped.has(mod_id):
			continue
		var overlay_path := str(rec.get("file_path", ""))
		var overlay: Variant = _parse_overlay_file(mod_id, overlay_path)
		if overlay == null:
			_skip_overlay(mod_id, key, "invalid JSON")
			if skip_mod_on_overlay_error:
				_skip_mod(mod_id, "invalid JSON in %s" % key)
			continue
		if overlay_check.is_valid():
			var err := str(overlay_check.call(mod_id, key, overlay))
			if not err.is_empty():
				_skip_overlay(mod_id, key, err)
				if skip_mod_on_overlay_error:
					_skip_mod(mod_id, err)
				continue
		merged = ModMerge.merge(merged, overlay)
		applied.append(mod_id)
	if not applied.is_empty():
		_file_touches[key] = applied
	return merged


static func _scan_and_resolve() -> void:
	var discovered: Dictionary = {}
	_discover_mod_folders(discovered)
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
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		if dir.current_is_dir():
			var root := USER_MODS_DIR.path_join(name)
			var manifest_path := root.path_join(MANIFEST_NAME)
			if not FileAccess.file_exists(manifest_path):
				_note("Mod folder '%s' has no mod.json — ignored" % name)
				name = dir.get_next()
				continue
			var manifest: Variant = _parse_json_file(manifest_path)
			if typeof(manifest) != TYPE_DICTIONARY:
				_skip_mod(name, "mod.json is not a JSON object")
				name = dir.get_next()
				continue
			var man: Dictionary = manifest
			var man_err := ModSchema.validate(man, ModSchema.load_schema("mod_manifest"), "mod.json", false, ModSchema.load_schema("mod_manifest"))
			if not man_err.is_empty():
				_skip_mod(name, "missing manifest fields: %s" % man_err)
				name = dir.get_next()
				continue
			var mod_id := str(man.get("id", "")).strip_edges()
			if mod_id.is_empty():
				_skip_mod(name, "mod.json missing id")
				name = dir.get_next()
				continue
			if str(man.get("name", "")).strip_edges().is_empty() or str(man.get("version", "")).strip_edges().is_empty():
				_skip_mod(mod_id, "mod.json missing name or version")
				name = dir.get_next()
				continue
			discovered[mod_id] = {"root": root, "manifest": man, "folder": name}
		name = dir.get_next()
	dir.list_dir_end()


static func _read_load_order(order_ids: PackedStringArray, enabled_set: Dictionary, discovered: Dictionary) -> void:
	var path := USER_MODS_DIR.path_join(LOAD_ORDER_NAME)
	if not FileAccess.file_exists(path):
		# Default: nothing enabled even if folders exist.
		return
	var parsed: Variant = _parse_json_file(path)
	if parsed == null:
		_note("load_order.json is invalid JSON — no mods enabled")
		return
	if typeof(parsed) != TYPE_DICTIONARY:
		_note("load_order.json is not a JSON object — no mods enabled")
		return
	var doc: Dictionary = parsed
	var rows: Variant = doc.get("mods", [])
	if typeof(rows) != TYPE_ARRAY:
		_note("load_order.json 'mods' is not an array — no mods enabled")
		return
	for row in rows as Array:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		var mod_id := str(rec.get("id", "")).strip_edges()
		if mod_id.is_empty():
			continue
		order_ids.append(mod_id)
		if bool(rec.get("enabled", true)):
			enabled_set[mod_id] = true
	# Folders not listed stay disabled.
	for mod_id in discovered.keys():
		if not enabled_set.has(str(mod_id)):
			pass


static func _order_enabled(
	order_ids: PackedStringArray,
	enabled_set: Dictionary,
	discovered: Dictionary,
) -> PackedStringArray:
	var wanted: PackedStringArray = PackedStringArray()
	for mod_id in order_ids:
		if enabled_set.has(mod_id):
			wanted.append(mod_id)
	# load_after: stable insertion so listed A then B stays unless load_after requires B first.
	var by_id: Dictionary = {}
	for mod_id in wanted:
		if discovered.has(mod_id):
			by_id[mod_id] = discovered[mod_id]
	var sorted_ids: PackedStringArray = _topo_sort(wanted, by_id)
	return sorted_ids


static func _topo_sort(wanted: PackedStringArray, by_id: Dictionary) -> PackedStringArray:
	var indeg: Dictionary = {}
	var adj: Dictionary = {}
	for mod_id in wanted:
		indeg[mod_id] = 0
		adj[mod_id] = PackedStringArray()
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
			# dep must come before mod_id
			(adj[dep_id] as PackedStringArray).append(mod_id)
			indeg[mod_id] = int(indeg[mod_id]) + 1
	var queue: PackedStringArray = PackedStringArray()
	for mod_id in wanted:
		if int(indeg.get(mod_id, 0)) == 0:
			queue.append(mod_id)
	var out: PackedStringArray = PackedStringArray()
	while not queue.is_empty():
		var n := queue[0]
		queue.remove_at(0)
		out.append(n)
		for nxt in adj.get(n, PackedStringArray()) as PackedStringArray:
			indeg[nxt] = int(indeg[nxt]) - 1
			if int(indeg[nxt]) == 0:
				queue.append(nxt)
	if out.size() != wanted.size():
		var cycle_ids: PackedStringArray = PackedStringArray()
		for mod_id in wanted:
			if _index_of(out, mod_id) < 0:
				cycle_ids.append(mod_id)
		var reason := "load-order cycle: %s" % ", ".join(cycle_ids)
		for mod_id in cycle_ids:
			_skip_mod(mod_id, reason)
	return out


static func _missing_dependency(
	mod_id: String,
	manifest: Dictionary,
	enabled_set: Dictionary,
	discovered: Dictionary,
) -> String:
	var deps := _string_list(manifest.get("dependencies", []))
	for dep in deps:
		var dep_id := str(dep)
		if not enabled_set.has(dep_id) or not discovered.has(dep_id):
			return dep_id
	return ""


static func _index_overlays(mod_id: String, root: String) -> void:
	var data_root := root.path_join("data")
	if DirAccess.open(data_root) == null:
		return
	_walk_overlay_dir(mod_id, data_root, DATA_PREFIX)


static func _walk_overlay_dir(mod_id: String, abs_dir: String, res_prefix: String) -> void:
	var dir := DirAccess.open(abs_dir)
	if dir == null:
		return
	dir.list_dir_begin()
	var name := dir.get_next()
	while name != "":
		if name.begins_with("."):
			name = dir.get_next()
			continue
		var child := abs_dir.path_join(name)
		if dir.current_is_dir():
			_walk_overlay_dir(mod_id, child, res_prefix.path_join(name))
		elif name.ends_with(".json"):
			var res_path := _normalize_res_path(res_prefix.path_join(name))
			if _skipped.has(mod_id):
				name = dir.get_next()
				continue
			if not FileAccess.file_exists(res_path):
				_skip_mod(mod_id, "unknown target file %s (no base file at that path)" % res_path)
				name = dir.get_next()
				continue
			var sid := ModSchema.schema_id_for_path(res_path)
			if sid.is_empty():
				_skip_mod(mod_id, "unknown target file %s (family not covered by the loader schema)" % res_path)
				name = dir.get_next()
				continue
			var overlay: Variant = _parse_json_file(child)
			if overlay == null:
				_skip_mod(mod_id, "invalid JSON in %s" % res_path)
				name = dir.get_next()
				continue
			if overlay_check.is_valid():
				var err := str(overlay_check.call(mod_id, res_path, overlay))
				if not err.is_empty():
					_skip_mod(mod_id, err)
					name = dir.get_next()
					continue
			if not _overlays.has(res_path):
				_overlays[res_path] = []
			(_overlays[res_path] as Array).append({
				"mod_id": mod_id,
				"file_path": child,
			})
		name = dir.get_next()
	dir.list_dir_end()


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
	var files := _overlays.size()
	print("ModManager: %d overlay file(s) indexed" % files)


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
