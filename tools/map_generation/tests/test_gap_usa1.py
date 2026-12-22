#!/usr/bin/env python3
"""GAP-USA-1: USA 1936 land rings are real admin outlines.

Fails while any in-scope USA 1936 land ring is still a 36/72-vertex
placeholder, other than the UNKNOWN list. Province ids stay the 3596
set. A province may lose more than AREA_LOSS_MAX of its a34d23a7 area
only when this slice re-ringed it or notched it. No new enclosed hole
over 250 px². Every UNKNOWN id has a reason. Every non-USA ring is
byte-identical to a34d23a7, except later-slice owners listed in
LATER_SLICE_EXEMPT_OWNERS (PER, applied after this base) and the rings
M1-B4-DARK-GAPS grew to fill enclosed dark gaps (B4_DARK_GAPS_FILL_IDS).

Runtime tests read base ring md5s and areas only from the committed
fixture tools/map_generation/tests/fixtures/gap_ring_base_hashes.json
(owned by test_gap_per1.py). They must not call git or subprocess.
"""
from __future__ import annotations

import hashlib
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from gap_usa1_product import (  # noqa: E402
    EXPECTED_RERINGS,
    HOLE_PX_MAX,
    META_RING,
    META_YIELD,
    OWNER,
    SCOPE_PLACEHOLDER_IDS,
    UNKNOWN_PLACEHOLDER_IDS,
    UNKNOWN_REASONS,
    area_change_ok,
    audit_rerings,
    ring_area,
    scope_placeholder_ids,
)
from gap_ussr_west2_product import is_placeholder_ring  # noqa: E402

BOARD = ROOT / "data" / "provinces_world_accurate"
BASE_COMMIT = "a34d23a76af751c1c72239bc680a780662998e26"
# PER rings were applied after a34d23a7 (MAP-2C-PER / #208). They are
# not this slice's work, and must not fail the USA non-slice assertions.
LATER_SLICE_EXEMPT_OWNERS = ("PER",)
FIXTURE_PATH = (
    Path(__file__).resolve().parent / "fixtures" / "gap_ring_base_hashes.json"
)
# M1-B4-DARK-GAPS (grok/m1-b4-dark-gaps) grew these 216 land rings on purpose to
# fill enclosed dark gaps on world_accurate, after this slice's base a34d23a7.
# Only points changed; ids, names, label anchors and meta are untouched. The
# area and ring-identity checks below skip exactly these ids, so any other
# non-USA ring change still fails.
B4_DARK_GAPS_FILL_IDS = frozenset({
    710845, 711149, 711150, 711160, 711162, 711252, 711253, 711333, 800075, 900229,
    900235, 900260, 900265, 900328, 902105, 902106, 902108, 902118, 902660, 902663,
    902676, 902719, 902885, 902889, 902890, 902901, 902921, 902936, 902966, 902979,
    903088, 903089, 903104, 903107, 903113, 903122, 903123, 903132, 903134, 903138,
    903155, 903166, 903190, 903245, 903255, 903361, 903415, 903417, 903433, 903491,
    903492, 903494, 903500, 903577, 903579, 903582, 903627, 903633, 903634, 903641,
    903687, 903690, 903691, 903700, 903708, 903722, 903751, 903763, 903770, 903792,
    903803, 903817, 903820, 903821, 903824, 903825, 903868, 903869, 903870, 903871,
    903876, 903877, 903882, 903883, 903885, 903886, 903887, 903892, 903898, 903901,
    903913, 904069, 904070, 904073, 904075, 904078, 904079, 904083, 904102, 904104,
    904106, 904108, 904111, 904112, 904124, 904127, 904130, 904173, 904205, 904206,
    904224, 904230, 904237, 904261, 904287, 904288, 904290, 904292, 904315, 904323,
    904430, 904460, 904461, 904728, 904748, 904762, 904764, 904768, 904769, 904770,
    904813, 904852, 904857, 904862, 904883, 904924, 904928, 905044, 905046, 905048,
    905079, 905083, 905085, 905111, 905115, 905163, 905164, 905167, 905172, 905241,
    905246, 905247, 905253, 905263, 905268, 905270, 905276, 905306, 905310, 905311,
    905319, 905349, 905351, 905352, 905456, 905457, 905472, 905489, 905491, 905495,
    905505, 905507, 905509, 905527, 905534, 905537, 905541, 905545, 905554, 905569,
    905581, 905582, 905585, 905587, 905596, 905598, 905599, 905609, 905610, 905618,
    905620, 905629, 905635, 905650, 905657, 905660, 905665, 905666, 905672, 905808,
    905810, 905811, 905822, 906000, 906002, 906003, 906007, 906008, 906100, 906101,
    906106, 906107, 906108, 906109, 906110, 906117,
})


