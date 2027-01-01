class_name AiProductionPlanner
extends RefCounted

## Event-driven AI production planner. ProductionManager instantiates this only
## when EOA_AI_PRODUCTION=1. Switch off never constructs it and never writes
## its save key.
##
## Commands are {who, action, targets} and are applied on a production tick
## boundary. The planner does not spend political power, build shipyards, or
## move fuel and manpower: those paths are unpaid direct writes.
## TECH-NATION-1 is not in this tree. Nation filtering is
## DesignManager.country_may_use_design plus DesignManager.get_unlock_year.
## get_design_availability's starting-recipe bypass is not trusted for the year.

const HORIZON := 180.0
const HOLD_LAND := 60
const HOLD_SHIP := 180
const CROSS_ROLE_SHORTAGE := 0.6
const SAME_FAMILY_KEEP := 0.70
const SAME_FAMILY_TOOLING := 0.80
const RETOOL_GAIN_RATIO := 1.25
const YEAR_CAP_WIDE := 4
const YEAR_CAP_NARROW := 2
const MONTH_CAP := 1

var initial_done: bool = false
var last_tick_day: int = -1
var debug_candidate_ids: Array[String] = []
var gaps: Array[String] = []
var commands: Array = []

var _nations: Dictionary = {}
var _triggers: Dictionary = {}
var _gaps_ready: bool = false


func _init() -> void:
	_ensure_gap_notes()


static func stagger_day(tag: String) -> int:
	var h: int = 0
	var s: String = tag.strip_edges().to_upper()
	for i in s.length():
		h = (h * 33 + s.unicode_at(i)) % 28
	return h + 1


static func retool_gain_beats_loss(
	keep_daily_value: float,
	new_daily_value: float,
	downtime_days: float,
	lost_progress_days: float,
	tooling_retained: float,
	horizon: float = HORIZON,
) -> bool:
	var dt: float = clampf(downtime_days, 0.0, horizon)
	var retained: float = clampf(tooling_retained, 0.0, 1.0)
	var keep: float = maxf(keep_daily_value, 0.0)
	var loss: float = (
		keep * dt
		+ keep * maxf(lost_progress_days, 0.0)
		+ keep * (horizon - dt) * (1.0 - retained)
	)
	var gain: float = maxf(new_daily_value, 0.0) * (horizon - dt)
	if loss <= 0.0001:
		return gain > 0.0
	return gain + 0.00001 >= RETOOL_GAIN_RATIO * loss


func begin_tick(day: int) -> bool:
	if day >= 0 and day == last_tick_day:
		return false
	if day >= 0:
		last_tick_day = day
	return true


func note_trigger(tag: String, reason: String) -> void:
	var who: String = tag.strip_edges().to_upper()
	if who.is_empty():
		return
	_add_trigger(who, reason)


func pending_commands() -> Array:
	return commands.duplicate(true)


func nation_plan_count(tag: String) -> int:
	var who: String = tag.strip_edges().to_upper()
	if not _nations.has(who):
		return 0
	return int((_nations[who] as Dictionary).get("plans", 0))


func debug_add_retool(tag: String, day: int, month_key: int) -> void:
	var row: Dictionary = _nation(tag)
	var hist: Array = row["retools"]
	hist.append({"day": day, "month_key": month_key, "same_family": false})


func debug_clear_retools(tag: String) -> void:
	_nation(tag)["retools"] = []


func debug_clear_holds(tag: String) -> void:
	_nation(tag)["holds"] = {}


func debug_queue(who: String, action: String, factory_id: int, design_id: String) -> void:
	commands.append({
		"who": who.strip_edges().to_upper(),
		"action": action,
		"targets": {"factory_id": factory_id, "design_id": design_id},
	})


func debug_set_last_plan_day(tag: String, day: int) -> void:
	_nation(tag)["last_plan_day"] = day


func debug_clear_commands() -> void:
	commands = []


func hold_blocks(pm: Node, tag: String, factory_id: int) -> bool:
	var factory: Factory = _factory(pm, factory_id)
	if factory == null:
		return false
	if factory.current_production_design.strip_edges().is_empty():
		return false
	var line: ProductionLine = _line_for(pm, factory)
	return _hold_blocks(_nation(tag), factory, line, _today())


func collect_and_plan(pm: Node) -> int:
	_ensure_gap_notes()
	var today: int = _today()
	var month_key: int = _month_key()
	var ps: Dictionary = _peace()
	var planned: int = 0
	var tags: Array[String] = _ai_tags(pm)
	for tag in tags:
		if _consider(pm, tag, today, month_key, ps):
			planned += 1
	_sort_commands()
	return planned


func apply_pending(pm: Node) -> int:
	var batch: Array = commands.duplicate(true)
	commands = []
	_sort_batch(batch)
	var applied: int = 0
	var today: int = _today()
	var month_key: int = _month_key()
	for item in batch:
		if not (item is Dictionary):
			continue
		if _apply_one(pm, item as Dictionary, today, month_key):
			applied += 1
	return applied


func after_line_advance(pm: Node) -> void:
	_advance_factory_retools(pm)
	var startup: bool = not initial_done
	collect_and_plan(pm)
	if startup:
		apply_pending(pm)
		initial_done = true


func to_save_dict() -> Dictionary:
	return {
		"initial_done": initial_done,
		"last_tick_day": last_tick_day,
		"commands": commands.duplicate(true),
		"triggers": _triggers.duplicate(true),
		"nations": _nations.duplicate(true),
		"gaps": gaps.duplicate(),
	}


func apply_save_dict(data: Dictionary) -> void:
	initial_done = bool(data.get("initial_done", false))
	last_tick_day = int(data.get("last_tick_day", -1))
	commands = []
	var raw_commands: Variant = data.get("commands", [])
	if raw_commands is Array:
		for item in raw_commands:
			if item is Dictionary:
				commands.append((item as Dictionary).duplicate(true))
	_triggers = {}
	var raw_triggers: Variant = data.get("triggers", {})
	if raw_triggers is Dictionary:
		_triggers = (raw_triggers as Dictionary).duplicate(true)
	_nations = {}
	var raw_nations: Variant = data.get("nations", {})
	if raw_nations is Dictionary:
		for key in (raw_nations as Dictionary).keys():
			var row_v: Variant = (raw_nations as Dictionary)[key]
			if row_v is Dictionary:
				_nations[str(key)] = (row_v as Dictionary).duplicate(true)
	gaps = []
	var raw_gaps: Variant = data.get("gaps", [])
	if raw_gaps is Array:
		for item in raw_gaps:
			gaps.append(str(item))
	_gaps_ready = true


func clear_runtime_state() -> void:
	initial_done = false
	last_tick_day = -1
	commands = []
	_nations = {}
	_triggers = {}
	gaps = []
	_gaps_ready = false
	_ensure_gap_notes()


func design_allowed(tag: String, design_id: String, factory: Factory = null) -> bool:
	if factory == null:
		return _nation_design_ok(tag, design_id)
	return _factory_design_ok(tag, design_id, factory)


func _ensure_gap_notes() -> void:
	if _gaps_ready:
		return
	_gaps_ready = true
	_note_gap("fuel: no paid tick-boundary command; not issued")
	_note_gap("manpower: no paid tick-boundary command; not issued")
	_note_gap("new shipyard: construction path is an unpaid direct write; not issued")
	_note_gap("TECH-NATION-1 absent; nation filter is country_may_use_design plus unlock year")


func _note_gap(msg: String) -> void:
	if msg in gaps:
		return
	gaps.append(msg)


