extends SceneTree

## RC5 4K playtest: global tooltip anchor, shared panel scrollbars,
## Agents Close/target UX, inline Leader Assignment (no modal picker).
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessRc5PanelTooltipUxTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const UHD_SIZE := Vector2i(3840, 2160)
const SPEED_BAR := Rect2(0.0, 0.0, 280.0, 48.0)
const FLUSH_FRAMES := 8
const SRC_THEME := "res://scripts/ui/RetrowaveTheme.gd"
const SRC_PICKER := "res://scripts/ui/DesignPickerPopup.gd"
const SRC_LEADERS := "res://scripts/ui/LeaderAssignmentScreen.gd"
const SRC_AGENTS := "res://scripts/ui/AgentAssignmentScreen.gd"
const SRC_SPIRITS := "res://scripts/ui/NationalSpiritsScreen.gd"
const SRC_DRAG := "res://scripts/ui/DraggablePanel.gd"
const SRC_SCROLL := "res://scripts/ui/PanelScroll.gd"
const SRC_MOUNT := "res://scripts/ui/ProvinceHudMount.gd"
const SRC_RENDERER := "res://scripts/map/MapRenderer.gd"
const SRC_LABELS := "res://scripts/ui/UiLabels.gd"

var _failures: int = 0
var _agents: Control = null
var _leaders: Control = null
var _spirits: Control = null
var _picker: Window = null


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	_cleanup()
	var ok := _failures == 0
	print("HeadlessRc5PanelTooltipUxTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessRc5PanelTooltipUxTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessRc5PanelTooltipUxTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessRc5PanelTooltipUxTest: ", msg)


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


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	_test_source_needles()
	_test_decision_titles()
	_test_zero_modifier_filter()
	await _test_tooltip_anchor_resolutions()
	await _test_agents_panel()
	await _test_national_spirits_panel()
	await _test_leaders_inline()
	await _test_province_scroll()
	await _test_design_picker_tooltip()


func _test_source_needles() -> void:
	var theme := _read(SRC_THEME)
	var picker_src := _read(SRC_PICKER)
	var lead := _read(SRC_LEADERS)
	var agents := _read(SRC_AGENTS)
	var spirits := _read(SRC_SPIRITS)
	var drag := _read(SRC_DRAG)
	var scroll := _read(SRC_SCROLL)
	var mount := _read(SRC_MOUNT)
	var renderer := _read(SRC_RENDERER)
	var labels := _read(SRC_LABELS)
	if theme.is_empty() or lead.is_empty() or agents.is_empty():
		_fail("RC5 source files missing")
		return
	if "tooltip_embedder_viewport" not in theme or "place_tooltip_popup" not in theme:
		_fail("RetrowaveTheme missing embedder tooltip placement")
	elif "get_mouse_position()" in _slice_func(theme, "place_tooltip_popup"):
		_fail("place_tooltip_popup still reads tooltip-window mouse")
	elif "tooltip_rect_in_place_space" not in theme:
		_fail("tooltip Window/subwindow coord conversion missing")
	elif "promote_tooltip_popup" in theme:
		_fail("promote_tooltip_popup still reparents engine PopupPanel")
	elif "move_to_foreground" in theme:
		_fail("RetrowaveTheme still calls deprecated move_to_foreground")
	elif "bind_picker_tooltip" not in picker_src or "PickerTooltipOverlay" not in picker_src:
		_fail("DesignPickerPopup missing in-window overlay tooltip")
	else:
		_pass("global tooltip placement uses embedder viewport; picker overlay (no reparent)")
	if "LeaderPickerPopup.open_picker" in lead:
		_fail("LeaderAssignmentScreen still opens LeaderPickerPopup")
	elif "_select_national_position_inline" not in lead:
		_fail("LeaderAssignmentScreen missing inline slot selection")
	elif 'assign_btn.visible = not is_national' not in lead:
		_fail("National Assign hide needle missing")
	elif "Assign Role" not in lead:
		_fail("row Assign Role label missing")
	elif "_selected_position_key.is_empty()" not in _slice_func(lead, "_on_assign_pressed"):
		_fail("row Assign still always opens FormationPicker")
	else:
		_pass("Leader Assignment is inline; National Assign still hidden; row Assign Role wired")
	if "_selected_target_tag = \"\"" not in _slice_func(agents, "_on_target_selected"):
		_fail("Agents target click does not deselect")
	elif "_update_feedback_hint" not in _slice_func(agents, "_on_target_selected"):
		_fail("_on_target_selected dropped _update_feedback_hint")
	elif "clip_text = false" not in agents:
		_fail("Agents Close clip_text=false missing")
	elif "min_panel_size = Vector2(980" not in agents:
		_fail("Agents min_panel_size.x not raised to protect Recruit Agent")
	else:
		_pass("Agents target toggle + Close clip_text=false + min width")
	if "_point_on_resize_grip" not in drag or "_begin_resize" not in drag:
		_fail("DraggablePanel resize grip is not wired through _input")
	elif "PanelScroll.harden" not in drag or "PanelScroll.harden" not in spirits:
		_fail("shared PanelScroll.harden not wired")
	elif "PanelScroll.harden" not in mount:
		_fail("ProvinceHudMount does not harden InfoScroll")
	elif scroll.is_empty() or "apply_wheel" not in scroll:
		_fail("PanelScroll helper missing")
	else:
		_pass("shared ScrollContainer helper wired on Agents/Spirits/Leaders/Province")
	if "decision_title" not in labels or "choice_title" not in _read("res://scripts/core/OpeningDecisionsDomain.gd"):
		_fail("decision title lookup missing")
	else:
		_pass("opening-decision ids have catalog title lookup")
	if "TIER1_NAMES" in renderer:
		_fail("MapRenderer.gd was edited")
	elif "ends_with(\"Screen\")" not in renderer or "ScrollContainer" not in _slice_func(renderer, "_wheel_should_zoom_map"):
		_fail("MapRenderer wheel-over-UI guard missing (do not edit MapRenderer)")
	else:
		_pass("MapRenderer.gd unedited; wheel still yields to Screen/ScrollContainer")


