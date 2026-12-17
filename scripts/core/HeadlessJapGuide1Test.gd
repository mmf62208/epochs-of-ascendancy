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
var _scan: Dictionary = {}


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
	_case_i()
	await _case_j()
	_case_k()
	await _case_m()
	await _case_l()
	_case_n()
	_case_o()
	await _case_p()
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
			if str(row.get("status", "")) != "Waiting for you: press Start battle":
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
	_spawn_jap_1936_start()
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
	var bm := root.get_node_or_null("/root/BattleManager")
	_scan = _fight_scan(mm, bm, mr, panel, pid)
	_pass("FIGHT_REALITY recorded Attack button + BattleManager return")
	mr.queue_free()
	panel.queue_free()
	war.call("clear_rule_overrides")
	war.call("reset_for_test")
	await process_frame


func _spawn_jap_1936_start() -> void:
	var lm := root.get_node_or_null("/root/LeaderManager")
	var mm := root.get_node_or_null("/root/MapManager")
	if lm == null or mm == null:
		print("FIGHT_SCAN spawn skipped: autoload missing")
		return
	var forms_v: Variant = lm.get("formations")
	if forms_v is Dictionary:
		(forms_v as Dictionary).clear()
	if lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", "JAP")
	var spawner_scr: GDScript = load("res://scripts/formations/FormationSpawner.gd") as GDScript
	if spawner_scr == null:
		print("FIGHT_SCAN spawn skipped: FormationSpawner missing")
		return
	var owned_v: Variant = spawner_scr.call("collect_owned_land_ids", "JAP")
	if not (owned_v is Array) or (owned_v as Array).is_empty():
		print("FIGHT_SCAN spawn skipped: JAP owns no land")
		return
	var owned: Array = owned_v as Array
	var borders: Array = _collect_border_ids(mm, "JAP", owned)
	var keys: Array = [903995, 903986, 904007]
	var spawner: Node = spawner_scr.new() as Node
	if spawner == null:
		print("FIGHT_SCAN spawn skipped: spawner did not construct")
		return
	spawner.call("spawn_test_formations_for_country", "JAP", 8, 903995, owned, keys, borders)
	spawner.free()
	var seed_line := "skipped"
	if lm.has_method("seed_1936_start_garrisons"):
		var seeded: Variant = lm.call("seed_1936_start_garrisons")
		if seeded is Dictionary:
			seed_line = "ok=%s placed=%s skipped=%s" % [
				str((seeded as Dictionary).get("ok", false)),
				str((seeded as Dictionary).get("placed", 0)),
				str((seeded as Dictionary).get("skipped_occupied", 0)),
			]
		else:
			seed_line = str(seeded)
	print("FIGHT_SCAN spawn borders=%d garrison_seed=%s" % [borders.size(), seed_line])


func _collect_border_ids(mm: Node, tag: String, owned: Array) -> Array:
	var owned_set: Dictionary = {}
	for raw in owned:
		owned_set[int(raw)] = true
	var out: Array = []
	var seen: Dictionary = {}
	if mm == null or not mm.has_method("get_adjacent_provinces"):
		return out
	for raw2 in owned:
		var pid := int(raw2)
		if pid <= 0 or seen.has(pid):
			continue
		var is_border := false
		var nbs_v: Variant = mm.call("get_adjacent_provinces", pid, true)
		if not (nbs_v is Array):
			continue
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
	out.sort()
	return out


func _pname(mm: Node, pid: int) -> String:
	if mm == null or pid <= 0:
		return ""
	var p: Object = mm.call("get_province", pid) as Object
	if p == null:
		return ""
	return str(p.get("name"))


func _owner_of(mm: Node, pid: int) -> String:
	if mm == null or pid <= 0:
		return ""
	var p: Object = mm.call("get_province", pid) as Object
	if p == null:
		return ""
	return str(p.get("owner_tag")).strip_edges().to_upper()


func _jap_land_rows(lm: Node) -> Array:
	var out: Array = []
	if lm == null or not lm.has_method("get_formations_for_country"):
		return out
	var forms_v: Variant = lm.call("get_formations_for_country", "JAP")
	if not (forms_v is Array):
		return out
	for raw in forms_v as Array:
		var f: Object = raw as Object
		if f == null:
			continue
		var ftype := str(f.get("formation_type"))
		if ftype != "division" and ftype != "garrison":
			continue
		var g1936 := false
		if f.has_meta("garrison_1936"):
			g1936 = bool(f.get_meta("garrison_1936"))
		var row: Dictionary = {
			"fid": str(f.get("formation_id")),
			"name": str(f.get("name")),
			"type": ftype,
			"pid": int(f.get("stationed_province_id")),
			"g1936": g1936,
			"real": ftype == "division" and not g1936,
		}
		out.append(row)
	return out


func _chi_border_pids(mm: Node) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	if mm == null or not mm.has_method("get_provinces_by_owner"):
		return out
	var owned: Array = mm.call("get_provinces_by_owner", "JAP")
	for pid_v in owned:
		var pid := int(pid_v)
		var self_p: Object = mm.call("get_province", pid) as Object
		if self_p == null or bool(self_p.get("is_sea")):
			continue
		if str(self_p.get("owner_tag")).strip_edges().to_upper() != "JAP":
			continue
		var nbs_v: Variant = mm.call("get_adjacent_provinces", pid, true)
		if not (nbs_v is Array):
			continue
		for nb in nbs_v as Array:
			var nid := int(nb)
			if seen.has(nid):
				continue
			var np: Object = mm.call("get_province", nid) as Object
			if np == null or bool(np.get("is_sea")):
				continue
			var owner := str(np.get("owner_tag")).strip_edges().to_upper()
			var ctrl := str(np.get("controller_tag")).strip_edges().to_upper()
			if owner != "CHI" and ctrl != "CHI":
				continue
			seen[nid] = true
			out.append(nid)
	out.sort()
	return out


func _jap_adj(mm: Node, pid: int) -> Array:
	var out: Array = []
	if mm == null:
		return out
	var nbs_v: Variant = mm.call("get_adjacent_provinces", pid, true)
	if not (nbs_v is Array):
		return out
	for nb in nbs_v as Array:
		var nid := int(nb)
		var np: Object = mm.call("get_province", nid) as Object
		if np == null or bool(np.get("is_sea")):
			continue
		if str(np.get("owner_tag")).strip_edges().to_upper() != "JAP":
			continue
		out.append(nid)
	out.sort()
	return out


func _supply_need(bm: Node) -> float:
	if bm == null:
		return 0.50
	var scr: Script = bm.get_script()
	if scr == null:
		return 0.50
	var cmap: Dictionary = scr.get_script_constant_map()
	return float(cmap.get("LIGHT_CAPTURE_MIN_SUPPLY", 0.50))


func _supply_of(bm: Node, pid: int) -> Dictionary:
	if bm == null or pid <= 0 or not bm.has_method("_land_side_supply_state"):
		return {"supply": -1.0, "kind": "missing", "pocket": false}
	var row_v: Variant = bm.call("_land_side_supply_state", "JAP", pid)
	if row_v is Dictionary:
		return row_v as Dictionary
	return {"supply": -1.0, "kind": "missing", "pocket": false}


func _in_supply(row: Dictionary, need: float) -> bool:
	if bool(row.get("pocket", false)):
		return false
	return float(row.get("supply", 0.0)) + 0.0001 >= need


func _has_defender(bm: Node, pid: int, owner: String) -> bool:
	if bm == null or not bm.has_method("get_divisions_at_province"):
		return false
	var tag := owner if not owner.is_empty() else "CHI"
	var rows_v: Variant = bm.call("get_divisions_at_province", pid, tag)
	if rows_v is Array and not (rows_v as Array).is_empty():
		return true
	if tag != "CHI":
		var chi_v: Variant = bm.call("get_divisions_at_province", pid, "CHI")
		if chi_v is Array and not (chi_v as Array).is_empty():
			return true
	return false


