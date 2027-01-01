extends SceneTree

## MODS-UI-2 regression. The real LivingTitleBoot is created AFTER the post-load
## notice (the live order). The input cases run in two labeled modes:
## - push_input_only: each event goes only through Viewport.push_input.
## - dual_path_synthetic: each event is also emitted manually on
##   Window.window_input first, to exercise the live window handler that
##   headless Viewport.push_input does not emit.
## Set EOA_MODS_UI2_INPUT=push_input_only or dual_path_synthetic to run one mode.
## While the notice is open the title must not get OK / Enter / Space / Esc;
## the notice buttons must fire. With no notice, Begin, keyboard navigation and
## Esc on the title still work.

const RULES_PATH := "res://data/production/production_line_rules.json"
var _failures := 0
var _script_errors := 0
const MODE_PUSH_ONLY := "push_input_only"
const MODE_DUAL := "dual_path_synthetic"
var _input_mode := "no_input"
var _window_events := 0
var _mode_passes := 0
var _mode_failures := 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	_mode_failures += 1
	print("  [FAIL] HeadlessModsUi2Test: [%s] %s" % [_input_mode, msg])


func _pass(msg: String) -> void:
	_mode_passes += 1
	print("  [PASS] HeadlessModsUi2Test: [%s] %s" % [_input_mode, msg])


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _notice() -> Node:
	var n := root.get_node_or_null("ModsPostLoadNotice")
	if n != null and is_instance_valid(n) and not n.is_queued_for_deletion() and n.visible:
		return n
	return null


func _conflict() -> Node:
	var n := root.get_node_or_null("ModConflictScreen")
	if n != null and is_instance_valid(n) and not n.is_queued_for_deletion():
		return n
	return null


func _cc() -> Node:
	var n := root.get_node_or_null("MainMenu")
	if n != null and is_instance_valid(n) and not n.is_queued_for_deletion():
		return n
	return null


func _title_alive(title: Variant) -> bool:
	return title != null and is_instance_valid(title) and not title.is_queued_for_deletion() \
		and title.is_inside_tree() and not bool(title.get("_closed"))


func _window_hooked(title: Variant) -> bool:
	if title == null or not is_instance_valid(title):
		return false
	var win: Window = title.get_window()
	if win == null:
		return false
	for c in win.window_input.get_connections():
		var cb: Callable = c["callable"]
		if cb.get_object() == title:
			return true
	return false


func _focus_name() -> String:
	var fo := root.gui_get_focus_owner()
	if fo == null:
		return "none"
	return str(fo.name)


func _drop(n: Node) -> void:
	if n == null or not is_instance_valid(n):
		return
	var p := n.get_parent()
	if p != null:
		p.remove_child(n)
	n.queue_free()


func _clear_modals() -> void:
	for nm in ["ModsPostLoadNotice", "ModsPostLoadNotice_dying", "ModConflictScreen", "ModConflictScreen_dying", "MainMenu"]:
		_drop(root.get_node_or_null(nm))
	for n in root.find_children("@CanvasLayer@*", "", true, false):
		var sc: Script = n.get_script()
		if sc != null and str(sc.resource_path).ends_with("ModsPostLoadNotice.gd"):
			_drop(n)
	await _frames(2)


func _clear_titles() -> void:
	for n in root.find_children("LivingTitleBoot*", "", true, false):
		_drop(n)
	await _frames(2)


func _new_title() -> Node:
	var scr: GDScript = load("res://scripts/ui/LivingTitleBoot.gd") as GDScript
	var title: Node = scr.new()
	title.name = "LivingTitleBoot"
	root.add_child(title)
	# Headless never connects Window.window_input (the title skips it when
	# DisplayServer is headless). Connect the same handler so emitting
	# window_input exercises the live path.
	var win: Window = title.get_window()
	var cb := Callable(title, "_on_window_input")
	if win != null and not win.window_input.is_connected(cb):
		win.window_input.connect(cb)
	return title


func _open_notice() -> Node:
	# LeaderEventUI's PlaytestHudHost opens the real notice by itself once mods
	# need one. Use that live notice instead of stacking a second copy.
	for i in 30:
		var live := _notice()
		if live != null:
			if live.has_method("_layout_panel"):
				live.call("_layout_panel")
			await _frames(2)
			return live
		await process_frame
	var scr: GDScript = load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript
	var notice: Node = scr.new()
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await _frames(3)
	if is_instance_valid(notice) and notice.has_method("_layout_panel"):
		notice.call("_layout_panel")
	await _frames(2)
	return notice


