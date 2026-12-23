extends SceneTree

## PROV-CONSTRUCT-1: Province Info construction rows, port coastal gate,
## scrollbar guard consume, NEXT-chip hint layout.
## Does not load WorldMap / 3520 polygons.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessProvinceConstruction1Test.gd

var _failures: int = 0


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	_run()
	var ok := _failures == 0
	print("HeadlessProvinceConstruction1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessProvinceConstruction1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessProvinceConstruction1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessProvinceConstruction1Test: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var txt := f.get_as_text()
	f.close()
	return txt


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 800))
	if root != null:
		root.size = Vector2i(1280, 800)
	_test_source_needles()
	_test_construction_rows()
	_test_scroll_guard()
	_test_hint_layout()


func _test_source_needles() -> void:
	var ssm := _read("res://scripts/map/SpecialSiteManager.gd")
	if "ProvinceConstructionDomain.can_build_port_here" not in ssm:
		_fail("SpecialSiteManager still requires an existing port to list ports")
	else:
		_pass("SpecialSiteManager uses coastal port gate")
	if not ResourceLoader.exists("res://scripts/ui/ProvinceConstructionPanel.gd"):
		_fail("ProvinceConstructionPanel.gd missing")
	else:
		_pass("ProvinceConstructionPanel.gd present")
	if not ResourceLoader.exists("res://scripts/ui/ProvinceInfoScrollGuard.gd"):
		_fail("ProvinceInfoScrollGuard.gd missing")
	else:
		_pass("ProvinceInfoScrollGuard.gd present")
	var guard_src := _read("res://scripts/ui/ProvinceInfoScrollGuard.gd")
	if "MOUSE_FILTER_STOP" not in guard_src:
		_fail("scroll guard does not STOP mouse")
	else:
		_pass("scroll guard STOP mouse")
	var forbidden := _read("res://scripts/map/MapRenderer.gd")
	if forbidden.is_empty():
		_fail("MapRenderer.gd missing (unexpected)")
	var panel_src := _read("res://scripts/ui/ProvinceConstructionPanel.gd")
	var domain_src := _read("res://scripts/map/ProvinceConstructionDomain.gd")
	for needle in ["Infrastructure", "Airfield", "Factory", "Port"]:
		if needle not in panel_src and needle not in domain_src:
			_fail("construction UI missing " + needle)
			return
	_pass("construction rows cover infra / airfield / factory / port")


func _make_province() -> Object:
	var scr: GDScript = load("res://scripts/data/Province.gd") as GDScript
	if scr == null:
		return null
	return scr.new()


func _fill_province(p: Object, pid: int, pname: String, owner: String, domain_name: String) -> void:
	if p == null:
		return
	p.set("id", pid)
	p.set("name", pname)
	p.set("is_sea", false)
	p.set("domain", domain_name)
	p.set("has_port", false)
	p.set("owner_tag", owner)
	p.set("controller_tag", owner)
	p.set("infrastructure", 4)


