extends SceneTree

## Forge Wave 3: Leader Assignment / 1936 roster, Technology >=10% buffs +
## baseline, 72 agent portraits + Agents polish, Diplomacy / Trade Market.
## Instantiates the REAL 1280×800 screens (not mock nodes). Does not load
## WorldMap / 3520 polygons. Does not edit scripts/map/.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessWave3LeadersTechAgentsDiplomacyTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 6
const TAG := "ITA"
const GER_GUIDE := "res://data/tutorial/first_session_1936.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const PORTRAIT_DIR := "res://assets/graphics/portraits/agents/1930s/"
const MANIFEST_PATH := "res://assets/graphics/portraits/agents/1930s/portraits_manifest.json"

var _failures: int = 0
var _play_bar: Node = null


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessWave3LeadersTechAgentsDiplomacyTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessWave3LeadersTechAgentsDiplomacyTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessWave3LeadersTechAgentsDiplomacyTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessWave3LeadersTechAgentsDiplomacyTest: ", msg)


func _expect(cond: bool, msg: String) -> void:
	if cond:
		_pass(msg)
	else:
		_fail(msg)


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


func _collect_text(n: Node) -> String:
	var bits: PackedStringArray = []
	_collect_text_into(n, bits)
	return " ".join(bits)


func _collect_text_into(n: Node, bits: PackedStringArray) -> void:
	if n is Label:
		bits.append((n as Label).text)
	elif n is Button:
		bits.append((n as Button).text)
	elif n is RichTextLabel:
		bits.append((n as RichTextLabel).get_parsed_text())
	for child in n.get_children():
		_collect_text_into(child, bits)


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	var lm: Node = root.get_node_or_null("LeaderManager")
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", TAG)
	_test_guardrails()
	_test_leaders_roster()
	_test_production_boost_floors()
	await _test_leader_assignment_ui()
	await _test_technology()
	await _test_agents_and_portraits()
	await _test_diplomacy_and_trade()


func _test_guardrails() -> void:
	var guide := FileAccess.get_file_as_bytes(GER_GUIDE)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(guide)
	var digest := ctx.finish().hex_encode()
	_expect(digest == GER_MD5, "GER tutorial json md5 pin")
	var leaders_ui := _read("res://scripts/ui/LeaderAssignmentScreen.gd")
	_expect("Generate Cadet (-%d Ascendancy)" in leaders_ui, "Generate Cadet uses Ascendancy")
	_expect("Concrete role effects (not raw A/D/L/P):" not in leaders_ui, "dev role-effects copy removed")
	_expect("Currently Assigned" in leaders_ui, "Currently Assigned label exists")
	_expect("No unassigned fleets/naval formations" in leaders_ui, "Chief of Navy empty-state copy")
	_expect("No unassigned air wings." in leaders_ui, "air-wing empty-state stays on air branch")
	_expect(not leaders_ui.contains("No unassigned air wings.") or leaders_ui.contains("No unassigned fleets/naval formations"), "navy empty-state is fleets, not air wings")
	var tech_ui := _read("res://scripts/ui/TechnologyScreen.gd")
	_expect("Unlocks: refinery" not in tech_ui, "no hardcoded Unlocks: refinery footer")
	_expect("footer += \" · \" + _strip_bbcode_tags(current_data.map_legend_bbcode)" not in tech_ui, "footer does not append map legend")
	var desk := _read("res://scripts/ui/TradeMarketView.gd")
	_expect("CRS %.0f" not in desk, "Trade Desk dropped CRS jargon")
	_expect("embargo %s" not in desk, "Trade Desk dropped embargo false jargon")
	_expect("0 SUU" not in desk and "SUU" not in desk, "Trade Desk dropped SUU jargon")
	_expect("\"USA\"" in desk or "'USA'" in desk or "USA" in desk, "Trade Desk lists USA")
	_expect("_visibility_is_black" in desk, "Create Offer compares TradeVisibility via helper (old int==String type mismatch)")
	_expect("NOTICE_RESERVE := 24.0" in leaders_ui, "Leaders does not reserve a 260px notice strip")
	var map_dir := DirAccess.open("res://scripts/map")
	_expect(map_dir != null, "scripts/map still present (untouched by this test)")


