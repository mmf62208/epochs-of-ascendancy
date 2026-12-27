# scripts/formations/FormationSpawner.gd
class_name FormationSpawner
extends Node

const TEST_FORMATION_TYPES: Array[String] = [
	Formation.TYPE_DIVISION,
	Formation.TYPE_DIVISION,
	Formation.TYPE_FLEET,
	Formation.TYPE_AIR_WING,
	Formation.TYPE_GARRISON,
	Formation.TYPE_TASK_FORCE,
]

## Land-capable formation types (station must be owned land for playable OOB).
const LAND_FORMATION_TYPES: Array[String] = [
	Formation.TYPE_DIVISION,
	Formation.TYPE_GARRISON,
]


## Land design for a minor the major-power match does not name.
## CZE uses the LT vz. 35 template; SWE uses Strv m/38. FIN and NOR use their
## 1936 national files when those files exist. BEL has no national file, so it
## stays on m3_stuart_light_tank. A blanket `{tag}_armor_1936` swap would
## retarget every scenario-spawned minor and can move the decision seed.
static func minor_land_design_id(tag: String) -> String:
	var t := tag.strip_edges().to_upper()
	if t == "CZE" and _unit_template_exists("lt_vz_35_light"):
		return "lt_vz_35_light"
	if t == "SWE" and _unit_template_exists("swe_armor_1936"):
		return "swe_armor_1936"
	if t == "FIN" and _unit_template_exists("fin_armor_1936"):
		return "fin_armor_1936"
	if t == "NOR" and _unit_template_exists("nor_armor_1936"):
		return "nor_armor_1936"
	if t == "BEL" and _unit_template_exists("bel_armor_1936"):
		return "bel_armor_1936"
	return "m3_stuart_light_tank"


## Nation-accurate 1936 naval design resolver (prevents foreign ship TOE leakage).
## Keeps Yamato (JAP) untouched.
static func naval_design_id_for_country(tag: String, is_task_force: bool = false, idx: int = 0) -> String:
	var t := tag.strip_edges().to_upper()
	match t:
		"GER":
			return "type_viic_uboat" if is_task_force else "deutschland_class_1936"
		"ENG":
			return "eng_frigate_1936" if is_task_force else "king_george_v_class_bb"
		"FRA":
			return "fra_frigate_1936" if is_task_force else "dunkerque_class_1936"
		"USA":
			return "usa_frigate_1936" if is_task_force else "fletcher_class_destroyer"
		"SOV":
			return "sov_frigate_1936" if is_task_force else "kirov_class_1936"
		"ITA":
			return "zara_class_1936" if is_task_force else "ita_frigate_1936"
		"JAP":
			if is_task_force:
				return "yamato_battleship"
			return "yamato_battleship" if idx % 2 == 0 else "akagi_carrier_1936"
		"POL":
			return "pol_frigate_1936"
		_:
			var cand := "%s_frigate_1936" % t.to_lower()
			if not t.is_empty() and _unit_template_exists(cand):
				return cand
			return "v_class_destroyer"


## Nation-accurate 1936 air design resolver. Keeps A6M Zero (JAP) untouched.
static func air_design_id_for_country(tag: String, idx: int = 0) -> String:
	var t := tag.strip_edges().to_upper()
	match t:
		"GER":
			return "bf109g_fighter" if idx % 2 == 0 else "b17g_fortress"
		"USA":
			return "p51d_mustang" if idx % 2 == 0 else "b17g_fortress"
		"ENG":
			return "spitfire_mk9_fighter"
		"FRA":
			return "fra_fighter_1936" if _unit_template_exists("fra_fighter_1936") else "spitfire_mk9_fighter"
		"SOV":
			return "sov_fighter_1936"
		"ITA":
			return "ita_fighter_1936"
		"JAP":
			return "a6m_zero_fighter"
		"POL":
			return "pol_fighter_1936"
		_:
			return "bf109_fighter"


