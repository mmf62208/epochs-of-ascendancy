extends SceneTree

## T1-3: persistent milestone alerts, Tech Available/era-gate, Diplomacy 1936 polish.
##
## Does not load WorldMap / 3520 polygons.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessT13AlertsTechDiploTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 8
const SRC_LEADER := "res://scripts/ui/LeaderEventUI.gd"
const SRC_TECH_SCREEN := "res://scripts/ui/TechnologyScreen.gd"
const SRC_TECH_MGR := "res://scripts/technology/TechnologyManager.gd"
const SRC_DIPLO := "res://scripts/ui/DiplomacyView.gd"
const SRC_CHROME := "res://scripts/ui/CampaignWarChrome.gd"
const SRC_AGENTS := "res://scripts/agents/AgentManager.gd"
const SRC_PROD := "res://scripts/autoload/ProductionManager.gd"
const SRC_DOCTRINE := "res://data/technology/trees/land_doctrine.json"
const SRC_TECH_TSCN := "res://scenes/ui/TechnologyScreen.tscn"
const SRC_RENDERER := "res://scripts/map/MapRenderer.gd"
const URANIUM_ID := "uranium_enrichment_1942"
const DEEP_BATTLE_ID := "deep_battle_advanced"

var _failures: int = 0
var _tech_screen: Control = null
var _diplo: Control = null


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessT13AlertsTechDiploTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT13AlertsTechDiploTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT13AlertsTechDiploTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT13AlertsTechDiploTest: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _slice_func(src: String, func_name: String) -> String:
	var needle := "func %s" % func_name
	var i := src.find(needle)
	if i < 0:
		return ""
	var j := src.find("\nfunc ", i + needle.length())
	if j < 0:
		return src.substr(i)
	return src.substr(i, j - i)


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _n(name: String) -> Variant:
	return root.get_node_or_null(name)


func _leui() -> Node:
	return root.get_node_or_null("LeaderEventUI")


func _war() -> GDScript:
	return load("res://scripts/core/WarStateDomain.gd") as GDScript


func _chrome() -> GDScript:
	return load("res://scripts/ui/CampaignWarChrome.gd") as GDScript


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	_test_source_needles()
	_test_persistent_alerts()
	_test_tech_era_gate()
	await _test_tech_panel_available_default()
	await _test_diplomacy_1936()
	_cleanup()


