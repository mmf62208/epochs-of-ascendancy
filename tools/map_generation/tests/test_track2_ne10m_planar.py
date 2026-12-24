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



MCC_PATH = ROOT / "scripts" / "map" / "MapCanvasConfig.gd"
EUROPE_FRA_ITA_IDS = {
    710790, 710793, 710794, 710795, 710796, 710797,
    710859, 710864, 710867, 710868, 710869,
}


def _mcc_island_signatures():
    """Parse the small-true-island signature table straight from MapCanvasConfig.gd."""
    import re

    src = MCC_PATH.read_text(encoding="utf-8")
    blk = src.split("const SMALL_TRUE_ISLAND_SIGNATURES: Array[Vector3] = [", 1)[1].split("]", 1)[0]
    sigs = [tuple(float(v) for v in m) for m in re.findall(r"Vector3\(([-\d.]+), ([-\d.]+), ([-\d.]+)\)", blk)]
    tol = float(re.search(r"SMALL_TRUE_ISLAND_SIGNATURE_TOLERANCE: float = ([\d.]+)", src).group(1))
    gate = "if not is_small_true_island(pts):" in src
    return sigs, tol, gate


def _metrics(pts):
    n = len(pts)
    ext = max(max(p[0] for p in pts) - min(p[0] for p in pts), max(p[1] for p in pts) - min(p[1] for p in pts))
    a = cx = cy = 0.0
    for i in range(n):
        j = (i + 1) % n
        cr = pts[i][0] * pts[j][1] - pts[j][0] * pts[i][1]
        a += cr
        cx += (pts[i][0] + pts[j][0]) * cr
        cy += (pts[i][1] + pts[j][1]) * cr
    area = abs(a) * 0.5
    c = (sum(p[0] for p in pts) / n, sum(p[1] for p in pts) / n) if abs(a) < 1e-9 else (cx / (3.0 * a), cy / (3.0 * a))
    return n, ext, area, c



    def test_stage8_regional_ne10m_coverage_and_kharkiv_probe(self) -> None:
        from rebuild_track2_ne10m_planar import KHARKIV_ID, KHARKIV_PROBE, STAGE8_REGIONS

        # Kharkiv 906002 probe (headless_b4_dark_gaps1 sov_38e_45n)
        pt = Point(*KHARKIV_PROBE)
        self.assertTrue(self.polys[KHARKIV_ID].contains(pt))
        self.assertFalse(self.polys[906102].contains(pt))

        # 0 duplicate consecutive vertices worldwide
        dup = 0
        for p in self.provs:
            pts = p["points"]
            for i in range(len(pts)):
                a, b = pts[i], pts[(i + 1) % len(pts)]
                if a[0] == b[0] and a[1] == b[1]:
                    dup += 1
        self.assertEqual(dup, 0)

        # Regional NE10m uncovered land thresholds (Fix Round 1)
        if not DEFAULT_BOX_NE_LAND.is_file():
            self.skipTest("NE10m GeoJSON not available on this host")
        ne_polys, ne_tree = load_ne_land_canvas(DEFAULT_BOX_NE_LAND)
        l_polys = [self.polys[pid] for pid in self.land_ids]
        l_tree = STRtree(l_polys)
        max_unc_pct = {
            "india_south": 1.0,
            "siam_indochina": 2.5,
            "korea": 3.0,
            "caribbean": 5.0,
            "central_am": 1.5,
            "arabia_yemen": 1.0,
            "nw_africa": 1.0,
        }
        for rname, bx in STAGE8_REGIONS:
            w = sh_box(*bx)
            ne_r = unary_union([ne_polys[int(i)].intersection(w) for i in ne_tree.query(w)])
            land_r = unary_union([l_polys[int(i)].intersection(w) for i in l_tree.query(w)])
            unc_pct = 100.0 * ne_r.difference(land_r).area / max(ne_r.area, 1.0)
            self.assertLessEqual(
                unc_pct,
                max_unc_pct[rname],
                f"Region {rname} uncovered NE10m land {unc_pct:.2f}% > {max_unc_pct[rname]}%",
            )