func _consider(
	pm: Node,
	tag: String,
	today: int,
	month_key: int,
	ps: Dictionary,
) -> bool:
	var row: Dictionary = _nation(tag)
	if not bool(row.get("seen", false)):
		_init_observation(pm, tag, ps)
	else:
		_diff_triggers(pm, tag, ps)
		_refresh_snapshot(pm, tag, ps)
	if _is_monthly(tag):
		_add_trigger(tag, "monthly")
	if not initial_done:
		_add_trigger(tag, "startup")
	var want: bool = _has_trigger(tag)
	if want and (_has_trigger_reason(tag, "monthly") or _has_trigger_reason(tag, "war")):
		_note_shipyard_gap(pm, tag)
	if want and int(row.get("last_plan_day", -1)) != today:
		_plan_nation(pm, tag, today, month_key)
		row["plans"] = int(row.get("plans", 0)) + 1
		row["last_plan_day"] = today
		_clear_triggers(tag)
		return true
	_clear_triggers(tag)
	return false


func _init_observation(pm: Node, tag: String, ps: Dictionary) -> void:
	_refresh_snapshot(pm, tag, ps)
	_init_shortage(pm, tag)
	_nation(tag)["seen"] = true


func _refresh_snapshot(pm: Node, tag: String, ps: Dictionary) -> void:
	var row: Dictionary = _nation(tag)
	var known: Array = []
	var idle: Array = []
	for factory in _factories(pm, tag):
		known.append(factory.factory_id)
		if _is_idle(factory):
			idle.append(factory.factory_id)
	row["known_factories"] = known
	row["idle_factories"] = idle
	row["completed_techs"] = _completed_techs(tag)
	row["unlocked_designs"] = _unlocked_designs(tag)
	row["at_war"] = _at_war(ps, tag)


func _init_shortage(pm: Node, tag: String) -> void:
	var row: Dictionary = _nation(tag)
	var flags: Dictionary = {}
	var seen: Dictionary = {}
	for design_id in _tracked_designs(pm, tag):
		var ratio: float = _ratio(pm, tag, design_id)
		flags[design_id] = ratio < 0.6
		seen[design_id] = true
	row["shortage_short"] = flags
	row["shortage_seen"] = seen


func _diff_triggers(pm: Node, tag: String, ps: Dictionary) -> void:
	var row: Dictionary = _nation(tag)
	var known: Array = row.get("known_factories", [])
	var idle_prev: Array = row.get("idle_factories", [])
	for factory in _factories(pm, tag):
		if factory.factory_id not in known:
			_add_trigger(tag, "factory_new")
		if _is_idle(factory) and factory.factory_id not in idle_prev:
			_add_trigger(tag, "factory_free")
	var prev_tech: Array = row.get("completed_techs", [])
	for tech_id in _completed_techs(tag):
		if tech_id not in prev_tech:
			_add_trigger(tag, "tech")
			break
	var prev_designs: Array = row.get("unlocked_designs", [])
	for design_id in _unlocked_designs(tag):
		if design_id not in prev_designs:
			_add_trigger(tag, "design")
			break
	var war_now: bool = _at_war(ps, tag)
	if war_now != bool(row.get("at_war", false)):
		_add_trigger(tag, "war")
	_diff_shortage(pm, tag)


func _diff_shortage(pm: Node, tag: String) -> void:
	var row: Dictionary = _nation(tag)
	var flags: Dictionary = row.get("shortage_short", {})
	var seen: Dictionary = row.get("shortage_seen", {})
	for design_id in _tracked_designs(pm, tag):
		var ratio: float = _ratio(pm, tag, design_id)
		if not bool(seen.get(design_id, false)):
			seen[design_id] = true
			flags[design_id] = ratio < 0.6
			continue
		var short: bool = bool(flags.get(design_id, false))
		if ratio >= 1.0 and short:
			flags[design_id] = false
		elif ratio < 0.6 and not short:
			flags[design_id] = true
			_add_trigger(tag, "shortage")
	row["shortage_short"] = flags
	row["shortage_seen"] = seen


func _plan_nation(pm: Node, tag: String, today: int, month_key: int) -> void:
	var factories: Array = _factories(pm, tag)
	var at_war: bool = bool(_nation(tag).get("at_war", false))
	var target_days: float = 60.0 if at_war else 30.0
	var ids: Array[String] = _candidate_ids(pm, tag, factories)
	var info: Dictionary = {}
	for design_id in ids:
		if not _nation_design_ok(tag, design_id):
			continue
		var template: UnitTemplate = _template(design_id)
		if template == null:
			continue
		var bucket: String = _bucket(template)
		var days: float = maxf(float(template.base_production_days), 1.0)
		var need: float = _need(pm, tag, design_id, target_days)
		var stock: float = _stock(pm, tag, design_id)
		var ratio: float = 1.0 if need <= 0.001 else stock / need
		var weight: float = _weight(tag, bucket, ratio, at_war)
		info[design_id] = {
			"bucket": bucket,
			"role": _role(template, bucket),
			"days": days,
			"need": need,
			"stock": stock,
			"ratio": ratio,
			"weight": weight,
			"rank": _naval_rank(template, tag, at_war),
		}
	var virtual: Dictionary = {}
	for design_id in info.keys():
		virtual[str(design_id)] = float((info[design_id] as Dictionary)["stock"])
	var usable_idle: bool = false
	for factory in _sorted_factories(_idle_eligible(pm, factories)):
		var pick: String = _best_design(tag, factory, info, virtual, at_war)
		if pick.is_empty():
			continue
		usable_idle = true
		_queue(tag, "assign", factory.factory_id, pick)
		var days_pick: float = float((info[pick] as Dictionary)["days"])
		virtual[pick] = float(virtual.get(pick, 0.0)) + (1.0 / days_pick) * target_days
		info = _rescore(tag, info, virtual, at_war)
	_audit_leaks(pm, tag, factories, today)
	# Idle and new factories go first. A compatible idle factory that can take a
	# legal design is filled before any active line is retooled, even when the
	# assignment itself is applied on the next tick.
	if usable_idle:
		return
	if not _cap_ok(tag, factories, today, month_key):
		return
	var best_factory: Factory = null
	var best_design: String = ""
	var best_score: float = -1.0
	for factory in _sorted_factories(factories):
		if _is_idle(factory) or not _eligible_factory(pm, factory):
			continue
		if factory.is_retooling:
			continue
		var line2: ProductionLine = _line_for(pm, factory)
		if line2 != null and line2.retooling_days_remaining > 0.0:
			continue
		if _hold_blocks(_nation(tag), factory, line2, today):
			continue
		var current2: String = factory.current_production_design.strip_edges()
		if not _is_donor(current2, info, virtual) and not _has_newer_role_target(tag, current2, factory, info):
			continue
		for design_id in info.keys():
			var did: String = str(design_id)
			if did == current2:
				continue
			if not _factory_design_ok(tag, did, factory):
				continue
			if _obsolete_for_role(tag, did, factory, info):
				continue
			if not _role_retool_ok(pm, tag, factory, current2, did, _research_triggered(tag)):
				continue
			if not _retool_profitable(pm, tag, factory, line2, current2, did, info):
				continue
			var score: float = _design_score(info, did)
			var take: bool = best_factory == null or score > best_score + 0.000001
			if not take and best_factory != null and absf(score - best_score) <= 0.000001:
				if did < best_design or (did == best_design and factory.factory_id < best_factory.factory_id):
					take = true
			if take:
				best_factory = factory
				best_design = did
				best_score = score
	if best_factory != null and not best_design.is_empty():
		_queue(tag, "retool", best_factory.factory_id, best_design)
		(commands[-1] as Dictionary)["research_retool"] = _research_triggered(tag)


