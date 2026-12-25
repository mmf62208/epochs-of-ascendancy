extends SceneTree

## Focused headless regression test for RC4B map-pick, counter scale, AABB fill cull, and 4K scroll fixes:
##  1. Capital snap: North Holland (711013/711018) & SE Switzerland (710144/710136) never stolen by Amsterdam/Bern.
##  2. Exact painted-rect unit hit-box at z=2.5, z=8.0, z=14.0 (outside chip falls through to province).
##  3. Unit & sea/port counter scale consistency across stack/mid/full/close zooms (zero ~4x outliers).
##  4. Polygon AABB viewport fill culling keeps central Italy visible at z=0.4, z=1.0, z=2.6 (incl. clipped rect)
##     while culling far off-screen provinces.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessRc4bMapPickPerfTest.gd

var _failures := 0


func _init() -> void:
	OS.set_environment("EOA_SMOKE_AUTO_BEGIN", "1")
	call_deferred("_start")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessRc4bMapPickPerfTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessRc4bMapPickPerfTest: ", msg)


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
	await _check_live_board()
	var ok := _failures == 0
	print("HeadlessRc4bMapPickPerfTest: RESULT=%s failures=%d" % ["PASS" if ok else "FAIL", _failures])
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _check_static_guards() -> void:
	var mm_src := _read_src("res://scripts/map/MapManager.gd")
	_check("MapManager has get_provinces_intersecting_rect", mm_src.contains("func get_provinces_intersecting_rect("))
	_check("MapManager has sync_render_bounds", mm_src.contains("func sync_render_bounds("))
	_check("MapManager dropped 56u capital snap floor", not mm_src.contains("clampf(40.0 / zoom, 56.0"))

	var mr_src := _read_src("res://scripts/map/MapRenderer.gd")
	_check("MapRenderer caps live pan nav_delta <= 0.05", mr_src.contains("minf(MapViewInput.motion_delta(delta), 0.05)"))
	_check("MapRenderer uses get_provinces_intersecting_rect", mr_src.contains("get_provinces_intersecting_rect"))
	_check("MapRenderer syncs render bounds", mr_src.contains("sync_render_bounds(_pick_aabb)"))

	var mini_src := _read_src("res://scripts/ui/map/MapMinimap.gd")
	_check("MapMinimap dirty-flags _process queue_redraw", mini_src.contains("_last_cam_redraw_pos"))

	var sml_src := _read_src("res://scripts/supply/SupplyMapLayer.gd")
	_check("SupplyMapLayer throttles convoy animation redraw", sml_src.contains("_convoy_redraw_accum"))


func _check_live_board() -> void:
	var err := change_scene_to_file("res://scenes/TestScenario.tscn")
	if err != OK:
		_fail("TestScenario.tscn failed to load (%d)" % err)
		return
	var mr: Node = null
	var deadline := Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var cand := get_first_node_in_group("map_renderer")
		if cand != null and "province_nodes" in cand:
			var pn: Dictionary = cand.get("province_nodes")
			if pn.size() >= 3000:
				mr = cand
				break
	if mr == null:
		_fail("MapRenderer did not finish booting 1936 board")
		return
	for _i in 6:
		await process_frame

	var mm := root.get_node_or_null("MapManager")
	if mm == null:
		_fail("MapManager autoload missing")
		return
	var cam: Camera2D = mr.get_viewport().get_camera_2d()
	if cam == null:
		_fail("Camera2D missing")
		return

	_test_capital_snap(mr, mm, cam)
	await _test_unit_hitbox_and_max_zoom(mr, cam)
	_test_unit_and_sea_scale_consistency(mr, cam)
	_test_aabb_viewport_culling(mr, mm, cam)
	await _test_fix_r1_minimap_and_far_zoom(mr, cam)


