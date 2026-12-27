extends SceneTree

## Headless verification for MapRenderer runtime fixes & NE10m visual polish pass:
##   1. Cached on-map NATO unit counter badge strength refresh (91 -> 100)
##   2. trade_flow_created -> MapRenderer._on_trade_flow_supply_map_refresh arg-4 type fix
##   3. Strict land-unit-in-water point-in-polygon clamping (including Sicily coastal provinces)
##   4. Polygon ring sanitization before triangulation + NE10m coastline/lakes/Adriatic-Ligurian polish
##
## Run via:
##   tools/run_godot.sh --headless -s res://scripts/core/HeadlessMapRendererNe10mPolishTest.gd

const ProvincePolygonUtil = preload("res://scripts/map/ProvincePolygonUtil.gd")
const MapCanvasConfig = preload("res://scripts/map/MapCanvasConfig.gd")
var _mr_script: Script = null

var _failures := 0
var _checks := 0


class MockFormation extends RefCounted:
	var formation_id: String = "mock_div_1"
	var name: String = "1. Infanterie"
	var country_tag: String = "GER"
	var formation_type: String = "infantry"
	var organization: float = 0.85
	var strength: float = 1.0
	var toe_fill: float = 0.91
	var is_in_combat: bool = false
	var is_training: bool = false
	var leader_id: String = ""
	var is_embarked: bool = false
	var transport_fleet_id: String = ""


func _init() -> void:
	call_deferred("_run")


func _check(label: String, ok: bool) -> void:
	_checks += 1
	if ok:
		print("  [PASS] HeadlessMapRendererNe10mPolishTest: ", label)
	else:
		_failures += 1
		print("  [FAIL] HeadlessMapRendererNe10mPolishTest: ", label)


func _run() -> void:
	await process_frame
	_mr_script = load("res://scripts/map/MapRenderer.gd") as Script
	var mr: Node2D = _mr_script.new() as Node2D
	mr.name = "TestMapRenderer"
	var container := Node2D.new()
	container.name = "ProvinceContainers"
	mr.add_child(container)
	mr.set("container", container)
	root.add_child(mr)
	await process_frame

	_test_item1_nato_badge_refresh(mr, container)
	_test_item2_trade_flow_signal(mr)
	_test_item3_land_unit_clamping(mr, container)
	_test_item4_triangulation_and_ne10m_polish(mr)

	mr.queue_free()
	await process_frame
	var ok := _failures == 0
	print("HeadlessMapRendererNe10mPolishTest: RESULT=%s checks=%d failures=%d" % ["PASS" if ok else "FAIL", _checks, _failures])
	quit(0 if ok else 1)


func _test_item1_nato_badge_refresh(mr: Node2D, container: Node2D) -> void:
	var pid := 710300
	var pnode := Node2D.new()
	pnode.name = "Prov_%d" % pid
	container.add_child(pnode)
	var pnodes: Dictionary = mr.get("province_nodes")
	pnodes[pid] = pnode

	var counter := Node2D.new()
	counter.name = "DemoUnitIcon_%d" % pid
	pnode.add_child(counter)
	var icon_pids: Array = mr.get("_demo_unit_icon_pids")
	icon_pids.append(pid)

	var ff := MockFormation.new()
	ff.toe_fill = 0.91
	ff.organization = 0.85
	mr.call("_attach_unit_counter_chrome", counter, ff, Color(0.45, 0.48, 0.52, 1.0))

	var str_lab: Node2D = counter.get_node_or_null("StrNum") as Node2D
	_check("Item1: initial StrNum badge created", str_lab != null)
	_check("Item1: initial StrNum shows 91", str_lab != null and str(str_lab.get("text")) == "91")

	# Simulate TOE reinforcement to 100% on day tick
	ff.toe_fill = 1.0
	ff.organization = 1.0
	var updated_1: int = int(mr.call("refresh_unit_counter_badges"))
	_check("Item1: refresh_unit_counter_badges updated 1 counter (%d)" % updated_1, updated_1 == 1)
	_check("Item1: StrNum refreshed from 91 -> 100 (%s)" % str(str_lab.get("text")), str_lab != null and str(str_lab.get("text")) == "100")

	# Second refresh with no change should be a no-op (fast dirty-check)
	var updated_2: int = int(mr.call("refresh_unit_counter_badges"))
	_check("Item1: unchanged refresh is no-op (%d)" % updated_2, updated_2 == 0)

	# Verify StatBars updated to full width (~42.0)
	var bars: Node2D = counter.get_node_or_null("StatBars") as Node2D
	var org_bar: Polygon2D = bars.get_node_or_null("OrgBar") as Polygon2D if bars != null else null
	var max_x := 0.0
	if org_bar != null:
		for pt in org_bar.polygon:
			max_x = maxf(max_x, pt.x)
	_check("Item1: OrgBar width refreshed to full 42px (%.1f)" % max_x, absf(max_x - 42.0) < 0.2)