func _best_design(tag: String, factory: Factory, info: Dictionary, virtual: Dictionary, at_war: bool) -> String:
	var best: String = ""
	var best_score: float = -1.0
	for key in info.keys():
		var did: String = str(key)
		if not _factory_design_ok(tag, did, factory):
			continue
		if _obsolete_for_role(tag, did, factory, info):
			continue
		var score: float = _scored(tag, info, did, virtual, at_war)
		var take: bool = best.is_empty() or score > best_score + 0.000001
		if not take and absf(score - best_score) <= 0.000001 and did < best:
			take = true
		if take:
			best = did
			best_score = score
	return best


func _is_donor(current: String, info: Dictionary, virtual: Dictionary) -> bool:
	if current.is_empty():
		return false
	if not info.has(current):
		return true
	var need: float = float((info[current] as Dictionary)["need"])
	var stock: float = float(virtual.get(current, (info[current] as Dictionary)["stock"]))
	var ratio: float = 1.0 if need <= 0.001 else stock / need
	return ratio >= 1.2


func _retool_profitable(
	pm: Node,
	tag: String,
	factory: Factory,
	line: ProductionLine,
	current: String,
	target: String,
	info: Dictionary,
) -> bool:
	if not info.has(current) or not info.has(target):
		return false
	var keep_days: float = float((info[current] as Dictionary)["days"])
	var new_days: float = float((info[target] as Dictionary)["days"])
	var keep_w: float = float((info[current] as Dictionary)["weight"])
	var new_w: float = float((info[target] as Dictionary)["weight"])
	var proj: Dictionary = _projection(pm, factory, line, current, target)
	var lost: float = 0.0
	if line != null:
		lost = line.production_progress
	if retool_gain_beats_loss(
		keep_w / keep_days,
		new_w / new_days,
		float(proj["downtime"]),
		lost,
		float(proj["tooling_retained"]),
	):
		return true
	return _generation_upgrade_ok(current, target, float(proj["downtime"]), lost)


# A newer, better design in the same role is a modernization, even when each
# unit takes longer to build. The actual retooling penalty is still applied by
# the simulation; reject an upgrade if downtime and lost progress leave no time
# for the new design within the planning horizon.
func _generation_upgrade_ok(current: String, target: String, downtime: float, lost_progress: float) -> bool:
	var from_t: UnitTemplate = _template(current)
	var to_t: UnitTemplate = _template(target)
	if from_t == null or to_t == null:
		return false
	var role: String = _design_role(current)
	if role.is_empty() or role != _design_role(target):
		return false
	if _design_year(target, to_t) <= _design_year(current, from_t):
		return false
	if downtime >= HORIZON or maxf(downtime, 0.0) + maxf(lost_progress, 0.0) >= HORIZON:
		return false
	var from_stats: Dictionary = from_t.base_stats
	var to_stats: Dictionary = to_t.base_stats
	if from_t.infantry_equipment_generation > 0 and to_t.infantry_equipment_generation > 0:
		if to_t.infantry_equipment_generation != from_t.infantry_equipment_generation:
			return to_t.infantry_equipment_generation > from_t.infantry_equipment_generation
		from_stats = from_t.infantry_equipment_stats
		to_stats = to_t.infantry_equipment_stats
	var total: float = 0.0
	var count: int = 0
	for key in ["armor", "top_armor", "deck_armor", "hardness", "speed", "reliability", "soft_attack", "hard_attack"]:
		if not from_stats.has(key) or not to_stats.has(key):
			continue
		var a: float = float(from_stats[key])
		var b: float = float(to_stats[key])
		if a > 0.0:
			total += b / a
			count += 1
	if count == 0:
		return true
	return total / float(count) >= 1.0

func _projection(
	pm: Node,
	factory: Factory,
	line: ProductionLine,
	current: String,
	target: String,
) -> Dictionary:
	var factory_days: float = 90.0
	if pm != null and pm.has_method("_retool_group_for_design") and pm.has_method("get_retooling_params"):
		var old_group: String = str(pm.call("_retool_group_for_design", current))
		var new_group: String = str(pm.call("_retool_group_for_design", target))
		var params_v: Variant = pm.call("get_retooling_params", old_group, new_group)
		if params_v is Dictionary:
			factory_days = float((params_v as Dictionary).get("retool_days", 90.0))
	var line_days: float = 0.0
	var from_t: UnitTemplate = _template(current)
	var to_t: UnitTemplate = _template(target)
	var rules: Dictionary = {}
	if line != null:
		var rules_v: Variant = line.get("_rules")
		if rules_v is Dictionary:
			rules = rules_v
	if from_t != null and to_t != null:
		var sim: float = RetoolingCalculator.compute_similarity(from_t, to_t, rules)
		line_days = RetoolingCalculator.compute_retooling_days(sim, rules)
	var same: bool = _same_family(pm, current, target)
	var mult: float = SAME_FAMILY_KEEP if same else 1.0
	return {
		"downtime": maxf(factory_days, line_days) * mult,
		"tooling_retained": SAME_FAMILY_TOOLING if same else 0.0,
		"same_family": same,
	}


func _same_family(pm: Node, current: String, target: String) -> bool:
	if pm != null and pm.has_method("_same_family_retool_discount"):
		return float(pm.call("_same_family_retool_discount", current, target)) > 0.001
	var a: UnitTemplate = _template(current)
	var b: UnitTemplate = _template(target)
	if a == null or b == null:
		return false
	return not a.design_family.is_empty() and a.design_family == b.design_family


func _scored(tag: String, info: Dictionary, design_id: String, virtual: Dictionary, at_war: bool) -> float:
	if not info.has(design_id):
		return -1.0
	var row: Dictionary = info[design_id]
	var need: float = float(row["need"])
	var stock: float = float(virtual.get(design_id, row["stock"]))
	var ratio: float = 1.0
	if need > 0.001:
		ratio = stock / need
	var days: float = maxf(float(row["days"]), 1.0)
	var weight: float = _weight(tag, str(row["bucket"]), ratio, at_war)
	return weight * float(row["rank"]) / days


func _design_score(info: Dictionary, design_id: String) -> float:
	if not info.has(design_id):
		return -1.0
	var row: Dictionary = info[design_id]
	var days: float = maxf(float(row["days"]), 1.0)
	return float(row["weight"]) * float(row["rank"]) / days


func _rescore(tag: String, info: Dictionary, virtual: Dictionary, at_war: bool) -> Dictionary:
	var out: Dictionary = {}
	for key in info.keys():
		var did: String = str(key)
		var row: Dictionary = (info[key] as Dictionary).duplicate(true)
		var need: float = float(row["need"])
		var stock: float = float(virtual.get(did, row["stock"]))
		var ratio: float = 1.0 if need <= 0.001 else stock / need
		row["stock"] = stock
		row["ratio"] = ratio
		row["weight"] = _weight(tag, str(row["bucket"]), ratio, at_war)
		out[did] = row
	return out


func _candidate_ids(pm: Node, tag: String, factories: Array) -> Array[String]:
	var found: Dictionary = {}
	if not debug_candidate_ids.is_empty():
		for design_id in debug_candidate_ids:
			found[design_id] = true
	else:
		for factory in factories:
			var current: String = (factory as Factory).current_production_design.strip_edges()
			if not current.is_empty():
				found[current] = true
		var bag: Dictionary = _stock_bag(pm, tag)
		for key in bag.keys():
			if int(bag[key]) > 0:
				found[str(key)] = true
		for design_id in _unlocked_designs(tag):
			found[design_id] = true
		_add_category_fills(tag, factories, found)
		_add_newest_role_designs(tag, found)
	var out: Array[String] = []
	for key in found.keys():
		out.append(str(key))
	out.sort()
	return out


