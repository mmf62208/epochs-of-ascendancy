# scripts/map/MapPoliticalLabelsLayer.gd
## Nation + strategic-region + state name labels (Vic3/EU4/HOI4-style zoom LOD).
class_name MapPoliticalLabelsLayer
extends Node2D

const MapZoomLODScript = preload("res://scripts/map/MapZoomLOD.gd")

## Play MIXED 816cdc9: nation Labels (z=40 absolute) buried the Rhine at close
## zoom over Köln. Keep them under river/road overlays and hide/fade when close.
## Size with font_size / Camera2D.zoom (never node.scale) so mid ~0.776 stays crisp.
const NATION_LABEL_Z := 18
const CLOSE_FADE_START_ZOOM := MapZoomLODScript.NATION_LABEL_FADE_START_ZOOM
const CLOSE_HIDE_ZOOM := MapZoomLODScript.NATION_LABEL_HIDE_ZOOM
const VIEWPORT_BOX_MARGIN_RATIO := 0.14
const VIEWPORT_BOX_POS_DEAD_FRAC := 0.05
const VIEWPORT_BOX_POS_DEAD_MIN := 32.0
const VIEWPORT_BOX_ZOOM_DEAD := 0.012
const VIEWPORT_BOX_VP_DEAD_SQ := 16.0

var _nation_labels: Dictionary = {}  # tag -> Label
var _region_labels: Dictionary = {}  # region_id -> Label
var _state_labels: Dictionary = {}  # state_id -> Label
var _built: bool = false
var _current_tier: int = 0  # MapZoomLOD.Tier.STRATEGIC
var _current_map_mode: String = "political"
var _hover_region_id: int = -1
var _viewport_rect: Rect2 = Rect2()
var _viewport_culling_active: bool = false
var _camera_zoom: float = 1.0
var _last_box_cam_pos: Vector2 = Vector2(-99999.0, -99999.0)
var _last_box_cam_zoom: float = -1.0
var _last_box_vp_size: Vector2 = Vector2.ZERO


func _ready() -> void:
	z_index = 12
	z_as_relative = false
	# First-session is often paused; MapRenderer skips detail refresh then.
	# Track live MapCamera zoom here so wheel-in cannot magnify a stale raster.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)


func _process(_delta: float) -> void:
	if not _built:
		return
	var live_z: float = MapZoomLODScript.read_camera_zoom(get_viewport())
	sync_camera_zoom(live_z)
	# Own the visible box from the live MapCamera. MapRenderer's detail refresh
	# skips while paused, which left Home / Far-East pans on a stale cull rect.
	_sync_live_viewport_box()


func rebuild_from_map_data(province_centroids: Dictionary, provinces: Dictionary) -> void:
	_clear_labels()
	if typeof(MapManager) == TYPE_NIL:
		return
	_build_nation_labels(province_centroids, provinces)
	_build_region_labels(province_centroids)
	_build_state_labels(province_centroids, provinces)
	_built = true
	_nation_layout_dirty = true
	_camera_zoom = MapZoomLODScript.read_camera_zoom(get_viewport())
	_apply_tier_visibility(_current_tier)


func labels_are_built() -> bool:
	return _built


func set_map_mode_context(map_mode: String) -> void:
	var m := map_mode.strip_edges().to_lower()
	if m == _current_map_mode:
		return
	_current_map_mode = m if not m.is_empty() else "political"
	if _built:
		_apply_tier_visibility(_current_tier)


func sync_tier(tier: int) -> void:
	if tier == _current_tier and _built:
		_apply_region_label_visibility()
		_apply_state_label_visibility()
		_apply_nation_close_zoom()
		return
	_current_tier = tier
	if not _built:
		return
	_apply_tier_visibility(tier)


func sync_camera_zoom(z: float) -> void:
	var nz := maxf(z, 0.01)
	if absf(nz - _camera_zoom) < 0.008 and _built:
		return
	_camera_zoom = nz
	if _built:
		_apply_nation_close_zoom()


func set_hovered_region(region_id: int, tier: int = -1) -> void:
	if tier >= 0:
		_current_tier = tier
	_hover_region_id = region_id
	if not _built:
		return
	_apply_region_label_visibility()


func sync_viewport(world_rect: Rect2, active: bool) -> void:
	var box_changed := (
		active != _viewport_culling_active
		or not _viewport_boxes_match(_viewport_rect, world_rect)
	)
	if not box_changed:
		return
	_viewport_rect = world_rect
	_viewport_culling_active = active
	if active and world_rect.size != Vector2.ZERO:
		_last_box_cam_pos = Vector2(-99999.0, -99999.0)
	if not _built:
		return
	_apply_tier_visibility(_current_tier)


func _compute_live_camera_world_rect(margin_ratio: float = VIEWPORT_BOX_MARGIN_RATIO) -> Rect2:
	var vp := get_viewport()
	if vp == null:
		return Rect2()
	var cam := vp.get_camera_2d()
	if cam == null:
		return Rect2()
	var vp_size: Vector2 = vp.get_visible_rect().size
	if vp_size.x < 8.0 or vp_size.y < 8.0:
		vp_size = Vector2(1280.0, 720.0)
	var zoom := maxf(absf(cam.zoom.x), absf(cam.zoom.y))
	var half := vp_size * 0.5 / maxf(zoom, 0.01)
	var center := cam.global_position
	var rect := Rect2(center - half, half * 2.0)
	var margin := margin_ratio * maxf(rect.size.x, rect.size.y)
	return rect.grow(margin)


func _viewport_boxes_match(a: Rect2, b: Rect2) -> bool:
	return (
		a.position.distance_squared_to(b.position) < 0.25
		and a.size.distance_squared_to(b.size) < 0.25
	)


func _position_dead_sq_for_view(view_size_world: Vector2) -> float:
	var span := maxf(view_size_world.x, view_size_world.y)
	var dead := maxf(span * VIEWPORT_BOX_POS_DEAD_FRAC, VIEWPORT_BOX_POS_DEAD_MIN)
	return dead * dead


func _sync_live_viewport_box() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var cam := vp.get_camera_2d()
	if cam == null:
		return
	var live := _compute_live_camera_world_rect(VIEWPORT_BOX_MARGIN_RATIO)
	if live.size == Vector2.ZERO:
		return
	var pos := cam.global_position
	var z := maxf(absf(cam.zoom.x), absf(cam.zoom.y))
	var vp_sz: Vector2 = vp.get_visible_rect().size
	if vp_sz.x < 8.0 or vp_sz.y < 8.0:
		vp_sz = Vector2(1280.0, 720.0)
	var view_world := vp_sz / maxf(z, 0.01)
	var pos_dead_sq := _position_dead_sq_for_view(view_world)
	var zoom_changed := _last_box_cam_zoom < 0.0 or absf(z - _last_box_cam_zoom) >= VIEWPORT_BOX_ZOOM_DEAD
	var vp_changed := _last_box_vp_size == Vector2.ZERO or vp_sz.distance_squared_to(_last_box_vp_size) >= VIEWPORT_BOX_VP_DEAD_SQ
	var pos_changed := _last_box_cam_pos.x < -90000.0 or pos.distance_squared_to(_last_box_cam_pos) >= pos_dead_sq
	if (
		_viewport_culling_active
		and _viewport_rect.size != Vector2.ZERO
		and not zoom_changed
		and not pos_changed
		and not vp_changed
	):
		return
	_last_box_cam_pos = pos
	_last_box_cam_zoom = z
	_last_box_vp_size = vp_sz
	_viewport_rect = live
	_viewport_culling_active = true
	if not _built:
		return
	if zoom_changed or vp_changed:
		_apply_nation_close_zoom()
		_apply_state_label_visibility()
		return
	_apply_nation_visibility_only()
	if _current_map_mode == "states":
		_apply_state_visibility_only()


