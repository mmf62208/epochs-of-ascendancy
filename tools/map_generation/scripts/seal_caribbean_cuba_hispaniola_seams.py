#!/usr/bin/env python3
"""SE-46: seal the remaining Caribbean seams on Cuba and Hispaniola.

Why the seams exist (Play live gate on PR #263 Fix Round 2, c7b0c901):
Stage 9 clipped and re-tiled Cuba/Hispaniola per province and then ran the global
post-round overlap cleanup, which trims overlapping pairs with a 0.025 buffer.
That left hairline ocean gaps (~0.01-0.03 canvas u, locally wider at staircase
steps) along shared borders: western Cuba (Pinar del Rio 904488) vs Cienfuegos
904487, Cienfuegos vs Granma 904482, and Haiti vs Dominican Republic on
Hispaniola. Haiti's Departement de l'Ouest (905412) also kept a hairline
diagonal keyhole slit.

What this script does (deterministic, only the 9 Cuba/Hispaniola mainland
province rings change):
1. Rasterize the current province rings at 0.02 canvas u.
2. Give every unlabelled raster cell inside the NE10m mainland polygon to the
   nearest province (EDT), so seams and hairline slits are filled and the
   result is clamped to NE10m land.
3. Polygonize the label raster (shared pixel edges => exactly shared borders),
   coverage-simplify at 0.08 (shared borders stay shared), round to 2 decimals.

Usage:
  python3 tools/map_generation/scripts/seal_caribbean_cuba_hispaniola_seams.py \
      [--geom-in PATH] [--geom-out PATH] [--ne-land PATH]
"""
from __future__ import annotations

import argparse
import json
import math
import sys
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np
from shapely import make_valid
from shapely.geometry import LineString, Polygon, shape
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "scripts"))

from rebuild_track2_ne10m_planar import (  # noqa: E402
    DEFAULT_BOX_NE_LAND,
    GEOM_PATH,
    _ll_box_canvas,
    extract_polygons,
    load_ne_land_canvas,
    round_ring,
)
from ne_full_geometry_align import DEFAULT_NE_LAND  # noqa: E402

CARIBBEAN_ISLANDS: List[Tuple[str, List[int], Tuple[float, float, float, float]]] = [
    ("cuba", [904488, 904487, 904482], _ll_box_canvas(-85.5, 19.4, -73.8, 23.6)),
    ("hispaniola", [905419, 905415, 905412, 904899, 904898, 904907], _ll_box_canvas(-74.8, 17.4, -68.0, 20.2)),
]
RASTER_RES = 0.02
SIMPLIFY_TOL = 0.08


def seal_island(
    rings: Dict[int, List[List[float]]],
    pids: List[int],
    bx: Tuple[float, float, float, float],
    ne_polys,
    ne_tree,
    res: float = RASTER_RES,
    simp_tol: float = SIMPLIFY_TOL,
) -> Dict[str, object]:
    import rasterio.features
    from rasterio.transform import from_bounds
    from scipy.ndimage import distance_transform_edt
    from shapely import coverage_simplify
    from shapely.geometry import box as sh_box

    w = sh_box(*bx)
    ne_sub = unary_union([make_valid(ne_polys[int(i)].intersection(w)) for i in ne_tree.query(w)])
    main = max(extract_polygons(ne_sub), key=lambda p: p.area)
    bx0, by0, bx1, by1 = main.bounds
    pad = 1.0
    bx0 -= pad
    by0 -= pad
    bx1 += pad
    by1 += pad
    cols = int(math.ceil((bx1 - bx0) / res))
    rows = int(math.ceil((by1 - by0) / res))
    transform = from_bounds(bx0, by0, bx1, by1, cols, rows)
    labels = rasterio.features.rasterize(
        [(make_valid(Polygon(rings[pid])), k) for k, pid in enumerate(pids, start=1)],
        out_shape=(rows, cols),
        transform=transform,
        fill=0,
        dtype=np.int32,
    )
    mask = rasterio.features.rasterize(
        [(main, 1)], out_shape=(rows, cols), transform=transform, fill=0, dtype=np.uint8
    ).astype(bool)
    idx = distance_transform_edt(labels == 0, return_distances=False, return_indices=True)
    nearest = labels[idx[0], idx[1]]
    filled = labels.copy()
    unlabelled = (labels == 0) & mask
    filled[unlabelled] = nearest[unlabelled]
    filled[~mask] = 0  # clamp to NE10m mainland

    parts: Dict[int, List[Polygon]] = {}
    for geom_dict, val in rasterio.features.shapes(filled.astype(np.int32), transform=transform):
        k = int(val)
        if k <= 0:
            continue
        parts.setdefault(k, []).append(make_valid(shape(geom_dict)))
    new: Dict[int, Polygon] = {}
    for k, lst in parts.items():
        u = make_valid(unary_union(lst))
        new[pids[k - 1]] = max(extract_polygons(u), key=lambda q: q.area)
    missing = [pid for pid in pids if pid not in new]
    if missing:
        raise RuntimeError(f"seal lost provinces {missing}")

    order = sorted(new)
    simplified = coverage_simplify([new[p] for p in order], simp_tol)
    cand = dict(zip(order, simplified))
    if all(c.geom_type == "Polygon" and c.is_valid for c in cand.values()):
        new = cand

    out: Dict[str, object] = {"filled_cells": int(unlabelled.sum())}
    for pid in pids:
        p = new[pid]
        if p.interiors:  # only degenerate raster pinholes (<0.01 u^2) occur here
            p = Polygon(p.exterior.coords)
        pts = round_ring(p.exterior.coords, decimals=2)
        ring = Polygon(pts)
        if not (ring.is_valid and LineString(pts + [pts[0]]).is_simple):
            raise RuntimeError(f"seal produced invalid ring for {pid}")
        rings[pid] = pts
        out[str(pid)] = len(pts)
    return out


def seal_caribbean(
    geom_in: Path = GEOM_PATH,
    geom_out: Path = GEOM_PATH,
    ne_path: Optional[Path] = None,
) -> Dict[str, object]:
    if ne_path is None:
        ne_path = DEFAULT_BOX_NE_LAND if DEFAULT_BOX_NE_LAND.is_file() else DEFAULT_NE_LAND
    ne_polys, ne_tree = load_ne_land_canvas(ne_path)
    doc = json.loads(geom_in.read_text(encoding="utf-8"))
    by_id = {int(p["id"]): p for p in doc["provinces"]}
    rings = {pid: by_id[pid]["points"] for pid in by_id}
    stats: Dict[str, object] = {}
    for name, pids, bx in CARIBBEAN_ISLANDS:
        stats[name] = seal_island(rings, pids, bx, ne_polys, ne_tree)
    for pid, pts in rings.items():
        by_id[pid]["points"] = pts
    geom_out.write_text(json.dumps(doc, separators=(",", ":")), encoding="utf-8")
    return stats


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--geom-in", type=Path, default=GEOM_PATH)
    ap.add_argument("--geom-out", type=Path, default=GEOM_PATH)
    ap.add_argument("--ne-land", type=Path, default=None)
    args = ap.parse_args()
    print(json.dumps(seal_caribbean(args.geom_in, args.geom_out, args.ne_land), indent=2))


if __name__ == "__main__":
    main()
