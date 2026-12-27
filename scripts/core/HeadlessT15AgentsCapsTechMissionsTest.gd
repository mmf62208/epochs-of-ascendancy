extends SceneTree

## T1-5: Dynamic agent/mission caps, [Foreign]/[Domestic] tagging,
## 1936 era-gating, roster copy fixes, Domestic Technology missions.
##
## Does not load WorldMap / 3520 polygons. Does not edit MapRenderer.gd.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessT15AgentsCapsTechMissionsTest.gd

const SRC_AGENTS := "res://scripts/ui/AgentAssignmentScreen.gd"
const SRC_MGR := "res://scripts/agents/AgentManager.gd"
const SRC_GEN := "res://scripts/agents/AgentGenerator.gd"
const SRC_RENDERER := "res://scripts/map/MapRenderer.gd"
const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 8
const FEMALE_PORTRAIT := "res://assets/graphics/portraits/agents/agent_female.png"

var _failures: int = 0
var _screen: Control = null


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessT15AgentsCapsTechMissionsTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT15AgentsCapsTechMissionsTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT15AgentsCapsTechMissionsTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT15AgentsCapsTechMissionsTest: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _am() -> Node:
	return root.get_node_or_null("AgentManager")


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	_test_source_needles()
	_test_dynamic_caps()
	_test_theater_filter()
	_test_era_gating()
	_test_unique_names_and_portraits()
	_test_domestic_tech_boost()
	await _test_agents_panel_copy()
	_cleanup()


func _test_source_needles() -> void:
	var agents := _read(SRC_AGENTS)
	var mgr := _read(SRC_MGR)
	var gen := _read(SRC_GEN)
	var renderer := _read(SRC_RENDERER)
	if agents.is_empty() or mgr.is_empty() or gen.is_empty():
		_fail("T1-5 source files missing")
		return
	if "Roster %d/%d" not in agents:
		_fail("Agents header missing Roster X/Y")
	else:
		_pass("Agents header shows Roster X/Y")
	if "Active Missions %d/%d" not in agents:
		_fail("Agents header missing Active Missions X/Y")
	else:
		_pass("Agents header shows Active Missions X/Y")
	if "[Foreign]" not in agents or "[Domestic]" not in agents:
		_fail("mission cards missing [Foreign]/[Domestic] tags")
	else:
		_pass("mission cards are tagged [Foreign] or [Domestic]")
	if "secure_research_facilities" not in mgr and "DOMESTIC_TECH_MISSION_IDS" not in mgr:
		_fail("AgentManager missing domestic tech mission ids")
	else:
		_pass("domestic technology missions are wired")
	if "used_names" not in gen:
		_fail("AgentGenerator does not avoid duplicate names")
	else:
		_pass("AgentGenerator tracks used names")
	if "TIER1_NAMES" in renderer or "Roster %d/%d" in renderer:
		_fail("MapRenderer.gd was edited for T1-5")
	else:
		_pass("MapRenderer.gd unedited for T1-5")


