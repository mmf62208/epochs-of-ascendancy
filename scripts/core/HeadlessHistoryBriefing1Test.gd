extends SceneTree

## M1-B2 history briefing. Domain rules, beat files, caption plate, cfg, no sim write.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessHistoryBriefing1Test.gd

const DOMAIN_SRC := "res://scripts/core/HistoryBriefingDomain.gd"
const PANEL_SRC := "res://scripts/ui/tutorial/HistoryBriefingPanel.gd"
const GUIDE_JSON := "res://data/tutorial/first_session_1936.json"
const BASE_PATH := "res://data/provinces_world_accurate/provinces_base.json"
const OWN_PATH := "res://data/provinces_world_accurate/province_ownership_1936.json"
const MAP_NOTE := "Some 1936 borders (Manchuria, Ethiopia, Istria and Fiume, Malta, Danzig) are being corrected."
const TAGS: PackedStringArray = ["JAP", "ITA", "GER", "ENG"]

var _failures: int = 0
var _domain: GDScript
var _panel_script: GDScript
var _closed_n: int = 0
var _names: Dictionary = {}
var _owners: Dictionary = {}


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessHistoryBriefing1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessHistoryBriefing1Test: ", msg)


func _run() -> void:
	_domain = load(DOMAIN_SRC) as GDScript
	_panel_script = load(PANEL_SRC) as GDScript
	if _domain == null or _panel_script == null:
		_fail("domain or panel script missing")
		_finish()
		return
	_test_should_show()
	_test_beats()
	_test_panel()
	_test_cfg()
	_test_seed_unchanged()
	_test_sources()
	_test_germany_guide()
	await _test_fix1_close_click_guard()
	_test_fix1_replay_clock_order()
	_test_fix1_camera_after_close_lock()
	var jap_v: Variant = _domain.call("load_doc", "JAP")
	if jap_v is Dictionary:
		var hold := _spawn(jap_v)
		_press(hold, "BtnBriefingNext")
		_press(hold, "BtnBriefingNext")
		await process_frame
		_free_panel(hold)
	else:
		await process_frame
	_finish()


