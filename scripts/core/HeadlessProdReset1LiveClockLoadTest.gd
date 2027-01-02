extends SceneTree

## PROD-RESET-1 Play fix round 2: four campaigns (3 resets) in one session
## through the real title scene reload (MainMenu.reload_to_living_title ->
## TestScenario -> ScenarioLoader.load_scenario).
##
## Models the real Return to Title -> Living Title -> Begin flow:
##   - On Begin of each campaign, TimeManager.mark_living_title_closed() is called
##     (as TestRunner._on_living_title_boot_closed does in windowed play).
##   - Each campaign plays to day 6 (past day 5) so AI adds production lines and
##     resources tick, leaving TimeManager.paused = false.
##   - Return to Title reloads TestScenario.tscn with paused = false.
##   - Mirrors graphical TopInfoBar._ensure_start_paused_for_playtest(): only
##     pauses the reloaded scene when TimeManager.living_title_has_closed() is
##     false (if the stale meta survives reload, start-pause is skipped).
##   - Drives the live clock (TimeManager.advance_real_time(1.0) per frame)
##     throughout BOTH ScenarioLoader.load_scenario() AND the post-load frames
##     after end_scenario_load_clock_hold() (mirroring bootstrap_world_class_map
##     before the living title is ready).
##   - Asserts every campaign's day 0 matches cold: day 0, living_title_has_closed
##     == false before Begin, total lines, AI lines, lines per nation, factories
##     per nation, and GER equipment (ger_armor_1936).
##
##   EOA_LIVE_F5_EQUIV=1 [EOA_AI_PRODUCTION=1] tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessProdReset1LiveClockLoadTest.gd

const NAME := "HeadlessProdReset1LiveClockLoadTest"
const NUM_RESETS := 3
const EXPECTED_LIVE_DAY0_LINES := 105

var _pm: Node
var _tm: Node
var _fm: Node
var _drive := false
var _driven := 0
var _rolls := 0
var _cold := {}
var _failures := 0
var _reset_seen := false
var _switch_on := false
var _unit_order_qa := false
var _start_pause_applied := false


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] ", NAME, ": ", msg)


func _owner_of(lid: String, line: Variant) -> String:
	if _pm != null and _pm.has_method("_resolve_line_owner_tag"):
		var resolved := str(_pm.call("_resolve_line_owner_tag", line, lid))
		if not resolved.is_empty():
			return resolved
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
	var ai_lines := 0
	for lid_v in _pm.call("get_line_ids"):
		var lid := str(lid_v)
		ids.append(lid)
		var tag := _owner_of(lid, _pm.call("get_line", lid))
		by[tag] = int(by.get(tag, 0)) + 1
		if tag != "" and tag != "GER":
			ai_lines += 1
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
	var eq_all: Dictionary = (_pm.get("country_equipment_stockpiles") as Dictionary).duplicate(true)
	var ger_eq: Dictionary = {}
	if eq_all.has("GER") and eq_all["GER"] is Dictionary:
		ger_eq = (eq_all["GER"] as Dictionary).duplicate(true)
	var ger_armor := int(round(float(ger_eq.get("ger_armor_1936", -1))))
	return {
		"lines": ids.size(),
		"ai_lines": ai_lines,
		"by": by,
		"fac": fac,
		"stock": stock,
		"ger_eq": ger_eq,
		"ger_armor": ger_armor,
	}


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


func _drive_tick() -> void:
	if not _drive:
		return
	if not bool(_tm.get("paused")):
		var d0 := int(_tm.get("total_days_elapsed"))
		_tm.call("advance_real_time", 1.0)
		_driven += 1
		if int(_tm.get("total_days_elapsed")) != d0:
			_rolls += 1
			print(NAME, ": drive rolled day during load/title -> elapsed=", _tm.get("total_days_elapsed"), " lines=", _pm.call("get_line_ids").size())


func _apply_graphical_start_pause_mirror() -> void:
	# Mirror TopInfoBar._ensure_start_paused_for_playtest() in windowed play:
	# it skips pausing if TimeManager.living_title_has_closed() is still true.
	if _start_pause_applied:
		return
	_start_pause_applied = true
	var closed := false
	if _tm.has_method("living_title_has_closed"):
		closed = bool(_tm.call("living_title_has_closed"))
	if not closed:
		_tm.call("set_paused", true)


func _wait_loaded(prev: Node, is_reload: bool) -> Node:
	var l: Node = null
	_start_pause_applied = false
	for i in 40000:
		await process_frame
		var cur := _loader()
		if cur != null and cur != prev:
			l = cur
			if is_reload and not _start_pause_applied:
				_apply_graphical_start_pause_mirror()
		_drive_tick()
		if l == null:
			continue
		if not _reset_seen:
			if not _has_oob():
				_reset_seen = true
			continue
		var hold_active := _tm.has_method("scenario_load_holds_clock") and bool(_tm.call("scenario_load_holds_clock"))
		if _has_oob() and not hold_active:
			# load_scenario has returned and released its hold. Keep driving
			# the live clock across 30 post-load frames (mirroring map
			# bootstrap + living title boot before Begin).
			for j in 30:
				await process_frame
				_drive_tick()
			_drive = false
			return l
	_fail("timed out waiting for the scenario load")
	return l


func _day() -> void:
	_tm.set("paused", false)
	_tm.call("advance_live_f5_equivalent_days", 1)
	await process_frame


