# scripts/production/DesignManager.gd
## Per-country design lifecycle for production UI (active / previously used / obsolete).
## Modules inherit parent design status; no separate module obsolescence.
##
## Map Build Eligibility integration (Phase 1):
##   _eligible_design_ids and get_tech_eligible_design_ids now filter by technology
##   (via _is_tech_buildable + TechnologyManager gates).
##   Map callers should use MapTechnologyContext.is_design_buildable_in_province()
##   for the full province + controller context + future extensions (dev level, terrain, etc.).
##
## Nation-Specific Designs + Runtime Acquisition (Trade / Capture foundation)
##
## Data-driven ownership:
##   - UnitTemplate / design JSON can specify "owner_countries": ["GER", "FRA"] (or empty/"all" for universal/exportable).
##   - "exportable": true for future trade/licensing.
##
## Acquisition (grant_acquired_design is the SINGLE SOURCE OF TRUTH):
##   - grant_acquired_design(country_tag, design_id, kind = "captured" | "purchased" | "licensed")
##     This is the only method future systems should call:
##       • Capture on conquest (see FactoryManager.capture_province_factories)
##       • Espionage / agent missions (technology theft, prototype capture)
##       • Trade deals, licensing agreements, black market, war reparations, events
##   - Internally writes to the primary _acquired_designs[country][design_id] = kind
##   - Also maintains a legacy _acquired_foreign_designs shim (for backward compat during transition).
##   - has_acquired_design / _country_may_use_design / is_design_foreign_for now treat the grant path as authoritative.
##
## Picker / Production integration:
##   - _country_may_use_design + _catalog_design_ids + _buildable_design_ids filter the catalog.
##   - Foreign acquired designs appear in DesignPickerPopup under the "foreign" buckets (Active / Previously Used / Obsolete)
##     with proper icons (⚔ Captured, 💰 Purchased, 📜 Licensed) + source nation badges.
##   - format_origin_badge / format_origin_tooltip / acquisition_* helpers provide rich UI text.
##
## Conquest flow (current implementation):
##   1. MapManager.update_province_owner or combat logic changes province owner.
##   2. FactoryManager.capture_province_factories(province_id, new_owner) is called for the territory.
##   3. For each factory, we inspect current_production_design + previous_design.
##   4. Any foreign design the factory was actively producing is granted via grant_acquired_design(..., ACQUISITION_CAPTURED).
##   5. A lightweight toast is shown ("⚔ New design acquired: Panzer IV (Captured from GER)").
##   6. Next time the player opens the DesignPicker, the design appears in the Foreign Acquired section and can be produced (subject to tech + factory compatibility).
##
## Extension points for future sessions:
##   - Trade UI / black market: call grant_acquired_design(..., ACQUISITION_PURCHASED)
##   - Licensing deals / tech sharing: ACQUISITION_LICENSED
##   - Agent "Technology Theft" or "Prototype Capture" missions: direct call to grant_acquired_design
##   - War reparations / peace deals: batch grants
##   - Province trade / intelligence sharing: same API
##
## Save/load:
##   Primary key is "acquired_designs". Legacy "acquired_foreign_designs" is migrated on load.
##   mark_design_acquired is legacy (kept for now); new code should use grant_acquired_design.
extends Node

enum DesignStatus {
	ACTIVE,
	PREVIOUSLY_USED,
	OBSOLETE,
}

# Design Doctrines (hybrid Option 1+2 from assessment): ... (see full above, but placed here for syntax)
const DESIGN_DOCTRINES = {
	"rugged_redundancy": {
		"name": "Rugged Redundancy (P-47 style)",
		"description": "Extra tough with backups. +Durability/reliability vs damage. Higher weight/cost/time. Memorable 'tough' designs that survive hits.",
		"stat_mods": {"reliability": 1.2, "durability": 1.3, "weight": 1.15, "cost": 1.1, "production_time": 1.2},
		"module_tags": ["redundancy", "rugged_armor"],
		"real_world": "P-47 Thunderbolt: armored, redundant systems, survived heavy flak."
	},
	"lightweight_performance": {
		"name": "Lightweight Performance (Zero style)",
		"description": "Minimal structure for max speed/agility/range. Low cost/weight but low durability (fragile, no armor). High risk.",
		"stat_mods": {"speed": 1.25, "agility": 1.2, "weight": 0.85, "cost": 0.9, "durability": 0.7, "reliability": 0.9},
		"module_tags": ["lightweight", "high_performance"],
		"real_world": "Mitsubishi A6M Zero: exceptional maneuverability and range, but no pilot armor or self-sealing tanks."
	},
	"compartmentalized_survivability": {
		"name": "Compartmentalized Survivability (Ship style)",
		"description": "Internal compartments, damage control, fire suppression. +Survivability (less likely to sink/crit from hit/fire). +Weight/complexity. Ideal for capital ships and carriers.",
		"stat_mods": {"survivability": 1.4, "fire_resist": 1.3, "weight": 1.1, "cost": 1.05, "production_time": 1.15},
		"module_tags": ["compartment", "damage_control", "fire_suppression", "hull_reinforcement"],
		"real_world": "WWII BB/CV: watertight bulkheads, counter-flooding. +50%+ chance to survive torpedo hit without catastrophic loss."
	}
}

const OBSOLETE_AGE_YEARS := 30

const DOMAIN_ALL := "all"
const DOMAIN_LAND := "land"
const DOMAIN_NAVAL := "naval"
const DOMAIN_AIR := "air"
const DOMAIN_SPACE := "space"
const DOMAIN_SUPPORT := "support"

const DOMAIN_FILTER_LABELS: PackedStringArray = [
	"All",
	"Land",
	"Naval",
	"Air",
	"Space",
	"Support",
]

const DOMAIN_FILTER_DISPLAY: PackedStringArray = [
	"◇ All",
	"🚜 Land",
	"⚓ Naval",
	"✈ Air",
	"🛰 Space",
	"[FIX] Support",
]

enum DesignOwnership {
	DOMESTIC,
	FOREIGN_ACQUIRED,
	UNIVERSAL,
}

const ACQUISITION_CAPTURED := "captured"
const ACQUISITION_PURCHASED := "purchased"
const ACQUISITION_LICENSED := "licensed"

## country_tag (upper) -> design_id -> acquisition kind (captured / purchased / licensed)
var _acquired_designs: Dictionary = {}

const SPACE_VISUAL_ARCHETYPES: Array[String] = [
	"satellite",
	"space_station",
	"spacecraft",
	"launch_vehicle",
	"orbital_vehicle",
	"crew_vehicle",
	"super_heavy",
]

const SPACE_ICON_MAP: Dictionary = {
	"satellite": "res://assets/graphics/icons/space/satellite_recon.png",
	"space_station": "res://assets/graphics/icons/space/space_station_hab.png",
	"spacecraft": "res://assets/graphics/icons/space/ship_expanse.png",
	"corvette": "res://assets/graphics/icons/space/ship_corvette.png",
	"carrier": "res://assets/graphics/icons/space/ship_carrier.png",
	"cruiser": "res://assets/graphics/icons/space/ship_cruiser.png",
	"destroyer": "res://assets/graphics/icons/space/ship_destroyer.png",
}
func get_space_icon_for_template(template: UnitTemplate, design_id: String = "") -> String:
	var arch := str(template.visual_archetype if template else "").to_lower()
	if arch in SPACE_ICON_MAP:
		return SPACE_ICON_MAP[arch]
	for key in SPACE_ICON_MAP:
		if key in design_id.to_lower() or key in arch:
			return SPACE_ICON_MAP[key]
	# fallback new icons
	if "sat" in design_id.to_lower() or "gps" in design_id.to_lower() or "starlink" in design_id.to_lower():
		return "res://assets/graphics/icons/space/satellite_comms.png"
	if "station" in design_id.to_lower() or "mir" in design_id.to_lower():
		return "res://assets/graphics/icons/space/space_station_shipyard.png"
	return "res://assets/graphics/icons/space/ship_corvette.png"

## country_tag (upper) -> design_id -> true
var _used_designs: Dictionary = {}

## country_tag -> design_id -> last_used_year
var _last_used_year: Dictionary = {}

## Nation-specific designs: designs a country has acquired (via capture, purchase, etc.)
## country_tag -> design_id -> true
var _acquired_foreign_designs: Dictionary = {}

## Player/AI authored custom designs (designer duties authoring path).
## country_tag (upper) -> design_id -> design_data Dictionary
var _custom_designs: Dictionary = {}

## Bumped on every add / remove / change / grant / load so catalog memos cannot go stale.
var _designs_version: int = 0
## tag|domain|version|templates|year|tech|factory_fp -> Array[String]
var _active_designs_memo: Dictionary = {}
## tag|version|templates|year|tech|factory_fp -> classification pack
var _classification_pack_memo: Dictionary = {}


func get_designs_version() -> int:
	return _designs_version


func _bump_designs_version() -> void:
	_designs_version += 1
	_active_designs_memo.clear()
	_classification_pack_memo.clear()


func _ready() -> void:
	if typeof(TimeManager) != TYPE_NIL:
		if not TimeManager.game_year_advanced.is_connected(_on_game_year_advanced):
			TimeManager.game_year_advanced.connect(_on_game_year_advanced)


func _on_game_year_advanced(_year: int) -> void:
	# Age/obsolete classification depends on the calendar year.
	_bump_designs_version()


func get_current_year() -> int:
	if typeof(TimeManager) != TYPE_NIL:
		return TimeManager.get_current_year()
	if typeof(LeaderManager) != TYPE_NIL:
		return LeaderManager.get_current_year()
	return 2026


func mark_design_used(country_tag: String, design_id: String, year: int = -1) -> void:
	var tag := _norm_tag(country_tag)
	var did := design_id.strip_edges()
	if tag.is_empty() or did.is_empty():
		return
	if not _used_designs.has(tag):
		_used_designs[tag] = {}
	(_used_designs[tag] as Dictionary)[did] = true
	if not _last_used_year.has(tag):
		_last_used_year[tag] = {}
	var y := year if year > 0 else get_current_year()
	(_last_used_year[tag] as Dictionary)[did] = y
	_bump_designs_version()


func has_used_design(country_tag: String, design_id: String) -> bool:
	var tag := _norm_tag(country_tag)
	var bucket: Variant = _used_designs.get(tag, {})
	if typeof(bucket) != TYPE_DICTIONARY:
		return false
	return bool((bucket as Dictionary).get(design_id, false))