def _load():
    geo = json.loads((BOARD / "provinces_geometry.json").read_text(encoding="utf-8"))
    base = json.loads((BOARD / "provinces_base.json").read_text(encoding="utf-8"))
    owners = json.loads((BOARD / "province_ownership_1936.json").read_text(encoding="utf-8"))["owners"]
    adj = json.loads((BOARD / "province_adjacency.json").read_text(encoding="utf-8"))["adjacency"]
    domains = {int(p["id"]): p.get("domain") for p in base["provinces"]}
    return geo, base, owners, adj, domains


def _points_md5(points) -> str:
    raw = json.dumps(points, separators=(",", ":"), ensure_ascii=True)
    return hashlib.md5(raw.encode("utf-8")).hexdigest()


def _fixture_base(sha: str):
    data = json.loads(FIXTURE_PATH.read_text(encoding="utf-8"))
    return data[sha]


class GapUsa1Test(unittest.TestCase):
    def test_only_listed_unknowns_stay_placeholders(self) -> None:
        geo, _base, owners, _adj, domains = _load()
        self.assertEqual(len(geo["provinces"]), 3596)
        self.assertEqual(len(SCOPE_PLACEHOLDER_IDS), 88)
        self.assertEqual(len(UNKNOWN_PLACEHOLDER_IDS), len(UNKNOWN_REASONS))
        self.assertEqual(EXPECTED_RERINGS, 88 - len(UNKNOWN_PLACEHOLDER_IDS))
        self.assertEqual(set(UNKNOWN_REASONS), set(UNKNOWN_PLACEHOLDER_IDS))
        for pid in UNKNOWN_PLACEHOLDER_IDS:
            self.assertTrue(str(UNKNOWN_REASONS.get(pid) or "").strip())
        remaining = scope_placeholder_ids(owners, geo["provinces"], domains)
        self.assertEqual(remaining, list(UNKNOWN_PLACEHOLDER_IDS))
        by_id = {int(g["id"]): g for g in geo["provinces"]}
        for pid in UNKNOWN_PLACEHOLDER_IDS:
            self.assertTrue(is_placeholder_ring(by_id[pid]["points"]))
            self.assertFalse((by_id[pid].get("meta") or {}).get(META_RING))
        for pid in SCOPE_PLACEHOLDER_IDS:
            if pid in UNKNOWN_PLACEHOLDER_IDS:
                continue
            g = by_id[pid]
            self.assertFalse(is_placeholder_ring(g["points"]), pid)
            self.assertTrue((g.get("meta") or {}).get(META_RING), pid)

    def test_province_ids_unchanged(self) -> None:
        geo, base, _owners, _adj, _domains = _load()
        geo_ids = [int(g["id"]) for g in geo["provinces"]]
        base_ids = [int(p["id"]) for p in base["provinces"]]
        self.assertEqual(len(geo_ids), 3596)
        self.assertEqual(len(base_ids), 3596)
        self.assertEqual(set(geo_ids), set(base_ids))
        self.assertEqual(len(set(geo_ids)), 3596)

    def test_area_loss_only_on_rerings_and_notches(self) -> None:
        geo, _base, owners, _adj, _domains = _load()
        fixture = _fixture_base(BASE_COMMIT)
        self.assertEqual(set(int(pid) for pid in fixture), {int(g["id"]) for g in geo["provinces"]})
        exempt = set(LATER_SLICE_EXEMPT_OWNERS)
        for g in geo["provinces"]:
            pid = int(g["id"])
            if owners.get(str(pid)) in exempt or pid in B4_DARK_GAPS_FILL_IDS:
                continue
            meta = g.get("meta") if isinstance(g.get("meta"), dict) else {}
            before = float(fixture[str(pid)]["area"])
            after = ring_area(g.get("points") or [])
            self.assertTrue(
                area_change_ok(before, after, meta),
                "%s before %.2f after %.2f ring=%s yield=%s" % (
                    pid, before, after, bool(meta.get(META_RING)), bool(meta.get(META_YIELD)),
                ),
            )
            if meta.get(META_YIELD):
                self.assertEqual(owners.get(str(pid)), OWNER, pid)
                self.assertGreater(after, 1.0, pid)

    def test_rerings_tile(self) -> None:
        geo, _base, _owners, adj, domains = _load()
        self.assertEqual(HOLE_PX_MAX, 250)
        problems = audit_rerings(geo["provinces"], domains, adj)
        self.assertEqual(problems, [])

    def test_non_usa_rings_match_base_commit(self) -> None:
        geo, _base, owners, _adj, _domains = _load()
        fixture = _fixture_base(BASE_COMMIT)
        self.assertEqual(set(int(pid) for pid in fixture), {int(g["id"]) for g in geo["provinces"]})
        exempt = set(LATER_SLICE_EXEMPT_OWNERS)
        for g in geo["provinces"]:
            pid = int(g["id"])
            if owners.get(str(pid)) == OWNER or owners.get(str(pid)) in exempt:
                continue
            if pid in B4_DARK_GAPS_FILL_IDS:
                continue
            self.assertEqual(_points_md5(g.get("points")), fixture[str(pid)]["md5"], pid)


if __name__ == "__main__":
    unittest.main()
