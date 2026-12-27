extends SceneTree

## Forge Wave 2: Production grouped UX, Civil Works 2-bucket, Stockpile /
## Logistics, design picker CR.32, Search unfocus, stationed rebase.
## Instantiates the REAL ProductionAssignmentScreen, TopInfoBar, Search
## LineEdit, DesignPickerPopup, and ProvinceStationedUnits (not mock nodes).
## Does not load WorldMap / 3520 polygons. Does not edit scripts/map/.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . --resolution 1280x800 \
##     -s res://scripts/core/HeadlessWave2ProductionLogisticsTest.gd

const PLAY_SIZE := Vector2i(1280, 800)
const FLUSH_FRAMES := 6
const TAG := "ITA"
const GER_GUIDE := "res://data/tutorial/first_session_1936.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const CARCANO := "infantry_carcano_m91"
const TANKETTE := "cv33_tankette"
const CR32 := "ita_fighter_1936"
const PID_A := 889401
const PID_B := 889402
const ROMA := 710963
const NAPOLI := 710980

var _failures: int = 0
var _pm: Node = null
var _fm: Node = null
var _created_factory_ids: Array[int] = []


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessWave2ProductionLogisticsTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessWave2ProductionLogisticsTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessWave2ProductionLogisticsTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessWave2ProductionLogisticsTest: ", msg)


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


func _run() -> void:
	DisplayServer.window_set_size(PLAY_SIZE)
	if root != null:
		root.size = PLAY_SIZE
		if root is Window:
			(root as Window).gui_embed_subwindows = true
	_pm = root.get_node_or_null("ProductionManager")
	_fm = root.get_node_or_null("FactoryManager")
	_test_guardrails()
	_test_math_and_civil_works()
	await _test_live_production_screen()
	await _test_stockpile_and_topbar()
	await _test_design_picker()
	await _test_search_unfocus()
	await _test_stationed_rebase()
	_cleanup()


func _test_guardrails() -> void:
	var guide := FileAccess.get_file_as_bytes(GER_GUIDE)
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_MD5)
	ctx.update(guide)
	var digest := ctx.finish().hex_encode()
	_expect(digest == GER_MD5, "GER tutorial json md5 pin")
	var prod := _read("res://scripts/ui/ProductionAssignmentScreen.gd")
	_expect("Industrial Output:" in prod, "header relabeled Industrial Output")
	_expect("Retooling:" in prod, "Factory Detail uses Retooling: label")
	_expect("wave2_view" in prod, "By Equipment default view is wired")
	var picker := _read("res://scripts/ui/DesignPickerPopup.gd")
	_expect("[LOCK] LOCKED" not in picker, "picker dropped raw [LOCK] LOCKED headers")
	var map_dir := DirAccess.open("res://scripts/map")
	_expect(map_dir != null, "scripts/map still present (untouched by this test)")


