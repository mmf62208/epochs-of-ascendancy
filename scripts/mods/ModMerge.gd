class_name ModMerge
extends RefCounted

## JSON overlay merge for EOA mods.
## Objects deep-merge. Arrays replace unless the overlay is an op-dict.
## Op keys: _replace, _remove, _append, _merge_by, _patch.

const OP_REPLACE := "_replace"
const OP_REMOVE := "_remove"
const OP_APPEND := "_append"
const OP_MERGE_BY := "_merge_by"
const OP_PATCH := "_patch"

const KEY_CANDIDATES: PackedStringArray = ["id", "tag", "leader_id", "template_id"]

## Filled during merge() for _patch items that were dropped (keyless, non-object,
## or keys that match different existing rows). ModManager logs these with mod+file.
static var _patch_warnings: Array = []


static func clear_patch_warnings() -> void:
	_patch_warnings = []


static func patch_warnings() -> PackedStringArray:
	var out := PackedStringArray()
	for w in _patch_warnings:
		out.append(str(w))
	return out


static func _note_patch(msg: String) -> void:
	_patch_warnings.append(msg)


static func is_op_dict(value: Variant) -> bool:
	if typeof(value) != TYPE_DICTIONARY:
		return false
	var d: Dictionary = value
	return (
		d.has(OP_REPLACE)
		or d.has(OP_REMOVE)
		or d.has(OP_APPEND)
		or d.has(OP_MERGE_BY)
		or d.has(OP_PATCH)
	)


static func merge(base: Variant, overlay: Variant) -> Variant:
	if overlay == null:
		return base
	if is_op_dict(overlay):
		return _apply_ops(base, overlay as Dictionary)
	if typeof(overlay) == TYPE_DICTIONARY and typeof(base) == TYPE_DICTIONARY:
		return _deep_merge_dicts(base as Dictionary, overlay as Dictionary)
	# Arrays, scalars, type mismatch: last writer wins (replace).
	return _duplicate_value(overlay)


static func _deep_merge_dicts(base: Dictionary, overlay: Dictionary) -> Dictionary:
	var out: Dictionary = base.duplicate(true)
	for key in overlay.keys():
		var ov: Variant = overlay[key]
		if out.has(key):
			out[key] = merge(out[key], ov)
		else:
			out[key] = _duplicate_value(ov)
	return out


static func _apply_ops(base: Variant, ops: Dictionary) -> Variant:
	if ops.has(OP_REPLACE):
		return _duplicate_value(ops[OP_REPLACE])

	var merge_by := str(ops.get(OP_MERGE_BY, "")).strip_edges()
	var working: Variant = _duplicate_value(base)

	if ops.has(OP_REMOVE):
		working = _apply_remove(working, ops[OP_REMOVE], merge_by)

	if ops.has(OP_PATCH):
		working = _apply_upsert(working, ops[OP_PATCH], merge_by, false)

	if ops.has(OP_APPEND):
		working = _apply_upsert(working, ops[OP_APPEND], merge_by, true)

	return working


static func _apply_remove(base: Variant, spec: Variant, merge_by: String) -> Variant:
	if typeof(base) != TYPE_ARRAY:
		return base
	var src: Array = (base as Array).duplicate()
	var keys_to_drop: Dictionary = {}
	var values_to_drop: Array = []
	if typeof(spec) == TYPE_ARRAY:
		for item in spec as Array:
			if typeof(item) == TYPE_DICTIONARY:
				var k := _item_key(item as Dictionary, merge_by)
				if not k.is_empty():
					keys_to_drop[k] = true
				else:
					values_to_drop.append(item)
			else:
				keys_to_drop[str(item)] = true
				values_to_drop.append(item)
	else:
		keys_to_drop[str(spec)] = true
		values_to_drop.append(spec)

	var out: Array = []
	for item in src:
		var drop := false
		if typeof(item) == TYPE_DICTIONARY:
			var k2 := _item_key(item as Dictionary, merge_by)
			if not k2.is_empty() and keys_to_drop.has(k2):
				drop = true
		if not drop:
			for needle in values_to_drop:
				if typeof(item) == typeof(needle) and item == needle:
					drop = true
					break
		if not drop and typeof(item) != TYPE_DICTIONARY and keys_to_drop.has(str(item)):
			drop = true
		if not drop:
			out.append(item)
	return out


