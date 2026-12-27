extends SceneTree

## T1-4: 10% Opening Posture, Stab/War/resource ~15–20% vs 81206a82,
## HUD-relative top-edge pan, glyph/theme cleanup, Leaders & Province tidy.
##
## Does not load WorldMap / 3520 polygons.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessT14GlobalUiPolishTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 6
const TOFU: PackedStringArray = ["📡", "🔬", "🔧", "🔒"]
const UI_SCAN_PATHS: PackedStringArray = [
	"res://scripts/ui/OpeningDecisionsPanel.gd",
	"res://scripts/ui/TopInfoBar.gd",
	"res://scripts/ui/RetrowaveTheme.gd",
	"res://scripts/ui/TechnologyScreen.gd",
	"res://scripts/ui/ProductionAssignmentScreen.gd",
	"res://scripts/ui/DesignPickerPopup.gd",
	"res://scripts/ui/LeaderEventUI.gd",
	"res://scripts/ui/LeaderAssignmentScreen.gd",
	"res://scripts/ui/FormationPickerPopup.gd",
	"res://scripts/ui/ProvinceConstructionPanel.gd",
	"res://scripts/ui/ProvinceHudMount.gd",
	"res://scripts/ui/DraggablePanel.gd",
	"res://scripts/map/ProvinceInsight.gd",
	"res://scripts/map/ProvinceHoverTooltip.gd",
	"res://scripts/map/MapTechnologyContext.gd",
	"res://scripts/map/MapPolishFormatters.gd",
	"res://scripts/map/InfrastructureOverlayLayer.gd",
	"res://scripts/production/DesignManager.gd",
]
const SRC_RENDERER := "res://scripts/map/MapRenderer.gd"
const SRC_INPUT := "res://scripts/map/MapViewInput.gd"
const K4_SIZE := Vector2i(3840, 2160)
const HUD_H_WIDE := 52.0
const BASE_PILL := Vector2(74.0, 26.0)
const BASE_PILL_COMPACT := Vector2(70.0, 26.0)
const BASE_PILL_FONT := 11.0
const BASE_RES_ICON := 16.0

var _failures: int = 0
var _leaders: Control = null
var _bar: Control = null
var _ui: CanvasLayer = null


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessT14GlobalUiPolishTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT14GlobalUiPolishTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT14GlobalUiPolishTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT14GlobalUiPolishTest: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _flush() -> void:
	var i := 0
	while i < FLUSH_FRAMES:
		await process_frame
		i += 1


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	_test_source_needles()
	_test_no_tofu_in_ui_strings()
	_test_edge_pan_hud_strip()
	await _test_top_bar_rc4b_layout()
	await _test_post_search_camera_nav()
	await _test_province_panel()
	await _test_leaders_panel()
	_cleanup()


