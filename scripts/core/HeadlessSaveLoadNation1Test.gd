extends SceneTree
## Headless regression test for P0 #18 (Save/Load preserves player nation GER, resources, factories, agents, and all 5 screens).
## Usage:
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessSaveLoadNation1Test.gd

var _failures: int = 0

func _init() -> void:
	call_deferred("_go")

func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessSaveLoadNation1Test: ", msg)

func _pass(msg: String) -> void:
	print("  [PASS] HeadlessSaveLoadNation1Test: ", msg)

func _go() -> void:
	await process_frame

	var lm: Node = root.get_node_or_null("LeaderManager")
	var sm: Node = root.get_node_or_null("SupplyManager")
	var pm: Node = root.get_node_or_null("ProductionManager")
	var am: Node = root.get_node_or_null("AgentManager")
	var slm: Node = root.get_node_or_null("SaveLoadManager")
	if lm == null or pm == null or am == null or slm == null:
		_fail("missing required autoloads (lm=%s pm=%s am=%s slm=%s)" % [str(lm), str(pm), str(am), str(slm)])
		_finish()
		return

	# Set up GER state: player_tag, resources, agents
	lm.call("set_player_country_tag", "GER")
	if sm != null and "player_tag" in sm:
		sm.set("player_tag", "GER")
	pm.call("set_stockpile", {
		"steel": 420.0,
		"aluminum": 180.0,
		"energy": 350.0,
		"rubber": 95.0,
		"fuel": 260.0,
	})
	var agents_map: Dictionary = am.get("agents") as Dictionary
	if am.has_method("recruit_agent") and (not agents_map.has("GER") or (agents_map["GER"] as Array).is_empty()):
		am.call("recruit_agent", "GER")

	var slot := "_test_saveload_ger_1"
	var save_res: Dictionary = slm.call("save_game_detailed", slot)
	if not bool(save_res.get("ok", false)):
		_fail("save_game_detailed failed: %s" % str(save_res))
		_finish()
		return
	_pass("saved GER state to %s" % slot)

	# Instantiate TopInfoBar and mutate active nation to ITA + zero stockpile
	var bar_ps: PackedScene = load("res://scenes/ui/TopInfoBar.tscn")
	var bar: Node = bar_ps.instantiate() if bar_ps != null else null
	if bar == null:
		_fail("could not instantiate TopInfoBar.tscn")
		_finish()
		return
	bar.set("player_country_tag", "ITA")
	root.add_child(bar)
	await process_frame

	lm.call("set_player_country_tag", "ITA")
	bar.set("player_country_tag", "ITA")
	pm.call("set_stockpile", {"steel": 0.0, "aluminum": 0.0, "energy": 0.0, "rubber": 0.0, "fuel": 0.0})

	# Open TechnologyScreen bound to ITA to verify post-load live refresh
	var tech_ps: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn")
	var tech_scr: Node = tech_ps.instantiate() if tech_ps != null else null
	if tech_scr != null:
		tech_scr.name = "TechnologyScreen"
		tech_scr.set("country_tag", "ITA")
		root.add_child(tech_scr)
	await process_frame

	# Load the GER save
	var load_res: Dictionary = slm.call("load_game_detailed", slot)
	if not bool(load_res.get("ok", false)):
		_fail("load_game_detailed failed: %s" % str(load_res))
	else:
		_pass("loaded GER save from %s" % slot)

	await process_frame
	await process_frame

	var lm_tag := str(lm.call("get_player_country_tag")).strip_edges().to_upper()
	if lm_tag != "GER":
		_fail("LeaderManager.player_country_tag expected GER, got %s" % lm_tag)
	else:
		_pass("LeaderManager restored to GER")

	var bar_tag := str(bar.get("player_country_tag")).strip_edges().to_upper()
	if bar_tag != "GER":
		_fail("TopInfoBar.player_country_tag expected GER, got %s" % bar_tag)
	else:
		_pass("TopInfoBar restored to GER")

	var stock: Dictionary = pm.get("national_stockpile") as Dictionary
	var steel_val := float(stock.get("steel", 0.0))
	if steel_val < 400.0:
		_fail("ProductionManager.national_stockpile.steel expected ~420, got %.1f" % steel_val)
	else:
		_pass("ProductionManager stockpile restored (steel=%.0f)" % steel_val)

	var am_after: Dictionary = am.get("agents") as Dictionary
	var ger_agents: Array = am_after.get("GER", []) as Array
	if ger_agents.is_empty():
		_fail("AgentManager GER agents empty after load")
	else:
		_pass("AgentManager GER agents restored (%d)" % ger_agents.size())

	if tech_scr != null and is_instance_valid(tech_scr):
		var t_tag := str(tech_scr.get("country_tag")).strip_edges().to_upper()
		if t_tag != "GER":
			_fail("open TechnologyScreen expected GER after load, got %s" % t_tag)
		else:
			_pass("open TechnologyScreen refreshed to GER")
		tech_scr.queue_free()

	if slm.has_method("delete_save"):
		slm.call("delete_save", slot)
	bar.queue_free()
	await process_frame
	_finish()

func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessSaveLoadNation1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessSaveLoadNation1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