func get_design_status(country_tag: String, design_id: String) -> DesignStatus:
	var info := _classify_design(country_tag, design_id)
	return int(info.get("status", DesignStatus.ACTIVE)) as DesignStatus


func get_active_designs(country_tag: String, domain: String = DOMAIN_ALL) -> Array[String]:
	var tag := _norm_tag(country_tag)
	var key := _active_designs_memo_key(tag, domain)
	if _active_designs_memo.has(key):
		var cached: Array = _active_designs_memo[key]
		var copy: Array[String] = []
		for raw in cached:
			copy.append(str(raw))
		return copy
	var ids := _filter_ids_by_status(country_tag, DesignStatus.ACTIVE, domain)
	_active_designs_memo[key] = ids.duplicate()
	return ids


func get_previously_used_designs(country_tag: String, domain: String = DOMAIN_ALL) -> Array[String]:
	return _filter_ids_by_status(country_tag, DesignStatus.PREVIOUSLY_USED, domain)


func get_obsolete_designs(country_tag: String, domain: String = DOMAIN_ALL) -> Array[String]:
	return _filter_ids_by_status(country_tag, DesignStatus.OBSOLETE, domain)


func get_designs_for_picker(
	country_tag: String,
	domain: String = DOMAIN_ALL,
	show_obsolete: bool = false,
	factory: Factory = null,
	include_locked: bool = true,
) -> Dictionary:
	var tag := _norm_tag(country_tag)
	var buckets := _empty_picker_buckets()

	for design_id in _catalog_design_ids(tag, factory):
		if not _matches_domain(design_id, domain):
			continue
		if not _is_picker_era_visible(design_id):
			continue
		if not _is_tech_buildable(tag, design_id):
			if include_locked:
				_push_locked_design(buckets, tag, design_id)
			continue
		var status := get_design_status(tag, design_id)
		var owner_key := _ownership_bucket_key(tag, design_id)
		match status:
			DesignStatus.ACTIVE:
				(buckets[owner_key]["active"] as Array).append(design_id)
			DesignStatus.PREVIOUSLY_USED:
				if show_obsolete:
					(buckets[owner_key]["previously_used"] as Array).append(design_id)
			DesignStatus.OBSOLETE:
				if show_obsolete:
					(buckets[owner_key]["obsolete"] as Array).append(design_id)

	for key in ["domestic", "foreign"]:
		for section in ["active", "previously_used", "obsolete"]:
			_sort_design_ids(buckets[key][section] as Array)

	_sort_design_ids(buckets["locked_domestic"] as Array)
	_sort_design_ids(buckets["locked_foreign"] as Array)

	var domestic: Dictionary = buckets["domestic"]
	var foreign: Dictionary = buckets["foreign"]
	return {
		"domestic": domestic,
		"foreign": foreign,
		"locked_domestic": buckets["locked_domestic"],
		"locked_foreign": buckets["locked_foreign"],
		"active": _merge_ids(domestic["active"], foreign["active"]),
		"previously_used": _merge_ids(domestic["previously_used"], foreign["previously_used"]),
		"obsolete": _merge_ids(domestic["obsolete"], foreign["obsolete"]),
	}

## Public helper for Map Build Eligibility and other map systems.
## Returns only designs the country has the technology to build (lightweight Phase 1).
## This is the improved source for picker catalogs, production assignment, etc.
##
## Map callers should prefer:
##   MapTechnologyContext.is_design_buildable_in_province(province_id, design_id)
## for the full province + controller + future extension logic.
func get_tech_eligible_design_ids(country_tag: String, factory: Factory = null) -> Array[String]:
	return _eligible_design_ids(country_tag, factory)


func get_unlock_year(design_id: String) -> int:
	if GameData.design_data == null:
		return 1936
	var template: UnitTemplate = GameData.design_data.get_template(design_id)
	if template == null:
		return _year_from_id(design_id)
	var year := 0
	if template.unlock_year > 0:
		year = template.unlock_year
	else:
		var era := str(template.production_era).strip_edges()
		if era.is_empty():
			era = template.get_inferred_production_era()
		year = _era_to_year(era, design_id)
	for tech in template.unlock_tech:
		year = maxi(year, _year_from_id(str(tech)))
	year = maxi(year, _year_from_id(design_id))
	return year if year > 0 else 1936


func get_lifecycle_role(design_id: String) -> String:
	if GameData.design_data == null:
		return "unknown"
	var template: UnitTemplate = GameData.design_data.get_template(design_id)
	if template == null:
		return "unknown"
	if not template.lifecycle_role.is_empty():
		return template.lifecycle_role.strip_edges().to_lower()
	if not template.lifecycle_category.is_empty():
		return template.lifecycle_category.strip_edges().to_lower()
	return ProductionCostCalculator.infer_category(template)


func get_design_domain(design_id: String) -> String:
	if GameData.design_data == null:
		return DOMAIN_LAND
	var template: UnitTemplate = GameData.design_data.get_template(design_id)
	if template == null:
		return DOMAIN_LAND
	if not template.design_domain.is_empty():
		return template.design_domain.strip_edges().to_lower()
	return _infer_domain_from_template(template, design_id)


func is_only_design_in_role(country_tag: String, design_id: String) -> bool:
	var tag := _norm_tag(country_tag)
	var role := get_lifecycle_role(design_id)
	var count := 0
	for did in _buildable_design_ids(tag, null):
		if get_lifecycle_role(did) != role:
			continue
		if _is_tech_buildable(tag, did):
			count += 1
	return count <= 1


func get_design_nation_tag(design_id: String) -> String:
	if GameData.design_data == null:
		return _infer_nation_from_id(design_id)
	var template: UnitTemplate = GameData.design_data.get_template(design_id)
	if template == null:
		return _infer_nation_from_id(design_id)
	var explicit := template.design_nation.strip_edges().to_upper()
	if not explicit.is_empty() and explicit != "ALL":
		return explicit
	var owners: PackedStringArray = PackedStringArray()
	for raw in template.owner_countries:
		var ot := str(raw).strip_edges().to_upper()
		if ot.is_empty() or ot == "ALL":
			continue
		if ot not in owners:
			owners.append(ot)
	if owners.size() == 1:
		return owners[0]
	var inferred := _infer_nation_from_template(template, design_id)
	if inferred.is_empty():
		inferred = _infer_nation_from_id(str(template.display_name))
	if inferred.is_empty():
		for tech in template.unlock_tech:
			inferred = _infer_nation_from_id(str(tech))
			if not inferred.is_empty():
				break
	return inferred


func get_design_ownership(country_tag: String, design_id: String) -> DesignOwnership:
	var tag := _norm_tag(country_tag)
	var nation := get_design_nation_tag(design_id)
	if nation.is_empty():
		return DesignOwnership.UNIVERSAL
	if nation == tag:
		return DesignOwnership.DOMESTIC
	if has_acquired_design(tag, design_id):
		return DesignOwnership.FOREIGN_ACQUIRED
	return DesignOwnership.UNIVERSAL


func is_design_domestic_for(country_tag: String, design_id: String) -> bool:
	var tag := _norm_tag(country_tag)
	var nation := get_design_nation_tag(design_id)
	if nation == tag:
		return true
	if not nation.is_empty():
		return false
	# Empty nation is domestic only for truly generic templates — never for
	# foreign-named Universal variants (NZEF, SAAF, Chilean, Mandate, …).
	return not _looks_like_foreign_named_variant(design_id)


func is_design_foreign_for(country_tag: String, design_id: String) -> bool:
	var tag := _norm_tag(country_tag)
	var nation := get_design_nation_tag(design_id)
	if nation.is_empty() or nation == tag:
		return has_acquired_design(tag, design_id) and nation != tag and not nation.is_empty()
	return true


func country_may_use_design(country_tag: String, design_id: String) -> bool:
	return _country_may_use_design(country_tag, design_id)


func has_acquired_design(country_tag: String, design_id: String) -> bool:
	## Single source of truth check (grant_acquired_design is authoritative).
	## Checks the modern _acquired_designs dict first, then falls back to the legacy shim.
	var tag := _norm_tag(country_tag)
	var did := design_id.strip_edges()

	# Modern path (grant_acquired_design writes here with kind)
	var modern_bucket: Variant = _acquired_designs.get(tag, {})
	if typeof(modern_bucket) == TYPE_DICTIONARY and (modern_bucket as Dictionary).has(did):
		return true

	# Legacy shim (for saves created before grant was the single source, and mark_design_acquired calls)
	var legacy_bucket: Variant = _acquired_foreign_designs.get(tag, {})
	if typeof(legacy_bucket) == TYPE_DICTIONARY:
		return bool((legacy_bucket as Dictionary).get(did, false))

	return false


func get_acquisition_kind(country_tag: String, design_id: String) -> String:
	var tag := _norm_tag(country_tag)
	var bucket: Variant = _acquired_designs.get(tag, {})
	if typeof(bucket) != TYPE_DICTIONARY:
		return ""
	return str((bucket as Dictionary).get(design_id, "")).strip_edges().to_lower()


func grant_acquired_design(
	country_tag: String,
	design_id: String,
	kind: String = ACQUISITION_CAPTURED,
) -> void:
	## THE single public entry point for all acquisition (capture, purchase, licensing, future trade/espionage/etc.).
	## Callers should never touch the internal dicts directly.
	var tag := _norm_tag(country_tag)
	var did := design_id.strip_edges()
	if tag.is_empty() or did.is_empty():
		return

	# Primary modern store (with kind for rich UI)
	if not _acquired_designs.has(tag):
		_acquired_designs[tag] = {}
	var k := kind.strip_edges().to_lower()
	if k not in [ACQUISITION_CAPTURED, ACQUISITION_PURCHASED, ACQUISITION_LICENSED]:
		k = ACQUISITION_CAPTURED
	(_acquired_designs[tag] as Dictionary)[did] = k

	# Pragmatic legacy shim so that existing has_acquired_design / picker / _country_may_use_design
	# immediately see the design (transition period only).
	if not _acquired_foreign_designs.has(tag):
		_acquired_foreign_designs[tag] = {}
	(_acquired_foreign_designs[tag] as Dictionary)[did] = true

	# Note: mark_design_acquired is legacy and now just forwards here for safety.
	# Future code should call grant_acquired_design directly with the appropriate kind.
	_bump_designs_version()


