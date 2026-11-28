extends SceneTree

## DR-2 + FIX A (ATTACK-READOUT). Open fight sheet readout only.
## Fails on a492c91e: the march-first / win-chance / siege-toast strings are absent
## and hop-2 is still returned as an attack target.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessDr2AttackReadoutTest.gd

const UDINE := 710932
const PORDENONE := 710931
const GORENJSKA := 711243
const ROMA := 710963
const BEOGRAD := 710001
const CHONGJIN := 903954
const AMUR := 903528
const CHN_EAST_HOP := 902521
const SAKJU := 903951
const CHN_EAST_SAKJU := 902505
const TOKYO := 903001
const ITA := "ITA"
const YUG := "YUG"
const JAP := "JAP"
const CHI := "CHI"
const SOV := "SOV"
const FID_ITA := "dr2_ita_udine"
const FID_CHONG := "dr2_jap_chongjin"
const FID_SAKJU := "dr2_jap_sakju"
const FID_FLEET := "dr2_ita_fleet"

var _failures: int = 0
var _mr: Node = null
var _bm: Node = null
var _ren_scr: Script = null


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_LIVE_F5_EQUIV", "1")
	OS.set_environment("EOA_AI_LAND_BATTLES", "0")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDr2AttackReadoutTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDr2AttackReadoutTest: ", msg)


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


func _run() -> void:
	var api_ready := _source_needles()
	if not api_ready:
		_finish()
		return
	if not _setup():
		if _failures == 0:
			_fail("setup failed")
		_finish()
		return
	_case_formatters()
	_case_empty_hex_udine()
	_case_capital_days()
	_case_chongjin_hop2()
	_case_sakju_supply()
	_case_siege_toasts()
	_case_silent_closes()
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessDr2AttackReadoutTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDr2AttackReadoutTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _source_needles() -> bool:
	var ren := _read("res://scripts/map/MapRenderer.gd")
	var battle := _read("res://scripts/combat/BattleManager.gd")
	var bubble := _read("res://scripts/map/LandBattleBubbleLayer.gd")
	var ready := true
	if "No adjacent enemy. Nearest enemy" not in ren:
		_fail("source: march-first hop-2 sentence missing from MapRenderer")
		ready = false
	if "static func open_fight_power_odds_line" not in ren or "win chance" not in ren:
		_fail("source: win chance readout missing from MapRenderer")
		ready = false
	if "no multi-day fight" in ren:
		_fail("source: MapRenderer still falls back to no multi-day fight")
		ready = false
	if "return hop2_war" in ren:
		_fail("source: hop-2 is still returned as an attack target")
		ready = false
	var adj := _slice_func(ren, "_adjacent_enemy_province_id")
	if "_open_fight_owner_is_at_war" not in adj or "_province_has_defending_units" not in adj:
		_fail("source: adjacency scan dropped the at-war / defended calls")
		ready = false
	var sheet := _slice_func(ren, "_show_open_fight_sheet")
	if "odds ~" in sheet:
		_fail("source: live Open fight sheet still prints odds ~")
		ready = false
	if "func compose_open_fight_view" not in ren:
		_fail("source: compose_open_fight_view missing")
		ready = false
	if "static func battle_day_label" not in ren:
		_fail("source: battle_day_label missing")
		ready = false
	if "already counted today" not in battle or "func empty_hex_siege_open_message" not in battle:
		_fail("source: siege-start message missing from BattleManager")
		ready = false
	if "Starts at next day tick" not in bubble and "battle_day_label" not in bubble:
		_fail("source: battle chip still prints Day 0")
		ready = false
	if ready:
		_pass("source needles: hop-2, win chance, siege toast, day label")
	return ready