func _test_construction_rows() -> void:
	var domain: GDScript = load("res://scripts/map/ProvinceConstructionDomain.gd") as GDScript
	if domain == null:
		_fail("ProvinceConstructionDomain failed to load")
		return
	var coastal: Object = _make_province()
	var inland: Object = _make_province()
	if coastal == null or inland == null:
		_fail("could not instantiate Province resource")
		return
	_fill_province(coastal, 42, "Test Harbor", "GER", "coastal_land")
	_fill_province(inland, 43, "Test Inland", "GER", "land")
	if not bool(domain.call("can_build_port_here", coastal)):
		_fail("coastal_land province cannot start a port")
	else:
		_pass("coastal_land can start a port")
	if bool(domain.call("can_build_port_here", inland)):
		_fail("inland province was offered a port")
	else:
		_pass("inland province cannot start a port")
	if str(domain.call("next_port_id", coastal)) != "port_tier_2":
		_fail("next coastal port id is not port_tier_2")
	else:
		_pass("next coastal port is port_tier_2")
	if str(domain.call("next_airfield_id", coastal)) != "airfield_tier_1":
		_fail("next airfield id is not airfield_tier_1")
	else:
		_pass("next airfield is airfield_tier_1")
	if str(domain.call("next_factory_id", coastal)) != "factory_tier_1":
		_fail("next factory id is not factory_tier_1")
	else:
		_pass("next factory is factory_tier_1")
	var rows: Array = domain.call("build_rows", coastal, "GER")
	if rows.size() != 4:
		_fail("build_rows returned %d rows, expected 4" % rows.size())
		return
	var kinds: PackedStringArray = PackedStringArray()
	for row in rows:
		if row is Dictionary:
			kinds.append(str((row as Dictionary).get("kind", "")))
	if "infrastructure" not in kinds or "airfield" not in kinds or "factory" not in kinds or "port" not in kinds:
		_fail("build_rows kinds=%s" % ",".join(kinds))
	else:
		_pass("build_rows emits infra/airfield/factory/port")
	var foreign: Object = _make_province()
	if foreign == null:
		_fail("could not instantiate foreign Province")
		return
	_fill_province(foreign, 44, "Foreign", "FRA", "coastal_land")
	var foreign_rows: Array = domain.call("build_rows", foreign, "GER")
	var any_enabled := false
	for row in foreign_rows:
		if row is Dictionary and bool((row as Dictionary).get("enabled", false)):
			any_enabled = true
	if any_enabled:
		_fail("foreign province offered enabled construction")
	else:
		_pass("foreign province construction stays disabled")


func _test_scroll_guard() -> void:
	var panel := Panel.new()
	panel.name = "InfoPanel"
	panel.position = Vector2(800, 80)
	panel.size = Vector2(420, 480)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.name = "InfoScroll"
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(scroll)
	var guard_scr: GDScript = load("res://scripts/ui/ProvinceInfoScrollGuard.gd") as GDScript
	if guard_scr == null:
		_fail("ProvinceInfoScrollGuard failed to load")
		panel.queue_free()
		return
	var guard: Control = guard_scr.new()
	guard.name = "ProvinceInfoScrollGuardView"
	root.add_child(guard)
	if guard.has_method("bind_panel"):
		guard.call("bind_panel", panel)
	if guard.mouse_filter != Control.MOUSE_FILTER_STOP:
		_fail("scroll guard mouse_filter is not STOP")
	else:
		_pass("scroll guard mouse_filter STOP")
	if not str(guard.name).ends_with("View"):
		_fail("scroll guard name must end with View for MapRenderer hover walk")
	else:
		_pass("scroll guard name ends with View")
	panel.queue_free()
	guard.queue_free()


func _test_hint_layout() -> void:
	var layout: GDScript = load("res://scripts/ui/HudHintLayout.gd") as GDScript
	if layout == null:
		_fail("HudHintLayout failed to load")
		return
	var pill := Panel.new()
	pill.name = "MapModeToolbar"
	pill.position = Vector2(12, 44)
	pill.size = Vector2(148, 28)
	pill.visible = true
	root.add_child(pill)
	var tip := PanelContainer.new()
	tip.name = "FirstSessionTipStrip"
	tip.position = Vector2(220, 58)
	tip.size = Vector2(840, 38)
	tip.visible = true
	root.add_child(tip)
	var chip := Button.new()
	chip.name = "PlayNextHookChip"
	chip.position = Vector2(18, 52)
	chip.size = Vector2(420, 28)
	chip.visible = true
	root.add_child(chip)
	layout.call("apply_to_chip", chip)
	if chip.position.y + 0.5 < 100.0:
		_fail("NEXT chip still at y=%.1f under Map: Political / Select a unit" % chip.position.y)
	else:
		_pass("NEXT chip moved below Map: Political / Select a unit (y=%.1f)" % chip.position.y)
	var chip_box := Rect2(chip.position, chip.size)
	var pill_box := Rect2(pill.position, pill.size)
	var tip_box := Rect2(tip.position, tip.size)
	if chip_box.intersects(pill_box) or chip_box.intersects(tip_box):
		_fail("NEXT chip still intersects Map: Political or Select a unit banner")
	else:
		_pass("NEXT chip does not intersect Map: Political or Select a unit")
	chip.queue_free()
	pill.queue_free()
	tip.queue_free()
