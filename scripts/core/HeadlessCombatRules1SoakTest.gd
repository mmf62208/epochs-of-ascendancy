extends SceneTree

## COMBAT-RULES-1 multi-day switch-on agreement check.
## Real 1936 world (CampaignLoopTestBoot board, scenario formations, 1936
## garrisons, USA observer). Wars are declared by the AI and every land battle
## is opened by the AI. Each day, right after the day's marches and right
## before the open land battles tick, every open battle is sampled:
##   live    = the shared rules evaluated on the inputs the live tick builds
##             (_rules_tick_inputs on the battle as it stands at tick time)
##   ai      = BattleManager._ai_front_powers (rules_modifiers)
##   preview = ProvinceInsight.get_battle_preview
## The day is then finished through the normal day_battles steps.
## Fails if no battle was ever checked, or if any sample disagrees.
## Switch off afterwards: no rules_* save keys.
##
##   EOA_COMBAT_RULES=1 tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessCombatRules1SoakTest.gd

const ENV_KEY := "EOA_COMBAT_RULES"
const TARGET_FIGHT_DAYS := 8
const MAX_DAYS := 320
const TOL := 0.01

var _failures := 0
var _mm: Node = null
var _bm: Node = null
var _tm: Node = null
var _lm: Node = null
var _sm: Node = null
var _rules: Object = null
var _insight: Script = null
var _boot: GDScript = null
var _war: GDScript = null

var _fight_days := 0
var _checks := 0
var _mismatch := 0
var _max_dev := 0.0
var _days_run := 0
var _started_seen := 0
var _resolved_seen := 0
var _later_day_checks := 0
var _hold_checks := 0
var _mismatch_lines: Array = []
var _started_ids: Dictionary = {}
var _cas_checks := 0
var _cas_mismatch := 0
var _cas_att_checks := 0
var _cas_def_checks := 0


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment(ENV_KEY, "1")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessCombatRules1SoakTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessCombatRules1SoakTest: ", msg)


