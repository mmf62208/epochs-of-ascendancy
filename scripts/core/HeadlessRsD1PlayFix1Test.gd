extends SceneTree

## RS-D1 play-fix runtime coverage.  This deliberately uses the real
## TechnologyScreen scene and the real mod modal scripts.

const TAG: String = "GER"
var _failures: int = 0
var _passes: int = 0
var _completed_cases: int = 0


func _init() -> void:
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	OS.set_environment("EOA_AI_RESEARCH", "0")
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
	var states: Dictionary = tm.get("country_state") as Dictionary
	var live_state: Dictionary = states.get(TAG, {}) as Dictionary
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
	var progress_pct: float = clampf(progress_days / maxf(total_days, 0.001), 0.0, 1.0)
	var pct: int = int(round(progress_pct * 100.0))
	var filled: int = int(round(progress_pct * 6.0))
	var bar: String = ""
	for i: int in range(6):
		bar += "█" if i < filled else "░"
	var eta: float = maxf(total_days - progress_days, 0.0) / maxf(daily_rp, 0.001)
	var prefix: String = "[RAD] " if str(summary.get("domain", "")) == "support" else ""
	var text: String = "%s%s %s %d%% ~%.0fd" % [prefix, summary.get("name", ""), bar, pct, eta]
	if data.has_idle_slot and not data.banked_rp_label.is_empty():
		text += " · " + data.banked_rp_label
	return text


func _find_tech_row(screen: Node, tech_id: String) -> PanelContainer:
	var list: Node = screen.find_child("ResearchList", true, false)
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
		var found: ProgressBar = _find_progress_bar(child)
		if found != null:
			return found
	return null


func _expected_pair_text(data: TechnologyScreenData, slots: Array, daily_rp: float, zero: bool = false) -> String:
	var parts: PackedStringArray = []
	for i: int in range(slots.size()):
		var slot: Dictionary = slots[i] as Dictionary
		var summary: Dictionary = data.active_research[i]
		var progress: float = 0.0 if zero else float(slot.get("progress_days", 0.0))
		var total: float = float(slot.get("total_days", 1.0))
		var pct: int = int(round(clampf(progress / total, 0.0, 1.0) * 100.0))
		var filled: int = int(round(clampf(progress / total, 0.0, 1.0) * 6.0))
		var bar: String = ""
		for j: int in range(6):
			bar += "█" if j < filled else "░"
		var prefix: String = "[RAD] " if str(summary.get("domain", "")) == "support" else ""
		parts.append("%s%s %s %d%% ~%.0fd" % [prefix, summary.get("name", ""), bar, pct, maxf(total - progress, 0.0) / daily_rp])
	var text: String = ", ".join(parts)
	if data.has_idle_slot and not data.banked_rp_label.is_empty():
		text += " · " + data.banked_rp_label
	return text


