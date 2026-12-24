"""T0-3 — map render perf, screen-space stroke clamps, capture border redraw.

Pure product: mirrors MapZoomLOD screen-space widths + frontier invalidation
and greps the shipped MapRenderer / SupplyMapLayer / LandBattleBubbleLayer
wiring. No Godot required.
"""
from __future__ import annotations

from pathlib import Path
from typing import Any, Dict, List

ROOT = Path(__file__).resolve().parents[3]
LOD_GD = ROOT / "scripts" / "map" / "MapZoomLOD.gd"
REN_GD = ROOT / "scripts" / "map" / "MapRenderer.gd"
SML_GD = ROOT / "scripts" / "supply" / "SupplyMapLayer.gd"
BUBBLE_GD = ROOT / "scripts" / "map" / "LandBattleBubbleLayer.gd"

# Mirror MapZoomLOD T0-3 constants.
SUPPLY_CORRIDOR_SCREEN_PX = 6.0
SUPPLY_CORRIDOR_SCREEN_PX_MIN = 4.0
SUPPLY_CORRIDOR_SCREEN_PX_MAX = 8.0
COUNTRY_BORDER_SCREEN_PX = {
    "strategic": 3.2,
    "operational": 2.6,
    "tactical": 2.2,
}
COUNTRY_BORDER_SCREEN_PX_MIN = 1.6
COUNTRY_BORDER_SCREEN_PX_MAX = 3.6
SELECTION_HIGHLIGHT_SCREEN_PX = 3.0
SELECTION_HIGHLIGHT_SCREEN_PX_MIN = 2.2
SELECTION_HIGHLIGHT_SCREEN_PX_MAX = 4.5
BATTLE_BANNER_SCREEN_PX = 12.0
BATTLE_BANNER_FONT_PX = 11
ZOOM_FLOOR = 0.04
UNIT_SPRITE_REF_PX = 32.0
UNIT_SPRITE_LOCAL_SCALE = 0.54
UNIT_SCALE_CONSISTENCY_MAX_RATIO = 1.35


def _gd_func_slice(src: str, func_name: str) -> str:
    needle = "func %s" % func_name
    i = src.find(needle)
    if i < 0:
        needle = "static func %s" % func_name
        i = src.find(needle)
    if i < 0:
        return ""
    lines = src[i:].splitlines()
    out = [lines[0]]
    for line in lines[1:]:
        if line.startswith("func ") or line.startswith("static func "):
            break
        out.append(line)
    return "\n".join(out)


def screen_space_world_width(
    screen_px: float, zoom: float, min_px: float = -1.0, max_px: float = -1.0
) -> float:
    px = float(screen_px)
    if min_px >= 0.0 and max_px >= min_px:
        px = max(min_px, min(max_px, px))
    return px / max(float(zoom), ZOOM_FLOOR)


def screen_px_from_world_width(world_w: float, zoom: float) -> float:
    return max(float(world_w), 0.0) * max(float(zoom), 0.0)


def supply_corridor_world_width(zoom: float) -> float:
    return screen_space_world_width(
        SUPPLY_CORRIDOR_SCREEN_PX,
        zoom,
        SUPPLY_CORRIDOR_SCREEN_PX_MIN,
        SUPPLY_CORRIDOR_SCREEN_PX_MAX,
    )


def country_border_world_width(tier: str, zoom: float) -> float:
    px = COUNTRY_BORDER_SCREEN_PX.get(str(tier).strip().lower(), 2.2)
    return screen_space_world_width(
        px, zoom, COUNTRY_BORDER_SCREEN_PX_MIN, COUNTRY_BORDER_SCREEN_PX_MAX
    )


def selection_highlight_world_width(zoom: float) -> float:
    return screen_space_world_width(
        SELECTION_HIGHLIGHT_SCREEN_PX,
        zoom,
        SELECTION_HIGHLIGHT_SCREEN_PX_MIN,
        SELECTION_HIGHLIGHT_SCREEN_PX_MAX,
    )


def battle_banner_node_scale(zoom: float) -> float:
    return BATTLE_BANNER_SCREEN_PX / (
        float(BATTLE_BANNER_FONT_PX) * max(float(zoom), ZOOM_FLOOR)
    )


def unit_sprite_local_scale_for_tex_px(tex_px: float) -> float:
    return UNIT_SPRITE_LOCAL_SCALE * (UNIT_SPRITE_REF_PX / max(float(tex_px), 1.0))