func _attack_state(mr: Node, panel: Node, prov: Object, pid: int) -> Dictionary:
	if mr == null or prov == null:
		return {"enabled": false, "text": "", "tip": "missing"}
	mr.set("selected_province_id", pid)
	mr.call("_update_attack_button", prov)
	var attack := panel.find_child("BtnAttackProvince", true, false) as Button
	if attack == null:
		return {"enabled": false, "text": "", "tip": "missing"}
	var tip := attack.tooltip_text.replace("\n", " ").replace("\r", " ").strip_edges()
	return {
		"enabled": attack.visible and not attack.disabled,
		"text": attack.text.strip_edges(),
		"tip": tip,
	}


func _scan_marches(mm: Node, bm: Node, units: Array, candidates: Array, need: float) -> Dictionary:
	var move_scr: GDScript = load("res://scripts/formations/FormationMovement.gd") as GDScript
	var dests: Array = []
	var dest_seen: Dictionary = {}
	for cid_v in candidates:
		for adj_v in _jap_adj(mm, int(cid_v)):
			var dest0 := int(adj_v)
			if dest_seen.has(dest0):
				continue
			dest_seen[dest0] = true
			dests.append(dest0)
	var path_ok := false
	var path_unit := ""
	var path_dest := ""
	var path_chi := ""
	var path_how := ""
	for u_v in units:
		if not (u_v is Dictionary):
			continue
		var u: Dictionary = u_v
		var station := int(u.get("pid", -1))
		var st_name := _pname(mm, station)
		var st_sup: Dictionary = _supply_of(bm, station)
		print(
			"FIGHT_SCAN_UNIT fid=%s name=%s type=%s g1936=%s real=%s pid=%d pname=%s supply=%.2f kind=%s"
			% [
				str(u.get("fid", "")),
				str(u.get("name", "")),
				str(u.get("type", "")),
				str(bool(u.get("g1936", false))),
				str(bool(u.get("real", false))),
				station,
				st_name,
				float(st_sup.get("supply", -1.0)),
				str(st_sup.get("kind", "")),
			]
		)
		if not bool(u.get("real", false)) or move_scr == null or bm == null:
			continue
		var fid := str(u.get("fid", ""))
		var already := ""
		for cid_v2 in candidates:
			var cid := int(cid_v2)
			if not _jap_adj(mm, cid).has(station):
				continue
			var gate_v: Variant = bm.call("light_capture_allowed", "JAP", station, cid, fid)
			var gate: Dictionary = gate_v if gate_v is Dictionary else {}
			var bit := "%d:%s:ok=%s:%s" % [
				cid, _pname(mm, cid), str(bool(gate.get("ok", false))), str(gate.get("reason", "")),
			]
			already = bit if already.is_empty() else already + ";" + bit
			if bool(gate.get("ok", false)) and not path_ok:
				path_ok = true
				path_unit = str(u.get("name", ""))
				path_dest = st_name
				path_chi = _pname(mm, cid)
				path_how = "already"
		var best_eta := 999999.0
		var best := ""
		for dest_v in dests:
			var dest := int(dest_v)
			if dest == station:
				continue
			var prev_v: Variant = move_scr.call("preview_own_land_march", fid, dest, "JAP")
			var prev: Dictionary = prev_v if prev_v is Dictionary else {}
			if not bool(prev.get("ok", false)):
				continue
			var dsup: Dictionary = _supply_of(bm, dest)
			if not _in_supply(dsup, need):
				continue
			for cid_v3 in candidates:
				var cid3 := int(cid_v3)
				if not _jap_adj(mm, cid3).has(dest):
					continue
				var gate2_v: Variant = bm.call("light_capture_allowed", "JAP", dest, cid3, "")
				var gate2: Dictionary = gate2_v if gate2_v is Dictionary else {}
				if not bool(gate2.get("ok", false)):
					continue
				var eta := float(prev.get("eta_days", 999999.0))
				if eta < best_eta:
					best_eta = eta
					best = "dest=%d:%s eta=%.1f hops=%s chi=%d:%s supply=%.2f" % [
						dest,
						_pname(mm, dest),
						eta,
						str(prev.get("hops", 0)),
						cid3,
						_pname(mm, cid3),
						float(dsup.get("supply", -1.0)),
					]
					if not path_ok:
						path_ok = true
						path_unit = str(u.get("name", ""))
						path_dest = _pname(mm, dest)
						path_chi = _pname(mm, cid3)
						path_how = "march"
		print(
			"FIGHT_SCAN_MARCH fid=%s name=%s from=%d:%s already=%s best=%s"
			% [
				fid,
				str(u.get("name", "")),
				station,
				st_name,
				already if not already.is_empty() else "none",
				best if not best.is_empty() else "none",
			]
		)
	return {
		"path_ok": path_ok,
		"path_unit": path_unit,
		"path_dest": path_dest,
		"path_chi": path_chi,
		"path_how": path_how,
	}