func _test_capital_snap(mr: Node, mm: Node, cam: Camera2D) -> void:
	var cents: Dictionary = mr.get("province_centroids")
	# North Holland: 711013 (Kop van Noord-Holland), 711018 (Alkmaar) vs 711019 (Groot-Amsterdam)
	# SE Switzerland: 710144 (Ticino), 710136 (Graubuenden) vs 710122 (Bern)
	var targets := [
		{"pid": 711013, "not_cap": 711019, "name": "Kop van Noord-Holland"},
		{"pid": 711018, "not_cap": 711019, "name": "Alkmaar"},
		{"pid": 710144, "not_cap": 710122, "name": "Ticino"},
		{"pid": 710136, "not_cap": 710122, "name": "Graubuenden"},
	]
	var caps := [711019, 710122]
	for z in [0.38, 1.0, 14.0]:
		cam.zoom = Vector2(z, z)
		for t in targets:
			var pid := int(t["pid"])
			if not cents.has(pid):
				continue
			var pos: Vector2 = cents[pid] as Vector2
			var picked := int(mm.call("get_province_at_world_pos", pos, true))
			_check(
				"Capital snap z=%.2f: %s (%d) picks self (got %d, not %d)" % [z, t["name"], pid, picked, int(t["not_cap"])],
				picked == pid
			)
		for cap_pid in caps:
			if not cents.has(cap_pid):
				continue
			var cpos: Vector2 = cents[cap_pid] as Vector2
			var cpicked := int(mm.call("get_province_at_world_pos", cpos, true))
			_check(
				"Capital snap z=%.2f: capital %d still picks self (got %d)" % [z, cap_pid, cpicked],
				cpicked == cap_pid
			)


func _test_unit_hitbox_and_max_zoom(mr: Node, cam: Camera2D) -> void:
	# Build chips at tactical zoom, then wait a frame so DemoUnitIcon nodes exist.
	cam.zoom = Vector2(2.5, 2.5)
	if mr.has_method("ensure_playable_front_chips"):
		mr.call("ensure_playable_front_chips", false)
	if mr.has_method("_update_unit_icons_for_test"):
		mr.call("_update_unit_icons_for_test")
	mr.call("_sync_unit_counter_paint", 2.5)
	await process_frame
	await process_frame
	# Find a live player land DemoUnitIcon_* to test exact painted-rect hit-box.
	var pnodes: Dictionary = mr.get("province_nodes")
	var icon_pids: Array = mr.get("_demo_unit_icon_pids")
	var target_icon: Node2D = null
	var target_fo: Object = null
	var target_pid := -1
	var fallback_icon: Node2D = null
	var fallback_fo: Object = null
	var fallback_pid := -1
	var scan_pids: Array = icon_pids.duplicate()
	for pid_k in pnodes.keys():
		if not scan_pids.has(pid_k) and not scan_pids.has(int(pid_k)):
			scan_pids.append(int(pid_k))
	for pid_v in scan_pids:
		var pid := int(pid_v)
		var icons: Array = mr.call("_iter_demo_unit_icons_at_pid", pid) as Array
		for c_v in icons:
			var ic := c_v as Node2D
			if ic == null or not is_instance_valid(ic):
				continue
			if bool(ic.get_meta("sea_nation_disk", false)):
				continue
			var fo: Object = mr.call("_formation_from_demo_icon", ic) as Object
			if fo == null or bool(mr.call("_formation_is_fleet_counter", fo)):
				continue
			if bool(mr.call("_formation_is_player_tag", fo)):
				target_icon = ic
				target_fo = fo
				target_pid = pid
				break
			if fallback_icon == null:
				fallback_icon = ic
				fallback_fo = fo
				fallback_pid = pid
		if target_icon != null:
			break
	if target_icon == null and fallback_icon != null:
		target_icon = fallback_icon
		target_fo = fallback_fo
		target_pid = fallback_pid
	print("  [INFO] HeadlessRc4bMapPickPerfTest: hit-box icon pid=%d icon_pids=%d" % [target_pid, icon_pids.size()])
	if target_icon == null:
		_fail("No player land DemoUnitIcon found for hit-box test")
		return

	for z in [2.5, 8.0, 14.0]:
		cam.zoom = Vector2(z, z)
		var chip_pos: Vector2 = target_icon.global_position
		cam.global_position = chip_pos
		mr.call("_sync_unit_counter_paint", z)
		target_icon.visible = true
		var s := float(maxf(target_icon.scale.x, target_icon.scale.y))
		var hit_in: Object = mr.call("_pick_drawn_land_air_body_at_world", chip_pos, z) as Object
		_check("Unit hit-box z=%.1f: click inside chip hits unit (pid=%d)" % [z, target_pid], hit_in != null)
		var spill_in := bool(mr.call("_empty_land_spill_is_on_chip", chip_pos, target_fo))
		_check("Unit spill z=%.1f: click inside chip returns true" % z, spill_in)
		# Click cleanly outside the 44x30 painted chip rect (e.g., 30 local px + 3u east)
		var outside_pt := chip_pos + Vector2(30.0 * s + 3.0, 0.0)
		var hit_out: Object = mr.call("_pick_drawn_land_air_body_at_world", outside_pt, z) as Object
		_check("Unit hit-box z=%.1f: click outside painted chip misses unit" % z, hit_out == null)
		var spill_out := bool(mr.call("_empty_land_spill_is_on_chip", outside_pt, target_fo))
		_check("Unit spill z=%.1f: click outside painted chip returns false" % z, not spill_out)
		var opened_out := bool(mr.call("_try_open_land_unit_at_world", outside_pt, false, true))
		_check("Unit click z=%.1f: outside painted chip falls through (chip_disk_only)" % z, not opened_out)
		var opened_in := bool(mr.call("_try_open_land_unit_at_world", chip_pos, false, true))
		_check("Unit click z=%.1f: inside painted chip opens unit" % z, opened_in)