## Verified 1936 home sea zones on world_accurate (no major starts stranded in wrong ocean).
const MAJOR_HOME_SEA_ZONES := {
	"ITA": [950120, 950121, 950119],  # Tyrrhenian Sea, Adriatic Sea, Ligurian Sea
	"GER": [950000, 950002],          # North Sea Zone, Baltic Sea Zone
	"FRA": [950127, 950003],          # Bay of Biscay, Western Mediterranean
	"ENG": [950001, 950000],          # English Channel Zone, North Sea Zone
	"USA": [950135, 950028],          # Sargasso Sea Waters (US East Coast), Caribbean Zone
	"SOV": [950006, 950002],          # Black Sea Zone, Baltic Sea Zone
	"JAP": [950013, 950012],          # Sea of Japan Zone, East China Sea Zone
	"POL": [950002],                  # Baltic Sea Zone
}


static func home_sea_zone_for_country(tag: String, fleet_idx: int = 0) -> int:
	var t := tag.strip_edges().to_upper()
	if MAJOR_HOME_SEA_ZONES.has(t):
		var arr: Array = MAJOR_HOME_SEA_ZONES[t]
		if not arr.is_empty():
			return int(arr[fleet_idx % arr.size()])
	return -1


static func _unit_template_exists(design_id: String) -> bool:
	return FileAccess.file_exists("res://data/unit_templates/%s.json" % design_id)


## Pure station resolver (mirrors tools/map_generation/lib/formation_station_resolver.py).
## Prefer capital when it is in owned_land_ids; else first sorted owned land; else -1.
## Rejects non-positive ids. Callers must only pass land (non-sea) owned ids.
static func resolve_station_province_id(capital_id: int, owned_land_ids: Array) -> int:
	var owned: Array[int] = []
	var seen: Dictionary = {}
	for raw in owned_land_ids:
		var pid := int(raw)
		if pid <= 0 or seen.has(pid):
			continue
		seen[pid] = true
		owned.append(pid)
	owned.sort()
	if capital_id > 0 and seen.has(capital_id):
		return capital_id
	if not owned.is_empty():
		return owned[0]
	return -1


## Deterministic station list for `count` formations (capital-first spread across owned land).
static func resolve_stations_for_count(count: int, capital_id: int, owned_land_ids: Array) -> Array[int]:
	return resolve_stations_hoi_deploy(count, capital_id, owned_land_ids, [], [])


## HOI-style deploy order: capital → key hubs → border provinces → remaining owned land.
## Mirrors tools/map_generation/lib/formation_station_resolver.resolve_stations_hoi_deploy.
static func resolve_stations_hoi_deploy(
	count: int,
	capital_id: int,
	owned_land_ids: Array,
	key_provinces: Array = [],
	border_provinces: Array = [],
) -> Array[int]:
	var out: Array[int] = []
	if count <= 0:
		return out
	var owned: Array[int] = []
	var owned_seen: Dictionary = {}
	for raw in owned_land_ids:
		var pid := int(raw)
		if pid <= 0 or owned_seen.has(pid):
			continue
		owned_seen[pid] = true
		owned.append(pid)
	if owned.is_empty():
		for _i in count:
			out.append(-1)
		return out
	var ordered: Array[int] = []
	var used: Dictionary = {}
	if capital_id > 0 and owned_seen.has(capital_id) and not used.has(capital_id):
		ordered.append(capital_id)
		used[capital_id] = true
	for raw in key_provinces:
		var kpid := int(raw)
		if kpid > 0 and owned_seen.has(kpid) and not used.has(kpid):
			ordered.append(kpid)
			used[kpid] = true
	for raw in border_provinces:
		var bpid := int(raw)
		if bpid > 0 and owned_seen.has(bpid) and not used.has(bpid):
			ordered.append(bpid)
			used[bpid] = true
	var rest: Array[int] = []
	for pid in owned:
		if not used.has(pid):
			rest.append(pid)
	rest.sort()
	for pid in rest:
		if not used.has(pid):
			ordered.append(pid)
			used[pid] = true
	if ordered.is_empty():
		for _i in count:
			out.append(-1)
		return out
	for i in count:
		out.append(ordered[i % ordered.size()])
	return out


