# scripts/map/InfrastructureOverlayLayer.gd
## Infrastructure & Development visual layer.
##
## Renders via a combination of immediate _draw (icons, rings, resources, proposed debug) and
## dedicated toggleable/editable sub-layers (Node2D children):
##   RoadLayer  - Line2D for roads (explicit built_road_neighbors or high infra)
##   RailLayer  - Line2D + ties for rails
##   CityLayer  - ColorRect "buildings" + occasional stubs (grows with dev/factories)
##   SitesLayer - runways (airfields), docks/piers (ports/shipyards) as vector elements
##
## All sub-layers support .visible toggle (R/T/C/Y or F10) and are rebuilt on relevant
## province_data_changed signals (projects, explicit builds via MapManager, special sites).
## Nodes carry meta (province_id etc.) making them inspectable/editable from code or tools.
##
## Designed to be lightweight and sit above the base province map
## but below heavier overlays (Conflict, AgentNetwork, Supply, etc.).

class_name InfrastructureOverlayLayer
extends Node2D

const ProvincePolygonUtil = preload("res://scripts/map/ProvincePolygonUtil.gd")
const RoadTierVisualScript = preload("res://scripts/map/RoadTierVisual.gd")

const _MapPolishFormatters := preload("res://scripts/map/MapPolishFormatters.gd")
const _MapNextListHelpers := preload("res://scripts/map/MapNextListHelpers.gd")

@export var infra_icon_size: float = 16.0
@export var site_icon_size: float = 20.0
@export var construction_ring_radius: float = 24.0
var _resource_tex_cache: Dictionary = {}

# === Phase 1 Map Generation Debug Visualization ===
@export var show_proposed_splits: bool = false  # Only meaningful in debug builds

## Toggleable layers for infrastructure visuals (roads, rails, cities, sites).
## These can be toggled in game/UI/Debug to focus on different map aspects.
## "Editable" via projects in InfrastructureDevelopmentManager which upgrade infra/dev/special sites,
## triggering redraws and visual updates (roads thicken, cities grow, new sites appear with rings).
## Default OFF for clean political readability (HOI-style). Toggle R/T or Infra mapmode.
var show_roads: bool = false
## Edge keys "min_max" on the active supply corridor (bright yellow when G is on).
var _supply_corridor_edges: Dictionary = {}
var show_rails: bool = false
var show_cities: bool = false  # Off by default — toggle C or F10; draw fallback was grey-box spam at playtest zoom.
var show_sites: bool = false  # Off by default on political; enable via Y / Infra mapmode / F10
## Resource goods glyphs — F9 resources mapmode only. Political stays clean fills.
var show_resource_icons: bool = false
var _glyph_map_mode: String = "political"
var _last_draw_zoom: float = -1.0


## Screen-space-bounded world radius for city / rail / supply / site markers.
## Prevents close-zoom world-space blowout into giant blurry rings.
static func clamped_marker_world_radius(
    base_world_r: float,
    zoom: float,
    max_screen_px: float = 12.0,
    min_screen_px: float = 4.0
) -> float:
    var z := maxf(zoom, 0.04)
    var screen_r := clampf(base_world_r * z, min_screen_px, max_screen_px)
    return screen_r / z
var proposed_children: Array = []
var proposed_data_loaded: bool = false
const PROPOSED_SPLIT_PATH := "res://tools/map_generation/output/phase1_europe/proposed_children_geometry.json"

var infrastructure_manager: Node
var special_site_manager: Node
var map_manager: Node
var game_data: Node = null  # for active_riots / pending_research culling (include event pids even if not visible)

# Sub-layers for toggleable/editable infrastructure visuals.
# These are Node2D children holding Line2D / other nodes for roads/rails/cities.
# Toggling: set their .visible
# Editing: add/remove/modify child nodes (e.g. Line2D for a new road).
# Rebuilt on demand via rebuild_*_layer() when data changes (e.g. project complete).
var road_layer: Node2D
var rail_layer: Node2D
var city_layer: Node2D
var sites_layer: Node2D  # For airfields, ports, shipyards etc. as toggleable/editable vector elements (runways, docks) in addition to the icon drawing in _draw.
## Quiet player factory/port/airfield marks. Visible at operational zoom even when show_sites is off.
var industry_layer: Node2D
## IX-1 queued/construction preview. Persistent _draw child — never Line2D churn on zoom.
var spine_preview_layer: Node2D
## Built Bonn–Köln–Leverkusen gold spine. One joined polyline (_draw), not two unjoined segments.
var gold_spine_layer: Node2D

## Era band for sparse 1918 vs default 1936 vs dense 2026+ infra visualization.
var _last_era_band: int = -1
var _infra_rebuild_scheduled: bool = false
var _infra_light_rebuild_scheduled: bool = false
var _road_rebuild_busy: bool = false
var _last_infra_rebuild_msec: int = 0
const INFRA_REBUILD_MIN_INTERVAL_MS := 1200
## ColorRect city nodes (4500+) freeze pan/zoom; _draw fallback is cheaper for playtest.
const BUILD_CITY_NODES := false
const DRAW_CITY_FALLBACK := false  # When BUILD_CITY_NODES off, skip per-province grey rect fallback (was 472×N rects per redraw).
const MAX_LAYER_PROVINCES := 120
const MAX_CITY_BUILDINGS_PER_PROVINCE := 4
const MAX_RAIL_TIES_PER_EDGE := 8
## Ix1SpinePreviewDraw hard caps — a 0/NaN dash step on world GIS cents
## (Köln ~4254,944) froze the windowed canvas and climbed RSS to OOM.
const IX1_PREVIEW_MAX_SEGS := 12
const IX1_PREVIEW_MAX_HATCHES := 8
const IX1_PREVIEW_MIN_STEP := 1.0
const IX1_PREVIEW_DASH := 6.0
const IX1_PREVIEW_GAP := 4.0
var _player_industry_marks: Array = []
var _layer_provs_cache: Dictionary = {}
var _layer_provs_cache_msec: int = 0
const LAYER_PROV_CACHE_MS := 400

## DemoUnitIcon_* is z=28 z_as_relative=false. Owner: units stay on top.
## ROADS-1: road casings z=10 and fills z=11, under BorderLayer 15 and labels.
## Gold spine (23) and spine preview (21) stay above borders (build mode).
const UNIT_COUNTER_Z := 28
const ROAD_CASING_Z := 10
const ROAD_FILL_Z := 11
const ROAD_BELOW_UNITS_Z := 11
const SPINE_BELOW_UNITS_Z := 21
## Joined gold spine sits above highways (24) / Rhine (22) and below DemoUnitIcon (28).
## Generic RoadLayer Line2Ds stay at ROAD_BELOW_UNITS_Z so RX-1 order is unchanged.
## ROADS-1 keeps ROAD_CASING_Z=10 / ROAD_FILL_Z=11 (quiet-guard constants).
const GOLD_SPINE_Z := 25
## HWY-3: tier-2 highways sit above the Rhine (22) so the Ruhr chain
## is not buried under the river. Gold spine stays above highways.
const HIGHWAY_ABOVE_RIVER_Z := 24
const ROAD_EXPLICIT_SCREEN_PX := 7.0
const ROAD_INFERRED_SCREEN_PX := 4.0
## Non-AA filled quads. Close/far stay 16/20 (Play PASS). Mid only is 28/34
## so on-screen gold ≥ 1.8× the mid 12 px highway casing (close gold 16/20; close highway casing 16).
const GOLD_SPINE_SCREEN_PX := 16.0
const GOLD_SPINE_HALO_SCREEN_PX := 20.0
const GOLD_SPINE_MID_SCREEN_PX := 28.0
const GOLD_SPINE_MID_HALO_SCREEN_PX := 34.0
const ROAD_EXPLICIT_COLOR := Color(0.92, 0.62, 0.08, 0.96)
const GOLD_SPINE_HALO_COLOR := Color(0.38, 0.18, 0.02, 0.88)
## RT-1: one _draw node per intact tier. Cache rebuilds only on infra/owner/era/load.
var _road_edge_cache: Array[Dictionary] = []
var _road_candidate_count: int = 0
var _road_shared_border_keys: Dictionary = {}
var _road_shared_border_ready: bool = false
var _road_cache_rebuild_count: int = 0
var _road_tier_draw: Dictionary = {}
var _road_casing_draw: Node2D = null
var _road_bucket: String = "political"
var _road_draw_rings: Array = []
var _road_stub_dropped: Array = []
var _road_component_info_count: int = 0
var _road_geom_apply_count: int = 0
var _road_geom_ready: bool = false
var _hwy3_city_layer: Dictionary = {}
var _hwy3_econ_layer: Dictionary = {}
var _hwy3_layers_ready: bool = false
var _hwy3_city_source: String = "json"
var _hwy3_graph_rows: Array = []
## HWY-3 hub-route snapshot. Keyed on era / owner / infra / built roads / city source.
## Supply toggle restyles this snapshot; it does not re-walk adjacency or re-route.
var _hwy3_cached_input_key: String = ""
var _hwy3_cached_rows: Array[Dictionary] = []
var _hwy3_route_compute_count: int = 0
var _hwy3_styling_pass_count: int = 0
## Supply flag last passed to corridor styling. L calls set_show_roads(false)
## while roads are already off. Returning before hwy3_cache_hit then skips a
## supply change, so a forced-false hit flag never recomputes hub routes.
var _hwy3_styled_supply_on: bool = false
var _hwy3_styled_supply_valid: bool = false
var _hub_label_layer: CanvasLayer = null
var _hub_labels: Dictionary = {}

func _ready():
    infrastructure_manager = get_node_or_null("/root/InfrastructureDevelopmentManager")
    special_site_manager = get_node_or_null("/root/SpecialSiteManager")
    map_manager = get_node_or_null("/root/MapManager")
    if typeof(GameData) != TYPE_NIL:
        game_data = GameData
    z_index = 8

    add_to_group("infrastructure_overlay")

    # Setup sub-layers as children (for true layer toggling and node-based editing)
    _ensure_sub_layers()

    if map_manager and map_manager.has_signal("province_data_changed"):
        if not map_manager.province_data_changed.is_connected(_on_province_data_changed):
            map_manager.province_data_changed.connect(_on_province_data_changed)

    if typeof(TimeManager) != TYPE_NIL:
        if TimeManager.has_signal("game_year_advanced") and not TimeManager.game_year_advanced.is_connected(_on_game_year_advanced):
            TimeManager.game_year_advanced.connect(_on_game_year_advanced)

    call_deferred("refresh_all")
    # Do NOT auto-load proposed Phase1 split JSON on F5 — that data is map-gen debug only.
    # Load on demand when show_proposed_splits is toggled (F10 / Debug).
    call_deferred("rebuild_all_infra_layers")  # initial build of road/rail/city nodes

    # Apply initial visibility to sub-layers (node children handle drawing when visible)
    _apply_layer_visibilities()

    set_process(true)  # track zoom to auto-show/hide detail layers (roads at mid zoom, sites/cities at high zoom) so you can see buildings/roads when zoomed in to a province

func _ensure_sub_layers():
    if road_layer == null:
        road_layer = get_node_or_null("RoadLayer")
        if road_layer == null:
            road_layer = Node2D.new()
            road_layer.name = "RoadLayer"
            road_layer.z_as_relative = false
            road_layer.z_index = ROAD_FILL_Z
            add_child(road_layer)
    if road_layer != null:
        road_layer.z_as_relative = false
        road_layer.z_index = ROAD_FILL_Z
    if rail_layer == null:
        rail_layer = get_node_or_null("RailLayer")
        if rail_layer == null:
            rail_layer = Node2D.new()
            rail_layer.name = "RailLayer"
            rail_layer.z_index = 2
            add_child(rail_layer)
    if city_layer == null:
        city_layer = get_node_or_null("CityLayer")
        if city_layer == null:
            city_layer = Node2D.new()
            city_layer.name = "CityLayer"
            city_layer.z_index = 3
            add_child(city_layer)
    if sites_layer == null:
        sites_layer = get_node_or_null("SitesLayer")
        if sites_layer == null:
            sites_layer = Node2D.new()
            sites_layer.name = "SitesLayer"
            sites_layer.z_index = 4
            add_child(sites_layer)
    if industry_layer == null:
        industry_layer = get_node_or_null("PlayerIndustryMarks")
        if industry_layer == null:
            industry_layer = IndustryMarksDraw.new()
            industry_layer.name = "PlayerIndustryMarks"
            industry_layer.z_index = 5
            add_child(industry_layer)
    if spine_preview_layer == null:
        spine_preview_layer = get_node_or_null("Ix1SpinePreview")
        if spine_preview_layer == null:
            spine_preview_layer = Ix1SpinePreviewDraw.new()
            spine_preview_layer.name = "Ix1SpinePreview"
            spine_preview_layer.z_as_relative = false
            spine_preview_layer.z_index = SPINE_BELOW_UNITS_Z
            add_child(spine_preview_layer)
    if spine_preview_layer != null:
        spine_preview_layer.z_as_relative = false
        spine_preview_layer.z_index = SPINE_BELOW_UNITS_Z
    if gold_spine_layer == null:
        gold_spine_layer = get_node_or_null("Ix1GoldSpine")
        if gold_spine_layer == null:
            gold_spine_layer = Ix1GoldSpineDraw.new()
            gold_spine_layer.name = "Ix1GoldSpine"
            gold_spine_layer.z_as_relative = false
            gold_spine_layer.z_index = GOLD_SPINE_Z
            add_child(gold_spine_layer)
    if gold_spine_layer != null:
        gold_spine_layer.z_as_relative = false
        gold_spine_layer.z_index = GOLD_SPINE_Z
    _ensure_road_tier_draw_nodes()

func _apply_layer_visibilities():
    _update_sub_layer_visibilities()

func _process(_delta: float) -> void:
    # Only recompute sub-layer visibility every few frames (was every frame on world_full).
    _update_strait_hover()
    if Engine.get_process_frames() % 8 != 0:
        return
    _update_sub_layer_visibilities()

func _update_sub_layer_visibilities() -> void:
    var z := _get_current_zoom()
    # Zoom thresholds so that at the test's initial auto-frame (~0.40) the layers are visible,
    # but they hide when zoomed far out (you zoom in to province to see fine roads/buildings/sites).
    # User toggles still control the "enabled" state.
    # Operational zoom: roads appear earlier so arteries are readable without deep zoom.
    # World-class pass: slightly earlier road/rail visibility for theater-scale reading.
    if road_layer:
        # RT-1: intact tiers read on the political map (pilot NUTS3), not Infra-only.
        # Explicit spines still force the layer on. Zoom never rebuilds the cache.
        road_layer.visible = (
            show_roads or _road_layer_has_explicit_lines() or not _road_edge_cache.is_empty()
        ) and z > 0.10
        _sync_road_tier_draw_zoom(z)
        _apply_screen_space_road_widths()
        _sync_hub_city_labels()
    if spine_preview_layer:
        # Visibility only — never rebuild/create nodes on zoom (silent-exit class).
        var prev_state := str(spine_preview_layer.get("state"))
        spine_preview_layer.visible = prev_state in ["queued", "construction"] and z > 0.10
    if gold_spine_layer:
        var gold_built := bool(gold_spine_layer.get("built"))
        gold_spine_layer.visible = gold_built and z > 0.10
        if gold_spine_layer.has_method("redraw_gold_spine"):
            gold_spine_layer.call("redraw_gold_spine")
    if rail_layer:
        rail_layer.visible = show_rails and z > 0.14
    if city_layer or sites_layer:
        # Dense GIS boards: cities/factories only at operational zoom (plan A3 LOD).
        var board_n := 0
        if map_manager and map_manager.has_method("get_province_count"):
            board_n = int(map_manager.get_province_count())
        const MapZoomLODScript = preload("res://scripts/map/MapZoomLOD.gd")
        if city_layer:
            var city_z := float(MapZoomLODScript.city_marker_min_zoom_for_board(board_n))
            city_layer.visible = show_cities and z > city_z
        if sites_layer:
            var site_z := float(MapZoomLODScript.site_marker_min_zoom_for_board(board_n))
            sites_layer.visible = show_sites and z > site_z
            if industry_layer:
                # Quiet player industry: tactical or Infra mapmode only — not a GER carpet at Europe zoom.
                var infra_mode := false
                var mr = get_tree().get_first_node_in_group("map_renderer") if get_tree() else null
                if mr != null:
                    infra_mode = str(mr.get("current_map_mode")) == "infra"
                industry_layer.visible = infra_mode or z > 1.55
    elif sites_layer:
        sites_layer.visible = show_sites and z > 0.32
        if industry_layer:
            industry_layer.visible = z > 0.32
    elif industry_layer:
        industry_layer.visible = z > 0.32
    if absf(z - _last_draw_zoom) > 0.008:
        _last_draw_zoom = z
        queue_redraw()
    _maybe_rebuild_for_era_change()


func _get_map_year() -> int:
    if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_current_year"):
        return int(TimeManager.get_current_year())
    return 1936


func _get_era_band(year: int) -> int:
    if year <= 1924:
        return 0  # sparse interwar / 1918
    if year >= 2000:
        return 2  # modern dense network
    return 1  # 1925–1999 baseline (1936 theater default)


## Thresholds and colors for era-appropriate road/rail/city density (same geometry, different visual era).
func _get_era_infra_profile() -> Dictionary:
    var year := _get_map_year()
    var band := _get_era_band(year)
    match band:
        0:
            return {
                "label": "sparse_1918",
                "year": year,
                "road_infra_min": 5.0,
                "rail_infra_min": 9.0,
                "city_dev_min": 5.0,
                "road_width_explicit": 2.0,
                "road_width_implicit": 1.0,
                "road_color_explicit": Color(0.52, 0.46, 0.36, 0.72),
                "road_color_implicit": Color(0.58, 0.52, 0.42, 0.45),
                "rail_color": Color(0.28, 0.24, 0.22, 0.75),
                "rail_width": 1.8,
                "rail_tie_step": 45.0,
            }
        2:
            return {
                "label": "dense_2026",
                "year": year,
                "road_infra_min": 2.0,
                "rail_infra_min": 4.0,
                "city_dev_min": 2.0,
                "road_width_explicit": 4.0,
                "road_width_implicit": 2.5,
                "road_color_explicit": Color(0.32, 0.34, 0.38, 0.92),
                "road_color_implicit": Color(0.38, 0.40, 0.44, 0.78),
                "rail_color": Color(0.12, 0.14, 0.18, 0.95),
                "rail_width": 3.0,
                "rail_tie_step": 22.0,
            }
        _:
            return {
                "label": "standard_1936",
                "year": year,
                "road_infra_min": 3.0,
                "rail_infra_min": 6.0,
                "city_dev_min": 3.0,
                "road_width_explicit": 3.6,
                "road_width_implicit": 2.0,
                "road_color_explicit": Color(0.42, 0.36, 0.28, 0.92),
                "road_color_implicit": Color(0.45, 0.40, 0.32, 0.72),
                "rail_color": Color(0.18, 0.20, 0.28, 0.95),
                "rail_width": 2.9,
                "rail_tie_step": 28.0,
            }


func _maybe_rebuild_for_era_change() -> void:
    var band := _get_era_band(_get_map_year())
    if band == _last_era_band:
        return
    _last_era_band = band
    rebuild_all_infra_layers()


func _on_game_year_advanced(_year: int) -> void:
    _maybe_rebuild_for_era_change()


## Public readout for harness / inspector (1918 sparse vs 1936 vs 2026 dense).
func get_era_infra_profile() -> Dictionary:
    return _get_era_infra_profile()


## RT-1: same formula as _rebuild_road_layer_inner (visual only).
static func road_tier_for_edge(avg_infra: float, era_profile: Dictionary, explicit: bool) -> int:
    return RoadTierVisualScript.road_tier_for_edge(avg_infra, era_profile, explicit)


static func road_edge_passes_sanity(
    distance: float,
    share_border_known: bool,
    share_border: bool,
    centroid_cap: float = 11.0,
) -> bool:
    return RoadTierVisualScript.road_edge_passes_sanity(
        distance, share_border_known, share_border, centroid_cap
    )


## Pure year→band helper (testable without TimeManager).
static func era_band_for_year(year: int) -> int:
    if year <= 1924:
        return 0
    if year >= 2000:
        return 2
    return 1


## Pure year→profile (mirrors match in _get_era_infra_profile; no TimeManager).
static func era_infra_profile_for_year(year: int) -> Dictionary:
    var band := era_band_for_year(year)
    match band:
        0:
            return {
                "label": "sparse_1918",
                "year": year,
                "band": 0,
                "road_infra_min": 5.0,
                "rail_infra_min": 9.0,
                "city_dev_min": 5.0,
                "road_width_explicit": 2.0,
                "road_width_implicit": 1.0,
                "rail_width": 1.8,
                "rail_tie_step": 45.0,
            }
        2:
            return {
                "label": "dense_2026",
                "year": year,
                "band": 2,
                "road_infra_min": 2.0,
                "rail_infra_min": 4.0,
                "city_dev_min": 2.0,
                "road_width_explicit": 4.0,
                "road_width_implicit": 2.5,
                "rail_width": 3.0,
                "rail_tie_step": 22.0,
            }
        _:
            return {
                "label": "standard_1936",
                "year": year,
                "band": 1,
                "road_infra_min": 3.0,
                "rail_infra_min": 6.0,
                "city_dev_min": 3.0,
                "road_width_explicit": 3.6,
                "road_width_implicit": 2.0,
                "rail_width": 2.9,
                "rail_tie_step": 28.0,
            }

# Simple view culling helper: only consider provinces near the current camera for node population.
# Enhanced for perf/scale: also force-include "active" provinces (player/major owned, border-ish via adj, high pop/econ if data, + crucially GameData active_riots / pending research ethics pids).
# Keeps draw/node count low for 50T scale while event visuals (riots) always show when active.
func _get_visible_provinces() -> Dictionary:
    if map_manager == null:
        return {}
    var cam := get_viewport().get_camera_2d()
    var all: Dictionary = map_manager.get_all_provinces()
    var visible := {}
    if cam == null:
        # fallback but still apply event culling if possible
        visible = all.duplicate()
    else:
        var center := cam.get_screen_center_position()
        var radius: float = 1200.0 / max(_get_current_zoom(), 0.1)  # larger radius when zoomed out
        for pid in all:
            var p = all[pid]
            # Use safe centroid from MapManager (Province Resource has .coordinates, not .center; avoids "Invalid access on Resource (Province)")
            var pc: Vector2 = map_manager.get_province_centroid(pid) if map_manager else Vector2.ZERO
            if p and pc.distance_to(center) < radius:
                visible[pid] = p
        # also include direct neighbors of visible for connections that cross the edge
        var adj = map_manager.get_adjacency_system()
        if adj:
            for pid in visible.keys():
                for nb in adj.get_land_neighbors(pid):
                    if all.has(nb) and not visible.has(nb):
                        visible[nb] = all[nb]
    # Perf culling enhancement: force active event provinces (riots from GameData, pending research tags' capitals or owned) + majors/player for 50T scale (skip rand light provinces)
    if game_data and game_data.has_method("get_provinces_with_active_riots"):
        for pid in game_data.get_provinces_with_active_riots():
            if all.has(pid) and not visible.has(pid):
                visible[pid] = all[pid]
    if game_data and game_data.has_method("get_tags_with_pending_research"):
        for tag in game_data.get_tags_with_pending_research():
            if map_manager and map_manager.has_method("get_provinces_by_owner"):
                for opid in map_manager.call("get_provinces_by_owner", tag):
                    if all.has(opid) and not visible.has(opid):
                        visible[opid] = all[opid]
    # Always include at least player tag if known (assume GER as default major for evidence)
    var player_tags := ["GER", "FRA", "ENG", "SOV"]
    for ptag in player_tags:
        if map_manager and map_manager.has_method("get_provinces_by_owner"):
            for pp in map_manager.call("get_provinces_by_owner", ptag):
                if all.has(pp) and not visible.has(pp):
                    visible[pp] = all[pp]
                    if visible.size() > 80: break  # cap for headless perf
    return visible


