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
	await _test_title()
	if not _boot_world():
		return
	await _test_diplomacy_defaults()
	await _test_justify_ready_declare()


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
	else:
		_pass("inspector starts at %s" % btn.text)
	var hook := _script("res://scripts/ui/PlayNextHook.gd")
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
	print("DR4_WHY ready=%s" % why_ready)
	if why_ready != "Ready: declare war on Poland":
		_fail("ready chip want 'Ready: declare war on Poland' got %s" % why_ready)
	else:
		_pass("chip says the claim is ready")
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
	print("DR4_WHY war=%s" % why_war)
	if why_war != "At war with Poland":
		_fail("at-war chip want 'At war with Poland' got %s" % why_war)
	else:
		_pass("chip says at war")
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
	host.queue_free()


func _ready_news_count() -> int:
	var n := 0
	var ui := get_root().get_node_or_null("LeaderEventUI")
	if ui == null or not ("news_history" in ui):
		return 0
	var hist: Array = ui.news_history
	for row_v in hist:
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v
		var blob := str(row.get("title", "")) + "\n" + str(row.get("body", ""))
		if blob.find(READY_PREFIX) >= 0:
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
		var blob := str(row.get("title", "")) + " " + str(row.get("body", ""))
		if blob.find(READY_PREFIX) >= 0 and blob.find(name) >= 0:
			return true
	return false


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
