extends SceneTree

## AI-STALL-1: plan_day carries min_ratio only when EOA_AI_STALL_FIX=1.
## Switch off keeps the hardcoded 1.5 gate. The 1.0 floor stays.
## On base (no switch) the source checks and the switch-on pick both fail.

const SRC_AI := "res://scripts/combat/LandBattleAi.gd"
const SRC_BM := "res://scripts/combat/BattleManager.gd"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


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
	if not bm_src.contains("stall_fix_enabled") or not bm_src.contains("STALL_FIX_MAX_HOPS"):
		_fail("BattleManager missing bounded multi-hop stall fix")
	else:
		_pass("multi-hop hook present")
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
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var off_again: Dictionary = LandBattleAi.plan_day([_opp(110.0, 1.0)], "USA", 3, [], {}, 1)
	if int(off_again.get("started_n", -1)) != 0:
		_fail("clearing the switch still accepted 1.10")
	else:
		_pass("clearing the switch restores the 1.5 gate")
	_finish()