## Stable province set for road/rail/city node layers (never depends on camera — pan/zoom must not trigger rebuild storms).
func _get_provinces_for_layers() -> Dictionary:
    if map_manager == null:
        return {}
    var now_ms := Time.get_ticks_msec()
    if not _layer_provs_cache.is_empty() and now_ms - _layer_provs_cache_msec < LAYER_PROV_CACHE_MS:
        return _layer_provs_cache
    var all: Dictionary = map_manager.get_all_provinces()
    var out: Dictionary = {}
    # Always keep the IX-1 corridor so Bonn–Köln–Leverkusen explicit edges paint
    # even if major-owner culling drops them. Essen 710403 stays off-spine.
    for spine_pid in [710416, 710417, 710418]:
        if all.has(spine_pid):
            out[spine_pid] = all[spine_pid]
    var major_tags: Array[String] = ["GER", "FRA", "ENG", "SOV", "USA", "ITA", "POL", "JAP"]
    for tag in major_tags:
        if out.size() >= MAX_LAYER_PROVINCES:
            break
        if map_manager.has_method("get_provinces_by_owner"):
            for pid in map_manager.get_provinces_by_owner(tag):
                if out.size() >= MAX_LAYER_PROVINCES:
                    break
                if all.has(pid) and not out.has(pid):
                    out[pid] = all[pid]
    if game_data and game_data.has_method("get_provinces_with_active_riots"):
        for pid in game_data.get_provinces_with_active_riots():
            if all.has(pid):
                out[pid] = all[pid]
    if out.size() < MAX_LAYER_PROVINCES:
        var ranked: Array[Dictionary] = []
        for pid in all:
            var p: Province = all[pid]
            if p == null or p.is_sea or out.has(pid):
                continue
            ranked.append({
                "pid": pid,
                "score": p.development_level + p.factories * 2 + int(p.infrastructure),
            })
        ranked.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
            return int(a.get("score", 0)) > int(b.get("score", 0))
        )
        for entry in ranked:
            if out.size() >= MAX_LAYER_PROVINCES:
                break
            var pick_pid: int = int(entry.get("pid", -1))
            if all.has(pick_pid):
                out[pick_pid] = all[pick_pid]
    _layer_provs_cache = out
    _layer_provs_cache_msec = now_ms
    return out

## Rebuild the road layer using explicit built roads from provinces (or fallback to infra level).
## Call this after any "build road" decision or project complete.
func rebuild_road_layer():
    if _road_rebuild_busy:
        return
    _road_rebuild_busy = true
    _rebuild_road_layer_inner()
    _road_rebuild_busy = false


func _rebuild_road_layer_inner() -> void:
    if road_layer == null:
        _ensure_sub_layers()
    if road_layer == null:
        return
    _road_cache_rebuild_count += 1
    _ensure_road_tier_draw_nodes()
    # Keep the three RoadTierDraw nodes. Free only per-edge Line2D leftovers
    # (explicit lookup stubs + supply glow). Never rebuild those draw nodes on zoom.

    if map_manager == null:
        _clear_road_line2d_children()
        _apply_road_tier_cache([])
        return

    var supply_on: bool = _read_supply_on()
    var mr: Node = _map_renderer_or_null()
    # HWY3_SUPPLY_TOGGLE_CACHE: reuse hub routes when era/owner/infra/built/city match.
    var hwy3_key: String = _hwy3_route_input_key()
    var hwy3_cache_hit: bool = (
        not hwy3_key.is_empty()
        and hwy3_key == _hwy3_cached_input_key
        and not _hwy3_cached_rows.is_empty()
    )
    if hwy3_cache_hit:
        ## L toggle: reuse the demoted snapshot + already-built chains. Do not
        ## re-walk rings or rebuild the highway graph.
        _road_edge_cache = _hwy3_cached_rows
        _road_candidate_count = _road_edge_cache.size()
        _apply_hwy3_corridor_styling(supply_on)
        refresh_ix1_gold_spine()
        if (not _road_edge_cache.is_empty() or road_layer.get_child_count() > 0) and _get_current_zoom() > 0.10:
            road_layer.visible = true
        return

    _clear_road_line2d_children()

    var provinces: Dictionary = _get_provinces_for_road_cache()
    var adjacency = map_manager.get_adjacency_system()
    if adjacency == null or provinces.is_empty():
        _apply_road_tier_cache([])
        return

    var era: Dictionary = _get_era_infra_profile()
    _ensure_hwy3_layers()
    _ensure_road_shared_border_keys(provinces)

    var cache: Array[Dictionary] = []
    var graph_rows: Array = []
    var drawn := {}
    var walk: Dictionary = provinces
    if map_manager.has_method("get_all_provinces"):
        var all_land: Dictionary = map_manager.get_all_provinces()
        if not all_land.is_empty():
            walk = all_land
    for pid in walk:
        var p: Province = walk[pid]
        if p == null or p.is_sea:
            continue
        var neighbors = adjacency.get_land_neighbors(pid)
        var c1: Vector2 = map_manager.get_province_centroid(pid)
        if c1 == Vector2.ZERO:
            c1 = p.coordinates
        for nid in neighbors:
            if not walk.has(nid):
                continue
            var key := RoadTierVisualScript.edge_key(int(pid), int(nid))
            if drawn.has(key):
                continue
            drawn[key] = true
            var n: Province = walk.get(nid)
            if n == null or n.is_sea:
                continue
            var has_explicit: bool = (nid in p.built_road_neighbors) or (pid in (n.built_road_neighbors if n else []))
            var avg_infra: float = (p.infrastructure + n.infrastructure) / 2.0
            var c2: Vector2 = map_manager.get_province_centroid(nid)
            if c2 == Vector2.ZERO:
                c2 = n.coordinates
            var nuts_paint: bool = (
                show_roads
                or (
                    RoadTierVisualScript.is_nuts3_pid(int(pid))
                    and RoadTierVisualScript.is_nuts3_pid(int(nid))
                )
            )
            var on_corridor := _edge_on_supply_corridor(int(pid), int(nid), mr)
            # ROADS-1: L-on keeps the full trunk under the supply fill. Do not
            # drop non-corridor edges (that was the old hide-under-supply filter).
            # HWY-3: Supply mode does not drop edges here — hub routes are independent of L.
            var tier: int = RoadTierVisualScript.road_tier_for_edge(avg_infra, era, has_explicit)
            var w1: float = RoadTierVisualScript.province_weight(
                float(p.infrastructure), float(p.development_level), float(p.population)
            )
            var w2: float = RoadTierVisualScript.province_weight(
                float(n.infrastructure), float(n.development_level), float(n.population)
            )
            var entry: Dictionary = {
                "p1": int(pid),
                "p2": int(nid),
                "c1": c1,
                "c2": c2,
                "tier": tier,
                "display_tier": tier,
                "avg_infra": avg_infra,
                "explicit": has_explicit,
                "corridor": on_corridor,
                "weight": (w1 + w2) * 0.5,
                "w1": w1,
                "w2": w2,
            }
            # Routing: NUTS–NUTS still sanity-filtered (no fake long hops). RoW/US
            # land adjacencies are included so major trunks can leave Europe.
            # Political paint stays NUTS3 + explicit — no world carpet.
            # Supply mode does not drop edges here — hub routes are independent
            # of L. Corridor glow is applied after assign.
            var route_ok: bool = true
            if nuts_paint and not has_explicit:
                route_ok = _road_edge_passes_filter(int(pid), int(nid), c1, c2)
                if not route_ok and (_hwy3_pid_is_city_hub(int(pid)) or _hwy3_pid_is_city_hub(int(nid))):
                    route_ok = true
            if route_ok:
                graph_rows.append(entry.duplicate())
            var paint_ok: bool = has_explicit or nuts_paint
            if paint_ok and not has_explicit:
                paint_ok = _road_edge_passes_filter(int(pid), int(nid), c1, c2)
            if paint_ok:
                cache.append(entry)
                if has_explicit:
                    _add_explicit_lookup_line(c1, c2, int(pid), int(nid), tier, on_corridor)
    _paint_explicit_ix1_spine_if_missing(provinces, drawn, cache)
    _road_candidate_count = cache.size()
    var seen_graph: Dictionary = {}
    for g_v in graph_rows:
        if typeof(g_v) == TYPE_DICTIONARY:
            var g_row: Dictionary = g_v
            seen_graph[RoadTierVisualScript.edge_key(int(g_row.get("p1", 0)), int(g_row.get("p2", 0)))] = true
    for cand_v in cache:
        if typeof(cand_v) != TYPE_DICTIONARY:
            continue
        var cand_row: Dictionary = cand_v
        var ck: String = RoadTierVisualScript.edge_key(int(cand_row.get("p1", 0)), int(cand_row.get("p2", 0)))
        if seen_graph.has(ck):
            continue
        graph_rows.append(cand_row.duplicate())
        seen_graph[ck] = true
    var trunk: Array = RoadTierVisualScript.select_trunk_edges(cache)
    cache.clear()
    for trunk_v in trunk:
        if typeof(trunk_v) == TYPE_DICTIONARY:
            cache.append(trunk_v)
    _assign_display_tiers(cache, graph_rows)
    _demote_orphan_highway_stubs(cache)
    _hwy3_cached_input_key = hwy3_key
    _hwy3_cached_rows = _clone_hwy3_rows(cache)
    var deg: Dictionary = RoadTierVisualScript.degree_stats(cache)
    var tri: int = RoadTierVisualScript.count_undirected_triangles(cache)
    var hwy_st: Dictionary = RoadTierVisualScript._hwy1_component_stats(cache)
    print(
        "EOA_RT1_TRUNK who=overlay candidates=%d trunk=%d triangles=%d max_deg=%d avg_deg=%.2f highways=%d hwy_components=%d hwy_singletons=%d"
        % [
            _road_candidate_count,
            cache.size(),
            tri,
            int(deg.get("max", 0)),
            float(deg.get("avg", 0.0)),
            _count_display_highways(cache),
            int(hwy_st.get("components", 0)),
            int(hwy_st.get("singletons", 0)),
        ]
    )
    _apply_road_tier_cache(cache)
    _apply_hwy3_corridor_styling(supply_on)
    refresh_ix1_gold_spine()
    if (not cache.is_empty() or road_layer.get_child_count() > 0) and _get_current_zoom() > 0.10:
        road_layer.visible = true


func _paint_explicit_ix1_spine_if_missing(provinces: Dictionary, drawn: Dictionary, cache: Array[Dictionary]) -> void:
    if road_layer == null or map_manager == null:
        return
    for pid in [710416, 710417, 710418]:
        var p: Province = provinces.get(pid) as Province
        if p == null:
            p = map_manager.get_province(pid) if map_manager.has_method("get_province") else null
        if p == null:
            continue
        var c1: Vector2 = map_manager.get_province_centroid(pid)
        if c1 == Vector2.ZERO:
            c1 = p.coordinates
        for nid in p.built_road_neighbors:
            var key := "%d_%d" % [mini(pid, nid), maxi(pid, nid)]
            if drawn.has(key):
                continue
            drawn[key] = true
            var n: Province = provinces.get(nid) as Province
            if n == null and map_manager.has_method("get_province"):
                n = map_manager.get_province(nid)
            if n == null:
                continue
            var c2: Vector2 = map_manager.get_province_centroid(nid)
            if c2 == Vector2.ZERO:
                c2 = n.coordinates
            _add_explicit_lookup_line(c1, c2, int(pid), int(nid), 2, false)
            cache.append({
                "p1": int(pid),
                "p2": int(nid),
                "c1": c1,
                "c2": c2,
                "tier": 2,
                "display_tier": 2,
                "avg_infra": 10.0,
                "explicit": true,
                "corridor": false,
            })


## Pixel-guard / inspector: paint the built Bonn–Köln–Leverkusen gold spine
## even if the layer cull missed the edges. View-only; does not change sim.
## The readable stroke is the joined Ix1GoldSpineDraw polyline (round joins/caps,
## screen-pixel width). Per-edge Line2Ds stay for find_road_node / IX-1 reports.
func force_paint_ix1_gold_spine() -> int:
    _ensure_sub_layers()
    if road_layer == null or map_manager == null:
        return 0
    var pairs: Array = [[710416, 710417], [710417, 710418]]
    var painted := 0
    for pair in pairs:
        var a := int(pair[0])
        var b := int(pair[1])
        var c1: Vector2 = map_manager.get_province_centroid(a)
        var c2: Vector2 = map_manager.get_province_centroid(b)
        if c1 == Vector2.ZERO or c2 == Vector2.ZERO:
            continue
        var existing := road_layer.get_node_or_null("Rx1GoldSpine_%d_%d" % [a, b])
        if existing is Line2D:
            var el := existing as Line2D
            el.points = PackedVector2Array([c1, c2])
            el.default_color = ROAD_EXPLICIT_COLOR
            el.width = _road_world_width(ROAD_EXPLICIT_SCREEN_PX)
            el.begin_cap_mode = Line2D.LINE_CAP_ROUND
            el.end_cap_mode = Line2D.LINE_CAP_ROUND
            el.joint_mode = Line2D.LINE_JOINT_ROUND
            el.visible = false
            el.z_as_relative = false
            el.z_index = ROAD_BELOW_UNITS_Z
            el.set_meta("p1", a)
            el.set_meta("p2", b)
            el.set_meta("explicit", true)
            painted += 1
            continue
        var line := Line2D.new()
        line.name = "Rx1GoldSpine_%d_%d" % [a, b]
        line.points = PackedVector2Array([c1, c2])
        line.antialiased = true
        line.visible = false
        line.default_color = ROAD_EXPLICIT_COLOR
        line.width = _road_world_width(ROAD_EXPLICIT_SCREEN_PX)
        line.begin_cap_mode = Line2D.LINE_CAP_ROUND
        line.end_cap_mode = Line2D.LINE_CAP_ROUND
        line.joint_mode = Line2D.LINE_JOINT_ROUND
        line.z_as_relative = false
        line.z_index = ROAD_BELOW_UNITS_Z
        line.set_meta("p1", a)
        line.set_meta("p2", b)
        line.set_meta("explicit", true)
        line.set_meta("rx1_gold_spine", true)
        road_layer.add_child(line)
        painted += 1
    road_layer.visible = true
    _apply_screen_space_road_widths()
    refresh_ix1_gold_spine(true)
    return painted


func _ix1_gold_spine_centroids() -> Dictionary:
    var cents: Dictionary = {}
    if map_manager == null:
        return cents
    for spine_pid in [710416, 710417, 710418]:
        var c: Vector2 = Vector2.ZERO
        if map_manager.has_method("get_province_centroid"):
            c = map_manager.get_province_centroid(spine_pid)
        if c == Vector2.ZERO and map_manager.has_method("get_province"):
            var p: Province = map_manager.get_province(spine_pid)
            if p != null:
                c = p.coordinates
        cents[spine_pid] = c
    return cents


func _ix1_gold_spine_edges_present() -> bool:
    if find_road_node(710417, 710416) != null and find_road_node(710417, 710418) != null:
        return true
    if map_manager == null or not map_manager.has_method("get_province"):
        return false
    var p: Province = map_manager.get_province(710417)
    if p == null:
        return false
    return (710416 in p.built_road_neighbors) and (710418 in p.built_road_neighbors)


## One joined Bonn→Köln→Leverkusen gold polyline. force=true is the pixel-guard path.
func ix1_spine_end_labels_visible() -> bool:
    if gold_spine_layer == null:
        return false
    return bool(gold_spine_layer.get("end_labels_visible"))


func refresh_ix1_gold_spine(force: bool = false) -> int:
    _ensure_sub_layers()
    if gold_spine_layer == null:
        return 0
    var cents: Dictionary = _ix1_gold_spine_centroids()
    var built := force or _ix1_gold_spine_edges_present()
    var ok := 0
    for spine_pid in [710416, 710417, 710418]:
        var c: Vector2 = cents.get(spine_pid, Vector2.ZERO)
        if typeof(c) == TYPE_VECTOR2 and c != Vector2.ZERO:
            ok += 1
    if ok < 3:
        built = false
    if gold_spine_layer.has_method("setup_gold_spine"):
        gold_spine_layer.call("setup_gold_spine", cents, built)
    var z := _get_current_zoom()
    if not is_finite(z):
        z = 1.0
    gold_spine_layer.visible = built and z > 0.10
    return ok if built else 0

## Similar for rails - higher threshold, distinct style (e.g. dashed via multiple segments or color)
func rebuild_rail_layer():
    if rail_layer == null:
        _ensure_sub_layers()
    var kids = rail_layer.get_children()
    for k in kids:
        rail_layer.remove_child(k)
        k.queue_free()

    if not show_rails:
        return

    if map_manager == null:
        return

    var provinces = _get_provinces_for_layers()
    var adjacency = map_manager.get_adjacency_system()
    if adjacency == null or provinces.is_empty():
        return

    var era: Dictionary = _get_era_infra_profile()
    var rail_min: float = float(era.get("rail_infra_min", 6.0))
    var tie_step: float = float(era.get("rail_tie_step", 30.0))

    var drawn := {}
    for pid in provinces:
        var p: Province = provinces[pid]
        if p == null or p.is_sea:
            continue
        var neighbors = adjacency.get_land_neighbors(pid)
        var c1 = map_manager.get_province_centroid(pid)
        for nid in neighbors:
            if not provinces.has(nid):
                continue
            var key = "%d_%d" % [min(pid, nid), max(pid, nid)]
            if drawn.has(key):
                continue
            drawn[key] = true
            var n: Province = provinces.get(nid)
            if n == null or n.is_sea:
                continue
            var has_explicit = (nid in p.built_rail_neighbors) or (pid in (n.built_rail_neighbors if n else []))
            var avg_infra = (p.infrastructure + n.infrastructure) / 2.0
            if not has_explicit and avg_infra < rail_min:
                continue
            var c2 = map_manager.get_province_centroid(nid)
            var line := Line2D.new()
            line.points = [c1, c2]
            line.width = float(era.get("rail_width", 2.5))
            line.default_color = era.get("rail_color", Color(0.2, 0.2, 0.25, 0.9))
            line.z_index = 2
            line.set_meta("p1", pid)
            line.set_meta("p2", nid)
            line.set_meta("explicit", has_explicit)
            rail_layer.add_child(line)
            # Simple ties for rail look. Cap hard — a 0/NaN tie_step used to
            # allocate unbounded Line2D children (windowed OOM class).
            var dist = c1.distance_to(c2)
            if not is_finite(dist) or dist < 1.0:
                continue
            var safe_step := maxf(float(tie_step), 8.0)
            var steps = clampi(maxi(2, int(dist / safe_step)), 2, MAX_RAIL_TIES_PER_EDGE)
            for s in range(1, steps):
                var t = float(s) / steps
                var mid = c1.lerp(c2, t)
                var perp = (c2 - c1).normalized().rotated(PI/2) * 5
                var tie := Line2D.new()
                tie.points = [mid - perp, mid + perp]
                tie.width = 1.5
                tie.default_color = Color(0.15, 0.15, 0.18, 0.8)
                tie.z_index = 2
                rail_layer.add_child(tie)

## City/urban layer: populates Node2D children (ColorRect building proxies) so the layer is fully
## toggleable (.visible) and editable (add/remove/modify per-province building nodes, attach metadata).
## We still keep a fallback/improved _draw_cities for cases where sub-layer is empty or for very dense detail.
func rebuild_city_layer():
    if city_layer == null:
        _ensure_sub_layers()
    var kids = city_layer.get_children()
    for k in kids:
        city_layer.remove_child(k)
        k.queue_free()

    if not show_cities or not BUILD_CITY_NODES:
        return

    if map_manager == null:
        return

    var provinces = _get_provinces_for_layers()
    var era: Dictionary = _get_era_infra_profile()
    var city_dev_min: float = float(era.get("city_dev_min", 3.0))
    for pid in provinces:
        var p: Province = provinces[pid]
        if p == null or p.is_sea:
            continue
        var center = map_manager.get_province_centroid(pid)
        var dev = p.development_level
        var fact = p.factories
        if dev < city_dev_min:
            continue
        var pop_factor = clampf(p.population / 500000.0, 0.5, 4.0)
        var num = mini(MAX_CITY_BUILDINGS_PER_PROVINCE, min(10, int(2 + dev * 0.8 + fact * 0.3 + pop_factor)))
        for i in range(num):
            var angle = (i * 2.3) + (pid % 5) * 0.5
            var dist = 4.0 + (i % 4) * 2.5 + (2.0 if dev > 6 else 0.0)
            var off = Vector2(cos(angle), sin(angle)) * dist
            var bsize = 2.5 + (dev / 4.0) + (1.0 if fact > 2 else 0.0)
            var bcol = Color(0.22, 0.22, 0.26, 0.65 + (dev * 0.02))
            if fact > 3:
                bcol = Color(0.18, 0.20, 0.25, 0.75)
            var b := ColorRect.new()
            b.size = Vector2(bsize, bsize)
            b.position = center + off - Vector2(bsize * 0.5, bsize * 0.5)
            b.color = bcol
            b.set_meta("province_id", pid)
            b.set_meta("building_index", i)
            city_layer.add_child(b)
            # occasional road stub from the building cluster
            if i % 3 == 0 and dev > 4:
                var stub_dir = off.normalized() * (bsize + 3)
                var stub := Line2D.new()
                stub.points = [center + off, center + off + stub_dir * 0.6]
                stub.width = 1.0
                stub.default_color = Color(0.35, 0.33, 0.30, 0.4)
                stub.z_index = 3
                city_layer.add_child(stub)

## Sites layer: vector elements for special infrastructure (airfields = runways, ports = docks/anchors, etc.).
## These sit on their own toggleable Node2D child so they can be edited (add/remove Line2D shapes) independently
## of the fancy unicode icon + ring drawing that stays in _draw for readability.
func rebuild_sites_layer():
    if sites_layer == null:
        _ensure_sub_layers()
    var kids = sites_layer.get_children()
    for k in kids:
        sites_layer.remove_child(k)
        k.queue_free()
    _player_industry_marks = []

    if map_manager == null:
        return

    var player := _living_player_tag()
    var provinces = _get_provinces_for_layers()
    for pid in provinces:
        var p: Province = provinces[pid]
        if p == null or p.is_sea:
            continue
        var center = map_manager.get_province_centroid(pid)
        var has_air := false
        var has_port := false
        var has_factory := false
        var has_refinery := false
        for site in p.special_sites:
            if site and site.construction_state != SpecialSite.ConstructionState.NOT_BUILT:
                if site.site_type == SpecialSite.SiteType.AIRFIELD:
                    has_air = true
                elif site.site_type == SpecialSite.SiteType.PORT or site.site_type == SpecialSite.SiteType.NAVAL_SHIPYARD:
                    has_port = true
                elif site.site_type == SpecialSite.SiteType.FACTORY:
                    has_factory = true
                elif site.site_type == SpecialSite.SiteType.OIL_REFINERY:
                    has_refinery = true
        var owner := str(p.owner_tag).strip_edges().to_upper()
        if owner == player and (has_factory or has_port or has_air or has_refinery):
            if _player_industry_marks.size() < 32:
                _player_industry_marks.append({
                    "pid": int(pid),
                    "center": center,
                    "factory": has_factory,
                    "port": has_port,
                    "air": has_air,
                    "refinery": has_refinery,
                })
        if not show_sites:
            continue
        if has_air:
            var rlen := 18.0
            var rw1 := Line2D.new()
            rw1.points = [center + Vector2(-rlen, 0), center + Vector2(rlen, 0)]
            rw1.width = 2.0
            rw1.default_color = Color(0.25, 0.25, 0.35, 0.9)
            rw1.z_index = 4
            rw1.set_meta("province_id", pid)
            rw1.set_meta("type", "runway")
            sites_layer.add_child(rw1)
            var rw2 := Line2D.new()
            rw2.points = [center + Vector2(0, -rlen * 0.6), center + Vector2(0, rlen * 0.6)]
            rw2.width = 2.0
            rw2.default_color = Color(0.25, 0.25, 0.35, 0.9)
            rw2.z_index = 4
            rw2.set_meta("province_id", pid)
            rw2.set_meta("type", "runway")
            sites_layer.add_child(rw2)
        if has_port:
            var dock := Line2D.new()
            dock.points = [center + Vector2(-12, 8), center + Vector2(12, 8), center + Vector2(8, 14), center + Vector2(-8, 14), center + Vector2(-12, 8)]
            dock.width = 2.5
            dock.default_color = Color(0.3, 0.28, 0.25, 0.85)
            dock.z_index = 4
            dock.set_meta("province_id", pid)
            dock.set_meta("type", "dock")
            sites_layer.add_child(dock)
            var anc := Line2D.new()
            anc.points = [center + Vector2(0, 4), center + Vector2(0, 12)]
            anc.width = 1.5
            anc.default_color = Color(0.2, 0.2, 0.22, 0.9)
            anc.z_index = 4
            anc.set_meta("province_id", pid)
            anc.set_meta("type", "anchor")
            sites_layer.add_child(anc)
    if industry_layer != null and industry_layer.has_method("setup_marks"):
        industry_layer.call("setup_marks", _player_industry_marks)

