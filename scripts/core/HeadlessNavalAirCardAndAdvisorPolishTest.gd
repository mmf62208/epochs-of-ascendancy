extends SceneTree

## Naval / air composition UX + TechAdvisorCard compact polish.
## Does not load WorldMap geometry. Unit cards use MapRenderer._show_unit_detail_popup.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessNavalAirCardAndAdvisorPolishTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const VIEW := Rect2(0, 0, 1280, 800)
const FLUSH_FRAMES := 8
const TAG := "GER"
const TITLE_RADAR := "✓ Early Radar"
const RENDERER := "res://scripts/map/MapRenderer.gd"
const STRIP := "res://scripts/ui/UnitCardCombatStrip.gd"
const FORM := "res://scripts/formations/Formation.gd"
const MOUNT := "res://scripts/ui/ProvinceHudMount.gd"
const ROMA_PID := 710963
const ITA_WING_ID := "ITA_formation_3"

var _failures: int = 0
var _mr: Node = null
var _strip: GDScript = null
var _form_scr: GDScript = null
var _lm: Node = null


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessNavalAirCardAndAdvisorPolishTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessNavalAirCardAndAdvisorPolishTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessNavalAirCardAndAdvisorPolishTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessNavalAirCardAndAdvisorPolishTest: ", msg)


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
	_strip = load(STRIP) as GDScript
	_form_scr = load(FORM) as GDScript
	_lm = root.get_node_or_null("LeaderManager")
	if _strip == null or not _strip.has_method("lines_for"):
		_fail("UnitCardCombatStrip missing or failed to parse")
		return
	if _form_scr == null or not _form_scr.can_instantiate():
		_fail("Formation script missing or failed to parse")
		return
	if _lm != null and _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", TAG)
	elif _lm != null and "player_country_tag" in _lm:
		_lm.set("player_country_tag", TAG)
	if not await _mount_renderer():
		return
	_test_source_needles()
	_test_air_wing_card()
	_test_fleet_card()
	_test_fleet2_live_style()
	_test_space_card()
	_test_land_card()
	await _test_roma_stationed_air_wing_select()
	await _test_advisor_compact_and_chip_clearance()
	_cleanup()


func _test_source_needles() -> void:
	if not FileAccess.file_exists(STRIP):
		_fail("UnitCardCombatStrip.gd missing")
		return
	var src := FileAccess.get_file_as_string(STRIP)
	if "readable_composition_summary" not in src or "composition_label_text" not in src:
		_fail("air/fleet composition helpers missing")
		return
	if "should_show_open_fight" not in src or "apply_open_fight_visibility" not in src:
		_fail("Open fight visibility helper missing")
		return
	if "%s · TOE: %s" in src or "return \"TOE: %s\"" in src:
		_fail("fleet/air/space fold still emits TOE: prefix")
		return
	if not FileAccess.file_exists("res://scripts/ui/ProvinceStationedUnits.gd"):
		_fail("ProvinceStationedUnits.gd missing")
		return
	var st_src := FileAccess.get_file_as_string("res://scripts/ui/ProvinceStationedUnits.gd")
	if "StationedUnitChip_" not in st_src or "_show_unit_detail_popup" not in st_src:
		_fail("ProvinceStationedUnits missing inspector chip path")
		return
	var mount_src := FileAccess.get_file_as_string(MOUNT)
	if "ProvinceStationedUnits" not in mount_src:
		_fail("ProvinceHudMount does not mount stationed units")
		return
	_pass("source needles: composition + Open fight polish + stationed chips")


func _mount_renderer() -> bool:
	var mr_script: Script = load(RENDERER) as Script
	if mr_script == null:
		_fail("MapRenderer script did not load")
		return false
	if not mr_script.can_instantiate():
		_fail("MapRenderer cannot instantiate (parse error in a depended script)")
		return false
	_mr = mr_script.new() as Node
	if _mr == null:
		_fail("MapRenderer.new() returned null")
		return false
	_mr.name = "MapRenderer"
	var ui := CanvasLayer.new()
	ui.name = "UI"
	_mr.add_child(ui)
	root.add_child(_mr)
	await process_frame
	await process_frame
	if _mr.get_node_or_null("UI") == null:
		_fail("MapRenderer UI layer missing")
		return false
	_pass("MapRenderer mounted")
	return true


