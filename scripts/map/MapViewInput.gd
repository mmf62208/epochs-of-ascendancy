# scripts/map/MapViewInput.gd
## Map camera navigation helpers — keep pan/zoom responsive while simulation is paused
## (Engine.time_scale == 0 yields zero _process delta otherwise).
class_name MapViewInput
extends RefCounted

static var _last_real_usec: int = 0

const _PAUSE_DELTA_FALLBACK := 1.0 / 60.0
const _PAUSE_DELTA_MAX := 0.05

## True outer-window edge-pan strip, in screen pixels (not viewport / content-scale).
## Play 1280x740: a 64px HUD-offset band at y≈200 and y>676 was the wrong strip.
## RC4b: north is still this 6px thickness, but live play places it immediately
## below the top HUD (see `north_origin_y` / `live_top_hud_bottom_viewport_px`).
const EDGE_PAN_SCREEN_PX := 6.0
## Far-right Play hover is ≈x=1270 on a 1280 window (10px inset). The 6px strip
## starts at 1274, so that hover — and the top-right corner (1270, 1) east
## component — missed. Left / top / bottom stay 6px so UI-1 rest (97,731)
## still does not pan.
const EDGE_PAN_RIGHT_SCREEN_PX := 10.0
## Scale the 6/10px rim vs 1280×800 so 4K keeps the same feel without changing
## Edge-1 / UI-1 math at play resolution (scale is floored at 1.0).
const EDGE_PAN_REF_WIDTH := 1280.0
const EDGE_PAN_REF_HEIGHT := 800.0
## EDGE-2: 250 ms of continuous rim contact before any edge pan starts.
const EDGE_PAN_RIM_DWELL_SEC := 0.250
## EDGE-2: after dwell, speed rises 0→full over this many seconds of contact.
const EDGE_PAN_RAMP_SEC := 0.600
## EDGE-2: below Home zoom, world speed must not scale by 1/zoom past this floor.
const EDGE_PAN_HOME_ZOOM := 0.33

static var _left_rim_debug_msec: int = 0
## After a text field / window loses focus, ignore held WASD until every
## pan key is released so a leftover key-down cannot stick the camera.
static var _wasd_needs_fresh_press: bool = false

## Persisted camera settings (display/input preference in user://, never sim state).
const CAMERA_SETTINGS_CFG_PATH := "user://camera_settings.cfg"
const CAMERA_SETTINGS_SECTION := "camera"
const EDGE_PAN_ENABLED_KEY := "edge_pan_enabled"
const EDGE_PAN_DEFAULT_ENABLED := true

static var _camera_settings_loaded: bool = false
static var _edge_pan_enabled: bool = EDGE_PAN_DEFAULT_ENABLED


static func _ensure_camera_settings_loaded() -> void:
	if _camera_settings_loaded:
		return
	_camera_settings_loaded = true
	var cfg := ConfigFile.new()
	if cfg.load(CAMERA_SETTINGS_CFG_PATH) != OK:
		_edge_pan_enabled = EDGE_PAN_DEFAULT_ENABLED
		return
	_edge_pan_enabled = bool(cfg.get_value(CAMERA_SETTINGS_SECTION, EDGE_PAN_ENABLED_KEY, EDGE_PAN_DEFAULT_ENABLED))


static func is_edge_pan_enabled() -> bool:
	_ensure_camera_settings_loaded()
	return _edge_pan_enabled


static func set_edge_pan_enabled(enabled: bool, persist: bool = true) -> void:
	_camera_settings_loaded = true
	_edge_pan_enabled = enabled
	if not persist:
		return
	var cfg := ConfigFile.new()
	cfg.load(CAMERA_SETTINGS_CFG_PATH)
	cfg.set_value(CAMERA_SETTINGS_SECTION, EDGE_PAN_ENABLED_KEY, _edge_pan_enabled)
	cfg.save(CAMERA_SETTINGS_CFG_PATH)


static func reset_camera_settings_for_test() -> void:
	_camera_settings_loaded = false
	_edge_pan_enabled = EDGE_PAN_DEFAULT_ENABLED


static func _effective_nav_size(viewport: Viewport) -> Vector2:
	if viewport == null:
		return Vector2.ZERO
	var vis := viewport.get_visible_rect().size
	if vis.x >= 2.0 and vis.y >= 2.0:
		return vis
	var win: Window = viewport.get_window()
	if win != null:
		return Vector2(win.size)
	return Vector2.ZERO

## Known autoload singletons that appear as direct children of the viewport root.
## These are plain Nodes (with scripts like GameData.gd) and MUST NEVER have .visible (or other CanvasItem-only props) accessed.
## Pre-filtering by name here (name is always valid on Node) + explicit separate type/visible checks below completely prevents
## the error: "Invalid access to property or key 'visible' on a base object of type 'Node (GameData.gd)'."
const _AUTOLOAD_NODE_NAMES: PackedStringArray = [
	"GameData", "TimeManager", "SaveLoadManager", "ProductionManager", "LeaderManager",
	"SupplyManager", "MapManager", "AgentManager", "BattleManager", "InfrastructureDevelopmentManager",
	"SpecialSiteManager", "WeatherManager", "FirstSessionGuide",
]

## Use in _process camera movement: respects time scale when running, wall clock when paused.
static func motion_delta(scaled_delta: float) -> float:
	if Engine.time_scale > 0.001:
		_last_real_usec = Time.get_ticks_usec()
		return scaled_delta
	var now := Time.get_ticks_usec()
	var dt := _PAUSE_DELTA_FALLBACK
	if _last_real_usec > 0:
		dt = clampf(float(now - _last_real_usec) / 1_000_000.0, 0.0, _PAUSE_DELTA_MAX)
	_last_real_usec = now
	return maxf(dt, _PAUSE_DELTA_FALLBACK * 0.25)


