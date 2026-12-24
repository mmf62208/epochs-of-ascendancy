extends SceneTree

## Track 4C. Compact 4-core first-session walkthrough + loading-screen guard.
## Does not edit data/tutorial/first_session_1936.json (md5 pinned).
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "${HOME}/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessFirstSessionWalkthrough4cTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const SRC_DOMAIN := "res://scripts/core/FirstSessionWalkthroughDomain.gd"
const SRC_GUIDE := "res://scripts/ui/tutorial/FirstSessionGuide.gd"
const SRC_JSON := "res://data/tutorial/first_session_walkthrough_4core.json"
const GER_JSON := "res://data/tutorial/first_session_1936.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const OFF_SEED := "20fe9063de285f19d4f9b8a105abfd31"
const STEP_IDS: PackedStringArray = [
	"unit_order",
	"factory_production",
	"first_tech",
	"assign_agent",
	"unpause_save",
]
const FENCED: PackedStringArray = [
	"res://scripts/map/MapRenderer.gd",
	"res://scripts/ui/TopInfoBar.gd",
	"res://scripts/ui/LeaderEventUI.gd",
	"res://data/tutorial/first_session_1936.json",
	"res://data/briefing/1936_ITA.json",
]

var _failures: int = 0


func _init() -> void:
	OS.set_environment("EOA_TUTORIAL", "")
	OS.set_environment("EOA_WALKTHROUGH_4CORE", "")
	OS.set_environment("EOA_BRIEFING", "0")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessFirstSessionWalkthrough4cTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessFirstSessionWalkthrough4cTest: ", msg)


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	_test_files_and_ger_md5()
	_test_domain_spec()
	_test_domain_progression()
	_test_skip_and_dismiss_domain()
	_test_suppressed_in_headless()
	_test_source_needles()
	_test_fence_and_seed_needles()
	_test_evaluate_ita_never_uses_ger_spec()
	await _test_ui_actions_and_layout()
	await _test_ui_skip_dismiss()
	await _test_dismiss_does_not_open_12_step()
	await _test_ita_1936_dad_handoff_uses_italy_9_step()
	await _test_loading_visibility_guard()
	_test_sim_state_untouched()
	_finish()


func _finish() -> void:
	OS.set_environment("EOA_WALKTHROUGH_4CORE", "")
	OS.set_environment("EOA_TUTORIAL", "")
	var ok := _failures == 0
	print("HeadlessFirstSessionWalkthrough4cTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessFirstSessionWalkthrough4cTest: RESULT=", "PASS" if ok else "FAIL")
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


func _test_files_and_ger_md5() -> void:
	for p in [SRC_DOMAIN, SRC_GUIDE, SRC_JSON, GER_JSON]:
		if not FileAccess.file_exists(p):
			_fail("missing %s" % p)
			return
	var got := _md5_path(GER_JSON)
	if got != GER_MD5:
		_fail("Germany guide md5 %s want %s" % [got, GER_MD5])
		return
	if not FirstSessionWalkthroughDomain.germany_guide_md5_ok():
		_fail("FirstSessionWalkthroughDomain.germany_guide_md5_ok is false")
		return
	_pass("files present; first_session_1936.json md5 %s" % GER_MD5)


func _test_domain_spec() -> void:
	FirstSessionWalkthroughDomain.reset_for_test()
	var rows: Array = FirstSessionWalkthroughDomain.steps()
	if rows.size() != STEP_IDS.size():
		_fail("walkthrough steps=%d want %d" % [rows.size(), STEP_IDS.size()])
		return
	for i in STEP_IDS.size():
		var row_v: Variant = rows[i]
		if not (row_v is Dictionary):
			_fail("step %d is not a dict" % i)
			return
		var sid := str((row_v as Dictionary).get("id", ""))
		if sid != STEP_IDS[i]:
			_fail("step %d id=%s want %s" % [i, sid, STEP_IDS[i]])
			return
	_pass("4-core spec ids unit_order → factory → tech → agent → unpause_save")


