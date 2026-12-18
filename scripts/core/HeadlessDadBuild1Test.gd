extends SceneTree

## DAD-BUILD-1A. Switch off matches main. Switch on offers GER, JAP, ITA; default Italy.
## Loads DadBuild at runtime so a base without that file prints RESULT=FAIL
## (DadBuild.gd missing) instead of a parse error.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessDadBuild1Test.gd

const FULL_NATIONS: PackedStringArray = ["GER", "ENG", "FRA", "JAP", "USA", "SOV", "ITA", "POL"]
const FULL_ERAS: PackedStringArray = ["1918", "1936", "2026"]
const BEGIN_OFF := "Begin · Germany · 1936"
const BEGIN_ON := "Begin · Italy · 1936"
const SUB_OFF := "The world is live. Click a playable country on the map, pick a date, or load a save."
const SUB_ON := "Click Begin to start as Italy, 1 January 1936, or pick Germany or Japan, or load a save."
const STATUS_OFF := "Not a playable country — pick GER/ENG/FRA/JAP/USA/SOV/ITA/POL on the map."
const STATUS_ON := "Not a playable country — pick Germany, Japan, or Italy on the map."
const HINT_OFF := "GER Maginot is the F5 default. Pick a nation and era."
const HINT_ON := "Play as Italy, 1 January 1936. Germany, Japan, or Italy."
const DAD_NATIONS: PackedStringArray = ["GER", "JAP", "ITA"]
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
	await _case_i()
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
	if not _on() or str(_db.call("default_nation")) != "ITA" or not bool(_db.call("shows_tutorial")):
		_fail("case b on=%s default=%s tutorial=%s" % [str(_on()), str(_db.call("default_nation")), str(_db.call("shows_tutorial"))])
	var title := await _spawn_title()
	if title == null:
		_fail("case b title did not spawn")
		return
	var nations := _button_texts(title, FULL_NATIONS)
	var eras := _button_texts(title, FULL_ERAS)
	if not _pack_eq(nations, DAD_NATIONS):
		_fail("case b title nations %s" % _join(nations))
	elif not _pack_eq(eras, PackedStringArray(["1936"])):
		_fail("case b title eras %s" % _join(eras))
	elif str(title.get("_tag")) != "ITA":
		_fail("case b preselected tag %s" % str(title.get("_tag")))
	elif _begin_text(title) != BEGIN_ON:
		_fail("case b begin '%s'" % _begin_text(title))
	elif _label_text(title, "LivingTitleSubtitle") != SUB_ON:
		_fail("case b subtitle '%s'" % _label_text(title, "LivingTitleSubtitle"))
	elif title.find_child("SystemTogglesHeader", true, false) != null or _toggle_count(title) != 0:
		_fail("case b SYSTEMS still built")
	elif title.find_child("BtnTutorial", true, false) == null or title.find_child("BtnTutorialSubline", true, false) == null:
		_fail("case b tutorial missing")
	elif _parent_count(title, "GER") != 3 or _parent_count(title, "1936") != 1:
		_fail("case b row layout ger=%d era=%d" % [_parent_count(title, "GER"), _parent_count(title, "1936")])
	else:
		_pass("case b title is GER, JAP, ITA, Italy preselected, 1936 only, no SYSTEMS, tutorial present")
	var ids := _owner_ids()
	var jap := str(_title_scr.call("playable_tag_from_province", ids["jap"]))
	var ger := str(_title_scr.call("playable_tag_from_province", ids["ger"]))
	var ita := str(_title_scr.call("playable_tag_from_province", ids["ita"]))
	var fra := str(_title_scr.call("playable_tag_from_province", ids["fra"]))
	if jap != "JAP" or ger != "GER" or ita != "ITA" or fra != "":
		_fail("case b province tags jap=%s ger=%s ita=%s fra=%s" % [jap, ger, ita, fra])
	else:
		_pass("case b GER, JAP and ITA provinces are playable; FRA is not")
	title.call("select_from_province", int(ids["fra"]))
	var status := _status_with(title, "Not a playable country")
	if status != STATUS_ON:
		_fail("case b status '%s'" % status)
	else:
		_pass("case b status names Germany, Japan, or Italy")
	var facts := _facts("XXX")
	var got_nations: Variant = facts.get("nations", [])
	if str(facts.get("player_tag", "")) != "ITA" or not bool(facts.get("defaulted", false)) or not _array_is(got_nations, DAD_NATIONS):
		_fail("case b facts XXX -> tag=%s defaulted=%s nations=%s" % [
			str(facts.get("player_tag", "")), str(facts.get("defaulted", false)), str(got_nations)
		])
	elif not _array_is(facts.get("eras", []), PackedStringArray(["1936"])):
		_fail("case b facts eras %s" % str(facts.get("eras", [])))
	else:
		_pass("case b living_campaign_pick_facts(XXX) -> ITA defaulted, nations GER JAP ITA")
	var kept := _facts("GER")
	if str(kept.get("player_tag", "")) != "GER" or bool(kept.get("defaulted", false)):
		_fail("case b facts GER -> tag=%s defaulted=%s" % [str(kept.get("player_tag", "")), str(kept.get("defaulted", false))])
	else:
		_pass("case b living_campaign_pick_facts(GER) stays GER")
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
	elif not _pack_eq(_button_texts(block, FULL_NATIONS), DAD_NATIONS):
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
		_pass("case c Command Center is GER, JAP, ITA, Italy default, no Trade Market, tutorial present")
	var help := str(menu.call("first_session_help_text"))
	if "GER/ENG/FRA" in help or "Germany" not in help or "Japan" not in help or "Italy" not in help or "1936" not in help:
		_fail("case c help '%s'" % help)
	elif "pick Japan" in help or "start as Japan" in help or "play as Japan" in help:
		_fail("case c help still Japan-only '%s'" % help)
	else:
		_pass("case c help names Germany, Japan, and Italy, default Italy")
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