func _setup() -> bool:
	var lm := root.get_node_or_null("LeaderManager")
	var mm := root.get_node_or_null("MapManager")
	_bm = root.get_node_or_null("BattleManager")
	var tm := root.get_node_or_null("TimeManager")
	var war: GDScript = load("res://scripts/core/WarStateDomain.gd") as GDScript
	_ren_scr = load("res://scripts/map/MapRenderer.gd") as Script
	if lm == null or mm == null or _bm == null or tm == null or war == null or _ren_scr == null:
		_fail("autoloads or MapRenderer missing")
		return false
	if "scenario_start_year" in tm:
		tm.set("scenario_start_year", 1936)
	if "total_days_elapsed" in tm:
		tm.set("total_days_elapsed", 0)
	if not _load_fixture(mm):
		return false
	war.reset_for_test()
	war.clear_rule_overrides()
	var d1: Dictionary = war.declare_war(ITA, YUG, "player")
	var d2: Dictionary = war.declare_war(JAP, CHI, "player")
	if not bool(d1.get("ok", false)) or not bool(d2.get("ok", false)):
		_fail("declare wars failed %s %s" % [str(d1), str(d2)])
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
	for pid in [UDINE, PORDENONE, GORENJSKA, ROMA, BEOGRAD, CHONGJIN, AMUR, CHN_EAST_HOP, SAKJU, CHN_EAST_SAKJU, TOKYO]:
		var gp: Object = mm.call("get_province", pid)
		if gp == null:
			_fail("fixture province %d missing" % pid)
			return false
		_mr.provinces[pid] = gp
	_register(lm, FID_ITA, "14th Garrison", UDINE, ITA, "division")
	_register(lm, FID_CHONG, "Div 5", CHONGJIN, JAP, "division")
	_register(lm, FID_SAKJU, "Garrison 4", SAKJU, JAP, "division")
	_register(lm, FID_FLEET, "Regia Marina", UDINE, ITA, "fleet")
	_pass("attack-readout fixture ready")
	return true


func _load_fixture(mm: Node) -> bool:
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
		str(CHONGJIN): [AMUR],
		str(AMUR): [CHONGJIN, CHN_EAST_HOP],
		str(CHN_EAST_HOP): [AMUR, SAKJU],
		str(SAKJU): [CHN_EAST_SAKJU, CHN_EAST_HOP],
		str(CHN_EAST_SAKJU): [SAKJU],
	}
	if adj_sys.has_method("load_from_dict"):
		adj_sys.call("load_from_dict", {"adjacency": edges})
	var rows: Array = [
		{"id": UDINE, "tag": ITA, "name": "Udine", "factories": 1},
		{"id": PORDENONE, "tag": ITA, "name": "Pordenone", "factories": 1},
		{"id": GORENJSKA, "tag": YUG, "name": "Gorenjska", "factories": 1},
		{"id": ROMA, "tag": ITA, "name": "Roma", "factories": 8},
		{"id": BEOGRAD, "tag": YUG, "name": "Beograd", "factories": 12},
		{"id": CHONGJIN, "tag": JAP, "name": "Chongjin", "factories": 1},
		{"id": AMUR, "tag": SOV, "name": "Amur", "factories": 1},
		{"id": CHN_EAST_HOP, "tag": CHI, "name": "CHN East", "factories": 1},
		{"id": SAKJU, "tag": JAP, "name": "Sakju", "factories": 1},
		{"id": CHN_EAST_SAKJU, "tag": CHI, "name": "CHN East", "factories": 1},
		{"id": TOKYO, "tag": JAP, "name": "Tokyo", "factories": 20},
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
		ITA: {"tag": ITA, "name": "Italy"},
		YUG: {"tag": YUG, "name": "Yugoslavia"},
		JAP: {"tag": JAP, "name": "Japan"},
		CHI: {"tag": CHI, "name": "China"},
		SOV: {"tag": SOV, "name": "Soviet Union"},
	}
	var map_data: Object = map_scr.new(provs, {}, adj_sys, countries)
	if not mm.has_method("initialize_from_map_data"):
		_fail("initialize_from_map_data missing")
		return false
	mm.call("initialize_from_map_data", map_data)
	return true


func _register(lm: Node, fid: String, unit_name: String, pid: int, tag: String, ftype: String) -> void:
	var form_scr: GDScript = load("res://scripts/formations/Formation.gd") as GDScript
	var fo: Object = form_scr.new()
	fo.set("formation_id", fid)
	fo.set("name", unit_name)
	fo.set("country_tag", tag)
	fo.set("formation_type", ftype)
	fo.set("stationed_province_id", pid)
	fo.set("strength", 1.0)
	fo.set("organization", 1.0)
	if lm.has_method("register_formation"):
		lm.call("register_formation", fo)


