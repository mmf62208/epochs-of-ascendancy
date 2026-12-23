#!/usr/bin/env python3
"""Track 1 point-only Med/Balkans map fixes (zero-seed, zero ID/adjacency changes).

1. Strait of Bonifacio (710801 Corse-du-Sud / 710917 Sassari):
   Carve facing edges so after 1.4x island_inflation_factor() there is a crisp
   6-8 world-px (~3.5-4.6 canvas units) sea channel (0.00 inflated overlap).
2. Dardanelles (711255 Tekirdag / 711259 Canakkale):
   Carve facing edges so after 1.4x island_inflation_factor() there is a crisp
   5-7 world-px (~2.9-4.1 canvas units) sea channel opening into the Sea of Marmara
   (0.00 inflated overlap).
3. Yugoslavia / Bosnia interior hole:
   Expand the 13 bordering YUG province rings point-only to fill the Bosnia
   interior void cleanly (partitioned by nearest of the 13 YUG borders, clipped
   strictly to Natural Earth 10m landmass so zero sea spill, zero overlaps with
   non-YUG neighbors, all 13 valid polygons).

Zero changes to province IDs, province count (3596), adjacencies, or sim/seed state.
"""
from __future__ import annotations

import json
import math
import sys
from pathlib import Path

from shapely.geometry import MultiPoint, MultiPolygon, Point, Polygon, box as sh_box, shape
from shapely.ops import transform as shp_transform, unary_union, voronoi_diagram

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from ne_full_geometry_align import DEFAULT_NE_LAND, lonlat_to_canvas  # noqa: E402

BOARD = ROOT / "data" / "provinces_world_accurate"
GEOM_PATH = BOARD / "provinces_geometry.json"
BASE_PATH = BOARD / "provinces_base.json"

THEATER_SCALE = 1.728
YUG_BORDER_IDS = [
    710811, 710813, 710814, 710815, 710817, 710818, 710819,
    710820, 710822, 710984, 711195, 711196, 711198,
]


def poly_area(pts):
    a = 0.0
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        a += pts[i][0] * pts[j][1] - pts[j][0] * pts[i][1]
    return abs(a) * 0.5


def poly_extent(pts):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return max(max(xs) - min(xs), max(ys) - min(ys))


def poly_centroid(pts):
    a = cx = cy = 0.0
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        cr = pts[i][0] * pts[j][1] - pts[j][0] * pts[i][1]
        a += cr
        cx += (pts[i][0] + pts[j][0]) * cr
        cy += (pts[i][1] + pts[j][1]) * cr
    if abs(a) < 1e-9:
        return (sum(p[0] for p in pts) / n, sum(p[1] for p in pts) / n)
    a *= 0.5
    return (cx / (6.0 * a), cy / (6.0 * a))


def island_inflation_factor(pts):
    """Exact mirror of MapCanvasConfig.island_inflation_factor()."""
    if len(pts) < 3:
        return 1.0
    ext = poly_extent(pts)
    area = poly_area(pts)
    if ext <= 22.0 or area <= 90.0:
        return 1.55
    if ext <= 45.0 or area <= 280.0:
        return 1.4
    return 1.0


def inflate_pts(pts):
    f = island_inflation_factor(pts)
    if f <= 1.001:
        return pts
    cx, cy = poly_centroid(pts)
    return [[cx + (x - cx) * f, cy + (y - cy) * f] for x, y in pts]


def inflate_poly(pts) -> Polygon:
    return Polygon(inflate_pts(pts)).buffer(0)


def largest_poly(geom) -> Polygon:
    if isinstance(geom, Polygon):
        return geom
    if isinstance(geom, MultiPolygon):
        return max(geom.geoms, key=lambda g: g.area)
    polys = [g for g in getattr(geom, "geoms", []) if isinstance(g, Polygon)]
    if not polys:
        raise ValueError(f"No Polygon in geometry: {geom.geom_type}")
    return max(polys, key=lambda g: g.area)


def ring_from_poly(poly: Polygon):
    """Return a clean, guaranteed-valid rounded exterior ring."""
    poly = largest_poly(poly.buffer(0))
    poly = Polygon(poly.exterior.coords).buffer(0)
    poly = largest_poly(poly)
    for tol in (0.01, 0.03, 0.06, 0.12):
        cand = largest_poly(poly.simplify(tol, preserve_topology=True).buffer(0))
        coords = list(cand.exterior.coords)
        if len(coords) >= 2 and coords[0] == coords[-1]:
            coords = coords[:-1]
        pts = [[round(float(x), 4), round(float(y), 4)] for x, y in coords]
        if len(pts) >= 3 and Polygon(pts).is_valid:
            return pts
    # Fallback: unrounded exterior
    coords = list(poly.exterior.coords)[:-1]
    return [[float(x), float(y)] for x, y in coords]


