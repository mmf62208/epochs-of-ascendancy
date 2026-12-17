extends SceneTree

## DR-4 nation-aware hints. Title status, Diplomacy default, inspector/chip
## labels across justify → ready → declare, and the one-shot ready notice.
## Guide card copy for the non-clicking declare line and the intentional pause.
## Class scripts are loaded at runtime so -s parse does not run before autoloads.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessDr4NationHintsTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const READY_PREFIX := "Justification ready: you can declare war on "

class _ReadyNoticeLog extends Logger:
	var lines: PackedStringArray = PackedStringArray()

	func _log_message(message: String, _error: bool) -> void:
		var t := message.strip_edges()
		if t.begins_with("[READY_NOTICE]") and lines.size() < 8:
			lines.append(t)


var _failures: int = 0


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_TUTORIAL", "")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessDr4NationHintsTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDr4NationHintsTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDr4NationHintsTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDr4NationHintsTest: ", msg)


func _script(path: String) -> GDScript:
	return load(path) as GDScript


func _run() -> void:
	await process_frame
	_test_guide_copy()
	_test_days_phrase()
	await _test_ready_card_fits()
	await _test_title()
	if not _boot_world():
		return
	(load("res://scripts/ui/DeclareWarConfirm.gd") as GDScript).call("set_skip_confirm_for_tests", true)
	await _test_diplomacy_defaults()
	await _test_justify_ready_declare()
	await _test_ready_notice_toast_coalesce()
	await _test_fix2()
	await _test_fix3()


func _test_guide_copy() -> void:
	OS.set_environment("EOA_TUTORIAL", "1")
	var domain := _script("res://scripts/core/TutorialGuideDomain.gd")
	if domain == null:
		_fail("guide domain missing")
		OS.set_environment("EOA_TUTORIAL", "")
		return
	var declare_prog: Dictionary = domain.call("empty_progress")
	declare_prog["enabled"] = true
	declare_prog["answered"] = true
	declare_prog["reshow_welcome"] = false
	declare_prog["done_steps"] = ["welcome", "time", "map_modes", "inspector", "units", "justify", "justify_wait"]
	var declare_row: Dictionary = domain.call("evaluate", _guide_snap({}), declare_prog)
	var declare_body := str(declare_row.get("body", ""))
	var declare_title := str(declare_row.get("title", ""))
	print("DR4_GUIDE declare title=%s body=%s keys=%s" % [declare_title, declare_body, str(declare_row.get("keys", []))])
	if str(declare_row.get("step_id", "")) != "declare":
		_fail("declare card step=%s" % str(declare_row.get("step_id", "")))
	elif declare_title != "Your claim is ready":
		_fail("declare title changed: %s" % declare_title)
	elif declare_body.find("reminder, not a button") < 0 or declare_body.find("paused because") < 0:
		_fail("declare card does not say it is paused or that the line is not a button: %s" % declare_body)
	elif declare_body.find("province panel") < 0:
		_fail("declare card does not point at the province panel: %s" % declare_body)
	else:
		var keys: Array = declare_row.get("keys", [])
		var fake := false
		for key_v in keys:
			if str(key_v).begins_with("Declare war"):
				fake = true
		if fake:
			_fail("declare card still shows a Declare war chip")
		elif not keys.has("Dipl"):
			_fail("declare card dropped Dipl: %s" % str(keys))
		else:
			_pass("declare card says paused, and the war line is a reminder")
	var wait_prog: Dictionary = domain.call("empty_progress")
	wait_prog["enabled"] = true
	wait_prog["answered"] = true
	wait_prog["reshow_welcome"] = false
	wait_prog["done_steps"] = ["welcome", "time", "map_modes", "inspector", "units", "justify"]
	var wait_row: Dictionary = domain.call("evaluate", _guide_snap({"player_has_justify": true, "justify_tag": "POL"}), wait_prog)
	var wait_body := str(wait_row.get("body", ""))
	print("DR4_GUIDE wait step=%s body=%s" % [str(wait_row.get("step_id", "")), wait_body])
	if str(wait_row.get("step_id", "")) != "justify_wait":
		_fail("justify_wait card step=%s" % str(wait_row.get("step_id", "")))
	elif wait_body.find("pauses the clock on purpose") < 0:
		_fail("justify_wait card does not say the pause is intentional: %s" % wait_body)
	elif wait_body.find("The guide pauses the game for you when it is ready.") < 0:
		_fail("justify_wait card dropped the ready-pause sentence: %s" % wait_body)
	else:
		_pass("justify_wait card says the ready pause is intentional")
	OS.set_environment("EOA_TUTORIAL", "")


func _guide_snap(extra: Dictionary) -> Dictionary:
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
		"at_war_with_target": false,
		"at_war_any": false,
		"player_has_justify": false,
		"justify_tag": "",
		"target_tag": "POL",
		"target_name": "Poland",
		"player_justify_ready": false,
		"player_justify_days_left": 14,
		"player_justify_days": 14,
		"campaign_end_open": false,
		"minutes_since_begin": 0.0,
	}
	for k in extra.keys():
		snap[k] = extra[k]
	return snap


func _test_title() -> void:
	var scr := _script("res://scripts/ui/LivingTitleBoot.gd")
	if scr == null:
		_fail("title script missing")
		return
	var boot: Node = scr.new()
	boot.name = "LivingTitleBoot"
	root.add_child(boot)
	await process_frame
	var want := {
		"JAP": "Japan",
		"ITA": "Italy",
		"GER": "Germany",
	}
	for tag_v in ["JAP", "ITA", "GER"]:
		var tag := str(tag_v)
		boot.call("_on_tag", tag)
		boot.call("_on_year", 1936)
		var status: Label = boot.get("_status") as Label
		var text := ""
		if status != null:
			text = status.text
		print("DR4_TITLE %s status=%s" % [tag, text])
		var place := str(want[tag])
		if text.find("Click Begin · %s · 1936" % place) < 0:
			_fail("title status for %s want '%s' got '%s'" % [tag, place, text])
		else:
			_pass("title status names %s · 1936" % place)
	boot.queue_free()
	await process_frame
	var tm := get_root().get_node_or_null("TimeManager")
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", false)


func _boot_world() -> bool:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	var mm := get_root().get_node_or_null("MapManager")
	var sm := get_root().get_node_or_null("SupplyManager")
	var boot := _script("res://scripts/core/CampaignLoopTestBoot.gd")
	if mm == null or boot == null:
		_fail("map boot scripts missing")
		return false
	if not bool(boot.call("boot", mm, sm, "GER")):
		_fail("world boot failed")
		return false
	_set_player("GER")
	var war := _script("res://scripts/core/WarStateDomain.gd")
	if war == null:
		_fail("war domain missing")
		return false
	war.call("reset_for_test")
	war.call("clear_rule_overrides")
	var tm := get_root().get_node_or_null("TimeManager")
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", false)
	_pass("world booted")
	return true


