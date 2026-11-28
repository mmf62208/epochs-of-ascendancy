extends SceneTree

## DR-1 LOAD-POLISH. One Esc closes the top open panel and does not also
## clear the unit selection or reopen Command Center.
## Fails on e82c5275: a selected unit eats the press (toast, selection
## cleared, Command Center stays up), and ui_cancel never reaches MapRenderer.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessDr1EscTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 4
const UNIT_ID := "dr1_esc_unit"

var _failures: int = 0
var _mr: Node = null
var _ui: CanvasLayer = null
var _bar: Control = null
var _info: Panel = null
var _cam: Camera2D = null


func _init() -> void:
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDr1EscTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDr1EscTest: ", msg)


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	if not _setup_map_renderer():
		_finish()
		return
	if not await _boot_top_bar():
		_finish()
		return
	_pause_clock()
	await _test_province_ui_cancel()
	await _test_prod_physical_esc()
	await _test_cc_with_selection()
	await _test_idle_opens_command_center()
	_cleanup()
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessDr1EscTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDr1EscTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _pause_clock() -> void:
	var tm := root.get_node_or_null("TimeManager")
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", true)


func _setup_map_renderer() -> bool:
	var mr_script: Script = load("res://scripts/map/MapRenderer.gd") as Script
	if mr_script == null:
		_fail("MapRenderer.gd missing")
		return false
	_mr = mr_script.new() as Node
	if _mr == null:
		_fail("MapRenderer create failed")
		return false
	_mr.process_mode = Node.PROCESS_MODE_ALWAYS
	var container := Node2D.new()
	container.name = "ProvinceContainers"
	_mr.add_child(container)
	if "container" in _mr:
		_mr.container = container
	var map_ui := CanvasLayer.new()
	map_ui.name = "UI"
	_mr.add_child(map_ui)
	_info = Panel.new()
	_info.name = "InfoPanel"
	_info.visible = false
	_info.size = Vector2(280, 200)
	map_ui.add_child(_info)
	_mr.set("info_panel", _info)
	_cam = Camera2D.new()
	_cam.name = "MapCamera"
	_cam.position = Vector2(400, 300)
	_cam.enabled = true
	_mr.add_child(_cam)
	root.add_child(_mr)
	_cam.make_current()
	_pass("MapRenderer fixture ready")
	return true


func _boot_top_bar() -> bool:
	_ui = CanvasLayer.new()
	_ui.name = "UILayer"
	_ui.layer = 110
	root.add_child(_ui)
	var packed: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if packed == null:
		_fail("TopInfoBar.tscn missing")
		return false
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("TopInfoBar instantiate failed")
		return false
	_bar = inst as Control
	_bar.name = "TopInfoBar"
	_bar.process_mode = Node.PROCESS_MODE_ALWAYS
	_ui.add_child(_bar)
	await _flush()
	_pass("TopInfoBar live")
	return true


func _make_escape(kind: String) -> InputEvent:
	if kind == "ui_cancel":
		var act := InputEventAction.new()
		act.action = "ui_cancel"
		act.pressed = true
		return act
	var key := InputEventKey.new()
	key.pressed = true
	key.echo = false
	if kind == "physical":
		key.keycode = KEY_NONE
		key.physical_keycode = KEY_ESCAPE
	else:
		key.keycode = KEY_ESCAPE
		key.physical_keycode = KEY_ESCAPE
	return key


func _push_escape(kind: String) -> void:
	# One press, same shapes as live play. Release is not a second Esc.
	var ev := _make_escape(kind)
	Input.parse_input_event(ev)
	if ev is InputEventKey:
		var up := (ev as InputEventKey).duplicate() as InputEventKey
		up.pressed = false
		Input.parse_input_event(up)


func _cc_up() -> bool:
	var mm := root.get_node_or_null("MainMenu")
	if mm == null or not is_instance_valid(mm) or mm.is_queued_for_deletion():
		return false
	if str(mm.name) != "MainMenu":
		return false
	if bool(mm.get("_closing")):
		return false
	return true


func _live_cc_count() -> int:
	var n := 0
	if root == null:
		return 0
	for node in root.find_children("*", "MainMenu", true, false):
		if node == null or not is_instance_valid(node):
			continue
		if node.is_queued_for_deletion() or bool(node.get("_closing")):
			continue
		if str(node.name).begins_with("MainMenuLeftover"):
			continue
		n += 1
	return n


func _close_cc() -> void:
	var mm := root.get_node_or_null("MainMenu")
	if mm != null and is_instance_valid(mm):
		mm.queue_free()


func _toast() -> String:
	if _mr == null:
		return ""
	return str(_mr.get("_last_inspector_toast"))


func _clear_selection_state() -> void:
	if _mr == null:
		return
	_mr.set("selected_formation_id", "")
	_mr.set("_last_inspector_toast", "")
	_mr.set("_march_dest_armed", false)
	if _info != null:
		_info.visible = false


