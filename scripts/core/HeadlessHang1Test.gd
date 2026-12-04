extends SceneTree

## HANG-1: Change design opens a frame before the list fill.
## Living world_accurate load so MapTechnologyContext compiles against autoloads.
## The -s entry must not name MapTechnologyContext / DesignPickerPopup / Province
## at parse time (those class_name scripts cannot see autoload identifiers yet).
##
##   tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessHang1Test.gd

const FACTORIES: Array[Dictionary] = [
	{"tag": "ITA", "factory_id": 71096302},
	{"tag": "GER", "factory_id": 71030002},
]
const FILL_BOUND_MS := 8000
const SEARCH_BOUND_MS := 8000
const WATCHDOG_MS := 10000

var _failures: int = 0
var _fit_script: GDScript = null


func _init() -> void:
	OS.set_environment("EOA_UNIT_ORDER_QA", "1")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessHang1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessHang1Test: ", msg)


func _run() -> void:
	await process_frame
	var tech := root.get_node_or_null("/root/TechnologyManager")
	if tech == null:
		_fail("TechnologyManager autoload missing")
		_finish()
		return
	_fit_script = load("res://scripts/map/MapTechnologyContext.gd") as GDScript
	if _fit_script == null:
		_fail("MapTechnologyContext failed to load")
		_finish()
		return
	var header: Variant = _fit_script.call("technology_section_header")
	if typeof(header) != TYPE_STRING or str(header).is_empty():
		_fail("MapTechnologyContext did not compile (technology_section_header empty)")
		_finish()
		return
	_pass("MapTechnologyContext compiled header_len=%d" % str(header).length())
	if not await _boot():
		_finish()
		return
	var clock := root.get_node_or_null("/root/TimeManager")
	if clock != null:
		clock.set("paused", true)
	DisplayServer.window_set_size(Vector2i(1280, 800))
	root.size = Vector2i(1280, 800)
	for spec in FACTORIES:
		await _test_picker(str(spec["tag"]), int(spec["factory_id"]))
		if _failures > 0:
			break
	if _failures == 0:
		for spec2 in FACTORIES:
			_test_identical_output(str(spec2["tag"]), int(spec2["factory_id"]))
			if _failures > 0:
				break
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessHang1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessHang1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _boot() -> bool:
	var mm := root.get_node_or_null("/root/MapManager")
	if mm == null:
		_fail("MapManager missing")
		return false
	var loader_scr: GDScript = load("res://scripts/core/ScenarioLoader.gd") as GDScript
	if loader_scr == null:
		_fail("ScenarioLoader script missing")
		return false
	var loader: Node = loader_scr.new()
	loader.name = "ScenarioLoader"
	root.add_child(loader)
	var ok: bool = bool(await loader.load_scenario("world_accurate"))
	if not ok:
		_fail("load_scenario(world_accurate) failed")
		return false
	if loader.has_method("get_map_data") and mm.has_method("initialize_from_map_data"):
		var map_data: Variant = loader.call("get_map_data")
		if map_data == null:
			_fail("get_map_data returned null")
			return false
		mm.call("initialize_from_map_data", map_data)
	_pass("world_accurate booted")
	return true