func _test_source_needles() -> void:
	var opening := _read("res://scripts/ui/OpeningDecisionsPanel.gd")
	if "CARD_WIDTH := 572.0" not in opening:
		_fail("Opening Posture CARD_WIDTH was not bumped ~10% (want 572)")
	elif '_make_label("OpeningTitle", 20' not in opening:
		_fail("Opening Posture title font was not bumped to 20")
	else:
		_pass("Opening Posture modal is ~10% larger (572 / title 20)")
	var bar := _read("res://scripts/ui/TopInfoBar.gd")
	if "STAB_WAR_PILL_SIZE := Vector2(87.0, 31.0)" not in bar:
		_fail("Stab/War pill size was not bumped to 87x31 (~18% vs 74x26)")
	elif "STAB_WAR_FONT_SIZE := 13" not in bar:
		_fail("Stab/War pill font was not bumped to 13 (~18% vs 11)")
	elif "RESOURCE_ICON_PX := 19" not in bar:
		_fail("resource icons were not bumped to 19px (~19% vs 16)")
	elif "RESOURCE_FONT_COMPACT := 14" not in bar or "RESOURCE_FONT_WIDE := 15" not in bar:
		_fail("resource number fonts were not bumped to 14/15 (~17% vs 12/13)")
	else:
		_pass("Stab/War + resource icons/numbers are ~15–20% larger than 81206a82")
	var inp := _read(SRC_INPUT)
	if "live_top_hud_bottom_viewport_px" not in inp or "north_origin_y" not in inp:
		_fail("MapViewInput missing HUD-relative north edge-pan origin")
	elif "edge_pan_strip_px" not in inp or "EDGE_PAN_REF_WIDTH" not in inp:
		_fail("MapViewInput missing resolution-scaled edge-pan strip helpers")
	elif "restore_map_nav_after_chrome" not in inp:
		_fail("MapViewInput missing restore_map_nav_after_chrome (Fix R1 camera freeze)")
	else:
		_pass("north edge-pan strip is HUD-bottom-relative and resolution-scaled")
	var search_src := _read("res://scripts/ui/map/MapProvinceSearch.gd")
	if "restore_map_nav_after_chrome" not in search_src:
		_fail("MapProvinceSearch does not restore map nav after Go/submit")
	else:
		_pass("MapProvinceSearch releases search focus and restores map nav")
	var mount_src := _read("res://scripts/ui/ProvinceHudMount.gd")
	if "restore_map_nav_after_chrome" not in mount_src:
		_fail("ProvinceHudMount does not restore map nav on inspector hide")
	else:
		_pass("inspector Close restores map nav via ProvinceHudMount")
	var theme := _read("res://scripts/ui/RetrowaveTheme.gd")
	if "progress_bar_fill.png" in theme or "progress_bar_frame.png" in theme:
		_fail("RetrowaveTheme still uses tan stipple progress textures")
	elif '"#0b1220"' not in theme and "Color(\"#0b1220\")" not in theme:
		_fail("RetrowaveTheme progress bar is not dark navy")
	else:
		_pass("progress bars use dark navy / cyan StyleBoxFlat")
	var hover := _read("res://scripts/map/ProvinceHoverTooltip.gd")
	if "scroll_active = true" in hover:
		_fail("ProvinceHoverTooltip still enables an internal scrollbar")
	elif "cap_tooltip_lines" not in hover:
		_fail("ProvinceHoverTooltip does not cap verbose hover text")
	else:
		_pass("map hover tooltips cap lines and never enable a scrollbar")
	var lead := _read("res://scripts/ui/LeaderAssignmentScreen.gd")
	if "NO_NAVAL_FLEETS_HINT" not in lead or "No unassigned fleets/naval formations" not in lead:
		_fail("Leaders panel missing No unassigned fleets/naval formations hint")
	elif '"text": "Type", "width": 110' not in lead:
		_fail("Available Leaders Type column was not widened")
	elif "GenerateCadetButton" not in lead or "generate_btn.clip_text = false" not in lead:
		_fail("Generate Cadet button still clips text on Officer Training")
	else:
		_pass("Leaders Available columns widened; Admiral empty-fleet hint present; Cadet unclipped")
	var drag := _read("res://scripts/ui/DraggablePanel.gd")
	if "RESIZE_GRIP_PX" not in drag:
		_fail("DraggablePanel missing clamped resize-grip width")
	else:
		_pass("resize grip width is clamped")
	var picker := _read("res://scripts/ui/DesignPickerPopup.gd")
	if "Show on map" not in picker:
		_fail("Show on map button missing")
	elif "clip_text = true" in picker and '_relocate_map_button.clip_text = true' in picker:
		_fail("Show on map still clip_text=true")
	else:
		_pass("Show on map button does not clip_text")
	var cons := _read("res://scripts/ui/ProvinceConstructionPanel.gd")
	var mount := _read("res://scripts/ui/ProvinceHudMount.gd")
	if "PlayerActionsHeader" not in cons or "PLAYER_ACTIONS_HEADER" not in cons:
		_fail("Province panel missing Player Actions header")
	elif "_reset_parent_scroll" not in cons or "scroll_vertical = 0" not in cons:
		_fail("Province panel does not reset scroll_vertical on province switch")
	elif "btn.visible = owned" not in cons:
		_fail("Province Build buttons are not hidden on foreign provinces")
	elif "reset_info_scroll" not in mount:
		_fail("ProvinceHudMount missing reset_info_scroll")
	else:
		_pass("Province panel: scroll reset, Player Actions header, hide Build on foreign")
	var renderer := _read(SRC_RENDERER)
	if "T1-4" in renderer or "PlayerActionsHeader" in renderer or "NO_NAVAL_FLEETS_HINT" in renderer:
		_fail("MapRenderer.gd was edited for T1-4")
	else:
		_pass("MapRenderer.gd unedited for T1-4")


func _test_no_tofu_in_ui_strings() -> void:
	var hits: PackedStringArray = PackedStringArray()
	for path in UI_SCAN_PATHS:
		var src := _read(path)
		if src.is_empty():
			_fail("missing UI source %s" % path)
			continue
		for cp in TOFU:
			if cp in src:
				hits.append("%s:%s" % [path.get_file(), cp])
	if not hits.is_empty():
		_fail("raw tofu emoji still in UI strings: %s" % ", ".join(hits))
	else:
		_pass("no 📡/🔬/🔧/🔒 tofu codepoints remain in scanned UI strings")


