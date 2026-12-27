# scripts/ui/AlertChipCopy.gd
## Human display names for top-right persistent alert chips.
class_name AlertChipCopy
extends RefCounted


static func format_title(kind: String, title: String, payload: Dictionary = {}) -> String:
	var k := kind.strip_edges().to_lower()
	var t := title.strip_edges()
	match k:
		"research_complete":
			return "✓ %s" % _research_name(t, payload)
		"construction_complete":
			return "✓ %s" % _ship_name(t, payload)
		"agent_op":
			return _agent_title(t, payload)
		_:
			return t


static func format_toast_research(tag: String, tech_id: String) -> String:
	var name := _lookup_tech_name(tech_id)
	if name.is_empty():
		name = _humanize_id(tech_id)
	var nation := tag.strip_edges().to_upper()
	if nation.is_empty():
		return "%s complete." % name
	return "%s research %s complete." % [nation, name]


static func is_raw_or_clipped_title(text: String) -> bool:
	var t := text.strip_edges()
	if t.is_empty():
		return true
	if "Completed Resea" in t or t.begins_with("Completed Research:"):
		return true
	if "Ship Complete: na" in t or t.begins_with("Ship Complete:"):
		return true
	if "Resolved Operati" in t or t.begins_with("Resolved Operation:"):
		return true
	if "steel_industry_1895" in t:
		return true
	return false


static func _research_name(title: String, payload: Dictionary) -> String:
	var tech_id := str(payload.get("tech_id", "")).strip_edges()
	var looked := _lookup_tech_name(tech_id)
	if not looked.is_empty():
		return looked
	var stripped := _strip_prefix(title, "Completed Research:")
	stripped = _strip_prefix(stripped, "✓")
	if stripped.is_empty() and not tech_id.is_empty():
		return _humanize_id(tech_id)
	stripped = _strip_parenthetical(stripped)
	if "_" in stripped or stripped == stripped.to_lower():
		return _humanize_id(stripped if not stripped.is_empty() else tech_id)
	return stripped


static func _ship_name(title: String, payload: Dictionary) -> String:
	var design_id := str(payload.get("design_id", "")).strip_edges()
	var stripped := _strip_prefix(title, "Ship Complete:")
	stripped = _strip_prefix(stripped, "✓")
	if not design_id.is_empty():
		if stripped.is_empty() or stripped == design_id or stripped.begins_with("na"):
			return _humanize_id(design_id)
	if stripped.is_empty():
		return _humanize_id(design_id)
	if "_" in stripped or stripped == stripped.to_lower():
		return _humanize_id(stripped)
	return stripped


static func _agent_title(title: String, payload: Dictionary) -> String:
	var agent_name := str(payload.get("agent_name", "")).strip_edges()
	if agent_name.is_empty():
		agent_name = str(payload.get("name", "")).strip_edges()
	var outcome := str(payload.get("outcome", "")).strip_edges().to_lower()
	if agent_name.is_empty():
		var stripped := _strip_prefix(title, "Resolved Operation:")
		stripped = _strip_prefix(stripped, "✓")
		stripped = _strip_prefix(stripped, "✗")
		if "—" in title:
			return title
		if not stripped.is_empty() and not stripped.begins_with("Resolved"):
			agent_name = stripped
	var ok := outcome == "success" or outcome == "succeeded" or outcome == "ok"
	var failed := outcome == "fail" or outcome == "failed" or outcome == "failure" or outcome == "compromise"
	if agent_name.is_empty():
		return title
	if failed:
		return "✗ %s — Failed" % agent_name
	if ok:
		return "✓ %s — Success" % agent_name
	if outcome.is_empty():
		return "✓ %s — Success" % agent_name
	return "✓ %s — %s" % [agent_name, outcome.capitalize()]


static func _lookup_tech_name(tech_id: String) -> String:
	var tid := tech_id.strip_edges()
	if tid.is_empty():
		return ""
	var tm := _tech()
	if tm == null:
		return ""
	var node: Dictionary = {}
	if tm.has_method("get_node_def"):
		var raw: Variant = tm.call("get_node_def", tid)
		if raw is Dictionary:
			node = raw as Dictionary
	if node.is_empty() and "technology_nodes" in tm:
		var nodes: Variant = tm.get("technology_nodes")
		if nodes is Dictionary:
			var rec: Variant = (nodes as Dictionary).get(tid, {})
			if rec is Dictionary:
				node = rec as Dictionary
	var nm := str(node.get("name", "")).strip_edges()
	return _strip_parenthetical(nm)


static func _strip_parenthetical(name: String) -> String:
	var s := name.strip_edges()
	var idx := s.find(" (")
	if idx > 0:
		s = s.substr(0, idx)
	return s.strip_edges()


static func _strip_prefix(text: String, prefix: String) -> String:
	var s := text.strip_edges()
	if s.begins_with(prefix):
		return s.substr(prefix.length()).strip_edges()
	return s


static func _humanize_id(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return s
	s = s.replace("_", " ").replace("-", " ")
	var bits: PackedStringArray = PackedStringArray()
	for part in s.split(" "):
		var p := part.strip_edges()
		if p.is_empty():
			continue
		if p.to_lower() in ["nav", "ita", "ger", "usa", "eng", "jap", "sov", "fra"]:
			bits.append(p.to_upper())
			continue
		bits.append(p.substr(0, 1).to_upper() + p.substr(1).to_lower())
	return " ".join(bits)


static func _tech() -> Node:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	return (loop as SceneTree).root.get_node_or_null("TechnologyManager")
