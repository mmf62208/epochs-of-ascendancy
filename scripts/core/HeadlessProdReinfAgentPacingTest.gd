extends SceneTree

## Headless verification for:
## 1. Reinforcement core-loop (LeaderManager._organize_required_map + TOE fill across all equipment types + per-nation cap)
## 2. Production & Shipyard polish (daily hull progress + realistic battleship ETA, L3/33 dedup,
##    Idle factory skips RetoolingWarningPopup, active line 1/1 & 0 free lines, majors domestic rifles/artillery/trucks + naval note,
##    Build Shipyard & Convert to Shipyard UI buttons, stale Factory detail clear on filter change)
## 3. DesignPickerPopup hover tooltips (OriginFilter + design rows, high-contrast, unclipped, hide on exit, Background MOUSE_FILTER_STOP)
## 4. Agent mission pacing (daily progress aligned with stated duration_months)

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 5
const TEST_PID_PORT := 889101
const TEST_PID_LAND := 889102

var _failures: int = 0
var _pm: Node = null
var _fm: Node = null
var _dm: Node = null
var _lm: Node = null
var _am: Node = null
var _tm: Node = null
var _mm: Node = null
var _created_factory_ids: Array[int] = []
var _created_line_ids: Array[String] = []
var _created_formation_ids: Array[String] = []
var _test_provinces: Dictionary = {}


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessProdReinfAgentPacingTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessProdReinfAgentPacingTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessProdReinfAgentPacingTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessProdReinfAgentPacingTest: ", msg)


func _flush() -> void:
	for _i in range(FLUSH_FRAMES):
		await process_frame


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	_pm = root.get_node_or_null("ProductionManager")
	_fm = root.get_node_or_null("FactoryManager")
	_dm = root.get_node_or_null("DesignManager")
	_lm = root.get_node_or_null("LeaderManager")
	_am = root.get_node_or_null("AgentManager")
	_tm = root.get_node_or_null("TechnologyManager")
	_mm = root.get_node_or_null("MapManager")

	_test_part1_reinforcement_core_loop()
	_test_part1b_live_design_id_stockpile()
	await _test_part2_production_and_shipyard()
	await _test_part3_design_picker_tooltips()
	_test_part4_agent_mission_pacing()
	_cleanup()


func _make_test_division(fid: String, tag: String, tanks_bat: int = 2) -> Variant:
	var form_scr: GDScript = load("res://scripts/formations/Formation.gd") as GDScript
	var f: Variant = form_scr.new()
	f.formation_id = fid
	f.name = "Test %s" % fid
	f.country_tag = tag
	f.formation_type = "division"
	f.strength = 1.0
	f.is_in_combat = false
	f.is_training = false
	f.stationed_province_id = TEST_PID_LAND
	f.set_meta("mobility", "motorized")
	f.set_meta("armor_element", "medium_tank")
	f.set_meta("support", "artillery")
	f.set_meta("infantry_bns", 4)
	f.set_meta("tank_bns", tanks_bat)
	_lm.formations[fid] = f
	_created_formation_ids.append(fid)
	return f


