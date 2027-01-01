extends SceneTree

## EOA_AI_PRODUCTION off (unset, empty, 0) and on.
## A fresh -s script does not resolve autoload names. Use the tree.

const PLAYER := "ITA"
const AI := "GER"
const OTHER := "FRA"
const ARMOR := "ger_armor_1936"
const FIGHTER := "ger_fighter_1936"
const OLD_FIGHTER := "fra_fighter_1918"
const FOREIGN := "eng_armor_1936"
const FUTURE := "m4_sherman_medium_tank"
const SHIP := "z_class_destroyer_1936"
const RESEARCHED_ARMOR := "tiger_i_heavy_tank"
const NEWER_ARMOR := "panzer_iv_h_medium"

var _failures: int = 0
var _script_log = null


func _init() -> void:
	# Count engine script errors so a run that prints SCRIPT ERROR cannot report PASS.
	var log_scr := load("res://scripts/core/ReturnToTitleScriptErrorLog.gd") as GDScript
	if log_scr != null:
		_script_log = log_scr.new()
		OS.add_logger(_script_log)
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessAiProduction1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessAiProduction1Test: ", msg)


func _pm() -> Node:
	return root.get_node("ProductionManager")


func _tm() -> Node:
	return root.get_node("TimeManager")


func _fm() -> Node:
	return root.get_node("FactoryManager")


func _set_elapsed(day: int) -> void:
	_tm().set("total_days_elapsed", day)


func _set_guard(day: int) -> void:
	_pm().set("_last_calendar_production_elapsed", day)


func _elapsed() -> int:
	return int(_tm().get("total_days_elapsed"))


func _tick(day: int) -> void:
	_set_elapsed(day)
	_set_guard(day - 1)
	_pm().call("tick_live_calendar_production")


func _days(line_id: String) -> float:
	var line: Variant = _pm().call("get_line", line_id)
	if line == null:
		return -1.0
	var st: Variant = line.call("get_current_state")
	if st == null:
		return -1.0
	return float(st.get("days_on_design"))


func _set_days(line_id: String, days: float) -> void:
	var line: Variant = _pm().call("get_line", line_id)
	if line == null:
		return
	var st: Variant = line.call("get_current_state")
	if st != null:
		st.set("days_on_design", days)


func _set_progress(line_id: String, progress: float) -> void:
	var line: Variant = _pm().call("get_line", line_id)
	if line != null:
		line.set("production_progress", progress)
		line.set("retooling_days_remaining", 0.0)


func _design_of(factory_id: int) -> String:
	var factory: Variant = _fm().call("get_factory", factory_id)
	if factory == null:
		return ""
	return str(factory.get("current_production_design")).strip_edges()


func _make_factory(tag: String, province_id: int, factory_type: String = "standard") -> int:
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
	factory.set("factory_type", factory_type)
	factory.set("max_production_lines", 2)
	factory.set("current_efficiency", 1.0)
	factory.set("current_production_design", "")
	factory.set("is_retooling", false)
	factory.set("current_damage", 0.0)
	factory.set("is_seized", false)
	_fm().call("register_factory", factory)
	return factory_id


func _boot_line(line_id: String, design_id: String, factory_id: int) -> bool:
	return bool(_pm().call("bootstrap_line_on_factory", line_id, design_id, factory_id))


func _planner_script() -> GDScript:
	# Named class references are compiled before autoloads exist. load() runs
	# after the tree is up, so ProductionLine can see GameData.
	return load("res://scripts/ai/AiProductionPlanner.gd") as GDScript


func _planner() -> Object:
	return _pm().call("ai_production_planner") as Object


func _pending(p: Object) -> Array:
	var raw: Variant = p.call("pending_commands")
	if raw is Array:
		return raw
	return []


func _count_action(p: Object, who: String, action: String) -> int:
	var n := 0
	for item in _pending(p):
		if not (item is Dictionary):
			continue
		var row: Dictionary = item
		if str(row.get("who", "")) == who and str(row.get("action", "")) == action:
			n += 1
	return n


func _has_who(p: Object, who: String) -> bool:
	for item in _pending(p):
		if item is Dictionary and str((item as Dictionary).get("who", "")) == who:
			return true
	return false


func _save_has_ai() -> bool:
	var data: Variant = _pm().call("get_save_data")
	return data is Dictionary and (data as Dictionary).has("ai_production")