func _technology_case(slot_count: int) -> void:
	var mode: String = "[switch on]" if slot_count == 1 else "[switch off]"
	OS.set_environment("EOA_RESEARCH_SLOTS", str(slot_count))
	ResearchRules.reset_cache_for_test()
	var tm: Node = _node("TechnologyManager")
	_tech_check(tm != null, mode, "TechnologyManager is available for EOA_RESEARCH_SLOTS=%d" % slot_count)
	if tm == null:
		return
	_clear_active(tm)
	_set_live_slots(tm)
	var data: TechnologyScreenData = _active_data(tm)
	var tech_ids: Array[String] = []
	for raw in data.research_entries:
		if typeof(raw) == TYPE_DICTIONARY and str((raw as Dictionary).get("status", "")) == "available":
			var candidate: String = str((raw as Dictionary).get("tech_id", ""))
			if bool(tm.call("can_research", TAG, candidate)):
				tech_ids.append(candidate)
				if tech_ids.size() >= 2:
					break
	_tech_check(tech_ids.size() == 2, mode, "GER has two available research nodes accepted by can_research")
	var states: Dictionary = tm.get("country_state") as Dictionary
	var live_state: Dictionary = states[TAG] as Dictionary
	live_state["banked_rp"] = 0.0
	var started_first: bool = false if tech_ids.is_empty() else bool(tm.call("start_research", TAG, tech_ids[0]))
	var started_second: bool = false if tech_ids.size() < 2 else bool(tm.call("start_research", TAG, tech_ids[1]))
	_tech_check(started_first and started_second, mode, "start_research succeeds for both GER items")
	if not started_first or not started_second:
		return
	var active: Array = live_state.get("active", []) as Array
	_tech_check(active.size() == 2, mode, "live TechnologyManager country_state has two active GER items")
	if active.size() != 2:
		return
	var daily_rp: float = float(tm.call("get_daily_rp", TAG))
	var first_slot: Dictionary = active[0] as Dictionary
	var second_slot: Dictionary = active[1] as Dictionary
	first_slot["progress_days"] = 0.0
	second_slot["progress_days"] = 0.0
	first_slot["total_days"] = maxf(30.0 * daily_rp, 30.0)
	second_slot["total_days"] = maxf(100.0 * daily_rp, 100.0)
	var first_total: float = float(first_slot["total_days"])
	var second_total: float = float(second_slot["total_days"])
	var first_id: String = tech_ids[0]
	var second_id: String = tech_ids[1]
	var baseline_done: int = int(tm.call("get_completed_count", TAG))

	var tech_scene: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene
	var screen: Control = tech_scene.instantiate() as Control
	screen.set("country_tag", TAG)
	root.add_child(screen)
	await _frames(8)
	var label: Label = screen.find_child("ActiveResearchLabel", true, false) as Label
	_tech_check(label != null, mode, "TechnologyScreen active_research_label exists")
	if label == null:
		screen.queue_free()
		return
	var initial_data: TechnologyScreenData = _active_data(tm)
	var initial_active: Array[Dictionary] = initial_data.active_research
	_tech_check(initial_active.size() == 2, mode, "two active GER research items remain unfinished at day zero")
	if initial_active.size() != 2:
		screen.queue_free()
		return
	_display_check(label.text, _expected_pair_text(initial_data, active, daily_rp), mode, "active label starts with zero-progress data for the first item")
	_tech_check(label.text.contains(_expected_active_text(initial_data, initial_active[1], 0.0, second_total, daily_rp)), mode, "active label starts with zero-progress data for the second item")
	var first_initial_eta: float = first_total / maxf(daily_rp, 0.001)
	var second_initial_eta: float = second_total / maxf(daily_rp, 0.001)
	_tech_check(label.text.contains("~%.0fd" % first_initial_eta) and label.text.contains("~%.0fd" % second_initial_eta), mode, "active label shows both initial remaining-day values")

	tm.call("advance_research", 21.0)
	await _frames(4)
	var day21_data: TechnologyScreenData = _active_data(tm)
	var day21_slots: Array = ((tm.get("country_state") as Dictionary)[TAG] as Dictionary)["active"] as Array
	if day21_data.active_research.size() == 2 and day21_slots.size() == 2:
		_display_check(label.text, _expected_pair_text(day21_data, day21_slots, daily_rp), mode, "active label matches live progress and independently computed ETA after 21 days")
	else:
		_tech_check(false, mode, "active label matches live progress and independently computed ETA after 21 days")

	# Save at 21 days, make the open screen show different values, then restore.
	var saved21: Dictionary = JSON.parse_string(JSON.stringify(tm.call("get_save_data"))) as Dictionary
	var saved21_slots: Array = ((saved21["country_state"] as Dictionary)[TAG] as Dictionary)["active"] as Array
	var saved21_expected: String = _expected_pair_text(day21_data, saved21_slots, daily_rp)
	var zero21: Dictionary = saved21.duplicate(true) as Dictionary
	for raw_zero: Variant in ((zero21["country_state"] as Dictionary)[TAG] as Dictionary)["active"] as Array:
		(raw_zero as Dictionary)["progress_days"] = 0.0
	tm.call("apply_save_data", zero21)
	await _frames(6)
	_display_check(label.text, _expected_pair_text(_active_data(tm), saved21_slots, daily_rp, true), mode, "valid zero-progress JSON state displays 0%")
	tm.call("apply_save_data", saved21)
	await _frames(6)
	_display_check(label.text, saved21_expected, mode, "JSON save/load restores the independently computed 21-day display")
	var loaded_scene: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene
	var loaded_screen: Control = loaded_scene.instantiate() as Control
	loaded_screen.set("country_tag", TAG)
	root.add_child(loaded_screen)
	await _frames(8)
	var loaded_label: Label = loaded_screen.find_child("ActiveResearchLabel", true, false) as Label
	if loaded_label != null:
		_display_check(loaded_label.text, saved21_expected, mode, "fresh TechnologyScreen opens with restored 21-day display")
	else:
		_tech_check(false, mode, "fresh TechnologyScreen has an active research label")
	loaded_screen.queue_free()
	await _frames(2)

	tm.call("advance_research", 8.0)
	await _frames(4)
	var after_data: TechnologyScreenData = _active_data(tm)
	var after_active: Array[Dictionary] = after_data.active_research
	var after_live: Dictionary = (tm.get("country_state") as Dictionary)[TAG] as Dictionary
	var after_slots: Array = after_live.get("active", []) as Array
	var after_first: Dictionary = after_slots[0] as Dictionary
	var progress_before_completion: float = float(after_first.get("progress_days", 0.0))
	_tech_check(after_active.size() == 2, mode, "both GER items remain active just before the first completes")
	if after_active.size() != 2:
		screen.queue_free()
		return
	var first_summary: Dictionary = after_active[0]
	var second_summary: Dictionary = after_active[1]
	_display_check(label.text, _expected_pair_text(after_data, after_slots, daily_rp), mode, "active label matches first live progress and independently computed ETA")
	var second_progress_before_completion: float = float((after_slots[1] as Dictionary).get("progress_days", 0.0))
	_tech_check(label.text.contains(_expected_active_text(after_data, second_summary, second_progress_before_completion, second_total, daily_rp)), mode, "active label matches second live progress and independently computed ETA")
	_tech_check(progress_before_completion > 0.0, mode, "first live progress_days is greater than zero before completion")
	_tech_check(label.text.contains("█"), mode, "active label contains a filled bar character")
	var first_row: PanelContainer = _find_tech_row(screen, first_id)
	var second_row: PanelContainer = _find_tech_row(screen, second_id)
	var expected_pct: int = int(round(clampf(progress_before_completion / maxf(first_total, 0.001), 0.0, 1.0) * 100.0))
	var expected_eta: float = maxf(first_total - progress_before_completion, 0.0) / maxf(daily_rp, 0.001)
	var first_bar: ProgressBar = _find_progress_bar(first_row)
	var second_bar: ProgressBar = _find_progress_bar(second_row)
	_tech_check(first_row != null and second_row != null, mode, "both in-progress rows are found by eoa_tech_id metadata")
	_tech_check(first_bar != null and second_bar != null and absf(second_bar.value - second_progress_before_completion / maxf(second_total, 0.001)) <= maxf(second_bar.step, 0.0001) * 0.5 + 0.0001, mode, "both in-progress rows show their current progress")
	_tech_check(first_bar != null and absf(first_bar.value - progress_before_completion / maxf(first_total, 0.001)) <= maxf(first_bar.step, 0.0001) * 0.5 + 0.0001, mode, "first row ProgressBar has the correct value (actual=%.4f expected=%.4f)" % [first_bar.value if first_bar != null else -1.0, progress_before_completion / maxf(first_total, 0.001)])
	var first_row_text: String = " ".join(_row_label_texts(first_row)) if first_row != null else ""
	_tech_check(first_row_text.contains("%d%%" % expected_pct) and first_row_text.contains("~%.0fd ETA" % expected_eta), mode, "first row labels show current percentage and ETA")

	# Complete the first line and verify the already-open screen updates from the
	# normal completion signal without a manual refresh.
	var first_completion_days: float = maxf(first_total - progress_before_completion, 0.0) / maxf(daily_rp, 0.001) + 1.0
	tm.call("advance_research", first_completion_days)
	await _frames(6)
	var after_first_complete: TechnologyScreenData = _active_data(tm)
	var done_label: Label = screen.find_child("CompletedLabel", true, false) as Label
	var slots_label: Label = screen.find_child("SlotsLabel", true, false) as Label
	var first_complete_row: PanelContainer = _find_tech_row(screen, first_id)
	var first_complete_bar: ProgressBar = _find_progress_bar(first_complete_row)
	_tech_check(after_first_complete.active_research.size() == 1, mode, "completed first tech is removed from active state")
	_tech_check(int(tm.call("get_completed_count", TAG)) == baseline_done + 1, mode, "Done count increments after first completion")
	_tech_check(done_label != null and done_label.text == "Done: %d" % (baseline_done + 1), mode, "Done header reflects the first completion")
	_tech_check(slots_label != null and slots_label.text.begins_with("Slots: 1/3"), mode, "slots header reflects the freed slot")
	_tech_check(not label.text.contains(str(first_summary.get("name", ""))), mode, "active label no longer lists the completed tech")
	_tech_check(not label.text.contains("~0d"), mode, "active label no longer shows completed-tech remaining days")
	_tech_check(first_complete_row == null or first_complete_bar == null or first_complete_bar.value >= 0.999, mode, "completed row has no in-progress bar")
	var remaining_state: Dictionary = (tm.get("country_state") as Dictionary)[TAG] as Dictionary
	var remaining_slots: Array = remaining_state.get("active", []) as Array
	var second_progress: float = float((remaining_slots[0] as Dictionary).get("progress_days", 0.0))
	var second_expected: String = _expected_active_text(after_first_complete, after_first_complete.active_research[0], second_progress, second_total, daily_rp)
	_display_check(label.text, second_expected, mode, "remaining active tech keeps its current percentage and ETA")

	# Finish the last item and assert the real empty-state copy. AI is disabled
	# above so no unrelated refill can appear between these frames.
	var second_completion_days: float = maxf(second_total - second_progress, 0.0) / maxf(daily_rp, 0.001) + 1.0
	tm.call("advance_research", second_completion_days)
	await _frames(6)
	var after_all_complete: TechnologyScreenData = _active_data(tm)
	_tech_check(after_all_complete.active_research.is_empty(), mode, "last research item is removed from active state")
	_tech_check(int(tm.call("get_completed_count", TAG)) == baseline_done + 2, mode, "Done count includes both completions")
	_tech_check(not label.text.contains(str(second_summary.get("name", ""))), mode, "empty active label no longer lists the last tech")
	_tech_check(label.text == after_all_complete.banked_rp_label or label.text == "—", mode, "last completion uses TechnologyScreen empty-state behavior")
	_tech_check(slots_label != null and slots_label.text.begins_with("Slots: 0/3"), mode, "slots header shows both research slots free")
	screen.queue_free()
	await _frames(2)
	var reopened_scene: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene
	var reopened: Control = reopened_scene.instantiate() as Control
	reopened.set("country_tag", TAG)
	root.add_child(reopened)
	await _frames(8)
	var reopened_label: Label = reopened.find_child("ActiveResearchLabel", true, false) as Label
	if reopened_label == null:
		_tech_check(false, mode, "fresh TechnologyScreen active label exists")
	else:
		_tech_check(reopened_label.text == after_all_complete.banked_rp_label or reopened_label.text == "—", mode, "fresh TechnologyScreen opens with the real empty-state display")
	reopened.queue_free()
	_completed_cases += 1


