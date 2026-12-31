# scripts/combat/CombatRules.gd
## One shared combat adjustment for the daily land tick, the AI attack
## comparison, and the battle preview. Off unless EOA_COMBAT_RULES=1.
## Callers pass powers and the situation. No save writes, no map writes, no RNG.
##
## Unit terrain factors already inside LandCombatPower.combat_power are not
## applied again. Hard ground (press x0.92) and the Rhine attack malus move
## onto the defender as the reciprocal, so the power ratio matches the old
## sides until the defense-bonus ceiling clamps. Fort is a defender slot
## that reads 0 in this slice.
class_name CombatRules
extends RefCounted

const RULES_PATH := "res://data/combat/combat_rules.json"
const ENV_KEY := "EOA_COMBAT_RULES"

static var _loaded: bool = false
static var _rules: Dictionary = {}


static func enabled() -> bool:
	return OS.get_environment(ENV_KEY).strip_edges() == "1"


## Test hook: drop the cached rules so the next read loads them again.
static func reset_cache_for_test() -> void:
	_loaded = false
	_rules = {}


static func rules() -> Dictionary:
	_ensure_loaded()
	return _rules.duplicate(true)


static func terrain_stretch(terrain_key: String) -> float:
	var table: Dictionary = _active_rules().get("terrain_stretch", {})
	return maxf(1.0, float(table.get(terrain_key, 1.0)))


static func evaluate(inputs: Dictionary) -> Dictionary:
	var cfg := _active_rules()
	var att := maxf(0.0, float(inputs.get("attacker_power", 0.0)))
	var def := maxf(0.0, float(inputs.get("defender_power", 0.0)))
	var mods: Array = []

	var day_index := int(inputs.get("day_index", 0))
	var planning := clampf(float(inputs.get("planning", 0.0)), 0.0, 1.0)
	if day_index <= 0:
		var plan_mult := 1.0 + float(cfg.get("planning_bonus_per_point", 0.25)) * planning
		att *= plan_mult
		_push_if_used(mods, "planning", "attacker", plan_mult, "Planning")

	var supply_att := float(inputs.get("supply_attacker", 1.0))
	att *= supply_att
	_push_if_used(mods, "supply_attacker", "attacker", supply_att, "Attacker supply")

	var stance := str(inputs.get("stance", "press")).strip_edges().to_lower()
	var pressing := stance != "hold"
	if pressing:
		var press_mult := float(cfg.get("stance_press_mult", 1.25))
		att *= press_mult
		_push_if_used(mods, "stance", "attacker", press_mult, "Press")
	else:
		var hold_mult := float(cfg.get("stance_hold_mult", 0.85))
		att *= hold_mult
		_push_if_used(mods, "stance", "attacker", hold_mult, "Hold")

	var ent := clampf(float(inputs.get("entrenchment", 0.0)), 0.0, 1.0)
	var ent_mult := 1.0 + float(cfg.get("entrenchment_bonus_per_point", 0.20)) * ent
	_push_if_used(mods, "entrenchment", "defender", ent_mult, "Entrenchment")

	var terr_key := _norm_terrain(str(inputs.get("terrain", "")))
	var terr_table: Dictionary = cfg.get("terrain_defense_bonus", {})
	var terr_mult := 1.0 + float(terr_table.get(terr_key, 0.0))
	_push_if_used(mods, "terrain", "defender", terr_mult, "Terrain")

	var ground_hard := bool(inputs.get("ground_hard", false))
	var hg_mult := 1.0
	if ground_hard and pressing:
		var press_pen := float(cfg.get("hard_ground_press_mult", 0.92))
		if press_pen > 0.01 and press_pen < 1.0:
			hg_mult = 1.0 / press_pen
	_push_if_used(mods, "hard_ground", "defender", hg_mult, "Hard ground")

	var malus := _rhine_malus(cfg, inputs)
	var rhine_mult := 1.0
	if malus > 0.0001:
		rhine_mult = 1.0 / (1.0 - malus)
	_push_if_used(mods, "rhine", "defender", rhine_mult, "Rhine crossing")

	var fort_level := maxf(0.0, float(inputs.get("fort_level", 0.0)))
	var fort_mult := 1.0 + float(cfg.get("fort_bonus", 0.0)) * fort_level
	mods.append(_modifier("fort", "defender", fort_mult, "Fort"))

	var favor := ent_mult * terr_mult * hg_mult * rhine_mult * fort_mult
	var ceiling := float(cfg.get("defense_bonus_ceiling", 0.60))
	var clamp_mult := 1.0
	if favor > 1.0 + ceiling + 0.0000001:
		clamp_mult = (1.0 + ceiling) / favor
		favor = 1.0 + ceiling
		mods.append(_modifier("defense_ceiling", "defender", clamp_mult, "Defense bonus ceiling"))

	var supply_def := float(inputs.get("supply_defender", 1.0))
	def *= favor * supply_def
	_push_if_used(mods, "supply_defender", "defender", supply_def, "Defender supply")

	return {
		"attacker_power": att,
		"defender_power": def,
		"modifiers": mods,
		"main_reason": _main_reason(mods),
		"defense_favor": favor,
		"ceiling": ceiling,
		"ceiling_applied": clamp_mult < 0.999999,
	}


