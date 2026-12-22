extends SceneTree

## ITA-GUIDE-1. Italy 1936 dad-build first-session guide.
## Loads the domain at runtime so a base without the Italy JSON prints
## RESULT=FAIL instead of a parse crash.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "${HOME}/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessItaGuide1Test.gd

const SRC_DOMAIN := "res://scripts/core/TutorialGuideDomain.gd"
const ITA_JSON := "res://data/tutorial/first_session_1936_ita.json"
const JAP_JSON := "res://data/tutorial/first_session_1936_jap.json"
const GER_JSON := "res://data/tutorial/first_session_1936.json"
const SCENARIO_JSON := "res://data/scenarios/world_accurate.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const ROME_PID := 710963
const ITA_KEYS: Array = [710963, 710882, 710892]
const ITA_IDS: PackedStringArray = [
	"welcome", "time", "map_modes", "inspector", "units",
	"production", "save", "war_optional", "ending",
]
const ACTION_IDS: PackedStringArray = [
	"time", "map_modes", "inspector", "units", "production", "save",
]
const BANNED_IDS: PackedStringArray = [
	"justify", "justify_wait", "declare", "fight", "march", "capture",
]
const BANNED_ATOMS: PackedStringArray = [
	"player_has_justify_any",
	"player_justify_ready_for_target",
	"at_war_with_target",
	"already_at_war_or_justifying",
	"battle_started_player",
	"captured_chinese_province",
	"player_unit_adjacent_enemy",
	"no_player_justify",
	"not_at_war_with_target",
	"cue:order_attack",
]
const COMPLETE_FLAG: Dictionary = {
	"welcome": "press_next",
	"time": "day_advanced_then_paused",
	"map_modes": "map_mode_changed",
	"inspector": "inspector_visible",
	"units": "own_unit_card_visible",
	"production": "production_panel_visible",
	"save": "cue_save_ok",
	"war_optional": "press_next",
	"ending": "press_got_it",
}

var _failures: int = 0
var _domain: GDScript = null


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessItaGuide1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessItaGuide1Test: ", msg)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	OS.set_environment("EOA_TUTORIAL", "")
	OS.set_environment("EOA_DAD_BUILD", "")
	ProjectSettings.set_setting("eoa/dad_build", true)
	_domain = load(SRC_DOMAIN) as GDScript
	if _domain == null or not _domain.has_method("spec_for") or not _domain.has_method("schema_error"):
		_fail("TutorialGuideDomain APIs missing")
		_finish(t0)
		return
	if _domain.has_method("reset_for_test"):
		_domain.call("reset_for_test")
	if not _case_spec():
		_finish(t0)
		return
	_case_no_war_requirements()
	_case_siblings()
	_case_autostart_guards()
	_case_step_walk()
	_case_fallback_and_war_info()
	await _case_ui()
	_case_scenario_json()
	await _case_world()
	_finish(t0)


