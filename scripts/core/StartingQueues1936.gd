class_name StartingQueues1936
extends RefCounted

## Default 1936 factory queues: nation/era-appropriate designs with a reserved
## pool of free (unassigned) military and naval factories on Day 1.
## Data: res://data/production/starting_queues_1936.json

const QUEUES_PATH := "res://data/production/starting_queues_1936.json"
const MAJOR_TAGS: Array[String] = ["GER", "FRA", "ENG", "USA", "SOV", "ITA", "JAP"]

static var _doc: Dictionary = {}
static var _loaded: bool = false


static func _autoload(node_name: String) -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.root.get_node_or_null(node_name)


static func load_doc() -> Dictionary:
	if _loaded:
		return _doc
	_loaded = true
	_doc = {}
	if not FileAccess.file_exists(QUEUES_PATH):
		push_warning("StartingQueues1936: missing %s" % QUEUES_PATH)
		return _doc
	var f := FileAccess.open(QUEUES_PATH, FileAccess.READ)
	if f == null:
		push_warning("StartingQueues1936: could not open %s" % QUEUES_PATH)
		return _doc
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if typeof(parsed) == TYPE_DICTIONARY:
		_doc = parsed
	else:
		push_warning("StartingQueues1936: invalid JSON at %s" % QUEUES_PATH)
	return _doc


static func target_free_fraction() -> float:
	return float(load_doc().get("target_free_fraction", 0.30))


static func min_free_military() -> int:
	return int(load_doc().get("min_free_military", 2))


static func min_free_naval_slots() -> int:
	return int(load_doc().get("min_free_naval_slots", 1))


static func country_block(tag: String) -> Dictionary:
	var countries: Variant = load_doc().get("countries", {})
	if typeof(countries) != TYPE_DICTIONARY:
		return {}
	var raw: Variant = (countries as Dictionary).get(tag.strip_edges().to_upper(), {})
	return raw if typeof(raw) == TYPE_DICTIONARY else {}


static func designs_for(tag: String, group: String) -> Array[String]:
	var block := country_block(tag)
	var arr: Variant = block.get(group, [])
	var out: Array[String] = []
	if typeof(arr) != TYPE_ARRAY:
		return out
	for d in arr as Array:
		var s := str(d).strip_edges()
		if not s.is_empty() and s not in out:
			out.append(s)
	return out


static func design_in_country_recipe(tag: String, design_id: String) -> bool:
	var t := tag.strip_edges().to_upper()
	var did := design_id.strip_edges()
	if did.is_empty():
		return false
	if infantry_design_for(t) == did:
		return true
	if did in designs_for(t, "military"):
		return true
	if did in designs_for(t, "naval"):
		return true
	return false


