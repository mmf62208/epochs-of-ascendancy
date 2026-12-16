# scripts/autoload/FeedbackSession.gd
## In-memory play report and the HTTP child for Send Feedback.
## When the dad-build switch is off this node does nothing: no files, no network, no timers.
extends Node

const _Domain := preload("res://scripts/core/FeedbackDomain.gd")
const _Dad := preload("res://scripts/core/DadBuild.gd")

var _events: PackedStringArray = PackedStringArray()
var _session_id := ""
var _date_start := ""
var _client_ready := false
var _focused := true
var _last_input_msec := 0
var _focus_segment_start := 0
var _playtime_ms := 0
var _longest_idle_ms := 0
var _max_speed := 0
var _launch_ms := 0
var _last_send_ms := 0
var _last_outbox_ms := 0
var _clean_done := false
var _attempts: Dictionary = {}
var _heartbeat_timer: Timer = null
var _outbox_timer: Timer = null
var _watched: Array[int] = []


func _ready() -> void:
	_launch_ms = Time.get_ticks_msec()
	set_process(false)
	set_process_input(false)
	if not _dad():
		return
	process_mode = Node.PROCESS_MODE_ALWAYS
	_arm_input()
	_ensure_memory()
	if _Domain.opted_in():
		recover_launch()
		_start_heartbeat_timer()
		_schedule_outbox()


func _dad() -> bool:
	return bool(_Dad.is_on())


func _arm_input() -> void:
	if _dad():
		set_process_input(true)
	else:
		set_process_input(false)


func _ensure_memory() -> void:
	if _client_ready:
		return
	_client_ready = true
	_session_id = _Domain.new_id()
	_date_start = _game_date()
	var now := Time.get_ticks_msec()
	_focus_segment_start = now
	_last_input_msec = now
	_focused = true


func note_event(text: String) -> void:
	if not _dad():
		return
	_arm_input()
	var s := text
	if s.length() > 120:
		s = s.substr(0, 120)
	_events.append(s)
	while _events.size() > 10:
		_events.remove_at(0)


func watch_menu(menu: Node) -> void:
	if not _dad() or menu == null:
		return
	_arm_input()
	note_event("menu opened")
	if menu.has_signal("menu_closed"):
		var cb := Callable(self, "_on_menu_closed")
		if not menu.is_connected("menu_closed", cb):
			menu.connect("menu_closed", cb)
	_connect_actions(menu)


func _on_menu_closed() -> void:
	note_event("menu closed")


func _connect_actions(node: Node) -> void:
	if node is BaseButton and node.has_meta("eoa_cc_action"):
		var btn := node as BaseButton
		var id := btn.get_instance_id()
		if not _watched.has(id):
			_watched.append(id)
			btn.pressed.connect(_on_action_button.bind(str(btn.get_meta("eoa_cc_action"))))
	for child in node.get_children():
		_connect_actions(child)


func _on_action_button(id: String) -> void:
	note_event("action:" + id)


func apply_opt_in(on: bool) -> void:
	if not _dad():
		return
	_ensure_memory()
	if on:
		_clean_done = false
		tick_heartbeat()
		_start_heartbeat_timer()
		_schedule_outbox()
	else:
		_stop_timers()
		_Domain.delete_opt_in_files()


func tick_heartbeat() -> void:
	if not _dad() or not _Domain.opted_in():
		return
	_ensure_memory()
	_note_speed()
	_Domain.write_open(snapshot("unknown"))


func end_clean() -> void:
	if _clean_done:
		return
	if not _dad() or not _Domain.opted_in():
		return
	_clean_done = true
	_ensure_memory()
	_note_speed()
	_Domain.finalize(snapshot("clean"), "clean")


func recover_launch() -> void:
	if not _dad() or not _Domain.opted_in():
		return
	_ensure_memory()
	var path := _Domain.recover_unclean()
	if not path.is_empty():
		note_event("session:unclean")


