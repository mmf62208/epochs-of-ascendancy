extends SceneTree

## OPEN-FIGHT-OWNER-1. Italy already at war with France must not Open fight as
## Germany Division 0 at Baden-Baden vs Bas-Rhin. Empty or non-ITA selection
## uses an Italian unit in range, or says to march first. A selected German
## division still opens the German front.
##
##   tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessOpenFightOwner1Test.gd

const CUNEO := 710859
const ALPES := 710861
const MILANO := 710850
const TURIN := 710851
const SAVOIE := 710862
const BADEN := 710173
const BAS_RHIN := 710739
const BERLIN := 710300
const CORSICA := 710990

const FID_ITA_CUNEO := "ofo_ita_cuneo"
const FID_ITA_MILANO := "ofo_ita_milano"
const FID_GER0 := "ofo_ger_div0"
const FID_GER6 := "ofo_ger_div6"
const FID_FRA_EDGE := "ofo_fra_edge"
const FID_FRA_BAS := "ofo_fra_bas"
const FID_FRA_SAVOIE := "ofo_fra_savoie"

const SRC_REN := "res://scripts/map/MapRenderer.gd"

var _failures: int = 0
var _mr: Node = null
var _lm: Node = null
var _mm: Node = null
var _war: GDScript


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	call_deferred("_run")


func _run() -> void:
	_test_source_has_no_maginot_fallback()
	if not _setup():
		_finish()
		return
	_case_empty_fid_attack_uses_italy()
	_case_foreign_fid_uses_italy()
	_case_no_unit_refuses()
	_case_foreign_fid_far_hex_refuses()
	_case_milano_march_first()
	_case_ger_selected_division_still_opens()
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessOpenFightOwner1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessOpenFightOwner1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] ", msg)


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


func _test_source_has_no_maginot_fallback() -> void:
	var body := _slice_func(_read(SRC_REN), "_open_fight_from_formation_id")
	if body.is_empty():
		_fail("_open_fight_from_formation_id missing")
		return
	if body.find("710173") >= 0 or body.find("710739") >= 0 or body.find("field_designed_unit") >= 0:
		_fail("Open fight formation path still has the GER/FRA Maginot fallback")
		return
	if body.find("stationed_province_id =") >= 0:
		_fail("Open fight formation path still writes stationed_province_id")
		return
	_pass("source: no Maginot spawn or station write in _open_fight_from_formation_id")


func _setup() -> bool:
	_lm = root.get_node_or_null("LeaderManager")
	_mm = root.get_node_or_null("MapManager")
	var tm := root.get_node_or_null("TimeManager")
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	if _lm == null or _mm == null or tm == null or _war == null:
		_fail("autoloads missing")
		return false
	if "scenario_start_year" in tm:
		tm.set("scenario_start_year", 1936)
	if "total_days_elapsed" in tm:
		tm.set("total_days_elapsed", 0)
	if _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", "ITA")
	if _lm.has_method("clear_all_formations"):
		_lm.call("clear_all_formations")
	if not _load_fixture():
		return false
	_war.reset_for_test()
	_war.clear_rule_overrides()
	var declared: Dictionary = _war.declare_war("ITA", "FRA", "player")
	if not bool(declared.get("ok", false)):
		_fail("declare ITA–FRA failed %s" % str(declared))
		return false
	if not bool(_war.is_at_war("ITA", "FRA")):
		_fail("ITA–FRA not at war after declare")
		return false
	if bool(_war.is_at_war("GER", "FRA")):
		_fail("GER–FRA must stay peace so a wrong-country sheet is Not at war")
		return false
	var scr: Script = load("res://scripts/map/MapRenderer.gd") as Script
	if scr == null:
		_fail("MapRenderer.gd missing")
		return false
	_mr = scr.new() as Node
	var ui := CanvasLayer.new()
	ui.name = "UI"
	_mr.add_child(ui)
	var cam := Camera2D.new()
	cam.name = "MapCamera"
	cam.enabled = true
	_mr.add_child(cam)
	root.add_child(_mr)
	cam.make_current()
	_mr.set_process(false)
	for pid in [CUNEO, ALPES, MILANO, TURIN, SAVOIE, BADEN, BAS_RHIN, BERLIN, CORSICA]:
		var gp: Object = _mm.call("get_province", pid)
		if gp == null:
			_fail("fixture province %d missing" % pid)
			return false
		_mr.provinces[pid] = gp
	# GER Division 0 is registered first so the old fallback teleports it.
	_register(FID_GER0, "Division 0", BERLIN, "GER")
	_register(FID_GER6, "Division 6", BADEN, "GER")
	_register(FID_ITA_CUNEO, "Alpini Division", CUNEO, "ITA")
	_register(FID_ITA_MILANO, "Milano Division", MILANO, "ITA")
	_register(FID_FRA_EDGE, "FRA Border Div", ALPES, "FRA")
	_register(FID_FRA_BAS, "FRA Bas-Rhin Div", BAS_RHIN, "FRA")
	_register(FID_FRA_SAVOIE, "FRA Savoie Div", SAVOIE, "FRA")
	_pass("ITA at war with FRA; Cuneo unit in range; Division 0 stays in Berlin")
	return true


