# scripts/ui/TopInfoBar.gd
class_name TopInfoBar
extends Control

const _HudIcons = preload("res://scripts/ui/HudIconLibrary.gd")
const _DadBuild := preload("res://scripts/core/DadBuild.gd")

@export var player_country_tag: String = "USA"

@onready var date_time_label: Label = $ContentRow/LeftContainer/DateTimeLabel


@onready var pause_button: Button = $ContentRow/LeftContainer/TimeSpeedContainer/PauseButton
@onready var speed1_button: Button = $ContentRow/LeftContainer/TimeSpeedContainer/Speed1Button
@onready var speed2_button: Button = $ContentRow/LeftContainer/TimeSpeedContainer/Speed2Button
@onready var speed3_button: Button = $ContentRow/LeftContainer/TimeSpeedContainer/Speed3Button
@onready var speed4_button: Button = $ContentRow/LeftContainer/TimeSpeedContainer/Speed4Button

@onready var production_button: Button = $ContentRow/CenterContainer/ProductionButton
@onready var leaders_button: Button = $ContentRow/CenterContainer/LeadersButton
@onready var technology_button: Button = $ContentRow/CenterContainer/TechnologyButton
@onready var diplomacy_button: Button = $ContentRow/CenterContainer/DiplomacyButton
@onready var agents_button: Button = $ContentRow/CenterContainer/AgentsButton
@onready var map_button: Button = $ContentRow/CenterContainer/MapButton
var trade_button: Button   # Added dynamically for quick Trade access
var space_button: Button   # Space layer board (orbital compact ledger)
var matchmaking_button: Button  # Thin multiplayer queue lobby

@onready var steel_label: Label = $ContentRow/RightContainer/ResourcesContainer/SteelLabel
@onready var aluminum_label: Label = $ContentRow/RightContainer/ResourcesContainer/AluminumLabel
@onready var oil_label: Label = $ContentRow/RightContainer/ResourcesContainer/OilLabel
@onready var rubber_label: Label = $ContentRow/RightContainer/ResourcesContainer/RubberLabel

# High-value visibility polish: Compact "Direction" label for Trust Erosion / Demographic trajectory (from Policy/Law + erosion systems).
# Player always sees at a glance which way the nation is heading (immigration strain, printing, native growth, foreign military loyalty) and can act via Policy screen or agents.
var direction_label: Button   # Added dynamically for Policy/Demographic direction (Trust Erosion, non-citizen pressure, loyalty). Clickable to policy.

var menu_button: MenuButton  # created dynamically in _setup_compact_menu to save top bar space
# Legacy flat buttons may exist in scene; we consolidate into menu for space (hide them)
@onready var save_button: Button = $ContentRow/RightContainer/MenuContainer/SaveButton
@onready var load_button: Button = $ContentRow/RightContainer/MenuContainer/LoadButton
@onready var settings_button: Button = $ContentRow/RightContainer/MenuContainer/SettingsButton
@onready var help_button: Button = $ContentRow/RightContainer/MenuContainer/HelpButton

var debug_button: Button   # Only created in debug builds, added to menu

var current_speed: int = 1
var is_paused: bool = false
## Wall-clock last sim tick (msec). Avoids Timer + Engine.time_scale freeze/double-scale.
var _last_sim_tick_msec: int = 0
## True while a day advance is on the main thread (prevents tick-storm: day work >1s → immediate next day).
var _sim_tick_busy: bool = false
## When busy was set (watchdog clears stuck busy so clock cannot freeze at Feb 28 forever).
var _sim_tick_busy_since_msec: int = 0
const SIM_TICK_INTERVAL_MS := 1000
const SIM_TICK_BUSY_WATCHDOG_MS := 8000
## After 1x/Space, softpipe must leave 1 Jan 00:00. Force one hour if the first tick was lost.
const LIVE_CLOCK_00_WATCHDOG_MS := 2000
var _clock_unpause_msec: int = 0

## Layout breakpoints (viewport width). Secondary screens always live in More ▾ for usability.
const WIDTH_COMPACT := 1400
const WIDTH_NARROW := 1100
const WIDTH_SHOW_RESOURCES := 1280
const WIDTH_SHOW_ALL_SPEEDS := 900
const SEARCH_WIDTH_WIDE := 308.0
const SEARCH_WIDTH_COMPACT := 108.0
const SEARCH_WIDTH_NARROW := 96.0
## Floor that still keeps a LineEdit + Go inside the chip row at 1280.
const SEARCH_WIDTH_FLOOR := 96.0
## Compact 1280: hide the in-row war chip (War Progress strip carries the names)
## so "At war: Fra..." cannot shove Menu off the right edge.
const WAR_CHIP_MAX_COMPACT := 28.0
const WAR_CHIP_MAX_WIDE := 160.0
const MANDATE_FLASH_HOLD_SEC := 2.55
const MANDATE_FLASH_FADE_SEC := 0.45
## RC4b vs origin/main 81206a82 (~18%): Stab/War pills 74×26 font 11 → 87×31
## font 13; compact min width 70 → 83; resource numbers 12/13 → 14/15; icons
## 16 → 19. Matches date-text visual weight without crowding 1280 nav/search.
const STAB_WAR_PILL_SIZE := Vector2(87.0, 31.0)
const STAB_WAR_PILL_SIZE_COMPACT := Vector2(83.0, 31.0)
const STAB_WAR_FONT_SIZE := 13
const STAB_WAR_GLYPH_SIZE := Vector2(13.0, 14.0)
const RESOURCE_FONT_COMPACT := 14
const RESOURCE_FONT_WIDE := 15
const RESOURCE_ICON_PX := 19
const RESOURCE_ICON_TEX_PX := 28
const RESOURCE_DECORATE_PX := 19
const RESOURCE_CHIP_HEIGHT := 26.0
const RESOURCE_LABEL_HEIGHT := 21.0
## Fitted Search width for one viewport. Cleared at the start of each layout.
var _fitted_search_width: float = -1.0
var _fitted_search_vp: float = -1.0
var _fitting_row: bool = false
var energy_label: Label = null

@onready var _content_row: HBoxContainer = $ContentRow
@onready var _resources_container: HBoxContainer = $ContentRow/RightContainer/ResourcesContainer
@onready var _center_container: HBoxContainer = $ContentRow/CenterContainer
@onready var _left_container: HBoxContainer = $ContentRow/LeftContainer
@onready var _right_container: HBoxContainer = $ContentRow/RightContainer
@onready var _menu_container: HBoxContainer = $ContentRow/RightContainer/MenuContainer
@onready var _time_speed_container: HBoxContainer = $ContentRow/LeftContainer/TimeSpeedContainer
var _national_stats_container: GridContainer = null
var _stability_pill: PanelContainer = null
var _stability_icon_ctrl: Control = null
var _stability_value_label: Label = null
var _war_support_pill: PanelContainer = null
var _war_support_icon_ctrl: Control = null
var _war_support_value_label: Label = null
var _ascendancy_pill: PanelContainer = null
var _ascendancy_icon_ctrl: Control = null
var _ascendancy_value_label: Label = null
var _mandate_pill: PanelContainer = null
var _mandate_icon_ctrl: Control = null
var _mandate_value_label: Label = null
var _mandate_flash_label: Label = null
var _mandate_flash_left: float = 0.0
var _ascendancy_drawer: AscendancyDrawer = null
var _war_progress_bar: WarProgressBar = null
var _war_progress_mount_queued: bool = false
var _war_progress_add_pending: bool = false
var _scenario_national_stats_cache: Dictionary = {}
var _national_stats_last_tag: String = ""
var _national_stats_last_digest: String = ""
const ASC_MANDATE_PILL_SIZE := Vector2(78.0, 31.0)
const ASC_MANDATE_PILL_SIZE_COMPACT := Vector2(68.0, 31.0)

var _nav_overflow: MenuButton = null  # "More ▾" — secondary screens
var _speed_overflow: MenuButton = null  # collapses 2x/3x/4x on narrow widths
## View-only Units toggle (hotkey U). Syncs with MapRenderer.show_unit_counters.
var units_view_button: Button = null


func _ready() -> void:
	add_to_group("top_info_bar")
	add_to_group("eoa_ui_text_scale")
	add_to_group("eoa_ui_scale")
	RetrowaveTheme.install_tooltip_theme(get_tree())
	# PASS on root so empty bar chrome does not steal map pan; buttons still STOP.
	# ALWAYS so clicks work even if SceneTree is briefly paused during load.
	mouse_filter = Control.MOUSE_FILTER_PASS
	process_mode = Node.PROCESS_MODE_ALWAYS
	clip_contents = false
	# Stay above Map Mode (WorldMap UI layer 20), toast stack (layer 90),
	# and sibling HUD panels on UILayer 110 so Pause/1x–4x keep hit-testing.
	z_index = 250
	_apply_theme()
	_connect_buttons()
	_sync_pause_from_time_manager()
	_update_speed_buttons()
	_update_date_time()
	_update_resources()
	_update_direction()
	if date_time_label:
		date_time_label.visible = true
		date_time_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		date_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		date_time_label.add_theme_color_override("font_color", Color(0.95, 0.9, 0.6))
		date_time_label.add_theme_font_size_override("font_size", 13)
		_update_date_time()
	# Taller bar + safe top margin so Pause/Menu are not cut by window chrome / Godot game tab.
	# 72px fits the 2×2 national-meter grid (Stab/War stay T14 31px).
	custom_minimum_size.y = 72.0
	offset_bottom = 72.0
	offset_top = 0.0
	var cr := get_node_or_null("ContentRow") as Control
	if cr:
		cr.offset_left = 8.0
		cr.offset_right = -8.0
		cr.offset_top = 6.0
		cr.offset_bottom = -6.0
		cr.clip_contents = false
		cr.grow_horizontal = Control.GROW_DIRECTION_END
		cr.alignment = BoxContainer.ALIGNMENT_BEGIN
	if typeof(TimeManager) != TYPE_NIL:
		if not TimeManager.game_year_advanced.is_connected(_on_game_year_advanced):
			TimeManager.game_year_advanced.connect(_on_game_year_advanced)
		if not TimeManager.game_month_advanced.is_connected(_on_game_month_advanced):
			TimeManager.game_month_advanced.connect(_on_game_month_advanced)
		if not TimeManager.game_day_advanced.is_connected(_on_game_day_advanced):
			TimeManager.game_day_advanced.connect(_on_game_day_advanced)

	# Update direction on month for erosion/policy visibility.
	if typeof(TimeManager) != TYPE_NIL and not TimeManager.game_month_advanced.is_connected(_update_direction):
		TimeManager.game_month_advanced.connect(func(_y, _m): _update_direction())

	if typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_signal("load_completed"):
		if not SaveLoadManager.load_completed.is_connected(_on_save_load_completed):
			SaveLoadManager.load_completed.connect(_on_save_load_completed)
	if typeof(GameData) != TYPE_NIL:
		if GameData.has_signal("mandate_changed") and not GameData.mandate_changed.is_connected(_on_mandate_changed):
			GameData.mandate_changed.connect(_on_mandate_changed)
		if GameData.has_signal("ascendancy_changed") and not GameData.ascendancy_changed.is_connected(_on_ascendancy_changed):
			GameData.ascendancy_changed.connect(_on_ascendancy_changed)
	_sync_player_tag_from_leader_manager()

	# Wall-clock tick (not Timer + Engine.time_scale). Engine.time_scale=0 freezes Timers and
	# double-scales day advance when both Engine and TimeManager scale are applied.
	_last_sim_tick_msec = Time.get_ticks_msec()
	set_process(true)
	set_process_input(true)
	process_mode = Node.PROCESS_MODE_ALWAYS

	if get_viewport():
		get_viewport().size_changed.connect(_apply_responsive_layout)
	call_deferred("_apply_responsive_layout")
	# Start paused for F5 testing — unresponsive UI is usually sim/map load thrashing.
	call_deferred("_ensure_start_paused_for_playtest")


func get_bar_height() -> float:
	if size.y > 4.0:
		return size.y
	return custom_minimum_size.y


func host_map_search_chrome(search: Control) -> void:
	## Durable Search slot on the 52px strip (UILayer 110): in-flow on
	## RightContainer, immediately before Menu. Overlay TOP_RIGHT was first-
	## paint only — Play 48e4fe20: More+/Steel/Al reflow ate that space and
	## Search vanished while PIXEL still logged live=1.
	if search == null or not is_instance_valid(search):
		return
	clip_contents = false
	visible = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _right_container != null:
		_right_container.clip_contents = false
		_right_container.visible = true
		_right_container.mouse_filter = Control.MOUSE_FILTER_PASS
	var slot: Control = _right_container if _right_container != null else self
	var keep_focus := search.has_method("keep_click_focus") and bool(search.call("keep_click_focus"))
	if search.has_method("has_typable_focus") and bool(search.call("has_typable_focus")):
		keep_focus = true
	if search.get_parent() != slot and not keep_focus:
		var old_p: Node = search.get_parent()
		if old_p != null:
			old_p.remove_child(search)
		slot.add_child(search)
	search.z_index = 0
	search.z_as_relative = true
	search.mouse_filter = Control.MOUSE_FILTER_STOP
	search.visible = true
	search.modulate = Color(1, 1, 1, 1)
	search.process_mode = Node.PROCESS_MODE_ALWAYS
	search.clip_contents = false
	var search_w := _search_width_for_viewport()
	search.custom_minimum_size = Vector2(search_w, 32.0)
	if slot == _right_container:
		# Stay in the HBox flow. Absolute TOP_LEFT anchors painted Search over
		# Steel / Aluminum / Rubber at 1280 (Play MIXED 05bf7fb1).
		search.size_flags_horizontal = Control.SIZE_SHRINK_END
		search.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		# [Resources] [Search+Go] [Menu] — Search stays on the right through reflow.
		if not keep_focus:
			if _resources_container != null and _resources_container.get_parent() == _right_container:
				_right_container.move_child(_resources_container, 0)
				_right_container.move_child(search, 1)
			else:
				_right_container.move_child(search, 0)
			if _menu_container != null and _menu_container.get_parent() == _right_container:
				_right_container.move_child(_menu_container, _right_container.get_child_count() - 1)
	elif not keep_focus:
		move_child(search, get_child_count() - 1)
	if search.has_method("ensure_chrome_visible"):
		search.call("ensure_chrome_visible", search_w)


func _find_hosted_map_search() -> Control:
	var n: Node = get_node_or_null("ContentRow/RightContainer/MapProvinceSearch")
	if n is Control:
		return n as Control
	n = get_node_or_null("MapProvinceSearch")
	if n is Control:
		return n as Control
	if _right_container != null:
		n = _right_container.get_node_or_null("MapProvinceSearch")
		if n is Control:
			return n as Control
	for child in get_children():
		if str(child.name) == "MapProvinceSearch" and child is Control:
			return child as Control
	return null


func _keep_search_chrome_sticky() -> void:
	## Re-apply after More+/Steel/Al settle so Search is not first-paint only.
	var search: Control = _find_hosted_map_search()
	if search == null or not is_instance_valid(search):
		return
	host_map_search_chrome(search)


func _viewport_layout_width() -> float:
	if has_meta("eoa_layout_vp_w"):
		return float(get_meta("eoa_layout_vp_w"))
	var w := 1280.0
	if get_viewport() != null:
		w = get_viewport().get_visible_rect().size.x
	# The bar can be narrower than the project viewport (headless default is
	# 1680). Ignore the pre-layout size, which is a tiny placeholder.
	if size.x >= 800.0:
		w = minf(w, size.x)
	return w


func _search_width_for_viewport(vp_w: float = -1.0) -> float:
	var w := vp_w
	if w < 0.0:
		w = _viewport_layout_width()
	if is_equal_approx(_fitted_search_vp, w) and _fitted_search_width >= SEARCH_WIDTH_FLOOR:
		return _fitted_search_width
	if w < WIDTH_NARROW:
		return SEARCH_WIDTH_NARROW
	if w < WIDTH_COMPACT:
		return SEARCH_WIDTH_COMPACT
	return SEARCH_WIDTH_WIDE


func _protect_search_from_resource_overflow() -> void:
	## Keep every resource chip hoverable at 1280+. Shrink Search instead of
	## hiding Steel / Aluminum / Rubber (Play MIXED 05bf7fb1).
	var vp_w := _viewport_layout_width()
	if _resources_container != null:
		_resources_container.clip_contents = false
	if vp_w < WIDTH_SHOW_RESOURCES:
		return
	for lab in _resource_labels():
		lab.visible = true
		lab.clip_text = false
		lab.mouse_filter = Control.MOUSE_FILTER_STOP
	_apply_resource_icon_compact(vp_w < WIDTH_COMPACT)
	_apply_search_compact(vp_w < WIDTH_COMPACT)


func arm_play_clock_after_begin() -> void:
	## Living title Begin: keep start-paused until 4x / Space / pause-play, but
	## re-wire chrome so those clicks reach TimeManager on the softpipe path.
	_sim_tick_busy = false
	_sim_tick_busy_since_msec = 0
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	set_process_input(true)
	visible = true
	mouse_filter = Control.MOUSE_FILTER_PASS
	_connect_buttons()
	_update_speed_buttons()
	_update_date_time()


## Smoke-only past-+6 after hatch. Uses the real 4x owner (`_set_game_speed`)
## then TimeManager `advance_real_time` (same class as headless DayTick).
## Default OFF. Does NOT claim product 4x / clock / Begin / Esc PASS.
func apply_smoke_advance_past_plus6() -> Dictionary:
	var enabled := false
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("smoke_advance_past_plus6_enabled"):
		enabled = bool(TimeManager.smoke_advance_past_plus6_enabled())
	if not enabled:
		print("EOA_SMOKE_ADVANCE_PAST_PLUS6 who=topbar.apply_smoke_advance_past_plus6 skipped flag_off (NOT product clock PASS)")
		return {"ok": false, "reason": "flag_off", "smoke_only": true, "product_clock_pass": false}
	var already_armed := has_meta("eoa_smoke_advance_armed") and bool(get_meta("eoa_smoke_advance_armed"))
	if already_armed:
		var cached: Dictionary = {}
		if has_meta("eoa_smoke_advance_result") and get_meta("eoa_smoke_advance_result") is Dictionary:
			cached = get_meta("eoa_smoke_advance_result") as Dictionary
		if not cached.is_empty() and str(cached.get("reason", "")) != "chunked_pending":
			return cached
	else:
		set_meta("eoa_smoke_advance_armed", true)
		print("EOA_SMOKE_ADVANCE_PAST_PLUS6 who=topbar.apply_smoke_advance_past_plus6 smoke 4x owner (NOT product clock/Begin/Esc PASS)")
		arm_play_clock_after_begin()
		_set_game_speed(4)
	var out: Dictionary = {}
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("apply_smoke_advance_past_plus6"):
		out = TimeManager.call("apply_smoke_advance_past_plus6") as Dictionary
	_update_date_time()
	if str(out.get("reason", "")) != "chunked_pending":
		set_meta("eoa_smoke_advance_result", out)
	return out


