extends SceneTree

## AI-OFFENSE-1. EOA_AI_OFFENSE_CASE=off|on|all (default all).
## Off uses today's APIs and must pass on the untouched base.
## On shows the missing attack behavior. New APIs are guarded so a
## base tree fails with a message instead of a parse error.

const SRC_BM := "res://scripts/combat/BattleManager.gd"
const SRC_AI := "res://scripts/combat/LandBattleAi.gd"
const SRC_MAP := "res://scripts/map/MapManager.gd"
const SRC_TM := "res://scripts/autoload/TimeManager.gd"

var _failures: int = 0
var _case: String = "all"


func _init() -> void:
	_case = OS.get_environment("EOA_AI_OFFENSE_CASE").strip_edges().to_lower()
	if _case.is_empty():
		_case = "all"
	if _case == "on":
		OS.set_environment("EOA_AI_OFFENSE", "1")
	else:
		OS.set_environment("EOA_AI_OFFENSE", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_LIVE_F5_EQUIV", "1")
	OS.set_environment("EOA_AI_REJECT_LOG", "")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessAiOffense1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessAiOffense1Test: ", msg)


func _run() -> void:
	var bm := get_root().get_node_or_null("BattleManager")
	var tm := get_root().get_node_or_null("TimeManager")
	var lm := get_root().get_node_or_null("LeaderManager")
	var mm := get_root().get_node_or_null("MapManager")
	var sm := get_root().get_node_or_null("SupplyManager")
	if bm == null or tm == null or lm == null or mm == null:
		_fail("autoloads missing")
		_finish()
		return
	if _case == "off" or _case == "all":
		OS.set_environment("EOA_AI_OFFENSE", "")
		_test_off(bm, tm, lm)
	if _case == "on" or _case == "all":
		OS.set_environment("EOA_AI_OFFENSE", "1")
		_test_on(bm, tm, lm, mm, sm)
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessAiOffense1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessAiOffense1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _ai() -> GDScript:
	return load(SRC_AI) as GDScript


func _src(path: String) -> String:
	return FileAccess.get_file_as_string(path)


func _require_method(scr: GDScript, method_name: String) -> bool:
	if scr != null and scr.has_method(method_name):
		return true
	_fail("missing %s" % method_name)
	return false


func _require_bm(bm: Node, method_name: String) -> bool:
	if bm != null and bm.has_method(method_name):
		return true
	_fail("missing BattleManager.%s" % method_name)
	return false


func _empty_supplied_row() -> Dictionary:
	return {
		"tag": "FRA",
		"from_id": 20,
		"to_id": 21,
		"defender_tag": "GER",
		"formation_id": "fra_empty",
		"has_formation": true,
		"defender_power": 80.0,
		"attacker_power": 100.0,
		"empty_hex": true,
		"supplied_capture": true,
	}


func _even_ratio_row() -> Dictionary:
	return {
		"tag": "GER",
		"from_id": 10,
		"to_id": 11,
		"defender_tag": "FRA",
		"formation_id": "ger_even",
		"has_formation": true,
		"defender_power": 100.0,
		"attacker_power": 110.0,
		"empty_hex": false,
		"min_ratio": 1.0,
	}


func _picks_of(plan: Variant) -> Array:
	if plan is Dictionary:
		var raw: Variant = (plan as Dictionary).get("picks", [])
		if raw is Array:
			return raw
	return []


func _test_off(bm: Node, tm: Node, lm: Node) -> void:
	OS.set_environment("EOA_AI_OFFENSE", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var ai := _ai()
	if ai == null or not ai.has_method("score_opportunity") or not ai.has_method("plan_day"):
		_fail("LandBattleAi planner missing")
		return
	var empty_score: float = float(ai.call("score_opportunity", _empty_supplied_row(), "USA"))
	if absf(empty_score - 6.0) > 0.05:
		_fail("switch off empty capture score %.3f want 6.0 (penalty kept)" % empty_score)
	else:
		_pass("switch off keeps the empty-hex score penalty")
	var even: Variant = ai.call("plan_day", [_even_ratio_row()], "USA", 0, [], {}, 1)
	if not _picks_of(even).is_empty():
		_fail("switch off accepted a 1.10 attack")
	else:
		_pass("switch off keeps the 1.5 attack gate")
	if ai.has_method("stall_fix_enabled") and bool(ai.call("stall_fix_enabled")):
		_fail("EOA_AI_STALL_FIX is on during the offense-off case")
	else:
		_pass("EOA_AI_STALL_FIX stays off")
	if ai.has_method("offense_enabled"):
		OS.set_environment("EOA_AI_OFFENSE", "")
		if bool(ai.call("offense_enabled")):
			_fail("unset EOA_AI_OFFENSE enabled offense")
		OS.set_environment("EOA_AI_OFFENSE", "0")
		if bool(ai.call("offense_enabled")):
			_fail("EOA_AI_OFFENSE=0 enabled offense")
		OS.set_environment("EOA_AI_OFFENSE", "2")
		if bool(ai.call("offense_enabled")):
			_fail("EOA_AI_OFFENSE=2 enabled offense")
		OS.set_environment("EOA_AI_OFFENSE", "off")
		if bool(ai.call("offense_enabled")):
			_fail("EOA_AI_OFFENSE=off enabled offense")
		OS.set_environment("EOA_AI_OFFENSE", "")
		_pass("only EOA_AI_OFFENSE=1 enables offense")
	var saved: Dictionary = bm.call("get_save_data")
	if saved.has("ai_offense"):
		_fail("switch off save contains ai_offense")
	else:
		_pass("switch off save has no ai_offense key")
	if tm != null:
		tm.set("total_days_elapsed", 15)
	if "_ai_stall" in bm:
		bm._ai_stall = {"GER": {"last_progress_day": 0, "commit_to_id": -1, "commit_from_id": -1}}
	var ratio15: float = float(bm.call("_ai_min_attack_ratio", "GER"))
	if absf(ratio15 - 1.5) > 0.001:
		_fail("15-day nation stall ratio %.3f want 1.5" % ratio15)
	else:
		_pass("nation stall threshold stays 90 days when offense is off")
	_test_flags(bm, lm, false)
	bm.call("apply_save_data", {"version": 1, "open_battles": [], "ai_stall": {}})
	var saved_old: Dictionary = bm.call("get_save_data")
	if saved_old.has("ai_offense"):
		_fail("old save gained an ai_offense key")
	else:
		_pass("old save loads with no ai_offense key")


func _test_flags(bm: Node, lm: Node, expect_keep: bool) -> void:
	if lm != null and "formations" in lm and lm.formations is Dictionary:
		(lm.formations as Dictionary).clear()
	var boot := load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if boot == null or not boot.has_method("make_division"):
		_fail("make_division missing")
		return
	boot.call("make_division", "off_A", "GER", 101)
	boot.call("make_division", "off_B", "GER", 101)
	boot.call("make_division", "off_D", "FRA", 102)
	boot.call("make_division", "off_E", "FRA", 103)
	for fid in ["off_A", "off_B", "off_D", "off_E"]:
		var form: Variant = lm.get_formation(fid) if lm.has_method("get_formation") else null
		if form != null and "is_in_combat" in form:
			form.is_in_combat = true
	var b1 := {
		"id": "lb_hold_a",
		"att_fid": "off_A",
		"def_fid": "off_D",
		"att_fids": ["off_A", "off_B"],
		"def_fids": ["off_D"],
		"att_org": 0.4,
		"def_org": 0.4,
		"to_id": 102,
		"from_id": 101,
	}
	var b2 := {
		"id": "lb_hold_b",
		"att_fid": "off_B",
		"def_fid": "off_E",
		"att_fids": ["off_B"],
		"def_fids": ["off_E"],
		"att_org": 0.9,
		"def_org": 0.9,
		"to_id": 104,
		"from_id": 103,
	}
	bm._open_land_battles = [b1, b2]
	bm.call("_finish_land_battle_hold", b1)
	var kept: Variant = lm.get_formation("off_B") if lm.has_method("get_formation") else null
	var cleared: Variant = lm.get_formation("off_A") if lm.has_method("get_formation") else null
	if kept == null or cleared == null:
		_fail("combat flag formations missing")
		return
	var b_fighting := bool(kept.is_in_combat)
	var a_fighting := bool(cleared.is_in_combat)
	if expect_keep:
		if not b_fighting:
			_fail("stacked battle cleared a unit that is still in another open battle")
		elif a_fighting:
			_fail("stacked battle left the finished attacker in combat")
		else:
			_pass("combat flags clear without dropping a unit in another open battle")
	else:
		if b_fighting:
			_fail("switch off left a finished battle's stacked unit in combat")
		else:
			_pass("switch off still clears combat flags for the finished battle")


func _test_on(bm: Node, tm: Node, lm: Node, mm: Node, sm: Node) -> void:
	OS.set_environment("EOA_AI_OFFENSE", "1")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var ai := _ai()
	var ai_src := _src(SRC_AI)
	var bm_src := _src(SRC_BM)
	var map_src := _src(SRC_MAP)
	var tm_src := _src(SRC_TM)
	if "static func offense_enabled" not in ai_src:
		_fail("missing offense_enabled")
	elif not bool(ai.call("offense_enabled")):
		_fail("EOA_AI_OFFENSE=1 did not enable offense")
	else:
		_pass("EOA_AI_OFFENSE=1 enables offense without EOA_AI_STALL_FIX")
	_test_diag(ai, ai_src)
	_test_score_and_ratio(ai, bm, tm)
	_test_pure_helpers(ai, ai_src)
	_test_flags(bm, lm, true)
	if "offense_daily_scan_tags" not in bm_src:
		_fail("CHI is not included in the daily land scan")
	else:
		_pass("daily scan wires CHI through offense_daily_scan_tags")
	if "collect_offense_border_by_foe" not in map_src:
		_fail("missing live-front collector collect_offense_border_by_foe")
	else:
		_pass("live-front collector is separate from the seed-append scan")
	if "clear_ai_offense_for_new_campaign" not in tm_src:
		_fail("new campaign does not clear offense groups")
	else:
		_pass("new campaign clears offense state from the scenario clock")
	if "func apply_ai_offense_command" not in bm_src:
		_fail("missing apply_ai_offense_command")
	else:
		_pass("offense actions go through apply_ai_offense_command")
	_test_save_and_fronts(bm, tm)
	_test_board(bm, tm, lm, mm, sm)


func _test_diag(ai: GDScript, ai_src: String) -> void:
	if "static func ai_candidate_diag_line" not in ai_src:
		_fail("missing ai_candidate_diag_line")
		return
	var line := str(ai.call("ai_candidate_diag_line", {
		"day": 4,
		"tag": "GER",
		"to": 710739,
		"from_orig": 710173,
		"from_actual": 710185,
		"fids": ["g1", "g2"],
		"att_p": 120.0,
		"def_p": 80.0,
		"need": 1.5,
		"stall": 12,
		"reason": "ratio",
		"score": 6.5,
	}))
	var ok := (
		"att_p=" in line
		and "def_p=" in line
		and "reason=ratio" in line
		and "from_orig=710173" in line
		and "from_actual=710185" in line
		and "need=" in line
		and "stall=12" in line
		and "g1" in line
	)
	if ok:
		_pass("candidate diagnostic lists powers, sources, and the reject reason")
	else:
		_fail("diagnostic line missing fields: %s" % line)


func _test_score_and_ratio(ai: GDScript, bm: Node, tm: Node) -> void:
	var empty_score: float = float(ai.call("score_opportunity", _empty_supplied_row(), "USA"))
	if empty_score < 7.0:
		_fail("supplied empty capture score %.3f still below 7" % empty_score)
	else:
		_pass("supplied empty capture is not discarded by the score penalty")
	var bare := _empty_supplied_row()
	bare.erase("supplied_capture")
	var bare_score: float = float(ai.call("score_opportunity", bare, "USA"))
	if bare_score >= 7.0:
		_fail("unsupplied empty capture score %.3f was not penalized" % bare_score)
	else:
		_pass("unsupplied empty capture keeps the score penalty")
	var even: Variant = ai.call("plan_day", [_even_ratio_row()], "USA", 0, [], {}, 1)
	if _picks_of(even).is_empty():
		_fail("ratio 1.10 was not accepted at the even threshold")
	else:
		_pass("per-front even ratio accepts 1.10")
	var under := _even_ratio_row()
	under["attacker_power"] = 90.0
	under["min_ratio"] = 0.5
	var under_plan: Variant = ai.call("plan_day", [under], "USA", 0, [], {}, 1)
	if not _picks_of(under_plan).is_empty():
		_fail("attack below 1.0 was accepted")
	else:
		_pass("attack ratio never drops below 1.0")
	var defended := {
		"tag": "FRA",
		"from_id": 30,
		"to_id": 31,
		"defender_tag": "GER",
		"formation_id": "fra_def",
		"has_formation": true,
		"defender_power": 100.0,
		"attacker_power": 200.0,
		"empty_hex": false,
		"min_ratio": 1.5,
	}
	var empty := _empty_supplied_row()
	empty["to_id"] = 32
	var both: Variant = ai.call("plan_day", [empty, defended], "USA", 0, [], {}, 1)
	var both_picks := _picks_of(both)
	if both_picks.is_empty():
		_fail("favorable defended attack was discarded")
	elif int((both_picks[0] as Dictionary).get("to_id", -1)) != 31:
		_fail("empty capture outranked a favorable defended attack")
	else:
		_pass("favorable defended attacks stay ahead of empty captures")
	if "static func offense_ratio_for_stall_days" not in _src(SRC_AI):
		_fail("missing offense_ratio_for_stall_days")
		return
	var days := [0, 9, 10, 19, 20, 40]
	var want: Array[float] = [1.5, 1.5, 1.2, 1.2, 1.0, 1.0]
	var ratio_ok := true
	for i in days.size():
		var got: float = float(ai.call("offense_ratio_for_stall_days", days[i]))
		if absf(got - want[i]) > 0.001 or got < 1.0:
			_fail("stall day %d ratio %.3f want %.3f" % [days[i], got, want[i]])
			ratio_ok = false
	if ratio_ok:
		_pass("ratio boundaries are 1.5, 1.2, and 1.0 at days 9/10/19/20")
	if not _require_bm(bm, "offense_seed_front") or not _require_bm(bm, "offense_front_stall_days"):
		return
	if not _require_bm(bm, "offense_note_control") or not _require_bm(bm, "offense_front_ratio"):
		return
	if tm != null:
		tm.set("total_days_elapsed", 20)
	if bm.has_method("clear_ai_offense_for_new_campaign"):
		bm.call("clear_ai_offense_for_new_campaign")
	bm.call("offense_seed_front", "GER", "FRA", 0)
	bm.call("offense_seed_front", "GER", "POL", 0)
	if int(bm.call("offense_front_stall_days", "GER", "FRA")) != 20:
		_fail("seeded front stall want 20 got %s" % str(bm.call("offense_front_stall_days", "GER", "FRA")))
		return
	var before_pol: int = int(bm.call("offense_front_stall_days", "GER", "POL"))
	bm.call("note_front_progress_tags", ["GER", "FRA"])
	if int(bm.call("offense_front_stall_days", "GER", "FRA")) != 20:
		_fail("opening a battle reset the offense front timer")
	else:
		_pass("opening a battle does not reset the per-front timer")
	bm.call("offense_note_control", "GER", "FRA")
	if int(bm.call("offense_front_stall_days", "GER", "FRA")) != 0:
		_fail("control change did not reset the GER|FRA front")
	elif int(bm.call("offense_front_stall_days", "GER", "POL")) != before_pol:
		_fail("control change reset a front that did not change hands")
	else:
		_pass("control change resets only the front that changed hands")
	if absf(float(bm.call("offense_front_ratio", "GER", "POL")) - 1.0) > 0.001:
		_fail("20-day front ratio is not 1.0")
	else:
		_pass("offense_front_ratio follows the per-front clock")


func _test_pure_helpers(ai: GDScript, ai_src: String) -> void:
	if "static func offense_rotate_rows" not in ai_src or "static func offense_merge_seeds" not in ai_src:
		_fail("missing live-front rotate or seed merge")
		return
	var fra_rows: Array = []
	for i in 6:
		fra_rows.append({"province_id": 100 + i, "defender_tag": "FRA", "has_division": false})
	var pol_rows: Array = [{"province_id": 50, "defender_tag": "POL", "has_division": true}]
	var by_foe := {"FRA": fra_rows, "POL": pol_rows}
	var rotated: Array = ai.call("offense_rotate_rows", by_foe, 4)
	var saw_pol := false
	for row_v in rotated:
		if row_v is Dictionary and int((row_v as Dictionary).get("province_id", -1)) == 50:
			saw_pol = true
	if rotated.size() != 4 or not saw_pol:
		_fail("live rotate cap 4 dropped the other front: %s" % str(rotated))
	else:
		_pass("one front cannot fill the live scan while another target exists")
	var again: Array = ai.call("offense_rotate_rows", by_foe, 4)
	if str(again) != str(rotated):
		_fail("live rotate is not deterministic")
	else:
		_pass("live rotate is deterministic")
	var seeds: Array = [{"province_id": 710739, "defender_tag": "FRA", "seed": true}]
	var merged: Array = ai.call("offense_merge_seeds", rotated, seeds)
	var used_seed := false
	for row_v2 in merged:
		if row_v2 is Dictionary and bool((row_v2 as Dictionary).get("seed", false)):
			used_seed = true
	if used_seed or merged.size() != rotated.size():
		_fail("stale seed edges were used while a live front exists")
	else:
		_pass("stale seed edges are dropped while a live front exists")
	var only_seeds: Array = ai.call("offense_merge_seeds", [], seeds)
	if only_seeds.size() != 1:
		_fail("empty live scan did not fall back to seeds")
	else:
		_pass("seeds are used only when the live scan is empty")
	if "static func offense_should_add_unit" not in ai_src or "static func offense_may_pull_unit" not in ai_src:
		_fail("missing attack-group gather rules")
		return
	if not bool(ai.call("offense_should_add_unit", 2, 1.0, 1.5, 1.4)):
		_fail("group stopped before 3 divisions while still short of the ratio")
	if bool(ai.call("offense_should_add_unit", 2, 1.5, 1.5, 2.0)):
		_fail("group kept adding after the required ratio")
	if not bool(ai.call("offense_should_add_unit", 3, 1.2, 1.5, 1.6)):
		_fail("group refused the one extra division that crosses 1.5")
	if bool(ai.call("offense_should_add_unit", 3, 1.2, 1.5, 1.4)):
		_fail("group added a fourth division that still cannot cross 1.5")
	if bool(ai.call("offense_should_add_unit", 4, 1.0, 1.5, 1.6)):
		_fail("group grew past 4 divisions")
	_pass("attack group stops at 3, or one extra division that crosses 1.5")
	if bool(ai.call("offense_may_pull_unit", {"n_at_station": 1, "threatened": true})):
		_fail("group took the last defender of a threatened province")
	elif bool(ai.call("offense_may_pull_unit", {"n_at_station": 1, "capital": true})):
		_fail("group took the last defender of a capital")
	elif bool(ai.call("offense_may_pull_unit", {"n_at_station": 1, "siege": true})):
		_fail("group took the last defender of an active siege")
	elif bool(ai.call("offense_may_pull_unit", {"n_at_station": 3, "reserved_elsewhere": true})):
		_fail("group pulled a unit out of another reserved group")
	elif not bool(ai.call("offense_may_pull_unit", {"n_at_station": 2, "threatened": true})):
		_fail("group refused a spare while another division holds the province")
	else:
		_pass("last defenders, capitals, sieges, and other groups stay in place")
	if "static func offense_daily_scan_tags" not in ai_src:
		_fail("missing offense_daily_scan_tags")
		return
	var majors: Array = ["GER", "FRA", "SOV", "JAP", "ITA", "ENG", "POL", "USA"]
	var with_chi: Array = ai.call("offense_daily_scan_tags", majors, 2, "USA", true)
	if with_chi.size() != 3 or str(with_chi[0]) != "GER" or str(with_chi[1]) != "FRA" or str(with_chi[2]) != "CHI":
		_fail("CHI scan changed the original two-tag slice: %s" % str(with_chi))
	else:
		_pass("CHI is appended after the original daily slice")
	var human_chi: Array = ai.call("offense_daily_scan_tags", majors, 2, "CHI", true)
	if human_chi.has("CHI"):
		_fail("human CHI was added to the AI scan")
	else:
		_pass("human CHI is not given AI orders")
	var peace_chi: Array = ai.call("offense_daily_scan_tags", majors, 2, "USA", false)
	if peace_chi.has("CHI"):
		_fail("CHI was scanned with no enemies while the war loop is on")
	else:
		_pass("CHI is skipped when the war loop shows no enemies")


func _test_save_and_fronts(bm: Node, tm: Node) -> void:
	if not bm.has_method("offense_seed_front") or not bm.has_method("get_save_data"):
		return
	if not bm.has_method("clear_ai_offense_for_new_campaign") or not bm.has_method("offense_state"):
		_fail("missing offense save/campaign reset")
		return
	if tm != null:
		tm.set("total_days_elapsed", 8)
	bm.call("clear_ai_offense_for_new_campaign")
	bm.call("offense_seed_front", "GER", "FRA", 0)
	if bm.has_method("offense_seed_group"):
		bm.call("offense_seed_group", "GER", "FRA", 710173, 710739, ["g_a", "g_b"], 8)
	var blob: Dictionary = bm.call("get_save_data")
	if not blob.has("ai_offense"):
		_fail("switch-on save omitted ai_offense")
		return
	bm.call("clear_ai_offense_for_new_campaign")
	if not (bm.call("offense_state") as Dictionary).is_empty():
		_fail("clear_ai_offense_for_new_campaign left groups or timers")
	bm.call("apply_save_data", blob)
	var restored: Dictionary = bm.call("offense_state")
	var fronts: Dictionary = restored.get("fronts", {}) if restored.get("fronts") is Dictionary else {}
	if not fronts.has("GER|FRA"):
		_fail("save/load dropped the GER|FRA stall timer")
	else:
		_pass("per-front timer survives save/load")
	if bm.has_method("offense_seed_group"):
		var groups: Dictionary = restored.get("groups", {}) if restored.get("groups") is Dictionary else {}
		if not groups.has("GER|FRA"):
			_fail("save/load dropped the attack group")
		else:
			_pass("attack group survives save/load")
	bm.call("apply_save_data", {"version": 1, "open_battles": [], "ai_stall": {}})
	var after_old: Dictionary = bm.call("offense_state")
	if not after_old.is_empty():
		_fail("old save without ai_offense kept previous groups")
	else:
		_pass("old save loads cleanly and clears offense state")
	bm.call("offense_seed_front", "ITA", "FRA", 1)
	bm.call("clear_ai_offense_for_new_campaign")
	bm.call("clear_ai_offense_for_new_campaign")
	if not (bm.call("offense_state") as Dictionary).is_empty():
		_fail("a second new campaign still had offense timers")
	else:
		_pass("two new campaigns in one session leave no groups or timers")
	_test_cover_and_follow(bm)
	OS.set_environment("EOA_AI_OFFENSE", "")
	bm.call("offense_seed_front", "GER", "FRA", 0)
	var off_blob: Dictionary = bm.call("get_save_data")
	OS.set_environment("EOA_AI_OFFENSE", "1")
	if off_blob.has("ai_offense"):
		_fail("switch off wrote ai_offense after a seed call")
	else:
		_pass("switch off writes no offense save key")


func _test_board(bm: Node, tm: Node, lm: Node, mm: Node, sm: Node) -> void:
	OS.set_environment("EOA_AI_OFFENSE", "1")
	if not bm.has_method("offense_bind_source") or not bm.has_method("apply_ai_offense_command"):
		_fail("missing offense_bind_source or apply_ai_offense_command")
		return
	var boot := load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	var war := load("res://scripts/core/WarStateDomain.gd") as GDScript
	if boot == null or war == null or sm == null:
		_fail("board boot scripts missing")
		return
	if lm != null and "formations" in lm and lm.formations is Dictionary:
		(lm.formations as Dictionary).clear()
	bm.set("include_player_in_ai_land_battles", false)
	bm._open_land_battles = []
	if "_empty_hex_siege" in bm:
		bm._empty_hex_siege = {}
	if bm.has_method("reset_ai_war1_for_test"):
		bm.call("reset_ai_war1_for_test")
	if not bool(boot.call("boot", mm, sm, "USA")):
		_fail("world board boot failed")
		return
	if war.has_method("reset_for_test"):
		war.call("reset_for_test")
	if war.has_method("clear_rule_overrides"):
		war.call("clear_rule_overrides")
	var sp := get_root().get_node_or_null("SessionPlayers")
	if sp != null and sp.has_method("setup_solo_play"):
		sp.call("setup_solo_play", "USA")
	var declared: Dictionary = war.call("declare_war", "GER", "FRA", "offense-test")
	if not bool(declared.get("ok", false)):
		_fail("GER-FRA declare failed")
		return
	var border := _first_border(mm, "GER", "FRA")
	if border.size() < 2:
		_fail("no GER-FRA land border")
		return
	var ger_pid := int(border[0])
	var fra_pid := int(border[1])
	var listed := _other_adjacent_own(mm, fra_pid, "GER", ger_pid)
	if listed <= 0:
		_fail("no second GER province adjacent to the FRA target")
		return
	boot.call("make_division", "src_real", "GER", ger_pid)
	boot.call("make_division", "src_hold", "FRA", fra_pid)
	var preview: Dictionary = bm.call("can_assault_province", "GER", fra_pid, listed)
	if not bool(preview.get("ok", false)):
		_fail("fallback assault preview failed: %s" % str(preview.get("reason", "")))
		return
	var actual := int(preview.get("from_province_id", -1))
	var bound := int(bm.call("offense_bind_source", preview, listed))
	if actual == listed or bound != actual:
		_fail("fallback source stayed on the listed province listed=%d actual=%d bound=%d" % [listed, actual, bound])
	else:
		_pass("fallback source power and marches use the actual source province")
	var listed_pow: Dictionary = bm.call("_ai_front_powers", "GER", listed, "FRA", fra_pid)
	var actual_pow: Dictionary = bm.call("_ai_front_powers", "GER", actual, "FRA", fra_pid)
	if float(actual_pow.get("attacker_power", 0.0)) <= float(listed_pow.get("attacker_power", 0.0)):
		_fail("actual source is not stronger than the empty listed province")
	else:
		_pass("actual source power is the occupied province")
	var human_cmd := {
		"who": "USA",
		"action": "march",
		"targets": {"formation_id": "src_real", "dest_id": ger_pid, "tag": "USA"},
		"day": 1,
	}
	var human_res: Dictionary = bm.call("apply_ai_offense_command", human_cmd)
	if bool(human_res.get("ok", false)) or str(human_res.get("reason", "")) != "human":
		_fail("human nation was not rejected: %s" % str(human_res))
	else:
		_pass("human-controlled nations are not ordered")
	if sp != null and sp.has_method("setup_solo_play"):
		sp.call("setup_solo_play", "CHI")
	var chi_human: Dictionary = bm.call("apply_ai_offense_command", {
		"who": "CHI",
		"action": "attack",
		"targets": {"tag": "CHI", "to_id": fra_pid, "from_id": ger_pid, "formation_id": "src_real"},
		"day": 1,
	})
	if str(chi_human.get("reason", "")) != "human":
		_fail("human CHI was not rejected: %s" % str(chi_human))
	else:
		_pass("human CHI is not ordered")
	if sp != null and sp.has_method("setup_solo_play"):
		sp.call("setup_solo_play", "USA")
	var sea_pid := _find_sea(mm)
	if sea_pid <= 0:
		_fail("no sea province to reject")
	else:
		var before: Variant = lm.get_formation("src_real")
		var station_before := int(before.stationed_province_id) if before != null else -1
		var sea_res: Dictionary = bm.call("apply_ai_offense_command", {
			"who": "GER",
			"action": "march",
			"targets": {"tag": "GER", "formation_id": "src_real", "dest_id": sea_pid},
			"day": 1,
		})
		var after: Variant = lm.get_formation("src_real")
		var station_after := int(after.stationed_province_id) if after != null else -2
		if bool(sea_res.get("ok", false)) or station_after != station_before:
			_fail("land unit was ordered into water: %s" % str(sea_res))
		else:
			_pass("land units are not ordered into the water")
	_test_group_and_capture(bm, tm, lm, mm, boot, ger_pid, fra_pid, listed)


func _test_group_and_capture(bm: Node, tm: Node, lm: Node, mm: Node, boot: GDScript, ger_pid: int, fra_pid: int, listed: int) -> void:
	if not bm.has_method("offense_form_group_for_edge"):
		_fail("missing offense_form_group_for_edge")
		return
	var rear := _other_adjacent_own(mm, ger_pid, "GER", listed)
	if rear <= 0:
		rear = listed
	boot.call("make_division", "g_rear", "GER", rear)
	boot.call("make_division", "g_stack", "GER", ger_pid)
	var threatened := listed if listed != ger_pid else rear
	boot.call("make_division", "g_last", "GER", threatened)
	if tm != null:
		tm.set("total_days_elapsed", 8)
	if bm.has_method("clear_ai_offense_for_new_campaign"):
		bm.call("clear_ai_offense_for_new_campaign")
	if bm.has_method("offense_seed_front"):
		bm.call("offense_seed_front", "GER", "FRA", 0)
	var formed: Dictionary = bm.call("offense_form_group_for_edge", "GER", "FRA", ger_pid, fra_pid, 8)
	var group: Dictionary = formed.get("group", {}) if formed.get("group") is Dictionary else {}
	var fids: Array = group.get("fids", []) if group.get("fids") is Array else []
	if int(group.get("stage", -1)) != ger_pid or int(group.get("target", -1)) != fra_pid:
		_fail("attack group did not reserve the staging province: %s" % str(group))
	elif fids.has("g_last") and _count_at(lm, threatened, "GER") <= 1:
		_fail("attack group took the last defender at %d" % threatened)
	else:
		_pass("attack group reserves one stage and one target")
	if tm != null:
		tm.set("total_days_elapsed", 9)
	var again: Dictionary = bm.call("offense_form_group_for_edge", "GER", "FRA", ger_pid, fra_pid, 9)
	var group2: Dictionary = again.get("group", {}) if again.get("group") is Dictionary else {}
	if int(group2.get("stage", -2)) != ger_pid or int(group2.get("started_day", -1)) != int(group.get("started_day", -2)):
		_fail("attack group did not persist across days")
	else:
		_pass("attack group persists across days")
	var launched: Dictionary = bm.call("apply_ai_offense_command", {
		"who": "GER",
		"action": "attack",
		"targets": {
			"tag": "GER",
			"to_id": fra_pid,
			"from_id": ger_pid,
			"formation_id": "src_real",
		},
		"day": 9,
	})
	if not bool(launched.get("applied", false)):
		_fail("group attack did not apply at the command boundary: %s" % str(launched))
	else:
		var battle: Dictionary = bm.call("get_land_battle_at", fra_pid)
		var att_fids: Array = battle.get("att_fids", []) if battle.get("att_fids") is Array else []
		if att_fids.size() < 2:
			_fail("stacked group did not enter the battle together: %s" % str(att_fids))
		else:
			_pass("attack group launches together through the command path")
	_test_empty_capture(bm, lm, mm, boot)


func _test_empty_capture(bm: Node, lm: Node, mm: Node, boot: GDScript) -> void:
	var empty_edge := _empty_enemy_edge(mm, lm, "GER", "FRA")
	if empty_edge.size() < 2:
		_fail("no empty FRA province on the GER border")
		return
	var from_id := int(empty_edge[0])
	var to_id := int(empty_edge[1])
	boot.call("make_division", "cap_ok", "GER", from_id)
	var gate: Dictionary = bm.call("light_capture_allowed", "GER", from_id, to_id, "cap_ok")
	if not bool(gate.get("ok", false)):
		_fail("supplied border was not in supply: %s" % str(gate.get("reason", "")))
		return
	var opened: Dictionary = bm.call("apply_ai_offense_command", {
		"who": "GER",
		"action": "attack",
		"targets": {"tag": "GER", "to_id": to_id, "from_id": from_id, "formation_id": "cap_ok"},
		"day": int(bm.call("_game_day_index")),
	})
	var siege: Dictionary = opened.get("siege", {}) if opened.get("siege") is Dictionary else {}
	if not bool(opened.get("ok", false)):
		_fail("supplied empty capture did not start: %s" % str(opened))
	elif bool(siege.get("captured", false)) or bool(opened.get("captured", false)):
		_fail("empty province was captured on day 1")
	else:
		_pass("supplied division starts an empty-hex capture without taking it on day 1")
	var pocket := _make_pocket(mm, from_id, "GER")
	boot.call("make_division", "cap_dry", "GER", pocket)
	var dry: Dictionary = bm.call("light_capture_allowed", "GER", pocket, to_id, "cap_dry")
	if bool(dry.get("ok", false)):
		_fail("unsupplied division was allowed to capture")
	else:
		_pass("unsupplied division cannot capture")


func _count_at(lm: Node, pid: int, tag: String) -> int:
	var n := 0
	if lm == null or not ("formations" in lm) or not (lm.formations is Dictionary):
		return 0
	for fid_v in (lm.formations as Dictionary).keys():
		var form: Variant = (lm.formations as Dictionary)[fid_v]
		if form == null:
			continue
		if str(form.country_tag).strip_edges().to_upper() != tag:
			continue
		if int(form.stationed_province_id) == pid:
			n += 1
	return n


func _first_border(mm: Node, att: String, defender: String) -> Array:
	var owned: Array = mm.call("get_provinces_by_owner", att)
	owned.sort()
	for pid_v in owned:
		var pid := int(pid_v)
		for nid_v in mm.call("get_adjacent_provinces", pid, true):
			var nid := int(nid_v)
			var p: Object = mm.call("get_province", nid)
			if p == null or bool(p.get("is_sea")):
				continue
			if str(p.get("owner_tag")).strip_edges().to_upper() != defender:
				continue
			return [pid, nid]
	return []


func _other_adjacent_own(mm: Node, target: int, tag: String, skip: int) -> int:
	var owned: Array = mm.call("get_provinces_by_owner", tag)
	owned.sort()
	for pid_v in owned:
		var pid := int(pid_v)
		if pid == skip:
			continue
		for nid_v in mm.call("get_adjacent_provinces", pid, true):
			if int(nid_v) == target:
				var p: Object = mm.call("get_province", pid)
				if p != null and not bool(p.get("is_sea")):
					return pid
	return -1


func _find_sea(mm: Node) -> int:
	var provs: Dictionary = mm.call("get_all_provinces") if mm.has_method("get_all_provinces") else {}
	var ids: Array = provs.keys()
	ids.sort()
	for pid_v in ids:
		var p: Object = provs[pid_v]
		if p != null and bool(p.get("is_sea")):
			return int(p.get("id"))
	return -1


func _empty_enemy_edge(mm: Node, lm: Node, att: String, defender: String) -> Array:
	var owned: Array = mm.call("get_provinces_by_owner", att)
	owned.sort()
	for pid_v in owned:
		var pid := int(pid_v)
		if _count_at(lm, pid, att) > 0:
			continue
		var friends := 0
		var empty_enemy := -1
		for nid_v in mm.call("get_adjacent_provinces", pid, true):
			var nid := int(nid_v)
			var p: Object = mm.call("get_province", nid)
			if p == null or bool(p.get("is_sea")):
				continue
			var owner := str(p.get("owner_tag")).strip_edges().to_upper()
			if owner == att:
				friends += 1
			elif owner == defender and empty_enemy <= 0 and _count_at(lm, nid, defender) == 0:
				empty_enemy = nid
		if friends > 0 and empty_enemy > 0:
			return [pid, empty_enemy]
	return []


func _make_pocket(mm: Node, near: int, tag: String) -> int:
	for nid_v in mm.call("get_adjacent_provinces", near, true):
		var nid := int(nid_v)
		var p: Object = mm.call("get_province", nid)
		if p == null or bool(p.get("is_sea")):
			continue
		if str(p.get("owner_tag")).strip_edges().to_upper() != tag:
			continue
		p.set("owner_tag", "XXX")
		p.set("controller_tag", "XXX")
	return near


func _test_cover_and_follow(bm: Node) -> void:
	if not bm.has_method("offense_cover_skips") or not bm.has_method("offense_seed_cover_lock"):
		_fail("defensive cover does not protect a reserved group")
		return
	if bm.has_method("offense_seed_group"):
		bm.call("offense_seed_group", "GER", "POL", 400, 401, ["cover_me"], 8)
	if not bool(bm.call("offense_cover_skips", "cover_me", 50, 8)):
		_fail("cover would move a unit reserved for an attack group")
	else:
		_pass("defensive cover does not scatter a reserved attack group")
	bm.call("offense_seed_cover_lock", "mover", 10, 20, 8)
	if not bool(bm.call("offense_cover_skips", "mover", 10, 9)):
		_fail("cover reversed a move inside the lock window")
	elif bool(bm.call("offense_cover_skips", "mover", 10, 13)):
		_fail("cover lock did not expire")
	else:
		_pass("cover does not reverse a move within 4 days")
	if not bm.has_method("offense_note_follow_on") or not bm.has_method("offense_active_follow_ons"):
		_fail("missing follow-on reserve records")
		return
	bm.call("offense_note_follow_on", "GER", 20, 21, "cap_ok", "FRA", 1)
	var live: Array = bm.call("offense_active_follow_ons", 4)
	var dead: Array = bm.call("offense_active_follow_ons", 6)
	if live.is_empty():
		_fail("follow-on record expired too soon")
	elif not dead.is_empty():
		_fail("stale follow-on record was kept")
	else:
		_pass("stale follow-on records expire after a few days")
