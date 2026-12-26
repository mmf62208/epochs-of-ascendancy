# scripts/map/ProvincePolygonUtil.gd
## Shared safe province polygon helpers for world_full geometry.
## Invalid / self-intersecting outlines fail Godot triangulation and spam:
##   "Invalid polygon data, triangulation failed" → main-thread hang.
## Use these for every province fill path and when assigning Polygon2D.polygon.

class_name ProvincePolygonUtil
extends RefCounted

const MIN_EDGE_SQ := 0.000001  # drop zero-length edges
const MIN_AREA := 0.5  # approx world units² — reject slivers
const FALLBACK_RADIUS := 16.0
const COLLINEAR_CROSS_EPS := 0.0001
const INTERSECT_EPS := 0.00001


## Remove non-finite points, consecutive duplicates / zero edges, closing dup,
## and zero-width collinear spikes / 180-degree foldbacks.
static func sanitize(points: PackedVector2Array) -> PackedVector2Array:
	if points.size() < 3:
		return PackedVector2Array()
	var out := PackedVector2Array()
	out.resize(0)
	for i in range(points.size()):
		var p: Vector2 = points[i]
		if not is_finite(p.x) or not is_finite(p.y):
			continue
		if out.is_empty():
			out.append(p)
			continue
		if out[out.size() - 1].distance_squared_to(p) < MIN_EDGE_SQ:
			continue
		out.append(p)
	# Drop last if it closes the ring
	while out.size() >= 4 and out[0].distance_squared_to(out[out.size() - 1]) < MIN_EDGE_SQ:
		out.resize(out.size() - 1)
	if out.size() < 3:
		return PackedVector2Array()
	# Strip degenerate collinear vertices and 180-degree foldback spikes so
	# Godot's ear-clipping triangulator never receives zero-area ears.
	var changed := true
	var passes := 0
	while changed and out.size() >= 3 and passes < 4:
		changed = false
		passes += 1
		var cleaned := PackedVector2Array()
		var n := out.size()
		for i in range(n):
			var prev_p: Vector2 = out[(i - 1 + n) % n]
			var curr_p: Vector2 = out[i]
			var next_p: Vector2 = out[(i + 1) % n]
			var v1: Vector2 = curr_p - prev_p
			var v2: Vector2 = next_p - curr_p
			var l1 := v1.length_squared()
			var l2 := v2.length_squared()
			if l1 < MIN_EDGE_SQ or l2 < MIN_EDGE_SQ:
				changed = true
				continue
			# Zero-width spike (prev == next) or strictly collinear middle vertex
			if prev_p.distance_squared_to(next_p) < MIN_EDGE_SQ:
				changed = true
				continue
			var cross := absf(v1.cross(v2))
			if cross <= COLLINEAR_CROSS_EPS * sqrt(l1 * l2):
				changed = true
				continue
			cleaned.append(curr_p)
		out = cleaned
	if out.size() < 3:
		return PackedVector2Array()
	return out


static func approx_area(points: PackedVector2Array) -> float:
	if points.size() < 3:
		return 0.0
	var a := 0.0
	for i in range(points.size()):
		var j := (i + 1) % points.size()
		a += points[i].x * points[j].y - points[j].x * points[i].y
	return absf(a) * 0.5


static func centroid(points: PackedVector2Array) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	var acc := Vector2.ZERO
	for p in points:
		acc += p
	return acc / float(points.size())


static func _orient2d(a: Vector2, b: Vector2, c: Vector2) -> float:
	return (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)


