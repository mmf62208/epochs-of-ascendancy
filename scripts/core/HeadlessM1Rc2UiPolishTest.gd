extends SceneTree

## M1 RC v2 playtest polish: production picker nation/era, idle factories,
## compact list pickers, UI text scale, dead cross-links gone, tech Available
## filter, agents/leaders labels, alliance offer tabs.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessM1Rc2UiPolishTest.gd

var _failures: int = 0


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await process_frame
	await process_frame
	_run()
	await _test_1280_live_layout()
	var ok := _failures == 0
	print("HeadlessM1Rc2UiPolishTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessM1Rc2UiPolishTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessM1Rc2UiPolishTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessM1Rc2UiPolishTest: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _n(name: String) -> Variant:
	return root.get_node_or_null(name)


func _slice_func(src: String, func_name: String) -> String:
	var needle := "func %s" % func_name
	var i := src.find(needle)
	if i < 0:
		return ""
	var j := src.find("\nfunc ", i + needle.length())
	if j < 0:
		return src.substr(i)
	return src.substr(i, j - i)


func _run() -> void:
	_test_source_needles()
	_test_ui_labels()
	_test_starting_pools()
	_test_production_picker()
	_test_idle_factory_api()
	_test_missions()
	_test_cadet_and_agent_names()
	_test_alliance_offers()
	_test_ui_text_scale()
	_test_compact_picker_helper()
	_test_national_assign_and_branch()
	_test_tech_prereqs()
	_test_available_filter_runtime()
	_test_1280_layout_guards()


func _test_source_needles() -> void:
	var tech_tscn := _read("res://scenes/ui/TechnologyScreen.tscn")
	if "OpenAgentsButton" in tech_tscn or "Open Agents" in tech_tscn:
		_fail("TechnologyScreen.tscn still has Open Agents")
	else:
		_pass("Open Agents button removed from Technology screen")
	if "AvailableFilter" not in tech_tscn:
		_fail("TechnologyScreen.tscn missing AvailableFilter")
	else:
		_pass("Technology Available filter is in the scene")
	var agents_tscn := _read("res://scenes/ui/AgentAssignmentScreen.tscn")
	if "OpenTechnologyButton" in agents_tscn or "Open Technology Screen" in agents_tscn:
		_fail("AgentAssignmentScreen.tscn still has Open Technology Screen")
	else:
		_pass("Open Technology Screen button removed from Agents")
	var tech_gd := _read("res://scripts/ui/TechnologyScreen.gd")
	if "open_agents_button" in tech_gd or "_on_open_agents_pressed" in tech_gd:
		_fail("TechnologyScreen.gd still wires Open Agents")
	else:
		_pass("TechnologyScreen.gd has no Open Agents wiring")
	var agents_gd := _read("res://scripts/ui/AgentAssignmentScreen.gd")
	if "open_technology_button" in agents_gd or "_on_open_technology_pressed" in agents_gd:
		_fail("AgentAssignmentScreen.gd still wires Open Technology Screen")
	else:
		_pass("AgentAssignmentScreen.gd has no Open Technology Screen wiring")
	if "user_placed" not in agents_gd:
		_fail("AgentAssignmentScreen.gd does not honor drag placement")
	else:
		_pass("Agents panel skips auto-center after the player drags it")
	var lead_gd := _read("res://scripts/ui/LeaderAssignmentScreen.gd")
	if "is_national" not in lead_gd:
		_fail("LeaderAssignmentScreen missing National Assign hide")
	elif "PANEL_ORIGIN" not in lead_gd or "_pin_inner_full_rect" not in lead_gd:
		_fail("LeaderAssignmentScreen missing full-width 1280 pin")
	else:
		_pass("National Assign hidden; Leaders panel pins full-width at 1280")
	var form_gd := _read("res://scripts/ui/FormationPickerPopup.gd")
	if "_is_air_formation" not in form_gd or "is_admiral" not in form_gd:
		_fail("FormationPickerPopup does not match leader branch to formation")
	else:
		_pass("Formation picker matches leader branch to formation type")
	var dip_gd := _read("res://scripts/ui/DiplomacyView.gd")
	if "get_alliance_offers_display_data" not in dip_gd:
		_fail("DiplomacyView does not merge alliance offers into trade tabs")
	elif "_on_alliance_resolved" not in dip_gd:
		_fail("DiplomacyView does not listen to alliance_resolved")
	else:
		_pass("Diplomacy All/Sent/Received include alliance proposals and listen for outcomes")
	if "configure_list_picker_window" not in _read("res://scripts/ui/RetrowaveTheme.gd"):
		_fail("RetrowaveTheme missing compact list picker sizing")
	else:
		_pass("List pickers use compact hug-to-entry width")
	if '"id": "cyber_enhanced_infantry"' in _read("res://data/unit_templates/ski_troops_division.json"):
		_fail("ski_troops_division still shares cyber_enhanced_infantry id")
	elif "Str %d%%" not in form_gd:
		_fail("Formation picker rows omit strength")
	else:
		_pass("Duplicate cyber_enhanced_infantry ids split; formation rows show strength")


func _test_ui_labels() -> void:
	var ita_name := UiLabels.nation("ITA")
	var usa_name := UiLabels.nation("USA")
	if ita_name.to_upper() == "ITA" or ita_name.length() < 4:
		_fail("UiLabels.nation(ITA) still a raw tag: %s" % ita_name)
	elif usa_name.to_upper() == "USA" or usa_name.length() < 4:
		_fail("UiLabels.nation(USA) still a raw tag: %s" % usa_name)
	else:
		_pass("Nation tags render as human names (%s / %s)" % [ita_name, usa_name])
	if UiLabels.trait_label("saboteur_expert") != "Saboteur Expert":
		_fail("trait saboteur_expert not humanized")
	elif UiLabels.trait_label("infantry_leader") != "Infantry Leader":
		_fail("trait infantry_leader not humanized")
	else:
		_pass("Trait keys render as human labels")
	if UiLabels.category("diplomatic") != "Diplomacy":
		_fail("diplomatic category did not merge to Diplomacy")
	elif UiLabels.canonical_mission_category("diplomatic") != "diplomacy":
		_fail("canonical diplomatic did not become diplomacy")
	else:
		_pass("Diplomacy / Diplomatic mission categories merge")


func _test_starting_pools() -> void:
	if StartingDesignPools.infantry("ITA", 1936) != "infantry_carcano_m91":
		_fail("ITA 1936 infantry pool is %s" % StartingDesignPools.infantry("ITA", 1936))
	elif StartingDesignPools.infantry("ENG", 1936) == "infantry_k98_bolt_action":
		_fail("ENG 1936 infantry pool still Kar98k")
	elif StartingDesignPools.infantry("FRA", 1936) == "infantry_k98_bolt_action":
		_fail("FRA 1936 infantry pool still Kar98k")
	elif StartingDesignPools.infantry("SOV", 1936) == "infantry_k98_bolt_action":
		_fail("SOV 1936 infantry pool still Kar98k")
	elif StartingDesignPools.infantry("JAP", 1936) == "infantry_k98_bolt_action":
		_fail("JAP 1936 infantry pool still Kar98k")
	elif StartingDesignPools.infantry("USA", 1936) != "infantry_m1903_springfield":
		_fail("USA 1936 infantry pool is %s (expected Springfield)" % StartingDesignPools.infantry("USA", 1936))
	elif StartingDesignPools.infantry("USA", 1936) == "infantry_m1_garand":
		_fail("USA 1936 infantry pool still M1 Garand")
	elif StartingDesignPools.infantry("USA", 1942) != "infantry_m1_garand":
		_fail("USA 1942 infantry should restore M1 Garand")
	else:
		_pass("ITA/ENG/FRA/SOV/JAP/USA 1936 infantry pools are national (USA Springfield; Garand 1942)")
	if StartingDesignPools.armor("USA", 1936) == "m4_sherman_medium_tank":
		_fail("USA 1936 armor pool still Sherman")
	elif StartingDesignPools.armor("USA", 1936) != "usa_armor_1936":
		_fail("USA 1936 armor pool is %s" % StartingDesignPools.armor("USA", 1936))
	else:
		_pass("USA 1936 armor is usa_armor_1936")
	if StartingDesignPools.air("USA", 1936) == "p51d_mustang":
		_fail("USA 1936 air pool still P-51")
	else:
		_pass("USA 1936 air is %s" % StartingDesignPools.air("USA", 1936))
	if StartingDesignPools.armor("USA", 1942) != "m4_sherman_medium_tank":
		_fail("USA 1942 armor should restore Sherman")
	else:
		_pass("USA 1942 armor restores Sherman")
	var wa := _read("res://data/scenarios/world_accurate.json")
	if "m4_sherman_medium_tank" in wa:
		_fail("world_accurate.json still seeds M4 Sherman")
	else:
		_pass("world_accurate 1936 OOB does not seed Sherman")


func _flatten_picker(buckets: Dictionary) -> PackedStringArray:
	var out: PackedStringArray = []
	var seen: Dictionary = {}
	var visit: Array = [buckets]
	while not visit.is_empty():
		var cur: Variant = visit.pop_back()
		if cur is Array:
			for item in cur as Array:
				if typeof(item) == TYPE_STRING:
					var sid := str(item)
					if not seen.has(sid):
						seen[sid] = true
						out.append(sid)
				elif item is Dictionary or item is Array:
					visit.append(item)
		elif cur is Dictionary:
			for k in (cur as Dictionary).keys():
				visit.append((cur as Dictionary)[k])
	return out


func _test_production_picker() -> void:
	var dm: Variant = _n("DesignManager")
	var gd: Variant = _n("GameData")
	if dm == null:
		_fail("DesignManager autoload missing")
		return
	if gd == null or gd.get("design_data") == null:
		_fail("GameData.design_data not loaded")
		return
	if int(dm.get_unlock_year("m4_sherman_medium_tank")) < 1942:
		_fail("Sherman unlock_year is %d" % int(dm.get_unlock_year("m4_sherman_medium_tank")))
	else:
		_pass("Sherman unlock year is 1942+")
	if str(dm.get_design_nation_tag("ju87_stuka")) != "GER":
		_fail("Ju 87 nation tag is %s" % str(dm.get_design_nation_tag("ju87_stuka")))
	elif bool(dm.country_may_use_design("ITA", "ju87_stuka")):
		_fail("ITA may_use ju87_stuka")
	elif bool(dm.country_may_use_design("ITA", "m4_sherman_medium_tank")):
		_fail("ITA may_use Sherman")
	elif bool(dm.country_may_use_design("USA", "ju87_stuka")):
		_fail("USA may_use ju87_stuka")
	else:
		_pass("Ju 87 is German and ITA/USA cannot license it at start")
	var ita := _flatten_picker(dm.get_designs_for_picker("ITA"))
	if ita.is_empty():
		_fail("ITA 1936 picker catalog is empty")
		return
	var forbidden_ita: PackedStringArray = [
		"ju87_stuka",
		"ju87b_stuka",
		"m4_sherman_medium_tank",
		"p51d_mustang",
		"p51_mustang_fighter",
		"infantry_k98_bolt_action",
	]
	var leaked: PackedStringArray = []
	for did in forbidden_ita:
		if did in ita:
			leaked.append(did)
	if not leaked.is_empty():
		_fail("ITA 1936 picker leaked %s" % ", ".join(leaked))
	else:
		_pass("ITA 1936 picker hides foreign and out-of-era designs (%d rows)" % ita.size())
	var usa := _flatten_picker(dm.get_designs_for_picker("USA"))
	if usa.is_empty():
		_fail("USA 1936 picker catalog is empty")
		return
	var forbidden_usa: PackedStringArray = [
		"m4_sherman_medium_tank",
		"p51d_mustang",
		"p51_mustang_fighter",
		"ju87_stuka",
		"ju87b_stuka",
	]
	var leaked_usa: PackedStringArray = []
	for did in forbidden_usa:
		if did in usa:
			leaked_usa.append(did)
	if not leaked_usa.is_empty():
		_fail("USA 1936 picker leaked %s" % ", ".join(leaked_usa))
	else:
		_pass("USA 1936 picker hides Sherman/P-51/Ju 87 (%d rows)" % usa.size())


func _test_idle_factory_api() -> void:
	var pm: Variant = _n("ProductionManager")
	if pm == null:
		_fail("ProductionManager missing")
		return
	if not pm.has_method("count_idle_factories_for_design"):
		_fail("count_idle_factories_for_design missing")
	elif not pm.has_method("assign_idle_factories_to_design"):
		_fail("assign_idle_factories_to_design missing")
	else:
		var n := int(pm.count_idle_factories_for_design("ITA", "cv33_tankette"))
		if n < 0:
			_fail("idle factory count negative")
		else:
			_pass("Idle factory bulk-assign API is present")
	if pm.has_method("_bootstrap_design_allowed"):
		if bool(pm._bootstrap_design_allowed("ITA", "infantry_k98_bolt_action")):
			_fail("bootstrap still allows ITA Kar98k")
		elif bool(pm._bootstrap_design_allowed("USA", "m4_sherman_medium_tank")):
			_fail("bootstrap still allows USA Sherman in 1936")
		else:
			_pass("OOB bootstrap refuses ITA Kar98k and USA Sherman")
	var picker := _read("res://scripts/ui/DesignPickerPopup.gd")
	if "Factories (1 + idle)" not in picker or "extra_idle_count" not in picker:
		_fail("Design picker missing multi-idle factory spin")
	else:
		_pass("Design picker can assign extra idle factories")


func _test_missions() -> void:
	var am: Variant = _n("AgentManager")
	if am == null:
		_fail("AgentManager missing")
		return
	var cats: Array = am.get_mission_categories() as Array
	if "diplomatic" in cats:
		_fail("mission categories still list diplomatic separately: %s" % str(cats))
	elif "biotech" in cats:
		_fail("1936 mission categories still show Biotech")
	else:
		_pass("Mission categories merge Diplomacy and hide 1936 Biotech")
	var defs: Dictionary = am.mission_definitions
	var stole := defs.get("steal_genetic_research", {}) as Dictionary
	if int(stole.get("era_min", 0)) < 1970:
		_fail("steal_genetic_research era_min is %s" % str(stole.get("era_min", 0)))
	else:
		_pass("Biotech missions are era-gated to 1970+")
	var dip_count := 0
	for mid in defs.keys():
		var row: Dictionary = defs[mid] as Dictionary
		var cat := UiLabels.canonical_mission_category(str(row.get("category", "")))
		if cat == "diplomacy":
			dip_count += 1
			var desc := str(row.get("description", "")).strip_edges()
			if desc.is_empty() or desc.length() < 12:
				_fail("diplomacy mission %s has no real description" % str(mid))
				return
	if dip_count <= 0:
		_fail("no diplomacy missions found")
	else:
		_pass("Diplomacy missions have real descriptions")


func _test_cadet_and_agent_names() -> void:
	var lm: Variant = _n("LeaderManager")
	if lm == null:
		_fail("LeaderManager missing")
		return
	seed(19360101)
	var american := ["Rook", "Brooks", "Ramirez", "Whitmore", "Holloway"]
	for i in 12:
		var cadet: Leader = lm.generate_new_leader_from_training("ITA", "general")
		if cadet == null:
			_fail("ITA cadet generate returned null")
			return
		var nm := str(cadet.name)
		for bad in american:
			if bad in nm:
				_fail("ITA cadet name looks American: %s" % nm)
				return
		if cadet.portrait_path.is_empty():
			_fail("ITA cadet missing portrait_path")
			return
	_pass("ITA cadets use Italian names and a fallback portrait")
	for i in 8:
		var agent: Agent = AgentGenerator.generate_agent("ITA", 1936)
		if agent == null:
			_fail("ITA agent generate returned null")
			return
		for bad in american:
			if bad in agent.name:
				_fail("ITA agent name looks American: %s" % agent.name)
				return
		if agent.portrait_path.is_empty():
			_fail("ITA agent missing portrait")
			return
	_pass("ITA agents use Italian names and a valid portrait")


func _test_alliance_offers() -> void:
	var rm: Variant = _n("RelationsManager")
	if rm == null:
		_fail("RelationsManager missing")
		return
	var proposed: Dictionary = rm.propose_alliance("ITA", "GER")
	if not bool(proposed.get("ok", false)):
		_fail("propose_alliance failed: %s" % str(proposed.get("reason", "")))
		return
	var pending: Array = rm.get_alliance_offers_display_data("ITA", "GER")
	var saw_pending := false
	for raw in pending:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		if str((raw as Dictionary).get("status", "")).to_upper() == "PROPOSED":
			saw_pending = true
			break
	if not saw_pending:
		_fail("pending alliance missing from All/Sent/Received display data")
	else:
		_pass("Pending alliance proposal appears in display tabs")
	var declined: Dictionary = rm.decline_alliance("GER", "ITA")
	if not bool(declined.get("ok", false)) and str(declined.get("reason", "")) != "not_found":
		# Some trees return ok=false with a snapshot; still require history.
		pass
	var hist: Array = rm.get_alliance_offers_display_data("ITA", "GER")
	var saw_rejected := false
	for raw2 in hist:
		if typeof(raw2) != TYPE_DICTIONARY:
			continue
		var st := str((raw2 as Dictionary).get("status", "")).to_upper()
		if st in ["REJECTED", "DECLINED"]:
			saw_rejected = true
			break
	if not saw_rejected:
		_fail("rejected alliance did not surface in display data")
	else:
		_pass("Rejected alliance outcome stays visible instead of vanishing")


func _test_ui_text_scale() -> void:
	var before := UiTextScale.get_scale()
	UiTextScale.set_scale(1.2)
	if not is_equal_approx(UiTextScale.get_scale(), 1.2):
		_fail("UiTextScale did not persist 1.2")
	elif UiTextScale.px(10) < 12:
		_fail("UiTextScale.px(10) at 1.2 is %d" % UiTextScale.px(10))
	else:
		_pass("UI Text Size setting scales fonts")
	UiTextScale.set_scale(before)
	var parent := VBoxContainer.new()
	root.add_child(parent)
	var row := UiTextScale.attach_settings_row(parent)
	if row == null or row.get_node_or_null("UiTextScaleSlider") == null:
		_fail("UI Text Size settings row was not created")
	else:
		_pass("Settings can host a UI Text Size slider")
	parent.queue_free()


func _test_compact_picker_helper() -> void:
	var win := Window.new()
	root.add_child(win)
	var list := ItemList.new()
	win.add_child(list)
	list.add_item("Assign Italo Balbo to Formation")
	var sz := RetrowaveTheme.configure_list_picker_window(
		win, list, "Assign Italo Balbo to Formation", 8, 360, 320, 420
	)
	if win.min_size.x < 360 or win.min_size.y < 320:
		_fail("list picker min_size %s want >= 360x320" % str(win.min_size))
	elif sz.x < 420:
		_fail("single-column picker default width %d want 420" % sz.x)
	elif sz.x > 900:
		_fail("list picker default width %d is still viewport-wide" % sz.x)
	elif win.unresizable:
		_fail("list picker window is not resizable")
	else:
		_pass("List picker defaults to 420px, min 360×320, resizable")
	var design_sz := RetrowaveTheme.configure_list_picker_window(
		win, list, "Select Production Design", 8, 360, 320, 560
	)
	if design_sz.x < 560:
		_fail("design picker default width %d want 560" % design_sz.x)
	else:
		_pass("Design picker defaults to 560px")
	win.queue_free()


func _test_national_assign_and_branch() -> void:
	var lead := _read("res://scripts/ui/LeaderAssignmentScreen.gd")
	if 'assign_btn.visible = not is_national' not in lead:
		_fail("National leaders still show Assign")
	elif "return \"Fleet\"" not in lead:
		_fail("Assigned admirals still print Army")
	else:
		_pass("Assign is hidden for Status: National; fleet/air status is not Army")
	var form := _read("res://scripts/ui/FormationPickerPopup.gd")
	if "is_admiral and not naval" not in form:
		_fail("Admirals can still be offered land garrisons")
	else:
		_pass("Admirals are not offered for land garrisons")


func _test_tech_prereqs() -> void:
	var tm: Variant = _n("TechnologyManager")
	if tm == null:
		_fail("TechnologyManager missing")
		return
	if not tm.has_method("get_technology_screen_data"):
		_fail("get_technology_screen_data missing")
		return
	var data: TechnologyScreenData = tm.get_technology_screen_data(
		"ITA", "all", "", "all", false
	)
	if data == null:
		_fail("technology screen data is null")
		return
	var entries: Array = data.research_entries
	var saw_prereq := false
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var lines: Variant = (entry as Dictionary).get("prerequisite_lines", [])
		if lines is Array and not (lines as Array).is_empty():
			saw_prereq = true
			break
		if lines is PackedStringArray and (lines as PackedStringArray).size() > 0:
			saw_prereq = true
			break
	if not saw_prereq:
		_fail("technology entries have no prerequisite_lines")
	else:
		_pass("Locked techs carry unlock prerequisite lines")
	var tech_gd := _read("res://scripts/ui/TechnologyScreen.gd")
	if "_available_only" not in tech_gd or "Requires:" not in tech_gd:
		_fail("Technology screen missing Available filter or Requires: row")
	else:
		_pass("Technology Available filter and Requires: rows are wired")


func _test_available_filter_runtime() -> void:
	var data := TechnologyScreenData.new()
	var seed_rows: Array[Dictionary] = [
		{"tech_id": "avail_a", "status": "available", "name": "Avail A"},
		{"tech_id": "lock_b", "status": "locked", "name": "Locked B"},
		{"tech_id": "done_c", "status": "completed", "name": "Done C"},
		{"tech_id": "prog_d", "status": "in_progress", "name": "Prog D"},
		{"tech_id": "comp_e", "status": "compromised", "name": "Comp E"},
	]
	data.research_entries.assign(seed_rows)
	data.available_count = 1
	data.locked_count = 1
	data.completed_count = 1
	data.in_progress_count = 1
	data.compromised_count = 1
	data.filter_available_entries()
	var kept_n := data.research_entries.size()
	var locked_left := false
	for entry in data.research_entries:
		var st := str(entry.get("status", ""))
		if st not in ["available", "in_progress"]:
			locked_left = true
			break
	var tech_gd := _read("res://scripts/ui/TechnologyScreen.gd")
	var wired := (
		"current_data.filter_available_entries()" in tech_gd
		and "_filter_available_entries" in tech_gd
	)
	if kept_n != 2:
		_fail("Available filter kept %d entries, want 2 researchable" % kept_n)
	elif locked_left:
		_fail("Available filter still includes locked/completed techs")
	elif data.available_count != 1 or data.in_progress_count != 1:
		_fail(
			"Available filter counts available=%d in_progress=%d"
			% [data.available_count, data.in_progress_count]
		)
	elif data.locked_count != 0 or data.completed_count != 0 or data.compromised_count != 0:
		_fail("Available filter did not zero locked/completed/compromised counts")
	elif not wired:
		_fail("TechnologyScreen._filter_available_entries does not call typed filter_available_entries")
	else:
		_pass("Available filter keeps 2 researchable techs, excludes locked, typed Array assign ok")


func _test_1280_layout_guards() -> void:
	var picker_gd := _read("res://scripts/ui/DesignPickerPopup.gd")
	if "DEFAULT_WINDOW_SIZE := Vector2i(1120, 640)" not in picker_gd:
		_fail("DesignPickerPopup DEFAULT_WINDOW_SIZE is not 1120x640")
	elif "MIN_LIST_HEIGHT := 260" not in picker_gd:
		_fail("DesignPickerPopup list min height is not 260")
	elif "_info_expanded" not in picker_gd or "_apply_three_band_layout" not in picker_gd:
		_fail("DesignPickerPopup missing collapsed Info/Legend three-band layout")
	elif "_raise_and_center" not in picker_gd or "always_on_top" not in picker_gd:
		_fail("DesignPickerPopup missing raise-to-front on open")
	else:
		var raise_fn := _slice_func(picker_gd, "_raise_and_center")
		var clamp_fn := _slice_func(picker_gd, "_clamp_window_to_viewport")
		if "attach_modal_scrim" in raise_fn or "attach_modal_scrim" in clamp_fn:
			_fail("DesignPickerPopup re-attaches modal scrim in clamp/raise (hides Window)")
		elif "configure_list_picker_window" not in clamp_fn:
			_fail("DesignPickerPopup clamp dropped configure_list_picker_window")
		else:
			_pass("Design picker three-band 1120x640, list min 260, Info/Legend collapsed")
	var agents_gd := _read("res://scripts/ui/AgentAssignmentScreen.gd")
	if "_layout_lists_column" not in agents_gd:
		_fail("AgentAssignmentScreen missing left-column layout split")
	else:
		_pass("Agents roster and Target Countries are stacked non-overlapping sections")
	var lead_gd := _read("res://scripts/ui/LeaderAssignmentScreen.gd")
	var drag_gd := _read("res://scripts/ui/DraggablePanel.gd")
	if "_ensure_resize_grip" not in drag_gd or "_apply_live_size" not in drag_gd:
		_fail("DraggablePanel missing live resize grip")
	elif "PANEL_DESIGN_SIZE := Vector2(1200, 660)" not in lead_gd:
		_fail("LeaderAssignmentScreen is not 1200x660")
	elif "_pin_inner_full_rect" not in lead_gd:
		_fail("LeaderAssignmentScreen missing inner FULL_RECT pin")
	else:
		_pass("Leaders panel 1200x660 with inner FULL_RECT and live resize")


func _test_1280_live_layout() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 800))
	if root != null:
		root.size = Vector2i(1280, 800)
	await process_frame
	await process_frame
	await _assert_design_picker_1280()
	await _assert_leaders_panel_1280()


