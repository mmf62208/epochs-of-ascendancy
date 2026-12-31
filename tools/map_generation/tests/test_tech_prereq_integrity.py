"""Every real technology tree must name only defined prerequisites.

Failure names the tree file, the node id, and the missing prerequisite id.
There is no allowlist. A temporary fixture proves the failure path and is removed.
"""
from __future__ import annotations

import json
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from tech_prereq_integrity import (  # noqa: E402
    AIRCRAFT_INDUSTRY_GRANT_TAGS,
    BLOCKED_TARGETS,
    STARTING_1936,
    TREES_DIR,
    VISIBLE_IN_1936,
    check_technology_trees,
    completed_ids,
    find_cycles,
    format_undefined,
    load_starting_1936,
    undefined_prerequisites,
    visible_in_year,
)


class TestTechPrereqIntegrity(unittest.TestCase):
    def test_real_trees_have_no_undefined_prerequisites_or_cycles(self) -> None:
        result = check_technology_trees(TREES_DIR)
        self.assertEqual(result["messages"], [], msg="\n".join(result["messages"]))
        self.assertTrue(result["ok"])
        self.assertGreater(len(result["nodes"]), 100)

    def test_formerly_blocked_techs_are_reachable(self) -> None:
        result = check_technology_trees(TREES_DIR)
        closure = result["closure"]
        missing = [tech_id for tech_id in BLOCKED_TARGETS if tech_id not in closure]
        self.assertEqual(missing, [], msg=f"not reachable: {missing}")
        nodes = result["nodes"]
        hidden = [
            tech_id
            for tech_id in VISIBLE_IN_1936
            if tech_id not in nodes or not visible_in_year(nodes[tech_id], 1936)
        ]
        self.assertEqual(hidden, [], msg=f"not visible in 1936: {hidden}")

    def test_original_prerequisite_edges_were_not_deleted(self) -> None:
        result = check_technology_trees(TREES_DIR)
        nodes = result["nodes"]

        def prereqs(tech_id: str) -> list:
            return [str(item) for item in (nodes[tech_id].get("prerequisites") or [])]

        self.assertIn("aircraft_industry_ii_1935", prereqs("airframe_1936"))
        self.assertIn("aircraft_industry_ii_1935", prereqs("naval_aviation_modules_1935"))
        self.assertIn("aircraft_industry_ii_1935", prereqs("superlight_aluminum_1940"))
        self.assertIn("aircraft_industry_ii_1935", prereqs("rocketry_foundations"))
        self.assertIn("high_octane_aviation_fuel_1938", prereqs("advanced_piston_aviation_1935"))
        heavy = prereqs("heavy_breakthrough_armor")
        self.assertIn("infantry_support_tank_doctrine", heavy)
        self.assertIn("tank_plant_i", heavy)
        self.assertIn("medium_tank_ii", prereqs("modern_mbt_program"))
        self.assertIn("high_altitude_life_support", prereqs("life_support_systems_1965"))
        self.assertIn("advanced_batteries_or_fuel_cell", prereqs("electric_hydraulic_alt_1960"))

    def test_1936_aircraft_industry_grant_is_historical_only(self) -> None:
        pack = load_starting_1936(STARTING_1936)
        defaults = completed_ids(pack.get("defaults") or {})
        self.assertNotIn("aircraft_industry_ii_1935", defaults)
        self.assertNotIn("high_octane_aviation_fuel_1938", defaults)
        countries = pack.get("countries") or {}
        for tag in AIRCRAFT_INDUSTRY_GRANT_TAGS:
            granted = completed_ids(countries[tag])
            self.assertIn("aircraft_industry_ii_1935", granted, msg=tag)
            for later in (
                "high_octane_aviation_fuel_1938",
                "infantry_support_tank_doctrine",
                "tank_plant_i",
                "medium_tank_ii",
                "high_altitude_life_support",
                "advanced_batteries_or_fuel_cell",
            ):
                self.assertNotIn(later, granted, msg=f"{tag} {later}")
        for tag in ("JAP", "POL", "CAN"):
            granted = completed_ids(countries[tag])
            self.assertNotIn("aircraft_industry_ii_1935", granted, msg=tag)

    def test_in_memory_fixture_names_tree_node_and_missing_id(self) -> None:
        nodes = {
            "child": {"id": "child", "prerequisites": ["missing_parent"]},
            "ok": {"id": "ok", "prerequisites": []},
        }
        references = [
            {"tree": "fixture.json", "node": "child", "prereq": "missing_parent"},
            {"tree": "fixture.json", "node": "ok", "prereq": ""},
        ]
        missing = undefined_prerequisites(nodes, references)
        self.assertEqual(len(missing), 1)
        self.assertEqual(missing[0]["tree"], "fixture.json")
        self.assertEqual(missing[0]["node"], "child")
        self.assertEqual(missing[0]["missing_id"], "missing_parent")
        text = format_undefined(missing[0])
        self.assertIn("fixture.json", text)
        self.assertIn("child", text)
        self.assertIn("missing_parent", text)
        cycles = find_cycles(
            {
                "a": {"id": "a", "prerequisites": ["b"]},
                "b": {"id": "b", "prerequisites": ["a"]},
            }
        )
        self.assertTrue(cycles)
        self.assertIn("a", cycles[0])
        self.assertIn("b", cycles[0])

    def test_temporary_fixture_fails_and_is_removed(self) -> None:
        parent = Path(tempfile.mkdtemp(prefix="eoa-tech-prereq-"))
        try:
            trees = parent / "trees"
            trees.mkdir()
            (trees / "bad.json").write_text(
                json.dumps(
                    {"child": {"id": "child", "prerequisites": ["no_such_tech"]}}
                ),
                encoding="utf-8",
            )
            (trees / "support_radio.example.json").write_text(
                json.dumps(
                    {"ignored": {"id": "ignored", "prerequisites": ["also_missing"]}}
                ),
                encoding="utf-8",
            )
            result = check_technology_trees(trees)
            self.assertFalse(result["ok"])
            self.assertEqual(len(result["undefined"]), 1)
            row = result["undefined"][0]
            self.assertEqual(row["tree"], "bad.json")
            self.assertEqual(row["node"], "child")
            self.assertEqual(row["missing_id"], "no_such_tech")
            self.assertTrue(any("bad.json" in msg and "no_such_tech" in msg for msg in result["messages"]))
            self.assertNotIn("also_missing", " ".join(result["messages"]))
        finally:
            shutil.rmtree(parent)
            self.assertFalse(parent.exists())


if __name__ == "__main__":
    unittest.main()