func _test_unit_and_sea_scale_consistency(mr: Node, cam: Camera2D) -> void:
	for z in [0.45, 1.0, 2.5, 8.0]:
		cam.zoom = Vector2(z, z)
		mr.call("_sync_unit_counter_paint", z)
		var land_s := float(mr.call("_unit_counter_scale_for_zoom", z))
		var sea_s := float(mr.call("_sea_nation_counter_scale", 14.5, z))
		var ratio := maxf(land_s, sea_s) / maxf(minf(land_s, sea_s), 0.0001)
		_check(
			"Sea vs land counter scale z=%.2f consistent (land=%.3f sea=%.3f ratio=%.2f <= 1.60)" % [z, land_s, sea_s, ratio],
			ratio <= 1.60
		)
		# Check all live DemoUnitIcon_* scales against land_s (no ~4x outliers).
		var max_outlier := 1.0
		var pnodes: Dictionary = mr.get("province_nodes")
		for pid_v in mr.get("_demo_unit_icon_pids"):
			var pid := int(pid_v)
			if not pnodes.has(pid):
				continue
			var host: Node2D = pnodes[pid] as Node2D
			if host == null:
				continue
			for c in host.get_children():
				if c is Node2D and str(c.name).begins_with("DemoUnitIcon_"):
					var ic := c as Node2D
					var sc := maxf(ic.scale.x, ic.scale.y)
					if sc > 0.001:
						max_outlier = maxf(max_outlier, maxf(sc, land_s) / minf(sc, land_s))
		_check(
			"All DemoUnitIcon scales z=%.2f within 2.2x of land_s (max_ratio=%.2f)" % [z, max_outlier],
			max_outlier <= 2.2
		)


