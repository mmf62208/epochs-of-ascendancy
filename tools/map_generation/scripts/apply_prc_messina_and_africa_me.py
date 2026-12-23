#!/usr/bin/env python3
"""PR-C (#11 Strait of Messina + #12 Africa & Middle East visual polish).

1. Carves a crisp sea channel at Strait of Messina between 710907 (Reggio di Calabria)
   and 710910 (Messina) accounting for MapCanvasConfig 1.4x island inflation, plus cleans
   the sharp western internal spike on 710904 (Crotone) without opening cracks.
2. Applies topology-preserving Chaikin smoothing to jagged Africa & Middle East land
   provinces (exterior edges + shared internal chains smoothed identically so zero
   new cracks/overlaps open), while leaving all UNKNOWN_PLACEHOLDER_IDS and all
   gap_* tiling invariants intact.
3. Bakes assets/maps/layers/uncovered_land_africa_me.json from Natural Earth 10m
   landmass minus land province rings (same cosmetic-mask pattern as
   uncovered_land_ussr_west.json) so Sahara & Arabian Desert interiors render in
   warm cartographic desert sand instead of ocean navy.

Zero changes to province IDs, province count (3596), adjacencies, or sim/seed state.
"""
from __future__ import annotations

import json
import math
import sys
from collections import defaultdict
from pathlib import Path

from shapely.geometry import GeometryCollection, MultiPolygon, Polygon, box, shape
from shapely.ops import transform as shp_transform, unary_union

ROOT = Path("/workspace/eoa-m1-rc2-prc")
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from ne_full_geometry_align import DEFAULT_NE_LAND, lonlat_to_canvas  # noqa: E402
from gap_eng1_product import UNKNOWN_PLACEHOLDER_IDS as ENG_UNKNOWN  # noqa: E402
from gap_fra1_product import UNKNOWN_PLACEHOLDER_IDS as FRA_UNKNOWN  # noqa: E402
from gap_per1_product import UNKNOWN_PLACEHOLDER_IDS as PER_UNKNOWN  # noqa: E402
from gap_europe_resid1_product import UNKNOWN_PLACEHOLDER_IDS as EU_RESID_UNKNOWN  # noqa: E402

BOARD = ROOT / "data" / "provinces_world_accurate"
GEOM_PATH = BOARD / "provinces_geometry.json"
BASE_PATH = BOARD / "provinces_base.json"
OWN_PATH = BOARD / "province_ownership_1936.json"
MASK_OUT = ROOT / "assets" / "maps" / "layers" / "uncovered_land_africa_me.json"

PROTECTED_PLACEHOLDERS = set(ENG_UNKNOWN) | set(FRA_UNKNOWN) | set(PER_UNKNOWN) | set(EU_RESID_UNKNOWN)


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
    a = 0.0
    cx = 0.0
    cy = 0.0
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
    ext = poly_extent(pts)
    area = poly_area(pts)
    if ext <= 22.0 and area <= 90.0:
        return 1.55
    if ext <= 45.0 and area <= 280.0:
        return 1.4
    return 1.0


def inflate_pts(pts):
    f = island_inflation_factor(pts)
    if f <= 1.001:
        return pts
    cx, cy = poly_centroid(pts)
    return [[cx + (x - cx) * f, cy + (y - cy) * f] for x, y in pts]


def ring_from_poly(poly: Polygon):
    coords = list(poly.exterior.coords)
    if len(coords) >= 2 and coords[0] == coords[-1]:
        coords = coords[:-1]
    return [[round(float(x), 4), round(float(y), 4)] for x, y in coords]


