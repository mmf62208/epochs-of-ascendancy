class_name ModSchema
extends RefCounted

## Compact JSON Schema subset for EOA data families. No extra dependencies.
## Overlay mode: required keys are not enforced (partial patches); op-dicts
## (`_replace` / `_append` / `_remove` / `_patch` / `_merge_by`) are allowed
## where an object or array is expected. Base mode enforces `required`.

const SCHEMA_DIR := "res://data/schemas/"

static var _cache: Dictionary = {} # id -> Dictionary schema


static func reset_for_test() -> void:
	_cache.clear()


static func bind_to_mod_manager() -> void:
	ModManager.overlay_check = Callable(ModSchema, "check_overlay")
	ModManager.skip_mod_on_overlay_error = true


static func schema_id_for_path(res_path: String) -> String:
	var p := res_path.replace("\\", "/")
	if p.ends_with("/mod.json"):
		return "mod_manifest"
	if p.ends_with("/load_order.json"):
		return "load_order"
	if p.begins_with("res://data/nations/"):
		return "nations"
	if p.begins_with("res://data/decisions/"):
		return "decisions"
	if p.begins_with("res://data/agents/"):
		return "missions"
	if p.begins_with("res://data/national/"):
		return "spirits"
	if p.begins_with("res://data/modules/"):
		return "module"
	if p.begins_with("res://data/unit_templates/"):
		return "unit_template"
	if p.begins_with("res://data/technology/starting/"):
		return "technology_starting"
	if p.begins_with("res://data/technology/"):
		return "technology_tree"
	if p.begins_with("res://data/production/"):
		return "production"
	if p == "res://data/combat/combat_rules.json":
		return "combat_rules"
	if p.begins_with("res://data/scenarios/"):
		if p.ends_with("campaign_rules_1936.json"):
			return "campaign_rules"
		return "scenario"
	if p.begins_with("res://data/leaders/"):
		if p.ends_with("traits.json") or p.ends_with("leader_traits.json"):
			return "leader_traits"
		if p.ends_with("doctrine_training_paths.json"):
			return "doctrine_paths"
		return "leaders"
	return ""


static func check_overlay(_mod_id: String, res_path: String, overlay: Variant) -> String:
	var sid := schema_id_for_path(res_path)
	if sid.is_empty():
		return "unknown target file %s (no schema for this path; family not covered)" % res_path
	var schema := load_schema(sid)
	if schema.is_empty():
		return "missing schema '%s' for %s" % [sid, res_path]
	var err := validate(overlay, schema, "$", true, schema)
	if not err.is_empty():
		return err
	# Keyless / non-object / ambiguous _patch: merge against the base file (not
	# load_variant) and treat warnings as validation errors that skip the mod.
	var base: Variant = JsonDataLoader.parse_file(res_path, false)
	if base == null:
		return ""
	ModMerge.clear_patch_warnings()
	var merged: Variant = ModMerge.merge(base, overlay)
	var warns := ModMerge.patch_warnings()
	if not warns.is_empty():
		return "mod '%s' file '%s': %s" % [_mod_id, res_path, warns[0]]
	# COMBAT-RULES-MOD-1: an operator on a scalar (e.g. _append on a number) passes
	# the overlay check but changes the merged type. Reject that for combat rules.
	if sid == "combat_rules":
		var merged_err := validate(merged, schema, "$", false, schema)
		if not merged_err.is_empty():
			return "mod %s file %s: %s" % [_mod_id, res_path, merged_err]
	return ""


static func covered_roots() -> PackedStringArray:
	return PackedStringArray([
		"res://data/nations",
		"res://data/scenarios",
		"res://data/technology",
		"res://data/modules",
		"res://data/unit_templates",
		"res://data/leaders",
		"res://data/decisions",
		"res://data/production",
		"res://data/combat",
		"res://data/agents",
		"res://data/national",
	])


static func validate_all_base_files() -> PackedStringArray:
	var errors := PackedStringArray()
	for root in covered_roots():
		_walk_base_dir(root, errors)
	return errors


static func _walk_base_dir(abs_dir: String, errors: PackedStringArray) -> void:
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
			_walk_base_dir(child, errors)
		elif name.ends_with(".json") and not (".example." in name):
			var sid := schema_id_for_path(child)
			if sid.is_empty():
				name = dir.get_next()
				continue
			var parsed: Variant = JsonDataLoader.parse_file(child, false)
			if parsed == null:
				errors.append("%s: failed to parse base JSON" % child)
			else:
				var err := validate_base(child, parsed)
				if not err.is_empty():
					errors.append("%s: %s" % [child, err])
		name = dir.get_next()
	dir.list_dir_end()