func _make_formation(fid: String, ftype: String, unit_name: String) -> Object:
	var f: Object = _form_scr.new() as Object
	if f == null:
		return null
	f.set("formation_id", fid)
	f.set("country_tag", TAG)
	f.set("formation_type", ftype)
	f.set("name", unit_name)
	f.set("stationed_province_id", -1)
	f.set("strength", 1.0)
	f.set("organization", 1.0)
	f.set("readiness", 1.0)
	if f.has_method("set_meta"):
		f.set_meta("toe_fill", 1.0)
	if _lm != null and _lm.has_method("register_formation"):
		_lm.call("register_formation", f)
	return f


func _open_card(formation: Object) -> Node:
	if _mr == null or formation == null:
		return null
	_mr.call("_show_unit_detail_popup", formation)
	var ui: Node = _mr.get_node_or_null("UI")
	if ui == null:
		return null
	var card: Node = ui.get_node_or_null("UnitDetailPopup")
	if card != null and _strip != null:
		_strip.call("apply_open_fight_visibility", card, formation)
	return card


func _card_all_text(card: Node) -> String:
	var bits: PackedStringArray = PackedStringArray()
	if card == null:
		return ""
	for ch in card.find_children("*", "Label", true, false):
		var lab := ch as Label
		if lab == null:
			continue
		var t := str(lab.text).strip_edges()
		if not t.is_empty():
			bits.append(t)
	return "\n".join(bits)


func _open_fight_btn(card: Node) -> Button:
	if card == null:
		return null
	return card.find_child("BtnOpenFight", true, false) as Button


func _assert_no_leaks(text: String, who: String, extra_forbid: Array) -> void:
	var blob := text
	if "TOE aircraft" in blob:
		_fail("%s leaked TOE aircraft: %s" % [who, blob])
		return
	if "naval_hull" in blob:
		_fail("%s leaked naval_hull: %s" % [who, blob])
		return
	if "{" in blob or "}" in blob:
		_fail("%s leaked raw JSON: %s" % [who, blob])
		return
	for item in extra_forbid:
		var needle := str(item)
		if needle.is_empty():
			continue
		if needle in blob:
			_fail("%s leaked [%s]: %s" % [who, needle, blob])
			return


func _assert_zero_toe_on_labels(card: Node, who: String) -> void:
	var face := _card_all_text(card)
	if "TOE" in face:
		_fail("%s composition labels still contain TOE: %s" % [who, face])
		return
	if "naval_hull" in face:
		_fail("%s composition labels leaked naval_hull: %s" % [who, face])
		return
	_pass("%s composition labels have zero TOE jargon" % who)


func _test_air_wing_card() -> void:
	var air: Object = _make_formation("polish_air_1", "air_wing", "1a Stormo")
	if air == null:
		_fail("air formation missing")
		return
	air.set("current_air_mission", "AIR_SUPERIORITY")
	air.set("design_id", "")
	air.set("air_design_id", "")
	if air.has_method("set_meta"):
		air.set_meta("aircraft_count", 72)
		air.set_meta("aircraft_max", 100)
		air.set_meta("air_range_km", 650)
		air.set_meta("aircraft_model", "Bf 109")
	var strip_text := ""
	if _strip.has_method("lines_for"):
		var raw: Variant = _strip.call("lines_for", air)
		if raw is PackedStringArray:
			strip_text = "\n".join(raw as PackedStringArray)
		elif raw is Array:
			var tmp: PackedStringArray = PackedStringArray()
			for item in (raw as Array):
				tmp.append(str(item))
			strip_text = "\n".join(tmp)
	_assert_no_leaks(strip_text, "air strip", ["TOE aircraft", "naval_hull"])
	if "Fighters" not in strip_text and "72 / 100" not in strip_text:
		_fail("air strip missing composition: %s" % strip_text)
		return
	if "Range 650 km" not in strip_text:
		_fail("air strip missing range: %s" % strip_text)
		return
	if "Air Superiority" not in strip_text and "Bf 109" not in strip_text:
		_fail("air strip missing model/mission: %s" % strip_text)
		return
	var card := _open_card(air)
	if card == null:
		_fail("air UnitDetailPopup missing")
		return
	var face := _card_all_text(card) + "\n" + strip_text
	_assert_no_leaks(face, "air card", ["TOE aircraft"])
	if "Fighters" not in face:
		_fail("air card missing Fighters: %s" % face)
		return
	if "72 / 100" not in face and "72 / 100 Fighters" not in face:
		_fail("air card missing 72 / 100 count: %s" % face)
		return
	if "Range 650 km" not in face:
		_fail("air card missing Range 650 km: %s" % face)
		return
	if "Air Superiority" not in face and "Bf 109" not in face:
		_fail("air card missing model/mission: %s" % face)
		return
	var toe := card.find_child("ToeLabel", true, false) as Label
	if toe != null:
		if toe.autowrap_mode == TextServer.AUTOWRAP_OFF:
			_fail("air ToeLabel autowrap is off")
			return
		if toe.clip_text:
			_fail("air ToeLabel still clips")
			return
	var btn := _open_fight_btn(card)
	if btn == null:
		_fail("air card missing BtnOpenFight node")
		return
	if btn.visible:
		_fail("air card Open fight must be hidden")
		return
	_assert_zero_toe_on_labels(card, "air wing")
	_pass("air wing card: composition + Open fight hidden")


