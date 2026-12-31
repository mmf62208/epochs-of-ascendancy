#!/usr/bin/env python3
"""1936 default factory queues: era/nation-appropriate designs + free factories.

Pure data + wiring tests (no Godot). Headless live apply:
  tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessStartingQueues1936Test.gd
"""
from __future__ import annotations

import json
import re
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from starting_queues_1936 import (  # noqa: E402
    FOCUS_TAGS,
    MAJORS,
    QUEUES_PATH,
    TUTORIAL_MD5,
    TUTORIAL_PATH,
    all_queued_designs,
    assignable_count,
    boot_design_allowed,
    expected_military_factory_count,
    file_md5,
    free_factory_count,
    infantry_design_for,
    load_queues,
    load_template,
    validate_country_queues,
)

SCEN = ROOT / "data" / "scenarios" / "world_accurate.json"
# Track 4A already landed. MapRenderer stays editable for T0-5 unit-card /
# march. LeaderEventUI is edited by T1-3 alerts and T1-4 glyph polish.
# DesignPickerPopup is restyled by T1-4 glyph polish.
# Keep the tutorial/HUD files this data PR promised not to touch.
# TRACK 4A still must not touch first-session / HUD / picker surfaces.
# MapRenderer.gd is *not* a global --quick ban: T0-3 (map render perf / zoom
# clamps / capture border redraw) and later map-draw slices must edit it.
# Track 4A already landed. MapRenderer is owned by unit-card / march slices
# (T0-5) and must stay editable. Keep the tutorial/HUD files this data PR
# promised not to touch.
# Ship Waves 1-3 (#290, #292, #293) are merged; restore MapRenderer.gd fence.
FORBIDDEN_SUFFIXES = (
    "data/tutorial/first_session_1936.json",
    "data/briefing/1936_ITA.json",
    "FirstSessionGuide.gd",
    "MainMenu.gd",
    "provinces_geometry.json",
    "scripts/map/MapRenderer.gd",
)


