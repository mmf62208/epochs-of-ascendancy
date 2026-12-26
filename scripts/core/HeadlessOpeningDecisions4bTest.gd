extends SceneTree

## Track 4B — Day-1 opening postures for ITA / GER / JAP.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessOpeningDecisions4bTest.gd

const DOMAIN_SRC := "res://scripts/core/OpeningDecisionsDomain.gd"
const PANEL_SRC := "res://scripts/ui/OpeningDecisionsPanel.gd"
const GUIDE_JSON := "res://data/tutorial/first_session_1936.json"
const GUIDE_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const TAGS: PackedStringArray = ["ITA", "GER", "JAP"]

var _failures: int = 0
var _domain: GDScript
var _panel_script: GDScript
var _closed_n: int = 0
var _applied_n: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessOpeningDecisions4bTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessOpeningDecisions4bTest: ", msg)


func _run() -> void:
	_domain = load(DOMAIN_SRC) as GDScript
	_panel_script = load(PANEL_SRC) as GDScript
	if _domain == null or _panel_script == null or not _panel_script.can_instantiate():
		_fail("domain or panel script missing/uninstantiable")
		_finish()
		return
	_domain.call("reset_for_test")
	_test_catalog()
	_test_guide_md5()
	_test_should_show()
	_test_apply_once_and_persist()
	_test_ai_untouched()
	await _test_panel_input()
	await _test_ita_auto_present()
	_test_tooltip_placement()
	await _test_confirm_toast()
	await _test_guide_overlap_1280()
	_domain.call("reset_for_test")
	_finish()


