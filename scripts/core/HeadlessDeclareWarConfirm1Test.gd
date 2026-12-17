extends SceneTree

## DECLARE-WAR-CONFIRM-1: confirm card before declare + result/failure toasts.
## Living world_accurate load. Load DeclareWarConfirm at runtime so base
## (file absent) fails on a clean assertion, not a parse error.
##
##   tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessDeclareWarConfirm1Test.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FIT_SIZE := Vector2i(1280, 720)
const FLUSH_FRAMES := 4
const WATCHDOG_MS := 25000
const SRC_CONFIRM := "res://scripts/ui/DeclareWarConfirm.gd"
const SRC_CHROME := "res://scripts/ui/CampaignWarChrome.gd"
const SRC_WAR := "res://scripts/core/WarStateDomain.gd"
const SRC_BOOT := "res://scripts/core/CampaignLoopTestBoot.gd"
const SRC_DIPLO := "res://scenes/ui/DiplomacyView.tscn"

var _failures: int = 0
var _confirm: GDScript
var _chrome: GDScript
var _war: GDScript
var _finished: bool = false
var _event_seq: int = 0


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
	_confirm_set_skip(false)
	_close_card()
	var ok := _failures == 0
	print("HeadlessDeclareWarConfirm1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDeclareWarConfirm1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDeclareWarConfirm1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDeclareWarConfirm1Test: ", msg)


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	if not ResourceLoader.exists(SRC_CONFIRM):
		_fail("DeclareWarConfirm.gd missing")
		return
	_confirm = load(SRC_CONFIRM) as GDScript
	if _confirm == null:
		_fail("DeclareWarConfirm.gd load failed")
		return
	_pass("DeclareWarConfirm.gd loaded")
	if not _boot():
		return
	var flag := "/tmp/eoa_declare_war_confirm1_wd_%d" % OS.get_process_id()
	if FileAccess.file_exists(flag):
		DirAccess.remove_absolute(flag)
	var watchdog := Thread.new()
	var started: int = watchdog.start(_watchdog_main.bind(flag))
	if started != OK:
		_fail("watchdog failed to start (%d)" % started)
		return
	_test_result_text()
	await _test_inspector()
	await _test_diplomacy()
	await _test_justify_no_card()
	await _test_one_card()
	await _test_skip()
	await _test_fit()
	_assert_no_stray("end")
	await _flush()
	_free_dying_layers()
	await _flush()
	_write_flag(flag)
	watchdog.wait_to_finish()


func _watchdog_main(flag: String) -> void:
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < WATCHDOG_MS:
		OS.delay_msec(100)
		if FileAccess.file_exists(flag):
			return
	print("HeadlessDeclareWarConfirm1Test: RESULT=FAIL watchdog")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	OS.kill(OS.get_process_id())


func _write_flag(flag: String) -> void:
	var f := FileAccess.open(flag, FileAccess.WRITE)
	if f != null:
		f.store_string("ok")
		f.close()


func _boot() -> bool:
	var mm := root.get_node_or_null("MapManager")
	var sm := root.get_node_or_null("SupplyManager")
	var lm := root.get_node_or_null("LeaderManager")
	var sp := root.get_node_or_null("SessionPlayers")
	var boot: GDScript = load(SRC_BOOT) as GDScript
	_war = load(SRC_WAR) as GDScript
	_chrome = load(SRC_CHROME) as GDScript
	if mm == null or boot == null or _war == null or _chrome == null:
		_fail("autoloads missing")
		return false
	if not bool(boot.call("boot", mm, sm, "GER")):
		_fail("boot failed")
		return false
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", "GER")
	if sp != null and sp.has_method("setup_solo_play"):
		sp.call("setup_solo_play", "GER")
	_war.call("reset_for_test")
	_war.call("clear_rule_overrides")
	if not bool(_war.call("loop_enabled")):
		_fail("campaign loop inactive")
		return false
	_pass("world_accurate booted player=GER")
	return true