func _set_player(tag: String) -> void:
	var lm := get_root().get_node_or_null("LeaderManager")
	var sp := get_root().get_node_or_null("SessionPlayers")
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", tag)
	if sp != null and sp.has_method("setup_solo_play"):
		sp.call("setup_solo_play", tag)


func _war() -> GDScript:
	return _script("res://scripts/core/WarStateDomain.gd")


func _test_diplomacy_defaults() -> void:
	_war().call("reset_for_test")
	_set_player("JAP")
	var jap := await _open_diplomacy("")
	_expect_selected(jap, "JAP", "CHI")
	_free_view(jap)
	_set_player("ITA")
	var ita := await _open_diplomacy("")
	_expect_selected(ita, "ITA", "FRA")
	_free_view(ita)
	_set_player("GER")
	var ger := await _open_diplomacy("")
	_expect_selected(ger, "GER", "SOV")
	_free_view(ger)
	var focused := await _open_diplomacy("USA")
	_expect_selected(focused, "GER", "USA")
	_free_view(focused)
	var declared: Dictionary = _war().call("declare_war", "GER", "POL", "player")
	if not bool(declared.get("ok", false)):
		_fail("could not open a GER–POL war for the diplomacy default: %s" % str(declared))
	else:
		var at_war := await _open_diplomacy("")
		_expect_selected(at_war, "GER", "POL")
		_free_view(at_war)
	_war().call("reset_for_test")
	await process_frame


func _open_diplomacy(meta_tag: String) -> Node:
	var packed: PackedScene = load("res://scenes/ui/DiplomacyView.tscn") as PackedScene
	if packed == null:
		_fail("DiplomacyView scene missing")
		return null
	var view: Node = packed.instantiate()
	if not meta_tag.is_empty():
		view.set_meta("eoa_focus_country", meta_tag)
	root.add_child(view)
	await process_frame
	return view


func _free_view(view: Node) -> void:
	if view != null and is_instance_valid(view):
		view.queue_free()


func _expect_selected(view: Node, player: String, want: String) -> void:
	if view == null:
		_fail("%s diplomacy missing" % player)
		return
	var got := str(view.get("_selected_country")).strip_edges().to_upper()
	var shown := ""
	var selector: OptionButton = view.get("country_selector") as OptionButton
	if selector != null and selector.item_count > 0:
		shown = str(selector.get_item_metadata(selector.selected)).strip_edges().to_upper()
	print("DR4_DIP player=%s selected=%s shown=%s want=%s" % [player, got, shown, want])
	if got != want:
		_fail("%s diplomacy selected %s want %s" % [player, got, want])
	elif shown != want:
		_fail("%s diplomacy list shows %s want %s" % [player, shown, want])
	else:
		_pass("%s diplomacy opens on %s" % [player, want])


