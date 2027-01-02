# scripts/scenarios/ScenarioFactorySpawner.gd
class_name ScenarioFactorySpawner
extends Node

const DEFAULT_SCENARIO := "1936"
const TOP_INDUSTRIAL_TAGS: Array[String] = ["USA", "GER", "ENG", "SOV", "JAP"]
const TOP_NAVAL_SHIPYARD_TAGS: Array[String] = ["USA", "ENG", "JAP"]
const SECOND_TIER_NAVAL_TAGS: Array[String] = ["GER", "ITA", "FRA"]
const DEFAULT_NAVAL_POWER_TAGS: Array[String] = ["USA", "ENG", "JAP", "GER", "ITA", "FRA"]


func spawn_factories_for_scenario(
	scenario_name: String = DEFAULT_SCENARIO,
	scenario_loader: ScenarioLoader = null,
) -> void:
	var path := "res://data/scenarios/%s.json" % scenario_name
	if not ResourceLoader.exists(path):
		push_warning("ScenarioFactorySpawner: scenario file not found: " + path)
		return

	var parsed: Variant = JsonDataLoader.load_variant(path, false)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("ScenarioFactorySpawner: invalid JSON at " + path)
		return

	var data: Dictionary = parsed
	var factory_manager := _factory_manager()
	if factory_manager == null:
		push_warning("ScenarioFactorySpawner: FactoryManager autoload not available")
		return

	if scenario_loader == null:
		_install_ai_port_lookup(factory_manager)

	if scenario_loader != null:
		factory_manager.set_province_lookup(func(province_id: int) -> Province:
			return scenario_loader.provinces.get(province_id) as Province
		)

	if not data.has("countries"):
		push_warning("ScenarioFactorySpawner: no countries block in " + path)
		return

	# New-campaign init only, and only while the minor-industry switch is on.
	# Switch off returns before this and does not clear, read rules, or touch RNG.
	if _minor_ind_active(scenario_name) and factory_manager.has_method("apply_save_data"):
		factory_manager.apply_save_data({})

	var factories_created := 0
	var shipyards_created := 0
	var provinces_touched := 0
	var per_tag_summary: Dictionary = {}

	for country in _iter_countries(data):
		var country_tag := str(country.get("tag", "")).strip_edges().to_upper()
		if country_tag.is_empty():
			continue

		var is_major_power := bool(country.get("major_power", _default_major_power(country_tag)))
		var is_naval_power := bool(country.get("naval_power", _default_naval_power(country_tag)))
		var industrial_provinces := resolve_industrial_provinces(
			country, country_tag, scenario_loader
		)
		if industrial_provinces.is_empty():
			continue

		var base_factories := _base_factory_count(country, is_major_power, country_tag)
		var province_count := maxi(industrial_provinces.size(), 1)
		var factories_per_province: int = maxi(
			1, int(float(base_factories) / float(province_count)),
		)

		var tag_factories := 0
		var tag_shipyards := 0
		for province_id in industrial_provinces:
			var created: Array[Factory] = factory_manager.register_factories_for_province(
				province_id, country_tag, factories_per_province,
			)
			tag_factories += created.size()
			factories_created += created.size()
			provinces_touched += 1

		if is_naval_power:
			var shipyard_pids := resolve_shipyard_provinces(
				country_tag, industrial_provinces, scenario_loader
			)
			var shipyard_levels := _shipyard_levels_for_country(country_tag)
			for province_id in shipyard_pids:
				var shipyard: Factory = factory_manager.create_shipyard_for_province(
					province_id, country_tag, shipyard_levels,
				)
				if shipyard != null:
					tag_shipyards += 1
					shipyards_created += 1

		per_tag_summary[country_tag] = {
			"factories": tag_factories,
			"shipyards": tag_shipyards,
			"industrial_pids": industrial_provinces.duplicate(),
		}

	print(
		"ScenarioFactorySpawner: %s — %d factories, %d shipyards across %d province entries"
		% [scenario_name, factories_created, shipyards_created, provinces_touched]
	)
	# Evidence for majors (owned-board industrial bootstrap)
	var major_bits: PackedStringArray = []
	for mt in ["GER", "FRA", "ENG", "USA", "SOV", "ITA", "JAP"]:
		var s: Dictionary = per_tag_summary.get(mt, {})
		if s.is_empty():
			major_bits.append("%s fac=0 sy=0" % mt)
		else:
			major_bits.append(
				"%s fac=%d sy=%d pids=%s"
				% [mt, int(s.get("factories", 0)), int(s.get("shipyards", 0)), str(s.get("industrial_pids", []))]
			)
	print("ScenarioFactorySpawner: majors — %s" % ", ".join(major_bits))
	# Auto-seed resource/energy plants from province deposits (steel mills, coal plants, refineries…).
	var plant_report: Dictionary = _auto_seed_resource_plants(scenario_loader, factory_manager)
	if int(plant_report.get("seeded", 0)) > 0:
		print(
			"ScenarioFactorySpawner: resource plants seeded=%d (coal/steel/refinery/… by deposit)"
			% int(plant_report.get("seeded", 0))
		)
	if _minor_ind_active(scenario_name):
		bootstrap_minor_factories(scenario_name, data, scenario_loader, factory_manager)
		if scenario_loader == null:
			grant_minor_starting_agents(scenario_name, null, data)


