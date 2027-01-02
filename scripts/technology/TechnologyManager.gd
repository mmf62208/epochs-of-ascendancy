# scripts/technology/TechnologyManager.gd
extends Node

## Research trees, per-country progress, RP pool, and unlock application (Phase A).

signal research_started(country_tag: String, tech_id: String)
signal research_completed(country_tag: String, tech_id: String)
signal technology_unlocked(country_tag: String, tech_id: String, unlock: Dictionary)
signal research_state_changed(country_tag: String)
signal research_progress_changed(country_tag: String)
signal agent_tech_state_changed(country_tag: String)

const TREES_DIR := "res://data/technology/trees/"
const STARTING_DIR := "res://data/technology/starting/"
const DAYS_PER_YEAR := 365.0
const DEFAULT_RESEARCH_SLOTS := 2
const BASE_RP_PER_DAY := 1.0
## Idle-slot grace: bank up to 30 calendar days of country RP for the player only.
## AI countries never accrue or pour so multi_ai_decisions stay pinned.
const BANKED_RP_MAX_DAYS := 30

const AI_RESEARCH_ENV := "EOA_AI_RESEARCH"
const AI_RESEARCH_NEUTRAL_WEIGHT := 1.0
const AI_RESEARCH_NAVAL_POWERS: Array[String] = ["ENG", "JAP", "USA", "ITA"]
## Front categories. Electronics is the radio/radar/sonar column; trees do not split radio.
const AI_RESEARCH_WAR_CATEGORIES: Array[String] = ["armor", "air", "land_doctrine", "electronics"]
## No res://data/focus_trees/*_1936.json (only *_1910.json). This is the priority table.
## Unlisted nations and categories use AI_RESEARCH_NEUTRAL_WEIGHT.
## SIM-15 resolve_unit_designs is absent; picks use get_node_status / can_research.
const AI_RESEARCH_WEIGHTS := {
	"GER": {
		"armor": 3.0, "air": 3.0, "naval": 1.0, "industry": 2.5,
		"electronics": 1.0, "land_doctrine": 2.0, "strategic": 0.5,
	},
	"SOV": {
		"armor": 2.5, "air": 1.5, "naval": 0.5, "industry": 3.0,
		"electronics": 1.0, "land_doctrine": 2.0, "strategic": 0.5,
	},
	"JAP": {
		"armor": 0.8, "air": 2.5, "naval": 3.0, "industry": 1.5,
		"electronics": 1.0, "land_doctrine": 1.0, "strategic": 0.3,
	},
	"ENG": {
		"armor": 1.0, "air": 2.5, "naval": 3.0, "industry": 1.5,
		"electronics": 3.0, "land_doctrine": 1.0, "strategic": 0.3,
	},
	"USA": {
		"armor": 1.0, "air": 1.5, "naval": 2.0, "industry": 3.0,
		"electronics": 1.0, "land_doctrine": 1.0, "strategic": 0.5,
	},
	"FRA": {
		"armor": 1.5, "air": 1.2, "naval": 1.0, "industry": 1.5,
		"electronics": 1.0, "land_doctrine": 3.0, "strategic": 0.3,
	},
	"ITA": {
		"armor": 0.8, "air": 2.5, "naval": 2.5, "industry": 1.2,
		"electronics": 1.0, "land_doctrine": 1.0, "strategic": 0.3,
	},
	"POL": {
		"armor": 1.5, "air": 1.5, "naval": 0.5, "industry": 2.0,
		"electronics": 1.2, "land_doctrine": 2.0, "strategic": 0.2,
	},
}

# Diffusion thresholds (tunable for balance - per user: protect single-rush rewards, allow high-adoption early bonuses)
const DIFFUSION_MIN_COMPLETERS := 3  # Count bonuses require this many nations before kicking in (lowered per user; protects vs 1-2 rushes but allows earlier with 3+)
const DIFFUSION_HIGH_ADOPTION := 5   # If this many+ have it, 1-year-behind nations get early catch-up discount (widespread knowledge helps; lowered per user for advancing ahead penalty)

const DOMAIN_ORDER: Array[String] = [
	"all",
	"support",
	"industry",
	"land_equipment",
	"naval_equipment",
	"air_equipment",
	"space_equipment",
	"doctrine",
	"strategic_future",
]

const DOCTRINE_DOMAIN_IDS: Array[String] = [
	"land_doctrine",
	"naval_doctrine",
	"air_doctrine",
	"space_doctrine",
]

## Epoch floors: Cold War / information / far-future techs stay out of 1936 lists.
const EPOCH_UNLOCK_YEAR := {
	"cold_war": 1945,
	"modern": 1970,
	"information": 1990,
	"near_future": 2020,
	"far_future": 2040,
}
## Tier-3 foreign doctrines (Soviet Deep Battle is not researchable for 1936 Italy).
const DOCTRINE_NATION_LOCKS := {
	"deep_battle": ["SOV"],
}

## Era swimlanes for graph/list filtering (Phase C).
const ERA_SWIMLANES: Array[Dictionary] = [
	{"key": "all", "label": "All eras"},
	{"key": "pre_war", "label": "1900–1918"},
	{"key": "interwar", "label": "1919–1938"},
	{"key": "industrial_war", "label": "1936–1955"},
	{"key": "cold_war", "label": "1946–1989"},
	{"key": "modern", "label": "1970–2010"},
	{"key": "information", "label": "1990–2030"},
	{"key": "near_future", "label": "2020–2040"},
	{"key": "far_future", "label": "2040–2050+"},
]

var technology_nodes: Dictionary = {}
var country_state: Dictionary = {}
var _ai_research_commands: Array[Dictionary] = []
var custom_tech_nodes: Dictionary = {}  # runtime "custom" techs for editable in-game tweaks (merged to get_editable; persist via country_state or separate in Save)

## template_id -> tech_id that grants the design (built from tree data)
var _gated_unit_designs: Dictionary = {}
## production_category -> true when any tech unlocks the category
var _gated_production_categories: Dictionary = {}

var _current_year: int = 1936
var _last_year_ticked: int = -1  # Dedup guard: TM + Leader year signals both connected during transition
var _unlock_registry := TechnologyUnlockRegistry.new()


func _ready() -> void:
	_load_all_trees()
	_rebuild_unlock_indices()
	if custom_tech_nodes.is_empty():
		custom_tech_nodes = {}  # editable customs live here + merged on queries
	if not research_completed.is_connected(_on_research_completed_toast):
		research_completed.connect(_on_research_completed_toast)

	# Prefer central TimeManager when available (migration path toward single source of truth).
	if typeof(TimeManager) != TYPE_NIL:
		_current_year = TimeManager.get_current_year()
	elif typeof(LeaderManager) != TYPE_NIL:
		_current_year = LeaderManager.get_current_year()

	# Primary listener: TimeManager (central clock)
	if typeof(TimeManager) != TYPE_NIL:
		if not TimeManager.game_year_advanced.is_connected(_on_game_year_advanced):
			TimeManager.game_year_advanced.connect(_on_game_year_advanced)

	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_signal("game_day_advanced"):
		if not TimeManager.game_day_advanced.is_connected(_on_game_day_advanced_research):
			TimeManager.game_day_advanced.connect(_on_game_day_advanced_research)

	# Backward-compat listener during transition
	if typeof(LeaderManager) != TYPE_NIL:
		if not LeaderManager.game_year_advanced.is_connected(_on_game_year_advanced):
			LeaderManager.game_year_advanced.connect(_on_game_year_advanced)

	print("TechnologyManager: Loaded %d technology nodes" % technology_nodes.size())
	if OS.get_environment("EOA_HEADLESS_EVIDENCE").strip_edges() == "1" or OS.get_environment("EOA_TEST_SAVE_LOAD").strip_edges() == "1":
		var has_diesel := technology_nodes.has("diesel_engine_1912")
		var has_nuke := technology_nodes.has("nuclear_marine_propulsion_1955")
		var has_comp := technology_nodes.has("computer_controlled_engines_1965")
		var has_synth := technology_nodes.has("synthetic_fuel_1917")
		var has_diesel_mini := technology_nodes.has("diesel_minaturization_1935")
		print("[ENGINE TECH LOAD EVIDENCE] diesel=", has_diesel, " synth=", has_synth, " diesel_minaturization_cross=", has_diesel_mini, " nuclear=", has_nuke, " computers=", has_comp, " (power system: fuel_efficiency/speed/power via modules+aggregation; map resources + synth development speed paths; computer gate for robotics; tradeoffs explicit in prereqs/cross)")


func _on_game_year_advanced(year: int) -> void:
	if year == _last_year_ticked:
		return
	_last_year_ticked = year
	set_current_year(year)
	# T0-1: research now advances one day at a time (daily tick below) instead of
	# a single +365 lump on 1 January, which left live research at 0% all year.


func set_current_year(year: int) -> void:
	_current_year = maxi(year, 1)


func get_current_year() -> int:
	return _current_year


# === Loading ===

func _load_all_trees() -> void:
	technology_nodes.clear()
	var dir := DirAccess.open(TREES_DIR)
	if dir == null:
		push_warning("TechnologyManager: Cannot open %s" % TREES_DIR)
		return
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".json"):
			if ".example." in file_name:
				file_name = dir.get_next()
				continue
			_merge_tree_file(TREES_DIR + file_name)
		file_name = dir.get_next()
	dir.list_dir_end()
	_rebuild_unlock_indices()