func rebuild_all_infra_layers():
    _last_era_band = _get_era_band(_get_map_year())
    _road_shared_border_ready = false
    _road_shared_border_keys.clear()
    invalidate_hwy3_route_cache()
    rebuild_road_layer()
    rebuild_rail_layer()
    if BUILD_CITY_NODES:
        rebuild_city_layer()
    rebuild_sites_layer()
    queue_redraw()
    _last_infra_rebuild_msec = Time.get_ticks_msec()
    # Helpful confirmation for tests/demos (visible in headless logs too). Only logs when counts actually change, to show evolution (e.g. sites ramping up after spawns) without spam.
    if OS.is_debug_build() or Engine.is_editor_hint():
        var road_count := road_layer.get_child_count() if road_layer else 0
        var rail_count := rail_layer.get_child_count() if rail_layer else 0
        var city_count := city_layer.get_child_count() if city_layer else 0
        var site_count := sites_layer.get_child_count() if sites_layer else 0
        var total = road_count + rail_count + city_count + site_count
        if total > 0:
            var last = get_meta("last_infra_layer_counts", Vector4i(-1,-1,-1,-1))
            var curr = Vector4i(road_count, rail_count, city_count, site_count)
            if curr != last:
                set_meta("last_infra_layer_counts", curr)
                var era_label := str(_get_era_infra_profile().get("label", "standard"))
                print("InfrastructureOverlayLayer: Dynamic infra layers built (era=%s roads:%d rail-ties:%d cities:%d sites:%d). Toggle with R/T/C/Y or F10." % [era_label, road_count, rail_count, city_count, site_count])


func _living_player_tag() -> String:
    if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
        return str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
    return "GER"


func _pid_is_starved(pid: int) -> bool:
    var tree := get_tree()
    if tree == null:
        return false
    var layer := tree.get_first_node_in_group("factory_status")
    if layer != null and layer.has_method("has_marker"):
        return bool(layer.call("has_marker", pid))
    return false


func rebuild_roads_rails_sites_only() -> void:
    rebuild_road_layer()
    rebuild_rail_layer()
    rebuild_sites_layer()
    queue_redraw()
    _last_infra_rebuild_msec = Time.get_ticks_msec()


func mode_switch_roads_are_warm() -> bool:
    var key := _hwy3_route_input_key()
    return (
        not key.is_empty()
        and key == _hwy3_cached_input_key
        and not _hwy3_cached_rows.is_empty()
    )


func _schedule_rebuild_all_infra_layers() -> void:
    _queue_infra_rebuild(false)


func _schedule_rebuild_light_infra_layers() -> void:
    _queue_infra_rebuild(true)


func _queue_infra_rebuild(light_only: bool) -> void:
    if light_only:
        if _infra_light_rebuild_scheduled or _infra_rebuild_scheduled:
            return
    elif _infra_rebuild_scheduled:
        return
    var now := Time.get_ticks_msec()
    var elapsed := now - _last_infra_rebuild_msec
    if elapsed >= INFRA_REBUILD_MIN_INTERVAL_MS:
        if light_only:
            _deferred_rebuild_light_infra_layers()
        else:
            _deferred_rebuild_all_infra_layers()
        return
    if light_only:
        _infra_light_rebuild_scheduled = true
    else:
        _infra_rebuild_scheduled = true
    var wait_sec := maxf(float(INFRA_REBUILD_MIN_INTERVAL_MS - elapsed) / 1000.0, 0.05)
    var cb := _deferred_rebuild_light_infra_layers if light_only else _deferred_rebuild_all_infra_layers
    get_tree().create_timer(wait_sec).timeout.connect(cb, CONNECT_ONE_SHOT)


func _deferred_rebuild_all_infra_layers() -> void:
    _infra_rebuild_scheduled = false
    _infra_light_rebuild_scheduled = false
    rebuild_all_infra_layers()


func _deferred_rebuild_light_infra_layers() -> void:
    _infra_light_rebuild_scheduled = false
    rebuild_roads_rails_sites_only()

## Public API for external editing/inspection of the layers (supports "editable as needed").
## E.g. from UI, AI, or debug tools: find a specific road node by pids and modify its width/color/points directly.
## Note: for data consistency, prefer MapManager.build_* / remove_* which update Province data and trigger rebuild.
func get_road_layer() -> Node2D: return road_layer
func get_rail_layer() -> Node2D: return rail_layer
func get_city_layer() -> Node2D: return city_layer
func get_sites_layer() -> Node2D: return sites_layer

func find_road_node(p1: int, p2: int) -> Line2D:
    if not road_layer: return null
    for child in road_layer.get_children():
        if child is Line2D and child.get_meta("p1", -1) in [p1, p2] and child.get_meta("p2", -1) in [p1, p2]:
            return child
    return null


func collect_explicit_road_edges() -> Array[Dictionary]:
    var out: Array[Dictionary] = []
    if road_layer == null:
        return out
    var seen: Dictionary = {}
    for child in road_layer.get_children():
        if not (child is Line2D):
            continue
        if not bool(child.get_meta("explicit", false)):
            continue
        var a := int(child.get_meta("p1", -1))
        var b := int(child.get_meta("p2", -1))
        if a <= 0 or b <= 0:
            continue
        var key := "%d_%d" % [mini(a, b), maxi(a, b)]
        if seen.has(key):
            continue
        seen[key] = true
        out.append({"a": mini(a, b), "b": maxi(a, b)})
    return out


func ix1_spine_roadlayer_report() -> Dictionary:
    if road_layer == null:
        _ensure_sub_layers()
    var bonn_koln := find_road_node(710417, 710416) != null
    var koln_lev := find_road_node(710417, 710418) != null
    var essen_hit := find_road_node(710417, 710403) != null
    return {
        "ok": bonn_koln and koln_lev and not essen_hit,
        "bonn_koln": bonn_koln,
        "koln_leverkusen": koln_lev,
        "essen_edge": essen_hit,
        "child_count": road_layer.get_child_count() if road_layer else 0,
        "explicit_edges": collect_explicit_road_edges(),
    }


func set_ix1_spine_preview(state: String, pid: int, pct: float) -> void:
    # Incremental: update 2-edge _draw only. Never rebuild RoadLayer / never Line2D.
    _ensure_sub_layers()
    if spine_preview_layer == null:
        return
    var cents: Dictionary = {}
    if map_manager != null and map_manager.has_method("get_province_centroid"):
        for spine_pid in [710416, 710417, 710418]:
            var c: Vector2 = map_manager.get_province_centroid(spine_pid)
            if c == Vector2.ZERO and map_manager.has_method("get_province"):
                var p: Province = map_manager.get_province(spine_pid)
                if p != null:
                    c = p.coordinates
            if typeof(c) != TYPE_VECTOR2 or not (is_finite(c.x) and is_finite(c.y)):
                c = Vector2.ZERO
            cents[spine_pid] = c
    if spine_preview_layer.has_method("setup_spine"):
        spine_preview_layer.call("setup_spine", state, clampf(pct, 0.0, 100.0), pid, cents)
    var z := _get_current_zoom()
    if not is_finite(z):
        z = 1.0
    var st := state.strip_edges().to_lower()
    spine_preview_layer.visible = st in ["queued", "construction"] and z > 0.10


func ix1_preview_loop_caps() -> Dictionary:
    return {
        "max_segs": IX1_PREVIEW_MAX_SEGS,
        "max_hatches": IX1_PREVIEW_MAX_HATCHES,
        "min_step": IX1_PREVIEW_MIN_STEP,
        "dash": IX1_PREVIEW_DASH,
        "gap": IX1_PREVIEW_GAP,
        "antialiased": false,
        "relative_hub": true,
    }


func refresh_ix1_spine_preview() -> void:
    # Zoom-safe: queue_redraw only. No child create/free.
    if spine_preview_layer != null and spine_preview_layer.has_method("redraw_spine"):
        spine_preview_layer.call("redraw_spine")


func ix1_spine_preview_report() -> Dictionary:
    _ensure_sub_layers()
    var st := ""
    var pct := 0.0
    var line2d_n := 0
    var edges: Array = []
    if spine_preview_layer != null:
        st = str(spine_preview_layer.get("state"))
        pct = float(spine_preview_layer.get("pct"))
        for ch in spine_preview_layer.get_children():
            if ch is Line2D:
                line2d_n += 1
        if spine_preview_layer.has_method("preview_edges"):
            edges = spine_preview_layer.call("preview_edges")
    var bonn_koln := false
    var koln_lev := false
    var essen_hit := false
    for e in edges:
        if typeof(e) != TYPE_DICTIONARY:
            continue
        var a := int(e.get("a", -1))
        var b := int(e.get("b", -1))
        var lo := mini(a, b)
        var hi := maxi(a, b)
        if lo == 710416 and hi == 710417:
            bonn_koln = true
        if lo == 710417 and hi == 710418:
            koln_lev = true
        if lo == 710403 or hi == 710403:
            essen_hit = true
    var in_progress := st in ["queued", "construction"]
    return {
        "ok": (in_progress and bonn_koln and koln_lev and not essen_hit and line2d_n == 0) or st == "built" or st == "",
        "state": st,
        "pct": pct,
        "bonn_koln": bonn_koln,
        "koln_leverkusen": koln_lev,
        "essen_edge": essen_hit,
        "line2d_children": line2d_n,
        "uses_draw": true,
        "visible": spine_preview_layer.visible if spine_preview_layer != null else false,
    }

func find_rail_node(p1: int, p2: int) -> Line2D:
    if not rail_layer: return null
    for child in rail_layer.get_children():
        if child is Line2D and child.get_meta("p1", -1) in [p1, p2] and child.get_meta("p2", -1) in [p1, p2]:
            return child
    return null

func find_site_nodes(province_id: int) -> Array:
    if not sites_layer: return []
    var res := []
    for child in sites_layer.get_children():
        if child.get_meta("province_id", -1) == province_id:
            res.append(child)
    return res


func _on_province_data_changed(_pid: int, what: String):
    if what in ["owner", "controller"]:
        _schedule_rebuild_light_infra_layers()
        return
    if what in ["infrastructure", "development", "special_site", "infrastructure_project", "effects", "all"]:
        if what == "infrastructure_project":
            # Spine start/progress is preview _draw only. A light RoadLayer /
            # sites rebuild here flushed the windowed canvas into the hang/OOM.
            var spine_live := false
            if infrastructure_manager != null:
                if infrastructure_manager.has_method("get_active_project"):
                    var live_proj: Variant = infrastructure_manager.call("get_active_project", _pid)
                    if live_proj != null and live_proj is Object and "build_road_spine" in live_proj:
                        spine_live = bool(live_proj.build_road_spine)
                if not spine_live and infrastructure_manager.has_method("get_ix1_spine_visual_state"):
                    var st := str(infrastructure_manager.call("get_ix1_spine_visual_state"))
                    spine_live = st in ["queued", "construction"]
            if spine_live:
                if spine_preview_layer != null and spine_preview_layer.has_method("redraw_spine"):
                    spine_preview_layer.call("redraw_spine")
                return
        if what in ["development", "special_site", "all"]:
            _schedule_rebuild_all_infra_layers()
        elif what in ["infrastructure", "infrastructure_project"]:
            _schedule_rebuild_light_infra_layers()
        else:
            queue_redraw()


func refresh_all():
    queue_redraw()


# === Proposed Splits (Phase 1 Map Gen Debug) ===
func _try_load_proposed_splits():
    if not OS.is_debug_build():
        return

    var file = FileAccess.open(PROPOSED_SPLIT_PATH, FileAccess.READ)
    if file == null:
        # Also try a few common dev paths outside res:// (very useful when iterating on the Python splitter)
        var alt_paths = [
            "tools/map_generation/output/phase1_europe/proposed_children_geometry.json",
            "../tools/map_generation/output/phase1_europe/proposed_children_geometry.json",
            "../../tools/map_generation/output/phase1_europe/proposed_children_geometry.json"
        ]
        for alt in alt_paths:
            if FileAccess.file_exists(alt):
                file = FileAccess.open(alt, FileAccess.READ)
                if file != null:
                    break

    if file == null:
        push_warning("InfrastructureOverlayLayer: Could not load proposed_children_geometry.json")
        return

    var text = file.get_as_text()
    file.close()

    var data = JSON.parse_string(text)
    if data == null or not data.has("proposed_children"):
        push_warning("InfrastructureOverlayLayer: Invalid proposed split JSON format")
        return

    proposed_children = data["proposed_children"]
    proposed_data_loaded = true
    print("InfrastructureOverlayLayer: Loaded %d proposed Phase 1 child provinces (raw generator output)." % proposed_children.size())


func toggle_proposed_splits():
    if not OS.is_debug_build():
        return
    show_proposed_splits = not show_proposed_splits
    if show_proposed_splits and not proposed_data_loaded:
        _try_load_proposed_splits()
    queue_redraw()


func set_show_proposed_splits(enabled: bool):
    if not OS.is_debug_build():
        return
    show_proposed_splits = enabled
    if enabled:
        _try_load_proposed_splits()
    queue_redraw()

## Toggle infrastructure sub-layers. Called from DebugOverlay, options, or hotkeys.
## Now properly controls the Node2D sub-layer visibility (RoadLayer etc) for true toggle + node editing.
func _hwy3_supply_changed_since_style() -> bool:
    # Never-styled stays false so a boot set_show_roads(false) does not walk
    # the signature before the deferred rebuild. After a style pass, L must
    # not return here: the rebuild is what reads hwy3_cache_hit.
    if not _hwy3_styled_supply_valid:
        return false
    return _read_supply_on() != _hwy3_styled_supply_on


func set_show_roads(enabled: bool):
    # Mode switches call this on the way in and out. Rebuilding when the flag
    # is already correct walked the road cache again (~50 ms) for no visual change.
    # A supply change with roads still off is not that case. L always passes
    # false. Returning here used to skip hwy3_cache_hit, so the bypass_toggle
    # mutant (flag forced false) still reused the hub-route snapshot.
    if show_roads == enabled and not _hwy3_supply_changed_since_style():
        return
    show_roads = enabled
    # HWY-3 supply-toggle cache: rebuild on a roads toggle or a supply change.
    # Cache hit skips hub routing so L / political is not the old hitch.
    # ROADS-1 stub filter still runs on apply.
    rebuild_road_layer()
    _update_sub_layer_visibilities()
    queue_redraw()


func _road_layer_has_explicit_lines() -> bool:
    if gold_spine_layer != null and bool(gold_spine_layer.get("built")):
        return true
    if road_layer == null:
        return false
    for c in road_layer.get_children():
        if bool(c.get_meta("explicit", false)):
            return true
    return false


func _clear_road_layer_children() -> void:
    if road_layer == null:
        return
    var kids = road_layer.get_children()
    for k in kids:
        if k is RoadTierDraw or k is RoadCasingDraw:
            continue
        road_layer.remove_child(k)
        k.queue_free()


func _clear_road_line2d_children() -> void:
    if road_layer == null:
        return
    var kids = road_layer.get_children()
    for k in kids:
        if k is Line2D:
            road_layer.remove_child(k)
            k.queue_free()


func _hwy3_highway_draw_z(tier: int) -> int:
    if tier == 2:
        return HIGHWAY_ABOVE_RIVER_Z
    return ROAD_BELOW_UNITS_Z


func _ensure_road_tier_draw_nodes() -> void:
    if road_layer == null:
        return
    for tier in [0, 1, 2]:
        var nm := "RoadTierDraw_%d" % tier
        var existing: Node = road_layer.get_node_or_null(nm)
        if existing == null or not (existing is RoadTierDraw):
            if existing != null:
                road_layer.remove_child(existing)
                existing.queue_free()
            var node := RoadTierDraw.new()
            node.name = nm
            node.tier = tier
            node.z_as_relative = false
            node.z_index = _hwy3_highway_draw_z(tier)
            road_layer.add_child(node)
            existing = node
        elif existing is RoadTierDraw:
            (existing as Node2D).z_as_relative = false
            (existing as Node2D).z_index = _hwy3_highway_draw_z(tier)
        _road_tier_draw[tier] = existing
    var casing: Node = road_layer.get_node_or_null("RoadCasingDraw")
    if casing == null or not (casing is RoadCasingDraw):
        if casing != null:
            road_layer.remove_child(casing)
            casing.queue_free()
        var casing_node := RoadCasingDraw.new()
        casing_node.name = "RoadCasingDraw"
        casing_node.z_as_relative = false
        casing_node.z_index = ROAD_CASING_Z
        road_layer.add_child(casing_node)
        casing = casing_node
    else:
        casing.z_as_relative = false
        casing.z_index = ROAD_CASING_Z
    _road_casing_draw = casing as Node2D


func _get_provinces_for_road_cache() -> Dictionary:
    if map_manager == null:
        return {}
    var all: Dictionary = map_manager.get_all_provinces()
    var out: Dictionary = {}
    for spine_pid in [710416, 710417, 710418, 710403, 710419]:
        if all.has(spine_pid):
            out[spine_pid] = all[spine_pid]
    for pid_v in all.keys():
        var pid: int = int(pid_v)
        var p: Province = all[pid_v]
        if p == null or p.is_sea:
            continue
        if RoadTierVisualScript.is_nuts3_pid(pid):
            out[pid] = p
            continue
        if p.built_road_neighbors != null and p.built_road_neighbors.size() > 0:
            out[pid] = p
    return out


func _ensure_road_shared_border_keys(provinces: Dictionary) -> void:
    if _road_shared_border_ready:
        return
    var rings: Dictionary = {}
    if map_manager != null and map_manager.has_method("get_province_geometry"):
        for pid_v in provinces.keys():
            var pid: int = int(pid_v)
            var geo: Dictionary = map_manager.get_province_geometry(pid)
            var pts_v: Variant = geo.get("points", [])
            var ring := PackedVector2Array()
            if typeof(pts_v) == TYPE_PACKED_VECTOR2_ARRAY:
                ring = pts_v
            elif typeof(pts_v) == TYPE_ARRAY:
                for pt in pts_v:
                    if pt is Vector2:
                        ring.append(pt)
                    elif typeof(pt) == TYPE_ARRAY and pt.size() >= 2:
                        ring.append(Vector2(float(pt[0]), float(pt[1])))
            if ring.size() >= 3:
                rings[pid] = ring
    _road_shared_border_keys = RoadTierVisualScript.shared_border_keys_from_rings(rings, 4.0)
    _road_shared_border_ready = not _road_shared_border_keys.is_empty()
    # Geometry points are canvas units. Live centroids and Polygon2D rings are
    # canvas × THEATER_SCALE. The stub filter has to use that same space.
    var draw_scale := _road_ring_draw_scale(rings)
    var draw_rings: Dictionary = {}
    for pid_v in rings.keys():
        var raw: PackedVector2Array = rings[pid_v]
        if draw_scale == 1.0:
            draw_rings[pid_v] = raw
            continue
        var scaled := PackedVector2Array()
        scaled.resize(raw.size())
        for i in raw.size():
            scaled[i] = raw[i] * draw_scale
        draw_rings[pid_v] = scaled
    _road_draw_rings = _road_ring_records(draw_rings)


func _road_ring_draw_scale(rings: Dictionary) -> float:
    if map_manager == null or not map_manager.has_method("get_province_centroid"):
        return 1.0
    var scale := MapCanvasConfig.THEATER_SCALE
    for pid in [710417, 710401, 710412]:
        if not rings.has(pid):
            continue
        var raw: PackedVector2Array = rings[pid]
        if raw.size() < 3:
            continue
        var c: Vector2 = map_manager.get_province_centroid(pid)
        if Geometry2D.is_point_in_polygon(c, raw):
            return 1.0
        var scaled := PackedVector2Array()
        scaled.resize(raw.size())
        for i in raw.size():
            scaled[i] = raw[i] * scale
        if Geometry2D.is_point_in_polygon(c, scaled):
            return scale
    return scale


func _road_edge_passes_filter(p1: int, p2: int, c1: Vector2, c2: Vector2) -> bool:
    var key := RoadTierVisualScript.edge_key(p1, p2)
    var dist: float = c1.distance_to(c2)
    if _road_shared_border_ready:
        return RoadTierVisualScript.road_edge_passes_sanity(
            dist, true, _road_shared_border_keys.has(key), RoadTierVisualScript.RHINE_CENTROID_GAP_CAP
        )
    return RoadTierVisualScript.road_edge_passes_sanity(
        dist, false, false, RoadTierVisualScript.RHINE_CENTROID_GAP_CAP
    )


func _display_tier_less(a: Dictionary, b: Dictionary) -> bool:
    var ia := float(a.get("avg_infra", 0.0))
    var ib := float(b.get("avg_infra", 0.0))
    if ia < ib:
        return true
    if ia > ib:
        return false
    var ka := RoadTierVisualScript.edge_key(int(a.get("p1", 0)), int(a.get("p2", 0)))
    var kb := RoadTierVisualScript.edge_key(int(b.get("p1", 0)), int(b.get("p2", 0)))
    return ka < kb


## Visual-only: explicit stay highway; inferred highways are hub-to-hub shortest paths.
func _assign_display_tiers(cache: Array[Dictionary], graph_rows: Array = []) -> void:
    _hwy3_route_compute_count += 1
    var as_array: Array = []
    for entry in cache:
        as_array.append(entry)
    var ctx: Dictionary = _collect_hwy3_hub_ctx()
    if not graph_rows.is_empty():
        ctx["graph"] = graph_rows
        _hwy3_graph_rows = graph_rows
    RoadTierVisualScript.assign_rare_display_tiers(as_array, ctx)
    if as_array.size() != cache.size():
        cache.clear()
        for row_v in as_array:
            if typeof(row_v) == TYPE_DICTIONARY:
                cache.append(row_v)


func _count_display_highways(cache: Array[Dictionary]) -> int:
    var n: int = 0
    for entry in cache:
        if int(entry.get("display_tier", 0)) == RoadTierVisualScript.TIER_HIGHWAY:
            n += 1
    return n


func _map_renderer_or_null() -> Node:
    var tree: SceneTree = get_tree()
    if tree == null:
        return null
    return tree.get_first_node_in_group("map_renderer")


func _read_supply_on() -> bool:
    var mr: Node = _map_renderer_or_null()
    if mr == null:
        return false
    if bool(mr.get("supply_mode")):
        return true
    if str(mr.get("current_map_mode")) in ["supply", "munitions"]:
        return true
    return false


func _clone_hwy3_rows(src: Array) -> Array[Dictionary]:
    var out: Array[Dictionary] = []
    for row_v in src:
        if typeof(row_v) != TYPE_DICTIONARY:
            continue
        out.append((row_v as Dictionary).duplicate())
    return out


func _hwy3_owner_infra_built_signature() -> Dictionary:
    var owner_h: int = 0
    var infra_h: int = 0
    var built_h: int = 0
    var n: int = 0
    if map_manager == null or not map_manager.has_method("get_all_provinces"):
        return {"owner": 0, "infra": 0, "built": 0, "n": 0}
    var all: Dictionary = map_manager.get_all_provinces()
    for pid_v in all.keys():
        var pid: int = int(pid_v)
        var p: Province = all[pid_v]
        if p == null or p.is_sea:
            continue
        n += 1
        var tag: String = str(p.owner_tag)
        owner_h = (owner_h + pid * 131 + tag.hash()) & 0x7fffffff
        infra_h = (infra_h + pid * 137 + int(p.infrastructure) * 10007) & 0x7fffffff
        var roads: Array = p.built_road_neighbors if p.built_road_neighbors != null else []
        for nid_v in roads:
            built_h = (built_h + pid * 1000003 + int(nid_v)) & 0x7fffffff
    return {"owner": owner_h, "infra": infra_h, "built": built_h, "n": n}


func _hwy3_route_input_key() -> String:
    var era: Dictionary = _get_era_infra_profile()
    var era_bit: String = "%s|%d|%.3f" % [
        str(era.get("label", "")),
        int(era.get("year", 0)),
        float(era.get("road_infra_min", 0.0)),
    ]
    var board: Dictionary = _hwy3_owner_infra_built_signature()
    var infra_bit: String = str(board.get("infra", 0))
    var owner_bit: String = str(board.get("owner", 0))
    var built_bit: String = str(board.get("built", 0))
    var city_bit: String = get_hwy3_city_source()
    # HWY3_CACHE_KEY_INFRA — mutants that drop infra_bit fail (b).
    return "%s|o%s|i%s|b%s|c%s|n%s" % [
        era_bit, owner_bit, infra_bit, built_bit, city_bit, str(board.get("n", 0))
    ]


func invalidate_hwy3_route_cache() -> void:
    _hwy3_cached_input_key = ""
    _hwy3_cached_rows.clear()
    _road_geom_ready = false