func _ensure_start_paused_for_playtest() -> void:
	## Graphical F5: start paused so map/UI stay responsive while player looks around.
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return
	if OS.get_environment("EOA_RUN_SIM_CYCLES").strip_edges() == "1":
		return
	# Don't re-pause if the player already hit 1x/▶ (deferred interactive can race this).
	if has_meta("player_owns_clock") and bool(get_meta("player_owns_clock")):
		return
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("living_title_has_closed"):
		if bool(TimeManager.living_title_has_closed()):
			return
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("set_paused"):
		TimeManager.set_paused(true)
		is_paused = true
		# Keep Engine.time_scale at 1 so UI/input stay live; sim pause is TimeManager-only.
		Engine.time_scale = 1.0
		_last_sim_tick_msec = Time.get_ticks_msec()
		_update_speed_buttons()
		# Date tooltip was written before this deferred pause, so refresh it
		# or a paused start still says "Running at 1x".
		_update_date_time()
		print("TopInfoBar: start PAUSED (press 1x / Space / keys 1-4 to advance time).")


func _apply_responsive_layout() -> void:
	if not is_inside_tree():
		return
	var vp_w := _viewport_layout_width()
	var compact := vp_w < WIDTH_COMPACT
	var narrow := vp_w < WIDTH_NARROW
	var show_resources := vp_w >= WIDTH_SHOW_RESOURCES
	var show_all_speeds := vp_w >= WIDTH_SHOW_ALL_SPEEDS
	_fitted_search_width = -1.0
	_fitted_search_vp = -1.0
	_ensure_resource_chips()
	_restore_strip_button_styles()

	if _content_row:
		_content_row.offset_left = 8.0
		_content_row.offset_right = -8.0
		_content_row.offset_top = 6.0
		_content_row.offset_bottom = -6.0
		_content_row.add_theme_constant_override("separation", 2 if compact else (4 if narrow else 6))
		_content_row.clip_contents = false
		_content_row.alignment = BoxContainer.ALIGNMENT_BEGIN
		_content_row.grow_horizontal = Control.GROW_DIRECTION_END

	if _left_container:
		_left_container.add_theme_constant_override("separation", 2 if compact else 4)
		_left_container.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_left_container.clip_contents = false
		if date_time_label and date_time_label.get_parent() != _left_container:
			date_time_label.reparent(_left_container)
			_left_container.move_child(date_time_label, mini(1, _left_container.get_child_count() - 1))
	if _time_speed_container:
		_time_speed_container.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		_time_speed_container.clip_contents = false

	if _right_container:
		_right_container.add_theme_constant_override("separation", 2 if compact else 6)
		_right_container.size_flags_horizontal = Control.SIZE_SHRINK_END
		_right_container.clip_contents = false
		if _menu_container:
			_right_container.move_child(_menu_container, _right_container.get_child_count() - 1)

	# Time: always keep Pause + 1x visible; fold 2x–4x into Speed ▾ when narrow.
	_ensure_speed_overflow_menu()
	_apply_speed_layout(show_all_speeds, compact)

	# Nav: primary 5 always on bar; everything else always in More ▾ (testing + player UX).
	_ensure_nav_overflow_menu()
	_apply_primary_nav_layout(compact, narrow)

	if _resources_container:
		_resources_container.visible = show_resources
		_resources_container.add_theme_constant_override("separation", 2 if compact else 8)
		_resources_container.clip_contents = false
		_resources_container.size_flags_horizontal = Control.SIZE_SHRINK_END

	for lab in _resource_labels():
		lab.visible = show_resources
		var chip: Control = lab.get_parent() as Control
		if chip != null and str(chip.name).ends_with("Chip"):
			chip.visible = show_resources
	_apply_resource_icon_compact(compact)

	if date_time_label:
		date_time_label.visible = true
		date_time_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		date_time_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		date_time_label.add_theme_font_size_override("font_size", 12 if compact else 13)
		date_time_label.tooltip_text = GameDateDisplay.format_top_bar_tooltip()
		_fit_date_label()
	_apply_war_chip_layout(vp_w)
	_ensure_national_stats_pills()
	_apply_national_stats_layout(vp_w)
	_update_national_stats()
	_apply_units_compact_label(compact)
	_apply_search_compact(compact)

	if menu_button and is_instance_valid(menu_button):
		menu_button.text = "Menu" if not narrow else "M"
		menu_button.custom_minimum_size = Vector2(40 if narrow else 52, 26 if compact else 28)
		menu_button.clip_text = false
		menu_button.size_flags_horizontal = Control.SIZE_SHRINK_END
		menu_button.tooltip_text = "Command Center\nSave, load, settings, help, policies.\n[Esc] · [Ctrl+S] save · [Ctrl+L] load · [Ctrl+Shift+S] save list"

	# 2×2 Stab/War + Asc/Mand grid needs ~55px inside padding (T14 Stab/War stay 31 tall).
	custom_minimum_size.y = 72.0 if compact else 76.0
	offset_bottom = custom_minimum_size.y
	if compact:
		_shrink_clock_buttons()
		_tighten_date_padding()
		_shrink_nav_to(40.0, 26.0)
	_refresh_hotseat_visibility()
	_protect_search_from_resource_overflow()
	_keep_search_chrome_sticky()
	_fit_top_bar_to_viewport(vp_w)


func _ensure_speed_overflow_menu() -> void:
	if _speed_overflow != null and is_instance_valid(_speed_overflow):
		return
	if _time_speed_container == null:
		return
	_speed_overflow = MenuButton.new()
	_speed_overflow.name = "SpeedOverflowMenu"
	_speed_overflow.text = "Spd"
	_speed_overflow.tooltip_text = _speed_tooltip()
	_speed_overflow.custom_minimum_size = Vector2(40, 28)
	_time_speed_container.add_child(_speed_overflow)
	RetrowaveTheme.style_secondary_button(_speed_overflow)
	var pop: PopupMenu = _speed_overflow.get_popup()
	pop.clear()
	pop.add_item("2x", 2)
	pop.add_item("3x", 3)
	pop.add_item("4x", 4)
	pop.id_pressed.connect(_on_speed_overflow_pressed)


func _on_speed_overflow_pressed(id: int) -> void:
	if _overlay_holds_clock():
		return
	_set_game_speed(id)


func _apply_speed_layout(show_all: bool, compact: bool) -> void:
	var h := 28 if compact else 30
	if pause_button:
		pause_button.custom_minimum_size = Vector2(36, h)
		pause_button.text = "||" if not is_paused else ">"
		pause_button.tooltip_text = _pause_tooltip()
		pause_button.visible = true
	if speed1_button:
		speed1_button.custom_minimum_size = Vector2(32, h)
		speed1_button.visible = true
	for sb in [speed2_button, speed3_button, speed4_button]:
		if sb:
			sb.custom_minimum_size = Vector2(32, h)
			sb.visible = show_all
	if _speed_overflow:
		_speed_overflow.visible = not show_all
		_speed_overflow.custom_minimum_size = Vector2(40, h)


func _ensure_nav_overflow_menu() -> void:
	if _DadBuild.hide("more"):
		if _nav_overflow != null and is_instance_valid(_nav_overflow):
			_nav_overflow.visible = false
		return
	if _nav_overflow != null and is_instance_valid(_nav_overflow):
		return
	if _center_container == null:
		return
	_nav_overflow = MenuButton.new()
	_nav_overflow.name = "NavOverflowMenu"
	_nav_overflow.text = "More ▾"
	_nav_overflow.tooltip_text = "Trade · Space · Match · Orders · HH Agenda · Map\nSecondary screens."
	_nav_overflow.visible = true
	_nav_overflow.custom_minimum_size = Vector2(64, 28)
	_center_container.add_child(_nav_overflow)
	RetrowaveTheme.style_nav_button(_nav_overflow)
	var pop := _nav_overflow.get_popup()
	pop.clear()
	pop.add_item("Trade", 5)
	pop.add_item("Space", 7)
	pop.add_item("Matchmaking", 8)
	pop.add_item("Orders", 6)
	pop.add_item("HH Agenda", 9)
	pop.add_separator()
	pop.add_item("Map (current)", 10)
	pop.id_pressed.connect(_on_nav_overflow_pressed)


func _on_nav_overflow_pressed(id: int) -> void:
	match id:
		5: _on_trade_pressed()
		6: _on_orders_pressed()
		7: _on_space_pressed()
		8: _on_matchmaking_pressed()
		9: _on_hh_agenda_pressed()
		10: _on_map_pressed()


## Primary strip: Prod / Leaders / Tech / Dipl / Agents always visible (short labels + icons).
## Secondary always in More ▾ so Pause/Menu never get crushed off-screen.
func _apply_primary_nav_layout(compact: bool, narrow: bool) -> void:
	if _nav_overflow:
		if _DadBuild.hide("more"):
			_nav_overflow.visible = false
		else:
			_nav_overflow.visible = true
			_nav_overflow.text = "More"
			_nav_overflow.custom_minimum_size = Vector2(40 if compact else (52 if narrow else 64), 26 if compact else 28)
			if compact:
				_nav_overflow.icon = null
	var pairs: Array[Array] = [
		[production_button, "Production", "Prod", "production"],
		[leaders_button, "Leaders", "Lead", "leaders"],
		[technology_button, "Technology", "Tech", "technology"],
		[diplomacy_button, "Diplomacy", "Dipl", "diplomacy"],
		[agents_button, "Agents", "Agnt", "agents"],
	]
	var h := 26 if compact else 28
	var w := 40 if compact else (52 if narrow else 72)
	for row in pairs:
		var btn: Button = row[0] as Button
		if btn == null:
			continue
		btn.visible = true
		btn.text = str(row[2])  # always short — frees left/right for Pause + Menu
		btn.custom_minimum_size = Vector2(w, h)
		btn.tooltip_text = str(row[1])
		if compact:
			# Icons + 60px pads overflow 1280 after the Stab/War / resource bump.
			btn.icon = null
			btn.expand_icon = false
			btn.add_theme_constant_override("h_separation", 0)
			btn.add_theme_font_size_override("font_size", 11)
			_shrink_button_box(btn, w, h, 1.0)
		else:
			var tex: Texture2D = _HudIcons.hud_icon(str(row[3]), 32)
			if tex != null:
				_HudIcons.apply_button_icon(btn, tex, true)
	# Hide secondary flat buttons — reachable via More ▾
	if map_button:
		map_button.visible = false
	if trade_button:
		trade_button.visible = false
	if space_button:
		space_button.visible = false
	if matchmaking_button:
		matchmaking_button.visible = false
	var orders_btn := get_node_or_null("ContentRow/CenterContainer/OrdersButton") as Button
	if orders_btn:
		orders_btn.visible = false
	var hh_btn := get_node_or_null("ContentRow/CenterContainer/HHAgendaButton") as Button
	if hh_btn:
		hh_btn.visible = false


func _apply_hud_icons() -> void:
	## Attach retrowave HUD + resource icons (safe if assets missing).
	var nav: Array[Array] = [
		[production_button, "production"],
		[leaders_button, "leaders"],
		[technology_button, "technology"],
		[diplomacy_button, "diplomacy"],
		[agents_button, "agents"],
		[map_button, "map"],
		[trade_button, "trade"],
		[space_button, "space"],
	]
	for row in nav:
		var btn: Button = row[0] as Button
		if btn == null:
			continue
		_HudIcons.wire_icon_hover_states(btn, str(row[1]), 32)
	# Speed + pause icons
	if pause_button:
		_refresh_pause_icon()
	var speed_btns: Array[Array] = [
		[speed1_button, "speed1"],
		[speed2_button, "speed2"],
		[speed3_button, "speed3"],
		[speed4_button, "speed4"],
	]
	for row in speed_btns:
		var sbtn: Button = row[0] as Button
		if sbtn == null:
			continue
		var skey := str(row[1])
		var stex: Texture2D = _HudIcons.hud_icon(skey, 32)
		if stex != null:
			_HudIcons.apply_button_icon(sbtn, stex, true)
	# Resource chips
	var res_pairs: Array[Array] = [
		[steel_label, "steel"],
		[aluminum_label, "aluminum"],
		[energy_label, "coal"],
		[oil_label, "fuel"],
		[rubber_label, "rubber"],
	]
	for row in res_pairs:
		var lab: Label = row[0] as Label
		if lab == null:
			continue
		var rtex: Texture2D = _HudIcons.resource_icon(str(row[1]), RESOURCE_ICON_TEX_PX)
		if rtex != null:
			_HudIcons.decorate_label_with_icon(lab, rtex, RESOURCE_DECORATE_PX)


func _refresh_pause_icon() -> void:
	if pause_button == null:
		return
	var key := "play" if is_paused else "pause"
	_HudIcons.wire_icon_hover_states(pause_button, key, 32)
	# Keep a short glyph as fallback text when textures missing.
	if pause_button.icon == null:
		pause_button.text = ">" if is_paused else "||"
	else:
		pause_button.text = ""


func _refresh_hotseat_visibility() -> void:
	## Only show End Turn / banner when multi-slot hotseat is actually active.
	var multi := false
	if typeof(SessionPlayers) != TYPE_NIL:
		if SessionPlayers.has_method("get_player_count"):
			multi = int(SessionPlayers.get_player_count()) > 1
		elif "slots" in SessionPlayers and SessionPlayers.slots is Array:
			multi = (SessionPlayers.slots as Array).size() > 1
	var banner := get_node_or_null("HotseatTurnBanner") as Control
	if banner:
		banner.visible = multi
	var end_row := get_node_or_null("HotseatEndTurnRow") as Control
	if end_row:
		end_row.visible = multi


func _apply_theme() -> void:
	RetrowaveTheme.style_top_info_bar(self)
	RetrowaveTheme.style_info_bar_label(date_time_label, RetrowaveTheme.CYAN)
	for label in [steel_label, aluminum_label, oil_label, rubber_label, energy_label]:
		if label == null:
			continue
		RetrowaveTheme.style_info_bar_label(label, RetrowaveTheme.TEXT_DIM)
		if label != null:
			label.mouse_filter = Control.MOUSE_FILTER_STOP
	for btn in [
		production_button,
		leaders_button,
		technology_button,
		diplomacy_button,
		agents_button,
		map_button,
	]:
		RetrowaveTheme.style_nav_button(btn)

	# Quick Trade access button (lightweight addition)
	if trade_button == null:
		trade_button = Button.new()
		trade_button.text = "Trade"
		trade_button.custom_minimum_size = Vector2(70, 28)
		$ContentRow/CenterContainer.add_child(trade_button)
		RetrowaveTheme.style_nav_button(trade_button)
		# Place it after Diplomacy for logical grouping
		$ContentRow/CenterContainer.move_child(trade_button, diplomacy_button.get_index() + 1)
	# Space layer board (orbital compact ledger)
	if space_button == null:
		space_button = Button.new()
		space_button.text = "Space"
		space_button.custom_minimum_size = Vector2(70, 28)
		$ContentRow/CenterContainer.add_child(space_button)
		RetrowaveTheme.style_nav_button(space_button)
		$ContentRow/CenterContainer.move_child(space_button, trade_button.get_index() + 1)
	_apply_hud_icons()
	if matchmaking_button == null:
		matchmaking_button = Button.new()
		matchmaking_button.text = "Match"
		matchmaking_button.custom_minimum_size = Vector2(70, 28)
		$ContentRow/CenterContainer.add_child(matchmaking_button)
		RetrowaveTheme.style_nav_button(matchmaking_button)
		$ContentRow/CenterContainer.move_child(matchmaking_button, space_button.get_index() + 1)

	# Orders / HH Agenda exist as nodes for API/tests but stay hidden — open via More ▾.
	if get_node_or_null("ContentRow/CenterContainer/OrdersButton") == null:
		var orders_btn := Button.new()
		orders_btn.name = "OrdersButton"
		orders_btn.text = "Orders"
		orders_btn.visible = false
		orders_btn.tooltip_text = "Theater Command\nAdvanced orders for every front. Most first-session orders live on the unit card."
		$ContentRow/CenterContainer.add_child(orders_btn)
		orders_btn.pressed.connect(_on_orders_pressed)
	if get_node_or_null("ContentRow/CenterContainer/HHAgendaButton") == null:
		var hh_btn := Button.new()
		hh_btn.name = "HHAgendaButton"
		hh_btn.text = "HH Agenda"
		hh_btn.visible = false
		hh_btn.tooltip_text = "Hidden Hand agenda (also in More ▾)"
		$ContentRow/CenterContainer.add_child(hh_btn)
		hh_btn.pressed.connect(_on_hh_agenda_pressed)
	# Hotseat chrome only when multi-player session (not always-on second row).
	_ensure_hotseat_turn_banner()

	# Primary strip: Production / Leaders / Tech / Dipl / Agents.
	# More ▾: Trade, Space, Match, Orders, HH, Map.
	# Menu ☰: Save, Load, Settings, Help, Policies, Debug.
	direction_label = null

	if map_button:
		map_button.visible = false
		map_button.tooltip_text = "Map view (current). Also in More ▾"

	RetrowaveTheme.style_primary_button(production_button)
	RetrowaveTheme.style_primary_button(leaders_button)
	for btn in [save_button, load_button, settings_button, help_button, pause_button]:
		if btn:
			RetrowaveTheme.style_secondary_button(btn)

	_setup_compact_menu()
	_ensure_units_view_button()
	# Hide secondary flat buttons immediately (layout re-applied deferred).
	if trade_button:
		trade_button.visible = false
	if space_button:
		space_button.visible = false
	if matchmaking_button:
		matchmaking_button.visible = false

	# Debug overlay quick toggle. The player Menu hides it unless this is a
	# debug build and ProjectSettings eoa/dev_menu is on.
	var is_headless_ev := OS.get_environment("EOA_HEADLESS_EVIDENCE") == "1"
	if DebugOverlay.dev_menu_allowed() and debug_button == null and not is_headless_ev:
		# Pre-create the overlay (hidden) so hotkeys and other systems can find it immediately.
		# Use the static toggle/hide which now prefers adding under UILayer for proper screen-space behavior.
		# Deferred to avoid any early tree/window issues on Linux/X11.
		# Guard for headless 50T evidence runs (pre-existing "toggle" on GDScript error); skip precreate entirely under EOA_HEADLESS_EVIDENCE.
		call_deferred("_deferred_precreate_debug")


func _setup_compact_menu() -> void:
	# Replace flat menu buttons with a single MenuButton + PopupMenu to save horizontal space on the top bar.
	# This prevents left/right cutoff when the bar has many nav + resource buttons.
	# Actions are moved into the popup (like previous design).
	var menu_container := $ContentRow/RightContainer/MenuContainer
	if menu_container == null:
		return

	# Create or reuse MenuButton
	var mb: MenuButton = null
	if menu_button == null or not is_instance_valid(menu_button):
		mb = MenuButton.new()
		mb.name = "MenuButton"
		mb.text = "Menu"
		mb.custom_minimum_size = Vector2(70, 28)
		mb.clip_text = false
		menu_container.add_child(mb)
		menu_button = mb
	else:
		mb = menu_button

	var popup := mb.get_popup()
	popup.clear()

	# Add items for the actions. We connect via id_pressed for simplicity.
	popup.add_item("Save", 0)
	popup.add_item("Load", 1)
	popup.add_separator()
	popup.add_item("Settings", 2)
	popup.add_item("Help", 3)
	popup.add_separator()
	popup.add_item("Policies / Direction (Dir)", 6)  # consolidated per spec to keep core 6 overhead clean
	popup.add_item("Map (current view)", 7)
	popup.add_item("Notification Log", 8)
	popup.add_separator()
	popup.add_item("Exit to Desktop", 5)
	var is_headless_ev := OS.get_environment("EOA_HEADLESS_EVIDENCE") == "1"
	if DebugOverlay.dev_menu_allowed() and not is_headless_ev:
		popup.add_separator()
		popup.add_item("Debug (F10)", 4)

	if not popup.id_pressed.is_connected(_on_menu_item_pressed):
		popup.id_pressed.connect(_on_menu_item_pressed)

	# Hide the old flat buttons to free space (they are still there in scene for now)
	for btn in [save_button, load_button, settings_button, help_button]:
		if btn and is_instance_valid(btn):
			btn.visible = false

	# If debug button was added flat, hide it too (DBG action is in menu)
	if debug_button and is_instance_valid(debug_button):
		debug_button.visible = false

	RetrowaveTheme.style_secondary_button(mb)