func _merge_tree_file(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var parsed: Variant = JsonDataLoader.load_variant(path, false)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("TechnologyManager: Invalid tree JSON at %s" % path)
		return
	for key in (parsed as Dictionary).keys():
		if str(key).begins_with("_"):
			continue
		var node: Dictionary = (parsed as Dictionary)[key] as Dictionary
		var tech_id := str(node.get("id", key))
		node["id"] = tech_id
		technology_nodes[tech_id] = node


func _rebuild_unlock_indices() -> void:
	_gated_unit_designs.clear()
	_gated_production_categories.clear()
	for tech_id in technology_nodes.keys():
		var node: Dictionary = technology_nodes[tech_id] as Dictionary
		for raw in node.get("unlocks", []) as Array:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var unlock: Dictionary = raw as Dictionary
			match str(unlock.get("type", "")):
				"unit_design":
					for template_id in _template_ids_from_unlock(unlock):
						_gated_unit_designs[template_id] = tech_id
				"production_category":
					var category := str(unlock.get("category", ""))
					if not category.is_empty():
						_gated_production_categories[category] = true


func _template_ids_from_unlock(unlock: Dictionary) -> Array[String]:
	var ids: Array[String] = []
	if unlock.has("template_ids"):
		for raw in unlock.get("template_ids", []) as Array:
			ids.append(str(raw))
	elif unlock.has("template_id"):
		ids.append(str(unlock.get("template_id", "")))
	return ids


# === Country state ===

func _ensure_country(tag: String) -> Dictionary:
	if country_state.has(tag):
		return country_state[tag] as Dictionary
	var state := {
		"completed": {},
		"active": [],
		"permanent_modifiers": {},
		"unlocked_doctrine_keys": [],
		"division_capabilities": [],
		"unlocked_agent_missions": [],
		"unlocked_unit_designs": [],
		"unlocked_factory_types": [],
		"unlocked_resources": [],
		"unlocked_production_categories": {},
		"unlocked_division_templates": [],
		"rule_flags": [],
		"deferred_unlocks": [],
		"doctrine_xp": 0,
		"stolen_progress_bank": {},
		"compromised_tech": {},
		"tech_intel_rp_bonus": 0.0,
		"tech_theft_protection_until": 0,
		"agent_tech_log": [],
		"research_slots": DEFAULT_RESEARCH_SLOTS,
		"banked_rp": 0.0,
	}
	country_state[tag] = state
	_migrate_legacy_state(tag, state)
	return state


func _migrate_legacy_state(tag: String, state: Dictionary) -> void:
	if state.has("pending_production_unlocks"):
		for raw in state.get("pending_production_unlocks", []) as Array:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var entry: Dictionary = raw as Dictionary
			var unlock_type := str(entry.get("type", ""))
			var data: Dictionary = entry.get("data", {}) as Dictionary
			if not data.has("type"):
				data["type"] = unlock_type
			_unlock_registry.apply_unlock(tag, "legacy", data, state)
		state.erase("pending_production_unlocks")
	for key in [
		"unlocked_unit_designs",
		"unlocked_factory_types",
		"unlocked_resources",
		"unlocked_division_templates",
		"rule_flags",
	]:
		if not state.has(key):
			state[key] = []
	if not state.has("unlocked_production_categories"):
		state["unlocked_production_categories"] = {}
	for key in ["stolen_progress_bank", "compromised_tech", "agent_tech_log"]:
		if not state.has(key):
			state[key] = {} if key != "agent_tech_log" else []
	if not state.has("tech_intel_rp_bonus"):
		state["tech_intel_rp_bonus"] = 0.0
	if not state.has("tech_theft_protection_until"):
		state["tech_theft_protection_until"] = 0
	if not state.has("banked_rp"):
		state["banked_rp"] = 0.0


func get_country_state(country_tag: String) -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	return _ensure_country(tag).duplicate(true)


func is_tech_completed(country_tag: String, tech_id: String) -> bool:
	var state := _ensure_country(country_tag.strip_edges().to_upper())
	return bool((state["completed"] as Dictionary).get(tech_id, false))


func is_doctrine_key_unlocked(country_tag: String, doctrine_key: String) -> bool:
	var key := doctrine_key.strip_edges()
	if key.is_empty():
		return true
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	if key in (state["unlocked_doctrine_keys"] as Array):
		return true
	if typeof(LeaderManager) != TYPE_NIL:
		return LeaderManager.country_has_military_doctrine(tag, key)
	return false


func get_doctrine_xp(country_tag: String) -> int:
	return int(_ensure_country(country_tag.strip_edges().to_upper()).get("doctrine_xp", 0))


func get_era_swimlane_labels() -> Array[String]:
	var labels: Array[String] = []
	for lane in ERA_SWIMLANES:
		labels.append(str(lane.get("label", "")))
	return labels


func get_era_swimlane_keys() -> Array[String]:
	var keys: Array[String] = []
	for lane in ERA_SWIMLANES:
		keys.append(str(lane.get("key", "all")))
	return keys


func has_division_capability(country_tag: String, capability: String) -> bool:
	var state := _ensure_country(country_tag.strip_edges().to_upper())
	return capability in (state["division_capabilities"] as Array)


## Returns the list of factory/building types unlocked by technology for this country.
## Used by MapTechnologyContext and Production for build eligibility and map highlights.
func get_unlocked_factory_types(country_tag: String) -> Array[String]:
	var state := _ensure_country(country_tag.strip_edges().to_upper())
	var arr: Array = state.get("unlocked_factory_types", []) as Array
	var result: Array[String] = []
	for v in arr:
		result.append(str(v))
	return result


func get_technology_modifiers(country_tag: String) -> Dictionary:
	var state := _ensure_country(country_tag.strip_edges().to_upper())
	return (state.get("permanent_modifiers", {}) as Dictionary).duplicate()


## === Radio / Support tech effect helpers (for Supply, Combat, Map, Agents) ===
## These expose the concrete gameplay impact of the Support/Radio tree (and future support tech).
## Other systems should prefer these over raw get_technology_modifiers() when possible.
func get_effective_planning_speed(country_tag: String) -> float:
	if typeof(NationalModifierManager) == TYPE_NIL:
		return 0.0
	var mods: Dictionary = NationalModifierManager.get_combat_modifiers(country_tag)
	return float(mods.get("planning_speed", 0.0))


func get_effective_reconnaissance(country_tag: String) -> float:
	if typeof(NationalModifierManager) == TYPE_NIL:
		return 0.0
	var mods: Dictionary = NationalModifierManager.get_combat_modifiers(country_tag)
	var base := float(mods.get("reconnaissance", 0.0))

	# Drones/scanners sensors wiring: pull extra from tech mods (drone_swarm reconnaissance/precision + scanners detection/stealth)
	var techm := get_technology_modifiers(country_tag)
	base += float(techm.get("reconnaissance", 0.0))
	base += float(techm.get("detection_range", 0.0)) * 0.6
	base += float(techm.get("stealth_detection", 0.0)) * 0.5
	base += float(techm.get("precision_strike", 0.0)) * 0.4

	# Airfield special sites provide additional reconnaissance (Phase 2)
	if typeof(MapManager) != TYPE_NIL:
		var air_recon := 0.0
		for pid in MapManager.get_provinces_by_owner(country_tag):
			var p := MapManager.get_province(pid)
			if p and p.has_special_site_of_type(SpecialSite.SiteType.AIRFIELD):
				var pe := MapManager.get_province_effects(pid, country_tag) if MapManager.has_method("get_province_effects") else null
				if pe and pe.has_method("get_special_site_air_recon_bonus"):
					air_recon += pe.get_special_site_air_recon_bonus()
		base += air_recon * 0.01  # Scale to match other recon values

	return base


## Public helper for map, production, and other systems to query tech unlocks without
## reaching directly into country_state.
##
## Usage examples:
##   if TechnologyManager.has_tech_unlock("GER", "factory_type", "tank_plant"): ...
##   if TechnologyManager.has_tech_unlock(tag, "agent_mission", "infiltrate_research_lab"): ...
##   if TechnologyManager.has_tech_unlock(tag, "division_capability", "motorized_logistics"): ...
##
## Supported unlock_types: "division_capability", "agent_mission", "doctrine_key",
## "rule_flag", "factory_type", "unit_design", "division_template", "resource"
func has_tech_unlock(country_tag: String, unlock_type: String, value: String) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	match unlock_type:
		"division_capability":
			return value in (state.get("division_capabilities", []) as Array)
		"agent_mission":
			return value in (state.get("unlocked_agent_missions", []) as Array)
		"doctrine_key":
			return value in (state.get("unlocked_doctrine_keys", []) as Array)
		"rule_flag":
			return value in (state.get("rule_flags", []) as Array)
		"factory_type":
			return value in (state.get("unlocked_factory_types", []) as Array)
		"resource":
			return value in (state.get("unlocked_resources", []) as Array)
		"unit_design":
			return value in (state.get("unlocked_unit_designs", []) as Array)
		"division_template":
			# Check both legacy unlocked list (if populated) and deferred_unlocks for space/mech templates
			if value in (state.get("unlocked_division_templates", []) as Array):
				return true
			var defs: Array = state.get("deferred_unlocks", []) as Array
			for d in defs:
				if typeof(d) == TYPE_DICTIONARY and str(d.get("type", "")) == "division_template":
					var dat := d.get("data", {}) as Dictionary
					if str(dat.get("template_id", "")) == value or (dat.has("template_ids") and value in dat.get("template_ids", [])):
						return true
			return false
		_:
			return false


## Player-visible strategic majors for resource browser (era/tech gated).
func get_visible_strategic_resources(country_tag: String) -> PackedStringArray:
	var unlocks := {
		"rule_flags": [],
		"unlocked_resources": [],
		"permanent_modifiers": get_technology_modifiers(country_tag),
	}
	var state := _ensure_country(country_tag.strip_edges().to_upper())
	if state.get("rule_flags") is Array:
		unlocks["rule_flags"] = state["rule_flags"]
	if state.get("unlocked_resources") is Array:
		unlocks["unlocked_resources"] = state["unlocked_resources"]
	var rhc = load("res://scripts/production/ResourceHarvestCalculator.gd")
	if rhc != null and rhc.has_method("get_visible_majors"):
		return rhc.get_visible_majors(unlocks)
	return ProductionCostCalculator.get_major_resource_ids()


# === Production gates (Phase B) ===

func get_design_availability(country_tag: String, template_id: String) -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	var tid := template_id.strip_edges()
	if tid.is_empty():
		return {"available": false, "reason": "Invalid design", "tech_id": "", "tech_name": ""}

	# Any design already in this nation's 1936 starting production queue is
	# unlocked at campaign start (CR.32, Carcano, L3/33, …).
	if typeof(StartingQueues1936) != TYPE_NIL and StartingQueues1936.design_in_country_recipe(tag, tid):
		return {"available": true, "reason": "", "tech_id": "", "tech_name": ""}

	if typeof(DesignManager) != TYPE_NIL and DesignManager.has_method("get_unlock_year"):
		var unlock_year := int(DesignManager.get_unlock_year(tid))
		var cur_year := _current_year
		if unlock_year > cur_year:
			return {
				"available": false,
				"reason": "Enters service in %d" % unlock_year,
				"tech_id": "",
				"tech_name": "",
			}
	if not _gated_unit_designs.has(tid) and not _is_category_gated_for_template(tag, tid):
		return {"available": true, "reason": "", "tech_id": "", "tech_name": ""}

	if _gated_unit_designs.has(tid) and not _has_unlocked_design(tag, tid):
		return _lock_info_for_tech(str(_gated_unit_designs[tid]))

	var category := _template_production_category(tid)
	if _gated_production_categories.has(category) and not _has_unlocked_category(tag, category):
		var source_tech := _category_source_tech(tag, category)
		if not source_tech.is_empty():
			return _lock_info_for_tech(source_tech)
		return {
			"available": false,
			"reason": "Requires production research (%s)" % category,
			"tech_id": "",
			"tech_name": category.capitalize(),
		}

	return {"available": true, "reason": "", "tech_id": "", "tech_name": ""}


func is_unit_design_available(country_tag: String, template_id: String) -> bool:
	return bool(get_design_availability(country_tag, template_id).get("available", true))


func factory_can_build_design(country_tag: String, factory: Factory, template_id: String) -> Dictionary:
	var availability := get_design_availability(country_tag, template_id)
	if not bool(availability.get("available", false)):
		return {"allowed": false, "error": "tech_locked", "detail": availability}

	if factory == null:
		return {"allowed": false, "error": "no_factory", "detail": availability}

	var category := _template_production_category(template_id)
	var state := _ensure_country(country_tag.strip_edges().to_upper())
	var cats: Dictionary = state.get("unlocked_production_categories", {}) as Dictionary
	if cats.has(category):
		var req: Dictionary = cats[category] as Dictionary
		var min_type := str(req.get("min_factory_type", ""))
		if not min_type.is_empty() and not _factory_matches_type(factory, min_type):
			return {
				"allowed": false,
				"error": "wrong_factory_type",
				"detail": {
					"reason": "Requires %s factory" % min_type.replace("_", " "),
					"tech_id": str(req.get("source_tech", "")),
					"tech_name": _tech_display_name(str(req.get("source_tech", ""))),
				},
			}

	return {"allowed": true, "error": "", "detail": availability}


func has_rule_flag(country_tag: String, flag: String) -> bool:
	var state := _ensure_country(country_tag.strip_edges().to_upper())
	return flag in (state.get("rule_flags", []) as Array)


func grant_temporary_rule_flag(country_tag: String, flag: String, duration_days: int = 180) -> void:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	if not flag in (state.get("rule_flags", []) as Array):
		(state["rule_flags"] as Array).append(flag)
	# TODO: could track expiry via timer, for now permanent for session (simple MVP)
	print("TechnologyManager: Granted temporary rule_flag %s to %s (dur %d days, MVP no expiry)" % [flag, tag, duration_days])


func is_factory_type_unlocked(country_tag: String, factory_type: String) -> bool:
	if factory_type.is_empty() or factory_type == "standard":
		return true
	var state := _ensure_country(country_tag.strip_edges().to_upper())
	return factory_type in (state.get("unlocked_factory_types", []) as Array)


func can_convert_factory_to_shipyard(country_tag: String) -> bool:
	return has_rule_flag(country_tag, "allow_port_shipyard_conversion")


func _on_research_completed_toast(country_tag: String, tech_id: String) -> void:
	if typeof(LeaderEventUI) == TYPE_NIL:
		return
	var player_tag := ""
	if typeof(LeaderManager) != TYPE_NIL:
		player_tag = LeaderManager.get_player_country_tag()
	if not player_tag.is_empty() and country_tag != player_tag:
		return
	var node: Dictionary = technology_nodes.get(tech_id, {}) as Dictionary
	var tech_name := str(node.get("name", tech_id))
	var ui: Dictionary = node.get("ui", {}) as Dictionary
	var effect := str(ui.get("short_effect", ""))
	var body := effect if not effect.is_empty() else "New production and capabilities are now available."
	LeaderEventUI.post_news("Research Complete: %s" % tech_name, body, "technology")
	if LeaderEventUI.has_method("post_persistent_alert"):
		LeaderEventUI.post_persistent_alert(
			"research_complete",
			"Completed Research: %s" % tech_name,
			body,
			"research",
			{"tag": country_tag.strip_edges().to_upper(), "tech_id": tech_id},
		)
	var is_player := not player_tag.is_empty() and country_tag == player_tag
	if is_player and LeaderEventUI.has_method("present_tech_advisor"):
		LeaderEventUI.present_tech_advisor(build_tech_advisor_payload(country_tag, tech_id))
	if is_player and LeaderEventUI.has_method("pause_on_research_complete"):
		LeaderEventUI.pause_on_research_complete()


func _has_unlocked_design(tag: String, template_id: String) -> bool:
	var state := _ensure_country(tag)
	return template_id in (state.get("unlocked_unit_designs", []) as Array)


func _has_unlocked_category(tag: String, category: String) -> bool:
	var state := _ensure_country(tag)
	var cats: Dictionary = state.get("unlocked_production_categories", {}) as Dictionary
	return cats.has(category)


func _is_category_gated_for_template(tag: String, template_id: String) -> bool:
	var category := _template_production_category(template_id)
	return _gated_production_categories.has(category)


func _category_source_tech(tag: String, category: String) -> String:
	var state := _ensure_country(tag)
	var cats: Dictionary = state.get("unlocked_production_categories", {}) as Dictionary
	if not cats.has(category):
		return ""
	return str((cats[category] as Dictionary).get("source_tech", ""))


func _template_production_category(template_id: String) -> String:
	if typeof(GameData) == TYPE_NIL or GameData.design_data == null:
		return ""
	var template: UnitTemplate = GameData.design_data.get_template(template_id)
	if template == null:
		return ""
	return template.get_inferred_production_category()


func _factory_matches_type(factory: Factory, factory_type: String) -> bool:
	if factory == null:
		return false
	if factory.factory_type == factory_type:
		return true
	if factory_type == "shipyard" and factory.factory_type == "shipyard":
		return true
	if factory_type == "tank_plant":
		return factory.factory_type == "tank_plant"
	return false


func _lock_info_for_tech(tech_id: String) -> Dictionary:
	var name := _tech_display_name(tech_id)
	return {
		"available": false,
		"reason": "Requires: %s" % name,
		"tech_id": tech_id,
		"tech_name": name,
	}


func get_tech_display_name(tech_id: String) -> String:
	return _tech_display_name(tech_id)


func _tech_display_name(tech_id: String) -> String:
	if tech_id.is_empty():
		return "Unknown technology"
	var node: Dictionary = technology_nodes.get(tech_id, {}) as Dictionary
	return str(node.get("name", tech_id))


# === Research logic ===

func get_research_slots_max(country_tag: String) -> int:
	return int(_ensure_country(country_tag.strip_edges().to_upper()).get("research_slots", DEFAULT_RESEARCH_SLOTS))


func get_active_research_count(country_tag: String) -> int:
	return (_ensure_country(country_tag.strip_edges().to_upper())["active"] as Array).size()


## Tag-scoped completing-bar snapshot for NEXT. No world/province scan.
func completing_snapshot(country_tag: String = "GER") -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	if tag.is_empty():
		tag = "GER"
	var state := _ensure_country(tag)
	var best_left := 99.0
	var best_id := ""
	var best_name := ""
	var n := 0
	for slot in state["active"] as Array:
		if n >= 8:
			break
		n += 1
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = slot
		var total := maxf(float(entry.get("total_days", 1.0)), 0.001)
		var progress := float(entry.get("progress_days", 0.0))
		var left := maxf(total - progress, 0.0)
		if left < best_left:
			best_left = left
			best_id = str(entry.get("tech_id", ""))
			best_name = _tech_display_name(best_id)
	return {
		"research_days_left": best_left,
		"tech_id": best_id,
		"name": best_name,
		"focus_days_left": 99.0,
	}


func get_daily_rp(country_tag: String) -> float:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	var total := BASE_RP_PER_DAY
	total += float(state.get("tech_intel_rp_bonus", 0.0))
	var nmm_research := 0.0
	if typeof(NationalModifierManager) != TYPE_NIL:
		nmm_research = NationalModifierManager.get_national_modifier(tag, "research_speed")
	# Fractional research_speed is a percent (agent domestic tech ops: min +10%).
	# Values >= 2.0 stay the legacy additive RP bonus.
	if absf(nmm_research) >= 2.0:
		total += nmm_research
	var pct := 0.0
	if typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("get_research_speed_bonus"):
		pct = float(AgentManager.get_research_speed_bonus(tag))
	elif absf(nmm_research) < 2.0:
		pct = nmm_research
	total *= (1.0 + pct)

	# Special Project sites give research speed (Phase 2)
	if typeof(MapManager) != TYPE_NIL:
		var special_bonus := 0.0
		for pid in MapManager.get_provinces_by_owner(tag):
			var p := MapManager.get_province(pid)
			if p:
				for site in p.special_sites:
					if site != null and site.is_completed() and site.site_type == SpecialSite.SiteType.SPECIAL_PROJECT:
						special_bonus += 5.0 * site.tier   # Tier 1 = +5 RP/day, Tier 2 = +10, etc.
		total += special_bonus

	return maxf(total, 0.1)


func _is_player_country(tag: String) -> bool:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_player_country_tag"):
		return false
	var player := str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	if player.is_empty():
		return false
	return player == tag.strip_edges().to_upper()


func has_idle_research_slot(country_tag: String) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	return get_active_research_count(tag) < get_research_slots_max(tag)


func get_banked_rp(country_tag: String) -> float:
	return float(_ensure_country(country_tag.strip_edges().to_upper()).get("banked_rp", 0.0))


func get_banked_rp_cap(country_tag: String) -> float:
	return float(BANKED_RP_MAX_DAYS) * get_daily_rp(country_tag)


func get_banked_rp_days(country_tag: String) -> float:
	var daily := get_daily_rp(country_tag)
	if daily <= 0.01:
		return 0.0
	return get_banked_rp(country_tag) / daily


func format_banked_rp_label(country_tag: String) -> String:
	var tag := country_tag.strip_edges().to_upper()
	var banked := get_banked_rp(tag)
	var cap := get_banked_rp_cap(tag)
	var daily := get_daily_rp(tag)
	var days := 0.0 if daily <= 0.01 else banked / daily
	return "Banked RP: %.0f / %.0f (%.0f/%d days — applies to next tech)" % [
		banked,
		cap,
		days,
		BANKED_RP_MAX_DAYS,
	]


func get_completed_count(country_tag: String) -> int:
	return (_ensure_country(country_tag.strip_edges().to_upper())["completed"] as Dictionary).size()


func _accrue_banked_rp(tag: String, days: float, daily_rp: float = -1.0) -> void:
	if days <= 0.0:
		return
	if not _is_player_country(tag):
		return
	if not has_idle_research_slot(tag):
		return
	var rp := daily_rp
	if rp < 0.0:
		rp = get_daily_rp(tag)
	var cap := float(BANKED_RP_MAX_DAYS) * rp
	var state := _ensure_country(tag)
	var current := float(state.get("banked_rp", 0.0))
	state["banked_rp"] = minf(cap, current + days * rp)


func _pour_banked_rp_into_latest(tag: String) -> float:
	if not _is_player_country(tag):
		return 0.0
	var state := _ensure_country(tag)
	var banked := float(state.get("banked_rp", 0.0))
	if banked <= 0.001:
		return 0.0
	var active: Array = state["active"]
	if active.is_empty():
		return 0.0
	var last: Variant = active[active.size() - 1]
	if typeof(last) != TYPE_DICTIONARY:
		return 0.0
	var entry: Dictionary = last as Dictionary
	var total := float(entry.get("total_days", 1.0))
	var progress := float(entry.get("progress_days", 0.0))
	var room := maxf(total - progress, 0.0)
	var poured := minf(banked, room)
	if poured <= 0.001:
		return 0.0
	entry["progress_days"] = progress + poured
	state["banked_rp"] = maxf(banked - poured, 0.0)
	if float(entry.get("progress_days", 0.0)) + 0.0001 >= total:
		_complete_research(tag, str(entry.get("tech_id", "")))
	return poured


func recommend_next_tech(country_tag: String, completed_tech_id: String = "") -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	_ensure_country(tag)
	var done_id := completed_tech_id.strip_edges()
	var done_node: Dictionary = technology_nodes.get(done_id, {}) as Dictionary
	var done_domain := str(done_node.get("domain", ""))
	var done_tree := str(done_node.get("tree_id", ""))
	var best: Dictionary = {}
	for raw_id in technology_nodes.keys():
		var tid := str(raw_id)
		if tid == done_id:
			continue
		if get_node_status(tag, tid) != "available":
			continue
		var node: Dictionary = technology_nodes[tid] as Dictionary
		var research: Dictionary = node.get("research", {}) as Dictionary
		var cand := {
			"tech_id": tid,
			"name": str(node.get("name", tid)),
			"domain": str(node.get("domain", "")),
			"tree_id": str(node.get("tree_id", "")),
			"tier": int(node.get("tier", 0)),
			"cost_days": float(research.get("base_cost_days", 90.0)),
			"same_tree": 1 if (not done_tree.is_empty() and str(node.get("tree_id", "")) == done_tree) else 0,
			"same_domain": 1 if (not done_domain.is_empty() and str(node.get("domain", "")) == done_domain) else 0,
		}
		if best.is_empty() or _recommend_sorts_before(cand, best):
			best = cand
	if best.is_empty():
		return {}
	return best


func _recommend_sorts_before(a: Dictionary, b: Dictionary) -> bool:
	if int(a.get("same_tree", 0)) != int(b.get("same_tree", 0)):
		return int(a.get("same_tree", 0)) > int(b.get("same_tree", 0))
	if int(a.get("same_domain", 0)) != int(b.get("same_domain", 0)):
		return int(a.get("same_domain", 0)) > int(b.get("same_domain", 0))
	if int(a.get("tier", 0)) != int(b.get("tier", 0)):
		return int(a.get("tier", 0)) < int(b.get("tier", 0))
	if float(a.get("cost_days", 0.0)) != float(b.get("cost_days", 0.0)):
		return float(a.get("cost_days", 0.0)) < float(b.get("cost_days", 0.0))
	return str(a.get("tech_id", "")) < str(b.get("tech_id", ""))


func resolve_tech_advisor_persona(country_tag: String) -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	var fallback := {
		"name": "High Command",
		"role": "Tech Advisor",
		"line_name": "High Command · Tech Advisor",
	}
	if typeof(AgentManager) == TYPE_NIL or not AgentManager.has_method("get_agents_for_country"):
		return fallback
	var best_agent: Variant = null
	var best_score := -1
	for agent in AgentManager.get_agents_for_country(tag):
		if agent == null:
			continue
		var score := 0
		if "technology" in agent:
			score += int(agent.technology)
		if "traits" in agent:
			for raw_t in agent.traits:
				var t := str(raw_t).strip_edges().to_lower()
				if t in ["master_researcher", "tech_specialist", "visionary_researcher", "breakthrough_visionary"]:
					score += 20
		var portrait := ""
		if "portrait_path" in agent:
			portrait = str(agent.portrait_path).to_lower()
		if "scientist" in portrait or "researcher" in portrait:
			score += 8
		if agent.has_method("is_on_mission") and bool(agent.is_on_mission()):
			var mission_id := str(agent.current_mission_id) if "current_mission_id" in agent else ""
			if "research" in mission_id or "tech" in mission_id or "scientist" in mission_id:
				score += 6
		if score > best_score:
			best_score = score
			best_agent = agent
	if best_agent == null or best_score < 0:
		return fallback
	var agent_name := str(best_agent.name) if "name" in best_agent else ""
	if agent_name.is_empty():
		return fallback
	var tech_skill := 0
	if "technology" in best_agent:
		tech_skill = int(best_agent.technology)
	var role := "Chief Scientist" if tech_skill >= 7 else "Research Agent"
	return {
		"name": agent_name,
		"role": role,
		"line_name": "%s · %s" % [agent_name, role],
	}


func build_tech_advisor_payload(country_tag: String, completed_tech_id: String) -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	var tid := completed_tech_id.strip_edges()
	var completed_name := _tech_display_name(tid)
	var rec := recommend_next_tech(tag, tid)
	var persona := resolve_tech_advisor_persona(tag)
	var banked := get_banked_rp(tag)
	var banked_label := format_banked_rp_label(tag)
	var rec_id := str(rec.get("tech_id", ""))
	var rec_name := str(rec.get("name", ""))
	var line := ""
	if rec_id.is_empty():
		line = (
			"%s reports %s is filed. No follow-on project is currently available — the idle slot will bank RP for up to %d days."
			% [str(persona.get("line_name", "High Command · Tech Advisor")), completed_name, BANKED_RP_MAX_DAYS]
		)
	else:
		var bank_bit := "Banked RP will apply the moment we start."
		if banked > 0.05:
			bank_bit = "Banked RP (%.0f) will automatically apply." % banked
		line = (
			"%s: %s is complete. I recommend we queue %s next. %s"
			% [str(persona.get("line_name", "High Command · Tech Advisor")), completed_name, rec_name, bank_bit]
		)
	return {
		"tag": tag,
		"completed_tech_id": tid,
		"completed_name": completed_name,
		"advisor_name": str(persona.get("name", "High Command")),
		"advisor_role": str(persona.get("role", "Tech Advisor")),
		"advisor_line_name": str(persona.get("line_name", "High Command · Tech Advisor")),
		"recommended_tech_id": rec_id,
		"recommended_name": rec_name,
		"recommendation_line": line,
		"banked_rp": banked,
		"banked_label": banked_label,
		"has_recommendation": not rec_id.is_empty(),
	}


func get_effective_cost_days(node: Dictionary, year: int, country_tag: String = "") -> float:
	var research: Dictionary = node.get("research", {}) as Dictionary
	var base := float(research.get("base_cost_days", 90.0))
	var era_min := int(node.get("era_min", year))
	var tech_id := str(node.get("id", ""))
	var effective_era_min: int = era_min

	# Agent trait early unlock: special trait (e.g. master_researcher, visionary) on assigned/sponsoring agent reduces effective era_min.
	# Not a hard lock – if the right agent is working it, tech can unlock sooner for interesting, different games.
	if not country_tag.is_empty() and typeof(AgentManager) != TYPE_NIL:
		for agent in AgentManager.get_agents_for_country(country_tag):
			if agent.assigned_target_tech_id == tech_id and agent.is_on_mission():
				var early: int = agent.get_early_unlock_years_bonus() if agent.has_method("get_early_unlock_years_bonus") else 0
				effective_era_min = max(era_min - early, 1880)  # floor to avoid nonsense
				break

	# High adoption diffusion also helps "advance" by reducing effective years_early for ahead penalty (when >=5 nations have it).
	var completers: int = 0
	for t in country_state.keys():
		if is_tech_completed(t, tech_id):
			completers += 1
	if completers >= DIFFUSION_HIGH_ADOPTION:
		effective_era_min = max(effective_era_min - 1, 1880)  # 1 year "earlier" effective for ahead calc if widespread (using high adoption const)

	if year < effective_era_min:
		var years_early := effective_era_min - year
		var base_penalty := float(research.get("ahead_of_time_penalty_per_year", 0.1))
		var mult := _calculate_ahead_penalty_multiplier(years_early, base_penalty)
		base *= 1.0 + mult

	# Knowledge diffusion / catch-up discounts (tuned per user: protect vs single-nation rushes, but high global adoption gives earlier bonus even at 1yr behind).
	# Time floor is 2 years unless VERY many nations (>=7) already have it (then 1yr behind can get small bonus).
	# Count bonuses require min 4 nations to kick in meaningfully. High count gives stronger/faster discounts.
	var diffusion_discount: float = _get_knowledge_diffusion_discount(tech_id, year)
	# Local resource bonus for engine/propulsion/synth techs: map coal/oil/uranium/rare_earths speed your chosen path (makes key deposits matter, synthesis alternative).
	if typeof(MapManager) != TYPE_NIL and not country_tag.is_empty() and ("engine" in tech_id.to_lower() or "diesel" in tech_id.to_lower() or "steam" in tech_id.to_lower() or "nuclear" in tech_id.to_lower() or "jet" in tech_id.to_lower() or "synth" in tech_id.to_lower() or "uranium" in tech_id.to_lower() or "rare_earth" in tech_id.to_lower()):
		var owned = MapManager.get_provinces_by_owner(country_tag) if MapManager.has_method("get_provinces_by_owner") else []
		var res_bonus := 0.0
		for pidv in owned:
			var p = MapManager.get_province(int(pidv))
			if p and p.has_method("get_engine_resource_bonus"):
				res_bonus = max(res_bonus, p.get_engine_resource_bonus(tech_id))
		if res_bonus > 0.0:
			base *= (1.0 - clampf(res_bonus, 0.0, 0.25))  # up to 25% faster research with good local resources
	if typeof(AgentManager) != TYPE_NIL and not country_tag.is_empty():
		for agent in AgentManager.get_agents_for_country(country_tag):
			if agent.assigned_target_tech_id == tech_id and agent.is_on_mission():
				diffusion_discount += agent.get_diffusion_boost_for_tech() if agent.has_method("get_diffusion_boost_for_tech") else 0.0
				break
	if diffusion_discount > 0.0:
		base *= (1.0 - min(diffusion_discount, 0.45))  # cap combined

	# 1918 Peace conference ripples to tech (historical costly vs alt-history discount). Read term/grievance/leverage.
	# Harsh exclusion on GER: +30-50% cost on rearm-relevant (demo). Lenient/inclusion: -20% discount + early viability.
	if not country_tag.is_empty() and typeof(GameData) != TYPE_NIL and GameData.has_method("get_peace_state"):
		var ps: Dictionary = GameData.get_peace_state()
		if ps.get("conference_1918_completed", false):
			var terms: Dictionary = ps.get("term_choices", {})
			var seating := str(terms.get("central_powers_seating", ""))
			var gr := float(ps.get("grievance", {}).get(country_tag, 0))
			var lev := int(ps.get("inclusion_leverage", {}).get(country_tag, 0))
			var rearm_like := tech_id.to_lower().find("tank") != -1 or tech_id.to_lower().find("aviation") != -1 or tech_id.to_lower().find("armor") != -1 or tech_id.to_lower().find("rearm") != -1
			if country_tag.to_upper() == "GER" and rearm_like:
				if seating == "full_exclusion" or gr > 20:
					base *= 1.35  # historical costly rearm
				elif seating == "full_participants" or lev > 30:
					base *= 0.80  # alt-history discount from good leverage/terms
				# else moderate

	return maxf(base, 1.0)

# Knowledge diffusion discount (hybrid per feedback): 
# - Protects against rewarding lone or small-group rushes (count bonus requires >=4 nations, time floor 2yrs normally).
# - But if LARGE # (>=7) have researched it, you can get a discount bonus even if only 1 year behind (earlier catch-up when knowledge is widespread).
# Time-based always present for old tech; count adds on top when threshold met.
# Allows balance: one nation can't make it cheap for everyone immediately, but once many have it, late adopters (even near-term) benefit.
func get_knowledge_diffusion_discount(tech_id: String, year: int) -> float:
	return _get_knowledge_diffusion_discount(tech_id, year)

func _get_knowledge_diffusion_discount(tech_id: String, year: int) -> float:
	if not technology_nodes.has(tech_id):
		return 0.0
	var node := technology_nodes[tech_id] as Dictionary
	var era_min := int(node.get("era_min", year))
	var years_behind := year - era_min

	var completer_count: int = 0
	for tag in country_state.keys():
		if is_tech_completed(tag, tech_id):
			completer_count += 1

	var discount: float = 0.0

	# Core rule (updated per user): Protect from single/small rushes (no meaningful count bonus below 3 nations; normal 2yr time floor).
	# BUT if LARGE # of nations (>=5) have it, allow earlier bonus even at only 1 year behind (widespread knowledge helps catch-up for advancing ahead penalty).
	if completer_count < DIFFUSION_MIN_COMPLETERS:
		if years_behind < 2:
			return 0.0
		# Limited time-based only (no strong count reward if few have it).
		discount += min(0.08, (years_behind - 1) * 0.02)
	else:
		# At least min nations (3) have it: enable count-based.
		discount += min(0.15, (completer_count - 2) * 0.03)

		# Time-based on top.
		if years_behind >= 2:
			discount += min(0.20, (years_behind - 1) * 0.03)
		elif years_behind >= 1 and completer_count >= DIFFUSION_HIGH_ADOPTION:
			# High adoption special case (5+): 1yr behind gets early bonus.
			discount += 0.05 + min(0.10, (completer_count - 4) * 0.02)

	# Extra for very high adoption.
	if completer_count >= 8:
		discount += 0.05

	return clampf(discount, 0.0, 0.40)  # cap at 40% discount for sanity

# Ahead-of-time penalty options (user requested tiered bands for balance + alt-history plausibility).
# Current impl (recommended): Tiered with increasing severity. 0-1yr free (plausible "just in time" or minor alt).
# >1yr moderate, ramps at 5/10/20 for heavy punishment on wild 20yr+ cheese (e.g. 1910 tech in 1936).
# Based on HOI4 feedback (linear too punishing for some, too exploitable for alts; community prefers granular tiers or reduced for "near future").
# Alternatives considered/implemented as comments for easy swap:
# Option 1 (simple linear, old): mult = penalty * years_early (predictable but flat).
# Option 2 (exponential): mult = penalty * pow(1.2, years_early) - aggressive for long ahead.
# Option 3 (capped bands): flat % per band (e.g. 2-5yr: +20% total, 6-10: +50%, etc.) - more forgiving.
# Option 4 (per-domain): different base for industry (lower penalty, more alt-history fun) vs military (higher).
# Best for balance/fun: This tiered (0-1 free, ramping) allows player agency for "visionary" 3-5yr ahead with cost (agent specialists can offset via bonuses), but 10-20yr feels like real achievement/risk. Ties to agents (sponsor bonus helps mitigate). Replay: Different nations afford different ahead via RP/agent quality.
func _calculate_ahead_penalty_multiplier(years_early: int, base_penalty: float) -> float:
	if years_early <= 1:
		return 0.0  # No penalty within 1 year - "plausible near-term" or minor alt-history.
	var mult: float = 0.0
	# 2-5 years: moderate (reduced rate for accessibility)
	var band1: int = min(years_early - 1, 4) as int
	mult += band1 * base_penalty * 0.7
	# 6-10 years: higher rate
	if years_early > 5:
		var band2: int = min(years_early - 5, 5) as int
		mult += band2 * base_penalty * 1.1
	# 11-20 years: steep
	if years_early > 10:
		var band3: int = min(years_early - 10, 10) as int
		mult += band3 * base_penalty * 1.5
	# 20+ years: very punishing (prevents trivializing eras)
	if years_early > 20:
		mult += (years_early - 20) * base_penalty * 2.0
	return mult

# Example alternative (uncomment to test Option 2 exponential):
# func _calculate_ahead_penalty_multiplier(years_early: int, base_penalty: float) -> float:
# 	if years_early <= 1: return 0.0
# 	return base_penalty * (pow(1.25, years_early) - 1.0)  # Exponential growth for long ahead.


func get_node_status(country_tag: String, tech_id: String) -> String:
	## Pure status probe — MUST NOT call can_research (was infinite recursion → stack overflow → dead UI).
	var tag := country_tag.strip_edges().to_upper()
	if not technology_nodes.has(tech_id):
		return "unknown"
	if is_tech_compromised(tag, tech_id):
		return "compromised"
	var state := _ensure_country(tag)
	if bool((state["completed"] as Dictionary).get(tech_id, false)):
		return "completed"
	for slot in state["active"] as Array:
		if typeof(slot) == TYPE_DICTIONARY and str((slot as Dictionary).get("tech_id", "")) == tech_id:
			return "in_progress"
	if _is_research_blocked(tag, tech_id, state):
		return "locked"
	if not _peace_allows_research(tag, tech_id):
		return "locked"
	if not _node_era_nation_visible(technology_nodes[tech_id] as Dictionary, tag, _current_year):
		return "locked"
	# "available" means prereqs met (slot free is checked only in can_research).
	return "available"


func _is_research_blocked(tag: String, tech_id: String, state: Dictionary) -> bool:
	if not technology_nodes.has(tech_id):
		return true
	var node: Dictionary = technology_nodes[tech_id] as Dictionary
	for prereq in node.get("prerequisites", []) as Array:
		if not bool((state["completed"] as Dictionary).get(str(prereq), false)):
			return true
	for mutex_id in node.get("mutually_exclusive_with", []) as Array:
		if bool((state["completed"] as Dictionary).get(str(mutex_id), false)):
			return true
	if not _node_era_nation_visible(node, tag, _current_year):
		return true
	return false


func _node_era_nation_visible(node: Dictionary, country_tag: String, year: int) -> bool:
	var era_min := int(node.get("era_min", 0))
	if era_min > 0 and year < era_min:
		return false
	var epoch := str(node.get("epoch", "")).strip_edges().to_lower()
	if EPOCH_UNLOCK_YEAR.has(epoch) and year < int(EPOCH_UNLOCK_YEAR[epoch]):
		return false
	var tag := country_tag.strip_edges().to_upper()
	var nations_v: Variant = node.get("nation_tags", node.get("allowed_nations", []))
	if nations_v is Array and not (nations_v as Array).is_empty():
		var allowed := false
		for raw in nations_v as Array:
			if str(raw).strip_edges().to_upper() == tag:
				allowed = true
				break
		if not allowed:
			return false
	for raw in node.get("unlocks", []) as Array:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var unlock: Dictionary = raw as Dictionary
		if str(unlock.get("type", "")) != "doctrine_key":
			continue
		var key := str(unlock.get("key", "")).strip_edges()
		if not DOCTRINE_NATION_LOCKS.has(key):
			continue
		var lock_tags: Array = DOCTRINE_NATION_LOCKS[key] as Array
		var ok := false
		for raw_tag in lock_tags:
			if str(raw_tag).strip_edges().to_upper() == tag:
				ok = true
				break
		if not ok:
			return false
	return true


func get_tech_inspector(country_tag: String, tech_id: String) -> Dictionary:
	return _build_inspector(country_tag.strip_edges().to_upper(), tech_id)


## 1918 peace ripple gates (shared by get_node_status + can_research; no recursion).
func _peace_allows_research(tag: String, tech_id: String) -> bool:
	if typeof(GameData) == TYPE_NIL or not GameData.has_method("get_peace_state"):
		return true
	var ps: Dictionary = GameData.get_peace_state()
	var completed: bool = bool(ps.get("conference_1918_completed", false))
	var terms: Dictionary = ps.get("term_choices", {})
	var seating := str(terms.get("central_powers_seating", ""))
	var grievance_v: Variant = ps.get("grievance", {})
	var grievance_n := 0
	if grievance_v is Dictionary:
		grievance_n = int((grievance_v as Dictionary).get(tag, 0))
	var is_harsh: bool = seating == "full_exclusion" or grievance_n > 25
	var tid := tech_id.to_lower()
	var rearm_tech := (
		tid.find("tank") != -1 or tid.find("aviation") != -1 or tid.find("armor") != -1
		or tid.find("rearm") != -1 or tech_id.begins_with("medium_") or tech_id.begins_with("synth_")
	)
	if completed and is_harsh and tag == "GER" and rearm_tech:
		return false
	return true


func can_research(country_tag: String, tech_id: String) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	if not technology_nodes.has(tech_id):
		return false
	# Status without slot check (get_node_status never calls back into can_research).
	if get_node_status(tag, tech_id) != "available":
		return false
	return get_active_research_count(tag) < get_research_slots_max(tag)


func start_research(country_tag: String, tech_id: String) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	if not can_research(tag, tech_id):
		return false
	var node: Dictionary = technology_nodes[tech_id] as Dictionary
	var total_days := get_effective_cost_days(node, _current_year, tag)
	var state := _ensure_country(tag)
	var progress_start := 0.0
	var bank: Dictionary = state.get("stolen_progress_bank", {}) as Dictionary
	if bank.has(tech_id):
		progress_start = float(bank[tech_id])
		bank.erase(tech_id)
	(state["active"] as Array).append({
		"tech_id": tech_id,
		"progress_days": progress_start,
		"total_days": total_days,
	})
	_pour_banked_rp_into_latest(tag)
	research_started.emit(tag, tech_id)
	research_state_changed.emit(tag)
	return true


func cancel_research(country_tag: String, tech_id: String) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	var active: Array = state["active"]
	for i in range(active.size()):
		var slot: Dictionary = active[i] as Dictionary
		if str(slot.get("tech_id", "")) == tech_id:
			active.remove_at(i)
			research_state_changed.emit(tag)
			return true
	return false


## T0-1: daily research. Headless sync path and the live F5 day_emit flush both
## emit game_day_advanced; the live light path also ticks research on the
## calendar roll (TimeManager._tick_live_construction_on_calendar_day) so
## research keeps moving when stay-alive drops the queued day_emit. The meta
## guard stops the same elapsed day from being counted twice.
var _last_daily_research_elapsed: int = -1


func tick_daily_research() -> void:
	var elapsed := -1
	if typeof(TimeManager) != TYPE_NIL and "total_days_elapsed" in TimeManager:
		elapsed = int(TimeManager.total_days_elapsed)
	if elapsed >= 0 and elapsed == _last_daily_research_elapsed:
		return
	_last_daily_research_elapsed = elapsed
	if _ai_research_enabled():
		_apply_ai_research_commands()
		_queue_ai_research_fills()
		_apply_ai_research_commands()
	advance_research(1.0)


func _on_game_day_advanced_research(_year: int, _month: int, _day: int) -> void:
	tick_daily_research()


func advance_research(days: float) -> void:
	if days <= 0.0:
		return
	for tag in country_state.keys():
		_tick_country_research(str(tag), days)


func _tick_country_research(tag: String, days: float) -> void:
	var state := _ensure_country(tag)
	var active: Array = state["active"]
	if active.is_empty():
		_accrue_banked_rp(tag, days)
		return
	var daily_rp := get_daily_rp(tag)
	var progress_delta := days * daily_rp
	var completed_ids: Array[String] = []
	for slot in active:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = slot as Dictionary
		var tech_id_for_bonus := str(entry.get("tech_id", ""))
		var node_kind := ""
		if technology_nodes.has(tech_id_for_bonus):
			node_kind = str((technology_nodes[tech_id_for_bonus] as Dictionary).get("node_kind", ""))
		var bonus_mult := 1.0
		# Agent sponsor bonus for projects (core of Option 4: specialists drive big tech projects)
		if node_kind == "project" and typeof(AgentManager) != TYPE_NIL:
			for agent in AgentManager.get_agents_for_country(tag):
				if agent.assigned_target_tech_id == tech_id_for_bonus and agent.is_on_mission():
					var proj_bonus: float = agent.get_project_sponsor_bonus("technology") if agent.has_method("get_project_sponsor_bonus") else 0.0
					bonus_mult = maxf(bonus_mult, 1.0 + proj_bonus)
					# Small XP for specialist on project
					agent.add_experience(2)
		entry["progress_days"] = float(entry.get("progress_days", 0.0)) + (progress_delta * bonus_mult)
		if float(entry.get("progress_days", 0.0)) >= float(entry.get("total_days", 1.0)):
			completed_ids.append(str(entry.get("tech_id", "")))
	for tech_id in completed_ids:
		_complete_research(tag, tech_id)
	_accrue_banked_rp(tag, days, daily_rp)
	# Progress changes are deliberately separate from state changes.  The tech
	# screen uses this cheap signal to repaint its active bar without rebuilding
	# the full technology tree every day.
	if not active.is_empty():
		research_progress_changed.emit(tag)
	if not completed_ids.is_empty():
		research_state_changed.emit(tag)


func _complete_research(tag: String, tech_id: String) -> void:
	var state := _ensure_country(tag)
	var active: Array = state["active"]
	for i in range(active.size() - 1, -1, -1):
		if str((active[i] as Dictionary).get("tech_id", "")) == tech_id:
			active.remove_at(i)
			break
	(state["completed"] as Dictionary)[tech_id] = true
	var node: Dictionary = technology_nodes.get(tech_id, {}) as Dictionary
	var unlocks: Array = node.get("unlocks", []) as Array
	_unlock_registry.apply_unlocks(
		tag,
		tech_id,
		unlocks,
		state,
		func(country: String, tid: String, unlock: Dictionary) -> void:
			technology_unlocked.emit(country, tid, unlock),
	)
	research_completed.emit(tag, tech_id)
	_sync_doctrine_keys_to_leader_manager(tag)
	research_state_changed.emit(tag)
	if _ai_research_enabled() and not _is_player_country(tag):
		_enqueue_ai_research(tag, "fill_research_slots", [])


const ARMY_DOCTRINE_SYNC_PRIORITY: Array[String] = [
	"blitzkrieg",
	"mass_assault",
	"mobile_warfare",
	"deep_battle",
	"combined_arms_school",
	"joint_fire_coordination",
	"fortification_specialist",
	"attrition_warfare",
	"stormtrooper",
	"infiltration",
]


func _pick_preferred_army_doctrine_from_keys(keys: Array) -> String:
	var key_set: Dictionary = {}
	for raw in keys:
		var k := str(raw).strip_edges()
		if not k.is_empty():
			key_set[k] = true
	for candidate in ARMY_DOCTRINE_SYNC_PRIORITY:
		if key_set.has(candidate):
			return candidate
	for raw in keys:
		var k := str(raw).strip_edges()
		if not k.is_empty():
			return k
	return ""


func _sync_doctrine_keys_to_leader_manager(country_tag: String, during_scenario_load: bool = false) -> void:
	if typeof(LeaderManager) == TYPE_NIL:
		return
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	var keys: Array = state.get("unlocked_doctrine_keys", []) as Array
	if keys.is_empty():
		return
	# Scenario OOB already sets army/navy/air philosophy; only fill gaps silently during load.
	if during_scenario_load:
		var existing_army := LeaderManager.get_service_doctrine(tag, "army")
		if not existing_army.is_empty():
			return
		var preferred := _pick_preferred_army_doctrine_from_keys(keys)
		if preferred.is_empty():
			return
		LeaderManager.set_country_military_doctrine(tag, preferred, true, true)
		return
	var preferred_live := _pick_preferred_army_doctrine_from_keys(keys)
	if preferred_live.is_empty():
		return
	LeaderManager.set_country_military_doctrine(tag, preferred_live, true, false)


# === Screen data ===

func get_technology_screen_data(
	country_tag: String,
	domain_filter: String = "all",
	selected_tech_id: String = "",
	era_epoch_filter: String = "all",
	include_graph: bool = true,
) -> TechnologyScreenData:
	var tag := country_tag.strip_edges().to_upper()
	_ensure_country(tag)

	var data := TechnologyScreenData.new()
	data.country_tag = tag
	data.current_year = _current_year
	data.domain_filter = domain_filter
	data.research_slots_max = get_research_slots_max(tag)
	data.research_slots_used = get_active_research_count(tag)
	data.daily_rp = get_daily_rp(tag)
	data.daily_rp_tooltip = "Base %.1f RP/day (+ national modifiers)" % BASE_RP_PER_DAY
	data.banked_rp = get_banked_rp(tag)
	data.banked_rp_cap = get_banked_rp_cap(tag)
	data.banked_rp_days = get_banked_rp_days(tag)
	data.has_idle_slot = has_idle_research_slot(tag)
	data.banked_rp_label = format_banked_rp_label(tag) if data.has_idle_slot else ""
	data.active_research = _build_active_summaries(tag)
	data.domains_present = _domains_with_nodes()
	data.selected_tech_id = selected_tech_id
	data.era_epoch_filter = era_epoch_filter
	data.doctrine_xp = get_doctrine_xp(tag)
	data.doctrine_xp_hint = "Earned from combat and exercises (leader training uses leader XP)."
	data.doctrine_training_entries = get_doctrine_training_entries(tag)
	data.agent_tech_summary = get_agent_tech_summary(tag)
	var leader_pick := _pick_leader_for_training_paths(tag)
	data.primary_leader_id = leader_pick.get("leader_id", "")
	data.primary_leader_name = leader_pick.get("leader_name", "")

	var nodes: Array[Dictionary] = []
	for tech_id in technology_nodes.keys():
		var node: Dictionary = technology_nodes[tech_id] as Dictionary
		if not _node_matches_domain_filter(node, domain_filter):
			continue
		if not _node_matches_era_filter(node, era_epoch_filter):
			continue
		if not _node_era_nation_visible(node, tag, _current_year):
			var live_status := get_node_status(tag, str(tech_id))
			if live_status not in ["completed", "in_progress", "compromised"]:
				continue
		nodes.append(_node_to_summary(tag, tech_id, node))

	nodes.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			var da := str(a.get("domain", ""))
			var db := str(b.get("domain", ""))
			if da != db:
				return da < db
			return int(a.get("tier", 0)) < int(b.get("tier", 0)),
	)
	data.research_entries = nodes
	for entry in nodes:
		match str(entry.get("status", "")):
			"available":
				data.available_count += 1
			"completed":
				data.completed_count += 1
			"in_progress":
				data.in_progress_count += 1
			"compromised":
				data.compromised_count += 1
			_:
				data.locked_count += 1

	if selected_tech_id.is_empty() and not nodes.is_empty():
		data.selected_tech_id = str(nodes[0].get("tech_id", ""))
	data.inspector = _build_inspector(tag, data.selected_tech_id)
	if include_graph:
		var graph := _build_graph_layout(tag, nodes)
		data.graph_nodes = graph.get("nodes", []) as Array[Dictionary]
		data.graph_edges = graph.get("edges", []) as Array[Dictionary]
	else:
		var no_nodes: Array[Dictionary] = []
		var no_edges: Array[Dictionary] = []
		data.graph_nodes = no_nodes
		data.graph_edges = no_edges
	if typeof(MapTechnologyContext) != TYPE_NIL:
		data.map_integration_note = MapTechnologyContext.get_map_integration_note(tag)
		var preview: Dictionary = MapTechnologyContext.get_build_mode_preview(tag)
		data.map_build_mode_active = bool(preview.get("active", false))
		data.map_build_target_tech_id = str(preview.get("target_tech_id", ""))
		data.map_build_target_label = str(preview.get("target_label", ""))
		data.map_legend_bbcode = str(preview.get("legend_line", ""))
	return data