static func _segments_intersect(a1: Vector2, a2: Vector2, b1: Vector2, b2: Vector2) -> bool:
	# Fast AABB reject
	if maxf(a1.x, a2.x) < minf(b1.x, b2.x) - INTERSECT_EPS:
		return false
	if maxf(b1.x, b2.x) < minf(a1.x, a2.x) - INTERSECT_EPS:
		return false
	if maxf(a1.y, a2.y) < minf(b1.y, b2.y) - INTERSECT_EPS:
		return false
	if maxf(b1.y, b2.y) < minf(a1.y, a2.y) - INTERSECT_EPS:
		return false
	var d1 := _orient2d(a1, a2, b1)
	var d2 := _orient2d(a1, a2, b2)
	var d3 := _orient2d(b1, b2, a1)
	var d4 := _orient2d(b1, b2, a2)
	if ((d1 > INTERSECT_EPS and d2 < -INTERSECT_EPS) or (d1 < -INTERSECT_EPS and d2 > INTERSECT_EPS)) and 	   ((d3 > INTERSECT_EPS and d4 < -INTERSECT_EPS) or (d3 < -INTERSECT_EPS and d4 > INTERSECT_EPS)):
		return true
	# Touching / overlapping collinear non-adjacent segments also break ear-clipping
	if absf(d1) <= INTERSECT_EPS and b1.x >= minf(a1.x, a2.x) - INTERSECT_EPS and b1.x <= maxf(a1.x, a2.x) + INTERSECT_EPS and b1.y >= minf(a1.y, a2.y) - INTERSECT_EPS and b1.y <= maxf(a1.y, a2.y) + INTERSECT_EPS:
		return true
	if absf(d2) <= INTERSECT_EPS and b2.x >= minf(a1.x, a2.x) - INTERSECT_EPS and b2.x <= maxf(a1.x, a2.x) + INTERSECT_EPS and b2.y >= minf(a1.y, a2.y) - INTERSECT_EPS and b2.y <= maxf(a1.y, a2.y) + INTERSECT_EPS:
		return true
	if absf(d3) <= INTERSECT_EPS and a1.x >= minf(b1.x, b2.x) - INTERSECT_EPS and a1.x <= maxf(b1.x, b2.x) + INTERSECT_EPS and a1.y >= minf(b1.y, b2.y) - INTERSECT_EPS and a1.y <= maxf(b1.y, b2.y) + INTERSECT_EPS:
		return true
	if absf(d4) <= INTERSECT_EPS and a2.x >= minf(b1.x, b2.x) - INTERSECT_EPS and a2.x <= maxf(b1.x, b2.x) + INTERSECT_EPS and a2.y >= minf(b1.y, b2.y) - INTERSECT_EPS and a2.y <= maxf(b1.y, b2.y) + INTERSECT_EPS:
		return true
	return false


## True if any two non-adjacent edges intersect or touch (would fail Godot ear-clipping
## and spam "Invalid polygon data, triangulation failed").
static func has_self_intersection(points: PackedVector2Array) -> bool:
	var n := points.size()
	if n < 4:
		return false
	for i in range(n):
		var a1: Vector2 = points[i]
		var a2: Vector2 = points[(i + 1) % n]
		for j in range(i + 2, n):
			if i == 0 and j == n - 1:
				continue
			var b1: Vector2 = points[j]
			var b2: Vector2 = points[(j + 1) % n]
			if _segments_intersect(a1, a2, b1, b2):
				return true
	return false


## True if Godot can triangulate for canvas fill without emitting engine errors.
static func is_drawable(points: PackedVector2Array) -> bool:
	var clean := sanitize(points)
	if clean.size() < 3:
		return false
	if approx_area(clean) < MIN_AREA:
		return false
	if has_self_intersection(clean):
		return false
	var indices: PackedInt32Array = Geometry2D.triangulate_polygon(clean)
	return not indices.is_empty()


## Safe triangulation that sanitizes and falls back to convex hull before calling
## Geometry2D.triangulate_polygon, preventing engine triangulation error spam.
static func safe_triangulate(points: PackedVector2Array) -> PackedInt32Array:
	var drawable := make_drawable(points)
	if drawable.size() < 3:
		return PackedInt32Array()
	return Geometry2D.triangulate_polygon(drawable)