func _base_snap(extra: Dictionary = {}) -> Dictionary:
	var snap := {
		"title_closed": true,
		"title_open": false,
		"world_map_present": true,
		"loaded_save": false,
		"campaign_end_open": false,
		"loading_overlay": false,
		"walkthrough_active": true,
		"headless": false,
		"qa_run": false,
	}
	for k in extra.keys():
		snap[k] = extra[k]
	return snap


func _test_domain_progression() -> void:
	FirstSessionWalkthroughDomain.reset_for_test()
	var progress: Dictionary = FirstSessionWalkthroughDomain.mark_enabled(
		FirstSessionWalkthroughDomain.empty_progress()
	)
	var snap := _base_snap()
	var r: Dictionary = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("step_id", "")) != "unit_order" or str(r.get("state", "")) != "active":
		_fail("start step=%s state=%s" % [str(r.get("step_id", "")), str(r.get("state", ""))])
		return
	snap["unit_ordered"] = true
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("step_id", "")) != "unit_order" or str(r.get("state", "")) != "done":
		_fail("unit_order did not complete")
		return
	progress = FirstSessionWalkthroughDomain.mark_step_done(progress, "unit_order", false)
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("step_id", "")) != "factory_production":
		_fail("after unit_order next=%s" % str(r.get("step_id", "")))
		return
	snap["factory_assigned"] = true
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("state", "")) != "done":
		_fail("factory_production did not complete")
		return
	progress = FirstSessionWalkthroughDomain.mark_step_done(progress, "factory_production", false)
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("step_id", "")) != "first_tech":
		_fail("after factory next=%s" % str(r.get("step_id", "")))
		return
	snap["research_started"] = true
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("step_id", "")) != "first_tech" or str(r.get("state", "")) != "done":
		_fail("first_tech did not complete")
		return
	progress = FirstSessionWalkthroughDomain.mark_step_done(progress, "first_tech", false)
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("step_id", "")) != "assign_agent":
		_fail("after tech next=%s" % str(r.get("step_id", "")))
		return
	snap["agent_assigned"] = true
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("state", "")) != "done":
		_fail("assign_agent did not complete")
		return
	progress = FirstSessionWalkthroughDomain.mark_step_done(progress, "assign_agent", false)
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("step_id", "")) != "unpause_save":
		_fail("after agent next=%s" % str(r.get("step_id", "")))
		return
	snap["clock_unpaused"] = true
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("state", "")) == "done":
		_fail("unpause_save completed without save")
		return
	snap["cue_save_ok"] = true
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if str(r.get("state", "")) != "done":
		_fail("unpause_save did not complete after unpause+save")
		return
	progress = FirstSessionWalkthroughDomain.mark_step_done(progress, "unpause_save", false)
	if not bool(progress.get("completed", false)):
		_fail("progress.completed after all five steps")
		return
	r = FirstSessionWalkthroughDomain.evaluate(snap, progress)
	if bool(r.get("visible", false)):
		_fail("card still visible after complete")
		return
	_pass("domain auto-advances unit → factory → tech → agent → unpause+save")


func _test_skip_and_dismiss_domain() -> void:
	var progress: Dictionary = FirstSessionWalkthroughDomain.mark_enabled(
		FirstSessionWalkthroughDomain.empty_progress()
	)
	for sid in STEP_IDS:
		progress = FirstSessionWalkthroughDomain.mark_step_done(progress, sid, true)
	if not bool(progress.get("completed", false)):
		_fail("skip-all did not complete")
		return
	var skipped: Array = progress.get("skipped_steps", [])
	if skipped.size() != STEP_IDS.size():
		_fail("skipped_steps=%d" % skipped.size())
		return
	var dismissed: Dictionary = FirstSessionWalkthroughDomain.mark_dismissed(
		FirstSessionWalkthroughDomain.mark_enabled(FirstSessionWalkthroughDomain.empty_progress())
	)
	var snap := _base_snap()
	var r: Dictionary = FirstSessionWalkthroughDomain.evaluate(snap, dismissed)
	if bool(r.get("visible", false)) or not bool(dismissed.get("completed", false)):
		_fail("dismissed walkthrough still visible")
		return
	_pass("Skip Step and Dismiss Guide never trap the player")