## Nation + 1936-era gate for scenario `oob_*` bootstrap. Rejects banned anachronisms,
## foreign rifles, unlock_year > 1936, and designs whose design_nation/owner_countries
## do not match the factory owner. 1936 recipe designs may still boot if the tech
## category gate (e.g. medium_tank) is locked — those are historical Day-1 lines.
static func boot_design_allowed(tag: String, design_id: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	var did := design_id.strip_edges()
	var result := {"allowed": false, "error": ""}
	if did.is_empty():
		result["error"] = "empty_design"
		return result
	var banned: Variant = load_doc().get("banned_designs", [])
	if typeof(banned) == TYPE_ARRAY:
		for b in banned as Array:
			if str(b).strip_edges() == did:
				result["error"] = "banned_anachronism"
				return result
	if _foreign_rifle_banned(t, did):
		result["error"] = "foreign_rifle"
		return result
	var year := 0
	var era := ""
	var nation := ""
	var owners: PackedStringArray = PackedStringArray()
	var gd: Node = _autoload("GameData")
	if gd != null and ("design_data" in gd) and gd.design_data != null:
		var tpl: Variant = gd.design_data.get_template(did)
		if tpl != null and tpl is Object:
			if "unlock_year" in tpl:
				year = int(tpl.unlock_year)
			if "production_era" in tpl:
				era = str(tpl.production_era).strip_edges()
			if era.is_empty() and "era" in tpl:
				era = str(tpl.era).strip_edges()
			if "design_nation" in tpl:
				nation = str(tpl.design_nation).strip_edges().to_upper()
			if "owner_countries" in tpl:
				for o in tpl.owner_countries:
					var os := str(o).strip_edges().to_upper()
					if not os.is_empty():
						owners.append(os)
	var dm: Node = _autoload("DesignManager")
	if year <= 0 and dm != null and dm.has_method("get_unlock_year"):
		year = int(dm.get_unlock_year(did))
	if year > 1936:
		result["error"] = "unlock_year_%d" % year
		return result
	var era_l := era.strip_edges().to_lower()
	if era_l in ["modern", "future", "cold_war", "early_cold_war", "late_cold_war"]:
		result["error"] = "era_%s" % era_l
		return result
	var in_recipe := design_in_country_recipe(t, did)
	if era_l in ["ww2", "world_war_2"] and not in_recipe:
		result["error"] = "era_ww2"
		return result
	if not nation.is_empty() and nation != "ALL" and nation != "GENERIC" and nation != t:
		result["error"] = "nation_%s" % nation
		return result
	if not owners.is_empty() and "ALL" not in owners and t not in owners:
		result["error"] = "owner_countries"
		return result
	if dm != null and dm.has_method("get_design_nation_tag"):
		if nation.is_empty():
			var inferred := str(dm.get_design_nation_tag(did)).strip_edges().to_upper()
			if not inferred.is_empty() and inferred != t:
				result["error"] = "inferred_nation_%s" % inferred
				return result
	var tm: Node = _autoload("TechnologyManager")
	if tm != null and tm.has_method("get_design_availability"):
		var avail: Dictionary = tm.get_design_availability(t, did)
		if not bool(avail.get("available", true)) and not in_recipe:
			result["error"] = "tech_locked"
			return result
	result["allowed"] = true
	return result


static func _foreign_rifle_banned(tag: String, design_id: String) -> bool:
	match tag:
		"GER":
			return design_id == "infantry_m1_garand" or design_id == "infantry_carcano_m91" or design_id == "infantry_arisaka_type38"
		"ITA", "JAP", "ENG", "FRA", "USA", "SOV", "POL":
			return design_id == "infantry_k98_bolt_action" or design_id == "infantry_m1_garand"
		_:
			return design_id == "infantry_m1_garand"


static func infantry_design_for(tag: String) -> String:
	var t := tag.strip_edges().to_upper()
	var block := country_block(t)
	var inf := str(block.get("infantry_design", "")).strip_edges()
	if not inf.is_empty():
		return inf
	# Last-resort nation rifles (never Kar98k outside GER).
	match t:
		"GER":
			return "infantry_k98_bolt_action"
		"USA":
			return "infantry_m1903_springfield"
		"ENG":
			return "infantry_lee_enfield"
		"FRA":
			return "infantry_mas36"
		"SOV":
			return "infantry_mosin_nagant"
		"ITA":
			return "infantry_carcano_m91"
		"JAP":
			return "infantry_arisaka_type38"
		"POL":
			return "infantry_wz98_mauser"
		_:
			return ""


static func free_factory_count(total: int, target_frac: float = -1.0, min_free: int = -1) -> int:
	var n := total
	if n <= 0:
		return 0
	if n == 1:
		return 0
	var frac := target_frac if target_frac >= 0.0 else target_free_fraction()
	var floor_free := min_free if min_free >= 0 else min_free_military()
	var want := int(round(float(n) * frac))
	want = maxi(want, floor_free)
	return clampi(want, 1, n - 1)


static func assignable_count(total: int, target_frac: float = -1.0, min_free: int = -1) -> int:
	return maxi(0, total - free_factory_count(total, target_frac, min_free))


static func is_assignable_military(factory: Factory) -> bool:
	if factory == null:
		return false
	if str(factory.factory_type) == "shipyard":
		return false
	if int(factory.max_production_lines) <= 0:
		return false
	var fm: Node = _autoload("FactoryManager")
	if fm != null and fm.has_method("is_resource_plant"):
		if bool(fm.is_resource_plant(factory)):
			return false
	return true


static func is_shipyard(factory: Factory) -> bool:
	return factory != null and str(factory.factory_type) == "shipyard"


static func _sort_factories(list: Array[Factory]) -> void:
	list.sort_custom(func(a: Factory, b: Factory) -> bool:
		if a == null:
			return false
		if b == null:
			return true
		return int(a.factory_id) < int(b.factory_id)
	)


## Apply 1936 default queues for one tag. Leaves target_free_fraction of military
## factories fully unassigned. Naval shipyards keep min_free_naval_slots free.
## Deterministic: factories sorted by factory_id; round-robin designs.
static func apply_for_country(tag: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	var result := {
		"tag": t,
		"lines": 0,
		"assigned_military": 0,
		"free_military": 0,
		"assigned_naval_slots": 0,
		"free_naval_slots": 0,
		"total_military": 0,
		"total_naval_slots": 0,
		"designs": PackedStringArray(),
	}
	var pm: Node = _autoload("ProductionManager")
	var fm: Node = _autoload("FactoryManager")
	if t.is_empty() or pm == null or fm == null:
		return result
	if not pm.has_method("get_all_factories_for_country"):
		return result
	var military: Array[Factory] = []
	var shipyards: Array[Factory] = []
	for f_any in pm.get_all_factories_for_country(t):
		var f: Factory = f_any as Factory
		if f == null:
			continue
		if is_shipyard(f):
			shipyards.append(f)
		elif is_assignable_military(f):
			military.append(f)
	_sort_factories(military)
	_sort_factories(shipyards)
	result["total_military"] = military.size()
	var nav_slots := 0
	for sy in shipyards:
		nav_slots += maxi(int(sy.get_available_line_slots()), 0)
	result["total_naval_slots"] = nav_slots

	var mil_designs := designs_for(t, "military")
	var nav_designs := designs_for(t, "naval")
	var assigned_mil := 0
	var cap := assignable_count(military.size())
	if not mil_designs.is_empty() and cap > 0:
		for i in cap:
			var fac: Factory = military[i]
			var design := mil_designs[i % mil_designs.size()]
			var lid := _line_id(t, design, int(fac.factory_id))
			if _bootstrap(lid, design, int(fac.factory_id)):
				assigned_mil += 1
				result["lines"] = int(result["lines"]) + 1
				_note_design(result, design)
	result["assigned_military"] = assigned_mil
	result["free_military"] = military.size() - assigned_mil

	var assigned_nav := 0
	var slot_budget := assignable_count(nav_slots, target_free_fraction(), min_free_naval_slots())
	if not nav_designs.is_empty() and slot_budget > 0:
		var di := 0
		for sy in shipyards:
			var free_slots := int(sy.get_available_line_slots())
			for _s in free_slots:
				if assigned_nav >= slot_budget:
					break
				var design_n := nav_designs[di % nav_designs.size()]
				di += 1
				var lid_n := _line_id(t, design_n, int(sy.factory_id) * 10 + assigned_nav)
				if _bootstrap(lid_n, design_n, int(sy.factory_id)):
					assigned_nav += 1
					result["lines"] = int(result["lines"]) + 1
					_note_design(result, design_n)
			if assigned_nav >= slot_budget:
				break
	result["assigned_naval_slots"] = assigned_nav
	result["free_naval_slots"] = nav_slots - assigned_nav
	return result


static func apply_all_from_scenario(data: Dictionary) -> Dictionary:
	var started := 0
	var assigned := 0
	var major_bits: PackedStringArray = []
	var by_tag := {}
	var block: Variant = data.get("countries", [])
	if typeof(block) != TYPE_ARRAY:
		return {"lines": 0, "assigned": 0, "major_bits": major_bits, "by_tag": by_tag}
	for entryv in block as Array:
		if typeof(entryv) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = entryv
		var tag := str(entry.get("tag", "")).strip_edges().to_upper()
		if tag.is_empty():
			continue
		if country_block(tag).is_empty():
			continue
		var row := apply_for_country(tag)
		by_tag[tag] = row
		started += int(row.get("lines", 0))
		assigned += int(row.get("assigned_military", 0))
		if bool(entry.get("major_power", false)) or tag in MAJOR_TAGS:
			major_bits.append(
				"%s mil=%d/%d free=%d nav_slots=%d/%d lines=%d designs=%s"
				% [
					tag,
					int(row.get("assigned_military", 0)),
					int(row.get("total_military", 0)),
					int(row.get("free_military", 0)),
					int(row.get("assigned_naval_slots", 0)),
					int(row.get("total_naval_slots", 0)),
					int(row.get("lines", 0)),
					",".join(row.get("designs", PackedStringArray())),
				]
			)
	return {"lines": started, "assigned": assigned, "major_bits": major_bits, "by_tag": by_tag}


static func _line_id(tag: String, design: String, factory_id: int) -> String:
	return "oob_%s_%s_%d" % [tag, design, factory_id]


static func _bootstrap(lid: String, design: String, fid: int) -> bool:
	if lid.is_empty() or design.is_empty() or fid <= 0:
		return false
	var pm: Node = _autoload("ProductionManager")
	if pm == null:
		return false
	if pm.has_method("get_line") and pm.get_line(lid) != null:
		return false
	if pm.has_method("bootstrap_line_on_factory"):
		return bool(pm.bootstrap_line_on_factory(lid, design, fid))
	return false


static func _note_design(result: Dictionary, design: String) -> void:
	var arr: PackedStringArray = result.get("designs", PackedStringArray())
	if design not in arr:
		arr.append(design)
	result["designs"] = arr
