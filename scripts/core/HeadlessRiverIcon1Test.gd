extends SceneTree
## RIVER-ICON-1 slice 1 headless regression.
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessRiverIcon1Test.gd
## Checks:
##  (a) Rx1RhineLayer draws no course but keeps the bridge markers
##  (b) WorldRiverLayer core width is a clamped constant screen width at several zooms
##  (c) special-site glyph screen size is 24 px (<= 32) at several zooms
##  (d) one strait symbol per chokepoint zone, 22 px, 4 state colours; chokepoint
##      water anchors carry the 1.728 theater scale; 34 chokepoint ids kept
##  (e) no ◆ strait/chokepoint glyph path left in MapRenderer province nodes

var _failures: int = 0


func _check(cond: bool, msg: String) -> void:
	if cond:
		print("  [PASS] ", msg)
	else:
		_failures += 1
		print("  [FAIL] ", msg)


func _read(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var t := f.get_as_text()
	f.close()
	return t


func _func_body(src: String, header: String) -> String:
	var i := src.find(header)
	if i < 0:
		return ""
	var j := src.find("\nfunc ", i + header.length())
	var k := src.find("\nclass ", i + header.length())
	if k >= 0 and (j < 0 or k < j):
		j = k
	return src.substr(i, (j - i) if j >= 0 else -1)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	_test_rhine()
	_test_river_width()
	_test_site_glyph()
	await _test_straits()
	await _test_strait_hover_cache()
	_test_strait_tooltips()
	_test_no_diamond_path()
	var ok := _failures == 0
	print("HeadlessRiverIcon1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessRiverIcon1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _test_rhine() -> void:
	var src := _read("res://scripts/map/Rx1RhineLayer.gd")
	var body := _func_body(src, "func _draw() -> void:")
	_check(not body.is_empty(), "(a) Rx1RhineLayer._draw found")
	_check("draw_line" not in body and "_draw_course" not in body, "(a) _draw does not stroke the RX-1 course")
	_check("_draw_bridge_markers()" in body, "(a) _draw still paints the bridge markers")
	var script: Script = load("res://scripts/map/Rx1RhineLayer.gd")
	_check(script != null and script.can_instantiate(), "(a) Rx1RhineLayer.gd loads")
	if script != null and script.can_instantiate():
		var layer: Node = script.new()
		var draws := true
		if layer.has_method("draws_course"):
			draws = bool(layer.call("draws_course"))
		_check(not draws, "(a) Rx1RhineLayer.draws_course() is false")
		layer.free()
	var bridge_body := _func_body(src, "func _draw_bridge_markers() -> void:")
	_check("is_bridged" in bridge_body and "midpoint" in bridge_body, "(a) bridge markers still read crossing edges")


func _test_river_width() -> void:
	var script: Script = load("res://scripts/map/WorldRiverLayer.gd")
	_check(script != null, "(b) WorldRiverLayer.gd loads")
	if script == null:
		return
	var consts: Dictionary = script.get_script_constant_map()
	if not consts.has("CORE_SCREEN_MIN_PX"):
		_check(false, "(b) WorldRiverLayer has screen-width clamp constants")
		return
	var layer: Node = script.new()
	var zooms := [0.15, 0.35, 0.7, 1.5, 3.0, 6.0]
	for sr in [1, 4, 6]:
		var widths: Array = []
		for z in zooms:
			var world_w: float = float(layer.call("river_core_world_width", sr, z))
			var screen_w: float = world_w * float(z)
			widths.append(screen_w)
		var lo: float = widths.min()
		var hi: float = widths.max()
		_check(hi - lo < 0.01, "(b) rank %d screen width constant across zooms %s (%.2f..%.2f)" % [sr, str(zooms), lo, hi])
		_check(lo >= 1.2 - 0.001 and hi <= 4.5 + 0.001, "(b) rank %d screen width within 1.2..4.5 px (%.2f..%.2f)" % [sr, lo, hi])
	layer.free()
	var src := _read("res://scripts/map/WorldRiverLayer.gd")
	_check("clampf(base_px / z, 0.55, 2.8)" not in src, "(b) old world-unit minimum clamp removed")


func _test_site_glyph() -> void:
	var script: Script = load("res://scripts/map/InfrastructureOverlayLayer.gd")
	_check(script != null and script.can_instantiate(), "(c) InfrastructureOverlayLayer.gd loads")
	if script == null or not script.can_instantiate():
		return
	var consts: Dictionary = script.get_script_constant_map()
	if not consts.has("SPECIAL_SITE_GLYPH_SCREEN_PX"):
		_check(false, "(c) special-site glyph screen size constant exists")
	else:
		var layer: Node = script.new()
		var px: float = float(layer.call("special_site_glyph_screen_px"))
		_check(absf(px - 24.0) < 0.01, "(c) special-site glyph screen size is 24 px (%.1f)" % px)
		_check(px <= 32.0, "(c) special-site glyph screen size <= 32 px")
		layer.free()
	var body := _func_body(_read("res://scripts/map/InfrastructureOverlayLayer.gd"), "func _draw_special_site(")
	_check("draw_set_transform" in body and "_screen_scale()" in body, "(c) glyph drawn in screen space (size divided by canvas scale)")
	_check(", 18, color)" not in body, "(c) old 18 world-unit font size removed")
	_check("Color(color.r, color.g, color.b, 1.0)" in body, "(c) glyph drawn fully opaque")
	_check("_site_glyph_clear_of_labels" in body, "(c) glyph kept clear of labels")


func _test_straits() -> void:
	var script: Script = load("res://scripts/map/InfrastructureOverlayLayer.gd")
	if script == null or not script.can_instantiate():
		_check(false, "(d) overlay loads")
		return
	var consts: Dictionary = script.get_script_constant_map()
	if not consts.has("STRAIT_SYMBOL_SCREEN_PX"):
		_check(false, "(d) strait symbol exists in InfrastructureOverlayLayer")
		return
	var layer: Node = script.new()
	_check(absf(float(layer.call("strait_symbol_screen_px")) - 22.0) < 0.01, "(d) strait symbol is 22 screen px")
	var want := {
		"unowned": Color(0.91, 0.87, 0.76, 1.0),
		"controlled": Color(0.22, 0.52, 0.95, 1.0),
		"contested": Color(0.98, 0.70, 0.16, 1.0),
		"blocked": Color(0.90, 0.18, 0.16, 1.0),
	}
	for st in want.keys():
		var c: Color = layer.call("strait_symbol_color", st)
		_check(c.is_equal_approx(want[st]) and absf(c.a - 1.0) < 0.001, "(d) state %s colour %s opaque" % [st, str(c)])
	var cols: Array = []
	for st in want.keys():
		cols.append(layer.call("strait_symbol_color", st))
	var distinct := true
	for i in range(cols.size()):
		for j in range(i + 1, cols.size()):
			if (cols[i] as Color).is_equal_approx(cols[j] as Color):
				distinct = false
	_check(distinct, "(d) four state colours are distinct")

	var mm: Node = get_root().get_node_or_null("MapManager")
	var sl: Node = get_root().get_node_or_null("ScenarioLoader")
	if sl != null and "current_province_data_dir" in sl:
		sl.set("current_province_data_dir", "provinces_world_accurate")
	if mm != null and mm.has_method("reload_naval_chokepoints"):
		mm.call("reload_naval_chokepoints")
	layer.set("map_manager", mm)
	var ids: Array = layer.call("strait_symbol_zone_ids")
	# 15 strait_marker ids, but 950128 (Alboran Sea) is not one of the 34 chokepoint ids,
	# so the overlay never painted it; 14 zones get exactly one symbol each.
	_check(ids.size() == 14, "(d) one strait symbol per strait-marker chokepoint zone: 14 zones (got %d)" % ids.size())
	_check(950128 not in ids, "(d) Alboran Sea 950128 (marker id outside the 34 chokepoints) stays unmarked, as before")
	var uniq: Dictionary = {}
	for v in ids:
		uniq[int(v)] = true
	_check(uniq.size() == ids.size(), "(d) no duplicate strait symbols")
	for need in [950001, 950019, 950020, 950021, 950022, 950023, 950024, 950025]:
		_check(need in ids, "(d) zone %d has a strait symbol" % need)
	if mm != null and mm.has_method("get_naval_chokepoint_provinces"):
		var all_ids: Array = mm.call("get_naval_chokepoint_provinces")
		_check(all_ids.size() == 34, "(d) 34 chokepoint integrity ids kept (got %d)" % all_ids.size())
	var parsed: Variant = JSON.parse_string(_read("res://data/provinces_world_accurate/naval_chokepoints.json"))
	if mm != null and parsed is Dictionary and mm.has_method("get_chokepoint_anchor"):
		var anchors: Dictionary = (parsed as Dictionary).get("chokepoint_water_anchors", {})
		var scaled_ok := true
		var worst := 0.0
		for k in anchors.keys():
			var a: Array = anchors[k]
			var got: Vector2 = mm.call("get_chokepoint_anchor", int(str(k)))
			var exp := Vector2(float(a[0]), float(a[1])) * MapCanvasConfig.THEATER_SCALE
			worst = maxf(worst, got.distance_to(exp))
			if got.distance_to(exp) > 0.01:
				scaled_ok = false
		_check(scaled_ok, "(d) chokepoint water anchors carry the 1.728 theater scale (worst err %.2f)" % worst)
	for pid in [950025, 950019, 950020]:
		var stt: String = str(layer.call("strait_symbol_state", pid, null))
		_check(stt in ["unowned", "controlled", "contested", "blocked"], "(d) zone %d state is one of the 4 (%s)" % [pid, stt])
	layer.free()


class FakeStraitMap extends Node:
	var contest: Dictionary = {"unowned": true}

	func get_chokepoint_contest_state(_pid: int) -> Dictionary:
		return contest

	func get_province(_pid: int) -> Province:
		return null


func _test_strait_hover_cache() -> void:
	var script: Script = load("res://scripts/map/InfrastructureOverlayLayer.gd")
	if script == null or not script.can_instantiate():
		_check(false, "(f) overlay loads for hover test")
		return
	var layer: Node = script.new()
	if not layer.has_method("_update_strait_hover_at"):
		_check(false, "(f) cached strait hover update exists")
		layer.free()
		return
	var fake := FakeStraitMap.new()
	layer.set("map_manager", fake)
	var drawn: Dictionary = layer.get("_strait_symbols_drawn")
	drawn[950025] = Vector2(100, 100)
	drawn[950019] = Vector2(500, 500)
	layer.call("_update_strait_hover_at", Vector2(100, 100))
	_check(int(layer.get("_strait_hover_pid")) == 950025, "(f) pointer hovers the first strait")
	var initial := int(layer.get("_strait_hover_redraw_count"))
	for _i in range(30):
		layer.call("_update_strait_hover_at", Vector2(100, 100))
		await process_frame
	_check(int(layer.get("_strait_hover_redraw_count")) == initial, "(f) hover redraw count stays flat over 30 frames with a static pointer")
	var z := float(layer.call("_screen_scale"))
	for _i in range(10):
		layer.call("_update_strait_hover_at", Vector2(100, 100) + Vector2(2.0 / z, 0))
		layer.call("_update_strait_hover_at", Vector2(100, 100))
	_check(int(layer.get("_strait_hover_redraw_count")) == initial, "(f) movement within the same strait does not redraw")
	fake.contest = {"controller": "FRA", "contested": true}
	layer.call("_update_strait_hover_at", Vector2(100, 100))
	_check(int(layer.get("_strait_hover_redraw_count")) == initial + 1, "(f) hovered strait state change redraws once")
	layer.call("_update_strait_hover_at", Vector2(500, 500))
	_check(int(layer.get("_strait_hover_pid")) == 950019 and int(layer.get("_strait_hover_redraw_count")) == initial + 2, "(f) moving to another strait redraws once")
	layer.call("_update_strait_hover_at", Vector2(300, 300))
	_check(int(layer.get("_strait_hover_pid")) == -1 and int(layer.get("_strait_hover_redraw_count")) == initial + 3, "(f) leaving a strait redraws once")

	layer.call("_site_glyph_clear_of_labels", Vector2(10, 10), 24.0, 1.0)
	var scans := int(layer.get("_site_label_scan_count"))
	# Keep the cache fresh so the assertion does not depend on machine speed.
	layer.set("_site_label_cache_msec", Time.get_ticks_msec() + 10000)
	for _i in range(5):
		layer.call("_site_glyph_clear_of_labels", Vector2(10, 10), 24.0, 1.0)
		layer.call("_site_glyph_clear_of_labels", Vector2(80, 80), 24.0, 1.0)
	_check(scans == 1 and int(layer.get("_site_label_scan_count")) == scans, "(f) label rectangles are scanned once and reused")
	_check((layer.get("_site_glyph_clear_cache") as Dictionary).size() == 2, "(f) label avoidance results are cached per glyph")
	layer.set("_site_label_cache_msec", Time.get_ticks_msec() - 10000)
	layer.call("_site_glyph_clear_of_labels", Vector2(10, 10), 24.0, 1.0)
	_check(int(layer.get("_site_label_scan_count")) == scans + 1, "(f) expired label cache is refreshed")
	layer.free()
	fake.free()


func _test_strait_tooltips() -> void:
	var script: Script = load("res://scripts/map/InfrastructureOverlayLayer.gd")
	if script == null or not script.can_instantiate():
		_check(false, "(g) overlay loads for tooltip test")
		return
	var layer: Node = script.new()
	if not layer.has_method("strait_symbol_tooltip_text"):
		_check(false, "(g) detailed strait tooltip exists")
		layer.free()
		return
	var blocked := str(layer.call("strait_symbol_tooltip_text", "Danish Straits", "blocked", {"controller": "FRA", "contested": true}, "FRA", "GER"))
	_check("Blocked to your fleets by FRA" in blocked and "Contested" in blocked, "(g) blocked tooltip still shows contested")
	var plain := str(layer.call("strait_symbol_tooltip_text", "Danish Straits", "blocked", {"controller": "FRA"}, "FRA", "GER"))
	_check("Contested" not in plain, "(g) blocked tooltip does not invent contested state")
	var mine := str(layer.call("strait_symbol_tooltip_text", "Danish Straits", "controlled", {"controller": "GER"}, "GER", "GER"))
	_check(mine.ends_with("Controlled by you"), "(g) player control says controlled by you")
	var other := str(layer.call("strait_symbol_tooltip_text", "Danish Straits", "controlled", {"controller": "FRA"}, "FRA", "GER"))
	_check(other.ends_with("Controlled by FRA"), "(g) other control names the controller")
	var fake := FakeStraitMap.new()
	layer.set("map_manager", fake)
	fake.contest = {"controller": layer.call("_living_player_tag"), "contested": false}
	_check(str(layer.call("strait_symbol_hover_text", -1)).ends_with("Controlled by you"), "(g) live hover text uses player control wording")
	layer.free()
	fake.free()


func _test_no_diamond_path() -> void:
	var ren := _read("res://scripts/map/MapRenderer.gd")
	var body := _func_body(ren, "func _create_province_node(")
	var skip := "fk == \"strait\" or fk == \"chokepoint\""
	var i_skip := body.find(skip)
	var i_label := body.find("icon.text = _get_feature_icon(fk)")
	_check(i_skip >= 0 and i_label > i_skip, "(e) MapRenderer skips strait/chokepoint before creating the ◆ feature label")
	var ov := _read("res://scripts/map/InfrastructureOverlayLayer.gd")
	var marker := _func_body(ov, "func _draw_naval_chokepoint_marker(")
	_check("draw_polyline" not in marker and "_draw_strait_symbol" in marker, "(e) overlay diamond + anchor glyph replaced by the strait symbol")
	var forpid := _func_body(ov, "func _draw_chokepoint_for_pid(")
	_check("_draw_strait_symbol" in forpid, "(e) chokepoint draw path routes to the strait symbol")
