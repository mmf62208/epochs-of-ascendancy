# scripts/core/HeadlessWave3TopologyRiversAlpineTest.gd
## Ship Wave 3 headless regression suite:
## 1. Crete & Aegean NE10m coastline/sliver cleanup & triangulation sanity
## 2. South Sinai Western-Desert spike & blocky China polygon cleanup
## 3. Continuous NE10m river layer (Po, Rhine, Danube, Nile, Loire, Volga, Yangtze)
## 4. Sea-zone NE10m coastline clipping & land-unit-in-water clamping intact
## 5. Alpine terrain audit (provinces_base.json + province_terrain_layer.json)
extends SceneTree

const BASE_PATH := "res://data/provinces_world_accurate/provinces_base.json"
const GEO_PATH := "res://data/provinces_world_accurate/provinces_geometry.json"
const TERR_PATH := "res://data/provinces_world_accurate/province_terrain_layer.json"

var _fails: PackedStringArray = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		printerr("FAIL: ", msg)
	else:
		print("PASS: ", msg)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	var base_by_id := _load_base_by_id()
	var geo_by_id := _load_geo_with_wave3_overrides()
	_check(base_by_id.size() == 3596, "3,596 provinces preserved in provinces_base.json (got %d)" % base_by_id.size())
	_check(geo_by_id.size() == 3596, "3,596 provinces preserved in geometry (got %d)" % geo_by_id.size())

	_test_crete_and_aegean(geo_by_id)
	_test_south_sinai_and_china(geo_by_id)
	_test_continuous_rivers()
	_test_sea_zone_clipping_and_land_clamp(geo_by_id)
	_test_alpine_terrain(base_by_id)
	_test_china_city_fix_r1(geo_by_id)

	if _fails.is_empty():
		print("HeadlessWave3TopologyRiversAlpineTest: ALL PASS")
		quit(0)
	else:
		printerr("HeadlessWave3TopologyRiversAlpineTest: FAILED (%d)" % _fails.size())
		quit(1)