class TestStartingQueues1936Data(unittest.TestCase):
    def test_tutorial_json_byte_identical_md5(self) -> None:
        self.assertTrue(TUTORIAL_PATH.is_file(), TUTORIAL_PATH)
        self.assertEqual(file_md5(TUTORIAL_PATH), TUTORIAL_MD5)

    def test_queue_file_covers_majors(self) -> None:
        self.assertTrue(QUEUES_PATH.is_file(), QUEUES_PATH)
        doc = load_queues()
        self.assertEqual(int(doc.get("year") or 0), 1936)
        frac = float(doc.get("target_free_fraction") or 0)
        self.assertGreaterEqual(frac, 0.25)
        self.assertLessEqual(frac, 0.40)
        for tag in list(FOCUS_TAGS) + list(MAJORS) + ["POL"]:
            errs = validate_country_queues(doc, tag)
            self.assertEqual(errs, [], msg=f"{tag}: {errs}")

    def test_focus_tags_no_foreign_rifle_or_anachronism(self) -> None:
        doc = load_queues()
        ita = all_queued_designs(doc, "ITA")
        self.assertNotIn("infantry_k98_bolt_action", ita)
        self.assertIn("infantry_carcano_m91", ita)
        self.assertIn("cv33_tankette", ita)
        ger = all_queued_designs(doc, "GER")
        self.assertIn("infantry_k98_bolt_action", ger)
        self.assertIn("ger_armor_1936", ger)
        self.assertNotIn("tiger_i_heavy_tank", ger)
        self.assertNotIn("panzer_iii_j_medium", ger)
        jap = all_queued_designs(doc, "JAP")
        self.assertIn("infantry_arisaka_type38", jap)
        self.assertNotIn("infantry_k98_bolt_action", jap)
        self.assertNotIn("yamato_battleship", jap)
        self.assertNotIn("a6m_zero_fighter", jap)
        usa = all_queued_designs(doc, "USA")
        self.assertNotIn("m4_sherman_medium_tank", usa)
        self.assertNotIn("p51d_mustang", usa)
        self.assertNotIn("infantry_m1_garand", usa)
        self.assertIn("infantry_m1903_springfield", usa)
        eng = all_queued_designs(doc, "ENG")
        self.assertNotIn("m4_sherman_medium_tank", eng)
        self.assertNotIn("spitfire_mk9_fighter", eng)
        fra = all_queued_designs(doc, "FRA")
        self.assertNotIn("spitfire_mk9_fighter", fra)
        self.assertNotIn("fletcher_class_destroyer", fra)
        sov = all_queued_designs(doc, "SOV")
        self.assertNotIn("t34_medium_tank", sov)

    def test_every_queued_design_has_template(self) -> None:
        doc = load_queues()
        for tag in list(FOCUS_TAGS) + list(MAJORS) + ["POL"]:
            for did in all_queued_designs(doc, tag):
                tpl = load_template(did)
                self.assertTrue(tpl, msg=f"{tag} missing template {did}")
                self.assertEqual(str(tpl.get("id") or tpl.get("template_id") or ""), did)

    def test_world_accurate_oob_matches_1936_era(self) -> None:
        sc = json.loads(SCEN.read_text(encoding="utf-8"))
        doc = load_queues()
        banned = set(doc.get("banned_designs") or [])
        by_tag = {str(c["tag"]).upper(): c for c in sc["countries"]}
        for tag in list(FOCUS_TAGS) + list(MAJORS) + ["POL"]:
            c = by_tag[tag]
            oob = c.get("starting_oob") or {}
            for key in ("land_designs", "air_designs", "naval_designs"):
                for d in oob.get(key) or []:
                    did = str(d).strip()
                    self.assertNotIn(did, banned, msg=f"{tag} starting_oob still queues {did}")
                    self.assertTrue(load_template(did), msg=f"{tag} oob {did} missing template")
            stock = c.get("starting_equipment_stockpile") or {}
            land0 = str((oob.get("land_designs") or [""])[0])
            self.assertIn(land0, stock)
            inf = infantry_design_for(doc, tag)
            self.assertIn(inf, stock)

    def test_free_factory_reservation_for_majors(self) -> None:
        doc = load_queues()
        sc = json.loads(SCEN.read_text(encoding="utf-8"))
        by_tag = {str(c["tag"]).upper(): c for c in sc["countries"]}
        frac = float(doc.get("target_free_fraction") or 0.30)
        min_free = int(doc.get("min_free_military") or 2)
        for tag in MAJORS:
            total = expected_military_factory_count(tag, by_tag[tag])
            self.assertGreaterEqual(total, 6, msg=f"{tag} expected factories")
            free_n = free_factory_count(total, frac, min_free)
            assigned = assignable_count(total, frac, min_free)
            self.assertGreater(assigned, 0, msg=f"{tag} assigned")
            self.assertGreater(free_n, 0, msg=f"{tag} free")
            self.assertLess(assigned, total, msg=f"{tag} queued < total")
            share = free_n / float(total)
            self.assertGreaterEqual(share, 0.20, msg=f"{tag} free share {share:.3f}")
            self.assertLessEqual(share, 0.45, msg=f"{tag} free share {share:.3f}")
            errs = validate_country_queues(doc, tag, factory_total=total)
            self.assertEqual(errs, [], msg=f"{tag}: {errs}")

    def test_k98_is_german_interwar_not_universal_ww2(self) -> None:
        tpl = load_template("infantry_k98_bolt_action")
        self.assertTrue(tpl)
        self.assertEqual(str(tpl.get("design_nation") or "").upper(), "GER")
        self.assertLessEqual(int(tpl.get("unlock_year") or 0), 1936)
        self.assertEqual(str(tpl.get("era") or "").lower(), "interwar")
        self.assertNotIn("infantry_k98_bolt_action", all_queued_designs(load_queues(), "ITA"))
        self.assertNotIn("infantry_k98_bolt_action", all_queued_designs(load_queues(), "JAP"))

    def test_boot_gate_rejects_sim4_leaks(self) -> None:
        doc = load_queues()
        ok, err = boot_design_allowed(doc, "ITA", "infantry_k98_bolt_action")
        self.assertFalse(ok, msg=err)
        ok, err = boot_design_allowed(doc, "JAP", "infantry_k98_bolt_action")
        self.assertFalse(ok, msg=err)
        ok, err = boot_design_allowed(doc, "USA", "m4_sherman_medium_tank")
        self.assertFalse(ok, msg=err)
        ok, err = boot_design_allowed(doc, "ENG", "m4_sherman_medium_tank")
        self.assertFalse(ok, msg=err)
        ok, err = boot_design_allowed(doc, "USA", "infantry_m1_garand")
        self.assertFalse(ok, msg=err)
        ok, err = boot_design_allowed(doc, "GER", "panzer_iii_j_medium")
        self.assertFalse(ok, msg=err)
        ok, err = boot_design_allowed(doc, "FRA", "somua_s35_medium")
        self.assertFalse(ok, msg=err)
        ok, err = boot_design_allowed(doc, "SOV", "t34_medium_tank")
        self.assertFalse(ok, msg=err)
        ok, _err = boot_design_allowed(doc, "GER", "infantry_k98_bolt_action")
        self.assertTrue(ok)
        ok, _err = boot_design_allowed(doc, "GER", "ger_armor_1936")
        self.assertTrue(ok)
        ok, _err = boot_design_allowed(doc, "ITA", "infantry_carcano_m91")
        self.assertTrue(ok)
        ok, _err = boot_design_allowed(doc, "ITA", "cv33_tankette")
        self.assertTrue(ok)
        ok, _err = boot_design_allowed(doc, "JAP", "jap_armor_1936")
        self.assertTrue(ok)
        ok, _err = boot_design_allowed(doc, "USA", "usa_armor_1936")
        self.assertTrue(ok)
        ok, _err = boot_design_allowed(doc, "USA", "infantry_m1903_springfield")
        self.assertTrue(ok)