func _confirm_set_skip(v: bool) -> void:
	if _confirm != null:
		_confirm.call("set_skip_confirm_for_tests", v)


func _close_card() -> void:
	var layer := _find_layer()
	if layer != null and _confirm != null:
		_confirm.call("handle_cancel_key")


func _find_layer() -> CanvasLayer:
	if root == null:
		return null
	return root.get_node_or_null("DeclareWarConfirmLayer") as CanvasLayer


func _layer_count() -> int:
	var n := 0
	if root == null:
		return 0
	for c in root.get_children():
		if str(c.name) == "DeclareWarConfirmLayer":
			n += 1
	return n


func _free_dying_layers() -> void:
	if root == null:
		return
	var dying: Array[Node] = []
	for c in root.get_children():
		if str(c.name).begins_with("DeclareWarConfirmLayer"):
			dying.append(c)
	for n in dying:
		if is_instance_valid(n):
			n.free()


func _assert_no_stray(where: String) -> void:
	var n := _layer_count()
	if n != 0:
		_fail("stray DeclareWarConfirmLayer after %s count=%d" % [where, n])
	else:
		_pass("0 stray layers after %s" % where)


func _contains_raw_tag(text: String) -> bool:
	var cleaned := text.replace(",", " ").replace(".", " ").replace("?", " ").replace("'", " ")
	for tok_v in cleaned.split(" ", false):
		var tok := str(tok_v).strip_edges()
		if tok.length() == 3 and tok == tok.to_upper() and tok.is_valid_identifier():
			if tok in ["GER", "POL", "FRA", "ENG", "ITA", "SOV", "CZE", "USA", "AUS", "CHI", "JAP"]:
				return true
	return false


func _contains_raw_reason(text: String) -> bool:
	var lower := text.to_lower()
	if lower == "truce" or lower == "allied" or lower == "justifying":
		return true
	if lower == "no target" or lower == "bad pair" or lower == "campaign over":
		return true
	if lower == "campaign loop inactive" or lower == "nope":
		return true
	return false


func _name_of(tag: String) -> String:
	return str(_chrome.call("display_name_for_tag", tag))


func _test_result_text() -> void:
	var pol := _name_of("POL")
	var fra := _name_of("FRA")
	var eng := _name_of("ENG")
	var ita := _name_of("ITA")
	var rows: Array[Dictionary] = [
		{"d": {"ok": true, "called": []}, "want": "War declared on %s." % pol},
		{
			"d": {"ok": true, "called": ["FRA"]},
			"want": "War declared on %s. %s joins against you." % [pol, fra],
		},
		{
			"d": {"ok": true, "called": ["FRA", "ENG"]},
			"want": "War declared on %s. %s and %s join against you." % [pol, fra, eng],
		},
		{
			"d": {"ok": true, "called": ["FRA", "ENG", "ITA"]},
			"want": "War declared on %s. %s, %s and %s join against you." % [pol, fra, eng, ita],
		},
		{"d": {"ok": true, "already": true}, "want": "You are already at war with %s." % pol},
		{
			"d": {"ok": false, "reason": "truce"},
			"want": "You have a truce with %s. You cannot declare war until it ends." % pol,
		},
		{
			"d": {"ok": false, "reason": "allied"},
			"want": "%s is your formal ally. You cannot declare war on an ally." % pol,
		},
		{"d": {"ok": false, "reason": "justifying"}, "want": "Justification is not finished yet."},
		{"d": {"ok": false, "reason": "no target"}, "want": "Pick a nation's province first."},
		{"d": {"ok": false, "reason": "bad pair"}, "want": "Pick a nation's province first."},
		{"d": {"ok": false, "reason": "campaign over"}, "want": "The campaign is over."},
		{
			"d": {"ok": false, "reason": "campaign loop inactive"},
			"want": "War cannot be declared in this game mode.",
		},
		{"d": {"ok": false, "reason": "nope"}, "want": "War could not be declared."},
	]
	for row_v in rows:
		var row: Dictionary = row_v
		var got := str(_confirm.call("result_text", row["d"], "POL"))
		print("DECLARE_CONFIRM1 result_text want=%s got=%s" % [str(row["want"]), got])
		var want := str(row["want"])
		if str(row["d"].get("reason", "")) == "justifying":
			if not got.begins_with(want):
				_fail("justifying toast want prefix '%s' got '%s'" % [want, got])
				continue
		elif got != want:
			_fail("result_text want '%s' got '%s'" % [want, got])
			continue
		if _contains_raw_tag(got):
			_fail("result_text leaked a 3-letter tag: %s" % got)
			continue
		if _contains_raw_reason(got):
			_fail("result_text printed a raw reason word: %s" % got)
			continue
		_pass("result_text %s" % got)
	_war.call("reset_for_test")
	var just_pid := _land_of("POL")
	var just_started: Dictionary = _war.call("begin_player_justify_from_province", just_pid)
	if bool(just_started.get("ok", false)):
		var with_days := str(_confirm.call("result_text", {"ok": false, "reason": "justifying"}, "POL"))
		var phrase := str(_chrome.call("days_phrase", int(_war.call("player_justify_days_left", "POL"))))
		print("DECLARE_CONFIRM1 justifying_days got=%s phrase=%s" % [with_days, phrase])
		if with_days.find(phrase) < 0 or with_days.find("left.") < 0:
			_fail("justifying days want '%s left.' in '%s'" % [phrase, with_days])
		else:
			_pass("justifying includes %s left" % phrase)
	_war.call("reset_for_test")