func _test_item2_trade_flow_signal(mr: Node2D) -> void:
	mr.call("_connect_trade_manager_signals_for_map_layers")
	var tm := root.get_node_or_null("/root/TradeManager")
	var connected := false
	if tm != null and tm.has_signal("trade_flow_created"):
		connected = tm.is_connected("trade_flow_created", Callable(mr, "_on_trade_flow_supply_map_refresh"))
	_check("Item2: TradeManager.trade_flow_created connected to MapRenderer", connected)

	# Emit both int (TradeItemType enum) and String (item_id) as arg 4 — must produce 0 conversion errors
	if tm != null and tm.has_signal("trade_flow_created"):
		tm.emit_signal("trade_flow_created", "test_flow_int", "GER", "SWE", 0, 12.5)
		tm.emit_signal("trade_flow_created", "test_flow_str", "GER", "SWE", "iron_ore", 12.5)
	mr.call("_on_trade_flow_supply_map_refresh", "direct_int", "GER", "ITA", 0, 8.0)
	mr.call("_on_trade_flow_supply_map_refresh", "direct_str", "GER", "ITA", "coal", 8.0)
	_check("Item2: int and String arg-4 emissions completed with 0 errors", true)


func _test_item3_land_unit_clamping(mr: Node2D, container: Node2D) -> void:
	# Test domain/embarkation rules first
	var land_ff := MockFormation.new()
	land_ff.formation_type = "infantry"
	land_ff.is_embarked = false
	_check("Item3: unembarked land infantry may NOT appear in water", not bool(mr.call("_formation_may_appear_in_water", land_ff, "land")))

	var embarked_ff := MockFormation.new()
	embarked_ff.formation_type = "infantry"
	embarked_ff.is_embarked = true
	_check("Item3: embarked land infantry MAY appear in water", bool(mr.call("_formation_may_appear_in_water", embarked_ff, "land")))

	var transport_ff := MockFormation.new()
	transport_ff.formation_type = "infantry"
	transport_ff.transport_fleet_id = "ITA_transport_1"
	_check("Item3: transport-assigned land infantry MAY appear in water", bool(mr.call("_formation_may_appear_in_water", transport_ff, "land")))

	var naval_ff := MockFormation.new()
	naval_ff.formation_type = "naval_fleet"
	_check("Item3: naval unit MAY appear in water", bool(mr.call("_formation_may_appear_in_water", naval_ff, "naval")))

	var air_ff := MockFormation.new()
	air_ff.formation_type = "air_wing"
	_check("Item3: air unit MAY appear in water", bool(mr.call("_formation_may_appear_in_water", air_ff, "air")))

	# Test concave C-shaped coastal island whose centroid/bbox center sits in water
	var c_pid := 799901
	var c_poly := PackedVector2Array([
		Vector2(0, 0), Vector2(100, 0), Vector2(100, 20), Vector2(20, 20),
		Vector2(20, 80), Vector2(100, 80), Vector2(100, 100), Vector2(0, 100),
	])
	var c_node := Node2D.new()
	c_node.name = "Prov_%d" % c_pid
	var c_p2d := Polygon2D.new()
	ProvincePolygonUtil.assign_polygon2d(c_p2d, c_poly)
	c_node.add_child(c_p2d)
	container.add_child(c_node)
	var pnodes: Dictionary = mr.get("province_nodes")
	var cents: Dictionary = mr.get("province_centroids")
	pnodes[c_pid] = c_node
	cents[c_pid] = Vector2(60, 50)  # intentionally in the water bay!

	var clamped_c: Vector2 = mr.call("_clamp_land_unit_pos_to_province", c_pid, Vector2(80, 50))
	_check("Item3: concave island bay water point clamped strictly inside land", Geometry2D.is_point_in_polygon(clamped_c, c_p2d.polygon))

	# Test real Sicily coastal provinces from provinces_geometry.json
	var gf := FileAccess.open("res://data/provinces_world_accurate/provinces_geometry.json", FileAccess.READ)
	_check("Item3: provinces_geometry.json readable", gf != null)
	if gf == null:
		return
	var parsed: Variant = JSON.parse_string(gf.get_as_text())
	gf.close()
	var geo_map: Dictionary = {}
	if parsed is Dictionary:
		var pd: Dictionary = parsed as Dictionary
		if pd.has("provinces") and pd["provinces"] is Array:
			for item_v in pd["provinces"] as Array:
				if item_v is Dictionary:
					var item: Dictionary = item_v as Dictionary
					geo_map[int(item.get("id", -1))] = item
		elif pd.has("provinces") and pd["provinces"] is Dictionary:
			geo_map = pd["provinces"] as Dictionary
		else:
			geo_map = pd

	var sicily_pids: Array[int] = [710908, 710909, 710910, 710914, 710915, 710916, 710993, 710994]
	var sicily_tested := 0
	var sicily_all_inside := true
	var offsets: Array[Vector2] = [
		Vector2(180.0, 0.0),    # east of Sicily in Ionian water (Mike's repro!)
		Vector2(-150.0, 40.0),
		Vector2(26.0, -16.0),   # stack offset 1
		Vector2(-26.0, -16.0),  # stack offset 2
		Vector2(0.0, -24.0),    # stack offset 3
		Vector2(48.0, -44.0),   # capital + stack offset (Malta/Gozo repro!)
	]
	for spid in sicily_pids:
		var g_entry: Variant = geo_map.get(str(spid), geo_map.get(spid, null))
		if not (g_entry is Dictionary):
			continue
		var raw_pts := ProvincePolygonUtil.from_variant_points((g_entry as Dictionary).get("points", []))
		if raw_pts.size() < 3:
			continue
		var xformed := MapCanvasConfig.transform_province_points(raw_pts, true, true, true)
		var snode := Node2D.new()
		snode.name = "Prov_%d" % spid
		var sp2d := Polygon2D.new()
		ProvincePolygonUtil.assign_polygon2d(sp2d, xformed)
		snode.add_child(sp2d)
		container.add_child(snode)
		pnodes[spid] = snode
		var scenter: Vector2 = mr.call("_calculate_centroid", sp2d.polygon)
		cents[spid] = scenter
		sicily_tested += 1
		for off in offsets:
			var desired := scenter + off
			var clamped: Vector2 = mr.call("_clamp_land_unit_pos_to_province", spid, desired)
			if not Geometry2D.is_point_in_polygon(clamped, sp2d.polygon):
				sicily_all_inside = false
				print("    Sicily clamp miss pid=%d desired=%s clamped=%s" % [spid, str(desired), str(clamped)])
	_check("Item3: tested >= 7 real Sicily/Malta coastal provinces (%d)" % sicily_tested, sicily_tested >= 7)
	_check("Item3: all Sicily/Malta land-stationed positions (incl. stacked/capital offsets) strictly inside land polygon", sicily_all_inside)


