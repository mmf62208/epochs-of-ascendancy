extends SceneTree

## RS-D1 play-fix runtime coverage.  This deliberately uses the real
## TechnologyScreen scene and the real mod modal scripts.

const TAG := "GER"
var _failures := 0
var _passes := 0


func _init() -> void:
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	call_deferred("_run")


func _check(ok: bool, msg: String) -> void:
	if ok:
		_passes += 1
		print("  [PASS] HeadlessRsD1PlayFix1Test: ", msg)
	else:
		_failures += 1
		print("  [FAIL] HeadlessRsD1PlayFix1Test: ", msg)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _node(name: String) -> Node:
	return root.get_node_or_null(name)


func _clear_active(tm: Node) -> void:
	var state: Dictionary = tm.call("get_country_state", TAG)
	for raw in state.get("active", []) as Array:
		if typeof(raw) == TYPE_DICTIONARY:
			tm.call("cancel_research", TAG, str((raw as Dictionary).get("tech_id", "")))


func _set_live_slots(tm: Node) -> void:
	var states := tm.get("country_state") as Dictionary
	var live_state := states.get(TAG, {}) as Dictionary
	live_state["research_slots"] = 3
	states[TAG] = live_state


func _active_data(tm: Node) -> TechnologyScreenData:
	var data: Variant = tm.call("get_technology_screen_data", TAG, "all", "", "all", false)
	return data as TechnologyScreenData


func _tech_check(ok: bool, mode: String, msg: String) -> void:
	_check(ok, "%s %s" % [mode, msg])


func _display_check(actual: String, expected: String, mode: String, msg: String) -> void:
	if actual == expected:
		_tech_check(true, mode, msg)
	else:
		_tech_check(false, mode, "%s (actual='%s' expected='%s')" % [msg, actual, expected])


func _expected_active_text(data: TechnologyScreenData, summary: Dictionary, progress_days: float, total_days: float, daily_rp: float) -> String:
	var progress_pct := clampf(progress_days / maxf(total_days, 0.001), 0.0, 1.0)
	var pct := int(round(progress_pct * 100.0))
	var filled := int(round(progress_pct * 6.0))
	var bar := ""
	for i in range(6):
		bar += "█" if i < filled else "░"
	var eta := maxf(total_days - progress_days, 0.0) / maxf(daily_rp, 0.001)
	var prefix := "[RAD] " if str(summary.get("domain", "")) == "support" else ""
	var text := "%s%s %s %d%% ~%.0fd" % [prefix, summary.get("name", ""), bar, pct, eta]
	if data.has_idle_slot and not data.banked_rp_label.is_empty():
		text += " · " + data.banked_rp_label
	return text


func _find_tech_row(screen: Node, tech_id: String) -> PanelContainer:
	var list := screen.find_child("ResearchList", true, false)
	if list == null:
		return null
	for child in list.get_children():
		if child is PanelContainer and str(child.get_meta("eoa_tech_id", "")) == tech_id:
			return child as PanelContainer
	return null


func _row_label_texts(node: Node) -> Array[String]:
	var out: Array[String] = []
	if node is Label:
		out.append((node as Label).text)
	for child in node.get_children():
		out.append_array(_row_label_texts(child))
	return out


func _find_progress_bar(node: Node) -> ProgressBar:
	if node == null:
		return null
	if node is ProgressBar:
		return node as ProgressBar
	for child in node.get_children():
		var found := _find_progress_bar(child)
		if found != null:
			return found
	return null


