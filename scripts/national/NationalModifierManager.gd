# scripts/national/NationalModifierManager.gd
extends Node

## Lightweight system for temporary national-level modifiers (debuffs and buffs).
## Used by Agent influence missions, future National Spirits, Focuses, Events, etc.
##
## Effects are simple dictionaries with modifiers, duration, and source tracking.

signal national_modifier_applied(country_tag: String, effect_id: String)
signal national_modifier_expired(country_tag: String, effect_id: String)

var country_modifiers: Dictionary = {}  # country_tag -> Array[Dictionary]
## Monotonic suffix for effect ids that callers do not name. Saved with the modifier blob.
var _effect_seq: int = 0

var _current_year: int = 1936
var _last_year_ticked: int = -1  # Dedup guard for year signal (TM + Leader both may fire during migration)


func _ready() -> void:
	# Prefer central TimeManager for monthly (and yearly) ticks.
	# Decay of temp modifiers is driven by game_month_advanced (1 per month).
	# game_year_advanced is connected for year sync / legacy fan-out only (no batch tick).
	if typeof(TimeManager) != TYPE_NIL:
		if not TimeManager.game_month_advanced.is_connected(_on_game_month_advanced):
			TimeManager.game_month_advanced.connect(_on_game_month_advanced)
		if not TimeManager.game_year_advanced.is_connected(_on_game_year_advanced):
			TimeManager.game_year_advanced.connect(_on_game_year_advanced)
	elif typeof(LeaderManager) != TYPE_NIL:
		# Fallback during transition
		LeaderManager.game_year_advanced.connect(_on_game_year_advanced)


func _on_game_year_advanced(year: int) -> void:
	if year == _last_year_ticked:
		return
	_last_year_ticked = year
	set_current_year(year)
	# Yearly boundary sync only (no decay work here — monthly signal drives tick_modifiers(1) x12).
	# Guard prevents double execution if both TimeManager and LeaderManager year signals fire.

func _on_game_month_advanced(year: int, month: int) -> void:
	set_current_year(year)
	# Monthly decay/tick for temporary national effects (the main point of monthly ticks)
	tick_modifiers(1)


func set_current_year(year: int) -> void:
	_current_year = year


# === Core API ===

## Applies a temporary national effect.
## effect_data should follow the standard structure:
## {
##   "effect_id": String (unique),
##   "source": String (e.g. "agent_mission", "national_focus"),
##   "source_detail": String (optional),
##   "modifiers": Dictionary (e.g. {"stability": -5.0, "prestige_gain": -0.2}),
##   "duration_months": int,
##   "remaining_months": int,
##   "is_debuff": bool (optional)
## }
func apply_national_effect(country_tag: String, effect_data: Dictionary) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	if tag.is_empty() or effect_data.is_empty():
		return false

	var effect := effect_data.duplicate(true)

	# Ensure required fields
	if not effect.has("effect_id") or str(effect.get("effect_id", "")).is_empty():
		effect["effect_id"] = alloc_effect_id(tag, str(effect.get("source", "unknown")))

	if not effect.has("remaining_months"):
		effect["remaining_months"] = int(effect.get("duration_months", 6))

	if not effect.has("duration_months"):
		effect["duration_months"] = int(effect["remaining_months"])

	if not effect.has("modifiers"):
		effect["modifiers"] = {}

	if not effect.has("source"):
		effect["source"] = "unknown"

	# Remove any existing effect with the same ID (refresh behavior).
	# remove_effect() erases the country key when the last effect is removed — re-create the bucket before append.
	remove_effect(tag, effect["effect_id"])

	# Dictionary / JSON leftover is an untyped Array. A typed assign from
	# that Variant SCRIPT ERRORs on the second Begin after Return to Title.
	var effects: Array[Dictionary] = []
	var stored: Variant = country_modifiers.get(tag, [])
	if stored is Array:
		effects.assign(stored)
	country_modifiers[tag] = effects
	effects.append(effect)
	national_modifier_applied.emit(tag, effect["effect_id"])
	return true


func alloc_effect_id(country_tag: String, source: String) -> String:
	_effect_seq += 1
	var day := 0
	if typeof(TimeManager) != TYPE_NIL and "total_days_elapsed" in TimeManager:
		day = int(TimeManager.total_days_elapsed)
	var src := source.strip_edges()
	if src.is_empty():
		src = "unknown"
	return "%s_%s_d%d_%d" % [country_tag.strip_edges().to_upper(), src, day, _effect_seq]


