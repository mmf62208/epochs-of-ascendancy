# scripts/core/FeedbackDomain.gd
## Send-feedback and opt-in session summary. Pure helpers: no scene tree, no world writes.
## IDs come from Crypto (OS CSPRNG), never the sim RNG.
class_name FeedbackDomain
extends RefCounted

const CFG_PATH := "user://feedback.cfg"
const CFG_SECTION := "feedback"
const ENDPOINT_USER := "user://feedback_endpoint.cfg"
const ENDPOINT_RES := "res://feedback_endpoint.cfg"
const OPEN_PATH := "user://feedback/session_open.json"
const OUTBOX_DIR := "user://feedback/outbox"
const FEEDBACK_DIR := "user://feedback"
const NOTICE_VERSION := 1
const NOTE_MAX := 4000
const META_MAX := 16384
const SESSION_MAX := 32768
const SCREEN_MAX_W := 960
const SCREEN_TARGET := 409600
const SCREEN_HARD := 1048576
const LOG_MAX := 262144
const PLAYTIME_MAX := 604800
const OUTBOX_CAP := 20
const COOLDOWN_MS := 30000
const OUTBOX_GAP_MS := 5000
const LAUNCH_DELAY_MS := 20000
const ATTEMPTS_PER_LAUNCH := 3

const BTN_SEND := "Send Feedback…"
const BTN_NOT_SET_UP := "Feedback not set up in this build"
const TITLE := "Send feedback to Mike"
const PROMPT := "Tell Mike what happened, what confused you, or what you would like to see."
const CHECK_SHOT := "Include a picture of the game screen"
const CHECK_LOG := "Include the game's log file"
const EXPLAIN := "When you press Send, an email goes to Mike with your note, plus the items you ticked. The log is a text file the game keeps about what it was doing. It does not include your name or email address."
const EVENTS_LINE := "The email also says which buttons you used last and which orders you gave last. It does not include anything you type except this note."
const BTN_SEND_GO := "Send"
const BTN_CANCEL := "Cancel"
const STATUS_SENDING := "Sending…"
const STATUS_OK := "Thank you! Mike got your message."
const STATUS_FAIL := "Could not send right now (maybe no internet). Your feedback was saved on this computer so you can send it to Mike later."
const STATUS_NEED := "Write a note or tick a box first."
const STATUS_NO_SHOT := "screenshot unavailable"
const STATUS_SHOT_BIG := "The picture was too big to send, so it was left out."
const STATUS_NO_LOG := "The game log could not be read."
const OPT_LABEL := "Send Mike a short play report after I finish playing"
const OPT_HELPER := "This is optional and OFF unless you turn it on. If you turn it on, when you quit the game it sends Mike a short report by email. The report says how long you played, which game dates you reached, which buttons you used last, how long you went without touching the game, and whether the game closed by itself unexpectedly. It never includes your name, your email, your files, or anything you type. You can turn it off at any time."
const CARD_TITLE := "Help Mike improve the game?"
const CARD_YES := "Yes, send reports"
const CARD_NO := "No thanks"
const BTN_OPEN_FOLDER := "Open folder"

static var _transport: Callable = Callable()


static func set_transport(fn: Callable) -> void:
	_transport = fn


static func clear_transport() -> void:
	_transport = Callable()


static func endpoint() -> String:
	var env := OS.get_environment("EOA_FEEDBACK_URL").strip_edges()
	if not env.is_empty():
		return normalize_url(env)
	var user_url := _cfg_value(ENDPOINT_USER, "url")
	if not user_url.is_empty():
		return normalize_url(user_url)
	var res_url := _cfg_value(ENDPOINT_RES, "url")
	if not res_url.is_empty():
		return normalize_url(res_url)
	return ""


static func button_state() -> Dictionary:
	if endpoint().is_empty():
		return {"enabled": false, "text": BTN_NOT_SET_UP, "reason": "not_set_up"}
	return {"enabled": true, "text": BTN_SEND, "reason": ""}


