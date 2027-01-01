extends SceneTree

## External full-campaign save fixture for RS-D1. This script intentionally uses
## only APIs present on the parent commit: CampaignLoopTestBoot, the real
## TechnologyManager, and SaveLoadManager.

const TAG: String = "GER"
const SLOT: String = "rsd1_main_save"

var _failures: int = 0
var _passes: int = 0


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	OS.set_environment("EOA_AI_RESEARCH", "0")
	call_deferred("_run")


func _check(ok: bool, msg: String) -> void:
	if ok:
		_passes += 1
		print("  [PASS] HeadlessRsD1MainSaveFixture: ", msg)
	else:
		_failures += 1
		print("  [FAIL] HeadlessRsD1MainSaveFixture: ", msg)


func _frames(count: int) -> void:
	for _i: int in count:
		await process_frame


func _node(name: String) -> Node:
	return root.get_node_or_null(name)


func _technology_manager() -> Node:
	return _node("TechnologyManager")


func _active_state(tm: Node) -> Array:
	var states: Dictionary = tm.get("country_state") as Dictionary
	var state: Dictionary = states.get(TAG, {}) as Dictionary
	return state.get("active", []) as Array


func _set_three_slots(tm: Node) -> Dictionary:
	var states: Dictionary = tm.get("country_state") as Dictionary
	var state: Dictionary = states.get(TAG, {}) as Dictionary
	state["research_slots"] = 3
	state["banked_rp"] = 0.0
	state["active"] = []
	states[TAG] = state
	return state


func _available_ids(tm: Node, needed: int) -> Array[String]:
	var ids: Array[String] = []
	var data: Variant = tm.call("get_technology_screen_data", TAG, "all", "", "all", false)
	if data == null or not ("research_entries" in data):
		return ids
	for raw: Variant in data.research_entries:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw as Dictionary
		var tech_id: String = str(row.get("tech_id", ""))
		if str(row.get("status", "")) == "available" and bool(tm.call("can_research", TAG, tech_id)):
			ids.append(tech_id)
			if ids.size() >= needed:
				break
	return ids


func _ensure_three_active(tm: Node) -> bool:
	var state: Dictionary = _set_three_slots(tm)
	var ids: Array[String] = _available_ids(tm, 3)
	if ids.size() < 3:
		return false
	for tech_id: String in ids:
		if not bool(tm.call("start_research", TAG, tech_id)):
			return false
	var active: Array = state.get("active", []) as Array
	if active.size() != 3:
		return false
	for raw: Variant in active:
		if typeof(raw) != TYPE_DICTIONARY:
			return false
		var entry: Dictionary = raw as Dictionary
		entry["progress_days"] = 0.0
		entry["total_days"] = maxf(100.0, 100.0 * float(tm.call("get_daily_rp", TAG)))
	state["banked_rp"] = 0.0
	return true


func _boot_campaign() -> bool:
	var mm: Node = _node("MapManager")
	var sm: Node = _node("SupplyManager")
	var tm: Node = _technology_manager()
	if mm == null or sm == null or tm == null:
		return false
	var boot: GDScript = load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if boot == null or not bool(boot.call("boot", mm, sm, TAG)):
		return false
	var leaders: Node = _node("LeaderManager")
	if leaders != null and leaders.has_method("set_player_country_tag"):
		leaders.call("set_player_country_tag", TAG)
	return _ensure_three_active(tm)


func _read_json(path: String) -> Dictionary:
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed as Dictionary if parsed is Dictionary else {}


func _copy_file(source: String, destination: String) -> bool:
	var input: FileAccess = FileAccess.open(source, FileAccess.READ)
	if input == null:
		return false
	var bytes: PackedByteArray = input.get_buffer(input.get_length())
	input.close()
	DirAccess.make_dir_recursive_absolute(destination.get_base_dir())
	var output: FileAccess = FileAccess.open(destination, FileAccess.WRITE)
	if output == null:
		return false
	output.store_buffer(bytes)
	output.close()
	return true


func _fixture_path() -> String:
	return OS.get_environment("EOA_RSD1_MAIN_SAVE").strip_edges()


func _generate() -> void:
	OS.set_environment("EOA_RESEARCH_SLOTS", "0")
	var tm: Node = _technology_manager()
	_check(_boot_campaign(), "real world_accurate campaign boots with three GER research items")
	if tm == null or _failures > 0:
		return
	tm.call("advance_research", 21.0)
	var active: Array = _active_state(tm)
	var progress_ok: bool = true
	for raw: Variant in active:
		if typeof(raw) != TYPE_DICTIONARY or float((raw as Dictionary).get("progress_days", 0.0)) <= 0.0:
			progress_ok = false
	_check(active.size() == 3 and progress_ok, "three GER items have positive progress after 21 days")
	var destination: String = str(_node("SaveLoadManager").call("get_save_path_global", SLOT))
	var saved: Dictionary = _node("SaveLoadManager").call("save_game_detailed", SLOT)
	_check(bool(saved.get("ok", false)), "real campaign save_game_detailed succeeds")
	_check(not destination.is_empty() and FileAccess.file_exists(destination), "real campaign save exists at %s" % destination)
	var fixture: String = _fixture_path()
	_check(not fixture.is_empty() and _copy_file(destination, fixture), "main save copied to the fixture path")
	print("MAIN_SAVE_GENERATED")
	print("GER active research JSON: ", JSON.stringify(active))


