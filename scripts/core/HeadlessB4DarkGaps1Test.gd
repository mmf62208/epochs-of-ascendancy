extends SceneTree

## B4 dark-gap fill. Interior points of enclosed holes that were uncovered on
## ec65311a must sit in a land province now. Great Lakes stay water.
## Modified rings must triangulate. Pre-existing self-crossings are not triangulated.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "${HOME}/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessB4DarkGaps1Test.gd

const GEO_PATH := "res://data/provinces_world_accurate/provinces_geometry.json"
const BASE_PATH := "res://data/provinces_world_accurate/provinces_base.json"
const OWN_PATH := "res://data/provinces_world_accurate/province_ownership_1936.json"
const EXPECT_PROVINCES := 3596
const EXPECT_OWNERS := 3256
const WATER: PackedStringArray = ["sea", "lake", "strait", "ocean"]

const MODIFIED: Array[int] = [
	710845,
	711149,
	711150,
	711160,
	711162,
	711252,
	711253,
	711333,
	800075,
	900229,
	900235,
	900260,
	900265,
	900328,
	902105,
	902106,
	902108,
	902118,
	902660,
	902663,
	902676,
	902719,
	902885,
	902889,
	902890,
	902901,
	902921,
	902936,
	902966,
	902979,
	903088,
	903089,
	903104,
	903107,
	903113,
	903122,
	903123,
	903132,
	903134,
	903138,
	903155,
	903166,
	903190,
	903245,
	903255,
	903361,
	903415,
	903417,
	903433,
	903491,
	903492,
	903494,
	903500,
	903577,
	903579,
	903582,
	903627,
	903633,
	903634,
	903641,
	903687,
	903690,
	903691,
	903700,
	903708,
	903722,
	903751,
	903763,
	903770,
	903792,
	903803,
	903817,
	903820,
	903821,
	903824,
	903825,
	903868,
	903869,
	903870,
	903871,
	903876,
	903877,
	903882,
	903883,
	903885,
	903886,
	903887,
	903892,
	903898,
	903901,
	903913,
	904069,
	904070,
	904073,
	904075,
	904078,
	904079,
	904083,
	904102,
	904104,
	904106,
	904108,
	904111,
	904112,
	904124,
	904127,
	904130,
	904173,
	904205,
	904206,
	904224,
	904230,
	904237,
	904261,
	904287,
	904288,
	904290,
	904292,
	904315,
	904323,
	904430,
	904460,
	904461,
	904728,
	904748,
	904762,
	904764,
	904768,
	904769,
	904770,
	904813,
	904852,
	904857,
	904862,
	904883,
	904924,
	904928,
	905044,
	905046,
	905048,
	905079,
	905083,
	905085,
	905111,
	905115,
	905163,
	905164,
	905167,
	905172,
	905241,
	905246,
	905247,
	905253,
	905263,
	905268,
	905270,
	905276,
	905306,
	905310,
	905311,
	905319,
	905349,
	905351,
	905352,
	905456,
	905457,
	905472,
	905489,
	905491,
	905495,
	905505,
	905507,
	905509,
	905527,
	905534,
	905537,
	905541,
	905545,
	905554,
	905569,
	905581,
	905582,
	905585,
	905587,
	905596,
	905598,
	905599,
	905609,
	905610,
	905618,
	905620,
	905629,
	905635,
	905650,
	905657,
	905660,
	905665,
	905666,
	905672,
	905808,
	905810,
	905811,
	905822,
	906000,
	906002,
	906003,
	906007,
	906008,
	906100,
	906101,
	906106,
	906107,
	906108,
	906109,
	906110,
	906117
]

