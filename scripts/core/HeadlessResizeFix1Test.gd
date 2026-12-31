extends SceneTree

## RESIZE-FIX-1: root viewport follows the native window, also with the briefing open.
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessResizeFix1Test.gd

var _failures := 0
var _brief: CanvasLayer
var _out := ""
var _tag := ""

func _init() -> void:
	call_deferred("_run")

func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessResizeFix1Test: ", msg)

func _frames() -> void:
	for i in range(6):
		await process_frame
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw

func _open_briefing() -> void:
	var domain: GDScript = load("res://scripts/core/HistoryBriefingDomain.gd") as GDScript
	var ps: GDScript = load("res://scripts/ui/tutorial/HistoryBriefingPanel.gd") as GDScript
	_brief = ps.new() as CanvasLayer
	root.add_child(_brief)
	var doc: Variant = domain.call("load_doc", "ITA")
	if doc is Dictionary:
		_brief.call("open_document", doc)
	else:
		_fail("ITA briefing missing")
	await _frames()

func _check(label: String, expected: Vector2i) -> void:
	var vis := root.get_visible_rect().size
	var host := _brief.get_node_or_null("BriefingHost") as Control if _brief != null else null
	print("RESIZE %s expected=%s root=%s visible=%s" % [label, str(expected), str(root.size), str(vis)])
	if root.size != expected:
		_fail("%s: root size %s != window %s" % [label, str(root.size), str(expected)])
		return
	var scale: GDScript = load("res://scripts/ui/UiScaleSettings.gd") as GDScript
	var factor := float(scale.call("resolve_factor", Vector2(expected), -1.0))
	if vis.distance_to(Vector2(expected) / factor) > 4.0:
		_fail("%s: visible rect %s does not follow %s" % [label, str(vis), str(expected)])
	if host == null or host.get_global_rect().size.distance_to(vis) > 4.0:
		_fail(label + ": briefing host does not fill the visible rect")

func _run() -> void:
	var scale: GDScript = load("res://scripts/ui/UiScaleSettings.gd") as GDScript
	scale.call("reset_for_test")
	var headless := DisplayServer.get_name() == "headless"
	root.size = Vector2i(700, 440)
	await _frames()
	await _open_briefing()

	var hud: Node = (load("res://scripts/ui/PlaytestHudHost.gd") as GDScript).new() as Node
	root.add_child(hud)
	await _frames()

	for sz in [Vector2i(1024, 746), Vector2i(1600, 900), Vector2i(800, 600)]:
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(700, 440)
		await _frames()
		var away: CanvasLayer = (load("res://scripts/ui/AwayOverlay.gd") as GDScript).new() as CanvasLayer
		root.add_child(away)
		await _frames()
		if headless:
			# Headless has no native window. A simulated display size goes through
			# the same sync function; the automatic hook must stay out of headless tests.
			if scale.get_script_method_list().any(func(m: Dictionary) -> bool: return m.get("name", "") == "sync_window_to_display"):
				scale.call("sync_window_to_display", root, sz)
				var again := bool(scale.call("sync_window_to_display", root, sz))
				if again:
					_fail("sync changed a window whose size already matched")
			else:
				_fail("no root viewport sync for display size %s" % str(sz))
		else:
			# X11: changes the native window without updating the root viewport.
			# Only PlaytestHudHost may repair it here.
			DisplayServer.window_set_size(sz)
		await _frames()
		_check("away_%dx%d" % [sz.x, sz.y], sz)
		away.queue_free()
		await _frames()

	if headless:
		var before := root.size
		await _frames()
		if root.size != before:
			_fail("headless root size changed without a test action")
		else:
			print("  [PASS] HeadlessResizeFix1Test: headless viewport unchanged by automatic checks")
	else:
		root.size = Vector2i(800, 600)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		await _frames()
		await create_timer(0.5).timeout
		await _frames()
		_check("maximized", DisplayServer.window_get_size())

	print("HeadlessResizeFix1Test: ", "PASS" if _failures == 0 else "FAIL", " (failures=", _failures, ")")
	print("HeadlessResizeFix1Test: RESULT=", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)