func _unlocked_designs(tag: String) -> Array[String]:
	var out: Array[String] = []
	var tech: Node = _root_node("TechnologyManager")
	if tech == null:
		return out
	var country_state_v: Variant = tech.get("country_state")
	if not (country_state_v is Dictionary):
		return out
	var who: String = tag.strip_edges().to_upper()
	var state_v: Variant = (country_state_v as Dictionary).get(who, {})
	if not (state_v is Dictionary):
		return out
	var unlocked_v: Variant = (state_v as Dictionary).get("unlocked_unit_designs", [])
	if not (unlocked_v is Array):
		return out
	var found: Dictionary = {}
	for raw_id in unlocked_v as Array:
		var design_id: String = str(raw_id).strip_edges()
		if not design_id.is_empty():
			found[design_id] = true
	for key in found.keys():
		out.append(str(key))
	out.sort()
	return out


func _add_category_fills(tag: String, factories: Array, found: Dictionary) -> void:
	var open: Dictionary = {
		"infantry_equipment": true,
		"armor": true,
		"aircraft": true,
		"naval": true,
		"sustainment": true,
	}
	for factory in factories:
		var current: String = (factory as Factory).current_production_design.strip_edges()
		if current.is_empty():
			continue
		var template: UnitTemplate = _template(current)
		if template == null:
			continue
		open.erase(_bucket(template))
	if open.is_empty():
		return
	var data: Object = _design_data()
	if data == null:
		return
	var templates_v: Variant = data.get("templates")
	if not (templates_v is Dictionary):
		return
	var names: Array[String] = []
	for key in (templates_v as Dictionary).keys():
		names.append(str(key))
	names.sort()
	var best_score: Dictionary = {}
	var best_id: Dictionary = {}
	for design_id in names:
		var template: UnitTemplate = _template(design_id)
		if template == null:
			continue
		var bucket: String = _bucket(template)
		if not open.has(bucket):
			continue
		if not _nation_design_ok(tag, design_id):
			continue
		var days: float = maxf(float(template.base_production_days), 1.0)
		var score: float = _weight(tag, bucket, 0.0, false) * _naval_rank(template, tag, false) / days
		if not best_id.has(bucket) or score > float(best_score.get(bucket, -1.0)) + 0.000001:
			best_id[bucket] = design_id
			best_score[bucket] = score
	for bucket in best_id.keys():
		found[str(best_id[bucket])] = true


func _add_newest_role_designs(tag: String, found: Dictionary) -> void:
	# Category fill deliberately adds one design per open bucket.  That is a
	# useful demand seed, but it must not hide a newer legal design in the same
	# role when the seed happened to be the faster/older design.
	var data: Object = _design_data()
	if data == null:
		return
	var templates_v: Variant = data.get("templates")
	if not (templates_v is Dictionary):
		return
	var newest_by_role: Dictionary = {}
	for key in found.keys():
		var existing_id := str(key)
		var existing := _template(existing_id)
		if existing == null or not _nation_design_ok(tag, existing_id):
			continue
		var role := _role(existing, _bucket(existing))
		var year := _design_year(existing_id, existing)
		var current: Dictionary = newest_by_role.get(role, {})
		if current.is_empty() or year > int(current.get("year", 0)):
			newest_by_role[role] = {"id": existing_id, "year": year}
	for raw_id in (templates_v as Dictionary).keys():
		var design_id := str(raw_id)
		var template := _template(design_id)
		if template == null or not _nation_design_ok(tag, design_id):
			continue
		var role := _role(template, _bucket(template))
		if not newest_by_role.has(role):
			continue
		var year := _design_year(design_id, template)
		if year > int((newest_by_role[role] as Dictionary).get("year", 0)):
			newest_by_role[role] = {"id": design_id, "year": year}
	for row in newest_by_role.values():
		if row is Dictionary:
			found[str((row as Dictionary).get("id", ""))] = true


func _audit_leaks(pm: Node, tag: String, factories: Array, today: int) -> void:
	var leaks: Array = []
	for factory in factories:
		var fac: Factory = factory as Factory
		var current: String = fac.current_production_design.strip_edges()
		if current.is_empty():
			continue
		if _factory_design_ok(tag, current, fac):
			continue
		var line: ProductionLine = _line_for(pm, fac)
		var blocked: bool = _hold_blocks(_nation(tag), fac, line, today)
		leaks.append("%s:%d" % [current, fac.factory_id])
		if blocked or not _cap_ok(tag, factories, today, _month_key()):
			_note_gap("leak %s factory %d design %s waits for hold or cap" % [tag, fac.factory_id, current])
	_nation(tag)["leaks"] = leaks


func _note_shipyard_gap(pm: Node, tag: String) -> void:
	var row: Dictionary = _nation(tag)
	var has_yard: bool = false
	for factory in _factories(pm, tag):
		if factory.factory_type == "shipyard":
			has_yard = true
			break
	if has_yard:
		row["shipyard_need_months"] = 0
		return
	var naval_need: bool = tag in ["USA", "ENG", "JAP", "GER", "ITA", "FRA"]
	if not naval_need:
		return
	row["shipyard_need_months"] = int(row.get("shipyard_need_months", 0)) + 1
	if int(row["shipyard_need_months"]) >= 2 and not bool(row.get("shipyard_gap_noted", false)):
		row["shipyard_gap_noted"] = true
		_note_gap("shipyard construction for %s not issued (no paid tick-boundary command)" % tag)


func _apply_one(pm: Node, cmd: Dictionary, today: int, month_key: int) -> bool:
	var who: String = str(cmd.get("who", "")).strip_edges().to_upper()
	var action: String = str(cmd.get("action", ""))
	var targets_v: Variant = cmd.get("targets", {})
	if who.is_empty() or not (targets_v is Dictionary):
		return false
	if who == _player_tag():
		_note_gap("dropped player command %s" % who)
		return false
	var targets: Dictionary = targets_v
	var factory_id: int = int(targets.get("factory_id", 0))
	var design_id: String = str(targets.get("design_id", "")).strip_edges()
	var factory: Factory = _factory(pm, factory_id)
	if factory == null:
		return false
	if str(factory.owner_tag).strip_edges().to_upper() != who:
		return false
	if not _eligible_factory(pm, factory):
		return false
	if not _factory_design_ok(who, design_id, factory):
		_note_gap("dropped illegal %s %s factory %d" % [who, design_id, factory_id])
		return false
	var current: String = factory.current_production_design.strip_edges()
	if action == "assign":
		if not current.is_empty():
			return false
	elif action == "retool":
		if current.is_empty() or current == design_id:
			return false
		var line: ProductionLine = _line_for(pm, factory)
		if _hold_blocks(_nation(who), factory, line, today):
			return false
		if not _role_retool_ok(pm, who, factory, current, design_id, bool(cmd.get("research_retool", false))):
			_note_gap("dropped retool no longer justified by role demand")
			return false
		if not _cap_ok(who, _factories(pm, who), today, month_key):
			return false
	else:
		return false
	var old_tool: float = 0.0
	var line_before: ProductionLine = _line_for(pm, factory)
	if line_before != null:
		var before_state: DesignLineState = line_before.get_current_state()
		if before_state != null:
			old_tool = before_state.tooling_efficiency
	var same: bool = action == "retool" and _same_family(pm, current, design_id)
	var ok: bool = bool(pm.call("reassign_factory", factory_id, design_id))
	if not ok:
		return false
	var line_after: ProductionLine = _line_for(pm, factory)
	if action == "retool" and same:
		factory.retooling_required = factory.retooling_required * SAME_FAMILY_KEEP
		if line_after != null:
			line_after.retooling_days_remaining = line_after.retooling_days_remaining * SAME_FAMILY_KEEP
			var after_state: DesignLineState = line_after.get_current_state()
			if after_state != null:
				after_state.tooling_efficiency = old_tool * SAME_FAMILY_TOOLING
	_write_hold(who, factory, line_after, today, action == "retool")
	if action == "retool":
		var hist: Array = _nation(who)["retools"]
		hist.append({"day": today, "month_key": month_key, "same_family": same})
	return true


