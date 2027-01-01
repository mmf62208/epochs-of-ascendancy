extends SceneTree

## Once per production line per game day, whatever the call order.
## Runs country-first then global, and global-first then country, from the same
## start, and asserts identical output for every production line. Also checks a
## country whose lines the global tick already moved is skipped, a repeat country
## call is skipped, and a line created after a country-first advance still gets
## its global advance that day.
##
##   XDG_DATA_HOME=... XDG_CONFIG_HOME=... XDG_CACHE_HOME=... TMPDIR=... \
##     env -u DISPLAY -u WAYLAND_DISPLAY \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessProductionOrder1Test.gd

const PLAYER := "ITA"
const AI := "GER"
const AI2 := "SOV"
const AI_DESIGN := "ger_armor_1936"
const PLAYER_DESIGN := "cv33_tankette"

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessProductionOrder1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessProductionOrder1Test: ", msg)


func _pm() -> Node:
	return root.get_node("ProductionManager")


func _set_elapsed(day: int) -> void:
	root.get_node("TimeManager").set("total_days_elapsed", day)


func _reset_guards() -> void:
	_pm().set("_last_calendar_production_elapsed", -1)
	_pm().set("_line_production_day", {})


func _snapshot() -> Dictionary:
	var out := {}
	var blob: Dictionary = _pm().call("get_save_data")
	var lines: Dictionary = blob.get("lines", {})
	for line_id in lines.keys():
		var ld: Dictionary = lines[line_id]
		var days := -1.0
		var line: Variant = _pm().call("get_line", str(line_id))
		if line != null and line.has_method("get_current_state"):
			var st: Variant = line.call("get_current_state")
			if st != null and "days_on_design" in st:
				days = float(st.days_on_design)
		out[str(line_id)] = {
			"progress": float(ld.get("progress", 0.0)),
			"production_progress": float(ld.get("production_progress", 0.0)),
			"completed_count": int(ld.get("completed_count", 0)),
			"days_on_design": days,
		}
	var stocks: Dictionary = blob.get("country_equipment_stockpiles", {})
	out["__country_stockpiles"] = stocks.duplicate(true)
	return out


func _diff(a: Dictionary, b: Dictionary) -> Array:
	var bad: Array = []
	var keys := {}
	for k in a.keys():
		keys[k] = true
	for k in b.keys():
		keys[k] = true
	for k in keys.keys():
		if not a.has(k) or not b.has(k):
			bad.append("%s missing on one side" % str(k))
		elif str(a[k]) != str(b[k]):
			bad.append("%s %s vs %s" % [str(k), str(a[k]), str(b[k])])
	return bad


func _days(line_id: String) -> float:
	var snap := _snapshot()
	if not snap.has(line_id):
		return -1.0
	return float((snap[line_id] as Dictionary).get("days_on_design", -1.0))


func _near(a: float, b: float) -> bool:
	return absf(a - b) < 0.001