func _fight_scan(mm: Node, bm: Node, mr: Node, panel: Node, focus_pid: int) -> Dictionary:
	OS.set_environment("EOA_LIVE_F5_EQUIV", "1")
	var tm := root.get_node_or_null("/root/TimeManager")
	var light := false
	if tm != null and tm.has_method("is_interactive_light_sim"):
		light = bool(tm.call("is_interactive_light_sim"))
	print("FIGHT_SCAN light_sim=%s" % str(light))
	var lm := root.get_node_or_null("/root/LeaderManager")
	var units: Array = _jap_land_rows(lm)
	var candidates: Array = _chi_border_pids(mm)
	var need := _supply_need(bm)
	print("FIGHT_SCAN candidates=%d units=%d need=%.2f" % [candidates.size(), units.size(), need])
	var march: Dictionary = _scan_marches(mm, bm, units, candidates, need)
	var rows: Array = []
	for cid_v in candidates:
		var pid := int(cid_v)
		var prov: Object = mm.call("get_province", pid) as Object
		if prov == null:
			continue
		var owner := str(prov.get("owner_tag")).strip_edges().to_upper()
		var ctrl := str(prov.get("controller_tag")).strip_edges().to_upper()
		var defender := _has_defender(bm, pid, owner if not owner.is_empty() else ctrl)
		var adj_bits := ""
		var real_ready := false
		for adj_v in _jap_adj(mm, pid):
			var adj := int(adj_v)
			var sup: Dictionary = _supply_of(bm, adj)
			var here := ""
			var any_real := false
			for u_v in units:
				if not (u_v is Dictionary):
					continue
				var u: Dictionary = u_v
				if int(u.get("pid", -1)) != adj:
					continue
				if bool(u.get("real", false)):
					any_real = true
				var bit := "%s/%s/real=%s" % [
					str(u.get("name", "")), str(u.get("type", "")), str(bool(u.get("real", false))),
				]
				here = bit if here.is_empty() else here + "," + bit
			if here.is_empty():
				here = "none"
			var piece := "%d:%s:%s:sup=%.2f:need=%.2f:kind=%s" % [
				adj, _pname(mm, adj), here, float(sup.get("supply", -1.0)), need, str(sup.get("kind", "")),
			]
			adj_bits = piece if adj_bits.is_empty() else adj_bits + ";" + piece
			if any_real and _in_supply(sup, need):
				real_ready = true
		var atk: Dictionary = _attack_state(mr, panel, prov, pid)
		var can: Dictionary = {}
		if bm != null and bm.has_method("can_assault_province"):
			var can_v: Variant = bm.call("can_assault_province", "JAP", pid, -1)
			if can_v is Dictionary:
				can = can_v
		rows.append({
			"pid": pid,
			"name": str(prov.get("name")),
			"owner": owner,
			"ctrl": ctrl,
			"defender": defender,
			"adj": adj_bits,
			"attack_enabled": bool(atk.get("enabled", false)),
			"attack_text": str(atk.get("text", "")),
			"attack_tip": str(atk.get("tip", "")),
			"can_ok": bool(can.get("ok", false)),
			"can_reason": str(can.get("reason", "")),
			"real_ready": real_ready,
		})
	var order: Array = []
	for r_v in rows:
		if r_v is Dictionary and bool((r_v as Dictionary).get("defender", false)):
			order.append(r_v)
	for r_v2 in rows:
		if r_v2 is Dictionary and not bool((r_v2 as Dictionary).get("defender", false)):
			order.append(r_v2)
	var started_by: Dictionary = {}
	var stopped := false
	var real_spot := "none"
	var real_name := ""
	for r_v3 in order:
		if not (r_v3 is Dictionary):
			continue
		var r3: Dictionary = r_v3
		var pid3 := int(r3.get("pid", -1))
		var before := _owner_of(mm, pid3)
		var opened: Dictionary = {}
		if not stopped and bm != null and bm.has_method("start_land_battle"):
			var open_v: Variant = bm.call("start_land_battle", "JAP", pid3, -1, "")
			if open_v is Dictionary:
				opened = open_v
			if _owner_of(mm, pid3) != before:
				stopped = true
				opened["owner_flipped"] = true
		else:
			opened = {"success": false, "opened": false, "reason": "skipped after owner flip"}
		started_by[pid3] = opened
		if (
			real_spot == "none"
			and bool(r3.get("real_ready", false))
			and bool(r3.get("attack_enabled", false))
			and bool(opened.get("opened", false))
		):
			real_spot = str(pid3)
			real_name = str(r3.get("name", ""))
	var focus_opened: Dictionary = {}
	var focus_can_ok := false
	var focus_can_reason := ""
	var focus_atk_text := ""
	var focus_disabled := true
	var focus_seen := false
	for r_v4 in rows:
		if not (r_v4 is Dictionary):
			continue
		var r4: Dictionary = r_v4
		var pid4 := int(r4.get("pid", -1))
		var opened4: Dictionary = {}
		var got: Variant = started_by.get(pid4, {})
		if got is Dictionary:
			opened4 = got
		var start_ok := bool(opened4.get("success", opened4.get("ok", false)))
		var start_opened := bool(opened4.get("opened", false))
		var start_reason := str(opened4.get("reason", opened4.get("message", "")))
		start_reason = start_reason.replace("\n", " ").replace("\r", " ")
		print(
			"FIGHT_SCAN pid=%d name=%s owner=%s ctrl=%s defender=%s adj=%s attack_enabled=%s attack_text=%s attack_tip=%s can_assault=%s can_reason=%s start_ok=%s start_opened=%s start_reason=%s"
			% [
				pid4,
				str(r4.get("name", "")),
				str(r4.get("owner", "")),
				str(r4.get("ctrl", "")),
				str(bool(r4.get("defender", false))),
				str(r4.get("adj", "")),
				str(bool(r4.get("attack_enabled", false))),
				str(r4.get("attack_text", "")),
				str(r4.get("attack_tip", "")),
				str(bool(r4.get("can_ok", false))),
				str(r4.get("can_reason", "")),
				str(start_ok),
				str(start_opened),
				start_reason,
			]
		)
		if pid4 == focus_pid:
			focus_seen = true
			focus_opened = opened4
			focus_can_ok = bool(r4.get("can_ok", false))
			focus_can_reason = str(r4.get("can_reason", ""))
			focus_atk_text = str(r4.get("attack_text", ""))
			focus_disabled = not bool(r4.get("attack_enabled", false))
	if not focus_seen and bm != null:
		var focus_prov: Object = mm.call("get_province", focus_pid) as Object
		if focus_prov != null:
			var fatk: Dictionary = _attack_state(mr, panel, focus_prov, focus_pid)
			focus_atk_text = str(fatk.get("text", ""))
			focus_disabled = not bool(fatk.get("enabled", false))
		if bm.has_method("can_assault_province"):
			var fcan_v: Variant = bm.call("can_assault_province", "JAP", focus_pid, -1)
			if fcan_v is Dictionary:
				focus_can_ok = bool((fcan_v as Dictionary).get("ok", false))
				focus_can_reason = str((fcan_v as Dictionary).get("reason", ""))
		if bm.has_method("start_land_battle"):
			var fopen_v: Variant = bm.call("start_land_battle", "JAP", focus_pid, -1, "")
			if fopen_v is Dictionary:
				focus_opened = fopen_v
	print("FIGHT_SCAN_RESULT real_fight_spot=%s" % real_spot)
	print(
		"FIGHT_SCAN_PATH reachable=%s how=%s unit=%s dest=%s chi=%s"
		% [
			"yes" if bool(march.get("path_ok", false)) else "no",
			str(march.get("path_how", "")),
			str(march.get("path_unit", "")),
			str(march.get("path_dest", "")),
			str(march.get("path_chi", "")),
		]
	)
	var focus_reason := str(focus_opened.get("reason", focus_opened.get("message", "")))
	focus_reason = focus_reason.replace("\n", " ").replace("\r", " ")
	print("FIGHT_REALITY pid=%d name=%s attack_text=%s disabled=%s" % [
		focus_pid, _pname(mm, focus_pid), focus_atk_text, str(focus_disabled),
	])
	print("FIGHT_REALITY can_assault ok=%s reason=%s" % [str(focus_can_ok), focus_can_reason])
	print("FIGHT_REALITY start_land_battle success=%s opened=%s reason=%s" % [
		str(bool(focus_opened.get("success", focus_opened.get("ok", false)))),
		str(bool(focus_opened.get("opened", false))),
		focus_reason,
	])
	OS.set_environment("EOA_LIVE_F5_EQUIV", "")
	return {
		"real_fight_spot": real_spot,
		"real_fight_name": real_name,
		"path_ok": bool(march.get("path_ok", false)),
		"path_unit": str(march.get("path_unit", "")),
		"path_dest": str(march.get("path_dest", "")),
		"path_chi": str(march.get("path_chi", "")),
		"path_how": str(march.get("path_how", "")),
	}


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


func _case_i() -> void:
	OS.set_environment("EOA_TUTORIAL", "1")
	if not _domain.has_method("player_holds_snapshotted_province"):
		_fail("case i player_holds_snapshotted_province missing")
		OS.set_environment("EOA_TUTORIAL", "")
		return
	var chinese: Array = [902633, 902505]
	var held: bool = bool(_domain.call("player_holds_snapshotted_province", chinese, 902633, "JAP", "JAP"))
	var other: bool = bool(_domain.call("player_holds_snapshotted_province", chinese, 903995, "JAP", "JAP"))
	var still: bool = bool(_domain.call("player_holds_snapshotted_province", chinese, 902633, "CHI", "JAP"))
	if not held or other or still:
		_fail("case i helper held=%s other=%s still_chi=%s" % [str(held), str(other), str(still)])
		OS.set_environment("EOA_TUTORIAL", "")
		return
	_pass("case i helper: only a snapshotted Chinese pid held by the player counts")
	var done: Array = ["welcome", "justify", "justify_wait", "declare"]
	var cap: Dictionary = _eval(_jap_snap({"captured_chinese_province": true}), _prog(done))
	if str(cap.get("step_id", "")) != "fight" or str(cap.get("state", "")) != "done":
		_fail("case i capture step=%s state=%s" % [str(cap.get("step_id", "")), str(cap.get("state", ""))])
	else:
		_pass("case i captured_chinese_province completes JAP fight")
	var open_row: Dictionary = _eval(_jap_snap({"captured_chinese_province": false}), _prog(done))
	if str(open_row.get("step_id", "")) != "fight" or str(open_row.get("state", "")) == "done":
		_fail("case i no-capture step=%s state=%s" % [str(open_row.get("step_id", "")), str(open_row.get("state", ""))])
	else:
		_pass("case i fight stays open when no Chinese province was taken")
	var ger_done: Array = ["welcome", "time", "map_modes", "inspector", "units", "justify", "justify_wait", "declare", "march"]
	var ger_extra := {
		"player_unit_adjacent_enemy": true,
		"captured_chinese_province": true,
		"battle_started_player": false,
		"cue_order_attack": false,
	}
	var ger: Dictionary = _eval(_base_snap(ger_extra), _prog(ger_done))
	var ger_dad: Dictionary = _eval(_base_snap(ger_extra).merged({"dad_build": true}, true), _prog(ger_done))
	if str(ger.get("step_id", "")) != "fight" or str(ger.get("state", "")) == "done":
		_fail("case i GER fight step=%s state=%s" % [str(ger.get("step_id", "")), str(ger.get("state", ""))])
	elif str(ger_dad.get("step_id", "")) != "fight" or str(ger_dad.get("state", "")) == "done":
		_fail("case i GER dad fight step=%s state=%s" % [str(ger_dad.get("step_id", "")), str(ger_dad.get("state", ""))])
	else:
		_pass("case i GER fight stays open when a Chinese province is captured")
	var hint := "Press Start battle again each day until you take it."
	var siege: Dictionary = _eval(_jap_snap({"siege_daily_press": true}), _prog(done))
	if str(siege.get("step_id", "")) != "fight" or str(siege.get("state", "")) == "done":
		_fail("case i siege hint closed the step step=%s state=%s" % [str(siege.get("step_id", "")), str(siege.get("state", ""))])
	elif str(siege.get("status_text", "")) != hint:
		_fail("case i siege hint=%s" % str(siege.get("status_text", "")))
	else:
		_pass("case i siege hint on an open JAP fight")
	var ger_hint: Dictionary = _eval(_base_snap({
		"player_unit_adjacent_enemy": true,
		"siege_daily_press": true,
		"dad_build": true,
	}), _prog(ger_done))
	if str(ger_hint.get("status_text", "")) == hint:
		_fail("case i GER showed the JAP siege hint")
	else:
		_pass("case i GER status unchanged by the siege hint flag")
	OS.set_environment("EOA_TUTORIAL", "")