func _test_justify_ready_declare() -> void:
	_set_player("GER")
	_war().call("reset_for_test")
	var ui := get_root().get_node_or_null("LeaderEventUI")
	if ui != null and ui.has_method("clear_session_notices"):
		ui.call("clear_session_notices")
	var mm := get_root().get_node_or_null("MapManager")
	var pol_pid := _border_to(mm, "GER", "POL")
	if pol_pid <= 0:
		_fail("no GER–POL border province")
		return
	var started: Dictionary = _war().call("begin_player_justify_from_province", pol_pid)
	if not bool(started.get("ok", false)):
		_fail("justify start failed %s" % str(started))
		return
	var prov: Object = mm.call("get_province", pol_pid)
	var host := Panel.new()
	host.name = "Dr4Inspector"
	root.add_child(host)
	var chrome := _script("res://scripts/ui/CampaignWarChrome.gd")
	chrome.call("mount", host, prov)
	await process_frame
	var btn := host.get_node_or_null("BtnDeclareWar") as Button
	if btn == null or not btn.visible:
		_fail("inspector button missing after justify")
		return
	print("DR4_BTN start text=%s" % btn.text)
	if btn.text.find("Justify") < 0 or btn.text.find("Declare war on") >= 0:
		_fail("fresh justify button want Justify got %s" % btn.text)
	elif btn.text != "Justify (14 days)":
		_fail("fresh justify button want 'Justify (14 days)' got %s" % btn.text)
	else:
		_pass("inspector starts at %s" % btn.text)
	var hook := _script("res://scripts/ui/PlayNextHook.gd")
	if hook.has_method("ensure_chip_watch"):
		hook.call("ensure_chip_watch")
	var chip := _make_goal_chip("POL", "Poland", "Why: borders your frontier · ~14 days · Diplomacy")
	var why_lbl := chip.get_node_or_null("GoalWhy") as Label
	var attack := Button.new()
	attack.name = "BtnAttackProvince"
	attack.text = "Attack — justify first"
	attack.visible = true
	host.add_child(attack)
	var why_pending := str(hook.call("goal_why_line", "POL", "Poland"))
	print("DR4_WHY pending=%s" % why_pending)
	if not why_pending.begins_with("Why:") or why_pending.find("Diplomacy") < 0:
		_fail("pending chip why lost the Diplomacy line: %s" % why_pending)
	else:
		_pass("pending chip keeps Why / Diplomacy")
	var tm := get_root().get_node_or_null("TimeManager")
	if tm == null or not tm.has_method("advance_days") or not tm.has_method("set_paused"):
		_fail("TimeManager advance_days missing")
		return
	tm.call("set_paused", false)
	var before := _ready_news_count()
	print("DR4_NEWS before=%d elapsed=%s" % [before, str(tm.get("total_days_elapsed"))])
	var t0 := Time.get_ticks_msec()
	tm.call("advance_days", 13)
	print("DR4_ADVANCE 13 elapsed=%s ms=%d" % [str(tm.get("total_days_elapsed")), Time.get_ticks_msec() - t0])
	await process_frame
	if _ready_news_count() != before:
		_fail("ready notice fired before the claim was ready (count %d)" % _ready_news_count())
	elif btn.text.find("Declare war on") >= 0:
		_fail("button became Declare before day 14: %s" % btn.text)
	elif btn.text != "Justify (1 day)":
		_fail("day 13 inspector want 'Justify (1 day)' got %s" % btn.text)
	else:
		_pass("day 13 still justifying (%s)" % btn.text)
	tm.call("set_paused", false)
	tm.call("advance_days", 1)
	await process_frame
	print("DR4_BTN ready text=%s news=%d elapsed=%s" % [btn.text, _ready_news_count(), str(tm.get("total_days_elapsed"))])
	if btn.text.find("Declare war on") < 0 or btn.text.find("Poland") < 0:
		_fail("ready inspector want Declare war on Poland got %s" % btn.text)
	else:
		_pass("day advance relabeled inspector to %s" % btn.text)
	var why_ready := str(hook.call("goal_why_line", "POL", "Poland"))
	print("DR4_WHY ready=%s chip=%s" % [why_ready, why_lbl.text if why_lbl != null else ""])
	if why_ready != "Ready: declare war on Poland":
		_fail("ready chip want 'Ready: declare war on Poland' got %s" % why_ready)
	else:
		_pass("chip says the claim is ready")
	if why_lbl == null or why_lbl.text != "Ready: declare war on Poland":
		_fail("mounted GoalWhy at ready want 'Ready: declare war on Poland' got %s" % (why_lbl.text if why_lbl != null else "missing"))
	else:
		_pass("mounted GoalWhy refreshed at ready")
	var ready_count := _ready_news_count()
	var ready_line := READY_PREFIX + "Poland."
	if ready_count != 1 or not _news_has_exact(ready_line):
		_fail("ready notice want one '%s' got count=%d" % [ready_line, ready_count])
	else:
		_pass("justification-ready notice fired once")
	tm.call("set_paused", false)
	tm.call("advance_days", 1)
	await process_frame
	if _ready_news_count() != 1:
		_fail("ready notice repeated on the next day (count %d)" % _ready_news_count())
	else:
		_pass("ready notice did not repeat")
	if btn.disabled or not btn.visible:
		_fail("Declare button not pressable visible=%s disabled=%s text=%s" % [str(btn.visible), str(btn.disabled), btn.text])
		return
	btn.pressed.emit()
	await process_frame
	var at_war := bool(_war().call("is_at_war", "GER", "POL"))
	print("DR4_BTN after declare visible=%s text=%s at_war=%s" % [str(btn.visible), btn.text, str(at_war)])
	if not at_war:
		_fail("Declare press did not start the war")
	elif btn.visible:
		_fail("inspector still shows a war button after declare: %s" % btn.text)
	else:
		_pass("declare hides the inspector button")
	var why_war := str(hook.call("goal_why_line", "POL", "Poland"))
	print("DR4_WHY war=%s chip=%s attack vis=%s text=%s" % [
		why_war,
		why_lbl.text if why_lbl != null else "",
		str(attack.visible),
		attack.text,
	])
	if why_war != "At war with Poland":
		_fail("at-war chip want 'At war with Poland' got %s" % why_war)
	else:
		_pass("chip says at war")
	if why_lbl == null or why_lbl.text != "At war with Poland":
		_fail("mounted GoalWhy after declare want 'At war with Poland' got %s" % (why_lbl.text if why_lbl != null else "missing"))
	else:
		_pass("mounted GoalWhy refreshed after declare")
	if attack.visible and (attack.text.find("justify first") >= 0 or attack.text.strip_edges().is_empty()):
		_fail("stale Attack row after declare visible=%s text=%s" % [str(attack.visible), attack.text])
	else:
		_pass("inspector Attack justify-first row cleared after declare")
	if _ready_news_count() != 1:
		_fail("declare changed the ready-notice count to %d" % _ready_news_count())
	var granted: Dictionary = _war().call("grant_ready_player_justify", "FRA")
	print("DR4_LOAD grant=%s" % str(granted))
	if not bool(granted.get("ok", false)):
		_fail("could not stage an already-ready FRA justify: %s" % str(granted))
		return
	var slm := get_root().get_node_or_null("SaveLoadManager")
	if slm == null or not slm.has_signal("load_completed"):
		_fail("load_completed missing")
		return
	slm.emit_signal("load_completed", "dr4")
	tm.call("set_paused", false)
	tm.call("advance_days", 1)
	await process_frame
	var after_load := _ready_news_count()
	print("DR4_NEWS after_load=%d" % after_load)
	if after_load != 1 or _news_mentions_defender("France") or _news_mentions_defender("FRA"):
		_fail("loaded ready justify toasted (count %d)" % after_load)
	else:
		_pass("already-ready justify does not toast on load")
	chip.queue_free()
	host.queue_free()


func _test_days_phrase() -> void:
	var chrome := _script("res://scripts/ui/CampaignWarChrome.gd")
	if chrome == null or not chrome.has_method("days_phrase"):
		_fail("days_phrase helper missing")
		return
	var one := str(chrome.call("days_phrase", 1))
	var many := str(chrome.call("days_phrase", 14))
	print("DR4_DAYS one=%s many=%s" % [one, many])
	if one != "1 day":
		_fail("days=1 want '1 day' got %s" % one)
	else:
		_pass("Justify path singular is 1 day")
	if many != "14 days":
		_fail("days=14 want '14 days' got %s" % many)
	else:
		_pass("Justify path plural is 14 days")


func _test_ready_card_fits() -> void:
	OS.set_environment("EOA_TUTORIAL", "1")
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	var guide := get_root().get_node_or_null("FirstSessionGuide")
	if guide == null:
		_fail("FirstSessionGuide autoload missing")
		OS.set_environment("EOA_TUTORIAL", "")
		return
	guide.set_process(false)
	var domain := _script("res://scripts/core/TutorialGuideDomain.gd")
	var prog: Dictionary = domain.call("empty_progress")
	prog["enabled"] = true
	prog["answered"] = true
	prog["reshow_welcome"] = false
	prog["done_steps"] = ["welcome", "time", "map_modes", "inspector", "units", "justify", "justify_wait"]
	var row: Dictionary = domain.call("evaluate", _guide_snap({"player_justify_ready": true, "justify_tag": "POL"}), prog)
	row["visible"] = true
	if str(row.get("step_id", "")) != "declare":
		_fail("ready card step=%s want declare" % str(row.get("step_id", "")))
		guide.set_process(true)
		OS.set_environment("EOA_TUTORIAL", "")
		return
	if guide.has_method("_present_card"):
		guide.call("_present_card", row)
	var settle := 0
	while settle < 12:
		await process_frame
		settle += 1
	var card: Control = guide.get("_card") as Control
	if card == null:
		_fail("guide card missing")
		guide.set_process(true)
		OS.set_environment("EOA_TUTORIAL", "")
		return
	var body := card.find_child("Body", true, false) as Label
	if body == null:
		_fail("guide card Body missing")
		guide.set_process(true)
		OS.set_environment("EOA_TUTORIAL", "")
		return
	var copy := body.text
	print("DR4_CARD body_lines=%s max_vis=%s size=%s min=%s copy=%s" % [
		str(body.get_line_count()),
		str(body.max_lines_visible),
		str(card.size),
		str(card.get_combined_minimum_size()),
		copy,
	])
	if copy.find("Declare war on Poland") < 0:
		_fail("ready card dropped the Poland sentence: %s" % copy)
	elif copy.find("Declaring does not move troops.") < 0:
		_fail("ready card dropped the no-troops sentence: %s" % copy)
	var lines := body.get_line_count()
	if body.max_lines_visible >= 0:
		_fail("ready card still caps body max_lines_visible=%d line_count=%d" % [body.max_lines_visible, lines])
	else:
		_pass("ready card body is unclipped (%d lines)" % lines)
	var min_s := card.get_combined_minimum_size()
	if min_s.y > card.size.y + 1.0:
		_fail("ready card min-size %.1f taller than rect %.1f" % [min_s.y, card.size.y])
	elif card.size.y > 800.0:
		_fail("ready card taller than 1280x800 viewport: %.1f" % card.size.y)
	else:
		_pass("ready card min-size fits its rect")
	guide.set_process(true)
	OS.set_environment("EOA_TUTORIAL", "")