func _finish(t0: int) -> void:
	ProjectSettings.set_setting("eoa/dad_build", false)
	OS.set_environment("EOA_DAD_BUILD", "")
	OS.set_environment("EOA_TUTORIAL", "")
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessItaGuide1Test: seconds=%.3f" % sec)
	print("HeadlessItaGuide1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessItaGuide1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _case_spec() -> bool:
	if not FileAccess.file_exists(ITA_JSON):
		_fail("first_session_1936_ita.json missing")
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ITA_JSON))
	if not (parsed is Dictionary):
		_fail("Italy guide JSON did not parse")
		return false
	var doc: Dictionary = parsed
	var schema := str(_domain.call("schema_error", doc, ITA_JSON))
	if not schema.is_empty():
		_fail("Italy schema: %s" % schema)
		return false
	var scenario_v: Variant = doc.get("scenario", {})
	if not (scenario_v is Dictionary):
		_fail("Italy scenario missing")
		return false
	var scenario: Dictionary = scenario_v
	var tag := str(scenario.get("player_tag", ""))
	var year := int(scenario.get("start_year", 0))
	var dad_only := bool(scenario.get("dad_build_only", false))
	if tag != "ITA" or year != 1936 or not dad_only:
		_fail("Italy scenario tag=%s year=%d dad_only=%s" % [tag, year, str(dad_only)])
		return false
	var steps := _steps_of(doc)
	if steps.size() != ITA_IDS.size():
		_fail("Italy step count %d" % steps.size())
		return false
	for i in ITA_IDS.size():
		var row_v: Variant = steps[i]
		var got := ""
		if row_v is Dictionary:
			got = str((row_v as Dictionary).get("id", ""))
		if got != ITA_IDS[i]:
			_fail("Italy step %d id=%s" % [i, got])
			return false
	var loaded := _as_dict(_domain.call("spec_for", "ITA", true))
	if loaded.is_empty() or _spec_player(loaded) != "ITA":
		_fail("spec_for ITA dad is empty or wrong tag")
		return false
	if not bool(_domain.call("has_guide_for", "ITA", true)):
		_fail("has_guide_for ITA dad is false")
		return false
	if bool(_domain.call("has_guide_for", "ITA", false)):
		_fail("has_guide_for ITA switch-off is true")
		return false
	_pass("Italy spec schema, tag ITA, dad_build_only, nine steps")
	return true


func _case_no_war_requirements() -> void:
	var spec := _as_dict(_domain.call("spec_for", "ITA", true))
	var steps := _steps_of(spec)
	var bad := ""
	for raw in steps:
		if not (raw is Dictionary):
			bad = "step is not an object"
			break
		var step: Dictionary = raw
		var sid := str(step.get("id", ""))
		if BANNED_IDS.has(sid):
			bad = "banned id %s" % sid
			break
		for key in ["trigger", "complete", "skip_if"]:
			var expr := str(step.get(key, ""))
			var atoms := _predicate_atoms(expr)
			for atom in atoms:
				if BANNED_ATOMS.has(atom):
					bad = "%s %s uses %s" % [sid, key, atom]
					break
				if atom.begins_with("step_done:"):
					var prior := atom.substr("step_done:".length()).strip_edges()
					if BANNED_IDS.has(prior):
						bad = "%s requires step %s" % [sid, prior]
						break
			if not bad.is_empty():
				break
		if not bad.is_empty():
			break
	if not bad.is_empty():
		_fail("war requirement: %s" % bad)
		return
	if _domain.has_method("_spec_has_war_steps_for_player") and bool(_domain.call("_spec_has_war_steps_for_player", spec, "ITA")):
		_fail("_spec_has_war_steps_for_player is true for Italy")
		return
	_pass("no justify, declare, or capture step is required")


func _case_siblings() -> void:
	var ger := _as_dict(_domain.call("spec_for", "GER", true))
	var jap := _as_dict(_domain.call("spec_for", "JAP", true))
	var ita_off := _as_dict(_domain.call("spec_for", "ITA", false))
	var jap_off := _as_dict(_domain.call("spec_for", "JAP", false))
	var ger_md5 := _md5_path(GER_JSON)
	var jap_doc: Variant = JSON.parse_string(FileAccess.get_file_as_string(JAP_JSON))
	var jap_schema := ""
	if jap_doc is Dictionary:
		jap_schema = str(_domain.call("schema_error", jap_doc, JAP_JSON))
	if _steps_of(ger).size() != 12 or _spec_player(ger) != "GER":
		_fail("GER spec tag=%s steps=%d" % [_spec_player(ger), _steps_of(ger).size()])
	elif _steps_of(jap).size() != 7 or _spec_player(jap) != "JAP" or not jap_schema.is_empty():
		_fail("JAP spec tag=%s steps=%d schema=%s" % [_spec_player(jap), _steps_of(jap).size(), jap_schema])
	elif _steps_of(ita_off).size() != 12 or _spec_player(ita_off) != "GER":
		_fail("ITA switch-off tag=%s steps=%d" % [_spec_player(ita_off), _steps_of(ita_off).size()])
	elif _steps_of(jap_off).size() != 12 or _spec_player(jap_off) != "GER":
		_fail("JAP switch-off tag=%s steps=%d" % [_spec_player(jap_off), _steps_of(jap_off).size()])
	elif ger_md5 != GER_MD5:
		_fail("Germany guide md5 %s" % ger_md5)
	else:
		_pass("GER md5 unchanged, GER 12 steps, JAP 7 steps, switch-off still Germany")