func count_visible_nation_labels() -> int:
	var n := 0
	for lbl in _nation_labels.values():
		if lbl is Label and (lbl as Label).visible:
			n += 1
	return n


func _clear_labels() -> void:
	for lbl in _nation_labels.values():
		if lbl is Node:
			(lbl as Node).queue_free()
	for lbl in _region_labels.values():
		if lbl is Node:
			(lbl as Node).queue_free()
	for lbl in _state_labels.values():
		if lbl is Node:
			(lbl as Node).queue_free()
	_nation_labels.clear()
	_region_labels.clear()
	_state_labels.clear()
	_built = false


## Microstate tags gated to closer zoom so world/Europe view stays uncluttered.
const MICROSTATE_LABEL_MIN_ZOOM: float = 0.72
const _MICROSTATE_TAGS := {
	"LIE": true,
	"LUX": true,
	"MLT": true,
	"CYP": true,
	"AND": true,
	"MCO": true,
	"SMR": true,
	"VAT": true,
}


static func is_microstate_label(tag: String, province_count: int = 0) -> bool:
	var t := tag.strip_edges().to_upper()
	if _MICROSTATE_TAGS.has(t):
		return true
	return province_count > 0 and province_count <= 2


static func nation_label_min_zoom(tag: String, province_count: int = 0) -> float:
	if is_microstate_label(tag, province_count):
		return MICROSTATE_LABEL_MIN_ZOOM
	return 0.0


const _NATION_DISPLAY_NAMES := {
	"GER": "Germany",
	"FRA": "France",
	"ENG": "United Kingdom",
	"GBR": "United Kingdom",
	"UK": "United Kingdom",
	"SOV": "Soviet Union",
	"RUS": "Russia",
	"ITA": "Italy",
	"USA": "United States",
	"JAP": "Japan",
	"POL": "Poland",
	"CHI": "China",
	"SPA": "Spain",
	"SPR": "Spain",
	"AUS": "Austria",
	"CZE": "Czechoslovakia",
	"HUN": "Hungary",
	"ROM": "Romania",
	"YUG": "Yugoslavia",
	"TUR": "Turkey",
	"SWE": "Sweden",
	"NOR": "Norway",
	"FIN": "Finland",
	"DEN": "Denmark",
	"DNK": "Denmark",
	"HOL": "Netherlands",
	"NLD": "Netherlands",
	"BEL": "Belgium",
	"LUX": "Luxembourg",
	"SWI": "Switzerland",
	"CHE": "Switzerland",
	"POR": "Portugal",
	"GRE": "Greece",
	"BUL": "Bulgaria",
	"CAN": "Canada",
	"MEX": "Mexico",
	"BRA": "Brazil",
	"ARG": "Argentina",
	"AST": "Australia",
	"AUL": "Australia",
	"RAJ": "British Raj",
	"IND": "British Raj",
	"MAN": "Manchukuo",
	"UKR": "Ukraine",
	"MDA": "Moldova",
	"PRC": "People's Republic of China",
	"IRE": "Ireland",
	"IRL": "Ireland",
	"LIT": "Lithuania",
	"LAT": "Latvia",
	"EST": "Estonia",
	"PER": "Iran",
	"SIA": "Siam",
	"AFG": "Afghanistan",
	"SAU": "Saudi Arabia",
	"YEM": "Yemen",
	"EGY": "Egypt",
	"IRQ": "Iraq",
	"ALB": "Albania",
	"CHL": "Chile",
	"COL": "Colombia",
	"VEN": "Venezuela",
	"BOL": "Bolivia",
	"PAR": "Paraguay",
	"URG": "Uruguay",
	"ECU": "Ecuador",
	"CUB": "Cuba",
	"HAI": "Haiti",
	"DOM": "Dominican Republic",
	"GUA": "Guatemala",
	"HON": "Honduras",
	"NIC": "Nicaragua",
	"COS": "Costa Rica",
	"ELS": "El Salvador",
	"PAN": "Panama",
	"LIB": "Liberia",
	"BHU": "Bhutan",
	"NEP": "Nepal",
	"MON": "Mongolia",
	"NZL": "New Zealand",
	"MLT": "Malta",
	"CYP": "Cyprus",
	"LIE": "Liechtenstein",
	"ICE": "Iceland",
}


func _resolve_nation_display_name(tag: String) -> String:
	var t := tag.strip_edges().to_upper()
	if MapManager != null and MapManager.has_method("get_country"):
		var country = MapManager.get_country(t)
		if country != null:
			if country is Dictionary and country.has("name"):
				var dn := str(country["name"]).strip_edges()
				# Prefer full name over raw tag stubs
				if not dn.is_empty() and dn.to_upper() != t:
					return dn
			elif country is Object and "name" in country:
				var on := str(country.name).strip_edges()
				if not on.is_empty() and on.to_upper() != t:
					return on
	if _NATION_DISPLAY_NAMES.has(t):
		return str(_NATION_DISPLAY_NAMES[t])
	return t


func _resolve_capital_province_id(tag: String, provinces: Dictionary) -> int:
	var t := tag.strip_edges().to_upper()
	var cap_id := -1
	if MapManager != null and MapManager.has_method("get_country"):
		var country = MapManager.get_country(t)
		if country is Dictionary:
			cap_id = int(country.get("capital_province_id", country.get("capital", -1)))
		elif country is Object and "capital_province_id" in country:
			cap_id = int(country.capital_province_id)
	if cap_id >= 0 and provinces.has(cap_id):
		var cp: Province = provinces[cap_id]
		if cp != null and not cp.is_sea:
			var ot := cp.owner_tag.strip_edges().to_upper()
			var ct := cp.controller_tag.strip_edges().to_upper()
			if ot == t or ct == t or ot.is_empty():
				return cap_id
	for pid_var in provinces.keys():
		var pid := int(pid_var)
		var prov: Province = provinces[pid]
		if prov == null or prov.is_sea:
			continue
		if prov.owner_tag.strip_edges().to_upper() != t:
			continue
		if prov.has_feature("capital"):
			return pid
	return -1


func _owned_land_pids(tag: String, provinces: Dictionary) -> Array[int]:
	var t := tag.strip_edges().to_upper()
	var out: Array[int] = []
	for pid_var in provinces.keys():
		var pid := int(pid_var)
		var prov: Province = provinces[pid]
		if prov == null or prov.is_sea:
			continue
		if prov.owner_tag.strip_edges().to_upper() == t:
			out.append(pid)
	return out


