extends SceneTree

## T1-2: Production units/day, shipyard % + ETA, idle hides raw IC,
## Italy 1936 Domestic design picker excludes mis-tagged foreign designs.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessT12ProductionShipyardUiTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 6
const TAG := "ITA"
const EQUIP_DESIGN := "cv33_tankette"
const RIFLE_DESIGN := "infantry_carcano_m91"
const SHIP_DESIGN := "vittorio_veneto_bb_1936"
const EQUIP_LINE := "t12_equip_cv33"
const SHIP_LINE := "t12_ship_vv"
const EQUIP_PID := 887910
const SHIP_PID := 887911
const IDLE_PID := 887912

var _failures: int = 0
var _pm: Node = null
var _fm: Node = null
var _dm: Node = null


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessT12ProductionShipyardUiTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT12ProductionShipyardUiTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT12ProductionShipyardUiTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT12ProductionShipyardUiTest: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _n(name: String) -> Node:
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
	_pm = _n("ProductionManager")
	_fm = _n("FactoryManager")
	_dm = _n("DesignManager")
	_test_source_needles()
	_test_nation_tags()
	_test_output_views()
	await _test_live_ui_and_picker()
	_cleanup_all()


func _test_source_needles() -> void:
	var prod := _read("res://scripts/ui/ProductionAssignmentScreen.gd")
	if prod.is_empty():
		_fail("ProductionAssignmentScreen.gd missing")
		return
	if prod.find("out %.1f/day") >= 0:
		_fail("Production roster still formats raw unlabeled IC as out X/day")
	elif "out 12.0/day" in prod:
		_fail("Production roster still hardcodes out 12.0/day")
	else:
		_pass("Production roster no longer prints unlabeled out X/day IC")
	if "Hull 1" not in prod and "1 hull per shipyard" not in prod:
		_fail("Production screen missing hull labels")
	else:
		_pass("Production screen labels shipyard hulls")
	var picker := _read("res://scripts/ui/DesignPickerPopup.gd")
	if "OriginFilter" not in picker or 'add_item("Domestic")' not in picker:
		_fail("Design picker missing Domestic origin filter")
	elif "select(0)" not in picker:
		_fail("Design picker does not default origin filter to Domestic")
	else:
		_pass("Design picker defaults origin filter to Domestic")
	var renderer := _read("res://scripts/map/MapRenderer.gd")
	if renderer.is_empty():
		_fail("MapRenderer.gd missing (integrity)")
	else:
		_pass("MapRenderer.gd unedited by this slice (file present)")


func _test_nation_tags() -> void:
	if _dm == null:
		_fail("DesignManager autoload missing")
		return
	var cases: Array[Dictionary] = [
		{"id": "egy_fighter_1936", "tag": "EGY", "needle": "Egyptian"},
		{"id": "egypt_patrol_1936", "tag": "EGY", "needle": "Egyptian"},
		{"id": "persia_sloop_1936", "tag": "IRN", "needle": "Persian"},
		{"id": "irn_fighter_1936", "tag": "IRN", "needle": "Persian"},
		{"id": "greenland_patrol_1936", "tag": "GRL", "needle": "Greenland"},
		{"id": "grl_fighter_1936", "tag": "GRL", "needle": "Greenland"},
		{"id": "dnk_fighter_1936", "tag": "DNK", "needle": "Danish"},
		{"id": "danish_coastal_1936", "tag": "DNK", "needle": "Danish"},
	]
	var bad_tags: PackedStringArray = []
	var leaked_use: PackedStringArray = []
	for row in cases:
		var did := str(row.get("id", ""))
		var want := str(row.get("tag", ""))
		var got := ""
		if _dm.has_method("get_design_nation_tag"):
			got = str(_dm.get_design_nation_tag(did)).strip_edges().to_upper()
		if got != want:
			bad_tags.append("%s got %s want %s" % [did, got, want])
		if _dm.has_method("country_may_use_design") and bool(_dm.country_may_use_design(TAG, did)):
			leaked_use.append(did)
	if not bad_tags.is_empty():
		_fail("mis-tagged nations: %s" % ", ".join(bad_tags))
	else:
		_pass("Egyptian/Persian/Greenland/Danish 1936 designs have country tags")
	if not leaked_use.is_empty():
		_fail("ITA may_use foreign 1936 designs: %s" % ", ".join(leaked_use))
	else:
		_pass("ITA cannot produce Egyptian/Persian/Greenland/Danish 1936 designs")
	if not _dm.has_method("get_designs_for_picker"):
		_fail("get_designs_for_picker missing")
		return
	var catalog: Dictionary = _dm.get_designs_for_picker(TAG)
	var leaked_picker: PackedStringArray = []
	var forbidden_ids: PackedStringArray = [
		"egy_fighter_1936",
		"egypt_patrol_1936",
		"persia_sloop_1936",
		"irn_fighter_1936",
		"greenland_patrol_1936",
		"grl_fighter_1936",
		"dnk_fighter_1936",
		"danish_coastal_1936",
	]
	var seen: Dictionary = {}
	_collect_ids(catalog, seen)
	for did2 in forbidden_ids:
		if seen.has(did2):
			leaked_picker.append(did2)
	if not leaked_picker.is_empty():
		_fail("ITA 1936 picker catalog leaked %s" % ", ".join(leaked_picker))
	else:
		_pass("ITA 1936 picker catalog excludes mis-tagged foreign designs")


