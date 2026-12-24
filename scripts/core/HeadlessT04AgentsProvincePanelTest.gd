extends SceneTree

## T0-4: Agents 1-click Assign, selected-agent highlight, Province 3-tier
## panel, AI planner debug gated off by default.
##
## Does not load WorldMap / 3520 polygons.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessT04AgentsProvincePanelTest.gd

const SRC_AGENTS := "res://scripts/ui/AgentAssignmentScreen.gd"
const SRC_INSIGHT := "res://scripts/map/ProvinceInsight.gd"
const SRC_LAYOUT := "res://scripts/ui/ProvincePanelLayout.gd"
const SRC_MOUNT := "res://scripts/ui/ProvinceHudMount.gd"
const SRC_CONS := "res://scripts/ui/ProvinceConstructionPanel.gd"
const SRC_RENDERER := "res://scripts/map/MapRenderer.gd"
const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 8

var _failures: int = 0
var _screen: Control = null


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessT04AgentsProvincePanelTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT04AgentsProvincePanelTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT04AgentsProvincePanelTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT04AgentsProvincePanelTest: ", msg)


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


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	_test_source_needles()
	_test_debug_filter()
	_test_three_tier_layout()
	await _test_agents_one_click_assign()
	_cleanup()


func _test_source_needles() -> void:
	var agents := _read(SRC_AGENTS)
	var insight := _read(SRC_INSIGHT)
	var layout := _read(SRC_LAYOUT)
	var mount := _read(SRC_MOUNT)
	var cons := _read(SRC_CONS)
	var renderer := _read(SRC_RENDERER)
	if agents.is_empty() or insight.is_empty() or layout.is_empty():
		_fail("T0-4 source files missing")
		return
	if "AssignMissionCardButton" not in agents:
		_fail("AgentAssignmentScreen missing per-card Assign button")
	else:
		_pass("per-card Assign lives on mission headers")
	if "MissionPickerPopup.open_picker" in agents:
		_fail("AgentAssignmentScreen still opens the clipped Assign Mission popup")
	else:
		_pass("Agents screen no longer opens MissionPickerPopup")
	if '"Selected"' not in agents and "text = \"Selected\"" not in agents:
		_fail("Agent roster missing Selected label")
	else:
		_pass("selected agent row uses Selected label")
	if "style_selected_detail_panel" not in agents:
		_fail("selected agent row is not cyan-highlighted")
	else:
		_pass("selected agent row uses cyan highlight")
	if "Choose a target country" in agents and "_update_feedback_hint" in _slice_func(agents, "_on_target_selected"):
		_pass("target select refreshes the status hint")
	elif "_update_feedback_hint" not in _slice_func(agents, "_on_target_selected"):
		_fail("_on_target_selected does not refresh the stale status hint")
	else:
		_pass("target select refreshes the status hint")
	if "enable_ai_planner_debug" not in insight or "inspector_ai_debug_enabled" not in insight:
		_fail("ProvinceInsight missing AI planner debug toggle")
	else:
		_pass("AI planner debug is a named toggle")
	if "PLAYER_ACTIONS_HEADER" not in layout or "apply_three_tier" not in layout:
		_fail("ProvincePanelLayout missing 3-tier API")
	else:
		_pass("3-tier Province layout helper is present")
	if "apply_three_tier" not in mount:
		_fail("ProvinceHudMount does not apply 3-tier order")
	else:
		_pass("ProvinceHudMount applies 3-tier order without MapRenderer")
	if "PLAYER_ACTIONS_HEADER" not in cons:
		_fail("construction panel header is not Player Actions")
	else:
		_pass("construction panel is labeled Player Actions")
	if "TIER1_NAMES" in renderer or "enable_ai_planner_debug" in renderer:
		_fail("MapRenderer.gd was edited for T0-4")
	else:
		_pass("MapRenderer.gd unedited for T0-4")


func _slice_func(src: String, func_name: String) -> String:
	var needle := "func %s" % func_name
	var i := src.find(needle)
	if i < 0:
		return ""
	var j := src.find("\nfunc ", i + needle.length())
	if j < 0:
		return src.substr(i)
	return src.substr(i, j - i)