func _auto_seed_resource_plants(scenario_loader: ScenarioLoader, factory_manager: Node) -> Dictionary:
	if factory_manager == null or not factory_manager.has_method("auto_seed_resource_plants"):
		return {"seeded": 0}
	var payload: Array = []
	var unlocks_by_tag: Dictionary = {}
	if scenario_loader != null and "provinces" in scenario_loader:
		var provs: Variant = scenario_loader.provinces
		if provs is Dictionary:
			for pid_key in (provs as Dictionary):
				var p: Province = (provs as Dictionary)[pid_key] as Province
				if p == null:
					continue
				var tag := str(p.owner_tag).strip_edges().to_upper()
				var res: Dictionary = p.resources if p.resources is Dictionary else {}
				if tag.is_empty() or res.is_empty():
					continue
				payload.append({
					"province_id": int(p.id) if "id" in p else int(pid_key),
					"owner_tag": tag,
					"resources": res,
				})
				if not unlocks_by_tag.has(tag) and typeof(TechnologyManager) != TYPE_NIL:
					var st: Dictionary = TechnologyManager.get_country_state(tag) if TechnologyManager.has_method("get_country_state") else {}
					unlocks_by_tag[tag] = {
						"rule_flags": (st.get("rule_flags", []) as Array).duplicate() if st.get("rule_flags") is Array else [],
						"unlocked_resources": (st.get("unlocked_resources", []) as Array).duplicate() if st.get("unlocked_resources") is Array else [],
						"permanent_modifiers": (st.get("permanent_modifiers", {}) as Dictionary).duplicate(true) if st.get("permanent_modifiers") is Dictionary else {},
					}
	return factory_manager.auto_seed_resource_plants(payload, unlocks_by_tag, 16)


## Pure-callable industrial province resolution (capital + key provinces that exist as land on board).
static func resolve_industrial_province_ids(
	capital_id: int,
	key_province_ids: Array,
	valid_land_ids: Array,
) -> Array[int]:
	var valid: Dictionary = {}
	for raw in valid_land_ids:
		var pid := int(raw)
		if pid > 0:
			valid[pid] = true
	var out: Array[int] = []
	var seen: Dictionary = {}
	if capital_id > 0 and (valid.is_empty() or valid.has(capital_id)):
		out.append(capital_id)
		seen[capital_id] = true
	for raw in key_province_ids:
		var pid := int(raw)
		if pid <= 0 or seen.has(pid):
			continue
		if not valid.is_empty() and not valid.has(pid):
			continue
		out.append(pid)
		seen[pid] = true
	return out