func _run() -> void:
	OS.set_environment("EOA_AI_RESEARCH", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	var leader := root.get_node_or_null("LeaderManager")
	if leader != null and leader.has_method("set_player_country_tag"):
		leader.call("set_player_country_tag", PLAYER)
	_tm().set("current_year", 1936)
	_tm().set("current_month", 1)
	_tm().set("current_day", 0)
	_all()
	var script_errors: int = int(_script_log.script_errors) if _script_log != null else -1
	if script_errors != 0:
		_fail("script_errors=%d %s" % [script_errors, " | ".join(_script_log.samples) if _script_log != null else "logger missing"])
	var ok := _failures == 0
	print("HeadlessAiProduction1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, " script_errors=", script_errors, ")")
	print("HeadlessAiProduction1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _all() -> void:
	if _pm() == null or _fm() == null or root.get_node_or_null("GameData") == null:
		_fail("autoloads missing")
		return
	var gd: Node = root.get_node("GameData")
	if not ("design_data" in gd) or gd.design_data == null:
		_fail("design data missing")
		return
	if gd.design_data.get_template(ARMOR) == null or gd.design_data.get_template(FIGHTER) == null:
		_fail("armor or fighter template missing")
		return
	var planner_script: GDScript = _planner_script()
	if planner_script == null or not planner_script.can_instantiate():
		_fail("planner script did not compile")
		return
	_test_math()
	_test_off()
	OS.set_environment("EOA_AI_PRODUCTION", "1")
	if not bool(_pm().call("ai_production_enabled")):
		_fail("switch on was not seen")
		return
	_test_on()
	_test_newest_fighter_role()
	_test_research_completed_replans()
	_test_panzer_iii_to_panzer_iv_low_stock()
	_test_research_retool_60_to_90()
	_test_research_fighter_keeps_infantry()
	_test_researched_design_candidate()
	_test_shipyard_spawn()
	_test_idle_before_retool()
	_test_new_campaign_reset()


func _test_math() -> void:
	var planner_script: GDScript = _planner_script()
	if bool(planner_script.call("retool_gain_beats_loss", 1.0, 1.0, 90.0, 0.0, 0.0)):
		_fail("similar cross-family retool was accepted")
	elif not bool(planner_script.call("retool_gain_beats_loss", 0.05, 1.0, 90.0, 0.0, 0.0)):
		_fail("short donor versus empty target was rejected")
	elif bool(planner_script.call("retool_gain_beats_loss", 0.05, 0.1, 90.0, 0.0, 0.0)):
		_fail("mild target versus donor was accepted")
	else:
		_pass("retool gain rejects a similar switch and a mild one, and accepts a real shortage")
	var a: int = int(planner_script.call("stagger_day", AI))
	var b: int = int(planner_script.call("stagger_day", AI))
	if a != b or a < 1 or a > 28:
		_fail("stagger day %d / %d" % [a, b])
	else:
		_pass("stagger day is stable and inside 1..28")


func _test_newest_fighter_role() -> void:
	var gd: Node = root.get_node("GameData")
	if gd.design_data.get_template(OLD_FIGHTER) == null or gd.design_data.get_template("fra_fighter_1936") == null:
		_fail("fighter obsolescence fixture templates missing")
		return
	var p: Object = _planner_script().new()
	# Headless boot has not completed Biplane Airframes, so unlock the 1918 fighter
	# for FRA the way a campaign that can build it already has.
	var tech_f: Node = root.get_node_or_null("TechnologyManager")
	var fra_state_saved: Dictionary = {}
	var fra_had_state := false
	if tech_f != null and tech_f.get("country_state") is Dictionary:
		var cs: Dictionary = tech_f.get("country_state")
		fra_had_state = cs.has(OTHER)
		var prev_v: Variant = cs.get(OTHER, {})
		if prev_v is Dictionary:
			fra_state_saved = (prev_v as Dictionary).duplicate(true)
		var fra_state: Dictionary = fra_state_saved.duplicate(true)
		var unlocked: Array = []
		var unlocked_v: Variant = fra_state.get("unlocked_unit_designs", [])
		if unlocked_v is Array:
			unlocked = (unlocked_v as Array).duplicate()
		if not "fra_fighter_1918" in unlocked:
			unlocked.append("fra_fighter_1918")
		fra_state["unlocked_unit_designs"] = unlocked
		cs[OTHER] = fra_state
	if not bool(p.call("_nation_design_ok", OTHER, "fra_fighter_1918")) or not bool(p.call("_nation_design_ok", OTHER, "fra_fighter_1936")):
		_fail("both FRA fighter fixture candidates are not legal")
		return
	var fid: int = _make_factory(OTHER, 910801)
	p.set("initial_done", true)
	# Restrict this fixture to the two legal FRA fighters.  This tests newest-role
	# selection without allowing normal discovery to add infantry or other air
	# designs to the comparison.
	var fighter_candidates: Array[String] = ["fra_fighter_1918", "fra_fighter_1936"]
	p.set("debug_candidate_ids", fighter_candidates)
	p.call("debug_set_last_plan_day", OTHER, -1)
	p.call("note_trigger", OTHER, "obsolete_fixture")
	var old_stock_v: Variant = _pm().call("get_country_equipment_stockpile", OTHER)
	_pm().call("set_country_equipment_stockpile", OTHER, {})
	if fid < 0:
		_fail("fighter obsolescence factory fixture failed")
	else:
		p.call("collect_and_plan", _pm())
		var picked: String = ""
		for item in _pending(p):
			if item is Dictionary:
				var row: Dictionary = item
				if str(row.get("who", "")) != OTHER or str(row.get("action", "")) != "assign":
					continue
				var targets_v: Variant = (item as Dictionary).get("targets", {})
				if targets_v is Dictionary:
					if int((targets_v as Dictionary).get("factory_id", -1)) == fid:
						picked = str((targets_v as Dictionary).get("design_id", ""))
		if picked == "fra_fighter_1918":
			_fail("FRA idle factory selected obsolete 1918 fighter")
		elif picked != "fra_fighter_1936":
			_fail("FRA idle factory did not select the newest legal fighter (%s)" % picked)
		else:
			_pass("FRA idle fighter selects fra_fighter_1936, not fra_fighter_1918")
	_pm().call("set_country_equipment_stockpile", OTHER, old_stock_v if old_stock_v is Dictionary else {})
	var fac: Object = _fm().call("get_factory", fid) as Object
	if fac != null:
		fac.set("current_production_design", "")
		fac.set("assigned_lines", [])
	if tech_f != null and tech_f.get("country_state") is Dictionary:
		var cs_restore: Dictionary = tech_f.get("country_state")
		if fra_had_state:
			cs_restore[OTHER] = fra_state_saved
		else:
			cs_restore.erase(OTHER)


func _test_research_completed_replans() -> void:
	var tech: Node = root.get_node_or_null("TechnologyManager")
	var p: Object = _planner_script().new()
	var gd: Node = root.get_node("GameData")
	var template: Object = gd.design_data.get_template(NEWER_ARMOR) as Object
	if tech == null or p == null or template == null:
		_fail("research completion fixture missing")
		return
	var country_state_v: Variant = tech.get("country_state")
	if not (country_state_v is Dictionary):
		_fail("research completion country state missing")
		return
	var country_state: Dictionary = country_state_v
	var old_state: Variant = country_state.get(AI, {})
	var saved_state: Dictionary = old_state.duplicate(true) if old_state is Dictionary else {}
	var state: Dictionary = saved_state.duplicate(true)
	state["unlocked_unit_designs"] = []
	state["completed"] = {}
	country_state[AI] = state
	var old_stock_v: Variant = _pm().call("get_country_equipment_stockpile", AI)
	var old_year: int = int(_tm().get("current_year"))
	var queues: Dictionary = StartingQueues1936.load_doc()
	var countries_v: Variant = queues.get("countries", {})
	var ger_v: Variant = countries_v[AI] if countries_v is Dictionary else {}
	var military: Array = []
	var old_military: Array = []
	if ger_v is Dictionary and (ger_v as Dictionary).get("military", []) is Array:
		military = (ger_v as Dictionary)["military"]
		old_military = military.duplicate(true)
		military.erase(NEWER_ARMOR)
	_tm().set("current_year", 1942)
	var old_tech_year: int = int(tech.call("get_current_year")) if tech.has_method("get_current_year") else 1936
	if tech.has_method("set_current_year"):
		tech.call("set_current_year", 1942)
	_pm().call("set_country_equipment_stockpile", AI, {})
	var fid: int = _make_factory(AI, 910802)
	var line_id := "research_retool_busy"
	var disabled_idle: Array = []
	p.set("initial_done", true)
	p.set("debug_candidate_ids", [])
	p.call("debug_clear_commands")
	if fid >= 0:
		_boot_line(line_id, ARMOR, fid)
	for item in p.call("_factories", _pm(), AI):
		var existing: Object = item as Object
		if existing != null and int(existing.get("factory_id")) != fid and bool(p.call("_is_idle", existing)):
			disabled_idle.append({"factory": existing, "seized": bool(existing.get("is_seized"))})
			existing.set("is_seized", true)
	if fid < 0 or _pm().call("get_line", line_id) == null:
		_fail("research retool fixture failed")
	else:
		_set_elapsed(400)
		_set_days(line_id, 400.0)
		_set_progress(line_id, 0.0)
		p.call("_refresh_snapshot", _pm(), AI, {})
		state["unlocked_unit_designs"] = [NEWER_ARMOR]
		var cats_v: Variant = state.get("unlocked_production_categories", {})
		var cats: Dictionary = cats_v if cats_v is Dictionary else {}
		cats["medium_tank"] = {"min_factory_type": "", "source_tech": "german_armored_ww2"}
		state["unlocked_production_categories"] = cats
		state["completed"] = {"german_armored_ww2": true}
		p.call("debug_set_last_plan_day", AI, -1)
		p.call("note_trigger", AI, "research_completed")
		p.call("collect_and_plan", _pm())
		var target_id: int = -1
		for item in _pending(p):
			if item is Dictionary:
				var row: Dictionary = item
				var targets_v: Variant = row.get("targets", {})
				if str(row.get("who", "")) == AI and str(row.get("action", "")) == "retool" and targets_v is Dictionary and str((targets_v as Dictionary).get("design_id", "")) == NEWER_ARMOR:
					target_id = int((targets_v as Dictionary).get("factory_id", -1))
		if target_id < 0:
			_fail("completed research did not retool a past-hold active line")
		else:
			var applied: int = int(p.call("apply_pending", _pm()))
			if applied < 1 or _design_of(target_id) != NEWER_ARMOR:
				_fail("research retool command was not applied at the tick boundary")
			else:
				_pass("completed research queues and applies a profitable newer-role retool at the tick boundary")
	country_state[AI] = saved_state
	_tm().set("current_year", old_year)
	if tech.has_method("set_current_year"):
		tech.call("set_current_year", old_tech_year)
	_pm().call("set_country_equipment_stockpile", AI, old_stock_v if old_stock_v is Dictionary else {})
	if not old_military.is_empty() and ger_v is Dictionary:
		military.assign(old_military)
	for item in disabled_idle:
		if item is Dictionary:
			var restore_existing: Object = (item as Dictionary).get("factory") as Object
			if restore_existing != null:
				restore_existing.set("is_seized", bool((item as Dictionary).get("seized", false)))
	var fac: Object = _fm().call("get_factory", fid) as Object
	if fac != null:
		fac.set("current_production_design", "")
		fac.set("assigned_lines", [])


func _test_panzer_iii_to_panzer_iv_low_stock() -> void:
	var panzer_old_elapsed: int = _elapsed()
	var tech: Node = root.get_node_or_null("TechnologyManager")
	var p: Object = _planner_script().new()
	var gd: Node = root.get_node("GameData")
	var template: Object = gd.design_data.get_template(NEWER_ARMOR) as Object
	if tech == null or p == null or template == null:
		_fail("research completion fixture missing")
		return
	var country_state_v: Variant = tech.get("country_state")
	if not (country_state_v is Dictionary):
		_fail("research completion country state missing")
		return
	var country_state: Dictionary = country_state_v
	var old_state: Variant = country_state.get(AI, {})
	var saved_state: Dictionary = old_state.duplicate(true) if old_state is Dictionary else {}
	var state: Dictionary = saved_state.duplicate(true)
	state["unlocked_unit_designs"] = []
	state["completed"] = {}
	country_state[AI] = state
	var old_stock_v: Variant = _pm().call("get_country_equipment_stockpile", AI)
	var old_year: int = int(_tm().get("current_year"))
	var queues: Dictionary = StartingQueues1936.load_doc()
	var countries_v: Variant = queues.get("countries", {})
	var ger_v: Variant = countries_v[AI] if countries_v is Dictionary else {}
	var military: Array = []
	var old_military: Array = []
	if ger_v is Dictionary and (ger_v as Dictionary).get("military", []) is Array:
		military = (ger_v as Dictionary)["military"]
		old_military = military.duplicate(true)
		military.erase(NEWER_ARMOR)
	_tm().set("current_year", 1942)
	var old_tech_year: int = int(tech.call("get_current_year")) if tech.has_method("get_current_year") else 1936
	if tech.has_method("set_current_year"):
		tech.call("set_current_year", 1942)
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 2, NEWER_ARMOR: 0})
	var fid: int = _make_factory(AI, 910890)
	var line_id := "panzer_iii_low_stock_busy"
	var disabled_idle: Array = []
	p.set("initial_done", true)
	p.set("debug_candidate_ids", [])
	p.call("debug_clear_commands")
	if fid >= 0:
		_boot_line(line_id, ARMOR, fid)
	for item in p.call("_factories", _pm(), AI):
		var existing: Object = item as Object
		if existing != null and int(existing.get("factory_id")) != fid:
			disabled_idle.append({"factory": existing, "seized": bool(existing.get("is_seized"))})
			existing.set("is_seized", true)
	if fid < 0 or _pm().call("get_line", line_id) == null:
		_fail("research retool fixture failed")
	else:
		_set_elapsed(459)
		_set_days(line_id, 59.0)
		_set_progress(line_id, 0.0)
		p.call("_refresh_snapshot", _pm(), AI, {})
		state["unlocked_unit_designs"] = [NEWER_ARMOR]
		var cats_v: Variant = state.get("unlocked_production_categories", {})
		var cats: Dictionary = cats_v if cats_v is Dictionary else {}
		cats["medium_tank"] = {"min_factory_type": "", "source_tech": "german_armored_ww2"}
		state["unlocked_production_categories"] = cats
		state["completed"] = {"german_armored_ww2": true}
		var old_template: Object = gd.design_data.get_template(ARMOR) as Object
		var old_data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/unit_templates/ger_armor_1936.json"))
		var new_data: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/unit_templates/panzer_iv_h_medium.json"))
		var real_times: bool = false
		if old_template != null and old_data is Dictionary and new_data is Dictionary:
			var old_real: float = float((old_data as Dictionary).get("base_production_days", 0))
			var new_real: float = float((new_data as Dictionary).get("base_production_days", 0))
			real_times = (
				old_real > 1.0 and new_real > old_real
				and is_equal_approx(float(old_template.get("base_production_days")), old_real)
				and is_equal_approx(float(template.get("base_production_days")), new_real)
			)
			print("  [INFO] HeadlessAiProduction1Test: GER low tank stock Panzer III days=", old_real, " Panzer IV H days=", new_real)
		var factory: Object = _fm().call("get_factory", fid) as Object
		var test_line: Object = _pm().call("get_line", line_id) as Object
		var before_projection: Dictionary = p.call("_projection", _pm(), factory, test_line, ARMOR, NEWER_ARMOR)
		p.call("note_trigger", AI, "research_completed")
		p.call("collect_and_plan", _pm())
		var early: bool = not _pending(p).is_empty()
		p.call("debug_clear_commands")
		_set_elapsed(460)
		_set_days(line_id, 60.0)
		p.call("note_trigger", AI, "research_completed")
		p.call("collect_and_plan", _pm())
		var queued: bool = false
		for item in _pending(p):
			if item is Dictionary:
				var row: Dictionary = item
				var targets: Dictionary = row.get("targets", {})
				if str(row.get("who", "")) == AI and str(row.get("action", "")) == "retool" and int(targets.get("factory_id", -1)) == fid and str(targets.get("design_id", "")) == NEWER_ARMOR:
					queued = true
		if not real_times:
			_fail("Panzer III to Panzer IV H fixture does not use the real production times")
		elif early:
			_fail("Panzer III to Panzer IV H ignored the 60-day hold")
		elif not queued:
			_fail("GER with low tank stock did not upgrade Panzer III to Panzer IV H at real production times")
		else:
			_set_elapsed(461)
			var applied: int = int(p.call("apply_pending", _pm()))
			var applied_line: Object = p.call("_line_for", _pm(), factory) as Object
			if applied < 1 or _design_of(fid) != NEWER_ARMOR:
				_fail("Panzer III to Panzer IV H upgrade was not applied")
			elif float(before_projection.get("downtime", 0.0)) <= 0.0 or (not bool(factory.get("is_retooling")) and (applied_line == null or float(applied_line.get("retooling_days_remaining")) <= 0.0)):
				_fail("Panzer III to Panzer IV H upgrade skipped the retooling penalty")
			elif not bool(p.call("hold_blocks", _pm(), AI, fid)):
				_fail("Panzer III to Panzer IV H upgrade did not start a new cooldown")
			else:
				_pass("GER with low tank stock upgrades Panzer III to Panzer IV H at real production times after the hold and pays the retooling penalty")
	_set_elapsed(panzer_old_elapsed)
	country_state[AI] = saved_state
	_tm().set("current_year", old_year)
	if tech.has_method("set_current_year"):
		tech.call("set_current_year", old_tech_year)
	_pm().call("set_country_equipment_stockpile", AI, old_stock_v if old_stock_v is Dictionary else {})
	if not old_military.is_empty() and ger_v is Dictionary:
		military.assign(old_military)
	for item in disabled_idle:
		if item is Dictionary:
			var restore_existing: Object = (item as Dictionary).get("factory") as Object
			if restore_existing != null:
				restore_existing.set("is_seized", bool((item as Dictionary).get("seized", false)))
	var fac: Object = _fm().call("get_factory", fid) as Object
	if fac != null:
		fac.set("current_production_design", "")
		fac.set("assigned_lines", [])