func _test_picker(tag: String, factory_id: int) -> void:
	var fm := root.get_node_or_null("/root/FactoryManager")
	if fm == null or fm.call("get_factory", factory_id) == null:
		_fail("%s factory %d missing" % [tag, factory_id])
		return
	var packed: PackedScene = load("res://scenes/ui/DesignPickerPopup.tscn") as PackedScene
	if packed == null:
		_fail("DesignPickerPopup.tscn missing")
		return
	var popup: Node = packed.instantiate()
	popup.set("factory_id", factory_id)
	popup.set("country_tag", tag)
	var flag := "/tmp/hang1_wd_%d_%s" % [OS.get_process_id(), tag]
	if FileAccess.file_exists(flag):
		DirAccess.remove_absolute(flag)
	var watchdog := Thread.new()
	var started: int = watchdog.start(_watchdog_main.bind(flag))
	if started != OK:
		_fail("%s watchdog failed to start (%d)" % [tag, started])
		popup.free()
		return
	var t0 := Time.get_ticks_msec()
	root.add_child(popup)
	var open_list: ItemList = popup.get_node_or_null(
		"MarginContainer/VBoxContainer/ListScroll/DesignList"
	) as ItemList
	var open_items := open_list.item_count if open_list != null else -1
	var open_visible := bool(popup.visible)
	var waits := 0
	while not bool(popup.get("fill_complete")) and waits < 8:
		RenderingServer.force_draw()
		await process_frame
		waits += 1
	var fill_ms := Time.get_ticks_msec() - t0
	_write_flag(flag)
	watchdog.wait_to_finish()
	if not open_visible or open_items != 0:
		_fail("%s window was not empty before fill visible=%s items=%d" % [tag, str(open_visible), open_items])
	elif not bool(popup.get("first_frame_before_fill")):
		_fail("%s first_frame_before_fill is false" % tag)
	else:
		_pass("%s open before fill (visible, 0 items, then fill in %d ms)" % [tag, fill_ms])
	if not bool(popup.get("fill_complete")):
		_fail("%s fill did not finish waits=%d" % [tag, waits])
	if fill_ms >= FILL_BOUND_MS:
		_fail("%s fill wall %d ms >= %d" % [tag, fill_ms, FILL_BOUND_MS])
	else:
		_pass("%s fill wall %d ms" % [tag, fill_ms])
	var title: Label = popup.get_node_or_null("MarginContainer/VBoxContainer/TitleLabel") as Label
	var title_text := title.text if title != null else ""
	if not title_text.contains(tag):
		_fail("%s title %s does not contain %s" % [tag, title_text, tag])
	else:
		_pass("%s title %s" % [tag, title_text])
	var list: ItemList = popup.get_node_or_null(
		"MarginContainer/VBoxContainer/ListScroll/DesignList"
	) as ItemList
	if list == null or list.item_count <= 0:
		_fail("%s item count %s" % [tag, str(list.item_count if list != null else -1)])
	else:
		_pass("%s items %d" % [tag, list.item_count])
	var nonempty := _nonempty_rows(list)
	if nonempty <= 0:
		_fail("%s no design rows" % tag)
	else:
		_pass("%s nonempty rows %d" % [tag, nonempty])
	var min_y := int(popup.get("min_size").y)
	var max_y := int(popup.get("max_size").y)
	if min_y == max_y:
		_fail("%s window pinned min.y=%d max.y=%d" % [tag, min_y, max_y])
	else:
		_pass("%s clamp min.y=%d max.y=%d" % [tag, min_y, max_y])
	var before := _row_snapshot(list)
	var search: LineEdit = popup.get_node_or_null("MarginContainer/VBoxContainer/SearchEdit") as LineEdit
	if search == null:
		_fail("%s search box missing" % tag)
	else:
		var t_search := Time.get_ticks_msec()
		search.text = "zzzznotadesign"
		search.emit_signal("text_changed", search.text)
		var search_ms := Time.get_ticks_msec() - t_search
		if search_ms >= SEARCH_BOUND_MS:
			_fail("%s search wall %d ms >= %d" % [tag, search_ms, SEARCH_BOUND_MS])
		elif list.item_count >= before.size():
			_fail("%s search did not shrink the list (%d -> %d)" % [tag, before.size(), list.item_count])
		else:
			_pass("%s search wall %d ms items %d -> %d" % [tag, search_ms, before.size(), list.item_count])
		search.text = ""
		search.emit_signal("text_changed", "")
		var after := _row_snapshot(list)
		if after != before:
			_fail("%s cleared search did not restore rows (%d vs %d)" % [tag, before.size(), after.size()])
		else:
			_pass("%s row snapshot stable across search (%d lines)" % [tag, before.size()])
	popup.queue_free()


func _watchdog_main(flag_path: String) -> void:
	var left := WATCHDOG_MS
	while left > 0:
		if FileAccess.file_exists(flag_path):
			return
		OS.delay_msec(200)
		left -= 200
	if FileAccess.file_exists(flag_path):
		return
	print("HeadlessHang1Test: RESULT=FAIL")
	print("HeadlessHang1Test: WATCHDOG open exceeded 10s")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	OS.kill(OS.get_process_id())


func _write_flag(flag_path: String) -> void:
	var handle := FileAccess.open(flag_path, FileAccess.WRITE)
	if handle != null:
		handle.store_line("clear")
		handle.close()


func _nonempty_rows(list: ItemList) -> int:
	if list == null:
		return 0
	var n := 0
	for i in list.item_count:
		var text := list.get_item_text(i).strip_edges()
		if text.is_empty():
			continue
		if text.begins_with("▌") or text.contains("DOMESTIC") or text.contains("FOREIGN") or text.contains("LOCKED"):
			continue
		if text.begins_with("───") or text.begins_with("Buildable") or text.begins_with("Previously") or text.begins_with("Unlock"):
			continue
		n += 1
	return n


