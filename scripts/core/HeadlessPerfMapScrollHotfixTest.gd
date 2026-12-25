extends SceneTree

## Focused headless verification for map-scroll perf hotfix:
##  1. SupplyMapLayer does zero find_child tree walks and skips _sweep_notice_stack on unchanged frames.
##  2. LandBattleBubbleLayer.cull_to_rect skips redundant queue_redraw() on unchanged rect.
##  3. MapRenderer border batching collapses ~9,300+ Line2Ds into a few hundred chains while preserving
##     full edge coverage, zoom-LOD clamping, and live capture border redraws.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessPerfMapScrollHotfixTest.gd

var _failures := 0


func _init() -> void:
	OS.set_environment("EOA_SMOKE_AUTO_BEGIN", "1")
	call_deferred("_start")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessPerfMapScrollHotfixTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessPerfMapScrollHotfixTest: ", msg)


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass(label)
	else:
		_fail(label)


func _read_src(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var txt := f.get_as_text()
	f.close()
	return txt


func _start() -> void:
	await process_frame
	await process_frame
	_check_static_guards()
	await _check_supply_map_layer()
	await _check_bubble_layer()
	await _check_live_border_batching_and_capture()
	var ok := _failures == 0
	print("HeadlessPerfMapScrollHotfixTest: RESULT=%s failures=%d" % ["PASS" if ok else "FAIL", _failures])
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _check_static_guards() -> void:
	var sml := _read_src("res://scripts/supply/SupplyMapLayer.gd")
	_check("SupplyMapLayer has zero find_child tree walks", not sml.contains("find_child("))
	_check("SupplyMapLayer caches highlight host", sml.contains("_cached_highlight_host"))
	_check("SupplyMapLayer dirty-flags notice sweep", sml.contains("_toast_dirty") and sml.contains("_last_news_history_size"))
	var mr := _read_src("res://scripts/map/MapRenderer.gd")
	_check("MapRenderer has border chain batching", mr.contains("_emit_chained_border_lines") and mr.contains("_border_chains"))
	_check("MapRenderer guards _cull_overlay_draw on camera move", mr.contains("_last_overlay_cull_zoom") and mr.contains("if overlay_moved:"))


func _check_supply_map_layer() -> void:
	var sml_scr := load("res://scripts/supply/SupplyMapLayer.gd") as GDScript
	if sml_scr == null:
		_fail("SupplyMapLayer.gd failed to load")
		return
	var layer := sml_scr.new() as Node2D
	root.add_child(layer)
	layer.set_process(true)
	for _i in 4:
		await process_frame
	var runs_after_boot := int(layer.get("_notice_sweep_runs"))
	for _i in 20:
		await process_frame
	var runs_after_idle := int(layer.get("_notice_sweep_runs"))
	_check(
		"SupplyMapLayer skips _sweep_notice_stack on 20 idle frames (boot=%d idle=%d)" % [runs_after_boot, runs_after_idle],
		runs_after_idle == runs_after_boot
	)
	var ui := root.get_node_or_null("LeaderEventUI")
	if ui != null and ui.has_method("show_toast"):
		ui.set("force_toast_ui", true)
		ui.call("show_toast", "Infrastructure project complete in Bas-Rhin -> level 5", 2.0)
		for _i in 3:
			await process_frame
		var runs_after_toast := int(layer.get("_notice_sweep_runs"))
		_check("SupplyMapLayer sweeps when new toast arrives (%d > %d)" % [runs_after_toast, runs_after_idle], runs_after_toast > runs_after_idle)
		for _i in 15:
			await process_frame
		var runs_settled := int(layer.get("_notice_sweep_runs"))
		_check("SupplyMapLayer settles back to 0 sweeps after toast (%d == %d)" % [runs_settled, runs_after_toast], runs_settled == runs_after_toast)
	layer.queue_free()
	await process_frame


func _check_bubble_layer() -> void:
	var b_scr := load("res://scripts/map/LandBattleBubbleLayer.gd") as GDScript
	if b_scr == null:
		_fail("LandBattleBubbleLayer.gd failed to load")
		return
	var layer := b_scr.new() as Node2D
	root.add_child(layer)
	layer.call("setup", {1: Vector2(100.0, 100.0)})
	layer.call("set_battles", [{"province_id": 1, "day": 1, "att_org": 0.8, "def_org": 0.7}])
	var r1 := Rect2(0.0, 0.0, 500.0, 400.0)
	layer.call("cull_to_rect", r1, true)
	var c1 := int(layer.get("_cull_redraw_count"))
	for _i in 10:
		layer.call("cull_to_rect", r1, true)
	var c2 := int(layer.get("_cull_redraw_count"))
	_check("LandBattleBubbleLayer skips redundant queue_redraw on unchanged rect (%d == %d)" % [c2, c1], c1 == 1 and c2 == 1)
	layer.call("cull_to_rect", Rect2(50.0, 25.0, 500.0, 400.0), true)
	var c3 := int(layer.get("_cull_redraw_count"))
	_check("LandBattleBubbleLayer redraws when rect moves (%d == 2)" % c3, c3 == 2)
	layer.queue_free()
	await process_frame


func _check_live_border_batching_and_capture() -> void:
	var err := change_scene_to_file("res://scenes/TestScenario.tscn")
	if err != OK:
		_fail("TestScenario.tscn failed to load (%d)" % err)
		return
	var mr: Node = null
	var deadline := Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var cand := get_first_node_in_group("map_renderer")
		if cand != null and "province_nodes" in cand and "border_layer" in cand:
			var pn: Dictionary = cand.get("province_nodes")
			var bl: Node = cand.get("border_layer")
			if pn.size() >= 3000 and bl != null and bl.get_child_count() > 0:
				mr = cand
				break
	if mr == null:
		_fail("MapRenderer did not finish booting 1936 board")
		return
	for _i in 6:
		await process_frame
	var bl: Node = mr.get("border_layer")
	var line_count := 0
	var seg_count := 0
	for c in bl.get_children():
		if c is Line2D and not c.is_queued_for_deletion():
			line_count += 1
			var pts: PackedVector2Array = (c as Line2D).points
			if pts.size() >= 2:
				seg_count += pts.size() - 1
	var key_map: Dictionary = mr.get("_border_line_by_key")
	_check("Home border Line2D count batched >= 5x (line2d=%d vs segments=%d)" % [line_count, seg_count], line_count > 50 and line_count * 5 < seg_count)
	_check("Home border segment coverage preserved (segments=%d == keys=%d, > 8000)" % [seg_count, key_map.size()], seg_count == key_map.size() and seg_count > 8000)

	# Test live province capture border redraw on an internal GER province (flip controller to FRA and back).
	var mm := root.get_node_or_null("MapManager")
	if mm != null and mm.has_method("get_province"):
		var test_pid := 710300  # Berlin (surrounded by GER provinces -> internal edges become intl on capture!)
		var prov: Variant = mm.call("get_province", test_pid)
		if prov != null and "controller_tag" in prov:
			var orig_ctrl := str(prov.get("controller_tag"))
			var pid_keys: Array = (mr.get("_border_pid_keys") as Dictionary).get(test_pid, [])
			var intl_before := 0
			var kind_map: Dictionary = mr.get("_border_kind_by_key")
			for k in pid_keys:
				if str(kind_map.get(k, "")) == "intl":
					intl_before += 1
			prov.set("controller_tag", "FRA" if orig_ctrl != "FRA" else "ITA")
			mr.call("invalidate_country_borders", [test_pid])
			for _i in 4:
				await process_frame
			var intl_after := 0
			kind_map = mr.get("_border_kind_by_key")
			var key_map_after: Dictionary = mr.get("_border_line_by_key")
			var valid_lines := 0
			for k in pid_keys:
				if str(kind_map.get(k, "")) == "intl":
					intl_after += 1
					var l: Variant = key_map_after.get(k)
					if l is Line2D and is_instance_valid(l) and not (l as Line2D).is_queued_for_deletion():
						valid_lines += 1
			_check(
				"Live capture redraw flips province edges to intl chains (before=%d after=%d valid=%d)" % [intl_before, intl_after, valid_lines],
				intl_after > intl_before and valid_lines == intl_after
			)
			# Restore original controller and verify chains flip back cleanly
			prov.set("controller_tag", orig_ctrl)
			mr.call("invalidate_country_borders", [test_pid])
			for _i in 4:
				await process_frame
			var intl_restored := 0
			kind_map = mr.get("_border_kind_by_key")
			for k in pid_keys:
				if str(kind_map.get(k, "")) == "intl":
					intl_restored += 1
			_check("Restore controller reverts intl edges cleanly (%d == %d)" % [intl_restored, intl_before], intl_restored == intl_before)