func _test_fleet_card() -> void:
	var fleet: Object = _make_formation("polish_fleet_1", "fleet", "Regia Marina")
	if fleet == null:
		_fail("fleet formation missing")
		return
	fleet.set("design_id", "")
	fleet.set("naval_design_id", "")
	if fleet.has_method("set_meta"):
		fleet.set_meta(
			"ship_class_counts",
			{"battleship": 2, "cruiser": 4, "destroyer": 6, "submarine": 3}
		)
		fleet.set_meta("ship_class_name", "Littorio-class")
		fleet.set_meta("ship_names", ["Cavour"])
	var strip_text := ""
	if _strip.has_method("lines_for"):
		var raw: Variant = _strip.call("lines_for", fleet)
		if raw is PackedStringArray:
			strip_text = "\n".join(raw as PackedStringArray)
		elif raw is Array:
			var tmp: PackedStringArray = PackedStringArray()
			for item in (raw as Array):
				tmp.append(str(item))
			strip_text = "\n".join(tmp)
	_assert_no_leaks(strip_text, "fleet strip", ["TOE ", "naval_hull"])
	if "Battleship" not in strip_text or "Cruiser" not in strip_text:
		_fail("fleet strip missing class counts: %s" % strip_text)
		return
	if "Destroyer" not in strip_text or "Submarine" not in strip_text:
		_fail("fleet strip missing DD/SS counts: %s" % strip_text)
		return
	if "Littorio-class" not in strip_text and "Cavour" not in strip_text:
		_fail("fleet strip missing class/ship names: %s" % strip_text)
		return
	var card := _open_card(fleet)
	if card == null:
		_fail("fleet UnitDetailPopup missing")
		return
	var face := _card_all_text(card) + "\n" + strip_text
	_assert_no_leaks(face, "fleet card", ["TOE ", "naval_hull"])
	if "Battleship" not in face or "Cruiser" not in face or "Destroyer" not in face or "Submarine" not in face:
		_fail("fleet card missing class counts: %s" % face)
		return
	if "Littorio-class" not in face and "Cavour" not in face:
		_fail("fleet card missing names: %s" % face)
		return
	var toe := card.find_child("ToeLabel", true, false) as Label
	if toe != null:
		if toe.autowrap_mode == TextServer.AUTOWRAP_OFF:
			_fail("fleet ToeLabel autowrap is off")
			return
		if toe.clip_text:
			_fail("fleet ToeLabel still clips")
			return
	var btn := _open_fight_btn(card)
	if btn == null:
		_fail("fleet card missing BtnOpenFight node")
		return
	if btn.visible:
		_fail("fleet card Open fight must be hidden")
		return
	_assert_zero_toe_on_labels(card, "fleet")
	_pass("fleet card: ship class counts + Open fight hidden")


func _test_space_card() -> void:
	var space_f: Object = _make_formation("polish_space_1", "space_wing", "Orbital Wing")
	if space_f == null:
		_fail("space formation missing")
		return
	var card := _open_card(space_f)
	if card == null:
		_fail("space UnitDetailPopup missing")
		return
	var btn := _open_fight_btn(card)
	if btn == null:
		_fail("space card missing BtnOpenFight node")
		return
	if btn.visible:
		_fail("space card Open fight must be hidden")
		return
	_assert_zero_toe_on_labels(card, "space")
	_pass("space unit card: Open fight hidden")