func _test_aabb_viewport_culling(mr: Node, mm: Node, cam: Camera2D) -> void:
	var cents: Dictionary = mr.get("province_centroids")
	var pnodes: Dictionary = mr.get("province_nodes")
	var aabbs: Dictionary = mr.get("_pick_aabb")
	# Collect central Italy provinces (710859..710965 that exist on board)
	var central_italy: Array[int] = []
	for pid in range(710859, 710966):
		if cents.has(pid) and pnodes.has(pid):
			central_italy.append(pid)
	_check("Central Italy provinces present (%d >= 10)" % central_italy.size(), central_italy.size() >= 10)
	if central_italy.is_empty():
		return

	# Center on average central Italy centroid
	var avg := Vector2.ZERO
	for pid in central_italy:
		avg += cents[pid] as Vector2
	avg /= float(central_italy.size())

	# 1) Synthetic non-full-height viewport rect whose bottom edge cuts just above a central Italy centroid
	#    while still intersecting its polygon AABB.
	var sample_pid := -1
	var sample_aabb := Rect2()
	for pid in central_italy:
		if aabbs.has(pid):
			var r: Rect2 = aabbs[pid] as Rect2
			if r.size.y >= 2.0:
				sample_pid = pid
				sample_aabb = r
				break
	if sample_pid >= 0:
		var c_pt: Vector2 = cents[sample_pid] as Vector2
		# Rect ends above the centroid (y = sample_aabb.position.y + 0.5), so centroid is OUTSIDE, AABB INTERSECTS.
		var top_y := sample_aabb.position.y - 200.0
		var cut_y := minf(c_pt.y - 0.5, sample_aabb.position.y + sample_aabb.size.y * 0.25)
		if cut_y > sample_aabb.position.y and cut_y < c_pt.y:
			var clip_rect := Rect2(sample_aabb.position.x - 100.0, top_y, sample_aabb.size.x + 200.0, cut_y - top_y)
			var hits: Array[int] = mm.call("get_provinces_intersecting_rect", clip_rect, 0.0)
			_check("AABB query keeps province %d when centroid is below clipped bottom edge" % sample_pid, hits.has(sample_pid))

	# 2) Live _sync_viewport_culling at Home (0.40), Operational (1.0), and Tactical (2.6)
	for z in [0.40, 1.0, 2.6]:
		cam.zoom = Vector2(z, z)
		cam.global_position = avg
		mr.call("_sync_viewport_culling", true)
		var view_rect: Rect2 = mr.call("_get_camera_world_rect", 0.25) as Rect2
		var cull_margin := 192.0
		view_rect = view_rect.grow(cull_margin)
		var in_view_it := 0
		var visible_in_view_it := 0
		for pid in central_italy:
			var r_it: Rect2 = aabbs.get(pid, Rect2(cents[pid] as Vector2, Vector2.ZERO)) as Rect2
			if not view_rect.intersects(r_it, true):
				continue
			in_view_it += 1
			var nd: Node2D = pnodes[pid] as Node2D
			if nd != null and nd.visible:
				visible_in_view_it += 1
		var total_visible := 0
		for pid_k in pnodes.keys():
			var nd: Node2D = pnodes[pid_k] as Node2D
			if nd != null and nd.visible:
				total_visible += 1
		_check(
			"Viewport cull z=%.2f: on-screen Italy 100%% visible (%d/%d), total_visible=%d/%d" % [z, visible_in_view_it, in_view_it, total_visible, pnodes.size()],
			in_view_it > 0 and visible_in_view_it == in_view_it and (z < 0.65 or total_visible < pnodes.size())
		)


func _count_visible_fills(pnodes: Dictionary) -> int:
	var n := 0
	for pid_k in pnodes.keys():
		var nd: Node2D = pnodes[pid_k] as Node2D
		if nd != null and is_instance_valid(nd) and nd.visible:
			n += 1
	return n