func _test_decision_titles() -> void:
	var titled := UiLabels.decision_title("ita_autarky_iri")
	var spaced := UiLabels.decision_title("ita autarky iri")
	if titled != "IRI Autarky Drive":
		_fail("ita_autarky_iri title is '%s' want IRI Autarky Drive" % titled)
	elif spaced != "IRI Autarky Drive":
		_fail("ita autarky iri title is '%s' want IRI Autarky Drive" % spaced)
	else:
		_pass("ita_autarky_iri humanizes to IRI Autarky Drive")
	var nsm := root.get_node_or_null("NationalSpiritManager")
	if nsm != null and nsm.has_method("_temporary_effect_row"):
		var row: Dictionary = nsm.call(
			"_temporary_effect_row",
			{
				"source": "event",
				"source_detail": "ita_autarky_iri",
				"modifiers": {"factory_output": 0.05},
				"remaining_months": 12,
				"duration_months": 12,
			}
		)
		var label := str(row.get("source_label", ""))
		if "ita autarky iri" in label.to_lower() or "ita_autarky_iri" in label:
			_fail("National Spirits source_label leaked raw id: %s" % label)
		elif "IRI Autarky Drive" not in label:
			_fail("National Spirits source_label missing catalog title: %s" % label)
		else:
			_pass("National Spirits row uses IRI Autarky Drive")
	var snake := UiLabels.decision_title("some_other_choice_id")
	if snake.to_lower() == "some_other_choice_id" or "_" in snake:
		_fail("fallback decision id still snake_case: %s" % snake)
	else:
		_pass("unknown decision ids title-case instead of leaking snake_case")


func _test_zero_modifier_filter() -> void:
	if not NationalModifierDisplay.is_zero_display_text("+0%"):
		_fail("+0% is not treated as a zero display value")
		return
	var zero_row := {
		"name": "Agent passive",
		"source_label": "Agents",
		"modifier_details": [
			{"label": "Ascendancy", "value_text": "+0%", "value": 0.001},
			{"label": "Output Multiplier", "value_text": "+0%", "value": 0.0},
		],
		"modifier_lines": PackedStringArray(["Ascendancy: +0%", "Output Multiplier: +0%"]),
	}
	if NationalModifierDisplay.row_has_visible_modifiers(zero_row):
		_fail("+0% agent passive row still counts as visible")
	else:
		_pass("+0% agent passive cards are omitted")
	var live := {
		"name": "Intelligence network",
		"source_label": "Active agents",
		"modifier_lines": PackedStringArray(["Rook on roster"]),
	}
	if not NationalModifierDisplay.row_has_visible_modifiers(live):
		_fail("Active agents fallback row was hidden")
	else:
		_pass("Active agents presence chip still visible")


func _rect_inside(r: Rect2, vp: Rect2) -> bool:
	if r.size.x < 1.0 or r.size.y < 1.0:
		return false
	return (
		r.position.x + 0.01 >= vp.position.x
		and r.position.y + 0.01 >= vp.position.y
		and r.position.x + r.size.x <= vp.position.x + vp.size.x + 0.01
		and r.position.y + r.size.y <= vp.position.y + vp.size.y + 0.01
	)


func _rect_inside_outer(inner: Rect2, outer: Rect2) -> bool:
	if inner.size.x < 1.0 or inner.size.y < 1.0:
		return false
	return (
		inner.position.x + 0.5 >= outer.position.x
		and inner.position.y + 0.5 >= outer.position.y
		and inner.end.x <= outer.end.x + 1.5
		and inner.end.y <= outer.end.y + 1.5
	)


func _rect_inside_x(inner: Rect2, outer: Rect2) -> bool:
	if inner.size.x < 1.0 or inner.size.y < 1.0:
		return false
	return inner.position.x + 0.5 >= outer.position.x and inner.end.x <= outer.end.x + 1.5


func _control_fits_panel(ctrl: Control, panel: Control) -> bool:
	if ctrl == null or panel == null:
		return false
	var ir := ctrl.get_global_rect()
	var pr := panel.get_global_rect()
	if not _rect_inside_x(ir, pr):
		return false
	if _rect_inside_outer(ir, pr):
		return true
	var n: Node = ctrl
	while n != null and n != panel:
		if n is ScrollContainer:
			return _rect_inside_outer((n as Control).get_global_rect(), pr)
		n = n.get_parent()
	return _rect_inside_outer(ir, pr)


func _overlaps_speed_bar(r: Rect2) -> bool:
	return r.intersects(SPEED_BAR) and r.position.x < 12.0 and r.position.y < 12.0


func _place_tooltip_at(vp: Rect2, anchor: Rect2, label: String) -> Rect2:
	var theme_script := load(SRC_THEME)
	var pop := PopupPanel.new()
	pop.theme_type_variation = "TooltipPanel"
	pop.position = Vector2i(0, 0)
	var lab := Label.new()
	lab.theme_type_variation = "TooltipLabel"
	lab.text = label
	pop.add_child(lab)
	root.add_child(pop)
	theme_script.call("dress_tooltip_popup", pop)
	var placed: Rect2 = theme_script.call("place_tooltip_popup", pop, vp, anchor)
	pop.queue_free()
	return placed