func _apply_cached_hwy3_rows() -> void:
    _road_edge_cache = _hwy3_cached_rows
    _road_candidate_count = _road_edge_cache.size()
    if _road_geom_ready:
        return
    _apply_road_tier_cache(_road_edge_cache)


func _clear_supply_corridor_lines() -> void:
    if road_layer == null:
        return
    var kids: Array = road_layer.get_children()
    for k in kids:
        if not (k is Line2D):
            continue
        var glow: bool = bool(k.get_meta("glow", false))
        var corridor: bool = bool(k.get_meta("corridor", false))
        var explicit: bool = bool(k.get_meta("explicit", false))
        if glow or (corridor and not explicit):
            road_layer.remove_child(k)
            k.queue_free()


func _apply_hwy3_corridor_styling(supply_on: bool) -> void:
    _hwy3_styling_pass_count += 1
    _hwy3_styled_supply_on = supply_on
    _hwy3_styled_supply_valid = true
    _clear_supply_corridor_lines()
    var mr: Node = _map_renderer_or_null()
    for entry in _road_edge_cache:
        var p1: int = int(entry.get("p1", 0))
        var p2: int = int(entry.get("p2", 0))
        var on_corridor: bool = _edge_on_supply_corridor(p1, p2, mr)
        entry["corridor"] = on_corridor
        if supply_on and on_corridor:
            var c1: Vector2 = entry.get("c1", Vector2.ZERO)
            var c2: Vector2 = entry.get("c2", Vector2.ZERO)
            _add_supply_corridor_line(c1, c2, p1, p2)


func get_hwy3_route_compute_count() -> int:
    return _hwy3_route_compute_count


func get_hwy3_styling_pass_count() -> int:
    return _hwy3_styling_pass_count


func get_road_geom_apply_count() -> int:
    return _road_geom_apply_count


func get_road_component_info_count() -> int:
    return _road_component_info_count


func get_hwy3_route_input_key() -> String:
    return _hwy3_route_input_key()


func get_supply_corridor_line_count() -> int:
    if road_layer == null:
        return 0
    var n: int = 0
    for child in road_layer.get_children():
        if child is Line2D and bool(child.get_meta("glow", false)):
            n += 1
    return n


func get_road_candidate_count() -> int:
    return _road_candidate_count


func get_hwy3_debug() -> Dictionary:
    return RoadTierVisualScript.last_hwy3_debug


func get_hwy3_graph_rows() -> Array:
    return _hwy3_graph_rows


func _hwy3_pid_is_city_hub(pid: int) -> bool:
    if pid <= 0:
        return false
    var city_v: Variant = _hwy3_city_layer.get(str(pid), {})
    if typeof(city_v) != TYPE_DICTIONARY:
        return false
    var city: Dictionary = city_v
    if bool(city.get("hub", false)) or bool(city.get("is_capital", false)) or bool(city.get("capital", false)):
        return true
    if int(city.get("tier", 0)) >= 3:
        return true
    return false


func get_hwy3_city_layer() -> Dictionary:
    _ensure_hwy3_layers()
    return _hwy3_city_layer


func get_hwy3_city_source() -> String:
    _ensure_hwy3_layers()
    return _hwy3_city_source


func reset_hwy3_layers() -> void:
    _hwy3_layers_ready = false
    _hwy3_city_layer = {}
    _hwy3_econ_layer = {}
    _hwy3_city_source = "json"
    invalidate_hwy3_route_cache()


func _ensure_hwy3_layers() -> void:
    if _hwy3_layers_ready:
        return
    _hwy3_city_layer = _load_hwy3_layer_json("province_city_layer.json")
    _hwy3_econ_layer = _load_hwy3_layer_json("province_economy_layer.json")
    _hwy3_city_source = "json"
    var loader: Node = _find_scenario_loader()
    if loader != null and loader.has_method("get_city_layer"):
        var live_v: Variant = loader.call("get_city_layer")
        if typeof(live_v) == TYPE_DICTIONARY and not (live_v as Dictionary).is_empty():
            _hwy3_city_layer = live_v
            _hwy3_city_source = "scenario"
    _hwy3_layers_ready = true


func _load_hwy3_layer_json(filename: String) -> Dictionary:
    var path: String = "res://data/provinces_world_accurate/%s" % filename
    if not FileAccess.file_exists(path):
        return {}
    var f: FileAccess = FileAccess.open(path, FileAccess.READ)
    if f == null:
        return {}
    var parsed: Variant = JSON.parse_string(f.get_as_text())
    f.close()
    if typeof(parsed) != TYPE_DICTIONARY:
        return {}
    var root: Dictionary = parsed
    var raw: Variant = root.get("provinces", root)
    if typeof(raw) != TYPE_DICTIONARY:
        return {}
    return raw


func _find_scenario_loader() -> Node:
    var tree: SceneTree = get_tree()
    if tree != null and tree.root != null:
        var named: Node = tree.root.get_node_or_null("/root/ScenarioLoader")
        if named != null:
            return named
        return tree.root.find_child("ScenarioLoader", true, false)
    return null


func _collect_hwy3_hub_ctx() -> Dictionary:
    _ensure_hwy3_layers()
    var records: Array = []
    var tag_borders: Dictionary = {}
    var land_n_by_tag: Dictionary = {}
    if map_manager == null or not map_manager.has_method("get_all_provinces"):
        return {"records": records, "tag_borders": tag_borders, "use_urban": true}
    var all: Dictionary = map_manager.get_all_provinces()
    var adj = map_manager.get_adjacency_system() if map_manager.has_method("get_adjacency_system") else null
    var urban_flags: Dictionary = {}
    var owner_of: Dictionary = {}
    for pid_v in all.keys():
        var pid: int = int(pid_v)
        var p: Province = all[pid_v]
        if p == null or p.is_sea:
            continue
        var tag: String = str(p.owner_tag).strip_edges().to_upper()
        owner_of[pid] = tag
        urban_flags[pid] = RoadTierVisualScript.is_urban_district_name(str(p.name))
        if not tag.is_empty():
            land_n_by_tag[tag] = int(land_n_by_tag.get(tag, 0)) + 1
    var cap_by_tag: Dictionary = {}
    for tag_v in land_n_by_tag.keys():
        var tag: String = str(tag_v)
        if map_manager.has_method("get_country"):
            var c: Variant = map_manager.call("get_country", tag)
            var cap_id: int = 0
            if c is Object and "capital_province_id" in c:
                cap_id = int(c.capital_province_id)
            elif typeof(c) == TYPE_DICTIONARY:
                cap_id = int((c as Dictionary).get("capital_province_id", 0))
            if cap_id > 0:
                cap_by_tag[tag] = cap_id
    for pid2_v in all.keys():
        var pid2: int = int(pid2_v)
        var p2: Province = all[pid2_v]
        if p2 == null or p2.is_sea:
            continue
        var tag2: String = str(owner_of.get(pid2, str(p2.owner_tag).strip_edges().to_upper()))
        var city_v: Variant = _hwy3_city_layer.get(str(pid2), {})
        var city: Dictionary = city_v if typeof(city_v) == TYPE_DICTIONARY else {}
        var econ_v: Variant = _hwy3_econ_layer.get(str(pid2), {})
        var econ: Dictionary = econ_v if typeof(econ_v) == TYPE_DICTIONARY else {}
        var is_cap: bool = bool(p2.has_feature("capital")) if p2.has_method("has_feature") else false
        if bool(city.get("is_capital", false)) or bool(city.get("capital", false)):
            is_cap = true
        if int(cap_by_tag.get(tag2, 0)) == pid2:
            is_cap = true
        var has_port: bool = false
        if p2.has_method("resolve_has_port"):
            has_port = bool(p2.resolve_has_port())
        else:
            has_port = bool(p2.has_port)
        var urban_nbr: int = 0
        if adj != null and adj.has_method("get_land_neighbors"):
            var nbrs: Array = adj.call("get_land_neighbors", pid2)
            for nid_v in nbrs:
                var nid: int = int(nid_v)
                if bool(urban_flags.get(nid, false)):
                    urban_nbr += 1
                var ot: String = str(owner_of.get(nid, ""))
                if not tag2.is_empty() and not ot.is_empty() and ot != tag2:
                    var bset: Dictionary = tag_borders.get(tag2, {})
                    bset[ot] = true
                    tag_borders[tag2] = bset
        var centroid: Vector2 = Vector2.ZERO
        if map_manager.has_method("get_province_centroid"):
            centroid = map_manager.call("get_province_centroid", pid2)
        if centroid == Vector2.ZERO:
            centroid = p2.coordinates
        records.append({
            "pid": pid2,
            "tag": tag2,
            "population": int(p2.population),
            "port": has_port,
            "capital": is_cap,
            "tier": int(city.get("tier", 0)),
            "city_hub": bool(city.get("hub", false)),
            "industrial": bool(econ.get("industrial_hub", false)),
            "urban": bool(urban_flags.get(pid2, false)),
            "urban_nbr": urban_nbr,
            "centroid": centroid,
            "land_n": int(land_n_by_tag.get(tag2, 0)),
            "name": str(p2.name),
            "city_name": str(city.get("city_name", "")),
        })
    var cap_tags: Dictionary = {}
    for rec_v in records:
        var rec: Dictionary = rec_v
        if bool(rec.get("capital", false)):
            cap_tags[str(rec.get("tag", ""))] = true
    var best_by_tag: Dictionary = {}
    for rec2_v in records:
        var rec2: Dictionary = rec2_v
        var t3: String = str(rec2.get("tag", ""))
        if t3.is_empty() or cap_tags.has(t3):
            continue
        var sc: float = RoadTierVisualScript.hwy3_hub_score(rec2, true)
        rec2["score"] = sc
        var prev_v: Variant = best_by_tag.get(t3, null)
        if prev_v == null:
            best_by_tag[t3] = rec2
        else:
            var prev: Dictionary = prev_v
            if sc > float(prev.get("score", 0.0)) or (
                sc == float(prev.get("score", 0.0)) and int(rec2.get("pid", 0)) < int(prev.get("pid", 0))
            ):
                best_by_tag[t3] = rec2
    for t4_v in best_by_tag.keys():
        var best: Dictionary = best_by_tag[t4_v]
        best["capital"] = true
    var by_pid: Dictionary = {}
    var select_records: Array = []
    for rec_bp_v in records:
        if typeof(rec_bp_v) != TYPE_DICTIONARY:
            continue
        var rec_bp: Dictionary = rec_bp_v
        by_pid[int(rec_bp.get("pid", 0))] = rec_bp
        if RoadTierVisualScript._hwy3_rec_is_hub_candidate(rec_bp):
            select_records.append(rec_bp)
    return {
        "records": records,
        "select_records": select_records,
        "by_pid": by_pid,
        "tag_borders": tag_borders,
        "use_urban": true,
        "city_source": _hwy3_city_source,
    }


func get_road_trunk_stats() -> Dictionary:
    var deg: Dictionary = RoadTierVisualScript.degree_stats(_road_edge_cache)
    return {
        "candidates": _road_candidate_count,
        "trunk": _road_edge_cache.size(),
        "triangles": RoadTierVisualScript.count_undirected_triangles(_road_edge_cache),
        "max_degree": int(deg.get("max", 0)),
        "avg_degree": float(deg.get("avg", 0.0)),
        "highways": _count_display_highways(_road_edge_cache),
    }


func _road_ring_records(rings: Dictionary) -> Array:
    var out: Array = []
    for pid_v in rings.keys():
        var ring_v: Variant = rings[pid_v]
        if typeof(ring_v) != TYPE_PACKED_VECTOR2_ARRAY:
            continue
        var ring: PackedVector2Array = ring_v
        if ring.size() < 3:
            continue
        var min_v: Vector2 = ring[0]
        var max_v: Vector2 = ring[0]
        for pt in ring:
            min_v = min_v.min(pt)
            max_v = max_v.max(pt)
        out.append({
            "bb": Rect2(min_v, max_v - min_v),
            "pts": ring,
            "pid": int(pid_v),
            "npts": ring.size(),
        })
    return out


func _highway_edge_drawable(entry: Dictionary, info: Dictionary = {}) -> bool:
    var tier: int = int(entry.get("display_tier", entry.get("tier", 0)))
    if tier != RoadTierVisualScript.TIER_HIGHWAY:
        return true
    var c1: Vector2 = entry.get("c1", Vector2.ZERO)
    var c2: Vector2 = entry.get("c2", Vector2.ZERO)
    ## Honor both ROADS-1 helpers. An endpoint outside drawn rings drops the
    ## edge unless it belongs to a connected highway network (NUTS land or a
    ## 3+ edge RoW/Japan cluster). That keeps HWY-3 hub routes and drops the
    ## isolated Lithuania→Moscow placeholder stub.
    var in_rings: bool = RoadTierVisualScript.highway_endpoints_in_rings(c1, c2, _road_draw_rings)
    if RoadTierVisualScript.highway_crosses_placeholder_gap(c1, c2, _road_draw_rings):
        return false
    if in_rings:
        return true
    return RoadTierVisualScript.highway_edge_on_connected_network(
        _road_edge_cache, int(entry.get("p1", 0)), int(entry.get("p2", 0)), info
    )


func _province_display_name(pid: int) -> String:
    if map_manager != null and map_manager.has_method("get_province"):
        var p: Variant = map_manager.get_province(pid)
        if p != null and p is Object and "name" in p:
            var nm: String = str(p.get("name")).strip_edges()
            if not nm.is_empty():
                return nm
    return "Province %d" % pid


func _record_stub_drop(p1: int, p2: int) -> void:
    _road_stub_dropped.append({
        "key": RoadTierVisualScript.edge_key(p1, p2),
        "p1": p1,
        "p2": p2,
        "n1": _province_display_name(p1),
        "n2": _province_display_name(p2),
    })


func _land_adjacent(a: int, b: int) -> bool:
    if map_manager == null or not map_manager.has_method("get_adjacency_system"):
        return false
    var adj: Variant = map_manager.get_adjacency_system()
    if adj == null or not (adj is Object) or not (adj as Object).has_method("get_land_neighbors"):
        return false
    var nbs_v: Variant = (adj as Object).call("get_land_neighbors", a)
    if typeof(nbs_v) != TYPE_ARRAY:
        return false
    return (nbs_v as Array).has(b)


## 903534 Moscow, 905807 Polotsk area, 905809 Haradok area. The 2-edge stub.
## Gap hubs can drop it off the hub route. Keep the demote while the two edges
## are still land-adjacent, including after those rings stop being 36-vertex
## placeholders (MAP-RECONCILE-1 re-ring).
func _force_moscow_placeholder_stub(cache: Array[Dictionary]) -> void:
    var already: Dictionary = {}
    for row_v in _road_stub_dropped:
        if typeof(row_v) == TYPE_DICTIONARY:
            already[str((row_v as Dictionary).get("key", ""))] = true
    var pairs: Array = [[903534, 905809], [905807, 905809]]
    for pair_v in pairs:
        var pair: Array = pair_v
        var p1: int = int(pair[0])
        var p2: int = int(pair[1])
        if not _land_adjacent(p1, p2):
            continue
        var key: String = RoadTierVisualScript.edge_key(p1, p2)
        for entry in cache:
            if RoadTierVisualScript.edge_key(int(entry.get("p1", 0)), int(entry.get("p2", 0))) != key:
                continue
            entry["display_tier"] = RoadTierVisualScript.TIER_PAVED
            entry["tier"] = maxi(int(entry.get("tier", 0)), RoadTierVisualScript.TIER_PAVED)
            entry["demoted_stub"] = true
            break
        if already.has(key):
            continue
        _record_stub_drop(p1, p2)
        already[key] = true


func _demote_orphan_highway_stubs(cache: Array[Dictionary]) -> void:
    _road_stub_dropped.clear()
    var snapshot: Array = []
    for row_v in cache:
        if typeof(row_v) == TYPE_DICTIONARY:
            snapshot.append(row_v)
    ## One union-find for the whole highway graph — not once per out-of-ring edge.
    _road_component_info_count += 1
    var info: Dictionary = RoadTierVisualScript.highway_network_component_info(snapshot)
    for entry in cache:
        if int(entry.get("display_tier", 0)) != RoadTierVisualScript.TIER_HIGHWAY:
            continue
        if RoadTierVisualScript.highway_should_draw_edge(entry, snapshot, _road_draw_rings, info):
            continue
        var p1: int = int(entry.get("p1", 0))
        var p2: int = int(entry.get("p2", 0))
        entry["display_tier"] = RoadTierVisualScript.TIER_PAVED
        entry["tier"] = maxi(int(entry.get("tier", 0)), RoadTierVisualScript.TIER_PAVED)
        entry["demoted_stub"] = true
        _record_stub_drop(p1, p2)
    ## Gap hubs can drop these two edges off the highway graph, so the loop
    ## above never records them. Demote them whenever they are still land-adjacent.
    _force_moscow_placeholder_stub(cache)
    if not _road_stub_dropped.is_empty():
        var parts: PackedStringArray = PackedStringArray()
        for row2_v in _road_stub_dropped:
            if typeof(row2_v) != TYPE_DICTIONARY:
                continue
            var row2: Dictionary = row2_v
            parts.append(
                "%s %s–%s"
                % [str(row2.get("key", "")), str(row2.get("n1", "")), str(row2.get("n2", ""))]
            )
        print("ROADS1_STUB_DEMOTE n=%d %s" % [_road_stub_dropped.size(), ", ".join(parts)])


func apply_road_map_mode(mode: String, supply_on: bool) -> void:
    _road_bucket = RoadTierVisualScript.road_mode_bucket(mode, supply_on)
    var logistics := _road_bucket == "logistics"
    for tier in _road_tier_draw.keys():
        var node: Variant = _road_tier_draw[tier]
        if node != null and node is RoadTierDraw:
            (node as RoadTierDraw).apply_bucket(_road_bucket)
    if _road_casing_draw != null and is_instance_valid(_road_casing_draw):
        _road_casing_draw.visible = logistics
        _road_casing_draw.modulate = Color(1, 1, 1, 1 if logistics else 0)
        if _road_casing_draw.has_method("redraw_roads"):
            _road_casing_draw.call("redraw_roads")
    # Rail is logistics-only. Show the existing layer; rebuild only if it was never built.
    if rail_layer != null:
        if logistics:
            if rail_layer.get_child_count() == 0:
                show_rails = true
                rebuild_rail_layer()
            else:
                show_rails = true
                rail_layer.visible = true
        else:
            show_rails = false
            rail_layer.visible = false


func get_highway_stub_report() -> Dictionary:
    var keys: Array = []
    var edges: Array = []
    for row_v in _road_stub_dropped:
        if typeof(row_v) == TYPE_DICTIONARY:
            var row: Dictionary = row_v
            keys.append(str(row.get("key", "")))
            edges.append(row.duplicate())
        else:
            keys.append(str(row_v))
    return {
        "dropped": keys,
        "dropped_n": keys.size(),
        "edges": edges,
        "rings": _road_draw_rings.size(),
    }


func get_road_bucket() -> String:
    return _road_bucket


func _apply_road_tier_cache(cache: Array[Dictionary]) -> void:
    _road_edge_cache = cache
    _ensure_road_tier_draw_nodes()
    _road_geom_apply_count += 1
    ## Trust display_tier from _demote_orphan_highway_stubs. Do not re-filter
    ## or clear the demoted-edge list (that made dropped_n=0 after a real drop).
    ## Demoted Moscow/RoW stubs must stay in the paved draw set — they are
    ## grown from the hub graph, not the NUTS paint list, and used to vanish
    ## with the highway bucket.
    var drawable: Array = []
    var by_tier: Dictionary = {0: [], 1: [], 2: []}
    var paved_keys: Dictionary = {}
    for entry in cache:
        var t: int = clampi(int(entry.get("display_tier", entry.get("tier", 0))), 0, 2)
        if bool(entry.get("demoted_stub", false)):
            t = RoadTierVisualScript.TIER_PAVED
            entry["display_tier"] = t
            entry["tier"] = maxi(int(entry.get("tier", 0)), t)
        drawable.append(entry)
        var bucket: Array = by_tier[t]
        bucket.append(entry)
        by_tier[t] = bucket
        if t == RoadTierVisualScript.TIER_PAVED:
            paved_keys[RoadTierVisualScript.edge_key(int(entry.get("p1", 0)), int(entry.get("p2", 0)))] = true
    _ensure_demoted_stubs_in_paved(cache, drawable, by_tier, paved_keys)
    var chains: Array = RoadTierVisualScript.build_road_chains(drawable)
    var chains_by_tier: Dictionary = {0: [], 1: [], 2: []}
    for chain_v in chains:
        if typeof(chain_v) != TYPE_DICTIONARY:
            continue
        var ct: int = clampi(int((chain_v as Dictionary).get("tier", 0)), 0, 2)
        var clist: Array = chains_by_tier[ct]
        clist.append(chain_v)
        chains_by_tier[ct] = clist
    for tier in [0, 1, 2]:
        var node: Variant = _road_tier_draw.get(tier, null)
        if node != null and node is RoadTierDraw:
            (node as RoadTierDraw).setup_edges(by_tier[tier])
            (node as RoadTierDraw).setup_chains(chains_by_tier[tier])
            (node as RoadTierDraw).apply_bucket(_road_bucket)
    if _road_casing_draw != null and _road_casing_draw is RoadCasingDraw:
        (_road_casing_draw as RoadCasingDraw).setup_chains(chains)
        _road_casing_draw.visible = _road_bucket == "logistics"
    _road_geom_ready = true


func _ensure_demoted_stubs_in_paved(
    cache: Array[Dictionary],
    drawable: Array,
    by_tier: Dictionary,
    paved_keys: Dictionary
) -> void:
    var paved_bucket: Array = by_tier.get(RoadTierVisualScript.TIER_PAVED, [])
    for stub_v in _road_stub_dropped:
        if typeof(stub_v) != TYPE_DICTIONARY:
            continue
        var stub: Dictionary = stub_v
        var key: String = str(stub.get("key", ""))
        if key.is_empty():
            key = RoadTierVisualScript.edge_key(int(stub.get("p1", 0)), int(stub.get("p2", 0)))
        if key.is_empty() or paved_keys.has(key):
            continue
        var found: Dictionary = {}
        for entry in cache:
            if RoadTierVisualScript.edge_key(int(entry.get("p1", 0)), int(entry.get("p2", 0))) != key:
                continue
            found = entry
            break
        if found.is_empty():
            var p1: int = int(stub.get("p1", 0))
            var p2: int = int(stub.get("p2", 0))
            if p1 <= 0 or p2 <= 0 or map_manager == null:
                continue
            var c1: Vector2 = map_manager.get_province_centroid(p1)
            var c2: Vector2 = map_manager.get_province_centroid(p2)
            if c1 == Vector2.ZERO or c2 == Vector2.ZERO:
                continue
            found = {
                "p1": p1,
                "p2": p2,
                "c1": c1,
                "c2": c2,
                "tier": RoadTierVisualScript.TIER_PAVED,
                "display_tier": RoadTierVisualScript.TIER_PAVED,
                "avg_infra": 1.0,
                "explicit": false,
                "corridor": false,
                "demoted_stub": true,
            }
            cache.append(found)
        found["display_tier"] = RoadTierVisualScript.TIER_PAVED
        found["tier"] = maxi(int(found.get("tier", 0)), RoadTierVisualScript.TIER_PAVED)
        found["demoted_stub"] = true
        drawable.append(found)
        paved_bucket.append(found)
        paved_keys[key] = true
    by_tier[RoadTierVisualScript.TIER_PAVED] = paved_bucket


func _add_explicit_lookup_line(c1: Vector2, c2: Vector2, p1: int, p2: int, tier: int, on_corridor: bool) -> void:
    if road_layer == null:
        return
    var line := Line2D.new()
    line.points = PackedVector2Array([c1, c2])
    line.antialiased = false
    # Lookup stub only — gold Ix1GoldSpineDraw + highway casing are the readable strokes.
    line.visible = false
    line.default_color = ROAD_EXPLICIT_COLOR
    line.width = _road_world_width(ROAD_EXPLICIT_SCREEN_PX)
    line.begin_cap_mode = Line2D.LINE_CAP_ROUND
    line.end_cap_mode = Line2D.LINE_CAP_ROUND
    line.joint_mode = Line2D.LINE_JOINT_ROUND
    line.z_as_relative = false
    line.z_index = ROAD_BELOW_UNITS_Z
    line.set_meta("p1", p1)
    line.set_meta("p2", p2)
    line.set_meta("explicit", true)
    line.set_meta("tier", tier)
    line.set_meta("corridor", on_corridor)
    road_layer.add_child(line)