func _test_off() -> void:
	var fac := _make_factory(AI, 910101)
	var line := "off_ger_armor"
	if fac < 0 or not _boot_line(line, ARMOR, fac):
		_fail("off fixture failed")
		return
	var factory: Object = _fm().call("get_factory", fac) as Object
	factory.set("is_retooling", true)
	factory.set("retooling_required", 8.0)
	factory.set("retooling_progress", 0.0)
	OS.unset_environment("EOA_AI_PRODUCTION")
	_assert_off_tick(line, factory, 1, "unset")
	OS.set_environment("EOA_AI_PRODUCTION", "")
	_assert_off_tick(line, factory, 2, "empty")
	OS.set_environment("EOA_AI_PRODUCTION", "0")
	_assert_off_tick(line, factory, 3, "zero")
	_pm().call("apply_save_data", {
		"ai_production": {
			"initial_done": true,
			"commands": [{
				"who": AI,
				"action": "assign",
				"targets": {"factory_id": fac, "design_id": FIGHTER},
			}],
		},
	})
	if _design_of(fac) != ARMOR or _save_has_ai():
		_fail("off load honored ai_production")
	else:
		_pass("off load ignores planner state and writes no save key")


func _assert_off_tick(line_id: String, factory: Object, day: int, label: String) -> void:
	var before := _days(line_id)
	_tick(day)
	var after := _days(line_id)
	if not is_equal_approx(after, before + 1.0):
		_fail("%s tick days %.3f -> %.3f" % [label, before, after])
	elif float(factory.get("retooling_progress")) > 0.001:
		_fail("%s advanced factory retool" % label)
	elif _save_has_ai() or bool(_pm().call("ai_production_enabled")):
		_fail("%s enabled the planner" % label)
	else:
		_pass("switch %s leaves production on the old path" % label)


