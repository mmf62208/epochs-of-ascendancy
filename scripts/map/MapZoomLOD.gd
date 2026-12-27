# scripts/map/MapZoomLOD.gd
## Vic3 / EU4 / HOI4-style zoom tiers for map political readability.
class_name MapZoomLOD
extends RefCounted

enum Tier { STRATEGIC, OPERATIONAL, TACTICAL }

# Camera zoom bands (aligned with docs/MAP_SYSTEM_DESIGN.md §4.2, scaled for THEATER_SCALE canvas).
const STRATEGIC_MAX_ZOOM: float = 0.55
## Play Home on 1280x800 is z=0.787. Garrison pins wait for a tighter view.
const GARRISON_COUNTER_MIN_ZOOM: float = 0.95
# Europe Home frame (~Berlin+Paris+Rome) lands ~1.3; keep that as operational so
# states names and first-session LOD match the human Europe view (not tactical).
const OPERATIONAL_MAX_ZOOM: float = 1.55
const TACTICAL_MIN_ZOOM: float = 0.8 / MapCanvasConfig.THEATER_SCALE


static func read_camera_zoom(viewport: Viewport) -> float:
	if viewport == null:
		return 1.0
	var cam := viewport.get_camera_2d()
	if cam == null:
		return 1.0
	return maxf(cam.zoom.x, cam.zoom.y)


static func tier_for_zoom(z: float) -> Tier:
	if z <= STRATEGIC_MAX_ZOOM:
		return Tier.STRATEGIC
	if z <= OPERATIONAL_MAX_ZOOM:
		return Tier.OPERATIONAL
	return Tier.TACTICAL


static func tier_name(t: Tier) -> String:
	match t:
		Tier.STRATEGIC:
			return "strategic"
		Tier.OPERATIONAL:
			return "operational"
		Tier.TACTICAL:
			return "tactical"
		_:
			return "unknown"


static func show_nation_labels(t: Tier) -> bool:
	return t == Tier.STRATEGIC or t == Tier.OPERATIONAL


static func show_region_labels(t: Tier) -> bool:
	return t == Tier.OPERATIONAL


## Stream 2: V3-style state names only on states mapmode at operational zoom.
static func show_state_labels(t: Tier, map_mode: String = "") -> bool:
	var m := map_mode.strip_edges().to_lower()
	if m != "states":
		return false
	return t == Tier.OPERATIONAL


static func state_label_font_px(t: Tier) -> int:
	match t:
		Tier.OPERATIONAL:
			return 15
		Tier.TACTICAL:
			return 13
		_:
			return 12


static func show_province_labels(t: Tier) -> bool:
	return t == Tier.TACTICAL


static func show_country_borders(t: Tier) -> bool:
	return true


static func show_province_hover_detail(t: Tier) -> bool:
	return t == Tier.TACTICAL


static func show_compact_hover_tooltip(t: Tier) -> bool:
	return t == Tier.OPERATIONAL


static func show_strategic_hover_tooltip(t: Tier) -> bool:
	return t == Tier.STRATEGIC


static func country_border_width(t: Tier) -> float:
	## International frontiers only (dark). Slightly thicker so Maginot/GER-FRA reads at a glance.
	match t:
		Tier.STRATEGIC:
			return 4.2
		Tier.OPERATIONAL:
			return 3.4
		_:
			return 2.8


static func country_border_alpha(t: Tier) -> float:
	match t:
		Tier.STRATEGIC:
			return 0.98
		Tier.OPERATIONAL:
			return 0.95
		_:
			return 0.92


static func coast_border_width(t: Tier) -> float:
	match t:
		Tier.STRATEGIC:
			return 1.4
		Tier.OPERATIONAL:
			return 1.2
		_:
			return 1.0


## Subtle same-owner province edges — tactical only (avoids NUTS spiderweb at operational).
static func show_province_internal_borders(t: Tier) -> bool:
	return t == Tier.TACTICAL


static func province_internal_border_width(t: Tier) -> float:
	if t != Tier.TACTICAL:
		return 0.0
	return 0.9