func _add_supply_corridor_line(c1: Vector2, c2: Vector2, p1: int, p2: int) -> void:
    if road_layer == null:
        return
    var glow := Line2D.new()
    glow.points = PackedVector2Array([c1, c2])
    glow.antialiased = true
    glow.begin_cap_mode = Line2D.LINE_CAP_ROUND
    glow.end_cap_mode = Line2D.LINE_CAP_ROUND
    glow.default_color = Color(1.00, 0.78, 0.12, 0.28)
    glow.width = 5.0
    glow.z_as_relative = false
    glow.z_index = 24
    glow.set_meta("p1", p1)
    glow.set_meta("p2", p2)
    glow.set_meta("glow", true)
    road_layer.add_child(glow)
    var line := Line2D.new()
    line.points = PackedVector2Array([c1, c2])
    line.antialiased = true
    line.default_color = Color(1.00, 0.92, 0.28, 0.88)
    line.width = 2.8
    line.z_as_relative = false
    line.z_index = 25
    line.begin_cap_mode = Line2D.LINE_CAP_ROUND
    line.end_cap_mode = Line2D.LINE_CAP_ROUND
    line.set_meta("p1", p1)
    line.set_meta("p2", p2)
    line.set_meta("explicit", false)
    line.set_meta("tier", 2)
    line.set_meta("corridor", true)
    road_layer.add_child(line)


func _sync_road_tier_draw_zoom(_z: float) -> void:
    for tier in _road_tier_draw.keys():
        var node: Variant = _road_tier_draw[tier]
        if node != null and node is RoadTierDraw:
            (node as RoadTierDraw).redraw_roads()
    if _road_casing_draw != null and is_instance_valid(_road_casing_draw) and _road_casing_draw.has_method("redraw_roads"):
        _road_casing_draw.call("redraw_roads")


func get_road_cache_rebuild_count() -> int:
    return _road_cache_rebuild_count


func get_road_tier_cache() -> Array[Dictionary]:
    return _road_edge_cache


func road_cache_has_edge(p1: int, p2: int) -> bool:
    var key := RoadTierVisualScript.edge_key(p1, p2)
    for entry in _road_edge_cache:
        var ek := RoadTierVisualScript.edge_key(int(entry.get("p1", -1)), int(entry.get("p2", -1)))
        if ek == key:
            return true
    if find_road_node(p1, p2) != null:
        return true
    return false


func get_road_layer_line2d_count() -> int:
    if road_layer == null:
        return 0
    var n := 0
    for child in road_layer.get_children():
        if child is Line2D:
            n += 1
    return n


func get_road_tier_draw_node_count() -> int:
    var n := 0
    for tier in _road_tier_draw.keys():
        var node: Variant = _road_tier_draw[tier]
        if node != null and is_instance_valid(node):
            n += 1
    return n


func get_road_tier_draw(tier: int) -> Node:
    _ensure_road_tier_draw_nodes()
    var node_v: Variant = _road_tier_draw.get(tier, null)
    if node_v != null and node_v is Node and is_instance_valid(node_v):
        return node_v as Node
    return null


func paved_edge_visible_at_zoom(entry: Dictionary, zoom: float) -> bool:
    if bool(entry.get("demoted_stub", false)):
        return zoom + 0.001 >= RoadTierVisualScript.PAVED_RAMP_START
    return RoadTierVisualScript.tier_visible_at_zoom(
        int(entry.get("tier", 0)),
        bool(entry.get("explicit", false)),
        int(entry.get("display_tier", entry.get("tier", 0))),
        zoom
    )


func get_drawn_paved_keys_at_zoom(zoom: float) -> Array:
    var keys: Array = []
    var seen: Dictionary = {}
    var node: Node = get_road_tier_draw(1)
    var edges_v: Variant = node.get("edges") if node != null and "edges" in node else []
    var edges: Array = edges_v if typeof(edges_v) == TYPE_ARRAY else []
    for row_v in edges:
        if typeof(row_v) != TYPE_DICTIONARY:
            continue
        var row: Dictionary = row_v
        if not paved_edge_visible_at_zoom(row, zoom):
            continue
        var key: String = RoadTierVisualScript.edge_key(int(row.get("p1", 0)), int(row.get("p2", 0)))
        if key.is_empty() or seen.has(key):
            continue
        seen[key] = true
        keys.append(key)
    return keys


func get_drawn_highway_count() -> int:
    return RoadTierVisualScript.hwy3_drawn_highway_count(_road_edge_cache)


func get_highway_draw_z_index() -> int:
    ## Read the live tier-2 node z. Do not call _ensure_road_tier_draw_nodes:
    ## that restamps HIGHWAY_ABOVE_RIVER_Z and hides an under-river mutant.
    var existing: Node = null
    if road_layer != null:
        existing = road_layer.get_node_or_null("RoadTierDraw_2")
    if existing is Node2D and is_instance_valid(existing):
        return (existing as Node2D).z_index
    var cached_v: Variant = _road_tier_draw.get(2, null)
    if cached_v is Node2D and is_instance_valid(cached_v):
        return (cached_v as Node2D).z_index
    return HIGHWAY_ABOVE_RIVER_Z


func get_hub_city_label_names() -> Array:
    _ensure_hub_city_labels()
    var names: Array = []
    for key_v in _hub_labels.keys():
        var lbl_v: Variant = _hub_labels[key_v]
        if lbl_v == null or not (lbl_v is Label):
            continue
        var lbl: Label = lbl_v
        if not is_instance_valid(lbl) or not lbl.visible:
            continue
        var nm: String = str(lbl.text).strip_edges()
        if not nm.is_empty():
            names.append(nm)
    return names


func get_visible_hub_label_rects() -> Array:
    _ensure_hub_city_labels()
    var out: Array = []
    for key_v in _hub_labels.keys():
        var lbl_v: Variant = _hub_labels[key_v]
        if lbl_v == null or not (lbl_v is Label):
            continue
        var lbl: Label = lbl_v
        if not is_instance_valid(lbl) or not lbl.visible:
            continue
        out.append({
            "text": str(lbl.text),
            "key": RoadTierVisualScript.hwy3_label_alias_key(str(lbl.text)),
            "rect": Rect2(lbl.position, lbl.size),
            "priority": 80,
            "source": "hub",
        })
    for sp_v in _gold_spine_visible_labels():
        if typeof(sp_v) == TYPE_DICTIONARY:
            out.append(sp_v)
    return RoadTierVisualScript.hwy3_cull_label_candidates(out)


func get_hub_label_candidates_uncull() -> Array:
    return _collect_hub_label_candidates()


func _ensure_hub_city_labels() -> void:
    if _hub_label_layer != null and is_instance_valid(_hub_label_layer):
        return
    _hub_label_layer = CanvasLayer.new()
    _hub_label_layer.name = "Hwy3HubCityLabels"
    _hub_label_layer.layer = 19
    _hub_label_layer.follow_viewport_enabled = false
    add_child(_hub_label_layer)


func _make_hub_city_label(text: String) -> Label:
    var lbl := Label.new()
    lbl.name = "Hwy3HubLabel_%s" % text.replace(" ", "_")
    lbl.text = text
    lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
    lbl.visible = false
    lbl.add_theme_font_size_override("font_size", RoadTierVisualScript.END_LABEL_FONT_PX)
    lbl.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0, 0.96))
    lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
    lbl.add_theme_constant_override("outline_size", 4)
    lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
    lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
    lbl.clip_text = false
    lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
    return lbl


func _collect_hub_label_candidates() -> Array:
    var z: float = _get_current_zoom()
    var out: Array = []
    if not RoadTierVisualScript.hub_city_labels_visible_at_zoom(z):
        return out
    var dbg: Dictionary = RoadTierVisualScript.last_hwy3_debug
    var recs_v: Variant = dbg.get("records", [])
    var hubs_v: Variant = dbg.get("hubs", [])
    var recs: Array = recs_v if typeof(recs_v) == TYPE_ARRAY else []
    var hubs: Array = hubs_v if typeof(hubs_v) == TYPE_ARRAY else []
    var hub_pids: Dictionary = {}
    for h_v in hubs:
        if typeof(h_v) != TYPE_DICTIONARY:
            continue
        var hp: int = int((h_v as Dictionary).get("pid", 0))
        if hp > 0:
            hub_pids[hp] = true
    var hub_recs: Array = []
    for rec_v in recs:
        if typeof(rec_v) != TYPE_DICTIONARY:
            continue
        var rec: Dictionary = rec_v
        var pid: int = int(rec.get("pid", 0))
        if hub_pids.has(pid) or bool(rec.get("city_hub", false)) or bool(rec.get("capital", false)):
            hub_recs.append(rec)
    if hub_recs.is_empty():
        hub_recs = recs
    var xf: Transform2D = get_global_transform_with_canvas()
    var vp := get_viewport()
    var vr := Rect2(Vector2.ZERO, Vector2(1280, 720))
    if vp != null:
        vr = Rect2(Vector2.ZERO, Vector2(vp.get_visible_rect().size))
    var spine_keys: Dictionary = {}
    for sp_v in _gold_spine_visible_labels():
        if typeof(sp_v) != TYPE_DICTIONARY:
            continue
        var sk: String = str((sp_v as Dictionary).get("key", ""))
        if not sk.is_empty():
            spine_keys[sk] = true
    for rec2_v in hub_recs:
        if typeof(rec2_v) != TYPE_DICTIONARY:
            continue
        var rec2: Dictionary = rec2_v
        var cluster_n: int = RoadTierVisualScript.hwy3_metro_cluster_n(hub_recs, rec2)
        if not RoadTierVisualScript.should_label_hub_city(rec2, z, cluster_n):
            continue
        var text: String = RoadTierVisualScript.hwy3_city_label_text(rec2)
        if text.is_empty():
            continue
        var key: String = RoadTierVisualScript.hwy3_label_alias_key(text)
        if key.is_empty():
            continue
        if spine_keys.has(key):
            continue
        var c: Vector2 = rec2.get("centroid", Vector2.ZERO)
        if c == Vector2.ZERO:
            continue
        var screen: Vector2 = xf * c
        if not vr.has_point(screen):
            continue
        var est: Vector2 = Vector2(maxi(int(text.length()) * 8 + 12, 36), 20)
        var is_cap_hub: bool = bool(rec2.get("capital", false))
        # Offset capital city labels cleanly clear of capital stars and unit counters.
        var y_off: float = (est.y + 18.0) if is_cap_hub else (est.y + 6.0)
        var pos: Vector2 = screen - Vector2(est.x * 0.5, y_off)
        out.append({
            "text": text,
            "key": key,
            "rect": Rect2(pos, est),
            "priority": RoadTierVisualScript.hwy3_label_priority(rec2),
            "screen": screen,
            "source": "hub",
        })
    return out


func _gold_spine_visible_labels() -> Array:
    var out: Array = []
    if gold_spine_layer == null or not is_instance_valid(gold_spine_layer):
        return out
    if not bool(gold_spine_layer.get("end_labels_visible")):
        return out
    var layer: Node = gold_spine_layer.get_node_or_null("Ix1GoldSpineLabels")
    if layer == null:
        return out
    var xf: Transform2D = get_global_transform_with_canvas()
    var vp := get_viewport()
    var vr := Rect2(Vector2.ZERO, Vector2(1280, 720))
    if vp != null:
        vr = Rect2(Vector2.ZERO, Vector2(vp.get_visible_rect().size))
    var world_by_key: Dictionary = {}
    var recs_v: Variant = RoadTierVisualScript.last_hwy3_debug.get("records", [])
    if typeof(recs_v) == TYPE_ARRAY:
        for rec_v in recs_v:
            if typeof(rec_v) != TYPE_DICTIONARY:
                continue
            var rec: Dictionary = rec_v
            var rk: String = RoadTierVisualScript.hwy3_label_alias_key(
                RoadTierVisualScript.hwy3_city_label_text(rec)
            )
            if rk.is_empty():
                continue
            var c: Vector2 = rec.get("centroid", Vector2.ZERO)
            if c != Vector2.ZERO:
                world_by_key[rk] = c
    for ch in layer.get_children():
        if not (ch is Label):
            continue
        var lbl: Label = ch
        if not is_instance_valid(lbl) or not lbl.visible:
            continue
        var nm: String = str(lbl.text).strip_edges()
        if nm.is_empty():
            continue
        var key: String = RoadTierVisualScript.hwy3_label_alias_key(nm)
        if world_by_key.has(key):
            var world: Vector2 = world_by_key[key]
            if not vr.grow(48.0).has_point(xf * world):
                continue
        out.append({
            "text": nm,
            "key": key,
            "rect": Rect2(lbl.position, lbl.size),
            "priority": 70,
            "source": "gold_spine",
        })
    return out


func _cull_province_labels_against(kept: Array) -> void:
    var tree := get_tree()
    if tree == null:
        return
    var mr: Node = tree.get_first_node_in_group("map_renderer")
    if mr == null or not mr.has_method("cull_province_labels_for_hubs"):
        return
    var keys: Dictionary = {}
    var rects: Array = []
    for k_v in kept:
        if typeof(k_v) != TYPE_DICTIONARY:
            continue
        var k: Dictionary = k_v
        var key: String = str(k.get("key", ""))
        if not key.is_empty():
            keys[key] = true
        rects.append(k.get("rect", Rect2()))
    mr.call("cull_province_labels_for_hubs", keys, rects)


func _sync_hub_city_labels() -> void:
    _ensure_hub_city_labels()
    var z: float = _get_current_zoom()
    if not RoadTierVisualScript.hub_city_labels_visible_at_zoom(z):
        for hide_v in _hub_labels.values():
            if hide_v is Label and is_instance_valid(hide_v):
                (hide_v as Label).visible = false
        return
    var raw: Array = _collect_hub_label_candidates()
    var placed: Array = []
    for r_v in raw:
        if typeof(r_v) != TYPE_DICTIONARY:
            continue
        var row: Dictionary = r_v
        var text: String = str(row.get("text", ""))
        var key: String = str(row.get("key", RoadTierVisualScript.hwy3_label_alias_key(text)))
        if text.is_empty() or key.is_empty():
            continue
        var lbl: Label = null
        if _hub_labels.has(key) and _hub_labels[key] is Label and is_instance_valid(_hub_labels[key]):
            lbl = _hub_labels[key]
        else:
            lbl = _make_hub_city_label(text)
            _hub_label_layer.add_child(lbl)
            _hub_labels[key] = lbl
        if key == "koln":
            text = "Köln"
        lbl.text = text
        lbl.reset_size()
        var ms: Vector2 = lbl.get_minimum_size()
        lbl.custom_minimum_size = Vector2(ms.x + 8.0, ms.y + 4.0)
        lbl.reset_size()
        var screen: Vector2 = row.get("screen", Vector2.ZERO)
        var pos: Vector2 = screen - Vector2(lbl.size.x * 0.5, lbl.size.y + 6.0)
        lbl.position = pos
        lbl.visible = true
        row["rect"] = Rect2(lbl.position, lbl.size)
        row["text"] = text
        placed.append(row)
    var kept: Array = RoadTierVisualScript.hwy3_resolve_label_positions(placed)
    var keep_keys: Dictionary = {}
    for k_v in kept:
        if typeof(k_v) != TYPE_DICTIONARY:
            continue
        var krow: Dictionary = k_v
        var kk: String = str(krow.get("key", ""))
        if kk.is_empty():
            continue
        keep_keys[kk] = true
        if _hub_labels.has(kk) and _hub_labels[kk] is Label and is_instance_valid(_hub_labels[kk]):
            var placed_lbl: Label = _hub_labels[kk]
            var placed_rect: Rect2 = krow.get("rect", Rect2())
            placed_lbl.position = placed_rect.position
            placed_lbl.visible = true
    for leftover_k in _hub_labels.keys():
        if keep_keys.has(str(leftover_k)):
            continue
        var leftover_v: Variant = _hub_labels[leftover_k]
        if leftover_v is Label and is_instance_valid(leftover_v):
            (leftover_v as Label).visible = false
    _cull_province_labels_against(kept)


func get_cached_road_edge(p1: int, p2: int) -> Dictionary:
    var key := RoadTierVisualScript.edge_key(p1, p2)
    for entry in _road_edge_cache:
        var ek := RoadTierVisualScript.edge_key(int(entry.get("p1", -1)), int(entry.get("p2", -1)))
        if ek == key:
            return entry
    return {}


## Mark capital→front path edges for bright yellow corridor styling (supply mode).
func set_supply_corridor_path(province_path: Array) -> void:
    _supply_corridor_edges.clear()
    if province_path.size() < 2:
        if show_roads:
            rebuild_road_layer()
        return
    for i in range(province_path.size() - 1):
        var a := int(province_path[i])
        var b := int(province_path[i + 1])
        if a <= 0 or b <= 0:
            continue
        var key := "%d_%d" % [mini(a, b), maxi(a, b)]
        _supply_corridor_edges[key] = true
    if show_roads:
        rebuild_road_layer()
    queue_redraw()


func clear_supply_corridor_path() -> void:
    if _supply_corridor_edges.is_empty():
        return
    _supply_corridor_edges.clear()
    if show_roads:
        rebuild_road_layer()
    queue_redraw()


func _edge_on_supply_corridor(pid: int, nid: int, _mr: Variant = null) -> bool:
    if _supply_corridor_edges.is_empty():
        return false
    var key := "%d_%d" % [mini(pid, nid), maxi(pid, nid)]
    return _supply_corridor_edges.has(key)

func set_show_rails(enabled: bool):
    var was_on = show_rails
    show_rails = enabled
    if rail_layer:
        rail_layer.visible = show_rails
    if show_rails and not was_on:
        if rail_layer == null or rail_layer.get_child_count() == 0:
            rebuild_rail_layer()
    queue_redraw()

func set_show_cities(enabled: bool):
    var was_on = show_cities
    show_cities = enabled
    if city_layer:
        city_layer.visible = show_cities
    if show_cities and not was_on:
        rebuild_city_layer()
    queue_redraw()

func set_show_sites(enabled: bool):
    var was_on = show_sites
    show_sites = enabled
    if sites_layer:
        sites_layer.visible = show_sites
    if show_sites and not was_on:
        if sites_layer == null or sites_layer.get_child_count() == 0:
            rebuild_sites_layer()
    queue_redraw()

func toggle_roads():
    set_show_roads(not show_roads)

func toggle_rails():
    set_show_rails(not show_rails)

func toggle_cities():
    set_show_cities(not show_cities)

func toggle_sites():
    set_show_sites(not show_sites)


func reload_proposed_splits():
    """Force reload the latest raw proposed children from disk.
    Call this after editing subdivision_utils.py and re-running the Python generator."""
    proposed_data_loaded = false
    proposed_children.clear()
    _try_load_proposed_splits()
    queue_redraw()
    print("InfrastructureOverlayLayer: Reloaded raw proposed splits from disk.")


func force_full_refresh():
    """Called by DebugOverlay and other tools to force a complete redraw."""
    _try_load_proposed_splits()
    rebuild_all_infra_layers()
    queue_redraw()


func toggle_legend():
    """Minimal implementation to satisfy existing DebugOverlay calls.
    In a fuller version this would show/hide the full legend panel."""
    # For now we just force a refresh so any legend elements redraw.
    queue_redraw()


func _draw():
    if not map_manager:
        return

    var zoom := _get_current_zoom()
    var draw_provs: Dictionary = _get_provinces_for_layers()

    # Sub-layer Node2D children handle roads/rails/sites when visible. Cities only via nodes or explicit fallback.
    if show_cities and DRAW_CITY_FALLBACK:
        if not (city_layer and city_layer.get_child_count() > 0):
            _draw_cities_culled(zoom, draw_provs)

    if show_resource_icons:
        _draw_resource_icons_culled(zoom, draw_provs)

    if show_proposed_splits and OS.is_debug_build():
        _draw_proposed_splits(zoom)

    # Infra level numbers ("4" circle spam) only on infra mapmode or when roads layer is on.
    # Political default stays clean solid fills (player playtest 2026-07-28).
    var show_infra_nums := false
    if show_roads or show_rails:
        show_infra_nums = zoom >= 0.85
    if typeof(MapManager) != TYPE_NIL:
        pass
    # MapRenderer may set meta when current_map_mode == infra
    var mr := get_tree().get_first_node_in_group("map_renderer") if get_tree() else null
    if mr != null and str(mr.get("current_map_mode")) == "infra":
        show_infra_nums = zoom >= 0.45

    var drawn_chokes: Dictionary = {}
    _strait_symbols_drawn.clear()
    _strait_hover_hit_dirty = true
    for province_id in draw_provs:
        var province: Province = draw_provs[province_id]
        if province == null:
            continue

        var center = map_manager.get_province_centroid(province_id)

        var infra_level = province.infrastructure
        if show_infra_nums and infra_level >= 1 and not province.is_sea:
            _draw_infrastructure_marker(center, infra_level)

        if infrastructure_manager and infrastructure_manager.has_method("has_active_project") and infrastructure_manager.has_active_project(province_id):
            var proj_prog := 0.0
            if infrastructure_manager.has_method("get_project_progress"):
                proj_prog = infrastructure_manager.get_project_progress(province_id)
            var sabotaged := false
            if infrastructure_manager.has_method("is_project_sabotaged"):
                sabotaged = infrastructure_manager.is_project_sabotaged(province_id)
            _draw_active_project_marker(center, proj_prog, sabotaged, infra_level)

        # Damage/sabotage marker from live state (infra sabo, depot, site damage, project sabo).
        if zoom > 0.10:
            var dmg: Dictionary = ProvinceInsight.classify_province_map_damage(province)
            if bool(dmg.get("is_damaged", false)):
                _draw_damage_sabotage_marker(center, dmg)

        # Naval chokepoint marker: contest-aware color (cyan controlled, amber contested, dim unowned).
        if map_manager and map_manager.has_method("has_strategic_chokepoint") and map_manager.has_strategic_chokepoint(province_id):
            var paint_marker := true
            if map_manager.has_method("is_strait_marker"):
                paint_marker = bool(map_manager.is_strait_marker(province_id))
            if paint_marker:
                var choke_c: Vector2 = map_manager.get_chokepoint_anchor(province_id) if map_manager.has_method("get_chokepoint_anchor") else center
                _draw_chokepoint_for_pid(province_id, province, choke_c)
                drawn_chokes[int(province_id)] = true
            elif not paint_marker:
                drawn_chokes[int(province_id)] = true

        # HH monthly map signal marker on targeted province (+ secondary concurrent pulse).
        if zoom > 0.08 and typeof(GameData) != TYPE_NIL and GameData.has_method("get_peace_state"):
            var ps: Dictionary = GameData.get_peace_state()
            var sig: Dictionary = ps.get("hh_last_map_signal", {}) if ps is Dictionary else {}
            if bool(sig.get("active", false)) and int(sig.get("province_id", -1)) == province_id:
                _draw_hh_map_signal_marker(center, sig)
            var sig2: Dictionary = ps.get("hh_secondary_map_signal", {}) if ps is Dictionary else {}
            if bool(sig2.get("active", false)) and int(sig2.get("province_id", -1)) == province_id:
                # Offset so primary + secondary don't fully stack when same province (rare).
                var off := Vector2(10, -10) if int(sig.get("province_id", -2)) == province_id else Vector2.ZERO
                _draw_hh_map_signal_marker(center + off, sig2)

        for i in range(province.special_sites.size()):
            var site: SpecialSite = province.special_sites[i]
            if site == null:
                continue
            # RIVER-ICON-1: stack offset is screen px (was world units, so the gap grew with zoom).
            var z_off := _screen_scale()
            var offset = Vector2(0, -(SPECIAL_SITE_STACK_BASE_PX + i * SPECIAL_SITE_STACK_STEP_PX) / z_off)
            _draw_special_site(center + offset, site)

    # Always draw every data-driven choke (Danish Straits, English Channel, …) even if
    # viewport cull omitted that sea zone from draw_provs — diamonds must sit on correct seas.
    if map_manager and map_manager.has_method("get_naval_chokepoint_provinces"):
        var all_chokes: Array = map_manager.get_naval_chokepoint_provinces()
        for cid_v in all_chokes:
            var cid := int(cid_v)
            if drawn_chokes.has(cid):
                continue
            if map_manager.has_method("is_strait_marker") and not bool(map_manager.is_strait_marker(cid)):
                continue
            var ccent: Vector2 = map_manager.get_chokepoint_anchor(cid) if map_manager.has_method("get_chokepoint_anchor") else (map_manager.get_province_centroid(cid) if map_manager.has_method("get_province_centroid") else Vector2.ZERO)
            if ccent == Vector2.ZERO:
                continue
            var cp: Province = map_manager.get_province(cid) if map_manager.has_method("get_province") else null
            _draw_chokepoint_for_pid(cid, cp, ccent)
            drawn_chokes[cid] = true