func _test_part1_reinforcement_core_loop() -> void:
	if _lm == null or _pm == null:
		_fail("Part1: LeaderManager or ProductionManager missing")
		return

	# Create 10 GER divisions + 2 ITA divisions all at strength=1.0 but missing TOE equipment
	var ger_ids: Array[String] = []
	for i in range(10):
		var fid := "prap_ger_div_%d" % i
		_make_test_division(fid, "GER", 1)
		ger_ids.append(fid)
		_pm.set_unit_equipment_stock(fid, {})

	var ita_div: Variant = _make_test_division("prap_ita_arm_0", "ITA", 2)
	var toe: Dictionary = _pm.get_formation_toe(ita_div.formation_id)
	if toe.is_empty():
		_fail("Part1: armored division TOE is empty")
		return

	# Leave ITA division at partial TOE fill (~50-90%) across every TOE equipment key
	var partial: Dictionary = {}
	for k in toe.keys():
		var need := int(toe[k])
		partial[k] = maxi(0, int(floor(float(need) * 0.8)))
		if partial[k] >= need and need > 0:
			partial[k] = need - 1
	_pm.set_unit_equipment_stock(ita_div.formation_id, partial)
	var fill_before := float(_pm.unit_toe_fill_ratio(ita_div.formation_id))
	if fill_before >= 0.99:
		_fail("Part1: setup failed, fill_before=%.3f" % fill_before)
		return

	# Seed generous ITA stockpile across ALL TOE keys
	for k in toe.keys():
		_pm.add_to_country_equipment_stockpile("ITA", str(k), int(toe[k]) * 10)

	var req_map: Dictionary = _lm._organize_required_map()
	if not req_map.has(ita_div.formation_id):
		_fail("Part1: strength=1.0 division with fill=%.2f%% was skipped by _organize_required_map()" % (fill_before * 100.0))
		return
	else:
		_pass("Part1: strength=1.0 division with TOE fill %.1f%% included in _organize_required_map()" % (fill_before * 100.0))

	# Verify ALL missing TOE equipment types are requested (not just infantry_equipment)
	var ita_req: Dictionary = req_map[ita_div.formation_id] as Dictionary
	var missing_keys: PackedStringArray = []
	for k in toe.keys():
		if int(toe[k]) > int(partial.get(k, 0)) and not ita_req.has(k):
			missing_keys.append(str(k))
	if not missing_keys.is_empty():
		_fail("Part1: _organize_required_map omitted missing TOE keys: %s" % ", ".join(missing_keys))
	else:
		_pass("Part1: _organize_required_map requested all missing TOE keys (%s)" % ", ".join(PackedStringArray(toe.keys())))

	# Verify no global 8-division/day worldwide cap (all 10 GER + ITA division present)
	var ger_present := 0
	for gid in ger_ids:
		if req_map.has(gid):
			ger_present += 1
	if ger_present < 10 or not req_map.has(ita_div.formation_id):
		_fail("Part1: global 8-div cap still blocking (ger=%d/10, ita=%s)" % [ger_present, str(req_map.has(ita_div.formation_id))])
	else:
		_pass("Part1: per-nation cap allows 10 GER + ITA divisions in same day tick")

	# Tick daily_reinforcement_tick until ITA armored division reaches 100% TOE fill
	for _d in range(30):
		var rm: Dictionary = _lm._organize_required_map()
		_pm.daily_reinforcement_tick(rm)
		if float(_pm.unit_toe_fill_ratio(ita_div.formation_id)) >= 0.999:
			break
	var fill_after := float(_pm.unit_toe_fill_ratio(ita_div.formation_id))
	if fill_after < 0.999:
		_fail("Part1: ITA armored division stuck at %.1f%% fill after 30 daily ticks" % (fill_after * 100.0))
	else:
		_pass("Part1: ITA armored division reinforced from %.1f%% to %.1f%% across all TOE equipment types" % [fill_before * 100.0, fill_after * 100.0])


func _make_test_province(pid: int, tag: String, has_port: bool) -> void:
	if _mm == null:
		return
	var prov_scr: GDScript = load("res://scripts/data/Province.gd") as GDScript
	var p: Variant = prov_scr.new()
	p.id = pid
	p.name = "TestPort" if has_port else "TestInland"
	p.owner_tag = tag
	p.controller_tag = tag
	p.has_port = has_port
	p.domain = "coastal_land" if has_port else "land"
	_test_provinces[pid] = p
	if _fm != null and _fm.has_method("set_province_lookup"):
		_fm.set_province_lookup(func(query_pid: int) -> Variant:
			return _test_provinces.get(query_pid)
		)


