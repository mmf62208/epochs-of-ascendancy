extends SceneTree

## Regression for the production double advance.
## Runs the real identity start (MW200 fixture: fresh boot plus calendar days),
## seeds the opt-in OOB production lines (the identity fixture itself has none),
## and then the identity calendar sequence, one live day at a time. After the
## start and after every day, it reads each line's days_on_design. A line's
## days_on_design grows by exactly the days passed to ProductionLine.advance_days,
## so the growth between two day boundaries is the number of days that line was
## advanced. Every line that exists at both boundaries must grow by at most 1.0
## per game day. Fails on main, where lines advance twice per day.
##
## Reload cases (run after the day loop):
##  R1: save after the day's calendar tick and country step, load, then run the
##      calendar tick and every country's production again for that same day.
##      No line may advance again, and the next day must advance every line once.
##  R2: the same save with production.last_calendar_production_elapsed stripped
##      (an old save). It must load cleanly, no line may advance again when the
##      day's production runs again, and the next day must advance every line once.
##
##   XDG_DATA_HOME=... XDG_CONFIG_HOME=... XDG_CACHE_HOME=... TMPDIR=... \
##     env -u DISPLAY -u WAYLAND_DISPLAY \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessProductionDoubleAdvance1Test.gd

const N_DAYS := 10

var _failures: int = 0
var _tm: Node = null


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessProductionDoubleAdvance1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessProductionDoubleAdvance1Test: ", msg)


func _days_on_design() -> Dictionary:
	var out := {}
	var pm := root.get_node_or_null("ProductionManager")
	if pm == null:
		return out
	var blob: Dictionary = pm.call("get_save_data")
	var lines: Dictionary = blob.get("lines", {})
	for line_id in lines.keys():
		var line: Variant = pm.call("get_line", str(line_id))
		if line == null or not line.has_method("get_current_state"):
			continue
		var st: Variant = line.call("get_current_state")
		if st != null and "days_on_design" in st:
			out[str(line_id)] = float(st.days_on_design)
	return out


func _run() -> void:
	_tm = root.get_node_or_null("TimeManager")
	var mw := load("res://scripts/core/SaveReload1Mw200.gd") as GDScript
	if _tm == null or mw == null:
		_fail("missing TimeManager or MW200 helper")
		_finish()
		return
	var built: Dictionary = mw.build("sr1test_dbl_pristine")
	if not bool(built.get("ok", false)):
		_fail("MW200 fixture: %s" % str(built.get("error", built)))
		_finish()
		return
	# The MW200 identity fixture boots without OOB production lines, so seed the
	# same opt-in OOB lines the sim harnesses use before the calendar sequence.
	var boot := load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if boot == null or not boot.has_method("boot_ai_production"):
		_fail("CampaignLoopTestBoot.boot_ai_production missing")
		_finish()
		return
	var seeded: Dictionary = boot.call("boot_ai_production", "")
	print("SEEDED lines=%d" % int(seeded.get("lines", 0)))
	var prev := _days_on_design()
	var prev_day := int(_tm.get_total_days_elapsed())
	print("START elapsed=%d lines=%d" % [prev_day, prev.size()])
	if prev.is_empty():
		_fail("no production lines after the start")
		_finish()
		return
	var over_total := 0
	var zero_total := 0
	var one_total := 0
	var compared_total := 0
	for i in N_DAYS:
		_tm.paused = false
		var adv: Dictionary = _tm.advance_live_f5_equivalent_days(1)
		if not bool(adv.get("ok", false)):
			_fail("day advance failed at i=%d %s" % [i, str(adv)])
			break
		var cur := _days_on_design()
		var day := int(_tm.get_total_days_elapsed())
		var span := day - prev_day
		var over := 0
		var zero := 0
		var one := 0
		var compared := 0
		var worst := 0.0
		var worst_id := ""
		for line_id in cur.keys():
			if not prev.has(line_id):
				continue
			compared += 1
			var delta := float(cur[line_id]) - float(prev[line_id])
			if delta > float(span) + 0.001:
				over += 1
				if delta > worst:
					worst = delta
					worst_id = str(line_id)
			elif delta <= 0.001:
				zero += 1
			else:
				one += 1
		print("DAY elapsed=%d span=%d compared=%d once=%d none=%d more_than_once=%d worst=%s:%.2f" % [day, span, compared, one, zero, over, worst_id, worst])
		if span != 1:
			_fail("elapsed day moved by %d, expected 1" % span)
		if over > 0:
			over_total += over
			_fail("day %d: %d line(s) advanced more than once (worst %s +%.2f days)" % [day, over, worst_id, worst])
		zero_total += zero
		one_total += one
		compared_total += compared
		prev = cur
		prev_day = day
	print("SUMMARY compared=%d once=%d none=%d more_than_once=%d" % [compared_total, one_total, zero_total, over_total])
	if one_total == 0:
		_fail("no line advanced at all; the sequence did not exercise production")
	_reload_cases(mw)
	_finish()


func _tags_with_lines() -> Array:
	var tags := {}
	var pm := root.get_node_or_null("ProductionManager")
	for lid in pm.call("get_line_ids"):
		var s := str(lid)
		if s.begins_with("oob_"):
			tags[s.split("_")[1]] = true
	var out := tags.keys()
	out.sort()
	return out