func _test_debug_filter() -> void:
	var samples: PackedStringArray = [
		"[color=#6eb5ff]⚓ Fleet campaign[/color] — dummy",
		"⚔ Combat campaign · follow-on",
		"── Campaign decision ──",
		"── Joint ops loop ──",
		"DEPLOY FLEET STRIKE LNONE strength=100 @#710789",
		"COMBAT SOFTEN power=100",
		"Supply: Throughput 100%",
		"At a glance: plains",
	]
	var kept := 0
	var dropped := 0
	for ln in samples:
		if ProvincePanelLayout.is_ai_planner_debug_line(ln):
			dropped += 1
		else:
			kept += 1
	if dropped != 6 or kept != 2:
		_fail("debug filter dropped=%d kept=%d (want 6 / 2)" % [dropped, kept])
	else:
		_pass("AI planner debug lines are classified (6 dump / 2 keep)")
	# Load by path — naming ProvinceInsight in a -s script compiles it before autoloads.
	var insight: GDScript = load("res://scripts/map/ProvinceInsight.gd") as GDScript
	var debug_on := false
	if insight != null and insight.has_method("inspector_ai_debug_enabled"):
		debug_on = bool(insight.call("inspector_ai_debug_enabled"))
	elif OS.get_environment("EOA_INSPECTOR_AI_DEBUG") == "1":
		debug_on = true
	if debug_on:
		_fail("inspector AI debug is ON by default")
	else:
		_pass("inspector AI debug is OFF by default")
	var filtered := ProvincePanelLayout.filter_ai_planner_debug_lines(samples)
	if filtered.size() != 2:
		_fail("filter_ai_planner_debug_lines kept %d (want 2)" % filtered.size())
	else:
		_pass("filter strips planner telemetry from inspector lines")


func _test_three_tier_layout() -> void:
	var content := VBoxContainer.new()
	content.name = "InfoContent"
	root.add_child(content)
	var names: PackedStringArray = [
		"LabelName", "LabelOwner", "LabelPopulation", "LabelTerrain",
		"LabelFactories", "LabelDev", "LabelResources", "LabelCore",
		"LabelSpecial", "LabelLogistics", "LabelCombat", "LabelNationalHeader",
		"RichTextModifiers",
	]
	for nm in names:
		var lbl := Label.new()
		lbl.name = nm
		lbl.text = nm
		lbl.custom_minimum_size = Vector2(200, 18)
		content.add_child(lbl)
	var cons := VBoxContainer.new()
	cons.name = "ProvinceConstruction"
	cons.custom_minimum_size = Vector2(200, 140)
	var hdr := Label.new()
	hdr.name = "ConstructionHeader"
	hdr.text = ProvincePanelLayout.PLAYER_ACTIONS_HEADER
	cons.add_child(hdr)
	content.add_child(cons)
	ProvincePanelLayout.apply_three_tier(content)
	if not ProvincePanelLayout.player_actions_above_secondary(content):
		_fail("Player Actions is not above secondary province info")
	else:
		_pass("Player Actions sits above secondary info")
	var t1 := ProvincePanelLayout.tier1_last_index(content)
	var actions := ProvincePanelLayout.player_actions_index(content)
	var t3 := ProvincePanelLayout.tier3_first_index(content)
	if t1 < 0 or actions <= t1 or actions >= t3:
		_fail("3-tier indices t1=%d actions=%d t3=%d" % [t1, actions, t3])
	else:
		_pass("3-tier order is glance → Player Actions → secondary")
	var name_idx := content.get_node("LabelName").get_index()
	var pop_idx := content.get_node("LabelPopulation").get_index()
	if name_idx != 0:
		_fail("LabelName is not at the top (idx=%d)" % name_idx)
	elif pop_idx < actions:
		_fail("LabelPopulation is still above Player Actions")
	else:
		_pass("demographics sit in Tier 3 below Player Actions")
	content.queue_free()


