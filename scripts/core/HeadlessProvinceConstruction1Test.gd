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
	await _run()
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
	_test_queued_vs_busy()
	await _test_scroll_guard()
	await _test_hint_layout()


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
	if "consumes_screen_point" not in guard_src or "ProvinceInfoBottomPad" not in guard_src:
		_fail("scroll guard missing panel consume or bottom pad")
	else:
		_pass("scroll guard consumes panel/bar and pads last row")
	var hint_src := _read("res://scripts/ui/HudHintLayout.gd")
	if "FirstSessionTipStrip" not in hint_src or "MarchSelectHint" not in hint_src:
		_fail("HudHintLayout does not place the cyan tip strip vs Map: Political / selection banner")
	else:
		_pass("HudHintLayout places FirstSessionTipStrip")
	var domain_busy := _read("res://scripts/map/ProvinceConstructionDomain.gd")
	if '"Busy"' not in domain_busy or "_slot_button_text" not in domain_busy:
		_fail("construction domain missing Queued vs Busy")
	else:
		_pass("construction domain distinguishes Queued vs Busy")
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


func _test_queued_vs_busy() -> void:
	var domain: GDScript = load("res://scripts/map/ProvinceConstructionDomain.gd") as GDScript
	if domain == null:
		_fail("ProvinceConstructionDomain failed to load for Queued vs Busy")
		return
	var coastal: Object = _make_province()
	if coastal == null:
		_fail("could not instantiate Province for Queued vs Busy")
		return
	_fill_province(coastal, 42, "Roma", "GER", "coastal_land")
	var air_status := {
		"active": true,
		"axis": "special_site",
		"progress": 12,
		"eta_days": 40,
		"modifiers": {"special_site_id": "airfield_tier_1"},
	}
	var rows: Array = domain.call("build_rows", coastal, "GER", air_status)
	var by_kind: Dictionary = {}
	for row in rows:
		if row is Dictionary:
			by_kind[str((row as Dictionary).get("kind", ""))] = row
	var air_btn := str((by_kind.get("airfield", {}) as Dictionary).get("button_text", ""))
	var infra_btn := str((by_kind.get("infrastructure", {}) as Dictionary).get("button_text", ""))
	var fact_btn := str((by_kind.get("factory", {}) as Dictionary).get("button_text", ""))
	var port_btn := str((by_kind.get("port", {}) as Dictionary).get("button_text", ""))
	if air_btn != "Queued":
		_fail("queued Airfield row button_text=%s expected Queued" % air_btn)
	else:
		_pass("queued Airfield row shows Queued")
	if infra_btn != "Busy" or fact_btn != "Busy" or port_btn != "Busy":
		_fail("blocked rows not Busy (infra=%s factory=%s port=%s)" % [infra_btn, fact_btn, port_btn])
	else:
		_pass("other construction rows show Busy while Airfield is queued")
	var queued_count := 0
	for row in rows:
		if row is Dictionary and str((row as Dictionary).get("button_text", "")) == "Queued":
			queued_count += 1
	if queued_count != 1:
		_fail("expected exactly one Queued row, got %d" % queued_count)
	else:
		_pass("exactly one Queued row when a project is active")
	var infra_status := {
		"active": true,
		"axis": "infrastructure",
		"progress": 40,
		"eta_days": 12,
		"modifiers": {},
	}
	var infra_rows: Array = domain.call("build_rows", coastal, "GER", infra_status)
	var infra_q := ""
	var site_busy := 0
	for row in infra_rows:
		if not (row is Dictionary):
			continue
		var d: Dictionary = row
		if str(d.get("kind", "")) == "infrastructure":
			infra_q = str(d.get("button_text", ""))
		elif str(d.get("button_text", "")) == "Busy":
			site_busy += 1
	if infra_q != "Queued":
		_fail("queued Infrastructure row button_text=%s expected Queued" % infra_q)
	elif site_busy != 3:
		_fail("expected 3 Busy site rows during infra queue, got %d" % site_busy)
	else:
		_pass("Infrastructure Queued; site rows Busy")