static func _apply_upsert(base: Variant, spec: Variant, merge_by: String, append_new: bool) -> Variant:
	var items: Array = spec as Array if typeof(spec) == TYPE_ARRAY else [spec]
	if typeof(base) != TYPE_ARRAY:
		var created: Array = []
		for item in items:
			created.append(_duplicate_value(item))
		return created
	var out: Array = (base as Array).duplicate()
	# _append without _merge_by: always append. _patch is keyed upsert only
	# (_merge_by or default id/tag/leader_id/template_id); items with no key are ignored.
	if merge_by.is_empty() and append_new:
		for item in items:
			out.append(_duplicate_value(item))
		return out

	if not append_new:
		for item in items:
			_patch_one(out, item, merge_by)
		return out

	var index_by_key: Dictionary = {}
	for i in range(out.size()):
		var row: Variant = out[i]
		if typeof(row) == TYPE_DICTIONARY:
			var k := _item_key(row as Dictionary, merge_by)
			if not k.is_empty():
				index_by_key[k] = i

	for item in items:
		if typeof(item) != TYPE_DICTIONARY:
			out.append(_duplicate_value(item))
			continue
		var d: Dictionary = item
		var key := _item_key(d, merge_by)
		if key.is_empty() or not index_by_key.has(key):
			if not key.is_empty():
				index_by_key[key] = out.size()
			out.append(_duplicate_value(d))
			continue
		var at: int = int(index_by_key[key])
		var existing: Variant = out[at]
		if typeof(existing) == TYPE_DICTIONARY:
			out[at] = _deep_merge_dicts(existing as Dictionary, d)
		else:
			out[at] = _duplicate_value(d)
	return out


static func _patch_one(out: Array, item: Variant, merge_by: String) -> void:
	if typeof(item) != TYPE_DICTIONARY:
		_note_patch("non-object _patch item dropped")
		return
	var d: Dictionary = item
	var matches := _indices_matching_patch(out, d, merge_by)
	if matches.size() > 1:
		_note_patch("ambiguous _patch keys match different entries; set _merge_by")
		return
	if matches.size() == 1:
		var at: int = matches[0]
		var existing: Variant = out[at]
		if typeof(existing) == TYPE_DICTIONARY:
			out[at] = _deep_merge_dicts(existing as Dictionary, d)
		else:
			out[at] = _duplicate_value(d)
		return
	var key := _item_key(d, merge_by)
	if key.is_empty():
		_note_patch("keyless _patch item dropped")
		return
	out.append(_duplicate_value(d))


static func _indices_matching_patch(arr: Array, item: Dictionary, merge_by: String) -> PackedInt32Array:
	var found := PackedInt32Array()
	var seen: Dictionary = {}
	var keys: PackedStringArray = PackedStringArray()
	if not merge_by.is_empty():
		if item.has(merge_by):
			keys.append(merge_by)
	else:
		for cand in KEY_CANDIDATES:
			if item.has(cand):
				keys.append(cand)
	if keys.is_empty():
		return found
	for cand in keys:
		var want := str(item[cand])
		for i in range(arr.size()):
			var row: Variant = arr[i]
			if typeof(row) != TYPE_DICTIONARY:
				continue
			var d: Dictionary = row
			if not d.has(cand):
				continue
			if str(d[cand]) != want:
				continue
			if seen.has(i):
				continue
			seen[i] = true
			found.append(i)
	return found


static func _item_key(item: Dictionary, merge_by: String) -> String:
	if not merge_by.is_empty() and item.has(merge_by):
		return str(item[merge_by])
	for cand in KEY_CANDIDATES:
		if item.has(cand):
			return str(item[cand])
	return ""


static func _duplicate_value(value: Variant) -> Variant:
	if typeof(value) == TYPE_DICTIONARY:
		return (value as Dictionary).duplicate(true)
	if typeof(value) == TYPE_ARRAY:
		return (value as Array).duplicate(true)
	return value