# OP-approved RIVER-ICON-1 exception (Dec 31, 2026): MapRenderer.gd may differ
# from the base only by this exact insertion. Matched by content, not line number.
MAP_RENDERER_PATH = "scripts/map/MapRenderer.gd"
APPROVED_MAP_RENDERER_LINES = (
    '\t\t# RIVER-ICON-1 (approved exception): strait/chokepoint ◆ glyphs are replaced by one strait symbol.\n',
    '\t\tif fk == "strait" or fk == "chokepoint":\n',
    '\t\t\tcontinue\n',
)


def is_approved_map_renderer_diff(diff: str) -> bool:
    """True only for one contiguous insertion of the three approved lines."""
    if not diff.endswith("\n"):
        return False
    lines = diff.split("\n")[:-1]
    if len(lines) < 5:
        return False
    if lines[0] != f"diff --git a/{MAP_RENDERER_PATH} b/{MAP_RENDERER_PATH}":
        return False
    if not re.fullmatch(r"index [0-9a-f]+\.\.[0-9a-f]+ 100644", lines[1]):
        return False
    if lines[2] != f"--- a/{MAP_RENDERER_PATH}" or lines[3] != f"+++ b/{MAP_RENDERER_PATH}":
        return False
    hunk = re.fullmatch(r"@@ -\d+(?:,(\d+))? \+\d+(?:,(\d+))? @@(?: .*)?", lines[4])
    if not hunk:
        return False
    added: list[str] = []
    old_count = 0
    new_count = 0
    ended = False
    for ln in lines[5:]:
        if ln.startswith(" "):
            old_count += 1
            new_count += 1
            if added:
                ended = True
        elif ln.startswith("+") and not ended:
            added.append(ln[1:] + "\n")
            new_count += 1
        else:
            # Deletions, further hunks, mode changes and other metadata fail.
            return False
    old_header = int(hunk.group(1)) if hunk.group(1) is not None else 1
    new_header = int(hunk.group(2)) if hunk.group(2) is not None else 1
    if old_count != old_header or new_count != new_header:
        return False
    return tuple(added) == APPROVED_MAP_RENDERER_LINES


