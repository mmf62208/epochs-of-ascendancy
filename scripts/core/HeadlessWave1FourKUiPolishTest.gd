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
	PauseMenuPolish.apply(menu)
	await _flush()
	PauseMenuPolish.apply(menu)
	await _flush()
	var title := menu.find_child("CommandCenterTitle", true, false) as Label
	if title == null or title.text.strip_edges() != "Paused":
		_fail("pause: expected Paused title, got '%s'" % (title.text if title != null else "missing"))
		menu.queue_free()
		return
	var game_scroll := menu.find_child("GameActionsScroll", true, false) as Control
	var settings := menu.find_child("SettingsScroll", true, false) as Control
	if settings == null:
		settings = menu.find_child("AudioSettings", true, false) as Control
	if game_scroll == null or settings == null:
		_fail("pause: GAME/SETTINGS containers missing")
		menu.queue_free()
		return
	var game_rect := game_scroll.get_global_rect()
	var set_rect := settings.get_global_rect()
	if game_rect.size.x < 8.0 or game_rect.size.y < 8.0 or set_rect.size.x < 8.0 or set_rect.size.y < 8.0:
		_fail("pause: GAME/SETTINGS collapsed game=%s settings=%s" % [game_rect, set_rect])
		menu.queue_free()
		return
	if _rects_overlap(game_rect, set_rect):
		_fail("pause: GAME overlaps SETTINGS game=%s settings=%s" % [game_rect, set_rect])
		menu.queue_free()
		return
	var save_as: Control = null
	for b in menu.find_children("*", "Button", true, false):
		if b is Button and "Save As" in (b as Button).text:
			save_as = b as Control
			break
	var mute := menu.find_child("MuteAudio", true, false) as Control
	if save_as != null and mute != null and _rects_overlap(_clipped_global_rect(save_as), _clipped_global_rect(mute)):
		_fail(
			"pause: Save As overlaps Mute save=%s mute=%s"
			% [_clipped_global_rect(save_as), _clipped_global_rect(mute)]
		)
		menu.queue_free()
		return
	_pass("pause GAME and SETTINGS have zero bounding-box overlap")
	if menu.has_method("_force_close"):
		menu.call("_force_close")
	else:
		menu.queue_free()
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


class _DummyProvince:
	extends RefCounted
	var id: int = 0
	var name: String = ""
	var owner_tag: String = ""
	var controller_tag: String = ""
	var is_sea: bool = false
	var terrain: String = "plains"
	var factories: int = 0
	var special_features: Array = []
	var tags: Array = []
	var region: String = ""