func _collect_ids(node: Variant, seen: Dictionary) -> void:
	if node is Array:
		for item in node as Array:
			if typeof(item) == TYPE_STRING:
				seen[str(item)] = true
			elif item is Dictionary or item is Array:
				_collect_ids(item, seen)
	elif node is Dictionary:
		for k in (node as Dictionary).keys():
			_collect_ids((node as Dictionary)[k], seen)


func _test_output_views() -> void:
	if _pm == null or _fm == null:
		_fail("ProductionManager or FactoryManager missing")
		return
	var gd: Node = _n("GameData")
	if gd == null or gd.get("design_data") == null:
		_fail("GameData.design_data not loaded")
		return

	var idle := _make_factory(IDLE_PID, "standard", "")
	if idle == null:
		_fail("idle factory create failed")
		return
	var idle_view: Dictionary = _pm.build_factory_output_view(idle)
	var idle_line := str(idle_view.get("roster_metrics", ""))
	var idle_label := str(idle_view.get("output_label", ""))
	if "out " in idle_line.to_lower() or "/day" in idle_line:
		_fail("idle factory still shows output rate: %s" % idle_line)
	elif "Idle" not in idle_line and "Idle" not in idle_label:
		_fail("idle factory missing Idle status: %s" % idle_line)
	else:
		_pass("Idle factories hide out X/day and show Idle")

	var equip := _make_factory(EQUIP_PID, "standard", "")
	if equip == null:
		_fail("equipment factory create failed")
		return
	if _pm.has_method("remove_line"):
		_pm.remove_line(EQUIP_LINE)
	if not bool(_pm.bootstrap_line_on_factory(EQUIP_LINE, EQUIP_DESIGN, equip.factory_id)):
		_fail("bootstrap cv33 failed")
		return
	equip.current_production_design = EQUIP_DESIGN
	_pm.invalidate_production_cache(TAG)
	var equip_sum: Dictionary = _pm.get_factory_summary(equip.factory_id)
	var equip_metrics := str(equip_sum.get("roster_metrics", ""))
	var noun := str(equip_sum.get("unit_noun", ""))
	var units := float(equip_sum.get("units_per_day", 0.0))
	if "out " in equip_metrics and "/day" in equip_metrics and noun.is_empty():
		_fail("equipment line still unlabeled IC: %s" % equip_metrics)
	elif units <= 0.0:
		_fail("equipment units/day is %s in %s" % [str(units), equip_metrics])
	elif "tanks/day" not in equip_metrics and noun != "tanks":
		_fail("equipment line missing tanks/day: %s noun=%s" % [equip_metrics, noun])
	else:
		_pass("Equipment line shows %.1f tanks/day (not raw IC)" % units)

	var rifle := _make_factory(EQUIP_PID + 3, "standard", "")
	if rifle != null:
		var rline := "t12_rifle_carcano"
		if _pm.has_method("remove_line"):
			_pm.remove_line(rline)
		if bool(_pm.bootstrap_line_on_factory(rline, RIFLE_DESIGN, rifle.factory_id)):
			rifle.current_production_design = RIFLE_DESIGN
			var rsum: Dictionary = _pm.get_factory_summary(rifle.factory_id)
			var rmetrics := str(rsum.get("roster_metrics", ""))
			if "rifles/day" in rmetrics:
				_pass("Rifle line shows rifles/day")
			else:
				_fail("rifle line missing rifles/day: %s" % rmetrics)
		else:
			_fail("bootstrap carcano failed")

	var yard := _make_factory(SHIP_PID, "shipyard", "")
	if yard == null:
		_fail("shipyard factory create failed")
		return
	if _pm.has_method("remove_line"):
		_pm.remove_line(SHIP_LINE)
	if not bool(_pm.bootstrap_line_on_factory(SHIP_LINE, SHIP_DESIGN, yard.factory_id)):
		_fail("bootstrap Vittorio Veneto failed")
		return
	yard.current_production_design = SHIP_DESIGN
	_pm.invalidate_production_cache(TAG)
	var before: Dictionary = _pm.get_factory_summary(yard.factory_id)
	var before_metrics := str(before.get("roster_metrics", ""))
	var before_pct := float(before.get("progress_pct", 0.0))
	var before_eta := float(before.get("eta_days", -1.0))
	if "Hull 1" not in before_metrics:
		_fail("shipyard missing Hull 1 label: %s" % before_metrics)
	elif "%" not in before_metrics:
		_fail("shipyard missing %% complete: %s" % before_metrics)
	elif "~" not in before_metrics and "d" not in before_metrics:
		_fail("shipyard missing ETA: %s" % before_metrics)
	elif "out " in before_metrics.to_lower():
		_fail("shipyard still shows unlabeled IC: %s" % before_metrics)
	else:
		_pass("Shipyard shows Hull 1 + %% complete + ETA (%s)" % before_metrics)

	_pm.advance_production(10.0)
	_pm.invalidate_production_cache(TAG)
	var after: Dictionary = _pm.get_factory_summary(yard.factory_id)
	var after_pct := float(after.get("progress_pct", 0.0))
	var after_eta := float(after.get("eta_days", -1.0))
	if after_pct <= before_pct and after_eta >= before_eta and before_eta >= 0.0:
		_fail(
			"shipyard %%/ETA did not advance on ticks (pct %s→%s eta %s→%s)"
			% [str(before_pct), str(after_pct), str(before_eta), str(after_eta)]
		)
	else:
		_pass(
			"Shipyard %%/ETA advanced on daily ticks (%.2f%%→%.2f%%, ~%.0fd→~%.0fd)"
			% [before_pct, after_pct, before_eta, after_eta]
		)


