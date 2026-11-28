extends SceneTree

## DR-1 follow-up. Menu > Load (popup item id 1) opens the Command Center
## save list. It does not auto-load. The row Load button is the apply path.
## A second press with a frame between keeps one Command Center.
## A press while that screen is still closing must leave a usable list.
## The plain open + row Load flow passes on e82c5275. The closing press
## does not (the dying MainMenu still owns the name, then frees).
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessDr1MenuLoadTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 6

var _failures: int = 0
var _ui: CanvasLayer = null
var _bar: Control = null


func _init() -> void:
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDr1MenuLoadTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDr1MenuLoadTest: ", msg)


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	if not await _boot_top_bar():
		_finish()
		return
	_pause_clock()
	_wipe_saves()
	if not await _write_quicksave():
		_finish()
		return
	await _test_open_and_row_load()
	await _flush()
	await _test_dropdown_twice()
	await _test_press_while_closing()
	_cleanup()
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessDr1MenuLoadTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDr1MenuLoadTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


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
	if "player_country_tag" in _bar:
		_bar.set("player_country_tag", "GER")
	_ui.add_child(_bar)
	await _flush()
	var popup := _menu_popup()
	if popup == null:
		_fail("Menu popup missing")
		return false
	var idx := popup.get_item_index(1)
	if idx < 0 or popup.get_item_text(idx) != "Load":
		_fail("popup item id 1 is not Load")
		return false
	_pass("TopInfoBar Menu popup id 1 is Load")
	return true


func _pause_clock() -> void:
	var tm := root.get_node_or_null("TimeManager")
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", true)
	var lm := root.get_node_or_null("LeaderManager")
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", "GER")


func _slm() -> Node:
	return root.get_node_or_null("SaveLoadManager")


func _apply_count() -> int:
	var slm := _slm()
	if slm != null and "eoa_load_apply_count" in slm:
		return int(slm.get("eoa_load_apply_count"))
	return -1


func _wipe_saves() -> void:
	var slm := _slm()
	if slm == null or not slm.has_method("list_saves") or not slm.has_method("delete_save"):
		_fail("SaveLoadManager list/delete missing")
		return
	var rows: Array = slm.call("list_saves")
	for entry in rows:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var slot := str(entry.get("slot", "")).strip_edges()
		if not slot.is_empty():
			slm.call("delete_save", slot)


func _write_quicksave() -> bool:
	var slm := _slm()
	if slm == null or not slm.has_method("save_game_detailed"):
		_fail("save_game_detailed missing")
		return false
	var saved: Dictionary = slm.call("save_game_detailed", "quicksave")
	print("DR1_MENU_LOAD quicksave ok=%s bytes=%s" % [str(saved.get("ok", false)), str(saved.get("bytes", 0))])
	if not bool(saved.get("ok", false)):
		_fail("quicksave failed: %s" % str(saved.get("error", "?")))
		return false
	await _flush()
	return true


func _menu_popup() -> PopupMenu:
	if _bar == null or not is_instance_valid(_bar):
		return null
	var mb: MenuButton = _bar.get("menu_button") as MenuButton
	if mb == null:
		return null
	return mb.get_popup()


func _emit_menu(id: int) -> void:
	var popup := _menu_popup()
	if popup == null:
		_fail("Menu popup missing at emit")
		return
	popup.id_pressed.emit(id)


func _accept_load_confirm() -> void:
	var menu := _live_cc()
	if menu == null:
		return
	var dlg := menu.find_child("LoadUnsavedConfirm", true, false)
	if dlg == null or not is_instance_valid(dlg):
		return
	var btn := dlg.find_child("BtnLoad", true, false) as BaseButton
	if btn == null:
		btn = dlg.find_child("BtnDanger", true, false) as BaseButton
	if btn != null:
		print("HeadlessDr1MenuLoadTest: confirm Load")
		btn.pressed.emit()


func _live_cc() -> Node:
	var mm := root.get_node_or_null("MainMenu")
	if mm == null or not is_instance_valid(mm) or mm.is_queued_for_deletion():
		return null
	if str(mm.name) != "MainMenu":
		return null
	if bool(mm.get("_closing")):
		return null
	return mm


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


