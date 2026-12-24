extends SceneTree

## T0-2: top-left Pause/1x–4x hit-testing, UI-over-map input block, confirm
## modal z-order, Agents 2D drag, WASD text-focus only.
##
##   tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessT02UiInputZOrderTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 6
const CLOCK_NAMES: Array[String] = [
	"PauseButton",
	"Speed1Button",
	"Speed2Button",
	"Speed3Button",
	"Speed4Button",
]
const PANEL_SCENES: Dictionary = {
	"ProductionAssignmentScreen": "res://scenes/ui/ProductionAssignmentScreen.tscn",
	"TechnologyScreen": "res://scenes/ui/TechnologyScreen.tscn",
	"AgentAssignmentScreen": "res://scenes/ui/AgentAssignmentScreen.tscn",
	"DiplomacyView": "res://scenes/ui/DiplomacyView.tscn",
}

var _failures: int = 0
var _finished: bool = false
var _ui: CanvasLayer
var _bar: Control
var _cam: Node
var _cam_target: Node2D


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	_finish()


func _finish() -> void:
	if _finished:
		return
	_finished = true
	_cleanup()
	var ok := _failures == 0
	print("HeadlessT02UiInputZOrderTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT02UiInputZOrderTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT02UiInputZOrderTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT02UiInputZOrderTest: ", msg)


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	var vp := root.get_viewport() if root != null else null
	if vp != null:
		vp.size = PLAY_SIZE
	if not await _boot_hud():
		return
	await _test_clock_in_viewport_and_clicks()
	await _test_panels_block_map()
	await _test_declare_war_modal_z_order()
	await _test_real_title_bar_mouse_drag()
	await _test_wasd_text_focus_only()


func _boot_hud() -> bool:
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
	if "player_country_tag" in _bar:
		_bar.set("player_country_tag", "GER")
	_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_bar.offset_left = 0.0
	_bar.offset_top = 0.0
	_bar.offset_right = 0.0
	_bar.offset_bottom = 52.0
	_ui.add_child(_bar)
	await _flush()
	if _bar.has_method("_apply_responsive_layout"):
		_bar.call("_apply_responsive_layout")
	if _bar.has_method("_ensure_clock_in_viewport"):
		_bar.call("_ensure_clock_in_viewport")
	await _flush()
	_cam_target = Node2D.new()
	_cam_target.name = "T02CamTarget"
	root.add_child(_cam_target)
	var cam_script: GDScript = load("res://scripts/map/CameraController.gd") as GDScript
	if cam_script == null:
		_fail("CameraController.gd missing")
		return false
	_cam = cam_script.new()
	_cam.name = "T02Camera"
	_cam.set("target", _cam_target)
	_cam.set("enable_zoom", true)
	_cam.set("enable_pan", true)
	_cam.set("enable_wasd", true)
	_cam.set("enable_edge_pan", false)
	root.add_child(_cam)
	await process_frame
	_pass("HUD booted at %dx%d" % [PLAY_SIZE.x, PLAY_SIZE.y])
	return true


func _named_clock(nm: String) -> BaseButton:
	if _bar == null:
		return null
	return _bar.find_child(nm, true, false) as BaseButton


func _rect_in_viewport(r: Rect2) -> bool:
	return r.position.x >= 0.0 and r.position.y >= 0.0 \
		and r.end.x <= float(PLAY_SIZE.x) + 0.5 \
		and r.end.y <= float(PLAY_SIZE.y) + 0.5


func _clock_thief(btn: Control) -> Control:
	if btn == null:
		return null
	var center: Vector2 = btn.get_global_rect().get_center()
	return _scan_thief(root, btn, center)


func _scan_thief(n: Node, btn: Control, center: Vector2) -> Control:
	if n == null or not is_instance_valid(n):
		return null
	if n is Control:
		var c := n as Control
		if c != btn and c.is_visible_in_tree() \
				and c.mouse_filter == Control.MOUSE_FILTER_STOP \
				and c.get_global_rect().has_point(center) \
				and not _is_ancestor(c, btn) and not _is_ancestor(btn, c):
			if _canvas_layer_of(c) >= _canvas_layer_of(btn):
				return c
	for child in n.get_children():
		var hit: Control = _scan_thief(child, btn, center)
		if hit != null:
			return hit
	return null


