extends SceneTree

## AI-RESEARCH-1. EOA_AI_RESEARCH defaults off. On: day-0 fill, next-tick refill,
## mutual exclusion, player slots untouched, deterministic picks, save/load.
## Autoloads are taken from the tree. A fresh -s script does not resolve those names.
##
##   XDG_DATA_HOME=... XDG_CONFIG_HOME=... XDG_CACHE_HOME=... TMPDIR=... \
##     env -u DISPLAY -u WAYLAND_DISPLAY \
##     flock ~/eoa-tmp/ship_engine.lock \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessAiResearch1Test.gd

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessAiResearch1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessAiResearch1Test: ", msg)


func _tech() -> Node:
	return root.get_node("TechnologyManager")


func _time() -> Node:
	return root.get_node("TimeManager")


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	await _all()
	_finish(t0)


func _all() -> void:
	var tech := _tech()
	var clock := _time()
	var leader := root.get_node("LeaderManager")
	OS.set_environment("EOA_AI_RESEARCH", "")
	OS.set_environment("EOA_AI_STALL_FIX", "")
	leader.call("set_player_country_tag", "ITA")
	clock.set("scenario_start_year", 1936)
	tech.call("set_current_year", 1936)
	await tech.call("apply_scenario_starting_tech", "world_accurate", ["GER", "ITA"], 1936)
	if not _active_ids("GER").is_empty() or not _active_ids("ITA").is_empty():
		_fail("switch off started research GER=%s ITA=%s" % [_csv("GER"), _csv("ITA")])
	else:
		_pass("switch off leaves slots empty after starting tech")
	_set_elapsed(1)
	tech.call("tick_daily_research")
	if not _active_ids("GER").is_empty() or not _active_ids("ITA").is_empty():
		_fail("switch off tick filled slots")
	else:
		_pass("switch off tick does not fill")
	if not _save_keys_ok():
		_fail("save keys changed with switch off: %s" % str(_save_data().keys()))
	else:
		_pass("switch off adds no save fields")

	OS.set_environment("EOA_AI_RESEARCH", "1")
	await tech.call("apply_scenario_starting_tech", "world_accurate", ["GER", "ITA"], 1936)
	var slots := int(tech.call("get_research_slots_max", "GER"))
	var day0 := _active_ids("GER")
	if day0.size() != slots:
		_fail("day-0 GER filled %d of %d: %s" % [day0.size(), slots, _csv("GER")])
	elif not _unique(day0):
		_fail("day-0 GER duplicated %s" % _csv("GER"))
	elif not _active_ids("ITA").is_empty():
		_fail("player ITA was filled: %s" % _csv("ITA"))
	else:
		_pass("day-0 fills GER (%d) and skips player ITA" % slots)
		print("HeadlessAiResearch1Test: ger_day0=%s" % ",".join(day0))
	if float(tech.call("get_banked_rp", "GER")) > 0.001:
		_fail("AI GER banked RP")
	else:
		_pass("AI does not bank RP")

	await tech.call("apply_scenario_starting_tech", "world_accurate", ["GER", "ITA"], 1936)
	var day0_again := _active_ids("GER")
	if day0_again != day0:
		_fail("picks differ %s vs %s" % [",".join(day0), ",".join(day0_again)])
	else:
		_pass("day-0 picks are deterministic")

	if day0_again.is_empty():
		_fail("refill skipped; day-0 empty")
		return
	var live: Dictionary = _country_state()["GER"] as Dictionary
	var active: Array = live["active"] as Array
	var finishing: Dictionary = active[0] as Dictionary
	var finished_id := str(finishing.get("tech_id", ""))
	finishing["progress_days"] = float(finishing.get("total_days", 1.0))
	_set_elapsed(2)
	tech.call("tick_daily_research")
	var mid := _active_ids("GER")
	var completed: Dictionary = (_country_state()["GER"] as Dictionary)["completed"] as Dictionary
	if finished_id in mid or not bool(completed.get(finished_id, false)) or mid.size() != slots - 1:
		_fail("completion did not free one slot id=%s mid=%s" % [finished_id, ",".join(mid)])
	else:
		_pass("completion frees a slot without same-tick refill")
	_set_elapsed(3)
	tech.call("tick_daily_research")
	var refilled := _active_ids("GER")
	if refilled.size() != slots or finished_id in refilled or not _unique(refilled):
		_fail("refill got %s" % ",".join(refilled))
	elif not _active_ids("ITA").is_empty():
		_fail("refill touched player")
	else:
		_pass("next tick refills the freed slot")
		print("HeadlessAiResearch1Test: ger_refill=%s" % ",".join(refilled))
	var progress_before := _progress_of(refilled[0] if not refilled.is_empty() else "")
	_set_elapsed(3)
	tech.call("tick_daily_research")
	if not is_equal_approx(_progress_of(refilled[0] if not refilled.is_empty() else ""), progress_before):
		_fail("same-day tick advanced research again")
	else:
		_pass("same-day research tick is guarded")

	var full_save := _save_data()
	if not _save_keys_ok():
		_fail("save keys changed with switch on")
	else:
		_pass("switch on adds no save fields")
	var saved_ids := _active_ids("GER")
	tech.call("reset_for_scenario")
	tech.call("apply_save_data", full_save)
	if _active_ids("GER") != saved_ids or not _active_ids("ITA").is_empty():
		_fail("apply_save_data did not preserve research")
	else:
		_pass("load preserves saved research and does not fill during apply")
	var trimmed: Dictionary = full_save.duplicate(true)
	var countries: Dictionary = trimmed["country_state"] as Dictionary
	var ger_state: Dictionary = (countries["GER"] as Dictionary).duplicate(true)
	var ger_active: Array = (ger_state["active"] as Array).duplicate()
	if ger_active.is_empty():
		_fail("trimmed save had no GER research")
	else:
		ger_active.pop_back()
		ger_state["active"] = ger_active
		countries["GER"] = ger_state
		trimmed["country_state"] = countries
		tech.call("apply_save_data", trimmed)
		if _active_ids("GER").size() != slots - 1:
			_fail("trimmed load size %d" % _active_ids("GER").size())
		else:
			_pass("trimmed load keeps the idle slot idle")
		_set_elapsed(4)
		tech.call("tick_daily_research")
		if _active_ids("GER").size() != slots or not _active_ids("ITA").is_empty():
			_fail("post-load tick GER=%s ITA=%s" % [_csv("GER"), _csv("ITA")])
		else:
			_pass("post-load tick fills only the idle AI slot")

	OS.set_environment("EOA_AI_RESEARCH", "")
	tech.call("apply_save_data", full_save)
	var frozen := _active_ids("GER")
	_set_elapsed(5)
	tech.call("tick_daily_research")
	if _active_ids("GER") != frozen:
		_fail("switch off changed loaded research")
	else:
		_pass("switch off preserves loaded research and does not refill")

	OS.set_environment("EOA_AI_RESEARCH", "1")
	_install_probe_nodes()
	_prepare_tag("POL", 1)
	_set_elapsed(6)
	tech.call("tick_daily_research")
	var peace := _active_ids("POL")
	if peace != ["ai_r_pol_industry"]:
		_fail("peace pick %s" % ",".join(peace))
	else:
		_pass("peace weight prefers POL industry over armor")
	_clear_tag("POL")
	_set_pol_at_war(true)
	_set_elapsed(7)
	tech.call("tick_daily_research")
	var war := _active_ids("POL")
	if war != ["ai_r_pol_armor"]:
		_fail("war pick %s" % ",".join(war))
	else:
		_pass("war reweight prefers POL armor")
	_set_pol_at_war(false)

	_prepare_tag("ZZZ", 2)
	_set_elapsed(8)
	tech.call("tick_daily_research")
	var mutex := _active_ids("ZZZ")
	if mutex != ["ai_r_mutex_a", "ai_r_open"]:
		_fail("mutex pick %s" % ",".join(mutex))
	elif "ai_r_mutex_b" in mutex:
		_fail("both exclusive techs were queued")
	else:
		_pass("mutual exclusion blocks the other active tech")
	if not _active_ids("ITA").is_empty():
		_fail("probe ticks filled the player")
	else:
		_pass("player slots stayed empty")