func revoke_acquired_design(country_tag: String, design_id: String) -> void:
	var tag := _norm_tag(country_tag)
	var bucket: Variant = _acquired_designs.get(tag, {})
	if typeof(bucket) != TYPE_DICTIONARY:
		return
	(bucket as Dictionary).erase(design_id)
	var legacy_bucket: Variant = _acquired_foreign_designs.get(tag, {})
	if typeof(legacy_bucket) == TYPE_DICTIONARY:
		(legacy_bucket as Dictionary).erase(design_id)
	_bump_designs_version()


func acquisition_kind_label(kind: String) -> String:
	match kind.strip_edges().to_lower():
		ACQUISITION_PURCHASED:
			return "Purchased"
		ACQUISITION_LICENSED:
			return "Licensed"
		ACQUISITION_CAPTURED:
			return "Captured"
		_:
			return "Acquired"


func acquisition_icon(kind: String) -> String:
	match kind.strip_edges().to_lower():
		ACQUISITION_CAPTURED:
			return "⚔"
		ACQUISITION_PURCHASED:
			return "💰"
		ACQUISITION_LICENSED:
			return "📜"
		_:
			return "🌐"


## Short row prefix for picker lists: "🏠 Domestic", "🌐 ⚔ Captured · FRA", "◇ Universal".
func format_origin_badge(country_tag: String, design_id: String) -> String:
	var tag := _norm_tag(country_tag)
	if is_design_foreign_for(tag, design_id):
		return _format_foreign_badge(tag, design_id, true)
	var nation := get_design_nation_tag(design_id)
	if nation.is_empty():
		return "◇ Universal"
	if nation == tag:
		return "🏠 Domestic"
	return "🏠 %s" % nation


## Longer tooltip line for picker rows and inspectors.
func format_origin_tooltip(country_tag: String, design_id: String) -> String:
	var tag := _norm_tag(country_tag)
	if is_design_foreign_for(tag, design_id):
		return _format_foreign_badge(tag, design_id, false)
	var nation := get_design_nation_tag(design_id)
	if nation.is_empty():
		return "Universal design — any nation may produce when unlocked."
	if nation == tag:
		return "Domestic design — native to %s." % tag
	return "Domestic to %s (shown for %s)." % [nation, tag]


## Subtle list-row tint by how the design was acquired (foreign rows only).
func acquisition_row_color(country_tag: String, design_id: String) -> Color:
	if not is_design_foreign_for(country_tag, design_id):
		return Color("#c8d8f0")
	match get_acquisition_kind(country_tag, design_id):
		ACQUISITION_CAPTURED:
			return Color("#f0b8c0")
		ACQUISITION_PURCHASED:
			return Color("#f0d080")
		ACQUISITION_LICENSED:
			return Color("#98e0ff")
		_:
			return Color("#a8c8f0")


func _format_foreign_badge(country_tag: String, design_id: String, compact: bool) -> String:
	var kind := get_acquisition_kind(country_tag, design_id)
	var label := acquisition_kind_label(kind)
	var icon := acquisition_icon(kind)
	var source := get_design_nation_tag(design_id)
	if compact:
		if source.is_empty():
			return "🌐 %s %s" % [icon, label]
		return "🌐 %s %s · %s" % [icon, label, source]
	if source.is_empty():
		return "Foreign acquired (%s) — source nation unknown." % label.to_lower()
	return "Foreign design from %s — %s." % [source, label.to_lower()]


## === Runtime Acquisition (Capture / Trade / Future Systems) ===

## Helper called by conquest/capture systems (primarily FactoryManager).
## Inspects a captured factory's current/previous designs and grants any foreign ones
## the new owner does not already possess.
## Returns the number of *newly* acquired designs (0 if nothing new).
func try_grant_captured_designs_from_factory(factory: Factory, new_owner_tag: String) -> int:
	if factory == null or typeof(DesignManager) == TYPE_NIL:
		return 0
	if new_owner_tag.is_empty():
		return 0

	var candidates: Array[String] = []
	if not factory.current_production_design.is_empty():
		candidates.append(factory.current_production_design)
	if not factory.previous_design.is_empty() and factory.previous_design not in candidates:
		candidates.append(factory.previous_design)

	# Future: we could also scan assigned_lines / production lines for more designs,
	# but current/previous is the high-signal "what this factory was actually producing".

	return _try_grant_design_list(candidates, new_owner_tag, ACQUISITION_CAPTURED)


## Internal worker used by the public try_ helper and (in future) by trade/espionage paths.
func _try_grant_design_list(design_ids: Array, new_owner_tag: String, kind: String) -> int:
	var tag := _norm_tag(new_owner_tag)
	var newly_acquired := 0

	for raw in design_ids:
		var did := str(raw).strip_edges()
		if did.is_empty():
			continue
		if has_acquired_design(tag, did):
			continue  # already own it (domestic or previously acquired)

		var source_nation := get_design_nation_tag(did)
		grant_acquired_design(tag, did, kind)
		newly_acquired += 1
		_fire_acquisition_toast(tag, did, source_nation, kind)

	return newly_acquired


## Public convenience for MapManager (and any other province-level owner change).
## Queries FactoryManager for factories in the province and runs the per-factory grant logic.
## Safe to call even if FactoryManager is not ready.
func try_grant_from_captured_province(province_id: int, new_owner_tag: String) -> int:
	if typeof(FactoryManager) == TYPE_NIL:
		return 0
	var factories := FactoryManager.get_factories_in_province(province_id)
	var total := 0
	for f in factories:
		total += try_grant_captured_designs_from_factory(f, new_owner_tag)
	return total


## Lightweight non-intrusive toast using the established LeaderEventUI pattern.
## Message is intentionally rich so the player immediately understands what they gained and from whom.
func _fire_acquisition_toast(country_tag: String, design_id: String, source_nation: String, kind: String) -> void:
	if typeof(LeaderEventUI) == TYPE_NIL or not LeaderEventUI.has_method("show_toast"):
		return

	var display_name := design_id
	if GameData.design_data != null:
		var tmpl: UnitTemplate = GameData.design_data.get_template(design_id)
		if tmpl != null and not tmpl.display_name.is_empty():
			display_name = tmpl.display_name

	var icon := acquisition_icon(kind)
	var source := source_nation if not source_nation.is_empty() else "?"

	var msg := "%s New design acquired: %s (%s from %s)" % [
		icon,
		display_name,
		acquisition_kind_label(kind),
		source
	]

	# 5 seconds, non-error style
	LeaderEventUI.show_toast(msg, 5.0)


func design_row_search_blob(country_tag: String, design_id: String) -> String:
	var parts: PackedStringArray = [design_id.to_lower(), design_id.replace("_", " ").to_lower()]
	if GameData.design_data != null:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null:
			if not template.display_name.is_empty():
				parts.append(template.display_name.to_lower())
			for extra in [
				template.base_type,
				template.production_category,
				template.lifecycle_role,
				template.lifecycle_category,
				template.design_family,
				template.design_domain,
			]:
				var s := str(extra).strip_edges().to_lower()
				if not s.is_empty():
					parts.append(s.replace("_", " "))
	var badge := format_origin_badge(country_tag, design_id).to_lower()
	parts.append(badge)
	if is_design_foreign_for(country_tag, design_id):
		var kind := get_acquisition_kind(country_tag, design_id)
		parts.append(kind)
		parts.append(acquisition_kind_label(kind).to_lower())
		var source := get_design_nation_tag(design_id)
		if not source.is_empty():
			parts.append(source.to_lower())
	parts.append(str(get_unlock_year(design_id)))
	parts.append(get_design_domain(design_id))
	return " ".join(parts)


func sort_design_ids_for_display(ids: Array) -> Array[String]:
	var copy: Array[String] = []
	for raw in ids:
		copy.append(str(raw))
	_sort_design_ids(copy)
	return copy


func get_save_data() -> Dictionary:
	# Primary save key is now "acquired_designs" (populated exclusively by grant_acquired_design).
	# We also persist the legacy dict for maximum backward compat during the transition period.
	return {
		"used_designs": _used_designs.duplicate(true),
		"last_used_year": _last_used_year.duplicate(true),
		"acquired_designs": _acquired_designs.duplicate(true),
		"acquired_foreign_designs": _acquired_foreign_designs.duplicate(true),
		"custom_designs": _custom_designs.duplicate(true),
	}


func apply_save_data(data: Dictionary) -> void:
	_used_designs = (data.get("used_designs", {}) as Dictionary).duplicate(true)
	_last_used_year = (data.get("last_used_year", {}) as Dictionary).duplicate(true)

	# Load modern data (preferred)
	if data.has("acquired_designs"):
		_acquired_designs = (data.get("acquired_designs", {}) as Dictionary).duplicate(true)

	# Migrate legacy data (old saves or anything that used mark_design_acquired directly)
	if data.has("acquired_foreign_designs"):
		var legacy := (data.get("acquired_foreign_designs", {}) as Dictionary).duplicate(true)
		_acquired_foreign_designs = legacy
		# One-time migration: promote legacy entries into the modern dict as "captured"
		for tag in legacy.keys():
			var bucket: Dictionary = legacy[tag]
			if not _acquired_designs.has(tag):
				_acquired_designs[tag] = {}
			for did in bucket.keys():
				if not (_acquired_designs[tag] as Dictionary).has(str(did)):
					(_acquired_designs[tag] as Dictionary)[str(did)] = ACQUISITION_CAPTURED

	if data.has("custom_designs"):
		_custom_designs = (data.get("custom_designs", {}) as Dictionary).duplicate(true)
		_reregister_custom_templates()
	# Cache only: bump so get_active_designs / catalog memos cannot keep pre-load rows.
	# Restore contents are unchanged (SAVELOAD-DESIGN-1 owns dropping post-save templates).
	_bump_designs_version()


## === Custom designer authoring (full designer duties) ===