func _land_of(owner: String) -> int:
	var mm := root.get_node_or_null("MapManager")
	if mm == null or not mm.has_method("get_provinces_by_owner"):
		return -1
	var owned: Array = mm.call("get_provinces_by_owner", owner)
	owned.sort()
	for pid_v in owned:
		var pid := int(pid_v)
		var p: Object = mm.call("get_province", pid)
		if p == null or bool(p.get("is_sea")):
			continue
		return pid
	return -1


func _make_host(host_name: String) -> Panel:
	var host := Panel.new()
	host.name = host_name
	host.position = Vector2(40, 80)
	host.size = Vector2(320, 160)
	host.custom_minimum_size = Vector2(320, 160)
	root.add_child(host)
	return host


func _tm() -> Node:
	return root.get_node_or_null("TimeManager")


func _set_paused(v: bool) -> void:
	var tm := _tm()
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", v)


func _is_paused() -> bool:
	var tm := _tm()
	if tm != null and tm.has_method("is_paused"):
		return bool(tm.call("is_paused"))
	return false


func _ready_pol_button(host: Panel) -> Button:
	_war.call("reset_for_test")
	var granted: Dictionary = _war.call("grant_ready_player_justify", "POL")
	if not bool(granted.get("ok", false)):
		_fail("grant_ready POL failed %s" % str(granted))
		return null
	var mm := root.get_node_or_null("MapManager")
	var pid := int(granted.get("pid", -1))
	if pid <= 0:
		pid = _land_of("POL")
	var prov: Object = mm.call("get_province", pid) if mm != null else null
	_chrome.call("mount", host, prov)
	var btn := host.get_node_or_null("BtnDeclareWar") as Button
	if btn == null or not btn.visible or btn.disabled:
		_fail("BtnDeclareWar missing/disabled text=%s" % (str(btn.text) if btn != null else "null"))
		return null
	if str(btn.text).find("Declare war on") < 0 or str(btn.text).find("Poland") < 0:
		_fail("button want Declare war on Poland got %s" % btn.text)
		return null
	return btn