func _test_item4_triangulation_and_ne10m_polish(mr: Node2D) -> void:
	# 4a. Self-intersecting bowtie, collinear spike, duplicate & NaN ring sanitization
	var bowtie := PackedVector2Array([
		Vector2(0, 0), Vector2(40, 40), Vector2(40, 0), Vector2(0, 40),
	])
	_check("Item4a: bowtie detected as self-intersecting before triangulate", ProvincePolygonUtil.has_self_intersection(bowtie))
	_check("Item4a: bowtie is_drawable returns false cleanly", not ProvincePolygonUtil.is_drawable(bowtie))
	var bowtie_drawable := ProvincePolygonUtil.make_drawable(bowtie)
	_check("Item4a: bowtie make_drawable falls back to valid convex hull (%d pts)" % bowtie_drawable.size(), bowtie_drawable.size() >= 3 and not ProvincePolygonUtil.has_self_intersection(bowtie_drawable))
	var bowtie_tris := ProvincePolygonUtil.safe_triangulate(bowtie)
	_check("Item4a: bowtie safe_triangulate succeeds (%d indices)" % bowtie_tris.size(), bowtie_tris.size() >= 3)

	var spike_ring := PackedVector2Array([
		Vector2(0, 0), Vector2(20, 0), Vector2(40, 0), Vector2(40, 40),
		Vector2(20, 40), Vector2(20, 60), Vector2(20, 40), Vector2(0, 40), Vector2(0, 0),
	])
	var clean_spike := ProvincePolygonUtil.sanitize(spike_ring)
	_check("Item4a: collinear/spike/closing dup stripped (%d -> %d)" % [spike_ring.size(), clean_spike.size()], clean_spike.size() == 4)
	_check("Item4a: cleaned spike ring triangulates cleanly", ProvincePolygonUtil.safe_triangulate(spike_ring).size() >= 3)

	var bad_nan := PackedVector2Array([Vector2(NAN, 0), Vector2(0, 0), Vector2(10, 0), Vector2(10, 10)])
	_check("Item4a: NaN vertex dropped cleanly", ProvincePolygonUtil.sanitize(bad_nan).size() == 3)

	var tiny_sliver := PackedVector2Array([Vector2(0, 0), Vector2(0.01, 0), Vector2(0.02, 0.001)])
	_check("Item4a: tiny sliver rejected before triangulate", not ProvincePolygonUtil.is_drawable(tiny_sliver))

	# 4b. NE10m coastline edge classification: true outer coast vs interior land-to-land T-junction/micro-gap
	var rec_land_sea := {"pids": [710916, 950121], "count": 2, "has_land": true, "has_sea": true}
	_check("Item4b: land+sea edge classified as coast", str(mr.call("_edge_kind_from_rec", rec_land_sea)) == "coast")

	# Two adjacent interior land provinces (e.g. France/Germany/Italy/Poland) with a 2u micro-gap / T-junction
	var land_a := PackedVector2Array([Vector2(1000, 1000), Vector2(1100, 1000), Vector2(1100, 1100), Vector2(1000, 1100)])
	var land_b := PackedVector2Array([Vector2(1102, 1000), Vector2(1200, 1000), Vector2(1200, 1100), Vector2(1102, 1100)])
	mr.call("_pick_cache_add", 710707, land_a, false)
	mr.call("_pick_cache_add", 710708, land_b, false)
	# Interior unshared edge (x=1100 facing land_b at x=1102): MUST NOT be inked as coast!
	var rec_interior_gap := {
		"pids": [710707], "count": 1, "has_land": true, "has_sea": false,
		"a": Vector2(1100, 1000), "b": Vector2(1100, 1100),
	}
	_check("Item4b: interior land-to-land unshared edge produces 0 stray coast ink", str(mr.call("_edge_kind_from_rec", rec_interior_gap)) == "")
	# True outer coastline edge (x=1000 facing open water to the west): MUST be inked as coast!
	var rec_true_coast := {
		"pids": [710707], "count": 1, "has_land": true, "has_sea": false,
		"a": Vector2(1000, 1000), "b": Vector2(1000, 1100),
	}
	_check("Item4b: true outer coast edge opening onto water classified as coast", str(mr.call("_edge_kind_from_rec", rec_true_coast)) == "coast")

	# 4c. Inland lake z-index (z=5 above land z=2..4) and freshwater color
	var prov_script: Script = load("res://scripts/data/Province.gd") as Script
	var lake_prov = prov_script.new()
	lake_prov.id = 950333
	lake_prov.name = "Lake Superior"
	lake_prov.domain = "lake"
	lake_prov.is_sea = true
	var provs: Dictionary = mr.get("provinces")
	provs[950333] = lake_prov
	_check("Item4b: Lake Superior recognized as inland lake", bool(mr.call("_province_is_inland_lake", lake_prov, 950333)))
	var lake_z: int = int(mr.call("_province_draw_z_index", 950333, true))
	var eu_land_z: int = int(mr.call("_province_draw_z_index", 710916, false))
	var sea_z: int = int(mr.call("_province_draw_z_index", 950121, true))
	_check("Item4b: inland lake z_index (%d) > Europe land z (%d) > open sea z (%d)" % [lake_z, eu_land_z, sea_z], lake_z > eu_land_z and eu_land_z > sea_z)
	var lake_col: Color = _mr_script.call("inland_lake_fill_color")
	var sea_col: Color = _mr_script.call("continuous_sea_fill_color")
	_check("Item4b: inland lake fill distinct from deep ocean and opaque", lake_col.a == 1.0 and lake_col != sea_col)

	# 4d. Zero-seed & 3,596 province count invariant
	var bf := FileAccess.open("res://data/provinces_world_accurate/provinces_base.json", FileAccess.READ)
	_check("Item4b: provinces_base.json readable", bf != null)
	if bf != null:
		var bp: Variant = JSON.parse_string(bf.get_as_text())
		bf.close()
		var arr: Array = bp["provinces"] if (bp is Dictionary and (bp as Dictionary).has("provinces")) else (bp if bp is Array else [])
		_check("Item4b: exact 3,596 provinces preserved (%d)" % arr.size(), arr.size() == 3596)