## Pack J — compute live design stats from modules (no simulated-only space stats).
func compute_design_stats(design_data: Dictionary) -> Dictionary:
	var data := design_data.duplicate(true) if design_data is Dictionary else {}
	var modules: Array = data.get("modules", []) if data.get("modules") is Array else []
	var domain := str(data.get("domain", "land")).strip_edges().to_lower()
	var power := 40.0
	var mass := 100.0
	var cost := 80.0
	var reliability := 0.75
	var soft_attack := 0.0
	var hard_attack := 0.0
	for raw in modules:
		var mid := ""
		var mod: Dictionary = {}
		if raw is Dictionary:
			mod = raw
			mid = str(raw.get("id", raw.get("module_id", "")))
		else:
			mid = str(raw)
		## Prefer catalog stats when module dict already carries stats
		power += float(mod.get("power", mod.get("power_draw", 8.0)))
		mass += float(mod.get("mass", mod.get("weight", 6.0)))
		cost += float(mod.get("cost", mod.get("ic_cost", 12.0)))
		reliability = clampf(reliability + float(mod.get("reliability", 0.0)) * 0.01, 0.35, 0.99)
		soft_attack += float(mod.get("soft_attack", mod.get("attack", 0.0)))
		hard_attack += float(mod.get("hard_attack", 0.0))
		## Optional catalog lookup via ClassDB if DesignDataLoader exists as global class
		if mid != "" and ClassDB.class_exists("DesignDataLoader"):
			pass  # catalog enrichment optional; module dict stats preferred
	if domain == "space":
		power = maxf(power, 50.0 + float(modules.size()) * 12.0)
		mass = maxf(20.0, 120.0 - float(modules.size()) * 4.0)
	var score := clampf(0.35 + 0.04 * float(modules.size()) + reliability * 0.3, 0.35, 1.0)
	return {
		"ok": true,
		"live": true,
		"domain": domain,
		"module_count": modules.size(),
		"power": power,
		"mass": mass,
		"cost": cost,
		"reliability": reliability,
		"soft_attack": soft_attack,
		"hard_attack": hard_attack,
		"score": score,
		"summary": "Design stats · %s · mods %d · power %.0f · mass %.0f · cost %.0f · rel %.0f%%" % [
			domain, modules.size(), power, mass, cost, reliability * 100.0,
		],
		"empty": false,
	}


## Register a player/AI authored design for a country. Single source of truth for
## SpaceDesignPopup / DomainDesignPopup finalize and dual full_designer_duties path.
func register_custom_design(country_tag: String, design_data: Dictionary) -> Dictionary:
	var tag := _norm_tag(country_tag)
	if tag.is_empty():
		return {"ok": false, "error": "empty_tag"}
	var data := design_data.duplicate(true) if design_data is Dictionary else {}
	var design_id := str(data.get("id", data.get("design_id", ""))).strip_edges()
	if design_id.is_empty():
		var dom := str(data.get("domain", "land")).strip_edges().to_lower()
		design_id = "custom_%s_%s_%d" % [tag.to_lower(), dom, Time.get_ticks_msec() % 100000]
		data["id"] = design_id
	data["id"] = design_id
	data["design_id"] = design_id
	data["owner"] = tag
	data["owner_countries"] = [tag]
	if not data.has("domain") or str(data.get("domain", "")).is_empty():
		data["domain"] = _infer_domain_from_id(design_id)
	if not data.has("modules"):
		data["modules"] = []
	data["frozen"] = true
	data["custom"] = true
	data["registered_year"] = get_current_year()
	data["composition"] = composition_blob_from_data(data)
	if not _custom_designs.has(tag):
		_custom_designs[tag] = {}
	(_custom_designs[tag] as Dictionary)[design_id] = data.duplicate(true)
	# Register as live UnitTemplate so ProductionLine/bootstrap do not WARN Unknown unit template.
	var template_ok := _register_custom_as_unit_template(tag, design_id, data)
	_bump_designs_version()
	# Mark used + grant as domestic active path so picker / production see it.
	mark_design_used(tag, design_id)
	if typeof(GameData) != TYPE_NIL and GameData.has_method("unlock_design"):
		GameData.call("unlock_design", tag, design_id)
	print("[DesignManager] register_custom_design %s for %s domain=%s modules=%s template=%s" % [
		design_id, tag, str(data.get("domain", "")), str(data.get("modules", [])), str(template_ok),
	])
	return {
		"ok": true,
		"live": true,
		"design_id": design_id,
		"country_tag": tag,
		"domain": str(data.get("domain", "")),
		"modules_n": (data.get("modules") as Array).size() if data.get("modules") is Array else 0,
		"custom": true,
		"template_registered": template_ok,
	}


## Put a frozen designer template on the map as a selectable ordered unit.
func field_design_on_map(
	country_tag: String,
	design_id: String,
	province_id: int = 710173,
	domain: String = "land",
	extras: Dictionary = {},
) -> Dictionary:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("field_designed_unit"):
		return {"ok": false, "error": "no_field_api"}
	return LeaderManager.field_designed_unit(country_tag, design_id, province_id, domain, extras)


## Recruit / refit through the organize queue (train days, core deploy, field-vs-new priority).
func enqueue_organize_on_map(plan: Dictionary) -> Dictionary:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("enqueue_organize"):
		return {"ok": false, "error": "no_organize_api"}
	return LeaderManager.enqueue_organize(plan)


func _register_custom_as_unit_template(country_tag: String, design_id: String, data: Dictionary) -> bool:
	if typeof(GameData) == TYPE_NIL or GameData.design_data == null:
		return false
	var dd = GameData.design_data
	if not dd.has_method("register_runtime_template_from_dict") and not dd.has_method("register_runtime_template"):
		return false
	var dom := str(data.get("domain", "land")).to_lower()
	var base_type := "Land"
	var visual := "medium_tank"
	var size_cat := "Medium"
	var prod_days := 45.0
	match dom:
		"naval":
			base_type = "Naval"
			visual = "destroyer"
			size_cat = "Medium"
			prod_days = 90.0
		"air":
			base_type = "Air"
			visual = "fighter"
			size_cat = "Light"
			prod_days = 30.0
		"space":
			base_type = "Space"
			visual = "satellite"
			size_cat = "Light"
			prod_days = 60.0
		_:
			base_type = "Land"
			visual = "medium_tank"
			size_cat = "Medium"
			prod_days = 45.0
	if str(data.get("visual_archetype", "")).strip_edges() != "":
		visual = str(data.get("visual_archetype")).strip_edges()
	var mod_ids: Array = []
	if data.get("modules") is Array:
		for m in data.get("modules") as Array:
			mod_ids.append(str(m))
	elif data.get("modules") is Dictionary:
		for k in (data.get("modules") as Dictionary).keys():
			mod_ids.append(str(k))
	var loadout: Dictionary = {}
	for i in range(mini(mod_ids.size(), 8)):
		loadout["slot_%d" % i] = str(mod_ids[i])
	var tpl_dict := {
		"id": design_id,
		"name": str(data.get("label", data.get("name", design_id.replace("_", " ").capitalize()))),
		"description": "Custom designer duties variant (%s)" % dom,
		"base_type": str(data.get("base_type", base_type)),
		"size_category": size_cat,
		"visual_archetype": visual,
		"design_family": "custom_%s" % dom,
		"design_domain": dom,
		"domain": dom,
		"design_nation": country_tag,
		"owner_countries": [country_tag],
		"exportable": false,
		"crew_required": 4 if dom == "land" else (200 if dom == "naval" else 1),
		"base_production_days": prod_days,
		"production_cost": 100.0 + float(mod_ids.size()) * 15.0,
		"production_category": dom,
		"lifecycle_role": dom,
		"lifecycle_category": dom,
		"base_stats": {
			"speed": 30.0 if dom != "naval" else 28.0,
			"reliability": 70.0,
			"armor": 20.0 if dom == "land" else 10.0,
			"soft_attack": 15.0,
			"hard_attack": 12.0,
			"fuel_consumption": 5.0,
			"supply_need": 8.0,
		},
		"module_loadout": loadout,
		"slots": {},
		"unlock_year": get_current_year(),
		"custom": true,
		"mobility": str(data.get("mobility", "foot")),
		"armor_element": str(data.get("armor_element", "")),
		"support": str(data.get("support", "")),
		"infantry_bns": int(data.get("infantry_bns", 1)),
		"tank_bns": int(data.get("tank_bns", 0)),
		"composition": composition_blob_from_data(data),
	}
	if dd.has_method("register_runtime_template_from_dict"):
		var tpl = dd.register_runtime_template_from_dict(tpl_dict)
		return tpl != null and str(tpl.id) == design_id
	# Fallback: construct and register
	var built: UnitTemplate = UnitTemplate.from_dict(tpl_dict)
	if built == null:
		return false
	return bool(dd.register_runtime_template(built))


func composition_blob_from_data(data: Dictionary) -> Dictionary:
	var src: Dictionary = data
	if data.get("composition") is Dictionary and not (data.get("composition") as Dictionary).is_empty():
		src = data.get("composition") as Dictionary
	var mob := str(src.get("mobility", data.get("mobility", "foot"))).strip_edges().to_lower()
	if mob.is_empty() or mob == "none":
		mob = "foot"
	var arm := str(src.get("armor_element", data.get("armor_element", ""))).strip_edges().to_lower()
	if arm in ["none", "foot"]:
		arm = ""
	var sup := str(src.get("support", data.get("support", ""))).strip_edges().to_lower()
	if sup in ["none", "foot"]:
		sup = ""
	var inf_n := clampi(int(src.get("infantry_bns", data.get("infantry_bns", 1))), 1, 6)
	var tank_n := clampi(int(src.get("tank_bns", data.get("tank_bns", 0))), 0, 3)
	var vis := str(src.get("visual_archetype", data.get("visual_archetype", ""))).strip_edges()
	if arm.is_empty():
		var blob := (vis + " " + str(data.get("id", data.get("design_id", "")))).to_lower()
		if "heavy" in blob and "tank" in blob:
			arm = "heavy_tank"
		elif "light" in blob and "tank" in blob:
			arm = "light_tank"
		elif "tank" in blob or "panzer" in blob or "armor" in blob:
			arm = "medium_tank"
	if tank_n <= 0 and arm != "":
		tank_n = 1
	return {
		"mobility": mob,
		"armor_element": arm,
		"support": sup,
		"infantry_bns": inf_n,
		"tank_bns": tank_n,
		"visual_archetype": vis,
	}


func composition_from_design(country_tag: String, design_id: String) -> Dictionary:
	var did := design_id.strip_edges()
	var custom: Dictionary = get_custom_design(country_tag, did)
	if not custom.is_empty():
		return composition_blob_from_data(custom)
	if typeof(GameData) != TYPE_NIL and GameData.design_data != null and GameData.design_data.has_method("get_template"):
		var tpl = GameData.design_data.get_template(did)
		if tpl != null:
			var blob: Dictionary = {}
			if "composition" in tpl and tpl.composition is Dictionary:
				blob = (tpl.composition as Dictionary).duplicate(true)
			if blob.is_empty():
				blob = {
					"visual_archetype": str(tpl.visual_archetype) if "visual_archetype" in tpl else "",
				}
			return composition_blob_from_data(blob)
	return composition_blob_from_data({})


