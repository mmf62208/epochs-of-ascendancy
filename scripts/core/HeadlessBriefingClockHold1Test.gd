extends SceneTree

## CLOCK-HOLD-1. Space must not unpause while the first-session history
## briefing is open; after Skip briefing or the last beat, Space toggles again.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessBriefingClockHold1Test.gd

var _failures: int = 0
var _bar: Node
var _guide: Node
var _tm: Node

func _init() -> void:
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

func _clock() -> String:
	var d: Dictionary = _tm.call("get_current_date")
	return str(d.get("date_string", ""))

func _date_key() -> String:
	return "%s|%s|%s|%s" % [str(_tm.get("current_year")), str(_tm.get("current_month")), str(_tm.get("current_day")), str(_tm.get("current_hour"))]

func _paused() -> bool:
	return bool(_tm.call("is_paused")) and bool(_bar.get("is_paused"))

func _running() -> bool:
	return not bool(_tm.call("is_paused")) and not bool(_bar.get("is_paused"))

func _space() -> void:
	for pressed in [true, false]:
		var ev := InputEventKey.new()
		ev.keycode = KEY_SPACE
		ev.physical_keycode = KEY_SPACE
		ev.pressed = pressed
		root.push_input(ev)
		await process_frame

func _pause() -> void:
	_bar.set("is_paused", true)
	_tm.call("set_paused", true)

func _open() -> Node:
	_guide.set("_session_player_tag", "ITA")
	_guide.call("_start_briefing", false)
	await _frames(3)
	return _guide.get("_briefing_panel") as Node

func _case(mode: String) -> void:
	_pause()
	var panel: Node = await _open()
	var opened := panel != null and bool(panel.call("is_open"))
	_check(opened, mode + ": ITA briefing opened")
	if not opened:
		return
	_check(_paused(), mode + ": paused while briefing is open")
	var start := _date_key()
	var start_text := _clock()
	await _space()
	_check(_paused(), mode + ": stays paused after Space")
	var end_msec := Time.get_ticks_msec() + 1500
	var frames := 0
	while frames < 30 or Time.get_ticks_msec() < end_msec:
		await process_frame
		frames += 1
	_check(_paused(), mode + ": still paused after %d frames" % frames)
	_check(_date_key() == start, mode + ": clock unchanged " + start_text + " -> " + _clock())
	_check(bool(panel.call("is_open")), mode + ": briefing still open")

	if mode == "skip":
		var skip := panel.find_child("BtnBriefingSkip", true, false) as Button
		_check(skip != null, "skip: button exists")
		if skip != null:
			skip.pressed.emit()
	else:
		var next := panel.find_child("BtnBriefingNext", true, false) as Button
		_check(next != null, "last: button exists")
		if next != null:
			for i in 50:
				if not bool(panel.call("is_open")):
					break
				next.pressed.emit()
				await process_frame
	await _frames(3)
	_check(not bool(panel.call("is_open")), mode + ": briefing closed")
	if _paused():
		print("  HeadlessBriefingClockHold1Test: ", mode, ": closed briefing left the clock paused")
	else:
		# Only on a failing run: normalize so the post-close toggle is still exercised.
		_pause()
	await _space()
	await _frames(3)
	_check(_running(), mode + ": Space resumes after close")
	await _space()
	await _frames(3)
	_check(_paused(), mode + ": second Space pauses after close")

func _run() -> void:
	var elapsed := create_timer(90.0)
	elapsed.timeout.connect(func() -> void:
		print("HeadlessBriefingClockHold1Test: RESULT=FAIL timeout")
		quit(1)
	)
	_tm = root.get_node("TimeManager")
	_guide = root.get_node("FirstSessionGuide")
	var packed := load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	_bar = packed.instantiate()
	_bar.name = "TopInfoBar"
	root.add_child(_bar)
	await _frames(5)
	await _case("skip")
	await _case("last")
	print("HeadlessBriefingClockHold1Test: RESULT=", "PASS" if _failures == 0 else "FAIL", " (failures=", _failures, ")")
	quit(0 if _failures == 0 else 1)