func _finish() -> void:
	var ok: bool = _failures == 0
	print("HeadlessHistoryBriefing1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessHistoryBriefing1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _on_panel_closed() -> void:
	_closed_n += 1


func _env_clear() -> void:
	OS.set_environment("EOA_BRIEFING", "")


func _snap(tag: String, year: int) -> Dictionary:
	return {
		"player_tag": tag,
		"start_year": year,
		"loaded_save": false,
		"title_closed": true,
		"world_map_present": true,
		"qa_run": false,
		"headless": false,
		"campaign_end_open": false,
		"show_on_new_campaigns": true,
		"user_has_saves": false,
		"has_saves": false,
	}


func _expect(label: String, snap: Dictionary, want: bool) -> void:
	var got: bool = bool(_domain.call("should_show", snap))
	if got != want:
		_fail("%s got=%s want=%s" % [label, str(got), str(want)])
	else:
		_pass(label)


func _test_should_show() -> void:
	_env_clear()
	for tag in TAGS:
		_expect("show %s 1936" % tag, _snap(tag, 1936), true)
	var veteran: Dictionary = _snap("GER", 1936)
	veteran["user_has_saves"] = true
	veteran["has_saves"] = true
	_expect("veteran with saves still sees briefing", veteran, true)
	_expect("1918 silent", _snap("GER", 1918), false)
	_expect("2026 silent", _snap("ENG", 2026), false)
	var loaded: Dictionary = _snap("GER", 1936)
	loaded["loaded_save"] = true
	_expect("loaded save silent", loaded, false)
	var off: Dictionary = _snap("ITA", 1936)
	off["show_on_new_campaigns"] = false
	_expect("toggle off", off, false)
	var headless: Dictionary = _snap("GER", 1936)
	headless["headless"] = true
	_expect("headless default off", headless, false)
	var qa: Dictionary = _snap("JAP", 1936)
	qa["qa_run"] = true
	_expect("qa default off", qa, false)
	_expect("USA silent", _snap("USA", 1936), false)
	var ended: Dictionary = _snap("GER", 1936)
	ended["campaign_end_open"] = true
	_expect("campaign end silent", ended, false)
	var titled: Dictionary = _snap("GER", 1936)
	titled["title_closed"] = false
	_expect("title open silent", titled, false)
	var nomap: Dictionary = _snap("GER", 1936)
	nomap["world_map_present"] = false
	_expect("no world map silent", nomap, false)
	var bare: Dictionary = _snap("ENG", 1936)
	bare.erase("show_on_new_campaigns")
	_expect("missing cfg section defaults on", bare, true)
	OS.set_environment("EOA_BRIEFING", "0")
	_expect("EOA_BRIEFING=0", _snap("GER", 1936), false)
	OS.set_environment("EOA_BRIEFING", "1")
	var forced: Dictionary = _snap("GER", 1936)
	forced["headless"] = true
	forced["qa_run"] = true
	forced["show_on_new_campaigns"] = false
	_expect("EOA_BRIEFING=1 forces GER", forced, true)
	_expect("EOA_BRIEFING=1 still silent in 1918", _snap("GER", 1918), false)
	var forced_load: Dictionary = _snap("JAP", 1936)
	forced_load["loaded_save"] = true
	_expect("EOA_BRIEFING=1 still silent on load", forced_load, false)
	_expect("EOA_BRIEFING=1 still silent for USA", _snap("USA", 1936), false)
	var forced_end: Dictionary = _snap("ITA", 1936)
	forced_end["campaign_end_open"] = true
	_expect("EOA_BRIEFING=1 still silent at campaign end", forced_end, false)
	_env_clear()


func _load_board() -> bool:
	if not _names.is_empty():
		return true
	var base_v: Variant = JSON.parse_string(FileAccess.get_file_as_string(BASE_PATH))
	var own_v: Variant = JSON.parse_string(FileAccess.get_file_as_string(OWN_PATH))
	if typeof(base_v) != TYPE_DICTIONARY or typeof(own_v) != TYPE_DICTIONARY:
		_fail("1936 board json did not parse")
		return false
	var rows: Variant = (base_v as Dictionary).get("provinces", [])
	if typeof(rows) != TYPE_ARRAY:
		_fail("provinces_base missing provinces")
		return false
	for row_v in rows as Array:
		if typeof(row_v) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = row_v
		var pid := int(row.get("id", 0))
		if pid <= 0:
			continue
		_names[pid] = str(row.get("name", ""))
	var owners_v: Variant = (own_v as Dictionary).get("owners", {})
	if typeof(owners_v) != TYPE_DICTIONARY:
		_fail("ownership json missing owners")
		return false
	for key_v in (owners_v as Dictionary).keys():
		_owners[int(str(key_v))] = str((owners_v as Dictionary)[key_v]).strip_edges().to_upper()
	if _names.size() < 3000:
		_fail("province name index too small (%d)" % _names.size())
		return false
	_pass("1936 board index names=%d owners=%d" % [_names.size(), _owners.size()])
	return true


func _test_beats() -> void:
	if not _load_board():
		return
	var flags := {
		"JAP": [false, true, false, true],
		"ITA": [true, false, false, true],
		"GER": [true, false, false, true],
		"ENG": [false, true, true, true],
	}
	var names := {"JAP": "Japan", "ITA": "Italy", "GER": "Germany", "ENG": "Britain"}
	var people := {"GER": "Hitler", "ITA": "Mussolini", "ENG": "Baldwin"}
	var banned: PackedStringArray = ["swastika", "balkenkreuz", "fasces", "rising-sun"]
	var tag_re := RegEx.new()
	if tag_re.compile("\\b(GER|JAP|ITA|ENG|CHI|MAN|ETH)\\b") != OK:
		_fail("tag regex")
		return
	for tag in TAGS:
		var doc_v: Variant = _domain.call("load_doc", tag)
		if typeof(doc_v) != TYPE_DICTIONARY or (doc_v as Dictionary).is_empty():
			_fail("%s doc missing" % tag)
			continue
		var doc: Dictionary = doc_v
		if str(doc.get("map_note", "")) != MAP_NOTE:
			_fail("%s map_note text" % tag)
		var scenario_v: Variant = doc.get("scenario", {})
		var scenario: Dictionary = scenario_v if scenario_v is Dictionary else {}
		if str(scenario.get("display_name", "")) != str(names[tag]):
			_fail("%s display_name" % tag)
		var beats_v: Variant = doc.get("beats", [])
		if typeof(beats_v) != TYPE_ARRAY or (beats_v as Array).size() != 4:
			_fail("%s beat count" % tag)
			continue
		var beats: Array = beats_v
		var blob := ""
		var want_flags: Array = flags[tag]
		var bi := 0
		for beat_v in beats:
			if typeof(beat_v) != TYPE_DICTIONARY:
				_fail("%s beat %d not a dict" % [tag, bi])
				bi += 1
				continue
			var beat: Dictionary = beat_v
			var bid := str(beat.get("id", "")).strip_edges()
			var caption := str(beat.get("caption", "")).strip_edges()
			var now := str(beat.get("now", "")).strip_edges()
			if bid.is_empty() or caption.is_empty() or now.is_empty():
				_fail("%s beat %d empty copy" % [tag, bi])
			var cam_v: Variant = beat.get("camera", {})
			if typeof(cam_v) != TYPE_DICTIONARY or (cam_v as Dictionary).is_empty():
				_fail("%s beat %d camera" % [tag, bi])
			var fx_v: Variant = beat.get("fx", [])
			if typeof(fx_v) != TYPE_ARRAY or (fx_v as Array).is_empty():
				_fail("%s beat %d fx" % [tag, bi])
			var flagged: bool = bool(beat.get("map_note", false))
			var want_flag: bool = bool(want_flags[bi])
			if flagged != want_flag:
				_fail("%s beat %d map_note flag got=%s" % [tag, bi, str(flagged)])
			if bi == 3 and not flagged:
				_fail("%s last beat missing map_note" % tag)
			blob += caption + "\n" + now + "\n"
			var facing := caption + "\n" + now
			var low := facing.to_lower()
			for word in banned:
				if low.find(word) >= 0:
					_fail("%s beat %d banned term %s" % [tag, bi, word])
			if tag_re.search(facing) != null:
				_fail("%s beat %d raw tag in copy" % [tag, bi])
			var claim := low.find("already yours") >= 0 or low.find("provinces are yours") >= 0 or low.find("already german") >= 0 or low.find("already japanese") >= 0 or low.find("already italian") >= 0 or low.find("already british") >= 0
			var chinese := low.find("chinese ownership") >= 0
			_check_refs(tag, bi, beat, claim, chinese)
			bi += 1
		if str(doc.get("map_note", "")).to_lower().find("swastika") >= 0:
			_fail("%s map_note banned" % tag)
		if tag_re.search(str(doc.get("map_note", ""))) != null:
			_fail("%s map_note raw tag" % tag)
		if tag_re.search(str(scenario.get("display_name", ""))) != null:
			_fail("%s display_name raw tag" % tag)
		if people.has(tag) and blob.find(str(people[tag])) < 0:
			_fail("%s missing %s" % [tag, str(people[tag])])
		if tag == "JAP" and blob.find("Hitler") >= 0:
			_fail("Japan copy names Hitler")
		_pass("%s four beats" % tag)


func _check_refs(tag: String, bi: int, beat: Dictionary, claim: bool, chinese: bool) -> void:
	var seen: Array = []
	var cam_v: Variant = beat.get("camera", {})
	if cam_v is Dictionary:
		_take_refs(seen, (cam_v as Dictionary).get("provinces", []))
	var fx_v: Variant = beat.get("fx", [])
	if fx_v is Array:
		for fx_raw in fx_v as Array:
			if typeof(fx_raw) != TYPE_DICTIONARY:
				_fail("%s beat %d fx entry" % [tag, bi])
				continue
			var fx: Dictionary = fx_raw
			var kind := str(fx.get("kind", "")).strip_edges()
			if kind.is_empty():
				_fail("%s beat %d fx kind" % [tag, bi])
			if kind == "fleet":
				continue
			var provs: Variant = fx.get("provinces", [])
			if typeof(provs) != TYPE_ARRAY or (provs as Array).is_empty():
				_fail("%s beat %d fx %s has no provinces" % [tag, bi, kind])
			_take_refs(seen, provs)
	for ref_v in seen:
		var ref: Dictionary = ref_v
		var pid := int(ref.get("id", 0))
		var pname := str(ref.get("name", ""))
		if not _names.has(pid):
			_fail("%s beat %d unresolved id %d" % [tag, bi, pid])
			continue
		if str(_names[pid]) != pname:
			_fail("%s beat %d id %d name %s != %s" % [tag, bi, pid, pname, str(_names[pid])])
		if tag == "ENG" and pid == 710993:
			_fail("Britain references Malta")
		if tag == "ITA" and pid == 900316:
			_fail("Italy references Somaliland 900316")
		var lname := pname.to_lower()
		if tag == "ITA" and (lname.find("istria") >= 0 or lname.find("fiume") >= 0 or lname.find("rijeka") >= 0):
			_fail("Italy references %s" % pname)
		var owner := str(_owners.get(pid, ""))
		if claim and owner != tag:
			_fail("%s beat %d claims %s (%d) but owner is %s" % [tag, bi, pname, pid, owner])
		if chinese and owner != "CHI":
			_fail("%s beat %d Chinese ownership but %s (%d) is %s" % [tag, bi, pname, pid, owner])
		if claim and owner.is_empty():
			_fail("%s beat %d claims unowned %s" % [tag, bi, pname])


func _take_refs(into: Array, raw: Variant) -> void:
	if typeof(raw) != TYPE_ARRAY:
		return
	for row_v in raw as Array:
		if typeof(row_v) == TYPE_DICTIONARY:
			into.append(row_v)


func _test_panel() -> void:
	var doc_v: Variant = _domain.call("load_doc", "GER")
	if typeof(doc_v) != TYPE_DICTIONARY:
		_fail("panel doc")
		return
	var doc: Dictionary = doc_v
	var panel := _spawn(doc)
	if int(panel.call("beat_index")) != 0:
		_fail("beat 1 index")
	else:
		_pass("opens on beat 1")
	var caption := panel.find_child("Caption", true, false) as Label
	var title := panel.find_child("Title", true, false) as Label
	var now_line := panel.find_child("NowLine", true, false) as Label
	if caption == null or title == null or now_line == null:
		_fail("caption plate labels missing")
	else:
		var beat0: Dictionary = (doc.get("beats", []) as Array)[0]
		if caption.text != str(beat0.get("caption", "")):
			_fail("beat 1 caption mismatch")
		elif title.text != "Germany, 1 January 1936":
			_fail("title %s" % title.text)
		elif not now_line.text.begins_with("Now: "):
			_fail("now line")
		elif title.text.find("GER") >= 0:
			_fail("title uses raw tag")
		else:
			_pass("beat 1 copy")
	var auto := panel.find_child("BtnBriefingAuto", true, false) as CheckButton
	if auto == null or auto.button_pressed:
		_fail("auto toggle default")
	else:
		_pass("auto default off")
	_press(panel, "BtnBriefingNext")
	if int(panel.call("beat_index")) != 1:
		_fail("next did not advance")
	else:
		_pass("next advances")
	_press(panel, "BtnBriefingBack")
	if int(panel.call("beat_index")) != 0:
		_fail("back did not return")
	else:
		_pass("back returns")
	if bool(panel.call("handle_key", _key(KEY_SPACE))):
		_fail("space consumed")
	if bool(panel.call("handle_key", _key(KEY_1))):
		_fail("1 consumed")
	if bool(panel.call("handle_key", _key(KEY_2))):
		_fail("2 consumed")
	if bool(panel.call("handle_key", _key(KEY_3))):
		_fail("3 consumed")
	if bool(panel.call("handle_key", _key(KEY_4))):
		_fail("4 consumed")
	if bool(panel.call("handle_key", _key(KEY_S, true))):
		_fail("ctrl+s consumed")
	if int(panel.call("beat_index")) != 0:
		_fail("passthrough keys advanced")
	else:
		_pass("space 1-4 ctrl+s not consumed")
	if not bool(panel.call("handle_key", _key(KEY_ENTER))):
		_fail("enter not consumed")
	elif int(panel.call("beat_index")) != 1:
		_fail("enter did not advance")
	else:
		_pass("enter advances")
	_press(panel, "BtnBriefingBack")
	_closed_n = 0
	_press(panel, "BtnBriefingSkip")
	if _closed_n != 1 or bool(panel.call("is_open")):
		_fail("skip closed=%d open=%s" % [_closed_n, str(panel.call("is_open"))])
	else:
		_pass("skip emits closed once and hides")
	_press(panel, "BtnBriefingSkip")
	if _closed_n != 1:
		_fail("skip emitted again")
	_free_panel(panel)
	panel = _spawn(doc)
	_closed_n = 0
	if not bool(panel.call("handle_key", _key(KEY_ESCAPE))):
		_fail("esc not consumed")
	var confirm := panel.find_child("BriefingConfirm", true, false) as Control
	if confirm == null or not confirm.visible:
		_fail("esc did not open confirm")
	else:
		_pass("esc opens confirm")
	if bool(panel.call("handle_key", _key(KEY_ENTER))):
		if not bool(panel.call("is_open")) or int(panel.call("beat_index")) != 0:
			_fail("enter during confirm changed the beat")
	_press(panel, "BtnBriefingConfirmKeep")
	if confirm == null or confirm.visible or not bool(panel.call("is_open")) or _closed_n != 0:
		_fail("keep going")
	else:
		_pass("keep going leaves it open")
	panel.call("handle_key", _key(KEY_ESCAPE))
	panel.call("handle_key", _key(KEY_ESCAPE))
	if confirm != null and confirm.visible:
		_fail("esc on confirm did not keep going")
	elif not bool(panel.call("is_open")):
		_fail("esc on confirm closed")
	else:
		_pass("esc on confirm keeps going")
	panel.call("handle_key", _key(KEY_ESCAPE))
	_press(panel, "BtnBriefingConfirmSkip")
	if _closed_n != 1 or bool(panel.call("is_open")):
		_fail("confirm skip closed=%d" % _closed_n)
	else:
		_pass("confirm skip emits closed once")
	_free_panel(panel)
	panel = _spawn(doc)
	_closed_n = 0
	_press(panel, "BtnBriefingNext")
	_press(panel, "BtnBriefingNext")
	_press(panel, "BtnBriefingNext")
	if int(panel.call("beat_index")) != 3 or _closed_n != 0:
		_fail("did not reach beat 4")
	var note := panel.find_child("MapNote", true, false) as Label
	if note == null or not note.visible or note.text != MAP_NOTE:
		_fail("last beat map note")
	else:
		_pass("last beat shows map note")
	_press(panel, "BtnBriefingNext")
	if _closed_n != 1 or bool(panel.call("is_open")):
		_fail("finishing beat 4 closed=%d" % _closed_n)
	else:
		_pass("finishing beat 4 emits closed once")
	_free_panel(panel)


func _spawn(doc: Dictionary) -> Node:
	var panel: Node = _panel_script.new()
	panel.name = "HistoryBriefingPanel"
	root.add_child(panel)
	if panel.has_signal("closed"):
		panel.connect("closed", Callable(self, "_on_panel_closed"))
	panel.call("open_document", doc)
	return panel


func _press(panel: Node, node_name: String) -> void:
	var btn := panel.find_child(node_name, true, false) as Button
	if btn == null:
		_fail("missing button %s" % node_name)
		return
	btn.pressed.emit()


# ---- Fix Round 1 (Play MIXED 4252305f) ----

func _mouse(pressed: bool, pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


## Closing click on Next (last stop) / Skip: the button fires on button-down, so
## the overlay must stay up as a blocker until the left button is released.
func _test_fix1_close_click_guard() -> void:
	var doc_v: Variant = _domain.call("load_doc", "ITA")
	if typeof(doc_v) != TYPE_DICTIONARY:
		_fail("fix1 doc")
		return
	var doc: Dictionary = doc_v
	for which in ["skip", "finish"]:
		var panel := _spawn(doc)
		_closed_n = 0
		if which == "finish":
			_press(panel, "BtnBriefingNext")
			_press(panel, "BtnBriefingNext")
			_press(panel, "BtnBriefingNext")
		var btn_name := "BtnBriefingSkip" if which == "skip" else "BtnBriefingNext"
		var btn := panel.find_child(btn_name, true, false) as Button
		var host := panel.find_child("BriefingHost", true, false) as Control
		var ink := panel.find_child("BriefingInk", true, false) as Control
		if btn == null or host == null or ink == null:
			_fail("fix1 %s nodes missing" % which)
			_free_panel(panel)
			continue
		var pos := btn.get_global_rect().get_center()
		_mouse(true, pos)
		var down := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
		btn.pressed.emit()
		var held := bool(panel.call("is_holding_close_release"))
		var host_up := host.visible
		var blocks := ink.mouse_filter == Control.MOUSE_FILTER_STOP and ink.is_visible_in_tree()
		var closed_ok := _closed_n == 1 and not bool(panel.call("is_open"))
		await process_frame
		await process_frame
		var still_up := host.visible and bool(panel.call("is_holding_close_release"))
		_mouse(false, pos)
		await process_frame
		await process_frame
		var released := not host.visible and not bool(panel.call("is_holding_close_release"))
		if not down:
			_fail("fix1 %s could not hold left button in headless" % which)
		elif not (held and host_up and blocks and closed_ok and still_up):
			_fail("fix1 %s closing click not guarded held=%s host=%s blocks=%s closed=%s still=%s" % [which, str(held), str(host_up), str(blocks), str(closed_ok), str(still_up)])
		elif not released:
			_fail("fix1 %s blocker stayed after release" % which)
		elif _closed_n != 1:
			_fail("fix1 %s closed emitted %d" % [which, _closed_n])
		else:
			_pass("fix1 %s click keeps blocker until release, closed once" % which)
		_free_panel(panel)
	# Enter / keyboard close hides at once (no button held).
	var panel2 := _spawn(doc)
	_closed_n = 0
	panel2.call("handle_key", _key(KEY_ESCAPE))
	_press(panel2, "BtnBriefingConfirmSkip")
	var host2 := panel2.find_child("BriefingHost", true, false) as Control
	if _closed_n == 1 and host2 != null and not host2.visible and not bool(panel2.call("is_holding_close_release")):
		_pass("fix1 keyboard skip hides at once")
	else:
		_fail("fix1 keyboard skip hide")
	_free_panel(panel2)
	var guide := FileAccess.get_file_as_string("res://scripts/ui/tutorial/FirstSessionGuide.gd")
	var at := guide.find("func _on_briefing_closed()")
	var body := guide.substr(at, 400) if at >= 0 else ""
	if body.find("_release_map_after_prompt()") >= 0 and body.find("_gate_map_input(false)") < 0:
		_pass("fix1 guide keeps map gated until the closing button is up")
	else:
		_fail("fix1 guide un-gates the map on close without the release guard")


## Replay from Settings must close the menu (which releases its overlay clock
## lock and restores the pre-menu clock) before the guide reads the clock.
func _test_fix1_replay_clock_order() -> void:
	var menu := FileAccess.get_file_as_string("res://scripts/ui/MainMenu.gd")
	var at := menu.find("func _on_replay_briefing()")
	if at < 0:
		_fail("fix1 replay handler missing")
		return
	var body := menu.substr(at, 700)
	var nxt := body.find("\nfunc ", 5)
	if nxt > 0:
		body = body.substr(0, nxt)
	var close_at := body.find("_force_close()")
	var replay_at := body.find('call("replay_briefing")')
	if close_at >= 0 and replay_at > close_at:
		_pass("fix1 replay closes Settings before starting the briefing")
	else:
		_fail("fix1 replay starts while Settings still holds the clock lock")


class _LockedMapStub extends Node2D:
	var _close_camera_locked := true
	var _close_camera_lock_pos := Vector2.ZERO
	var _close_camera_lock_zoom := Vector2.ONE
	var min_zoom := 0.06
	var max_zoom := 8.0
	var fit_calls := 0
	var cam: Camera2D

	func fit_camera_to_bounds(_b: Rect2, _c: Vector2, _f: float = -1.0) -> void:
		fit_calls += 1
		if _close_camera_locked:
			return
		cam.global_position = _c

	## Mimic MapRenderer._reassert_locked_close_camera every frame.
	func reassert() -> void:
		if _close_camera_locked:
			cam.global_position = _close_camera_lock_pos
			cam.zoom = _close_camera_lock_zoom


## After an inspector Close the map camera lock is set; briefing beats must
## still pan, and the lock must hold the new pose rather than snap back.
func _test_fix1_camera_after_close_lock() -> void:
	var mm := root.get_node_or_null("MapManager")
	var doc_v: Variant = _domain.call("load_doc", "ITA")
	if mm == null or typeof(doc_v) != TYPE_DICTIONARY:
		_fail("fix1 camera setup")
		return
	var beats: Array = (doc_v as Dictionary).get("beats", [])
	var ids: Array = []
	for b in beats:
		var cam_d: Dictionary = (b as Dictionary).get("camera", {})
		for r in cam_d.get("provinces", []):
			ids.append(int((r as Dictionary).get("id", 0)))
	if not _fix1_seed_centroids(mm):
		_fail("fix1 camera fixture map")
		return
	var stub := _LockedMapStub.new()
	stub.name = "MapRenderer"
	stub.add_to_group("map_renderer")
	root.add_child(stub)
	var cam := Camera2D.new()
	cam.name = "MapCamera"
	stub.add_child(cam)
	stub.cam = cam
	cam.enabled = true
	cam.make_current()
	var lock_pos := Vector2(1234.0, 567.0)
	cam.global_position = lock_pos
	stub._close_camera_lock_pos = lock_pos
	stub._close_camera_lock_zoom = cam.zoom
	var panel := _spawn(doc_v as Dictionary)
	var seen: Array[Vector2] = [cam.global_position]
	for i in 3:
		_press(panel, "BtnBriefingNext")
		stub.reassert()
		seen.append(cam.global_position)
	var moved := 0
	for i in range(1, seen.size()):
		if seen[i].distance_to(seen[i - 1]) > 1.0:
			moved += 1
	var any_from_lock := false
	for p in seen:
		if p.distance_to(lock_pos) > 1.0:
			any_from_lock = true
	if not any_from_lock:
		_fail("fix1 camera did not move under the Close lock (centroids loaded?) seen=%s" % str(seen))
	elif moved < 3:
		_fail("fix1 camera panned on %d of 3 beat changes under the Close lock seen=%s" % [moved, str(seen)])
	elif not stub._close_camera_locked:
		_fail("fix1 briefing cleared the Close lock")
	else:
		_pass("fix1 replay pans between beats while the inspector-Close lock is set (%d/3)" % moved)
	_free_panel(panel)
	stub.free()


## Small fixture board with distinct centroids for the Italy camera provinces.
func _fix1_seed_centroids(mm: Node) -> bool:
	var prov_scr: Script = load("res://scripts/data/Province.gd") as Script
	var adj_scr: Script = load("res://scripts/data/AdjacencySystem.gd") as Script
	var map_scr: Script = load("res://scripts/data/MapScenarioData.gd") as Script
	if prov_scr == null or adj_scr == null or map_scr == null or not mm.has_method("initialize_from_map_data"):
		return false
	var rows: Array = [
		[710934, Vector2(4600, 1500)],
		[710963, Vector2(4300, 1900)],
		[904206, Vector2(4000, 2600)],
		[901031, Vector2(5200, 3000)],
		[905333, Vector2(5600, 3400)],
		[904287, Vector2(5300, 3200)],
		[904292, Vector2(5250, 3100)],
	]
	var provs: Dictionary = {}
	var geometry: Dictionary = {}
	for row in rows:
		var pid := int(row[0])
		var at: Vector2 = row[1]
		var pr: Object = prov_scr.new()
		pr.set("id", pid)
		pr.set("owner_tag", "ITA")
		pr.set("controller_tag", "ITA")
		pr.set("name", "fix1_%d" % pid)
		pr.set("terrain", "plains")
		pr.set("is_sea", false)
		pr.set("coordinates", at)
		provs[pid] = pr
		geometry[pid] = {"points": PackedVector2Array([
			at + Vector2(-90, -90), at + Vector2(90, -90), at + Vector2(90, 90), at + Vector2(-90, 90)])}
	var countries: Dictionary = {"ITA": {"tag": "ITA", "name": "Italy", "capital_province_id": 0}}
	var map_data: Object = map_scr.new(provs, geometry, adj_scr.new(), countries)
	mm.call("initialize_from_map_data", map_data)
	return (mm.call("get_province_centroid", 710934) as Vector2) != Vector2.ZERO


func _key(code: Key, ctrl: bool = false) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.echo = false
	ev.keycode = code
	ev.physical_keycode = code
	ev.ctrl_pressed = ctrl
	return ev


func _free_panel(panel: Node) -> void:
	if panel != null and is_instance_valid(panel):
		panel.free()


func _test_cfg() -> void:
	var path := "user://first_session.cfg"
	var cfg := ConfigFile.new()
	cfg.set_value("guide", "answered", true)
	cfg.set_value("guide", "enabled", true)
	cfg.set_value("guide", "completed", false)
	cfg.set_value("guide", "version", 3)
	cfg.set_value("guide", "done_steps", PackedStringArray(["welcome"]))
	if cfg.save(path) != OK:
		_fail("cfg save")
		return
	_domain.call("set_enabled", false)
	var mid := ConfigFile.new()
	if mid.load(path) != OK:
		_fail("cfg reload")
		return
	if not _guide_intact(mid) or bool(mid.get_value("briefing", "show_on_new_campaigns", true)):
		_fail("toggle off did not round-trip or guide changed")
	elif bool(_domain.call("is_enabled")):
		_fail("is_enabled after off")
	else:
		_pass("briefing off keeps guide")
	_domain.call("set_enabled", true)
	var end := ConfigFile.new()
	if end.load(path) != OK:
		_fail("cfg reload on")
		return
	if not _guide_intact(end) or not bool(end.get_value("briefing", "show_on_new_campaigns", false)):
		_fail("toggle on did not round-trip or guide changed")
	elif not bool(_domain.call("is_enabled")):
		_fail("is_enabled after on")
	else:
		_pass("briefing on keeps guide")


func _guide_intact(cfg: ConfigFile) -> bool:
	if bool(cfg.get_value("guide", "answered", false)) != true:
		return false
	if bool(cfg.get_value("guide", "enabled", false)) != true:
		return false
	if bool(cfg.get_value("guide", "completed", true)) != false:
		return false
	if int(cfg.get_value("guide", "version", 0)) != 3:
		return false
	var steps_v: Variant = cfg.get_value("guide", "done_steps", [])
	if typeof(steps_v) != TYPE_PACKED_STRING_ARRAY and typeof(steps_v) != TYPE_ARRAY:
		return false
	if not _has_welcome(steps_v):
		return false
	return true


func _has_welcome(steps_v: Variant) -> bool:
	if steps_v is PackedStringArray:
		return (steps_v as PackedStringArray).has("welcome")
	if steps_v is Array:
		return (steps_v as Array).has("welcome")
	return false


func _test_seed_unchanged() -> void:
	var tm := root.get_node_or_null("TimeManager")
	var gd := root.get_node_or_null("GameData")
	if tm == null or gd == null:
		_fail("sim autoloads missing")
		return
	tm.call("set_paused", true)
	var day := int(tm.get("current_day"))
	var month := int(tm.get("current_month"))
	var year := int(tm.get("current_year"))
	var paused: bool = bool(tm.call("is_paused"))
	var speed := float(tm.get("time_scale"))
	var blob_v: Variant = gd.call("get_save_data")
	if typeof(blob_v) != TYPE_DICTIONARY:
		_fail("save blob")
		return
	var h1 := str(SaveStateHash.state_hash(blob_v))
	var blob2_v: Variant = gd.call("get_save_data")
	var h2 := str(SaveStateHash.state_hash(blob2_v))
	if h1 != h2:
		_fail("baseline state_hash unstable")
		return
	var doc_v: Variant = _domain.call("load_doc", "GER")
	var panel := _spawn(doc_v as Dictionary)
	_press(panel, "BtnBriefingNext")
	_press(panel, "BtnBriefingSkip")
	var blob3_v: Variant = gd.call("get_save_data")
	var h3 := str(SaveStateHash.state_hash(blob3_v))
	var same_clock := int(tm.get("current_day")) == day and int(tm.get("current_month")) == month and int(tm.get("current_year")) == year and bool(tm.call("is_paused")) == paused and is_equal_approx(float(tm.get("time_scale")), speed)
	if h3 != h1:
		_fail("state_hash changed")
	elif not same_clock:
		_fail("clock changed day=%s paused=%s speed=%s" % [str(tm.get("current_day")), str(tm.call("is_paused")), str(tm.get("time_scale"))])
	else:
		_pass("state_hash and clock unchanged")
	print("HeadlessHistoryBriefing1Test: state_hash=", h1)
	_free_panel(panel)


func _test_sources() -> void:
	var needles: PackedStringArray = [
		"rand" + "f",
		"rand" + "i",
		"random" + "ize",
		"Random" + "Number" + "Generator",
	]
	var paths: PackedStringArray = [DOMAIN_SRC, PANEL_SRC]
	for path in paths:
		var text := FileAccess.get_file_as_string(path)
		if text.is_empty():
			_fail("empty source %s" % path)
			continue
		for needle in needles:
			if text.find(needle) >= 0:
				_fail("%s contains %s" % [path, needle])
	var panel := FileAccess.get_file_as_string(PANEL_SRC)
	if panel.find("focus_province_by_id") >= 0 or panel.find("get_save_data") >= 0 or panel.find("set_paused") >= 0:
		_fail("panel touches sim, save, or province focus")
	else:
		_pass("new scripts have no rng and no sim write")


func _test_germany_guide() -> void:
	if not FileAccess.file_exists(GUIDE_JSON):
		_fail("germany guide json missing")
		return
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(GUIDE_JSON))
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("germany guide json")
		return
	var steps_v: Variant = (parsed as Dictionary).get("steps", [])
	if typeof(steps_v) != TYPE_ARRAY or (steps_v as Array).size() != 12:
		_fail("germany guide steps")
		return
	_pass("germany guide still has 12 steps")
	print("HeadlessHistoryBriefing1Test: guide_steps=12")