func _case_j() -> void:
	OS.set_environment("EOA_TUTORIAL", "1")
	var jap: Dictionary = _eval(_jap_snap({}), _prog([]))
	if int(jap.get("step_total", 0)) != 7:
		_fail("case j JAP step_total=%s" % str(jap.get("step_total", 0)))
		OS.set_environment("EOA_TUTORIAL", "")
		return
	var jn := int(jap.get("n", 0))
	var jchip: Dictionary = await _chip_and_dots(jap)
	if str(jchip.get("text", "")) != "STEP %d / 7" % jn:
		_fail("case j JAP chip=%s" % str(jchip.get("text", "")))
	elif int(jchip.get("dots", 0)) != 7:
		_fail("case j JAP dots=%s" % str(jchip.get("dots", 0)))
	else:
		_pass("case j JAP chip STEP %d / 7 and 7 dots" % jn)
	var ger: Dictionary = _eval(_base_snap({}), _prog([]))
	if ger.has("step_total"):
		_fail("case j GER model has step_total=%s" % str(ger.get("step_total", 0)))
		OS.set_environment("EOA_TUTORIAL", "")
		return
	var gn := int(ger.get("n", 0))
	var gchip: Dictionary = await _chip_and_dots(ger)
	if str(gchip.get("text", "")) != "STEP %d / 12" % gn:
		_fail("case j GER chip=%s" % str(gchip.get("text", "")))
	elif int(gchip.get("dots", 0)) != 12:
		_fail("case j GER dots=%s" % str(gchip.get("dots", 0)))
	else:
		_pass("case j GER chip STEP %d / 12 and 12 dots, no step_total override" % gn)
	OS.set_environment("EOA_TUTORIAL", "")


func _chip_and_dots(model: Dictionary) -> Dictionary:
	var scr: GDScript = load("res://scripts/ui/tutorial/TutorialCard.gd") as GDScript
	if scr == null:
		return {"text": "", "dots": -1}
	var card: Node = scr.new() as Node
	if card == null:
		return {"text": "", "dots": -1}
	card.name = "JapGuideStepChip"
	root.add_child(card)
	await process_frame
	card.call("present", model)
	await process_frame
	var chip: Label = card.get("_step_chip") as Label
	var text := ""
	if chip != null:
		text = chip.text
	var dots := 0
	for node in card.find_children("*", "ColorRect", true, false):
		if node.is_queued_for_deletion():
			continue
		var dot := node as ColorRect
		if dot != null and dot.size_flags_horizontal == Control.SIZE_SHRINK_CENTER and dot.size_flags_vertical == Control.SIZE_SHRINK_CENTER:
			dots += 1
	card.queue_free()
	await process_frame
	return {"text": text, "dots": dots}


func _case_k() -> void:
	var spot := str(_scan.get("real_fight_spot", "none"))
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(JAP_JSON))
	if not (parsed is Dictionary):
		_fail("case k JAP JSON did not parse")
		return
	var fight: Dictionary = {}
	var steps_v: Variant = (parsed as Dictionary).get("steps", [])
	if steps_v is Array:
		for raw in steps_v as Array:
			if raw is Dictionary and str((raw as Dictionary).get("id", "")) == "fight":
				fight = raw
	var body := str(fight.get("body", ""))
	var status := str(fight.get("status", ""))
	if spot != "none":
		var name := str(_scan.get("real_fight_name", ""))
		if name.is_empty() or body.find(name) < 0 or body.find("Sakju") >= 0:
			_fail("case k real-fight spot %s (%s) is not the step 5 example" % [spot, name])
			return
		_pass("case k real-fight spot %s %s is the step 5 example" % [spot, name])
		return
	if body.find("Sakju") >= 0:
		_fail("case k step 5 still names Sakju")
		return
	if body.find("CHN South") < 0 or body.find("Open fight") < 0 or body.find("Start battle") < 0 or body.find("March") < 0:
		_fail("case k step 5 does not name the empty-province goal")
		return
	if body.find("press Skip step") < 0:
		_fail("case k step 5 lost press Skip step")
		return
	if status.find("Start battle") < 0:
		_fail("case k status=%s" % status)
		return
	if not bool(_scan.get("path_ok", false)):
		_fail("case k no real division can reach a Chinese border province and capture it")
		return
	_pass(
		"case k empty capture: %s via %s to %s / %s"
		% [
			str(_scan.get("path_unit", "")),
			str(_scan.get("path_how", "")),
			str(_scan.get("path_dest", "")),
			str(_scan.get("path_chi", "")),
		]
	)


const EMPTY_CAPTURE_INFO := "No defenders here. Use Open fight, then Start battle each day to capture."
const SEARCH_PAUSE_HINT := "Click the map, then Space pauses"
const CHN_EAST_SAKJU := 902505
const CHN_EAST_HOP := 902521
const CHN_SOUTH_TONGXIAO := 902633
const CHN_SOUTH_JINHU := 902598
const CHN_SOUTH_FAR := 902646
## Guide step 5 names this hex. Division 7 at Tongxiao can take it with no march.
const GUIDE_CHN_SOUTH := 902633
const SAKJU := 903951
const GER_FRONT := 710173
const FRA_FRONT := 710739
const BERLIN := 710300
const FIX2_GER_FID := "fix2_ger_sel"
const FIX2_GER_NAME := "Fix2 Rhine Division"


func _div_n(bm: Node, pid: int, tag: String) -> int:
	if bm == null or not bm.has_method("get_divisions_at_province"):
		return -1
	var rows_v: Variant = bm.call("get_divisions_at_province", pid, tag)
	if rows_v is Array:
		return (rows_v as Array).size()
	return -1


func _borders_tag(mm: Node, pid: int, tag: String) -> bool:
	if mm == null or pid <= 0:
		return false
	var nbs_v: Variant = mm.call("get_adjacent_provinces", pid, true)
	if not (nbs_v is Array):
		return false
	for nb in nbs_v as Array:
		var np: Object = mm.call("get_province", int(nb)) as Object
		if np == null or bool(np.get("is_sea")):
			continue
		var own := str(np.get("owner_tag")).strip_edges().to_upper()
		var ctrl := str(np.get("controller_tag")).strip_edges().to_upper()
		if own == tag or ctrl == tag:
			return true
	return false


func _adjacent_pid(mm: Node, pid: int, other: int) -> bool:
	if mm == null or pid <= 0 or other <= 0:
		return false
	var nbs_v: Variant = mm.call("get_adjacent_provinces", pid, true)
	if not (nbs_v is Array):
		return false
	for nb in nbs_v as Array:
		if int(nb) == other:
			return true
	return false


func _copy_board(mr: Node, mm: Node) -> void:
	if mr == null or mm == null or not mm.has_method("get_all_provinces"):
		return
	var all: Dictionary = mm.call("get_all_provinces")
	for key in all.keys():
		mr.provinces[int(key)] = all[key]


