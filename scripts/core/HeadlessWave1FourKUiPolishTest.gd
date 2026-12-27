extends SceneTree

## Forge Wave 1: 4K UI chrome, InfoScroll wheel, modal hover suppression,
## decorative minimap hide, alert chips, inspector / sea-zone cleanup,
## −150% stability lockout, era-gated special sites, unit-card Open fight.
##
## Does not load WorldMap / 3520 polygons. Does not edit scripts/map/.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessWave1FourKUiPolishTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 4
const STALE_NOTE := "Some 1936 borders (Manchuria, Ethiopia, Istria and Fiume, Malta, Danzig) are being corrected."
const GER_GUIDE := "res://data/tutorial/first_session_1936.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const SRC_MINIMAP := "res://scripts/ui/map/MapMinimap.gd"
const SRC_READABILITY := "res://scripts/ui/ProvinceConstructionReadability.gd"
const SRC_STRIP := "res://scripts/ui/UnitCardCombatStrip.gd"
var _CLIPPED_ALERTS: PackedStringArray = PackedStringArray([
	"Completed Resea",
	"Ship Complete: na",
	"Resolved Operati",
	"steel_industry_1895",
])

var _failures: int = 0


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessWave1FourKUiPolishTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessWave1FourKUiPolishTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessWave1FourKUiPolishTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessWave1FourKUiPolishTest: ", msg)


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
	_test_guardrails()
	_test_minimap_hidden()
	_test_stability_lockout()
	_test_era_gating()
	_test_coast_glyph()
	_test_inspector_polish()
	_test_sea_zone()
	_test_hover_modal_and_clamp()
	_test_alert_chips()
	_test_infoscroll_wheel()
	_test_unit_card()
	_test_briefing()
	await _test_pause_left_column()
	await _test_live_inspector_paths()
	await _test_title_card_1280()
	await _test_live_hover_hide()


func _test_guardrails() -> void:
	var guide := FileAccess.get_file_as_bytes(GER_GUIDE)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(guide)
	var digest := ctx.finish().hex_encode()
	if digest != GER_MD5:
		_fail("GER tutorial json md5 %s want %s" % [digest, GER_MD5])
	else:
		_pass("GER tutorial json md5 pin")
	if FileAccess.file_exists("res://scripts/tutorial/FirstSessionGuide.gd"):
		_pass("FirstSessionGuide.gd untouched by this test (source pin is git)")
	var minimap := _read(SRC_MINIMAP)
	if "queue_free" in minimap and "name = \"MapMinimap\"" not in minimap:
		_fail("MapMinimap must keep its node name")
	else:
		_pass("MapMinimap node kept")


func _test_minimap_hidden() -> void:
	var src := _read(SRC_MINIMAP)
	if "visible = false" not in src:
		_fail("MapMinimap must hide the decorative widget")
		return
	if "MOUSE_FILTER_IGNORE" not in src:
		_fail("MapMinimap must IGNORE mouse so it cannot steal HUD clicks")
		return
	var mini_scr := load(SRC_MINIMAP) as GDScript
	if mini_scr == null:
		_fail("MapMinimap.gd missing")
		return
	var mini := mini_scr.new() as Control
	mini.name = "MapMinimap"
	root.add_child(mini)
	if mini.visible:
		_fail("MapMinimap still visible after _ready")
	else:
		_pass("decorative minimap hidden, node retained")
	mini.queue_free()


func _test_stability_lockout() -> void:
	var reason := "National stability too low for major investment (-150%)"
	if not InvestStabilityGate.is_false_stability_block(reason, "ITA"):
		_fail("−150% at healthy ITA stability is still treated as a real block")
		return
	if not InvestStabilityGate.is_eligible("ITA"):
		_fail("ITA at default 65% Stability should be eligible for Invest")
		return
	var row := InvestStabilityGate.repair_infra_row({
		"kind": "infrastructure",
		"enabled": false,
		"reason": reason,
		"disabled_tooltip": reason,
	}, "ITA", -1)
	if "(-150%)" in str(row.get("reason", "")):
		_fail("repaired infra row still shows −150%%: %s" % str(row.get("reason", "")))
		return
	if str(row.get("reason", "")) == reason:
		_fail("false stability reason was not rewritten")
		return
	_pass("65% Stability is not blocked with −150%")


func _test_era_gating() -> void:
	var banned := [
		{"id": "early_icbm_silo_complex", "name": "Early ICBM Silo Complex"},
		{"id": "heavy_water_facility", "name": "Heavy Water Facility"},
		{"id": "scandinavian_early_warning_net", "name": "Scandinavian Early Warning Net"},
	]
	for rec in banned:
		if SpecialSiteEraGate.is_allowed(rec, null, "ITA", 1936):
			_fail("Jan 1936 ITA still lists %s" % rec["name"])
			return
	_pass("Jan 1936 ITA era/region-gates ICBM, heavy water, Scandinavian net")


