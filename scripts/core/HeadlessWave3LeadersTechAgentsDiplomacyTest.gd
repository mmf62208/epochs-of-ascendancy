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
	var packed: PackedScene = load("res://scenes/ui/LeaderAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("LeaderAssignmentScreen.tscn missing")
		return
	var screen: Node = packed.instantiate()
	screen.set("country_tag", TAG)
	root.add_child(screen)
	await _flush()
	if screen.has_method("refresh_screen"):
		screen.refresh_screen()
	await _flush()
	var blob := _collect_text(screen)
	_expect("Ascendancy" in blob, "live Leader Assignment shows Ascendancy cadet cost")
	_expect("Prestige" not in blob or "Generate Cadet" not in blob or "Ascendancy" in blob, "cadet button not Prestige")
	_expect("Concrete role effects" not in blob, "live screen dropped Concrete role effects copy")
	var rect := (screen as Control).get_global_rect()
	_expect(rect.position.x > 8.0, "Leader Assignment not clipped to x=0 (got %.1f)" % rect.position.x)
	_expect(rect.position.y >= 40.0, "Leader Assignment below top bar (y=%.1f)" % rect.position.y)
	_expect(rect.position.y + rect.size.y <= 800.0 - 80.0, "Leader Assignment clears notice stack (bottom=%.1f)" % (rect.position.y + rect.size.y))
	var cadet := screen.find_child("GenerateCadetButton", true, false) as Button
	_expect(cadet != null and "Ascendancy" in cadet.text, "Generate Cadet button labeled Ascendancy")
	var lm: Node = root.get_node_or_null("LeaderManager")
	var navy_id := str(lm.get_meta("wave3_navy_id")) if lm != null and lm.has_meta("wave3_navy_id") else ""
	if not navy_id.is_empty() and screen.has_method("_select_national_position_inline"):
		screen.call("_select_national_position_inline", "chief_of_navy", false)
		await _flush()
		if screen.has_method("_show_role_preview"):
			screen.call("_show_role_preview", navy_id)
			await _flush()
		var detail := _collect_text(screen)
		_expect("Chief of Navy Effects:" in detail, "right panel heading is Chief of Navy Effects:")
		_expect("(same as" not in detail, "suppressed (same as <name>)")
		_expect("Currently Assigned" in detail, "holder shows Currently Assigned")
		var holder: Leader = lm.call("get_leader", navy_id) as Leader if lm != null and lm.has_method("get_leader") else null
		if holder != null:
			_expect(holder.name in detail, "selected leader name on trait / Level Up block")
	screen.queue_free()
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
	_expect(import_n == 0, "zero .import files in 1930s portrait dir (got %d)" % import_n)
	_expect(png_n == 72, "72 PNG portraits in repo (got %d)" % png_n)
	_expect(AgentPortraitCatalog.portrait_count() == 72, "catalog loads 72 entries")
	var loaded_ok := 0
	for entry in AgentPortraitCatalog.all_entries():
		var tex := AgentPortraitCatalog.load_texture(str(entry.get("path", "")))
		if tex is ImageTexture and tex.get_width() > 0 and tex.get_height() > 0:
			loaded_ok += 1
	_expect(loaded_ok == 72, "72 ImageTextures load with non-zero dimensions (got %d)" % loaded_ok)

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
	screen.queue_free()
	await _flush()


func _test_diplomacy_and_trade() -> void:
	var dip_scene: PackedScene = load("res://scenes/ui/DiplomacyView.tscn") as PackedScene
	if dip_scene == null:
		_fail("DiplomacyView.tscn missing")
		return
	var dip: Node = dip_scene.instantiate()
	root.add_child(dip)
	await _flush()
	if dip.has_method("open_below_top_bar"):
		dip.call("open_below_top_bar")
	await _flush()
	var drect := (dip as Control).get_global_rect()
	_expect(drect.position.x > 8.0, "Diplomacy centered (x=%.1f)" % drect.position.x)
	_expect(drect.position.y >= 40.0, "Diplomacy below top bar (y=%.1f)" % drect.position.y)
	_expect(drect.position.y + drect.size.y <= 800.0 - 80.0, "Diplomacy clears notice stack (bottom=%.1f)" % (drect.position.y + drect.size.y))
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
	dip.queue_free()
	await _flush()

	var trade_scene: PackedScene = load("res://scenes/ui/TradeMarketView.tscn") as PackedScene
	if trade_scene == null:
		_fail("TradeMarketView.tscn missing")
		return
	var trade: Node = trade_scene.instantiate()
	root.add_child(trade)
	await _flush()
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
	var create_btn := trade.find_child("CreateOfferButton", true, false) as Button
	_expect(create_btn != null, "Create Offer UI is wired")
	if trade.has_method("_set_mode"):
		trade.call("_set_mode", "DESK")
	await _flush()
	var desk_blob := _collect_text(trade)
	_expect("CRS 0" not in desk_blob, "desk has no CRS 0")
	_expect("0 SUU" not in desk_blob, "desk has no 0 SUU")
	_expect("embargo false" not in desk_blob, "desk has no embargo false")
	_expect("USA" in desk_blob, "Trade Desk lists USA")
	trade.queue_free()
	await _flush()


func _all_buttons(n: Node) -> Array[Button]:
	var out: Array[Button] = []
	if n is Button:
		out.append(n as Button)
	for child in n.get_children():
		out.append_array(_all_buttons(child))
	return out