const MUST_COVER: Array[Dictionary] = [
	{"name": "australia", "x": 7241.5, "y": 3107.5},
	{"name": "sahara", "x": 4479.5, "y": 1705.5},
	{"name": "brazil", "x": 2897.5, "y": 2844.5},
	{"name": "central_africa", "x": 4514.5, "y": 2303.5},
	{"name": "central_asia", "x": 5683.5, "y": 1240.5},
	{"name": "mali", "x": 4027.5, "y": 1579.5},
	{"name": "west_africa", "x": 4286.5, "y": 2130.5},
	{"name": "west_africa_2", "x": 4069.5, "y": 2123.5},
	{"name": "patagonia", "x": 2639.5, "y": 3314.5},
	{"name": "cameroon", "x": 4428.5, "y": 1923.5},
	{"name": "ukraine", "x": 4778.5, "y": 935.5},
	{"name": "mongolia", "x": 6419.5, "y": 1013.5},
	{"name": "kazakhstan", "x": 5912.5, "y": 942.5},
	{"name": "guiana", "x": 2722.5, "y": 2337.5},
	{"name": "south_africa", "x": 4625.5, "y": 2892.5},
	{"name": "horn", "x": 4757.5, "y": 3094.5},
	{"name": "east_africa", "x": 4854.5, "y": 2594.5},
	{"name": "arabia", "x": 5128.5, "y": 1486.5},
	{"name": "sov_steppe", "x": 5334.5, "y": 1086.5},
	{"name": "west_africa_3", "x": 4382.5, "y": 1928.5},
]

## Option 2: the 4 large holes that closing the outer rims enclosed on f60f4953.
## china_mongolia / china_ussr / india interiors were in no land ring on f60f4953.
## The 38E 45N interior already sits in the raw ring of self-crossing 906102, so
## that probe requires the filled ring 906002 itself.
const OPTION2_COVER: Array[Dictionary] = [
	{"name": "china_mongolia", "x": 6439.5, "y": 1383.0},
	{"name": "china_ussr", "x": 6022.0, "y": 1113.7},
	{"name": "india", "x": 6003.8, "y": 1407.6},
]
const OPTION2_FILLED_BY: Array[Dictionary] = [
	{"name": "sov_38e_45n", "x": 4952.2, "y": 1025.2, "pid": 906002},
]

const MUST_MISS_LAND: Array[Dictionary] = [
	{"name": "lake_michigan", "x": 2118.3, "y": 1199.0},
	{"name": "lake_huron", "x": 2218.7, "y": 1121.8},
]

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessB4DarkGaps1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessB4DarkGaps1Test: ", msg)


func _load_dict(path: String) -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if parsed is Dictionary:
		return parsed
	_fail("json %s" % path)
	return {}


func _to_poly(raw: Variant) -> PackedVector2Array:
	var poly := PackedVector2Array()
	if raw is Array:
		for pt in raw:
			if pt is Array and (pt as Array).size() >= 2:
				poly.append(Vector2(float(pt[0]), float(pt[1])))
	return poly