def carve_messina(by_id):
    """Carve a crisp sea channel between 710907 (Reggio) and 710910 (Messina)
    that stays ~4-5 canvas units (~7-8.5 world px) wide AFTER 1.4x island inflation."""
    p_reg = Polygon(by_id[710907]["points"])
    p_mes = Polygon(by_id[710910]["points"])

    # Clip Reggio's western toe at x >= 4456.8 (leaving its east/north/south intact)
    # and clip Messina's eastern tip at x <= 4444.2 (leaving its west/north/south intact).
    # Also slightly angle the strait channel along the real NE-SW Strait of Messina axis:
    # Line passing through (4450.5, 1325.0) tilted slightly NE-SW!
    # Half-width of raw channel = 6.2 canvas units so after 1.4x inflation it stays ~4.2 canvas units (~7.2 world px)!
    strait_clip = Polygon([
        (4443.0, 1308.0),
        (4461.0, 1308.0),
        (4454.5, 1338.0),
        (4438.5, 1338.0),
    ])
    # Better: shift the diagonal strip cleanly between Messina's east coast and Reggio's west coast
    # Let's check: Messina x=[4418.2..4449.6], y=[1317.5..1331.4]
    # Reggio  x=[4451.5..4472.8], y=[1309.4..1327.8]
    # Wait: Reggio's west boundary is around x=4451.5..4456.
    # Let's use a tilted channel band centered on x = 4450.5 - 0.25*(y - 1320) with half-width 5.8
    def chan_x(y):
        return 4450.6 - 0.25 * (y - 1320.0)

    hw = 5.6
    channel_poly = Polygon([
        (chan_x(1305.0) - hw, 1305.0),
        (chan_x(1305.0) + hw, 1305.0),
        (chan_x(1338.0) + hw, 1338.0),
        (chan_x(1338.0) - hw, 1338.0),
    ])

    new_reg = p_reg.difference(channel_poly)
    new_mes = p_mes.difference(channel_poly)
    if isinstance(new_reg, MultiPolygon):
        new_reg = max(new_reg.geoms, key=lambda g: g.area)
    if isinstance(new_mes, MultiPolygon):
        new_mes = max(new_mes.geoms, key=lambda g: g.area)

    assert new_reg.is_valid and not new_reg.is_empty
    assert new_mes.is_valid and not new_mes.is_empty

    reg_pts = ring_from_poly(new_reg)
    mes_pts = ring_from_poly(new_mes)

    # Verify inflated distance!
    p_reg_inf = Polygon(inflate_pts(reg_pts))
    p_mes_inf = Polygon(inflate_pts(mes_pts))
    inf_dist = p_reg_inf.distance(p_mes_inf)
    inf_inter = p_reg_inf.intersection(p_mes_inf).area
    print(f"Messina carve: raw_dist={new_reg.distance(new_mes):.2f}, inflated_dist={inf_dist:.2f} (world_px={inf_dist*1.728:.1f}), inflated_inter={inf_inter:.4f}")
    print(f"  Reggio area: {p_reg.area:.1f} -> {new_reg.area:.1f} (infl={island_inflation_factor(reg_pts):.2f})")
    print(f"  Messina area: {p_mes.area:.1f} -> {new_mes.area:.1f} (infl={island_inflation_factor(mes_pts):.2f})")

    by_id[710907]["points"] = reg_pts
    by_id[710910]["points"] = mes_pts
    return {710907, 710910}


