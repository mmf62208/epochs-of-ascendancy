extends SceneTree

## DR-1 LOAD-POLISH. Menu > Load (popup item id 1) must reach the same
## MainMenu._on_load_slot path as the row Load button.
## Fails on e82c5275: id 1 only opens Command Center, so eoa_load_apply_count
## stays 0 and there is no "No saved game yet" notice.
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
	await _test_no_save_notice()
	await _test_menu_load_twice()
	await _test_row_load()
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
		_bar.set("player_country_tag", "ITA")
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
		lm.call("set_player_country_tag", "ITA")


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


func _menu_popup() -> PopupMenu:
	if _bar == null or not is_instance_valid(_bar):
		return null
	var mb: MenuButton = _bar.get("menu_button") as MenuButton
	if mb == null:
		return null
	return mb.get_popup()


func _emit_menu_load() -> void:
	var popup := _menu_popup()
	if popup == null:
		_fail("Menu popup missing at emit")
		return
	# Real popup item. Do not call _on_load_pressed directly.
	popup.id_pressed.emit(1)
	_accept_load_confirm()


func _accept_load_confirm() -> void:
	var menu := root.get_node_or_null("MainMenu")
	if menu == null or not is_instance_valid(menu):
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


func _status_text() -> String:
	var menu := root.get_node_or_null("MainMenu")
	if menu == null or not is_instance_valid(menu):
		return ""
	var label: Variant = menu.get("_status_label")
	if label is Label:
		return str((label as Label).text)
	return ""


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


func _test_no_save_notice() -> void:
	var before := _apply_count()
	_emit_menu_load()
	await _flush()
	var status := _status_text()
	var after := _apply_count()
	var live := _live_cc_count()
	print("DR1_MENU_LOAD no_save status=%s apply=%d→%d live_cc=%d" % [status, before, after, live])
	if status.find("No saved game yet") < 0:
		_fail("no save: notice missing (%s)" % status)
	elif after != before:
		_fail("no save: load applied apply=%d" % after)
	elif live > 1:
		_fail("no save: stacked Command Centers live=%d" % live)
	else:
		_pass("no save shows No saved game yet and does not apply a load")


func _test_menu_load_twice() -> void:
	var slm := _slm()
	if slm == null or not slm.has_method("save_game_detailed"):
		_fail("save_game_detailed missing")
		return
	_pause_clock()
	var saved: Dictionary = slm.call("save_game_detailed", "quicksave")
	print("DR1_MENU_LOAD quicksave ok=%s" % str(saved.get("ok", false)))
	if not bool(saved.get("ok", false)):
		_fail("quicksave failed: %s" % str(saved.get("error", "?")))
		return
	await _flush()
	var before := _apply_count()
	_emit_menu_load()
	await _flush()
	var mid := _apply_count()
	var live_mid := _live_cc_count()
	print("DR1_MENU_LOAD first apply=%d→%d live_cc=%d" % [before, mid, live_mid])
	if mid != before + 1:
		_fail("Menu Load id 1 did not apply (apply %d→%d)" % [before, mid])
	elif live_mid > 1:
		_fail("first Menu Load stacked Command Centers live=%d" % live_mid)
	else:
		_pass("Menu Load id 1 applied the newest save once")
	# Play retried Load 6–8 times. A second press must apply again, not deadlock
	# on the Command Center that the first load is still closing.
	await process_frame
	_emit_menu_load()
	await _flush()
	var after := _apply_count()
	var live := _live_cc_count()
	print("DR1_MENU_LOAD second apply=%d→%d live_cc=%d" % [mid, after, live])
	if after != mid + 1:
		_fail("second Menu Load did not apply (apply %d→%d)" % [mid, after])
	elif live > 1:
		_fail("second Menu Load stacked Command Centers live=%d" % live)
	else:
		_pass("second Menu Load applied again without stacking Command Centers")


func _test_row_load() -> void:
	if _bar != null and _bar.has_method("open_command_center_stay"):
		_bar.call("open_command_center_stay")
	await _flush()
	var menu := root.get_node_or_null("MainMenu")
	if menu == null or not is_instance_valid(menu) or bool(menu.get("_closing")):
		_fail("row Load: Command Center not open")
		return
	var load_b: Button = null
	for node in menu.find_children("*", "Button", true, false):
		if node is Button and str(node.get_meta("eoa_load_slot", "")) == "quicksave":
			load_b = node as Button
			break
	if load_b == null:
		_fail("row Load: quicksave button missing")
		return
	if load_b.disabled:
		_fail("row Load: quicksave button disabled")
		return
	var before := _apply_count()
	load_b.pressed.emit()
	_accept_load_confirm()
	await _flush()
	var after := _apply_count()
	print("DR1_MENU_LOAD row apply=%d→%d" % [before, after])
	if after != before + 1:
		_fail("row Load did not apply (apply %d→%d)" % [before, after])
	else:
		_pass("row Load still applies quicksave")


func _cleanup() -> void:
	var menu := root.get_node_or_null("MainMenu")
	if menu != null and is_instance_valid(menu):
		menu.queue_free()
	if _bar != null and is_instance_valid(_bar):
		_bar.queue_free()
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