## Unit / OOB map counters (DemoUnitIcon pins).
## Master off hides all. Strategic hides chips so capitals/fronts stay clickable.
## Operational+ = full chips (pin-first pick when visible).
##
## Europe Home (Berlin+Paris+Rome + pad) lands ~0.33 on 720p and ~0.49 on 1080p —
## that is ≤ STRATEGIC_MAX 0.55, so tier_for_zoom calls Home "strategic". World
## fit is ~0.09–0.14. Do not widen the general strategic tier (labels/hover/mesh);
## counters use EUROPE_HOME_COUNTER_MIN_ZOOM so Begin GER → Home still paints.
const EUROPE_HOME_COUNTER_MIN_ZOOM: float = 0.24


static func show_unit_counters(t: Tier, master_enabled: bool = true) -> bool:
	if not master_enabled:
		return false
	return t != Tier.STRATEGIC


## Zoom-based chip paint. Home band is above this floor even when the LOD tier
## is still strategic. World Shift+Home stays culled.
static func show_unit_counters_for_zoom(z: float, master_enabled: bool = true) -> bool:
	if not master_enabled:
		return false
	if z > EUROPE_HOME_COUNTER_MIN_ZOOM:
		return true
	return show_unit_counters(tier_for_zoom(z), true)


## Garrison chips are secondary. Line/air/fleet stay on the home zoom floor.
## Garrisons paint only at the close view (#133 boot cull, z >= 0.95).
## Play Home z=0.787 keeps line counters and hides garrison chips.
static func show_garrison_counters_for_zoom(z: float, master_enabled: bool = true) -> bool:
	if not show_unit_counters_for_zoom(z, master_enabled):
		return false
	return z >= GARRISON_COUNTER_MIN_ZOOM


## A garrison chip may win a click only on its own hex. A neighbouring
## plate (Kulmbach over Berlin at Home zoom) must not steal the click.
static func garrison_chip_owns_click(station_pid: int, click_hex: int) -> bool:
	if station_pid <= 0:
		return false
	if click_hex <= 0:
		return true
	return station_pid == click_hex


static func unit_counter_compact(t: Tier) -> bool:
	return t == Tier.STRATEGIC


static func unit_counter_min_zoom() -> float:
	## Full-chip band starts at Europe Home, not world-fit strategic.
	return EUROPE_HOME_COUNTER_MIN_ZOOM


## FIRST20-P2 F6 — visual LOD on top of the Home paint floor.
## z<0.6 stack chips; 0.6≤z<1.2 chip+letter; z≥1.2 full cards (≤2 bars).
enum UnitLodBand { STACK, MID, FULL }

const UNIT_LOD_STACK_MAX_ZOOM: float = 0.6
const UNIT_LOD_FULL_MIN_ZOOM: float = 1.2
const UNIT_LOD_STACK_CHIP_W: float = 22.0
const UNIT_LOD_STACK_CHIP_H: float = 16.0
const UNIT_LOD_STACK_COUNT_PX: int = 11
const UNIT_LOD_FLEET_ANCHOR_PX: float = 10.0
const UNIT_LOD_FULL_BAR_PX: float = 3.0
const UNIT_LOD_FULL_BAR_MAX: int = 2
const UNIT_LOD_CHIP_UNDER_LABEL_Z: int = 16
const UNIT_LOD_CHIP_FULL_Z: int = 28


static func unit_lod_band(z: float) -> UnitLodBand:
	if z < UNIT_LOD_STACK_MAX_ZOOM:
		return UnitLodBand.STACK
	if z < UNIT_LOD_FULL_MIN_ZOOM:
		return UnitLodBand.MID
	return UnitLodBand.FULL


static func unit_lod_band_name(z: float) -> String:
	match unit_lod_band(z):
		UnitLodBand.STACK:
			return "stack"
		UnitLodBand.MID:
			return "mid"
		UnitLodBand.FULL:
			return "full"
		_:
			return "full"


static func is_default_unit_name(n: String) -> bool:
	var s := n.strip_edges()
	if s.is_empty():
		return true
	var lower := s.to_lower()
	if lower.begins_with("division "):
		var rest := lower.substr(9).strip_edges()
		return rest.is_valid_int()
	return false


