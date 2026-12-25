#!/usr/bin/env python3
"""T1-1: 1936 starting ports and airfields data integrity (pure, no Godot)."""
from __future__ import annotations

import hashlib
import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from t11_starting_ports_airfields_product import (  # noqa: E402
    AIRFIELD_LEVEL_MAX,
    ECON_PATH,
    FAC1A_AIRFIELD_PIDS,
    LOADER_GD,
    MAJOR_TAGS,
    PORT_LEVEL_MAX,
    SEED_ROWS,
    build_t11_starting_ports_airfields_product,
    is_port_coastal_allowed,
    load_adjacency,
    load_owners,
    sea_and_lake_ids,
    validate_seeded_layer,
)

TUTORIAL = ROOT / "data" / "tutorial" / "first_session_1936.json"
TUTORIAL_MD5 = "1435ed36498cb4fb41dcca67043e124a"
MAP_RENDERER = ROOT / "scripts" / "map" / "MapRenderer.gd"
PROJECT_SITES = ROOT / "data" / "provinces_world_accurate" / "project_sites.json"


def _md5(path: Path) -> str:
    return hashlib.md5(path.read_bytes()).hexdigest()


class TestT11StartingPortsAirfields(unittest.TestCase):
    def test_tutorial_json_byte_identical_md5(self) -> None:
        self.assertTrue(TUTORIAL.is_file(), TUTORIAL)
        self.assertEqual(_md5(TUTORIAL), TUTORIAL_MD5)

    def test_seed_catalog_ids_exist_and_levels_in_cap(self) -> None:
        econ = json.loads(ECON_PATH.read_text(encoding="utf-8"))
        provs = econ.get("provinces", {})
        self.assertIsInstance(provs, dict)
        geo = json.loads(
            (ROOT / "data" / "provinces_world_accurate" / "provinces_geometry.json").read_text(
                encoding="utf-8"
            )
        )
        geo_ids = {int(p["id"]) for p in geo.get("provinces", []) if isinstance(p, dict) and "id" in p}
        seen: set[int] = set()
        for pid, _name, _owner, port, air in SEED_ROWS:
            self.assertIn(str(pid), provs, "economy missing pid %d" % pid)
            self.assertIn(pid, geo_ids, "geometry missing pid %d" % pid)
            self.assertGreaterEqual(int(port), 0)
            self.assertLessEqual(int(port), PORT_LEVEL_MAX)
            self.assertGreaterEqual(int(air), 0)
            self.assertLessEqual(int(air), AIRFIELD_LEVEL_MAX)
            if int(port) > 0:
                self.assertNotIn(pid, FAC1A_AIRFIELD_PIDS)
            seen.add(int(pid))
        self.assertGreaterEqual(len(seen), 60)

    def test_seeded_layer_integrity(self) -> None:
        report = validate_seeded_layer()
        self.assertTrue(report.get("ok"), report.get("reasons"))
        counts = report.get("counts") or {}
        self.assertGreater(int(counts.get("port_n") or 0), 0)
        self.assertGreater(int(counts.get("airfield_n") or 0), 0)
        self.assertEqual(report.get("landlocked") or [], [])
        owners_sample = report.get("owners_sample") or {}
        air_sample = report.get("air_sample") or {}
        for tag in MAJOR_TAGS:
            self.assertGreater(int(owners_sample.get(tag, 0)), 0, "ports %s" % tag)
            self.assertGreater(int(air_sample.get(tag, 0)), 0, "airfields %s" % tag)

    def test_zero_landlocked_ports(self) -> None:
        econ = json.loads(ECON_PATH.read_text(encoding="utf-8"))
        provs = econ.get("provinces", {})
        adj = load_adjacency()
        sea_ids, _lakes = sea_and_lake_ids()
        landlocked = []
        for k, row in provs.items():
            if not str(k).isdigit() or not isinstance(row, dict):
                continue
            pl = int(row.get("port_level", row.get("ports", 0)) or 0)
            if pl <= 0:
                continue
            pid = int(k)
            if not is_port_coastal_allowed(pid, adj, sea_ids):
                landlocked.append(pid)
        self.assertEqual(landlocked, [])

    def test_fac1a_project_sites_still_exactly_four(self) -> None:
        data = json.loads(PROJECT_SITES.read_text(encoding="utf-8"))
        sites = data.get("sites", [])
        air = [
            s
            for s in sites
            if str(s.get("project_type", s.get("site_id", ""))).lower().startswith("airfield")
        ]
        self.assertEqual(len(air), 4)
        got = {int(s["province_id"]) for s in air}
        self.assertEqual(got, set(FAC1A_AIRFIELD_PIDS))

    def test_loader_applies_economy_port_airfield(self) -> None:
        src = LOADER_GD.read_text(encoding="utf-8")
        self.assertIn("func _apply_economy_facilities_to_province", src)
        self.assertIn("port_level", src)
        self.assertIn("airfield_level", src)
        self.assertIn("port_tier_2", src)
        self.assertIn("airfield_tier_", src)

    def test_product_ok(self) -> None:
        product = build_t11_starting_ports_airfields_product(write=False)
        self.assertTrue(product.get("ok"), product)

    def test_map_renderer_untouched_marker(self) -> None:
        self.assertTrue(MAP_RENDERER.is_file())
        src = MAP_RENDERER.read_text(encoding="utf-8")
        self.assertNotIn("_apply_economy_facilities_to_province", src)


if __name__ == "__main__":
    unittest.main()