func _test_land_card() -> void:
	var land: Object = _make_formation("polish_land_1", "division", "Division 7")
	if land == null:
		_fail("land formation missing")
		return
	land.set("design_id", "infantry_division_1936")
	var card := _open_card(land)
	if card == null:
		_fail("land UnitDetailPopup missing")
		return
	var btn := _open_fight_btn(card)
	if btn == null:
		_fail("land card missing BtnOpenFight")
		return
	if btn.visible:
		_fail("land card Open fight must stay hidden when not in combat")
		return
	_pass("land unit card: Open fight hidden out of combat")
	land.set("is_in_combat", true)
	if _strip.has_method("apply_open_fight_visibility"):
		_strip.call("apply_open_fight_visibility", card, land)
	btn = _open_fight_btn(card)
	if btn == null or not btn.visible:
		_fail("land card View Battle must show when in combat")
		return
	if btn.text != "View Battle":
		_fail("in-combat land Open fight label is '%s' want View Battle" % btn.text)
		return
	_pass("land combat unit card: View Battle visible in combat")


func _test_fleet2_live_style() -> void:
	var fleet: Object = _make_formation("ITA_fleet_2", "fleet", "Fleet 2")
	if fleet == null:
		_fail("Fleet 2 formation missing")
		return
	fleet.set("design_id", "")
	fleet.set("naval_design_id", "")
	if fleet.has_method("set_meta"):
		fleet.set_meta("ship_class_counts", {"frigate": 8})
		fleet.set_meta("ship_class_name", "Ita Frigate 1936")
	var strip_text := ""
	if _strip.has_method("lines_for"):
		var raw: Variant = _strip.call("lines_for", fleet)
		if raw is PackedStringArray:
			strip_text = "\n".join(raw as PackedStringArray)
	if "Frigate" not in strip_text:
		_fail("Fleet 2 strip missing Frigates: %s" % strip_text)
		return
	var card := _open_card(fleet)
	if card == null:
		_fail("Fleet 2 UnitDetailPopup missing")
		return
	var face := _card_all_text(card)
	_assert_zero_toe_on_labels(card, "Fleet 2")
	if "TOE" in face:
		return
	if "Frigate" not in face:
		_fail("Fleet 2 card missing Frigates: %s" % face)
		return
	if "Ita Frigate 1936" not in face and "Frigate 1936" not in face:
		_fail("Fleet 2 card missing class name: %s" % face)
		return
	var btn := _open_fight_btn(card)
	if btn != null and btn.visible:
		_fail("Fleet 2 Open fight must be hidden")
		return
	_pass("Fleet 2 live-style card: 8 Frigates, zero TOE")


func _ensure_info_panel() -> Control:
	if _mr == null:
		return null
	var ui: Node = _mr.get_node_or_null("UI")
	if ui == null:
		return null
	var existing: Node = ui.get_node_or_null("InfoPanel")
	if existing is Control:
		return existing as Control
	var panel := PanelContainer.new()
	panel.name = "InfoPanel"
	panel.visible = true
	var scroll := ScrollContainer.new()
	scroll.name = "InfoScroll"
	var margin := MarginContainer.new()
	margin.name = "InfoContentMargin"
	var content := VBoxContainer.new()
	content.name = "InfoContent"
	margin.add_child(content)
	scroll.add_child(margin)
	panel.add_child(scroll)
	ui.add_child(panel)
	return panel


