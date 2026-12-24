extends SceneTree

## P0 Return-to-Title / unit-selection input lockup (M1 RC v2).
## Leftover HistoryBriefingPanel + `_briefing_active` must not keep
## `_gate_map_input(true)` on the next MapRenderer. Stranded root pickers /
## `EoaModalScrim_*` must not trip `modal_blocks_map_nav`. Units-off must
## clear a stuck selection. Pause / Esc / autosave must leave the map ready.
##
##   tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessRttInputLockup1Test.gd

const PLAY_SIZE := Vector2i(1280, 800)
const SRC_MENU := "res://scripts/ui/MainMenu.gd"
const SRC_GUIDE := "res://scripts/ui/tutorial/FirstSessionGuide.gd"
const SRC_BAR := "res://scripts/ui/TopInfoBar.gd"
const SRC_VIEW := "res://scripts/map/MapViewInput.gd"
const SRC_PANEL := "res://scripts/ui/tutorial/HistoryBriefingPanel.gd"

var _failures: int = 0


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	OS.set_environment("EOA_BRIEFING", "0")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessRttInputLockup1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessRttInputLockup1Test: ", msg)


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	_test_source_needles()
	await _test_briefing_gate_cleared_on_session_reset()
	await _test_stranded_popups_and_scrim()
	await _test_units_toggle_clears_selection()
	await _test_pause_esc_autosave_map_ready()
	var ok := _failures == 0
	print("HeadlessRttInputLockup1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessRttInputLockup1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _test_source_needles() -> void:
	var menu := FileAccess.get_file_as_string(SRC_MENU)
	var guide := FileAccess.get_file_as_string(SRC_GUIDE)
	var bar := FileAccess.get_file_as_string(SRC_BAR)
	var view := FileAccess.get_file_as_string(SRC_VIEW)
	var panel := FileAccess.get_file_as_string(SRC_PANEL)
	if menu.find("func reset_session_leftovers") < 0:
		_fail("MainMenu.reset_session_leftovers missing")
		return
	if menu.find('call("reset_session_for_new_game")') < 0:
		_fail("reset_session_leftovers must dismiss FirstSessionGuide")
		return
	if menu.find("DesignPickerPopup") < 0 or menu.find("FormationPickerPopup") < 0:
		_fail("_close_session_root_popups missing picker names")
		return
	if menu.find("LeaderPickerPopup") < 0 or menu.find("RetoolingWarningPopup") < 0:
		_fail("_close_session_root_popups missing leader/retooling popups")
		return
	if menu.find("DomainDesignPopup") < 0 or menu.find("EoaModalScrim") < 0:
		_fail("_close_session_root_popups missing DomainDesignPopup / EoaModalScrim")
		return
	if guide.find("func reset_session_for_new_game") < 0:
		_fail("FirstSessionGuide.reset_session_for_new_game missing")
		return
	if guide.find("func _dismiss_briefing_for_session_reset") < 0:
		_fail("FirstSessionGuide briefing session dismiss missing")
		return
	if guide.find("_briefing_is_holding_map()") < 0:
		_fail("FirstSessionGuide must gate the map only while the briefing holds it")
		return
	if panel.find("func force_dismiss") < 0:
		_fail("HistoryBriefingPanel.force_dismiss missing")
		return
	if bar.find("_hide_unit_card_keep_map_focus") < 0:
		_fail("Units toggle must clear stuck unit selection")
		return
	if bar.find("is_processing_input()") < 0 or bar.find("_handle_escape_key") < 0:
		_fail("TopInfoBar must Esc-clear selection when MapRenderer input is gated")
		return
	if bar.find("_guide_owns_escape") < 0 or guide.find("func is_holding_escape") < 0:
		_fail("gated Esc backup must not steal a visible prompt or briefing Esc")
		return
	if view.find("EoaModalScrim") < 0 or view.find("_history_briefing_blocks_map") < 0:
		_fail("MapViewInput must treat briefing / modal scrim as map-nav blockers")
		return
	_pass("source needles: session reset, pickers/scrim, briefing dismiss, Units clear")


func _test_briefing_gate_cleared_on_session_reset() -> void:
	var guide := _guide()
	var menu_scr: GDScript = load(SRC_MENU) as GDScript
	if guide == null or menu_scr == null:
		_fail("briefing-gate: FirstSessionGuide or MainMenu missing")
		return
	var mr := _make_map_stub()
	if mr == null:
		_fail("briefing-gate: MapRenderer stub missing")
		return
	mr.set_process_input(true)
	mr.set_process_unhandled_input(true)
	guide.set("_briefing_active", true)
	guide.call("_ensure_briefing_panel")
	var panel: Node = guide.get("_briefing_panel")
	if panel == null or not is_instance_valid(panel):
		_fail("briefing-gate: HistoryBriefingPanel was not created")
		_free_mr(mr)
		return
	if panel.has_method("open_document"):
		var domain: GDScript = load("res://scripts/core/HistoryBriefingDomain.gd") as GDScript
		var doc_v: Variant = domain.call("load_doc", "ITA") if domain != null else {}
		if doc_v is Dictionary and not (doc_v as Dictionary).is_empty():
			panel.call("open_document", doc_v as Dictionary)
	guide.call("_gate_map_input", true)
	await process_frame
	if mr.is_processing_input():
		_fail("briefing-gate: MapRenderer still processing input while briefing holds")
		_free_mr(mr)
		return
	if not MapViewInput.modal_blocks_map_nav(root):
		_fail("briefing-gate: open HistoryBriefingPanel must block WASD via modal_blocks_map_nav")
		_free_mr(mr)
		return
	menu_scr.call("reset_session_leftovers", self)
	await process_frame
	await process_frame
	if bool(guide.get("_briefing_active")):
		_fail("briefing-gate: _briefing_active survived reset_session_leftovers")
		_free_mr(mr)
		return
	var leftover: Node = guide.get_node_or_null("HistoryBriefingPanel")
	if leftover != null and is_instance_valid(leftover) and not leftover.is_queued_for_deletion():
		_fail("briefing-gate: HistoryBriefingPanel survived reset_session_leftovers")
		_free_mr(mr)
		return
	if not mr.is_processing_input() or not mr.is_processing_unhandled_input():
		_fail("briefing-gate: MapRenderer still gated after Return-to-Title reset")
		_free_mr(mr)
		return
	_park_mouse_on_map()
	await process_frame
	if MapViewInput.modal_blocks_map_nav(root):
		_fail("briefing-gate: modal_blocks_map_nav still true after reset")
		_free_mr(mr)
		return
	# Second Begin (headless briefing stays off): `_process` must not re-gate.
	guide.set("_title_closed", true)
	await process_frame
	await process_frame
	if not mr.is_processing_input():
		_fail("briefing-gate: MapRenderer re-gated after simulated new Begin")
		_free_mr(mr)
		return
	_free_mr(mr)
	_pass("ITA briefing leftover dismissed; next MapRenderer input/WASD ready")


func _test_stranded_popups_and_scrim() -> void:
	var menu_scr: GDScript = load(SRC_MENU) as GDScript
	if menu_scr == null:
		_fail("popups: MainMenu missing")
		return
	var picker := Window.new()
	picker.name = "DesignPickerPopup"
	picker.visible = true
	root.add_child(picker)
	var form := Window.new()
	form.name = "FormationPickerPopup"
	form.visible = true
	root.add_child(form)
	var lead := Window.new()
	lead.name = "LeaderPickerPopup"
	lead.visible = true
	root.add_child(lead)
	var retool := Window.new()
	retool.name = "RetoolingWarningPopup"
	retool.visible = true
	root.add_child(retool)
	var domain := Window.new()
	domain.name = "DomainDesignPopup"
	domain.visible = true
	root.add_child(domain)
	var scrim := CanvasLayer.new()
	scrim.name = "EoaModalScrim_4242"
	scrim.layer = 98
	scrim.visible = true
	var rect := ColorRect.new()
	rect.name = "ScrimRect"
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.add_child(rect)
	root.add_child(scrim)
	await process_frame
	if not MapViewInput.modal_blocks_map_nav(root):
		_fail("popups: stranded DesignPickerPopup must trip modal_blocks_map_nav")
		_free_if_live(picker)
		_free_if_live(form)
		_free_if_live(lead)
		_free_if_live(retool)
		_free_if_live(domain)
		_free_if_live(scrim)
		return
	menu_scr.call("reset_session_leftovers", self)
	await process_frame
	await process_frame
	if _live_named("DesignPickerPopup") or _live_named("FormationPickerPopup") or _live_named("LeaderPickerPopup"):
		_fail("popups: picker Windows survived reset_session_leftovers")
		return
	if _live_named("RetoolingWarningPopup") or _live_named("DomainDesignPopup"):
		_fail("popups: retooling/designer Windows survived reset_session_leftovers")
		return
	if _live_named("EoaModalScrim_4242"):
		_fail("popups: EoaModalScrim survived reset_session_leftovers")
		return
	_park_mouse_on_map()
	await process_frame
	if MapViewInput.modal_blocks_map_nav(root):
		_fail("popups: modal_blocks_map_nav still true after clearing stranded Windows")
		return
	_pass("stranded pickers / DomainDesignPopup / EoaModalScrim cleared; WASD unblocked")


func _test_units_toggle_clears_selection() -> void:
	var mr := _make_map_stub()
	if mr == null:
		_fail("units: MapRenderer stub missing")
		return
	if "selected_formation_id" in mr:
		mr.selected_formation_id = "ITA_div_stuck"
	var bar := _make_bar()
	if bar == null:
		_fail("units: TopInfoBar missing")
		_free_mr(mr)
		return
	await process_frame
	if bar.has_method("_ensure_units_view_button"):
		bar.call("_ensure_units_view_button")
	if not bar.has_method("_on_units_view_toggled"):
		_fail("units: TopInfoBar._on_units_view_toggled missing")
		_free_mr(mr)
		return
	bar.call("_on_units_view_toggled", false)
	await process_frame
	var fid := str(mr.get("selected_formation_id")) if "selected_formation_id" in mr else "missing"
	if fid != "":
		_fail("units: Units-off left selected_formation_id='%s'" % fid)
		_free_mr(mr)
		return
	_free_mr(mr)
	_pass("Units-off clears stuck unit selection")


func _test_pause_esc_autosave_map_ready() -> void:
	var mr := _make_map_stub()
	if mr == null:
		_fail("pause: MapRenderer stub missing")
		return
	mr.set_process_input(true)
	mr.set_process_unhandled_input(true)
	mr.set("selected_formation_id", "ITA_div_esc")
	var tm := root.get_node_or_null("TimeManager")
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", true)
	var bar := _make_bar()
	if bar == null:
		_fail("pause: TopInfoBar missing")
		_free_mr(mr)
		return
	await process_frame
	# Calendar autosave toast must not leave a blocking popup.
	# Park off the top bar: pointer-over-HUD now also trips modal_blocks_map_nav (T0-2).
	_park_mouse_on_map()
	var leui: Node = root.get_node_or_null("LeaderEventUI")
	if leui != null and leui.has_method("show_toast"):
		leui.call("show_toast", "Autosaved · day 60", 1.0)
	await process_frame
	_park_mouse_on_map()
	await process_frame
	if MapViewInput._any_visible_blocking_popup(root):
		_fail("pause: autosave toast tripped modal_blocks_map_nav")
		_free_mr(mr)
		return
	# Gated MapRenderer: TopInfoBar `_input` Esc backup must still clear selection.
	mr.set_process_input(false)
	mr.set_process_unhandled_input(false)
	var esc := InputEventKey.new()
	esc.pressed = true
	esc.echo = false
	esc.keycode = KEY_ESCAPE
	esc.physical_keycode = KEY_ESCAPE
	esc.key_label = KEY_ESCAPE
	esc.unicode = 27
	if bar.has_method("_input"):
		bar.call("_input", esc)
	await process_frame
	var fid := str(mr.get("selected_formation_id"))
	if fid != "":
		_fail("pause: Esc with gated MapRenderer left selected_formation_id='%s'" % fid)
		_free_mr(mr)
		return
	var menu_scr: GDScript = load(SRC_MENU) as GDScript
	if menu_scr != null:
		menu_scr.call("reset_session_leftovers", self)
	await process_frame
	_park_mouse_on_map()
	await process_frame
	if MapViewInput._any_visible_blocking_popup(root):
		_fail("pause: modal_blocks_map_nav true after pause/Esc/autosave")
		_free_mr(mr)
		return
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", false)
	_free_mr(mr)
	_pass("pause / Esc / autosave leave camera, clicks, and unit-clear ready")


func _park_mouse_on_map() -> void:
	var vp := root.get_viewport() if root != null else null
	if vp != null:
		vp.warp_mouse(Vector2(640.0, 400.0))


func _guide() -> Node:
	return root.get_node_or_null("FirstSessionGuide")


func _live_named(nm: String) -> bool:
	var n: Node = root.get_node_or_null(nm)
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return false
	if str(n.name).ends_with("_dying"):
		return false
	return true


func _make_map_stub() -> Node:
	var existing := root.get_node_or_null("MapRenderer")
	if existing != null and is_instance_valid(existing):
		_free_if_live(existing)
	var scr := GDScript.new()
	scr.source_code = """extends Node2D
var selected_formation_id: String = ""
var show_unit_counters: bool = true
func set_unit_counters_visible(on: bool) -> bool:
	show_unit_counters = on
	return show_unit_counters
func _hide_unit_card_keep_map_focus() -> void:
	selected_formation_id = ""
func _handle_escape_key() -> void:
	selected_formation_id = ""
func reset_left_gesture_after_modal() -> void:
	pass
"""
	var err := scr.reload()
	if err != OK:
		return null
	var mr: Node = scr.new() as Node
	if mr == null:
		return null
	mr.name = "MapRenderer"
	mr.set_process(false)
	mr.set_physics_process(false)
	mr.set_process_input(true)
	mr.set_process_unhandled_input(true)
	root.add_child(mr)
	if not mr.is_in_group("map_renderer"):
		mr.add_to_group("map_renderer")
	return mr


func _make_bar() -> Node:
	var existing := root.find_child("TopInfoBar", true, false)
	if existing is Control:
		return existing
	var packed: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if packed == null:
		return null
	var bar: Node = packed.instantiate()
	root.add_child(bar)
	return bar


func _free_mr(mr: Node) -> void:
	_free_if_live(mr)


func _free_if_live(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n.is_queued_for_deletion():
		return
	if n.get_parent() != null:
		n.get_parent().remove_child(n)
	n.free()