func note_effect_id(effect_id: String) -> void:
	var parts := effect_id.split("_")
	if parts.size() < 2:
		return
	var day_tok := str(parts[parts.size() - 2])
	var tail := str(parts[parts.size() - 1])
	if not day_tok.begins_with("d") or not day_tok.substr(1).is_valid_int():
		return
	if tail.is_valid_int():
		_effect_seq = maxi(_effect_seq, int(tail))


func apply_saved_effect_seq(seq: int) -> void:
	_effect_seq = maxi(0, seq)
	for tag in country_modifiers.keys():
		var effects: Variant = country_modifiers[tag]
		if not effects is Array:
			continue
		for row in effects as Array:
			if row is Dictionary:
				note_effect_id(str((row as Dictionary).get("effect_id", "")))


## Advances all modifiers by the given number of months.
func tick_modifiers(months: int = 12) -> void:
	for country_tag in country_modifiers.keys():
		var effects: Array = country_modifiers[country_tag]
		var to_remove: Array = []

		for i in range(effects.size()):
			var effect: Dictionary = effects[i]
			var remaining := int(effect.get("remaining_months", 0)) - months
			effect["remaining_months"] = remaining

			if remaining <= 0:
				to_remove.append(i)
				national_modifier_expired.emit(country_tag, str(effect.get("effect_id", "")))

		# Remove expired effects (in reverse order)
		for i in range(to_remove.size() - 1, -1, -1):
			effects.remove_at(to_remove[i])

		if effects.is_empty():
			country_modifiers.erase(country_tag)


## Returns the combined modifier value for a given key across all active effects for the country.
## Positive and negative values are summed.
func get_national_modifier(country_tag: String, key: String) -> float:
	var tag := country_tag.strip_edges().to_upper()
	if not country_modifiers.has(tag):
		return 0.0

	var raw_key := key.strip_edges()
	var total := 0.0
	# prestige_gain is a monthly rate, not the Ascendancy score.
	if raw_key == "prestige_gain":
		for effect in country_modifiers[tag] as Array:
			var mods_rate: Dictionary = effect.get("modifiers", {})
			if mods_rate.has("prestige_gain"):
				total += float(mods_rate["prestige_gain"])
		return total

	var want := raw_key
	if typeof(NationalMetersDomain) != TYPE_NIL:
		want = NationalMetersDomain.alias_pillar(raw_key)
	for effect in country_modifiers[tag] as Array:
		var mods: Dictionary = effect.get("modifiers", {})
		for mk in mods.keys():
			if str(mk) == "prestige_gain":
				continue
			if str(mk) == raw_key:
				total += float(mods[mk])
				continue
			var mapped := str(mk)
			if typeof(NationalMetersDomain) != TYPE_NIL:
				mapped = NationalMetersDomain.alias_pillar(str(mk))
			if mapped == want:
				total += float(mods[mk])

	return total


## Returns all currently active effects for a country.
func get_active_effects(country_tag: String) -> Array[Dictionary]:
	var tag := country_tag.strip_edges().to_upper()
	var out: Array[Dictionary] = []
	if not country_modifiers.has(tag):
		return out
	for item in country_modifiers[tag] as Array:
		if item is Dictionary:
			out.append((item as Dictionary).duplicate(true))
	return out


## Removes a specific effect by ID.
func remove_effect(country_tag: String, effect_id: String) -> bool:
	var tag := country_tag.strip_edges().to_upper()
	if not country_modifiers.has(tag):
		return false

	var effects: Array = country_modifiers[tag]
	for i in range(effects.size()):
		if str(effects[i].get("effect_id", "")) == effect_id:
			effects.remove_at(i)
			national_modifier_expired.emit(tag, effect_id)
			if effects.is_empty():
				country_modifiers.erase(tag)
			return true
	return false


## Clears all modifiers for a country (useful on scenario reset).
func clear_country_modifiers(country_tag: String) -> void:
	var tag := country_tag.strip_edges().to_upper()
	if country_modifiers.has(tag):
		country_modifiers.erase(tag)


## Clears everything (for full reset).
func clear_all_modifiers() -> void:
	country_modifiers.clear()