func _on_menu_item_pressed(id: int) -> void:
	match id:
		0: _on_save_pressed()
		1: _on_load_pressed()
		2: _on_settings_pressed()
		3: _on_help_pressed()
		5:
			get_tree().quit()
		4:
			var is_headless_ev2 := OS.get_environment("EOA_HEADLESS_EVIDENCE") == "1"
			if DebugOverlay.dev_menu_allowed() and not is_headless_ev2:
				call_deferred("_deferred_debug_toggle")
		6:
			# Consolidated Policies/Dir access (keeps primary overhead to exact 6: Prod/Leaders/Tech/Dip/Agents/Map)
			_toggle_root_popup(
				"PolicyLawScreen",
				"res://scenes/ui/PolicyLawScreen.tscn",
				func(view: Node) -> void:
					if view.has_method("set_player_tag"):
						view.call_deferred("set_player_tag", player_country_tag)
			)
			print("TopInfoBar: Policies/Dir via Menu (core overhead clean).")
		7:
			_on_map_pressed()
		8:
			if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("toggle_notification_log"):
				LeaderEventUI.toggle_notification_log()

func _toggle_signal_graph_safe() -> void:
	if _DadBuild.hide("signal_graph"):
		return
	var script = load("res://scripts/debug/SignalGraphHarness.gd")
	if script == null:
		return
	if script.has_method("toggle"):
		script.toggle()
		return
	var tree := get_tree()
	if tree == null:
		return
	var existing = tree.root.get_node_or_null("SignalGraphHarness")
	if existing != null and existing.has_method("toggle_window"):
		existing.toggle_window()
		return
	var inst = script.new()
	inst.name = "SignalGraphHarness"
	tree.root.add_child(inst)
	if inst.has_method("toggle_window"):
		inst.toggle_window()


func _deferred_signal_graph_toggle() -> void:
	var is_headless_ev := OS.get_environment("EOA_HEADLESS_EVIDENCE") == "1"
	if is_headless_ev:
		return
	_toggle_signal_graph_safe()


func _deferred_debug_toggle() -> void:
	var is_headless_ev := OS.get_environment("EOA_HEADLESS_EVIDENCE") == "1"
	if is_headless_ev:
		return  # skip entirely for headless evidence runs to avoid GDScript 'toggle' errors on base script
	if typeof(DebugOverlay) != TYPE_NIL:
		DebugOverlay.toggle()
	else:
		var root := get_tree().root if get_tree() else null
		var dbg := root.get_node_or_null("DebugOverlay") if root else null
		if dbg and dbg.has_method("toggle"):
			dbg.toggle()

func _deferred_precreate_debug() -> void:
	## NEVER call DebugOverlay.toggle() here — that opens a 520x680 STOP panel and
	## steals top-bar / map clicks until hide races complete (F5 "buttons dead").
	var is_headless_ev := OS.get_environment("EOA_HEADLESS_EVIDENCE") == "1"
	if is_headless_ev:
		return
	# Static precreate (never toggle/show — that steals map/UI input).
	if typeof(DebugOverlay) != TYPE_NIL:
		DebugOverlay.precreate_hidden()


func _ensure_units_view_button() -> void:
	if units_view_button != null and is_instance_valid(units_view_button):
		return
	if _time_speed_container == null:
		return
	var btn := Button.new()
	btn.name = "BtnUnitsView"
	btn.text = "Units"
	btn.toggle_mode = true
	btn.button_pressed = true
	btn.tooltip_text = "Show or hide unit counters. View only — does not change orders or the sim.\n[U]"
	btn.custom_minimum_size = Vector2(64, 28)
	btn.focus_mode = Control.FOCUS_NONE
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_time_speed_container.add_child(btn)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(btn)
	btn.toggled.connect(_on_units_view_toggled)
	units_view_button = btn
	sync_units_view_button(true)


func sync_units_view_button(shown: bool) -> void:
	if units_view_button == null or not is_instance_valid(units_view_button):
		return
	units_view_button.set_pressed_no_signal(shown)
	units_view_button.tooltip_text = (
		"Hide unit counters. View only — does not change orders or the sim.\n[U]"
		if shown
		else "Show unit counters. View only — does not change orders or the sim.\n[U]"
	)
	var compact := false
	if get_viewport() != null:
		compact = get_viewport().get_visible_rect().size.x < WIDTH_COMPACT
	_apply_units_compact_label(compact)


func _on_units_view_toggled(pressed: bool) -> void:
	var mr: Node = get_tree().get_first_node_in_group("map_renderer") if get_tree() else null
	if mr == null and get_tree() != null and get_tree().current_scene != null:
		mr = get_tree().current_scene.find_child("MapRenderer", true, false)
	if mr != null and mr.has_method("set_unit_counters_visible"):
		mr.call("set_unit_counters_visible", pressed)
		# View-only hide must also drop a stuck unit card / selection so Esc is
		# not the only way out (M1 RC v2: Units toggle left selection latched).
		if not pressed and mr.has_method("_hide_unit_card_keep_map_focus"):
			mr.call("_hide_unit_card_keep_map_focus")
		if "show_unit_counters" in mr:
			sync_units_view_button(bool(mr.get("show_unit_counters")))
		return
	sync_units_view_button(pressed)


func _connect_buttons() -> void:
	_wire_speed_button(pause_button, -1)
	_wire_speed_button(speed1_button, 1)
	_wire_speed_button(speed2_button, 2)
	_wire_speed_button(speed3_button, 3)
	_wire_speed_button(speed4_button, 4)
	# Nav / menu — connect once only (was wrongly re-connected on every speed press → stacked Tech opens → stack overflow).
	_connect_once(production_button, _on_production_pressed)
	_connect_once(leaders_button, _on_leaders_pressed)
	_connect_once(technology_button, _on_technology_pressed)
	_connect_once(diplomacy_button, _on_diplomacy_pressed)
	_connect_once(agents_button, _on_agents_pressed)
	_connect_once(map_button, _on_map_pressed)
	_connect_once(trade_button, _on_trade_pressed)
	_connect_once(space_button, _on_space_pressed)
	_connect_once(matchmaking_button, _on_matchmaking_pressed)
	if save_button:
		save_button.tooltip_text = "Save list · Command Center slots\n[Ctrl+Shift+S] · [Ctrl+S] quicksave"
	if load_button:
		load_button.tooltip_text = "Load from Command Center slots\n[Ctrl+Shift+S] · [Ctrl+L] quickload"
	_connect_once(save_button, _on_menu_pressed)
	_connect_once(load_button, _on_menu_pressed)
	_connect_once(settings_button, _on_settings_pressed)
	_connect_once(help_button, _on_help_pressed)


func _connect_once(btn: Button, handler: Callable) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.disabled = false
	# Press-on-down: leftover map-pan / Begin-release swallow cannot eat button-up
	# (same class as Search Go / 1x–4x). Prod defaulted to RELEASE so the live
	# click never fired `_on_production_pressed`.
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	if not btn.pressed.is_connected(handler):
		btn.pressed.connect(handler)


## Ensure speed/pause buttons always receive clicks (process always + stop filter + named handler).
func _wire_speed_button(btn: Button, speed_or_pause: int) -> void:
	if btn == null or not is_instance_valid(btn):
		push_warning("TopInfoBar: missing speed/pause button (speed_or_pause=%d)" % speed_or_pause)
		return
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.disabled = false
	# FOCUS_NONE: clicking Pause/1x–4x must not steal WASD from the map.
	btn.focus_mode = Control.FOCUS_NONE
	# Press-on-down: leftover map-pan / pick-block cannot eat button-up (Search Go).
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.set_meta("eoa_speed", speed_or_pause)
	# Disconnect stale connections then attach one clean handler.
	for c in btn.pressed.get_connections():
		var callable: Callable = c.get("callable", Callable())
		if callable.is_valid():
			btn.pressed.disconnect(callable)
	if speed_or_pause < 0:
		btn.pressed.connect(_on_pause_pressed)
	else:
		btn.pressed.connect(_on_speed_button_pressed.bind(btn))


func _on_speed_button_pressed(btn: Button) -> void:
	var sp := 1
	if btn != null and btn.has_meta("eoa_speed"):
		sp = int(btn.get_meta("eoa_speed"))
	_set_game_speed(sp)


func _process(_delta: float) -> void:
	# Clock first, leftover refill last. Skip refill when this frame rolled.
	# SupplyManager must not predict the tick — that sample goes stale after MapRenderer.
	_tick_mandate_flash(_delta)
	_step_live_clock()
	_refill_supply_after_clock()


func _step_live_clock() -> void:
	# Wall-clock 1 Hz tick — independent of Engine.time_scale so pause/unpause never freezes the bar.
	var now := Time.get_ticks_msec()
	# Busy watchdog: if a day handler hung or never cleared, free the clock (was stuck at Feb 28).
	if _sim_tick_busy and _sim_tick_busy_since_msec > 0 and now - _sim_tick_busy_since_msec > SIM_TICK_BUSY_WATCHDOG_MS:
		push_warning(
			"TopInfoBar: sim tick busy >%dms — clearing so calendar can advance (was freezing around month ends)."
			% SIM_TICK_BUSY_WATCHDOG_MS
		)
		_sim_tick_busy = false
		_sim_tick_busy_since_msec = 0
	# Player owns clock: never let TimeManager stay paused while UI shows running (re-pause race).
	# Overlays (Paused CC / VICTORY / DEFEAT) own the clock — do not fight them.
	if (
		not is_paused
		and not _overlay_holds_clock()
		and has_meta("player_owns_clock")
		and bool(get_meta("player_owns_clock"))
		and typeof(TimeManager) != TYPE_NIL
		and TimeManager.is_paused()
	):
		TimeManager.set_paused(false)
		TimeManager.set_time_scale(float(current_speed))
	if (
		not is_paused
		and not _overlay_holds_clock()
		and has_meta("player_owns_clock")
		and bool(get_meta("player_owns_clock"))
		and _clock_unpause_msec > 0
		and now - _clock_unpause_msec >= LIVE_CLOCK_00_WATCHDOG_MS
		and typeof(TimeManager) != TYPE_NIL
		and int(TimeManager.current_hour) == 0
		and int(TimeManager.total_days_elapsed) == 0
	):
		# Live softpipe: first hour never left 00:00 (busy latch / lost deferred tick).
		_sim_tick_busy = false
		_sim_tick_busy_since_msec = 0
		if TimeManager.has_method("set_paused"):
			TimeManager.set_paused(false)
		_on_tick()
		_clock_unpause_msec = 0
		_last_sim_tick_msec = Time.get_ticks_msec()
		return
	if is_paused or _sim_tick_busy or _overlay_holds_clock():
		return
	if _last_sim_tick_msec <= 0:
		_last_sim_tick_msec = now
		return
	if now - _last_sim_tick_msec < SIM_TICK_INTERVAL_MS:
		return
	_on_tick()
	# Stamp AFTER work so a multi-second day advance cannot chain into a storm (UI stays dead).
	_last_sim_tick_msec = Time.get_ticks_msec()


func _refill_supply_after_clock() -> void:
	# FIX #10: leftover refill after this frame's clock decision. Skip when
	# `_on_tick` rolled the day (SupplyManager roll mark). No call_deferred.
	var sm: Node = get_node_or_null("/root/SupplyManager")
	if sm == null:
		return
	if sm.has_method("note_clock_order"):
		sm.call("note_clock_order", "tib_clock")
	var rolled: bool = false
	if sm.has_method("is_day_roll_plan_deferred"):
		rolled = bool(sm.call("is_day_roll_plan_deferred"))
	if not rolled and typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("day_rolled_this_frame"):
		rolled = bool(TimeManager.call("day_rolled_this_frame"))
	if rolled:
		if sm.has_method("note_clock_order"):
			sm.call("note_clock_order", "tib_skip_refill")
		return
	if sm.has_method("refill_after_clock"):
		sm.call("refill_after_clock")


func _on_tick() -> void:
	if is_paused or _sim_tick_busy or _overlay_holds_clock():
		return
	_sim_tick_busy = true
	_sim_tick_busy_since_msec = Time.get_ticks_msec()
	var date_before := ""
	if typeof(TimeManager) != TYPE_NIL:
		# Ensure TM is running before we try to step (re-pause races used to freeze at Feb 28).
		if TimeManager.is_paused() and has_meta("player_owns_clock") and bool(get_meta("player_owns_clock")):
			TimeManager.set_paused(false)
			TimeManager.set_time_scale(float(current_speed))
		var d0: Dictionary = TimeManager.get_current_date()
		date_before = str(d0.get("date_string", ""))
		# 1 wall-sec → time_scale game hours (1× = hour-by-hour, not day-by-day).
		# current_speed already mirrored into TimeManager.time_scale via _set_game_speed.
		TimeManager.advance_real_time(1.0)
		var d1: Dictionary = TimeManager.get_current_date()
		var date_after := str(d1.get("date_string", ""))
		# Do NOT force a full day when only the hour changed — that was making 1× jump day-by-day.
		_update_date_time()
		if date_after != date_before and int(d1.get("day", 0)) == 1 and int(d1.get("hour", 0)) == 0:
			print("TopInfoBar: calendar month rolled → %s" % date_after)
	else:
		_update_date_time()

	_update_resources()
	_update_direction()
	_sim_tick_busy = false
	_sim_tick_busy_since_msec = 0

func _update_direction() -> void:
	# Trajectory chip removed from top bar (Menu → Policies) to prevent right-edge clipping.
	pass


func _is_live_escape_event(event: InputEvent) -> bool:
	# Live DisplayServer: keycode, physical_keycode, or ui_cancel (Play d18cbae).
	if event is InputEventAction:
		var act: InputEventAction = event
		return bool(act.pressed) and str(act.action) == "ui_cancel"
	if event is InputEventKey:
		var key: InputEventKey = event
		if not key.pressed or key.echo:
			return false
		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
			return true
		if key.key_label == KEY_ESCAPE:
			return true
		if int(key.unicode) == 27:
			return true
	if event != null and event.is_action_pressed("ui_cancel"):
		return true
	return false


func _gui_text_field_has_focus() -> bool:
	# SEARCH-HOTKEY-1: any focused LineEdit/TextEdit owns typing, including an
	# empty Search field. Do not fire pause / speed / menu bindings through it.
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var fo: Control = vp.gui_get_focus_owner()
	return fo is LineEdit or fo is TextEdit or fo is CodeEdit


func _search_line_owns_typed_keys() -> bool:
	return _gui_text_field_has_focus()


func _guide_owns_escape() -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var guide: Node = tree.root.get_node_or_null("FirstSessionGuide")
	if guide == null or not is_instance_valid(guide):
		return false
	if guide.has_method("is_holding_escape"):
		return bool(guide.call("is_holding_escape"))
	return false


func _input(event: InputEvent) -> void:
	# Live F5: Search LineEdit focus makes Space/_unhandled_input a no-op.
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if _gui_text_field_has_focus():
		return
	var key: InputEventKey = event
	# When FirstSessionGuide has gated MapRenderer `_input`, Esc still has to
	# clear a stuck unit card / selection (M1 RC v2 lockup). Do not steal Esc
	# from a visible tutorial prompt or live history briefing.
	if _is_live_escape_event(event) or key.keycode == KEY_ESCAPE:
		var mr_esc: Node = get_tree().get_first_node_in_group("map_renderer") if get_tree() else null
		if mr_esc != null and not mr_esc.is_processing_input() and mr_esc.has_method("_handle_escape_key") and not _guide_owns_escape():
			mr_esc.call("_handle_escape_key")
			get_viewport().set_input_as_handled()
			return
	if key.keycode == KEY_SPACE or key.keycode == KEY_PERIOD:
		if _overlay_holds_clock():
			get_viewport().set_input_as_handled()
			return
		_on_pause_pressed()
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	# ui_cancel is sometimes an action, not a key (Play: Esc did nothing).
	if _is_live_escape_event(event) and not (event is InputEventKey):
		_route_unhandled_escape()
		return
	if not (event is InputEventKey and event.pressed and not event.echo):
		return
	if _gui_text_field_has_focus():
		return
	# Space / > : toggle pause (fallback if 1x click is blocked by an overlay)
	if event.keycode == KEY_SPACE or event.keycode == KEY_PERIOD:
		if _overlay_holds_clock():
			get_viewport().set_input_as_handled()
			return
		_on_pause_pressed()
		get_viewport().set_input_as_handled()
		return
	# 1–4 number keys set speed and unpause
	if event.keycode == KEY_1 or event.keycode == KEY_KP_1:
		if not _overlay_holds_clock():
			_set_game_speed(1)
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_2 or event.keycode == KEY_KP_2:
		if not _overlay_holds_clock():
			_set_game_speed(2)
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_3 or event.keycode == KEY_KP_3:
		if not _overlay_holds_clock():
			_set_game_speed(3)
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_4 or event.keycode == KEY_KP_4:
		if not _overlay_holds_clock():
			_set_game_speed(4)
		get_viewport().set_input_as_handled()
		return
	# Global debug hotkey — opens the dedicated Debug Overlay
	if event.keycode == KEY_F10 or (event.ctrl_pressed and event.shift_pressed and event.keycode == KEY_R):
		var is_headless_ev3 := OS.get_environment("EOA_HEADLESS_EVIDENCE") == "1"
		if not is_headless_ev3 and DebugOverlay.dev_menu_allowed():
			call_deferred("_deferred_debug_toggle")
		get_viewport().set_input_as_handled()
		return
	if event.keycode == KEY_F11:
		if _DadBuild.hide("signal_graph"):
			get_viewport().set_input_as_handled()
			return
		var is_headless_ev4 := OS.get_environment("EOA_HEADLESS_EVIDENCE") == "1"
		if not is_headless_ev4:
			call_deferred("_deferred_signal_graph_toggle")
		else:
			_toggle_signal_graph_safe()
		get_viewport().set_input_as_handled()
		return
	# EOA_HOTKEY_CTRL_S — save/load no longer collide with F5/F9 mapmodes
	if event.ctrl_pressed and event.shift_pressed and event.keycode == KEY_S:
		_show_save_manager_popup()
		get_viewport().set_input_as_handled()
		return
	if event.ctrl_pressed and not event.shift_pressed and event.keycode == KEY_S:
		if typeof(SaveLoadManager) != TYPE_NIL:
			var ok := false
			var abs_p := ""
			if SaveLoadManager.has_method("save_game_detailed"):
				var res: Dictionary = SaveLoadManager.save_game_detailed("quicksave")
				ok = bool(res.get("ok", false))
				abs_p = str(res.get("absolute_path", res.get("path", "")))
			elif SaveLoadManager.has_method("quicksave"):
				ok = bool(SaveLoadManager.quicksave())
			print("Ctrl+S QuickSave triggered ok=%s path=%s" % [str(ok), abs_p])
			# SaveLoadManager.save_game_detailed already toasts success. Extra
			# success toasts here painted a duplicate notice. Live list refresh
			# is save_list_changed (S1/S2/S3), not a MainMenu-only lookup.
			if not ok and typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
				LeaderEventUI.show_toast("Quicksave FAILED — see console", 3.5)
		get_viewport().set_input_as_handled()
		return
	if event.ctrl_pressed and not event.shift_pressed and event.keycode == KEY_L:
		if typeof(SaveLoadManager) != TYPE_NIL:
			SaveLoadManager.quickload()
			resync_speed_from_time_manager()
			_update_date_time()
			_update_resources()
			print("Ctrl+L QuickLoad triggered")
		get_viewport().set_input_as_handled()
		return
	if _is_live_escape_event(event):
		_route_unhandled_escape()