func _case_autostart_guards() -> void:
	var fresh := _as_dict(_domain.call("empty_progress"))
	var snap := _snap({})
	var started := _as_dict(_domain.call("dad_autostart_progress", snap, fresh))
	if not bool(started.get("answered", false)) or not bool(started.get("enabled", false)):
		_fail("ITA autostart answered=%s enabled=%s" % [str(started.get("answered", false)), str(started.get("enabled", false))])
	else:
		_pass("ITA dad autostart enables a fresh 1936 start")
	var loaded_snap := _snap({"loaded_save": true})
	var loaded := _as_dict(_domain.call("dad_autostart_progress", loaded_snap, fresh))
	if bool(loaded.get("enabled", false)):
		_fail("loaded save autostarted")
	else:
		_pass("loaded save does not autostart")
	var done_p := _prog([])
	done_p["completed"] = true
	done_p["answered"] = false
	done_p["enabled"] = false
	var completed := _as_dict(_domain.call("dad_autostart_progress", snap, done_p))
	if bool(completed.get("enabled", false)):
		_fail("completed progress autostarted")
	else:
		_pass("completed progress does not autostart")
	var answered := _prog([])
	answered["enabled"] = false
	var answered_out := _as_dict(_domain.call("dad_autostart_progress", snap, answered))
	if bool(answered_out.get("enabled", false)):
		_fail("already-answered progress was enabled")
	else:
		_pass("answered progress is left alone")
	OS.set_environment("EOA_TUTORIAL", "0")
	var env0 := _as_dict(_domain.call("dad_autostart_progress", snap, fresh))
	var env_start := bool(_domain.call("should_auto_start", snap, env0))
	OS.set_environment("EOA_TUTORIAL", "")
	if bool(env0.get("enabled", false)) or env_start:
		_fail("EOA_TUTORIAL=0 still on")
	else:
		_pass("EOA_TUTORIAL=0 stays off")
	var ger := _as_dict(_domain.call("dad_autostart_progress", _snap({"player_tag": "GER"}), fresh))
	if bool(ger.get("enabled", false)):
		_fail("GER autostart leaked")
	else:
		_pass("GER does not autostart")
	var enabled := _prog([])
	if not bool(_domain.call("should_auto_start", snap, enabled)):
		_fail("should_auto_start false for a live Italy snapshot")
	elif bool(_domain.call("should_auto_start", _snap({"headless": true}), enabled)):
		_fail("headless snapshot auto-started")
	else:
		_pass("should_auto_start is live-only")


func _case_step_walk() -> void:
	var done: Array = []
	for sid in ITA_IDS:
		var flag := str(COMPLETE_FLAG.get(sid, ""))
		var active := _eval(_snap({}), _prog(done))
		if str(active.get("step_id", "")) != sid or str(active.get("state", "")) != "active":
			_fail("walk active %s got id=%s state=%s" % [sid, str(active.get("step_id", "")), str(active.get("state", ""))])
			return
		if int(active.get("step_total", 0)) != ITA_IDS.size():
			_fail("step_total %s" % str(active.get("step_total", 0)))
			return
		var want_skip := ACTION_IDS.has(sid)
		if bool(active.get("show_skip_step", false)) != want_skip:
			_fail("show_skip_step %s got %s" % [sid, str(active.get("show_skip_step", false))])
			return
		var finished := _eval(_snap({flag: true}), _prog(done))
		if str(finished.get("step_id", "")) != sid or str(finished.get("state", "")) != "done":
			_fail("walk done %s got id=%s state=%s" % [sid, str(finished.get("step_id", "")), str(finished.get("state", ""))])
			return
		done.append(sid)
	var hidden := _eval(_snap({}), _prog(done))
	if bool(hidden.get("visible", false)):
		_fail("guide still visible after ending id=%s" % str(hidden.get("step_id", "")))
		return
	_pass("walked welcome through ending to completed")