func _neighbor_pids(pid: int, province: Province) -> Array:
	if province != null and province.adjacencies.size() > 0:
		return province.adjacencies
	if MapManager != null and MapManager.has_method("get_adjacency_system"):
		var adj = MapManager.get_adjacency_system()
		if adj != null and adj.has_method("get_neighbors"):
			return adj.get_neighbors(pid)
		if adj != null and adj.has_method("get_land_neighbors"):
			return adj.get_land_neighbors(pid)
	return []


## Centroid of the connected landmass that contains the capital (not the capital city pin).
## Fixes UK "United Kingdom" sitting on London / hanging off the island.
func _capital_landmass_centroid(tag: String, province_centroids: Dictionary, provinces: Dictionary) -> Vector2:
	var owned := _owned_land_pids(tag, provinces)
	if owned.is_empty():
		return Vector2.INF
	var owned_set: Dictionary = {}
	for pid in owned:
		owned_set[pid] = true

	var cap_id := _resolve_capital_province_id(tag, provinces)
	var seed_id := cap_id if cap_id >= 0 and owned_set.has(cap_id) else owned[0]

	# BFS through same-owner land neighbors → capital's contiguous landmass.
	var component: Array[int] = []
	var q: Array[int] = [seed_id]
	var seen: Dictionary = {seed_id: true}
	while not q.is_empty():
		var cur: int = int(q.pop_front())
		component.append(cur)
		var prov: Province = provinces.get(cur) as Province
		for nid_v in _neighbor_pids(cur, prov):
			var nid: int = int(nid_v)
			if seen.has(nid) or not owned_set.has(nid):
				continue
			if not province_centroids.has(nid):
				continue
			seen[nid] = true
			q.append(nid)

	# Population-weighted centroid of that landmass (inland visual center).
	var sum := Vector2.ZERO
	var wsum := 0.0
	for pid in component:
		if not province_centroids.has(pid):
			continue
		var prov2: Province = provinces.get(pid) as Province
		var w := 1.0
		if prov2 != null:
			w = maxf(1.0, float(prov2.population) / 40000.0)
		sum += (province_centroids[pid] as Vector2) * w
		wsum += w
	if wsum <= 0.0:
		return Vector2.INF
	return sum / wsum


func _main_mass_centroid(tag: String, province_centroids: Dictionary, provinces: Dictionary) -> Vector2:
	## Largest connected same-owner landmass by province count (fallback without capital).
	var owned := _owned_land_pids(tag, provinces)
	if owned.is_empty():
		return Vector2.INF
	var owned_set: Dictionary = {}
	for pid in owned:
		owned_set[pid] = true
	var best: Array[int] = []
	var global_seen: Dictionary = {}
	for start in owned:
		if global_seen.has(start):
			continue
		var comp: Array[int] = []
		var q: Array[int] = [start]
		global_seen[start] = true
		while not q.is_empty():
			var cur: int = int(q.pop_front())
			comp.append(cur)
			var prov: Province = provinces.get(cur) as Province
			for nid_v in _neighbor_pids(cur, prov):
				var nid: int = int(nid_v)
				if global_seen.has(nid) or not owned_set.has(nid):
					continue
				if not province_centroids.has(nid):
					continue
				global_seen[nid] = true
				q.append(nid)
		if comp.size() > best.size():
			best = comp
	var sum := Vector2.ZERO
	var wsum := 0.0
	for pid in best:
		if not province_centroids.has(pid):
			continue
		var prov2: Province = provinces.get(pid) as Province
		var w := maxf(1.0, float(prov2.population) / 40000.0) if prov2 else 1.0
		sum += (province_centroids[pid] as Vector2) * w
		wsum += w
	if wsum <= 0.0:
		return Vector2.INF
	return sum / wsum


func _build_nation_labels(province_centroids: Dictionary, provinces: Dictionary) -> void:
	var by_tag: Dictionary = {}  # tag -> {sum, count, color, name, pop}
	for pid_var in province_centroids.keys():
		var pid := int(pid_var)
		if not provinces.has(pid):
			continue
		var prov: Province = provinces[pid]
		if prov == null or prov.is_sea:
			continue
		var tag := prov.owner_tag.strip_edges().to_upper()
		if tag.is_empty():
			continue
		var c: Vector2 = province_centroids[pid]
		if not by_tag.has(tag):
			var col := Color(0.85, 0.88, 0.95, 0.95)
			if MapManager.has_method("get_country_color"):
				col = MapManager.get_country_color(tag)
			by_tag[tag] = {
				"sum": Vector2.ZERO,
				"count": 0,
				"pop": 0,
				"color": col,
				"name": _resolve_nation_display_name(tag),
			}
		var entry: Dictionary = by_tag[tag]
		entry["sum"] = (entry["sum"] as Vector2) + c
		entry["count"] = int(entry["count"]) + 1
		entry["pop"] = int(entry["pop"]) + int(prov.population)

	# Prefer majors first so FRA/ENG/ITA/SOV win collision resolution over LUX-size tags.
	var tags_sorted: Array = by_tag.keys()
	tags_sorted.sort_custom(func(a, b):
		return int(by_tag[a]["count"]) > int(by_tag[b]["count"])
	)
	for tag_var in tags_sorted:
		var tag := str(tag_var)
		var e: Dictionary = by_tag[tag]
		var n := int(e["count"])
		if n <= 0:
			continue
		# Skip tiny minors at strategic (noise); still label if ≥4 or known major table.
		if n < 4 and not _NATION_DISPLAY_NAMES.has(tag):
			continue
		# Placement: capital's contiguous landmass center (not city pin) → largest mass → mean.
		var center := _capital_landmass_centroid(tag, province_centroids, provinces)
		if center == Vector2.INF:
			center = _main_mass_centroid(tag, province_centroids, provinces)
		if center == Vector2.INF:
			center = (e["sum"] as Vector2) / float(n)
		# Scale by province count + population (HOI/EU style: larger countries = larger names).
		var pop := int(e.get("pop", 0))
		var font_px := 14
		if n >= 200 or pop >= 40_000_000:
			font_px = 28
		elif n >= 80 or pop >= 15_000_000:
			font_px = 24
		elif n >= 30 or pop >= 5_000_000:
			font_px = 20
		elif n >= 12:
			font_px = 17
		else:
			font_px = 14
		var min_z := nation_label_min_zoom(tag, n)
		if min_z > 0.0:
			font_px = mini(font_px, 12)
		var lbl := _make_label(str(e["name"]), center, font_px, e["color"] as Color)
		lbl.name = "NationLabel_%s" % tag
		if min_z > 0.0:
			lbl.set_meta("min_zoom", min_z)
		add_child(lbl)
		_fit_and_center_label(lbl)
		_nation_labels[tag] = lbl
	_add_india_region_label(province_centroids)
	# B4-min: rectangle collisions are resolved per zoom in _layout_nation_labels,
	# after the zoom font is applied (the old build-time pass was undone by the
	# next _fit_and_center_label, which recentres on label_anchor).