static func validate_base(res_path: String, value: Variant) -> String:
	var sid := schema_id_for_path(res_path)
	if sid.is_empty():
		return "unknown target file %s" % res_path
	var schema := load_schema(sid)
	if schema.is_empty():
		return "missing schema '%s'" % sid
	return validate(value, schema, "$", false, schema)


static func load_schema(schema_id: String) -> Dictionary:
	if _cache.has(schema_id):
		return _cache[schema_id] as Dictionary
	var path := SCHEMA_DIR.path_join("%s.json" % schema_id)
	if not FileAccess.file_exists(path):
		_cache[schema_id] = {}
		return {}
	var text := FileAccess.get_file_as_string(path)
	var json := JSON.new()
	if json.parse(text) != OK or typeof(json.data) != TYPE_DICTIONARY:
		push_error("ModSchema: failed to parse %s" % path)
		_cache[schema_id] = {}
		return {}
	_cache[schema_id] = json.data
	return json.data as Dictionary


static func validate(
	value: Variant,
	schema: Dictionary,
	json_path: String,
	overlay_mode: bool,
	root: Dictionary,
) -> String:
	schema = _resolve_ref(schema, root)
	if overlay_mode and ModMerge.is_op_dict(value):
		return _validate_op_dict(value as Dictionary, schema, json_path, overlay_mode, root)

	var type_err := _check_type(value, schema, json_path)
	if not type_err.is_empty():
		return type_err

	if schema.has("enum") and typeof(schema["enum"]) == TYPE_ARRAY:
		if not _enum_ok(value, schema["enum"]):
			return "%s: expected one of %s, found %s" % [json_path, str(schema["enum"]), _found(value)]

	if typeof(value) == TYPE_DICTIONARY:
		return _validate_object(value as Dictionary, schema, json_path, overlay_mode, root)
	if typeof(value) == TYPE_ARRAY:
		return _validate_array(value as Array, schema, json_path, overlay_mode, root)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return _validate_number(value, schema, json_path)
	return ""


static func _validate_object(
	obj: Dictionary,
	schema: Dictionary,
	json_path: String,
	overlay_mode: bool,
	root: Dictionary,
) -> String:
	var props: Dictionary = schema.get("properties", {}) if typeof(schema.get("properties", {})) == TYPE_DICTIONARY else {}
	if not overlay_mode and schema.has("required") and typeof(schema["required"]) == TYPE_ARRAY:
		for req in schema["required"] as Array:
			var key := str(req)
			if not obj.has(key):
				return "%s: missing required field '%s'" % [json_path, key]
	for key in obj.keys():
		var k := str(key)
		if k.begins_with("_"):
			continue
		var child_path := json_path + "." + k if json_path != "$" else "$." + k
		if json_path == "$":
			child_path = "$." + k
		if props.has(k) and typeof(props[k]) == TYPE_DICTIONARY:
			var pschema: Dictionary = props[k]
			if overlay_mode and bool(pschema.get("x-mod-forbidden", false)):
				return "%s: mods cannot change %s (would swap the province ID set)" % [child_path, k]
			var err := validate(obj[key], pschema, child_path, overlay_mode, root)
			if not err.is_empty():
				return err
			continue
		var addl: Variant = schema.get("additionalProperties", true)
		if typeof(addl) == TYPE_BOOL:
			if addl == false:
				return "%s: unexpected field '%s'" % [json_path, k]
		elif typeof(addl) == TYPE_DICTIONARY:
			var err2 := validate(obj[key], addl as Dictionary, child_path, overlay_mode, root)
			if not err2.is_empty():
				return err2
	return ""


static func _validate_array(
	arr: Array,
	schema: Dictionary,
	json_path: String,
	overlay_mode: bool,
	root: Dictionary,
) -> String:
	if not schema.has("items"):
		return ""
	var items_schema: Variant = schema["items"]
	if typeof(items_schema) != TYPE_DICTIONARY:
		return ""
	for i in range(arr.size()):
		var err := validate(arr[i], items_schema as Dictionary, "%s[%d]" % [json_path, i], overlay_mode, root)
		if not err.is_empty():
			return err
	return ""


static func _validate_number(value: Variant, schema: Dictionary, json_path: String) -> String:
	var n := float(value)
	if schema.has("minimum") and n < float(schema["minimum"]):
		return "%s: expected >= %s, found %s" % [json_path, str(schema["minimum"]), str(value)]
	if schema.has("maximum") and n > float(schema["maximum"]):
		return "%s: expected <= %s, found %s" % [json_path, str(schema["maximum"]), str(value)]
	return ""