func _is_ancestor(maybe_anc: Node, of_node: Node) -> bool:
	var walk: Node = of_node
	while walk != null:
		if walk == maybe_anc:
			return true
		walk = walk.get_parent()
	return false


func _canvas_layer_of(n: Node) -> int:
	var walk: Node = n
	while walk != null:
		if walk is CanvasLayer:
			return (walk as CanvasLayer).layer
		walk = walk.get_parent()
	return 0


func _tm() -> Node:
	return root.get_node_or_null("TimeManager")


func _test_clock_in_viewport_and_clicks() -> void:
	for nm in CLOCK_NAMES:
		var btn := _named_clock(nm)
		if btn == null or not btn.visible:
			_fail("%s missing/hidden" % nm)
			return
		var r: Rect2 = btn.get_global_rect()
		if r.size.x < 8.0 or r.size.y < 8.0:
			_fail("%s rect too small %s" % [nm, str(r)])
			return
		if not _rect_in_viewport(r):
			_fail("%s clipped off-screen %s" % [nm, str(r)])
			return
		if btn.mouse_filter != Control.MOUSE_FILTER_STOP:
			_fail("%s mouse_filter=%s want STOP" % [nm, str(btn.mouse_filter)])
			return
		if btn.disabled:
			_fail("%s disabled" % nm)
			return
		var thief: Control = _clock_thief(btn)
		if thief != null:
			_fail("%s overlay %s steals hit at %s" % [nm, thief.name, str(r.get_center())])
			return
		_pass("%s inside viewport %s" % [nm, str(r)])
	var pause := _named_clock("PauseButton")
	var tm := _tm()
	if pause == null or tm == null:
		_fail("PauseButton or TimeManager missing")
		return
	var paused_before: bool = bool(tm.call("is_paused"))
	pause.pressed.emit()
	await process_frame
	var paused_after: bool = bool(tm.call("is_paused"))
	if paused_after == paused_before:
		_fail("Pause click did not toggle pause (before=%s)" % str(paused_before))
		return
	_pass("Pause (||) click toggled pause → %s" % str(paused_after))
	pause.pressed.emit()
	await process_frame
	for i in range(1, 5):
		var sp := _named_clock("Speed%dButton" % i)
		if sp == null:
			_fail("Speed%dButton missing" % i)
			return
		sp.pressed.emit()
		await process_frame
		var bar_speed := int(_bar.get("current_speed"))
		if bar_speed != i:
			_fail("Speed %dx click set current_speed=%d" % [i, bar_speed])
			return
		if bool(tm.call("is_paused")):
			_fail("Speed %dx click left the clock paused" % i)
			return
		_pass("Speed %dx click set speed and unpaused" % i)


func _instantiate_panel(scene_name: String, scene_path: String) -> Control:
	var packed: PackedScene = load(scene_path) as PackedScene
	if packed == null:
		_fail("%s missing" % scene_path)
		return null
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("%s instantiate failed" % scene_name)
		return null
	inst.name = scene_name
	if "country_tag" in inst:
		inst.set("country_tag", "GER")
	_ui.add_child(inst)
	return inst as Control