func _test_source_needles() -> void:
	var leui := _read(SRC_LEADER)
	var tech := _read(SRC_TECH_SCREEN)
	var tm := _read(SRC_TECH_MGR)
	var dip := _read(SRC_DIPLO)
	var chrome := _read(SRC_CHROME)
	var agents := _read(SRC_AGENTS)
	var prod := _read(SRC_PROD)
	var doctrine := _read(SRC_DOCTRINE)
	var tscn := _read(SRC_TECH_TSCN)
	var renderer := _read(SRC_RENDERER)
	if leui.is_empty() or tech.is_empty() or dip.is_empty():
		_fail("T1-3 source files missing")
		return
	if "post_persistent_alert" not in leui or "get_persistent_alerts" not in leui:
		_fail("LeaderEventUI missing persistent alert API")
	else:
		_pass("persistent alert queue API is present")
	if "War Goal Ready (expires in" not in leui:
		_fail("LeaderEventUI missing War Goal Ready expiry copy")
	else:
		_pass("War Goal Ready expiry copy lives on persistent alerts")
	if "post_persistent_alert" not in chrome:
		_fail("CampaignWarChrome does not post a persistent War Goal Ready alert")
	else:
		_pass("War Goal Ready posts a persistent alert")
	if "research_complete" not in tm or "post_persistent_alert" not in tm:
		_fail("TechnologyManager does not post completed-research persistent alerts")
	else:
		_pass("completed research posts a persistent alert")
	if "agent_op" not in agents or "post_persistent_alert" not in agents:
		_fail("AgentManager does not post resolved-op persistent alerts")
	else:
		_pass("resolved agent ops post a persistent alert")
	if "construction_complete" not in prod and "_post_major_ship_completion_alert" not in prod:
		_fail("ProductionManager missing major ship/construction persistent alerts")
	else:
		_pass("major ship completions post persistent alerts")
	if "_available_only: bool = true" not in tech:
		_fail("TechnologyScreen Available filter does not default ON")
	else:
		_pass("Technology Available filter defaults ON")
	if "button_pressed = true" not in tscn:
		_fail("TechnologyScreen.tscn AvailableFilter is not pressed by default")
	else:
		_pass("AvailableFilter scene default is ON")
	var scroll_fn := _slice_func(tech, "_on_list_scrolled")
	var select_fn := _slice_func(tech, "_flush_deferred_row_select")
	if "refresh_screen" in scroll_fn or "refresh_screen" in select_fn:
		_fail("Tech list still rebuilds on scroll or row select")
	elif "_list_sig" not in tech:
		_fail("Tech list missing signature cache to skip rebuilds")
	else:
		_pass("Tech list does not rebuild on scroll/mouse-move")
	if "_node_era_nation_visible" not in tm or "EPOCH_UNLOCK_YEAR" not in tm:
		_fail("TechnologyManager missing era/nation gate")
	else:
		_pass("Tech era/nation gate is wired")
	if '"nation_tags": ["SOV"]' not in doctrine and '"nation_tags":["SOV"]' not in doctrine:
		_fail("deep_battle_advanced is not nation-locked to SOV")
	else:
		_pass("Deep Battle is nation-locked to SOV")
	if "_diplomacy_space_board_allowed" not in dip:
		_fail("DiplomacyView missing Space Board era gate")
	else:
		_pass("Space Board is era-gated")
	if "style_danger_button" not in dip:
		_fail("DiplomacyView does not style Declare war danger-red")
	else:
		_pass("Declare war uses danger-red styling")
	if "War Goal Ready (expires in" not in dip:
		_fail("Diplomacy country view missing War Goal Ready expiry line")
	else:
		_pass("Diplomacy shows War Goal Ready expiry")
	if "Alliance:" not in dip or "Guarantee:" not in dip or ("Relations:" not in dip and "Relations score:" not in dip):
		_fail("Diplomacy relations overview missing Alliance/Guarantee/Relations")
	else:
		_pass("Diplomacy relations overview lists Alliance, Guarantee, Relations")
	if renderer.is_empty():
		_fail("MapRenderer.gd missing (must remain unedited)")
	else:
		_pass("MapRenderer.gd left in place (T1-3 does not edit it)")


func _test_persistent_alerts() -> void:
	var leui := _leui()
	if leui == null or not leui.has_method("post_persistent_alert"):
		_fail("LeaderEventUI autoload missing persistent alert API")
		return
	leui.call("clear_persistent_alerts")
	var war_id := str(leui.call(
		"post_persistent_alert",
		"war_goal_ready",
		"War Goal Ready",
		leui.call("war_goal_ready_body", "POL"),
		"diplomacy",
		{"tag": "POL"},
	))
	var research_id := str(leui.call(
		"post_persistent_alert",
		"research_complete",
		"Completed Research: Radio I",
		"New production and capabilities are now available.",
		"research",
		{"tag": "USA", "tech_id": "radio_i"},
	))
	var agent_id := str(leui.call(
		"post_persistent_alert",
		"agent_op",
		"Resolved Operation: Infiltrate",
		"success",
		"agents",
		{"tag": "USA", "mission_id": "infiltrate"},
	))
	if war_id.is_empty() or research_id.is_empty() or agent_id.is_empty():
		_fail("post_persistent_alert did not return ids")
		return
	var before := int((leui.call("get_persistent_alerts") as Array).size())
	if before < 3:
		_fail("expected 3 persistent alerts, got %d" % before)
		return
	var i := 0
	while i < 5:
		leui.call("tick_persistent_alerts_for_test")
		i += 1
	var after_ticks := int((leui.call("get_persistent_alerts") as Array).size())
	if after_ticks < 3:
		_fail("persistent alerts auto-expired after day ticks (%d left)" % after_ticks)
		return
	_pass("War Goal / research / agent alerts survive 5 day ticks")
	if not bool(leui.call("dismiss_persistent_alert", research_id)):
		_fail("dismiss_persistent_alert failed")
		return
	var after_dismiss := leui.call("get_persistent_alerts") as Array
	if after_dismiss.size() != after_ticks - 1:
		_fail("dismiss did not remove the research alert")
		return
	if not (leui.call("find_persistent_alert", "research_complete") as Dictionary).is_empty():
		_fail("dismissed research alert is still findable")
		return
	_pass("explicit dismiss removes a persistent alert")
	leui.call("clear_persistent_alerts")
	_test_live_research_and_agent_alerts(leui)
	_test_live_war_goal_alert(leui)