class Track2IslandOnlyInflationTest(unittest.TestCase):
    """Mirror of MapCanvasConfig.island_inflation_factor() scoped to small true islands."""

    @classmethod
    def setUpClass(cls) -> None:
        cls.geom = {
            int(p["id"]): p["points"]
            for p in json.loads(GEOM_PATH.read_text(encoding="utf-8"))["provinces"]
        }
        cls.base = {
            int(p["id"]): p for p in json.loads(BASE_PATH.read_text(encoding="utf-8"))["provinces"]
        }
        cls.own = json.loads((BOARD / "province_ownership_1936.json").read_text(encoding="utf-8"))["owners"]
        cls.sigs, cls.tol, cls.gate = _mcc_island_signatures()

    def is_small_island(self, pts) -> bool:
        n, _, _, c = _metrics(pts)
        return any(s[0] == n and abs(c[0] - s[1]) <= self.tol and abs(c[1] - s[2]) <= self.tol for s in self.sigs)

    def factor(self, pts) -> float:
        if len(pts) < 3 or not self.is_small_island(pts):
            return 1.0
        _, ext, area, _ = _metrics(pts)
        if ext <= 22.0 or area <= 90.0:
            return 1.55
        if ext <= 45.0 or area <= 280.0:
            return 1.4
        return 1.0

    def rendered(self, pid) -> Polygon:
        pts = self.geom[pid]
        f = self.factor(pts)
        if f <= 1.001:
            return Polygon(pts)
        _, _, _, c = _metrics(pts)
        return Polygon([[c[0] + (x - c[0]) * f, c[1] + (y - c[1]) * f] for x, y in pts])

    def test_signature_table_parsed_and_gated(self) -> None:
        self.assertTrue(self.gate, "island_inflation_factor() must early-out for non-islands")
        self.assertGreaterEqual(len(self.sigs), 140)
        matched = [pid for pid, pts in self.geom.items() if self.is_small_island(pts)]
        self.assertEqual(len(matched), len(self.sigs), "every signature must match exactly one province")
        for pid in matched:
            self.assertEqual(self.base[pid].get("domain"), "land")

    def test_small_true_islands_keep_inflation(self) -> None:
        for pid, want in [
            (710993, 1.55),  # Malta
            (710994, 1.55),  # Gozo
            (710145, 1.4),   # Cyprus
            (902130, 1.4),   # Northern Cyprus
            (710668, 1.4),   # Mallorca
            (710669, 1.55),  # Menorca
            (710667, 1.55),  # Eivissa y Formentera
            (710687, 1.55),  # Tenerife
            (710683, 1.55),  # Gran Canaria
            (710588, 1.55),  # Cyclades
            (710587, 1.55),  # Dodecanese
        ]:
            self.assertAlmostEqual(self.factor(self.geom[pid]), want, places=3, msg=f"{pid}")

    def test_large_islands_and_continental_provinces_not_inflated(self) -> None:
        for pid in [
            710910, 710908,  # Sicily (Messina, Trapani)
            710917,          # Sardinia (Sassari)
            710801, 710802,  # Corsica
            710589, 710592,  # Crete
            710907,          # Reggio di Calabria (mainland)
            711255, 711259,  # Dardanelles (mainland)
            710796, 710793, 710797, 710859, 710864, 710867,  # FRA-ITA Alpine border
        ]:
            self.assertEqual(self.factor(self.geom[pid]), 1.0, f"{pid} {self.base[pid].get('name')}")

    def test_zero_render_time_fra_ita_overlaps(self) -> None:
        land = [pid for pid in self.geom if self.base.get(pid, {}).get("domain") == "land"]
        rendered = {pid: self.rendered(pid) for pid in land}
        ids = sorted(rendered)
        tree = STRtree([rendered[pid] for pid in ids])
        fra_ita = []
        non_island_pairs = []
        for i, pid in enumerate(ids):
            for j in tree.query(rendered[pid]):
                j = int(j)
                if j <= i:
                    continue
                q = ids[j]
                if not rendered[pid].intersects(rendered[q]):
                    continue
                a = rendered[pid].intersection(rendered[q]).area
                if a <= 0.01:
                    continue
                if {self.own.get(str(pid)), self.own.get(str(q))} == {"FRA", "ITA"}:
                    fra_ita.append((pid, q, round(a, 2)))
                if not (self.is_small_island(self.geom[pid]) or self.is_small_island(self.geom[q])):
                    non_island_pairs.append((pid, q, round(a, 2)))
        self.assertEqual(fra_ita, [], f"render-time FRA-ITA overlaps: {fra_ita}")
        self.assertEqual(non_island_pairs, [], f"render-time overlaps outside small islands: {non_island_pairs[:10]}")

    def test_straits_open_under_island_only_inflation(self) -> None:
        for a, c, scale, lo in [
            (710907, 710910, 1.0, 3.5),
            (710801, 710917, THEATER_SCALE, 5.5),
            (711255, 711259, THEATER_SCALE, 5.0),
        ]:
            pa, pc = self.rendered(a), self.rendered(c)
            self.assertEqual(pa.intersection(pc).area, 0.0)
            self.assertGreaterEqual(pa.distance(pc) * scale, lo)


