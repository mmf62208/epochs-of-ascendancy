extends SceneTree

## UI Scale + Text Size / Readability + HUD non-overlap (unit card vs minimap,
## hint banner vs Province panel). Does not load WorldMap / 3520 polygons.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessUiScaleReadabilityTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const QHD_SIZE := Vector2i(2560, 1440)
const K4_SIZE := Vector2i(3840, 2160)
const FLUSH_FRAMES := 4
const OVERLAP_PRESETS: PackedStringArray = ["auto", "85", "100", "125", "150"]
const SRC_RENDERER := "res://scripts/map/MapRenderer.gd"

var _failures: int = 0


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessUiScaleReadabilityTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessUiScaleReadabilityTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessUiScaleReadabilityTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessUiScaleReadabilityTest: ", msg)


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
	UiScaleSettings.reset_for_test()
	UiTextScale.reset_for_test()
	_test_source_needles()
	_test_auto_formula()
	_test_manual_presets()
	_test_scale_persistence()
	_test_live_scale_apply()
	_test_text_size_floors()
	_test_text_size_persistence()
	_test_tooltip_floors()
	_test_settings_rows()
	_test_construction_bonus_column()
	await _test_unit_card_minimap_overlap()
	await _test_hint_vs_province_panel()
	_restore_native_scale()


func _test_source_needles() -> void:
	if not ResourceLoader.exists("res://scripts/ui/UiScaleSettings.gd"):
		_fail("UiScaleSettings.gd missing")
	else:
		_pass("UiScaleSettings.gd present")
	if not ResourceLoader.exists("res://scripts/ui/HudBottomLayout.gd"):
		_fail("HudBottomLayout.gd missing")
	else:
		_pass("HudBottomLayout.gd present")
	if not ResourceLoader.exists("res://scripts/ui/ProvinceConstructionReadability.gd"):
		_fail("ProvinceConstructionReadability.gd missing")
	else:
		_pass("ProvinceConstructionReadability.gd present")
	var hint := _read("res://scripts/ui/HudHintLayout.gd")
	if "_info_panel_right" not in hint:
		_fail("HudHintLayout does not shift for an open InfoPanel")
	else:
		_pass("HudHintLayout shifts the hint banner around InfoPanel")
	var renderer := _read(SRC_RENDERER)
	if renderer.is_empty():
		_fail("MapRenderer.gd missing")
	elif "Available Constructions:" not in renderer:
		_fail("MapRenderer Available Constructions picker missing (read-only check)")
	else:
		_pass("MapRenderer Available Constructions still present (unedited)")
	var theme := _read("res://scripts/ui/RetrowaveTheme.gd")
	if "style_bonus_label" not in theme or "refresh_tooltip_theme" not in theme:
		_fail("RetrowaveTheme missing bonus/tooltip readability helpers")
	else:
		_pass("RetrowaveTheme readability helpers present")


func _test_auto_formula() -> void:
	var a1280 := UiScaleSettings.compute_auto_factor(Vector2(1280, 800), 1.0)
	var a1080 := UiScaleSettings.compute_auto_factor(Vector2(1920, 1080), 1.0)
	var a1440 := UiScaleSettings.compute_auto_factor(Vector2(2560, 1440), 1.0)
	var a4k := UiScaleSettings.compute_auto_factor(Vector2(3840, 2160), 1.0)
	var a_dpi := UiScaleSettings.compute_auto_factor(Vector2(1920, 1080), 1.5)
	if not is_equal_approx(a1280, 1.0):
		_fail("Auto at 1280×800 want 1.0 got %.4f" % a1280)
	elif not is_equal_approx(a1080, 1.0):
		_fail("Auto at 1920×1080 want 1.0 got %.4f" % a1080)
	elif a1440 < 1.32 or a1440 > 1.35:
		_fail("Auto at 2560×1440 want ~1.333 got %.4f" % a1440)
	elif not is_equal_approx(a4k, 2.0):
		_fail("Auto at 3840×2160 want 2.0 got %.4f" % a4k)
	elif a_dpi < 1.49 or a_dpi > 1.51:
		_fail("Auto at 1080p with DPI 1.5 want 1.5 got %.4f" % a_dpi)
	elif a4k <= a1440 or a1440 <= a1080:
		_fail("Auto scale is not strictly increasing 1080 < 1440 < 4K")
	else:
		_pass("Auto scale 1280/1080=1.0, 1440≈1.333, 4K=2.0, DPI 1.5")