## Pure strip math: window client pixels, independent of zoom / stretch.
## `north_origin_y` is the top of the north strip (default 0 = window top so
## Edge-1 / UI-1 keep y=0..6). Live play passes the top HUD bottom edge so the
## 6px (resolution-scaled) strip sits in the map chrome immediately below the bar.
## `top_bar_only`: hovered UI is TopInfoBar (not a toast/panel). Exempt only when
## y is inside the north strip so the full-width bar cannot swallow north pan.
## `left_hud_only`: hovered UI is left chrome (toolbar / legend / InfoPanel /
## minimap). Exempt only when x is inside the 6px left strip — same shape as
## the TopInfoBar north exemption. Toasts / unit cards / Leaders still block.
static func edge_pan_direction_at(
	mouse_window: Vector2,
	window_size: Vector2,
	hovered_blocks: bool,
	window_focused: bool = true,
	mouse_inside_window: bool = true,
	top_bar_only: bool = false,
	left_hud_only: bool = false,
	north_origin_y: float = 0.0
) -> Vector2:
	if not window_focused or not mouse_inside_window:
		return Vector2.ZERO
	if window_size.x < 2.0 or window_size.y < 2.0:
		return Vector2.ZERO
	if mouse_window.x < 0.0 or mouse_window.y < 0.0:
		return Vector2.ZERO
	if mouse_window.x > window_size.x or mouse_window.y > window_size.y:
		return Vector2.ZERO
	var strip: float = edge_pan_strip_px(window_size)
	var right_strip: float = maxf(strip, edge_pan_right_strip_px(window_size))
	var north_lo: float = maxf(0.0, north_origin_y)
	var north_hi: float = north_lo + strip
	var in_north_strip: bool = mouse_window.y >= north_lo and mouse_window.y <= north_hi
	var in_left_strip: bool = mouse_window.x <= strip
	var blocks: bool = hovered_blocks
	if blocks and top_bar_only and in_north_strip:
		blocks = false
	if blocks and left_hud_only and in_left_strip:
		blocks = false
	if blocks:
		return Vector2.ZERO
	var dir := Vector2.ZERO
	if mouse_window.x <= strip:
		dir.x -= 1.0
	elif mouse_window.x >= window_size.x - right_strip:
		dir.x += 1.0
	if in_north_strip:
		dir.y -= 1.0
	elif mouse_window.y >= window_size.y - strip:
		dir.y += 1.0
	return dir


static func edge_pan_resolution_scale(window_size: Vector2) -> float:
	if window_size.x < 2.0 or window_size.y < 2.0:
		return 1.0
	var sx: float = window_size.x / EDGE_PAN_REF_WIDTH
	var sy: float = window_size.y / EDGE_PAN_REF_HEIGHT
	return maxf(1.0, minf(sx, sy))


static func edge_pan_strip_px(window_size: Vector2) -> float:
	return EDGE_PAN_SCREEN_PX * edge_pan_resolution_scale(window_size)


static func edge_pan_right_strip_px(window_size: Vector2) -> float:
	return EDGE_PAN_RIGHT_SCREEN_PX * edge_pan_resolution_scale(window_size)


## Viewport/canvas Y of the live TopInfoBar bottom edge. 0 when no bar is up
## (pure-function tests and pre-HUD boot keep the y=0..6 north rim).
static func live_top_hud_bottom_viewport_px(viewport: Viewport) -> float:
	if viewport == null or viewport.get_tree() == null:
		return 0.0
	var bars: Array = viewport.get_tree().get_nodes_in_group("top_info_bar")
	var bottom: float = 0.0
	for n in bars:
		if n == null or not (n is Control):
			continue
		var c: Control = n as Control
		if not c.is_visible_in_tree():
			continue
		var r := c.get_global_rect()
		bottom = maxf(bottom, r.position.y + r.size.y)
	if bottom <= 0.5:
		return 0.0
	return bottom


static func live_top_hud_bottom_window_px(viewport: Viewport) -> float:
	var origin := live_top_hud_bottom_viewport_px(viewport)
	if origin <= 0.5:
		return 0.0
	var vis := viewport.get_visible_rect().size
	var win: Window = viewport.get_window()
	if win == null or vis.y < 1.0:
		return origin
	return origin * (float(win.size.y) / vis.y)


## EDGE-2: 0 until 250 ms of contact, then lerp 0→1 over the next 600 ms.
static func edge_pan_feel_scale(contact_sec: float) -> float:
	if contact_sec < EDGE_PAN_RIM_DWELL_SEC:
		return 0.0
	return clampf((contact_sec - EDGE_PAN_RIM_DWELL_SEC) / EDGE_PAN_RAMP_SEC, 0.0, 1.0)


## EDGE-2: world-speed divisor. At zoom below Home, keep the Home 1/zoom floor.
static func edge_pan_zoom_divisor(zoom: float) -> float:
	return maxf(maxf(zoom, 0.0001), EDGE_PAN_HOME_ZOOM)