# Interior probe points (canvas x, y, gap area u^2) of the 32 NE10m land pieces
# > 150 u^2 that the input board covered but the belt-limited Track 2 rebuild
# left uncovered (Siberia/Krasnoyarsk, Mongolia/north China, Libya,
# Mali/Sahara, India, Hunan/Hubei, Arctic islands, ...). The stage 7 global
# uncovered-land fill must keep every one of them inside a land province.
GLOBAL_FILL_GAP_PROBES = (
    (6285.02, 287.45, 138038),
    (6616.93, 993.69, 89284),
    (4475.15, 1617.11, 23679),
    (4013.52, 1999.75, 19040),
    (5887.91, 1833.9, 11650),
    (5689.21, 350.09, 10167),
    (6600.51, 1594.2, 8340),
    (4612.19, 1818.73, 7959),
    (5309.69, 324.92, 5641),
    (4434.49, 1828.57, 4227),
    (4268.77, 1974.57, 2670),
    (5714.73, 1805.38, 2551),
    (4744.09, 1785.14, 2476),
    (6784.66, 1631.03, 1110),
    (5503.14, 394.39, 995),
    (5213.96, 408.83, 747),
    (6146.38, 1788.77, 650),
    (5443.87, 380.71, 531),
    (6574.64, 1594.5, 522),
    (6207.21, 1788.1, 505),
    (5094.06, 1788.11, 457),
    (6541.47, 1790.12, 441),
    (6656.23, 255.72, 366),
    (3727.43, 1966.85, 363),
    (6598.9, 653.5, 313),
    (6330.85, 1789.55, 280),
    (6048.21, 1598.84, 276),
    (2908.19, 430.13, 276),
    (6610.02, 269.49, 264),
    (6399.79, 1782.1, 232),
    (2461.06, 3869.76, 175),
    (2858.15, 2358.47, 172),
)