## B4-min: "India" label over British India / the Raj. Nation labels are one per
## owner tag and India is owned by ENG, so this is a display-only region label.
## No ownership or tag changes (the RAJ tag is a later seed slice).
## world_accurate province ids of mainland British India (1936); the Andaman and
## Nicobar Islands and Lakshadweep are left out so the centre stays on the mainland.
const _INDIA_REGION_PIDS: Array[int] = [
	902131, 902660, 902663, 902669, 902670, 902674, 902675, 902676, 902692,
	902697, 902700, 902719, 902727, 902730, 903574, 903575, 903576, 903577,
	903579, 903582, 903586, 903592, 905757, 905758, 905761, 905762, 905771,
]
const INDIA_REGION_LABEL_KEY := "INDIA_REGION"


func _add_india_region_label(province_centroids: Dictionary) -> void:
	var sum := Vector2.ZERO
	var count := 0
	for pid in _INDIA_REGION_PIDS:
		if not province_centroids.has(pid):
			continue
		sum += province_centroids[pid] as Vector2
		count += 1
	# Other map data dirs do not use these ids: add nothing there.
	if count < 8:
		return
	var col := Color(0.85, 0.88, 0.95, 0.95)
	if MapManager.has_method("get_country_color"):
		col = MapManager.get_country_color("ENG")
	var lbl := _make_label("India", sum / float(count), 24, col)
	lbl.name = "NationLabel_%s" % INDIA_REGION_LABEL_KEY
	add_child(lbl)
	_fit_and_center_label(lbl)
	_nation_labels[INDIA_REGION_LABEL_KEY] = lbl


func _build_region_labels(province_centroids: Dictionary) -> void:
	if not MapManager.has_method("get_all_strategic_regions"):
		return
	var regions: Dictionary = MapManager.get_all_strategic_regions()
	for rid_var in regions.keys():
		var rid := int(rid_var)
		var reg: Dictionary = regions[rid_var]
		if reg.is_empty():
			continue
		var pids: Array = reg.get("province_ids", [])
		var sum := Vector2.ZERO
		var count := 0
		for pid_var in pids:
			var pid := int(pid_var)
			if not province_centroids.has(pid):
				continue
			sum += province_centroids[pid] as Vector2
			count += 1
		if count <= 0:
			continue
		var center := sum / float(count)
		var rname := str(reg.get("name", MapManager.get_strategic_region_name(rid)))
		var lbl := _make_label(rname, center, 16, Color(0.78, 0.82, 0.92, 0.9))
		lbl.name = "RegionLabel_%d" % rid
		add_child(lbl)
		_fit_and_center_label(lbl)
		_region_labels[rid] = lbl


## Stream 2: state names for states mapmode (operational zoom). Prefer ScenarioLoader names.
## Budget: Maginot / near-front reserve, then Europe-local geo-grid, then RoW grid —
## never pure province_n or A–F name rank (that starved Lorraine / Rhineland).
func _build_state_labels(province_centroids: Dictionary, provinces: Dictionary) -> void:
	var by_state: Dictionary = {}  # sid -> {sum, count, name, europe_nuts}
	var loader: Node = null
	var tree := get_tree()
	if tree != null:
		loader = tree.root.find_child("ScenarioLoader", true, false)
	if loader == null:
		loader = get_node_or_null("/root/ScenarioLoader")
	for pid_var in province_centroids.keys():
		var pid := int(pid_var)
		if not provinces.has(pid):
			continue
		var prov: Province = provinces[pid]
		if prov == null or prov.is_sea:
			continue
		var sid := 0
		if loader != null and loader.has_method("get_province_state_id"):
			sid = int(loader.get_province_state_id(pid))
		elif typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province_state_id"):
			sid = int(MapManager.get_province_state_id(pid))
		if sid <= 0:
			continue
		var c: Vector2 = province_centroids[pid]
		if not by_state.has(sid):
			var sname := "State %d" % sid
			if loader != null and loader.has_method("get_state_name"):
				sname = str(loader.get_state_name(sid))
			by_state[sid] = {
				"sum": Vector2.ZERO,
				"count": 0,
				"name": sname,
				"europe_nuts": false,
			}
		var entry: Dictionary = by_state[sid]
		entry["sum"] = (entry["sum"] as Vector2) + c
		entry["count"] = int(entry["count"]) + 1
		# Europe NUTS block (accurate board IDs 710000+)
		if pid >= 710000 and pid < 800000:
			entry["europe_nuts"] = true
	var all_rows: Array = []
	for sid_var in by_state.keys():
		var e2: Dictionary = by_state[sid_var]
		var n2 := int(e2["count"])
		if n2 <= 0:
			continue
		var center2: Vector2 = (e2["sum"] as Vector2) / float(n2)
		all_rows.append({
			"sid": int(sid_var),
			"count": n2,
			"name": str(e2["name"]),
			"center": center2,
			"europe_nuts": bool(e2.get("europe_nuts", false)),
		})
	var budget := 120
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province_count"):
		var nprov := int(MapManager.get_province_count())
		if nprov >= 5000:
			budget = 120
		elif nprov >= 2000:
			budget = 96
	var selected: Array = _select_state_labels_for_budget(all_rows, budget, 48, 16)
	var state_nodes: Array[Label] = []
	for row in selected:
		var sid := int(row["sid"])
		var center: Vector2 = row["center"] as Vector2
		var lbl := _make_label(str(row["name"]), center, 15, Color(0.92, 0.88, 0.72, 0.92))
		lbl.name = "StateLabel_%d" % sid
		lbl.visible = false
		add_child(lbl)
		_fit_and_center_label(lbl)
		_state_labels[sid] = lbl
		state_nodes.append(lbl)
	_resolve_label_collisions(state_nodes, 110.0)


## Mirror pure map_state_labels_surface_product.is_maginot_near_front_label.
func _is_maginot_near_front_row(row: Dictionary) -> bool:
	if not bool(row.get("europe_nuts", false)):
		return false
	var n := str(row.get("name", "")).strip_edges().to_lower()
	if n.begins_with("northern "):
		return false
	var keys: PackedStringArray = PackedStringArray([
		"alsace", "lorraine", "rhineland", "baden", "champagne", "burgundy",
		"île-de-france", "ile-de-france", "flanders", "wallonia", "westphalia",
		"saarland", "moselle", "palatinate", "picardy", "bavaria", "hesse",
	])
	for k in keys:
		if n.contains(k):
			return true
	return false


func _europe_nuts_count(rows: Array) -> int:
	var n := 0
	for r in rows:
		if bool(r.get("europe_nuts", false)):
			n += 1
	return n