func _case_fallback_and_war_info() -> void:
	var through_units: Array = ["welcome", "time", "map_modes", "inspector", "units"]
	var early := _eval(_snap({"minutes_since_begin": 0.0}), _prog(through_units))
	if str(early.get("step_id", "")) != "production" or str(early.get("state", "")) != "active":
		_fail("minute 0 stayed off production id=%s state=%s" % [str(early.get("step_id", "")), str(early.get("state", ""))])
		return
	var late := _eval(_snap({"minutes_since_begin": 15.0}), _prog(through_units))
	if str(late.get("step_id", "")) != "save" or str(late.get("state", "")) != "active":
		_fail("15 minute fallback id=%s state=%s" % [str(late.get("step_id", "")), str(late.get("state", ""))])
		return
	var opened := _eval(_snap({"minutes_since_begin": 15.0, "production_panel_visible": true}), _prog(through_units))
	if str(opened.get("step_id", "")) != "production" or str(opened.get("state", "")) != "done":
		_fail("open production at 15 minutes id=%s state=%s" % [str(opened.get("step_id", "")), str(opened.get("state", ""))])
		return
	var through_save: Array = through_units.duplicate()
	through_save.append("production")
	through_save.append("save")
	var war := _eval(_snap({"at_war_any": true, "at_war_with_target": true}), _prog(through_save))
	if str(war.get("step_id", "")) != "war_optional" or str(war.get("state", "")) == "auto_skip" or not bool(war.get("visible", false)):
		_fail("war_optional id=%s state=%s visible=%s" % [str(war.get("step_id", "")), str(war.get("state", "")), str(war.get("visible", false))])
		return
	var welcome := _eval(_snap({"at_war_any": true, "at_war_with_target": true}), _prog([]))
	if str(welcome.get("step_id", "")) != "welcome" or str(welcome.get("state", "")) == "auto_skip":
		_fail("at-war welcome id=%s state=%s" % [str(welcome.get("step_id", "")), str(welcome.get("state", ""))])
		return
	_pass("15 minute save fallback and optional war info")


func _case_ui() -> void:
	var guide: Node = null
	if root != null:
		guide = root.get_node_or_null("FirstSessionGuide")
	if guide == null:
		_fail("FirstSessionGuide autoload missing")
		return
	await _case_highlights(guide)
	await _case_production_latch(guide)
	_case_skip_step(guide)
	await _case_card()
	_case_escape(guide)
	_case_replay(guide)
	_case_dont_show(guide)