static func normalize_url(raw: String) -> String:
	var s := raw.strip_edges()
	while s.ends_with("/"):
		s = s.substr(0, s.length() - 1)
	if s.is_empty():
		return ""
	var lower := s.to_lower()
	if lower.begins_with("https://"):
		var rest := s.substr(8)
		if rest.is_empty() or rest.begins_with("/") or rest.contains(" ") or rest.contains("\\"):
			return ""
		return s
	if lower.begins_with("http://") and _local_http_host(s):
		return s
	return ""


static func build_id() -> String:
	var from_user := _cfg_value(ENDPOINT_USER, "build_id")
	if _build_id_ok(from_user):
		return from_user
	var from_res := _cfg_value(ENDPOINT_RES, "build_id")
	if _build_id_ok(from_res):
		return from_res
	var ver := str(ProjectSettings.get_setting("application/config/version", "0.1.0")).strip_edges()
	var id := "dev-" + ver
	if _build_id_ok(id):
		return id
	return "dev"


static func default_settings() -> Dictionary:
	return {
		"session_opt_in": false,
		"answered": false,
		"notice_version": NOTICE_VERSION,
		"client_id": "",
	}


static func load_settings() -> Dictionary:
	var out := default_settings()
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return out
	if not cfg.has_section(CFG_SECTION):
		return out
	out["session_opt_in"] = bool(cfg.get_value(CFG_SECTION, "session_opt_in", false))
	out["answered"] = bool(cfg.get_value(CFG_SECTION, "answered", false))
	out["notice_version"] = int(cfg.get_value(CFG_SECTION, "notice_version", NOTICE_VERSION))
	out["client_id"] = str(cfg.get_value(CFG_SECTION, "client_id", ""))
	return out


static func save_settings(settings: Dictionary) -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG_PATH)
	cfg.set_value(CFG_SECTION, "session_opt_in", bool(settings.get("session_opt_in", false)))
	cfg.set_value(CFG_SECTION, "answered", bool(settings.get("answered", false)))
	cfg.set_value(CFG_SECTION, "notice_version", int(settings.get("notice_version", NOTICE_VERSION)))
	cfg.set_value(CFG_SECTION, "client_id", str(settings.get("client_id", "")))
	cfg.save(CFG_PATH)


static func ensure_client_id(settings: Dictionary) -> Dictionary:
	var out: Dictionary = settings.duplicate(true)
	var cid := str(out.get("client_id", ""))
	if not _client_id_ok(cid):
		out["client_id"] = new_id()
	if int(out.get("notice_version", 0)) <= 0:
		out["notice_version"] = NOTICE_VERSION
	return out


static func opted_in() -> bool:
	return bool(load_settings().get("session_opt_in", false))


static func new_id() -> String:
	return _crypto_bytes(16).hex_encode()


static func new_boundary() -> String:
	return "eoa" + _crypto_bytes(8).hex_encode()


static func build_multipart(parts: Array, boundary: String) -> PackedByteArray:
	var out := PackedByteArray()
	var crlf := "\r\n".to_utf8_buffer()
	for part_v in parts:
		if not (part_v is Dictionary):
			continue
		var part: Dictionary = part_v
		var name := str(part.get("name", ""))
		out.append_array(("--" + boundary).to_utf8_buffer())
		out.append_array(crlf)
		if part.has("filename"):
			var filename := str(part.get("filename", "file.bin"))
			var ctype := str(part.get("content_type", "application/octet-stream"))
			var head := "Content-Disposition: form-data; name=\"%s\"; filename=\"%s\"\r\nContent-Type: %s\r\n\r\n" % [name, filename, ctype]
			out.append_array(head.to_utf8_buffer())
			var bytes: PackedByteArray = part.get("bytes", PackedByteArray())
			out.append_array(bytes)
		else:
			var head_text := "Content-Disposition: form-data; name=\"%s\"\r\n\r\n" % name
			out.append_array(head_text.to_utf8_buffer())
			out.append_array(str(part.get("text", "")).to_utf8_buffer())
		out.append_array(crlf)
	out.append_array(("--" + boundary + "--").to_utf8_buffer())
	out.append_array(crlf)
	return out