func _case_formatters() -> void:
	var odds := str(_ren_scr.call("open_fight_power_odds_line", 141.0, 116.0, -55.0))
	print("DR2_ODDS clamped=", odds)
	if "win chance" not in odds or "-" in odds or "141" not in odds or "116" not in odds:
		_fail("negative odds still display as '%s'" % odds)
	else:
		_pass("power/odds readout has no negative percent")
	var enc := str(_ren_scr.call("open_fight_supply_line", "Sakju", 0.40, 0.50, "encircled"))
	if "0.40" not in enc or "0.50" not in enc or "encircled" not in enc:
		_fail("encircled supply line is '%s'" % enc)
	else:
		_pass("encircled supply line carries 0.40 and 0.50")
	var day0 := str(_ren_scr.call("battle_day_label", 0, 4))
	var day2 := str(_ren_scr.call("battle_day_label", 2, 4))
	if day0 != "Starts at next day tick · est. 4 days":
		_fail("day 0 label is '%s'" % day0)
	elif day2 != "Day 2/4":
		_fail("elapsed day label is '%s'" % day2)
	else:
		_pass("day label waits for the next tick, then shows the elapsed day")
	var raw := -1.0
	var insight: Script = load("res://scripts/map/ProvinceInsight.gd") as Script
	if insight != null and insight.has_method("get_battle_preview"):
		var pre_v: Variant = insight.call("get_battle_preview", _mr.provinces[UDINE], _mr.provinces[GORENJSKA])
		if pre_v is Dictionary:
			raw = float((pre_v as Dictionary).get("odds_attacker_win", -1.0))
	print("DR2_ODDS raw_preview=", raw)
	var shown := str(_ren_scr.call("open_fight_power_odds_line", 141.0, 116.0, raw))
	if "-" in shown or "win chance" not in shown:
		_fail("preview odds display is '%s' (raw %.1f)" % [shown, raw])
	else:
		_pass("preview odds display stays non-negative (raw %.1f)" % raw)


func _case_empty_hex_udine() -> void:
	var days := int(_bm.call("empty_hex_capture_days_needed", GORENJSKA))
	var ordinary := _const_int("res://scripts/combat/BattleManager.gd", "LIGHT_CAPTURE_ORDINARY_DAYS")
	var capital_days := _const_int("res://scripts/combat/BattleManager.gd", "LIGHT_CAPTURE_CAPITAL_DAYS")
	if days != ordinary:
		_fail("Gorenjska capture days want %d got %d" % [ordinary, days])
		return
	var view: Dictionary = _mr.call("compose_open_fight_view", ITA, UDINE, GORENJSKA, FID_ITA, -1, "")
	var text := _join_lines(view)
	print("DR2_UDINE ", text, " enabled=", str(view.get("button_enabled")), " kind=", str(view.get("kind")))
	if str(view.get("kind")) != "empty":
		_fail("Udine vs Gorenjska kind want empty got %s" % str(view.get("kind")))
		return
	if not bool(view.get("button_enabled", false)):
		_fail("empty hex capture should be allowed, block='%s'" % str(view.get("block_reason")))
		return
	if bool(view.get("show_odds", false)) or "win chance" in text or "odds" in text.to_lower():
		_fail("undefended hex still shows battle odds:\n%s" % text)
		return
	if "No defenders" not in text:
		_fail("undefended hex missing No defenders:\n%s" % text)
		return
	var expect := str(_ren_scr.call(
		"open_fight_empty_hex_line", "Gorenjska", "Udine", days, capital_days
	))
	if expect not in text or "Stages from Udine" not in text:
		_fail("siege readout want '%s' in:\n%s" % [expect, text])
		return
	_mr.call("_show_open_fight_sheet", FID_ITA, _formation(FID_ITA), UDINE, GORENJSKA, ITA)
	var sheet := _sheet_text()
	var btn := _start_button()
	if expect not in sheet or "No defenders" not in sheet:
		_fail("sheet missing siege text:\n%s" % sheet)
		return
	if "win chance" in sheet:
		_fail("sheet showed battle odds for an empty hex:\n%s" % sheet)
		return
	if btn == null or btn.disabled:
		_fail("Start battle should be enabled for the Udine siege")
		return
	_pass("Udine vs Gorenjska: 3-day siege, no battle odds, button enabled")