func _test_dynamic_caps() -> void:
	var am := _am()
	if am == null:
		_fail("AgentManager missing")
		return
	if am.has_method("clear_all_agents"):
		am.call("clear_all_agents")
	if am.has_method("set_current_year"):
		am.call("set_current_year", 1936)
	if am.has_method("set_intel_agency_level"):
		am.call("set_intel_agency_level", "FRA", 0)
		am.call("set_intel_agency_level", "POL", 0)
	var fra_roster := int(am.call("get_roster_cap", "FRA"))
	var pol_roster := int(am.call("get_roster_cap", "POL"))
	var fra_missions := int(am.call("get_active_mission_cap", "FRA"))
	var pol_missions := int(am.call("get_active_mission_cap", "POL"))
	if fra_roster <= pol_roster:
		_fail("1936 FRA roster cap %d should exceed POL %d" % [fra_roster, pol_roster])
	else:
		_pass("1936 FRA roster cap %d > POL %d" % [fra_roster, pol_roster])
	if fra_missions <= pol_missions:
		_fail("1936 FRA mission cap %d should exceed POL %d" % [fra_missions, pol_missions])
	else:
		_pass("1936 FRA mission cap %d > POL %d" % [fra_missions, pol_missions])
	am.call("set_current_year", 1970)
	var fra_1970 := int(am.call("get_roster_cap", "FRA"))
	if fra_1970 <= fra_roster:
		_fail("1970 FRA roster cap %d should exceed 1936 cap %d" % [fra_1970, fra_roster])
	else:
		_pass("era raises FRA roster cap %d → %d" % [fra_roster, fra_1970])
	am.call("set_current_year", 1936)
	var before_agency := int(am.call("get_roster_cap", "FRA"))
	am.call("upgrade_intel_agency", "FRA")
	var after_agency := int(am.call("get_roster_cap", "FRA"))
	if after_agency <= before_agency:
		_fail("intelligence agency upgrade did not raise roster cap (%d → %d)" % [before_agency, after_agency])
	else:
		_pass("intelligence agency upgrade raises roster cap %d → %d" % [before_agency, after_agency])
	am.call("set_intel_agency_level", "FRA", 0)

	am.call("clear_all_agents")
	var cap := int(am.call("get_roster_cap", "POL"))
	var hired := 0
	while hired < cap + 2:
		var ag: Variant = am.call("recruit_agent", "POL")
		if ag == null:
			break
		hired += 1
	if hired != cap:
		_fail("POL hire stopped at %d, expected roster cap %d" % [hired, cap])
	elif am.call("recruit_agent", "POL") != null:
		_fail("recruit_agent still succeeds at roster cap")
	else:
		_pass("Hire is blocked at roster cap %d/%d" % [hired, cap])

	am.call("clear_all_agents")
	am.call("set_current_year", 1936)
	var fra: Agent = am.call("recruit_agent", "FRA")
	if fra == null:
		_fail("could not hire a FRA agent for mission-cap test")
		return
	_boost_skills(fra)
	var mission_cap := int(am.call("get_active_mission_cap", "FRA"))
	var assigned := 0
	var extras: Array[Agent] = [fra]
	while extras.size() < mission_cap + 1:
		var more: Agent = am.call("recruit_agent", "FRA")
		if more == null:
			break
		_boost_skills(more)
		extras.append(more)
	for agent in extras:
		if assigned >= mission_cap:
			var blocked: bool = not bool(am.call("assign_agent_to_mission", agent.agent_id, "gather_economic_intel", "GER"))
			if not blocked:
				_fail("Assign succeeded past active mission cap")
				return
			_pass("Assign is blocked at active mission cap %d/%d" % [assigned, mission_cap])
			return
		if bool(am.call("assign_agent_to_mission", agent.agent_id, "gather_economic_intel", "GER")):
			assigned += 1
	if assigned < mission_cap:
		_fail("could only assign %d/%d missions" % [assigned, mission_cap])
	else:
		_pass("assigned up to active mission cap %d" % assigned)


func _boost_skills(agent: Agent) -> void:
	if agent == null:
		return
	agent.intelligence = 8
	agent.technology = 8
	agent.influence = 8
	agent.sabotage = 8
	agent.counter_intelligence = 8
	agent.level = 3


func _test_theater_filter() -> void:
	var am := _am()
	if am == null:
		_fail("AgentManager missing")
		return
	am.call("clear_all_agents")
	am.call("set_current_year", 1936)
	var agent: Agent = am.call("recruit_agent", "FRA")
	if agent == null:
		_fail("could not hire FRA agent for theater test")
		return
	_boost_skills(agent)
	var home_ok := bool(am.call("assign_agent_to_mission", agent.agent_id, "secure_research_facilities", "FRA"))
	if not home_ok:
		_fail("Domestic mission refused home target FRA")
		return
	_pass("[Domestic] Secure Research Facilities targets own nation")
	# Reset to available for the negative cases.
	agent.status = "available"
	agent.current_mission_id = ""
	agent.mission_progress = 0.0
	agent.assigned_target_tag = ""
	if bool(am.call("assign_agent_to_mission", agent.agent_id, "secure_research_facilities", "GER")):
		_fail("Domestic mission accepted a foreign target")
		return
	_pass("[Domestic] missions reject foreign targets")
	if bool(am.call("assign_agent_to_mission", agent.agent_id, "gather_economic_intel", "FRA")):
		_fail("Foreign mission accepted home target")
		return
	_pass("[Foreign] missions reject home targets")
	if not bool(am.call("assign_agent_to_mission", agent.agent_id, "gather_economic_intel", "GER")):
		_fail("Foreign mission refused a foreign target")
		return
	_pass("[Foreign] Gather Economic Intelligence targets foreign nations")
	var rows: Array = am.call("get_eligible_missions_for_agent", agent.agent_id, "", "FRA")
	for row_v in rows:
		if typeof(row_v) != TYPE_DICTIONARY:
			continue
		if str((row_v as Dictionary).get("theater", "")) != "domestic":
			_fail("home target listed a non-domestic mission")
			return
	_pass("eligible missions vs home country are Domestic-only")
	var foreign_rows: Array = am.call("get_eligible_missions_for_agent", agent.agent_id, "", "GER")
	for row_v2 in foreign_rows:
		if typeof(row_v2) != TYPE_DICTIONARY:
			continue
		if str((row_v2 as Dictionary).get("theater", "")) != "foreign":
			_fail("foreign target listed a non-foreign mission")
			return
	_pass("eligible missions vs GER are Foreign-only")