static func read_log_tail(path: String, max_bytes: int = LOG_MAX) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {"ok": false}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false}
	var length := int(f.get_length())
	var cap := maxi(1, max_bytes)
	var start := maxi(0, length - cap)
	var truncated := start > 0
	f.seek(start)
	var raw := f.get_buffer(length - start)
	f.close()
	var text := raw.get_string_from_utf8()
	if truncated:
		var nl := text.find("\n")
		if nl >= 0:
			text = text.substr(nl + 1)
		else:
			text = ""
	while text.to_utf8_buffer().size() > cap:
		truncated = true
		var nl2 := text.find("\n")
		if nl2 < 0:
			var buf := text.to_utf8_buffer()
			if buf.size() > cap:
				buf = buf.slice(buf.size() - cap, buf.size())
			text = buf.get_string_from_utf8()
			var nl3 := text.find("\n")
			if nl3 >= 0:
				text = text.substr(nl3 + 1)
			else:
				text = ""
			break
		text = text.substr(nl2 + 1)
	return {"ok": true, "text": text, "truncated": truncated}


static func scrub_text(text: String) -> String:
	var out := text
	var names: Array[String] = []
	var user := OS.get_environment("USER")
	var username := OS.get_environment("USERNAME")
	if user.length() >= 3:
		names.append(user)
	if username.length() >= 3 and username != user:
		names.append(username)
	var seg := _user_segment(OS.get_user_data_dir())
	if not seg.is_empty() and seg != "<user>" and not names.has(seg):
		names.append(seg)
	for name_v in names:
		var name := str(name_v)
		if name.is_empty() or name == "<user>":
			continue
		if name.length() < 3 and name != seg:
			continue
		out = out.replace(name, "<user>")
	return _scrub_paths(out)


static func count_error_lines(text: String) -> int:
	var n := 0
	var lines := text.split("\n")
	for line_v in lines:
		var line := str(line_v)
		if line.contains("SCRIPT ERROR") or line.contains("ERROR:"):
			n += 1
	return n


static func encode_screenshot(img: Image) -> Dictionary:
	if img == null or img.is_empty():
		return {"ok": false, "bytes": PackedByteArray(), "dropped": false, "reason": STATUS_NO_SHOT, "byte_size": 0, "width": 0}
	var work := img.duplicate() as Image
	work.convert(Image.FORMAT_RGB8)
	var w: int = work.get_width()
	var h: int = work.get_height()
	if w > SCREEN_MAX_W and w > 0:
		var nh := int(round(float(SCREEN_MAX_W) * float(h) / float(w)))
		if nh < 1:
			nh = 1
		work.resize(SCREEN_MAX_W, nh, Image.INTERPOLATE_LANCZOS)
	var qualities: Array[float] = [0.7, 0.5, 0.35]
	var jpg := PackedByteArray()
	var used := 0.7
	for q in qualities:
		used = float(q)
		jpg = work.save_jpg_to_buffer(used)
		if jpg.size() <= SCREEN_TARGET:
			break
	if jpg.size() > SCREEN_HARD:
		return {
			"ok": false,
			"bytes": PackedByteArray(),
			"dropped": true,
			"reason": STATUS_SHOT_BIG,
			"byte_size": jpg.size(),
			"width": work.get_width(),
			"quality": used,
		}
	return {
		"ok": true,
		"bytes": jpg,
		"dropped": false,
		"reason": "",
		"byte_size": jpg.size(),
		"width": work.get_width(),
		"quality": used,
	}


static func feedback_meta(src: Dictionary) -> Dictionary:
	return {
		"build_id": _clamp_build(str(src.get("build_id", build_id()))),
		"client_id": _clamp_client(str(src.get("client_id", ""))),
		"game_date": clamp_date(str(src.get("game_date", "1936-01-01"))),
		"nation": _clamp_len(str(src.get("nation", "")).strip_edges().to_upper(), 8),
		"os": _clamp_len(str(src.get("os", OS.get_name())), 64),
		"playtime_s": clampi(int(src.get("playtime_s", 0)), 0, PLAYTIME_MAX),
		"last_events": _clamp_list(src.get("last_events", []), 10, 120),
		"last_commands": _clamp_list(src.get("last_commands", []), 5, 120),
	}


