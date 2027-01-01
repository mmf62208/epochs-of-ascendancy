extends SceneTree

## MODS-UI-2 fix round 1. Real MapRenderer input handlers sit beside the real
## LivingTitleBoot. The map is re-enabled after the notice opens, as
## TestRunner._ensure_game_interactive does in the live game.
## Every event is delivered once, through Viewport.push_input.
## Clicks use the current center of the actual button at each window size.

const MAP_PICK_ID := 990001

var _failures := 0
var _map: Node = null
var _size := Vector2i(1280, 800)
var _activations := 0


func _init() -> void:
	call_deferred("_run")


func _frames(n: int) -> void:
	for i in n:
		await process_frame


func _check(ok: bool, msg: String) -> void:
	var tag := "%dx%d" % [_size.x, _size.y]
	if ok:
		print("  [PASS] HeadlessModsUi2Fix1Test: %s %s" % [tag, msg])
	else:
		_failures += 1
		print("  [FAIL] HeadlessModsUi2Fix1Test: %s %s" % [tag, msg])


func _drop(n: Variant) -> void:
	if n == null or not is_instance_valid(n):
		return
	if n.is_inside_tree():
		n.get_parent().remove_child(n)
	if not n.is_queued_for_deletion():
		n.queue_free()


func _alive(n: Variant) -> bool:
	return n != null and is_instance_valid(n) and n.is_inside_tree() and not n.is_queued_for_deletion()


func _title_alive(n: Variant) -> bool:
	return _alive(n) and not bool(n.get("_closed"))


func _modal(nm: String) -> Node:
	var n := root.get_node_or_null(nm)
	if _alive(n) and n.visible:
		return n
	return null


func _clear() -> void:
	for nm in ["ModsPostLoadNotice", "ModsPostLoadNotice_dying", "ModConflictScreen", "ModConflictScreen_dying", "MainMenu"]:
		_drop(root.get_node_or_null(nm))
	for n in root.find_children("LivingTitleBoot*", "", true, false):
		_drop(n)
	await _frames(3)


func _deliver(ev: InputEvent) -> void:
	root.push_input(ev, true)


func _key(code: Key, repeats: int = 0) -> void:
	for i in repeats + 1:
		var down := InputEventKey.new()
		down.keycode = code
		down.physical_keycode = code
		down.pressed = true
		down.echo = i > 0
		_deliver(down)
		await _frames(2)
	var up := InputEventKey.new()
	up.keycode = code
	up.physical_keycode = code
	up.pressed = false
	_deliver(up)
	await _frames(3)