func _test_inspector_polish() -> void:
	var panel := _make_inspector_fixture(false)
	root.add_child(panel)
	var foreign := _DummyProvince.new()
	foreign.id = 710401
	foreign.name = "Hildesheim"
	foreign.owner_tag = "GER"
	foreign.controller_tag = "GER"
	foreign.is_sea = false
	foreign.terrain = "plains"
	foreign.factories = 3
	ProvinceInspectorPolish.apply(panel, foreign, "ITA")
	var spam := panel.find_child("UnaffordableReason", true, false) as Label
	if spam != null and spam.visible and "Not your province" in spam.text:
		_fail("foreign inspector still shows Not your province spam")
	var fight := panel.find_child("BtnOpenFight", true, false) as Button
	if fight != null and fight.visible:
		_fail("foreign inspector Open fight visible at peace")
	var invest := panel.find_child("BtnInvestInfrastructure", true, false) as Button
	if invest != null and invest.visible:
		_fail("foreign inspector still shows Invest")
	var foreign_blob := _visible_blob(panel)
	if "Not your province" in foreign_blob:
		_fail("foreign inspector still shows Not your province row: %s" % foreign_blob)
	if _blob_has_mandate(foreign_blob):
		_fail("foreign inspector still shows Mandate row: %s" % foreign_blob)
	var agent := panel.find_child("BtnAssignAgentHere", true, false) as Button
	if agent == null or not agent.visible:
		_fail("foreign inspector hid Assign Agent Here")
	else:
		_pass("foreign inspector is read-only (no infra/mandate invest row)")
	var own_from_foreign := _DummyProvince.new()
	own_from_foreign.id = 710963
	own_from_foreign.name = "Roma"
	own_from_foreign.owner_tag = "ITA"
	own_from_foreign.controller_tag = "ITA"
	own_from_foreign.is_sea = false
	own_from_foreign.terrain = "plains"
	own_from_foreign.factories = 5
	ProvinceInspectorPolish.apply(panel, own_from_foreign, "ITA")
	var restored_foreign := _visible_blob(panel)
	if not _blob_has_mandate(restored_foreign) or "Special Sites" not in restored_foreign:
		_fail("own land after foreign did not restore invest/special-site rows: %s" % restored_foreign)
	else:
		_pass("own land restores invest/special-site rows after foreign")
	panel.queue_free()

	var own := _make_inspector_fixture(true)
	root.add_child(own)
	var napoli := _DummyProvince.new()
	napoli.id = 710900
	napoli.name = "Bolzano-Bozen"
	napoli.owner_tag = "ITA"
	napoli.controller_tag = "ITA"
	napoli.is_sea = false
	napoli.terrain = "mountains"
	napoli.factories = 4
	ProvinceInspectorPolish.apply(own, napoli, "ITA")
	var blob := _panel_text(own)
	if " hex" in blob.to_lower() or "this hex" in blob.to_lower():
		_fail("own inspector still says hex: %s" % blob)
	if "Port · None" in blob or "Port · Max level" in blob:
		_fail("landlocked inspector still shows Port · None")
		own.queue_free()
		return
	if "Airfield" in blob and "Airport" in blob:
		_fail("duplicate Airfield + Airport still shown")
		own.queue_free()
		return
	_pass("own inspector: no hex, no landlocked Port·None, no Airfield+Airport dup")
	own.queue_free()


func _test_sea_zone() -> void:
	var panel := _make_inspector_fixture(true)
	root.add_child(panel)
	var sea := _DummyProvince.new()
	sea.id = 950010
	sea.name = "Tyrrhenian Sea"
	sea.owner_tag = ""
	sea.controller_tag = ""
	sea.is_sea = true
	sea.terrain = "sea"
	sea.factories = 0
	ProvinceInspectorPolish.apply(panel, sea, "ITA")
	var sea_box := panel.find_child("SeaZoneInspector", true, false) as Control
	if sea_box == null or not sea_box.visible:
		_fail("sea zone inspector missing")
	var body := panel.find_child("SeaZoneBody", true, false) as Label
	var txt := body.text if body != null else ""
	var low := txt.to_lower()
	for needle in ["dev", "infra", "vp", "tank plant", "mandate", "sabotage", "open fight"]:
		if needle in low:
			_fail("sea inspector still dumps land chrome (%s): %s" % [needle, txt])
			panel.queue_free()
			return
	if "tyrrhenian" not in low:
		_fail("sea inspector missing zone name: %s" % txt)
		panel.queue_free()
		return
	var sea_blob := _visible_blob(panel)
	var sea_low := sea_blob.to_lower()
	if _blob_has_mandate(sea_blob):
		_fail("sea inspector still shows Need Mandate: %s" % sea_blob)
		panel.queue_free()
		return
	if "special sites" in sea_low:
		_fail("sea inspector still shows Special Sites: %s" % sea_blob)
		panel.queue_free()
		return
	if "sabotage" in sea_low or "repair winning" in sea_low or "engineers" in sea_low:
		_fail("sea inspector still shows sabotage/repair: %s" % sea_blob)
		panel.queue_free()
		return
	_pass("dedicated sea zone inspector (no Dev/Infra/VP/tank/Mandate/Sabotage/Open fight)")
	var own_land := _DummyProvince.new()
	own_land.id = 710963
	own_land.name = "Roma"
	own_land.owner_tag = "ITA"
	own_land.controller_tag = "ITA"
	own_land.is_sea = false
	own_land.terrain = "plains"
	own_land.factories = 5
	ProvinceInspectorPolish.apply(panel, own_land, "ITA")
	var land_blob := _visible_blob(panel)
	if not _blob_has_mandate(land_blob) or "Special Sites" not in land_blob or "Sabotage" not in land_blob:
		_fail("own land after sea did not restore mandate/special-site/sabotage: %s" % land_blob)
	else:
		_pass("own land restores mandate/special-site/sabotage after sea")
	var hover := MapHoverModalGuard.polish_hover_text(
		"Tyrrhenian Sea\nDev 4 · Infra 2 · VP 3\ntank plant none\nMandate 12\nSabotage 0\nOpen fight\nTechnology / Active research: steel_industry_1895\n✓ land,support ✗ tank plant\nair,air\nroutes: routes: 2",
		true
	)
	var hlow := hover.to_lower()
	for needle in ["dev", "infra", "vp", "tank", "mandate", "sabotage", "open fight", "steel_industry", "active research"]:
		if needle in hlow:
			_fail("sea hover still has land/debug dump (%s): %s" % [needle, hover])
			panel.queue_free()
			return
	_pass("sea-zone hover tooltip is sea-only")
	panel.queue_free()