func _test_ready_notice_toast_coalesce() -> void:
	var ui := get_root().get_node_or_null("LeaderEventUI")
	if ui == null or not ui.has_method("post_news"):
		_fail("LeaderEventUI post_news missing")
		return
	if "force_toast_ui" in ui:
		ui.set("force_toast_ui", true)
	if "force_live_f5_toast_path" in ui:
		ui.set("force_live_f5_toast_path", true)
	else:
		var tm := get_root().get_node_or_null("TimeManager")
		if tm != null and "_live_f5_equiv_clock" in tm:
			tm.set("_live_f5_equiv_clock", true)
	if ui.has_method("clear_session_notices"):
		ui.call("clear_session_notices")
	ui.call("post_news", "Province captured", "GER captured Poznan from Poland (undefended)", "combat")
	await process_frame
	var after_one := _toast_count(ui)
	print("DR4_TOAST after_one=%d" % after_one)
	if after_one < 1:
		_fail("seed combat toast did not appear (count %d)" % after_one)
		_restore_toast_hooks(ui)
		return
	ui.call("post_news", "Province captured", "GER captured Krakow from Poland (undefended)", "combat")
	await process_frame
	var after_two := _toast_count(ui)
	print("DR4_TOAST after_two=%d" % after_two)
	if after_two != after_one:
		_fail("Province-captured coalescing did not collapse (one=%d two=%d)" % [after_one, after_two])
	else:
		_pass("Province-captured coalescing still collapses to one")
	var chrome := _script("res://scripts/ui/CampaignWarChrome.gd")
	chrome.call("_post_ready_notice", "CZE")
	await process_frame
	var after_ready := _toast_count(ui)
	var ready_line := READY_PREFIX + "Czechoslovakia."
	var alt_line := READY_PREFIX + "CZE."
	var visible := _toast_has_text(ui, "Justification ready") and _toast_has_text(ui, "declare war on")
	var hist := _news_has_exact(ready_line) or _news_has_exact(alt_line) or _news_mentions_defender("Czechoslovakia") or _news_mentions_defender("CZE")
	print("DR4_TOAST after_ready=%d visible=%s hist=%s" % [after_ready, str(visible), str(hist)])
	if not hist:
		_fail("ready notice missing from news_history")
	elif after_ready <= after_two or not visible:
		_fail("ready notice dropped by war coalesce (toasts %d→%d visible=%s)" % [after_two, after_ready, str(visible)])
	else:
		_pass("ready notice still toasts when a combat card is already up")
	_restore_toast_hooks(ui)


