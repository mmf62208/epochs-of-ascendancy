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
	await _case_notice_blocks_begin(Vector2i(1280, 800), 1.0)
	await _case_notice_blocks_begin(Vector2i(1280, 800), 1.65)
	await _case_notice_blocks_begin(Vector2i(1024, 768), 1.0)
	await _case_notice_focused_begin_keys()
	await _case_review_from_notice_focus()
	_case_readable_labels()
	_case_title_insets()
	_case_notice_lists_load_order_issues()
	call_deferred("_capture_and_finish")


func _reset() -> void:
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()
	ModModalInputGuard.reset_for_test()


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
	# MODS-UI-2: the playtest host may also have opened the post-load notice.
	# Space must stay blocked while that notice remains, and work after it closes.
	var open_notice := root.get_node_or_null("ModsPostLoadNotice")
	if open_notice != null and is_instance_valid(open_notice) and not open_notice.is_queued_for_deletion():
		_push_space()
		if bool(bar.get("is_paused")) != true or bool(tm.call("is_paused")) != paused_before:
			_fail("TopInfoBar Space toggled pause while the post-load notice was open")
			return
		if is_instance_valid(open_notice) and not open_notice.is_queued_for_deletion() and open_notice.is_inside_tree():
			open_notice.call("dismiss")
		await process_frame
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
	var skipped_rows := notice.find_child("SkippedRows", true, false) as VBoxContainer
	var reason_label := skipped_rows.get_child(0) as Label if skipped_rows != null and skipped_rows.get_child_count() > 0 else null
	if reason_label == null or not reason_label.text.contains("expected") or reason_label.text.contains("$."):
		_fail("notice omitted readable skip reason: %s" % (reason_label.text if reason_label != null else "missing"))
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


class _TitleBootStub extends Node:
	var campaign: int = 0
	var begin_rect: Rect2 = Rect2()
	var _closed: bool = true

	func _ready() -> void:
		process_mode = Node.PROCESS_MODE_ALWAYS
		set_process_input(true)

	func _input(event: InputEvent) -> void:
		if event is InputEventMouseButton:
			var mb := event as InputEventMouseButton
			if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT and begin_rect.has_point(mb.position):
				campaign += 1
		if event is InputEventKey:
			var key := event as InputEventKey
			if key.pressed and not key.echo and (key.keycode == KEY_ENTER or key.keycode == KEY_SPACE or key.physical_keycode == KEY_ENTER or key.physical_keycode == KEY_SPACE):
				campaign += 1


func _apply_ui_scale(factor: float) -> void:
	_apply_window(Vector2i(1280, 800), factor)


func _apply_window(size: Vector2i, scale: float) -> void:
	var win := root as Window
	if win == null:
		return
	win.size = size
	if is_equal_approx(scale, 1.0):
		win.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
		win.content_scale_factor = 1.0
		win.content_scale_size = Vector2i(0, 0)
		return
	win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	win.content_scale_factor = 1.0
	win.content_scale_size = Vector2i(
		maxi(1, int(round(float(size.x) / scale))),
		maxi(1, int(round(float(size.y) / scale)))
	)