func _route_unhandled_escape() -> void:
	# Backup: MapRenderer `_input` owns the Esc stack (dismiss then idle CC).
	# Do not queue_free MainMenu here — `_on_menu_pressed` toggles Command Center.
	print(
		"EOA_LIVE_ESC who=TopInfoBar._unhandled_input title_up=%s process_mode=%s"
		% [str(_living_title_boot_is_up()), str(process_mode)]
	)
	var mr := get_tree().get_first_node_in_group("map_renderer") if get_tree() else null
	if mr == null and get_tree() and get_tree().current_scene:
		mr = get_tree().current_scene.find_child("MapRenderer", true, false)
	if mr != null and mr.has_method("_handle_escape_key"):
		mr.call("_handle_escape_key")
		get_viewport().set_input_as_handled()
		return
	if mr != null and mr.has_method("_dismiss_map_overlays_esc") and bool(mr.call("_dismiss_map_overlays_esc")):
		get_viewport().set_input_as_handled()
		return
	_on_menu_pressed()
	get_viewport().set_input_as_handled()


func _briefing_holds_clock() -> bool:
	# The opening history briefing pauses the clock. Space that begins the
	# campaign is still delivered to this bar afterwards, and Space is passed
	# through by the briefing, so a toggle here unpaused the clock while the
	# 1 Jan modal stayed open. Hold the clock until the briefing closes.
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var guide: Node = tree.root.get_node_or_null("FirstSessionGuide")
	if guide == null or not is_instance_valid(guide):
		return false
	if guide.has_method("_briefing_is_holding_map"):
		return bool(guide.call("_briefing_is_holding_map"))
	return false


func _overlay_holds_clock() -> bool:
	if _briefing_holds_clock():
		return true
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("overlay_holds_clock"):
		if bool(TimeManager.overlay_holds_clock()):
			return true
	var tree := get_tree()
	if tree == null:
		return false
	for group_name in ["campaign_ink_end_screen", "campaign_end_screen", "continuation_picker", "away_overlay"]:
		for n in tree.get_nodes_in_group(group_name):
			if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
				continue
			if str(n.name).ends_with("_dying"):
				continue
			if n is CanvasLayer and not (n as CanvasLayer).visible:
				continue
			if n is CanvasItem and not (n as CanvasItem).visible:
				continue
			return true
	var menu := tree.root.get_node_or_null("MainMenu") if tree.root != null else null
	if menu != null and is_instance_valid(menu) and not menu.is_queued_for_deletion():
		if str(menu.get("layer")) != "" or menu is CanvasLayer:
			var title := menu.find_child("CommandCenterTitle", true, false)
			if title != null and str(title.text) == "Paused":
				return true
	return false


func _set_game_speed(speed: int) -> void:
	if _overlay_holds_clock():
		return
	current_speed = clampi(speed, 1, 4)
	is_paused = false
	# Player took clock control — TestRunner must not re-pause on deferred interactive passes.
	set_meta("player_owns_clock", true)
	# Clear any stuck busy from a prior hung day so 1x always restarts the clock.
	_sim_tick_busy = false
	_sim_tick_busy_since_msec = 0
	# Speed is TimeManager.time_scale only — never Engine.time_scale (freezes Timers/UI at 0; double-scales days).
	Engine.time_scale = 1.0
	_sync_time_manager_controls()
	_update_speed_buttons()
	_update_date_time()
	# Defer first day so this click returns immediately (hover/scroll stay live).
	# Immediate advance_days() was freezing the main thread for multiple seconds.
	_last_sim_tick_msec = 0  # force next _process to fire soon
	_clock_unpause_msec = Time.get_ticks_msec()
	call_deferred("_deferred_first_day_step")
	print("TopInfoBar: SPEED %dx (unpaused) — clock running" % current_speed)


func _deferred_first_day_step() -> void:
	if is_paused or _sim_tick_busy:
		return
	_on_tick()
	_last_sim_tick_msec = Time.get_ticks_msec()


func _update_speed_buttons() -> void:
	var buttons := [speed1_button, speed2_button, speed3_button, speed4_button]
	for i in buttons.size():
		if buttons[i]:
			RetrowaveTheme.style_speed_button(buttons[i], not is_paused and (i + 1) == current_speed)
			# Dim inactive speeds; keep icon visibility high on active.
			buttons[i].modulate = Color.WHITE if (not is_paused and (i + 1) == current_speed) else Color(0.75, 0.8, 0.9, 0.9)
			buttons[i].tooltip_text = _speed_tooltip()
	if pause_button:
		_refresh_pause_icon()
		pause_button.tooltip_text = _pause_tooltip()
		if is_paused:
			pause_button.modulate = RetrowaveTheme.MAGENTA
		else:
			pause_button.modulate = Color.WHITE
	if _speed_overflow and is_instance_valid(_speed_overflow):
		_speed_overflow.text = "%dx" % current_speed if not is_paused else "Spd"
		_speed_overflow.tooltip_text = _speed_tooltip()


## Public clock API (TUTORIAL-1 / AUTOSAVE-1). Same path as Space. No-op if
## already paused or an overlay holds the clock.
## GDScript cannot declare both `var is_paused` and `func is_paused()`.
## TimeManager (fenced) and existing tests read `bar.get("is_paused")`, so the
## property stays the public read API. AUTOSAVE-1 can add the method when it
## migrates those readers. The guide uses get("is_paused") / pause().
func pause() -> void:
	if is_paused:
		return
	if _overlay_holds_clock():
		return
	_on_pause_pressed()


func _on_pause_pressed() -> void:
	if _overlay_holds_clock():
		return
	is_paused = not is_paused
	set_meta("player_owns_clock", true)
	Engine.time_scale = 1.0
	_sync_time_manager_controls()
	_update_speed_buttons()
	_update_date_time()
	if not is_paused:
		_last_sim_tick_msec = 0
		_clock_unpause_msec = Time.get_ticks_msec()
		call_deferred("_deferred_first_day_step")
	print("TopInfoBar: %s (speed %dx)" % ["PAUSED" if is_paused else "RESUMED", current_speed])


func _on_game_year_advanced(_year: int) -> void:
	_update_date_time()


func _on_game_month_advanced(_year: int, _month: int) -> void:
	_update_date_time()
	_update_resources()
	_update_national_stats(true)


func _on_game_day_advanced(_year: int, _month: int, _day: int) -> void:
	_update_date_time()
	_update_national_stats(true)


func _sync_pause_from_time_manager() -> void:
	if typeof(TimeManager) == TYPE_NIL:
		return
	is_paused = TimeManager.is_paused()


## Load restores time_scale into TimeManager. The bar must re-read it.
## Do not call _set_game_speed: that unpauses and steps a day.
func resync_speed_from_time_manager() -> void:
	if typeof(TimeManager) == TYPE_NIL:
		return
	var spd := int(round(float(TimeManager.time_scale)))
	current_speed = clampi(spd, 1, 4)
	is_paused = TimeManager.is_paused()
	_update_speed_buttons()


func _sync_time_manager_controls() -> void:
	if typeof(TimeManager) == TYPE_NIL:
		return
	TimeManager.set_paused(is_paused)
	# time_scale is game-days-per-real-second; pause is a separate flag (do not pass 0 — TM clamps to 0.1).
	TimeManager.set_time_scale(float(current_speed))

## Auto-pause/resume helper for main menu (priority 1).
## Pauses the game (and TimeManager) when menu opens, resumes on close.
## Non-intrusive: preserves previous speed/pause state where possible.
func _pause_for_menu(pause: bool) -> void:
	if typeof(TimeManager) == TYPE_NIL:
		Engine.time_scale = 1.0
		return

	if pause:
		# Store previous state if not already paused by menu
		if not has_meta("was_paused_before_menu"):
			set_meta("was_paused_before_menu", is_paused)
			set_meta("speed_before_menu", current_speed)
		is_paused = true
		Engine.time_scale = 1.0
		TimeManager.set_paused(true)
		TimeManager.set_time_scale(float(current_speed))
	else:
		# Restore previous state
		var was_paused = get_meta("was_paused_before_menu", false)
		var prev_speed = get_meta("speed_before_menu", 1)
		is_paused = was_paused
		current_speed = prev_speed
		Engine.time_scale = 1.0
		TimeManager.set_paused(is_paused)
		TimeManager.set_time_scale(float(current_speed))
		if not is_paused:
			_last_sim_tick_msec = Time.get_ticks_msec()
		# Clean meta
		remove_meta("was_paused_before_menu")
		remove_meta("speed_before_menu")

	_update_speed_buttons()
	_update_date_time()


func _update_date_time() -> void:
	var vp_w := _viewport_layout_width()
	var compact := vp_w < WIDTH_COMPACT
	if compact:
		var date: Dictionary = GameDateDisplay.get_current_date_dict()
		date_time_label.text = GameDateDisplay.format_calendar_date(
			int(date.get("year", 1936)),
			int(date.get("month", 1)),
			int(date.get("day", 1)),
			true,
		)
	else:
		date_time_label.text = GameDateDisplay.format_top_bar_line(true)
	date_time_label.tooltip_text = GameDateDisplay.format_top_bar_tooltip()
	_fit_date_label()
	if pause_button:
		pause_button.tooltip_text = _pause_tooltip()
	if is_paused:
		date_time_label.modulate = RetrowaveTheme.MAGENTA
	else:
		date_time_label.modulate = Color.WHITE
	_refresh_open_date_tooltip()
	refresh_campaign_war_readout()


func _refresh_open_date_tooltip() -> void:
	if date_time_label == null or get_viewport() == null:
		return
	var mouse := get_viewport().get_mouse_position()
	if not date_time_label.get_global_rect().has_point(mouse):
		return
	RetrowaveTheme.refresh_open_tooltip_text(get_tree(), date_time_label.tooltip_text)


func _pause_tooltip() -> String:
	var title := "Resume" if is_paused else "Pause"
	return "%s\nThe UI stays live while paused.\n[Space] [.]" % title


func _speed_tooltip() -> String:
	return "Speed [1] [2] [3] [4]"


func _fit_date_label() -> void:
	if date_time_label == null:
		return
	date_time_label.clip_text = false
	date_time_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	date_time_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	date_time_label.mouse_filter = Control.MOUSE_FILTER_STOP
	var font := date_time_label.get_theme_font("font")
	var fsize := date_time_label.get_theme_font_size("font_size")
	if fsize <= 0:
		fsize = 13
	var text := date_time_label.text
	var probe := text
	if not probe.contains("(+"):
		probe = text + " (+4d)"
	var w := float(text.length()) * float(fsize) * 0.6
	if font != null:
		w = font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
		w = maxf(w, font.get_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x)
	var pad := 2.0 if _viewport_layout_width() < WIDTH_COMPACT else 10.0
	date_time_label.custom_minimum_size = Vector2(w + pad, 26.0 if pad < 5.0 else 28.0)


func refresh_campaign_war_readout() -> void:
	var lbl := find_child("CampaignWarReadout", true, false) as Label
	if lbl == null:
		lbl = Label.new()
		lbl.name = "CampaignWarReadout"
		lbl.mouse_filter = Control.MOUSE_FILTER_STOP
		lbl.clip_text = true
		lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		lbl.add_theme_font_size_override("font_size", 12)
		lbl.add_theme_color_override("font_color", Color(0.95, 0.75, 0.45))
		var host := get_node_or_null("ContentRow")
		if host == null:
			add_child(lbl)
		else:
			host.add_child(lbl)
			if _left_container != null:
				var idx := _left_container.get_index() + 1
				host.move_child(lbl, mini(idx, host.get_child_count() - 1))
	var line := ""
	if typeof(WarStateDomain) != TYPE_NIL:
		line = WarStateDomain.player_enemies_line()
	lbl.text = _compact_war_chip_text(line)
	lbl.tooltip_text = _war_chip_tooltip(line)
	## At 1280 the in-row chip shoved Menu off-screen. Compact widths fold the
	## enemy names into the War Progress strip below the bar.
	var compact := _viewport_layout_width() < WIDTH_COMPACT
	lbl.visible = not line.is_empty() and not compact
	_apply_war_chip_layout(_viewport_layout_width())


func _compact_war_chip_text(line: String) -> String:
	var raw := line.strip_edges()
	if raw.is_empty():
		return ""
	var names := raw
	if names.begins_with("At war:"):
		names = names.substr(7).strip_edges()
	var parts: PackedStringArray = names.split(", ", false)
	if parts.is_empty():
		return raw
	if _viewport_layout_width() < WIDTH_COMPACT:
		return "⚔"
	if parts.size() == 1:
		return "At war: %s" % parts[0]
	return "At war: %s +%d" % [parts[0], parts.size() - 1]


func _war_chip_tooltip(line: String) -> String:
	var raw := line.strip_edges()
	if raw.is_empty():
		return ""
	var names := raw
	if names.begins_with("At war:"):
		names = names.substr(7).strip_edges()
	var parts: PackedStringArray = names.split(", ", false)
	if parts.is_empty():
		return raw
	return "At war with:\n" + "\n".join(parts)



class _StatPillGlyph extends Control:
	var kind: String = "shield"
	var glyph_color: Color = Color("#F5C451")

	func _init(p_kind: String) -> void:
		kind = p_kind
		custom_minimum_size = TopInfoBar.STAB_WAR_GLYPH_SIZE
		size_flags_vertical = Control.SIZE_SHRINK_CENTER
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func set_glyph_color(col: Color) -> void:
		if glyph_color != col:
			glyph_color = col
			queue_redraw()

	func _draw() -> void:
		if kind == "shield":
			var pts := PackedVector2Array([
				Vector2(6.5, 1.2),
				Vector2(11.8, 3.3),
				Vector2(10.9, 9.0),
				Vector2(6.5, 13.0),
				Vector2(2.1, 9.0),
				Vector2(1.2, 3.3),
			])
			draw_colored_polygon(pts, glyph_color)
			var inner := PackedVector2Array([
				Vector2(6.5, 3.1),
				Vector2(9.8, 4.5),
				Vector2(9.1, 8.3),
				Vector2(6.5, 10.9),
				Vector2(3.9, 8.3),
				Vector2(3.2, 4.5),
			])
			draw_colored_polygon(inner, Color("#131B2A"))
			draw_line(Vector2(6.5, 3.3), Vector2(6.5, 10.6), glyph_color, 1.4, true)
		elif kind == "star":
			var star := PackedVector2Array([
				Vector2(6.5, 0.8),
				Vector2(8.0, 4.6),
				Vector2(12.2, 4.8),
				Vector2(8.9, 7.4),
				Vector2(10.2, 12.2),
				Vector2(6.5, 9.6),
				Vector2(2.8, 12.2),
				Vector2(4.1, 7.4),
				Vector2(0.8, 4.8),
				Vector2(5.0, 4.6),
			])
			draw_colored_polygon(star, glyph_color)
		elif kind == "seal":
			draw_arc(Vector2(6.5, 7.0), 5.4, 0.0, TAU, 18, glyph_color, 1.4, true)
			draw_circle(Vector2(6.5, 7.0), 2.2, glyph_color)
		else:
			var outer := PackedVector2Array([
				Vector2(6.5, 0.9),
				Vector2(10.4, 5.7),
				Vector2(11.3, 9.7),
				Vector2(8.7, 13.0),
				Vector2(4.3, 13.0),
				Vector2(1.7, 9.7),
				Vector2(2.8, 5.4),
			])
			draw_colored_polygon(outer, glyph_color)
			var core := PackedVector2Array([
				Vector2(6.5, 5.3),
				Vector2(8.5, 8.7),
				Vector2(7.6, 11.6),
				Vector2(5.4, 11.6),
				Vector2(4.5, 8.7),
			])
			draw_colored_polygon(core, Color("#131B2A"))


func _load_scenario_national_stats_cache() -> void:
	if not _scenario_national_stats_cache.is_empty():
		return
	var path := "res://data/scenarios/world_accurate.json"
	if not FileAccess.file_exists(path):
		return
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var countries: Variant = (parsed as Dictionary).get("countries", [])
	if not (countries is Array):
		return
	for entry in countries:
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var tag := str(d.get("tag", "")).strip_edges().to_upper()
		if tag.is_empty():
			continue
		_scenario_national_stats_cache[tag] = {
			"stability": float(d.get("stability", 65.0)),
			"war_support": float(d.get("war_support", 50.0)),
		}


func _make_national_stat_pill(pill_name: String, glyph_kind: String, prefix_text: String, val_label_name: String) -> Dictionary:
	var pill := PanelContainer.new()
	pill.name = pill_name
	pill.custom_minimum_size = STAB_WAR_PILL_SIZE
	pill.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	pill.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pill.mouse_filter = Control.MOUSE_FILTER_STOP
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#131B2A")
	sb.border_color = Color("#2B3B54")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 7.0
	sb.content_margin_right = 7.0
	sb.content_margin_top = 3.0
	sb.content_margin_bottom = 3.0
	pill.add_theme_stylebox_override("panel", sb)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 4)
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pill.add_child(hbox)

	var glyph := _StatPillGlyph.new(glyph_kind)
	hbox.add_child(glyph)

	var prefix := Label.new()
	prefix.name = "PrefixLabel"
	prefix.text = prefix_text
	prefix.add_theme_font_size_override("font_size", STAB_WAR_FONT_SIZE)
	prefix.add_theme_color_override("font_color", Color("#94A3B8"))
	prefix.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(prefix)

	var val := Label.new()
	val.name = val_label_name
	val.text = "--%"
	val.add_theme_font_size_override("font_size", STAB_WAR_FONT_SIZE)
	val.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hbox.add_child(val)

	return {"pill": pill, "glyph": glyph, "val": val}


