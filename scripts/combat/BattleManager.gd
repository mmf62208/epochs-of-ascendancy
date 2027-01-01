# scripts/combat/BattleManager.gd
## Main-loop province assault orchestration: formations → phased combat → capture → map refresh.
extends Node

signal battle_started(context: Dictionary)
signal battle_resolved(result: Dictionary)

## Harness-only. Live play stays false (campaign-loop mutant M11).
var include_player_in_ai_land_battles: bool = false

const DEFAULT_GARRISON_TEMPLATE := "german_infantry_division_1943_mixed"

## Multi-day land battle (mirrors unit_multi_day_battle_product).
const LAND_ORG_BREAK := 0.22
const LAND_MIN_BATTLE_DAYS := 2
const LAND_MAX_BATTLE_DAYS := 6
const LAND_EVEN_DRAIN := 0.20
const LAND_TEMPLATE_HINT := 100.0
const LAND_ARMOR_PLAINS_MULT := 1.5
const LAND_TERRAIN_DAYS_ADD := {
	"plains": 0,
	"desert": 0,
	"hills": 1,
	"forest": 1,
	"jungle": 1,
	"marsh": 1,
	"urban": 2,
	"mountain": 2,
	"fort": 2,
}
const LAND_TERRAIN_STRETCH := {
	"plains": 1.0,
	"desert": 1.0,
	"hills": 1.15,
	"forest": 1.15,
	"jungle": 1.25,
	"marsh": 1.25,
	"urban": 1.45,
	"mountain": 1.50,
	"fort": 1.55,
}

var _resolver: CombatResolver
## In-memory HOI-style land battles. Owner does not flip until execute_province_assault.
var _open_land_battles: Array = []
var _next_land_battle_seq: int = 1
var _last_land_aar: Dictionary = {}
## Set when a light capture posts a notice. Empty when the capture does not run.
var last_capture_notice: String = ""
## FIRST-FIGHT-1: last player empty-hex continue/refusal (UI reads only).
var last_player_siege_continue: Dictionary = {}
## Cover an empty own hex the day an enemy division stands next to it.
const COVER_WITHIN_DAYS := 1
## SIM-1104-A: empty-hex light capture pacing (contiguous pressure, one siege per tag).
## Ordinary empty hexes take 3 in-game days; capitals / high-value take 4 (in 3–5).
const LIGHT_CAPTURE_ORDINARY_DAYS := 3
const LIGHT_CAPTURE_CAPITAL_DAYS := 4
const LIGHT_CAPTURE_MIN_SUPPLY := 0.50
const LIGHT_CAPTURE_HIGH_VALUE_FACTORIES := 8
## SIM-1104-A: defending AI reserves/rushes a capital garrison when an enemy
## formation is within this many land hops of an uncovered capital.
const CAPITAL_THREAT_HOPS := 4
## Light captures apply from _process, not the message queue.
## Godot 4.7 flushes that queue and then still runs _process before it
## returns quit(), so the first _process only arms. The apply is the next one.
var _pending_light_captures: Array = []
var _capture_flush_armed: bool = false
## tag -> {to_id, from_id, fid, days, last_day, need}
var _empty_hex_siege: Dictionary = {}
## AI-WAR-1: pid -> until_day; pid -> blocked tags. Missing key = no cooldown.
var _retake_cooldown: Dictionary = {}
var _retake_blocked: Dictionary = {}
## tag -> {last_progress_day, commit_to_id, commit_from_id}
var _ai_stall: Dictionary = {}
var _attack_reject: Dictionary = {}
## AI-STALL-1 R2 measurement only. Written when EOA_AI_STALL_FIX=1. Not saved.
var _stall_fix_meas: Dictionary = {}
## AI-OFFENSE-1 day cache. Written only when EOA_AI_OFFENSE=1. Not saved.
var _offense_border_cache: Dictionary = {}
var _offense_cache_day: int = -1
## Attack groups and per-front timers. Saved only when EOA_AI_OFFENSE=1.
var _ai_offense: Dictionary = {}
const REJECT_LOG_ENV := "EOA_AI_REJECT_LOG"
const AI_MASSING_MARCHES := 3
const AI_MASSING_STACK := 3
const AI_RELAX_RATIO := 1.2
const AI_EVEN_RATIO := 1.0


func _ready() -> void:
	_resolver = CombatResolver.new()
	_resolver.name = "CombatResolver"
	add_child(_resolver)
	set_process(false)


func _process(_delta: float) -> void:
	if not _capture_flush_armed:
		_capture_flush_armed = not _pending_light_captures.is_empty()
		if not _capture_flush_armed:
			set_process(false)
		return
	_capture_flush_armed = false
	_flush_pending_light_captures()
	if _pending_light_captures.is_empty():
		set_process(false)


## Multi-phase combat estimate pilot (approach/engage/disengage) — pure via MapPolishFormatters.
func estimate_multi_phase_combat(
	attacker_power: float,
	defender_power: float,
	attacker_supply: float = 1.0,
	weather_mult: float = 1.0,
) -> Dictionary:
	if typeof(MapPolishFormatters) != TYPE_NIL:
		return MapPolishFormatters.estimate_multi_phase_combat(
			attacker_power, defender_power, attacker_supply, weather_mult
		)
	return {
		"phases": [],
		"overall_attacker_win_chance": 0.5,
		"summary": "multi-phase unavailable",
		"empty": true,
	}


## Phase ribbon UI labels for multi-phase estimate pilot.
func format_combat_phase_ribbon(
	attacker_power: float = 100.0,
	defender_power: float = 80.0,
) -> Dictionary:
	var est := estimate_multi_phase_combat(attacker_power, defender_power)
	if typeof(MapPolishFormatters) != TYPE_NIL:
		return MapPolishFormatters.format_phase_ribbon(est)
	return {"ribbon_plain": str(est.get("summary", "")), "empty": bool(est.get("empty", true))}



## Assault estimate card pilot (power + phase ribbon + recommendation).
func build_assault_estimate_card(
	attacker_power: float,
	defender_power: float,
	attacker_supply: float = 1.0,
	weather_mult: float = 1.0,
	province_name: String = "",
) -> Dictionary:
	var est := estimate_multi_phase_combat(attacker_power, defender_power, attacker_supply, weather_mult)
	var ribbon := format_combat_phase_ribbon(attacker_power, defender_power)
	var overall := float(est.get("overall_attacker_win_chance", 0.0))
	var rec := "Marginal — wait for supply/reinforce"
	if overall >= 0.65:
		rec = "Favorable — press assault"
	elif overall < 0.45:
		rec = "Unfavorable — avoid or soften first"
	var plain := ""
	if typeof(MapPolishFormatters) != TYPE_NIL:
		plain = MapPolishFormatters.format_assault_estimate_card_plain(
			attacker_power, defender_power, overall, str(ribbon.get("ribbon_plain", "")), rec, province_name
		)
	return {
		"overall": overall,
		"recommendation": rec,
		"ribbon": ribbon,
		"estimate": est,
		"plain": plain,
		"favorable": overall >= 0.65,
		"empty": bool(est.get("empty", false)),
	}


## Weather-aware assault estimate: pulls combat weather mult for defender province when available.
func build_weather_aware_assault_estimate_card(
	attacker_power: float,
	defender_power: float,
	defender_province_id: int = -1,
	attacker_supply: float = 1.0,
	province_name: String = "",
) -> Dictionary:
	var wmult := 1.0
	if defender_province_id >= 0 and typeof(WeatherManager) != TYPE_NIL and WeatherManager.has_method("get_combat_weather_multiplier"):
		wmult = float(WeatherManager.get_combat_weather_multiplier(defender_province_id))
	return build_assault_estimate_card(attacker_power, defender_power, attacker_supply, wmult, province_name)


## Weather-aware multi-phase combat ribbon (estimate × weather mult).
func build_weather_phase_ribbon(
	attacker_power: float,
	defender_power: float,
	defender_province_id: int = -1,
) -> Dictionary:
	var wmult := 1.0
	if defender_province_id >= 0 and typeof(WeatherManager) != TYPE_NIL and WeatherManager.has_method("get_combat_weather_multiplier"):
		wmult = float(WeatherManager.get_combat_weather_multiplier(defender_province_id))
	return MapPolishFormatters.format_weather_phase_ribbon(attacker_power, defender_power, wmult)


## Weather combat briefing package (card + ribbon + wx mult; beyond ribbon alone).
func build_weather_combat_briefing(
	attacker_power: float,
	defender_power: float,
	defender_province_id: int = -1,
	attacker_supply: float = 1.0,
	province_name: String = "",
) -> Dictionary:
	var wmult := 1.0
	if defender_province_id >= 0 and typeof(WeatherManager) != TYPE_NIL and WeatherManager.has_method("get_combat_weather_multiplier"):
		wmult = float(WeatherManager.get_combat_weather_multiplier(defender_province_id))
	return MapPolishFormatters.build_weather_combat_briefing(
		attacker_power, defender_power, wmult, attacker_supply, province_name
	)


## Assault follow-on loop: readiness → press/hold/soften.
func build_assault_follow_on_loop(
	target_specs: Array,
	attacker_power: float = 100.0,
	attacker_supply: float = 1.0,
	weather_province_id: int = -1,
) -> Dictionary:
	var vis := 1.0
	var precip := 0.0
	var ground := "dry"
	var wind := 0.2
	if weather_province_id >= 0 and typeof(WeatherManager) != TYPE_NIL:
		if WeatherManager.has_method("get_combat_weather_multiplier"):
			var cm := float(WeatherManager.get_combat_weather_multiplier(weather_province_id))
			precip = clampf(1.0 - cm, 0.0, 0.95)
			vis = clampf(cm + 0.15, 0.1, 1.0)
		if WeatherManager.has_method("get_supply_weather_multiplier"):
			var sm := float(WeatherManager.get_supply_weather_multiplier(weather_province_id))
			if sm < 0.75:
				ground = "mud"
	return MapPolishFormatters.assault_follow_on_loop(
		target_specs, attacker_power, attacker_supply, vis, precip, ground, wind
	)


## Reinforced assault: readiness × daylight × choke.
func build_reinforced_assault_loop(
	target_specs: Array,
	attacker_power: float = 100.0,
	attacker_supply: float = 1.0,
	weather_province_id: int = -1,
) -> Dictionary:
	var vis := 1.0
	var precip := 0.0
	var ground := "dry"
	var wind := 0.2
	var month := 1
	var is_choke := false
	if weather_province_id >= 0 and typeof(WeatherManager) != TYPE_NIL:
		if WeatherManager.has_method("get_combat_weather_multiplier"):
			var cm := float(WeatherManager.get_combat_weather_multiplier(weather_province_id))
			precip = clampf(1.0 - cm, 0.0, 0.95)
			vis = clampf(cm + 0.15, 0.1, 1.0)
	if typeof(TimeManager) != TYPE_NIL and "current_month" in TimeManager:
		month = int(TimeManager.current_month)
	if weather_province_id >= 0 and typeof(MapManager) != TYPE_NIL and MapManager.has_method("has_strategic_chokepoint"):
		is_choke = bool(MapManager.has_strategic_chokepoint(weather_province_id))
	return MapPolishFormatters.reinforced_assault_loop(
		target_specs, attacker_power, attacker_supply, vis, precip, ground, wind, month, is_choke, true
	)


## Assault readiness compose: multi-front + supply wx + morale wx (combat+supply+weather).
func build_assault_readiness_compose(
	target_specs: Array,
	attacker_power: float = 100.0,
	attacker_supply: float = 1.0,
	weather_province_id: int = -1,
) -> Dictionary:
	var vis := 1.0
	var precip := 0.0
	var ground := "dry"
	var wind := 0.2
	if weather_province_id >= 0 and typeof(WeatherManager) != TYPE_NIL:
		if WeatherManager.has_method("get_combat_weather_multiplier"):
			var cm := float(WeatherManager.get_combat_weather_multiplier(weather_province_id))
			precip = clampf(1.0 - cm, 0.0, 0.95)
			vis = clampf(cm + 0.15, 0.1, 1.0)
		if WeatherManager.has_method("get_supply_weather_multiplier"):
			var sm := float(WeatherManager.get_supply_weather_multiplier(weather_province_id))
			if sm < 0.75:
				ground = "mud"
	return MapPolishFormatters.assault_readiness_compose(
		target_specs, attacker_power, attacker_supply, vis, precip, ground, wind
	)


## Multi-front assault priority: rank candidate targets (power + weather).
func rank_multi_front_assault_targets(
	target_specs: Array,
	attacker_power: float = 100.0,
	attacker_supply: float = 1.0,
) -> Dictionary:
	var enriched: Array = []
	for t in target_specs:
		if typeof(t) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = t.duplicate()
		var pid := int(row.get("province_id", row.get("id", -1)))
		if pid >= 0 and typeof(WeatherManager) != TYPE_NIL and WeatherManager.has_method("get_combat_weather_multiplier"):
			row["weather_mult"] = float(WeatherManager.get_combat_weather_multiplier(pid))
		# Morale weather drag applied as soft attacker_supply hit
		if pid >= 0 and typeof(WeatherManager) != TYPE_NIL and WeatherManager.has_method("get_combat_morale_weather_mult"):
			var morale := float(WeatherManager.get_combat_morale_weather_mult(pid))
			row["attacker_supply_eff"] = attacker_supply * morale
		enriched.append(row)
	return MapPolishFormatters.rank_assault_targets(enriched, attacker_power, attacker_supply, 5)

func can_assault_province(
	attacker_tag: String,
	target_province_id: int,
	from_province_id: int = -1,
) -> Dictionary:
	var tag := attacker_tag.strip_edges().to_upper()
	if tag.is_empty():
		return {"ok": false, "reason": "No attacker country"}
	if typeof(MapManager) == TYPE_NIL:
		return {"ok": false, "reason": "MapManager unavailable"}

	var target: Province = MapManager.get_province(target_province_id)
	if target == null:
		return {"ok": false, "reason": "Target province not found"}

	var defender_tag := _province_defender_tag(target)
	if defender_tag.is_empty():
		return {"ok": false, "reason": "Target has no owner"}
	if defender_tag == tag:
		return {"ok": false, "reason": "Cannot attack your own province"}
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled():
		if not WarStateDomain.is_at_war(tag, defender_tag):
			return {"ok": false, "reason": "Not at war with %s" % WarStateDomain.tag_name(defender_tag)}
	if _retake_blocked_for(tag, target_province_id):
		_bump_attack_reject("retake_cooldown")
		return {"ok": false, "reason": "Retake cooldown"}

	var source := find_attack_source(tag, target_province_id, from_province_id)
	if not bool(source.get("ok", false)):
		return source

	source["target_province_id"] = target_province_id
	source["target_name"] = target.name
	source["defender_tag"] = defender_tag
	source["attacker_tag"] = tag
	var rx1_from := int(source.get("from_province_id", from_province_id))
	var rx1_malus := Rx1RhineCrossing.attack_malus(rx1_from, target_province_id)
	if rx1_malus > 0.0:
		source["attack_power"] = float(source.get("attack_power", 0.0)) * (1.0 - rx1_malus)
		source["rhine_attack_malus"] = rx1_malus
		source["rhine_crossing"] = "bridged" if Rx1RhineCrossing.is_bridged(rx1_from, target_province_id) else "unbridged"
		source["river_penalty_line"] = Rx1RhineCrossing.battle_penalty_line(rx1_from, target_province_id)
	# Carry air dominance from ProvinceInsight for battle context (used in result merge + logs + AAR)
	if typeof(ProvinceInsight) != TYPE_NIL and typeof(MapManager) != TYPE_NIL:
		var from_p: Province = MapManager.get_province(from_province_id) if from_province_id >= 0 else target
		if from_p:
			var bprev := ProvinceInsight.get_battle_preview(from_p, target)
			source["air_dominance_level"] = bprev.get("air_dominance_level", "none")
			source["air_power_ratio"] = bprev.get("air_power_ratio", 1.0)
			source["air_superiority_attacker"] = bprev.get("air_superiority", false)
	return source


func find_attack_source(
	attacker_tag: String,
	target_province_id: int,
	preferred_from_id: int = -1,
) -> Dictionary:
	var tag := attacker_tag.strip_edges().to_upper()
	if preferred_from_id >= 0:
		var preferred := _validate_attack_source(tag, preferred_from_id, target_province_id)
		if bool(preferred.get("ok", false)):
			return preferred

	if typeof(MapManager) == TYPE_NIL:
		return {"ok": false, "reason": "MapManager unavailable"}

	var best: Dictionary = {"ok": false, "reason": "No friendly division adjacent to target"}
	var best_power := -1.0
	for nid in MapManager.get_adjacent_provinces(target_province_id):
		var check := _validate_attack_source(tag, int(nid), target_province_id)
		if not bool(check.get("ok", false)):
			continue
		var power := float(check.get("attack_power", 0.0))
		if power > best_power:
			best_power = power
			best = check
	return best


func execute_province_assault(
	attacker_tag: String,
	target_province_id: int,
	from_province_id: int = -1,
	attacker_formation_id: String = "",
) -> Dictionary:
	var preview: Dictionary = can_assault_province(attacker_tag, target_province_id, from_province_id)
	if not bool(preview.get("ok", false)):
		return {"success": false, "reason": preview.get("reason", "Cannot assault")}

	var tag := str(preview.get("attacker_tag", attacker_tag)).strip_edges().to_upper()
	var from_pid := int(preview.get("from_province_id", from_province_id))
	var fid := attacker_formation_id.strip_edges()
	if fid.is_empty():
		fid = str(preview.get("formation_id", ""))
	if fid.is_empty():
		return {"success": false, "reason": "No attacker formation"}

	var target: Province = MapManager.get_province(target_province_id)
	if target == null:
		return {"success": false, "reason": "Target province missing"}

	var attacker := _build_attacker_formation(fid, tag, from_pid)
	var defender := _build_defender_formation(target, str(preview.get("defender_tag", "")))

	# Deeper combat integration for playtest (loyalty/foreign + settlement from relocation/policies).
	# Settlement in target province gives defender bonus (org/readiness/attrition resistance — "our people defend their land").
	# Mixed armies: loyalty_factor scales attacker power; also passed to resolver for org/readiness.
	# Province settlement_level (from demographic engineering) now explicitly factors here and in Resolver.
	var loyalty_factor := 1.0
	if typeof(GameData) != TYPE_NIL and GameData.has_method("get_military_loyalty_multiplier"):
		loyalty_factor = GameData.get_military_loyalty_multiplier(tag)
	if "attack_power" in preview:
		preview["attack_power"] = float(preview.get("attack_power", 0)) * loyalty_factor

	# Settlement defender bonus – refined for world-class balance (inspired by HOI4 terrain/fort defensive favors ~15-50% situational total, Vic3 gradual state dev giving 5-15% throughput/defense, EU4/CK3 holding bonuses stacking to ~20-40% optimized but counterable).
	# Flavorful "Homeland Resolve / Repopulation Resilience": Our settled/repopulated lands give defender edge (motivation, local knowledge, supply from our people).
	# Smart level: ~2.5% per settlement_level (user feedback: 5%+ felt powerful). Max ~25% uplift at high investment. Conditional: +extra if high public cohesion or primary culture match (flavorful cultural fit); reduced if foreign troops or low cohesion (integration friction).
	# Fun & flavorful: Player investment in relocation/pro-natal pays off in "our land is worth more to defend", but not invincible – agents, tech, or poor cohesion can negate. Opposites: Cheap foreign settlement gives less bonus.
	var settlement_def_bonus: float = 1.0
	if target and target.settlement_level > 0.05:
		var base_bonus: float = target.settlement_level * 0.025  # 2.5% per level – balanced, not OP
		var coh: int = 50
		if typeof(GameData) != TYPE_NIL:
			coh = GameData.get_pillar(tag, "cohesion")  # proxy for public will
		var culture_match: float = 1.0
		# Simple flavor: if primary culture matches settlement vibe (high settled_areas for "our people")
		if typeof(GameData) != TYPE_NIL:
			var ps: Dictionary = {}
			if GameData.has_method("peek_peace_state"):
				ps = GameData.peek_peace_state()
			elif GameData.has_method("get_peace_state"):
				ps = GameData.get_peace_state()
			if ps.has("settled_areas") and ps["settled_areas"].size() > 0:
				culture_match = 1.1  # slight extra for cultural cohesion
		var conditional: float = 1.0 + (max(0, coh - 50) * 0.001) * culture_match  # cohesion/culture amplifier
		settlement_def_bonus = clampf(1.0 + (base_bonus * conditional), 1.0, 1.25)  # max 25% flavorful uplift
		if "defense_power" in preview:
			preview["defense_power"] = float(preview.get("defense_power", 0)) * settlement_def_bonus

	# River natural border defense (from real layers inference / demo sample apply river_aware children for 82 etc.)
	# High value: map data (rivers as borders) drives combat (defensive positions, crossing penalty for attacker).
	# Stacks with settlement/terrain/snow. Demo apply makes it live for testing without full 471 swap.
	var river_def_bonus: float = 1.0
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("has_river_border") and MapManager.has_river_border(target_province_id):
		if not Rx1RhineCrossing.is_crossing_province(target_province_id):
			river_def_bonus = 1.05  # 5% defender edge for river lines (historical e.g. Rhine defenses)
			if "defense_power" in preview:
				preview["defense_power"] = float(preview.get("defense_power", 0)) * river_def_bonus

	var context := {
		"attacker_tag": tag,
		"defender_tag": preview.get("defender_tag", ""),
		"target_province_id": target_province_id,
		"from_province_id": from_pid,
		"attacker_formation_id": fid,
		"defender_formation_id": defender.formation_id,
		"loyalty_factor": loyalty_factor,
		"settlement_def_bonus": settlement_def_bonus,
		"target_settlement_level": target.settlement_level if target else 0.0,
		"river_def_bonus": river_def_bonus,
		"rhine_attack_malus": float(preview.get("rhine_attack_malus", 0.0)),
		"river_penalty_line": str(preview.get("river_penalty_line", "")),
	}
	battle_started.emit(context)

	var result: Dictionary = _resolver.resolve_combat(
		attacker,
		defender,
		target,
		fid,
		defender.formation_id,
	)
	result.merge(context)
	if str(context.get("river_penalty_line", "")) != "":
		print("[BATTLEMANAGER RHINE] %s" % str(context.get("river_penalty_line", "")))
	result["aftermath"] = _resolver.resolve_battle_aftermath(
		fid,
		defender.formation_id,
		result,
		1.0,
		from_pid,
		target_province_id,
	)

	# Balance + AAR data: numeric casualties estimates (margin based) + power details for modifiers/leader display
	var att_sc := float(result.get("attacker_score", 100.0))
	var def_sc := float(result.get("defender_score", 100.0))
	var margin_c := absf(att_sc - def_sc) / maxf(maxf(att_sc, def_sc), 1.0)
	var base_cas := int(25 + margin_c * 140 + randf() * 25)
	result["attacker_casualties"] = int(base_cas * (0.6 + randf()*0.5)) if str(result.get("winner","")) == "defender" else int(base_cas * (0.35 + randf()*0.25))
	result["defender_casualties"] = int(base_cas * (0.65 + randf()*0.5)) if str(result.get("winner","")) == "attacker" else int(base_cas * (0.3 + randf()*0.25))
	# Attach fresh power details (leader/space/nat/terrain bonuses) for full AAR modifiers list
	if _resolver != null:
		var t_terr := target.terrain if target != null and not target.terrain.is_empty() else "plains"
		var t_id := target.id if target != null else -1
		var t_dev := target.development_level if target != null else 0
		var t_inf := target.infrastructure if target != null else 0
		var def_fid_detail := str(result.get("defender_formation_id", ""))
		var att_fid_detail := str(attacker.formation_id if attacker else fid)
		# Pass unit_id so equipment-aware combat stats (has_shortages) match estimate/assault path.
		result["attacker_power_detail"] = _resolver.get_effective_combat_power(
			att_fid_detail, att_fid_detail, att_fid_detail, t_terr, t_id, t_dev, t_inf
		)
		result["defender_power_detail"] = _resolver.get_effective_combat_power(
			def_fid_detail, def_fid_detail, def_fid_detail, t_terr, t_id, t_dev, t_inf
		)

	apply_combat_outcome(result, fid, from_pid)
	battle_resolved.emit(result)

	# Unit combat log BEFORE AAR (so logs populated when panel pulls from Formation); space note
	# Space ground integration note for AAR/tips
	if result.get("space_strike_bonus", 0.0) > 0.05:
		print("[BATTLEMANAGER SPACE] Orbital strike active in assault: guided munitions edge applied (costly to maintain, not instant win)")
	# Unit combat log: record for involved units (like leaders). Only most important factors.
	_log_unit_combat(fid, from_pid, target_province_id, result, "attacker")
	if result.has("defender_formation_id"):
		_log_unit_combat(str(result.get("defender_formation_id", "")), target_province_id, from_pid, result, "defender")

	# Snapshot logs into result for AAR (even if deferred timing)
	var logs_snap := {}
	if typeof(LeaderManager) != TYPE_NIL:
		var fa := LeaderManager.get_formation(fid) if not fid.is_empty() else null
		if fa != null and "combat_log" in fa:
			logs_snap["attacker"] = fa.combat_log.duplicate()
		var fdid := str(result.get("defender_formation_id", ""))
		var fd := LeaderManager.get_formation(fdid) if not fdid.is_empty() else null
		if fd != null and "combat_log" in fd:
			logs_snap["defender"] = fd.combat_log.duplicate()
	result["combat_logs"] = logs_snap

	# Auto AAR for player if involved (accessible panel) - now after logs
	if str(result.get("attacker_tag","")) == "player" or str(result.get("defender_tag","")) == "player":
		var debug_aar: Node = get_tree().get_first_node_in_group("debug_overlay") if get_tree() else null
		if debug_aar != null and debug_aar.has_method("show_battle_aar"):
			debug_aar.call_deferred("show_battle_aar", result)

	return {"success": true, "result": result}


## Open a multi-day land battle, or resolve instantly when the hex is empty.
## execute_province_assault stays resolution-only (capture / station / displace).
func start_land_battle(
	attacker_tag,
	target_province_id,
	from_province_id = -1,
	attacker_formation_id = "",
) -> Dictionary:
	var preview: Dictionary = can_assault_province(
		str(attacker_tag), int(target_province_id), int(from_province_id)
	)
	if not bool(preview.get("ok", false)):
		return {"success": false, "reason": preview.get("reason", "Cannot assault")}

	var tag := str(preview.get("attacker_tag", attacker_tag)).strip_edges().to_upper()
	var to_id := int(target_province_id)
	var from_pid := int(preview.get("from_province_id", from_province_id))
	var fid := str(attacker_formation_id).strip_edges()
	if fid.is_empty():
		fid = str(preview.get("formation_id", ""))
	if fid.is_empty():
		return {"success": false, "reason": "No attacker formation"}

	var existing: Dictionary = get_land_battle_at(to_id)
	if not existing.is_empty():
		if str(existing.get("att_tag", "")) == tag and str(existing.get("att_fid", "")) == fid:
			return {"success": true, "instant": false, "opened": true, "battle": existing}
		return {"success": false, "reason": "Battle already in progress", "instant": false, "opened": false}

	var def_tag := str(preview.get("defender_tag", "")).strip_edges().to_upper()
	var def_divs: Array[Dictionary] = get_divisions_at_province(to_id, def_tag)
	if def_divs.is_empty():
		if _interactive_light_sim():
			# empty-hex capture still ends in _apply_attacker_win_capture_light
			# Read the prior row only so the toast can tell day 1 from a same-day
			# re-click. Do not store a new key on _empty_hex_siege.
			var prior_v: Variant = _empty_hex_siege.get(tag, {})
			var prior: Dictionary = prior_v if prior_v is Dictionary else {}
			var already_today := (
				int(prior.get("to_id", -1)) == to_id
				and str(prior.get("fid", "")) == fid
				and int(prior.get("last_day", -9999)) == _game_day_index()
			)
			var siege: Dictionary = _tick_empty_hex_capture(tag, to_id, from_pid, fid)
			if bool(siege.get("captured", false)):
				return {
					"success": true,
					"instant": true,
					"opened": false,
					"light_capture": true,
					"siege": siege,
				}
			if bool(siege.get("ok", false)):
				var siege_name := "this hex"
				if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
					var siege_prov: Province = MapManager.get_province(to_id)
					if siege_prov != null:
						var named := str(siege_prov.name).strip_edges()
						if not named.is_empty():
							siege_name = named
				var siege_msg := empty_hex_siege_open_message(siege, siege_name, already_today)
				return {
					"success": true,
					"instant": false,
					"opened": false,
					"light_capture": false,
					"siege": siege,
					"reason": siege_msg,
					"message": siege_msg,
				}
			return {
				"success": false,
				"reason": str(siege.get("reason", "empty hex capture blocked")),
				"instant": false,
				"opened": false,
				"siege": siege,
			}
		var instant: Dictionary = execute_province_assault(tag, to_id, from_pid, fid)
		instant["instant"] = true
		instant["opened"] = false
		return instant

	var target: Province = MapManager.get_province(to_id) if typeof(MapManager) != TYPE_NIL else null
	var terrain := "plains"
	if target != null and not str(target.terrain).is_empty():
		terrain = str(target.terrain)

	var att_form: Formation = _formation_from_id(fid, tag)
	var def_pick := _pick_strongest_division(def_divs, target, def_tag)
	var def_fid := str(def_pick.get("formation_id", "")).strip_edges()
	if def_fid.is_empty():
		if _interactive_light_sim():
			_apply_attacker_win_capture_light(tag, to_id, from_pid, fid)
			return {"success": true, "instant": true, "opened": false, "light_capture": true}
		var instant_empty: Dictionary = execute_province_assault(tag, to_id, from_pid, fid)
		instant_empty["instant"] = true
		instant_empty["opened"] = false
		return instant_empty
	var def_form: Formation = _formation_from_id(def_fid, def_tag)

	var att_power := land_combat_power(att_form, terrain, "attack", def_form)
	var def_power := land_combat_power(def_form, terrain, "defend", att_form)
	var att_org := _formation_stat(att_form, "organization", 1.0)
	var def_org := _formation_stat(def_form, "organization", 1.0)
	var est_days := _estimate_land_battle_days(att_power, def_power, terrain, false)
	var day0 := 0
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_total_days_elapsed"):
		day0 = int(TimeManager.get_total_days_elapsed())

	var battle := {
		"id": "lb_%d" % _next_land_battle_seq,
		"from_id": from_pid,
		"to_id": to_id,
		"att_tag": tag,
		"def_tag": def_tag,
		"att_fid": fid,
		"def_fid": def_fid,
		"att_fids": [fid],
		"def_fids": [def_fid],
		"att_n": 1,
		"def_n": 1,
		"att_org": att_org,
		"def_org": def_org,
		"att_power": att_power,
		"def_power": def_power,
		"combat_width": _battle_combat_width(target, terrain),
		"att_used_width": 0.0,
		"terrain": terrain,
		"day_started": day0,
		"days_elapsed": 0,
		"est_days": est_days,
		"lean": _land_battle_lean(att_power, def_power),
		"withdraw_pending": false,
		"att_stance": "press",
		"ground_hard": _target_is_ground_hard(target, to_id),
		"next_hook": "",
	}
	var stacked: Array = [fid]
	for extra in get_divisions_at_province(from_pid, tag):
		var extra_fid := str(extra.get("formation_id", "")).strip_edges()
		if extra_fid.is_empty() or stacked.has(extra_fid):
			continue
		stacked.append(extra_fid)
	battle["att_fids"] = stacked
	_rebuild_land_battle_powers(battle)
	_next_land_battle_seq += 1
	_open_land_battles.append(battle)
	for stacked_fid in stacked:
		_set_formation_in_combat(str(stacked_fid), true)
	_set_formation_in_combat(def_fid, true)
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("ensure_demo_combat_stock"):
		ProductionManager.ensure_demo_combat_stock(fid, tag)
		ProductionManager.ensure_demo_combat_stock(def_fid, def_tag)
	if typeof(WarStateDomain) != TYPE_NIL:
		WarStateDomain.note_battle_progress(tag, def_tag)
	note_front_progress_tags([tag, def_tag])
	return {"success": true, "instant": false, "opened": true, "battle": battle.duplicate()}