static func hide_default_unit_name(z: float, n: String, selected_own: bool = false) -> bool:
	if selected_own:
		return false
	if z >= UNIT_LOD_FULL_MIN_ZOOM:
		return false
	return is_default_unit_name(n)


static func unit_lod_mid_letter(letter: String) -> String:
	var L := letter.strip_edges().to_upper()
	if L.is_empty():
		L = "I"
	match L:
		"A", "H":
			return "A"
		"L":
			return "L"
		_:
			return "I"


static func unit_lod_policy(z: float, selected_own: bool = false, is_fleet: bool = false) -> Dictionary:
	var band := unit_lod_band(z)
	var full := selected_own or band == UnitLodBand.FULL
	var band_out := "full"
	if not full:
		match band:
			UnitLodBand.STACK:
				band_out = "stack"
			UnitLodBand.MID:
				band_out = "mid"
			UnitLodBand.FULL:
				band_out = "full"
			_:
				band_out = "full"
	var stack := band_out == "stack"
	var mid := band_out == "mid"
	return {
		"band": band_out,
		"show_bars": full,
		"bar_count": UNIT_LOD_FULL_BAR_MAX if full else 0,
		"bar_px": UNIT_LOD_FULL_BAR_PX,
		"show_letter": full or mid,
		"show_name": full,
		"show_nato_glyph": full or mid,
		"stack_chip": stack and not is_fleet,
		"chip_w": UNIT_LOD_STACK_CHIP_W if stack else 44.0,
		"chip_h": UNIT_LOD_STACK_CHIP_H if stack else 40.0,
		"count_px": UNIT_LOD_STACK_COUNT_PX,
		"fleet_anchor": is_fleet and stack,
		"fleet_anchor_px": UNIT_LOD_FLEET_ANCHOR_PX,
		"chip_z": UNIT_LOD_CHIP_FULL_Z if full else UNIT_LOD_CHIP_UNDER_LABEL_Z,
		"label_z": 18,
	}


static func show_province_glyphs(t: Tier) -> bool:
	return t == Tier.TACTICAL


static func use_batched_mesh_fills(t: Tier) -> bool:
	return t == Tier.STRATEGIC


## World boards (≥2200): prefer batched fills at strategic AND operational zoom.
## Small boards: strategic only (tactical never forced — per-poly detail wins).
static func use_batched_mesh_fills_for_board(t: Tier, province_count: int) -> bool:
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return t == Tier.STRATEGIC or t == Tier.OPERATIONAL
	return use_batched_mesh_fills(t)


static func use_viewport_culling(t: Tier) -> bool:
	return t == Tier.STRATEGIC


## High province counts (full-world ~1700+): cull off-screen at strategic AND operational zoom.
## Pure helper — unit-tested; MapRenderer passes live province_count.
const HIGH_PROVINCE_CULL_THRESHOLD: int = 800
## World-full boards (~2665): also cull at tactical so pan stays smooth when zoomed in.
const WORLD_BOARD_CULL_THRESHOLD: int = 2200
## GIS accurate hybrid (~5.5k post US merge / ~8k pre): tighter glyph caps for HOI-like KEY_I readability.
## Floor 5000 so post-merge world_accurate (~5670) still uses dense-board budgets.
## Post full RoW sparse merge board is ~3.5k (was ~4.6k T1 / ~5.6k post-US / ~8.7k raw).
const ACCURATE_BOARD_CULL_THRESHOLD: int = 3000


static func use_viewport_culling_for_board(t: Tier, province_count: int) -> bool:
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		# All tiers — world_full pan/zoom path
		return true
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return t == Tier.STRATEGIC or t == Tier.OPERATIONAL
	return use_viewport_culling(t)


## Margin scale for get_provinces_in_rect when board is large (more neighbors at edges).
## World boards use a slightly larger margin so pan does not pop edge provinces mid-frame.
static func cull_rect_margin_px(province_count: int) -> float:
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return 192.0
	if province_count >= 1500:
		return 140.0
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return 110.0
	return 96.0