func _draw_chokepoint_for_pid(province_id: int, province: Province, center: Vector2) -> void:
    ## RIVER-ICON-1: one strait symbol per chokepoint zone, coloured by the
    ## 4-state rule (see strait_symbol_state). Sea-lane tints no longer override
    ## the state colour; they stay available in the hover text.
    var at := center + (STRAIT_VISUAL_NUDGE.get(int(province_id), Vector2.ZERO) as Vector2)
    _strait_symbols_drawn[int(province_id)] = at
    _draw_strait_symbol(int(province_id), at, strait_symbol_state(int(province_id), province))


func _draw_infrastructure_marker(center: Vector2, level: int):
    var z := maxf(_get_current_zoom(), 0.04)
    var r := clamped_marker_world_radius(6.5, z, 9.0, 4.0)
    var pos = center - Vector2(0, clamped_marker_world_radius(infra_icon_size * 0.6, z, 14.0, 6.0))
    draw_circle(pos, r, Color(0.6, 0.6, 0.6, 0.85))
    
    var font = ThemeDB.fallback_font
    draw_string(font, pos - Vector2(4.0 / z, -4.0 / z), str(level), HORIZONTAL_ALIGNMENT_CENTER, -1, 12, Color.WHITE)


## Draws pulsing build/construction marker + dashed progress ring for an active provincial investment project.
## Uses real manager progress (0-1) and sabotage flag for color. Distinct from special_site rings but reuses dashed helper.
func _draw_active_project_marker(center: Vector2, progress: float, sabotaged: bool, current_infra: int):
    var base_pos := center + Vector2(0, -infra_icon_size * 1.35)  # stack above infra number marker
    var col := Color(0.35, 0.85, 0.95, 0.95) if not sabotaged else Color(1.0, 0.55, 0.35, 0.95)
    var icon := "⚒" if not sabotaged else "⚠"
    var font := ThemeDB.fallback_font

    var z := maxf(_get_current_zoom(), 0.04)
    # Pulsing background circle (breathing construction feel), clamped in screen px.
    var pulse := 0.75 + sin(Time.get_ticks_msec() / 420.0) * 0.18
    var bg_r := clamped_marker_world_radius(9.0 * pulse, z, 11.0, 4.0)
    draw_circle(base_pos, bg_r, Color(col, 0.12 * pulse))

    # Main icon
    draw_string(font, base_pos - Vector2(5.0 / z, 6.0 / z), icon, HORIZONTAL_ALIGNMENT_CENTER, -1, 15, col)

    # Progress ring (dashed, partial by progress), clamped in screen px.
    var ring_r := clamped_marker_world_radius(13.5, z, 14.0, 6.0)
    _draw_dashed_circle(base_pos, ring_r, col, 1.8 / z, 10, clampf(progress, 0.0, 1.0))

    # Small % label near
    var pct := int(round(clampf(progress, 0.0, 1.0) * 100.0))
    draw_string(font, base_pos + Vector2(10, -4), str(pct) + "%", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(col, 0.9))


func _draw_naval_chokepoint_marker(center: Vector2, col: Color = Color(0.35, 0.82, 1.0, 0.92)) -> void:
    ## RIVER-ICON-1: legacy entry point kept for callers/tests. The old small
    ## outlined diamond + anchor cross (4-7 px, <=0.72 alpha) is replaced by the
    ## single 22 px strait symbol. Without a province id the state is unknown,
    ## so it paints the unowned (bone) state.
    _draw_strait_symbol(-1, center, "unowned")


func _draw_damage_sabotage_marker(center: Vector2, dmg: Dictionary) -> void:
    ## Distinct map marker for live sabotage/depot/site damage (classify_map_damage).
    var pos := center + Vector2(-16, -8)
    var key := str(dmg.get("tint_key", ""))
    var col := Color(1.0, 0.35, 0.28, 0.95)
    if key in ["depot_sabotage", "supply_pressure"]:
        col = Color(1.0, 0.55, 0.18, 0.95)
    elif key == "site_damage":
        col = Color(1.0, 0.48, 0.35, 0.95)
    var z_dmg := maxf(_get_current_zoom(), 0.04)
    var pulse := 0.8 + sin(Time.get_ticks_msec() / 380.0) * 0.15
    draw_circle(pos, clamped_marker_world_radius(10.0 * pulse, z_dmg, 11.0, 4.0), Color(col.r, col.g, col.b, 0.14 * pulse))
    var font := ThemeDB.fallback_font
    var marker := str(dmg.get("marker", "⚠"))
    if marker.is_empty():
        marker = "⚠"
    draw_string(font, pos - Vector2(6, 6), marker, HORIZONTAL_ALIGNMENT_CENTER, -1, 14, col)


func _draw_hh_map_signal_marker(center: Vector2, sig: Dictionary) -> void:
    ## Monthly Hidden Hand background action marker on the targeted province.
    var pos := center + Vector2(16, -10)
    var col := Color(0.72, 0.42, 1.0, 0.95)
    if str(sig.get("tint_key", "")) == "infra_sabotage":
        col = Color(1.0, 0.4, 0.55, 0.95)
    var z_hh := maxf(_get_current_zoom(), 0.04)
    var pulse := 0.82 + sin(Time.get_ticks_msec() / 450.0) * 0.14
    draw_circle(pos, clamped_marker_world_radius(11.0 * pulse, z_hh, 11.0, 4.0), Color(col.r, col.g, col.b, 0.12 * pulse))
    var font := ThemeDB.fallback_font
    var marker := str(sig.get("marker", "👁"))
    draw_string(font, pos - Vector2(6, 6), marker, HORIZONTAL_ALIGNMENT_CENTER, -1, 14, col)


func _draw_special_site(pos: Vector2, site: SpecialSite):
    if not site or site.construction_state == SpecialSite.ConstructionState.NOT_BUILT:
        return

    var icon := "◆"
    var color := Color(0.9, 0.9, 0.9, 1.0)

    # Choose icon based on site type
    match site.site_type:
        SpecialSite.SiteType.PORT:
            icon = "⚓"
        SpecialSite.SiteType.AIRFIELD:
            icon = "✈"
        SpecialSite.SiteType.NAVAL_SHIPYARD:
            icon = "🚢"
        SpecialSite.SiteType.FACTORY:
            icon = "🏭"
        SpecialSite.SiteType.OIL_REFINERY:
            icon = "🛢"
        SpecialSite.SiteType.ICBM_SITE:
            icon = "🚀"
        SpecialSite.SiteType.RADAR_STATION, SpecialSite.SiteType.FLAK_BATTERY, SpecialSite.SiteType.MISSILE_DEFENSE:
            icon = "[RAD]"
        SpecialSite.SiteType.SPECIAL_PROJECT:
            icon = "⚗"
        SpecialSite.SiteType.FORTIFICATION:
            icon = "🏰"
        _:
            icon = "◆"

    # State-based coloring and effects via pure visual contract (distinct UC / complete / damaged).
    var vis: Dictionary = _MapPolishFormatters.special_site_map_visual(
        site.is_completed(),
        site.construction_state == SpecialSite.ConstructionState.UNDER_CONSTRUCTION,
        site.is_damaged(),
        float(site.construction_progress),
    )
    var z_site := _screen_scale()
    var site_ring_r := clamped_marker_world_radius(construction_ring_radius, z_site, 14.0, 6.0)
    var tint_key := str(vis.get("tint_key", ""))
    if tint_key == "under_construction":
        color = Color(0.35, 0.75, 1.0, 0.95)
        if bool(vis.get("progress_ring", false)):
            var prog := clampf(float(vis.get("ring_progress", 0.05)), 0.05, 1.0)
            _draw_dashed_circle(pos, site_ring_r, color, 2.0 / z_site, 12, prog)
        if bool(vis.get("pulse", false)):
            var pulse_uc = sin(Time.get_ticks_msec() / 300.0) * 0.18 + 0.82
            draw_circle(pos, site_ring_r * 0.5, Color(color, 0.12 * pulse_uc))
    elif tint_key == "damaged":
        color = Color(1.0, 0.45, 0.3, 0.95)
        # Soft damage halo (distinct from completion pulse)
        var pulse_dmg = sin(Time.get_ticks_msec() / 260.0) * 0.10 + 0.75
        draw_circle(pos, site_ring_r * 0.55, Color(1.0, 0.28, 0.18, 0.14 * pulse_dmg))
    elif tint_key == "complete":
        if site.tier >= 3:
            color = Color(1.0, 0.92, 0.5, 1.0)  # Gold for Tier 3
        elif site.tier == 2:
            color = Color(0.7, 0.95, 0.7, 1.0)
        else:
            color = Color(0.85, 0.95, 0.88, 1.0)
        # Completion pulse — healthy complete sites breathe (sabotaged never reach here)
        if bool(vis.get("completion_pulse", false)):
            var pulse_done = sin(Time.get_ticks_msec() / 520.0) * 0.12 + 0.88
            draw_circle(pos, site_ring_r * 0.42, Color(color, 0.10 * pulse_done))
    elif site.tier >= 3:
        color = Color(1.0, 0.92, 0.5, 1.0)
    elif site.tier == 2:
        color = Color(0.7, 0.95, 0.7, 1.0)

    # RIVER-ICON-1: fixed screen size (~24 px, cap 32), fully opaque, kept clear of labels.
    # Font size used to be 18 world units, so the glyph grew with zoom and was magnified soft.
    var font = ThemeDB.fallback_font
    var glyph_px := special_site_glyph_screen_px()
    var gpos := _site_glyph_clear_of_labels(pos, glyph_px, z_site)
    var opaque := Color(color.r, color.g, color.b, 1.0)
    var inv := 1.0 / z_site
    draw_set_transform(gpos, 0.0, Vector2(inv, inv))
    var gsize := font.get_string_size(icon, HORIZONTAL_ALIGNMENT_LEFT, -1, int(glyph_px))
    var baseline := Vector2(-gsize.x * 0.5, gsize.y * 0.32)
    # Thin dark keyline so the opaque glyph reads on light and dark fills.
    var key := Color(0.03, 0.04, 0.07, 1.0)
    for k_off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
        draw_string(font, baseline + k_off, icon, HORIZONTAL_ALIGNMENT_LEFT, -1, int(glyph_px), key)
    draw_string(font, baseline, icon, HORIZONTAL_ALIGNMENT_LEFT, -1, int(glyph_px), opaque)

    # Tier indicator for higher tiers
    if site.tier >= 2:
        draw_string(font, Vector2(glyph_px * 0.42, -glyph_px * 0.34), str(site.tier), HORIZONTAL_ALIGNMENT_CENTER, -1, maxi(9, int(glyph_px * 0.5)), opaque)

    # Compact effect chip (supply / trade) via MapPolishFormatters pure helper.
    if bool(vis.get("show_effect_chip", false)):
        var chip: String = _MapPolishFormatters.format_overlay_effect_chip(
            float(site.supply_bonus), float(site.trade_capacity)
        )
        if not chip.is_empty():
            draw_string(font, Vector2(-glyph_px * 0.5, glyph_px * 0.95), chip, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, int(glyph_px * 0.42)), opaque)

    # Damage cracks (visual feedback for sabotage/attack) — only when contract says so
    if bool(vis.get("show_damage_cracks", false)) and site.is_damaged():
        var dmg = site.damage_level
        for i in range(dmg):
            var crack_angle = -TAU * 0.3 + i * 0.45
            var c1 = Vector2(cos(crack_angle), sin(crack_angle)) * glyph_px * 0.38
            var c2 = Vector2(cos(crack_angle + 0.8), sin(crack_angle + 0.8)) * glyph_px * 0.6
            draw_line(c1, c2, Color(0.95, 0.25, 0.25, 1.0), 1.6)
    draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_construction_ring(pos: Vector2, color: Color):
    var z_cr := maxf(_get_current_zoom(), 0.04)
    var ring_r := clamped_marker_world_radius(construction_ring_radius, z_cr, 14.0, 6.0)
    var progress = 0.65  # Can be made dynamic via infrastructure_manager later
    _draw_dashed_circle(pos, ring_r, color, 2.0 / z_cr, 12, progress)
    
    # Subtle breathing/pulse effect
    var pulse = sin(Time.get_ticks_msec() / 300.0) * 0.18 + 0.82
    draw_circle(pos, ring_r * 0.5, Color(color, 0.1 * pulse))


func _draw_dashed_circle(center: Vector2, radius: float, color: Color, width: float, segments: int, progress: float):
    for i in range(segments):
        if float(i) / segments > progress:
            break
        if i % 2 == 0:
            var a1 = (float(i) / segments) * TAU
            var a2 = (float(i + 1) / segments) * TAU
            var p1 = center + Vector2(cos(a1), sin(a1)) * radius
            var p2 = center + Vector2(cos(a2), sin(a2)) * radius
            draw_line(p1, p2, color, width)


# === Cities / Urban Layer (fallback) ===
# The primary city visuals are now via the CityLayer sub-nodes (editable rects).
# This _draw_cities is kept as fallback when sub-layer has no children yet (e.g. before first rebuild or in some zoom/debug cases).
# It is skipped in _draw if city_layer has children.
# Visual "cities" that grow with development_level, population, factories.
# Makes provinces feel alive with urban development. Toggleable/updated on dev changes.
func _draw_cities(zoom: float = 1.0) -> void:
    _draw_cities_culled(zoom, _get_provinces_for_layers())


func _draw_cities_culled(zoom: float, provinces: Dictionary) -> void:
    if not map_manager or not show_cities or not DRAW_CITY_FALLBACK:
        return

    if zoom < 0.5:
        return

    for province_id in provinces:
        var province: Province = provinces[province_id]
        if province == null or province.is_sea:
            continue

        var center = map_manager.get_province_centroid(province_id)
        var dev = province.development_level
        var pop_factor = clampf(province.population / 500000.0, 0.5, 4.0)
        var fact = province.factories
        var num_buildings = mini(int(2 + dev * 0.8 + fact * 0.3 + pop_factor), MAX_CITY_BUILDINGS_PER_PROVINCE)

        for i in range(num_buildings):
            var angle = (i * 2.3) + (province_id % 5) * 0.5
            var dist = 4.0 + (i % 4) * 2.5 + (2.0 if dev > 6 else 0.0)
            var off = Vector2(cos(angle), sin(angle)) * dist
            var bsize = 2.5 + (dev / 4.0) + (1.0 if fact > 2 else 0.0)
            var bcol = Color(0.22, 0.22, 0.26, 0.65 + (dev * 0.02))
            if fact > 3:
                bcol = Color(0.18, 0.20, 0.25, 0.75)  # more industrial look
            draw_rect(Rect2(center + off - Vector2(bsize*0.5, bsize*0.5), Vector2(bsize, bsize)), bcol)

            # Small "road" stubs from city
            if i % 3 == 0 and dev > 4:
                var stub_dir = (center + off - center).normalized() * (bsize + 3)
                draw_line(center + off, center + off + stub_dir * 0.6, Color(0.35, 0.33, 0.30, 0.5), 1.2)


# === Simple Resource Icons (map improvement for visibility) ===
# Draws small indicators for primary resources when zoomed in.
func set_map_mode_for_glyphs(mode: String) -> void:
    var m := mode.strip_edges().to_lower()
    _glyph_map_mode = m
    show_resource_icons = m == "resources"
    queue_redraw()


func _draw_resource_icons(zoom: float = 1.0) -> void:
    if not show_resource_icons:
        return
    _draw_resource_icons_culled(zoom, _get_provinces_for_layers())


## Zoom gates for resource glyphs (strategic earlier, bulk later).
const RESOURCE_ZOOM_STRATEGIC := 0.38  ## oil/coal/uranium/rare_earths - earlier for ops
const RESOURCE_ZOOM_BULK := 0.48       ## food/grain and generic commodities


func resource_icon_min_zoom_for(primary: String) -> float:
    ## Pure helper for tests + draw path: when a resource type becomes visible.
    var key := primary.strip_edges().to_lower()
    match key:
        "oil", "fuel", "coal", "uranium", "rare_earths", "semiconductors", "rubber":
            return RESOURCE_ZOOM_STRATEGIC
        "iron", "steel", "aluminum", "aluminium", "fissiles", "helium3", "antimatter", "energy":
            return RESOURCE_ZOOM_STRATEGIC
        "chromium", "tungsten":
            return RESOURCE_ZOOM_STRATEGIC
        _:
            return RESOURCE_ZOOM_BULK


func icon_px_for_amount(amount: float) -> float:
    return ResourceHarvestCalculator.icon_px_for_amount(amount)


func _scenario_year() -> int:
    if typeof(TimeManager) != TYPE_NIL and "current_year" in TimeManager:
        return int(TimeManager.current_year)
    return 1936


func _era_scaled_resources(province: Province) -> Dictionary:
    if province == null or not (province.resources is Dictionary):
        return {}
    var scaled: Dictionary = ResourceHarvestCalculator.scale_deposits_for_year(province.resources, _scenario_year())
    if "resource_development" in province and province.resource_development is Dictionary:
        scaled = ResourceHarvestCalculator.apply_development(scaled, province.resource_development)
    return scaled


func _resource_tex(key: String) -> Texture2D:
    var k := key.strip_edges().to_lower()
    if _resource_tex_cache.has(k):
        return _resource_tex_cache[k] as Texture2D
    var tex: Texture2D = HudIconLibrary.resource_icon(k, 24)
    _resource_tex_cache[k] = tex
    return tex


func _draw_resource_icons_culled(zoom: float, provinces: Dictionary) -> void:
    if not show_resource_icons:
        return
    if not map_manager:
        return

    # Earliest strategic glyph zoom; bulk food/generic gated higher inside loop.
    if zoom < RESOURCE_ZOOM_STRATEGIC:
        return

    var board_n := provinces.size()
    if map_manager.has_method("get_province_count"):
        board_n = maxi(board_n, int(map_manager.get_province_count()))
    # Cap glyph count on world_full boards (MapZoomLOD pure helper).
    const MapZoomLODScript = preload("res://scripts/map/MapZoomLOD.gd")
    var icon_budget := int(MapZoomLODScript.max_resource_icons_for_board(board_n))
    var drawn := 0

    for province_id in provinces:
        if drawn >= icon_budget:
            break
        var province: Province = provinces[province_id]
        if province == null or province.is_sea:
            continue
        var era_res: Dictionary = _era_scaled_resources(province)
        if era_res.is_empty():
            continue

        var center = map_manager.get_province_centroid(province_id)
        var primary := ""
        var primary_amt := 0.0
        # Prefer strategic resources when present (era-scaled — 1918 hides aluminum/uranium).
        for key in ["oil", "coal", "rubber", "steel", "iron", "aluminum", "chromium", "tungsten", "uranium", "rare_earths"]:
            if era_res.has(key) and float(era_res[key]) > 0.0:
                primary = key
                primary_amt = float(era_res[key])
                break
        if primary == "":
            for k in era_res:
                if float(era_res[k]) > 0.0:
                    primary = str(k)
                    primary_amt = float(era_res[k])
                    break

        if primary == "":
            continue
        if zoom <= 0.6 or zoom < resource_icon_min_zoom_for(primary):
            continue

        drawn += 1
        var z_safe := maxf(zoom, 0.04)
        var screen_diam := clampf(12.0 + 4.8 * zoom, 14.0, 28.0)
        var world_diam := screen_diam / z_safe
        var world_r := world_diam * 0.5
        var ring_w := 1.5 / z_safe
        var px := world_diam * 0.66
        var icon_pos = center + Vector2(12.0 / z_safe, 12.0 / z_safe)
        var disc_col := Color(0.118, 0.161, 0.231, 0.94)   # #1E293B
        var ring_col := Color(0.055, 0.078, 0.122, 0.98)   # #0E141F
        var glyph_col := Color(0.910, 0.933, 0.969, 0.98)  # #E8EEF7
        draw_circle(icon_pos, world_r, disc_col)
        draw_arc(icon_pos, world_r, 0.0, TAU, 24, ring_col, ring_w, true)
        var tex: Texture2D = _resource_tex(primary)
        if tex != null:
            var sz := Vector2(px, px)
            draw_texture_rect(tex, Rect2(icon_pos - sz * 0.5, sz), false, glyph_col)
            continue
        var symbol = "●"
        var col = Color(0.8, 0.8, 0.6, 0.9)
        match primary.to_lower():
            "iron", "steel":
                symbol = "⚙"
                col = Color(0.55, 0.6, 0.68, 0.95)
            "coal":
                symbol = "⬛"
                col = Color(0.22, 0.22, 0.24, 0.95)
            "oil", "fuel":
                symbol = "🛢"
                col = Color(0.12, 0.12, 0.14, 0.95)
            "uranium":
                symbol = "☢"
                col = Color(0.45, 0.85, 0.35, 0.95)
            "rubber":
                symbol = "●"
                col = Color(0.35, 0.28, 0.22, 0.95)
            "aluminum", "aluminium":
                symbol = "◇"
                col = Color(0.75, 0.78, 0.85, 0.95)
            "chromium":
                symbol = "◆"
                col = Color(0.55, 0.35, 0.85, 0.95)
            "tungsten":
                symbol = "◆"
                col = Color(0.75, 0.55, 0.20, 0.95)
            "rare_earths", "semiconductors":
                symbol = "◆"
                col = Color(0.35, 0.85, 0.65, 0.95)
            "food", "grain", "agriculture":
                symbol = "🌾"
                col = Color(0.75, 0.7, 0.25, 0.9)
            _:
                symbol = "●"
                col = Color(0.7, 0.65, 0.5, 0.85)
        draw_circle(icon_pos, px * 0.42, col)
        var font := ThemeDB.fallback_font
        if font:
            draw_string(font, icon_pos + Vector2(-5, 4), symbol, HORIZONTAL_ALIGNMENT_CENTER, -1, 11, Color(1, 1, 1, 0.92))


func _road_world_width(screen_px: float) -> float:
    return screen_px / maxf(_get_current_zoom(), 0.04)


func _apply_screen_space_road_widths() -> void:
    if road_layer != null:
        var explicit_w := _road_world_width(ROAD_EXPLICIT_SCREEN_PX)
        for child in road_layer.get_children():
            if not (child is Line2D):
                continue
            var line := child as Line2D
            if bool(line.get_meta("explicit", false)):
                line.width = explicit_w
            elif bool(line.get_meta("corridor", false)):
                line.width = _road_world_width(ROAD_INFERRED_SCREEN_PX)
    _sync_road_tier_draw_zoom(_get_current_zoom())
    if gold_spine_layer != null and gold_spine_layer.has_method("redraw_gold_spine"):
        gold_spine_layer.call("redraw_gold_spine")


func _player_map_camera() -> Camera2D:
    var tree := get_tree()
    if tree != null:
        var nodes: Array = tree.get_nodes_in_group("map_renderer")
        if nodes.size() > 0:
            var mr: Node = nodes[0]
            var named := mr.get_node_or_null("MapCamera") as Camera2D
            if named != null:
                return named
    var vp := get_viewport()
    if vp != null:
        return vp.get_camera_2d()
    return null


func _get_current_zoom() -> float:
    # Player MapCamera — same zoom the F5 window uses. Do not prefer a stray Camera2D.
    var cam := _player_map_camera()
    if cam:
        return max(cam.zoom.x, cam.zoom.y)

    # Fallback: parent container scale (common pattern for map containers)
    var p := get_parent()
    if p:
        var s = p.get("scale")
        if s is Vector2:
            return max(s.x, s.y)
        if p.has_method("get_scale"):
            s = p.get_scale()
            if s is Vector2:
                return max(s.x, s.y)

    # Last resort
    return 1.0