## Fill empty own land that touches an enemy division. N = COVER_WITHIN_DAYS (same day).
## No-op unless a 1936 garrison exists, so scripted soaks do not scan the map.
func try_ai_cover_threatened_borders() -> Dictionary:
	var result := {
		"ok": true,
		"within_days": COVER_WITHIN_DAYS,
		"moved": 0,
		"raised": 0,
		"reason": "",
	}
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
		result["reason"] = "no_leaders"
		return result
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		result["reason"] = "no_war_loop"
		return result
	var tags: Array[String] = ["GER", "FRA", "ENG", "SOV", "ITA", "JAP", "USA", "POL", "CZE"]
	var active: Array[String] = []
	for raw_tag in tags:
		var tag := str(raw_tag)
		var has_garrison := false
		for f in LeaderManager.get_formations_for_country(tag):
			if f != null and bool(f.get_meta("garrison_1936", false)):
				has_garrison = true
				break
		if not has_garrison:
			continue
		if WarStateDomain.enemies_of(tag).is_empty():
			continue
		active.append(tag)
	if active.is_empty():
		result["reason"] = "no_garrisons"
		return result
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_adjacent_provinces"):
		result["reason"] = "no_map"
		return result
	for tag2 in active:
		var enemies: Array = WarStateDomain.enemies_of(tag2)
		var enemy_pids: Array[int] = []
		for enemy_v in enemies:
			var enemy := str(enemy_v).strip_edges().to_upper()
			for ef in LeaderManager.get_formations_for_country(enemy):
				if ef == null:
					continue
				var eft := str(ef.formation_type) if "formation_type" in ef else ""
				if eft != Formation.TYPE_DIVISION and eft != Formation.TYPE_GARRISON:
					continue
				var esid := int(ef.stationed_province_id) if "stationed_province_id" in ef else -1
				if esid > 0:
					enemy_pids.append(esid)
		if enemy_pids.is_empty():
			continue
		var friendly: Dictionary = {}
		var pool: Array = []
		var capitals: Dictionary = {}
		if LeaderManager.has_method("garrison_1936_capital_pids"):
			for cap_v in LeaderManager.garrison_1936_capital_pids(tag2):
				capitals[int(cap_v)] = true
		for f2 in LeaderManager.get_formations_for_country(tag2):
			if f2 == null:
				continue
			var ft2 := str(f2.formation_type) if "formation_type" in f2 else ""
			if ft2 != Formation.TYPE_DIVISION and ft2 != Formation.TYPE_GARRISON:
				continue
			var sid := int(f2.stationed_province_id) if "stationed_province_id" in f2 else -1
			if sid > 0:
				friendly[sid] = true
			if not bool(f2.get_meta("garrison_1936", false)):
				continue
			if "is_in_combat" in f2 and bool(f2.is_in_combat):
				continue
			var sfid := str(f2.formation_id) if "formation_id" in f2 else ""
			if sfid.is_empty():
				continue
			if typeof(FormationMovement) != TYPE_NIL and FormationMovement.has_march(sfid):
				continue
			if sid <= 0 or bool(capitals.get(sid, false)):
				continue
			pool.append(f2)
		var threatened: Array[int] = []
		var seen_th: Dictionary = {}
		for epid in enemy_pids:
			for nid_v in MapManager.get_adjacent_provinces(epid, true):
				var nid := int(nid_v)
				if nid <= 0 or nid >= 950000 or seen_th.has(nid) or friendly.has(nid):
					continue
				var np = MapManager.get_province(nid) if MapManager.has_method("get_province") else null
				if np == null or bool(np.is_sea):
					continue
				if str(np.owner_tag).strip_edges().to_upper() != tag2:
					continue
				seen_th[nid] = true
				threatened.append(nid)
		if threatened.is_empty():
			continue
		threatened.sort()
		pool.sort_custom(func(a, b):
			var sa := int(a.stationed_province_id)
			var sb := int(b.stationed_province_id)
			if sa == sb:
				return str(a.formation_id) < str(b.formation_id)
			return sa < sb
		)
		for hole in threatened:
			if not pool.is_empty():
				if _offense_enabled() and _offense_cover_hole(pool, int(hole), tag2, friendly, result):
					continue
				var spare = pool.pop_front()
				var from_pid := int(spare.stationed_province_id)
				spare.stationed_province_id = hole
				friendly[hole] = true
				_note_garrison_station(str(spare.formation_id), tag2, hole)
				result["moved"] = int(result["moved"]) + 1
				print("GARRISON_COVER move %s %d -> %d" % [str(spare.formation_id), from_pid, hole])
				continue
			if _raise_garrison_at(tag2, hole):
				friendly[hole] = true
				result["raised"] = int(result["raised"]) + 1
	return result


func _note_garrison_station(fid: String, tag: String, pid: int) -> void:
	if typeof(SupplyManager) == TYPE_NIL or not ("division_deployments" in SupplyManager):
		return
	var deps: Variant = SupplyManager.division_deployments
	if deps is Dictionary and (deps as Dictionary).has(fid):
		(deps as Dictionary)[fid] = {
			"province_id": pid,
			"country_tag": tag,
			"order_type": "move_to_province",
		}


func _raise_garrison_at(tag: String, pid: int) -> bool:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("field_designed_unit"):
		return false
	var fid := "garr1936_%s_%d" % [tag, pid]
	var n := 2
	while LeaderManager.formations.has(fid):
		fid = "garr1936_%s_%d_%d" % [tag, pid, n]
		n += 1
		if n > 8:
			return false
	var fielded: Dictionary = {}
	if LeaderManager.has_method("field_1936_garrison"):
		fielded = LeaderManager.field_1936_garrison(tag, pid, fid, -1)
	else:
		fielded = LeaderManager.field_designed_unit(tag, "infantry_1936", pid, "land", {
			"formation_id": fid,
			"skip_leader": true,
			"quiet": true,
			"garrison_1936": true,
			"force_new": true,
		})
	if bool(fielded.get("ok", false)):
		print("GARRISON_COVER raise %s @ %d" % [fid, pid])
		return true
	return false


func _raise_capital_garrison_at(tag: String, pid: int) -> bool:
	## Static capital garrison. Must not set garrison_1936 — that flag
	## turns on full-border hole fill in try_ai_cover_threatened_borders.
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("field_designed_unit"):
		return false
	var fid := "capdef_%s_%d" % [tag, pid]
	var n := 2
	while LeaderManager.formations.has(fid):
		fid = "capdef_%s_%d_%d" % [tag, pid, n]
		n += 1
		if n > 8:
			return false
	var fielded: Dictionary = LeaderManager.field_designed_unit(tag, "infantry_1936", pid, "land", {
		"formation_id": fid,
		"skip_leader": true,
		"quiet": true,
		"force_new": true,
	})
	if bool(fielded.get("ok", false)):
		print("CAPITAL_COVER raise %s @ %d" % [fid, pid])
		return true
	return false


## SIM-1104-A: when an enemy formation is within CAPITAL_THREAT_HOPS of an
## uncovered capital, reserve/rush a garrison there. Tag-generic via
## CapitulationDomain.resolve_capital. Hang-safe: hop-capped BFS only.
func try_ai_cover_capital_approaches() -> Dictionary:
	var result := {"ok": true, "raised": 0, "moved": 0, "checked": 0, "reason": ""}
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
		result["reason"] = "no_leaders"
		return result
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		result["reason"] = "no_war_loop"
		return result
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_adjacent_provinces"):
		result["reason"] = "no_map"
		return result
	var tags: Array[String] = ["GER", "FRA", "ENG", "SOV", "ITA", "JAP", "USA", "POL", "CZE"]
	for raw_tag in tags:
		var tag := str(raw_tag).strip_edges().to_upper()
		if WarStateDomain.enemies_of(tag).is_empty():
			continue
		var cap_pid := _capital_pid_resolved(tag)
		if cap_pid <= 0:
			continue
		result["checked"] = int(result["checked"]) + 1
		if not _enemy_formation_within_hops(cap_pid, tag, CAPITAL_THREAT_HOPS):
			continue
		if not _land_formations_stationed_at(cap_pid, tag).is_empty():
			continue
		var moved := _rush_spare_to_capital(tag, cap_pid)
		if moved:
			result["moved"] = int(result["moved"]) + 1
			print("CAPITAL_COVER move %s -> %d" % [tag, cap_pid])
			continue
		if _raise_capital_garrison_at(tag, cap_pid):
			result["raised"] = int(result["raised"]) + 1
			print("CAPITAL_COVER raise %s @ %d" % [tag, cap_pid])
	return result


func _rush_spare_to_capital(tag: String, cap_pid: int) -> bool:
	if typeof(LeaderManager) == TYPE_NIL:
		return false
	var spare = null
	for f in LeaderManager.get_formations_for_country(tag):
		if f == null:
			continue
		var ft := str(f.formation_type) if "formation_type" in f else ""
		if ft != Formation.TYPE_DIVISION and ft != Formation.TYPE_GARRISON:
			continue
		if "is_in_combat" in f and bool(f.is_in_combat):
			continue
		var sfid := str(f.formation_id) if "formation_id" in f else ""
		if sfid.is_empty():
			continue
		if typeof(FormationMovement) != TYPE_NIL and FormationMovement.has_march(sfid):
			continue
		var sid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		if sid <= 0 or sid == cap_pid:
			continue
		if _station_touches_enemy(sid, tag):
			continue
		spare = f
		break
	if spare == null:
		return false
	var from_pid := int(spare.stationed_province_id)
	spare.stationed_province_id = cap_pid
	_note_garrison_station(str(spare.formation_id), tag, cap_pid)
	print("CAPITAL_COVER rush %s %d -> %d" % [str(spare.formation_id), from_pid, cap_pid])
	return true


func _station_touches_enemy(pid: int, tag: String) -> bool:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_adjacent_provinces"):
		return false
	var enemies: Dictionary = {}
	if typeof(WarStateDomain) != TYPE_NIL:
		for e in WarStateDomain.enemies_of(tag):
			enemies[str(e).strip_edges().to_upper()] = true
	if enemies.is_empty():
		return false
	for nid_v in MapManager.get_adjacent_provinces(pid, true):
		var np = MapManager.get_province(int(nid_v)) if MapManager.has_method("get_province") else null
		if np == null or bool(np.is_sea):
			continue
		if enemies.has(_province_controller_tag(np)):
			return true
	return false


func _enemy_formation_within_hops(origin_pid: int, friendly_tag: String, hops: int) -> bool:
	if origin_pid <= 0 or hops <= 0 or typeof(MapManager) == TYPE_NIL:
		return false
	var enemies: Dictionary = {}
	if typeof(WarStateDomain) != TYPE_NIL:
		for e in WarStateDomain.enemies_of(friendly_tag):
			enemies[str(e).strip_edges().to_upper()] = true
	if enemies.is_empty():
		return false
	var enemy_at: Dictionary = {}
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formations_for_country"):
		for etag in enemies.keys():
			for ef in LeaderManager.get_formations_for_country(str(etag)):
				if ef == null:
					continue
				var eft := str(ef.formation_type) if "formation_type" in ef else ""
				if eft != Formation.TYPE_DIVISION and eft != Formation.TYPE_GARRISON:
					continue
				var esid := int(ef.stationed_province_id) if "stationed_province_id" in ef else -1
				if esid > 0:
					enemy_at[esid] = true
	if enemy_at.is_empty():
		return false
	if enemy_at.has(origin_pid):
		return true
	var seen: Dictionary = {origin_pid: true}
	var frontier: Array[int] = [origin_pid]
	for _h in range(hops):
		var nxt: Array[int] = []
		for pid in frontier:
			if not MapManager.has_method("get_adjacent_provinces"):
				break
			for nid_v in MapManager.get_adjacent_provinces(int(pid), true):
				var nid := int(nid_v)
				if nid <= 0 or nid >= 950000 or seen.has(nid):
					continue
				var np = MapManager.get_province(nid) if MapManager.has_method("get_province") else null
				if np == null or bool(np.is_sea):
					continue
				seen[nid] = true
				if enemy_at.has(nid):
					return true
				nxt.append(nid)
		frontier = nxt
		if frontier.is_empty():
			break
	return false


func campaign_province_display_name(pid: int, fallback: String = "") -> String:
	if pid == 711086:
		return "Elbing"
	if pid == 711091:
		return "Stolp"
	var name := fallback.strip_edges()
	if not name.is_empty():
		return name
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		var p = MapManager.get_province(pid)
		if p != null:
			return str(p.name)
	return str(pid)


## Interactive F5: at most one AI start_land_battle per day + 1 spare march + 1 follow-on.
## Never execute_province_assault from this initiator (resolve-only stays on battle end).
func try_ai_start_land_battles(day_index: int = 0) -> Dictionary:
	if OS.get_environment("EOA_AI_LAND_BATTLES").strip_edges() == "0":
		return {"ok": true, "skipped": true, "reason": "killswitch", "started_n": 0}
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.ai_stopped():
		return {"ok": true, "skipped": true, "reason": "campaign_end", "started_n": 0}
	try_ai_cover_threatened_borders()
	try_ai_cover_capital_approaches()
	if typeof(LandBattleAi) == TYPE_NIL:
		return {"ok": false, "reason": "no planner", "started_n": 0}
	if typeof(MapManager) == TYPE_NIL:
		return {"ok": false, "reason": "no map", "started_n": 0}

	var player_tag := "GER"
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		var pt := str(LeaderManager.call("get_player_country_tag")).strip_edges().to_upper()
		if not pt.is_empty():
			player_tag = pt
	elif typeof(SessionPlayers) != TYPE_NIL:
		for slot in SessionPlayers.slots:
			if slot is Dictionary and str((slot as Dictionary).get("control", "")).to_lower() == "human":
				var ht := str((slot as Dictionary).get("tag", "")).strip_edges().to_upper()
				if not ht.is_empty():
					player_tag = ht
				break

	var majors: Array = ["GER", "FRA", "SOV", "JAP", "ITA", "ENG", "POL", "USA"]
	var candidates: Array = []
	for raw_tag in majors:
		var tag := str(raw_tag).to_upper()
		if tag.is_empty() or (tag == player_tag and not include_player_in_ai_land_battles):
			continue
		candidates.append(tag)
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled():
		var fighting: Array = []
		for c in candidates:
			if not WarStateDomain.enemies_of(str(c)).is_empty():
				fighting.append(c)
		candidates = fighting
	candidates.sort_custom(func(a, b):
		return LandBattleAi.personality_aggression(str(a)) > LandBattleAi.personality_aggression(str(b))
	)
	if candidates.size() > 1:
		var rot := int(day_index) % candidates.size()
		candidates = candidates.slice(rot) + candidates.slice(0, rot)
	var scan_n := mini(int(LandBattleAi.SCAN_TAGS_PER_DAY), candidates.size())
	if _offense_enabled() and typeof(LandBattleAi) != TYPE_NIL:
		var chi_at_war := true
		if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled():
			chi_at_war = not WarStateDomain.enemies_of("CHI").is_empty()
		var scan_player := player_tag
		if _offense_is_human("CHI"):
			scan_player = "CHI"
		candidates = LandBattleAi.offense_daily_scan_tags(candidates, scan_n, scan_player, chi_at_war)
		scan_n = candidates.size()

	var open_hexes: Array = []
	var open_per_tag: Dictionary = {}
	var combat_fids: Array = []
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var b: Dictionary = raw
		open_hexes.append(int(b.get("to_id", -1)))
		open_hexes.append(int(b.get("from_id", -1)))
		var at := str(b.get("att_tag", "")).to_upper()
		if not at.is_empty():
			open_per_tag[at] = int(open_per_tag.get(at, 0)) + 1
		for fid_v in _fid_list(b, "att_fids", "att_fid"):
			combat_fids.append(str(fid_v))
		for fid_v2 in _fid_list(b, "def_fids", "def_fid"):
			combat_fids.append(str(fid_v2))

	# One env read per day. Prints only. Does not create stall rows or consume RNG.
	var diag_on: bool = OS.get_environment(REJECT_LOG_ENV).strip_edges() == "1"
	if diag_on:
		_ai_diag_open_flags(combat_fids)
	var marching_fids: Array = []
	if typeof(FormationMovement) != TYPE_NIL:
		for raw_m in FormationMovement.list_marches():
			if typeof(raw_m) != TYPE_DICTIONARY:
				continue
			var mid := str((raw_m as Dictionary).get("formation_id", "")).strip_edges()
			if not mid.is_empty():
				marching_fids.append(mid)
				if diag_on:
					_ai_diag_march_line(raw_m as Dictionary, "in_flight", -1)

	var opportunities: Array = []
	var under_ratio_opps: Array = []
	var march_opps: Array = []
	# AI-STALL-1: remaining multi-hop spares per tag. Read only when the switch is on.
	var hop_left: Dictionary = {}
	for i in range(scan_n):
		var tag2 := str(candidates[i])
		if _offense_enabled() and _offense_is_human(tag2):
			continue
		if not MapManager.has_method("collect_live_border_assault_targets"):
			break
		var targets: Array = _ai_border_targets(tag2)
		if _offense_enabled():
			targets = _offense_border_targets(tag2)
		for raw_t in targets:
			if typeof(raw_t) != TYPE_DICTIONARY:
				continue
			var t: Dictionary = raw_t
			var to_id := int(t.get("province_id", -1))
			var from_id := int(t.get("from_province_id", -1))
			if to_id <= 0 or from_id <= 0:
				continue
			if _retake_blocked_for(tag2, to_id):
				_bump_attack_reject("retake_cooldown")
				if diag_on:
					_ai_diag_candidate(true, {
						"tag": tag2, "to": to_id, "from_orig": from_id, "from_actual": from_id,
						"reason": "retake_cooldown",
					})
				continue
			if not get_land_battle_at(to_id).is_empty() or not get_land_battle_at(from_id).is_empty():
				_bump_attack_reject("already_open")
				if diag_on:
					_ai_diag_candidate(true, {
						"tag": tag2, "to": to_id, "from_orig": from_id, "from_actual": from_id,
						"reason": "already_open",
					})
				continue
			var preview: Dictionary = can_assault_province(tag2, to_id, from_id)
			var fid := str(preview.get("formation_id", "")).strip_edges()
			if bool(preview.get("ok", false)) and not fid.is_empty():
				var src_id: int = from_id
				if _offense_enabled():
					src_id = offense_bind_source(preview, from_id)
					if src_id != from_id and not get_land_battle_at(src_id).is_empty():
						_bump_attack_reject("already_open")
						if diag_on:
							_ai_diag_candidate(true, {
								"tag": tag2, "to": to_id, "from_orig": from_id, "from_actual": src_id,
								"fids": [fid], "reason": "already_open",
							})
						continue
				var power_from: int = from_id
				if _offense_enabled():
					power_from = src_id
				var def_tag2 := str(t.get("defender_tag", preview.get("defender_tag", ""))).strip_edges().to_upper()
				var powers: Dictionary = _ai_front_powers(tag2, power_from, def_tag2, to_id)
				var empty_hex := bool(powers.get("empty_hex", false))
				var att_p := float(powers.get("attacker_power", 0.0))
				var def_p := float(powers.get("defender_power", 80.0))
				var need := _ai_min_attack_ratio(tag2)
				if _offense_enabled():
					need = offense_front_ratio(tag2, def_tag2)
				var ratio_ok := empty_hex or att_p + 0.0001 >= def_p * need
				if not ratio_ok:
					_bump_attack_reject("ratio")
					if not empty_hex:
						under_ratio_opps.append({
							"tag": tag2,
							"from_id": power_from,
							"to_id": to_id,
							"defender_tag": def_tag2,
							"formation_id": fid,
							"has_formation": true,
							"defender_power": def_p,
							"attacker_power": att_p,
							"empty_hex": false,
							"min_ratio": need,
						})
				var agr := LandBattleAi.personality_aggression(tag2)
				var vs_player := not player_tag.is_empty() and def_tag2 == player_tag
				if vs_player:
					if agr < LandBattleAi.MIN_AGGRESSION_VS_PLAYER:
						_bump_attack_reject("aggression")
				elif agr < LandBattleAi.MIN_AGGRESSION_TO_START:
					_bump_attack_reject("aggression")
				if diag_on:
					var shown_reason: String = "accepted"
					if not ratio_ok:
						shown_reason = "ratio"
					elif empty_hex:
						shown_reason = "empty_hex"
					elif vs_player and agr < LandBattleAi.MIN_AGGRESSION_VS_PLAYER:
						shown_reason = "aggression"
					elif not vs_player and agr < LandBattleAi.MIN_AGGRESSION_TO_START:
						shown_reason = "aggression"
					var from_actual: int = from_id
					var preview_from: int = int(preview.get("from_province_id", from_id))
					if preview_from > 0:
						from_actual = preview_from
					if from_actual != from_id and shown_reason == "accepted":
						shown_reason = "source_fallback"
					var ratio_shown: float = 0.0
					if def_p > 0.0:
						ratio_shown = att_p / def_p
					_ai_diag_candidate(true, {
						"tag": tag2,
						"to": to_id,
						"from_orig": from_id,
						"from_actual": from_actual,
						"fids": [fid],
						"att_p": att_p,
						"def_p": def_p,
						"ratio": ratio_shown,
						"need": need,
						"reason": shown_reason,
					})
				if ratio_ok:
					var opp_row := {
						"tag": tag2,
						"from_id": power_from,
						"to_id": to_id,
						"defender_tag": def_tag2,
						"formation_id": fid,
						"has_formation": true,
						"defender_power": def_p,
						"attacker_power": att_p,
						"empty_hex": empty_hex,
						"min_ratio": need,
					}
					if _offense_enabled() and empty_hex:
						var supply_ok: Dictionary = light_capture_allowed(tag2, power_from, to_id, fid)
						if bool(supply_ok.get("ok", false)):
							opp_row["supplied_capture"] = true
					opportunities.append(opp_row)
					continue
				# Defended but under ratio — stack an adjacent spare onto from_id.
				_collect_adjacent_stack_march(
					tag2, power_from, to_id, def_tag2, marching_fids, combat_fids, march_opps, hop_left
				)
				continue
			if fid.is_empty():
				_bump_attack_reject("no_formation")
				if diag_on:
					_ai_diag_candidate(true, {
						"tag": tag2, "to": to_id, "from_orig": from_id, "from_actual": from_id,
						"reason": "no_formation",
					})
			elif diag_on:
				_ai_diag_candidate(true, {
					"tag": tag2, "to": to_id, "from_orig": from_id,
					"from_actual": int(preview.get("from_province_id", from_id)),
					"fids": [fid],
					"reason": "preview_fail",
				})
			# No adjacent formation: spare rear marches toward from_id (own-land dest).
			var dest_own := false
			if MapManager.has_method("get_province"):
				var dp: Province = MapManager.get_province(from_id)
				if dp != null and not bool(dp.is_sea):
					dest_own = _province_controller_tag(dp) == tag2
			if not dest_own:
				continue
			# Hang-class: F5 never BFS own-land paths for spare rear marches (16bbf1c +5d).
			# Adjacent stacking (one hop, no BFS) is allowed so a 1.5:1 attack can form.
			if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
				continue
			var cap_pid := _capital_pid_for_tag(tag2)
			var best_spare: Dictionary = {}
			var best_rank := -1.0
			var best_multihop: bool = false
			for f in LeaderManager.get_formations_for_country(tag2):
				if f == null:
					continue
				var ftype := str(f.formation_type) if "formation_type" in f else ""
				if ftype != Formation.TYPE_DIVISION:
					continue
				var sfid := str(f.formation_id) if "formation_id" in f else ""
				if sfid.is_empty():
					continue
				if marching_fids.has(sfid) or combat_fids.has(sfid):
					continue
				if "is_in_combat" in f and bool(f.is_in_combat):
					continue
				# CL1-S1-STALL-FIX: a division holding this tag's empty-hex siege
				# is not a spare. One dict lookup, no board walk.
				if str((_empty_hex_siege.get(tag2, {}) as Dictionary).get("fid", "")) == sfid:
					continue
				if typeof(FormationMovement) != TYPE_NIL:
					if FormationMovement.has_march(sfid):
						continue
				var station := int(f.stationed_province_id) if "stationed_province_id" in f else -1
				if station <= 0 or station == from_id:
					continue
				var has_path := _provinces_adjacent(station, from_id)
				var used_multihop: bool = false
				var path_hops: int = 1
				if not has_path and not _interactive_light_sim() and typeof(FormationMovement) != TYPE_NIL:
					var path: Array = FormationMovement.find_own_land_path(station, from_id, tag2)
					has_path = path.size() >= 2
				# AI-STALL-1: light sim stays 1-hop unless EOA_AI_STALL_FIX=1, then depth 8, 2/tag/day.
				if (
					not has_path
					and _interactive_light_sim()
					and LandBattleAi.stall_fix_enabled()
					and typeof(FormationMovement) != TYPE_NIL
					and int(hop_left.get(tag2, LandBattleAi.STALL_FIX_DAILY_CAP)) > 0
					and (best_rank < 1.0 or best_multihop)
				):
					var path_h: Array = FormationMovement.find_own_land_path(
						station, from_id, tag2, LandBattleAi.STALL_FIX_MAX_HOPS
					)
					has_path = path_h.size() >= 2
					used_multihop = has_path
					path_hops = maxi(path_h.size() - 1, 1)
				if not has_path:
					continue
				var at_cap := cap_pid > 0 and station == cap_pid
				var rank := 2.0 if at_cap else 1.0
				if used_multihop:
					rank = 0.5 + (0.4 / float(path_hops))
				if rank > best_rank:
					best_rank = rank
					best_multihop = used_multihop
					best_spare = {
						"tag": tag2,
						"from_id": station,
						"dest_id": from_id,
						"to_id": to_id,
						"defender_tag": str(t.get("defender_tag", preview.get("defender_tag", ""))),
						"formation_id": sfid,
						"has_own_path": true,
						"at_rear": true,
						"at_capital": at_cap,
						"dest_is_own_land": true,
						"already_marching": false,
						"in_combat": false,
						"defender_power": float(t.get("defender_power", 80.0)),
					}
			if not best_spare.is_empty():
				if best_multihop:
					best_spare["stall_multihop"] = true
					hop_left[tag2] = int(hop_left.get(tag2, LandBattleAi.STALL_FIX_DAILY_CAP)) - 1
				march_opps.append(best_spare)
				if diag_on:
					_ai_diag_march_line(best_spare, "planned", to_id)
	if scan_n > 0 and opportunities.is_empty() and under_ratio_opps.is_empty() and march_opps.is_empty():
		_bump_attack_reject("scan_miss")
		if diag_on:
			_ai_diag_candidate(true, {"reason": "scan_miss"})

	if _offense_enabled():
		_offense_refresh_groups(under_ratio_opps, opportunities, int(day_index))

	# Harness autopilot only. Live play passes the real player so plan_day
	# will not order the human's divisions.
	var plan_player := player_tag
	if include_player_in_ai_land_battles:
		plan_player = "OBS"
	# Finish an in-progress empty-hex siege before opening a new start.
	var siege_forced: Array = []
	var has_ratio_fight := false
	for raw_opp in opportunities:
		if typeof(raw_opp) != TYPE_DICTIONARY:
			continue
		var opp_row: Dictionary = raw_opp
		if not bool(opp_row.get("empty_hex", false)) and opp_row.has("attacker_power"):
			if LandBattleAi.attack_ratio_ok(opp_row):
				has_ratio_fight = true
				break
	for tag_s in candidates:
		if has_ratio_fight:
			break
		var cont: Dictionary = _active_empty_siege_opportunity(str(tag_s))
		if not cont.is_empty():
			siege_forced.append(cont)
	var plan: Dictionary = {}
	if not siege_forced.is_empty():
		plan = {
			"ok": true,
			"picks": [siege_forced[0]],
			"started_n": 1,
			"eligible_n": siege_forced.size(),
			"player_tag": plan_player,
			"day_index": int(day_index),
			"max_starts": 1,
			"live_api": "start_land_battle",
			"never_instant": true,
			"siege_continue": true,
		}
	else:
		plan = LandBattleAi.plan_day(
			opportunities, plan_player, int(day_index), open_hexes, open_per_tag, 1
		)
	if diag_on:
		_ai_diag_planner_discards(opportunities, plan, plan_player)
	var started: Array = []
	for raw_pick in plan.get("picks", []):
		if typeof(raw_pick) != TYPE_DICTIONARY:
			continue
		var pick: Dictionary = raw_pick
		var opened: Dictionary = {}
		if _offense_enabled():
			var cmd_res: Dictionary = apply_ai_offense_command({
				"who": str(pick.get("tag", "")),
				"action": "attack",
				"targets": {
					"tag": str(pick.get("tag", "")),
					"to_id": int(pick.get("to_id", -1)),
					"from_id": int(pick.get("from_id", -1)),
					"formation_id": str(pick.get("formation_id", "")),
				},
				"day": int(day_index),
			})
			var result_v: Variant = cmd_res.get("result", {})
			opened = result_v if result_v is Dictionary else {}
			if not opened.has("success"):
				opened["success"] = bool(cmd_res.get("success", false))
			if not opened.has("opened"):
				opened["opened"] = bool(cmd_res.get("opened", false))
		else:
			opened = start_land_battle(
				str(pick.get("tag", "")),
				int(pick.get("to_id", -1)),
				int(pick.get("from_id", -1)),
				str(pick.get("formation_id", "")),
			)
		if bool(opened.get("success", false)) and bool(opened.get("opened", false)):
			started.append({
				"tag": str(pick.get("tag", "")),
				"to_id": int(pick.get("to_id", -1)),
				"from_id": int(pick.get("from_id", -1)),
				"defender_tag": str(pick.get("defender_tag", "")),
			})
			if diag_on:
				print(
					"EOA_AI_DIAG_ATTACK day=%d tag=%s fid=%s from=%d to=%d"
					% [
						_ai_day(),
						str(pick.get("tag", "")),
						str(pick.get("formation_id", "")),
						int(pick.get("from_id", -1)),
						int(pick.get("to_id", -1)),
					]
				)
			_stall_fix_note_band(pick)
			_ai_drop_commit_on_attack(str(pick.get("tag", "")), int(pick.get("to_id", -1)))
			if int(plan.get("eligible_n", 0)) > started.size():
				_bump_attack_reject("max_starts")
	if not started.is_empty():
		print("BattleManager: AI opened %d land battle(s) (start_land_battle, day=%d)" % [started.size(), int(day_index)])

	_ai_refresh_massing_commits(under_ratio_opps, int(day_index))
	var marched: Array = []
	var offense_forming := false
	if _offense_enabled():
		offense_forming = _offense_any_group_forming()
	if not offense_forming:
		var mass_opps: Array = _ai_massing_march_opps(march_opps)
		var use_mass := not mass_opps.is_empty()
		var mplan: Dictionary = LandBattleAi.plan_marches(
			mass_opps if use_mass else march_opps,
			plan_player,
			int(day_index),
			marching_fids,
			combat_fids,
			AI_MASSING_MARCHES if use_mass else 1
		)
		for raw_mp in mplan.get("picks", []):
			if typeof(raw_mp) != TYPE_DICTIONARY:
				continue
			var mp: Dictionary = raw_mp
			if typeof(FormationMovement) == TYPE_NIL:
				break
			var enq: Dictionary = {}
			if _offense_enabled():
				var march_cmd: Dictionary = apply_ai_offense_command({
					"who": str(mp.get("tag", "")),
					"action": "march",
					"targets": {
						"tag": str(mp.get("tag", "")),
						"formation_id": str(mp.get("formation_id", "")),
						"dest_id": int(mp.get("dest_id", -1)),
					},
					"day": int(day_index),
				})
				var march_v: Variant = march_cmd.get("result", {})
				enq = march_v if march_v is Dictionary else {}
				if not enq.has("ok"):
					enq["ok"] = bool(march_cmd.get("ok", false))
			else:
				enq = FormationMovement.enqueue_own_land_march(
					str(mp.get("formation_id", "")),
					int(mp.get("dest_id", -1)),
					str(mp.get("tag", "")),
				)
			if bool(enq.get("ok", false)):
				marched.append({
					"tag": str(mp.get("tag", "")),
					"dest_id": int(mp.get("dest_id", -1)),
					"from_id": int(mp.get("from_id", -1)),
					"formation_id": str(mp.get("formation_id", "")),
				})
				if diag_on:
					var mrow: Dictionary = mp.duplicate()
					mrow["eta_days"] = enq.get("eta_days", "")
					_ai_diag_march_line(mrow, "enqueued", int(mp.get("to_id", -1)))
				if typeof(LandBattleAi) != TYPE_NIL and LandBattleAi.stall_fix_enabled():
					_stall_fix_meas["marches"] = int(_stall_fix_meas.get("marches", 0)) + 1
	if not marched.is_empty():
		print("BattleManager: AI marched %d spare(s) toward front (enqueue_own_land_march, day=%d)" % [marched.size(), int(day_index)])

	var follow: Dictionary = try_ai_follow_on_after_win(plan_player)
	if _offense_enabled():
		_offense_rescue_blocked_follow(follow, plan_player)
	return {
		"ok": true,
		"started_n": started.size(),
		"started": started,
		"marched_n": marched.size(),
		"marched": marched,
		"follow_on_n": int(follow.get("started_n", 0)),
		"player_tag": player_tag,
		"eligible_n": int(plan.get("eligible_n", 0)),
	}