## FIX r2. Live chip target (not a pre-seeded POL meta), split ready notice
## above the guide card, and the declare path relabeling Attack.
func _test_fix2() -> void:
	_set_player("GER")
	_war().call("reset_for_test")
	_war().call("clear_rule_overrides")
	var hook := _script("res://scripts/ui/PlayNextHook.gd")
	hook.call("reset_goal_lock_for_test")
	var chrome := _script("res://scripts/ui/CampaignWarChrome.gd")
	chrome.call("reset_ready_notices_for_test")
	var ui := get_root().get_node_or_null("LeaderEventUI")
	if ui != null and "news_history" in ui:
		ui.news_history.clear()
	if ui != null and ui.has_method("clear_session_notices"):
		ui.call("clear_session_notices")
	var mm := get_root().get_node_or_null("MapManager")
	var suggested: Dictionary = _war().call("suggest_player_target")
	var sug_tag := str(suggested.get("tag", "")).strip_edges().to_upper()
	print("DR4_FIX2 suggest=%s" % sug_tag)
	if sug_tag != "FRA":
		_fail("GER preferred suggest want FRA got %s" % sug_tag)
	else:
		_pass("GER suggest stays France before a Poland claim")
	var pol_pid := _border_to(mm, "GER", "POL")
	if pol_pid <= 0:
		_fail("no GER–POL border")
		return
	_war().call("set_rule_overrides", {"player_justify_days": 1})
	var started: Dictionary = _war().call("begin_player_justify_from_province", pol_pid)
	if not bool(started.get("ok", false)):
		_fail("POL justify failed %s" % str(started))
		_war().call("clear_rule_overrides")
		return
	var waiting: Dictionary = hook.call("recommend", "GER")
	var wtag := str(waiting.get("target_tag", "")).strip_edges().to_upper()
	var wwhy := str(hook.call("goal_why_line", wtag, str(waiting.get("goal_name", ""))))
	var chip_tag := str(hook.call("chip_goal_target_tag", "GER"))
	print("DR4_FIX2 waiting tag=%s chip=%s label=%s why=%s" % [wtag, chip_tag, str(waiting.get("label", "")), wwhy])
	if wtag != "POL" or chip_tag != "POL":
		_fail("waiting chip target want POL got recommend=%s chip=%s why=%s" % [wtag, chip_tag, wwhy])
	elif wwhy.find("France") >= 0 or wwhy.find("~14") >= 0:
		_fail("waiting Poland why fell back to the 14-day France line: %s" % wwhy)
	elif not wwhy.begins_with("Why:") or wwhy.find("Diplomacy") < 0:
		_fail("waiting why lost Diplomacy: %s" % wwhy)
	else:
		_pass("waiting chip follows Poland (%s)" % wwhy)
	OS.set_environment("EOA_TUTORIAL", "1")
	var guide := get_root().get_node_or_null("FirstSessionGuide")
	if guide != null:
		guide.set_process(false)
		var domain := _script("res://scripts/core/TutorialGuideDomain.gd")
		var prog: Dictionary = domain.call("empty_progress")
		prog["enabled"] = true
		prog["answered"] = true
		prog["reshow_welcome"] = false
		prog["done_steps"] = ["welcome", "time", "map_modes", "inspector", "units", "justify", "justify_wait"]
		var row: Dictionary = domain.call("evaluate", _guide_snap({"player_justify_ready": true, "justify_tag": "POL"}), prog)
		row["visible"] = true
		if guide.has_method("_present_card"):
			guide.call("_present_card", row)
	if ui != null and "force_toast_ui" in ui:
		ui.set("force_toast_ui", true)
	var tm := get_root().get_node_or_null("TimeManager")
	if tm == null or not tm.has_method("advance_days"):
		_fail("TimeManager advance_days missing")
		return
	tm.call("set_paused", false)
	tm.call("advance_days", 1)
	await process_frame
	var ready_rec: Dictionary = hook.call("recommend", "GER")
	var rtag := str(ready_rec.get("target_tag", "")).strip_edges().to_upper()
	var rwhy := str(hook.call("goal_why_line", rtag, str(ready_rec.get("goal_name", ""))))
	print("DR4_FIX2 ready tag=%s label=%s why=%s" % [rtag, str(ready_rec.get("label", "")), rwhy])
	if rtag != "POL" or rwhy != "Ready: declare war on Poland":
		_fail("ready chip want 'Ready: declare war on Poland' got tag=%s why=%s" % [rtag, rwhy])
	else:
		_pass("ready chip names Poland")
	var notice := _latest_ready_notice()
	var ntitle := str(notice.get("title", ""))
	var nbody := str(notice.get("body", ""))
	print("DR4_FIX2 notice title=%s body=%s" % [ntitle, nbody])
	if ntitle == nbody or ntitle.is_empty():
		_fail("ready notice title and body are the same sentence: %s" % ntitle)
	elif ntitle != "Justification ready" or nbody != "You can declare war on Poland.":
		_fail("ready notice want split title/body got '%s' / '%s'" % [ntitle, nbody])
	else:
		_pass("ready notice title and body differ")
	var layer_n := _toast_layer_number(ui)
	print("DR4_FIX2 toast_layer=%d" % layer_n)
	if layer_n < 118:
		_fail("ready notice layer %d is under the guide card (118)" % layer_n)
	else:
		_pass("ready notice layer %d is above the guide card" % layer_n)
	var prov: Object = mm.call("get_province", pol_pid)
	var scr: Script = load("res://scripts/map/MapRenderer.gd") as Script
	var mr: Node = scr.new() as Node
	var panel := Panel.new()
	panel.name = "Dr4AttackInspector"
	panel.visible = true
	panel.size = Vector2(480, 160)
	mr.set("info_panel", panel)
	root.add_child(mr)
	root.add_child(panel)
	await process_frame
	mr.call("_update_attack_button", prov)
	var attack := panel.get_node_or_null("BtnAttackProvince") as Button
	if attack == null:
		_fail("Attack button missing before declare")
	else:
		print("DR4_FIX2 attack before vis=%s text=%s" % [str(attack.visible), attack.text])
		if attack.text.find("justify first") < 0:
			_fail("pre-declare Attack want justify first got %s" % attack.text)
		else:
			_pass("pre-declare Attack says justify first")
		chrome.call("mount", panel, prov)
		var declare := panel.get_node_or_null("BtnDeclareWar") as Button
		if declare == null:
			_fail("declare button missing on the open inspector")
		else:
			declare.pressed.emit()
			await process_frame
			var atxt := attack.text.strip_edges()
			print("DR4_FIX2 attack after vis=%s text=%s" % [str(attack.visible), attack.text])
			if (not attack.visible) or atxt.is_empty() or (not atxt.begins_with("Attack")) or atxt.find("justify first") >= 0:
				_fail("after declare Attack want a labelled Attack, got visible=%s text=%s" % [str(attack.visible), attack.text])
			else:
				_pass("after declare Attack is %s" % atxt)
	var war_rec: Dictionary = hook.call("recommend", "GER")
	var war_tag := str(war_rec.get("target_tag", "")).strip_edges().to_upper()
	var war_why := str(hook.call("goal_why_line", war_tag, str(war_rec.get("goal_name", ""))))
	print("DR4_FIX2 ger war tag=%s why=%s label=%s" % [war_tag, war_why, str(war_rec.get("label", ""))])
	if war_tag != "POL" or war_why != "At war with Poland" or war_why.find("~") >= 0 or war_why.find("14") >= 0:
		_fail("GER after declare want 'At war with Poland' got tag=%s why=%s" % [war_tag, war_why])
	else:
		_pass("GER chip says At war with Poland")
	mr.queue_free()
	_war().call("reset_for_test")
	hook.call("reset_goal_lock_for_test")
	chrome.call("reset_ready_notices_for_test")
	if ui != null and "news_history" in ui:
		ui.news_history.clear()
	_set_player("JAP")
	_war().call("set_rule_overrides", {"player_justify_days": 1})
	var chi_pid := _border_to(mm, "JAP", "CHI")
	if chi_pid <= 0:
		_fail("no JAP–CHI border")
	else:
		var chi_started: Dictionary = _war().call("begin_player_justify_from_province", chi_pid)
		if not bool(chi_started.get("ok", false)):
			_fail("CHI justify failed %s" % str(chi_started))
		else:
			tm.call("set_paused", false)
			tm.call("advance_days", 1)
			await process_frame
			var jready: Dictionary = hook.call("recommend", "JAP")
			var jrtag := str(jready.get("target_tag", "")).strip_edges().to_upper()
			var jrwhy := str(hook.call("goal_why_line", jrtag, str(jready.get("goal_name", ""))))
			print("DR4_FIX2 jap ready tag=%s why=%s" % [jrtag, jrwhy])
			var chi_prov: Object = mm.call("get_province", chi_pid)
			var host := Panel.new()
			host.name = "Dr4JapInspector"
			root.add_child(host)
			chrome.call("mount", host, chi_prov)
			var jbtn := host.get_node_or_null("BtnDeclareWar") as Button
			if jbtn == null:
				_fail("JAP declare button missing")
			else:
				jbtn.pressed.emit()
				await process_frame
			host.queue_free()
			var jrec: Dictionary = hook.call("recommend", "JAP")
			var jtag := str(jrec.get("target_tag", "")).strip_edges().to_upper()
			var jwhy := str(hook.call("goal_why_line", jtag, str(jrec.get("goal_name", ""))))
			print("DR4_FIX2 jap tag=%s why=%s label=%s" % [jtag, jwhy, str(jrec.get("label", ""))])
			if jtag != "CHI" or jwhy != "At war with China" or jwhy.find("~") >= 0 or jwhy.find("14") >= 0:
				_fail("JAP after declare want 'At war with China' got tag=%s why=%s" % [jtag, jwhy])
			else:
				_pass("JAP chip says At war with China")
	_war().call("clear_rule_overrides")
	_war().call("reset_for_test")
	hook.call("reset_goal_lock_for_test")
	if guide != null:
		guide.set_process(true)
	OS.set_environment("EOA_TUTORIAL", "")
	if ui != null and "force_toast_ui" in ui:
		ui.set("force_toast_ui", false)
	await _assert_sakju_supply(mm)


