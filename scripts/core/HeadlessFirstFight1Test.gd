extends SceneTree

## FIRST-FIGHT-1: player empty-hex siege auto-continues without a second click.
## Fails on 3d5f59fa: siege stays at day 1 after a no-click day advance.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessFirstFight1Test.gd

const UDINE := 710932
const PORDENONE := 710931
const GORENJSKA := 711243
const ROMA := 710963
const BEOGRAD := 710001
const NAJIN := 903980
const UNGGI := 903982
const TUMEN := 902600
const TOKYO := 903001
const BEIPING := 902487
const KLEVE := 710428
const WESEL := 710429
const GORZOW := 711240
const BERLIN := 710300
const WARSAW := 711112
const ITA := "ITA"
const YUG := "YUG"
const JAP := "JAP"
const CHI := "CHI"
const GER := "GER"
const POL := "POL"
const FID_ITA := "ff1_ita_udine"
const FID_JAP := "ff1_jap_najin"
const FID_GER := "ff1_ger_kleve"
const FID_YUG_DEF := "ff1_yug_gorenjska"
const DAY2 := "Siege day 2 of 3 on %s. Keep the unit in place."
const DAY1 := "Siege day 1 of 3 on %s. Keep the unit in place."

var _failures: int = 0
var _mr: Node = null
var _bm: Node = null
var _lm: Node = null
var _mm: Node = null
var _tm: Node = null
var _ren_scr: Script = null
var _war: GDScript = null


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_LIVE_F5_EQUIV", "1")
	OS.set_environment("EOA_AI_LAND_BATTLES", "0")
	OS.set_environment("EOA_AI_INFRA", "0")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessFirstFight1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessFirstFight1Test: ", msg)


func _run() -> void:
	if not _setup():
		if _failures == 0:
			_fail("setup failed")
		_finish()
		return
	_case_ita()
	_case_jap()
	_case_ger()
	_case_refusal()
	_case_no_input()
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessFirstFight1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessFirstFight1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _setup() -> bool:
	_lm = root.get_node_or_null("LeaderManager")
	_mm = root.get_node_or_null("MapManager")
	_bm = root.get_node_or_null("BattleManager")
	_tm = root.get_node_or_null("TimeManager")
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	_ren_scr = load("res://scripts/map/MapRenderer.gd") as Script
	if _lm == null or _mm == null or _bm == null or _tm == null or _war == null or _ren_scr == null:
		_fail("autoloads or MapRenderer missing")
		return false
	if "include_player_in_ai_land_battles" in _bm:
		_bm.set("include_player_in_ai_land_battles", false)
	if bool(_bm.get("include_player_in_ai_land_battles")):
		_fail("include_player_in_ai_land_battles must stay false")
		return false
	if "scenario_start_year" in _tm:
		_tm.set("scenario_start_year", 1936)
	if "total_days_elapsed" in _tm:
		_tm.set("total_days_elapsed", 0)
	if not _load_fixture():
		return false
	var cap_scr: GDScript = load("res://scripts/core/CapitulationDomain.gd") as GDScript
	if cap_scr != null and cap_scr.has_method("reset_for_test"):
		cap_scr.reset_for_test()
	_war.reset_for_test()
	_war.clear_rule_overrides()
	var d1: Dictionary = _war.declare_war(ITA, YUG, "player")
	var d2: Dictionary = _war.declare_war(JAP, CHI, "player")
	var d3: Dictionary = _war.declare_war(GER, POL, "player")
	if not bool(d1.get("ok", false)) or not bool(d2.get("ok", false)) or not bool(d3.get("ok", false)):
		_fail("declare wars failed %s %s %s" % [str(d1), str(d2), str(d3)])
		return false
	_mr = _ren_scr.new() as Node
	var ui := CanvasLayer.new()
	ui.name = "UI"
	_mr.add_child(ui)
	var cam := Camera2D.new()
	cam.name = "MapCamera"
	cam.enabled = true
	_mr.add_child(cam)
	root.add_child(_mr)
	cam.make_current()
	for pid in [UDINE, PORDENONE, GORENJSKA, ROMA, BEOGRAD, NAJIN, UNGGI, TUMEN, TOKYO, BEIPING, KLEVE, WESEL, GORZOW, BERLIN, WARSAW]:
		var gp: Object = _mm.call("get_province", pid)
		if gp == null:
			_fail("fixture province %d missing" % pid)
			return false
		_mr.provinces[pid] = gp
	_register(FID_ITA, "14th Garrison", UDINE, ITA)
	_register(FID_JAP, "Div Najin", NAJIN, JAP)
	_register(FID_GER, "Div Kleve", KLEVE, GER)
	_pass("first-fight fixture ready")
	return true