func _test_hover_modal_and_clamp() -> void:
	var modal := Control.new()
	modal.name = "ProductionAssignmentScreen"
	modal.visible = true
	modal.size = Vector2(800, 500)
	root.add_child(modal)
	if not MapHoverModalGuard.any_modal_open(self):
		_fail("open Production modal not detected")
	else:
		_pass("modal open suppresses ProvinceHoverTooltip")
	modal.queue_free()
	var tip := Control.new()
	tip.name = "HoverProbe"
	tip.visible = true
	tip.size = Vector2(280, 64)
	tip.position = Vector2(1260, 780)
	root.add_child(tip)
	MapHoverModalGuard.clamp_control_in_viewport(tip, self, 12.0)
	var vp := root.get_visible_rect()
	if vp.size.x < 8.0:
		vp = Rect2(Vector2.ZERO, Vector2(PLAY_SIZE))
	if tip.position.x + tip.size.x > vp.size.x - 4.0:
		_fail("hover tooltip still clips right edge at %s" % str(tip.position))
	elif tip.position.y + tip.size.y > vp.size.y - 4.0:
		_fail("hover tooltip still clips bottom edge at %s" % str(tip.position))
	else:
		_pass("hover tooltips clamp inside viewport bounds")
	tip.queue_free()
	var land_hover := MapHoverModalGuard.polish_hover_text(
		"Siracusa\nTechnology / Active research: steel\n✓ land,support ✗ tank plant\nair,air\nroutes: routes: 1",
		false
	)
	if "active research" in land_hover.to_lower() or "✓ land" in land_hover or "air,air" in land_hover.replace(" ", ""):
		_fail("province hover still dumps tech/debug: %s" % land_hover)
	else:
		_pass("province hover strips tech dump / debug / air,air / routes: routes")


func _test_alert_chips() -> void:
	var research := AlertChipCopy.format_title(
		"research_complete",
		"Completed Research: steel_industry_1895",
		{"tech_id": "steel_industry_1895", "tag": "ITA"}
	)
	var ship := AlertChipCopy.format_title(
		"construction_complete",
		"Ship Complete: na",
		{"design_id": "nav_battleship_1", "tag": "ITA"}
	)
	var agent := AlertChipCopy.format_title(
		"agent_op",
		"Resolved Operation: Infiltrate",
		{"agent_name": "Elena Bellini", "outcome": "failed"}
	)
	for raw in _CLIPPED_ALERTS:
		if raw in research or raw in ship or raw in agent:
			_fail("alert chip still raw/clipped (%s): %s / %s / %s" % [raw, research, ship, agent])
			return
	if not research.begins_with("✓"):
		_fail("research chip missing human name: %s" % research)
		return
	if "steel_industry_1895" in research:
		_fail("research chip still uses raw id: %s" % research)
		return
	if not ("Elena Bellini" in agent and "Failed" in agent):
		_fail("agent chip missing human name: %s" % agent)
		return
	var toast := AlertChipCopy.format_toast_research("ITA", "steel_industry_1895")
	if "steel_industry_1895" in toast:
		_fail("research toast still uses raw id: %s" % toast)
		return
	_pass("alert chips use human display names")


func _test_infoscroll_wheel() -> void:
	var src := _read(SRC_READABILITY)
	if "host.mouse_filter = Control.MOUSE_FILTER_STOP" in src:
		_fail("DisabledTooltipHost still STOP (blocks InfoScroll wheel)")
		return
	var dummy := Button.new()
	dummy.text = "Invest"
	dummy.disabled = true
	dummy.custom_minimum_size = Vector2(88, 26)
	var wrap := ProvinceConstructionReadability.wrap_disabled_button(dummy, "Need 12 Mandate")
	if wrap.mouse_filter == Control.MOUSE_FILTER_STOP:
		_fail("DisabledTooltipHost wrap uses STOP")
		wrap.free()
		return
	var catcher := wrap.find_child("DisabledHoverCatcher", true, false) as Control
	if catcher != null and catcher.mouse_filter == Control.MOUSE_FILTER_STOP:
		_fail("disabled hover catcher uses STOP")
		wrap.free()
		return
	_pass("InfoScroll hover catchers PASS wheel to ScrollContainer")
	wrap.free()


func _test_unit_card() -> void:
	var strip := load(SRC_STRIP) as GDScript
	var form_scr := load("res://scripts/formations/Formation.gd") as GDScript
	if strip == null or form_scr == null:
		_fail("UnitCardCombatStrip or Formation missing")
		return
	if not strip.has_method("should_show_open_fight") or not strip.has_method("movement_hint_for"):
		_fail("UnitCardCombatStrip combat/movement helpers failed to parse")
		return
	var land: Object = form_scr.new()
	land.set("formation_id", "wave1_land")
	land.set("formation_type", "division")
	land.set("is_in_combat", false)
	if bool(strip.call("should_show_open_fight", land)):
		_fail("Open fight shown on non-combat land unit")
		return
	land.set("is_in_combat", true)
	if not bool(strip.call("should_show_open_fight", land)):
		_fail("View Battle hidden on in-combat land unit")
		return
	if str(strip.call("open_fight_label", land)) != "View Battle":
		_fail("in-combat label is %s" % str(strip.call("open_fight_label", land)))
		return
	var fleet: Object = form_scr.new()
	fleet.set("formation_id", "wave1_fleet")
	fleet.set("formation_type", "fleet")
	var air: Object = form_scr.new()
	air.set("formation_id", "wave1_air")
	air.set("formation_type", "air_wing")
	var fleet_hint := str(strip.call("movement_hint_for", fleet)).to_lower()
	var air_hint := str(strip.call("movement_hint_for", air)).to_lower()
	if "march" in fleet_hint:
		_fail("fleet still uses land March copy: %s" % fleet_hint)
		return
	if "sail" not in fleet_hint and "sea zone" not in fleet_hint:
		_fail("fleet hint missing sail / sea zone: %s" % fleet_hint)
		return
	if "rebase" not in air_hint and "air mission" not in air_hint:
		_fail("air hint missing Rebase / Assign Air Mission: %s" % air_hint)
		return
	_pass("unit card: Open fight hidden out of combat, View Battle in combat, naval/air copy")