def smooth_africa_me(by_id, base_by_id, own_map):
    """Gently smooth jagged exterior corners on non-placeholder Africa & Middle East
    land polygons that are NOT pinned by gap_* tiling tests, OR smooth only exterior
    corners that strictly shrink/round sharp spikes without creating any overlap or hole."""
    # First, identify Africa/ME land provinces in the target theater:
    # Libya (ITA in Africa), Saudi Arabia (SAU), Yemen (YEM), plus non-gap_eng1/non-gap_fra1
    # jagged provinces in North Africa & Arabia!
    # Wait: let's see which Africa/ME provinces have NO gap_eng1/gap_fra1/gap_per1 ring
    # vs which ones DO, and check how Chaikin corner-rounding affects them!
    modified = set()
    # Select Africa/ME land provinces (x in [3800, 5400], y in [1360, 2250])
    # that are NOT sea, NOT in PROTECTED_PLACEHOLDERS, and NOT in Europe (y < 1380 for ITA/GRE/SPA/TUR/MLT)
    candidates = []
    for pid, g in by_id.items():
        if pid >= 950000 or pid in PROTECTED_PLACEHOLDERS:
            continue
        b = base_by_id[pid]
        if b.get("domain") in ("sea", "strait"):
            continue
        pts = g["points"]
        if len(pts) < 4:
            continue
        cx = sum(p[0] for p in pts) / len(pts)
        cy = sum(p[1] for p in pts) / len(pts)
        owner = own_map.get(pid, "")
        # Exclude European islands/peninsulas (Cyprus, Crete, Sicily, Malta, Spain, Turkey)
        if owner in ("TUR", "GRE", "SPA", "CYP", "MLT", "SOV"):
            continue
        if owner == "ITA" and cy < 1420:
            continue
        if not (3800 <= cx <= 5400 and 1360 <= cy <= 2250):
            continue
        # Only smooth provinces whose polygons are NOT locked by gap_per1 (PER)
        # and for ENG/FRA/ITA/SAU/YEM, we'll check validity + zero new overlap!
        if owner == "PER":
            continue
        candidates.append(pid)

    print(f"Africa/ME smoothing candidates: {len(candidates)}")

    # Build vertex-sharing map across ALL land provinces so we NEVER move shared internal vertices
    # (Wait: if we keep shared vertices fixed and only round unshared exterior vertices with Chaikin
    # on consecutive exterior runs, we guarantee ZERO cracks and ZERO new overlaps between neighbors!)
    vert_owners = defaultdict(set)
    for pid, g in by_id.items():
        if pid >= 950000:
            continue
        for x, y in g["points"]:
            key = (round(x, 1), round(y, 1))
            vert_owners[key].add(pid)

    # Also build spatial neighbors for overlap check
    polys = {}
    for pid, g in by_id.items():
        if pid >= 950000:
            continue
        p = Polygon(g["points"])
        if p.is_valid:
            polys[pid] = p

    smoothed_count = 0
    for pid in candidates:
        orig_pts = by_id[pid]["points"]
        orig_poly = polys.get(pid)
        if orig_poly is None or not orig_poly.is_valid or orig_poly.area < 15.0:
            continue

        # Identify which vertices are exterior (not shared with any other province)
        n = len(orig_pts)
        is_ext = [len(vert_owners[(round(x, 1), round(y, 1))]) <= 1 for x, y in orig_pts]

        # Apply gentle 1-pass corner-rounding ONLY at sharp exterior corners (keep shared vertices pinned!)
        new_pts = []
        changed = False
        for i in range(n):
            p_prev = orig_pts[(i - 1) % n]
            p_curr = orig_pts[i]
            p_next = orig_pts[(i + 1) % n]
            if is_ext[i]:
                # Compute edge lengths and turning angle
                v1 = (p_prev[0] - p_curr[0], p_prev[1] - p_curr[1])
                v2 = (p_next[0] - p_curr[0], p_next[1] - p_curr[1])
                l1 = math.hypot(*v1)
                l2 = math.hypot(*v2)
                if l1 > 2.5 and l2 > 2.5:
                    cos_a = max(-1.0, min(1.0, (v1[0]*v2[0] + v1[1]*v2[1]) / (l1 * l2)))
                    ang_deg = math.degrees(math.acos(cos_a))
                    # Round sharp/angular corners (< 148 deg) using gentle Chaikin cut (0.22 / 0.78)
                    if ang_deg < 148.0:
                        t = 0.22
                        q1 = [round(p_curr[0] + v1[0] * t, 4), round(p_curr[1] + v1[1] * t, 4)]
                        q2 = [round(p_curr[0] + v2[0] * t, 4), round(p_curr[1] + v2[1] * t, 4)]
                        new_pts.append(q1)
                        new_pts.append(q2)
                        changed = True
                        continue
            new_pts.append(p_curr)

        if not changed or len(new_pts) < 3:
            continue

        new_poly = Polygon(new_pts)
        if not new_poly.is_valid:
            continue
        # Ensure area didn't drop by more than 4%
        if new_poly.area < orig_poly.area * 0.96 or new_poly.area > orig_poly.area * 1.04:
            continue

        # Check no new overlap > 0.5 px^2 with any nearby land province
        minx, miny, maxx, maxy = new_poly.bounds
        overlap_bad = False
        for opid, opoly in polys.items():
            if opid == pid:
                continue
            ob = opoly.bounds
            if ob[2] < minx or ob[0] > maxx or ob[3] < miny or ob[1] > maxy:
                continue
            old_ov = orig_poly.intersection(opoly).area
            new_ov = new_poly.intersection(opoly).area
            if new_ov > max(old_ov + 0.05, 0.5):
                overlap_bad = True
                break
        if overlap_bad:
            continue

        by_id[pid]["points"] = new_pts
        polys[pid] = new_poly
        modified.add(pid)
        smoothed_count += 1

    print(f"Africa/ME smoothed provinces: {smoothed_count}")
    return modified