func _test_manual_presets() -> void:
	var vp := Vector2(1280, 800)
	var want := {
		"85": 0.85,
		"100": 1.00,
		"115": 1.15,
		"125": 1.25,
		"140": 1.40,
		"150": 1.50,
	}
	for id in want.keys():
		var got := UiScaleSettings.factor_for_id(str(id), vp, 1.0)
		if not is_equal_approx(got, float(want[id])):
			_fail("preset %s want %.2f got %.4f" % [str(id), float(want[id]), got])
			return
	_pass("manual UI Scale presets 85/100/115/125/140/150")


func _test_scale_persistence() -> void:
	UiScaleSettings.set_id("125")
	if UiScaleSettings.get_id() != "125":
		_fail("set_id 125 did not stick in memory")
		return
	UiScaleSettings.reload_from_disk()
	if UiScaleSettings.get_id() != "125":
		_fail("UI Scale 125%% did not persist to %s" % UiScaleSettings.CFG_PATH)
	else:
		_pass("UI Scale persists 125% across reload")
	UiScaleSettings.set_id("auto")


func _test_live_scale_apply() -> void:
	if root == null or not (root is Window):
		_fail("root Window missing for live scale apply")
		return
	var win := root as Window
	UiScaleSettings.set_id("auto")
	var f1280 := UiScaleSettings.apply_to_window(win, Vector2(1280, 800), 1.0)
	if not is_equal_approx(f1280, 1.0):
		_fail("live Auto apply at 1280 want 1.0 got %.4f" % f1280)
		return
	if win.content_scale_mode != Window.CONTENT_SCALE_MODE_DISABLED:
		_fail("Auto 1.0 must keep CONTENT_SCALE_MODE_DISABLED so 1280 chrome is unclipped")
		return
	var f4k := UiScaleSettings.apply_to_window(win, Vector2(3840, 2160), 1.0)
	if not is_equal_approx(f4k, 2.0):
		_fail("live Auto apply at 4K want 2.0 got %.4f" % f4k)
		return
	if win.content_scale_size.x < 1900 or win.content_scale_size.x > 1940:
		_fail("4K Auto logical width want ~1920 got %d" % win.content_scale_size.x)
		return
	UiScaleSettings.set_id("150")
	var f150 := UiScaleSettings.apply_to_window(win, Vector2(1920, 1080), 1.0)
	if not is_equal_approx(f150, 1.5):
		_fail("live 150%% apply want 1.5 got %.4f" % f150)
		return
	_pass("UI Scale live-applies Auto/4K and 150% without restart")
	UiScaleSettings.set_id("auto")
	UiScaleSettings.apply_to_window(win, Vector2(1280, 800), 1.0)


func _test_text_size_floors() -> void:
	UiTextScale.set_text_size_id("standard")
	var std_floor := UiTextScale.secondary_floor()
	var std_sec := UiTextScale.secondary_px(10)
	var std_tip := UiTextScale.tooltip_px()
	UiTextScale.set_text_size_id("large")
	var large_floor := UiTextScale.secondary_floor()
	var large_sec := UiTextScale.secondary_px(10)
	var large_tip := UiTextScale.tooltip_px()
	UiTextScale.set_text_size_id("extra_large")
	var xl_floor := UiTextScale.secondary_floor()
	var xl_sec := UiTextScale.secondary_px(10)
	var xl_tip := UiTextScale.tooltip_px()
	if std_floor < 13 or std_sec < std_floor or std_tip < std_floor:
		_fail("Standard floor=%d sec=%d tip=%d want >=13" % [std_floor, std_sec, std_tip])
	elif large_floor < 16 or large_sec < 16 or large_tip < 16:
		_fail("Large floor=%d sec=%d tip=%d want >=16" % [large_floor, large_sec, large_tip])
	elif xl_floor < 18 or xl_sec < 18 or xl_tip < 18:
		_fail("Extra Large floor=%d sec=%d tip=%d want >=18" % [xl_floor, xl_sec, xl_tip])
	elif not (std_floor < large_floor and large_floor < xl_floor):
		_fail("floors are not strictly increasing %d/%d/%d" % [std_floor, large_floor, xl_floor])
	elif not (std_tip < large_tip and large_tip < xl_tip):
		_fail("tooltip floors are not strictly increasing %d/%d/%d" % [std_tip, large_tip, xl_tip])
	else:
		_pass(
			"Text Size floors Standard=%d Large=%d Extra Large=%d (strictly increasing)"
			% [std_floor, large_floor, xl_floor]
		)
	UiTextScale.set_text_size_id("standard")


