extends SceneTree

## Two campaigns in one session. The first campaign ends on day 1, so its
## production day guard and per-line stamps are left on day 1. Returning to the
## title and starting a second campaign must clear them: day 1 of the second
## campaign, and every later day, must advance every production line exactly once.
## A third campaign is started by ScenarioLoader's clock reset after the second
## one ends. Loaded saves (current and old) must still suppress a repeated advance.
##
##   XDG_DATA_HOME=... XDG_CONFIG_HOME=... XDG_CACHE_HOME=... TMPDIR=... \
##     env -u DISPLAY -u WAYLAND_DISPLAY \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessProductionNewCampaign1Test.gd

var _failures: int = 0
var _tm: Node = null
var _pm: Node = null
var _fm: Node = null
var _script_log: Object = null


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessProductionNewCampaign1Test: ", msg)


func _days() -> Dictionary:
	var out := {}
	for lid in _pm.call("get_line_ids"):
		var line: Variant = _pm.call("get_line", str(lid))
		if line == null:
			continue
		var st: Variant = line.call("get_current_state")
		if st != null and "days_on_design" in st and not str(line.get("current_template_id")).is_empty():
			out[str(lid)] = float(st.days_on_design)
	return out


func _tags(lines: Dictionary) -> Array:
	var tags := {}
	for lid in lines.keys():
		var s := str(lid)
		if s.begins_with("oob_"):
			tags[s.split("_")[1]] = true
	var out := tags.keys()
	out.sort()
	return out


func _line_counts_by_tag() -> Dictionary:
	var out: Dictionary = {}
	for lid_v in _pm.call("get_line_ids"):
		var bits := str(lid_v).split("_")
		if bits.size() < 2:
			continue
		var tag := str(bits[1]).to_upper()
		out[tag] = int(out.get(tag, 0)) + 1
	return out


func _factory_counts_by_tag() -> Dictionary:
	var out: Dictionary = {}
	var factories_v: Variant = _fm.get("factories")
	if not factories_v is Dictionary:
		return out
	for factory_v in (factories_v as Dictionary).values():
		if factory_v == null:
			continue
		var tag := str(factory_v.get("owner_tag")).to_upper()
		if tag.is_empty():
			continue
		var row: Dictionary = out.get(tag, {"factories": 0, "shipyards": 0})
		row["factories"] = int(row.get("factories", 0)) + 1
		if str(factory_v.get("factory_type")).to_lower() == "shipyard":
			row["shipyards"] = int(row.get("shipyards", 0)) + 1
		out[tag] = row
	return out


func _production_snapshot() -> Dictionary:
	return {
		"line_ids": _pm.call("get_line_ids"),
		"line_counts": _line_counts_by_tag(),
		"factory_counts": _factory_counts_by_tag(),
		"progress": _days(),
	}


func _reload_title_production() -> bool:
	# This headless boot has no ScenarioLoader node, so do what the reloaded
	# title scene's load does for production: spawn the scenario factories and
	# start the 1936 queues (plus the fallback OOB lines for other nations).
	var parsed: Variant = JsonDataLoader.load_variant("res://data/scenarios/world_accurate.json", false)
	if not parsed is Dictionary:
		_fail("world_accurate scenario unreadable for title reload")
		return false
	var spawner_scr := load("res://scripts/scenarios/ScenarioFactorySpawner.gd") as GDScript
	var queues := load("res://scripts/core/StartingQueues1936.gd") as GDScript
	if spawner_scr == null or queues == null:
		_fail("title production reload helpers missing")
		return false
	var spawner: Node = spawner_scr.new()
	spawner.call("spawn_factories_for_scenario", "world_accurate", null)
	spawner.free()
	queues.call("apply_all_from_scenario", parsed as Dictionary)
	boot_fallback_lines(parsed as Dictionary)
	return true


func boot_fallback_lines(data: Dictionary) -> void:
	var boot := load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if boot != null:
		boot.call("boot_ai_production", "")


func _guard() -> int:
	var blob: Dictionary = _pm.call("get_save_data")
	return int(blob.get("last_calendar_production_elapsed", -99))