## Cap dense overlay redraws on huge boards (resource glyphs / non-critical markers).
## World boards keep a tighter budget so pan/zoom stays smooth at 2665.
## Uses MapPolishFormatters.resource_icon_budget when available (live pilot path).
static func max_resource_icons_for_board(province_count: int, zoom: float = 0.5) -> int:
	if true:
		return int(MapPolishFormatters.resource_icon_budget(zoom, province_count))
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return 180
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return 360
	return 9999


## Max province name labels drawn in tactical zoom on large boards (viewport-culled further).
## Wave 2 label LOD: gate tiny NUTS-3 district labels (710000..799999, non-capital)
## to deeper tactical zoom so mid-zoom Europe stays crisp and readable.
const NUTS3_DISTRICT_LABEL_MIN_ZOOM: float = 1.85


static func show_nuts3_district_label(province_id: int, zoom: float, is_capital: bool = false, is_major_city: bool = false) -> bool:
	if is_capital or is_major_city:
		return true
	if province_id >= 710000 and province_id < 800000:
		return zoom >= NUTS3_DISTRICT_LABEL_MIN_ZOOM
	return true


static func max_province_labels_for_board(province_count: int) -> int:
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return 140
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return 220
	return 9999


## City marker / hub glyph min zoom on world boards.
## Dense GIS boards hide cities until operational zoom so strategic view stays clean (plan A3).
static func city_marker_min_zoom_for_board(province_count: int) -> float:
	if province_count >= ACCURATE_BOARD_CULL_THRESHOLD:
		return 0.58
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return 0.48
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return 0.55
	return 0.70


## Factories / airfields / ports (sites layer) — require deeper zoom than cities on dense boards.
static func site_marker_min_zoom_for_board(province_count: int) -> float:
	if province_count >= ACCURATE_BOARD_CULL_THRESHOLD:
		return 0.62
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return 0.42
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return 0.38
	return 0.32

static func show_minimap_political_dots(t: Tier) -> bool:
	return t == Tier.STRATEGIC


## Pass 24: munitions depot pip density / radius by map LOD.
static func munitions_pip_max_count(t: Tier) -> int:
	match t:
		Tier.STRATEGIC:
			return 16
		Tier.OPERATIONAL:
			return 28
		_:
			return 48


static func munitions_pip_radius(t: Tier) -> float:
	match t:
		Tier.STRATEGIC:
			return 2.4
		Tier.OPERATIONAL:
			return 1.9
		_:
			return 1.55


## At strategic zoom, prefer low-fill (critical) depots first.
static func munitions_pip_prefer_critical(t: Tier) -> bool:
	return t == Tier.STRATEGIC


static func show_minimap_munitions_detail(t: Tier) -> bool:
	## Urgency ticks / extra chrome only operational+tactical.
	return t != Tier.STRATEGIC


static func nation_label_font_px(t: Tier) -> int:
	match t:
		Tier.STRATEGIC:
			return 36
		Tier.OPERATIONAL:
			return 28
		_:
			return 16


## First-session country-name screen size. Labels stay world-space Controls
## (Camera2D multiplies the raster). Size via font_size / zoom — never node.scale.
## Mid ~0.776 is the Play Home-adjacent wheel-in that used to smear "Germany".
const NATION_LABEL_EUROPE_ZOOM: float = 0.40
const NATION_LABEL_MID_ZOOM: float = 0.776
const NATION_LABEL_CLOSE_ZOOM: float = 1.80
const NATION_LABEL_FADE_START_ZOOM: float = 0.82
const NATION_LABEL_HIDE_ZOOM: float = 0.98
## City end-labels (Köln/Bonn/Leverkusen) appear at 1.50 — nation names must be gone.
const NATION_LABEL_CITY_LABEL_ZOOM: float = 1.50
const NATION_LABEL_EUROPE_HEIGHT_FRAC: float = 0.032
const NATION_LABEL_MID_HEIGHT_FRAC: float = 0.026
const NATION_LABEL_FONT_PX_MIN: int = 10
const NATION_LABEL_FONT_PX_MAX: int = 96