func _test_part2_production_and_shipyard() -> void:
	if _pm == null or _fm == null or _dm == null:
		_fail("Part2: ProductionManager / FactoryManager / DesignManager missing")
		return

	_make_test_province(TEST_PID_PORT, "ITA", true)
	_make_test_province(TEST_PID_LAND, "ITA", false)

	# 2a. Italian shipyard daily hull progress & realistic battleship duration (Vittorio Veneto)
	var yard: Variant = _fm.create_shipyard_for_province(TEST_PID_PORT, "ITA", 4)
	if yard == null:
		_fail("Part2a: create_shipyard_for_province failed")
		return
	_created_factory_ids.append(yard.factory_id)
	var y_lid := "prap_ship_vv"
	_created_line_ids.append(y_lid)
	if not bool(_pm.bootstrap_line_on_factory(y_lid, "vittorio_veneto_bb_1936", yard.factory_id)):
		_fail("Part2a: bootstrap vittorio_veneto_bb_1936 failed")
		return
	yard.current_production_design = "vittorio_veneto_bb_1936"
	_pm.invalidate_production_cache("ITA")
	var s0: Dictionary = _pm.get_factory_summary(yard.factory_id)
	var eta0 := float(s0.get("eta_days", -1.0))
	var pct0 := float(s0.get("progress_pct", 0.0))
	if eta0 < 180.0:
		_fail("Part2a: Vittorio Veneto initial ETA unrealistic (%.1fd; expected >=180d, not ~26d)" % eta0)
	else:
		_pass("Part2a: Vittorio Veneto initial ETA realistic (~%.0fd)" % eta0)

	for _day in range(46):
		_pm.advance_days(1.0)
	_pm.invalidate_production_cache("ITA")
	var s46: Dictionary = _pm.get_factory_summary(yard.factory_id)
	var pct46 := float(s46.get("progress_pct", 0.0))
	var eta46 := float(s46.get("eta_days", -1.0))
	if pct46 <= 5.0 or eta46 >= eta0:
		_fail("Part2a: Italian shipyard stuck after 46 days (pct %.1f%%→%.1f%%, eta %.0fd→%.0fd)" % [pct0, pct46, eta0, eta46])
	else:
		_pass("Part2a: Italian shipyard advanced after 46 daily ticks (%.1f%%→%.1f%%, ~%.0fd→~%.0fd)" % [pct0, pct46, eta0, eta46])

	# 2b. Active factory line count: Roma · Fiat 3000 (1 / 1, never 0 / 1 or "1 free line")
	var active_fac: Variant = _fm.create_factory_for_province(TEST_PID_LAND, "ITA", 0, "general_factory", 1)
	_created_factory_ids.append(active_fac.factory_id)
	active_fac.current_production_design = "ita_armor_1918"
	active_fac.assigned_lines.clear()
	_pm.invalidate_production_cache("ITA")
	var active_sum: Dictionary = _pm.get_factory_summary(active_fac.factory_id)
	if int(active_sum.get("assigned_lines", 0)) != 1 or int(active_sum.get("max_lines", 0)) != 1:
		_fail("Part2b: active factory summary reported Lines %s / %s" % [str(active_sum.get("assigned_lines")), str(active_sum.get("max_lines"))])
	else:
		_pass("Part2b: active factory reports Lines 1 / 1 (0 free lines)")

	# 2c. Domestic land-equipment design visibility across Italy + all majors
	var expected_rifles := {
		"ITA": "infantry_carcano_m91",
		"GER": "infantry_k98_bolt_action",
		"FRA": "infantry_mas36",
		"ENG": "infantry_lee_enfield",
		"USA": "infantry_m1903_springfield",
		"SOV": "infantry_mosin_nagant",
		"JAP": "infantry_arisaka_type38",
	}
	var gen_fac: Variant = _fm.create_factory_for_province(TEST_PID_LAND, "ITA", 0, "general_factory", 1)
	_created_factory_ids.append(gen_fac.factory_id)
	var major_errs: PackedStringArray = []
	for tag in expected_rifles.keys():
		var cat: Dictionary = _dm.get_designs_for_picker(tag, _dm.DOMAIN_ALL, false, gen_fac, true)
		var dom_active: Array = (cat.get("domestic", {}) as Dictionary).get("active", []) as Array
		var rifle_id := str(expected_rifles[tag])
		if rifle_id not in dom_active:
			major_errs.append("%s missing rifle %s" % [tag, rifle_id])
		if "field_artillery_1936" not in dom_active:
			major_errs.append("%s missing field_artillery_1936" % tag)
		if "military_truck_1936" not in dom_active:
			major_errs.append("%s missing military_truck_1936" % tag)
	if not major_errs.is_empty():
		_fail("Part2c: domestic land equipment missing: %s" % "; ".join(major_errs))
	else:
		_pass("Part2c: all 7 majors see domestic rifles, field artillery, and transport trucks in General Factory Domestic picker")

	# 2d. DesignPickerPopup: L3/33 Tankette deduplicated, naval hull note shown, Idle skips RetoolingWarningPopup, Active shows it
	var picker_scene: PackedScene = load("res://scenes/ui/DesignPickerPopup.tscn") as PackedScene
	var picker: Node = picker_scene.instantiate()
	picker.set("country_tag", "ITA")
	picker.set("factory_id", gen_fac.factory_id)
	picker.set("province_id", TEST_PID_LAND)
	root.add_child(picker)
	await _flush()

	var dl: ItemList = picker.get_node("MarginContainer/VBoxContainer/ListScroll/DesignList") as ItemList
	var l333_count := 0
	var saw_naval_note := false
	for idx in range(dl.item_count):
		var t := dl.get_item_text(idx)
		if "L3/33 Tankette" in t:
			l333_count += 1
		if "Naval hulls require a Shipyard" in t:
			saw_naval_note = true
	if l333_count != 1:
		_fail("Part2d: L3/33 Tankette appeared %d times (expected 1)" % l333_count)
	else:
		_pass("Part2d: L3/33 Tankette deduplicated cleanly (count=1)")
	if not saw_naval_note:
		_fail("Part2d: non-shipyard picker missing naval hull Shipyard note")
	else:
		_pass("Part2d: non-shipyard picker displays naval hull Shipyard note")

	# Confirm on IDLE factory -> must NOT spawn RetoolingWarningPopup
	picker.set("selected_design", "infantry_carcano_m91")
	picker.call("_on_confirm_pressed")
	await _flush()
	var spawned_retool_idle := false
	for c in root.get_children():
		if is_instance_valid(c) and c.get_script() != null and str(c.get_script().resource_path).ends_with("RetoolingWarningPopup.gd"):
			spawned_retool_idle = true
			c.queue_free()
	if spawned_retool_idle:
		_fail("Part2d: Idle factory spawned RetoolingWarningPopup")
	elif gen_fac.current_production_design != "infantry_carcano_m91" or gen_fac.is_retooling or gen_fac.assigned_lines.size() != 1:
		_fail("Part2d: Idle assignment state bad (design=%s retool=%s lines=%d)" % [gen_fac.current_production_design, str(gen_fac.is_retooling), gen_fac.assigned_lines.size()])
	else:
		_pass("Part2d: Idle factory skipped RetoolingWarningPopup, assigned design cleanly with 1 active line")

	# Confirm on ACTIVE factory -> MUST spawn RetoolingWarningPopup
	var picker2: Node = picker_scene.instantiate()
	picker2.set("country_tag", "ITA")
	picker2.set("factory_id", gen_fac.factory_id)
	picker2.set("province_id", TEST_PID_LAND)
	root.add_child(picker2)
	await _flush()
	picker2.set("selected_design", "field_artillery_1936")
	picker2.call("_on_confirm_pressed")
	await _flush()
	var spawned_retool_active := false
	for c in root.get_children():
		if is_instance_valid(c) and c.get_script() != null and str(c.get_script().resource_path).ends_with("RetoolingWarningPopup.gd"):
			spawned_retool_active = true
			(c as Window).hide()
			c.queue_free()
	if not spawned_retool_active:
		_fail("Part2d: Active factory did NOT show RetoolingWarningPopup")
	else:
		_pass("Part2d: Active factory shows RetoolingWarningPopup when switching designs")

	# 2e. ProductionAssignmentScreen: Build Shipyard, Convert to Shipyard, stale Factory detail clear on filter switch
	var prod_scene: PackedScene = load("res://scenes/ui/ProductionAssignmentScreen.tscn") as PackedScene
	var screen: Node = prod_scene.instantiate()
	screen.set("country_tag", "ITA")
	root.add_child(screen)
	await _flush()

	var build_btn := screen.find_child("BuildShipyardBtn", true, false) as Button
	var conv_btn := screen.find_child("ConvertShipyardBtn", true, false) as Button
	if build_btn == null or conv_btn == null:
		_fail("Part2e: BuildShipyardBtn or ConvertShipyardBtn missing from ProductionAssignmentScreen")
	else:
		_pass("Part2e: BuildShipyardBtn and ConvertShipyardBtn wired in ProductionAssignmentScreen")

	var new_yard: Variant = screen.call("build_shipyard_for_current_country", TEST_PID_PORT)
	if new_yard == null or new_yard.factory_type != "shipyard":
		_fail("Part2e: build_shipyard_for_current_country failed")
	else:
		_created_factory_ids.append(new_yard.factory_id)
		_pass("Part2e: Build Shipyard created shipyard #%d at port province %d" % [new_yard.factory_id, TEST_PID_PORT])

	# Convert non-shipyard factory in port province (ensure tech unlock for test)
	var conv_fac: Variant = _fm.create_factory_for_province(TEST_PID_PORT, "ITA", 0, "general_factory", 1)
	_created_factory_ids.append(conv_fac.factory_id)
	if _tm != null and "country_state" in _tm:
		var st: Dictionary = _tm.country_state.get("ITA", {}) as Dictionary
		var rf: Array = st.get("rule_flags", []) as Array
		if "allow_port_shipyard_conversion" not in rf:
			rf.append("allow_port_shipyard_conversion")
			st["rule_flags"] = rf
			_tm.country_state["ITA"] = st
	var conv_ok := bool(screen.call("convert_selected_factory_to_shipyard", conv_fac.factory_id))
	if not conv_ok or conv_fac.factory_type != "shipyard":
		_fail("Part2e: convert_selected_factory_to_shipyard failed (ok=%s type=%s)" % [str(conv_ok), conv_fac.factory_type])
	else:
		_pass("Part2e: Convert to Shipyard converted factory #%d into shipyard" % conv_fac.factory_id)

	# Stale Factory detail clear on filter switch
	screen.call("refresh_screen")
	await _flush()
	var sum_gen: Dictionary = _pm.get_factory_summary(gen_fac.factory_id)
	screen.call("_on_details_pressed", sum_gen)
	await _flush()
	var type_filter := screen.get_node("MarginContainer/VBoxContainer/FilterBar/TypeFilter") as OptionButton
	# Select "shipyard" (index 1) — gen_fac is general_factory, so it is excluded!
	type_filter.select(1)
	screen.call("_apply_filters")
	await _flush()
	var sel_after := str(screen.get("_selected_factory_id"))
	var detail_lbl := screen.get_node("MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailVBox/DetailScroll/DetailLabel") as Label
	if not sel_after.is_empty() or not detail_lbl.text.is_empty():
		_fail("Part2e: stale Factory detail remained after filter switch (sel=%s, text_len=%d)" % [sel_after, detail_lbl.text.length()])
	else:
		_pass("Part2e: switching factory filter clears stale Factory detail pane cleanly")

	screen.queue_free()
	await _flush()