## Cap 4 stays the live default so existing harnesses keep today's first targets.
## A campaign front whose first four staging hexes are empty still has divisions
## further along the border. Look at those before giving up. No new march planner.
func _ai_border_targets(tag: String) -> Array:
	var first: Array = MapManager.collect_live_border_assault_targets(tag, 4)
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return first
	if WarStateDomain.enemies_of(tag).is_empty():
		return first
	if _border_targets_have_division(tag, first):
		return first
	var wide := int(WarStateDomain.rules().get("ai_border_target_cap", 64))
	return MapManager.collect_live_border_assault_targets(tag, maxi(wide, 4))


func _border_targets_have_division(tag: String, targets: Array) -> bool:
	for raw_t in targets:
		if typeof(raw_t) != TYPE_DICTIONARY:
			continue
		var t: Dictionary = raw_t
		var preview: Dictionary = can_assault_province(tag, int(t.get("province_id", -1)), int(t.get("from_province_id", -1)))
		if bool(preview.get("ok", false)) and not str(preview.get("formation_id", "")).is_empty():
			return true
	return false


func try_ai_follow_on_after_win(player_tag: String = "") -> Dictionary:
	if OS.get_environment("EOA_AI_LAND_BATTLES").strip_edges() == "0":
		return {"ok": true, "skipped": true, "reason": "killswitch", "started_n": 0}
	if typeof(LandBattleAi) == TYPE_NIL:
		return {"ok": false, "reason": "no planner", "started_n": 0}
	var aar: Dictionary = peek_last_land_aar()
	if aar.is_empty():
		return {"ok": true, "started_n": 0}
	var open_hexes: Array = []
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var b: Dictionary = raw
		open_hexes.append(int(b.get("to_id", -1)))
		open_hexes.append(int(b.get("from_id", -1)))
	var plan: Dictionary = LandBattleAi.plan_follow_on(aar, player_tag, open_hexes, 1)
	var picks: Array = plan.get("picks", [])
	if picks.is_empty() or typeof(picks[0]) != TYPE_DICTIONARY:
		return {"ok": true, "started_n": 0}
	var pick: Dictionary = picks[0]
	var held_pid := int(aar.get("from_id", aar.get("stage", 0)))
	var follow_fid := str(pick.get("formation_id", "")).strip_edges()
	var follow_tag := str(pick.get("tag", "")).strip_edges().to_upper()
	if held_pid > 0 and not _hex_stays_occupied_after_follow_on(follow_tag, held_pid, follow_fid):
		_bump_attack_reject("follow_on_blocked_garrison")
		return {"ok": true, "started_n": 0, "reason": "garrison"}
	var opened: Dictionary = start_land_battle(
		str(pick.get("tag", "")),
		int(pick.get("to_id", -1)),
		int(pick.get("from_id", -1)),
		str(pick.get("formation_id", "")),
	)
	if bool(opened.get("success", false)):
		if _offense_enabled():
			offense_note_follow_on(
				follow_tag,
				int(pick.get("from_id", held_pid)),
				int(pick.get("to_id", -1)),
				follow_fid,
				_tag_up(str(pick.get("defender_tag", aar.get("defender_tag", "")))),
				_ai_day(),
			)
		clear_last_land_aar()
		print("BattleManager: AI follow-on start_land_battle to=%d" % int(pick.get("to_id", -1)))
		return {
			"ok": true,
			"started_n": 1,
			"opened": bool(opened.get("opened", false)),
			"result": opened,
		}
	return {"ok": true, "started_n": 0, "result": opened}


func get_save_data() -> Dictionary:
	var data := {
		"version": 1,
		"open_battles": get_open_land_battles(),
		"next_seq": _next_land_battle_seq,
		"last_aar": _last_land_aar.duplicate(true),
		"retake_cooldown": _retake_cooldown_until_map(),
		"retake_blocked": _retake_blocked.duplicate(true),
		"ai_stall": _ai_stall.duplicate(true),
	}
	if _offense_enabled():
		data["ai_offense"] = _ai_offense.duplicate(true)
	return data


func apply_save_data(data: Dictionary) -> void:
	_open_land_battles.clear()
	_last_land_aar = {}
	_retake_cooldown.clear()
	_retake_blocked.clear()
	_ai_stall.clear()
	_offense_clear_state()
	if data.is_empty():
		return
	_load_retake_cooldown(data)
	if data.get("ai_stall") is Dictionary:
		_ai_stall = (data["ai_stall"] as Dictionary).duplicate(true)
	var battles: Array = data.get("open_battles", []) as Array
	for raw in battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = (raw as Dictionary).duplicate(true)
		if int(row.get("to_id", 0)) <= 0 or str(row.get("att_fid", "")).strip_edges().is_empty():
			continue
		if str(row.get("att_tag", "")).strip_edges().is_empty():
			continue
		_open_land_battles.append(row)
		for fid_v in _fid_list(row, "att_fids", "att_fid"):
			_set_formation_in_combat(str(fid_v), true)
		for fid_v2 in _fid_list(row, "def_fids", "def_fid"):
			_set_formation_in_combat(str(fid_v2), true)
	_next_land_battle_seq = maxi(1, int(data.get("next_seq", _open_land_battles.size() + 1)))
	if data.get("last_aar") is Dictionary:
		_last_land_aar = (data["last_aar"] as Dictionary).duplicate(true)
	if _offense_enabled() and data.get("ai_offense") is Dictionary:
		_ai_offense = (data["ai_offense"] as Dictionary).duplicate(true)
	if not _open_land_battles.is_empty():
		print("BattleManager: restored %d open land battle(s)" % _open_land_battles.size())


func tick_open_land_battles(days: float = 1.0) -> Array:
	var out: Array = []
	var n := maxi(0, int(days))
	if n <= 0 or _open_land_battles.is_empty():
		return out
	for _i in n:
		var still: Array = []
		for raw in _open_land_battles:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var battle: Dictionary = raw
			var ev: Dictionary = _tick_one_open_land_battle(battle)
			if bool(ev.get("resolved", false)):
				out.append(ev)
			else:
				still.append(battle)
		_open_land_battles = still
		if _open_land_battles.is_empty():
			break
	# COMBAT-1: F5 day_emit toasts before this tick, so resolve never painted
	# the card / Took-Held line. Notify after the existing tick only.
	_notify_land_battle_day_surface()
	return out


func _notify_land_battle_day_surface() -> void:
	var tree := get_tree()
	if tree == null:
		return
	for mr in tree.get_nodes_in_group("map_renderer"):
		if mr.has_method("refresh_after_land_battle_day"):
			mr.call_deferred("refresh_after_land_battle_day")


func _notify_player_siege_continue_surface() -> void:
	var tree := get_tree()
	if tree == null:
		return
	for mr in tree.get_nodes_in_group("map_renderer"):
		if mr.has_method("refresh_after_player_siege_continue"):
			mr.call_deferred("refresh_after_player_siege_continue")


func get_open_land_battles() -> Array:
	var out: Array = []
	for raw in _open_land_battles:
		if typeof(raw) == TYPE_DICTIONARY:
			out.append((raw as Dictionary).duplicate())
	return out


func get_land_battle_at(province_id: int) -> Dictionary:
	var pid := int(province_id)
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var battle: Dictionary = raw
		if int(battle.get("to_id", -1)) == pid or int(battle.get("from_id", -1)) == pid:
			return battle.duplicate()
	return {}


func get_land_battle_for_formation(formation_id: String) -> Dictionary:
	var fid := formation_id.strip_edges()
	if fid.is_empty():
		return {}
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var battle: Dictionary = raw
		if _fid_list(battle, "att_fids", "att_fid").has(fid) \
				or _fid_list(battle, "def_fids", "def_fid").has(fid):
			return battle.duplicate()
	return {}


func set_land_battle_stance(formation_id: String, stance: String) -> Dictionary:
	var fid := formation_id.strip_edges()
	# Explicit equals only. Array membership on the stance token forced Press.
	var raw_st := str(stance).strip_edges().to_lower()
	var st := "press"
	if raw_st == "hold":
		st = "hold"
	elif raw_st == "withdraw":
		st = "withdraw"
	elif raw_st == "press":
		st = "press"
	if st == "withdraw":
		return withdraw_from_land_battle(fid)
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var battle: Dictionary = raw
		if not _fid_list(battle, "att_fids", "att_fid").has(fid):
			continue
		battle["att_stance"] = st
		battle["next_hook"] = land_battle_next_hook(battle)
		return {"ok": true, "stance": st, "next_hook": str(battle.get("next_hook", "")), "to_id": int(battle.get("to_id", -1))}
	return {"ok": false, "reason": "Not in an open attack"}


func land_battle_next_hook(battle: Dictionary) -> String:
	var def_org := float(battle.get("def_org", 1.0))
	var drain := 0.18 if str(battle.get("att_stance", "press")) == "press" else 0.12
	var left := 0
	var org := def_org
	while org >= 0.22 and left < 12:
		org -= drain
		left += 1
	var march_eta := 99
	if typeof(FormationMovement) != TYPE_NIL:
		march_eta = int(FormationMovement.soonest_calendar_eta_to(int(battle.get("from_id", -1)), str(battle.get("att_tag", ""))))
	var hook := ""
	if march_eta == 1:
		hook = "Reinforcement arrives tomorrow — Hold to let them join"
	elif left == 1 and str(battle.get("att_stance", "press")) != "hold":
		hook = "They break tomorrow — Press, or Hold if you need the next unit"
	elif left == 1:
		hook = "They are one day from breaking — Press to finish, or Hold to wait"
	elif bool(battle.get("ground_hard", false)) and str(battle.get("att_stance", "press")) == "press":
		hook = "River/fort — Press costs extra org, or Hold a day"
	else:
		hook = "Unpause to fight · Press or Hold"
	return hook


func _target_is_ground_hard(target: Province, pid: int) -> bool:
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("has_river_border") and MapManager.has_river_border(pid):
		return true
	if target == null:
		return false
	var terr := str(target.terrain).to_lower()
	if terr in ["urban", "mountain", "mountains", "fort"]:
		return true
	if "special_features" in target and target.special_features is Dictionary:
		var sf: Dictionary = target.special_features
		if bool(sf.get("fort", false)) or bool(sf.get("fortress", false)) or float(sf.get("fort_level", 0.0)) > 0.0:
			return true
	return false


## Attacker disengage. If the fight has already ticked (days_elapsed >= 1),
## resolve immediately as a defender hold (no owner flip). Same-day withdraw
## sets withdraw_pending so the next daily tick bounces without org-break.
func withdraw_from_land_battle(formation_id: String) -> Dictionary:
	var fid := formation_id.strip_edges()
	if fid.is_empty():
		return {"ok": false, "reason": "No formation"}
	var idx := -1
	var battle: Dictionary = {}
	for i in _open_land_battles.size():
		var raw = _open_land_battles[i]
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		if str(row.get("att_fid", "")) == fid or str(row.get("def_fid", "")) == fid:
			idx = i
			battle = row
			break
	if idx < 0:
		return {"ok": false, "reason": "Formation not in an open land battle"}
	# Defender-favor bounce: attacker leaves, owner stays.
	if int(battle.get("days_elapsed", 0)) >= 1:
		_finish_land_battle_hold(battle)
		_open_land_battles.remove_at(idx)
		return {
			"ok": true,
			"resolved": true,
			"winner": "defender",
			"to_id": int(battle.get("to_id", -1)),
			"from_id": int(battle.get("from_id", -1)),
			"instant": false,
			"withdrawn": true,
		}
	battle["withdraw_pending"] = true
	return {
		"ok": true,
		"resolved": false,
		"withdraw_pending": true,
		"to_id": int(battle.get("to_id", -1)),
		"from_id": int(battle.get("from_id", -1)),
	}


## org * strength * readiness * template hint. Armor design_id ×1.5 on plains.
## Prefers LandCombatPower when present (soft_attack + mountain infantry).
func land_combat_power(formation: Object, terrain: String = "plains", role: String = "", opponent: Object = null) -> float:
	if formation == null:
		return 0.0
	if typeof(LandCombatPower) != TYPE_NIL:
		return maxf(0.0, float(LandCombatPower.combat_power(formation, terrain, role, opponent)))
	var org := _formation_stat(formation, "organization", 1.0)
	var strn := _formation_stat(formation, "strength", 1.0)
	var rdy := _formation_stat(formation, "readiness", 1.0)
	var hint := LAND_TEMPLATE_HINT
	if _formation_is_armor(formation) and _land_terrain_key(terrain) == "plains":
		hint *= LAND_ARMOR_PLAINS_MULT
	return maxf(0.0, org * strn * rdy * hint)


## March-arrive hook: unit on from_id / to_id joins the open front if same tag.
func try_reinforce_land_battle(formation_id: String, province_id: int, country_tag: String = "") -> Dictionary:
	var fid := formation_id.strip_edges()
	var pid := int(province_id)
	if fid.is_empty() or pid <= 0:
		return {"ok": false, "joined": false, "reason": "bad args"}
	var f: Formation = _formation_from_id(fid, country_tag)
	var tag := country_tag.strip_edges().to_upper()
	if tag.is_empty() and f != null:
		tag = str(f.country_tag).strip_edges().to_upper()
	if f == null:
		return {"ok": false, "joined": false, "reason": "no formation"}
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var battle: Dictionary = raw
		var att_tag := str(battle.get("att_tag", "")).to_upper()
		var def_tag := str(battle.get("def_tag", "")).to_upper()
		var from_id := int(battle.get("from_id", -1))
		var to_id := int(battle.get("to_id", -1))
		var att_fids: Array = _fid_list(battle, "att_fids", "att_fid")
		var def_fids: Array = _fid_list(battle, "def_fids", "def_fid")
		if att_fids.has(fid) or def_fids.has(fid):
			return {"ok": true, "joined": false, "reason": "already in", "battle_id": battle.get("id")}
		var side := ""
		if tag == att_tag and (pid == from_id or pid == to_id):
			side = "attacker"
		elif tag == def_tag and pid == to_id:
			side = "defender"
		if side.is_empty():
			continue
		if side == "attacker":
			att_fids.append(fid)
			battle["att_fids"] = att_fids
			var n := att_fids.size()
			battle["att_org"] = (float(battle.get("att_org", 1.0)) * float(n - 1) + _formation_stat(f, "organization", 1.0)) / float(n)
		else:
			def_fids.append(fid)
			battle["def_fids"] = def_fids
			var dn := def_fids.size()
			battle["def_org"] = (float(battle.get("def_org", 1.0)) * float(dn - 1) + _formation_stat(f, "organization", 1.0)) / float(dn)
		_set_formation_in_combat(fid, true)
		_rebuild_land_battle_powers(battle)
		return {
			"ok": true,
			"joined": true,
			"side": side,
			"att_n": int(battle.get("att_n", 1)),
			"def_n": int(battle.get("def_n", 1)),
			"att_power": float(battle.get("att_power", 0.0)),
			"def_power": float(battle.get("def_power", 0.0)),
			"est_days": int(battle.get("est_days", 0)),
			"combat_width": float(battle.get("combat_width", 10.0)),
			"lean": str(battle.get("lean", "even")),
			"to_id": to_id,
			"from_id": from_id,
		}
	return {"ok": false, "joined": false, "reason": "no open battle here"}


func _fid_list(battle: Dictionary, arr_key: String, one_key: String) -> Array:
	var out: Array = []
	var raw: Variant = battle.get(arr_key, [])
	if raw is Array:
		for v in raw:
			var s := str(v).strip_edges()
			if not s.is_empty() and not out.has(s):
				out.append(s)
	var one := str(battle.get(one_key, "")).strip_edges()
	if not one.is_empty() and not out.has(one):
		out.insert(0, one)
	return out


func _battle_combat_width(target: Province, terrain: String) -> float:
	var infra := 2
	if target != null:
		infra = clampi(int(target.infrastructure) / 5, 0, 5)
	if typeof(LandCombatPower) != TYPE_NIL:
		return float(LandCombatPower.combat_width_for_terrain(terrain, infra))
	return 10.0


func _rebuild_land_battle_powers(battle: Dictionary) -> void:
	var terrain := str(battle.get("terrain", "plains"))
	var att_fids: Array = _fid_list(battle, "att_fids", "att_fid")
	var def_fids: Array = _fid_list(battle, "def_fids", "def_fid")
	var att_forms: Array = []
	var def_forms: Array = []
	for fid_v in att_fids:
		att_forms.append(_formation_from_id(str(fid_v), str(battle.get("att_tag", ""))))
	for fid_v2 in def_fids:
		def_forms.append(_formation_from_id(str(fid_v2), str(battle.get("def_tag", ""))))
	var opp_def: Object = null
	for df0 in def_forms:
		if df0 != null:
			opp_def = df0
			break
	var opp_att: Object = null
	for af0 in att_forms:
		if af0 != null:
			opp_att = af0
			break
	var att_powers: Array = []
	var att_widths: Array = []
	for fo in att_forms:
		att_powers.append(land_combat_power(fo, terrain, "attack", opp_def))
		var aw := 2.0
		if typeof(LandCombatPower) != TYPE_NIL:
			aw = float(LandCombatPower.unit_width(fo))
		att_widths.append(aw)
	var def_powers: Array = []
	var def_widths: Array = []
	for df in def_forms:
		def_powers.append(land_combat_power(df, terrain, "defend", opp_att))
		var dw := 2.0
		if typeof(LandCombatPower) != TYPE_NIL:
			dw = float(LandCombatPower.unit_width(df))
		def_widths.append(dw)
	var cw := float(battle.get("combat_width", 10.0))
	if typeof(LandCombatPower) != TYPE_NIL:
		battle["att_power"] = float(LandCombatPower.engaged_power(att_powers, att_widths, cw))
		battle["def_power"] = float(LandCombatPower.engaged_power(def_powers, def_widths, cw))
	else:
		var ap := 0.0
		for p in att_powers:
			ap += float(p)
		var dp := 0.0
		for p2 in def_powers:
			dp += float(p2)
		battle["att_power"] = ap
		battle["def_power"] = dp
	battle["att_n"] = att_fids.size()
	battle["def_n"] = def_fids.size()
	battle["att_fids"] = att_fids
	battle["def_fids"] = def_fids
	if not att_fids.is_empty():
		battle["att_fid"] = att_fids[0]
	if not def_fids.is_empty():
		battle["def_fid"] = def_fids[0]
	var elapsed := int(battle.get("days_elapsed", 0))
	var remaining := _estimate_land_battle_days(
		float(battle.get("att_power", 0.0)),
		float(battle.get("def_power", 0.0)),
		terrain,
		false,
	)
	battle["est_days"] = maxi(elapsed + 1, remaining)
	battle["lean"] = _land_battle_lean(float(battle.get("att_power", 0.0)), float(battle.get("def_power", 0.0)))


func _tick_one_open_land_battle(battle: Dictionary) -> Dictionary:
	var from_id := int(battle.get("from_id", -1))
	var to_id := int(battle.get("to_id", -1))
	var ev := {
		"resolved": false,
		"winner": "",
		"to_id": to_id,
		"from_id": from_id,
		"instant": false,
	}
	# Withdraw bounce: skip further org-break requirement after at least one day.
	if bool(battle.get("withdraw_pending", false)):
		battle["days_elapsed"] = int(battle.get("days_elapsed", 0)) + 1
		if int(battle.get("days_elapsed", 0)) >= 1:
			_finish_land_battle_hold(battle)
			ev["resolved"] = true
			ev["winner"] = "defender"
			return ev
		return ev

	var first_day := int(battle.get("days_elapsed", 0)) == 0
	var cas: Dictionary = _land_battle_cas(battle)
	var cas_att := float(cas.get("cas_att", 0.0))
	var cas_def := float(cas.get("cas_def", 0.0))
	battle["cas_att"] = cas_att
	battle["cas_def"] = cas_def
	var att_p := float(battle.get("att_power", 0.0)) + cas_att
	var def_p := float(battle.get("def_power", 0.0)) + cas_def
	var plan := _side_avg_stat(battle, "att_fids", "att_fid", "planning")
	var trench := 0.0
	var att_sup: Dictionary = {}
	var def_sup: Dictionary = {}
	var stance := ""
	var ground_hard := false
	if CombatRules.enabled():
		# Stored att/def power is land_combat_power (unit terrain already in).
		# Rhine is not in that power. Apply the shared rules once, including Rhine.
		trench = _side_avg_stat(battle, "def_fids", "def_fid", "entrenchment")
		att_sup = _land_side_supply_state(str(battle.get("att_tag", "")), from_id)
		def_sup = _land_side_supply_state(str(battle.get("def_tag", "")), to_id)
		_write_land_supply_stamps(battle, att_sup, def_sup)
		stance = str(battle.get("att_stance", "press")).to_lower()
		ground_hard = _resolve_ground_hard(battle, to_id)
		# COMBAT-RULES-1 Fix R1: fight with the strength still standing, summed the
		# same way the AI front comparison and the preview sum it. No refill.
		var standing: Dictionary = _rules_standing_powers(
			str(battle.get("att_tag", "")), from_id, str(battle.get("def_tag", "")), to_id
		)
		if int(standing.get("att_n", 0)) > 0:
			att_p = float(standing.get("attacker_power", att_p)) + cas_att
		if int(standing.get("def_n", 0)) > 0:
			def_p = float(standing.get("defender_power", def_p)) + cas_def
		var adjusted: Dictionary = CombatRules.evaluate(_rules_tick_inputs(
			battle, from_id, to_id, att_p, def_p, plan, trench, att_sup, def_sup, stance, ground_hard, first_day
		))
		att_p = float(adjusted.get("attacker_power", att_p))
		def_p = float(adjusted.get("defender_power", def_p))
		ev["rules_attacker_power"] = att_p
		ev["rules_defender_power"] = def_p
		ev["rules_main_reason"] = str(adjusted.get("main_reason", ""))
		if first_day:
			_halve_side_planning(battle)
			battle["planning_used"] = plan > 0.01
	else:
		# Original order: spend planning, then entrenchment, then supply, then stance.
		if first_day:
			att_p *= (1.0 + 0.25 * plan)
			_halve_side_planning(battle)
			battle["planning_used"] = plan > 0.01
		trench = _side_avg_stat(battle, "def_fids", "def_fid", "entrenchment")
		def_p *= (1.0 + 0.20 * trench)
		att_sup = _land_side_supply_state(str(battle.get("att_tag", "")), from_id)
		def_sup = _land_side_supply_state(str(battle.get("def_tag", "")), to_id)
		battle["supply_att"] = float(att_sup.get("supply", 1.0))
		battle["supply_def"] = float(def_sup.get("supply", 1.0))
		battle["enc_att"] = bool(att_sup.get("encircled", false))
		battle["enc_def"] = bool(def_sup.get("encircled", false))
		battle["pocket_att"] = bool(att_sup.get("pocket", false))
		battle["pocket_def"] = bool(def_sup.get("pocket", false))
		att_p *= float(att_sup.get("supply", 1.0))
		def_p *= float(def_sup.get("supply", 1.0))
		_stamp_side_supply_plain(battle, "att_fids", "att_fid", att_sup)
		_stamp_side_supply_plain(battle, "def_fids", "def_fid", def_sup)
		stance = str(battle.get("att_stance", "press")).to_lower()
		ground_hard = bool(battle.get("ground_hard", false))
		if not battle.has("ground_hard"):
			var tgt: Province = MapManager.get_province(to_id) if typeof(MapManager) != TYPE_NIL else null
			ground_hard = _target_is_ground_hard(tgt, to_id)
			battle["ground_hard"] = ground_hard
		if stance == "hold":
			att_p *= 0.85
		else:
			att_p *= 1.25
			if ground_hard:
				att_p *= 0.92
	var lean := _land_battle_lean(att_p, def_p)
	battle["lean"] = lean

	var tick: Dictionary = _land_daily_tick(
		float(battle.get("att_org", 1.0)),
		float(battle.get("def_org", 1.0)),
		att_p,
		def_p,
		str(battle.get("terrain", "plains")),
	)
	var stance_org := 0.04 if stance != "hold" else -0.02
	if stance != "hold" and ground_hard:
		if CombatRules.enabled():
			stance_org += float(CombatRules.rules().get("hard_ground_extra_org", 0.03))
		else:
			stance_org += 0.03
	battle["att_org"] = clampf(float(tick.get("att_org", 0.0)) - float(att_sup.get("org_drain", 0.0)) - stance_org, 0.0, 1.0)
	battle["def_org"] = maxf(0.0, float(tick.get("def_org", 0.0)) - float(def_sup.get("org_drain", 0.0)))
	battle["next_hook"] = land_battle_next_hook(battle)
	battle["days_elapsed"] = int(battle.get("days_elapsed", 0)) + 1
	_apply_daily_land_battle_equipment_loss(battle, lean)
	_apply_land_battle_xp_drip(battle)
	_gain_defender_entrenchment(battle)
	var att_org_now := float(battle.get("att_org", 0.0))
	var def_org_now := float(battle.get("def_org", 0.0))
	if not bool(tick.get("resolved", false)):
		if att_org_now < 0.22 or def_org_now < 0.22:
			tick["resolved"] = true
			if att_org_now > def_org_now:
				tick["winner"] = "attacker"
			elif def_org_now > att_org_now:
				tick["winner"] = "defender"
			else:
				tick["winner"] = "draw"
		else:
			return ev

	var winner := str(tick.get("winner", ""))
	ev["resolved"] = true
	ev["winner"] = winner
	if winner == "attacker":
		_apply_open_battle_org_to_formations(battle)
		var att_tag := str(battle.get("att_tag", ""))
		var att_fid := str(battle.get("att_fid", ""))
		if _interactive_light_sim():
			# Hang-class: F5 capture stays deferred so the day tick returns.
			# Compact playtest clock is already a sync loop — apply light capture
			# now (no execute, no land-path BFS) so idle deferred cannot BFS later.
			if typeof(TimeManager) != TYPE_NIL and bool(TimeManager.get("_living_playtest_clock")):
				# Same light capture the idle frame runs. The sync playtest loop
				# has no idle frame, so apply now as well; the deferred call
				# no-ops once the province is already ours.
				call_deferred("_deferred_resolve_attacker_win", att_tag, to_id, from_id, att_fid)
				_apply_attacker_win_capture_light(att_tag, to_id, from_id, att_fid)
				ev["success"] = true
				ev["deferred_capture"] = false
			else:
				_queue_light_capture(att_tag, to_id, from_id, att_fid)
				ev["success"] = true
				ev["deferred_capture"] = true
		else:
			var exec: Dictionary = execute_province_assault(att_tag, to_id, from_id, att_fid)
			ev["success"] = bool(exec.get("success", false))
			if not bool(exec.get("success", false)):
				_finish_land_battle_hold(battle)
	else:
		# Defender hold or draw: no owner flip.
		_finish_land_battle_hold(battle)
	# Compact playtest clock still records AAR (next-hex is adjacent-only, hang-safe).
	_record_land_aar(battle, winner, to_id)
	if typeof(WarStateDomain) != TYPE_NIL:
		WarStateDomain.note_battle_progress(str(battle.get("att_tag", "")), str(battle.get("def_tag", "")))
	note_front_progress_tags([str(battle.get("att_tag", "")), str(battle.get("def_tag", ""))])
	ev["aar"] = peek_last_land_aar()
	return ev


func _interactive_light_sim() -> bool:
	return (
		typeof(TimeManager) != TYPE_NIL
		and TimeManager.has_method("is_interactive_light_sim")
		and bool(TimeManager.is_interactive_light_sim())
	)


func empty_hex_capture_days_needed(province_id: int) -> int:
	if is_capital_or_high_value(int(province_id)):
		return LIGHT_CAPTURE_CAPITAL_DAYS
	return LIGHT_CAPTURE_ORDINARY_DAYS


## Toast text only. Does not change siege days or the stored row.
func empty_hex_siege_open_message(siege: Dictionary, province_name: String, already_today: bool) -> String:
	var day_n := maxi(1, int(siege.get("days", 1)))
	var need := int(siege.get("need", LIGHT_CAPTURE_ORDINARY_DAYS))
	if need <= 0:
		need = LIGHT_CAPTURE_ORDINARY_DAYS
	if already_today:
		return "Siege day %d of %d (already counted today)" % [day_n, need]
	var pname := province_name.strip_edges()
	if pname.is_empty():
		pname = "this hex"
	return "Siege day %d of %d on %s. Keep the unit in place." % [day_n, need, pname]


func is_capital_or_high_value(province_id: int) -> bool:
	var pid := int(province_id)
	if pid <= 0:
		return false
	if typeof(CapitulationDomain) != TYPE_NIL:
		if typeof(GameData) != TYPE_NIL:
			var st_v: Variant = GameData.peace_state.get("campaign_capitulation", {})
			if st_v is Dictionary:
				var caps_v: Variant = (st_v as Dictionary).get("capitals", {})
				if caps_v is Dictionary:
					for _tag in (caps_v as Dictionary).keys():
						if int((caps_v as Dictionary)[_tag]) == pid:
							return true
		var owner := ""
		if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
			var p0: Province = MapManager.get_province(pid)
			if p0 != null:
				owner = _province_controller_tag(p0)
		if not owner.is_empty():
			var cap := int(CapitulationDomain.resolve_capital(owner))
			if cap == pid:
				return true
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		var p: Province = MapManager.get_province(pid)
		if p != null and int(p.factories) >= LIGHT_CAPTURE_HIGH_VALUE_FACTORIES:
			return true
	return false


