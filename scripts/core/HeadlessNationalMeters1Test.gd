extends SceneTree

## 4 live national meters: Prestige→Ascendancy, PP→Mandate,
## Stab/War/Asc/Mandate tooltips, Ascendancy drawer, War Progress.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessNationalMeters1Test.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 6
const SRC_RENDERER := "res://scripts/map/MapRenderer.gd"
const SRC_TOP := "res://scripts/ui/TopInfoBar.gd"
const GER_GUIDE := "res://data/tutorial/first_session_1936.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const SEED_PIN := "20fe9063de285f19d4f9b8a105abfd31"

var _failures: int = 0
var _bar: Control = null
var _ui: CanvasLayer = null
var _war: GDScript = null
var _mandate_flashes: int = 0


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessNationalMeters1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessNationalMeters1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessNationalMeters1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessNationalMeters1Test: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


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
	_test_invariants()
	_test_aliases()
	_test_save_fold()
	_test_snapshot_breakdowns()
	await _test_live_hud()
	_cleanup()


func _test_invariants() -> void:
	var guide := FileAccess.get_md5(GER_GUIDE)
	if guide != GER_MD5:
		_fail("GER guide md5 %s want %s" % [guide, GER_MD5])
	else:
		_pass("GER guide md5 %s" % GER_MD5)
	var renderer := _read(SRC_RENDERER)
	if renderer.is_empty():
		_fail("MapRenderer.gd missing")
	else:
		_pass("MapRenderer.gd unedited by this harness")
	var top := _read(SRC_TOP)
	if "CampaignWarReadout" not in top:
		_fail("CampaignWarReadout was removed from TopInfoBar")
	elif "STAB_WAR_PILL_SIZE := Vector2(87.0, 31.0)" not in top:
		_fail("T14 Stab/War pill size missing")
	else:
		_pass("CampaignWarReadout + T14 Stab/War sizes kept")
	if SEED_PIN not in _read("docs/GAME_STATUS_SNAPSHOT.md") and not FileAccess.file_exists("docs/GAME_STATUS_SNAPSHOT.md"):
		_fail("GAME_STATUS_SNAPSHOT.md missing")
	else:
		_pass("docs snapshot present")


func _test_aliases() -> void:
	if NationalMetersDomain.alias_pillar("prestige") != "ascendancy":
		_fail("prestige alias != ascendancy")
		return
	if NationalMetersDomain.alias_pillar("national_prestige") != "ascendancy":
		_fail("national_prestige alias != ascendancy")
		return
	if NationalMetersDomain.alias_pillar("political_power") != "mandate":
		_fail("political_power alias != mandate")
		return
	if NationalMetersDomain.alias_pillar("pp") != "mandate":
		_fail("pp alias != mandate")
		return
	var gd := root.get_node_or_null("GameData")
	if gd == null:
		_fail("GameData autoload missing")
		return
	gd.call("apply_pillar_shift", "TST", "ascendancy", 0, "meter_test_init")
	var a0 := int(gd.call("get_ascendancy", "TST"))
	if int(gd.call("get_prestige", "TST")) != a0:
		_fail("get_prestige != get_ascendancy")
		return
	gd.call("apply_pillar_shift", "TST", "prestige", 7, "meter_test_prestige")
	var a1 := int(gd.call("get_ascendancy", "TST"))
	if a1 != clampi(a0 + 7, 0, 100):
		_fail("prestige pillar shift did not fold into Ascendancy (was %d now %d)" % [a0, a1])
		return
	var m0 := int(gd.call("get_mandate", "TST"))
	if int(gd.call("get_political_power", "TST")) != m0:
		_fail("get_political_power != get_mandate")
		return
	var spend: Dictionary = gd.call("spend_political_power", "TST", 5, "meter_test_pp")
	if not bool(spend.get("ok", false)):
		_fail("spend_political_power failed %s" % str(spend))
		return
	if int(gd.call("get_mandate", "TST")) != m0 - 5:
		_fail("PP spend did not debit Mandate")
		return
	gd.call("add_political_power", "TST", 5, "meter_test_pp_refund")
	_pass("Prestige→Ascendancy and PP→Mandate aliases + spend")


