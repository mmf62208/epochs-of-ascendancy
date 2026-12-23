#!/usr/bin/env python3
"""Unit tests for Track 2 global NE10m clean planar partition rebuild."""
from __future__ import annotations

import hashlib
import json
import sys
import unittest
from pathlib import Path

from shapely.geometry import Point, Polygon, box as sh_box
from shapely.ops import unary_union
from shapely.strtree import STRtree

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "scripts"))
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from ne_full_geometry_align import lonlat_to_canvas  # noqa: E402
from rebuild_track2_ne10m_planar import (  # noqa: E402
    DEFAULT_BOX_NE_LAND,
    THEATER_SCALE,
    YUG_BORDER_IDS,
    inflate_poly,
    load_ne_land_canvas,
    ne_land_in_box,
)

BOARD = ROOT / "data" / "provinces_world_accurate"
GEOM_PATH = BOARD / "provinces_geometry.json"
BASE_PATH = BOARD / "provinces_base.json"
OWN_PATH = BOARD / "province_ownership_1936.json"
GUIDE_PATH = ROOT / "data" / "tutorial" / "first_session_1936.json"
EXPECTED_GUIDE_MD5 = "1435ed36498cb4fb41dcca67043e124a"


class Track2Ne10mPlanarTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.geom_doc = json.loads(GEOM_PATH.read_text(encoding="utf-8"))
        cls.provs = cls.geom_doc["provinces"]
        cls.by_id = {int(p["id"]): p for p in cls.provs}
        cls.base_by_id = {
            int(p["id"]): p for p in json.loads(BASE_PATH.read_text(encoding="utf-8"))["provinces"]
        }
        cls.own = json.loads(OWN_PATH.read_text(encoding="utf-8"))["owners"]
        cls.land_ids = []
        cls.sea_ids = []
        cls.polys = {}
        for p in cls.provs:
            pid = int(p["id"])
            b = cls.base_by_id.get(pid, {})
            is_sea = bool(
                b.get("is_sea") or b.get("domain") == "sea" or b.get("terrain") == "ocean" or pid >= 950000
            )
            if is_sea:
                cls.sea_ids.append(pid)
            else:
                cls.land_ids.append(pid)
            cls.polys[pid] = Polygon(p["points"])

    def test_exact_province_ids_and_guide_md5(self) -> None:
        self.assertEqual(len(self.provs), 3596)
        self.assertEqual(set(self.by_id.keys()), set(self.base_by_id.keys()))
        self.assertEqual(len(self.land_ids), 3256)
        self.assertEqual(len(self.sea_ids), 340)
        self.assertEqual(hashlib.md5(GUIDE_PATH.read_bytes()).hexdigest(), EXPECTED_GUIDE_MD5)

    def test_zero_invalid_polygons_worldwide(self) -> None:
        invalid = [pid for pid, poly in self.polys.items() if not poly.is_valid or poly.area <= 0.01]
        self.assertEqual(invalid, [], f"Found invalid/degenerate polygons: {invalid[:10]}")

    def test_zero_global_land_pairwise_overlaps(self) -> None:
        l_polys = [self.polys[pid] for pid in self.land_ids]
        tree = STRtree(l_polys)
        overlaps = []
        for i, pid_a in enumerate(self.land_ids):
            pa = l_polys[i]
            for j in tree.query(pa):
                if j <= i:
                    continue
                pb = l_polys[j]
                if pa.intersects(pb):
                    ia = pa.intersection(pb).area
                    if ia > 0.01:
                        overlaps.append((pid_a, self.land_ids[j], round(ia, 4)))
        self.assertEqual(overlaps, [], f"Found {len(overlaps)} pairwise overlaps > 0.01 u^2: {overlaps[:10]}")

    def test_preserve_track1_and_prc_straits_and_bosnia(self) -> None:
        # Strait of Messina
        m_a = inflate_poly(self.by_id[710907]["points"])
        m_b = inflate_poly(self.by_id[710910]["points"])
        self.assertEqual(m_a.intersection(m_b).area, 0.0)
        self.assertGreaterEqual(m_a.distance(m_b), 3.5)

        # Strait of Bonifacio
        b_a = inflate_poly(self.by_id[710801]["points"])
        b_b = inflate_poly(self.by_id[710917]["points"])
        self.assertEqual(b_a.intersection(b_b).area, 0.0)
        b_w = b_a.distance(b_b) * THEATER_SCALE
        self.assertGreaterEqual(b_w, 5.5)
        self.assertLessEqual(b_w, 10.0)

        # Dardanelles
        d_a = inflate_poly(self.by_id[711255]["points"])
        d_b = inflate_poly(self.by_id[711259]["points"])
        self.assertEqual(d_a.intersection(d_b).area, 0.0)
        d_w = d_a.distance(d_b) * THEATER_SCALE
        self.assertGreaterEqual(d_w, 5.0)
        self.assertLessEqual(d_w, 10.0)

        # Bosnia interior closed
        for pid in YUG_BORDER_IDS:
            self.assertTrue(self.polys[pid].is_valid, f"YUG province {pid} invalid")

    def test_902521_detached_xinjiang_shard_removed(self) -> None:
        p9 = self.polys[902521]
        self.assertTrue(p9.is_valid)
        # Must reside in Manchuria/NE China (x >= 6700), not stretched to Xinjiang (x ~ 6053)
        self.assertGreaterEqual(p9.bounds[0], 6700.0)

    def test_se41_regions_watertight_against_ne10m(self) -> None:
        if not DEFAULT_BOX_NE_LAND.is_file():
            self.skipTest("Box NE10m GeoJSON not present")
        ne_polys, ne_tree = load_ne_land_canvas(DEFAULT_BOX_NE_LAND)
        checks = [
            ("NW_Africa", (-18, 20, 12, 38), 0.015),
            ("USSR_West", (22, 43, 62, 68), 0.015),
            ("Caucasus", (38, 38, 51, 45), 0.015),
            ("Iran", (44, 24, 64, 40), 0.015),
            ("Afghanistan", (60, 29, 75, 39), 0.010),
            ("Central_Asia", (46, 35, 88, 56), 0.015),
            ("Xinjiang_CHN_West", (73, 27, 108, 49), 0.015),
        ]
        for name, (lon0, lat0, lon1, lat1), max_uncov_ratio in checks:
            x0, y0 = lonlat_to_canvas(lon0, lat1)
            x1, y1 = lonlat_to_canvas(lon1, lat0)
            roi = sh_box(x0, y0, x1, y1)
            ne_r = ne_land_in_box(roi, ne_polys, ne_tree)
            reg_u = unary_union(
                [self.polys[pid] for pid in self.land_ids if self.polys[pid].intersects(roi)]
            ).intersection(roi)
            uncov_ratio = ne_r.difference(reg_u).area / max(ne_r.area, 1.0)
            self.assertLessEqual(
                uncov_ratio,
                max_uncov_ratio,
                f"{name} uncovered ratio {uncov_ratio:.4f} exceeds {max_uncov_ratio}",
            )


if __name__ == "__main__":
    unittest.main()