func _write_hold(tag: String, factory: Factory, line: ProductionLine, today: int, from_retool: bool) -> void:
	var ship: bool = _is_ship_factory(factory, line)
	var span: int = HOLD_SHIP if ship else HOLD_LAND
	var down: int = 0
	if from_retool:
		var factory_days: float = factory.retooling_required
		var line_days: float = 0.0
		if line != null:
			line_days = line.retooling_days_remaining
		down = int(ceil(maxf(factory_days, line_days)))
	var holds: Dictionary = _nation(tag)["holds"]
	holds[str(factory.factory_id)] = {"until": today + down + span, "ship": ship}
	_nation(tag)["holds"] = holds


func _hold_blocks(row: Dictionary, factory: Factory, line: ProductionLine, today: int) -> bool:
	if factory == null or factory.current_production_design.strip_edges().is_empty():
		return false
	var ship: bool = _is_ship_factory(factory, line)
	var span: int = HOLD_SHIP if ship else HOLD_LAND
	# days_on_design is the time actually spent on this design. A saved until
	# only extends that, so a calendar jump cannot free a young line.
	var until: int = today - _days_on(line) + span
	var holds_v: Variant = row.get("holds", {})
	if holds_v is Dictionary and (holds_v as Dictionary).has(str(factory.factory_id)):
		var saved_v: Variant = (holds_v as Dictionary)[str(factory.factory_id)]
		if saved_v is Dictionary:
			until = maxi(until, int((saved_v as Dictionary).get("until", until)))
			ship = bool((saved_v as Dictionary).get("ship", ship))
	if today < until:
		return true
	if ship and line != null and line.production_progress > 0.001:
		return true
	return false


func _cap_ok(tag: String, factories: Array, today: int, month_key: int) -> bool:
	var lines: int = 0
	for factory in factories:
		if not (factory as Factory).current_production_design.strip_edges().is_empty():
			lines += 1
	var cap: int = YEAR_CAP_WIDE
	if lines <= 4:
		cap = YEAR_CAP_NARROW
	if lines <= 0:
		cap = 0
	var used: int = _retools_in_year(tag, today) + _pending_retools(tag)
	if used >= cap:
		return false
	if _retools_in_month(tag, month_key) + _pending_retools(tag) >= MONTH_CAP:
		return false
	return true


func _retools_in_year(tag: String, today: int) -> int:
	var n: int = 0
	var hist: Array = _nation(tag).get("retools", [])
	for item in hist:
		if not (item is Dictionary):
			continue
		var day: int = int((item as Dictionary).get("day", -99999))
		if day <= today and today - day < 365:
			n += 1
	return n


func _retools_in_month(tag: String, month_key: int) -> int:
	var n: int = 0
	var hist: Array = _nation(tag).get("retools", [])
	for item in hist:
		if item is Dictionary and int((item as Dictionary).get("month_key", -1)) == month_key:
			n += 1
	return n


func _pending_retools(tag: String) -> int:
	var n: int = 0
	for item in commands:
		if not (item is Dictionary):
			continue
		var row: Dictionary = item
		if str(row.get("who", "")) == tag and str(row.get("action", "")) == "retool":
			n += 1
	return n


func _advance_factory_retools(pm: Node) -> void:
	var fm_v: Variant = pm.get("factory_manager")
	if fm_v == null or not ("factories" in fm_v):
		return
	var player: String = _player_tag()
	var table_v: Variant = fm_v.get("factories")
	if not (table_v is Dictionary):
		return
	for key in (table_v as Dictionary).keys():
		var factory: Factory = (table_v as Dictionary)[key] as Factory
		if factory == null or not factory.is_retooling:
			continue
		var owner: String = str(factory.owner_tag).strip_edges().to_upper()
		if owner.is_empty() or owner == player:
			continue
		factory.advance_retooling(1.0)


func _queue(who: String, action: String, factory_id: int, design_id: String) -> void:
	var kept: Array = []
	for item in commands:
		if not (item is Dictionary):
			continue
		var row: Dictionary = item
		var targets_v: Variant = row.get("targets", {})
		var fid: int = -1
		if targets_v is Dictionary:
			fid = int((targets_v as Dictionary).get("factory_id", -1))
		if str(row.get("who", "")) == who and fid == factory_id:
			continue
		kept.append(row)
	kept.append({
		"who": who,
		"action": action,
		"targets": {"factory_id": factory_id, "design_id": design_id},
	})
	commands = kept


func _sort_commands() -> void:
	_sort_batch(commands)


func _sort_batch(batch: Array) -> void:
	for i in range(1, batch.size()):
		if not (batch[i] is Dictionary):
			continue
		var current: Dictionary = batch[i] as Dictionary
		var j: int = i - 1
		while j >= 0 and _command_after(batch[j], current):
			batch[j + 1] = batch[j]
			j -= 1
		batch[j + 1] = current


func _command_after(a: Variant, b: Dictionary) -> bool:
	if not (a is Dictionary):
		return false
	var left: Dictionary = a
	var ta: String = str(left.get("who", ""))
	var tb: String = str(b.get("who", ""))
	if ta != tb:
		return ta > tb
	var fa: int = 0
	var fb: int = 0
	if left.get("targets", {}) is Dictionary:
		fa = int((left.get("targets", {}) as Dictionary).get("factory_id", 0))
	if b.get("targets", {}) is Dictionary:
		fb = int((b.get("targets", {}) as Dictionary).get("factory_id", 0))
	if fa != fb:
		return fa > fb
	return str(left.get("action", "")) > str(b.get("action", ""))


func _ai_tags(pm: Node) -> Array[String]:
	var found: Dictionary = {}
	var player: String = _player_tag()
	var fm_v: Variant = pm.get("factory_manager")
	if fm_v != null and "factories" in fm_v:
		var table_v: Variant = fm_v.get("factories")
		if table_v is Dictionary:
			for key in (table_v as Dictionary).keys():
				var factory: Factory = (table_v as Dictionary)[key] as Factory
				if factory == null:
					continue
				var owner: String = str(factory.owner_tag).strip_edges().to_upper()
				if owner.is_empty() or owner == player:
					continue
				found[owner] = true
	var out: Array[String] = []
	for key in found.keys():
		out.append(str(key))
	out.sort()
	return out


func _factories(pm: Node, tag: String) -> Array:
	var raw: Array = []
	var fm_v: Variant = pm.get("factory_manager")
	if fm_v == null or not ("factories" in fm_v):
		return raw
	var table_v: Variant = fm_v.get("factories")
	if not (table_v is Dictionary):
		return raw
	for key in (table_v as Dictionary).keys():
		var factory: Factory = (table_v as Dictionary)[key] as Factory
		if factory == null:
			continue
		if str(factory.owner_tag).strip_edges().to_upper() != tag:
			continue
		raw.append(factory)
	return _sorted_factories(raw)


func _sorted_factories(raw: Array) -> Array:
	var out: Array = []
	for item in raw:
		var factory: Factory = item as Factory
		if factory == null:
			continue
		var placed: bool = false
		for i in out.size():
			var other: Factory = out[i] as Factory
			if factory.factory_id < other.factory_id:
				out.insert(i, factory)
				placed = true
				break
		if not placed:
			out.append(factory)
	return out


func _idle_eligible(pm: Node, factories: Array) -> Array:
	var out: Array = []
	for item in factories:
		var factory: Factory = item as Factory
		if factory == null:
			continue
		if _is_idle(factory) and _eligible_factory(pm, factory):
			out.append(factory)
	return out


func _is_idle(factory: Factory) -> bool:
	return factory.current_production_design.strip_edges().is_empty() and not factory.is_retooling