func light_capture_allowed(attacker_tag: String, from_id: int, to_id: int, fid: String = "") -> Dictionary:
	var tag := attacker_tag.strip_edges().to_upper()
	if tag.is_empty() or to_id <= 0:
		return {"ok": false, "reason": "bad args"}
	if from_id <= 0 or from_id == to_id:
		return {"ok": false, "reason": "not adjacent"}
	if not _provinces_adjacent(from_id, to_id):
		return {"ok": false, "reason": "not adjacent"}
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		var from_p: Province = MapManager.get_province(from_id)
		if from_p == null or _province_controller_tag(from_p) != tag:
			return {"ok": false, "reason": "staging not held"}
	var supply_row: Dictionary = _land_side_supply_state(tag, from_id)
	var supply := float(supply_row.get("supply", 1.0))
	if supply + 0.0001 < LIGHT_CAPTURE_MIN_SUPPLY:
		return {"ok": false, "reason": "out of supply", "supply": supply}
	if bool(supply_row.get("pocket", false)):
		return {"ok": false, "reason": "out of supply", "supply": supply}
	if not fid.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formation"):
		var f: Formation = LeaderManager.get_formation(fid)
		if f != null:
			var sid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
			if sid > 0 and sid != from_id and sid != to_id:
				return {"ok": false, "reason": "formation not at staging"}
	return {"ok": true, "supply": supply, "kind": str(supply_row.get("kind", "connected"))}


func _game_day_index() -> int:
	if typeof(TimeManager) != TYPE_NIL:
		if TimeManager.has_method("get_total_days_elapsed"):
			return int(TimeManager.get_total_days_elapsed())
		if "total_days_elapsed" in TimeManager:
			return int(TimeManager.total_days_elapsed)
	return 0


func _capital_pid_resolved(tag: String) -> int:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return -1
	if typeof(CapitulationDomain) != TYPE_NIL:
		var cap := int(CapitulationDomain.resolve_capital(t))
		if cap > 0:
			return cap
	return _capital_pid_for_tag(t)


func _tick_empty_hex_capture(tag: String, to_id: int, from_id: int, fid: String) -> Dictionary:
	var gate: Dictionary = light_capture_allowed(tag, from_id, to_id, fid)
	if not bool(gate.get("ok", false)):
		_empty_hex_siege.erase(tag)
		return {"ok": false, "captured": false, "reason": str(gate.get("reason", "blocked"))}
	var need := empty_hex_capture_days_needed(to_id)
	var day := _game_day_index()
	var row_v: Variant = _empty_hex_siege.get(tag, {})
	var row: Dictionary = row_v if row_v is Dictionary else {}
	var same := int(row.get("to_id", -1)) == to_id and str(row.get("fid", "")) == fid
	var days := 0
	if same:
		var last := int(row.get("last_day", -9999))
		if last == day:
			days = int(row.get("days", 1))
		elif last == day - 1:
			days = int(row.get("days", 0)) + 1
		else:
			days = 1
	else:
		days = 1
	var siege := {
		"ok": true,
		"to_id": to_id,
		"from_id": from_id,
		"fid": fid,
		"days": days,
		"need": need,
		"last_day": day,
		"capital": is_capital_or_high_value(to_id),
		"captured": false,
	}
	if days >= need:
		_apply_attacker_win_capture_light(tag, to_id, from_id, fid)
		_empty_hex_siege.erase(tag)
		siege["captured"] = true
		return siege
	_empty_hex_siege[tag] = siege
	return siege


func _active_empty_siege_opportunity(tag: String) -> Dictionary:
	var row_v: Variant = _empty_hex_siege.get(tag, {})
	if not (row_v is Dictionary) or (row_v as Dictionary).is_empty():
		return {}
	var row: Dictionary = row_v
	var to_id := int(row.get("to_id", -1))
	var from_id := int(row.get("from_id", -1))
	var fid := str(row.get("fid", "")).strip_edges()
	if to_id <= 0 or from_id <= 0 or fid.is_empty():
		_empty_hex_siege.erase(tag)
		return {}
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return {}
	var target: Province = MapManager.get_province(to_id)
	if target == null:
		_empty_hex_siege.erase(tag)
		return {}
	var def_tag := _province_controller_tag(target)
	if def_tag.is_empty() or def_tag == tag:
		_empty_hex_siege.erase(tag)
		return {}
	if not get_divisions_at_province(to_id, def_tag).is_empty():
		_empty_hex_siege.erase(tag)
		return {}
	if not bool(light_capture_allowed(tag, from_id, to_id, fid).get("ok", false)):
		_empty_hex_siege.erase(tag)
		return {}
	return {
		"tag": tag,
		"from_id": from_id,
		"to_id": to_id,
		"defender_tag": def_tag,
		"formation_id": fid,
		"has_formation": true,
		"empty_hex": true,
		"siege_continue": true,
		"defender_power": 1.0,
	}


## Same player-tag resolution as try_ai_start_land_battles (1052-1063).
func _human_player_tag_for_land() -> String:
	var player_tag := "GER"
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		var pt := str(LeaderManager.call("get_player_country_tag")).strip_edges().to_upper()
		if not pt.is_empty():
			player_tag = pt
	elif typeof(SessionPlayers) != TYPE_NIL:
		for slot in SessionPlayers.slots:
			if slot is Dictionary and str((slot as Dictionary).get("control", "")).to_lower() == "human":
				var ht := str((slot as Dictionary).get("tag", "")).strip_edges().to_upper()
				if not ht.is_empty():
					player_tag = ht
				break
	return player_tag


func _empty_hex_siege_continue_refuse_reason(tag: String, row: Dictionary) -> String:
	var to_id := int(row.get("to_id", -1))
	var from_id := int(row.get("from_id", -1))
	var fid := str(row.get("fid", "")).strip_edges()
	if to_id <= 0 or from_id <= 0 or fid.is_empty():
		return "siege no longer valid"
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return "siege no longer valid"
	var target: Province = MapManager.get_province(to_id)
	if target == null:
		return "target missing"
	var def_tag := _province_controller_tag(target)
	if def_tag.is_empty() or def_tag == tag:
		return "target no longer enemy"
	if not get_divisions_at_province(to_id, def_tag).is_empty():
		return "target now defended"
	var gate: Dictionary = light_capture_allowed(tag, from_id, to_id, fid)
	if not bool(gate.get("ok", false)):
		return str(gate.get("reason", "siege no longer valid"))
	return ""


func player_empty_hex_siege_status(tag: String = "", to_id: int = -1, fid: String = "") -> String:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		t = _human_player_tag_for_land()
	var row_v: Variant = _empty_hex_siege.get(t, {})
	if not (row_v is Dictionary) or (row_v as Dictionary).is_empty():
		return ""
	var row: Dictionary = row_v
	if to_id > 0 and int(row.get("to_id", -1)) != to_id:
		return ""
	var want_fid := fid.strip_edges()
	if not want_fid.is_empty() and str(row.get("fid", "")) != want_fid:
		return ""
	var pname := "this hex"
	var pid := int(row.get("to_id", -1))
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province") and pid > 0:
		var p: Province = MapManager.get_province(pid)
		if p != null:
			var named := str(p.name).strip_edges()
			if not named.is_empty():
				pname = named
	# Persistent status after the day's continue. Same-day re-click toast still
	# uses already_today inside start_land_battle.
	return empty_hex_siege_open_message(row, pname, false)


func peek_last_player_siege_continue() -> Dictionary:
	return last_player_siege_continue.duplicate()


func apply_player_empty_hex_siege_command(cmd: Dictionary) -> Dictionary:
	var action := str(cmd.get("action", "")).strip_edges()
	if action != "continue_empty_hex_siege":
		return {"success": false, "reason": "unknown action"}
	var who := str(cmd.get("who", "")).strip_edges().to_upper()
	var targets_v: Variant = cmd.get("targets", {})
	var targets: Dictionary = targets_v if targets_v is Dictionary else {}
	return start_land_battle(
		who,
		int(targets.get("to_id", -1)),
		int(targets.get("from_id", -1)),
		str(targets.get("fid", "")),
	)


## Daily player-only empty-hex continue. One command per day, outside the AI planner.
func continue_player_empty_hex_sieges(day_index: int = 0) -> Dictionary:
	var out := {
		"ok": true,
		"skipped": true,
		"applied": false,
		"captured": false,
		"refused": false,
		"reason": "",
		"message": "",
		"command": {},
		"siege": {},
		"day": int(day_index),
	}
	last_player_siege_continue = out
	if include_player_in_ai_land_battles:
		out["reason"] = "player_in_ai_land_battles"
		last_player_siege_continue = out
		return out
	if not _interactive_light_sim():
		out["reason"] = "not_light_sim"
		last_player_siege_continue = out
		return out
	var player_tag := _human_player_tag_for_land()
	if player_tag.is_empty():
		out["reason"] = "no_player"
		last_player_siege_continue = out
		return out
	var row_v: Variant = _empty_hex_siege.get(player_tag, {})
	if not (row_v is Dictionary) or (row_v as Dictionary).is_empty():
		out["reason"] = "no_siege"
		last_player_siege_continue = out
		return out
	var row: Dictionary = row_v
	var refuse := _empty_hex_siege_continue_refuse_reason(player_tag, row)
	var opp: Dictionary = _active_empty_siege_opportunity(player_tag)
	if opp.is_empty() or not refuse.is_empty():
		if _empty_hex_siege.has(player_tag):
			_empty_hex_siege.erase(player_tag)
		out["ok"] = false
		out["skipped"] = false
		out["refused"] = true
		out["reason"] = refuse if not refuse.is_empty() else "siege no longer valid"
		out["message"] = str(out["reason"])
		last_player_siege_continue = out
		_notify_player_siege_continue_surface()
		return out
	var cmd := {
		"who": player_tag,
		"action": "continue_empty_hex_siege",
		"targets": {
			"from_id": int(opp.get("from_id", row.get("from_id", -1))),
			"to_id": int(opp.get("to_id", row.get("to_id", -1))),
			"fid": str(opp.get("formation_id", row.get("fid", ""))),
		},
		"day": int(day_index),
	}
	var applied: Dictionary = apply_player_empty_hex_siege_command(cmd)
	var siege_raw: Variant = applied.get("siege", {})
	var siege_d: Dictionary = siege_raw if siege_raw is Dictionary else {}
	out["skipped"] = false
	out["applied"] = true
	out["command"] = cmd
	out["ok"] = bool(applied.get("success", false))
	out["siege"] = siege_d
	out["captured"] = bool(siege_d.get("captured", false)) or bool(applied.get("light_capture", false))
	if out["captured"]:
		out["message"] = last_capture_notice
		out["reason"] = last_capture_notice
	else:
		out["message"] = str(applied.get("message", applied.get("reason", "")))
		out["reason"] = str(applied.get("reason", ""))
		if not bool(applied.get("success", false)):
			out["ok"] = false
			out["refused"] = true
	last_player_siege_continue = out
	_notify_player_siege_continue_surface()
	return out


func _ai_min_attack_ratio(tag: String = "") -> float:
	var base := 1.5
	if typeof(LandBattleAi) != TYPE_NIL:
		base = float(LandBattleAi.MIN_ATTACK_STRENGTH_RATIO)
	if tag.strip_edges().is_empty():
		return base
	var stalled := _ai_stall_days(_tag_up(tag))
	var need := int(_ai_stall_threshold())
	if stalled < need:
		return base
	if stalled >= need + 30:
		return maxf(AI_EVEN_RATIO, 1.0)
	return maxf(AI_RELAX_RATIO, 1.0)


func _stall_fix_note_band(pick: Dictionary) -> void:
	if typeof(LandBattleAi) == TYPE_NIL or not LandBattleAi.stall_fix_enabled():
		return
	if bool(pick.get("empty_hex", false)):
		return
	var def_p: float = float(pick.get("defender_power", 0.0))
	if def_p <= 1.0:
		return
	var ratio: float = float(pick.get("attacker_power", 0.0)) / def_p
	if ratio < 0.85 or ratio >= 1.0:
		return
	_stall_fix_meas["band_opened"] = int(_stall_fix_meas.get("band_opened", 0)) + 1
	var by: Dictionary = {}
	if _stall_fix_meas.get("band_by_tag") is Dictionary:
		by = (_stall_fix_meas["band_by_tag"] as Dictionary).duplicate()
	var tag: String = str(pick.get("tag", ""))
	by[tag] = int(by.get(tag, 0)) + 1
	_stall_fix_meas["band_by_tag"] = by


func stall_fix_meas() -> Dictionary:
	return _stall_fix_meas.duplicate(true)


func ai_reject_counters(reset: bool = false) -> Dictionary:
	var copy: Dictionary = _attack_reject.duplicate()
	if reset:
		_attack_reject = {}
	return copy


func reset_ai_war1_for_test() -> void:
	_retake_cooldown.clear()
	_retake_blocked.clear()
	_ai_stall.clear()
	_attack_reject.clear()
	_offense_clear_state()


## Product session reset. Absolute until-days must not survive a new game
## or a load that has no land_war dictionary. The helper already clears
## _attack_reject; the second clear stays if that ever changes.
func reset_ai_war1() -> void:
	reset_ai_war1_for_test()
	_attack_reject.clear()


func note_front_progress_tags(tags: Array) -> void:
	var day := _ai_day()
	for raw in tags:
		var t := _tag_up(str(raw))
		if t.is_empty():
			continue
		var row := _ensure_stall_row(t, day)
		row["last_progress_day"] = day
		_ai_stall[t] = row


func note_war_ended(a: String, b: String) -> void:
	for raw in [a, b]:
		var t := _tag_up(str(raw))
		if t.is_empty():
			continue
		if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.war_count(t) > 0:
			continue
		_ai_stall.erase(t)


func _tag_up(raw: String) -> String:
	return raw.strip_edges().to_upper()


func _ai_day() -> int:
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_total_days_elapsed"):
		return int(TimeManager.get_total_days_elapsed())
	return 0


func _ai_stall_threshold() -> int:
	if typeof(WarStateDomain) != TYPE_NIL:
		return maxi(1, int(WarStateDomain.rules().get("ai_attack_stall_days", 90)))
	return 90


func _ai_cooldown_days() -> int:
	if typeof(WarStateDomain) != TYPE_NIL:
		return maxi(1, int(WarStateDomain.rules().get("ai_retake_cooldown_days", 7)))
	return 7


func _ensure_stall_row(tag: String, day: int) -> Dictionary:
	if _ai_stall.has(tag) and _ai_stall[tag] is Dictionary:
		return (_ai_stall[tag] as Dictionary)
	var start := day
	if typeof(WarStateDomain) != TYPE_NIL:
		var enemies: Array = WarStateDomain.enemies_of(tag)
		if not enemies.is_empty():
			var key := WarStateDomain.pair_key(tag, str(enemies[0]))
			var wars: Dictionary = {}
			if typeof(GameData) != TYPE_NIL:
				var raw: Variant = GameData.peace_state.get("campaign_wars", {})
				if raw is Dictionary:
					var wv: Variant = (raw as Dictionary).get("wars", {})
					if wv is Dictionary:
						wars = wv
			if wars.has(key) and wars[key] is Dictionary:
				start = int((wars[key] as Dictionary).get("start_day", day))
	var row := {
		"last_progress_day": start,
		"commit_to_id": -1,
		"commit_from_id": -1,
	}
	_ai_stall[tag] = row
	return row


func _ai_stall_days(tag: String) -> int:
	var t := _tag_up(tag)
	if t.is_empty():
		return 0
	var day := _ai_day()
	var row := _ensure_stall_row(t, day)
	return maxi(0, day - int(row.get("last_progress_day", day)))


func _ai_is_stalled(tag: String) -> bool:
	return _ai_stall_days(tag) >= _ai_stall_threshold()


func _ai_refresh_massing_commits(under_ratio_opps: Array, _day_index: int) -> void:
	var by_tag: Dictionary = {}
	for raw in under_ratio_opps:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var opp: Dictionary = raw
		var t := _tag_up(str(opp.get("tag", "")))
		if t.is_empty() or not _ai_is_stalled(t):
			continue
		if not by_tag.has(t):
			by_tag[t] = []
		(by_tag[t] as Array).append(opp)
	for t2 in by_tag.keys():
		var tag := str(t2)
		var day := _ai_day()
		var row := _ensure_stall_row(tag, day)
		var opps: Array = by_tag[tag]
		var keep_id := int(row.get("commit_to_id", -1))
		var keep_from := int(row.get("commit_from_id", -1))
		var still := false
		if keep_id > 0:
			for raw2 in opps:
				var o2: Dictionary = raw2
				if int(o2.get("to_id", -1)) == keep_id:
					still = true
					keep_from = int(o2.get("from_id", keep_from))
					break
		if still:
			row["commit_to_id"] = keep_id
			row["commit_from_id"] = keep_from
			_ai_stall[tag] = row
			continue
		opps.sort_custom(func(a, b):
			var sa := LandBattleAi.score_opportunity(a as Dictionary)
			var sb := LandBattleAi.score_opportunity(b as Dictionary)
			var ds := sb - sa
			if absf(ds) > 0.0001:
				return ds > 0.0
			return int((a as Dictionary).get("to_id", 0)) < int((b as Dictionary).get("to_id", 0))
		)
		var pick: Dictionary = opps[0]
		row["commit_to_id"] = int(pick.get("to_id", -1))
		row["commit_from_id"] = int(pick.get("from_id", -1))
		_ai_stall[tag] = row
	var drop: Array = []
	for t3 in _ai_stall.keys():
		if by_tag.has(t3):
			continue
		if not _ai_is_stalled(str(t3)):
			var r2: Dictionary = _ai_stall[t3]
			if int(r2.get("commit_to_id", -1)) > 0:
				drop.append(str(t3))
	for t4 in drop:
		_ai_drop_commit(str(t4))


func _ai_massing_march_opps(march_opps: Array) -> Array:
	var out: Array = []
	for raw in march_opps:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var opp: Dictionary = raw
		var tag := _tag_up(str(opp.get("tag", "")))
		if not _ai_is_stalled(tag):
			continue
		var row: Dictionary = _ensure_stall_row(tag, _ai_day())
		var dest := int(row.get("commit_from_id", -1))
		var to_id := int(row.get("commit_to_id", -1))
		if dest <= 0 or to_id <= 0:
			continue
		if _friendly_division_count(tag, dest) >= AI_MASSING_STACK:
			continue
		if int(opp.get("dest_id", -1)) != dest:
			continue
		out.append(opp)
	return out


func _ai_drop_commit(tag: String) -> void:
	var t := _tag_up(tag)
	if not _ai_stall.has(t):
		return
	var row: Dictionary = _ai_stall[t]
	row["commit_to_id"] = -1
	row["commit_from_id"] = -1
	_ai_stall[t] = row


func _ai_drop_commit_on_attack(tag: String, to_id: int) -> void:
	var t := _tag_up(tag)
	if not _ai_stall.has(t):
		return
	var row: Dictionary = _ai_stall[t]
	if int(row.get("commit_to_id", -1)) == int(to_id) or int(to_id) > 0:
		_ai_drop_commit(t)


func _ai_drop_commit_if_hex_lost(to_id: int, new_holder: String) -> void:
	var holder := _tag_up(new_holder)
	for t in _ai_stall.keys():
		var row: Dictionary = _ai_stall[t]
		if int(row.get("commit_to_id", -1)) != int(to_id):
			continue
		if _tag_up(str(t)) != holder:
			_ai_drop_commit(str(t))


func _friendly_division_count(tag: String, pid: int) -> int:
	return get_divisions_at_province(pid, tag).size()


func _hex_stays_occupied_after_follow_on(tag: String, pid: int, follow_fid: String) -> bool:
	var t := _tag_up(tag)
	if t.is_empty() or pid <= 0:
		return false
	var skip := follow_fid.strip_edges()
	for row in get_divisions_at_province(pid, t):
		var fid := str(row.get("formation_id", "")).strip_edges()
		if fid.is_empty() or fid == skip:
			continue
		return true
	return false


func retake_cooldown_days_left(pid: int) -> int:
	var key := str(int(pid))
	if pid <= 0 or not _retake_cooldown.has(key):
		return 0
	var until := int(_retake_cooldown[key])
	var left := until - _ai_day()
	if left <= 0:
		_retake_cooldown.erase(key)
		_retake_blocked.erase(key)
		return 0
	return left


func _retake_blocked_for(tag: String, pid: int) -> bool:
	var key := str(int(pid))
	if not _retake_cooldown.has(key):
		return false
	var until := int(_retake_cooldown[key])
	if _ai_day() >= until:
		_retake_cooldown.erase(key)
		_retake_blocked.erase(key)
		return false
	var blocked: Variant = _retake_blocked.get(key, [])
	if not (blocked is Array):
		return false
	return (blocked as Array).has(_tag_up(tag))


func _set_retake_cooldown(pid: int, previous_owner: String, previous_controller: String) -> void:
	if pid <= 0:
		return
	var key := str(int(pid))
	var until := _ai_day() + _ai_cooldown_days()
	_retake_cooldown[key] = until
	var tags: Array = []
	for raw in [previous_owner, previous_controller]:
		var t := _tag_up(str(raw))
		if not t.is_empty() and not tags.has(t):
			tags.append(t)
	_retake_blocked[key] = tags


func _retake_cooldown_until_map() -> Dictionary:
	var out: Dictionary = {}
	for k in _retake_cooldown.keys():
		out[str(k)] = int(_retake_cooldown[k])
	return out


func _load_retake_cooldown(data: Dictionary) -> void:
	var raw: Variant = data.get("retake_cooldown", {})
	if raw is Dictionary:
		for k in (raw as Dictionary).keys():
			_retake_cooldown[str(k)] = int((raw as Dictionary)[k])
	var blocked: Variant = data.get("retake_blocked", {})
	if blocked is Dictionary:
		_retake_blocked = (blocked as Dictionary).duplicate(true)


func _offense_enabled() -> bool:
	return typeof(LandBattleAi) != TYPE_NIL and LandBattleAi.offense_enabled()


func offense_bind_source(preview: Dictionary, listed_from: int) -> int:
	if not _offense_enabled():
		return int(listed_from)
	var actual: int = int(preview.get("from_province_id", listed_from))
	if actual <= 0:
		return int(listed_from)
	return actual


func _offense_is_human(tag: String) -> bool:
	var t := _tag_up(tag)
	if t.is_empty() or typeof(SessionPlayers) == TYPE_NIL:
		return false
	for slot in SessionPlayers.slots:
		if not (slot is Dictionary):
			continue
		var row: Dictionary = slot
		if str(row.get("control", "")).strip_edges().to_lower() != "human":
			continue
		if _tag_up(str(row.get("tag", ""))) == t:
			return true
	return false


func _offense_is_sea(pid: int) -> bool:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return false
	var province: Province = MapManager.get_province(pid)
	return province != null and bool(province.is_sea)


func _offense_border_targets(tag: String) -> Array:
	var day := _ai_day()
	if _offense_cache_day != day:
		_offense_border_cache = {}
		_offense_cache_day = day
	if _offense_border_cache.has(tag):
		return _offense_border_cache[tag]
	var by_foe: Dictionary = {}
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("collect_offense_border_by_foe"):
		var collected: Variant = MapManager.collect_offense_border_by_foe(tag, 2400, 24)
		if collected is Dictionary:
			by_foe = collected
	var prepared: Dictionary = {}
	for foe_v in by_foe.keys():
		var raw_rows: Variant = by_foe[foe_v]
		if not (raw_rows is Array):
			continue
		var rows: Array = []
		for row_v in raw_rows:
			if not (row_v is Dictionary):
				continue
			var row: Dictionary = (row_v as Dictionary).duplicate()
			var from_id := int(row.get("from_province_id", -1))
			row["has_division"] = not get_divisions_at_province(from_id, tag).is_empty()
			rows.append(row)
		rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
			var da: int = 1 if bool(a.get("has_division", false)) else 0
			var db: int = 1 if bool(b.get("has_division", false)) else 0
			if da != db:
				return da > db
			return int(a.get("province_id", 0)) < int(b.get("province_id", 0))
		)
		prepared[str(foe_v)] = rows
	var live: Array = LandBattleAi.offense_rotate_rows(prepared, 64)
	var seeds: Array = []
	if live.is_empty():
		seeds = _ai_border_targets(tag)
	var merged: Array = LandBattleAi.offense_merge_seeds(live, seeds)
	_offense_border_cache[tag] = merged
	return merged


func apply_ai_offense_command(cmd: Dictionary) -> Dictionary:
	if not _offense_enabled():
		return {"ok": false, "applied": false, "reason": "offense_off"}
	var targets: Dictionary = {}
	if cmd.get("targets") is Dictionary:
		targets = cmd.get("targets")
	var who := _tag_up(str(cmd.get("who", "")))
	if who.is_empty():
		who = _tag_up(str(targets.get("tag", "")))
	if who.is_empty():
		return {"ok": false, "applied": false, "reason": "no who"}
	if _offense_is_human(who):
		return {"ok": false, "applied": false, "reason": "human"}
	var action := str(cmd.get("action", "")).strip_edges().to_lower()
	if action == "cover":
		var cover_dest := int(targets.get("dest_id", -1))
		if _offense_is_sea(cover_dest):
			return {"ok": false, "applied": false, "reason": "sea"}
		return _offense_apply_cover(who, targets, int(cmd.get("day", _ai_day())))
	if action == "march":
		var dest := int(targets.get("dest_id", -1))
		if _offense_is_sea(dest):
			return {"ok": false, "applied": false, "reason": "sea"}
		return _offense_apply_march(who, targets)
	if action == "attack":
		var to_id := int(targets.get("to_id", -1))
		var from_id := int(targets.get("from_id", -1))
		if _offense_is_sea(to_id) or _offense_is_sea(from_id):
			return {"ok": false, "applied": false, "reason": "sea"}
		var fid := str(targets.get("formation_id", "")).strip_edges()
		var opened: Dictionary = start_land_battle(who, to_id, from_id, fid)
		var siege_v: Variant = opened.get("siege", {})
		var siege: Dictionary = siege_v if siege_v is Dictionary else {}
		var success := bool(opened.get("success", false))
		return {
			"ok": success,
			"applied": success,
			"reason": str(opened.get("reason", "")),
			"result": opened,
			"siege": siege,
			"captured": bool(siege.get("captured", false)) or bool(opened.get("light_capture", false)),
			"success": success,
			"opened": bool(opened.get("opened", false)),
		}
	return {"ok": false, "applied": false, "reason": "unknown"}


func _offense_apply_march(actor: String, targets: Dictionary) -> Dictionary:
	var fid := str(targets.get("formation_id", "")).strip_edges()
	var dest := int(targets.get("dest_id", -1))
	if fid.is_empty() or dest <= 0:
		return {"ok": false, "applied": false, "reason": "bad target"}
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formation"):
		return {"ok": false, "applied": false, "reason": "no leaders"}
	var form: Formation = LeaderManager.get_formation(fid)
	if form == null:
		return {"ok": false, "applied": false, "reason": "no formation"}
	if _tag_up(str(form.country_tag)) != actor:
		return {"ok": false, "applied": false, "reason": "owner"}
	if "is_in_combat" in form and bool(form.is_in_combat):
		return {"ok": false, "applied": false, "reason": "in combat"}
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return {"ok": false, "applied": false, "reason": "no map"}
	var dest_p: Province = MapManager.get_province(dest)
	if dest_p == null or bool(dest_p.is_sea):
		return {"ok": false, "applied": false, "reason": "sea"}
	if _province_controller_tag(dest_p) != actor:
		return {"ok": false, "applied": false, "reason": "not own land"}
	if typeof(FormationMovement) == TYPE_NIL:
		return {"ok": false, "applied": false, "reason": "no movement"}
	var enq: Dictionary = FormationMovement.enqueue_own_land_march(fid, dest, actor)
	var ok := bool(enq.get("ok", false))
	return {"ok": ok, "applied": ok, "reason": str(enq.get("reason", "")), "result": enq}


func _offense_clear_state() -> void:
	_ai_offense = {}
	_offense_border_cache = {}
	_offense_cache_day = -1


func clear_ai_offense_for_new_campaign() -> void:
	_offense_clear_state()


func offense_state() -> Dictionary:
	return _ai_offense.duplicate(true)


func _offense_bucket(key: String) -> Dictionary:
	var raw: Variant = _ai_offense.get(key, {})
	var bucket: Dictionary = raw if raw is Dictionary else {}
	_ai_offense[key] = bucket
	return bucket


func _offense_key(tag: String, foe: String) -> String:
	return "%s|%s" % [_tag_up(tag), _tag_up(foe)]


func offense_seed_front(tag: String, foe: String, last_progress_day: int) -> void:
	if not _offense_enabled():
		return
	var fronts: Dictionary = _offense_bucket("fronts")
	fronts[_offense_key(tag, foe)] = {"last_progress_day": int(last_progress_day)}


func offense_seed_group(tag: String, foe: String, stage: int, target: int, fids: Array, day: int) -> void:
	if not _offense_enabled():
		return
	var ids: Array[String] = []
	for fid_v in fids:
		var fid := str(fid_v).strip_edges()
		if not fid.is_empty():
			ids.append(fid)
	ids.sort()
	var groups: Dictionary = _offense_bucket("groups")
	groups[_offense_key(tag, foe)] = {
		"tag": _tag_up(tag),
		"foe": _tag_up(foe),
		"stage": int(stage),
		"target": int(target),
		"fids": ids,
		"started_day": int(day),
		"last_improve_day": int(day),
		"last_ratio": 0.0,
	}


func offense_seed_cover_lock(fid: String, from_pid: int, to_pid: int, day: int) -> void:
	if not _offense_enabled():
		return
	var locks: Dictionary = _offense_bucket("cover_locks")
	locks[fid.strip_edges()] = {
		"from": int(from_pid),
		"to": int(to_pid),
		"until": int(day) + 4,
	}


func _offense_pair_start(tag: String, foe: String, day: int) -> int:
	var start := int(day)
	if typeof(WarStateDomain) == TYPE_NIL or typeof(GameData) == TYPE_NIL:
		return start
	var key := str(WarStateDomain.pair_key(tag, foe))
	var raw: Variant = GameData.peace_state.get("campaign_wars", {})
	if not (raw is Dictionary):
		return start
	var wars_v: Variant = (raw as Dictionary).get("wars", {})
	if not (wars_v is Dictionary):
		return start
	var wars: Dictionary = wars_v
	if wars.has(key) and wars[key] is Dictionary:
		start = int((wars[key] as Dictionary).get("start_day", day))
	return start


func _offense_ensure_front(tag: String, foe: String) -> void:
	var key := _offense_key(tag, foe)
	var fronts: Dictionary = _offense_bucket("fronts")
	if fronts.has(key) and fronts[key] is Dictionary:
		return
	var day := _ai_day()
	fronts[key] = {"last_progress_day": _offense_pair_start(_tag_up(tag), _tag_up(foe), day)}


func offense_front_stall_days(tag: String, foe: String) -> int:
	if not _offense_enabled():
		return 0
	_offense_ensure_front(tag, foe)
	var fronts: Dictionary = _offense_bucket("fronts")
	var row_v: Variant = fronts.get(_offense_key(tag, foe), {})
	var row: Dictionary = row_v if row_v is Dictionary else {}
	return maxi(0, _ai_day() - int(row.get("last_progress_day", _ai_day())))


func offense_front_ratio(tag: String, foe: String) -> float:
	if typeof(LandBattleAi) == TYPE_NIL:
		return 1.5
	return LandBattleAi.offense_ratio_for_stall_days(offense_front_stall_days(tag, foe))


func offense_note_control(winner: String, loser: String) -> void:
	if not _offense_enabled():
		return
	var a := _tag_up(winner)
	var b := _tag_up(loser)
	if a.is_empty() or b.is_empty():
		return
	var day := _ai_day()
	var fronts: Dictionary = _offense_bucket("fronts")
	for key in [_offense_key(a, b), _offense_key(b, a)]:
		var row: Dictionary = {}
		if fronts.has(key) and fronts[key] is Dictionary:
			row = fronts[key]
		row["last_progress_day"] = day
		fronts[key] = row