func _card_texts_ok(layer: CanvasLayer, nation: String) -> bool:
	var title := layer.find_child("Title", true, false) as Label
	var sub := layer.find_child("Sub", true, false) as Label
	var just := layer.find_child("JustifyLabel", true, false) as Label
	var b1 := layer.find_child("Bullet1", true, false) as Label
	var b2 := layer.find_child("Bullet2", true, false) as Label
	var warn := layer.find_child("Warn", true, false) as Label
	var player := _name_of("GER")
	if title == null or title.text != "Declare war on %s?" % nation:
		_fail("title want 'Declare war on %s?' got %s" % [nation, title.text if title != null else "null"])
		return false
	if sub == null or sub.text != "This puts %s at war with %s." % [player, nation]:
		_fail("sub want player/nation sentence got %s" % (sub.text if sub != null else "null"))
		return false
	if just == null or just.text != "✔ Justification ready. You can declare war now.":
		_fail("justify row got %s" % (just.text if just != null else "null"))
		return false
	if b1 == null or b1.text != "Your forces and %s's can fight each other." % nation:
		_fail("bullet1 got %s" % (b1.text if b1 != null else "null"))
		return false
	if b2 == null or b2.text != "%s's allies and guarantors may join the war against you." % nation:
		_fail("bullet2 got %s" % (b2.text if b2 != null else "null"))
		return false
	if warn == null or warn.text != "Once declared, you cannot take it back.":
		_fail("warn got %s" % (warn.text if warn != null else "null"))
		return false
	var blob := "%s\n%s\n%s\n%s" % [title.text, sub.text, b1.text, b2.text]
	if blob.find("Nothing moves") >= 0:
		_fail("deleted bullet 2 is still painted")
		return false
	if _contains_raw_tag(blob):
		_fail("card leaked a 3-letter tag: %s" % blob)
		return false
	print("DECLARE_CONFIRM1 card title=%s sub=%s b1=%s b2=%s" % [title.text, sub.text, b1.text, b2.text])
	return true


func _push_action(action: String) -> void:
	var ev := InputEventAction.new()
	ev.action = action
	ev.pressed = true
	Input.parse_input_event(ev)
	if Input.has_method("flush_buffered_events"):
		Input.flush_buffered_events()
	var up := InputEventAction.new()
	up.action = action
	up.pressed = false
	Input.parse_input_event(up)
	if Input.has_method("flush_buffered_events"):
		Input.flush_buffered_events()


func _click_at(pt: Vector2) -> void:
	_event_seq += 1
	var down := InputEventMouseButton.new()
	down.button_index = MOUSE_BUTTON_LEFT
	down.pressed = true
	down.position = pt
	down.global_position = pt
	down.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(down)
	if Input.has_method("flush_buffered_events"):
		Input.flush_buffered_events()
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = pt
	up.global_position = pt
	Input.parse_input_event(up)
	if Input.has_method("flush_buffered_events"):
		Input.flush_buffered_events()


func _open_from_inspector(host: Panel) -> Dictionary:
	_confirm_set_skip(false)
	var btn := _ready_pol_button(host)
	if btn == null:
		return {}
	btn.pressed.emit()
	return {"btn": btn}