func _test_text_size_persistence() -> void:
	UiTextScale.set_text_size_id("large")
	if UiTextScale.get_text_size_id() != "large":
		_fail("text size large did not stick in memory")
		return
	UiTextScale.reload_from_disk()
	if UiTextScale.get_text_size_id() != "large":
		_fail("Text Size Large did not persist")
	elif not is_equal_approx(UiTextScale.get_scale(), UiTextScale.SCALE_LARGE):
		_fail("Large text size scale want 1.15 got %.3f" % UiTextScale.get_scale())
	else:
		_pass("Text Size / Readability persists Large across reload")
	UiTextScale.set_text_size_id("extra_large")
	UiTextScale.reload_from_disk()
	if UiTextScale.get_text_size_id() != "extra_large":
		_fail("Text Size Extra Large did not persist")
	else:
		_pass("Text Size Extra Large persists")
	UiTextScale.set_text_size_id("standard")


func _test_tooltip_floors() -> void:
	RetrowaveTheme.install_tooltip_theme(self)
	var sizes: PackedStringArray = ["standard", "large", "extra_large"]
	var prev := 0
	for id in sizes:
		UiTextScale.set_text_size_id(id)
		RetrowaveTheme.refresh_tooltip_theme()
		var theme := ThemeDB.get_default_theme()
		if theme == null:
			_fail("default theme missing for tooltip floor")
			return
		var fs := int(theme.get_font_size("font_size", "TooltipLabel"))
		var floor_px := UiTextScale.secondary_floor()
		if fs < floor_px:
			_fail("TooltipLabel font_size=%d < floor %d at %s" % [fs, floor_px, id])
			return
		if fs < prev:
			_fail("TooltipLabel font shrank %d -> %d at %s" % [prev, fs, id])
			return
		prev = fs
	_pass("TooltipLabel font_size meets Standard/Large/Extra Large floors")
	UiTextScale.set_text_size_id("standard")
	RetrowaveTheme.refresh_tooltip_theme()


func _test_settings_rows() -> void:
	var parent := VBoxContainer.new()
	root.add_child(parent)
	var scale_row := UiScaleSettings.attach_settings_row(parent)
	var size_row := UiTextScale.attach_text_size_row(parent)
	var slider_row := UiTextScale.attach_settings_row(parent)
	if scale_row == null or scale_row.get_node_or_null("UiScaleOption") == null:
		_fail("UI Scale settings row missing")
	elif size_row == null or size_row.get_node_or_null("UiTextSizeOption") == null:
		_fail("Text Size / Readability settings row missing")
	elif slider_row == null or slider_row.get_node_or_null("UiTextScaleSlider") == null:
		_fail("legacy UI Text Size slider row missing")
	else:
		_pass("Settings hosts UI Scale + Text Size / Readability + slider")
	parent.queue_free()


func _test_construction_bonus_column() -> void:
	var host := VBoxContainer.new()
	host.name = "SpecialSitesContainer"
	root.add_child(host)
	var header := Label.new()
	header.text = "Available Constructions:"
	header.add_theme_font_size_override("font_size", 11)
	host.add_child(header)
	var row := HBoxContainer.new()
	host.add_child(row)
	var info := Label.new()
	info.text = "Port (Infra 1, 30 days, 50 PP)"
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(info)
	var bonus := Label.new()
	bonus.text = "  +10 Supply Throughput Bonus"
	bonus.add_theme_font_size_override("font_size", 9)
	bonus.modulate = Color(0.6, 0.9, 0.7)
	row.add_child(bonus)
	var btn := Button.new()
	btn.text = "Build"
	row.add_child(btn)
	var sizes: PackedStringArray = ["standard", "large", "extra_large"]
	var prev := 0
	for id in sizes:
		UiTextScale.set_text_size_id(id)
		ProvinceConstructionReadability.polish_container(host)
		var polished := row.get_node_or_null("ConstructionBonusLabel") as Label
		if polished == null:
			_fail("bonus column was not named ConstructionBonusLabel at %s" % id)
			host.queue_free()
			return
		var fs := int(polished.get_theme_font_size("font_size"))
		var floor_px := UiTextScale.secondary_floor()
		if fs < floor_px:
			_fail("Available Constructions bonus font=%d < floor %d at %s" % [fs, floor_px, id])
			host.queue_free()
			return
		if fs < prev:
			_fail("bonus font shrank %d -> %d at %s" % [prev, fs, id])
			host.queue_free()
			return
		prev = fs
	_pass("Available Constructions green bonus column meets Standard/Large/XL floors")
	UiTextScale.set_text_size_id("standard")
	host.queue_free()


func _test_unit_card_minimap_overlap() -> void:
	var sizes: Array[Vector2i] = [PLAY_SIZE, K4_SIZE]
	for vp in sizes:
		DisplayServer.window_set_size(vp)
		if root != null:
			root.size = vp
		await _flush()
		for preset in OVERLAP_PRESETS:
			var factor := UiScaleSettings.factor_for_id(preset, Vector2(vp), 1.0)
			if not await _assert_card_minimap(vp, factor, preset):
				_restore_native_scale()
				return
	_pass("unit card vs minimap: zero overlap at 1280 and 4K across Auto/85/100/125/150")
	_restore_native_scale()