## Mirror pure map_state_labels_surface_product.select_state_labels_for_budget.
func _select_state_labels_for_budget(all_rows: Array, budget: int, europe_quota: int, maginot_theater_quota: int = 16) -> Array:
	if all_rows.is_empty() or budget <= 0:
		return []
	var eq := maxi(1, mini(europe_quota, budget))
	var tq := maxi(0, mini(maginot_theater_quota, eq))
	var europe: Array = []
	for r in all_rows:
		if bool(r.get("europe_nuts", false)):
			europe.append(r)
	var theater: Array = []
	for er0 in europe:
		if _is_maginot_near_front_row(er0):
			theater.append(er0)
	theater.sort_custom(func(a, b):
		var ca := int(a.get("count", 0))
		var cb := int(b.get("count", 0))
		if ca != cb:
			return ca > cb
		return str(a.get("name", "")) < str(b.get("name", ""))
	)
	var picked: Array = []
	var picked_ids: Dictionary = {}
	for i in range(mini(tq, theater.size())):
		var tr: Dictionary = theater[i]
		picked.append(tr)
		picked_ids[int(tr["sid"])] = true
	var europe_remain := eq - picked.size()
	var europe_left: Array = []
	for er1 in europe:
		if not picked_ids.has(int(er1["sid"])):
			europe_left.append(er1)
	if europe_remain > 0 and not europe_left.is_empty():
		var eu_grid: Array = _geo_grid_pick_state_rows(europe_left, europe_remain, 5, 4)
		for g0 in eu_grid:
			var esid := int(g0["sid"])
			if picked_ids.has(esid):
				continue
			picked.append(g0)
			picked_ids[esid] = true
			if _europe_nuts_count(picked) >= eq:
				break
		if _europe_nuts_count(picked) < eq:
			europe_left.sort_custom(func(a, b): return int(a.get("count", 0)) > int(b.get("count", 0)))
			for er2 in europe_left:
				var sid_e := int(er2["sid"])
				if picked_ids.has(sid_e):
					continue
				picked.append(er2)
				picked_ids[sid_e] = true
				if _europe_nuts_count(picked) >= eq:
					break
	var remain := budget - picked.size()
	var leftover: Array = []
	for r2 in all_rows:
		if not picked_ids.has(int(r2["sid"])):
			leftover.append(r2)
	if remain > 0 and not leftover.is_empty():
		var grid_pick: Array = _geo_grid_pick_state_rows(leftover, remain)
		for g in grid_pick:
			var gsid := int(g["sid"])
			if picked_ids.has(gsid):
				continue
			picked.append(g)
			picked_ids[gsid] = true
			if picked.size() >= budget:
				break
		remain = budget - picked.size()
	if remain > 0:
		leftover.sort_custom(func(a, b): return int(a.get("count", 0)) > int(b.get("count", 0)))
		for r3 in leftover:
			var sid3 := int(r3["sid"])
			if picked_ids.has(sid3):
				continue
			picked.append(r3)
			picked_ids[sid3] = true
			if picked.size() >= budget:
				break
	return picked


func _geo_grid_pick_state_rows(rows: Array, budget: int, cols: int = 6, row_n: int = 4) -> Array:
	if rows.is_empty() or budget <= 0:
		return []
	var minx := 1e12
	var maxx := -1e12
	var miny := 1e12
	var maxy := -1e12
	for r in rows:
		var c: Vector2 = r["center"] as Vector2
		minx = minf(minx, c.x)
		maxx = maxf(maxx, c.x)
		miny = minf(miny, c.y)
		maxy = maxf(maxy, c.y)
	var span_x := maxf(maxx - minx, 1.0)
	var span_y := maxf(maxy - miny, 1.0)
	var cells: Dictionary = {}  # Vector2i -> Array
	for r in rows:
		var c2: Vector2 = r["center"] as Vector2
		var gx := int((c2.x - minx) / span_x * float(cols))
		var gy := int((c2.y - miny) / span_y * float(row_n))
		gx = clampi(gx, 0, cols - 1)
		gy = clampi(gy, 0, row_n - 1)
		var key := Vector2i(gx, gy)
		if not cells.has(key):
			cells[key] = []
		(cells[key] as Array).append(r)
	for k in cells.keys():
		var arr: Array = cells[k]
		arr.sort_custom(func(a, b): return int(a.get("count", 0)) > int(b.get("count", 0)))
		cells[k] = arr
	var out: Array = []
	var seen: Dictionary = {}
	var depth := 0
	var keys: Array = cells.keys()
	keys.sort_custom(func(a, b):
		var va: Vector2i = a
		var vb: Vector2i = b
		if va.y != vb.y:
			return va.y < vb.y
		return va.x < vb.x
	)
	while out.size() < budget and depth < 32:
		var progress := false
		for ck in keys:
			var group: Array = cells[ck]
			if depth >= group.size():
				continue
			var row: Dictionary = group[depth]
			var sid := int(row["sid"])
			if seen.has(sid):
				continue
			seen[sid] = true
			out.append(row)
			progress = true
			if out.size() >= budget:
				break
		if not progress:
			break
		depth += 1
	return out


## B4-min label layout (Ink section 8: rectangle overlap of the real label boxes).
## Runs after the zoom font is applied. Each nation label starts from its home
## anchor, overlapping boxes are pushed apart along the axis of least overlap
## (larger labels move less), drift from home is capped in screen pixels, and a
## lower-priority label that still overlaps a higher-priority one is hidden
## (meta collision_hidden) until the zoom gives it room again.
const NATION_LABEL_COLLIDE_PAD_PX := 4.0
const NATION_LABEL_MAX_DRIFT_PX := 110.0
const NATION_LABEL_LAYOUT_PASSES := 16
var _nation_layout_dirty: bool = true
var _nation_layout_zoom: float = -1.0


func _nation_label_is_fixed(l: Label) -> bool:
	return l.has_meta("force_visible") and bool(l.get_meta("force_visible"))


func _nation_label_collision_hidden(l: Label) -> bool:
	return l.has_meta("collision_hidden") and bool(l.get_meta("collision_hidden"))