## Collect owned land province ids for a country from MapManager (skips sea).
static func collect_owned_land_ids(country_tag: String) -> Array[int]:
	var out: Array[int] = []
	var tag := country_tag.strip_edges().to_upper()
	if tag.is_empty() or typeof(MapManager) == TYPE_NIL:
		return out
	if MapManager.has_method("get_provinces_by_owner"):
		for pidv in MapManager.get_provinces_by_owner(tag):
			var pid := int(pidv)
			var pp: Province = MapManager.get_province(pid) if MapManager.has_method("get_province") else null
			if pp == null:
				continue
			if bool(pp.is_sea):
				continue
			out.append(pid)
		out.sort()
		return out
	if MapManager.has_method("get_all_provinces"):
		var aps = MapManager.get_all_provinces()
		if typeof(aps) == TYPE_DICTIONARY:
			for pidv in aps.keys():
				var pp: Province = aps[pidv]
				if pp == null:
					continue
				if str(pp.owner_tag).strip_edges().to_upper() != tag:
					continue
				if bool(pp.is_sea):
					continue
				out.append(int(pp.id))
		out.sort()
	return out


func spawn_test_formations_for_country(
	country_tag: String,
	count: int = 6,
	capital_province_id: int = -1,
	owned_land_override: Array = [],
	key_provinces: Array = [],
	border_provinces: Array = [],
) -> void:
	if country_tag.is_empty() or count <= 0:
		return

	var tag := country_tag.strip_edges().to_upper()
	# Prefer explicit owned land from ScenarioLoader (MapManager may not be initialized yet).
	var owned_land: Array[int] = []
	if not owned_land_override.is_empty():
		for raw in owned_land_override:
			var pid := int(raw)
			if pid > 0:
				owned_land.append(pid)
		owned_land.sort()
	else:
		owned_land = collect_owned_land_ids(tag)
	# HOI deploy: capital + industrial hubs + frontline provinces when provided.
	var stations: Array[int] = resolve_stations_hoi_deploy(
		count, capital_province_id, owned_land, key_provinces, border_provinces
	)
	var land_stationed := 0
	var invalid_stations := 0

	var border_set: Dictionary = {}
	for raw_b in border_provinces:
		var bid := int(raw_b)
		if bid > 0:
			border_set[bid] = true

	for i in count:
		var formation := Formation.new()
		formation.formation_id = "%s_formation_%d" % [tag, i]
		formation.country_tag = tag
		formation.formation_type = TEST_FORMATION_TYPES[i % TEST_FORMATION_TYPES.size()]
		# HOI deploy parks later slots on land borders — do not put fleets/TFs on Maginot dirt.
		var preview_station := stations[i] if i < stations.size() else 0
		if preview_station > 0 and border_set.has(preview_station):
			if formation.formation_type in [Formation.TYPE_FLEET, Formation.TYPE_TASK_FORCE]:
				formation.formation_type = Formation.TYPE_DIVISION
		formation.organization = 1.0
		formation.readiness = 1.0
		formation.strength = 1.0

		match formation.formation_type:
			Formation.TYPE_DIVISION:
				formation.name = "Division %d" % i
				var land_missions = [Formation.LAND_MISSION_ASSAULT, Formation.LAND_MISSION_DEFEND, Formation.LAND_MISSION_PATROL, Formation.LAND_MISSION_ARTILLERY_PREP]
				formation.current_land_mission = land_missions[i % land_missions.size()]
				formation.mission_intensity = 0.8 + (i % 3) * 0.3
				if tag == "GER":
					formation.design_id = "panzer_iii_j_medium" if i % 2 == 0 else "tiger_i_heavy_tank"
				elif tag == "ENG":
					formation.design_id = StartingDesignPools.armor("ENG")
				elif tag == "USA":
					formation.design_id = StartingDesignPools.armor("USA")
				elif tag == "FRA":
					formation.design_id = "somua_s35_medium" if i % 2 == 0 else "tiger_i_heavy_tank"
				elif tag == "SOV":
					formation.design_id = "t34_medium_tank" if i % 2 == 0 else "sov_armor_1936"
				elif tag == "ITA":
					formation.design_id = "cv33_tankette" if i % 2 == 0 else "ita_armor_1936"
				elif tag == "JAP":
					formation.design_id = "jap_armor_1936" if i % 2 == 0 else "m3_stuart_light_tank"
				elif tag == "POL":
					formation.design_id = "pol_armor_1936" if i % 2 == 0 else "m3_stuart_light_tank"
				else:
					formation.design_id = minor_land_design_id(tag)
			Formation.TYPE_FLEET:
				formation.name = "Fleet %d" % i
				formation.current_naval_order = Formation.NAVAL_ORDER_SEARCH_PATROL if i % 2 == 0 else Formation.NAVAL_ORDER_SEARCH_AND_DESTROY
				formation.naval_design_id = naval_design_id_for_country(tag, false, i)
			Formation.TYPE_AIR_WING:
				formation.name = "Air Wing %d" % i
				var air_missions = [Formation.AIR_MISSION_RECON, Formation.AIR_MISSION_CLOSE_AIR_SUPPORT, Formation.AIR_MISSION_INTERDICTION, Formation.AIR_MISSION_STRATEGIC_BOMBING, Formation.AIR_MISSION_AIR_SUPERIORITY, Formation.AIR_MISSION_NAVAL_STRIKE]
				formation.current_air_mission = air_missions[i % air_missions.size()]
				formation.mission_intensity = 0.7 + (i % 4) * 0.35
				if tag == "GER":
					formation.air_design_id = "bf109g_fighter" if i % 2 == 0 else "b17g_fortress"
				elif tag == "USA":
					formation.air_design_id = "p51d_mustang" if i % 2 == 0 else "b17g_fortress"
				elif tag == "ENG":
					formation.air_design_id = "spitfire_mk9_fighter"
				elif tag == "SOV":
					formation.air_design_id = "sov_fighter_1936"
				elif tag == "ITA":
					formation.air_design_id = "ita_fighter_1936"
				elif tag == "JAP":
					formation.air_design_id = "a6m_zero_fighter"
				elif tag == "POL":
					formation.air_design_id = "pol_fighter_1936"
				else:
					formation.air_design_id = "bf109_fighter"
			Formation.TYPE_GARRISON:
				formation.name = "Garrison %d" % i
				formation.current_land_mission = Formation.LAND_MISSION_GARRISON
				formation.design_id = "infantry_m1_garand"
			Formation.TYPE_TASK_FORCE:
				formation.name = "Naval Task Force %d" % i
				var orders = [Formation.NAVAL_ORDER_CONVOY_DUTY, Formation.NAVAL_ORDER_AMBUSH, Formation.NAVAL_ORDER_MINELAY, Formation.NAVAL_ORDER_ASW]
				formation.current_naval_order = orders[i % orders.size()]
				formation.naval_design_id = naval_design_id_for_country(tag, true, i)
			_:
				formation.name = "Formation %d" % i

		# Owned-land station (capital preferred). No obsolete demo pids (GER→2 etc.).
		var station_id := stations[i] if i < stations.size() else resolve_station_province_id(capital_province_id, owned_land)
		if station_id > 0:
			formation.stationed_province_id = station_id
			if formation.formation_type in LAND_FORMATION_TYPES:
				land_stationed += 1
		else:
			formation.stationed_province_id = -1
			invalid_stations += 1

		LeaderManager.register_formation(formation)

	print(
		"Spawned %d test formations for %s (owned_land=%d capital=%d land_stationed=%d invalid=%d primary_station=%d)"
		% [
			count,
			tag,
			owned_land.size(),
			capital_province_id,
			land_stationed,
			invalid_stations,
			stations[0] if not stations.is_empty() else -1,
		]
	)
