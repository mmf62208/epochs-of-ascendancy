# scripts/map/MapCanvasConfig.gd
## Single source for Europe tactical canvas scale (+72.8% vs legacy 5000×2000 / 8192×4096).
class_name MapCanvasConfig
extends RefCounted

const THEATER_SCALE: float = 1.728

const BASE_GRAND_SIZE := Vector2(5000.0, 2000.0)
const BASE_WORLD_SIZE := Vector2(8192.0, 4096.0)
const BASE_EUROPE_CENTER := Vector2(2500.0, 1000.0)

const GRAND_THEATER_BOUNDS := Rect2(0.0, 0.0, 5000.0 * THEATER_SCALE, 2000.0 * THEATER_SCALE)
## Exact equirect canvas × THEATER_SCALE (must match province transform + underlay fit 1:1).
const WORLD_CANONICAL_BOUNDS := Rect2(0.0, 0.0, 8192.0 * THEATER_SCALE, 4096.0 * THEATER_SCALE)

const BASE_EU_WX0: float = 3526.0
const BASE_EU_WY0: float = 979.0
const BASE_EU_WW: float = 1593.0
const BASE_EU_WH: float = 1372.0
const ISLAND_EXTRA_SCALE: float = 1.4
const ISLAND_TINY_EXTRA_SCALE: float = 1.55
const SMALL_PROVINCE_MAX_EXTENT: float = 45.0
const SMALL_PROVINCE_MAX_AREA: float = 280.0
const TINY_PROVINCE_MAX_EXTENT: float = 22.0
const TINY_PROVINCE_MAX_AREA: float = 90.0

const PICK_GRID_CELL_SIZE: float = 64.0 * THEATER_SCALE
const PROVINCE_DETAIL_MIN_ZOOM: float = 0.8 / THEATER_SCALE
const DEFAULT_CAMERA_ZOOM: float = 0.4 * THEATER_SCALE
const DEFAULT_CAMERA_ZOOM_ALT: float = 0.45 * THEATER_SCALE
const MAX_CAMERA_ZOOM: float = 14.0
const VIEWPORT_FILL_RATIO: float = 0.96
const EUROPE_VIEW_FILL_RATIO: float = 0.92


static func wrap_position(p: Vector2, bounds: Rect2) -> Vector2:
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0:
		return p
	var rel := p - bounds.position
	rel.x = fposmod(rel.x, bounds.size.x)
	if rel.x < 0.0:
		rel.x += bounds.size.x
	rel.y = fposmod(rel.y, bounds.size.y)
	if rel.y < 0.0:
		rel.y += bounds.size.y
	return bounds.position + rel


static func zoom_to_fill_bounds(bounds: Rect2, viewport_size: Vector2, fill_ratio: float, min_z: float, max_z: float) -> float:
	if bounds.size.x <= 0.0 or bounds.size.y <= 0.0 or viewport_size.x <= 0.0:
		return min_z
	var zx := viewport_size.x * fill_ratio / bounds.size.x
	var zy := viewport_size.y * fill_ratio / bounds.size.y
	return clampf(minf(zx, zy), min_z, max_z)


static func europe_center() -> Vector2:
	return BASE_EUROPE_CENTER * THEATER_SCALE


static func europe_world_rect() -> Rect2:
	return Rect2(
		Vector2(BASE_EU_WX0, BASE_EU_WY0) * THEATER_SCALE,
		Vector2(BASE_EU_WW, BASE_EU_WH) * THEATER_SCALE,
	)


static func europe_world_center() -> Vector2:
	return europe_world_rect().get_center()


static func world_chunk_half_size() -> Vector2:
	return BASE_WORLD_SIZE * THEATER_SCALE * 0.5


static func is_world_mode(bounds: Rect2) -> bool:
	return bounds.size.x > BASE_GRAND_SIZE.x * THEATER_SCALE * 1.05


static func scale_point(p: Vector2) -> Vector2:
	return p * THEATER_SCALE