def unit_scales_consistent(scale_a: float, scale_b: float) -> bool:
    lo = min(abs(float(scale_a)), abs(float(scale_b)))
    hi = max(abs(float(scale_a)), abs(float(scale_b)))
    if lo < 0.001:
        return hi < 0.001
    return (hi / lo) <= UNIT_SCALE_CONSISTENCY_MAX_RATIO


def live_frontier_tag(controller: str, owner: str) -> str:
    c = (controller or "").strip().upper()
    if c:
        return c
    return (owner or "").strip().upper()


def frontier_kind(tag_a: str, tag_b: str, a_sea: bool, b_sea: bool) -> str:
    a = (tag_a or "").strip().upper()
    b = (tag_b or "").strip().upper()
    if a_sea and b_sea:
        return ""
    if (a_sea and not b_sea) or (b_sea and not a_sea):
        return "coast"
    if not a or not b:
        return ""
    if a != b:
        return "intl"
    return "internal"


def capture_invalidates_shared_edge(
    old_ctrl: str, new_ctrl: str, neighbor_ctrl: str
) -> bool:
    before = frontier_kind(old_ctrl, neighbor_ctrl, False, False)
    after = frontier_kind(new_ctrl, neighbor_ctrl, False, False)
    return before != after


def _clamp_table(fn, zooms: List[float], min_px: float, max_px: float) -> Dict[str, Any]:
    rows: List[Dict[str, float]] = []
    ok = True
    prev_world = None
    for z in zooms:
        world = float(fn(z))
        px = screen_px_from_world_width(world, z)
        rows.append({"zoom": z, "world": world, "screen_px": px})
        if px + 1e-6 < min_px or px - 1e-6 > max_px:
            ok = False
        if prev_world is not None and z > 0.5 and world > prev_world + 1e-6:
            # Inverse scale: closer zoom must not use a *larger* world width.
            ok = False
        prev_world = world
    return {"ok": ok, "rows": rows}