func _eligible_factory(pm: Node, factory: Factory) -> bool:
	if factory == null:
		return false
	if factory.is_seized or factory.current_damage > 0.0:
		return false
	if str(factory.owner_tag).strip_edges().to_upper() == _player_tag():
		return false
	var fm_v: Variant = pm.get("factory_manager")
	if fm_v != null and fm_v.has_method("is_resource_plant"):
		if bool(fm_v.call("is_resource_plant", factory)):
			return false
	if pm.has_method("is_factory_in_civil_works") and bool(pm.call("is_factory_in_civil_works", factory.factory_id)):
		return false
	return true


func _factory(pm: Node, factory_id: int) -> Factory:
	if pm.has_method("get_factory"):
		return pm.call("get_factory", factory_id) as Factory
	var fm_v: Variant = pm.get("factory_manager")
	if fm_v != null and fm_v.has_method("get_factory"):
		return fm_v.call("get_factory", factory_id) as Factory
	return null


func _line_for(pm: Node, factory: Factory) -> ProductionLine:
	if factory == null:
		return null
	var chosen: String = ""
	for line_id in factory.assigned_lines:
		var lid: String = str(line_id)
		var line: ProductionLine = pm.call("get_line", lid) as ProductionLine
		if line == null:
			continue
		if line.design_id == factory.current_production_design or line.current_template_id == factory.current_production_design:
			return line
		if chosen.is_empty():
			chosen = lid
	if chosen.is_empty():
		return null
	return pm.call("get_line", chosen) as ProductionLine


func _days_on(line: ProductionLine) -> int:
	if line == null:
		return 0
	var state: DesignLineState = line.get_current_state()
	if state == null:
		return 0
	return int(state.days_on_design)


func _is_ship_factory(factory: Factory, line: ProductionLine) -> bool:
	if factory != null and factory.factory_type == "shipyard":
		return true
	if line == null:
		return false
	return _is_naval_template(line.get_current_template())


func _nation_design_ok(tag: String, design_id: String) -> bool:
	var template: UnitTemplate = _template(design_id)
	if template == null:
		return false
	var who: String = tag.strip_edges().to_upper()
	var dm: Node = _root_node("DesignManager")
	if dm != null:
		if dm.has_method("country_may_use_design") and not bool(dm.call("country_may_use_design", who, design_id)):
			return false
		if dm.has_method("get_unlock_year") and int(dm.call("get_unlock_year", design_id)) > _year():
			return false
	var tech: Node = _root_node("TechnologyManager")
	if tech != null and tech.has_method("get_design_availability"):
		var info_v: Variant = tech.call("get_design_availability", who, design_id)
		if info_v is Dictionary and not bool((info_v as Dictionary).get("available", false)):
			return false
	return true


func _factory_design_ok(tag: String, design_id: String, factory: Factory) -> bool:
	if not _nation_design_ok(tag, design_id):
		return false
	if factory == null:
		return false
	var template: UnitTemplate = _template(design_id)
	var naval: bool = _is_naval_template(template)
	var yard: bool = factory.factory_type == "shipyard"
	if yard and not naval:
		return false
	if not yard and naval:
		return false
	if not yard and typeof(ProductionNavalRules) != TYPE_NIL and ProductionNavalRules.is_naval_design(design_id):
		return false
	var tech: Node = _root_node("TechnologyManager")
	if tech != null and tech.has_method("factory_can_build_design"):
		var gate_v: Variant = tech.call("factory_can_build_design", tag, factory, design_id)
		if gate_v is Dictionary and not bool((gate_v as Dictionary).get("allowed", false)):
			return false
	return true


func _root_node(node_name: String) -> Node:
	# Autoload names are not registered when ProductionManager preloads this
	# script from a headless -s entry. Look the nodes up after the tree exists.
	var loop: MainLoop = Engine.get_main_loop()
	if not (loop is SceneTree):
		return null
	var tree: SceneTree = loop as SceneTree
	if tree.root == null:
		return null
	return tree.root.get_node_or_null(node_name) as Node


func _design_data() -> Object:
	var gd: Node = _root_node("GameData")
	if gd == null:
		return null
	var data_v: Variant = gd.get("design_data")
	if not (data_v is Object):
		return null
	return data_v as Object


func _template(design_id: String) -> UnitTemplate:
	if design_id.is_empty():
		return null
	var data: Object = _design_data()
	if data == null or not data.has_method("get_template"):
		return null
	return data.call("get_template", design_id) as UnitTemplate


func _is_naval_template(template: UnitTemplate) -> bool:
	if template == null or template.is_infantry_equipment():
		return false
	var bt: String = template.base_type.strip_edges().to_lower()
	if bt == "naval" or bt == "submarine" or bt == "ship":
		return true
	if template.design_domain.strip_edges().to_lower() == "naval":
		return true
	var arch: String = template.visual_archetype.strip_edges().to_lower()
	if arch.is_empty():
		return false
	for token in ["destroyer", "frigate", "cruiser", "battleship", "carrier", "submarine", "corvette", "escort", "transport", "gunboat"]:
		if arch == token or arch.contains(token):
			return true
	return false


func _naval_class(template: UnitTemplate) -> String:
	if not _is_naval_template(template):
		return ""
	var arch: String = template.visual_archetype.strip_edges().to_lower()
	var id_l: String = template.id.strip_edges().to_lower()
	var bt: String = template.base_type.strip_edges().to_lower()
	if bt == "submarine" or arch.contains("submarine") or id_l.contains("submarine"):
		return "sub"
	if (
		arch.contains("destroyer") or arch.contains("frigate") or arch.contains("corvette")
		or arch.contains("escort") or id_l.contains("destroyer") or id_l.contains("frigate")
		or id_l.contains("corvette") or id_l.contains("escort")
	):
		return "escort"
	return "capital"


func _naval_rank(template: UnitTemplate, tag: String, at_war: bool) -> float:
	var kind: String = _naval_class(template)
	if kind.is_empty():
		return 1.0
	if at_war:
		if kind == "escort":
			return 3.0
		if kind == "sub":
			return 2.0
		if _personality(tag, "naval") > 1.05:
			return 1.2
		return 1.0
	if kind == "capital" and _personality(tag, "naval") > 1.05:
		return 1.15
	return 1.0


func _bucket(template: UnitTemplate) -> String:
	if template == null:
		return ""
	if template.is_infantry_equipment():
		return "infantry_equipment"
	var cat: String = template.get_inferred_production_category().strip_edges().to_lower()
	if cat.contains("sustain"):
		return "sustainment"
	if cat.contains("anti-tank") or cat.contains("anti_tank") or cat.contains("antitank"):
		return "anti_tank"
	if cat.contains("artillery"):
		return "artillery"
	if _is_naval_template(template):
		return "naval"
	var bt: String = template.base_type.strip_edges().to_lower()
	if bt == "air" or bt == "aircraft" or cat.contains("aircraft") or cat.contains("fighter") or cat.contains("bomber"):
		return "aircraft"
	if bt == "armored" or bt == "armor" or bt == "tank" or cat.contains("armor") or cat.contains("tank"):
		return "armor"
	if cat.contains("infantry"):
		return "infantry_equipment"
	return cat


func _role(template: UnitTemplate, bucket: String) -> String:
	if template == null:
		return bucket
	if _is_naval_template(template):
		return "naval:%s" % _naval_class(template)
	# Keep air production roles distinct (a newer bomber must not obsolete a
	# fighter), while collapsing tank variants into the shared armor role so a
	# researched heavy tank can upgrade an armor line.  Other explicit
	# production categories identify their own land role; bucket is the fallback
	# for legacy templates without a category.
	var category := template.get_inferred_production_category().strip_edges().to_lower()
	if category in ["fighter", "bomber", "airplane", "air"]:
		return "air:%s" % category
	if category in ["light_tank", "medium_tank", "heavy_tank", "tank_afv", "armor", "tank"]:
		return "land:armor"
	if not category.is_empty():
		return "land:%s" % category
	return bucket