func _test_live_research_and_agent_alerts(leui: Node) -> void:
	var lm: Variant = _n("LeaderManager")
	if lm != null:
		lm.player_country_tag = "USA"
	var tm: Variant = _n("TechnologyManager")
	if tm == null or not tm.has_method("edit_tech_progress"):
		_fail("TechnologyManager.edit_tech_progress missing")
		return
	var ok_complete := bool(tm.call("edit_tech_progress", "USA", "radio_i", 0.0, true))
	if not ok_complete:
		_fail("could not complete radio_i for USA")
		return
	var research := leui.call("find_persistent_alert", "research_complete", "radio_i") as Dictionary
	if research.is_empty():
		research = leui.call("find_persistent_alert", "research_complete") as Dictionary
	if research.is_empty():
		_fail("completing research did not create a persistent alert")
	else:
		_pass("completed research created a persistent alert")
	var am: Variant = _n("AgentManager")
	if am != null and am.has_method("recruit_agent") and am.has_method("_post_resolved_operation_alert"):
		var agent: Variant = am.call("recruit_agent", "USA")
		if agent != null:
			am.call("_post_resolved_operation_alert", agent, "infiltrate", "success")
			var op := leui.call("find_persistent_alert", "agent_op") as Dictionary
			if op.is_empty():
				_fail("resolved agent op did not create a persistent alert")
			else:
				_pass("resolved agent op created a persistent alert")
		else:
			_fail("could not recruit a USA agent for resolved-op alert")
	else:
		_fail("AgentManager missing recruit/_post_resolved_operation_alert")
	leui.call("tick_persistent_alerts_for_test")
	leui.call("tick_persistent_alerts_for_test")
	if (leui.call("find_persistent_alert", "research_complete") as Dictionary).is_empty():
		_fail("live research alert vanished on day tick")
	else:
		_pass("live research alert remains until dismissed")


func _test_live_war_goal_alert(leui: Node) -> void:
	var war := _war()
	if war == null or not bool(war.loop_enabled()):
		_pass("campaign loop inactive — synthetic war-goal alert already covered")
		return
	war.reset_for_test()
	var granted: Dictionary = war.grant_ready_player_justify("POL")
	if not bool(granted.get("ok", false)):
		_fail("grant_ready_player_justify(POL) failed: %s" % str(granted.get("reason", "")))
		return
	var chrome := _chrome()
	if chrome != null:
		chrome._post_ready_notice("POL")
	var row := leui.call("find_persistent_alert", "war_goal_ready", "POL") as Dictionary
	if row.is_empty():
		_fail("War Goal Ready did not post a persistent alert")
		return
	var body := str(row.get("body", ""))
	if "expires in" not in body or "days" not in body:
		_fail("War Goal Ready body missing expiry countdown: %s" % body)
		return
	leui.call("tick_persistent_alerts_for_test")
	leui.call("tick_persistent_alerts_for_test")
	var still := leui.call("find_persistent_alert", "war_goal_ready", "POL") as Dictionary
	if still.is_empty():
		_fail("live War Goal Ready alert vanished on day tick")
		return
	_pass("live War Goal Ready alert remains with expiry countdown")