func _run() -> void:
	var geo := _load_dict(GEO_PATH)
	var base := _load_dict(BASE_PATH)
	var own := _load_dict(OWN_PATH)
	var provinces: Array = geo.get("provinces", [])
	if provinces.size() != EXPECT_PROVINCES:
		_fail("province count %d" % provinces.size())
	else:
		_pass("provinces=%d" % provinces.size())
	var owners: Dictionary = own.get("owners", {})
	if owners.size() != EXPECT_OWNERS:
		_fail("owners %d" % owners.size())
	else:
		_pass("owners=%d" % owners.size())
	var domain: Dictionary = {}
	for row in base.get("provinces", []):
		if row is Dictionary:
			domain[int(row.get("id", -1))] = str(row.get("domain", "land"))
	var land: Array[Dictionary] = []
	var by_id: Dictionary = {}
	var short_n := 0
	for row2 in provinces:
		if not (row2 is Dictionary):
			_fail("province row")
			continue
		var pid := int(row2.get("id", -1))
		var poly := _to_poly(row2.get("points", []))
		by_id[pid] = poly
		if poly.size() < 3:
			short_n += 1
			continue
		var dom := str(domain.get(pid, "land"))
		if pid >= 950000 or WATER.has(dom):
			continue
		land.append({"id": pid, "poly": poly, "bb": _bounds(poly)})
	if short_n != 0:
		_fail("polygons under 3 points: %d" % short_n)
	else:
		_pass("all polygons have >= 3 points")
	var covered := 0
	for spec in MUST_COVER:
		var hit := _land_hit(land, float(spec["x"]), float(spec["y"]))
		if hit < 0:
			_fail("uncovered %s" % str(spec["name"]))
		else:
			covered += 1
			print("  cover %s pid=%d" % [str(spec["name"]), hit])
	if covered == MUST_COVER.size():
		_pass("covered %d/%d" % [covered, MUST_COVER.size()])
	var covered2 := 0
	for spec3 in OPTION2_COVER:
		var hit3 := _land_hit(land, float(spec3["x"]), float(spec3["y"]))
		if hit3 < 0:
			_fail("uncovered option2 %s" % str(spec3["name"]))
		else:
			covered2 += 1
			print("  cover option2 %s pid=%d" % [str(spec3["name"]), hit3])
	for spec4 in OPTION2_FILLED_BY:
		var pid4 := int(spec4["pid"])
		var ok4 := false
		if by_id.has(pid4):
			ok4 = Geometry2D.is_point_in_polygon(Vector2(float(spec4["x"]), float(spec4["y"])), by_id[pid4])
		if ok4:
			covered2 += 1
			print("  cover option2 %s pid=%d" % [str(spec4["name"]), pid4])
		else:
			_fail("option2 %s not in %d" % [str(spec4["name"]), pid4])
	var option2_total := OPTION2_COVER.size() + OPTION2_FILLED_BY.size()
	if covered2 == option2_total:
		_pass("option2 covered %d/%d" % [covered2, option2_total])
	var missed := 0
	for spec2 in MUST_MISS_LAND:
		var hit2 := _land_hit(land, float(spec2["x"]), float(spec2["y"]))
		if hit2 >= 0:
			_fail("lake paved %s by %d" % [str(spec2["name"]), hit2])
		else:
			missed += 1
			print("  water %s stays unpaved" % str(spec2["name"]))
	if missed == MUST_MISS_LAND.size():
		_pass("lakes unpaved %d/%d" % [missed, MUST_MISS_LAND.size()])
	var tri_ok := 0
	for pid2 in MODIFIED:
		if not by_id.has(pid2):
			_fail("modified id missing %d" % pid2)
			continue
		var ring: PackedVector2Array = by_id[pid2]
		if ring.size() < 3:
			_fail("modified short %d" % pid2)
			continue
		var idx := Geometry2D.triangulate_polygon(ring)
		if idx.is_empty():
			_fail("triangulate %d verts=%d" % [pid2, ring.size()])
		else:
			tri_ok += 1
	if tri_ok == MODIFIED.size():
		_pass("triangulated %d modified rings" % tri_ok)
	print("HeadlessB4DarkGaps1Test: provinces=%d modified=%d covered=%d/%d option2=%d/%d lakes=%d/%d" % [
		provinces.size(), MODIFIED.size(), covered, MUST_COVER.size(), covered2, option2_total, missed, MUST_MISS_LAND.size()
	])
	var ok := _failures == 0
	print("HeadlessB4DarkGaps1Test: RESULT=%s" % ("PASS" if ok else "FAIL"))
	quit(0 if ok else 1)


func _bounds(poly: PackedVector2Array) -> Rect2:
	var r := Rect2(poly[0], Vector2.ZERO)
	for p in poly:
		r = r.expand(p)
	return r


func _land_hit(land: Array[Dictionary], x: float, y: float) -> int:
	var pt := Vector2(x, y)
	for item in land:
		var bb: Rect2 = item["bb"]
		if not bb.has_point(pt):
			continue
		var poly: PackedVector2Array = item["poly"]
		if Geometry2D.is_point_in_polygon(pt, poly):
			return int(item["id"])
	return -1