func _assert_sakju_supply(mm: Node) -> void:
	var sakju := 903951
	var tokyo := 903995
	_set_player("JAP")
	var country: Variant = mm.call("get_country", "JAP")
	if country is Dictionary:
		(country as Dictionary)["capital_province_id"] = tokyo
	var lm := get_root().get_node_or_null("LeaderManager")
	var fscr: GDScript = load("res://scripts/formations/Formation.gd") as GDScript
	if fscr == null or lm == null or not lm.has_method("register_formation"):
		_fail("cannot spawn Sakju garrison")
		return
	var formation: Object = fscr.new() as Object
	formation.set("formation_id", "dr4_sakju_g4")
	formation.set("country_tag", "JAP")
	formation.set("formation_type", "garrison")
	formation.set("name", "Garrison 4")
	formation.set("stationed_province_id", sakju)
	formation.set("strength", 1.0)
	formation.set("organization", 1.0)
	formation.set("readiness", 1.0)
	lm.call("register_formation", formation)
	OS.set_environment("EOA_LIVE_F5_EQUIV", "1")
	var scr: Script = load("res://scripts/map/MapRenderer.gd") as Script
	var mr: Node = scr.new() as Node
	var ui_layer := CanvasLayer.new()
	ui_layer.name = "UI"
	mr.add_child(ui_layer)
	root.add_child(mr)
	await process_frame
	mr.call("_show_unit_detail_popup", formation)
	var face := ""
	var card: Node = ui_layer.get_node_or_null("UnitDetailPopup")
	if card != null:
		for ch in card.find_children("*", "Label", true, false):
			var lab := ch as Label
			if lab != null and str(lab.text).contains("Stationed:"):
				face = lab.text
				break
	print("DR4_SAKJU_FACE %s" % face.replace("\n", " | "))
	if face.find("Supply") < 0:
		_fail("Sakju Garrison 4 card text missing Supply: %s" % face.replace("\n", " | "))
	else:
		_pass("Sakju Garrison 4 card contains Supply")
	OS.set_environment("EOA_LIVE_F5_EQUIV", "")
	mr.queue_free()


## FIX r3. Live Attack row (renderer-owned, reparented under InspectorActions)
## after the declare path, and the ready notice on layer 119 with or without
## the guide card, one [READY_NOTICE] line, then layer 90 after dismiss.
func _test_fix3() -> void:
	var ui := get_root().get_node_or_null("LeaderEventUI")
	var chrome := _script("res://scripts/ui/CampaignWarChrome.gd")
	var mm := get_root().get_node_or_null("MapManager")
	var tm := get_root().get_node_or_null("TimeManager")
	if ui == null or chrome == null or mm == null or tm == null:
		_fail("fix3 autoloads missing")
		return
	if ui.has_method("clear_session_notices"):
		ui.call("clear_session_notices")
	if "news_history" in ui:
		ui.news_history.clear()
	if "force_toast_ui" in ui:
		ui.set("force_toast_ui", true)
	chrome.call("reset_ready_notices_for_test")
	_set_guide_card_visible(false)
	if bool(ui.call("_guide_card_visible")):
		_fail("guide card still visible before the no-guide ready notice")
	else:
		_pass("guide card hidden for the no-guide ready notice")
	var spy := _ReadyNoticeLog.new()
	OS.add_logger(spy)
	_set_player("GER")
	_war().call("reset_for_test")
	_war().call("clear_rule_overrides")
	_war().call("set_rule_overrides", {"player_justify_days": 1})
	chrome.call("ensure_ready_watch")
	chrome.call("reset_ready_notices_for_test")
	var pol_pid := _border_to(mm, "GER", "POL")
	if pol_pid <= 0:
		_fail("fix3 no GER–POL border")
		OS.remove_logger(spy)
		return
	var started: Dictionary = _war().call("begin_player_justify_from_province", pol_pid)
	if not bool(started.get("ok", false)):
		_fail("fix3 POL justify failed %s" % str(started))
		OS.remove_logger(spy)
		return
	tm.call("set_paused", false)
	tm.call("advance_days", 1)
	await process_frame
	var want_ger := "[READY_NOTICE] nation=GER target=POL layer=119"
	var layer_off := _toast_layer_number(ui)
	print("DR4_FIX3 no_guide layer=%d lines=%s" % [layer_off, str(spy.lines)])
	if layer_off != 119:
		_fail("ready notice without guide card want layer 119 got %d" % layer_off)
	elif not _ready_line_once(spy, want_ger):
		_fail("ready notice without guide want one line '%s' got %s" % [want_ger, str(spy.lines)])
	else:
		_pass("ready notice without guide card is layer 119 (%s)" % want_ger)
	var before_next := spy.lines.size()
	tm.call("advance_days", 1)
	await process_frame
	print("DR4_FIX3 next_day lines=%s" % str(spy.lines))
	if spy.lines.size() != before_next or not _ready_line_once(spy, want_ger):
		_fail("ready notice printed again the next day: %s" % str(spy.lines))
	else:
		_pass("ready notice stays one line the next day")
	_dismiss_ready_toasts(ui)
	await process_frame
	var layer_back := _toast_layer_number(ui)
	print("DR4_FIX3 after_dismiss layer=%d" % layer_back)
	if layer_off != 119 or layer_back != 90:
		_fail("ready notice layer want 119 then 90 after dismiss got %d then %d" % [layer_off, layer_back])
	else:
		_pass("ready notice layer returns to 90 after dismiss")
	OS.remove_logger(spy)
	_set_guide_card_visible(true)
	if not bool(ui.call("_guide_card_visible")):
		_fail("guide card did not stay visible")
	else:
		_pass("guide card visible for the second ready notice")
	var spy_g := _ReadyNoticeLog.new()
	OS.add_logger(spy_g)
	_set_player("JAP")
	_war().call("reset_for_test")
	_war().call("set_rule_overrides", {"player_justify_days": 1})
	chrome.call("reset_ready_notices_for_test")
	var chi_pid := _border_to(mm, "JAP", "CHI")
	if chi_pid <= 0:
		_fail("fix3 no JAP–CHI border")
	else:
		var chi_started: Dictionary = _war().call("begin_player_justify_from_province", chi_pid)
		if not bool(chi_started.get("ok", false)):
			_fail("fix3 CHI justify failed %s" % str(chi_started))
		else:
			tm.call("set_paused", false)
			tm.call("advance_days", 1)
			await process_frame
			var want_jap := "[READY_NOTICE] nation=JAP target=CHI layer=119"
			var layer_on := _toast_layer_number(ui)
			print("DR4_FIX3 guide layer=%d lines=%s" % [layer_on, str(spy_g.lines)])
			if layer_on != 119 or not _ready_line_once(spy_g, want_jap):
				_fail("ready notice with guide card want layer 119 and '%s' got layer %d lines %s" % [want_jap, layer_on, str(spy_g.lines)])
			else:
				_pass("ready notice with guide card is layer 119 (%s)" % want_jap)
			var n_before := spy_g.lines.size()
			tm.call("advance_days", 1)
			await process_frame
			if spy_g.lines.size() != n_before:
				_fail("guide ready notice printed again the next day: %s" % str(spy_g.lines))
			else:
				_pass("guide ready notice stays one line the next day")
			_dismiss_ready_toasts(ui)
			await process_frame
			if _toast_layer_number(ui) != 90:
				_fail("guide ready notice left layer %d" % _toast_layer_number(ui))
			else:
				_pass("guide ready notice layer returns to 90")
	OS.remove_logger(spy_g)
	_set_guide_card_visible(false)
	await _assert_live_attack_row(mm, tm, "GER", "POL")
	_war().call("reset_for_test")
	chrome.call("reset_ready_notices_for_test")
	await _assert_live_attack_row(mm, tm, "JAP", "CHI")
	_war().call("clear_rule_overrides")
	_war().call("reset_for_test")
	chrome.call("reset_ready_notices_for_test")
	_set_guide_card_visible(false)
	OS.set_environment("EOA_TUTORIAL", "")
	if "force_toast_ui" in ui:
		ui.set("force_toast_ui", false)
	var guide := get_root().get_node_or_null("FirstSessionGuide")
	if guide != null:
		guide.set_process(true)