func _case_highlights(guide: Node) -> void:
	var prod := _spawn_named("ProductionButton", Vector2(40, 40))
	var modes := _spawn_named("MapModeToolbar", Vector2(160, 40))
	var menu := _spawn_named("MenuButton", Vector2(280, 40))
	await process_frame
	var prod_model := {
		"step_id": "production",
		"target": {"kind": "node", "path": "TopInfoBar/ContentRow/CenterContainer/ProductionButton"},
	}
	var mode_model := {
		"step_id": "map_modes",
		"target": {"kind": "node", "path": "WorldMap/UI/MapModeToolbar"},
	}
	var menu_model := {
		"step_id": "save",
		"target": {"kind": "node", "path": "TopInfoBar Menu button (Command Center)"},
	}
	var province_model := {
		"step_id": "inspector",
		"target": {"kind": "map_province", "pid_hint": "capital", "label": "Rome"},
	}
	var chip_model := {
		"step_id": "units",
		"target": {"kind": "own_unit_chip", "nearest_to": "player_capital"},
	}
	var date_model := {
		"step_id": "ending",
		"target": {"kind": "node", "path": "TopInfoBar/ContentRow/LeftContainer/DateTimeLabel"},
	}
	if not bool(guide.call("_has_map_focus_target", prod_model)):
		_fail("ProductionButton is not a focus target")
	elif not _rect_wide(guide.call("_target_rect", prod_model)):
		_fail("ProductionButton highlight rect is empty")
	elif not bool(guide.call("_has_map_focus_target", mode_model)):
		_fail("MapModeToolbar is not a focus target")
	elif not _rect_wide(guide.call("_target_rect", mode_model)):
		_fail("MapModeToolbar highlight rect is empty")
	elif guide.call("_node_from_path", "TopInfoBar Menu button (Command Center)") != menu:
		_fail("Menu button path did not resolve to MenuButton")
	elif not bool(guide.call("_has_map_focus_target", menu_model)):
		_fail("Menu button is not a focus target")
	elif not _rect_wide(guide.call("_target_rect", menu_model)):
		_fail("Menu button highlight rect is empty")
	elif not bool(guide.call("_has_map_focus_target", province_model)):
		_fail("map_province is not a focus target")
	elif not bool(guide.call("_has_map_focus_target", chip_model)):
		_fail("own_unit_chip is not a focus target")
	elif bool(guide.call("_has_map_focus_target", date_model)):
		_fail("DateTimeLabel became a map-focus target")
	else:
		_pass("highlight targets resolve for Italy steps")
	prod.queue_free()
	modes.queue_free()
	menu.queue_free()
	await process_frame
	await _case_live_menu_target(guide)


# Fix Round 1 (PR #253): with the real TopInfoBar live, the save-step target must be the
# narrow Menu button, not the full-width top bar.
func _case_live_menu_target(guide: Node) -> void:
	var packed: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if packed == null:
		_fail("TopInfoBar.tscn missing")
		return
	var bar := packed.instantiate() as Control
	root.add_child(bar)
	for _i in range(4):
		await process_frame
	var mb: Variant = bar.get("menu_button")
	if not (mb is Control):
		_fail("live TopInfoBar has no menu_button")
		bar.queue_free()
		return
	var resolved: Node = guide.call("_node_from_path", "TopInfoBar Menu button (Command Center)")
	var menu_model := {
		"step_id": "save",
		"target": {"kind": "node", "path": "TopInfoBar Menu button (Command Center)"},
	}
	var rect_v: Variant = guide.call("_target_rect", menu_model)
	var rect: Rect2 = rect_v if rect_v is Rect2 else Rect2()
	var mb_rect := (mb as Control).get_global_rect()
	var bar_w := bar.get_global_rect().size.x
	if resolved != mb:
		_fail("save target resolved to %s, not the live Menu button" % (str(resolved.name) if resolved != null else "null"))
	elif rect.size.x < 4.0 or rect.size.x > mb_rect.size.x + 1.0 or not rect.position.is_equal_approx(mb_rect.position) \
			or (bar_w >= mb_rect.size.x * 4.0 and rect.size.x >= bar_w * 0.5):
		_fail("save highlight rect width %.1f is not the Menu button (button %.1f, bar %.1f)" % [rect.size.x, mb_rect.size.x, bar_w])
	else:
		_pass("save step highlight targets the live Menu button (w=%.1f, bar w=%.1f)" % [rect.size.x, bar_w])
	var frame_v: Variant = guide.call("_save_highlight_frame", Rect2(Vector2(1220, 2), Vector2(56, 28)))
	if frame_v is Dictionary:
		var vp := root.get_viewport().get_visible_rect()
		var ring: Rect2 = (frame_v as Dictionary).get("ring", Rect2())
		var glow: Rect2 = (frame_v as Dictionary).get("glow", Rect2())
		var inside := ring.position.y - 3.5 >= vp.position.y and glow.position.y - 1.5 >= vp.position.y \
			and ring.end.x + 3.5 <= vp.end.x and glow.end.x + 1.5 <= vp.end.x
		if inside:
			_pass("save gold ring/glow stay inside the viewport near the top/right edges")
		else:
			_fail("save gold ring/glow clip the viewport edge: ring=%s glow=%s vp=%s" % [ring, glow, vp])
	bar.queue_free()
	await process_frame