func _test_panels_block_map() -> void:
	var vp := root.get_viewport()
	if vp == null:
		_fail("viewport missing")
		return
	var opened: Array[Control] = []
	for scene_name in PANEL_SCENES.keys():
		var panel := _instantiate_panel(str(scene_name), str(PANEL_SCENES[scene_name]))
		if panel == null:
			continue
		await _flush()
		if panel.mouse_filter != Control.MOUSE_FILTER_STOP:
			_fail("%s mouse_filter=%s want STOP" % [scene_name, str(panel.mouse_filter)])
		var r: Rect2 = panel.get_global_rect()
		if r.size.x < 32.0 or r.size.y < 32.0:
			_fail("%s too small %s" % [scene_name, str(r)])
			continue
		var center: Vector2 = r.get_center()
		if not MapViewInput.pointer_over_blocking_ui(vp, center):
			_fail("%s pointer_over_blocking_ui false at %s" % [scene_name, str(center)])
		else:
			_pass("%s blocks pointer at %s" % [scene_name, str(center)])
		var scroll: ScrollContainer = panel.find_child("ScrollContainer", true, false) as ScrollContainer
		if scroll == null:
			scroll = _first_scroll(panel)
		if scroll != null:
			if scroll.mouse_filter != Control.MOUSE_FILTER_STOP:
				_fail("%s scroll mouse_filter=%s want STOP" % [scene_name, str(scroll.mouse_filter)])
			else:
				_pass("%s ScrollContainer STOP" % scene_name)
			var sr: Rect2 = scroll.get_global_rect()
			if sr.size.x >= 8.0 and sr.size.y >= 8.0:
				if not MapViewInput.pointer_over_blocking_ui(vp, sr.get_center()):
					_fail("%s scrollbar/scroll did not block at %s" % [scene_name, str(sr.get_center())])
		var grip: Control = panel.find_child("ResizeGrip", true, false) as Control
		if grip != null and grip.is_visible_in_tree():
			if grip.mouse_filter != Control.MOUSE_FILTER_STOP:
				_fail("%s ResizeGrip mouse_filter=%s want STOP" % [scene_name, str(grip.mouse_filter)])
			elif not MapViewInput.pointer_over_blocking_ui(vp, grip.get_global_rect().get_center()):
				_fail("%s ResizeGrip did not block map" % scene_name)
			else:
				_pass("%s ResizeGrip blocks map" % scene_name)
		if _cam != null and _cam_target != null:
			await _push_wheel_at(center)
			var z_before: float = float(_cam.get("_target_zoom"))
			var pos_before: Vector2 = _cam_target.position
			await _push_wheel_at(center)
			var z_after: float = float(_cam.get("_target_zoom"))
			if not is_equal_approx(z_before, z_after):
				_fail("%s wheel leaked to camera zoom %.3f → %.3f" % [scene_name, z_before, z_after])
			elif _cam_target.position.distance_to(pos_before) > 0.5:
				_fail("%s wheel/drag leaked to camera pan" % scene_name)
			else:
				_pass("%s wheel did not move the map camera" % scene_name)
		opened.append(panel)
	for p in opened:
		if is_instance_valid(p):
			p.queue_free()
	await _flush()


func _first_scroll(n: Node) -> ScrollContainer:
	if n is ScrollContainer:
		return n as ScrollContainer
	for child in n.get_children():
		var found: ScrollContainer = _first_scroll(child)
		if found != null:
			return found
	return null


func _push_wheel_at(pos: Vector2) -> void:
	var vp := root.get_viewport()
	if vp == null:
		return
	vp.warp_mouse(pos)
	await process_frame
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_WHEEL_UP
	ev.pressed = true
	ev.position = pos
	vp.push_input(ev)
	await process_frame
	await process_frame