func _test_briefing() -> void:
	var panel_src := _read("res://scripts/ui/tutorial/HistoryBriefingPanel.gd")
	if "are being corrected" not in panel_src or 'player_tag == "ITA"' not in panel_src:
		_fail("HistoryBriefingPanel must strip the stale ITA 1936 border sentence")
		return
	_pass("ITA 1936 opening briefing strips the stale border sentence")


func _test_coast_glyph() -> void:
	var cases: PackedStringArray = PackedStringArray([
		"Selected - Roma - Italy - 🌊 Coast - Plains",
		"Selected - Roma - Italy - ⚓ Coast - Plains",
		"Selected - Roma - Italy - □ Coast - Plains",
		"Selected - Roma - Italy - Coast Coast - Plains",
	])
	for raw in cases:
		var out := UiSafeGlyphs.sanitize(raw)
		if "Coast Coast" in out:
			_fail("coast glyph still duplicates Coast: '%s' -> '%s'" % [raw, out])
			return
		if "Coast" not in out:
			_fail("coast glyph dropped Coast: '%s' -> '%s'" % [raw, out])
			return
	_pass("coastal safe-glyph helper does not duplicate Coast")


func _test_pause_left_column() -> void:
	var packed := load("res://scenes/ui/MainMenu.tscn") as PackedScene
	if packed == null:
		_fail("pause: MainMenu.tscn missing")
		return
	var menu := packed.instantiate()
	menu.name = "MainMenu"
	root.add_child(menu)
	await _flush()
	if menu.has_method("_center_panel"):
		menu.call("_center_panel")
	if menu.has_method("_refresh_save_list"):
		menu.call("_refresh_save_list")
	PauseMenuPolish.apply(menu)
	await _flush()
	PauseMenuPolish.apply(menu)
	await _flush()
	var title := menu.find_child("CommandCenterTitle", true, false) as Label
	if title == null or title.text.strip_edges() != "Paused":
		_fail("pause: expected Paused title, got '%s'" % (title.text if title != null else "missing"))
		menu.queue_free()
		return
	var panel := menu.find_child("MenuPanel", true, false) as Control
	var game_scroll := menu.find_child("GameActionsScroll", true, false) as ScrollContainer
	if panel == null or game_scroll == null:
		_fail("pause: MenuPanel / GameActionsScroll missing")
		menu.queue_free()
		return
	var resume := _pause_find_button(menu, "Resume")
	var save_game := _pause_find_button(menu, "Save Game")
	var help := _pause_find_button(menu, "Help / About")
	var tutorial := _pause_find_button(menu, "Tutorial")
	var ret := _pause_find_button(menu, "Return to Title")
	var required: Array[Control] = []
	for b in [resume, save_game, help, tutorial, ret]:
		if b != null:
			required.append(b)
	if resume == null or save_game == null or help == null or tutorial == null or ret == null:
		_fail(
			"pause: missing GAME buttons resume=%s save=%s help=%s tutorial=%s return=%s"
			% [resume != null, save_game != null, help != null, tutorial != null, ret != null]
		)
		menu.queue_free()
		return
	if game_scroll.is_ancestor_of(ret):
		_fail("pause: Return to Title is inside GameActionsScroll")
		menu.queue_free()
		return
	var modal := panel.get_global_rect()
	var game_vis := game_scroll.get_global_rect().intersection(modal)
	for b in required:
		if not b.is_visible_in_tree():
			_fail("pause: GAME button '%s' is not visible_in_tree" % _pause_btn_label(b))
			menu.queue_free()
			return
		var r := b.get_global_rect()
		if r.size.y < 24.0:
			_fail("pause: GAME button '%s' crushed height %s" % [_pause_btn_label(b), r.size.y])
			menu.queue_free()
			return
		var vis := modal
		if game_scroll.is_ancestor_of(b):
			vis = game_vis
		var hit := r.intersection(vis)
		if hit.size.y < 24.0:
			_fail(
				"pause: GAME button '%s' is outside visible clip r=%s clip=%s"
				% [_pause_btn_label(b), r, vis]
			)
			menu.queue_free()
			return
	for i in range(required.size()):
		for j in range(i + 1, required.size()):
			var a := required[i].get_global_rect()
			var b2 := required[j].get_global_rect()
			if a.intersects(b2) and a.intersection(b2).size.y >= 1.0 and a.intersection(b2).size.x >= 1.0:
				_fail(
					"pause: GAME buttons overlap '%s' vs '%s' a=%s b=%s"
					% [_pause_btn_label(required[i]), _pause_btn_label(required[j]), a, b2]
				)
				menu.queue_free()
				return
	var saves_ok := false
	var hint := menu.find_child("SaveListHint", true, false) as Control
	if hint != null and hint.is_visible_in_tree() and hint.get_global_rect().size.y >= 20.0:
		saves_ok = true
	if not saves_ok:
		for lab in menu.find_children("*", "Label", true, false):
			if not (lab is Label) or not (lab as CanvasItem).is_visible_in_tree():
				continue
			var t := (lab as Label).text
			if ("SAVES" in t or "No slots" in t or "Folder:" in t or "No saves" in t) and (lab as Control).get_global_rect().size.y >= 20.0:
				saves_ok = true
				break
	if not saves_ok:
		_fail("pause: SAVES pane has no visible slot / empty-state content")
		menu.queue_free()
		return
	if hint != null:
		var sr_saves := hint.get_global_rect()
		if sr_saves.end.y > modal.end.y + 1.0 or sr_saves.position.y < modal.position.y - 1.0:
			_fail("pause: SAVES content sits outside MenuPanel r=%s panel=%s" % [sr_saves, modal])
			menu.queue_free()
			return
	var footer := _pause_footer(menu)
	if footer == null:
		_fail("pause: footer status label missing")
		menu.queue_free()
		return
	var foot_r := footer.get_global_rect()
	if foot_r.end.y > modal.end.y - 8.0:
		_fail("pause: footer sits on neon border footer_end=%s panel_end=%s" % [foot_r.end, modal.end])
		menu.queue_free()
		return
	var settings := menu.find_child("SettingsPinScroll", true, false) as Control
	if settings == null:
		settings = menu.find_child("SettingsScroll", true, false) as Control
	if settings != null:
		if settings is ScrollContainer and not (settings as ScrollContainer).clip_contents:
			_fail("pause: SettingsScroll.clip_contents is false")
			menu.queue_free()
			return
		var sr := settings.get_global_rect()
		if sr.end.y > foot_r.position.y - 4.0:
			_fail("pause: SETTINGS spills into footer settings_end=%s footer_y=%s" % [sr.end, foot_r.position.y])
			menu.queue_free()
			return
		if sr.end.y > modal.end.y + 1.0:
			_fail("pause: SETTINGS spills below MenuPanel settings_end=%s panel_end=%s" % [sr.end, modal.end])
			menu.queue_free()
			return
	_pass("pause GAME full-height uncrushed; Help/Tutorial on-screen; SAVES visible; footer inside neon")
	if menu.has_method("_force_close"):
		menu.call("_force_close")
	else:
		menu.queue_free()
	await _flush()