func resolve_industrial_provinces(
	country: Dictionary,
	country_tag: String,
	scenario_loader: ScenarioLoader,
) -> Array[int]:
	var capital := int(country.get("capital_province_id", 0))
	var keys: Array = []
	var key_raw: Variant = country.get("key_provinces", [])
	if typeof(key_raw) == TYPE_ARRAY:
		keys = key_raw as Array
	var valid_land: Array = []
	if scenario_loader != null:
		for pid in scenario_loader.provinces.keys():
			var p: Province = scenario_loader.provinces[pid]
			if p == null or p.is_sea:
				continue
			# Prefer provinces already owned by tag after ownership apply
			var ot := str(p.owner_tag).strip_edges().to_upper()
			if not ot.is_empty() and ot != country_tag:
				continue
			valid_land.append(int(p.id))
	var resolved := resolve_industrial_province_ids(capital, keys, valid_land)
	# If capital not owned yet (ordering edge), still use capital if it exists on board as land
	if resolved.is_empty() and scenario_loader != null and capital > 0:
		var cp: Province = scenario_loader.provinces.get(capital) as Province
		if cp != null and not cp.is_sea:
			resolved = [capital] as Array[int]
	return resolved


func resolve_shipyard_provinces(
	country_tag: String,
	industrial_provinces: Array[int],
	scenario_loader: ScenarioLoader,
) -> Array[int]:
	var out: Array[int] = []
	var seen: Dictionary = {}
	# Prefer industrial list that already has port access
	for province_id in industrial_provinces:
		if _province_has_port(province_id, {}, scenario_loader):
			if not seen.has(province_id):
				out.append(province_id)
				seen[province_id] = true
	if not out.is_empty():
		return out
	# Scan owned land for ports / coastal.
	# A null loader has no province ports. Switch off returns empty here, before any port file is read.
	if scenario_loader == null:
		if OS.get_environment("EOA_AI_PRODUCTION").strip_edges() != "1":
			return out
		var picked: int = _lowest_owned_economy_port(country_tag)
		if picked > 0:
			out.append(picked)
		return out
	var coastal: Array[int] = []
	for pid in scenario_loader.provinces.keys():
		var p: Province = scenario_loader.provinces[pid]
		if p == null or p.is_sea:
			continue
		if str(p.owner_tag).strip_edges().to_upper() != country_tag:
			continue
		if p.resolve_has_port() or p.has_port:
			coastal.append(int(p.id))
	coastal.sort()
	# One primary shipyard site is enough for bootstrap
	if not coastal.is_empty():
		out.append(coastal[0])
	return out


func _iter_countries(data: Dictionary) -> Array:
	var out: Array = []
	var countries_block: Variant = data.get("countries", [])
	if typeof(countries_block) == TYPE_ARRAY:
		for country in countries_block:
			if typeof(country) == TYPE_DICTIONARY:
				out.append(country)
	elif typeof(countries_block) == TYPE_DICTIONARY:
		for tag in countries_block:
			var country: Variant = countries_block[tag]
			if typeof(country) != TYPE_DICTIONARY:
				continue
			var d: Dictionary = country as Dictionary
			if not d.has("tag"):
				d["tag"] = str(tag)
			out.append(d)
	return out


func _base_factory_count(country: Dictionary, is_major_power: bool, country_tag: String) -> int:
	var industrial_weight := maxi(int(country.get("industrial_weight", 1)), 1)
	var base_factories := 2
	if is_major_power:
		base_factories = 6
	if country_tag in TOP_INDUSTRIAL_TAGS:
		base_factories += 3
	return base_factories * industrial_weight


func _shipyard_levels_for_country(country_tag: String) -> int:
	if country_tag in TOP_NAVAL_SHIPYARD_TAGS:
		return 5
	if country_tag in SECOND_TIER_NAVAL_TAGS:
		return 4
	return 3


func _default_major_power(country_tag: String) -> bool:
	return country_tag in TOP_INDUSTRIAL_TAGS


func _default_naval_power(country_tag: String) -> bool:
	return country_tag in DEFAULT_NAVAL_POWER_TAGS


func _province_has_port(
	province_id: int,
	_scenario_data: Dictionary,
	scenario_loader: ScenarioLoader,
) -> bool:
	if scenario_loader != null and scenario_loader.provinces.has(province_id):
		var province: Province = scenario_loader.provinces[province_id]
		return province != null and province.resolve_has_port()
	return false