static func session_body(src: Dictionary) -> Dictionary:
	var ended := str(src.get("ended", "unknown"))
	if ended != "clean" and ended != "unclean" and ended != "unknown":
		ended = "unknown"
	var body := {
		"opted_in": true,
		"build_id": _clamp_build(str(src.get("build_id", build_id()))),
		"client_id": _clamp_client(str(src.get("client_id", ""))),
		"session_id": _clamp_client(str(src.get("session_id", ""))),
		"ended": ended,
		"playtime_s": clampi(int(src.get("playtime_s", 0)), 0, PLAYTIME_MAX),
		"game_date_start": clamp_date(str(src.get("game_date_start", src.get("game_date", "1936-01-01")))),
		"game_date_end": clamp_date(str(src.get("game_date_end", src.get("game_date", "1936-01-01")))),
		"nation": _clamp_len(str(src.get("nation", "")).strip_edges().to_upper(), 8),
		"max_speed": clampi(int(src.get("max_speed", 0)), 0, 10),
		"longest_idle_s": maxi(0, int(src.get("longest_idle_s", 0))),
		"error_count": maxi(0, int(src.get("error_count", 0))),
		"last_events": _clamp_list(src.get("last_events", []), 10, 120),
		"last_commands": _clamp_list(src.get("last_commands", []), 5, 120),
	}
	body["opted_in"] = true
	return body


static func clamp_date(raw: String) -> String:
	var s := raw.strip_edges()
	if s.length() >= 10:
		s = s.substr(0, 10)
	var re := RegEx.new()
	re.compile("^\\d{4}-\\d{2}-\\d{2}$")
	if re.search(s) == null:
		return "1936-01-01"
	return s


static func cooldown_active(now_ms: int, last_ms: int) -> bool:
	if last_ms <= 0:
		return false
	return now_ms - last_ms < COOLDOWN_MS


static func outbox_gap_ok(now_ms: int, last_ms: int) -> bool:
	if last_ms <= 0:
		return true
	return now_ms - last_ms >= OUTBOX_GAP_MS


static func launch_delay_ok(elapsed_ms: int) -> bool:
	return elapsed_ms >= LAUNCH_DELAY_MS


static func response_accepted(routed: Dictionary) -> bool:
	return int(routed.get("result", 1)) == HTTPRequest.RESULT_SUCCESS and int(routed.get("code", 0)) == 200


static func should_drop_outbox(routed: Dictionary) -> bool:
	var result := int(routed.get("result", 1))
	var code := int(routed.get("code", 0))
	if result != HTTPRequest.RESULT_SUCCESS:
		return false
	if code == 200:
		return true
	if code == 429:
		return false
	if code >= 400 and code < 500:
		return true
	return false


static func take_transport(kind: String, url: String, headers: PackedStringArray, body: PackedByteArray) -> Dictionary:
	if not _transport.is_valid():
		return {"use_http": true, "result": 0, "code": 0}
	var got: Variant = _transport.call(kind, url, headers, body)
	if got is Dictionary:
		var out: Dictionary = got
		out["use_http"] = false
		return out
	return {"use_http": false, "result": 1, "code": 0}


static func complete_feedback(note: String, jpg: PackedByteArray, log_text: String, log_truncated: bool, meta: Dictionary) -> Dictionary:
	var url := endpoint()
	if url.is_empty():
		return {"sent": false, "reason": "not_set_up", "zip": "", "called": false}
	var note_s := note
	if note_s.length() > NOTE_MAX:
		note_s = note_s.substr(0, NOTE_MAX)
	var clean_log := scrub_text(log_text)
	var meta_dict := feedback_meta(meta)
	var meta_json := JSON.stringify(meta_dict)
	if meta_json.to_utf8_buffer().size() > META_MAX:
		meta_dict["last_events"] = []
		meta_dict["last_commands"] = []
		meta_json = JSON.stringify(meta_dict)
	if note_s.is_empty() and jpg.is_empty() and clean_log.is_empty():
		return {"sent": false, "reason": "empty", "zip": "", "called": false}
	var parts: Array = [{"name": "meta", "text": meta_json}]
	if not note_s.is_empty():
		parts.append({"name": "note", "text": note_s})
	if not jpg.is_empty():
		parts.append({
			"name": "screenshot",
			"filename": "screenshot.jpg",
			"content_type": "image/jpeg",
			"bytes": jpg,
		})
	if not clean_log.is_empty():
		parts.append({
			"name": "log",
			"filename": "game.log",
			"content_type": "text/plain",
			"bytes": clean_log.to_utf8_buffer(),
		})
	if log_truncated and not clean_log.is_empty():
		parts.append({"name": "log_truncated", "text": "1"})
	var boundary := new_boundary()
	var body := build_multipart(parts, boundary)
	var headers := PackedStringArray([
		"Content-Type: multipart/form-data; boundary=%s" % boundary,
		"User-Agent: EOA/%s" % str(meta_dict.get("build_id", build_id())),
	])
	var routed := take_transport("feedback", url + "/feedback", headers, body)
	if bool(routed.get("use_http", false)):
		return {
			"sent": false,
			"use_http": true,
			"url": url + "/feedback",
			"headers": headers,
			"body": body,
			"note": note_s,
			"meta": meta_dict,
			"jpg": jpg,
			"log": clean_log,
			"called": false,
		}
	if response_accepted(routed):
		return {"sent": true, "zip": "", "called": true}
	var zip := save_zip(note_s, meta_dict, jpg, clean_log)
	return {"sent": false, "zip": zip, "called": true, "code": int(routed.get("code", 0))}