func _modal_case() -> void:
	_install_conflict_fixture()
	# No loading is active here: this path must be immediately visible.
	var immediate: CanvasLayer = (load("res://scripts/ui/ModConflictScreen.gd") as GDScript).new() as CanvasLayer
	immediate.name = "ModConflictScreen"
	root.add_child(immediate)
	await _frames(4)
	_check(immediate.visible, "conflict dialog opened without loading is immediately visible")
	_check(_tree_has_text(immediate, "Extra cost for researching 1 year early"), "rendered conflict label uses plain singular words")
	_check(_tree_has_text(immediate, "75% extra cost"), "rendered conflict button uses a readable percentage")
	immediate.call("close_screen")
	await _frames(3)

	var loading: CanvasLayer = CanvasLayer.new()
	loading.name = "D1LoadingScreen"
	loading.add_to_group("loading_screen")
	root.add_child(loading)
	var conflict: CanvasLayer = (load("res://scripts/ui/ModConflictScreen.gd") as GDScript).new() as CanvasLayer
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
	var notice: CanvasLayer = (load("res://scripts/ui/ModsPostLoadNotice.gd") as GDScript).new() as CanvasLayer
	notice.name = "ModsPostLoadNotice"
	root.add_child(notice)
	await _frames(3)
	_check(notice != null and not notice.visible, "post-load notice also waits during loading")
	loading.visible = false
	await _frames(4)
	_check(notice.visible, "post-load notice appears after loading and keeps Review action")
	var review: Button = notice.find_child("ReviewConflicts", true, false) as Button
	_check(review != null, "post-load notice offers Review conflicts")
	if review != null:
		review.pressed.emit()
		await _frames(4)
		var from_notice: CanvasLayer = root.get_node_or_null("ModConflictScreen") as CanvasLayer
		_check(from_notice != null and from_notice.visible, "Review opens the conflict dialog from the notice")
		if from_notice != null:
			from_notice.call("close_screen")
	if is_instance_valid(notice) and not notice.is_queued_for_deletion():
		notice.call("dismiss")
	loading.queue_free()
	_completed_cases += 1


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
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(value, "\t"))
	file.close()


func _install_conflict_fixture() -> void:
	for pair: Array in [["d1_first", 0.75], ["d1_second", 0.9]]:
		var mod_id: String = str(pair[0])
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
	_check(_completed_cases == 3, "both technology cases and the modal case reached their end")
	print("HeadlessRsD1PlayFix1Test: passes=%d failures=%d" % [_passes, _failures])
	print("HeadlessRsD1PlayFix1Test: RESULT=", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)