func _case_capital_days() -> void:
	var days := int(_bm.call("empty_hex_capture_days_needed", ROMA))
	var capital_days := _const_int("res://scripts/combat/BattleManager.gd", "LIGHT_CAPTURE_CAPITAL_DAYS")
	if days != capital_days:
		_fail("Roma capture days want %d got %d" % [capital_days, days])
		return
	var line := str(_ren_scr.call("open_fight_empty_hex_line", "Roma", "Udine", days, capital_days))
	if "4 days" not in line or "4 for a capital" not in line:
		_fail("capital siege line is '%s'" % line)
		return
	_pass("capital capture uses %d days" % days)


func _case_chongjin_hop2() -> void:
	var picked := int(_mr.call("_adjacent_enemy_province_id", CHONGJIN, JAP))
	var hop_name := str(_mr.get("_open_fight_hop2_enemy_name"))
	print("DR2_HOP2 picked=", picked, " name=", hop_name)
	if picked > 0:
		_fail("Chongjin hop-2 was offered as an attack target %d" % picked)
		return
	if "CHN East" not in hop_name:
		_fail("nearest hop-2 name want CHN East got '%s'" % hop_name)
		return
	var view: Dictionary = _mr.call(
		"compose_open_fight_view", JAP, CHONGJIN, picked, FID_CHONG, CHN_EAST_HOP, hop_name
	)
	var text := _join_lines(view)
	if bool(view.get("button_enabled", false)) or bool(view.get("show_odds", false)):
		_fail("hop-2 sheet enabled odds or the button:\n%s" % text)
		return
	if "No adjacent enemy" not in text or "2 hexes away" not in text or "CHN East" not in text:
		_fail("hop-2 sentence missing:\n%s" % text)
		return
	if "win chance" in text:
		_fail("hop-2 sheet showed odds:\n%s" % text)
		return
	_mr.call("_show_open_fight_sheet", FID_CHONG, _formation(FID_CHONG), CHONGJIN, picked, JAP)
	var btn := _start_button()
	if btn == null or not btn.disabled:
		_fail("hop-2 Start battle should be greyed")
		return
	if "win chance" in _sheet_text():
		_fail("hop-2 sheet labels include odds:\n%s" % _sheet_text())
		return
	_pass("Chongjin: no adjacent enemy, march first, no odds")


func _case_sakju_supply() -> void:
	var picked := int(_mr.call("_adjacent_enemy_province_id", SAKJU, JAP))
	if picked != CHN_EAST_SAKJU:
		_fail("Sakju adjacent target want %d got %d" % [CHN_EAST_SAKJU, picked])
		return
	var view: Dictionary = _mr.call("compose_open_fight_view", JAP, SAKJU, picked, FID_SAKJU, -1, "")
	var text := _join_lines(view)
	var block := str(view.get("block_reason", ""))
	print("DR2_SAKJU ", text)
	if bool(view.get("show_odds", false)) or "win chance" in text:
		_fail("pocket staging still shows battle odds:\n%s" % text)
		return
	if "0.15" not in block or "0.50" not in block:
		_fail("supply reason want 0.15 and 0.50 got '%s'" % block)
		return
	if "neighbouring" not in block and "encircled" not in block:
		_fail("supply reason missing pocket/encircled detail: '%s'" % block)
		return
	if "Sakju" not in text:
		_fail("staging hex not named:\n%s" % text)
		return
	if bool(view.get("button_enabled", false)):
		_fail("out-of-supply siege button should be disabled")
		return
	_pass("Sakju pocket: supply 0.15 needs 0.50, no odds")


