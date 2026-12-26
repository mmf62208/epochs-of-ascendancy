extends SceneTree

## Research completion UX: 30-day banked RP, persistent zero-auto-expire chips,
## Auto-pause on Research Complete, alert chip auto-size, Technology Done: N,
## and the High Command Tech Advisor hook.
##
## Does not load WorldMap / 3520 polygons.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessResearchCompletionUxTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 6
const TAG := "ITA"
const TITLE_RADAR := "Completed Research: Early Radar"
const TITLE_SHIP := "Ship Complete: nav_destroyer_1"

var _failures: int = 0
var _tech_screen: Control = null


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessResearchCompletionUxTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessResearchCompletionUxTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessResearchCompletionUxTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessResearchCompletionUxTest: ", msg)


func _n(name: String) -> Variant:
	return root.get_node_or_null(name)


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	NotificationPreferences.reset_for_test()
	_set_player(TAG)
	_clear_active_research(TAG)
	_test_banked_rp()
	_test_auto_pause_and_persistent_chip()
	await _test_alert_chip_sizing()
	await _test_done_header()
	await _test_tech_advisor()
	_cleanup()


func _set_player(tag: String) -> void:
	var lm: Variant = _n("LeaderManager")
	if lm != null:
		if "player_country_tag" in lm:
			lm.player_country_tag = tag
		elif lm.has_method("set_player_country_tag"):
			lm.call("set_player_country_tag", tag)


func _tm() -> Node:
	return _n("TechnologyManager") as Node


func _leui() -> Node:
	return _n("LeaderEventUI") as Node


func _clear_active_research(tag: String) -> void:
	var tm := _tm()
	if tm == null or not tm.has_method("get_country_state"):
		return
	var state: Dictionary = tm.call("get_country_state", tag)
	var active: Array = state.get("active", []) as Array
	for raw in active:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var tid := str((raw as Dictionary).get("tech_id", ""))
		if not tid.is_empty() and tm.has_method("cancel_research"):
			tm.call("cancel_research", tag, tid)


func _available_tech_ids(tag: String, limit: int = 8) -> Array[String]:
	var out: Array[String] = []
	var tm := _tm()
	if tm == null or not tm.has_method("get_technology_screen_data"):
		return out
	var data: Variant = tm.call("get_technology_screen_data", tag, "all", "", "all", false)
	if data == null or not ("research_entries" in data):
		return out
	for entry in data.research_entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = entry as Dictionary
		if str(row.get("status", "")) != "available":
			continue
		out.append(str(row.get("tech_id", "")))
		if out.size() >= limit:
			break
	return out


func _test_banked_rp() -> void:
	var tm := _tm()
	if tm == null:
		_fail("TechnologyManager missing")
		return
	_set_player(TAG)
	_clear_active_research(TAG)
	if not bool(tm.call("has_idle_research_slot", TAG)):
		_fail("ITA has no idle research slot to bank RP")
		return
	var daily := float(tm.call("get_daily_rp", TAG))
	if daily <= 0.01:
		_fail("get_daily_rp is %.3f" % daily)
		return
	var cap := float(tm.call("get_banked_rp_cap", TAG))
	var expect_cap := 30.0 * daily
	if absf(cap - expect_cap) > 0.05:
		_fail("banked RP cap %.3f want %.3f" % [cap, expect_cap])
		return
	tm.call("advance_research", 15.0)
	var banked := float(tm.call("get_banked_rp", TAG))
	var expect_15 := 15.0 * daily
	if absf(banked - expect_15) > 0.08:
		_fail("15-day banked RP %.3f want %.3f" % [banked, expect_15])
		return
	_pass("idle slot banks 15 days of RP (%.1f)" % banked)
	tm.call("advance_research", 20.0)
	banked = float(tm.call("get_banked_rp", TAG))
	if absf(banked - cap) > 0.08:
		_fail("30-day cap failed: banked %.3f cap %.3f" % [banked, cap])
		return
	_pass("banked RP caps at 30 days (%.1f / %.1f)" % [banked, cap])
	var label := str(tm.call("format_banked_rp_label", TAG))
	if "Banked RP:" not in label or "/30 days" not in label.replace(" ", ""):
		if "Banked RP:" not in label or "30 days" not in label:
			_fail("banked RP label missing grace copy: %s" % label)
			return
	_pass("banked RP label is visible: %s" % label)
	var ids := _available_tech_ids(TAG, 4)
	if ids.is_empty():
		_fail("no available ITA tech to pour banked RP into")
		return
	var pick := ids[0]
	var data_before: Variant = tm.call("get_tech_inspector", TAG, pick)
	var total_before := 90.0
	if data_before is Dictionary:
		total_before = float((data_before as Dictionary).get("total_days", 90.0))
	if not bool(tm.call("start_research", TAG, pick)):
		_fail("start_research(%s) failed" % pick)
		return
	var after := float(tm.call("get_banked_rp", TAG))
	var status := str(tm.call("get_node_status", TAG, pick))
	if status == "completed":
		if after > banked + 0.01:
			_fail("completed pour increased bank")
			return
		_pass("banked RP poured and completed %s (bank %.1f → %.1f)" % [pick, banked, after])
	elif status == "in_progress":
		if after > 0.08 and after >= banked - 0.05:
			_fail("banked RP was not deducted on start (%.3f still %.3f)" % [after, banked])
			return
		var insp: Dictionary = tm.call("get_tech_inspector", TAG, pick)
		var remaining := float(insp.get("days_remaining", total_before))
		if remaining + 0.05 >= total_before and banked > 0.5:
			_fail("pour did not reduce remaining (%.1f of %.1f)" % [remaining, total_before])
			return
		_pass("banked RP poured into %s remaining %.1f (bank %.1f → %.1f)" % [pick, remaining, banked, after])
	else:
		_fail("after pour status is %s" % status)
	_clear_active_research(TAG)