func get_doctrine_training_entries(country_tag: String) -> Array[Dictionary]:
	var tag := country_tag.strip_edges().to_upper()
	var entries: Array[Dictionary] = []
	if typeof(LeaderManager) == TYPE_NIL:
		return entries
	for path_id in LeaderManager.training_path_definitions.keys():
		var def: Dictionary = LeaderManager.get_training_path_definition(str(path_id))
		if def.is_empty():
			continue
		var requirement := str(def.get("doctrine_requirement", ""))
		var source_tech := _tech_id_for_doctrine_key(requirement)
		entries.append({
			"path_id": str(path_id),
			"name": str(def.get("name", path_id)),
			"description": str(def.get("description", "")),
			"doctrine_requirement": requirement,
			"doctrine_unlocked": is_doctrine_key_unlocked(tag, requirement),
			"unlock_tech_id": source_tech,
			"unlock_tech_name": _tech_display_name(source_tech),
			"max_level": int(def.get("max_level", 3)),
		})
	entries.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return str(a.get("name", "")) < str(b.get("name", "")),
	)
	return entries


func _tech_id_for_doctrine_key(doctrine_key: String) -> String:
	var key := doctrine_key.strip_edges()
	if key.is_empty():
		return ""
	for tech_id in technology_nodes.keys():
		var node: Dictionary = technology_nodes[tech_id] as Dictionary
		for raw in node.get("unlocks", []) as Array:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var unlock: Dictionary = raw as Dictionary
			if str(unlock.get("type", "")) == "doctrine_key" and str(unlock.get("key", "")) == key:
				return str(tech_id)
	return ""