func _reregister_custom_templates() -> void:
	for tag_v in _custom_designs.keys():
		var tag := str(tag_v)
		var bucket: Dictionary = _custom_designs[tag] as Dictionary
		for did_v in bucket.keys():
			var row: Dictionary = bucket[did_v] as Dictionary if bucket[did_v] is Dictionary else {}
			if row.is_empty():
				continue
			_register_custom_as_unit_template(tag, str(did_v), row)


func get_custom_design(country_tag: String, design_id: String) -> Dictionary:
	var tag := _norm_tag(country_tag)
	var did := design_id.strip_edges()
	if tag.is_empty() or did.is_empty():
		return {}
	if not _custom_designs.has(tag):
		return {}
	var bucket: Dictionary = _custom_designs[tag] as Dictionary
	if not bucket.has(did):
		return {}
	return (bucket[did] as Dictionary).duplicate(true)


func get_custom_design_ids(country_tag: String, domain: String = DOMAIN_ALL) -> Array[String]:
	var tag := _norm_tag(country_tag)
	var out: Array[String] = []
	if tag.is_empty() or not _custom_designs.has(tag):
		return out
	var bucket: Dictionary = _custom_designs[tag] as Dictionary
	for did in bucket.keys():
		var row: Dictionary = bucket[did] as Dictionary
		var ddom := str(row.get("domain", "")).to_lower()
		if domain != DOMAIN_ALL and not domain.is_empty() and ddom != domain.to_lower() and domain.to_lower() != "all":
			# also allow id inference match
			if not _matches_domain(str(did), domain):
				continue
		out.append(str(did))
	_sort_design_ids(out)
	return out


func has_custom_design(country_tag: String, design_id: String) -> bool:
	return not get_custom_design(country_tag, design_id).is_empty()


func _infer_domain_from_id(design_id: String) -> String:
	var id := design_id.to_lower()
	if "naval" in id or "ship" in id or "destroyer" in id or "cruiser" in id or "sub" in id:
		return DOMAIN_NAVAL
	if "air" in id or "fighter" in id or "bomber" in id or "cas" in id:
		return DOMAIN_AIR
	if "space" in id or "sat" in id or "orbital" in id or "station" in id:
		return DOMAIN_SPACE
	if "tank" in id or "armor" in id or "land" in id or "infantry" in id:
		return DOMAIN_LAND
	return DOMAIN_LAND


## === Nation-Specific Design Support (for Map Build Eligibility + future trade/capture) ===

func mark_design_acquired(country_tag: String, design_id: String) -> void:
	# Legacy compatibility shim — forwards to the single source of truth.
	# New code must call grant_acquired_design(..., ACQUISITION_CAPTURED) directly.
	grant_acquired_design(country_tag, design_id, ACQUISITION_CAPTURED)

# (duplicate legacy has_acquired_design removed — the strengthened version above that prefers
# the modern grant path is now the single implementation)


func domain_from_filter_index(index: int) -> String:
	match clampi(index, 0, DOMAIN_FILTER_LABELS.size() - 1):
		1:
			return DOMAIN_LAND
		2:
			return DOMAIN_NAVAL
		3:
			return DOMAIN_AIR
		4:
			return DOMAIN_SPACE
		5:
			return DOMAIN_SUPPORT
		_:
			return DOMAIN_ALL


func is_design_factory_compatible(design_id: String, factory: Factory) -> bool:
	if factory == null:
		return true
	if ProductionNavalRules.is_naval_design(design_id):
		return ProductionNavalRules.factory_can_build_naval(factory)
	return true


# --- Internal classification ---

func _template_count() -> int:
	if typeof(GameData) == TYPE_NIL or GameData.design_data == null:
		return 0
	if not ("templates" in GameData.design_data):
		return 0
	return int(GameData.design_data.templates.size())


func _completed_tech_count(country_tag: String) -> int:
	if typeof(TechnologyManager) == TYPE_NIL:
		return 0
	var tag := _norm_tag(country_tag)
	var completed: Dictionary = {}
	if "country_state" in TechnologyManager:
		var cs: Variant = TechnologyManager.country_state
		if cs is Dictionary:
			var st: Variant = (cs as Dictionary).get(tag, {})
			if st is Dictionary:
				var raw: Variant = (st as Dictionary).get("completed", {})
				if raw is Dictionary:
					completed = raw as Dictionary
	return completed.size()


func _in_production_id_set(country_tag: String) -> Dictionary:
	var out: Dictionary = {}
	if typeof(ProductionManager) == TYPE_NIL:
		return out
	if not ProductionManager.has_method("get_all_factories_for_country"):
		return out
	var factories: Variant = ProductionManager.get_all_factories_for_country(country_tag)
	if not (factories is Array):
		return out
	for factory in factories:
		if factory == null:
			continue
		if "current_production_design" in factory:
			var cur := str(factory.current_production_design).strip_edges()
			if not cur.is_empty():
				out[cur] = true
		if "assigned_lines" in factory:
			for line_id in factory.assigned_lines:
				if not ProductionManager.has_method("get_line"):
					continue
				var line = ProductionManager.get_line(str(line_id))
				if line != null and "design_id" in line:
					var lid := str(line.design_id).strip_edges()
					if not lid.is_empty():
						out[lid] = true
	return out


func _production_fingerprint(country_tag: String) -> String:
	if typeof(ProductionManager) == TYPE_NIL:
		return "0"
	if not ProductionManager.has_method("get_all_factories_for_country"):
		return "0"
	var factories: Variant = ProductionManager.get_all_factories_for_country(country_tag)
	if not (factories is Array):
		return "0"
	var bits: PackedStringArray = PackedStringArray()
	for factory in factories:
		if factory == null:
			continue
		var fid := ""
		if "id" in factory:
			fid = str(factory.get("id"))
		var cur := ""
		if "current_production_design" in factory:
			cur = str(factory.current_production_design)
		bits.append("F%s:%s" % [fid, cur])
		if "assigned_lines" in factory:
			for line_id in factory.assigned_lines:
				var did := ""
				if ProductionManager.has_method("get_line"):
					var line = ProductionManager.get_line(str(line_id))
					if line != null and "design_id" in line:
						did = str(line.design_id)
				bits.append("L%s:%s" % [str(line_id), did])
	bits.sort()
	return "|".join(bits) if not bits.is_empty() else "0"


func _active_designs_memo_key(tag: String, domain: String) -> String:
	return "%s|%s|%d|%d|%d|%d|%s" % [
		tag,
		domain,
		_designs_version,
		_template_count(),
		get_current_year(),
		_completed_tech_count(tag),
		_production_fingerprint(tag),
	]


func _classification_pack_key(tag: String) -> String:
	return "%s|%d|%d|%d|%d|%s" % [
		tag,
		_designs_version,
		_template_count(),
		get_current_year(),
		_completed_tech_count(tag),
		_production_fingerprint(tag),
	]


func _classification_pack(country_tag: String) -> Dictionary:
	var tag := _norm_tag(country_tag)
	var key := _classification_pack_key(tag)
	if _classification_pack_memo.has(key):
		return _classification_pack_memo[key]
	var in_prod: Dictionary = _in_production_id_set(tag)
	var buildable: Array[String] = _buildable_design_ids(tag, null)
	var meta: Dictionary = {}
	var peers_by_role: Dictionary = {}
	for did in buildable:
		var role := get_lifecycle_role(did)
		var year := get_unlock_year(did)
		var in_use := bool(in_prod.get(did, false))
		var used := has_used_design(tag, did) or in_use
		meta[did] = {
			"role": role,
			"year": year,
			"in_use": in_use,
			"used": used,
		}
		if not peers_by_role.has(role):
			peers_by_role[role] = []
		(peers_by_role[role] as Array).append({
			"id": did,
			"year": year,
			"used": used,
		})
	for role in peers_by_role.keys():
		var peers: Array = peers_by_role[role]
		peers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			return int(a.get("year", 0)) > int(b.get("year", 0))
		)
		peers_by_role[role] = peers
	var pack: Dictionary = {
		"tag": tag,
		"year": get_current_year(),
		"in_prod": in_prod,
		"buildable": buildable,
		"meta": meta,
		"peers": peers_by_role,
	}
	_classification_pack_memo.clear()
	_classification_pack_memo[key] = pack
	return pack


func _classify_from_pack(design_id: String, pack: Dictionary) -> Dictionary:
	var tag := str(pack.get("tag", ""))
	var current_year := int(pack.get("year", get_current_year()))
	var meta: Dictionary = pack.get("meta", {}) if pack.get("meta") is Dictionary else {}
	var in_prod: Dictionary = pack.get("in_prod", {}) if pack.get("in_prod") is Dictionary else {}
	var role := ""
	var unlock_year := 0
	var in_use := false
	var used := false
	if meta.has(design_id):
		var row: Dictionary = meta[design_id]
		role = str(row.get("role", ""))
		unlock_year = int(row.get("year", 0))
		in_use = bool(row.get("in_use", false))
		used = bool(row.get("used", false))
	else:
		role = get_lifecycle_role(design_id)
		unlock_year = get_unlock_year(design_id)
		in_use = bool(in_prod.get(design_id, false))
		used = has_used_design(tag, design_id) or in_use
	var peers_by_role: Dictionary = pack.get("peers", {}) if pack.get("peers") is Dictionary else {}
	var peers: Array = peers_by_role.get(role, []) if peers_by_role.has(role) else []

	if peers.is_empty():
		return {"status": DesignStatus.ACTIVE, "only_in_role": true}

	var newest_year := unlock_year
	if not peers.is_empty() and peers[0] is Dictionary:
		newest_year = int((peers[0] as Dictionary).get("year", unlock_year))
	var has_newer_peer := false
	for peer_v in peers:
		if not (peer_v is Dictionary):
			continue
		var peer: Dictionary = peer_v
		if str(peer.get("id", "")) == design_id:
			continue
		if int(peer.get("year", 0)) > unlock_year:
			has_newer_peer = true
			break

	var only_in_role := peers.size() == 1
	var is_newest := unlock_year >= newest_year

	if only_in_role or is_newest or in_use:
		return {"status": DesignStatus.ACTIVE, "only_in_role": only_in_role}

	# WWI / 1920s archive: hide unless "Show older designs" (or the line is in use).
	var id_l := design_id.to_lower()
	var is_archive_era := (
		(unlock_year > 0 and unlock_year <= 1925)
		or "1918" in id_l
		or "ww1" in id_l
		or "great_war" in id_l
	)
	if is_archive_era and not in_use:
		if used:
			return {"status": DesignStatus.PREVIOUSLY_USED, "only_in_role": only_in_role}
		return {"status": DesignStatus.OBSOLETE, "only_in_role": only_in_role}

	if not has_newer_peer:
		return {"status": DesignStatus.ACTIVE, "only_in_role": false}

	var age := current_year - unlock_year
	if age < OBSOLETE_AGE_YEARS:
		if used:
			return {"status": DesignStatus.PREVIOUSLY_USED, "only_in_role": false}
		return {"status": DesignStatus.ACTIVE, "only_in_role": false}

	if used:
		return {"status": DesignStatus.PREVIOUSLY_USED, "only_in_role": false}
	return {"status": DesignStatus.OBSOLETE, "only_in_role": false}