func _campaign(c: int) -> void:
	var title_closed_before_begin := _tm.has_method("living_title_has_closed") and bool(_tm.call("living_title_has_closed"))
	var s0 := _state()
	var day := int(_tm.get("total_days_elapsed"))
	var diffs: Array = []
	if title_closed_before_begin:
		diffs.append("living_title_closed=true")
	if day != 0:
		diffs.append("day=%d" % day)
	if _unit_order_qa and int(s0["lines"]) != EXPECTED_LIVE_DAY0_LINES:
		diffs.append("lines!=%d" % EXPECTED_LIVE_DAY0_LINES)
	for k in ["lines", "ai_lines", "by", "fac", "ger_armor"]:
		if str(_cold[k]) != str(s0[k]):
			diffs.append(k)
	print(NAME, ": C%d_DAY0 day=%d title_closed=%s lines=%d ai_lines=%d ger_armor=%d by=%s fac=%s equal_cold=%s diff=%s rolls=%d" % [
		c, day, str(title_closed_before_begin), s0["lines"], s0["ai_lines"], s0["ger_armor"],
		JSON.stringify(s0["by"]), JSON.stringify(s0["fac"]),
		str(diffs.is_empty()), ",".join(diffs), _rolls])
	if title_closed_before_begin:
		_fail("campaign %d: living_title_has_closed was still true before Begin" % c)
	if _unit_order_qa and int(s0["lines"]) != EXPECTED_LIVE_DAY0_LINES:
		_fail("campaign %d day 0 lines=%d expected %d in live-like mode (EOA_UNIT_ORDER_QA=1)" % [c, int(s0["lines"]), EXPECTED_LIVE_DAY0_LINES])
	if c > 1:
		if int(_cold["lines"]) != int(s0["lines"]) or int(_cold["ai_lines"]) != int(s0["ai_lines"]) or str(_cold["by"]) != str(s0["by"]):
			_fail("campaign %d day 0 lines differ from cold: cold=%d/%d got=%d/%d by=%s" % [
				c, int(_cold["lines"]), int(_cold["ai_lines"]), int(s0["lines"]), int(s0["ai_lines"]), JSON.stringify(s0["by"])])
		if str(_cold["fac"]) != str(s0["fac"]):
			_fail("campaign %d day 0 factories differ from cold: cold=%s got=%s" % [c, JSON.stringify(_cold["fac"]), JSON.stringify(s0["fac"])])
		if int(_cold["ger_armor"]) != int(s0["ger_armor"]):
			_fail("campaign %d day 0 GER armor differs from cold: cold=%d got=%d" % [c, int(_cold["ger_armor"]), int(s0["ger_armor"])])
		if day != 0:
			_fail("campaign %d did not start at day 0 (elapsed=%d): the clock ran during load/title" % [c, day])

	# Simulate real Begin closing the living title.
	if _tm.has_method("mark_living_title_closed"):
		_tm.call("mark_living_title_closed")

	# Play each campaign to day 6 (past day 5) so AI adds lines and resources tick.
	for i in 4:
		await _day()
	var s4 := _state()
	await _day()
	await _day()
	var s6 := _state()
	var changed := str(s4["stock"]) != str(s6["stock"]) or str(s0["stock"]) != str(s6["stock"])
	print(NAME, ": C%d day %d->%d lines=%d ai_lines=%d ger_armor=%d resources_changed=%s" % [
		c, int(_tm.get("total_days_elapsed")) - 2, int(_tm.get("total_days_elapsed")),
		s6["lines"], s6["ai_lines"], s6["ger_armor"], str(changed)])
	if not changed:
		_fail("campaign %d: resources did not change by day 5-6" % c)
	if _switch_on and int(s6["ai_lines"]) <= int(_cold["ai_lines"]):
		_fail("campaign %d: switch on but AI did not add lines by day 6 (cold=%d end=%d)" % [c, int(_cold["ai_lines"]), int(s6["ai_lines"])])


func _run() -> void:
	_pm = root.get_node("ProductionManager")
	_tm = root.get_node("TimeManager")
	_fm = root.get_node_or_null("FactoryManager")
	_switch_on = OS.get_environment("EOA_AI_PRODUCTION").strip_edges() == "1"
	_unit_order_qa = OS.get_environment("EOA_UNIT_ORDER_QA").strip_edges() == "1"
	print(NAME, ": start switch=", OS.get_environment("EOA_AI_PRODUCTION"), " live_equiv=", OS.get_environment("EOA_LIVE_F5_EQUIV"), " resets=", NUM_RESETS)
	change_scene_to_file("res://scenes/TestScenario.tscn")
	_reset_seen = true
	var l := await _wait_loaded(null, false)
	if l == null:
		_fail("cold load: ScenarioLoader not found")
	_cold = _state()
	await _campaign(1)
	for r in range(1, NUM_RESETS + 1):
		var c := r + 1
		var prev := _loader()
		var mm := load("res://scripts/ui/MainMenu.gd") as GDScript
		mm.call("reload_to_living_title")
		# MainMenu._return_to_title() restores paused=false when returning from an unpaused campaign.
		_tm.call("set_paused", false)
		_reset_seen = false
		_drive = true
		_driven = 0
		_rolls = 0
		l = await _wait_loaded(prev, true)
		_drive = false
		print(NAME, ": campaign ", c, " (reset ", r, ") loader=", l != null, " driven_frames=", _driven, " paused=", _tm.get("paused"))
		await _campaign(c)
	if _failures == 0:
		print(NAME, ": RESULT=PASS")
		quit(0)
	else:
		print(NAME, ": RESULT=FAIL failures=%d" % _failures)
		quit(1)

