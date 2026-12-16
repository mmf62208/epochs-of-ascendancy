extends SceneTree

## DAD-BUILD-1A. Switch off matches main. Switch on offers Japan 1936 only.
## Loads DadBuild at runtime so a base without that file prints RESULT=FAIL
## (DadBuild.gd missing) instead of a parse error.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessDadBuild1Test.gd

const FULL_NATIONS: PackedStringArray = ["GER", "ENG", "FRA", "JAP", "USA", "SOV", "ITA", "POL"]
const FULL_ERAS: PackedStringArray = ["1918", "1936", "2026"]
const BEGIN_OFF := "Begin · Germany · 1936"
const BEGIN_ON := "Begin · Japan · 1936"
const SUB_OFF := "The world is live. Click a playable country on the map, pick a date, or load a save."
const SUB_ON := "Click Begin to start as Japan, 1 January 1936, or load a save."
const STATUS_OFF := "Not a playable country — pick GER/ENG/FRA/JAP/USA/SOV/ITA/POL on the map."
const STATUS_ON := "Not a playable country — pick Japan on the map."
const HINT_OFF := "GER Maginot is the F5 default. Pick a nation and era."
const HINT_ON := "Play as Japan, 1 January 1936."
const DAD_PATH := "res://data/settings/dad_build.json"
const BAR_SRC := "res://scripts/ui/TopInfoBar.gd"
const PRIMARY: PackedStringArray = [
	"ProductionButton", "LeadersButton", "TechnologyButton", "DiplomacyButton", "AgentsButton",
]

var _failures: int = 0
var _db: GDScript = null
var _title_scr: GDScript = null
var _menu_scr: GDScript = null
var _spawned: Array[Node] = []


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDadBuild1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDadBuild1Test: ", msg)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	DisplayServer.window_set_size(Vector2i(1280, 800))
	if root != null:
		root.size = Vector2i(1280, 800)
	OS.set_environment("EOA_DAD_BUILD", "")
	ProjectSettings.set_setting("eoa/dad_build", false)
	_db = load("res://scripts/core/DadBuild.gd") as GDScript
	if _db == null:
		_fail("DadBuild.gd missing")
		_finish(t0)
		return
	_title_scr = load("res://scripts/ui/LivingTitleBoot.gd") as GDScript
	_menu_scr = load("res://scripts/ui/MainMenu.gd") as GDScript
	if _title_scr == null or _menu_scr == null:
		_fail("LivingTitleBoot or MainMenu missing")
		_finish(t0)
		return
	_case_f()
	await _case_a()
	_case_d(false)
	ProjectSettings.set_setting("eoa/dad_build", true)
	_db.call("reset_for_test")
	await _case_b()
	await _case_c()
	_case_d(true)
	await _case_e()
	await _free_spawned()
	_case_g()
	_case_h()
	_finish(t0)