static func scale_points(pts: PackedVector2Array) -> PackedVector2Array:
	if THEATER_SCALE == 1.0:
		return pts
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = scale_point(pts[i])
	return out


static func scale_rect(r: Rect2) -> Rect2:
	return Rect2(scale_point(r.position), r.size * THEATER_SCALE)


static func polygon_area(pts: PackedVector2Array) -> float:
	if pts.size() < 3:
		return 0.0
	var area := 0.0
	for i in pts.size():
		var j := (i + 1) % pts.size()
		area += pts[i].x * pts[j].y - pts[j].x * pts[i].y
	return absf(area) * 0.5


static func polygon_max_extent(pts: PackedVector2Array) -> float:
	if pts.is_empty():
		return 0.0
	var min_v := pts[0]
	var max_v := pts[0]
	for pt in pts:
		min_v = min_v.min(pt)
		max_v = max_v.max(pt)
	return maxf(max_v.x - min_v.x, max_v.y - min_v.y)


static func polygon_centroid(pts: PackedVector2Array) -> Vector2:
	if pts.is_empty():
		return Vector2.ZERO
	if pts.size() < 3:
		var sum := Vector2.ZERO
		for pt in pts:
			sum += pt
		return sum / float(pts.size())
	var area := 0.0
	var cx := 0.0
	var cy := 0.0
	for i in pts.size():
		var j := (i + 1) % pts.size()
		var cross := pts[i].x * pts[j].y - pts[j].x * pts[i].y
		area += cross
		cx += (pts[i].x + pts[j].x) * cross
		cy += (pts[i].y + pts[j].y) * cross
	if is_zero_approx(area):
		var sum2 := Vector2.ZERO
		for pt in pts:
			sum2 += pt
		return sum2 / float(pts.size())
	area *= 0.5
	return Vector2(cx / (6.0 * area), cy / (6.0 * area))