func _era_year(era: String) -> int:
	var e: String = era.strip_edges().to_lower()
	if e == "ww1" or e == "great_war":
		return 1918
	if e == "interwar":
		return 1936
	if e == "ww2" or e == "world_war_2":
		return 1942
	if e == "early_cold_war":
		return 1955
	if e == "late_cold_war":
		return 1975
	if e == "modern":
		return 2005
	if e == "future" or e == "space":
		return 2030
	return 0


func _design_year(design_id: String, template: UnitTemplate = null) -> int:
	# DesignManager.get_unlock_year takes the max of era and 1936 when the id
	# has no later decade, so a 1918 design reports 1936. Use the template era
	# and the year in the id so a 1918 design stays older than a 1936 design.
	var tpl: UnitTemplate = template if template != null else _template(design_id)
	if tpl != null:
		if tpl.unlock_year > 0:
			return tpl.unlock_year
		var era_year: int = _era_year(str(tpl.production_era))
		if era_year > 0:
			return era_year
	var parts: PackedStringArray = design_id.split("_")
	for i in range(parts.size() - 1, -1, -1):
		var part: String = parts[i]
		if part.length() == 4 and part.is_valid_int():
			return int(part)
	# Do not fall back to DesignManager.get_unlock_year. It reports 1936 for
	# designs with no era, including basic_sustainment, which then looks newer
	# than infantry whose unlock_year is 1903 and gets retooled onto infantry lines.
	return 0


func _obsolete_for_role(tag: String, design_id: String, factory: Factory, info: Dictionary) -> bool:
	if not info.has(design_id):
		return false
	var row: Dictionary = info[design_id]
	var role: String = str(row.get("role", ""))
	var year: int = _design_year(design_id, _template(design_id))
	if year <= 0:
		return false
	for key in info.keys():
		var other_id: String = str(key)
		if other_id == design_id:
			continue
		var other: Dictionary = info[other_id]
		if str(other.get("role", "")) != role:
			continue
		if factory != null and not _factory_design_ok(tag, other_id, factory):
			continue
		if factory == null and not _nation_design_ok(tag, other_id):
			continue
		if _design_year(other_id, _template(other_id)) > year:
			return true
	return false


func _has_newer_role_target(tag: String, current_id: String, factory: Factory, info: Dictionary) -> bool:
	if not info.has(current_id):
		return false
	var current: Dictionary = info[current_id]
	var role := str(current.get("role", ""))
	var year := _design_year(current_id, _template(current_id))
	for raw_id in info.keys():
		var design_id := str(raw_id)
		if design_id == current_id:
			continue
		var row: Dictionary = info[design_id]
		if str(row.get("role", "")) != role or _design_year(design_id, _template(design_id)) <= year:
			continue
		if _factory_design_ok(tag, design_id, factory):
			return true
	return false


func _design_role(design_id: String) -> String:
	var t: UnitTemplate = _template(design_id)
	if t == null:
		return ""
	return _role(t, _bucket(t))


func _balance_group(design_id: String) -> String:
	var t: UnitTemplate = _template(design_id)
	if t == null:
		return ""
	if _bucket(t) == "infantry_equipment":
		return "land:infantry_equipment"
	return _role(t, _bucket(t))


func _research_triggered(tag: String) -> bool:
	for reason in ["tech", "design", "research", "research_completed", "technology_unlocked"]:
		if _has_trigger_reason(tag, reason):
			return true
	return false


func _line_daily_output(pm: Node, line: ProductionLine, design_id: String) -> float:
	var t: UnitTemplate = _template(design_id)
	if t == null:
		return 0.0
	var units: float = 1.0
	if pm != null and pm.has_method("resolve_stock_units_on_complete"):
		units = float(maxi(int(pm.call("resolve_stock_units_on_complete", design_id, 1)), 0))
	var days: float = maxf(float(t.base_production_days), 1.0)
	if line == null:
		return units / days
	var current: String = str(line.current_template_id)
	if current == design_id:
		if line.retooling_days_remaining > 0.0:
			return 0.0
		days = maxf(float(line.get_days_per_unit()), 1.0)
		return units * float(line.get_effective_daily_rate(line.get_output_multiplier())) / days
	return units * float(line.get_effective_daily_rate(1.0)) / days


# Aggregate a whole role so unlocking another design with zero stock does not
# create a new shortage. The fallback demand applies once to the role.
func role_balance(pm: Node, tag: String, group: String, changed_factory: int = -1, replacement: String = "") -> Dictionary:
	var designs: Dictionary = {}
	var bag: Dictionary = _stock_bag(pm, tag)
	for key in bag.keys():
		designs[str(key)] = true
	var output: float = 0.0
	var before: float = 0.0
	for item in _factories(pm, tag):
		var f: Factory = item as Factory
		var current: String = f.current_production_design.strip_edges()
		if f.is_seized or current.is_empty():
			continue
		var lines: Array = []
		for lid in f.assigned_lines:
			var line_v: Variant = pm.call("get_line", str(lid))
			if line_v is ProductionLine:
				lines.append(line_v)
		if lines.is_empty():
			lines.append(null)
		for line in lines:
			var did: String = current
			if line != null and not str((line as ProductionLine).current_template_id).is_empty():
				did = str((line as ProductionLine).current_template_id)
			designs[did] = true
			if _balance_group(did) == group:
				before += _line_daily_output(pm, line as ProductionLine, did)
			var final_design: String = did
			if f.factory_id == changed_factory:
				final_design = replacement
			if _balance_group(final_design) == group:
				output += _line_daily_output(pm, line as ProductionLine, final_design)
	var stock: float = 0.0
	var explicit_demand: float = 0.0
	for key in designs.keys():
		var did: String = str(key)
		if _balance_group(did) != group:
			continue
		stock += maxf(float(bag.get(did, 0)), 0.0)
		if pm != null and pm.has_method("_equipment_daily_demand"):
			explicit_demand += maxf(float(pm.call("_equipment_daily_demand", tag, did)), 0.0)
	var demand: float = explicit_demand
	if demand <= 0.0:
		demand = 1.0
	return {"output": output, "before": before, "stock": stock, "demand": demand}


func _role_retool_ok(pm: Node, tag: String, factory: Factory, current: String, target: String, research: bool) -> bool:
	var from_role: String = _design_role(current)
	var to_role: String = _design_role(target)
	if to_role.is_empty():
		return false
	var same: bool = from_role == to_role
	var newer: bool = _design_year(target, _template(target)) > _design_year(current, _template(current))
	if research and (not same or not newer):
		return false

	var infantry: String = "land:infantry_equipment"
	if _balance_group(current) == infantry:
		var inf: Dictionary = role_balance(pm, tag, infantry, factory.factory_id, target)
		var remaining: float = float(inf["output"])
		if remaining + 0.000001 < float(inf["demand"]):
			if not same or remaining + 0.000001 < float(inf["before"]):
				return false
	if same:
		return true

	# A cross-role switch requires a surplus donor and a clear shortage across
	# the target role, counting both existing stock and existing production.
	var bag: Dictionary = _stock_bag(pm, tag)
	var at_war: bool = bool(_nation(tag).get("at_war", false))
	var horizon: float = 60.0 if at_war else 30.0
	var target_balance: Dictionary = role_balance(pm, tag, _balance_group(target))
	var target_demand: float = float(target_balance["demand"])
	var target_stock: float = float(target_balance["stock"])
	var projected: float = target_stock + float(target_balance["output"]) * horizon
	if projected >= CROSS_ROLE_SHORTAGE * target_demand * horizon:
		return false
	var current_group: String = _balance_group(current)
	var source: Dictionary = role_balance(pm, tag, current_group)
	var source_need: float = float(source["demand"]) * horizon
	if source_need > 0.001 and float(source["stock"]) / source_need < 1.2:
		return false
	return true