func _test_declare_war_modal_z_order() -> void:
	var dip := _instantiate_panel("DiplomacyView", "res://scenes/ui/DiplomacyView.tscn")
	if dip == null:
		return
	await _flush()
	var dip_layer := _canvas_layer_of(dip)
	var confirm_script: GDScript = load("res://scripts/ui/DeclareWarConfirm.gd") as GDScript
	if confirm_script == null:
		_fail("DeclareWarConfirm.gd missing")
		dip.queue_free()
		return
	if confirm_script.has_method("set_skip_confirm_for_tests"):
		confirm_script.call("set_skip_confirm_for_tests", false)
	confirm_script.call("open", "FRA", Callable())
	await _flush()
	var layer: CanvasLayer = root.get_node_or_null("DeclareWarConfirmLayer") as CanvasLayer
	if layer == null:
		_fail("Declare War confirm layer missing")
		dip.queue_free()
		return
	if layer.layer <= dip_layer:
		_fail("Declare War layer %d not above diplomacy %d" % [layer.layer, dip_layer])
	elif layer.layer <= _ui.layer:
		_fail("Declare War layer %d not above UILayer %d" % [layer.layer, _ui.layer])
	else:
		_pass("Declare War CanvasLayer %d > diplomacy/UILayer %d" % [layer.layer, dip_layer])
	if not layer.visible:
		_fail("Declare War layer not visible")
	var card: Control = layer.find_child("Card", true, false) as Control
	var scrim: Control = layer.find_child("Scrim", true, false) as Control
	if card == null or not card.is_visible_in_tree():
		_fail("Declare War card missing/hidden")
	else:
		var cr: Rect2 = card.get_global_rect()
		var vp_r := Rect2(Vector2.ZERO, Vector2(PLAY_SIZE))
		if not vp_r.grow(1.0).encloses(cr) and not vp_r.intersects(cr):
			_fail("Declare War card off-screen %s" % str(cr))
		var mid := Vector2(float(PLAY_SIZE.x) * 0.5, float(PLAY_SIZE.y) * 0.5)
		if not cr.grow(120.0).has_point(mid):
			_fail("Declare War card not centered %s" % str(cr))
		else:
			_pass("Declare War card visible and centered %s" % str(cr))
	if scrim == null or scrim.mouse_filter != Control.MOUSE_FILTER_STOP:
		_fail("Declare War scrim does not STOP background mouse")
	else:
		_pass("Declare War scrim captures background mouse")
	if EoaConfirmModal.LAYER != 125:
		_fail("EoaConfirmModal.LAYER want 125 got %d" % EoaConfirmModal.LAYER)
	if confirm_script.has_method("handle_cancel_key"):
		confirm_script.call("handle_cancel_key")
	await _flush()
	dip.queue_free()
	await _flush()


func _title_drag_point(panel: Control) -> Vector2:
	var bar := panel.get_node_or_null("TitleBar") as Control
	var r: Rect2
	if bar != null and bar.is_visible_in_tree():
		r = bar.get_global_rect()
	else:
		r = Rect2(panel.global_position, Vector2(maxf(panel.size.x, 80.0), 40.0))
	var pt := Vector2(r.position.x + minf(96.0, r.size.x * 0.35), r.position.y + r.size.y * 0.5)
	var close := panel.find_child("CloseButton", true, false) as Control
	if close != null and close.get_global_rect().has_point(pt):
		pt = Vector2(r.position.x + 36.0, r.position.y + r.size.y * 0.5)
	return pt


func _mouse_button_at(pt: Vector2, pressed: bool) -> InputEventMouseButton:
	var mb := InputEventMouseButton.new()
	mb.device = 0
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pt
	mb.global_position = pt
	mb.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	return mb


func _mouse_motion_to(pt: Vector2, rel: Vector2) -> InputEventMouseMotion:
	var mv := InputEventMouseMotion.new()
	mv.device = 0
	mv.position = pt
	mv.global_position = pt
	mv.relative = rel
	mv.button_mask = MOUSE_BUTTON_MASK_LEFT
	return mv


func _push_real_title_drag(panel: Control, delta: Vector2) -> void:
	var vp := root.get_viewport()
	if vp == null:
		return
	var start_pt := _title_drag_point(panel)
	vp.warp_mouse(start_pt)
	root.push_input(_mouse_motion_to(start_pt, Vector2.ZERO))
	await process_frame
	root.push_input(_mouse_button_at(start_pt, true))
	await process_frame
	var steps := 6
	var i := 1
	while i <= steps:
		var t := float(i) / float(steps)
		var pt := start_pt + delta * t
		vp.warp_mouse(pt)
		root.push_input(_mouse_motion_to(pt, delta / float(steps)))
		await process_frame
		i += 1
	var end_pt := start_pt + delta
	root.push_input(_mouse_button_at(end_pt, false))
	await process_frame
	await process_frame


