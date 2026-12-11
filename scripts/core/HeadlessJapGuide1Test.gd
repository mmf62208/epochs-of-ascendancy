extends SceneTree

## JAP-GUIDE-1. Japan first-session guide for the dad build.
## Loads new APIs at runtime so a base without spec_for / the JAP JSON
## prints RESULT=FAIL instead of a parse crash.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessJapGuide1Test.gd

const SRC_DOMAIN := "res://scripts/core/TutorialGuideDomain.gd"
const SRC_GUIDE := "res://scripts/ui/tutorial/FirstSessionGuide.gd"
const SRC_TITLE := "res://scripts/ui/LivingTitleBoot.gd"
const GER_JSON := "res://data/tutorial/first_session_1936.json"
const JAP_JSON := "res://data/tutorial/first_session_1936_jap.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const GER_TITLES := {
	"welcome": "You lead Germany, 1936",
	"time": "Time is paused",
	"map_modes": "See the map another way",
	"inspector": "Look at a province",
	"units": "Meet your divisions",
	"justify": "Wars need a reason first",
	"justify_wait": "Let the claim build",
	"declare": "Your claim is ready",
	"march": "Move an army",
	"fight": "Start a fight",
	"save": "Save your game",
	"ending": "How the campaign ends",
}
const JAP_IDS: PackedStringArray = [
	"welcome", "justify", "justify_wait", "declare", "fight", "save", "ending",
]
const BANNED := "Poland|Polish|Germany|German|Berlin|Warsaw"
const WORLD_WRITES: PackedStringArray = [
	"declare_war(",
	"player_declare_from_province",
	"begin_player_justify_from_province",
	"apply_war_goal_live",
	"apply_war_goal_justify",
	"apply_war_goal_execute",
	"start_land_battle(",
	"execute_province_assault",
	"set_province_owner",
	"set_owner(",
]
const PLAY_SIZE := Vector2i(1280, 800)

var _failures: int = 0
var _domain: GDScript = null
var _world_booted: bool = false


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessJapGuide1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessJapGuide1Test: ", msg)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	OS.set_environment("EOA_TUTORIAL", "")
	OS.set_environment("EOA_DAD_BUILD", "")
	ProjectSettings.set_setting("eoa/dad_build", false)
	_domain = load(SRC_DOMAIN) as GDScript
	if _domain == null:
		_fail("TutorialGuideDomain.gd missing")
		_finish(t0)
		return
	if not _domain.has_method("spec_for"):
		_fail("spec_for missing")
		_finish(t0)
		return
	if not FileAccess.file_exists(JAP_JSON):
		_fail("first_session_1936_jap.json missing")
		_finish(t0)
		return
	if not _domain.has_method("schema_error") or not _domain.has_method("dad_autostart_progress") or not _domain.has_method("has_guide_for"):
		_fail("new domain APIs missing")
		_finish(t0)
		return
	_case_a()
	_case_b()
	_case_c()
	_case_d()
	await _case_e()
	await _case_f()
	_case_g()
	await _case_fight_reality()
	_case_h()
	_finish(t0)