func _personality(tag: String, bucket: String) -> float:
	var p: float = 1.0
	if tag == "GER":
		if bucket == "armor":
			p = 1.25
		elif bucket == "infantry_equipment" or bucket == "anti_tank":
			p = 1.10
		elif bucket == "sustainment":
			p = 1.20
	elif tag == "FRA":
		if bucket == "infantry_equipment" or bucket == "anti_tank":
			p = 1.25
		elif bucket == "artillery":
			p = 1.25
		elif bucket == "sustainment":
			p = 1.20
		elif bucket == "armor":
			p = 0.90
	elif tag == "ENG" or tag == "USA" or tag == "JAP":
		if bucket == "naval" or bucket == "aircraft":
			p = 1.25
	elif tag == "SOV":
		if bucket == "infantry_equipment":
			p = 1.25
		elif bucket == "sustainment":
			p = 1.20
	return clampf(p, 0.8, 1.3)


func _weight(tag: String, bucket: String, ratio: float, at_war: bool) -> float:
	var personality: float = _personality(tag, bucket)
	var w: float = 0.0
	if ratio >= 1.2:
		w = 0.05 * personality
	elif ratio >= 1.0:
		w = 0.25 * personality
	else:
		var shortfall: float = clampf(1.0 - ratio, 0.0, 2.0)
		w = maxf(shortfall, 0.05) * personality
	if at_war and (bucket == "sustainment" or bucket == "infantry_equipment" or bucket == "anti_tank"):
		w *= 1.5
	return w


func _need(pm: Node, tag: String, design_id: String, target_days: float) -> float:
	return _demand(pm, tag, design_id) * target_days


func _demand(pm: Node, tag: String, design_id: String) -> float:
	var demand: float = 0.0
	if pm != null and pm.has_method("_equipment_daily_demand"):
		demand = float(pm.call("_equipment_daily_demand", tag, design_id))
	if demand <= 0.0:
		# Shortage tracker has no per-design daily_need. One unit a day keeps
		# idle factories from sitting empty when the catalog has no demand row.
		demand = 1.0
	return demand


func _stock(pm: Node, tag: String, design_id: String) -> float:
	return float(_stock_bag(pm, tag).get(design_id, 0))


func _ratio(pm: Node, tag: String, design_id: String) -> float:
	var at_war: bool = bool(_nation(tag).get("at_war", false))
	var horizon_days: float = 30.0
	if at_war:
		horizon_days = 60.0
	var need: float = _need(pm, tag, design_id, horizon_days)
	if need <= 0.001:
		return 1.0
	return _stock(pm, tag, design_id) / need


func _stock_bag(pm: Node, tag: String) -> Dictionary:
	if pm != null and pm.has_method("get_country_equipment_stockpile"):
		var bag_v: Variant = pm.call("get_country_equipment_stockpile", tag)
		if bag_v is Dictionary:
			return bag_v
	return {}


func _tracked_designs(pm: Node, tag: String) -> Array[String]:
	var found: Dictionary = {}
	for factory in _factories(pm, tag):
		var current: String = factory.current_production_design.strip_edges()
		if not current.is_empty():
			found[current] = true
	for key in _stock_bag(pm, tag).keys():
		if int(_stock_bag(pm, tag)[key]) > 0:
			found[str(key)] = true
	var out: Array[String] = []
	for key in found.keys():
		out.append(str(key))
	out.sort()
	return out


func _completed_techs(tag: String) -> Array:
	var out: Array = []
	var tech: Node = _root_node("TechnologyManager")
	if tech == null:
		return out
	var cs_v: Variant = tech.get("country_state")
	if not (cs_v is Dictionary):
		return out
	var st_v: Variant = (cs_v as Dictionary).get(tag, {})
	if not (st_v is Dictionary):
		return out
	var done_v: Variant = (st_v as Dictionary).get("completed", {})
	if done_v is Dictionary:
		for key in (done_v as Dictionary).keys():
			out.append(str(key))
	elif done_v is Array:
		for key in done_v:
			out.append(str(key))
	out.sort()
	return out


func _peace() -> Dictionary:
	var gd: Node = _root_node("GameData")
	if gd == null or not gd.has_method("peek_peace_state"):
		return {}
	var ps_v: Variant = gd.call("peek_peace_state")
	if ps_v is Dictionary:
		return ps_v
	return {}


func _at_war(ps: Dictionary, tag: String) -> bool:
	var cw_v: Variant = ps.get("campaign_wars", {})
	if not (cw_v is Dictionary):
		return false
	var wars_v: Variant = (cw_v as Dictionary).get("wars", {})
	if not (wars_v is Dictionary):
		return false
	for key in (wars_v as Dictionary).keys():
		var pair: String = str(key)
		if pair.begins_with(tag + "|") or pair.ends_with("|" + tag):
			return true
		var row_v: Variant = (wars_v as Dictionary)[key]
		if row_v is Dictionary:
			var a: String = str((row_v as Dictionary).get("a", "")).strip_edges().to_upper()
			var b: String = str((row_v as Dictionary).get("b", "")).strip_edges().to_upper()
			if a == tag or b == tag:
				return true
	return false


func _time_manager() -> Node:
	return _root_node("TimeManager")


func _today() -> int:
	var tm: Node = _time_manager()
	if tm == null:
		return 0
	return int(tm.get("total_days_elapsed"))


func _year() -> int:
	var tm: Node = _time_manager()
	if tm == null:
		return 1936
	return int(tm.get("current_year"))


func _month_key() -> int:
	var y: int = 1936
	var m: int = 1
	var tm: Node = _time_manager()
	if tm != null:
		y = int(tm.get("current_year"))
		m = int(tm.get("current_month"))
	return y * 12 + m


func _day_of_month() -> int:
	var tm: Node = _time_manager()
	if tm == null:
		return 0
	return int(tm.get("current_day"))


func _is_monthly(tag: String) -> bool:
	var day: int = _day_of_month()
	if day <= 0:
		return false
	return day == stagger_day(tag)


func _player_tag() -> String:
	var leader: Node = _root_node("LeaderManager")
	if leader == null or not leader.has_method("get_player_country_tag"):
		return ""
	return str(leader.call("get_player_country_tag")).strip_edges().to_upper()


func _nation(tag: String) -> Dictionary:
	var who: String = tag.strip_edges().to_upper()
	if not _nations.has(who):
		_nations[who] = {
			"retools": [],
			"holds": {},
			"shortage_short": {},
			"shortage_seen": {},
			"known_factories": [],
			"idle_factories": [],
			"completed_techs": [],
			"unlocked_designs": [],
			"at_war": false,
			"seen": false,
			"plans": 0,
			"last_plan_day": -1,
			"shipyard_need_months": 0,
			"shipyard_gap_noted": false,
			"leaks": [],
		}
	return _nations[who]


func _add_trigger(tag: String, reason: String) -> void:
	var who: String = tag.strip_edges().to_upper()
	if not _triggers.has(who):
		_triggers[who] = []
	var rows: Array = _triggers[who]
	if reason not in rows:
		rows.append(reason)
	_triggers[who] = rows


func _has_trigger(tag: String) -> bool:
	return _triggers.has(tag) and (_triggers[tag] as Array).size() > 0


func _has_trigger_reason(tag: String, reason: String) -> bool:
	if not _triggers.has(tag):
		return false
	return reason in (_triggers[tag] as Array)


func _clear_triggers(tag: String) -> void:
	_triggers.erase(tag)