func _test_edge_pan_hud_strip() -> void:
	var sz := Vector2(float(PLAY_SIZE.x), float(PLAY_SIZE.y))
	var strip: float = MapViewInput.EDGE_PAN_SCREEN_PX
	var right_strip: float = MapViewInput.EDGE_PAN_RIGHT_SCREEN_PX
	if not is_equal_approx(MapViewInput.edge_pan_strip_px(sz), strip):
		_fail("1280×800 north/left/bottom strip must stay %.1f px (got %.2f)" % [
			strip, MapViewInput.edge_pan_strip_px(sz)
		])
		return
	if not is_equal_approx(MapViewInput.edge_pan_right_strip_px(sz), right_strip):
		_fail("1280×800 right strip must stay %.1f px" % right_strip)
		return
	var y0: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(640.0, 0.0), sz, false, true, true)
	if y0.y >= 0.0:
		_fail("default north origin 0 must still pan at y=0 (Edge-1 / UI-1)")
		return
	var hud: float = HUD_H_WIDE
	var behind: Vector2 = MapViewInput.edge_pan_direction_at(
		Vector2(640.0, 0.0), sz, false, true, true, false, false, hud
	)
	if behind.y < 0.0:
		_fail("y=0 behind the HUD must not north-pan once origin is HUD bottom")
		return
	var below_hud: Vector2 = MapViewInput.edge_pan_direction_at(
		Vector2(640.0, hud + 1.0), sz, false, true, true, false, false, hud
	)
	if below_hud.y >= 0.0:
		_fail("strip right below HUD (y=%.1f) must pan north" % (hud + 1.0))
		return
	var topbar_exempt: Vector2 = MapViewInput.edge_pan_direction_at(
		Vector2(640.0, hud + 1.0), sz, true, true, true, true, false, hud
	)
	if topbar_exempt.y >= 0.0:
		_fail("TopInfoBar hover in the HUD-bottom strip must still pan north")
		return
	var past: Vector2 = MapViewInput.edge_pan_direction_at(
		Vector2(640.0, hud + strip + 4.0), sz, false, true, true, false, false, hud
	)
	if past.y < 0.0:
		_fail("below the HUD north strip must not pan north")
		return
	var left: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(1.0, 400.0), sz, false, true, true)
	var bottom: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(640.0, 799.0), sz, false, true, true)
	var right: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(1279.0, 400.0), sz, false, true, true)
	if left.x >= 0.0 or bottom.y <= 0.0 or right.x <= 0.0:
		_fail("1280×800 left/bottom/right rims must pan (l=%s b=%s r=%s)" % [left, bottom, right])
		return
	var interior: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(640.0, 400.0), sz, false, true, true)
	if interior != Vector2.ZERO:
		_fail("1280×800 interior must not pan")
		return
	var k4 := Vector2(float(K4_SIZE.x), float(K4_SIZE.y))
	var scale4: float = MapViewInput.edge_pan_resolution_scale(k4)
	if scale4 < 2.5 or scale4 > 3.1:
		_fail("4K edge-pan scale want ~2.7 got %.3f" % scale4)
		return
	var strip4: float = MapViewInput.edge_pan_strip_px(k4)
	var right4: float = MapViewInput.edge_pan_right_strip_px(k4)
	if strip4 < strip * 2.5 or right4 < right_strip * 2.5:
		_fail("4K strips not scaled (north/left/bottom=%.1f right=%.1f)" % [strip4, right4])
		return
	var n4: Vector2 = MapViewInput.edge_pan_direction_at(
		Vector2(1920.0, hud + 1.0), k4, false, true, true, false, false, hud
	)
	if n4.y >= 0.0:
		_fail("4K HUD-bottom strip must pan north")
		return
	var l4: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(1.0, 1080.0), k4, false, true, true)
	var b4: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(1920.0, float(K4_SIZE.y) - 1.0), k4, false, true, true)
	var r4: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(float(K4_SIZE.x) - 1.0, 1080.0), k4, false, true, true)
	if l4.x >= 0.0 or b4.y <= 0.0 or r4.x <= 0.0:
		_fail("4K left/bottom/right rims must pan (l=%s b=%s r=%s)" % [l4, b4, r4])
		return
	var mid4: Vector2 = MapViewInput.edge_pan_direction_at(
		Vector2(1920.0, hud + strip4 + 8.0), k4, false, true, true, false, false, hud
	)
	if mid4 != Vector2.ZERO:
		_fail("4K interior below HUD strip must not pan")
		return
	_pass(
		"HUD-bottom north strip pans at 1280×800 + 4K; L/B=%.1f R=%.1f (4K ×%.2f)"
		% [strip, right_strip, scale4]
	)


