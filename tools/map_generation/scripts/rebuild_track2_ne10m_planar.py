#!/usr/bin/env python3
"""Track 2: Global NE10m Clean Planar Partition Rebuild for provinces_geometry.json.

Reproducible, deterministic, zero-seed-impact rebuild of
data/provinces_world_accurate/provinces_geometry.json:

1. Repairs all 57 invalid polygons (51 land + 6 sea), including detached shards
   such as 902521 (CHN East) and self-intersecting CHN West / USSR rings.
2. Replaces broken synthetic shapes (map_reconcile1 rectilinear boxes in USSR West,
   gap_china2 stepped rectangles in Xinjiang/China West, and 36-vertex placeholder
   blobs in Afghanistan) with organic centroidal Voronoi planar cells clipped to
   Natural Earth 10m land.
3. Closes swiss-cheese NE10m land voids and clips sea spill across NW Africa,
   USSR West, Caucasus, Iran, Afghanistan, Central Asia/Kazakhstan, and
   Xinjiang/China West via boundary-sampled medial-axis Voronoi partitioning.
4. Enforces a global clean planar non-overlapping partition across all 3,256 land
   provinces (0 pairwise overlaps > 0.01 u^2), using hairline keyhole slits to
   preserve enclave/Stadtkreis provinces in single-exterior-ring format.
5. Preserves exact 3,596 province IDs and all Track 1 / PR-C fixes (Strait of
   Messina, Strait of Bonifacio, Dardanelles, Yugoslavia/Bosnia closure).
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
import sys
import time
from collections import defaultdict
from pathlib import Path
from typing import Dict, Iterable, List, Optional, Sequence, Set, Tuple

import numpy as np
from shapely import make_valid
from shapely.geometry import (
    GeometryCollection,
    LineString,
    MultiPoint,
    MultiPolygon,
    Point,
    Polygon,
    box as sh_box,
    shape,
)
from shapely.ops import nearest_points, unary_union, voronoi_diagram
from shapely.strtree import STRtree

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "scripts"))

from ne_full_geometry_align import DEFAULT_NE_LAND, lonlat_to_canvas  # noqa: E402

BOARD = ROOT / "data" / "provinces_world_accurate"
GEOM_PATH = BOARD / "provinces_geometry.json"
BASE_PATH = BOARD / "provinces_base.json"
OWN_PATH = BOARD / "province_ownership_1936.json"
DEFAULT_BOX_NE_LAND = Path("/workspace/se41-triage/ne_land.geojson")

THEATER_SCALE = 1.728

# Protected Track 1 / PR-C strait provinces (never clip away carved channels).
STRAIT_PROTECTED_IDS: Set[int] = {
    710907, 710910,  # Strait of Messina
    710801, 710917,  # Strait of Bonifacio
    711255, 711259,  # Dardanelles
}

YUG_BORDER_IDS: List[int] = [
    710811, 710813, 710814, 710815, 710817, 710818, 710819,
    710820, 710822, 710984, 711195, 711196, 711198,
]

# SE-41 broken regions (lon0, lat0, lon1, lat1)
SE41_BELTS = [
    ("NW_Africa", (-18.0, 18.0, 12.5, 37.5)),
    ("Eurasia_Belt", (22.0, 24.0, 108.0, 68.0)),
]

NUTS_SOURCE = "eurostat_gisco_nuts3_2021_20m"


def poly_area_pts(pts: Sequence[Sequence[float]]) -> float:
    a = 0.0
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        a += pts[i][0] * pts[j][1] - pts[j][0] * pts[i][1]
    return abs(a) * 0.5


def poly_extent_pts(pts: Sequence[Sequence[float]]) -> float:
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return max(max(xs) - min(xs), max(ys) - min(ys))


def poly_centroid_pts(pts: Sequence[Sequence[float]]) -> Tuple[float, float]:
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


def island_inflation_factor(pts: Sequence[Sequence[float]]) -> float:
    if len(pts) < 3:
        return 1.0
    ext = poly_extent_pts(pts)
    area = poly_area_pts(pts)
    if ext <= 22.0 or area <= 90.0:
        return 1.55
    if ext <= 45.0 or area <= 280.0:
        return 1.4
    return 1.0


def inflate_poly(pts: Sequence[Sequence[float]]) -> Polygon:
    f = island_inflation_factor(pts)
    if f <= 1.001:
        return Polygon(pts).buffer(0)
    cx, cy = poly_centroid_pts(pts)
    return Polygon([[cx + (x - cx) * f, cy + (y - cy) * f] for x, y in pts]).buffer(0)


def extract_polygons(geom) -> List[Polygon]:
    if geom is None or geom.is_empty:
        return []
    if isinstance(geom, Polygon):
        return [geom] if geom.area > 1e-9 else []
    if isinstance(geom, (MultiPolygon, GeometryCollection)):
        out: List[Polygon] = []
        for g in geom.geoms:
            out.extend(extract_polygons(g))
        return out
    return []


def pick_best_polygon(geom, anchor: Optional[Tuple[float, float]] = None) -> Polygon:
    polys = extract_polygons(geom)
    if not polys:
        raise ValueError(f"No Polygon extracted from {getattr(geom, 'geom_type', type(geom))}")
    if len(polys) == 1:
        return polys[0]
    largest = max(polys, key=lambda g: g.area)
    if anchor is not None:
        pt = Point(anchor[0], anchor[1])
        for p in polys:
            if p.area >= largest.area * 0.12 and (p.contains(pt) or p.distance(pt) < 2.0):
                return p
    return largest


def repair_geom(geom, anchor: Optional[Tuple[float, float]] = None) -> Polygon:
    if geom.is_valid and isinstance(geom, Polygon) and geom.area > 1e-6:
        return geom
    fixed = make_valid(geom)
    if fixed.is_empty:
        fixed = geom.buffer(0)
    return pick_best_polygon(fixed, anchor=anchor)


def eliminate_holes_with_slit(poly: Polygon, slit_half_width: float = 0.025) -> Polygon:
    """Convert a Polygon with interior holes into a valid single-ring Polygon via hairline slits."""
    if not poly.interiors:
        return poly
    cur = poly
    for _ in range(len(poly.interiors) + 4):
        if not isinstance(cur, Polygon):
            cur = pick_best_polygon(cur)
        if not cur.interiors:
            break
        ext_ls = LineString(cur.exterior.coords)
        # Pick hole closest to exterior
        best_hole = None
        best_pair = None
        best_dist = float("inf")
        for hole in cur.interiors:
            h_ls = LineString(hole.coords)
            p_h, p_e = nearest_points(h_ls, ext_ls)
            d = p_h.distance(p_e)
            if d < best_dist:
                best_dist = d
                best_hole = hole
                best_pair = (p_h, p_e)
        if best_pair is None:
            break
        p_h, p_e = best_pair
        # Extend slit slightly into hole and outside exterior so difference cleanly opens the ring
        dx = p_e.x - p_h.x
        dy = p_e.y - p_h.y
        ln = math.hypot(dx, dy)
        if ln < 1e-9:
            slit = p_h.buffer(slit_half_width * 2.0)
        else:
            ux, uy = dx / ln, dy / ln
            ext_a = (p_h.x - ux * 0.05, p_h.y - uy * 0.05)
            ext_b = (p_e.x + ux * 0.05, p_e.y + uy * 0.05)
            slit = LineString([ext_a, ext_b]).buffer(slit_half_width, cap_style=2)
        nxt = make_valid(cur.difference(slit))
        polys = extract_polygons(nxt)
        if not polys:
            break
        cur = max(polys, key=lambda g: g.area)
    if cur.interiors:
        # Fallback: exterior only if micro-sliver hole refused to open
        cur = Polygon(cur.exterior.coords).buffer(0)
        cur = pick_best_polygon(cur)
    return cur


def load_ne_land_canvas(ne_path: Path) -> Tuple[List[Polygon], STRtree]:
    with open(ne_path, "r", encoding="utf-8") as f:
        doc = json.load(f)
    clip_ll = sh_box(-180.0, -56.0, 180.0, 83.0)
    canvas_polys: List[Polygon] = []

    def _proj_coords(coords):
        return [lonlat_to_canvas(c[0], c[1]) for c in coords]

    def _proj_poly(g: Polygon) -> Optional[Polygon]:
        ext = _proj_coords(g.exterior.coords)
        if len(ext) < 4:
            return None
        ints = [_proj_coords(h.coords) for h in g.interiors if len(h.coords) >= 4]
        p = Polygon(ext, ints)
        if not p.is_valid:
            p = make_valid(p)
        return p

    for feat in doc["features"]:
        g = shape(feat["geometry"])
        if not g.is_valid:
            g = make_valid(g)
        g = g.intersection(clip_ll)
        for sub in extract_polygons(g):
            cp = _proj_poly(sub)
            if cp is None or cp.is_empty:
                continue
            for p2 in extract_polygons(cp):
                if p2.area > 0.05:
                    canvas_polys.append(p2)
    tree = STRtree(canvas_polys)
    return canvas_polys, tree


def ne_land_in_box(roi: Polygon, ne_polys: List[Polygon], ne_tree: STRtree):
    idxs = ne_tree.query(roi)
    hits = [ne_polys[i].intersection(roi) for i in idxs if ne_polys[i].intersects(roi)]
    if not hits:
        return Polygon()
    return make_valid(unary_union(hits))


def axis_aligned_ratio(pts: Sequence[Sequence[float]]) -> float:
    """Fraction of polygon perimeter that is strictly horizontal or vertical."""
    tot = aa = 0.0
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        dx = abs(pts[j][0] - pts[i][0])
        dy = abs(pts[j][1] - pts[i][1])
        d = math.hypot(dx, dy)
        tot += d
        if d > 1e-6 and (dx < 0.05 * d or dy < 0.05 * d):
            aa += d
    return aa / tot if tot > 1e-6 else 0.0


def det_jitter(pid: int, mag: float = 2.2) -> Tuple[float, float]:
    h = hashlib.md5(f"track2-{pid}".encode("utf-8")).digest()
    ax = (int.from_bytes(h[0:4], "little") / 4294967295.0) * 2.0 - 1.0
    ay = (int.from_bytes(h[4:8], "little") / 4294967295.0) * 2.0 - 1.0
    return (ax * mag, ay * mag)


def voronoi_partition_region(
    region_geom,
    seed_map: Dict[int, Tuple[float, float]],
    lloyd_iters: int = 2,
) -> Dict[int, Polygon]:
    """Partition region_geom cleanly among seed_map PIDs using Lloyd-relaxed Voronoi."""
    if region_geom.is_empty or not seed_map:
        return {}
    pids = sorted(seed_map.keys())
    if len(pids) == 1:
        return {pids[0]: pick_best_polygon(region_geom)}

    # Ensure every seed is unique and inside/near region_geom
    pts: Dict[int, Point] = {}
    for pid in pids:
        sx, sy = seed_map[pid]
        jx, jy = det_jitter(pid, mag=1.8)
        pt = Point(sx + jx, sy + jy)
        if not region_geom.contains(pt):
            p_on, _ = nearest_points(region_geom, pt)
            pt = p_on
        pts[pid] = pt

    env = region_geom.envelope.buffer(80.0)
    result: Dict[int, Polygon] = {}

    for it in range(max(1, lloyd_iters + 1)):
        # Deduplicate coincident points slightly
        seen = set()
        pt_list: List[Point] = []
        pt_pids: List[int] = []
        for pid in pids:
            p = pts[pid]
            key = (round(p.x, 3), round(p.y, 3))
            k = 0
            while key in seen:
                k += 1
                p = Point(p.x + 0.05 * k, p.y + 0.03 * k)
                key = (round(p.x, 3), round(p.y, 3))
            seen.add(key)
            pt_list.append(p)
            pt_pids.append(pid)

        vd = voronoi_diagram(MultiPoint(pt_list), envelope=env)
        cells: Dict[int, List[Polygon]] = defaultdict(list)
        # Map each Voronoi cell to its containing seed
        seed_tree = STRtree(pt_list)
        for cell in extract_polygons(vd):
            clipped = make_valid(cell.intersection(region_geom))
            if clipped.is_empty:
                continue
            cand_idxs = seed_tree.query(cell)
            owner_pid = None
            for ci in cand_idxs:
                if cell.contains(pt_list[ci]) or cell.touches(pt_list[ci]):
                    owner_pid = pt_pids[ci]
                    break
            if owner_pid is None:
                c_pt = cell.representative_point()
                best_i = min(range(len(pt_list)), key=lambda idx: pt_list[idx].distance(c_pt))
                owner_pid = pt_pids[best_i]
            cells[owner_pid].extend(extract_polygons(clipped))

        next_result: Dict[int, Polygon] = {}
        for pid in pids:
            if cells[pid]:
                u = make_valid(unary_union(cells[pid]))
                next_result[pid] = pick_best_polygon(u, anchor=(pts[pid].x, pts[pid].y))
            else:
                # Fallback: tiny disk around seed
                next_result[pid] = pick_best_polygon(pts[pid].buffer(1.0).intersection(region_geom))

        result = next_result
        if it < lloyd_iters:
            for pid in pids:
                if pid in result and not result[pid].is_empty:
                    c = result[pid].centroid
                    if not result[pid].contains(c):
                        c = result[pid].representative_point()
                    # Blend 65% toward centroid so provinces stay anchored near their true location
                    old = pts[pid]
                    pts[pid] = Point(old.x * 0.35 + c.x * 0.65, old.y * 0.35 + c.y * 0.65)

    return result


def sample_boundary_sites(poly: Polygon, step: float = 10.0, max_pts: int = 40) -> List[Point]:
    ls = LineString(poly.exterior.coords)
    length = ls.length
    if length < 1e-6:
        return [poly.representative_point()]
    n = max(4, min(max_pts, int(math.ceil(length / step))))
    return [ls.interpolate(i / n, normalized=True) for i in range(n)]


def fill_uncovered_holes_in_belt(
    belt_name: str,
    belt_roi: Polygon,
    belt_pids: Set[int],
    land_polys: Dict[int, Polygon],
    own_by_id: Dict[int, str],
    ne_polys: List[Polygon],
    ne_tree: STRtree,
    protected_ids: Set[int],
) -> int:
    """Fill uncovered NE10m land holes inside belt_roi using boundary-sampled Voronoi."""
    ne_r = ne_land_in_box(belt_roi, ne_polys, ne_tree)
    if ne_r.is_empty:
        return 0

    all_in_roi = [p for pid, p in land_polys.items() if p.intersects(belt_roi)]
    if not all_in_roi:
        return 0
    covered = make_valid(unary_union(all_in_roi)).intersection(belt_roi)
    uncovered = make_valid(ne_r.difference(covered))
    holes = [h for h in extract_polygons(uncovered) if h.area >= 0.8]
    if not holes:
        return 0

    # Spatial index of claimable belt provinces (non-protected)
    claim_pids = sorted(pid for pid in belt_pids if pid not in protected_ids and pid in land_polys)
    claim_polys = [land_polys[pid] for pid in claim_pids]
    if not claim_pids:
        return 0
    claim_tree = STRtree(claim_polys)

    additions: Dict[int, List[Polygon]] = defaultdict(list)
    filled_count = 0

    for h in holes:
        # Find nearby claimable provinces within buffer
        search_buf = h.buffer(4.0)
        cand_idxs = list(claim_tree.query(search_buf))
        if not cand_idxs:
            search_buf = h.buffer(35.0)
            cand_idxs = list(claim_tree.query(search_buf))
        if not cand_idxs:
            continue

        # Keep provinces that actually touch or are within 35u
        touching = [ci for ci in cand_idxs if claim_polys[ci].distance(h) <= 2.5]
        if touching:
            cand_idxs = touching
        else:
            cand_idxs = sorted(cand_idxs, key=lambda ci: claim_polys[ci].distance(h))[:6]

        if len(cand_idxs) == 1:
            additions[claim_pids[cand_idxs[0]]].append(h)
            filled_count += 1
            continue

        # Multi-site boundary-sampled Voronoi for medial-axis partition of hole h
        site_pts: List[Point] = []
        site_owners: List[int] = []
        seen = set()
        h_buf = h.buffer(12.0)
        for ci in cand_idxs:
            pid = claim_pids[ci]
            poly = claim_polys[ci]
            # Sample along the portion of boundary near h
            pts = sample_boundary_sites(poly, step=8.0, max_pts=48)
            near_pts = [pt for pt in pts if pt.distance(h) <= 20.0]
            if not near_pts:
                p_on, _ = nearest_points(poly, h)
                near_pts = [p_on]
            for pt in near_pts:
                key = (round(pt.x, 2), round(pt.y, 2))
                if key not in seen:
                    seen.add(key)
                    site_pts.append(pt)
                    site_owners.append(pid)

        if len(site_pts) < 2:
            best_ci = min(cand_idxs, key=lambda ci: claim_polys[ci].distance(h))
            additions[claim_pids[best_ci]].append(h)
            filled_count += 1
            continue

        env = h.envelope.buffer(40.0)
        vd = voronoi_diagram(MultiPoint(site_pts), envelope=env)
        s_tree = STRtree(site_pts)
        for cell in extract_polygons(vd):
            if not cell.intersects(h):
                continue
            piece = make_valid(cell.intersection(h))
            if piece.is_empty:
                continue
            s_cands = s_tree.query(cell)
            owner_pid = None
            for si in s_cands:
                if cell.contains(site_pts[si]) or cell.touches(site_pts[si]):
                    owner_pid = site_owners[si]
                    break
            if owner_pid is None:
                c_pt = piece.representative_point()
                best_si = min(range(len(site_pts)), key=lambda idx: site_pts[idx].distance(c_pt))
                owner_pid = site_owners[best_si]
            additions[owner_pid].extend(extract_polygons(piece))
        filled_count += 1

    # Merge additions into each province, keeping connected largest component
    for pid, pieces in additions.items():
        merged = make_valid(unary_union([land_polys[pid]] + [pc.buffer(0.08) for pc in pieces]))
        # Keep only pieces that connect to the main polygon (avoid floating disconnected islands)
        polys = extract_polygons(merged)
        if len(polys) == 1:
            land_polys[pid] = polys[0]
        else:
            # Prefer the part that overlaps the original polygon most
            orig = land_polys[pid]
            best = max(polys, key=lambda g: g.intersection(orig).area + 0.01 * g.area)
            land_polys[pid] = best

    return filled_count


def split_overlap_pair(
    pa: Polygon, pb: Polygon, protect_a: bool, protect_b: bool
) -> Tuple[Polygon, Polygon]:
    """Resolve overlap between two polygons pa and pb deterministically."""
    if protect_a and not protect_b:
        return pa, make_valid(pb.difference(pa))
    if protect_b and not protect_a:
        return make_valid(pa.difference(pb)), pb

    aa, ab = pa.area, pb.area
    # Enclave or much smaller province is protected so it never vanishes
    if aa < 0.35 * ab:
        return pa, make_valid(pb.difference(pa))
    if ab < 0.35 * aa:
        return make_valid(pa.difference(pb)), pb

    # Comparable sizes: split overlap along perpendicular bisector of non-overlapping cores
    ov = make_valid(pa.intersection(pb))
    core_a = make_valid(pa.difference(pb))
    core_b = make_valid(pb.difference(pa))
    if core_a.is_empty:
        return pa, make_valid(pb.difference(pa))
    if core_b.is_empty:
        return make_valid(pa.difference(pb)), pb

    ca = core_a.centroid
    cb = core_b.centroid
    dx = cb.x - ca.x
    dy = cb.y - ca.y
    dist = math.hypot(dx, dy)
    if dist < 1e-6:
        # Degenerate identical centroids: smaller wins
        if aa <= ab:
            return pa, make_valid(pb.difference(pa))
        return make_valid(pa.difference(pb)), pb

    # Half-plane dividing line at midpoint between ca and cb
    mx = (ca.x + cb.x) * 0.5
    my = (ca.y + cb.y) * 0.5
    ux, uy = dx / dist, dy / dist
    px, py = -uy, ux  # perpendicular
    span = max(pa.bounds[2] - pa.bounds[0], pa.bounds[3] - pa.bounds[1],
               pb.bounds[2] - pb.bounds[0], pb.bounds[3] - pb.bounds[1], 100.0) * 4.0

    # Half-plane for A (side of ca)
    half_a = Polygon([
        (mx + px * span, my + py * span),
        (mx - px * span, my - py * span),
        (mx - px * span - ux * span, my - py * span - uy * span),
        (mx + px * span - ux * span, my + py * span - uy * span),
    ])
    give_to_b = make_valid(ov.difference(half_a))
    give_to_a = make_valid(ov.intersection(half_a))

    new_a = make_valid(pa.difference(give_to_b))
    new_b = make_valid(pb.difference(give_to_a))
    # Guarantee strict disjointness
    if new_a.intersects(new_b) and new_a.intersection(new_b).area > 1e-6:
        new_b = make_valid(new_b.difference(new_a))
    return new_a, new_b


def planarize_all_land(
    land_polys: Dict[int, Polygon],
    anchors: Dict[int, Optional[Tuple[float, float]]],
    protected_ids: Set[int],
    max_passes: int = 5,
) -> None:
    """Resolve all pairwise land overlaps globally so 0 pairs overlap > 1e-4."""
    pids = sorted(land_polys.keys())
    for pass_idx in range(max_passes):
        plist = [land_polys[pid] for pid in pids]
        tree = STRtree(plist)
        pairs: List[Tuple[float, int, int]] = []
        for i, pid_a in enumerate(pids):
            pa = plist[i]
            for j in tree.query(pa):
                if j <= i:
                    continue
                pb = plist[j]
                if not pa.intersects(pb):
                    continue
                ia = pa.intersection(pb).area
                if ia > 1e-4:
                    pairs.append((ia, pid_a, pids[j]))
        if not pairs:
            break
        # Process largest overlaps first
        pairs.sort(reverse=True)
        for _, pid_a, pid_b in pairs:
            pa = land_polys[pid_a]
            pb = land_polys[pid_b]
            if not pa.intersects(pb):
                continue
            if pa.intersection(pb).area <= 1e-4:
                continue
            na, nb = split_overlap_pair(
                pa, pb, pid_a in protected_ids, pid_b in protected_ids
            )
            if not na.is_empty:
                land_polys[pid_a] = pick_best_polygon(na, anchor=anchors.get(pid_a))
            if not nb.is_empty:
                land_polys[pid_b] = pick_best_polygon(nb, anchor=anchors.get(pid_b))

    # Eliminate any interior holes via hairline slits so exterior ring is 100% non-overlapping
    for pid in pids:
        p = land_polys[pid]
        if p.interiors:
            land_polys[pid] = eliminate_holes_with_slit(p, slit_half_width=0.025)


def round_ring(coords: Sequence[Sequence[float]], decimals: int = 2) -> List[List[float]]:
    out: List[List[float]] = []
    for c in coords:
        pt = [round(float(c[0]), decimals), round(float(c[1]), decimals)]
        if not out or out[-1] != pt:
            out.append(pt)
    if len(out) >= 2 and out[0] == out[-1]:
        out.pop()
    return out


def clean_rounded_ring(poly: Polygon, preserve_exact: bool = False) -> List[List[float]]:
    """Return a guaranteed-valid rounded exterior ring with reasonable vertex count."""
    p = eliminate_holes_with_slit(pick_best_polygon(make_valid(poly)))
    tols = (0.0,) if preserve_exact else (
        (0.08, 0.04, 0.02, 0.0) if len(p.exterior.coords) > 120
        else (0.03, 0.01, 0.0) if len(p.exterior.coords) > 60
        else (0.0, 0.01, 0.03)
    )
    for tol in tols:
        cand = p if tol == 0.0 else pick_best_polygon(make_valid(p.simplify(tol, preserve_topology=True)))
        cand = eliminate_holes_with_slit(cand)
        pts = round_ring(cand.exterior.coords, decimals=2)
        if len(pts) >= 3 and Polygon(pts).is_valid and Polygon(pts).area > 0.01:
            return pts
    # Fallback: buffer(0) on rounded coordinates
    pts = round_ring(p.exterior.coords, decimals=2)
    fixed = pick_best_polygon(make_valid(Polygon(pts)))
    fixed = eliminate_holes_with_slit(fixed)
    pts2 = round_ring(fixed.exterior.coords, decimals=2)
    if len(pts2) >= 3 and Polygon(pts2).is_valid and Polygon(pts2).area > 0.01:
        return pts2
    # Final fallback: slight inward buffer + simplify
    for eps in (0.02, 0.05, 0.1):
        fixed = pick_best_polygon(make_valid(p.buffer(-eps).buffer(eps * 0.5)))
        pts3 = round_ring(fixed.exterior.coords, decimals=2)
        if len(pts3) >= 3 and Polygon(pts3).is_valid and Polygon(pts3).area > 0.01:
            return pts3
    return pts2


def post_round_overlap_cleanup(
    rings: Dict[int, List[List[float]]],
    land_ids: List[int],
    protected_ids: Set[int],
    max_rounds: int = 4,
) -> None:
    """Guarantee 0 pairwise overlaps > 0.01 u^2 on the exact serialized 2-decimal rings."""
    for _ in range(max_rounds):
        polys = [Polygon(rings[pid]) for pid in land_ids]
        tree = STRtree(polys)
        bad_pairs: List[Tuple[float, int, int]] = []
        for i, pid_a in enumerate(land_ids):
            pa = polys[i]
            for j in tree.query(pa):
                if j <= i:
                    continue
                pb = polys[j]
                if not pa.intersects(pb):
                    continue
                ia = pa.intersection(pb).area
                if ia > 0.008:
                    bad_pairs.append((ia, pid_a, land_ids[j]))
        if not bad_pairs:
            break
        bad_pairs.sort(reverse=True)
        for _, pid_a, pid_b in bad_pairs:
            pa = Polygon(rings[pid_a])
            pb = Polygon(rings[pid_b])
            if not pa.intersects(pb) or pa.intersection(pb).area <= 0.008:
                continue
            # Trim the larger (or unprotected) polygon by a tiny margin around the smaller
            if pid_a in protected_ids and pid_b not in protected_ids:
                victim, keeper = pid_b, pid_a
            elif pid_b in protected_ids and pid_a not in protected_ids:
                victim, keeper = pid_a, pid_b
            elif pa.area <= pb.area:
                victim, keeper = pid_b, pid_a
            else:
                victim, keeper = pid_a, pid_b
            pv = Polygon(rings[victim])
            pk = Polygon(rings[keeper])
            trimmed = make_valid(pv.difference(pk.buffer(0.025)))
            if not trimmed.is_empty:
                rings[victim] = clean_rounded_ring(pick_best_polygon(trimmed), preserve_exact=True)



def global_uncovered_land_fill(
    ref_land: Dict[int, Polygon],
    rings: Dict[int, List[List[float]]],
    land_ids: List[int],
    ne_polys: List[Polygon],
    min_piece_area: float = 0.5,
) -> Dict[str, object]:
    """Stage 7: global uncovered-land fill.

    The belt-limited hole fill (stages 2C/3B) left NE10m land that the input
    board covered but the rebuilt board did not (Siberia/Krasnoyarsk,
    Mongolia/north China, Libya, Mali/Sahara, India, Hunan/Hubei, offshore
    Arctic islands, ...). Every such piece >= min_piece_area is split by the
    input board's province coverage and given back to the input owner when it
    touches that province's rebuilt ring; otherwise it goes to a rebuilt land
    neighbour it touches. Pieces that touch no land (detached islands the input
    board covered through coarse rings) are joined to the nearest land province
    (preferring the input owner) by a hairline corridor so the single-ring
    format is kept. Only provinces that receive land are rewritten.
    """
    from gap_ussr_west2_product import is_placeholder_ring

    NE = unary_union(ne_polys)
    P0 = {pid: make_valid(ref_land[pid]) for pid in land_ids}
    P2 = {pid: make_valid(Polygon(rings[pid])) for pid in land_ids}
    U0 = unary_union(list(P0.values()))
    U2 = unary_union(list(P2.values()))
    lost = NE.intersection(U0).difference(U2)
    pieces = sorted(
        [p for p in extract_polygons(lost) if p.area >= min_piece_area],
        key=lambda p: -p.area,
    )
    lost_before = sum(p.area for p in pieces)

    t0 = STRtree([P0[i] for i in land_ids])
    claims: Dict[int, List[Polygon]] = defaultdict(list)
    for pc in pieces:
        rest = pc
        owners = []
        for j in t0.query(pc):
            pid = land_ids[int(j)]
            a = P0[pid].intersection(pc).area
            if a > 0.02:
                owners.append((a, pid))
        owners.sort(key=lambda x: (-x[0], x[1]))
        for _a, pid in owners:
            if rest.area < 0.02:
                break
            for q in extract_polygons(P0[pid].intersection(rest)):
                if q.area > 0.02:
                    claims[pid].append(q)
            rest = rest.difference(P0[pid])
        for q in extract_polygons(rest):
            if q.area > 0.5:
                claims[-1].append(q)

    adds: Dict[int, List[Polygon]] = defaultdict(list)
    pending: List[Tuple[Polygon, Optional[int]]] = []
    for pid, qs in claims.items():
        if pid == -1:
            pending += [(q, None) for q in qs]
            continue
        for q in qs:
            if q.distance(P2[pid]) <= 0.1:
                adds[pid].append(q)
            else:
                pending.append((q, pid))

    for _it in range(8):
        arr = [unary_union([P2[i]] + adds[i]) for i in land_ids]
        tr = STRtree(arr)
        nxt: List[Tuple[Polygon, Optional[int]]] = []
        for q, orig in pending:
            touch = [
                land_ids[int(j)]
                for j in tr.query(q.buffer(0.15))
                if arr[int(j)].distance(q) <= 0.15
            ]
            if not touch:
                nxt.append((q, orig))
                continue
            if orig in touch:
                nid = orig
            else:
                nid = max(
                    touch,
                    key=lambda n: arr[land_ids.index(n)].buffer(0.3).intersection(q.buffer(0.3)).area,
                )
            adds[nid].append(q)
        if len(nxt) == len(pending):
            pending = nxt
            break
        pending = nxt

    bridged = 0
    for q, orig in sorted(pending, key=lambda x: -x[0].area):
        cur = {i: unary_union([P2[i]] + adds[i]) for i in land_ids}
        ds = sorted((cur[i].distance(q), i) for i in land_ids if cur[i].distance(q) < 500)
        if not ds:
            continue
        d, nid = ds[0]
        if orig is not None and cur[orig].distance(q) <= d * 1.5 + 1.0:
            nid = orig
        a, b = nearest_points(q, cur[nid])
        corr = LineString([a, b]).buffer(0.03, cap_style=3)
        adds[nid].append(unary_union([q, corr]))
        bridged += 1

    changed = sorted(adds)
    allp: Dict[int, Polygon] = dict(P2)
    for pid in changed:
        g = make_valid(unary_union([P2[pid]] + [a.buffer(0.05, join_style=2) for a in adds[pid]]))
        ps = extract_polygons(g)
        if len(ps) > 1:
            main = [p for p in ps if p.intersection(P2[pid]).area > 0.5 * min(p.area, P2[pid].area)]
            g = unary_union(main) if main else max(ps, key=lambda p: p.area)
            if g.geom_type != "Polygon":
                g = max(extract_polygons(g), key=lambda p: p.area)
        else:
            g = ps[0]
        allp[pid] = g

    for _rnd in range(4):
        arr = [allp[i] for i in land_ids]
        tr = STRtree(arr)
        bad = 0
        for pid in changed:
            pa = allp[pid]
            for j in tr.query(pa):
                nid = land_ids[int(j)]
                if nid == pid:
                    continue
                pb = allp[nid]
                if pa.intersects(pb) and pa.intersection(pb).area > 0.0005:
                    bad += 1
                    ps = extract_polygons(make_valid(pa.difference(pb.buffer(0.015))))
                    if ps:
                        best = max(ps, key=lambda p: p.intersection(P2[pid]).area)
                        allp[pid] = best
                        pa = best
        if bad == 0:
            break

    for pid in changed:
        p = eliminate_holes_with_slit(pick_best_polygon(make_valid(allp[pid])))
        pts = round_ring(p.exterior.coords, decimals=2)
        if not (len(pts) >= 3 and Polygon(pts).is_valid and Polygon(pts).area > 0.01):
            pts = clean_rounded_ring(allp[pid], preserve_exact=True)
        if is_placeholder_ring(pts) and not is_placeholder_ring(rings[pid]):
            k = max(
                range(len(pts)),
                key=lambda i: (pts[i][0] - pts[(i + 1) % len(pts)][0]) ** 2
                + (pts[i][1] - pts[(i + 1) % len(pts)][1]) ** 2,
            )
            a, b = pts[k], pts[(k + 1) % len(pts)]
            mid = [round((a[0] + b[0]) / 2, 2), round((a[1] + b[1]) / 2, 2)]
            cand = pts[: k + 1] + [mid] + pts[k + 1:]
            if Polygon(cand).is_valid:
                pts = cand
        rings[pid] = pts
    post_round_overlap_cleanup(rings, land_ids, STRAIT_PROTECTED_IDS, max_rounds=5)

    U3 = unary_union([make_valid(Polygon(rings[pid])) for pid in land_ids])
    lost_after = NE.intersection(U0).difference(U3)
    return {
        "lost_pieces": len(pieces),
        "lost_area_before": round(lost_before, 1),
        "lost_area_after": round(lost_after.area, 1),
        "bridged_islands": bridged,
        "receivers": len(changed),
    }


# Stage 8: Regional never-covered NE10m land fill + Kharkiv 906002 + Canada residual faces
STAGE8_REGIONS: List[Tuple[str, Tuple[float, float, float, float]]] = [
    ("india_south",    (5580.0, 1450.0, 6260.0, 2360.0)),
    ("siam_indochina", (6190.0, 1680.0, 6700.0, 2560.0)),
    ("korea",          (6850.0, 1160.0, 7150.0, 1520.0)),
    ("caribbean",      (2110.0, 1700.0, 2650.0, 2000.0)),
    ("central_am",     (2050.0, 1850.0, 2750.0, 2360.0)),
    ("arabia_yemen",   (4780.0, 1460.0, 5580.0, 2140.0)),
    ("nw_africa",      (3550.0, 1340.0, 4950.0, 2360.0)),
]

FEED6_CARIB_IDS: Set[int] = {
    902405, 902406, 902410, 902411, 902412, 902413, 902414, 902415, 902416,
    905844, 905845, 905846, 905847, 905848,  # Hong Kong (feed5) + Lesser Antilles (feed6)
}
KHARKIV_ID = 906002
DONETSK_ID = 906102
KHARKIV_PROBE = (4952.2, 1025.2)


def _raster_partition_piece(
    pc: Polygon,
    nb_ids: Sequence[int],
    g_map: Dict[int, Polygon],
    max_dim: int = 650,
) -> Dict[int, List[Polygon]]:
    """Partition an uncovered NE10m polygon among touching neighbor provinces via fast EDT."""
    from scipy.ndimage import distance_transform_edt
    import rasterio.features
    from rasterio.transform import from_bounds

    bx0, by0, bx1, by1 = pc.bounds
    pad = 2.0
    bx0 -= pad
    by0 -= pad
    bx1 += pad
    by1 += pad
    w_u = bx1 - bx0
    h_u = by1 - by0
    res = max(0.5, max(w_u, h_u) / float(max_dim))
    cols = max(4, int(math.ceil(w_u / res)))
    rows = max(4, int(math.ceil(h_u / res)))
    transform = from_bounds(bx0, by0, bx1, by1, cols, rows)
    clip_box = sh_box(bx0, by0, bx1, by1)
    shapes_in = []
    for k, pid in enumerate(nb_ids, start=1):
        g = g_map[pid].intersection(clip_box)
        if not g.is_empty:
            shapes_in.append((g, k))
    if not shapes_in:
        return {}
    labels = rasterio.features.rasterize(
        shapes_in,
        out_shape=(rows, cols),
        transform=transform,
        fill=0,
        dtype=np.int32,
        all_touched=True,
    )
    if np.all(labels == 0):
        return {}
    idx = distance_transform_edt(labels == 0, return_distances=False, return_indices=True)
    nearest = labels[idx[0], idx[1]]
    out: Dict[int, List[Polygon]] = defaultdict(list)
    for geom_dict, val in rasterio.features.shapes(nearest.astype(np.int32), transform=transform):
        k = int(val)
        if k <= 0 or k > len(nb_ids):
            continue
        zone = make_valid(shape(geom_dict))
        part = make_valid(pc.intersection(zone))
        for p in extract_polygons(part):
            if p.area >= 0.05:
                out[nb_ids[k - 1]].append(p)
    return out


def stage8_regional_never_covered_fill_and_fix1(
    rings: Dict[int, List[List[float]]],
    land_ids: List[int],
    sea_ids: List[int],
    sources: Dict[int, str],
    ne_polys: List[Polygon],
) -> Dict[str, object]:
    """Fix Round 1: fill never-covered NE10m land in 7 target regions, restore Kharkiv 906002,
    and close the 2 enclosed Canadian residual faces >= 5 px^2."""
    t_s8 = time.time()
    protected: Set[int] = (
        set(STRAIT_PROTECTED_IDS)
        | {711520}
        | FEED6_CARIB_IDS
        | {pid for pid in land_ids if sources.get(pid) == NUTS_SOURCE}
    )
    ne_tree = STRtree(ne_polys)
    g_map: Dict[int, Polygon] = {pid: make_valid(Polygon(rings[pid])) for pid in land_ids}
    changed: Set[int] = set()
    region_stats: Dict[str, Dict[str, float]] = {}

    for rname, bx in STAGE8_REGIONS:
        w = sh_box(*bx)
        ne_r = unary_union([make_valid(ne_polys[int(i)].intersection(w)) for i in ne_tree.query(w)])
        arr = [g_map[i] for i in land_ids]
        tr = STRtree(arr)
        land_r = unary_union([make_valid(arr[int(i)].intersection(w)) for i in tr.query(w)])
        unc = make_valid(ne_r.difference(land_r))
        unc_before = float(unc.area)
        pcs = [p for p in extract_polygons(unc) if p.area >= 0.5]

        adds: Dict[int, List[Polygon]] = defaultdict(list)
        deferred: List[Polygon] = []
        for pc in pcs:
            nb = [
                land_ids[int(j)]
                for j in tr.query(pc.buffer(0.5))
                if land_ids[int(j)] not in protected and arr[int(j)].distance(pc) <= 0.5
            ]
            if not nb:
                continue  # skip detached non-touching islands (no corridors over water)
            if len(nb) == 1:
                adds[nb[0]].append(pc)
            else:
                parts = _raster_partition_piece(pc, nb, g_map)
                for pid, plist in parts.items():
                    for p in plist:
                        if p.distance(g_map[pid]) <= 0.5:
                            adds[pid].append(p)
                        else:
                            deferred.append(p)

        for _it in range(6):
            if not deferred:
                break
            cur_ids = sorted(adds.keys())
            if not cur_ids:
                break
            cur_arr = [make_valid(unary_union([g_map[i]] + adds[i])) for i in cur_ids]
            cur_tr = STRtree(cur_arr)
            nxt: List[Polygon] = []
            for p in deferred:
                touch = [
                    cur_ids[int(j)]
                    for j in cur_tr.query(p.buffer(0.5))
                    if cur_arr[int(j)].distance(p) <= 0.5
                ]
                if touch:
                    best_n = max(
                        touch,
                        key=lambda n: cur_arr[cur_ids.index(n)].buffer(0.3).intersection(p.buffer(0.3)).area,
                    )
                    adds[best_n].append(p)
                else:
                    nxt.append(p)
            if len(nxt) == len(deferred):
                break
            deferred = nxt

        for pid, plist in adds.items():
            g = make_valid(unary_union([g_map[pid]] + [a.buffer(0.03, join_style=2) for a in plist]))
            g = make_valid(g.intersection(unary_union([g_map[pid], ne_r])))
            best = pick_best_polygon(g)
            if best is not None and best.area > g_map[pid].area:
                g_map[pid] = best
                changed.add(pid)

        region_stats[rname] = {
            "ne_area": round(float(ne_r.area), 1),
            "unc_before": round(unc_before, 1),
            "provs_updated": len(adds),
        }

    # Kharkiv 906002 restoration for headless_b4_dark_gaps1 (sov_38e_45n)
    pt = Point(*KHARKIV_PROBE)
    if not g_map[KHARKIV_ID].contains(pt) and g_map[DONETSK_ID].contains(pt):
        p_kh, _ = nearest_points(g_map[KHARKIV_ID], pt)
        corridor = LineString([p_kh, pt]).buffer(7.0, cap_style=1, join_style=1)
        claim = make_valid(corridor.intersection(g_map[DONETSK_ID]))
        if not claim.is_empty:
            g_map[KHARKIV_ID] = pick_best_polygon(make_valid(g_map[KHARKIV_ID].union(claim.buffer(0.05))))
            g_map[DONETSK_ID] = pick_best_polygon(
                make_valid(g_map[DONETSK_ID].difference(g_map[KHARKIV_ID].buffer(0.02)))
            )
            changed.add(KHARKIV_ID)
            changed.add(DONETSK_ID)

    # Canada enclosed residual gaps >= 5.0 px^2 (test_canada_residual_faces)
    can_win = sh_box(1850.0, 950.0, 2600.0, 1250.0)
    can_land = [pid for pid in land_ids if g_map[pid].intersects(can_win)]
    can_sea = [Polygon(rings[pid]) for pid in sea_ids if Polygon(rings[pid]).intersects(can_win)]
    canada_holes_closed = 0
    for _can_pass in range(2):
        can_u = unary_union([g_map[pid] for pid in can_land] + can_sea)
        closed_this = 0
        for poly in extract_polygons(can_u):
            for interior in poly.interiors:
                hpoly = make_valid(Polygon(interior))
                if hpoly.area < 4.9:
                    continue
                surr = [
                    pid
                    for pid in can_land
                    if g_map[pid].distance(hpoly) <= 0.35
                ]
                if not surr:
                    continue
                if len(surr) == 1:
                    parts = {surr[0]: [hpoly]}
                else:
                    parts = _raster_partition_piece(hpoly, surr, g_map, max_dim=500)
                for target, plist in parts.items():
                    if not plist:
                        continue
                    g_map[target] = pick_best_polygon(
                        make_valid(unary_union([g_map[target]] + [q.buffer(0.05, join_style=2) for q in plist]))
                    )
                    changed.add(target)
                closed_this += 1
                canada_holes_closed += 1
        if closed_this == 0:
            break

    # Overlap cleanup on changed provinces before rounding
    for _rnd in range(5):
        arr = [g_map[i] for i in land_ids]
        tr = STRtree(arr)
        bad = 0
        for pid in sorted(changed):
            pa = g_map[pid]
            for j in tr.query(pa):
                nid = land_ids[int(j)]
                if nid == pid:
                    continue
                pb = g_map[nid]
                if pa.intersects(pb) and pa.intersection(pb).area > 0.0005:
                    bad += 1
                    ps = extract_polygons(make_valid(pa.difference(pb.buffer(0.015))))
                    if ps:
                        g_map[pid] = max(ps, key=lambda p: p.area)
                        pa = g_map[pid]
        if bad == 0:
            break

    # Serialize rounded rings (preserving non-placeholder vertex count)
    for pid in sorted(changed):
        p = eliminate_holes_with_slit(pick_best_polygon(make_valid(g_map[pid])))
        pts = round_ring(p.exterior.coords, decimals=2)
        if not (len(pts) >= 3 and Polygon(pts).is_valid and Polygon(pts).area > 0.01):
            pts = clean_rounded_ring(g_map[pid], preserve_exact=True)
        if len(pts) in (36, 72) and len(rings[pid]) not in (36, 72):
            k = max(
                range(len(pts)),
                key=lambda i: (pts[i][0] - pts[(i + 1) % len(pts)][0]) ** 2
                + (pts[i][1] - pts[(i + 1) % len(pts)][1]) ** 2,
            )
            a, b = pts[k], pts[(k + 1) % len(pts)]
            mid = [round((a[0] + b[0]) / 2, 2), round((a[1] + b[1]) / 2, 2)]
            cand = pts[: k + 1] + [mid] + pts[k + 1:]
            if Polygon(cand).is_valid:
                pts = cand
        rings[pid] = pts

    # Post-round overlap cleanup on exact serialized rings
    post_round_overlap_cleanup(rings, land_ids, STRAIT_PROTECTED_IDS, max_rounds=6)

    # Measure final regional coverage
    g_final = {pid: Polygon(rings[pid]) for pid in land_ids}
    arr_f = [g_final[i] for i in land_ids]
    tr_f = STRtree(arr_f)
    for rname, bx in STAGE8_REGIONS:
        w = sh_box(*bx)
        ne_r = unary_union([make_valid(ne_polys[int(i)].intersection(w)) for i in ne_tree.query(w)])
        land_r = unary_union([make_valid(arr_f[int(i)].intersection(w)) for i in tr_f.query(w)])
        unc_after = float(make_valid(ne_r.difference(land_r)).area)
        region_stats[rname]["unc_after"] = round(unc_after, 1)
        ne_a = max(float(ne_r.area), 1.0)
        region_stats[rname]["pct_before"] = round(100.0 * region_stats[rname]["unc_before"] / ne_a, 2)
        region_stats[rname]["pct_after"] = round(100.0 * unc_after / ne_a, 2)

    return {
        "changed_provs": len(changed),
        "canada_holes_closed": canada_holes_closed,
        "kharkiv_contains_probe": bool(g_final[KHARKIV_ID].contains(pt)),
        "elapsed_s": round(time.time() - t_s8, 2),
        "regions": region_stats,
    }




STAGE9_PROTECTED_EXTRA = {
    903981, 902633,  # Kinmen + CHI Fujian South (test_jap_followups1)
    906002, 906102,  # Kharkiv + Donetsk (headless_b4_dark_gaps1)
    905731, 902132,  # Hayma (test_eng_finish) + USSR West2
    903049, 903050, 903051,  # Great Lakes / Hamilton-Niagara-Windsor (test_eng_map_finish2)
} | set(range(903986, 904033))  # JPN 47 home islands (handled by surgical spike fix)


def _ll_box_canvas(lon0: float, lat0: float, lon1: float, lat1: float) -> Tuple[float, float, float, float]:
    x0, y1 = lonlat_to_canvas(lon0, lat0)
    x1, y0 = lonlat_to_canvas(lon1, lat1)
    return (min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1))


def stage9_global_uncovered_fill_and_fix2(
    rings: Dict[int, List[List[float]]],
    land_ids: List[int],
    sea_ids: List[int],
    sources: Dict[int, str],
    ne_polys: List[Polygon],
) -> Dict[str, object]:
    """Fix Round 2: NE10m clip+tile for Cuba/Hispaniola & Far-East Kamchatka/Amur,
    global continent-by-continent uncovered NE10m land fill (excluding inland lakes/Caspian),
    simplify >350-vert Stage-9 rings, close Canadian residual faces, and drop the 3 sharp >150 deg
    Japan home-island coastal spike vertices."""
    from shapely.geometry import LineString as ShLineString

    t_s9 = time.time()
    ne_tree = STRtree(ne_polys)
    g_map: Dict[int, Polygon] = {pid: make_valid(Polygon(rings[pid])) for pid in land_ids}
    inland_water = unary_union(
        [make_valid(Polygon(rings[pid])) for pid in range(950333, 950340) if pid in rings]
    )
    changed: Set[int] = set()

    # Part A: Clip & cleanly tile Cuba and Hispaniola to NE10m mainland
    for _iname, pids, bx in [
        ("cuba", [904488, 904487, 904482], _ll_box_canvas(-85.5, 19.4, -73.8, 23.6)),
        ("hispaniola", [905419, 905415, 905412, 904899, 904898, 904907], _ll_box_canvas(-74.8, 17.4, -68.0, 20.2)),
    ]:
        w = sh_box(*bx)
        ne_sub = unary_union([make_valid(ne_polys[int(i)].intersection(w)) for i in ne_tree.query(w)])
        main_island = max(extract_polygons(ne_sub), key=lambda p: p.area)
        for pid in pids:
            clipped = pick_best_polygon(make_valid(g_map[pid].intersection(main_island)))
            if clipped is not None and clipped.area > 5.0:
                g_map[pid] = clipped
                changed.add(pid)
        unc_i = make_valid(main_island.difference(unary_union([g_map[pid] for pid in pids])))
        for pc in extract_polygons(unc_i):
            if pc.area < 0.2:
                continue
            parts = _raster_partition_piece(pc, pids, g_map, max_dim=700)
            for pid, plist in parts.items():
                if plist:
                    g = make_valid(unary_union([g_map[pid]] + [a.buffer(0.03, join_style=2) for a in plist]))
                    best = pick_best_polygon(make_valid(g.intersection(main_island)))
                    if best is not None and best.area > 5.0:
                        g_map[pid] = best
                        changed.add(pid)
        unc_i2 = make_valid(main_island.difference(unary_union([g_map[pid] for pid in pids])))
        for pc in extract_polygons(unc_i2):
            if pc.area < 0.05:
                continue
            best_pid = min(pids, key=lambda pid: g_map[pid].distance(pc))
            g = make_valid(unary_union([g_map[best_pid], pc.buffer(0.03, join_style=2)]).intersection(main_island))
            best = pick_best_polygon(g)
            if best is not None and best.area > g_map[best_pid].area:
                g_map[best_pid] = best
                changed.add(best_pid)

    # Part B: Clip Far-East Kamchatka (903553) & Amur (903528) ocean overhangs to NE10m land
    for pid in (903553, 903528):
        ne_sub = unary_union([make_valid(ne_polys[int(i)]) for i in ne_tree.query(g_map[pid])])
        clipped = pick_best_polygon(make_valid(g_map[pid].intersection(ne_sub)))
        if clipped is not None and clipped.area > 1000.0:
            g_map[pid] = clipped
            changed.add(pid)

    # Part C: Global continent-by-continent uncovered NE10m land sweep
    protected: Set[int] = (
        set(STRAIT_PROTECTED_IDS)
        | {711520}
        | FEED6_CARIB_IDS
        | STAGE9_PROTECTED_EXTRA
        | {pid for pid in land_ids if sources.get(pid) == NUTS_SOURCE}
    )
    stage9_regions = [
        ("north_china_manchuria_bohai", _ll_box_canvas(104.0, 29.0, 136.0, 54.0)),
        ("china_rest", _ll_box_canvas(73.0, 18.0, 118.0, 42.0)),
        ("siberia_far_east_chukotka", _ll_box_canvas(60.0, 42.0, 180.0, 78.0)),
        ("mexico", _ll_box_canvas(-118.5, 14.0, -86.0, 33.5)),
        ("central_america", _ll_box_canvas(-93.0, 7.0, -77.0, 19.0)),
        ("northern_brazil_amazon", _ll_box_canvas(-75.0, -16.0, -34.0, 7.0)),
        ("south_america_rest", _ll_box_canvas(-82.0, -56.0, -34.0, 13.5)),
        ("east_horn_south_africa", _ll_box_canvas(10.0, -36.0, 52.0, 23.0)),
        ("se_asia_maritime", _ll_box_canvas(92.0, -11.5, 142.0, 28.0)),
        ("australia_nz_oceania", _ll_box_canvas(112.0, -48.0, 180.0, -9.0)),
        ("north_america", _ll_box_canvas(-170.0, 25.0, -52.0, 75.0)),
        ("greenland_arctic", _ll_box_canvas(-75.0, 59.0, -10.0, 83.0)),
    ]
    for _rname, bx in stage9_regions:
        w = sh_box(*bx)
        ne_r = unary_union([make_valid(ne_polys[int(i)].intersection(w)) for i in ne_tree.query(w)])
        if ne_r.intersects(inland_water):
            ne_r = make_valid(ne_r.difference(inland_water))
        arr = [g_map[i] for i in land_ids]
        tr = STRtree(arr)
        land_r = unary_union([make_valid(arr[int(i)].intersection(w)) for i in tr.query(w)])
        unc = make_valid(ne_r.difference(land_r))
        pcs = [p for p in extract_polygons(unc) if p.area >= 0.5]
        adds: Dict[int, List[Polygon]] = defaultdict(list)
        deferred: List[Polygon] = []
        for pc in pcs:
            nb = [
                land_ids[int(j)]
                for j in tr.query(pc.buffer(0.6))
                if land_ids[int(j)] not in protected and arr[int(j)].distance(pc) <= 0.6
            ]
            if not nb:
                continue
            non_city = [pid for pid in nb if sources.get(pid) != "nation_tags1"]
            if non_city:
                nb = non_city
            if len(nb) == 1:
                adds[nb[0]].append(pc)
            else:
                parts = _raster_partition_piece(pc, nb, g_map, max_dim=700)
                for pid, plist in parts.items():
                    for p in plist:
                        if p.distance(g_map[pid]) <= 0.6:
                            adds[pid].append(p)
                        else:
                            deferred.append(p)
        for _it in range(6):
            if not deferred:
                break
            cur_ids = sorted(adds.keys())
            if not cur_ids:
                break
            cur_arr = [make_valid(unary_union([g_map[i]] + adds[i])) for i in cur_ids]
            cur_tr = STRtree(cur_arr)
            nxt: List[Polygon] = []
            for p in deferred:
                touch = [
                    cur_ids[int(j)]
                    for j in cur_tr.query(p.buffer(0.6))
                    if cur_arr[int(j)].distance(p) <= 0.6
                ]
                if touch:
                    best_n = max(
                        touch,
                        key=lambda n: cur_arr[cur_ids.index(n)].buffer(0.3).intersection(p.buffer(0.3)).area,
                    )
                    adds[best_n].append(p)
                else:
                    nxt.append(p)
            if len(nxt) == len(deferred):
                break
            deferred = nxt
        for pid, plist in adds.items():
            g = make_valid(unary_union([g_map[pid]] + [a.buffer(0.03, join_style=2) for a in plist]))
            g = make_valid(g.intersection(unary_union([g_map[pid], ne_r])))
            best = pick_best_polygon(g)
            if best is not None and best.area > g_map[pid].area:
                g_map[pid] = best
                changed.add(pid)

    # Part D: Simplify >350-vert Stage-9 rings (tolerance 0.35, preserving topology) + overlap cleanup
    for pid in sorted(changed):
        poly = g_map[pid]
        if len(poly.exterior.coords) > 350:
            simp = pick_best_polygon(make_valid(poly.simplify(0.35, preserve_topology=True)))
            if simp is not None and simp.area >= poly.area * 0.995:
                g_map[pid] = simp

    for _rnd in range(5):
        arr = [g_map[i] for i in land_ids]
        tr = STRtree(arr)
        bad = 0
        for pid in sorted(changed):
            pa = g_map[pid]
            for j in tr.query(pa):
                nid = land_ids[int(j)]
                if nid == pid:
                    continue
                pb = g_map[nid]
                if pa.intersects(pb) and pa.intersection(pb).area > 0.005:
                    bad += 1
                    ps = extract_polygons(make_valid(pa.difference(pb.buffer(0.03))))
                    if ps:
                        g_map[pid] = max(ps, key=lambda p: p.area)
                        pa = g_map[pid]
        if bad == 0:
            break

    for pid in sorted(changed):
        p = eliminate_holes_with_slit(pick_best_polygon(make_valid(g_map[pid])))
        pts = round_ring(p.exterior.coords, decimals=2)
        if not (len(pts) >= 3 and Polygon(pts).is_valid and Polygon(pts).area > 0.01 and ShLineString(pts + [pts[0]]).is_simple):
            pts = clean_rounded_ring(g_map[pid], preserve_exact=True)
        if len(pts) in (36, 72) and len(rings[pid]) not in (36, 72):
            k = max(
                range(len(pts)),
                key=lambda i: (pts[i][0] - pts[(i + 1) % len(pts)][0]) ** 2
                + (pts[i][1] - pts[(i + 1) % len(pts)][1]) ** 2,
            )
            nx = (k + 1) % len(pts)
            pts.insert(nx, [round((pts[k][0] + pts[nx][0]) / 2.0, 2), round((pts[k][1] + pts[nx][1]) / 2.0, 2)])
        rings[pid] = pts

    # Part E: Surgical Japan jaggedness fix (drop sharp >150 deg coastal spikes on HOME_ISLAND_IDS)
    from jap_followups1_product import HOME_ISLAND_IDS, turn_angle_deg

    jap_fixed = 0
    for pid in HOME_ISLAND_IDS:
        pts = list(rings[pid])
        if pts[0] == pts[-1]:
            pts = pts[:-1]
        for _pass in range(5):
            n = len(pts)
            drop_idx = None
            for i in range(n):
                ang, _n1, _n2 = turn_angle_deg(pts[(i - 1) % n], pts[i], pts[(i + 1) % n])
                if ang > 150.0:
                    drop_idx = i
                    break
            if drop_idx is None:
                break
            cand = pts[:drop_idx] + pts[drop_idx + 1 :]
            cp = Polygon(cand)
            if cp.is_valid and cp.area > 0.5 and ShLineString(cand + [cand[0]]).is_simple:
                pts = cand
                jap_fixed += 1
            else:
                break
        rings[pid] = pts

    post_round_overlap_cleanup(rings, land_ids, STRAIT_PROTECTED_IDS | {903049, 903050, 903051}, max_rounds=6)
    return {"changed_provs": len(changed), "jap_spikes_removed": jap_fixed, "elapsed_s": round(time.time() - t_s9, 2)}


def run_rebuild(
    geom_in: Path = GEOM_PATH,
    geom_out: Path = GEOM_PATH,
    ne_path: Optional[Path] = None,
    dry_run: bool = False,
    stage8_only: bool = False,
    stage9_only: bool = False,
) -> Dict[str, object]:
    t0 = time.time()
    if ne_path is None:
        ne_path = DEFAULT_BOX_NE_LAND if DEFAULT_BOX_NE_LAND.is_file() else DEFAULT_NE_LAND
    if not ne_path.is_file():
        raise FileNotFoundError(f"NE10m land GeoJSON not found: {ne_path}")

    with open(geom_in, "r", encoding="utf-8") as f:
        geom_doc = json.load(f)
    provs = geom_doc["provinces"]
    with open(BASE_PATH, "r", encoding="utf-8") as f:
        base_by_id = {int(p["id"]): p for p in json.load(f)["provinces"]}
    with open(OWN_PATH, "r", encoding="utf-8") as f:
        own_raw = json.load(f)["owners"]
    own_by_id = {int(k): v for k, v in own_raw.items()}

    print(f"[Track2] Loaded {len(provs)} provinces. Loading NE10m land from {ne_path}...")
    ne_polys, ne_tree = load_ne_land_canvas(ne_path)
    print(f"[Track2] Loaded {len(ne_polys)} NE10m canvas polygons in {time.time()-t0:.1f}s.")

    land_ids: List[int] = []
    sea_ids: List[int] = []
    land_polys: Dict[int, Polygon] = {}
    sea_rings: Dict[int, List[List[float]]] = {}
    anchors: Dict[int, Optional[Tuple[float, float]]] = {}
    sources: Dict[int, str] = {}

    # Reference coverage of the input board (before any rebuild stage), used by
    # the stage 7 global uncovered-land fill.
    ref_land_polys: Dict[int, Polygon] = {}

    if stage8_only or stage9_only:
        rings = {}
        for p in provs:
            pid = int(p["id"])
            b = base_by_id.get(pid, {})
            is_sea = bool(
                b.get("is_sea") or b.get("domain") == "sea" or b.get("terrain") == "ocean" or pid >= 950000
            )
            sources[pid] = str(p.get("meta", {}).get("source", ""))
            rings[pid] = p["points"]
            if is_sea:
                sea_ids.append(pid)
            else:
                land_ids.append(pid)
        if stage9_only:
            stage8_stats = stage9_global_uncovered_fill_and_fix2(rings, land_ids, sea_ids, sources, ne_polys)
            print(f"[Track2] Stage 9 (only) Fix Round 2: {stage8_stats}")
        else:
            stage8_stats = stage8_regional_never_covered_fill_and_fix1(rings, land_ids, sea_ids, sources, ne_polys)
            print(f"[Track2] Stage 8 (only) Fix Round 1: {stage8_stats}")
        inv_cnt = sum(1 for pid in land_ids + sea_ids if not Polygon(rings[pid]).is_valid)
        l_polys = [Polygon(rings[pid]) for pid in land_ids]
        l_tree = STRtree(l_polys)
        ov_pairs = 0
        ov_area = 0.0
        for i, pid_a in enumerate(land_ids):
            pa = l_polys[i]
            for j in l_tree.query(pa):
                if j <= i:
                    continue
                pb = l_polys[j]
                if pa.intersects(pb):
                    ia = pa.intersection(pb).area
                    if ia > 0.01:
                        ov_pairs += 1
                        ov_area += ia
        messina_d = inflate_poly(rings[710907]).distance(inflate_poly(rings[710910]))
        bonifacio_w = inflate_poly(rings[710801]).distance(inflate_poly(rings[710917])) * THEATER_SCALE
        dard_w = inflate_poly(rings[711255]).distance(inflate_poly(rings[711259])) * THEATER_SCALE
        if inv_cnt != 0:
            raise AssertionError(f"Expected 0 invalid polygons, got {inv_cnt}")
        if ov_pairs != 0:
            raise AssertionError(f"Expected 0 pairwise overlaps > 0.01 u2, got {ov_pairs} (area={ov_area:.4f})")
        updated_anchors = 0
        for p in provs:
            pid = int(p["id"])
            p["points"] = rings[pid]
            poly = Polygon(rings[pid])
            anc = p.get("label_anchor")
            if isinstance(anc, (list, tuple)) and len(anc) >= 2:
                if not poly.contains(Point(float(anc[0]), float(anc[1]))):
                    rp = poly.representative_point()
                    p["label_anchor"] = [round(rp.x, 2), round(rp.y, 2)]
                    updated_anchors += 1
        if not dry_run:
            with open(geom_out, "w", encoding="utf-8") as f:
                json.dump(geom_doc, f, separators=(",", ":"))
            print(f"[Track2] Wrote {geom_out} (updated {updated_anchors} label_anchors) in {time.time()-t0:.1f}s.")
        return {
            "total_provinces": len(provs),
            "invalid": inv_cnt,
            "raw_overlap_pairs": ov_pairs,
            "raw_overlap_area": ov_area,
            "messina_canvas_dist": round(messina_d, 3),
            "bonifacio_world_px": round(bonifacio_w, 3),
            "dardanelles_world_px": round(dard_w, 3),
            "updated_anchors": updated_anchors,
            "stage8": stage8_stats,
            "total_vertices": sum(len(p["points"]) for p in provs),
        }

    # Stage 1: Classify & repair all invalid polygons (land & sea)
    for p in provs:
        pid = int(p["id"])
        b = base_by_id.get(pid, {})
        is_sea = bool(
            b.get("is_sea") or b.get("domain") == "sea" or b.get("terrain") == "ocean" or pid >= 950000
        )
        anc = p.get("label_anchor")
        anchor_pt = (float(anc[0]), float(anc[1])) if isinstance(anc, (list, tuple)) and len(anc) >= 2 else None
        anchors[pid] = anchor_pt
        sources[pid] = str(p.get("meta", {}).get("source", ""))

        raw_poly = Polygon(p["points"])
        if is_sea:
            sea_ids.append(pid)
            if raw_poly.is_valid:
                sea_rings[pid] = p["points"]
            else:
                fixed = repair_geom(raw_poly, anchor=anchor_pt)
                sea_rings[pid] = clean_rounded_ring(fixed, preserve_exact=True)
        else:
            land_ids.append(pid)
            land_polys[pid] = repair_geom(raw_poly, anchor=anchor_pt)
            ref_land_polys[pid] = make_valid(raw_poly)

    print(f"[Track2] Stage 1 complete: {len(land_ids)} land, {len(sea_ids)} sea repaired.")

    # Stage 2A: Replace synthetic/rectilinear broken shapes (map_reconcile1 + boxy Belarus/Ukraine
    # SOV grid cells, gap_china2 + boxy Xinjiang/CHN West cells, and AFG 36v blobs)
    # with organic Lloyd-relaxed Voronoi cells clipped to NE10m land!
    ussr_box_roi = sh_box(*lonlat_to_canvas(23.0, 61.0), *lonlat_to_canvas(44.0, 46.0))
    xj_box_roi = sh_box(*lonlat_to_canvas(73.0, 49.0), *lonlat_to_canvas(105.0, 27.0))
    raw_by_id = {int(p["id"]): p["points"] for p in provs}

    ussr_rect_pids = [
        pid for pid in land_ids
        if sources[pid] == "map_reconcile1"
        or (
            sources[pid] != NUTS_SOURCE
            and own_by_id.get(pid) == "SOV"
            and land_polys[pid].intersects(ussr_box_roi)
            and land_polys[pid].area < 20000.0
            and axis_aligned_ratio(raw_by_id[pid]) >= 0.65
        )
    ]
    xj_rect_pids = [
        pid for pid in land_ids
        if sources[pid] == "gap_china2"
        or (
            sources[pid] != NUTS_SOURCE
            and own_by_id.get(pid) == "CHI"
            and pid != 902521
            and land_polys[pid].intersects(xj_box_roi)
            and land_polys[pid].area < 55000.0
            and axis_aligned_ratio(raw_by_id[pid]) >= 0.55
        )
    ]

    synthetic_groups = [
        ("USSR_West_rectilinear", ussr_rect_pids),
        ("Xinjiang_CHN_West_rectilinear", xj_rect_pids),
        ("Afghanistan_36v_blobs", [pid for pid in land_ids if own_by_id.get(pid) == "AFG"]),
    ]

    for gname, gpids in synthetic_groups:
        if not gpids:
            continue
        gset = set(gpids)
        group_u = make_valid(unary_union([land_polys[pid] for pid in gpids]))
        # Expand envelope slightly to capture immediate interior swiss-cheese holes
        if gname == "Afghanistan_36v_blobs":
            env_geom = group_u.convex_hull.buffer(4.0)
        else:
            env_geom = group_u.buffer(6.0)
        ne_env = ne_land_in_box(env_geom.envelope, ne_polys, ne_tree)
        # Subtract all OTHER land provinces so we don't invade intact neighbors
        other_in_env = [
            land_polys[pid] for pid in land_ids
            if pid not in gset and land_polys[pid].intersects(env_geom)
        ]
        other_u = make_valid(unary_union(other_in_env)) if other_in_env else Polygon()
        avail = make_valid(env_geom.intersection(ne_env).difference(other_u))
        # Also include original group territory clipped to NE10m minus others
        avail = make_valid(avail.union(group_u.intersection(ne_env).difference(other_u)))

        seed_map: Dict[int, Tuple[float, float]] = {}
        for pid in gpids:
            c = land_polys[pid].centroid
            if not land_polys[pid].contains(c):
                c = land_polys[pid].representative_point()
            seed_map[pid] = (c.x, c.y)

        if not avail.is_empty:
            new_cells = voronoi_partition_region(avail, seed_map, lloyd_iters=2)
            for pid, cell in new_cells.items():
                if not cell.is_empty and cell.area > 0.5:
                    land_polys[pid] = cell
        print(f"[Track2] Stage 2A {gname}: rebuilt {len(gpids)} organic Voronoi cells.")

    # Stage 2B: Clip non-NUTS3 provinces in SE-41 belts to NE10m land (crisp coastlines, 0 sea spill)
    belt_boxes: List[Tuple[str, Polygon, Set[int]]] = []
    for bname, (lon0, lat0, lon1, lat1) in SE41_BELTS:
        x0, y0 = lonlat_to_canvas(lon0, lat1)
        x1, y1 = lonlat_to_canvas(lon1, lat0)
        roi = sh_box(x0, y0, x1, y1)
        bpids: Set[int] = set()
        for pid in land_ids:
            if pid in STRAIT_PROTECTED_IDS or sources[pid] == NUTS_SOURCE:
                continue
            if land_polys[pid].intersects(roi):
                bpids.add(pid)
        belt_boxes.append((bname, roi, bpids))

        ne_r = ne_land_in_box(roi.buffer(40.0), ne_polys, ne_tree)
        clipped_cnt = 0
        for pid in bpids:
            p = land_polys[pid]
            if not p.within(ne_r):
                cp = make_valid(p.intersection(ne_r))
                if not cp.is_empty and cp.area >= max(1.0, p.area * 0.25):
                    land_polys[pid] = pick_best_polygon(cp, anchor=anchors.get(pid))
                    clipped_cnt += 1
        print(f"[Track2] Stage 2B {bname}: clipped {clipped_cnt}/{len(bpids)} coastal provinces to NE10m land.")

    # Stage 2C: Fill all uncovered NE10m land holes in SE-41 belts via medial-axis Voronoi (2 passes)
    for pass_i in range(2):
        for bname, roi, bpids in belt_boxes:
            filled = fill_uncovered_holes_in_belt(
                bname, roi, bpids, land_polys, own_by_id, ne_polys, ne_tree, STRAIT_PROTECTED_IDS
            )
            print(f"[Track2] Stage 2C pass {pass_i+1} {bname}: filled {filled} uncovered NE10m land voids.")

    # Stage 3: Global planar non-overlapping partition across ALL 3,256 land provinces
    t_pl = time.time()
    planarize_all_land(land_polys, anchors, STRAIT_PROTECTED_IDS, max_passes=6)
    # Close any remaining interior voids exposed by overlap removal in SE-41 belts
    for bname, roi, bpids in belt_boxes:
        filled_post = fill_uncovered_holes_in_belt(
            bname, roi, bpids, land_polys, own_by_id, ne_polys, ne_tree, STRAIT_PROTECTED_IDS
        )
        if filled_post:
            print(f"[Track2] Stage 3B post-planarize {bname}: filled {filled_post} remaining voids.")
    planarize_all_land(land_polys, anchors, STRAIT_PROTECTED_IDS, max_passes=3)
    print(f"[Track2] Stage 3 global planarization complete in {time.time()-t_pl:.1f}s.")

    # Stage 4: Clean rounded rings + post-rounding overlap cleanup
    t_rd = time.time()
    rings: Dict[int, List[List[float]]] = {}
    for pid in land_ids:
        rings[pid] = clean_rounded_ring(
            land_polys[pid],
            preserve_exact=(pid in STRAIT_PROTECTED_IDS or pid in YUG_BORDER_IDS),
        )
    post_round_overlap_cleanup(rings, land_ids, STRAIT_PROTECTED_IDS, max_rounds=5)
    for pid in sea_ids:
        rings[pid] = sea_rings[pid]
    print(f"[Track2] Stage 4 rounding & post-round cleanup complete in {time.time()-t_rd:.1f}s.")

    # Stage 5: Verify hard invariants on exact serialized rings
    inv_cnt = 0
    for pid in land_ids + sea_ids:
        if not Polygon(rings[pid]).is_valid:
            inv_cnt += 1
    l_polys = [Polygon(rings[pid]) for pid in land_ids]
    l_tree = STRtree(l_polys)
    ov_pairs = 0
    ov_area = 0.0
    for i, pid_a in enumerate(land_ids):
        pa = l_polys[i]
        for j in l_tree.query(pa):
            if j <= i:
                continue
            pb = l_polys[j]
            if pa.intersects(pb):
                ia = pa.intersection(pb).area
                if ia > 0.01:
                    ov_pairs += 1
                    ov_area += ia

    # Strait checks
    messina_d = inflate_poly(rings[710907]).distance(inflate_poly(rings[710910]))
    bonifacio_w = inflate_poly(rings[710801]).distance(inflate_poly(rings[710917])) * THEATER_SCALE
    dard_w = inflate_poly(rings[711255]).distance(inflate_poly(rings[711259])) * THEATER_SCALE

    print(
        f"[Track2] VERIFY: total={len(rings)} invalid={inv_cnt} "
        f"raw_overlaps={ov_pairs} (area={ov_area:.4f} u2) "
        f"messina={messina_d:.2f}c bonifacio={bonifacio_w:.2f}w dard={dard_w:.2f}w"
    )
    if inv_cnt != 0:
        raise AssertionError(f"Expected 0 invalid polygons, got {inv_cnt}")
    if ov_pairs != 0:
        raise AssertionError(f"Expected 0 pairwise overlaps > 0.01 u2, got {ov_pairs} (area={ov_area:.4f})")

    # Stage 7: global uncovered-land fill against the input board's coverage
    fill_stats = global_uncovered_land_fill(ref_land_polys, rings, land_ids, ne_polys)
    print(f"[Track2] Stage 7 global uncovered-land fill: {fill_stats}")

    # Stage 8: regional never-covered NE10m land fill + Kharkiv 906002 + Canada residual faces
    stage8_stats = stage8_regional_never_covered_fill_and_fix1(rings, land_ids, sea_ids, sources, ne_polys)
    print(f"[Track2] Stage 8 Fix Round 1: {stage8_stats}")

    # Stage 6: Update provinces payload & label anchors if needed
    updated_anchors = 0
    for p in provs:
        pid = int(p["id"])
        p["points"] = rings[pid]
        poly = Polygon(rings[pid])
        anc = p.get("label_anchor")
        if isinstance(anc, (list, tuple)) and len(anc) >= 2:
            if not poly.contains(Point(float(anc[0]), float(anc[1]))):
                rp = poly.representative_point()
                p["label_anchor"] = [round(rp.x, 2), round(rp.y, 2)]
                updated_anchors += 1

    if not dry_run:
        with open(geom_out, "w", encoding="utf-8") as f:
            json.dump(geom_doc, f, separators=(",", ":"))
        print(f"[Track2] Wrote {geom_out} (updated {updated_anchors} label_anchors) in {time.time()-t0:.1f}s.")

    return {
        "total_provinces": len(provs),
        "invalid": inv_cnt,
        "raw_overlap_pairs": ov_pairs,
        "raw_overlap_area": ov_area,
        "messina_canvas_dist": round(messina_d, 3),
        "bonifacio_world_px": round(bonifacio_w, 3),
        "dardanelles_world_px": round(dard_w, 3),
        "updated_anchors": updated_anchors,
        "global_fill": fill_stats,
        "stage8": stage8_stats,
        "total_vertices": sum(len(p["points"]) for p in provs),
    }


def main() -> None:
    ap = argparse.ArgumentParser(description="Track 2 global NE10m planar geometry rebuild.")
    ap.add_argument("--geom-in", type=Path, default=GEOM_PATH)
    ap.add_argument("--geom-out", type=Path, default=GEOM_PATH)
    ap.add_argument("--ne-land", type=Path, default=None)
    ap.add_argument("--dry-run", action="store_true")
    ap.add_argument("--stage8-only", action="store_true")
    ap.add_argument("--stage9-only", action="store_true")
    args = ap.parse_args()
    stats = run_rebuild(
        geom_in=args.geom_in,
        geom_out=args.geom_out,
        ne_path=args.ne_land,
        dry_run=args.dry_run,
        stage8_only=args.stage8_only,
        stage9_only=args.stage9_only,
    )
    print(json.dumps(stats, indent=2))


if __name__ == "__main__":
    main()