func _test_suppressed_in_headless() -> void:
	OS.set_environment("EOA_WALKTHROUGH_4CORE", "")
	var snap := _base_snap({"headless": true, "qa_run": true})
	var progress: Dictionary = FirstSessionWalkthroughDomain.mark_enabled(
		FirstSessionWalkthroughDomain.empty_progress()
	)
	if not FirstSessionWalkthroughDomain.is_suppressed(snap):
		_fail("headless/QA must suppress auto-start")
		return
	if FirstSessionWalkthroughDomain.should_auto_start(snap, progress):
		_fail("headless auto-start was true")
		return
	OS.set_environment("EOA_WALKTHROUGH_4CORE", "1")
	if FirstSessionWalkthroughDomain.is_suppressed(snap):
		_fail("EOA_WALKTHROUGH_4CORE=1 still suppressed")
		OS.set_environment("EOA_WALKTHROUGH_4CORE", "")
		return
	if not FirstSessionWalkthroughDomain.should_auto_start(snap, progress):
		_fail("EOA_WALKTHROUGH_4CORE=1 should_auto_start false")
		OS.set_environment("EOA_WALKTHROUGH_4CORE", "")
		return
	OS.set_environment("EOA_WALKTHROUGH_4CORE", "0")
	if not FirstSessionWalkthroughDomain.is_suppressed({}) or FirstSessionWalkthroughDomain.should_auto_start(snap, progress):
		_fail("EOA_WALKTHROUGH_4CORE=0 did not suppress")
		OS.set_environment("EOA_WALKTHROUGH_4CORE", "")
		return
	OS.set_environment("EOA_WALKTHROUGH_4CORE", "")
	var loading := _base_snap({"loading_overlay": true, "headless": false})
	var r: Dictionary = FirstSessionWalkthroughDomain.evaluate(loading, progress)
	if bool(r.get("visible", false)):
		_fail("evaluate visible while loading_overlay")
		return
	var ita_walk := _base_snap({
		"headless": false,
		"qa_run": false,
		"player_tag": "ITA",
		"dad_build": true,
	})
	if FirstSessionWalkthroughDomain.should_auto_start(ita_walk, progress):
		_fail("4C should_auto_start must be false for ITA")
		return
	_pass("headless/QA suppress auto-start; loading_overlay hides the card; 4C GER-only")


func _test_source_needles() -> void:
	var guide := FileAccess.get_file_as_string(SRC_GUIDE)
	for needle in [
		"func start_4core_walkthrough",
		"func skip_4core_step",
		"func dismiss_4core_walkthrough",
		"func reset_session_for_new_game",
		"func is_holding_escape",
		"_briefing_is_holding_map()",
		"MOUSE_FILTER_IGNORE",
		"CloseReleaseSwallow",
		"Walkthrough4CoreCard",
		"_apply_loading_visibility_guard",
		"_overlay_blocks_guide",
		"_suppress_legacy_12_step_after_4core",
		"func is_legacy_12_step_visible",
		"_session_player_tag",
		"_is_dad_nation_guide",
		"func current_legacy_guide_model",
	]:
		if guide.find(needle) < 0:
			_fail("FirstSessionGuide missing %s" % needle)
			return
	var host_ok := guide.find("_host.mouse_filter = Control.MOUSE_FILTER_IGNORE") >= 0
	if not host_ok:
		_fail("GuideHost must stay MOUSE_FILTER_IGNORE")
		return
	_pass("PR #258 input-safety needles + 4C APIs present")