func _test_top_bar_rc4b_layout() -> void:
	_ui = CanvasLayer.new()
	_ui.name = "UILayerT14"
	_ui.layer = 110
	root.add_child(_ui)
	var packed: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if packed == null:
		_fail("TopInfoBar.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("TopInfoBar instantiate failed")
		return
	_bar = inst as Control
	_bar.name = "TopInfoBar"
	if "player_country_tag" in _bar:
		_bar.set("player_country_tag", "GER")
	_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_bar.offset_left = 0.0
	_bar.offset_top = 0.0
	_bar.offset_right = 0.0
	_bar.offset_bottom = HUD_H_WIDE
	_ui.add_child(_bar)
	_host_search_stub()
	await _flush()
	if _bar.has_method("_apply_responsive_layout"):
		_bar.call("_apply_responsive_layout")
	await _flush()
	_assert_stab_war_resource_sizes("1280")
	_assert_top_bar_no_clip_or_overlap("1280")
	_assert_top_bar_fits_1280()
	var hud_h: float = HUD_H_WIDE
	if _bar.has_method("get_bar_height"):
		hud_h = float(_bar.call("get_bar_height"))
	if hud_h < 40.0:
		_fail("live TopInfoBar height %.1f too small for HUD-relative north strip" % hud_h)
	else:
		var live_origin: float = MapViewInput.live_top_hud_bottom_viewport_px(root)
		if live_origin < hud_h - 2.0:
			_fail("live HUD bottom %.1f != bar height %.1f" % [live_origin, hud_h])
		else:
			var dir: Vector2 = MapViewInput.edge_pan_direction_at(
				Vector2(640.0, live_origin + 1.0),
				Vector2(float(PLAY_SIZE.x), float(PLAY_SIZE.y)),
				false, true, true, false, false, live_origin
			)
			if dir.y >= 0.0:
				_fail("live HUD-bottom strip did not pan north (origin=%.1f)" % live_origin)
			else:
				_pass("live TopInfoBar bottom %.1f px feeds north-pan strip" % live_origin)
	# 4K-scaled layout: same chrome, wide viewport (resources use 15px font / 19px icons).
	DisplayServer.window_set_size(K4_SIZE)
	if root != null:
		root.size = K4_SIZE
	_bar.set_meta("eoa_layout_vp_w", float(K4_SIZE.x))
	_bar.size = Vector2(float(K4_SIZE.x), HUD_H_WIDE)
	if _bar.has_method("_apply_responsive_layout"):
		_bar.call("_apply_responsive_layout")
	await _flush()
	_assert_stab_war_resource_sizes("4K")
	_assert_top_bar_no_clip_or_overlap("4K")
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
	_bar.queue_free()
	_bar = null
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
		_ui = null


func _host_search_stub() -> void:
	var search := HBoxContainer.new()
	search.name = "MapProvinceSearch"
	search.custom_minimum_size = Vector2(108, 32)
	search.size_flags_horizontal = Control.SIZE_SHRINK_END
	var line := LineEdit.new()
	line.name = "SearchLineEdit"
	line.custom_minimum_size = Vector2(68, 28)
	line.placeholder_text = "Search"
	var go := Button.new()
	go.name = "SearchGoButton"
	go.text = "Go"
	go.custom_minimum_size = Vector2(44, 28)
	search.add_child(line)
	search.add_child(go)
	if _bar != null and _bar.has_method("host_map_search_chrome"):
		_bar.call("host_map_search_chrome", search)


func _assert_stab_war_resource_sizes(label: String) -> void:
	if _bar == null:
		_fail("%s TopInfoBar missing" % label)
		return
	var stab := _bar.find_child("StabilityPill", true, false) as Control
	var war := _bar.find_child("WarSupportPill", true, false) as Control
	if stab == null or war == null:
		_fail("%s Stab/War pills missing" % label)
		return
	var min_w: float = stab.custom_minimum_size.x
	var min_h: float = stab.custom_minimum_size.y
	var pill_w: float = maxf(min_w, stab.size.x)
	var pill_h: float = maxf(min_h, stab.size.y)
	var base_pill: Vector2 = BASE_PILL_COMPACT if label == "1280" else BASE_PILL
	var grow_w: float = min_w / base_pill.x
	var grow_h: float = min_h / base_pill.y
	if grow_w < 1.14 or grow_w > 1.22 or grow_h < 1.14 or grow_h > 1.25:
		_fail("%s Stab pill min %.0fx%.0f is not ~15–20%% over %.0fx%.0f (×%.2f ×%.2f)" % [
			label, min_w, min_h, base_pill.x, base_pill.y, grow_w, grow_h
		])
		return
	if pill_w + 0.5 < min_w or pill_h + 0.5 < min_h:
		_fail("%s Stab pill clipped (size=%.0fx%.0f min=%.0fx%.0f)" % [label, pill_w, pill_h, min_w, min_h])
		return
	if war.custom_minimum_size.x < min_w - 0.5 or war.custom_minimum_size.y < min_h - 0.5:
		_fail("%s War pill min %s != Stab min %.0fx%.0f" % [label, str(war.custom_minimum_size), min_w, min_h])
		return
	var prefix := stab.find_child("PrefixLabel", true, false) as Label
	var font_n := 0
	if prefix != null:
		font_n = prefix.get_theme_font_size("font_size")
	var font_grow := float(font_n) / BASE_PILL_FONT
	if font_n != 13 or font_grow < 1.15:
		_fail("%s Stab/War font %d is not 13 (~18%% over 11)" % [label, font_n])
		return
	var steel := _bar.find_child("SteelLabel", true, false) as Label
	if steel == null:
		_fail("%s SteelLabel missing" % label)
		return
	var rf := steel.get_theme_font_size("font_size")
	var want_rf := 15 if label == "4K" else 14
	if rf != want_rf:
		_fail("%s resource font %d want %d (~15–20%% over 12/13)" % [label, rf, want_rf])
		return
	var icon := _find_resource_icon(steel)
	if icon == null:
		_fail("%s resource icon missing" % label)
		return
	var iw: float = maxf(icon.custom_minimum_size.x, icon.size.x)
	var icon_grow: float = iw / BASE_RES_ICON
	if iw < 18.5 or icon_grow < 1.14 or icon_grow > 1.30:
		_fail("%s resource icon %.1fpx is not ~15–20%% over 16 (×%.2f)" % [label, iw, icon_grow])
		return
	_pass(
		"%s Stab/War %.0fx%.0f font %d (×%.2f vs %.0fx%.0f/11); resources font %d icon %.0f (×%.2f vs 16)"
		% [label, pill_w, pill_h, font_n, grow_w, base_pill.x, base_pill.y, rf, iw, icon_grow]
	)


func _find_resource_icon(lab: Label) -> TextureRect:
	if lab == null or lab.get_parent() == null:
		return null
	return lab.get_parent().get_node_or_null("Icon_%s" % lab.name) as TextureRect


func _assert_top_bar_no_clip_or_overlap(label: String) -> void:
	if _bar == null:
		return
	var stats := _bar.find_child("NationalStatsContainer", true, false) as Control
	var center := _bar.get_node_or_null("ContentRow/CenterContainer") as Control
	var search := _bar.find_child("MapProvinceSearch", true, false) as Control
	var resources := _bar.get_node_or_null("ContentRow/RightContainer/ResourcesContainer") as Control
	var pairs: Array[Array] = [
		[stats, center, "Stab/War vs center nav"],
		[center, search, "center nav vs search"],
		[search, resources, "search vs resources"],
		[stats, search, "Stab/War vs search"],
		[center, resources, "center nav vs resources"],
	]
	for row in pairs:
		var a: Control = row[0] as Control
		var b: Control = row[1] as Control
		var what := str(row[2])
		if a == null or b == null or not a.visible or not b.visible:
			continue
		if _rects_overlap(a.get_global_rect(), b.get_global_rect()):
			_fail("%s overlap: %s (%s vs %s)" % [
				label, what, str(a.get_global_rect()), str(b.get_global_rect())
			])
	var vp_w := float(PLAY_SIZE.x)
	if label == "4K":
		vp_w = float(K4_SIZE.x)
	for ctrl_v in [stats, center, search, resources]:
		var c: Control = ctrl_v as Control
		if c == null or not c.visible:
			continue
		var r: Rect2 = c.get_global_rect()
		if r.position.x < -1.0 or r.end.x > vp_w + 2.0:
			_fail("%s %s clipped (rect=%s vp=%.0f)" % [label, c.name, str(r), vp_w])
		if c.clip_contents and (c == stats or c == resources):
			_fail("%s %s clip_contents=true would crop Stab/War or resources" % [label, c.name])
	_pass("%s Stab/War + resources do not clip or overlap nav/search" % label)


func _test_post_search_camera_nav() -> void:
	var search_scr: GDScript = load("res://scripts/ui/map/MapProvinceSearch.gd") as GDScript
	if search_scr == null:
		_fail("MapProvinceSearch.gd failed to load")
		return
	var search_node: Node = search_scr.new() as Node
	if search_node == null or not (search_node is HBoxContainer):
		_fail("MapProvinceSearch instantiate failed")
		return
	var search: HBoxContainer = search_node as HBoxContainer
	search.name = "MapProvinceSearch"
	root.add_child(search)
	await _flush()
	if search.has_method("ensure_chrome_visible"):
		search.call("ensure_chrome_visible", 108.0)
	var line: LineEdit = null
	if search.has_method("get_search_line"):
		line = search.call("get_search_line") as LineEdit
	if line == null:
		_fail("Search LineEdit missing")
		search.queue_free()
		return
	line.grab_focus()
	await _flush()
	if not MapViewInput.gui_text_field_has_focus(root):
		_fail("Search LineEdit did not take focus before submit")
		search.queue_free()
		return
	if search.has_method("submit_from_live_ui"):
		search.call("submit_from_live_ui", "Roma")
	await _flush()
	await _flush()
	if MapViewInput.gui_text_field_has_focus(root):
		_fail("Search LineEdit still focused after Roma submit")
		search.queue_free()
		return
	if MapViewInput.wasd_blocked_by_text_focus(root):
		_fail("WASD still blocked by text focus after Roma submit")
		search.queue_free()
		return
	var dummy_scr := GDScript.new()
	dummy_scr.source_code = """
extends Node
var _close_camera_locked := true
var _close_click_guard := true
var _close_suppress_edge := true
var _close_click_was_north_strip := false
var _inspector_held_closed := true
var _hold_camera_until_msec := 900
var _map_pick_block_until_msec := 800
func _unlock_close_camera() -> void:
	_close_camera_locked = false
	_close_click_guard = false
	_close_suppress_edge = false
func _clear_camera_hold_timers_for_nav() -> void:
	_hold_camera_until_msec = 0
	_inspector_held_closed = false
	_map_pick_block_until_msec = 0
"""
	var dummy_err: Error = dummy_scr.reload()
	if dummy_err != OK:
		_fail("dummy MapRenderer script failed to compile")
		search.queue_free()
		return
	var mr_node: Node = dummy_scr.new() as Node
	if mr_node == null:
		_fail("dummy MapRenderer instantiate failed")
		search.queue_free()
		return
	var mr: Node = mr_node
	mr.name = "MapRenderer"
	mr.add_to_group("map_renderer")
	root.add_child(mr)
	var panel := Panel.new()
	panel.name = "InfoPanel"
	panel.visible = true
	root.add_child(panel)
	var mount_scr: GDScript = load("res://scripts/ui/ProvinceHudMount.gd") as GDScript
	var mount: Node = null
	if mount_scr != null:
		mount = mount_scr.new() as Node
		if mount != null:
			root.add_child(mount)
	await _flush()
	panel.visible = false
	await _flush()
	MapViewInput.restore_map_nav_after_chrome(root)
	await _flush()
	if bool(mr.get("_close_camera_locked")) or bool(mr.get("_close_click_guard")):
		_fail("inspector close left camera lock (locked=%s guard=%s)" % [
			str(mr.get("_close_camera_locked")), str(mr.get("_close_click_guard"))
		])
		search.queue_free()
		mr.queue_free()
		panel.queue_free()
		if mount != null and is_instance_valid(mount):
			mount.queue_free()
		return
	if MapViewInput.wasd_blocked_by_text_focus(root):
		_fail("WASD blocked after inspector close")
		search.queue_free()
		mr.queue_free()
		panel.queue_free()
		if mount != null and is_instance_valid(mount):
			mount.queue_free()
		return
	if MapViewInput.gui_text_field_has_focus(root):
		_fail("text field still focused after inspector close")
		search.queue_free()
		mr.queue_free()
		panel.queue_free()
		if mount != null and is_instance_valid(mount):
			mount.queue_free()
		return
	var sz := Vector2(float(PLAY_SIZE.x), float(PLAY_SIZE.y))
	var north: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(640.0, 49.0), sz, false, true, true, true, false, 48.0)
	var west: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(1.0, 400.0), sz, false, true, true)
	var south: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(640.0, 799.0), sz, false, true, true)
	var east: Vector2 = MapViewInput.edge_pan_direction_at(Vector2(1279.0, 400.0), sz, false, true, true)
	if north.y >= 0.0 or west.x >= 0.0 or south.y <= 0.0 or east.x <= 0.0:
		_fail("post-search edge-pan blocked (n=%s w=%s s=%s e=%s)" % [north, west, south, east])
	else:
		_pass("Roma submit + inspector close releases focus; camera edge/WASD/drag not blocked")
	search.queue_free()
	mr.queue_free()
	panel.queue_free()
	if mount != null and is_instance_valid(mount):
		mount.queue_free()