func _test_auto_pause_and_persistent_chip() -> void:
	var leui := _leui()
	var tm := _tm()
	var clock: Variant = _n("TimeManager")
	if leui == null or tm == null:
		_fail("LeaderEventUI / TechnologyManager missing")
		return
	NotificationPreferences.reset_for_test()
	if NotificationPreferences.auto_pause_on_research_complete():
		_fail("Auto-pause on Research Complete default is not false")
		return
	_pass("Auto-pause on Research Complete defaults false")
	NotificationPreferences.set_auto_pause_on_research_complete(true)
	NotificationPreferences.reload_from_disk()
	if not NotificationPreferences.auto_pause_on_research_complete():
		_fail("Auto-pause setting did not persist round-trip")
		return
	_pass("Auto-pause on Research Complete persists round-trip")
	NotificationPreferences.set_auto_pause_on_research_complete(false)
	leui.call("clear_persistent_alerts")
	leui.call("dismiss_tech_advisor")
	_set_player(TAG)
	if clock != null and clock.has_method("set_paused"):
		clock.call("set_paused", false)
	var ids := _available_tech_ids(TAG, 6)
	if ids.size() < 2:
		_fail("need 2 available techs for pause/chip tests")
		return
	var tech_a := ids[0]
	tm.call("edit_tech_progress", TAG, tech_a, 0.0, true)
	if clock != null and clock.has_method("is_paused") and bool(clock.call("is_paused")):
		_fail("research complete paused the clock while Auto-pause is off")
		return
	_pass("research complete does not pause when Auto-pause is off")
	var row: Dictionary = leui.call("find_persistent_alert", "research_complete", tech_a)
	if row.is_empty():
		row = leui.call("find_persistent_alert", "research_complete")
	if row.is_empty():
		_fail("research complete did not post a persistent alert chip")
		return
	var aid := str(row.get("id", ""))
	var i := 0
	while i < 8:
		leui.call("tick_persistent_alerts_for_test")
		i += 1
	var still: Dictionary = leui.call("find_persistent_alert", "research_complete", tech_a)
	if still.is_empty():
		still = leui.call("find_persistent_alert", "research_complete")
	if still.is_empty():
		_fail("research complete chip auto-expired after day ticks")
		return
	_pass("research complete chip is zero-auto-expire (survives ticks)")
	if not bool(leui.call("dismiss_persistent_alert", aid)):
		_fail("explicit dismiss of research chip failed")
	elif not (leui.call("find_persistent_alert", "research_complete", tech_a) as Dictionary).is_empty():
		_fail("dismissed research chip still findable")
	else:
		_pass("research complete chip dismisses on ×")
	NotificationPreferences.set_auto_pause_on_research_complete(true)
	if clock != null and clock.has_method("set_paused"):
		clock.call("set_paused", false)
	leui.call("dismiss_tech_advisor")
	var tech_b := ids[1]
	tm.call("edit_tech_progress", TAG, tech_b, 0.0, true)
	if clock == null or not clock.has_method("is_paused"):
		_fail("TimeManager.is_paused missing")
	elif not bool(clock.call("is_paused")):
		_fail("research complete did not pause when Auto-pause is on")
	else:
		_pass("research complete pauses game speed when Auto-pause is on")
	NotificationPreferences.set_auto_pause_on_research_complete(false)
	if clock != null and clock.has_method("set_paused"):
		clock.call("set_paused", false)
	leui.call("clear_persistent_alerts")
	leui.call("dismiss_tech_advisor")