func _test_inspector() -> void:
	var host := _make_host("InspectorPolConfirm")
	_confirm_set_skip(false)

	_set_paused(false)
	var opened := _open_from_inspector(host)
	if opened.is_empty():
		host.queue_free()
		return
	await _flush()
	var layer := _find_layer()
	var card := layer.find_child("Card", true, false) as Control if layer != null else null
	var cancel := layer.find_child("BtnCancel", true, false) as Button if layer != null else null
	var declare_btn := layer.find_child("BtnDeclare", true, false) as Button if layer != null else null
	if layer == null or card == null or cancel == null or declare_btn == null:
		_fail("inspector open missing layer/card/buttons")
		host.queue_free()
		return
	if not cancel.has_focus():
		_fail("BtnCancel does not have focus on open")
	else:
		_pass("BtnCancel has focus")
	if bool(_war.call("is_at_war", "GER", "POL")):
		_fail("war started while the card was open")
	else:
		_pass("no war while card open")
	if not _is_paused():
		_fail("time was not paused while the card was open (running start)")
	else:
		_pass("paused while open (running start)")
	if not _card_texts_ok(layer, "Poland"):
		host.queue_free()
		return
	_pass("GER->POL card strings")
	cancel.pressed.emit()
	await _flush()
	if _find_layer() != null:
		_fail("Cancel left the layer in the tree")
	if bool(_war.call("is_at_war", "GER", "POL")):
		_fail("Cancel declared war")
	if not bool(_war.call("player_justify_is_ready_for", "POL")):
		_fail("Cancel consumed the justify")
	var host_btn := host.get_node_or_null("BtnDeclareWar") as Button
	if host_btn == null or str(host_btn.text).find("Declare war on Poland") < 0:
		_fail("Cancel changed the inspector button to %s" % (host_btn.text if host_btn != null else "null"))
	if _is_paused():
		_fail("Cancel did not restore running clock")
	else:
		_pass("Cancel button: no war, justify kept, pause restored (running start)")
	_assert_no_stray("cancel button")

	_set_paused(true)
	opened = _open_from_inspector(host)
	if opened.is_empty():
		host.queue_free()
		return
	await _flush()
	if not _is_paused():
		_fail("paused-start open unpaused the clock")
	_push_action("ui_cancel")
	await _flush()
	if _find_layer() != null:
		_fail("Esc left the layer in the tree")
	if bool(_war.call("is_at_war", "GER", "POL")):
		_fail("Esc declared war")
	if not _is_paused():
		_fail("Esc unpaused a game that was already paused")
	else:
		_pass("Esc: no war, stayed paused (paused start)")
	_assert_no_stray("esc")

	_set_paused(false)
	opened = _open_from_inspector(host)
	if opened.is_empty():
		host.queue_free()
		return
	await _flush()
	layer = _find_layer()
	var scrim := layer.find_child("Scrim", true, false) as Control if layer != null else null
	if scrim == null:
		_fail("Scrim missing")
		host.queue_free()
		return
	_click_at(Vector2(12, 12))
	await _flush()
	if _find_layer() != null:
		_fail("scrim click left the layer")
	if bool(_war.call("is_at_war", "GER", "POL")):
		_fail("scrim click declared war")
	if _is_paused():
		_fail("scrim click did not restore running clock")
	else:
		_pass("scrim click: no war, pause restored")
	_assert_no_stray("scrim")

	_set_paused(false)
	opened = _open_from_inspector(host)
	if opened.is_empty():
		host.queue_free()
		return
	await _flush()
	layer = _find_layer()
	declare_btn = layer.find_child("BtnDeclare", true, false) as Button if layer != null else null
	if declare_btn == null:
		_fail("BtnDeclare missing for press confirm")
		host.queue_free()
		return
	declare_btn.pressed.emit()
	if is_instance_valid(declare_btn):
		declare_btn.pressed.emit()
	await _flush()
	if _find_layer() != null:
		_fail("Declare press left the layer")
	if not bool(_war.call("is_at_war", "GER", "POL")):
		_fail("Declare press did not start the war")
	else:
		_pass("Declare press started GER-POL once")
	if _is_paused():
		_fail("Declare press did not restore running clock")
	var toast_want := str(_confirm.call("result_text", {"ok": true, "called": _called_allies()}, "POL"))
	print("DECLARE_CONFIRM1 toast_want=%s" % toast_want)
	if _contains_raw_tag(toast_want) or _contains_raw_reason(toast_want):
		_fail("declare toast leaked tag/reason: %s" % toast_want)
	else:
		_pass("declare toast %s" % toast_want)
	_assert_no_stray("declare press")

	_war.call("reset_for_test")
	_set_paused(true)
	opened = _open_from_inspector(host)
	if opened.is_empty():
		host.queue_free()
		return
	await _flush()
	layer = _find_layer()
	declare_btn = layer.find_child("BtnDeclare", true, false) as Button if layer != null else null
	cancel = layer.find_child("BtnCancel", true, false) as Button if layer != null else null
	if declare_btn == null:
		_fail("BtnDeclare missing for Enter confirm")
		host.queue_free()
		return
	declare_btn.grab_focus()
	await process_frame
	if cancel != null and cancel.has_focus():
		declare_btn.grab_focus()
	_push_action("ui_accept")
	await _flush()
	if _find_layer() != null:
		_fail("Enter on BtnDeclare left the layer")
	if not bool(_war.call("is_at_war", "GER", "POL")):
		_fail("Enter on BtnDeclare did not start the war")
	else:
		_pass("Enter on focused BtnDeclare declared once")
	if not _is_paused():
		_fail("Enter declare unpaused a paused game")
	else:
		_pass("Enter declare restored paused-start (stayed paused)")
	_assert_no_stray("declare enter")
	host.queue_free()