func _test_era_gating() -> void:
	var am := _am()
	if am == null:
		_fail("AgentManager missing")
		return
	var y1936: Variant = am.call("list_visible_mission_ids", 1936)
	var blob := _ids_blob(y1936)
	if "balkan_league_intel" in blob:
		_fail("Balkan League Intelligence is visible in 1936")
	else:
		_pass("Balkan League Intelligence hidden in 1936")
	if "fund_secret_space_program" in blob or "steal_space_intel" in blob:
		_fail("Space Program missions are visible in 1936")
	else:
		_pass("Space Program missions hidden in 1936")
	var y1912: Variant = am.call("list_visible_mission_ids", 1912)
	if "balkan_league_intel" not in _ids_blob(y1912):
		_fail("Balkan League Intelligence missing in 1912")
	else:
		_pass("Balkan League Intelligence visible in 1912")
	var y1957: Variant = am.call("list_visible_mission_ids", 1957)
	if "steal_space_intel" not in _ids_blob(y1957) and "fund_secret_space_program" not in _ids_blob(y1957):
		_fail("Space Program missions missing in 1957")
	else:
		_pass("Space Program missions visible in 1957")


func _test_unique_names_and_portraits() -> void:
	var am := _am()
	if am == null:
		_fail("AgentManager missing")
		return
	am.call("clear_all_agents")
	am.call("set_current_year", 1936)
	var names: Dictionary = {}
	var females := 0
	var mismatched := 0
	var i := 0
	while i < 8:
		var agent: Agent = am.call("recruit_agent", "ITA", true)
		if agent == null:
			_fail("ITA recruit returned null at i=%d" % i)
			return
		if names.has(agent.name):
			_fail("duplicate ITA agent name: %s" % agent.name)
			return
		names[agent.name] = true
		if agent.gender == "female":
			females += 1
			var catalog_gender := str(AgentPortraitCatalog.gender_for_path(agent.portrait_path))
			if catalog_gender.is_empty():
				if agent.portrait_path != FEMALE_PORTRAIT:
					mismatched += 1
			elif catalog_gender != "female":
				mismatched += 1
		i += 1
	if mismatched > 0:
		_fail("%d female ITA agents used a non-female portrait" % mismatched)
	else:
		_pass("ITA starting-style roster has unique names; female names use female portraits")
	if females == 0:
		_pass("ITA roster uniqueness holds (no female draw in this seed)")
	else:
		_pass("ITA roster included %d female agents with matching portraits" % females)


func _test_domestic_tech_boost() -> void:
	var am := _am()
	var tm := root.get_node_or_null("TechnologyManager")
	if am == null:
		_fail("AgentManager missing")
		return
	am.call("clear_all_agents")
	am.call("set_current_year", 1936)
	var weak: Agent = am.call("recruit_agent", "FRA", true)
	var strong: Agent = am.call("recruit_agent", "FRA", true)
	if weak == null or strong == null:
		_fail("could not hire FRA agents for tech-mission test")
		return
	weak.intelligence = 2
	weak.technology = 2
	weak.influence = 8
	weak.level = 1
	strong.intelligence = 10
	strong.technology = 10
	strong.influence = 8
	strong.level = 6
	var baseline := 1.0
	if tm != null and tm.has_method("get_daily_rp"):
		baseline = float(tm.call("get_daily_rp", "FRA"))
	if not bool(am.call("assign_agent_to_mission", weak.agent_id, "secure_research_facilities", "FRA")):
		_fail("could not assign Secure Research Facilities")
		return
	var weak_boost := float(am.call("get_research_speed_bonus", "FRA"))
	if weak_boost + 0.0001 < 0.10:
		_fail("active domestic tech boost %.3f is below +10%%" % weak_boost)
		return
	_pass("active Secure Research Facilities grants +%.0f%% research speed" % (weak_boost * 100.0))
	if tm != null and tm.has_method("get_daily_rp"):
		var boosted := float(tm.call("get_daily_rp", "FRA"))
		if boosted + 0.0001 < baseline * 1.10:
			_fail("get_daily_rp %.3f did not apply >= +10%% vs baseline %.3f" % [boosted, baseline])
		else:
			_pass("active research applies the domestic tech speed boost (%.3f → %.3f)" % [baseline, boosted])
	# Swap to the high-stat agent to prove scaling.
	weak.status = "available"
	weak.current_mission_id = ""
	weak.assigned_target_tag = ""
	if not bool(am.call("assign_agent_to_mission", strong.agent_id, "special_projects_talent_recruitment", "FRA")):
		_fail("could not assign Special Projects / Talent Recruitment")
		return
	var strong_boost := float(am.call("get_research_speed_bonus", "FRA"))
	if strong_boost <= weak_boost:
		_fail("high-stat agent boost %.3f did not exceed low-stat %.3f" % [strong_boost, weak_boost])
	else:
		_pass("research boost scales with agent stats (%.3f → %.3f)" % [weak_boost, strong_boost])
	var xp_before := strong.experience
	var lvl_before := strong.level
	if not bool(am.call("resolve_mission_with_tier", strong.agent_id, "critical")):
		_fail("resolve_mission_with_tier failed")
		return
	if strong.experience <= xp_before and strong.level <= lvl_before:
		_fail("critical domestic tech success awarded no agent XP")
	else:
		_pass("critical success awarded agent XP (xp %d→%d, lvl %d→%d)" % [
			xp_before, strong.experience, lvl_before, strong.level
		])
	var done_boost := float(am.call("get_research_speed_bonus", "FRA"))
	if done_boost + 0.0001 < 0.10:
		_fail("completed domestic tech boost %.3f dropped below +10%%" % done_boost)
	else:
		_pass("completed domestic tech mission keeps >= +10%% research speed (%.0f%%)" % (done_boost * 100.0))


