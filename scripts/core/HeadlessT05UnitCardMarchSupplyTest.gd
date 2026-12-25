extends SceneTree

## T0-5: branch-filtered leader quick-assign, officer-training exclusivity,
## frame-1 Fill%, undefended enemy march capture, encircled reinforcement.
##
## Do not mention class_name types (Formation / Leader / Province /
## UnitCardCombatStrip) in this -s script — that shadows the global class and
## breaks Formation.new() inside autoloads (see HeadlessSaveFull1FixTest).
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     flock -n "$HOME/.eoa_godot.lock" \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessT05UnitCardMarchSupplyTest.gd

const BONN := 710416
const KOELN := 710417
const GER_TAG := "GER"
const FRA_TAG := "FRA"
const LAND_FID := "t05_ger_div"
const AIR_FID := "t05_ger_air"
const SRC_REN := "res://scripts/map/MapRenderer.gd"
const SRC_LM := "res://scripts/leaders/LeaderManager.gd"
const SRC_MV := "res://scripts/formations/FormationMovement.gd"
const SRC_STRIP := "res://scripts/ui/UnitCardCombatStrip.gd"

var _failures := 0
var _lm: Node = null
var _mm: Node = null
var _pm: Node = null
var _tm: Node = null
var _mv: Script = null
var _war: GDScript = null
var _strip: GDScript = null
var _form_scr: GDScript = null
var _leader_scr: GDScript = null