func _click_at(pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	ev.position = pos
	ev.global_position = pos
	root.push_input(ev, true)
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pos
	up.global_position = pos
	root.push_input(up, true)


func _push_key(code: Key) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = true
	ev.echo = false
	root.push_input(ev, true)


func _free_named(nm: String) -> void:
	var n := root.get_node_or_null(nm)
	if n == null:
		return
	var p := n.get_parent()
	if p != null:
		p.remove_child(n)
	n.queue_free()


func _case_notice_blocks_begin(win_size: Vector2i, scale: float) -> void:
	var tag := "%dx%d scale=%s" % [win_size.x, win_size.y, str(scale)]
	ModModalInputGuard.reset_for_test()
	_apply_window(win_size, scale)
	_free_named("ModsPostLoadNotice")
	_free_named("LivingTitleBoot")
	_free_named("TitleBeginLayer")
	var title_layer := CanvasLayer.new()
	title_layer.name = "TitleBeginLayer"
	title_layer.layer = 120
	root.add_child(title_layer)
	var begin := Button.new()
	begin.name = "Begin"
	begin.text = "Begin · Germany · 1936"
	begin.focus_mode = Control.FOCUS_ALL
	begin.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	begin.anchor_top = 1.0
	begin.anchor_bottom = 1.0
	begin.offset_left = 36.0
	begin.offset_right = 420.0
	begin.offset_top = -150.0
	begin.offset_bottom = -86.0
	var begin_fired: Array = [0]
	begin.pressed.connect(func() -> void:
		begin_fired[0] = int(begin_fired[0]) + 1
	)
	title_layer.add_child(begin)
	var boot := _TitleBootStub.new()
	boot.name = "LivingTitleBoot"
	root.add_child(boot)
	var notice_script: GDScript = load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript
	var notice: CanvasLayer = notice_script.new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await process_frame
	await process_frame
	if notice.has_method("_layout_panel"):
		notice.call("_layout_panel")
	await process_frame
	boot.begin_rect = begin.get_global_rect()
	var dim := notice.find_child("Dim", true, false) as Control
	if dim == null or dim.mouse_filter != Control.MOUSE_FILTER_STOP:
		_fail("notice Dim must MOUSE_FILTER_STOP the full rect (%s)" % tag)
		_apply_ui_scale(1.0)
		return
	var panel := notice.find_child("Panel", true, false) as Control
	if panel == null:
		_fail("notice panel missing (%s)" % tag)
		_apply_ui_scale(1.0)
		return
	# Top-center: sit below the top bar, not over Begin at the bottom of the card.
	if panel.offset_top > 200.0:
		_fail("notice should sit top-center below the top bar, offset_top=%s (%s)" % [str(panel.offset_top), tag])
		_apply_ui_scale(1.0)
		return
	var begin_r := begin.get_global_rect()
	var panel_r := panel.get_global_rect()
	if panel_r.intersects(begin_r):
		_fail("notice panel overlaps Begin rect panel=%s begin=%s (%s)" % [str(panel_r), str(begin_r), tag])
		_apply_ui_scale(1.0)
		return
	var review := notice.find_child("ReviewConflicts", true, false) as Control
	var ok := notice.find_child("Dismiss", true, false) as Control
	if review == null or ok == null:
		_fail("notice buttons missing (%s)" % tag)
		_apply_ui_scale(1.0)
		return
	if review.get_global_rect().intersects(begin_r) or ok.get_global_rect().intersects(begin_r):
		_fail("notice buttons overlap Begin rect (%s)" % tag)
		_apply_ui_scale(1.0)
		return
	var before := int(begin_fired[0])
	var camp_before := boot.campaign
	_click_at(review.get_global_rect().get_center())
	await process_frame
	# Review closes the notice; recapture a fresh one for the remaining clicks.
	if int(begin_fired[0]) != before or boot.campaign != camp_before:
		_fail("clicking Review conflicts started Begin/campaign (%s fired=%s camp=%s)" % [tag, str(begin_fired[0]), str(boot.campaign)])
		_apply_ui_scale(1.0)
		return
	# Rebuild notice for OK / overlap / keys (Review already dismissed it).
	_free_named("ModConflictScreen")
	_free_named("ModsPostLoadNotice")
	ModModalInputGuard.reset_for_test()
	notice = notice_script.new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await process_frame
	await process_frame
	if notice.has_method("_layout_panel"):
		notice.call("_layout_panel")
	await process_frame
	ok = notice.find_child("Dismiss", true, false) as Control
	review = notice.find_child("ReviewConflicts", true, false) as Control
	panel = notice.find_child("Panel", true, false) as Control
	if panel == null or ok == null or review == null:
		_fail("rebuilt notice missing panel/buttons (%s)" % tag)
		_apply_ui_scale(1.0)
		return
	begin_r = begin.get_global_rect()
	if panel.get_global_rect().intersects(begin_r):
		_fail("rebuilt notice panel overlaps Begin rect (%s)" % tag)
		_apply_ui_scale(1.0)
		return
	before = int(begin_fired[0])
	camp_before = boot.campaign
	_click_at(ok.get_global_rect().get_center())
	await process_frame
	if int(begin_fired[0]) != before or boot.campaign != camp_before:
		_fail("clicking OK started Begin/campaign (%s)" % tag)
		_apply_ui_scale(1.0)
		return
	_free_named("ModsPostLoadNotice")
	ModModalInputGuard.reset_for_test()
	notice = notice_script.new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await process_frame
	await process_frame
	before = int(begin_fired[0])
	camp_before = boot.campaign
	_click_at(begin.get_global_rect().get_center())
	await process_frame
	_push_key(KEY_ENTER)
	await process_frame
	# MODS-UI-2: the notice now focuses OK, so Enter activates OK and closes the
	# notice. Only send Space while the notice is still open.
	var still_open := root.get_node_or_null("ModsPostLoadNotice")
	if still_open != null and is_instance_valid(still_open) and not still_open.is_queued_for_deletion():
		_push_key(KEY_SPACE)
	await process_frame
	if int(begin_fired[0]) != before:
		_fail("Begin.pressed fired through the notice modal (%s count=%s)" % [tag, str(begin_fired[0])])
		_apply_ui_scale(1.0)
		return
	if boot.campaign != camp_before:
		_fail("campaign started through the notice modal (%s camp=%s)" % [tag, str(boot.campaign)])
		_apply_ui_scale(1.0)
		return
	_pass("notice modal does not overlap Begin and blocks click-through (%s)" % tag)
	_free_named("ModsPostLoadNotice")
	_free_named("LivingTitleBoot")
	_free_named("TitleBeginLayer")
	_apply_ui_scale(1.0)
	ModModalInputGuard.reset_for_test()


func _spawn_notice_vs_begin() -> Dictionary:
	ModModalInputGuard.reset_for_test()
	_apply_window(Vector2i(1280, 800), 1.0)
	_free_named("ModsPostLoadNotice")
	_free_named("ModConflictScreen")
	_free_named("LivingTitleBoot")
	_free_named("TitleBeginLayer")
	var title_layer := CanvasLayer.new()
	title_layer.name = "TitleBeginLayer"
	title_layer.layer = 120
	root.add_child(title_layer)
	var begin := Button.new()
	begin.name = "Begin"
	begin.text = "Begin · Germany · 1936"
	begin.focus_mode = Control.FOCUS_ALL
	var begin_fired: Array = [0]
	begin.pressed.connect(func() -> void:
		begin_fired[0] = int(begin_fired[0]) + 1
	)
	title_layer.add_child(begin)
	var boot := _TitleBootStub.new()
	boot.name = "LivingTitleBoot"
	root.add_child(boot)
	var notice_script: GDScript = load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript
	var notice: CanvasLayer = notice_script.new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	return {"notice": notice, "boot": boot, "begin_fired": begin_fired}


func _case_notice_focused_begin_keys() -> void:
	await _assert_focused_notice_button_keys("Dismiss", true)
	await _assert_focused_notice_button_keys("ReviewConflicts", false)


func _assert_focused_notice_button_keys(button_name: String, is_ok: bool) -> void:
	var tag := "OK" if is_ok else "Review conflicts"
	# Enter, then Space, each with the named button focused.
	for code in [KEY_ENTER, KEY_SPACE]:
		var key_name := "Enter" if code == KEY_ENTER else "Space"
		var setup: Dictionary = _spawn_notice_vs_begin()
		var notice: CanvasLayer = setup["notice"]
		var boot: _TitleBootStub = setup["boot"]
		var begin_fired: Array = setup["begin_fired"]
		await process_frame
		await process_frame
		if notice.has_method("_layout_panel"):
			notice.call("_layout_panel")
		await process_frame
		var btn := notice.find_child(button_name, true, false) as Button
		if btn == null or not btn.visible:
			_fail("focused %s: %s button missing" % [tag, button_name])
			_apply_ui_scale(1.0)
			return
		btn.grab_focus()
		await process_frame
		if root.gui_get_focus_owner() != btn:
			_fail("focused %s: could not grab_focus before %s" % [tag, key_name])
			_apply_ui_scale(1.0)
			return
		var camp_before: int = boot.campaign
		var begin_before: int = int(begin_fired[0])
		_push_key(code)
		await process_frame
		await process_frame
		if boot.campaign != camp_before or int(begin_fired[0]) != begin_before:
			_fail("focused %s + %s started campaign (boot=%s begin=%s)" % [tag, key_name, str(boot.campaign), str(begin_fired[0])])
			_apply_ui_scale(1.0)
			return
		var leftover: Node = root.get_node_or_null("ModsPostLoadNotice")
		var notice_open: bool = leftover != null and is_instance_valid(leftover) and not leftover.is_queued_for_deletion() and leftover.visible
		if is_ok:
			if notice_open:
				_fail("focused OK + %s did not close the notice" % key_name)
				_apply_ui_scale(1.0)
				return
		else:
			if notice_open:
				_fail("focused Review + %s left the notice open" % key_name)
				_apply_ui_scale(1.0)
				return
			var screen := root.get_node_or_null("ModConflictScreen") as CanvasLayer
			if screen == null or not is_instance_valid(screen) or screen.is_queued_for_deletion():
				_fail("focused Review + %s did not open the conflict screen" % key_name)
				_apply_ui_scale(1.0)
				return
		_free_named("ModsPostLoadNotice")
		_free_named("ModConflictScreen")
		_free_named("LivingTitleBoot")
		_free_named("TitleBeginLayer")
		ModModalInputGuard.reset_for_test()
	_pass("focused %s: Enter then Space activate the button and do not start the campaign" % tag)
	_apply_ui_scale(1.0)


func _case_review_from_notice_focus() -> void:
	ModModalInputGuard.reset_for_test()
	_free_named("ModsPostLoadNotice")
	_free_named("ModConflictScreen")
	var notice_script: GDScript = load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript
	var notice: CanvasLayer = notice_script.new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await process_frame
	await process_frame
	var review := notice.find_child("ReviewConflicts", true, false) as Button
	if review == null:
		_fail("review-from-notice: Review button missing")
		return
	review.emit_signal("pressed")
	await process_frame
	await process_frame
	var leftover := root.get_node_or_null("ModsPostLoadNotice")
	if leftover != null and is_instance_valid(leftover) and not leftover.is_queued_for_deletion() and leftover.visible:
		_fail("review-from-notice: notice still visible over the conflict screen")
		return
	var screen := root.get_node_or_null("ModConflictScreen") as CanvasLayer
	if screen == null or not is_instance_valid(screen) or screen.is_queued_for_deletion():
		_fail("review-from-notice: conflict screen missing")
		return
	var focused: Control = root.gui_get_focus_owner()
	if focused == null or not screen.is_ancestor_of(focused):
		_fail("review-from-notice: conflict screen did not grab_focus (owner=%s)" % str(focused))
		return
	_pass("Review conflicts from notice focuses the conflict screen and closes the notice")


func _case_readable_labels() -> void:
	var leftover := root.get_node_or_null("ModConflictScreen")
	if leftover != null and leftover.has_method("close_screen"):
		leftover.call("close_screen")
	var screen_script: GDScript = load("res://scripts/ui/ModConflictScreen.gd") as GDScript
	var screen: CanvasLayer = screen_script.new() as CanvasLayer
	screen.name = "ModConflictScreen"
	root.add_child(screen)
	var list := screen.find_child("ConflictList", true, false) as VBoxContainer
	if list == null or list.get_child_count() < 1:
		_fail("readable labels: conflict list empty")
		return
	var blob := ""
	var tip := ""
	for child in list.get_children():
		for lab in child.find_children("*", "Label", true, false):
			blob += str((lab as Label).text) + "\n"
			if not str((lab as Label).tooltip_text).is_empty():
				tip = str((lab as Label).tooltip_text)
	if blob.findn("Tooling: max efficiency") < 0:
		_fail("readable labels missing 'Tooling: max efficiency': %s" % blob)
		return
	if blob.findn("Production line rules") < 0:
		_fail("readable labels missing friendly file name: %s" % blob)
		return
	if tip.find("production_line_rules.json") < 0 and tip.find("tooling.max_efficiency") < 0:
		_fail("raw file|record|path tooltip missing: '%s'" % tip)
		return
	_pass("conflict labels are readable with raw key tooltip")


func _case_title_insets() -> void:
	var notice := root.get_node_or_null("ModsPostLoadNotice") as CanvasLayer
	if notice == null or not is_instance_valid(notice):
		var notice_script: GDScript = load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript
		notice = notice_script.new() as CanvasLayer
		notice.name = "ModsPostLoadNotice"
		root.add_child(notice)
	var n_pad := notice.find_child("FramePad", true, false) as MarginContainer
	if n_pad == null or n_pad.get_theme_constant("margin_top") < 40 or n_pad.get_theme_constant("margin_left") < 40:
		_fail("notice title pad too small for corner art")
		return
	var screen := root.get_node_or_null("ModConflictScreen") as CanvasLayer
	if screen == null:
		_fail("title insets: conflict screen missing")
		return
	var c_pad := screen.find_child("FramePad", true, false) as MarginContainer
	if c_pad == null or c_pad.get_theme_constant("margin_top") < 40 or c_pad.get_theme_constant("margin_left") < 40:
		_fail("conflict title pad too small for corner art")
		return
	var pin := root.get_node_or_null("SettingsPin") as Control
	if pin == null:
		pin = root.find_child("SettingsPin", true, false) as Control
	if pin == null:
		_fail("title insets: SettingsPin missing")
		return
	var hdr_pad := pin.find_child("ModsSettingsHeaderPad", true, false) as MarginContainer
	if hdr_pad == null or hdr_pad.get_theme_constant("margin_top") < 12 or hdr_pad.get_theme_constant("margin_left") < 12:
		_fail("Settings Mods title pad too small")
		return
	_pass("panel titles sit inside the decorative corners")


func _case_notice_lists_load_order_issues() -> void:
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", {"tooling": {"max_efficiency": 88}})
	_write_mod("mod_broken", "Broken", {"tooling": {"max_efficiency": "hot"}})
	_write_json("user://mods/load_order.json", {
		"mods": [
			{"id": "mod_first", "enabled": true},
			123,
			{"id": "mod_second", "enabled": true},
			{"id": "mod_broken", "enabled": true},
		],
	})
	_reset()
	var _loaded: Dictionary = JsonDataLoader.load_dict(RULES_PATH, false)
	var issues: Array = ModManager.load_order_issues()
	if issues.is_empty():
		_fail("notice load-order issues: engine list empty")
		return
	_free_named("ModsPostLoadNotice")
	var notice_script: GDScript = load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript
	var notice: CanvasLayer = notice_script.new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	var summary := notice.find_child("Summary", true, false) as Label
	if summary == null or summary.text.findn("Load-order row") < 0:
		_fail("notice omitted load-order row reasons: %s" % (summary.text if summary != null else "null"))
		return
	if summary.text.find("1") < 0:
		_fail("notice omitted row index: %s" % summary.text)
		return
	_pass("notice lists skipped load-order rows with index + reason")


func _capture_and_finish() -> void:
	if DisplayServer.get_name() == "headless":
		print("HeadlessModsPriority1bTest: skip screenshots (headless dummy renderer)")
		_finish()
		return
	_wipe_mods()
	_reset()
	_write_mod("mod_first", "First", {"tooling": {"max_efficiency": 77}})
	_write_mod("mod_second", "Second", {"tooling": {"max_efficiency": 88}})
	_write_mod("mod_broken", "Broken", {"tooling": {"max_efficiency": "hot"}})
	_write_json("user://mods/load_order.json", {
		"mods": [
			{"id": "mod_first", "enabled": true},
			123,
			{"id": "mod_second", "enabled": true},
			{"id": "mod_broken", "enabled": true},
		],
	})
	_reset()
	var _loaded: Dictionary = JsonDataLoader.load_dict(RULES_PATH, false)
	_free_named("ModsPostLoadNotice")
	_free_named("ModConflictScreen")
	_hide_root_ui()
	_apply_ui_scale(1.0)
	var win := root as Window
	if win != null:
		win.size = Vector2i(1280, 800)
	_build_country_select_mock()
	var notice_script: GDScript = load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript
	var notice: CanvasLayer = notice_script.new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await process_frame
	await process_frame
	if notice.has_method("_layout_panel"):
		notice.call("_layout_panel")
	await process_frame
	if RenderingServer.has_method("force_draw"):
		RenderingServer.call("force_draw")
	var abs_dir := ProjectSettings.globalize_path(SHOT_DIR)
	DirAccess.make_dir_recursive_absolute(abs_dir)
	_shot_named("post_load_notice", notice)
	var review := notice.find_child("ReviewConflicts", true, false) as Button
	if review != null:
		review.emit_signal("pressed")
	await process_frame
	await process_frame
	if RenderingServer.has_method("force_draw"):
		RenderingServer.call("force_draw")
	_shot_named("conflict_screen", root.get_node_or_null("ModConflictScreen"))
	_free_named("ModConflictScreen")
	_free_named("ModsPostLoadNotice")
	_free_named("CountrySelectMock")
	_free_named("SettingsPin")
	var pause := CanvasLayer.new()
	pause.name = "SettingsShot"
	pause.layer = 130
	root.add_child(pause)
	var frame := PanelContainer.new()
	frame.name = "PauseFrame"
	frame.set_anchors_preset(Control.PRESET_CENTER)
	frame.offset_left = -280.0
	frame.offset_top = -260.0
	frame.offset_right = 280.0
	frame.offset_bottom = 260.0
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel(frame)
	pause.add_child(frame)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 48)
	pad.add_theme_constant_override("margin_right", 48)
	pad.add_theme_constant_override("margin_top", 48)
	pad.add_theme_constant_override("margin_bottom", 20)
	frame.add_child(pad)
	var pin := VBoxContainer.new()
	pin.name = "SettingsPin"
	pad.add_child(pin)
	var mount_script: GDScript = load("res://scripts/ui/ModsSettingsMount.gd") as GDScript
	if mount_script != null:
		var mount: RefCounted = mount_script.new()
		mount.call("fill_into", pin)
	await process_frame
	await process_frame
	if RenderingServer.has_method("force_draw"):
		RenderingServer.call("force_draw")
	_shot_named("mods_settings", frame)
	_finish()


