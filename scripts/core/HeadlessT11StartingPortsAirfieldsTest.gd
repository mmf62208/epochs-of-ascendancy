extends SceneTree

## T1-1: 1936 starting ports and airfields on world_accurate.
## Parses data JSON + ScenarioLoader source. Does not load WorldMap / 3520 polygons.
##
##   tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessT11StartingPortsAirfieldsTest.gd

const ECON_PATH := "res://data/provinces_world_accurate/province_economy_layer.json"
const CITY_PATH := "res://data/provinces_world_accurate/province_city_layer.json"
const OWN_PATH := "res://data/provinces_world_accurate/province_ownership_1936.json"
const ADJ_PATH := "res://data/provinces_world_accurate/province_adjacency.json"
const TERRAIN_PATH := "res://data/provinces_world_accurate/province_terrain_layer.json"
const GEO_PATH := "res://data/provinces_world_accurate/provinces_geometry.json"
const LOADER_PATH := "res://scripts/core/ScenarioLoader.gd"
const TUTORIAL_PATH := "res://data/tutorial/first_session_1936.json"
const TUTORIAL_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const PROJECT_SITES := "res://data/provinces_world_accurate/project_sites.json"
const PORT_CAP := 3
const AIR_CAP := 4

const MAJOR_TAGS: PackedStringArray = ["ITA", "GER", "FRA", "ENG", "USA", "SOV", "JAP"]
const ITA_PORT_NEEDLES: PackedStringArray = [
	"taranto", "la spezia", "naples", "genova", "venezia", "trieste"
]
const ITA_AIR_NEEDLES: PackedStringArray = [
	"rome", "milan", "torino", "palermo", "catania"
]
const INLAND_FORBIDDEN: Array[int] = [
	710300, 710205, 710417, 710323, 710707, 710792, 710743, 710739,
	710882, 710859, 711112, 711048, 710643, 711276, 903534, 906000,
	906002, 800792, 800130, 711391, 711414
]
const FAC1A_PIDS: Array[int] = [710430, 710434, 710423, 710451]
## Historically coastal 1936 harbours (adjacency JSON misses many North Sea / Baltic / Adriatic coasts).
const CATALOG_PORT_PIDS: Array[int] = [
	710895, 710871, 710892, 710870, 710928, 710934, 710909, 710910, 710949,
	904202, 904206, 710524, 710388, 710321, 711086, 711068, 710320, 710799,
	710755, 710730, 710798, 710735, 710759, 710797, 904135, 904130, 711445,
	711465, 711485, 711488, 711359, 711452, 711520, 710993, 905844, 902453,
	903364, 800600, 802049, 800023, 800094, 802754, 800626, 800282, 904687,
	903532, 906004, 903528, 903498, 906001, 903995, 904010, 904011, 904002,
	903986, 904024, 904000, 903981, 903971, 903922, 710629, 710678, 710671,
	711025, 711013, 902787, 711089, 710583, 711254, 711260, 711213, 903089,
	903021, 903078, 902969, 903418, 906124, 906014
]


