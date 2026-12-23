extends SceneTree
## Headless regression test for P0 #20 (Tech screen double-click crash) + P1 #25 (readable labels).
## Usage:
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessTechDoubleClick1Test.gd

var _failures: int = 0

func _init() -> void:
	call_deferred("_go")

func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessTechDoubleClick1Test: ", msg)

func _pass(msg: String) -> void:
	print("  [PASS] HeadlessTechDoubleClick1Test: ", msg)

func _go() -> void:
	# 1) Static label formatting checks (P1 #25)
	var tech_script: Script = load("res://scripts/ui/TechnologyScreen.gd")
	if tech_script == null:
		_fail("could not load TechnologyScreen.gd")
		_finish()
		return
	var fmt_cases := {
		"military_aviation_industry_1911": "Military Aviation Industry (1911)",
		"usa_fighter_1918": "USA Fighter (1918)",
		"air_equipment · pre_war": "Air Equipment · Pre-War",
	}
	for raw_k in fmt_cases.keys():
		var got := str(tech_script.call("_format_tech_label", str(raw_k)))
		if got.contains("_") or got.is_empty():
			_fail("label still raw snake_case for %s -> %s" % [raw_k, got])
		else:
			_pass("formatted %s -> %s" % [raw_k, got])

	# 2) Instantiate TechnologyScreen for GER and fire rapid double-click on a research row
	var ps: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn")
	if ps == null:
		_fail("could not load TechnologyScreen.tscn")
		_finish()
		return
	var screen: Control = ps.instantiate() as Control
	if screen == null:
		_fail("failed to instantiate TechnologyScreen")
		_finish()
		return
	screen.set("country_tag", "GER")
	root.add_child(screen)
	await process_frame
	await process_frame

	var research_list: VBoxContainer = screen.get("research_list") as VBoxContainer
	if research_list == null or research_list.get_child_count() == 0:
		_fail("TechnologyScreen research_list empty for GER")
		screen.queue_free()
		await process_frame
		_finish()
		return

	# Prefer an air/plane row if present, else first PanelContainer row
	var target_panel: PanelContainer = null
	for child in research_list.get_children():
		if child is PanelContainer:
			if target_panel == null:
				target_panel = child as PanelContainer
			var txt := ""
			for desc in child.find_children("*", "Label", true, false):
				txt += " " + str((desc as Label).text).to_lower()
			if txt.contains("air") or txt.contains("fighter") or txt.contains("aviation") or txt.contains("bomber"):
				target_panel = child as PanelContainer
				break

	if target_panel == null:
		_fail("no PanelContainer research row found")
		screen.queue_free()
		await process_frame
		_finish()
		return

	# Simulate rapid double-click (2 pressed events in same frame, plus double_click=true)
	var ev1 := InputEventMouseButton.new()
	ev1.button_index = MOUSE_BUTTON_LEFT
	ev1.pressed = true
	ev1.double_click = false
	target_panel.gui_input.emit(ev1)

	var ev2 := InputEventMouseButton.new()
	ev2.button_index = MOUSE_BUTTON_LEFT
	ev2.pressed = true
	ev2.double_click = true
	if is_instance_valid(target_panel):
		target_panel.gui_input.emit(ev2)

	# Pump frames so deferred refresh completes cleanly
	await process_frame
	await process_frame
	await process_frame

	if not is_instance_valid(screen):
		_fail("screen became invalid after double-click")
	else:
		var sel := str(screen.get("_selected_tech_id"))
		if sel.is_empty():
			_fail("selected tech id empty after double-click")
		else:
			_pass("double-click handled cleanly without freeing during signal (selected=%s)" % sel)
		screen.queue_free()
		await process_frame

	_finish()

func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessTechDoubleClick1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessTechDoubleClick1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)