func _pick_leader_for_training_paths(country_tag: String) -> Dictionary:
	if typeof(LeaderManager) == TYPE_NIL:
		return {}
	var leaders := LeaderManager.get_leaders_for_country(country_tag)
	for leader in leaders:
		if leader == null:
			continue
		# Leader uses is_deceased / is_available_for_command — not is_active/is_dead/id
		# (those invalid property reads froze F5 when tech UI/training paths touched leaders).
		var available := true
		if leader.has_method("is_available_for_command"):
			available = bool(leader.is_available_for_command())
		else:
			available = not bool(leader.is_deceased) and not bool(leader.is_retired) and not bool(leader.is_captured)
		if available:
			return {
				"leader_id": str(leader.leader_id),
				"leader_name": str(leader.name),
			}
	if leaders.size() > 0 and leaders[0] != null:
		var l0: Leader = leaders[0] as Leader
		if l0 != null:
			return {"leader_id": str(l0.leader_id), "leader_name": str(l0.name)}
	return {}


func _build_graph_layout(tag: String, entries: Array[Dictionary]) -> Dictionary:
	var graph_nodes: Array[Dictionary] = []
	var graph_edges: Array[Dictionary] = []
	var state := _ensure_country(tag)
	var completed: Dictionary = state["completed"] as Dictionary

	for entry in entries:
		graph_nodes.append({
			"tech_id": str(entry.get("tech_id", "")),
			"name": str(entry.get("name", "")),
			"status": str(entry.get("status", "")),
			"column": int(entry.get("column", 0)),
			"row": int(entry.get("row", 0)),
			"progress_pct": float(entry.get("progress_pct", 0.0)),
		})

	for entry in entries:
		var tech_id := str(entry.get("tech_id", ""))
		if not technology_nodes.has(tech_id):
			continue
		for prereq in (technology_nodes[tech_id] as Dictionary).get("prerequisites", []) as Array:
			var pid := str(prereq)
			graph_edges.append({
				"from": pid,
				"to": tech_id,
				"satisfied": bool(completed.get(pid, false)),
			})

	return {"nodes": graph_nodes, "edges": graph_edges}