func _quicksave_load_button(menu: Node) -> Button:
	if menu == null:
		return null
	for node in menu.find_children("*", "Button", true, false):
		if node is Button and str(node.get_meta("eoa_load_slot", "")) == "quicksave":
			return node as Button
	return null


func _header_has_esc(menu: Node) -> bool:
	if menu == null:
		return false
	for node in menu.find_children("*", "", true, false):
		var text := ""
		if node is Label:
			text = str((node as Label).text)
		elif node is Button:
			text = str((node as Button).text)
		if text.find("ESC") >= 0:
			return true
	return false


func _close_all() -> void:
	if root == null:
		return
	var doomed: Array[Node] = []
	for node in root.find_children("*", "MainMenu", true, false):
		doomed.append(node)
	var named := root.get_node_or_null("MainMenu")
	if named != null and not doomed.has(named):
		doomed.append(named)
	var left := root.get_node_or_null("MainMenuLeftover")
	if left != null and not doomed.has(left):
		doomed.append(left)
	for node in doomed:
		if node != null and is_instance_valid(node):
			node.free()


func _test_open_and_row_load() -> void:
	_close_all()
	await _flush()
	var before := _apply_count()
	_emit_menu(1)
	await _flush()
	var menu := _live_cc()
	var load_b := _quicksave_load_button(menu)
	var opened := _apply_count()
	print("DR1_MENU_LOAD open live=%s load_btn=%s esc=%s apply=%d→%d" % [
		str(menu != null),
		str(load_b != null and not load_b.disabled),
		str(_header_has_esc(menu)),
		before,
		opened,
	])
	if menu == null:
		_fail("Menu Load id 1 did not open Command Center")
		return
	if not _header_has_esc(menu):
		_fail("save screen header has no ESC hint")
		return
	if load_b == null:
		_fail("quicksave row Load button missing")
		return
	if load_b.disabled:
		_fail("quicksave row Load button disabled")
		return
	if opened != before:
		_fail("Menu Load id 1 auto-applied (apply %d→%d)" % [before, opened])
		return
	load_b.pressed.emit()
	_accept_load_confirm()
	await _flush()
	var after := _apply_count()
	print("DR1_MENU_LOAD row apply=%d→%d" % [opened, after])
	if after != opened + 1:
		_fail("row Load did not apply (apply %d→%d)" % [opened, after])
	else:
		_pass("Menu Load opens the list; row Load applies quicksave once")


func _test_dropdown_twice() -> void:
	_close_all()
	await _flush()
	var before := _apply_count()
	_emit_menu(1)
	await process_frame
	_emit_menu(1)
	await _flush()
	var live := _live_cc_count()
	var menu := _live_cc()
	var load_b := _quicksave_load_button(menu)
	var after := _apply_count()
	print("DR1_MENU_LOAD twice live=%d load_btn=%s apply=%d→%d" % [
		live,
		str(load_b != null),
		before,
		after,
	])
	if live != 1:
		_fail("dropdown twice live Command Centers=%d" % live)
	elif menu == null or load_b == null:
		_fail("dropdown twice left no quicksave Load button")
	elif after != before:
		_fail("dropdown twice applied a load (apply %d→%d)" % [before, after])
	else:
		_pass("dropdown twice keeps one Command Center and does not auto-load")


func _test_press_while_closing() -> void:
	_close_all()
	await _flush()
	_emit_menu(1)
	await _flush()
	var menu := _live_cc()
	if menu == null or not menu.has_method("_force_close"):
		_fail("closing case: Command Center not open")
		return
	var before := _apply_count()
	menu.call("_force_close")
	_emit_menu(1)
	await _flush()
	var live := _live_cc_count()
	var after_menu := _live_cc()
	var load_b := _quicksave_load_button(after_menu)
	var after := _apply_count()
	print("DR1_MENU_LOAD closing live=%d load_btn=%s apply=%d→%d" % [
		live,
		str(load_b != null),
		before,
		after,
	])
	if live != 1 or after_menu == null:
		_fail("press while closing left no usable Command Center (live=%d)" % live)
	elif load_b == null:
		_fail("press while closing left no quicksave Load button")
	elif after != before:
		_fail("press while closing applied a load (apply %d→%d)" % [before, after])
	else:
		_pass("press while closing still opens one Command Center")


func _cleanup() -> void:
	_close_all()
	if _bar != null and is_instance_valid(_bar):
		_bar.queue_free()
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
