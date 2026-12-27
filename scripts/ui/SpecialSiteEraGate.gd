# scripts/ui/SpecialSiteEraGate.gd
## Era / region / tech gates for special-site "Available Constructions".
## Jan 1936 Italy must not see ICBM silos, heavy water, or Scandinavian nets.
class_name SpecialSiteEraGate
extends RefCounted

const NORDIC_TAGS: PackedStringArray = ["SWE", "NOR", "DEN", "FIN", "ICE"]
const NORDIC_NEEDLES: PackedStringArray = [
	"scandinav", "sweden", "norway", "denmark", "finland", "nordic", "baltic",
]


static func is_allowed(def: Dictionary, province: Object, player_tag: String, year: int = -1) -> bool:
	if def.is_empty():
		return true
	var y := year if year > 0 else _current_year()
	var sid := str(def.get("id", "")).strip_edges().to_lower()
	var nm := str(def.get("name", "")).strip_edges()
	var blob := ("%s %s %s" % [sid, nm, str(def.get("description", ""))]).to_lower()
	var era_min := int(def.get("era_min", 0))
	var era_max := int(def.get("era_max", 0))
	if era_min <= 0:
		era_min = _inferred_era_min(sid, blob)
	if era_max > 0 and y > era_max:
		return false
	if era_min > 0 and y < era_min:
		return false
	if _is_scandinavian_net(sid, blob) and not _is_nordic_context(province, player_tag):
		return false
	if _is_radar_site(sid, blob) and not _has_radar_tech(player_tag, y):
		return false
	if _is_prototype_airfield(sid, blob) and _already_has_airfield(province):
		return false
	if _is_airfield_site(sid, blob) and _already_has_airfield(province):
		return false
	return true


static func filter_ids(ids: Array, province: Object, player_tag: String, year: int = -1) -> Array[String]:
	var out: Array[String] = []
	var seen: Dictionary = {}
	for raw in ids:
		var sid := str(raw).strip_edges()
		if sid.is_empty() or seen.has(sid):
			continue
		var def := _site_def(sid)
		if not is_allowed(def, province, player_tag, year):
			continue
		seen[sid] = true
		out.append(sid)
	return out


static func _inferred_era_min(sid: String, blob: String) -> int:
	if "icbm" in sid or "icbm" in blob or "silo complex" in blob:
		return 1955
	if "heavy_water" in sid or "heavy water" in blob:
		return 1940
	if "prototype_test_airfield" in sid or "prototype test airfield" in blob:
		return 1938
	return 0


static func _is_scandinavian_net(sid: String, blob: String) -> bool:
	return "scandinavian" in sid or "scandinavian" in blob or sid == "scandinavian_radar_net"


static func _is_radar_site(sid: String, blob: String) -> bool:
	if _is_scandinavian_net(sid, blob):
		return false
	return "radar" in sid or "early warning" in blob or sid.begins_with("radar_station")


static func _is_prototype_airfield(sid: String, blob: String) -> bool:
	return "prototype_test_airfield" in sid or "prototype test airfield" in blob


static func _is_airfield_site(sid: String, blob: String) -> bool:
	if _is_prototype_airfield(sid, blob):
		return true
	return "airfield" in sid or "airport" in blob or "airfield" in blob


static func _is_nordic_context(province: Object, player_tag: String) -> bool:
	var tag := player_tag.strip_edges().to_upper()
	if tag in NORDIC_TAGS:
		return true
	if province == null:
		return false
	var owner := ""
	if "owner_tag" in province:
		owner = str(province.get("owner_tag")).strip_edges().to_upper()
	if owner in NORDIC_TAGS:
		return true
	var region := ""
	if "region" in province:
		region = str(province.get("region"))
	if "name" in province:
		region += " " + str(province.get("name"))
	var blob := region.to_lower()
	for needle in NORDIC_NEEDLES:
		if needle in blob:
			return true
	return false


static func _already_has_airfield(province: Object) -> bool:
	if province == null:
		return false
	var ssm := _sites()
	if ssm != null and ssm.has_method("get_sites_in_province"):
		var pid := 0
		if "id" in province:
			pid = int(province.get("id"))
		if pid > 0:
			var sites: Variant = ssm.call("get_sites_in_province", pid)
			if sites is Array:
				for s in sites as Array:
					if s == null:
						continue
					var st := ""
					if s is Object and "site_type" in s:
						st = str(s.get("site_type")).strip_edges().to_upper()
					elif s is Dictionary:
						st = str((s as Dictionary).get("site_type", "")).strip_edges().to_upper()
					if "AIRFIELD" in st or "AIRPORT" in st:
						return true
	if "special_features" in province:
		var feat: Variant = province.get("special_features")
		var blob := str(feat).to_lower()
		if "airfield" in blob or "airport" in blob:
			return true
	return false


static func _has_radar_tech(player_tag: String, year: int) -> bool:
	if year >= 1940:
		return true
	var tag := player_tag.strip_edges().to_upper()
	var tm := _tech()
	if tm == null:
		return false
	var ids: PackedStringArray = PackedStringArray([
		"radar_prototype_1935",
		"early_radar",
		"radar_1935",
		"chain_home",
	])
	if tm.has_method("has_completed"):
		for tid in ids:
			if bool(tm.call("has_completed", tag, tid)):
				return true
	if tm.has_method("is_researched"):
		for tid in ids:
			if bool(tm.call("is_researched", tag, tid)):
				return true
	if "technology_nodes" in tm:
		var nodes: Variant = tm.get("technology_nodes")
		if nodes is Dictionary:
			for tid in ids:
				if (nodes as Dictionary).has(tid) and tm.has_method("has_tech"):
					if bool(tm.call("has_tech", tag, tid)):
						return true
	return false


static func _site_def(site_id: String) -> Dictionary:
	var ssm := _sites()
	if ssm != null and ssm.has_method("get_site_definition"):
		var raw: Variant = ssm.call("get_site_definition", site_id)
		if raw is Dictionary:
			return raw as Dictionary
	var path := "res://data/map/special_sites/%s.json" % site_id
	if FileAccess.file_exists(path):
		var txt := FileAccess.get_file_as_string(path)
		var parsed: Variant = JSON.parse_string(txt)
		if parsed is Dictionary:
			return parsed as Dictionary
	return {"id": site_id, "name": site_id}


static func _current_year() -> int:
	var loop := Engine.get_main_loop()
	if loop is SceneTree:
		var tm := (loop as SceneTree).root.get_node_or_null("TimeManager")
		if tm != null:
			if "current_year" in tm:
				return int(tm.get("current_year"))
			if tm.has_method("get_year"):
				return int(tm.call("get_year"))
	return 1936


static func _tech() -> Node:
	return _autoload("TechnologyManager")


static func _sites() -> Node:
	return _autoload("SpecialSiteManager")


static func _autoload(node_name: String) -> Node:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	return (loop as SceneTree).root.get_node_or_null(node_name)