func send_cooling_down() -> bool:
	return _Domain.cooldown_active(Time.get_ticks_msec(), _last_send_ms)


func mark_send() -> void:
	_last_send_ms = Time.get_ticks_msec()


func submit_feedback(note: String, jpg: PackedByteArray, log_text: String, log_truncated: bool) -> Dictionary:
	if not _dad():
		return {"ok": false, "reason": "dad_off", "zip": ""}
	if _Domain.endpoint().is_empty():
		return {"ok": false, "reason": "not_set_up", "zip": ""}
	mark_send()
	var step: Dictionary = _Domain.complete_feedback(note, jpg, log_text, log_truncated, _feedback_meta())
	if bool(step.get("use_http", false)):
		var headers: PackedStringArray = step.get("headers", PackedStringArray())
		var body: PackedByteArray = step.get("body", PackedByteArray())
		var routed := await _deliver_http(str(step.get("url", "")), headers, body)
		if _Domain.response_accepted(routed):
			return {"ok": true, "zip": ""}
		var zip := _Domain.save_zip(
			str(step.get("note", note)),
			step.get("meta", {}),
			jpg,
			str(step.get("log", ""))
		)
		return {"ok": false, "zip": zip}
	return {
		"ok": bool(step.get("sent", false)),
		"zip": str(step.get("zip", "")),
		"reason": str(step.get("reason", "")),
	}


func flush_one(force: bool = false) -> Dictionary:
	if not _dad():
		return {"ok": false, "reason": "dad_off", "called": false}
	if not force and not _Domain.launch_delay_ok(Time.get_ticks_msec() - _launch_ms):
		return {"ok": false, "reason": "launch_delay", "called": false}
	if not force and not _Domain.outbox_gap_ok(Time.get_ticks_msec(), _last_outbox_ms):
		return {"ok": false, "reason": "gap", "called": false}
	var files: Array = _Domain.outbox_files()
	if not files.is_empty() and _Domain.opted_in() and not _Domain.endpoint().is_empty():
		var path := str(files[0])
		var n := int(_attempts.get(path, 0))
		if n >= _Domain.ATTEMPTS_PER_LAUNCH:
			return {"ok": false, "reason": "attempts", "called": false, "deleted": false}
		_attempts[path] = n + 1
	var result: Dictionary = _Domain.flush_one_outbox()
	if bool(result.get("called", false)) or bool(result.get("use_http", false)):
		_last_outbox_ms = Time.get_ticks_msec()
	if bool(result.get("use_http", false)):
		var headers: PackedStringArray = result.get("headers", PackedStringArray())
		var body: PackedByteArray = result.get("body", PackedByteArray())
		var routed := await _deliver_http(str(result.get("url", "")), headers, body)
		var drop := _Domain.should_drop_outbox(routed)
		if drop:
			_Domain.remove_path(str(result.get("path", "")))
		return {
			"ok": _Domain.response_accepted(routed),
			"deleted": drop,
			"called": true,
			"code": int(routed.get("code", 0)),
			"result": int(routed.get("result", 1)),
		}
	return result


func snapshot(ended: String) -> Dictionary:
	_ensure_memory()
	_note_speed()
	return {
		"build_id": _Domain.build_id(),
		"client_id": _client_id(),
		"session_id": _session_id,
		"ended": ended,
		"playtime_s": playtime_s(),
		"game_date_start": _date_start if not _date_start.is_empty() else _game_date(),
		"game_date_end": _game_date(),
		"game_date": _game_date(),
		"nation": _nation(),
		"max_speed": _max_speed,
		"longest_idle_s": longest_idle_s(),
		"error_count": _error_count(),
		"last_events": _event_list(),
		"last_commands": _command_list(),
		"os": OS.get_name(),
	}


func playtime_s() -> int:
	var extra := 0
	if _focused and _focus_segment_start > 0:
		extra = Time.get_ticks_msec() - _focus_segment_start
	return clampi(int((_playtime_ms + extra) / 1000), 0, _Domain.PLAYTIME_MAX)