func _send(ev: InputEvent) -> void:
	if _input_mode == MODE_DUAL:
		root.window_input.emit(ev)
	root.push_input(ev, true)


func _on_window_event(_ev: InputEvent) -> void:
	_window_events += 1


func _click(pos: Vector2) -> void:
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		_send(ev)
		await process_frame


func _key(code: Key, hold_frames: int = 1) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	ev.echo = false
	_send(ev)
	await _frames(hold_frames)
	var up := InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	_send(up)
	await _frames(2)


func _run() -> void:
	root.size = Vector2i(1280, 800)
	_write_mod("mod_first", "First", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", {"tooling": {"max_efficiency": 88}})
	_write_mod("mod_broken", "Broken", {"tooling": {"max_efficiency": "hot"}})
	_write_json("user://mods/load_order.json", {"mods": [
		{"id": "mod_first", "enabled": true},
		{"id": "mod_first", "enabled": false},
		{"id": "mod_second", "enabled": true},
		{"id": "mod_broken", "enabled": true},
	]})
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()
	var _rules: Dictionary = JsonDataLoader.load_dict(RULES_PATH, false)
	var modes: Array[String] = [MODE_DUAL, MODE_PUSH_ONLY]
	var requested := OS.get_environment("EOA_MODS_UI2_INPUT").strip_edges()
	if requested != "":
		if requested in modes:
			modes = [requested]
		else:
			_fail("unknown EOA_MODS_UI2_INPUT mode: %s" % requested)
			modes = []
	await _case_duplicate_keeps_first()
	root.window_input.connect(_on_window_event)
	for mode in modes:
		_input_mode = mode
		_window_events = 0
		_mode_passes = 0
		_mode_failures = 0
		if mode == MODE_PUSH_ONLY:
			print("===== HeadlessModsUi2Test: MODE=push_input_only (Viewport.push_input only; no manual Window.window_input) =====")
		else:
			print("===== HeadlessModsUi2Test: MODE=dual_path_synthetic (manual Window.window_input plus Viewport.push_input) =====")
		await _case_notice_before_title_click_ok()
		await _case_notice_keys()
		await _case_review_conflicts_focus()
		await _case_backup_poll_and_game_input()
		await _case_title_without_notice()
		await _case_reset_restores_muted_nodes()
		if mode == MODE_PUSH_ONLY and _window_events != 0:
			_fail("push_input-only mode observed %d Window.window_input events" % _window_events)
		elif mode == MODE_DUAL and _window_events == 0:
			_fail("dual-path mode did not emit Window.window_input")
		print("HeadlessModsUi2Test: MODE=%s %s passes=%d failures=%d window_input_events=%d" % [
			mode, "PASS" if _mode_failures == 0 else "FAIL", _mode_passes, _mode_failures, _window_events])
	root.window_input.disconnect(_on_window_event)
	if _failures == 0:
		print("HeadlessModsUi2Test: RESULT=PASS")
		quit(0)
	else:
		print("HeadlessModsUi2Test: RESULT=FAIL failures=%d" % _failures)
		quit(1)


func _case_duplicate_keeps_first() -> void:
	var before := _failures
	var enabled := ModManager.enabled_mod_ids()
	if enabled.find("mod_first") < 0 or enabled.find("mod_second") < 0:
		_fail("duplicate load-order row did not keep the first enabled entry: %s" % str(enabled))
	if enabled.size() > 0 and enabled[0] != "mod_first":
		_fail("duplicate load-order row changed priority: %s" % str(enabled))
	if ModManager.skipped_mods().has("mod_first"):
		_fail("duplicate load-order row incorrectly skipped the mod id")
	var duplicate_ok := false
	for issue in ModManager.load_order_issues():
		if str(issue.get("reason", "")).findn("duplicate") >= 0:
			duplicate_ok = true
	if not duplicate_ok:
		_fail("duplicate row warning missing")
	if _failures == before:
		_pass("duplicate load-order row keeps the first entry and warns")


func _assert_muted(title: Variant, tag: String) -> void:
	if title == null or not is_instance_valid(title):
		_fail("%s: title missing" % tag)
		return
	if title.is_processing_input() or title.is_processing_unhandled_input() or title.is_processing():
		_fail("%s: title still processes input/polls (input=%s unhandled=%s process=%s)" % [tag, str(title.is_processing_input()), str(title.is_processing_unhandled_input()), str(title.is_processing())])
	if _window_hooked(title):
		_fail("%s: title still connected to Window.window_input" % tag)


func _assert_restored(title: Variant, tag: String) -> void:
	if not _title_alive(title):
		_fail("%s: title not alive" % tag)
		return
	if not title.is_processing_input() or not title.is_processing() or not title.is_processing_unhandled_input():
		_fail("%s: title input not restored (input=%s process=%s)" % [tag, str(title.is_processing_input()), str(title.is_processing())])
	if not _window_hooked(title):
		_fail("%s: title Window.window_input connection not restored" % tag)


func _case_notice_before_title_click_ok() -> void:
	var before := _failures
	await _clear_modals()
	await _clear_titles()
	# Live order: the notice exists before LivingTitleBoot is added.
	var notice := await _open_notice()
	if _notice() == null:
		_fail("notice did not open")
		return
	var title := _new_title()
	await _frames(4)
	_assert_muted(title, "title added after notice")
	var ok := notice.find_child("Dismiss", true, false) as Button
	if ok == null:
		_fail("OK button missing")
		return
	var fo0 := root.gui_get_focus_owner()
	if fo0 != ok:
		_fail("focus is not on OK after the notice opened (focus=%s)" % _focus_name())
	var skipped := notice.find_child("SkippedRows", true, false) as VBoxContainer
	var broken := skipped.get_child(0) as Label if skipped != null and skipped.get_child_count() > 0 else null
	if broken == null or not broken.is_visible_in_tree():
		_fail("broken-mod row missing or not visible")
	elif broken.text.findn("Tooling: max efficiency") < 0 or broken.text.contains("$."):
		_fail("broken-mod row is not readable: %s" % broken.text)
	elif broken.tooltip_text.find("$.tooling.max_efficiency") < 0:
		_fail("broken-mod row lost its raw tooltip: %s" % broken.tooltip_text)
	await _click(ok.get_global_rect().get_center())
	await _frames(2)
	if _notice() != null:
		_fail("clicking OK did not close the notice")
	if not _title_alive(title):
		_fail("clicking OK reached the title and started the campaign")
	if _cc() != null:
		_fail("clicking OK opened the Command Center")
	_assert_restored(title, "after OK")
	if _failures == before:
		_pass("notice before title: title muted, focus on OK, readable reason, OK click closes only the notice")
	await _clear_titles()


func _case_notice_keys() -> void:
	for code in [KEY_ENTER, KEY_SPACE, KEY_ESCAPE]:
		var before := _failures
		var key_name: String = {KEY_ENTER: "Enter", KEY_SPACE: "Space", KEY_ESCAPE: "Esc"}[code]
		await _clear_modals()
		await _clear_titles()
		var notice := await _open_notice()
		var title := _new_title()
		await _frames(4)
		_assert_muted(title, "%s setup" % key_name)
		var ok := notice.find_child("Dismiss", true, false) as Button
		if ok != null and root.gui_get_focus_owner() != ok:
			_fail("%s setup: focus not on OK (focus=%s)" % [key_name, _focus_name()])
		await _key(code, 30 if code == KEY_SPACE else 1)
		if _notice() != null:
			_fail("%s on focused OK did not close the notice" % key_name)
		if not _title_alive(title):
			_fail("%s reached the title and started the campaign" % key_name)
		if _cc() != null:
			_fail("%s opened the Command Center behind the notice" % key_name)
		_assert_restored(title, "after %s" % key_name)
		if _failures == before:
			_pass("%s with OK focused closes only the notice; title untouched" % key_name)
	# Enter / Space with Review conflicts focused.
	for code in [KEY_ENTER, KEY_SPACE]:
		var before := _failures
		var key_name := "Enter" if code == KEY_ENTER else "Space"
		await _clear_modals()
		await _clear_titles()
		var notice := await _open_notice()
		var title := _new_title()
		await _frames(4)
		var review := notice.find_child("ReviewConflicts", true, false) as Button
		if review == null or not review.visible:
			_fail("Review conflicts button missing")
			return
		review.grab_focus()
		await process_frame
		await _key(code)
		if _notice() != null:
			_fail("%s on Review did not close the notice" % key_name)
		if _conflict() == null:
			_fail("%s on focused Review did not open the conflict screen" % key_name)
		if not _title_alive(title):
			_fail("%s on Review reached the title" % key_name)
		if _failures == before:
			_pass("%s with Review focused opens the conflict screen" % key_name)
		await _clear_modals()
	await _clear_titles()


func _case_review_conflicts_focus() -> void:
	var before := _failures
	await _clear_modals()
	await _clear_titles()
	var notice := await _open_notice()
	var title := _new_title()
	await _frames(4)
	var review := notice.find_child("ReviewConflicts", true, false) as Button
	if review == null or not review.visible:
		_fail("Review conflicts button missing")
		return
	await _click(review.get_global_rect().get_center())
	await _frames(3)
	var conflict := _conflict()
	if conflict == null:
		_fail("clicking Review conflicts did not open the conflict screen")
		return
	if _notice() != null:
		_fail("Review conflicts left the notice open")
	if not _title_alive(title):
		_fail("clicking Review conflicts reached the title")
	_assert_muted(title, "conflict screen open")
	if conflict.layer <= 135:
		_fail("conflict screen layer %d is not above the notice" % conflict.layer)
	var fo := root.gui_get_focus_owner()
	if fo == null or not conflict.is_ancestor_of(fo):
		_fail("conflict screen did not take focus (focus=%s)" % _focus_name())
	# Esc closes only the conflict screen.
	await _key(KEY_ESCAPE)
	await _frames(2)
	if _conflict() != null:
		_fail("Esc did not close the conflict screen")
	if _cc() != null:
		_fail("Esc on the conflict screen opened the Command Center")
	if not _title_alive(title):
		_fail("Esc on the conflict screen reached the title")
	_assert_restored(title, "after conflict close")
	var begin := title.find_child("LivingTitleBegin", true, false) as Control
	if begin == null or root.gui_get_focus_owner() != begin:
		_fail("focus did not return to Begin after the conflict screen closed (focus=%s)" % _focus_name())
	if _failures == before:
		_pass("Review click opens the conflict screen above, Esc closes only it, focus returns to Begin")
	await _clear_titles()


func _case_backup_poll_and_game_input() -> void:
	var before := _failures
	await _clear_modals()
	await _clear_titles()
	var game: Array[Node] = []
	for group_name in ["map_renderer", "camera_controller", "top_info_bar"]:
		var n := Node.new()
		n.name = "ModsUi2Stub_" + group_name
		root.add_child(n)
		n.add_to_group(group_name)
		n.set_process_input(true)
		n.set_process_unhandled_input(true)
		game.append(n)
	var notice := await _open_notice()
	var title := _new_title()
	await _frames(4)
	for n in game:
		if n.is_processing_input() or n.is_processing_unhandled_input():
			_fail("%s still receives input while the notice is open" % n.name)
	if not notice.is_in_group("away_overlay"):
		_fail("notice does not hold the clock as an away overlay")
	# TestRunner's backup poll calls these same entry points directly.
	var ptr: String = str(title.call("handle_live_pointer", null))
	if ptr != "mods_modal":
		_fail("backup pointer poll was not blocked by the notice (%s)" % ptr)
	var began: Dictionary = title.call("handle_live_begin")
	if str(began.get("mode", "")) != "mods_modal":
		_fail("backup Begin poll was not blocked by the notice")
	if bool(title.call("handle_live_escape")):
		_fail("backup Esc poll was not blocked by the notice")
	await _frames(2)
	if not _title_alive(title):
		_fail("backup poll started the campaign")
	if _cc() != null:
		_fail("backup Esc poll opened the Command Center")
	await _key(KEY_ESCAPE)
	for n in game:
		if not n.is_processing_input() or not n.is_processing_unhandled_input():
			_fail("%s input was not restored after the notice closed" % n.name)
		_drop(n)
	if _failures == before:
		_pass("notice blocks backup title polling and game input, and restores game input")
	await _clear_titles()


func _case_title_without_notice() -> void:
	# Begin by click.
	var before := _failures
	await _clear_modals()
	await _clear_titles()
	var title := _new_title()
	await _frames(4)
	if _notice() != null:
		_fail("notice unexpectedly open")
	var begin := title.find_child("LivingTitleBegin", true, false) as Button
	if begin == null:
		_fail("real title Begin button missing")
		return
	if root.gui_get_focus_owner() != begin:
		begin.grab_focus()
		await process_frame
	# Keyboard navigation: ui_focus_next moves focus off Begin, ui_focus_prev back.
	await _key(KEY_TAB)
	var after_tab := root.gui_get_focus_owner()
	if after_tab == begin:
		# Fall back to arrow navigation if Tab is not bound.
		await _key(KEY_DOWN)
		after_tab = root.gui_get_focus_owner()
	if after_tab == null or after_tab == begin:
		_fail("keyboard navigation did not move focus off Begin (focus=%s)" % _focus_name())
	if not _title_alive(title):
		_fail("keyboard navigation started the campaign")
	if _failures == before:
		_pass("no notice: keyboard navigation moves focus on the title")

	before = _failures
	await _clear_modals()
	await _clear_titles()
	title = _new_title()
	await _frames(4)
	begin = title.find_child("LivingTitleBegin", true, false) as Button
	await _click(begin.get_global_rect().get_center())
	await _frames(3)
	if _title_alive(title):
		_fail("no notice: clicking Begin did not start the campaign")
	if _failures == before:
		_pass("no notice: Begin click starts the campaign")

	for code in [KEY_ENTER, KEY_SPACE]:
		before = _failures
		var key_name := "Enter" if code == KEY_ENTER else "Space"
		await _clear_modals()
		await _clear_titles()
		title = _new_title()
		await _frames(4)
		await _key(code)
		await _frames(2)
		if _title_alive(title):
			_fail("no notice: %s did not start the campaign" % key_name)
		if _failures == before:
			_pass("no notice: %s on the title starts the campaign" % key_name)

	before = _failures
	await _clear_modals()
	await _clear_titles()
	title = _new_title()
	await _frames(4)
	await _key(KEY_ESCAPE)
	await _frames(3)
	if _cc() == null:
		_fail("no notice: Esc on the title did not open the Command Center")
	if _failures == before:
		_pass("no notice: Esc on the title opens the Command Center")
	await _clear_modals()
	await _clear_titles()


func _write_json(path: String, data: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(data, "\t"))
		f.close()


func _write_mod(mod_id: String, mod_name: String, overlay: Dictionary) -> void:
	_write_json("user://mods/%s/mod.json" % mod_id, {"id": mod_id, "name": mod_name, "version": "1.0.0"})
	_write_json("user://mods/%s/data/production/production_line_rules.json" % mod_id, overlay)


func _case_reset_restores_muted_nodes() -> void:
	await _clear_modals()
	await _clear_titles()
	# Hold the guard directly with two nested holds, without an open notice.
	var holder := Node.new()
	root.add_child(holder)
	var game := Node.new()
	game.name = "ModsUi2Stub_reset"
	root.add_child(game)
	game.add_to_group("map_renderer")
	game.set_process_input(true)
	game.set_process_unhandled_input(true)
	var title := _new_title()
	await _frames(4)
	var saved_mode: int = title.process_mode
	var before := _failures
	ModModalInputGuard.acquire(holder)
	ModModalInputGuard.acquire(holder)
	_assert_muted(title, "before test reset")
	if game.is_processing_input():
		_fail("before test reset: game input not muted")
	ModModalInputGuard.reset_for_test()
	if ModModalInputGuard.is_held() or ModModalInputGuard.blocks_title_input():
		_fail("test reset left the modal guard active")
	_assert_restored(title, "after test reset")
	if title.process_mode != saved_mode or title.has_meta(ModModalInputGuard.META):
		_fail("test reset did not restore the title process mode and clear saved state")
	if not game.is_processing_input() or not game.is_processing_unhandled_input() or game.has_meta(ModModalInputGuard.GAME_META):
		_fail("test reset did not restore game input")
	# A second reset must be harmless.
	ModModalInputGuard.reset_for_test()
	_assert_restored(title, "after repeated test reset")
	await _frames(1)
	if _failures == before:
		_pass("test reset restores muted title and game input")
	_drop(game)
	_drop(holder)
	await _clear_titles()