func _check(label: String, before: Dictionary, after: Dictionary, expected: float) -> void:
	var bad: Array = []
	var good := 0
	for lid in before.keys():
		if not after.has(lid):
			bad.append("%s missing" % str(lid))
			continue
		var delta := float(after[lid]) - float(before[lid])
		if absf(delta - expected) > 0.001:
			bad.append("%s +%.2f" % [str(lid), delta])
		else:
			good += 1
	print("%s elapsed=%d lines=%d expected=+%.1f ok=%d bad=%d guard=%d" % [label, int(_tm.get_total_days_elapsed()), before.size(), expected, good, bad.size(), _guard()])
	if before.is_empty():
		_fail("%s: no production lines" % label)
	if not bad.is_empty():
		_fail("%s: %d of %d line(s) did not advance by %.1f (first: %s)" % [label, bad.size(), before.size(), expected, str(bad.slice(0, 3))])


func _run_days(label: String, count: int) -> bool:
	for i in count:
		var before := _days()
		var day := int(_tm.get_total_days_elapsed())
		_tm.paused = false
		var adv: Dictionary = _tm.advance_live_f5_equivalent_days(1)
		if not bool(adv.get("ok", false)):
			_fail("%s: day advance failed %s" % [label, str(adv)])
			return false
		if int(_tm.get_total_days_elapsed()) != day + 1:
			_fail("%s: elapsed moved from %d to %d" % [label, day, int(_tm.get_total_days_elapsed())])
			return false
		var after := _days()
		_check("%s day %d" % [label, day + 1], before, after, 1.0)
		# A repeated calendar tick and country step on the same day add nothing.
		_pm.call("tick_live_calendar_production")
		for tag in _tags(after):
			_pm.call("advance_days_for_country", str(tag), 1.0)
		var repeated := _days()
		for lid in after.keys():
			if repeated.has(lid) and absf(float(repeated[lid]) - float(after[lid])) > 0.001:
				_fail("%s day %d: repeated production advanced %s" % [label, day + 1, str(lid)])
				break
	return true


func _start(title: GDScript, boot: GDScript, label: String, tag: String = "GER") -> bool:
	var menu := load("res://scripts/ui/MainMenu.gd") as GDScript
	if menu != null:
		menu.call("reset_session_leftovers", self)
	# The reloaded title scene runs ScenarioLoader.load_scenario, which clears
	# the previous campaign's production state before it spawns again.
	if _pm.has_method("reset_for_new_campaign"):
		_pm.call("reset_for_new_campaign")
	if not _reload_title_production():
		return false
	var started: Dictionary = title.call("apply_living_title_boot", tag, 1936, "")
	if not bool(started.get("ok", false)):
		_fail("%s: new campaign failed %s" % [label, str(started)])
		return false
	boot.call("boot_ai_production", "")
	print("%s started elapsed=%d lines=%d guard=%d" % [label, int(_tm.get_total_days_elapsed()), _days().size(), _guard()])
	if int(_tm.get_total_days_elapsed()) != 0:
		_fail("%s: new campaign did not start at elapsed 0" % label)
		return false
	return true


func _load_check(title: GDScript, slot: String, label: String, day: int) -> void:
	# Start another campaign first so the load has to restore the saved guard.
	title.call("apply_living_title_boot", "GER", 1936, "")
	var loaded: Dictionary = title.call("apply_living_title_boot", "GER", 1936, slot)
	if not bool(loaded.get("ok", false)):
		_fail("%s: load failed %s" % [label, str(loaded)])
		return
	_tm.paused = false
	if int(_tm.get_total_days_elapsed()) != day:
		_fail("%s: loaded day %d, expected %d" % [label, int(_tm.get_total_days_elapsed()), day])
	if _guard() != day:
		_fail("%s: restored guard %d, expected %d" % [label, _guard(), day])
	var before := _days()
	_pm.call("tick_live_calendar_production")
	for tag in _tags(before):
		_pm.call("advance_days_for_country", str(tag), 1.0)
	_check("%s same day" % label, before, _days(), 0.0)
	var next_before := _days()
	_tm.paused = false
	var adv: Dictionary = _tm.advance_live_f5_equivalent_days(1)
	if not bool(adv.get("ok", false)):
		_fail("%s: next day advance failed %s" % [label, str(adv)])
		return
	_check("%s next day" % label, next_before, _days(), 1.0)