func _copy_pid(mr: Node, mm: Node, pid: int) -> void:
	if mr == null or mm == null or pid <= 0:
		return
	var p: Object = mm.call("get_province", pid) as Object
	if p != null:
		mr.provinces[pid] = p


func _make_attack_mr() -> Node:
	var scr: Script = load("res://scripts/map/MapRenderer.gd") as Script
	if scr == null:
		return null
	var mr: Node = scr.new() as Node
	if mr == null:
		return null
	var ui := CanvasLayer.new()
	ui.name = "UI"
	mr.add_child(ui)
	var cam := Camera2D.new()
	cam.name = "MapCamera"
	cam.enabled = true
	mr.add_child(cam)
	return mr


func _free_sheet(mr: Node) -> void:
	if mr == null:
		return
	var ui := mr.get_node_or_null("UI")
	if ui == null:
		return
	var old := ui.get_node_or_null("OpenFightSheet")
	if old != null:
		ui.remove_child(old)
		old.free()


func _sheet_blob(mr: Node) -> String:
	if mr == null:
		return ""
	var ui := mr.get_node_or_null("UI")
	if ui == null:
		return ""
	var sheet := ui.get_node_or_null("OpenFightSheet")
	if sheet == null:
		return ""
	return _node_text(sheet)


func _blob_has_stale_front(blob: String) -> String:
	var needles: PackedStringArray = PackedStringArray([
		"710173", "710739", "Baden", "Bas-Rhin", "Germany", "France", " GER", "FRA",
	])
	for needle in needles:
		if blob.find(needle) >= 0:
			return needle
	return ""


func _toast_is_block(toast: String) -> bool:
	if toast.is_empty():
		return false
	var heads: PackedStringArray = PackedStringArray([
		"Out of supply",
		"Not at war",
		"No friendly",
		"Staging",
		"Not adjacent",
		"Cannot attack",
		"Retake",
		"Target",
		"No attacker",
		"MapManager",
	])
	for head in heads:
		if toast.begins_with(head) or toast.find(head) >= 0:
			return true
	return false


func _register_fix2_ger(lm: Node) -> void:
	var form_scr: GDScript = load("res://scripts/formations/Formation.gd") as GDScript
	if form_scr == null or lm == null:
		return
	var fo: Object = form_scr.new()
	if fo == null:
		return
	fo.set("formation_id", FIX2_GER_FID)
	fo.set("name", FIX2_GER_NAME)
	fo.set("country_tag", "GER")
	fo.set("formation_type", "division")
	fo.set("stationed_province_id", GER_FRONT)
	fo.set("strength", 1.0)
	fo.set("organization", 1.0)
	if lm.has_method("register_formation"):
		lm.call("register_formation", fo)


func _case_m() -> void:
	if not _world_booted:
		_fail("case m world not booted")
		return
	_set_player("JAP")
	var mm := root.get_node_or_null("/root/MapManager")
	var mr := _make_attack_mr()
	var search_scr: Script = load("res://scripts/ui/map/MapProvinceSearch.gd") as Script
	if mm == null or mr == null or search_scr == null:
		_fail("case m search harness missing")
		if mr != null:
			mr.free()
		return
	root.add_child(mr)
	var search: Node = search_scr.new() as Node
	if search == null:
		_fail("case m search did not construct")
		mr.queue_free()
		return
	root.add_child(search)
	await process_frame
	search.set("_map_renderer", mr)
	_copy_board(mr, mm)
	if search.has_method("rebuild_index"):
		search.call("rebuild_index")
	else:
		search.call("_rebuild_index")
	var south := int(search.call("resolve_search_query", "CHN South"))
	var south_fold := int(search.call("resolve_search_query", "chn south"))
	var east := int(search.call("resolve_search_query", "CHN East"))
	var id_near := int(search.call("resolve_search_query", "902633"))
	var id_hash := int(search.call("resolve_search_query", "#902633"))
	var id_far := int(search.call("resolve_search_query", "902646"))
	var berlin := int(search.call("resolve_search_query", "Berlin"))
	print(
		"JAP_GUIDE1_M resolve south=%d fold=%d east=%d id633=%d hash=%d id646=%d berlin=%d"
		% [south, south_fold, east, id_near, id_hash, id_far, berlin]
	)
	var ok := true
	if south == CHN_SOUTH_FAR or not _borders_tag(mm, south, "JAP") or _pname(mm, south) != "CHN South":
		_fail("case m resolve CHN South=%d (%s) is not a Japanese-border CHN South" % [south, _pname(mm, south)])
		ok = false
	if south_fold != south:
		_fail("case m chn south=%d want %d" % [south_fold, south])
		ok = false
	if east == CHN_SOUTH_FAR or not _adjacent_pid(mm, east, SAKJU) or _pname(mm, east) != "CHN East":
		_fail("case m resolve CHN East=%d (%s) is not Sakju-adjacent" % [east, _pname(mm, east)])
		ok = false
	if id_near != CHN_SOUTH_TONGXIAO:
		_fail("case m 902633 -> %d" % id_near)
		ok = false
	if id_hash != CHN_SOUTH_TONGXIAO:
		_fail("case m #902633 -> %d" % id_hash)
		ok = false
	if id_far != CHN_SOUTH_FAR:
		_fail("case m 902646 -> %d" % id_far)
		ok = false
	if berlin != BERLIN:
		_fail("case m Berlin -> %d want %d" % [berlin, BERLIN])
		ok = false
	if search.has_method("ensure_chrome_visible"):
		search.call("ensure_chrome_visible")
	var line: LineEdit = search.call("get_search_line") as LineEdit
	if line == null or line.tooltip_text != SEARCH_PAUSE_HINT:
		_fail("case m search hint is '%s'" % ("" if line == null else line.tooltip_text))
		ok = false
	else:
		var key := InputEventKey.new()
		key.pressed = true
		key.keycode = KEY_SPACE
		key.unicode = 32
		if str(search.call("_printable_char", key)) != " ":
			_fail("case m space is not a typed character")
			ok = false
		line.grab_focus()
		await process_frame
	var submitted := int(search.call("submit_from_live_ui", "CHN South"))
	print("JAP_GUIDE1_M submit south=%d" % submitted)
	if submitted != south or not _borders_tag(mm, submitted, "JAP") or submitted == CHN_SOUTH_FAR:
		_fail("case m submit CHN South=%d want border pid %d" % [submitted, south])
		ok = false
	if line != null and line.has_focus():
		_fail("case m focus stayed in the search box after Enter/Go")
		ok = false
	if line != null and search.has_method("_on_result_row_pressed"):
		line.grab_focus()
		search.call("_on_result_row_pressed", south)
		await process_frame
		if line.has_focus():
			_fail("case m focus stayed after a result-row pick")
			ok = false
	if ok:
		_pass("case m CHN South=%d CHN East=%d; exact ids and Berlin hold; focus released" % [south, east])
	search.queue_free()
	mr.queue_free()
	await process_frame