def map_renderer_change_allowed() -> bool:
    """Check committed, staged and working-tree MapRenderer content against the base."""
    def git(*args: str) -> bytes | None:
        proc = subprocess.run(
            ["git", "-c", "diff.noprefix=false", "-c", "diff.mnemonicPrefix=false", "--no-pager", *args],
            cwd=str(ROOT),
            check=False,
            capture_output=True,
        )
        return proc.stdout if proc.returncode == 0 else None

    base = git("merge-base", "origin/main", "HEAD")
    if base is None or not base.strip():
        return False
    base_ref = base.decode("ascii").strip()
    untracked = git("ls-files", "--others", "--exclude-standard", "--", MAP_RENDERER_PATH)
    if untracked is None or untracked.strip():
        return False
    diff_args = ("diff", "--no-ext-diff", "--no-textconv", "--no-color", "--no-renames", "--binary", "--unified=0")
    views = (
        (base_ref, "HEAD"),
        ("--cached", base_ref),
        (base_ref,),
    )
    saw_approved = False
    try:
        for view in views:
            out = git(*diff_args, *view, "--", MAP_RENDERER_PATH)
            if out is None:
                return False
            if not out:
                continue
            if not is_approved_map_renderer_diff(out.decode("utf-8")):
                return False
            saw_approved = True
    except UnicodeDecodeError:
        return False
    return saw_approved