func _technology_case(slot_count: int) -> void:
	var mode := "[switch on]" if slot_count == 1 else "[switch off]"
	OS.set_environment("EOA_RESEARCH_SLOTS", str(slot_count))
	ResearchRules.reset_cache_for_test()
	var tm := _node("TechnologyManager")
	_tech_check(tm != null, mode, "TechnologyManager is available for EOA_RESEARCH_SLOTS=%d" % slot_count)
	if tm == null:
		return
	_clear_active(tm)
	_set_live_slots(tm)
	var data := _active_data(tm)
	var tech_id := ""
	for raw in data.research_entries:
		if typeof(raw) == TYPE_DICTIONARY and str((raw as Dictionary).get("status", "")) == "available":
			var candidate := str((raw as Dictionary).get("tech_id", ""))
			if bool(tm.call("can_research", TAG, candidate)):
				tech_id = candidate
				break
	_tech_check(not tech_id.is_empty(), mode, "GER has an available research node accepted by can_research")
	var states := tm.get("country_state") as Dictionary
	var live_state := states[TAG] as Dictionary
	live_state["banked_rp"] = 0.0
	var started := false if tech_id.is_empty() else bool(tm.call("start_research", TAG, tech_id))
	_tech_check(started, mode, "start_research succeeds")
	if not started:
		return
	var active := live_state.get("active", []) as Array
	_tech_check(not active.is_empty(), mode, "live TechnologyManager country_state has an active GER item")
	if active.is_empty():
		return
	var live_slot := active[0] as Dictionary
	live_slot["progress_days"] = 0.0
	var daily_rp := float(tm.call("get_daily_rp", TAG))
	live_slot["total_days"] = maxf(100.0, 100.0 * daily_rp)
	var expected_total := float(live_slot["total_days"])

	var screen := (load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene).instantiate()
	screen.country_tag = TAG
	root.add_child(screen)
	await _frames(8)
	var label := screen.find_child("ActiveResearchLabel", true, false) as Label
	_tech_check(label != null, mode, "TechnologyScreen active_research_label exists")
	if label == null:
		screen.queue_free()
		return
	var initial_data := _active_data(tm)
	var initial_active := initial_data.active_research
	_tech_check(initial_active.size() == 1, mode, "one active GER research item remains unfinished at day zero")
	if initial_active.is_empty():
		screen.queue_free()
		return
	var initial_live := (tm.get("country_state") as Dictionary)[TAG] as Dictionary
	var initial_slot := (initial_live.get("active", []) as Array)[0] as Dictionary
	_display_check(label.text, _expected_active_text(initial_data, initial_active[0] as Dictionary, float(initial_slot.get("progress_days", 0.0)), float(initial_slot.get("total_days", 0.0)), daily_rp), mode, "active label exactly matches zero-progress data")

	tm.call("advance_research", 21.0)
	await _frames(4)
	var after_data := _active_data(tm)
	var after_21 := after_data.active_research
	var after_live := (tm.get("country_state") as Dictionary)[TAG] as Dictionary
	var after_slot := (after_live.get("active", []) as Array)[0] as Dictionary
	var progress_21 := float(after_slot.get("progress_days", 0.0))
	var total_21 := float(after_slot.get("total_days", expected_total))
	_tech_check(after_21.size() == 1, mode, "one active GER research item remains unfinished after 21 days")
	if after_21.is_empty():
		screen.queue_free()
		return
	var summary := after_21[0] as Dictionary
	var expected := _expected_active_text(after_data, summary, progress_21, total_21, daily_rp)
	_display_check(label.text, expected, mode, "active label matches live progress and independently computed ETA")
	_tech_check(progress_21 > 0.0, mode, "live progress_days is greater than zero after advancing")
	_tech_check(label.text.contains("█"), mode, "active label contains a filled bar character")
	var row := _find_tech_row(screen, tech_id)
	var expected_pct := int(round(clampf(progress_21 / maxf(total_21, 0.001), 0.0, 1.0) * 100.0))
	var expected_eta := maxf(total_21 - progress_21, 0.0) / maxf(daily_rp, 0.001)
	var row_bar := _find_progress_bar(row)
	_tech_check(row != null, mode, "in-progress row is found by eoa_tech_id metadata")
	_tech_check(row_bar != null and is_equal_approx(row_bar.value, progress_21 / maxf(total_21, 0.001)), mode, "in-progress row ProgressBar has the correct value")
	var row_text := " ".join(_row_label_texts(row)) if row != null else ""
	_tech_check(row_text.contains("%d%%" % expected_pct) and row_text.contains("~%.0fd ETA" % expected_eta), mode, "in-progress row labels show %d%% and ~%.0fd ETA (actual='%s')" % [expected_pct, expected_eta, row_text])

	var json_round_trip := JSON.parse_string(JSON.stringify(tm.call("get_save_data"))) as Dictionary
	var saved_state := (json_round_trip["country_state"] as Dictionary)[TAG] as Dictionary
	var saved_slot := (saved_state.get("active", []) as Array)[0] as Dictionary
	var saved_expected := _expected_active_text(after_data, summary, float(saved_slot.get("progress_days", 0.0)), float(saved_slot.get("total_days", 0.0)), daily_rp)
	var zero_json := json_round_trip.duplicate(true) as Dictionary
	var zero_state := (zero_json["country_state"] as Dictionary)[TAG] as Dictionary
	var zero_slot := (zero_state.get("active", []) as Array)[0] as Dictionary
	zero_slot["progress_days"] = 0.0
	tm.call("advance_research", 7.0)
	await _frames(4)
	_tech_check(label.text != saved_expected, mode, "open screen changes before the saved state is restored")
	tm.call("apply_save_data", zero_json)
	await _frames(6)
	var zero_data := _active_data(tm)
	var zero_summary := zero_data.active_research[0] as Dictionary
	var zero_expected := _expected_active_text(zero_data, zero_summary, 0.0, float(saved_slot.get("total_days", 0.0)), daily_rp)
	_display_check(label.text, zero_expected, mode, "valid zero-progress JSON state displays 0%")
	tm.call("apply_save_data", json_round_trip)
	await _frames(6)
	_display_check(label.text, saved_expected, mode, "JSON save/load restores the independently computed 21-day display")
	screen.queue_free()
	await _frames(2)
	var reopened := (load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene).instantiate()
	reopened.country_tag = TAG
	root.add_child(reopened)
	await _frames(8)
	var reopened_label := reopened.find_child("ActiveResearchLabel", true, false) as Label
	if reopened_label == null:
		_tech_check(false, mode, "fresh TechnologyScreen active label exists")
	else:
		_display_check(reopened_label.text, saved_expected, mode, "fresh TechnologyScreen opens with restored saved display")
	reopened.queue_free()


