extends SceneTree

## Native MainMenu.gd Pause (`ESC`) polish + camera/edge_pan_enabled checkbox.
## Exercises the real Pause overlay at 1280×800. Does not load WorldMap.
## Does not edit scripts/map/ — live camera reads MapViewInput.is_edge_pan_enabled().
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessPauseMenuEdgePanTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 4
const SETTINGS_MIN_H := 100.0
const COLLAPSE_H := 40.0
const FOOTER_PAD := 6.0
const GER_GUIDE := "res://data/tutorial/first_session_1936.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const CFG_PATH := "user://camera_settings.cfg"

var _failures: int = 0


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessPauseMenuEdgePanTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessPauseMenuEdgePanTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessPauseMenuEdgePanTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessPauseMenuEdgePanTest: ", msg)


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	_test_guardrails()
	MapViewInput.reset_camera_settings_for_test()
	MapViewInput.set_edge_pan_enabled(true, true)
	await _test_pause_layout()
	await _test_edge_pan_persist()


func _test_guardrails() -> void:
	var guide := FileAccess.get_file_as_bytes(GER_GUIDE)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(guide)
	var digest := ctx.finish().hex_encode()
	if digest != GER_MD5:
		_fail("GER tutorial json md5 %s want %s" % [digest, GER_MD5])
	else:
		_pass("GER tutorial json md5 pin")


func _spawn_pause() -> Node:
	var packed := load("res://scenes/ui/MainMenu.tscn") as PackedScene
	if packed == null:
		_fail("MainMenu.tscn missing")
		return null
	var menu := packed.instantiate()
	menu.name = "MainMenu"
	root.add_child(menu)
	return menu