func _test_agents_panel_copy() -> void:
	var packed: PackedScene = load("res://scenes/ui/AgentAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("AgentAssignmentScreen.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("AgentAssignmentScreen instantiate failed")
		return
	_screen = inst as Control
	_screen.name = "AgentAssignmentScreen"
	if "country_tag" in _screen:
		_screen.set("country_tag", "ITA")
	root.add_child(_screen)
	await _flush()
	var am := _am()
	if am != null:
		am.call("clear_all_agents")
		am.call("set_current_year", 1936)
		for _i in 3:
			am.call("recruit_agent", "ITA", true)
	if _screen.has_method("refresh_screen"):
		_screen.call("refresh_screen")
	await _flush()
	var roster := _label_text("TotalAgentsLabel")
	var missions := _label_text("OnMissionLabel")
	if not roster.begins_with("Roster ") or "/" not in roster:
		_fail("header Roster label is '%s'" % roster)
	else:
		_pass("header shows %s" % roster)
	if not missions.begins_with("Active Missions ") or "/" not in missions:
		_fail("header Active Missions label is '%s'" % missions)
	else:
		_pass("header shows %s" % missions)
	var host := _screen.find_child("AgentsContent", true, false)
	var blob := _node_text(host)
	if "Available · Available" in blob or "Available  ·  Available" in blob:
		_fail("duplicate Available status: %s" % blob)
	else:
		_pass("roster status is not 'Available · Available'")
	if ".." in blob:
		_fail("double period in roster copy: %s" % blob)
	else:
		_pass("roster copy has no double period")
	var effects := _screen.find_child("NationalEffectsList", true, false) as Control
	if effects == null:
		_fail("NationalEffectsList missing")
	else:
		effects.reset_size()
		await _flush()
		var clipped := false
		for child in effects.get_children():
			if child is Control:
				var c := child as Control
				if c.size.x > effects.size.x + 8.0 and effects.size.x > 0.0:
					clipped = true
		if clipped:
			_fail("National Effects card overflows its column (list %.0f, child wider)" % effects.size.x)
		else:
			_pass("National Effects cards fit the intel column")
	var recruit := _screen.find_child("RecruitButton", true, false) as Button
	if recruit == null:
		_fail("Recruit/Hire button missing")
	else:
		_pass("Hire control present (disabled=%s)" % str(recruit.disabled))


func _ids_blob(raw: Variant) -> String:
	if raw is PackedStringArray:
		return ",".join(raw as PackedStringArray)
	if raw is Array:
		var bits: PackedStringArray = []
		for item in raw as Array:
			bits.append(str(item))
		return ",".join(bits)
	return str(raw)


func _label_text(node_name: String) -> String:
	if _screen == null:
		return ""
	var n := _screen.find_child(node_name, true, false)
	if n is Label:
		return (n as Label).text
	return ""


func _node_text(n: Node) -> String:
	var bits: PackedStringArray = []
	_collect_label_text(n, bits)
	return " ".join(bits)


func _collect_label_text(n: Node, bits: PackedStringArray) -> void:
	if n == null:
		return
	if n is Label:
		bits.append((n as Label).text)
	for child in n.get_children():
		_collect_label_text(child, bits)


func _cleanup() -> void:
	if _screen != null and is_instance_valid(_screen):
		_screen.queue_free()
		_screen = null
	var am := _am()
	if am != null and am.has_method("clear_all_agents"):
		am.call("clear_all_agents")
		if am.has_method("set_current_year"):
			am.call("set_current_year", 1936)