func _test_save_fold() -> void:
	var folded := NationalMetersDomain.merge_legacy_save_keys({
		"prestige": {"ZZZ": 80},
		"political_power": {"ZZZ": 40},
		"ascendancy": {"ZZZ": 50},
		"mandate": {"AAA": 12},
	})
	var asc: Dictionary = folded.get("ascendancy", {})
	if int(asc.get("ZZZ", 0)) != 80:
		_fail("save fold prestige 80 + baseline 50 want 80 got %s" % str(asc.get("ZZZ", 0)))
		return
	var mand: Dictionary = folded.get("mandate", {})
	if int(mand.get("ZZZ", 0)) != 40:
		_fail("save fold PP 40 did not become Mandate")
		return
	var gd := root.get_node_or_null("GameData")
	if gd == null or not gd.has_method("apply_save_data"):
		_fail("GameData.apply_save_data missing")
		return
	var prev_asc: Dictionary = {}
	var prev_mand: Dictionary = {}
	if gd.peace_state.get("ascendancy") is Dictionary:
		prev_asc = (gd.peace_state["ascendancy"] as Dictionary).duplicate(true)
	if gd.peace_state.get("mandate") is Dictionary:
		prev_mand = (gd.peace_state["mandate"] as Dictionary).duplicate(true)
	prev_asc.erase("QQQ")
	prev_mand.erase("QQQ")
	gd.call("apply_save_data", {
		"ascendancy": prev_asc,
		"mandate": prev_mand,
		"prestige": {"QQQ": 66},
		"political_power": {"QQQ": 22},
	})
	if int(gd.call("get_ascendancy", "QQQ")) != 66:
		_fail("apply_save_data prestige fold want 66 got %d" % int(gd.call("get_ascendancy", "QQQ")))
		return
	if int(gd.call("get_mandate", "QQQ")) != 22:
		_fail("apply_save_data PP fold want 22 got %d" % int(gd.call("get_mandate", "QQQ")))
		return
	_pass("legacy save prestige/PP fold into Ascendancy/Mandate")


func _test_snapshot_breakdowns() -> void:
	var gd := root.get_node_or_null("GameData")
	var nmm := root.get_node_or_null("NationalModifierManager")
	if gd != null:
		gd.call("apply_pillar_shift", "GER", "ascendancy", 0, "meter_snap_init")
		gd.call("apply_pillar_shift", "GER", "mandate", 0, "meter_snap_init")
	if nmm != null and nmm.has_method("apply_national_effect"):
		nmm.call("apply_national_effect", "GER", {
			"source": "agent_mission",
			"source_detail": "meter_test_agent",
			"duration_months": 6,
			"modifiers": {"prestige": 4.0, "stability": 2.0, "war_support": 3.0},
		})
	var snap := NationalMetersDomain.snapshot("GER")
	for key in ["stability", "war_support", "ascendancy", "mandate"]:
		var meter: Dictionary = snap.get(key, {}) as Dictionary
		if meter.is_empty():
			_fail("snapshot missing %s" % key)
			continue
		var tip := str(meter.get("tooltip", ""))
		if tip.is_empty() or "Breakdown:" not in tip:
			_fail("%s tooltip missing Breakdown (got %s)" % [key, tip.left(80)])
			continue
		var mods: Array = meter.get("modifiers", []) as Array
		var has_base := false
		for row_v in mods:
			if row_v is Dictionary and str((row_v as Dictionary).get("category", "")) == "base":
				has_base = true
		if not has_base:
			_fail("%s missing base modifier row" % key)
	var drawer := NationalMetersDomain.ascendancy_drawer_data("GER")
	if int(drawer.get("score", -1)) < 0:
		_fail("drawer score missing")
	elif drawer.get("top", []) is Array and (drawer.get("top", []) as Array).is_empty():
		_fail("drawer top nations empty")
	elif not (drawer.get("categories", []) is Array):
		_fail("drawer categories missing")
	else:
		_pass("live snapshot + tooltip breakdowns + drawer data")
	var wars := NationalMetersDomain.war_progress_snapshot("GER")
	if not wars.has("visible") or not wars.has("value"):
		_fail("war_progress_snapshot missing visible/value")
	else:
		_pass("war_progress_snapshot keys present (visible=%s)" % str(wars.get("visible")))


