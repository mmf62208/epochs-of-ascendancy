class_name ModUiCopy
extends RefCounted

## Player-facing labels for mod conflicts / notices. Raw file|record|path
## stays in the tooltip for modders.


static func humanize_token(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return ""
	var bits: PackedStringArray = PackedStringArray()
	for piece in s.replace("-", "_").split("_"):
		var w := str(piece).strip_edges()
		if w.is_empty():
			continue
		bits.append(w.to_lower())
	if bits.is_empty():
		return s
	return " ".join(bits)


static func humanize_path(path: String) -> String:
	var s := path.strip_edges()
	if s.is_empty():
		return ""
	var sections: PackedStringArray = PackedStringArray()
	for piece in s.replace("/", ".").split("."):
		var words := humanize_token(piece)
		if words.is_empty():
			continue
		sections.append(words)
	if sections.is_empty():
		return s
	var joined := ": ".join(sections)
	return joined.substr(0, 1).to_upper() + joined.substr(1)


static func file_label(res_path: String) -> String:
	var stem := res_path.get_file().get_basename()
	if stem.is_empty():
		stem = res_path.get_file()
	return humanize_path(stem)


static func field_label(field: String) -> String:
	return humanize_path(field)


static func player_conflict_label(res_path: String, record_id: String, field: String) -> String:
	var file_bit := file_label(res_path)
	var field_bit := field_label(field)
	if record_id.strip_edges().is_empty():
		return "%s · %s" % [file_bit, field_bit]
	return "%s · %s · %s" % [file_bit, record_id, field_bit]


static func player_label_from_key(key: String) -> String:
	var parts := key.split("|")
	if parts.size() >= 3:
		if parts[0] == "res://data/technology/research_rules.json" and str(parts[2]).begins_with("early.extra_cost_by_year."):
			var years := str(parts[2]).trim_prefix("early.extra_cost_by_year.").strip_edges()
			return "Research rules · Extra cost for researching %s early" % _years_phrase(years)
		return player_conflict_label(parts[0], parts[1], parts[2])
	if parts.size() == 2:
		return player_conflict_label(parts[0], "", parts[1])
	return humanize_path(key.get_file().get_basename()) if key.contains("/") else humanize_path(key)


static func _years_phrase(raw: String) -> String:
	var n := int(raw)
	return "%d year" % n if n == 1 else "%d years" % n


static func conflict_value_label(key: String, raw_value: String) -> String:
	if key.begins_with("res://data/technology/research_rules.json||early.extra_cost_by_year."):
		var value := float(raw_value)
		return "%.0f%% extra cost" % (value * 100.0)
	return raw_value


static func load_order_issue_line(index: int, reason: String) -> String:
	var why := reason.strip_edges()
	if why.is_empty():
		why = "skipped"
	if index < 0:
		return "Load-order file: %s" % why
	return "Load-order row %d: %s" % [index, why]


static func readable_skip_reason(reason: String) -> String:
	var raw := reason.strip_edges()
	var colon := raw.find(":")
	if colon <= 0:
		return raw
	var path := raw.substr(0, colon).strip_edges()
	if path.begins_with("$."):
		path = path.substr(2)
	elif path == "$":
		return raw
	return "%s — %s" % [humanize_path(path), raw.substr(colon + 1).strip_edges()]