func _test_live_inspector_paths() -> void:
	## Replays the live Search / show_info_panel / HudMount / 0.12s readability
	## order that Play 1280×800 actually runs (not polish-once on a fixture).
	var lm := root.get_node_or_null("LeaderManager")
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", "ITA")
	var mr := _DummyMapRenderer.new()
	mr.name = "MapRenderer"
	mr.add_to_group("map_renderer")
	root.add_child(mr)
	var mount_script: GDScript = load("res://scripts/ui/ProvinceHudMount.gd") as GDScript
	var mount: Node = mount_script.new()
	mount.name = "ProvinceHudMount"
	root.add_child(mount)
	var panel := _make_live_inspector_fixture()
	root.add_child(panel)
	await _flush()

	var roma := _dummy_land(710963, "Roma", "ITA", 5)
	var sea := _dummy_sea(950010, "Tyrrhenian Sea")
	var hildesheim := _dummy_land(710401, "Hildesheim", "GER", 3)
	var siracusa := _dummy_land(710900, "Siracusa", "ITA", 2)
	mr.provinces[roma.id] = roma
	mr.provinces[sea.id] = sea
	mr.provinces[hildesheim.id] = hildesheim
	mr.provinces[siracusa.id] = siracusa

	await _simulate_search_select(mr, mount, panel, roma, true)
	var roma_blob := _visible_blob(panel)
	if "exceeds development" not in roma_blob.to_lower():
		_fail("live path: Roma did not keep Infrastructure exceeds development: %s" % roma_blob)
		_free_live_inspector(mr, mount, panel)
		return

	await _simulate_search_select(mr, mount, panel, sea, false)
	if not _assert_sea_clean(panel, "first Search-open"):
		_free_live_inspector(mr, mount, panel)
		return
	_pass("live Search-open Tyrrhenian Sea is sea-only on first open")

	await _simulate_search_select(mr, mount, panel, sea, false)
	if not _assert_sea_clean(panel, "Search reopen"):
		_free_live_inspector(mr, mount, panel)
		return
	_pass("live Search-reopen Tyrrhenian Sea does not leak Roma warning")

	await _simulate_search_select(mr, mount, panel, hildesheim, false)
	if not _assert_foreign_clean(panel, "first Search-open"):
		_free_live_inspector(mr, mount, panel)
		return
	var agent := panel.find_child("BtnAssignAgent", true, false) as Button
	if agent == null or not agent.visible:
		_fail("live Hildesheim hid Assign Agent Here")
		_free_live_inspector(mr, mount, panel)
		return
	_pass("live Search-open Hildesheim hides infra/Not-your-province/sabotage; Assign Agent stays")

	await _simulate_search_select(mr, mount, panel, hildesheim, false)
	if not _assert_foreign_clean(panel, "Search reopen"):
		_free_live_inspector(mr, mount, panel)
		return
	_pass("live Hildesheim reopen does not leak Roma warning")

	await _simulate_map_click(mr, mount, panel, sea)
	if not _assert_sea_clean(panel, "map click"):
		_free_live_inspector(mr, mount, panel)
		return
	_pass("live map-click Tyrrhenian Sea stays sea-only (no Special Sites / stale Roma)")

	await _simulate_search_select(mr, mount, panel, siracusa, true)
	var own_blob := _visible_blob(panel)
	var own_low := own_blob.to_lower()
	if "infrastructure" not in own_low:
		_fail("live Siracusa did not restore Infrastructure: %s" % own_blob)
		_free_live_inspector(mr, mount, panel)
		return
	if "sabotage" not in own_low:
		_fail("live Siracusa did not restore Sabotage & repair: %s" % own_blob)
		_free_live_inspector(mr, mount, panel)
		return
	var cons := panel.find_child("ProvinceConstruction", true, false) as Control
	if cons == null or not cons.visible:
		_fail("live Siracusa hid Available Constructions")
		_free_live_inspector(mr, mount, panel)
		return
	_pass("live Siracusa own-land restores Infrastructure / constructions / sabotage")
	_free_live_inspector(mr, mount, panel)
	await _flush()