func _run() -> void:
	var wall0 := Time.get_ticks_msec()
	_mm = root.get_node_or_null("MapManager")
	_bm = root.get_node_or_null("BattleManager")
	_tm = root.get_node_or_null("TimeManager")
	_lm = root.get_node_or_null("LeaderManager")
	_sm = root.get_node_or_null("SupplyManager")
	_boot = load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	var cap: GDScript = load("res://scripts/core/CapitulationDomain.gd") as GDScript
	var endd: GDScript = load("res://scripts/core/CampaignEndDomain.gd") as GDScript
	var rules_scr: Script = load("res://scripts/combat/CombatRules.gd") as Script
	_insight = load("res://scripts/map/ProvinceInsight.gd") as Script
	if _mm == null or _bm == null or _tm == null or _lm == null or _boot == null or _war == null or cap == null or endd == null:
		_fail("autoloads missing")
		_finish(wall0)
		return
	if rules_scr == null or _insight == null:
		_fail("CombatRules.gd or ProvinceInsight.gd missing")
		_finish(wall0)
		return
	_rules = rules_scr
	if not bool(_rules.call("enabled")):
		_fail("switch is not on (EOA_COMBAT_RULES != 1)")
		_finish(wall0)
		return
	if not _bm.has_method("_rules_tick_inputs") or not _bm.has_method("_ai_front_powers"):
		_fail("BattleManager lacks the shared-rules hooks")
		_finish(wall0)
		return

	if "formations" in _lm and _lm.formations is Dictionary:
		(_lm.formations as Dictionary).clear()
	_bm.set("include_player_in_ai_land_battles", false)
	if "_open_land_battles" in _bm:
		_bm._open_land_battles = []
	if _bm.has_method("reset_ai_war1_for_test"):
		_bm.call("reset_ai_war1_for_test")
	if "_pending_light_captures" in _bm:
		_bm._pending_light_captures.clear()
	if not _boot.boot(_mm, _sm, "USA"):
		_fail("boot failed")
		_finish(wall0)
		return
	_boot.set_observer("USA")
	cap.apply_economy_factories_to_map()
	_war.reset_for_test()
	cap.reset_for_test()
	endd.call("reset_for_test")
	_war.clear_rule_overrides()
	var spawned := _spawn_world()
	var garr := 0
	if _lm.has_method("seed_1936_start_garrisons"):
		var gs: Variant = _lm.call("seed_1936_start_garrisons", true)
		if gs is Dictionary:
			garr = int((gs as Dictionary).get("placed", 0))
	print("SOAK_CR1 boot spawned=%d garrisons=%d switch_on=%s" % [spawned, garr, str(bool(_rules.call("enabled")))])

	if _bm.has_signal("battle_started"):
		_bm.battle_started.connect(func(ctx: Dictionary) -> void:
			_started_seen += 1
			_started_ids[str(ctx.get("id", ctx.get("battle_id", "")))] = true
		)
	if _bm.has_signal("battle_resolved"):
		_bm.battle_resolved.connect(func(_res: Dictionary) -> void:
			_resolved_seen += 1
		)

	# Live F5 equivalent: light sim, split day_emit / day_ai / day_battles.
	_tm.set("_live_f5_equiv_clock", true)
	_tm.paused = false
	for d in range(1, MAX_DAYS + 1):
		await _advance_one_day(d)
		_days_run = d
		await process_frame
		await process_frame
		if _fight_days >= TARGET_FIGHT_DAYS:
			break
		if bool(_tm.call("_campaign_clock_locked")) if _tm.has_method("_campaign_clock_locked") else false:
			break
	_tm.set("_live_f5_equiv_clock", false)

	print("SOAK_CR1 summary days_run=%d fight_days=%d battles_checked=%d later_day_checks=%d hold_checks=%d mismatches=%d max_dev=%.6f battles_started=%d battles_resolved=%d" % [
		_days_run, _fight_days, _checks, _later_day_checks, _hold_checks, _mismatch, _max_dev, _started_seen, _resolved_seen,
	])
	if _checks <= 0:
		_fail("no open AI battle was checked in %d days (started=%d)" % [_days_run, _started_seen])
	elif _mismatch > 0:
		for line in _mismatch_lines:
			print("  MISMATCH ", line)
		_fail("%d of %d battle-day checks disagree (max_dev=%.4f)" % [_mismatch, _checks, _max_dev])
	else:
		_pass("preview = AI = live on %d battle-day checks over %d fight days (max_dev=%.6f)" % [_checks, _fight_days, _max_dev])
	if _fight_days < 5:
		print("  [NOTE] HeadlessCombatRules1SoakTest: only %d fight days collected" % _fight_days)

	_focused_cases()
	print("SOAK_CR1 cas_coverage cas_battle_days=%d cas_mismatches=%d attacker_cas_days=%d defender_cas_days=%d" % [
		_cas_checks, _cas_mismatch, _cas_att_checks, _cas_def_checks,
	])
	if _cas_checks <= 0:
		print("  [NOTE] HeadlessCombatRules1SoakTest: the scenario produced no CAS-active battle-day; CAS is covered by the focused CAS cases")
	_check_switch_off()
	_finish(wall0)