func _test_on() -> void:
	_tm().set("current_day", 0)
	var p: Object = _planner()
	p.set("initial_done", true)
	var only: Array[String] = [ARMOR]
	p.set("debug_candidate_ids", only)
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 80})
	var idle := _make_factory(AI, 910201)
	var busy := _make_factory(AI, 910202)
	var fra := _make_factory(OTHER, 910203)
	var ita := _make_factory(PLAYER, 910204)
	var busy_line := "on_ger_busy"
	if idle < 0 or busy < 0 or fra < 0 or ita < 0 or not _boot_line(busy_line, ARMOR, busy):
		_fail("on fixture failed")
		return
	_set_elapsed(20)
	p.call("collect_and_plan", _pm())
	p.call("collect_and_plan", _pm())
	if p.call("nation_plan_count", AI) != 0 or _pending(p).size() != 0:
		_fail("planned with no trigger")
	else:
		_pass("no plan without a trigger")
	_tm().set("current_day", int(_planner_script().call("stagger_day", AI)))
	p.call("note_trigger", AI, "manual_a")
	p.call("note_trigger", AI, "manual_b")
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("collect_and_plan", _pm())
	_tm().set("current_day", 0)
	if int(p.call("nation_plan_count", AI)) != 1:
		_fail("triggers did not coalesce into one plan")
	elif int(p.call("nation_plan_count", OTHER)) != 0 or _has_who(p, OTHER) or _has_who(p, PLAYER):
		_fail("another nation or the player was planned")
	elif _count_action(p, AI, "assign") < 1 or _design_of(idle) != "":
		_fail("assign was applied before the tick or not queued")
	else:
		_pass("one nation plans once when several triggers land on the same day")
	var player_fac: Object = _fm().call("get_factory", ita) as Object
	player_fac.set("is_retooling", true)
	player_fac.set("retooling_required", 8.0)
	player_fac.set("retooling_progress", 0.0)
	var ai_retool_id := 910101 * 100 + 1
	var ai_retool: Object = _fm().call("get_factory", ai_retool_id) as Object
	_tick(20)
	if _design_of(idle) != ARMOR:
		_fail("tick did not apply the queued assign (%s)" % _design_of(idle))
	elif not is_equal_approx(_days("line_f%d_%s" % [idle, ARMOR]), 1.0):
		_fail("new line did not receive exactly one production day")
	elif _design_of(ita) != "" or _design_of(fra) != "":
		_fail("player or other nation factory changed")
	elif ai_retool == null or float(ai_retool.get("retooling_progress")) < 0.9:
		_fail("switch-on tick did not advance an AI factory retool timer")
	elif float(player_fac.get("retooling_progress")) > 0.001:
		_fail("player factory retool timer advanced")
	else:
		_pass("command applied on the tick boundary and the new line advanced once")
	var held := _days("line_f%d_%s" % [idle, ARMOR])
	_pm().call("tick_live_calendar_production")
	if not is_equal_approx(_days("line_f%d_%s" % [idle, ARMOR]), held):
		_fail("same-day tick advanced production again")
	else:
		_pass("a second tick on the same day does not advance production")
	_set_elapsed(21)
	_set_guard(20)
	_pm().call("daily_production_tick")
	var after_daily := _days("line_f%d_%s" % [idle, ARMOR])
	_pm().call("daily_production_tick")
	if not is_equal_approx(after_daily, held + 1.0):
		_fail("daily production tick did not advance one day")
	elif not is_equal_approx(_days("line_f%d_%s" % [idle, ARMOR]), after_daily):
		_fail("second daily tick on the same day advanced production")
	else:
		_pass("daily production tick advances once per day")

	_test_retool(p, busy, busy_line)
	_test_holds(p, busy, busy_line)
	_test_ship_hold()
	_test_illegal(p, busy)
	_test_save(p, idle)
	_test_determinism(idle)
	if _design_of(ita) != "":
		_fail("player factory changed by the end")
	else:
		_pass("player factories stayed untouched")


func _test_researched_design_candidate() -> void:
	var gd: Node = root.get_node("GameData")
	var tech: Node = root.get_node_or_null("TechnologyManager")
	var tm: Node = _tm()
	var template: Object = gd.design_data.get_template(RESEARCHED_ARMOR) as Object
	if tech == null or template == null:
		_fail("researched-design fixture missing technology manager or template")
		return
	var queues: Dictionary = StartingQueues1936.load_doc()
	var countries_v: Variant = queues.get("countries", {})
	var ger_v: Variant = countries_v[AI] if countries_v is Dictionary else {}
	if not (ger_v is Dictionary):
		_fail("researched-design fixture missing GER starting queue")
		return
	var ger: Dictionary = ger_v
	var military_v: Variant = ger.get("military", [])
	if not (military_v is Array):
		_fail("researched-design fixture missing GER military queue")
		return
	var military: Array = military_v
	var old_military: Array = military.duplicate(true)
	military.erase(RESEARCHED_ARMOR)
	var country_state_v: Variant = tech.get("country_state")
	if not (country_state_v is Dictionary):
		_fail("researched-design fixture missing technology country state")
		military.assign(old_military)
		return
	var country_state: Dictionary = country_state_v
	var had_state: bool = country_state.has(AI)
	var old_state: Variant = country_state.get(AI, {})
	if old_state is Dictionary:
		old_state = (old_state as Dictionary).duplicate(true)
	if not had_state:
		tech.call("get_country_state", AI)
	var state_v: Variant = country_state.get(AI, {})
	if not (state_v is Dictionary):
		_fail("researched-design fixture could not access GER technology state")
		military.assign(old_military)
		return
	var state: Dictionary = state_v
	state["unlocked_unit_designs"] = []
	state["completed"] = {}
	country_state[AI] = state
	var old_year: int = int(tm.get("current_year"))
	var old_stock_v: Variant = _pm().call("get_country_equipment_stockpile", AI)
	var old_stock: Dictionary = old_stock_v.duplicate(true) if old_stock_v is Dictionary else {}
	tm.set("current_year", 1942)
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 200})
	var busy: int = _make_factory(AI, 910701)
	var idle: int = _make_factory(AI, 910702)
	var line_id: String = "researched_armor_busy"
	var p: Object = _planner_script().new()
	p.set("initial_done", true)
	p.set("debug_candidate_ids", [])
	var applied_factory: Object = null
	var applied_design_before: String = ""
	var applied_lines_before: Array = []
	if busy < 0 or idle < 0 or not _boot_line(line_id, ARMOR, busy):
		_fail("researched-design factory fixture failed")
	else:
		p.call("debug_set_last_plan_day", AI, -1)
		p.call("note_trigger", AI, "researched_design_before_unlock")
		p.call("collect_and_plan", _pm())
		var before: bool = false
		for item in _pending(p):
			if not (item is Dictionary):
				continue
			var before_targets_v: Variant = (item as Dictionary).get("targets", {})
			if before_targets_v is Dictionary and str((before_targets_v as Dictionary).get("design_id", "")) == RESEARCHED_ARMOR:
				before = true
		if before:
			_fail("locked researched armor was selected before the unlock")
		else:
			_pass("locked researched armor is absent before its technology unlock")
		state["unlocked_unit_designs"] = [RESEARCHED_ARMOR]
		state["completed"] = {"german_heavy_tanks_1942": true}
		# Keep real production times. Other available designs have surplus stock,
		# so the idle factory should choose the newly researched armor.
		var surplus: Dictionary = {ARMOR: 200}
		for candidate in p.call("_candidate_ids", _pm(), AI, p.call("_factories", _pm(), AI)):
			if str(candidate) != RESEARCHED_ARMOR:
				surplus[str(candidate)] = 200
		_pm().call("set_country_equipment_stockpile", AI, surplus)
		p.call("debug_clear_commands")
		p.call("debug_set_last_plan_day", AI, -1)
		p.call("note_trigger", AI, "researched_design_unlocked")
		p.call("collect_and_plan", _pm())
		var target_id: int = -1
		for item in _pending(p):
			if not (item is Dictionary):
				continue
			var row: Dictionary = item
			var targets_v: Variant = row.get("targets", {})
			if str(row.get("who", "")) == AI and targets_v is Dictionary and str((targets_v as Dictionary).get("design_id", "")) == RESEARCHED_ARMOR:
				target_id = int((targets_v as Dictionary).get("factory_id", -1))
		if target_id < 0:
			_fail("newly researched same-category armor was not queued")
		else:
			_pass("newly researched same-category armor with zero stock was queued for GER")
			applied_factory = _fm().call("get_factory", target_id) as Object
			if applied_factory != null:
				applied_design_before = str(applied_factory.get("current_production_design"))
				var old_lines_v: Variant = applied_factory.get("assigned_lines")
				if old_lines_v is Array:
					applied_lines_before = (old_lines_v as Array).duplicate(true)
			var applied: int = int(p.call("apply_pending", _pm()))
			if applied < 1 or _design_of(target_id) != RESEARCHED_ARMOR:
				_fail("queued researched armor did not apply at the tick boundary")
			else:
				_pass("researched armor command applied at the tick boundary")
	# Restore all fixture state, including the starting-recipe bypass used above.
	military.assign(old_military)
	_pm().call("set_country_equipment_stockpile", AI, old_stock)
	tm.set("current_year", old_year)
	if had_state and old_state is Dictionary:
		country_state[AI] = old_state
	else:
		country_state.erase(AI)
	var fixture_ids: Array[int] = [busy, idle]
	for fixture_id in fixture_ids:
		if fixture_id < 0:
			continue
		var fixture_factory: Object = _fm().call("get_factory", fixture_id) as Object
		if fixture_factory != null:
			fixture_factory.set("current_production_design", "")
			fixture_factory.set("assigned_lines", [])
			fixture_factory.set("is_retooling", false)
	if applied_factory != null:
		applied_factory.set("current_production_design", applied_design_before)
		applied_factory.set("assigned_lines", applied_lines_before)