func _test_part3_design_picker_tooltips() -> void:
	var picker_scene: PackedScene = load("res://scenes/ui/DesignPickerPopup.tscn") as PackedScene
	var picker: Node = picker_scene.instantiate()
	picker.set("country_tag", "ITA")
	root.add_child(picker)
	await _flush()

	var bg := picker.get_node_or_null("Background") as Control
	if bg == null or bg.mouse_filter != Control.MOUSE_FILTER_STOP:
		_fail("Part3: DesignPickerPopup Background does not keep MOUSE_FILTER_STOP")
	else:
		_pass("Part3: DesignPickerPopup Background keeps MOUSE_FILTER_STOP")

	# OriginFilter hover tooltip
	picker.call("show_origin_hover_tooltip")
	await _flush()
	var tip_panel: PanelContainer = picker.call("get_hover_tooltip_panel") as PanelContainer
	var tip_label: Label = tip_panel.get_node_or_null("HoverTooltipLabel") as Label if tip_panel != null else null
	if tip_panel == null or tip_label == null or not tip_panel.visible or tip_label.text.strip_edges().is_empty():
		_fail("Part3: OriginFilter hover tooltip missing or empty")
	else:
		var fg: Color = tip_label.get_theme_color("font_color")
		var sb := tip_panel.get_theme_stylebox("panel") as StyleBoxFlat
		var bg_lum := sb.bg_color.get_luminance() if sb != null else 1.0
		var fg_lum := fg.get_luminance()
		var win_sz := Vector2((picker as Window).size)
		var tip_rect := Rect2(tip_panel.position, tip_panel.size)
		var unclipped := tip_rect.position.x >= 0.0 and tip_rect.position.y >= 0.0 and tip_rect.end.x <= win_sz.x + 1.0 and tip_rect.end.y <= win_sz.y + 1.0
		if fg_lum < 0.7 or bg_lum > 0.2 or not unclipped:
			_fail("Part3: OriginFilter tooltip contrast/clip bad (fg_lum=%.2f bg_lum=%.2f unclipped=%s)" % [fg_lum, bg_lum, str(unclipped)])
		else:
			_pass("Part3: OriginFilter hover tooltip readable, high-contrast, unclipped (%s)" % tip_label.text.split("\n")[0])

	# Design row hover tooltip (including bottom-right corner clamp check)
	var dl := picker.get_node("MarginContainer/VBoxContainer/ListScroll/DesignList") as ItemList
	var row_idx := -1
	for i in range(dl.item_count):
		if "L3/33 Tankette" in dl.get_item_text(i):
			row_idx = i
			break
	if row_idx < 0:
		_fail("Part3: L3/33 Tankette row not found for tooltip test")
	else:
		picker.call("show_design_row_hover_tooltip", row_idx, Vector2(9999, 9999))
		await _flush()
		var win_sz2 := Vector2((picker as Window).size)
		var r2 := Rect2(tip_panel.position, tip_panel.size)
		var clamped_ok := r2.end.x <= win_sz2.x + 1.0 and r2.end.y <= win_sz2.y + 1.0 and r2.position.x >= 0.0 and r2.position.y >= 0.0
		if not tip_panel.visible or tip_label.text.strip_edges().is_empty() or not clamped_ok:
			_fail("Part3: Design row tooltip failed visibility/clamp (vis=%s clamp=%s)" % [str(tip_panel.visible), str(clamped_ok)])
		else:
			_pass("Part3: Design row hover tooltip readable & clamped cleanly inside popup bounds")

	# Hide cleanly on exit
	picker.call("hide_hover_tooltip")
	await _flush()
	if tip_panel.visible:
		_fail("Part3: hover tooltip lingered visible after hide_hover_tooltip()")
	else:
		_pass("Part3: hover tooltip hides cleanly on exit")

	picker.queue_free()
	await _flush()