func _country_state() -> Dictionary:
	return _tech().get("country_state") as Dictionary


func _save_data() -> Dictionary:
	return _tech().call("get_save_data") as Dictionary


func _active_ids(tag: String) -> Array[String]:
	var state: Dictionary = _tech().call("get_country_state", tag)
	var out: Array[String] = []
	for slot_v in state.get("active", []) as Array:
		if typeof(slot_v) != TYPE_DICTIONARY:
			continue
		var tech_id := str((slot_v as Dictionary).get("tech_id", ""))
		if not tech_id.is_empty():
			out.append(tech_id)
	out.sort()
	return out


func _csv(tag: String) -> String:
	return ",".join(_active_ids(tag))


func _unique(ids: Array[String]) -> bool:
	var seen: Dictionary = {}
	for tech_id in ids:
		if seen.has(tech_id):
			return false
		seen[tech_id] = true
	return true


func _save_keys_ok() -> bool:
	var keys: Array = _save_data().keys()
	keys.sort()
	var expect: Array = ["country_state", "current_year", "custom_tech_nodes"]
	expect.sort()
	return str(keys) == str(expect)


func _set_elapsed(day_n: int) -> void:
	_time().set("total_days_elapsed", day_n)


func _progress_of(tech_id: String) -> float:
	if tech_id.is_empty() or not _country_state().has("GER"):
		return -1.0
	var state: Dictionary = _country_state()["GER"] as Dictionary
	for slot_v in state.get("active", []) as Array:
		if typeof(slot_v) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = slot_v as Dictionary
		if str(entry.get("tech_id", "")) == tech_id:
			return float(entry.get("progress_days", 0.0))
	return -1.0