func _load_fixture() -> bool:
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
				str(CUNEO): [ALPES],
				str(ALPES): [CUNEO],
				str(MILANO): [TURIN],
				str(TURIN): [MILANO, SAVOIE],
				str(SAVOIE): [TURIN],
				str(BADEN): [BAS_RHIN],
				str(BAS_RHIN): [BADEN],
				str(BERLIN): [],
				str(CORSICA): [],
			}
		})
	var rows: Array = [
		{"id": CUNEO, "tag": "ITA", "name": "Cuneo"},
		{"id": ALPES, "tag": "FRA", "name": "Alpes-Maritimes"},
		{"id": MILANO, "tag": "ITA", "name": "Milano"},
		{"id": TURIN, "tag": "ITA", "name": "Torino"},
		{"id": SAVOIE, "tag": "FRA", "name": "Savoie"},
		{"id": BADEN, "tag": "GER", "name": "Baden-Baden, Stadtkreis"},
		{"id": BAS_RHIN, "tag": "FRA", "name": "Bas-Rhin"},
		{"id": BERLIN, "tag": "GER", "name": "Berlin"},
		{"id": CORSICA, "tag": "FRA", "name": "Corse"},
	]
	var provs: Dictionary = {}
	for row in rows:
		var p: Object = prov_scr.new()
		p.set("id", int(row["id"]))
		p.set("owner_tag", str(row["tag"]))
		p.set("controller_tag", str(row["tag"]))
		p.set("name", str(row["name"]))
		p.set("terrain", "plains")
		p.set("is_sea", false)
		p.set("coordinates", Vector2(float(int(row["id"]) % 1000), 0))
		provs[int(row["id"])] = p
		if adj_sys.has_method("register_province"):
			adj_sys.call("register_province", p)
	var countries: Dictionary = {
		"ITA": {"tag": "ITA", "name": "Italy"},
		"FRA": {"tag": "FRA", "name": "France"},
		"GER": {"tag": "GER", "name": "Germany"},
	}
	var map_data: Object = map_scr.new(provs, {}, adj_sys, countries)
	if not _mm.has_method("initialize_from_map_data"):
		_fail("initialize_from_map_data missing")
		return false
	_mm.call("initialize_from_map_data", map_data)
	return true


func _register(fid: String, unit_name: String, pid: int, tag: String) -> void:
	var form_scr: GDScript = load("res://scripts/formations/Formation.gd") as GDScript
	var fo: Object = form_scr.new()
	fo.set("formation_id", fid)
	fo.set("name", unit_name)
	fo.set("country_tag", tag)
	fo.set("formation_type", "division")
	fo.set("stationed_province_id", pid)
	fo.set("strength", 1.0)
	if _lm.has_method("register_formation"):
		_lm.call("register_formation", fo)
	elif "formations" in _lm:
		_lm.formations[fid] = fo


func _set_player(tag: String) -> void:
	if _lm != null and _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", tag)


func _pin(fid: String, pid: int) -> void:
	if _lm == null or not _lm.has_method("get_formation"):
		return
	var fo: Object = _lm.call("get_formation", fid)
	if fo != null and "stationed_province_id" in fo:
		fo.set("stationed_province_id", pid)


func _station(fid: String) -> int:
	if _lm == null or not _lm.has_method("get_formation"):
		return -1
	var fo: Object = _lm.call("get_formation", fid)
	if fo == null or not ("stationed_province_id" in fo):
		return -1
	return int(fo.stationed_province_id)