func _load_fixture() -> bool:
	var adj_scr: Script = load("res://scripts/data/AdjacencySystem.gd") as Script
	var prov_scr: Script = load("res://scripts/data/Province.gd") as Script
	var map_scr: Script = load("res://scripts/data/MapScenarioData.gd") as Script
	if adj_scr == null or prov_scr == null or map_scr == null:
		_fail("map fixture scripts missing")
		return false
	var adj_sys: Object = adj_scr.new()
	if adj_sys == null:
		_fail("adjacency system did not construct")
		return false
	var edges := {
		str(UDINE): [GORENJSKA, PORDENONE],
		str(GORENJSKA): [UDINE],
		str(PORDENONE): [UDINE],
		str(NAJIN): [TUMEN, UNGGI],
		str(TUMEN): [NAJIN],
		str(UNGGI): [NAJIN],
		str(KLEVE): [GORZOW, WESEL],
		str(GORZOW): [KLEVE],
		str(WESEL): [KLEVE],
	}
	if adj_sys.has_method("load_from_dict"):
		adj_sys.call("load_from_dict", {"adjacency": edges})
	var rows: Array = [
		{"id": UDINE, "tag": ITA, "name": "Udine", "factories": 1},
		{"id": PORDENONE, "tag": ITA, "name": "Pordenone", "factories": 1},
		{"id": GORENJSKA, "tag": YUG, "name": "Gorenjska", "factories": 1},
		{"id": ROMA, "tag": ITA, "name": "Roma", "factories": 8},
		{"id": BEOGRAD, "tag": YUG, "name": "Beograd", "factories": 12},
		{"id": NAJIN, "tag": JAP, "name": "Najin", "factories": 1},
		{"id": UNGGI, "tag": JAP, "name": "Unggi", "factories": 1},
		{"id": TUMEN, "tag": CHI, "name": "Tumen", "factories": 1},
		{"id": TOKYO, "tag": JAP, "name": "Tokyo", "factories": 20},
		{"id": BEIPING, "tag": CHI, "name": "Beiping", "factories": 8},
		{"id": KLEVE, "tag": GER, "name": "Kleve", "factories": 1},
		{"id": WESEL, "tag": GER, "name": "Wesel", "factories": 1},
		{"id": GORZOW, "tag": POL, "name": "Gorzow", "factories": 1},
		{"id": BERLIN, "tag": GER, "name": "Berlin", "factories": 12},
		{"id": WARSAW, "tag": POL, "name": "Warsaw", "factories": 8},
	]
	var provs: Dictionary = {}
	for row in rows:
		var p: Object = prov_scr.new()
		if p == null:
			_fail("province fixture did not construct for %s" % str(row["id"]))
			return false
		p.set("id", int(row["id"]))
		p.set("owner_tag", str(row["tag"]))
		p.set("controller_tag", str(row["tag"]))
		p.set("name", str(row["name"]))
		p.set("terrain", "plains")
		p.set("is_sea", false)
		p.set("factories", int(row["factories"]))
		provs[int(row["id"])] = p
		if adj_sys.has_method("register_province"):
			adj_sys.call("register_province", p)
	var countries := {
		ITA: {"tag": ITA, "name": "Italy", "capital_province_id": ROMA},
		YUG: {"tag": YUG, "name": "Yugoslavia", "capital_province_id": BEOGRAD},
		JAP: {"tag": JAP, "name": "Japan", "capital_province_id": TOKYO},
		CHI: {"tag": CHI, "name": "China", "capital_province_id": BEIPING},
		GER: {"tag": GER, "name": "Germany", "capital_province_id": BERLIN},
		POL: {"tag": POL, "name": "Poland", "capital_province_id": WARSAW},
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
	fo.set("organization", 1.0)
	if _lm.has_method("register_formation"):
		_lm.call("register_formation", fo)
	elif "formations" in _lm and _lm.formations is Dictionary:
		(_lm.formations as Dictionary)[fid] = fo


func _set_player(tag: String) -> void:
	if _lm != null and _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", tag)


func _clear_siege() -> void:
	if _bm != null and "_empty_hex_siege" in _bm:
		_bm._empty_hex_siege = {}
	if _bm != null and "last_capture_notice" in _bm:
		_bm.set("last_capture_notice", "")
	if _bm != null and "last_player_siege_continue" in _bm:
		_bm.set("last_player_siege_continue", {})
	if _mr != null:
		_mr.set("_last_inspector_toast", "")
		if "_last_surfaced_player_siege_line" in _mr:
			_mr.set("_last_surfaced_player_siege_line", "")


func _owner(pid: int) -> String:
	var p: Object = _mm.call("get_province", pid)
	if p == null:
		return ""
	return str(p.get("owner_tag")).strip_edges().to_upper()


func _controller(pid: int) -> String:
	var p: Object = _mm.call("get_province", pid)
	if p == null:
		return ""
	var ctrl := str(p.get("controller_tag")).strip_edges().to_upper()
	if ctrl.is_empty():
		return str(p.get("owner_tag")).strip_edges().to_upper()
	return ctrl


func _siege_days(tag: String) -> int:
	var row_v: Variant = _bm._empty_hex_siege.get(tag, {})
	if not (row_v is Dictionary) or (row_v as Dictionary).is_empty():
		return 0
	return int((row_v as Dictionary).get("days", 0))


func _advance(n: int = 1) -> void:
	if _tm.has_method("advance_live_f5_equivalent_days"):
		_tm.call("advance_live_f5_equivalent_days", n)


func _status(tag: String, to_id: int, fid: String) -> String:
	if _bm.has_method("player_empty_hex_siege_status"):
		return str(_bm.call("player_empty_hex_siege_status", tag, to_id, fid))
	var row_v: Variant = _bm._empty_hex_siege.get(tag, {})
	if not (row_v is Dictionary) or (row_v as Dictionary).is_empty():
		return ""
	var row: Dictionary = row_v
	if _bm.has_method("empty_hex_siege_open_message"):
		var pname := "this hex"
		var p: Object = _mm.call("get_province", int(row.get("to_id", -1)))
		if p != null:
			var named := str(p.get("name")).strip_edges()
			if not named.is_empty():
				pname = named
		return str(_bm.call("empty_hex_siege_open_message", row, pname, false))
	return "Siege day %d of %d" % [int(row.get("days", 0)), int(row.get("need", 3))]


func _sheet_has(text: String, tag: String, from_id: int, to_id: int, fid: String) -> bool:
	if _mr == null or not _mr.has_method("compose_open_fight_view"):
		return false
	var view: Dictionary = _mr.call("compose_open_fight_view", tag, from_id, to_id, fid, -1, "")
	var lines_v: Variant = view.get("lines", PackedStringArray())
	var blob := ""
	if lines_v is PackedStringArray:
		blob = "\n".join(lines_v)
	elif lines_v is Array:
		var bits: PackedStringArray = PackedStringArray()
		for row in lines_v:
			bits.append(str(row))
		blob = "\n".join(bits)
	return text in blob


func _surface_toast() -> String:
	if _mr != null and _mr.has_method("refresh_after_player_siege_continue"):
		_mr.call("refresh_after_player_siege_continue")
	return str(_mr.get("_last_inspector_toast")) if _mr != null else ""


func _start_day1(tag: String, to_id: int, from_id: int, fid: String, hex_name: String) -> bool:
	_set_player(tag)
	_clear_siege()
	var first: Dictionary = _bm.call("start_land_battle", tag, to_id, from_id, fid)
	var msg := str(first.get("message", first.get("reason", "")))
	var want := DAY1 % hex_name
	print("FF1_DAY1 tag=", tag, " msg=", msg, " captured=", str((first.get("siege", {}) as Dictionary).get("captured", false)))
	if msg != want:
		_fail("%s day-1 siege toast is '%s'" % [tag, msg])
		return false
	if bool((first.get("siege", {}) as Dictionary).get("captured", false)):
		_fail("%s day 1 must not capture" % tag)
		return false
	if _siege_days(tag) != 1:
		_fail("%s day-1 siege days=%d" % [tag, _siege_days(tag)])
		return false
	return true


func _expect_capture_after_two_days(tag: String, to_id: int, from_id: int, fid: String, hex_name: String, country_word: String, from_word: String) -> void:
	if not _start_day1(tag, to_id, from_id, fid, hex_name):
		return
	_advance(1)
	var day2 := DAY2 % hex_name
	var status := _status(tag, to_id, fid)
	var cont_msg := ""
	if _bm.has_method("peek_last_player_siege_continue"):
		var cont0: Dictionary = _bm.call("peek_last_player_siege_continue")
		cont_msg = str(cont0.get("message", ""))
	print("FF1_DAY2 tag=", tag, " status=", status, " continue=", cont_msg, " days=", _siege_days(tag), " owner=", _owner(to_id))
	if status != day2:
		_fail("%s after one no-click day want '%s' got '%s' (days=%d)" % [tag, day2, status, _siege_days(tag)])
		return
	if not cont_msg.is_empty() and cont_msg != day2:
		_fail("%s continue message want '%s' got '%s'" % [tag, day2, cont_msg])
		return
	if _siege_days(tag) != 2:
		_fail("%s siege days after one no-click day want 2 got %d" % [tag, _siege_days(tag)])
		return
	if not _sheet_has(day2, tag, from_id, to_id, fid):
		_fail("%s open-fight sheet missing live '%s'" % [tag, day2])
		return
	var toast := _surface_toast()
	if day2 not in toast:
		_fail("%s auto-continue toast want '%s' got '%s'" % [tag, day2, toast])
		return
	if _bm.has_method("peek_last_player_siege_continue"):
		var cont: Dictionary = _bm.call("peek_last_player_siege_continue")
		var cmd: Dictionary = cont.get("command", {})
		if str(cmd.get("action", "")) != "continue_empty_hex_siege":
			_fail("%s continue command action is '%s'" % [tag, str(cmd.get("action", ""))])
			return
		if str(cmd.get("who", "")) != tag:
			_fail("%s continue who want %s got %s" % [tag, tag, str(cmd.get("who", ""))])
			return
		var targets_v: Variant = cmd.get("targets", {})
		var targets: Dictionary = targets_v if targets_v is Dictionary else {}
		if int(targets.get("from_id", -1)) != from_id or int(targets.get("to_id", -1)) != to_id:
			_fail("%s continue targets %s" % [tag, str(targets)])
			return
		if str(targets.get("fid", "")) != fid:
			_fail("%s continue fid %s" % [tag, str(targets.get("fid", ""))])
			return
	_advance(1)
	var owner_now := _owner(to_id)
	var ctrl_now := _controller(to_id)
	var notice := str(_bm.get("last_capture_notice"))
	var row_left := _siege_days(tag)
	print("FF1_CAP tag=", tag, " owner=", owner_now, " ctrl=", ctrl_now, " notice=", notice, " days=", row_left)
	if owner_now != tag or ctrl_now != tag:
		_fail("%s capture owner/controller want %s got %s/%s" % [tag, tag, owner_now, ctrl_now])
		return
	if row_left != 0:
		_fail("%s siege row still days=%d after capture" % [tag, row_left])
		return
	if hex_name not in notice or "undefended" not in notice:
		_fail("%s capture notice is '%s'" % [tag, notice])
		return
	if country_word not in notice or from_word not in notice:
		_fail("%s capture notice missing names '%s'" % [tag, notice])
		return
	var cap_toast := _surface_toast()
	if notice not in cap_toast:
		_fail("%s capture toast want '%s' got '%s'" % [tag, notice, cap_toast])
		return
	_pass("%s empty-hex siege auto-continued to capture of %s" % [tag, hex_name])


func _case_ita() -> void:
	_expect_capture_after_two_days(ITA, GORENJSKA, UDINE, FID_ITA, "Gorenjska", "Italy", "Yugoslavia")


func _case_jap() -> void:
	_expect_capture_after_two_days(JAP, TUMEN, NAJIN, FID_JAP, "Tumen", "Japan", "China")


func _case_ger() -> void:
	_expect_capture_after_two_days(GER, GORZOW, KLEVE, FID_GER, "Gorzow", "Germany", "Poland")


func _case_refusal() -> void:
	_set_player(ITA)
	_clear_siege()
	if _mm.has_method("update_province_owner"):
		_mm.call("update_province_owner", GORENJSKA, YUG, YUG, false, true)
	var fo: Object = _lm.call("get_formation", FID_ITA) if _lm.has_method("get_formation") else null
	if fo != null:
		fo.set("stationed_province_id", UDINE)
	if not _start_day1(ITA, GORENJSKA, UDINE, FID_ITA, "Gorenjska"):
		return
	if fo != null:
		fo.set("stationed_province_id", PORDENONE)
	_advance(1)
	var days := _siege_days(ITA)
	var owner_now := _owner(GORENJSKA)
	var reason := ""
	if _bm.has_method("peek_last_player_siege_continue"):
		var cont: Dictionary = _bm.call("peek_last_player_siege_continue")
		reason = str(cont.get("reason", ""))
		if not bool(cont.get("refused", false)):
			_fail("march-off continue was not refused: %s" % str(cont))
			return
	print("FF1_REFUSE days=", days, " owner=", owner_now, " reason=", reason)
	if days != 0:
		_fail("march-off left siege days=%d" % days)
		return
	if owner_now != YUG:
		_fail("march-off captured Gorenjska owner=%s" % owner_now)
		return
	if reason != "formation not at staging":
		_fail("march-off reason want 'formation not at staging' got '%s'" % reason)
		return
	var toast := _surface_toast()
	if "formation not at staging" not in toast:
		_fail("refusal toast is '%s'" % toast)
		return
	_pass("honest refusal: holder marched off staging, no capture")


func _case_no_input() -> void:
	_set_player(ITA)
	_clear_siege()
	if _mm.has_method("update_province_owner"):
		_mm.call("update_province_owner", GORENJSKA, YUG, YUG, false, true)
		_mm.call("update_province_owner", TUMEN, CHI, CHI, false, true)
		_mm.call("update_province_owner", GORZOW, POL, POL, false, true)
	var before := {
		GORENJSKA: _owner(GORENJSKA),
		TUMEN: _owner(TUMEN),
		GORZOW: _owner(GORZOW),
	}
	_advance(3)
	if not (_bm._empty_hex_siege as Dictionary).is_empty():
		_fail("no-input control left siege rows %s" % str(_bm._empty_hex_siege))
		return
	if _owner(GORENJSKA) != str(before[GORENJSKA]) or _owner(TUMEN) != str(before[TUMEN]) or _owner(GORZOW) != str(before[GORZOW]):
		_fail(
			"no-input owners flipped Gorenjska %s Tumen %s Gorzow %s"
			% [_owner(GORENJSKA), _owner(TUMEN), _owner(GORZOW)]
		)
		return
	if _bm.has_method("peek_last_player_siege_continue"):
		var cont: Dictionary = _bm.call("peek_last_player_siege_continue")
		if bool(cont.get("applied", false)) or str(cont.get("command", {})) != str({}):
			if str(cont.get("reason", "")) != "no_siege" and str(cont.get("reason", "")) != "player_in_ai_land_battles":
				if bool(cont.get("applied", false)):
					_fail("no-input applied a player start_land_battle: %s" % str(cont))
					return
	_pass("no-input control: siege empty, fixture owners unchanged")
