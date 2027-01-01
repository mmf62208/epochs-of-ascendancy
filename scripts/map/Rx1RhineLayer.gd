class_name Rx1RhineLayer
extends Node2D

## Vector Rhine (Bonn→Köln→Düsseldorf→Duisburg). _draw only — never rebuild on zoom.
## Play MIXED 816cdc9: z=36 sat under country Labels (z=40 absolute) and
## draw_line widths 2.8/5.6 were world units — sub-pixel at mid Camera2D.zoom.
## FIX2 keeps theater-scale + screen-space width. Owner: units stay on top
## (z=28). ROADS-1 puts the river under road casings. U hides counters.

const _Rx1 := preload("res://scripts/map/Rx1RhineCrossing.gd")
const _Canvas := preload("res://scripts/map/MapCanvasConfig.gd")

## DemoUnitIcon_* uses z_as_relative=false, z_index=28 (MapRenderer).
## River sits under road casings (z=10) and BorderLayer (15).
const UNIT_COUNTER_Z := 28
const NATION_LABEL_Z := 18
const MAP_BELOW_UNITS_Z := 9
const HALO_COLOR := Color(0.04, 0.10, 0.20, 0.88)
const RIVER_COLOR := Color(0.22, 0.58, 0.92, 0.98)
const BRIDGE_COLOR := Color(0.42, 0.32, 0.16, 0.95)
const UNBRIDGED_COLOR := Color(0.72, 0.22, 0.16, 0.88)
## Screen pixels — converted to world width via 1/camera.zoom each _draw.
const HALO_SCREEN_PX := 14.0
const RIVER_SCREEN_PX := 7.0
const BRIDGE_SCREEN_PX := 5.0
const MAX_SEGS := 160

var _last_zoom: float = -1.0


func _ready() -> void:
	z_as_relative = false
	z_index = MAP_BELOW_UNITS_Z
	visible = true
	modulate = Color(1, 1, 1, 1)
	set_process(true)
	_Rx1.ensure_loaded()
	queue_redraw()


func refresh() -> void:
	queue_redraw()


func _process(_delta: float) -> void:
	var z := _canvas_zoom()
	if absf(z - _last_zoom) > 0.008:
		_last_zoom = z
		queue_redraw()


func _canvas_zoom() -> float:
	var vp := get_viewport()
	if vp != null:
		var cam := vp.get_camera_2d()
		if cam != null:
			return maxf(absf(cam.zoom.x), absf(cam.zoom.y))
	return 1.0


func _world_width(screen_px: float) -> float:
	return screen_px / maxf(_canvas_zoom(), 0.04)


## RIVER-ICON-1 slice 1: the RX-1 course stroke is no longer drawn. It was a
## raster-traced stair-step band 2-4x wider than WorldRiverLayer's rivers, drawn
## per segment with butt caps, and its west tail smeared across the Dutch delta.
## The Rhine itself is drawn only by WorldRiverLayer. Crossing data, bridge state
## and the combat penalty (Rx1RhineCrossing) are unchanged; only the bridge
## markers are painted here.
func draws_course() -> bool:
	return false


func _draw() -> void:
	# RIVER-ICON-1 slice 1: the RX-1 course stroke (halo + core, per-segment
	# segments) is no longer drawn. It was a raster-traced stair-step band 2-4x
	# wider than WorldRiverLayer's rivers, and its west tail smeared across the
	# Dutch delta. The Rhine is drawn only by WorldRiverLayer. Crossing data,
	# bridge state and the combat penalty (Rx1RhineCrossing) are unchanged.
	# Spec course is 8192-space; live world_accurate board is x THEATER_SCALE (1.728).
	_draw_bridge_markers()


func _draw_bridge_markers() -> void:
	var tick_w := _world_width(BRIDGE_SCREEN_PX)
	var half := _world_width(8.0)
	for key in _Rx1._edges.keys():
		var row: Dictionary = _Rx1._edges[key]
		var mid_v: Variant = row.get("midpoint", [])
		if typeof(mid_v) != TYPE_ARRAY or (mid_v as Array).size() < 2:
			continue
		var mid: Vector2 = _Canvas.scale_point(Vector2(float((mid_v as Array)[0]), float((mid_v as Array)[1])))
		if not mid.is_finite():
			continue
		var pair: Variant = row.get("edge", [])
		var bridged := false
		if pair is Array and (pair as Array).size() >= 2:
			bridged = _Rx1.is_bridged(int(pair[0]), int(pair[1]))
		var col := BRIDGE_COLOR if bridged else UNBRIDGED_COLOR
		var h := half if bridged else half * 0.7
		draw_line(mid + Vector2(-h, 0.0), mid + Vector2(h, 0.0), col, tick_w, true)
		if not bridged:
			draw_line(mid + Vector2(0.0, -h * 0.5), mid + Vector2(0.0, h * 0.5), col, tick_w * 0.6, true)