func _offense_fid_in_group(fid: String, skip_key: String = "") -> bool:
	var groups_v: Variant = _ai_offense.get("groups", {})
	if not (groups_v is Dictionary):
		return false
	var groups: Dictionary = groups_v
	for key_v in groups.keys():
		if str(key_v) == skip_key:
			continue
		var group_v: Variant = groups[key_v]
		if not (group_v is Dictionary):
			continue
		var ids_v: Variant = (group_v as Dictionary).get("fids", [])
		if ids_v is Array and (ids_v as Array).has(fid):
			return true
	return false


func _offense_province_threatened(tag: String, pid: int) -> bool:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL:
		return false
	for nid_v in MapManager.get_adjacent_provinces(pid, true):
		var province: Province = MapManager.get_province(int(nid_v)) if MapManager.has_method("get_province") else null
		if province == null or bool(province.is_sea):
			continue
		var owner := _province_controller_tag(province)
		if owner.is_empty() or owner == tag:
			continue
		if not get_divisions_at_province(int(nid_v), owner).is_empty():
			return true
	return false


func _offense_adjacent_enemy_land(tag: String, pid: int) -> bool:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL:
		return false
	for nid_v in MapManager.get_adjacent_provinces(pid, true):
		var province: Province = MapManager.get_province(int(nid_v)) if MapManager.has_method("get_province") else null
		if province == null or bool(province.is_sea):
			continue
		var owner := _province_controller_tag(province)
		if not owner.is_empty() and owner != tag:
			return true
	return false


func _offense_pull_context(tag: String, fid: String, station: int, skip_key: String) -> Dictionary:
	var siege := false
	var siege_v: Variant = _empty_hex_siege.get(tag, {})
	if siege_v is Dictionary:
		var siege_row: Dictionary = siege_v
		siege = str(siege_row.get("fid", "")) == fid or int(siege_row.get("from_id", -1)) == station
	var fighting := false
	var marching := false
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formation"):
		var form: Formation = LeaderManager.get_formation(fid)
		if form != null and "is_in_combat" in form:
			fighting = bool(form.is_in_combat)
	if typeof(FormationMovement) != TYPE_NIL and FormationMovement.has_march(fid):
		marching = true
	return {
		"n_at_station": get_divisions_at_province(station, tag).size(),
		"threatened": _offense_province_threatened(tag, station),
		"capital": _capital_pid_for_tag(tag) == station and station > 0,
		"siege": siege,
		"reserved_elsewhere": _offense_fid_in_group(fid, skip_key),
		"in_combat": fighting,
		"marching": marching,
	}


func _offense_march_budget(day: int) -> int:
	if int(_ai_offense.get("marches_day", -99999)) != int(day):
		_ai_offense["marches_day"] = int(day)
		_ai_offense["marches_n"] = 0
	return maxi(0, 2 - int(_ai_offense.get("marches_n", 0)))


func offense_form_group_for_edge(tag: String, foe: String, stage: int, target: int, day: int) -> Dictionary:
	if not _offense_enabled():
		return {"ok": false, "reason": "offense_off", "group": {}}
	var t := _tag_up(tag)
	var f := _tag_up(foe)
	var key := _offense_key(t, f)
	var groups: Dictionary = _offense_bucket("groups")
	var existing_v: Variant = groups.get(key, {})
	var existing: Dictionary = existing_v if existing_v is Dictionary else {}
	var use_stage := int(stage)
	var use_target := int(target)
	var started := int(day)
	var last_improve := int(day)
	var last_ratio := 0.0
	if not existing.is_empty():
		var age := int(day) - int(existing.get("last_improve_day", day))
		if age < 10 or (int(existing.get("stage", -1)) == use_stage and int(existing.get("target", -1)) == use_target):
			use_stage = int(existing.get("stage", use_stage))
			use_target = int(existing.get("target", use_target))
			started = int(existing.get("started_day", day))
			last_improve = int(existing.get("last_improve_day", day))
			last_ratio = float(existing.get("last_ratio", 0.0))
	var present: Array[String] = []
	for row_v in get_divisions_at_province(use_stage, t):
		var present_fid := str(row_v.get("formation_id", "")).strip_edges()
		if not present_fid.is_empty():
			present.append(present_fid)
	present.sort()
	var powers: Dictionary = _ai_front_powers(t, use_stage, f, use_target)
	var att := float(powers.get("attacker_power", 0.0))
	var def_p := float(powers.get("defender_power", 0.0))
	var ratio := 0.0 if def_p <= 1.0 else att / def_p
	var need: float = offense_front_ratio(t, f)
	var unit_p := att if present.size() <= 1 else att / float(present.size())
	var next_ratio := ratio
	if def_p > 1.0:
		next_ratio = (att + unit_p) / def_p
	var fids: Array[String] = []
	for present_id in present:
		fids.append(present_id)
	var marched := 0
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formations_for_country") and typeof(LandBattleAi) != TYPE_NIL:
		var extras: Array[String] = []
		for form in LeaderManager.get_formations_for_country(t):
			if form == null:
				continue
			var extra := str(form.formation_id) if "formation_id" in form else ""
			if extra.is_empty() or fids.has(extra):
				continue
			var ftype := str(form.formation_type) if "formation_type" in form else ""
			if ftype != Formation.TYPE_DIVISION:
				continue
			extras.append(extra)
		extras.sort()
		for extra_fid in extras:
			if _offense_march_budget(day) <= 0:
				break
			if not LandBattleAi.offense_should_add_unit(fids.size(), ratio, need, next_ratio):
				break
			var form2: Formation = LeaderManager.get_formation(extra_fid)
			if form2 == null:
				continue
			var station := int(form2.stationed_province_id) if "stationed_province_id" in form2 else -1
			if station <= 0 or station == use_stage:
				continue
			var ctx: Dictionary = _offense_pull_context(t, extra_fid, station, key)
			if not LandBattleAi.offense_may_pull_unit(ctx):
				continue
			var moved: Dictionary = apply_ai_offense_command({
				"who": t,
				"action": "march",
				"targets": {"tag": t, "formation_id": extra_fid, "dest_id": use_stage},
				"day": int(day),
			})
			if not bool(moved.get("ok", false)):
				continue
			fids.append(extra_fid)
			marched += 1
			_ai_offense["marches_n"] = int(_ai_offense.get("marches_n", 0)) + 1
			if def_p <= 1.0:
				ratio = next_ratio
			else:
				var att_now := att + unit_p * float(fids.size() - present.size())
				ratio = att_now / def_p
				next_ratio = (att_now + unit_p) / def_p
	if ratio > last_ratio + 0.01:
		last_improve = int(day)
		last_ratio = ratio
	var group := {
		"tag": t,
		"foe": f,
		"stage": use_stage,
		"target": use_target,
		"fids": fids,
		"started_day": started,
		"last_improve_day": last_improve,
		"last_ratio": last_ratio,
	}
	groups[key] = group
	var ready := def_p <= 1.0 or att + 0.0001 >= def_p * need
	return {"ok": true, "group": group.duplicate(true), "marched": marched, "ready": ready, "need": need}


func _offense_refresh_groups(under_ratio_opps: Array, opportunities: Array, day: int) -> void:
	var by_key: Dictionary = {}
	for raw in under_ratio_opps:
		if not (raw is Dictionary):
			continue
		var opp: Dictionary = raw
		var key := _offense_key(str(opp.get("tag", "")), str(opp.get("defender_tag", "")))
		if key.begins_with("|") or key.ends_with("|"):
			continue
		if not by_key.has(key):
			by_key[key] = []
		(by_key[key] as Array).append(opp)
	var keys: Array = by_key.keys()
	keys.sort()
	for key_v in keys:
		var key := str(key_v)
		var parts: PackedStringArray = key.split("|")
		if parts.size() < 2:
			continue
		if offense_front_stall_days(parts[0], parts[1]) < 7:
			continue
		var edges: Array = by_key[key]
		edges.sort_custom(func(a: Variant, b: Variant) -> bool:
			var ad: Dictionary = a if a is Dictionary else {}
			var bd: Dictionary = b if b is Dictionary else {}
			var ashort := _offense_units_short(ad)
			var bshort := _offense_units_short(bd)
			if ashort != bshort:
				return ashort < bshort
			return int(ad.get("to_id", 0)) < int(bd.get("to_id", 0))
		)
		if edges.is_empty() or not (edges[0] is Dictionary):
			continue
		var pick: Dictionary = edges[0]
		var formed: Dictionary = offense_form_group_for_edge(
			str(pick.get("tag", "")),
			str(pick.get("defender_tag", "")),
			int(pick.get("from_id", -1)),
			int(pick.get("to_id", -1)),
			day,
		)
		if not bool(formed.get("ready", false)):
			continue
		var group_v: Variant = formed.get("group", {})
		if not (group_v is Dictionary):
			continue
		var group: Dictionary = group_v
		var stage := int(group.get("stage", -1))
		var target := int(group.get("target", -1))
		var already := false
		for have_v in opportunities:
			if have_v is Dictionary and int((have_v as Dictionary).get("to_id", -1)) == target and int((have_v as Dictionary).get("from_id", -1)) == stage:
				already = true
				break
		if already or stage <= 0 or target <= 0:
			continue
		var ids_v: Variant = group.get("fids", [])
		var fid := ""
		if ids_v is Array and not (ids_v as Array).is_empty():
			fid = str((ids_v as Array)[0])
		var side: Dictionary = _ai_front_powers(str(group.get("tag", "")), stage, str(group.get("foe", "")), target)
		opportunities.append({
			"tag": str(group.get("tag", "")),
			"from_id": stage,
			"to_id": target,
			"defender_tag": str(group.get("foe", "")),
			"formation_id": fid,
			"has_formation": not fid.is_empty(),
			"defender_power": float(side.get("defender_power", 80.0)),
			"attacker_power": float(side.get("attacker_power", 0.0)),
			"empty_hex": bool(side.get("empty_hex", false)),
			"min_ratio": float(formed.get("need", 1.5)),
			"offense_group": true,
		})


func _offense_units_short(opp: Dictionary) -> int:
	var att := float(opp.get("attacker_power", 0.0))
	var def_p := float(opp.get("defender_power", 0.0))
	var need := float(opp.get("min_ratio", 1.5))
	if def_p <= 1.0 or att + 0.0001 >= def_p * maxf(need, 1.0):
		return 0
	var unit := att if att > 0.01 else 1.0
	return int(ceil((def_p * maxf(need, 1.0) - att) / unit))


func _offense_any_group_forming() -> bool:
	var groups_v: Variant = _ai_offense.get("groups", {})
	if not (groups_v is Dictionary):
		return false
	var groups: Dictionary = groups_v
	for key_v in groups.keys():
		var group_v: Variant = groups[key_v]
		if not (group_v is Dictionary):
			continue
		var group: Dictionary = group_v
		var side: Dictionary = _ai_front_powers(
			str(group.get("tag", "")),
			int(group.get("stage", -1)),
			str(group.get("foe", "")),
			int(group.get("target", -1)),
		)
		var att := float(side.get("attacker_power", 0.0))
		var def_p := float(side.get("defender_power", 0.0))
		var need: float = offense_front_ratio(str(group.get("tag", "")), str(group.get("foe", "")))
		if def_p > 1.0 and att + 0.0001 < def_p * need:
			return true
	return false


func offense_cover_skips(fid: String, dest_pid: int, day: int) -> bool:
	var clean := fid.strip_edges()
	if clean.is_empty():
		return false
	if _offense_fid_in_group(clean):
		return true
	var locks_v: Variant = _ai_offense.get("cover_locks", {})
	if not (locks_v is Dictionary):
		return false
	var row_v: Variant = (locks_v as Dictionary).get(clean, {})
	if not (row_v is Dictionary):
		return false
	var row: Dictionary = row_v
	if row.is_empty():
		return false
	if int(day) >= int(row.get("until", 0)):
		return false
	return int(dest_pid) == int(row.get("from", -2))


func _offense_cover_hole(pool: Array, hole: int, tag: String, friendly: Dictionary, result: Dictionary) -> bool:
	var best := -1
	var best_rear := false
	var best_sid := 2147483647
	var best_fid := ""
	var day := _ai_day()
	for i in pool.size():
		var spare: Variant = pool[i]
		if spare == null:
			continue
		var fid := str(spare.formation_id) if "formation_id" in spare else ""
		var sid := int(spare.stationed_province_id) if "stationed_province_id" in spare else -1
		if fid.is_empty() or offense_cover_skips(fid, hole, day):
			continue
		var rear := not _offense_adjacent_enemy_land(tag, sid)
		var better := false
		if best < 0:
			better = true
		elif rear != best_rear:
			better = rear
		elif sid < best_sid or (sid == best_sid and fid < best_fid):
			better = true
		if better:
			best = i
			best_rear = rear
			best_sid = sid
			best_fid = fid
	if best < 0:
		if _raise_garrison_at(tag, hole):
			friendly[hole] = true
			result["raised"] = int(result["raised"]) + 1
		return true
	var chosen: Variant = pool[best]
	var from_pid := int(chosen.stationed_province_id) if "stationed_province_id" in chosen else -1
	var chosen_fid := str(chosen.formation_id) if "formation_id" in chosen else ""
	var applied: Dictionary = apply_ai_offense_command({
		"who": tag,
		"action": "cover",
		"targets": {"tag": tag, "formation_id": chosen_fid, "dest_id": hole, "from_id": from_pid},
		"day": day,
	})
	if bool(applied.get("ok", false)):
		pool.remove_at(best)
		friendly[hole] = true
		result["moved"] = int(result["moved"]) + 1
		print("GARRISON_COVER move %s %d -> %d" % [chosen_fid, from_pid, hole])
		return true
	if _raise_garrison_at(tag, hole):
		friendly[hole] = true
		result["raised"] = int(result["raised"]) + 1
	return true


func _offense_apply_cover(actor: String, targets: Dictionary, day: int) -> Dictionary:
	var fid := str(targets.get("formation_id", "")).strip_edges()
	var dest := int(targets.get("dest_id", -1))
	if fid.is_empty() or dest <= 0:
		return {"ok": false, "applied": false, "reason": "bad target"}
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formation"):
		return {"ok": false, "applied": false, "reason": "no leaders"}
	var form: Formation = LeaderManager.get_formation(fid)
	if form == null:
		return {"ok": false, "applied": false, "reason": "no formation"}
	if _tag_up(str(form.country_tag)) != actor:
		return {"ok": false, "applied": false, "reason": "owner"}
	if "is_in_combat" in form and bool(form.is_in_combat):
		return {"ok": false, "applied": false, "reason": "in combat"}
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return {"ok": false, "applied": false, "reason": "no map"}
	var dest_p: Province = MapManager.get_province(dest)
	if dest_p == null or bool(dest_p.is_sea):
		return {"ok": false, "applied": false, "reason": "sea"}
	if _province_controller_tag(dest_p) != actor:
		return {"ok": false, "applied": false, "reason": "not own land"}
	var from_pid := int(form.stationed_province_id) if "stationed_province_id" in form else int(targets.get("from_id", -1))
	form.stationed_province_id = dest
	_note_garrison_station(fid, actor, dest)
	var locks: Dictionary = _offense_bucket("cover_locks")
	locks[fid] = {"from": from_pid, "to": dest, "until": int(day) + 4}
	return {"ok": true, "applied": true, "reason": ""}


func _offense_release_finished(battle: Dictionary) -> void:
	if not _offense_enabled():
		return
	var skip := str(battle.get("id", ""))
	var fids: Array = []
	for fid_v in _fid_list(battle, "att_fids", "att_fid"):
		fids.append(str(fid_v))
	for fid_v2 in _fid_list(battle, "def_fids", "def_fid"):
		fids.append(str(fid_v2))
	for fid_v3 in fids:
		var fid := str(fid_v3)
		if _offense_fid_in_other_battle(fid, skip):
			_set_formation_in_combat(fid, true)
		else:
			_set_formation_in_combat(fid, false)


func _offense_fid_in_other_battle(fid: String, skip_id: String) -> bool:
	for raw in _open_land_battles:
		if not (raw is Dictionary):
			continue
		var battle: Dictionary = raw
		if str(battle.get("id", "")) == skip_id:
			continue
		if _fid_list(battle, "att_fids", "att_fid").has(fid) or _fid_list(battle, "def_fids", "def_fid").has(fid):
			return true
	return false



func offense_note_follow_on(tag: String, from_pid: int, to_pid: int, fid: String, foe: String, day: int) -> void:
	if not _offense_enabled():
		return
	var rows: Array = _offense_follow_rows()
	rows.append({
		"tag": _tag_up(tag),
		"from_id": int(from_pid),
		"to_id": int(to_pid),
		"fid": fid.strip_edges(),
		"foe": _tag_up(foe),
		"day": int(day),
	})
	_ai_offense["follow_ons"] = rows


func offense_active_follow_ons(day: int) -> Array:
	var rows: Array = _offense_follow_rows()
	var live: Array = []
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if int(day) - int(row.get("day", day)) > 4:
			continue
		live.append(row.duplicate(true))
	_ai_offense["follow_ons"] = live
	return live


func _offense_follow_rows() -> Array:
	var raw: Variant = _ai_offense.get("follow_ons", [])
	if raw is Array:
		return (raw as Array).duplicate(true)
	return []


func _offense_rescue_blocked_follow(follow: Dictionary, player_tag: String) -> void:
	if not _offense_enabled() or typeof(LandBattleAi) == TYPE_NIL:
		return
	if int(follow.get("started_n", 0)) > 0:
		return
	if str(follow.get("reason", "")) != "garrison":
		return
	var aar: Dictionary = peek_last_land_aar()
	if aar.is_empty():
		return
	var tag := _tag_up(str(aar.get("tag", aar.get("att_tag", ""))))
	if tag.is_empty() or tag == _tag_up(player_tag) or _offense_is_human(tag):
		return
	var held := int(aar.get("from_id", aar.get("stage", 0)))
	var next_pid := int(aar.get("next_pid", 0))
	var follow_fid := str(aar.get("fid", aar.get("formation_id", aar.get("att_fid", "")))).strip_edges()
	var foe := _tag_up(str(aar.get("defender_tag", aar.get("def_tag", ""))))
	var day := _ai_day()
	if next_pid > 0 and not _offense_is_sea(next_pid) and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formations_for_country"):
		var staged: Array[String] = []
		for form in LeaderManager.get_formations_for_country(tag):
			if form == null:
				continue
			var fid := str(form.formation_id) if "formation_id" in form else ""
			var ftype := str(form.formation_type) if "formation_type" in form else ""
			if fid.is_empty() or fid == follow_fid or ftype != Formation.TYPE_DIVISION:
				continue
			var station := int(form.stationed_province_id) if "stationed_province_id" in form else -1
			if station <= 0 or not _provinces_adjacent(station, next_pid):
				continue
			staged.append(fid)
		staged.sort()
		var need: float = offense_front_ratio(tag, foe)
		for alt in staged:
			var form_alt: Formation = LeaderManager.get_formation(alt)
			if form_alt == null:
				continue
			var station_alt := int(form_alt.stationed_province_id) if "stationed_province_id" in form_alt else -1
			var ctx: Dictionary = _offense_pull_context(tag, alt, station_alt, "")
			if not LandBattleAi.offense_may_pull_unit(ctx):
				continue
			var side: Dictionary = _ai_front_powers(tag, station_alt, foe, next_pid)
			var empty_hex := bool(side.get("empty_hex", false))
			var att := float(side.get("attacker_power", 0.0))
			var def_p := float(side.get("defender_power", 0.0))
			var ratio_ok := empty_hex or def_p <= 1.0 or att + 0.0001 >= def_p * maxf(need, 1.0)
			if not ratio_ok:
				continue
			if empty_hex and not bool(light_capture_allowed(tag, station_alt, next_pid, alt).get("ok", false)):
				continue
			var opened: Dictionary = apply_ai_offense_command({
				"who": tag,
				"action": "attack",
				"targets": {"tag": tag, "to_id": next_pid, "from_id": station_alt, "formation_id": alt},
				"day": day,
			})
			if bool(opened.get("ok", false)):
				offense_note_follow_on(tag, station_alt, next_pid, alt, foe, day)
				return
	if held <= 0 or typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
		return
	var reserves: Array[String] = []
	for form2 in LeaderManager.get_formations_for_country(tag):
		if form2 == null:
			continue
		var rid := str(form2.formation_id) if "formation_id" in form2 else ""
		var rtype := str(form2.formation_type) if "formation_type" in form2 else ""
		if rid.is_empty() or rid == follow_fid or rtype != Formation.TYPE_DIVISION:
			continue
		var rstation := int(form2.stationed_province_id) if "stationed_province_id" in form2 else -1
		if rstation <= 0 or rstation == held or not _provinces_adjacent(rstation, held):
			continue
		reserves.append(rid)
	reserves.sort()
	for reserve_fid in reserves:
		var reserve: Formation = LeaderManager.get_formation(reserve_fid)
		if reserve == null:
			continue
		var from_station := int(reserve.stationed_province_id) if "stationed_province_id" in reserve else -1
		var pull: Dictionary = _offense_pull_context(tag, reserve_fid, from_station, "")
		if not LandBattleAi.offense_may_pull_unit(pull):
			continue
		var moved: Dictionary = apply_ai_offense_command({
			"who": tag,
			"action": "march",
			"targets": {"tag": tag, "formation_id": reserve_fid, "dest_id": held},
			"day": day,
		})
		if bool(moved.get("ok", false)):
			offense_note_follow_on(tag, from_station, held, reserve_fid, foe, day)
			return


func _offense_release_capture(to_id: int, from_id: int) -> void:
	if not _offense_enabled():
		return
	for raw in _open_land_battles:
		if not (raw is Dictionary):
			continue
		var battle: Dictionary = raw
		if int(battle.get("to_id", -1)) == to_id and int(battle.get("from_id", -1)) == from_id:
			_offense_release_finished(battle)
			return

## Prints only. Does not create a stall row and does not touch RNG.
func _ai_diag_candidate(diag_on: bool, row: Dictionary) -> void:
	if not diag_on or typeof(LandBattleAi) == TYPE_NIL:
		return
	if not row.has("day"):
		row["day"] = _ai_day()
	if not row.has("stall"):
		row["stall"] = _ai_stall_days_readonly(str(row.get("tag", "")))
	print(LandBattleAi.ai_candidate_diag_line(row))


func _ai_stall_days_readonly(tag: String) -> int:
	var t := _tag_up(tag)
	if t.is_empty() or not _ai_stall.has(t) or not (_ai_stall[t] is Dictionary):
		return 0
	var row: Dictionary = _ai_stall[t]
	return maxi(0, _ai_day() - int(row.get("last_progress_day", _ai_day())))


func _ai_diag_open_flags(combat_fids: Array) -> void:
	var open_set: Dictionary = {}
	var combat_parts: PackedStringArray = PackedStringArray()
	for fid_v in combat_fids:
		var fid := str(fid_v)
		open_set[fid] = true
		combat_parts.append(fid)
	var stuck: PackedStringArray = PackedStringArray()
	var all_v: Variant = null
	if typeof(LeaderManager) != TYPE_NIL:
		all_v = LeaderManager.get("formations")
	if all_v is Dictionary:
		var all: Dictionary = all_v
		for fid_key in all.keys():
			var form: Variant = all[fid_key]
			if not (form is Object):
				continue
			var form_obj: Object = form
			if not bool(form_obj.get("is_in_combat")):
				continue
			var sfid: String = str(fid_key)
			if open_set.has(sfid):
				continue
			stuck.append(sfid)
	print(
		"EOA_AI_DIAG_FLAG day=%d open_battles=%d combat_fids=%s stuck_fids=%s"
		% [_ai_day(), _open_land_battles.size(), ",".join(combat_parts), ",".join(stuck)]
	)


func _ai_diag_march_line(row: Dictionary, phase: String, to_id: int) -> void:
	var eta_s: String = ""
	if phase == "in_flight" and typeof(FormationMovement) != TYPE_NIL:
		eta_s = str(FormationMovement.remaining_eta_days(row))
	elif row.has("eta_days"):
		eta_s = str(row.get("eta_days", ""))
	var dest := int(row.get("dest_id", row.get("to_id", -1)))
	print(
		"EOA_AI_DIAG_MARCH day=%d tag=%s fid=%s from=%d dest=%d to=%d eta=%s phase=%s"
		% [
			_ai_day(),
			str(row.get("tag", row.get("country_tag", ""))),
			str(row.get("formation_id", "")),
			int(row.get("from_id", -1)),
			dest,
			int(to_id),
			eta_s,
			phase,
		]
	)


func _ai_diag_planner_discards(opportunities: Array, plan: Dictionary, player_tag: String) -> void:
	if typeof(LandBattleAi) == TYPE_NIL:
		return
	var picked: Dictionary = {}
	for raw_pick in plan.get("picks", []):
		if typeof(raw_pick) != TYPE_DICTIONARY:
			continue
		var pick: Dictionary = raw_pick
		picked[_ai_diag_opp_key(pick)] = true
	for raw_opp in opportunities:
		if typeof(raw_opp) != TYPE_DICTIONARY:
			continue
		var opp: Dictionary = raw_opp
		if picked.has(_ai_diag_opp_key(opp)):
			continue
		var row: Dictionary = opp.duplicate()
		row["score"] = LandBattleAi.score_opportunity(row, player_tag)
		var reason: String = "score_discard"
		if LandBattleAi.should_initiate(row, player_tag, 0):
			reason = "planner_cap"
		var att_p: float = float(row.get("attacker_power", 0.0))
		var def_p: float = float(row.get("defender_power", 0.0))
		var ratio: float = 0.0
		if def_p > 0.0:
			ratio = att_p / def_p
		_ai_diag_candidate(true, {
			"tag": str(row.get("tag", "")),
			"to": int(row.get("to_id", 0)),
			"from_orig": int(row.get("from_id", 0)),
			"from_actual": int(row.get("from_id", 0)),
			"fids": [str(row.get("formation_id", ""))],
			"att_p": att_p,
			"def_p": def_p,
			"ratio": ratio,
			"need": float(row.get("min_ratio", LandBattleAi.MIN_ATTACK_STRENGTH_RATIO)),
			"reason": reason,
			"score": float(row.get("score", 0.0)),
		})


func _ai_diag_opp_key(row: Dictionary) -> String:
	return "%s|%d|%d|%s" % [
		str(row.get("tag", "")),
		int(row.get("from_id", -1)),
		int(row.get("to_id", -1)),
		str(row.get("formation_id", "")),
	]


func _bump_attack_reject(reason: String) -> void:
	var key := reason.strip_edges()
	if key.is_empty():
		return
	_attack_reject[key] = int(_attack_reject.get(key, 0)) + 1
	if OS.get_environment(REJECT_LOG_ENV).strip_edges() == "1":
		print("EOA_AI_REJECT attack %s n=%d" % [key, int(_attack_reject[key])])


func _write_land_supply_stamps(battle: Dictionary, att_sup: Dictionary, def_sup: Dictionary) -> void:
	battle["supply_att"] = float(att_sup.get("supply", 1.0))
	battle["supply_def"] = float(def_sup.get("supply", 1.0))
	battle["enc_att"] = bool(att_sup.get("encircled", false))
	battle["enc_def"] = bool(def_sup.get("encircled", false))
	battle["pocket_att"] = bool(att_sup.get("pocket", false))
	battle["pocket_def"] = bool(def_sup.get("pocket", false))
	_stamp_side_supply_plain(battle, "att_fids", "att_fid", att_sup)
	_stamp_side_supply_plain(battle, "def_fids", "def_fid", def_sup)


func _resolve_ground_hard(battle: Dictionary, to_id: int) -> bool:
	var ground_hard := bool(battle.get("ground_hard", false))
	if not battle.has("ground_hard"):
		var tgt: Province = MapManager.get_province(to_id) if typeof(MapManager) != TYPE_NIL else null
		ground_hard = _target_is_ground_hard(tgt, to_id)
		battle["ground_hard"] = ground_hard
	return ground_hard


func _rules_tick_inputs(
	battle: Dictionary,
	from_id: int,
	to_id: int,
	att_p: float,
	def_p: float,
	plan: float,
	trench: float,
	att_sup: Dictionary,
	def_sup: Dictionary,
	stance: String,
	ground_hard: bool,
	first_day: bool,
) -> Dictionary:
	var rhine_kind := ""
	if typeof(Rx1RhineCrossing) != TYPE_NIL and Rx1RhineCrossing.is_crossing(from_id, to_id):
		rhine_kind = "bridged" if Rx1RhineCrossing.is_bridged(from_id, to_id) else "unbridged"
	return {
		"attacker_power": att_p,
		"defender_power": def_p,
		"planning": plan,
		"entrenchment": trench,
		"supply_attacker": float(att_sup.get("supply", 1.0)),
		"supply_defender": float(def_sup.get("supply", 1.0)),
		"stance": stance,
		"day_index": 0 if first_day else int(battle.get("days_elapsed", 0)),
		"terrain": str(battle.get("terrain", "plains")),
		"ground_hard": ground_hard,
		"rhine_kind": rhine_kind,
		"fort_level": 0.0,
	}


func _rules_situational(att_tag: String, from_id: int, def_tag: String, to_id: int) -> Dictionary:
	var terrain := "plains"
	var target: Province = null
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		target = MapManager.get_province(to_id)
		if target != null and not str(target.terrain).is_empty():
			terrain = str(target.terrain)
	var rhine_kind := ""
	if typeof(Rx1RhineCrossing) != TYPE_NIL and Rx1RhineCrossing.is_crossing(from_id, to_id):
		rhine_kind = "bridged" if Rx1RhineCrossing.is_bridged(from_id, to_id) else "unbridged"
	return {
		"terrain": terrain,
		"ground_hard": _target_is_ground_hard(target, to_id),
		"planning": _avg_stationed_stat(from_id, att_tag, "planning"),
		"entrenchment": _avg_stationed_stat(to_id, def_tag, "entrenchment"),
		"supply_attacker": float(_land_side_supply_state(att_tag, from_id).get("supply", 1.0)),
		"supply_defender": float(_land_side_supply_state(def_tag, to_id).get("supply", 1.0)),
		"rhine_kind": rhine_kind,
		"fort_level": 0.0,
	}


func _avg_stationed_stat(pid: int, tag: String, stat: String) -> float:
	var total := 0.0
	var n := 0
	for row in get_divisions_at_province(pid, tag):
		var f: Formation = _formation_from_id(str(row.get("formation_id", "")), tag)
		if f == null or not (stat in f):
			continue
		total += float(f.get(stat))
		n += 1
	if n <= 0:
		return 0.0
	return total / float(n)


## COMBAT-RULES-1 Fix R1. Raw land power of the divisions standing on each side,
## summed exactly as _ai_front_powers sums it (before the shared rules).
func _rules_standing_powers(att_tag: String, from_id: int, def_tag: String, to_id: int) -> Dictionary:
	var terrain := "plains"
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		var tp: Province = MapManager.get_province(to_id)
		if tp != null and not str(tp.terrain).is_empty():
			terrain = str(tp.terrain)
	var att_divs: Array[Dictionary] = get_divisions_at_province(from_id, att_tag)
	var def_divs: Array[Dictionary] = get_divisions_at_province(to_id, def_tag)
	var att_p := 0.0
	var def_p := 0.0
	var opp_def: Object = null
	if not def_divs.is_empty():
		opp_def = _formation_from_id(str(def_divs[0].get("formation_id", "")), def_tag)
	var opp_att: Object = null
	if not att_divs.is_empty():
		opp_att = _formation_from_id(str(att_divs[0].get("formation_id", "")), att_tag)
	for row in att_divs:
		var f: Formation = _formation_from_id(str(row.get("formation_id", "")), att_tag)
		att_p += land_combat_power(f, terrain, "attack", opp_def)
	for row2 in def_divs:
		var df: Formation = _formation_from_id(str(row2.get("formation_id", "")), def_tag)
		def_p += land_combat_power(df, terrain, "defend", opp_att)
	return {
		"attacker_power": att_p,
		"defender_power": def_p,
		"att_n": att_divs.size(),
		"def_n": def_divs.size(),
	}