class Track2GlobalUncoveredLandFillTest(unittest.TestCase):
    """Regression guard: large NE10m land holes reopened by a rebuild stay closed."""

    def test_large_uncovered_ne10m_land_gaps_are_filled(self) -> None:
        from shapely import make_valid

        geom = json.loads(GEOM_PATH.read_text(encoding="utf-8"))
        base = {
            int(p["id"]): p for p in json.loads(BASE_PATH.read_text(encoding="utf-8"))["provinces"]
        }
        land = []
        for p in geom["provinces"]:
            pid = int(p["id"])
            b = base.get(pid, {})
            is_sea = bool(
                b.get("is_sea") or b.get("domain") == "sea" or b.get("terrain") == "ocean" or pid >= 950000
            )
            if not is_sea and len(p["points"]) >= 3:
                land.append(make_valid(Polygon(p["points"])))
        tree = STRtree(land)
        self.assertEqual(len(GLOBAL_FILL_GAP_PROBES), 32)
        missing = []
        for x, y, area in GLOBAL_FILL_GAP_PROBES:
            pt = Point(x, y)
            if not any(land[int(j)].covers(pt) for j in tree.query(pt)):
                missing.append((x, y, area))
        self.assertEqual(missing, [], f"large NE10m land gaps uncovered again: {missing}")



class Track2FixRound2GlobalCoverageAndSimplicityTest(unittest.TestCase):
    """Fix Round 2 regression guards: global coverage, Cuba/Hispaniola NE10m clip, and strict simplicity."""

    def test_all_3596_rings_strictly_simple_no_duplicate_vertices(self) -> None:
        from shapely.geometry import LineString

        geom = json.loads(GEOM_PATH.read_text(encoding="utf-8"))
        self.assertEqual(len(geom["provinces"]), 3596)
        non_simple = []
        dup_verts = []
        for p in geom["provinces"]:
            pid = int(p["id"])
            pts = p["points"]
            if len(pts) >= 2 and pts[0] == pts[-1]:
                pts = pts[:-1]
            seen = set()
            for pt in pts:
                k = (round(float(pt[0]), 4), round(float(pt[1]), 4))
                if k in seen:
                    dup_verts.append(pid)
                    break
                seen.add(k)
            if not LineString(pts + [pts[0]]).is_simple:
                non_simple.append(pid)
        self.assertEqual(dup_verts, [], f"duplicate vertices found: {dup_verts[:10]}")
        self.assertEqual(non_simple, [], f"non-simple rings found: {non_simple[:10]}")

    def test_fix2_regions_and_cuba_hispaniola_coverage(self) -> None:
        from shapely import make_valid
        from shapely.geometry import box as sh_box
        from shapely.ops import unary_union
        from ne_full_geometry_align import DEFAULT_NE_LAND, lonlat_to_canvas
        from rebuild_track2_ne10m_planar import DEFAULT_BOX_NE_LAND, load_ne_land_canvas

        ne_path = DEFAULT_BOX_NE_LAND if DEFAULT_BOX_NE_LAND.is_file() else DEFAULT_NE_LAND
        if not ne_path.is_file():
            self.skipTest(f"NE10m land GeoJSON not found: {ne_path}")
        ne_polys, ne_tree = load_ne_land_canvas(ne_path)
        geom = json.loads(GEOM_PATH.read_text(encoding="utf-8"))
        base = {int(p["id"]): p for p in json.loads(BASE_PATH.read_text(encoding="utf-8"))["provinces"]}
        by_id = {int(p["id"]): make_valid(Polygon(p["points"])) for p in geom["provinces"]}
        land_polys = [
            by_id[pid]
            for pid in by_id
            if not (base[pid].get("is_sea") or base[pid].get("domain") in ("sea", "ocean", "lake", "strait") or pid >= 950000)
        ]
        land_tree = STRtree(land_polys)
        inland_water = unary_union([by_id[pid] for pid in range(950333, 950340) if pid in by_id])

        def ll_box(lon0: float, lat0: float, lon1: float, lat1: float):
            x0, y1 = lonlat_to_canvas(lon0, lat0)
            x1, y0 = lonlat_to_canvas(lon1, lat1)
            return sh_box(min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1))

        # Cuba & Hispaniola must sit >=95% on NE10m land (no blocky ocean trapezoids)
        for pid in (904488, 904487, 904482, 905419, 905415, 905412, 904899, 904898, 904907):
            p = by_id[pid]
            ne_local = unary_union([ne_polys[int(i)] for i in ne_tree.query(p)])
            frac = p.intersection(ne_local).area / max(p.area, 1e-6)
            self.assertGreaterEqual(frac, 0.95, f"Caribbean pid {pid} has ocean overhang: on_land={frac:.3f}")

        # Fix Round 2 target regions uncovered NE10m % must stay low
        checks = [
            ("north_china_manchuria_bohai", ll_box(105, 32, 136, 54), 1.0),
            ("mexico", ll_box(-118, 14, -86, 33), 1.0),
            ("northern_brazil", ll_box(-74, -15, -34, 6), 1.0),
            ("south_america", ll_box(-82, -56, -34, 13), 1.5),
            ("east_horn_south_africa", ll_box(10, -36, 52, 23), 1.0),
            ("australia_nz", ll_box(112, -48, 180, -9), 1.5),
        ]
        for rname, w, max_pct in checks:
            ne_r = unary_union([make_valid(ne_polys[int(i)].intersection(w)) for i in ne_tree.query(w)])
            if ne_r.intersects(inland_water):
                ne_r = make_valid(ne_r.difference(inland_water))
            land_r = unary_union([make_valid(land_polys[int(i)].intersection(w)) for i in land_tree.query(w)])
            pct = 100.0 * make_valid(ne_r.difference(land_r)).area / max(ne_r.area, 1.0)
            self.assertLessEqual(pct, max_pct, f"{rname} uncovered NE10m land {pct:.2f}% > {max_pct}%")