func _assert_live_attack_row(mm: Node, tm: Node, player: String, defender: String) -> void:
	_set_player(player)
	_war().call("reset_for_test")
	_war().call("clear_rule_overrides")
	_war().call("set_rule_overrides", {"player_justify_days": 1})
	var pid := _border_to(mm, player, defender)
	if pid <= 0:
		_fail("%s no border with %s" % [player, defender])
		return
	var started: Dictionary = _war().call("begin_player_justify_from_province", pid)
	if not bool(started.get("ok", false)):
		_fail("%s justify %s failed %s" % [player, defender, str(started)])
		return
	tm.call("set_paused", false)
	tm.call("advance_days", 1)
	await process_frame
	var prov: Object = mm.call("get_province", pid)
	var scr: Script = load("res://scripts/map/MapRenderer.gd") as Script
	var mr: Node = scr.new() as Node
	var panel := Panel.new()
	panel.name = "Dr4LiveInspector"
	panel.visible = true
	panel.size = Vector2(560, 220)
	mr.set("info_panel", panel)
	mr.set("selected_province_id", pid)
	root.add_child(mr)
	root.add_child(panel)
	await process_frame
	mr.call("_update_attack_button", prov)
	var chrome := _script("res://scripts/ui/CampaignWarChrome.gd")
	chrome.call("mount", panel, prov)
	var attack := panel.find_child("BtnAttackProvince", true, false) as Button
	if attack == null or mr.get("_btn_attack") != attack:
		_fail("%s Attack button is not the renderer button" % player)
		mr.queue_free()
		panel.queue_free()
		return
	var header := VBoxContainer.new()
	header.name = "InspectorHeader"
	panel.add_child(header)
	var flow := HFlowContainer.new()
	flow.name = "InspectorActions"
	header.add_child(flow)
	var attack_parent: Node = attack.get_parent()
	if attack_parent != null:
		attack_parent.remove_child(attack)
	flow.add_child(attack)
	if panel.get_node_or_null("BtnAttackProvince") != null:
		_fail("%s Attack button stayed a direct child of the panel" % player)
		mr.queue_free()
		panel.queue_free()
		return
	var before := attack.text.strip_edges()
	print("DR4_FIX3 %s attack before vis=%s text=%s" % [player, str(attack.visible), before])
	if before.find("justify") < 0:
		_fail("%s pre-declare Attack want justify first got %s" % [player, before])
	var declare := panel.get_node_or_null("BtnDeclareWar") as Button
	if declare == null:
		_fail("%s declare button missing on the open inspector" % player)
		mr.queue_free()
		panel.queue_free()
		return
	declare.pressed.emit()
	await process_frame
	var immediate := attack.text.strip_edges()
	print("DR4_FIX3 %s attack immediate vis=%s text=%s" % [player, str(attack.visible), immediate])
	if not _attack_row_ok(attack):
		_fail("%s right after declare want Attack / Attack from <hex>, got visible=%s text=%s" % [player, str(attack.visible), immediate])
	else:
		_pass("%s Attack row right after declare is '%s'" % [player, immediate])
	var day0 := int(tm.get("total_days_elapsed"))
	tm.call("set_paused", false)
	tm.call("advance_days", 2)
	await process_frame
	var day1 := int(tm.get("total_days_elapsed"))
	var later := attack.text.strip_edges()
	print("DR4_FIX3 %s attack +2d vis=%s text=%s days=%d->%d" % [player, str(attack.visible), later, day0, day1])
	if day1 < day0 + 2:
		_fail("%s clock did not advance 2 days (%d -> %d)" % [player, day0, day1])
	elif not _attack_row_ok(attack):
		_fail("%s Attack row 2 days later want Attack / Attack from <hex>, got visible=%s text=%s" % [player, str(attack.visible), later])
	else:
		_pass("%s Attack row 2 days later is still '%s'" % [player, later])
	mr.queue_free()
	panel.queue_free()
	await process_frame