def carve_strait(by_id: dict, north_id: int, south_id: int, clip_poly: Polygon, label: str):
    """Subtract clip_poly from both strait-side polygons cleanly."""
    pn = largest_poly(Polygon(by_id[north_id]["points"]).buffer(0).difference(clip_poly))
    ps = largest_poly(Polygon(by_id[south_id]["points"]).buffer(0).difference(clip_poly))
    by_id[north_id]["points"] = ring_from_poly(pn)
    by_id[south_id]["points"] = ring_from_poly(ps)
    ia = inflate_poly(by_id[north_id]["points"])
    ib = inflate_poly(by_id[south_id]["points"])
    dist_c = ia.distance(ib)
    inter_c = ia.intersection(ib).area
    print(
        f"[{label}] raw_dist={pn.distance(ps):.3f}c | "
        f"inflated_dist={dist_c:.3f}c ({dist_c * THEATER_SCALE:.2f} world-px) | "
        f"inflated_overlap={inter_c:.4f} | "
        f"factors=({island_inflation_factor(by_id[north_id]['points'])}, "
        f"{island_inflation_factor(by_id[south_id]['points'])})"
    )


def load_ne_land_in_box(bbox_canvas: Polygon) -> Polygon:
    with open(DEFAULT_NE_LAND, "r", encoding="utf-8") as f:
        gj = json.load(f)
    polys = []
    for feat in gj.get("features", []):
        geom = shape(feat["geometry"])
        minx, miny, maxx, maxy = geom.bounds
        if maxx < 12.0 or minx > 24.0 or maxy < 40.0 or miny > 47.0:
            continue
        c_geom = shp_transform(lambda x, y, z=None: lonlat_to_canvas(x, y), geom).buffer(0)
        clipped = c_geom.intersection(bbox_canvas)
        if not clipped.is_empty:
            polys.append(clipped)
    return unary_union(polys).buffer(0)


def fill_bosnia_hole(by_id: dict, base_by_id: dict):
    """Expand the 13 bordering YUG province rings point-only to fill the Bosnia void."""
    yug_polys = {pid: Polygon(by_id[pid]["points"]).buffer(0) for pid in YUG_BORDER_IDS}
    y13_union = unary_union(list(yug_polys.values())).buffer(0)

    roi = sh_box(4420.0, 1085.0, 4580.0, 1225.0)
    all_land_polys = []
    non_yug_polys = []
    yug_set = set(YUG_BORDER_IDS)
    for pid, pr in by_id.items():
        b = base_by_id.get(pid, {})
        if b.get("is_sea") or b.get("terrain") == "ocean" or pid >= 950000:
            continue
        pts = pr.get("points", [])
        if len(pts) < 3:
            continue
        pp = Polygon(pts).buffer(0)
        if pp.intersects(roi):
            all_land_polys.append(pp)
            if pid not in yug_set:
                non_yug_polys.append(pp)

    all_land_union = unary_union(all_land_polys).buffer(0)
    non_yug_union = unary_union(non_yug_polys).buffer(0)

    ne_land = load_ne_land_in_box(roi)
    bosnia_roi = sh_box(4448.0, 1106.0, 4544.0, 1196.0)
    hole = y13_union.convex_hull.difference(all_land_union).intersection(ne_land).intersection(bosnia_roi).buffer(0)
    print(f"[Bosnia] void area before fill: {hole.area:.2f} u^2")

    # Sample facing boundary points along the 13 YUG provinces
    sample_pts = []
    sample_owner = []
    hole_buf = hole.buffer(3.0)
    for pid in YUG_BORDER_IDS:
        p = yug_polys[pid]
        facing = p.boundary.intersection(hole_buf)
        if facing.is_empty:
            continue
        lines = list(facing.geoms) if hasattr(facing, "geoms") else [facing]
        for ln in lines:
            length = getattr(ln, "length", 0.0)
            if length < 0.1:
                pt = ln.centroid
                sample_pts.append(Point(pt.x, pt.y))
                sample_owner.append(pid)
                continue
            n_steps = max(2, int(math.ceil(length / 2.5)))
            for k in range(n_steps + 1):
                pt = ln.interpolate(k / n_steps, normalized=True)
                sample_pts.append(Point(pt.x, pt.y))
                sample_owner.append(pid)

    dedup_pts = []
    dedup_owners = []
    for pt, own in zip(sample_pts, sample_owner):
        if any(pt.distance(q) < 0.5 for q in dedup_pts):
            continue
        dedup_pts.append(pt)
        dedup_owners.append(own)

    vd = voronoi_diagram(MultiPoint(dedup_pts), envelope=bosnia_roi.buffer(30.0))
    slices = {pid: [] for pid in YUG_BORDER_IDS}
    for cell in vd.geoms:
        clipped_cell = cell.intersection(hole)
        if clipped_cell.is_empty or clipped_cell.area < 1e-6:
            continue
        owner_pid = None
        for idx, pt in enumerate(dedup_pts):
            if cell.contains(pt):
                owner_pid = dedup_owners[idx]
                break
        if owner_pid is None:
            rep = cell.representative_point()
            best_idx = min(range(len(dedup_pts)), key=lambda idx: dedup_pts[idx].distance(rep))
            owner_pid = dedup_owners[best_idx]
        slices[owner_pid].append(clipped_cell)

    updated_yug = {}
    for pid in YUG_BORDER_IDS:
        base_p = yug_polys[pid]
        if slices[pid]:
            add_geom = unary_union(slices[pid]).buffer(0)
            merged = unary_union([base_p, add_geom.buffer(0.15)]).buffer(0)
            merged = merged.difference(non_yug_union).buffer(0)
            merged = largest_poly(merged)
            merged = largest_poly(Polygon(merged.exterior.coords).buffer(0))
            updated_yug[pid] = merged
        else:
            updated_yug[pid] = base_p

    # Absorb any tiny remaining slivers inside Bosnia into the nearest touching YUG province
    for _pass in range(2):
        cur_u = unary_union(list(updated_yug.values())).buffer(0)
        rem = hole.difference(cur_u).buffer(0)
        if rem.is_empty or rem.area < 0.1:
            break
        parts = list(rem.geoms) if hasattr(rem, "geoms") else [rem]
        for part in parts:
            if not isinstance(part, Polygon) or part.area < 0.05:
                continue
            best_pid = max(YUG_BORDER_IDS, key=lambda pid: updated_yug[pid].buffer(0.5).intersection(part).area)
            if updated_yug[best_pid].buffer(0.5).intersection(part).area <= 0.0:
                best_pid = min(YUG_BORDER_IDS, key=lambda pid: updated_yug[pid].distance(part))
            merged = unary_union([updated_yug[best_pid], part.buffer(0.15)]).buffer(0)
            merged = merged.difference(non_yug_union).buffer(0)
            merged = largest_poly(Polygon(largest_poly(merged).exterior.coords).buffer(0))
            updated_yug[best_pid] = merged

    # Eliminate pairwise overlaps deterministically & write clean valid rings
    claimed = Polygon()
    for pid in YUG_BORDER_IDS:
        p = updated_yug[pid]
        if not claimed.is_empty:
            p = p.difference(claimed).buffer(0)
            p = largest_poly(Polygon(largest_poly(p).exterior.coords).buffer(0))
        updated_yug[pid] = p
        claimed = unary_union([claimed, p]).buffer(0)
        by_id[pid]["points"] = ring_from_poly(p)
        assert Polygon(by_id[pid]["points"]).is_valid, f"YUG {pid} invalid after ring_from_poly!"

    new_y13_union = unary_union([Polygon(by_id[pid]["points"]).buffer(0) for pid in YUG_BORDER_IDS]).buffer(0)
    all_land_after = unary_union([new_y13_union, non_yug_union]).buffer(0)
    void_after = y13_union.convex_hull.difference(all_land_after).intersection(ne_land).intersection(bosnia_roi).buffer(0)
    print(f"[Bosnia] void area after fill: {void_after.area:.4f} u^2")