func _free_menu(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	if menu.has_method("_release_clock_lock"):
		menu.call("_release_clock_lock")
	var parent := menu.get_parent()
	if parent != null:
		parent.remove_child(menu)
	menu.free()


func _ctrl(menu: Node, node_name: String) -> Control:
	if menu == null:
		return null
	return menu.find_child(node_name, true, false) as Control


func _button_named_or_text(menu: Node, node_name: String, text_prefix: String) -> Button:
	if node_name != "":
		var named := menu.find_child(node_name, true, false) as Button
		if named != null:
			return named
	for n in menu.find_children("*", "Button", true, false):
		if not (n is Button):
			continue
		var b := n as Button
		if b.text.strip_edges().begins_with(text_prefix):
			return b
	return null


func _settings_pane(menu: Node) -> Control:
	var scroll := _ctrl(menu, "SettingsScroll")
	if scroll != null:
		return scroll
	scroll = _ctrl(menu, "SettingsPinScroll")
	if scroll != null:
		return scroll
	return _ctrl(menu, "SettingsPin")


func _readable(ctrl: Control, label: String, panel: Control) -> bool:
	if ctrl == null or not is_instance_valid(ctrl):
		_fail("%s missing" % label)
		return false
	if not ctrl.is_visible_in_tree():
		_fail("%s not visible" % label)
		return false
	var rect := ctrl.get_global_rect()
	if rect.size.x < 8.0 or rect.size.y < 8.0:
		_fail("%s crushed rect %s" % [label, str(rect)])
		return false
	var view := Rect2(Vector2.ZERO, Vector2(PLAY_SIZE))
	if not view.intersects(rect):
		_fail("%s outside 1280×800 %s" % [label, str(rect)])
		return false
	if panel != null and not panel.get_global_rect().grow(1.0).encloses(rect):
		_fail("%s outside MenuPanel %s panel=%s" % [label, str(rect), str(panel.get_global_rect())])
		return false
	return true


func _test_pause_layout() -> void:
	var menu := _spawn_pause()
	if menu == null:
		return
	await _flush()
	var title := menu.find_child("CommandCenterTitle", true, false) as Label
	if title == null or title.text.strip_edges() != "Paused":
		_fail("Pause (`ESC`) title is '%s'" % (title.text if title != null else "missing"))
		_free_menu(menu)
		return
	var panel := menu.find_child("MenuPanel", true, false) as Control
	if panel == null or not panel.visible:
		_fail("Pause MenuPanel missing")
		_free_menu(menu)
		return
	_pass("Pause (`ESC`) opens cleanly (title Paused)")

	var settings := _settings_pane(menu)
	if settings == null:
		_fail("SETTINGS pane missing")
		_free_menu(menu)
		return
	var sh := settings.get_global_rect().size.y
	if sh <= COLLAPSE_H + 0.5:
		_fail("SETTINGS pane collapsed to %.1fpx (must stay well above %dpx)" % [sh, int(COLLAPSE_H)])
	elif sh < SETTINGS_MIN_H:
		_fail("SETTINGS pane height %.1fpx is not a readable column (want >= %.0f)" % [sh, SETTINGS_MIN_H])
	else:
		_pass("SETTINGS pane height %.1fpx" % sh)

	var mute := menu.find_child("MuteAudio", true, false) as Control
	var master := menu.find_child("MasterVolume", true, false) as Control
	var edge := menu.find_child("EdgePanEnabled", true, false) as CheckBox
	var ok_controls := true
	ok_controls = _readable(mute, "Mute", panel) and ok_controls
	ok_controls = _readable(master, "Master volume", panel) and ok_controls
	if edge == null:
		_fail("Edge-of-Screen Camera Pan checkbox missing")
		ok_controls = false
	elif edge.text.find("Edge-of-Screen Camera Pan") < 0:
		_fail("edge-pan checkbox text is '%s'" % edge.text)
		ok_controls = false
	else:
		ok_controls = _readable(edge, "Edge-of-Screen Camera Pan", panel) and ok_controls
		if ok_controls and not settings.get_global_rect().grow(2.0).intersects(edge.get_global_rect()):
			_fail("Edge-of-Screen Camera Pan is not in the SETTINGS pane %s vs %s" % [str(edge.get_global_rect()), str(settings.get_global_rect())])
			ok_controls = false
	if ok_controls:
		_pass("Mute / Volume / Edge-of-Screen Camera Pan have readable rects")

	var saves := _ctrl(menu, "SavesPane")
	if saves == null:
		saves = _ctrl(menu, "SavesScroll")
	if saves == null or saves.get_global_rect().size.y < 40.0:
		_fail("SAVES pane empty or crushed %s" % str(saves.get_global_rect() if saves != null else "missing"))
	else:
		_pass("SAVES pane visible %s" % str(saves.get_global_rect().size))

	var save_btn := _button_named_or_text(menu, "", "Save Game")
	var help_btn := _button_named_or_text(menu, "", "Help")
	var tut_btn := menu.find_child("BtnTutorial", true, false) as Button
	if tut_btn == null:
		tut_btn = _button_named_or_text(menu, "BtnTutorial", "?")
	var resume := menu.find_child("BtnResume", true, false) as Button
	var ret := menu.find_child("BtnReturnToTitle", true, false) as Button
	if ret == null:
		for n in menu.find_children("*", "Button", true, false):
			if n is Button and str((n as Button).get_meta("eoa_cc_action", "")) == "return_to_main":
				ret = n as Button
				break
	var quit_btn := menu.find_child("BtnQuit", true, false) as Button
	if quit_btn == null:
		quit_btn = _button_named_or_text(menu, "BtnQuit", "Quit")
		if quit_btn == null:
			quit_btn = _button_named_or_text(menu, "", "Exit to Desktop")
	var primaries_ok := true
	primaries_ok = _readable(save_btn, "Save Game", panel) and primaries_ok
	primaries_ok = _readable(help_btn, "Help / About", panel) and primaries_ok
	primaries_ok = _readable(tut_btn, "? Tutorial", panel) and primaries_ok
	primaries_ok = _readable(resume, "Resume", panel) and primaries_ok
	primaries_ok = _readable(ret, "Return to Title", panel) and primaries_ok
	primaries_ok = _readable(quit_btn, "Quit", panel) and primaries_ok
	if primaries_ok:
		_pass("Save Game / Help / Tutorial / Resume / Return to Title / Quit uncrushed")

	var game_scroll := menu.find_child("GameActionsScroll", true, false) as ScrollContainer
	var settings_scroll := _settings_pane(menu) as ScrollContainer
	var saves_scroll := menu.find_child("SavesScroll", true, false) as ScrollContainer
	_assert_grabber(settings_scroll, "SETTINGS")
	_assert_grabber(saves_scroll, "SAVES")
	if game_scroll != null:
		_assert_grabber(game_scroll, "GAME")

	var footer := menu.find_child("PauseFooter", true, false) as Control
	if footer == null:
		footer = menu.find_child("SessionPin", true, false) as Control
	_assert_footer_inside(panel, footer, ret, quit_btn, resume)
	_free_menu(menu)


func _assert_grabber(scroll: ScrollContainer, label: String) -> void:
	if scroll == null:
		_fail("%s ScrollContainer missing" % label)
		return
	var bar := scroll.get_v_scroll_bar()
	if bar == null:
		_fail("%s vertical scrollbar missing" % label)
		return
	if bar.custom_minimum_size.x + 0.01 < 18.0:
		_fail("%s grabber min width %.1f (Wave 1 is 18px)" % [label, bar.custom_minimum_size.x])
		return
	_pass("%s scrollbar grabber min width %.1fpx" % [label, bar.custom_minimum_size.x])


func _assert_footer_inside(panel: Control, footer: Control, ret: Control, quit_btn: Control, resume: Control) -> void:
	if panel == null:
		_fail("footer: MenuPanel missing")
		return
	var pr := panel.get_global_rect()
	var nodes: Array[Control] = []
	if footer != null:
		nodes.append(footer)
	if ret != null:
		nodes.append(ret)
	if quit_btn != null:
		nodes.append(quit_btn)
	if resume != null:
		nodes.append(resume)
	if nodes.is_empty():
		_fail("footer controls missing")
		return
	var ok := true
	for ctrl in nodes:
		var cr := ctrl.get_global_rect()
		if not pr.encloses(cr):
			_fail("footer %s overhangs panel %s vs %s" % [ctrl.name, str(cr), str(pr)])
			ok = false
			continue
		var inset_l := cr.position.x - pr.position.x
		var inset_r := pr.end.x - cr.end.x
		var inset_t := cr.position.y - pr.position.y
		var inset_b := pr.end.y - cr.end.y
		var inset := minf(minf(inset_l, inset_r), minf(inset_t, inset_b))
		if inset + 0.05 < FOOTER_PAD:
			_fail("footer %s inset %.1fpx sits on the neon (panel %s ctrl %s)" % [ctrl.name, inset, str(pr), str(cr)])
			ok = false
	if ok:
		_pass("footer sits inside MenuPanel with >= %.0fpx inner padding" % FOOTER_PAD)


func _cfg_edge_pan() -> Variant:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return null
	if not cfg.has_section_key("camera", "edge_pan_enabled"):
		return null
	return cfg.get_value("camera", "edge_pan_enabled")


func _test_edge_pan_persist() -> void:
	MapViewInput.reset_camera_settings_for_test()
	MapViewInput.set_edge_pan_enabled(true, true)
	var menu := _spawn_pause()
	if menu == null:
		return
	await _flush()
	var edge := menu.find_child("EdgePanEnabled", true, false) as CheckBox
	if edge == null:
		_fail("persist: checkbox missing")
		_free_menu(menu)
		return
	if not edge.button_pressed or not MapViewInput.is_edge_pan_enabled():
		_fail("persist: default checkbox/live state is off")
		_free_menu(menu)
		return
	edge.button_pressed = false
	if MapViewInput.is_edge_pan_enabled():
		_fail("persist: unchecking did not update MapViewInput.is_edge_pan_enabled")
		_free_menu(menu)
		return
	if MapViewInput.edge_pan_direction_screen(root) != Vector2.ZERO:
		_fail("persist: live edge-pan direction is not ZERO when toggle is off")
		_free_menu(menu)
		return
	var stored: Variant = _cfg_edge_pan()
	if stored == null or bool(stored):
		_fail("persist: camera/edge_pan_enabled did not write false to config")
		_free_menu(menu)
		return
	_pass("toggle updates camera/edge_pan_enabled and live MapViewInput")
	_free_menu(menu)
	await process_frame

	MapViewInput.reset_camera_settings_for_test()
	if MapViewInput.is_edge_pan_enabled():
		_fail("persist: reload still reports edge pan ON")
		return
	var menu2 := _spawn_pause()
	if menu2 == null:
		return
	await _flush()
	var edge2 := menu2.find_child("EdgePanEnabled", true, false) as CheckBox
	if edge2 == null or edge2.button_pressed:
		_fail("persist: reopened Pause checkbox did not reflect saved OFF")
		_free_menu(menu2)
		return
	edge2.button_pressed = true
	if not MapViewInput.is_edge_pan_enabled():
		_fail("persist: checking did not restore live edge pan")
		_free_menu(menu2)
		return
	MapViewInput.reset_camera_settings_for_test()
	if not MapViewInput.is_edge_pan_enabled():
		_fail("persist: ON did not survive reload")
		_free_menu(menu2)
		return
	_pass("camera/edge_pan_enabled persists across reload and reopened Pause")
	_free_menu(menu2)
	MapViewInput.set_edge_pan_enabled(true, true)
