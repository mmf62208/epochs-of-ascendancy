extends SceneTree

## CLOCK-HOLD-1. Space and speed keys must not change the clock while the
## first-session history briefing is open; after Skip briefing or the last beat,
## the hold is released and the keys work normally.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessBriefingClockHold1Test.gd

var _failures: int = 0
var _bar: Node
var _guide: Node
var _tm: Node
var _system_input: bool = false

## Stands in for the title screen: the same Space press opens the briefing and
## then continues to TopInfoBar, as it did in the rc7 playtest.
class BeginOnSpace extends Node:
	var guide: Node
	var fired: bool = false

	func _input(event: InputEvent) -> void:
		if fired:
			return
		if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_SPACE:
			fired = true
			guide.call("_start_briefing", false)


func _init() -> void:
	OS.set_environment("EOA_BRIEFING", "1")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_run")

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  [PASS] HeadlessBriefingClockHold1Test: ", msg)
	else:
		_failures += 1
		print("  [FAIL] HeadlessBriefingClockHold1Test: ", msg)

func _frames(n: int) -> void:
	for i in n:
		await process_frame

func _date_key() -> String:
	return "%s|%s|%s|%s" % [str(_tm.get("current_year")), str(_tm.get("current_month")), str(_tm.get("current_day")), str(_tm.get("current_hour"))]

func _tm_paused() -> bool:
	return bool(_tm.call("is_paused"))

func _state_is(paused: bool) -> bool:
	return _tm_paused() == paused and bool(_bar.get("is_paused")) == paused

func _state() -> String:
	return "paused" if _tm_paused() else "running"

func _speed() -> String:
	return "%s/%s" % [str(_bar.get("current_speed")), str(_tm.get("time_scale"))]

func _speed_is(n: int) -> bool:
	return int(_bar.get("current_speed")) == n and is_equal_approx(float(_tm.get("time_scale")), float(n))

func _key(code: int, pressed: bool, echo: bool = false) -> void:
	var ev := InputEventKey.new()
	ev.keycode = code
	ev.physical_keycode = code
	ev.pressed = pressed
	ev.echo = echo
	if _system_input:
		# Update the global Input state, as a physical key does.
		Input.parse_input_event(ev)
		Input.flush_buffered_events()
	else:
		root.push_input(ev)
	await process_frame

func _tap(code: int) -> void:
	await _key(code, true)
	await _key(code, false)

func _mouse(pressed: bool, pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)
	Input.flush_buffered_events()

## Click the visible button as the player does, including the closing release.
func _click(panel: Node, button_name: String, label: String) -> bool:
	var btn := panel.find_child(button_name, true, false) as Button
	if btn == null or not btn.is_visible_in_tree() or btn.disabled:
		_check(false, label + ": " + button_name + " is clickable")
		return false
	var pos := btn.get_global_rect().get_center()
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	Input.parse_input_event(motion)
	Input.flush_buffered_events()
	await process_frame
	_mouse(true, pos)
	await process_frame
	_mouse(false, pos)
	await _frames(2)
	return true

func _wait_for_time(change: bool) -> void:
	var start := _date_key()
	if change:
		# Deterministic step: TimeManager advances only if it is not paused.
		_tm.call("advance_hours", 1.0)
	var end_msec := Time.get_ticks_msec() + (10000 if change else 1500)
	var frames := 0
	while Time.get_ticks_msec() < end_msec or frames < 30:
		await process_frame
		frames += 1
		if change and _date_key() != start:
			break

## Setup only, before opening a new briefing. Never used after dismissal.
func _prepare() -> void:
	if _guide.get("_briefing_panel") != null and bool((_guide.get("_briefing_panel") as Node).call("is_open")):
		(_guide.get("_briefing_panel") as Node).call("_close")
	_guide.set("_session_player_tag", "ITA")
	_bar.set("is_paused", true)
	_bar.set("current_speed", 1)
	_tm.call("set_time_scale", 1.0)
	_tm.call("set_paused", true)

func _open(label: String) -> Node:
	_prepare()
	_guide.call("_start_briefing", false)
	await _frames(3)
	return _opened(label)