func _node_matches_era_filter(node: Dictionary, era_epoch_filter: String) -> bool:
	if era_epoch_filter == "all" or era_epoch_filter.is_empty():
		return true
	return str(node.get("epoch", "")) == era_epoch_filter


func _build_active_summaries(tag: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var state := _ensure_country(tag)
	for slot in state["active"] as Array:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = slot as Dictionary
		var tech_id := str(entry.get("tech_id", ""))
		var node: Dictionary = technology_nodes.get(tech_id, {}) as Dictionary
		var total := float(entry.get("total_days", 1.0))
		var progress := float(entry.get("progress_days", 0.0))
		var left := maxf(total - progress, 0.0)
		var rp := get_daily_rp(tag)
		var eta := left / rp if rp > 0.01 else left
		result.append({
			"tech_id": tech_id,
			"name": str(node.get("name", tech_id)),
			"domain": str(node.get("domain", "")),
			"progress_days": progress,
			"total_days": total,
			"days_remaining": left,
			"eta_days": eta,
			"progress_pct": clampf(progress / total, 0.0, 1.0) if total > 0.0 else 0.0,
		})
	return result


## Lightweight read used by an already-open TechnologyScreen.  Unlike
## get_technology_screen_data(), this does not scan/filter/build the tree.
func get_active_research_summaries(country_tag: String) -> Array[Dictionary]:
	return _build_active_summaries(country_tag.strip_edges().to_upper())


func _node_to_summary(tag: String, tech_id: String, node: Dictionary) -> Dictionary:
	var status := get_node_status(tag, tech_id)
	var research: Dictionary = node.get("research", {}) as Dictionary
	var ui: Dictionary = node.get("ui", {}) as Dictionary
	var cost_days := get_effective_cost_days(node, _current_year, tag)
	var progress_pct := 0.0
	var progress_days := 0.0
	var total_days := float(cost_days)
	var days_remaining := 0.0
	var eta_days := 0.0
	if status == "in_progress":
		var state := _ensure_country(tag)
		for slot in state["active"] as Array:
			var entry: Dictionary = slot as Dictionary
			if str(entry.get("tech_id", "")) == tech_id:
				total_days = maxf(float(entry.get("total_days", 1.0)), 1.0)
				progress_days = float(entry.get("progress_days", 0.0))
				progress_pct = clampf(progress_days / total_days, 0.0, 1.0)
				cost_days = int(round(total_days))
				days_remaining = maxf(total_days - progress_days, 0.0)
				var rp := get_daily_rp(tag)
				eta_days = days_remaining / rp if rp > 0.01 else days_remaining
				break
	return {
		"tech_id": tech_id,
		"name": str(node.get("name", tech_id)),
		"domain": str(node.get("domain", "")),
		"node_kind": str(node.get("node_kind", "research")),
		"tree_id": str(node.get("tree_id", "")),
		"column": int(node.get("column", 0)),
		"row": int(node.get("row", 0)),
		"epoch": str(node.get("epoch", "")),
		"tier": int(node.get("tier", 0)),
		"era_min": int(node.get("era_min", 0)),
		"era_max": int(node.get("era_max", 9999)),
		"category": str(research.get("category", "")),
		"cost_days": cost_days,
		"status": status,
		"progress_pct": progress_pct,
		"progress_days": progress_days,
		"total_days": total_days,
		"days_remaining": days_remaining,
		"eta_days": eta_days,
		"short_effect": str(ui.get("short_effect", "")),
		"flavor": str(ui.get("flavor", "")),
		"prerequisites": (node.get("prerequisites", []) as Array).duplicate(),
		"prerequisite_lines": _prerequisite_lines_for(tag, node),
	}


func _build_inspector(tag: String, tech_id: String) -> Dictionary:
	if tech_id.is_empty() or not technology_nodes.has(tech_id):
		return {}
	var node: Dictionary = technology_nodes[tech_id] as Dictionary
	var status := get_node_status(tag, tech_id)
	var unlock_lines: PackedStringArray = []
	for raw in node.get("unlocks", []) as Array:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		unlock_lines.append(_format_unlock_line(raw as Dictionary))
	var prereq_lines := _prerequisite_lines_for(tag, node)
	var progress_days := 0.0
	var total_days := float(get_effective_cost_days(node, _current_year, tag))
	if status == "in_progress":
		var state := _ensure_country(tag)
		for slot in state["active"] as Array:
			var entry: Dictionary = slot as Dictionary
			if str(entry.get("tech_id", "")) == tech_id:
				progress_days = float(entry.get("progress_days", 0.0))
				total_days = maxf(float(entry.get("total_days", total_days)), 1.0)
				break
	var days_remaining := maxf(total_days - progress_days, 0.0)
	var progress_pct := clampf(progress_days / total_days, 0.0, 1.0) if total_days > 0.0 else 0.0
	var daily_rp := get_daily_rp(tag)
	var eta_days := days_remaining / daily_rp if daily_rp > 0.01 else days_remaining
	return {
		"tech_id": tech_id,
		"name": str(node.get("name", tech_id)),
		"status": status,
		"domain": str(node.get("domain", "")),
		"node_kind": str(node.get("node_kind", "")),
		"epoch": str(node.get("epoch", "")),
		"era_range": "%d–%d" % [int(node.get("era_min", 0)), int(node.get("era_max", 0))],
		"cost_days": int(round(total_days)),
		"progress_days": progress_days,
		"total_days": total_days,
		"days_remaining": days_remaining,
		"progress_pct": progress_pct,
		"eta_days": eta_days,
		"daily_rp": daily_rp,
		"can_start": can_research(tag, tech_id),
		"can_cancel": status == "in_progress",
		"short_effect": str((node.get("ui", {}) as Dictionary).get("short_effect", "")),
		"flavor": str((node.get("ui", {}) as Dictionary).get("flavor", "")),
		"unlock_lines": unlock_lines,
		"prerequisite_lines": prereq_lines,
		"agent_lines": get_tech_agent_inspector_lines(tag, tech_id),
	}


func _prerequisite_lines_for(tag: String, node: Dictionary) -> PackedStringArray:
	var prereq_lines: PackedStringArray = []
	for prereq in node.get("prerequisites", []) as Array:
		var pid := str(prereq)
		var pname := str((technology_nodes.get(pid, {}) as Dictionary).get("name", pid))
		var done := is_tech_completed(tag, pid)
		prereq_lines.append("%s%s" % [pname, " ✓" if done else " (locked)"])
	return prereq_lines


func _format_unlock_line(unlock: Dictionary) -> String:
	match str(unlock.get("type", "")):
		"modifier":
			return "%s %s" % [
				_format_percent_buff(float(unlock.get("value", 0.0))),
				_humanize_stat_id(str(unlock.get("stat", ""))),
			]
		"resource":
			return "%s %s" % [
				_format_percent_buff(float(unlock.get("value", 0.0))),
				_humanize_stat_id(str(unlock.get("resource", unlock.get("stat", "resource")))),
			]
		"doctrine_key":
			return "Unlock doctrine study: %s" % unlock.get("key", "")
		"division_capability":
			return "Division capability: %s" % unlock.get("capability", "")
		"agent_mission":
			return "Agent mission: %s" % unlock.get("mission_id", "")
		"unit_design":
			var ids: PackedStringArray = []
			for tid in _template_ids_from_unlock(unlock):
				ids.append(_humanize_stat_id(tid))
			return "Unit design: %s" % ", ".join(ids)
		"factory_type":
			return "Factory type: %s" % _humanize_stat_id(str(unlock.get("factory_type", "")))
		"production_category":
			return "Production: %s (%s)" % [
				_humanize_stat_id(str(unlock.get("category", ""))),
				unlock.get("min_factory_type", "any"),
			]
		"rule_flag":
			return "Enables %s" % _humanize_stat_id(str(unlock.get("flag", "")))
		_:
			return str(unlock.get("type", "unlock"))


func _format_percent_buff(value: float) -> String:
	var pct := int(round(value * 100.0)) if absf(value) <= 2.0 else int(round(value))
	if pct > 0:
		return "+%d%%" % pct
	if pct < 0:
		return "%d%%" % pct
	return "0%"


func _humanize_stat_id(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return ""
	var acronyms := {
		"usa": "USA", "uk": "UK", "eng": "ENG", "ger": "GER", "ita": "ITA",
		"jap": "JAP", "sov": "SOV", "fra": "FRA",
	}
	var tokens := s.replace("-", "_").split("_", false)
	var trailing_year := ""
	if tokens.size() >= 2 and tokens[tokens.size() - 1].is_valid_int() and tokens[tokens.size() - 1].length() == 4:
		trailing_year = tokens[tokens.size() - 1]
		tokens = tokens.slice(0, tokens.size() - 1)
	var words: PackedStringArray = []
	for tok in tokens:
		var low := str(tok).to_lower()
		if acronyms.has(low):
			words.append(str(acronyms[low]))
		else:
			words.append(low.capitalize())
	var joined := " ".join(words)
	if not trailing_year.is_empty():
		return "%s (%s)" % [joined, trailing_year]
	return joined


func _node_matches_domain_filter(node: Dictionary, domain_filter: String) -> bool:
	var domain := str(node.get("domain", ""))
	if domain_filter == "all" or domain_filter.is_empty():
		return true
	if domain_filter == "doctrine":
		return domain in DOCTRINE_DOMAIN_IDS or str(node.get("node_kind", "")) == "doctrine"
	return domain == domain_filter


func _domains_with_nodes() -> Array[String]:
	var found: Dictionary = {}
	for node in technology_nodes.values():
		var n: Dictionary = node as Dictionary
		var domain := str(n.get("domain", ""))
		if domain in DOCTRINE_DOMAIN_IDS or str(n.get("node_kind", "")) == "doctrine":
			found["doctrine"] = true
		elif not domain.is_empty():
			found[domain] = true
	var result: Array[String] = ["all"]
	for domain_id in DOMAIN_ORDER:
		if domain_id == "all":
			continue
		if found.has(domain_id):
			result.append(domain_id)
	for domain_key in found.keys():
		var domain_str := str(domain_key)
		if domain_str not in result:
			result.append(domain_str)
	return result


func get_domain_tab_labels() -> Array[String]:
	var labels: Array[String] = []
	for domain_id in DOMAIN_ORDER:
		if domain_id == "all":
			labels.append("All")
		elif domain_id == "doctrine":
			labels.append("Doctrine")
		else:
			labels.append(domain_id.replace("_", " ").capitalize())
	return labels


func get_domain_tab_ids() -> Array[String]:
	return DOMAIN_ORDER.duplicate()


# === Agent / espionage integration (Phase D) ===

func is_tech_compromised(country_tag: String, tech_id: String) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	var compromised: Dictionary = _ensure_country(tag).get("compromised_tech", {}) as Dictionary
	if not compromised.has(tech_id):
		return false
	var entry: Dictionary = compromised[tech_id] as Dictionary
	return _current_year < int(entry.get("until_year", 0))


func has_theft_protection(country_tag: String) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	return _current_year <= int(_ensure_country(tag).get("tech_theft_protection_until", 0))


func is_theft_target(tech_id: String) -> bool:
	if not technology_nodes.has(tech_id):
		return false
	var agent_block: Dictionary = (technology_nodes[tech_id] as Dictionary).get("agent", {}) as Dictionary
	return bool(agent_block.get("theft_target", false))


func get_stealable_tech_targets(actor_tag: String, victim_tag: String) -> Array[Dictionary]:
	var actor := actor_tag.strip_edges().to_upper()
	var victim := victim_tag.strip_edges().to_upper()
	var entries: Array[Dictionary] = []
	for tech_id in technology_nodes.keys():
		if not is_theft_target(str(tech_id)):
			continue
		var victim_status := get_node_status(victim, str(tech_id))
		if victim_status in ["locked", "unknown"]:
			continue
		var node: Dictionary = technology_nodes[tech_id] as Dictionary
		entries.append({
			"tech_id": str(tech_id),
			"name": str(node.get("name", tech_id)),
			"victim_status": victim_status,
			"actor_status": get_node_status(actor, str(tech_id)),
			"tree_id": str(node.get("tree_id", "")),
		})
	entries.sort_custom(
		func(a: Dictionary, b: Dictionary) -> bool:
			return str(a.get("name", "")) < str(b.get("name", "")),
	)
	return entries


func mission_requires_tech_target(mission_id: String) -> bool:
	if typeof(AgentManager) == TYPE_NIL:
		return mission_id == "steal_research"
	var mission: Dictionary = AgentManager.get_mission_definition(mission_id)
	return bool(mission.get("target_tech_required", mission_id == "steal_research"))


func apply_research_theft_from_mission(
	actor_tag: String,
	victim_tag: String,
	tech_id: String,
	progress_days: float,
	detected: bool,
	source_detail: String = "",
) -> Dictionary:
	var actor := actor_tag.strip_edges().to_upper()
	var victim := victim_tag.strip_edges().to_upper()
	var tid := tech_id.strip_edges()
	if tid.is_empty():
		tid = _best_steal_target_for_actor(actor, victim)
	var result := {
		"tech_id": tid,
		"tech_name": _tech_display_name(tid),
		"actor_days_applied": 0.0,
		"victim_days_lost": 0.0,
		"compromised": false,
		"blocked_by_protection": false,
	}
	if tid.is_empty():
		return result

	var effective_days := progress_days
	var protection_mult := 0.45
	# Specific tech defense (defend_tech_secrecy mission): if a counter-intel agent is actively defending THIS tech (Manhattan-style secrecy), much stronger protection.
	if typeof(AgentManager) != TYPE_NIL:
		for agent in AgentManager.get_agents_for_country(victim):
			if agent.assigned_target_tech_id == tid and agent.is_on_mission() and "counter_intelligence" in str(AgentManager.get_mission_definition(agent.current_mission_id).get("skill_requirement", "")).to_lower():
				protection_mult *= 0.4  # extra secrecy, like compartmentalized Manhattan project
				result["blocked_by_protection"] = true
				break
	if has_theft_protection(victim):
		effective_days *= protection_mult
		result["blocked_by_protection"] = true

	result["actor_days_applied"] = _add_research_progress_days(actor, tid, effective_days)
	result["victim_days_lost"] = _steal_progress_from_victim(victim, tid, effective_days * 0.65)

	if detected:
		_set_tech_compromised(victim, tid, _current_year + 2, source_detail)
		result["compromised"] = true

	_log_agent_tech_operation(actor, {
		"kind": "theft",
		"tech_id": tid,
		"victim_tag": victim,
		"days": effective_days,
		"detected": detected,
		"detail": source_detail,
	})
	_log_agent_tech_operation(victim, {
		"kind": "theft_victim",
		"tech_id": tid,
		"actor_tag": actor,
		"days": effective_days,
		"detected": detected,
		"detail": source_detail,
	})
	agent_tech_state_changed.emit(actor)
	agent_tech_state_changed.emit(victim)
	research_state_changed.emit(actor)
	research_state_changed.emit(victim)
	return result


func apply_tech_intel_bonus(actor_tag: String, rp_bonus: float, source_detail: String = "") -> void:
	var tag := actor_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	state["tech_intel_rp_bonus"] = float(state.get("tech_intel_rp_bonus", 0.0)) + rp_bonus
	_log_agent_tech_operation(tag, {
		"kind": "intel_bonus",
		"bonus": rp_bonus,
		"detail": source_detail,
	})
	agent_tech_state_changed.emit(tag)
	research_state_changed.emit(tag)


func apply_tech_theft_protection(country_tag: String, years: int = 3, source_detail: String = "") -> void:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	var until_year := _current_year + maxi(years, 1)
	state["tech_theft_protection_until"] = maxi(
		int(state.get("tech_theft_protection_until", 0)),
		until_year,
	)
	_log_agent_tech_operation(tag, {
		"kind": "protection",
		"until_year": until_year,
		"detail": source_detail,
	})
	agent_tech_state_changed.emit(tag)


func get_agent_tech_summary(country_tag: String) -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	var active_missions: Array[Dictionary] = []
	var compromised_count := 0
	var compromised: Dictionary = state.get("compromised_tech", {}) as Dictionary
	for tech_key in compromised.keys():
		if is_tech_compromised(tag, str(tech_key)):
			compromised_count += 1

	if typeof(AgentManager) != TYPE_NIL:
		for agent in AgentManager.get_agents_for_country(tag):
			if agent == null or not agent.is_on_mission():
				continue
			var mission: Dictionary = AgentManager.get_mission_definition(agent.current_mission_id)
			if str(mission.get("category", "")) != "technology":
				continue
			active_missions.append({
				"agent_name": agent.name,
				"mission_name": str(mission.get("name", agent.current_mission_id)),
				"target_tag": agent.assigned_target_tag,
				"target_tech_id": agent.assigned_target_tech_id,
				"target_tech_name": _tech_display_name(agent.assigned_target_tech_id),
				"progress_pct": int(agent.mission_progress * 100.0),
			})

	var log: Array = state.get("agent_tech_log", []) as Array
	var recent: Array[Dictionary] = []
	for i in range(mini(log.size(), 5)):
		if typeof(log[i]) == TYPE_DICTIONARY:
			recent.append((log[i] as Dictionary).duplicate())

	return {
		"tech_intel_rp_bonus": float(state.get("tech_intel_rp_bonus", 0.0)),
		"theft_protection_active": has_theft_protection(tag),
		"theft_protection_until": int(state.get("tech_theft_protection_until", 0)),
		"compromised_tech_count": compromised_count,
		"active_tech_missions": active_missions,
		"recent_operations": recent,
		"stolen_bank_count": (state.get("stolen_progress_bank", {}) as Dictionary).size(),
	}


func get_tech_agent_inspector_lines(country_tag: String, tech_id: String) -> Array[String]:
	var tag := country_tag.strip_edges().to_upper()
	var lines: Array[String] = []
	if not is_theft_target(tech_id):
		lines.append("Not a priority target for foreign espionage.")
		return lines

	var agent_meta: Dictionary = (technology_nodes.get(tech_id, {}) as Dictionary).get("agent", {}) as Dictionary
	if str(agent_meta.get("intel_domain", "")) == "technology":
		lines.append("Technology intel target — agents can accelerate or steal progress.")

	if is_tech_compromised(tag, tech_id):
		var entry: Dictionary = (_ensure_country(tag)["compromised_tech"] as Dictionary)[tech_id] as Dictionary
		lines.append(
			"Compromised until %d — research halted (%s)"
			% [int(entry.get("until_year", 0)), entry.get("detail", "espionage")]
		)

	var bank: Dictionary = _ensure_country(tag).get("stolen_progress_bank", {}) as Dictionary
	if bank.has(tech_id):
		lines.append(
			"Banked stolen progress: %.0f days (applies when research starts)"
			% float(bank[tech_id])
		)

	if has_theft_protection(tag):
		lines.append("Research security heightened — theft effectiveness reduced.")

	if typeof(AgentManager) != TYPE_NIL:
		for agent in AgentManager.get_agents_for_country(tag):
			if agent == null or not agent.is_on_mission():
				continue
			if agent.assigned_target_tech_id == tech_id:
				lines.append("Friendly op: %s — %s" % [
					agent.name,
					AgentManager.get_mission_definition(agent.current_mission_id).get("name", ""),
				])
				# Show specialist sponsor bonus for projects (key to Option 4 fun & agency)
				var node := technology_nodes.get(tech_id, {}) as Dictionary
				if str(node.get("node_kind", "")) == "project":
					var bonus: float = agent.get_project_sponsor_bonus("technology") if agent.has_method("get_project_sponsor_bonus") else 0.0
					if bonus > 0.0:
						lines.append("  Specialist sponsor bonus: +%.0f%% progress (role match!)" % (bonus * 100))

				# Agent special trait early unlock (not hard-coded; right agent + good conditions can unlock tech sooner for replay/interest)
				# (temporarily commented for indent; logic in cost calc)
				# var early: int = agent.get_early_unlock_years_bonus() if agent.has_method("get_early_unlock_years_bonus") else 0
				# if early > 0:
				# 	lines.append("  BREAKTHROUGH AGENT: %s trait allows ~%d year(s) earlier effective unlock on this tech!" % [agent.name, early])
		for agent in AgentManager.get_agents_for_country(tag):
			if agent == null or not agent.is_on_mission():
				continue
			if (
				agent.assigned_target_tag == tag
				and agent.assigned_target_tech_id == tech_id
				and agent.country_tag != tag
			):
				lines.append("Hostile op incoming: %s (%s)" % [agent.name, agent.country_tag])

	return lines


func _best_steal_target_for_actor(actor_tag: String, victim_tag: String) -> String:
	var options := get_stealable_tech_targets(actor_tag, victim_tag)
	for entry in options:
		if str(entry.get("victim_status", "")) == "in_progress":
			return str(entry.get("tech_id", ""))
	for entry in options:
		if str(entry.get("victim_status", "")) == "available":
			return str(entry.get("tech_id", ""))
	if not options.is_empty():
		return str(options[0].get("tech_id", ""))
	return ""


func _add_research_progress_days(country_tag: String, tech_id: String, days: float) -> float:
	if days <= 0.0 or tech_id.is_empty():
		return 0.0
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	for slot in state["active"] as Array:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = slot as Dictionary
		if str(entry.get("tech_id", "")) == tech_id:
			entry["progress_days"] = float(entry.get("progress_days", 0.0)) + days
			return days
	var bank: Dictionary = state.get("stolen_progress_bank", {}) as Dictionary
	bank[tech_id] = float(bank.get(tech_id, 0.0)) + days
	return days


func _steal_progress_from_victim(victim_tag: String, tech_id: String, days: float) -> float:
	if days <= 0.0:
		return 0.0
	var tag := victim_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	var removed := 0.0
	for slot in state["active"] as Array:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = slot as Dictionary
		if str(entry.get("tech_id", "")) != tech_id:
			continue
		var before := float(entry.get("progress_days", 0.0))
		entry["progress_days"] = maxf(0.0, before - days)
		removed = before - float(entry["progress_days"])
		break
	return removed


func _set_tech_compromised(
	country_tag: String,
	tech_id: String,
	until_year: int,
	detail: String,
) -> void:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	var compromised: Dictionary = state.get("compromised_tech", {}) as Dictionary
	compromised[tech_id] = {
		"until_year": until_year,
		"detail": detail,
		"since_year": _current_year,
	}


func _log_agent_tech_operation(country_tag: String, entry: Dictionary) -> void:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	var log: Array = state.get("agent_tech_log", []) as Array
	var row := entry.duplicate()
	row["year"] = _current_year
	log.insert(0, row)
	while log.size() > 20:
		log.pop_back()


# === Scenario starting tech (Phase E) ===

func _ai_research_enabled() -> bool:
	return OS.get_environment(AI_RESEARCH_ENV).strip_edges() == "1"


func _ai_research_at_war(tag: String) -> bool:
	# Read wars already stored by the campaign loop. Do not call
	# WarStateDomain.ensure_booted / war_count: those write peace_state.
	if typeof(GameData) == TYPE_NIL or not GameData.has_method("get_peace_state"):
		return false
	if not WarStateDomain.loop_enabled():
		return false
	var ps: Dictionary = GameData.get_peace_state()
	var raw: Variant = ps.get("campaign_wars", null)
	if not (raw is Dictionary):
		return false
	var wars_v: Variant = (raw as Dictionary).get("wars", {})
	if not (wars_v is Dictionary):
		return false
	var wars: Dictionary = wars_v as Dictionary
	var want := tag.strip_edges().to_upper()
	for key_v in wars.keys():
		var row_v: Variant = wars[key_v]
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v as Dictionary
		var a := str(row.get("a", "")).strip_edges().to_upper()
		var b := str(row.get("b", "")).strip_edges().to_upper()
		if a == want or b == want:
			return true
	return false


func _ai_research_weight(tag: String, category: String, at_war: bool) -> float:
	var w := AI_RESEARCH_NEUTRAL_WEIGHT
	var table_v: Variant = AI_RESEARCH_WEIGHTS.get(tag, null)
	if table_v is Dictionary and (table_v as Dictionary).has(category):
		w = float((table_v as Dictionary)[category])
	if at_war:
		# electronics is the radio/radar/sonar column. Trees do not split radio out.
		if category in AI_RESEARCH_WAR_CATEGORIES:
			w *= 1.5
		if category == "naval" and tag in AI_RESEARCH_NAVAL_POWERS:
			w *= 1.25
	return w


func _ai_research_score(tag: String, node: Dictionary, year: int, at_war: bool) -> float:
	var research: Dictionary = node.get("research", {}) as Dictionary
	var category := str(research.get("category", "")).strip_edges().to_lower()
	var weight := _ai_research_weight(tag, category, at_war)
	var era_min := int(node.get("era_min", year))
	var years_behind := maxi(year - era_min, 0)
	var catch_up := 1.0 + float(mini(years_behind, 20)) * 0.1
	var years_early := maxi(era_min - year, 0)
	var aot := 1.0
	if years_early > 0:
		var penalty := float(research.get("ahead_of_time_penalty_per_year", 0.1))
		aot = 1.0 / (1.0 + float(years_early) * penalty)
	var cost := get_effective_cost_days(node, year, tag)
	return weight * catch_up * aot / maxf(cost, 1.0)


func _ai_research_add_mutex_partners(blocked: Dictionary) -> void:
	var extra: Array[String] = []
	for tech_id_v in blocked.keys():
		var tech_id := str(tech_id_v)
		if tech_id.is_empty() or not technology_nodes.has(tech_id):
			continue
		var node: Dictionary = technology_nodes[tech_id] as Dictionary
		for raw in node.get("mutually_exclusive_with", []) as Array:
			extra.append(str(raw))
	for tech_id in extra:
		blocked[tech_id] = true


func _ai_research_blocked_ids(tag: String) -> Dictionary:
	var blocked: Dictionary = {}
	var state := _ensure_country(tag)
	var completed: Dictionary = state.get("completed", {}) as Dictionary
	for tech_id_v in completed.keys():
		if bool(completed[tech_id_v]):
			blocked[str(tech_id_v)] = true
	for slot_v in state.get("active", []) as Array:
		if typeof(slot_v) != TYPE_DICTIONARY:
			continue
		var tech_id := str((slot_v as Dictionary).get("tech_id", ""))
		if not tech_id.is_empty():
			blocked[tech_id] = true
	_ai_research_add_mutex_partners(blocked)
	return blocked


func _ai_research_candidate_blocked(tech_id: String, blocked: Dictionary) -> bool:
	if blocked.has(tech_id):
		return true
	if not technology_nodes.has(tech_id):
		return true
	var node: Dictionary = technology_nodes[tech_id] as Dictionary
	for raw in node.get("mutually_exclusive_with", []) as Array:
		if blocked.has(str(raw)):
			return true
	return false


func _choose_ai_research_targets(tag: String, slot_count: int) -> Array[String]:
	var chosen: Array[String] = []
	if slot_count <= 0 or _is_player_country(tag):
		return chosen
	var blocked := _ai_research_blocked_ids(tag)
	var at_war := _ai_research_at_war(tag)
	var year := _current_year
	var ids: Array[String] = []
	for key_v in technology_nodes.keys():
		ids.append(str(key_v))
	ids.sort()
	for _n in slot_count:
		var best_id := ""
		var best_score := -1.0
		var have_best := false
		for tech_id in ids:
			if _ai_research_candidate_blocked(tech_id, blocked):
				continue
			if get_node_status(tag, tech_id) != "available":
				continue
			var node: Dictionary = technology_nodes[tech_id] as Dictionary
			var score := _ai_research_score(tag, node, year, at_war)
			if (
				not have_best
				or score > best_score
				or (is_equal_approx(score, best_score) and tech_id < best_id)
			):
				best_score = score
				best_id = tech_id
				have_best = true
		if best_id.is_empty():
			break
		chosen.append(best_id)
		blocked[best_id] = true
		_ai_research_add_mutex_partners(blocked)
	return chosen


func _enqueue_ai_research(tag: String, action: String, targets: Array) -> void:
	if not _ai_research_enabled() or _is_player_country(tag):
		return
	var copy: Array[String] = []
	for raw in targets:
		var tech_id := str(raw).strip_edges()
		if not tech_id.is_empty():
			copy.append(tech_id)
	_ai_research_commands.append({
		"who": tag.strip_edges().to_upper(),
		"action": action,
		"targets": copy,
	})


func _queue_ai_research_fills() -> void:
	if not _ai_research_enabled():
		return
	var tags: Array[String] = []
	for key_v in country_state.keys():
		tags.append(str(key_v))
	tags.sort()
	for tag in tags:
		if _is_player_country(tag):
			continue
		var free := get_research_slots_max(tag) - get_active_research_count(tag)
		if free <= 0:
			continue
		var targets := _choose_ai_research_targets(tag, free)
		if targets.is_empty():
			continue
		_enqueue_ai_research(tag, "start_research", targets)


func _apply_one_ai_research_command(tag: String, cmd: Dictionary) -> void:
	var targets: Array = []
	if str(cmd.get("action", "")) == "fill_research_slots":
		var free := get_research_slots_max(tag) - get_active_research_count(tag)
		var picked := _choose_ai_research_targets(tag, free)
		for tech_id in picked:
			targets.append(tech_id)
	else:
		var raw_targets: Variant = cmd.get("targets", [])
		if raw_targets is Array:
			targets = raw_targets as Array
	for raw in targets:
		var tech_id := str(raw).strip_edges()
		if tech_id.is_empty():
			continue
		if not has_idle_research_slot(tag):
			break
		start_research(tag, tech_id)


func _apply_ai_research_commands() -> void:
	if _ai_research_commands.is_empty():
		return
	if not _ai_research_enabled():
		_ai_research_commands.clear()
		return
	var pending: Array = _ai_research_commands.duplicate()
	_ai_research_commands.clear()
	var tags: Array[String] = []
	for cmd_v in pending:
		if typeof(cmd_v) != TYPE_DICTIONARY:
			continue
		var who := str((cmd_v as Dictionary).get("who", "")).strip_edges().to_upper()
		if who.is_empty() or who in tags:
			continue
		tags.append(who)
	tags.sort()
	for tag in tags:
		if _is_player_country(tag):
			continue
		for cmd_v2 in pending:
			if typeof(cmd_v2) != TYPE_DICTIONARY:
				continue
			var cmd: Dictionary = cmd_v2 as Dictionary
			if str(cmd.get("who", "")).strip_edges().to_upper() != tag:
				continue
			_apply_one_ai_research_command(tag, cmd)


func reset_for_scenario() -> void:
	country_state.clear()
	_ai_research_commands.clear()


func apply_scenario_starting_tech(
	scenario_name: String,
	country_tags: Array,
	start_year: int,
) -> void:
	reset_for_scenario()
	set_current_year(start_year)
	var pack := _load_starting_pack(scenario_name.strip_edges())
	var defaults: Dictionary = {}
	var per_country: Dictionary = {}
	if not pack.is_empty():
		defaults = pack.get("defaults", {}) as Dictionary
		per_country = pack.get("countries", {}) as Dictionary
	else:
		defaults = {"completed": ["basic_machine_tools"], "research_slots": DEFAULT_RESEARCH_SLOTS}
		push_warning(
			"TechnologyManager: No starting tech file for scenario '%s', using minimal defaults"
			% scenario_name
		)

	var applied := 0
	var total_tags := country_tags.size()
	for i in range(total_tags):
		var raw_tag = country_tags[i]
		var tag := str(raw_tag).strip_edges().to_upper()
		if tag.is_empty():
			continue
		var override: Dictionary = per_country.get(tag, {}) as Dictionary
		var entry := _merge_starting_entry(defaults, override)
		await _apply_country_starting_entry(tag, entry, true)
		applied += 1
		# Report progress during tech apply so loading screen advances (instead of hanging at 25.1% while applying dozens of techs per country + diffusion etc.)
		# Yield to allow UI repaint of progress bar.
		if get_tree():
			await get_tree().process_frame
		var p: float = 0.251 + (float(applied) / max(1.0, float(total_tags))) * 0.005
		# Find LS the same way as ScenarioLoader for consistency during load.
		var root = get_tree().current_scene if get_tree() else null
		if root:
			var ls := root.find_child("LoadingScreen", true, false) as CanvasLayer
			if ls and ls.has_method("update_progress"):
				ls.call("update_progress", p, "Applying starting tech for " + tag + " (" + str(applied) + "/" + str(total_tags) + ")...")
				print("[LOAD PROGRESS] ", "%.1f" % (p * 100), "% - ", "Applying starting tech for " + tag + " (" + str(applied) + "/" + str(total_tags) + ")...")
	if _ai_research_enabled():
		_queue_ai_research_fills()
		_apply_ai_research_commands()
	print(
		"TechnologyManager: Applied starting tech for scenario '%s' (%d countries, year %d)"
		% [scenario_name, applied, start_year]
	)


func _load_starting_pack(scenario_name: String) -> Dictionary:
	var sn := scenario_name.strip_edges()
	# 1936-start playboards share the full 1936 starting-tech pack (not minimal defaults).
	if sn == "phase1_europe_test" or sn == "world_full" or sn == "world_accurate" or sn == "grand_theater":
		sn = "1936"
	var path := STARTING_DIR + sn + ".json"
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JsonDataLoader.load_variant(path, false)
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("TechnologyManager: Invalid starting tech JSON at %s" % path)
		return {}
	return parsed as Dictionary


func _merge_starting_entry(defaults: Dictionary, override: Dictionary) -> Dictionary:
	var out := defaults.duplicate(true)
	for key in override.keys():
		var value: Variant = override[key]
		if value is Array and out.get(key) is Array:
			var merged: Array = (out[key] as Array).duplicate()
			for item in value as Array:
				var s := str(item)
				if not s.is_empty() and s not in merged:
					merged.append(s)
			out[key] = merged
		else:
			out[key] = value
	return out


## === Save/Load support (SaveLoadManager extensibility contract) ===
## Returns the full mutable per-country research state. Trees and unlock registry
## are data-driven and rebuilt on _ready / apply.
func get_save_data() -> Dictionary:
	return {
		"country_state": country_state.duplicate(true),
		# _current_year is usually driven by TimeManager; include for robustness
		"current_year": _current_year,
		"custom_tech_nodes": custom_tech_nodes.duplicate(true),  # for edit mode persistence
	}

## Replaces research state and rebuilds derived indices. Call after scenario is loaded.
func apply_save_data(data: Dictionary) -> void:
	_ai_research_commands.clear()
	if data.has("country_state"):
		country_state = (data["country_state"] as Dictionary).duplicate(true)
	if data.has("current_year"):
		_current_year = int(data["current_year"])
	if data.has("custom_tech_nodes"):
		custom_tech_nodes = (data["custom_tech_nodes"] as Dictionary).duplicate(true)
	for raw_tag in country_state.keys():
		var st: Variant = country_state[raw_tag]
		if typeof(st) != TYPE_DICTIONARY:
			continue
		_migrate_legacy_state(str(raw_tag), st as Dictionary)

	_rebuild_unlock_indices()

	# Notify listeners so TechnologyScreen, map context, etc. refresh
	for tag in country_state.keys():
		research_state_changed.emit(str(tag))


## === In-Game Edit / Debug Mode for Tech Tree (symmetric to initiatives in GameData) ===
## get_editable_tech_tree: returns hybrid data-driven + custom + per-country progress for tweaks.
## add_custom_tech(tag or global, node_data): inject runtime tech (e.g. alt-history branch).
## edit_tech_progress, complete_tech_early, remove_custom_tech etc. Easy in-game (F10 or future panel).
## Persistence: customs in custom_tech_nodes (saved via get_save_data extension if needed; country_state for progress).
func get_editable_tech_tree(country_tag: String = "") -> Dictionary:
	# Full picture for edit: nodes (core + customs), per-country state/progress, era/domain filters.
	var out := {
		"core_nodes": technology_nodes.duplicate(true),
		"custom_nodes": custom_tech_nodes.duplicate(true),
		"merged_nodes": technology_nodes.duplicate(true),
		"country_progress": {},
		"eras": ERA_SWIMLANES.duplicate(true),
		"domains": DOMAIN_ORDER.duplicate(true)
	}
	for c_key: String in custom_tech_nodes.keys():
		out["merged_nodes"][c_key] = custom_tech_nodes[c_key]
	if not country_tag.is_empty():
		var tag: String = country_tag.strip_edges().to_upper()
		var st: Dictionary = get_country_state(tag)
		out["country_progress"][tag] = {
			"completed": st.get("completed", {}).duplicate(true),
			"active": st.get("active", []).duplicate(true),
			"research_slots": st.get("research_slots", DEFAULT_RESEARCH_SLOTS),
			"rp_pool": st.get("rp_pool", 0.0)
		}
	else:
		for t in country_state.keys():
			var st2: Dictionary = country_state[t]
			out["country_progress"][t] = {
				"completed": st2.get("completed", {}).duplicate(true),
				"active": st2.get("active", []).duplicate(true)
			}
	return out

func add_custom_tech(tech_id: String, node_data: Dictionary, for_country: String = "") -> bool:
	# Add custom/alt-history tech node (merged into trees for display/research). If for_country, affects only progress gate.
	var nid: String = tech_id.strip_edges()
	var nd: Dictionary = node_data.duplicate(true)
	nd["id"] = nid
	nd["custom"] = true
	nd["from_edit"] = true
	custom_tech_nodes[nid] = nd
	if not for_country.is_empty():
		var tag := for_country.strip_edges().to_upper()
		var st := _ensure_country(tag)
		# optional per-country custom flag
		if not st.has("custom_techs"):
			st["custom_techs"] = []
		if nid not in st["custom_techs"]:
			st["custom_techs"].append(nid)
	print("TECH EDIT: added custom tech '", nid, "' (", nd.get("name", ""), ") global + ", for_country)
	research_state_changed.emit(for_country if not for_country.is_empty() else "global")
	return true

func edit_tech_progress(country_tag: String, tech_id: String, progress_delta: float = 0.0, set_completed: bool = false) -> bool:
	var tag: String = country_tag.strip_edges().to_upper()
	var st: Dictionary = _ensure_country(tag)
	var nid: String = tech_id.strip_edges()
	if set_completed:
		if not st.has("completed"):
			st["completed"] = {}
		st["completed"][nid] = {"year": _current_year, "edit": true}
		# ensure custom visible to _complete_research path
		if custom_tech_nodes.has(nid) and not technology_nodes.has(nid):
			technology_nodes[nid] = custom_tech_nodes[nid]
		# apply via existing complete path (handles registry unlocks, signals)
		_complete_research(tag, nid)
		print("TECH EDIT: force completed ", nid, " for ", tag)
		return true
	if progress_delta != 0.0:
		if not st.has("active_progress"):
			st["active_progress"] = {}
		var cur: float = float(st["active_progress"].get(nid, 0.0))
		st["active_progress"][nid] = clamp(cur + progress_delta, 0.0, 100.0)
		print("TECH EDIT: progress ", nid, " for ", tag, " += ", progress_delta)
		research_state_changed.emit(tag)
		return true
	return false

func retool_tech_node(tech_id: String, changes: Dictionary) -> bool:
	# Edit cost/effect/prereqs for a node (core or custom)
	var nid: String = tech_id.strip_edges()
	var target: Dictionary = {}
	if custom_tech_nodes.has(nid):
		target = custom_tech_nodes[nid]
	elif technology_nodes.has(nid):
		target = technology_nodes[nid]  # note: mutates loaded; for runtime only, consider copy in real
	else:
		return false
	for k in changes:
		target[k] = changes[k]
	print("TECH EDIT: retooled ", nid, " changes keys=", changes.keys())
	research_state_changed.emit("global")
	return true

func remove_custom_tech(tech_id: String) -> bool:
	var nid := tech_id.strip_edges()
	if custom_tech_nodes.has(nid):
		custom_tech_nodes.erase(nid)
		print("TECH EDIT: removed custom ", nid)
		research_state_changed.emit("global")
		return true
	return false

func get_custom_techs() -> Dictionary:
	return custom_tech_nodes.duplicate(true)


func _apply_country_starting_entry(
	country_tag: String,
	entry: Dictionary,
	during_scenario_load: bool = false,
) -> void:
	var tag := country_tag.strip_edges().to_upper()
	var state := _ensure_country(tag)
	if entry.has("research_slots"):
		state["research_slots"] = maxi(int(entry["research_slots"]), 1)
	if entry.has("doctrine_xp"):
		state["doctrine_xp"] = maxi(int(entry["doctrine_xp"]), 0)

	for raw_key in entry.get("doctrine_keys_granted", []) as Array:
		var doctrine_key := str(raw_key).strip_edges()
		if doctrine_key.is_empty():
			continue
		var keys: Array = state["unlocked_doctrine_keys"] as Array
		if doctrine_key not in keys:
			keys.append(doctrine_key)

	var completed_ids: Array[String] = []
	for raw_id in entry.get("completed", []) as Array:
		var tech_id := str(raw_id).strip_edges()
		if not tech_id.is_empty():
			completed_ids.append(tech_id)
	await _apply_completed_techs_in_order(tag, completed_ids, during_scenario_load)
	_sync_doctrine_keys_to_leader_manager(tag, during_scenario_load)


func _apply_completed_techs_in_order(
	country_tag: String,
	tech_ids: Array[String],
	during_scenario_load: bool = false,
) -> void:
	var pending := tech_ids.duplicate()
	var tcount := 0
	var yield_every := 2 if during_scenario_load else 5
	# Headless / UNIT ORDER QA: a process_frame every 2 techs on the 3520 board
	# drowned F5 boot (--quit-after never reached QA). Graphical load still yields.
	if (
		DisplayServer.get_name() == "headless"
		or OS.has_feature("dedicated_server")
		or OS.get_environment("EOA_UNIT_ORDER_QA").strip_edges() == "1"
	):
		yield_every = 128 if during_scenario_load else 32
	for _attempt in range(32):
		if pending.is_empty():
			return
		var progressed := false
		for tech_id in pending.duplicate():
			tcount += 1
			if not technology_nodes.has(tech_id):
				push_warning(
					"TechnologyManager: Unknown starting tech '%s' for %s"
					% [tech_id, country_tag]
				)
				pending.erase(tech_id)
				continue
			if is_tech_completed(country_tag, tech_id):
				pending.erase(tech_id)
				progressed = true
				continue
			if not _starting_prerequisites_met(country_tag, tech_id):
				continue
			_grant_completed_tech_silent(country_tag, tech_id)
			pending.erase(tech_id)
			progressed = true
			if tcount % yield_every == 0 and get_tree():
				await get_tree().process_frame
		if not progressed:
			for tech_id in pending:
				# Phase1 test data uses subset of full Europe provinces/tech chains; expected for demo ids like 900x. Silent in normal runs (only warn if verbose).
				if OS.is_debug_build():
					push_warning(
						"TechnologyManager: Could not grant starting tech '%s' for %s (missing prerequisites) — often expected for phase1 subset data."
						% [tech_id, country_tag]
					)
			return


func _starting_prerequisites_met(country_tag: String, tech_id: String) -> bool:
	var node: Dictionary = technology_nodes.get(tech_id, {}) as Dictionary
	for raw_prereq in node.get("prerequisites", []) as Array:
		var prereq_id := str(raw_prereq)
		if prereq_id.is_empty():
			continue
		if not is_tech_completed(country_tag, prereq_id):
			return false
	return true


func _grant_completed_tech_silent(country_tag: String, tech_id: String) -> void:
	var tag := country_tag.strip_edges().to_upper()
	if is_tech_completed(tag, tech_id):
		return
	var state := _ensure_country(tag)
	(state["completed"] as Dictionary)[tech_id] = true
	var node: Dictionary = technology_nodes.get(tech_id, {}) as Dictionary
	var unlocks: Array = node.get("unlocks", []) as Array
	_unlock_registry.apply_unlocks(tag, tech_id, unlocks, state)
