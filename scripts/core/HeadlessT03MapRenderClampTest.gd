extends SceneTree

## T0-3: screen-space stroke clamps + capture frontier invalidation (no 3520 board).
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessT03MapRenderClampTest.gd
##
## Do not preload MapZoomLOD at parse time — that compiles the map class graph
## before autoloads exist (MapManager) and prints SCRIPT ERROR.

var _failures := 0
var _LOD: GDScript = null


func _init() -> void:
	call_deferred("_start")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT03MapRenderClampTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT03MapRenderClampTest: ", msg)


func _start() -> void:
	await process_frame
	await process_frame
	_LOD = load("res://scripts/map/MapZoomLOD.gd") as GDScript
	if _LOD == null:
		_fail("MapZoomLOD.gd failed to load")
		_finish()
		return
	_run()
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessT03MapRenderClampTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT03MapRenderClampTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _assert_px(label: String, world_w: float, zoom: float, lo: float, hi: float) -> void:
	var px := float(_LOD.call("screen_px_from_world_width", world_w, zoom))
	if px + 0.05 < lo or px - 0.05 > hi:
		_fail("%s z=%.2f world=%.4f screen=%.3f not in [%.2f, %.2f]" % [label, zoom, world_w, px, lo, hi])
	else:
		_pass("%s z=%.2f screen=%.2f" % [label, zoom, px])


func _run() -> void:
	var zooms: Array[float] = [0.40, 0.78, 1.00, 2.50, 4.00, 8.00]
	var supply_min := float(_LOD.SUPPLY_CORRIDOR_SCREEN_PX_MIN)
	var supply_max := float(_LOD.SUPPLY_CORRIDOR_SCREEN_PX_MAX)
	var border_min := float(_LOD.COUNTRY_BORDER_SCREEN_PX_MIN)
	var border_max := float(_LOD.COUNTRY_BORDER_SCREEN_PX_MAX)
	var sel_min := float(_LOD.SELECTION_HIGHLIGHT_SCREEN_PX_MIN)
	var sel_max := float(_LOD.SELECTION_HIGHLIGHT_SCREEN_PX_MAX)
	var banner_font := int(_LOD.BATTLE_BANNER_FONT_PX)
	var banner_px := float(_LOD.BATTLE_BANNER_SCREEN_PX)
	var tactical: int = _LOD.Tier.TACTICAL
	var strategic: int = _LOD.Tier.STRATEGIC
	for z in zooms:
		_assert_px(
			"supply",
			float(_LOD.call("supply_corridor_world_width", z)),
			z,
			supply_min,
			supply_max,
		)
		_assert_px(
			"border",
			float(_LOD.call("country_border_world_width", tactical, z)),
			z,
			border_min,
			border_max,
		)
		_assert_px(
			"select",
			float(_LOD.call("selection_highlight_world_width", z)),
			z,
			sel_min,
			sel_max,
		)
		var sc := float(_LOD.call("battle_banner_node_scale", z))
		var on_screen := float(banner_font) * z * sc
		if absf(on_screen - banner_px) > 0.2:
			_fail("banner z=%.2f on_screen=%.2f" % [z, on_screen])
		else:
			_pass("banner z=%.2f on_screen=%.2f" % [z, on_screen])

	var close_w := float(_LOD.call("supply_corridor_world_width", 4.0))
	var home_w := float(_LOD.call("supply_corridor_world_width", 0.40))
	if close_w >= home_w or close_w >= 24.0:
		_fail("supply close world width %.4f not thinner than Home %.4f / 24u floor" % [close_w, home_w])
	else:
		_pass("supply inverse-scale close=%.4f home=%.4f" % [close_w, home_w])

	if not bool(_LOD.call("capture_invalidates_shared_edge", "FRA", "ITA", "FRA")):
		_fail("ITA capture of FRA-internal edge should invalidate")
	else:
		_pass("ITA capture invalidates FRA-internal frontier")
	if not bool(_LOD.call("capture_invalidates_shared_edge", "ITA", "FRA", "ITA")):
		_fail("FRA capture of Torino should invalidate ITA-internal edge")
	else:
		_pass("FRA capture of Torino invalidates")
	if str(_LOD.call("live_frontier_tag", "ITA", "FRA")) != "ITA":
		_fail("frontier tag must follow controller, not legal owner")
	else:
		_pass("frontier tag uses controller")

	var s32 := float(_LOD.call("unit_sprite_local_scale_for_tex_px", 32.0))
	var s64 := float(_LOD.call("unit_sprite_local_scale_for_tex_px", 64.0))
	if not bool(_LOD.call("unit_scales_consistent", s32 * 32.0, s64 * 64.0)):
		_fail("32px vs 64px sprites painted at different sizes")
	else:
		_pass("unit sprite 32/64 paint consistent")
	if bool(_LOD.call("unit_scales_consistent", 1.0, 3.0)):
		_fail("3x outlier should fail consistency")
	else:
		_pass("3x outlier rejected")

	if not bool(_LOD.call("cull_fills_on_accurate_board", tactical, 2.0)):
		_fail("tactical should cull fills on accurate board")
	else:
		_pass("tactical fill cull")
	if bool(_LOD.call("cull_fills_on_accurate_board", strategic, 0.40)):
		_fail("Home/strategic must not cull fills (blanked Europe)")
	else:
		_pass("Home fills stay painted")

	var a := Vector2(0, 0)
	var b := Vector2(10, 0)
	var on := Rect2(-1, -1, 20, 20)
	var off := Rect2(50, 50, 10, 10)
	if not bool(_LOD.call("segment_aabb_intersects_rect", a, b, on)):
		_fail("in-view segment should intersect")
	elif bool(_LOD.call("segment_aabb_intersects_rect", a, b, off)):
		_fail("off-screen segment should miss")
	else:
		_pass("viewport segment cull")