func _test_province_ui_cancel() -> void:
	_close_cc()
	await _flush()
	_clear_selection_state()
	_info.visible = true
	await process_frame
	_push_escape("ui_cancel")
	await _flush()
	var hidden := not _info.visible
	var cc := _cc_up()
	print("DR1_ESC province hidden=%s cc=%s toast=%s" % [str(hidden), str(cc), _toast()])
	if not hidden:
		_fail("one ui_cancel left the province panel open")
	elif cc:
		_fail("one ui_cancel on the province panel also opened Command Center")
	elif _toast() == "Unit selection cleared":
		_fail("one ui_cancel cleared the unit selection")
	else:
		_pass("one ui_cancel closed the province panel")
	_info.visible = false
	_close_cc()
	await _flush()


func _prod_open() -> bool:
	var screen := root.get_node_or_null("ProductionAssignmentScreen") as Control
	if screen == null or not is_instance_valid(screen) or screen.is_queued_for_deletion():
		return false
	if str(screen.name).ends_with("_dying"):
		return false
	return screen.visible


func _test_prod_physical_esc() -> void:
	_close_cc()
	await _flush()
	_clear_selection_state()
	var packed: PackedScene = load("res://scenes/ui/ProductionAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("ProductionAssignmentScreen.tscn missing")
		return
	var screen := packed.instantiate() as Control
	if screen == null:
		_fail("ProductionAssignmentScreen instantiate failed")
		return
	screen.name = "ProductionAssignmentScreen"
	root.add_child(screen)
	await _flush()
	if not _prod_open():
		_fail("production screen not open before Esc")
		return
	await process_frame
	_push_escape("physical")
	await _flush()
	var still := _prod_open()
	var cc := _cc_up()
	print("DR1_ESC prod still=%s cc=%s toast=%s" % [str(still), str(cc), _toast()])
	if still:
		_fail("one physical Esc left Production open")
	elif cc:
		_fail("one physical Esc on Production also opened Command Center")
	elif _toast() == "Unit selection cleared":
		_fail("one physical Esc on Production cleared a unit selection")
	else:
		_pass("one physical Esc closed Production")
	if is_instance_valid(screen) and not screen.is_queued_for_deletion():
		screen.queue_free()
	_close_cc()
	await _flush()


func _test_cc_with_selection() -> void:
	_close_cc()
	await _flush()
	_clear_selection_state()
	if _bar != null and _bar.has_method("open_command_center_stay"):
		_bar.call("open_command_center_stay")
	await _flush()
	if not _cc_up():
		_fail("Command Center did not open before Esc")
		return
	_mr.set("selected_formation_id", UNIT_ID)
	_mr.set("_last_inspector_toast", "")
	await process_frame
	_push_escape("keycode")
	await _flush()
	var cc := _cc_up()
	var sel := str(_mr.get("selected_formation_id"))
	var toast := _toast()
	var live := _live_cc_count()
	print("DR1_ESC cc_open=%s sel=%s toast=%s live_cc=%d" % [str(cc), sel, toast, live])
	if cc:
		_fail("one Esc left Command Center open while a unit was selected")
	elif sel != UNIT_ID:
		_fail("one Esc cleared the unit selection (sel=%s)" % sel)
	elif toast == "Unit selection cleared":
		_fail("one Esc toasted Unit selection cleared and a second handler ran")
	elif live > 1:
		_fail("one Esc stacked Command Centers live=%d" % live)
	else:
		_pass("one Esc closed Command Center and kept the unit selected")
	_clear_selection_state()
	_close_cc()
	await _flush()


func _test_idle_opens_command_center() -> void:
	_close_cc()
	await _flush()
	_clear_selection_state()
	if _cc_up() or _prod_open() or _info.visible:
		_fail("idle Esc setup still had a panel open")
		return
	await process_frame
	_push_escape("keycode")
	await _flush()
	var cc := _cc_up()
	var live := _live_cc_count()
	print("DR1_ESC idle cc=%s live_cc=%d toast=%s" % [str(cc), live, _toast()])
	if not cc:
		_fail("Esc with nothing open did not open Command Center")
	elif live != 1:
		_fail("idle Esc live Command Centers=%d" % live)
	elif _toast() == "Unit selection cleared":
		_fail("idle Esc cleared a unit selection")
	else:
		_pass("Esc with nothing open still opens Command Center")


func _cleanup() -> void:
	var screen := root.get_node_or_null("ProductionAssignmentScreen")
	if screen != null and is_instance_valid(screen):
		screen.queue_free()
	_close_cc()
	if _bar != null and is_instance_valid(_bar):
		_bar.queue_free()
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
	if _mr != null and is_instance_valid(_mr):
		_mr.queue_free()