func _test_fence_and_seed_needles() -> void:
	for p in FENCED:
		if not FileAccess.file_exists(p):
			_fail("fenced file missing %s" % p)
			return
	var domain := FileAccess.get_file_as_string(SRC_DOMAIN)
	var json := FileAccess.get_file_as_string(SRC_JSON)
	var guide := FileAccess.get_file_as_string(SRC_GUIDE)
	for blob in [domain, json]:
		if blob.find("randf") >= 0 or blob.find("randi") >= 0 or blob.find("randomize") >= 0:
			_fail("walkthrough domain/json uses RNG")
			return
	if guide.find("randf(") >= 0 or guide.find("randi(") >= 0:
		_fail("FirstSessionGuide 4C path uses RNG")
		return
	var vp := FileAccess.get_file_as_string("res://scripts/core/VictoryPathsDomain.gd")
	if vp.find(OFF_SEED) < 0:
		_fail("VictoryPathsDomain seed baseline missing")
		return
	_pass("zero RNG in 4C files; seed baseline %s present" % OFF_SEED)


func _guide() -> Node:
	return root.get_node_or_null("FirstSessionGuide")


func _prep_guide(guide: Node) -> void:
	guide.set("_title_closed", true)
	guide.set("_loaded_save", false)
	guide.set("_boot_closed_pending", false)
	guide.call("dismiss_4core_walkthrough")
	var host: Control = guide.get("_host") as Control
	if host != null:
		host.size = Vector2(PLAY_SIZE)
	guide.call("_apply_guide_layer_visible", true)


func _test_ui_actions_and_layout() -> void:
	var guide := _guide()
	if guide == null:
		_fail("FirstSessionGuide autoload missing")
		return
	_prep_guide(guide)
	guide.call("start_4core_walkthrough")
	await process_frame
	if not bool(guide.call("is_4core_walkthrough_visible")):
		_fail("walkthrough not visible after start")
		return
	if str(guide.call("current_4core_step_id")) != "unit_order":
		_fail("start step=%s" % str(guide.call("current_4core_step_id")))
		return
	var host: Control = guide.get("_host") as Control
	if host == null or host.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		_fail("GuideHost mouse_filter is not IGNORE")
		return
	var card: Control = guide.get("_walk_card") as Control
	if card == null:
		_fail("Walkthrough4CoreCard missing")
		return
	if card.mouse_filter != Control.MOUSE_FILTER_STOP:
		_fail("walk card mouse_filter is not STOP")
		return
	var r := card.get_global_rect()
	var center := Vector2(float(PLAY_SIZE.x) * 0.5, float(PLAY_SIZE.y) * 0.5)
	if r.has_point(center):
		_fail("walk card covers map centre %s at %s" % [str(center), str(r)])
		return
	if r.size.x > 360.0:
		_fail("walk card too wide %s" % str(r.size))
		return
	var actions: Array = [
		["unit_order", "factory_production"],
		["factory_assigned", "first_tech"],
		["research_started", "assign_agent"],
		["agent_assigned", "unpause_save"],
	]
	for pair in actions:
		guide.call("note_core_action", str(pair[0]))
		await process_frame
		if str(guide.call("current_4core_step_id")) != str(pair[1]):
			_fail("after %s step=%s want %s" % [str(pair[0]), str(guide.call("current_4core_step_id")), str(pair[1])])
			return
	guide.call("note_core_action", "unpause")
	await process_frame
	if str(guide.call("current_4core_step_id")) != "unpause_save":
		_fail("unpause alone completed the last step")
		return
	guide.call("note_core_action", "save")
	await process_frame
	if bool(guide.call("is_4core_walkthrough_visible")):
		_fail("walkthrough still visible after unpause+save")
		return
	_pass("UI auto-advances 4 cores + unpause/save; compact non-blocking at 1280x800")


func _test_ui_skip_dismiss() -> void:
	var guide := _guide()
	if guide == null:
		_fail("skip: FirstSessionGuide missing")
		return
	_prep_guide(guide)
	guide.call("start_4core_walkthrough")
	await process_frame
	for i in 4:
		guide.call("skip_4core_step")
		await process_frame
	if str(guide.call("current_4core_step_id")) != "unpause_save":
		_fail("after 4 skips step=%s" % str(guide.call("current_4core_step_id")))
		return
	guide.call("skip_4core_step")
	await process_frame
	if bool(guide.call("is_4core_walkthrough_visible")):
		_fail("skip last step left the card up")
		return
	guide.call("start_4core_walkthrough")
	await process_frame
	guide.call("dismiss_4core_walkthrough")
	await process_frame
	if bool(guide.call("is_4core_walkthrough_visible")):
		_fail("Dismiss Guide left the card up")
		return
	if bool(guide.call("is_legacy_12_step_visible")):
		_fail("Dismiss Guide opened the legacy 12-step card")
		return
	_pass("Skip Step and Dismiss Guide work on the live card")