func _formation_ids() -> PackedStringArray:
	var ids := PackedStringArray()
	if _lm != null and "formations" in _lm:
		for k in _lm.formations.keys():
			ids.append(str(k))
	ids.sort()
	return ids


func _prepare_ita() -> void:
	_set_player("ITA")
	_pin(FID_GER0, BERLIN)
	_pin(FID_GER6, BADEN)
	_pin(FID_ITA_CUNEO, CUNEO)
	_pin(FID_ITA_MILANO, MILANO)
	if _mr != null:
		_mr.set("selected_formation_id", "")
		_mr.set("selected_province_id", -1)
		_mr.set("attack_staging_province_id", -1)


func _province(pid: int) -> Object:
	if _mm == null or not _mm.has_method("get_province"):
		return null
	return _mm.call("get_province", pid)


func _sheet() -> Node:
	var ui := _mr.get_node_or_null("UI") if _mr != null else null
	if ui == null:
		return null
	return ui.get_node_or_null("OpenFightSheet")


func _sheet_text() -> String:
	var sheet := _sheet()
	if sheet == null:
		return ""
	var bits: PackedStringArray = PackedStringArray()
	for node in sheet.find_children("*", "Label", true, false):
		if node is Label:
			var t := str((node as Label).text).strip_edges()
			if not t.is_empty():
				bits.append(t)
	return "\n".join(bits)


func _assert_no_ger_maginot(label: String, text: String) -> bool:
	var bad := false
	if "Germany" in text or "Baden-Baden" in text or "Bas-Rhin" in text or "Division 0" in text:
		_fail("%s showed the GER Maginot sheet:\n%s" % [label, text])
		bad = true
	if _station(FID_GER0) != BERLIN:
		_fail("%s teleported Division 0 to %d" % [label, _station(FID_GER0)])
		bad = true
	return not bad


func _assert_world_unchanged(label: String, before: PackedStringArray) -> bool:
	var after := _formation_ids()
	if after != before:
		_fail("%s formation set changed\nbefore %s\nafter  %s" % [label, " ".join(before), " ".join(after)])
		return false
	return true


func _case_empty_fid_attack_uses_italy() -> void:
	print("OPEN_FIGHT_OWNER case=empty_fid_attack")
	_prepare_ita()
	var before := _formation_ids()
	_mr.set("selected_province_id", ALPES)
	_mr.set("selected_formation_id", "")
	var prov: Object = _province(ALPES)
	var opened := bool(_mr.call("_try_execute_province_attack", ALPES, prov))
	var text := _sheet_text()
	print("OPEN_FIGHT_OWNER empty sheet:\n%s" % text)
	if not opened or _sheet() == null:
		_fail("empty-fid Attack did not open a sheet")
		return
	if not _assert_no_ger_maginot("empty-fid Attack", text):
		return
	if not _assert_world_unchanged("empty-fid Attack", before):
		return
	if "Italy" not in text and "ITA" not in text:
		_fail("empty-fid Attack attacker is not Italy:\n%s" % text)
		return
	if "Cuneo" not in text or "Alpini Division" not in text:
		_fail("empty-fid Attack did not use the Cuneo unit:\n%s" % text)
		return
	if "Alpes-Maritimes" not in text:
		_fail("empty-fid Attack did not name the French border:\n%s" % text)
		return
	if "Not at war" in text:
		_fail("ITA at war still reads Not at war:\n%s" % text)
		return
	_pass("empty-fid Attack from the French border uses Italy at Cuneo")


func _case_foreign_fid_uses_italy() -> void:
	print("OPEN_FIGHT_OWNER case=foreign_fid")
	_prepare_ita()
	var before := _formation_ids()
	_mr.set("selected_province_id", ALPES)
	_mr.set("selected_formation_id", FID_GER0)
	_mr.call("_open_fight_from_formation_id", FID_GER0)
	var text := _sheet_text()
	print("OPEN_FIGHT_OWNER foreign sheet:\n%s" % text)
	if _sheet() == null:
		_fail("non-ITA fid did not open a sheet")
		return
	if not _assert_no_ger_maginot("non-ITA fid", text):
		return
	if not _assert_world_unchanged("non-ITA fid", before):
		return
	if ("Italy" not in text and "ITA" not in text) or "Alpini Division" not in text or "Cuneo" not in text:
		_fail("non-ITA fid did not fall back to the Italian unit:\n%s" % text)
		return
	if "Not at war" in text:
		_fail("non-ITA fid still checked Germany's war:\n%s" % text)
		return
	_pass("non-ITA selection on the French border still opens Italy at Cuneo")


