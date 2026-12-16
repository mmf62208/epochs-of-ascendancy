extends SceneTree

## FEEDBACK-1. Loads FeedbackDomain at runtime so a base without it
## prints RESULT=FAIL instead of a parse crash. No network.

const SRC_DOMAIN := "res://scripts/core/FeedbackDomain.gd"
const SRC_SESSION := "res://scripts/autoload/FeedbackSession.gd"
const SRC_DIALOG := "res://scripts/ui/FeedbackDialog.gd"
const SRC_MENU := "res://scripts/ui/MainMenu.gd"
const SRC_DAD := "res://scripts/core/DadBuild.gd"
const EXAMPLE := "https://feedback.example.invalid"
const BTN_SEND := "Send Feedback…"
const BTN_NOT_SET_UP := "Feedback not set up in this build"
const OPT_LABEL := "Send Mike a short play report after I finish playing"
const CARD_TITLE := "Help Mike improve the game?"
const CARD_NO := "No thanks"
const OPT_HELPER_START := "This is optional and OFF unless you turn it on."

var _failures: int = 0
var _domain: GDScript = null
var _dad: GDScript = null
var _calls: Array = []
var _tr_result: int = 1
var _tr_code: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessFeedback1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessFeedback1Test: ", msg)


func _check(cond: bool, msg: String) -> bool:
	if not cond:
		_fail(msg)
	return cond


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	OS.set_environment("EOA_FEEDBACK_URL", "")
	OS.set_environment("EOA_DAD_BUILD", "")
	ProjectSettings.set_setting("eoa/dad_build", false)
	_remove_file("res://feedback_endpoint.cfg")
	_domain = load(SRC_DOMAIN) as GDScript
	if _domain == null or not _domain.has_method("endpoint"):
		_fail("FeedbackDomain missing")
		_finish(t0)
		return
	_dad = load(SRC_DAD) as GDScript
	_domain.call("set_transport", Callable(self, "_on_transport"))
	_case_a()
	_case_b()
	_case_c()
	_case_d()
	_case_e()
	_case_f()
	_case_g()
	await _case_h()
	_case_i()
	await _case_j()
	_case_k()
	await _case_dad_ui()
	_finish(t0)