func _live_like_snap() -> Dictionary:
	# Harness `should_auto_start` is false in headless. Overlay makes `_eval_now`
	# behave like the 1280×800 Germany 1936 live session Play used.
	return {
		"headless": false,
		"qa_run": false,
		"world_map_present": true,
		"title_closed": true,
		"title_open": false,
		"loaded_save": false,
		"campaign_end_open": false,
		"loading_overlay": false,
		"player_tag": "GER",
		"start_year": 1936,
		"dad_build": false,
	}


func _legacy_would_auto_start(guide: Node) -> bool:
	var progress_v: Variant = guide.get("_progress")
	if typeof(progress_v) != TYPE_DICTIONARY:
		return false
	return TutorialGuideDomain.should_auto_start(_live_like_snap(), progress_v as Dictionary)


func _walk_would_auto_start(guide: Node) -> bool:
	var progress_v: Variant = guide.get("_walk_progress")
	if typeof(progress_v) != TYPE_DICTIONARY:
		return false
	return FirstSessionWalkthroughDomain.should_auto_start(_live_like_snap(), progress_v as Dictionary)


func _both_guides_off(guide: Node) -> String:
	if bool(guide.call("is_4core_walkthrough_visible")):
		return "4C walkthrough still visible"
	if bool(guide.call("is_legacy_12_step_visible")):
		return "legacy 12-step card still visible"
	var progress_v: Variant = guide.get("_progress")
	if typeof(progress_v) != TYPE_DICTIONARY:
		return "12-step progress missing"
	var progress: Dictionary = progress_v as Dictionary
	if bool(progress.get("enabled", false)):
		return "12-step enabled leftover after dismiss"
	if not bool(progress.get("answered", false)):
		return "12-step answered not persisted after dismiss"
	if not bool(progress.get("completed", false)):
		return "12-step completed not persisted after dismiss"
	if _legacy_would_auto_start(guide):
		return "12-step should_auto_start still true on live-like snap"
	if _walk_would_auto_start(guide):
		return "4C should_auto_start still true after dismiss"
	var step := str(guide.get("_active_step"))
	if step == "welcome":
		return "12-step active_step is welcome"
	return ""


func _emit_dismiss_guide(guide: Node) -> void:
	var card: Control = guide.get("_walk_card") as Control
	if card != null:
		var btn_n := card.find_child("BtnWalkthroughDismiss", true, false)
		if btn_n is BaseButton:
			(btn_n as BaseButton).emit_signal("pressed")
			return
	guide.call("dismiss_4core_walkthrough")


func _send_esc(guide: Node) -> void:
	var ev := InputEventKey.new()
	ev.pressed = true
	ev.keycode = KEY_ESCAPE
	ev.physical_keycode = KEY_ESCAPE
	ev.key_label = KEY_ESCAPE
	guide.call("_input", ev)