func _ensure_national_stats_pills() -> void:
	if _content_row == null:
		return
	if _national_stats_container != null and is_instance_valid(_national_stats_container):
		return
	var box := GridContainer.new()
	box.name = "NationalStatsContainer"
	box.columns = 2
	box.add_theme_constant_override("h_separation", 6)
	box.add_theme_constant_override("v_separation", 2)
	box.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.clip_contents = false
	_content_row.add_child(box)
	var left_idx := _left_container.get_index() if _left_container != null else 0
	_content_row.move_child(box, mini(left_idx + 1, _content_row.get_child_count() - 1))
	_national_stats_container = box

	var stab_parts := _make_national_stat_pill("StabilityPill", "shield", "Stab", "StabilityValueLabel")
	_stability_pill = stab_parts["pill"] as PanelContainer
	_stability_icon_ctrl = stab_parts["glyph"] as Control
	_stability_value_label = stab_parts["val"] as Label
	box.add_child(_stability_pill)

	var war_parts := _make_national_stat_pill("WarSupportPill", "flame", "War", "WarSupportValueLabel")
	_war_support_pill = war_parts["pill"] as PanelContainer
	_war_support_icon_ctrl = war_parts["glyph"] as Control
	_war_support_value_label = war_parts["val"] as Label
	box.add_child(_war_support_pill)

	var asc_parts := _make_national_stat_pill("AscendancyPill", "star", "Asc", "AscendancyValueLabel")
	_ascendancy_pill = asc_parts["pill"] as PanelContainer
	_ascendancy_icon_ctrl = asc_parts["glyph"] as Control
	_ascendancy_value_label = asc_parts["val"] as Label
	_ascendancy_pill.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	if not _ascendancy_pill.gui_input.is_connected(_on_ascendancy_pill_gui):
		_ascendancy_pill.gui_input.connect(_on_ascendancy_pill_gui)
	box.add_child(_ascendancy_pill)

	var man_parts := _make_national_stat_pill("MandatePill", "seal", "Mand", "MandateValueLabel")
	_mandate_pill = man_parts["pill"] as PanelContainer
	_mandate_icon_ctrl = man_parts["glyph"] as Control
	_mandate_value_label = man_parts["val"] as Label
	box.add_child(_mandate_pill)
	_ensure_mandate_flash_label()


func _apply_national_stats_layout(vp_w: float) -> void:
	if _national_stats_container == null or not is_instance_valid(_national_stats_container):
		return
	var show_pills := vp_w >= WIDTH_NARROW
	_national_stats_container.visible = show_pills
	var compact := vp_w < WIDTH_COMPACT
	_national_stats_container.add_theme_constant_override("h_separation", 2 if compact else 6)
	_national_stats_container.add_theme_constant_override("v_separation", 2)
	var min_w := STAB_WAR_PILL_SIZE_COMPACT.x if compact else STAB_WAR_PILL_SIZE.x
	if _stability_pill != null and is_instance_valid(_stability_pill):
		_stability_pill.custom_minimum_size = Vector2(min_w, STAB_WAR_PILL_SIZE.y)
	if _war_support_pill != null and is_instance_valid(_war_support_pill):
		_war_support_pill.custom_minimum_size = Vector2(min_w, STAB_WAR_PILL_SIZE.y)
	var am_h := 22.0
	if _ascendancy_pill != null and is_instance_valid(_ascendancy_pill):
		_ascendancy_pill.custom_minimum_size = Vector2(min_w, am_h)
	if _mandate_pill != null and is_instance_valid(_mandate_pill):
		_mandate_pill.custom_minimum_size = Vector2(min_w, am_h)
	_national_stats_container.custom_minimum_size = Vector2(
		min_w * 2.0 + (2.0 if compact else 6.0),
		STAB_WAR_PILL_SIZE.y + 2.0 + am_h
	)
	_apply_meter_fonts()


func _stability_color_for_value(pct: float) -> Color:
	if pct >= 70.0:
		return Color("#5CE0A8")
	if pct >= 40.0:
		return Color("#F5C451")
	return Color("#F26B6B")


func _war_support_color_for_value(pct: float) -> Color:
	if pct >= 60.0:
		return Color("#F59E42")
	if pct >= 30.0:
		return Color("#7CC4FA")
	return Color("#94A3B8")


func _update_national_stats(force: bool = false) -> void:
	_ensure_national_stats_pills()
	if _stability_value_label == null or _war_support_value_label == null:
		return
	var tag := _sync_player_tag_from_leader_manager()
	var snap := NationalMetersDomain.snapshot(tag)
	var stab_m: Dictionary = snap.get("stability", {}) as Dictionary
	var war_m: Dictionary = snap.get("war_support", {}) as Dictionary
	var asc_m: Dictionary = snap.get("ascendancy", {}) as Dictionary
	var man_m: Dictionary = snap.get("mandate", {}) as Dictionary
	var digest := "%s|%s|%s|%s|%s" % [
		tag,
		str(stab_m.get("display", "")),
		str(war_m.get("display", "")),
		str(asc_m.get("display", "")),
		str(man_m.get("display", "")),
	]
	if not force and digest == _national_stats_last_digest and not _national_stats_last_digest.is_empty():
		_refresh_war_progress(tag)
		return
	_national_stats_last_tag = tag
	_national_stats_last_digest = digest

	var stab_i := int(stab_m.get("value", 65))
	var stab_col := _stability_color_for_value(float(stab_i))
	_stability_value_label.text = str(stab_m.get("display", "%d%%" % stab_i))
	_stability_value_label.add_theme_color_override("font_color", stab_col)
	if _stability_icon_ctrl != null and _stability_icon_ctrl.has_method("set_glyph_color"):
		_stability_icon_ctrl.call("set_glyph_color", stab_col)
	if _stability_pill != null:
		_stability_pill.tooltip_text = str(stab_m.get("tooltip", ""))

	var war_i := int(war_m.get("value", 50))
	var war_col := _war_support_color_for_value(float(war_i))
	_war_support_value_label.text = str(war_m.get("display", "%d%%" % war_i))
	_war_support_value_label.add_theme_color_override("font_color", war_col)
	if _war_support_icon_ctrl != null and _war_support_icon_ctrl.has_method("set_glyph_color"):
		_war_support_icon_ctrl.call("set_glyph_color", war_col)
	if _war_support_pill != null:
		_war_support_pill.tooltip_text = str(war_m.get("tooltip", ""))

	if _ascendancy_value_label != null:
		var asc_i := int(asc_m.get("value", 50))
		var asc_col := Color("#F5C451")
		if asc_i >= 70:
			asc_col = Color("#5CE0A8")
		elif asc_i < 35:
			asc_col = Color("#F26B6B")
		_ascendancy_value_label.text = str(asc_m.get("display", str(asc_i)))
		_ascendancy_value_label.add_theme_color_override("font_color", asc_col)
		if _ascendancy_icon_ctrl != null and _ascendancy_icon_ctrl.has_method("set_glyph_color"):
			_ascendancy_icon_ctrl.call("set_glyph_color", asc_col)
		if _ascendancy_pill != null:
			_ascendancy_pill.tooltip_text = str(asc_m.get("tooltip", "")) + "\nClick to open the Ascendancy drawer."
	if _mandate_value_label != null:
		var man_i := int(man_m.get("value", 50))
		var man_col := Color("#7CC4FA")
		if man_i >= 80:
			man_col = Color("#5CE0A8")
		elif man_i < 20:
			man_col = Color("#F26B6B")
		_mandate_value_label.text = str(man_m.get("display", str(man_i)))
		_mandate_value_label.add_theme_color_override("font_color", man_col)
		if _mandate_icon_ctrl != null and _mandate_icon_ctrl.has_method("set_glyph_color"):
			_mandate_icon_ctrl.call("set_glyph_color", man_col)
		if _mandate_pill != null:
			_mandate_pill.tooltip_text = str(man_m.get("tooltip", ""))
	_apply_meter_fonts()
	_refresh_war_progress(tag)
	if _ascendancy_drawer != null and is_instance_valid(_ascendancy_drawer) and _ascendancy_drawer.visible:
		_ascendancy_drawer.refresh(tag)


func get_national_stats_summary() -> Dictionary:
	return {
		"tag": _national_stats_last_tag,
		"stability_text": _stability_value_label.text if _stability_value_label != null else "",
		"war_support_text": _war_support_value_label.text if _war_support_value_label != null else "",
		"ascendancy_text": _ascendancy_value_label.text if _ascendancy_value_label != null else "",
		"mandate_text": _mandate_value_label.text if _mandate_value_label != null else "",
		"visible": _national_stats_container.visible if _national_stats_container != null else false,
		"drawer_open": _ascendancy_drawer != null and is_instance_valid(_ascendancy_drawer) and _ascendancy_drawer.visible,
		"war_progress_visible": _war_progress_bar != null and is_instance_valid(_war_progress_bar) and _war_progress_bar.visible,
		"war_progress_mounted": _war_progress_is_mounted(),
	}


func on_ui_text_scale_changed(_scale: float) -> void:
	_apply_meter_fonts()
	_update_national_stats(true)
	if _ascendancy_drawer != null and is_instance_valid(_ascendancy_drawer) and _ascendancy_drawer.has_method("on_ui_text_scale_changed"):
		_ascendancy_drawer.on_ui_text_scale_changed(_scale)
	if _war_progress_bar != null and is_instance_valid(_war_progress_bar) and _war_progress_bar.has_method("on_ui_text_scale_changed"):
		_war_progress_bar.on_ui_text_scale_changed(_scale)


func on_ui_scale_changed(_factor: float) -> void:
	_apply_responsive_layout()
	_place_meter_overlays()


func toggle_ascendancy_drawer() -> void:
	_ensure_ascendancy_drawer()
	if _ascendancy_drawer == null:
		return
	_ascendancy_drawer.toggle_for(_sync_player_tag_from_leader_manager(), _ascendancy_pill)
	_place_meter_overlays()


func flash_mandate_delta(delta: int) -> void:
	_ensure_mandate_flash_label()
	if _mandate_flash_label == null:
		return
	_mandate_flash_label.text = NationalMetersDomain.format_delta(delta)
	_mandate_flash_label.add_theme_color_override(
		"font_color", Color("#5CE0A8") if delta >= 0 else Color("#F26B6B")
	)
	_mandate_flash_label.visible = true
	_mandate_flash_label.modulate = Color(1, 1, 1, 1)
	_mandate_flash_left = MANDATE_FLASH_HOLD_SEC + MANDATE_FLASH_FADE_SEC


func _on_ascendancy_pill_gui(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			toggle_ascendancy_drawer()
			accept_event()


func _on_mandate_changed(tag: String, delta: int, _new_value: int, _source: String) -> void:
	var player := _sync_player_tag_from_leader_manager()
	if tag.strip_edges().to_upper() != player:
		return
	_update_national_stats(true)
	if delta != 0:
		flash_mandate_delta(delta)


func _on_ascendancy_changed(tag: String, _delta: int, _new_value: int, _source: String) -> void:
	var player := _sync_player_tag_from_leader_manager()
	if tag.strip_edges().to_upper() != player:
		return
	_update_national_stats(true)


func _apply_meter_fonts() -> void:
	## Stab/War stay T14 13px. Asc/Mand follow UiTextScale readability.
	var stab_size := STAB_WAR_FONT_SIZE
	var am_size := STAB_WAR_FONT_SIZE
	if typeof(UiTextScale) != TYPE_NIL:
		am_size = UiTextScale.px(11)
	if _stability_value_label != null:
		_stability_value_label.add_theme_font_size_override("font_size", stab_size)
	if _war_support_value_label != null:
		_war_support_value_label.add_theme_font_size_override("font_size", stab_size)
	if _ascendancy_value_label != null:
		_ascendancy_value_label.add_theme_font_size_override("font_size", am_size)
	if _mandate_value_label != null:
		_mandate_value_label.add_theme_font_size_override("font_size", am_size)
	for pill in [_stability_pill, _war_support_pill]:
		if pill == null:
			continue
		var prefix := pill.find_child("PrefixLabel", true, false) as Label
		if prefix != null:
			prefix.add_theme_font_size_override("font_size", stab_size)
	for pill2 in [_ascendancy_pill, _mandate_pill]:
		if pill2 == null:
			continue
		var prefix2 := pill2.find_child("PrefixLabel", true, false) as Label
		if prefix2 != null:
			prefix2.add_theme_font_size_override("font_size", am_size)
	if _mandate_flash_label != null:
		var flash_px := 13
		if typeof(UiTextScale) != TYPE_NIL:
			flash_px = maxi(13, UiTextScale.px(13))
		_mandate_flash_label.add_theme_font_size_override("font_size", flash_px)


func _ensure_mandate_flash_label() -> void:
	if _mandate_flash_label != null and is_instance_valid(_mandate_flash_label):
		return
	if _mandate_pill == null:
		return
	var lab := Label.new()
	lab.name = "MandateDeltaFlash"
	lab.visible = false
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lab.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	lab.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	lab.add_theme_color_override("font_outline_color", Color(0.05, 0.08, 0.14, 0.92))
	lab.add_theme_constant_override("outline_size", 4)
	_mandate_pill.clip_contents = false
	var hbox := _mandate_pill.get_child(0) if _mandate_pill.get_child_count() > 0 else null
	if hbox is HBoxContainer:
		(hbox as HBoxContainer).add_child(lab)
	else:
		_mandate_pill.add_child(lab)
	_mandate_flash_label = lab


func _tick_mandate_flash(delta: float) -> void:
	if _mandate_flash_left <= 0.0 or _mandate_flash_label == null:
		return
	_mandate_flash_left = maxf(0.0, _mandate_flash_left - delta)
	var a := 1.0
	if _mandate_flash_left <= MANDATE_FLASH_FADE_SEC:
		a = clampf(_mandate_flash_left / MANDATE_FLASH_FADE_SEC, 0.0, 1.0)
	_mandate_flash_label.modulate = Color(1, 1, 1, a)
	if _mandate_flash_left <= 0.0:
		_mandate_flash_label.visible = false


func _ensure_ascendancy_drawer() -> void:
	if _ascendancy_drawer != null and is_instance_valid(_ascendancy_drawer):
		return
	var host := get_parent()
	if host == null:
		host = self
	var existing := host.get_node_or_null("AscendancyDrawer") as AscendancyDrawer
	if existing != null:
		_ascendancy_drawer = existing
		return
	var drawer := AscendancyDrawer.new()
	host.add_child(drawer)
	_ascendancy_drawer = drawer


func _war_progress_is_mounted() -> bool:
	return (
		_war_progress_bar != null
		and is_instance_valid(_war_progress_bar)
		and _war_progress_bar.get_parent() != null
	)


func _war_progress_host() -> Node:
	var host := get_parent()
	if host != null:
		return host
	return self


func _ensure_war_progress_bar() -> void:
	## Live boot: parent may still be setting up children, so add_child() can
	## fail with "Parent node is busy". Never treat an orphan as mounted.
	if _war_progress_is_mounted() or _war_progress_add_pending:
		return
	var host := _war_progress_host()
	if host != null:
		var existing := host.get_node_or_null("WarProgressBar") as WarProgressBar
		if existing != null:
			_war_progress_bar = existing
			return
	if _war_progress_bar == null or not is_instance_valid(_war_progress_bar):
		var bar := WarProgressBar.new()
		bar.name = "WarProgressBar"
		_war_progress_bar = bar
	_queue_mount_war_progress()


func _queue_mount_war_progress() -> void:
	if _war_progress_mount_queued:
		return
	_war_progress_mount_queued = true
	call_deferred("_deferred_mount_war_progress")


func _deferred_mount_war_progress() -> void:
	_war_progress_mount_queued = false
	if _war_progress_bar == null or not is_instance_valid(_war_progress_bar):
		return
	if _war_progress_bar.get_parent() != null:
		_war_progress_add_pending = false
		return
	if _war_progress_add_pending:
		return
	var host := _war_progress_host()
	if host == null or not is_inside_tree():
		_queue_mount_war_progress()
		return
	_war_progress_add_pending = true
	host.call_deferred("add_child", _war_progress_bar)
	call_deferred("_after_war_progress_mounted")


func _after_war_progress_mounted() -> void:
	if _war_progress_bar == null or not is_instance_valid(_war_progress_bar):
		_war_progress_add_pending = false
		return
	if _war_progress_bar.get_parent() == null:
		## Parent was still busy; retry next idle frame.
		_war_progress_add_pending = false
		_queue_mount_war_progress()
		return
	_war_progress_add_pending = false
	var tag := _sync_player_tag_from_leader_manager()
	_war_progress_bar.refresh(tag)
	_place_meter_overlays()


func _refresh_war_progress(tag: String) -> void:
	_ensure_war_progress_bar()
	if not _war_progress_is_mounted():
		return
	_war_progress_bar.refresh(tag)
	_place_meter_overlays()


func _place_meter_overlays() -> void:
	var avoid: Array[Rect2] = []
	var tree := get_tree()
	if tree != null:
		for nm in ["PlayNextHookChip", "FirstSessionTipStrip", "InfoPanel", "MarchSelectHint"]:
			var n := tree.root.find_child(nm, true, false) as Control
			if n != null and n.is_visible_in_tree():
				avoid.append(n.get_global_rect())
	if _ascendancy_drawer != null and is_instance_valid(_ascendancy_drawer) and _ascendancy_drawer.visible:
		_ascendancy_drawer._place_under_anchor(_ascendancy_pill, avoid)
		avoid.append(_ascendancy_drawer.get_global_rect())
	if _war_progress_is_mounted():
		_war_progress_bar.place_below_top_bar(self, avoid)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		if _ascendancy_drawer != null and is_instance_valid(_ascendancy_drawer):
			_ascendancy_drawer.queue_free()
		if _war_progress_bar != null and is_instance_valid(_war_progress_bar):
			_war_progress_bar.queue_free()


func _apply_war_chip_layout(vp_w: float) -> void:
	var lbl := find_child("CampaignWarReadout", true, false) as Label
	if lbl == null:
		return
	var compact := vp_w < WIDTH_COMPACT
	var max_w := WAR_CHIP_MAX_COMPACT if compact else WAR_CHIP_MAX_WIDE
	lbl.clip_text = true
	lbl.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	if lbl.visible and not str(lbl.text).is_empty():
		lbl.custom_minimum_size = Vector2(max_w, 26.0)
	else:
		lbl.custom_minimum_size = Vector2(0.0, 0.0)


func _apply_search_compact(_compact: bool) -> void:
	_apply_search_width(_search_width_for_viewport())


func _apply_resource_icon_compact(compact: bool) -> void:
	_ensure_resource_chips()
	var fsize := RESOURCE_FONT_COMPACT if compact else RESOURCE_FONT_WIDE
	for lab in _resource_labels():
		lab.add_theme_font_size_override("font_size", fsize)
		lab.clip_text = false
		lab.mouse_filter = Control.MOUSE_FILTER_STOP
		lab.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		var parent: Node = lab.get_parent()
		if parent == null:
			continue
		var icon := parent.get_node_or_null("Icon_%s" % lab.name) as TextureRect
		if icon != null:
			icon.visible = true
			icon.custom_minimum_size = Vector2(RESOURCE_ICON_PX, RESOURCE_ICON_PX)
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _apply_units_compact_label(compact: bool) -> void:
	if units_view_button == null or not is_instance_valid(units_view_button):
		return
	if compact:
		units_view_button.text = "U"
		units_view_button.custom_minimum_size = Vector2(32, 26)
	else:
		var shown := true
		if units_view_button.toggle_mode:
			shown = units_view_button.button_pressed
		units_view_button.text = "Units" if shown else "Units off"
		units_view_button.custom_minimum_size = Vector2(64, 28)


func _comma_int(n: int) -> String:
	var sign := ""
	if n < 0:
		sign = "-"
		n = -n
	var s := str(n)
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3, 3) + out
		s = s.substr(0, s.length() - 3)
	return sign + s + out


func _fmt_rate(v: float) -> String:
	var n := v
	if absf(n) < 0.05:
		n = 0.0
	if absf(n) >= 10.0 or is_equal_approx(n, roundf(n)):
		return "%d" % int(round(n))
	return "%.1f" % n


