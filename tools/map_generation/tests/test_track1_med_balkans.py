#!/usr/bin/env python3
"""Unit tests for Track 1 Med/Balkans point-only geometry fixes."""
from __future__ import annotations

import json
import sys
import unittest
from pathlib import Path

from shapely.geometry import Polygon, box as sh_box
from shapely.ops import unary_union

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "scripts"))

from apply_track1_med_balkans import (  # noqa: E402
    THEATER_SCALE,
    YUG_BORDER_IDS,
    inflate_poly,
    load_ne_land_in_box,
)

GEOM_PATH = ROOT / "data" / "provinces_world_accurate" / "provinces_geometry.json"
BASE_PATH = ROOT / "data" / "provinces_world_accurate" / "provinces_base.json"


class Track1MedBalkansTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        with open(GEOM_PATH, "r", encoding="utf-8") as f:
            gd = json.load(f)
        cls.provs = gd["provinces"] if isinstance(gd, dict) and "provinces" in gd else gd
        cls.by_id = {int(p["id"]): p for p in cls.provs}
        with open(BASE_PATH, "r", encoding="utf-8") as f:
            bd = json.load(f)
        blist = bd["provinces"] if isinstance(bd, dict) and "provinces" in bd else bd
        cls.base_by_id = {int(p["id"]): p for p in blist}

    def test_province_count_and_validity(self):
        self.assertEqual(len(self.provs), 3596)
        invalid = sum(1 for p in self.provs if not Polygon(p["points"]).is_valid)
        self.assertLessEqual(invalid, 57)

    def test_strait_of_bonifacio_channel(self):
        ia = inflate_poly(self.by_id[710801]["points"])
        ib = inflate_poly(self.by_id[710917]["points"])
        self.assertEqual(ia.intersection(ib).area, 0.0)
        dist_world = ia.distance(ib) * THEATER_SCALE
        self.assertGreaterEqual(dist_world, 5.5)
        self.assertLessEqual(dist_world, 10.0)
        self.assertTrue(Polygon(self.by_id[710801]["points"]).is_valid)
        self.assertTrue(Polygon(self.by_id[710917]["points"]).is_valid)

    def test_dardanelles_channel(self):
        ia = inflate_poly(self.by_id[711255]["points"])
        ib = inflate_poly(self.by_id[711259]["points"])
        self.assertEqual(ia.intersection(ib).area, 0.0)
        dist_world = ia.distance(ib) * THEATER_SCALE
        self.assertGreaterEqual(dist_world, 5.0)
        self.assertLessEqual(dist_world, 10.0)
        self.assertTrue(Polygon(self.by_id[711255]["points"]).is_valid)
        self.assertTrue(Polygon(self.by_id[711259]["points"]).is_valid)

    def test_bosnia_interior_hole_closed(self):
        yug_polys = [Polygon(self.by_id[pid]["points"]) for pid in YUG_BORDER_IDS]
        for pid, poly in zip(YUG_BORDER_IDS, yug_polys):
            self.assertTrue(poly.is_valid, f"YUG province {pid} must be valid")
        y13_u = unary_union([p.buffer(0) for p in yug_polys]).buffer(0)
        roi = sh_box(4420.0, 1085.0, 4580.0, 1225.0)
        bosnia_roi = sh_box(4448.0, 1106.0, 4544.0, 1196.0)
        ne_land = load_ne_land_in_box(roi)
        all_land = []
        for pid, pr in self.by_id.items():
            b = self.base_by_id.get(pid, {})
            if b.get("is_sea") or b.get("terrain") == "ocean" or pid >= 950000:
                continue
            pp = Polygon(pr["points"]).buffer(0)
            if pp.intersects(roi):
                all_land.append(pp)
        all_land_u = unary_union(all_land).buffer(0)
        void = y13_u.convex_hull.difference(all_land_u).intersection(ne_land).intersection(bosnia_roi).buffer(0)
        self.assertLess(void.area, 25.0)


if __name__ == "__main__":
    unittest.main()