static func save_zip(note: String, meta: Dictionary, jpg: PackedByteArray, log_text: String) -> String:
	ensure_dir(FEEDBACK_DIR)
	var dt := Time.get_datetime_dict_from_system()
	var stamp := "%04d%02d%02d_%02d%02d%02d" % [
		int(dt.get("year", 0)),
		int(dt.get("month", 0)),
		int(dt.get("day", 0)),
		int(dt.get("hour", 0)),
		int(dt.get("minute", 0)),
		int(dt.get("second", 0)),
	]
	var path := "%s/feedback_%s.zip" % [FEEDBACK_DIR, stamp]
	if FileAccess.file_exists(path):
		path = "%s/feedback_%s_%d.zip" % [FEEDBACK_DIR, stamp, Time.get_ticks_msec()]
	if not _write_zip(path, note, meta, jpg, log_text):
		return ""
	return path


static func write_open(doc: Dictionary) -> bool:
	if not opted_in():
		return false
	var body := session_body(doc)
	var text := JSON.stringify(body)
	if text.to_utf8_buffer().size() > SESSION_MAX:
		body["last_events"] = []
		body["last_commands"] = []
		text = JSON.stringify(body)
	return write_text_atomic(OPEN_PATH, text)


static func finalize(doc: Dictionary, ended: String) -> String:
	if not opted_in():
		return ""
	var payload: Dictionary = doc.duplicate(true)
	payload["ended"] = ended
	var body := session_body(payload)
	var text := JSON.stringify(body)
	if text.to_utf8_buffer().size() > SESSION_MAX:
		body["last_events"] = []
		body["last_commands"] = []
		text = JSON.stringify(body)
	ensure_dir(OUTBOX_DIR)
	var sid := _safe_id(str(body.get("session_id", "")))
	var path := "%s/session_%s.json" % [OUTBOX_DIR, sid]
	if not write_text_atomic(path, text):
		return ""
	remove_path(OPEN_PATH)
	remove_path(OPEN_PATH + ".tmp")
	cap_outbox(OUTBOX_CAP)
	if ended == "unclean":
		_save_crash_zip(sid)
	return path


static func recover_unclean() -> String:
	if not opted_in():
		return ""
	if not FileAccess.file_exists(OPEN_PATH):
		return ""
	var doc := read_json(OPEN_PATH)
	if doc.is_empty():
		remove_path(OPEN_PATH)
		return ""
	return finalize(doc, "unclean")


static func delete_opt_in_files() -> void:
	remove_path(OPEN_PATH)
	remove_path(OPEN_PATH + ".tmp")
	var dir := DirAccess.open(OUTBOX_DIR)
	if dir == null:
		return
	var names := dir.get_files()
	for name_v in names:
		var name := str(name_v)
		if name.begins_with("session_") and name.ends_with(".json"):
			dir.remove(name)


static func outbox_files() -> Array:
	var dir := DirAccess.open(OUTBOX_DIR)
	var out: Array = []
	if dir == null:
		return out
	var names := dir.get_files()
	for name_v in names:
		var name := str(name_v)
		if name.begins_with("session_") and name.ends_with(".json") and not name.ends_with(".tmp"):
			out.append("%s/%s" % [OUTBOX_DIR, name])
	out.sort_custom(_outbox_older)
	return out