## Track 2 (OP-approved): island inflation applies to SMALL TRUE ISLANDS only.
## Each entry is [vertex_count, centroid_x, centroid_y] of a world_accurate land province that
## sits on a Natural Earth 10m island landmass of <= 520 canvas u^2 (Malta, Gozo, Balearics,
## Canaries, Greek islands, Cyprus [explicit, landmass 615], Caribbean, Pacific atolls, ...).
## Large islands (Sicily, Sardinia, Corsica, Crete, Britain, Ireland, Japan, ...), river islands
## (Montreal, Laval) and every continental province are excluded and render at 1.0.
## island_inflation_factor() only receives points, so islands are recognised by this
## deterministic geometry signature; no caller (MapRenderer.gd etc.) needs to change.
const SMALL_TRUE_ISLAND_SIGNATURE_TOLERANCE: float = 0.2
const SMALL_TRUE_ISLAND_SIGNATURES: Array[Vector3] = [
	Vector3(71.0, 4847.06, 1414.87),  # 710145 Cyprus
	Vector3(18.0, 4381.44, 805.85),  # 710561 Byen København
	Vector3(20.0, 4434.73, 821.26),  # 710564 Bornholm
	Vector3(20.0, 4330.58, 815.80),  # 710567 Fyn
	Vector3(20.0, 4618.31, 1377.36),  # 710583 Piraeus and Islands
	Vector3(20.0, 4692.73, 1291.00),  # 710584 Lesbos and Lemnos
	Vector3(20.0, 4705.30, 1333.69),  # 710585 Ikaria and Samos
	Vector3(20.0, 4687.50, 1313.99),  # 710586 Chios
	Vector3(20.0, 4731.53, 1379.35),  # 710587 Dodecanese
	Vector3(20.0, 4675.25, 1353.50),  # 710588 Cyclades
	Vector3(20.0, 4567.95, 1331.83),  # 710614 Zakynthos
	Vector3(20.0, 4546.49, 1277.17),  # 710615 Corfu
	Vector3(20.0, 4563.61, 1319.14),  # 710616 Ithaca and Cephalonia
	Vector3(20.0, 4565.52, 1304.75),  # 710617 Lefkada
	Vector3(20.0, 4636.55, 1310.25),  # 710622 Euboea
	Vector3(20.0, 4127.63, 1296.74),  # 710667 Eivissa y Formentera
	Vector3(28.0, 4162.91, 1278.14),  # 710668 Mallorca
	Vector3(20.0, 4188.15, 1267.88),  # 710669 Menorca
	Vector3(20.0, 3685.78, 1627.77),  # 710681 El Hierro
	Vector3(20.0, 3776.34, 1608.14),  # 710682 Fuerteventura
	Vector3(20.0, 3740.71, 1621.84),  # 710683 Gran Canaria
	Vector3(20.0, 3703.46, 1616.83),  # 710684 La Gomera
	Vector3(20.0, 3689.18, 1599.87),  # 710685 La Palma
	Vector3(20.0, 3785.22, 1589.89),  # 710686 Lanzarote
	Vector3(20.0, 3718.81, 1611.73),  # 710687 Tenerife
	Vector3(63.0, 4549.32, 669.99),  # 710706 Åland
	Vector3(20.0, 2694.46, 1967.18),  # 710803 Guadeloupe
	Vector3(20.0, 2707.29, 2013.68),  # 710804 Martinique
	Vector3(20.0, 5359.03, 3067.90),  # 710806 La Réunion
	Vector3(20.0, 5122.81, 2822.99),  # 710807 Mayotte
	Vector3(20.0, 4423.77, 1387.93),  # 710993 Malta
	Vector3(20.0, 4419.53, 1383.22),  # 710994 Gozo and Comino/Għawdex u Kemmuna
	Vector3(20.0, 3904.33, 353.15),  # 711046 Jan Mayen
	Vector3(20.0, 3515.76, 1331.79),  # 711144 Região Autónoma dos Açores
	Vector3(20.0, 3708.61, 1480.46),  # 711145 Região Autónoma da Madeira
	Vector3(20.0, 4517.15, 751.18),  # 711222 Gotlands län
	Vector3(20.0, 4065.83, 952.42),  # 711447 Isle of Wight
	Vector3(20.0, 3995.96, 875.51),  # 711468 Isle of Anglesey
	Vector3(20.0, 3943.64, 732.72),  # 711484 Na h-Eileanan Siar (Western Isles)
	Vector3(22.0, 4024.31, 707.00),  # 711485 Orkney Islands
	Vector3(20.0, 4067.19, 665.71),  # 711486 Shetland Islands
	Vector3(6.0, 2566.10, 1908.60),  # 800625 Puerto Rico West
	Vector3(34.0, 2604.66, 1908.62),  # 800696 Puerto Rico East
	Vector3(64.0, 3728.44, 2117.98),  # 901949 Bolama
	Vector3(19.0, 4293.31, 2342.33),  # 902122 Equatorial Guinea North
	Vector3(81.0, 4865.65, 1405.56),  # 902130 Northern Cyprus
	Vector3(55.0, 2526.21, 2085.97),  # 902301 Curaçao
	Vector3(25.0, 2503.39, 2076.46),  # 902302 Aruba
	Vector3(36.0, 2814.09, 1061.99),  # 902388 Miquelon-Langlade
	Vector3(36.0, 696.07, 2965.65),  # 902395 Windward Islands
	Vector3(36.0, 932.30, 2733.10),  # 902396 Marquesas Islands
	Vector3(32.0, 515.09, 2390.66),  # 902397 Kiribati
	Vector3(63.0, 2700.62, 2138.25),  # 902398 Trinidad and Tobago South
	Vector3(31.0, 2716.59, 2113.00),  # 902405 Eastern Tobago
	Vector3(8.0, 2699.50, 1987.50),  # 902406 Saint Andrew
	Vector3(25.0, 2621.97, 1922.61),  # 902407 Saint Croix
	Vector3(200.0, 2582.84, 1908.32),  # 902408 Puerto Rico
	Vector3(57.0, 2246.80, 1876.09),  # 902422 Cayman Islands
	Vector3(53.0, 5767.95, 4009.23),  # 902423 Heard Island and McDonald Islands
	Vector3(20.0, 5273.12, 3812.06),  # 902425 Archipel des Crozet
	Vector3(29.0, 5407.13, 3038.60),  # 902426 Mauritius North
	Vector3(24.0, 5404.34, 3045.03),  # 902428 Mauritius South
	Vector3(37.0, 5092.65, 2798.81),  # 902434 Comoros
	Vector3(36.0, 4246.65, 2438.92),  # 902437 São Tomé
	Vector3(59.0, 3561.14, 1990.29),  # 902438 Cape Verde South
	Vector3(21.0, 3546.19, 1949.73),  # 902442 Cape Verde North
	Vector3(46.0, 4047.10, 995.14),  # 902447 Jersey
	Vector3(62.0, 3992.35, 847.60),  # 902448 Isle of Man
	Vector3(36.0, 4541.18, 671.87),  # 902449 Eckerö
	Vector3(53.0, 4548.62, 673.77),  # 902450 Jomala
	Vector3(23.0, 4553.69, 676.40),  # 902451 Lemland
	Vector3(36.0, 3940.39, 612.28),  # 902452 Eysturoyar
	Vector3(152.0, 6454.26, 2403.76),  # 902453 South West
	Vector3(19.0, 172.76, 2847.07),  # 902458 Samoa West
	Vector3(26.0, 191.69, 2857.15),  # 902462 Atua
	Vector3(16.0, 185.94, 2855.42),  # 902463 Samoa East
	Vector3(60.0, 7871.07, 2761.36),  # 902467 Temotu
	Vector3(12.0, 7695.74, 2242.40),  # 902474 Pohnpei
	Vector3(277.0, 3260.84, 4046.91),  # 902475 South Georgia and the South Sandwich Islands
	Vector3(16.0, 109.45, 3068.79),  # 902477 Tongatapu
	Vector3(82.0, 7934.44, 2982.30),  # 902478 Vanuatu South
	Vector3(35.0, 230.50, 3006.41),  # 902484 Niue
	Vector3(26.0, 7389.44, 2048.86),  # 902485 Guam
	Vector3(80.0, 6207.11, 2076.05),  # 902716 Andaman and Nicobar Islands
	Vector3(64.0, 6229.83, 2238.10),  # 902718 Nicobars
	Vector3(26.0, 5734.89, 2116.58),  # 902746 Lakshadweep
	Vector3(149.0, 6315.62, 2413.61),  # 902787 Nias Utara
	Vector3(74.0, 6933.59, 2689.28),  # 902791 Alor
	Vector3(87.0, 6934.05, 2498.68),  # 902798 Pulau Taliabu
	Vector3(133.0, 6550.87, 2530.38),  # 902807 Belitung Timur
	Vector3(134.0, 7187.70, 2472.97),  # 902814 Biak Numfor
	Vector3(81.0, 6472.75, 2414.61),  # 902816 Bintan
	Vector3(92.0, 6978.78, 2542.46),  # 902822 Buru
	Vector3(112.0, 6974.56, 2550.25),  # 902823 Buru Selatan
	Vector3(154.0, 6891.15, 2603.23),  # 902824 Buton
	Vector3(102.0, 6883.26, 2593.33),  # 902825 Buton Tengah
	Vector3(111.0, 6893.91, 2584.39),  # 902826 Buton Utara
	Vector3(153.0, 6998.00, 2462.81),  # 902834 Halmahera Selatan
	Vector3(154.0, 6434.11, 2417.45),  # 902841 Kepulauan Meranti
	Vector3(39.0, 6501.63, 2358.74),  # 902844 Kepulauan Anambas
	Vector3(228.0, 7150.76, 2636.95),  # 902845 Kepulauan Aru
	Vector3(164.0, 6346.51, 2485.68),  # 902846 Kepulauan Mentawai
	Vector3(20.0, 6952.11, 2340.56),  # 902847 Kepulauan Sangihe
	Vector3(93.0, 6979.98, 2319.87),  # 902848 Kepulauan Talaud
	Vector3(58.0, 7011.10, 2552.70),  # 902852 Kota Ambon
	Vector3(61.0, 7122.61, 2609.60),  # 902863 Maluku Tenggara
	Vector3(71.0, 6477.14, 2450.21),  # 902865 Lingga
	Vector3(122.0, 6969.30, 2674.42),  # 902869 Maluku Barat Daya
	Vector3(163.0, 7086.02, 2667.96),  # 902871 Maluku Tenggara Barat
	Vector3(95.0, 6557.48, 2329.60),  # 902874 Natuna
	Vector3(85.0, 7018.23, 2377.02),  # 902877 Pulau Morotai
	Vector3(35.0, 6868.29, 2755.33),  # 902879 Sabu Raijua
	Vector3(90.0, 6720.88, 2648.83),  # 902883 Sumenep
	Vector3(286.0, 2656.04, 1078.28),  # 903016 Prince Edward Island / Île-du
	Vector3(75.0, 6499.23, 2754.30),  # 903137 Christmas Island
	Vector3(36.0, 1607.34, 3244.17),  # 903789 Easter Island Province
	Vector3(112.0, 6978.27, 1338.44),  # 903942 Ganghwa-gun
	Vector3(76.0, 6975.06, 1461.61),  # 903943 Jeju-si
	Vector3(44.0, 6932.20, 1327.07),  # 903944 Ongjin-gun
	Vector3(22.0, 7072.92, 1340.48),  # 903946 Ulleung-gun
	Vector3(55.0, 6789.04, 1724.79),  # 903981 Jinhu
	Vector3(62.0, 7006.79, 1664.73),  # 904030 Okinawa Prefecture
	Vector3(18.0, 79.13, 3742.00),  # 904041 Chatham Islands Territory
	Vector3(65.0, 6521.18, 2188.75),  # 904617 Con Dao
	Vector3(49.0, 6643.81, 1963.58),  # 904626 Hoang Sa
	Vector3(51.0, 6461.77, 2142.72),  # 904631 Phu Quoc
	Vector3(39.0, 6674.39, 2203.03),  # 904632 Truong Sa
	Vector3(160.0, 6537.26, 1822.82),  # 904633 Van Don
	Vector3(143.0, 6872.62, 2251.77),  # 904642 Basilan
	Vector3(67.0, 6867.61, 1833.62),  # 904644 Batanes
	Vector3(37.0, 6927.98, 2103.77),  # 904647 Biliran
	Vector3(105.0, 6921.72, 2154.90),  # 904648 Bohol
	Vector3(10.0, 6933.10, 2175.17),  # 904654 Camiguin
	Vector3(93.0, 6922.12, 2039.17),  # 904656 Catanduanes
	Vector3(200.0, 6910.45, 2141.53),  # 904658 Cebu
	Vector3(40.0, 6871.04, 2249.47),  # 904659 City of Isabela
	Vector3(67.0, 6953.49, 2145.94),  # 904667 Dinagat Islands
	Vector3(49.0, 6885.40, 2133.63),  # 904669 Guimaras
	Vector3(197.0, 6934.29, 2121.99),  # 904680 Leyte
	Vector3(49.0, 6870.52, 2050.64),  # 904682 Marinduque
	Vector3(185.0, 6907.55, 2086.45),  # 904683 Masbate
	Vector3(65.0, 6872.17, 2079.73),  # 904703 Romblon
	Vector3(14.0, 6907.64, 2174.69),  # 904706 Siquijor
	Vector3(111.0, 6940.88, 2142.03),  # 904709 Southern Leyte
	Vector3(101.0, 6851.82, 2269.09),  # 904711 Sulu
	Vector3(110.0, 6827.30, 2292.33),  # 904715 Tawi-Tawi
	Vector3(85.0, 5321.35, 2076.74),  # 905086 Hadibu
	Vector3(46.0, 23.41, 2952.98),  # 905790 Lau
	Vector3(6.0, 2739.21, 2059.29),  # 905845 Barbados
	Vector3(6.0, 2707.58, 2032.47),  # 905846 Saint Lucia
	Vector3(6.0, 2702.35, 2057.52),  # 905847 Saint Vincent
	Vector3(6.0, 2690.52, 2090.22),  # 905848 Grenada
]