func _test_tooltip_anchor_resolutions() -> void:
	var theme_script := load(SRC_THEME)
	if theme_script == null or not theme_script.has_method("place_tooltip_popup"):
		_fail("place_tooltip_popup missing")
		return
	for pair in [[PLAY_SIZE, 1.0], [PLAY_SIZE, 2.0], [UHD_SIZE, 1.0], [UHD_SIZE, 2.0]]:
		var sz: Vector2i = pair[0]
		var scale: float = pair[1]
		var vp := Rect2(0, 0, float(sz.x) / scale, float(sz.y) / scale)
		var orphan: Rect2 = _place_tooltip_at(vp, Rect2(), "Domestic · 1936")
		if not _rect_inside(orphan, vp):
			_fail("orphan tooltip left viewport at %sx%s scale %.1f %s" % [sz.x, sz.y, scale, str(orphan)])
			return
		if _overlaps_speed_bar(orphan):
			_fail("orphan tooltip spawned on speed bar at %s" % str(orphan))
			return
		var anc := Rect2(vp.size.x * 0.42, vp.size.y * 0.38, 120.0, 28.0)
		var near: Rect2 = _place_tooltip_at(vp, anc, "Italo Balbo\nChief of Air Force")
		if not _rect_inside(near, vp):
			_fail("anchored tooltip left viewport %s" % str(near))
			return
		if _overlaps_speed_bar(near):
			_fail("anchored tooltip jumped to (0,0) %s" % str(near))
			return
		var dx := absf(near.position.x - anc.position.x)
		var dy := absf(near.position.y - (anc.position.y + anc.size.y))
		if dx > vp.size.x * 0.5 and dy > 80.0:
			_fail("tooltip not near hovered control %s vs %s" % [str(near), str(anc)])
			return
	_pass("tooltips clamp inside 1280×800 and 3840×2160 (scale 1.0–2.0), never (0,0)")
	var pop := PopupPanel.new()
	pop.theme_type_variation = "TooltipPanel"
	pop.position = Vector2i(0, 0)
	root.add_child(pop)
	var resolved: Rect2 = theme_script.call("resolve_tooltip_anchor", pop, Rect2())
	if resolved.position == Vector2.ZERO and resolved.size == Vector2.ZERO:
		_fail("resolve_tooltip_anchor returned empty")
	elif resolved.position.x < 12.0 and resolved.position.y < 12.0:
		_fail("resolve_tooltip_anchor still (0,0) %s" % str(resolved))
	else:
		_pass("resolve_tooltip_anchor rejects Window (0,0) mouse")
	pop.queue_free()
	await _flush()


func _assert_scroll_hardened(scroll: ScrollContainer, label: String) -> void:
	if scroll == null:
		_fail("%s ScrollContainer missing" % label)
		return
	if scroll.size_flags_vertical != Control.SIZE_EXPAND_FILL and scroll.custom_minimum_size.y < 48.0:
		_fail("%s scroll has no expand/min height" % label)
		return
	if not scroll.clip_contents:
		_fail("%s scroll clip_contents is false" % label)
		return
	if scroll.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		_fail("%s scroll mouse_filter IGNORE (map will steal wheel)" % label)
		return
	if scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
		_fail("%s vertical scroll disabled" % label)
		return
	_pass("%s ScrollContainer hardened (min=%.0f clip=%s)" % [label, scroll.custom_minimum_size.y, str(scroll.clip_contents)])


func _walk_blocks_map_zoom(from: Node) -> bool:
	var n: Node = from
	while n != null:
		var nn := str(n.name)
		if n is ScrollContainer:
			return true
		if nn.ends_with("Screen") or nn.ends_with("Popup") or nn == "InfoPanel":
			return true
		n = n.get_parent()
	return false