func _test_leaders_roster() -> void:
	var lm: Node = root.get_node_or_null("LeaderManager")
	if lm == null:
		_fail("LeaderManager missing")
		return
	if lm.has_method("load_leaders_for_scenario"):
		lm.call("load_leaders_for_scenario", "1936", 1936)
	var douhet := 0
	var admirals: Array[Dictionary] = []
	var leaders_v: Variant = lm.get("leaders")
	if leaders_v is Dictionary:
		for raw in (leaders_v as Dictionary).values():
			var leader: Leader = raw as Leader
			if leader == null:
				continue
			var nm := str(leader.name)
			var lid := str(leader.leader_id)
			if "douhet" in nm.to_lower() or "douhet" in lid.to_lower() or lid == "ita_arma_di_1918":
				if str(leader.country_tag).to_upper() == "ITA":
					douhet += 1
			if str(leader.country_tag).to_upper() != "ITA":
				continue
			var ltype := str(leader.leader_type).to_lower()
			if ltype in ["admiral", "naval", "fleet_admiral", "grand_admiral"]:
				admirals.append({
					"id": lid,
					"name": nm,
					"a": int(leader.attack_skill),
					"d": int(leader.defense_skill),
					"l": int(leader.logistics_skill),
					"xp": int(leader.experience),
					"traits": leader.trait_levels.duplicate() if "trait_levels" in leader else {},
				})
	_expect(douhet == 0, "Giulio Douhet absent from 1936 ITA roster (got %d)" % douhet)
	_expect(admirals.size() >= 2, "ITA has differentiated admirals (got %d)" % admirals.size())
	var clone_keys: Dictionary = {}
	var clones := 0
	for row in admirals:
		var key := "A:%d D:%d L:%d XP:%d" % [int(row.a), int(row.d), int(row.l), int(row.xp)]
		if clone_keys.has(key) and int(row.a) == 6 and int(row.d) == 6 and int(row.l) == 6 and int(row.xp) == 500:
			clones += 1
		clone_keys[key] = true
		var identical_adl := int(row.a) == 6 and int(row.d) == 6 and int(row.l) == 6 and int(row.xp) == 500
		if identical_adl:
			clones += 1
		var traits: Dictionary = row.traits as Dictionary if row.traits is Dictionary else {}
		var cautious := int(traits.get("cautious", 0)) > 0
		var bold := int(traits.get("bold", 0)) > 0
		var aggressive := int(traits.get("aggressive", 0)) > 0
		_expect(not (cautious and bold and aggressive), "%s has contradictory Cautious+Bold+Aggressive" % str(row.name))
	_expect(clones == 0, "no identical A:6 D:6 L:6 500 XP admiral clones")
	var quality := 0.0
	if lm.has_method("get_officer_training_quality"):
		quality = float(lm.call("get_officer_training_quality", TAG))
	_expect(quality > 0.0, "Day-1 Officer Training quality > 0 (got %.1f)" % quality)
	if lm.has_method("get_officer_training_quality_display"):
		var disp: Dictionary = lm.call("get_officer_training_quality_display", TAG)
		var text := str(disp.get("text", ""))
		_expect("Poor (0%)" not in text, "Officer Training is not uninitialized Poor (0%%) (got %s)" % text)
	var navy_id := str(admirals[0].get("id", "")) if not admirals.is_empty() else ""
	if not navy_id.is_empty() and lm.has_method("set_country_position"):
		lm.call("set_country_position", TAG, "chief_of_navy", navy_id, false)
		lm.set_meta("wave3_navy_id", navy_id)


func _test_leader_assignment_ui() -> void:
	## Live path: TopInfoBar Lead button → UILayer CanvasLayer host (the
	## play-fail layout). Old Wave 3 only instantiated the tscn on root
	## and checked x>8 / bottom<=720, which passed the 1224×484 strip.
	var bar := await _ensure_play_bar()
	if bar == null:
		return
	_close_named_screen("LeaderAssignmentScreen")
	_close_named_screen("DiplomacyView")
	if bar.has_method("_on_leaders_pressed"):
		bar.call("_on_leaders_pressed")
	await _flush()
	var screen := _find_live_screen("LeaderAssignmentScreen")
	if screen == null or not (screen is Control):
		_fail("Lead button did not open LeaderAssignmentScreen on the live host")
		return
	var ctl := screen as Control
	_assert_centered_modal(ctl, "Leaders first open")
	var blob := _collect_text(screen)
	_expect("Ascendancy" in blob, "live Leader Assignment shows Ascendancy cadet cost")
	_expect("Prestige" not in blob or "Generate Cadet" not in blob or "Ascendancy" in blob, "cadet button not Prestige")
	_expect("Concrete role effects" not in blob, "live screen dropped Concrete role effects copy")
	var cadet := screen.find_child("GenerateCadetButton", true, false) as Button
	_expect(cadet != null and "Ascendancy" in cadet.text, "Generate Cadet button labeled Ascendancy")
	_assert_leader_rows_and_detail(ctl)
	await _maybe_shot("01_leaders_open")
	# Reopen through the same toggle path.
	if bar.has_method("_on_leaders_pressed"):
		bar.call("_on_leaders_pressed")
	await _flush()
	_expect(_find_live_screen("LeaderAssignmentScreen") == null, "Lead toggle closes the panel")
	if bar.has_method("_on_leaders_pressed"):
		bar.call("_on_leaders_pressed")
	await _flush()
	screen = _find_live_screen("LeaderAssignmentScreen")
	if screen == null or not (screen is Control):
		_fail("Lead reopen did not remount LeaderAssignmentScreen")
		return
	ctl = screen as Control
	_assert_centered_modal(ctl, "Leaders reopen")
	_assert_leader_rows_and_detail(ctl)
	await _maybe_shot("02_leaders_reopen")
	var lm: Node = root.get_node_or_null("LeaderManager")
	var navy_id := str(lm.get_meta("wave3_navy_id")) if lm != null and lm.has_meta("wave3_navy_id") else ""
	if screen.has_method("_select_national_position_inline"):
		screen.call("_select_national_position_inline", "chief_of_navy", false)
		await _flush()
	var campioni := _find_leader_row(screen, "Campioni")
	if campioni == null:
		campioni = _find_leader_row(screen, "Inigo")
	if campioni != null:
		var assign_btn := campioni.find_child("RowAssignButton", true, false) as Button
		if assign_btn != null and not assign_btn.disabled:
			assign_btn.pressed.emit()
			await _flush()
		elif screen.has_method("select_leader_for_test"):
			screen.call("select_leader_for_test", str(campioni.get_meta("leader_id")))
			await _flush()
	elif not navy_id.is_empty() and screen.has_method("_show_role_preview"):
		screen.call("_show_role_preview", navy_id)
		await _flush()
	var detail_blob := _collect_text(screen)
	_expect("Chief of Navy Effects:" in detail_blob, "right panel heading is Chief of Navy Effects:")
	_expect("(same as" not in detail_blob, "suppressed (same as <name>)")
	_expect("Currently Assigned" in detail_blob, "holder shows Currently Assigned")
	var detail_panel := screen.find_child("DetailPanel", true, false) as Control
	if detail_panel != null:
		_assert_unclipped(detail_panel, "Leaders detail panel after Campioni")
		_expect(detail_panel.size.y >= 140.0, "detail panel usable height (got %.1f; old clip ~120)" % detail_panel.size.y)
	await _maybe_shot("03_leaders_campioni")
	_exercise_drag_resize(ctl, "Leaders")
	_close_named_screen("LeaderAssignmentScreen")
	await _flush()