func _test_agents_one_click_assign() -> void:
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
		_screen.set("country_tag", "GER")
	root.add_child(_screen)
	await _flush()
	var am := root.get_node_or_null("AgentManager")
	if am == null:
		_fail("AgentManager autoload missing")
		return
	var agent: Object = null
	if am.has_method("recruit_agent"):
		agent = am.call("recruit_agent", "GER")
	if agent == null:
		_fail("could not recruit a GER agent")
		return
	var agent_id := str(agent.get("agent_id"))
	if _screen.has_method("refresh_screen"):
		_screen.set("_selected_agent_id", agent_id)
		_screen.call("refresh_screen")
	await _flush()
	await _flush()
	_assert_selected_row(agent_id)
	_assert_legacy_popup_hidden()
	var target_btn := _find_target_use_button("FRA")
	if target_btn == null:
		target_btn = _find_any_target_use_button(agent.get("country_tag"))
	if target_btn == null:
		_fail("no Target Country Use button")
		return
	target_btn.pressed.emit()
	await _flush()
	await _flush()
	_assert_hint_cleared()
	_assert_national_effects_survive_month()
	var assign_btn := _find_direct_assign_button()
	if assign_btn == null:
		_fail("no per-card Assign button after agent+target select")
		return
	if assign_btn.disabled:
		_fail("per-card Assign is disabled")
		return
	assign_btn.pressed.emit()
	await _flush()
	await _flush()
	if _find_mission_picker() != null:
		_fail("Assign spawned MissionPickerPopup")
		return
	_pass("per-card Assign deploys without a secondary popup")
	var summary: Dictionary = {}
	if am.has_method("get_agent_summary"):
		summary = am.call("get_agent_summary", agent_id)
	if str(summary.get("status_group", "")) != "on_mission" and str(summary.get("current_mission_id", "")).is_empty():
		var live: Object = am.call("get_agent", agent_id) if am.has_method("get_agent") else null
		var mid := str(live.get("current_mission_id")) if live != null else ""
		if mid.is_empty():
			_fail("agent was not assigned a mission after Assign click")
			return
	_pass("direct Assign put the selected agent on a mission")
	await _assert_actions_fit_without_scroll()


func _assert_selected_row(agent_id: String) -> void:
	var row := _agent_row_by_id(agent_id)
	if row == null:
		_fail("selected agent row missing")
		return
	var btn := _select_button_on_row(row)
	if btn == null:
		_fail("SelectAgentButton missing on selected row")
		return
	if btn.text != "Selected":
		_fail("selected row button text is '%s' (want Selected)" % btn.text)
		return
	if not bool(row.get_meta("selected", false)):
		_fail("selected row meta is false")
		return
	var header := _screen.find_child("SelectedAgentHeader", true, false)
	if header == null or not (header as Control).visible:
		_fail("selected agent header missing at top of right pane")
		return
	var nm := _screen.find_child("SelectedAgentName", true, false) as Label
	if nm == null or nm.text.strip_edges().is_empty():
		_fail("selected agent name is not prominent in the right pane")
		return
	_pass("selected agent row is highlighted Selected with name in the right pane")


func _agent_row_by_id(agent_id: String) -> PanelContainer:
	var host := _screen.find_child("AgentsContent", true, false)
	if host == null:
		return null
	for child in host.get_children():
		if not (child is PanelContainer):
			continue
		var panel := child as PanelContainer
		if str(panel.get_meta("agent_id", "")) == agent_id:
			return panel
		if bool(panel.get_meta("selected", false)):
			return panel
	return null


func _select_button_on_row(row: Node) -> Button:
	for btn in _buttons_under(row):
		if btn.name == "SelectAgentButton" or btn.text in ["Select", "Selected"]:
			return btn
	return null


func _assert_legacy_popup_hidden() -> void:
	var legacy := _screen.find_child("AssignMissionButton", true, false) as Button
	if legacy != null and legacy.visible:
		_fail("legacy Assign Mission... button is still visible")
	else:
		_pass("legacy Assign Mission popup button is hidden")


func _assert_hint_cleared() -> void:
	var hint := _screen.find_child("FeedbackHint", true, false) as Label
	if hint == null:
		_fail("FeedbackHint missing")
		return
	var t := hint.text
	if "Choose a target country" in t:
		_fail("stale target-country hint still showing: %s" % t)
		return
	if ".." in t:
		_fail("double period in hint: %s" % t)
		return
	_pass("status hint cleared after target select (no double period)")


func _assert_national_effects_survive_month() -> void:
	var am := root.get_node_or_null("AgentManager")
	if am != null and am.has_method("apply_agent_national_impacts"):
		am.call("apply_agent_national_impacts")
	var nmm := root.get_node_or_null("NationalModifierManager")
	if nmm != null and nmm.has_method("tick_modifiers"):
		nmm.call("tick_modifiers", 1)
	if am != null and am.has_method("apply_agent_national_impacts"):
		am.call("apply_agent_national_impacts")
	if _screen.has_method("refresh_screen"):
		_screen.call("refresh_screen")
	var blob := _national_effects_text()
	if "No active national modifiers." in blob and "Active agents" not in blob:
		_fail("national effects emptied after month tick while agents remain")
		return
	_pass("national effects remain while agents are on the roster")


