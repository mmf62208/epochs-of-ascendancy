extends Node2D
## Item 9: directional movement / assault arrow.
## Clean shaft + sharp triangular arrowhead pointing into the destination
## province, with a brighter progress fill for the part already marched.
## Screen-constant stroke width at every zoom. Kept named "MarchPathLine"
## by MapRenderer so Halt / arrival cleanup and existing tests still find it.

const SHAFT_SCREEN_PX := 3.0
const HEAD_LEN_SCREEN_PX := 16.0
const HEAD_HALF_W_SCREEN_PX := 7.5
const OUTLINE_SCREEN_PX := 1.4

const COL_SHAFT := Color(1.0, 0.80, 0.20, 0.62)
const COL_PROGRESS := Color(1.0, 0.92, 0.45, 0.98)
const COL_HEAD := Color(1.0, 0.86, 0.28, 0.98)
const COL_OUTLINE := Color(0.10, 0.07, 0.02, 0.85)
const COL_ASSAULT_SHAFT := Color(1.0, 0.42, 0.22, 0.62)
const COL_ASSAULT_HEAD := Color(1.0, 0.36, 0.18, 0.98)

var route: PackedVector2Array = PackedVector2Array()
var progress: float = 0.0
var assault: bool = false
var _last_zoom: float = -1.0


func set_route(pts: PackedVector2Array, prog: float, is_assault: bool = false) -> void:
	route = pts
	progress = clampf(prog, 0.0, 1.0)
	assault = is_assault
	queue_redraw()


func _zoom() -> float:
	var vp := get_viewport()
	if vp != null:
		var cam := vp.get_camera_2d()
		if cam != null:
			return maxf(absf(cam.zoom.x), 0.02)
	return 1.0


func _process(_delta: float) -> void:
	var z := _zoom()
	if absf(z - _last_zoom) > 0.004:
		_last_zoom = z
		queue_redraw()


## Read-only geometry for tests: anchor, tip, arrowhead triangle, progress point.
func geometry() -> Dictionary:
	var z := _zoom()
	var out := {
		"point_n": route.size(),
		"anchor": Vector2.ZERO,
		"tip": Vector2.ZERO,
		"head": PackedVector2Array(),
		"progress": progress,
		"progress_point": Vector2.ZERO,
		"length": 0.0,
		"direction": Vector2.ZERO,
		"assault": assault,
		"visible": visible and route.size() >= 2,
	}
	if route.size() < 2:
		return out
	var pts := _dedupe(route)
	if pts.size() < 2:
		return out
	var total := _length(pts)
	var head_len := minf(HEAD_LEN_SCREEN_PX / z, total * 0.45)
	var tip: Vector2 = pts[pts.size() - 1]
	var dir := _dir_at_end(pts)
	var base := tip - dir * head_len
	var n := Vector2(-dir.y, dir.x)
	var hw := HEAD_HALF_W_SCREEN_PX / z
	out["anchor"] = pts[0]
	out["tip"] = tip
	out["head"] = PackedVector2Array([tip, base + n * hw, base - n * hw])
	out["progress_point"] = _point_at(pts, total * progress)
	out["length"] = total
	out["direction"] = dir
	out["head_base"] = base
	return out


func _dedupe(pts: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		if out.is_empty() or out[out.size() - 1].distance_to(p) > 0.01:
			out.append(p)
	return out


func _length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(1, pts.size()):
		total += pts[i - 1].distance_to(pts[i])
	return total


func _dir_at_end(pts: PackedVector2Array) -> Vector2:
	var tip: Vector2 = pts[pts.size() - 1]
	for i in range(pts.size() - 2, -1, -1):
		var d := tip - pts[i]
		if d.length() > 0.01:
			return d.normalized()
	return Vector2.RIGHT


func _point_at(pts: PackedVector2Array, dist: float) -> Vector2:
	var left := maxf(dist, 0.0)
	for i in range(1, pts.size()):
		var seg := pts[i - 1].distance_to(pts[i])
		if left <= seg or i == pts.size() - 1:
			var t := 0.0 if seg <= 0.0001 else clampf(left / seg, 0.0, 1.0)
			return pts[i - 1].lerp(pts[i], t)
		left -= seg
	return pts[pts.size() - 1]


## Portion of the polyline from its start up to distance `dist`.
func _prefix(pts: PackedVector2Array, dist: float) -> PackedVector2Array:
	var out := PackedVector2Array([pts[0]])
	var left := maxf(dist, 0.0)
	for i in range(1, pts.size()):
		var seg := pts[i - 1].distance_to(pts[i])
		if left < seg:
			var t := 0.0 if seg <= 0.0001 else left / seg
			out.append(pts[i - 1].lerp(pts[i], t))
			return out
		out.append(pts[i])
		left -= seg
	return out


## Portion of the polyline from distance `dist` to its end.
func _suffix(pts: PackedVector2Array, dist: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var left := maxf(dist, 0.0)
	for i in range(1, pts.size()):
		var seg := pts[i - 1].distance_to(pts[i])
		if left <= seg:
			var t := 0.0 if seg <= 0.0001 else left / seg
			out.append(pts[i - 1].lerp(pts[i], t))
			for j in range(i, pts.size()):
				out.append(pts[j])
			return out
		left -= seg
	return PackedVector2Array([pts[pts.size() - 1]])


func _draw() -> void:
	var pts := _dedupe(route)
	if pts.size() < 2:
		return
	var z := _zoom()
	_last_zoom = z
	var total := _length(pts)
	if total <= 0.01:
		return
	var head_len := minf(HEAD_LEN_SCREEN_PX / z, total * 0.45)
	var tip: Vector2 = pts[pts.size() - 1]
	var dir := _dir_at_end(pts)
	var base := tip - dir * head_len
	var shaft := _prefix(pts, maxf(total - head_len, 0.0))
	# Make the shaft end exactly at the arrowhead base along the final direction.
	if shaft.size() >= 1:
		shaft[shaft.size() - 1] = base
	var w := SHAFT_SCREEN_PX / z
	var ow := (SHAFT_SCREEN_PX + OUTLINE_SCREEN_PX * 2.0) / z
	var shaft_col := COL_ASSAULT_SHAFT if assault else COL_SHAFT
	var head_col := COL_ASSAULT_HEAD if assault else COL_HEAD
	if shaft.size() >= 2:
		draw_polyline(shaft, COL_OUTLINE, ow, true)
		draw_polyline(shaft, shaft_col, w, true)
		var done := total * progress
		if done > 0.5 / z:
			var prog := _prefix(shaft, minf(done, maxf(total - head_len, 0.0)))
			if prog.size() >= 2:
				draw_polyline(prog, COL_PROGRESS, w, true)
	var n := Vector2(-dir.y, dir.x)
	var hw := HEAD_HALF_W_SCREEN_PX / z
	var tri := PackedVector2Array([tip, base + n * hw, base - n * hw])
	var grow := OUTLINE_SCREEN_PX / z
	var c := (tri[0] + tri[1] + tri[2]) / 3.0
	var tri_o := PackedVector2Array()
	for p in tri:
		var d := p - c
		tri_o.append(p + (d.normalized() * grow if d.length() > 0.001 else Vector2.ZERO))
	draw_colored_polygon(tri_o, COL_OUTLINE)
	draw_colored_polygon(tri, head_col)