func _test_retool(p: Object, busy: int, busy_line: String) -> void:
	var both: Array[String] = [ARMOR, FIGHTER]
	p.set("debug_candidate_ids", both)
	_set_days(busy_line, 200.0)
	_set_progress(busy_line, 500.0)
	_set_elapsed(200)
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 80, FIGHTER: 27})
	p.call("debug_clear_commands")
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("note_trigger", AI, "retool_reject")
	p.call("collect_and_plan", _pm())
	if _count_action(p, AI, "retool") != 0:
		_fail("unprofitable retool was queued")
	else:
		_pass("unprofitable retool was rejected")
	_set_progress(busy_line, 0.0)
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 80, FIGHTER: 0})
	p.call("debug_clear_commands")
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("note_trigger", AI, "retool_accept")
	p.call("collect_and_plan", _pm())
	if _count_action(p, AI, "retool") != 1:
		_fail("profitable retool was not queued (%d)" % _count_action(p, AI, "retool"))
		return
	_pass("profitable retool queued while the factory is past its hold")
	p.call("debug_clear_commands")
	p.call("debug_clear_retools", AI)
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("debug_add_retool", AI, 200, 1936 * 12 + 1)
	p.call("note_trigger", AI, "month_cap")
	p.call("collect_and_plan", _pm())
	if _count_action(p, AI, "retool") != 0:
		_fail("month cap did not hold")
	else:
		_pass("month cap holds")
	p.call("debug_clear_commands")
	p.call("debug_clear_retools", AI)
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("debug_add_retool", AI, 190, 5)
	p.call("debug_add_retool", AI, 191, 5)
	p.call("note_trigger", AI, "narrow_cap")
	p.call("collect_and_plan", _pm())
	if _count_action(p, AI, "retool") != 0:
		_fail("cap of 2 for a small nation did not hold")
	else:
		_pass("a nation with 1-4 lines stops at 2 retools in the year")
	_test_year_cap(p)
	_test_same_family(p, busy, busy_line)


func _test_year_cap(p: Object) -> void:
	var ids: Array[int] = []
	for i in 5:
		var fid := _make_factory(AI, 910301 + i)
		var line := "cap_line_%d" % i
		if fid < 0 or not _boot_line(line, ARMOR, fid):
			_fail("cap fixture %d failed" % i)
			return
		_set_days(line, 400.0)
		_set_progress(line, 0.0)
		ids.append(fid)
	_set_elapsed(400)
	_tm().set("current_month", 6)
	for n in 4:
		p.call("debug_add_retool", AI, 390, 1)
	p.call("debug_clear_commands")
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("note_trigger", AI, "year_cap")
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 200, FIGHTER: 0})
	p.call("collect_and_plan", _pm())
	if _count_action(p, AI, "retool") != 0:
		_fail("year cap did not hold")
	else:
		_pass("year cap holds")
	_tm().set("current_month", 1)
	p.call("debug_clear_commands")
	p.call("debug_queue", AI, "retool", ids[0], FIGHTER)
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("note_trigger", AI, "queued_cap")
	p.call("collect_and_plan", _pm())
	if _count_action(p, AI, "retool") > 1:
		_fail("queued retool was not counted against the cap")
	else:
		_pass("queued retools count against the cap")


func _test_same_family(p: Object, busy: int, busy_line: String) -> void:
	var gd: Node = root.get_node("GameData")
	var armor: Object = gd.design_data.get_template(ARMOR)
	var fighter: Object = gd.design_data.get_template(FIGHTER)
	if armor == null or fighter == null:
		_fail("same-family templates missing")
		return
	var old_armor: String = str(armor.get("design_family"))
	var old_fighter: String = str(fighter.get("design_family"))
	armor.set("design_family", "ai_prod_same_family")
	fighter.set("design_family", "ai_prod_same_family")
	_set_days(busy_line, 400.0)
	_set_progress(busy_line, 0.0)
	_set_elapsed(400)
	var line_v: Variant = _pm().call("get_line", busy_line)
	var old_tool := 45.0
	if line_v != null:
		var st: Variant = line_v.call("get_current_state")
		if st != null:
			old_tool = float(st.get("tooling_efficiency"))
	var rules: Dictionary = {}
	if line_v != null:
		var rules_v: Variant = line_v.get("_rules")
		if rules_v is Dictionary:
			rules = rules_v
	var params_v: Variant = _pm().call(
		"get_retooling_params",
		_pm().call("_retool_group_for_design", ARMOR),
		_pm().call("_retool_group_for_design", FIGHTER),
	)
	var factory_days := 90.0
	if params_v is Dictionary:
		factory_days = float((params_v as Dictionary).get("retool_days", 90.0))
	var calc: Script = load("res://scripts/production/RetoolingCalculator.gd") as Script
	var sim: float = float(calc.call("compute_similarity", armor, fighter, rules))
	var line_days: float = float(calc.call("compute_retooling_days", sim, rules))
	if line_v != null and line_v.has_method("get_layer_retool_multiplier"):
		line_days *= float(line_v.call("get_layer_retool_multiplier"))
	p.call("debug_clear_retools", AI)
	p.call("debug_clear_commands")
	p.call("debug_set_last_plan_day", AI, -1)
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 200, FIGHTER: 0})
	p.call("note_trigger", AI, "same_family")
	p.call("collect_and_plan", _pm())
	var queued_factory := -1
	for item in _pending(p):
		if item is Dictionary and str((item as Dictionary).get("action", "")) == "retool":
			var targets_v: Variant = (item as Dictionary).get("targets", {})
			if targets_v is Dictionary:
				queued_factory = int((targets_v as Dictionary).get("factory_id", -1))
	if _count_action(p, AI, "retool") != 1 or queued_factory != busy:
		_fail("same-family retool was not queued on the held line (%d factory %d)" % [_count_action(p, AI, "retool"), queued_factory])
	else:
		p.call("apply_pending", _pm())
		var fac: Object = _fm().call("get_factory", busy) as Object
		var got_factory := float(fac.get("retooling_required"))
		var got_line := 0.0
		var got_tool := 0.0
		var line_after: Variant = _pm().call("get_line", busy_line)
		if line_after == null:
			var created := "line_f%d_%s" % [busy, FIGHTER]
			line_after = _pm().call("get_line", created)
		if line_after != null:
			got_line = float(line_after.get("retooling_days_remaining"))
			var st_after: Variant = line_after.call("get_current_state")
			if st_after != null:
				got_tool = float(st_after.get("tooling_efficiency"))
		var want_factory := factory_days * 0.70
		var want_line := line_days * 0.70
		var want_tool := old_tool * 0.80
		if not is_equal_approx(got_factory, want_factory):
			_fail("same-family factory time %.3f want %.3f" % [got_factory, want_factory])
		elif not is_equal_approx(got_line, want_line):
			_fail("same-family line time %.3f want %.3f" % [got_line, want_line])
		elif not is_equal_approx(got_tool, want_tool):
			_fail("same-family tooling %.3f want %.3f" % [got_tool, want_tool])
		else:
			_pass("same-family retool keeps 70 percent of the time and 80 percent of the tooling")
	armor.set("design_family", old_armor)
	fighter.set("design_family", old_fighter)


func _set_current_line_days(factory_id: int, days: float) -> void:
	var factory: Object = _fm().call("get_factory", factory_id) as Object
	if factory == null:
		return
	var design := str(factory.get("current_production_design")).strip_edges()
	var ids: Variant = factory.get("assigned_lines")
	if not (ids is Array):
		return
	for lid in ids:
		var line: Variant = _pm().call("get_line", str(lid))
		if line == null:
			continue
		var on_design := str(line.get("design_id")) == design or str(line.get("current_template_id")) == design
		if not on_design:
			continue
		line.set("production_progress", 0.0)
		var st: Variant = line.call("get_current_state")
		if st != null:
			st.set("days_on_design", days)
		return


