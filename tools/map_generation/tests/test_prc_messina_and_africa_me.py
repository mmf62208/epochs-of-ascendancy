#!/usr/bin/env python3
"""PR-C (#11 Strait of Messina + #12 Africa & Middle East visual polish) QC test."""
from __future__ import annotations

import hashlib
import json
import sys
import unittest
from pathlib import Path

from shapely.geometry import Point, Polygon

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))
from ne_full_geometry_align import lonlat_to_canvas  # noqa: E402

BOARD = ROOT / "data" / "provinces_world_accurate"
MASK_PATH = ROOT / "assets" / "maps" / "layers" / "uncovered_land_africa_me.json"
GUIDE_PATH = ROOT / "data" / "tutorial" / "first_session_1936.json"
EXPECTED_GUIDE_MD5 = "1435ed36498cb4fb41dcca67043e124a"
BASELINE_MAX_INVALID = 57


def _poly_area(pts):
    a = 0.0
    n = len(pts)
    for i in range(n):
        j = (i + 1) % n
        a += pts[i][0] * pts[j][1] - pts[j][0] * pts[i][1]
    return abs(a) * 0.5


def _poly_extent(pts):
    xs = [p[0] for p in pts]
    ys = [p[1] for p in pts]
    return max(max(xs) - min(xs), max(ys) - min(ys))


def _poly_centroid(pts):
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


def _inflate(pts):
    ext = _poly_extent(pts)
    area = _poly_area(pts)
    f = 1.55 if (ext <= 22.0 and area <= 90.0) else (1.4 if (ext <= 45.0 and area <= 280.0) else 1.0)
    if f <= 1.001:
        return pts
    cx, cy = _poly_centroid(pts)
    return [[cx + (x - cx) * f, cy + (y - cy) * f] for x, y in pts]


class PrcMessinaAndAfricaMeTest(unittest.TestCase):
    def test_invariants_count_ids_guide_md5_and_validity(self) -> None:
        geom = json.loads((BOARD / "provinces_geometry.json").read_text(encoding="utf-8"))
        base = json.loads((BOARD / "provinces_base.json").read_text(encoding="utf-8"))
        adj = json.loads((BOARD / "province_adjacency.json").read_text(encoding="utf-8"))["adjacency"]

        geo_ids = [int(p["id"]) for p in geom["provinces"]]
        base_ids = [int(p["id"]) for p in base["provinces"]]
        self.assertEqual(len(geo_ids), 3596)
        self.assertEqual(set(geo_ids), set(base_ids))
        self.assertIn(710910, adj["710907"])
        self.assertIn(710907, adj["710910"])

        invalid = sum(1 for p in geom["provinces"] if len(p["points"]) >= 3 and not Polygon(p["points"]).is_valid)
        self.assertLessEqual(invalid, BASELINE_MAX_INVALID)

        guide_md5 = hashlib.md5(GUIDE_PATH.read_bytes()).hexdigest()
        self.assertEqual(guide_md5, EXPECTED_GUIDE_MD5)

    def test_strait_of_messina_channel_open_after_inflation(self) -> None:
        geom = json.loads((BOARD / "provinces_geometry.json").read_text(encoding="utf-8"))
        by_id = {int(p["id"]): p for p in geom["provinces"]}
        p_reg = Polygon(by_id[710907]["points"])
        p_mes = Polygon(by_id[710910]["points"])
        self.assertTrue(p_reg.is_valid)
        self.assertTrue(p_mes.is_valid)

        p_reg_inf = Polygon(_inflate(by_id[710907]["points"]))
        p_mes_inf = Polygon(_inflate(by_id[710910]["points"]))
        self.assertEqual(p_reg_inf.intersection(p_mes_inf).area, 0.0)
        self.assertGreaterEqual(p_reg_inf.distance(p_mes_inf), 3.5)

    def test_africa_me_desert_mask_covers_land_holes_not_seas(self) -> None:
        self.assertTrue(MASK_PATH.exists())
        doc = json.loads(MASK_PATH.read_text(encoding="utf-8"))
        rings = doc.get("land", [])
        self.assertGreater(len(rings), 50)
        polys = [Polygon(r) for r in rings if len(r) >= 3]
        self.assertEqual(len(polys), len(rings))

        for name, lon, lat in [
            ("Central Med", 16.0, 35.0),
            ("Red Sea", 38.0, 21.0),
            ("Persian Gulf", 51.5, 26.5),
            ("Strait of Messina", 15.65, 38.2),
        ]:
            pt = Point(lonlat_to_canvas(lon, lat))
            self.assertFalse(any(p.contains(pt) for p in polys), f"Desert mask covered water: {name}")


if __name__ == "__main__":
    unittest.main()