# === Proposed Phase 1 Split Visualization (Map Generation Pipeline) ===
func _draw_proposed_splits(zoom: float = 1.0):
    if not show_proposed_splits or proposed_children.is_empty():
        return

    # Zoom gate — only useful when the player can actually read the small polygons
    if zoom < 0.55:
        return

    var font := ThemeDB.fallback_font
    var base_color := Color(0.2, 0.85, 0.9, 0.9)      # Bright cyan/teal for "proposed"
    var high_naval_color := Color(0.95, 0.7, 0.2, 0.95)  # Gold/orange for high naval importance children
    var fill_color := Color(0.2, 0.85, 0.9, 0.12)
    var label_color := Color(0.85, 0.95, 1.0, 0.95)
    var parent_label_color := Color(0.65, 0.72, 0.78, 0.75)

    for child in proposed_children:
        var pts_raw: Array = child.get("points", [])
        if pts_raw.size() < 3:
            continue

        var poly: PackedVector2Array = ProvincePolygonUtil.from_variant_points(pts_raw)
        poly = ProvincePolygonUtil.make_drawable(poly)
        if poly.size() < 3:
            continue

        var naval_imp: float = float(child.get("naval_importance", 0.0))
        var use_color := high_naval_color if naval_imp > 1.2 else base_color

        ProvincePolygonUtil.draw_fill(self, poly, fill_color)
        draw_polyline(poly, use_color, 2.4, true)
        draw_polyline(poly, Color(use_color, 0.35), 1.0, true)

        var cx := 0.0
        var cy := 0.0
        for pt in poly:
            cx += pt.x
            cy += pt.y
        if poly.size() > 0:
            cx /= poly.size()
            cy /= poly.size()

        var child_id: String = str(child.get("id", "child"))
        var parent_id = child.get("parent_id", "?")
        var label_pos := Vector2(cx, cy)

        draw_string(font, label_pos - Vector2(18, 0), child_id, HORIZONTAL_ALIGNMENT_CENTER, -1, 9, label_color)

        var parent_str := "← p" + str(parent_id)
        if naval_imp > 0.5:
            parent_str += "  naval:" + str(naval_imp)
        draw_string(font, label_pos + Vector2(-14, 11), parent_str, HORIZONTAL_ALIGNMENT_CENTER, -1, 7, parent_label_color)

    if zoom > 0.9:
        var hint := "RAW PROPOSED SPLITS (from Python generator) — orange = high naval value"
        draw_string(font, Vector2(80, 48), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.3, 0.9, 0.95, 0.6))


## Child of InfrastructureOverlayLayer. Visible is zoom-toggled like SitesLayer so
## operational zoom paints without relying on parent _draw (which does not rerun on zoom).

# === RIVER-ICON-1 slice 1: fixed-size site glyphs + one strait symbol per chokepoint zone ===

const SPECIAL_SITE_GLYPH_SCREEN_PX := 24.0
const SPECIAL_SITE_GLYPH_SCREEN_CAP_PX := 32.0
const SPECIAL_SITE_STACK_BASE_PX := 26.0
const SPECIAL_SITE_STACK_STEP_PX := 26.0
const STRAIT_SYMBOL_SCREEN_PX := 22.0
const STRAIT_HOVER_RADIUS_PX := 16.0
const STRAIT_LABEL_SCREEN_PX := 12.0
## Close zoom: camera zoom at/above this shows the strait name beside the symbol.
const STRAIT_LABEL_MIN_ZOOM := 1.2
const STRAIT_STATE_BONE := Color(0.91, 0.87, 0.76, 1.0)
const STRAIT_STATE_BLUE := Color(0.22, 0.52, 0.95, 1.0)
const STRAIT_STATE_AMBER := Color(0.98, 0.70, 0.16, 1.0)
const STRAIT_STATE_RED := Color(0.90, 0.18, 0.16, 1.0)
const STRAIT_BADGE_COLOR := Color(0.06, 0.08, 0.12, 1.0)
## Visual-only display nudge (world units). The Danish Straits water anchor sits
## 0.3 units off the west coast of Zealand; move the symbol ~8 units west into the
## middle of the Great Belt. Data anchors and province ids are unchanged.
const STRAIT_VISUAL_NUDGE := {
    950025: Vector2(-8.1, 2.1),
}
const STRAIT_DISPLAY_NAMES := {
    950001: "English Channel",
    950007: "Red Sea",
    950008: "Persian Gulf",
    950012: "East China Sea",
    950019: "Strait of Gibraltar",
    950020: "Bosporus",
    950021: "Suez Canal",
    950022: "Strait of Hormuz",
    950023: "Strait of Malacca",
    950024: "Tsushima Strait",
    950025: "Danish Straits",
    950128: "Alboran Sea",
    950188: "Bering Strait",
    950274: "Mozambique Channel",
    950280: "Gulf of Aden",
}

## province_id -> world position of the symbol drawn this frame (one per zone).
var _strait_symbols_drawn: Dictionary = {}
var _strait_hover_pid: int = -1
var _strait_mouse_local: Vector2 = Vector2(INF, INF)
var _strait_mouse_scale: float = -1.0
var _strait_hover_hit_dirty: bool = true
var _strait_hover_state: String = ""
var _strait_hover_tooltip: String = ""
var _strait_hover_redraw_count: int = 0


## Full canvas-to-screen scale (camera zoom × container/viewport scale).
func _screen_scale() -> float:
    var vp := get_viewport()
    if vp != null:
        var cs := vp.get_canvas_transform().get_scale()
        var parent_scale := get_global_transform().get_scale()
        var m := maxf(absf(cs.x * parent_scale.x), absf(cs.y * parent_scale.y))
        if m > 0.001:
            return m
    return maxf(_get_current_zoom(), 0.04)


static func special_site_glyph_screen_px() -> float:
    return minf(SPECIAL_SITE_GLYPH_SCREEN_PX, SPECIAL_SITE_GLYPH_SCREEN_CAP_PX)


static func strait_symbol_screen_px() -> float:
    return STRAIT_SYMBOL_SCREEN_PX


static func strait_symbol_color(state: String) -> Color:
    match state:
        "controlled":
            return STRAIT_STATE_BLUE
        "contested":
            return STRAIT_STATE_AMBER
        "blocked":
            return STRAIT_STATE_RED
        _:
            return STRAIT_STATE_BONE


## 4 states from existing control / blockade data.
## blocked = impassable to the viewing country (FormationMovement.can_pass_strait).
func strait_symbol_state(province_id: int, province: Province = null) -> String:
    var viewer := _living_player_tag()
    if province_id > 0 and not viewer.is_empty() and not FormationMovement.can_pass_strait(province_id, viewer):
        return "blocked"
    var contest: Dictionary = {}
    if map_manager and map_manager.has_method("get_chokepoint_contest_state"):
        contest = map_manager.get_chokepoint_contest_state(province_id)
    if bool(contest.get("contested", false)):
        return "contested"
    if bool(contest.get("unowned", false)):
        return "unowned"
    var ctrl := str(contest.get("controller", "")).strip_edges()
    if ctrl.is_empty() and province != null:
        ctrl = str(province.owner_tag).strip_edges()
    if ctrl.is_empty() and contest.is_empty():
        return "unowned"
    if ctrl.is_empty():
        return "unowned"
    return "controlled"


func strait_symbol_display_name(province_id: int) -> String:
    if STRAIT_DISPLAY_NAMES.has(province_id):
        return str(STRAIT_DISPLAY_NAMES[province_id])
    if map_manager and map_manager.has_method("get_province"):
        var p: Province = map_manager.get_province(province_id)
        if p != null:
            return str(p.name)
    return "Strait"


static func strait_symbol_tooltip_text(display_name: String, state: String, contest: Dictionary, ctrl: String, viewer: String) -> String:
    var lines: PackedStringArray = [display_name]
    var mine := not ctrl.is_empty() and not viewer.is_empty() and ctrl.strip_edges().to_upper() == viewer.strip_edges().to_upper()
    match state:
        "blocked":
            lines.append("Blocked to your fleets%s" % ((" by %s" % ctrl) if not ctrl.is_empty() else ""))
            if bool(contest.get("contested", false)):
                lines.append("Contested")
        "contested":
            if mine:
                lines.append("Contested · controlled by you")
            else:
                lines.append("Contested%s" % ((" · controller %s" % ctrl) if not ctrl.is_empty() else ""))
        "unowned":
            lines.append("Unowned")
        _:
            if mine:
                lines.append("Controlled by you")
            else:
                lines.append("Controlled by %s" % ctrl if not ctrl.is_empty() else "Controlled")
    return "\n".join(lines)


func strait_symbol_hover_text(province_id: int) -> String:
    var p: Province = null
    if map_manager and map_manager.has_method("get_province"):
        p = map_manager.get_province(province_id)
    var state := strait_symbol_state(province_id, p)
    var contest: Dictionary = {}
    if map_manager and map_manager.has_method("get_chokepoint_contest_state"):
        contest = map_manager.get_chokepoint_contest_state(province_id)
    var ctrl := str(contest.get("controller", "")).strip_edges()
    if ctrl.is_empty() and p != null:
        ctrl = str(p.owner_tag).strip_edges()
    return strait_symbol_tooltip_text(strait_symbol_display_name(province_id), state, contest, ctrl, _living_player_tag())


## province ids that carry a strait symbol (the 15 strait markers), deduplicated.
func strait_symbol_zone_ids() -> Array:
    var out: Array = []
    if map_manager == null or not map_manager.has_method("get_naval_chokepoint_provinces"):
        return out
    var seen: Dictionary = {}
    for cid_v in map_manager.get_naval_chokepoint_provinces():
        var cid := int(cid_v)
        if seen.has(cid):
            continue
        if map_manager.has_method("is_strait_marker") and not bool(map_manager.is_strait_marker(cid)):
            continue
        seen[cid] = true
        out.append(cid)
    return out


func get_strait_symbols_drawn() -> Dictionary:
    return _strait_symbols_drawn.duplicate()


## One 22 screen-px opaque badge: dark disc, two facing bank chevrons, channel in the state colour.
func _draw_strait_symbol(province_id: int, center: Vector2, state: String) -> void:
    var z := _screen_scale()
    var px := STRAIT_SYMBOL_SCREEN_PX
    var col := strait_symbol_color(state)
    var inv := 1.0 / z
    draw_set_transform(center, 0.0, Vector2(inv, inv))
    var r := px * 0.5
    draw_circle(Vector2.ZERO, r, STRAIT_BADGE_COLOR)
    draw_arc(Vector2.ZERO, r - 0.8, 0.0, TAU, 28, col, 1.6, true)
    # Banks: two chevrons pointing at the channel.
    var bank := Color(0.93, 0.93, 0.90, 1.0) if state != "unowned" else col
    var lw := 2.0
    draw_polyline(PackedVector2Array([Vector2(-7.5, -5.0), Vector2(-3.2, 0.0), Vector2(-7.5, 5.0)]), bank, lw, true)
    draw_polyline(PackedVector2Array([Vector2(7.5, -5.0), Vector2(3.2, 0.0), Vector2(7.5, 5.0)]), bank, lw, true)
    if state == "contested":
        # Broken channel.
        draw_line(Vector2(0.0, -6.5), Vector2(0.0, -2.0), col, 2.4, true)
        draw_line(Vector2(0.0, 2.0), Vector2(0.0, 6.5), col, 2.4, true)
    else:
        draw_line(Vector2(0.0, -6.5), Vector2(0.0, 6.5), col, 2.4, true)
    if state == "blocked":
        # Bar closing the channel.
        draw_line(Vector2(-5.0, 0.0), Vector2(5.0, 0.0), col, 2.6, true)
    var font := ThemeDB.fallback_font
    var zoom := maxf(_get_current_zoom(), 0.04)
    if province_id > 0 and zoom >= STRAIT_LABEL_MIN_ZOOM and province_id != _strait_hover_pid:
        var nm := strait_symbol_display_name(province_id)
        var lp := Vector2(r + 4.0, STRAIT_LABEL_SCREEN_PX * 0.36)
        for k_off in [Vector2(-1, 0), Vector2(1, 0), Vector2(0, -1), Vector2(0, 1)]:
            draw_string(font, lp + k_off, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, int(STRAIT_LABEL_SCREEN_PX), Color(0.02, 0.03, 0.05, 1.0))
        draw_string(font, lp, nm, HORIZONTAL_ALIGNMENT_LEFT, -1, int(STRAIT_LABEL_SCREEN_PX), Color(0.97, 0.97, 0.94, 1.0))
    if province_id > 0 and province_id == _strait_hover_pid:
        var txt := _strait_hover_tooltip
        var rows := txt.split("\n")
        var w := 0.0
        for row in rows:
            w = maxf(w, font.get_string_size(row, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x)
        var h := float(rows.size()) * 16.0 + 6.0
        var origin := Vector2(r + 6.0, -h - 2.0)
        draw_rect(Rect2(origin, Vector2(w + 12.0, h)), Color(0.05, 0.06, 0.09, 1.0), true)
        draw_rect(Rect2(origin, Vector2(w + 12.0, h)), col, false, 1.2)
        for i in range(rows.size()):
            draw_string(font, origin + Vector2(6.0, 16.0 * float(i + 1) - 3.0), rows[i], HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(0.97, 0.97, 0.94, 1.0))
    draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _update_strait_hover() -> void:
    _update_strait_hover_at(get_local_mouse_position())


func _update_strait_hover_at(m: Vector2) -> void:
    var z := _screen_scale()
    var best := _strait_hover_pid
    if _strait_hover_hit_dirty or m != _strait_mouse_local or z != _strait_mouse_scale:
        _strait_hover_hit_dirty = false
        _strait_mouse_local = m
        _strait_mouse_scale = z
        best = -1
        var best_d := STRAIT_HOVER_RADIUS_PX / z
        for pid_v in _strait_symbols_drawn.keys():
            var d := m.distance_to(_strait_symbols_drawn[pid_v] as Vector2)
            if d <= best_d:
                best_d = d
                best = int(pid_v)
    var state := ""
    var tooltip := ""
    if best >= 0:
        var p: Province = null
        if map_manager and map_manager.has_method("get_province"):
            p = map_manager.get_province(best)
        state = strait_symbol_state(best, p)
        tooltip = strait_symbol_hover_text(best)
    if best != _strait_hover_pid or state != _strait_hover_state or tooltip != _strait_hover_tooltip:
        _strait_hover_pid = best
        _strait_hover_state = state
        _strait_hover_tooltip = tooltip
        _strait_hover_redraw_count += 1
        queue_redraw()


## Visible map label rects in this layer's local space.
func _visible_label_rects_local() -> Array:
    var out: Array = []
    var inv := get_global_transform().affine_inverse()
    if _hub_label_layer != null and is_instance_valid(_hub_label_layer):
        for key_v in _hub_labels.keys():
            var lv: Variant = _hub_labels[key_v]
            if lv is Label and is_instance_valid(lv) and (lv as Label).is_visible_in_tree() and not (lv as Label).text.strip_edges().is_empty():
                var l := lv as Label
                # CanvasLayer child: screen rect -> canvas (world) -> local.
                var scr := Rect2(l.position, l.size)
                var vp := get_viewport()
                if vp != null:
                    var ct := vp.get_canvas_transform().affine_inverse()
                    var a := ct * scr.position
                    var b := ct * scr.end
                    out.append(Rect2(a, b - a).abs())
    var mr := get_tree().get_first_node_in_group("map_renderer") if get_tree() else null
    if mr != null:
        var labels_v: Variant = mr.get("_province_name_labels")
        if labels_v is Dictionary:
            for lv in (labels_v as Dictionary).values():
                if lv is Label and is_instance_valid(lv) and (lv as Label).is_visible_in_tree() and not (lv as Label).text.strip_edges().is_empty():
                    var l := lv as Label
                    out.append(_label_rect_local(l, inv))
        var nodes_v: Variant = mr.get("province_nodes")
        if nodes_v is Dictionary:
            for nv in (nodes_v as Dictionary).values():
                if not (nv is Node2D) or not is_instance_valid(nv):
                    continue
                for ch in (nv as Node2D).get_children():
                    if ch is Label and (ch as Label).is_visible_in_tree() and (ch as Label).has_meta(&"_map_glyph_px") and not (ch as Label).text.strip_edges().is_empty():
                        var l := ch as Label
                        out.append(_label_rect_local(l, inv))
    return out



## Label rect in this layer's local space. Map labels are often scaled down
## (Label.scale) to keep a constant screen size, so use the drawn rect, not size alone.
func _label_rect_local(l: Label, inv: Transform2D) -> Rect2:
    var gt := l.get_global_transform()
    var a := inv * (gt * Vector2.ZERO)
    var b := inv * (gt * l.size)
    var rr := Rect2(a, b - a).abs()
    # Map labels are often laid out at size.x 0 or 1 until a later frame; the drawn
    # text width is then the minimum size (or the font measurement of the text).
    var ms := l.get_minimum_size()
    var want := Vector2(maxf(l.size.x, ms.x), maxf(l.size.y, ms.y))
    if want.x <= 2.0 and not l.text.is_empty():
        var font := l.get_theme_font("font")
        var fs := l.get_theme_font_size("font_size")
        if font != null:
            var ts := font.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fs)
            want.x = maxf(want.x, ts.x)
            want.y = maxf(want.y, ts.y)
    if want.x > l.size.x + 0.5 or want.y > l.size.y + 0.5:
        var b2 := inv * (gt * want)
        rr = Rect2(a, b2 - a).abs()
    return rr

## Keep the site glyph clear of labels: if its screen box overlaps a visible label,
## move it to the nearest free side (right, left, below, above).
const SITE_LABEL_CACHE_MSEC := 250
var _site_label_cache_valid := false
var _site_label_cache_msec := 0
var _site_label_cache_key: Array = []
var _site_label_cache: Array = []
var _site_glyph_clear_cache: Dictionary = {}
var _site_label_scan_count := 0


func _ensure_site_label_cache(z: float) -> void:
    var now := Time.get_ticks_msec()
    var vp := get_viewport()
    var ct := vp.get_canvas_transform() if vp != null else Transform2D.IDENTITY
    var key := [z, get_global_transform(), ct]
    if _site_label_cache_valid and now - _site_label_cache_msec < SITE_LABEL_CACHE_MSEC and key == _site_label_cache_key:
        return
    _site_label_cache = _visible_label_rects_local()
    _site_label_scan_count += 1
    _site_glyph_clear_cache.clear()
    _site_label_cache_key = key
    _site_label_cache_msec = now
    _site_label_cache_valid = true


func _site_glyph_clear_of_labels(pos: Vector2, glyph_px: float, z: float) -> Vector2:
    _ensure_site_label_cache(z)
    var key := Vector4(pos.x, pos.y, glyph_px, z)
    if _site_glyph_clear_cache.has(key):
        return _site_glyph_clear_cache[key]
    var result := _compute_site_glyph_clear_of_labels(pos, glyph_px, z)
    _site_glyph_clear_cache[key] = result
    return result


func _compute_site_glyph_clear_of_labels(pos: Vector2, glyph_px: float, z: float) -> Vector2:
    var rects := _site_label_cache
    if rects.is_empty():
        return pos
    var half := (glyph_px * 0.5 + 2.0) / z
    var box := Rect2(pos - Vector2(half, half), Vector2(half * 2.0, half * 2.0))
    var hit: Rect2 = Rect2()
    var found := false
    for rv in rects:
        var rr: Rect2 = rv
        if rr.intersects(box):
            hit = rr
            found = true
            break
    if not found:
        return pos
    var candidates: Array = [
        Vector2(hit.end.x + half, pos.y),
        Vector2(hit.position.x - half, pos.y),
        Vector2(pos.x, hit.end.y + half),
        Vector2(pos.x, hit.position.y - half),
    ]
    for cv in candidates:
        var c: Vector2 = cv
        var cb := Rect2(c - Vector2(half, half), Vector2(half * 2.0, half * 2.0))
        var clear := true
        for rv in rects:
            if (rv as Rect2).intersects(cb):
                clear = false
                break
        if clear:
            return c
    # Nearest side is still blocked. Step farther along the same four directions
    # so the glyph is not left sitting under a label.
    for step in [2.0, 3.0, 4.0]:
        var far: Array = [
            Vector2(hit.end.x + half * step, pos.y),
            Vector2(hit.position.x - half * step, pos.y),
            Vector2(pos.x, hit.end.y + half * step),
            Vector2(pos.x, hit.position.y - half * step),
        ]
        for cv in far:
            var c2: Vector2 = cv
            var cb2 := Rect2(c2 - Vector2(half, half), Vector2(half * 2.0, half * 2.0))
            var clear2 := true
            for rv in rects:
                if (rv as Rect2).intersects(cb2):
                    clear2 = false
                    break
            if clear2:
                return c2
    return candidates[0]


class IndustryMarksDraw extends Node2D:
    var marks: Array = []

    func setup_marks(rows: Array) -> void:
        marks = rows.duplicate()
        queue_redraw()

    func _pid_is_starved(pid: int) -> bool:
        var tree := get_tree()
        if tree == null:
            return false
        var layer := tree.get_first_node_in_group("factory_status")
        if layer != null and layer.has_method("has_marker"):
            return bool(layer.call("has_marker", pid))
        return false

    func _draw() -> void:
        if marks.is_empty():
            return
        for row_v in marks:
            if typeof(row_v) != TYPE_DICTIONARY:
                continue
            var row: Dictionary = row_v
            var pid := int(row.get("pid", -1))
            var center: Vector2 = row.get("center", Vector2.ZERO)
            var starved := _pid_is_starved(pid)
            if bool(row.get("factory", false)) and not starved:
                draw_rect(Rect2(center - Vector2(5, 4), Vector2(10, 8)), Color(0.2, 0.2, 0.22, 0.8))
                draw_line(center + Vector2(2, -4), center + Vector2(2, -10), Color(0.15, 0.15, 0.15, 0.9), 1.5)
            if bool(row.get("refinery", false)) and not starved:
                draw_rect(Rect2(center + Vector2(-8, -3), Vector2(6, 6)), Color(0.18, 0.18, 0.2, 0.85))
                draw_rect(Rect2(center + Vector2(3, -2), Vector2(5, 5)), Color(0.18, 0.18, 0.2, 0.85))
            if bool(row.get("port", false)):
                draw_line(center + Vector2(-12, 8), center + Vector2(12, 8), Color(0.3, 0.28, 0.25, 0.85), 2.2)
            if bool(row.get("air", false)):
                draw_line(center + Vector2(-10, 0), center + Vector2(10, 0), Color(0.25, 0.25, 0.35, 0.9), 2.0)


## IX-1 queued / construction preview. Two corridor edges only. `_draw` only —
## never Line2D children, never rebuilt by rebuild_road_layer (zoom silent-exit).
## Draws in hub-local space so the CanvasItem AABB stays tiny (world GIS cents
## are ~4254,944 — absolute AA lines froze the windowed main thread + OOM).
class Ix1SpinePreviewDraw extends Node2D:
    var state: String = ""
    var pct: float = 0.0
    var hub_pid: int = 710417
    var cents: Dictionary = {}
    var last_draw_segs: int = 0
    var _in_draw: bool = false

    func setup_spine(new_state: String, new_pct: float, pid: int, new_cents: Dictionary) -> void:
        state = new_state.strip_edges().to_lower()
        pct = clampf(new_pct, 0.0, 100.0)
        hub_pid = pid if pid > 0 else 710417
        cents = new_cents.duplicate()
        var hub_c: Vector2 = _as_finite_vec(cents.get(hub_pid, Vector2.ZERO))
        # Hub-local draw: child AABB is ~8u, not a 4k×1k world box.
        if hub_c != Vector2.ZERO:
            position = hub_c
        if not _in_draw:
            queue_redraw()

    func redraw_spine() -> void:
        if not _in_draw:
            queue_redraw()

    func preview_edges() -> Array:
        if state not in ["queued", "construction"]:
            return []
        return [
            {"a": 710416, "b": 710417, "kind": state},
            {"a": 710417, "b": 710418, "kind": state},
        ]

    func _as_finite_vec(v: Variant) -> Vector2:
        if typeof(v) != TYPE_VECTOR2:
            return Vector2.ZERO
        var vec: Vector2 = v
        if not is_finite(vec.x) or not is_finite(vec.y):
            return Vector2.ZERO
        return vec

    func _draw() -> void:
        if _in_draw:
            return
        _in_draw = true
        last_draw_segs = 0
        if state == "built" or state.is_empty():
            _in_draw = false
            return
        var origin: Vector2 = position
        var pairs: Array = [[710417, 710416], [710417, 710418]]
        for pair in pairs:
            var a_abs: Vector2 = _as_finite_vec(cents.get(int(pair[0]), Vector2.ZERO))
            var b_abs: Vector2 = _as_finite_vec(cents.get(int(pair[1]), Vector2.ZERO))
            if a_abs == Vector2.ZERO and b_abs == Vector2.ZERO:
                continue
            var a: Vector2 = a_abs - origin
            var b: Vector2 = b_abs - origin
            if not is_finite(a.x) or not is_finite(b.x):
                continue
            if state == "queued":
                _draw_spine_dashed(a, b, Color(0.55, 0.48, 0.28, 0.45), 2.0)
            else:
                var t := clampf(pct / 100.0, 0.06, 1.0)
                var mid: Vector2 = a.lerp(b, t)
                draw_line(a, mid, Color(0.82, 0.58, 0.18, 0.90), 3.0, false)
                last_draw_segs += 1
                _draw_spine_hatches(a, mid)
                if t < 0.999:
                    _draw_spine_dashed(mid, b, Color(0.55, 0.42, 0.18, 0.50), 2.1)
        _in_draw = false

    func _draw_spine_dashed(from: Vector2, to: Vector2, col: Color, width: float) -> void:
        var delta: Vector2 = to - from
        var length := delta.length()
        if not is_finite(length) or length < 0.75:
            return
        var dir: Vector2 = delta / length
        if not is_finite(dir.x) or not is_finite(dir.y):
            return
        var dash := IX1_PREVIEW_DASH
        var gap := IX1_PREVIEW_GAP
        var step := maxf(dash + gap, IX1_PREVIEW_MIN_STEP)
        if not is_finite(step) or step < IX1_PREVIEW_MIN_STEP:
            step = IX1_PREVIEW_MIN_STEP
        var walked := 0.0
        var n := 0
        while walked < length and n < IX1_PREVIEW_MAX_SEGS:
            var a: Vector2 = from + dir * walked
            var b: Vector2 = from + dir * minf(walked + dash, length)
            if is_finite(a.x) and is_finite(b.x):
                draw_line(a, b, col, width, false)
                last_draw_segs += 1
            walked += step
            n += 1

    func _draw_spine_hatches(from: Vector2, to: Vector2) -> void:
        var delta: Vector2 = to - from
        var length := delta.length()
        if not is_finite(length) or length < 2.0:
            return
        var dir: Vector2 = delta / length
        if not is_finite(dir.x) or not is_finite(dir.y):
            return
        var perp := Vector2(-dir.y, dir.x) * 4.5
        var step := maxf(length / 8.0, IX1_PREVIEW_MIN_STEP)
        if not is_finite(step) or step < IX1_PREVIEW_MIN_STEP:
            step = IX1_PREVIEW_MIN_STEP
        var walked := step
        var n := 0
        while walked < length and n < IX1_PREVIEW_MAX_HATCHES:
            var p: Vector2 = from + dir * walked
            if is_finite(p.x):
                draw_line(p - perp, p + perp, Color(0.90, 0.70, 0.22, 0.70), 1.4, false)
                last_draw_segs += 1
            walked += step
            n += 1