## Returns a dictionary of production-relevant modifiers for a country.
## This aggregates all active temporary effects and can be extended for stability baseline later.
func get_production_modifiers(country_tag: String, production_layer: String = "") -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	var result := {
		"output_multiplier": 1.0,
		"reliability_multiplier": 1.0,
		"retooling_days_multiplier": 1.0,
		"cost_multiplier": 1.0,
		"infrastructure_repair": 0.0,  # Consumed by MapManager repair system (tech + national focus support for infrastructure)
		"resource_output_multiplier": 1.0,  # For agent resource discovery / exploration boosts
	}

	if typeof(TechnologyManager) != TYPE_NIL:
		var tech_mods := TechnologyManager.get_technology_modifiers(tag)
		for key in tech_mods.keys():
			var val := float(tech_mods[key])
			match key:
				"production_speed", "factory_output", "output_multiplier":
					result["output_multiplier"] *= (1.0 + val)
				"reliability":
					result["reliability_multiplier"] *= (1.0 + val)
				"retooling_time", "retooling_days_multiplier":
					result["retooling_days_multiplier"] *= (1.0 + val)
				"production_cost", "cost_multiplier":
					result["cost_multiplier"] *= (1.0 + val)
				# Layered/additive manufacturing (additive_manuf_1985): flexibility speeds retool/custom, reduces waste/cost
				"production_flexibility":
					result["retooling_days_multiplier"] *= maxf(0.5, 1.0 - val * 0.6)  # e.g. 0.25 -> ~15% faster retool
					result["cost_multiplier"] *= maxf(0.6, 1.0 - val * 0.4)
				"material_efficiency":
					result["cost_multiplier"] *= maxf(0.5, 1.0 - val * 0.5)  # nanotech synergy too

	if not country_modifiers.has(tag):
		return result

	for effect in country_modifiers[tag] as Array:
		var mods: Dictionary = effect.get("modifiers", {})
		for key in mods.keys():
			var val := float(mods[key])
			match key:
				"production_speed", "factory_output", "output_multiplier":
					result["output_multiplier"] *= (1.0 + val)
				"reliability":
					result["reliability_multiplier"] *= (1.0 + val)
				"retooling_time", "retooling_days_multiplier":
					result["retooling_days_multiplier"] *= (1.0 + val)
				"production_cost", "cost_multiplier":
					result["cost_multiplier"] *= (1.0 + val)
				# Layered/additive manufacturing (additive_manuf_1985): flexibility speeds retool/custom, reduces waste/cost
				"production_flexibility":
					result["retooling_days_multiplier"] *= maxf(0.5, 1.0 - val * 0.6)  # e.g. 0.25 -> ~15% faster retool
					result["cost_multiplier"] *= maxf(0.6, 1.0 - val * 0.4)
				"material_efficiency":
					result["cost_multiplier"] *= maxf(0.5, 1.0 - val * 0.5)  # nanotech synergy too
				"stability":
					# Simple stability effect: negative stability reduces output
					if val < 0:
						var penalty := clampf(absf(val) * 0.01, 0.0, 0.25)  # 1% per stability point, capped
						result["output_multiplier"] *= (1.0 - penalty)
				"resource_output", "resource_output_multiplier", "resource_production":
					result["resource_output_multiplier"] *= (1.0 + val)

	# Per-line layered production paradigm (mass/automated/additive/nano) — extend NMM for layer-specific (called per-line from PM resolve, folds into output/reliab/cost/retool like flex)
	if production_layer and not str(production_layer).is_empty():
		var l := str(production_layer).to_lower()
		var ls := 1.0; var lq := 1.0; var lc := 1.0; var lr := 1.0
		if l == "mass":
			ls = 1.15; lq = 0.90; lc = 1.10
		elif l == "automated":
			ls = 1.05; lq = 1.05; lr = 0.95
		elif l == "additive":
			ls = 0.85; lq = 1.20; lc = 1.15; lr = 0.75
		elif l == "nano":
			ls = 0.60; lq = 1.40; lc = 1.35; lr = 0.60
		result["output_multiplier"] *= ls
		result["reliability_multiplier"] *= lq
		result["cost_multiplier"] *= lc
		result["retooling_days_multiplier"] *= lr
	return result

## Returns resource-relevant modifiers (for discovery, output from agents/exploration).
func get_resource_modifiers(country_tag: String) -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	var result := {
		"resource_output_multiplier": 1.0,
	}
	if tag.is_empty() or not country_modifiers.has(tag):
		return result
	for effect in country_modifiers[tag] as Array:
		var mods: Dictionary = effect.get("modifiers", {})
		for key in mods.keys():
			var val := float(mods[key])
			match key:
				"resource_output", "resource_output_multiplier", "resource_production":
					result["resource_output_multiplier"] *= (1.0 + val)
	return result