func _test_part4_agent_mission_pacing() -> void:
	if _am == null:
		_fail("Part4: AgentManager missing")
		return

	# Register two clean test missions with duration_months = 3 and 4
	_am.mission_definitions["prap_test_3mo"] = {
		"id": "prap_test_3mo",
		"name": "Test 3-Month Mission",
		"duration_months": 3,
		"skill_requirement": "intelligence",
		"min_skill_level": 1,
		"theater": "foreign",
	}
	_am.mission_definitions["prap_test_4mo"] = {
		"id": "prap_test_4mo",
		"name": "Test 4-Month Mission",
		"duration_months": 4,
		"skill_requirement": "intelligence",
		"min_skill_level": 1,
		"theater": "foreign",
	}

	var agent_scr: GDScript = load("res://scripts/agents/Agent.gd") as GDScript
	var a3: Variant = agent_scr.new()
	a3.agent_id = "prap_agent_3mo"
	a3.name = "Agent 3mo"
	a3.country_tag = "ITA"
	a3.status = "on_mission"
	a3.current_mission_id = "prap_test_3mo"
	a3.mission_progress = 0.0

	var a4: Variant = agent_scr.new()
	a4.agent_id = "prap_agent_4mo"
	a4.name = "Agent 4mo"
	a4.country_tag = "ITA"
	a4.status = "on_mission"
	a4.current_mission_id = "prap_test_4mo"
	a4.mission_progress = 0.0

	if not _am.agents.has("PRAP_TEST"):
		_am.agents["PRAP_TEST"] = []
	var bucket: Array = _am.agents["PRAP_TEST"]
	bucket.append(a3)
	bucket.append(a4)

	# Advance 30 days (1 month)
	for _d in range(30):
		_am.advance_missions_days(1.0)
	var p3_30 := float(a3.mission_progress)
	var p4_30 := float(a4.mission_progress)
	if absf(p3_30 - (1.0 / 3.0)) > 0.02 or absf(p4_30 - 0.25) > 0.02:
		_fail("Part4: 30-day progress wrong (3mo=%.1f%% want ~33.3%%, 4mo=%.1f%% want ~25.0%%)" % [p3_30 * 100.0, p4_30 * 100.0])
	else:
		_pass("Part4: 30-day mission progress matches stated duration (3mo=%.1f%%, 4mo=%.1f%%)" % [p3_30 * 100.0, p4_30 * 100.0])

	# Advance 60 more days (total 90 days) -> 3mo completes, 4mo is at 75%
	for _d in range(60):
		_am.advance_missions_days(1.0)
	if a3.is_on_mission() or absf(float(a4.mission_progress) - 0.75) > 0.02:
		_fail("Part4: 90-day pacing wrong (3mo_active=%s, 4mo=%.1f%%)" % [str(a3.is_on_mission()), float(a4.mission_progress) * 100.0])
	else:
		_pass("Part4: 3-month mission completed at 90d and 4-month mission reached %.1f%%" % (a4.mission_progress * 100.0))

	# Advance 30 more days (total 120 days) -> 4mo completes
	for _d in range(30):
		_am.advance_missions_days(1.0)
	if a4.is_on_mission():
		_fail("Part4: 4-month mission did not complete at 120d")
	else:
		_pass("Part4: 4-month mission completed cleanly at 120d")

	_am.agents.erase("PRAP_TEST")
	_am.mission_definitions.erase("prap_test_3mo")
	_am.mission_definitions.erase("prap_test_4mo")



