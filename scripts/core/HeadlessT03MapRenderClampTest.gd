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
	_run_fix_r1_checks()


func _read_src(path: String) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	return f.get_as_text()


## Slice `func <name>` body (up to the next top-level func).
func _func_slice(src: String, fname: String) -> String:
	var needle := "func " + fname
	var i := src.find(needle)
	if i < 0:
		return ""
	var rest := src.substr(i)
	var lines := rest.split("\n")
	var out: PackedStringArray = PackedStringArray()
	out.append(lines[0])
	for k in range(1, lines.size()):
		var ln: String = lines[k]
		if ln.begins_with("func ") or ln.begins_with("static func "):
			break
		out.append(ln)
	return "\n".join(out)


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass(label)
	else:
		_fail(label)


## Fix R1: SupplyMapLayer route / compare / highlight strokes and MapRenderer
## hover / selection glow must stay clamped in screen px at close zoom.
func _run_fix_r1_checks() -> void:
	var close_zooms: Array[float] = [4.0, 8.0, 12.0]
	var hi_zooms: Array[float] = [8.0, 12.0]
	for z in close_zooms:
		# SupplyMapLayer._draw_single_route: military core (line_width 3u), trade core, trade underglow.
		var core := float(_LOD.call("supply_stroke_world_width", 3.0, z))
		_assert_px("fixr1 supply single core", core, z, 0.0, 6.0)
		var trade := float(_LOD.call("supply_stroke_world_width", maxf(1.0, 3.0 * 0.52), z))
		_assert_px("fixr1 supply trade core", trade, z, 0.0, 6.0)
		var under := float(_LOD.call("supply_stroke_world_width", maxf(core * 3.5, core + 1.2), z))
		_assert_px("fixr1 supply trade underglow", under, z, 0.0, 6.0)
		# SupplyMapLayer._draw_route_compare: core line_width*(2+pulse*0.5) up to 7.5u, halo x1.5.
		var cmp_core := float(_LOD.call("supply_stroke_world_width", 3.0 * 2.5, z))
		_assert_px("fixr1 supply compare core", cmp_core, z, 0.0, 6.0)
		var cmp_halo := float(_LOD.call("supply_stroke_world_width", cmp_core * 1.5, z))
		_assert_px("fixr1 supply compare halo", cmp_halo, z, 0.0, 6.0)
		# SupplyMapLayer._draw_route_highlight: core, halos x2.8 / x1.6, spine maxf(4.0, w*0.3).
		var hw := float(_LOD.call("supply_corridor_world_width", z))
		_assert_px("fixr1 supply highlight core", float(_LOD.call("supply_stroke_world_width", hw, z)), z, 0.0, 6.0)
		_assert_px("fixr1 supply highlight halo x2.8", float(_LOD.call("supply_stroke_world_width", hw * 2.8, z)), z, 0.0, 6.0)
		_assert_px("fixr1 supply highlight halo x1.6", float(_LOD.call("supply_stroke_world_width", hw * 1.6, z)), z, 0.0, 6.0)
		_assert_px("fixr1 supply highlight spine floor 4u", float(_LOD.call("supply_stroke_world_width", maxf(4.0, hw * 0.30), z)), z, 0.0, 6.0)
		# Route node rings (outer radius 6u) stay small.
		var nr := float(_LOD.call("supply_node_world_radius", 6.0, z))
		_assert_px("fixr1 supply node outer radius", nr, z, 0.0, 3.5)
		# Province supply outline rings (L overlay): core ~3.6u, glow ~3.6+4.8u.
		_assert_px("fixr1 supply outline core", float(_LOD.call("cap_world_width_screen_px", 3.6, z, 4.0)), z, 0.0, 4.0)
		_assert_px("fixr1 supply outline glow", float(_LOD.call("cap_world_width_screen_px", 8.4, z, 6.0)), z, 0.0, 6.0)
	# Mid/far zoom keeps authored widths (readable, unchanged).
	for z in [0.40, 0.78, 1.0]:
		var kept := float(_LOD.call("supply_stroke_world_width", 3.0, float(z)))
		if absf(kept - 3.0) > 0.0001:
			_fail("fixr1 supply authored width changed at z=%.2f (%.4f)" % [float(z), kept])
		else:
			_pass("fixr1 supply authored 3u kept at z=%.2f" % float(z))
	for z in hi_zooms:
		# MapRenderer hover: ensure glow = core + 3.5u extra; pulse glow 6.0u (+ pulse amplitude).
		var hcore := float(_LOD.call("hover_core_world_width", 2.8, z))
		_assert_px("fixr1 hover core", hcore, z, 0.0, 4.5)
		var hglow := float(_LOD.call("hover_glow_world_width", 2.8 + 3.5, z))
		_assert_px("fixr1 hover ensure glow (3.5u extra)", hglow, z, 0.0, 5.0)
		var pglow := float(_LOD.call("hover_glow_world_width", 6.0, z))
		_assert_px("fixr1 hover pulse glow (6.0u)", pglow, z, 0.0, 5.0)
		var pglow_pulsed := float(_LOD.call("hover_glow_world_width", pglow + 0.75, z))
		_assert_px("fixr1 hover pulse glow after pulse add", pglow_pulsed, z, 0.0, 5.0)
		var sw := float(_LOD.call("selection_highlight_world_width", z))
		_assert_px("fixr1 selection glow x1.8", float(_LOD.call("hover_glow_world_width", sw * 1.8, z)), z, 0.0, 5.0)
		_assert_px("fixr1 selection pulse glow x1.5", float(_LOD.call("hover_glow_world_width", sw * 1.5, z)), z, 0.0, 5.0)
		_assert_px("fixr1 compare preview glow 5.8u", float(_LOD.call("hover_glow_world_width", 5.8, z)), z, 0.0, 5.0)
		_assert_px("fixr1 compare candidate glow 4.1u", float(_LOD.call("hover_glow_world_width", 4.1, z)), z, 0.0, 5.0)

	var sml := _read_src("res://scripts/supply/SupplyMapLayer.gd")
	var ren := _read_src("res://scripts/map/MapRenderer.gd")
	var batch := _read_src("res://scripts/map/SupplyOutlineBatchLayer.gd")
	_check("fixr1 sources readable", sml != "" and ren != "" and batch != "")
	var single := _func_slice(sml, "_draw_single_route")
	_check("fixr1 _draw_single_route caps width", single.contains("_supply_screen_capped_width(w)") and single.contains("_supply_screen_capped_width(maxf(w * trade_corridor_underglow_width_mul"))
	var compare := _func_slice(sml, "_draw_route_compare")
	_check("fixr1 _draw_route_compare caps width", compare.contains("_supply_screen_capped_width(line_width * (2.0 + pulse * 0.5))") and compare.count("_supply_screen_capped_width(w * 1.5)") == 4)
	_check("fixr1 _draw_route_compare no raw 4.5/5.0 endpoint dots", not compare.contains(", 4.5, Color") and not compare.contains(", 5.0, Color"))
	var hl := _func_slice(sml, "_draw_route_highlight")
	_check("fixr1 _draw_route_highlight spine floor capped", hl.contains("_supply_screen_capped_width(maxf(4.0, w * 0.30))") and not hl.contains(", maxf(4.0, w * 0.30), true)"))
	_check("fixr1 _draw_route_highlight halos capped", hl.contains("_supply_screen_capped_width(w * 2.8)") and hl.contains("_supply_screen_capped_width(w * 1.6)"))
	var hov := _func_slice(ren, "_set_hover_outline")
	_check("fixr1 hover ensure glow extra clamped", hov.contains("_hover_glow_extra(width, 3.5)") and not hov.contains(NL_TAB3 + "3.5,"))
	var pulse := _func_slice(ren, "_update_outline_pulse")
	_check("fixr1 hover pulse glow 6.0 clamped", pulse.contains("_hover_glow_width(6.0)") and not pulse.contains(NL_TAB4 + "6.0,"))
	_check("fixr1 hover/selection pulse clamped after pulse add", pulse.contains("_clamp_polished_outline_screen(node, ProvinceMapVisuals.NODE_HOVER)") and pulse.contains("_clamp_polished_outline_screen(sel_node, ProvinceMapVisuals.NODE_SELECT)"))
	_check("fixr1 selection map-space glow clamped", _func_slice(ren, "_set_selection_outline").contains("_hover_glow_width(w * 1.8)"))
	_check("fixr1 supply corridor spine floor capped", not ren.contains("spine.width = maxf(4.0, w * 0.30)") and not ren.contains("_supply_corridor_spine.width = maxf(4.0, w * 0.30)"))
	_check("fixr1 supply outline batch rings capped", batch.contains("SUPPLY_OUTLINE_GLOW_SCREEN_PX_CAP") and batch.contains("SUPPLY_OUTLINE_CORE_SCREEN_PX_CAP") and not batch.contains("var hw_glow := scaled_w + glow_extra * width_scale"))


const NL_TAB3 := "\n\t\t\t"
const NL_TAB4 := "\n\t\t\t\t"