static func nation_label_target_frac_of_height(z: float) -> float:
	var zz := maxf(z, 0.01)
	if zz <= NATION_LABEL_EUROPE_ZOOM:
		return NATION_LABEL_EUROPE_HEIGHT_FRAC
	if zz >= NATION_LABEL_HIDE_ZOOM:
		return 0.0
	if zz <= NATION_LABEL_MID_ZOOM:
		var span_mid := maxf(NATION_LABEL_MID_ZOOM - NATION_LABEL_EUROPE_ZOOM, 0.01)
		var t_mid := clampf((zz - NATION_LABEL_EUROPE_ZOOM) / span_mid, 0.0, 1.0)
		return lerpf(NATION_LABEL_EUROPE_HEIGHT_FRAC, NATION_LABEL_MID_HEIGHT_FRAC, t_mid)
	# Fade band (0.82–0.98): hold mid on-screen size. Alpha fades separately.
	return NATION_LABEL_MID_HEIGHT_FRAC


static func nation_label_hidden_for_camera(z: float) -> bool:
	return z >= NATION_LABEL_HIDE_ZOOM or z >= NATION_LABEL_CITY_LABEL_ZOOM


static func nation_label_alpha_for_camera(z: float) -> float:
	if nation_label_hidden_for_camera(z):
		return 0.0
	if z < NATION_LABEL_FADE_START_ZOOM:
		return 0.96
	var span := maxf(NATION_LABEL_HIDE_ZOOM - NATION_LABEL_FADE_START_ZOOM, 0.01)
	var t := clampf((z - NATION_LABEL_FADE_START_ZOOM) / span, 0.0, 1.0)
	return clampf(0.96 * (1.0 - t), 0.0, 0.96)


## Font px such that font_px * camera.zoom == target screen px (node.scale stays 1).
## Oversamples when zoomed out so the camera shrinks a larger raster — not a magnified one.
static func nation_label_font_px_for_camera(z: float, viewport_h: float) -> int:
	var frac := nation_label_target_frac_of_height(z)
	var target := frac * maxf(viewport_h, 1.0)
	if target <= 0.5 or nation_label_hidden_for_camera(z):
		return 0
	var font_px := int(round(target / maxf(z, 0.08)))
	return clampi(font_px, NATION_LABEL_FONT_PX_MIN, NATION_LABEL_FONT_PX_MAX)


static func nation_label_effective_screen_px(font_px: int, z: float, node_scale: float) -> float:
	return float(maxi(font_px, 0)) * maxf(z, 0.0) * maxf(node_scale, 0.0)


static func nation_label_height_ratio(font_px: int, z: float, node_scale: float, viewport_h: float) -> float:
	var h := maxf(viewport_h, 1.0)
	return nation_label_effective_screen_px(font_px, z, node_scale) / h


## Magnifying a texture: camera.zoom * node.scale > 1 blows up a smaller raster.
static func nation_label_is_texture_magnified(font_px: int, z: float, node_scale: float) -> bool:
	if font_px <= 0:
		return false
	var effective := nation_label_effective_screen_px(font_px, z, node_scale)
	if effective <= 0.5:
		return false
	return effective > float(font_px) + 0.75 or node_scale > 1.02


static func region_label_font_px(t: Tier) -> int:
	match t:
		Tier.OPERATIONAL:
			return 18
		_:
			return 14


static func label_alpha_for_tier(t: Tier, kind: String) -> float:
	match kind:
		"nation":
			return 0.96
		"region":
			return 0.88
		"province":
			return 0.94
		_:
			return 0.85


## Phase 2/3 gap-closure — overlay budgets + lower-vert far zoom for ~60 fps mid hardware.
static func max_overlay_icons_for_board(province_count: int, zoom: float = 0.5) -> int:
	var base := max_resource_icons_for_board(province_count, zoom)
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		if zoom <= STRATEGIC_MAX_ZOOM:
			return mini(base, 64)
		if zoom <= OPERATIONAL_MAX_ZOOM:
			return mini(base, 96)
		return mini(base, 128)
	return base


static func max_battle_markers_for_board(province_count: int) -> int:
	if province_count >= ACCURATE_BOARD_CULL_THRESHOLD:
		return 28
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return 36
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return 56
	return 80