func _load_json(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var j := JSON.new()
	var err := j.parse(f.get_as_text())
	f.close()
	if err != OK or typeof(j.data) != TYPE_DICTIONARY:
		return {}
	return j.data as Dictionary


func _load_base_by_id() -> Dictionary:
	var out: Dictionary = {}
	var d := _load_json(BASE_PATH)
	for p_v in d.get("provinces", []):
		if typeof(p_v) == TYPE_DICTIONARY:
			var p: Dictionary = p_v
			out[int(p.get("id", 0))] = p
	return out


func _load_geo_with_wave3_overrides() -> Dictionary:
	var out: Dictionary = {}
	var d := _load_json(GEO_PATH)
	for g_v in d.get("provinces", []):
		if typeof(g_v) == TYPE_DICTIONARY:
			var g: Dictionary = g_v
			out[int(g.get("id", 0))] = g
	var sl_script: Script = load("res://scripts/core/ScenarioLoader.gd")
	_check(sl_script != null, "ScenarioLoader.gd loads cleanly")
	if sl_script != null:
		var applied := int(sl_script.call("apply_wave3_geometry_overrides", out, "provinces_world_accurate"))
		_check(applied >= 80, "Wave 3 geometry overrides applied (%d >= 80)" % applied)
	return out


func _pts_of(g: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for pt_v in g.get("points", []):
		if typeof(pt_v) == TYPE_ARRAY and (pt_v as Array).size() >= 2:
			var a: Array = pt_v
			out.append(Vector2(float(a[0]), float(a[1])))
	return out


func _poly_area(pts: PackedVector2Array) -> float:
	var a := 0.0
	var n := pts.size()
	for i in range(n):
		var p1 := pts[i]
		var p2 := pts[(i + 1) % n]
		a += p1.x * p2.y - p2.x * p1.y
	return absf(a) * 0.5


func _test_crete_and_aegean(geo_by_id: Dictionary) -> void:
	var poly_util: Script = load("res://scripts/map/ProvincePolygonUtil.gd")
	_check(poly_util != null, "ProvincePolygonUtil.gd loads cleanly")
	var crete_aegean_ids := [710585, 710586, 710587, 710588, 710589, 710590, 710591, 710592, 710613, 710622]
	var tri_fails := 0
	for pid in crete_aegean_ids:
		var g: Dictionary = geo_by_id.get(pid, {})
		var pts := _pts_of(g)
		var drawable: PackedVector2Array = poly_util.call("make_drawable", pts) if poly_util != null else pts
		var tris := Geometry2D.triangulate_polygon(drawable)
		if drawable.size() < 16 or tris.is_empty():
			tri_fails += 1
		var anchor_v: Variant = g.get("label_anchor", [])
		if typeof(anchor_v) == TYPE_ARRAY and (anchor_v as Array).size() >= 2:
			var aa: Array = anchor_v
			var ap := Vector2(float(aa[0]), float(aa[1]))
			_check(Geometry2D.is_point_in_polygon(ap, pts), "Crete/Aegean %d label_anchor inside polygon" % pid)
	_check(tri_fails == 0, "All 10 Crete & Aegean polygons triangulate cleanly (fails=%d)" % tri_fails)
	var euboea_pts := _pts_of(geo_by_id.get(710622, {}))
	_check(euboea_pts.size() >= 80, "Euboea (710622) has NE10m coastline fidelity (%d >= 80 verts)" % euboea_pts.size())


func _test_south_sinai_and_china(geo_by_id: Dictionary) -> void:
	# South Sinai (903360) Western Desert spike removed
	var sinai: Dictionary = geo_by_id.get(903360, {})
	var spts := _pts_of(sinai)
	var min_x := 1e9
	var max_x := -1e9
	for p in spts:
		min_x = minf(min_x, p.x)
		max_x = maxf(max_x, p.x)
	var sinai_w := max_x - min_x
	_check(min_x >= 4815.0, "South Sinai (903360) Western Desert spike removed (min_x=%.1f >= 4815.0)" % min_x)
	_check(sinai_w <= 80.0, "South Sinai (903360) width compact (%.1f <= 80.0)" % sinai_w)
	_check(not Geometry2D.triangulate_polygon(spts).is_empty(), "South Sinai (903360) triangulates cleanly")

	# China formerly degenerate 4-vertex city slivers expanded & triangulating cleanly
	var china_cities := [906009, 906010, 906011, 906017, 906018]
	for pid in china_cities:
		var pts := _pts_of(geo_by_id.get(pid, {}))
		var area := _poly_area(pts)
		_check(pts.size() >= 16 and area >= 60.0 and not Geometry2D.triangulate_polygon(pts).is_empty(),
			"China city %d cleaned (verts=%d, area=%.1f)" % [pid, pts.size(), area])

	# Smoothed blocky China polygons triangulate cleanly
	for pid in [906128, 906129, 902598, 902634]:
		var pts := _pts_of(geo_by_id.get(pid, {}))
		_check(pts.size() >= 20 and not Geometry2D.triangulate_polygon(pts).is_empty(),
			"China province %d triangulates cleanly (verts=%d)" % [pid, pts.size()])


func _test_continuous_rivers() -> void:
	var river_script: Script = load("res://scripts/map/WorldRiverLayer.gd")
	_check(river_script != null, "WorldRiverLayer.gd loads cleanly")
	if river_script == null:
		return
	var layer := Node2D.new()
	layer.set_script(river_script)
	var count := int(layer.call("load_world_rivers", true, true))
	_check(count >= 500, "WorldRiverLayer loaded continuous NE10m rivers (%d >= 500)" % count)
	var required_rivers := ["Po", "Rhine", "Danube", "Nile", "Loire", "Volga", "Yangtze"]
	for rname in required_rivers:
		var present := bool(layer.call("has_river_named", rname))
		var polys: Array = layer.call("get_river_polylines", rname)
		var total_pts := 0
		for pv in polys:
			total_pts += (pv as PackedVector2Array).size()
		_check(present and total_pts >= 20, "Continuous river '%s' present (polylines=%d, pts=%d)" % [rname, polys.size(), total_pts])
	layer.free()


func _test_sea_zone_clipping_and_land_clamp(geo_by_id: Dictionary) -> void:
	var clipped_seas := 0
	var sea_tri_fails := 0
	for pid_v in geo_by_id.keys():
		var g: Dictionary = geo_by_id[pid_v]
		var meta: Dictionary = g.get("meta", {}) if typeof(g.get("meta", {})) == TYPE_DICTIONARY else {}
		if str(meta.get("wave3_polish", "")) == "sea_ne10m_clip":
			clipped_seas += 1
			var pts := _pts_of(g)
			if pts.size() < 12 or Geometry2D.triangulate_polygon(pts).is_empty():
				sea_tri_fails += 1
	_check(clipped_seas >= 40, "Coastal sea zones clipped to NE10m coastlines (%d >= 40)" % clipped_seas)
	_check(sea_tri_fails == 0, "All clipped sea zones triangulate cleanly (fails=%d)" % sea_tri_fails)

	# Verify Crete & Sicily land polygons keep land-unit clamping strictly inside land
	var mr_script: Script = load("res://scripts/map/MapRenderer.gd")
	_check(mr_script != null, "MapRenderer.gd loads cleanly")
	if mr_script != null:
		var mr: Node2D = mr_script.new() as Node2D
		var container := Node2D.new()
		container.name = "ProvinceContainers"
		mr.add_child(container)
		mr.set("container", container)
		root.add_child(mr)
		var pnodes: Dictionary = mr.get("province_nodes")
		for pid in [710589, 710592, 710908]:
			var pts := _pts_of(geo_by_id.get(pid, {}))
			var xformed := MapCanvasConfig.transform_province_points(pts, true, true, true)
			var snode := Node2D.new()
			snode.name = "Prov_%d" % pid
			var sp2d := Polygon2D.new()
			sp2d.polygon = xformed
			snode.add_child(sp2d)
			container.add_child(snode)
			pnodes[pid] = snode
		for pid in [710589, 710592, 710908]:
			var pts := _pts_of(geo_by_id.get(pid, {}))
			var xformed := MapCanvasConfig.transform_province_points(pts, true, true, true)
			var bad_water_pt := xformed[0] + Vector2(120.0, 90.0)
			var clamped: Vector2 = mr.call("_clamp_land_unit_pos_to_province", pid, bad_water_pt)
			_check(Geometry2D.is_point_in_polygon(clamped, xformed),
				"Land-unit-in-water clamp keeps province %d strictly inside land" % pid)
		mr.free()


func _test_alpine_terrain(base_by_id: Dictionary) -> void:
	var terr_doc := _load_json(TERR_PATH)
	var terr_map: Dictionary = terr_doc.get("provinces", {})
	var expected_mountains := {
		710922: "Bolzano-Bozen",
		710867: "Valle d'Aosta",
		710923: "Trento",
		710875: "Sondrio",
		710926: "Belluno",
		710024: "Oberkärnten",
		710041: "Innsbruck",
		710045: "Bludenz-Bregenzer Wald",
		710144: "Ticino",
		710139: "Uri",
		710796: "Hautes-Alpes",
		710216: "Garmisch-Partenkirchen",
		711243: "Gorenjska",
	}
	for pid in expected_mountains.keys():
		var base_t := str((base_by_id.get(pid, {}) as Dictionary).get("terrain", ""))
		var layer_t := str((terr_map.get(str(pid), {}) as Dictionary).get("terrain", ""))
		_check(base_t == "mountains" and layer_t == "mountains",
			"Alpine %d (%s) tagged mountains in base & layer (base=%s, layer=%s)" % [pid, expected_mountains[pid], base_t, layer_t])

	var expected_hills := {
		710864: "Cuneo",
		710873: "Como",
		710023: "Klagenfurt-Villach",
		710122: "Bern",
		710790: "Isère",
	}
	for pid in expected_hills.keys():
		var base_t := str((base_by_id.get(pid, {}) as Dictionary).get("terrain", ""))
		var layer_t := str((terr_map.get(str(pid), {}) as Dictionary).get("terrain", ""))
		_check(base_t == "hills" and layer_t == "hills",
			"Pre-Alpine %d (%s) tagged hills in base & layer (base=%s, layer=%s)" % [pid, expected_hills[pid], base_t, layer_t])

func _long_reversed_edges(pts: PackedVector2Array, tol: float = 0.35, min_len: float = 1.2) -> int:
	var n := pts.size()
	var hits := 0
	for i in range(n):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % n]
		if a.distance_to(b) < min_len:
			continue
		for j in range(i + 1, n):
			var c: Vector2 = pts[j]
			var d: Vector2 = pts[(j + 1) % n]
			if c.distance_to(d) < min_len:
				continue
			if a.distance_to(d) <= tol and b.distance_to(c) <= tol:
				hits += 1
	return hits


func _test_china_city_fix_r1(geo_by_id: Dictionary) -> void:
	var cities := [906009, 906010, 906011, 906017, 906018]
	var hosts := [902521, 906121, 906117, 906118]
	var city_rev := 0
	var city_tri := 0
	for pid in cities:
		var pts := _pts_of(geo_by_id.get(pid, {}))
		var area := _poly_area(pts)
		city_rev += _long_reversed_edges(pts)
		var tris := Geometry2D.triangulate_polygon(pts)
		if pts.size() < 16 or area < 60.0 or tris.is_empty():
			city_tri += 1
		var c := Vector2.ZERO
		for p in pts:
			c += p
		c /= float(maxi(pts.size(), 1))
		_check(Geometry2D.is_point_in_polygon(c, pts), "China city %d vertex-average lies inside its polygon" % pid)
	_check(city_rev == 0, "China city polygons have zero interior bridge/chord reversed-edge pairs (hits=%d)" % city_rev)
	_check(city_tri == 0, "China city polygons triangulate cleanly with area >= 60 (fails=%d)" % city_tri)

	var overlap_hits := 0
	for cid in cities:
		var cpts := _pts_of(geo_by_id.get(cid, {}))
		for oid_v in geo_by_id.keys():
			var oid := int(oid_v)
			if oid == cid:
				continue
			var opts := _pts_of(geo_by_id.get(oid, {}))
			if opts.size() < 3 or cpts.size() < 3:
				continue
			var pieces: Array = Geometry2D.intersect_polygons(cpts, opts)
			var area := 0.0
			for piece_v in pieces:
				area += _poly_area(piece_v as PackedVector2Array)
			if area > 0.05:
				# Cities are drawn on top of a hole-free host. Overlap with that host is expected.
				var host_ok: bool = (cid in [906009, 906010, 906011] and oid == 902521) or (cid == 906017 and oid == 906121)
				if host_ok:
					continue
				overlap_hits += 1
				printerr("overlap ", cid, " ", oid, " ", area)
	_check(overlap_hits == 0, "Five China cities have zero pairwise overlap with neighboring polygons (hits=%d)" % overlap_hits)

	var cross_hits := 0
	for hid in hosts:
		var hpts := _pts_of(geo_by_id.get(hid, {}))
		var n := hpts.size()
		for i in range(n):
			var a: Vector2 = hpts[i]
			var b: Vector2 = hpts[(i + 1) % n]
			if a.distance_to(b) < 8.0:
				continue
			var reversed := false
			for j in range(n):
				if j == i:
					continue
				var c: Vector2 = hpts[j]
				var d: Vector2 = hpts[(j + 1) % n]
				if a.distance_to(d) <= 0.4 and b.distance_to(c) <= 0.4:
					reversed = true
					break
			if not reversed:
				continue
			var mid := (a + b) * 0.5
			for cid in cities:
				var cpts := _pts_of(geo_by_id.get(cid, {}))
				if Geometry2D.is_point_in_polygon(mid, cpts):
					cross_hits += 1
	_check(cross_hits == 0, "Host keyhole seams do not cross China city interiors (hits=%d)" % cross_hits)

	var host_rev := 0
	for hid in hosts:
		var hpts := _pts_of(geo_by_id.get(hid, {}))
		host_rev += _long_reversed_edges(hpts)
		_check(not Geometry2D.triangulate_polygon(hpts).is_empty(), "China host %d triangulates cleanly" % hid)
	_check(host_rev == 0, "China host polygons have zero keyhole bridge/chord reversed-edge pairs (hits=%d)" % host_rev)

	var north_mismatch := 0
	var north_seen := 0
	for pid in [902564, 902505]:
		var pts := _pts_of(geo_by_id.get(pid, {}))
		for p in pts:
			if p.x >= 6738.0 and p.x <= 6806.0 and absf(p.y - 1411.50) <= 0.03:
				north_seen += 1
			elif p.x >= 6738.0 and p.x <= 6806.0 and absf(p.y - 1411.48) <= 0.012:
				north_mismatch += 1
	_check(north_seen >= 3 and north_mismatch == 0, "Yangtze-mouth stray hairline closed: shared boundary y=1411.50 (seen=%d mismatch=%d)" % [north_seen, north_mismatch])
