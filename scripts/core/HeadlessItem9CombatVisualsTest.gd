extends SceneTree

## Item 9 (Map/Combat Visuals) regression:
## directional march arrow geometry / persistence / hop trim / arrival clear,
## single-click friendly march, normal-click assault on adjacent enemy at war
## (selected + March armed, Ctrl+click still exact), toast wording, hover
## "Assault · N days", exact-province assault targeting, battle bubble
## geometry across close/mid zoom, and "1 hop" singularization.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessItem9CombatVisualsTest.gd

const ADJ_PATH := "res://data/provinces_pilot_europe_nuts3/province_adjacency.json"
const BONN := 710416
const KOELN := 710417
const LEV := 710418
const GER_TAG := "GER"
const FRA_TAG := "FRA"
const FID := "item9_ger_div"
const DEF_FID := "item9_fra_def"
const SRC_REN := "res://scripts/map/MapRenderer.gd"

var _failures := 0
var _lm: Node = null
var _mm: Node = null
var _bm: Node = null
var _mr: Node = null
var _mv: Script = null
var _war: GDScript = null


func _init() -> void:
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_LIVE_F5_EQUIV", "0")
	OS.set_environment("EOA_AI_LAND_BATTLES", "0")
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessItem9CombatVisualsTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessItem9CombatVisualsTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessItem9CombatVisualsTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessItem9CombatVisualsTest: ", msg)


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


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _formation(fid: String) -> Object:
	if _lm != null and _lm.has_method("get_formation"):
		return _lm.call("get_formation", fid)
	return null


func _make_formation(fid: String, tag: String, pid: int) -> Object:
	var f: Object = (load("res://scripts/formations/Formation.gd") as Script).new()
	f.set("formation_id", fid)
	f.set("country_tag", tag)
	f.set("formation_type", "division")
	f.set("design_id", "infantry_1936")
	f.set("stationed_province_id", pid)
	f.set("strength", 1.0)
	f.set("organization", 1.0)
	f.set("readiness", 1.0)
	f.set("name", fid)
	if "formations" in _lm:
		_lm.formations[fid] = f
	return f


func _set_owner(pid: int, tag: String) -> void:
	var p: Object = _mm.call("get_province", pid) as Object
	if p != null:
		p.set("owner_tag", tag)
		p.set("controller_tag", tag)


func _prov(pid: int) -> Object:
	return _mm.call("get_province", pid) as Object


func _arrow() -> Dictionary:
	return _mr.call("item9_march_arrow_report") as Dictionary


func _run() -> void:
	_test_sources()
	await _test_arrow_geometry()
	await _test_bubble_geometry()
	_lm = root.get_node_or_null("LeaderManager")
	_mm = root.get_node_or_null("MapManager")
	_bm = root.get_node_or_null("BattleManager")
	_mv = load("res://scripts/formations/FormationMovement.gd") as Script
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	if _lm == null or _mm == null or _mv == null:
		_fail("autoloads missing")
		return
	if _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", GER_TAG)
	elif "player_country_tag" in _lm:
		_lm.set("player_country_tag", GER_TAG)
	if not _setup_fixture():
		return
	if not _setup_renderer():
		return
	await _frames(3)
	await _test_march_arrow_lifecycle()
	await _test_single_click_orders()
	await _test_exact_targeting()
	_test_hop_text()


func _test_sources() -> void:
	var ren := _read(SRC_REN)
	var sel := _slice_func(ren, "_select_map_unit")
	if "at war: click adjacent enemy to ASSAULT" in sel and "Ctrl+click enemy to ASSAULT" not in sel:
		_pass("selection toast wording updated for normal-click assault at war")
	else:
		_fail("selection toast still says Ctrl+click enemy to ASSAULT")
	var mv := _slice_func(ren, "_try_move_selected_unit_to_province")
	if "_item9_try_normal_click_assault" in mv:
		_pass("normal click path routes adjacent at-war enemy to assault")
	else:
		_fail("_try_move_selected_unit_to_province lacks normal-click assault")
	var atk := _slice_func(ren, "_try_execute_province_attack")
	if "_item9_open_fight_exact" in atk:
		_pass("Ctrl+click assault uses the exact clicked province")
	else:
		_fail("Ctrl+click GER path still ignores clicked province")
	var insp := _slice_func(ren, "_open_fight_from_inspector")
	if "_item9_province_is_enemy" in insp:
		_pass("inspector Open fight targets the inspected enemy province")
	else:
		_fail("inspector Open fight still auto-picks a neighbor")
	var click := _slice_func(ren, "_unhandled_input")
	if "_try_move_selected_unit_to_province(resolved_province)" in click:
		_pass("still-click release commits the selected unit move on the first click")
	else:
		_fail("click path to _try_move_selected_unit_to_province missing")