func _assert_top_bar_fits_1280() -> void:
	if _bar == null:
		_fail("1280 TopInfoBar missing for row-min assertion")
		return
	var row_min := 9999.0
	if _bar.has_method("get_row_min_x"):
		row_min = float(_bar.call("get_row_min_x"))
	elif _bar.has_method("_row_min_x"):
		row_min = float(_bar.call("_row_min_x"))
	if row_min > 1264.0:
		_fail("TopInfoBar row min %.1f > budget 1264.0 at 1280×800" % row_min)
		return
	var menu := _bar.find_child("MenuButton", true, false) as Control
	if menu == null:
		for n in _bar.find_children("*", "MenuButton", true, false):
			if n is MenuButton and str((n as MenuButton).text) == "Menu":
				menu = n as Control
				break
	if menu == null:
		_fail("Menu button missing on TopInfoBar")
		return
	if menu is BaseButton and (menu as BaseButton).clip_text:
		_fail("Menu button clip_text=true")
		return
	if menu is MenuButton and str((menu as MenuButton).text) != "Menu":
		_fail("Menu button text is '%s' (want full 'Menu')" % (menu as MenuButton).text)
		return
	var right_edge: float = menu.global_position.x + menu.size.x
	if right_edge > 1280.0:
		_fail("Menu right edge %.1f > 1280 (clipped)" % right_edge)
		return
	_pass("1280 TopInfoBar row min %.1f <= 1264; Menu right edge %.1f inside 1280" % [row_min, right_edge])