def build_map_t0_3_render_clamp_product(*, check_wiring: bool = True) -> Dict[str, Any]:
    passes: List[str] = []
    fails: List[str] = []
    wiring: Dict[str, bool] = {}
    lod = LOD_GD.read_text(encoding="utf-8") if LOD_GD.is_file() else ""
    ren = REN_GD.read_text(encoding="utf-8") if REN_GD.is_file() else ""
    sml = SML_GD.read_text(encoding="utf-8") if SML_GD.is_file() else ""
    bubble = BUBBLE_GD.read_text(encoding="utf-8") if BUBBLE_GD.is_file() else ""

    zooms = [0.40, 0.78, 1.00, 2.50, 4.00, 8.00]
    supply_tbl = _clamp_table(
        supply_corridor_world_width,
        zooms,
        SUPPLY_CORRIDOR_SCREEN_PX_MIN,
        SUPPLY_CORRIDOR_SCREEN_PX_MAX,
    )
    wiring["supply_screen_clamp"] = bool(supply_tbl["ok"])
    (passes if supply_tbl["ok"] else fails).append("supply_screen_clamp")

    border_ok = True
    for tier in ("strategic", "operational", "tactical"):
        tbl = _clamp_table(
            lambda z, t=tier: country_border_world_width(t, z),
            zooms,
            COUNTRY_BORDER_SCREEN_PX_MIN,
            COUNTRY_BORDER_SCREEN_PX_MAX,
        )
        if not tbl["ok"]:
            border_ok = False
    wiring["border_screen_clamp"] = border_ok
    (passes if border_ok else fails).append("border_screen_clamp")

    sel_tbl = _clamp_table(
        selection_highlight_world_width,
        zooms,
        SELECTION_HIGHLIGHT_SCREEN_PX_MIN,
        SELECTION_HIGHLIGHT_SCREEN_PX_MAX,
    )
    wiring["selection_screen_clamp"] = bool(sel_tbl["ok"])
    (passes if sel_tbl["ok"] else fails).append("selection_screen_clamp")

    banner_ok = True
    for z in zooms:
        sc = battle_banner_node_scale(z)
        on_screen = float(BATTLE_BANNER_FONT_PX) * z * sc
        if abs(on_screen - BATTLE_BANNER_SCREEN_PX) > 0.15:
            banner_ok = False
    wiring["banner_screen_clamp"] = banner_ok
    (passes if banner_ok else fails).append("banner_screen_clamp")

    sprite_ok = (
        abs(unit_sprite_local_scale_for_tex_px(32.0) - UNIT_SPRITE_LOCAL_SCALE) < 1e-6
        and abs(unit_sprite_local_scale_for_tex_px(64.0) - UNIT_SPRITE_LOCAL_SCALE * 0.5)
        < 1e-6
        and unit_scales_consistent(1.0, 1.2)
        and not unit_scales_consistent(1.0, 3.0)
    )
    wiring["unit_sprite_normalize"] = sprite_ok
    (passes if sprite_ok else fails).append("unit_sprite_normalize")

    # Capture: ITA takes a FRA-internal border province; FRA takes Torino (ITA).
    ita_fra = capture_invalidates_shared_edge("FRA", "ITA", "FRA")
    fra_torino = capture_invalidates_shared_edge("ITA", "FRA", "ITA")
    no_op = not capture_invalidates_shared_edge("FRA", "FRA", "GER")
    capture_ok = ita_fra and fra_torino and no_op
    wiring["capture_invalidates_frontier"] = capture_ok
    (passes if capture_ok else fails).append("capture_invalidates_frontier")

    tag_ok = live_frontier_tag("ITA", "FRA") == "ITA" and live_frontier_tag("", "FRA") == "FRA"
    wiring["controller_not_owner"] = tag_ok
    (passes if tag_ok else fails).append("controller_not_owner")

    if check_wiring:
        lod_ok = (
            "func supply_corridor_world_width" in lod
            and "func country_border_world_width" in lod
            and "func selection_highlight_world_width" in lod
            and "func battle_banner_node_scale" in lod
            and "func live_frontier_tag" in lod
            and "func capture_invalidates_shared_edge" in lod
            and "func cull_fills_on_accurate_board" in lod
        )
        wiring["lod_helpers"] = lod_ok
        (passes if lod_ok else fails).append("lod_helpers")

        supply_fn = _gd_func_slice(ren, "_supply_route_polyline_width")
        sml_fn = _gd_func_slice(sml, "_highlight_polyline_width")
        supply_wire = (
            "supply_corridor_world_width" in supply_fn
            and "supply_corridor_world_width" in sml_fn
            and "clampf(26.0 / z, 24.0, 480.0)" not in supply_fn
            and "clampf(26.0 / z, 24.0, 480.0)" not in sml_fn
        )
        wiring["supply_uses_screen_clamp"] = supply_wire
        (passes if supply_wire else fails).append("supply_uses_screen_clamp")

        border_fn = _gd_func_slice(ren, "_sync_border_lod")
        border_wire = "country_border_world_width" in border_fn
        wiring["border_uses_screen_clamp"] = border_wire
        (passes if border_wire else fails).append("border_uses_screen_clamp")

        sel_fn = _gd_func_slice(ren, "_selection_outline_width")
        sel_wire = "selection_highlight_world_width" in sel_fn
        wiring["selection_uses_screen_clamp"] = sel_wire
        (passes if sel_wire else fails).append("selection_uses_screen_clamp")

        live_fn = _gd_func_slice(ren, "_live_owner_tag")
        live_wire = "live_frontier_tag" in live_fn and "controller_tag" in live_fn
        wiring["frontier_uses_controller"] = live_wire
        (passes if live_wire else fails).append("frontier_uses_controller")

        cap_fn = _gd_func_slice(ren, "refresh_after_capture_light")
        own_fn = _gd_func_slice(ren, "_on_map_province_data_changed")
        inv_fn = _gd_func_slice(ren, "invalidate_country_borders")
        cap_wire = (
            "invalidate_country_borders" in cap_fn
            and "invalidate_country_borders" in own_fn
            and "force_border_update" in inv_fn
        )
        wiring["capture_rebuilds_borders"] = cap_wire
        (passes if cap_wire else fails).append("capture_rebuilds_borders")

        cull_wire = (
            "func _cull_border_segments" in ren
            and "func _cull_overlay_draw" in ren
            and "func _sync_paused_map_draw" in ren
            and "cull_fills_on_accurate_board" in _gd_func_slice(ren, "_sync_viewport_culling")
            and "_sync_paused_map_draw" in _gd_func_slice(ren, "_process")
        )
        wiring["viewport_cull_paused_pan"] = cull_wire
        (passes if cull_wire else fails).append("viewport_cull_paused_pan")

        cache_wire = (
            "func _rebuild_border_geometry_cache" in ren
            and "func _reclassify_border_keys" in ren
            and "_border_geom_cache" in ren
        )
        wiring["border_geom_cache"] = cache_wire
        (passes if cache_wire else fails).append("border_geom_cache")

        vis_fn = _gd_func_slice(ren, "_sync_unit_counter_visibility")
        spr_fn = _gd_func_slice(ren, "_rebuild_demo_unit_icons")
        unit_wire = (
            "_unit_icon_world_in_view" in vis_fn
            and "unit_sprite_local_scale_for_tex_px" in spr_fn
        )
        wiring["unit_cull_and_sprite_norm"] = unit_wire
        (passes if unit_wire else fails).append("unit_cull_and_sprite_norm")

        bubble_wire = (
            "func sync_camera_zoom" in bubble
            and "func cull_to_rect" in bubble
            and "battle_banner_node_scale" in bubble
            and "battle_banner_plate_world_size" in bubble
        )
        wiring["banner_screen_space"] = bubble_wire
        (passes if bubble_wire else fails).append("banner_screen_space")

    ok = len(fails) == 0
    return {
        "ok": ok,
        "empty": False,
        "status": "PASS" if ok else "FAIL",
        "wiring": wiring,
        "pass": passes,
        "fail": fails,
        "supply_table": supply_tbl,
        "selection_table": sel_tbl,
        "summary": "t0_3_render_clamp · %s · pass=%d fail=%d"
        % ("PASS" if ok else "FAIL", len(passes), len(fails)),
        "policy": "screen_space_clamps_viewport_cull_capture_border_cache",
    }