## COMBAT-RULES-1 Fix R1. The open land battle on this attacker -> defender edge, or {}.
func _rules_open_battle_for(att_tag: String, from_id: int, def_tag: String, to_id: int) -> Dictionary:
	var a := att_tag.strip_edges().to_upper()
	var d := def_tag.strip_edges().to_upper()
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var battle: Dictionary = raw
		if int(battle.get("to_id", -1)) != to_id:
			continue
		if int(battle.get("from_id", -1)) != from_id:
			continue
		if str(battle.get("att_tag", "")).strip_edges().to_upper() != a:
			continue
		if str(battle.get("def_tag", "")).strip_edges().to_upper() != d:
			continue
		return battle
	return {}


func _ai_front_powers(att_tag: String, from_id: int, def_tag: String, to_id: int) -> Dictionary:
	var terrain := "plains"
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		var tp: Province = MapManager.get_province(to_id)
		if tp != null and not str(tp.terrain).is_empty():
			terrain = str(tp.terrain)
	var att_divs: Array[Dictionary] = get_divisions_at_province(from_id, att_tag)
	var def_divs: Array[Dictionary] = get_divisions_at_province(to_id, def_tag)
	var att_p := 0.0
	var def_p := 0.0
	var opp_def: Object = null
	if not def_divs.is_empty():
		opp_def = _formation_from_id(str(def_divs[0].get("formation_id", "")), def_tag)
	var opp_att: Object = null
	if not att_divs.is_empty():
		opp_att = _formation_from_id(str(att_divs[0].get("formation_id", "")), att_tag)
	for row in att_divs:
		var f: Formation = _formation_from_id(str(row.get("formation_id", "")), att_tag)
		att_p += land_combat_power(f, terrain, "attack", opp_def)
	for row2 in def_divs:
		var df: Formation = _formation_from_id(str(row2.get("formation_id", "")), def_tag)
		def_p += land_combat_power(df, terrain, "defend", opp_att)
	var out := {
		"attacker_power": att_p,
		"defender_power": def_p,
		"empty_hex": def_divs.is_empty(),
		"att_n": att_divs.size(),
		"def_n": def_divs.size(),
	}
	if not CombatRules.enabled():
		return out
	var sit := _rules_situational(att_tag, from_id, def_tag, to_id)
	sit["attacker_power"] = att_p
	sit["defender_power"] = def_p
	sit["stance"] = "press"
	sit["day_index"] = 0
	# COMBAT-RULES-1 Fix R1: an open battle on this edge is read at its real
	# elapsed day and stance, so planning counts only on its first day.
	# Provinces with no open battle keep the fresh-attack view (day 0, press).
	var open_battle: Dictionary = _rules_open_battle_for(att_tag, from_id, def_tag, to_id)
	if not open_battle.is_empty():
		var elapsed := int(open_battle.get("days_elapsed", 0))
		sit["day_index"] = 0 if elapsed <= 0 else elapsed
		sit["stance"] = str(open_battle.get("att_stance", "press")).to_lower()
		# COMBAT-RULES-1 Fix R2: an open battle's averages come only from the units
		# taking part in it, exactly as in the live tick. Other units standing in
		# the same province (for example a garrison) do not change these modifiers.
		sit["planning"] = _side_avg_stat(open_battle, "att_fids", "att_fid", "planning")
		sit["entrenchment"] = _side_avg_stat(open_battle, "def_fids", "def_fid", "entrenchment")
		if open_battle.has("terrain"):
			sit["terrain"] = str(open_battle.get("terrain", "plains"))
		if open_battle.has("ground_hard"):
			sit["ground_hard"] = bool(open_battle.get("ground_hard", false))
		# COMBAT-RULES-1b: the live tick adds close air support to each side before
		# the shared rules run. An open battle gets the same CAS here, from the same
		# helper, so the AI front comparison and the preview match the live tick.
		# Edges with no open battle keep the land-only fresh-attack view.
		var cas: Dictionary = _land_battle_cas(open_battle)
		sit["attacker_power"] = float(sit["attacker_power"]) + float(cas.get("cas_att", 0.0))
		sit["defender_power"] = float(sit["defender_power"]) + float(cas.get("cas_def", 0.0))
	sit["fort_level"] = 0.0
	var adjusted: Dictionary = CombatRules.evaluate(sit)
	out["attacker_power"] = float(adjusted.get("attacker_power", att_p))
	out["defender_power"] = float(adjusted.get("defender_power", def_p))
	out["rules_main_reason"] = str(adjusted.get("main_reason", ""))
	out["rules_modifiers"] = adjusted.get("modifiers", [])
	return out


func _collect_adjacent_stack_march(
	tag: String,
	from_id: int,
	to_id: int,
	def_tag: String,
	marching_fids: Array,
	combat_fids: Array,
	march_opps: Array,
	hop_left: Dictionary,
) -> void:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
		return
	for f in LeaderManager.get_formations_for_country(tag):
		if f == null:
			continue
		var ftype := str(f.formation_type) if "formation_type" in f else ""
		if ftype != Formation.TYPE_DIVISION:
			continue
		var sfid := str(f.formation_id) if "formation_id" in f else ""
		if sfid.is_empty():
			continue
		if marching_fids.has(sfid) or combat_fids.has(sfid):
			continue
		if "is_in_combat" in f and bool(f.is_in_combat):
			continue
		# CL1-S1-STALL-FIX: same skip as the rear-spare picker.
		if str((_empty_hex_siege.get(tag, {}) as Dictionary).get("fid", "")) == sfid:
			continue
		if typeof(FormationMovement) != TYPE_NIL and FormationMovement.has_march(sfid):
			continue
		var station := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		if station <= 0 or station == from_id:
			continue
		if not _provinces_adjacent(station, from_id):
			continue
		if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
			var sp: Province = MapManager.get_province(station)
			if sp == null or _province_controller_tag(sp) != tag:
				continue
		march_opps.append({
			"tag": tag,
			"from_id": station,
			"dest_id": from_id,
			"to_id": to_id,
			"defender_tag": def_tag,
			"formation_id": sfid,
			"has_own_path": true,
			"at_rear": false,
			"at_capital": false,
			"dest_is_own_land": true,
			"already_marching": false,
			"in_combat": false,
			"defender_power": 80.0,
		})
		return
	if LandBattleAi.stall_fix_enabled() and _interactive_light_sim():
		_stall_fix_collect_multihop_stack(
			tag, from_id, to_id, def_tag, marching_fids, combat_fids, march_opps, hop_left
		)


## AI-STALL-1: one rear spare, own land, at most STALL_FIX_MAX_HOPS, toward a staging hex.
## Called only when the switch is on and no adjacent spare was queued. Enqueue stays
## FormationMovement.enqueue_own_land_march at the tick boundary.
func _stall_fix_collect_multihop_stack(
	tag: String,
	from_id: int,
	to_id: int,
	def_tag: String,
	marching_fids: Array,
	combat_fids: Array,
	march_opps: Array,
	hop_left: Dictionary,
) -> void:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
		return
	if typeof(FormationMovement) == TYPE_NIL:
		return
	if int(hop_left.get(tag, LandBattleAi.STALL_FIX_DAILY_CAP)) <= 0:
		return
	var best_fid := ""
	var best_station := -1
	var best_hops := LandBattleAi.STALL_FIX_MAX_HOPS + 1
	for f in LeaderManager.get_formations_for_country(tag):
		if f == null:
			continue
		var ftype := str(f.formation_type) if "formation_type" in f else ""
		if ftype != Formation.TYPE_DIVISION:
			continue
		var sfid := str(f.formation_id) if "formation_id" in f else ""
		if sfid.is_empty():
			continue
		if marching_fids.has(sfid) or combat_fids.has(sfid):
			continue
		if "is_in_combat" in f and bool(f.is_in_combat):
			continue
		if str((_empty_hex_siege.get(tag, {}) as Dictionary).get("fid", "")) == sfid:
			continue
		if FormationMovement.has_march(sfid):
			continue
		var station := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		if station <= 0 or station == from_id:
			continue
		if _provinces_adjacent(station, from_id):
			continue
		if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
			var sp: Province = MapManager.get_province(station)
			if sp == null or _province_controller_tag(sp) != tag:
				continue
		var path_h: Array = FormationMovement.find_own_land_path(
			station, from_id, tag, LandBattleAi.STALL_FIX_MAX_HOPS
		)
		if path_h.size() < 2:
			continue
		var hops_n := path_h.size() - 1
		if hops_n < best_hops:
			best_hops = hops_n
			best_fid = sfid
			best_station = station
	if best_fid.is_empty() or best_station <= 0:
		return
	hop_left[tag] = int(hop_left.get(tag, LandBattleAi.STALL_FIX_DAILY_CAP)) - 1
	march_opps.append({
		"tag": tag,
		"from_id": best_station,
		"dest_id": from_id,
		"to_id": to_id,
		"defender_tag": def_tag,
		"formation_id": best_fid,
		"has_own_path": true,
		"at_rear": true,
		"at_capital": false,
		"dest_is_own_land": true,
		"already_marching": false,
		"in_combat": false,
		"defender_power": 80.0,
		"stall_multihop": true,
	})


func _capture_session_closed() -> bool:
	if has_meta("eoa_capture_session_closed") and bool(get_meta("eoa_capture_session_closed")):
		return true
	var tree := get_tree()
	if tree != null:
		if tree.has_meta("eoa_capture_session_closed") and bool(tree.get_meta("eoa_capture_session_closed")):
			return true
		if tree.root != null and tree.root.has_meta("eoa_capture_session_closed") and bool(tree.root.get_meta("eoa_capture_session_closed")):
			return true
	if typeof(WarStateDomain) != TYPE_NIL and bool(WarStateDomain.ai_stopped()):
		return true
	return false


func _queue_light_capture(att_tag: String, to_id: int, from_id: int, att_fid: String) -> void:
	if _capture_session_closed():
		print(
			"MAIN_FIX1_CAPTURE_SRC who=BattleManager._queue_light_capture skip=session_closed pid=%d attacker=%s"
			% [to_id, att_tag]
		)
		return
	_pending_light_captures.append([att_tag, to_id, from_id, att_fid])
	set_process(true)


func _flush_pending_light_captures() -> void:
	if _pending_light_captures.is_empty():
		return
	var batch: Array = _pending_light_captures.duplicate()
	_pending_light_captures.clear()
	if _capture_session_closed():
		print(
			"MAIN_FIX1_CAPTURE_SRC who=BattleManager._flush_pending_light_captures skip=session_closed n=%d"
			% batch.size()
		)
		return
	for item in batch:
		if _capture_session_closed():
			print(
				"MAIN_FIX1_CAPTURE_SRC who=BattleManager._flush_pending_light_captures skip=session_closed pid=%d"
				% int(item[1])
			)
			return
		_apply_attacker_win_capture_light(str(item[0]), int(item[1]), int(item[2]), str(item[3]))


func _deferred_resolve_attacker_win(att_tag: String, to_id: int, from_id: int, att_fid: String) -> void:
	# Hang-class: F5 capture is data-only (no second resolve, no owner signal).
	# A leftover deferred call after quit or campaign end must not apply.
	if _capture_session_closed():
		print(
			"MAIN_FIX1_CAPTURE_SRC who=BattleManager._deferred_resolve_attacker_win skip=session_closed pid=%d attacker=%s"
			% [to_id, att_tag]
		)
		return
	_apply_attacker_win_capture_light(att_tag, to_id, from_id, att_fid)


func _apply_attacker_win_capture_light(att_tag: String, to_id: int, from_id: int, att_fid: String) -> void:
	last_capture_notice = ""
	var tag := att_tag.strip_edges().to_upper()
	var def_tag := ""
	var previous_owner := ""
	var previous_controller := ""
	var pname := ""
	if typeof(MapManager) != TYPE_NIL and to_id >= 0:
		var live: Province = MapManager.get_province(to_id) if MapManager.has_method("get_province") else null
		if live != null:
			previous_owner = str(live.owner_tag).strip_edges().to_upper()
			previous_controller = _province_controller_tag(live)
			def_tag = previous_controller
			pname = campaign_province_display_name(to_id, str(live.name))
		# Already ours in full: do not enter the capture path (MAIN-FIX-1).
		if previous_owner == tag and previous_controller == tag:
			print(
				"MAIN_FIX1_CAPTURE_SRC who=BattleManager._apply_attacker_win_capture_light skip=same_owner pid=%d attacker=%s"
				% [to_id, tag]
			)
			return
		if MapManager.has_method("update_province_owner"):
			MapManager.update_province_owner(to_id, tag, tag, false, true)
	if not att_fid.is_empty() and typeof(LeaderManager) != TYPE_NIL:
		var f: Formation = LeaderManager.get_formation(att_fid) if LeaderManager.has_method("get_formation") else null
		if f != null:
			f.stationed_province_id = to_id
			if "is_in_combat" in f:
				f.is_in_combat = false
	if _offense_enabled():
		_offense_release_capture(to_id, from_id)
	if not att_fid.is_empty() and typeof(SupplyManager) != TYPE_NIL:
		SupplyManager.division_deployments[att_fid] = {
			"province_id": to_id,
			"country_tag": tag,
			"order_type": "move_to_province",
		}
	var owner_now := previous_owner
	var ctrl_now := previous_controller
	if typeof(MapManager) != TYPE_NIL and to_id >= 0:
		var after: Province = MapManager.get_province(to_id) if MapManager.has_method("get_province") else null
		if after != null:
			owner_now = str(after.owner_tag).strip_edges().to_upper()
			ctrl_now = _province_controller_tag(after)
			if pname.is_empty():
				pname = campaign_province_display_name(to_id, str(after.name))
	pname = campaign_province_display_name(to_id, pname)
	var owner_flipped := previous_owner != owner_now
	var ctrl_flipped := previous_controller != ctrl_now
	var attacker_holds := owner_now == tag or ctrl_now == tag
	if attacker_holds and (owner_flipped or ctrl_flipped):
		_set_retake_cooldown(to_id, previous_owner, previous_controller)
		_ai_drop_commit_if_hex_lost(to_id, tag)
		if _offense_enabled():
			if owner_flipped and not previous_owner.is_empty() and previous_owner != owner_now:
				offense_note_control(owner_now, previous_owner)
			if ctrl_flipped and not previous_controller.is_empty() and previous_controller != ctrl_now and previous_controller != previous_owner:
				offense_note_control(ctrl_now, previous_controller)
	var liberation := previous_owner == tag and previous_controller != "" and previous_controller != tag and ctrl_now == tag
	print(
		"MAIN_FIX1_CAPTURE_SRC who=BattleManager._apply_attacker_win_capture_light pid=%d name=%s attacker=%s prev_owner=%s prev_ctrl=%s now_owner=%s now_ctrl=%s owner_flip=%s ctrl_flip=%s"
		% [to_id, pname, tag, previous_owner, previous_controller, owner_now, ctrl_now, str(owner_flipped), str(ctrl_flipped)]
	)
	var row := {
		"defender_tag": def_tag,
		"defender_formation_id": "",
		"attacker_tag": tag,
		"target_province_id": to_id,
		"from_province_id": from_id,
		"previous_owner_tag": previous_owner,
		"previous_controller_tag": previous_controller,
		"undefended": true,
		"outcome": "attacker",
		"winner": "attacker",
	}
	_displace_defender_from_captured_province(row, to_id)
	# A hex that still had a formation is not undefended. Empty hexes stay "(undefended)".
	var undefended := not bool(row.get("defender_retreated", false))
	row["undefended"] = undefended
	# Toast when the owner flips, or when we liberate our own land from an enemy controller.
	# Other controller-only flips stay silent.
	if liberation:
		row["liberation"] = true
		row["from_tag"] = previous_controller
		last_capture_notice = _capture_notice_title(tag, pname, previous_controller, undefended)
		_post_battle_news(row, true)
	elif attacker_holds and owner_flipped and previous_owner != tag:
		var from_tag := previous_owner if not previous_owner.is_empty() else def_tag
		last_capture_notice = _capture_notice_title(tag, pname, from_tag, undefended)
		_post_battle_news(row, true)
	elif ctrl_flipped and not owner_flipped:
		print(
			"MAIN_FIX1_CAPTURE_SRC who=BattleManager._apply_attacker_win_capture_light skip=controller_only pid=%d attacker=%s"
			% [to_id, tag]
		)
	if typeof(TimeManager) != TYPE_NIL and bool(TimeManager.get("_living_playtest_clock")):
		# Compact clock: skip deferred map refresh (Maginot quit hung on renderer).
		return
	_notify_map_refresh(to_id, from_id, int(row.get("retreat_province_id", -1)))


func peek_last_land_aar() -> Dictionary:
	return _last_land_aar.duplicate()


func clear_last_land_aar() -> void:
	_last_land_aar = {}


func apply_last_land_aar_next() -> Dictionary:
	var aar: Dictionary = _last_land_aar.duplicate()
	if aar.is_empty():
		return {"ok": false, "reason": "no after-action"}
	var next_pid := int(aar.get("next_pid", -1))
	var fid := str(aar.get("fid", ""))
	var tag := str(aar.get("tag", ""))
	var from_id := int(aar.get("from_id", -1))
	clear_last_land_aar()
	if next_pid <= 0 or fid.is_empty() or not has_method("start_land_battle"):
		return {"ok": false, "reason": "no next hex", "aar": aar}
	var opened: Dictionary = start_land_battle(tag, next_pid, from_id, fid)
	return {
		"ok": bool(opened.get("success", false)),
		"opened": bool(opened.get("opened", false)),
		"instant": bool(opened.get("instant", false)),
		"summary": str(aar.get("line", "Next hex")),
		"result": opened,
	}


func _record_land_aar(battle: Dictionary, winner: String, to_id: int) -> void:
	var place := "the hex"
	var res: Dictionary = {}
	var owner := ""
	var ctrl := ""
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province"):
		var p: Province = MapManager.get_province(to_id)
		if p != null:
			place = p.name
			if p.resources is Dictionary:
				res = p.resources
			owner = str(p.owner_tag)
			if "controller_tag" in p:
				ctrl = str(p.controller_tag)
	var loss := ""
	var fid := str(battle.get("att_fid", ""))
	var def_loss := ""
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formation"):
		var f: Formation = LeaderManager.get_formation(fid)
		if f != null and "last_equip_loss_plain" in f:
			loss = str(f.last_equip_loss_plain)
		var dfid := str(battle.get("def_fid", ""))
		var df: Formation = LeaderManager.get_formation(dfid) if not dfid.is_empty() else null
		if df != null and "last_equip_loss_plain" in df:
			def_loss = str(df.last_equip_loss_plain)
	if not def_loss.is_empty() and def_loss != loss:
		if loss.is_empty():
			loss = "def %s" % def_loss
		else:
			loss = "att %s · def %s" % [loss, def_loss]
	var next_pid := -1
	var next_place := ""
	var tag := str(battle.get("att_tag", ""))
	var stage := to_id if winner == "attacker" else int(battle.get("from_id", to_id))
	if winner == "attacker" and typeof(LandBattleAar) != TYPE_NIL:
		next_pid = int(LandBattleAar.pick_next_enemy_hex(stage, tag))
		if next_pid > 0 and typeof(MapManager) != TYPE_NIL:
			var np: Province = MapManager.get_province(next_pid)
			if np != null:
				next_place = np.name
	var line := "Battle ended at %s" % place
	var win_key := str(winner).strip_edges().to_lower()
	if win_key.is_empty():
		win_key = "draw"
	if typeof(LandBattleAar) != TYPE_NIL:
		line = LandBattleAar.format_line(win_key, place, int(battle.get("days_elapsed", 0)), loss, next_place)
	else:
		# -s harness may not register class_name; same formatter, load by path.
		var aar_scr: Script = load("res://scripts/combat/LandBattleAar.gd") as Script
		if aar_scr != null and aar_scr.has_method("format_line"):
			line = str(aar_scr.call(
				"format_line",
				win_key,
				place,
				int(battle.get("days_elapsed", 0)),
				loss,
				next_place,
			))
	var economy := ""
	if winner == "attacker" and not res.is_empty() and typeof(LandBattleAar) != TYPE_NIL:
		var year := 1936
		if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_current_year"):
			year = int(TimeManager.get_current_year())
		if not tag.strip_edges().is_empty():
			ctrl = tag
		economy = LandBattleAar.economy_sentence(res, year, owner, ctrl)
		if not economy.is_empty():
			line = "%s %s" % [line, economy]
	_last_land_aar = {
		"winner": winner,
		"place": place,
		"days": int(battle.get("days_elapsed", 0)),
		"loss": loss,
		"line": line,
		"economy": economy,
		"next_pid": next_pid,
		"next_place": next_place,
		"fid": fid,
		"from_id": stage,
		"tag": tag,
		"peace_pid": to_id if winner == "attacker" else -1,
		"peace_winner": tag if winner == "attacker" else "",
		"peace_loser": str(battle.get("def_tag", "")),
	}
	var log_result := {
		"winner": winner,
		"attacker_tag": str(battle.get("att_tag", "")),
		"defender_tag": str(battle.get("def_tag", "")),
		"attacker_power": float(battle.get("att_power", 0.0)),
		"defender_power": float(battle.get("def_power", 0.0)),
		"province_control_change": winner == "attacker",
	}
	_log_unit_combat(fid, int(battle.get("from_id", -1)), to_id, log_result, "attacker")
	for dfid in _fid_list(battle, "def_fids", "def_fid"):
		_log_unit_combat(str(dfid), to_id, int(battle.get("from_id", -1)), log_result, "defender")


## Capitulation: close every open land battle that names this tag and clear is_in_combat.
func close_land_battles_for_tag(tag: String) -> int:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return 0
	var keep: Array = []
	var closed := 0
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			keep.append(raw)
			continue
		var b: Dictionary = raw
		var att := str(b.get("att_tag", "")).strip_edges().to_upper()
		var def := str(b.get("def_tag", "")).strip_edges().to_upper()
		if att == t or def == t:
			_finish_land_battle_hold(b)
			closed += 1
		else:
			keep.append(b)
	_open_land_battles = keep
	return closed


func close_land_battles_for_pair(a: String, b: String) -> int:
	var ta := a.strip_edges().to_upper()
	var tb := b.strip_edges().to_upper()
	if ta.is_empty() or tb.is_empty():
		return 0
	var keep: Array = []
	var closed := 0
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			keep.append(raw)
			continue
		var battle: Dictionary = raw
		var att := str(battle.get("att_tag", "")).strip_edges().to_upper()
		var def := str(battle.get("def_tag", "")).strip_edges().to_upper()
		var pair := (att == ta and def == tb) or (att == tb and def == ta)
		if pair:
			_finish_land_battle_hold(battle)
			closed += 1
		else:
			keep.append(battle)
	_open_land_battles = keep
	return closed


func pair_has_open_land_battle(a: String, b: String) -> bool:
	var ta := a.strip_edges().to_upper()
	var tb := b.strip_edges().to_upper()
	for raw in _open_land_battles:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var battle: Dictionary = raw
		var att := str(battle.get("att_tag", "")).strip_edges().to_upper()
		var def := str(battle.get("def_tag", "")).strip_edges().to_upper()
		if (att == ta and def == tb) or (att == tb and def == ta):
			return true
	return false


func _finish_land_battle_hold(battle: Dictionary) -> void:
	_apply_open_battle_org_to_formations(battle)
	for fid_v in _fid_list(battle, "att_fids", "att_fid"):
		_set_formation_in_combat(str(fid_v), false)
	for fid_v2 in _fid_list(battle, "def_fids", "def_fid"):
		_set_formation_in_combat(str(fid_v2), false)
	if _offense_enabled():
		_offense_release_finished(battle)


func _apply_open_battle_org_to_formations(battle: Dictionary) -> void:
	var att_org := float(battle.get("att_org", 0.0))
	var def_org := float(battle.get("def_org", 0.0))
	for fid_v in _fid_list(battle, "att_fids", "att_fid"):
		_set_formation_org(str(fid_v), att_org)
	for fid_v2 in _fid_list(battle, "def_fids", "def_fid"):
		_set_formation_org(str(fid_v2), def_org)


func _set_formation_org(formation_id: String, org: float) -> void:
	if formation_id.is_empty() or typeof(LeaderManager) == TYPE_NIL:
		return
	var f: Formation = LeaderManager.get_formation(formation_id) if LeaderManager.has_method("get_formation") else null
	if f == null:
		return
	f.organization = clampf(org, 0.0, 1.0)


func _set_formation_in_combat(formation_id: String, fighting: bool) -> void:
	if formation_id.is_empty() or typeof(LeaderManager) == TYPE_NIL:
		return
	var f: Formation = LeaderManager.get_formation(formation_id) if LeaderManager.has_method("get_formation") else null
	if f == null:
		return
	if "is_in_combat" in f:
		f.is_in_combat = fighting


func _formation_stat(formation: Object, key: String, fallback: float) -> float:
	if formation == null:
		return fallback
	var v: Variant = formation.get(key)
	if v == null:
		return fallback
	return float(v)


func _land_side_supply_state(tag: String, pid: int) -> Dictionary:
	# mirrors land_battle_encircle_product.supply_state
	var empty := {
		"encircled": false, "pocket": false, "kind": "connected",
		"supply": 1.0, "friends": 0, "org_drain": 0.0,
	}
	var t := tag.strip_edges().to_upper()
	if t.is_empty() or pid <= 0 or typeof(MapManager) == TYPE_NIL:
		return empty
	var friends := 0
	if MapManager.has_method("get_adjacent_provinces"):
		for nb in MapManager.get_adjacent_provinces(pid, true):
			var np: Province = MapManager.get_province(int(nb)) if MapManager.has_method("get_province") else null
			if np == null or bool(np.is_sea):
				continue
			if _province_controller_tag(np) == t:
				friends += 1
	var capital := _capital_pid_for_tag(t)
	var connected := false
	if capital > 0 and pid == capital:
		connected = true
	elif _interactive_light_sim():
		# Hang-class: no own-land BFS on the F5 sim tick (48-hop capital walk).
		connected = friends > 0
	elif capital > 0:
		if typeof(FormationMovement) != TYPE_NIL:
			var path: Array = FormationMovement.find_own_land_path(pid, capital, t, 48)
			connected = path.size() >= 2 or (path.size() == 1 and int(path[0]) == capital)
		elif MapManager.has_method("find_land_path"):
			var lp: Array = MapManager.find_land_path(pid, capital, t, 48)
			connected = lp.size() >= 2
	else:
		connected = friends > 0
	var pocket := (not connected) and friends == 0
	var encircled := (not connected) or pocket
	var kind := "connected"
	var supply := 1.0
	var drain := 0.0
	if pocket:
		kind = "pocket"
		supply = 0.15
		drain = 0.14
		encircled = true
	elif not connected:
		kind = "encircled"
		supply = 0.40
		drain = 0.08
		encircled = true
	elif pid == capital or friends >= 2:
		kind = "connected"
		supply = 1.0
		encircled = false
	elif friends <= 1:
		kind = "thin"
		supply = 0.75
		encircled = false
	return {
		"encircled": encircled,
		"pocket": pocket,
		"kind": kind,
		"supply": supply,
		"friends": friends,
		"org_drain": drain,
		"capital": capital,
	}


func _capital_pid_for_tag(tag: String) -> int:
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_country"):
		var c: Variant = MapManager.get_country(tag)
		if c is Object and "capital_province_id" in c:
			return int(c.capital_province_id)
		if c is Dictionary:
			return int((c as Dictionary).get("capital_province_id", -1))
	return -1


func _stamp_side_supply_plain(battle: Dictionary, arr_key: String, one_key: String, state: Dictionary) -> void:
	var kind := str(state.get("kind", "connected"))
	var supply := float(state.get("supply", 1.0))
	var plain := "Supply %.0f%%" % (supply * 100.0)
	if kind == "pocket":
		plain += " · POCKET"
	elif kind == "encircled":
		plain += " · ENCIRCLED"
	elif kind == "thin":
		plain += " · thin corridor"
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formation"):
		return
	for fid_v in _fid_list(battle, arr_key, one_key):
		var f: Formation = LeaderManager.get_formation(str(fid_v))
		if f == null:
			continue
		if "last_supply_plain" in f:
			f.last_supply_plain = plain


## Public CAS snapshot for a land battle dict (assigned-region + nearby station).
func land_battle_cas_power(battle: Dictionary) -> Dictionary:
	return _land_battle_cas(battle)


func _land_battle_cas(battle: Dictionary) -> Dictionary:
	var cas_att := 0.0
	var cas_def := 0.0
	if typeof(LeaderManager) == TYPE_NIL or not ("formations" in LeaderManager):
		return {"cas_att": cas_att, "cas_def": cas_def}
	var forms: Variant = LeaderManager.formations
	if typeof(forms) != TYPE_DICTIONARY:
		return {"cas_att": cas_att, "cas_def": cas_def}
	var to_id := int(battle.get("to_id", -1))
	var from_id := int(battle.get("from_id", -1))
	var att_tag := str(battle.get("att_tag", "")).strip_edges().to_upper()
	var def_tag := str(battle.get("def_tag", "")).strip_edges().to_upper()
	var near := _pids_within_land_hops(to_id, 2)
	var to_region := 0
	var from_region := 0
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province_region_id"):
		to_region = int(MapManager.get_province_region_id(to_id))
		from_region = int(MapManager.get_province_region_id(from_id))
	for fid in forms:
		var f: Formation = forms[fid] as Formation
		if f == null or not _formation_is_air_wing(f):
			continue
		var tag := str(f.country_tag).strip_edges().to_upper()
		if tag != att_tag and tag != def_tag:
			continue
		var mission := str(f.current_air_mission).strip_edges().to_upper() if "current_air_mission" in f else ""
		if mission != "CAS" and mission != "CLOSE_AIR_SUPPORT" and mission != "INTERDICTION" and mission != "AIR_SUPERIORITY":
			continue
		var sid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		var assigned := int(f.assigned_region_id) if "assigned_region_id" in f else 0
		var region_hit := assigned > 0 and (
			(to_region > 0 and assigned == to_region) or (from_region > 0 and assigned == from_region)
		)
		if not region_hit and not _cas_station_in_range(sid, to_id, near, to_region):
			continue
		var rdy := _formation_stat(f, "readiness", 1.0)
		var cas_m := 1.2 if mission == "CAS" or mission == "CLOSE_AIR_SUPPORT" else 1.0
		var power := 25.0 * rdy * cas_m
		if tag == att_tag:
			cas_att += power
		if tag == def_tag:
			cas_def += power
	return {"cas_att": cas_att, "cas_def": cas_def}


func _formation_is_air_wing(f: Formation) -> bool:
	if f == null:
		return false
	if f.has_method("get_category"):
		return str(f.get_category()) == "air"
	var t := str(f.formation_type)
	return t == Formation.TYPE_AIR_WING or t == Formation.TYPE_AIR_SQUADRON or t == Formation.TYPE_AIR_GROUP


func _pids_within_land_hops(origin: int, hops: int) -> Dictionary:
	var near: Dictionary = {}
	if origin <= 0:
		return near
	near[origin] = true
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_adjacent_provinces"):
		return near
	var frontier: Array = [origin]
	for _h in hops:
		var nxt: Array = []
		for pid_v in frontier:
			for nb in MapManager.get_adjacent_provinces(int(pid_v), true):
				var nid := int(nb)
				if near.has(nid):
					continue
				near[nid] = true
				nxt.append(nid)
		frontier = nxt
		if frontier.is_empty():
			break
	return near