static func is_small_true_island(pts: PackedVector2Array) -> bool:
	if pts.size() < 3:
		return false
	var n := float(pts.size())
	var c := polygon_centroid(pts)
	var tol := SMALL_TRUE_ISLAND_SIGNATURE_TOLERANCE
	for sig in SMALL_TRUE_ISLAND_SIGNATURES:
		if sig.x == n and absf(c.x - sig.y) <= tol and absf(c.y - sig.z) <= tol:
			return true
	return false

static func island_inflation_factor(pts: PackedVector2Array) -> float:
	if pts.size() < 3:
		return 1.0
	# Track 2: only small true islands get the readability inflation.
	if not is_small_true_island(pts):
		return 1.0
	var ext := polygon_max_extent(pts)
	var area := polygon_area(pts)
	if ext <= TINY_PROVINCE_MAX_EXTENT or area <= TINY_PROVINCE_MAX_AREA:
		return ISLAND_TINY_EXTRA_SCALE
	if ext <= SMALL_PROVINCE_MAX_EXTENT or area <= SMALL_PROVINCE_MAX_AREA:
		return ISLAND_EXTRA_SCALE
	return 1.0


static func inflate_points_from_centroid(pts: PackedVector2Array, factor: float) -> PackedVector2Array:
	if factor <= 1.001 or pts.size() < 3:
		return pts
	var center := polygon_centroid(pts)
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in pts.size():
		out[i] = center + (pts[i] - center) * factor
	return out