static func cap_outbox(max_n: int = OUTBOX_CAP) -> void:
	var files := outbox_files()
	while files.size() > max_n:
		remove_path(str(files[0]))
		files.remove_at(0)


static func flush_one_outbox() -> Dictionary:
	if not opted_in():
		return {"ok": false, "reason": "opt_out", "called": false}
	var url := endpoint()
	if url.is_empty():
		return {"ok": false, "reason": "not_set_up", "called": false}
	var files := outbox_files()
	if files.is_empty():
		return {"ok": true, "empty": true, "called": false}
	var path := str(files[0])
	var text := FileAccess.get_file_as_string(path)
	if text.to_utf8_buffer().size() > SESSION_MAX:
		text = text.substr(0, SESSION_MAX)
	var headers := PackedStringArray([
		"Content-Type: application/json",
		"User-Agent: EOA/%s" % build_id(),
	])
	var body := text.to_utf8_buffer()
	var routed := take_transport("session", url + "/session", headers, body)
	if bool(routed.get("use_http", false)):
		return {
			"ok": false,
			"use_http": true,
			"path": path,
			"url": url + "/session",
			"headers": headers,
			"body": body,
			"called": false,
		}
	var deleted := false
	if should_drop_outbox(routed):
		remove_path(path)
		deleted = true
	return {
		"ok": response_accepted(routed),
		"deleted": deleted,
		"path": path,
		"code": int(routed.get("code", 0)),
		"result": int(routed.get("result", 1)),
		"called": true,
	}


static func read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var text := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	return {}


static func write_text_atomic(path: String, text: String) -> bool:
	var abs := ProjectSettings.globalize_path(path)
	ensure_dir(abs.get_base_dir())
	var tmp := abs + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return false
	f.store_string(text)
	f.close()
	var base := abs.get_base_dir()
	var dir := DirAccess.open(base)
	if dir == null:
		return false
	var dest_name := abs.get_file()
	if FileAccess.file_exists(abs):
		dir.remove(dest_name)
	return dir.rename(tmp.get_file(), dest_name) == OK


static func ensure_dir(path: String) -> void:
	var abs := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(abs)


static func remove_path(path: String) -> void:
	if path.is_empty():
		return
	var abs := ProjectSettings.globalize_path(path)
	var target := abs if FileAccess.file_exists(abs) else path
	if not FileAccess.file_exists(target):
		return
	var base := ProjectSettings.globalize_path(target).get_base_dir()
	var dir := DirAccess.open(base)
	if dir == null:
		return
	dir.remove(ProjectSettings.globalize_path(target).get_file())


static func _outbox_older(a: String, b: String) -> bool:
	var ta := int(FileAccess.get_modified_time(a))
	var tb := int(FileAccess.get_modified_time(b))
	if ta == tb:
		return a < b
	return ta < tb


static func _write_zip(path: String, note: String, meta: Dictionary, jpg: PackedByteArray, log_text: String) -> bool:
	var packer := ZIPPacker.new()
	if packer.open(path) != OK:
		return false
	_zip_text(packer, "note.txt", note)
	_zip_text(packer, "meta.json", JSON.stringify(meta))
	if not jpg.is_empty():
		_zip_bytes(packer, "screenshot.jpg", jpg)
	if not log_text.is_empty():
		_zip_text(packer, "game.log", log_text)
	packer.close()
	return true


static func _zip_text(packer: ZIPPacker, name: String, text: String) -> void:
	packer.start_file(name)
	packer.write_file(text.to_utf8_buffer())
	packer.close_file()


static func _zip_bytes(packer: ZIPPacker, name: String, bytes: PackedByteArray) -> void:
	packer.start_file(name)
	packer.write_file(bytes)
	packer.close_file()