func _case_l() -> void:
	if not _world_booted:
		_fail("case l world not booted")
		return
	var mm := root.get_node_or_null("/root/MapManager")
	var bm := root.get_node_or_null("/root/BattleManager")
	var lm := root.get_node_or_null("/root/LeaderManager")
	var war := load("res://scripts/core/WarStateDomain.gd") as GDScript
	if mm == null or bm == null or war == null:
		_fail("case l harness missing")
		return
	war.call("reset_for_test")
	war.call("clear_rule_overrides")
	var declared_v: Variant = war.call("declare_war", "JAP", "CHI", "player")
	var declared: Dictionary = declared_v if declared_v is Dictionary else {}
	if not bool(declared.get("ok", false)):
		_fail("case l declare JAP-CHI failed %s" % str(declared))
	_set_player("JAP")
	var mr := _make_attack_mr()
	if mr == null:
		_fail("case l renderer missing")
		return
	root.add_child(mr)
	await process_frame
	var ok := true
	var targets: Array[int] = [CHN_EAST_SAKJU, CHN_EAST_HOP, CHN_SOUTH_TONGXIAO]
	for pid in targets:
		_copy_pid(mr, mm, pid)
		mr.set("selected_formation_id", "")
		mr.set("attack_staging_province_id", -1)
		mr.set("debug_combat_attacker_province_id", -1)
		mr.set("selected_province_id", pid)
		mr.set("_last_inspector_toast", "")
		_free_sheet(mr)
		var g0 := _div_n(bm, GER_FRONT, "GER")
		var f0 := _div_n(bm, FRA_FRONT, "FRA")
		mr.call("_on_attack_province_pressed")
		var g1 := _div_n(bm, GER_FRONT, "GER")
		var f1 := _div_n(bm, FRA_FRONT, "FRA")
		var toast := str(mr.get("_last_inspector_toast"))
		var sheet := _sheet_blob(mr)
		var blob := "%s | %s" % [toast, sheet]
		print("JAP_GUIDE1_L pid=%d toast=%s sheet_len=%d ger %d->%d fra %d->%d" % [pid, toast, sheet.length(), g0, g1, f0, f1])
		if g0 != g1 or f0 != f1:
			_fail("case l pid %d fielded GER/FRA units %d->%d %d->%d" % [pid, g0, g1, f0, f1])
			ok = false
		var stale := _blob_has_stale_front(blob)
		if not stale.is_empty():
			_fail("case l pid %d stale battle (%s): %s" % [pid, stale, blob])
			ok = false
		var defs := _has_defender(bm, pid, _owner_of(mm, pid))
		if not sheet.is_empty():
			if not defs:
				_fail("case l pid %d opened a sheet with no defenders: %s" % [pid, sheet])
				ok = false
			elif sheet.find(str(pid)) < 0 and sheet.find(_pname(mm, pid)) < 0:
				_fail("case l pid %d sheet is not the selected target: %s" % [pid, sheet])
				ok = false
		elif toast != EMPTY_CAPTURE_INFO and not _toast_is_block(toast):
			_fail("case l pid %d toast='%s'" % [pid, toast])
			ok = false
	_set_player("GER")
	var ger_war_v: Variant = war.call("declare_war", "GER", "FRA", "player")
	var ger_war: Dictionary = ger_war_v if ger_war_v is Dictionary else {}
	if not bool(ger_war.get("ok", false)):
		_fail("case l declare GER-FRA failed %s" % str(ger_war))
		ok = false
	_copy_pid(mr, mm, GER_FRONT)
	_copy_pid(mr, mm, FRA_FRONT)
	var nbs_v: Variant = mm.call("get_adjacent_provinces", GER_FRONT, true)
	if nbs_v is Array:
		for nb in nbs_v as Array:
			_copy_pid(mr, mm, int(nb))
	_register_fix2_ger(lm)
	mr.set("selected_formation_id", FIX2_GER_FID)
	mr.set("attack_staging_province_id", -1)
	mr.set("selected_province_id", FRA_FRONT)
	mr.set("_last_inspector_toast", "")
	_free_sheet(mr)
	mr.call("_on_attack_province_pressed")
	var ger_toast := str(mr.get("_last_inspector_toast"))
	var ger_sheet := _sheet_blob(mr)
	var ger_fid := str(mr.get("selected_formation_id"))
	var ger_from := int(mr.get("attack_staging_province_id"))
	print("JAP_GUIDE1_L_GER fid=%s from=%d toast=%s sheet=%s" % [ger_fid, ger_from, ger_toast, ger_sheet])
	if ger_sheet.find(FIX2_GER_NAME) < 0 or ger_fid != FIX2_GER_FID or ger_from != GER_FRONT:
		_fail("case l GER control fid=%s from=%d sheet=%s toast=%s" % [ger_fid, ger_from, ger_sheet, ger_toast])
		ok = false
	if ok:
		_pass("case l JAP attack stays on the selected province; GER control kept %s" % FIX2_GER_NAME)
	mr.queue_free()
	await process_frame


func _case_n() -> void:
	var src := FileAccess.get_file_as_string("res://scripts/map/MapRenderer.gd")
	if src.find("static func open_fight_start_is_error") < 0:
		_fail("case n open_fight_start_is_error missing")
		return
	var scr: Script = load("res://scripts/map/MapRenderer.gd") as Script
	if scr == null:
		_fail("case n MapRenderer did not load")
		return
	var siege: Dictionary = {"success": false, "message": "Siege day 1 of 3 on CHN South. Keep the unit in place."}
	var counted: Dictionary = {"success": false, "message": "Siege day 2 of 3 (already counted today)"}
	var empty: Dictionary = {"success": true, "instant": true, "message": "empty hex · no Hold/Withdraw"}
	var supply: Dictionary = {"success": false, "reason": "out of supply"}
	var not_war: Dictionary = {"success": false, "reason": "Not at war with China"}
	if bool(scr.call("open_fight_start_is_error", siege)):
		_fail("case n siege day is an error")
	elif bool(scr.call("open_fight_start_is_error", counted)):
		_fail("case n already-counted siege day is an error")
	elif bool(scr.call("open_fight_start_is_error", empty)):
		_fail("case n empty-hex capture line is an error")
	elif not bool(scr.call("open_fight_start_is_error", supply)):
		_fail("case n out of supply is not an error")
	elif not bool(scr.call("open_fight_start_is_error", not_war)):
		_fail("case n not at war is not an error")
	elif src.find("static func open_fight_start_shows_toast") < 0:
		_fail("case n empty-hex capture toast is still shown")
	elif not bool(scr.call("open_fight_start_shows_toast", siege)):
		_fail("case n siege line is hidden")
	elif not bool(scr.call("open_fight_start_shows_toast", counted)):
		_fail("case n already-counted siege line is hidden")
	elif bool(scr.call("open_fight_start_shows_toast", empty)):
		_fail("case n empty-hex capture line is shown")
	elif bool(scr.call("open_fight_start_shows_toast", {"success": true, "instant": true})):
		_fail("case n blank capture line is shown")
	elif bool(scr.call("open_fight_start_shows_toast", {"success": true, "instant": true, "reason": "empty hex · no Hold/Withdraw"})):
		_fail("case n reason-only capture line is shown")
	elif not bool(scr.call("open_fight_start_shows_toast", supply)):
		_fail("case n supply refusal is hidden")
	elif not bool(scr.call("open_fight_start_shows_toast", not_war)):
		_fail("case n war refusal is hidden")
	elif not bool(scr.call("open_fight_start_shows_toast", {"success": true, "instant": true, "message": "held the line"})):
		_fail("case n other instant line is hidden")
	else:
		_pass("case n siege lines still show; empty-hex capture line is not shown; supply and war stay errors")


func _case_o() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(JAP_JSON))
	if not (parsed is Dictionary):
		_fail("case o JAP JSON did not parse")
		return
	var fight: Dictionary = {}
	var steps_v: Variant = (parsed as Dictionary).get("steps", [])
	if steps_v is Array:
		for raw in steps_v as Array:
			if raw is Dictionary and str((raw as Dictionary).get("id", "")) == "fight":
				fight = raw
	var title := str(fight.get("done_title", ""))
	var body := str(fight.get("done_body", ""))
	var low := body.to_lower()
	if title != "Province taken":
		_fail("case o done_title=%s" % title)
		return
	if body.find("Press") >= 0 or body.find("Hold") >= 0 or body.find("Withdraw") >= 0 or low.find("press") >= 0:
		_fail("case o done_body still names Press/Hold/Withdraw: %s" % body)
		return
	if body.find("province") < 0:
		_fail("case o done_body=%s" % body)
		return
	var search_scr: Script = load("res://scripts/ui/map/MapProvinceSearch.gd") as Script
	var hint := ""
	if search_scr != null:
		hint = str(search_scr.get_script_constant_map().get("SEARCH_PAUSE_HINT", ""))
	if hint != SEARCH_PAUSE_HINT:
		_fail("case o search hint constant '%s'" % hint)
		return
	_pass("case o step 5 done card is the capture; search hint is set")