static func remap_europe_to_world(local_pts: PackedVector2Array) -> PackedVector2Array:
	var grand := GRAND_THEATER_BOUNDS.size
	var eu := europe_world_rect()
	var out := PackedVector2Array()
	out.resize(local_pts.size())
	for i in local_pts.size():
		var ptv := local_pts[i]
		var fx := ptv.x / grand.x
		var fy := ptv.y / grand.y
		out[i] = Vector2(eu.position.x + fx * eu.size.x, eu.position.y + fy * eu.size.y)
	return out


## geometry_is_world_native: points already live in full-world equirectangular canvas (8192×4096 base).
## When true, skip Europe-local → world-slot remapping so Americas/Asia/etc. land on the world underlay.
static func transform_province_points(
	pts: PackedVector2Array,
	world_mode: bool,
	apply_island_inflate: bool = true,
	geometry_is_world_native: bool = false,
) -> PackedVector2Array:
	var working := pts
	if apply_island_inflate:
		var inflate := island_inflation_factor(pts)
		if inflate > 1.001:
			working = inflate_points_from_centroid(pts, inflate)
	var scaled := scale_points(working)
	if world_mode and not geometry_is_world_native:
		return remap_europe_to_world(scaled)
	return scaled


## Headless / TestRunner evidence: counts how many provinces get island inflation tiers.
static func summarize_island_inflation(geometry: Dictionary) -> Dictionary:
	var tiny := 0
	var small := 0
	var normal := 0
	for pid_var in geometry.keys():
		var geo: Dictionary = geometry[pid_var]
		var pts: PackedVector2Array = geo.get("points", PackedVector2Array())
		if pts.size() < 3:
			continue
		var f := island_inflation_factor(pts)
		if f >= ISLAND_TINY_EXTRA_SCALE - 0.001:
			tiny += 1
		elif f >= ISLAND_EXTRA_SCALE - 0.001:
			small += 1
		else:
			normal += 1
	return {
		"tiny_inflated": tiny,
		"small_inflated": small,
		"normal": normal,
		"theater_scale": THEATER_SCALE,
		"island_extra": ISLAND_EXTRA_SCALE,
		"tiny_extra": ISLAND_TINY_EXTRA_SCALE,
	}