## Best-effort drawable outline: sanitize → optional convex hull fallback.
## Returns empty if even hull fails (caller should use circle).
static func make_drawable(points: PackedVector2Array) -> PackedVector2Array:
	var clean := sanitize(points)
	if clean.size() < 3:
		return PackedVector2Array()
	if is_drawable(clean):
		return clean
	# Convex hull is always simple (non-self-intersecting) when ≥3 points.
	var hull: PackedVector2Array = Geometry2D.convex_hull(clean)
	hull = sanitize(hull)
	if hull.size() >= 3 and approx_area(hull) >= MIN_AREA and not has_self_intersection(hull):
		var indices: PackedInt32Array = Geometry2D.triangulate_polygon(hull)
		if not indices.is_empty():
			return hull
	return PackedVector2Array()


## Assign to Polygon2D safely. Returns points actually stored (may be hull).
static func assign_polygon2d(poly: Polygon2D, points: PackedVector2Array) -> PackedVector2Array:
	if poly == null:
		return PackedVector2Array()
	var drawable := make_drawable(points)
	if drawable.size() < 3:
		# Minimal triangle around centroid so node still has something
		var c := centroid(sanitize(points))
		if c == Vector2.ZERO and points.size() > 0:
			c = points[0]
		drawable = PackedVector2Array([
			c + Vector2(0, -6),
			c + Vector2(5.2, 3),
			c + Vector2(-5.2, 3),
		])
	poly.polygon = drawable
	return drawable


## Assign CollisionPolygon2D — prefers convex (physics-friendly).
static func assign_collision_polygon(collision: CollisionPolygon2D, points: PackedVector2Array) -> PackedVector2Array:
	if collision == null:
		return PackedVector2Array()
	var clean := sanitize(points)
	if clean.size() < 3:
		return PackedVector2Array()
	var hull: PackedVector2Array = Geometry2D.convex_hull(clean)
	hull = sanitize(hull)
	if hull.size() < 3:
		hull = make_drawable(clean)
	if hull.size() < 3:
		return PackedVector2Array()
	collision.polygon = hull
	return hull


## Safe canvas fill. Returns "poly" | "hull" | "circle".
static func draw_fill(
	item: CanvasItem,
	points: PackedVector2Array,
	color: Color,
	fallback_center: Vector2 = Vector2.ZERO,
	fallback_radius: float = FALLBACK_RADIUS,
) -> String:
	if item == null:
		return "none"
	var clean := sanitize(points)
	var center := fallback_center
	if center == Vector2.ZERO and clean.size() > 0:
		center = centroid(clean)
	var drawable := make_drawable(clean)
	if drawable.size() >= 3:
		item.draw_colored_polygon(drawable, color)
		# hull if drawable differs from clean in size a lot
		if drawable.size() != clean.size():
			return "hull"
		return "poly"
	if center != Vector2.ZERO:
		item.draw_circle(center, fallback_radius, color)
		return "circle"
	return "none"


## Safe draw_polygon (multi-color API used by some overlays).
static func draw_fill_colors(
	item: CanvasItem,
	points: PackedVector2Array,
	colors: PackedColorArray,
	fallback_center: Vector2 = Vector2.ZERO,
	fallback_radius: float = FALLBACK_RADIUS,
) -> String:
	if item == null or colors.is_empty():
		return "none"
	var col: Color = colors[0]
	return draw_fill(item, points, col, fallback_center, fallback_radius)


## Convert loose Array points (geo JSON style) to PackedVector2Array.
static func from_variant_points(raw: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	if raw is PackedVector2Array:
		return sanitize(raw as PackedVector2Array)
	if raw is Array:
		for p in raw as Array:
			if p is Vector2:
				out.append(p as Vector2)
			elif p is Array and (p as Array).size() >= 2:
				out.append(Vector2(float(p[0]), float(p[1])))
	return sanitize(out)