func _factory_manager() -> Node:
	var tree := Engine.get_main_loop()
	if tree == null:
		return null
	return tree.root.get_node_or_null("/root/FactoryManager")


static var _ai_ports_ready: bool = false
static var _ai_port_ids: Array[int] = []
static var _ai_port_set: Dictionary = {}
static var _ai_owners: Dictionary = {}


func _install_ai_port_lookup(factory_manager: Node) -> void:
	if OS.get_environment("EOA_AI_PRODUCTION").strip_edges() != "1":
		return
	if factory_manager == null or not factory_manager.has_method("set_province_lookup"):
		return
	var existing: Variant = factory_manager.get("_province_lookup")
	if existing is Callable and (existing as Callable).is_valid():
		return
	_ensure_ai_port_cache()
	factory_manager.set_province_lookup(func(province_id: int) -> Province:
		return ScenarioFactorySpawner.province_for_ai_port(province_id)
	)


static func province_for_ai_port(province_id: int) -> Province:
	_ensure_ai_port_cache()
	var province := Province.new()
	province.id = province_id
	province.is_sea = false
	province.has_port = _ai_port_set.has(province_id)
	province.owner_tag = _ai_owner_for(province_id)
	return province


static func _lowest_owned_economy_port(country_tag: String) -> int:
	_ensure_ai_port_cache()
	var want := country_tag.strip_edges().to_upper()
	for pid in _ai_port_ids:
		if _ai_owner_for(pid) == want:
			return pid
	return -1


static func _ai_owner_for(pid: int) -> String:
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province_owner"):
		var live := str(MapManager.get_province_owner(pid)).strip_edges().to_upper()
		if not live.is_empty():
			return live
	return str(_ai_owners.get(pid, "")).strip_edges().to_upper()


static func _ensure_ai_port_cache() -> void:
	if _ai_ports_ready:
		return
	_ai_ports_ready = true
	var econ_v: Variant = JsonDataLoader.load_variant(
		"res://data/provinces_world_accurate/province_economy_layer.json", false
	)
	var ids: Array[int] = []
	if econ_v is Dictionary:
		var rows_v: Variant = (econ_v as Dictionary).get("provinces", {})
		if rows_v is Dictionary:
			for key in (rows_v as Dictionary).keys():
				var row_v: Variant = (rows_v as Dictionary)[key]
				if not (row_v is Dictionary):
					continue
				if int((row_v as Dictionary).get("port_level", 0)) <= 0:
					continue
				var pid := int(str(key))
				if pid <= 0 or _ai_port_set.has(pid):
					continue
				_ai_port_set[pid] = true
				ids.append(pid)
	ids.sort()
	_ai_port_ids = ids
	var own_v: Variant = JsonDataLoader.load_variant(
		"res://data/provinces_world_accurate/province_ownership_1936.json", false
	)
	if not (own_v is Dictionary):
		return
	var owners_v: Variant = (own_v as Dictionary).get("owners", {})
	if not (owners_v is Dictionary):
		return
	for key in (owners_v as Dictionary).keys():
		var pid := int(str(key))
		if pid <= 0:
			continue
		_ai_owners[pid] = str((owners_v as Dictionary)[key]).strip_edges().to_upper()

const TECH_MINOR_IND_ENV := "EOA_TECH_MINOR_IND"
const TECH_MINOR_IND_SCENARIO := "world_accurate"
const _ANACHRONISM_TAGS: Array[String] = [
	"SVN", "SRO", "SER", "SVK", "MKD", "MNE", "CRO", "BIH", "KOS", "SRB", "SLO",
]
const _BOOTSTRAP_FIELDS: Array[String] = [
	"high_economy_factories", "high_population", "high_count",
	"mid_economy_factories", "mid_count", "low_count",
]


## Switch default is off. Any value other than "1" (including unset, empty, and 0) is off.
static func tech_minor_ind_enabled() -> bool:
	return OS.get_environment(TECH_MINOR_IND_ENV).strip_edges() == "1"


static func _minor_ind_active(scenario_name: String) -> bool:
	if not tech_minor_ind_enabled():
		return false
	return scenario_name == TECH_MINOR_IND_SCENARIO