func _case_production_latch(guide: Node) -> void:
	guide.call("_reset_runtime_flags")
	var screen := Control.new()
	screen.name = "ProductionAssignmentScreen"
	screen.visible = true
	screen.size = Vector2(200, 120)
	root.add_child(screen)
	await process_frame
	if not bool(guide.call("_production_panel_visible")):
		_fail("open Production screen did not latch")
		screen.queue_free()
		return
	screen.visible = false
	if not bool(guide.call("_production_panel_visible")):
		_fail("Production latch cleared while the step can still complete")
		screen.queue_free()
		return
	guide.call("_reset_runtime_flags")
	if bool(guide.call("_production_panel_visible")):
		_fail("Production latch survived a session reset")
	else:
		_pass("Production panel latch completes the step and resets")
	screen.queue_free()


func _case_skip_step(guide: Node) -> void:
	var before: Array = ["welcome", "time", "map_modes", "inspector", "units"]
	guide.set("_progress", _prog(before))
	guide.set("_active_step", "production")
	guide.call("_on_skip_step")
	var prog := _as_dict(guide.get("_progress"))
	var done := _string_list(prog.get("done_steps", []))
	var skipped := _string_list(prog.get("skipped_steps", []))
	if not done.has("production") or not skipped.has("production"):
		_fail("Skip step done=%s skipped=%s" % [str(done), str(skipped)])
	else:
		_pass("Skip step completes production")


func _case_card() -> void:
	var card_scr := load("res://scripts/ui/tutorial/TutorialCard.gd") as GDScript
	if card_scr == null:
		_fail("TutorialCard missing")
		return
	var card: Node = card_scr.new()
	card.name = "ItaGuideCardProbe"
	root.add_child(card)
	await process_frame
	var through_units: Array = ["welcome", "time", "map_modes", "inspector", "units"]
	var prod_model := _eval(_snap({}), _prog(through_units))
	card.call("present", prod_model)
	var skip_btn := card.find_child("BtnSkipStep", true, false) as BaseButton
	if skip_btn == null or not skip_btn.visible:
		_fail("production card has no Skip step")
	else:
		var through_war: Array = through_units.duplicate()
		through_war.append_array(["production", "save", "war_optional"])
		var end_model := _eval(_snap({}), _prog(through_war))
		card.call("present", end_model)
		var got := card.find_child("BtnGotIt", true, false) as BaseButton
		var dont := card.find_child("DontShowAgain", true, false) as BaseButton
		if got == null or not got.visible or dont == null or not dont.visible:
			_fail("ending card Got it=%s DontShowAgain=%s" % [str(got != null and got.visible), str(dont != null and dont.visible)])
		else:
			_pass("production card shows Skip step; ending shows Got it and Don't show again")
	card.queue_free()


func _case_escape(guide: Node) -> void:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.echo = false
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	if not bool(guide.call("_is_prompt_escape", ev)):
		_fail("Escape is not treated as dismiss")
	else:
		_pass("Escape dismisses the prompt")


func _case_replay(guide: Node) -> void:
	var progressed := _prog(["welcome", "time", "production"])
	progressed["completed"] = true
	guide.set("_progress", progressed)
	guide.call("replay", false)
	var prog := _as_dict(guide.get("_progress"))
	var done := _string_list(prog.get("done_steps", []))
	if not bool(prog.get("enabled", false)) or not done.is_empty() or not bool(prog.get("reshow_welcome", false)):
		_fail("replay enabled=%s done=%s reshow=%s" % [
			str(prog.get("enabled", false)), str(done), str(prog.get("reshow_welcome", false)),
		])
	else:
		_pass("replay resets progress and keeps the guide on")