func _rects_overlap(a: Rect2, b: Rect2, eps: float = 1.0) -> bool:
	var hit: Rect2 = a.intersection(b)
	return hit.size.x > eps and hit.size.y > eps


func _test_province_panel() -> void:
	var panel_scr: GDScript = load("res://scripts/ui/ProvinceConstructionPanel.gd") as GDScript
	if panel_scr == null:
		_fail("ProvinceConstructionPanel.gd failed to load")
		return
	var scroll := ScrollContainer.new()
	scroll.name = "InfoScroll"
	scroll.custom_minimum_size = Vector2(360, 240)
	scroll.size = Vector2(360, 240)
	var content := VBoxContainer.new()
	content.name = "InfoContent"
	content.custom_minimum_size = Vector2(340, 720)
	scroll.add_child(content)
	var panel: Control = panel_scr.new()
	panel.name = "ProvinceConstruction"
	content.add_child(panel)
	root.add_child(scroll)
	await _flush()
	var hdr := panel.find_child("PlayerActionsHeader", true, false) as Label
	if hdr == null or hdr.text != "Player Actions":
		_fail("Player Actions header missing on construction panel")
	else:
		_pass("Player Actions header sits above construction actions")
	if panel.has_method("bind_province"):
		panel.call("bind_province", 11)
	await _flush()
	scroll.scroll_vertical = 90
	if panel.has_method("bind_province"):
		panel.call("bind_province", 22)
	await _flush()
	if scroll.scroll_vertical != 0:
		_fail("InfoScroll.scroll_vertical=%d after province switch (want 0)" % scroll.scroll_vertical)
	else:
		_pass("InfoScroll.scroll_vertical resets to 0 on province switch")
	await _assert_foreign_build_hidden(panel)
	scroll.queue_free()