func _finish(t0: int) -> void:
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessDadBuild1Test: seconds=%.3f" % sec)
	print("HeadlessDadBuild1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDadBuild1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _on() -> bool:
	return bool(_db.call("is_on"))


func _case_f() -> void:
	var shipped := FileAccess.get_file_as_string(DAD_PATH)
	if shipped.is_empty():
		_fail("case f shipped file empty or missing")
	else:
		var shipped_err := str(_db.call("json_text_error", shipped))
		var load_err := str(_db.call("load_error"))
		if not shipped_err.is_empty() or not load_err.is_empty():
			_fail("case f shipped file rejected: json='%s' load='%s'" % [shipped_err, load_err])
		else:
			_pass("case f shipped dad_build.json passes")
	_expect_err("missing key", {"eras": [1936], "default_nation": "JAP"}, "missing key 'nations'")
	_expect_err("empty nations", {"nations": [], "eras": [1936], "default_nation": "JAP"}, "nations is empty")
	_expect_err("unknown tag", {"nations": ["XXX"], "eras": [1936], "default_nation": "XXX"}, "nation 'XXX' is not in LIVING_TITLE_NATIONS")
	_expect_err("default not in nations", {"nations": ["JAP"], "eras": [1936], "default_nation": "GER"}, "default_nation 'GER' is not in nations")
	_expect_err("eras not subset", {"nations": ["JAP"], "eras": [1940], "default_nation": "JAP"}, "era 1940 is not in [1918, 1936, 2026]")
	_expect_err("non-array", {"nations": "JAP", "eras": [1936], "default_nation": "JAP"}, "nations is not an array")
	var bad_json := str(_db.call("json_text_error", "{"))
	if "invalid JSON" not in bad_json or not bad_json.begins_with("res://data/settings/dad_build.json:"):
		_fail("case f invalid JSON text='%s'" % bad_json)
	else:
		_pass("case f invalid JSON")
	var missing := str(_db.call("missing_file_error", "res://data/settings/dad_build_missing_1a.json"))
	if "file missing" not in missing or "dad_build_missing_1a.json" not in missing:
		_fail("case f missing file text='%s'" % missing)
	else:
		_pass("case f missing file")


func _expect_err(label: String, doc: Dictionary, needle: String) -> void:
	var err := str(_db.call("schema_error", doc))
	if err.is_empty() or needle not in err or not err.begins_with("res://data/settings/dad_build.json:"):
		_fail("case f %s text='%s'" % [label, err])
		return
	_pass("case f %s" % label)


func _case_a() -> void:
	if _on() or str(_db.call("default_nation")) != "GER" or not bool(_db.call("shows_tutorial")):
		_fail("case a switch off default nation=%s on=%s tutorial=%s" % [
			str(_db.call("default_nation")), str(_on()), str(_db.call("shows_tutorial"))
		])
	elif bool(_db.call("hide", "systems")) or bool(_db.call("hide", "tutorial")) or bool(_db.call("hide", "more")):
		_fail("case a hide() is true while the switch is off")
	else:
		_pass("case a is_on false, default GER, tutorial shown, nothing hidden")
	if not _same_array("title_nations") or not _same_array("eras"):
		_fail("case a off accessor did not return the caller's array")
	else:
		_pass("case a off accessors return the same array")
	if not _consts_intact():
		_fail("case a LIVING_TITLE_NATIONS / LIVING_CC_NATIONS / eras changed")
	else:
		_pass("case a nation and era consts unchanged")
	var facts := _facts("XXX")
	if str(facts.get("player_tag", "")) != "GER" or not bool(facts.get("defaulted", false)):
		_fail("case a facts XXX -> %s defaulted=%s" % [str(facts.get("player_tag", "")), str(facts.get("defaulted", false))])
	elif not _array_is(facts.get("nations", []), FULL_NATIONS) or not _array_is(facts.get("eras", []), FULL_ERAS):
		_fail("case a facts lists %s / %s" % [str(facts.get("nations", [])), str(facts.get("eras", []))])
	else:
		_pass("case a living_campaign_pick_facts(XXX) -> GER defaulted")
	var title := await _spawn_title()
	if title == null:
		_fail("case a title did not spawn")
		return
	if not _pack_eq(_button_texts(title, FULL_NATIONS), FULL_NATIONS):
		_fail("case a title nations %s" % _join(_button_texts(title, FULL_NATIONS)))
	elif not _pack_eq(_button_texts(title, FULL_ERAS), FULL_ERAS):
		_fail("case a title eras %s" % _join(_button_texts(title, FULL_ERAS)))
	elif _begin_text(title) != BEGIN_OFF:
		_fail("case a begin '%s'" % _begin_text(title))
	elif _label_text(title, "LivingTitleSubtitle") != SUB_OFF:
		_fail("case a subtitle changed")
	elif title.find_child("SystemTogglesHeader", true, false) == null or _toggle_count(title) < 1:
		_fail("case a SYSTEMS toggles missing")
	elif title.find_child("BtnTutorial", true, false) == null or title.find_child("BtnTutorialSubline", true, false) == null:
		_fail("case a tutorial button missing")
	elif _parent_count(title, "GER") != 4 or _parent_count(title, "1918") != 3:
		_fail("case a row layout nations=%d eras=%d" % [_parent_count(title, "GER"), _parent_count(title, "1918")])
	else:
		_pass("case a title nations, eras, SYSTEMS, tutorial, Begin · Germany · 1936")
	title.call("select_from_province", 0)
	if _status_with(title, "Not a playable country") != STATUS_OFF:
		_fail("case a status '%s'" % _status_with(title, "Not a playable country"))
	else:
		_pass("case a not-playable status lists the eight nations")
	var ids := _owner_ids()
	var jap := str(_title_scr.call("playable_tag_from_province", ids["jap"]))
	var ger := str(_title_scr.call("playable_tag_from_province", ids["ger"]))
	if int(ids["jap"]) <= 0 or int(ids["ger"]) <= 0 or jap != "JAP" or ger != "GER":
		_fail("case a province tags jap=%s(%s) ger=%s(%s)" % [jap, str(ids["jap"]), ger, str(ids["ger"])])
	else:
		_pass("case a province pick JAP and GER")
	await _free_spawned()
	var menu := await _spawn_menu()
	if menu == null:
		_fail("case a menu did not spawn")
		return
	var block := menu.find_child("NewGameBlock", true, false)
	if block == null or not _pack_eq(_button_texts(block, FULL_NATIONS), FULL_NATIONS):
		_fail("case a CC nations %s" % _join(_button_texts(block, FULL_NATIONS)))
	elif not _pack_eq(_button_texts(block, FULL_ERAS), FULL_ERAS):
		_fail("case a CC eras %s" % _join(_button_texts(block, FULL_ERAS)))
	elif _label_text(menu, "CampaignHint") != HINT_OFF:
		_fail("case a campaign hint '%s'" % _label_text(menu, "CampaignHint"))
	elif menu.find_child("BtnTutorial", true, false) == null:
		_fail("case a CC tutorial missing")
	elif _button_with_text(menu, "Trade Market") == null:
		_fail("case a Trade Market missing")
	elif "GER/ENG/FRA" not in str(menu.call("first_session_help_text")):
		_fail("case a help lost GER/ENG/FRA")
	else:
		_pass("case a Command Center eight nations, tutorial, Trade Market, help text")
	await _free_spawned()


func _case_b() -> void:
	if not _on() or str(_db.call("default_nation")) != "JAP" or not bool(_db.call("shows_tutorial")):
		_fail("case b on=%s default=%s tutorial=%s" % [str(_on()), str(_db.call("default_nation")), str(_db.call("shows_tutorial"))])
		return
	var title := await _spawn_title()
	if title == null:
		_fail("case b title did not spawn")
		return
	var nations := _button_texts(title, FULL_NATIONS)
	var eras := _button_texts(title, FULL_ERAS)
	if not _pack_eq(nations, PackedStringArray(["JAP"])):
		_fail("case b title nations %s" % _join(nations))
	elif not _pack_eq(eras, PackedStringArray(["1936"])):
		_fail("case b title eras %s" % _join(eras))
	elif _begin_text(title) != BEGIN_ON:
		_fail("case b begin '%s'" % _begin_text(title))
	elif _label_text(title, "LivingTitleSubtitle") != SUB_ON:
		_fail("case b subtitle '%s'" % _label_text(title, "LivingTitleSubtitle"))
	elif title.find_child("SystemTogglesHeader", true, false) != null or _toggle_count(title) != 0:
		_fail("case b SYSTEMS still built")
	elif title.find_child("BtnTutorial", true, false) == null or title.find_child("BtnTutorialSubline", true, false) == null:
		_fail("case b tutorial missing")
	elif _parent_count(title, "JAP") != 1 or _parent_count(title, "1936") != 1:
		_fail("case b row layout jap=%d era=%d" % [_parent_count(title, "JAP"), _parent_count(title, "1936")])
	else:
		_pass("case b title is Japan 1936 only, no SYSTEMS, tutorial present")
	var ids := _owner_ids()
	var jap := str(_title_scr.call("playable_tag_from_province", ids["jap"]))
	var ger := str(_title_scr.call("playable_tag_from_province", ids["ger"]))
	if jap != "JAP" or ger != "":
		_fail("case b province tags jap=%s ger=%s" % [jap, ger])
	else:
		_pass("case b Japanese province stays JAP, German province is not playable")
	title.call("select_from_province", int(ids["ger"]))
	var status := _status_with(title, "Not a playable country")
	if status != STATUS_ON or "GER" in status or "ENG" in status or "FRA" in status:
		_fail("case b status '%s'" % status)
	else:
		_pass("case b status names only Japan")
	var facts := _facts("GER")
	var got_nations: Variant = facts.get("nations", [])
	if str(facts.get("player_tag", "")) != "JAP" or not bool(facts.get("defaulted", false)) or not _array_is(got_nations, PackedStringArray(["JAP"])):
		_fail("case b facts GER -> tag=%s defaulted=%s nations=%s" % [
			str(facts.get("player_tag", "")), str(facts.get("defaulted", false)), str(got_nations)
		])
	elif not _array_is(facts.get("eras", []), PackedStringArray(["1936"])):
		_fail("case b facts eras %s" % str(facts.get("eras", [])))
	else:
		_pass("case b living_campaign_pick_facts(GER) -> JAP defaulted")
	var blob: Variant = title.call("commit_setup_toggles")
	if not (blob is Dictionary):
		_fail("case b commit_setup_toggles did not return a dictionary")
	else:
		_pass("case b commit_setup_toggles works with no boxes")
	await _free_spawned()


func _case_c() -> void:
	var menu := await _spawn_menu()
	if menu == null:
		_fail("case c menu did not spawn")
		return
	var block := menu.find_child("NewGameBlock", true, false)
	if block == null or not (block as CanvasItem).visible:
		_fail("case c NewGameBlock hidden")
	elif not _pack_eq(_button_texts(block, FULL_NATIONS), PackedStringArray(["JAP"])):
		_fail("case c CC nations %s" % _join(_button_texts(block, FULL_NATIONS)))
	elif not _pack_eq(_button_texts(block, FULL_ERAS), PackedStringArray(["1936"])):
		_fail("case c CC eras %s" % _join(_button_texts(block, FULL_ERAS)))
	elif _label_text(menu, "CampaignHint") != HINT_ON:
		_fail("case c hint '%s'" % _label_text(menu, "CampaignHint"))
	elif menu.find_child("BtnTutorial", true, false) == null:
		_fail("case c tutorial button missing")
	elif _button_with_text(menu, "Trade Market") != null:
		_fail("case c Trade Market still present")
	else:
		_pass("case c Command Center is Japan 1936, no Trade Market, tutorial present")
	var help := str(menu.call("first_session_help_text"))
	if "GER/ENG/FRA" in help or "Japan" not in help or "1936" not in help:
		_fail("case c help '%s'" % help)
	else:
		_pass("case c help text has no GER/ENG/FRA")
	await _free_spawned()


func _case_d(dad_on: bool) -> void:
	var dbg := load("res://scripts/ui/DebugOverlay.gd") as GDScript
	if dbg == null:
		_fail("case d DebugOverlay missing")
		return
	var allowed := bool(dbg.call("dev_menu_allowed_for", true, true))
	if dad_on:
		if allowed:
			_fail("case d dev_menu_allowed_for(true, true) is true while dad build is on")
		else:
			_pass("case d dev menu forced off")
	elif not allowed:
		_fail("case d dev_menu_allowed_for(true, true) is false while dad build is off")
	else:
		_pass("case d dev menu allowed when the switch is off")


func _case_e() -> void:
	var src := ""
	if FileAccess.file_exists(BAR_SRC):
		src = FileAccess.get_file_as_string(BAR_SRC)
	if src.count("hide(\"signal_graph\")") < 2 or src.count("hide(\"more\")") < 2:
		_fail("case e TopInfoBar source guards missing")
	elif not bool(_db.call("hide", "signal_graph")) or not bool(_db.call("hide", "more")):
		_fail("case e hide(signal_graph/more) is false while the switch is on")
	else:
		_pass("case e source guards and hide(signal_graph)/hide(more)")
	var bar := await _spawn_bar()
	if bar == null:
		_fail("case e TopInfoBar did not spawn")
		return
	var more := bar.find_child("NavOverflowMenu", true, false)
	if more != null and more is CanvasItem and (more as CanvasItem).visible:
		_fail("case e More button visible")
	else:
		_pass("case e More button hidden or absent")
	var i := 0
	var primary_ok := true
	while i < PRIMARY.size():
		var btn := bar.find_child(PRIMARY[i], true, false) as CanvasItem
		if btn == null or not btn.visible:
			primary_ok = false
			_fail("case e primary %s missing" % PRIMARY[i])
		i += 1
	if primary_ok:
		_pass("case e Prod / Lead / Tech / Dipl / Agnt stay visible")
	await _tap_f11()
	bar.call("_toggle_signal_graph_safe")
	await process_frame
	var graph := root.find_child("SignalGraphHarness", true, false)
	if graph != null:
		_fail("case e F11 created SignalGraphHarness")
	else:
		_pass("case e F11 does not create SignalGraphHarness")
	await _free_spawned()


func _case_g() -> void:
	ProjectSettings.set_setting("eoa/dad_build", false)
	OS.set_environment("EOA_DAD_BUILD", "1")
	if not _on():
		_fail("case g EOA_DAD_BUILD=1 did not turn the switch on (feature=%s)" % str(OS.has_feature("dad_build")))
	else:
		_pass("case g env EOA_DAD_BUILD=1")
	OS.set_environment("EOA_DAD_BUILD", "")
	if _on():
		_fail("case g switch stayed on after the env was cleared")
	else:
		_pass("case g env cleared")


func _case_h() -> void:
	ProjectSettings.set_setting("eoa/dad_build", false)
	OS.set_environment("EOA_DAD_BUILD", "")
	if _on() or str(_db.call("default_nation")) != "GER" or not bool(_db.call("shows_tutorial")):
		_fail("case h leaked on=%s default=%s" % [str(_on()), str(_db.call("default_nation"))])
	elif not _same_array("title_nations") or not _same_array("eras"):
		_fail("case h off accessor identity lost")
	else:
		var facts := _facts("XXX")
		if str(facts.get("player_tag", "")) != "GER" or not bool(facts.get("defaulted", false)):
			_fail("case h facts XXX -> %s" % str(facts.get("player_tag", "")))
		elif not _consts_intact():
			_fail("case h consts changed")
		else:
			_pass("case h switch off again: GER default, same lists, consts intact")


func _facts(tag: String) -> Dictionary:
	var raw: Variant = _menu_scr.call("living_campaign_pick_facts", tag)
	if raw is Dictionary:
		return raw
	return {}


func _consts_intact() -> bool:
	return _const_pack(_title_scr, "LIVING_TITLE_NATIONS") == FULL_NATIONS \
		and _const_pack(_title_scr, "LIVING_TITLE_ERAS") == FULL_ERAS \
		and _const_pack(_menu_scr, "LIVING_CC_NATIONS") == FULL_NATIONS \
		and _const_pack(_menu_scr, "LIVING_CC_ERAS") == FULL_ERAS


func _const_pack(scr: GDScript, key: String) -> PackedStringArray:
	var out := PackedStringArray()
	if scr == null:
		return out
	var raw: Variant = scr.get_script_constant_map().get(key, [])
	if raw is Array:
		for item in raw:
			out.append(str(item))
	return out


func _same_array(method: String) -> bool:
	var marker: Array = ["__dad_off_marker__"]
	var got: Variant = _db.call(method, marker)
	if not (got is Array):
		return false
	var arr: Array = got
	arr.append("__mut__")
	var same := marker.size() == 2 and str(marker[1]) == "__mut__"
	if marker.size() > 1:
		marker.pop_back()
	return same


func _array_is(raw: Variant, expect: PackedStringArray) -> bool:
	if not (raw is Array):
		return false
	var got := PackedStringArray()
	for item in raw:
		got.append(str(item))
	return _pack_eq(got, expect)


func _spawn_title() -> Node:
	var node: Node = _title_scr.new()
	if node == null:
		return null
	node.name = "LivingTitleBoot"
	root.add_child(node)
	_spawned.append(node)
	await process_frame
	await process_frame
	return node


func _spawn_menu() -> Node:
	var node: Node = _menu_scr.new()
	if node == null:
		return null
	node.name = "MainMenu"
	node.set_meta("eoa_opened_from_living_title", true)
	root.add_child(node)
	_spawned.append(node)
	await process_frame
	await process_frame
	return node


func _spawn_bar() -> Node:
	var world := Node.new()
	world.name = "DadBarWorld"
	root.add_child(world)
	current_scene = world
	_spawned.append(world)
	var layer := CanvasLayer.new()
	layer.name = "UILayer"
	layer.layer = 110
	world.add_child(layer)
	var packed: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if packed == null:
		_fail("TopInfoBar.tscn missing")
		return null
	var inst: Node = packed.instantiate()
	if inst == null:
		_fail("TopInfoBar instantiate failed")
		return null
	inst.name = "TopInfoBar"
	layer.add_child(inst)
	await process_frame
	await process_frame
	await process_frame
	return inst


func _free_spawned() -> void:
	for node in _spawned:
		if node != null and is_instance_valid(node):
			if str(node.name).begins_with("LivingTitleBoot"):
				node.name = "LivingTitleBootGone"
			node.queue_free()
	_spawned.clear()
	await process_frame
	await process_frame


func _owner_ids() -> Dictionary:
	var mm := root.get_node_or_null("/root/MapManager")
	var out := {"jap": 0, "ger": 0}
	if mm == null:
		_fail("MapManager missing")
		return out
	_ensure_owner(mm, 910001, "JAP")
	_ensure_owner(mm, 910002, "GER")
	mm.call("_invalidate_owner_index")
	out["jap"] = _first_owner(mm, "JAP")
	out["ger"] = _first_owner(mm, "GER")
	return out


func _ensure_owner(mm: Node, pid: int, tag: String) -> void:
	if _first_owner(mm, tag) > 0:
		return
	if mm.has_method("add_editor_province_from_fields"):
		mm.call("add_editor_province_from_fields", pid, tag, tag, {})
		return
	var scr := load("res://scripts/data/Province.gd") as GDScript
	if scr == null:
		return
	var prov: Object = scr.new()
	prov.set("id", pid)
	prov.set("owner_tag", tag)
	var bag_v: Variant = mm.get("_provinces")
	if bag_v is Dictionary:
		var bag: Dictionary = bag_v
		bag[pid] = prov
		mm.call("_invalidate_owner_index")


func _first_owner(mm: Node, tag: String) -> int:
	var owned: Variant = mm.call("get_provinces_by_owner", tag)
	if owned is Array and not (owned as Array).is_empty():
		return int((owned as Array)[0])
	return 0


func _button_texts(host: Node, allowed: PackedStringArray) -> PackedStringArray:
	var out := PackedStringArray()
	if host == null:
		return out
	var nodes: Array[Node] = host.find_children("*", "Button", true, false)
	for node in nodes:
		var btn := node as Button
		if btn != null and allowed.has(btn.text):
			out.append(btn.text)
	return out


func _button_with_text(host: Node, text: String) -> Button:
	if host == null:
		return null
	var nodes: Array[Node] = host.find_children("*", "Button", true, false)
	for node in nodes:
		var btn := node as Button
		if btn != null and btn.text == text:
			return btn
	return null


func _parent_count(host: Node, text: String) -> int:
	var btn := _button_with_text(host, text)
	if btn == null or btn.get_parent() == null:
		return -1
	return btn.get_parent().get_child_count()


func _begin_text(host: Node) -> String:
	var btn := host.find_child("LivingTitleBegin", true, false) as Button
	if btn == null:
		return ""
	return btn.text


func _label_text(host: Node, node_name: String) -> String:
	if host == null:
		return ""
	var lbl := host.find_child(node_name, true, false) as Label
	if lbl == null:
		return ""
	return lbl.text


func _status_with(host: Node, needle: String) -> String:
	var nodes: Array[Node] = host.find_children("*", "Label", true, false)
	for node in nodes:
		var lbl := node as Label
		if lbl != null and needle in lbl.text:
			return lbl.text
	return ""


func _toggle_count(host: Node) -> int:
	var n := 0
	var nodes: Array[Node] = host.find_children("*", "CheckBox", true, false)
	for node in nodes:
		if str(node.name).begins_with("SystemToggle_"):
			n += 1
	return n


func _pack_eq(got: PackedStringArray, expect: PackedStringArray) -> bool:
	if got.size() != expect.size():
		return false
	var i := 0
	while i < got.size():
		if got[i] != expect[i]:
			return false
		i += 1
	return true


func _join(parts: PackedStringArray) -> String:
	return "|".join(parts)


func _tap_f11() -> void:
	var key := InputEventKey.new()
	key.device = 0
	key.keycode = KEY_F11
	key.physical_keycode = KEY_F11
	key.key_label = KEY_F11
	key.pressed = true
	key.echo = false
	root.push_input(key)
	await process_frame
	var up := key.duplicate() as InputEventKey
	up.pressed = false
	root.push_input(up)
	await process_frame