func _test_roma_stationed_air_wing_select() -> void:
	if _mr == null:
		_fail("MapRenderer missing for Roma inspector path")
		return
	var panel := _ensure_info_panel()
	if panel == null:
		_fail("InfoPanel skeleton missing")
		return
	var air: Object = _make_formation(ITA_WING_ID, "air_wing", "3a Stormo")
	if air == null:
		_fail("ITA_formation_3 missing")
		return
	air.set("country_tag", "ITA")
	air.set("stationed_province_id", ROMA_PID)
	if _lm != null and _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", "ITA")
	elif _lm != null and "player_country_tag" in _lm:
		_lm.set("player_country_tag", "ITA")
	air.set("current_air_mission", "AIR_SUPERIORITY")
	air.set("design_id", "")
	air.set("air_design_id", "")
	if air.has_method("set_meta"):
		air.set_meta("aircraft_count", 72)
		air.set_meta("aircraft_max", 100)
		air.set_meta("air_range_km", 650)
		air.set_meta("aircraft_model", "CR.32")
	if "selected_province_id" in _mr:
		_mr.set("selected_province_id", ROMA_PID)
	var mount_scr: GDScript = load(MOUNT) as GDScript
	if mount_scr == null:
		_fail("ProvinceHudMount failed to load")
		return
	var mount: Node = mount_scr.new()
	mount.name = "ProvinceHudMount"
	root.add_child(mount)
	await _flush()
	if mount.has_method("sync_to_selected_province"):
		mount.call("sync_to_selected_province")
	var stationed: Node = root.find_child("ProvinceStationedUnits", true, false)
	if stationed == null:
		stationed = panel.find_child("ProvinceStationedUnits", true, false)
	if stationed == null:
		_fail("Stationed Units section missing from Roma inspector")
		return
	if stationed.has_method("bind_province"):
		stationed.call("bind_province", ROMA_PID)
	await _flush()
	var chip: Button = null
	if stationed.has_method("find_chip"):
		chip = stationed.call("find_chip", ITA_WING_ID) as Button
	if chip == null:
		chip = stationed.find_child("StationedUnitChip_%s" % ITA_WING_ID, true, false) as Button
	if chip == null:
		_fail("Roma inspector missing clickable chip for ITA_formation_3")
		return
	if "Air Wing" not in chip.text and "3a Stormo" not in chip.text:
		_fail("stationed chip caption not Air Wing: %s" % chip.text)
		return
	chip.pressed.emit()
	await _flush()
	var ui: Node = _mr.get_node_or_null("UI")
	var card: Node = null
	if ui != null:
		card = ui.get_node_or_null("UnitDetailPopup")
	if card == null:
		card = root.find_child("UnitDetailPopup", true, false)
	if card == null:
		_fail("clicking ITA_formation_3 did not open Air Wing unit card")
		return
	if _strip != null:
		_strip.call("apply_open_fight_visibility", card, air)
	var face := _card_all_text(card)
	_assert_zero_toe_on_labels(card, "ITA_formation_3 inspector")
	if "TOE" in face or "naval_hull" in face:
		return
	if "{" in face or "}" in face:
		_fail("ITA_formation_3 card leaked JSON: %s" % face)
		return
	if "aircraft" not in face.to_lower() and "Fighter" not in face and "72" not in face:
		_fail("ITA_formation_3 card missing aircraft composition: %s" % face)
		return
	var btn := _open_fight_btn(card)
	if btn == null:
		_fail("ITA_formation_3 card missing BtnOpenFight node")
		return
	if btn.visible:
		_fail("ITA_formation_3 Open fight must be hidden")
		return
	_pass("Roma inspector stationed Air Wing chip opens ITA_formation_3 card")
	if _lm != null and _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", TAG)
	elif _lm != null and "player_country_tag" in _lm:
		_lm.set("player_country_tag", TAG)
	if is_instance_valid(mount):
		mount.queue_free()