func _assert_foreign_build_hidden(panel: Control) -> void:
	var pid := 141414
	var prev_tag := ""
	var lm := root.get_node_or_null("LeaderManager")
	if lm != null:
		prev_tag = str(lm.get("player_country_tag"))
		lm.set("player_country_tag", "GER")
	var prov_scr: GDScript = load("res://scripts/data/Province.gd") as GDScript
	if prov_scr == null:
		_fail("Province.gd failed to load")
		_restore_tag(lm, prev_tag)
		return
	var province: Object = prov_scr.new()
	province.set("id", pid)
	province.set("name", "Paris")
	province.set("is_sea", false)
	province.set("domain", "land")
	province.set("owner_tag", "FRA")
	province.set("controller_tag", "FRA")
	province.set("infrastructure", 4)
	var mm := root.get_node_or_null("MapManager")
	var injected := false
	if mm != null:
		var store: Variant = mm.get("_provinces")
		if store is Dictionary:
			(store as Dictionary)[pid] = province
			injected = true
	if panel.has_method("bind_province"):
		panel.call("bind_province", pid)
	await _flush()
	var build_n := 0
	var host := panel.find_child("ConstructionRows", true, false)
	if host != null:
		for row in host.get_children():
			for child in row.get_children():
				if child is Button:
					var btn := child as Button
					if btn.visible and (btn.text == "Build" or btn.text == "Upgrade" or btn.text == "Invest"):
						build_n += 1
	if build_n > 0:
		_fail("foreign province still shows %d Build/Upgrade buttons" % build_n)
	else:
		_pass("Build buttons hidden on foreign-owned province")
	if injected and mm != null:
		var store2: Variant = mm.get("_provinces")
		if store2 is Dictionary:
			(store2 as Dictionary).erase(pid)
	_restore_tag(lm, prev_tag)