func _cas_station_in_range(sid: int, to_id: int, near: Dictionary, region_id: int) -> bool:
	if sid <= 0:
		return false
	if sid == to_id or near.has(sid):
		return true
	if region_id > 0 and typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province_region_id"):
		return int(MapManager.get_province_region_id(sid)) == region_id
	return false


func _live_formation(formation_id: String) -> Formation:
	if formation_id.is_empty() or typeof(LeaderManager) == TYPE_NIL:
		return null
	if not LeaderManager.has_method("get_formation"):
		return null
	return LeaderManager.get_formation(formation_id)


func _side_avg_stat(battle: Dictionary, arr_key: String, one_key: String, stat: String) -> float:
	var total := 0.0
	var n := 0
	for fid_v in _fid_list(battle, arr_key, one_key):
		var f: Formation = _live_formation(str(fid_v))
		if f == null or not (stat in f):
			continue
		total += float(f.get(stat))
		n += 1
	return total / float(n) if n > 0 else 0.0


func _halve_side_planning(battle: Dictionary) -> void:
	for fid_v in _fid_list(battle, "att_fids", "att_fid"):
		var f: Formation = _live_formation(str(fid_v))
		if f == null or not ("planning" in f):
			continue
		f.planning = clampf(float(f.planning) * 0.5, 0.0, 1.0)


func _gain_defender_entrenchment(battle: Dictionary) -> void:
	for fid_v in _fid_list(battle, "def_fids", "def_fid"):
		var f: Formation = _live_formation(str(fid_v))
		if f == null or not ("entrenchment" in f):
			continue
		f.entrenchment = clampf(float(f.entrenchment) + 0.06, 0.0, 1.0)


func _daily_land_equip_severity(side: String, lean: String) -> float:
	var base := 0.08 if side == "attacker" else 0.10
	var loser := (side == "attacker" and lean == "defender") or (side == "defender" and lean == "attacker")
	if loser:
		return base + 0.02
	if lean == "defender" and side == "defender":
		return 0.08
	return base


func _apply_daily_land_battle_equipment_loss(battle: Dictionary, lean: String) -> void:
	for fid_v in _fid_list(battle, "att_fids", "att_fid"):
		_store_daily_equip_loss(str(fid_v), _daily_land_equip_severity("attacker", lean), str(battle.get("att_tag", "")))
	for fid_v2 in _fid_list(battle, "def_fids", "def_fid"):
		_store_daily_equip_loss(str(fid_v2), _daily_land_equip_severity("defender", lean), str(battle.get("def_tag", "")))


func _store_daily_equip_loss(fid: String, severity: float, country_tag: String) -> void:
	if fid.is_empty():
		return
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("ensure_demo_combat_stock"):
		ProductionManager.ensure_demo_combat_stock(fid, country_tag)
	var removed: Dictionary = {}
	var plain := "equip sev=%.2f" % severity
	if typeof(LandBattleAttrition) != TYPE_NIL:
		var report: Dictionary = LandBattleAttrition.apply_daily_to_formation(fid, severity)
		if typeof(report.get("removed", {})) == TYPE_DICTIONARY:
			removed = report.get("removed", {}) as Dictionary
		plain = str(report.get("plain", plain))
	elif typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("apply_combat_equipment_loss"):
		var raw: Variant = ProductionManager.apply_combat_equipment_loss(fid, severity)
		if typeof(raw) == TYPE_DICTIONARY:
			removed = raw
		if typeof(LandBattleAttrition) != TYPE_NIL:
			plain = str(LandBattleAttrition.format_loss_plain(removed))
		elif not removed.is_empty():
			plain = "lost %s" % str(removed)
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formation"):
		return
	var f: Formation = LeaderManager.get_formation(fid)
	if f == null:
		return
	if "last_equip_loss" in f:
		f.last_equip_loss = removed
	if "last_equip_loss_plain" in f:
		f.last_equip_loss_plain = plain


func _apply_land_battle_xp_drip(battle: Dictionary) -> void:
	for fid_v in _fid_list(battle, "att_fids", "att_fid"):
		_add_combat_xp(str(fid_v), 1.5)
	for fid_v2 in _fid_list(battle, "def_fids", "def_fid"):
		_add_combat_xp(str(fid_v2), 1.5)


func _add_combat_xp(fid: String, amount: float) -> void:
	if fid.is_empty() or typeof(LeaderManager) == TYPE_NIL:
		return
	var f: Formation = LeaderManager.get_formation(fid) if LeaderManager.has_method("get_formation") else null
	if f == null or not ("combat_experience" in f):
		return
	f.combat_experience = clampf(float(f.combat_experience) + amount, 0.0, 100.0)


func _formation_is_armor(formation: Object) -> bool:
	if formation == null:
		return false
	var blob := "%s %s %s" % [
		str(formation.get("design_id") if formation.get("design_id") != null else ""),
		str(formation.get("name") if formation.get("name") != null else ""),
		str(formation.get("formation_id") if formation.get("formation_id") != null else ""),
	]
	var low := blob.to_lower()
	return "panzer" in low or "tank" in low or "armor" in low


func _land_terrain_key(terrain: String) -> String:
	if CombatRules.enabled():
		return LandCombatPower._norm_terrain(terrain)
	var key := str(terrain).strip_edges().to_lower()
	return key if not key.is_empty() else "plains"


func _land_ratio_days(att_power: float, def_power: float) -> int:
	var att := maxf(0.0, att_power)
	var dfn := maxf(1e-9, def_power)
	var ratio := att / dfn
	if ratio >= 2.0:
		return 2
	if ratio >= 1.5:
		return 3
	if ratio >= 1.0:
		return 4
	if ratio >= 0.7:
		return 5
	return 6


func _estimate_land_battle_days(att_power: float, def_power: float, terrain: String, empty_defender: bool) -> int:
	if empty_defender:
		return 0
	var key := _land_terrain_key(terrain)
	var extra := int(LAND_TERRAIN_DAYS_ADD.get(key, 0))
	var days := _land_ratio_days(att_power, def_power) + extra
	return clampi(days, LAND_MIN_BATTLE_DAYS, LAND_MAX_BATTLE_DAYS)


func _land_battle_lean(att_power: float, def_power: float) -> String:
	if att_power > def_power * 1.15:
		return "attacker"
	if def_power > att_power * 1.15:
		return "defender"
	return "even"


func _land_daily_tick(
	att_org: float,
	def_org: float,
	att_power: float,
	def_power: float,
	terrain: String,
) -> Dictionary:
	var att_p := maxf(0.0, att_power)
	var def_p := maxf(0.0, def_power)
	var total := att_p + def_p
	var a_org := maxf(0.0, att_org)
	var d_org := maxf(0.0, def_org)
	if total <= 1e-9:
		var resolved_empty := a_org < LAND_ORG_BREAK or d_org < LAND_ORG_BREAK
		var win_empty := ""
		if resolved_empty:
			if a_org > d_org:
				win_empty = "attacker"
			elif d_org > a_org:
				win_empty = "defender"
			else:
				win_empty = "draw"
		return {"att_org": a_org, "def_org": d_org, "resolved": resolved_empty, "winner": win_empty}
	var stretch := 1.0
	if CombatRules.enabled():
		stretch = CombatRules.terrain_stretch(_land_terrain_key(terrain))
	else:
		stretch = maxf(1.0, float(LAND_TERRAIN_STRETCH.get(_land_terrain_key(terrain), 1.0)))
	var att_loss := (2.0 * LAND_EVEN_DRAIN) * (def_p / total) / stretch
	var def_loss := (2.0 * LAND_EVEN_DRAIN) * (att_p / total) / stretch
	a_org = maxf(0.0, a_org - att_loss)
	d_org = maxf(0.0, d_org - def_loss)
	var resolved := a_org < LAND_ORG_BREAK or d_org < LAND_ORG_BREAK
	var winner := ""
	if resolved:
		if a_org > d_org:
			winner = "attacker"
		elif d_org > a_org:
			winner = "defender"
		else:
			winner = "draw"
	return {"att_org": a_org, "def_org": d_org, "resolved": resolved, "winner": winner}


func _log_unit_combat(formation_id: String, province: int, other_province: int, result: Dictionary, role: String) -> void:
	if formation_id.is_empty() or typeof(LeaderManager) == TYPE_NIL:
		return
	var fm = LeaderManager.get_formation(formation_id) if LeaderManager.has_method("get_formation") else null
	if fm == null or not fm.has_method("log_combat"):
		return
	var date := ""
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_current_date_string"):
		date = TimeManager.call("get_current_date_string")
	elif typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_current_year"):
		var mo := int(TimeManager.get_current_month()) if TimeManager.has_method("get_current_month") else 1
		date = "%04d-%02d" % [int(TimeManager.get_current_year()), mo]
	elif typeof(GameData) != TYPE_NIL and GameData.has_method("get_current_year"):
		var gmo := int(GameData.get_current_month()) if GameData.has_method("get_current_month") else 1
		date = "%04d-%02d" % [int(GameData.get_current_year()), gmo]
	else:
		date = "1936-01"
	var winner := str(result.get("winner", ""))
	var res_str := "win" if winner == (result.get("attacker_tag", "") if role=="attacker" else result.get("defender_tag", "")) else "loss"
	var captured := bool(result.get("province_control_change", false))
	if captured:
		res_str = "captured" if role == "defender" else "victory"
	# Key impactful factors only (clear, not overwhelming)
	var factors: Array[String] = []
	if float(result.get("attacker_power", 0)) < float(result.get("defender_power", 0)) * 0.7:
		factors.append("our_forces_outnumbered" if role=="attacker" else "enemy_outnumbered")
	if bool(result.get("encircled", false)):
		factors.append("forces_encircled" if role=="attacker" else "enemy_surrounded")
	if float(result.get("supply_mod", 1.0)) < 0.6:
		factors.append("out_of_supply")
	if bool(result.get("air_superiority_attacker", false)):
		factors.append("we_have_air_superiority" if role=="attacker" else "enemy_air_supremacy")
	var adl := str(result.get("air_dominance_level", ""))
	if adl == "full":
		factors.append("overwhelming_air_superiority" if role=="attacker" else "enemy_air_dominance_full")
	elif adl == "partial":
		factors.append("partial_air_advantage" if role=="attacker" else "enemy_partial_air_advantage")
	elif result.get("enemy_air", false) or adl == "none":
		factors.append("enemy_air_presence_limits_ops")
	if result.get("space_strike_bonus", 0.0) > 0.0 or "space" in str(result.get("special","")) or result.get("space_support_active", false):
		factors.append("orbital_strike_support" if role=="attacker" else "enemy_orbital_strike")
		factors.append("space_guided_munitions_precision")
	if "space_capable" in str(result.get("space_wiring", {})):
		factors.append("space_capable_unit_enhanced_by_orbital")
	if "amphib" in str(result.get("special", "")):
		factors.append("amphibious_assault_extra_org_loss")
	if float(result.get("fort_mod", 1.0)) > 1.1:
		factors.append("enemy_fortified" if role=="attacker" else "we_are_fortified_dug_in")
	if result.get("counterattack", false):
		factors.append("enemy_counterattacking")
	# Leader impact
	var ldr := str(result.get("leader_bonus", ""))
	if not ldr.is_empty():
		factors.append("leader_impact_" + ldr.to_lower().replace(" ", "_"))
	var outcome := "Casualties: %s vs %s" % [result.get("attacker_casualties", "?"), result.get("defender_casualties", "?")]
	fm.log_combat(date, province, res_str, factors, str(result.get("leader_name", "")), outcome)
	print("[UNIT COMBAT LOG] %s logged combat at %d: %s factors=%s" % [formation_id, province, res_str, factors])


## World-class enhancement: chain/flanking assault helper for multi-province operations.
## After a successful capture, attempts follow-on assault on an adjacent enemy province from the
## **captured** staging province (attacker station / control after post-capture station update).
## Used by AI demo / harness for better multi-province feel. Returns list of executed results.
func execute_chain_assault_or_flank(
	attacker_tag: String,
	initial_target_pid: int,
	from_pid: int = -1,
	max_chain: int = 2
) -> Array[Dictionary]:
	var results: Array[Dictionary] = []
	var tag := attacker_tag.strip_edges().to_upper()
	var bm_res := execute_province_assault(tag, initial_target_pid, from_pid)
	if not bool(bm_res.get("success", false)):
		return results
	results.append(bm_res)
	# If captured, try up to max_chain adjacent enemy targets from the new (captured) position.
	var first_result: Dictionary = {}
	var captured := false
	if bm_res.has("result") and typeof(bm_res.get("result")) == TYPE_DICTIONARY:
		first_result = bm_res["result"] as Dictionary
		captured = bool(first_result.get("province_control_change", false))
	if not captured or typeof(MapManager) == TYPE_NIL or max_chain <= 0:
		return results
	# Stage follow-ons from the captured province id (post-capture station), not the old border.
	var current_from := int(first_result.get("target_province_id", initial_target_pid))
	if current_from < 0:
		current_from = initial_target_pid
	var adjs: Array = []
	if MapManager.has_method("get_adjacent_provinces"):
		adjs = MapManager.get_adjacent_provinces(current_from, true)
	var chained := 0
	for aidv in adjs:
		if chained >= max_chain:
			break
		var aid := int(aidv)
		if aid == current_from or aid < 0:
			continue
		var p: Province = MapManager.get_province(aid) if MapManager.has_method("get_province") else null
		if p == null or p.is_sea:
			continue
		# Enemy-controlled land only (controller preferred after occupation updates).
		var ctrl := _province_controller_tag(p)
		if ctrl.is_empty() or ctrl == tag:
			continue
		var can2 := can_assault_province(tag, aid, current_from)
		if not bool(can2.get("ok", false)):
			continue
		# Prefer formation already identified at the captured staging (OOB / post-capture station).
		var follow_fid := str(can2.get("formation_id", "")).strip_edges()
		var follow: Dictionary = execute_province_assault(tag, aid, current_from, follow_fid)
		if not bool(follow.get("success", false)):
			continue
		results.append(follow)
		chained += 1
		# If follow-on also captured, advance staging for further chain steps.
		var follow_res: Dictionary = {}
		if follow.has("result") and typeof(follow.get("result")) == TYPE_DICTIONARY:
			follow_res = follow["result"] as Dictionary
		if bool(follow_res.get("province_control_change", false)):
			current_from = aid
		print(
			"[CHAIN/FLANK] Follow-on assault to %d from captured staging %d (step %d); multi-province campaign."
			% [aid, int(first_result.get("target_province_id", initial_target_pid)), chained]
		)
	return results


func _apply_combat_damage_to_formations(_result: Dictionary, _attacker_formation_id: String) -> void:
	# Damage application lives inline in apply_combat_outcome (org/rdy/strength).
	# Kept as a named hook so call sites / future extraction compile under strict Godot 4.7.
	pass


## Write off unit equipment after strength/org damage (ProductionManager unit stockpile).
## Losers take heavier equipment loss; winners light wear only if strength dropped.
func _apply_combat_equipment_loss_for_formation(
	formation_id: String,
	strength_before: float,
	strength_after: float,
	is_winner: bool,
	prolonged: bool = false,
) -> Dictionary:
	if formation_id.is_empty():
		return {}
	if typeof(ProductionManager) == TYPE_NIL or not ProductionManager.has_method("apply_combat_equipment_loss"):
		return {}
	var before := maxf(strength_before, 0.01)
	var after := clampf(strength_after, 0.0, 1.0)
	var drop_frac := clampf(1.0 - (after / before), 0.0, 1.0)
	var severity := 0.0
	if is_winner:
		# Winners: light equipment wear only when strength actually dropped.
		severity = drop_frac * 0.35
		if severity < 0.08:
			return {}
	else:
		# Losers: meaningful write-off even if strength clamp softens the drop.
		severity = maxf(drop_frac, 0.4)
		severity = clampf(severity, 0.35, 0.95)
	if prolonged:
		severity *= 0.7
	return ProductionManager.apply_combat_equipment_loss(formation_id, severity)


func apply_combat_outcome(
	result: Dictionary,
	attacker_formation_id: String,
	from_province_id: int,
) -> void:
	var target_pid := int(result.get("target_province_id", result.get("province_id", -1)))
	var attacker_tag := str(result.get("attacker_tag", "")).strip_edges().to_upper()
	var captured := bool(result.get("province_control_change", false))
	var winner := str(result.get("winner", ""))
	# Apply persistent org/readiness damage to the actual live formations (main loop combat now has lasting effects).
	_apply_combat_damage_to_formations(result, attacker_formation_id)

	# === Balance integration: apply persistent org/readiness/strength damage here (from BM as per design)
	# Loser heavier losses (strength hit), winner lighter org/rdy hit. Recovery via Supply daily (infra/supply mod).
	# Unit equipment on hand is also written off with damage (equip→fight→loss→stockpile rebuild loop).
	# This makes combat "have teeth", feeds AAR logs + inspector stationed units state.
	if typeof(LeaderManager) != TYPE_NIL:
		var att_f: Formation = LeaderManager.get_formation(attacker_formation_id) if not attacker_formation_id.is_empty() else null
		var def_fid := str(result.get("defender_formation_id", ""))
		var def_f: Formation = LeaderManager.get_formation(def_fid) if not def_fid.is_empty() else null
		var w := winner
		var prolonged := "prolonged" in str(result.get("outcome", "")).to_lower() or str(result.get("outcome", "")) in ["prolonged_attrition", "prolonged_stalemate"]
		var dmg_line := "[COMBAT DAMAGE] "
		if att_f != null:
			var is_win := (w == "attacker")
			var org_loss := 0.09 if is_win else 0.27
			var rdy_loss := 0.07 if is_win else 0.22
			if prolonged:
				org_loss *= 0.55  # prolonged fights (high org def, similar strength, urban/fort) last longer, less quick decisive damage
				rdy_loss *= 0.55
			var att_str_before := float(att_f.strength) if "strength" in att_f else 1.0
			att_f.organization = clampf(att_f.organization * (1.0 - org_loss + randf() * 0.04), 0.22, 1.0)
			att_f.readiness = clampf(att_f.readiness * (1.0 - rdy_loss + randf() * 0.04), 0.28, 1.0)
			if not is_win:
				att_f.strength = clampf(att_f.strength * (0.72 + randf() * 0.12), 0.35, 1.0)
			att_f.is_in_combat = true
			_apply_combat_equipment_loss_for_formation(
				attacker_formation_id, att_str_before, float(att_f.strength), is_win, prolonged
			)
			dmg_line += "ATT %s: org=%.2f rdy=%.2f str=%.2f ; " % [attacker_formation_id, att_f.organization, att_f.readiness, att_f.strength]
		if def_f != null:
			var is_win_def := (w == "defender")
			var org_loss_d := 0.26 if not is_win_def else 0.10
			var rdy_loss_d := 0.21 if not is_win_def else 0.08
			if prolonged:
				org_loss_d *= 0.5
				rdy_loss_d *= 0.5
			var def_str_before := float(def_f.strength) if "strength" in def_f else 1.0
			def_f.organization = clampf(def_f.organization * (1.0 - org_loss_d + randf() * 0.04), 0.22, 1.0)
			def_f.readiness = clampf(def_f.readiness * (1.0 - rdy_loss_d + randf() * 0.04), 0.28, 1.0)
			if not is_win_def:
				def_f.strength = clampf(def_f.strength * (0.62 + randf() * 0.12), 0.30, 1.0)
			def_f.is_in_combat = true
			_apply_combat_equipment_loss_for_formation(
				def_fid, def_str_before, float(def_f.strength), is_win_def, prolonged
			)
			dmg_line += "DEF %s: org=%.2f rdy=%.2f str=%.2f" % [def_fid, def_f.organization, def_f.readiness, def_f.strength]
		if att_f != null or def_f != null:
			print(dmg_line + (" (prolonged - reduced losses, lasts longer)" if prolonged else ""))

	if captured and target_pid >= 0 and typeof(MapManager) != TYPE_NIL:
		var previous_owner := ""
		var previous_controller := ""
		var live_cap: Province = MapManager.get_province(target_pid) if MapManager.has_method("get_province") else null
		if live_cap != null:
			previous_owner = str(live_cap.owner_tag).strip_edges().to_upper()
			previous_controller = _province_controller_tag(live_cap)
		result["previous_owner_tag"] = previous_owner
		result["previous_controller_tag"] = previous_controller
		MapManager.update_province_owner(target_pid, attacker_tag, attacker_tag, false)
		var owner_now := previous_owner
		var ctrl_now := previous_controller
		var after_cap: Province = MapManager.get_province(target_pid) if MapManager.has_method("get_province") else null
		if after_cap != null:
			owner_now = str(after_cap.owner_tag).strip_edges().to_upper()
			ctrl_now = _province_controller_tag(after_cap)
		print(
			"MAIN_FIX1_CAPTURE_SRC who=BattleManager.apply_combat_outcome pid=%d attacker=%s prev_owner=%s prev_ctrl=%s now_owner=%s now_ctrl=%s"
			% [target_pid, attacker_tag, previous_owner, previous_controller, owner_now, ctrl_now]
		)
		if _offense_enabled() and (previous_owner != owner_now or previous_controller != ctrl_now):
			if previous_owner != owner_now and not previous_owner.is_empty():
				offense_note_control(owner_now, previous_owner)
			if previous_controller != ctrl_now and not previous_controller.is_empty() and previous_controller != previous_owner:
				offense_note_control(ctrl_now, previous_controller)
		# Capture advances the attacker's land station onto the taken province so OOB /
		# can_assault / get_land_divisions see them on the new border (not still on from_pid).
		_station_attacker_on_captured_province(attacker_formation_id, target_pid, attacker_tag)
		# Defenders cannot remain stationed on a province they just lost.
		_displace_defender_from_captured_province(result, target_pid)
		_notify_map_refresh(
			int(result.get("target_province_id", target_pid)),
			int(result.get("from_province_id", from_province_id)),
			int(result.get("retreat_province_id", -1)),
		)
		# MAIN-FIX-1: toast only when owner actually became the attacker.
		if previous_owner != attacker_tag and owner_now == attacker_tag:
			_post_battle_news(result, true)
		elif previous_controller != ctrl_now and previous_owner == owner_now:
			print(
				"MAIN_FIX1_CAPTURE_SRC who=BattleManager.apply_combat_outcome skip=controller_only pid=%d"
				% target_pid
			)
	elif winner == "attacker":
		_post_battle_news(result, false)
	elif winner == "defender":
		_post_battle_news(result, false)


## After ownership flips, station the assaulting land formation on the captured province.
## FormationMovement→SupplyManager may fail under headless/-s (no network, no division template
## for OOB fids); LeaderManager.stationed_province_id is the combat OOB source of truth and
## must still advance.
func _station_attacker_on_captured_province(
	attacker_formation_id: String,
	target_pid: int,
	attacker_tag: String,
) -> void:
	if attacker_formation_id.is_empty() or target_pid < 0:
		return
	var tag := attacker_tag.strip_edges().to_upper()
	var moved := false
	if typeof(FormationMovement) != TYPE_NIL and not _interactive_light_sim():
		var res: Dictionary = FormationMovement.move_formation_to_province(
			attacker_formation_id, target_pid, tag,
		)
		moved = bool(res.get("ok", false))
	elif typeof(SupplyManager) != TYPE_NIL and SupplyManager.has_method("move_formation_to_province"):
		var res2: Dictionary = SupplyManager.move_formation_to_province(
			attacker_formation_id, target_pid, tag,
		)
		moved = bool(res2.get("ok", false))
	if typeof(LeaderManager) != TYPE_NIL:
		var f: Formation = LeaderManager.get_formation(attacker_formation_id)
		if f != null:
			f.stationed_province_id = target_pid
	# Keep SupplyManager deployment registry aligned when move pipeline could not run fully.
	if not moved and typeof(SupplyManager) != TYPE_NIL:
		SupplyManager.division_deployments[attacker_formation_id] = {
			"province_id": target_pid,
			"country_tag": tag,
			"order_type": "move_to_province",
		}


## After capture, defender land formations leave the lost province. Prefer adjacent friendly
## land still controlled by the defender; else any remaining friendly land; else clear station (-1).
func _displace_defender_from_captured_province(result: Dictionary, captured_pid: int) -> void:
	if captured_pid < 0 or typeof(LeaderManager) == TYPE_NIL:
		return
	var def_tag := str(result.get("defender_tag", "")).strip_edges().to_upper()
	var def_fid := str(result.get("defender_formation_id", "")).strip_edges()
	var retreat_pid := _pick_defender_retreat_province(captured_pid, def_tag)
	result["retreat_province_id"] = retreat_pid

	var seen: Dictionary = {}
	var to_move: Array[Formation] = []
	if not def_fid.is_empty():
		var combat_def: Formation = LeaderManager.get_formation(def_fid)
		if combat_def != null:
			to_move.append(combat_def)
			seen[def_fid] = true
	if not def_tag.is_empty() and LeaderManager.has_method("get_formations_for_country"):
		var country_forms: Array = LeaderManager.get_formations_for_country(def_tag)
		for f_any in country_forms:
			var f: Formation = f_any as Formation
			if f == null:
				continue
			var fid := str(f.formation_id) if "formation_id" in f else ""
			if fid.is_empty() or seen.has(fid):
				continue
			if "stationed_province_id" in f and int(f.stationed_province_id) == captured_pid:
				if f.has_method("get_category") and str(f.get_category()) != "land":
					continue
				to_move.append(f)
				seen[fid] = true

	for f2 in to_move:
		if f2 == null or not ("stationed_province_id" in f2):
			continue
		# Only displace if still on the lost province (or combat defender always leaves capture).
		var was_on_capture := int(f2.stationed_province_id) == captured_pid
		var is_combat_def := not def_fid.is_empty() and str(f2.formation_id) == def_fid
		if not was_on_capture and not is_combat_def:
			continue
		f2.stationed_province_id = retreat_pid
		var move_fid := str(f2.formation_id) if "formation_id" in f2 else ""
		if move_fid.is_empty():
			continue
		if retreat_pid >= 0 and not def_tag.is_empty():
			var moved := false
			if typeof(FormationMovement) != TYPE_NIL and not _interactive_light_sim():
				var res: Dictionary = FormationMovement.move_formation_to_province(
					move_fid, retreat_pid, def_tag,
				)
				moved = bool(res.get("ok", false))
			if not moved and typeof(SupplyManager) != TYPE_NIL:
				SupplyManager.division_deployments[move_fid] = {
					"province_id": retreat_pid,
					"country_tag": def_tag,
					"order_type": "move_to_province",
				}
				# Station already set above; move may fail without templates.
				f2.stationed_province_id = retreat_pid
		elif typeof(SupplyManager) != TYPE_NIL and SupplyManager.division_deployments.has(move_fid):
			SupplyManager.division_deployments.erase(move_fid)
		result["defender_retreated"] = true
		print(
			"[CAPTURE RETREAT] %s (%s) leaves province %d → station=%d"
			% [move_fid, def_tag, captured_pid, retreat_pid]
		)


## Pick a remaining friendly land province for a defender forced off a captured id.
## Prefer land-adjacent still controlled by def_tag; else any controlled land; else -1.
func _pick_defender_retreat_province(captured_pid: int, defender_tag: String) -> int:
	var tag := defender_tag.strip_edges().to_upper()
	if tag.is_empty() or typeof(MapManager) == TYPE_NIL:
		return -1
	# Adjacent friendly land first (after capture ownership already flipped).
	if MapManager.has_method("get_adjacent_provinces"):
		var adj: Array = MapManager.get_adjacent_provinces(captured_pid, true)
		for apid_v in adj:
			var apid := int(apid_v)
			if apid == captured_pid or apid < 0:
				continue
			if _province_controlled_by(apid, tag):
				var p: Province = MapManager.get_province(apid) if MapManager.has_method("get_province") else null
				if p != null and p.is_sea:
					continue
				return apid
	# Any remaining friendly-controlled land (non-captured).
	if MapManager.has_method("get_provinces_by_controller"):
		var owned: Array = MapManager.get_provinces_by_controller(tag)
		for pid_v in owned:
			var pid := int(pid_v)
			if pid == captured_pid or pid < 0:
				continue
			var p2: Province = MapManager.get_province(pid) if MapManager.has_method("get_province") else null
			if p2 != null and p2.is_sea:
				continue
			return pid
	elif MapManager.has_method("get_provinces_by_owner"):
		var owned2: Array = MapManager.get_provinces_by_owner(tag)
		for pid_v2 in owned2:
			var pid2 := int(pid_v2)
			if pid2 == captured_pid or pid2 < 0:
				continue
			var p3: Province = MapManager.get_province(pid2) if MapManager.has_method("get_province") else null
			if p3 != null and p3.is_sea:
				continue
			return pid2
	return -1


func _province_controlled_by(province_id: int, tag: String) -> bool:
	if typeof(MapManager) == TYPE_NIL or tag.is_empty():
		return false
	if MapManager.has_method("get_province_controller"):
		return str(MapManager.get_province_controller(province_id)).strip_edges().to_upper() == tag
	var p: Province = MapManager.get_province(province_id) if MapManager.has_method("get_province") else null
	if p == null:
		return false
	var c := str(p.controller_tag).strip_edges().to_upper()
	if c.is_empty():
		c = str(p.owner_tag).strip_edges().to_upper()
	return c == tag