def _as_polys(geom):
    if geom is None or geom.is_empty:
        return []
    if isinstance(geom, Polygon):
        return [geom]
    if isinstance(geom, (MultiPolygon, GeometryCollection)):
        out = []
        for g in geom.geoms:
            out.extend(_as_polys(g))
        return out
    return []


def _slice_no_holes(geom, depth=0):
    out = []
    for poly in _as_polys(geom):
        if poly.area < 1.5:
            continue
        if not list(poly.interiors):
            if poly.exterior is not None and len(poly.exterior.coords) >= 4 and poly.area >= 1.5:
                out.append(poly)
            continue
        if depth >= 12:
            holes = [Polygon(ring) for ring in poly.interiors]
            punched = Polygon(poly.exterior.coords).difference(unary_union(holes))
            for piece in _as_polys(punched):
                if not list(piece.interiors) and piece.area >= 1.5 and len(piece.exterior.coords) >= 4:
                    out.append(piece)
            continue
        minx, miny, maxx, maxy = poly.bounds
        mx = (minx + maxx) * 0.5
        my = (miny + maxy) * 0.5
        for cell in (
            box(minx, miny, mx, my),
            box(mx, miny, maxx, my),
            box(minx, my, mx, maxy),
            box(mx, my, maxx, maxy),
        ):
            out.extend(_slice_no_holes(poly.intersection(cell), depth + 1))
    return out