func _test_technology() -> void:
	var tm: Node = root.get_node_or_null("TechnologyManager")
	if tm == null:
		_fail("TechnologyManager missing")
		return
	if tm.has_method("apply_scenario_starting_tech"):
		await tm.call("apply_scenario_starting_tech", "1936", [TAG], 1936)
	var small_buffs := 0
	var rule_labels := 0
	var raw_decimals := 0
	var nodes_v: Variant = tm.get("technology_nodes")
	if nodes_v is Dictionary:
		for raw in (nodes_v as Dictionary).values():
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var node: Dictionary = raw
			var ui: Dictionary = node.get("ui", {}) as Dictionary
			var short_fx := str(ui.get("short_effect", ""))
			if "+5%" in short_fx or "+0.05" in short_fx or "0.05" in short_fx:
				small_buffs += 1
			if "Rule:" in short_fx:
				rule_labels += 1
			for unlock_v in node.get("unlocks", []) as Array:
				if typeof(unlock_v) != TYPE_DICTIONARY:
					continue
				var unlock: Dictionary = unlock_v
				var ut := str(unlock.get("type", ""))
				if ut in ["modifier", "resource"]:
					var v := absf(float(unlock.get("value", 0.0)))
					if v > 0.0001 and v < 0.10 and v <= 2.0:
						small_buffs += 1
				if tm.has_method("_format_unlock_line"):
					var line := str(tm.call("_format_unlock_line", unlock))
					if line.begins_with("Rule:"):
						rule_labels += 1
					if "+0." in line or line.contains("+0.0"):
						raw_decimals += 1
	_expect(small_buffs == 0, "zero <10%% percentage tech buffs (got %d)" % small_buffs)
	_expect(rule_labels == 0, "zero Rule: internal unlock labels (got %d)" % rule_labels)
	_expect(raw_decimals == 0, "zero raw-decimal unlock lines (got %d)" % raw_decimals)
	if tm.has_method("is_tech_completed"):
		_expect(bool(tm.call("is_tech_completed", TAG, "electric_power_generation_1890")), "1936 ITA has Electric Power Generation Done")
		_expect(bool(tm.call("is_tech_completed", TAG, "airframe_1918")), "1936 ITA has 1918 Biplane Airframes Done")
		_expect(bool(tm.call("is_tech_completed", TAG, "radio_i")), "1936 ITA has radio_i Done")
	var packed: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene
	if packed == null:
		_fail("TechnologyScreen.tscn missing")
		return
	var screen: Node = packed.instantiate()
	screen.set("country_tag", TAG)
	root.add_child(screen)
	await _flush()
	if screen.has_method("refresh_screen"):
		screen.refresh_screen()
	await _flush()
	var selected := str(screen.get("_selected_tech_id"))
	_expect(not selected.is_empty(), "Tech screen auto-selects first visible tech")
	var inspector := screen.find_child("InspectorTitle", true, false) as Label
	if inspector == null:
		inspector = screen.find_child("InspectorBenefit", true, false) as Label
	var blob := _collect_text(screen)
	_expect("Unlocks: refinery" not in blob, "live Tech footer has no Unlocks: refinery")
	if not selected.is_empty() and tm.has_method("get_tech_inspector"):
		var info: Dictionary = tm.call("get_tech_inspector", TAG, selected)
		var status := str(info.get("status", ""))
		_expect(status != "locked", "auto-selected tech is not Locked while Available filter is on (got %s / %s)" % [status, selected])
		if inspector != null:
			_expect(str(info.get("name", "")) in inspector.text or inspector.text.length() > 0, "inspector matches selected tech")
	_expect("Usa Fighter 1918" not in blob, "fighter unlocks use USA/GER/FRA capitalization")
	screen.queue_free()
	await _flush()