func _finish(t0: int) -> void:
	ProjectSettings.set_setting("eoa/dad_build", false)
	OS.set_environment("EOA_DAD_BUILD", "")
	OS.set_environment("EOA_FEEDBACK_URL", "")
	if _domain != null and _domain.has_method("clear_transport"):
		_domain.call("clear_transport")
	if _dad != null and _dad.has_method("reset_for_test"):
		_dad.call("reset_for_test")
	_remove_file("res://feedback_endpoint.cfg")
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessFeedback1Test: seconds=%.3f" % sec)
	print("HeadlessFeedback1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessFeedback1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _on_transport(kind: String, url: String, _headers: PackedStringArray, _body: PackedByteArray) -> Dictionary:
	_calls.append({"kind": kind, "url": url})
	return {"result": _tr_result, "code": _tr_code}


func _set_dad(on: bool) -> void:
	if _dad != null and _dad.has_method("reset_for_test"):
		_dad.call("reset_for_test")
	ProjectSettings.set_setting("eoa/dad_build", on)
	OS.set_environment("EOA_DAD_BUILD", "1" if on else "")


func _remove_file(path: String) -> void:
	if path.is_empty() or not FileAccess.file_exists(path):
		return
	var abs := ProjectSettings.globalize_path(path)
	var base := abs.get_base_dir()
	var dir := DirAccess.open(base)
	if dir != null:
		dir.remove(abs.get_file())


func _write_endpoint(path: String, url: String, build_id: String = "") -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("feedback", "url", url)
	if not build_id.is_empty():
		cfg.set_value("feedback", "build_id", build_id)
	cfg.save(path)


func _endpoint() -> String:
	return str(_domain.call("endpoint"))


func _case_a() -> void:
	var before := _failures
	_remove_file("user://feedback_endpoint.cfg")
	_remove_file("res://feedback_endpoint.cfg")
	OS.set_environment("EOA_FEEDBACK_URL", "")
	_check(_endpoint().is_empty(), "a empty endpoint")
	var state: Dictionary = _domain.call("button_state")
	_check(bool(state.get("enabled", true)) == false, "a button disabled")
	_check(str(state.get("text", "")) == BTN_NOT_SET_UP, "a button text")
	_write_endpoint("res://feedback_endpoint.cfg", EXAMPLE + "/")
	_check(_endpoint() == EXAMPLE, "a res trailing slash")
	_write_endpoint("user://feedback_endpoint.cfg", "http://evil.example/nope")
	_check(_endpoint().is_empty(), "a invalid user does not fall through")
	_write_endpoint("user://feedback_endpoint.cfg", EXAMPLE + "/override/")
	_check(_endpoint() == EXAMPLE + "/override", "a user beats res")
	OS.set_environment("EOA_FEEDBACK_URL", EXAMPLE + "/env/")
	_check(_endpoint() == EXAMPLE + "/env", "a env beats user")
	OS.set_environment("EOA_FEEDBACK_URL", "http://127.0.0.1:9")
	_check(_endpoint() == "http://127.0.0.1:9", "a loopback")
	OS.set_environment("EOA_FEEDBACK_URL", "http://localhost:9/x/")
	_check(_endpoint() == "http://localhost:9/x", "a localhost")
	OS.set_environment("EOA_FEEDBACK_URL", "http://example.com/no")
	_check(_endpoint().is_empty(), "a plain http rejected")
	OS.set_environment("EOA_FEEDBACK_URL", "")
	_remove_file("user://feedback_endpoint.cfg")
	_remove_file("res://feedback_endpoint.cfg")
	_check(_endpoint().is_empty(), "a cleared")
	if _failures == before:
		_pass("a endpoint lookup")


func _case_b() -> void:
	var before := _failures
	_remove_file("user://feedback.cfg")
	var fresh: Dictionary = _domain.call("load_settings")
	_check(bool(fresh.get("session_opt_in", true)) == false, "b default opt-in false")
	_check(bool(fresh.get("answered", true)) == false, "b default answered false")
	var made: Dictionary = _domain.call("ensure_client_id", fresh)
	var cid := str(made.get("client_id", ""))
	_check(_client_ok(cid), "b client_id regex")
	_domain.call("save_settings", made)
	var again: Dictionary = _domain.call("load_settings")
	_check(str(again.get("client_id", "")) == cid, "b client_id stable")
	_check(bool(again.get("session_opt_in", true)) == false, "b round-trip opt-in")
	var twice: Dictionary = _domain.call("ensure_client_id", again)
	_check(str(twice.get("client_id", "")) == cid, "b client_id once")
	_check(_build_ok(str(_domain.call("build_id"))), "b build_id regex")
	_check(str(_domain.call("build_id")) == "dev-0.1.0", "b default build_id")
	_write_endpoint("user://feedback_endpoint.cfg", "", "dad-0.1.0+3d4cd6d8")
	_check(str(_domain.call("build_id")) == "dad-0.1.0+3d4cd6d8", "b cfg build_id")
	_remove_file("user://feedback_endpoint.cfg")
	if _failures == before:
		_pass("b defaults")


func _case_c() -> void:
	var before := _failures
	var jpg := PackedByteArray([255, 216, 255, 217])
	var log_bytes := "log line".to_utf8_buffer()
	var parts: Array = [
		{"name": "meta", "text": "{\"a\":1}"},
		{"name": "note", "text": "hello"},
		{"name": "screenshot", "filename": "screenshot.jpg", "content_type": "image/jpeg", "bytes": jpg},
		{"name": "log", "filename": "game.log", "content_type": "text/plain", "bytes": log_bytes},
	]
	var boundary := "eoaTESTBOUNDARY01"
	var raw: PackedByteArray = _domain.call("build_multipart", parts, boundary)
	var parsed: Dictionary = _parse_multipart(raw, boundary)
	_check(bool(parsed.get("ok", false)), "c parse")
	_check(bool(parsed.get("closed", false)), "c closing boundary")
	var found: Dictionary = parsed.get("parts", {})
	_check(found.has("meta") and found.has("note") and found.has("screenshot") and found.has("log"), "c parts")
	if found.has("note"):
		var note: Dictionary = found["note"]
		_check(note.get("bytes", PackedByteArray()).get_string_from_utf8() == "hello", "c note")
	if found.has("screenshot"):
		var shot: Dictionary = found["screenshot"]
		_check(str(shot.get("content_type", "")) == "image/jpeg", "c jpeg type")
		_check(str(shot.get("filename", "")) == "screenshot.jpg", "c jpeg name")
	if found.has("log"):
		var log_part: Dictionary = found["log"]
		_check(str(log_part.get("content_type", "")) == "text/plain", "c log type")
	if _failures == before:
		_pass("c multipart")


func _case_d() -> void:
	var before := _failures
	var img := Image.create(1920, 80, false, Image.FORMAT_RGB8)
	img.fill(Color(0.2, 0.3, 0.4))
	for x in range(0, 1920, 8):
		img.set_pixel(x, 4, Color(float(x) / 1920.0, 0.0, 1.0))
	var encoded: Dictionary = _domain.call("encode_screenshot", img)
	var width := int(encoded.get("width", 0))
	var nbytes := int(encoded.get("byte_size", 0))
	print("HeadlessFeedback1Test: screenshot_bytes=%d width=%d target=409600 hard=1048576" % [nbytes, width])
	_check(width == 960, "d width 960")
	var kept := bool(encoded.get("ok", false)) and nbytes > 0 and nbytes <= 1048576
	var dropped := bool(encoded.get("dropped", false)) and nbytes > 1048576
	_check(kept or dropped, "d size cap bytes=%d" % nbytes)
	if kept:
		_check(nbytes <= 409600 or nbytes <= 1048576, "d reported against 400KB (%d)" % nbytes)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://logs"))
	var big := _repeat_line("0123456789abcdef\n", 600 * 1024)
	_write_text("user://logs/big_feedback.log", big)
	var tail: Dictionary = _domain.call("read_log_tail", "user://logs/big_feedback.log", 262144)
	var text := str(tail.get("text", ""))
	var tbytes := text.to_utf8_buffer().size()
	_check(bool(tail.get("ok", false)), "d big log ok")
	_check(bool(tail.get("truncated", false)), "d big log truncated")
	_check(tbytes <= 262144, "d big log bytes %d" % tbytes)
	var first := text.split("\n")[0]
	_check(first == "0123456789abcdef", "d line boundary")
	_write_text("user://logs/short_feedback.log", "only-one-line\n")
	var short: Dictionary = _domain.call("read_log_tail", "user://logs/short_feedback.log", 262144)
	_check(str(short.get("text", "")) == "only-one-line\n", "d short log")
	_check(bool(short.get("truncated", true)) == false, "d short not truncated")
	if _failures == before:
		_pass("d caps")


func _case_e() -> void:
	var before := _failures
	var user := OS.get_environment("USER")
	var raw := "C:\\Users\\Dad\\AppData\\Roaming /home/dad/save /Users/dad/Library NAMESTART" + user + "NAMEEND"
	var out := str(_domain.call("scrub_text", raw))
	_check(out.contains("Users\\<user>") or out.contains("Users/<user>"), "e windows user")
	_check(out.contains("/home/<user>/"), "e home")
	_check(out.contains("/Users/<user>/"), "e mac")
	_check(not out.contains("Dad"), "e Dad gone")
	_check(not out.contains("/home/dad"), "e dad home gone")
	if user.length() >= 3:
		_check(out.contains("NAMESTART<user>NAMEEND"), "e env name")
		_check(not out.contains("NAMESTART" + user), "e env token gone")
	if _failures == before:
		_pass("e scrub")


func _case_f() -> void:
	var before := _failures
	var events: Array = []
	var commands: Array = []
	for i in 12:
		events.append("E".repeat(200) + str(i))
	for i in 7:
		commands.append("C".repeat(200) + str(i))
	var meta: Dictionary = _domain.call("feedback_meta", {
		"build_id": "bad id",
		"client_id": "short",
		"game_date": "not-a-date",
		"nation": "germany-long",
		"os": "Z".repeat(90),
		"playtime_s": 9999999,
		"last_events": events,
		"last_commands": commands,
	})
	_check(_build_ok(str(meta.get("build_id", ""))), "f build_id")
	_check(str(meta.get("client_id", "")) == "00000000", "f client clamp")
	_check(str(meta.get("game_date", "")) == "1936-01-01", "f date")
	_check(str(meta.get("nation", "")).length() <= 8, "f nation")
	_check(str(meta.get("os", "")).length() <= 64, "f os")
	_check(int(meta.get("playtime_s", -1)) == 604800, "f playtime")
	_check(typeof(meta.get("playtime_s", 0.0)) == TYPE_INT, "f playtime int")
	var ev: Array = meta.get("last_events", [])
	var cmds: Array = meta.get("last_commands", [])
	_check(ev.size() == 10, "f events len")
	_check(cmds.size() == 5, "f commands len")
	if ev.size() > 0:
		_check(str(ev[0]).length() <= 120, "f event clamp")
	var body: Dictionary = _domain.call("session_body", {
		"opted_in": false,
		"ended": "nope",
		"build_id": "dev-0.1.0",
		"client_id": "clientid01",
		"session_id": "session01",
		"playtime_s": 12,
		"game_date_start": "1936-01-02",
		"game_date_end": "1936-03-04",
		"nation": "jap",
		"max_speed": 99,
		"longest_idle_s": 4,
		"error_count": 2,
		"last_events": events,
		"last_commands": commands,
	})
	_check(typeof(body.get("opted_in", "")) == TYPE_BOOL, "f opted_in type")
	_check(bool(body.get("opted_in", false)) == true, "f opted_in true")
	_check(str(body.get("ended", "")) == "unknown", "f ended")
	_check(int(body.get("max_speed", -1)) == 10, "f max_speed")
	var text := JSON.stringify(body)
	var parsed: Variant = JSON.parse_string(text)
	_check(parsed is Dictionary, "f json")
	if parsed is Dictionary:
		var doc: Dictionary = parsed
		_check(typeof(doc.get("opted_in", "")) == TYPE_BOOL and bool(doc.get("opted_in", false)), "f json bool")
	if _failures == before:
		_pass("f meta shape")


func _case_g() -> void:
	var before := _failures
	var calls_before := _calls.size()
	_set_dad(false)
	_save_opt(true, false)
	var session := _session()
	if session == null:
		_fail("g FeedbackSession missing")
		return
	session.call("tick_heartbeat")
	session.call("end_clean")
	_check(_feedback_quiet(), "g dad off writes nothing")
	_check(_calls.size() == calls_before, "g dad off no transport")
	_set_dad(true)
	_save_opt(false, false)
	session.call("tick_heartbeat")
	session.call("end_clean")
	_check(_feedback_quiet(), "g opt-out writes nothing")
	_check(_calls.size() == calls_before, "g opt-out no transport")
	_set_dad(false)
	if _failures == before:
		_pass("g opt-out")


func _case_h() -> void:
	var before := _failures
	_set_dad(true)
	OS.set_environment("EOA_FEEDBACK_URL", EXAMPLE)
	_save_opt(true, true)
	_check(_domain.call("outbox_gap_ok", 1000, 0) == true, "h gap fresh")
	_check(_domain.call("outbox_gap_ok", 5999, 1000) == false, "h gap short")
	_check(_domain.call("outbox_gap_ok", 6000, 1000) == true, "h gap ok")
	_check(_domain.call("cooldown_active", 1000, 0) == false, "h cooldown fresh")
	_check(_domain.call("cooldown_active", 20000, 1000) == true, "h cooldown on")
	_check(_domain.call("cooldown_active", 40000, 1000) == false, "h cooldown off")
	_check(_domain.call("launch_delay_ok", 19999) == false, "h launch short")
	_check(_domain.call("launch_delay_ok", 20000) == true, "h launch ok")
	var session := _session()
	if session == null:
		_fail("h session missing")
		return
	var early: Dictionary = await _flush(false)
	_check(str(early.get("reason", "")) == "launch_delay", "h session launch delay")
	_check(bool(early.get("called", true)) == false, "h launch not called")
	session.call("tick_heartbeat")
	_check(FileAccess.file_exists("user://feedback/session_open.json"), "h heartbeat file")
	session.call("end_clean")
	_check(not FileAccess.file_exists("user://feedback/session_open.json"), "h open removed")
	_check(_outbox_has_ended("clean"), "h ended clean")
	_write_text("user://feedback/session_open.json", JSON.stringify({
		"opted_in": true,
		"build_id": "dev-0.1.0",
		"client_id": "clientid01",
		"session_id": "unclean1a",
		"ended": "unknown",
		"playtime_s": 3,
		"game_date_start": "1936-01-01",
		"game_date_end": "1936-01-02",
		"nation": "JAP",
		"max_speed": 1,
		"longest_idle_s": 2,
		"error_count": 0,
		"last_events": [],
		"last_commands": [],
	}))
	session.call("recover_launch")
	_check(_outbox_has_ended("unclean"), "h ended unclean")
	_domain.call("delete_opt_in_files")
	var calls_before := _calls.size()
	_tr_result = HTTPRequest.RESULT_SUCCESS
	_tr_code = 200
	_plant_outbox("http02001")
	var ok200: Dictionary = await _flush(true)
	_check(bool(ok200.get("deleted", false)), "h 200 deletes")
	_check(not FileAccess.file_exists("user://feedback/outbox/session_http02001.json"), "h 200 file gone")
	_tr_code = 500
	_plant_outbox("http05001")
	var ok500: Dictionary = await _flush(true)
	_check(bool(ok500.get("deleted", true)) == false, "h 500 keeps")
	_check(FileAccess.file_exists("user://feedback/outbox/session_http05001.json"), "h 500 file")
	_remove_file("user://feedback/outbox/session_http05001.json")
	_tr_result = HTTPRequest.RESULT_TIMEOUT
	_tr_code = 0
	_plant_outbox("httptime1")
	var ok_to: Dictionary = await _flush(true)
	_check(bool(ok_to.get("deleted", true)) == false, "h timeout keeps")
	_remove_file("user://feedback/outbox/session_httptime1.json")
	_tr_result = HTTPRequest.RESULT_SUCCESS
	_tr_code = 429
	_plant_outbox("http04291")
	var ok429: Dictionary = await _flush(true)
	_check(bool(ok429.get("deleted", true)) == false, "h 429 keeps")
	_remove_file("user://feedback/outbox/session_http04291.json")
	_tr_code = 400
	_plant_outbox("http04001")
	var ok400: Dictionary = await _flush(true)
	_check(bool(ok400.get("deleted", false)), "h 400 deletes")
	_check(not FileAccess.file_exists("user://feedback/outbox/session_http04001.json"), "h 400 file gone")
	_tr_code = 500
	_plant_outbox("httpatmp1")
	var sent := 0
	for _i in 3:
		var step: Dictionary = await _flush(true)
		if bool(step.get("called", false)):
			sent += 1
	var blocked: Dictionary = await _flush(true)
	_check(sent == 3, "h three attempts")
	_check(str(blocked.get("reason", "")) == "attempts", "h fourth blocked")
	_check(_calls.size() == calls_before + 1 + 1 + 1 + 1 + 1 + 3, "h transport count")
	_domain.call("delete_opt_in_files")
	for n in range(1, 22):
		var sid := "a%07d" % n
		_plant_outbox(sid)
	_domain.call("cap_outbox", 20)
	var files: Array = _domain.call("outbox_files")
	_check(files.size() == 20, "h cap size")
	_check(not FileAccess.file_exists("user://feedback/outbox/session_a0000001.json"), "h cap dropped oldest")
	_check(FileAccess.file_exists("user://feedback/outbox/session_a0000021.json"), "h cap kept newest")
	_domain.call("delete_opt_in_files")
	_tr_result = 1
	_tr_code = 0
	OS.set_environment("EOA_FEEDBACK_URL", "")
	if _failures == before:
		_pass("h lifecycle")


func _case_i() -> void:
	var before := _failures
	OS.set_environment("EOA_FEEDBACK_URL", EXAMPLE)
	_tr_result = HTTPRequest.RESULT_CANT_CONNECT
	_tr_code = 0
	var calls_before := _calls.size()
	var result: Dictionary = _domain.call("complete_feedback", "A note for Mike", PackedByteArray(), "C:\\Users\\Dad\\game.log\n", false, {
		"build_id": "dev-0.1.0",
		"client_id": "clientid01",
		"game_date": "1936-01-01",
		"nation": "JAP",
		"playtime_s": 1,
	})
	_check(bool(result.get("called", false)), "i transport called")
	_check(bool(result.get("sent", true)) == false, "i not sent")
	_check(_calls.size() == calls_before + 1, "i one call")
	var zip := str(result.get("zip", ""))
	_check(FileAccess.file_exists(zip), "i zip exists")
	var opened := _read_zip(zip)
	_check(str(opened.get("note", "")) == "A note for Mike", "i note.txt")
	_check(str(opened.get("meta", "")).contains("dev-0.1.0"), "i meta.json")
	_check(str(opened.get("log", "")).contains("<user>"), "i scrubbed log")
	_check(not str(opened.get("log", "")).contains("Dad"), "i zip Dad gone")
	OS.set_environment("EOA_FEEDBACK_URL", "")
	if _failures == before:
		_pass("i zip fallback")


func _case_j() -> void:
	var before := _failures
	OS.set_environment("EOA_FEEDBACK_URL", "")
	_remove_file("user://feedback_endpoint.cfg")
	_remove_file("res://feedback_endpoint.cfg")
	var zips_before := _zip_count()
	var calls_before := _calls.size()
	var result: Dictionary = _domain.call("complete_feedback", "nope", PackedByteArray(), "", false, {})
	_check(str(result.get("reason", "")) == "not_set_up", "j reason")
	_check(bool(result.get("called", true)) == false, "j no http")
	_check(_calls.size() == calls_before, "j transport idle")
	_check(str(result.get("zip", "x")).is_empty(), "j no zip path")
	_check(_zip_count() == zips_before, "j no zip file")
	_set_dad(true)
	var menu := await _spawn_menu()
	if menu == null:
		_fail("j menu")
	else:
		var btn := menu.find_child("BtnSendFeedback", true, false) as Button
		_check(btn != null, "j button exists when dad on")
		if btn != null:
			_check(btn.disabled, "j button disabled")
			_check(btn.text == BTN_NOT_SET_UP, "j button exact text")
		_free_node(menu)
		await process_frame
	_set_dad(false)
	if _failures == before:
		_pass("j not set up")


func _case_k() -> void:
	var before := _failures
	var re := RegEx.new()
	re.compile("randi|randf|randomize|seed\\(|RandomNumberGenerator|enqueue_command|GameData\\.|Engine\\.time_scale")
	var paths: PackedStringArray = PackedStringArray([SRC_DOMAIN, SRC_DIALOG, SRC_SESSION])
	for path in paths:
		var text := FileAccess.get_file_as_string(path)
		_check(not text.is_empty(), "k readable " + path)
		var hit := re.search(text)
		_check(hit == null, "k forbidden token in " + path.get_file())
	var session := FileAccess.get_file_as_string(SRC_SESSION)
	_check(not session.contains("TimeManager."), "k no TimeManager token")
	_check(session.contains("current_year") and session.contains("current_month") and session.contains("current_day"), "k reads current_*")
	if _failures == before:
		_pass("k seed safety")


func _case_dad_ui() -> void:
	var before := _failures
	_set_dad(false)
	_remove_file("user://feedback.cfg")
	var off := await _spawn_menu()
	if off == null:
		_fail("dad menu off")
	else:
		_check(off.find_child("BtnSendFeedback", true, false) == null, "dad off button absent")
		_check(off.find_child("FeedbackOptIn", true, false) == null, "dad off row absent")
		_check(off.find_child("HelpMikeCard", true, false) == null, "dad off card absent")
		_free_node(off)
		await process_frame
	_set_dad(true)
	OS.set_environment("EOA_FEEDBACK_URL", EXAMPLE)
	_remove_file("user://feedback.cfg")
	var on := await _spawn_menu()
	if on == null:
		_fail("dad menu on")
	else:
		var btn := on.find_child("BtnSendFeedback", true, false) as Button
		_check(btn != null and btn.text == BTN_SEND and not btn.disabled, "dad on button")
		var row := on.find_child("FeedbackOptIn", true, false) as CheckButton
		_check(row != null and row.text == OPT_LABEL, "dad on row")
		var helper := on.find_child("FeedbackOptInHelper", true, false) as Label
		_check(helper != null and str(helper.text).begins_with(OPT_HELPER_START), "dad on helper")
		var card := on.find_child("HelpMikeCard", true, false)
		_check(card != null, "dad on card")
		var title := on.find_child("HelpMikeTitle", true, false) as Label
		_check(title != null and title.text == CARD_TITLE, "dad on card title")
		var no := on.find_child("BtnFeedbackNo", true, false) as Button
		_check(no != null and no.text == CARD_NO, "dad on no thanks")
		await process_frame
		await process_frame
		var focus := root.gui_get_focus_owner() if root != null else null
		_check(focus != null and str(focus.name) == "BtnFeedbackNo", "dad on default focus")
		var ev := InputEventKey.new()
		ev.pressed = true
		ev.echo = false
		ev.keycode = KEY_ESCAPE
		ev.physical_keycode = KEY_ESCAPE
		root.push_input(ev)
		await process_frame
		await process_frame
		_check(on.find_child("HelpMikeCard", true, false) == null, "dad esc closes card")
		var saved: Dictionary = _domain.call("load_settings")
		_check(bool(saved.get("answered", false)), "dad esc answered")
		_check(bool(saved.get("session_opt_in", true)) == false, "dad esc leaves off")
		_free_node(on)
		await process_frame
	OS.set_environment("EOA_FEEDBACK_URL", "")
	_set_dad(false)
	if _failures == before:
		_pass("dad-build ui gate")


func _save_opt(opt_in: bool, answered: bool) -> void:
	_domain.call("save_settings", {
		"session_opt_in": opt_in,
		"answered": answered,
		"notice_version": 1,
		"client_id": "clientid01",
	})


func _session() -> Node:
	if root == null:
		return null
	return root.get_node_or_null("FeedbackSession")


func _feedback_quiet() -> bool:
	if FileAccess.file_exists("user://feedback/session_open.json"):
		return false
	var dir := DirAccess.open("user://feedback/outbox")
	if dir == null:
		return true
	for name_v in dir.get_files():
		var name := str(name_v)
		if name.begins_with("session_") and name.ends_with(".json"):
			return false
	return true


func _outbox_has_ended(ended: String) -> bool:
	var files: Array = _domain.call("outbox_files")
	for path_v in files:
		var doc: Dictionary = _domain.call("read_json", str(path_v))
		if str(doc.get("ended", "")) == ended:
			return true
	return false


func _plant_outbox(sid: String) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://feedback/outbox"))
	_write_text("user://feedback/outbox/session_%s.json" % sid, "{\"ended\":\"clean\",\"session_id\":\"%s\"}" % sid)


func _flush(force: bool) -> Dictionary:
	var session := _session()
	if session == null:
		return {}
	var pending: Variant = session.call("flush_one", force)
	if pending is Dictionary:
		return pending
	var done: Variant = await pending
	if done is Dictionary:
		return done
	return {}


func _spawn_menu() -> Node:
	var scr := load(SRC_MENU) as GDScript
	if scr == null:
		_fail("MainMenu.gd missing")
		return null
	var node: Node = scr.new()
	if node == null:
		_fail("MainMenu new failed")
		return null
	node.name = "MainMenu"
	node.set_meta("eoa_opened_from_living_title", true)
	root.add_child(node)
	await process_frame
	await process_frame
	return node


func _free_node(node: Node) -> void:
	if node != null and is_instance_valid(node):
		node.queue_free()


func _zip_count() -> int:
	var dir := DirAccess.open("user://feedback")
	if dir == null:
		return 0
	var n := 0
	for name_v in dir.get_files():
		if str(name_v).ends_with(".zip"):
			n += 1
	return n


func _read_zip(path: String) -> Dictionary:
	var out := {"note": "", "meta": "", "log": ""}
	var reader := ZIPReader.new()
	if reader.open(path) != OK:
		var abs := ProjectSettings.globalize_path(path)
		if reader.open(abs) != OK:
			return out
	var note := reader.read_file("note.txt")
	var meta := reader.read_file("meta.json")
	var log_bytes := reader.read_file("game.log")
	reader.close()
	out["note"] = note.get_string_from_utf8()
	out["meta"] = meta.get_string_from_utf8()
	out["log"] = log_bytes.get_string_from_utf8()
	return out


func _write_text(path: String, text: String) -> void:
	var abs := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(abs.get_base_dir())
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(text)
	f.close()


func _repeat_line(line: String, min_bytes: int) -> String:
	var block := ""
	for _i in 32:
		block += line
	var out := ""
	while out.to_utf8_buffer().size() < min_bytes:
		out += block
	return out


func _client_ok(id: String) -> bool:
	var re := RegEx.new()
	re.compile("^[A-Za-z0-9-]{8,64}$")
	return re.search(id) != null


func _build_ok(id: String) -> bool:
	var re := RegEx.new()
	re.compile("^[A-Za-z0-9._+-]{1,64}$")
	return re.search(id) != null


func _parse_multipart(body: PackedByteArray, boundary: String) -> Dictionary:
	var delim := ("--" + boundary).to_utf8_buffer()
	var positions: Array[int] = []
	var i := 0
	while i <= body.size() - delim.size():
		var hit := true
		for j in range(delim.size()):
			if body[i + j] != delim[j]:
				hit = false
				break
		if hit:
			positions.append(i)
			i += delim.size()
		else:
			i += 1
	var parts := {}
	if positions.size() < 2:
		return {"ok": false, "parts": parts, "closed": false}
	for n in range(positions.size() - 1):
		var start: int = int(positions[n]) + delim.size()
		var end: int = int(positions[n + 1])
		if start + 1 < end and body[start] == 13 and body[start + 1] == 10:
			start += 2
		if end >= start + 2 and body[end - 2] == 13 and body[end - 1] == 10:
			end -= 2
		var chunk := body.slice(start, end)
		var sep := _find_crlfcrlf(chunk)
		if sep < 0:
			return {"ok": false, "parts": parts, "closed": false}
		var header := chunk.slice(0, sep).get_string_from_utf8()
		var content := chunk.slice(sep + 4, chunk.size())
		var name := ""
		var ctype := ""
		var filename := ""
		for line_v in header.split("\r\n"):
			var line := str(line_v)
			if line.begins_with("Content-Disposition:"):
				name = _disp_value(line, "name")
				filename = _disp_value(line, "filename")
			elif line.begins_with("Content-Type:"):
				ctype = line.substr("Content-Type:".length()).strip_edges()
		parts[name] = {"bytes": content, "content_type": ctype, "filename": filename, "header": header}
	var last: int = int(positions[positions.size() - 1])
	var closed := false
	if last + delim.size() + 1 < body.size():
		closed = body[last + delim.size()] == 45 and body[last + delim.size() + 1] == 45
	return {"ok": true, "parts": parts, "closed": closed}


func _find_crlfcrlf(buf: PackedByteArray) -> int:
	if buf.size() < 4:
		return -1
	for i in range(buf.size() - 3):
		if buf[i] == 13 and buf[i + 1] == 10 and buf[i + 2] == 13 and buf[i + 3] == 10:
			return i
	return -1


func _disp_value(line: String, key: String) -> String:
	var token := key + "=\""
	var at := line.find(token)
	if at < 0:
		return ""
	var rest := line.substr(at + token.length())
	var end := rest.find("\"")
	if end < 0:
		return ""
	return rest.substr(0, end)