BATCH_GD = ROOT / "scripts" / "map" / "SupplyOutlineBatchLayer.gd"

FIX_R1_CLOSE_ZOOMS = [4.0, 8.0, 12.0]
FIX_R1_HIGH_ZOOMS = [8.0, 12.0]
FIX_R1_SUPPLY_MAX_PX = 6.0
FIX_R1_GLOW_MAX_PX = 5.0


def cap_world_width_screen_px(world_w: float, zoom: float, max_px: float) -> float:
    w = max(float(world_w), 0.0)
    z = max(float(zoom), ZOOM_FLOOR)
    if max_px <= 0.0:
        return w
    return min(w, max_px / z)


def fix_r1_close_zoom_clamp_checks() -> Dict[str, Any]:
    """Fix R1: mirror + static wiring for SupplyMapLayer strokes, supply outline
    rings, and MapRenderer hover/selection glow at close zoom."""
    passes: List[str] = []
    fails: List[str] = []
    rows: List[Dict[str, Any]] = []
    lod = LOD_GD.read_text(encoding="utf-8") if LOD_GD.is_file() else ""
    ren = REN_GD.read_text(encoding="utf-8") if REN_GD.is_file() else ""
    sml = SML_GD.read_text(encoding="utf-8") if SML_GD.is_file() else ""
    batch = BATCH_GD.read_text(encoding="utf-8") if BATCH_GD.is_file() else ""

    def row(label: str, world: float, z: float, hi: float) -> None:
        px = screen_px_from_world_width(world, z)
        rows.append({"label": label, "zoom": z, "world": world, "screen_px": px})
        (passes if px <= hi + 1e-6 else fails).append("%s z=%.1f px=%.2f" % (label, z, px))

    for z in FIX_R1_CLOSE_ZOOMS:
        core = cap_world_width_screen_px(3.0, z, FIX_R1_SUPPLY_MAX_PX)
        row("sml_single_core", core, z, FIX_R1_SUPPLY_MAX_PX)
        row("sml_trade_underglow", cap_world_width_screen_px(max(core * 3.5, core + 1.2), z, FIX_R1_SUPPLY_MAX_PX), z, FIX_R1_SUPPLY_MAX_PX)
        cmp_core = cap_world_width_screen_px(3.0 * 2.5, z, FIX_R1_SUPPLY_MAX_PX)
        row("sml_compare_core", cmp_core, z, FIX_R1_SUPPLY_MAX_PX)
        row("sml_compare_halo", cap_world_width_screen_px(cmp_core * 1.5, z, FIX_R1_SUPPLY_MAX_PX), z, FIX_R1_SUPPLY_MAX_PX)
        hw = supply_corridor_world_width(z)
        row("sml_highlight_halo", cap_world_width_screen_px(hw * 2.8, z, FIX_R1_SUPPLY_MAX_PX), z, FIX_R1_SUPPLY_MAX_PX)
        row("sml_highlight_spine_floor", cap_world_width_screen_px(max(4.0, hw * 0.30), z, FIX_R1_SUPPLY_MAX_PX), z, FIX_R1_SUPPLY_MAX_PX)
        row("supply_outline_glow", cap_world_width_screen_px(8.4, z, 6.0), z, 6.0)
    for z in FIX_R1_HIGH_ZOOMS:
        row("hover_ensure_glow", cap_world_width_screen_px(2.8 + 3.5, z, FIX_R1_GLOW_MAX_PX), z, FIX_R1_GLOW_MAX_PX)
        pg = cap_world_width_screen_px(6.0, z, FIX_R1_GLOW_MAX_PX)
        row("hover_pulse_glow", pg, z, FIX_R1_GLOW_MAX_PX)
        row("hover_pulse_glow_pulsed", cap_world_width_screen_px(pg + 0.75, z, FIX_R1_GLOW_MAX_PX), z, FIX_R1_GLOW_MAX_PX)
        sw = selection_highlight_world_width(z)
        row("selection_glow", cap_world_width_screen_px(sw * 1.8, z, FIX_R1_GLOW_MAX_PX), z, FIX_R1_GLOW_MAX_PX)
        row("compare_preview_glow", cap_world_width_screen_px(5.8, z, FIX_R1_GLOW_MAX_PX), z, FIX_R1_GLOW_MAX_PX)
    # Far zoom keeps authored widths.
    for z in (0.40, 1.0):
        if abs(cap_world_width_screen_px(3.0, z, FIX_R1_SUPPLY_MAX_PX) - 3.0) > 1e-9:
            fails.append("far_zoom_authored_width_changed z=%.2f" % z)
        else:
            passes.append("far_zoom_authored_width_kept z=%.2f" % z)

    single = _gd_func_slice(sml, "_draw_single_route")
    compare = _gd_func_slice(sml, "_draw_route_compare")
    hl = _gd_func_slice(sml, "_draw_route_highlight")
    hover = _gd_func_slice(ren, "_set_hover_outline")
    pulse = _gd_func_slice(ren, "_update_outline_pulse")
    static_checks = {
        "lod_cap_helper": "static func cap_world_width_screen_px" in lod,
        "sml_single_route_capped": "_supply_screen_capped_width(w)" in single
        and "_supply_screen_capped_width(maxf(w * trade_corridor_underglow_width_mul" in single,
        "sml_compare_capped": "_supply_screen_capped_width(line_width * (2.0 + pulse * 0.5))" in compare
        and compare.count("_supply_screen_capped_width(w * 1.5)") == 4
        and ", 4.5, Color" not in compare
        and ", 5.0, Color" not in compare,
        "sml_highlight_spine_capped": "_supply_screen_capped_width(maxf(4.0, w * 0.30))" in hl
        and ", maxf(4.0, w * 0.30), true)" not in hl,
        "sml_highlight_halos_capped": "_supply_screen_capped_width(w * 2.8)" in hl
        and "_supply_screen_capped_width(w * 1.6)" in hl,
        "hover_ensure_glow_capped": "_hover_glow_extra(width, 3.5)" in hover
        and "\n\t\t\t3.5," not in hover,
        "hover_pulse_glow_capped": "_hover_glow_width(6.0)" in pulse
        and "\n\t\t\t\t6.0," not in pulse,
        "hover_selection_post_pulse_clamped": "_clamp_polished_outline_screen(node, ProvinceMapVisuals.NODE_HOVER)" in pulse
        and "_clamp_polished_outline_screen(sel_node, ProvinceMapVisuals.NODE_SELECT)" in pulse,
        "selection_map_glow_capped": "_hover_glow_width(w * 1.8)" in _gd_func_slice(ren, "_set_selection_outline"),
        "supply_corridor_spine_capped": "spine.width = maxf(4.0, w * 0.30)" not in ren
        and "_supply_corridor_spine.width = maxf(4.0, w * 0.30)" not in ren,
        "supply_outline_batch_capped": "SUPPLY_OUTLINE_GLOW_SCREEN_PX_CAP" in batch
        and "var hw_glow := scaled_w + glow_extra * width_scale" not in batch,
    }
    for k, v in static_checks.items():
        (passes if v else fails).append(k)
    return {
        "ok": len(fails) == 0,
        "status": "PASS" if not fails else "FAIL",
        "pass": passes,
        "fail": fails,
        "rows": rows,
        "static": static_checks,
    }


def map_t0_3_render_clamp_integrity(*, check_wiring: bool = True) -> Dict[str, Any]:
    p = build_map_t0_3_render_clamp_product(check_wiring=check_wiring)
    return {
        "ok": bool(p.get("ok")),
        "status": p.get("status"),
        "summary": p.get("summary"),
        "fail": p.get("fail"),
    }
