extends SceneTree

## MODS-PRIORITY-1b. Conflict screen + post-load notice construct without errors.
##
##   tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessModsPriority1bTest.gd

const RULES_PATH := "res://data/production/production_line_rules.json"
const SHOT_DIR := "res://docs/evidence/mods-priority-1"

var _failures: int = 0
var _shot_paths: PackedStringArray = PackedStringArray()


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessModsPriority1bTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessModsPriority1bTest: ", msg)


func _run() -> void:
	_reset()
	_wipe_mods()
	_write_mod("mod_first", "First", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", {"tooling": {"max_efficiency": 88}})
	_write_json("user://mods/load_order.json", {
		"mods": [
			{"id": "mod_first", "enabled": true},
			{"id": "mod_second", "enabled": true},
		],
	})
	_write_mod("mod_broken", "Broken", {"tooling": {"max_efficiency": "hot"}})
	var rows: Array = [
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
		{"id": "mod_broken", "enabled": true},
	]
	_write_json("user://mods/load_order.json", {"mods": rows})
	_reset()
	var _loaded: Dictionary = JsonDataLoader.load_dict(RULES_PATH, false)

	if ModManager.get_conflicts().is_empty():
		_fail("expected a conflict for the UI")
		_finish()
		return
	if not ModManager.skipped_mods().has("mod_broken"):
		_fail("expected broken mod skip for the notice")
		_finish()
		return

	_case_settings_mount()
	await _case_conflict_screen()
	await _case_conflict_swallows_space()
	_case_reopen_after_queue_free()
	_case_notice()
	_case_toast_gone()
	_case_notice_retry_flag()
	call_deferred("_capture_and_finish")


func _reset() -> void:
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()


func _wipe_mods() -> void:
	var abs_mods := ProjectSettings.globalize_path("user://mods")
	if not abs_mods.is_empty():
		OS.execute("rm", PackedStringArray(["-rf", abs_mods]), [], true)


func _write_json(path: String, data: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		_fail("could not write %s" % path)
		return
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func _write_mod(mod_id: String, name: String, overlay: Dictionary) -> void:
	var root := "user://mods/%s" % mod_id
	_write_json(root.path_join("mod.json"), {"id": mod_id, "name": name, "version": "1.0.0"})
	_write_json(root.path_join("data/production/production_line_rules.json"), overlay)


func _case_settings_mount() -> void:
	var pin := VBoxContainer.new()
	pin.name = "SettingsPin"
	root.add_child(pin)
	var mount_script: GDScript = load("res://scripts/ui/ModsSettingsMount.gd") as GDScript
	if mount_script == null:
		_fail("ModsSettingsMount failed to load")
		return
	var mount: RefCounted = mount_script.new()
	var block: Control = mount.call("fill_into", pin) as Control
	if block == null:
		_fail("settings mount returned null")
		return
	if pin.get_node_or_null("ModsSettings") == null:
		_fail("ModsSettings block missing")
		return
	if pin.find_child("ModsConflictsButton", true, false) == null:
		_fail("conflicts button missing")
		return
	if pin.find_child("ModsList", true, false) == null:
		_fail("mods list missing")
		return
	var broken_row := pin.find_child("ModRow_mod_broken", true, false)
	if broken_row == null:
		_fail("mod_broken row missing")
		return
	var skip_tip := ""
	for child in broken_row.get_children():
		if child is Label and str((child as Label).text) == "skipped":
			skip_tip = str((child as Label).tooltip_text)
	if skip_tip.findn("hot") < 0 and skip_tip.findn("number") < 0 and skip_tip.findn("expected") < 0:
		_fail("skipped label missing reason tooltip: '%s'" % skip_tip)
		return
	var first_row := pin.find_child("ModRow_mod_first", true, false)
	if first_row == null:
		_fail("mod_first row missing")
		return
	var chk := first_row.find_child("Enabled", true, false) as CheckButton
	if chk == null or not chk.button_pressed:
		_fail("mod_first enable toggle should be on")
		return
	_pass("mod list panel builds on SettingsPin")


func _case_conflict_screen() -> void:
	var screen_script: GDScript = load("res://scripts/ui/ModConflictScreen.gd") as GDScript
	if screen_script == null:
		_fail("ModConflictScreen failed to load")
		return
	var screen: CanvasLayer = screen_script.new() as CanvasLayer
	screen.name = "ModConflictScreen"
	root.add_child(screen)
	if screen == null:
		_fail("conflict screen null")
		return
	await process_frame
	await process_frame
	if screen.find_child("ConflictList", true, false) == null:
		_fail("conflict list missing")
		return
	var list := screen.find_child("ConflictList", true, false) as VBoxContainer
	if list == null or list.get_child_count() < 1:
		_fail("conflict list empty")
		return
	if screen.layer < 140:
		_fail("conflict screen layer %d should sit above pause (130)" % screen.layer)
		return
	var dim := screen.find_child("Dim", true, false) as Control
	if dim == null or dim.mouse_filter != Control.MOUSE_FILTER_STOP:
		_fail("conflict Dim must MOUSE_FILTER_STOP the full rect")
		return
	var focused: Control = root.gui_get_focus_owner()
	if focused == null or not screen.is_ancestor_of(focused):
		_fail("conflict screen did not grab_focus after layout (owner=%s)" % str(focused))
		return
	var esc := InputEventKey.new()
	esc.keycode = KEY_ESCAPE
	esc.pressed = true
	esc.echo = false
	screen.call("_input", esc)
	if is_instance_valid(screen) and not screen.is_queued_for_deletion():
		_fail("Esc should close the conflict screen")
		return
	var rebuilt: CanvasLayer = screen_script.new() as CanvasLayer
	rebuilt.name = "ModConflictScreen"
	root.add_child(rebuilt)
	_pass("conflict screen builds with rows")


func _push_space() -> void:
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.physical_keycode = KEY_SPACE
	space.pressed = true
	space.echo = false
	var vp := root.get_viewport()
	if vp != null:
		vp.push_input(space, true)
	else:
		root.push_input(space)


func _case_conflict_swallows_space() -> void:
	var tm: Node = root.get_node_or_null("/root/TimeManager")
	if tm == null:
		_fail("TimeManager missing for input-swallow test")
		return
	var packed: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if packed == null:
		_fail("TopInfoBar.tscn missing for CLOCK-HOLD Space interaction")
		return
	var bar: Node = packed.instantiate()
	bar.name = "TopInfoBar"
	root.add_child(bar)
	tm.call("set_paused", true)
	tm.call("set_time_scale", 1.0)
	bar.set("is_paused", true)
	var paused_before: bool = bool(tm.call("is_paused"))
	var scale_before: float = float(tm.get("time_scale"))
	var probe := _GameplayProbe.new()
	probe.name = "ModsPriority1bGameplayProbe"
	root.add_child(probe)
	var screen: CanvasLayer = root.get_node_or_null("ModConflictScreen") as CanvasLayer
	if screen == null or not is_instance_valid(screen) or screen.is_queued_for_deletion():
		var screen_script: GDScript = load("res://scripts/ui/ModConflictScreen.gd") as GDScript
		screen = screen_script.new() as CanvasLayer
		screen.name = "ModConflictScreen"
		root.add_child(screen)
	await process_frame
	_push_space()
	if probe.spaces > 0:
		_fail("Space reached gameplay probe while conflict screen open")
		return
	if bool(tm.call("is_paused")) != paused_before:
		_fail("Space toggled pause while conflict screen open")
		return
	if bool(bar.get("is_paused")) != true:
		_fail("TopInfoBar Space unpaused while conflict screen open")
		return
	if abs(float(tm.get("time_scale")) - scale_before) > 0.001:
		_fail("Space changed time scale while conflict screen open")
		return
	_pass("conflict screen swallows Space/hotkeys; pause and speed unchanged")
	if screen.has_method("close_screen"):
		screen.call("close_screen")
	_push_space()
	if bool(bar.get("is_paused")) == true and bool(tm.call("is_paused")) == paused_before:
		_fail("TopInfoBar Space did not toggle pause after conflict screen closed")
		return
	_pass("TopInfoBar Space toggles pause after conflict screen closed")
	bar.set("is_paused", true)
	tm.call("set_paused", true)


func _case_reopen_after_queue_free() -> void:
	var screen_script: GDScript = load("res://scripts/ui/ModConflictScreen.gd") as GDScript
	var leftover: Node = root.get_node_or_null("ModConflictScreen")
	if leftover != null and leftover.has_method("close_screen"):
		leftover.call("close_screen")
	var opened: CanvasLayer = screen_script.new() as CanvasLayer
	opened.name = "ModConflictScreen"
	root.add_child(opened)
	if not is_instance_valid(opened) or opened.is_queued_for_deletion():
		_fail("open produced a queued ModConflictScreen")
		return
	opened.close_screen()
	var found: Node = root.get_node_or_null("ModConflictScreen")
	if found != null and is_instance_valid(found) and not found.is_queued_for_deletion():
		_fail("opener lookup would reuse a dying ModConflictScreen")
		return
	var fresh: CanvasLayer = screen_script.new() as CanvasLayer
	fresh.name = "ModConflictScreen"
	root.add_child(fresh)
	var visible_screen: Node = root.get_node_or_null("ModConflictScreen")
	if visible_screen != fresh:
		_fail("visible ModConflictScreen is not the live reopen node")
		return
	if not is_instance_valid(fresh) or fresh.is_queued_for_deletion() or not fresh.visible:
		_fail("reopen after queue_free vanished")
		return
	if fresh.find_child("ConflictList", true, false) == null:
		_fail("reopened conflict screen missing list")
		return
	_pass("same-frame open/close/reopen yields a live non-queued screen")


class _GameplayProbe extends Node:
	var spaces: int = 0

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		set_process_unhandled_input(true)

	func _unhandled_input(event: InputEvent) -> void:
		if event is InputEventKey:
			var key := event as InputEventKey
			if key.pressed and not key.echo and (key.keycode == KEY_SPACE or key.physical_keycode == KEY_SPACE):
				spaces += 1
				var tm: Node = get_node_or_null("/root/TimeManager")
				if tm != null:
					tm.call("set_paused", not bool(tm.call("is_paused")))
					tm.call("set_time_scale", 4.0)


func _case_notice() -> void:
	if not ModManager.post_load_should_notify():
		_fail("post_load_should_notify false")
		return
	var notice_script: GDScript = load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript
	if notice_script == null:
		_fail("ModsPostLoadNotice failed to load")
		return
	var notice: CanvasLayer = notice_script.new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	if notice == null or not is_instance_valid(notice):
		_fail("post-load notice null")
		return
	var summary := notice.find_child("Summary", true, false) as Label
	if summary == null or summary.text.is_empty():
		_fail("notice summary empty")
		return
	if not summary.text.contains("mod_broken") and not summary.text.contains("Broken"):
		# skip id is mod_broken
		if not summary.text.contains("mod_broken"):
			_fail("notice omitted skipped mod id: %s" % summary.text)
			return
	if not summary.text.contains("expected") and not summary.text.contains("hot") and not summary.text.contains("number"):
		_fail("notice omitted skip reason: %s" % summary.text)
		return
	if not summary.text.contains("conflict"):
		_fail("notice omitted conflict count: %s" % summary.text)
		return
	if notice.find_child("ReviewConflicts", true, false) == null:
		_fail("notice missing review button")
		return
	if notice.layer <= 130 or notice.layer >= 140:
		_fail("notice layer %d should sit above pause/title (130) and under conflict (140)" % notice.layer)
		return
	_pass("post-load notice builds with reason + conflict count")


func _case_toast_gone() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/mods/ModManager.gd")
	if src.contains("show_toast"):
		_fail("emit_player_notices still toasts during load")
		return
	_pass("broken-mod toast during loading screen is gone")


func _case_notice_retry_flag() -> void:
	var old_notice := root.get_node_or_null("ModsPostLoadNotice")
	if old_notice != null:
		var p := old_notice.get_parent()
		if p != null:
			p.remove_child(old_notice)
		old_notice.queue_free()
	var host_script: GDScript = load("res://scripts/ui/PlaytestHudHost.gd") as GDScript
	if host_script == null:
		_fail("PlaytestHudHost failed to load")
		return
	var host: Node = host_script.new()
	host.name = "ModsPriority1bNoticeHost"
	root.add_child(host)
	host.set("_mods_notice_tried", false)
	host.set_meta("eoa_test_notice_script_path", "res://scripts/ui/_missing_mods_notice.gd")
	host.call("_try_mods_post_load_notice")
	if bool(host.get("_mods_notice_tried")):
		_fail("failed notice load set _mods_notice_tried")
		return
	if root.get_node_or_null("ModsPostLoadNotice") != null:
		_fail("failed notice load still spawned a notice")
		return
	host.remove_meta("eoa_test_notice_script_path")
	host.call("_try_mods_post_load_notice")
	if not bool(host.get("_mods_notice_tried")):
		_fail("retry after failed load did not set _mods_notice_tried")
		return
	var notice := root.get_node_or_null("ModsPostLoadNotice")
	if notice == null or not is_instance_valid(notice) or notice.is_queued_for_deletion():
		_fail("retry after failed load did not create the notice")
		return
	_pass("failed notice load leaves tried unset; retry creates the notice")


func _capture_and_finish() -> void:
	if DisplayServer.get_name() == "headless":
		print("HeadlessModsPriority1bTest: skip screenshots (headless dummy renderer)")
		_finish()
		return
	await process_frame
	await process_frame
	if RenderingServer.has_method("force_draw"):
		RenderingServer.call("force_draw")
	var abs_dir := ProjectSettings.globalize_path(SHOT_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	_shot_named("conflict_screen", root.get_node_or_null("ModConflictScreen"))
	_shot_named("post_load_notice", root.get_node_or_null("ModsPostLoadNotice"))
	var pin := root.get_node_or_null("SettingsPin") as Control
	_shot_named("mods_settings", pin)
	_finish()


func _shot_named(stem: String, node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if DisplayServer.get_name() == "headless":
		return
	var win := get_root() as Window
	if win == null:
		return
	var vp := win.get_viewport()
	if vp == null:
		return
	var tex := vp.get_texture()
	if tex == null:
		print("HeadlessModsPriority1bTest: no viewport texture for %s" % stem)
		return
	var img := tex.get_image()
	if img == null or img.get_width() < 2:
		print("HeadlessModsPriority1bTest: empty capture for %s" % stem)
		return
	var rel := "%s/%s.png" % [SHOT_DIR, stem]
	var abs_path := ProjectSettings.globalize_path(rel)
	if img.save_png(abs_path) == OK:
		_shot_paths.append(abs_path)
		print("HeadlessModsPriority1bTest: screenshot %s" % abs_path)
	var art := "/opt/cursor/artifacts/%s.png" % stem
	img.save_png(art)


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessModsPriority1bTest: screenshots=%s" % str(_shot_paths))
	print("HeadlessModsPriority1bTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessModsPriority1bTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)