func longest_idle_s() -> int:
	var gap := _longest_idle_ms
	if _focused and _last_input_msec > 0:
		var now := Time.get_ticks_msec() - _last_input_msec
		if now > gap:
			gap = now
	return int(gap / 1000)


func _feedback_meta() -> Dictionary:
	var snap := snapshot("unknown")
	return {
		"build_id": str(snap.get("build_id", "")),
		"client_id": str(snap.get("client_id", "")),
		"game_date": str(snap.get("game_date", "")),
		"nation": str(snap.get("nation", "")),
		"os": str(snap.get("os", "")),
		"playtime_s": int(snap.get("playtime_s", 0)),
		"last_events": snap.get("last_events", []),
		"last_commands": snap.get("last_commands", []),
	}


func _client_id() -> String:
	var settings := _Domain.load_settings()
	var cid := str(settings.get("client_id", ""))
	if not cid.is_empty() and cid.length() >= 8:
		return cid
	settings = _Domain.ensure_client_id(settings)
	_Domain.save_settings(settings)
	return str(settings.get("client_id", ""))


func _game_date() -> String:
	var y := 1936
	var m := 1
	var d := 1
	var tm := get_node_or_null("/root/TimeManager")
	if tm != null:
		y = int(tm.get("current_year"))
		m = int(tm.get("current_month"))
		d = int(tm.get("current_day"))
	return "%04d-%02d-%02d" % [y, m, d]


func _nation() -> String:
	var tag := ""
	var lm := get_node_or_null("/root/LeaderManager")
	if lm != null and lm.has_method("get_player_country_tag"):
		tag = str(lm.call("get_player_country_tag"))
	tag = tag.strip_edges().to_upper()
	if tag.length() > 8:
		tag = tag.substr(0, 8)
	return tag


func _note_speed() -> void:
	if not _dad():
		return
	var tm := get_node_or_null("/root/TimeManager")
	if tm == null:
		return
	var raw: Variant = tm.get("time_scale")
	var speed := clampi(int(round(float(raw))), 0, 10)
	if speed > _max_speed:
		_max_speed = speed


func _event_list() -> Array:
	var out: Array = []
	for item in _events:
		out.append(str(item))
	return out


func _command_list() -> Array:
	var rows: Array = []
	var sp := get_node_or_null("/root/SessionPlayers")
	if sp != null:
		var hist: Variant = sp.get("history")
		if hist is Array:
			rows.append_array((hist as Array).duplicate(true))
		var queue: Variant = sp.get("command_queue")
		if queue is Array:
			rows.append_array((queue as Array).duplicate(true))
	var out: Array = []
	var start := maxi(0, rows.size() - 5)
	for i in range(start, rows.size()):
		if not (rows[i] is Dictionary):
			continue
		var row: Dictionary = rows[i]
		var action := str(row.get("action", ""))
		var pid := int(row.get("province_id", 0))
		var turn := int(row.get("turn", 0))
		var line := "%s p%d t%d" % [action, pid, turn]
		if line.length() > 120:
			line = line.substr(0, 120)
		out.append(line)
	return out


func _error_count() -> int:
	var tail: Dictionary = _Domain.read_log_tail("user://logs/godot.log")
	if not bool(tail.get("ok", false)):
		return 0
	return _Domain.count_error_lines(str(tail.get("text", "")))


func _input(event: InputEvent) -> void:
	if not _dad():
		return
	if event is InputEventKey or event is InputEventMouseButton:
		_stamp_input()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_on_focus_out()
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN:
		_on_focus_in()
	elif what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_EXIT_TREE:
		end_clean()


func _stamp_input() -> void:
	var now := Time.get_ticks_msec()
	if _focused and _last_input_msec > 0:
		var gap := now - _last_input_msec
		if gap > _longest_idle_ms:
			_longest_idle_ms = gap
	_last_input_msec = now


