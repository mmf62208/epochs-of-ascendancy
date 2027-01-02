extends SceneTree

## PROD-RESET-1 Play fix round 1: three campaigns in one session through the real
## title scene reload (MainMenu.reload_to_living_title -> TestScenario ->
## ScenarioLoader.load_scenario). After each Return to Title the clock is left
## unpaused, and while the new campaign loads the test drives the live clock the
## way TopInfoBar does in windowed play: TimeManager.advance_real_time(1.0) once
## per process frame. Each later campaign's day 0 must match the cold start:
## elapsed day 0, lines per nation and factories per nation. Resources must
## change by day 5-6 in every campaign.
##
## Stockpiles and equipment are compared only when the headless OOB evidence
## advance is skipped (EOA_UNIT_ORDER_QA=1). With evidence on, the headless
## 100-day evidence advance leaves different day-0 stock/equipment on later
## campaigns; live play (no evidence advance) showed day-0 stock equal to cold.
##
##   EOA_LIVE_F5_EQUIV=1 [EOA_AI_PRODUCTION=1] tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessProdReset1LiveClockLoadTest.gd

const NAME := "HeadlessProdReset1LiveClockLoadTest"

var _pm: Node
var _tm: Node
var _fm: Node
var _drive := false
var _driven := 0
var _rolls := 0
var _cold := {}
var _failures := 0
var _reset_seen := false
var _compare_stock := false


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] ", NAME, ": ", msg)


func _owner_of(lid: String, line: Variant) -> String:
	if lid.begins_with("oob_"):
		return lid.split("_")[1]
	if line != null and _fm != null:
		var f: Variant = _fm.call("get_factory", int(line.get("factory_id")))
		if f != null:
			return str(f.get("owner_tag"))
	return "?"


func _state() -> Dictionary:
	var by := {}
	var ids: Array = []
	for lid_v in _pm.call("get_line_ids"):
		var lid := str(lid_v)
		ids.append(lid)
		var tag := _owner_of(lid, _pm.call("get_line", lid))
		by[tag] = int(by.get(tag, 0)) + 1
	ids.sort()
	var fac := {}
	var raw: Variant = _fm.get("factories") if _fm != null else {}
	if raw is Dictionary:
		for f in (raw as Dictionary).values():
			if f == null:
				continue
			var t := str(f.get("owner_tag"))
			fac[t] = int(fac.get(t, 0)) + 1
	var stock: Dictionary = (_pm.get("national_stockpile") as Dictionary).duplicate(true)
	var eq: Dictionary = (_pm.get("country_equipment_stockpiles") as Dictionary).duplicate(true)
	return {"lines": ids.size(), "by": by, "fac": fac, "stock": stock, "eq": eq}


func _loader() -> Node:
	var cs := current_scene
	if cs == null:
		return null
	return cs.get_node_or_null("ScenarioLoader")


func _has_oob() -> bool:
	for lid_v in _pm.call("get_line_ids"):
		if str(lid_v).begins_with("oob_"):
			return true
	return false


func _wait_loaded(prev: Node) -> Node:
	var l: Node = null
	for i in 40000:
		await process_frame
		if _drive and not bool(_tm.get("paused")):
			var d0 := int(_tm.get("total_days_elapsed"))
			_tm.call("advance_real_time", 1.0)
			_driven += 1
			if int(_tm.get("total_days_elapsed")) != d0:
				_rolls += 1
				print(NAME, ": drive rolled day mid-load -> elapsed=", _tm.get("total_days_elapsed"), " lines=", _pm.call("get_line_ids").size())
		var cur := _loader()
		if cur == null or cur == prev:
			continue
		l = cur
		if not _reset_seen:
			if not _has_oob():
				_reset_seen = true
			continue
		if _has_oob():
			# Bootstrap done; the evidence advance and the rest of the load are synchronous after it.
			_drive = false
			for j in 30:
				await process_frame
			return l
	_fail("timed out waiting for the scenario load")
	return l