func _run() -> void:
	OS.set_environment("EOA_AI_RESEARCH", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var leader := root.get_node_or_null("LeaderManager")
	if leader != null and leader.has_method("set_player_country_tag"):
		leader.call("set_player_country_tag", PLAYER)
	_all()
	var ok := _failures == 0
	print("HeadlessProductionOrder1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessProductionOrder1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _all() -> void:
	var gd := root.get_node_or_null("GameData")
	var fm := root.get_node_or_null("FactoryManager")
	if gd == null or fm == null or _pm() == null:
		_fail("autoloads missing")
		return
	var ger_line := "order_ger_" + AI_DESIGN
	var ai2_design := "sov_armor_1936"
	var sov_line := "order_sov_" + ai2_design
	var ita_line := "order_ita_" + PLAYER_DESIGN
	var ger_fac := _make_factory(fm, AI, 887911)
	var sov_fac := _make_factory(fm, AI2, 887912)
	var ita_fac := _make_factory(fm, PLAYER, 887913)
	if ger_fac < 0 or sov_fac < 0 or ita_fac < 0:
		_fail("factory create failed")
		return
	if not bool(_pm().call("bootstrap_line_on_factory", ger_line, AI_DESIGN, ger_fac)) \
			or not bool(_pm().call("bootstrap_line_on_factory", sov_line, ai2_design, sov_fac)) \
			or not bool(_pm().call("bootstrap_line_on_factory", ita_line, PLAYER_DESIGN, ita_fac)):
		_fail("bootstrap failed")
		return
	var start := _snapshot()
	var start_save: Dictionary = (_pm().call("get_save_data") as Dictionary).duplicate(true)
	var line_count := start.size() - 1
	if line_count < 3 or _days(ger_line) < 0.0:
		_fail("lines not ready count=%d" % line_count)
		return
	_pass("start ready with %d lines" % line_count)

	# Order A: country-first (GER, ITA), then the global calendar tick.
	_set_elapsed(50)
	_reset_guards()
	_pm().call("advance_days_for_country", AI, 1.0)
	_pm().call("advance_days_for_country", PLAYER, 1.0)
	_pm().call("tick_live_calendar_production")
	var after_a := _snapshot()

	# Back to the same start.
	_pm().call("apply_save_data", start_save.duplicate(true))
	var restored := _snapshot()
	var rdiff := _diff(start, restored)
	if not rdiff.is_empty():
		_fail("restore to start differs: %s" % str(rdiff))
		return

	# Order B: global calendar tick first, then country (GER, ITA).
	_set_elapsed(50)
	_reset_guards()
	_pm().call("tick_live_calendar_production")
	var b_ger: Dictionary = _pm().call("advance_days_for_country", AI, 1.0)
	var b_ita: Dictionary = _pm().call("advance_days_for_country", PLAYER, 1.0)
	var after_b := _snapshot()

	var diff := _diff(after_a, after_b)
	if not diff.is_empty():
		_fail("country-first and global-first differ: %s" % str(diff))
	else:
		_pass("country-first then global equals global-first then country for all %d lines" % line_count)

	# Each line moved exactly one day in both orders.
	var wrong: Array = []
	for lid in start.keys():
		if str(lid).begins_with("__"):
			continue
		var d0 := float((start[lid] as Dictionary).get("days_on_design", -1.0))
		var da := float((after_a.get(lid, {}) as Dictionary).get("days_on_design", -1.0))
		var db := float((after_b.get(lid, {}) as Dictionary).get("days_on_design", -1.0))
		if d0 < 0.0:
			continue
		if not _near(da, d0 + 1.0) or not _near(db, d0 + 1.0):
			wrong.append("%s start=%.3f A=%.3f B=%.3f" % [str(lid), d0, da, db])
	if not wrong.is_empty():
		_fail("lines not advanced exactly once: %s" % str(wrong))
	else:
		_pass("every line advanced exactly once in both orders")

	if int(b_ger.get("lines_touched", -1)) != 0 or str(b_ger.get("reason", "")) != "already_ticked_today" \
			or int(b_ita.get("lines_touched", -1)) != 0:
		_fail("global-first country calls not skipped ger=%s ita=%s" % [str(b_ger), str(b_ita)])
	else:
		_pass("after the global tick, country calls skip their lines")

	# Country-first: the global tick still advances lines of countries that did not run.
	_pm().call("apply_save_data", start_save.duplicate(true))
	_set_elapsed(60)
	_reset_guards()
	var sov0 := _days(sov_line)
	var ger0 := _days(ger_line)
	_pm().call("advance_days_for_country", AI, 1.0)
	var again: Dictionary = _pm().call("advance_days_for_country", AI, 1.0)
	_pm().call("tick_live_calendar_production")
	if not _near(_days(ger_line), ger0 + 1.0):
		_fail("country-first GER moved to %.3f want %.3f" % [_days(ger_line), ger0 + 1.0])
	elif int(again.get("lines_touched", -1)) != 0:
		_fail("repeat GER country call touched %s" % str(again))
	elif not _near(_days(sov_line), sov0 + 1.0):
		_fail("SOV line not advanced by global tick after GER country-first: %.3f want %.3f" % [_days(sov_line), sov0 + 1.0])
	else:
		_pass("country-first GER advances once; repeat skipped; global tick still advances SOV once")

	# Heavy daily path (daily_production_tick) after a country-first advance.
	_pm().call("apply_save_data", start_save.duplicate(true))
	_set_elapsed(70)
	_reset_guards()
	ger0 = _days(ger_line)
	sov0 = _days(sov_line)
	_pm().call("advance_days_for_country", AI, 1.0)
	_pm().call("daily_production_tick")
	_pm().call("daily_production_tick")
	if not _near(_days(ger_line), ger0 + 1.0) or not _near(_days(sov_line), sov0 + 1.0):
		_fail("daily_production_tick after country-first ger=%.3f/%.3f sov=%.3f/%.3f" % [_days(ger_line), ger0 + 1.0, _days(sov_line), sov0 + 1.0])
	else:
		_pass("daily_production_tick after country-first advances each line once, repeat does not")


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