func _test_title_card_1280() -> void:
	var boot_script: Script = load("res://scripts/ui/LivingTitleBoot.gd") as Script
	if boot_script == null:
		_fail("title: LivingTitleBoot missing")
		return
	var title: Node = boot_script.new()
	title.name = "LivingTitleBoot"
	root.add_child(title)
	await _flush()
	if title.has_method("_ensure_title_card_fits_viewport"):
		title.call("_ensure_title_card_fits_viewport")
	await _flush()
	var host := title.find_child("SaveRowsHost", true, false) as Control
	if host == null:
		host = title.find_child("SaveRowsEmpty", true, false) as Control
	if host == null:
		_fail("title: LOAD GAME host missing")
		title.queue_free()
		return
	var host_w := host.get_global_rect().size.x
	if host_w < 120.0:
		_fail("title: LOAD GAME inner width %s < 120 (1-char wrap)" % host_w)
		title.queue_free()
		return
	var empty := title.find_child("SaveRowsEmpty", true, false) as Label
	if empty != null and empty.get_global_rect().size.x < 120.0:
		_fail("title: empty save label width %s < 120" % empty.get_global_rect().size.x)
		title.queue_free()
		return
	var begin := title.find_child("LivingTitleBegin", true, false) as Control
	if begin == null:
		_fail("title: Begin button missing")
		title.queue_free()
		return
	var begin_bottom := begin.get_global_rect().end.y
	if begin_bottom < 200.0:
		_fail("title: Begin not laid out (bottom y=%.1f)" % begin_bottom)
		title.queue_free()
		return
	if begin_bottom > 790.0:
		_fail("title: Begin bottom y=%.1f > 790 at 1280x800" % begin_bottom)
		title.queue_free()
		return
	_pass("title LOAD GAME width >= 120 and Begin bottom y=%.1f <= 790" % begin_bottom)
	title.queue_free()
	await _flush()


func _test_live_hover_hide() -> void:
	var hover := Control.new()
	hover.name = "ProvinceHoverTooltip"
	hover.visible = true
	hover.size = Vector2(200, 80)
	root.add_child(hover)
	var modal := Control.new()
	modal.name = "TechnologyScreen"
	modal.visible = true
	modal.size = Vector2(900, 600)
	root.add_child(modal)
	MapHoverModalGuard.tick(self)
	await _flush()
	if hover.visible:
		_fail("ProvinceHoverTooltip still visible while Technology modal is open")
	else:
		_pass("opening a modal hides ProvinceHoverTooltip")
	hover.queue_free()
	modal.queue_free()


func _make_inspector_fixture(owned: bool) -> Control:
	var panel := VBoxContainer.new()
	panel.name = "InfoPanel"
	var content := VBoxContainer.new()
	content.name = "InfoContent"
	panel.add_child(content)
	var dev := Label.new()
	dev.name = "LabelDev"
	dev.text = "Development: 4 · Infrastructure: 7"
	content.add_child(dev)
	var pop := Label.new()
	pop.name = "LabelPopulation"
	pop.text = "Population: 1200"
	content.add_child(pop)
	var combat := Label.new()
	combat.name = "LabelCombat"
	combat.text = "Combat: Width 65%"
	content.add_child(combat)
	var spec := Label.new()
	spec.name = "LabelSpecial"
	spec.text = "Airfield (Lv.2) · Airport (Lv.2)"
	content.add_child(spec)
	var fac := Label.new()
	fac.name = "LabelFactories"
	fac.text = "Factories: 3"
	content.add_child(fac)
	var hex := Label.new()
	hex.name = "LabelStatus"
	hex.text = "Level · cost · queue for this hex."
	content.add_child(hex)
	var fight := Button.new()
	fight.name = "BtnOpenFight"
	fight.text = "Open fight"
	fight.visible = true
	content.add_child(fight)
	var invest := Button.new()
	invest.name = "BtnInvestInfrastructure"
	invest.text = "Invest in Infrastructure"
	invest.visible = true
	content.add_child(invest)
	var cons := VBoxContainer.new()
	cons.name = "ProvinceConstruction"
	var port := Label.new()
	port.name = "PortRow"
	port.text = "Port · None"
	cons.add_child(port)
	var fac_row := Label.new()
	fac_row.text = "Factory · None"
	cons.add_child(fac_row)
	var infra := Label.new()
	infra.name = "LabelInfraInvest"
	infra.text = "Infrastructure · Lv.4"
	cons.add_child(infra)
	var mandate := Label.new()
	mandate.name = "LabelInvestStatus"
	mandate.text = "Need 67 Mandate (have 50)"
	cons.add_child(mandate)
	if not owned:
		var why := Label.new()
		why.name = "UnaffordableReason"
		why.text = "Not your province — Infra: 4 · Dev: 2 (Dev cap)"
		cons.add_child(why)
		var build := Button.new()
		build.text = "Build Factory"
		cons.add_child(build)
	content.add_child(cons)
	var sites := VBoxContainer.new()
	sites.name = "SpecialSitesContainer"
	var sites_h := Label.new()
	sites_h.name = "LabelSpecialSitesHeader"
	sites_h.text = "Special Sites (None)"
	sites.add_child(sites_h)
	var sites_b := Label.new()
	sites_b.text = "No special sites available at current infrastructure level."
	sites.add_child(sites_b)
	content.add_child(sites)
	var sab := RichTextLabel.new()
	sab.name = "SabotageInsight"
	sab.bbcode_enabled = false
	sab.fit_content = true
	sab.scroll_active = false
	sab.text = "— Sabotage & repair —\nREPAIR WINNING\n— [FIX] Engineers —"
	content.add_child(sab)
	var agent := Button.new()
	agent.name = "BtnAssignAgentHere"
	agent.text = "Assign Agent Here"
	content.add_child(agent)
	var agent_live := Button.new()
	agent_live.name = "BtnAssignAgent"
	agent_live.text = "Assign Agent Here"
	content.add_child(agent_live)
	return panel


func _panel_text(root_n: Node) -> String:
	return _visible_blob(root_n)