static func max_flow_routes_for_board(province_count: int) -> int:
	if province_count >= ACCURATE_BOARD_CULL_THRESHOLD:
		return 16
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return 24
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return 36
	return 48


## EquipmentFlow glyph LOD policy (CP3 paint polish) — pure, unit-testable.
## strategic: few aggregated corridor glyphs · operational: discrete · tactical: denser discrete.
static func equipment_flow_glyph_policy(t: Tier) -> Dictionary:
	match t:
		Tier.STRATEGIC:
			return {
				"tier": "strategic",
				"show": true,
				"max_glyphs": 8,
				"aggregate": true,
				"style": "corridor",
				"draw_corridor_lines": true,
				"glyph_scale": 0.85,
			}
		Tier.OPERATIONAL:
			return {
				"tier": "operational",
				"show": true,
				"max_glyphs": 18,
				"aggregate": false,
				"style": "discrete",
				"draw_corridor_lines": true,
				"glyph_scale": 1.0,
			}
		_:
			return {
				"tier": "tactical",
				"show": true,
				"max_glyphs": 32,
				"aggregate": false,
				"style": "discrete",
				"draw_corridor_lines": false,
				"glyph_scale": 1.15,
			}


static func equipment_flow_glyph_policy_for_name(tier_name_s: String) -> Dictionary:
	var n := tier_name_s.strip_edges().to_lower()
	if n == "strategic":
		return equipment_flow_glyph_policy(Tier.STRATEGIC)
	if n == "operational":
		return equipment_flow_glyph_policy(Tier.OPERATIONAL)
	return equipment_flow_glyph_policy(Tier.TACTICAL)


static func max_equipment_flow_glyphs_for_board(t: Tier, province_count: int) -> int:
	var pol: Dictionary = equipment_flow_glyph_policy(t)
	var base := int(pol.get("max_glyphs", 12))
	# Dense GIS board: keep KEY_I legible (fewer discrete glyphs, corridor bias at strategic).
	if province_count >= ACCURATE_BOARD_CULL_THRESHOLD:
		return maxi(3, int(base * 0.45))
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return maxi(4, int(base * 0.65))
	if province_count >= HIGH_PROVINCE_CULL_THRESHOLD:
		return maxi(6, int(base * 0.85))
	return base


## Lower-vert fallback: skip dense province glyphs / labels when far zoomed on huge boards.
static func use_lower_vert_fallback(t: Tier, province_count: int) -> bool:
	if province_count < HIGH_PROVINCE_CULL_THRESHOLD:
		return false
	return t == Tier.STRATEGIC or (province_count >= WORLD_BOARD_CULL_THRESHOLD and t == Tier.OPERATIONAL)


## Soft GPU pan/zoom target: frame budget ms for MapRendererPerf hotspot gating.
static func target_frame_ms_mid_hardware() -> float:
	return 16.67  # 60 fps


static func overlay_draw_stride(t: Tier, province_count: int) -> int:
	## Process-frame stride for animated overlays (flow arrows, battle pulse).
	if province_count >= WORLD_BOARD_CULL_THRESHOLD:
		return 4 if t == Tier.STRATEGIC else 3
	return 2


## --- T0-3: screen-space stroke clamps (world Line2D width = screen_px / zoom) ---
## Camera2D.zoom multiplies world widths. A world-unit floor (e.g. 24u) becomes a
## giant beam at close zoom. Clamp in screen pixels, then convert.
const SUPPLY_CORRIDOR_SCREEN_PX: float = 6.0
const SUPPLY_CORRIDOR_SCREEN_PX_MIN: float = 4.0
const SUPPLY_CORRIDOR_SCREEN_PX_MAX: float = 8.0
const COUNTRY_BORDER_SCREEN_PX_STRATEGIC: float = 3.2
const COUNTRY_BORDER_SCREEN_PX_OPERATIONAL: float = 2.6
const COUNTRY_BORDER_SCREEN_PX_TACTICAL: float = 2.2
const COUNTRY_BORDER_SCREEN_PX_MIN: float = 1.6
const COUNTRY_BORDER_SCREEN_PX_MAX: float = 3.6
const COAST_BORDER_SCREEN_PX: float = 1.4
const INTERNAL_BORDER_SCREEN_PX: float = 0.9
const SELECTION_HIGHLIGHT_SCREEN_PX: float = 3.0
const SELECTION_HIGHLIGHT_SCREEN_PX_MIN: float = 2.2
const SELECTION_HIGHLIGHT_SCREEN_PX_MAX: float = 4.5
const BATTLE_BANNER_SCREEN_PX: float = 12.0
const BATTLE_BANNER_FONT_PX: int = 11
const UNIT_SPRITE_REF_PX: float = 32.0
const UNIT_SPRITE_LOCAL_SCALE: float = 0.54
const UNIT_SCALE_CONSISTENCY_MAX_RATIO: float = 1.35
## Close-zoom fill culling on the accurate GIS board (Home hide blanked Europe).
const ACCURATE_FILL_CULL_MIN_ZOOM: float = 0.65