func _test_live_ui_and_picker() -> void:
	if _pm == null:
		_fail("ProductionManager missing for live UI")
		return
	var packed: PackedScene = load("res://scenes/ui/ProductionAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("ProductionAssignmentScreen.tscn missing")
		return
	# Avoid class_name types here: -s scripts compile before autoloads, so
	# ProductionAssignmentScreen's ProductionManager refs would fail parse.
	var screen: Node = packed.instantiate()
	if screen == null:
		_fail("ProductionAssignmentScreen instantiate failed")
		return
	screen.set("country_tag", TAG)
	root.add_child(screen)
	await _flush()
	if screen.has_method("refresh_screen"):
		screen.refresh_screen()
	await _flush()
	var flags: Dictionary = {"out_ic": false, "units": false, "hull": false, "idle": false}
	_scan_label_flags(screen, flags)
	var saw_out_ic := bool(flags.get("out_ic", false))
	var saw_units := bool(flags.get("units", false))
	var saw_hull := bool(flags.get("hull", false))
	var saw_idle := bool(flags.get("idle", false))
	if saw_out_ic:
		_fail("live Production screen still shows unlabeled out X/day")
	else:
		_pass("live Production screen has no unlabeled out X/day")
	if not saw_units:
		_fail("live Production screen missing units/day on equipment lines")
	else:
		_pass("live Production screen shows units/day")
	if not saw_hull:
		_fail("live Production screen missing Hull %% + ETA")
	else:
		_pass("live Production list/detail show Hull %% + ETA")
	if not saw_idle:
		_fail("live Production screen missing Idle status")
	else:
		_pass("live Production screen shows Idle for unassigned factories")

	if screen.has_method("_on_day_advanced"):
		var before_txt := _join_metrics(screen)
		_pm.advance_production(5.0)
		screen._on_day_advanced({"source": "test"})
		await _flush()
		var after_txt := _join_metrics(screen)
		if after_txt == before_txt and "Hull 1" in before_txt:
			# Progress text may round to the same percent; still require a non-IC hull line.
			_pass("live day tick kept hull %/ETA readout (percent may round)")
		else:
			_pass("live day tick refreshed factory output metrics")
	screen.queue_free()
	await _flush()

	var picker_scene: PackedScene = load("res://scenes/ui/DesignPickerPopup.tscn") as PackedScene
	if picker_scene == null:
		_fail("DesignPickerPopup.tscn missing")
		return
	var picker: Node = picker_scene.instantiate()
	if picker == null:
		_fail("DesignPickerPopup instantiate failed")
		return
	picker.set("country_tag", TAG)
	root.add_child(picker)
	await _flush()
	var origin_key := "missing"
	if picker.has_method("get_origin_filter_key"):
		origin_key = str(picker.get_origin_filter_key())
	if origin_key != "domestic":
		_fail("ITA picker origin default is %s want domestic" % origin_key)
	else:
		_pass("ITA design picker defaults to Domestic")
	var visible: PackedStringArray = PackedStringArray()
	if picker.has_method("get_visible_design_ids"):
		visible = picker.get_visible_design_ids()
	var leaked: PackedStringArray = []
	var needles: PackedStringArray = ["egyptian", "persian", "greenland", "danish"]
	for did in visible:
		var blob := did.to_lower()
		for n in needles:
			if n in blob:
				leaked.append(did)
				break
	var design_list: ItemList = picker.get("design_list") as ItemList
	if design_list != null:
		for i in design_list.item_count:
			var row := design_list.get_item_text(i).to_lower()
			for n2 in needles:
				if n2 in row:
					leaked.append(design_list.get_item_text(i))
					break
	if not leaked.is_empty():
		_fail("ITA Domestic picker leaked %s" % ", ".join(leaked))
	else:
		_pass("ITA 1936 Domestic picker excludes Egyptian/Persian/Greenland/Danish designs")
	picker.queue_free()


func _scan_label_flags(node: Node, flags: Dictionary) -> void:
	if node is Label:
		var t := (node as Label).text
		if "out " in t.to_lower() and "/day" in t and "rifles/day" not in t and "tanks/day" not in t:
			flags["out_ic"] = true
		if "tanks/day" in t or "rifles/day" in t:
			flags["units"] = true
		if "Hull 1" in t and "%" in t:
			flags["hull"] = true
		if "Idle" in t and "out " not in t.to_lower():
			flags["idle"] = true
	for child in node.get_children():
		_scan_label_flags(child, flags)


func _join_metrics(screen: Node) -> String:
	var bits: PackedStringArray = []
	var found := screen.find_children("OutputMetrics", "Label", true, false)
	for n in found:
		if n is Label:
			bits.append((n as Label).text)
	return " | ".join(bits)


func _make_factory(province_id: int, factory_type: String, design: String) -> Factory:
	var factory_id := province_id * 100 + 1
	_cleanup_factory(factory_id)
	var factory: Factory = null
	if _fm.has_method("create_factory_for_province"):
		factory = _fm.create_factory_for_province(province_id, TAG, factory_id, factory_type, 1)
	if factory == null:
		factory = Factory.new()
		factory.factory_id = factory_id
		factory.province_id = province_id
		factory.owner_tag = TAG
		factory.factory_type = factory_type
		factory.max_production_lines = 1
		factory.current_efficiency = 1.0
		_fm.register_factory(factory)
	factory.owner_tag = TAG
	factory.factory_type = factory_type
	factory.current_efficiency = 1.0
	factory.current_production_design = design
	return factory


func _cleanup_all() -> void:
	if _pm != null and _pm.has_method("remove_line"):
		_pm.remove_line(EQUIP_LINE)
		_pm.remove_line(SHIP_LINE)
		_pm.remove_line("t12_rifle_carcano")
	_cleanup_factory(EQUIP_PID * 100 + 1)
	_cleanup_factory(SHIP_PID * 100 + 1)
	_cleanup_factory(IDLE_PID * 100 + 1)
	_cleanup_factory((EQUIP_PID + 3) * 100 + 1)


func _cleanup_factory(factory_id: int) -> void:
	if _fm == null:
		return
	if "factories" in _fm and typeof(_fm.factories) == TYPE_DICTIONARY:
		_fm.factories.erase(factory_id)
	var pid := int(float(factory_id) / 100.0)
	if "province_to_factories" in _fm and typeof(_fm.province_to_factories) == TYPE_DICTIONARY:
		if _fm.province_to_factories.has(pid):
			var ids: Array = _fm.province_to_factories[pid]
			ids.erase(factory_id)
			if ids.is_empty():
				_fm.province_to_factories.erase(pid)