func _on_focus_out() -> void:
	if not _dad() or not _focused:
		return
	var now := Time.get_ticks_msec()
	if _last_input_msec > 0:
		var gap := now - _last_input_msec
		if gap > _longest_idle_ms:
			_longest_idle_ms = gap
	if _focus_segment_start > 0:
		_playtime_ms += now - _focus_segment_start
	_focused = false


func _on_focus_in() -> void:
	if not _dad():
		return
	var now := Time.get_ticks_msec()
	_focused = true
	_focus_segment_start = now
	_last_input_msec = now


func _deliver_http(url: String, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = 20.0
	http.use_threads = true
	http.body_size_limit = 65536
	http.max_redirects = 0
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(http)
	var err := http.request_raw(url, headers, HTTPClient.METHOD_POST, body)
	if err != OK:
		http.queue_free()
		return {"result": HTTPRequest.RESULT_CANT_CONNECT, "code": 0}
	var args: Array = await http.request_completed
	if is_instance_valid(http):
		http.queue_free()
	var result_code := int(args[0]) if args.size() > 0 else HTTPRequest.RESULT_CANT_CONNECT
	var response := int(args[1]) if args.size() > 1 else 0
	return {"result": result_code, "code": response}


func _start_heartbeat_timer() -> void:
	if not _dad() or not _Domain.opted_in():
		return
	if _heartbeat_timer != null and is_instance_valid(_heartbeat_timer):
		return
	_heartbeat_timer = Timer.new()
	_heartbeat_timer.wait_time = 30.0
	_heartbeat_timer.one_shot = false
	_heartbeat_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_heartbeat_timer.timeout.connect(tick_heartbeat)
	add_child(_heartbeat_timer)
	_heartbeat_timer.start()


func _schedule_outbox() -> void:
	if not _dad() or not _Domain.opted_in():
		return
	if _outbox_timer != null and is_instance_valid(_outbox_timer):
		return
	var elapsed := Time.get_ticks_msec() - _launch_ms
	var wait := 20.0
	if elapsed < _Domain.LAUNCH_DELAY_MS:
		wait = float(_Domain.LAUNCH_DELAY_MS - elapsed) / 1000.0
	else:
		wait = 0.05
	_arm_outbox_timer(maxf(0.05, wait))


func _schedule_outbox_delay(seconds: float) -> void:
	if _outbox_timer != null and is_instance_valid(_outbox_timer):
		return
	_arm_outbox_timer(maxf(0.05, seconds))


func _arm_outbox_timer(seconds: float) -> void:
	_outbox_timer = Timer.new()
	_outbox_timer.one_shot = true
	_outbox_timer.wait_time = seconds
	_outbox_timer.process_mode = Node.PROCESS_MODE_ALWAYS
	_outbox_timer.timeout.connect(_on_outbox_timer)
	add_child(_outbox_timer)
	_outbox_timer.start()


func _on_outbox_timer() -> void:
	_outbox_timer = null
	_pump_outbox()


func _pump_outbox() -> void:
	if not _dad() or not _Domain.opted_in():
		return
	if _title_blocking():
		_schedule_outbox_delay(5.0)
		return
	if not _Domain.launch_delay_ok(Time.get_ticks_msec() - _launch_ms):
		_schedule_outbox()
		return
	await flush_one(false)
	if not _Domain.outbox_files().is_empty():
		_schedule_outbox_delay(5.0)


func _title_blocking() -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var n := tree.root.find_child("LivingTitleBoot", true, false)
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return false
	return not bool(n.get("_closed"))


func _stop_timers() -> void:
	if _heartbeat_timer != null and is_instance_valid(_heartbeat_timer):
		_heartbeat_timer.stop()
		_heartbeat_timer.queue_free()
	_heartbeat_timer = null
	if _outbox_timer != null and is_instance_valid(_outbox_timer):
		_outbox_timer.stop()
		_outbox_timer.queue_free()
	_outbox_timer = null
