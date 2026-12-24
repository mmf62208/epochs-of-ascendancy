#!/usr/bin/env python3
"""T0-3 gates: viewport culling, capture border invalidation, screen-space clamps."""
from __future__ import annotations

import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "tools" / "map_generation" / "lib"))

from map_t0_3_render_clamp_product import (  # noqa: E402
    battle_banner_node_scale,
    build_map_t0_3_render_clamp_product,
    capture_invalidates_shared_edge,
    fix_r1_close_zoom_clamp_checks,
    country_border_world_width,
    frontier_kind,
    live_frontier_tag,
    map_t0_3_render_clamp_integrity,
    screen_px_from_world_width,
    selection_highlight_world_width,
    supply_corridor_world_width,
    unit_scales_consistent,
    unit_sprite_local_scale_for_tex_px,
    BATTLE_BANNER_FONT_PX,
    BATTLE_BANNER_SCREEN_PX,
    COUNTRY_BORDER_SCREEN_PX_MAX,
    COUNTRY_BORDER_SCREEN_PX_MIN,
    SELECTION_HIGHLIGHT_SCREEN_PX_MAX,
    SELECTION_HIGHLIGHT_SCREEN_PX_MIN,
    SUPPLY_CORRIDOR_SCREEN_PX_MAX,
    SUPPLY_CORRIDOR_SCREEN_PX_MIN,
)


class TestMapT03RenderClampProduct(unittest.TestCase):
    def test_product_wiring(self) -> None:
        p = build_map_t0_3_render_clamp_product(check_wiring=True)
        self.assertTrue(p.get("ok"), msg=p)
        self.assertEqual(list(p.get("fail") or []), [], msg=p)
        wiring = p.get("wiring") or {}
        for key in (
            "supply_screen_clamp",
            "border_screen_clamp",
            "selection_screen_clamp",
            "banner_screen_clamp",
            "unit_sprite_normalize",
            "capture_invalidates_frontier",
            "controller_not_owner",
            "lod_helpers",
            "supply_uses_screen_clamp",
            "border_uses_screen_clamp",
            "selection_uses_screen_clamp",
            "frontier_uses_controller",
            "capture_rebuilds_borders",
            "viewport_cull_paused_pan",
            "border_geom_cache",
            "unit_cull_and_sprite_norm",
            "banner_screen_space",
        ):
            self.assertTrue(wiring.get(key), msg=(key, wiring, p.get("fail")))

    def test_integrity(self) -> None:
        g = map_t0_3_render_clamp_integrity(check_wiring=True)
        self.assertTrue(g.get("ok"), msg=g)

    def test_supply_corridor_screen_px_clamped_across_zoom(self) -> None:
        for z in (0.40, 0.78, 1.0, 2.5, 4.0, 8.0):
            world = supply_corridor_world_width(z)
            px = screen_px_from_world_width(world, z)
            self.assertGreaterEqual(px, SUPPLY_CORRIDOR_SCREEN_PX_MIN - 1e-6, msg=z)
            self.assertLessEqual(px, SUPPLY_CORRIDOR_SCREEN_PX_MAX + 1e-6, msg=z)
        # Close zoom must be thinner in world units than Home (the old 24u floor).
        self.assertLess(supply_corridor_world_width(4.0), supply_corridor_world_width(0.40))
        self.assertLess(supply_corridor_world_width(4.0), 24.0)

    def test_country_border_and_selection_clamped_across_zoom(self) -> None:
        for z in (0.40, 1.0, 4.0, 8.0):
            for tier in ("strategic", "operational", "tactical"):
                world = country_border_world_width(tier, z)
                px = screen_px_from_world_width(world, z)
                self.assertGreaterEqual(px, COUNTRY_BORDER_SCREEN_PX_MIN - 1e-6, msg=(tier, z))
                self.assertLessEqual(px, COUNTRY_BORDER_SCREEN_PX_MAX + 1e-6, msg=(tier, z))
            sel = selection_highlight_world_width(z)
            spx = screen_px_from_world_width(sel, z)
            self.assertGreaterEqual(spx, SELECTION_HIGHLIGHT_SCREEN_PX_MIN - 1e-6, msg=z)
            self.assertLessEqual(spx, SELECTION_HIGHLIGHT_SCREEN_PX_MAX + 1e-6, msg=z)
        self.assertLess(
            country_border_world_width("tactical", 8.0),
            country_border_world_width("strategic", 0.40),
        )

    def test_battle_banner_stays_compact_across_zoom(self) -> None:
        for z in (0.40, 1.0, 2.5, 4.0, 8.0):
            sc = battle_banner_node_scale(z)
            on_screen = float(BATTLE_BANNER_FONT_PX) * z * sc
            self.assertAlmostEqual(on_screen, BATTLE_BANNER_SCREEN_PX, places=5)
            # Never a 3x screen blow-up vs the 12 px target.
            self.assertLess(on_screen, BATTLE_BANNER_SCREEN_PX * 1.2)

    def test_unit_sprite_64_matches_32(self) -> None:
        s32 = unit_sprite_local_scale_for_tex_px(32.0)
        s64 = unit_sprite_local_scale_for_tex_px(64.0)
        self.assertTrue(unit_scales_consistent(s32 * 32.0, s64 * 64.0))
        self.assertFalse(unit_scales_consistent(1.0, 3.0))

    def test_viewport_cull_and_capture_border_invalidation(self) -> None:
        # ITA captures a French border province that sat on an internal FRA-FRA edge.
        self.assertEqual(frontier_kind("FRA", "FRA", False, False), "internal")
        self.assertEqual(frontier_kind("ITA", "FRA", False, False), "intl")
        self.assertTrue(capture_invalidates_shared_edge("FRA", "ITA", "FRA"))
        # France captures Torino (ITA-owned, ITA neighbor).
        self.assertTrue(capture_invalidates_shared_edge("ITA", "FRA", "ITA"))
        # Occupied controller (not legal owner) drives the frontier.
        self.assertEqual(live_frontier_tag("ITA", "FRA"), "ITA")
        self.assertEqual(live_frontier_tag("", "FRA"), "FRA")
        # Coast vs land.
        self.assertEqual(frontier_kind("FRA", "", False, True), "coast")
        # Same controller on both sides after a no-op flip does not invalidate.
        self.assertFalse(capture_invalidates_shared_edge("GER", "GER", "FRA"))

        lod = (ROOT / "scripts" / "map" / "MapZoomLOD.gd").read_text(encoding="utf-8")
        ren = (ROOT / "scripts" / "map" / "MapRenderer.gd").read_text(encoding="utf-8")
        self.assertIn("func cull_fills_on_accurate_board", lod)
        self.assertIn("func _cull_border_segments", ren)
        self.assertIn("func invalidate_country_borders", ren)
        self.assertIn("invalidate_country_borders(pids)", ren)


    def test_fix_r1_supply_and_hover_glow_clamped_at_close_zoom(self) -> None:
        r = fix_r1_close_zoom_clamp_checks()
        self.assertTrue(r.get("ok"), msg=r)
        self.assertEqual(list(r.get("fail") or []), [], msg=r)
        for row in r.get("rows") or []:
            label = str(row["label"])
            hi = 5.0 if label.split("_")[0] in ("hover", "selection", "compare") else 6.0
            self.assertLessEqual(float(row["screen_px"]), hi + 1e-6, msg=row)
        for key, ok in (r.get("static") or {}).items():
            self.assertTrue(ok, msg=key)


if __name__ == "__main__":
    unittest.main()