func _modal_case() -> void:
	_install_conflict_fixture()
	# No loading is active here: this path must be immediately visible.
	var immediate := (load("res://scripts/ui/ModConflictScreen.gd") as GDScript).new()
	immediate.name = "ModConflictScreen"
	root.add_child(immediate)
	await _frames(4)
	_check(immediate.visible, "conflict dialog opened without loading is immediately visible")
	_check(_tree_has_text(immediate, "Extra cost for researching 1 year early"), "rendered conflict label uses plain singular words")
	_check(_tree_has_text(immediate, "75% extra cost"), "rendered conflict button uses a readable percentage")
	immediate.call("close_screen")
	await _frames(3)

	var loading := CanvasLayer.new()
	loading.name = "D1LoadingScreen"
	loading.add_to_group("loading_screen")
	root.add_child(loading)
	var conflict := (load("res://scripts/ui/ModConflictScreen.gd") as GDScript).new()
	conflict.name = "ModConflictScreen"
	root.add_child(conflict)
	await _frames(3)
	_check(not conflict.visible, "conflict dialog waits while loading is visible")
	_check(root.gui_get_focus_owner() == null or not conflict.is_ancestor_of(root.gui_get_focus_owner()), "waiting conflict dialog does not take focus")
	loading.visible = false
	await _frames(4)
	_check(conflict.visible, "waiting conflict dialog appears after loading finishes")
	_check(root.get_node_or_null("ModConflictScreen") == conflict, "waiting conflict dialog is not duplicated")
	conflict.call("close_screen")
	await _frames(3)

	loading.visible = true
	var notice := (load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript).new()
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await _frames(3)
	_check(notice != null and not notice.visible, "post-load notice also waits during loading")
	loading.visible = false
	await _frames(4)
	_check(notice.visible, "post-load notice appears after loading and keeps Review action")
	var review := notice.find_child("ReviewConflicts", true, false) as Button
	_check(review != null, "post-load notice offers Review conflicts")
	if review != null:
		review.pressed.emit()
		await _frames(4)
		var from_notice := root.get_node_or_null("ModConflictScreen") as CanvasLayer
		_check(from_notice != null and from_notice.visible, "Review opens the conflict dialog from the notice")
		if from_notice != null:
			from_notice.call("close_screen")
	notice.call("dismiss")
	loading.queue_free()


func _tree_has_text(node: Node, needle: String) -> bool:
	if node is Label and str((node as Label).text).contains(needle):
		return true
	if node is Button and str((node as Button).text).contains(needle):
		return true
	for child in node.get_children():
		if _tree_has_text(child, needle):
			return true
	return false


func _write_json(path: String, value: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(value, "\t"))
	file.close()


func _install_conflict_fixture() -> void:
	for pair in [["d1_first", 0.75], ["d1_second", 0.9]]:
		var mod_id := str(pair[0])
		_write_json("user://mods/%s/mod.json" % mod_id, {"id": mod_id, "name": mod_id, "version": "1.0.0"})
		_write_json("user://mods/%s/data/technology/research_rules.json" % mod_id, {"early": {"extra_cost_by_year": {"1": float(pair[1])}}})
	_write_json("user://mods/load_order.json", {"mods": [{"id": "d1_first", "enabled": true}, {"id": "d1_second", "enabled": true}]})
	ModManager.reset_for_test()
	JsonDataLoader.reset_fast_path()
	JsonDataLoader.load_dict("res://data/technology/research_rules.json", false)
	ModManager.ensure_scanned()


func _run() -> void:
	await _technology_case(1)
	await _technology_case(0)
	await _modal_case()
	print("HeadlessRsD1PlayFix1Test: passes=%d failures=%d" % [_passes, _failures])
	print("HeadlessRsD1PlayFix1Test: RESULT=", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)