func _called_allies() -> Array:
	var out: Array = []
	for tag in ["FRA", "ENG", "ITA", "USA", "SOV", "CZE"]:
		if bool(_war.call("is_at_war", "GER", tag)):
			out.append(tag)
	return out


func _test_diplomacy() -> void:
	_war.call("reset_for_test")
	_confirm_set_skip(false)
	if not ResourceLoader.exists(SRC_DIPLO):
		_fail("DiplomacyView.tscn missing")
		return
	var packed := load(SRC_DIPLO) as PackedScene
	if packed == null:
		_fail("DiplomacyView.tscn load failed")
		return
	var view: Node = packed.instantiate()
	view.name = "DiplomacyViewConfirm"
	if view.has_method("focus_country"):
		view.call("focus_country", "POL")
	root.add_child(view)
	await _flush()
	_war.call("grant_ready_player_justify", "POL")
	if view.has_method("_sync_justify_button"):
		view.call("_sync_justify_button")
	await _flush()
	var btn := view.find_child("BtnJustifyWar", true, false) as Button
	if btn == null:
		_fail("Diplomacy BtnJustifyWar missing")
		view.queue_free()
		return
	btn.pressed.emit()
	await _flush()
	if _find_layer() == null:
		_fail("Diplomacy declare press did not open the card")
		view.queue_free()
		return
	_pass("Diplomacy ready press opened the card")
	var cancel := _find_layer().find_child("BtnCancel", true, false) as Button
	if cancel != null:
		cancel.pressed.emit()
	await _flush()
	if bool(_war.call("is_at_war", "GER", "POL")):
		_fail("Diplomacy Cancel declared war")
	else:
		_pass("Diplomacy Cancel left no war")
	_assert_no_stray("diplomacy cancel")
	_war.call("grant_ready_player_justify", "POL")
	if view.has_method("_sync_justify_button"):
		view.call("_sync_justify_button")
	await _flush()
	btn = view.find_child("BtnJustifyWar", true, false) as Button
	btn.pressed.emit()
	await _flush()
	var declare_btn := _find_layer().find_child("BtnDeclare", true, false) as Button if _find_layer() != null else null
	if declare_btn == null:
		_fail("Diplomacy card missing BtnDeclare")
		view.queue_free()
		return
	declare_btn.pressed.emit()
	await _flush()
	if not bool(_war.call("is_at_war", "GER", "POL")):
		_fail("Diplomacy Declare did not start the war")
	else:
		_pass("Diplomacy Declare declared once")
	_assert_no_stray("diplomacy declare")
	view.queue_free()


func _test_justify_no_card() -> void:
	_war.call("reset_for_test")
	_confirm_set_skip(false)
	var host := _make_host("InspectorJustifyOnly")
	var mm := root.get_node_or_null("MapManager")
	var pid := _land_of("POL")
	var prov: Object = mm.call("get_province", pid) if mm != null else null
	_chrome.call("mount", host, prov)
	var btn := host.get_node_or_null("BtnDeclareWar") as Button
	if btn == null or str(btn.text).find("Justify") < 0:
		_fail("justify press setup want Justify got %s" % (btn.text if btn != null else "null"))
		host.queue_free()
		return
	btn.pressed.emit()
	await _flush()
	if _find_layer() != null:
		_fail("Justify press opened the confirm card")
	elif not bool(_war.call("player_has_justify", "POL")):
		_fail("Justify press did not start the countdown")
	elif bool(_war.call("is_at_war", "GER", "POL")):
		_fail("Justify press declared war")
	else:
		_pass("Justify press started countdown with no card")
	_assert_no_stray("justify press")
	host.queue_free()