func _init() -> void:
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_LIVE_F5_EQUIV", "0")
	OS.set_environment("EOA_AI_LAND_BATTLES", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessT05UnitCardMarchSupplyTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessT05UnitCardMarchSupplyTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessT05UnitCardMarchSupplyTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessT05UnitCardMarchSupplyTest: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var text := f.get_as_text()
	f.close()
	return text


func _slice_func(src: String, func_name: String) -> String:
	var needle := "func %s" % func_name
	var i := src.find(needle)
	if i < 0:
		return ""
	var nxt_a := src.find("\nfunc ", i + needle.length())
	var nxt_b := src.find("\nstatic func ", i + needle.length())
	var nxt := -1
	if nxt_a >= 0 and nxt_b >= 0:
		nxt = mini(nxt_a, nxt_b)
	elif nxt_a >= 0:
		nxt = nxt_a
	else:
		nxt = nxt_b
	if nxt < 0:
		return src.substr(i)
	return src.substr(i, nxt - i)


func _new_obj(path: String) -> Object:
	var scr: Script = load(path) as Script
	if scr == null:
		return null
	return scr.new()


func _run() -> void:
	_test_source_needles()
	_lm = root.get_node_or_null("LeaderManager")
	_mm = root.get_node_or_null("MapManager")
	_pm = root.get_node_or_null("ProductionManager")
	_tm = root.get_node_or_null("TimeManager")
	_mv = load("res://scripts/formations/FormationMovement.gd") as Script
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	_strip = load("res://scripts/ui/UnitCardCombatStrip.gd") as GDScript
	_form_scr = load("res://scripts/formations/Formation.gd") as GDScript
	_leader_scr = load("res://scripts/leaders/Leader.gd") as GDScript
	if _lm == null or _mm == null or _pm == null or _mv == null or _form_scr == null or _leader_scr == null:
		_fail("autoloads or scripts missing")
		return
	if _tm != null and "scenario_start_year" in _tm:
		_tm.set("scenario_start_year", 1936)
	if _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", GER_TAG)
	_test_branch_filter()
	_test_officer_training_exclusivity()
	_test_frame1_fill()
	if not _setup_nuts3_fixture():
		return
	_test_undefended_march_capture()
	_test_encircled_out_of_supply()
	_cleanup()


func _test_source_needles() -> void:
	var ren := _read(SRC_REN)
	var popup := _slice_func(ren, "_show_unit_detail_popup")
	var try_fn := _slice_func(ren, "_try_move_selected_unit_to_province")
	var sheet := _slice_func(ren, "_show_open_fight_sheet")
	var lm := _read(SRC_LM)
	var mv := _read(SRC_MV)
	var strip := _read(SRC_STRIP)
	var ok := true
	if "get_available_leaders_for_formation" not in popup or "assign_leader_to_formation" not in popup:
		_fail("unit card must branch-filter assign via LeaderManager")
		ok = false
	if "No free" not in popup:
		_fail("disabled assign must show No free <branch> commander")
		ok = false
	if "View only" not in popup:
		_fail("foreign unit card must hide march hint (View only)")
		ok = false
	if "capture_on_arrival" not in try_fn:
		_fail("_try_move_selected_unit_to_province must allow undefended enemy hop")
		ok = false
	if "Occupy" not in sheet or "Start battle" not in sheet:
		_fail("Open fight must keep Start battle and relabel Occupy")
		ok = false
	if "Retake cooldown —" not in ren:
		_fail("Open fight must show remaining retake days")
		ok = false
	if "in officer training" not in lm or "func assign_leader_to_formation_result" not in lm:
		_fail("LeaderManager assign must block officer training")
		ok = false
	if "_unassign_leader_id_from_all_formations" not in lm:
		_fail("set_officer_training_leader must clear field command")
		ok = false
	if "can_advance_undefended_enemy" not in mv or "capture_on_arrival" not in mv:
		_fail("FormationMovement undefended advance missing")
		ok = false
	if "ENCIRCLED / OUT OF SUPPLY" not in strip or "Blocked — cut off from supply" not in strip:
		_fail("UnitCardCombatStrip supply badge / blocked reinforcement missing")
		ok = false
	if "initialize_starting_unit_equipment_fill" not in _read("res://scripts/autoload/ProductionManager.gd"):
		_fail("ProductionManager.initialize_starting_unit_equipment_fill missing")
		ok = false
	if ok:
		_pass("source needles: branch filter, exclusivity, fill init, advance, badges")


func _make_leader(lid: String, lname: String, ltype: String) -> Object:
	var L: Object = _leader_scr.new()
	L.set("leader_id", lid)
	L.set("name", lname)
	L.set("country_tag", GER_TAG)
	L.set("leader_type", ltype)
	L.set("assigned_army_id", "")
	L.set("is_injured", false)
	L.set("is_deceased", false)
	L.set("is_retired", false)
	L.set("is_captured", false)
	L.set("is_in_officer_training", false)
	L.set("duty_post", "active")
	if _lm.has_method("register_leader"):
		_lm.call("register_leader", L)
	elif "leaders" in _lm:
		_lm.leaders[lid] = L
	return L


func _make_formation(fid: String, ftype: String, pid: int) -> Object:
	var f: Object = _form_scr.new()
	f.set("formation_id", fid)
	f.set("country_tag", GER_TAG)
	f.set("formation_type", ftype)
	f.set("stationed_province_id", pid)
	f.set("strength", 1.0)
	f.set("organization", 1.0)
	f.set("readiness", 1.0)
	f.set("name", fid)
	f.set("infantry_bns", 1)
	if _lm.has_method("register_formation"):
		_lm.call("register_formation", f)
	elif "formations" in _lm:
		_lm.formations[fid] = f
	return f


func _formation(fid: String) -> Object:
	if _lm.has_method("get_formation"):
		var got: Variant = _lm.call("get_formation", fid)
		if got != null:
			return got as Object
	if "formations" in _lm and _lm.formations.has(fid):
		return _lm.formations[fid] as Object
	return null


func _test_branch_filter() -> void:
	var land: Object = _make_formation(LAND_FID, "division", BONN)
	var air: Object = _make_formation(AIR_FID, "air_wing", BONN)
	if land == null or air == null:
		_fail("could not create land/air formations")
		return
	_make_leader("t05_adm", "Thaon di Revel", "admiral")
	_make_leader("t05_air", "Ritter von Greim", "air_marshal")
	_make_leader("t05_gen", "Heinz Guderian", "general")
	if not _lm.has_method("get_available_leaders_for_formation"):
		_fail("get_available_leaders_for_formation missing")
		return
	var land_pool: Array = _lm.call("get_available_leaders_for_formation", GER_TAG, land)
	var air_pool: Array = _lm.call("get_available_leaders_for_formation", GER_TAG, air)
	for L in land_pool:
		if L == null:
			continue
		var lt := str(L.get("leader_type")) if "leader_type" in L else ""
		if lt == "admiral":
			_fail("land quick-assign leaked admiral %s" % str(L.get("name")))
			return
		if str(L.get("leader_id")) == "t05_adm":
			_fail("land pool contains Thaon di Revel")
			return
	for L2 in air_pool:
		if L2 == null:
			continue
		var lt2 := str(L2.get("leader_type")) if "leader_type" in L2 else ""
		if lt2 == "admiral":
			_fail("air quick-assign leaked admiral %s" % str(L2.get("name")))
			return
	var land_ids: PackedStringArray = PackedStringArray()
	for L3 in land_pool:
		if L3 != null:
			land_ids.append(str(L3.get("leader_id")))
	if land_ids.has("t05_adm") or not land_ids.has("t05_gen"):
		_fail("land pool should include general and exclude admiral, got %s" % str(land_ids))
		return
	var air_ids: PackedStringArray = PackedStringArray()
	for L4 in air_pool:
		if L4 != null:
			air_ids.append(str(L4.get("leader_id")))
	if air_ids.has("t05_adm") or not air_ids.has("t05_air"):
		_fail("air pool should include air marshal and exclude admiral, got %s" % str(air_ids))
		return
	var adm_land: Dictionary = _lm.call("assign_leader_to_formation_result", "t05_adm", LAND_FID)
	if bool(adm_land.get("ok", false)):
		_fail("admiral assigned to land division")
		return
	if str(adm_land.get("reason", "")) != "branch mismatch":
		_fail("admiral→land reason %s" % str(adm_land.get("reason", "")))
		return
	var adm_air: Dictionary = _lm.call("assign_leader_to_formation_result", "t05_adm", AIR_FID)
	if bool(adm_air.get("ok", false)):
		_fail("admiral assigned to air wing")
		return
	var gen_ok: Dictionary = _lm.call("assign_leader_to_formation_result", "t05_gen", LAND_FID)
	if not bool(gen_ok.get("ok", false)):
		_fail("general should assign to land, reason %s" % str(gen_ok.get("reason", "")))
		return
	if _lm.has_method("unassign_leader_from_formation"):
		_lm.call("unassign_leader_from_formation", LAND_FID)
	_pass("branch filter: admiral rejected for land and air")


func _test_officer_training_exclusivity() -> void:
	var messe: Object = _make_leader("t05_messe", "Giovanni Messe", "general")
	var div: Object = _formation(LAND_FID)
	if div == null:
		div = _make_formation(LAND_FID, "division", BONN)
	if messe == null or div == null:
		_fail("could not create Messe / division")
		return
	var field: Dictionary = _lm.call("assign_leader_to_formation_result", "t05_messe", LAND_FID)
	if not bool(field.get("ok", false)):
		_fail("Messe should take field command first, reason %s" % str(field.get("reason", "")))
		return
	if str(div.get("leader_id")) != "t05_messe":
		_fail("division leader_id not Messe after field assign")
		return
	var trained := bool(_lm.call("set_officer_training_leader", GER_TAG, "t05_messe", false))
	if not trained:
		_fail("set_officer_training_leader failed for Messe")
		return
	div = _formation(LAND_FID)
	if div != null and str(div.get("leader_id")) == "t05_messe":
		_fail("officer training left Messe on the division")
		return
	if not bool(messe.get("is_in_officer_training")):
		_fail("Messe is_in_officer_training not set")
		return
	var blocked: Dictionary = _lm.call("assign_leader_to_formation_result", "t05_messe", LAND_FID)
	if bool(blocked.get("ok", false)):
		_fail("officer-training Messe assigned to a division")
		return
	var reason := str(blocked.get("reason", ""))
	if reason.find("training") < 0 and reason.find("unavailable") < 0:
		_fail("training-block reason %s" % reason)
		return
	_pass("officer training vs field command are mutually exclusive")


func _test_frame1_fill() -> void:
	var div: Object = _formation(LAND_FID)
	if div == null:
		div = _make_formation(LAND_FID, "division", BONN)
	if div == null:
		_fail("frame-1 fill missing division")
		return
	if not _pm.has_method("initialize_starting_unit_equipment_fill"):
		_fail("initialize_starting_unit_equipment_fill missing")
		return
	if _pm.has_method("set_unit_equipment_stock"):
		_pm.call("set_unit_equipment_stock", LAND_FID, {})
	var before := -1
	if _strip != null and _strip.has_method("shared_display_percent"):
		before = int(_strip.call("shared_display_percent", div))
	_pm.call("initialize_starting_unit_equipment_fill", 0.91)
	var after := -1
	if _strip != null and _strip.has_method("shared_display_percent"):
		after = int(_strip.call("shared_display_percent", div))
	var ratio := float(_pm.call("unit_toe_fill_ratio", LAND_FID))
	if after <= 0 and ratio <= 0.0:
		_fail("frame-1 Fill stayed 0%% (card=%d ratio=%.3f before=%d)" % [after, ratio, before])
		return
	if after <= 0 and ratio > 0.0:
		_pass("frame-1 unit Fill initialized ratio=%.2f (card %d%%)" % [ratio, after])
		return
	_pass("frame-1 unit Fill initialized %d%% (was %d%%)" % [after, before])


func _setup_nuts3_fixture() -> bool:
	var adj_scr: Script = load("res://scripts/data/AdjacencySystem.gd") as Script
	var prov_scr: Script = load("res://scripts/data/Province.gd") as Script
	var map_scr: Script = load("res://scripts/data/MapScenarioData.gd") as Script
	if adj_scr == null or prov_scr == null or map_scr == null:
		_fail("map fixture scripts missing")
		return false
	var adj_sys: Object = adj_scr.new()
	if adj_sys.has_method("load_from_dict"):
		adj_sys.call("load_from_dict", {
			"adjacency": {
				str(BONN): [KOELN],
				str(KOELN): [BONN],
			}
		})
	var rows: Array = [
		{"id": BONN, "tag": GER_TAG, "name": "Bonn"},
		{"id": KOELN, "tag": FRA_TAG, "name": "Köln"},
	]
	var provs: Dictionary = {}
	for row in rows:
		var p: Object = prov_scr.new()
		p.set("id", int(row["id"]))
		p.set("name", str(row["name"]))
		p.set("owner_tag", str(row["tag"]))
		p.set("controller_tag", str(row["tag"]))
		p.set("is_sea", false)
		p.set("core_for", [str(row["tag"])])
		p.set("terrain", "plains")
		provs[int(row["id"])] = p
		if adj_sys.has_method("register_province"):
			adj_sys.call("register_province", p)
	var countries: Dictionary = {
		GER_TAG: {"tag": GER_TAG, "name": "Germany", "capital_province_id": -1},
		FRA_TAG: {"tag": FRA_TAG, "name": "France", "capital_province_id": -1},
	}
	var map_data: Object = map_scr.new(provs, {}, adj_sys, countries)
	if not _mm.has_method("initialize_from_map_data"):
		_fail("initialize_from_map_data missing")
		return false
	_mm.call("initialize_from_map_data", map_data)
	var check: Object = _mm.call("get_province", BONN) as Object
	if check == null:
		_fail("nuts3 fixture Bonn missing after initialize")
		return false
	_pass("nuts3 fixture Bonn GER / Köln FRA")
	return true


func _test_undefended_march_capture() -> void:
	if _war != null and _war.has_method("reset_for_test"):
		_war.reset_for_test()
	var war: Dictionary = {}
	if _war != null and _war.has_method("declare_war"):
		war = _war.declare_war(GER_TAG, FRA_TAG, "start")
	if not bool(war.get("ok", false)) and not bool(war.get("already", false)):
		_fail("declare_war GER vs FRA failed: %s" % str(war))
		return
	if _war != null and _war.has_method("is_at_war") and not bool(_war.is_at_war(GER_TAG, FRA_TAG)):
		_fail("GER not at war with FRA after declare")
		return
	var div: Object = _formation(LAND_FID)
	if div == null:
		div = _make_formation(LAND_FID, "division", BONN)
	div.set("stationed_province_id", BONN)
	div.set("formation_type", "division")
	_mv.call("clear_march", LAND_FID)
	var preview: Dictionary = _mv.call("preview_own_land_march", LAND_FID, KOELN, GER_TAG)
	if not bool(preview.get("ok", false)):
		_fail("undefended enemy preview blocked: %s" % str(preview.get("reason", "")))
		return
	if not bool(preview.get("capture_on_arrival", false)):
		_fail("preview missing capture_on_arrival")
		return
	var enq: Dictionary = _mv.call("enqueue_own_land_march", LAND_FID, KOELN, GER_TAG)
	if not bool(enq.get("ok", false)):
		_fail("enqueue undefended advance failed: %s" % str(enq.get("reason", "")))
		return
	var hops: Array = _mv.call("tick_all_marches", 8.0)
	var captured := false
	for h in hops:
		if h is Dictionary and bool((h as Dictionary).get("captured", false)):
			captured = true
	var koeln: Object = _mm.call("get_province", KOELN) as Object
	var owner := ""
	var ctrl := ""
	if koeln != null:
		owner = str(koeln.get("owner_tag")).strip_edges().to_upper()
		ctrl = str(koeln.get("controller_tag")).strip_edges().to_upper()
	div = _formation(LAND_FID)
	var stationed := int(div.get("stationed_province_id")) if div != null else -1
	if owner != GER_TAG and ctrl != GER_TAG:
		_fail("Köln did not flip on arrival owner=%s ctrl=%s captured=%s hops=%s" % [owner, ctrl, str(captured), str(hops)])
		return
	if stationed != KOELN:
		_fail("division did not arrive in Köln (station=%d)" % stationed)
		return
	_pass("direct march into undefended enemy flipped control on arrival")


func _test_encircled_out_of_supply() -> void:
	# Bonn has one neighbour (Köln). After capture Köln is GER, so set Köln
	# back to FRA so Bonn has 0 friendly neighbours.
	var koeln: Object = _mm.call("get_province", KOELN) as Object
	if koeln != null:
		koeln.set("owner_tag", FRA_TAG)
		koeln.set("controller_tag", FRA_TAG)
	var div: Object = _formation(LAND_FID)
	if div == null:
		_fail("encircle fixture missing division")
		return
	div.set("stationed_province_id", BONN)
	div.set("formation_type", "division")
	if _strip == null or not _strip.has_method("supply_badge_for"):
		_fail("UnitCardCombatStrip.supply_badge_for missing")
		return
	var badge := str(_strip.call("supply_badge_for", div))
	var reinf := str(_strip.call("reinforcement_status_line", div))
	if badge != "ENCIRCLED / OUT OF SUPPLY":
		_fail("encircled badge got [%s]" % badge)
		return
	if not bool(_strip.call("is_out_of_supply", div)):
		_fail("is_out_of_supply false for pocket Bonn")
		return
	if reinf.find("Blocked") < 0 and reinf.find("cut off") < 0:
		_fail("reinforcement line [%s] not blocked" % reinf)
		return
	_pass("encircled unit reports out-of-supply / blocked reinforcement")


func _cleanup() -> void:
	if _mv != null:
		_mv.call("clear_march", LAND_FID)
	if _war != null and _war.has_method("reset_for_test"):
		_war.reset_for_test()