func _test_holds(p: Object, busy: int, busy_line: String) -> void:
	# The same-family step already applied a retool and stored a later hold.
	# This check is the 59/60 boundary on days spent on the current design.
	p.call("debug_clear_holds", AI)
	_set_elapsed(59)
	_set_current_line_days(busy, 59.0)
	_set_days(busy_line, 59.0)
	_set_progress(busy_line, 0.0)
	if not bool(p.call("hold_blocks", _pm(), AI, busy)):
		_fail("day 59 did not block")
	else:
		_pass("60-day hold blocks on day 59")
	_set_elapsed(60)
	_set_current_line_days(busy, 60.0)
	_set_days(busy_line, 60.0)
	if bool(p.call("hold_blocks", _pm(), AI, busy)):
		_fail("day 60 still blocked")
	else:
		_pass("60-day hold allows on day 60")
	# Apply one legal retool, then prove a following plan cannot flip the same
	# line again while its new hold/retooling cooldown is active.
	# Start the cooldown fixture on a line past either the old or new hold,
	# so the first retool can occur on both revisions.
	_set_elapsed(120)
	_set_current_line_days(busy, 120.0)
	_set_days(busy_line, 120.0)
	p.call("debug_clear_retools", AI)
	p.call("debug_clear_commands")
	p.set("debug_candidate_ids", [ARMOR, FIGHTER])
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 0, FIGHTER: 200})
	var cooldown_factory: Object = _fm().call("get_factory", busy) as Object
	var old_retooling: bool = bool(cooldown_factory.get("is_retooling")) if cooldown_factory != null else false
	var old_retooling_required: float = float(cooldown_factory.get("retooling_required")) if cooldown_factory != null else 0.0
	var old_retooling_progress: float = float(cooldown_factory.get("retooling_progress")) if cooldown_factory != null else 0.0
	var old_current_design: String = str(cooldown_factory.get("current_production_design")) if cooldown_factory != null else ""
	var old_assigned_lines: Array = []
	if cooldown_factory != null and cooldown_factory.get("assigned_lines") is Array:
		old_assigned_lines = (cooldown_factory.get("assigned_lines") as Array).duplicate(true)
	var cooldown_line: Variant = _pm().call("get_line", busy_line)
	var old_retooling_days: float = float(cooldown_line.get("retooling_days_remaining")) if cooldown_line != null else 0.0
	# The first cooldown assertion starts from a settled, past-hold active line;
	# otherwise the prior same-family fixture makes the factory ineligible.
	if cooldown_factory != null:
		cooldown_factory.set("is_retooling", false)
		cooldown_factory.set("retooling_required", 0.0)
		cooldown_factory.set("retooling_progress", 0.0)
	if cooldown_line != null:
		cooldown_line.set("retooling_days_remaining", 0.0)
	var disabled_idle: Array = []
	for item in p.call("_factories", _pm(), AI):
		var idle_factory: Object = item as Object
		if idle_factory != null and bool(p.call("_is_idle", idle_factory)):
			disabled_idle.append({"factory": idle_factory, "seized": bool(idle_factory.get("is_seized"))})
			idle_factory.set("is_seized", true)
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("note_trigger", AI, "cooldown_first")
	p.call("collect_and_plan", _pm())
	var first: int = _count_action(p, AI, "retool")
	if first == 1:
		p.call("apply_pending", _pm())
		p.call("debug_clear_commands")
		p.call("debug_set_last_plan_day", AI, -1)
		p.call("note_trigger", AI, "cooldown_second")
		p.call("collect_and_plan", _pm())
		if _count_action(p, AI, "retool") != 0:
			_fail("line retooled twice inside its cooldown")
		else:
			_pass("a line cannot retool twice inside its cooldown")
	else:
		_fail("cooldown fixture did not queue its first retool")
	for item in disabled_idle:
		if item is Dictionary:
			var restore_idle_factory: Object = (item as Dictionary).get("factory") as Object
			if restore_idle_factory != null:
				restore_idle_factory.set("is_seized", bool((item as Dictionary).get("seized", false)))
	if cooldown_factory != null:
		cooldown_factory.set("is_retooling", old_retooling)
		cooldown_factory.set("retooling_required", old_retooling_required)
		cooldown_factory.set("retooling_progress", old_retooling_progress)
		cooldown_factory.set("current_production_design", old_current_design)
		cooldown_factory.set("assigned_lines", old_assigned_lines)
	if cooldown_line != null:
		cooldown_line.set("retooling_days_remaining", old_retooling_days)


func _test_research_retool_60_to_90() -> void:
	var tech: Node = root.get_node_or_null("TechnologyManager")
	var p: Object = _planner_script().new()
	var gd: Node = root.get_node("GameData")
	var template: Object = gd.design_data.get_template(NEWER_ARMOR) as Object
	if tech == null or p == null or template == null:
		_fail("research completion fixture missing")
		return
	var country_state_v: Variant = tech.get("country_state")
	if not (country_state_v is Dictionary):
		_fail("research completion country state missing")
		return
	var country_state: Dictionary = country_state_v
	var old_state: Variant = country_state.get(AI, {})
	var saved_state: Dictionary = old_state.duplicate(true) if old_state is Dictionary else {}
	var state: Dictionary = saved_state.duplicate(true)
	state["unlocked_unit_designs"] = []
	state["completed"] = {}
	country_state[AI] = state
	var old_stock_v: Variant = _pm().call("get_country_equipment_stockpile", AI)
	var old_year: int = int(_tm().get("current_year"))
	var queues: Dictionary = StartingQueues1936.load_doc()
	var countries_v: Variant = queues.get("countries", {})
	var ger_v: Variant = countries_v[AI] if countries_v is Dictionary else {}
	var military: Array = []
	var old_military: Array = []
	if ger_v is Dictionary and (ger_v as Dictionary).get("military", []) is Array:
		military = (ger_v as Dictionary)["military"]
		old_military = military.duplicate(true)
		military.erase(NEWER_ARMOR)
	var old_elapsed: int = _elapsed()
	var old_month: int = int(_tm().get("current_month"))
	var old_day: int = int(_tm().get("current_day"))
	_tm().set("current_year", 1942)
	var old_tech_year: int = int(tech.call("get_current_year")) if tech.has_method("get_current_year") else 1936
	if tech.has_method("set_current_year"):
		tech.call("set_current_year", 1942)
	_pm().call("set_country_equipment_stockpile", AI, {})
	var fid: int = _make_factory(AI, 910805)
	var line_id := "research_retool_60_busy"
	var disabled_idle: Array = []
	p.set("initial_done", true)
	p.set("debug_candidate_ids", [])
	p.call("debug_clear_commands")
	if fid >= 0:
		_boot_line(line_id, ARMOR, fid)
	for item in p.call("_factories", _pm(), AI):
		var existing: Object = item as Object
		if existing != null and int(existing.get("factory_id")) != fid:
			disabled_idle.append({"factory": existing, "seized": bool(existing.get("is_seized"))})
			existing.set("is_seized", true)
	if fid < 0 or _pm().call("get_line", line_id) == null:
		_fail("research retool fixture failed")
	else:
		_set_elapsed(0)
		_tm().set("current_month", 1)
		_tm().set("current_day", 0)
		_set_days(line_id, 0.0)
		_set_progress(line_id, 0.0)
		# Initial observation; later days detect research through the planner's own diff.
		p.call("collect_and_plan", _pm())
		var queued_day := -1
		var retool_day := -1
		var problems := 0
		for day in range(1, 91):
			_set_elapsed(day)
			_tm().set("current_month", 1 + (day - 1) / 30)
			_tm().set("current_day", 1 + (day - 1) % 30)
			var before := _design_of(fid)
			if not _pending(p).is_empty():
				var own: Array = []
				for pending_item in _pending(p):
					if pending_item is Dictionary:
						var pending_targets: Variant = (pending_item as Dictionary).get("targets", {})
						if pending_targets is Dictionary and int((pending_targets as Dictionary).get("factory_id", -1)) == fid:
							own.append(pending_item)
				p.set("commands", own)
				if not own.is_empty():
					p.call("apply_pending", _pm())
			var after := _design_of(fid)
			if after != before:
				if retool_day >= 0 or after != NEWER_ARMOR or day < 60 or day > 90:
					problems += 1
				if retool_day < 0:
					retool_day = day
			elif retool_day < 0:
				_set_days(line_id, float(day))
				_set_progress(line_id, 0.0)
			_pm().call("set_country_equipment_stockpile", AI, {})
			if day == 60:
				state["unlocked_unit_designs"] = [NEWER_ARMOR]
				var cats_v: Variant = state.get("unlocked_production_categories", {})
				var cats: Dictionary = cats_v if cats_v is Dictionary else {}
				cats["medium_tank"] = {"min_factory_type": "", "source_tech": "german_armored_ww2"}
				state["unlocked_production_categories"] = cats
				state["completed"] = {"german_armored_ww2": true}
			p.call("collect_and_plan", _pm())
			for item in _pending(p):
				if item is Dictionary:
					var row: Dictionary = item
					var targets_v: Variant = row.get("targets", {})
					if str(row.get("who", "")) == AI and str(row.get("action", "")) == "retool" and targets_v is Dictionary:
						var targets: Dictionary = targets_v
						if int(targets.get("factory_id", -1)) == fid:
							if queued_day < 0:
								queued_day = day
							if day < 60 or str(targets.get("design_id", "")) != NEWER_ARMOR:
								problems += 1
		print("  [INFO] HeadlessAiProduction1Test: research day 60, queued day=", queued_day, " applied day=", retool_day)
		if retool_day < 60 or retool_day > 90 or queued_day < 60 or queued_day >= retool_day:
			_fail("research-unlocked better design did not retool between day 60 and day 90 (queued=%d applied=%d design=%s)" % [queued_day, retool_day, _design_of(fid)])
		elif problems > 0:
			_fail("research retool between day 60 and day 90 had unexpected or repeated changes (%d)" % problems)
		else:
			_pass("research-unlocked better design triggers a retool between day 60 and day 90")
	country_state[AI] = saved_state
	_tm().set("current_year", old_year)
	_tm().set("current_month", old_month)
	_tm().set("current_day", old_day)
	_set_elapsed(old_elapsed)
	if tech.has_method("set_current_year"):
		tech.call("set_current_year", old_tech_year)
	_pm().call("set_country_equipment_stockpile", AI, old_stock_v if old_stock_v is Dictionary else {})
	if not old_military.is_empty() and ger_v is Dictionary:
		military.assign(old_military)
	for item in disabled_idle:
		if item is Dictionary:
			var restore_existing: Object = (item as Dictionary).get("factory") as Object
			if restore_existing != null:
				restore_existing.set("is_seized", bool((item as Dictionary).get("seized", false)))
	var fac: Object = _fm().call("get_factory", fid) as Object
	if fac != null:
		fac.set("current_production_design", "")
		fac.set("assigned_lines", [])