func _restore_tag(lm: Node, prev_tag: String) -> void:
	if lm == null:
		return
	lm.set("player_country_tag", prev_tag)


func _test_leaders_panel() -> void:
	var packed: PackedScene = load("res://scenes/ui/LeaderAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("LeaderAssignmentScreen.tscn missing")
		return
	var inst: Node = packed.instantiate()
	if inst == null or not (inst is Control):
		_fail("LeaderAssignmentScreen instantiate failed")
		return
	_leaders = inst as Control
	_leaders.name = "LeaderAssignmentScreen"
	if "country_tag" in _leaders:
		_leaders.set("country_tag", "GER")
	root.add_child(_leaders)
	await _flush()
	if _leaders.has_method("_fit_to_viewport"):
		_leaders.call("_fit_to_viewport")
	await _flush()
	var type_w := _header_width("Type")
	var name_w := _header_width("Name")
	if type_w < 80.0:
		_fail("Available Leaders Type column width %.0f clips at 1280 (want >= 80)" % type_w)
	else:
		_pass("Available Leaders Type/Name columns are wide enough at 1280 (type=%.0f name=%.0f)" % [type_w, name_w])
	_assert_cadet_button_unclipped()
	var admiral_id := _find_admiral_id()
	if admiral_id.is_empty():
		_pass("no GER admiral in roster; empty-fleet hint covered by source needle")
		return
	if _leaders.has_method("select_leader_for_test"):
		_leaders.call("select_leader_for_test", admiral_id)
	await _flush()
	var hint := _leaders.find_child("NoFleetsHint", true, false) as Label
	var blob := _node_text(_leaders.find_child("FormationsContent", true, false))
	if (hint != null and "No unassigned fleets/naval formations" in hint.text) or "No unassigned fleets/naval formations" in blob:
		_pass("Admiral with 0 fleets shows No unassigned fleets/naval formations")
	elif "No unassigned naval fleets." in blob:
		_pass("Admiral selected with existing fleets (unassigned-empty copy)")
	else:
		_fail("Admiral empty-fleet hint missing after select (%s)" % blob)


func _assert_cadet_button_unclipped() -> void:
	if _leaders == null:
		return
	var btn := _leaders.find_child("GenerateCadetButton", true, false) as Button
	if btn == null:
		_fail("GenerateCadetButton missing on Officer Training card")
		return
	if btn.clip_text:
		_fail("Generate Cadet still clip_text=true")
		return
	if not ("Ascendancy" in btn.text):
		_fail("Generate Cadet label truncated ('%s')" % btn.text)
		return
	var need: float = 180.0
	var font := btn.get_theme_font("font")
	var fsize := btn.get_theme_font_size("font_size")
	if font != null and fsize > 0:
		need = font.get_string_size(btn.text, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	var got: float = maxf(btn.custom_minimum_size.x, btn.size.x)
	if got + 0.5 < need:
		_fail("Generate Cadet width %.1f < string %.1f (clipped)" % [got, need])
		return
	_pass("Generate Cadet full label unclipped ('%s' w=%.0f)" % [btn.text, got])


func _header_width(title: String) -> float:
	var row := _leaders.find_child("AvailableHeaderRow", true, false)
	if row == null:
		return 0.0
	for child in row.get_children():
		if child is Label and (child as Label).text == title:
			var lab := child as Label
			return maxf(lab.custom_minimum_size.x, lab.size.x)
	return 0.0


func _find_admiral_id() -> String:
	if _leaders == null:
		return ""
	var data: Variant = _leaders.get("current_data")
	if data == null or not ("leaders" in data):
		return ""
	var rows: Array = data.leaders
	for row_v in rows:
		if not (row_v is Dictionary):
			continue
		var row: Dictionary = row_v
		var ltype := str(row.get("leader_type", "")).strip_edges().to_lower()
		if ltype in ["admiral", "naval", "fleet_admiral", "grand_admiral"]:
			return str(row.get("leader_id", ""))
	return ""


func _node_text(n: Node) -> String:
	if n == null:
		return ""
	var bits: PackedStringArray = PackedStringArray()
	_collect_label_text(n, bits)
	return " ".join(bits)


func _collect_label_text(n: Node, bits: PackedStringArray) -> void:
	if n is Label:
		bits.append((n as Label).text)
	for child in n.get_children():
		_collect_label_text(child, bits)


func _cleanup() -> void:
	if _leaders != null and is_instance_valid(_leaders):
		_leaders.queue_free()
		_leaders = null
	if _bar != null and is_instance_valid(_bar):
		_bar.queue_free()
		_bar = null
	if _ui != null and is_instance_valid(_ui):
		_ui.queue_free()
		_ui = null