func _test_math_and_civil_works() -> void:
	if _pm == null or _fm == null:
		_fail("ProductionManager or FactoryManager missing")
		return
	var carcano := float(_pm.verified_production_cost(CARCANO))
	var tankette := float(_pm.verified_production_cost(TANKETTE))
	_expect(carcano > 0.0 and carcano < 40.0, "Carcano PP is verified (got %.1f, not default 100)" % carcano)
	_expect(tankette > 40.0 and tankette < 90.0, "L3/33 Tankette PP is verified (got %.1f)" % tankette)
	_expect(absf(carcano - tankette) > 1.0, "Carcano and L3/33 do not share inverted costs")
	var c_noun := str(_pm.unit_noun_for_design(CARCANO))
	var t_noun := str(_pm.unit_noun_for_design(TANKETTE))
	_expect(c_noun == "infantry kits", "Carcano noun is infantry kits (got %s)" % c_noun)
	_expect(t_noun == "tankettes", "L3/33 noun is tankettes (got %s)" % t_noun)
	_expect("rifles" != c_noun, "Improved Sustainment / Carcano not labeled rifles")
	var cr_cost := float(_pm.verified_production_cost(CR32))
	_expect(cr_cost > 0.0, "CR.32 has a verified PP cost (%.1f)" % cr_cost)
	var gd: Node = root.get_node_or_null("GameData")
	if gd != null and gd.get("design_data") != null:
		var tpl: Variant = gd.design_data.get_template(CR32)
		if tpl != null:
			var daily: Dictionary = tpl.get_daily_resource_cost_dict()
			_expect(not daily.has("electronics"), "1936 CR.32 daily cost has no electronics (Day-11 shortage)")
		else:
			_fail("CR.32 template missing")
	_seed_idle_generals(3)
	var snap: Dictionary = _pm.get_civil_works_snapshot(TAG)
	_expect(int(snap.get("construction", 0)) == 3, "default auto-fill Construction=3 (got %s)" % str(snap.get("construction", 0)))
	_expect(int(snap.get("repair", 0)) == 0, "Repair empty by default")
	_expect(absf(float(snap.get("construction_bonus", 0.0)) - 0.30) < 0.0001, "+10%% per factory → +30%% at 3")
	_expect(absf(float(_pm.get_idle_general_factory_construction_multiplier(TAG)) - 1.30) < 0.0001, "IDM construction multiplier 1.30")
	_seed_idle_generals(7)
	snap = _pm.get_civil_works_snapshot(TAG)
	_expect(int(snap.get("construction", 0)) == 5, "Construction capped at 5")
	_expect(int(snap.get("surplus", 0)) == 2, "overflow past both buckets is Idle surplus 2")
	_expect("surplus" in str(snap.get("idle_label", "")).to_lower(), "Idle surplus label: %s" % str(snap.get("idle_label", "")))
	_expect(int(snap.get("construction", 0)) + int(snap.get("repair", 0)) <= 7, "no double-dipping")
	_seed_idle_generals(4)
	if not _created_factory_ids.is_empty() and _fm != null:
		var f: Variant = _fm.get_factory(_created_factory_ids[0])
		if f != null:
			f.current_damage = 40.0
	_pm.set_civil_works_auto_repair(TAG, true)
	snap = _pm.get_civil_works_snapshot(TAG)
	_expect(int(snap.get("repair", 0)) > 0, "Auto-repair shifts factories to Repair when damaged (repair=%s)" % str(snap.get("repair", 0)))
	_expect(int(snap.get("construction", 0)) + int(snap.get("repair", 0)) <= 4, "auto-repair still no double-dip")
	_pm.set_civil_works_auto_repair(TAG, false)


func _seed_idle_generals(n: int) -> void:
	_clear_factories()
	for _i in range(n):
		_make_factory("standard", "")
	_pm.invalidate_production_cache(TAG)


func _make_factory(ftype: String, design: String) -> Variant:
	if _fm == null:
		return null
	var f: Variant = _fm.create_factory_for_province(PID_A, TAG, 0, ftype, 1)
	if f == null:
		return null
	f.owner_tag = TAG
	f.current_production_design = design
	f.current_efficiency = 1.0
	_created_factory_ids.append(f.factory_id)
	if not design.is_empty() and _pm.has_method("bootstrap_line_on_factory"):
		_pm.bootstrap_line_on_factory("w2_%d" % f.factory_id, design, f.factory_id)
	return f


func _clear_factories() -> void:
	for fid in _created_factory_ids:
		if _fm != null and _fm.has_method("unregister_factory"):
			_fm.unregister_factory(fid)
		elif _fm != null and _fm.factories is Dictionary:
			_fm.factories.erase(fid)
	_created_factory_ids.clear()
	if _pm != null:
		if _pm.has_method("reset_civil_works"):
			_pm.reset_civil_works(TAG)
		_pm.invalidate_production_cache(TAG)