func _test_advisor_compact_and_chip_clearance() -> void:
	var leui: Node = root.get_node_or_null("LeaderEventUI")
	if leui == null:
		_fail("LeaderEventUI missing")
		return
	leui.set("force_toast_ui", true)
	if leui.has_method("clear_persistent_alerts"):
		leui.call("clear_persistent_alerts")
	if leui.has_method("dismiss_tech_advisor"):
		leui.call("dismiss_tech_advisor")
	var radar_id := str(leui.call(
		"post_persistent_alert",
		"research_complete",
		TITLE_RADAR,
		"New production and capabilities are now available.",
		"research",
		{"tag": TAG, "tech_id": "early_radar"},
	))
	await _flush()
	var chip_btn: Button = leui.call("find_alert_open_button", radar_id)
	if chip_btn == null:
		_fail("Completed Research chip missing")
		return
	var chip_ctrl: Control = chip_btn
	var chip_panel := chip_btn.get_parent()
	if chip_panel is Control:
		chip_ctrl = chip_panel as Control
		if chip_ctrl.get_parent() is Control and str(chip_ctrl.get_parent().name).begins_with("Alert_"):
			chip_ctrl = chip_ctrl.get_parent() as Control
	if chip_btn.get_parent() != null and chip_btn.get_parent().get_parent() is Control:
		var maybe_alert := chip_btn.get_parent().get_parent() as Control
		if str(maybe_alert.name).begins_with("Alert_"):
			chip_ctrl = maybe_alert
	var payload := {
		"advisor_line_name": "High Command · Tech Advisor",
		"completed_name": "Early Radar",
		"recommendation_line": "High Command recommends Radio as the next research step for the radar net.",
		"banked_label": "Banked RP: 8.0 / 12.0 (20/30 days — applies to next tech)",
		"has_recommendation": true,
		"recommended_name": "Radio",
		"recommended_tech_id": "radio",
		"tag": TAG,
	}
	leui.call("present_tech_advisor", payload)
	await _flush()
	var host: Node = leui.find_child("TechAdvisorHost", true, false)
	if host == null:
		host = root.find_child("TechAdvisorHost", true, false)
	if host == null:
		_fail("TechAdvisorHost missing")
		return
	var card: Control = host.find_child("TechAdvisorCard", true, false) as Control
	if card == null:
		_fail("TechAdvisorCard panel missing")
		return
	if card.has_method("reset_size"):
		card.reset_size()
	await _flush()
	var h := card.size.y
	var min_h := card.get_combined_minimum_size().y
	if h >= 420.0:
		_fail("TechAdvisorCard height %.1f stretches (want < 420)" % h)
		return
	if min_h > 8.0 and h > min_h + 80.0:
		_fail("TechAdvisorCard height %.1f not close to min %.1f" % [h, min_h])
		return
	if h > 800.0 * 0.55:
		_fail("TechAdvisorCard height %.1f still fills toward 800" % h)
		return
	_pass("TechAdvisorCard compact height %.0f (min %.0f)" % [h, min_h])
	var crect := card.get_global_rect()
	if crect.position.x + 0.5 < 544.0:
		_fail("TechAdvisorCard left edge %.1f overlaps Roma inspector (want x>=544)" % crect.position.x)
		return
	if crect.end.x > 1280.0 - 16.0 + 0.5:
		_fail("TechAdvisorCard right edge %.1f exceeds 1280-16" % crect.end.x)
		return
	var inspector_zone := Rect2(0.0, 0.0, 532.0, 800.0)
	if crect.intersects(inspector_zone):
		_fail("TechAdvisorCard %s intersects inspector zone %s" % [str(crect), str(inspector_zone)])
		return
	if not VIEW.encloses(crect) and not VIEW.merge(crect).is_equal_approx(VIEW):
		# Fully inside: every edge of crect is inside VIEW.
		var inside := (
			crect.position.x >= VIEW.position.x - 0.5
			and crect.position.y >= VIEW.position.y - 0.5
			and crect.position.x + crect.size.x <= VIEW.size.x + 0.5
			and crect.position.y + crect.size.y <= VIEW.size.y + 0.5
		)
		if not inside:
			_fail("TechAdvisorCard %s not inside 1280x800" % str(crect))
			return
	_pass("TechAdvisorCard fully inside 1280×800 %s" % str(crect))
	var chip_rect := chip_ctrl.get_global_rect()
	if chip_btn.get_parent() is Control:
		var parent_r := (chip_btn.get_parent() as Control).get_global_rect()
		if parent_r.size.x >= chip_rect.size.x:
			chip_rect = parent_r
	if chip_ctrl.get_global_rect().size.x > chip_rect.size.x:
		chip_rect = chip_ctrl.get_global_rect()
	if crect.intersects(chip_rect):
		_fail("TechAdvisorCard %s intersects chip %s" % [str(crect), str(chip_rect)])
		return
	_pass("TechAdvisorCard does not overlap Completed Research chip %s" % str(chip_rect))
	leui.call("clear_persistent_alerts")
	leui.call("dismiss_tech_advisor")
	leui.set("force_toast_ui", false)


func _cleanup() -> void:
	var leui: Node = root.get_node_or_null("LeaderEventUI")
	if leui != null:
		if leui.has_method("clear_persistent_alerts"):
			leui.call("clear_persistent_alerts")
		if leui.has_method("dismiss_tech_advisor"):
			leui.call("dismiss_tech_advisor")
		leui.set("force_toast_ui", false)
	if _mr != null and is_instance_valid(_mr):
		_mr.queue_free()
	_mr = null
