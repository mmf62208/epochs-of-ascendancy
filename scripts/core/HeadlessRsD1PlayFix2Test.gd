extends SceneTree

## RS-D1 play-fix 2: a real conflict-modal pick must invalidate the cached
## research rules used by campaign initialization and subsequent gameplay.
## Scripts with autoload dependencies are loaded/called dynamically because a
## -s script is compiled before project autoloads are available.

const RULES_PATH: String = "res://data/technology/research_rules.json"
const FIRST_ID: String = "rsd1_first"
const SECOND_ID: String = "rsd1_second"
const FIRST_VALUE: float = 0.75
const SECOND_VALUE: float = 0.9
var _passes: int = 0
var _failures: int = 0
var _completed_cases: int = 0
var _old_switch: String = ""
var _old_switch_present: bool = false


func _init() -> void:
	_old_switch_present = OS.has_environment("EOA_RESEARCH_SLOTS")
	_old_switch = OS.get_environment("EOA_RESEARCH_SLOTS")
	OS.set_environment("EOA_RESEARCH_SLOTS", "1")
	call_deferred("_run")


func _check(ok: bool, msg: String) -> void:
	if ok:
		_passes += 1
		print("  [PASS] HeadlessRsD1PlayFix2Test: ", msg)
	else:
		_failures += 1
		print("  [FAIL] HeadlessRsD1PlayFix2Test: ", msg)


func _frames(count: int) -> void:
	for _i: int in range(count):
		await process_frame


func _write_json(path: String, value: Variant) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_check(false, "fixture opened for writing: %s" % path)
		return
	file.store_string(JSON.stringify(value, "\t"))
	file.close()


func _install_fixture() -> void:
	for pair: Array in [[FIRST_ID, FIRST_VALUE], [SECOND_ID, SECOND_VALUE]]:
		var mod_id: String = str(pair[0])
		_write_json("user://mods/%s/mod.json" % mod_id, {"id": mod_id, "name": mod_id, "version": "1.0.0"})
		_write_json("user://mods/%s/data/technology/research_rules.json" % mod_id, {"early": {"extra_cost_by_year": {"1": float(pair[1])}}})
	_write_json("user://mods/load_order.json", {"mods": [
		{"id": FIRST_ID, "enabled": true},
		{"id": SECOND_ID, "enabled": true},
	]})
	var mm: GDScript = load("res://scripts/mods/ModManager.gd") as GDScript
	var loader: GDScript = load("res://scripts/core/JsonDataLoader.gd") as GDScript
	mm.call("reset_for_test")
	loader.call("reset_fast_path")
	loader.call("load_dict", RULES_PATH, false)
	mm.call("ensure_scanned")


func _research_script() -> GDScript:
	return load("res://scripts/technology/ResearchRules.gd") as GDScript


func _rules_value() -> float:
	var research: GDScript = _research_script()
	var rules: Dictionary = research.call("rules") as Dictionary
	var early: Dictionary = rules.get("early", {}) as Dictionary
	var bands: Dictionary = early.get("extra_cost_by_year", {}) as Dictionary
	return float(bands.get("1", -1.0))


func _node_cost() -> float:
	var research: GDScript = _research_script()
	return float(research.call("early_extra_cost", {"research": {}}, 1))


func _find_button(node: Node, text: String) -> Button:
	if node is Button and str((node as Button).text).contains(text):
		return node as Button
	for child: Node in node.get_children():
		var found: Button = _find_button(child, text)
		if found != null:
			return found
	return null


func _open_dialog() -> CanvasLayer:
	var screen_script: GDScript = load("res://scripts/ui/ModConflictScreen.gd") as GDScript
	var screen: CanvasLayer = screen_script.new() as CanvasLayer
	screen.name = "ModConflictScreen"
	root.add_child(screen)
	return screen


func _campaign_begin_path() -> void:
	# MainMenu._on_living_nation_pressed (the Begin button handler) delegates to
	# this headless-safe static initializer. Calling the same initializer avoids
	# constructing the graphical MainMenu while still exercising campaign boot.
	var main_menu: GDScript = load("res://scripts/ui/MainMenu.gd") as GDScript
	var result: Dictionary = main_menu.call("apply_living_campaign_pick", "GER", 1936) as Dictionary
	_check(bool(result.get("ok", false)) and bool(result.get("applied", false)), "campaign Begin initializer applies GER 1936")


func _pick_and_check(screen: CanvasLayer, mod_id: String, expected: float) -> void:
	var button: Button = _find_button(screen, mod_id)
	_check(button != null, "real conflict dialog exposes %s button" % mod_id)
	if button == null:
		return
	button.pressed.emit()
	await _frames(3)
	var mm: GDScript = load("res://scripts/mods/ModManager.gd") as GDScript
	var choices: Dictionary = mm.call("conflict_choices") as Dictionary
	_check(str(choices.get("res://data/technology/research_rules.json||early.extra_cost_by_year.1", "")) == mod_id, "conflict record changes to %s" % mod_id)
	_check(absf(_rules_value() - expected) < 0.0001, "ResearchRules.rules() uses %s after the modal pick" % mod_id)
	_check(absf(_node_cost() - expected) < 0.0001, "ResearchRules.early_extra_cost() uses %s after the modal pick" % mod_id)


func _run_case() -> void:
	_install_fixture()
	var mm: GDScript = load("res://scripts/mods/ModManager.gd") as GDScript
	var initial: Array = mm.call("get_conflicts") as Array
	_check(not initial.is_empty(), "fixture creates a real research conflict")
	_check(str((initial[0] as Dictionary).get("winner", "")) == FIRST_ID, "default first-mod-wins winner is preserved")
	_check(absf(_rules_value() - FIRST_VALUE) < 0.0001, "ResearchRules cache is primed with first mod")

	var screen: CanvasLayer = _open_dialog()
	await _frames(4)
	_check(screen.visible, "real conflict dialog opens")
	await _pick_and_check(screen, SECOND_ID, SECOND_VALUE)
	_campaign_begin_path()
	_check(absf(_rules_value() - SECOND_VALUE) < 0.0001, "campaign start keeps the chosen second-mod value")
	_check(absf(_node_cost() - SECOND_VALUE) < 0.0001, "campaign research cost keeps the chosen second-mod value")

	# The refreshed dialog is still the real UI path; pick the original winner
	# back without resetting either cache between the pick and these assertions.
	await _pick_and_check(screen, FIRST_ID, FIRST_VALUE)
	_check(absf(_rules_value() - FIRST_VALUE) < 0.0001, "switching back rebuilds ResearchRules with the first mod")
	_check(absf(_node_cost() - FIRST_VALUE) < 0.0001, "switching back rebuilds early_extra_cost with the first mod")
	screen.call("close_screen")
	await _frames(2)
	_completed_cases += 1


func _restore_environment() -> void:
	if _old_switch_present:
		OS.set_environment("EOA_RESEARCH_SLOTS", _old_switch)
	else:
		OS.unset_environment("EOA_RESEARCH_SLOTS")


func _run() -> void:
	await _run_case()
	_check(_completed_cases == 1, "the campaign conflict case reached its end")
	_restore_environment()
	_write_json("user://mods/load_order.json", {"mods": []})
	print("HeadlessRsD1PlayFix2Test: passes=%d failures=%d" % [_passes, _failures])
	print("HeadlessRsD1PlayFix2Test: RESULT=", "PASS" if _failures == 0 else "FAIL")
	quit(0 if _failures == 0 else 1)