func _case_p() -> void:
	OS.set_environment("EOA_LIVE_F5_EQUIV", "1")
	ProjectSettings.set_setting("eoa/dad_build", true)
	await _case_p_run()
	OS.set_environment("EOA_LIVE_F5_EQUIV", "")
	ProjectSettings.set_setting("eoa/dad_build", false)


func _date_key(tm: Node) -> int:
	if tm == null or not tm.has_method("get_current_date"):
		return 0
	var got: Variant = tm.call("get_current_date")
	if not (got is Dictionary):
		return 0
	var d: Dictionary = got
	return int(d.get("year", 0)) * 10000 + int(d.get("month", 0)) * 100 + int(d.get("day", 0))


func _date_stamp(tm: Node) -> String:
	var key := _date_key(tm)
	return "%04d-%02d-%02d" % [int(key / 10000), int((key / 100) % 100), key % 100]


func _rewind_calendar(tm: Node) -> void:
	if tm == null:
		return
	tm.set("current_year", 1936)
	tm.set("current_month", 1)
	tm.set("current_day", 1)
	tm.set("current_hour", 0)
	tm.set("total_days_elapsed", 0)
	tm.set("_accumulated_game_days", 0.0)
	tm.set("paused", true)
	var q: Variant = tm.get("_pending_sim_events")
	if q is Array:
		(q as Array).clear()
	tm.set("_sim_flush_scheduled", false)


func _advance_one_day(tm: Node) -> void:
	if tm == null:
		return
	OS.set_environment("EOA_LIVE_F5_EQUIV", "1")
	var light := false
	if tm.has_method("is_interactive_light_sim"):
		light = bool(tm.call("is_interactive_light_sim"))
	if light and tm.has_method("advance_days"):
		tm.set("paused", false)
		tm.call("advance_days", 1.0)
		var q: Variant = tm.get("_pending_sim_events")
		if q is Array:
			(q as Array).clear()
		tm.set("_sim_flush_scheduled", false)
		tm.set("paused", true)
		return
	var day := int(tm.get("current_day")) + 1
	var month := int(tm.get("current_month"))
	var year := int(tm.get("current_year"))
	if day > 31:
		day = 1
		month += 1
	if month > 12:
		month = 1
		year += 1
	tm.set("current_day", day)
	tm.set("current_month", month)
	tm.set("current_year", year)
	tm.set("total_days_elapsed", int(tm.get("total_days_elapsed")) + 1)


func _install_guide_centroids(mm: Node) -> void:
	if mm == null or bool(mm.get_meta("jap_guide_p_centroids", false)):
		return
	# Headless boot leaves _centroids empty, so every distance is 0 and the
	# lowest pid wins. Replace the map (get() handed back a copy) with the
	# real label anchors so 18 Jan onward uses the live distance tie-break.
	var built: Dictionary[int, Vector2] = {}
	var raw: Variant = mm.get("_centroids")
	if raw is Dictionary:
		var existing: Dictionary = raw
		for key_v in existing.keys():
			var key := int(key_v)
			var pos: Vector2 = existing[key_v] as Vector2
			if pos != Vector2.ZERO:
				built[key] = pos
	var tokyo := Vector2(7268.959352921698, 1393.555757282374)
	built[CHN_SOUTH_JINHU] = Vector2(6663.964444, 1594.198561)
	built[GUIDE_CHN_SOUTH] = Vector2(6788.869797, 1736.225167)
	built[CHN_SOUTH_FAR] = Vector2(6597.114381, 1755.868463)
	built[902566] = Vector2(6435.466667, 1434.966667)
	built[902601] = Vector2(6272.2, 1497.9)
	built[902634] = Vector2(6424.3, 1733.3)
	built[903995] = tokyo
	mm.set("_centroids", built)
	# Headless leaves the capital snapshot empty, so the ranker's distance
	# term stays 0 and the lowest pid wins. Snapshot the way a live session
	# does once campaign_capitulation is filled, then the nearer hex wins.
	var cap := -1
	var cap_scr := load("res://scripts/core/CapitulationDomain.gd") as GDScript
	if cap_scr != null:
		cap_scr.call("reset_for_test")
		cap_scr.call("ensure_snapshot")
		cap = int(cap_scr.call("resolve_capital", "JAP"))
	if cap <= 0:
		cap = 903995
	if not built.has(cap):
		built[cap] = tokyo
		mm.set("_centroids", built)
	var back := Vector2.ZERO
	if mm.has_method("get_province_centroid"):
		var back_v: Variant = mm.call("get_province_centroid", GUIDE_CHN_SOUTH)
		if back_v is Vector2:
			back = back_v
	mm.set_meta("jap_guide_p_centroids", true)
	print("JAP_GUIDE1_P centroids=on capital=%d readback=%s" % [cap, str(back)])


func _print_south_candidates(mm: Node, bm: Node, lm: Node) -> void:
	var pids: Array[int] = [902566, CHN_SOUTH_JINHU, 902601, GUIDE_CHN_SOUTH, 902634, CHN_SOUTH_FAR]
	var units: Array = _jap_land_rows(lm)
	for pid in pids:
		if _pname(mm, pid) != "CHN South":
			print("JAP_GUIDE1_P_CAND pid=%d name=%s" % [pid, _pname(mm, pid)])
			continue
		var bits := ""
		for adj_v in _jap_adj(mm, pid):
			var adj := int(adj_v)
			var here := ""
			for u_v in units:
				if not (u_v is Dictionary):
					continue
				var u: Dictionary = u_v
				if int(u.get("pid", -1)) != adj:
					continue
				var bit := "%s/%s/real=%s" % [str(u.get("name", "")), str(u.get("type", "")), str(bool(u.get("real", false)))]
				here = bit if here.is_empty() else here + "," + bit
			if here.is_empty():
				here = "none"
			var sup: Dictionary = _supply_of(bm, adj)
			var gate := ""
			if bm != null and bm.has_method("light_capture_allowed"):
				var gate_v: Variant = bm.call("light_capture_allowed", "JAP", adj, pid, "")
				if gate_v is Dictionary:
					gate = "ok=%s:%s" % [str(bool((gate_v as Dictionary).get("ok", false))), str((gate_v as Dictionary).get("reason", ""))]
			var piece := "%d:%s:%s:sup=%.2f:%s" % [adj, _pname(mm, adj), here, float(sup.get("supply", -1.0)), gate]
			bits = piece if bits.is_empty() else bits + ";" + piece
		if bits.is_empty():
			bits = "none"
		print(
			"JAP_GUIDE1_P_CAND pid=%d owner=%s empty=%s defenders=%s jap=%s"
			% [pid, _owner_of(mm, pid), str(_owner_of(mm, pid) == "CHI"), str(_has_defender(bm, pid, "CHI")), bits]
		)


func _station_for_capture(mm: Node, lm: Node, target: int) -> Dictionary:
	var units: Array = _jap_land_rows(lm)
	var fallback: Dictionary = {}
	for u_v in units:
		if not (u_v is Dictionary):
			continue
		var u: Dictionary = u_v
		var stay := int(u.get("pid", -1))
		if not _adjacent_pid(mm, stay, target):
			continue
		var row := {"fid": str(u.get("fid", "")), "from": stay, "name": str(u.get("name", "")), "real": bool(u.get("real", false))}
		if bool(u.get("real", false)):
			return row
		if fallback.is_empty():
			fallback = row
	return fallback


func _search_south(search: Node, query: String) -> int:
	if search == null:
		return -1
	return int(search.call("resolve_search_query", query))