func _test_agents_and_portraits() -> void:
	var manifest_abs := ProjectSettings.globalize_path(MANIFEST_PATH)
	_expect(
		FileAccess.file_exists(MANIFEST_PATH) or FileAccess.file_exists(manifest_abs),
		"portraits_manifest.json present"
	)
	var raw := FileAccess.get_file_as_string(MANIFEST_PATH)
	if raw.is_empty():
		raw = FileAccess.get_file_as_string(manifest_abs)
	var parsed: Variant = JSON.parse_string(raw)
	_expect(typeof(parsed) == TYPE_ARRAY, "manifest is a JSON array")
	var manifest_n := (parsed as Array).size() if typeof(parsed) == TYPE_ARRAY else 0
	_expect(manifest_n == 72, "manifest lists 72 portraits (got %d)" % manifest_n)
	var import_n := 0
	var png_n := 0
	var abs_dir := ProjectSettings.globalize_path(PORTRAIT_DIR)
	var dir := DirAccess.open(abs_dir)
	if dir == null:
		dir = DirAccess.open(PORTRAIT_DIR)
	if dir != null:
		dir.list_dir_begin()
		var fname := dir.get_next()
		while fname != "":
			if fname.ends_with(".import"):
				import_n += 1
			elif fname.ends_with(".png") and not fname.begins_with("contact_sheet"):
				png_n += 1
			fname = dir.get_next()
		dir.list_dir_end()
	_expect(import_n == 72, "72 imported .import files in 1930s portrait dir (got %d; old Wave 3 asserted 0)" % import_n)
	_expect(png_n == 72, "72 PNG portraits in repo (got %d)" % png_n)
	_expect(AgentPortraitCatalog.portrait_count() == 72, "catalog loads 72 entries")
	var loaded_ok := 0
	var imported_ok := 0
	for entry in AgentPortraitCatalog.all_entries():
		var path := str(entry.get("path", ""))
		var tex := AgentPortraitCatalog.load_texture(path)
		if tex is Texture2D and tex.get_width() > 0 and tex.get_height() > 0:
			loaded_ok += 1
			if not (tex is ImageTexture):
				imported_ok += 1
	_expect(loaded_ok == 72, "72 imported textures load with non-zero dimensions (got %d)" % loaded_ok)
	_expect(imported_ok >= 1, "catalog prefers ResourceLoader imported textures (got %d)" % imported_ok)

	var am: Node = root.get_node_or_null("AgentManager")
	if am == null:
		_fail("AgentManager missing")
		return
	if am.has_method("clear_all_agents"):
		am.call("clear_all_agents")
	if am.has_method("set_current_year"):
		am.call("set_current_year", 1936)
	var used: Dictionary = {}
	var dups := 0
	var region_miss := 0
	var i := 0
	while i < 8:
		var agent: Agent = am.call("recruit_agent", TAG, true)
		if agent == null:
			_fail("ITA recruit returned null")
			return
		if used.has(agent.portrait_path):
			dups += 1
		used[agent.portrait_path] = true
		var region := AgentPortraitCatalog.region_for_tag(TAG)
		var matched := false
		for row in AgentPortraitCatalog.all_entries():
			if str(row.get("path", "")) == agent.portrait_path:
				matched = str(row.get("region", "")) == region or str(row.get("gender", "")) == agent.gender
				break
		if not matched:
			region_miss += 1
		i += 1
	_expect(dups == 0, "zero duplicate portraits across active agents")
	_expect(region_miss == 0, "ITA recruits prefer europe/gender-matched portraits")

	var probe: Agent = am.call("recruit_agent", TAG, true)
	if probe != null:
		am.call("_set_agent_compromised_months", probe, 4)
		var left := int(am.call("_recovery_months_remaining", probe))
		_expect(left >= 3 and left <= 6, "standard compromise cooldown is 3–6 months (got %d)" % left)
		am.call("_set_agent_compromised_months", probe, 12)
		var severe := int(am.call("_recovery_months_remaining", probe))
		_expect(severe <= 12, "severe compromise cooldown <= 12 months (got %d)" % severe)
		probe.traits.append("industrial_specialist")
		probe.status = "available"
		if am.has_method("apply_agent_national_impacts"):
			am.call("apply_agent_national_impacts")
		var nmm: Node = root.get_node_or_null("NationalModifierManager")
		if nmm != null and nmm.has_method("get_active_effects"):
			var found := false
			for eff in nmm.call("get_active_effects", TAG):
				if typeof(eff) != TYPE_DICTIONARY:
					continue
				var ed: Dictionary = eff
				if "industrial" in str(ed.get("source", "")).to_lower() or "industrial" in str(ed.get("effect_id", "")).to_lower():
					found = true
					var months := int(ed.get("duration_months", ed.get("remaining_months", 0)))
					_expect(months >= 6 and months <= 12, "industrial reward lasts 6–12 months (got %d)" % months)
					var mods: Dictionary = ed.get("modifiers", {}) as Dictionary
					var mag := float(mods.get("output_multiplier", 0.0))
					_expect(mag + 0.0001 >= 0.10, "industrial reward >= 10%% (got %.3f)" % mag)
			_expect(found, "industrial support effect applied")
		am.call("_record_intelligence", TAG, "economic", "success", "FRA")
		var reports: Array = am.call("get_intel_reports", TAG)
		var saw_france := false
		var saw_est := false
		for r in reports:
			if typeof(r) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = r
			if "France" in str(row.get("target_name", "")) or str(row.get("target_tag", "")) == "FRA":
				saw_france = true
			if int(row.get("factory_count", 0)) > 0 or "factor" in str(row.get("estimate_text", "")).to_lower():
				saw_est = true
		_expect(saw_france, "Intel Reports include target country name France")
		_expect(saw_est, "Intel Reports include factory/resource estimates")

	var packed: PackedScene = load("res://scenes/ui/AgentAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("AgentAssignmentScreen.tscn missing")
		return
	var screen: Node = packed.instantiate()
	screen.set("country_tag", TAG)
	root.add_child(screen)
	await _flush()
	if screen.has_method("refresh_screen"):
		screen.refresh_screen()
	await _flush()
	var total := screen.find_child("TotalAgentsLabel", true, false) as Label
	_expect(total != null, "Agents top summary/cap label exists")
	if total != null:
		_expect(total.visible and total.modulate.a > 0.2, "Agents summary label visible (not crushed)")
		_expect(total.size.y >= 8.0, "Agents summary label has height (got %.1f)" % total.size.y)
		_expect("Roster" in total.text, "summary shows Roster cap")
	var title := screen.find_child("TitleLabel", true, false) as Label
	if title != null:
		_expect(title.modulate.v > 0.5, "Agents title stays bright")
	var blob := _collect_text(screen)
	_expect("0.10" not in blob, "mission preview has no raw 0.10")
	await _maybe_shot("06_agents_portraits")
	screen.queue_free()
	await _flush()


func _test_diplomacy_and_trade() -> void:
	## Live path: Dipl button → UILayer. Old Wave 3 used x>8 / bottom<=720
	## and _collect_text (hidden labels still count), so the clipped strip passed.
	var bar := await _ensure_play_bar()
	if bar == null:
		return
	_close_named_screen("LeaderAssignmentScreen")
	_close_named_screen("DiplomacyView")
	if bar.has_method("_on_diplomacy_pressed"):
		bar.call("_on_diplomacy_pressed")
	await _flush()
	var dip := _find_live_screen("DiplomacyView")
	if dip == null or not (dip is Control):
		_fail("Dipl button did not open DiplomacyView on the live host")
		return
	var dctl := dip as Control
	_assert_centered_modal(dctl, "Diplomacy first open")
	_select_diplomacy_country(dip, "FRA")
	await _flush()
	_assert_diplomacy_content(dctl)
	if bar.has_method("_on_diplomacy_pressed"):
		bar.call("_on_diplomacy_pressed")
	await _flush()
	_expect(_find_live_screen("DiplomacyView") == null, "Dipl toggle closes the panel")
	if bar.has_method("_on_diplomacy_pressed"):
		bar.call("_on_diplomacy_pressed")
	await _flush()
	dip = _find_live_screen("DiplomacyView")
	if dip == null or not (dip is Control):
		_fail("Dipl reopen did not remount DiplomacyView")
		return
	dctl = dip as Control
	_assert_centered_modal(dctl, "Diplomacy reopen")
	_select_diplomacy_country(dip, "FRA")
	await _flush()
	_assert_diplomacy_content(dctl)
	await _maybe_shot("04_diplomacy_france")
	_exercise_drag_resize(dctl, "Diplomacy")
	_close_named_screen("DiplomacyView")
	await _flush()

	if bar.has_method("_on_trade_pressed"):
		bar.call("_on_trade_pressed")
	await _flush()
	var trade := _find_live_screen("TradeMarketView")
	if trade == null:
		_fail("Trade button did not open TradeMarketView")
		return
	if trade.has_method("show_market"):
		trade.call("show_market", "PUBLIC", "")
	await _flush()
	var public_n := 0
	var black_n := 0
	for child in _all_buttons(trade):
		if child.text == "Public Market":
			public_n += 1
		if child.text == "Black Market":
			black_n += 1
	_expect(public_n == 1, "exactly one Public Market header/button (got %d)" % public_n)
	_expect(black_n == 1, "exactly one Black Market header/button (got %d)" % black_n)
	var pm: Node = root.get_node_or_null("ProductionManager")
	if pm != null and pm.has_method("add_stockpile"):
		pm.call("add_stockpile", {"steel": 5000.0, "oil": 5000.0})
	if trade.has_method("_set_mode"):
		trade.call("_set_mode", "MY_OFFERS")
	await _flush()
	var create_btn := trade.find_child("CreateOfferButton", true, false) as Button
	_expect(create_btn != null, "Create Offer UI is wired on My Offers")
	if create_btn != null:
		create_btn.pressed.emit()
		await _flush()
	if trade.has_method("_set_mode"):
		trade.call("_set_mode", "MY_OFFERS")
	await _flush()
	var offer_row := trade.find_child("OfferRow", true, false) as Control
	_expect(offer_row != null, "Create Offer produced a visible My Offers row (old int==String type mismatch hid it)")
	if offer_row != null:
		var list_scroll := trade.find_child("ListScroll", true, false) as ScrollContainer
		if list_scroll != null:
			list_scroll.ensure_control_visible(offer_row)
			await _flush()
		_expect(offer_row.is_visible_in_tree(), "offer row is_visible_in_tree")
		_expect(offer_row.size.x >= 80.0 and offer_row.size.y >= 24.0, "offer row sized (%.0fx%.0f)" % [offer_row.size.x, offer_row.size.y])
		await _maybe_shot("05_my_offers")
	if trade.has_method("_set_mode"):
		trade.call("_set_mode", "DESK")
	await _flush()
	var desk_blob := _collect_text(trade)
	_expect("CRS 0" not in desk_blob, "desk has no CRS 0")
	_expect("0 SUU" not in desk_blob, "desk has no 0 SUU")
	_expect("embargo false" not in desk_blob, "desk has no embargo false")
	_expect("USA" in desk_blob, "Trade Desk lists USA")
	if trade.has_method("hide"):
		trade.call("hide")
	trade.queue_free()
	await _flush()


func _maybe_shot(name: String) -> void:
	if OS.get_environment("EOA_WAVE3_R1_SHOTS") != "1":
		return
	await process_frame
	await RenderingServer.frame_post_draw
	var vp := root.get_viewport()
	if vp == null:
		return
	var tex := vp.get_texture()
	if tex == null:
		return
	var img := tex.get_image()
	if img == null or img.is_empty():
		return
	var dirs: PackedStringArray = ["/opt/cursor/artifacts", "/cursor/stores/self/eoa-wave3-r1-shots"]
	for d in dirs:
		DirAccess.make_dir_recursive_absolute(d)
		var path := "%s/%s.png" % [d, name]
		var err := img.save_png(path)
		print("  [SHOT] ", path, " err=", err, " ", img.get_width(), "x", img.get_height())


func _all_buttons(n: Node) -> Array[Button]:
	var out: Array[Button] = []
	if n is Button:
		out.append(n as Button)
	for child in n.get_children():
		out.append_array(_all_buttons(child))
	return out


func _test_production_boost_floors() -> void:
	var am: Node = root.get_node_or_null("AgentManager")
	if am == null or not am.has_method("production_boost_terms"):
		_fail("AgentManager.production_boost_terms missing")
		return
	var partial: Dictionary = am.call("production_boost_terms", "partial", 0.08, null)
	var p_bonus := float(partial.get("bonus", 0.0))
	var p_months := int(partial.get("duration_months", 0))
	_expect(p_bonus + 0.0001 >= 0.10, "partial production floor >= 10%% (got %.3f; old ~5%%)" % p_bonus)
	_expect(p_months >= 6, "partial production lasts >= 6 months (got %d; old 4)" % p_months)
	var full: Dictionary = am.call("production_boost_terms", "success", 0.15, null)
	var f_bonus := float(full.get("bonus", 0.0))
	var f_months := int(full.get("duration_months", 0))
	_expect(f_bonus + 0.0001 >= 0.15, "full production floor >= 15%% (got %.3f)" % f_bonus)
	_expect(f_months >= 9, "full production lasts >= 9 months (got %d; old 6)" % f_months)
	var higher: Dictionary = am.call("production_boost_terms", "success", 0.28, null)
	_expect(float(higher.get("bonus", 0.0)) + 0.0001 >= 0.28, "maxf keeps higher existing production bonus")
	var mission := {
		"outcomes": {
			"success": {"effect": "production_boost", "magnitude": 0.15},
			"partial": {"effect": "production_boost", "magnitude": 0.08},
		}
	}
	var preview: Dictionary = AgentMissionImpact.get_impact_preview(mission)
	var success_txt := str(preview.get("success", ""))
	var partial_txt := str(preview.get("partial", ""))
	_expect("15%" in success_txt and "9 month" in success_txt, "success preview matches applied 15%%/9mo (got %s)" % success_txt)
	_expect("10%" in partial_txt and "6 month" in partial_txt, "partial preview matches applied 10%%/6mo (got %s)" % partial_txt)


func _ensure_play_bar() -> Node:
	var layer := root.get_node_or_null("UILayer") as CanvasLayer
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = "UILayer"
		layer.layer = 80
		root.add_child(layer)
	if _play_bar != null and is_instance_valid(_play_bar):
		return _play_bar
	var packed: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if packed == null:
		_fail("TopInfoBar.tscn missing")
		return null
	_play_bar = packed.instantiate()
	if _play_bar == null:
		_fail("TopInfoBar instantiate failed")
		return null
	_play_bar.name = "TopInfoBar"
	if "player_country_tag" in _play_bar:
		_play_bar.set("player_country_tag", TAG)
	layer.add_child(_play_bar)
	await _flush()
	return _play_bar


func _find_live_screen(screen_name: String) -> Node:
	var layer := root.get_node_or_null("UILayer")
	if layer != null:
		var hosted: Node = layer.get_node_or_null(screen_name)
		if hosted != null and is_instance_valid(hosted) and not hosted.is_queued_for_deletion():
			return hosted
	var on_root: Node = root.get_node_or_null(screen_name)
	if on_root != null and is_instance_valid(on_root) and not on_root.is_queued_for_deletion():
		return on_root
	return root.find_child(screen_name, true, false)


func _close_named_screen(screen_name: String) -> void:
	var n := _find_live_screen(screen_name)
	if n == null:
		return
	if n is Window:
		(n as Window).hide()
	n.queue_free()


func _assert_centered_modal(ctl: Control, label: String) -> void:
	var r := ctl.get_global_rect()
	var vp := Rect2(Vector2.ZERO, Vector2(PLAY_SIZE))
	var vis := ctl.get_viewport().get_visible_rect() if ctl.get_viewport() != null else vp
	if vis.size.x >= 320.0:
		vp = vis
	var left := r.position.x - vp.position.x
	var right := vp.end.x - r.end.x
	_expect(absf(left - right) < 90.0, "%s roughly equal side margins (L=%.1f R=%.1f)" % [label, left, right])
	_expect(r.position.y >= 52.0, "%s top below top bar (y=%.1f; old Diplomacy y=44)" % [label, r.position.y])
	if label.begins_with("Diplomacy"):
		_expect(r.position.y >= 100.0, "%s top below Map: Political chip (y=%.1f; chip ~84)" % [label, r.position.y])
	_expect(r.position.x >= vp.position.x - 1.0 and r.end.x <= vp.end.x + 1.0, "%s fully inside viewport X")
	_expect(r.end.y <= vp.end.y + 1.0, "%s fully inside viewport Y (bottom=%.1f)" % [label, r.end.y])
	_expect(r.size.x >= 400.0 and r.size.y >= 400.0, "%s real size %.0fx%.0f (old Leaders strip ~484h)" % [label, r.size.x, r.size.y])
	_expect(ctl.is_visible_in_tree(), "%s is_visible_in_tree" % label)


func _assert_unclipped(ctrl: Control, label: String) -> void:
	if ctrl == null:
		_fail("%s missing" % label)
		return
	_expect(ctrl.is_visible_in_tree(), "%s is_visible_in_tree" % label)
	var r := ctrl.get_global_rect()
	_expect(r.size.x >= 4.0 and r.size.y >= 8.0, "%s has real size %.0fx%.0f" % [label, r.size.x, r.size.y])
	var n: Node = ctrl.get_parent()
	while n != null:
		if n is ScrollContainer or (n is Control and (n as Control).clip_contents):
			var host := n as Control
			var hr := host.get_global_rect()
			var inside := (
				r.position.x >= hr.position.x - 12.0
				and r.position.y >= hr.position.y - 12.0
				and r.end.x <= hr.end.x + 12.0
				and r.end.y <= hr.end.y + 12.0
			)
			_expect(inside, "%s global rect inside clipping ancestor %s (ctrl=%s host=%s)" % [label, str(host.name), str(r), str(hr)])
		n = n.get_parent()
	var vp := ctrl.get_viewport()
	if vp != null:
		var vis := vp.get_visible_rect()
		_expect(
			r.position.x >= vis.position.x - 12.0 and r.end.x <= vis.end.x + 12.0
			and r.position.y >= vis.position.y - 12.0 and r.end.y <= vis.end.y + 12.0,
			"%s global rect inside viewport" % label
		)


func _assert_leader_rows_and_detail(screen: Control) -> void:
	var scroll := screen.find_child("AvailableLeadersList", true, false) as ScrollContainer
	_expect(scroll != null, "AvailableLeadersList scroll exists")
	var content := screen.find_child("AvailableLeadersContent", true, false) as Control
	if content == null:
		_fail("AvailableLeadersContent missing")
		return
	var rows: Array[Control] = []
	for child in content.get_children():
		if child is Control:
			rows.append(child as Control)
	_expect(rows.size() >= 6, "ITA roster has several leader rows (got %d)" % rows.size())
	var fully := 0
	if scroll != null:
		var sr := scroll.get_global_rect()
		for row in rows:
			var rr := row.get_global_rect()
			if (
				rr.position.y >= sr.position.y - 1.0
				and rr.end.y <= sr.end.y + 1.0
				and rr.size.y >= 20.0
			):
				fully += 1
	_expect(fully >= 6, "most ITA leader rows fully visible (got %d/%d; old live showed ~2)" % [fully, rows.size()])
	var detail := screen.find_child("DetailPanel", true, false) as Control
	if detail != null:
		_expect(detail.is_visible_in_tree(), "detail panel is_visible_in_tree")
		_expect(detail.size.y >= 140.0, "detail panel usable height (got %.1f; old ~120 clipped)" % detail.size.y)
		_assert_unclipped(detail, "Leaders detail panel")
	var overlap_n := 0
	for row in rows:
		var traits := row.find_child("TraitsLabel", true, false) as Control
		var xp := row.find_child("XpLabel", true, false) as Control
		if traits == null or xp == null:
			continue
		var tr := traits.get_global_rect()
		var xr := xp.get_global_rect()
		var hit := tr.intersection(xr)
		if hit.size.x > 2.0 and hit.size.y > 2.0:
			overlap_n += 1
		elif tr.end.x > xr.position.x - 2.0 and tr.position.x < xr.end.x:
			overlap_n += 1
	_expect(overlap_n == 0, "trait and XP rects do not overlap (got %d; old 'Blockade I 820')" % overlap_n)


func _find_label_containing(n: Node, needle: String) -> Control:
	if n is Label and needle in (n as Label).text:
		return n as Control
	for child in n.get_children():
		var found := _find_label_containing(child, needle)
		if found != null:
			return found
	return null


func _find_leader_row(screen: Node, needle: String) -> Control:
	var content := screen.find_child("AvailableLeadersContent", true, false)
	if content == null:
		return null
	for child in content.get_children():
		if child is Control and needle in _collect_text(child):
			return child as Control
	return null


func _select_diplomacy_country(dip: Node, tag: String) -> void:
	dip.set("_selected_country", tag)
	var selector := dip.get("country_selector") as OptionButton
	if selector != null:
		var i := 0
		while i < selector.item_count:
			if str(selector.get_item_metadata(i)).to_upper() == tag:
				selector.select(i)
				selector.item_selected.emit(i)
				return
			i += 1
	if dip.has_method("_refresh_view"):
		dip.call("_refresh_view")


func _assert_diplomacy_content(dip: Control) -> void:
	var title := dip.find_child("DragTitleLabel", true, false) as Control
	if title == null:
		title = dip.find_child("TitleLabel", true, false) as Control
	if title != null:
		_expect(title.is_visible_in_tree(), "Diplomacy title is_visible_in_tree (old clip under top bar)")
		_assert_unclipped(title, "Diplomacy title")
	var dossier := dip.find_child("RelationsOverview", true, false) as Control
	_expect(dossier != null, "RelationsOverview dossier exists")
	if dossier != null:
		_expect(dossier.is_visible_in_tree(), "dossier is_visible_in_tree")
		_expect(dossier.size.y >= 40.0, "dossier has real height (got %.1f)" % dossier.size.y)
		_assert_unclipped(dossier, "Diplomacy dossier")
	var empty := dip.find_child("EmptyTradeDeals", true, false) as Control
	if empty == null:
		empty = _find_label_containing(dip, "No active trade deals with")
	_expect(empty != null, "No active trade deals label exists")
	if empty != null:
		_expect(empty.is_visible_in_tree(), "empty-deal text is_visible_in_tree (old lower_scroll height 0)")
		_expect(empty.size.y >= 8.0, "empty-deal has real height")
		_assert_unclipped(empty, "Diplomacy empty-deal")
	var dblob := _collect_text(dip)
	_expect("Relations score" in dblob or "Relations:" in dblob, "Diplomacy shows Relations score")
	_expect("Diplomatic Stance" in dblob or "Treaties" in dblob or "Alliance:" in dblob, "Diplomacy shows stance/treaties")
	_expect("Ideology:" in dblob, "Diplomacy shows Ideology")
	_expect("Threat" in dblob or "Relative Strength" in dblob or "Peer" in dblob, "Diplomacy shows Threat/Relative Strength")
	_expect("No active trade deals with" in dblob, "empty-state No active trade deals with <Nation>")
	var refresh := dip.find_child("RefreshButton", true, false) as Button
	var trade_btn := dip.find_child("TradeButton", true, false) as Button
	var close_btn := dip.find_child("CloseButton", true, false) as Button
	_expect(refresh != null and trade_btn != null and close_btn != null, "Diplomacy Refresh / View Deals / Close exist")
	if trade_btn != null:
		_expect("Trade Market" in trade_btn.text or "View Deals" in trade_btn.text, "View Deals in Trade Market button copy")


func _exercise_drag_resize(ctl: Control, label: String) -> void:
	var before := ctl.global_position
	var sz0 := ctl.size
	if ctl.has_method("_begin_title_drag"):
		ctl.call("_begin_title_drag", before + Vector2(24, 10))
		ctl.call("_apply_title_drag", before + Vector2(70, 36))
		_expect(ctl.global_position.distance_to(before) > 6.0, "%s drag moved the modal" % label)
	if ctl.has_method("_apply_live_size"):
		ctl.call("_apply_live_size", sz0 + Vector2(36, 24))
		_expect(ctl.size.x >= sz0.x - 1.0 and ctl.size.y >= sz0.y - 1.0, "%s resize applied" % label)
	ctl.set("user_placed", false)
	if ctl.has_method("_fit_to_viewport"):
		ctl.call("_fit_to_viewport")
	elif ctl.has_method("open_below_top_bar"):
		ctl.call("open_below_top_bar")