func _test_research_fighter_keeps_infantry() -> void:
	var infantry := "infantry_k98_bolt_action"
	var tech: Node = root.get_node_or_null("TechnologyManager")
	var p: Object = _planner_script().new()
	var gd: Node = root.get_node("GameData")
	var template: Object = gd.design_data.get_template(FIGHTER) as Object
	if tech == null or p == null or template == null:
		_fail("research completion fixture missing")
		return
	var country_state_v: Variant = tech.get("country_state")
	if not (country_state_v is Dictionary):
		_fail("research completion country state missing")
		return
	var country_state: Dictionary = country_state_v
	var old_state: Variant = country_state.get(AI, {})
	var saved_state: Dictionary = old_state.duplicate(true) if old_state is Dictionary else {}
	var state: Dictionary = saved_state.duplicate(true)
	state["unlocked_unit_designs"] = []
	state["completed"] = {}
	country_state[AI] = state
	var old_stock_v: Variant = _pm().call("get_country_equipment_stockpile", AI)
	var old_year: int = int(_tm().get("current_year"))
	var queues: Dictionary = StartingQueues1936.load_doc()
	var countries_v: Variant = queues.get("countries", {})
	var ger_v: Variant = countries_v[AI] if countries_v is Dictionary else {}
	var military: Array = []
	var old_military: Array = []
	if ger_v is Dictionary and (ger_v as Dictionary).get("military", []) is Array:
		military = (ger_v as Dictionary)["military"]
		old_military = military.duplicate(true)
		military.erase(FIGHTER)
	var old_elapsed: int = _elapsed()
	var old_month: int = int(_tm().get("current_month"))
	var old_day: int = int(_tm().get("current_day"))
	_tm().set("current_year", 1942)
	var old_tech_year: int = int(tech.call("get_current_year")) if tech.has_method("get_current_year") else 1936
	if tech.has_method("set_current_year"):
		tech.call("set_current_year", 1942)
	_pm().call("set_country_equipment_stockpile", AI, {})
	var fid: int = _make_factory(AI, 910880)
	var line_id := "research_fighter_infantry_busy"
	var disabled_idle: Array = []
	p.set("initial_done", true)
	p.set("debug_candidate_ids", [])
	p.call("debug_clear_commands")
	if fid >= 0:
		_boot_line(line_id, infantry, fid)
	for item in p.call("_factories", _pm(), AI):
		var existing: Object = item as Object
		if existing != null and int(existing.get("factory_id")) != fid:
			disabled_idle.append({"factory": existing, "seized": bool(existing.get("is_seized"))})
			existing.set("is_seized", true)
	if fid < 0 or _pm().call("get_line", line_id) == null:
		_fail("research retool fixture failed")
	else:
		_set_elapsed(120)
		_tm().set("current_month", 5)
		_tm().set("current_day", 1)
		_set_days(line_id, 120.0)
		_set_progress(line_id, 0.0)
		var before_candidates: Array[String] = [infantry]
		p.set("debug_candidate_ids", before_candidates)
		# Match the campaign case: a stockpile makes the old planner treat this
		# line as a donor, while one infantry line still produces less than demand.
		_pm().call("set_country_equipment_stockpile", AI, {infantry: 80, FIGHTER: 0})
		p.call("collect_and_plan", _pm())
		p.call("debug_clear_commands")
		var infantry_template: Object = gd.design_data.get_template(infantry) as Object
		var line: Object = _pm().call("get_line", line_id) as Object
		var daily_output: float = float(line.call("get_effective_daily_rate", line.call("get_output_multiplier"))) / maxf(float(line.call("get_days_per_unit")), 1.0)
		var demand: float = float(p.call("_demand", _pm(), AI, infantry))
		var fighter: Object = template
		var fixture_ok: bool = (
			infantry_template != null
			and str(p.call("_bucket", infantry_template)) == "infantry_equipment"
			and str(p.call("_role", fighter, p.call("_bucket", fighter))) == "air:fighter"
			and daily_output > 0.0 and daily_output < demand
			and not bool(p.call("hold_blocks", _pm(), AI, fid))
		)
		var bad: Array[String] = []
		var unlocked_legal := false
		for step in range(1, 5):
			_set_elapsed(120 + step)
			_tm().set("current_day", 1 + step)
			if step == 1:
				state["unlocked_unit_designs"] = [FIGHTER]
				var cats_v: Variant = state.get("unlocked_production_categories", {})
				var cats: Dictionary = cats_v if cats_v is Dictionary else {}
				cats["fighter"] = {"min_factory_type": "", "source_tech": "german_aircraft"}
				cats["aircraft"] = {"min_factory_type": "", "source_tech": "german_aircraft"}
				state["unlocked_production_categories"] = cats
				var after_candidates: Array[String] = [infantry, FIGHTER]
				p.set("debug_candidate_ids", after_candidates)
				unlocked_legal = bool(p.call("_factory_design_ok", AI, FIGHTER, _fm().call("get_factory", fid)))
			elif step == 3:
				p.call("note_trigger", AI, "monthly")
			if step == 1 or step == 3:
				p.call("collect_and_plan", _pm())
				for item in _pending(p):
					if item is Dictionary:
						var row: Dictionary = item
						var targets: Dictionary = row.get("targets", {})
						if str(row.get("who", "")) == AI and str(row.get("action", "")) == "retool" and int(targets.get("factory_id", -1)) == fid:
							bad.append("step %d queued %s" % [step, str(targets.get("design_id", ""))])
			else:
				var own: Array = []
				for item in _pending(p):
					if item is Dictionary:
						var targets: Dictionary = (item as Dictionary).get("targets", {})
						if int(targets.get("factory_id", -1)) == fid:
							own.append(item)
				p.set("commands", own)
				p.call("apply_pending", _pm())
			if _design_of(fid) != infantry:
				bad.append("step %d producing %s" % [step, _design_of(fid)])
		print("  [INFO] HeadlessAiProduction1Test: fighter research with infantry output=", daily_output, " demand=", demand, " legal=", unlocked_legal, " changes=", bad)
		if not fixture_ok or not unlocked_legal:
			_fail("fighter research infantry fixture invalid (output=%.3f demand=%.3f legal=%s)" % [daily_output, demand, str(unlocked_legal)])
		elif not bad.is_empty():
			_fail("research unlocking a fighter retooled an infantry line while infantry demand was unmet: %s" % str(bad))
		else:
			_pass("research unlocking a fighter keeps an infantry line while infantry demand is unmet")
	country_state[AI] = saved_state
	_tm().set("current_year", old_year)
	_tm().set("current_month", old_month)
	_tm().set("current_day", old_day)
	_set_elapsed(old_elapsed)
	if tech.has_method("set_current_year"):
		tech.call("set_current_year", old_tech_year)
	_pm().call("set_country_equipment_stockpile", AI, old_stock_v if old_stock_v is Dictionary else {})
	if not old_military.is_empty() and ger_v is Dictionary:
		military.assign(old_military)
	for item in disabled_idle:
		if item is Dictionary:
			var restore_existing: Object = (item as Dictionary).get("factory") as Object
			if restore_existing != null:
				restore_existing.set("is_seized", bool((item as Dictionary).get("seized", false)))
	var fac: Object = _fm().call("get_factory", fid) as Object
	if fac != null:
		fac.set("current_production_design", "")
		fac.set("assigned_lines", [])