func _prepare_tag(tag: String, slots: int) -> void:
	_tech().call("get_research_slots_max", tag)
	var state: Dictionary = _country_state()[tag] as Dictionary
	state["research_slots"] = slots
	state["active"] = []
	state["completed"] = {}


func _clear_tag(tag: String) -> void:
	if not _country_state().has(tag):
		return
	var state: Dictionary = _country_state()[tag] as Dictionary
	state["active"] = []
	state["completed"] = {}


func _set_pol_at_war(at_war: bool) -> void:
	var wars: Dictionary = {}
	if at_war:
		wars["GER|POL"] = {"a": "GER", "b": "POL"}
	var ps: Dictionary = root.get_node("GameData").get("peace_state")
	ps["campaign_wars"] = {
		"wars": wars,
		"truces": {},
		"log": [],
		"justifies": {},
		"booted": true,
	}


func _install_probe_nodes() -> void:
	var nodes: Dictionary = _tech().get("technology_nodes")
	nodes["ai_r_pol_industry"] = _probe("ai_r_pol_industry", "industry", 10.0, [], ["POL"])
	nodes["ai_r_pol_armor"] = _probe("ai_r_pol_armor", "armor", 10.0, [], ["POL"])
	nodes["ai_r_mutex_a"] = _probe("ai_r_mutex_a", "industry", 10.0, ["ai_r_mutex_b"], ["ZZZ"])
	nodes["ai_r_mutex_b"] = _probe("ai_r_mutex_b", "industry", 10.0, ["ai_r_mutex_a"], ["ZZZ"])
	nodes["ai_r_open"] = _probe("ai_r_open", "industry", 12.0, [], ["ZZZ"])


func _probe(tech_id: String, category: String, cost: float, mutex: Array, nations: Array) -> Dictionary:
	return {
		"id": tech_id,
		"name": tech_id,
		"domain": "industry",
		"tree_id": "ai_research_probe",
		"node_kind": "research",
		"era_min": 1930,
		"era_max": 1955,
		"epoch": "interwar",
		"nation_tags": nations.duplicate(),
		"prerequisites": [],
		"mutually_exclusive_with": mutex.duplicate(),
		"research": {
			"base_cost_days": cost,
			"category": category,
			"ahead_of_time_penalty_per_year": 0.1,
			"repeatable": false,
		},
		"unlocks": [],
	}


func _finish(t0: int) -> void:
	OS.set_environment("EOA_AI_RESEARCH", "")
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessAiResearch1Test: seconds=%.3f" % sec)
	print("HeadlessAiResearch1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessAiResearch1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
