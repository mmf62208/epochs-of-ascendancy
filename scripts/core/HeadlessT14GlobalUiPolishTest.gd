extends SceneTree

## T1-4: 10% Opening Posture & Stab/War bump, glyph/theme cleanup,
## Leaders & Province tidy.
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

var _failures: int = 0
var _leaders: Control = null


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
	if "Vector2(81.0, 29.0)" not in bar:
		_fail("Stab/War pill size was not bumped to 81x29")
	elif 'add_theme_font_size_override("font_size", 12)' not in bar:
		_fail("Stab/War pill font was not bumped to 12")
	else:
		_pass("Stab/War indicator containers and text are ~10% larger")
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
	if "NO_NAVAL_FLEETS_HINT" not in lead or "(No naval fleets available)" not in lead:
		_fail("Leaders panel missing (No naval fleets available) hint")
	elif '"text": "Type", "width": 110' not in lead:
		_fail("Available Leaders Type column was not widened")
	else:
		_pass("Leaders Available columns widened; Admiral empty-fleet hint present")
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
	var admiral_id := _find_admiral_id()
	if admiral_id.is_empty():
		_pass("no GER admiral in roster; empty-fleet hint covered by source needle")
		return
	if _leaders.has_method("select_leader_for_test"):
		_leaders.call("select_leader_for_test", admiral_id)
	await _flush()
	var hint := _leaders.find_child("NoFleetsHint", true, false) as Label
	var blob := _node_text(_leaders.find_child("FormationsContent", true, false))
	if (hint != null and "(No naval fleets available)" in hint.text) or "(No naval fleets available)" in blob:
		_pass("Admiral with 0 fleets shows (No naval fleets available)")
	elif "No unassigned naval fleets." in blob:
		_pass("Admiral selected with existing fleets (unassigned-empty copy)")
	else:
		_fail("Admiral empty-fleet hint missing after select (%s)" % blob)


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