func _row_snapshot(list: ItemList) -> PackedStringArray:
	var lines := PackedStringArray()
	if list == null:
		return lines
	for i in list.item_count:
		lines.append("%s\t%s" % [list.get_item_text(i), list.get_item_tooltip(i)])
	return lines


func _test_identical_output(tag: String, factory_id: int) -> void:
	var fm := root.get_node_or_null("/root/FactoryManager")
	var mm := root.get_node_or_null("/root/MapManager")
	var dm := root.get_node_or_null("/root/DesignManager")
	if fm == null or mm == null or dm == null or _fit_script == null:
		_fail("%s managers missing for identical-output" % tag)
		return
	var factory: Variant = fm.call("get_factory", factory_id)
	if factory == null:
		_fail("%s factory missing for identical-output" % tag)
		return
	var prov: Variant = mm.call("get_province", int(factory.province_id))
	if prov == null:
		_fail("%s province missing for identical-output" % tag)
		return
	var catalog: Dictionary = dm.call("get_designs_for_picker", tag, "all", true, factory, true)
	var ids := _catalog_ids(catalog)
	if ids.is_empty():
		_fail("%s catalog empty" % tag)
		return
	_fit_script.call("debug_set_fast_province_scan", false)
	_fit_script.call("debug_set_province_fit_cache", false)
	var legacy_fit: Dictionary = {}
	var legacy_best: Dictionary = {}
	var t0 := Time.get_ticks_msec()
	for design_id in ids:
		var did := str(design_id)
		legacy_fit[did] = _fit_signature(
			_fit_script.call("evaluate_design_province_fit", prov, did, tag, factory)
		)
		legacy_best[did] = _names_signature(
			_fit_script.call("find_best_provinces_for_design", prov, did, tag, factory, 3)
		)
	var legacy_ms := Time.get_ticks_msec() - t0
	_fit_script.call("debug_set_fast_province_scan", true)
	_fit_script.call("debug_set_province_fit_cache", false)
	var mismatch := 0
	var sample := ""
	for design_id2 in ids:
		var did2 := str(design_id2)
		var fit_now := _fit_signature(
			_fit_script.call("evaluate_design_province_fit", prov, did2, tag, factory)
		)
		var best_now := _names_signature(
			_fit_script.call("find_best_provinces_for_design", prov, did2, tag, factory, 3)
		)
		if fit_now != str(legacy_fit[did2]) or best_now != str(legacy_best[did2]):
			mismatch += 1
			if sample.is_empty():
				sample = "%s fit [%s] vs [%s] best [%s] vs [%s]" % [
					did2, str(legacy_fit[did2]), fit_now, str(legacy_best[did2]), best_now,
				]
		var cached_only := bool(dm.call("is_only_design_in_role", tag, did2))
		var raw_only := bool(dm.call("debug_is_only_design_in_role_uncached", tag, did2))
		if cached_only != raw_only:
			mismatch += 1
			if sample.is_empty():
				sample = "%s is_only cached=%s raw=%s" % [did2, str(cached_only), str(raw_only)]
	_fit_script.call("debug_set_province_fit_cache", true)
	if mismatch > 0:
		_fail("%s identical-output mismatches=%d example=%s" % [tag, mismatch, sample])
	else:
		_pass("%s identical-output %d designs legacy_ms=%d" % [tag, ids.size(), legacy_ms])


func _catalog_ids(catalog: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	_append_ids(out, catalog)
	return out


func _append_ids(out: PackedStringArray, node: Variant) -> void:
	if node is Array:
		for item in node:
			if item is Array or item is Dictionary:
				_append_ids(out, item)
			else:
				var sid := str(item).strip_edges()
				if not sid.is_empty():
					out.append(sid)
	elif node is Dictionary:
		for key in (node as Dictionary).keys():
			_append_ids(out, (node as Dictionary)[key])


func _fit_signature(fit: Variant) -> String:
	if not (fit is Dictionary):
		return str(fit)
	var row: Dictionary = fit as Dictionary
	return "%s|%s|%s|%s" % [
		str(row.get("rating", "")),
		str(row.get("label", "")),
		str(row.get("summary", "")),
		str(row.get("relocate_target", "")),
	]


func _names_signature(names: Variant) -> String:
	if names is PackedStringArray:
		return "|".join(names as PackedStringArray)
	if names is Array:
		var bits := PackedStringArray()
		for item in names:
			bits.append(str(item))
		return "|".join(bits)
	return str(names)
