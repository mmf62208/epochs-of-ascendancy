# scripts/map/WorldRiverLayer.gd
## Continuous vector river layer (Ship Wave 3).
## Renders Natural Earth 1:10m linemerged equirectangular river polylines cleanly
## above political fills (z=1..5) and below borders (z=15), units, and labels.
extends Node2D

const DEFAULT_RIVERS_PATH := "res://data/map/rivers_world_continuous.json"
const RIVER_CASING_COLOR := Color(0.08, 0.20, 0.36, 0.62)
const RIVER_CORE_COLOR := Color(0.26, 0.58, 0.88, 0.88)

var _rivers: Array = []  # Array of {name: String, scalerank: int, length: float, points: PackedVector2Array}
var _camera_zoom: float = 0.7
var _loaded_path: String = ""
var _enabled: bool = true


func set_enabled(on: bool) -> void:
	_enabled = on
	visible = on
	queue_redraw()


func is_enabled() -> bool:
	return _enabled


func set_camera_zoom(z: float) -> void:
	var clamped := maxf(z, 0.1)
	if absf(clamped - _camera_zoom) > 0.04:
		_camera_zoom = clamped
		queue_redraw()


func get_river_count() -> int:
	return _rivers.size()


func has_river_named(target_name: String) -> bool:
	var want := target_name.strip_edges().to_lower()
	for rec_v in _rivers:
		var rec: Dictionary = rec_v
		if str(rec.get("name", "")).strip_edges().to_lower() == want:
			return true
	return false


func get_river_polylines(target_name: String) -> Array:
	var want := target_name.strip_edges().to_lower()
	var out: Array = []
	for rec_v in _rivers:
		var rec: Dictionary = rec_v
		if str(rec.get("name", "")).strip_edges().to_lower() == want:
			out.append(rec.get("points", PackedVector2Array()))
	return out


func load_world_rivers(
	world_mode: bool = true,
	geometry_is_world_native: bool = true,
	json_path: String = DEFAULT_RIVERS_PATH,
) -> int:
	if not world_mode:
		_rivers.clear()
		_loaded_path = ""
		queue_redraw()
		return 0
	if _loaded_path == json_path and not _rivers.is_empty():
		return _rivers.size()
	_rivers.clear()
	if not FileAccess.file_exists(json_path):
		push_warning("WorldRiverLayer: river file missing: " + json_path)
		return 0
	var f := FileAccess.open(json_path, FileAccess.READ)
	if f == null:
		push_warning("WorldRiverLayer: could not open: " + json_path)
		return 0
	var json := JSON.new()
	var err := json.parse(f.get_as_text())
	f.close()
	if err != OK or typeof(json.data) != TYPE_DICTIONARY:
		push_warning("WorldRiverLayer: failed to parse: " + json_path)
		return 0
	var root: Dictionary = json.data
	var entries: Variant = root.get("rivers", [])
	if typeof(entries) != TYPE_ARRAY:
		return 0
	for entry_v in entries as Array:
		if typeof(entry_v) != TYPE_DICTIONARY:
			continue
		var entry: Dictionary = entry_v
		var pts_v: Variant = entry.get("points", [])
		if typeof(pts_v) != TYPE_ARRAY:
			continue
		var raw := PackedVector2Array()
		for pt_v in pts_v as Array:
			if typeof(pt_v) == TYPE_ARRAY and (pt_v as Array).size() >= 2:
				var pa: Array = pt_v
				raw.append(Vector2(float(pa[0]), float(pa[1])))
		if raw.size() < 2:
			continue
		var xformed := MapCanvasConfig.transform_province_points(
			raw, world_mode, true, geometry_is_world_native
		)
		if xformed.size() < 2:
			continue
		_rivers.append({
			"name": str(entry.get("name", "")),
			"scalerank": int(entry.get("scalerank", 6)),
			"length": float(entry.get("length", 0.0)),
			"points": xformed,
		})
	_loaded_path = json_path
	queue_redraw()
	return _rivers.size()


func _draw() -> void:
	if not _enabled or _rivers.is_empty():
		return
	var z := maxf(_camera_zoom, 0.15)
	var max_rank := 3
	if z >= 0.35:
		max_rank = 6
	elif z >= 0.20:
		max_rank = 5
	for rec_v in _rivers:
		var rec: Dictionary = rec_v
		var sr := int(rec.get("scalerank", 6))
		if sr > max_rank:
			continue
		var pts: PackedVector2Array = rec.get("points", PackedVector2Array())
		if pts.size() < 2:
			continue
		var core_screen := river_core_screen_px(sr)
		var core_w := core_screen / z
		var casing_w := (core_screen + river_casing_extra_screen_px()) / z
		var alpha_scale := 1.0 if sr <= 3 else (0.90 if sr <= 5 else clampf((z - 0.30) * 3.0, 0.55, 0.88))
		var c_case := RIVER_CASING_COLOR
		c_case.a *= alpha_scale
		var c_core := RIVER_CORE_COLOR
		c_core.a *= alpha_scale
		draw_polyline(pts, c_case, casing_w, true)
		draw_polyline(pts, c_core, core_w, true)


## RIVER-ICON-1 slice 1: constant screen width. The old world-unit clamp
## (core 0.55..2.8 world units) made rivers balloon at close zoom (z > ~3.5)
## and thin toward sub-pixel at far zoom. Width is now a screen-px value
## clamped to [CORE_SCREEN_MIN_PX, CORE_SCREEN_MAX_PX] and divided by zoom.
const CORE_SCREEN_MIN_PX := 1.2
const CORE_SCREEN_MAX_PX := 4.5
const CASING_EXTRA_SCREEN_PX := 1.2


static func river_core_screen_px(scalerank: int) -> float:
	var base_px := 2.4 if scalerank <= 2 else (1.9 if scalerank <= 4 else 1.45)
	return clampf(base_px, CORE_SCREEN_MIN_PX, CORE_SCREEN_MAX_PX)


static func river_casing_extra_screen_px() -> float:
	return CASING_EXTRA_SCREEN_PX


## World-unit core width at a given camera zoom (screen px / zoom).
static func river_core_world_width(scalerank: int, zoom: float) -> float:
	return river_core_screen_px(scalerank) / maxf(zoom, 0.15)