func _opened(label: String) -> Node:
	var panel := _guide.get("_briefing_panel") as Node
	var opened := panel != null and bool(panel.call("is_open"))
	_check(opened, label + ": ITA briefing opened")
	if not opened:
		return null
	_check(_state_is(true), label + ": paused while briefing is open")
	_check(bool(_guide.call("_briefing_is_holding_map")), label + ": guide holds the briefing")
	_check(bool(_bar.call("_overlay_holds_clock")), label + ": TopInfoBar holds the clock")
	return panel

func _dismiss(panel: Node, mode: String, label: String) -> void:
	if mode == "skip":
		await _click(panel, "BtnBriefingSkip", label)
	else:
		var count := (panel.get("_beats") as Array).size()
		_check(count > 0, label + ": briefing has beats")
		while bool(panel.call("is_open")) and int(panel.call("beat_index")) < count - 1:
			var before := int(panel.call("beat_index"))
			if not await _click(panel, "BtnBriefingNext", label):
				return
			if not bool(panel.call("is_open")) or int(panel.call("beat_index")) != before + 1:
				_check(false, label + ": Next advances one beat from %d" % before)
				return
		if bool(panel.call("is_open")):
			var at_last := count > 0 and int(panel.call("beat_index")) == count - 1
			_check(at_last, label + ": expected final beat %d before dismissing, but at beat %d" % [count - 1, int(panel.call("beat_index"))])
			if not at_last:
				return
			_check(bool(_guide.call("_briefing_is_holding_map")), label + ": still held on the last beat")
			await _click(panel, "BtnBriefingNext", label)
	await _frames(3)
	_check(not bool(panel.call("is_open")), label + ": briefing closed by clicking")
	_check(not bool(panel.call("is_holding_close_release")), label + ": closing click released")
	_check(not bool(_guide.get("_briefing_active")), label + ": guide briefing flag cleared")
	_check(not bool(_guide.call("_briefing_is_holding_map")), label + ": guide no longer holds the map")
	_check(not bool(_bar.call("_overlay_holds_clock")), label + ": TopInfoBar no longer holds the clock")

func _check_after_close(label: String, speeds: bool) -> void:
	var initial := _tm_paused()
	_check(_state_is(initial), label + ": TopInfoBar and TimeManager agree after close (%s)" % _state())
	print("  HeadlessBriefingClockHold1Test: %s: actual state after close = %s" % [label, _state()])
	for press in [1, 2]:
		var before := _tm_paused()
		await _tap(KEY_SPACE)
		await _frames(2)
		var expected := not initial if press == 1 else initial
		_check(_tm_paused() != before and _state_is(expected),
			label + ": fresh Space %d after close flips to %s (actual %s)" % [press, "paused" if expected else "running", _state()])
		var start := _date_key()
		if not expected:
			await _wait_for_time(true)
			_check(_date_key() != start, label + ": date advances while running %s -> %s" % [start, _date_key()])
		else:
			_tm.call("advance_hours", 1.0)
			await _frames(10)
			_check(_date_key() == start, label + ": date stays while paused")
	if not speeds:
		return
	# End paused so every speed key must both change speed and resume.
	if not _tm_paused():
		await _tap(KEY_SPACE)
	for n in [2, 3, 4, 1]:
		await _tap(KEY_0 + n)
		await _frames(2)
		_check(_speed_is(n) and _state_is(false),
			label + ": key %d after close sets speed %d and resumes (speed %s, %s)" % [n, n, _speed(), _state()])
		await _tap(KEY_SPACE)
		await _frames(1)
		_check(_state_is(true), label + ": Space pauses after key %d" % n)

func _case(mode: String) -> void:
	var label := mode
	var panel: Node = await _open(label)
	if panel == null:
		return
	var start := _date_key()
	var speed := _speed()
	await _tap(KEY_SPACE)
	_check(_state_is(true), label + ": stays paused after Space")
	await _wait_for_time(false)
	_check(_state_is(true), label + ": still paused after waiting")
	_check(_date_key() == start, label + ": clock unchanged after Space %s -> %s" % [start, _date_key()])
	for n in [2, 3, 4, 1]:
		await _tap(KEY_0 + n)
		await _frames(2)
		_check(_speed() == speed and _state_is(true),
			label + ": key %d during briefing keeps speed %s and paused (actual speed %s, %s)" % [n, speed, _speed(), _state()])
	await _frames(10)
	_check(_date_key() == start, label + ": clock unchanged after speed keys %s -> %s" % [start, _date_key()])
	_check(bool(panel.call("is_open")), label + ": briefing still open")
	await _dismiss(panel, mode, label)
	if bool(panel.call("is_open")):
		return
	await _check_after_close(label, true)