func _assert_card_minimap(vp: Vector2i, factor: float, preset: String) -> bool:
	var host := Control.new()
	host.name = "HudBottomHost"
	host.size = Vector2(vp)
	host.custom_minimum_size = Vector2(vp)
	host.set_anchors_preset(Control.PRESET_TOP_LEFT)
	root.add_child(host)
	var mini := PanelContainer.new()
	mini.name = "MapMinimap"
	mini.custom_minimum_size = Vector2(180.0 * factor, 100.0 * factor)
	mini.size = mini.custom_minimum_size
	mini.visible = true
	host.add_child(mini)
	var card := PanelContainer.new()
	card.name = "UnitDetailPopup"
	card.set_meta("unit_card_dock", true)
	card.custom_minimum_size = Vector2(320.0 * factor, 220.0 * maxf(1.0, factor))
	card.size = card.custom_minimum_size
	card.visible = true
	host.add_child(card)
	await _flush()
	HudBottomLayout.apply_in_tree(self)
	await _flush()
	var a := card.get_global_rect()
	var b := mini.get_global_rect()
	var label := "%dx%d %s×%.2f" % [vp.x, vp.y, preset, factor]
	if a.size.x < 4.0 or b.size.x < 4.0:
		_fail("empty card/minimap rect (%s) card=%s mini=%s" % [label, str(a), str(b)])
		host.queue_free()
		return false
	if a.intersects(b):
		_fail("unit card overlaps minimap (%s) card=%s mini=%s" % [label, str(a), str(b)])
		host.queue_free()
		return false
	host.queue_free()
	await process_frame
	return true


func _test_hint_vs_province_panel() -> void:
	var sizes: Array[Vector2i] = [PLAY_SIZE, K4_SIZE]
	for vp in sizes:
		DisplayServer.window_set_size(vp)
		if root != null:
			root.size = vp
		await _flush()
		if not await _assert_hint_province(vp):
			_restore_native_scale()
			return
	_pass("hint banner vs open Province panel: zero overlap at 1280 and 4K")
	_restore_native_scale()


func _assert_hint_province(vp: Vector2i) -> bool:
	var host := Control.new()
	host.name = "HintProvinceHost"
	host.size = Vector2(vp)
	host.custom_minimum_size = Vector2(vp)
	root.add_child(host)
	var panel := PanelContainer.new()
	panel.name = "InfoPanel"
	panel.position = Vector2(12, 88)
	panel.size = Vector2(520, minf(580.0, float(vp.y) - 140.0))
	panel.visible = true
	host.add_child(panel)
	var march := Label.new()
	march.name = "MarchSelectHint"
	march.text = "Selected · click own land to March"
	march.position = Vector2(18, 84)
	march.size = Vector2(520, 22)
	march.visible = true
	host.add_child(march)
	var tip := PanelContainer.new()
	tip.name = "FirstSessionTipStrip"
	tip.position = Vector2(18, 58)
	tip.size = Vector2(640, 38)
	tip.visible = true
	host.add_child(tip)
	await _flush()
	HudHintLayout.apply_in_tree(self)
	await _flush()
	var hint_box := march.get_global_rect()
	var tip_box := tip.get_global_rect()
	var panel_box := panel.get_global_rect()
	var label := "%dx%d" % [vp.x, vp.y]
	if hint_box.size.x < 4.0 or panel_box.size.x < 4.0:
		_fail("empty hint/province rect (%s)" % label)
		host.queue_free()
		return false
	if hint_box.intersects(panel_box):
		_fail("MarchSelectHint overlaps InfoPanel (%s) hint=%s panel=%s" % [label, str(hint_box), str(panel_box)])
		host.queue_free()
		return false
	if tip_box.intersects(panel_box):
		_fail("FirstSessionTipStrip overlaps InfoPanel (%s) tip=%s panel=%s" % [label, str(tip_box), str(panel_box)])
		host.queue_free()
		return false
	panel.visible = false
	await _flush()
	HudHintLayout.apply_in_tree(self)
	await _flush()
	if march.position.x > 80.0:
		_fail("hint banner did not restore left dock after InfoPanel close (%s) x=%.1f" % [label, march.position.x])
		host.queue_free()
		return false
	host.queue_free()
	await process_frame
	return true


func _restore_native_scale() -> void:
	UiScaleSettings.set_id("auto")
	UiTextScale.set_text_size_id("standard")
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			UiScaleSettings.apply_to_window(root as Window, Vector2(PLAY_SIZE), 1.0)
