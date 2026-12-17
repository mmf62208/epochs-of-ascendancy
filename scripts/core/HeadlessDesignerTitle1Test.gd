extends SceneTree

## DESIGNER-TITLE-1: nation-aware Unit Designer title + Add-line hint.
## Living world_accurate load. The -s entry must not name autoload-dependent
## class_name scripts at parse time.
## Do not press Change design (HANG-1 path on base).
##
##   tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessDesignerTitle1Test.gd

const WATCHDOG_MS := 10000
const IDLE_HINT := "Idle: nothing is being built here. Use Change design to start a line."
const TITLE_TAGS: Array[String] = ["USA", "ITA", "GER"]
const HINT_TAGS: Array[String] = ["GER", "ITA"]

var _failures: int = 0
var _snake_re: RegEx = null
var _tag_re: RegEx = null


func _init() -> void:
	OS.set_environment("EOA_UNIT_ORDER_QA", "1")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDesignerTitle1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDesignerTitle1Test: ", msg)


func _run() -> void:
	await process_frame
	_snake_re = RegEx.new()
	_snake_re.compile("[a-z]_[a-z]")
	_tag_re = RegEx.new()
	_tag_re.compile("\\b[A-Z]{3}\\b")
	if not await _boot():
		_finish()
		return
	var clock := root.get_node_or_null("/root/TimeManager")
	if clock != null:
		clock.set("paused", true)
	DisplayServer.window_set_size(Vector2i(1280, 800))
	root.size = Vector2i(1280, 800)
	await _test_hints_and_world()
	await _test_titles()
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessDesignerTitle1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDesignerTitle1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _boot() -> bool:
	var mm := root.get_node_or_null("/root/MapManager")
	if mm == null:
		_fail("MapManager missing")
		return false
	var loader_scr: GDScript = load("res://scripts/core/ScenarioLoader.gd") as GDScript
	if loader_scr == null:
		_fail("ScenarioLoader script missing")
		return false
	var loader: Node = loader_scr.new()
	loader.name = "ScenarioLoader"
	root.add_child(loader)
	var ok: bool = bool(await loader.load_scenario("world_accurate"))
	if not ok:
		_fail("load_scenario(world_accurate) failed")
		return false
	if loader.has_method("get_map_data") and mm.has_method("initialize_from_map_data"):
		var map_data: Variant = loader.call("get_map_data")
		if map_data == null:
			_fail("get_map_data returned null")
			return false
		mm.call("initialize_from_map_data", map_data)
	_pass("world_accurate booted")
	return true


func _nation_name(tag: String) -> String:
	var mm := root.get_node_or_null("/root/MapManager")
	if mm != null and mm.has_method("country_display_name"):
		var n := str(mm.call("country_display_name", tag)).strip_edges()
		if not n.is_empty():
			return n
	return tag


func _want_unit_title(tag: String) -> String:
	return "Unit Designer — %s" % _nation_name(tag)


func _want_space_title(tag: String) -> String:
	return "Space Designer — %s" % _nation_name(tag)


func _test_titles() -> void:
	for tag in TITLE_TAGS:
		var lm := root.get_node_or_null("/root/LeaderManager")
		if lm != null and lm.has_method("boot_living_player"):
			lm.call("boot_living_player", tag)
		elif lm != null and lm.has_method("set_player_country_tag"):
			lm.call("set_player_country_tag", tag)
		await _test_direct_designer(tag)
		await _test_direct_space(tag)
		var leader_other := "USA"
		if tag == "USA":
			leader_other = "GER"
		await _test_screen_tag_wins(tag, leader_other)


func _test_direct_designer(tag: String) -> void:
	var scr: GDScript = load("res://scripts/ui/DomainDesignPopup.gd") as GDScript
	if scr == null:
		_fail("DomainDesignPopup.gd missing")
		return
	var flag := "/tmp/designer_title1_wd_%d_%s" % [OS.get_process_id(), tag]
	if FileAccess.file_exists(flag):
		DirAccess.remove_absolute(flag)
	var watchdog := Thread.new()
	var started: int = watchdog.start(_watchdog_main.bind(flag))
	if started != OK:
		_fail("%s designer watchdog failed (%d)" % [tag, started])
		return
	var pop: Window = scr.new() as Window
	root.add_child(pop)
	if pop.has_method("set_player_tag"):
		pop.call("set_player_tag", tag)
	if pop.has_method("popup_centered"):
		pop.call("popup_centered")
	_write_flag(flag)
	watchdog.wait_to_finish()
	var painted := str(pop.title)
	print("DESIGNER_TITLE1 unit tag=%s title=%s" % [tag, painted])
	var want := _want_unit_title(tag)
	if painted != want:
		_fail("%s unit title is '%s' want '%s'" % [tag, painted, want])
	elif tag != "USA" and painted.find("USA") >= 0:
		_fail("%s unit title still contains USA: %s" % [tag, painted])
	else:
		_pass("%s unit title %s" % [tag, painted])
	pop.queue_free()
	await process_frame