func _test_real_title_bar_mouse_drag() -> void:
	var scenes: Array[Dictionary] = [
		{"name": "AgentAssignmentScreen", "path": "res://scenes/ui/AgentAssignmentScreen.tscn"},
		{"name": "ProductionAssignmentScreen", "path": "res://scenes/ui/ProductionAssignmentScreen.tscn"},
		{"name": "TechnologyScreen", "path": "res://scenes/ui/TechnologyScreen.tscn"},
	]
	for spec in scenes:
		var nm := str(spec["name"])
		var panel := _instantiate_panel(nm, str(spec["path"]))
		if panel == null:
			continue
		await _flush()
		if panel.has_method("set"):
			panel.set("user_placed", true)
		if not is_zero_approx(panel.anchor_left) or not is_zero_approx(panel.anchor_top) \
				or not is_zero_approx(panel.anchor_right) or not is_zero_approx(panel.anchor_bottom):
			_fail("%s still uses non-top-left anchors (drag Y will fight layout)" % nm)
		var cam_before := Vector2.ZERO
		if _cam_target != null:
			cam_before = _cam_target.position
		var start: Vector2 = panel.global_position
		await _push_real_title_drag(panel, Vector2(-150.0, 120.0))
		var got: Vector2 = panel.global_position
		var dx: float = got.x - start.x
		var dy: float = got.y - start.y
		if absf(dx) < 60.0:
			_fail("%s real mouse-drag X blocked (dx=%.1f start=%s got=%s)" % [nm, dx, str(start), str(got)])
		elif absf(dy) < 60.0:
			_fail("%s real mouse-drag Y blocked (dy=%.1f start=%s got=%s)" % [nm, dy, str(start), str(got)])
		else:
			_pass("%s real mouse-drag X&Y (dx=%.1f dy=%.1f)" % [nm, dx, dy])
		var cam_after := cam_before
		if _cam_target != null:
			cam_after = _cam_target.position
		if cam_after.distance_to(cam_before) > 0.5:
			_fail("%s title-bar drag leaked to camera (delta=%s)" % [nm, str(cam_after - cam_before)])
		else:
			_pass("%s title-bar drag camera drift 0.0" % nm)
		panel.queue_free()
		await _flush()


func _test_wasd_text_focus_only() -> void:
	var vp := root.get_viewport()
	if vp == null:
		_fail("viewport missing for WASD")
		return
	var line := LineEdit.new()
	line.name = "T02SearchLine"
	line.custom_minimum_size = Vector2(160, 28)
	_ui.add_child(line)
	line.grab_focus()
	await process_frame
	if not MapViewInput.gui_text_field_has_focus(vp):
		_fail("LineEdit grab_focus did not count as text focus")
	elif not MapViewInput.wasd_blocked_by_text_focus(vp):
		_fail("WASD not blocked while LineEdit focused")
	else:
		_pass("WASD blocked only while LineEdit has focus")
	MapViewInput.release_gui_focus(vp)
	await process_frame
	if MapViewInput.gui_text_field_has_focus(vp):
		_fail("release_gui_focus left LineEdit focused")
	elif MapViewInput.wasd_blocked_by_text_focus(vp):
		_fail("WASD stuck after search unfocused")
	else:
		_pass("WASD works after search unfocused (no stick)")
	var btn := Button.new()
	btn.name = "T02DummyButton"
	btn.text = "X"
	_ui.add_child(btn)
	btn.grab_focus()
	await process_frame
	if MapViewInput.wasd_blocked_by_text_focus(vp):
		_fail("WASD blocked by non-text Button focus")
	else:
		_pass("WASD not blocked by Button/panel focus")
	var te := TextEdit.new()
	te.name = "T02Notes"
	te.custom_minimum_size = Vector2(120, 40)
	_ui.add_child(te)
	te.grab_focus()
	await process_frame
	if not MapViewInput.wasd_blocked_by_text_focus(vp):
		_fail("WASD not blocked while TextEdit focused")
	else:
		_pass("WASD blocked while TextEdit focused")
	MapViewInput.release_gui_focus(vp)
	MapViewInput.note_nav_focus_lost()
	await process_frame
	if MapViewInput.wasd_blocked_by_text_focus(vp):
		_fail("WASD stuck after TextEdit close/unfocus")
	else:
		_pass("WASD clean after TextEdit unfocus")
	line.queue_free()
	btn.queue_free()
	te.queue_free()


func _cleanup() -> void:
	if _bar != null and is_instance_valid(_bar):
		_bar.queue_free()
	if _cam != null and is_instance_valid(_cam):
		_cam.queue_free()
	if _cam_target != null and is_instance_valid(_cam_target):
		_cam_target.queue_free()
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
	var leftover := root.get_node_or_null("DeclareWarConfirmLayer")
	if leftover != null:
		leftover.queue_free()