func _test_fix_r1_minimap_and_far_zoom(mr: Node, cam: Camera2D) -> void:
	var mini_src := _read_src("res://scripts/ui/map/MapMinimap.gd")
	_check("MapMinimap marks dirty on resize/visibility", mini_src.contains("NOTIFICATION_RESIZED") and mini_src.contains("NOTIFICATION_VISIBILITY_CHANGED"))
	_check("MapMinimap retries political dots until built", mini_src.contains("waiting_for_dots"))
	_check("MapMinimap clamps pink viewport rect", mini_src.contains("raw.intersection(bounds)"))

	var mini: Node = mr.get("_map_minimap") as Node
	_check("MapMinimap instance exists", mini != null and is_instance_valid(mini))
	if mini == null or not is_instance_valid(mini):
		return

	# Initial / deferred texture readiness: dirty flag must request a redraw even if the camera is still.
	mini.set("_minimap_drawn_once", false)
	mini.set("_minimap_dirty", false)
	mini.call("_process", 0.0)
	_check("Minimap redraws before its first completed draw", bool(mini.get("_minimap_dirty")))

	mini.set("_minimap_drawn_once", true)
	mini.set("_minimap_dirty", false)
	mini.notification(Control.NOTIFICATION_RESIZED)
	_check("Minimap dirty after resize", bool(mini.get("_minimap_dirty")))

	mini.set("_minimap_dirty", false)
	mini.notification(Control.NOTIFICATION_VISIBILITY_CHANGED)
	_check("Minimap dirty after visibility change", bool(mini.get("_minimap_dirty")))

	if mini.has_method("invalidate_political_cache"):
		mini.set("_minimap_dirty", false)
		mini.call("invalidate_political_cache")
		_check("Minimap dirty after political cache invalidation", bool(mini.get("_minimap_dirty")))

	var before_pos: Vector2 = mini.get("_last_cam_redraw_pos") as Vector2
	cam.global_position += Vector2(40.0, 0.0)
	mini.set("_minimap_dirty", false)
	mini.call("_process", 0.0)
	_check("Minimap dirty after camera movement", bool(mini.get("_minimap_dirty")) or (mini.get("_last_cam_redraw_pos") as Vector2).distance_squared_to(before_pos) > 0.25)

	var draw_area: Control = mini.get("_draw_area") as Control
	_check("Minimap draw area exists", draw_area != null)
	if draw_area == null:
		return

	for z in [0.035, 0.40, 1.0, 2.6]:
		cam.zoom = Vector2(z, z)
		if mini.has_method("set_lod_tier"):
			mini.call("set_lod_tier", 0)
		var xf: Dictionary = mini.call("_minimap_transform", draw_area.get_rect()) as Dictionary
		var vp_for_test := Vector2(1280, 800) if z <= 0.04 else Vector2.ZERO
		var vr: Rect2 = mini.call("clamped_viewport_indicator_rect", draw_area.get_rect(), xf, vp_for_test) as Rect2
		mini.set("_viewport_rect", vr)
		var bounds: Rect2 = draw_area.get_rect().grow(-1.0)
		if bounds.size.x < 1.0 or bounds.size.y < 1.0:
			bounds = draw_area.get_rect()
		var inside := (
			vr.size.x >= 0.0
			and vr.size.y >= 0.0
			and vr.position.x >= bounds.position.x - 0.05
			and vr.position.y >= bounds.position.y - 0.05
			and vr.end.x <= bounds.end.x + 0.05
			and vr.end.y <= bounds.end.y + 0.05
		)
		_check(
			"Pink viewport rect clamped inside minimap at z=%.3f rect=%s bounds=%s" % [z, str(vr), str(bounds)],
			inside
		)

	if mini.has_method("_ensure_political_dots"):
		mini.call("_ensure_political_dots")
	var dots: Array = mini.get("_political_dots") as Array
	_check("Minimap political dots populated after cache build (%d)" % dots.size(), dots.size() > 0)

	# Zoom in so fills cull, then zoom straight out to 0.035. First sync must restore every fill.
	var pnodes: Dictionary = mr.get("province_nodes")
	var cents: Dictionary = mr.get("province_centroids")
	var central_italy: Array[int] = []
	for pid in range(710859, 710966):
		if cents.has(pid) and pnodes.has(pid):
			central_italy.append(pid)
	cam.zoom = Vector2(2.6, 2.6)
	if not central_italy.is_empty():
		cam.global_position = cents[central_italy[0]] as Vector2
	mr.call("_sync_viewport_culling", true)
	var culled_visible := _count_visible_fills(pnodes)
	_check("Close zoom culls some fills before far zoom-out (%d/%d)" % [culled_visible, pnodes.size()], culled_visible < pnodes.size())

	mr.set("_viewport_cull_suspend_until_msec", Time.get_ticks_msec() + 5000)
	mr.set("_viewport_cull_hold_after_close", true)
	cam.zoom = Vector2(0.035, 0.035)
	mr.call("_sync_viewport_culling", true)
	var far_visible := _count_visible_fills(pnodes)
	var italy_visible := 0
	for pid in central_italy:
		var nd: Node2D = pnodes[pid] as Node2D
		if nd != null and nd.visible:
			italy_visible += 1
	_check(
		"First far-zoom sync at z=0.035 shows all fills (%d/%d), Italy %d/%d" % [far_visible, pnodes.size(), italy_visible, central_italy.size()],
		far_visible == pnodes.size() and italy_visible == central_italy.size() and pnodes.size() >= 3596
	)
	mr.set("_viewport_cull_suspend_until_msec", 0)
	mr.set("_viewport_cull_hold_after_close", false)