func _test_one_card() -> void:
	_war.call("reset_for_test")
	_confirm_set_skip(false)
	_set_paused(false)
	var noop := func() -> void: pass
	_confirm.call("open", "POL", noop)
	await process_frame
	_confirm.call("open", "FRA", noop)
	await _flush()
	if _layer_count() != 1:
		_fail("second open want 1 layer got %d" % _layer_count())
	else:
		_pass("second open replaced the first (1 layer)")
	var layer := _find_layer()
	var title := layer.find_child("Title", true, false) as Label if layer != null else null
	if title == null or str(title.text).find("France") < 0:
		_fail("replaced card title want France got %s" % (title.text if title != null else "null"))
	if not _is_paused():
		_fail("replaced card lost the original running-start pause")
	_confirm.call("handle_cancel_key")
	await _flush()
	if _is_paused():
		_fail("replaced card close did not restore the original running clock")
	else:
		_pass("replaced card kept original pause memory")
	_assert_no_stray("one card")


func _test_skip() -> void:
	_war.call("reset_for_test")
	_confirm_set_skip(true)
	var host := _make_host("InspectorSkip")
	var btn := _ready_pol_button(host)
	if btn == null:
		_confirm_set_skip(false)
		host.queue_free()
		return
	btn.pressed.emit()
	await _flush()
	if _find_layer() != null:
		_fail("skip_confirm_for_tests still built a card")
	elif not bool(_war.call("is_at_war", "GER", "POL")):
		_fail("skip_confirm_for_tests did not declare at once")
	else:
		_pass("skip_confirm_for_tests declared with no card")
	_confirm_set_skip(false)
	_assert_no_stray("skip")
	host.queue_free()


func _test_fit() -> void:
	DisplayServer.window_set_size(FIT_SIZE)
	if root != null:
		root.size = FIT_SIZE
	await _flush()
	_confirm_set_skip(false)
	var noop := func() -> void: pass
	for tag in ["CZE", "SOV", "ENG"]:
		_confirm.call("open", tag, noop)
		await _flush()
		var layer := _find_layer()
		var card := layer.find_child("Card", true, false) as Control if layer != null else null
		var margin := layer.find_child("Margin", true, false) as MarginContainer if layer != null else null
		if card == null:
			_fail("fit %s card missing" % tag)
			continue
		var vr := Rect2(Vector2.ZERO, Vector2(FIT_SIZE))
		var cr := card.get_global_rect()
		print("DECLARE_CONFIRM1 fit tag=%s card=%s" % [tag, str(cr)])
		if not vr.encloses(cr) and not vr.grow(0.5).encloses(cr):
			_fail("fit %s card %s not inside %s" % [tag, str(cr), str(vr)])
		if margin != null:
			if int(margin.get_theme_constant("margin_left")) != 28:
				_fail("fit %s margin_left want 28 got %d" % [tag, int(margin.get_theme_constant("margin_left"))])
		for lbl_name in ["Title", "Sub", "Bullet1", "Bullet2", "Warn", "JustifyLabel"]:
			var lbl := layer.find_child(lbl_name, true, false) as Label
			if lbl == null:
				continue
			if lbl.clip_text:
				_fail("fit %s %s is clipped" % [tag, lbl_name])
			var lr := lbl.get_global_rect()
			if lr.size.x > cr.size.x + 1.0:
				_fail("fit %s %s wider than card" % [tag, lbl_name])
		if tag == "SOV" or tag == "ENG":
			_card_texts_ok(layer, _name_of(tag))
		_confirm.call("handle_cancel_key")
		await _flush()
	_pass("fit at 1280x720 for CZE/SOV/ENG")
	_assert_no_stray("fit")
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