static func screen_space_world_width(
	screen_px: float, zoom: float, min_px: float = -1.0, max_px: float = -1.0
) -> float:
	var px := screen_px
	if min_px >= 0.0 and max_px >= min_px:
		px = clampf(screen_px, min_px, max_px)
	return px / maxf(zoom, 0.04)


static func screen_px_from_world_width(world_w: float, zoom: float) -> float:
	return maxf(world_w, 0.0) * maxf(zoom, 0.0)


static func supply_corridor_world_width(zoom: float) -> float:
	return screen_space_world_width(
		SUPPLY_CORRIDOR_SCREEN_PX,
		zoom,
		SUPPLY_CORRIDOR_SCREEN_PX_MIN,
		SUPPLY_CORRIDOR_SCREEN_PX_MAX,
	)


static func country_border_world_width(t: Tier, zoom: float) -> float:
	var px := COUNTRY_BORDER_SCREEN_PX_STRATEGIC
	match t:
		Tier.STRATEGIC:
			px = COUNTRY_BORDER_SCREEN_PX_STRATEGIC
		Tier.OPERATIONAL:
			px = COUNTRY_BORDER_SCREEN_PX_OPERATIONAL
		_:
			px = COUNTRY_BORDER_SCREEN_PX_TACTICAL
	return screen_space_world_width(
		px, zoom, COUNTRY_BORDER_SCREEN_PX_MIN, COUNTRY_BORDER_SCREEN_PX_MAX
	)


static func coast_border_world_width(zoom: float) -> float:
	return screen_space_world_width(COAST_BORDER_SCREEN_PX, zoom, 1.0, 2.0)


static func province_internal_border_world_width(t: Tier, zoom: float) -> float:
	if not show_province_internal_borders(t):
		return 0.0
	return screen_space_world_width(INTERNAL_BORDER_SCREEN_PX, zoom, 0.6, 1.2)


static func selection_highlight_world_width(zoom: float) -> float:
	return screen_space_world_width(
		SELECTION_HIGHLIGHT_SCREEN_PX,
		zoom,
		SELECTION_HIGHLIGHT_SCREEN_PX_MIN,
		SELECTION_HIGHLIGHT_SCREEN_PX_MAX,
	)


## Control Labels parented to a world Node2D are multiplied by Camera2D.zoom.
## Inverse-scale so banner text stays ~BATTLE_BANNER_SCREEN_PX on screen.
## Fix R1 (T0-3): cap an authored world-unit stroke so it never exceeds max_px on
## screen at close zoom. Below the cap (mid/far zoom) the authored width is kept.
static func cap_world_width_screen_px(world_w: float, zoom: float, max_px: float) -> float:
	var w := maxf(world_w, 0.0)
	var z := maxf(zoom, 0.04)
	if max_px <= 0.0:
		return w
	return minf(w, max_px / z)


## Supply corridor strokes (core, compare, highlight, glow/spine companions).
const SUPPLY_STROKE_SCREEN_PX_CAP: float = 6.0
## Supply route endpoint nodes / gems (radius, screen px).
const SUPPLY_NODE_RADIUS_SCREEN_PX_CAP: float = 3.5
## Province supply-mode outline rings (L overlay): core and outer glow.
const SUPPLY_OUTLINE_CORE_SCREEN_PX_CAP: float = 4.0
const SUPPLY_OUTLINE_GLOW_SCREEN_PX_CAP: float = 6.0
## Hover / selection / compare outer glow halo (total glow stroke).
const HOVER_GLOW_SCREEN_PX_CAP: float = 5.0
const HOVER_CORE_SCREEN_PX_CAP: float = 4.5