func _test_tech_era_gate() -> void:
	var tm: Variant = _n("TechnologyManager")
	if tm == null:
		_fail("TechnologyManager autoload missing")
		return
	if tm.has_method("set_current_year"):
		tm.call("set_current_year", 1936)
	tm.call("edit_tech_progress", "ITA", "synthetic_fuel_1917", 0.0, true)
	tm.call("edit_tech_progress", "ITA", "mobile_warfare_study", 0.0, true)
	tm.call("edit_tech_progress", "SOV", "mobile_warfare_study", 0.0, true)
	var ita_u := str(tm.call("get_node_status", "ITA", URANIUM_ID))
	var ita_db := str(tm.call("get_node_status", "ITA", DEEP_BATTLE_ID))
	var sov_db := str(tm.call("get_node_status", "SOV", DEEP_BATTLE_ID))
	if ita_u == "available":
		_fail("1936 Italy can research Uranium Mining (status=%s)" % ita_u)
	else:
		_pass("1936 Italy cannot research Uranium Mining (status=%s)" % ita_u)
	if ita_db == "available":
		_fail("1936 Italy can research Soviet Deep Battle (status=%s)" % ita_db)
	else:
		_pass("1936 Italy cannot research Deep Battle (status=%s)" % ita_db)
	if sov_db != "available" and sov_db != "in_progress":
		_fail("1936 SOV Deep Battle should be available after prereqs (status=%s)" % sov_db)
	else:
		_pass("1936 SOV Deep Battle is researchable after prereqs")
	var data: Variant = tm.call("get_technology_screen_data", "ITA", "all", "", "all", false)
	var entries: Array = []
	if data != null and "research_entries" in data:
		entries = data.research_entries
	var saw_uranium := false
	var saw_deep := false
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = entry as Dictionary
		var tid := str(row.get("tech_id", ""))
		var nm := str(row.get("name", ""))
		if tid == URANIUM_ID or "Uranium Mining" in nm:
			saw_uranium = true
		if tid == DEEP_BATTLE_ID or "Deep Battle" in nm:
			saw_deep = true
	if saw_uranium:
		_fail("1936 Italy tech list still includes Uranium Mining")
	else:
		_pass("1936 Italy tech list hides Uranium Mining")
	if saw_deep:
		_fail("1936 Italy tech list still includes Deep Battle")
	else:
		_pass("1936 Italy tech list hides Deep Battle")


