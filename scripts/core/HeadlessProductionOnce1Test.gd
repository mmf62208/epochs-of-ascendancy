extends SceneTree

## One production-line advance per elapsed day.
## Player and AI lines, repeated same-day entry points, save/load, and the
## country path used when no global tick has run (seed harness).
## A fresh -s script does not resolve autoload names. Use the tree.
##
##   XDG_DATA_HOME=... XDG_CONFIG_HOME=... XDG_CACHE_HOME=... TMPDIR=... \
##     env -u DISPLAY -u WAYLAND_DISPLAY \
##     flock ~/eoa-tmp/ship_engine.lock \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessProductionOnce1Test.gd

const PLAYER := "ITA"
const AI := "GER"
const AI_DESIGN := "ger_armor_1936"
const PLAYER_DESIGN := "cv33_tankette"
const SOFT := "ZZSOFT"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessProductionOnce1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessProductionOnce1Test: ", msg)


func _pm() -> Node:
	return root.get_node("ProductionManager")


func _tm() -> Node:
	return root.get_node("TimeManager")


func _gd() -> Node:
	return root.get_node("GameData")


func _set_elapsed(day: int) -> void:
	_tm().set("total_days_elapsed", day)


func _elapsed() -> int:
	return int(_tm().get("total_days_elapsed"))


func _set_guard(day: int) -> void:
	_pm().set("_last_calendar_production_elapsed", day)


func _guard() -> int:
	return int(_pm().get("_last_calendar_production_elapsed"))


func _clear_country_days() -> void:
	_pm().set("_country_line_tick_day", {})


func _days(line_id: String) -> float:
	var line: Variant = _pm().call("get_line", line_id)
	if line == null or not line.has_method("get_current_state"):
		return -1.0
	var st: Variant = line.call("get_current_state")
	if st == null or not ("days_on_design" in st):
		return -1.0
	return float(st.days_on_design)


func _near(got: float, want: float) -> bool:
	return absf(got - want) < 0.001


func _stock(tag: String, design: String) -> int:
	var bag: Dictionary = _pm().call("get_country_equipment_stockpile", tag)
	return int(bag.get(design, 0))