func _rerun_day_production() -> void:
	var pm := root.get_node_or_null("ProductionManager")
	var gd := root.get_node_or_null("GameData")
	if pm.has_method("tick_live_calendar_production"):
		pm.call("tick_live_calendar_production")
	for tag in _tags_with_lines():
		if gd != null and gd.has_method("apply_production_for_tag"):
			gd.call("apply_production_for_tag", str(tag))


func _count_growth(label: String, before: Dictionary, after: Dictionary, want_once: bool) -> void:
	var over := 0
	var once := 0
	var none := 0
	var compared := 0
	for lid in after.keys():
		if not before.has(lid):
			continue
		compared += 1
		var delta := float(after[lid]) - float(before[lid])
		if delta > 1.001:
			over += 1
		elif delta <= 0.001:
			none += 1
		else:
			once += 1
	print("%s compared=%d once=%d none=%d more_than_once=%d" % [label, compared, once, none, over])
	if compared == 0:
		_fail("%s: no lines to compare" % label)
	if over > 0:
		_fail("%s: %d line(s) advanced more than once" % [label, over])
	if want_once and once != compared:
		_fail("%s: %d of %d line(s) advanced once, expected all" % [label, once, compared])
	if not want_once and none != compared:
		_fail("%s: %d of %d line(s) advanced again, expected none" % [label, none, compared])


func _strip_guard_key(src_slot: String, dest_slot: String) -> bool:
	var sl := root.get_node_or_null("SaveLoadManager")
	var src := str(sl.call("get_save_path", src_slot))
	if not FileAccess.file_exists(src):
		_fail("old-save source missing %s" % src)
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(src))
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("old-save source is not an object")
		return false
	var blob: Dictionary = parsed
	if not (blob.get("production") is Dictionary):
		_fail("old-save source has no production section")
		return false
	var prod: Dictionary = blob["production"]
	print("OLDSAVE source has key=%s" % str(prod.has("last_calendar_production_elapsed")))
	prod.erase("last_calendar_production_elapsed")
	blob["production"] = prod
	var f := FileAccess.open(str(sl.call("get_save_path", dest_slot)), FileAccess.WRITE)
	if f == null:
		_fail("cannot write old-save slot")
		return false
	f.store_string(JSON.stringify(blob, "\t"))
	f.close()
	return true


func _fresh_session(mw: GDScript) -> bool:
	var lm := root.get_node_or_null("LeaderManager")
	if lm != null and lm.has_method("clear_all_formations"):
		lm.call("clear_all_formations")
	if not bool(mw._fresh_boot()):
		_fail("fresh-session boot failed")
		return false
	_tm.run_seed = 0
	return true


func _reload_case(mw: GDScript, slot: String, label: String) -> void:
	var sl := root.get_node_or_null("SaveLoadManager")
	if not _fresh_session(mw):
		return
	var loaded: Dictionary = sl.call("load_game_detailed", slot)
	if not bool(loaded.get("ok", false)):
		_fail("%s load failed: %s" % [label, str(loaded.get("error", ""))])
		return
	_tm.paused = false
	var day := int(_tm.get_total_days_elapsed())
	var at_load := _days_on_design()
	print("%s loaded elapsed=%d lines=%d" % [label, day, at_load.size()])
	_rerun_day_production()
	if int(_tm.get_total_days_elapsed()) != day:
		_fail("%s: rerun moved the clock" % label)
	_count_growth("%s same_day_rerun" % label, at_load, _days_on_design(), false)
	var before_next := _days_on_design()
	_tm.paused = false
	var adv: Dictionary = _tm.advance_live_f5_equivalent_days(1)
	if not bool(adv.get("ok", false)):
		_fail("%s: next day advance failed %s" % [label, str(adv)])
		return
	if int(_tm.get_total_days_elapsed()) != day + 1:
		_fail("%s: next day moved elapsed to %d" % [label, int(_tm.get_total_days_elapsed())])
	_count_growth("%s next_day" % label, before_next, _days_on_design(), true)


func _reload_cases(mw: GDScript) -> void:
	var sl := root.get_node_or_null("SaveLoadManager")
	if sl == null:
		_fail("SaveLoadManager missing")
		return
	var saved: Dictionary = sl.call("save_game_detailed", "sr1test_dbl_mid")
	if not bool(saved.get("ok", false)):
		_fail("reload-case save failed: %s" % str(saved.get("error", "")))
		return
	_reload_case(mw, "sr1test_dbl_mid", "R1 reload")
	if not _fresh_session(mw):
		return
	var reloaded: Dictionary = sl.call("load_game_detailed", "sr1test_dbl_mid")
	if not bool(reloaded.get("ok", false)):
		_fail("could not restore the reload-case save before stripping")
		return
	if not _strip_guard_key("sr1test_dbl_mid", "sr1test_dbl_old"):
		return
	_reload_case(mw, "sr1test_dbl_old", "R2 old save")


func _finish() -> void:
	if _failures == 0:
		print("HeadlessProductionDoubleAdvance1Test: RESULT=PASS")
		quit(0)
	else:
		print("HeadlessProductionDoubleAdvance1Test: RESULT=FAIL failures=%d" % _failures)
		quit(1)