func _assert_design_picker_1280() -> void:
	var packed: PackedScene = load("res://scenes/ui/DesignPickerPopup.tscn") as PackedScene
	if packed == null:
		_fail("DesignPickerPopup.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Window):
		_fail("DesignPickerPopup instantiate failed")
		return
	var picker: Window = inst as Window
	root.add_child(picker)
	if picker.has_method("_clamp_window_to_viewport"):
		picker.call("_clamp_window_to_viewport")
	if picker.has_method("_apply_three_band_layout"):
		picker.call("_apply_three_band_layout")
	await process_frame
	await process_frame
	var list_scroll: ScrollContainer = picker.get_node_or_null(
		"MarginContainer/VBoxContainer/ListScroll"
	) as ScrollContainer
	var footer: Control = picker.get_node_or_null(
		"MarginContainer/VBoxContainer/HBoxContainer"
	) as Control
	var confirm: Button = picker.get_node_or_null(
		"MarginContainer/VBoxContainer/HBoxContainer/ConfirmButton"
	) as Button
	var idle_spin: SpinBox = null
	if footer != null:
		for child in footer.get_children():
			if child is SpinBox:
				idle_spin = child as SpinBox
				break
	var win_rect := Rect2(Vector2.ZERO, Vector2(picker.size))
	var list_h := 0.0 if list_scroll == null else list_scroll.size.y
	var footer_inside := false
	if footer != null and footer.size.y > 1.0:
		footer_inside = win_rect.encloses(Rect2(footer.global_position, footer.size))
	var confirm_inside := false
	if confirm != null and confirm.size.y > 1.0:
		confirm_inside = win_rect.encloses(Rect2(confirm.global_position, confirm.size))
	var spin_inside := idle_spin == null
	if idle_spin != null and idle_spin.size.y > 1.0:
		spin_inside = win_rect.encloses(Rect2(idle_spin.global_position, idle_spin.size))
	var margin: Control = picker.get_node_or_null("MarginContainer") as Control
	var vbox: Control = picker.get_node_or_null("MarginContainer/VBoxContainer") as Control
	var has_panel_sb := picker.has_theme_stylebox_override("panel")
	var margin_ok := margin != null and margin.size.x > 8.0 and margin.size.y > 8.0
	var vbox_ok := vbox != null and vbox.size.x > 8.0 and vbox.size.y > 8.0
	if picker.size.y > 700:
		_fail("Select Production Design height %d exceeds 700 at 1280x800" % picker.size.y)
	elif list_scroll == null:
		_fail("Select Production Design missing design list ScrollContainer")
	elif list_h < 200.0:
		_fail("Select Production Design list height %.0f want >= 200" % list_h)
	elif not footer_inside or not confirm_inside or not spin_inside:
		_fail("Select Production Design footer (Continue / Factories) is outside the dialog")
	elif not picker.visible or not picker.always_on_top:
		_fail("Select Production Design Window is not visible/always_on_top")
	elif not margin_ok or not vbox_ok:
		_fail("Select Production Design inner Margin/VBox rect is zero (invisible chrome)")
	elif not has_panel_sb:
		_fail("Select Production Design missing panel stylebox")
	else:
		_pass(
			"Select Production Design 1280: h=%d list=%.0f footer inside, visible"
			% [picker.size.y, list_h]
		)
	picker.queue_free()
	await process_frame


func _assert_leaders_panel_1280() -> void:
	# Do not name LeaderAssignmentScreen at parse time in a -s harness.
	var packed: PackedScene = load("res://scenes/ui/LeaderAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("LeaderAssignmentScreen.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("LeaderAssignmentScreen instantiate failed")
		return
	var panel: Control = inst as Control
	panel.name = "LeaderAssignmentScreen"
	root.add_child(panel)
	if panel.has_method("_fit_to_viewport"):
		panel.call("_fit_to_viewport")
	await process_frame
	await process_frame
	var inner: Control = panel.get_node_or_null("MarginContainer") as Control
	if inner == null:
		_fail("LeaderAssignmentScreen missing inner MarginContainer")
		panel.queue_free()
		return
	var inner_min: Vector2 = inner.get_combined_minimum_size()
	var left_off := inner.offset_left if inner is MarginContainer else inner.position.x
	var right_overflow := inner.position.x + maxf(inner.size.x, inner_min.x) - panel.size.x
	if inner_min.x > panel.size.x + 0.5:
		_fail(
			"LeaderAssignmentScreen inner min %.0f > panel %.0f"
			% [inner_min.x, panel.size.x]
		)
	elif left_off < -0.01:
		_fail("LeaderAssignmentScreen inner left offset %.1f is negative" % left_off)
	elif right_overflow > 1.0:
		_fail("LeaderAssignmentScreen inner overflows right by %.1f" % right_overflow)
	else:
		_pass(
			"Leaders 1280: panel=%.0fx%.0f inner_min.x=%.0f no L/R overflow"
			% [panel.size.x, panel.size.y, inner_min.x]
		)
	var spirits: Button = panel.get("_national_spirits_button") as Button
	var min_sz: Vector2 = panel.get_combined_minimum_size()
	if spirits == null:
		_fail("Leaders missing National Spirits button")
	elif spirits.clip_text:
		_fail("National Spirits button clip_text is true (collapses to empty box)")
	elif spirits.size.x < 110.0:
		_fail("National Spirits button width %.0f want >= 110" % spirits.size.x)
	else:
		_pass("National Spirits button clip_text=false width=%.0f" % spirits.size.x)
	if min_sz.y > 520.0:
		_fail("Leaders combined min height %.0f exceeds 520" % min_sz.y)
	else:
		_pass("Leaders combined min height %.0f <= 520" % min_sz.y)
	if panel.has_method("_apply_live_size"):
		panel.set("user_placed", true)
		panel.call("_apply_live_size", Vector2(1100, 560))
		await process_frame
		if absf(panel.size.x - 1100.0) > 2.0 or absf(panel.size.y - 560.0) > 2.0:
			_fail("Leaders resize grip size stuck at %s want 1100x560" % str(panel.size))
		else:
			_pass("Leaders resize grip shrinks panel.size to 1100x560")
	panel.queue_free()
	await process_frame