func _filter_ids_by_status(
	country_tag: String,
	status: DesignStatus,
	domain: String,
) -> Array[String]:
	var pack := _classification_pack(country_tag)
	var buildable: Array = pack.get("buildable", []) if pack.get("buildable") is Array else []
	var out: Array[String] = []
	for raw in buildable:
		var design_id := str(raw)
		var info := _classify_from_pack(design_id, pack)
		if int(info.get("status", DesignStatus.ACTIVE)) != int(status):
			continue
		if not _matches_domain(design_id, domain):
			continue
		out.append(design_id)
	_sort_design_ids(out)
	return out


func _classify_design(country_tag: String, design_id: String) -> Dictionary:
	return _classify_from_pack(design_id, _classification_pack(country_tag))


func _eligible_design_ids(country_tag: String, factory: Factory = null) -> Array[String]:
	return _buildable_design_ids(country_tag, factory)


func _buildable_design_ids(country_tag: String, factory: Factory = null) -> Array[String]:
	var out: Array[String] = []
	for design_id in _catalog_design_ids(country_tag, factory):
		if _is_tech_buildable(_norm_tag(country_tag), design_id):
			out.append(design_id)
	return out


func _catalog_design_ids(country_tag: String, factory: Factory = null) -> Array[String]:
	## Nation-visible designs (domestic, universal, or acquired foreign) — tech not applied.
	## Also includes player/AI custom designs from register_custom_design.
	var tag := _norm_tag(country_tag)
	var out: Array[String] = []
	if typeof(GameData) != TYPE_NIL and GameData.design_data != null:
		for template_id in GameData.design_data.templates.keys():
			var did := str(template_id)
			var template: UnitTemplate = GameData.design_data.get_template(did)
			if template == null:
				continue
			if not _country_may_use_design(tag, did):
				continue
			if factory != null and not is_design_factory_compatible(did, factory):
				continue
			out.append(did)
	# Custom designer duties designs always visible to owner nation.
	for cid in get_custom_design_ids(tag, DOMAIN_ALL):
		if cid in out:
			continue
		if factory != null and not is_design_factory_compatible(cid, factory):
			continue
		out.append(cid)
	return out


func _country_may_use_design(country_tag: String, design_id: String) -> bool:
	var tag := _norm_tag(country_tag)
	if tag.is_empty() or design_id.strip_edges().is_empty():
		return false
	if has_acquired_design(tag, design_id):
		return true
	if GameData.design_data != null:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null and not template.owner_countries.is_empty():
			var owners: Array[String] = []
			for raw in template.owner_countries:
				var ot := str(raw).strip_edges().to_upper()
				if ot.is_empty() or ot == "ALL":
					continue
				owners.append(ot)
			if not owners.is_empty() and tag not in owners:
				return false
			if tag in owners:
				return true
	var nation := get_design_nation_tag(design_id)
	if nation.is_empty():
		nation = _infer_nation_from_id(design_id)
	if nation.is_empty():
		# Untagged generic (mountain, marine, support) — era/tech still gate visibility.
		return true
	if nation == tag:
		return true
	return false


func _ownership_bucket_key(country_tag: String, design_id: String) -> String:
	if is_design_foreign_for(country_tag, design_id):
		return "foreign"
	return "domestic"


func _empty_picker_buckets() -> Dictionary:
	return {
		"domestic": {
			"active": [] as Array[String],
			"previously_used": [] as Array[String],
			"obsolete": [] as Array[String],
		},
		"foreign": {
			"active": [] as Array[String],
			"previously_used": [] as Array[String],
			"obsolete": [] as Array[String],
		},
		"locked_domestic": [] as Array[String],
		"locked_foreign": [] as Array[String],
	}


func _push_locked_design(buckets: Dictionary, country_tag: String, design_id: String) -> void:
	if is_design_foreign_for(country_tag, design_id):
		(buckets["locked_foreign"] as Array).append(design_id)
	else:
		(buckets["locked_domestic"] as Array).append(design_id)


func _merge_ids(a: Array, b: Array) -> Array[String]:
	var out: Array[String] = []
	for id in a:
		out.append(str(id))
	for id in b:
		var sid := str(id)
		if sid not in out:
			out.append(sid)
	return out


func _looks_like_foreign_named_variant(design_id: String) -> bool:
	var blob := design_id.strip_edges().to_lower()
	if GameData.design_data != null:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null:
			blob += " " + str(template.display_name).to_lower()
			blob += " " + str(template.design_family).to_lower()
	const MARKERS: PackedStringArray = [
		"nzef",
		"rnzaf",
		"saaf",
		"south african",
		"south_african",
		"(argentine)",
		"argentine",
		"(chilean)",
		"chilean",
		"(dutch)",
		"ukrainian",
		"mandate ",
		"mandate_",
		"lt vz",
		"lt_vz",
		"r-2 (",
		"nzl_",
		"saf_",
		"chl_",
		"arg_",
		"ukr_",
		"nld_",
		"pal_",
		"isr_",
		"syr_",
		"nga_",
		"romanian_r2",
		"norwegian",
		"nor_",
		"landsverk",
		"stuart",
		"m3_stuart",
		"australian",
		"aus_",
		"(polish)",
		"(canadian)",
		"(finnish)",
		"(brazilian)",
		"(mexican)",
		"(iraqi)",
		"(indian)",
		"(colombian)",
		"(azerbaijani)",
		"hms_",
		"brazilian",
		"brazil_",
		"canadian",
		"finnish",
		"finland_",
		"mexican",
		"mexico_",
		"polish",
		"poland_",
		"spanish",
		"turkish",
	]
	for marker in MARKERS:
		if marker in blob:
			return true
	return false


func _infer_nation_from_template(template: UnitTemplate, design_id: String) -> String:
	var family := template.design_family.strip_edges().to_lower()
	if not family.is_empty():
		var from_family := _nation_from_family_token(family)
		if not from_family.is_empty():
			return from_family
	var from_id := _infer_nation_from_id(design_id)
	if not from_id.is_empty():
		return from_id
	return _infer_nation_from_id(str(template.display_name))


