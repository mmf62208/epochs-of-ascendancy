class_name ModConflict
extends RefCounted

## Field-level overlap map for MODS-PRIORITY-1.
## A conflict is the same file + record + field with two different values.
## Non-overlapping fields merge.

const KEY_CANDIDATES: PackedStringArray = ["id", "tag", "leader_id", "template_id"]


static func make_key(res_path: String, record_id: String, field: String) -> String:
	return "%s|%s|%s" % [res_path, record_id, field]


static func label_for(res_path: String, record_id: String, field: String) -> String:
	var file_name := res_path.get_file()
	if record_id.is_empty():
		return "%s · %s" % [file_name, field]
	return "%s · %s · %s" % [file_name, record_id, field]


static func value_summary(value: Variant) -> String:
	var s := JSON.stringify(value)
	if s.length() > 96:
		return s.substr(0, 93) + "..."
	return s


static func canon(value: Variant) -> String:
	return JSON.stringify(value)


## Array of { "record": String, "field": String, "value": Variant }.
static func collect_writes(overlay: Variant) -> Array:
	var out: Array = []
	_walk(overlay, "", "", out)
	return out


static func apply_leaf(root: Variant, record_id: String, field: String, value: Variant) -> Variant:
	if field.is_empty():
		return ModMerge._duplicate_value(value)
	var parts := field.split(".")
	return _set_path(root, parts, 0, record_id, value)


static func _walk(node: Variant, record_id: String, field: String, out: Array) -> void:
	if node == null:
		return
	if ModMerge.is_op_dict(node):
		_walk_ops(node as Dictionary, record_id, field, out)
		return
	if typeof(node) == TYPE_DICTIONARY:
		var d: Dictionary = node
		for k in d.keys():
			var ks := str(k)
			if ks.begins_with("_"):
				continue
			var child: Variant = d[k]
			var next_field := ks if field.is_empty() else "%s.%s" % [field, ks]
			# Recurse into every dict, including op-dicts (`_patch` / `_merge_by`),
			# so conflict keys are leaf paths (`file|record|a.b.c`) matching merge.
			_walk_child(child, record_id, next_field, out)
		return
	if typeof(node) == TYPE_ARRAY:
		_walk_array(node as Array, record_id, field, out)
		return
	if not field.is_empty() or not record_id.is_empty():
		out.append({"record": record_id, "field": field, "value": node})


static func _walk_child(child: Variant, record_id: String, next_field: String, out: Array) -> void:
	if typeof(child) == TYPE_DICTIONARY:
		_walk(child, record_id, next_field, out)
	elif typeof(child) == TYPE_ARRAY:
		_walk_array(child as Array, record_id, next_field, out)
	else:
		out.append({"record": record_id, "field": next_field, "value": child})


static func _walk_array(arr: Array, record_id: String, field: String, out: Array) -> void:
	# Whole-array replace is one field (last writer / top-of-list).
	out.append({"record": record_id, "field": field, "value": arr})


static func _walk_ops(ops: Dictionary, record_id: String, field: String, out: Array) -> void:
	if ops.has(ModMerge.OP_REPLACE):
		_walk(ops[ModMerge.OP_REPLACE], record_id, field, out)
		return
	var merge_by := str(ops.get(ModMerge.OP_MERGE_BY, "")).strip_edges()
	if ops.has(ModMerge.OP_PATCH):
		_walk_patch_items(ops[ModMerge.OP_PATCH], merge_by, record_id, field, out)
	if ops.has(ModMerge.OP_APPEND):
		_walk_patch_items(ops[ModMerge.OP_APPEND], merge_by, record_id, field, out)
	if ops.has(ModMerge.OP_REMOVE):
		out.append({"record": record_id, "field": field if not field.is_empty() else "_remove", "value": ops[ModMerge.OP_REMOVE]})


static func _walk_patch_items(spec: Variant, merge_by: String, record_id: String, field: String, out: Array) -> void:
	var items: Array = spec as Array if typeof(spec) == TYPE_ARRAY else [spec]
	for item in items:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = item
		var rec := _item_key(d, merge_by)
		if rec.is_empty():
			rec = record_id
		for k in d.keys():
			var ks := str(k)
			if ks.begins_with("_"):
				continue
			if ks == merge_by:
				continue
			var is_key := false
			for cand in KEY_CANDIDATES:
				if ks == cand:
					is_key = true
					break
			if is_key and (merge_by.is_empty() or ks == merge_by):
				continue
			var next_field := ks if field.is_empty() else "%s.%s" % [field, ks]
			var child: Variant = d[k]
			_walk_child(child, rec, next_field, out)


static func _item_key(item: Dictionary, merge_by: String) -> String:
	if not merge_by.is_empty() and item.has(merge_by):
		return str(item[merge_by])
	for cand in KEY_CANDIDATES:
		if item.has(cand):
			return str(item[cand])
	return ""


static func _set_path(node: Variant, parts: PackedStringArray, idx: int, record_id: String, value: Variant) -> Variant:
	if idx >= parts.size():
		return ModMerge._duplicate_value(value)
	if typeof(node) == TYPE_ARRAY:
		var arr: Array = (node as Array).duplicate(true)
		var at := _find_record_index(arr, record_id)
		if at < 0:
			return arr
		arr[at] = _set_path(arr[at], parts, idx, "", value)
		return arr
	var part := parts[idx]
	if typeof(node) != TYPE_DICTIONARY:
		return ModMerge._duplicate_value(value)
	var d: Dictionary = (node as Dictionary).duplicate(true)
	if idx == parts.size() - 1:
		d[part] = ModMerge._duplicate_value(value)
		return d
	var child: Variant = d.get(part, {})
	d[part] = _set_path(child, parts, idx + 1, record_id, value)
	return d


static func _find_record_index(arr: Array, rec: String) -> int:
	if rec.is_empty():
		return -1
	for i in range(arr.size()):
		var row: Variant = arr[i]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = row
		for cand in KEY_CANDIDATES:
			if d.has(cand) and str(d[cand]) == rec:
				return i
		if d.has(rec):
			return i
	return -1