func _test_tech_panel_available_default() -> void:
	var packed: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene
	if packed == null:
		_fail("TechnologyScreen.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("TechnologyScreen instantiate failed")
		return
	_tech_screen = inst as Control
	_tech_screen.name = "TechnologyScreen"
	if "country_tag" in _tech_screen:
		_tech_screen.set("country_tag", "ITA")
	root.add_child(_tech_screen)
	await _flush()
	await _flush()
	var filt := _tech_screen.find_child("AvailableFilter", true, false) as CheckButton
	if filt == null:
		_fail("AvailableFilter missing on TechnologyScreen")
	elif not filt.button_pressed:
		_fail("Available filter is not ON when the Technology panel opens")
	else:
		_pass("Technology panel defaults Available ON")
	if "current_data" in _tech_screen:
		var cd: Variant = _tech_screen.get("current_data")
		var entries: Array = []
		if cd != null and "research_entries" in cd:
			entries = cd.research_entries
		var hidden_ok := true
		for entry in entries:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = entry as Dictionary
			var tid := str(row.get("tech_id", ""))
			var nm := str(row.get("name", ""))
			var st := str(row.get("status", ""))
			if (tid == URANIUM_ID or "Uranium Mining" in nm) and st == "available":
				hidden_ok = false
			if (tid == DEEP_BATTLE_ID or "Deep Battle" in nm) and st == "available":
				hidden_ok = false
		if hidden_ok:
			_pass("open Technology panel does not list Uranium Mining / Deep Battle as researchable for 1936 Italy")
		else:
			_fail("open Technology panel still lists gated techs as available for 1936 Italy")
	_tech_screen.queue_free()
	_tech_screen = null
	await _flush()


func _test_diplomacy_1936() -> void:
	var clock: Variant = _n("TimeManager")
	if clock != null:
		clock.current_year = 1936
	var lm: Variant = _n("LeaderManager")
	if lm != null:
		lm.player_country_tag = "USA"
	var war := _war()
	if war != null and bool(war.loop_enabled()):
		war.reset_for_test()
		war.grant_ready_player_justify("POL")
	var packed: PackedScene = load("res://scenes/ui/DiplomacyView.tscn") as PackedScene
	if packed == null:
		_fail("DiplomacyView.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("DiplomacyView instantiate failed")
		return
	_diplo = inst as Control
	_diplo.name = "DiplomacyView"
	_diplo.set_meta("eoa_focus_country", "POL")
	root.add_child(_diplo)
	await _flush()
	await _flush()
	if _diplo.has_method("focus_country"):
		_diplo.call("focus_country", "POL")
	await _flush()
	var space := _diplo.find_child("SpaceBoardButton", true, false)
	if space != null:
		_fail("Space Board is visible in 1936 Diplomacy")
	else:
		_pass("Space Board is hidden in 1936")
	var blob := _relations_blob(_diplo)
	if "Alliance:" not in blob:
		_fail("Diplomacy country view missing Alliance line")
	elif "Guarantee:" not in blob:
		_fail("Diplomacy country view missing Guarantee line")
	elif "Relations:" not in blob and "Relations score:" not in blob:
		_fail("Diplomacy country view missing Relations line")
	else:
		_pass("Diplomacy country view shows Alliance, Guarantee, Relations")
	if "War Goal Ready (expires in" not in blob or "days" not in blob:
		_fail("Diplomacy missing War Goal Ready (expires in X days): %s" % blob)
	else:
		_pass("Diplomacy shows War Goal Ready (expires in X days)")
	var btn := _diplo.find_child("BtnJustifyWar", true, false) as Button
	if btn == null:
		_fail("BtnJustifyWar missing")
	elif not str(btn.text).begins_with("Declare war"):
		_fail("Declare war button text is %s" % btn.text)
	else:
		var col: Color = btn.get_theme_color("font_color")
		var danger := Color("#ff6666")
		if col.is_equal_approx(danger) or (col.r > 0.8 and col.g < 0.55):
			_pass("Declare war is styled danger red")
		else:
			_fail("Declare war font_color is not danger red (%s)" % str(col))
	_diplo.queue_free()
	_diplo = null
	await _flush()


func _relations_blob(view: Control) -> String:
	var bits: PackedStringArray = PackedStringArray()
	var host := view.find_child("RelationsLines", true, false)
	if host == null:
		host = view
	for child in host.find_children("*", "Label", true, false):
		var lab := child as Label
		if lab != null and not lab.text.is_empty():
			bits.append(lab.text)
	return "\n".join(bits)


func _cleanup() -> void:
	if _tech_screen != null and is_instance_valid(_tech_screen):
		_tech_screen.queue_free()
	if _diplo != null and is_instance_valid(_diplo):
		_diplo.queue_free()
	var leui := _leui()
	if leui != null and leui.has_method("clear_persistent_alerts"):
		leui.call("clear_persistent_alerts")
	var war := _war()
	if war != null:
		war.reset_for_test()