func _infer_nation_from_id(design_id: String) -> String:
	var id_lower := design_id.strip_edges().to_lower()
	const PREFIX_TAGS: Array[Dictionary] = [
		{"prefix": "german_", "tag": "GER"},
		{"prefix": "ger_", "tag": "GER"},
		{"prefix": "usa_", "tag": "USA"},
		{"prefix": "us_", "tag": "USA"},
		{"prefix": "american_", "tag": "USA"},
		{"prefix": "sov_", "tag": "SOV"},
		{"prefix": "soviet_", "tag": "SOV"},
		{"prefix": "russian_", "tag": "SOV"},
		{"prefix": "fra_", "tag": "FRA"},
		{"prefix": "french_", "tag": "FRA"},
		{"prefix": "uk_", "tag": "ENG"},
		{"prefix": "eng_", "tag": "ENG"},
		{"prefix": "british_", "tag": "ENG"},
		{"prefix": "ita_", "tag": "ITA"},
		{"prefix": "italian_", "tag": "ITA"},
		{"prefix": "jap_", "tag": "JAP"},
		{"prefix": "japanese_", "tag": "JAP"},
		{"prefix": "chinese_", "tag": "CHN"},
		{"prefix": "chn_", "tag": "CHN"},
		{"prefix": "chi_", "tag": "CHN"},
		{"prefix": "pol_", "tag": "POL"},
		{"prefix": "polish_", "tag": "POL"},
		{"prefix": "hun_", "tag": "HUN"},
		{"prefix": "rom_", "tag": "ROM"},
		{"prefix": "spa_", "tag": "SPA"},
		{"prefix": "ottoman_", "tag": "TUR"},
		{"prefix": "tur_", "tag": "TUR"},
		{"prefix": "swedish_", "tag": "SWE"},
		{"prefix": "swe_", "tag": "SWE"},
		{"prefix": "fin_", "tag": "FIN"},
		{"prefix": "hol_", "tag": "HOL"},
		{"prefix": "bel_", "tag": "BEL"},
		{"prefix": "gre_", "tag": "GRE"},
		{"prefix": "yug_", "tag": "YUG"},
		{"prefix": "cze_", "tag": "CZE"},
		{"prefix": "can_", "tag": "CAN"},
		{"prefix": "ast_", "tag": "AST"},
		{"prefix": "bra_", "tag": "BRA"},
		{"prefix": "mex_", "tag": "MEX"},
		{"prefix": "egy_", "tag": "EGY"},
		{"prefix": "egypt_", "tag": "EGY"},
		{"prefix": "egyptian_", "tag": "EGY"},
		{"prefix": "iranian_", "tag": "IRN"},
		{"prefix": "persian_", "tag": "IRN"},
		{"prefix": "persia_", "tag": "IRN"},
		{"prefix": "irn_", "tag": "IRN"},
		{"prefix": "greenland_", "tag": "GRL"},
		{"prefix": "grl_", "tag": "GRL"},
		{"prefix": "danish_", "tag": "DNK"},
		{"prefix": "denmark_", "tag": "DNK"},
		{"prefix": "dnk_", "tag": "DNK"},
		{"prefix": "iceland_", "tag": "ISL"},
		{"prefix": "isl_", "tag": "ISL"},
		{"prefix": "new_zealand_", "tag": "NZL"},
		{"prefix": "nzl_", "tag": "NZL"},
		{"prefix": "south_african_", "tag": "SAF"},
		{"prefix": "saf_", "tag": "SAF"},
		{"prefix": "chilean_", "tag": "CHL"},
		{"prefix": "chile_", "tag": "CHL"},
		{"prefix": "chl_", "tag": "CHL"},
		{"prefix": "argentine_", "tag": "ARG"},
		{"prefix": "argentina_", "tag": "ARG"},
		{"prefix": "arg_", "tag": "ARG"},
		{"prefix": "ukrainian_", "tag": "UKR"},
		{"prefix": "ukraine_", "tag": "UKR"},
		{"prefix": "ukr_", "tag": "UKR"},
		{"prefix": "netherlands_", "tag": "HOL"},
		{"prefix": "holland_", "tag": "HOL"},
		{"prefix": "dutch_", "tag": "HOL"},
		{"prefix": "nld_", "tag": "HOL"},
		{"prefix": "palestinian_", "tag": "PAL"},
		{"prefix": "mandate_", "tag": "PAL"},
		{"prefix": "pal_", "tag": "PAL"},
		{"prefix": "israeli_", "tag": "ISR"},
		{"prefix": "isr_", "tag": "ISR"},
		{"prefix": "syrian_", "tag": "SYR"},
		{"prefix": "syria_", "tag": "SYR"},
		{"prefix": "syr_", "tag": "SYR"},
		{"prefix": "nigerian_", "tag": "NGA"},
		{"prefix": "nga_", "tag": "NGA"},
		{"prefix": "romanian_", "tag": "ROM"},
		{"prefix": "lt_vz_", "tag": "CZE"},
		{"prefix": "czechoslovak_", "tag": "CZE"},
		{"prefix": "norwegian_", "tag": "NOR"},
		{"prefix": "norway_", "tag": "NOR"},
		{"prefix": "nor_", "tag": "NOR"},
		{"prefix": "australian_", "tag": "AST"},
		{"prefix": "australia_", "tag": "AST"},
		{"prefix": "aus_", "tag": "AST"},
		{"prefix": "m3_stuart", "tag": "USA"},
		{"prefix": "hms_", "tag": "ENG"},
		{"prefix": "russian_", "tag": "SOV"},
		{"prefix": "rus_", "tag": "SOV"},
		{"prefix": "indian_", "tag": "RAJ"},
		{"prefix": "ind_", "tag": "RAJ"},
		{"prefix": "ins_", "tag": "RAJ"},
		{"prefix": "malaysian_", "tag": "MAL"},
		{"prefix": "malaysia_", "tag": "MAL"},
		{"prefix": "mys_", "tag": "MAL"},
		{"prefix": "thai_", "tag": "SIA"},
		{"prefix": "thailand_", "tag": "SIA"},
		{"prefix": "tha_", "tag": "SIA"},
		{"prefix": "colombian_", "tag": "COL"},
		{"prefix": "colombia_", "tag": "COL"},
		{"prefix": "col_", "tag": "COL"},
		{"prefix": "iraqi_", "tag": "IRQ"},
		{"prefix": "iraq_", "tag": "IRQ"},
		{"prefix": "irq_", "tag": "IRQ"},
		{"prefix": "panamanian_", "tag": "PAN"},
		{"prefix": "panama_", "tag": "PAN"},
		{"prefix": "pan_", "tag": "PAN"},
		{"prefix": "azerbaijani_", "tag": "AZR"},
		{"prefix": "azerbaijan_", "tag": "AZR"},
		{"prefix": "aze_", "tag": "AZR"},
		{"prefix": "indonesian_", "tag": "INS"},
		{"prefix": "indonesia_", "tag": "INS"},
		{"prefix": "idn_", "tag": "INS"},
		{"prefix": "saudi_", "tag": "SAU"},
		{"prefix": "sau_", "tag": "SAU"},
		{"prefix": "korean_", "tag": "KOR"},
		{"prefix": "korea_", "tag": "KOR"},
		{"prefix": "kor_", "tag": "KOR"},
		{"prefix": "brazilian_", "tag": "BRA"},
		{"prefix": "brazil_", "tag": "BRA"},
		{"prefix": "canadian_", "tag": "CAN"},
		{"prefix": "canada_", "tag": "CAN"},
		{"prefix": "finnish_", "tag": "FIN"},
		{"prefix": "finland_", "tag": "FIN"},
		{"prefix": "mexican_", "tag": "MEX"},
		{"prefix": "mexico_", "tag": "MEX"},
		{"prefix": "polish_", "tag": "POL"},
		{"prefix": "poland_", "tag": "POL"},
		{"prefix": "sweden_", "tag": "SWE"},
		{"prefix": "spanish_", "tag": "SPA"},
		{"prefix": "spain_", "tag": "SPA"},
		{"prefix": "turkish_", "tag": "TUR"},
		{"prefix": "turkey_", "tag": "TUR"},
	]
	for entry in PREFIX_TAGS:
		if id_lower.begins_with(str(entry.get("prefix", ""))):
			return str(entry.get("tag", ""))
	const TOKEN_TAGS: Array[Dictionary] = [
		{"need": "ju87", "tag": "GER"},
		{"need": "stuka", "tag": "GER"},
		{"need": "bf109", "tag": "GER"},
		{"need": "me109", "tag": "GER"},
		{"need": "bf110", "tag": "GER"},
		{"need": "fw190", "tag": "GER"},
		{"need": "he111", "tag": "GER"},
		{"need": "he177", "tag": "GER"},
		{"need": "ju88", "tag": "GER"},
		{"need": "panzer", "tag": "GER"},
		{"need": "panther", "tag": "GER"},
		{"need": "kar98", "tag": "GER"},
		{"need": "k98", "tag": "GER"},
		{"need": "tiger", "tag": "GER"},
		{"need": "stg44", "tag": "GER"},
		{"need": "mg42", "tag": "GER"},
		{"need": "bismarck", "tag": "GER"},
		{"need": "p51", "tag": "USA"},
		{"need": "mustang", "tag": "USA"},
		{"need": "sherman", "tag": "USA"},
		{"need": "garand", "tag": "USA"},
		{"need": "b17", "tag": "USA"},
		{"need": "b24", "tag": "USA"},
		{"need": "b29", "tag": "USA"},
		{"need": "p47", "tag": "USA"},
		{"need": "p38", "tag": "USA"},
		{"need": "fletcher", "tag": "USA"},
		{"need": "essex", "tag": "USA"},
		{"need": "spitfire", "tag": "ENG"},
		{"need": "hurricane", "tag": "ENG"},
		{"need": "lancaster", "tag": "ENG"},
		{"need": "enfield", "tag": "ENG"},
		{"need": "matilda", "tag": "ENG"},
		{"need": "churchill", "tag": "ENG"},
		{"need": "carcano", "tag": "ITA"},
		{"need": "cv33", "tag": "ITA"},
		{"need": "cv35", "tag": "ITA"},
		{"need": "semovente", "tag": "ITA"},
		{"need": "littorio", "tag": "ITA"},
		{"need": "macchi", "tag": "ITA"},
		{"need": "fiat_cr", "tag": "ITA"},
		{"need": "t34", "tag": "SOV"},
		{"need": "t-34", "tag": "SOV"},
		{"need": "kv1", "tag": "SOV"},
		{"need": "kv-1", "tag": "SOV"},
		{"need": "yak_", "tag": "SOV"},
		{"need": "il2", "tag": "SOV"},
		{"need": "mosin", "tag": "SOV"},
		{"need": "somua", "tag": "FRA"},
		{"need": "char_b", "tag": "FRA"},
		{"need": "mas36", "tag": "FRA"},
		{"need": "lebel", "tag": "FRA"},
		{"need": "zero", "tag": "JAP"},
		{"need": "a6m", "tag": "JAP"},
		{"need": "arisaka", "tag": "JAP"},
		{"need": "chi_ha", "tag": "JAP"},
		{"need": "yamato", "tag": "JAP"},
		{"need": "egyptian", "tag": "EGY"},
		{"need": "egypt_", "tag": "EGY"},
		{"need": "persian", "tag": "IRN"},
		{"need": "persia", "tag": "IRN"},
		{"need": "iranian", "tag": "IRN"},
		{"need": "greenland", "tag": "GRL"},
		{"need": "danish", "tag": "DNK"},
		{"need": "iceland", "tag": "ISL"},
		{"need": "nzef", "tag": "NZL"},
		{"need": "rnzaf", "tag": "NZL"},
		{"need": "new_zealand", "tag": "NZL"},
		{"need": "saaf", "tag": "SAF"},
		{"need": "south african", "tag": "SAF"},
		{"need": "south_african", "tag": "SAF"},
		{"need": "chilean", "tag": "CHL"},
		{"need": "argentine", "tag": "ARG"},
		{"need": "ukrainian", "tag": "UKR"},
		{"need": "(dutch)", "tag": "HOL"},
		{"need": "palestinian", "tag": "PAL"},
		{"need": "mandate", "tag": "PAL"},
		{"need": "lt vz", "tag": "CZE"},
		{"need": "lt_vz", "tag": "CZE"},
		{"need": "r-2 (", "tag": "ROM"},
		{"need": "norwegian", "tag": "NOR"},
		{"need": "landsverk", "tag": "NOR"},
		{"need": "m3_stuart", "tag": "USA"},
		{"need": "stuart", "tag": "USA"},
		{"need": "australian", "tag": "AST"},
		{"need": "brazilian", "tag": "BRA"},
		{"need": "canadian", "tag": "CAN"},
		{"need": "finnish", "tag": "FIN"},
		{"need": "mexican", "tag": "MEX"},
		{"need": "polish", "tag": "POL"},
		{"need": "spanish", "tag": "SPA"},
		{"need": "turkish", "tag": "TUR"},
	]
	for entry in TOKEN_TAGS:
		if str(entry.get("need", "")) in id_lower:
			return str(entry.get("tag", ""))
	return _nation_from_family_token(id_lower)