func _echoes(label: String, panel: Node) -> void:
	for i in 4:
		await _key(KEY_SPACE, true, true)
		_check(_state_is(true), "%s: echo %d keeps clock paused" % [label, i + 1])
	if bool(panel.call("is_open")):
		_check(bool(_bar.call("_overlay_holds_clock")), label + ": clock still held")

func _held_case(mode: String) -> void:
	var label := "held-" + mode
	_prepare()
	await _frames(2)
	# _input runs in reverse tree order, so this later child sees Space first.
	var begin := BeginOnSpace.new()
	begin.guide = _guide
	root.add_child(begin)
	var start := _date_key()
	_system_input = true
	await _key(KEY_SPACE, true)
	_check(Input.is_key_pressed(KEY_SPACE), label + ": Space is held as briefing opens")
	_check(begin.fired, label + ": briefing opened by the held Space press")
	root.remove_child(begin)
	begin.queue_free()
	var panel: Node = _opened(label)
	if panel == null:
		await _release_held()
		return
	await _echoes(label + " during briefing", panel)

	if mode == "skip":
		await _dismiss(panel, mode, label)
	else:
		# Advance to the last beat, keep sending repeats, then close.
		var count := (panel.get("_beats") as Array).size()
		while bool(panel.call("is_open")) and int(panel.call("beat_index")) < count - 1:
			var before := int(panel.call("beat_index"))
			if not await _click(panel, "BtnBriefingNext", label):
				_check(false, label + ": failed to click Next on beat %d; not dismissing" % before)
				await _release_held()
				return
			if not bool(panel.call("is_open")) or int(panel.call("beat_index")) != before + 1:
				_check(false, label + ": Next did not advance one beat from %d; not dismissing" % before)
				await _release_held()
				return
		await _echoes(label + " on last beat", panel)
		var at_last := bool(panel.call("is_open")) and count > 0 and int(panel.call("beat_index")) == count - 1
		_check(at_last, label + ": expected open briefing on final beat %d before dismissing, but open=%s at beat %d" % [count - 1, str(panel.call("is_open")), int(panel.call("beat_index"))])
		if not at_last:
			await _release_held()
			return
		_check(Input.is_key_pressed(KEY_SPACE), label + ": Space still held before dismissing last beat")
		await _dismiss(panel, mode, label)

	_check(Input.is_key_pressed(KEY_SPACE), label + ": Space still held after briefing closes")
	_check(_state_is(true), label + ": no stray toggle when briefing closes")
	for i in 4:
		await _key(KEY_SPACE, true, true)
		_check(_state_is(true), "%s: echo %d after close does not toggle" % [label, i + 1])
	var before_release := _tm_paused()
	var date_before_release := _date_key()
	await _release_held()
	_check(not Input.is_key_pressed(KEY_SPACE) and not Input.is_physical_key_pressed(KEY_SPACE), label + ": Space release event clears the held key")
	_check(_tm_paused() == before_release and _state_is(true), label + ": releasing Space does not toggle")
	await _frames(5)
	_check(_state_is(true), label + ": clock still paused after releasing Space")
	_check(_date_key() == date_before_release, label + ": date unchanged across Space release %s -> %s" % [date_before_release, _date_key()])
	_check(_date_key() == start, label + ": clock unchanged across held Space %s -> %s" % [start, _date_key()])
	await _check_after_close(label, false)

func _release_held() -> void:
	await _key(KEY_SPACE, false)
	_system_input = false

func _run() -> void:
	var elapsed := create_timer(110.0)
	elapsed.timeout.connect(func() -> void:
		print("HeadlessBriefingClockHold1Test: RESULT=FAIL timeout")
		quit(1)
	)
	_tm = root.get_node("TimeManager")
	_guide = root.get_node("FirstSessionGuide")
	root.size = Vector2i(1680, 960)
	var packed := load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	_bar = packed.instantiate()
	_bar.name = "TopInfoBar"
	root.add_child(_bar)
	await _frames(5)
	await _case("skip")
	await _case("last")
	await _held_case("skip")
	await _held_case("last")
	print("HeadlessBriefingClockHold1Test: RESULT=", "PASS" if _failures == 0 else "FAIL", " (failures=", _failures, ")")
	quit(0 if _failures == 0 else 1)