func _fmt_signed_rate(v: float) -> String:
	if typeof(ProductionWave2Chrome) != TYPE_NIL:
		return ProductionWave2Chrome.format_signed_flow(v)
	var n := v
	if absf(n) < 0.05:
		n = 0.0
	if n >= 0.0:
		return "+%.1f" % n
	return "%.1f" % n


## Per-day harvest income. -1 when the cache is empty or the keys are absent.
## Does not subtract consumption.
func _income_per_day(keys: PackedStringArray) -> float:
	if typeof(ProductionManager) == TYPE_NIL or ProductionManager == null:
		return -1.0
	if not ProductionManager.has_method("get_last_daily_harvest_report"):
		return -1.0
	var report: Dictionary = ProductionManager.get_last_daily_harvest_report()
	if report.is_empty():
		return -1.0
	var days := float(report.get("days", 0.0))
	if days <= 0.0:
		return -1.0
	var added_v: Variant = report.get("total_added", {})
	if not (added_v is Dictionary):
		return -1.0
	var added: Dictionary = added_v
	var total := 0.0
	var any := false
	for k in keys:
		if added.has(k):
			any = true
			total += float(added[k])
	if not any:
		return -1.0
	return total / days


func _resource_tooltip(title: String, amount: float, body: String, keys: PackedStringArray, hotkey: String = "") -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append("%s · stockpile %s" % [title, _comma_int(int(round(amount)))])
	lines.append(body)
	var flow := _resource_flow_for_keys(keys)
	var prod := float(flow.get("produced", _income_per_day(keys)))
	var cons := float(flow.get("consumed", -1.0))
	var net := float(flow.get("net", prod))
	if prod >= 0.0:
		lines.append("Produced: %s/day" % _fmt_rate(prod))
	if cons >= 0.0:
		lines.append("Consumed: %s/day" % _fmt_rate(cons))
		lines.append("Net: %s/day" % _fmt_signed_rate(net))
	elif prod >= 0.0:
		lines.append("+%s/day" % _fmt_rate(prod))
	if not hotkey.is_empty():
		lines.append(hotkey)
	return "\n".join(lines)


func _resource_flow_for_keys(keys: PackedStringArray) -> Dictionary:
	var out := {"produced": -1.0, "consumed": -1.0, "net": 0.0}
	if typeof(ProductionManager) == TYPE_NIL or ProductionManager == null:
		return out
	if not ProductionManager.has_method("get_raw_material_flow"):
		out["produced"] = _income_per_day(keys)
		return out
	var tag := player_country_tag.strip_edges().to_upper()
	if tag.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		tag = str(LeaderManager.get_player_country_tag())
	var rows: Array = ProductionManager.get_raw_material_flow(tag)
	var produced := 0.0
	var consumed := 0.0
	var any := false
	for row_v in rows:
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v
		var rid := str(row.get("id", "")).to_lower()
		for k in keys:
			if rid == str(k).to_lower():
				any = true
				produced += float(row.get("daily_production", 0.0))
				consumed += float(row.get("daily_consumption", 0.0))
	if not any:
		out["produced"] = _income_per_day(keys)
		return out
	out["produced"] = produced
	out["consumed"] = consumed
	out["net"] = produced - consumed
	return out


func _resource_labels() -> Array[Label]:
	var out: Array[Label] = []
	for lab in [steel_label, aluminum_label, energy_label, rubber_label, oil_label]:
		if lab != null and is_instance_valid(lab):
			out.append(lab)
	return out


func _ensure_energy_label() -> void:
	if energy_label != null and is_instance_valid(energy_label):
		return
	if _resources_container == null:
		return
	var existing := find_child("EnergyLabel", true, false) as Label
	if existing != null:
		energy_label = existing
		return
	var lab := Label.new()
	lab.name = "EnergyLabel"
	lab.mouse_filter = Control.MOUSE_FILTER_STOP
	lab.clip_text = false
	lab.text = "0"
	_resources_container.add_child(lab)
	energy_label = lab
	RetrowaveTheme.style_info_bar_label(lab, RetrowaveTheme.TEXT_DIM)


func _chip_name_for(lab: Label) -> String:
	match str(lab.name):
		"SteelLabel":
			return "SteelChip"
		"AluminumLabel":
			return "AluminumChip"
		"EnergyLabel":
			return "EnergyChip"
		"RubberLabel":
			return "RubberChip"
		"OilLabel":
			return "FuelChip"
		_:
			return "ResChip_%s" % lab.name