def main():
    with open(GEOM_PATH, "r", encoding="utf-8") as f:
        geom_data = json.load(f)
    provs = geom_data["provinces"] if isinstance(geom_data, dict) and "provinces" in geom_data else geom_data
    by_id = {int(p["id"]): p for p in provs}

    with open(BASE_PATH, "r", encoding="utf-8") as f:
        base_data = json.load(f)
    base_list = base_data["provinces"] if isinstance(base_data, dict) and "provinces" in base_data else base_data
    base_by_id = {int(p["id"]): p for p in base_list}

    invalid_before = sum(1 for p in provs if not Polygon(p["points"]).is_valid)
    print(f"Provinces: {len(provs)}, invalid before: {invalid_before}")

    # 1. Strait of Bonifacio: target 6-8 world-px (~3.5-4.6 canvas units) after 1.4x inflation
    bonifacio_clip = Polygon([
        (4275.0, 1221.8),
        (4325.0, 1221.8),
        (4325.0, 1234.8),
        (4275.0, 1234.8),
    ])
    carve_strait(by_id, 710801, 710917, bonifacio_clip, "Bonifacio")

    # 2. Dardanelles: target 5-7 world-px (~2.9-4.1 canvas units) after 1.4x inflation
    dardanelles_clip = Polygon([
        (4684.0, 1254.9),
        (4728.0, 1239.9),
        (4733.0, 1250.5),
        (4689.0, 1265.5),
    ])
    carve_strait(by_id, 711255, 711259, dardanelles_clip, "Dardanelles")

    # 3. Yugoslavia / Bosnia interior hole
    fill_bosnia_hole(by_id, base_by_id)

    invalid_after = sum(1 for p in provs if not Polygon(p["points"]).is_valid)
    print(f"Provinces: {len(provs)}, invalid after: {invalid_after}")
    assert len(provs) == 3596, f"Province count changed: {len(provs)}"
    assert invalid_after <= invalid_before, f"New invalid polygons introduced: {invalid_before} -> {invalid_after}"

    with open(GEOM_PATH, "w", encoding="utf-8") as f:
        json.dump(geom_data, f, separators=(",", ":"))
    print("Wrote", GEOM_PATH)


if __name__ == "__main__":
    main()