if __name__ == "__main__":
    unittest.main()


class CaribbeanCubaHispaniolaSeamsTest(unittest.TestCase):
    """SE-46: Cuba and Hispaniola mainland provinces tile their NE10m island with no ocean seams."""

    ISLANDS = {
        "cuba": ([904488, 904487, 904482], (-85.5, 19.4, -73.8, 23.6)),
        "hispaniola": ([905419, 905415, 905412, 904899, 904898, 904907], (-74.8, 17.4, -68.0, 20.2)),
    }
    # Border pairs that showed hairline ocean seams in the live gate on c7b0c901.
    SEAM_PAIRS = [
        (904488, 904487),  # Pinar del Rio | Cienfuegos
        (904487, 904482),  # Cienfuegos | Granma
        (905415, 904899),  # Artibonite | Santiago (Haiti | DR)
        (905412, 904899),  # Ouest | Santiago (Haiti | DR)
        (905412, 904898),  # Ouest | Azua (Haiti | DR)
    ]

    @classmethod
    def setUpClass(cls) -> None:
        from shapely import make_valid
        from ne_full_geometry_align import DEFAULT_NE_LAND
        from rebuild_track2_ne10m_planar import DEFAULT_BOX_NE_LAND, load_ne_land_canvas

        ne_path = DEFAULT_BOX_NE_LAND if DEFAULT_BOX_NE_LAND.is_file() else DEFAULT_NE_LAND
        if not ne_path.is_file():
            raise unittest.SkipTest(f"NE10m land GeoJSON not found: {ne_path}")
        cls.ne_polys, cls.ne_tree = load_ne_land_canvas(ne_path)
        geom = json.loads(GEOM_PATH.read_text(encoding="utf-8"))
        cls.by_id = {int(p["id"]): p for p in geom["provinces"]}
        cls.polys = {pid: make_valid(Polygon(p["points"])) for pid, p in cls.by_id.items()}
        cls.make_valid = staticmethod(make_valid)

    def _mainland(self, ll):
        from rebuild_track2_ne10m_planar import _ll_box_canvas, extract_polygons

        w = sh_box(*_ll_box_canvas(*ll))
        ne_sub = unary_union(
            [self.make_valid(self.ne_polys[int(i)].intersection(w)) for i in self.ne_tree.query(w)]
        )
        return max(extract_polygons(ne_sub), key=lambda p: p.area)

    def test_islands_form_single_contiguous_union(self) -> None:
        from rebuild_track2_ne10m_planar import extract_polygons

        for name, (pids, _ll) in self.ISLANDS.items():
            u = unary_union([self.polys[pid] for pid in pids])
            pieces = extract_polygons(u)
            self.assertEqual(len(pieces), 1, f"{name} provinces are split into {len(pieces)} pieces")

    def test_shared_borders_have_no_interior_seam_gap(self) -> None:
        for a, b in self.SEAM_PAIRS:
            pa, pb = self.polys[a], self.polys[b]
            self.assertLessEqual(pa.distance(pb), 1e-9, f"{a}|{b} are not touching")
            shared = pa.boundary.intersection(pb.boundary)
            self.assertGreater(shared.length, 1.0, f"{a}|{b} share only {shared.length:.3f} of border")

    def test_mainland_coverage_above_98pct_and_no_overlaps(self) -> None:
        for name, (pids, ll) in self.ISLANDS.items():
            main = self._mainland(ll)
            u = unary_union([self.polys[pid] for pid in pids])
            cov = u.intersection(main).area / main.area
            self.assertGreater(cov, 0.98, f"{name} NE10m mainland coverage {cov:.4f} <= 0.98")
            for pid in pids:
                on_land = self.polys[pid].intersection(main).area / self.polys[pid].area
                self.assertGreaterEqual(on_land, 0.99, f"{name} pid {pid} spills into ocean: {on_land:.4f}")
            for i, a in enumerate(pids):
                for b in pids[i + 1 :]:
                    ov = self.polys[a].intersection(self.polys[b]).area
                    self.assertLessEqual(ov, 0.01, f"{name} overlap {a}|{b} = {ov:.4f}")

    def test_no_hairline_keyhole_slits_inside_provinces(self) -> None:
        """Flag hairline water gaps only: a ring vertex closer than 0.06 u to a
        non-adjacent edge of the same ring, where the gap between them is open
        water (outside the province and outside every other province of the same
        island).

        Two look-alikes are deliberately NOT flagged:
        - a narrow NE10m land neck, e.g. the neck of the Hicacos peninsula
          (Varadero) on Cuba's north coast in 904487 near (-81.23, 23.17): the
          midpoint between the vertex and the nearby edge is inside the province;
        - a vertex sitting on a shared border with a neighbouring province of the
          same island (e.g. 904898 next to 905412): the midpoint is inside the
          neighbour.
        The previous vertex-to-edge-only check false-positived on the Hicacos neck.
        """
        from shapely.geometry import LineString, Point
        from shapely.ops import nearest_points

        for _name, (pids, _ll) in self.ISLANDS.items():
            island = {pid: self.make_valid(Polygon(self.by_id[pid]["points"])) for pid in pids}
            for pid in pids:
                pts = [tuple(p) for p in self.by_id[pid]["points"]]
                if pts[0] == pts[-1]:
                    pts = pts[:-1]
                n = len(pts)
                poly = island[pid]
                edges = [LineString([pts[j], pts[(j + 1) % n]]) for j in range(n)]
                slit_vertices = []
                for i in range(n):
                    pi = Point(pts[i])
                    for j in range(n):
                        if min((i - j) % n, (j - i) % n) <= 1:
                            continue
                        if min((i - j - 1) % n, (j + 1 - i) % n) <= 1:
                            continue
                        if pi.distance(edges[j]) >= 0.06:
                            continue
                        q = nearest_points(pi, edges[j])[1]
                        mid = Point((pi.x + q.x) / 2.0, (pi.y + q.y) / 2.0)
                        if poly.contains(mid):
                            continue  # narrow land neck, real coastline
                        if any(island[o].covers(mid) for o in pids if o != pid):
                            continue  # shared border with an island neighbour
                        slit_vertices.append(i)
                        break
                self.assertEqual(slit_vertices, [], f"pid {pid} has hairline slit vertices {slit_vertices[:5]}")