static func _validate_op_dict(
	ops: Dictionary,
	schema: Dictionary,
	json_path: String,
	overlay_mode: bool,
	root: Dictionary,
) -> String:
	if ops.has(ModMerge.OP_REPLACE):
		return validate(ops[ModMerge.OP_REPLACE], schema, json_path + "._replace", overlay_mode, root)
	var want := str(schema.get("type", ""))
	var object_like := want == "object" or (
		want.is_empty() and schema.has("properties") and not schema.has("items")
	)
	if object_like:
		for op_key in [ModMerge.OP_APPEND, ModMerge.OP_PATCH, ModMerge.OP_REMOVE]:
			if ops.has(op_key):
				return "%s: operator %s is not allowed on object (would change type to array)" % [json_path, op_key]
	var items_schema: Dictionary = {}
	var items_raw: Variant = schema.get("items", null)
	if typeof(items_raw) == TYPE_DICTIONARY:
		items_schema = items_raw as Dictionary
	for op_key in [ModMerge.OP_APPEND, ModMerge.OP_PATCH]:
		if not ops.has(op_key):
			continue
		var spec: Variant = ops[op_key]
		var list: Array = spec as Array if typeof(spec) == TYPE_ARRAY else [spec]
		if not items_schema.is_empty():
			for i in range(list.size()):
				var err := validate(list[i], items_schema, "%s.%s[%d]" % [json_path, op_key, i], overlay_mode, root)
				if not err.is_empty():
					return err
	if ops.has(ModMerge.OP_MERGE_BY) and typeof(ops[ModMerge.OP_MERGE_BY]) != TYPE_STRING:
		return "%s._merge_by: expected string, found %s" % [json_path, _found(ops[ModMerge.OP_MERGE_BY])]
	return ""


static func _check_type(value: Variant, schema: Dictionary, json_path: String) -> String:
	if not schema.has("type"):
		return ""
	var want: Variant = schema["type"]
	var types: Array = want as Array if typeof(want) == TYPE_ARRAY else [want]
	for t in types:
		if _type_matches(value, str(t)):
			return ""
	return "%s: expected %s, found %s" % [json_path, str(want), _found(value)]


static func _type_matches(value: Variant, want: String) -> bool:
	var vt := typeof(value)
	match want:
		"object":
			return vt == TYPE_DICTIONARY
		"array":
			return vt == TYPE_ARRAY
		"string":
			return vt == TYPE_STRING
		"boolean":
			return vt == TYPE_BOOL
		"null":
			return vt == TYPE_NIL
		"integer":
			if vt == TYPE_INT:
				return true
			if vt == TYPE_FLOAT:
				return is_equal_approx(float(value), roundf(float(value)))
			return false
		"number":
			return vt == TYPE_INT or vt == TYPE_FLOAT
	return true


static func _found(value: Variant) -> String:
	var tn := _type_name(typeof(value))
	if typeof(value) == TYPE_STRING:
		return "string %s" % JSON.stringify(value)
	if typeof(value) == TYPE_BOOL:
		return "boolean %s" % str(value)
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		return "%s %s" % [tn, str(value)]
	return tn


static func _type_name(vt: int) -> String:
	match vt:
		TYPE_NIL:
			return "null"
		TYPE_BOOL:
			return "boolean"
		TYPE_INT:
			return "integer"
		TYPE_FLOAT:
			return "number"
		TYPE_STRING:
			return "string"
		TYPE_DICTIONARY:
			return "object"
		TYPE_ARRAY:
			return "array"
	return "type_%d" % vt


static func _enum_ok(value: Variant, options: Array) -> bool:
	for opt in options:
		if typeof(opt) == typeof(value) and opt == value:
			return true
		if str(opt) == str(value):
			return true
	return false


static func _resolve_ref(schema: Dictionary, root: Dictionary) -> Dictionary:
	if not schema.has("$ref"):
		return schema
	var ref := str(schema["$ref"])
	if not ref.begins_with("#/$defs/"):
		return schema
	var name := ref.substr(8)
	var defs: Variant = root.get("$defs", {})
	if typeof(defs) != TYPE_DICTIONARY:
		return schema
	var found: Variant = (defs as Dictionary).get(name, {})
	if typeof(found) != TYPE_DICTIONARY:
		return schema
	return found as Dictionary