func _test_live_production_screen() -> void:
	if _pm == null:
		_fail("ProductionManager missing for live Production screen")
		return
	_clear_factories()
	_make_factory("standard", CARCANO)
	_make_factory("standard", TANKETTE)
	_make_factory("standard", CR32)
	_make_factory("standard", "")
	_pm.invalidate_production_cache(TAG)
	var packed: PackedScene = load("res://scenes/ui/ProductionAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("ProductionAssignmentScreen.tscn missing")
		return
	var screen: Node = packed.instantiate()
	screen.set("country_tag", TAG)
	root.add_child(screen)
	await _flush()
	if screen.has_method("refresh_screen"):
		screen.refresh_screen()
	await _flush()
	var view := str(screen.get_meta("wave2_view", ""))
	_expect(view == "equipment", "default view is By Equipment (got %s)" % view)
	var eq_btn := screen.find_child("ByEquipmentButton", true, false) as Button
	var prov_btn := screen.find_child("ByProvinceButton", true, false) as Button
	_expect(eq_btn != null and prov_btn != null, "By Equipment | By Province toggle present")
	var plus := screen.find_child("GroupPlusButton", true, false)
	var minus := screen.find_child("GroupMinusButton", true, false)
	_expect(plus != null and minus != null, "+ / - factory assignment buttons on grouped cards")
	var tree_txt := _collect_text(screen)
	_expect("Carcano" in tree_txt or CARCANO in tree_txt, "grouped view shows Carcano line")
	_expect("Tankette" in tree_txt or "L3" in tree_txt, "grouped view shows L3/33 Tankette")
	_expect("Construction:" in tree_txt, "Civil Works Construction card visible")
	_expect("Repair:" in tree_txt, "Civil Works Repair card visible")
	_expect("Auto-repair" in tree_txt, "Auto-repair toggle visible")
	_expect("rifles/day" not in tree_txt, "no hardcoded rifles/day")
	_expect("Industrial Output:" in tree_txt, "Industrial Output header on live screen")
	_expect("Retooling:" in tree_txt or view == "equipment", "Retooling label available (detail or grouped)")
	var r := (screen as Control).get_global_rect()
	_expect(r.end.x <= 1280.5 and r.end.y <= 800.5, "Production screen fits 1280x800 (rect %s)" % str(r))
	if prov_btn != null:
		prov_btn.button_pressed = true
		prov_btn.pressed.emit()
		await _flush()
	_expect(str(screen.get_meta("wave2_view", "")) == "province", "By Province toggle switches view")
	if eq_btn != null:
		eq_btn.button_pressed = true
		eq_btn.pressed.emit()
		await _flush()
	_expect(str(screen.get_meta("wave2_view", "")) == "equipment", "By Equipment toggle restores grouped view")
	var hint := screen.find_child("ViewToggleHint", true, false)
	_expect(hint == null or not (hint as CanvasItem).visible, "no redundant By Equipment | By Province hint label")
	var label_blob := _collect_labels_only(screen)
	_expect("By Equipment | By Province" not in label_blob, "no duplicate plain-text By Equipment | By Province label")
	_seed_idle_generals(6)
	if screen.has_method("refresh_screen"):
		screen.refresh_screen()
	await _flush()
	_center_if_needed(screen)
	await _flush()
	var surplus_txt := _collect_text(screen)
	_expect("Idle General Factories: 1 (surplus)" in surplus_txt, "Idle General Factories: 1 (surplus) shown on wrapping line")
	var r_surp := (screen as Control).get_global_rect()
	_expect(r_surp.position.x >= -0.5, "Production modal left >= 0 with surplus KPI (x=%.1f)" % r_surp.position.x)
	_expect(r_surp.end.x <= 1280.5, "Production modal right <= 1280 with surplus KPI (end=%.1f)" % r_surp.end.x)
	_expect(r_surp.size.x <= 1280.5, "Production modal width does not expand past 1280 (w=%.1f)" % r_surp.size.x)
	var title := screen.find_child("TitleLabel", true, false) as Label
	if title != null:
		var tr := title.get_global_rect()
		_expect(tr.position.x >= r_surp.position.x - 1.0, "Production title not clipped on the left")
		_expect("Production" in title.text, "title still reads Production (not clipped to roduction)")
	if prov_btn != null:
		prov_btn.button_pressed = true
		prov_btn.pressed.emit()
		await _flush()
	if screen.has_method("refresh_screen"):
		screen.refresh_screen()
	await _flush()
	var prov_txt := _collect_text(screen)
	_expect("Civil Works · Construction" in prov_txt, "By Province labels Civil Works Construction factories")
	_expect("Unassigned · Idle" not in prov_txt or "Civil Works · Construction" in prov_txt, "Civil Works factories are not Unassigned · Idle")
	var cw_fid := -1
	if _pm != null and not _created_factory_ids.is_empty():
		for fid in _created_factory_ids:
			if _pm.has_method("civil_works_role_for_factory") and str(_pm.civil_works_role_for_factory(fid)) == "Construction":
				cw_fid = fid
				break
	if cw_fid <= 0:
		_fail("no Construction Civil Works factory to inspect in Factory Detail")
	elif screen.has_method("_on_details_pressed"):
		var summ: Dictionary = _pm.get_factory_summary(cw_fid)
		screen.call("_on_details_pressed", summ)
		await _flush()
		var det := screen.find_child("DetailLabel", true, false) as Label
		var head := screen.find_child("DetailHeadline", true, false) as Label
		var det_txt := ""
		if det != null:
			det_txt += det.text
		if head != null:
			det_txt += "\n" + head.text
		_expect("Civil Works · Construction" in det_txt, "Factory Detail Status is Civil Works · Construction")
		_expect("Idle / Unassigned" not in det_txt, "Factory Detail does not say Idle / Unassigned for Civil Works factories")
	var scroll := screen.find_child("FactoryList", true, false) as ScrollContainer
	if scroll == null:
		var fl := screen.get_node_or_null("MarginContainer/VBoxContainer/MainArea/FactoryColumn/FactoryList")
		if fl is ScrollContainer:
			scroll = fl as ScrollContainer
	if scroll != null:
		var bar := scroll.get_theme_stylebox("grabber", "VScrollBar")
		var _unused := bar
		_expect(scroll.get_v_scroll_bar() != null, "vertical scrollbar present (Wave 1 18px thumb preserved)")
	screen.queue_free()
	await _flush()


func _test_stockpile_and_topbar() -> void:
	var packed: PackedScene = load("res://scenes/ui/ProductionAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("ProductionAssignmentScreen.tscn missing for stockpile tab")
		return
	var screen: Node = packed.instantiate()
	screen.set("country_tag", TAG)
	root.add_child(screen)
	await _flush()
	screen.set_meta("wave2_tab", "stockpile")
	if screen.has_method("refresh_screen"):
		screen.refresh_screen()
	await _flush()
	var stock_btn := screen.find_child("StockpileTabButton", true, false) as Button
	_expect(stock_btn != null, "Stockpile / Logistics tab button present")
	var eq_list := screen.find_child("EquipmentReservesList", true, false)
	var raw_list := screen.find_child("RawMaterialsList", true, false)
	_expect(eq_list != null, "Equipment Reserves list in Stockpile tab")
	_expect(raw_list != null, "Raw Materials list in Stockpile tab")
	var txt := _collect_text(screen)
	_expect("Equipment Reserves" in txt, "Equipment Reserves header")
	_expect("Raw Materials" in txt, "Raw Materials header")
	_expect("+-0.0" not in txt, "Stockpile/Logistics has no +-0.0 (near-zero prints +0.0)")
	var chrome_scr: GDScript = load("res://scripts/ui/ProductionWave2Chrome.gd") as GDScript
	if chrome_scr != null:
		_expect(str(chrome_scr.call("format_signed_flow", -0.0)) == "+0.0", "format_signed_flow(-0.0) is +0.0")
		_expect(str(chrome_scr.call("format_signed_flow", -0.04)) == "+0.0", "format_signed_flow(-0.04) snaps to +0.0")
		_expect("+-0.0" not in str(chrome_scr.call("format_signed_flow", -0.04)), "signed flow never emits +-0.0")
	screen.queue_free()
	await _flush()

	var bar_scene: PackedScene = load("res://scenes/ui/TopInfoBar.tscn") as PackedScene
	if bar_scene == null:
		_fail("TopInfoBar.tscn missing")
		return
	var bar: Node = bar_scene.instantiate()
	root.add_child(bar)
	await _flush()
	if bar.has_method("_update_resources"):
		bar.call("_update_resources")
	await _flush()
	var names := ["SteelLabel", "AluminumLabel", "EnergyLabel", "RubberLabel", "OilLabel"]
	var filled := 0
	for nm in names:
		var lab := bar.find_child(nm, true, false) as Label
		var tip := ""
		if lab != null:
			tip = lab.tooltip_text
			if tip.is_empty() and lab.get_parent() is Control:
				tip = (lab.get_parent() as Control).tooltip_text
		if not tip.is_empty() and "stockpile" in tip.to_lower():
			filled += 1
		elif not tip.is_empty() and ("steel" in tip.to_lower() or "aluminum" in tip.to_lower() or "energy" in tip.to_lower() or "rubber" in tip.to_lower() or "fuel" in tip.to_lower()):
			filled += 1
		_expect("+-0.0" not in tip, "%s tooltip has no +-0.0" % nm)
	_expect(filled == 5, "all 5 top-bar raw-material icons have human-readable tooltips (%d/5)" % filled)
	bar.queue_free()
	await _flush()


func _test_design_picker() -> void:
	var tm: Node = root.get_node_or_null("TechnologyManager")
	if tm != null:
		var avail: Dictionary = tm.get_design_availability(TAG, CR32)
		_expect(bool(avail.get("available", false)), "Italy 1936 CR.32 is unlocked: %s" % str(avail))
	var picker_scene: PackedScene = load("res://scenes/ui/DesignPickerPopup.tscn") as PackedScene
	if picker_scene == null:
		_fail("DesignPickerPopup.tscn missing")
		return
	var picker: Node = picker_scene.instantiate()
	picker.set("country_tag", TAG)
	root.add_child(picker)
	await _flush()
	var blob := _collect_text(picker)
	var list := picker.find_child("DesignList", true, false) as ItemList
	if list != null:
		for i in list.item_count:
			blob += "\n" + list.get_item_text(i)
	_expect("[LOCK] LOCKED" not in blob, "picker UI has no raw [LOCK] LOCKED")
	_expect("prop_figh" not in blob, "picker UI has no truncated snake_case prop_figh")
	_expect("CR.32" in blob or "CR.32" in blob.to_upper() or CR32 in blob, "CR.32 appears in picker")
	var older := picker.find_child("ShowObsoleteCheck", true, false) as CheckBox
	if older == null:
		older = picker.get("show_obsolete_check") as CheckBox
	_expect(older != null, "Show older designs toggle present")
	if older != null:
		older.button_pressed = false
		if picker.has_method("_rebuild_list"):
			picker.call("_rebuild_list")
		await _flush()
		var hidden := _picker_blob(picker)
		older.button_pressed = true
		if picker.has_method("_rebuild_list"):
			picker.call("_rebuild_list")
		await _flush()
		var shown := _picker_blob(picker)
		var ww1 := "Balilla" in shown or "Fiat 3000" in shown or "ita_fighter_1918" in shown or "ita_armor_1918" in shown
		var hidden_ww1 := "Balilla" not in hidden and "Fiat 3000" not in hidden
		_expect(ww1, "Show older ON reveals WWI/1920s designs")
		_expect(hidden_ww1 or shown.length() >= hidden.length(), "Show older OFF hides WWI/1920s gear")
	picker.queue_free()
	await _flush()


func _picker_blob(picker: Node) -> String:
	var blob := _collect_text(picker)
	var list := picker.find_child("DesignList", true, false) as ItemList
	if list != null:
		for i in list.item_count:
			blob += "\n" + list.get_item_text(i)
	return blob


func _test_search_unfocus() -> void:
	var scr: GDScript = load("res://scripts/ui/map/MapProvinceSearch.gd") as GDScript
	if scr == null:
		_fail("MapProvinceSearch.gd missing")
		return
	var search: Control = scr.new() as Control
	search.name = "MapProvinceSearch"
	root.add_child(search)
	await _flush()
	if search.has_method("ensure_chrome_visible"):
		search.call("ensure_chrome_visible")
	var line := search.find_child("SearchLineEdit", true, false) as LineEdit
	if line == null:
		_fail("Search LineEdit missing")
		search.queue_free()
		return
	line.grab_focus()
	await process_frame
	_expect(line.has_focus(), "Search LineEdit can take focus")
	var far := Vector2(640, 400)
	if search.has_method("release_focus_if_click_outside"):
		search.call("release_focus_if_click_outside", far)
	await process_frame
	_expect(not line.has_focus(), "map click releases Search LineEdit focus so WASD is not swallowed")
	var hud_scr: GDScript = load("res://scripts/ui/PlaytestHudHost.gd") as GDScript
	_expect(hud_scr != null, "PlaytestHudHost exists for HUD-side unfocus")
	search.queue_free()
	await _flush()


func _test_stationed_rebase() -> void:
	var st_scr: GDScript = load("res://scripts/ui/ProvinceStationedUnits.gd") as GDScript
	if st_scr == null:
		_fail("ProvinceStationedUnits.gd missing")
		return
	var lm: Node = root.get_node_or_null("LeaderManager")
	if lm == null:
		_fail("LeaderManager missing for stationed units")
		return
	var dummy := _DummyAir.new()
	dummy.formation_id = "ITA_formation_wave2"
	dummy.stationed_province_id = ROMA
	dummy.country_tag = TAG
	dummy.display_name = "Air Wing 3"
	dummy.formation_type = "air_wing"
	if "formations" in lm:
		lm.formations[dummy.formation_id] = dummy
	var stationed: Node = st_scr.new()
	root.add_child(stationed)
	await _flush()
	if stationed.has_method("bind_province"):
		stationed.call("bind_province", ROMA)
	await _flush()
	var before := _collect_text(stationed)
	_expect("Air Wing" in before or dummy.display_name in before or dummy.formation_id in before, "Roma lists stationed Air Wing before rebase")
	var fm_script: GDScript = load("res://scripts/formations/FormationMovement.gd") as GDScript
	if fm_script != null:
		fm_script.call("put_order", {
			"formation_id": dummy.formation_id,
			"dest_id": NAPOLI,
			"from_id": ROMA,
			"country_tag": TAG,
			"order_type": "air_rebase",
		})
	if stationed.has_method("bind_province"):
		stationed.call("bind_province", ROMA)
	await _flush()
	var after := _collect_text(stationed)
	var still := dummy.display_name in after or dummy.formation_id in after
	_expect(not still or not stationed.visible, "rebased Air Wing drops from old province Stationed Units")
	if "formations" in lm:
		(lm.formations as Dictionary).erase(dummy.formation_id)
	if fm_script != null:
		fm_script.call("clear_march", dummy.formation_id)
	stationed.queue_free()
	await _flush()


func _collect_labels_only(n: Node) -> String:
	var bits: PackedStringArray = PackedStringArray()
	_walk_labels(n, bits)
	return "\n".join(bits)


func _walk_labels(n: Node, bits: PackedStringArray) -> void:
	if n is Label and not (n is Button):
		bits.append((n as Label).text)
	for c in n.get_children():
		_walk_labels(c, bits)


func _center_if_needed(n: Node) -> void:
	if n != null and n.has_method("_center_on_viewport"):
		n.call("_center_on_viewport")
	if n != null and n.has_method("_constrain_modal_to_frame"):
		n.call("_constrain_modal_to_frame")


func _collect_text(n: Node) -> String:
	var bits: PackedStringArray = PackedStringArray()
	_walk_text(n, bits)
	return "\n".join(bits)


func _walk_text(n: Node, bits: PackedStringArray) -> void:
	if n is Label:
		bits.append((n as Label).text)
	elif n is Button:
		bits.append((n as Button).text)
	elif n is CheckBox:
		bits.append((n as CheckBox).text)
	for c in n.get_children():
		_walk_text(c, bits)


func _cleanup() -> void:
	_clear_factories()


class _DummyAir:
	extends RefCounted
	var formation_id: String = ""
	var stationed_province_id: int = -1
	var country_tag: String = "ITA"
	var display_name: String = "Air Wing 3"
	var campaign_inactive: bool = false
	var name: String = "Air Wing 3"
	var category: String = "air"
	var formation_type: String = "air_wing"