func _case_siege_toasts() -> void:
	var first: Dictionary = _bm.call("start_land_battle", ITA, GORENJSKA, UDINE, FID_ITA)
	var msg1 := str(first.get("message", first.get("reason", "")))
	print("DR2_SIEGE1 ", msg1, " captured=", str(first.get("siege", {}).get("captured", "")))
	var toast1 := str(_ren_scr.call("open_fight_start_toast", first))
	if msg1 != "Siege day 1 of 3 on Gorenjska. Keep the unit in place.":
		_fail("day-1 siege toast is '%s' raw=%s" % [msg1, str(first)])
		return
	if toast1 != msg1:
		_fail("sheet prefixed the siege toast: '%s'" % toast1)
		return
	if bool((first.get("siege", {}) as Dictionary).get("captured", false)):
		_fail("day 1 must not capture")
		return
	var second: Dictionary = _bm.call("start_land_battle", ITA, GORENJSKA, UDINE, FID_ITA)
	var msg2 := str(second.get("message", second.get("reason", "")))
	print("DR2_SIEGE2 ", msg2)
	if msg2 != "Siege day 1 of 3 (already counted today)":
		_fail("same-day siege toast is '%s'" % msg2)
		return
	var siege: Dictionary = second.get("siege", {})
	if int(siege.get("days", 0)) != 1:
		_fail("same-day click advanced the siege to day %s" % str(siege.get("days")))
		return
	_pass("siege day 1 toast, same-day click stays day 1")


func _case_silent_closes() -> void:
	var refused := str(_mr.call("_open_fight_block_reason", false, "", 123))
	if refused != "Could not open fight: can_assault refused":
		_fail("empty can_assault reason is '%s'" % refused)
		return
	var blank := str(_ren_scr.call("open_fight_start_toast", {}))
	if blank.is_empty() or "Could not open fight" not in blank:
		_fail("empty start result toast is '%s'" % blank)
		return
	var bare: Node = _ren_scr.new() as Node
	bare.call("_show_open_fight_sheet", FID_ITA, null, UDINE, GORENJSKA, ITA)
	var ui_toast := str(bare.get("_last_inspector_toast"))
	bare.free()
	if "fight sheet has no UI layer" not in ui_toast:
		_fail("UI-null close toast is '%s'" % ui_toast)
		return
	_mr.call("_show_open_fight_sheet", FID_ITA, _formation(FID_ITA), UDINE, 999999, ITA)
	var invalid := _sheet_text()
	if "target province invalid" not in invalid:
		_fail("invalid target sheet is:\n%s" % invalid)
		return
	_mr.set("_last_inspector_toast", "")
	_mr.call("_open_fight_from_formation_id", FID_FLEET)
	var fleet_toast := str(_mr.get("_last_inspector_toast"))
	if "Could not open fight" not in fleet_toast or "fleet, air, or space" not in fleet_toast:
		_fail("fleet close toast is '%s'" % fleet_toast)
		return
	_pass("silent-close paths each yield a reason")


func _const_int(path: String, const_name: String) -> int:
	var src := _read(path)
	var needle := "const %s := " % const_name
	var i := src.find(needle)
	if i < 0:
		return -1
	var tail := src.substr(i + needle.length())
	var n := ""
	for ch in tail:
		if ch >= "0" and ch <= "9":
			n += ch
		else:
			break
	return int(n) if not n.is_empty() else -1


func _join_lines(view: Dictionary) -> String:
	var lines_v: Variant = view.get("lines", PackedStringArray())
	if lines_v is PackedStringArray:
		return "\n".join(lines_v)
	if lines_v is Array:
		var bits: PackedStringArray = PackedStringArray()
		for row in lines_v:
			bits.append(str(row))
		return "\n".join(bits)
	return str(lines_v)


func _formation(fid: String) -> Object:
	var lm := root.get_node_or_null("LeaderManager")
	if lm != null and lm.has_method("get_formation"):
		return lm.call("get_formation", fid)
	return null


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


func _start_button() -> Button:
	var sheet := _sheet()
	if sheet == null:
		return null
	var btn := sheet.find_child("BtnStartBattle", true, false)
	return btn as Button