func _strip(src_slot: String, dest_slot: String) -> bool:
	var sl := root.get_node_or_null("SaveLoadManager")
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(str(sl.call("get_save_path", src_slot))))
	if not (parsed is Dictionary) or not ((parsed as Dictionary).get("production") is Dictionary):
		_fail("old-save source unreadable")
		return false
	var blob: Dictionary = parsed
	(blob["production"] as Dictionary).erase("last_calendar_production_elapsed")
	var f := FileAccess.open(str(sl.call("get_save_path", dest_slot)), FileAccess.WRITE)
	if f == null:
		_fail("cannot write old-save slot")
		return false
	f.store_string(JSON.stringify(blob, "\t"))
	f.close()
	return true


func _run() -> void:
	_tm = root.get_node_or_null("TimeManager")
	_pm = root.get_node_or_null("ProductionManager")
	_fm = root.get_node_or_null("FactoryManager")
	var mw := load("res://scripts/core/SaveReload1Mw200.gd") as GDScript
	var boot := load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	var title := load("res://scripts/ui/LivingTitleBoot.gd") as GDScript
	var log_scr := load("res://scripts/core/ReturnToTitleScriptErrorLog.gd") as GDScript
	if log_scr != null:
		_script_log = log_scr.new()
		OS.add_logger(_script_log)
	if _tm == null or _pm == null or _fm == null or mw == null or boot == null or title == null:
		_fail("missing test dependencies")
		_finish()
		return
	if not bool(mw._fresh_boot()):
		_fail("boot failed")
		_finish()
		return

	# Campaign 1 ends on day 1: the next campaign's day 1 is the colliding day.
	if not _start(title, boot, "campaign 1"):
		_finish()
		return
	var fresh := _production_snapshot()
	if not _run_days("campaign 1", 1):
		_finish()
		return
	if not _start(title, boot, "campaign 2", "FRA"):
		_finish()
		return
	var second := _production_snapshot()
	var old_ids: Array = fresh.get("line_ids", [])
	var new_ids: Array = second.get("line_ids", [])
	old_ids.sort()
	new_ids.sort()
	if old_ids != new_ids:
		_fail("return-to-title changed line ids: fresh=%d second=%d" % [old_ids.size(), new_ids.size()])
	if fresh.get("line_counts", {}) != second.get("line_counts", {}):
		_fail("per-nation production line counts differ: fresh=%s second=%s" % [str(fresh.get("line_counts")), str(second.get("line_counts"))])
	if fresh.get("factory_counts", {}) != second.get("factory_counts", {}):
		_fail("per-nation factory/shipyard counts differ: fresh=%s second=%s" % [str(fresh.get("factory_counts")), str(second.get("factory_counts"))])
	for lid_v in new_ids:
		var lid := str(lid_v)
		if not fresh.get("progress", {}).has(lid):
			_fail("second campaign has a line absent from fresh baseline: %s" % lid)
		elif absf(float(second.get("progress", {}).get(lid, -1.0)) - float(fresh.get("progress", {}).get(lid, -2.0))) > 0.001:
			_fail("second campaign carried line progress for %s" % lid)
	print("return-to-title baseline lines=%d factories=%s" % [new_ids.size(), str(second.get("factory_counts", {}))])
	if not _run_days("campaign 2", 3):
		_finish()
		return

	# Campaign 3 uses the clock reset that ScenarioLoader.load_scenario performs.
	_tm.call("initialize_from_scenario_start_date", "1936-01-01")
	boot.call("boot_ai_production", "")
	print("campaign 3 started elapsed=%d lines=%d guard=%d" % [int(_tm.get_total_days_elapsed()), _days().size(), _guard()])
	if not _run_days("campaign 3", 4):
		_finish()
		return

	var sl := root.get_node_or_null("SaveLoadManager")
	var saved: Dictionary = sl.call("save_game_detailed", "sr1test_newcamp")
	if not bool(saved.get("ok", false)):
		_fail("save failed: %s" % str(saved.get("error", "")))
		_finish()
		return
	var day := int(_tm.get_total_days_elapsed())
	_load_check(title, "sr1test_newcamp", "loaded save", day)
	if _strip("sr1test_newcamp", "sr1test_newcamp_old"):
		_load_check(title, "sr1test_newcamp_old", "old save", day)
	_finish()


func _finish() -> void:
	var script_errors := int(_script_log.get("script_errors")) if _script_log != null else -1
	if script_errors != 0:
		_fail("script_errors=%d" % script_errors)
	if _failures == 0:
		print("HeadlessProductionNewCampaign1Test: RESULT=PASS")
		quit(0)
	else:
		print("HeadlessProductionNewCampaign1Test: RESULT=FAIL failures=%d" % _failures)
		quit(1)