func _test_alert_chip_sizing() -> void:
	var leui := _leui()
	if leui == null:
		_fail("LeaderEventUI missing for chip sizing")
		return
	leui.set("force_toast_ui", true)
	leui.call("clear_persistent_alerts")
	var radar_id := str(leui.call(
		"post_persistent_alert",
		"research_complete",
		TITLE_RADAR,
		"New production and capabilities are now available.",
		"research",
		{"tag": TAG, "tech_id": "early_radar"},
	))
	var ship_id := str(leui.call(
		"post_persistent_alert",
		"construction_complete",
		TITLE_SHIP,
		"A capital hull left the yards.",
		"production",
		{"tag": TAG, "design_id": "nav_destroyer_1"},
	))
	await _flush()
	_assert_chip_fits(leui, radar_id, TITLE_RADAR)
	_assert_chip_fits(leui, ship_id, TITLE_SHIP)
	leui.call("clear_persistent_alerts")
	leui.set("force_toast_ui", false)


func _assert_chip_fits(leui: Node, alert_id: String, title: String) -> void:
	var btn: Button = leui.call("find_alert_open_button", alert_id)
	if btn == null:
		_fail("alert chip button missing for '%s'" % title)
		return
	var text_w := float(leui.call("measure_alert_title_width", title))
	var chip_w := maxf(btn.size.x, btn.custom_minimum_size.x)
	if btn.clip_text:
		_fail("alert chip still clip_text for '%s'" % title)
		return
	if chip_w + 0.5 < text_w:
		_fail("alert chip width %.1f < text width %.1f for '%s'" % [chip_w, text_w, title])
		return
	if title.substr(0, mini(title.length(), 12)) not in btn.text:
		_fail("alert chip text truncated: '%s'" % btn.text)
		return
	if btn.text != title:
		_fail("alert chip text is '%s' want '%s'" % [btn.text, title])
		return
	_pass("alert chip fits '%s' (chip %.0f >= text %.0f, clip_text off)" % [title, chip_w, text_w])


func _test_done_header() -> void:
	var tm := _tm()
	if tm == null:
		_fail("TechnologyManager missing for Done header")
		return
	_set_player(TAG)
	var packed: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene
	if packed == null:
		_fail("TechnologyScreen.tscn missing")
		return
	var inst: Node = packed.instantiate()
	_tech_screen = inst as Control
	_tech_screen.name = "TechnologyScreen"
	_tech_screen.set("country_tag", TAG)
	root.add_child(_tech_screen)
	await _flush()
	await _flush()
	var baseline := _read_done(_tech_screen)
	if baseline < 0:
		_fail("Technology Done label missing")
		_free_tech_screen()
		return
	var ids := _available_tech_ids(TAG, 8)
	# Completing a tech that is already Done-counted is skipped; pick unused ids.
	var picked: Array[String] = []
	for tid in ids:
		if bool(tm.call("is_tech_completed", TAG, tid)):
			continue
		picked.append(tid)
		if picked.size() >= 2:
			break
	if picked.size() < 2:
		_fail("need 2 uncompleted available techs for Done: N")
		_free_tech_screen()
		return
	tm.call("edit_tech_progress", TAG, picked[0], 0.0, true)
	await _flush()
	var after1 := _read_done(_tech_screen)
	if after1 != baseline + 1:
		_fail("Done: %d after 1 complete, want %d" % [after1, baseline + 1])
	else:
		_pass("Done: %d after 1 technology complete" % after1)
	tm.call("edit_tech_progress", TAG, picked[1], 0.0, true)
	await _flush()
	var after2 := _read_done(_tech_screen)
	if after2 != baseline + 2:
		_fail("Done: %d after 2 complete, want %d" % [after2, baseline + 2])
	else:
		_pass("Done: %d after 2 technologies complete" % after2)
	_free_tech_screen()
	var leui := _leui()
	if leui != null:
		leui.call("clear_persistent_alerts")
		leui.call("dismiss_tech_advisor")