func _national_effects_text() -> String:
	var host := _screen.find_child("NationalEffectsList", true, false)
	if host == null:
		return ""
	var bits: PackedStringArray = []
	for child in host.get_children():
		_collect_label_text(child, bits)
	return " ".join(bits)


func _collect_label_text(n: Node, bits: PackedStringArray) -> void:
	if n is Label:
		bits.append((n as Label).text)
	for child in n.get_children():
		_collect_label_text(child, bits)


func _assert_actions_fit_without_scroll() -> void:
	var content := VBoxContainer.new()
	content.name = "InfoContent"
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(360, ProvincePanelLayout.INFO_SCROLL_INNER_HEIGHT)
	scroll.add_child(content)
	root.add_child(scroll)
	for nm in ProvincePanelLayout.TIER1_NAMES:
		var lbl := Label.new()
		lbl.name = nm
		lbl.text = nm
		lbl.custom_minimum_size = Vector2(320, 20)
		content.add_child(lbl)
	var cons := PanelContainer.new()
	cons.name = "ProvinceConstruction"
	cons.custom_minimum_size = Vector2(320, 150)
	var hdr := Label.new()
	hdr.text = ProvincePanelLayout.PLAYER_ACTIONS_HEADER
	cons.add_child(hdr)
	content.add_child(cons)
	for nm in ProvincePanelLayout.TIER3_NAMES:
		var extra := Label.new()
		extra.name = nm
		extra.text = nm
		extra.custom_minimum_size = Vector2(320, 80)
		content.add_child(extra)
	ProvincePanelLayout.apply_three_tier(content)
	var i := 0
	while i < 6:
		await process_frame
		i += 1
	if not ProvincePanelLayout.player_actions_above_secondary(content):
		_fail("live layout did not keep Player Actions above secondary")
	elif not ProvincePanelLayout.player_actions_fit_without_scroll(cons):
		_fail("Player Actions require scrolling (bottom=%.1f)" % (cons.position.y + cons.size.y))
	else:
		_pass("Player Actions fit without scrolling above secondary info")
	scroll.queue_free()


func _find_target_use_button(tag: String) -> Button:
	var host := _screen.find_child("TargetsContent", true, false)
	if host == null:
		return null
	for panel in host.get_children():
		var blob := _node_text(panel)
		if UiLabels.nation(tag) in blob or tag in blob:
			for btn in _buttons_under(panel):
				if btn.text in ["Use", "Selected"]:
					return btn
	return null


func _find_any_target_use_button(home_tag: Variant) -> Button:
	var host := _screen.find_child("TargetsContent", true, false)
	if host == null:
		return null
	var home := str(home_tag)
	for panel in host.get_children():
		var blob := _node_text(panel)
		if home != "" and (UiLabels.nation(home) in blob or home in blob):
			continue
		for btn in _buttons_under(panel):
			if btn.text == "Use":
				return btn
	return null


func _find_direct_assign_button() -> Button:
	var list := _screen.find_child("MissionsList", true, false)
	if list == null:
		return null
	for btn in _buttons_under(list):
		if btn.name == "AssignMissionCardButton" or btn.text == "Assign":
			var tm := root.get_node_or_null("TechnologyManager")
			if tm != null and tm.has_method("mission_requires_tech_target"):
				var card := btn.get_parent()
				while card != null and not (card is PanelContainer):
					card = card.get_parent()
				var mid := ""
				if card != null:
					mid = str(card.get_meta("mission_id", ""))
				if not mid.is_empty() and bool(tm.call("mission_requires_tech_target", mid)):
					continue
			return btn
	return null


func _find_mission_picker() -> Node:
	if root == null:
		return null
	return root.find_child("MissionPickerPopup", true, false)


func _buttons_under(n: Node) -> Array[Button]:
	var out: Array[Button] = []
	if n == null:
		return out
	if n is Button:
		out.append(n as Button)
	for child in n.get_children():
		out.append_array(_buttons_under(child))
	return out


func _node_text(n: Node) -> String:
	var bits: PackedStringArray = []
	_collect_label_text(n, bits)
	return " ".join(bits)


func _cleanup() -> void:
	if _screen != null and is_instance_valid(_screen):
		_screen.queue_free()
		_screen = null