static func window_allows_edge_pan(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	if DisplayServer.get_name() == "headless":
		return true
	var win: Window = viewport.get_window()
	if win == null:
		return true
	return win.has_focus()


static func mouse_is_inside_window(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	var sz := _effective_nav_size(viewport)
	if sz.x < 2.0 or sz.y < 2.0:
		return false
	var mouse: Vector2 = viewport.get_mouse_position()
	return mouse.x >= 0.0 and mouse.y >= 0.0 and mouse.x <= sz.x and mouse.y <= sz.y


## Any hovered UI Control that is not the map itself blocks edge pan
## (toasts, top bar, unit card, panels, popups). IGNORE filters are not hovered.
## TopInfoBar is exempt only via `north_strip_top_bar_exempt` / `top_bar_only`.
static func hovered_ui_blocks_edge_pan(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	var hovered: Control = viewport.gui_get_hovered_control()
	if hovered == null:
		return false
	if hovered.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return false
	if _dead_or_hidden_unit_card_in_ancestry(hovered):
		return false
	var nn := str(hovered.name)
	if nn == "WorldMap" or nn == "MapRenderer" or nn.begins_with("Province"):
		return false
	return true


## True when the hovered control is TopInfoBar (or a child of it) and no
## toast / overlay / card / pause menu sits in the ancestor walk.
static func hovered_is_top_info_bar_only(hovered: Control) -> bool:
	if hovered == null:
		return false
	var walk: Node = hovered
	var found_bar: bool = false
	while walk != null:
		var nn := str(walk.name)
		if nn == "TopInfoBar":
			found_bar = true
		elif _node_is_non_topbar_edge_blocker(walk):
			return false
		walk = walk.get_parent()
	return found_bar


## True when the hovered control is left map chrome (toolbar / legend /
## left-docked InfoPanel / minimap) and no toast / unit card / Leaders /
## pause menu sits in the ancestor walk.
static func hovered_is_left_hud_only(hovered: Control) -> bool:
	if hovered == null:
		return false
	var walk: Node = hovered
	var found_hud: bool = false
	while walk != null:
		if _node_is_left_hud_chrome(walk):
			found_hud = true
		elif _node_is_non_topbar_edge_blocker(walk) and not _node_is_left_hud_chrome(walk):
			return false
		walk = walk.get_parent()
	return found_hud


static func _node_is_left_hud_chrome(n: Node) -> bool:
	if n == null:
		return false
	var nn := str(n.name)
	if nn == "MapModeToolbar" or nn == "MapMinimap" or nn == "Minimap" or nn == "StrategicMinimap":
		return true
	if nn == "InfoPanel" or nn == "MapLegendPanel" or nn == "SupplyOverlayLegend":
		return true
	if nn == "Legend" or (nn.ends_with("Legend") and "Toast" not in nn):
		return true
	return false


static func _node_is_non_topbar_edge_blocker(n: Node) -> bool:
	if n == null:
		return false
	var nn := str(n.name)
	if nn == "TopInfoBar" or nn == "WorldMap" or nn == "MapRenderer" or nn.begins_with("Province"):
		return false
	if nn == "ToastContainer" or nn == "LeaderNewsLayer" or nn.ends_with("Toast") or "Toast" in nn:
		return true
	if nn == "InfoPanel" or nn == "UnitDetailPopup" or nn.begins_with("UnitDetailPopup"):
		return true
	if nn == "MainMenu" or nn == "MainMenuPopup":
		return true
	if n is DraggablePanel:
		return true
	if nn.ends_with("Screen") or nn.ends_with("Popup") or "Picker" in nn:
		return true
	if n.has_meta("blocks_edge_pan") and bool(n.get_meta("blocks_edge_pan")):
		return true
	if n.has_meta("unit_card_dock") and bool(n.get_meta("unit_card_dock")):
		return true
	return false


## Toast / Leaders / unit card / pause menu under the cursor (not the top bar).
static func non_topbar_overlay_contains_mouse(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	var hovered: Control = viewport.gui_get_hovered_control()
	if hovered == null:
		return false
	if hovered_is_top_info_bar_only(hovered):
		return false
	if hovered.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return false
	if _dead_or_hidden_unit_card_in_ancestry(hovered):
		return false
	var hname := str(hovered.name)
	if hname == "WorldMap" or hname == "MapRenderer" or hname.begins_with("Province"):
		return false
	return true


## TopInfoBar in the live north strip does not block. Other UI on that strip
## still blocks. Unfocused window never pans. When no HUD is mounted the strip
## stays y 0..EDGE_PAN_SCREEN_PX (Edge-1 / UI-1). With a TopInfoBar it sits
## immediately below the bar's bottom edge.
static func north_strip_top_bar_exempt(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	if not window_allows_edge_pan(viewport):
		return false
	var sz := _effective_nav_size(viewport)
	if sz.x < 2.0 or sz.y < 2.0:
		return false
	var mouse: Vector2 = viewport.get_mouse_position()
	var origin: float = live_top_hud_bottom_viewport_px(viewport)
	var strip: float = edge_pan_strip_px(sz)
	if mouse.y < origin or mouse.y > origin + strip:
		return false
	if not hovered_is_top_info_bar_only(viewport.gui_get_hovered_control()):
		return false
	return not non_topbar_overlay_contains_mouse(viewport)


## Left HUD in the true left strip (x 0..EDGE_PAN_SCREEN_PX) does not block.
## Other UI on that strip still blocks. Unfocused window never pans.
static func left_strip_hud_exempt(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	if not window_allows_edge_pan(viewport):
		return false
	var sz := _effective_nav_size(viewport)
	if sz.x < 2.0 or sz.y < 2.0:
		return false
	var mouse: Vector2 = viewport.get_mouse_position()
	var strip: float = edge_pan_strip_px(sz)
	if mouse.x < 0.0 or mouse.x > strip:
		return false
	if not hovered_is_left_hud_only(viewport.gui_get_hovered_control()):
		return false
	return not _left_strip_has_hard_overlay(viewport)


static func _left_strip_has_hard_overlay(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	var hovered: Control = viewport.gui_get_hovered_control()
	if hovered == null:
		return false
	if hovered_is_left_hud_only(hovered):
		return false
	if hovered.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return false
	if _dead_or_hidden_unit_card_in_ancestry(hovered):
		return false
	var hname := str(hovered.name)
	if hname == "WorldMap" or hname == "MapRenderer" or hname.begins_with("Province"):
		return false
	return true


## Screen-pixel edge direction, or ZERO when blocked / disabled / not on the true rim.
## Uses viewport coordinates (get_visible_rect().size + viewport.get_mouse_position()) so
## 4K monitors with UiScaleSettings content_scale_factor > 1.0 match all four edges accurately.
static func edge_pan_direction_screen(viewport: Viewport) -> Vector2:
	if viewport == null or not is_edge_pan_enabled():
		return Vector2.ZERO
	var sz := _effective_nav_size(viewport)
	if sz.x < 2.0 or sz.y < 2.0:
		return Vector2.ZERO
	var mouse: Vector2 = viewport.get_mouse_position()
	var inside: bool = mouse.x >= 0.0 and mouse.y >= 0.0 and mouse.x <= sz.x and mouse.y <= sz.y
	var hovered: Control = viewport.gui_get_hovered_control()
	var hovered_blocks: bool = hovered_ui_blocks_edge_pan(viewport)
	var top_bar_only: bool = hovered_is_top_info_bar_only(hovered)
	var left_hud_only: bool = hovered_is_left_hud_only(hovered)
	if mouse.x <= EDGE_PAN_SCREEN_PX:
		_debug_left_rim_hover(mouse, hovered, hovered_blocks, left_hud_only)
	if non_topbar_overlay_contains_mouse(viewport) and not left_hud_only:
		hovered_blocks = true
		top_bar_only = false
		left_hud_only = false
	return edge_pan_direction_at(
		mouse,
		sz,
		hovered_blocks,
		window_allows_edge_pan(viewport),
		inside,
		top_bar_only,
		left_hud_only,
		live_top_hud_bottom_viewport_px(viewport)
	)


static func _debug_left_rim_hover(
	mouse: Vector2,
	hovered: Control,
	hovered_blocks: bool,
	left_hud_only: bool
) -> void:
	if OS.get_environment("EOA_EDGE2_DEBUG") != "1":
		return
	var now: int = Time.get_ticks_msec()
	if now - _left_rim_debug_msec < 250:
		return
	_left_rim_debug_msec = now
	var hname := "<null>"
	if hovered != null:
		hname = "%s filter=%d" % [str(hovered.name), int(hovered.mouse_filter)]
	print(
		"EDGE2_LEFT_RIM x=%.1f y=%.1f hovered=%s blocks=%s left_hud=%s"
		% [mouse.x, mouse.y, hname, str(hovered_blocks), str(left_hud_only)]
	)


## True when a LineEdit / TextEdit / CodeEdit owns keyboard focus.
static func gui_text_field_has_focus(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	var fo: Control = viewport.gui_get_focus_owner()
	return fo is LineEdit or fo is TextEdit or fo is CodeEdit


static func release_gui_focus(viewport: Viewport) -> void:
	if viewport == null:
		return
	viewport.gui_release_focus()
	note_nav_focus_lost()


## After Search Go/Enter/Esc or inspector Close: drop LineEdit focus and any
## MapRenderer Close-camera lock so edge-pan / WASD / drag resume. Does not
## latch WASD (that latch is for a leftover key-down after a text field).
static func restore_map_nav_after_chrome(viewport: Viewport) -> void:
	if viewport != null:
		var fo: Control = viewport.gui_get_focus_owner()
		if fo != null and is_instance_valid(fo):
			if fo is LineEdit or fo is TextEdit or fo is CodeEdit:
				fo.release_focus()
			viewport.gui_release_focus()
	if not _any_wasd_held():
		_wasd_needs_fresh_press = false
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null and tree.root != null:
		mr = tree.root.find_child("MapRenderer", true, false)
	if mr == null or not is_instance_valid(mr):
		return
	if mr.has_method("_unlock_close_camera"):
		mr.call("_unlock_close_camera")
	if mr.has_method("_clear_camera_hold_timers_for_nav"):
		mr.call("_clear_camera_hold_timers_for_nav")
	for prop in [
		"_close_click_guard", "_close_suppress_edge", "_close_click_was_north_strip",
		"_close_camera_locked", "_inspector_held_closed",
	]:
		if prop in mr:
			mr.set(prop, false)
	for msec_prop in ["_hold_camera_until_msec", "_map_pick_block_until_msec"]:
		if msec_prop in mr:
			mr.set(msec_prop, 0)


static func note_nav_focus_lost() -> void:
	_wasd_needs_fresh_press = true


static func _any_wasd_held() -> bool:
	return (
		Input.is_key_pressed(KEY_W)
		or Input.is_physical_key_pressed(KEY_W)
		or Input.is_key_pressed(KEY_A)
		or Input.is_physical_key_pressed(KEY_A)
		or Input.is_key_pressed(KEY_S)
		or Input.is_physical_key_pressed(KEY_S)
		or Input.is_key_pressed(KEY_D)
		or Input.is_physical_key_pressed(KEY_D)
		or Input.is_key_pressed(KEY_UP)
		or Input.is_physical_key_pressed(KEY_UP)
		or Input.is_key_pressed(KEY_DOWN)
		or Input.is_physical_key_pressed(KEY_DOWN)
		or Input.is_key_pressed(KEY_LEFT)
		or Input.is_physical_key_pressed(KEY_LEFT)
		or Input.is_key_pressed(KEY_RIGHT)
		or Input.is_physical_key_pressed(KEY_RIGHT)
		or Input.is_action_pressed("ui_left")
		or Input.is_action_pressed("ui_right")
		or Input.is_action_pressed("ui_up")
		or Input.is_action_pressed("ui_down")
		or Input.is_action_pressed("move_left")
		or Input.is_action_pressed("move_right")
		or Input.is_action_pressed("move_up")
		or Input.is_action_pressed("move_down")
	)


## True when event is a map pan key (WASD or Arrow keys) without Ctrl/Alt/Meta.
## Shift+S is reserved for the snow overlay toggle so it is not treated as pan.
static func is_pan_key_event(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var kev := event as InputEventKey
	if kev.ctrl_pressed or kev.alt_pressed or kev.meta_pressed:
		return false
	var kc := kev.keycode
	var pkc := kev.physical_keycode
	if (kc == KEY_S or pkc == KEY_S) and kev.shift_pressed:
		return false
	return (
		kc == KEY_W or pkc == KEY_W
		or kc == KEY_A or pkc == KEY_A
		or kc == KEY_S or pkc == KEY_S
		or kc == KEY_D or pkc == KEY_D
		or kc == KEY_UP or pkc == KEY_UP
		or kc == KEY_DOWN or pkc == KEY_DOWN
		or kc == KEY_LEFT or pkc == KEY_LEFT
		or kc == KEY_RIGHT or pkc == KEY_RIGHT
	)


## Continuous frame-polled WASD + Arrow pan vector in _process(delta).
## Respects window focus, open modals, and text-field focus / post-focus-loss latch.
static func keyboard_pan_direction(viewport: Viewport) -> Vector2:
	if viewport == null:
		return Vector2.ZERO
	if not window_allows_edge_pan(viewport):
		return Vector2.ZERO
	if modal_blocks_map_nav(viewport):
		return Vector2.ZERO
	if wasd_blocked_by_text_focus(viewport):
		return Vector2.ZERO
	var dir := Vector2.ZERO
	var up_held := (
		Input.is_key_pressed(KEY_W)
		or Input.is_physical_key_pressed(KEY_W)
		or Input.is_key_pressed(KEY_UP)
		or Input.is_physical_key_pressed(KEY_UP)
		or Input.is_action_pressed("move_up")
	)
	var down_held := (
		Input.is_key_pressed(KEY_S)
		or Input.is_physical_key_pressed(KEY_S)
		or Input.is_key_pressed(KEY_DOWN)
		or Input.is_physical_key_pressed(KEY_DOWN)
		or Input.is_action_pressed("move_down")
	)
	var left_held := (
		Input.is_key_pressed(KEY_A)
		or Input.is_physical_key_pressed(KEY_A)
		or Input.is_key_pressed(KEY_LEFT)
		or Input.is_physical_key_pressed(KEY_LEFT)
		or Input.is_action_pressed("move_left")
	)
	var right_held := (
		Input.is_key_pressed(KEY_D)
		or Input.is_physical_key_pressed(KEY_D)
		or Input.is_key_pressed(KEY_RIGHT)
		or Input.is_physical_key_pressed(KEY_RIGHT)
		or Input.is_action_pressed("move_right")
	)
	if up_held:
		dir.y -= 1.0
	if down_held:
		dir.y += 1.0
	if left_held:
		dir.x -= 1.0
	if right_held:
		dir.x += 1.0
	if dir != Vector2.ZERO:
		dir = dir.normalized()
	return dir


## WASD is blocked only for true text focus (never for buttons / panels).
## After focus-loss, held keys must be released before pan resumes.
static func wasd_blocked_by_text_focus(viewport: Viewport) -> bool:
	if gui_text_field_has_focus(viewport):
		return true
	if _wasd_needs_fresh_press:
		if _any_wasd_held():
			return true
		_wasd_needs_fresh_press = false
	return false


## Authoritative "pointer is over visible blocking UI" helper.
## Panels, scrollbars, popups, modals, resize grips, and the top-left clock
## bar all count. Empty map chrome (WorldMap / MapRenderer) does not.
static func pointer_over_blocking_ui(
	viewport: Viewport,
	screen_pos: Vector2 = Vector2(-100000, -100000)
) -> bool:
	if viewport == null:
		return false
	var mouse: Vector2 = screen_pos
	if mouse.x < -50000.0:
		mouse = viewport.get_mouse_position()
	var hovered: Control = viewport.gui_get_hovered_control()
	if hovered != null and hovered.mouse_filter != Control.MOUSE_FILTER_IGNORE:
		# Warp / layout can leave gui_get_hovered_control() stale. Only trust
		# hover when the pointer is actually inside that control.
		if hovered.get_global_rect().has_point(mouse):
			if _dead_or_hidden_unit_card_in_ancestry(hovered):
				pass
			elif _node_or_ancestor_is_blocking_panel(hovered):
				return true
	return _rect_scan_blocking_ui(viewport, mouse)


static func _node_or_ancestor_is_blocking_panel(node: Node) -> bool:
	var walk: Node = node
	while walk != null:
		if _node_is_blocking_panel_root(walk):
			return true
		walk = walk.get_parent()
	return false


static func _node_is_blocking_panel_root(n: Node) -> bool:
	if n == null:
		return false
	var nn := str(n.name)
	if nn == "WorldMap" or nn == "MapRenderer" or nn.begins_with("Province"):
		return false
	if nn == "ResizeGrip" or nn.begins_with("VScroll") or nn.begins_with("HScroll"):
		return true
	if n is ScrollContainer or n is Window:
		return true
	if n is DraggablePanel:
		return true
	if nn == "TopInfoBar" or nn == "TimeSpeedContainer" or nn == "PauseButton":
		return true
	if nn.begins_with("Speed") and nn.ends_with("Button"):
		return true
	if nn == "MainMenu" or nn == "MainMenuPopup" or nn.begins_with("EoaModalScrim"):
		return true
	if nn.begins_with("DeclareWarConfirm") or nn == "EoaConfirmModalLayer" or nn.begins_with("EoaConfirm"):
		return true
	if nn.ends_with("Screen") or nn.ends_with("Popup") or nn.ends_with("View") or "Picker" in nn:
		return true
	if nn in [
		"DiplomacyView",
		"TradeMarketView",
		"InfoPanel",
		"UnitDetailPopup",
		"OrderCommandPanel",
		"OpenFightSheet",
	]:
		return true
	if n is Control and n.has_meta("blocks_edge_pan") and bool(n.get_meta("blocks_edge_pan")):
		return true
	return false


static func _rect_scan_blocking_ui(viewport: Viewport, mouse: Vector2) -> bool:
	if viewport.get_tree() == null:
		return false
	var root: Node = viewport.get_tree().root
	if root == null:
		return false
	if _rect_scan_node_list(root.get_children(), mouse):
		return true
	var scene: Node = viewport.get_tree().current_scene
	if scene != null:
		var ui_layer: Node = scene.get_node_or_null("UILayer")
		if ui_layer != null and _rect_scan_node_list(ui_layer.get_children(), mouse):
			return true
	var root_ui: Node = root.get_node_or_null("UILayer")
	if root_ui != null and _rect_scan_node_list(root_ui.get_children(), mouse):
		return true
	return false


static func _rect_scan_node_list(children: Array, mouse: Vector2) -> bool:
	for child in children:
		if child == null or not is_instance_valid(child):
			continue
		if str(child.name) in _AUTOLOAD_NODE_NAMES:
			continue
		if child is Window and (child as Window).visible:
			var win := child as Window
			if Rect2(Vector2(win.position), Vector2(win.size)).has_point(mouse):
				return true
			if Rect2(Vector2.ZERO, Vector2(win.size)).has_point(mouse):
				return true
		if child is CanvasLayer:
			if str(child.name).begins_with("DeclareWarConfirm") or str(child.name) == "EoaConfirmModalLayer":
				if child.visible:
					return true
			if _rect_scan_node_list(child.get_children(), mouse):
				return true
			continue
		if child is Control and (child as Control).is_visible_in_tree():
			var ctrl := child as Control
			if _node_is_blocking_panel_root(ctrl) and ctrl.get_global_rect().has_point(mouse):
				return true
			if ctrl is DraggablePanel and ctrl.get_global_rect().has_point(mouse):
				return true
			var grip: Control = ctrl.find_child("ResizeGrip", true, false) as Control
			if grip != null and grip.is_visible_in_tree() and grip.get_global_rect().has_point(mouse):
				return true
	return false


## True when a modal / command-center style overlay is open — blocks ALL map nav
## (WASD, edge pan, middle/right drag). Also true when the pointer is over a
## visible blocking panel / scrollbar / resize grip / clock bar so map input
## cannot leak through UI (T0-2).
static func modal_blocks_map_nav(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	if _any_visible_blocking_popup(viewport):
		return true
	return pointer_over_blocking_ui(viewport)


## True when this control or an ancestor is map chrome that must freeze edge-pan
## (province inspector, docked unit card, TopInfoBar, named popups). Walks
## ancestors; also honors `blocks_edge_pan` / `unit_card_dock` meta on roots.
static func control_or_ancestor_blocks_edge_pan(node: Node) -> bool:
	const BLOCKING_POPUP_NAMES: PackedStringArray = [
		"LeaderAssignmentScreen", "PolicyLawScreen", "LeaderPickerPopup", "LeaderDetailScreen",
		"LeaderReplacementPickerPopup", "NationalSpiritsScreen", "ProductionAssignmentScreen", "OrderCommandPanel",
		"AgentAssignmentScreen", "TechnologyScreen", "DiplomacyView", "TradeMarketView",
		"MainMenu", "RetirementOfferPopup", "RetoolingWarningPopup", "DesignPickerPopup",
		"MissionPickerPopup", "TrainingPathScreen", "FormationPickerPopup", "SaveManagerPopup",
		"MainMenuPopup", "DraggablePanel",
	]
	var walk: Node = node
	while walk != null:
		if walk.has_meta("blocks_edge_pan") and bool(walk.get_meta("blocks_edge_pan")):
			return true
		if walk.has_meta("unit_card_dock") and bool(walk.get_meta("unit_card_dock")):
			if _unit_card_node_is_dead_or_hidden(walk):
				return false
			return true
		var nname := str(walk.name)
		# Province inspector + docked unit card / UnitDetailPopup (name, not Panel-only).
		# A just-Closed card (hidden / IGNORE / queued) must not sticky-block
		# first top-edge pan (Play MIXED ce5d3304 EDGE080_try1 edgepan=0).
		if nname == "UnitDetailPopup" or nname.begins_with("UnitDetailPopup"):
			if _unit_card_node_is_dead_or_hidden(walk):
				return false
			return true
		if nname == "InfoPanel":
			return true
		# Top bar MUST block edge-pan — otherwise mouse over 1x/Prod continuously
		# pans the camera and thrash-redraws world_full (no hover flash, no wheel scroll).
		if nname == "TopInfoBar" or nname == "MapModeToolbar" or nname == "Minimap" or nname == "StrategicMinimap":
			return true
		if nname in BLOCKING_POPUP_NAMES or nname.ends_with("Screen") or nname.ends_with("Popup") or "Picker" in nname:
			return true
		# DiplomacyView / TradeMarketView are popups; bare "View" suffix is too broad (blocked map chrome).
		if nname in ["DiplomacyView", "TradeMarketView", "SpaceLayerBoardView", "MatchmakingLobbyView"]:
			return true
		if walk is Window and (walk as Window).visible:
			# Main game Window is the scene-tree root. Treating it as a modal
			# would freeze edge-pan for every hovered Control (incl. Close tests).
			# Real picker Windows are parented under the tree.
			if walk.get_parent() == null:
				break
			return true
		if walk is Panel or walk is PanelContainer:
			var panel_name := nname
			if panel_name in [
				"InfoPanel",
				"SaveManagerPopup",
				"MainMenuPopup",
				"SupplyMenuPanel",
				"SupplyOverlayLegend",
				"MapLegendPanel",
				"TechnologyScreen",
			]:
				return true
		walk = walk.get_parent()
	return false


static func _unit_card_node_is_dead_or_hidden(n: Node) -> bool:
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return true
	if n is CanvasItem and not (n as CanvasItem).visible:
		return true
	if n is Control and (n as Control).mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return true
	return false


static func _dead_or_hidden_unit_card_in_ancestry(node: Node) -> bool:
	var walk: Node = node
	while walk != null:
		var nn := str(walk.name)
		if nn == "UnitDetailPopup" or nn.begins_with("UnitDetailPopup"):
			return _unit_card_node_is_dead_or_hidden(walk)
		walk = walk.get_parent()
	return false


static func _visible_control_contains_mouse(ctrl: Node, mouse: Vector2) -> bool:
	if ctrl == null or not (ctrl is Control):
		return false
	var c: Control = ctrl as Control
	if not c.visible:
		return false
	return c.get_global_rect().has_point(mouse)


## Viewport-space north rim after the live HUD. False when no bar is mounted
## (the y 0..6 check already covers that case).
static func _mouse_in_live_north_edge_strip(viewport: Viewport, mouse_viewport: Vector2) -> bool:
	var origin: float = live_top_hud_bottom_viewport_px(viewport)
	if origin <= 0.5:
		return false
	var vis := viewport.get_visible_rect().size
	var strip: float = edge_pan_strip_px(vis)
	return mouse_viewport.y >= origin and mouse_viewport.y <= origin + strip


## Fallback when gui_get_hovered_control is null at the screen edge: mouse
## still sits on InfoPanel / UnitDetailPopup / docked card Close.
static func _mouse_over_map_chrome_blocks_edge_pan(viewport: Viewport) -> bool:
	if viewport == null or viewport.get_tree() == null:
		return false
	var mouse: Vector2 = viewport.get_mouse_position()
	# CLOSE-1b: an unsettled left-dock InfoPanel rect must not swallow the
	# true north 6px rim (Play SOFT_EDGEPAN_NO_CAM after restore-province).
	# TopInfoBar hover is still exempt via north_strip_top_bar_exempt; other
	# overlays on that strip still block through hover.
	# EDGE-2: the same 6px left rim must not be swallowed by left-docked
	# InfoPanel / toolbar / minimap (Play: left rim never panned).
	if mouse.y >= 0.0 and mouse.y <= EDGE_PAN_SCREEN_PX:
		return false
	if mouse.x >= 0.0 and mouse.x <= EDGE_PAN_SCREEN_PX:
		return false
	var vis := viewport.get_visible_rect().size
	var strip: float = edge_pan_strip_px(vis)
	if mouse.x >= 0.0 and mouse.x <= strip:
		return false
	# RC4b: after a TopInfoBar mounts, the north rim is the 6px (scaled) strip
	# immediately below the bar — do not let left-dock InfoPanel swallow it.
	if _mouse_in_live_north_edge_strip(viewport, mouse):
		return false
	var mrs: Array = viewport.get_tree().get_nodes_in_group("map_renderer")
	for mr_v in mrs:
		if mr_v == null or not (mr_v is Node):
			continue
		var mr: Node = mr_v as Node
		var ui: Node = mr.get_node_or_null("UI")
		if ui == null:
			continue
		var ip: Node = ui.get_node_or_null("InfoPanel")
		if _visible_control_contains_mouse(ip, mouse):
			if ip is Node and not ip.has_meta("blocks_edge_pan"):
				ip.set_meta("blocks_edge_pan", true)
			return true
		var card: Node = ui.get_node_or_null("UnitDetailPopup")
		if card != null and not _unit_card_node_is_dead_or_hidden(card) and _visible_control_contains_mouse(card, mouse):
			if not card.has_meta("blocks_edge_pan"):
				card.set_meta("blocks_edge_pan", true)
			return true
		for ch in ui.get_children():
			if ch == null or not (ch is Control):
				continue
			var ch_c: Control = ch as Control
			if not ch_c.visible:
				continue
			var docked: bool = ch_c.has_meta("unit_card_dock") and bool(ch_c.get_meta("unit_card_dock"))
			var flagged: bool = ch_c.has_meta("blocks_edge_pan") and bool(ch_c.get_meta("blocks_edge_pan"))
			if docked and _unit_card_node_is_dead_or_hidden(ch_c):
				continue
			if (docked or flagged) and ch_c.get_global_rect().has_point(mouse):
				return true
	return false


## True when the hovered GUI should block map edge-scroll (includes TopInfoBar / HUD chrome).
## Also returns true if any blocking popup/Window/Screen is currently *open and visible* anywhere
## (so edge pan is suppressed even when mouse is at screen edge over the bare map while a dialog is up).
static func edge_pan_blocked_by_gui(viewport: Viewport) -> bool:
	if viewport == null:
		return false
	# UI-1 FIX #1: full-width TopInfoBar must not swallow the north 6px strip.
	# EDGE-2: left HUD (toolbar / legend / InfoPanel / minimap) must not swallow
	# the 6px left strip. Toasts / Leaders / unit card / pause menu still block.
	if north_strip_top_bar_exempt(viewport):
		return false
	if left_strip_hud_exempt(viewport):
		return false
	var hovered: Control = viewport.gui_get_hovered_control()
	# First pass: only block when hovering real HUD/modals — NOT every STOP Control
	# (was returning true for any STOP, so edge pan never worked near legend/notices/map UI).
	if control_or_ancestor_blocks_edge_pan(hovered):
		return true
	# Close sits in the north/bottom edge bands; hover can be null there.
	if _mouse_over_map_chrome_blocks_edge_pan(viewport):
		return true
	# NOTE: do NOT treat every MOUSE_FILTER_STOP as a block — map hit areas / labels used STOP
	# and that disabled edge pan on most of the board.

	# Global popup check: modal screens open even if mouse is on map edge
	if _any_visible_blocking_popup(viewport):
		return true
	return false

## Returns true if any blocking popup, Window, or screen (by name pattern or type) is currently visible.
## This ensures edge-scroll is disabled while popups are open even if the mouse is not hovering the popup.
static func _any_visible_blocking_popup(viewport: Viewport) -> bool:
	if viewport == null or viewport.get_tree() == null:
		return false
	var root: Node = viewport.get_tree().root
	if root == null:
		return false
	# Direct children (common for picker Windows and DraggablePanel screens added via add_child to root).
	# Note: autoloads (GameData etc.) are also direct children of the Viewport root; they are plain Nodes (script GameData.gd etc.) and must be skipped before any .visible access.
	for child in root.get_children():
		if str(child.name) in _AUTOLOAD_NODE_NAMES:
			continue
		if _is_visible_blocking_node(child):
			return true
	# Also scan a bit deeper for safety (e.g. inside CanvasLayer/UI layers)
	if root.has_node("UI"):
		var ui := root.get_node("UI")
		for c in ui.get_children():
			if _is_visible_blocking_node(c):
				return true
	# HistoryBriefingPanel lives under the FirstSessionGuide autoload (not a root child).
	var guide: Node = root.get_node_or_null("FirstSessionGuide")
	if guide != null:
		var briefing: Node = guide.get_node_or_null("HistoryBriefingPanel")
		if briefing != null and _history_briefing_blocks_map(briefing):
			return true
	return false

static func _is_visible_blocking_node(n: Node) -> bool:
	if n == null:
		return false
	var nn := str(n.name)
	# Skip autoload/data singletons FIRST (name access is safe on any Node; prevents the exact error "Invalid access to ... 'visible' on a base object of type 'Node (GameData.gd)'").
	if nn in _AUTOLOAD_NODE_NAMES:
		return false
	# Non-visual top-level scene roots are never blocking popups.
	if nn == "TopInfoBar" or nn == "WorldMap" or nn == "TestScenario" or nn.begins_with("Map"):
		return false
	# Command Center is a CanvasLayer (NOT CanvasItem) — must treat by name before the CanvasItem guard.
	# Without this, WASD/edge/drag still pan under MainMenu (user playtest 2026-08-07).
	# Closing / queued leftover must not freeze empty-area left-drag (Fri CC smoke
	# Drag1–3 no camera move after Esc→CC dismiss). Open CC still blocks.
	if nn == "MainMenu" or nn == "MainMenuPopup":
		if n.is_queued_for_deletion():
			return false
		if bool(n.get("_closing")):
			return false
		if n is CanvasLayer:
			for ch_layer in n.get_children():
				if ch_layer is CanvasItem and (ch_layer as CanvasItem).visible:
					return true
				if ch_layer is CanvasLayer:
					return true
			return false
		if n is CanvasItem and (n as CanvasItem).visible:
			return true
		# Visible if any CanvasItem child is up (Root panel under layer).
		for ch in n.get_children():
			if ch is CanvasItem and (ch as CanvasItem).visible:
				return true
			if ch is CanvasLayer:
				return true
		return false
	# Only CanvasItem / Window nodes have .visible. Guard explicitly with separate statements so no expression can ever read .visible on a plain Node.
	if not (n is CanvasItem or n is Window):
		# CanvasLayer screens (other than MainMenu handled above)
		if n is CanvasLayer:
			if nn.begins_with("EoaModalScrim") or nn == "HistoryBriefingPanel" or nn.begins_with("HistoryBriefingPanel"):
				if nn.begins_with("EoaModalScrim"):
					return n.visible
				return _history_briefing_blocks_map(n)
			if nn.begins_with("DeclareWarConfirm") or nn == "EoaConfirmModalLayer" or nn.begins_with("EoaConfirm"):
				return n.visible
			if nn.ends_with("Screen") or nn.ends_with("Popup") or "Picker" in nn:
				return true
		return false
	if not n.visible:
		return false
	# Now safe: n is a visible CanvasItem/Window. Check name patterns for popups/panels.
	# Docked map chrome must NOT freeze left-drag pan (Play: pan dead while inspector/unit card up).
	if nn in ["InfoPanel", "UnitDetailPopup", "ProvinceHoverTooltip", "MapModeToolbar", "MapProvinceSearch"]:
		return false
	if nn in [
		"LeaderAssignmentScreen", "PolicyLawScreen", "LeaderPickerPopup", "LeaderDetailScreen",
		"LeaderReplacementPickerPopup", "NationalSpiritsScreen", "ProductionAssignmentScreen", "OrderCommandPanel",
		"AgentAssignmentScreen", "TechnologyScreen", "DiplomacyView", "TradeMarketView",
		"MainMenu", "RetirementOfferPopup", "RetoolingWarningPopup", "DesignPickerPopup",
		"MissionPickerPopup", "TrainingPathScreen", "FormationPickerPopup", "SaveManagerPopup",
		"MainMenuPopup", "DomainDesignPopup",
	] or nn.ends_with("Screen") or nn.ends_with("Popup") or "Picker" in nn or nn.ends_with("View"):
		return true
	if n is Window:
		return true
	if n is Panel or n is PanelContainer:
		if nn in ["SupplyMenuPanel", "SaveManagerPopup", "MainMenuPopup"]:
			return true
	return false


static func _history_briefing_blocks_map(n: Node) -> bool:
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return false
	if str(n.name).ends_with("_dying"):
		return false
	if n.has_method("is_open") and bool(n.call("is_open")):
		return true
	if n.has_method("is_holding_close_release") and bool(n.call("is_holding_close_release")):
		return true
	var host: Node = n.get_node_or_null("BriefingHost")
	if host == null:
		host = n.find_child("BriefingHost", true, false)
	if host is CanvasItem and (host as CanvasItem).is_visible_in_tree():
		return true
	return false