## Economy-layer factories and owner/controller population. Missing or invalid rules return 0.
static func minor_factory_count(economy_factories: int, population: int, rules: Dictionary) -> int:
	if not _bootstrap_rules_valid(rules):
		return 0
	var high_fac := int(rules["high_economy_factories"])
	var high_pop := int(rules["high_population"])
	if economy_factories >= high_fac and population >= high_pop:
		return int(rules["high_count"])
	if economy_factories >= int(rules["mid_economy_factories"]):
		return int(rules["mid_count"])
	return int(rules["low_count"])


static func _bootstrap_rules_valid(rules: Dictionary) -> bool:
	for key in _BOOTSTRAP_FIELDS:
		if not rules.has(key):
			return false
		var value: Variant = rules[key]
		if typeof(value) == TYPE_INT:
			if int(value) < 0:
				return false
			continue
		if typeof(value) == TYPE_FLOAT and is_equal_approx(float(value), roundf(float(value))):
			if float(value) < 0.0:
				return false
			continue
		return false
	return true


static func anachronism_tags() -> Array[String]:
	return _ANACHRONISM_TAGS.duplicate()


static func listed_country_tags(data: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var block: Variant = data.get("countries", [])
	if typeof(block) != TYPE_ARRAY:
		return out
	for entry_v in block as Array:
		if typeof(entry_v) != TYPE_DICTIONARY:
			continue
		var tag := str((entry_v as Dictionary).get("tag", "")).strip_edges().to_upper()
		if not tag.is_empty():
			out[tag] = true
	return out


## Owner board for the null-loader path. Same fields the scenario loader copies from the layers.
static func load_world_accurate_owner_board() -> Dictionary:
	var board: Dictionary = {}
	var own_v: Variant = JsonDataLoader.load_variant(
		"res://data/provinces_world_accurate/province_ownership_1936.json", false
	)
	var econ_v: Variant = JsonDataLoader.load_variant(
		"res://data/provinces_world_accurate/province_economy_layer.json", false
	)
	if typeof(own_v) != TYPE_DICTIONARY or typeof(econ_v) != TYPE_DICTIONARY:
		return board
	var owners_v: Variant = (own_v as Dictionary).get("owners", {})
	var rows_v: Variant = (econ_v as Dictionary).get("provinces", {})
	if typeof(owners_v) != TYPE_DICTIONARY or typeof(rows_v) != TYPE_DICTIONARY:
		return board
	var owners: Dictionary = owners_v
	var rows: Dictionary = rows_v
	for key in owners.keys():
		var pid := int(str(key))
		if pid <= 0 or pid >= 950000:
			continue
		var tag := str(owners[key]).strip_edges().to_upper()
		if tag.is_empty():
			continue
		var row_v: Variant = rows.get(str(pid), {})
		var row: Dictionary = row_v as Dictionary if typeof(row_v) == TYPE_DICTIONARY else {}
		var province := Province.new()
		province.id = pid
		province.owner_tag = tag
		province.controller_tag = tag
		province.factories = int(row.get("factories", 0))
		province.population = int(row.get("population", row.get("pop", 100000)))
		province.is_sea = false
		province.domain = "land"
		var terrain := str(row.get("terrain", "")).to_lower()
		if terrain == "sea" or terrain == "ocean":
			province.is_sea = true
			province.domain = "sea"
		board[pid] = province
	return board


static func owner_economy_stats(board: Dictionary) -> Dictionary:
	var stats: Dictionary = {}
	var pids: Array = board.keys()
	pids.sort()
	for pid_v in pids:
		var pid := int(pid_v)
		var province: Province = board[pid_v] as Province
		if province == null or not _counts_as_land(province, pid):
			continue
		var tag := str(province.owner_tag).strip_edges().to_upper()
		if tag.is_empty():
			continue
		if not stats.has(tag):
			stats[tag] = {"factories": 0, "population": 0, "land": []}
		var row: Dictionary = (stats[tag] as Dictionary).duplicate()
		var land: Array = (row.get("land", []) as Array).duplicate()
		land.append(pid)
		row["land"] = land
		row["factories"] = int(row.get("factories", 0)) + int(province.factories)
		var ctrl := str(province.controller_tag).strip_edges().to_upper()
		if ctrl.is_empty() or ctrl == tag:
			row["population"] = int(row.get("population", 0)) + int(province.population)
		stats[tag] = row
	return stats


static func _counts_as_land(province: Province, pid: int) -> bool:
	if province.is_sea or pid >= 950000:
		return false
	var terrain := str(province.terrain).to_lower()
	if terrain == "sea" or terrain == "ocean":
		return false
	var domain := str(province.domain).to_lower()
	if domain == "sea" or domain == "strait" or domain == "ocean":
		return false
	return true


static func _province_owned_land(board: Dictionary, tag: String, pid: int) -> bool:
	if pid <= 0 or not board.has(pid):
		return false
	var province: Province = board[pid] as Province
	if province == null or not _counts_as_land(province, pid):
		return false
	return str(province.owner_tag).strip_edges().to_upper() == tag.strip_edges().to_upper()


static func _country_capital_id(loader: ScenarioLoader, tag: String) -> int:
	if loader == null or not loader.countries.has(tag):
		return -1
	var entry: Variant = loader.countries[tag]
	if typeof(entry) == TYPE_DICTIONARY:
		return int((entry as Dictionary).get("capital_province_id", -1))
	if entry == null:
		return -1
	var as_obj: Object = entry as Object
	if as_obj == null:
		return -1
	return int(as_obj.get("capital_province_id"))


static func _picker_host(loader: ScenarioLoader, board: Dictionary, reuse: ScenarioLoader) -> ScenarioLoader:
	if loader != null and not loader.provinces.is_empty():
		if loader.province_city_layer.is_empty():
			loader.current_province_data_dir = "provinces_world_accurate"
			loader._load_city_layer("provinces_world_accurate")
		return loader
	if reuse != null:
		return reuse
	var host := ScenarioLoader.new()
	host.current_province_data_dir = "provinces_world_accurate"
	host.provinces = board
	host._load_city_layer("provinces_world_accurate")
	return host


static func _lowest_pid(land: Array) -> int:
	if land.is_empty():
		return -1
	var copy: Array = land.duplicate()
	copy.sort()
	return int(copy[0])


## Startup initialization for a new world_accurate campaign. Not a player command.
## Returns the number of standard factories created. Switch off returns 0 before reading rules.
func bootstrap_minor_factories(
	scenario_name: String,
	data: Dictionary,
	loader: ScenarioLoader,
	factory_manager: Node,
) -> int:
	if not _minor_ind_active(scenario_name):
		return 0
	if factory_manager == null or not factory_manager.has_method("register_factories_for_province"):
		return 0
	var rules_v: Variant = data.get("minor_factory_bootstrap", null)
	if typeof(rules_v) != TYPE_DICTIONARY or not _bootstrap_rules_valid(rules_v):
		push_warning("ScenarioFactorySpawner: minor_factory_bootstrap missing or invalid; skipping")
		return 0
	var rules: Dictionary = rules_v
	var board := _board_for(loader)
	if board.is_empty():
		push_warning("ScenarioFactorySpawner: no province board for minor factory bootstrap")
		return 0
	var listed := listed_country_tags(data)
	var stats := owner_economy_stats(board)
	var tags: Array[String] = []
	for key in stats.keys():
		tags.append(str(key))
	tags.sort()
	var host: ScenarioLoader = _picker_host(loader, board, null)
	var created_host := host != loader
	var created := 0
	var nations := 0
	var fallbacks := 0
	var bits: PackedStringArray = PackedStringArray()
	for tag in tags:
		if listed.has(tag) or tag in _ANACHRONISM_TAGS:
			continue
		var row_v: Variant = stats.get(tag, {})
		if typeof(row_v) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = row_v
		var land: Array = row.get("land", [])
		if land.is_empty():
			continue
		if _owner_has_non_plant_factory(factory_manager, tag):
			continue
		var count := minor_factory_count(int(row.get("factories", 0)), int(row.get("population", 0)), rules)
		if count <= 0:
			continue
		var chosen := _choose_minor_capital(tag, loader, board, host, land)
		var capital := int(chosen.get("pid", -1))
		var used_fallback := bool(chosen.get("fallback", false))
		if capital <= 0 or not _province_owned_land(board, tag, capital):
			push_warning("ScenarioFactorySpawner: no owned land capital for %s; skipping factories" % tag)
			continue
		if used_fallback:
			fallbacks += 1
			print("ScenarioFactorySpawner: minor capital fallback tag=%s pid=%d" % [tag, capital])
		var made: Variant = factory_manager.call("register_factories_for_province", capital, tag, count)
		var made_n := 0
		if made is Array:
			made_n = (made as Array).size()
		created += made_n
		nations += 1
		bits.append("%s=%d@%d" % [tag, made_n, capital])
	if created_host and host != null and is_instance_valid(host):
		host.free()
	print(
		"ScenarioFactorySpawner: minor factories created=%d nations=%d fallbacks=%d %s"
		% [created, nations, fallbacks, ", ".join(bits)]
	)
	return created


func resolve_minor_capital(tag: String, loader: ScenarioLoader, board: Dictionary) -> int:
	var stats := owner_economy_stats(board)
	var land: Array = []
	var row_v: Variant = stats.get(tag.strip_edges().to_upper(), {})
	if typeof(row_v) == TYPE_DICTIONARY:
		land = (row_v as Dictionary).get("land", [])
	var host: ScenarioLoader = _picker_host(loader, board, null)
	var created_host := host != loader
	var chosen := _choose_minor_capital(tag, loader, board, host, land)
	if created_host and host != null and is_instance_valid(host):
		host.free()
	return int(chosen.get("pid", -1))


func _choose_minor_capital(
	tag: String,
	loader: ScenarioLoader,
	board: Dictionary,
	host: ScenarioLoader,
	land: Array,
) -> Dictionary:
	var picked := _resolve_minor_capital(tag, loader, board, host)
	if picked > 0:
		return {"pid": picked, "fallback": false}
	# No resolved capital: use the most developed owned land province
	# (infrastructure, then development level, then population; ties go to the lowest id).
	var developed := _most_developed_owned_pid(board, tag, land)
	if developed > 0:
		return {"pid": developed, "fallback": true}
	# Only when no owned land province carries development data: lowest owned id.
	var lowest := _lowest_pid(land)
	if lowest > 0 and _province_owned_land(board, tag, lowest):
		return {"pid": lowest, "fallback": true}
	return {"pid": -1, "fallback": false}


## Development rank of one owned land province: [infrastructure, development_level, population].
## Reads the province fields when the loader filled them; otherwise the world_accurate
## economy layer, so the loader and null-loader boards rank the same province.
static func _development_rank(province: Province, pid: int, econ_rows: Dictionary) -> Array:
	var row_v: Variant = econ_rows.get(str(pid), null)
	var row: Dictionary = row_v as Dictionary if typeof(row_v) == TYPE_DICTIONARY else {}
	var infra := int(province.infrastructure)
	var dev := int(province.development_level)
	if not row.is_empty():
		infra = int(row.get("infrastructure", row.get("infra", infra)))
		dev = int(round(float(row.get("development_level", row.get("dev", dev)))))
	return [infra, dev, int(province.population)]


static func _economy_rows() -> Dictionary:
	var econ_v: Variant = JsonDataLoader.load_variant(
		"res://data/provinces_world_accurate/province_economy_layer.json", false
	)
	if typeof(econ_v) != TYPE_DICTIONARY:
		return {}
	var rows_v: Variant = (econ_v as Dictionary).get("provinces", {})
	return rows_v as Dictionary if typeof(rows_v) == TYPE_DICTIONARY else {}


## Owned land province with the highest development. Deterministic: higher
## infrastructure, then development level, then population, then lower province id.
## Returns -1 when no owned land province has development data.
static func _most_developed_owned_pid(board: Dictionary, tag: String, land: Array) -> int:
	var econ_rows := _economy_rows()
	var best := -1
	var best_rank: Array = []
	var pids: Array = land.duplicate()
	pids.sort()
	for pid_v in pids:
		var pid := int(pid_v)
		if not _province_owned_land(board, tag, pid):
			continue
		var province: Province = board[pid] as Province
		if province == null:
			continue
		var rank := _development_rank(province, pid, econ_rows)
		if int(rank[0]) <= 0 and int(rank[1]) <= 0 and int(rank[2]) <= 0:
			continue
		if best < 0 or _rank_better(rank, best_rank):
			best = pid
			best_rank = rank
	return best


static func _rank_better(rank: Array, best_rank: Array) -> bool:
	for i in range(3):
		if int(rank[i]) != int(best_rank[i]):
			return int(rank[i]) > int(best_rank[i])
	return false


func _resolve_minor_capital(tag: String, loader: ScenarioLoader, board: Dictionary, host: ScenarioLoader) -> int:
	var from_country := _country_capital_id(loader, tag)
	if _province_owned_land(board, tag, from_country):
		return from_country
	var picker: ScenarioLoader = host
	if picker == null:
		picker = _picker_host(loader, board, null)
	if picker == null:
		return -1
	var picked := picker._pick_best_capital_province_id(tag)
	if _province_owned_land(board, tag, picked):
		return picked
	return -1


func _board_for(loader: ScenarioLoader) -> Dictionary:
	if loader != null and not loader.provinces.is_empty():
		return loader.provinces
	return load_world_accurate_owner_board()


static func _owner_has_non_plant_factory(factory_manager: Node, tag: String) -> bool:
	var facs: Variant = factory_manager.get("factories")
	if typeof(facs) != TYPE_DICTIONARY:
		return false
	var want := tag.strip_edges().to_upper()
	for fid in (facs as Dictionary).keys():
		var factory: Variant = (facs as Dictionary)[fid]
		if factory == null:
			continue
		if str(factory.get("owner_tag")).strip_edges().to_upper() != want:
			continue
		if factory_manager.has_method("is_resource_plant") and bool(factory_manager.call("is_resource_plant", factory)):
			continue
		return true
	return false


## One recruited agent for each land-owning synthesized minor that has none.
## Does not clear rosters. Callers that want a fresh campaign clear agents first.
static func grant_minor_starting_agents(
	scenario_name: String,
	loader: ScenarioLoader,
	scenario_data: Dictionary = {},
) -> int:
	if not tech_minor_ind_enabled():
		return 0
	if scenario_name != TECH_MINOR_IND_SCENARIO:
		return 0
	var agent_manager := _agent_manager()
	if agent_manager == null or not agent_manager.has_method("recruit_agent"):
		return 0
	var data := scenario_data
	if data.is_empty():
		var parsed: Variant = JsonDataLoader.load_variant(
			"res://data/scenarios/world_accurate.json", false
		)
		if typeof(parsed) == TYPE_DICTIONARY:
			data = parsed
	var listed := listed_country_tags(data)
	var board: Dictionary = {}
	if loader != null and not loader.provinces.is_empty():
		board = loader.provinces
	else:
		board = load_world_accurate_owner_board()
	var stats := owner_economy_stats(board)
	var tags: Array[String] = []
	for key in stats.keys():
		tags.append(str(key))
	tags.sort()
	var recruited := 0
	for tag in tags:
		if listed.has(tag) or tag in _ANACHRONISM_TAGS:
			continue
		var row_v: Variant = stats.get(tag, {})
		if typeof(row_v) != TYPE_DICTIONARY:
			continue
		var land: Array = (row_v as Dictionary).get("land", [])
		if land.is_empty():
			continue
		var existing: Variant = agent_manager.call("get_agents_for_country", tag)
		if existing is Array and (existing as Array).size() > 0:
			continue
		var agent: Variant = agent_manager.call("recruit_agent", tag, true)
		if agent != null:
			recruited += 1
	print("ScenarioFactorySpawner: minor agents recruited=%d" % recruited)
	return recruited


static func _agent_manager() -> Node:
	var tree := Engine.get_main_loop()
	if tree == null or not (tree is SceneTree):
		return null
	return (tree as SceneTree).root.get_node_or_null("/root/AgentManager")