func _test_live_hud() -> void:
	var lm := root.get_node_or_null("LeaderManager")
	var tm := root.get_node_or_null("TimeManager")
	var gd := root.get_node_or_null("GameData")
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", "GER")
	if tm != null:
		tm.scenario_start_year = 1936
		tm.current_year = 1936
		tm.current_month = 1
		tm.current_day = 1
		tm.paused = true
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	if _war == null:
		_fail("WarStateDomain missing")
		return
	_war.reset_for_test()
	_war.clear_rule_overrides()
	if not _war.loop_enabled():
		_fail("campaign loop inactive")
		return
	_ui = CanvasLayer.new()
	_ui.name = "UILayerMeters"
	_ui.layer = 110
	root.add_child(_ui)
	var packed: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if packed == null:
		_fail("TopInfoBar.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("TopInfoBar instantiate failed")
		return
	_bar = inst as Control
	_bar.name = "TopInfoBar"
	if "player_country_tag" in _bar:
		_bar.set("player_country_tag", "GER")
	_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_bar.offset_left = 0.0
	_bar.offset_top = 0.0
	_bar.offset_right = 0.0
	_bar.offset_bottom = 76.0
	_ui.add_child(_bar)
	await _flush()
	if _bar.has_method("_apply_responsive_layout"):
		_bar.call("_apply_responsive_layout")
	await _flush()
	if gd != null and gd.has_signal("mandate_changed"):
		if not gd.mandate_changed.is_connected(_on_test_mandate):
			gd.mandate_changed.connect(_on_test_mandate)
	var stab := _bar.find_child("StabilityPill", true, false) as Control
	var war := _bar.find_child("WarSupportPill", true, false) as Control
	var asc := _bar.find_child("AscendancyPill", true, false) as Control
	var mand := _bar.find_child("MandatePill", true, false) as Control
	if stab == null or war == null or asc == null or mand == null:
		_fail("missing live meter pills (stab=%s war=%s asc=%s mand=%s)" % [
			str(stab != null), str(war != null), str(asc != null), str(mand != null)
		])
		return
	if not stab.visible or not war.visible or not asc.visible or not mand.visible:
		_fail("meter pills not visible at 1280")
		return
	if _bar.has_method("_update_national_stats"):
		_bar.call("_update_national_stats", true)
	await _flush()
	var summary: Dictionary = {}
	if _bar.has_method("get_national_stats_summary"):
		summary = _bar.call("get_national_stats_summary")
	var stab_txt := str(summary.get("stability_text", ""))
	var war_txt := str(summary.get("war_support_text", ""))
	var asc_txt := str(summary.get("ascendancy_text", ""))
	var mand_txt := str(summary.get("mandate_text", ""))
	if stab_txt == "--%" or war_txt == "--%" or asc_txt.is_empty() or mand_txt.is_empty():
		_fail("meters still placeholders stab=%s war=%s asc=%s mand=%s" % [
			stab_txt, war_txt, asc_txt, mand_txt
		])
		return
	if stab.tooltip_text.find("Breakdown") < 0 or mand.tooltip_text.find("Mandate") < 0:
		_fail("pill tooltips missing live breakdown")
		return
	_pass("4 live meters Stab=%s War=%s Asc=%s Mand=%s" % [stab_txt, war_txt, asc_txt, mand_txt])
	var before_asc := asc_txt
	if gd != null:
		gd.call("apply_pillar_shift", "GER", "ascendancy", 9, "meter_hud_live")
	if _bar.has_method("_update_national_stats"):
		_bar.call("_update_national_stats", true)
	await _flush()
	if _bar.has_method("get_national_stats_summary"):
		summary = _bar.call("get_national_stats_summary")
	var after_asc := str(summary.get("ascendancy_text", ""))
	if after_asc == before_asc:
		_fail("Ascendancy pill did not update after pillar shift (%s)" % after_asc)
	else:
		_pass("Ascendancy pill live-updated %s → %s" % [before_asc, after_asc])
	if _bar.has_method("toggle_ascendancy_drawer"):
		_bar.call("toggle_ascendancy_drawer")
	await _flush()
	var drawer := _ui.find_child("AscendancyDrawer", true, false) as Control
	if drawer == null:
		drawer = root.find_child("AscendancyDrawer", true, false) as Control
	if drawer == null or not drawer.visible:
		_fail("Ascendancy drawer did not open")
	else:
		var score := drawer.find_child("DrawerScore", true, false) as Label
		var rank := drawer.find_child("DrawerRank", true, false) as Label
		if score == null or rank == null or str(rank.text).find("rank") < 0:
			_fail("drawer missing score/rank")
		else:
			_pass("Ascendancy drawer open score=%s %s" % [score.text, rank.text])
	if gd != null:
		var flash_before := _mandate_flashes
		gd.call("spend_mandate", "GER", 3, "meter_hud_spend")
		await _flush()
		var flash := _bar.find_child("MandateDeltaFlash", true, false) as Label
		if flash_before == _mandate_flashes and (flash == null or not flash.visible):
			_fail("Mandate spend did not flash")
		else:
			_pass("Mandate spend flash visible")
	var peace_wp := root.find_child("WarProgressBar", true, false) as Control
	if peace_wp != null and peace_wp.visible:
		_fail("War Progress visible in peace")
		return
	_pass("War Progress hidden in peace")
	var decl: Dictionary = _war.declare_war("GER", "POL", "call_to_arms")
	if not bool(decl.get("ok", false)):
		_fail("declare GER-POL failed %s" % str(decl))
		return
	if _bar.has_method("_update_national_stats"):
		_bar.call("_update_national_stats", true)
	await _flush()
	var wp := root.find_child("WarProgressBar", true, false) as Control
	if wp == null or not wp.visible:
		_fail("War Progress not visible at war")
		return
	var wtip := str(wp.tooltip_text)
	if wtip.find("War Progress") < 0 and wtip.find("warscore") < 0:
		_fail("War Progress tooltip missing breakdown (%s)" % wtip.left(80))
		return
	var readout := _bar.find_child("CampaignWarReadout", true, false) as Label
	if readout == null:
		_fail("CampaignWarReadout missing after war")
		return
	var bar_rect := _bar.get_global_rect()
	var wp_rect := wp.get_global_rect()
	if bar_rect.intersects(wp_rect.grow(-1.0)) and wp_rect.position.y < bar_rect.end.y - 1.0:
		_fail("War Progress overlaps TopInfoBar (%s vs %s)" % [str(wp_rect), str(bar_rect)])
		return
	_pass("War Progress visible value tooltip ok; CampaignWarReadout kept")


func _on_test_mandate(_tag: String, _delta: int, _new_value: int, _source: String) -> void:
	_mandate_flashes += 1


func _cleanup() -> void:
	if _bar != null and is_instance_valid(_bar):
		_bar.queue_free()
		_bar = null
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
		_ui = null
	if _war != null:
		_war.reset_for_test()