func _nation_from_family_token(token: String) -> String:
	var t := token.strip_edges().to_lower()
	if t.is_empty():
		return ""
	for universal in ["generic_", "multinational", "experimental_", "infantry_equipment"]:
		if universal in t or t == "generic":
			return ""
	const RULES: Array[Dictionary] = [
		{"need": "german", "tag": "GER"},
		{"need": "us_", "tag": "USA"},
		{"need": "american", "tag": "USA"},
		{"need": "soviet", "tag": "SOV"},
		{"need": "russian", "tag": "SOV"},
		{"need": "italian", "tag": "ITA"},
		{"need": "japanese", "tag": "JAP"},
		{"need": "uk_", "tag": "ENG"},
		{"need": "british", "tag": "ENG"},
		{"need": "french", "tag": "FRA"},
		{"need": "chinese", "tag": "CHN"},
		{"need": "ottoman", "tag": "TUR"},
		{"need": "swedish", "tag": "SWE"},
		{"need": "egyptian", "tag": "EGY"},
		{"need": "persian", "tag": "IRN"},
		{"need": "iranian", "tag": "IRN"},
		{"need": "greenland", "tag": "GRL"},
		{"need": "danish", "tag": "DNK"},
		{"need": "icelandic", "tag": "ISL"},
		{"need": "iceland", "tag": "ISL"},
		{"need": "new_zealand", "tag": "NZL"},
		{"need": "south_african", "tag": "SAF"},
		{"need": "chilean", "tag": "CHL"},
		{"need": "argentine", "tag": "ARG"},
		{"need": "argentina", "tag": "ARG"},
		{"need": "ukrainian", "tag": "UKR"},
		{"need": "ukraine", "tag": "UKR"},
		{"need": "netherlands", "tag": "HOL"},
		{"need": "holland", "tag": "HOL"},
		{"need": "dutch", "tag": "HOL"},
		{"need": "palestinian", "tag": "PAL"},
		{"need": "mandate", "tag": "PAL"},
		{"need": "israeli", "tag": "ISR"},
		{"need": "syrian", "tag": "SYR"},
		{"need": "nigerian", "tag": "NGA"},
		{"need": "romanian", "tag": "ROM"},
		{"need": "czechoslovak", "tag": "CZE"},
		{"need": "czech", "tag": "CZE"},
		{"need": "norwegian", "tag": "NOR"},
		{"need": "australian", "tag": "AST"},
		{"need": "us_armored", "tag": "USA"},
		{"need": "us_army", "tag": "USA"},
		{"need": "us_air", "tag": "USA"},
		{"need": "us_naval", "tag": "USA"},
		{"need": "brazilian", "tag": "BRA"},
		{"need": "canadian", "tag": "CAN"},
		{"need": "finnish", "tag": "FIN"},
		{"need": "mexican", "tag": "MEX"},
		{"need": "polish", "tag": "POL"},
		{"need": "spanish", "tag": "SPA"},
		{"need": "turkish", "tag": "TUR"},
	]
	for rule in RULES:
		if str(rule.get("need", "")) in t:
			return str(rule.get("tag", ""))
	return ""


func _is_design_in_active_production(country_tag: String, design_id: String) -> bool:
	if typeof(ProductionManager) == TYPE_NIL:
		return false
	for factory in ProductionManager.get_all_factories_for_country(country_tag):
		if factory == null:
			continue
		if factory.current_production_design == design_id:
			return true
		for line_id in factory.assigned_lines:
			var line := ProductionManager.get_line(str(line_id))
			if line != null and line.design_id == design_id:
				return true
	return false


func _is_picker_era_visible(design_id: String) -> bool:
	var year := get_unlock_year(design_id)
	var cur := get_current_year()
	if year > cur:
		return false
	return true


func _is_tech_buildable(country_tag: String, design_id: String) -> bool:
	if typeof(StartingQueues1936) != TYPE_NIL and StartingQueues1936.design_in_country_recipe(country_tag, design_id):
		return true
	if not _is_picker_era_visible(design_id):
		return false
	if GameData.design_data != null and typeof(TechnologyManager) != TYPE_NIL:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null:
			var nodes: Dictionary = {}
			if TechnologyManager.get("technology_nodes") is Dictionary:
				nodes = TechnologyManager.technology_nodes
			for tech in template.unlock_tech:
				var tid := str(tech).strip_edges()
				if tid.is_empty() or not nodes.has(tid):
					continue
				if TechnologyManager.has_method("is_tech_completed") and not bool(
					TechnologyManager.is_tech_completed(country_tag, tid)
				):
					return false
	if typeof(TechnologyManager) == TYPE_NIL:
		return true
	return TechnologyManager.is_unit_design_available(country_tag, design_id)


func _matches_domain(design_id: String, domain: String) -> bool:
	var d := domain.strip_edges().to_lower()
	if d.is_empty() or d == DOMAIN_ALL:
		return true
	return get_design_domain(design_id) == d


func _infer_domain_from_template(template: UnitTemplate, design_id: String) -> String:
	if template.is_infantry_equipment():
		return DOMAIN_LAND
	if _is_space_template(template, design_id):
		return DOMAIN_SPACE
	var bt := template.base_type.strip_edges().to_lower()
	if ProductionNavalRules.is_naval_template(template):
		return DOMAIN_NAVAL
	var cat := ProductionCostCalculator.infer_category(template).to_lower()
	if ProductionNavalRules.is_naval_category(cat):
		return DOMAIN_NAVAL
	if bt == "air":
		return DOMAIN_AIR
	if cat in ["aa", "radar", "logistics", "drone", "support", "sam", "ew"]:
		return DOMAIN_SUPPORT
	if cat == "rocket":
		return DOMAIN_SUPPORT
	if cat.contains("helicopter") or cat.contains("cas"):
		return DOMAIN_AIR
	return DOMAIN_LAND


func _is_space_template(template: UnitTemplate, design_id: String) -> bool:
	var bt := template.base_type.strip_edges().to_lower()
	if bt == "space":
		return true
	var cat := ProductionCostCalculator.infer_category(template).to_lower()
	if cat == "space":
		return true
	var arch := template.visual_archetype.strip_edges().to_lower()
	if not arch.is_empty():
		if arch in SPACE_VISUAL_ARCHETYPES:
			return true
		if arch.contains("satellite") or arch.contains("space_station") or arch.contains("spacecraft"):
			return true
		if arch.contains("launch_vehicle") or arch.contains("orbital"):
			return true
	var id_lower := design_id.strip_edges().to_lower()
	var family := template.design_family.strip_edges().to_lower()
	for token in [
		"satellite",
		"space_station",
		"space_shuttle",
		"spacecraft",
		"launch_vehicle",
		"crew_vehicle",
		"starship",
		"soyuz",
		"shenzhou",
		"artemis",
		"sls_",
		"space_force",
		"orbital",
		"tiangong",
		"starlink",
	]:
		if token in id_lower or token in family:
			return true
	# Ground MLRS / tactical rockets are not space production.
	if arch.contains("rocket_launcher") or arch.contains("mlrs") or arch.contains("icbm_launcher"):
		return false
	if "icbm" in id_lower and bt != "space":
		return false
	return false


func _era_to_year(era: String, design_id: String) -> int:
	var e := era.strip_edges().to_lower()
	match e:
		"ww1", "great_war":
			return 1918
		"interwar":
			return 1936
		"ww2", "world_war_2":
			return 1942
		"early_cold_war":
			return 1955
		"late_cold_war":
			return 1975
		"modern":
			return 2005
		"future", "space":
			return 2030
	var from_id := _year_from_id(design_id)
	if from_id != 1936:
		return from_id
	return 1940

# Apply design doctrine (from 3-option assessment hybrid): sets base mods and tags for module filtering. Called when player selects base model in designer.
# Returns modified stats or loads suggested modules. Keeps fun/memorable (doctrine choice) + trade-offs (explicit in UI/modules).
func apply_design_doctrine(design_id: String, doctrine_key: String) -> Dictionary:
	if not DESIGN_DOCTRINES.has(doctrine_key):
		return {}
	var doctrine = DESIGN_DOCTRINES[doctrine_key]
	var result = {"mods": doctrine.get("stat_mods", {}), "suggested_modules": [], "flavor": doctrine.get("description", ""), "real_world": doctrine.get("real_world", "")}
	# In full designer: apply mods to base stats, filter available modules by tags.
	# Example: for "rugged_redundancy", unlock redundancy modules, +durability.
	print("[DESIGN DOCTRINE] Applied %s to %s: %s (trade-offs: weight/cost for protection)" % [doctrine_key, design_id, doctrine.get("name")])
	return result

# Get available doctrines for a domain/era (for designer UI).
func get_available_doctrines(domain: String = "", era: String = "") -> Array:
	var avail = []
	for key in DESIGN_DOCTRINES:
		# Filter by domain if needed (e.g. compartmentalized great for naval).
		avail.append({"key": key, "name": DESIGN_DOCTRINES[key]["name"], "desc": DESIGN_DOCTRINES[key]["description"]})
	return avail

# Integrate service doctrine with unit design (high-level guideline for agents/AI in picker/design).
# E.g., if army "blitzkrieg", prefer mobile armor modules, apply bonuses to designs.
# Player micro overrides in designer; doctrine gives direction + national bonuses.
func get_designs_filtered_by_service_doctrine(country_tag: String, service: String, base_catalog: Array) -> Array:
	var doctrine := ""
	if typeof(LeaderManager) != TYPE_NIL:
		doctrine = LeaderManager.get_service_doctrine(country_tag, service)
	if doctrine.is_empty() or not DESIGN_DOCTRINES.has(doctrine):
		return base_catalog
	var def := DESIGN_DOCTRINES[doctrine] as Dictionary
	var filtered := []
	var bonus_tags: Array = def.get("module_tags", [])
	for d in base_catalog:
		var tpl: UnitTemplate = null
		if typeof(GameData) != TYPE_NIL and GameData.design_data != null:
			tpl = GameData.design_data.get_template(str(d))
		if tpl == null:
			filtered.append(d)
			continue
		var arch := str(tpl.visual_archetype).to_lower()
		# Prefer matching archetype (e.g. mobile for blitz)
		if "blitz" in doctrine and ("tank" in arch or "mobile" in arch):
			filtered.append(d)
		elif "attrition" in doctrine and ("artillery" in arch or "infantry" in arch):
			filtered.append(d)
		else:
			filtered.append(d)  # all, but AI would weight
	# In real: weight by doctrine, or auto-apply mods.
	print("[SERVICE DOCTRINE FILTER] For %s %s doctrine '%s': filtered designs prefer %s archetypes" % [country_tag, service, doctrine, bonus_tags])
	return filtered

func _year_from_id(design_id: String) -> int:
	var id := design_id.to_lower()
	for decade in [2040, 2030, 2026, 2020, 2010, 2000, 1990, 1980, 1970, 1960, 1950, 1945, 1940, 1939, 1936, 1918]:
		if str(decade) in id:
			return decade
	return 1936


func _sort_design_ids(ids: Array[String]) -> void:
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ya := get_unlock_year(a)
		var yb := get_unlock_year(b)
		if ya != yb:
			return ya > yb
		return a < b
	)


func _norm_tag(country_tag: String) -> String:
	return country_tag.strip_edges().to_upper()