func _case_dont_show(guide: Node) -> void:
	guide.set("_progress", _prog([]))
	guide.set("_dont_show", true)
	guide.call("_on_got_it")
	var prog := _as_dict(guide.get("_progress"))
	var done := _string_list(prog.get("done_steps", []))
	if not bool(prog.get("completed", false)) or bool(prog.get("enabled", false)) or not done.has("ending"):
		_fail("don't show again completed=%s enabled=%s done=%s" % [
			str(prog.get("completed", false)), str(prog.get("enabled", false)), str(done),
		])
	else:
		_pass("Don't show again completes the guide and turns it off")


func _case_scenario_json() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SCENARIO_JSON))
	if not (parsed is Dictionary):
		_fail("world_accurate scenario did not parse")
		return
	var countries_v: Variant = (parsed as Dictionary).get("countries", [])
	if not (countries_v is Array):
		_fail("world_accurate countries missing")
		return
	var found := false
	for raw in countries_v as Array:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		if str(row.get("tag", "")) != "ITA":
			continue
		found = true
		var capital := int(row.get("capital_province_id", 0))
		var factories := int(row.get("initial_factories", 0))
		if capital != ROME_PID or factories != 45:
			_fail("Italy scenario capital=%d factories=%d" % [capital, factories])
		else:
			_pass("scenario Italy capital 710963 and 45 factories")
		break
	if not found:
		_fail("Italy country block missing from world_accurate")


func _case_world() -> void:
	var mm := root.get_node_or_null("MapManager") if root != null else null
	var sm := root.get_node_or_null("SupplyManager") if root != null else null
	var boot := load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if mm == null or boot == null:
		_fail("map boot scripts missing")
		return
	if not bool(boot.call("boot", mm, sm, "ITA")):
		_fail("world boot failed")
		return
	var owner := _owner_of(mm, ROME_PID)
	if owner != "ITA":
		_fail("Rome owner on loaded board is %s" % owner)
		return
	_pass("loaded board owns Rome 710963 as ITA")
	_spawn_ita_start(mm)
	var lm := root.get_node_or_null("LeaderManager") if root != null else null
	var count := 0
	if lm != null and lm.has_method("get_formations_for_country"):
		var forms_v: Variant = lm.call("get_formations_for_country", "ITA")
		if forms_v is Array:
			count = (forms_v as Array).size()
	if count < 1:
		_fail("ITA unit count %d" % count)
	else:
		_pass("ITA start has %d formations" % count)


func _spawn_ita_start(mm: Node) -> void:
	var lm := root.get_node_or_null("LeaderManager") if root != null else null
	if lm == null:
		return
	if lm.has_method("clear_all_formations"):
		lm.call("clear_all_formations")
	if lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", "ITA")
	var spawner_scr := load("res://scripts/formations/FormationSpawner.gd") as GDScript
	if spawner_scr == null:
		return
	var owned_v: Variant = spawner_scr.call("collect_owned_land_ids", "ITA")
	if not (owned_v is Array) or (owned_v as Array).is_empty():
		return
	var owned: Array = owned_v
	var borders := _collect_border_ids(mm, "ITA", owned)
	var spawner: Node = spawner_scr.new()
	if spawner == null:
		return
	spawner.call("spawn_test_formations_for_country", "ITA", 8, ROME_PID, owned, ITA_KEYS, borders)
	spawner.free()
	if lm.has_method("seed_1936_start_garrisons"):
		lm.call("seed_1936_start_garrisons")


func _collect_border_ids(mm: Node, tag: String, owned: Array) -> Array:
	var owned_set: Dictionary = {}
	for raw in owned:
		owned_set[int(raw)] = true
	var out: Array = []
	if mm == null or not mm.has_method("get_adjacent_provinces"):
		return out
	var seen: Dictionary = {}
	for raw2 in owned:
		var pid := int(raw2)
		if pid <= 0 or seen.has(pid):
			continue
		var nbs_v: Variant = mm.call("get_adjacent_provinces", pid, true)
		if not (nbs_v is Array):
			continue
		var is_border := false
		for nb in nbs_v as Array:
			var nid := int(nb)
			if owned_set.has(nid):
				continue
			var np: Object = mm.call("get_province", nid) as Object
			if np == null or bool(np.get("is_sea")):
				continue
			var ot := str(np.get("owner_tag")).strip_edges().to_upper()
			if not ot.is_empty() and ot != tag:
				is_border = true
				break
		if is_border:
			seen[pid] = true
			out.append(pid)
	return out