func _test_dismiss_does_not_open_12_step() -> void:
	var guide := _guide()
	if guide == null:
		_fail("dismiss-12: FirstSessionGuide missing")
		return
	_prep_guide(guide)
	guide.call("set_test_snapshot_overlay", _live_like_snap())
	guide.call("start_4core_walkthrough")
	await process_frame
	# Play leftover: Show basics used mark_answered(..., true), so enabled=true
	# while 4C is up. Dismiss must clear that, not fall through to STEP 1/12.
	var leftover: Dictionary = TutorialGuideDomain.mark_answered(
		TutorialGuideDomain.empty_progress(), true
	)
	leftover["completed"] = false
	leftover["reshow_welcome"] = false
	guide.set("_progress", leftover)
	TutorialGuideDomain.save_cfg(leftover)
	if not bool(guide.call("is_4core_walkthrough_visible")):
		_fail("dismiss-12: 4C card not up before Dismiss Guide")
		guide.call("clear_test_snapshot_overlay")
		return
	_emit_dismiss_guide(guide)
	await process_frame
	guide.call("_eval_now")
	await process_frame
	var err := _both_guides_off(guide)
	if not err.is_empty():
		_fail("after Dismiss Guide + _eval_now: %s" % err)
		guide.call("clear_test_snapshot_overlay")
		return
	await process_frame
	await process_frame
	await process_frame
	await process_frame
	err = _both_guides_off(guide)
	if not err.is_empty():
		_fail("after idle frames: %s" % err)
		guide.call("clear_test_snapshot_overlay")
		return
	_send_esc(guide)
	await process_frame
	guide.call("_eval_now")
	await process_frame
	err = _both_guides_off(guide)
	if not err.is_empty():
		_fail("after Esc: %s" % err)
		guide.call("clear_test_snapshot_overlay")
		return
	guide.call("reset_session_for_new_game")
	await process_frame
	guide.call("set_test_snapshot_overlay", _live_like_snap())
	guide.set("_title_closed", true)
	guide.call("_apply_guide_layer_visible", true)
	guide.call("_on_boot_closed", {"mode": "new"})
	await process_frame
	if bool(guide.get("_briefing_active")):
		guide.call("_on_briefing_closed")
		await process_frame
	guide.call("_eval_now")
	await process_frame
	guide.call("_handoff_after_briefing")
	await process_frame
	err = _both_guides_off(guide)
	if not err.is_empty():
		_fail("after RTT → New Game: %s" % err)
		guide.call("clear_test_snapshot_overlay")
		return
	guide.call("clear_test_snapshot_overlay")
	_pass("Dismiss Guide leaves 4C and 12-step hidden (idle / Esc / RTT → New Game)")


func _ita_live_like_snap(extra: Dictionary = {}) -> Dictionary:
	var snap := {
		"headless": false,
		"qa_run": false,
		"world_map_present": true,
		"title_closed": true,
		"title_open": false,
		"loaded_save": false,
		"campaign_end_open": false,
		"loading_overlay": false,
		"start_year": 1936,
		"dad_build": true,
		"guide_active": true,
	}
	for k in extra.keys():
		snap[k] = extra[k]
	return snap


func _test_evaluate_ita_never_uses_ger_spec() -> void:
	TutorialGuideDomain.reset_for_test()
	var enabled: Dictionary = TutorialGuideDomain.mark_answered(
		TutorialGuideDomain.empty_progress(), true
	)
	enabled["completed"] = false
	var on: Dictionary = TutorialGuideDomain.evaluate(
		_ita_live_like_snap({"player_tag": "ITA", "dad_build": true}), enabled
	)
	var title_on := str(on.get("title", "")).to_upper()
	var steps: Array = TutorialGuideDomain.steps_for("ITA", true)
	if not bool(on.get("visible", false)):
		_fail("evaluate(ITA, dad=true) hid the Italy 9-step")
		return
	if steps.size() != 9:
		_fail("ITA spec steps=%d want 9" % steps.size())
		return
	if int(on.get("step_total", 0)) != 9:
		_fail("ITA step_total=%s want 9" % str(on.get("step_total", 0)))
		return
	if title_on.find("ITALY") < 0 or title_on.find("GERMANY") >= 0:
		_fail("ITA welcome title=%s" % str(on.get("title", "")))
		return
	if str(on.get("step_id", "")) != "welcome":
		_fail("ITA first step=%s" % str(on.get("step_id", "")))
		return
	_pass("evaluate dad-build ITA is 9-step ITALY, not GERMANY")


func _leader() -> Node:
	if root == null:
		return null
	return root.get_node_or_null("LeaderManager")