func _layout_nation_labels() -> void:
	var z := maxf(_camera_zoom, 0.01)
	if not _nation_layout_dirty and absf(z - _nation_layout_zoom) < 0.0001:
		return
	_nation_layout_dirty = false
	_nation_layout_zoom = z
	var labels: Array[Label] = []
	for lbl in _nation_labels.values():
		if not (lbl is Label) or not is_instance_valid(lbl):
			continue
		var l := lbl as Label
		if not l.has_meta("label_home") and l.has_meta("label_anchor"):
			l.set_meta("label_home", l.get_meta("label_anchor"))
		if l.has_meta("label_home") and not _nation_label_is_fixed(l):
			l.set_meta("label_anchor", l.get_meta("label_home"))
		l.set_meta("collision_hidden", false)
		if not _nation_label_is_fixed(l) and l.has_meta("min_zoom") and z < float(l.get_meta("min_zoom")):
			l.set_meta("collision_hidden", true)
			l.visible = false
			continue
		var px := _nation_font_px_for_zoom(_nation_rank_px(l, MapZoomLODScript.nation_label_font_px(_current_tier)))
		if px <= 0 and not _nation_label_is_fixed(l):
			continue
		if px > 0 and not _nation_label_is_fixed(l):
			l.add_theme_font_size_override("font_size", px)
		_fit_and_center_label(l)
		labels.append(l)
	if labels.size() < 2:
		return
	var pad := NATION_LABEL_COLLIDE_PAD_PX / z
	var max_drift := NATION_LABEL_MAX_DRIFT_PX / z
	for _pass in NATION_LABEL_LAYOUT_PASSES:
		var moved := false
		for i in range(labels.size()):
			var la := labels[i]
			for j in range(i + 1, labels.size()):
				var lb := labels[j]
				var fixed_a := _nation_label_is_fixed(la)
				var fixed_b := _nation_label_is_fixed(lb)
				if fixed_a and fixed_b:
					continue
				var ra := Rect2(la.position, la.size).grow(pad)
				var rb := Rect2(lb.position, lb.size).grow(pad)
				if not ra.intersects(rb):
					continue
				var ov := ra.intersection(rb)
				var horiz := ov.size.x <= ov.size.y
				var amount := (ov.size.x if horiz else ov.size.y) + 1.0 / z
				var ca := la.position + la.size * 0.5
				var cb := lb.position + lb.size * 0.5
				var dir := signf((ca.x - cb.x) if horiz else (ca.y - cb.y))
				if is_zero_approx(dir):
					dir = 1.0
				var wa := float(_nation_rank_px(la, 14))
				var wb := float(_nation_rank_px(lb, 14))
				var move_a := wb / (wa + wb)
				var move_b := wa / (wa + wb)
				if fixed_a:
					move_a = 0.0
					move_b = 1.0
				elif fixed_b:
					move_a = 1.0
					move_b = 0.0
				var push := (Vector2(dir, 0.0) if horiz else Vector2(0.0, dir)) * amount
				la.position += push * move_a
				lb.position -= push * move_b
				moved = true
		for l in labels:
			if _nation_label_is_fixed(l) or not l.has_meta("label_home"):
				continue
			var home := l.get_meta("label_home") as Vector2
			var off := l.position + l.size * 0.5 - home
			var d := off.length()
			if d > max_drift:
				l.position = home + off * (max_drift / d) - l.size * 0.5
		if not moved:
			break
	# Priority: larger rank first, then larger box. Hide the loser of a remaining overlap.
	var order: Array[Label] = labels.duplicate()
	order.sort_custom(func(a: Label, b: Label) -> bool:
		var ra_px := _nation_rank_px(a, 14)
		var rb_px := _nation_rank_px(b, 14)
		if ra_px != rb_px:
			return ra_px > rb_px
		return a.size.x * a.size.y > b.size.x * b.size.y
	)
	var kept: Array[Label] = []
	for l in order:
		var clash := false
		if not _nation_label_is_fixed(l):
			var rl := Rect2(l.position, l.size)
			for k in kept:
				if rl.intersects(Rect2(k.position, k.size)):
					clash = true
					break
		if clash:
			l.set_meta("collision_hidden", true)
			l.visible = false
		else:
			kept.append(l)
			# A label panned out of view may have been hidden by an earlier cull;
			# re-show it if the tier and zoom allow it.
			if not l.visible and not _nation_label_is_fixed(l):
				var show_n: bool = MapZoomLODScript.show_nation_labels(_current_tier) and _current_map_mode != "states"
				if show_n and not _nation_labels_hidden_by_close_zoom() and _nation_label_in_view(l, false):
					l.visible = true
	# Remember the resolved centres so later refits (pan, tier) keep the layout.
	for l in labels:
		if _nation_label_is_fixed(l):
			continue
		l.set_meta("label_anchor", l.position + l.size * 0.5)


func _resolve_label_collisions(labels: Array, min_sep: float) -> void:
	if labels.size() < 2:
		return
	for _pass in 3:
		for i in range(labels.size()):
			var la: Label = labels[i] as Label
			if la == null:
				continue
			if la.has_meta("force_visible") and bool(la.get_meta("force_visible")):
				continue
			for j in range(i + 1, labels.size()):
				var lb: Label = labels[j] as Label
				if lb == null:
					continue
				if lb.has_meta("force_visible") and bool(lb.get_meta("force_visible")):
					continue
				var delta := la.position - lb.position
				var dist := delta.length()
				if dist >= min_sep:
					continue
				var push := Vector2(min_sep, 0.0)
				if dist > 0.01:
					push = delta.normalized() * ((min_sep - dist) * 0.5)
				la.position += push
				lb.position -= push


func _make_label(text: String, pos: Vector2, font_px: int, col: Color) -> Label:
	var lbl := Label.new()
	lbl.text = text
	lbl.position = pos
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Readable on bright solid fills (GER red / FRA blue): light text + strong dark outline (HOI/EU4).
	var readable := Color(0.96, 0.97, 1.0, 0.96)
	# Keep a hint of nation hue in the text without washing into the fill.
	readable = readable.lerp(Color(col.r, col.g, col.b, 1.0), 0.08)
	lbl.add_theme_font_size_override("font_size", maxi(font_px, 14))
	lbl.add_theme_color_override("font_color", readable)
	lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
	lbl.add_theme_constant_override("outline_size", 4)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.z_as_relative = false
	lbl.z_index = NATION_LABEL_Z
	lbl.scale = Vector2.ONE
	lbl.clip_text = false
	lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.set_meta("label_anchor", pos)
	lbl.set_meta("nation_rank_px", maxi(font_px, 14))
	return lbl


func force_nation_label_at(tag: String, world_pos: Vector2, display_name: String = "") -> void:
	if world_pos == Vector2.ZERO:
		return
	var t := tag.strip_edges().to_upper()
	var name_s := display_name.strip_edges()
	if name_s.is_empty():
		name_s = _resolve_nation_display_name(t)
	var lbl: Label = _nation_labels.get(t) as Label if _nation_labels.has(t) else null
	if lbl == null or not is_instance_valid(lbl):
		var col := Color(0.92, 0.22, 0.16, 0.96)
		if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_country_color"):
			col = MapManager.get_country_color(t)
		lbl = _make_label(name_s, world_pos, 24, col)
		lbl.name = "NationLabel_%s" % t
		add_child(lbl)
		_nation_labels[t] = lbl
		lbl.set_meta("nation_rank_px", 24)
	else:
		lbl.text = name_s
	lbl.set_meta("label_anchor", world_pos)
	lbl.set_meta("force_visible", true)
	lbl.z_index = NATION_LABEL_Z
	lbl.scale = Vector2.ONE
	var force_px: int = _nation_font_px_for_zoom(26)
	if force_px <= 0:
		force_px = 22
	lbl.add_theme_font_size_override("font_size", force_px)
	_apply_nation_fade_modulate(lbl, _nation_alpha_for_zoom())
	lbl.set_meta("cached_font_px", force_px)
	lbl.set_meta("cached_alpha", _nation_alpha_for_zoom())
	lbl.visible = true
	_fit_and_center_label(lbl)


func _fit_and_center_label(lbl: Label) -> void:
	lbl.scale = Vector2.ONE
	lbl.reset_size()
	var ms := lbl.get_minimum_size()
	lbl.custom_minimum_size = Vector2(ms.x + 16.0, ms.y + 10.0)
	lbl.reset_size()
	lbl.scale = Vector2.ONE
	if lbl.has_meta("label_anchor"):
		lbl.position = (lbl.get_meta("label_anchor") as Vector2) - lbl.size * 0.5
	else:
		lbl.position = lbl.position - lbl.size * 0.5