## Main-loop AI battle initiation helper (for 50+ turn playtest integration).
## Called from TimeManager daily for non-player major powers to keep world alive with wars.
## Uses existing can_assault + execute logic; limited to 1-2 actions per major per day to avoid spam.
## AI targets based on simple adjacent non-owned (later: supply/infra/org scoring + ascend geo).
func simulate_daily_ai_combat() -> void:
	# World-class main-loop AI battle initiation (promoted from F10 harness _simulate_ai_combat_turn base).
	# Called daily by TimeManager for 50+ turn integrated playtesting (auto wars for AI nations, not debug-only).
	# Uses real BattleManager paths (can/execute + chain/flank) + supply/infra/org + weather-aware target choice.
	# Limited actions to keep balanced (no spam); respects player; logs for harness evidence.
	if typeof(MapManager) == TYPE_NIL or typeof(LeaderManager) == TYPE_NIL:
		return
	var majors := ["GER", "SOV", "USA", "ENG", "FRA", "ITA", "JAP", "POL"]
	var player_tag := "USA"
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		var pt := str(LeaderManager.call("get_player_country_tag"))
		if not pt.is_empty():
			player_tag = pt
	var actions := 0
	var max_actions := 3  # polish cap for 50+ turn stability
	for tag in majors:
		if tag == player_tag or actions >= max_actions:
			continue
		var owned: Array = MapManager.call("get_provinces_by_owner", tag) if MapManager.has_method("get_provinces_by_owner") else []
		if owned.is_empty():
			continue
		var did_one := false
		for pidv in owned:
			if did_one or actions >= max_actions: break
			var pid := int(pidv)
			var adjs: Array = MapManager.call("get_adjacent_provinces", pid) if MapManager.has_method("get_adjacent_provinces") else []
			# World-class AI target choice: score based on supply/infra/org (low = attractive/weak) + weather (avoid mud/snow for attacker) + ascend geo stub.
			var scored_targets: Array = []
			for aidv in adjs:
				var aid := int(aidv)
				var p: Province = MapManager.get_province(aid) if MapManager.has_method("get_province") else null
				if p == null or p.is_sea or p.owner_tag == tag or p.owner_tag == "": continue
				var score := 1.0
				# Infra/supply/dev low = easier target or valuable weak hold
				if p.infrastructure < 3: score += 0.8
				if p.development_level < 2: score += 0.6
				if typeof(SupplyManager) != TYPE_NIL and SupplyManager.has_method("get_depot_state"):
					var dep = SupplyManager.call("get_depot_state", aid)
					if dep and "current_stock" in dep and "throughput_capacity" in dep and dep.throughput_capacity > 0:
						if float(dep.current_stock) / dep.throughput_capacity < 0.3: score += 0.7
				# Low org/strength defender formations
				if typeof(LeaderManager) != TYPE_NIL:
					var defs := LeaderManager.get_formations_for_country(p.owner_tag)
					for df in defs:
						if df and ("stationed_province_id" in df) and int(df.stationed_province_id if "stationed_province_id" in df else (df.get("stationed_province_id") if df.has_method("get") else -1)) == aid:
							var o := float(df.organization if "organization" in df else (df.get("organization") if df.has_method("get") else 1.0))
							var s := float(df.strength if "strength" in df else (df.get("strength") if df.has_method("get") else 1.0))
							if o < 0.6: score += 1.2
							if s < 0.7: score += 0.9
							break
				# Weather-aware: penalize if mud/snow heavy for attacker mobility (full tie)
				if typeof(WeatherManager) != TYPE_NIL and WeatherManager.has_method("get_movement_multiplier"):
					var move_mult := float(WeatherManager.call("get_movement_multiplier", aid))
					if move_mult < 0.7: score -= 0.8  # avoid bad weather for this assault decision
				# Ascendancy geo stub tie (from DESIGN/MAP): slight score for high geo value (river/choke/full region) if method
				if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_geo_ascendancy_mod"):
					var geo_b := float(MapManager.call("get_geo_ascendancy_mod", aid, tag))
					if geo_b > 1.0: score += (geo_b - 1.0) * 0.5
				scored_targets.append({"pid": aid, "from": pid, "score": score})
			scored_targets.sort_custom(func(a, b): return a.score > b.score)
			for st in scored_targets:
				if did_one or actions >= max_actions: break
				var aid := int(st.pid)
				var fromp := int(st.from)
				var can: Dictionary = can_assault_province(tag, aid, fromp)
				if bool(can.get("ok", false)):
					var chain_results: Array = []
					if has_method("execute_chain_assault_or_flank"):
						chain_results = execute_chain_assault_or_flank(tag, aid, fromp, 1)
					else:
						var res: Dictionary = execute_province_assault(tag, aid, fromp)
						chain_results = [res] if res.get("success", false) else []
					for r in chain_results:
						print("[AI DAILY COMBAT] %s assaulted (chain/flank, score=%.1f) pid %d from %d -> success=%s capture=%s (weather/infra/org aware; main-loop auto for 50+ turns)" % [
							tag, st.score, aid, fromp, r.get("success", false), (r.get("result", {}) if typeof(r.get("result",{}))==TYPE_DICTIONARY else {}).get("province_control_change", false)
						])
						actions += 1
					did_one = true
					break
	if actions > 0:
		print("[AI DAILY COMBAT] Total AI assaults this daily tick: %d (promoted/polished for integrated playtest; non-debug main loop)" % actions)

## Internal strategic impl (rich context + full resolver phases). Public wrappers delegate.
func _do_naval_engagement(
	attacker_tag: String,
	defender_tag: String,
	sea_province_id: int,
	range_mod: float = 1.0,
	sub_heavy: bool = false,
	closer_engagement: bool = false,
) -> Dictionary:
	if typeof(MapManager) == TYPE_NIL:
		return {"success": false, "reason": "no map"}
	var sea_p: Province = MapManager.get_province(sea_province_id)
	if sea_p == null or not sea_p.is_sea:
		return {"success": false, "reason": "not sea province"}
	# Query real formations for orders, assets, leaders (full integration)
	var attacker_order := Formation.NAVAL_ORDER_NONE
	var defender_order := Formation.NAVAL_ORDER_NONE
	var atk_leader_bonus := 0.0
	var def_leader_bonus := 0.0
	var atk_traits := ""
	var def_traits := ""
	var atk_fuel := 0.85  # proxy; Supply will pass real
	var def_fuel := 0.85
	var atk_org := 0.9
	var def_org := 0.9
	var init_atk := 0.5
	var init_def := 0.5
	var atk_assets := ""
	var def_assets := ""
	var air_recon_atk := 0.0
	var air_recon_def := 0.0
	var jam_atk := 0.0  # defender jamming vs atk
	var jam_def := 0.0
	if typeof(LeaderManager) != TYPE_NIL:
		for f in LeaderManager.get_formations_for_country(attacker_tag):
			if f and f.get_category() == "naval":
				attacker_order = f.current_naval_order
				atk_assets = str(f.name) + " " + str(f.naval_design_id)
				if f.has_leader() and typeof(LeaderManager) != TYPE_NIL:
					var lid := f.leader_id
					var l := LeaderManager.get_leader(lid)
					if l:
						atk_leader_bonus = l.get_attack_modifier() * 0.8 + l.get_terrain_modifier("sea")
						atk_traits = str(l.traits if "traits" in l else "")
						init_atk = l.get_initiative_modifier() * 5.0 + 0.5
				if "fuel" in f or f.has_method("get"):
					atk_fuel = clamp(float(f.get("fuel_level") if f.has("fuel_level") else 0.85), 0.3, 1.1)
				atk_org = float(f.organization) if "organization" in f else 0.9
				# Air attached for recon/strike
				if f.attached_air_formation_id != "":
					air_recon_atk += 0.9
				break
		for f in LeaderManager.get_formations_for_country(defender_tag):
			if f and f.get_category() == "naval":
				defender_order = f.current_naval_order
				def_assets = str(f.name) + " " + str(f.naval_design_id)
				if f.has_leader() and typeof(LeaderManager) != TYPE_NIL:
					var lid := f.leader_id
					var l := LeaderManager.get_leader(lid)
					if l:
						def_leader_bonus = l.get_attack_modifier() * 0.8 + l.get_terrain_modifier("sea")
						def_traits = str(l.traits if "traits" in l else "")
						init_def = l.get_initiative_modifier() * 5.0 + 0.5
				if "fuel" in f or f.has_method("get"):
					def_fuel = clamp(float(f.get("fuel_level") if f.has("fuel_level") else 0.85), 0.3, 1.1)
				def_org = float(f.organization) if "organization" in f else 0.9
				if f.attached_air_formation_id != "":
					air_recon_def += 0.9
				break
	# National chief navy bonus (from LeaderManager)
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_national_bonuses"):
		var nb := LeaderManager.get_national_bonuses(attacker_tag)
		atk_leader_bonus += float(nb.get("naval_combat", 0.0))
		nb = LeaderManager.get_national_bonuses(defender_tag)
		def_leader_bonus += float(nb.get("naval_combat", 0.0))
	var context := {
		"attacker": attacker_tag,
		"defender": defender_tag,
		"sea_pid": sea_province_id,
		"range_mod": range_mod,
		"sub_heavy": sub_heavy,
		"weather_vis": 1.0,
		"chokepoint": false,
		"attacker_order": attacker_order,
		"defender_order": defender_order,
		"leader_atk_bonus": atk_leader_bonus,
		"leader_def_bonus": def_leader_bonus,
		"atk_traits": atk_traits,
		"def_traits": def_traits,
		"fuel_atk": atk_fuel,
		"fuel_def": def_fuel,
		"org_atk": atk_org,
		"org_def": def_org,
		"initiative_atk": init_atk,
		"initiative_def": init_def,
		"atk_assets": atk_assets,
		"def_assets": def_assets,
		"air_recon_atk": air_recon_atk,
		"air_recon_def": air_recon_def,
		"jam_atk": jam_atk,
		"jam_def": jam_def,
		"year": (TimeManager.get_current_year() if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_current_year") else 1942),
	}
	if typeof(WeatherManager) != TYPE_NIL:
		if WeatherManager.has_method("get_naval_spotting_visibility"):
			context["weather_vis"] = WeatherManager.get_naval_spotting_visibility(sea_province_id)
		# Pure naval spot mult also stored for resolver/UI (weather expand live path).
		if WeatherManager.has_method("get_naval_spot_weather_multiplier"):
			context["naval_spot_weather_mult"] = float(WeatherManager.get_naval_spot_weather_multiplier(sea_province_id))
			# Blend pure mult into weather_vis when spotting API missing pure base.
			if not context.has("weather_vis"):
				context["weather_vis"] = float(context["naval_spot_weather_mult"])
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("has_strategic_chokepoint"):
		context["chokepoint"] = MapManager.has_strategic_chokepoint(sea_province_id)
	# Adjust base powers (orders + sub/range will be re-applied richer in resolver)
	var atk_power := 1.0 + (0.4 if not sub_heavy else 0.15)
	var def_power := 1.0 + (0.25 if sub_heavy else 0.08)
	# Range/order proxy pre-mod (resolver does full)
	if range_mod < 0.6 or closer_engagement or attacker_order in [Formation.NAVAL_ORDER_AMBUSH, Formation.NAVAL_ORDER_SEARCH_AND_DESTROY]:
		if sub_heavy:
			def_power *= 1.22
		else:
			atk_power *= 0.92
	else:
		atk_power *= range_mod
	# Enrich from Supply combat presence if avail (air/naval totals for recon/strike power)
	var sm := get_node_or_null("/root/SupplyManager")
	if sm != null and sm.has_method("get_combat_presence_registry"):
		var reg: Variant = sm.call("get_combat_presence_registry")
		if reg != null:
			var rpt: Variant = reg.get_report(sea_province_id)
			if rpt != null:
				# Add air for recon/strike
				var att_air := float(rpt.air_by_tag.get(attacker_tag, 0.0)) if "air_by_tag" in rpt else 0.0
				var def_air := 0.0
				if "air_by_tag" in rpt:
					for tg in rpt.air_by_tag.keys():
						if str(tg) != attacker_tag: def_air += float(rpt.air_by_tag[tg])
				context["air_recon_atk"] = max(float(context.get("air_recon_atk",0)), att_air * 0.08)
				context["air_recon_def"] = max(float(context.get("air_recon_def",0)), def_air * 0.08)
				# Naval strength proxy
				var n_atk := float(rpt.naval_strength.get(attacker_tag, 0.0)) if "naval_strength" in rpt else 0.0
				var n_def := float(rpt.naval_strength.get(defender_tag, 0.0)) if "naval_strength" in rpt else 0.0
				atk_power += n_atk * 0.06
				def_power += n_def * 0.06
	# Use resolver (now full phased)
	var result := {"success": true, "type": "naval_engagement", "context": context}
	if _resolver and _resolver.has_method("resolve_naval_engagement"):
		result = _resolver.resolve_naval_engagement(context, atk_power, def_power)
	else:
		# Fallback simple
		var total = atk_power + def_power
		var atk_win = randf() < (atk_power / total)
		result["winner"] = attacker_tag if atk_win else defender_tag
		result["naval_casualties"] = randf() * 0.3
		result["range_engagement"] = "close" if (range_mod < 0.6 or closer_engagement) else "stand_off"
		print("Naval engagement resolved (demo): %s vs %s at %s range (vis %.2f, choke %s, sub %s, closer_order=%s, orders %s/%s) -> winner %s" % [attacker_tag, defender_tag, result["range_engagement"], context["weather_vis"], context["chokepoint"], sub_heavy, closer_engagement, context.get("attacker_order",""), context.get("defender_order",""), result["winner"]])
	battle_resolved.emit(result)
	return result

## Public 6-param strategic entry (for code calling with range/sub/closer). Delegates to rich internal.
func execute_naval_engagement(
	attacker_tag: String,
	defender_tag: String,
	sea_province_id: int,
	range_mod: float = 1.0,
	sub_heavy: bool = false,
	closer_engagement: bool = false,
) -> Dictionary:
	return _do_naval_engagement(attacker_tag, defender_tag, sea_province_id, range_mod, sub_heavy, closer_engagement)


func get_divisions_at_province(province_id: int, country_tag: String) -> Array[Dictionary]:
	## Prefer SupplyManager deployments (template-backed), then world_full OOB land stations
	## on LeaderManager (formation_id like GER_formation_0 without DivisionTemplate).
	var out: Array[Dictionary] = []
	if typeof(SupplyManager) != TYPE_NIL and SupplyManager.has_method("get_land_divisions_at_province"):
		out = SupplyManager.get_land_divisions_at_province(province_id, country_tag)
	if not out.is_empty():
		return out
	return _land_formations_stationed_at(province_id, country_tag)


## Land divisions/garrisons stationed via Formation.stationed_province_id (scenario OOB path).
func _land_formations_stationed_at(province_id: int, country_tag: String) -> Array[Dictionary]:
	var tag := country_tag.strip_edges().to_upper()
	var out: Array[Dictionary] = []
	if province_id <= 0 or tag.is_empty() or typeof(LeaderManager) == TYPE_NIL:
		return out
	if not LeaderManager.has_method("get_formations_for_country"):
		return out
	for f in LeaderManager.get_formations_for_country(tag):
		if f == null:
			continue
		var ftype := str(f.formation_type) if "formation_type" in f else ""
		if ftype != Formation.TYPE_DIVISION and ftype != Formation.TYPE_GARRISON:
			continue
		var sid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		if sid != province_id:
			continue
		var fid := str(f.formation_id) if "formation_id" in f else ""
		if fid.is_empty():
			continue
		var display := str(f.name) if "name" in f and not str(f.name).is_empty() else fid
		out.append({
			"formation_id": fid,
			"display_name": display,
			"country_tag": tag,
			"stationed_province_id": province_id,
		})
	return out


func _validate_attack_source(
	attacker_tag: String,
	from_province_id: int,
	target_province_id: int,
) -> Dictionary:
	if typeof(MapManager) == TYPE_NIL:
		return {"ok": false, "reason": "MapManager unavailable"}

	if from_province_id == target_province_id:
		return {"ok": false, "reason": "Same province"}

	var from_prov: Province = MapManager.get_province(from_province_id)
	if from_prov == null:
		return {"ok": false, "reason": "Staging province not found"}

	if _province_controller_tag(from_prov) != attacker_tag:
		return {"ok": false, "reason": "Staging province not controlled by attacker"}

	if not _provinces_adjacent(from_province_id, target_province_id):
		return {"ok": false, "reason": "Target not adjacent to staging province"}

	var divisions := get_divisions_at_province(from_province_id, attacker_tag)
	if divisions.is_empty():
		return {"ok": false, "reason": "No division at staging province %d" % from_province_id}

	var best := _pick_strongest_division(divisions, from_prov, attacker_tag)
	return {
		"ok": true,
		"from_province_id": from_province_id,
		"from_province_name": from_prov.name,
		"formation_id": str(best.get("formation_id", "")),
		"division_name": str(best.get("display_name", "")),
		"attack_power": float(best.get("attack_power", 0.0)),
	}

func _pick_strongest_division(
	divisions: Array[Dictionary],
	from_prov: Province,
	attacker_tag: String,
) -> Dictionary:
	var best: Dictionary = divisions[0]
	var best_power := -1.0
	for entry in divisions:
		var fid := str(entry.get("formation_id", ""))
		var power := _estimate_attack_power(fid, from_prov, attacker_tag)
		entry["attack_power"] = power
		if power > best_power:
			best_power = power
			best = entry
	return best


func _estimate_attack_power(formation_id: String, province: Province, country_tag: String) -> float:
	if _resolver == null:
		return 0.0
	var terrain: String = province.terrain if province != null and province.terrain != "" else "plains"
	var pid := province.id if province != null else -1
	# Demo: use effective child terrain if sample subdiv applied
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_effective_terrain_for_demo"):
		var eff := MapManager.get_effective_terrain_for_demo(pid)
		if eff != terrain:
			terrain = eff
	var dev := province.development_level if province != null else -1
	var infra := province.infrastructure if province != null else -1
	# unit_id + army_id both = formation_id so on-hand equipment shortages apply (same as assault resolve).
	var stats: Dictionary = _resolver.get_effective_combat_power(
		formation_id, formation_id, formation_id, terrain, pid, dev, infra,
	)
	return float(stats.get("soft_attack", 0.0)) + float(stats.get("hard_attack", 0.0)) * 1.6


func _build_attacker_formation(formation_id: String, country_tag: String, from_pid: int) -> Formation:
	var formation := _formation_from_id(formation_id, country_tag)
	formation.stationed_province_id = from_pid
	formation.name = formation.name if not formation.name.is_empty() else "Attacker"
	return formation


func _build_defender_formation(target: Province, defender_tag: String) -> Formation:
	var tag := defender_tag.strip_edges().to_upper()
	if tag.is_empty():
		tag = _province_defender_tag(target)

	var deployed := get_divisions_at_province(target.id, tag)
	if not deployed.is_empty():
		var pick := _pick_strongest_division(deployed, target, tag)
		var fid := str(pick.get("formation_id", ""))
		var formation := _formation_from_id(fid, tag)
		formation.stationed_province_id = target.id
		formation.name = formation.name if not formation.name.is_empty() else "Defender"
		return formation

	var garrison_id := _garrison_template_for_country(tag)
	var garrison := Formation.new()
	garrison.formation_id = garrison_id
	garrison.country_tag = tag
	garrison.formation_type = Formation.TYPE_GARRISON
	garrison.name = "%s Garrison" % tag
	garrison.stationed_province_id = target.id
	garrison.organization = 1.0
	garrison.readiness = 1.0
	garrison.strength = 1.0
	return garrison


func _formation_from_id(formation_id: String, country_tag: String) -> Formation:
	if typeof(LeaderManager) != TYPE_NIL:
		var existing := LeaderManager.get_formation(formation_id)
		if existing != null:
			return existing
	var created := Formation.new()
	created.formation_id = formation_id
	created.country_tag = country_tag
	created.formation_type = Formation.TYPE_DIVISION
	created.name = formation_id
	created.organization = 1.0
	created.readiness = 1.0
	created.strength = 1.0
	return created


func _garrison_template_for_country(country_tag: String) -> String:
	match country_tag.strip_edges().to_upper():
		"GER":
			return "german_infantry_division_1943"
		"USA":
			return "us_infantry_div_ww2"
		"SRB", "CRO", "YUG", "SLO", "HUN", "BGR":
			return "german_infantry_division_1943_mixed"
		_:
			return DEFAULT_GARRISON_TEMPLATE


func _provinces_adjacent(a: int, b: int) -> bool:
	if typeof(MapManager) == TYPE_NIL:
		return false
	for nid in MapManager.get_adjacent_provinces(a):
		if int(nid) == b:
			return true
	return false


func _province_controller_tag(province: Province) -> String:
	if province == null:
		return ""
	var ctrl := province.controller_tag.strip_edges().to_upper()
	if not ctrl.is_empty():
		return ctrl
	return province.owner_tag.strip_edges().to_upper()


func _province_defender_tag(province: Province) -> String:
	return _province_controller_tag(province)


func _notify_map_refresh(target_pid: int = -1, from_pid: int = -1, retreat_pid: int = -1) -> void:
	var tree := get_tree()
	if tree == null:
		return
	var pid := int(target_pid)
	var from := int(from_pid)
	var retreat := int(retreat_pid)
	for mr in tree.get_nodes_in_group("map_renderer"):
		# Prefer light capture refresh — full-board rebuild freezes world_accurate.
		if mr.has_method("refresh_after_capture_light"):
			mr.call_deferred("refresh_after_capture_light", pid, from, retreat)
		elif mr.has_method("_update_unit_icons_for_pids"):
			mr.call_deferred("_update_unit_icons_for_pids", [pid, from, retreat])


func _post_battle_news(result: Dictionary, captured: bool) -> void:
	if typeof(LeaderEventUI) == TYPE_NIL or not LeaderEventUI.has_method("post_news"):
		return
	var attacker := str(result.get("attacker_tag", "?")).strip_edges().to_upper()
	var defender := str(result.get("defender_tag", "?")).strip_edges().to_upper()
	var outcome := str(result.get("outcome", result.get("winner", "battle")))
	var target_name := ""
	var pid := int(result.get("target_province_id", result.get("province_id", -1)))
	var owner_now := ""
	var ctrl_now := ""
	if typeof(MapManager) != TYPE_NIL and pid >= 0:
		var p: Province = MapManager.get_province(pid)
		if p != null:
			target_name = campaign_province_display_name(pid, p.name)
			owner_now = str(p.owner_tag).strip_edges().to_upper()
			ctrl_now = _province_controller_tag(p)
	else:
		target_name = campaign_province_display_name(pid, target_name)
	# MAIN-FIX-1: toast a capture only when owner_tag actually became the attacker.
	# Liberation (we own it, the enemy still controls it) is the controller exception.
	# Wording is "Poland captured Elbing from Germany" (+ " (undefended)" on empty hex).
	if captured:
		var previous_owner := str(result.get("previous_owner_tag", defender)).strip_edges().to_upper()
		var previous_ctrl := str(result.get("previous_controller_tag", previous_owner)).strip_edges().to_upper()
		var attacker_holds := owner_now == attacker or ctrl_now == attacker
		var flipped := previous_owner != owner_now or previous_ctrl != ctrl_now
		print(
			"MAIN_FIX1_CAPTURE_SRC who=BattleManager._post_battle_news captured=1 attacker=%s defender=%s pid=%d name=%s prev_owner=%s now_owner=%s prev_ctrl=%s now_ctrl=%s holds=%s flipped=%s"
			% [attacker, defender, pid, target_name, previous_owner, owner_now, previous_ctrl, ctrl_now, str(attacker_holds), str(flipped)]
		)
		if bool(result.get("liberation", false)) and attacker_holds:
			var from_lib := str(result.get("from_tag", previous_ctrl)).strip_edges().to_upper()
			var title_lib := _capture_notice_title(attacker, target_name, from_lib, bool(result.get("undefended", false)))
			last_capture_notice = title_lib
			print(
				"MAIN_FIX1_CAPTURE_SRC who=BattleManager._post_battle_news post title=%s body=%s"
				% [title_lib, "Province captured"]
			)
			LeaderEventUI.post_news(title_lib, "Province captured", "combat")
			return
		if not attacker_holds or not flipped or previous_owner == attacker:
			print(
				"MAIN_FIX1_CAPTURE_SRC who=BattleManager._post_battle_news skip=no_owner_or_control_flip_to_attacker pid=%d"
				% pid
			)
			return
		if previous_owner == owner_now and previous_ctrl != ctrl_now:
			print(
				"MAIN_FIX1_CAPTURE_SRC who=BattleManager._post_battle_news skip=controller_only pid=%d"
				% pid
			)
			return
		var from_tag := previous_owner if not previous_owner.is_empty() else defender
		var pname := target_name if not target_name.is_empty() else campaign_province_display_name(pid, str(pid))
		var title := _capture_notice_title(attacker, pname, from_tag, bool(result.get("undefended", false)))
		last_capture_notice = title
		print(
			"MAIN_FIX1_CAPTURE_SRC who=BattleManager._post_battle_news post title=%s body=%s"
			% [title, "Province captured"]
		)
		LeaderEventUI.post_news(title, "Province captured", "combat")
		return
	var title_b := "Battle: %s" % outcome
	var body_b := "%s vs %s at %s" % [attacker, defender, target_name if not target_name.is_empty() else str(pid)]
	print(
		"MAIN_FIX1_CAPTURE_SRC who=BattleManager._post_battle_news post title=%s body=%s"
		% [title_b, body_b]
	)
	LeaderEventUI.post_news(title_b, body_b, "combat")


func _capture_notice_title(attacker: String, place: String, from_tag: String, undefended: bool) -> String:
	var title := "%s captured %s from %s" % [
		_country_display_name(attacker),
		place,
		_country_display_name(from_tag),
	]
	if undefended:
		title += " (undefended)"
	return title


func _country_display_name(tag: String) -> String:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return "?"
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_country"):
		var c: Variant = MapManager.get_country(t)
		if c is Dictionary:
			var nm := str((c as Dictionary).get("name", "")).strip_edges()
			if not nm.is_empty() and nm.to_upper() != t:
				return nm
	if t == "GER":
		return "Germany"
	if t == "POL":
		return "Poland"
	if t == "FRA":
		return "France"
	if t == "ENG":
		return "United Kingdom"
	if t == "LUX":
		return "Luxembourg"
	return t

## === HISTORICAL OOB (TestRunner / harness) ===
func force_historical_oob_for_battle(battle_key: String, year: int = 1942, custom_pids: Dictionary = {}) -> Dictionary:
	"""Force realistic OOB at representative provinces for history testing (called by TestRunner sims). Updates owners, deploys formations from templates, assigns historical leaders, seeds air/naval presence, sets weather proxy."""
	print("[BM HIST OOB] Forcing OOB for battle=%s year=%d" % [battle_key, year])
	if typeof(MapManager) == TYPE_NIL or typeof(SupplyManager) == TYPE_NIL or typeof(LeaderManager) == TYPE_NIL:
		return {"ok": false, "reason": "Managers unavailable"}
	var mm := MapManager
	var sm := SupplyManager
	var lm := LeaderManager

	# Defaults / overrides via custom_pids e.g. {"staging": 3, "target": 4}
	var staging := int(custom_pids.get("staging", 3))
	var target := int(custom_pids.get("target", 4))
	var sea := int(custom_pids.get("sea", 999))

	var att_tag := "GER"
	var def_tag := "FRA"
	var att_divs := ["german_infantry_division_1943", "german_infantry_division_1943_mixed"]
	var def_divs := ["us_infantry_div_ww2"]  # proxy; use FRA if templates have country filter
	var air_att := 8.0
	var air_def := 2.0
	var use_subs := false
	var stormy := false

	match battle_key.to_lower():
		"marne", "marne_1914":
			att_tag = "GER"; def_tag = "FRA"
			att_divs = ["german_infantry_division_1943_mixed", "german_infantry_division_1943"]
			def_divs = ["us_infantry_div_ww2"]
			air_att = 0.5; air_def = 0.2  # early air limited
			# 1914 leaders proxy via 1918
		"verdun", "verdun_1916":
			att_tag = "GER"; def_tag = "FRA"
			att_divs = ["german_infantry_division_1943_mixed"]
			def_divs = ["us_infantry_div_ww2"]
			air_att = 1.0; air_def = 0.8
		"stalingrad", "stalingrad_1942":
			att_tag = "GER"; def_tag = "SOV"
			att_divs = ["german_infantry_division_1943_mixed", "german_infantry_division_1943"]
			def_divs = ["us_infantry_div_ww2"]
			air_att = 6.0; air_def = 4.0
			staging = int(custom_pids.get("staging", 31)) # Volgograd proxy
			target = int(custom_pids.get("target", 31))
			stormy = true
		"midway", "midway_1942":
			att_tag = "JAP"; def_tag = "USA"
			att_divs = []
			def_divs = []
			air_att = 15.0; air_def = 12.0
			use_subs = true
			sea = int(custom_pids.get("sea", 999))
			staging = sea; target = sea
		"dday", "d_day", "normandy", "overlord":
			att_tag = "USA"; def_tag = "GER"
			att_divs = ["us_infantry_div_ww2"]
			def_divs = ["german_infantry_division_1943_mixed"]
			air_att = 18.0; air_def = 3.0
			# coastal from custom or default
			staging = int(custom_pids.get("staging", 5)) # proxy coast/ENG
			target = int(custom_pids.get("target", 4)) # Paris area coast proxy

	# Force owners (attacker staging friendly, target enemy)
	if mm.has_method("update_province_owner"):
		mm.call("update_province_owner", staging, att_tag, att_tag, true)
		mm.call("update_province_owner", target, def_tag, def_tag, true)
		if sea != staging:
			mm.call("update_province_owner", sea, "SEA", "SEA", true)  # neutral sea

	# Deploy land forces (use div templates)
	sm.call("ensure_division_formations_for_country", att_tag)
	sm.call("ensure_division_formations_for_country", def_tag)
	for d in att_divs:
		sm.call("move_formation_to_province", d, staging, att_tag)
	for d in def_divs:
		sm.call("move_formation_to_province", d, target, def_tag)

	# Air presence for preview/resolver CAS
	sm.call("clear_force_registry") if sm.has_method("clear_force_registry") else null
	var reg = sm.call("get_combat_presence_registry") if sm.has_method("get_combat_presence_registry") else null
	if reg:
		reg.add_air_presence(target, att_tag, air_att)
		reg.add_air_presence(target, def_tag, air_def)
		if battle_key.to_lower() in ["midway", "dday"]:
			reg.add_naval_presence(sea, att_tag, 12.0 if att_tag=="USA" or att_tag=="JAP" else 8.0, false)
			reg.add_naval_presence(sea, def_tag, 10.0 if def_tag=="USA" or def_tag=="JAP" else 7.0, use_subs)

	# Historical leader assign (use available historical; match era loosely)
	if lm.has_method("get_leaders_for_country"):
		var att_leaders: Variant = lm.call("get_leaders_for_country", att_tag)
		if att_leaders.size() > 0 and att_divs.size() > 0:
			var lid: String = str(att_leaders[0].get("leader_id", "")) if typeof(att_leaders[0]) == TYPE_DICTIONARY else (str(att_leaders[0].leader_id) if "leader_id" in att_leaders[0] else "")
			if lid != "" and lm.has_method("assign_leader_to_formation"):
				lm.call("assign_leader_to_formation", lid, att_divs[0])
		var def_leaders: Variant = lm.call("get_leaders_for_country", def_tag)
		if def_leaders.size() > 0 and def_divs.size() > 0:
			var dlid: String = str(def_leaders[0].get("leader_id", "")) if typeof(def_leaders[0]) == TYPE_DICTIONARY else (str(def_leaders[0].leader_id) if "leader_id" in def_leaders[0] else "")
			if dlid != "" and lm.has_method("assign_leader_to_formation"):
				lm.call("assign_leader_to_formation", dlid, def_divs[0])

	# Weather proxy via Time or WM if settable
	if stormy and typeof(WeatherManager) != TYPE_NIL and WeatherManager.has_method("force_event_for_test"):
		WeatherManager.call("force_event_for_test", target, "blizzard")  # or mud/rain for WWI

	# Time set for leader/tech gating
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("set_current_year"):
		TimeManager.call("set_current_year", year)

	print("[BM HIST OOB] Deployed: %s@%d (%s divs + air %.1f) vs %s@%d (%s divs + air %.1f) sea=%d subs=%s storm=%s" % [att_tag, staging, att_divs, air_att, def_tag, target, def_divs, air_def, sea, use_subs, stormy])
	return {"ok": true, "att_tag": att_tag, "def_tag": def_tag, "staging": staging, "target": target, "sea": sea, "year": year}


## ---------------------------------------------------------------------------
## Multi-phase combat product surface (major #1)
## ---------------------------------------------------------------------------

func build_multi_phase_combat_product(
	attacker_power: float = 100.0,
	defender_power: float = 80.0,
	attacker_supply: float = 0.85,
	weather_mult: float = 1.0,
	province_id: int = 1,
) -> Dictionary:
	if typeof(MapPolishFormatters) != TYPE_NIL:
		return MapPolishFormatters.multi_phase_combat_product(
			attacker_power, defender_power, attacker_supply, weather_mult, province_id
		)
	return {"empty": true, "phase_rows": [], "apply_queue": []}


func apply_combat_phase(
	phase: String,
	province_id: int = 1,
	attacker_power: float = 100.0,
	defender_power: float = 80.0,
	attacker_supply: float = 0.85,
	weather_mult: float = 1.0,
) -> Dictionary:
	var plan: Dictionary = {}
	if typeof(MapPolishFormatters) != TYPE_NIL:
		plan = MapPolishFormatters.execute_combat_phase_plan(
			phase, province_id, attacker_power, defender_power, attacker_supply, weather_mult
		)
	else:
		return {"ok": false, "reason": "no formatters"}
	return {
		"ok": bool(plan.get("ok", plan.get("enabled", false))),
		"plan": plan,
		"phase": str(plan.get("phase", phase)),
		"leaf_action": str(plan.get("leaf_action", "")),
		"score": float(plan.get("score", 0.0)),
		"summary": str(plan.get("summary", "")),
		"empty": false,
	}