func _owner_of(mm: Node, pid: int) -> String:
	if mm == null or not mm.has_method("get_province"):
		return ""
	var p: Object = mm.call("get_province", pid) as Object
	if p == null:
		return ""
	return str(p.get("owner_tag")).strip_edges().to_upper()


func _spawn_named(node_name: String, pos: Vector2) -> Control:
	var c := Button.new()
	c.name = node_name
	c.position = pos
	c.size = Vector2(96, 36)
	c.custom_minimum_size = Vector2(96, 36)
	c.visible = true
	root.add_child(c)
	return c


func _rect_wide(raw: Variant) -> bool:
	if raw is Rect2:
		return (raw as Rect2).size.x >= 4.0
	return false


func _predicate_atoms(expr: String) -> PackedStringArray:
	var out := PackedStringArray()
	_collect_atoms(expr.strip_edges(), out)
	return out


func _collect_atoms(expr: String, out: PackedStringArray) -> void:
	var e := expr.strip_edges()
	if e.is_empty():
		return
	var or_parts := e.split(" OR ", false)
	if or_parts.size() > 1:
		for part in or_parts:
			_collect_atoms(str(part), out)
		return
	var and_parts := e.split(" AND ", false)
	if and_parts.size() > 1:
		for part in and_parts:
			_collect_atoms(str(part), out)
		return
	if e.begins_with("NOT "):
		_collect_atoms(e.substr(4), out)
		return
	out.append(e)


func _snap(extra: Dictionary) -> Dictionary:
	var snap := {
		"guide_active": true,
		"world_map_present": true,
		"title_open": false,
		"title_closed": true,
		"player_tag": "ITA",
		"start_year": 1936,
		"headless": false,
		"qa_run": false,
		"has_saves": false,
		"loaded_save": false,
		"time_paused": true,
		"day_advanced_then_paused": false,
		"map_mode": "political",
		"map_mode_changed": false,
		"inspector_visible": false,
		"inspector_on_target": false,
		"own_unit_card_visible": false,
		"production_panel_visible": false,
		"at_war_with_target": false,
		"at_war_any": false,
		"player_has_justify": false,
		"target_tag": "FRA",
		"target_name": "France",
		"cue_save_ok": false,
		"cue_order_attack": false,
		"minutes_since_begin": 0.0,
		"press_next": false,
		"press_got_it": false,
		"campaign_end_open": false,
		"dad_build": true,
	}
	for k in extra.keys():
		snap[k] = extra[k]
	return snap


func _prog(done: Array) -> Dictionary:
	var p: Dictionary = _domain.call("empty_progress")
	p["enabled"] = true
	p["answered"] = true
	p["completed"] = false
	p["done_steps"] = done.duplicate()
	p["reshow_welcome"] = false
	return p


func _eval(snap: Dictionary, prog: Dictionary) -> Dictionary:
	return _as_dict(_domain.call("evaluate", snap, prog))


func _as_dict(raw: Variant) -> Dictionary:
	if raw is Dictionary:
		return raw
	return {}


func _steps_of(spec: Dictionary) -> Array:
	var raw: Variant = spec.get("steps", [])
	if raw is Array:
		return raw
	return []


func _spec_player(spec: Dictionary) -> String:
	var raw: Variant = spec.get("scenario", {})
	if raw is Dictionary:
		return str((raw as Dictionary).get("player_tag", ""))
	return ""


func _string_list(raw: Variant) -> Array:
	var out: Array = []
	if raw is Array:
		for item in raw:
			out.append(str(item))
	return out


func _md5_path(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()