## Italy has a dad-build guide. Germany and Japan guides stay as they are.
func _case_i() -> void:
	var domain := load("res://scripts/core/TutorialGuideDomain.gd") as GDScript
	if domain == null:
		_fail("case i TutorialGuideDomain missing")
		return
	if domain.has_method("reset_for_test"):
		domain.call("reset_for_test")
	var ger_spec := _as_dict(domain.call("spec_for", "GER", true))
	var jap_spec := _as_dict(domain.call("spec_for", "JAP", true))
	var ita_spec := _as_dict(domain.call("spec_for", "ITA", true))
	var jap_off := _as_dict(domain.call("spec_for", "JAP", false))
	var ita_off := _as_dict(domain.call("spec_for", "ITA", false))
	var ger_steps := _steps_of(ger_spec)
	var jap_steps := _steps_of(jap_spec)
	var jap_off_steps := _steps_of(jap_off)
	var ita_steps := _steps_of(ita_spec)
	var ita_off_steps := _steps_of(ita_off)
	var ger_tag := _spec_player(ger_spec)
	var jap_tag := _spec_player(jap_spec)
	var ita_tag := _spec_player(ita_spec)
	var ita_off_tag := _spec_player(ita_off)
	var schema := ""
	if domain.has_method("schema_error"):
		schema = str(domain.call("schema_error", ita_spec))
	if ger_tag != "GER" or ger_steps.size() != 12:
		_fail("case i GER dad spec tag=%s steps=%d" % [ger_tag, ger_steps.size()])
	elif jap_tag != "JAP" or jap_steps.size() != 7:
		_fail("case i JAP dad spec tag=%s steps=%d" % [jap_tag, jap_steps.size()])
	elif jap_off_steps.size() != 12 or _spec_player(jap_off) != "GER":
		_fail("case i JAP switch-off spec tag=%s steps=%d" % [_spec_player(jap_off), jap_off_steps.size()])
	elif ita_spec.is_empty() or ita_tag != "ITA" or not schema.is_empty():
		_fail("case i ITA dad spec tag=%s steps=%d schema=%s" % [ita_tag, ita_steps.size(), schema])
	elif ita_off_tag != "GER" or ita_off_steps.size() != 12:
		_fail("case i ITA switch-off spec tag=%s steps=%d" % [ita_off_tag, ita_off_steps.size()])
	elif not bool(domain.call("has_guide_for", "GER", true)) or not bool(domain.call("has_guide_for", "JAP", true)) or not bool(domain.call("has_guide_for", "ITA", true)):
		_fail("case i has_guide_for dad lost GER/JAP/ITA")
	elif bool(domain.call("has_guide_for", "ITA", false)):
		_fail("case i has_guide_for ITA is true with the switch off")
	else:
		_pass("case i GER 12 and JAP 7 unchanged; ITA dad spec is valid")
	var guides: Variant = _db.call("guide_nations")
	if not _array_is(guides, PackedStringArray(["GER", "ITA", "JAP"])):
		_fail("case i guide_nations %s" % str(guides))
	else:
		_pass("case i guide_nations is GER, ITA, JAP")
	var fresh := _as_dict(domain.call("empty_progress"))
	var jap_auto := _as_dict(domain.call("dad_autostart_progress", _guide_snap("JAP"), fresh))
	var ita_auto := _as_dict(domain.call("dad_autostart_progress", _guide_snap("ITA"), fresh))
	var ger_auto := _as_dict(domain.call("dad_autostart_progress", _guide_snap("GER"), fresh))
	if not bool(jap_auto.get("answered", false)) or not bool(jap_auto.get("enabled", false)):
		_fail("case i JAP autostart answered=%s enabled=%s" % [str(jap_auto.get("answered", false)), str(jap_auto.get("enabled", false))])
	elif not bool(ita_auto.get("answered", false)) or not bool(ita_auto.get("enabled", false)):
		_fail("case i ITA autostart answered=%s enabled=%s" % [str(ita_auto.get("answered", false)), str(ita_auto.get("enabled", false))])
	elif bool(ger_auto.get("enabled", false)):
		_fail("case i GER autostart leaked")
	else:
		_pass("case i ITA and JAP autostart; GER does not")
	if bool(domain.call("should_show_prompt", _guide_snap("ITA"), fresh)):
		_fail("case i ITA prompt is shown")
	elif not bool(domain.call("should_show_prompt", _guide_snap("GER"), fresh)):
		_fail("case i GER prompt missing")
	else:
		_pass("case i ITA has no prompt; GER prompt unchanged")
	var enabled: Dictionary = fresh.duplicate(true)
	enabled["answered"] = true
	enabled["enabled"] = true
	var ita_live := _guide_snap("ITA")
	ita_live["guide_active"] = true
	var ita_card := _as_dict(domain.call("evaluate", ita_live, enabled))
	var ger_card := _as_dict(domain.call("evaluate", _guide_snap("GER"), enabled))
	if not bool(ita_card.get("visible", false)) or str(ita_card.get("step_id", "")) != "welcome":
		_fail("case i ITA welcome visible=%s step=%s" % [str(ita_card.get("visible", false)), str(ita_card.get("step_id", ""))])
	elif not bool(ger_card.get("visible", false)) or str(ger_card.get("step_id", "")) != "welcome":
		_fail("case i GER card visible=%s step=%s" % [str(ger_card.get("visible", false)), str(ger_card.get("step_id", ""))])
	elif not bool(domain.call("should_auto_start", _guide_snap("ITA"), enabled)):
		_fail("case i ITA should_auto_start is false")
	else:
		_pass("case i ITA welcome shows; GER welcome still shows")
	var title := await _spawn_title()
	if title == null:
		_fail("case i title did not spawn")
		return
	if str(title.get("_tag")) != "ITA":
		_fail("case i title tag %s before tutorial" % str(title.get("_tag")))
	var tutorial_btn := title.find_child("BtnTutorial", true, false) as BaseButton
	if tutorial_btn == null:
		_fail("case i BtnTutorial missing")
	else:
		tutorial_btn.pressed.emit()
		if str(title.get("_tag")) != "ITA" or not bool(title.get("_closed")):
			_fail("case i tutorial press tag=%s closed=%s" % [str(title.get("_tag")), str(title.get("_closed"))])
		elif _tree_has_text("no first-session guide"):
			_fail("case i tutorial press showed the no-guide placeholder")
		else:
			_pass("case i Tutorial begins Italy and stays on Italy")
		var guide := root.get_node_or_null("FirstSessionGuide") if root != null else null
		var prog := _as_dict(guide.get("_progress") if guide != null else {})
		if guide == null or not bool(prog.get("enabled", false)):
			_fail("case i guide progress enabled=%s" % str(prog.get("enabled", false)))
		else:
			_pass("case i tutorial press enables the Italy guide")
	await _free_spawned()