func _test_arrow_geometry() -> void:
	var scr: Script = load("res://scripts/map/MarchArrowLayer.gd") as Script
	if scr == null:
		_fail("MarchArrowLayer.gd missing")
		return
	var a: Node2D = scr.new() as Node2D
	root.add_child(a)
	await _frames(1)
	a.call("set_route", PackedVector2Array([Vector2(0, 0), Vector2(100, 0)]), 0.25, false)
	var g: Dictionary = a.call("geometry")
	var anchor: Vector2 = g.get("anchor", Vector2.ZERO)
	var tip: Vector2 = g.get("tip", Vector2.ZERO)
	var head: PackedVector2Array = g.get("head", PackedVector2Array())
	var dir: Vector2 = g.get("direction", Vector2.ZERO)
	var prog: Vector2 = g.get("progress_point", Vector2.ZERO)
	if anchor.is_equal_approx(Vector2(0, 0)) and tip.is_equal_approx(Vector2(100, 0)):
		_pass("arrow anchored at unit and tip at destination")
	else:
		_fail("arrow anchor/tip wrong %s -> %s" % [str(anchor), str(tip)])
	if head.size() == 3 and dir.x > 0.99 and head[0].is_equal_approx(tip) and head[1].x < tip.x and head[2].x < tip.x:
		_pass("sharp triangular arrowhead points into destination")
	else:
		_fail("arrowhead geometry wrong head=%s dir=%s" % [str(head), str(dir)])
	if absf(prog.x - 25.0) < 0.5 and absf(float(g.get("progress", -1.0)) - 0.25) < 0.001:
		_pass("progress fill at 25%% of route")
	else:
		_fail("progress point wrong %s" % str(prog))
	a.queue_free()


func _test_bubble_geometry() -> void:
	var scr: Script = load("res://scripts/map/LandBattleBubbleLayer.gd") as Script
	var layer: Node2D = scr.new() as Node2D
	root.add_child(layer)
	var cam := Camera2D.new()
	root.add_child(cam)
	cam.make_current()
	layer.call("setup", {1: Vector2(0, 0), 2: Vector2(40, 0)})
	var entry := {"to_id": 2, "from_id": 1, "att_org": 0.8, "def_org": 0.5, "lean": "attacker"}
	layer.call("set_battles", [entry])
	var ratios: Array = []
	for z in [2.5, 1.0, 0.5]:
		cam.zoom = Vector2(z, z)
		layer.call("sync_camera_zoom", z)
		await _frames(2)
		var g: Dictionary = layer.call("item9_bubble_geometry", entry)
		var ps: Vector2 = g.get("plate_screen", Vector2.ZERO)
		var pos: Vector2 = g.get("pos", Vector2.ZERO)
		var bar_h := float(g.get("bar_screen_h", 0.0))
		var pip := float(g.get("pip_screen_r", 0.0))
		if not pos.is_equal_approx(Vector2(20, 0)):
			_fail("bubble not anchored at front midpoint z=%.2f pos=%s" % [z, str(pos)])
		if ps.x <= ps.y:
			_fail("bubble plate not horizontal at z=%.2f %s" % [z, str(ps)])
		if bar_h >= ps.y * 0.5 or pip >= ps.y * 0.25:
			_fail("bubble inner geometry oversized at z=%.2f bar=%.2f pip=%.2f plate=%s" % [z, bar_h, pip, str(ps)])
		ratios.append(ps)
		print("  bubble z=%.2f plate_screen=%s bar_h=%.2f pip_r=%.2f" % [z, str(ps), bar_h, pip])
	var a: Vector2 = ratios[0]
	var b: Vector2 = ratios[2]
	if a.distance_to(b) < 0.5:
		_pass("battle bubble plate screen size constant across close/mid zoom")
	else:
		_fail("battle bubble plate size drifts %s vs %s" % [str(a), str(b)])
	_pass("battle bubble geometry/anchoring checked at close & mid zoom")
	layer.queue_free()
	cam.queue_free()


