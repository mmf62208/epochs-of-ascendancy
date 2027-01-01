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

var _scale: GDScript


func _poll(st: Dictionary, actual: Vector2i, now_ms: int, mode: int = DisplayServer.WINDOW_MODE_WINDOWED) -> bool:
	return bool(_scale.call("sync_window_to_display", root, actual, st, now_ms, mode))


func _has(obj: Object, method: String) -> bool:
	if obj is GDScript:
		return (obj as GDScript).get_script_method_list().any(func(m: Dictionary) -> bool: return m.get("name", "") == method)
	return obj.has_method(method)


func _expect(ok: bool, label: String) -> void:
	if ok:
		print("  [PASS] HeadlessResizeFix1Test: ", label)
	else:
		_fail(label)


func _check_debounce() -> void:
	var small := Vector2i(700, 440)
	var big := Vector2i(1024, 746)
	root.size = small

	var st := {}
	_expect(not _poll(st, big, 0) and root.size == small, "first mismatched poll is not applied")
	_expect(not _poll(st, small, 200) and root.size == small, "transient one-poll mismatch is not applied")
	_expect(not _poll(st, big, 400) and root.size == small, "mismatch after a transient starts over")
	_expect(_poll(st, big, 600) and root.size == big, "stable two-poll mismatch is applied")

	root.size = small
	st = {}
	_poll(st, big, 0)
	_poll(st, Vector2i(1200, 800), 200)
	_expect(not _poll(st, big, 400) and root.size == small, "changing mismatched sizes are not applied")

	for mode in [DisplayServer.WINDOW_MODE_MINIMIZED, DisplayServer.WINDOW_MODE_FULLSCREEN, DisplayServer.WINDOW_MODE_MAXIMIZED]:
		st = {}
		_poll(st, big, 0)
		var changed := _poll(st, big, 200, mode)
		_expect(not changed and root.size == small, "mode change to %d resets pending sync" % mode)
		if mode == DisplayServer.WINDOW_MODE_MINIMIZED:
			_expect(not _poll(st, big, 400, mode) and root.size == small, "minimized window is skipped")
			_expect(not _poll(st, big, 600) and root.size == small, "restoring from minimized starts over")
			_expect(_poll(st, big, 800) and root.size == big, "restored window syncs after settling")
			root.size = small

	st = {}
	_poll(st, Vector2i(4, 4), 0)
	_expect(not _poll(st, Vector2i(4, 4), 200) and root.size == small, "sizes under 8 px are skipped")

	st = {}
	var applied := 0
	for i in range(6):
		root.size = small
		var now := i * 800
		_poll(st, big, now)
		if _poll(st, big, now + 200):
			applied += 1
		if i == 2:
			_expect(applied == 3 and not bool(st.get("disabled", false)), "three corrections in 5 s keep sync enabled")
		if i == 3:
			_expect(applied == 4 and bool(st.get("disabled", false)), "oscillation latch trips after 4 corrections in 5 s")
	_expect(applied == 4 and root.size == small, "latched sync stays disabled for the session")

	st = {}
	applied = 0
	for i in range(6):
		root.size = small
		var now := i * 2000
		_poll(st, big, now)
		if _poll(st, big, now + 200):
			applied += 1
	_expect(applied == 6 and not bool(st.get("disabled", false)), "corrections spread out over time do not trip the latch")


func _run() -> void:
	_scale = load("res://scripts/ui/UiScaleSettings.gd") as GDScript
	var scale := _scale
	scale.call("reset_for_test")
	var headless := DisplayServer.get_name() == "headless"
	root.size = Vector2i(700, 440)
	await _frames()
	await _open_briefing()

	var hud: Node = (load("res://scripts/ui/PlaytestHudHost.gd") as GDScript).new() as Node
	root.add_child(hud)
	await _frames()

	var index := 0
	for sz in [Vector2i(1024, 746), Vector2i(1600, 900), Vector2i(800, 600)]:
		root.mode = Window.MODE_WINDOWED
		root.size = Vector2i(700, 440)
		await _frames()
		var away: CanvasLayer = (load("res://scripts/ui/AwayOverlay.gd") as GDScript).new() as CanvasLayer
		root.add_child(away)
		await _frames()
		if headless:
			# Headless has no native window; feed simulated polls to the same sync function.
			if _has(scale, "sync_window_to_display") and _has(scale, "step_window_sync"):
				var st := {}
				_poll(st, sz, 0)
				_poll(st, sz, 200)
				if _poll(st, sz, 400):
					_fail("sync changed a window whose size already matched")
			else:
				_fail("no settled root viewport sync for display size %s" % str(sz))
		else:
			# X11: changes the native window without updating the root viewport.
			# Only PlaytestHudHost may repair it here.
			DisplayServer.window_set_size(sz)
			await create_timer(0.8).timeout
		await _frames()
		_check("away_%dx%d" % [sz.x, sz.y], sz)
		away.queue_free()
		await _frames()
		index += 1

	if headless:
		if _has(scale, "step_window_sync"):
			_check_debounce()
		else:
			_fail("debounce and oscillation guard are missing")
		if hud.has_method("advance_window_sync_timer"):
			hud.set("_window_sync_last_ms", 1000)
			_expect(not bool(hud.call("advance_window_sync_timer", 0.1, 1100)), "no poll before 0.2 s")
			_expect(bool(hud.call("advance_window_sync_timer", 0.01, 1210)), "poll after 0.2 s even when frame delta is shorter")
		else:
			_fail("window sync poll is not throttled")
		root.size = Vector2i(700, 440)
		await _frames()
		_expect(root.size == Vector2i(700, 440), "automatic checks leave the headless viewport unchanged")
	else:
		root.size = Vector2i(800, 600)
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		await _frames()
		await create_timer(0.8).timeout
		await _frames()
		_check("maximized", DisplayServer.window_get_size())

	print("HeadlessResizeFix1Test: ", "PASS" if _failures == 0 else "FAIL", " (failures=", _failures, ")")
	print("HeadlessResizeFix1Test: RESULT=", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)