func _apply_tier_visibility(tier: int) -> void:
	var show_n: bool = MapZoomLODScript.show_nation_labels(tier)
	var show_r: bool = MapZoomLODScript.show_region_labels(tier)
	# Hide nation labels when states mapmode is active so state names own the surface.
	if _current_map_mode == "states":
		show_n = false
	var nation_px: int = MapZoomLODScript.nation_label_font_px(tier)
	var region_px: int = MapZoomLODScript.region_label_font_px(tier)
	for lbl in _nation_labels.values():
		if lbl is Label:
			var l := lbl as Label
			var force := l.has_meta("force_visible") and bool(l.get_meta("force_visible"))
			var anchor: Vector2 = l.position
			if l.has_meta("label_anchor"):
				anchor = l.get_meta("label_anchor") as Vector2
			var in_view := (
				force
				or not _viewport_culling_active
				or _viewport_rect.size == Vector2.ZERO
				or _viewport_rect.has_point(anchor)
				or _viewport_rect.has_point(l.position)
			)
			var zoom_px: int = _nation_font_px_for_zoom(_nation_rank_px(l, nation_px))
			l.visible = (show_n or force) and in_view and zoom_px > 0 and not _nation_labels_hidden_by_close_zoom() \
				and (force or not _nation_label_collision_hidden(l))
			if l.visible:
				l.scale = Vector2.ONE
				l.add_theme_font_size_override("font_size", zoom_px)
				_apply_nation_fade_modulate(l, _nation_alpha_for_zoom())
				l.set_meta("cached_font_px", zoom_px)
				l.set_meta("cached_alpha", _nation_alpha_for_zoom())
				_fit_and_center_label(l)
	_layout_nation_labels()
	for rid_var in _region_labels.keys():
		var lbl_r: Variant = _region_labels[rid_var]
		if lbl_r is Label:
			var lr := lbl_r as Label
			lr.add_theme_font_size_override("font_size", region_px)
	_apply_region_label_visibility(show_r)
	_apply_state_label_visibility()


func _apply_region_label_visibility(force_show_tier: bool = false) -> void:
	var show_r: bool = force_show_tier or MapZoomLODScript.show_region_labels(_current_tier)
	if _current_map_mode == "states":
		show_r = false
	for rid_var in _region_labels.keys():
		var rid := int(rid_var)
		var lbl: Variant = _region_labels[rid_var]
		if not (lbl is Label):
			continue
		var l := lbl as Label
		var active := show_r and _hover_region_id >= 0 and rid == _hover_region_id
		l.visible = active
		if active:
			l.add_theme_font_size_override("font_size", MapZoomLODScript.region_label_font_px(_current_tier))
			var c2 := l.get_theme_color("font_color")
			c2.a = MapZoomLODScript.label_alpha_for_tier(_current_tier, "region")
			l.add_theme_color_override("font_color", c2)


func _apply_state_label_visibility() -> void:
	var show_s: bool = MapZoomLODScript.show_state_labels(_current_tier, _current_map_mode)
	var font_px: int = MapZoomLODScript.state_label_font_px(_current_tier)
	for sid_var in _state_labels.keys():
		var lbl: Variant = _state_labels[sid_var]
		if not (lbl is Label):
			continue
		var l := lbl as Label
		var in_view := (
			not _viewport_culling_active
			or _viewport_rect.size == Vector2.ZERO
			or _viewport_rect.has_point(l.position)
		)
		l.visible = show_s and in_view
		if show_s:
			l.add_theme_font_size_override("font_size", font_px)
			var c3 := l.get_theme_color("font_color")
			c3.a = MapZoomLODScript.label_alpha_for_tier(_current_tier, "region")
			l.add_theme_color_override("font_color", c3)
			_fit_and_center_label(l)


func _apply_state_visibility_only() -> void:
	var show_s: bool = MapZoomLODScript.show_state_labels(_current_tier, _current_map_mode)
	for sid_var in _state_labels.keys():
		var lbl: Variant = _state_labels[sid_var]
		if not (lbl is Label):
			continue
		var l := lbl as Label
		var in_view := (
			not _viewport_culling_active
			or _viewport_rect.size == Vector2.ZERO
			or _viewport_rect.has_point(l.position)
		)
		l.visible = show_s and in_view


func seed_debug_state_label(sid: int, text: String, world_pos: Vector2) -> Label:
	var existing: Label = _state_labels.get(sid) as Label if _state_labels.has(sid) else null
	if existing != null and is_instance_valid(existing):
		existing.queue_free()
	var lbl := _make_label(text, world_pos, 15, Color(0.92, 0.88, 0.72, 0.92))
	lbl.name = "StateLabel_%d" % sid
	lbl.visible = false
	add_child(lbl)
	_state_labels[sid] = lbl
	_built = true
	_fit_and_center_label(lbl)
	return lbl


func seed_debug_nation_label(tag: String, text: String, world_pos: Vector2, rank_px: int = 28) -> Label:
	var t := tag.strip_edges().to_upper()
	var existing: Label = _nation_labels.get(t) as Label if _nation_labels.has(t) else null
	if existing != null and is_instance_valid(existing):
		existing.queue_free()
	var lbl := _make_label(text, world_pos, rank_px, Color(0.85, 0.88, 0.95, 0.95))
	lbl.name = "NationLabel_%s" % t
	add_child(lbl)
	_nation_labels[t] = lbl
	_built = true
	_camera_zoom = MapZoomLODScript.read_camera_zoom(get_viewport())
	_fit_and_center_label(lbl)
	_apply_nation_close_zoom()
	return lbl


func _viewport_height_px() -> float:
	var vp := get_viewport()
	if vp != null:
		var sz: Vector2 = vp.get_visible_rect().size
		if sz.y >= 64.0:
			return sz.y
	return 720.0


func _nation_labels_hidden_by_close_zoom() -> bool:
	return MapZoomLODScript.nation_label_hidden_for_camera(_camera_zoom)


func _nation_alpha_for_zoom() -> float:
	return MapZoomLODScript.nation_label_alpha_for_camera(_camera_zoom)


func _nation_font_px_for_zoom(base_px: int) -> int:
	# Rasterize at target_screen / zoom so Camera2D shrinks a larger glyph.
	# Never compensate with Label.scale — that magnifies a low-res texture.
	var px: int = MapZoomLODScript.nation_label_font_px_for_camera(_camera_zoom, _viewport_height_px())
	if px <= 0:
		return 0
	if base_px >= 24:
		return px
	if base_px >= 17:
		return maxi(MapZoomLODScript.NATION_LABEL_FONT_PX_MIN, int(round(float(px) * 0.88)))
	return maxi(MapZoomLODScript.NATION_LABEL_FONT_PX_MIN, int(round(float(px) * 0.78)))