func _test_direct_space(tag: String) -> void:
	var scr: GDScript = load("res://scripts/ui/SpaceDesignPopup.gd") as GDScript
	if scr == null:
		_fail("SpaceDesignPopup.gd missing")
		return
	var pop: Control = scr.new() as Control
	root.add_child(pop)
	if pop.has_method("set_player_tag"):
		pop.call("set_player_tag", tag)
	var lbl: Label = pop.get("_title_label") as Label
	var painted := lbl.text if lbl != null else ""
	print("DESIGNER_TITLE1 space tag=%s title=%s" % [tag, painted])
	var want := _want_space_title(tag)
	if painted != want:
		_fail("%s space title is '%s' want '%s'" % [tag, painted, want])
	elif tag != "USA" and painted.find("USA") >= 0:
		_fail("%s space title still contains USA: %s" % [tag, painted])
	else:
		_pass("%s space title %s" % [tag, painted])
	pop.queue_free()
	await process_frame


func _test_screen_tag_wins(screen_tag: String, leader_tag: String) -> void:
	var lm := root.get_node_or_null("/root/LeaderManager")
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", leader_tag)
	var packed: PackedScene = load("res://scenes/ui/ProductionAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("ProductionAssignmentScreen.tscn missing")
		return
	var screen: Control = packed.instantiate() as Control
	if screen == null:
		_fail("ProductionAssignmentScreen instantiate failed")
		return
	screen.set("country_tag", screen_tag)
	screen.name = "ProductionAssignmentScreen_title_%s" % screen_tag
	root.add_child(screen)
	await process_frame
	var btn: Button = screen.find_child("DomainDesignBtn", true, false) as Button
	if btn == null:
		_fail("%s DomainDesignBtn missing" % screen_tag)
		screen.queue_free()
		return
	btn.emit_signal("pressed")
	await process_frame
	var pop := _find_unit_designer()
	if pop == null:
		_fail("%s designer popup missing after Design (All Domains)" % screen_tag)
		screen.queue_free()
		return
	var painted := str(pop.title)
	var live_leader := ""
	if lm != null and lm.has_method("get_player_country_tag"):
		live_leader = str(lm.call("get_player_country_tag"))
	print(
		"DESIGNER_TITLE1 screen_tag=%s leader_tag=%s live_leader=%s title=%s"
		% [screen_tag, leader_tag, live_leader, painted]
	)
	var want := _want_unit_title(screen_tag)
	if painted != want:
		_fail(
			"%s screen tag lost to LeaderManager (%s): title '%s' want '%s'"
			% [screen_tag, live_leader, painted, want]
		)
	elif screen_tag != "USA" and painted.find("USA") >= 0:
		_fail("%s screen-path title still contains USA: %s" % [screen_tag, painted])
	else:
		_pass("%s screen country_tag beats LeaderManager (%s)" % [screen_tag, live_leader])
	var space_btn: Button = screen.find_child("SpaceDesignBtn", true, false) as Button
	if space_btn != null:
		space_btn.emit_signal("pressed")
		await process_frame
		var space_pop := _find_space_designer()
		if space_pop == null:
			_fail("%s space popup missing after Design Space" % screen_tag)
		else:
			var sl: Label = space_pop.get("_title_label") as Label
			var space_painted := sl.text if sl != null else ""
			print("DESIGNER_TITLE1 space_screen tag=%s title=%s" % [screen_tag, space_painted])
			var space_want := _want_space_title(screen_tag)
			if space_painted != space_want:
				_fail(
					"%s space screen title '%s' want '%s'"
					% [screen_tag, space_painted, space_want]
				)
			else:
				_pass("%s space screen country_tag title %s" % [screen_tag, space_painted])
			space_pop.queue_free()
	pop.queue_free()
	screen.queue_free()
	await process_frame


func _find_unit_designer() -> Window:
	for c in root.get_children():
		if c is Window:
			var w := c as Window
			if str(w.title).begins_with("Unit Designer"):
				return w
	return null


func _find_space_designer() -> Node:
	for c in root.get_children():
		var scr: Script = c.get_script()
		if scr != null and str(scr.resource_path).ends_with("SpaceDesignPopup.gd"):
			return c
	return null


func _test_hints_and_world() -> void:
	for tag in HINT_TAGS:
		await _test_hint_tag(tag)


func _test_hint_tag(tag: String) -> void:
	var want_idle := 14
	var want_total := 15
	if tag == "ITA":
		want_idle = 13
		want_total = 14
	var before := _factory_snap(tag)
	var idle_before := _count_idle(before)
	var total_before := before.size()
	print(
		"DESIGNER_TITLE1 idle_before tag=%s idle=%d total=%d"
		% [tag, idle_before, total_before]
	)
	if total_before != want_total or idle_before != want_idle:
		_fail(
			"%s idle counts before screen are %d of %d, want %d of %d"
			% [tag, idle_before, total_before, want_idle, want_total]
		)
	else:
		_pass("%s idle %d of %d before screen" % [tag, idle_before, total_before])
	var packed: PackedScene = load("res://scenes/ui/ProductionAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("ProductionAssignmentScreen.tscn missing")
		return
	var screen: Control = packed.instantiate() as Control
	if screen == null:
		_fail("ProductionAssignmentScreen instantiate failed")
		return
	screen.set("country_tag", tag)
	screen.name = "ProductionAssignmentScreen_hint_%s" % tag
	var t0 := Time.get_ticks_msec()
	root.add_child(screen)
	var list: Node = null
	var waits := 0
	while Time.get_ticks_msec() - t0 < WATCHDOG_MS:
		await process_frame
		waits += 1
		list = screen.find_child("FactoryListContent", true, false)
		if list != null and list.get_child_count() > 0:
			break
	if Time.get_ticks_msec() - t0 >= WATCHDOG_MS:
		_fail("%s production rows did not appear within %d ms" % [tag, WATCHDOG_MS])
		screen.queue_free()
		return
	if list == null or list.get_child_count() <= 0:
		_fail("%s factory list empty after deferred refresh waits=%d" % [tag, waits])
		screen.queue_free()
		return
	var idle_hints := 0
	var free_hints := 0
	var dirty := 0
	for row in list.get_children():
		var hint: Label = row.find_child("AddLineHint", true, false) as Label
		if hint == null:
			continue
		var text := str(hint.text)
		print("DESIGNER_TITLE1 hint tag=%s text=%s" % [tag, text])
		if _hint_is_dirty(text):
			dirty += 1
			_fail("%s hint has snake_case or a bare tag: %s" % [tag, text])
		if text == IDLE_HINT:
			idle_hints += 1
		elif text.find("free line") >= 0:
			free_hints += 1
	if idle_hints <= 0:
		_fail("%s no idle Add-line hint on factory rows" % tag)
	else:
		_pass("%s idle hint on %d rows: %s" % [tag, idle_hints, IDLE_HINT])
	if free_hints > 0:
		_pass("%s free-line cue on %d rows" % [tag, free_hints])
	else:
		print("DESIGNER_TITLE1 no free-line row on %s load (ok if none)" % tag)
	if dirty == 0:
		_pass("%s hint strings have no snake_case and no bare tag" % tag)
	var after := _factory_snap(tag)
	var idle_after := _count_idle(after)
	print(
		"DESIGNER_TITLE1 idle_after tag=%s idle=%d total=%d"
		% [tag, idle_after, after.size()]
	)
	if after != before:
		_fail("%s factory summaries changed after showing the hint" % tag)
	elif idle_after != idle_before or after.size() != total_before:
		_fail(
			"%s idle moved after hint: %d/%d -> %d/%d"
			% [tag, idle_before, total_before, idle_after, after.size()]
		)
	else:
		_pass("%s factory summaries identical after hint; idle still %d of %d" % [tag, idle_after, after.size()])
	screen.queue_free()
	await process_frame


func _hint_is_dirty(text: String) -> bool:
	if _snake_re != null and _snake_re.search(text) != null:
		return true
	if _tag_re != null and _tag_re.search(text) != null:
		return true
	return false


func _factory_snap(tag: String) -> Dictionary:
	var out := {}
	var pm := root.get_node_or_null("/root/ProductionManager")
	if pm == null or not pm.has_method("get_country_production_overview"):
		return out
	var overview: Dictionary = pm.call("get_country_production_overview", tag) as Dictionary
	var factories: Array = overview.get("factories", [])
	for item in factories:
		var d: Dictionary = item as Dictionary
		var fid := str(d.get("factory_id", ""))
		if fid.is_empty():
			continue
		out[fid] = {
			"assigned_lines": int(d.get("assigned_lines", 0)),
			"current_design": str(d.get("current_design", "")),
			"status": str(d.get("status", "")),
		}
	return out


func _count_idle(snap: Dictionary) -> int:
	var n := 0
	for fid in snap.keys():
		var d: Dictionary = snap[fid] as Dictionary
		var status := str(d.get("status", ""))
		var design := str(d.get("current_design", "")).strip_edges()
		if status == "idle" or design.is_empty():
			n += 1
	return n


func _watchdog_main(flag_path: String) -> void:
	var left := WATCHDOG_MS
	while left > 0:
		if FileAccess.file_exists(flag_path):
			return
		OS.delay_msec(200)
		left -= 200
	if FileAccess.file_exists(flag_path):
		return
	print("HeadlessDesignerTitle1Test: RESULT=FAIL")
	print("HeadlessDesignerTitle1Test: WATCHDOG open exceeded 10s")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	OS.kill(OS.get_process_id())


func _write_flag(flag_path: String) -> void:
	var handle := FileAccess.open(flag_path, FileAccess.WRITE)
	if handle != null:
		handle.store_line("clear")
		handle.close()