func _as_dict(raw: Variant) -> Dictionary:
	if raw is Dictionary:
		return raw
	return {}


func _steps_of(spec: Dictionary) -> Array:
	var raw: Variant = spec.get("steps", [])
	if raw is Array:
		return raw as Array
	return []


func _spec_player(spec: Dictionary) -> String:
	var raw: Variant = spec.get("scenario", {})
	if raw is Dictionary:
		return str((raw as Dictionary).get("player_tag", ""))
	return ""


func _tree_has_text(needle: String) -> bool:
	if root == null:
		return false
	return _node_has_text(root, needle)


func _node_has_text(n: Node, needle: String) -> bool:
	if n is Label and str((n as Label).text).find(needle) >= 0:
		return true
	if n is Button and str((n as Button).text).find(needle) >= 0:
		return true
	for child in n.get_children():
		if child is Node and _node_has_text(child as Node, needle):
			return true
	return false


func _guide_snap(tag: String) -> Dictionary:
	return {
		"player_tag": tag,
		"start_year": 1936,
		"dad_build": true,
		"title_closed": true,
		"title_open": false,
		"world_map_present": true,
		"loaded_save": false,
		"campaign_end_open": false,
		"headless": false,
		"qa_run": false,
		"has_saves": false,
	}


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
	var out := {"jap": 0, "ger": 0, "ita": 0, "fra": 0}
	if mm == null:
		_fail("MapManager missing")
		return out
	_ensure_owner(mm, 910001, "JAP")
	_ensure_owner(mm, 910002, "GER")
	_ensure_owner(mm, 910003, "FRA")
	_ensure_owner(mm, 910004, "ITA")
	mm.call("_invalidate_owner_index")
	out["jap"] = _first_owner(mm, "JAP")
	out["ger"] = _first_owner(mm, "GER")
	out["ita"] = _first_owner(mm, "ITA")
	out["fra"] = _first_owner(mm, "FRA")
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