func _test_agents_panel() -> void:
	var packed: PackedScene = load("res://scenes/ui/AgentAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("AgentAssignmentScreen.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("AgentAssignmentScreen instantiate failed")
		return
	_agents = inst as Control
	_agents.name = "AgentAssignmentScreen"
	if "country_tag" in _agents:
		_agents.set("country_tag", "GER")
	root.add_child(_agents)
	await _flush()
	var close_btn := _agents.find_child("CloseButton", true, false) as Button
	if close_btn == null:
		_fail("Agents CloseButton missing")
		return
	if close_btn.clip_text:
		_fail("Agents Close clip_text is true")
		return
	_agents.set("user_placed", true)
	var min_sz := Vector2(980, 520)
	if "min_panel_size" in _agents:
		min_sz = _agents.get("min_panel_size") as Vector2
	var start_w: float = _agents.size.x
	if start_w < min_sz.x + 40.0:
		if _agents.has_method("_apply_live_size"):
			_agents.call("_apply_live_size", Vector2(minf(1170.0, start_w + 200.0), maxf(_agents.size.y, min_sz.y)))
		await _flush()
		start_w = _agents.size.x
	var grip := _agents.find_child("ResizeGrip", true, false) as Control
	if grip == null:
		_fail("Agents ResizeGrip missing")
		return
	var at := grip.get_global_rect().get_center()
	if at.x < 8.0:
		at = _agents.get_global_rect().end - Vector2(8.0, 8.0)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = at
	press.global_position = at
	_agents.call("_input", press)
	await _flush()
	var inward := at + Vector2(-(start_w - min_sz.x - 8.0), 0.0)
	var motion := InputEventMouseMotion.new()
	motion.position = inward
	motion.global_position = inward
	_agents.call("_input", motion)
	await _flush()
	var mid_w: float = _agents.size.x
	if mid_w >= start_w - 8.0:
		_fail("Agents resize grip did not shrink live (%.1f -> %.1f)" % [start_w, mid_w])
	elif mid_w + 0.5 < min_sz.x:
		_fail("Agents resize grip shrank below min %.0f (got %.1f)" % [min_sz.x, mid_w])
	else:
		_pass("Agents resize grip shrinks live toward 980 (%.1f -> %.1f)" % [start_w, mid_w])
	var outward := inward + Vector2(160.0, 0.0)
	var motion2 := InputEventMouseMotion.new()
	motion2.position = outward
	motion2.global_position = outward
	_agents.call("_input", motion2)
	await _flush()
	var out_w: float = _agents.size.x
	if out_w <= mid_w + 8.0:
		_fail("Agents resize grip did not grow live (%.1f -> %.1f)" % [mid_w, out_w])
	else:
		_pass("Agents resize grip grows live (%.1f -> %.1f)" % [mid_w, out_w])
	press.pressed = false
	_agents.call("_input", press)
	if _agents.has_method("_apply_live_size"):
		_agents.call("_apply_live_size", min_sz)
	if _agents.has_method("_on_panel_resized"):
		_agents.call("_on_panel_resized")
	await _flush()
	await _flush()
	var panel_rect := _agents.get_global_rect()
	var close_rect := close_btn.get_global_rect()
	if close_rect.end.x > panel_rect.end.x + 1.0:
		_fail(
			"Agents Close clips past panel (close.end.x=%.1f panel.end.x=%.1f)"
			% [close_rect.end.x, panel_rect.end.x]
		)
	elif close_btn.size.x < 40.0:
		_fail("Agents Close width %.1f collapsed" % close_btn.size.x)
	elif close_btn.clip_text:
		_fail("Agents Close clip_text is true after min resize")
	else:
		_pass("Agents Close stays inside panel on resize (end.x=%.1f<=%.1f)" % [close_rect.end.x, panel_rect.end.x])
	var recruit := _agents.find_child("RecruitButton", true, false) as Button
	if recruit == null:
		_fail("Recruit Agent button missing")
	elif recruit.clip_text:
		_fail("Recruit Agent clip_text is true")
	elif not _rect_inside_outer(recruit.get_global_rect(), panel_rect):
		_fail("Recruit Agent clipped outside Agents panel")
	elif recruit.size.x + 0.5 < 80.0:
		_fail("Recruit Agent width %.1f collapsed to Re" % recruit.size.x)
	else:
		_pass("Recruit Agent stays unclipped at Agents min width")
	var cat := _agents.find_child("MissionCategoryFilter", true, false) as OptionButton
	if cat == null:
		_fail("All Categories filter missing")
	elif cat.item_count > 0 and cat.get_item_text(0) != "All Categories":
		_fail("Mission filter item 0 is '%s' not All Categories" % cat.get_item_text(0))
	elif not _rect_inside_outer(cat.get_global_rect(), panel_rect):
		_fail("All Categories clipped outside Agents panel")
	elif cat.size.x + 0.5 < 120.0:
		_fail("All Categories width %.1f collapsed to All Ca" % cat.size.x)
	else:
		_pass("All Categories stays unclipped at Agents min width")
	var targets := _agents.get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/TargetsColumn/TargetsList"
	) as ScrollContainer
	_assert_scroll_hardened(targets, "Agents Target Countries")
	var agents_list := _agents.get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AgentsColumn/AgentsList"
	) as ScrollContainer
	_assert_scroll_hardened(agents_list, "Agents roster")
	if agents_list != null and not _walk_blocks_map_zoom(agents_list):
		_fail("Agents roster would not block map zoom")
	else:
		_pass("Agents panel name/ScrollContainer blocks map-zoom walk")
	await _assert_target_deselect()
	await _assert_agents_zero_effects()
	var hover := close_btn
	var tip := _place_tooltip_at(
		Rect2(Vector2.ZERO, Vector2(PLAY_SIZE)),
		hover.get_global_rect(),
		hover.tooltip_text if not hover.tooltip_text.is_empty() else "Close Agents"
	)
	if _overlaps_speed_bar(tip):
		_fail("Agents hover tooltip spawned at (0,0)")
	else:
		_pass("Agents hover tooltip anchors near Close, not speed bar")


func _assert_target_deselect() -> void:
	if _agents == null:
		return
	var host := _agents.find_child("TargetsContent", true, false)
	if host == null:
		_fail("TargetsContent missing")
		return
	var use_btn: Button = null
	for panel in host.get_children():
		for child in _buttons_under(panel):
			if child.text == "Use":
				use_btn = child
				break
		if use_btn != null:
			break
	if use_btn == null:
		_fail("no Target Country Use button to toggle")
		return
	use_btn.pressed.emit()
	await _flush()
	var selected := str(_agents.get("_selected_target_tag"))
	if selected.is_empty():
		_fail("clicking Use did not select a target")
		return
	host = _agents.find_child("TargetsContent", true, false)
	var sel_btn: Button = null
	for panel2 in host.get_children():
		for child2 in _buttons_under(panel2):
			if child2.text == "Selected":
				sel_btn = child2
				break
		if sel_btn != null:
			break
	if sel_btn == null:
		_fail("Selected target button missing after Use")
		return
	sel_btn.pressed.emit()
	await _flush()
	if str(_agents.get("_selected_target_tag")).strip_edges() != "":
		_fail("clicking Selected did not deselect target (now %s)" % str(_agents.get("_selected_target_tag")))
	else:
		_pass("clicking the selected Target Country deselects it")


func _assert_agents_zero_effects() -> void:
	if _agents == null:
		return
	var data: Object = _agents.get("current_data")
	if data == null:
		_fail("Agents current_data missing")
		return
	var rows: Array = data.get("national_effects")
	var seeded: Array[Dictionary] = []
	for existing in rows:
		if typeof(existing) == TYPE_DICTIONARY:
			seeded.append(existing as Dictionary)
	seeded.append({
		"name": "Agent passive",
		"source_label": "Agents",
		"modifier_details": [{"label": "Ascendancy", "value_text": "+0%", "value": 0.0}],
		"modifier_lines": PackedStringArray(["Ascendancy: +0%"]),
	})
	seeded.append({
		"name": "Factory drive",
		"source_label": "Focus",
		"modifier_details": [{"label": "Factory output", "value_text": "+12%", "value": 0.12}],
		"modifier_lines": PackedStringArray(["Factory output: +12%"]),
	})
	var live_effects: Array = data.get("national_effects")
	live_effects.clear()
	for row in seeded:
		live_effects.append(row)
	if _agents.has_method("_populate_national_effects"):
		_agents.call("_populate_national_effects")
	await _flush()
	var blob := _collect_text(_agents.find_child("NationalEffectsList", true, false))
	if "Ascendancy: +0%" in blob or blob.contains("+0%"):
		_fail("Agents National Effects still shows +0% cards: %s" % blob)
	elif "Factory output: +12%" not in blob and "Factory drive" not in blob:
		_fail("Agents National Effects hid the real +12% card")
	else:
		_pass("Agents National Effects hides +0% and keeps real effects")