static func supply_stroke_world_width(world_w: float, zoom: float) -> float:
	return cap_world_width_screen_px(world_w, zoom, SUPPLY_STROKE_SCREEN_PX_CAP)


static func supply_node_world_radius(world_r: float, zoom: float) -> float:
	return cap_world_width_screen_px(world_r, zoom, SUPPLY_NODE_RADIUS_SCREEN_PX_CAP)


static func hover_glow_world_width(world_w: float, zoom: float) -> float:
	return cap_world_width_screen_px(world_w, zoom, HOVER_GLOW_SCREEN_PX_CAP)


static func hover_core_world_width(world_w: float, zoom: float) -> float:
	return cap_world_width_screen_px(world_w, zoom, HOVER_CORE_SCREEN_PX_CAP)


static func battle_banner_node_scale(zoom: float) -> float:
	return BATTLE_BANNER_SCREEN_PX / (float(BATTLE_BANNER_FONT_PX) * maxf(zoom, 0.04))


static func battle_banner_plate_world_size(local_px: float, zoom: float) -> float:
	var lo := local_px * 0.85
	var hi := local_px * 1.15
	return screen_space_world_width(local_px, zoom, lo, hi)


static func unit_sprite_local_scale_for_tex_px(tex_px: float) -> float:
	return UNIT_SPRITE_LOCAL_SCALE * (UNIT_SPRITE_REF_PX / maxf(tex_px, 1.0))


static func unit_scales_consistent(scale_a: float, scale_b: float) -> bool:
	var lo := minf(absf(scale_a), absf(scale_b))
	var hi := maxf(absf(scale_a), absf(scale_b))
	if lo < 0.001:
		return hi < 0.001
	return (hi / lo) <= UNIT_SCALE_CONSISTENCY_MAX_RATIO


## Accurate GIS (~3520): never hide fills at Home/operational (Close/cull blanked
## Europe). Cull fills only when zoomed in close, where pan hitch is worst.
static func cull_fills_on_accurate_board(_t: Tier, zoom: float) -> bool:
	# Use live zoom, not a stale tactical tier left over after zooming back out.
	# Home/strategic stays fully painted; operational+ (>= 0.65) may AABB-cull.
	return zoom >= ACCURATE_FILL_CULL_MIN_ZOOM


static func segment_aabb_intersects_rect(a: Vector2, b: Vector2, rect: Rect2) -> bool:
	var r := Rect2(a, Vector2.ZERO).expand(b)
	return rect.intersects(r)


static func point_in_cull_rect(p: Vector2, rect: Rect2) -> bool:
	return rect.has_point(p)


## Country frontiers follow the *controller* (occupation/capture), not legal owner.
static func live_frontier_tag(controller: String, owner: String) -> String:
	var c := controller.strip_edges().to_upper()
	if not c.is_empty():
		return c
	return owner.strip_edges().to_upper()


## Shared-edge classification for country / coast / internal strokes.
static func frontier_kind(tag_a: String, tag_b: String, a_sea: bool, b_sea: bool) -> String:
	var a := tag_a.strip_edges().to_upper()
	var b := tag_b.strip_edges().to_upper()
	if a_sea and b_sea:
		return ""
	if (a_sea and not b_sea) or (b_sea and not a_sea):
		return "coast"
	if a.is_empty() or b.is_empty():
		return ""
	if a != b:
		return "intl"
	return "internal"


## True when a controller flip on `pid` changes the shared-edge kind vs neighbor.
static func capture_invalidates_shared_edge(
	old_ctrl: String, new_ctrl: String, neighbor_ctrl: String
) -> bool:
	var before := frontier_kind(old_ctrl, neighbor_ctrl, false, false)
	var after := frontier_kind(new_ctrl, neighbor_ctrl, false, false)
	return before != after