func _finish() -> void:
	var ok: bool = _failures == 0
	print("HeadlessOpeningDecisions4bTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessOpeningDecisions4bTest: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _test_catalog() -> void:
	var issues_v: Variant = _domain.call("catalog_issues")
	var issues: PackedStringArray = issues_v if issues_v is PackedStringArray else PackedStringArray()
	if not issues.is_empty():
		_fail("catalog: %s" % ", ".join(issues))
		return
	for tag in TAGS:
		var rows_v: Variant = _domain.call("choices_for", tag)
		var rows: Array = rows_v if rows_v is Array else []
		if rows.size() != 3:
			_fail("%s choice count %d" % [tag, rows.size()])
			continue
		var ids: Dictionary = {}
		for row_v in rows:
			if not (row_v is Dictionary):
				_fail("%s non-dict choice" % tag)
				continue
			var row: Dictionary = row_v
			var cid := str(row.get("id", ""))
			if cid.is_empty() or ids.has(cid):
				_fail("%s bad/duplicate id %s" % [tag, cid])
			ids[cid] = true
			if str(row.get("tooltip", "")).strip_edges().is_empty():
				_fail("%s %s empty tooltip" % [tag, cid])
		_pass("%s catalog 3 choices" % tag)


func _test_guide_md5() -> void:
	if not FileAccess.file_exists(GUIDE_JSON):
		_fail("guide missing")
		return
	var raw := FileAccess.get_file_as_bytes(GUIDE_JSON)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(raw)
	var hex := ctx.finish().hex_encode()
	if hex != GUIDE_MD5:
		_fail("first_session_1936.json md5 %s != %s" % [hex, GUIDE_MD5])
	else:
		_pass("first_session_1936.json md5 %s" % GUIDE_MD5)


func _snap(tag: String, year: int, extra: Dictionary = {}) -> Dictionary:
	var snap := {
		"player_tag": tag,
		"start_year": year,
		"loaded_save": false,
		"title_closed": true,
		"world_map_present": true,
		"qa_run": false,
		"headless": false,
		"campaign_end_open": false,
	}
	for k in extra.keys():
		snap[k] = extra[k]
	return snap


func _test_should_show() -> void:
	_domain.call("reset_for_test")
	OS.set_environment("EOA_OPENING_DECISIONS", "")
	if not bool(_domain.call("should_show", _snap("ITA", 1936))):
		_fail("ITA 1936 graphical should show")
	else:
		_pass("ITA 1936 graphical should show")
	if bool(_domain.call("should_show", _snap("ITA", 1936, {"headless": true}))):
		_fail("headless should not show")
	else:
		_pass("headless does not show")
	if bool(_domain.call("should_show", _snap("ENG", 1936))):
		_fail("ENG should not show")
	else:
		_pass("ENG does not show")
	if bool(_domain.call("should_show", _snap("GER", 1918))):
		_fail("1918 should not show")
	else:
		_pass("1918 does not show")
	if bool(_domain.call("should_show", _snap("JAP", 1936, {"loaded_save": true}))):
		_fail("loaded save should not show")
	else:
		_pass("loaded save does not show")
	if bool(_domain.call("should_show", _snap("GER", 1936, {"qa_run": true}))):
		_fail("qa_run should not show")
	else:
		_pass("qa_run does not show")
	OS.set_environment("EOA_OPENING_DECISIONS", "0")
	if bool(_domain.call("should_show", _snap("GER", 1936))):
		_fail("killswitch 0 still showed")
	else:
		_pass("killswitch 0 hides")
	OS.set_environment("EOA_OPENING_DECISIONS", "")


func _gd() -> Node:
	return root.get_node_or_null("/root/GameData")


func _nmm_node() -> Node:
	return root.get_node_or_null("/root/NationalModifierManager")


func _pm() -> Node:
	return root.get_node_or_null("/root/ProductionManager")


func _pillar(tag: String, pillar: String) -> int:
	var gd := _gd()
	if gd == null or not gd.has_method("get_pillar"):
		return -1
	return int(gd.call("get_pillar", tag, pillar))


func _nmm(tag: String, key: String) -> float:
	var nmm := _nmm_node()
	if nmm == null or not nmm.has_method("get_national_modifier"):
		return 0.0
	return float(nmm.call("get_national_modifier", tag, key))


func _equip(tag: String, eid: String) -> int:
	var pm := _pm()
	if pm == null or not pm.has_method("get_country_equipment_stockpile"):
		return 0
	var stock_v: Variant = pm.call("get_country_equipment_stockpile", tag)
	if stock_v is Dictionary:
		return int((stock_v as Dictionary).get(eid, 0))
	return 0


func _test_apply_once_and_persist() -> void:
	_domain.call("reset_for_test")
	for tag in TAGS:
		var rows_v: Variant = _domain.call("choices_for", tag)
		var rows: Array = rows_v if rows_v is Array else []
		for row_v in rows:
			if not (row_v is Dictionary):
				continue
			var row: Dictionary = row_v
			var cid := str(row.get("id", ""))
			_domain.call("reset_for_test")
			var ib0 := _pillar(tag, "industrial_base")
			var man0 := _pillar(tag, "mandate")
			var asc0 := _pillar(tag, "ascendancy")
			var eq0 := _equip(tag, "infantry_equipment")
			var fac0 := _nmm(tag, "factory_output")
			var org0 := _nmm(tag, "army_org_factor")
			var first_v: Variant = _domain.call("apply_choice", tag, cid)
			if not (first_v is Dictionary) or not bool((first_v as Dictionary).get("ok", false)):
				_fail("%s %s first apply failed %s" % [tag, cid, str(first_v)])
				continue
			var ib1 := _pillar(tag, "industrial_base")
			var man1 := _pillar(tag, "mandate")
			var asc1 := _pillar(tag, "ascendancy")
			var eq1 := _equip(tag, "infantry_equipment")
			var fac1 := _nmm(tag, "factory_output")
			var org1 := _nmm(tag, "army_org_factor")
			if ib1 == ib0 and man1 == man0 and asc1 == asc0 and eq1 == eq0 and is_equal_approx(fac1, fac0) and is_equal_approx(org1, org0):
				_fail("%s %s applied but no state changed" % [tag, cid])
			var second_v: Variant = _domain.call("apply_choice", tag, cid)
			if not (second_v is Dictionary) or bool((second_v as Dictionary).get("ok", false)):
				_fail("%s %s second apply not blocked" % [tag, cid])
				continue
			if _pillar(tag, "industrial_base") != ib1 or _pillar(tag, "mandate") != man1:
				_fail("%s %s double-applied pillars" % [tag, cid])
				continue
			if not is_equal_approx(_nmm(tag, "factory_output"), fac1) or not is_equal_approx(_nmm(tag, "army_org_factor"), org1):
				_fail("%s %s double-applied NMM" % [tag, cid])
				continue
			if _equip(tag, "infantry_equipment") != eq1:
				_fail("%s %s double-applied equipment" % [tag, cid])
				continue
			var blob: Dictionary = _domain.call("export_save_blob")
			var nmm_snap: Dictionary = {}
			var nmm := _nmm_node()
			if nmm != null:
				var cm_v: Variant = nmm.get("country_modifiers")
				if cm_v is Dictionary:
					nmm_snap = (cm_v as Dictionary).duplicate(true)
			var gd_snap: Dictionary = {}
			var gd := _gd()
			if gd != null and gd.has_method("get_save_data"):
				var gd_v: Variant = gd.call("get_save_data")
				if gd_v is Dictionary:
					gd_snap = gd_v
			var eq_snap: Dictionary = {}
			var pm := _pm()
			if pm != null and pm.has_method("get_country_equipment_stockpile"):
				var eq_v: Variant = pm.call("get_country_equipment_stockpile", tag)
				if eq_v is Dictionary:
					eq_snap = (eq_v as Dictionary).duplicate(true)
			_domain.call("reset_for_new_campaign")
			if bool(_domain.call("has_applied", tag)):
				_fail("%s %s flag survived reset" % [tag, cid])
				continue
			if gd != null and gd.has_method("apply_save_data") and not gd_snap.is_empty():
				gd.call("apply_save_data", gd_snap)
			_domain.call("apply_save_blob", blob)
			if nmm != null and not nmm_snap.is_empty():
				nmm.set("country_modifiers", nmm_snap.duplicate(true))
			if pm != null and pm.has_method("set_country_equipment_stockpile"):
				pm.call("set_country_equipment_stockpile", tag, eq_snap)
			if not bool(_domain.call("has_applied", tag)):
				_fail("%s %s flag missing after reload" % [tag, cid])
				continue
			var third_v: Variant = _domain.call("apply_choice", tag, cid)
			if not (third_v is Dictionary) or bool((third_v as Dictionary).get("ok", false)):
				_fail("%s %s re-applied after reload" % [tag, cid])
				continue
			if _pillar(tag, "industrial_base") != ib1 or _equip(tag, "infantry_equipment") != eq1:
				_fail("%s %s reload mutated state" % [tag, cid])
				continue
			if not is_equal_approx(_nmm(tag, "factory_output"), fac1):
				_fail("%s %s NMM lost on reload" % [tag, cid])
				continue
			_pass("%s %s apply once + persist" % [tag, cid])
	_domain.call("reset_for_test")


func _test_ai_untouched() -> void:
	_domain.call("reset_for_test")
	var ger_ib := _pillar("GER", "industrial_base")
	var ger_fac := _nmm("GER", "factory_output")
	var ger_eq := _equip("GER", "infantry_equipment")
	var r_v: Variant = _domain.call("apply_choice", "ITA", "ita_autarky_iri")
	if not (r_v is Dictionary) or not bool((r_v as Dictionary).get("ok", false)):
		_fail("ITA apply for AI-untouched setup")
		return
	if _pillar("GER", "industrial_base") != ger_ib:
		_fail("ITA industry shifted GER industrial_base")
	elif not is_equal_approx(_nmm("GER", "factory_output"), ger_fac):
		_fail("ITA industry shifted GER factory_output")
	elif _equip("GER", "infantry_equipment") != ger_eq:
		_fail("ITA industry shifted GER equipment")
	elif bool(_domain.call("has_applied", "GER")):
		_fail("GER marked applied after ITA choice")
	else:
		_pass("AI/GER state untouched by ITA player choice")
	if bool(_domain.call("should_show", _snap("GER", 1936, {"headless": true}))):
		_fail("headless GER popup still armed")
	else:
		_pass("headless AI-vs-AI does not arm the popup")
	_domain.call("reset_for_test")


func _on_closed() -> void:
	_closed_n += 1


func _on_applied(_tag: String, _cid: String) -> void:
	_applied_n += 1


func _spawn(tag: String) -> Node:
	if _panel_script == null or not _panel_script.can_instantiate():
		_fail("panel script cannot instantiate")
		return null
	var panel: Node = _panel_script.new()
	panel.name = "OpeningDecisionsHost"
	root.add_child(panel)
	if panel.has_signal("closed"):
		panel.connect("closed", Callable(self, "_on_closed"))
	if panel.has_signal("choice_applied"):
		panel.connect("choice_applied", Callable(self, "_on_applied"))
	panel.call("present", tag)
	return panel


func _free_panel(panel: Node) -> void:
	if panel == null or not is_instance_valid(panel):
		return
	panel.queue_free()


func _press(panel: Node, node_name: String) -> void:
	var btn := panel.find_child(node_name, true, false) as Button
	if btn == null:
		_fail("missing button %s" % node_name)
		return
	btn.pressed.emit()


func _mouse(pressed: bool, pos: Vector2) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	Input.parse_input_event(ev)
	Input.flush_buffered_events()


func _key(code: int) -> InputEventKey:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = code
	ev.physical_keycode = code
	return ev


func _test_panel_input() -> void:
	_domain.call("reset_for_test")
	_closed_n = 0
	_applied_n = 0
	var panel := _spawn("GER")
	if panel == null:
		_fail("GER panel spawn failed")
		return
	if not bool(panel.call("is_open")):
		_fail("panel did not open")
	var later := panel.find_child("BtnOpeningLater", true, false) as Button
	var host := panel.find_child("OpeningHost", true, false) as Control
	var dimmer := panel.find_child("OpeningDimmer", true, false) as ColorRect
	if later == null or host == null or dimmer == null:
		_fail("panel nodes missing")
		_free_panel(panel)
		await process_frame
		return
	var n_btns := 0
	for tag_choice in ["ger_four_year_plan", "ger_wehrmacht_ready", "ger_anticomintern"]:
		var b := panel.find_child("BtnOpeningChoice_%s" % tag_choice, true, false) as Button
		var tip := ""
		if b != null:
			tip = str(b.get_meta("eoa_opening_tooltip", "")).strip_edges()
		if b == null or tip.is_empty():
			_fail("missing choice button/tooltip %s" % tag_choice)
		else:
			n_btns += 1
	if n_btns == 3:
		_pass("GER panel has 3 tooled choices")
	if bool(panel.call("handle_key", _key(KEY_SPACE))):
		_fail("space was consumed")
	else:
		_pass("space passes through")
	if bool(panel.call("handle_key", _key(KEY_1))):
		_fail("key 1 was consumed")
	else:
		_pass("speed key 1 passes through")
	var pos := later.get_global_rect().get_center()
	_mouse(true, pos)
	later.pressed.emit()
	var held := bool(panel.call("is_holding_close_release"))
	var host_up := host.visible
	var blocks := dimmer.mouse_filter == Control.MOUSE_FILTER_STOP
	if not (held and host_up and blocks and _closed_n == 1 and not bool(panel.call("is_open"))):
		_fail("later click not guarded held=%s host=%s blocks=%s closed=%d open=%s" % [str(held), str(host_up), str(blocks), _closed_n, str(panel.call("is_open"))])
	else:
		_pass("Decide Later keeps blocker until release")
	_mouse(false, pos)
	await process_frame
	await process_frame
	if host.visible or bool(panel.call("is_holding_close_release")):
		_fail("blocker stayed after later release")
	elif host.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		_fail("host still STOP after close")
	else:
		_pass("close releases host IGNORE")
	var chip := panel.find_child("BtnOpeningChip", true, false) as Button
	if chip == null or not chip.visible:
		_fail("chip missing after later")
	else:
		_pass("reopen chip after Decide Later")
		chip.pressed.emit()
		if not bool(panel.call("is_open")):
			_fail("chip did not reopen")
		else:
			_pass("chip reopens the card")
	_free_panel(panel)
	await process_frame
	_domain.call("reset_for_test")
	_closed_n = 0
	_applied_n = 0
	panel = _spawn("ITA")
	if panel == null:
		_fail("ITA panel spawn failed")
		return
	_press(panel, "BtnOpeningChoice_ita_autarky_iri")
	if _applied_n != 1 or not bool(_domain.call("has_applied", "ITA")):
		_fail("ITA pick did not apply")
	elif _nmm("ITA", "factory_output") <= 0.0:
		_fail("ITA pick did not apply factory_output")
	else:
		_pass("ITA pick applies factory_output once")
	_free_panel(panel)
	await process_frame
	_domain.call("reset_for_test")


func _chip_up(panel: Node) -> bool:
	var chip := panel.find_child("BtnOpeningChip", true, false) as Button
	return chip != null and chip.visible


func _spawn_waiting(_tag: String) -> Node:
	if _panel_script == null or not _panel_script.can_instantiate():
		_fail("panel script cannot instantiate")
		return null
	var panel: Node = _panel_script.new()
	panel.name = "OpeningDecisionsHost"
	root.add_child(panel)
	if panel.has_signal("closed"):
		panel.connect("closed", Callable(self, "_on_closed"))
	if panel.has_signal("choice_applied"):
		panel.connect("choice_applied", Callable(self, "_on_applied"))
	return panel


func _emit_dimmer(dimmer: ColorRect, pressed: bool, pos: Vector2) -> void:
	if dimmer == null:
		return
	var ev := InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = pressed
	ev.position = pos
	ev.global_position = pos
	dimmer.gui_input.emit(ev)


func _test_ita_auto_present() -> void:
	_domain.call("reset_for_test")
	var ger := _spawn_waiting("GER")
	if ger == null:
		_fail("GER waiting spawn failed")
		return
	ger.call("set_test_overlay_open", false)
	ger.call("present_when_ready", "GER")
	await process_frame
	await process_frame
	await process_frame
	if not bool(ger.call("is_open")) or _chip_up(ger):
		_fail("GER did not auto-present the card without briefing")
	else:
		_pass("GER auto-presents when no briefing overlay")
	_free_panel(ger)
	await process_frame
	var panel := _spawn_waiting("ITA")
	if panel == null:
		_fail("ITA waiting spawn failed")
		return
	panel.call("set_test_overlay_open", true)
	panel.call("present_when_ready", "ITA")
	await process_frame
	await process_frame
	await process_frame
	if bool(panel.call("is_open")):
		_fail("ITA presented over a live briefing overlay")
	elif not bool(panel.call("is_waiting_to_present")):
		_fail("ITA did not wait for briefing")
	elif _chip_up(panel):
		_fail("ITA collapsed to Decide-Later chip while briefing was up")
	else:
		_pass("ITA waits on briefing instead of collapsing to chip")
	_mouse(true, Vector2(12, 12))
	var dimmer := panel.find_child("OpeningDimmer", true, false) as ColorRect
	_emit_dimmer(dimmer, true, Vector2(12, 12))
	if bool(panel.call("is_open")) or _chip_up(panel):
		_fail("ITA dimmer click-through during wait opened or chipped")
	else:
		_pass("ITA wait ignores dimmer click-through")
	_mouse(false, Vector2(12, 12))
	panel.call("set_test_overlay_open", false)
	await process_frame
	await process_frame
	if not bool(panel.call("is_open")):
		_fail("ITA did not auto-present after briefing closed")
	elif _chip_up(panel):
		_fail("ITA still on Decide-Later chip after briefing closed")
	else:
		_pass("ITA auto-presents the card after briefing")
	_mouse(true, Vector2(16, 16))
	_emit_dimmer(dimmer, true, Vector2(16, 16))
	_emit_dimmer(dimmer, false, Vector2(16, 16))
	_mouse(false, Vector2(16, 16))
	if not bool(panel.call("is_open")) or _chip_up(panel):
		_fail("ITA dimmer leftover press dismissed the card")
	else:
		_pass("ITA open-frame dimmer leftover does not dismiss")
	panel.call("skip_open_grace_for_test")
	_emit_dimmer(dimmer, true, Vector2(20, 20))
	_emit_dimmer(dimmer, false, Vector2(20, 20))
	if bool(panel.call("is_open")):
		_fail("fresh dimmer press+release after grace did not dismiss")
	elif not _chip_up(panel):
		_fail("fresh dimmer dismiss missing chip")
	else:
		_pass("fresh dimmer press+release after grace is Decide Later")
	_free_panel(panel)
	await process_frame
	_domain.call("reset_for_test")


func _test_tooltip_placement() -> void:
	if _panel_script == null or not _panel_script.can_instantiate():
		_fail("panel script cannot instantiate for tooltip")
		return
	var dummy: Node = _panel_script.new()
	dummy.name = "OpeningDecisionsHostTip"
	root.add_child(dummy)
	var vp := Rect2(0, 0, 1280, 800)
	var anc := Rect2(420, 240, 400, 40)
	var placed: Rect2 = dummy.call("tooltip_placement", anc, Vector2(280, 72), vp)
	if placed.position.x < 0.5 and placed.position.y < 0.5:
		_fail("tooltip pinned at (0, 0): %s" % str(placed))
	elif placed.position.y < 64.0:
		_fail("tooltip covers top bar y=%s" % str(placed.position.y))
	elif placed.position.x < 0.0 or placed.end.x > 1280.0 or placed.end.y > 800.0:
		_fail("tooltip outside 1280x800: %s" % str(placed))
	elif placed.position.distance_to(anc.position) > 420.0:
		_fail("tooltip far from choice %s vs %s" % [str(placed), str(anc)])
	else:
		_pass("tooltip anchored near choice inside 1280x800")
	var corner: Rect2 = dummy.call("tooltip_placement", Rect2(1180, 740, 80, 32), Vector2(300, 80), vp)
	if corner.position.x < 0.5 and corner.position.y < 0.5:
		_fail("corner tooltip at (0, 0)")
	elif corner.position.y < 64.0 or corner.end.x > 1280.0 or corner.end.y > 800.0:
		_fail("corner tooltip not clamped %s" % str(corner))
	else:
		_pass("corner tooltip clamped inside 1280x800 below top bar")
	dummy.queue_free()


func _test_confirm_toast() -> void:
	_domain.call("reset_for_test")
	_applied_n = 0
	var panel := _spawn("JAP")
	if panel == null:
		_fail("JAP panel spawn failed")
		return
	_press(panel, "BtnOpeningChoice_jap_zaibatsu_drive")
	await process_frame
	var toast := panel.find_child("OpeningConfirmToast", true, false) as Control
	var body := panel.find_child("OpeningConfirmToastLabel", true, false) as Label
	if toast == null or not bool(panel.call("toast_is_visible")):
		_fail("confirm toast missing after apply")
	elif toast.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		_fail("confirm toast mouse_filter=%s" % str(toast.mouse_filter))
	elif int(panel.call("toast_mouse_filter")) != Control.MOUSE_FILTER_IGNORE:
		_fail("toast_mouse_filter not IGNORE")
	elif body == null or not body.text.contains("Zaibatsu"):
		_fail("toast missing posture title: %s" % (body.text if body != null else ""))
	elif not str(panel.call("toast_text")).contains("Factory output"):
		_fail("toast missing effect line: %s" % str(panel.call("toast_text")))
	else:
		_pass("confirm toast shows title + effect and IGNORE")
	_free_panel(panel)
	await process_frame
	_domain.call("reset_for_test")


func _guide() -> Node:
	return root.get_node_or_null("FirstSessionGuide")


func _assert_no_guide_overlap(panel: Node, tag: String, phase: String) -> void:
	var guide := _guide()
	if guide == null:
		_fail("%s %s: FirstSessionGuide missing" % [tag, phase])
		return
	if not bool(panel.call("is_open")):
		_fail("%s %s: opening modal not open" % [tag, phase])
		return
	if not bool(guide.call("guide_card_visible")):
		_pass("%s %s: guide hidden while opening is up" % [tag, phase])
		return
	var modal_v: Variant = panel.call("modal_global_rect")
	var grect_v: Variant = guide.call("guide_card_global_rect")
	var modal: Rect2 = modal_v if modal_v is Rect2 else Rect2()
	var grect: Rect2 = grect_v if grect_v is Rect2 else Rect2()
	if modal.size.x < 1.0 or modal.size.y < 1.0:
		_fail("%s %s: modal rect empty %s" % [tag, phase, str(modal)])
		return
	if modal.intersects(grect):
		_fail("%s %s: overlap modal=%s guide=%s" % [tag, phase, str(modal), str(grect)])
	else:
		_pass("%s %s: zero intersection at 1280x800" % [tag, phase])


func _test_guide_overlap_1280() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 800))
	if root is Window:
		(root as Window).size = Vector2i(1280, 800)
	var guide := _guide()
	if guide == null or not guide.has_method("show_guide_card_for_test"):
		_fail("FirstSessionGuide autoload missing show_guide_card_for_test")
		return
	# Default `_player_tag()` is GER. After Opening Posture apply, `_eval_now`
	# hides a forced test card on the next TICK_S=0.25s `_process` tick because
	# this SceneTree has no WorldMap (`should_auto_start` is false). Slow
	# `--quick` frames exceed 0.25s, so GER (second in the loop) flakes
	# "guide cannot display after apply". Opening panel still calls `_eval_now`
	# synchronously on open/close, so overlap hide still works.
	guide.set_process(false)
	for tag in ["ITA", "GER"]:
		_domain.call("reset_for_test")
		var title := "WELCOME — YOU LEAD %s 1936" % tag
		guide.call("show_guide_card_for_test", title)
		await process_frame
		if not bool(guide.call("guide_card_visible")):
			_fail("%s test guide card did not show before opening" % tag)
			continue
		var panel := _spawn(tag)
		if panel == null:
			_fail("%s overlap spawn failed" % tag)
			continue
		await process_frame
		await process_frame
		_assert_no_guide_overlap(panel, tag, "auto-present")
		var later := panel.find_child("BtnOpeningLater", true, false) as Button
		if later == null:
			_fail("%s missing Decide Later" % tag)
			_free_panel(panel)
			await process_frame
			continue
		later.pressed.emit()
		await process_frame
		await process_frame
		if bool(panel.call("is_open")):
			_fail("%s Decide Later did not close the modal" % tag)
		guide.call("show_guide_card_for_test", title)
		await process_frame
		if bool(panel.call("is_open")):
			_fail("%s still open after Decide Later" % tag)
		elif not bool(guide.call("guide_card_visible")):
			_fail("%s guide cannot display after Decide Later" % tag)
		else:
			_pass("%s guide displays after Decide Later" % tag)
		var chip := panel.find_child("BtnOpeningChip", true, false) as Button
		if chip == null or not chip.visible:
			_fail("%s Opening chip missing after Decide Later" % tag)
			_free_panel(panel)
			await process_frame
			continue
		chip.pressed.emit()
		await process_frame
		await process_frame
		_assert_no_guide_overlap(panel, tag, "chip-reopen")
		var apply_id := "ita_autarky_iri" if tag == "ITA" else "ger_four_year_plan"
		_press(panel, "BtnOpeningChoice_%s" % apply_id)
		await process_frame
		await process_frame
		if bool(panel.call("is_open")):
			_fail("%s still open after apply" % tag)
		guide.call("show_guide_card_for_test", title)
		await process_frame
		if not bool(guide.call("guide_card_visible")):
			_fail("%s guide cannot display after apply" % tag)
		else:
			_pass("%s guide displays after apply" % tag)
		_free_panel(panel)
		await process_frame
	guide.set_process(true)
	_domain.call("reset_for_test")