func _restore_ita_handoff_env(prev_tag: String, prev_dad_setting: bool) -> void:
	OS.set_environment("EOA_DAD_BUILD", "")
	OS.set_environment("EOA_TUTORIAL", "")
	ProjectSettings.set_setting("eoa/dad_build", prev_dad_setting)
	var lm := _leader()
	if lm != null and lm.has_method("set_player_country_tag") and not prev_tag.is_empty():
		lm.call("set_player_country_tag", prev_tag)
	var guide := _guide()
	if guide != null:
		guide.call("clear_test_snapshot_overlay")
		guide.set("_session_player_tag", "")
		guide.call("dismiss_4core_walkthrough")


func _test_ita_1936_dad_handoff_uses_italy_9_step() -> void:
	var guide := _guide()
	if guide == null:
		_fail("ITA handoff: FirstSessionGuide missing")
		return
	var prev_tag := ""
	var lm := _leader()
	if lm != null and lm.has_method("get_player_country_tag"):
		prev_tag = str(lm.call("get_player_country_tag"))
	var prev_dad := bool(ProjectSettings.get_setting("eoa/dad_build", false))
	# Autoload `_ready` already ran (default/GER). Keep LeaderManager on GER
	# so the only ITA tag at handoff is boot_closed.player_tag.
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", "GER")
	ProjectSettings.set_setting("eoa/dad_build", true)
	OS.set_environment("EOA_DAD_BUILD", "1")
	OS.set_environment("EOA_TUTORIAL", "")
	guide.set("_title_closed", true)
	guide.set("_loaded_save", false)
	guide.set("_boot_closed_pending", false)
	guide.set("_session_player_tag", "")
	guide.set("_walk_active", false)
	guide.set("_force_start", false)
	guide.set("_progress", TutorialGuideDomain.empty_progress())
	TutorialGuideDomain.save_cfg(TutorialGuideDomain.empty_progress())
	# Leftover GER 4C enabled (same autoload, player_country GER → ITA).
	guide.set(
		"_walk_progress",
		FirstSessionWalkthroughDomain.mark_enabled(FirstSessionWalkthroughDomain.empty_progress())
	)
	FirstSessionWalkthroughDomain.save_cfg(guide.get("_walk_progress"))
	guide.call("_apply_guide_layer_visible", true)
	# Live-like overlay without player_tag: snapshot must adopt boot_closed ITA.
	guide.call("set_test_snapshot_overlay", _ita_live_like_snap())
	guide.call("_on_boot_closed", {"mode": "new", "player_tag": "ITA"})
	await process_frame
	if bool(guide.get("_briefing_active")):
		guide.call("_on_briefing_closed")
		await process_frame
	else:
		guide.call("_handoff_after_briefing")
		await process_frame
	guide.call("_eval_now")
	await process_frame
	if bool(guide.call("is_4core_walkthrough_visible")):
		_restore_ita_handoff_env(prev_tag, prev_dad)
		_fail("ITA 1936 dad-build showed the Germany 4C walkthrough card")
		return
	if not bool(guide.call("is_legacy_12_step_visible")):
		_restore_ita_handoff_env(prev_tag, prev_dad)
		_fail("ITA 1936 dad-build did not show the 9-step guide card")
		return
	var model: Dictionary = guide.call("current_legacy_guide_model")
	var title := str(model.get("title", "")).to_upper()
	var chip := ""
	var card: Control = guide.get("_card") as Control
	if card != null:
		var chip_n: Variant = card.get("_step_chip")
		if chip_n is Label:
			chip = (chip_n as Label).text
	var total := int(model.get("step_total", 0))
	var steps: Array = TutorialGuideDomain.steps_for("ITA", true)
	if steps.size() != 9:
		_restore_ita_handoff_env(prev_tag, prev_dad)
		_fail("active ITA spec steps=%d want 9" % steps.size())
		return
	if total != 9:
		_restore_ita_handoff_env(prev_tag, prev_dad)
		_fail("ITA card step_total=%d want 9 (chip=%s)" % [total, chip])
		return
	if chip.find("STEP 1 / 9") < 0:
		_restore_ita_handoff_env(prev_tag, prev_dad)
		_fail("ITA chip=%s want STEP 1 / 9" % chip)
		return
	if title.find("ITALY") < 0 or title.find("GERMANY") >= 0:
		_restore_ita_handoff_env(prev_tag, prev_dad)
		_fail("ITA welcome title=%s" % str(model.get("title", "")))
		return
	_restore_ita_handoff_env(prev_tag, prev_dad)
	_pass("ITA 1936 dad-build GER→ITA handoff shows STEP 1 / 9 ITALY, not GER 12-step or 4C")