static func _rhine_malus(cfg: Dictionary, inputs: Dictionary) -> float:
	var kind := str(inputs.get("rhine_kind", "")).strip_edges().to_lower()
	var malus := 0.0
	if kind == "unbridged":
		malus = float(cfg.get("rhine_unbridged_attack_malus", 0.30))
	elif kind == "bridged":
		malus = float(cfg.get("rhine_bridged_attack_malus", 0.10))
	elif float(inputs.get("rhine_malus", 0.0)) > 0.0:
		malus = float(inputs.get("rhine_malus", 0.0))
	return clampf(malus, 0.0, 0.95)


static func _norm_terrain(raw: String) -> String:
	return LandCombatPower._norm_terrain(raw)


static func _push_if_used(mods: Array, id: String, side: String, multiplier: float, label: String) -> void:
	if absf(multiplier - 1.0) <= 0.0001:
		return
	mods.append(_modifier(id, side, multiplier, label))


static func _modifier(id: String, side: String, multiplier: float, label: String) -> Dictionary:
	return {
		"id": id,
		"side": side,
		"multiplier": multiplier,
		"label": label,
	}


static func _main_reason(mods: Array) -> String:
	var best := ""
	var best_mag := 0.0
	for raw in mods:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var mag := absf(float(row.get("multiplier", 1.0)) - 1.0)
		if mag > best_mag + 0.0000001:
			best_mag = mag
			best = str(row.get("label", ""))
	if best.is_empty():
		return "Even fight"
	return best


static func _active_rules() -> Dictionary:
	_ensure_loaded()
	return _rules


static func _ensure_loaded() -> void:
	if _loaded:
		return
	_loaded = true
	_rules = _defaults()
	# COMBAT-RULES-MOD-1: read through the mod choke point. JsonDataLoader scans
	# user://mods on this call (or uses its no-mods fast path), so the cache below
	# is filled only after the mod scan. With no enabled mods it is the same parse
	# of the base file; a missing or invalid file still gives {} and keeps defaults.
	var parsed: Variant = JsonDataLoader.load_dict(RULES_PATH, false)
	if typeof(parsed) != TYPE_DICTIONARY:
		return
	var got: Dictionary = parsed
	for key in got.keys():
		_rules[key] = got[key]


static func _defaults() -> Dictionary:
	return {
		"slice": "COMBAT-RULES-1",
		"planning_bonus_per_point": 0.25,
		"entrenchment_bonus_per_point": 0.20,
		"stance_hold_mult": 0.85,
		"stance_press_mult": 1.25,
		"hard_ground_press_mult": 0.92,
		"hard_ground_extra_org": 0.03,
		"rhine_unbridged_attack_malus": 0.30,
		"rhine_bridged_attack_malus": 0.10,
		"defense_bonus_ceiling": 0.60,
		"fort_bonus": 0.0,
		"terrain_defense_bonus": {"mountain": 0.0},
		"terrain_stretch": {
			"plains": 1.0,
			"desert": 1.0,
			"hills": 1.15,
			"forest": 1.15,
			"jungle": 1.25,
			"marsh": 1.25,
			"urban": 1.45,
			"mountain": 1.50,
			"fort": 1.55,
		},
	}