func _case_no_unit_refuses() -> void:
	print("OPEN_FIGHT_OWNER case=no_unit")
	_prepare_ita()
	var before := _formation_ids()
	_mr.set("selected_province_id", CORSICA)
	_mr.set("selected_formation_id", "")
	var prov: Object = _province(CORSICA)
	_mr.call("_try_execute_province_attack", CORSICA, prov)
	var text := _sheet_text()
	print("OPEN_FIGHT_OWNER no-unit sheet:\n%s" % text)
	if _sheet() == null:
		_fail("no-unit Attack did not open a sheet")
		return
	if not _assert_no_ger_maginot("no-unit Attack", text):
		return
	if not _assert_world_unchanged("no-unit Attack", before):
		return
	if "No unit in range, march first." not in text:
		_fail("no-unit Attack missing the march-first refuse:\n%s" % text)
		return
	_pass("no unit in range refuses with march first")


func _case_foreign_fid_far_hex_refuses() -> void:
	print("OPEN_FIGHT_OWNER case=foreign_fid_far")
	_prepare_ita()
	var before := _formation_ids()
	_mr.set("selected_province_id", CORSICA)
	_mr.set("selected_formation_id", FID_GER0)
	_mr.call("_open_fight_from_formation_id", FID_GER0)
	var text := _sheet_text()
	print("OPEN_FIGHT_OWNER far foreign sheet:\n%s" % text)
	if not _assert_no_ger_maginot("far non-ITA fid", text):
		return
	if not _assert_world_unchanged("far non-ITA fid", before):
		return
	if "No unit in range, march first." not in text:
		_fail("far non-ITA fid missing the march-first refuse:\n%s" % text)
		return
	_pass("non-ITA selection far from Italy refuses instead of opening Germany")


func _case_milano_march_first() -> void:
	print("OPEN_FIGHT_OWNER case=milano")
	_prepare_ita()
	var before := _formation_ids()
	_mr.set("selected_formation_id", FID_ITA_MILANO)
	_mr.call("_open_fight_from_formation_id", FID_ITA_MILANO)
	var text := _sheet_text()
	print("OPEN_FIGHT_OWNER milano sheet:\n%s" % text)
	if not _assert_no_ger_maginot("Milano", text):
		return
	if not _assert_world_unchanged("Milano", before):
		return
	if ("Italy" not in text and "ITA" not in text) or "Milano" not in text:
		_fail("Milano Open fight did not name Italy:\n%s" % text)
		return
	if "march first" not in text:
		_fail("Milano Open fight missing march first:\n%s" % text)
		return
	_pass("Italian unit at Milano says march first")


func _case_ger_selected_division_still_opens() -> void:
	print("OPEN_FIGHT_OWNER case=ger_division")
	_prepare_ita()
	_set_player("GER")
	_mr.set("selected_province_id", -1)
	_mr.set("selected_formation_id", FID_GER6)
	_mr.call("_open_fight_from_formation_id", FID_GER6)
	var text := _sheet_text()
	print("OPEN_FIGHT_OWNER ger sheet:\n%s" % text)
	if _sheet() == null:
		_fail("GER division Open fight did not open a sheet")
		return
	if "Germany" not in text and "GER" not in text:
		_fail("GER division sheet is not Germany:\n%s" % text)
		return
	if "Division 6" not in text or "Baden-Baden" not in text or "Bas-Rhin" not in text:
		_fail("GER division sheet is not Baden-Baden vs Bas-Rhin:\n%s" % text)
		return
	if _station(FID_GER0) != BERLIN:
		_fail("GER Open fight moved Division 0 to %d" % _station(FID_GER0))
		return
	if _station(FID_GER6) != BADEN:
		_fail("GER Open fight moved Division 6 to %d" % _station(FID_GER6))
		return
	_pass("selected GER division still opens Germany at Baden-Baden vs Bas-Rhin")