static func _save_crash_zip(session_id: String) -> void:
	var log_path := newest_rotated_log()
	if log_path.is_empty():
		return
	var tail := read_log_tail(log_path, LOG_MAX)
	if not bool(tail.get("ok", false)):
		return
	var text := scrub_text(str(tail.get("text", "")))
	if text.is_empty():
		return
	ensure_dir(FEEDBACK_DIR)
	var path := "%s/crash_%s.zip" % [FEEDBACK_DIR, _safe_id(session_id)]
	_write_zip(path, "", {"kind": "unclean_log", "session_id": session_id}, PackedByteArray(), text)


static func newest_rotated_log() -> String:
	var dir := DirAccess.open("user://logs")
	if dir == null:
		return ""
	var best := ""
	var best_t := -1
	var names := dir.get_files()
	for name_v in names:
		var name := str(name_v)
		if name == "godot.log" or not name.begins_with("godot") or not name.ends_with(".log"):
			continue
		var full := "user://logs/%s" % name
		var t := int(FileAccess.get_modified_time(full))
		if t >= best_t:
			best_t = t
			best = full
	return best


static func _cfg_value(path: String, key: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var cfg := ConfigFile.new()
	if cfg.load(path) != OK:
		return ""
	if not cfg.has_section(CFG_SECTION):
		return ""
	return str(cfg.get_value(CFG_SECTION, key, "")).strip_edges()


static func _local_http_host(url: String) -> bool:
	var rest := url.substr(7)
	var host := rest
	var slash := rest.find("/")
	if slash >= 0:
		host = rest.substr(0, slash)
	var colon := host.find(":")
	if colon >= 0:
		host = host.substr(0, colon)
	return host == "127.0.0.1" or host == "localhost"


static func _build_id_ok(id: String) -> bool:
	if id.is_empty() or id.length() > 64:
		return false
	var re := RegEx.new()
	if re.compile("^[A-Za-z0-9._+-]{1,64}$") != OK:
		return false
	return re.search(id) != null


static func _client_id_ok(id: String) -> bool:
	if id.length() < 8 or id.length() > 64:
		return false
	var re := RegEx.new()
	if re.compile("^[A-Za-z0-9-]{8,64}$") != OK:
		return false
	return re.search(id) != null


static func _clamp_build(id: String) -> String:
	if _build_id_ok(id):
		return id
	var fallback := build_id()
	if _build_id_ok(fallback):
		return fallback
	return "dev"


static func _clamp_client(id: String) -> String:
	if _client_id_ok(id):
		return id
	return "00000000"


static func _clamp_len(s: String, n: int) -> String:
	if s.length() <= n:
		return s
	return s.substr(0, n)


static func _clamp_list(raw: Variant, max_n: int, max_len: int) -> Array:
	var out: Array = []
	var items: Array = []
	if raw is PackedStringArray:
		var ps: PackedStringArray = raw
		for s in ps:
			items.append(s)
	elif raw is Array:
		items = raw
	var limit := mini(items.size(), max_n)
	for i in range(limit):
		out.append(_clamp_len(str(items[i]), max_len))
	return out


static func _safe_id(id: String) -> String:
	var out := ""
	for i in range(id.length()):
		var c := id.substr(i, 1)
		var ok := (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9") or c == "-"
		if ok:
			out += c
		if out.length() >= 64:
			break
	if out.length() < 8:
		return "sessionid"
	return out


static func _crypto_bytes(n: int) -> PackedByteArray:
	var crypto := Crypto.new()
	return crypto.generate_random_bytes(n)


static func _user_segment(path: String) -> String:
	var norm := path.replace("\\", "/")
	var parts := norm.split("/", false)
	var home_i := parts.find("home")
	if home_i >= 0 and home_i + 1 < parts.size():
		return str(parts[home_i + 1])
	var users_i := parts.find("Users")
	if users_i >= 0 and users_i + 1 < parts.size():
		return str(parts[users_i + 1])
	return ""


static func _scrub_paths(text: String) -> String:
	var out := text
	var win := RegEx.new()
	if win.compile("(?i)([A-Za-z]:[\\\\/]+Users[\\\\/]+)[^\\\\/]+") == OK:
		out = win.sub(out, "$1<user>", true)
	var home := RegEx.new()
	if home.compile("(/home/)[^/]+") == OK:
		out = home.sub(out, "$1<user>", true)
	var users := RegEx.new()
	if users.compile("(/Users/)[^/]+") == OK:
		out = users.sub(out, "$1<user>", true)
	return out