class TestStartingQueues1936Wiring(unittest.TestCase):
    def test_scenario_loader_uses_starting_queues(self) -> None:
        loader = (ROOT / "scripts" / "core" / "ScenarioLoader.gd").read_text(encoding="utf-8")
        self.assertIn("StartingQueues1936.apply_all_from_scenario", loader)
        self.assertIn("StartingQueues1936.infantry_design_for", loader)
        self.assertNotIn('return "infantry_m1_garand"', loader)
        boot = (ROOT / "scripts" / "core" / "CampaignLoopTestBoot.gd").read_text(encoding="utf-8")
        self.assertIn("StartingQueues1936.infantry_design_for", boot)
        self.assertNotIn("infantry_m1_garand", boot)
        self.assertNotIn(
            'infantry = "infantry_m1903_springfield" if (tag == "USA") else "infantry_k98_bolt_action"',
            boot,
        )
        gd = (ROOT / "scripts" / "core" / "StartingQueues1936.gd").read_text(encoding="utf-8")
        self.assertIn("starting_queues_1936.json", gd)
        self.assertIn("func apply_for_country", gd)
        self.assertIn("func free_factory_count", gd)
        self.assertIn("func boot_design_allowed", gd)
        pm = (ROOT / "scripts" / "autoload" / "ProductionManager.gd").read_text(encoding="utf-8")
        self.assertIn("StartingQueues1936.boot_design_allowed", pm)
        self.assertIn('line_id.begins_with("oob_")', pm)

    def test_headless_guard_exists(self) -> None:
        path = ROOT / "scripts" / "core" / "HeadlessStartingQueues1936Test.gd"
        self.assertTrue(path.is_file(), path)
        src = path.read_text(encoding="utf-8")
        for needle in (
            "ITA",
            "GER",
            "JAP",
            "free_military",
            "infantry_carcano_m91",
            "1435ed36498cb4fb41dcca67043e124a",
            "apply_for_country",
        ):
            self.assertIn(needle, src, msg=needle)

    def test_forbidden_files_untouched_in_this_tree(self) -> None:
        names: list[str] = []
        for args in (
            ["git", "diff", "--name-only", "origin/main...HEAD"],
            ["git", "diff", "--name-only", "HEAD"],
            ["git", "ls-files", "--others", "--exclude-standard"],
        ):
            proc = subprocess.run(
                args,
                cwd=str(ROOT),
                check=False,
                capture_output=True,
                text=True,
            )
            names.extend(ln.strip().replace("\\", "/") for ln in proc.stdout.splitlines() if ln.strip())
        changed = sorted(set(names))
        hits = [
            p
            for p in changed
            if any(p == suf or p.endswith("/" + suf) or p.endswith(suf) for suf in FORBIDDEN_SUFFIXES)
        ]
        if MAP_RENDERER_PATH in hits and map_renderer_change_allowed():
            hits.remove(MAP_RENDERER_PATH)
        self.assertEqual(hits, [], msg=f"forbidden files in git diff: {hits}")

    @staticmethod
    def _synthetic_map_renderer_diff(body: str, old: str = "10,0", new: str = "11,3") -> str:
        return (
            f"diff --git a/{MAP_RENDERER_PATH} b/{MAP_RENDERER_PATH}\n"
            "index 11111111..22222222 100644\n"
            f"--- a/{MAP_RENDERER_PATH}\n"
            f"+++ b/{MAP_RENDERER_PATH}\n"
            f"@@ -{old} +{new} @@ func example() -> void:\n"
            + body
        )

    def test_map_renderer_fence_allows_only_approved_insertion(self) -> None:
        approved = "".join("+" + ln for ln in APPROVED_MAP_RENDERER_LINES)
        make = self._synthetic_map_renderer_diff
        self.assertTrue(is_approved_map_renderer_diff(make(approved)))
        self.assertTrue(is_approved_map_renderer_diff(make(approved, old="19729,0", new="19730,3")))
        context = " \t\tvar fk := str(feature)\n"
        self.assertTrue(is_approved_map_renderer_diff(make(context + approved, old="10,1", new="10,4")))

    def test_map_renderer_fence_rejects_any_other_change(self) -> None:
        approved = "".join("+" + ln for ln in APPROVED_MAP_RENDERER_LINES)
        l1, l2, l3 = ["+" + ln for ln in APPROVED_MAP_RENDERER_LINES]
        make = self._synthetic_map_renderer_diff
        nl = chr(10)
        cases = {
            "different addition": make("+\tvar unrelated := 1\n", new="11,1"),
            "extra added line": make(approved + "+\tpass\n", new="11,4"),
            "removed line": make("-old line\n", old="10,1", new="9,0"),
            "approved plus removed line": make("-old line\n" + approved, old="10,1", new="10,3"),
            "modified existing line": make("-old line\n+new line\n", old="10,1", new="10,1"),
            "changed approved comment": make(l1.replace("approved exception", "other exception") + l2 + l3),
            "changed condition": make(l1 + l2.replace("chokepoint", "capital") + l3),
            "changed indentation": make(l1 + l2 + "+\tcontinue\n"),
            "trailing whitespace": make(l1 + l2 + l3.replace(nl, " " + nl)),
            "missing line": make(l1 + l2, new="11,2"),
            "duplicate insertion": make(approved + approved, new="11,6"),
            "extra hunk": make(approved) + "@@ -50,0 +54,1 @@" + nl + "+pass" + nl,
            "split hunks": make(l1, new="11,1") + "@@ -50,0 +51,2 @@" + nl + l2 + l3,
            "mode change": make(approved).replace("index 11111111..22222222 100644", "old mode 100644" + nl + "new mode 100755" + nl + "index 11111111..22222222"),
            "deleted file": make("-all\n", old="1,1", new="0,0").replace("index 11111111..22222222 100644", "deleted file mode 100644" + nl + "index 11111111..00000000"),
            "other file": make(approved).replace(MAP_RENDERER_PATH, "scripts/ui/MainMenu.gd"),
            "no newline marker": make(approved + chr(92) + " No newline at end of file" + nl),
            "carriage return": make(approved.replace(nl, chr(13) + nl)),
            "truncated": make(approved)[:-1],
            "empty": "",
        }
        for name, diff in cases.items():
            with self.subTest(name=name):
                self.assertFalse(is_approved_map_renderer_diff(diff))


if __name__ == "__main__":
    unittest.main(verbosity=2)
