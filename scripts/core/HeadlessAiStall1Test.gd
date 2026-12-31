extends SceneTree

## AI-STALL-1: plan_day carries min_ratio only when EOA_AI_STALL_FIX=1.
## Switch off keeps the hardcoded 1.5 gate. The 1.0 floor stays.
## On base (no switch) the source checks and the switch-on pick both fail.

const SRC_AI := "res://scripts/combat/LandBattleAi.gd"
const SRC_BM := "res://scripts/combat/BattleManager.gd"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _bm() -> Variant:
	return get_root().get_node_or_null("BattleManager")


func _pm() -> Variant:
	return get_root().get_node_or_null("ProductionManager")


func _lm() -> Variant:
	return get_root().get_node_or_null("LeaderManager")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessAiStall1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessAiStall1Test: ", msg)


func _opp(att: float, need: float) -> Dictionary:
	return {
		"tag": "GER",
		"from_id": 11,
		"to_id": 22,
		"defender_tag": "POL",
		"formation_id": "stall1_ger",
		"has_formation": true,
		"defender_power": 100.0,
		"attacker_power": att,
		"empty_hex": false,
		"min_ratio": need,
	}


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessAiStall1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessAiStall1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _run() -> void:
	var ai_src := FileAccess.get_file_as_string(SRC_AI)
	var bm_src := FileAccess.get_file_as_string(SRC_BM)
	if ai_src.is_empty() or bm_src.is_empty():
		_fail("LandBattleAi/BattleManager source missing")
	if not ai_src.contains("func stall_fix_enabled") or not ai_src.contains("EOA_AI_STALL_FIX"):
		_fail("LandBattleAi missing EOA_AI_STALL_FIX switch")
	else:
		_pass("switch reader present")
	if ai_src.contains("stall_attack_floor") or ai_src.contains("EOA_AI_STALL_FLOOR"):
		_fail("LandBattleAi still has the EOA_AI_STALL_FLOOR variant")
	else:
		_pass("floor variant removed; floor stays 1.0")
	if not bm_src.contains("stall_fix_enabled") or not bm_src.contains("STALL_FIX_MAX_HOPS"):
		_fail("BattleManager missing bounded multi-hop stall fix")
	else:
		_pass("multi-hop hook present")
	if bm_src.contains("stall_attack_floor") or bm_src.contains("EOA_AI_STALL_FLOOR"):
		_fail("BattleManager still has the EOA_AI_STALL_FLOOR variant")
	else:
		_pass("BattleManager long-stall floor stays 1.0")
	OS.set_environment("EOA_AI_STALL_FLOOR", "")
	OS.set_environment("EOA_AI_STALL_TEST", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var off_between: Dictionary = LandBattleAi.plan_day([_opp(110.0, 1.0)], "USA", 3, [], {}, 1)
	if int(off_between.get("started_n", -1)) != 0:
		_fail("switch off accepted ratio 1.10 (started=%s)" % str(off_between.get("started_n")))
	else:
		_pass("switch off rejects 1.10 vs hardcoded 1.5")
	var off_clear: Dictionary = LandBattleAi.plan_day([_opp(200.0, 1.0)], "USA", 3, [], {}, 1)
	var off_picks: Array = off_clear.get("picks", [])
	if off_picks.is_empty():
		_fail("switch off rejected a 2.0 ratio attack")
	else:
		var off_raw: Variant = off_picks[0]
		var off_row: Dictionary = off_raw as Dictionary
		if off_row.has("min_ratio"):
			_fail("switch off copied min_ratio onto the plan row")
		else:
			_pass("switch off plan row has no min_ratio")
	OS.set_environment("EOA_AI_STALL_FIX", "1")
	var on_between: Dictionary = LandBattleAi.plan_day([_opp(110.0, 1.0)], "USA", 3, [], {}, 1)
	var on_picks: Array = on_between.get("picks", [])
	if on_picks.is_empty():
		_fail("switch on rejected ratio 1.10 with min_ratio 1.0")
	else:
		var on_raw: Variant = on_picks[0]
		var on_row: Dictionary = on_raw as Dictionary
		if not on_row.has("min_ratio"):
			_fail("switch on did not carry min_ratio")
		elif absf(float(on_row.get("min_ratio", -1.0)) - 1.0) > 0.0001:
			_fail("switch on min_ratio=%s" % str(on_row.get("min_ratio")))
		else:
			_pass("switch on carries min_ratio and accepts 1.10")
	var on_low: Dictionary = LandBattleAi.plan_day([_opp(90.0, 0.85)], "USA", 3, [], {}, 1)
	if int(on_low.get("started_n", -1)) != 0:
		_fail("switch on accepted ratio 0.90 (floor must stay 1.0)")
	else:
		_pass("switch on still floors min_ratio at 1.0")
	OS.set_environment("EOA_AI_STALL_FLOOR", "0.9")
	OS.set_environment("EOA_AI_STALL_FIX", "1")
	var on_band: Dictionary = LandBattleAi.plan_day([_opp(90.0, 0.85)], "USA", 3, [], {}, 1)
	if int(on_band.get("started_n", -1)) != 0:
		_fail("EOA_AI_STALL_FLOOR=0.9 still lowered the 1.0 floor (started=%s)" % str(on_band.get("started_n")))
	else:
		_pass("EOA_AI_STALL_FLOOR=0.9 is ignored; ratio 0.90 stays rejected")
	_test_long_stall_floor()
	_test_supply_rules()
	_test_real_game_supply_boot()
	_test_r3_no_production_synthesis()
	OS.set_environment("EOA_AI_STALL_FLOOR", "")
	OS.set_environment("EOA_AI_STALL_TEST", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var off_again: Dictionary = LandBattleAi.plan_day([_opp(110.0, 1.0)], "USA", 3, [], {}, 1)
	if int(off_again.get("started_n", -1)) != 0:
		_fail("clearing the switch still accepted 1.10")
	else:
		_pass("clearing the switch restores the 1.5 gate")
	_finish()


func _test_long_stall_floor() -> void:
	if _bm() == null or not _bm().has_method("_ai_min_attack_ratio"):
		_fail("BattleManager._ai_min_attack_ratio missing")
		return
	_bm()._ai_stall["GER"] = {
		"last_progress_day": -10000,
		"commit_to_id": -1,
		"commit_from_id": -1,
	}
	OS.set_environment("EOA_AI_STALL_FIX", "")
	OS.set_environment("EOA_AI_STALL_FLOOR", "0.9")
	var off_ratio: float = float(_bm().call("_ai_min_attack_ratio", "GER"))
	if absf(off_ratio - 1.0) > 0.0001:
		_fail("switch off long-stall ratio=%s" % str(off_ratio))
	else:
		_pass("switch off long-stall floor stays 1.0")
	OS.set_environment("EOA_AI_STALL_FIX", "1")
	OS.set_environment("EOA_AI_STALL_FLOOR", "")
	var on_default: float = float(_bm().call("_ai_min_attack_ratio", "GER"))
	if absf(on_default - 1.0) > 0.0001:
		_fail("switch on default long-stall ratio=%s" % str(on_default))
	else:
		_pass("switch on default long-stall floor stays 1.0")
	OS.set_environment("EOA_AI_STALL_FLOOR", "0.9")
	var on_low: float = float(_bm().call("_ai_min_attack_ratio", "GER"))
	if absf(on_low - 1.0) > 0.0001:
		_fail("switch on long-stall ratio with EOA_AI_STALL_FLOOR=0.9 is %s" % str(on_low))
	else:
		_pass("switch on long-stall floor stays 1.0 even with EOA_AI_STALL_FLOOR=0.9")


func _make_unit(fid: String, tag: String) -> Object:
	var scr: Script = load("res://scripts/formations/Formation.gd") as Script
	var f: Object = scr.new()
	f.set("formation_id", fid)
	f.set("country_tag", tag)
	f.set("formation_type", "division")
	f.set("stationed_province_id", 0)
	f.set("strength", 0.50)
	f.set("organization", 0.90)
	f.set("readiness", 0.90)
	f.set("is_in_combat", false)
	f.set("is_training", false)
	_lm().formations[fid] = f
	return f


func _stock_sum(tag: String) -> int:
	var pile: Dictionary = _pm().get_country_equipment_stockpile(tag)
	var total: int = 0
	for k in pile.keys():
		var cat: String = str(_pm().toe_category_for_stockpile_key(str(k)))
		if cat == "infantry_equipment" or cat == "tanks" or str(k) == "infantry_equipment" or str(k) == "tanks":
			total += int(pile[k])
	return total


func _test_supply_rules() -> void:
	if _pm() == null or _lm() == null:
		_fail("ProductionManager or LeaderManager missing")
		return
	var pocket := {"encircled": true, "pocket": true, "kind": "pocket", "sea_port_ok": false}
	var thin := {"encircled": false, "pocket": false, "kind": "thin"}
	if _pm().stall_fix_delivery_allowed(pocket, "rail", true):
		_fail("pocket rail delivery was allowed")
	elif not _pm().stall_fix_delivery_allowed(pocket, "airlift", false):
		_fail("pocket airlift was refused")
	elif _pm().stall_fix_delivery_allowed(pocket, "sealift", false):
		_fail("pocket sealift without a port was allowed")
	elif not _pm().stall_fix_delivery_allowed(pocket, "sealift", true):
		_fail("pocket sealift with a port was refused")
	elif not _pm().stall_fix_delivery_allowed(thin, "rail", false):
		_fail("thin rail delivery was refused")
	else:
		_pass("cut-off delivery allows only sea with a port or air")
	if absf(_pm().stall_fix_strength_step(true) - 0.01) > 0.0001:
		_fail("in-combat step=%s" % str(_pm().stall_fix_strength_step(true)))
	elif absf(_pm().stall_fix_strength_step(false) - 0.03) > 0.0001:
		_fail("out-of-combat step=%s" % str(_pm().stall_fix_strength_step(false)))
	else:
		_pass("in-combat strength step is slower than connected recovery")
	OS.set_environment("EOA_AI_STALL_FIX", "1")
	OS.set_environment("EOA_AI_STALL_TEST", "1")
	var invented: Dictionary = _pm().ensure_demo_combat_stock("stall1_r2_empty", "GER")
	if not invented.is_empty():
		_fail("switch on ensure_demo invented %s" % str(invented))
	else:
		_pass("switch on does not invent combat stock")
	_pm().add_to_country_equipment_stockpile("GER", "infantry_equipment", 6)
	var before: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	var blocked: Dictionary = _pm().create_equipment_flow(
		"GER", "infantry_equipment", 2, 0, 0, "", "rail", {}
	)
	# Empty destination is not a unit, so the debit still applies.
	if not bool(blocked.get("ok", false)):
		_fail("stocked rail flow failed: %s" % str(blocked.get("error", "")))
	var after_flow: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	if after_flow != before - 2:
		_fail("flow did not draw stockpile before=%d after=%d" % [before, after_flow])
	else:
		_pass("equipment flow draws the national stockpile")
	var unit: Object = _make_unit("stall1_r2_pocket", "GER")
	unit.set_meta("stall_fix_supply_test", pocket)
	var have_pocket: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	var refused: Dictionary = _pm().create_equipment_flow(
		"GER", "infantry_equipment", 2, 0, 0, "stall1_r2_pocket", "rail", {}
	)
	var still: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	if bool(refused.get("ok", false)) or still != have_pocket:
		_fail("pocket rail refill ok=%s stock %d -> %d" % [str(refused.get("ok", false)), have_pocket, still])
	else:
		_pass("cut-off unit gets no rail refill")
	var air: Dictionary = _pm().create_equipment_flow(
		"GER", "infantry_equipment", 1, 0, 0, "stall1_r2_pocket", "airdrop", {}
	)
	if not bool(air.get("ok", false)):
		_fail("pocket airdrop failed: %s" % str(air.get("error", "")))
	else:
		_pass("cut-off unit can receive an airdrop from the stockpile")
	var toe_block: Dictionary = _pm().reinforce_unit_toe_from_stockpile("stall1_r2_pocket")
	if str(toe_block.get("error", "")) != "cutoff":
		_fail("toe reinforce did not stop for a pocket (%s)" % str(toe_block.get("error", "")))
	else:
		_pass("toe reinforce skips cut-off units")
	var days_1: int = int(_pm().call("stall_fix_apply_cutoff_penalty", unit))
	var org_1: float = float(unit.get("organization"))
	var days_2: int = int(_pm().call("stall_fix_apply_cutoff_penalty", unit))
	var org_2: float = float(unit.get("organization"))
	if days_2 != 2 or org_2 >= org_1 - 0.005:
		_fail("cutoff penalty did not grow days=%d org %.3f -> %.3f" % [days_2, org_1, org_2])
	else:
		_pass("cut-off penalties grow with days isolated")
	_pm().stall_fix_clear_cutoff("stall1_r2_pocket")
	var days_3: int = int(_pm().call("stall_fix_apply_cutoff_penalty", unit))
	if days_3 != 1:
		_fail("reconnect did not reset cutoff days (%d)" % days_3)
	else:
		_pass("reopening the route resets cutoff growth")
	var fighter: Object = _make_unit("stall1_r2_fight", "GER")
	fighter.set("is_in_combat", true)
	fighter.set("strength", 0.50)
	var stock_before_fight: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	_pm().call("stall_fix_in_combat_tick", fighter)
	var stock_after_fight: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	var strn_after: float = float(fighter.get("strength"))
	if stock_after_fight != stock_before_fight - 1:
		_fail("in-combat refill did not draw stock %d -> %d" % [stock_before_fight, stock_after_fight])
	elif strn_after > 0.50 + 0.015 or strn_after < 0.50 + 0.005:
		_fail("in-combat strength step landed at %.4f" % strn_after)
	else:
		_pass("in-combat refill is rate-limited and paid from the stockpile")
	var quiet: Object = _make_unit("stall1_r2_quiet", "GER")
	quiet.set("strength", 0.40)
	var paid: bool = bool(_pm().stall_fix_pay_strength("stall1_r2_quiet"))
	if not paid:
		_fail("connected strength payment found no stock")
	elif _pm().get_country_equipment_amount("GER", "infantry_equipment") >= stock_after_fight:
		_fail("connected strength payment did not draw stock")
	else:
		_pass("connected strength refill draws the stockpile")
	_test_r3_rules()


func _test_real_game_supply_boot() -> void:
	var boot_scr: GDScript = load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if boot_scr == null:
		_fail("CampaignLoopTestBoot missing")
		return
	var res: Dictionary = boot_scr.boot_starting_equipment_stockpiles()
	var applied: int = int(res.get("applied", 0))
	if applied < 8:
		_fail("boot_starting_equipment_stockpiles applied=%d (expected >=8)" % applied)
		return
	var ger_rifles: int = _pm().get_country_equipment_amount("GER", "infantry_k98_bolt_action")
	var fra_rifles: int = _pm().get_country_equipment_amount("FRA", "infantry_mas36")
	if ger_rifles < 10000 or fra_rifles < 6000:
		_fail("starting stockpile amounts low GER=%d FRA=%d" % [ger_rifles, fra_rifles])
	else:
		_pass("real-game starting stockpiles loaded (applied=%d GER=%d FRA=%d)" % [applied, ger_rifles, fra_rifles])



func _unit_sum(fid: String) -> int:
	var have: Dictionary = _pm().get_unit_equipment_stock(fid)
	var total: int = 0
	for k in have.keys():
		total += int(have[k])
	return total


func _over_toe(fid: String) -> bool:
	var toe: Dictionary = _pm().get_formation_toe(fid)
	var have: Dictionary = _pm().get_unit_equipment_stock(fid)
	for k in toe.keys():
		if int(have.get(k, 0)) > int(toe[k]):
			return true
	return false


func _test_r3_no_production_synthesis() -> void:
	var pm_src := FileAccess.get_file_as_string("res://scripts/autoload/ProductionManager.gd")
	if pm_src.contains("stall_fix_assign_toe_production") or pm_src.contains("stall_fix_ensure_tag_lines") or pm_src.contains("stallfix_"):
		_fail("runtime stall-fix production synthesis is still present")
	else:
		_pass("runtime stall-fix production synthesis removed")


func _test_r3_rules() -> void:
	if _pm() == null or _lm() == null:
		_fail("ProductionManager or LeaderManager missing for R3")
		return
	var pocket := {"encircled": true, "pocket": true, "kind": "pocket", "sea_port_ok": false}
	OS.set_environment("EOA_AI_STALL_FIX", "1")
	OS.set_environment("EOA_AI_STALL_TEST", "1")
	_pm().add_to_country_equipment_stockpile("GER", "infantry_equipment", 400)
	_pm().add_to_country_equipment_stockpile("GER", "tanks", 60)

	# (1) full-strength unit in combat pays nothing.
	var full: Object = _make_unit("stall1_r3_full", "GER")
	full.set("is_in_combat", true)
	full.set("strength", 1.0)
	var inf0: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	var u0: int = _unit_sum("stall1_r3_full")
	_pm().call("stall_fix_in_combat_tick", full)
	var inf1: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	if inf1 != inf0 or _unit_sum("stall1_r3_full") != u0 or absf(float(full.get("strength")) - 1.0) > 0.0001:
		_fail("full-strength in-combat unit paid: stock %d -> %d, unit %d -> %d" % [inf0, inf1, u0, _unit_sum("stall1_r3_full")])
	else:
		_pass("full-strength unit in combat gets 0 payment")
	if bool(_pm().stall_fix_pay_strength("stall1_r3_full")):
		_fail("stall_fix_pay_strength paid a full-strength unit")
	else:
		_pass("stall_fix_pay_strength refuses strength >= 0.999")

	# (3) payment never pushes unit stock past TOE.
	var dmg: Object = _make_unit("stall1_r3_dmg", "GER")
	dmg.set("is_in_combat", true)
	dmg.set("strength", 0.50)
	var toe_d: Dictionary = _pm().get_formation_toe("stall1_r3_dmg")
	_pm().set_unit_equipment_stock("stall1_r3_dmg", toe_d.duplicate())
	var over := false
	for i in range(6):
		_pm().call("stall_fix_in_combat_tick", dmg)
		if _over_toe("stall1_r3_dmg"):
			over = true
	if over:
		_fail("in-combat payment pushed unit stock past TOE: %s vs %s" % [str(_pm().get_unit_equipment_stock("stall1_r3_dmg")), str(toe_d)])
	else:
		_pass("strength payment never pushes unit stock past TOE")

	# (3) armor formation debits tanks, not infantry_equipment.
	var arm: Object = _make_unit("stall1_r3_armor", "GER")
	arm.set_meta("armor_element", "medium_tank")
	arm.set("strength", 0.50)
	var toe_a: Dictionary = _pm().get_formation_toe("stall1_r3_armor")
	var inf_a0: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	var tank_a0: int = _pm().get_country_equipment_amount("GER", "tanks")
	var paid_a: bool = bool(_pm().stall_fix_pay_strength("stall1_r3_armor"))
	var inf_a1: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	var tank_a1: int = _pm().get_country_equipment_amount("GER", "tanks")
	if not toe_a.has("tanks"):
		_fail("armor test unit TOE has no tanks: %s" % str(toe_a))
	elif not paid_a:
		_fail("armor strength payment found no stock")
	elif tank_a1 != tank_a0 - 1 or inf_a1 != inf_a0:
		_fail("armor payment debited tanks %d -> %d, infantry %d -> %d" % [tank_a0, tank_a1, inf_a0, inf_a1])
	elif _over_toe("stall1_r3_armor"):
		_fail("armor payment pushed unit stock past TOE")
	else:
		_pass("armor strength payment debits tanks and stays within TOE")
	var infu: Object = _make_unit("stall1_r3_inf", "GER")
	infu.set("strength", 0.50)
	var inf_i0: int = _pm().get_country_equipment_amount("GER", "infantry_equipment")
	var tank_i0: int = _pm().get_country_equipment_amount("GER", "tanks")
	var paid_i: bool = bool(_pm().stall_fix_pay_strength("stall1_r3_inf"))
	if not paid_i or _pm().get_country_equipment_amount("GER", "infantry_equipment") != inf_i0 - 1 or _pm().get_country_equipment_amount("GER", "tanks") != tank_i0:
		_fail("infantry strength payment did not debit infantry_equipment only")
	else:
		_pass("infantry strength payment debits infantry_equipment")

	# Encircled units get 0 from every refill path.
	var cut: Object = _make_unit("stall1_r3_cut", "GER")
	cut.set_meta("stall_fix_supply_test", pocket)
	cut.set("strength", 0.50)
	var paths: Array = []
	var bad: Array = []
	var c0: int = _unit_sum("stall1_r3_cut")
	var s0: float = float(cut.get("strength"))
	paths.append("request_equipment_for_unit")
	if int(_pm().request_equipment_for_unit("stall1_r3_cut", "infantry_equipment", 3)) != 0:
		bad.append("request_equipment_for_unit")
	paths.append("auto_reinforce_unit_from_stockpile")
	var ar: Dictionary = _pm().auto_reinforce_unit_from_stockpile("stall1_r3_cut", {"infantry_equipment": 10})
	if not ar.is_empty():
		bad.append("auto_reinforce_unit_from_stockpile")
	paths.append("reinforce_all_units")
	_pm().reinforce_all_units({"stall1_r3_cut": {"infantry_equipment": 10}})
	paths.append("reinforce_unit_toe_from_stockpile")
	_pm().reinforce_unit_toe_from_stockpile("stall1_r3_cut")
	paths.append("daily_formation_reinforce_from_stockpile")
	_pm().daily_formation_reinforce_from_stockpile()
	paths.append("create_equipment_flow(rail)")
	var fl: Dictionary = _pm().create_equipment_flow("GER", "infantry_equipment", 2, 0, 0, "stall1_r3_cut", "rail", {})
	if bool(fl.get("ok", false)):
		bad.append("create_equipment_flow(rail)")
	paths.append("daily_reinforcement_tick")
	if _pm().has_method("daily_reinforcement_tick"):
		_pm().daily_reinforcement_tick({"stall1_r3_cut": {"infantry_equipment": 10, "_country_tag": "GER"}})
	paths.append("advance_equipment_flows")
	_pm().advance_equipment_flows(30.0)
	paths.append("stall_fix_pay_strength")
	if bool(_pm().stall_fix_pay_strength("stall1_r3_cut")):
		bad.append("stall_fix_pay_strength")
	paths.append("stall_fix_in_combat_tick")
	cut.set("is_in_combat", true)
	_pm().call("stall_fix_in_combat_tick", cut)
	cut.set("is_in_combat", false)
	paths.append("stall_fix_cutoff_tick")
	_pm().call("stall_fix_cutoff_tick", cut)
	paths.append("ensure_demo_combat_stock")
	_pm().ensure_demo_combat_stock("stall1_r3_cut", "GER")
	var c1: int = _unit_sum("stall1_r3_cut")
	if c1 > c0 or not bad.is_empty():
		_fail("encircled unit gained equipment %d -> %d; leaking paths=%s" % [c0, c1, str(bad)])
	elif float(cut.get("strength")) > s0 + 0.0001:
		_fail("encircled unit gained strength %.3f -> %.3f" % [s0, float(cut.get("strength"))])
	else:
		_pass("encircled unit gets 0 from every refill path (%s)" % ", ".join(paths))

	# (2) soft_stock_credit and demo stock inactive with the switch on.
	var soft_tag := "ZZR3"
	var sb: int = _pm().get_country_equipment_amount(soft_tag, "infantry_equipment")
	var srep: Dictionary = _pm().advance_days_for_country(soft_tag, 1.0)
	var sa: int = _pm().get_country_equipment_amount(soft_tag, "infantry_equipment")
	if sa != sb or int(srep.get("soft_stock_credit", 0)) != 0:
		_fail("switch on soft_stock_credit fired for %s: %d -> %d %s" % [soft_tag, sb, sa, str(srep.get("reason", ""))])
	else:
		_pass("switch on soft_stock_credit is inactive")
	var demo_on: Dictionary = _pm().ensure_demo_combat_stock("stall1_r3_demo_on", "GER")
	if not demo_on.is_empty():
		_fail("switch on ensure_demo_combat_stock seeded %s" % str(demo_on))
	else:
		_pass("switch on ensure_demo_combat_stock is inactive")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var sb2: int = _pm().get_country_equipment_amount(soft_tag, "infantry_equipment")
	_pm().advance_days_for_country(soft_tag, 1.0)
	var sa2: int = _pm().get_country_equipment_amount(soft_tag, "infantry_equipment")
	if sa2 != sb2 + 1:
		_fail("switch off soft_stock_credit changed: %d -> %d" % [sb2, sa2])
	else:
		_pass("switch off soft_stock_credit still credits +1")
	var off_seed: Dictionary = _pm().ensure_demo_combat_stock("stall1_r3_off_seed", "FRA")
	if off_seed.is_empty():
		_fail("switch off ensure_demo did not seed")
	else:
		_pass("switch off still seeds demo combat stock")
	OS.set_environment("EOA_AI_STALL_TEST", "")