func _pointer(pos: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	_deliver(motion)
	await _frames(1)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = pos
		ev.global_position = pos
		ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
		_deliver(ev)
		await _frames(2)
	await _frames(2)


func _click(button: Control) -> bool:
	if not _alive(button) or not button.is_visible_in_tree():
		_check(false, "button to click is missing or hidden")
		return false
	var rect := button.get_global_transform_with_canvas() * Rect2(Vector2.ZERO, button.size)
	var visible := root.get_visible_rect()
	var pos := rect.get_center()
	if rect.size.x <= 0 or rect.size.y <= 0 or not visible.has_point(pos):
		_check(false, "%s is outside the viewport (rect=%s viewport=%s)" % [button.name, str(rect), str(visible)])
		return false
	await _pointer(pos)
	return true


func _count_activation() -> void:
	_activations += 1


func _watch(button: BaseButton) -> void:
	_activations = 0
	if button != null:
		button.pressed.connect(_count_activation)


func _reenable_map() -> void:
	# Same state change as TestRunner._ensure_game_interactive().
	_map.process_mode = Node.PROCESS_MODE_ALWAYS
	_map.set_process_input(true)
	_map.set_process_unhandled_input(true)


func _write_json(path: String, data: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_string(JSON.stringify(data, "\t"))
	f.close()


func _install_mods() -> void:
	for spec in [["mod_first", 77], ["mod_second", 88], ["mod_broken", "hot"]]:
		var id: String = spec[0]
		_write_json("user://mods/%s/mod.json" % id, {"id": id, "name": id, "version": "1.0.0"})
		_write_json("user://mods/%s/data/production/production_line_rules.json" % id, {"tooling": {"max_efficiency": spec[1]}})
	_write_json("user://mods/load_order.json", {"mods": [
		{"id": "mod_first", "enabled": true},
		{"id": "mod_second", "enabled": true},
		{"id": "mod_broken", "enabled": true},
	]})
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()
	JsonDataLoader.load_dict("res://data/production/production_line_rules.json", false)
	ModManager.ensure_scanned()


func _setup_map() -> void:
	# Load the real map after autoloads exist. Only province lookup is replaced.
	var map_script := GDScript.new()
	map_script.source_code = "extends \"res://scripts/map/MapRenderer.gd\"\n\nvar picks := 0\n\nfunc _resolve_map_pick_pid(_world_pos: Vector2) -> int:\n\tpicks += 1\n\treturn 990001\n\nfunc _resolve_hex_pick_pid(_world_pos: Vector2) -> int:\n\tpicks += 1\n\treturn 990001\n"
	map_script.reload()
	var mr: Node = map_script.new()
	mr.name = "ModsUi2Fix1Map"
	var container := Node2D.new()
	container.name = "ProvinceContainers"
	mr.add_child(container)
	mr.set("container", container)
	var map_ui := CanvasLayer.new()
	map_ui.name = "UI"
	mr.add_child(map_ui)
	var info := Panel.new()
	info.name = "InfoPanel"
	info.visible = false
	info.mouse_filter = Control.MOUSE_FILTER_IGNORE
	map_ui.add_child(info)
	mr.set("info_panel", info)
	_map = mr
	root.add_child(mr)
	if not mr.is_in_group("map_renderer"):
		mr.add_to_group("map_renderer")
	var provinces: Dictionary = root.get_node("MapManager").get("_provinces")
	var p = load("res://scripts/data/Province.gd").new()
	p.id = MAP_PICK_ID
	p.owner_tag = "ITA"
	provinces[MAP_PICK_ID] = p


func _new_title() -> Node:
	var title: Node = (load("res://scripts/ui/LivingTitleBoot.gd") as GDScript).new()
	title.name = "LivingTitleBoot"
	root.add_child(title)
	var cb := Callable(title, "_on_window_input")
	if not root.window_input.is_connected(cb):
		root.window_input.connect(cb)
	await _frames(4)
	return title


func _start_notice(button_name: String = "Dismiss") -> Array:
	await _clear()
	var notice: Node = (load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript).new()
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await _frames(2)
	if _alive(notice):
		notice.call("_layout_panel")
	await _frames(2)
	var title := await _new_title()
	# In the live game the map's _input runs before the notice's _input.
	# Put the map last under the root so it receives reverse-order input first.
	root.move_child(_map, -1)
	_reenable_map()
	_map.set("picks", 0)
	await _frames(2)
	if button_name != "Dismiss" and _alive(notice):
		for i in 4:
			if root.gui_get_focus_owner() == notice.find_child(button_name, true, false):
				break
			await _key(KEY_TAB)
	return [notice, title]


func _set_size(sz: Vector2i) -> void:
	_size = sz
	root.size = sz
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	root.content_scale_size = sz
	await _frames(3)


func _run() -> void:
	_setup_map()
	await _frames(3)
	# No mods first: the isolated user directory starts empty.
	ModManager.reset_for_test()
	ModManager.ensure_scanned()
	for sz in [Vector2i(1280, 800), Vector2i(1024, 768)]:
		await _set_size(sz)
		await _case_no_mods()
	_install_mods()
	_check(ModManager.get_conflicts().size() > 0, "fixture mods produce a conflict")
	for sz in [Vector2i(1280, 800), Vector2i(1024, 768)]:
		await _set_size(sz)
		await _case_notice()
		await _case_conflict_close()
	await _clear()
	_drop(_map)
	await _frames(2)
	if _failures == 0:
		print("HeadlessModsUi2Fix1Test: RESULT=PASS")
		quit(0)
	else:
		print("HeadlessModsUi2Fix1Test: RESULT=FAIL failures=%d" % _failures)
		quit(1)


func _case_no_mods() -> void:
	await _clear()
	_reenable_map()
	_check(not ModManager.post_load_should_notify(), "no mods: no notice is required")
	var title := await _new_title()
	await _key(KEY_ESCAPE)
	_check(_alive(root.get_node_or_null("MainMenu")), "no mods: Esc on the title opens the Command Center")
	_check(_title_alive(title), "no mods: Esc leaves the title open")
	await _clear()
	_reenable_map()
	title = await _new_title()
	_check(_title_alive(title), "no mods: title is open before Enter")
	var was_alive := _title_alive(title)
	await _key(KEY_ENTER)
	_check(was_alive and not _title_alive(title), "no mods: Enter on the title starts the campaign")
	await _clear()


func _case_notice() -> void:
	var cases := [
		["Dismiss", KEY_ENTER, 0, "Enter on OK"],
		["Dismiss", KEY_SPACE, 0, "Space on OK"],
		["Dismiss", KEY_SPACE, 3, "held Space on OK"],
		["ReviewConflicts", KEY_ENTER, 0, "Enter on Review"],
		["ReviewConflicts", KEY_SPACE, 0, "Space on Review"],
		["ReviewConflicts", KEY_SPACE, 3, "held Space on Review"],
		["Dismiss", KEY_ESCAPE, 0, "Esc"],
	]
	for c in cases:
		var pair := await _start_notice(str(c[0]))
		var notice: Variant = pair[0]
		var title: Variant = pair[1]
		var label: String = c[3]
		if not _alive(notice):
			_check(false, label + ": notice did not open")
			continue
		var button := (notice as Node).find_child(str(c[0]), true, false) as BaseButton
		_check(button != null and root.gui_get_focus_owner() == button, label + ": requested button has focus")
		_watch(button)
		await _key(c[1], c[2])
		if int(c[1]) == KEY_ESCAPE:
			_check(_activations == 0, label + ": does not press a notice button")
		else:
			_check(_activations == 1, label + ": activates the focused button once (count=%d)" % _activations)
		_check(_modal("ModsPostLoadNotice") == null, label + ": closes the notice")
		if str(c[0]) == "ReviewConflicts":
			_check(_modal("ModConflictScreen") != null, label + ": opens the conflict screen")
		else:
			_check(_modal("ModConflictScreen") == null, label + ": does not open the conflict screen")
		_check(not _alive(root.get_node_or_null("MainMenu")), label + ": Command Center stays closed")
		_check(_title_alive(title), label + ": campaign does not start")
	await _clear()


func _open_conflict_from_notice() -> Array:
	var pair := await _start_notice()
	var notice: Variant = pair[0]
	if _alive(notice):
		await _click((notice as Node).find_child("ReviewConflicts", true, false) as Control)
	return [_modal("ModConflictScreen"), pair[1]]


func _begin_text(title: Variant) -> String:
	if not _title_alive(title):
		return "<title closed>"
	var b := (title as Node).find_child("LivingTitleBegin", true, false) as Button
	return b.text if b != null else "<missing>"


func _case_conflict_close() -> void:
	var pair := await _open_conflict_from_notice()
	var conflict: Variant = pair[0]
	var title: Variant = pair[1]
	_check(_alive(conflict), "clicking Review conflicts opens the conflict screen")
	if _alive(conflict):
		_reenable_map()
		_map.set("picks", 0)
		var before := _begin_text(title)
		var before_tag := str(title.get("_tag"))
		var before_map := int(_map.get("selected_province_id"))
		var backdrop := Vector2(float(_size.x) - 12.0, float(_size.y) - 12.0)
		await _pointer(backdrop)
		_check(_modal("ModConflictScreen") != null, "backdrop click leaves the conflict screen open")
		_check(_title_alive(title) and str(title.get("_tag")) == before_tag and _begin_text(title) == before, "backdrop click does not select the country underneath")
		_reenable_map()
		var close := (conflict as Node).find_child("Close", true, false) as BaseButton
		_watch(close)
		await _click(close)
		_check(_activations == 1, "clicking Close activates it once (count=%d)" % _activations)
		_check(_modal("ModConflictScreen") == null, "clicking Close closes the conflict screen")
		_check(_begin_text(title) == before and (_title_alive(title) and str(title.get("_tag")) == before_tag), "closing the conflict screen leaves Begin unchanged (%s -> %s)" % [before, _begin_text(title)])
		_check(int(_map.get("selected_province_id")) == before_map and int(_map.get("picks")) == 0, "conflict screen does not pass clicks to the map (picks=%d)" % int(_map.get("picks")))
		_check(_map.is_processing_input() and _map.is_processing_unhandled_input(), "map input is restored after the conflict screen closes")
		# Positive control: with the modal closed, the same map picks Italy.
		if _title_alive(title):
			await _pointer(backdrop)
			_check(str(title.get("_tag")) == "ITA", "after closing, clicking the map selects Italy")
	pair = await _open_conflict_from_notice()
	conflict = pair[0]
	title = pair[1]
	_check(_alive(conflict), "conflict screen reopens with a mouse click")
	if _alive(conflict):
		_reenable_map()
		await _key(KEY_ESCAPE)
		_check(_modal("ModConflictScreen") == null, "Esc closes the conflict screen")
		_check(not _alive(root.get_node_or_null("MainMenu")) and _title_alive(title), "Esc on the conflict screen closes only that screen")
	await _clear()