func _run() -> void:
	OS.set_environment("EOA_AI_RESEARCH", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var leader := root.get_node_or_null("LeaderManager")
	if leader != null and leader.has_method("set_player_country_tag"):
		leader.call("set_player_country_tag", PLAYER)
	_all()
	var ok := _failures == 0
	print("HeadlessProductionOnce1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessProductionOnce1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _all() -> void:
	var gd := root.get_node_or_null("GameData")
	var fm := root.get_node_or_null("FactoryManager")
	if gd == null or fm == null or _pm() == null:
		_fail("autoloads missing")
		return
	if not ("design_data" in gd) or gd.design_data == null:
		_fail("GameData.design_data missing")
		return
	if gd.design_data.get_template(AI_DESIGN) == null or gd.design_data.get_template(PLAYER_DESIGN) == null:
		_fail("design template missing")
		return
	var ger_line := "once_ger_" + AI_DESIGN
	var ita_line := "once_ita_" + PLAYER_DESIGN
	var ger_fac := _make_factory(fm, AI, 887901)
	var ita_fac := _make_factory(fm, PLAYER, 887902)
	if ger_fac < 0 or ita_fac < 0:
		_fail("factory create failed")
		return
	if not bool(_pm().call("bootstrap_line_on_factory", ger_line, AI_DESIGN, ger_fac)):
		_fail("GER bootstrap failed")
		return
	if not bool(_pm().call("bootstrap_line_on_factory", ita_line, PLAYER_DESIGN, ita_fac)):
		_fail("ITA bootstrap failed")
		return
	var base_ger := _days(ger_line)
	var base_ita := _days(ita_line)
	if base_ger < 0.0 or base_ita < 0.0:
		_fail("days_on_design unreadable ger=%s ita=%s" % [base_ger, base_ita])
		return
	_pass("player %s and AI %s lines ready at %.0f/%.0f" % [PLAYER, AI, base_ita, base_ger])

	_set_elapsed(40)
	_set_guard(-1)
	_clear_country_days()
	_pm().call("tick_live_calendar_production")
	if not _near(_days(ger_line), base_ger + 1.0) or not _near(_days(ita_line), base_ita + 1.0):
		_fail("calendar tick ger=%.3f ita=%.3f want +1" % [_days(ger_line), _days(ita_line)])
	elif _guard() != 40:
		_fail("calendar tick guard=%d want 40" % _guard())
	else:
		_pass("calendar tick advances player and AI once")

	_pm().call("tick_live_calendar_production")
	_pm().call("_on_game_day_advanced", 1936, 2, 10)
	_tm().set("_live_f5_equiv_clock", true)
	_pm().call("_on_game_day_advanced", 1936, 2, 10)
	_tm().set("_live_f5_equiv_clock", false)
	if not _near(_days(ger_line), base_ger + 1.0) or not _near(_days(ita_line), base_ita + 1.0):
		_fail("repeat day signal moved lines ger=%.3f ita=%.3f" % [_days(ger_line), _days(ita_line)])
	else:
		_pass("repeat calendar, heavy, and light signals stay on the same day")

	var live_ai: Dictionary = _gd().call("apply_production_for_tag", AI)
	var live_player: Dictionary = _gd().call("apply_production_for_tag", PLAYER)
	var ai_adv: Dictionary = {}
	var player_adv: Dictionary = {}
	var raw_ai: Variant = live_ai.get("advance", {})
	var raw_player: Variant = live_player.get("advance", {})
	if raw_ai is Dictionary:
		ai_adv = raw_ai
	if raw_player is Dictionary:
		player_adv = raw_player
	if int(live_ai.get("lines_touched", -1)) != 0 or str(ai_adv.get("reason", "")) != "already_ticked_today":
		_fail("AI country path after calendar %s" % str(live_ai))
	elif int(live_player.get("lines_touched", -1)) != 0 or str(player_adv.get("reason", "")) != "already_ticked_today":
		_fail("player country path after calendar %s" % str(live_player))
	elif not _near(_days(ger_line), base_ger + 1.0) or not _near(_days(ita_line), base_ita + 1.0):
		_fail("country path double-ticked ger=%.3f ita=%.3f" % [_days(ger_line), _days(ita_line)])
	else:
		_pass("selected AI and player country path skip a day the calendar already ticked")

	_set_elapsed(41)
	_pm().call("tick_live_calendar_production")
	if not _near(_days(ger_line), base_ger + 2.0) or not _near(_days(ita_line), base_ita + 2.0) or _guard() != 41:
		_fail("next day ger=%.3f ita=%.3f guard=%d" % [_days(ger_line), _days(ita_line), _guard()])
	else:
		_pass("next elapsed day advances both lines again")

	var blob: Dictionary = _pm().call("get_save_data")
	if not blob.has("last_calendar_production_elapsed") or int(blob["last_calendar_production_elapsed"]) != 41:
		_fail("save missing guard %s" % str(blob.get("last_calendar_production_elapsed", "absent")))
	else:
		_pass("save stores last_calendar_production_elapsed")

	_set_elapsed(42)
	_pm().call("tick_live_calendar_production")
	if not _near(_days(ger_line), base_ger + 3.0):
		_fail("pre-load day moved to %.3f" % _days(ger_line))
		return
	_pm().call("apply_save_data", blob)
	_set_elapsed(41)
	if not _near(_days(ger_line), base_ger + 2.0) or _guard() != 41:
		_fail("load restored ger=%.3f guard=%d" % [_days(ger_line), _guard()])
	else:
		_pass("load restores line progress and the guard")
	_pm().call("tick_live_calendar_production")
	if not _near(_days(ger_line), base_ger + 2.0) or not _near(_days(ita_line), base_ita + 2.0):
		_fail("loaded day replayed ger=%.3f ita=%.3f" % [_days(ger_line), _days(ita_line)])
	else:
		_pass("reloaded day does not advance again")
	_set_elapsed(42)
	_pm().call("tick_live_calendar_production")
	if not _near(_days(ger_line), base_ger + 3.0) or not _near(_days(ita_line), base_ita + 3.0) or _guard() != 42:
		_fail("day after load ger=%.3f ita=%.3f guard=%d" % [_days(ger_line), _days(ita_line), _guard()])
	else:
		_pass("day after a reload advances once")

	var old: Dictionary = blob.duplicate(true)
	old.erase("last_calendar_production_elapsed")
	_set_elapsed(42)
	_pm().call("apply_save_data", old)
	if _guard() != 42 or not _near(_days(ger_line), base_ger + 2.0):
		_fail("old save guard=%d ger=%.3f" % [_guard(), _days(ger_line)])
	else:
		_pass("old save without the key treats the loaded day as already produced")
	_pm().call("tick_live_calendar_production")
	_set_elapsed(43)
	_pm().call("tick_live_calendar_production")
	if not _near(_days(ger_line), base_ger + 3.0) or _guard() != 43:
		_fail("old-save next day ger=%.3f guard=%d" % [_days(ger_line), _guard()])
	else:
		_pass("old save still advances the following day")

	_set_elapsed(70)
	_set_guard(-1)
	_clear_country_days()
	var before_multi := _days(ger_line)
	var before_ita := _days(ita_line)
	_pm().call("advance_days", 2.0)
	if not _near(_days(ger_line), before_multi + 2.0) or not _near(_days(ita_line), before_ita + 2.0) or _guard() != -1:
		_fail("advance_days(2) ger=%.3f ita=%.3f guard=%d" % [_days(ger_line), _days(ita_line), _guard()])
	else:
		_pass("advance_days(n) still applies n days and does not set the guard")
	_pm().call("tick_live_calendar_production")
	if not _near(_days(ger_line), before_multi + 3.0) or _guard() != 70:
		_fail("calendar after multi-day ger=%.3f guard=%d" % [_days(ger_line), _guard()])
	else:
		_pass("calendar tick still adds one day after an explicit multi-day advance")

	_set_elapsed(80)
	_set_guard(-1)
	_clear_country_days()
	var seed_ger := _days(ger_line)
	var seed_ita := _days(ita_line)
	var first: Dictionary = _pm().call("advance_days_for_country", AI, 1.0)
	var second: Dictionary = _pm().call("advance_days_for_country", AI, 1.0)
	var other: Dictionary = _pm().call("advance_days_for_country", PLAYER, 1.0)
	if int(first.get("lines_touched", 0)) < 1 or not _near(_days(ger_line), seed_ger + 1.0):
		_fail("unguarded country advance %s ger=%.3f" % [str(first), _days(ger_line)])
	elif int(second.get("lines_touched", -1)) != 0 or str(second.get("reason", "")) != "already_ticked_today":
		_fail("second same-tag country advance %s" % str(second))
	elif not _near(_days(ger_line), seed_ger + 1.0):
		_fail("second country call moved GER to %.3f" % _days(ger_line))
	elif int(other.get("lines_touched", 0)) < 1 or not _near(_days(ita_line), seed_ita + 1.0):
		_fail("other tag same day %s ita=%.3f" % [str(other), _days(ita_line)])
	elif _guard() != -1:
		_fail("country path set the global guard to %d" % _guard())
	else:
		_pass("without a global tick, each tag advances once and a repeat does not")

	_set_elapsed(90)
	_set_guard(90)
	var soft_before := _stock(SOFT, "infantry_equipment")
	var soft1: Dictionary = _pm().call("advance_days_for_country", SOFT, 1.0)
	var soft_mid := _stock(SOFT, "infantry_equipment")
	var soft2: Dictionary = _pm().call("advance_days_for_country", SOFT, 1.0)
	var soft_after := _stock(SOFT, "infantry_equipment")
	if soft_mid != soft_before + 1 or int(soft1.get("soft_stock_credit", 0)) != 1:
		_fail("soft credit after global tick %d -> %d %s" % [soft_before, soft_mid, str(soft1)])
	elif soft_after != soft_mid + 1 or int(soft2.get("soft_stock_credit", 0)) != 1:
		_fail("second no-line credit changed %d -> %d %s" % [soft_mid, soft_after, str(soft2)])
	else:
		_pass("no-line soft credit still applies after the global tick")


func _make_factory(fm: Node, tag: String, province_id: int) -> int:
	var factory_id := province_id * 100 + 1
	var factory: Resource = null
	if ClassDB.class_exists("Factory"):
		factory = ClassDB.instantiate("Factory") as Resource
	if factory == null:
		var fac_script: Script = load("res://scripts/map/Factory.gd") as Script
		if fac_script != null:
			factory = fac_script.new() as Resource
	if factory == null:
		return -1
	factory.set("factory_id", factory_id)
	factory.set("province_id", province_id)
	factory.set("owner_tag", tag)
	factory.set("factory_type", "standard")
	factory.set("max_production_lines", 2)
	factory.set("current_efficiency", 1.0)
	fm.call("register_factory", factory)
	return factory_id