func _hide_root_ui() -> void:
	for child in root.get_children():
		if child is CanvasItem:
			(child as CanvasItem).visible = false
		elif child is CanvasLayer:
			(child as CanvasLayer).visible = false


func _build_country_select_mock() -> void:
	_free_named("CountrySelectMock")
	var layer := CanvasLayer.new()
	layer.name = "CountrySelectMock"
	layer.layer = 120
	root.add_child(layer)
	var card := PanelContainer.new()
	card.name = "Card"
	card.set_anchors_preset(Control.PRESET_TOP_LEFT)
	card.offset_left = 16.0
	card.offset_top = 56.0
	card.offset_right = 420.0
	card.offset_bottom = 760.0
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel(card)
	layer.add_child(card)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 28)
	pad.add_theme_constant_override("margin_right", 28)
	pad.add_theme_constant_override("margin_top", 36)
	pad.add_theme_constant_override("margin_bottom", 20)
	card.add_child(pad)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	pad.add_child(col)
	var title := Label.new()
	title.text = "Epochs of Ascendancy"
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_column_header(title)
	col.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(spacer)
	var begin := Button.new()
	begin.name = "Begin"
	begin.text = "Begin · Germany · 1936"
	begin.custom_minimum_size = Vector2(0, 40)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_primary_button(begin)
	col.add_child(begin)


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