func _case_p_run() -> void:
	var body_ok := _case_p_guide_body()
	if not _world_booted:
		_fail("case p world not booted")
		return
	_set_player("JAP")
	var mm := root.get_node_or_null("/root/MapManager")
	var bm := root.get_node_or_null("/root/BattleManager")
	var lm := root.get_node_or_null("/root/LeaderManager")
	var tm := root.get_node_or_null("/root/TimeManager")
	var guide := root.get_node_or_null("/root/FirstSessionGuide")
	if mm == null or tm == null or guide == null:
		_fail("case p harness missing")
		return
	var light := false
	if tm.has_method("is_interactive_light_sim"):
		light = bool(tm.call("is_interactive_light_sim"))
	print("JAP_GUIDE1_P light=%s guide=%s" % [str(light), str(guide != null)])
	_spawn_jap_1936_start()
	_print_south_candidates(mm, bm, lm)
	_rewind_calendar(tm)
	var war := load("res://scripts/core/WarStateDomain.gd") as GDScript
	if war == null:
		_fail("case p war domain missing")
		return
	war.call("reset_for_test")
	war.call("clear_rule_overrides")
	var border := _border_to(mm, "JAP", "CHI")
	if border <= 0:
		border = GUIDE_CHN_SOUTH
	var started_v: Variant = war.call("begin_player_justify_from_province", border)
	var started: Dictionary = started_v if started_v is Dictionary else {}
	if not bool(started.get("ok", false)):
		_fail("case p justify failed %s" % str(started))
	var steps := 0
	while _date_key(tm) < 19360115 and steps < 20:
		_advance_one_day(tm)
		steps += 1
	var days_left := int(war.call("player_justify_days_left", "CHI"))
	print("JAP_GUIDE1_P justify_ok=%s days_left=%d date=%s steps=%d" % [str(bool(started.get("ok", false))), days_left, _date_stamp(tm), steps])
	if days_left != 0:
		_fail("case p justify not ready on %s days_left=%d" % [_date_stamp(tm), days_left])
	var declared_v: Variant = war.call("declare_war", "JAP", "CHI", "player")
	var declared: Dictionary = declared_v if declared_v is Dictionary else {}
	if not bool(declared.get("ok", false)):
		_fail("case p declare failed %s" % str(declared))
	var mr := _make_attack_mr()
	var search_scr: Script = load("res://scripts/ui/map/MapProvinceSearch.gd") as Script
	if mr == null or search_scr == null:
		_fail("case p search harness missing")
		return
	root.add_child(mr)
	var search: Node = search_scr.new() as Node
	if search == null:
		_fail("case p search did not construct")
		mr.queue_free()
		return
	root.add_child(search)
	await process_frame
	search.set("_map_renderer", mr)
	_copy_board(mr, mm)
	if search.has_method("rebuild_index"):
		search.call("rebuild_index")
	else:
		search.call("_rebuild_index")
	if search.has_method("get_search_line"):
		search.call("get_search_line")
	var ok := body_ok and bool(started.get("ok", false)) and bool(declared.get("ok", false)) and days_left == 0
	var seen := 0
	while seen < 10 and _date_key(tm) <= 19360121:
		var key := _date_key(tm)
		if key >= 19360118:
			_install_guide_centroids(mm)
		if key == 19360118:
			mr.set("selected_province_id", CHN_SOUTH_FAR)
		elif key == 19360119:
			mr.set("selected_province_id", GUIDE_CHN_SOUTH)
		elif key == 19360120:
			mr.set("selected_province_id", CHN_SOUTH_JINHU)
		var resolved := _search_south(search, "CHN South")
		var folded := _search_south(search, "chn south")
		var submitted := int(search.call("submit_from_live_ui", "CHN South"))
		var stamp := _date_stamp(tm)
		print("JAP_GUIDE1_P day=%s resolve=%d submit=%d fold=%d" % [stamp, resolved, submitted, folded])
		if resolved != GUIDE_CHN_SOUTH or submitted != GUIDE_CHN_SOUTH or folded != GUIDE_CHN_SOUTH:
			_fail("case p %s resolve=%d submit=%d fold=%d want %d" % [stamp, resolved, submitted, folded, GUIDE_CHN_SOUTH])
			ok = false
		if key == 19360115:
			var east := _search_south(search, "CHN East")
			print("JAP_GUIDE1_P east=%d" % east)
			if not _adjacent_pid(mm, east, SAKJU) or _pname(mm, east) != "CHN East":
				_fail("case p CHN East=%d moved off Sakju" % east)
				ok = false
		if key >= 19360121:
			break
		_advance_one_day(tm)
		seen += 1
	if _date_key(tm) < 19360120:
		_fail("case p calendar stopped at %s" % _date_stamp(tm))
		ok = false
	var captured := _case_p_capture(mm, bm, lm, tm)
	if captured:
		var after_r := _search_south(search, "CHN South")
		var after_f := _search_south(search, "chn south")
		var after_s := int(search.call("submit_from_live_ui", "CHN South"))
		print("JAP_GUIDE1_P day=after-capture resolve=%d submit=%d fold=%d owner=%s" % [after_r, after_s, after_f, _owner_of(mm, GUIDE_CHN_SOUTH)])
		if after_r != GUIDE_CHN_SOUTH or after_s != GUIDE_CHN_SOUTH or after_f != GUIDE_CHN_SOUTH:
			_fail("case p after capture resolve=%d submit=%d fold=%d want %d" % [after_r, after_s, after_f, GUIDE_CHN_SOUTH])
			ok = false
	var berlin := _search_south(search, "Berlin")
	var id_near := _search_south(search, "902633")
	var id_hash := _search_south(search, "#902633")
	var id_far := _search_south(search, "902646")
	print("JAP_GUIDE1_P berlin=%d id633=%d hash=%d id646=%d" % [berlin, id_near, id_hash, id_far])
	if berlin != BERLIN or id_near != CHN_SOUTH_TONGXIAO or id_hash != CHN_SOUTH_TONGXIAO or id_far != CHN_SOUTH_FAR:
		_fail("case p berlin=%d id633=%d hash=%d id646=%d" % [berlin, id_near, id_hash, id_far])
		ok = false
	if ok:
		_pass("case p CHN South stays %d across 15-21 Jan and after capture" % GUIDE_CHN_SOUTH)
	search.queue_free()
	mr.queue_free()
	await process_frame


func _case_p_guide_body() -> bool:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(JAP_JSON))
	if not (parsed is Dictionary):
		_fail("case p JAP JSON did not parse")
		return false
	var fight: Dictionary = {}
	var steps_v: Variant = (parsed as Dictionary).get("steps", [])
	if steps_v is Array:
		for raw in steps_v as Array:
			if raw is Dictionary and str((raw as Dictionary).get("id", "")) == "fight":
				fight = raw
	var body := str(fight.get("body", ""))
	var needle := "(#%d)" % GUIDE_CHN_SOUTH
	if body.find("press Skip step") < 0:
		_fail("case p step 5 lost press Skip step")
		return false
	if body.find("CHN South") < 0 or body.find(needle) < 0:
		_fail("case p step 5 body does not name %s" % needle)
		return false
	if body.find("CHN East") >= 0:
		_fail("case p step 5 names CHN East")
		return false
	return true


func _case_p_capture(mm: Node, bm: Node, lm: Node, tm: Node) -> bool:
	if bm == null or not bm.has_method("start_land_battle"):
		print("JAP_GUIDE1_P capture=skipped reason=no start_land_battle")
		return false
	var station := _station_for_capture(mm, lm, GUIDE_CHN_SOUTH)
	if station.is_empty():
		print("JAP_GUIDE1_P capture=skipped reason=no adjacent unit")
		return false
	var fid := str(station.get("fid", ""))
	var from_pid := int(station.get("from", -1))
	print("JAP_GUIDE1_P capture_from=%d:%s fid=%s real=%s" % [from_pid, str(station.get("name", "")), fid, str(bool(station.get("real", false)))])
	for attempt in 4:
		var opened_v: Variant = bm.call("start_land_battle", "JAP", GUIDE_CHN_SOUTH, from_pid, fid)
		var opened: Dictionary = opened_v if opened_v is Dictionary else {}
		var msg := str(opened.get("message", opened.get("reason", ""))).replace("\n", " ")
		print(
			"JAP_GUIDE1_P capture_try=%d success=%s instant=%s owner=%s msg=%s"
			% [attempt + 1, str(bool(opened.get("success", false))), str(bool(opened.get("instant", false))), _owner_of(mm, GUIDE_CHN_SOUTH), msg]
		)
		if _owner_of(mm, GUIDE_CHN_SOUTH) == "JAP":
			return true
		_advance_one_day(tm)
	print("JAP_GUIDE1_P capture=skipped reason=owner stayed %s" % _owner_of(mm, GUIDE_CHN_SOUTH))
	return false