var _failures: int = 0


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	_run()
	var ok := _failures == 0
	print("HeadlessT11StartingPortsAirfieldsTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT11StartingPortsAirfieldsTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT11StartingPortsAirfieldsTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT11StartingPortsAirfieldsTest: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _parse_json(path: String) -> Dictionary:
	var txt := _read(path)
	if txt.is_empty():
		return {}
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed as Dictionary


func _run() -> void:
	_test_tutorial_md5()
	_test_loader_needles()
	_test_seeded_counts_and_majors()
	_test_italy_named()
	_test_zero_landlocked_and_caps()
	_test_fac1a_untouched()


func _test_tutorial_md5() -> void:
	if not FileAccess.file_exists(TUTORIAL_PATH):
		_fail("tutorial json missing")
		return
	var got: String = FileAccess.get_md5(TUTORIAL_PATH)
	if got != TUTORIAL_MD5:
		_fail("tutorial md5 %s expected %s" % [got, TUTORIAL_MD5])
		return
	_pass("GER guide md5 %s" % TUTORIAL_MD5)


func _test_loader_needles() -> void:
	var src := _read(LOADER_PATH)
	if src.find("func _apply_economy_facilities_to_province") < 0:
		_fail("ScenarioLoader missing _apply_economy_facilities_to_province")
		return
	if src.find("port_level") < 0 or src.find("airfield_level") < 0:
		_fail("ScenarioLoader missing economy port_level/airfield_level")
		return
	if src.find("port_tier_2") < 0:
		_fail("ScenarioLoader missing port_tier_2")
		return
	_pass("ScenarioLoader applies economy ports and airfields")


func _owners_map(own_raw: Dictionary) -> Dictionary:
	var nested: Variant = own_raw.get("owners", own_raw)
	if typeof(nested) != TYPE_DICTIONARY:
		return {}
	return nested as Dictionary


func _city_names(city_raw: Dictionary) -> Dictionary:
	var provs: Variant = city_raw.get("provinces", {})
	var out: Dictionary = {}
	if typeof(provs) != TYPE_DICTIONARY:
		return out
	var pdict: Dictionary = provs
	for k in pdict.keys():
		var row: Variant = pdict[k]
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var name := str((row as Dictionary).get("city_name", (row as Dictionary).get("name", ""))).strip_edges()
		if not name.is_empty() and str(k).is_valid_int():
			out[int(k)] = name
	return out


func _geo_ids(geo_raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var arr: Variant = geo_raw.get("provinces", [])
	if typeof(arr) == TYPE_ARRAY:
		for item in arr as Array:
			if typeof(item) == TYPE_DICTIONARY and (item as Dictionary).has("id"):
				out[int((item as Dictionary)["id"])] = true
	elif typeof(arr) == TYPE_DICTIONARY:
		for k in (arr as Dictionary).keys():
			if str(k).is_valid_int():
				out[int(k)] = true
	return out


func _sea_ids(terrain_raw: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var provs: Variant = terrain_raw.get("provinces", terrain_raw)
	if typeof(provs) != TYPE_DICTIONARY:
		return out
	for k in (provs as Dictionary).keys():
		if not str(k).is_valid_int():
			continue
		var pid := int(k)
		var row: Variant = (provs as Dictionary)[k]
		var dom := ""
		var terr := ""
		if typeof(row) == TYPE_DICTIONARY:
			dom = str((row as Dictionary).get("domain", "")).strip_edges().to_lower()
			terr = str((row as Dictionary).get("terrain", "")).strip_edges().to_lower()
		if pid >= 950000 or dom in ["sea", "ocean", "strait"] or terr in ["sea", "ocean", "strait"]:
			if dom != "lake":
				out[pid] = true
	return out


func _is_sea_adjacent(pid: int, adj_raw: Dictionary, sea: Dictionary) -> bool:
	var neighbors: Variant = adj_raw.get(str(pid), [])
	if typeof(neighbors) != TYPE_ARRAY:
		return false
	for n in neighbors as Array:
		if sea.has(int(n)):
			return true
	return false


func _port_lv(row: Dictionary) -> int:
	return int(row.get("port_level", row.get("ports", 0)))


func _air_lv(row: Dictionary) -> int:
	return int(row.get("airfield_level", row.get("airport_level", row.get("airfields", 0))))


func _test_seeded_counts_and_majors() -> void:
	var econ := _parse_json(ECON_PATH)
	var own := _owners_map(_parse_json(OWN_PATH))
	var geo := _geo_ids(_parse_json(GEO_PATH))
	var provs: Variant = econ.get("provinces", {})
	if typeof(provs) != TYPE_DICTIONARY:
		_fail("economy provinces missing")
		return
	var port_n := 0
	var air_n := 0
	var ports_by_tag: Dictionary = {}
	var airs_by_tag: Dictionary = {}
	for k in (provs as Dictionary).keys():
		var row_v: Variant = (provs as Dictionary)[k]
		if typeof(row_v) != TYPE_DICTIONARY or not str(k).is_valid_int():
			continue
		var pid := int(k)
		var row: Dictionary = row_v
		var pl := _port_lv(row)
		var al := _air_lv(row)
		if pl > 0 or al > 0:
			if not geo.has(pid):
				_fail("seeded pid %d missing from geometry" % pid)
		var tag := str(own.get(str(pid), "")).strip_edges().to_upper()
		if pl > 0:
			port_n += 1
			ports_by_tag[tag] = int(ports_by_tag.get(tag, 0)) + 1
		if al > 0:
			air_n += 1
			airs_by_tag[tag] = int(airs_by_tag.get(tag, 0)) + 1
	if port_n <= 0:
		_fail("global starting ports == 0")
	else:
		_pass("global starting ports=%d" % port_n)
	if air_n <= 0:
		_fail("global starting airfields == 0")
	else:
		_pass("global starting airfields=%d" % air_n)
	print("  [INFO] HeadlessT11StartingPortsAirfieldsTest: ports_by_tag=", ports_by_tag)
	print("  [INFO] HeadlessT11StartingPortsAirfieldsTest: airs_by_tag=", airs_by_tag)
	for tag in MAJOR_TAGS:
		if int(ports_by_tag.get(tag, 0)) <= 0:
			_fail("major %s starting ports == 0" % tag)
		else:
			_pass("%s starting ports=%d" % [tag, int(ports_by_tag.get(tag, 0))])
		if int(airs_by_tag.get(tag, 0)) <= 0:
			_fail("major %s starting airfields == 0" % tag)
		else:
			_pass("%s starting airfields=%d" % [tag, int(airs_by_tag.get(tag, 0))])


func _test_italy_named() -> void:
	var econ := _parse_json(ECON_PATH)
	var names := _city_names(_parse_json(CITY_PATH))
	var provs: Variant = econ.get("provinces", {})
	if typeof(provs) != TYPE_DICTIONARY:
		_fail("economy provinces missing for Italy named check")
		return
	var pdict: Dictionary = provs
	for needle in ITA_PORT_NEEDLES:
		var found := false
		for pid_v in names.keys():
			var pid := int(pid_v)
			var name := str(names[pid_v]).to_lower()
			if name.find(needle) < 0:
				continue
			var row_v: Variant = pdict.get(str(pid), {})
			if typeof(row_v) == TYPE_DICTIONARY and _port_lv(row_v as Dictionary) > 0:
				found = true
				break
		if not found:
			_fail("ITA port missing needle '%s'" % needle)
		else:
			_pass("ITA port needle '%s'" % needle)
	for needle in ITA_AIR_NEEDLES:
		var found_air := false
		for pid_v in names.keys():
			var pid := int(pid_v)
			var name := str(names[pid_v]).to_lower()
			if name.find(needle) < 0:
				continue
			var row_v: Variant = pdict.get(str(pid), {})
			if typeof(row_v) == TYPE_DICTIONARY and _air_lv(row_v as Dictionary) > 0:
				found_air = true
				break
		if not found_air:
			_fail("ITA airfield missing needle '%s'" % needle)
		else:
			_pass("ITA airfield needle '%s'" % needle)
	var libya_air := 0
	var own := _owners_map(_parse_json(OWN_PATH))
	for k in pdict.keys():
		if not str(k).is_valid_int():
			continue
		var pid := int(k)
		if pid < 900000:
			continue
		if str(own.get(str(pid), "")).to_upper() != "ITA":
			continue
		var row_v: Variant = pdict[k]
		if typeof(row_v) == TYPE_DICTIONARY and _air_lv(row_v as Dictionary) > 0:
			libya_air += 1
	if libya_air <= 0:
		_fail("ITA Libya airfields == 0")
	else:
		_pass("ITA Libya airfields=%d" % libya_air)


func _test_zero_landlocked_and_caps() -> void:
	var econ := _parse_json(ECON_PATH)
	var adj_wrap := _parse_json(ADJ_PATH)
	var adj_v: Variant = adj_wrap.get("adjacency", adj_wrap)
	var adj: Dictionary = adj_v as Dictionary if typeof(adj_v) == TYPE_DICTIONARY else {}
	var sea := _sea_ids(_parse_json(TERRAIN_PATH))
	var forbidden: Dictionary = {}
	for pid in INLAND_FORBIDDEN:
		forbidden[int(pid)] = true
	var catalog: Dictionary = {}
	for pid in CATALOG_PORT_PIDS:
		catalog[int(pid)] = true
	var provs: Variant = econ.get("provinces", {})
	if typeof(provs) != TYPE_DICTIONARY:
		_fail("economy provinces missing for coastal check")
		return
	var landlocked: Array[int] = []
	var cap_fail: PackedStringArray = PackedStringArray()
	for k in (provs as Dictionary).keys():
		if not str(k).is_valid_int():
			continue
		var row_v: Variant = (provs as Dictionary)[k]
		if typeof(row_v) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = row_v
		var pid := int(k)
		var pl := _port_lv(row)
		var al := _air_lv(row)
		if pl < 0 or pl > PORT_CAP:
			cap_fail.append("port %d lv=%d" % [pid, pl])
		if al < 0 or al > AIR_CAP:
			cap_fail.append("airfield %d lv=%d" % [pid, al])
		if pl <= 0:
			continue
		if forbidden.has(pid) or sea.has(pid) or pid >= 950000:
			landlocked.append(pid)
			continue
		if _is_sea_adjacent(pid, adj, sea):
			continue
		if catalog.has(pid):
			continue
		landlocked.append(pid)
	if not landlocked.is_empty():
		_fail("landlocked ports=%s" % str(landlocked))
	else:
		_pass("0 landlocked ports")
	if not cap_fail.is_empty():
		_fail("level cap %s" % ", ".join(cap_fail))
	else:
		_pass("port/airfield levels within caps (port 0-%d, air 0-%d)" % [PORT_CAP, AIR_CAP])


func _test_fac1a_untouched() -> void:
	var raw := _parse_json(PROJECT_SITES)
	var sites_v: Variant = raw.get("sites", [])
	if typeof(sites_v) != TYPE_ARRAY:
		_fail("project_sites.sites missing")
		return
	var air_n := 0
	var got: Dictionary = {}
	for rec_v in sites_v as Array:
		if typeof(rec_v) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = rec_v
		var ptype := str(rec.get("project_type", rec.get("site_id", ""))).to_lower()
		if not ptype.begins_with("airfield"):
			continue
		air_n += 1
		got[int(rec.get("province_id", 0))] = true
	if air_n != 4:
		_fail("FAC-1a project_sites airfields=%d expected 4" % air_n)
		return
	for pid in FAC1A_PIDS:
		if not got.has(pid):
			_fail("FAC-1a missing pid %d" % pid)
			return
	_pass("FAC-1a project_sites still exactly 4 airfields")