func _test_ship_hold() -> void:
	if root.get_node("GameData").design_data.get_template(SHIP) == null:
		_fail("ship template missing")
		return
	var fid := _make_factory(AI, 910401, "shipyard")
	var line := "ship_line"
	if fid < 0 or not _boot_line(line, SHIP, fid):
		_fail("ship fixture failed")
		return
	var p: Object = _planner()
	_set_elapsed(179)
	_set_days(line, 179.0)
	_set_progress(line, 0.0)
	if not bool(p.call("hold_blocks", _pm(), AI, fid)):
		_fail("ship day 179 did not block")
	else:
		_pass("180-day ship hold blocks on day 179")
	_set_elapsed(180)
	_set_days(line, 180.0)
	if bool(p.call("hold_blocks", _pm(), AI, fid)):
		_fail("ship day 180 with no hull in progress still blocked")
	else:
		_pass("180-day ship hold allows when no hull is in progress")
	_set_progress(line, 4.0)
	if not bool(p.call("hold_blocks", _pm(), AI, fid)):
		_fail("ship under construction was interruptible")
	else:
		_pass("a ship already under construction is not interrupted")


func _test_illegal(p: Object, busy: int) -> void:
	var before := _design_of(busy)
	p.call("debug_clear_commands")
	p.call("debug_queue", AI, "retool", busy, FOREIGN)
	p.call("debug_queue", AI, "retool", busy, FUTURE)
	p.call("debug_queue", PLAYER, "assign", busy, ARMOR)
	p.call("apply_pending", _pm())
	if _design_of(busy) != before:
		_fail("illegal or player command changed the factory to %s" % _design_of(busy))
	elif not p.call("design_allowed", AI, ARMOR):
		_fail("own current-year design was rejected")
	elif bool(p.call("design_allowed", AI, FOREIGN)) or bool(p.call("design_allowed", AI, FUTURE)):
		_fail("foreign or future design was allowed")
	else:
		_pass("foreign, future, and player commands are dropped")


func _test_save(p: Object, _idle: int) -> void:
	var fresh := _make_factory(AI, 910501)
	if fresh < 0:
		_fail("save fixture failed")
		return
	p.call("debug_clear_commands")
	p.set("initial_done", true)
	p.call("debug_queue", AI, "assign", fresh, FIGHTER)
	var data: Dictionary = _pm().call("get_save_data")
	if not data.has("ai_production"):
		_fail("on save omitted planner state")
		return
	_pm().call("apply_save_data", data)
	if _design_of(fresh) != "":
		_fail("load applied a command")
		return
	_tick(_elapsed() + 1)
	if _design_of(fresh) != FIGHTER:
		_fail("loaded command was not applied on the next tick (%s)" % _design_of(fresh))
	else:
		_pass("save/load keeps planner state and does not apply it during load")


func _test_determinism(idle: int) -> void:
	var script: Script = load("res://scripts/ai/AiProductionPlanner.gd")
	var a: Object = script.new()
	var b: Object = script.new()
	a.set("initial_done", true)
	b.set("initial_done", true)
	var ids: Array[String] = [ARMOR, FIGHTER]
	a.set("debug_candidate_ids", ids)
	b.set("debug_candidate_ids", ids)
	a.call("note_trigger", AI, "det")
	b.call("note_trigger", AI, "det")
	a.call("collect_and_plan", _pm())
	b.call("collect_and_plan", _pm())
	if str(a.call("pending_commands")) != str(b.call("pending_commands")):
		_fail("two planners disagreed")
	else:
		_pass("repeated planning is deterministic")
	if idle < 0:
		_fail("idle id missing")


func _test_shipyard_spawn() -> void:
	var spawner: Node = (load("res://scripts/scenarios/ScenarioFactorySpawner.gd") as Script).new()
	var none: Array[int] = []
	OS.set_environment("EOA_AI_PRODUCTION", "0")
	var off: Array = spawner.call("resolve_shipyard_provinces", "ENG", none, null)
	OS.set_environment("EOA_AI_PRODUCTION", "1")
	var hits := 0
	for tag in ["ENG", "USA", "JAP", "GER", "ITA", "FRA"]:
		var got: Array = spawner.call("resolve_shipyard_provinces", tag, none, null)
		if got.size() > 0:
			hits += 1
	var cze: Array = spawner.call("resolve_shipyard_provinces", "CZE", none, null)
	var zzz: Array = spawner.call("resolve_shipyard_provinces", "ZZZ", none, null)
	OS.set_environment("EOA_AI_PRODUCTION", "0")
	var off_again: Array = spawner.call("resolve_shipyard_provinces", "ENG", none, null)
	OS.set_environment("EOA_AI_PRODUCTION", "1")
	if off.size() != 0 or off_again.size() != 0:
		_fail("null loader returned shipyards with the switch off")
	elif hits < 3 or cze.size() != 0 or zzz.size() != 0:
		_fail("shipyard fallback hits=%d cze=%d zzz=%d" % [hits, cze.size(), zzz.size()])
	else:
		_pass("null-loader shipyards stay empty when off and resolve ports when on")


func _test_idle_before_retool() -> void:
	var p: Object = _planner()
	if p == null:
		_fail("idle-before-retool planner missing")
		return
	var busy := _make_factory(AI, 910601)
	var line := "idle_first_busy"
	if busy < 0 or not _boot_line(line, ARMOR, busy):
		_fail("idle-before-retool fixture failed")
		return
	_set_days(line, 400.0)
	_set_progress(line, 0.0)
	_set_elapsed(400)
	var both: Array[String] = [ARMOR, FIGHTER]
	p.set("debug_candidate_ids", both)
	p.set("initial_done", true)
	p.call("debug_clear_retools", AI)
	p.call("debug_clear_holds", AI)
	p.call("debug_clear_commands")
	_pm().call("set_country_equipment_stockpile", AI, {ARMOR: 200, FIGHTER: 0})
	var idle := _make_factory(AI, 910602)
	if idle < 0:
		_fail("idle-before-retool idle fixture failed")
		return
	p.call("debug_set_last_plan_day", AI, -1)
	p.call("note_trigger", AI, "idle_first")
	p.call("collect_and_plan", _pm())
	var retools := _count_action(p, AI, "retool")
	var assigns := _count_action(p, AI, "assign")
	if retools != 0:
		_fail("retooled while a compatible idle factory existed (retools=%d assigns=%d)" % [retools, assigns])
	elif assigns < 1:
		_fail("idle factory was not queued for assignment")
	else:
		_pass("idle factories are filled before any retool")
	# Leave the idle factory assigned so later checks are not affected.
	p.call("apply_pending", _pm())


func _test_new_campaign_reset() -> void:
	var p: Object = _planner()
	if p == null:
		_fail("new-campaign planner missing")
		return
	p.set("initial_done", true)
	p.set("last_tick_day", 0)
	p.call("debug_add_retool", AI, 10, 1936 * 12 + 1)
	p.call("debug_queue", AI, "assign", 910602 * 100 + 1, FIGHTER)
	if not _pm().has_method("reset_production_day_guard_for_new_campaign"):
		_fail("new-campaign reset missing")
		return
	_pm().call("reset_production_day_guard_for_new_campaign")
	var p2: Object = _planner()
	if bool(p2.get("initial_done")):
		_fail("new campaign kept the previous campaign's startup flag")
	elif int(p2.get("last_tick_day")) != -1:
		_fail("new campaign kept the previous campaign's planner day")
	elif _pending(p2).size() != 0:
		_fail("new campaign kept queued commands from the previous campaign")
	else:
		_pass("a new campaign clears the previous campaign's planner state")