func _finish(t0: int) -> void:
	ProjectSettings.set_setting("eoa/dad_build", false)
	OS.set_environment("EOA_DAD_BUILD", "")
	OS.set_environment("EOA_TUTORIAL", "")
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	var ok := _failures == 0
	print("HeadlessJapGuide1Test: seconds=%.3f" % sec)
	print("HeadlessJapGuide1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessJapGuide1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _md5_path(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(FileAccess.get_file_as_bytes(path))
	return ctx.finish().hex_encode()


func _base_snap(extra: Dictionary = {}) -> Dictionary:
	var snap := {
		"guide_active": true,
		"world_map_present": true,
		"title_open": false,
		"title_closed": true,
		"player_tag": "GER",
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
		"at_war_with_target": false,
		"at_war_any": false,
		"war_enemy_tag": "",
		"war_enemy_name": "",
		"player_has_justify": false,
		"justify_tag": "",
		"target_tag": "POL",
		"target_name": "Poland",
		"player_justify_ready": false,
		"player_justify_days_left": 14,
		"player_justify_days": 14,
		"player_unit_adjacent_enemy": false,
		"cue_order_move": false,
		"cue_order_attack": false,
		"cue_save_ok": false,
		"battle_started_player": false,
		"minutes_since_begin": 0.0,
		"press_next": false,
		"press_got_it": false,
		"campaign_end_open": false,
		"dad_build": false,
	}
	for k in extra.keys():
		snap[k] = extra[k]
	return snap


func _prog(done: Array = []) -> Dictionary:
	var p: Dictionary = _domain.call("empty_progress")
	p["enabled"] = true
	p["answered"] = true
	p["done_steps"] = done.duplicate()
	p["reshow_welcome"] = false
	return p


func _eval(snap: Dictionary, prog: Dictionary) -> Dictionary:
	return _domain.call("evaluate", snap, prog)


func _jap_snap(extra: Dictionary = {}) -> Dictionary:
	var snap := _base_snap({
		"player_tag": "JAP",
		"dad_build": true,
		"target_tag": "CHI",
		"target_name": "China",
	})
	for k in extra.keys():
		snap[k] = extra[k]
	return snap


func _set_player(tag: String) -> void:
	var lm := root.get_node_or_null("/root/LeaderManager")
	var sp := root.get_node_or_null("/root/SessionPlayers")
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", tag)
	if sp != null and sp.has_method("setup_solo_play"):
		sp.call("setup_solo_play", tag)


func _case_a() -> void:
	OS.set_environment("EOA_TUTORIAL", "1")
	var jap_off: Dictionary = _domain.call("spec_for", "JAP", false)
	var ger: Dictionary = _domain.call("spec")
	var jap_steps: Array = jap_off.get("steps", []) if jap_off.get("steps", []) is Array else []
	var ger_steps: Array = ger.get("steps", []) if ger.get("steps", []) is Array else []
	if jap_steps.size() != 12 or ger_steps.size() != 12:
		_fail("case a spec_for JAP false steps=%d ger=%d want 12" % [jap_steps.size(), ger_steps.size()])
	else:
		var titles_ok := true
		for raw in jap_steps:
			if not (raw is Dictionary):
				titles_ok = false
				break
			var row: Dictionary = raw
			var sid := str(row.get("id", ""))
			if str(row.get("title", "")) != str(GER_TITLES.get(sid, "")):
				_fail("case a JAP-off title %s=%s" % [sid, str(row.get("title", ""))])
				titles_ok = false
				break
		if titles_ok:
			_pass("case a spec_for(JAP, false) is the GER spec (12 titles)")
	var jap_snap := _base_snap({"player_tag": "JAP", "dad_build": false})
	if bool(_domain.call("should_show_prompt", jap_snap, _domain.call("empty_progress"))):
		_fail("case a JAP off showed the prompt")
	else:
		_pass("case a JAP snapshot dad_build false does not prompt")
	var done := ["welcome", "time", "map_modes", "inspector", "units"]
	var ores: Dictionary = _eval(jap_snap, _prog(done))
	var oids: Array = ores.get("auto_skip_ids", [])
	if str(ores.get("state", "")) != "auto_skip" or not oids.has("justify") or not oids.has("justify_wait") or not oids.has("declare"):
		_fail("case a JAP off did not auto-skip war steps (state=%s ids=%s)" % [str(ores.get("state", "")), str(oids)])
	else:
		_pass("case a JAP off auto-skips justify/justify_wait/declare")
	var ger_row: Dictionary = _eval(_base_snap({}), _prog([]))
	if str(ger_row.get("step_id", "")) != "welcome":
		_fail("case a GER snapshot step=%s" % str(ger_row.get("step_id", "")))
	else:
		_pass("case a GER snapshot unchanged")
	var fra: Dictionary = _eval(_base_snap({"player_tag": "FRA"}), _prog(done))
	var fids: Array = fra.get("auto_skip_ids", [])
	if str(fra.get("state", "")) != "auto_skip" or not fids.has("justify") or not fids.has("declare"):
		_fail("case a FRA did not auto-skip war steps (state=%s ids=%s)" % [str(fra.get("state", "")), str(fids)])
	else:
		_pass("case a FRA auto-skips war steps")
	var got_md5 := _md5_path(GER_JSON)
	if got_md5 != GER_MD5:
		_fail("case a GER JSON md5 %s want %s" % [got_md5, GER_MD5])
	else:
		_pass("case a GER JSON md5 matches base")
	OS.set_environment("EOA_TUTORIAL", "")


func _case_b() -> void:
	var spec: Dictionary = _domain.call("spec_for", "JAP", true)
	if spec.is_empty():
		_fail("case b JAP spec empty (loud load failed)")
		return
	var err := str(_domain.call("schema_error", spec))
	if not err.is_empty():
		_fail("case b shipped JAP schema_error=%s" % err)
		return
	var rows: Array = spec.get("steps", []) if spec.get("steps", []) is Array else []
	if rows.size() != 7:
		_fail("case b JAP steps=%d want 7" % rows.size())
		return
	var ids := PackedStringArray()
	var blob := JSON.stringify(spec)
	var n_ok := true
	for i in rows.size():
		if not (rows[i] is Dictionary):
			_fail("case b step %d not a dict" % i)
			return
		var row: Dictionary = rows[i]
		var sid := str(row.get("id", ""))
		ids.append(sid)
		if int(row.get("n", 0)) != i + 1:
			n_ok = false
		for key in ["title", "body", "body_no_inspector", "card_body", "done_title", "done_body", "status"]:
			var text := str(row.get(key, ""))
			if text.length() > 200 and key in ["body", "body_no_inspector", "card_body", "done_body"]:
				_fail("case b %s %s chars=%d" % [sid, key, text.length()])
				return
		if sid == "justify_wait" or sid == "declare":
			if str(row.get("card_body", "")).is_empty():
				_fail("case b %s missing card_body" % sid)
				return
		if sid == "justify":
			var body := str(row.get("body", ""))
			var no_ins := str(row.get("body_no_inspector", ""))
			if body.find("14 days") < 0 or body.find("start on day 1") < 0:
				_fail("case b justify body missing 14 days / start on day 1")
				return
			if no_ins.find("14 days") < 0 or no_ins.find("start on day 1") < 0:
				_fail("case b justify body_no_inspector missing 14 days / start on day 1")
				return
		if sid == "justify_wait":
			var wait_body := str(row.get("body", ""))
			if wait_body.find("14 days") < 0 or wait_body.find("start on day 1") < 0:
				_fail("case b justify_wait missing 14 days / start on day 1")
				return
		if sid == "fight":
			if str(row.get("body", "")).find("press Skip step") < 0:
				_fail("case b fight body missing press Skip step")
				return
			if str(row.get("status", "")) != "Waiting for you: press Attack":
				_fail("case b fight status=%s" % str(row.get("status", "")))
				return
	if ids != JAP_IDS:
		_fail("case b ids=%s" % str(ids))
		return
	if not n_ok:
		_fail("case b n not 1..7")
		return
	var banned := RegEx.new()
	banned.compile(BANNED)
	if banned.search(blob) != null:
		_fail("case b banned nation copy in JAP spec")
		return
	_pass("case b JAP data loads, schema, ids, copy, 14 days / day 1")
	_assert_schema_fail({"version": 1, "scenario": _ok_scenario(), "steps": []}, "steps is empty")
	var unknown := _ok_doc()
	(unknown["steps"] as Array)[0]["trigger"] = "not_a_real_atom"
	_assert_schema_fail(unknown, "unknown predicate atom")
	var later := _ok_doc()
	(later["steps"] as Array)[0]["trigger"] = "step_done:ending"
	_assert_schema_fail(later, "does not exist earlier")
	var missing_id := _ok_doc()
	(missing_id["steps"] as Array)[1]["trigger"] = "step_done:nope"
	_assert_schema_fail(missing_id, "does not exist earlier")
	_assert_schema_fail({"version": 1, "scenario": _ok_scenario(), "steps": "nope"}, "steps is not an array")
	var bad_tag := _ok_doc()
	(bad_tag["scenario"] as Dictionary)["default_target_tag"] = "POLAND"
	_assert_schema_fail(bad_tag, "default_target_tag")
	_pass("case b schema-check fails loudly on bad in-memory inputs")


func _ok_scenario() -> Dictionary:
	return {
		"player_tag": "JAP",
		"start_year": 1936,
		"default_target_tag": "CHI",
		"dad_build_only": true,
	}


func _ok_doc() -> Dictionary:
	return {
		"version": 1,
		"scenario": _ok_scenario(),
		"steps": [
			{"id": "welcome", "n": 1, "kind": "info", "title": "t", "body": "b", "trigger": "guide_active", "complete": "press_next"},
			{"id": "justify", "n": 2, "kind": "action", "title": "t", "body": "b", "trigger": "step_done:welcome", "complete": "player_has_justify_any"},
		],
	}


func _assert_schema_fail(doc: Variant, needle: String) -> void:
	var err := str(_domain.call("schema_error", doc))
	if err.is_empty() or err.find(needle) < 0:
		_fail("case b schema want '%s' got '%s'" % [needle, err])
	var jap: Dictionary = _domain.call("spec_for", "JAP", true)
	if jap.is_empty() or str((jap.get("scenario", {}) as Dictionary).get("player_tag", "")) != "JAP":
		_fail("case b schema fail silently fell back to GER")


func _case_c() -> void:
	OS.set_environment("EOA_TUTORIAL", "1")
	var welcome: Dictionary = _eval(_jap_snap({}), _prog([]))
	if str(welcome.get("step_id", "")) != "welcome":
		_fail("case c start step=%s" % str(welcome.get("step_id", "")))
		OS.set_environment("EOA_TUTORIAL", "")
		return
	var after_welcome: Dictionary = _eval(_jap_snap({
		"time_paused": true,
		"minutes_since_begin": 0.0,
		"day_advanced_then_paused": false,
	}), _prog(["welcome"]))
	if str(after_welcome.get("step_id", "")) != "justify":
		_fail("case c day-1 justify got %s" % str(after_welcome.get("step_id", "")))
	elif str(after_welcome.get("title", "")).find("time") >= 0:
		_fail("case c extra time step before justify: %s" % str(after_welcome.get("title", "")))
	else:
		_pass("case c welcome -> justify on day 1 while paused")
	var after_j: Dictionary = _eval(_jap_snap({
		"player_has_justify": true,
		"justify_tag": "CHI",
	}), _prog(["welcome"]))
	if str(after_j.get("step_id", "")) != "justify" or str(after_j.get("state", "")) != "done":
		var wait_or := _eval(_jap_snap({
			"player_has_justify": true,
			"justify_tag": "CHI",
		}), _prog(["welcome", "justify"]))
		if str(wait_or.get("step_id", "")) != "justify_wait":
			_fail("case c after justify step=%s state=%s" % [str(after_j.get("step_id", "")), str(after_j.get("state", ""))])
		else:
			_pass("case c player_has_justify advances to justify_wait")
	else:
		_pass("case c player_has_justify completes justify")
	var wait_row: Dictionary = _eval(_jap_snap({
		"player_has_justify": true,
		"justify_tag": "CHI",
		"player_justify_days_left": 10,
		"player_justify_days": 14,
	}), _prog(["welcome", "justify"]))
	if str(wait_row.get("step_id", "")) != "justify_wait":
		_fail("case c justify_wait step=%s" % str(wait_row.get("step_id", "")))
	else:
		var prog: Variant = wait_row.get("progress", {})
		var label := ""
		if prog is Dictionary:
			label = str((prog as Dictionary).get("label", ""))
		if label.find("days") < 0:
			_fail("case c justify_wait progress label=%s" % label)
		else:
			_pass("case c justify_wait shows days progress (%s)" % label)
	var ready: Dictionary = _eval(_jap_snap({
		"player_has_justify": true,
		"player_justify_ready": true,
		"justify_tag": "CHI",
	}), _prog(["welcome", "justify"]))
	if str(ready.get("step_id", "")) != "justify_wait" or str(ready.get("state", "")) != "done":
		_fail("case c ready did not complete justify_wait (step=%s state=%s)" % [str(ready.get("step_id", "")), str(ready.get("state", ""))])
	else:
		_pass("case c player_justify_ready completes justify_wait (pause-on-complete)")
	var declare_row: Dictionary = _eval(_jap_snap({}), _prog(["welcome", "justify", "justify_wait"]))
	var dbody := str(declare_row.get("body", ""))
	if str(declare_row.get("step_id", "")) != "declare":
		_fail("case c declare step=%s" % str(declare_row.get("step_id", "")))
	elif dbody.find("Polish") >= 0 or dbody.find("Poland") >= 0:
		_fail("case c declare card_body still has Polish text: %s" % dbody)
	elif dbody.find("China") < 0:
		_fail("case c declare card_body missing China: %s" % dbody)
	else:
		_pass("case c declare card_body names China, no Polish")
	var war: Dictionary = _eval(_jap_snap({"at_war_with_target": true, "at_war_any": true}), _prog(["welcome", "justify", "justify_wait"]))
	if str(war.get("step_id", "")) != "declare" or str(war.get("state", "")) != "done":
		var fight_or: Dictionary = _eval(_jap_snap({"at_war_with_target": true}), _prog(["welcome", "justify", "justify_wait", "declare"]))
		if str(fight_or.get("step_id", "")) != "fight":
			_fail("case c at_war step=%s state=%s" % [str(war.get("step_id", "")), str(war.get("state", ""))])
		else:
			_pass("case c at_war_with_target advances to fight")
	else:
		_pass("case c at_war_with_target completes declare")
	var fight_row: Dictionary = _eval(_jap_snap({"at_war_with_target": true}), _prog(["welcome", "justify", "justify_wait", "declare"]))
	if str(fight_row.get("step_id", "")) != "fight":
		_fail("case c fight step=%s" % str(fight_row.get("step_id", "")))
	else:
		_pass("case c fight is next after declare")
	var fight_done: Dictionary = _eval(_jap_snap({"battle_started_player": true}), _prog(["welcome", "justify", "justify_wait", "declare"]))
	if str(fight_done.get("step_id", "")) != "fight" or str(fight_done.get("state", "")) != "done":
		_fail("case c battle_started_player step=%s state=%s" % [str(fight_done.get("step_id", "")), str(fight_done.get("state", ""))])
	else:
		_pass("case c battle_started_player completes fight")
	var cue_atk: Dictionary = _eval(_jap_snap({"cue_order_attack": true}), _prog(["welcome", "justify", "justify_wait", "declare"]))
	if str(cue_atk.get("step_id", "")) != "fight" or str(cue_atk.get("state", "")) != "done":
		_fail("case c cue_order_attack step=%s state=%s" % [str(cue_atk.get("step_id", "")), str(cue_atk.get("state", ""))])
	else:
		_pass("case c cue_order_attack completes fight")
	var save_row: Dictionary = _eval(_jap_snap({"cue_save_ok": true}), _prog(["welcome", "justify", "justify_wait", "declare", "fight"]))
	if str(save_row.get("step_id", "")) != "save" or str(save_row.get("state", "")) != "done":
		_fail("case c cue_save_ok step=%s state=%s" % [str(save_row.get("step_id", "")), str(save_row.get("state", ""))])
	else:
		_pass("case c cue_save_ok completes save")
	var save_fb: Dictionary = _eval(_jap_snap({"minutes_since_begin": 16.0}), _prog(["welcome", "justify", "justify_wait", "declare"]))
	if str(save_fb.get("step_id", "")) != "save":
		_fail("case c 15-minute save fallback got %s" % str(save_fb.get("step_id", "")))
	else:
		_pass("case c 15-minute save fallback")
	var ending: Dictionary = _eval(_jap_snap({"press_got_it": true}), _prog(["welcome", "justify", "justify_wait", "declare", "fight", "save"]))
	if str(ending.get("step_id", "")) != "ending" or str(ending.get("state", "")) != "done":
		_fail("case c ending press_got_it step=%s state=%s" % [str(ending.get("step_id", "")), str(ending.get("state", ""))])
	else:
		_pass("case c ending press_got_it completes")
	var at_war_skip: Dictionary = _eval(_jap_snap({"at_war_any": true, "at_war_with_target": true, "war_enemy_name": "China"}), _prog(["welcome"]))
	var sids: Array = at_war_skip.get("auto_skip_ids", [])
	if str(at_war_skip.get("state", "")) != "auto_skip" or not sids.has("justify") or not sids.has("declare"):
		_fail("case c already at war skip state=%s ids=%s" % [str(at_war_skip.get("state", "")), str(sids)])
	else:
		_pass("case c already at war auto-skips war steps")
	var justifying: Dictionary = _eval(_jap_snap({"player_has_justify": true, "justify_tag": "CHI"}), _prog(["welcome"]))
	if str(justifying.get("step_id", "")) != "justify":
		_fail("case c already justifying step=%s" % str(justifying.get("step_id", "")))
	elif str(justifying.get("state", "")) != "done" and str(justifying.get("state", "")) != "auto_skip":
		_fail("case c already justifying state=%s" % str(justifying.get("state", "")))
	else:
		_pass("case c already justifying resolves like GER")
	OS.set_environment("EOA_TUTORIAL", "")


func _case_d() -> void:
	OS.set_environment("EOA_TUTORIAL", "")
	var fresh: Dictionary = _domain.call("empty_progress")
	var snap := _jap_snap({"headless": false, "qa_run": false, "has_saves": false})
	var auto: Dictionary = _domain.call("dad_autostart_progress", snap, fresh)
	if not bool(auto.get("answered", false)) or not bool(auto.get("enabled", false)):
		_fail("case d dad_autostart_progress answered=%s enabled=%s" % [str(auto.get("answered", false)), str(auto.get("enabled", false))])
	elif bool(_domain.call("should_show_prompt", snap, auto)):
		_fail("case d prompt still shown after dad autostart")
	elif not bool(_domain.call("should_auto_start", snap, auto)):
		_fail("case d should_auto_start false after dad autostart")
	else:
		_pass("case d dad autostart: no prompt, enabled/answered, auto-start")
	var loaded := _jap_snap({"loaded_save": true, "headless": false, "qa_run": false})
	var loaded_p: Dictionary = _domain.call("dad_autostart_progress", loaded, _domain.call("empty_progress"))
	if bool(loaded_p.get("enabled", false)) or bool(_domain.call("should_auto_start", loaded, loaded_p)):
		_fail("case d loaded save started the guide")
	else:
		_pass("case d loaded save stays hidden")
	var done_p := _prog([])
	done_p["completed"] = true
	done_p["answered"] = true
	done_p["enabled"] = true
	if bool(_domain.call("should_auto_start", snap, done_p)):
		_fail("case d completed still auto-starts")
	else:
		_pass("case d completed does not restart")
	OS.set_environment("EOA_TUTORIAL", "0")
	var env0: Dictionary = _domain.call("dad_autostart_progress", snap, _domain.call("empty_progress"))
	if bool(env0.get("enabled", false)) or bool(_domain.call("should_auto_start", snap, env0)):
		_fail("case d EOA_TUTORIAL=0 still on")
	else:
		_pass("case d EOA_TUTORIAL=0 stays off")
	OS.set_environment("EOA_TUTORIAL", "")
	var ger_dad := _base_snap({"dad_build": true, "headless": false, "qa_run": false, "has_saves": false})
	var ger_p: Dictionary = _domain.call("empty_progress")
	if not bool(_domain.call("should_show_prompt", ger_dad, ger_p)):
		_fail("case d GER in dad build lost the prompt")
	else:
		_pass("case d GER in dad build still prompts as base")
	var ger_off := _base_snap({"headless": false, "qa_run": false, "has_saves": false})
	if not bool(_domain.call("should_show_prompt", ger_off, ger_p)):
		_fail("case d non-dad GER prompt lost")
	else:
		_pass("case d non-dad GER prompt unchanged")
	_pass("case d restart-after-abandon is applied in _on_boot_closed (node e)")


func _boot_world() -> bool:
	if _world_booted:
		return true
	var mm := root.get_node_or_null("/root/MapManager")
	var sm := root.get_node_or_null("/root/SupplyManager")
	var boot := load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if mm == null or boot == null:
		_fail("map boot scripts missing")
		return false
	if not bool(boot.call("boot", mm, sm, "JAP")):
		_fail("world boot failed")
		return false
	_set_player("JAP")
	var war := load("res://scripts/core/WarStateDomain.gd") as GDScript
	if war == null:
		_fail("war domain missing")
		return false
	war.call("reset_for_test")
	war.call("clear_rule_overrides")
	_world_booted = true
	_pass("world booted as JAP")
	return true


func _border_to(mm: Node, att: String, defender: String) -> int:
	if mm == null or not mm.has_method("get_provinces_by_owner"):
		return -1
	var owned: Array = mm.call("get_provinces_by_owner", att)
	owned.sort()
	for pid_v in owned:
		var pid := int(pid_v)
		var nbrs: Array = mm.call("get_adjacent_provinces", pid, true)
		nbrs.sort()
		for nid_v in nbrs:
			var n: Object = mm.call("get_province", int(nid_v))
			if n == null or bool(n.get("is_sea")):
				continue
			if str(n.get("owner_tag")).strip_edges().to_upper() == defender:
				return int(nid_v)
	return -1


func _war_blob() -> String:
	var war := load("res://scripts/core/WarStateDomain.gd") as GDScript
	if war == null:
		return ""
	var bits := {
		"at_war_chi": bool(war.call("is_at_war", "JAP", "CHI")),
		"has_j": bool(war.call("player_has_justify", "CHI")),
		"days": int(war.call("player_justify_days_left", "CHI")),
		"ready": bool(war.call("player_justify_is_ready_for", "CHI")),
		"enemies": str(war.call("enemies_of", "JAP")),
	}
	return JSON.stringify(bits)


func _queue_blob() -> String:
	var sp := root.get_node_or_null("/root/SessionPlayers")
	if sp == null:
		return "[]"
	var q: Variant = sp.get("command_queue")
	return JSON.stringify(q)


func _case_e() -> void:
	ProjectSettings.set_setting("eoa/dad_build", true)
	if _domain.has_method("reset_for_test"):
		_domain.call("reset_for_test")
	if not _boot_world():
		ProjectSettings.set_setting("eoa/dad_build", false)
		return
	_set_player("JAP")
	var guide := root.get_node_or_null("/root/FirstSessionGuide")
	if guide == null:
		_fail("case e FirstSessionGuide missing")
		ProjectSettings.set_setting("eoa/dad_build", false)
		return
	if guide.has_method("_reset_session"):
		guide.call("_reset_session", false)
	var snap: Dictionary = guide.call("_snapshot_now")
	print("JAP_GUIDE1 snap tag=%s dad=%s target=%s name=%s" % [
		str(snap.get("player_tag", "")), str(snap.get("dad_build", false)),
		str(snap.get("target_tag", "")), str(snap.get("target_name", "")),
	])
	if str(snap.get("player_tag", "")) != "JAP" or not bool(snap.get("dad_build", false)):
		_fail("case e snapshot player=%s dad=%s" % [str(snap.get("player_tag", "")), str(snap.get("dad_build", false))])
	elif str(snap.get("target_tag", "")) != "CHI":
		_fail("case e target_tag=%s want CHI" % str(snap.get("target_tag", "")))
	elif str(snap.get("target_name", "")).find("China") < 0:
		_fail("case e target_name=%s want China" % str(snap.get("target_name", "")))
	else:
		_pass("case e snapshot JAP / dad_build / CHI / China before justify")
	var mm := root.get_node_or_null("/root/MapManager")
	var chi_pid := _border_to(mm, "JAP", "CHI")
	if chi_pid <= 0:
		_fail("case e no JAP–CHI border")
		ProjectSettings.set_setting("eoa/dad_build", false)
		return
	var war := load("res://scripts/core/WarStateDomain.gd") as GDScript
	war.call("reset_for_test")
	war.call("clear_rule_overrides")
	var started: Dictionary = war.call("begin_player_justify_from_province", chi_pid)
	print("JAP_GUIDE1 justify %s" % str(started))
	if not bool(started.get("ok", false)):
		_fail("case e justify failed %s" % str(started))
		ProjectSettings.set_setting("eoa/dad_build", false)
		return
	var after: Dictionary = guide.call("_snapshot_now")
	print("JAP_GUIDE1 after justify_tag=%s days=%s" % [str(after.get("justify_tag", "")), str(after.get("player_justify_days_left", -1))])
	if str(after.get("justify_tag", "")) != "CHI":
		_fail("case e justify_tag=%s want CHI" % str(after.get("justify_tag", "")))
	elif int(after.get("player_justify_days_left", -1)) != 14:
		_fail("case e days_left=%s want 14" % str(after.get("player_justify_days_left", -1)))
	else:
		_pass("case e justify CHI with 14 days left")
	var active := str(guide.call("_active_target_tag"))
	if active != "CHI":
		_fail("case e _active_target_tag=%s want CHI" % active)
	else:
		_pass("case e _active_target_tag is CHI")
	var war_before := _war_blob()
	var q_before := _queue_blob()
	for _i in 4:
		if guide.has_method("_eval_now"):
			guide.call("_eval_now")
		await process_frame
	var war_after := _war_blob()
	var q_after := _queue_blob()
	if war_before != war_after:
		_fail("case e WarStateDomain changed across guide ticks")
	elif q_before != q_after:
		_fail("case e command queue changed across guide ticks")
	else:
		_pass("case e read-only: war state and command queue unchanged")
	var stale: Dictionary = _domain.call("empty_progress")
	stale["answered"] = true
	stale["enabled"] = true
	stale["completed"] = false
	stale["done_steps"] = ["welcome", "justify"]
	guide.set("_progress", stale)
	guide.set("_loaded_save", false)
	guide.call("_on_boot_closed", {"mode": "new"})
	var cleared: Dictionary = guide.get("_progress")
	var left: Array = cleared.get("done_steps", []) if cleared.get("done_steps", []) is Array else []
	if not left.is_empty() or not bool(cleared.get("reshow_welcome", false)):
		_fail("case e abandon restart done=%s reshow=%s" % [str(left), str(cleared.get("reshow_welcome", false))])
	else:
		_pass("case e new-game Begin clears stale done_steps")
	ProjectSettings.set_setting("eoa/dad_build", false)


func _case_f() -> void:
	var db := load("res://scripts/core/DadBuild.gd") as GDScript
	var title_scr := load(SRC_TITLE) as GDScript
	if db == null or title_scr == null:
		_fail("case f DadBuild or LivingTitleBoot missing")
		return
	ProjectSettings.set_setting("eoa/dad_build", true)
	db.call("reset_for_test")
	if not bool(db.call("shows_tutorial")):
		_fail("case f shows_tutorial false when ON")
	else:
		_pass("case f DadBuild.shows_tutorial true when ON")
	var title: Node = title_scr.new()
	title.name = "LivingTitleBootJapGuide"
	root.add_child(title)
	await process_frame
	await process_frame
	if title.find_child("BtnTutorial", true, false) == null:
		_fail("case f BtnTutorial missing when dad ON")
	else:
		_pass("case f BtnTutorial present on LivingTitleBoot when ON")
	title.set("_closed", true)
	title.set("_tag", "JAP")
	title.set("_year", 1936)
	title.call("start_tutorial_from_title")
	if str(title.get("_tag")) != "JAP" or int(title.get("_year")) != 1936:
		_fail("case f start_tutorial_from_title forced tag=%s year=%s" % [str(title.get("_tag")), str(title.get("_year"))])
	else:
		_pass("case f dad ON keeps JAP 1936")
	var toast_on := _toast_has("Germany")
	if toast_on:
		_fail("case f dad ON showed a Germany toast")
	else:
		_pass("case f dad ON shows no Germany toast")
	title.queue_free()
	await process_frame
	ProjectSettings.set_setting("eoa/dad_build", false)
	db.call("reset_for_test")
	var title_off: Node = title_scr.new()
	title_off.name = "LivingTitleBootJapGuideOff"
	root.add_child(title_off)
	await process_frame
	title_off.set("_closed", true)
	title_off.set("_tag", "JAP")
	title_off.set("_year", 1936)
	title_off.call("start_tutorial_from_title")
	if str(title_off.get("_tag")) != "GER" or int(title_off.get("_year")) != 1936:
		_fail("case f dad OFF tag=%s year=%s want GER 1936" % [str(title_off.get("_tag")), str(title_off.get("_year"))])
	else:
		_pass("case f dad OFF forces GER 1936")
	title_off.queue_free()
	await process_frame
	var src := FileAccess.get_file_as_string(SRC_TITLE)
	if src.find("The guide uses Germany, 1936.") < 0:
		_fail("case f OFF path lost the Germany toast")
	else:
		_pass("case f OFF path still has the Germany toast")


func _toast_has(needle: String) -> bool:
	var ui := root.get_node_or_null("/root/LeaderEventUI")
	if ui == null or needle.is_empty():
		return false
	return _node_text(ui).find(needle) >= 0


func _node_text(n: Node) -> String:
	var bits := ""
	if n is Label:
		bits += (n as Label).text + "\n"
	for c in n.get_children():
		if c is Node:
			bits += _node_text(c)
	return bits


func _case_g() -> void:
	var guide := FileAccess.get_file_as_string(SRC_GUIDE)
	var domain := FileAccess.get_file_as_string(SRC_DOMAIN)
	var blob := guide + "\n" + domain
	for token in WORLD_WRITES:
		if blob.find(token) >= 0:
			_fail("case g world-write '%s' in guide/domain" % token)
			return
	_pass("case g source fence: no declare/justify/start-battle/set-owner writes")


func _case_fight_reality() -> void:
	if not _boot_world():
		print("FIGHT_REALITY skipped: world not booted")
		return
	_set_player("JAP")
	var war := load("res://scripts/core/WarStateDomain.gd") as GDScript
	war.call("reset_for_test")
	war.call("clear_rule_overrides")
	war.call("set_rule_overrides", {"player_justify_days": 1})
	var mm := root.get_node_or_null("/root/MapManager")
	var tm := root.get_node_or_null("/root/TimeManager")
	var pid := _border_to(mm, "JAP", "CHI")
	if pid <= 0:
		_fail("FIGHT_REALITY no JAP–CHI border")
		war.call("clear_rule_overrides")
		return
	var started: Dictionary = war.call("begin_player_justify_from_province", pid)
	if not bool(started.get("ok", false)):
		_fail("FIGHT_REALITY justify failed %s" % str(started))
		war.call("clear_rule_overrides")
		return
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", false)
		tm.call("advance_days", 1)
		await process_frame
	var confirm := load("res://scripts/ui/DeclareWarConfirm.gd") as GDScript
	if confirm != null and confirm.has_method("set_skip_confirm_for_tests"):
		confirm.call("set_skip_confirm_for_tests", true)
	var prov: Object = mm.call("get_province", pid)
	var scr: Script = load("res://scripts/map/MapRenderer.gd") as Script
	var mr: Node = scr.new() as Node
	var panel := Panel.new()
	panel.name = "JapGuideAttackInspector"
	panel.visible = true
	panel.size = Vector2(560, 220)
	mr.set("info_panel", panel)
	mr.set("selected_province_id", pid)
	root.add_child(mr)
	root.add_child(panel)
	await process_frame
	mr.call("_update_attack_button", prov)
	var chrome := load("res://scripts/ui/CampaignWarChrome.gd") as GDScript
	chrome.call("mount", panel, prov)
	var declare := panel.get_node_or_null("BtnDeclareWar") as Button
	if declare != null:
		declare.pressed.emit()
		await process_frame
	mr.call("_update_attack_button", prov)
	var attack := panel.find_child("BtnAttackProvince", true, false) as Button
	var attack_text := ""
	var attack_disabled := true
	if attack != null:
		attack_text = attack.text.strip_edges()
		attack_disabled = attack.disabled
		attack.pressed.emit()
		await process_frame
	var bm := root.get_node_or_null("/root/BattleManager")
	var can := {}
	var opened := {}
	if bm != null and bm.has_method("can_assault_province"):
		can = bm.call("can_assault_province", "JAP", pid, -1)
	if bm != null and bm.has_method("start_land_battle"):
		opened = bm.call("start_land_battle", "JAP", pid, -1, "")
	print("FIGHT_REALITY pid=%d name=%s attack_text=%s disabled=%s" % [
		pid,
		str(prov.get("name") if prov != null else ""),
		attack_text,
		str(attack_disabled),
	])
	print("FIGHT_REALITY can_assault ok=%s reason=%s" % [str(can.get("ok", false)), str(can.get("reason", ""))])
	print("FIGHT_REALITY start_land_battle success=%s opened=%s reason=%s" % [
		str(opened.get("success", opened.get("ok", false))),
		str(opened.get("opened", false)),
		str(opened.get("reason", "")),
	])
	_pass("FIGHT_REALITY recorded Attack button + BattleManager return")
	mr.queue_free()
	panel.queue_free()
	war.call("clear_rule_overrides")
	war.call("reset_for_test")
	await process_frame


func _case_h() -> void:
	ProjectSettings.set_setting("eoa/dad_build", false)
	OS.set_environment("EOA_DAD_BUILD", "")
	if _domain.has_method("reset_for_test"):
		_domain.call("reset_for_test")
	var jap_off: Dictionary = _domain.call("spec_for", "JAP", false)
	var rows: Array = jap_off.get("steps", []) if jap_off.get("steps", []) is Array else []
	if rows.size() != 12:
		_fail("case h switch off spec_for JAP steps=%d" % rows.size())
		return
	var fra: Dictionary = _eval(_base_snap({"player_tag": "FRA", "dad_build": false}), _prog(["welcome", "time", "map_modes", "inspector", "units"]))
	var fids: Array = fra.get("auto_skip_ids", [])
	if str(fra.get("state", "")) != "auto_skip" or not fids.has("justify"):
		_fail("case h FRA skip lost after switch off")
		return
	if _md5_path(GER_JSON) != GER_MD5:
		_fail("case h GER JSON md5 moved")
		return
	_pass("case h switch off: GER spec, FRA auto-skip, GER JSON md5")