func _read_done(screen: Control) -> int:
	if screen == null:
		return -1
	var lab := screen.find_child("CompletedLabel", true, false) as Label
	if lab == null:
		return -1
	var text := lab.text.strip_edges()
	if not text.begins_with("Done:"):
		return -1
	return int(text.replace("Done:", "").strip_edges())


func _free_tech_screen() -> void:
	if _tech_screen != null and is_instance_valid(_tech_screen):
		_tech_screen.queue_free()
	_tech_screen = null


func _test_tech_advisor() -> void:
	var tm := _tm()
	var leui := _leui()
	if tm == null or leui == null:
		_fail("advisor hook missing autoloads")
		return
	_set_player(TAG)
	_clear_active_research(TAG)
	leui.set("force_toast_ui", true)
	leui.call("clear_persistent_alerts")
	leui.call("dismiss_tech_advisor")
	var ids := _available_tech_ids(TAG, 8)
	if ids.is_empty():
		_fail("no available tech to complete for advisor")
		return
	var completed_id := ids[0]
	tm.call("edit_tech_progress", TAG, completed_id, 0.0, true)
	await _flush()
	var pending: Dictionary = leui.call("get_pending_tech_advisor")
	if pending.is_empty():
		_fail("research complete did not surface a Tech Advisor payload")
		return
	if not bool(pending.get("has_recommendation", false)):
		_fail("Tech Advisor has no recommended next tech")
		return
	var rec_id := str(pending.get("recommended_tech_id", ""))
	if rec_id.is_empty() or bool(tm.call("is_tech_completed", TAG, rec_id)):
		_fail("recommended tech is empty or already done: %s" % rec_id)
		return
	_pass("Tech Advisor recommends %s after %s" % [rec_id, completed_id])
	var card: Node = leui.find_child("TechAdvisorHost", true, false)
	if card == null and root != null:
		card = root.find_child("TechAdvisorHost", true, false)
	if card == null:
		_fail("Tech Advisor card not mounted")
		return
	if not bool(leui.call("is_tech_advisor_open")):
		_fail("Tech Advisor card is not open")
		return
	var rec_btn := card.find_child("BtnResearchRecommended", true, false) as Button
	if rec_btn == null:
		_fail("Research Recommended button missing")
		return
	_pass("Tech Advisor card is open with Research Recommended")
	if not bool(leui.call("accept_tech_advisor_recommendation")):
		_fail("Research Recommended did not start the recommended tech")
		return
	var rec_status := str(tm.call("get_node_status", TAG, rec_id))
	if rec_status not in ["in_progress", "completed"]:
		_fail("recommended tech status is %s after Research Recommended" % rec_status)
		return
	if bool(leui.call("is_tech_advisor_open")):
		_fail("Tech Advisor card stayed open after Research Recommended")
		return
	_pass("Research Recommended starts %s (%s) and closes the card" % [rec_id, rec_status])
	_clear_active_research(TAG)
	var ids2 := _available_tech_ids(TAG, 8)
	if ids2.is_empty():
		_fail("no available tech for Choose Other Tech")
		return
	var completed_b := ids2[0]
	leui.call("dismiss_tech_advisor")
	tm.call("edit_tech_progress", TAG, completed_b, 0.0, true)
	await _flush()
	if not bool(leui.call("is_tech_advisor_open")) and (leui.call("get_pending_tech_advisor") as Dictionary).is_empty():
		_fail("second completion did not reopen Tech Advisor")
		return
	if not bool(leui.call("choose_other_tech_from_advisor")):
		_fail("Choose Other Tech failed")
		return
	await _flush()
	if bool(leui.call("is_tech_advisor_open")):
		_fail("Tech Advisor card stayed open after Choose Other Tech")
		return
	var screen := root.find_child("TechnologyScreen", true, false) as Control
	if screen == null:
		_fail("Choose Other Tech did not open the Technology screen")
		return
	if not screen.visible:
		_fail("Technology screen opened but is hidden")
		return
	_pass("Choose Other Tech closes the card and opens Technology")
	screen.queue_free()
	leui.call("clear_persistent_alerts")
	leui.call("dismiss_tech_advisor")
	leui.set("force_toast_ui", false)


func _cleanup() -> void:
	_free_tech_screen()
	var leui := _leui()
	if leui != null:
		leui.call("clear_persistent_alerts")
		leui.call("dismiss_tech_advisor")
		leui.set("force_toast_ui", false)
	NotificationPreferences.reset_for_test()
	var clock: Variant = _n("TimeManager")
	if clock != null and clock.has_method("set_paused"):
		clock.call("set_paused", false)