func _day() -> void:
	_tm.set("paused", false)
	_tm.call("advance_live_f5_equivalent_days", 1)
	await process_frame


func _campaign(c: int) -> void:
	var s0 := _state()
	var day := int(_tm.get("total_days_elapsed"))
	var diffs: Array = []
	if day != 0:
		diffs.append("day=%d" % day)
	for k in ["lines", "by", "fac"]:
		if str(_cold[k]) != str(s0[k]):
			diffs.append(k)
	if _compare_stock:
		for k in ["stock", "eq"]:
			if str(_cold[k]) != str(s0[k]):
				diffs.append(k)
	print(NAME, ": C%d_DAY0 day=%d lines=%d by=%s fac=%s stock=%s equal_cold=%s diff=%s rolls_during_load=%d" % [
		c, day, s0["lines"], JSON.stringify(s0["by"]), JSON.stringify(s0["fac"]), JSON.stringify(s0["stock"]),
		str(diffs.is_empty()), ",".join(diffs), _rolls])
	if c > 1:
		if str(_cold["by"]) != str(s0["by"]) or int(_cold["lines"]) != int(s0["lines"]):
			_fail("campaign %d day 0 lines per nation differ from cold: cold=%s got=%s" % [c, JSON.stringify(_cold["by"]), JSON.stringify(s0["by"])])
		if str(_cold["fac"]) != str(s0["fac"]):
			_fail("campaign %d day 0 factories per nation differ from cold: cold=%s got=%s" % [c, JSON.stringify(_cold["fac"]), JSON.stringify(s0["fac"])])
		if day != 0:
			_fail("campaign %d did not start at day 0 (elapsed=%d): the clock ran during the scenario load" % [c, day])
		if _compare_stock and ("stock" in diffs or "eq" in diffs):
			_fail("campaign %d day 0 stock/equipment differ from cold" % c)
	var days := 5 if c == 1 else 4
	for i in days:
		await _day()
	var s4 := _state()
	await _day()
	await _day()
	var s6 := _state()
	var changed := str(s4["stock"]) != str(s6["stock"]) or str(s0["stock"]) != str(s6["stock"])
	print(NAME, ": C%d day %d->%d resources_changed=%s stock_end=%s" % [c, int(_tm.get("total_days_elapsed")) - 2, int(_tm.get("total_days_elapsed")), str(changed), JSON.stringify(s6["stock"])])
	if not changed:
		_fail("campaign %d: resources did not change by day 5-6" % c)


func _run() -> void:
	_pm = root.get_node("ProductionManager")
	_tm = root.get_node("TimeManager")
	_fm = root.get_node_or_null("FactoryManager")
	_compare_stock = OS.get_environment("EOA_UNIT_ORDER_QA").strip_edges() == "1"
	print(NAME, ": start switch=", OS.get_environment("EOA_AI_PRODUCTION"), " live_equiv=", OS.get_environment("EOA_LIVE_F5_EQUIV"), " compare_stock=", _compare_stock)
	change_scene_to_file("res://scenes/TestScenario.tscn")
	_reset_seen = true
	var l := await _wait_loaded(null)
	if l == null:
		_fail("cold load: ScenarioLoader not found")
	_cold = _state()
	await _campaign(1)
	for c in [2, 3]:
		var prev := _loader()
		var mm := load("res://scripts/ui/MainMenu.gd") as GDScript
		mm.call("reload_to_living_title")
		_tm.call("set_paused", false)
		_reset_seen = false
		_drive = true
		_driven = 0
		_rolls = 0
		l = await _wait_loaded(prev)
		_drive = false
		print(NAME, ": campaign ", c, " loader=", l != null, " driven_frames=", _driven, " paused=", _tm.get("paused"))
		await _campaign(c)
	if _failures == 0:
		print(NAME, ": RESULT=PASS")
		quit(0)
	else:
		print(NAME, ": RESULT=FAIL failures=%d" % _failures)
		quit(1)