func _attack_row_ok(btn: Button) -> bool:
	if btn == null or not is_instance_valid(btn) or not btn.visible:
		return false
	var text := btn.text.strip_edges()
	if text.is_empty() or text.to_lower().find("justify") >= 0:
		return false
	if text == "Attack":
		return true
	return text.begins_with("Attack from ") and text.length() > "Attack from ".length()


func _ready_line_once(spy: _ReadyNoticeLog, want: String) -> bool:
	var n := 0
	for line_v in spy.lines:
		var line := str(line_v).strip_edges()
		if line == want or line.begins_with(want):
			n += 1
	return n == 1 and spy.lines.size() == 1


func _dismiss_ready_toasts(ui: Node) -> void:
	if ui == null:
		return
	var box: Variant = ui.get("_toast_container")
	if not (box is Node):
		return
	var kids: Array = (box as Node).get_children()
	for c_v in kids:
		var c: Node = c_v as Node
		if c != null and c.has_meta("eoa_justify_ready_toast") and bool(c.get_meta("eoa_justify_ready_toast")):
			ui.call("_dismiss_toast", c)


func _set_guide_card_visible(show_card: bool) -> void:
	var guide := get_root().get_node_or_null("FirstSessionGuide")
	if guide == null:
		return
	guide.set_process(false)
	if not show_card:
		if guide.has_method("_hide_card"):
			guide.call("_hide_card")
		OS.set_environment("EOA_TUTORIAL", "")
		return
	OS.set_environment("EOA_TUTORIAL", "1")
	var card_v: Variant = guide.get("_card")
	if card_v is CanvasItem:
		(card_v as CanvasItem).visible = true
	if guide.has_method("_present_card"):
		var domain := _script("res://scripts/core/TutorialGuideDomain.gd")
		var prog: Dictionary = domain.call("empty_progress")
		prog["enabled"] = true
		prog["answered"] = true
		prog["reshow_welcome"] = false
		prog["done_steps"] = ["welcome", "time", "map_modes", "inspector", "units", "justify", "justify_wait"]
		var row: Dictionary = domain.call("evaluate", _guide_snap({"player_justify_ready": true, "justify_tag": "POL"}), prog)
		row["visible"] = true
		guide.call("_present_card", row)


func _make_goal_chip(tag: String, display: String, start_text: String) -> Button:
	var chip := Button.new()
	chip.name = "PlayNextHookChip"
	chip.set_meta("play_next_rec", {
		"source": "war_goal",
		"target_tag": tag,
		"goal_name": display,
	})
	var why := Label.new()
	why.name = "GoalWhy"
	why.text = start_text
	why.visible = true
	chip.add_child(why)
	root.add_child(chip)
	return chip


func _toast_count(ui: Node) -> int:
	if ui == null:
		return 0
	var box: Variant = ui.get("_toast_container")
	if box == null or not (box is Node):
		return 0
	return (box as Node).get_child_count()


func _toast_has_text(ui: Node, needle: String) -> bool:
	if ui == null or needle.is_empty():
		return false
	var box: Variant = ui.get("_toast_container")
	if box == null or not (box is Node):
		return false
	return _node_blob(box as Node).find(needle) >= 0


func _node_blob(n: Node) -> String:
	var bits := ""
	if n is Label:
		bits += (n as Label).text + "\n"
	for c in n.get_children():
		if c is Node:
			bits += _node_blob(c)
	return bits


func _restore_toast_hooks(ui: Node) -> void:
	if ui != null and "force_live_f5_toast_path" in ui:
		ui.set("force_live_f5_toast_path", false)
	var tm := get_root().get_node_or_null("TimeManager")
	if tm != null and "_live_f5_equiv_clock" in tm:
		tm.set("_live_f5_equiv_clock", false)
	if ui != null and "force_toast_ui" in ui:
		ui.set("force_toast_ui", false)
	if ui != null and ui.has_method("clear_session_notices"):
		ui.call("clear_session_notices")


func _row_is_ready_notice(row: Dictionary) -> bool:
	var title := str(row.get("title", "")).strip_edges()
	var body := str(row.get("body", ""))
	var blob := title + "\n" + body
	if blob.find(READY_PREFIX) >= 0:
		return true
	return title == "Justification ready" and body.find("declare war on") >= 0


func _split_ready_matches(row: Dictionary, line: String) -> bool:
	if not line.begins_with(READY_PREFIX):
		return false
	if str(row.get("title", "")).strip_edges() != "Justification ready":
		return false
	var rest := line.substr(READY_PREFIX.length())
	return str(row.get("body", "")) == "You can declare war on %s" % rest


func _ready_news_count() -> int:
	var n := 0
	var ui := get_root().get_node_or_null("LeaderEventUI")
	if ui == null or not ("news_history" in ui):
		return 0
	var hist: Array = ui.news_history
	for row_v in hist:
		if not (row_v is Dictionary):
			continue
		if _row_is_ready_notice(row_v as Dictionary):
			n += 1
	return n


func _news_has_exact(line: String) -> bool:
	var ui := get_root().get_node_or_null("LeaderEventUI")
	if ui == null or not ("news_history" in ui):
		return false
	var hist: Array = ui.news_history
	for row_v in hist:
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v
		if str(row.get("title", "")) == line or str(row.get("body", "")) == line:
			return true
		if _split_ready_matches(row, line):
			return true
	return false


func _news_mentions_defender(name: String) -> bool:
	var ui := get_root().get_node_or_null("LeaderEventUI")
	if ui == null or not ("news_history" in ui):
		return false
	var hist: Array = ui.news_history
	for row_v in hist:
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v
		if not _row_is_ready_notice(row):
			continue
		var blob := str(row.get("title", "")) + " " + str(row.get("body", ""))
		if blob.find(name) >= 0:
			return true
	return false


func _latest_ready_notice() -> Dictionary:
	var ui := get_root().get_node_or_null("LeaderEventUI")
	if ui == null or not ("news_history" in ui):
		return {}
	var hist: Array = ui.news_history
	var i := hist.size() - 1
	while i >= 0:
		var row_v: Variant = hist[i]
		if row_v is Dictionary and _row_is_ready_notice(row_v as Dictionary):
			return row_v as Dictionary
		i -= 1
	return {}


func _toast_layer_number(ui: Node) -> int:
	if ui == null:
		return -1
	var layer_v: Variant = ui.get("_toast_layer")
	if layer_v is CanvasLayer:
		return (layer_v as CanvasLayer).layer
	return -1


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