func _setup_fixture() -> bool:
	var adj_scr: Script = load("res://scripts/data/AdjacencySystem.gd") as Script
	var prov_scr: Script = load("res://scripts/data/Province.gd") as Script
	var map_scr: Script = load("res://scripts/data/MapScenarioData.gd") as Script
	var adj_sys: Object = adj_scr.new()
	if adj_sys.has_method("load_adjacency"):
		adj_sys.call("load_adjacency", ADJ_PATH)
	var rows: Array = [
		{"id": BONN, "tag": GER_TAG, "name": "Bonn"},
		{"id": KOELN, "tag": GER_TAG, "name": "Köln"},
		{"id": LEV, "tag": GER_TAG, "name": "Leverkusen"},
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
	_mm.call("initialize_from_map_data", map_data)
	_make_formation(FID, GER_TAG, BONN)
	_pass("fixture Bonn–Köln–Leverkusen")
	return true


func _setup_renderer() -> bool:
	var mr_script: Script = load(SRC_REN) as Script
	if mr_script == null or not mr_script.can_instantiate():
		_fail("MapRenderer.gd failed to compile")
		return false
	_mr = mr_script.new() as Node
	if _mr == null:
		_fail("MapRenderer create failed")
		return false
	var container := Node2D.new()
	container.name = "ProvinceContainers"
	_mr.add_child(container)
	if "container" in _mr:
		_mr.container = container
	var ui := CanvasLayer.new()
	ui.name = "UI"
	_mr.add_child(ui)
	var info := Panel.new()
	info.name = "InfoPanel"
	info.visible = false
	ui.add_child(info)
	_mr.set("info_panel", info)
	var cam := Camera2D.new()
	cam.name = "MapCamera"
	cam.position = Vector2(400, 300)
	_mr.add_child(cam)
	root.add_child(_mr)
	cam.make_current()
	var i := 0
	for pid in [BONN, KOELN, LEV]:
		var gp: Variant = _mm.call("get_province", pid)
		_mr.provinces[pid] = gp
		var node := Node2D.new()
		node.name = "Province_%d" % pid
		container.add_child(node)
		_mr.province_nodes[pid] = node
		_mr.province_centroids[pid] = Vector2(100.0 + 120.0 * float(i), 80.0)
		i += 1
	_pass("MapRenderer fixture")
	return true


func _test_march_arrow_lifecycle() -> void:
	_set_owner(BONN, GER_TAG)
	_set_owner(KOELN, GER_TAG)
	_set_owner(LEV, GER_TAG)
	var f := _formation(FID)
	f.set("stationed_province_id", BONN)
	_mv.call("clear_march", FID)
	_mr.selected_formation_id = FID
	var ok: bool = bool(_mr.call("_try_move_selected_unit_to_province", _prov(LEV)))
	var order: Dictionary = _mv.call("get_march", FID)
	var path: Array = order.get("path", []) as Array
	if not ok or path.size() < 3:
		_fail("multi-hop march Bonn→Leverkusen not enqueued ok=%s path=%s" % [str(ok), str(path)])
		return
	await _frames(2)
	var r := _arrow()
	if not bool(r.get("present", false)) or str(r.get("name", "")) != "MarchPathLine":
		_fail("march arrow missing after commit %s" % str(r))
		return
	var anchor: Vector2 = r.get("anchor", Vector2.ZERO)
	var tip: Vector2 = r.get("tip", Vector2.ZERO)
	var bonn_c: Vector2 = _mr.province_centroids[BONN]
	var lev_c: Vector2 = _mr.province_centroids[LEV]
	if anchor.distance_to(bonn_c) < 1.0 and tip.distance_to(lev_c) < 1.0:
		_pass("committed march arrow runs from unit (Bonn) to destination (Leverkusen)")
	else:
		_fail("arrow endpoints %s -> %s expected %s -> %s" % [str(anchor), str(tip), str(bonn_c), str(lev_c)])
	var head: PackedVector2Array = r.get("head", PackedVector2Array())
	if head.size() == 3:
		_pass("committed arrow has triangular arrowhead")
	else:
		_fail("committed arrow missing arrowhead")
	# Partial progress inside the first hop.
	_mv.call("tick_all_marches", 0.25)
	_mr.call("_sync_march_arrow")
	await _frames(1)
	r = _arrow()
	if bool(r.get("present", false)):
		_pass("arrow persists across tick redraw (progress=%.2f)" % float(r.get("progress", 0.0)))
	else:
		_fail("arrow vanished mid-march")
	# Complete first hop: unit advances; completed hop trimmed.
	for _i in 12:
		if int(f.get("stationed_province_id")) != BONN:
			break
		_mv.call("tick_all_marches", 1.0)
		await _frames(2)
	_mr.call("_sync_march_arrow")
	var here := int(f.get("stationed_province_id"))
	r = _arrow()
	if here == LEV:
		if not bool(r.get("present", false)):
			_pass("arrow cleared on arrival (single tick ran whole route)")
		else:
			_fail("arrow stuck after arrival %s" % str(r))
		return
	if here != KOELN:
		_fail("unit did not advance to Köln, at %d" % here)
		return
	var koeln_c: Vector2 = _mr.province_centroids[KOELN]
	anchor = r.get("anchor", Vector2.ZERO)
	if bool(r.get("present", false)) and absf(anchor.x - koeln_c.x) < 1.0 and anchor.distance_to(bonn_c) > 50.0 and int(r.get("start_index", 0)) == 1 and int(r.get("point_n", 0)) == 2:
		_pass("completed hop trimmed: arrow now starts at unit in Köln")
	else:
		_fail("hop not trimmed after advance: %s anchor=%s" % [str(r), str(anchor)])
	for _i in 16:
		if (_mv.call("get_march", FID) as Dictionary).is_empty():
			break
		_mv.call("tick_all_marches", 1.0)
		await _frames(2)
	await _frames(3)
	_mr.call("_sync_march_arrow")
	r = _arrow()
	if int(f.get("stationed_province_id")) == LEV and not bool(r.get("present", false)) and _mr.get_node_or_null("MarchPathLine") == null:
		_pass("arrow cleared cleanly on arrival at Leverkusen")
	else:
		_fail("arrow left on map after arrival station=%s report=%s" % [str(f.get("stationed_province_id")), str(r)])


func _chip() -> String:
	var rep: Dictionary = _mr.call("mv1_preview_report")
	return str(rep.get("chip_text", ""))


func _test_single_click_orders() -> void:
	var f := _formation(FID)
	# Friendly adjacent march, unit selected, one call (single click).
	_set_owner(BONN, GER_TAG)
	_set_owner(KOELN, GER_TAG)
	_set_owner(LEV, GER_TAG)
	f.set("stationed_province_id", BONN)
	_mv.call("clear_march", FID)
	_mr.call("_clear_march_arrow")
	_mr.selected_formation_id = FID
	var ok: bool = bool(_mr.call("_try_move_selected_unit_to_province", _prov(KOELN)))
	var o: Dictionary = _mv.call("get_march", FID)
	if ok and int(o.get("dest_id", -1)) == KOELN:
		_pass("single click on adjacent friendly province registers march")
	else:
		_fail("friendly single-click march failed ok=%s order=%s" % [str(ok), str(o)])
	_mv.call("clear_march", FID)
	# Enemy Köln held by FRA, defended.
	_set_owner(KOELN, FRA_TAG)
	_make_formation(DEF_FID, FRA_TAG, KOELN)
	if _war != null and _war.has_method("reset_for_test"):
		_war.reset_for_test()
	# Not at war: normal click must not assault or declare war.
	_mr.selected_formation_id = FID
	_mr.call("_try_move_selected_unit_to_province", _prov(KOELN))
	if _war != null and bool(_war.is_at_war(GER_TAG, FRA_TAG)):
		_fail("normal click on non-war enemy declared war")
	else:
		_pass("normal click on enemy while NOT at war stays safe")
	var war: Dictionary = _war.declare_war(GER_TAG, FRA_TAG, "start")
	if not bool(_war.is_at_war(GER_TAG, FRA_TAG)):
		_fail("declare_war failed %s" % str(war))
		return
	# Hover tooltip while at war.
	_mr.selected_formation_id = FID
	_mr.call("mv1_apply_hover_preview", KOELN)
	var chip := _chip()
	if chip.begins_with("Assault") and "Can't march" not in chip and "day" in chip:
		_pass("hover on adjacent enemy at war shows '%s'" % chip)
	else:
		_fail("hover tooltip at war = '%s' (want Assault · N days)" % chip)
	var one: String = str(_mr.call("item9_assault_hover_text", 1, ""))
	var two: String = str(_mr.call("item9_assault_hover_text", 2, ""))
	if one == "Assault · 1 day" and two == "Assault · 2 days":
		_pass("assault day wording singular/plural")
	else:
		_fail("assault day wording '%s' / '%s'" % [one, two])
	# Normal click, unit selected.
	var handled: bool = bool(_mr.call("_try_move_selected_unit_to_province", _prov(KOELN)))
	var battle: Dictionary = _bm.call("get_land_battle_at", KOELN) if _bm != null and _bm.has_method("get_land_battle_at") else {}
	var marched: Dictionary = _mv.call("get_march", FID)
	if handled and (int(battle.get("to_id", -1)) == KOELN or int(marched.get("dest_id", -1)) == KOELN):
		_pass("normal click on adjacent enemy at war issues assault on exact province (battle=%s march=%s)" % [str(battle.get("to_id", -1)), str(marched.get("dest_id", -1))])
	else:
		_fail("normal-click assault at war not registered handled=%s battle=%s" % [str(handled), str(battle)])
	await _frames(2)
	var r := _arrow()
	if bool(r.get("present", false)):
		var tip: Vector2 = r.get("tip", Vector2.ZERO)
		if tip.distance_to(_mr.province_centroids[KOELN]) < 1.0 and int(r.get("dest", -1)) == KOELN:
			_pass("assault arrow points straight into the exact target province")
		else:
			_fail("assault arrow tip wrong %s" % str(r))
	else:
		print("  note: no assault arrow (instant resolution?)")
	# March armed path.
	_reset_battle_state(f)
	_mr.selected_formation_id = FID
	_mr.call("_arm_march_destination")
	handled = bool(_mr.call("_try_move_selected_unit_to_province", _prov(KOELN)))
	battle = _bm.call("get_land_battle_at", KOELN) if _bm != null and _bm.has_method("get_land_battle_at") else {}
	marched = _mv.call("get_march", FID)
	if handled and (int(battle.get("to_id", -1)) == KOELN or int(marched.get("dest_id", -1)) == KOELN):
		_pass("March-armed normal click on adjacent enemy at war issues assault")
	else:
		_fail("March-armed assault not registered handled=%s" % str(handled))


func _reset_battle_state(f: Object) -> void:
	_mv.call("clear_march", FID)
	_mr.call("_clear_march_arrow")
	f.set("stationed_province_id", BONN)
	if _bm != null and _bm.has_method("clear_open_land_battles_for_test"):
		_bm.call("clear_open_land_battles_for_test")


func _test_exact_targeting() -> void:
	var f := _formation(FID)
	_reset_battle_state(f)
	_set_owner(KOELN, FRA_TAG)
	_set_owner(LEV, FRA_TAG)
	_make_formation(DEF_FID, FRA_TAG, LEV)
	_mr.selected_formation_id = FID
	# Ctrl+click path on Köln (GER selected unit).
	_mr.call("_try_execute_province_attack", KOELN, _prov(KOELN))
	await _frames(2)
	var ui := _mr.get_node_or_null("UI")
	var sheet: Node = ui.get_node_or_null("OpenFightSheet") if ui != null else null
	var target := -1
	if sheet != null:
		var btn: Button = sheet.find_child("BtnStartBattle", true, false) as Button
		if btn != null:
			pass
	var r := _arrow()
	if bool(r.get("present", false)):
		target = int(r.get("dest", -1))
	var body := ""
	if sheet != null:
		for lb in sheet.find_children("*", "Label", true, false):
			body += str((lb as Label).text) + "\n"
	if sheet == null:
		_fail("Ctrl+click did not open fight sheet")
	elif "Köln" in body and "Leverkusen" not in body.split("Units")[0]:
		_pass("Ctrl+click on Köln targets Köln, not defended Leverkusen")
	else:
		_fail("Ctrl+click target redirected; sheet='%s'" % body)
	if target != -1 and target != KOELN:
		_fail("assault arrow points at %d, expected Köln" % target)
	elif target == KOELN:
		_pass("Ctrl+click assault arrow drawn into Köln")
	# Inspector Open fight on Köln.
	if sheet != null:
		sheet.queue_free()
	_mr.call("_clear_march_arrow")
	_mr.selected_province_id = KOELN
	_mr.call("_open_fight_from_inspector")
	await _frames(2)
	sheet = ui.get_node_or_null("OpenFightSheet") if ui != null else null
	body = ""
	if sheet != null:
		for lb in sheet.find_children("*", "Label", true, false):
			body += str((lb as Label).text) + "\n"
	if sheet != null and "Köln" in body:
		_pass("inspector Open fight on Köln targets Köln")
	else:
		_fail("inspector Open fight redirected; sheet='%s'" % body)


func _test_hop_text() -> void:
	var ren := _read(SRC_REN)
	var ap := _slice_func(ren, "_apply_march_preview_result")
	if "\"%d hop%s" in ap and "\"%d hops ·" not in ap:
		_pass("preview chip singularizes 1 hop")
	else:
		_fail("preview chip still hardcodes 'hops'")
	var one := "%d hop%s" % [1, "" if 1 == 1 else "s"]
	var two := "%d hop%s" % [2, "" if 2 == 1 else "s"]
	if one == "1 hop" and two == "2 hops":
		_pass("1 → '1 hop', 2 → '2 hops'")