func _test_scroll_guard() -> void:
	var panel := Panel.new()
	panel.name = "InfoPanel"
	panel.position = Vector2(800, 80)
	panel.size = Vector2(420, 480)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.clip_contents = true
	root.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.name = "InfoScroll"
	scroll.position = Vector2(18, 40)
	scroll.size = Vector2(386, 428)
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	panel.add_child(scroll)
	var margin := MarginContainer.new()
	margin.name = "InfoContentMargin"
	margin.add_theme_constant_override("margin_bottom", 6)
	scroll.add_child(margin)
	var content := VBoxContainer.new()
	content.name = "InfoContent"
	margin.add_child(content)
	var tall := Control.new()
	tall.custom_minimum_size = Vector2(200, 900)
	content.add_child(tall)
	var last := Label.new()
	last.name = "IcelandAirStation"
	last.text = "Iceland Air Station"
	last.custom_minimum_size = Vector2(200, 22)
	content.add_child(last)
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
	await process_frame
	await process_frame
	if guard.mouse_filter != Control.MOUSE_FILTER_STOP:
		_fail("scroll guard mouse_filter is not STOP")
	else:
		_pass("scroll guard mouse_filter STOP")
	if not str(guard.name).ends_with("View"):
		_fail("scroll guard name must end with View for MapRenderer hover walk")
	else:
		_pass("scroll guard name ends with View")
	var bar := scroll.get_v_scroll_bar()
	var bar_rect := Rect2()
	if bar != null:
		bar_rect = bar.get_global_rect()
	var bar_pt := Vector2(panel.position.x + panel.size.x - 24.0, panel.position.y + 120.0)
	if bar_rect.size.x > 1.0:
		bar_pt = bar_rect.get_center()
	var body_pt := panel.position + Vector2(40, 80)
	if guard.has_method("consumes_screen_point"):
		if not bool(guard.call("consumes_screen_point", bar_pt)):
			_fail("scroll guard does not consume native VScrollBar point %s" % str(bar_pt))
		else:
			_pass("scroll guard consumes native VScrollBar")
		if not bool(guard.call("consumes_screen_point", body_pt)):
			_fail("scroll guard does not consume InfoPanel body")
		else:
			_pass("scroll guard consumes InfoPanel body")
	else:
		_fail("consumes_screen_point missing")
	var pad := content.get_node_or_null("ProvinceInfoBottomPad") as Control
	if pad == null or pad.custom_minimum_size.y < 28.0:
		_fail("InfoContent missing bottom pad for last special-project row")
	else:
		_pass("InfoContent bottom pad keeps last special-project row visible")
	panel.queue_free()
	guard.queue_free()


func _test_hint_layout() -> void:
	var layout: GDScript = load("res://scripts/ui/HudHintLayout.gd") as GDScript
	if layout == null:
		_fail("HudHintLayout failed to load")
		return
	var host := Control.new()
	host.name = "HintLayoutHost"
	host.size = Vector2(1280, 800)
	root.add_child(host)
	var pill := Panel.new()
	pill.name = "MapModeToolbar"
	pill.position = Vector2(12, 44)
	pill.size = Vector2(148, 28)
	pill.visible = true
	host.add_child(pill)
	var march := Label.new()
	march.name = "MarchSelectHint"
	march.text = "Selected — click own land to March..."
	march.position = Vector2(18, 84)
	march.size = Vector2(520, 22)
	march.visible = true
	host.add_child(march)
	var tip := PanelContainer.new()
	tip.name = "FirstSessionTipStrip"
	tip.position = Vector2(220, 58)
	tip.size = Vector2(840, 38)
	tip.visible = true
	host.add_child(tip)
	var chip := Button.new()
	chip.name = "PlayNextHookChip"
	chip.position = Vector2(18, 52)
	chip.size = Vector2(420, 28)
	chip.visible = true
	host.add_child(chip)
	await process_frame
	layout.call("apply_in_tree", self)
	await process_frame
	_assert_tip_clear_of_hud(tip, pill, march, null, "without tutorial card")
	var card := PanelContainer.new()
	card.name = "TutorialCard"
	card.position = Vector2(876, 96)
	card.custom_minimum_size = Vector2(380, 200)
	card.size = Vector2(380, 200)
	card.visible = true
	host.add_child(card)
	tip.position = Vector2(220, 58)
	tip.size = Vector2(840, 38)
	await process_frame
	layout.call("apply_in_tree", self)
	await process_frame
	_assert_tip_clear_of_hud(tip, pill, march, card, "with tutorial card")
	var chip_box := chip.get_global_rect()
	if chip_box.intersects(pill.get_global_rect().grow(1.0)) or chip_box.intersects(tip.get_global_rect().grow(1.0)):
		_fail("NEXT chip still intersects Map: Political or cyan tip strip")
	else:
		_pass("NEXT chip does not intersect Map: Political or cyan tip strip")
	host.queue_free()


func _assert_tip_clear_of_hud(tip: Control, pill: Control, march: Control, card: Control, label: String) -> void:
	if tip == null:
		_fail("FirstSessionTipStrip missing (%s)" % label)
		return
	var tip_box := tip.get_global_rect()
	if tip_box.size.x < 4.0 or tip_box.size.y < 4.0:
		_fail("cyan tip strip empty rect (%s)" % label)
		return
	if pill != null and tip_box.intersects(pill.get_global_rect().grow(1.0)):
		_fail("cyan tip strip overlaps Map: Political (%s) tip=%s pill=%s" % [label, str(tip_box), str(pill.get_global_rect())])
	else:
		_pass("cyan tip strip clear of Map: Political (%s)" % label)
	if march != null and tip_box.intersects(march.get_global_rect().grow(1.0)):
		_fail("cyan tip strip overlaps selection banner (%s) tip=%s banner=%s" % [label, str(tip_box), str(march.get_global_rect())])
	else:
		_pass("cyan tip strip clear of selection banner (%s)" % label)
	if card != null and card.visible and tip_box.intersects(card.get_global_rect().grow(1.0)):
		_fail("cyan tip strip overlaps tutorial card (%s) tip=%s card=%s" % [label, str(tip_box), str(card.get_global_rect())])
	elif card != null:
		_pass("cyan tip strip clear of tutorial card (%s)" % label)