## RT-1 batched intact roads: one node per tier, screen-pixel widths from zoom.
## Cache lives on the overlay; this node only redraws. Never creates Line2Ds.
class RoadCasingDraw extends Node2D:
    var chains: Array = []
    var _last_zoom: float = -1.0
    var _in_draw: bool = false

    func _ready() -> void:
        z_as_relative = false
        z_index = ROAD_CASING_Z
        visible = false
        set_process(true)

    func setup_chains(new_chains: Array) -> void:
        chains = new_chains.duplicate()
        if not _in_draw:
            queue_redraw()

    func redraw_roads() -> void:
        if not _in_draw:
            queue_redraw()

    func _process(_delta: float) -> void:
        var z := _canvas_zoom()
        if absf(z - _last_zoom) > 0.008:
            _last_zoom = z
            queue_redraw()

    func _canvas_zoom() -> float:
        return RoadTierVisualScript.canvas_zoom_of(self)

    func _draw_road_quad(from: Vector2, to: Vector2, col: Color, world_w: float) -> void:
        RoadTierVisualScript.paint_road_quad(self, from, to, col, world_w)

    func _draw() -> void:
        if _in_draw or not visible:
            return
        _in_draw = true
        var zoom := _canvas_zoom()
        var logistics_casing := true
        var plan: Array = RoadTierVisualScript.build_road_draw_plan(chains, zoom, logistics_casing)
        RoadTierVisualScript.paint_road_plan(self, plan, "casing", zoom)
        _in_draw = false


class RoadTierDraw extends Node2D:
    var tier: int = 0
    var edges: Array = []
    var chains: Array = []
    var _bucket: String = "political"
    var _last_zoom: float = -1.0
    var _in_draw: bool = false

    func _ready() -> void:
        z_as_relative = false
        z_index = HIGHWAY_ABOVE_RIVER_Z if tier == 2 else ROAD_BELOW_UNITS_Z
        set_process(true)
        _apply_bucket_visual()

    func setup_edges(new_edges: Array) -> void:
        edges = new_edges.duplicate()
        if not _in_draw:
            queue_redraw()

    func setup_chains(new_chains: Array) -> void:
        chains = new_chains.duplicate()
        if not _in_draw:
            queue_redraw()

    func apply_bucket(bucket: String) -> void:
        _bucket = bucket
        _apply_bucket_visual()
        if not _in_draw:
            queue_redraw()

    func _apply_bucket_visual() -> void:
        var a: float = RoadTierVisualScript.road_tier_mode_alpha(_bucket, tier, _canvas_zoom())
        visible = a > 0.001
        modulate = Color(1, 1, 1, a if visible else 0.0)

    func redraw_roads() -> void:
        if not _in_draw:
            queue_redraw()

    func _process(_delta: float) -> void:
        var z := _canvas_zoom()
        if absf(z - _last_zoom) > 0.008:
            _last_zoom = z
            _apply_bucket_visual()
            queue_redraw()

    func _canvas_zoom() -> float:
        var tree := get_tree()
        if tree != null:
            var nodes: Array = tree.get_nodes_in_group("map_renderer")
            if nodes.size() > 0:
                var mr: Node = nodes[0]
                var named := mr.get_node_or_null("MapCamera") as Camera2D
                if named != null:
                    return maxf(absf(named.zoom.x), absf(named.zoom.y))
        var from_canvas: float = RoadTierVisualScript.canvas_zoom_of(self)
        if from_canvas > 0.04:
            return from_canvas
        var vp := get_viewport()
        if vp != null:
            return MapZoomLOD.read_camera_zoom(vp)
        return 1.0

    func _world_width(screen_px: float) -> float:
        ## Convert designed screen px through the live canvas transform, not a
        ## separately queried Camera2D.zoom. At Europe/Home those can disagree
        ## (far pair 710412–710424 measured 7 px at both casing 9 and 12).
        var canvas_s: float = absf(get_global_transform_with_canvas().get_scale().x)
        if not is_finite(canvas_s) or canvas_s < 0.04:
            canvas_s = _canvas_zoom()
        return screen_px / maxf(canvas_s, 0.04)

    func _edge_visible(entry: Dictionary, zoom: float) -> bool:
        if bool(entry.get("demoted_stub", false)):
            return zoom + 0.001 >= RoadTierVisualScript.PAVED_RAMP_START
        return RoadTierVisualScript.tier_visible_at_zoom(
            int(entry.get("tier", 0)),
            bool(entry.get("explicit", false)),
            int(entry.get("display_tier", entry.get("tier", 0))),
            zoom
        )

    func _draw() -> void:
        if _in_draw or not visible:
            return
        _in_draw = true
        var z := _canvas_zoom()
        var lod: int = RoadTierVisualScript.lod_band_for_zoom(z)
        match tier:
            1:
                _draw_paved(lod, z)
            2:
                _draw_highway(lod, z)
            _:
                _draw_dirt(lod, z)
        _in_draw = false

    func _draw_dirt(_lod: int, zoom: float) -> void:
        if RoadTierVisualScript.dirt_hidden_at_zoom(zoom):
            return
        var w := _world_width(RoadTierVisualScript.DIRT_SCREEN_PX)
        var col := RoadTierVisualScript.DIRT_COLOR
        for entry in edges:
            if not _edge_visible(entry, zoom):
                continue
            var a: Vector2 = entry.get("c1", Vector2.ZERO)
            var b: Vector2 = entry.get("c2", Vector2.ZERO)
            if a == Vector2.ZERO or b == Vector2.ZERO:
                continue
            _draw_dashed(a, b, col, w, zoom)

    func _draw_paved(_lod: int, zoom: float) -> void:
        var core_w := _world_width(RoadTierVisualScript.PAVED_SCREEN_PX)
        var edge_w := _world_width(RoadTierVisualScript.PAVED_SCREEN_PX + RoadTierVisualScript.PAVED_EDGE_SCREEN_PX)
        var core := RoadTierVisualScript.PAVED_COLOR
        var edge := RoadTierVisualScript.PAVED_EDGE_COLOR
        for entry in edges:
            if not _edge_visible(entry, zoom):
                continue
            var a: Vector2 = entry.get("c1", Vector2.ZERO)
            var b: Vector2 = entry.get("c2", Vector2.ZERO)
            if a == Vector2.ZERO or b == Vector2.ZERO:
                continue
            draw_line(a, b, edge, edge_w, false)
            draw_line(a, b, core, core_w, false)

    func _draw_highway(_lod: int, zoom: float) -> void:
        ## Non-AA quads so the player-seen width matches HIGHWAY_*_SCREEN_PX.
        ## Never antialiased draw_line (IX-1 windowed OOM).
        var far: bool = _lod <= 0
        var close: bool = _lod >= 2
        var case_px: float = RoadTierVisualScript.HIGHWAY_CASING_SCREEN_PX
        var core_px: float = RoadTierVisualScript.HIGHWAY_SCREEN_PX
        if far:
            case_px = RoadTierVisualScript.HIGHWAY_FAR_CASING_SCREEN_PX
            core_px = RoadTierVisualScript.HIGHWAY_FAR_CORE_SCREEN_PX
        elif close:
            case_px = RoadTierVisualScript.HIGHWAY_CLOSE_CASING_SCREEN_PX
            core_px = RoadTierVisualScript.HIGHWAY_CLOSE_CORE_SCREEN_PX
        var case_w := _world_width(case_px)
        var core_w := _world_width(core_px)
        var canvas_s: float = absf(get_global_transform_with_canvas().get_scale().x)
        if not is_finite(canvas_s) or canvas_s < 0.04:
            canvas_s = _canvas_zoom()
        if far or (not close):
            ## Far: 20 screen px so an honest (one-orientation) sample is ≥9.
            ## Mid: 14 screen px so the same pair measures ≥12 without shopping.
            var min_case: float = 20.0
            if not far:
                min_case = 14.0
            min_case = min_case / maxf(canvas_s, 0.04)
            if case_w + 0.01 < min_case:
                var boost: float = min_case / maxf(case_w, 0.01)
                case_w = min_case
                core_w *= boost
        ## Keep metro casing inside RT-1 ceilings; widen only core/stripe.
        var case_ceil: float = RoadTierVisualScript.HWY3_FAR_CASING_CEILING_PX if far else RoadTierVisualScript.HWY3_DEFAULT_CASING_CEILING_PX
        if close:
            case_ceil = 999.0
        var case_screen: float = case_w * maxf(canvas_s, 0.04)
        if case_screen > case_ceil + 0.01:
            case_w *= case_ceil / case_screen
        if far and not OS.get_environment("EOA_RT1_PIXEL_OUT").strip_edges().is_empty():
            print("HWY2_FAR_WIDTH zoom=%.3f canvas_s=%.3f case_px=%.1f case_w=%.2f screen_est=%.2f" % [
                _canvas_zoom(),
                canvas_s,
                case_px,
                case_w,
                case_w * maxf(canvas_s, 0.04),
            ])
        var stripe_w := _world_width(RoadTierVisualScript.HIGHWAY_STRIPE_SCREEN_PX)
        var casing := RoadTierVisualScript.HIGHWAY_CASING_COLOR
        var stripe := RoadTierVisualScript.HIGHWAY_STRIPE_COLOR
        var core := RoadTierVisualScript.HIGHWAY_CORE_COLOR
        var metro_mult: float = RoadTierVisualScript.HWY3_METRO_CASING_MULT
        for entry in edges:
            if not _edge_visible(entry, zoom):
                continue
            var a: Vector2 = entry.get("c1", Vector2.ZERO)
            var b: Vector2 = entry.get("c2", Vector2.ZERO)
            if a == Vector2.ZERO or b == Vector2.ZERO:
                continue
            var mw: float = metro_mult if bool(entry.get("metro", false)) else 1.0
            _draw_road_quad(a, b, casing, case_w)
            _draw_road_quad(a, b, core, core_w * mw)
            if not far:
                _draw_road_quad(a, b, stripe, stripe_w * mw)

    func _draw_road_quad(from: Vector2, to: Vector2, col: Color, world_w: float) -> void:
        RoadTierVisualScript.paint_road_quad(self, from, to, col, world_w)

    func _draw_dashed(from: Vector2, to: Vector2, col: Color, width: float, zoom: float) -> void:
        var delta: Vector2 = to - from
        var length := delta.length()
        if not is_finite(length) or length < 0.75:
            return
        var dir: Vector2 = delta / length
        var z := maxf(zoom, 0.04)
        var dash := RoadTierVisualScript.DIRT_DASH_SCREEN_PX / z
        var gap := RoadTierVisualScript.DIRT_GAP_SCREEN_PX / z
        var step := maxf(dash + gap, 0.35)
        var walked := 0.0
        var n := 0
        while walked < length and n < 64:
            var a: Vector2 = from + dir * walked
            var b: Vector2 = from + dir * minf(walked + dash, length)
            draw_line(a, b, col, width, false)
            walked += step
            n += 1


## Built IX-1 gold spine: ONE joined Bonn→Köln→Leverkusen polyline.
## Non-AA filled quads. Close/far = GOLD_SPINE_SCREEN_PX (16) / halo 20.
## Mid lod only = 28 / halo 34. Never antialiased draw_line (IX-1 windowed OOM).
## S2 labels live on a CanvasLayer (screen space), not Node2D-child Controls.
class Ix1GoldSpineDraw extends Node2D:
    var built: bool = false
    var cents: Dictionary = {}
    var end_labels_visible: bool = false
    var _last_zoom: float = -1.0
    var _in_draw: bool = false
    var _label_layer: CanvasLayer = null
    var _bonn_label: Label = null
    var _koln_label: Label = null
    var _lev_label: Label = null
    var _band_gold_px: float = GOLD_SPINE_SCREEN_PX
    var _band_halo_px: float = GOLD_SPINE_HALO_SCREEN_PX

    func _ready() -> void:
        z_as_relative = false
        z_index = GOLD_SPINE_Z
        set_process(true)
        visible = false
        _refresh_gold_band(_canvas_zoom())
        _ensure_end_labels()

    func setup_gold_spine(new_cents: Dictionary, is_built: bool) -> void:
        cents = new_cents.duplicate()
        built = is_built
        var hub_c: Vector2 = _as_finite_vec(cents.get(710417, Vector2.ZERO))
        if hub_c != Vector2.ZERO:
            position = hub_c
        visible = built
        _refresh_gold_band(_canvas_zoom())
        _ensure_end_labels()
        _sync_end_labels()
        if not _in_draw:
            queue_redraw()

    func redraw_gold_spine() -> void:
        _refresh_gold_band(_canvas_zoom())
        _sync_end_labels()
        if not _in_draw:
            queue_redraw()

    func _process(_delta: float) -> void:
        var z := _canvas_zoom()
        if absf(z - _last_zoom) > 0.008:
            _last_zoom = z
            _refresh_gold_band(z)
            _sync_end_labels()
            if built:
                queue_redraw()

    func _refresh_gold_band(zoom: float) -> void:
        var lod: int = RoadTierVisualScript.lod_band_for_zoom(zoom)
        if lod == 1:
            _band_gold_px = GOLD_SPINE_MID_SCREEN_PX
            _band_halo_px = GOLD_SPINE_MID_HALO_SCREEN_PX
        else:
            _band_gold_px = GOLD_SPINE_SCREEN_PX
            _band_halo_px = GOLD_SPINE_HALO_SCREEN_PX

    func _canvas_zoom() -> float:
        var tree := get_tree()
        if tree != null:
            var nodes: Array = tree.get_nodes_in_group("map_renderer")
            if nodes.size() > 0:
                var mr: Node = nodes[0]
                var named := mr.get_node_or_null("MapCamera") as Camera2D
                if named != null:
                    return maxf(absf(named.zoom.x), absf(named.zoom.y))
        var vp := get_viewport()
        if vp != null:
            return MapZoomLOD.read_camera_zoom(vp)
        return 1.0

    func _world_width(screen_px: float) -> float:
        return screen_px / maxf(_canvas_zoom(), 0.04)

    func _as_finite_vec(v: Variant) -> Vector2:
        if typeof(v) != TYPE_VECTOR2:
            return Vector2.ZERO
        var vec: Vector2 = v
        if not is_finite(vec.x) or not is_finite(vec.y):
            return Vector2.ZERO
        return vec

    func _ensure_end_labels() -> void:
        if _label_layer == null or not is_instance_valid(_label_layer):
            _label_layer = get_node_or_null("Ix1GoldSpineLabels") as CanvasLayer
            if _label_layer == null:
                _label_layer = CanvasLayer.new()
                _label_layer.name = "Ix1GoldSpineLabels"
                _label_layer.layer = 18
                _label_layer.follow_viewport_enabled = false
                add_child(_label_layer)
        if _bonn_label == null or not is_instance_valid(_bonn_label):
            _bonn_label = _make_end_label("Bonn")
            _label_layer.add_child(_bonn_label)
        if _koln_label == null or not is_instance_valid(_koln_label):
            _koln_label = _make_end_label("Köln")
            _label_layer.add_child(_koln_label)
        if _lev_label == null or not is_instance_valid(_lev_label):
            _lev_label = _make_end_label("Leverkusen")
            _label_layer.add_child(_lev_label)

    func _make_end_label(text: String) -> Label:
        var lbl := Label.new()
        lbl.name = "Ix1Label_%s" % text
        lbl.text = text
        lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
        lbl.visible = false
        lbl.add_theme_font_size_override("font_size", RoadTierVisualScript.END_LABEL_FONT_PX)
        lbl.add_theme_color_override("font_color", Color(0.96, 0.97, 1.0, 0.96))
        lbl.add_theme_color_override("font_outline_color", Color(0.02, 0.03, 0.06, 0.95))
        lbl.add_theme_constant_override("outline_size", 4)
        lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
        lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
        lbl.clip_text = false
        lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
        return lbl

    func _sync_end_labels() -> void:
        _ensure_end_labels()
        var z := _canvas_zoom()
        var bonn: Vector2 = _as_finite_vec(cents.get(710416, Vector2.ZERO))
        var lev: Vector2 = _as_finite_vec(cents.get(710418, Vector2.ZERO))
        var span: float = 0.0
        if bonn != Vector2.ZERO and lev != Vector2.ZERO:
            span = bonn.distance_to(lev)
        end_labels_visible = built and RoadTierVisualScript.end_labels_visible_for_span(z, span)
        if not end_labels_visible:
            if _bonn_label != null:
                _bonn_label.visible = false
            if _koln_label != null:
                _koln_label.visible = false
            if _lev_label != null:
                _lev_label.visible = false
            return
        var xf := get_global_transform_with_canvas()
        var origin: Vector2 = position
        var koeln: Vector2 = _as_finite_vec(cents.get(710417, Vector2.ZERO))
        var bonn_s: Vector2 = xf * (bonn - origin)
        var lev_s: Vector2 = xf * (lev - origin)
        var koeln_s: Vector2 = xf * (koeln - origin)
        # Push along the spine, away from the Köln hub / tooltip, opposite sides.
        var bonn_away: Vector2 = bonn_s - koeln_s
        var lev_away: Vector2 = lev_s - koeln_s
        if bonn_away.length() < 1.0:
            bonn_away = Vector2(-1.0, 0.6)
        if lev_away.length() < 1.0:
            lev_away = Vector2(1.0, -0.6)
        bonn_away = bonn_away.normalized()
        lev_away = lev_away.normalized()
        var bonn_perp := Vector2(-bonn_away.y, bonn_away.x)
        var lev_perp := Vector2(-lev_away.y, lev_away.x)
        var spine_dir: Vector2 = lev_s - bonn_s
        if spine_dir.length() < 1.0:
            spine_dir = Vector2(0.0, -1.0)
        spine_dir = spine_dir.normalized()
        var west := Vector2(-spine_dir.y, spine_dir.x)
        if west.x > 0.0:
            west = -west
        var bonn_pos: Vector2 = bonn_s + bonn_away * 36.0 + bonn_perp * 22.0
        var lev_pos: Vector2 = lev_s + lev_away * 36.0 - lev_perp * 22.0
        ## Köln sits west of the hub so it misses the gold stroke and the inspector.
        var koln_pos: Vector2 = koeln_s + west * 44.0 - spine_dir * 10.0
        var vp := get_viewport()
        var vr := Rect2(Vector2.ZERO, Vector2(1280, 720))
        if vp != null:
            vr = Rect2(Vector2.ZERO, Vector2(vp.get_visible_rect().size))
        _size_end_label(_bonn_label)
        _size_end_label(_koln_label)
        _size_end_label(_lev_label)
        bonn_pos = _clamp_label_pos(bonn_pos, _bonn_label.size, vr)
        lev_pos = _clamp_label_pos(lev_pos, _lev_label.size, vr)
        koln_pos = _clamp_label_pos(koln_pos, _koln_label.size, vr)
        var br := Rect2(bonn_pos, _bonn_label.size)
        var lr := Rect2(lev_pos, _lev_label.size)
        var kr := Rect2(koln_pos, _koln_label.size)
        if br.intersects(lr):
            lev_pos.y -= _lev_label.size.y + 10.0
            lev_pos = _clamp_label_pos(lev_pos, _lev_label.size, vr)
            lr = Rect2(lev_pos, _lev_label.size)
        if kr.intersects(br) or kr.intersects(lr):
            koln_pos += west * 28.0
            koln_pos = _clamp_label_pos(koln_pos, _koln_label.size, vr)
            kr = Rect2(koln_pos, _koln_label.size)
        if kr.intersects(br) or kr.intersects(lr):
            koln_pos.y -= _koln_label.size.y + 12.0
            koln_pos = _clamp_label_pos(koln_pos, _koln_label.size, vr)
        var hub_hit := Rect2(koeln_s - Vector2(18, 18), Vector2(36, 36))
        if Rect2(koln_pos, _koln_label.size).intersects(hub_hit):
            koln_pos += west * 24.0
            koln_pos = _clamp_label_pos(koln_pos, _koln_label.size, vr)
        _bonn_label.position = bonn_pos
        _koln_label.position = koln_pos
        _lev_label.position = lev_pos
        _bonn_label.visible = true
        _koln_label.visible = true
        _lev_label.visible = true

    func _size_end_label(lbl: Label) -> void:
        if lbl == null:
            return
        lbl.reset_size()
        var ms: Vector2 = lbl.get_minimum_size()
        lbl.custom_minimum_size = Vector2(ms.x + 8.0, ms.y + 4.0)
        lbl.reset_size()

    func _clamp_label_pos(pos: Vector2, size: Vector2, vr: Rect2) -> Vector2:
        var p: Vector2 = pos
        var pad := 6.0
        p.x = clampf(p.x, vr.position.x + pad, vr.position.x + vr.size.x - size.x - pad)
        p.y = clampf(p.y, vr.position.y + 86.0, vr.position.y + vr.size.y - size.y - pad)
        return p

    func _draw() -> void:
        if _in_draw:
            return
        _in_draw = true
        if not built:
            _in_draw = false
            return
        var origin: Vector2 = position
        var bonn: Vector2 = _as_finite_vec(cents.get(710416, Vector2.ZERO))
        var koeln: Vector2 = _as_finite_vec(cents.get(710417, Vector2.ZERO))
        var lev: Vector2 = _as_finite_vec(cents.get(710418, Vector2.ZERO))
        if bonn == Vector2.ZERO or koeln == Vector2.ZERO or lev == Vector2.ZERO:
            _in_draw = false
            return
        var pts := PackedVector2Array([bonn - origin, koeln - origin, lev - origin])
        var halo_w := _world_width(_band_halo_px)
        var gold_w := _world_width(_band_gold_px)
        # Non-AA quads. Mid uses 28/34; close/far stay 16/20.
        for i in range(1, pts.size()):
            _draw_spine_quad(pts[i - 1], pts[i], GOLD_SPINE_HALO_COLOR, halo_w)
            _draw_spine_quad(pts[i - 1], pts[i], ROAD_EXPLICIT_COLOR, gold_w)
        var cap_r := gold_w * 0.5
        var halo_r := halo_w * 0.5
        for p in pts:
            draw_circle(p, halo_r, GOLD_SPINE_HALO_COLOR)
            draw_circle(p, cap_r, ROAD_EXPLICIT_COLOR)
        _in_draw = false

    func _draw_spine_quad(from: Vector2, to: Vector2, col: Color, world_w: float) -> void:
        var delta: Vector2 = to - from
        var length := delta.length()
        if not is_finite(length) or length < 0.05:
            return
        var dir: Vector2 = delta / length
        var half: float = world_w * 0.5
        var perp := Vector2(-dir.y, dir.x) * half
        var poly := PackedVector2Array([from + perp, to + perp, to - perp, from - perp])
        draw_colored_polygon(poly, col)