## Returns combat-relevant modifiers for a country (army_org, defence, planning, etc.).
func get_combat_modifiers(country_tag: String) -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	var result := {
		"army_org_factor": 0.0,
		"defence_factor": 0.0,
		"planning_speed": 0.0,
		"manpower_factor": 0.0,
		"attack_factor": 0.0,
		"reconnaissance": 0.0,
		"encryption": 0.0,
		"attrition_reduction": 0.0,
		"interdiction_resistance": 0.0,
		# New tech expansion wiring (biotech, sonic/CB, drones, scanners, shields, phasers, tele, layered, VR etc)
		"infantry_enhancement": 0.0,
		"soldier_enhancement": 0.0,
		"precision_strike": 0.0,
		"defensive_shielding": 0.0,
		"energy_weapon_dmg": 0.0,
		"area_denial": 0.0,
		"space_strike_bonus": 0.0,
		"orbital_guided_munitions": 0.0,  # for preview/resolver: orbital strikes as special support or direct attacks, high prec guided impacts
		"space_support_factor": 0.0,
		"non_lethal_control": 0.0,
		"terror_factor": 0.0,
		"detection_range": 0.0,
		"stealth_detection": 0.0,
		"rapid_deployment": 0.0,
		"manpower_replacement": 0.0,
		"training_efficiency": 0.0,
	}

	if not country_modifiers.has(tag):
		return result

	for effect in country_modifiers[tag] as Array:
		var mods: Dictionary = effect.get("modifiers", {})
		for key in mods.keys():
			var val := float(mods[key])
			if key in result:
				result[key] += val

	if typeof(TechnologyManager) != TYPE_NIL:
		var tech_mods := TechnologyManager.get_technology_modifiers(tag)
		for key in tech_mods.keys():
			var val := float(tech_mods[key])
			if key in result:
				result[key] += val
			else:
				result[key] = val

	return result


## Returns supply-relevant modifiers for a country (primarily supply_consumption).
func get_supply_modifiers(country_tag: String) -> Dictionary:
	var tag := country_tag.strip_edges().to_upper()
	var result := {
		"supply_consumption": 0.0,   # additive to multiplier (negative = better)
		"attrition_reduction": 0.0,  # positive = reduces attrition (good)
		"interdiction_resistance": 0.0, # positive = reduces interdiction chance (good)
		"planning_speed": 0.0,
		"reconnaissance": 0.0,
		"encryption": 0.0,
		"infrastructure_repair": 0.0,
	}

	if not country_modifiers.has(tag):
		return result

	for effect in country_modifiers[tag] as Array:
		var mods: Dictionary = effect.get("modifiers", {})
		for key in mods.keys():
			var val := float(mods[key])
			match key:
				"supply_consumption", "supply_use", "logistics":
					result["supply_consumption"] += val
				"attrition_reduction", "attrition":
					result["attrition_reduction"] += val
				"interdiction_resistance", "interdiction_reduction", "logistics_security":
					result["interdiction_resistance"] += val
				"stability":
					# Negative stability increases supply consumption (worse logistics)
					if val < 0:
						result["supply_consumption"] += absf(val) * 0.005   # 0.5% extra consumption per stability point
						# Also slightly hurts attrition resistance
						result["attrition_reduction"] -= absf(val) * 0.003

	return result


# === Convenience Helpers ===

## Quick way for Influence-type effects to apply stability and/or prestige changes.
func apply_influence_effect(
	country_tag: String,
	stability_change: float = 0.0,
	prestige_change: float = 0.0,
	duration_months: int = 12,
	source: String = "influence",
	source_detail: String = "",
) -> String:
	var tag := country_tag.strip_edges().to_upper()
	var modifiers := {}
	if stability_change != 0.0:
		modifiers["stability"] = stability_change
	if prestige_change != 0.0:
		# Rate alias only. The Ascendancy score lives on GameData pillars.
		modifiers["prestige_gain"] = prestige_change

	if modifiers.is_empty():
		return ""

	var effect := {
		"source": source,
		"source_detail": source_detail.strip_edges(),
		"modifiers": modifiers,
		"duration_months": duration_months,
		"remaining_months": duration_months,
		"is_debuff": stability_change < 0.0 or prestige_change < 0.0,
	}

	apply_national_effect(tag, effect)
	return str(effect.get("effect_id", ""))
