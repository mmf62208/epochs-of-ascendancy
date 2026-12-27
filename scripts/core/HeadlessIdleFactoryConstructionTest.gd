extends SceneTree

## Headless verification: Idle General Factories -> Construction Speed (Tier 2)
## + OP-113 audit fixes.
## 1. +10% Construction per Civil Works General Factory, cap +50% at 5; idle Shipyards excluded.
## 2. Production header text (0/3/5/7 idle), onboarding note, dismissible in-Production surplus banner.
## 3. OP-113: Daily out counts active factories only; IDM completes on progress (speed shortens time);
##    completed Factory special site credits a real factory in FactoryManager.

const TAG := "TST"
const PID_A := 889301
const PID_B := 889302
const PID_C := 889303

var _failures: int = 0
var _checks: int = 0
var _pm: Node = null
var _fm: Node = null
var _idm: Node = null
var _mm: Node = null
var _created_factory_ids: Array[int] = []
var _added_pids: Array[int] = []


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessIdleFactoryConstructionTest: ", "PASS" if ok else "FAIL", " (checks=", _checks, " failures=", _failures, ")")
	print("HeadlessIdleFactoryConstructionTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	_checks += 1
	print("  [FAIL] HeadlessIdleFactoryConstructionTest: ", msg)


func _pass(msg: String) -> void:
	_checks += 1
	print("  [PASS] HeadlessIdleFactoryConstructionTest: ", msg)


func _expect(cond: bool, msg: String) -> void:
	if cond:
		_pass(msg)
	else:
		_fail(msg)


func _run() -> void:
	_pm = root.get_node_or_null("ProductionManager")
	_fm = root.get_node_or_null("FactoryManager")
	_idm = root.get_node_or_null("InfrastructureDevelopmentManager")
	_mm = root.get_node_or_null("MapManager")
	if _pm == null or _fm == null or _idm == null:
		_fail("autoloads missing pm=%s fm=%s idm=%s" % [_pm, _fm, _idm])
		return
	for _i in range(3):
		await process_frame
	_test_bonus_counts_and_header()
	await _test_production_screen_ui()
	_test_speed_shortens_completion()
	_test_daily_out_active_only()
	_test_factory_special_site_credit()
	_cleanup()


func _make_factory(ftype: String, design: String = "") -> Variant:
	var f: Variant = _fm.create_factory_for_province(PID_A, TAG, 0, ftype, 1)
	if f == null:
		_fail("could not create factory type %s" % ftype)
		return null
	f.current_production_design = design
	_created_factory_ids.append(f.factory_id)
	return f


func _clear_factories() -> void:
	for fid in _created_factory_ids:
		if _fm.has_method("unregister_factory"):
			_fm.unregister_factory(fid)
		elif _fm.factories is Dictionary:
			_fm.factories.erase(fid)
	_created_factory_ids.clear()
	if _pm.has_method("reset_civil_works"):
		_pm.reset_civil_works(TAG)
	_pm.invalidate_production_cache(TAG)


func _set_idle_general(n: int) -> void:
	_clear_factories()
	for _i in range(n):
		_make_factory("standard", "")
	# One active General Factory and two idle Shipyards: neither may add to the bonus.
	_make_factory("standard", "infantry_k98_bolt_action")
	_make_factory("shipyard", "")
	_make_factory("shipyard", "")


func _test_bonus_counts_and_header() -> void:
	var cases := [
		[0, 0, "Construction: 0 / 5 (+0%)"],
		[3, 30, "Construction: 3 / 5 (+30%)"],
		[5, 50, "Construction: 5 / 5 (+50% MAX)"],
		[7, 50, "Construction: 5 / 5 (+50% MAX)"],
	]
	for c in cases:
		var n := int(c[0])
		_set_idle_general(n)
		var idle := int(_pm.count_idle_general_factories(TAG))
		_expect(idle == n, "%d idle General Factories counted (got %d; idle shipyards + active factory excluded)" % [n, idle])
		var bonus := float(_pm.get_idle_general_factory_construction_bonus(TAG))
		_expect(absf(bonus - float(c[1]) / 100.0) < 0.0001, "%d idle -> +%d%% construction bonus (got %.3f)" % [n, int(c[1]), bonus])
		var mult := float(_idm.get_idle_general_factory_construction_multiplier(TAG))
		_expect(absf(mult - (1.0 + float(c[1]) / 100.0)) < 0.0001, "%d idle -> IDM multiplier %.2f (got %.3f)" % [n, 1.0 + float(c[1]) / 100.0, mult])
		var header := str(_pm.get_idle_general_factory_header_text(TAG))
		_expect(header == str(c[2]), "%d idle header '%s' (got '%s')" % [n, str(c[2]), header])
		var summ: Dictionary = _pm.get_idle_general_factory_construction_summary(TAG)
		_expect(bool(summ.get("surplus_alert", false)) == (n > 5), "%d idle surplus alert=%s" % [n, str(n > 5)])
		if n > 5:
			_expect("surplus" in str(summ.get("idle_label", "")).to_lower(), "%d idle surplus on wrapping line: %s" % [n, str(summ.get("idle_label", ""))])
	# Shipyards only: bonus stays 0.
	_clear_factories()
	_make_factory("shipyard", "")
	_make_factory("shipyard", "")
	_make_factory("shipyard", "")
	_expect(int(_pm.count_idle_general_factories(TAG)) == 0 and absf(float(_pm.get_idle_general_factory_construction_bonus(TAG))) < 0.0001,
		"3 idle Shipyards alone give +0% construction")
	var note := str(_pm.IDLE_GENERAL_FACTORY_CONSTRUCTION_NOTE)
	_expect("+10%" in note and "+50%" in note and "Construction" in note, "onboarding note explains +10%% each up to +50%%: '%s'" % note)


func _test_production_screen_ui() -> void:
	var packed: PackedScene = load("res://scenes/ui/ProductionAssignmentScreen.tscn") as PackedScene
	if packed == null:
		_fail("ProductionAssignmentScreen.tscn missing")
		return
	var screen: Node = packed.instantiate()
	screen.set("country_tag", TAG)
	root.add_child(screen)
	for _i in range(6):
		await process_frame
	_set_idle_general(3)
	screen.call("refresh_screen")
	await process_frame
	var st: Dictionary = screen.call("get_idle_general_factory_ui_state")
	_expect(str(st.get("header_text", "")).begins_with("Construction: 3 / 5 (+30%)"), "screen header at 3 idle: '%s'" % str(st.get("header_text", "")))
	_expect(not bool(st.get("banner_visible", true)), "surplus banner hidden at 3 idle")
	_expect("+10%" in str(st.get("note_text", "")), "screen shows onboarding note: '%s'" % str(st.get("note_text", "")))
	_set_idle_general(7)
	screen.call("refresh_screen")
	await process_frame
	st = screen.call("get_idle_general_factory_ui_state")
	_expect("Construction: 5 / 5 (+50% MAX)" in str(st.get("header_text", "")), "screen header at 7 idle: '%s'" % str(st.get("header_text", "")))
	_expect(bool(st.get("banner_visible", false)) or int(st.get("surplus", 0)) > 0, "surplus visible at 7 idle")
	_expect("surplus" in str(st.get("banner_text", "")).to_lower() or "surplus" in str(st.get("idle_label", "")).to_lower() or "surplus" in str(st.get("header_text", "")).to_lower(), "surplus copy present: '%s'" % str(st.get("banner_text", "")))
	var banner := screen.get_node_or_null("MarginContainer/VBoxContainer/IdleGeneralFactorySurplusBanner")
	_expect(banner != null, "surplus banner lives inside the Production panel")
	screen.call("_on_idle_surplus_dismissed")
	st = screen.call("get_idle_general_factory_ui_state")
	_expect(not bool(st.get("banner_visible", true)) and bool(st.get("dismissed", false)), "Dismiss hides the surplus banner")
	screen.call("refresh_screen")
	st = screen.call("get_idle_general_factory_ui_state")
	_expect(not bool(st.get("banner_visible", true)), "dismissed banner stays hidden while surplus remains")
	_set_idle_general(5)
	screen.call("refresh_screen")
	st = screen.call("get_idle_general_factory_ui_state")
	_expect("Construction: 5 / 5 (+50% MAX)" in str(st.get("header_text", "")) and not bool(st.get("banner_visible", true)), "5 idle: header '%s', banner hidden" % str(st.get("header_text", "")))
	_set_idle_general(0)
	screen.call("refresh_screen")
	st = screen.call("get_idle_general_factory_ui_state")
	_expect("Construction: 0 / 5 (+0%)" in str(st.get("header_text", "")), "0 idle: header '%s'" % str(st.get("header_text", "")))
	screen.queue_free()
	await process_frame


func _add_province(pid: int) -> void:
	if _mm == null or not ("_provinces" in _mm):
		return
	if _mm._provinces.has(pid):
		return
	var prov_scr: GDScript = load("res://scripts/data/Province.gd") as GDScript
	var p: Variant = prov_scr.new()
	p.id = pid
	p.name = "IdleFactoryTest%d" % pid
	p.owner_tag = TAG
	p.controller_tag = TAG
	p.infrastructure = 3
	p.domain = "land"
	_mm._provinces[pid] = p
	_added_pids.append(pid)


func _days_to_complete(pid: int, idle_n: int) -> int:
	_set_idle_general(idle_n)
	_idm.active_projects.erase(pid)
	_idm.restore_project(pid, {
		"province_id": pid,
		"axis": "infrastructure",
		"owner_tag": TAG,
		"starting_level": 3,
		"target_level": 4,
		"progress": 0.0,
		"work_per_day_base": 2.5,
		"days_remaining": 40,
		"status": "active",
	})
	var days := 0
	while days < 200 and _idm.active_projects.has(pid):
		_idm.advance_daily_projects(1936, 1, 1)
		days += 1
	return days


func _test_speed_shortens_completion() -> void:
	var d0 := _days_to_complete(PID_A, 0)
	var d3 := _days_to_complete(PID_A, 3)
	var d5 := _days_to_complete(PID_A, 5)
	var d7 := _days_to_complete(PID_A, 7)
	print("  [INFO] days to complete: idle0=%d idle3=%d idle5=%d idle7=%d" % [d0, d3, d5, d7])
	_expect(d0 == 40, "baseline 0 idle completes in 40 days (got %d)" % d0)
	_expect(d3 < d0, "3 idle (+30%%) shortens completion: %d < %d" % [d3, d0])
	_expect(d5 < d3, "5 idle (+50%%) shortens further: %d < %d" % [d5, d3])
	_expect(d7 == d5, "7 idle capped at +50%% like 5 idle: %d == %d" % [d7, d5])
	_expect(d3 == int(ceil(100.0 / (2.5 * 1.30) - 0.0001)), "3 idle days match 2.5*1.30 work/day (got %d)" % d3)


func _test_daily_out_active_only() -> void:
	_clear_factories()
	_make_factory("standard", "infantry_k98_bolt_action")
	_make_factory("standard", "infantry_k98_bolt_action")
	_pm.invalidate_production_cache(TAG)
	var before: float = float(_pm.get_production_screen_data(TAG, false).estimated_daily_output)
	_make_factory("standard", "")
	_make_factory("standard", "")
	_make_factory("shipyard", "")
	_pm.invalidate_production_cache(TAG)
	var after: float = float(_pm.get_production_screen_data(TAG, false).estimated_daily_output)
	_expect(before > 0.0, "Daily out with 2 active factories > 0 (%.2f)" % before)
	_expect(absf(after - before) < 0.0001, "Daily out ignores idle factories: %.2f -> %.2f after adding 3 idle" % [before, after])


func _test_factory_special_site_credit() -> void:
	_clear_factories()
	_add_province(PID_B)
	_add_province(PID_C)
	if _mm == null or not _mm._provinces.has(PID_B):
		_fail("could not add test province for special site")
		return
	var before := int(_fm.count_factories_for_owner(TAG))
	_idm.active_projects.erase(PID_B)
	_idm.restore_project(PID_B, {
		"province_id": PID_B,
		"axis": "special_site",
		"owner_tag": TAG,
		"progress": 0.0,
		"work_per_day_base": 2.5,
		"days_remaining": 0,
		"status": "active",
		"modifiers": {"special_site_id": "factory_tier_1"},
	})
	var days := 0
	while days < 200 and _idm.active_projects.has(PID_B):
		_idm.advance_daily_projects(1936, 1, 1)
		days += 1
	var after := int(_fm.count_factories_for_owner(TAG))
	var prov: Variant = _mm._provinces.get(PID_B)
	var sites := 0
	if prov != null and "special_sites" in prov:
		sites = prov.special_sites.size()
	_expect(sites >= 1, "Factory special site built in province (sites=%d, days=%d)" % [sites, days])
	_expect(after == before + 1, "completed Factory special site credits FactoryManager: %d -> %d" % [before, after])
	var idle := int(_pm.count_idle_general_factories(TAG))
	_expect(idle == 1, "credited factory is an idle General Factory (idle=%d)" % idle)
	# Non-factory site must not credit a factory.
	var before2 := int(_fm.count_factories_for_owner(TAG))
	_idm.restore_project(PID_C, {
		"province_id": PID_C,
		"axis": "special_site",
		"owner_tag": TAG,
		"progress": 0.0,
		"work_per_day_base": 2.5,
		"status": "active",
		"modifiers": {"special_site_id": "airfield_tier_1"},
	})
	days = 0
	while days < 200 and _idm.active_projects.has(PID_C):
		_idm.advance_daily_projects(1936, 1, 1)
		days += 1
	var after2 := int(_fm.count_factories_for_owner(TAG))
	_expect(after2 == before2, "completed Airfield special site does not add a factory: %d -> %d" % [before2, after2])


func _cleanup() -> void:
	_clear_factories()
	for pid in [PID_A, PID_B, PID_C]:
		_idm.active_projects.erase(pid)
	if _mm != null and "_provinces" in _mm:
		for pid in _added_pids:
			_mm._provinces.erase(pid)