func _visible_blob(root_n: Node) -> String:
	var bits: PackedStringArray = PackedStringArray()
	_collect_visible_text(root_n, bits)
	return " ".join(bits)


func _collect_visible_text(n: Node, bits: PackedStringArray) -> void:
	if n is CanvasItem and not (n as CanvasItem).is_visible_in_tree():
		return
	if n is Label:
		bits.append((n as Label).text)
	elif n is Button:
		bits.append((n as Button).text)
	elif n is RichTextLabel:
		var rtl := n as RichTextLabel
		var parsed := rtl.get_parsed_text()
		bits.append(parsed if not parsed.strip_edges().is_empty() else rtl.text)
	for child in n.get_children():
		_collect_visible_text(child, bits)


func _blob_has_mandate(blob: String) -> bool:
	var low := blob.to_lower()
	return "need" in low and "mandate" in low


func _rects_overlap(a: Rect2, b: Rect2) -> bool:
	var hit := a.intersection(b)
	return hit.size.x > 1.0 and hit.size.y > 1.0


func _clipped_global_rect(c: Control) -> Rect2:
	if c == null:
		return Rect2()
	var r := c.get_global_rect()
	var p: Node = c.get_parent()
	while p != null:
		if p is ScrollContainer:
			r = r.intersection((p as Control).get_global_rect())
			break
		p = p.get_parent()
	return r


func _pause_game_buttons(menu: Node) -> Array[Control]:
	var out: Array[Control] = []
	var left := menu.find_child("GameActions", true, false)
	if left == null:
		return out
	var settings_pin := menu.find_child("SettingsPin", true, false)
	for b in left.find_children("*", "Button", true, false):
		if not (b is Button):
			continue
		if settings_pin != null and settings_pin.is_ancestor_of(b):
			continue
		if not (b as CanvasItem).is_visible_in_tree():
			continue
		out.append(b as Control)
	return out


func _pause_btn_label(c: Control) -> String:
	if c is Button:
		return (c as Button).text
	return str(c.name)


func _pause_find_button(menu: Node, needle: String) -> Control:
	for b in menu.find_children("*", "Button", true, false):
		if not (b is Button):
			continue
		var t := (b as Button).text
		if needle == "Tutorial":
			if "Tutorial" in t and "Return" not in t:
				return b as Control
		elif needle == "Save Game":
			if "Save Game" in t:
				return b as Control
		elif t.strip_edges() == needle or needle in t:
			return b as Control
	return null


func _pause_footer(menu: Node) -> Control:
	for lab in menu.find_children("*", "Label", true, false):
		if not (lab is Label):
			continue
		var t := (lab as Label).text
		if "ESC or Close" in t or "Save / Load slots on the right" in t:
			return lab as Control
	return null


func _make_live_inspector_fixture() -> Control:
	var panel := _make_inspector_fixture(true)
	panel.visible = true
	return panel


func _dummy_land(pid: int, pname: String, tag: String, factories: int) -> _DummyProvince:
	var p := _DummyProvince.new()
	p.id = pid
	p.name = pname
	p.owner_tag = tag
	p.controller_tag = tag
	p.is_sea = false
	p.terrain = "plains"
	p.factories = factories
	p.development_level = 4 if tag == "ITA" else 2
	p.infrastructure = 7 if tag == "ITA" else 4
	p.population = 1000
	return p


func _dummy_sea(pid: int, pname: String) -> _DummyProvince:
	var p := _DummyProvince.new()
	p.id = pid
	p.name = pname
	p.owner_tag = ""
	p.controller_tag = ""
	p.is_sea = true
	p.terrain = "sea"
	p.factories = 0
	p.development_level = 0
	p.infrastructure = 1
	p.population = 0
	return p


func _simulate_search_select(mr: _DummyMapRenderer, mount: Node, panel: Control, province: _DummyProvince, own_land: bool) -> void:
	# Live MapRenderer.open_province_inspector_from_search: show_info_panel FIRST,
	# then province_selected, then insight / LabelInvestStatus overwrite.
	_fill_show_info_panel(panel, province, own_land)
	mr.selected_province_id = province.id
	mr.provinces[province.id] = province
	ProvinceConstructionReadability.last_province_id = province.id
	var mm := root.get_node_or_null("MapManager") if root != null else null
	if mm != null and mm.has_signal("province_selected"):
		mm.emit_signal("province_selected", province.id)
	elif mount.has_method("_apply_province"):
		mount.call("_apply_province", province.id)
	_inject_post_show(panel, province, own_land)
	if mount.has_method("_process"):
		mount.call("_process", 0.0)
	ProvinceConstructionReadability.polish_for_province(self, province.id)
	ProvinceInspectorPolish.apply_from_tree(self)
	await _flush()
	if mount.has_method("_process"):
		mount.call("_process", 0.0)
	ProvinceInspectorPolish.apply_from_tree(self)


func _simulate_map_click(mr: _DummyMapRenderer, mount: Node, panel: Control, province: _DummyProvince) -> void:
	# Map click: same fill + emit, then SpecialSitesContainer injected after polish.
	_fill_show_info_panel(panel, province, false)
	mr.selected_province_id = province.id
	mr.provinces[province.id] = province
	ProvinceConstructionReadability.last_province_id = province.id
	var mm := root.get_node_or_null("MapManager") if root != null else null
	if mm != null and mm.has_signal("province_selected"):
		mm.emit_signal("province_selected", province.id)
	_inject_post_show(panel, province, false)
	var sites := panel.find_child("SpecialSitesContainer", true, false) as Control
	if sites != null:
		sites.visible = true
	var hdr := panel.find_child("LabelSpecialSitesHeader", true, false) as Label
	if hdr != null:
		hdr.text = "Special Sites (None)"
		hdr.visible = true
	if mount.has_method("_process"):
		mount.call("_process", 0.0)
	ProvinceConstructionReadability.polish_for_province(self, province.id)
	ProvinceInspectorPolish.apply_from_tree(self)
	await _flush()
	if mount.has_method("_process"):
		mount.call("_process", 0.0)
	ProvinceInspectorPolish.apply_from_tree(self)