func _test_national_spirits_panel() -> void:
	var packed: PackedScene = load("res://scenes/ui/NationalSpiritsScreen.tscn") as PackedScene
	if packed == null:
		_fail("NationalSpiritsScreen.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("NationalSpiritsScreen instantiate failed")
		return
	_spirits = inst as Control
	_spirits.name = "NationalSpiritsScreen"
	if "country_tag" in _spirits:
		_spirits.set("country_tag", "ITA")
	root.add_child(_spirits)
	await _flush()
	var main_scroll := _spirits.get_node_or_null("MarginContainer/VBoxContainer/MainScroll") as ScrollContainer
	_assert_scroll_hardened(main_scroll, "National Spirits")
	var data := NationalSpiritsScreenData.new()
	data.temporary_effects.clear()
	data.temporary_effects.append({
		"effect_id": "zero_passive",
		"name": "Agent passive",
		"source_label": "Agents",
		"is_debuff": false,
		"modifier_details": [
			{"label": "Ascendancy", "value_text": "+0%", "value": 0.0},
			{"label": "Prestige", "value_text": "+0%", "value": 0.0},
			{"label": "Output Multiplier", "value_text": "+0%", "value": 0.0},
			{"label": "Resource Output Multiplier", "value_text": "+0%", "value": 0.0},
			{"label": "Army Org Factor", "value_text": "+0%", "value": 0.0},
		],
		"modifier_lines": PackedStringArray([
			"Ascendancy +0%",
			"Output Multiplier +0%",
		]),
		"tooltip_text": "zero",
	})
	data.temporary_effects.append({
		"effect_id": "iri",
		"name": "IRI Autarky Drive",
		"source_label": "Opening Decision — IRI Autarky Drive",
		"is_debuff": false,
		"modifier_details": [
			{"label": "Factory output", "value_text": "+5%", "value": 0.05},
		],
		"modifier_lines": PackedStringArray(["Factory output: +5%"]),
		"tooltip_text": "IRI Autarky Drive",
	})
	_spirits.set("current_data", data)
	if _spirits.has_method("_populate_lists"):
		_spirits.call("_populate_lists")
	await _flush()
	var temp_blob := _collect_text(_spirits.find_child("TemporaryList", true, false))
	if "ita autarky iri" in temp_blob.to_lower():
		_fail("National Spirits leaked raw ita autarky iri")
	elif "+0%" in temp_blob:
		_fail("National Spirits still shows +0% agent passives: %s" % temp_blob)
	elif "IRI Autarky Drive" not in temp_blob:
		_fail("National Spirits missing IRI Autarky Drive card")
	else:
		_pass("National Spirits hides +0% passives and shows IRI Autarky Drive")


func _test_leaders_inline() -> void:
	var packed: PackedScene = load("res://scenes/ui/LeaderAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("LeaderAssignmentScreen.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("LeaderAssignmentScreen instantiate failed")
		return
	_leaders = inst as Control
	_leaders.name = "LeaderAssignmentScreen"
	if "country_tag" in _leaders:
		_leaders.set("country_tag", "GER")
	root.add_child(_leaders)
	await _flush()
	if _leaders.has_method("refresh_screen"):
		_leaders.call("refresh_screen")
	await _flush()
	var leaders_scroll := _leaders.get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/AvailableLeadersList"
	) as ScrollContainer
	_assert_scroll_hardened(leaders_scroll, "Leaders available")
	var before_pickers := _count_named("LeaderPickerPopup")
	if not _leaders.has_method("_select_national_position_inline"):
		_fail("_select_national_position_inline missing")
		return
	_leaders.call("_select_national_position_inline", "chief_of_army", false)
	await _flush()
	if _count_named("LeaderPickerPopup") != before_pickers:
		_fail("Chief of Army opened LeaderPickerPopup")
		return
	if str(_leaders.get("_selected_position_key")) != "chief_of_army":
		_fail("Chief of Army did not highlight inline")
		return
	var army_card := _leaders.find_child("NationalPosition_chief_of_army", true, false) as Control
	if army_card == null:
		_fail("Chief of Army card missing")
		return
	if army_card.modulate == Color.WHITE:
		_fail("selected National Position card is not highlighted")
	else:
		_pass("Chief of Army highlights inline with no modal")
	var detail := _leaders.find_child("DetailLabel", true, false) as Label
	if detail == null or "Chief of Army" not in detail.text:
		_fail("detail pane missing selected-slot prompt")
	var eligible := _leader_ids_on_list()
	if eligible.is_empty():
		_fail("no eligible leaders for Chief of Army")
		return
	var lm := root.get_node_or_null("LeaderManager")
	for lid in eligible:
		if lm != null and lm.has_method("can_assign_national_position"):
			var check: Dictionary = lm.call("can_assign_national_position", "GER", "chief_of_army", lid)
			if not bool(check.get("can_assign", false)):
				_fail("Available Leaders still lists ineligible %s" % lid)
				return
	_pass("Available Leaders filtered to Chief of Army eligible candidates")
	var pick := eligible[0]
	_leaders.call("_show_role_preview", pick)
	await _flush()
	detail = _leaders.find_child("DetailLabel", true, false) as Label
	var body := detail.text if detail != null else ""
	if "%" not in body:
		_fail("role preview missing %% bonuses: %s" % body)
	elif "Land combat" not in body and "Organization" not in body:
		_fail("role preview missing concrete combat/org lines: %s" % body)
	elif "A:" in body and "D:" in body and "Land combat" not in body:
		_fail("role preview still only raw A/D/L/P")
	else:
		_pass("right-hand pane shows concrete %% role benefits")
	if " vs " in body or "same as" in body or "Vacant" in str(army_card.get("text")):
		_pass("role preview includes occupant comparison when present")
	var assign_btn := _leaders.find_child("InlineAssignButton", true, false) as Button
	if assign_btn == null:
		_fail("one-click Assign button missing from detail pane")
		return
	assign_btn.pressed.emit()
	await _flush()
	await _flush()
	if _count_named("LeaderPickerPopup") != before_pickers:
		_fail("inline assign opened LeaderPickerPopup")
		return
	var occupant: Object = null
	if lm != null and lm.has_method("get_country_position_leader"):
		occupant = lm.call("get_country_position_leader", "GER", "chief_of_army")
	if occupant == null or str(occupant.get("leader_id")) != pick:
		_fail("one-click assign did not set Chief of Army")
	else:
		_pass("one-click inline assign updated Chief of Army")
	for other_key in ["chief_of_navy", "chief_of_air_force", "officer_training"]:
		_leaders.call("_select_national_position_inline", other_key, false)
		await process_frame
		if _count_named("LeaderPickerPopup") != before_pickers:
			_fail("%s opened a modal picker" % other_key)
			return
	_pass("Navy / Air Force / Officer Training stay inline (no modal)")
	await _test_r1_row_assign_and_clip()


func _test_r1_row_assign_and_clip() -> void:
	if _leaders == null:
		return
	DisplayServer.window_set_size(PLAY_SIZE)
	if root is Window:
		(root as Window).size = PLAY_SIZE
	if "country_tag" in _leaders:
		_leaders.set("country_tag", "ITA")
	_leaders.set("_selected_position_key", "")
	_leaders.set("_selected_leader_id", "")
	if _leaders.has_method("refresh_screen"):
		_leaders.call("refresh_screen")
	await _flush()
	_leaders.set("user_placed", true)
	_leaders.global_position = Vector2(40, 52)
	if _leaders.has_method("_apply_live_size"):
		_leaders.call("_apply_live_size", Vector2(1080, 660))
	if _leaders.has_method("_layout_leader_columns"):
		_leaders.call("_layout_leader_columns")
	await _flush()
	var before_form := _count_named("FormationPickerPopup")
	_leaders.call("_select_national_position_inline", "chief_of_air_force", false)
	await _flush()
	if _count_named("FormationPickerPopup") != before_form or _count_named("LeaderPickerPopup") > 0:
		_fail("Chief of Air Force row-assign setup opened a modal")
		return
	var host := _leaders.find_child("AvailableLeadersContent", true, false)
	if host == null:
		_fail("AvailableLeadersContent missing for row Assign")
		return
	var row_btn: Button = null
	var name_btn: Button = null
	var fallback_btn: Button = null
	var fallback_name: Button = null
	for row in host.get_children():
		var row_assign: Button = null
		var row_name: Button = null
		var is_balbo := false
		for b in _buttons_under(row):
			if "Balbo" in b.text:
				is_balbo = true
				row_name = b
			if b.flat and row_name == null and b.text.strip_edges() != "" and b.text != "Assign Role":
				row_name = b
			if b.name == "RowAssignButton" or b.text == "Assign Role":
				row_assign = b
		if is_balbo and row_assign != null:
			row_btn = row_assign
			name_btn = row_name
			break
		if fallback_btn == null and row_assign != null and row_assign.visible and not row_assign.disabled:
			fallback_btn = row_assign
			fallback_name = row_name
	if row_btn == null:
		row_btn = fallback_btn
		name_btn = fallback_name
	if row_btn == null:
		_fail("no Assign Role row button while Chief of Air Force is selected")
		return
	if name_btn != null:
		if str(name_btn.tooltip_text).strip_edges().is_empty():
			_fail("Italo Balbo / leader name has empty tooltip_text")
		else:
			var name_tip := _place_tooltip_at(
				Rect2(Vector2.ZERO, Vector2(PLAY_SIZE)),
				name_btn.get_global_rect(),
				name_btn.tooltip_text
			)
			if _overlaps_speed_bar(name_tip) or name_tip.size.x < 8.0:
				_fail("leader-row tooltip suppressed or at (0,0)")
			else:
				_pass("Italo Balbo / leader-row tooltip visible near name, not (0,0)")
	row_btn.pressed.emit()
	await _flush()
	await _flush()
	if _count_named("FormationPickerPopup") != before_form:
		_fail("row Assign opened Assign ... to Formation modal")
		return
	if _count_named("LeaderPickerPopup") > 0:
		_fail("row Assign opened LeaderPickerPopup")
		return
	var lm := root.get_node_or_null("LeaderManager")
	var occupant: Object = null
	if lm != null and lm.has_method("get_country_position_leader"):
		occupant = lm.call("get_country_position_leader", "ITA", "chief_of_air_force")
	if occupant == null:
		_fail("row Assign did not set Chief of Air Force")
		return
	_pass("row Assign posted eligible leader to Chief of Air Force with no Formation modal")
	await _flush()
	var panel_rect := _leaders.get_global_rect()
	var view := Rect2(Vector2.ZERO, Vector2(PLAY_SIZE))
	if panel_rect.end.x > view.end.x + 1.5:
		_fail("Leader Assignment panel overflowed viewport right edge (end.x=%.1f)" % panel_rect.end.x)
	var spirits_btn: Button = null
	for b3 in _buttons_under(_leaders):
		if b3.text == "National Spirits":
			spirits_btn = b3
			break
	if spirits_btn == null:
		_fail("National Spirits button missing after preview")
	elif spirits_btn.clip_text:
		_fail("National Spirits clip_text is true")
	elif not _rect_inside_outer(spirits_btn.get_global_rect(), panel_rect):
		_fail("National Spirits clipped to Na / outside panel")
	elif spirits_btn.size.x + 0.5 < 110.0:
		_fail("National Spirits width %.1f collapsed" % spirits_btn.size.x)
	else:
		_pass("National Spirits stays fully inside Leader Assignment at 1280×800")
	var cadet := _leaders.find_child("GenerateCadetButton", true, false) as Button
	if cadet == null:
		_fail("Generate Cadet missing after preview")
	elif cadet.clip_text:
		_fail("Generate Cadet clip_text is true")
	elif "Prestige" not in cadet.text:
		_fail("Generate Cadet label truncated ('%s')" % cadet.text)
	elif not _rect_inside_outer(cadet.get_global_rect(), panel_rect):
		_fail("Generate Cadet (-3 Prestige) clipped outside panel")
	else:
		_pass("Generate Cadet (-3 Prestige) stays inside panel at 1280×800")
	var detail := _leaders.find_child("DetailLabel", true, false) as Label
	if detail == null:
		_fail("detail pane missing after row assign")
	elif not _rect_inside_outer(detail.get_global_rect(), panel_rect):
		_fail("detail text overflowed the Leader Assignment right edge")
	else:
		_pass("detail text stays inside panel after leader preview")
	var inline := _leaders.find_child("InlineAssignButton", true, false) as Button
	var level_btns: Array[Button] = []
	var traits_box := _leaders.find_child("DetailTraitsVBox", true, false)
	if traits_box != null:
		for b4 in _buttons_under(traits_box):
			if "Level Up" in b4.text:
				level_btns.append(b4)
	if inline != null and not _control_fits_panel(inline, _leaders):
		var ir := inline.get_global_rect()
		_fail(
			"inline Assign Role control clipped at right edge (btn=%s panel=%s)"
			% [str(ir), str(panel_rect)]
		)
	elif not level_btns.is_empty() and not _control_fits_panel(level_btns[0], _leaders):
		var lr := level_btns[0].get_global_rect()
		_fail(
			"level-up control clipped at right edge (btn=%s panel=%s)"
			% [str(lr), str(panel_rect)]
		)
	else:
		_pass("inline assign / level-up controls stay inside panel")
	_leaders.set("_selected_position_key", "")
	_leaders.set("_selected_leader_id", "")
	if _leaders.has_method("_clear_inline_assign_button"):
		_leaders.call("_clear_inline_assign_button")
	if _leaders.has_method("_populate_available_leaders"):
		_leaders.call("_populate_available_leaders")
	await _flush()
	var form_btn: Button = null
	host = _leaders.find_child("AvailableLeadersContent", true, false)
	if host == null:
		_fail("AvailableLeadersContent missing for Formation Assign")
		return
	for row3 in host.get_children():
		for b5 in _buttons_under(row3):
			if b5.text == "Assign" and b5.visible and not b5.disabled:
				form_btn = b5
				break
		if form_btn != null:
			break
	if form_btn == null:
		_fail("Formation Assign missing when no National Position is active")
		return
	form_btn.pressed.emit()
	await _flush()
	await _flush()
	if _count_named("FormationPickerPopup") <= before_form:
		_fail("row Assign did not open Formation picker with no slot selected")
	else:
		_pass("Formation assignment still works when no National Position is active")
		var pop := root.find_child("FormationPickerPopup", true, false)
		if pop != null:
			pop.queue_free()
	await _flush()


func _test_province_scroll() -> void:
	var host := Control.new()
	host.name = "HudHost"
	host.size = Vector2(360, 520)
	root.add_child(host)
	var panel := PanelContainer.new()
	panel.name = "InfoPanel"
	panel.size = Vector2(360, 520)
	host.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.name = "InfoScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)
	var content := VBoxContainer.new()
	content.name = "InfoContent"
	scroll.add_child(content)
	var mount_script: GDScript = load("res://scripts/ui/ProvinceHudMount.gd") as GDScript
	if mount_script != null and mount_script.has_method("reset_info_scroll"):
		mount_script.call("reset_info_scroll", panel)
	await _flush()
	_assert_scroll_hardened(scroll, "Province InfoScroll")
	if not _walk_blocks_map_zoom(content):
		_fail("Province InfoPanel walk would not block map zoom")
	else:
		_pass("Province InfoPanel/ScrollContainer blocks map zoom")
	host.queue_free()


func _picker_overlay() -> Control:
	if _picker == null:
		return null
	return _picker.find_child("PickerTooltipOverlay", true, false) as Control


func _picker_overlay_label(overlay: Control) -> Label:
	if overlay == null:
		return null
	var named := overlay.find_child("PickerTooltipLabel", true, false) as Label
	if named != null:
		return named
	for c in overlay.get_children():
		if c is Label:
			return c as Label
	return null


func _assert_picker_overlay_front(hovered: Control, expect_text: String, label: String) -> void:
	var overlay := _picker_overlay()
	if overlay == null:
		_fail("%s picker overlay missing" % label)
		return
	if not overlay.visible:
		_fail("%s overlay not visible after hover" % label)
		return
	var lab := _picker_overlay_label(overlay)
	var shown := lab.text.strip_edges() if lab != null else ""
	if shown.is_empty():
		_fail("%s overlay text empty" % label)
		return
	if not expect_text.strip_edges().is_empty() and expect_text not in shown and shown not in expect_text:
		_fail("%s overlay text '%s' missing '%s'" % [label, shown.substr(0, 48), expect_text.substr(0, 24)])
		return
	var layer_n := overlay.get_parent()
	var layer_ok := overlay.z_index >= 128
	if layer_n is CanvasLayer:
		layer_ok = (layer_n as CanvasLayer).layer >= 128 or overlay.z_index >= 4096
	if not layer_ok:
		_fail("%s overlay not on front layer (z=%d parent=%s)" % [label, overlay.z_index, str(layer_n)])
		return
	var placed := overlay.get_rect()
	var bounds := Rect2(Vector2.ZERO, Vector2(_picker.size))
	if bounds.size.x < 8.0:
		bounds.size = Vector2(1120, 640)
	if placed.position.x < 1.0 and placed.position.y < 1.0:
		_fail("%s overlay at (0,0) %s" % [label, str(placed)])
		return
	if not _rect_inside_outer(placed, bounds):
		_fail("%s overlay left picker bounds tip=%s bounds=%s" % [label, str(placed), str(bounds)])
		return
	if hovered != null:
		var anc := hovered.get_rect()
		if hovered != _picker:
			anc = Rect2(hovered.position, hovered.size)
			var g := hovered.get_global_rect()
			if g.size.x >= 1.0:
				anc = g
		var dx := absf(placed.position.x - anc.position.x)
		var dy := absf(placed.position.y - anc.position.y)
		if dx > 420.0 and dy > 220.0:
			_fail("%s overlay not near control (tip %s anc %s)" % [label, str(placed), str(anc)])
			return
	_pass("%s overlay in front of picker, near control, unclipped" % label)


func _test_design_picker_tooltip() -> void:
	var packed: PackedScene = load("res://scenes/ui/DesignPickerPopup.tscn") as PackedScene
	if packed == null:
		_fail("DesignPickerPopup.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Window):
		_fail("DesignPickerPopup instantiate failed")
		return
	_picker = inst as Window
	_picker.set("country_tag", "ITA")
	_picker.always_on_top = true
	root.add_child(_picker)
	_picker.position = Vector2i(80, 80)
	_picker.visible = true
	await _flush()
	var bg := _picker.get_node_or_null("Background") as Control
	if bg != null and bg.mouse_filter != Control.MOUSE_FILTER_STOP:
		_fail("DesignPicker Background mouse_filter is not STOP (Production Details leak)")
	else:
		_pass("DesignPicker Background mouse_filter STOP (no Production Details leak)")
	var origin := _picker.find_child("OriginFilter", true, false) as Control
	if origin == null:
		_fail("OriginFilter missing on DesignPickerPopup")
		_picker.queue_free()
		_picker = null
		return
	if str(origin.get("tooltip_text")).strip_edges() != "":
		_fail("OriginFilter still has engine tooltip_text (would spawn broken PopupPanel)")
	var stored := str(origin.get_meta("picker_tooltip_text", ""))
	if stored.strip_edges().is_empty():
		_fail("OriginFilter picker_tooltip_text meta empty")
		stored = "Origin: Domestic"
	origin.mouse_entered.emit()
	await _flush()
	_assert_picker_overlay_front(origin, "Domestic", "OriginFilter / Domestic")
	origin.mouse_exited.emit()
	await _flush()
	var overlay := _picker_overlay()
	if overlay != null and overlay.visible:
		_fail("OriginFilter overlay still visible after mouse_exited")
	else:
		_pass("OriginFilter overlay hides on mouse_exited")
	var dlist := _picker.find_child("DesignList", true, false) as ItemList
	if dlist == null:
		_fail("DesignList missing on DesignPickerPopup")
		_picker.queue_free()
		_picker = null
		await _flush()
		return
	var n_items := dlist.item_count
	var row_idx := -1
	var i := 0
	while i < n_items:
		var txt := dlist.get_item_text(i)
		if "L3/33" in txt or "Tankette" in txt:
			row_idx = i
			break
		i += 1
	if row_idx < 0:
		i = 0
		while i < n_items:
			if not dlist.is_item_disabled(i) and not dlist.get_item_text(i).strip_edges().is_empty():
				row_idx = i
				break
			i += 1
	if n_items <= 0 or row_idx < 0:
		_pass("design list empty in this boot; Origin overlay still placed")
	else:
		var item_rect := dlist.get_item_rect(row_idx)
		var motion := InputEventMouseMotion.new()
		motion.position = item_rect.position + item_rect.size * 0.5
		dlist.mouse_entered.emit()
		dlist.gui_input.emit(motion)
		await _flush()
		var row_expect := "L3/33 Tankette" if ("L3/33" in dlist.get_item_text(row_idx) or "Tankette" in dlist.get_item_text(row_idx)) else dlist.get_item_text(row_idx).strip_edges()
		_assert_picker_overlay_front(dlist, row_expect, "design-row L3/33 Tankette")
		dlist.mouse_exited.emit()
		await _flush()
		overlay = _picker_overlay()
		if overlay != null and overlay.visible:
			_fail("design-row overlay still visible after mouse_exited")
		else:
			_pass("design-row overlay hides on mouse_exited")
	_picker.queue_free()
	_picker = null
	await _flush()


func _leader_ids_on_list() -> PackedStringArray:
	var out: PackedStringArray = []
	if _leaders == null:
		return out
	var host := _leaders.find_child("AvailableLeadersContent", true, false)
	if host == null:
		return out
	for child in host.get_children():
		if child.has_meta("leader_id"):
			var lid := str(child.get_meta("leader_id"))
			if not lid.is_empty():
				out.append(lid)
	return out


func _count_named(node_name: String) -> int:
	if root == null:
		return 0
	var n := 0
	var found := root.find_child(node_name, true, false)
	if found != null:
		n += 1
	return n


func _buttons_under(n: Node) -> Array[Button]:
	var out: Array[Button] = []
	if n is Button:
		out.append(n as Button)
	for child in n.get_children():
		out.append_array(_buttons_under(child))
	return out


func _collect_text(n: Node) -> String:
	if n == null:
		return ""
	var bits: PackedStringArray = []
	_collect_label_text(n, bits)
	return " ".join(bits)


func _collect_label_text(n: Node, bits: PackedStringArray) -> void:
	if n is Label:
		bits.append((n as Label).text)
	for child in n.get_children():
		_collect_label_text(child, bits)


func _cleanup() -> void:
	if _agents != null and is_instance_valid(_agents):
		_agents.queue_free()
	if _leaders != null and is_instance_valid(_leaders):
		_leaders.queue_free()
	if _spirits != null and is_instance_valid(_spirits):
		_spirits.queue_free()
	if _picker != null and is_instance_valid(_picker):
		_picker.queue_free()
	_agents = null
	_leaders = null
	_spirits = null
	_picker = null