func _nation_rank_px(lbl: Label, fallback_px: int) -> int:
	if lbl != null and lbl.has_meta("nation_rank_px"):
		return int(lbl.get_meta("nation_rank_px"))
	return fallback_px


func nation_label_debug_metrics(tag: String = "GER") -> Dictionary:
	var t := tag.strip_edges().to_upper()
	var lbl: Label = _nation_labels.get(t) as Label if _nation_labels.has(t) else null
	var font_px := 0
	var node_scale := 1.0
	var visible := false
	var modulate_a := 1.0
	var outline_a := 0.95
	if lbl != null and is_instance_valid(lbl):
		visible = lbl.visible
		node_scale = maxf(lbl.scale.x, lbl.scale.y)
		modulate_a = lbl.modulate.a
		outline_a = lbl.get_theme_color("font_outline_color").a
		if visible:
			font_px = int(lbl.get_theme_font_size("font_size"))
	var vh := _viewport_height_px()
	var effective := MapZoomLODScript.nation_label_effective_screen_px(font_px, _camera_zoom, node_scale)
	return {
		"tag": t,
		"zoom": _camera_zoom,
		"viewport_h": vh,
		"font_px": font_px,
		"node_scale": node_scale,
		"effective_screen_px": effective,
		"height_ratio": MapZoomLODScript.nation_label_height_ratio(font_px, _camera_zoom, node_scale, vh),
		"texture_magnified": MapZoomLODScript.nation_label_is_texture_magnified(font_px, _camera_zoom, node_scale),
		"visible": visible,
		"alpha": _nation_alpha_for_zoom(),
		"modulate_a": modulate_a,
		"outline_a": outline_a,
		"visible_count": count_visible_nation_labels(),
	}


func _nation_label_in_view(l: Label, force: bool) -> bool:
	if force or not _viewport_culling_active or _viewport_rect.size == Vector2.ZERO:
		return true
	var anchor: Vector2 = l.position
	if l.has_meta("label_anchor"):
		anchor = l.get_meta("label_anchor") as Vector2
	return _viewport_rect.has_point(anchor) or _viewport_rect.has_point(l.position)


func _apply_nation_close_zoom() -> void:
	if not _built:
		return
	var nation_px: int = MapZoomLODScript.nation_label_font_px(_current_tier)
	var hide := _nation_labels_hidden_by_close_zoom()
	var alpha := _nation_alpha_for_zoom()
	var show_n: bool = MapZoomLODScript.show_nation_labels(_current_tier)
	if _current_map_mode == "states":
		show_n = false
	for lbl in _nation_labels.values():
		if not (lbl is Label):
			continue
		var l := lbl as Label
		var force := l.has_meta("force_visible") and bool(l.get_meta("force_visible"))
		var px := _nation_font_px_for_zoom(_nation_rank_px(l, nation_px))
		if (hide or px <= 0) and not force:
			l.visible = false
			continue
		if px <= 0 and force:
			px = maxi(12, int(round(18.0 / maxf(_camera_zoom, 0.20))))
		var in_view := _nation_label_in_view(l, force)
		l.scale = Vector2.ONE
		l.add_theme_font_size_override("font_size", px)
		_apply_nation_fade_modulate(l, alpha)
		l.set_meta("cached_font_px", px)
		l.set_meta("cached_alpha", alpha)
		l.visible = (show_n or force) and in_view and px > 0 \
			and (force or not _nation_label_collision_hidden(l))
		if l.visible:
			_fit_and_center_label(l)
	_layout_nation_labels()


func _apply_nation_visibility_only() -> void:
	if not _built:
		return
	var nation_px: int = MapZoomLODScript.nation_label_font_px(_current_tier)
	var hide := _nation_labels_hidden_by_close_zoom()
	var alpha := _nation_alpha_for_zoom()
	var show_n: bool = MapZoomLODScript.show_nation_labels(_current_tier)
	if _current_map_mode == "states":
		show_n = false
	for lbl in _nation_labels.values():
		if not (lbl is Label):
			continue
		var l := lbl as Label
		var force := l.has_meta("force_visible") and bool(l.get_meta("force_visible"))
		var cached_px := int(l.get_meta("cached_font_px")) if l.has_meta("cached_font_px") else -1
		var cached_a := float(l.get_meta("cached_alpha")) if l.has_meta("cached_alpha") else -1.0
		var px := cached_px
		if px < 0:
			px = _nation_font_px_for_zoom(_nation_rank_px(l, nation_px))
			if px <= 0 and force:
				px = maxi(12, int(round(18.0 / maxf(_camera_zoom, 0.20))))
		var base_visible := (show_n or force) and px > 0 and (not hide or force)
		var want := base_visible and _nation_label_in_view(l, force) \
			and (force or not _nation_label_collision_hidden(l))
		var was := l.visible
		var style_stale := cached_px != px or absf(cached_a - alpha) > 0.01
		l.visible = want
		if want and ((not was) or style_stale):
			l.scale = Vector2.ONE
			l.add_theme_font_size_override("font_size", px)
			_apply_nation_fade_modulate(l, alpha)
			l.set_meta("cached_font_px", px)
			l.set_meta("cached_alpha", alpha)
			_fit_and_center_label(l)


func debug_measure_position_pan_usec(include_states: bool = false) -> int:
	var t0 := Time.get_ticks_usec()
	_apply_nation_visibility_only()
	if include_states:
		_apply_state_visibility_only()
	return int(Time.get_ticks_usec() - t0)


func debug_measure_forced_pan_frame_usec() -> int:
	var vp := get_viewport()
	if vp == null:
		return 0
	var cam := vp.get_camera_2d()
	if cam == null:
		return 0
	var z := maxf(absf(cam.zoom.x), absf(cam.zoom.y))
	var vp_sz: Vector2 = vp.get_visible_rect().size
	if vp_sz.x < 8.0 or vp_sz.y < 8.0:
		vp_sz = Vector2(1280.0, 720.0)
	var dead := sqrt(_position_dead_sq_for_view(vp_sz / maxf(z, 0.01)))
	_last_box_cam_pos = cam.global_position + Vector2(dead + 8.0, 0.0)
	_last_box_cam_zoom = z
	_last_box_vp_size = vp_sz
	var t0 := Time.get_ticks_usec()
	_sync_live_viewport_box()
	return int(Time.get_ticks_usec() - t0)


func debug_measure_idle_sync_usec() -> int:
	var t0 := Time.get_ticks_usec()
	_sync_live_viewport_box()
	return int(Time.get_ticks_usec() - t0)


func _apply_nation_fade_modulate(l: Label, alpha: float) -> void:
	# Fade fill + outline together. Do not shrink font in the 0.82–0.98 band.
	l.modulate = Color(1.0, 1.0, 1.0, clampf(alpha, 0.0, 1.0))
	if l.has_theme_color_override("font_color"):
		var c := l.get_theme_color("font_color")
		c.a = 0.96
		l.add_theme_color_override("font_color", c)
	if l.has_theme_color_override("font_outline_color"):
		var oc := l.get_theme_color("font_outline_color")
		oc.a = 0.95
		l.add_theme_color_override("font_outline_color", oc)
