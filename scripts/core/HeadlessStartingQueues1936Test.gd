extends SceneTree

## 1936 default factory queues + free-factory reservation.
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessStartingQueues1936Test.gd
##
## Does not load the 3520-province board. Registers synthetic factories per tag,
## applies StartingQueues1936, and checks nation/era designs + a free pool.

const TUTORIAL_PATH := "res://data/tutorial/first_session_1936.json"
const TUTORIAL_MD5 := "1435ed36498cb4fb41dcca67043e124a"
const FOCUS: Array[String] = ["ITA", "GER", "JAP"]
const MAJORS: Array[String] = ["GER", "FRA", "ENG", "USA", "SOV", "ITA", "JAP"]
const MILITARY_N := 12
const NAVAL_SLOTS := 4

var _failures := 0
var _pm: Node = null
var _fm: Node = null
var _created_fids: Array[int] = []


func _init() -> void:
	call_deferred("_run_and_quit")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessStartingQueues1936Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessStartingQueues1936Test: ", msg)


func _run_and_quit() -> void:
	_run()
	var ok := _failures == 0
	print("HeadlessStartingQueues1936Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessStartingQueues1936Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _autoload(name: String) -> Node:
	return root.get_node_or_null(name)


func _run() -> void:
	_pm = _autoload("ProductionManager")
	_fm = _autoload("FactoryManager")
	var gd: Node = _autoload("GameData")
	if _pm == null:
		_fail("ProductionManager autoload missing")
		return
	if _fm == null:
		_fail("FactoryManager autoload missing")
		return
	if gd == null or not ("design_data" in gd) or gd.design_data == null:
		_fail("GameData.design_data missing")
		return
	_test_tutorial_md5()
	_test_templates_exist()
	_test_infantry_nation_map()
	_test_apply_leaves_free_factories()
	_test_bootstrap_rejects_leaks()
	_cleanup_created()


func _test_tutorial_md5() -> void:
	if not FileAccess.file_exists(TUTORIAL_PATH):
		_fail("tutorial json missing")
		return
	var got := FileAccess.get_md5(TUTORIAL_PATH)
	if got != TUTORIAL_MD5:
		_fail("tutorial md5 %s != %s" % [got, TUTORIAL_MD5])
		return
	_pass("tutorial first_session_1936.json md5=%s" % got)


func _test_templates_exist() -> void:
	var gd: Node = _autoload("GameData")
	for tag in MAJORS:
		var queued: Array[String] = StartingQueues1936.designs_for(tag, "military")
		queued.append_array(StartingQueues1936.designs_for(tag, "naval"))
		var inf := StartingQueues1936.infantry_design_for(tag)
		if not inf.is_empty() and inf not in queued:
			queued.append(inf)
		if queued.is_empty():
			_fail("%s empty 1936 queue" % tag)
			continue
		for did in queued:
			var tpl: Variant = gd.design_data.get_template(did)
			if tpl == null:
				_fail("%s template missing: %s" % [tag, did])
				return
			var year := 0
			if tpl is Object and "unlock_year" in tpl:
				year = int(tpl.unlock_year)
			if year > 1936:
				_fail("%s design %s unlock_year=%d > 1936" % [tag, did, year])
				return
	_pass("all major 1936 queue designs loaded with unlock_year<=1936")


func _test_infantry_nation_map() -> void:
	if StartingQueues1936.infantry_design_for("ITA") == "infantry_k98_bolt_action":
		_fail("ITA infantry is still Kar98k")
		return
	if StartingQueues1936.infantry_design_for("JAP") == "infantry_k98_bolt_action":
		_fail("JAP infantry is still Kar98k")
		return
	if StartingQueues1936.infantry_design_for("USA") == "infantry_m1_garand":
		_fail("USA 1936 infantry is M1 Garand (not yet mass-produced)")
		return
	if StartingQueues1936.infantry_design_for("GER") != "infantry_k98_bolt_action":
		_fail("GER infantry should be Kar98k")
		return
	if StartingQueues1936.infantry_design_for("ITA") != "infantry_carcano_m91":
		_fail("ITA infantry expected Carcano")
		return
	_pass("nation infantry map: ITA Carcano, GER K98, JAP Arisaka, USA Springfield")


func _test_apply_leaves_free_factories() -> void:
	for tag in FOCUS:
		_seed_factories(tag, MILITARY_N, NAVAL_SLOTS)
		var row := StartingQueues1936.apply_for_country(tag)
		var total_m := int(row.get("total_military", 0))
		var assigned := int(row.get("assigned_military", 0))
		var free_m := int(row.get("free_military", 0))
		var lines := int(row.get("lines", 0))
		print(
			"  [INFO] %s apply mil=%d/%d free=%d nav=%d/%d lines=%d designs=%s"
			% [
				tag,
				assigned,
				total_m,
				free_m,
				int(row.get("assigned_naval_slots", 0)),
				int(row.get("total_naval_slots", 0)),
				lines,
				",".join(row.get("designs", PackedStringArray())),
			]
		)
		if total_m != MILITARY_N:
			_fail("%s military factory count %d != %d" % [tag, total_m, MILITARY_N])
			continue
		if assigned <= 0:
			_fail("%s has no assigned military factories" % tag)
			continue
		if free_m <= 0:
			_fail("%s has no free military factories" % tag)
			continue
		if assigned >= total_m:
			_fail("%s queued factories not < total (%d/%d)" % [tag, assigned, total_m])
			continue
		var share := float(free_m) / float(total_m)
		if share < 0.20 or share > 0.50:
			_fail("%s free share %.3f outside 0.20–0.50" % [tag, share])
			continue
		var designs: PackedStringArray = row.get("designs", PackedStringArray())
		var joined := ",".join(designs)
		if tag == "ITA" and "k98" in joined:
			_fail("ITA queue still contains k98: %s" % joined)
			continue
		if tag == "JAP" and ("yamato" in joined or "a6m" in joined or "k98" in joined):
			_fail("JAP queue anachronism: %s" % joined)
			continue
		if tag == "GER" and ("tiger" in joined or "sherman" in joined):
			_fail("GER queue anachronism: %s" % joined)
			continue
		if lines <= 0:
			_fail("%s produced zero lines" % tag)
			continue
		_pass(
			"%s queues=%s assigned=%d free=%d (%.0f%%) lines=%d"
			% [tag, joined, assigned, free_m, share * 100.0, lines]
		)


func _test_bootstrap_rejects_leaks() -> None:
	_seed_factories("ITA", 4, 2)
	var ita_fid := _created_fids[0] if not _created_fids.is_empty() else 0
	if ita_fid <= 0:
		_fail("ITA factory missing for leak bootstrap")
		return
	if bool(_pm.bootstrap_line_on_factory("oob_ITA_infantry_k98_bolt_action", "infantry_k98_bolt_action", ita_fid)):
		_fail("ITA bootstrap still accepted German Kar98k")
		return
	if bool(_pm.bootstrap_line_on_factory("oob_USA_m4_sherman_medium_tank", "m4_sherman_medium_tank", ita_fid)):
		_fail("bootstrap accepted 1942 M4 Sherman on an oob_ line")
		return
	_seed_factories("GER", 4, 2)
	var ger_fid := 0
	for fid in _created_fids:
		var fac: Variant = _fm.get_factory(fid) if _fm.has_method("get_factory") else null
		if fac != null and str(fac.owner_tag) == "GER" and str(fac.factory_type) != "shipyard":
			ger_fid = int(fid)
			break
	if ger_fid <= 0:
		_fail("GER factory missing for allowed Kar98k bootstrap")
		return
	var k98_gate: Dictionary = StartingQueues1936.boot_design_allowed("GER", "infantry_k98_bolt_action")
	if not bool(k98_gate.get("allowed", false)):
		_fail("GER Kar98k should be allowed: %s" % str(k98_gate.get("error", "")))
		return
	if not bool(_pm.bootstrap_line_on_factory("oob_GER_infantry_k98_bolt_action", "infantry_k98_bolt_action", ger_fid)):
		_fail("GER bootstrap rejected its own Kar98k")
		return
	_pass("oob_ bootstrap rejects ITA Kar98k and Sherman; GER Kar98k allowed")


func _seed_factories(tag: String, military_n: int, naval_slots: int) -> void:
	# Deterministic synthetic ids far from world_accurate province encoding.
	var base_pid := 880000 + (tag.unicode_at(0) * 10)
	for i in military_n:
		var fac: Factory = _make_factory(base_pid, i + 1, tag, "standard", 1)
		if fac != null:
			_created_fids.append(int(fac.factory_id))
	var sy: Factory = _make_factory(base_pid + 50, 1, tag, "shipyard", naval_slots)
	if sy != null:
		_created_fids.append(int(sy.factory_id))


func _make_factory(province_id: int, slot: int, tag: String, ftype: String, max_lines: int) -> Factory:
	var fid := province_id * 100 + slot
	_erase_factory(fid)
	var factory: Factory = Factory.new()
	factory.factory_id = fid
	factory.province_id = province_id
	factory.owner_tag = tag
	factory.factory_type = ftype
	factory.max_production_lines = max_lines
	factory.current_efficiency = 1.0
	if _fm.has_method("register_factory"):
		_fm.register_factory(factory)
	return factory


func _erase_factory(factory_id: int) -> void:
	if _fm == null:
		return
	if "factories" in _fm and typeof(_fm.factories) == TYPE_DICTIONARY:
		_fm.factories.erase(factory_id)
	var pid := int(float(factory_id) / 100.0)
	if "province_to_factories" in _fm and typeof(_fm.province_to_factories) == TYPE_DICTIONARY:
		if _fm.province_to_factories.has(pid):
			var ids: Array = _fm.province_to_factories[pid]
			ids.erase(factory_id)
			if ids.is_empty():
				_fm.province_to_factories.erase(pid)


func _cleanup_created() -> void:
	if _pm != null and _pm.has_method("get_line_ids") and _pm.has_method("remove_line"):
		for lid_v in _pm.get_line_ids():
			var lid := str(lid_v)
			if lid.begins_with("oob_"):
				_pm.remove_line(lid)
	for fid in _created_fids:
		_erase_factory(fid)
	_created_fids.clear()