func _finish(wall0: int) -> void:
	var ok := _failures == 0
	print("SOAK_CR1 wall_ms=%d" % (Time.get_ticks_msec() - wall0))
	print("HeadlessCombatRules1SoakTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessCombatRules1SoakTest: RESULT=", "PASS" if ok else "FAIL")
	print("RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _spawn_world() -> int:
	var majors := ["GER", "FRA", "ENG", "USA", "SOV", "ITA", "JAP"]
	var provs: Dictionary = _mm.call("get_all_provinces")
	var by_owner: Dictionary = {}
	for pid_k in provs.keys():
		var p = provs[pid_k]
		if p == null or bool(p.is_sea):
			continue
		var ot := str(p.owner_tag).strip_edges().to_upper()
		if ot.is_empty():
			continue
		if not by_owner.has(ot):
			by_owner[ot] = []
		(by_owner[ot] as Array).append(int(p.id))
	var spawner_scr: GDScript = load("res://scripts/formations/FormationSpawner.gd") as GDScript
	var spawner: Node = spawner_scr.new() as Node
	var owner_tags: Array = by_owner.keys()
	owner_tags.sort()
	var spawned := 0
	for tag_v in owner_tags:
		var tag := str(tag_v)
		var owned_arr: Array = by_owner[tag]
		owned_arr.sort()
		var owned_typed: Array[int] = []
		for pid_i in owned_arr:
			owned_typed.append(int(pid_i))
		var border_ids: Array = []
		for pid_i in owned_typed:
			var nbrs: Array = _mm.call("get_adjacent_provinces", pid_i, true)
			for nid_v in nbrs:
				var np = _mm.call("get_province", int(nid_v))
				if np != null and not bool(np.is_sea):
					var notag := str(np.owner_tag).strip_edges().to_upper()
					if not notag.is_empty() and notag != tag:
						border_ids.append(pid_i)
						break
		var cap_id := int(owned_typed[0]) if not owned_typed.is_empty() else 0
		var cnt := 8 if majors.has(tag) else 4
		spawner.spawn_test_formations_for_country(tag, cnt, cap_id, owned_typed, [], border_ids)
		spawned += cnt
	spawner.free()
	return spawned


func _pending() -> Array:
	var raw: Variant = _tm.get("_pending_sim_events")
	return raw if raw is Array else []


func _advance_one_day(d: int) -> void:
	_tm.paused = false
	_tm.call("advance_days", 1.0)
	var guard := 0
	var checked_today := 0
	while not _pending().is_empty() and guard < 40:
		guard += 1
		var q := _pending()
		var nxt: Dictionary = q[0] if q[0] is Dictionary else {}
		var kind := str(nxt.get("kind", ""))
		if kind != "day_battles":
			_tm.call("_flush_sim_events")
			continue
		# Same steps as TimeManager day_battles, with the sample in between
		# the marches and the battle tick.
		q.pop_front()
		_tm.call("_reseed_sim_day", int(nxt.get("elapsed", _tm.total_days_elapsed)))
		var defer_combat := bool(_tm.call("smoke_advance_should_defer_combat"))
		var n_res := 0
		if not defer_combat:
			_tm.call("_campaign_before_battles")
			_tm.call("_tick_own_land_marches")
			checked_today = _sample_open_battles(d)
			var resolved: Variant = _bm.call("tick_open_land_battles", 1.0)
			if resolved is Array:
				for ev in resolved as Array:
					if ev is Dictionary and bool((ev as Dictionary).get("resolved", false)):
						n_res += 1
			_tm.call("_campaign_after_battles")
		var light := bool(_tm.call("is_interactive_light_sim"))
		if n_res > 0 and light:
			_tm.call_deferred("_tick_out_of_combat_recovery")
			_tm.call_deferred("_tick_organize_queue")
		else:
			_tm.call("_tick_out_of_combat_recovery")
			_tm.call("_tick_organize_queue")
	if checked_today > 0:
		_fight_days += 1
		print("SOAK_CR1 fight_day=%d calendar_day=%d battles_checked=%d open_after=%d" % [
			_fight_days, d, checked_today, (_bm.call("get_open_land_battles") as Array).size(),
		])


func _sample_open_battles(d: int) -> int:
	var raw: Variant = _bm.get("_open_land_battles")
	if not (raw is Array):
		return 0
	var n := 0
	for b_v in raw as Array:
		if not (b_v is Dictionary):
			continue
		var battle: Dictionary = b_v
		if bool(battle.get("withdraw_pending", false)):
			continue
		if _check_battle(d, battle):
			n += 1
	return n


func _live_rules(battle: Dictionary) -> Dictionary:
	var from_id := int(battle.get("from_id", -1))
	var to_id := int(battle.get("to_id", -1))
	var first_day := int(battle.get("days_elapsed", 0)) == 0
	var cas_v: Variant = _bm.call("_land_battle_cas", battle)
	var cas: Dictionary = cas_v if cas_v is Dictionary else {}
	var att_p := float(battle.get("att_power", 0.0)) + float(cas.get("cas_att", 0.0))
	var def_p := float(battle.get("def_power", 0.0)) + float(cas.get("cas_def", 0.0))
	# Fix R1: with the switch on, the live tick fights with the strength still
	# standing, summed the same way the AI and the preview sum it.
	if _bm.has_method("_rules_standing_powers"):
		var st_v: Variant = _bm.call("_rules_standing_powers", str(battle.get("att_tag", "")), from_id, str(battle.get("def_tag", "")), to_id)
		var st: Dictionary = st_v if st_v is Dictionary else {}
		if int(st.get("att_n", 0)) > 0:
			att_p = float(st.get("attacker_power", att_p)) + float(cas.get("cas_att", 0.0))
		if int(st.get("def_n", 0)) > 0:
			def_p = float(st.get("defender_power", def_p)) + float(cas.get("cas_def", 0.0))
	var plan := float(_bm.call("_side_avg_stat", battle, "att_fids", "att_fid", "planning"))
	var trench := float(_bm.call("_side_avg_stat", battle, "def_fids", "def_fid", "entrenchment"))
	var att_sup_v: Variant = _bm.call("_land_side_supply_state", str(battle.get("att_tag", "")), from_id)
	var def_sup_v: Variant = _bm.call("_land_side_supply_state", str(battle.get("def_tag", "")), to_id)
	var att_sup: Dictionary = att_sup_v if att_sup_v is Dictionary else {}
	var def_sup: Dictionary = def_sup_v if def_sup_v is Dictionary else {}
	var stance := str(battle.get("att_stance", "press")).to_lower()
	var ground_hard := bool(_bm.call("_resolve_ground_hard", battle, to_id))
	var inputs_v: Variant = _bm.call("_rules_tick_inputs", battle, from_id, to_id, att_p, def_p, plan, trench, att_sup, def_sup, stance, ground_hard, first_day)
	var inputs: Dictionary = inputs_v if inputs_v is Dictionary else {}
	var out_v: Variant = _rules.call("evaluate", inputs)
	var out: Dictionary = out_v if out_v is Dictionary else {}
	out["_inputs"] = inputs
	out["_cas_att"] = float(cas.get("cas_att", 0.0))
	out["_cas_def"] = float(cas.get("cas_def", 0.0))
	out["_base_att"] = att_p
	out["_base_def"] = def_p
	return out


func _mods_key(mods_v: Variant) -> String:
	if not (mods_v is Array):
		return "<none>"
	var parts: Array = []
	for m in mods_v as Array:
		if m is Dictionary:
			var row: Dictionary = m
			parts.append("%s/%s=%.4f" % [str(row.get("id", "")), str(row.get("side", "")), float(row.get("multiplier", 0.0))])
	parts.sort()
	return ",".join(PackedStringArray(parts))


func _check_battle(d: int, battle: Dictionary) -> bool:
	var from_id := int(battle.get("from_id", -1))
	var to_id := int(battle.get("to_id", -1))
	var att_tag := str(battle.get("att_tag", "")).strip_edges().to_upper()
	var def_tag := str(battle.get("def_tag", "")).strip_edges().to_upper()
	var live := _live_rules(battle)
	var ai_v: Variant = _bm.call("_ai_front_powers", att_tag, from_id, def_tag, to_id)
	var ai: Dictionary = ai_v if ai_v is Dictionary else {}
	var att_p: Object = _mm.call("get_province", from_id)
	var def_p: Object = _mm.call("get_province", to_id)
	var prev: Dictionary = {}
	if att_p != null and def_p != null:
		var pv: Variant = _insight.call("get_battle_preview", att_p, def_p)
		if pv is Dictionary:
			prev = pv
	var live_att := float(live.get("attacker_power", -1.0))
	var live_def := float(live.get("defender_power", -1.0))
	var ai_att := float(ai.get("attacker_power", -2.0))
	var ai_def := float(ai.get("defender_power", -2.0))
	var pv_att := float(prev.get("attack_power", -3.0))
	var pv_def := float(prev.get("defense_power", -3.0))
	var live_mods := _mods_key(live.get("modifiers", []))
	var ai_mods := _mods_key(ai.get("rules_modifiers", null))
	var live_reason := str(live.get("main_reason", ""))
	var ai_reason := str(ai.get("rules_main_reason", ""))
	var dev := maxf(maxf(absf(live_att - ai_att), absf(live_def - ai_def)), maxf(absf(live_att - pv_att), absf(live_def - pv_def)))
	dev = maxf(dev, maxf(absf(ai_att - pv_att), absf(ai_def - pv_def)))
	_max_dev = maxf(_max_dev, dev)
	_checks += 1
	var elapsed := int(battle.get("days_elapsed", 0))
	if elapsed > 0:
		_later_day_checks += 1
	var stance := str(battle.get("att_stance", "press")).to_lower()
	if stance == "hold":
		_hold_checks += 1
	var powers_ok := dev <= TOL
	var mods_ok := live_mods == ai_mods and live_reason == ai_reason
	var line := "day=%d battle=%s %s %d->%d %s elapsed=%d stance=%s live=%.4f/%.4f ai=%.4f/%.4f preview=%.4f/%.4f dev=%.4f cas=%.2f/%.2f live_mods=[%s] ai_mods=[%s] live_reason=%s ai_reason=%s live_inputs=%s" % [
		d, str(battle.get("id", "")), att_tag, from_id, to_id, def_tag, elapsed, stance,
		live_att, live_def, ai_att, ai_def, pv_att, pv_def, dev,
		float(live.get("_cas_att", 0.0)), float(live.get("_cas_def", 0.0)),
		live_mods, ai_mods, live_reason, ai_reason, str(live.get("_inputs", {})),
	]
	var cas_active := float(live.get("_cas_att", 0.0)) > 0.0 or float(live.get("_cas_def", 0.0)) > 0.0
	if cas_active:
		_cas_checks += 1
		if float(live.get("_cas_att", 0.0)) > 0.0:
			_cas_att_checks += 1
		if float(live.get("_cas_def", 0.0)) > 0.0:
			_cas_def_checks += 1
	if powers_ok and mods_ok:
		print("AGREE ", line)
	else:
		_mismatch += 1
		if cas_active:
			_cas_mismatch += 1
		_mismatch_lines.append(line)
		print("DISAGREE ", line)
	return true


func _check_switch_off() -> void:
	if OS.has_method("unset_environment"):
		OS.unset_environment(ENV_KEY)
	else:
		OS.set_environment(ENV_KEY, "")
	if bool(_rules.call("enabled")):
		_fail("switch did not turn off")
		return
	var bad: Array = []
	var save_v: Variant = _bm.call("get_save_data")
	_collect_rules_keys(save_v, "save", bad)
	var open_v: Variant = _bm.call("get_open_land_battles")
	_collect_rules_keys(open_v, "open", bad)
	if not bad.is_empty():
		_fail("switch off left rules keys: %s" % str(bad))
		return
	_pass("switch off: no rules save keys")


func _collect_rules_keys(v: Variant, path: String, bad: Array) -> void:
	if v is Dictionary:
		for k in (v as Dictionary).keys():
			var ks := str(k)
			if ks.begins_with("rules_") or "combat_rules" in ks:
				bad.append(path + "." + ks)
			_collect_rules_keys((v as Dictionary)[k], path + "." + ks, bad)
	elif v is Array:
		var i := 0
		for item in v as Array:
			_collect_rules_keys(item, path + "[%d]" % i, bad)
			i += 1

func _focus_unit(fid: String, tag: String, pid: int, kind: String, planning: float, trench: float) -> Object:
	var scr: GDScript = load("res://scripts/formations/Formation.gd") as GDScript
	var f: Object = scr.new()
	f.set("formation_id", fid)
	f.set("country_tag", tag)
	f.set("formation_type", kind)
	f.set("design_id", "infantry_1936")
	f.set("stationed_province_id", pid)
	f.set("strength", 1.0)
	f.set("organization", 1.0)
	f.set("readiness", 1.0)
	f.set("planning", planning)
	f.set("entrenchment", trench)
	f.set("is_in_combat", false)
	f.set("name", fid)
	_lm.call("register_formation", f)
	return f


func _focus_edge() -> Dictionary:
	var provs: Dictionary = _mm.call("get_all_provinces")
	var fallback: Dictionary = {}
	var ids: Array = provs.keys()
	ids.sort()
	for id_v in ids:
		var to_id := int(id_v)
		var tp: Object = provs[id_v]
		if tp == null or bool(tp.get("is_sea")):
			continue
		var dt := str(tp.get("controller_tag")).strip_edges().to_upper()
		if dt.is_empty():
			continue
		for n_v in _mm.call("get_adjacent_provinces", to_id, true) as Array:
			var from_id := int(n_v)
			var fp: Object = _mm.call("get_province", from_id)
			if fp == null or bool(fp.get("is_sea")):
				continue
			var at := str(fp.get("controller_tag")).strip_edges().to_upper()
			if at.is_empty() or at == dt:
				continue
			var edge := {"from_id": from_id, "to_id": to_id, "att_tag": at, "def_tag": dt}
			if to_id == 710868 and dt == "ITA" and at == "FRA":
				return edge
			if fallback.is_empty():
				fallback = edge
	return fallback


func _focused_cases() -> void:
	var edge := _focus_edge()
	if edge.is_empty():
		_fail("focused cases: no border edge found")
		return
	var saved_open: Array = (_bm.get("_open_land_battles") as Array).duplicate()
	var forms: Dictionary = _lm.get("formations")
	var moved: Dictionary = {}
	for fid in forms.keys():
		var f: Object = forms[fid]
		if f != null and "stationed_province_id" in f:
			var sid := int(f.get("stationed_province_id"))
			if sid == int(edge["from_id"]) or sid == int(edge["to_id"]):
				moved[fid] = f
				forms.erase(fid)
	_focused_case("garrison", edge, false)
	_focused_case("hold", edge, true)
	# COMBAT-RULES-1b: CAS on one side, 3 days, Press and Hold.
	_focused_case("cas_att_press", edge, false, "att")
	_focused_case("cas_att_hold", edge, true, "att")
	_focused_case("cas_def_press", edge, false, "def")
	_focused_case("cas_def_hold", edge, true, "def")
	for fid in forms.keys():
		if str(fid).begins_with("cr1r2_"):
			forms.erase(fid)
	for fid in moved.keys():
		forms[fid] = moved[fid]
	_bm.set("_open_land_battles", saved_open)
	_lm.call("invalidate_leader_cache", str(edge["att_tag"]))
	_lm.call("invalidate_leader_cache", str(edge["def_tag"]))


func _focus_wing(fid: String, tag: String, pid: int) -> Object:
	var scr: GDScript = load("res://scripts/formations/Formation.gd") as GDScript
	var f: Object = scr.new()
	f.set("formation_id", fid)
	f.set("country_tag", tag)
	f.set("formation_type", "air_wing")
	f.set("stationed_province_id", pid)
	f.set("strength", 1.0)
	f.set("organization", 1.0)
	f.set("readiness", 1.0)
	f.set("current_air_mission", "CAS")
	f.set("assigned_region_id", 0)
	f.set("name", fid)
	_lm.call("register_formation", f)
	return f


func _focused_case(label: String, edge: Dictionary, hold: bool, cas_side: String = "") -> void:
	var from_id := int(edge["from_id"])
	var to_id := int(edge["to_id"])
	var at := str(edge["att_tag"])
	var dt := str(edge["def_tag"])
	var forms: Dictionary = _lm.get("formations")
	for fid in forms.keys():
		if str(fid).begins_with("cr1r2_"):
			forms.erase(fid)
	_bm.set("_open_land_battles", [])
	var att_id := "cr1r2_%s_att" % label
	var def_id := "cr1r2_%s_def" % label
	var gar_id := "cr1r2_%s_garrison" % label
	_focus_unit(att_id, at, from_id, "division", 0.80, 0.0)
	var defender := _focus_unit(def_id, dt, to_id, "division", 0.0, 0.06)
	_focus_unit(gar_id, dt, to_id, "garrison", 0.0, 0.24)
	if hold:
		# An attacker standing in the source province but outside the battle.
		_focus_unit("cr1r2_%s_reserve" % label, at, from_id, "division", 0.0, 0.0)
	# A CAS wing of one side, stationed on the battle province.
	if cas_side == "att":
		_focus_wing("cr1r2_%s_wing" % label, at, to_id)
	elif cas_side == "def":
		_focus_wing("cr1r2_%s_wing" % label, dt, to_id)
	var fp: Object = _mm.call("get_province", from_id)
	var tp: Object = _mm.call("get_province", to_id)
	var before := _failures
	var listed_ids: Array = []
	for row in _bm.call("get_divisions_at_province", to_id, dt) as Array:
		listed_ids.append(str((row as Dictionary).get("formation_id", "")))
	if not listed_ids.has(def_id) or not listed_ids.has(gar_id):
		_fail("%s: fixture units missing at province %d: %s" % [label, to_id, str(listed_ids)])
		return

	# No open battle: fresh-attack view (day 0, press), averaging the whole province.
	var fresh_sit: Dictionary = _bm.call("_rules_situational", at, from_id, dt, to_id)
	var fresh_ai: Dictionary = _bm.call("_ai_front_powers", at, from_id, dt, to_id)
	var fresh_base: Dictionary = _bm.call("_rules_standing_powers", at, from_id, dt, to_id)
	fresh_sit["attacker_power"] = fresh_base["attacker_power"]
	fresh_sit["defender_power"] = fresh_base["defender_power"]
	fresh_sit["stance"] = "press"
	fresh_sit["day_index"] = 0
	fresh_sit["entrenchment"] = 0.15
	var fresh_expect: Dictionary = _rules.call("evaluate", fresh_sit)
	if absf(float(fresh_ai.get("attacker_power", -1.0)) - float(fresh_expect["attacker_power"])) > TOL \
			or absf(float(fresh_ai.get("defender_power", -1.0)) - float(fresh_expect["defender_power"])) > TOL:
		_fail("%s: no-battle province lost the fresh-attack view" % label)

	var terrain := str(tp.get("terrain"))
	if terrain.is_empty():
		terrain = "plains"
	var battle := {
		"id": "cr1r2_%s" % label,
		"from_id": from_id,
		"to_id": to_id,
		"att_tag": at,
		"def_tag": dt,
		"att_fid": att_id,
		"def_fid": def_id,
		"att_fids": [att_id],
		"def_fids": [def_id],
		"att_org": 1.0,
		"def_org": 1.0,
		"att_power": 1.0,
		"def_power": 1.0,
		"combat_width": 80.0,
		"terrain": terrain,
		"days_elapsed": 0,
		"att_stance": "press",
		"ground_hard": bool(_bm.call("_target_is_ground_hard", tp, to_id)),
	}
	_bm.call("_rebuild_land_battle_powers", battle)
	(_bm.get("_open_land_battles") as Array).append(battle)
	var hold_days := 0
	var cas_days := 0
	for day in range(3):
		if hold:
			var set_v: Variant = _bm.call("set_land_battle_stance", att_id, "hold")
			if not (set_v is Dictionary) or str(battle.get("att_stance", "")) != "hold":
				_fail("%s day %d: could not set hold stance: %s" % [label, day, str(set_v)])
		var elapsed := int(battle.get("days_elapsed", 0))
		var ai: Dictionary = _bm.call("_ai_front_powers", at, from_id, dt, to_id)
		var pv: Dictionary = _insight.call("get_battle_preview", fp, tp)
		var trench := float(defender.get("entrenchment"))
		var cas_v: Variant = _bm.call("_land_battle_cas", battle)
		var cas: Dictionary = cas_v if cas_v is Dictionary else {}
		var cas_att := float(cas.get("cas_att", 0.0))
		var cas_def := float(cas.get("cas_def", 0.0))
		var ev: Dictionary = _bm.call("_tick_one_open_land_battle", battle)
		var la := float(ev.get("rules_attacker_power", -1.0))
		var ld := float(ev.get("rules_defender_power", -1.0))
		var aa := float(ai.get("attacker_power", -2.0))
		var ad := float(ai.get("defender_power", -2.0))
		var pa := float(pv.get("attack_power", -3.0))
		var pd := float(pv.get("defense_power", -3.0))
		var dev := maxf(maxf(absf(la - aa), absf(ld - ad)), maxf(absf(la - pa), absf(ld - pd)))
		var mods: Array = ai.get("rules_modifiers", [])
		var ok := la >= 0.0 and ld >= 0.0 and dev <= TOL
		ok = ok and str(ev.get("rules_main_reason", "")) == str(ai.get("rules_main_reason", "x"))
		var ent_live := 1.0 + 0.20 * clampf(trench, 0.0, 1.0)
		var saw_ent := false
		var saw_hold := false
		var saw_plan := false
		for m in mods:
			var row: Dictionary = m
			if str(row.get("id", "")) == "entrenchment":
				saw_ent = absf(float(row.get("multiplier", 0.0)) - ent_live) <= 0.0001
			if str(row.get("id", "")) == "stance" and str(row.get("label", "")) == "Hold":
				saw_hold = absf(float(row.get("multiplier", 0.0)) - 0.85) <= 0.0001
			if str(row.get("id", "")) == "planning":
				saw_plan = true
		if not saw_ent:
			ok = false
		if hold:
			if saw_hold:
				hold_days += 1
			else:
				ok = false
		if elapsed > 0 and saw_plan:
			ok = false
		if cas_side == "att" and cas_att > 0.0 and cas_def <= 0.0:
			cas_days += 1
		elif cas_side == "def" and cas_def > 0.0 and cas_att <= 0.0:
			cas_days += 1
		elif not cas_side.is_empty():
			ok = false
			_fail("%s day %d: CAS fixture not active on the %s side only (cas=%.2f/%.2f)" % [label, day, cas_side, cas_att, cas_def])
		print("FOCUS %s %s %d->%d %s elapsed=%d stance=%s defender_entrenchment=%.2f live=%.4f/%.4f ai=%.4f/%.4f preview=%.4f/%.4f dev=%.4f ai_mods=[%s]" % [
			label, at, from_id, to_id, dt, elapsed, str(battle.get("att_stance", "")), trench,
			la, ld, aa, ad, pa, pd, dev, _mods_key(mods),
		] + " cas=%.2f/%.2f" % [cas_att, cas_def])
		if not ok:
			_fail("%s day %d: live, AI and preview disagree" % [label, day])
		if bool(ev.get("resolved", false)):
			# The third day's check already compared live, AI and preview above.
			if day < 2:
				_fail("%s resolved before three daily checks" % label)
			break
	if hold and hold_days < 2:
		_fail("hold: only %d days with the Hold modifier" % hold_days)
	if not cas_side.is_empty() and cas_days < 3:
		_fail("%s: CAS active on only %d of 3 days" % [label, cas_days])
	_bm.set("_open_land_battles", [])
	if _failures == before:
		if cas_side.is_empty():
			_pass("focused %s: live = AI = preview over 3 days" % label)
		else:
			_pass("focused %s: CAS on %s side, live = AI = preview over 3 days" % [label, cas_side])