func _fill_show_info_panel(panel: Control, province: _DummyProvince, own_land: bool) -> void:
	_set_label(panel, "LabelDev", "Development: %d · Infrastructure: %d" % [province.development_level, province.infrastructure], true)
	_set_label(panel, "LabelFactories", "Factories: %d" % province.factories, true)
	_set_label(panel, "LabelPopulation", "Population: %d" % province.population, true)
	_set_label(panel, "LabelCombat", "Combat: Width 65%", true)
	_set_label(panel, "LabelSpecial", "Special: None" if province.is_sea else "Airfield (Lv.2) · Airport (Lv.2)", true)
	var status := panel.find_child("LabelInvestStatus", true, false) as Label
	var btn := panel.find_child("BtnInvestInfrastructure", true, false) as Button
	if own_land:
		if status != null:
			status.text = "Infrastructure exceeds development (Infra: 7 · Dev: 4)"
			status.visible = true
		if btn != null:
			btn.visible = true
			btn.disabled = true
			btn.tooltip_text = "Infrastructure exceeds development (Infra: 7 · Dev: 4)"
		var cons := panel.find_child("ProvinceConstruction", true, false) as Control
		if cons != null:
			cons.visible = true
		var sab := panel.find_child("SabotageInsight", true, false) as Control
		if sab != null:
			sab.visible = true
	else:
		if status != null:
			status.text = ""
			status.visible = false
		if btn != null:
			btn.visible = true
			btn.disabled = true
			btn.tooltip_text = "Infrastructure exceeds development (Infra: 7 · Dev: 4)"


func _inject_post_show(panel: Control, _province: _DummyProvince, own_land: bool) -> void:
	# MapRenderer / readability post-pass that used to win the race against polish.
	var dev := panel.find_child("LabelDev", true, false) as Label
	if dev != null:
		dev.visible = true
	var sites := panel.find_child("SpecialSitesContainer", true, false) as Control
	if sites != null:
		sites.visible = true
	var hdr := panel.find_child("LabelSpecialSitesHeader", true, false) as Label
	if hdr != null:
		hdr.text = "Special Sites (None)"
		hdr.visible = true
	var sab := panel.find_child("SabotageInsight", true, false) as Control
	if sab != null:
		sab.visible = true
	if not own_land:
		var status := panel.find_child("LabelInvestStatus", true, false) as Label
		if status != null:
			status.text = "Infrastructure exceeds development (Infra: 7 · Dev: 4)"
			status.visible = true
		var why := panel.find_child("UnaffordableReason", true, false) as Label
		if why == null:
			var cons := panel.find_child("ProvinceConstruction", true, false)
			if cons != null:
				why = Label.new()
				why.name = "UnaffordableReason"
				why.text = "Not your province — Infra: 4 · Dev: 2 (Dev cap)"
				cons.add_child(why)
		else:
			why.text = "Not your province — Infra: 4 · Dev: 2 (Dev cap)"
			why.visible = true
		var infra := panel.find_child("LabelInfraInvest", true, false) as Label
		if infra != null:
			infra.text = "Infrastructure · Lv.4"
			infra.visible = true


func _set_label(panel: Control, nm: String, text: String, vis: bool) -> void:
	var n := panel.find_child(nm, true, false) as Label
	if n == null:
		return
	n.text = text
	n.visible = vis


func _assert_sea_clean(panel: Control, when: String) -> bool:
	var blob := _visible_blob(panel)
	var low := blob.to_lower()
	var bad: PackedStringArray = PackedStringArray([
		"development:",
		"factories:",
		"population:",
		"combat: width",
		"special sites",
		"sabotage",
		"repair winning",
		"engineers",
		"exceeds development",
		"infrastructure ·",
		"not your province",
	])
	for needle in bad:
		if needle in low:
			_fail("live sea %s still shows '%s': %s" % [when, needle, blob])
			return false
	if _blob_has_mandate(blob):
		_fail("live sea %s still shows Need Mandate: %s" % [when, blob])
		return false
	var sea_box := panel.find_child("SeaZoneInspector", true, false) as Control
	if sea_box == null or not sea_box.visible:
		_fail("live sea %s missing SeaZoneInspector" % when)
		return false
	return true


func _assert_foreign_clean(panel: Control, when: String) -> bool:
	var blob := _visible_blob(panel)
	var low := blob.to_lower()
	var bad: PackedStringArray = PackedStringArray([
		"not your province",
		"sabotage",
		"exceeds development",
		"infrastructure ·",
		"repair winning",
		"engineers",
		"develop coal",
		"develop ",
	])
	for needle in bad:
		if needle in low:
			_fail("live foreign %s still shows '%s': %s" % [when, needle, blob])
			return false
	if _blob_has_mandate(blob):
		_fail("live foreign %s still shows Need Mandate: %s" % [when, blob])
		return false
	return true


func _free_live_inspector(mr: Node, mount: Node, panel: Node) -> void:
	if mr != null:
		mr.queue_free()
	if mount != null:
		mount.queue_free()
	if panel != null:
		panel.queue_free()


class _DummyMapRenderer:
	extends Node
	var selected_province_id: int = -1
	var provinces: Dictionary = {}


class _DummyProvince:
	extends RefCounted
	var id: int = 0
	var name: String = ""
	var owner_tag: String = ""
	var controller_tag: String = ""
	var is_sea: bool = false
	var terrain: String = "plains"
	var factories: int = 0
	var development_level: int = 0
	var infrastructure: int = 0
	var population: int = 0
	var special_features: Array = []
	var tags: Array = []
	var region: String = ""