func _make_loading() -> CanvasLayer:
	var existing := root.get_node_or_null("LoadingScreen")
	if existing != null and is_instance_valid(existing):
		if existing.get_parent() != null:
			existing.get_parent().remove_child(existing)
		existing.free()
	var layer := CanvasLayer.new()
	layer.name = "LoadingScreen"
	layer.layer = 80
	layer.visible = true
	root.add_child(layer)
	if not layer.is_in_group("loading_screen"):
		layer.add_to_group("loading_screen")
	return layer


func _free_loading(layer: CanvasLayer) -> void:
	if layer == null or not is_instance_valid(layer):
		return
	layer.visible = false
	if layer.get_parent() != null:
		layer.get_parent().remove_child(layer)
	layer.free()


func _test_loading_visibility_guard() -> void:
	var guide := _guide()
	if guide == null:
		_fail("loading: FirstSessionGuide missing")
		return
	_prep_guide(guide)
	guide.call("reset_session_for_new_game")
	await process_frame
	var overlay := _make_loading()
	await process_frame
	guide.call("_on_boot_closed", {"mode": "new"})
	await process_frame
	if bool(guide.call("is_welcome_prompt_visible")):
		_fail("welcome prompt drew over the loading screen")
		_free_loading(overlay)
		return
	if bool(guide.call("is_4core_walkthrough_visible")):
		_fail("walkthrough drew over the loading screen after boot_closed")
		_free_loading(overlay)
		return
	if bool(guide.call("is_guide_layer_shown")):
		_fail("guide layer visible during loading overlay")
		_free_loading(overlay)
		return
	guide.call("start_4core_walkthrough")
	await process_frame
	if bool(guide.call("is_4core_walkthrough_visible")):
		_fail("start_4core painted over the loading screen")
		_free_loading(overlay)
		return
	_free_loading(overlay)
	await process_frame
	guide.call("_eval_now")
	await process_frame
	if not bool(guide.call("is_4core_walkthrough_visible")):
		_fail("walkthrough stayed hidden after loading cleared")
		return
	if str(guide.call("current_4core_step_id")) != "unit_order":
		_fail("after loading step=%s" % str(guide.call("current_4core_step_id")))
		return
	if not bool(guide.call("is_guide_layer_shown")):
		_fail("guide layer stayed hidden after loading cleared")
		return
	guide.call("dismiss_4core_walkthrough")
	_pass("welcome/walkthrough hidden during RTT→New Game loading; shown after overlay clears")


func _test_sim_state_untouched() -> void:
	var gd := root.get_node_or_null("GameData")
	var tm := root.get_node_or_null("TimeManager")
	if gd == null or tm == null:
		_fail("sim autoloads missing")
		return
	if not gd.has_method("get_save_data"):
		_fail("GameData.get_save_data missing")
		return
	var blob_v: Variant = gd.call("get_save_data")
	if typeof(blob_v) != TYPE_DICTIONARY:
		_fail("save blob")
		return
	var h1 := str(SaveStateHash.state_hash(blob_v as Dictionary))
	var guide := _guide()
	if guide != null:
		guide.call("note_core_action", "unit_order")
		guide.call("note_core_action", "factory_assigned")
		guide.call("note_core_action", "research_started")
		guide.call("note_core_action", "agent_assigned")
		guide.call("dismiss_4core_walkthrough")
	var blob2_v: Variant = gd.call("get_save_data")
	var h2 := str(SaveStateHash.state_hash(blob2_v as Dictionary))
	if h1 != h2:
		_fail("walkthrough cues changed sim state_hash")
		return
	_pass("zero seed/sim impact (state_hash stable; %s untouched)" % OFF_SEED)