func _wrap_resource_chip(lab: Label) -> void:
	if lab == null or _resources_container == null:
		return
	var chip_name := _chip_name_for(lab)
	var parent := lab.get_parent()
	if parent != null and str(parent.name) == chip_name and parent is Control:
		var existing := parent as Control
		existing.mouse_filter = Control.MOUSE_FILTER_STOP
		existing.clip_contents = false
		existing.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		return
	var chip := HBoxContainer.new()
	chip.name = chip_name
	chip.mouse_filter = Control.MOUSE_FILTER_STOP
	chip.clip_contents = false
	chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	chip.add_theme_constant_override("separation", 2)
	if parent == _resources_container:
		var idx := lab.get_index()
		_resources_container.add_child(chip)
		_resources_container.move_child(chip, idx)
		lab.reparent(chip)
	elif parent != null:
		parent.add_child(chip)
		lab.reparent(chip)
	else:
		_resources_container.add_child(chip)
		chip.add_child(lab)
	lab.mouse_filter = Control.MOUSE_FILTER_STOP
	lab.clip_text = false
	lab.size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func _reparent_loose_resource_icons() -> void:
	if _resources_container == null:
		return
	var loose: Array[Node] = []
	for c in _resources_container.get_children():
		if c is TextureRect and str(c.name).begins_with("Icon_"):
			loose.append(c)
	for c in loose:
		var label_name := str(c.name).substr(5)
		var lab := _resources_container.find_child(label_name, true, false) as Label
		if lab == null:
			continue
		var chip: Node = lab.get_parent()
		if chip == null or chip == _resources_container:
			continue
		c.reparent(chip)
		chip.move_child(c, 0)
		if c is CanvasItem:
			(c as CanvasItem).visible = true
		if c is Control:
			(c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE


func _order_resource_chips() -> void:
	if _resources_container == null:
		return
	var i := 0
	var labs: Array[Label] = [steel_label, aluminum_label, energy_label, rubber_label, oil_label]
	for lab in labs:
		if lab == null:
			continue
		var chip: Node = lab.get_parent()
		if chip != null and chip.get_parent() == _resources_container:
			_resources_container.move_child(chip, i)
			i += 1


func _attach_resource_icon(lab: Label, key: String) -> void:
	if lab == null:
		return
	var tex: Texture2D = _HudIcons.resource_icon(key, RESOURCE_ICON_TEX_PX)
	if tex == null:
		return
	_HudIcons.decorate_label_with_icon(lab, tex, RESOURCE_DECORATE_PX)
	var parent := lab.get_parent()
	if parent == null:
		return
	var icon := parent.get_node_or_null("Icon_%s" % lab.name) as TextureRect
	if icon == null:
		return
	icon.visible = true
	icon.custom_minimum_size = Vector2(RESOURCE_ICON_PX, RESOURCE_ICON_PX)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED


func _ensure_resource_chips() -> void:
	if _resources_container == null:
		return
	_ensure_energy_label()
	for lab in [steel_label, aluminum_label, energy_label, rubber_label, oil_label]:
		_wrap_resource_chip(lab)
	_reparent_loose_resource_icons()
	_order_resource_chips()
	_attach_resource_icon(steel_label, "steel")
	_attach_resource_icon(aluminum_label, "aluminum")
	_attach_resource_icon(energy_label, "coal")
	_attach_resource_icon(rubber_label, "rubber")
	_attach_resource_icon(oil_label, "fuel")


func _set_chip_amount(lab: Label, amount: float) -> void:
	if lab == null:
		return
	lab.text = _comma_int(int(round(amount)))
	var col := RetrowaveTheme.TEXT_DIM
	if amount > 0.0:
		col = RetrowaveTheme.TEXT_PRIMARY
	lab.add_theme_color_override("font_color", col)
	_fit_chip_label(lab)


func _set_chip_tooltip(lab: Label, tip: String) -> void:
	if lab == null:
		return
	lab.tooltip_text = tip
	lab.mouse_filter = Control.MOUSE_FILTER_STOP
	var chip := lab.get_parent() as Control
	if chip != null and str(chip.name).ends_with("Chip"):
		chip.tooltip_text = tip
		chip.mouse_filter = Control.MOUSE_FILTER_STOP


func _fit_chip_label(lab: Label) -> void:
	lab.clip_text = false
	lab.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	lab.autowrap_mode = TextServer.AUTOWRAP_OFF
	var fsize := lab.get_theme_font_size("font_size")
	if fsize <= 0:
		fsize = RESOURCE_FONT_COMPACT
	var font := lab.get_theme_font("font")
	var w := float(lab.text.length()) * float(fsize) * 0.55
	if font != null:
		w = font.get_string_size(lab.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	lab.custom_minimum_size = Vector2(ceili(w) + 1, RESOURCE_LABEL_HEIGHT)
	var chip := lab.get_parent() as Control
	if chip != null and str(chip.name).ends_with("Chip"):
		chip.clip_contents = false
		chip.custom_minimum_size = Vector2(ceili(w) + 24.0, RESOURCE_CHIP_HEIGHT)
		chip.size_flags_horizontal = Control.SIZE_SHRINK_CENTER


func _restore_strip_button_styles() -> void:
	for btn in [production_button, leaders_button, technology_button, diplomacy_button, agents_button]:
		if btn != null:
			RetrowaveTheme.style_nav_button(btn)
	if _nav_overflow != null and is_instance_valid(_nav_overflow):
		RetrowaveTheme.style_nav_button(_nav_overflow)
	for btn in [pause_button, speed1_button, speed2_button, speed3_button, speed4_button, units_view_button]:
		if btn != null:
			RetrowaveTheme.style_secondary_button(btn)
	if menu_button != null and is_instance_valid(menu_button):
		RetrowaveTheme.style_secondary_button(menu_button)


func get_row_min_x() -> float:
	return _row_min_x()


func _content_budget(vp_w: float) -> float:
	return maxf(320.0, vp_w - 16.0)


func _hbox_children_min(box: HBoxContainer) -> float:
	if box == null or not box.visible:
		return 0.0
	var sep := float(box.get_theme_constant("separation"))
	var total := 0.0
	var n := 0
	for c in box.get_children():
		if not (c is Control):
			continue
		var ctrl := c as Control
		if not ctrl.visible:
			continue
		total += _control_min_x(ctrl)
		n += 1
	if n > 1:
		total += sep * float(n - 1)
	return maxf(total, box.custom_minimum_size.x)


func _control_min_x(ctrl: Control) -> float:
	if ctrl == null or not ctrl.visible:
		return 0.0
	if ctrl is HBoxContainer:
		return _hbox_children_min(ctrl as HBoxContainer)
	return ctrl.get_combined_minimum_size().x


func _row_min_x() -> float:
	if _content_row == null:
		return 0.0
	return _hbox_children_min(_content_row)


func _apply_search_width(search_w: float) -> void:
	var search := _find_hosted_map_search()
	if search == null or not is_instance_valid(search):
		return
	var w := maxf(SEARCH_WIDTH_FLOOR, search_w)
	var go_w := 48.0
	var sep := 8.0
	var line_floor := 88.0
	if w < 180.0:
		go_w = 36.0
		sep = 4.0
		line_floor = 48.0
	elif w < 220.0:
		go_w = 40.0
		sep = 6.0
	var line_w := maxf(line_floor, w - go_w - sep)
	search.custom_minimum_size = Vector2(w, 32.0)
	search.size_flags_horizontal = Control.SIZE_SHRINK_END
	search.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if search is BoxContainer:
		(search as BoxContainer).add_theme_constant_override("separation", int(sep))
	var line := search.get_node_or_null("SearchLineEdit") as Control
	if line != null:
		line.custom_minimum_size = Vector2(line_w, 28.0)
	var go := search.get_node_or_null("SearchGoButton") as BaseButton
	if go != null:
		go.custom_minimum_size = Vector2(go_w, 28.0)
		if w < 200.0:
			_shrink_button_box(go, go_w, 28.0, 2.0)
	if search.has_method("ensure_chrome_visible"):
		search.call("ensure_chrome_visible", w)
	# Keep typed Search text from widening the field and squeezing Menu.
	# Do not force a 80px LineEdit floor — that made children 120px while the
	# chip was 96px and overflowed Menu off 1280 (Play 4ff0dc96 row min 1429).
	var hosted_line := search.get_node_or_null("SearchLineEdit") as LineEdit
	if hosted_line != null and is_instance_valid(hosted_line):
		hosted_line.expand_to_text_length = false
		hosted_line.custom_minimum_size.x = line_w
	if line != null:
		line.custom_minimum_size = Vector2(line_w, 28.0)


func _shrink_button_box(btn: BaseButton, w: float, h: float, margin: float) -> void:
	if btn == null:
		return
	btn.custom_minimum_size = Vector2(w, h)
	btn.add_theme_constant_override("h_separation", 2)
	if btn is Button:
		(btn as Button).add_theme_constant_override("icon_max_width", 14)
	for state in ["normal", "hover", "pressed"]:
		var src := btn.get_theme_stylebox(state)
		if src == null or not (src is StyleBoxFlat):
			continue
		var flat := (src as StyleBoxFlat).duplicate() as StyleBoxFlat
		if flat == null:
			continue
		flat.content_margin_left = margin
		flat.content_margin_right = margin
		flat.content_margin_top = 2.0
		flat.content_margin_bottom = 2.0
		btn.add_theme_stylebox_override(state, flat)


func _shrink_nav_to(w: float, h: float) -> void:
	for btn in [production_button, leaders_button, technology_button, diplomacy_button, agents_button]:
		if btn == null:
			continue
		btn.icon = null
		btn.expand_icon = false
		btn.add_theme_constant_override("h_separation", 0)
		_shrink_button_box(btn, w, h, 1.0)
		btn.add_theme_font_size_override("font_size", 11)
	if _nav_overflow != null and is_instance_valid(_nav_overflow):
		_nav_overflow.text = "More"
		_nav_overflow.icon = null
		_shrink_button_box(_nav_overflow, maxf(w, 40.0), h, 1.0)
		_nav_overflow.add_theme_font_size_override("font_size", 11)


func _shrink_clock_buttons() -> void:
	if pause_button:
		_shrink_button_box(pause_button, 34.0, 26.0, 2.0)
	for sb in [speed1_button, speed2_button, speed3_button, speed4_button]:
		if sb:
			_shrink_button_box(sb, 30.0, 26.0, 2.0)
	if units_view_button != null and is_instance_valid(units_view_button):
		_shrink_button_box(units_view_button, 30.0, 26.0, 2.0)
	if _time_speed_container:
		_time_speed_container.add_theme_constant_override("separation", 2)


func _tighten_date_padding() -> void:
	if date_time_label == null:
		return
	var font := date_time_label.get_theme_font("font")
	var fsize := date_time_label.get_theme_font_size("font_size")
	if fsize <= 0:
		fsize = 12
	var probe := date_time_label.text
	if not probe.contains("(+"):
		probe = probe + " (+4d)"
	var w := float(probe.length()) * float(fsize) * 0.6
	if font != null:
		w = font.get_string_size(probe, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	date_time_label.custom_minimum_size = Vector2(w + 2.0, 26.0)


func _set_row_separations(sep: int) -> void:
	if _content_row:
		_content_row.add_theme_constant_override("separation", sep)
	if _left_container:
		_left_container.add_theme_constant_override("separation", sep)
	if _right_container:
		_right_container.add_theme_constant_override("separation", sep)
	if _center_container:
		_center_container.add_theme_constant_override("separation", sep)
	if _resources_container:
		_resources_container.add_theme_constant_override("separation", sep)


func _fit_top_bar_to_viewport(vp_w: float) -> void:
	if _fitting_row or _content_row == null:
		return
	_fitting_row = true
	var budget := _content_budget(vp_w)
	if is_equal_approx(_fitted_search_vp, vp_w) and _fitted_search_width >= SEARCH_WIDTH_FLOOR:
		_apply_search_width(_fitted_search_width)
		if _row_min_x() <= budget + 0.5:
			_clamp_row_to_bar()
			_fitting_row = false
			return
	var search_w := _search_width_for_viewport(vp_w)
	if vp_w < WIDTH_COMPACT:
		search_w = minf(search_w, SEARCH_WIDTH_COMPACT)
		_set_row_separations(1)
		_shrink_nav_to(40.0, 26.0)
		_shrink_clock_buttons()
		if menu_button != null and is_instance_valid(menu_button):
			# 1280 keeps the full "Menu" label inside the viewport.
			menu_button.text = "M" if vp_w < WIDTH_NARROW else "Menu"
			_shrink_button_box(menu_button, 40.0 if vp_w < WIDTH_NARROW else 52.0, 26.0, 2.0)
			menu_button.clip_text = false
			menu_button.add_theme_font_size_override("font_size", 12)
		_tighten_date_padding()
	elif vp_w < 1700.0:
		search_w = minf(search_w, 220.0)
	_apply_search_width(search_w)
	var guard := 0
	while _row_min_x() > budget + 0.5 and search_w > SEARCH_WIDTH_FLOOR + 0.5 and guard < 16:
		search_w = maxf(SEARCH_WIDTH_FLOOR, search_w - 8.0)
		_apply_search_width(search_w)
		guard += 1
	if _row_min_x() > budget + 0.5:
		_set_row_separations(1)
		_shrink_nav_to(36.0, 26.0)
		_shrink_clock_buttons()
		_tighten_date_padding()
		if menu_button != null and is_instance_valid(menu_button):
			if vp_w < WIDTH_NARROW:
				menu_button.text = "M"
				_shrink_button_box(menu_button, 36.0, 26.0, 2.0)
			elif vp_w < WIDTH_COMPACT:
				# Keep the full "Menu" label at 1280 instead of collapsing it.
				menu_button.text = "Menu"
				_shrink_button_box(menu_button, 52.0, 26.0, 2.0)
			else:
				_shrink_button_box(menu_button, 48.0, 26.0, 2.0)
			menu_button.clip_text = false
		guard = 0
		while _row_min_x() > budget + 0.5 and search_w > SEARCH_WIDTH_FLOOR + 0.5 and guard < 8:
			search_w = maxf(SEARCH_WIDTH_FLOOR, search_w - 8.0)
			_apply_search_width(search_w)
			guard += 1
	_fitted_search_width = search_w
	_fitted_search_vp = vp_w
	if _row_min_x() > budget + 0.5:
		_shrink_asc_mandate_for_budget(60.0)
	if vp_w >= 800.0 and _row_min_x() > budget + 1.0:
		print("TopInfoBar: row min %.1f > budget %.1f at vp %.0f (search %.0f)" % [
			_row_min_x(), budget, vp_w, search_w,
		])
	_clamp_row_to_bar()
	_ensure_clock_in_viewport()
	if not is_queued_for_deletion():
		call_deferred("_clamp_row_to_bar")
		call_deferred("_ensure_clock_in_viewport")
		call_deferred("_place_meter_overlays")
	_fitting_row = false


func _shrink_asc_mandate_for_budget(min_w: float) -> void:
	var w := ASC_MANDATE_PILL_SIZE_COMPACT.x
	while _row_min_x() > _content_budget(_viewport_layout_width()) + 0.5 and w > min_w:
		w = maxf(min_w, w - 4.0)
		if _ascendancy_pill != null and is_instance_valid(_ascendancy_pill):
			_ascendancy_pill.custom_minimum_size.x = w
		if _mandate_pill != null and is_instance_valid(_mandate_pill):
			_mandate_pill.custom_minimum_size.x = w


func _ensure_clock_in_viewport() -> void:
	## Pause (||) and 1x–4x must sit fully inside the viewport and keep
	## STOP hit-testing so no overlay eats the click (T0-2).
	if _time_speed_container != null:
		_time_speed_container.mouse_filter = Control.MOUSE_FILTER_STOP
		_time_speed_container.clip_contents = false
		_time_speed_container.z_index = 80
		if _left_container != null and _time_speed_container.get_parent() == _left_container:
			_left_container.move_child(_time_speed_container, 0)
			_left_container.mouse_filter = Control.MOUSE_FILTER_STOP
			_left_container.clip_contents = false
	if _content_row != null:
		_content_row.clip_contents = false
		if _content_row.offset_left < 8.0:
			_content_row.offset_left = 8.0
		if _content_row.offset_top < 4.0:
			_content_row.offset_top = 4.0
	clip_contents = false
	mouse_filter = Control.MOUSE_FILTER_PASS
	for btn in [pause_button, speed1_button, speed2_button, speed3_button, speed4_button]:
		if btn == null or not is_instance_valid(btn):
			continue
		btn.visible = true
		btn.disabled = false
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		btn.focus_mode = Control.FOCUS_NONE
		btn.z_index = 81
		btn.process_mode = Node.PROCESS_MODE_ALWAYS
	if pause_button == null or not pause_button.is_inside_tree():
		return
	var r: Rect2 = pause_button.get_global_rect()
	if _content_row != null:
		if r.position.x < 0.0:
			_content_row.offset_left = maxf(_content_row.offset_left, 8.0 - r.position.x)
		if r.position.y < 0.0:
			_content_row.offset_top = maxf(_content_row.offset_top, 6.0 - r.position.y)


func _clamp_row_to_bar() -> void:
	## A fat first pass can leave ContentRow wider than the bar. Anchors do not
	## shrink it after the buttons get shorter, so Search stays past 1280.
	if _content_row == null or not is_inside_tree():
		return
	var inner := size.x - 16.0
	if inner < 64.0:
		inner = _content_budget(_viewport_layout_width())
	_content_row.offset_left = 8.0
	_content_row.offset_top = 6.0
	_content_row.offset_right = -8.0
	_content_row.offset_bottom = -6.0
	_content_row.custom_minimum_size.x = 0.0
	if _content_row.size.x > inner + 0.5:
		_content_row.size.x = inner
		_content_row.queue_sort()


func _update_resources() -> void:
	_ensure_resource_chips()
	_update_national_stats()
	var stockpile: Dictionary = {}
	if ProductionManager != null:
		var raw = ProductionManager.get("national_stockpile")
		if raw is Dictionary:
			stockpile = raw
	var steel_amt := float(stockpile.get("steel", 0.0))
	var aluminum_amt := float(stockpile.get("aluminum", 0.0))
	var rubber_amt := float(stockpile.get("rubber", 0.0))
	var fuel_amt := float(stockpile.get("fuel", stockpile.get("oil", 0.0)))
	var energy_amt := float(stockpile.get("energy", 0.0))
	# Face is icon + amount. The resource name lives in the B2 tooltip.
	_set_chip_amount(steel_label, steel_amt)
	_set_chip_amount(aluminum_label, aluminum_amt)
	_set_chip_amount(energy_label, energy_amt)
	_set_chip_amount(rubber_label, rubber_amt)
	_set_chip_amount(oil_label, fuel_amt)
	_set_chip_tooltip(steel_label, _resource_tooltip(
		"Steel", steel_amt,
		"Rifles, artillery, tanks and ships. Stockpile refills division TOE daily.",
		PackedStringArray(["steel"])
	))
	_set_chip_tooltip(aluminum_label, _resource_tooltip(
		"Aluminum", aluminum_amt,
		"Aircraft and light vehicles.",
		PackedStringArray(["aluminum"])
	))
	_set_chip_tooltip(energy_label, _resource_tooltip(
		"Energy", energy_amt,
		"Runs factories. Shortages cut output.",
		PackedStringArray(["energy"])
	))
	_set_chip_tooltip(rubber_label, _resource_tooltip(
		"Rubber", rubber_amt,
		"Trucks and tires. Needed to fill motorized TOE.",
		PackedStringArray(["rubber"])
	))
	_set_chip_tooltip(oil_label, _resource_tooltip(
		"Fuel", fuel_amt,
		"Moves motorized units and aircraft. Low fuel slows attacks. Press G to check supply.",
		PackedStringArray(["fuel", "oil"]),
		"[G]"
	))
	# Amount width changes must not push Search back over the chips.
	_keep_search_chrome_sticky()
	if is_inside_tree():
		_fit_top_bar_to_viewport(_viewport_layout_width())


func _close_overlay_screens() -> void:
	_close_screen("ProductionAssignmentScreen")
	_close_screen("LeaderAssignmentScreen")
	_close_screen("AgentAssignmentScreen")
	_close_screen("NationalSpiritsScreen")
	_close_screen("TechnologyScreen")
	_close_screen("OrderCommandPanel")
	_close_screen("DiplomacyView")
	_close_screen("DesignPickerPopup")
	_close_screen("RetoolingWarningPopup")
	_close_screen("FormationPickerPopup")
	_close_screen("LeaderPickerPopup")
	_close_screen("LeaderReplacementPickerPopup")
	_close_screen("DomainDesignPopup")
	_close_session_scrims()


func _on_orders_pressed() -> void:
	# Do not mass-close other windows; do not call refresh before enter_tree (was freeze + double rebuild).
	_toggle_screen(
		"OrderCommandPanel",
		"res://scenes/ui/OrderCommandPanel.tscn",
		func(scene: Node) -> void:
			if scene == null:
				return
			if "country_tag" in scene:
				scene.set("country_tag", player_country_tag)
			# refresh() is deferred from OrderCommandPanel._ready — avoid sync freeze here.
	)


## Pack F — HH multi-month agenda as primary TopInfoBar screen.
func _on_hh_agenda_pressed() -> void:
	var existing := get_tree().root.get_node_or_null("HHAgendaPopup")
	if existing != null:
		existing.queue_free()
		return
	var panel := Panel.new()
	panel.name = "HHAgendaPopup"
	panel.size = Vector2(560, 420)
	panel.position = Vector2(180, 100)
	panel.z_index = 100
	var vbox := VBoxContainer.new()
	vbox.size = panel.size - Vector2(20, 20)
	vbox.position = Vector2(10, 10)
	panel.add_child(vbox)
	var title := Label.new()
	title.text = "Hidden Hand — Multi-month agenda"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(title)
	var filter := OptionButton.new()
	filter.add_item("All factions", 0)
	filter.add_item("Player", 1)
	filter.add_item("Majors", 2)
	vbox.add_child(filter)
	var body := RichTextLabel.new()
	body.bbcode_enabled = true
	body.fit_content = true
	body.scroll_active = true
	body.custom_minimum_size = Vector2(520, 220)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(body)
	var refresh_body := func() -> void:
		var lines: PackedStringArray = []
		if typeof(GameData) != TYPE_NIL:
			if GameData.has_method("format_hh_multi_month_agenda_product_plain"):
				lines.append(str(GameData.format_hh_multi_month_agenda_product_plain(1)))
			elif GameData.has_method("get_hh_agenda_trail"):
				var trail: Variant = GameData.get_hh_agenda_trail()
				lines.append("Trail: %s" % str(trail))
			if GameData.has_method("format_hh_player_path_plain"):
				lines.append(str(GameData.format_hh_player_path_plain(1)))
		body.text = "\n".join(lines) if not lines.is_empty() else "[color=#8899aa]HH agenda ready — advance steps below.[/color]"
	refresh_body.call()
	var row := HBoxContainer.new()
	var mk := func(label: String, aid: String) -> void:
		var b := Button.new()
		b.text = label
		b.pressed.connect(func():
			if typeof(GameData) != TYPE_NIL and GameData.has_method("apply_order_panel_action"):
				GameData.apply_order_panel_action(aid, 1)
			elif typeof(GameData) != TYPE_NIL and aid == "hh_agenda_close" and GameData.has_method("apply_hh_agenda_close_live"):
				GameData.apply_hh_agenda_close_live(1)
			refresh_body.call()
		)
		row.add_child(b)
	mk.call("Trail board", "hh_month_trail_board")
	mk.call("Monthly brief", "hh_month_brief")
	mk.call("Quarterly counter", "hh_month_quarterly_counter")
	mk.call("Advance close-live", "hh_agenda_close")
	vbox.add_child(row)
	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.pressed.connect(func(): panel.queue_free())
	vbox.add_child(close_btn)
	get_tree().root.add_child(panel)


## Pack L — N1 hotseat turn lock banner.
func _ensure_hotseat_turn_banner() -> void:
	if get_node_or_null("HotseatTurnBanner") != null:
		return
	var banner := Label.new()
	banner.name = "HotseatTurnBanner"
	banner.text = "Hotseat: —"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	banner.custom_minimum_size = Vector2(0, 16)
	banner.visible = false
	# Overlay at bottom of top bar area — do NOT steal left/right button space.
	banner.set_anchors_preset(Control.PRESET_TOP_WIDE)
	banner.offset_top = 48.0
	banner.offset_bottom = 64.0
	add_child(banner)
	if typeof(SessionPlayers) != TYPE_NIL:
		if SessionPlayers.has_signal("active_player_changed") and not SessionPlayers.active_player_changed.is_connected(_on_hotseat_active_changed):
			SessionPlayers.active_player_changed.connect(_on_hotseat_active_changed)
		_refresh_hotseat_banner()
	var end_row := HBoxContainer.new()
	end_row.name = "HotseatEndTurnRow"
	end_row.visible = false
	end_row.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	end_row.offset_left = -140.0
	end_row.offset_top = 48.0
	end_row.offset_right = -8.0
	end_row.offset_bottom = 72.0
	var end_btn := Button.new()
	end_btn.text = "End Turn"
	end_btn.tooltip_text = "Hotseat: end turn / rotate active player"
	end_btn.pressed.connect(_on_hotseat_end_turn)
	end_row.add_child(end_btn)
	add_child(end_row)
	_refresh_hotseat_visibility()


func _on_hotseat_active_changed(tag: String, _slot_index: int, turn: int) -> void:
	_refresh_hotseat_banner(tag, turn)


func _refresh_hotseat_banner(tag: String = "", turn: int = -1) -> void:
	var banner := get_node_or_null("HotseatTurnBanner") as Label
	if banner == null or typeof(SessionPlayers) == TYPE_NIL:
		return
	var t := tag if not tag.is_empty() else str(SessionPlayers.get_active_tag())
	var tn := turn if turn >= 0 else int(SessionPlayers.turn)
	var human := true
	if SessionPlayers.has_method("is_active_human"):
		human = bool(SessionPlayers.is_active_human())
	banner.text = "Hotseat · Turn %d · Active %s · %s" % [tn, t, "HUMAN" if human else "AI (input locked)"]


func _on_hotseat_end_turn() -> void:
	if typeof(SessionPlayers) == TYPE_NIL:
		return
	if SessionPlayers.has_method("flush_command_queue"):
		SessionPlayers.flush_command_queue()
	## Pack D/K — AI tags advance fleet / daily packages on rotate
	if typeof(GameData) != TYPE_NIL and GameData.has_method("apply_multi_faction_ai_daily_depth_live"):
		GameData.apply_multi_faction_ai_daily_depth_live(1)
	if SessionPlayers.has_method("rotate_active_player"):
		SessionPlayers.rotate_active_player()
	_refresh_hotseat_banner()


## Living NEXT / nation-era boot: open production, research, or focus (TechnologyScreen).
func open_living_surface(kind: String) -> Dictionary:
	var k := kind.strip_edges().to_lower()
	if k in ["shortage", "industry"]:
		k = "production"
	if k in ["tech_done", "technology"]:
		k = "research"
	if k in ["focus_done"]:
		k = "focus"
	match k:
		"production":
			_on_production_pressed()
			return {"ok": true, "panel": "production", "live": true}
		"research":
			_on_technology_pressed()
			return {"ok": true, "panel": "research", "live": true}
		"focus":
			_on_technology_pressed()
			return {"ok": true, "panel": "focus", "live": true}
		_:
			return {"ok": false, "panel": k, "live": true}


func ensure_living_surface(kind: String, focus_tag: String = "") -> Dictionary:
	_sync_player_tag_from_leader_manager()
	var k := kind.strip_edges().to_lower()
	if k in ["shortage", "industry", "construction", "construction_complete"]:
		k = "production"
	if k in ["tech_done", "technology", "tech", "research_complete"]:
		k = "research"
	if k in ["focus_done"]:
		k = "focus"
	if k in ["agent_op", "agents"]:
		k = "agents"
	if k in ["war_goal_ready", "diplomacy"]:
		k = "diplomacy"
	var screen_name := ""
	var scene_path := ""
	var configure := Callable()
	match k:
		"production":
			screen_name = "ProductionAssignmentScreen"
			scene_path = "res://scenes/ui/ProductionAssignmentScreen.tscn"
			configure = func(scene: Node) -> void:
				var screen := scene as ProductionAssignmentScreen
				if screen != null:
					screen.country_tag = player_country_tag
		"research", "focus":
			screen_name = "TechnologyScreen"
			scene_path = "res://scenes/ui/TechnologyScreen.tscn"
			configure = func(scene: Node) -> void:
				var screen := scene as TechnologyScreen
				if screen != null:
					screen.country_tag = player_country_tag
		"diplomacy":
			screen_name = "DiplomacyView"
			scene_path = "res://scenes/ui/DiplomacyView.tscn"
			configure = func(view: Node) -> void:
				if not focus_tag.strip_edges().is_empty() and view.has_method("focus_country"):
					view.call("focus_country", focus_tag.strip_edges().to_upper())
				if view.has_method("open_below_top_bar"):
					view.call_deferred("open_below_top_bar")
		"agents":
			screen_name = "AgentAssignmentScreen"
			scene_path = "res://scenes/ui/AgentAssignmentScreen.tscn"
			configure = func(scene: Node) -> void:
				var screen := scene as AgentAssignmentScreen
				if screen != null:
					screen.country_tag = player_country_tag
					if typeof(LeaderManager) != TYPE_NIL:
						LeaderManager.set_player_country_tag(player_country_tag)
		_:
			return {"ok": false, "panel": k, "live": true}
	var existing := _find_named_screen(screen_name)
	if existing != null:
		if k == "diplomacy" and existing.has_method("focus_country") and not focus_tag.strip_edges().is_empty():
			existing.call("focus_country", focus_tag.strip_edges().to_upper())
		return {"ok": true, "panel": k, "already": true, "live": true}
	_instantiate_named_screen(screen_name, scene_path, configure)
	return {"ok": true, "panel": k, "live": true}


func set_living_player_nation(tag: String) -> Dictionary:
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("boot_living_player"):
		var out: Dictionary = LeaderManager.boot_living_player(tag)
		player_country_tag = str(out.get("player_tag", tag)).strip_edges().to_upper()
		_update_national_stats(true)
		return out
	player_country_tag = tag.strip_edges().to_upper()
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("set_player_country_tag"):
		LeaderManager.set_player_country_tag(player_country_tag)
	_update_national_stats(true)
	return {"ok": true, "player_tag": player_country_tag, "live": true}


func set_living_era(year: int) -> Dictionary:
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("boot_living_era"):
		var out: Dictionary = TimeManager.boot_living_era(year)
		_update_date_time()
		return out
	return {"ok": false, "year": year}


func _sync_player_tag_from_leader_manager() -> String:
	if typeof(LeaderManager) != TYPE_NIL:
		var live_tag := str(LeaderManager.player_country_tag).strip_edges().to_upper()
		if not live_tag.is_empty():
			player_country_tag = live_tag
	return player_country_tag


func _on_save_load_completed(_slot_name: String) -> void:
	_sync_player_tag_from_leader_manager()
	_sync_pause_from_time_manager()
	_update_speed_buttons()
	_update_date_time()
	_update_resources()
	_update_national_stats(true)
	_update_direction()
	for sname in [
		"ProductionAssignmentScreen",
		"LeaderAssignmentScreen",
		"TechnologyScreen",
		"AgentAssignmentScreen",
		"NationalSpiritsScreen",
		"OrderCommandPanel",
	]:
		var node := _find_named_screen(sname)
		if _screen_node_is_live(node):
			if "country_tag" in node:
				node.set("country_tag", player_country_tag)
			if node.has_method("refresh_screen"):
				node.call_deferred("refresh_screen")
			elif node.has_method("refresh"):
				node.call_deferred("refresh")
	if get_tree() != null and get_tree().root != null:
		var dip := get_tree().root.get_node_or_null("DiplomacyView")
		if _screen_node_is_live(dip):
			if "_player_country" in dip:
				dip.set("_player_country", player_country_tag)
			if dip.has_method("refresh"):
				dip.call_deferred("refresh")
			elif dip.has_method("_refresh_all"):
				dip.call_deferred("_refresh_all")


func _on_production_pressed() -> void:
	_sync_player_tag_from_leader_manager()
	# Multi-window: do not close other overlays; re-click toggles this screen only.
	_toggle_screen(
		"ProductionAssignmentScreen",
		"res://scenes/ui/ProductionAssignmentScreen.tscn",
		func(scene: Node) -> void:
			var screen := scene as ProductionAssignmentScreen
			if screen != null:
				screen.country_tag = player_country_tag
	)


func _on_leaders_pressed() -> void:
	_sync_player_tag_from_leader_manager()
	_toggle_screen(
		"LeaderAssignmentScreen",
		"res://scenes/ui/LeaderAssignmentScreen.tscn",
		func(scene: Node) -> void:
			var screen := scene as LeaderAssignmentScreen
			if screen != null:
				screen.country_tag = player_country_tag
				if typeof(LeaderManager) != TYPE_NIL:
					LeaderManager.set_player_country_tag(player_country_tag)
	)


func _on_technology_pressed() -> void:
	_sync_player_tag_from_leader_manager()
	_toggle_screen(
		"TechnologyScreen",
		"res://scenes/ui/TechnologyScreen.tscn",
		func(scene: Node) -> void:
			var screen := scene as TechnologyScreen
			if screen != null:
				screen.country_tag = player_country_tag
	)
	_show_toast("Technology — drag title / Esc closes top window / multi-window OK", 2.5)


func _on_diplomacy_pressed() -> void:
	_sync_player_tag_from_leader_manager()
	_toggle_screen(
		"DiplomacyView",
		"res://scenes/ui/DiplomacyView.tscn",
		func(view: Node) -> void:
			if view.has_method("open_below_top_bar"):
				view.call_deferred("open_below_top_bar")
	)


func _on_agents_pressed() -> void:
	_sync_player_tag_from_leader_manager()
	_toggle_screen(
		"AgentAssignmentScreen",
		"res://scenes/ui/AgentAssignmentScreen.tscn",
		func(scene: Node) -> void:
			var screen := scene as AgentAssignmentScreen
			if screen != null:
				screen.country_tag = player_country_tag
				if typeof(LeaderManager) != TYPE_NIL:
					LeaderManager.set_player_country_tag(player_country_tag)
	)


func _on_map_pressed() -> void:
	_close_overlay_screens()
	_show_toast("Map view — click a province to open the inspector", 2.5)


func _on_trade_pressed() -> void:
	_close_overlay_screens()
	_toggle_root_popup(
		"TradeMarketView",
		"res://scenes/ui/TradeMarketView.tscn",
		func(view: Node) -> void:
			if view.has_method("show_market"):
				view.call_deferred("show_market", "PUBLIC")
			elif view.has_method("popup_centered"):
				view.call_deferred("popup_centered", Vector2i(1100, 700))
	)


func _on_space_pressed() -> void:
	## Open player SpaceLayerBoardView (script-instantiated; no scene required).
	_close_overlay_screens()
	var existing := get_tree().root.get_node_or_null("SpaceLayerBoardView")
	if existing != null:
		if existing is Window:
			existing.hide()
		existing.call_deferred("queue_free")
		return
	var script = load("res://scripts/ui/SpaceLayerBoardView.gd")
	if script == null:
		_show_toast("Space board unavailable", 2.0)
		return
	var view = script.new()
	if view == null:
		_show_toast("Space board failed to open", 2.0)
		return
	view.name = "SpaceLayerBoardView"
	get_tree().root.add_child(view)
	if view.has_method("show_board"):
		view.call_deferred("show_board", player_country_tag)
	elif view is Window:
		(view as Window).call_deferred("popup_centered")


func _on_matchmaking_pressed() -> void:
	_close_overlay_screens()
	var existing := get_tree().root.get_node_or_null("MatchmakingLobbyView")
	if existing != null:
		if existing is Window:
			existing.hide()
		existing.call_deferred("queue_free")
		return
	var script = load("res://scripts/ui/MatchmakingLobbyView.gd")
	if script == null:
		_show_toast("Matchmaking lobby unavailable", 2.0)
		return
	var view = script.new()
	if view == null:
		_show_toast("Matchmaking lobby failed to open", 2.0)
		return
	view.name = "MatchmakingLobbyView"
	get_tree().root.add_child(view)
	if view.has_method("show_lobby"):
		view.call_deferred("show_lobby", player_country_tag)
	elif view is Window:
		(view as Window).call_deferred("popup_centered")


func _screen_node_is_live(n: Node) -> bool:
	if n == null or not is_instance_valid(n):
		return false
	if n.is_queued_for_deletion():
		return false
	if str(n.name).ends_with("_dying"):
		return false
	return true


func _find_named_screen(screen_name: String) -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var existing: Node = tree.root.get_node_or_null(screen_name)
	if _screen_node_is_live(existing):
		return existing
	if tree.current_scene != null:
		var layer: Node = tree.current_scene.get_node_or_null("UILayer")
		if layer != null:
			var uin: Node = layer.get_node_or_null(screen_name)
			if _screen_node_is_live(uin):
				return uin
	var found: Node = tree.root.find_child(screen_name, true, false)
	if _screen_node_is_live(found):
		return found
	return null


func _retire_named_screen(existing: Node) -> void:
	if not _screen_node_is_live(existing):
		return
	if existing is Window:
		existing.hide()
	existing.name = "%s_dying" % str(existing.name)
	existing.call_deferred("queue_free")


func _close_screen(screen_name: String) -> void:
	var guard := 0
	while guard < 8:
		var n := _find_named_screen(screen_name)
		if n == null:
			break
		_retire_named_screen(n)
		guard += 1


func _close_session_scrims() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	for child in tree.root.get_children():
		if child == null or not is_instance_valid(child) or child.is_queued_for_deletion():
			continue
		var nn := str(child.name)
		if nn.begins_with("EoaModalScrim"):
			_retire_named_screen(child)


func _toggle_root_popup(scene_name: String, scene_path: String, configure: Callable = Callable()) -> void:
	var existing := get_tree().root.get_node_or_null(scene_name)
	if existing != null:
		if existing is Window:
			existing.hide()
		existing.call_deferred("queue_free")
		return
	var packed: PackedScene = load(scene_path)
	if packed == null:
		_show_toast("%s not available yet." % scene_name, 2.5, true)
		return
	var view: Node = packed.instantiate()
	if view == null:
		return
	view.name = scene_name
	get_tree().root.add_child(view)
	if configure.is_valid():
		configure.call(view)


func _toggle_screen(screen_name: String, scene_path: String, configure: Callable) -> void:
	var existing := _find_named_screen(screen_name)
	if existing != null:
		_close_screen(screen_name)
		return
	_instantiate_named_screen(screen_name, scene_path, configure)


func _instantiate_named_screen(screen_name: String, scene_path: String, configure: Callable) -> void:
	_close_overlay_screens()

	var packed: PackedScene = load(scene_path)
	if packed == null:
		push_warning("%s not found at %s" % [screen_name, scene_path])
		_show_toast("%s unavailable" % screen_name, 2.0, true)
		return

	var scene: Node = packed.instantiate()
	if scene == null:
		return
	configure.call(scene)
	scene.name = screen_name
	if scene is Control:
		var ctl := scene as Control
		ctl.process_mode = Node.PROCESS_MODE_ALWAYS
		ctl.mouse_filter = Control.MOUSE_FILTER_STOP
		# Stack above existing windows; DraggablePanel.bring_to_front can raise further.
		if ctl is DraggablePanel:
			(ctl as DraggablePanel).bring_to_front()
		else:
			ctl.z_index = 100
	# Prefer UILayer so panel sits above map canvas (root child can render under map).
	var ui_layer: CanvasLayer = null
	var scene_n: Node = get_tree().current_scene if get_tree() != null else null
	if scene_n != null:
		ui_layer = scene_n.get_node_or_null("UILayer") as CanvasLayer
	if ui_layer == null and get_tree() != null:
		ui_layer = get_tree().root.get_node_or_null("UILayer") as CanvasLayer
	if ui_layer:
		ui_layer.add_child(scene)
	else:
		get_tree().root.add_child(scene)
	# Ensure newly opened screen is topmost among siblings.
	if scene is Control and scene.get_parent() != null:
		scene.get_parent().move_child(scene, scene.get_parent().get_child_count() - 1)
		if scene is DraggablePanel:
			(scene as DraggablePanel).bring_to_front()
	print("TopInfoBar: opened %s (multi-window OK — drag title, Esc closes front)" % screen_name)


func _on_save_pressed() -> void:
	# Immediate quicksave (user expectation: Menu→Save writes a file), then open Command Center.
	print("TopInfoBar: Menu Save → quicksave + open Command Center")
	if typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_method("save_game_detailed"):
		var res: Dictionary = SaveLoadManager.save_game_detailed("quicksave")
		if bool(res.get("ok", false)):
			var kb := int(int(res.get("bytes", 0)) / 1024)
			print("TopInfoBar: quicksave ok %d KB → %s" % [kb, str(res.get("absolute_path", ""))])
		else:
			push_error("TopInfoBar: quicksave failed: %s" % str(res.get("error", "?")))
			if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
				LeaderEventUI.show_toast("Save failed: %s" % str(res.get("error", "?")), 3.5, true)
	elif typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_method("quicksave"):
		SaveLoadManager.quicksave()
	_open_command_center(true)
	# SaveLoadManager.save_game_detailed already toasts success. Extra
	# success toasts here painted a duplicate notice (same as Ctrl+S).


func _on_load_pressed() -> void:
	# Open Command Center focused on the save list (Load buttons on each slot).
	print("TopInfoBar: Menu Load → open Command Center")
	_open_command_center(true)


func _retire_dying_command_center() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var existing := tree.root.get_node_or_null("MainMenu")
	if existing == null or not is_instance_valid(existing):
		return
	if existing.is_queued_for_deletion() or bool(existing.get("_closing")):
		existing.name = "MainMenuLeftover"


func _living_title_boot_is_up() -> bool:
	# Walk the tree (queued leftovers must not lie title_up=false).
	# Do not reference LivingTitleBoot class_name (-s harness parse).
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return false
	return _any_open_living_title(tree.root)


func _node_is_open_living_title(n: Node) -> bool:
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return false
	if not str(n.name).begins_with("LivingTitleBoot"):
		return false
	if bool(n.get("_closed")):
		return false
	return true


func _any_open_living_title(n: Node) -> bool:
	if _node_is_open_living_title(n):
		return true
	for child in n.get_children():
		if _any_open_living_title(child):
			return true
	return false


func _on_menu_pressed() -> void:
	_open_command_center(false)


## Open Command Center and keep it up. Never toggle-close (living-title Esc ×2).
func open_command_center_stay() -> void:
	_open_command_center_stay()


func _open_command_center_stay() -> void:
	var existing := get_tree().root.get_node_or_null("MainMenu") if get_tree() != null else null
	if existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion():
		if bool(existing.get("_closing")):
			existing.name = "MainMenuLeftover"
		else:
			print("EOA_LIVE_ESC who=TopInfoBar.open_command_center_stay already_up")
			return
	_instance_command_center_now(true)


func _instance_command_center_now(refresh_list: bool = true) -> void:
	var packed := load("res://scenes/ui/MainMenu.tscn")
	if packed == null:
		_show_main_menu_popup_fallback()
		return
	var menu: Node = packed.instantiate()
	menu.name = "MainMenu"
	menu.process_mode = Node.PROCESS_MODE_ALWAYS
	if menu.has_signal("menu_closed"):
		menu.menu_closed.connect(func() -> void:
			_sync_pause_from_time_manager()
			_update_speed_buttons()
		)
	if _living_title_boot_is_up():
		menu.set_meta("eoa_opened_from_living_title", true)
	get_tree().root.add_child(menu)
	call_deferred("_attach_ui_text_scale_to_menu", menu)
	if refresh_list and menu.has_method("_refresh_save_list"):
		menu.call_deferred("_refresh_save_list")


func _attach_ui_text_scale_to_menu(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	UiScaleSettings.attach_to_command_center(menu)
	UiTextScale.attach_to_command_center(menu)


func _open_command_center(refresh_list: bool = true) -> void:
	# Instance the Command Center overlay (CanvasLayer). Toggle closed if already open
	# — except while the living title is up (Play Esc ×2 must not toggle-close).
	# A closing or queued MainMenu must not swallow the next Load (Play: 6–8 retries).
	_retire_dying_command_center()
	var existing := get_tree().root.get_node_or_null("MainMenu") if get_tree() != null else null
	if existing != null and is_instance_valid(existing):
		if _living_title_boot_is_up():
			print("EOA_LIVE_ESC who=TopInfoBar.open_only title_up=1 (do not toggle-close)")
			if refresh_list and existing.has_method("_refresh_save_list"):
				existing.call("_refresh_save_list")
			return
		if refresh_list and existing.has_method("_refresh_save_list"):
			existing.call("_refresh_save_list")
			if existing.has_method("_set_status"):
				existing.call("_set_status", "Save list ready — use Load on a slot, or Save Game.")
			return
		if existing.has_method("_force_close"):
			existing.call("_force_close")
		elif existing.has_method("_on_close_requested"):
			existing.call("_on_close_requested")
		else:
			existing.queue_free()
			_pause_for_menu(false)
		return
	_instance_command_center_now(refresh_list)


func _on_settings_pressed() -> void:
	_on_menu_pressed()


func _on_help_pressed() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Epochs of Ascendancy — Quick Help"
	dlg.dialog_text = (
		"Grand strategy playtest harness.\n\n"
		+ "• Click provinces to inspect ownership, logistics, and combat stats\n"
		+ "• F10 — debug tools (map editor, borders, combat demo)\n"
		+ "• L — supply overlay · R/T/C/Y — infra sub-layers · S — peak snow\n"
		+ "• Menu — save/load, settings, and Notification Log\n\n"
		+ "Ctrl+S quicksave · Ctrl+L quickload · Ctrl+Shift+S save browser · ESC closes most panels."
	)
	dlg.confirmed.connect(dlg.queue_free)
	get_tree().root.add_child(dlg)
	dlg.popup_centered(Vector2i(520, 260))

## === Main Menu Architecture (priority 1) ===
## TopInfoBar is the trigger:
##   - Emits `menu_option_selected(option: String)` (for future external MainMenu scenes).
##   - On button press / ESC, instances res://scenes/ui/MainMenu.tscn (or falls back to legacy popup).
## The MainMenu scene (MainMenu.gd + .tscn) is responsible for:
##   - Auto-pause on open / resume on close (self-contained via TimeManager).
##   - All menu options + integrated Save Manager view.
## This keeps TopInfoBar lightweight and the menu fully self-contained/extensible.
## See MainMenu.gd for the full implementation and SaveLoadManager.gd for the APIs it uses.

signal menu_option_selected(option: String)  # e.g. "save", "load", "return_to_main", "exit"

func _show_main_menu_popup_fallback() -> void:
	# Legacy code-driven popup (used as fallback until MainMenu.tscn is created/assigned).
	# In a full implementation this would be removed in favor of the scene.
	if typeof(SaveLoadManager) == TYPE_NIL:
		print("SaveLoadManager not ready")
		return

	var existing := get_tree().root.get_node_or_null("MainMenuPopup")
	if existing != null:
		existing.queue_free()

	_pause_for_menu(true)

	var panel := Panel.new()
	panel.name = "MainMenuPopup"
	panel.size = Vector2(620, 480)
	panel.position = Vector2( (get_viewport().get_visible_rect().size.x - 620) / 2 , 80)
	panel.z_index = 200

	var main_vbox := VBoxContainer.new()
	main_vbox.size = panel.size - Vector2(20, 20)
	main_vbox.position = Vector2(10, 10)
	panel.add_child(main_vbox)

	var title := Label.new()
	title.text = "Epochs of Ascendancy (Fallback Menu)"
	main_vbox.add_child(title)

	# Minimal options for fallback
	var options := ["Save Game", "Load Game", "Return to Main Menu", "Exit to Desktop"]
	for opt in options:
		var b := Button.new()
		b.text = opt
		b.pressed.connect(func():
			menu_option_selected.emit(opt.to_lower().replace(" ", "_"))
			panel.queue_free()
			_pause_for_menu(false)
		)
		main_vbox.add_child(b)

	get_tree().root.add_child(panel)
	print("Fallback main menu opened (auto-paused)")

func _add_menu_button(parent: VBoxContainer, label: String, option: String) -> void:
	var btn := Button.new()
	btn.text = label
	btn.pressed.connect(func() -> void:
		menu_option_selected.emit(option)
		if option == "save":
			SaveLoadManager.quicksave()
			_show_save_manager_popup()
		elif option == "load":
			_on_load_pressed()
		elif option == "return_to_main":
			if typeof(SupplyManager) != TYPE_NIL and SupplyManager.has_method("clear_clock_bar_for_scene_change"):
				SupplyManager.call("clear_clock_bar_for_scene_change")
			get_tree().change_scene_to_file("res://scenes/TestScenario.tscn")
		elif option == "exit":
			get_tree().quit()
		elif option == "help":
			_on_help_pressed()
		else:
			print("Menu option:", option)
		if option != "save":
			if parent.get_parent() is Panel:
				parent.get_parent().queue_free()
	)
	parent.add_child(btn)


## Ctrl+Shift+S used to open a second save panel. Command Center already
## covers save, load, delete, and overwrite, so this opens that list.
## KEY_F6 stays the loyalty mapmode on MapRenderer.
func _show_save_manager_popup() -> void:
	if get_tree() == null:
		return
	var existing := get_tree().root.get_node_or_null("SaveManagerPopup")
	if existing != null:
		existing.queue_free()
	print("TopInfoBar: save browser → Command Center list")
	_open_command_center(true)


func _populate_save_list(parent: VBoxContainer, owning_panel: Panel) -> void:
	parent.add_child(Control.new())  # spacer
	var rows: Array = []
	if SaveLoadManager.has_method("list_slots_for_ui"):
		rows = SaveLoadManager.list_slots_for_ui()
	else:
		rows = SaveLoadManager.list_saves()
	if rows.is_empty():
		var l := Label.new()
		l.text = "No saves yet. Use the menu to create one."
		parent.add_child(l)
		return

	for s in rows:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var h := HBoxContainer.new()
		var occupied := bool(s.get("occupied", true))
		var meta := s.get("metadata", {}) as Dictionary
		var ts := str(meta.get("timestamp", meta.get("last_played", "")))
		var scenario := str(meta.get("scenario_id", "unknown"))
		var label_text := str(s.get("label", ""))
		if label_text.is_empty():
			label_text = "%s | %s | %s" % [s.get("slot", "?"), ts.substr(0, 16), scenario]
		var slot_label := Label.new()
		slot_label.text = label_text
		slot_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		h.add_child(slot_label)

		var load_btn := Button.new()
		load_btn.text = "Load"
		load_btn.disabled = not occupied
		load_btn.pressed.connect(func():
			var slot_n := str(s.get("slot", ""))
			if owning_panel and is_instance_valid(owning_panel):
				owning_panel.queue_free()
			_open_command_center(true)
			var menu := get_tree().root.get_node_or_null("MainMenu") if get_tree() != null else null
			if menu != null and menu.has_method("_on_load_slot"):
				menu.call("_on_load_slot", slot_n)
		)
		h.add_child(load_btn)

		var del_btn := Button.new()
		del_btn.text = "Delete"
		del_btn.pressed.connect(func():
			var slot_n := str(s.get("slot", ""))
			if owning_panel and is_instance_valid(owning_panel):
				owning_panel.queue_free()
			_open_command_center(true)
			var menu := get_tree().root.get_node_or_null("MainMenu") if get_tree() != null else null
			if menu != null and menu.has_method("open_delete_confirm"):
				menu.call("open_delete_confirm", slot_n)
		)
		h.add_child(del_btn)

		# Rename (lightweight foundation - future menu can use proper dialog)
		var rename_btn := Button.new()
		rename_btn.text = "Rename"
		rename_btn.pressed.connect(func():
			# Simple inline rename for foundation (in full UI this would be a nice dialog)
			print("Rename requested for " + s.get("slot", "") + " (use SaveLoadManager.rename_save in console for now)")
			if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
				LeaderEventUI.show_toast("Rename: use console for now (API ready)", 2.0)
			if owning_panel and is_instance_valid(owning_panel):
				owning_panel.queue_free()
			_show_main_menu_popup_fallback()
		)
		h.add_child(rename_btn)

		parent.add_child(h)


func _show_toast(message: String, duration: float = 2.5, is_error: bool = false) -> void:
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
		LeaderEventUI.show_toast(message, duration, is_error)
	else:
		push_warning(message)


static func find_in_tree(tree: SceneTree) -> TopInfoBar:
	if tree == null:
		return null
	var direct := tree.root.get_node_or_null("UILayer/TopInfoBar")
	if direct is TopInfoBar:
		return direct as TopInfoBar
	for child in tree.root.get_children():
		var nested := child.get_node_or_null("UILayer/TopInfoBar")
		if nested is TopInfoBar:
			return nested as TopInfoBar
	return tree.get_first_node_in_group("top_info_bar") as TopInfoBar