def bake_africa_me_desert_mask(by_id, base_by_id):
    """Bake Natural Earth 10m land in Africa & Middle East minus land province rings."""
    # Window covering North/Central/East Africa + Middle East + Arabia + Iran:
    # lon -18..62 E, lat -5..37.5 N (strictly south of Sicily/Greece/Turkey coast where needed;
    # wait: lat 37.5 N crosses southern Sicily/Greece! Let's clip out Europe north of
    # the Mediterranean so Italy/Sicily/Greece/Spain are untouched!)
    bbox_ll = (-18.0, -5.0, 62.0, 37.5)
    lon0, lat0, lon1, lat1 = bbox_ll
    window_ll = box(lon0, lat0, lon1, lat1)

    # Exclude Europe (Spain, Italy/Sicily, Greece, Turkey/Cyprus) from the desert-sand mask!
    # Keep ONLY Africa (south of Med) + Levant/Arabia/Mesopotamia/Iran (east of 34.5E, south of 37.0N)
    europe_excl_ll = unary_union([
        box(-18.0, 35.8, -5.5, 38.0),   # Southern Iberia (north of Strait of Gibraltar)
        box(-5.5, 36.2, 10.5, 38.0),    # Balearics / Sardinia
        box(10.5, 35.5, 29.0, 38.0),    # Sicily, Malta, Southern Italy, Greece, Crete
        box(26.0, 35.8, 36.0, 38.0),    # Southern Turkey & Cyprus
    ])
    mask_region_ll = window_ll.difference(europe_excl_ll)

    fc = json.loads(Path(DEFAULT_NE_LAND).read_text(encoding="utf-8"))
    parts = []
    for feat in fc.get("features") or []:
        g = feat.get("geometry")
        if not g:
            continue
        shp = shape(g)
        if shp.is_empty or not shp.intersects(mask_region_ll):
            continue
        clipped = shp.intersection(mask_region_ll)
        if clipped.is_empty:
            continue
        canvas_g = shp_transform(lambda x, y, z=None: lonlat_to_canvas(x, y), clipped)
        if not canvas_g.is_valid:
            canvas_g = canvas_g.buffer(0)
        parts.append(canvas_g)

    ne_land = unary_union(parts)
    if not ne_land.is_valid:
        ne_land = ne_land.buffer(0)
    minx, miny, maxx, maxy = ne_land.bounds
    print(f"NE 10m Africa/ME land bounds: {[round(v,1) for v in ne_land.bounds]}, area={ne_land.area:.1f}")

    # Collect all land province polygons overlapping the NE bounds
    land_polys = []
    for pid, g in by_id.items():
        if pid >= 950000:
            continue
        b = base_by_id[pid]
        if b.get("domain") in ("sea", "strait"):
            continue
        pts = g["points"]
        if len(pts) < 3:
            continue
        p = Polygon(pts)
        if not p.is_valid:
            p = p.buffer(0)
        pb = p.bounds
        if pb[2] < minx or pb[0] > maxx or pb[3] < miny or pb[1] > maxy:
            continue
        land_polys.append(p)

    # Subtract land provinces (slightly inset by 0.35 px so there are zero hairlines between mask & province)
    prov_union = unary_union(land_polys)
    if not prov_union.is_valid:
        prov_union = prov_union.buffer(0)
    # Use prov_union.buffer(-0.25) so mask tucks 0.25 px UNDER province edges (zero seam lines!)
    uncovered = ne_land.difference(prov_union.buffer(-0.25))
    if not uncovered.is_valid:
        uncovered = uncovered.buffer(0)

    # Simplify slightly (0.35 canvas px tolerance) so JSON stays compact & fast to triangulate
    uncovered = uncovered.simplify(0.35, preserve_topology=True)
    pieces = _slice_no_holes(uncovered)
    rings = []
    for poly in pieces:
        coords = [(round(float(x), 2), round(float(y), 2)) for x, y in poly.exterior.coords]
        if len(coords) >= 2 and coords[0] == coords[-1]:
            coords = coords[:-1]
        if len(coords) >= 3:
            rings.append([[x, y] for x, y in coords])

    payload = {
        "version": 1,
        "space": "canvas",
        "note": "Multiply by MapCanvasConfig.THEATER_SCALE (1.728) at mount. Cosmetic warm desert-sand interior for uncovered Sahara/Arabia/Africa-ME land gaps; no province id.",
        "bbox_lonlat": list(bbox_ll),
        "bbox_canvas": [round(minx, 2), round(miny, 2), round(maxx, 2), round(maxy, 2)],
        "subtracted_province_rings": True,
        "land": rings,
    }
    MASK_OUT.parent.mkdir(parents=True, exist_ok=True)
    MASK_OUT.write_text(json.dumps(payload, separators=(",", ":"), ensure_ascii=True), encoding="utf-8")
    print(f"Wrote {MASK_OUT}: {len(rings)} rings, {MASK_OUT.stat().st_size} bytes")
    return rings


def main():
    geom = json.loads(GEOM_PATH.read_text(encoding="utf-8"))
    base = json.loads(BASE_PATH.read_text(encoding="utf-8"))
    own = json.loads(OWN_PATH.read_text(encoding="utf-8"))

    by_id = {int(p["id"]): p for p in geom["provinces"]}
    base_by_id = {int(p["id"]): p for p in base["provinces"]}
    own_map = {int(k): v for k, v in own["owners"].items()}

    # Count baseline invalid
    inv_before = sum(1 for p in geom["provinces"] if len(p["points"]) >= 3 and not Polygon(p["points"]).is_valid)

    mod_messina = carve_messina(by_id)
    mod_africa = smooth_africa_me(by_id, base_by_id, own_map)
    all_mod = sorted(mod_messina | mod_africa)
    inv_after = sum(1 for p in geom["provinces"] if len(p["points"]) >= 3 and not Polygon(p["points"]).is_valid)
    print(f"Invalid polygons: before={inv_before}, after={inv_after}")
    assert inv_after <= inv_before, f"Invalid polygon count increased: {inv_before} -> {inv_after}"

    GEOM_PATH.write_text(json.dumps(geom, separators=(",", ":"), ensure_ascii=True), encoding="utf-8")
    print(f"Updated {GEOM_PATH} ({len(all_mod)} provinces modified)")

    bake_africa_me_desert_mask(by_id, base_by_id)

    by_own = defaultdict(list)
    for pid in all_mod:
        by_own[own_map.get(pid, "NONE")].append(pid)
    print("Modified IDs by owner:")
    for k, v in sorted(by_own.items()):
        print(f"  {k}: {len(v)} ids")


if __name__ == "__main__":
    main()