func _test_part1b_live_design_id_stockpile() -> void:
	if _lm == null or _pm == null:
		_fail("Part1b: LeaderManager or ProductionManager missing")
		return

	# Live 1936 ITA stockpiles store design-ID keys, not generic TOE categories.
	var live_div: Variant = _make_test_division("ITA_formation_0", "ITA", 2)
	live_div.name = "Division 0"
	var toe: Dictionary = _pm.get_formation_toe("ITA_formation_0")
	if toe.is_empty():
		_fail("Part1b: ITA_formation_0 TOE is empty")
		return

	var start_stock: Dictionary = {}
	for k in toe.keys():
		var need := int(toe[k])
		start_stock[str(k)] = maxi(0, int(floor(float(need) * 0.91)))
	# Mirror the live ledger: one cv33_tankette arrived via flow under a design-ID key.
	start_stock["cv33_tankette"] = 1
	_pm.set_unit_equipment_stock("ITA_formation_0", start_stock)
	var fill_before := float(_pm.unit_toe_fill_ratio("ITA_formation_0"))

	# Replace ITA country stockpile with live 1936 design-ID keys only.
	_pm.set_country_equipment_stockpile("ITA", {
		"infantry_carcano_m91": 8009,
		"cv33_tankette": 594,
		"ita_fighter_1936": 900,
		"field_artillery_1936": 400,
		"military_truck_1936": 400,
	})
	var before_country: Dictionary = _pm.get_country_equipment_stockpile("ITA")
	var rifle_before := int(before_country.get("infantry_carcano_m91", 0))
	var tank_before := int(before_country.get("cv33_tankette", 0))
	var generic_inf_before := int(before_country.get("infantry_equipment", 0))
	var generic_tank_before := int(before_country.get("tanks", 0))
	if rifle_before <= 0 or tank_before <= 0 or generic_inf_before != 0 or generic_tank_before != 0:
		_fail("Part1b: setup stockpile not design-ID only: %s" % str(before_country))
		return

	var cat_rifle := str(_pm.toe_category_for_stockpile_key("infantry_carcano_m91"))
	var cat_tank := str(_pm.toe_category_for_stockpile_key("cv33_tankette"))
	if cat_rifle != "infantry_equipment" or cat_tank != "tanks":
		_fail("Part1b: design-ID category map wrong (carcano=%s cv33=%s)" % [cat_rifle, cat_tank])
	else:
		_pass("Part1b: infantry_carcano_m91 maps to infantry_equipment and cv33_tankette maps to tanks")

	for _d in range(40):
		var rm: Dictionary = _lm._organize_required_map()
		_pm.daily_reinforcement_tick(rm)
		if float(_pm.unit_toe_fill_ratio("ITA_formation_0")) >= 0.999:
			break

	var fill_after := float(_pm.unit_toe_fill_ratio("ITA_formation_0"))
	var after_country: Dictionary = _pm.get_country_equipment_stockpile("ITA")
	var rifle_after := int(after_country.get("infantry_carcano_m91", 0))
	var tank_after := int(after_country.get("cv33_tankette", 0))
	var unit_after: Dictionary = _pm.get_unit_equipment_stock("ITA_formation_0")

	if fill_before >= 0.95:
		_fail("Part1b: starting fill %.1f%% was not the live ~91%% baseline" % (fill_before * 100.0))
	if fill_after <= fill_before + 0.005 or fill_after <= 0.91:
		_fail(
			"Part1b: ITA_formation_0 stayed at %.1f%% (before %.1f%%) with design-ID stockpile rifle %d→%d tank %d→%d unit=%s"
			% [fill_after * 100.0, fill_before * 100.0, rifle_before, rifle_after, tank_before, tank_after, str(unit_after)]
		)
	elif fill_after < 0.999:
		_fail(
			"Part1b: ITA_formation_0 advanced %.1f%%→%.1f%% but did not reach 100%% (unit=%s)"
			% [fill_before * 100.0, fill_after * 100.0, str(unit_after)]
		)
	else:
		_pass(
			"Part1b: ITA_formation_0 Fill advanced %.1f%%→%.1f%% from design-ID stockpile"
			% [fill_before * 100.0, fill_after * 100.0]
		)

	var rifle_used := rifle_before - rifle_after
	var tank_used := tank_before - tank_after
	if rifle_used <= 0 and int(toe.get("infantry_equipment", 0)) > int(start_stock.get("infantry_equipment", 0)):
		_fail("Part1b: infantry_carcano_m91 stockpile was not decremented (before=%d after=%d)" % [rifle_before, rifle_after])
	elif tank_used <= 0 and int(toe.get("tanks", 0)) > int(start_stock.get("tanks", 0)):
		_fail("Part1b: cv33_tankette stockpile was not decremented (before=%d after=%d)" % [tank_before, tank_after])
	else:
		_pass(
			"Part1b: matched design-ID stockpiles decremented (infantry_carcano_m91 %d→%d, cv33_tankette %d→%d)"
			% [rifle_before, rifle_after, tank_before, tank_after]
		)

	if int(unit_after.get("infantry_equipment", 0)) < int(toe.get("infantry_equipment", 0)) and fill_after >= 0.999:
		_fail("Part1b: unit ledger missing generic infantry_equipment credit: %s" % str(unit_after))
	elif fill_after >= 0.999:
		_pass("Part1b: unit TOE ledger credited generic keys from design-ID stock (%s)" % str(unit_after))


func _cleanup() -> void:
	for lid in _created_line_ids:
		if _pm != null and _pm.has_method("remove_line"):
			_pm.remove_line(lid)
	for fid in _created_factory_ids:
		if _fm != null and "factories" in _fm and _fm.factories is Dictionary:
			_fm.factories.erase(fid)
	for form_id in _created_formation_ids:
		if _lm != null and "formations" in _lm and _lm.formations is Dictionary:
			_lm.formations.erase(form_id)
		if _pm != null:
			_pm.set_unit_equipment_stock(form_id, {})
	if _mm != null and "provinces" in _mm and _mm.provinces is Dictionary:
		_mm.provinces.erase(TEST_PID_PORT)
		_mm.provinces.erase(TEST_PID_LAND)