func _expected_text(entry: Dictionary, tm: Node, daily_rp: float) -> String:
	var progress: float = float(entry.get("progress_days", 0.0))
	var total: float = maxf(float(entry.get("total_days", 1.0)), 0.001)
	var progress_pct: float = clampf(progress / total, 0.0, 1.0)
	var pct: int = int(round(progress_pct * 100.0))
	var filled: int = int(round(progress_pct * 6.0))
	var bar: String = ""
	for i: int in range(6):
		bar += "█" if i < filled else "░"
	var eta: float = maxf(total - progress, 0.0) / maxf(daily_rp, 0.001)
	var nodes: Dictionary = tm.get("technology_nodes") as Dictionary
	var node: Dictionary = nodes.get(str(entry.get("tech_id", "")), {}) as Dictionary
	var name: String = str(node.get("name", entry.get("tech_id", "")))
	var prefix: String = "[RAD] " if str(node.get("domain", "")) == "support" else ""
	return "%s%s %s %d%% ~%.0fd" % [prefix, name, bar, pct, eta]


func _assert_screen(screen: Node, expected: Array, tm: Node, label_prefix: String) -> void:
	var label: Label = screen.find_child("ActiveResearchLabel", true, false) as Label
	_check(label != null, "%s TechnologyScreen active label exists" % label_prefix)
	if label == null:
		return
	var daily_rp: float = float(tm.call("get_daily_rp", TAG))
	var text: String = label.text
	for raw: Variant in expected:
		var entry: Dictionary = raw as Dictionary
		var expected_line: String = _expected_text(entry, tm, daily_rp)
		_check(text.contains(expected_line), "%s active label restores %s (actual='%s')" % [label_prefix, expected_line, text])
		var row: PanelContainer = _find_row(screen, str(entry.get("tech_id", "")))
		var bar: ProgressBar = _find_bar(row)
		var expected_value: float = clampf(float(entry.get("progress_days", 0.0)) / maxf(float(entry.get("total_days", 1.0)), 0.001), 0.0, 1.0)
		_check(bar != null and absf(bar.value - expected_value) <= maxf(bar.step, 0.0001) * 0.5 + 0.0001, "%s filled bar matches %s" % [label_prefix, str(entry.get("tech_id", ""))])


func _find_row(screen: Node, tech_id: String) -> PanelContainer:
	var list: Node = screen.find_child("ResearchList", true, false)
	if list == null:
		return null
	for child: Node in list.get_children():
		if child is PanelContainer and str(child.get_meta("eoa_tech_id", "")) == tech_id:
			return child as PanelContainer
	return null


func _find_bar(node: Node) -> ProgressBar:
	if node == null:
		return null
	if node is ProgressBar:
		return node as ProgressBar
	for child: Node in node.get_children():
		var found: ProgressBar = _find_bar(child)
		if found != null:
			return found
	return null


func _load_fixture() -> void:
	var source: String = _fixture_path()
	_check(not source.is_empty(), "EOA_RSD1_MAIN_SAVE is supplied")
	if source.is_empty():
		return
	var source_blob: Dictionary = _read_json(source)
	var source_technology: Dictionary = source_blob.get("technology", {}) as Dictionary
	var source_states: Dictionary = source_technology.get("country_state", {}) as Dictionary
	var source_ger: Dictionary = source_states.get(TAG, {}) as Dictionary
	var expected: Array = source_ger.get("active", []) as Array
	_check(expected.size() == 3, "saved JSON independently contains three GER active items")
	var tm: Node = _technology_manager()
	_check(_boot_campaign(), "fresh real campaign boots for fixture load")
	if tm == null or _failures > 0:
		return
	for raw: Variant in _active_state(tm):
		if typeof(raw) == TYPE_DICTIONARY:
			(raw as Dictionary)["progress_days"] = 0.0
	var tech_scene: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene
	var open_screen: Node = tech_scene.instantiate()
	open_screen.set("country_tag", TAG)
	root.add_child(open_screen)
	await _frames(8)
	var destination: String = str(_node("SaveLoadManager").call("get_save_path_global", SLOT))
	var before_label: Label = open_screen.find_child("ActiveResearchLabel", true, false) as Label
	_check(before_label != null and before_label.text.contains("░░░░░░ 0%"), "already-open screen shows zero progress before loading")
	_check(_copy_file(source, destination), "external save copied to the real user save slot")
	var load_result: Dictionary = _node("SaveLoadManager").call("load_game_detailed", SLOT)
	_check(bool(load_result.get("ok", false)), "load_game_detailed restores the external full save")
	await _frames(8)
	var restored: Array = _active_state(tm)
	_check(restored.size() == expected.size(), "restored GER active item count equals saved JSON")
	for i: int in mini(restored.size(), expected.size()):
		var restored_entry: Dictionary = restored[i] as Dictionary
		var expected_entry: Dictionary = expected[i] as Dictionary
		_check(str(restored_entry.get("tech_id", "")) == str(expected_entry.get("tech_id", "")), "restored tech id %d equals saved JSON" % i)
		_check(is_equal_approx(float(restored_entry.get("progress_days", 0.0)), float(expected_entry.get("progress_days", 0.0))), "restored progress %d equals saved JSON" % i)
	_assert_screen(open_screen, expected, tm, "already-open")
	open_screen.queue_free()
	await _frames(2)
	var fresh_screen: Node = tech_scene.instantiate()
	fresh_screen.set("country_tag", TAG)
	root.add_child(fresh_screen)
	await _frames(8)
	_assert_screen(fresh_screen, expected, tm, "fresh")
	fresh_screen.queue_free()


func _run() -> void:
	var op: String = OS.get_environment("EOA_RSD1_SAVE_OP").strip_edges().to_lower()
	if op == "generate":
		await _generate()
	elif op == "load":
		await _load_fixture()
	else:
		_check(false, "EOA_RSD1_SAVE_OP must be generate or load")
	print("HeadlessRsD1MainSaveFixture: passes=%d failures=%d" % [_passes, _failures])
	print("HeadlessRsD1MainSaveFixture: RESULT=", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)
