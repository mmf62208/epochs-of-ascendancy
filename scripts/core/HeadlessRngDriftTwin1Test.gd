extends SceneTree
## RNG-DRIFT-C1 twin-run daily section-hash harness.
##
##   tools/eoa_rng_drift_twin1.sh
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessRngDriftTwin1Test.gd
##
## Env:
##   RNG_TWIN_MODE=control|preview|seeds   (default control)
##   RNG_TWIN_SEED=1                       boot seed() and default run_seed
##   RNG_TWIN_DAYS=30
##   RNG_TWIN_K=12                         extra preview pairs (preview mode)
##   RNG_TWIN_RUN_SEED                     override TimeManager.run_seed (empty = seed)
##
## control: two in-process runs, same seed, no extra previews. Tip must be NONE.
## preview: run B calls get_battle_preview on K adjacent pairs before each day.
## seeds:   seeds 1,2,3 at d30, prints controller-map md5 (measuring).

const _Hash = preload("res://scripts/core/SaveStateHash.gd")

const FORM_TAGS: Array[String] = ["GER", "FRA", "ENG", "SOV", "ITA", "JAP", "POL", "USA"]
const _KNOWN_PAIRS: Array = [
	[710173, 710739],
	[710739, 710173],
	[903981, 902598],
	[902598, 903981],
	[711054, 710300],
	[710300, 711054],
]

const _STOCK_PROPS: Array[String] = [
	"national_stockpile",
	"national_equipment_stockpile",
	"country_equipment_stockpiles",
	"country_civilian_goods",
	"_unit_equipment_stock",
	"_family_units_produced",
	"_equipment_flows",
	"priority_reinforcement_units",
	"last_daily_harvest_report",
	"equipment_production_reliability",
	"province_resource_dev",
	"country_training_policy",
]

var _failures := 0
var _boot: GDScript
var _war: GDScript
var _cap: GDScript
var _end: GDScript
var _stock_snap: Dictionary = {}
var _peace_snap: Dictionary = {}
var _manager_snaps: Dictionary = {}
var _preview_pairs: Array = []


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessRngDriftTwin1Test: ", msg)


func _run() -> void:
	var mode := OS.get_environment("RNG_TWIN_MODE").strip_edges().to_lower()
	if mode.is_empty():
		mode = "control"
	var days := 30
	var env_days := OS.get_environment("RNG_TWIN_DAYS").strip_edges()
	if not env_days.is_empty() and env_days.is_valid_int():
		days = maxi(int(env_days), 1)
	var seed_v := 1
	var env_seed := OS.get_environment("RNG_TWIN_SEED").strip_edges()
	if not env_seed.is_empty() and env_seed.is_valid_int():
		seed_v = int(env_seed)
	var k_pairs := 12
	var env_k := OS.get_environment("RNG_TWIN_K").strip_edges()
	if not env_k.is_empty() and env_k.is_valid_int():
		k_pairs = maxi(int(env_k), 1)
	_boot = load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	_cap = load("res://scripts/core/CapitulationDomain.gd") as GDScript
	_end = load("res://scripts/core/CampaignEndDomain.gd") as GDScript
	_capture_stock(get_root().get_node_or_null("ProductionManager"))
	_capture_managers()
	print(
		"HeadlessRngDriftTwin1Test: mode=%s seed=%d days=%d k=%d"
		% [mode, seed_v, days, k_pairs]
	)
	if mode == "seeds":
		await _run_seeds(days)
	elif mode == "preview":
		await _run_twin(mode, seed_v, days, k_pairs, true)
	elif mode == "control":
		await _run_twin(mode, seed_v, days, k_pairs, false)
	else:
		_fail("unknown mode %s" % mode)
		_finish(mode, seed_v, days, "NONE", "NONE", "NONE", 0.0, 0.0, false)
		return
	quit(0 if _failures == 0 else 1)


func _run_seeds(days: int) -> void:
	var rows: Array = []
	for seed_v in [1, 2, 3]:
		var row: Dictionary = await _run_one(int(seed_v), days, false, 0, int(seed_v))
		rows.append(row)
		print(
			"RNG_TWIN_SEED seed=%d ctrl_md5=%s battles=%d changes=%d"
			% [int(seed_v), str(row.get("ctrl_md5", "")), int(row.get("battles", 0)), int(row.get("changes", 0))]
		)
	var first := str((rows[0] as Dictionary).get("ctrl_md5", ""))
	var differed := false
	for i in range(1, rows.size()):
		if str((rows[i] as Dictionary).get("ctrl_md5", "")) != first:
			differed = true
	print("RNG_TWIN_SEEDS_DIFFER=%s" % ("yes" if differed else "no"))
	print("HeadlessRngDriftTwin1Test: RESULT=PASS")
	print("RNG_TWIN_RESULT=PASS")


func _run_twin(mode: String, seed_v: int, days: int, k_pairs: int, extra_preview: bool) -> void:
	# Default run_seed 0 (live F5). Extra preview draws then stay on the global
	# stream that can_assault_province uses; a daily reseed would wipe them.
	# RNG_TWIN_RUN_SEED overrides. seeds mode still passes run_seed=seed_v.
	var run_seed_v := 0
	var env_rs := OS.get_environment("RNG_TWIN_RUN_SEED").strip_edges()
	if not env_rs.is_empty() and env_rs.is_valid_int():
		run_seed_v = int(env_rs)
	var run_a: Dictionary = await _run_one(seed_v, days, false, k_pairs, run_seed_v)
	var hashes_a: Array = run_a.get("day_hashes", []) as Array
	var sections_a: Array = run_a.get("day_sections", []) as Array
	var run_b: Dictionary = await _run_one(seed_v, days, extra_preview, k_pairs, run_seed_v)
	var hashes_b: Array = run_b.get("day_hashes", []) as Array
	var sections_b: Array = run_b.get("day_sections", []) as Array
	var first_day := "NONE"
	var first_section := "NONE"
	var first_path := "NONE"
	var n := mini(hashes_a.size(), hashes_b.size())
	for i in range(n):
		var ha: Dictionary = hashes_a[i]
		var hb: Dictionary = hashes_b[i]
		var keys: Array = []
		for k in ha.keys():
			if k not in keys:
				keys.append(k)
		for k2 in hb.keys():
			if k2 not in keys:
				keys.append(k2)
		keys.sort()
		for sec_v in keys:
			var sec := str(sec_v)
			if str(ha.get(sec, "")) != str(hb.get(sec, "")):
				first_day = str(i + 1)
				first_section = sec
				var sa: Dictionary = sections_a[i] if i < sections_a.size() else {}
				var sb: Dictionary = sections_b[i] if i < sections_b.size() else {}
				var diff := _Hash.first_diff(sa.get(sec, null), sb.get(sec, null), sec + ".")
				first_path = _token(diff) if not diff.is_empty() else "hash_only"
				print(
					"HeadlessRngDriftTwin1Test: FIRST_DIV day=%s section=%s first_diff=%s"
					% [first_day, first_section, first_path]
				)
				break
		if first_day != "NONE":
			break
	var loop_ms := (float(run_a.get("loop_ms", 0.0)) + float(run_b.get("loop_ms", 0.0))) * 0.5
	var hash_ms := (float(run_a.get("hash_ms", 0.0)) + float(run_b.get("hash_ms", 0.0))) * 0.5
	var days_f := float(maxi(days, 1))
	var ok := first_day == "NONE" and _failures == 0
	if first_day != "NONE" and extra_preview:
		_fail("preview diverged day=%s section=%s" % [first_day, first_section])
	elif first_day != "NONE":
		_fail("control diverged day=%s section=%s" % [first_day, first_section])
	ok = first_day == "NONE" and _failures == 0
	_finish(
		mode,
		seed_v,
		days,
		first_day,
		first_section,
		first_path,
		loop_ms / days_f,
		hash_ms / days_f,
		ok
	)


func _finish(
	mode: String,
	seed_v: int,
	days: int,
	first_day: String,
	first_section: String,
	first_path: String,
	ms_per_day: float,
	hash_ms_per_day: float,
	ok: bool
) -> void:
	print(
		"RNG_TWIN mode=%s seed=%d days=%d first_div_day=%s first_div_section=%s first_diff=%s ms_per_day=%.1f hash_ms_per_day=%.1f"
		% [mode, seed_v, days, first_day, first_section, first_path, ms_per_day, hash_ms_per_day]
	)
	print("HeadlessRngDriftTwin1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("RNG_TWIN_RESULT=", "PASS" if ok else "FAIL")
	print("HeadlessRngDriftTwin1Test: RESULT=", "PASS" if ok else "FAIL")


func _run_one(seed_v: int, days: int, extra_preview: bool, k_pairs: int, run_seed_v: int) -> Dictionary:
	var mm := get_root().get_node_or_null("MapManager")
	var sm := get_root().get_node_or_null("SupplyManager")
	var tm := get_root().get_node_or_null("TimeManager")
	var lm := get_root().get_node_or_null("LeaderManager")
	var bm := get_root().get_node_or_null("BattleManager")
	var pm := get_root().get_node_or_null("ProductionManager")
	var fm := get_root().get_node_or_null("FactoryManager")
	var sl := get_root().get_node_or_null("SaveLoadManager")
	var empty := {
		"ctrl_md5": "",
		"battles": 0,
		"changes": 0,
		"day_hashes": [],
		"day_sections": [],
		"loop_ms": 0.0,
		"hash_ms": 0.0,
	}
	if mm == null or tm == null or lm == null or sl == null or _boot == null or _war == null or _cap == null:
		_fail("autoloads missing")
		return empty
	for _drain in 4:
		await process_frame
	seed(1)
	tm.run_seed = 0
	_restore_stock(pm)
	_restore_managers()
	_wipe_sim_state(bm, pm, fm, lm, tm)
	if bm != null:
		bm.set("include_player_in_ai_land_battles", false)
	if not _boot.boot(mm, sm, "USA"):
		_fail("boot failed seed=%d" % seed_v)
		return empty
	_cap.apply_economy_factories_to_map()
	if _script_has(_boot, "boot_ai_production"):
		_boot.call("boot_ai_production", "USA")
	_war.reset_for_test()
	_cap.reset_for_test()
	if _end != null:
		_end.call("reset_for_test")
	if _war.has_method("clear_rule_overrides"):
		_war.call("clear_rule_overrides")
	if bm != null and bm.has_method("reset_ai_war1_for_test"):
		bm.call("reset_ai_war1_for_test")
	_clear_battle_residue(bm, tm)
	if lm.has_method("seed_1936_start_garrisons"):
		lm.call("seed_1936_start_garrisons", true)
	tm.run_seed = run_seed_v
	_cap.ensure_snapshot()
	var dec: Dictionary = _war.declare_war("GER", "POL", "rng_drift_c1")
	if not bool(dec.get("ok", false)):
		_fail("declare %s" % JSON.stringify(dec))
		return empty
	_preview_pairs = _collect_pairs(mm, k_pairs)
	print(
		"HeadlessRngDriftTwin1Test: boot seed=%d run_seed=%d extra_preview=%s pairs=%d"
		% [seed_v, run_seed_v, str(extra_preview).to_lower(), _preview_pairs.size()]
	)
	var start_ctrl := _controller_map(mm)
	var seen: Dictionary = {}
	var changes := 0
	var prev := start_ctrl.duplicate()
	var day_hashes: Array = []
	var day_sections: Array = []
	var loop_ms := 0.0
	var hash_ms := 0.0
	var t_loop0 := Time.get_ticks_msec()
	var preview_calls := 0
	for _d in range(days):
		if extra_preview:
			preview_calls += _call_previews(mm)
		tm.call("advance_live_f5_equivalent_days", 1)
		await process_frame
		await process_frame
		var t_h0 := Time.get_ticks_msec()
		var blob: Dictionary = sl.call("_gather_save_data")
		var hashes: Dictionary = _Hash.section_hashes(blob)
		day_hashes.append(hashes)
		day_sections.append(_strip_volatile(blob))
		hash_ms += float(Time.get_ticks_msec() - t_h0)
		var now := _controller_map(mm)
		for pid in now.keys():
			if str(prev.get(pid, "")) != str(now[pid]):
				changes += 1
		prev = now
		if bm != null and bm.has_method("get_open_land_battles"):
			for raw in bm.call("get_open_land_battles"):
				if typeof(raw) != TYPE_DICTIONARY:
					continue
				var battle: Dictionary = raw
				seen[_battle_key(battle)] = true
	loop_ms = float(Time.get_ticks_msec() - t_loop0)
	print(
		"HeadlessRngDriftTwin1Test: done seed=%d extra_preview=%s preview_calls=%d ctrl_md5=%s loop_ms=%.0f hash_ms=%.0f"
		% [seed_v, str(extra_preview).to_lower(), preview_calls, _ctrl_md5(prev), loop_ms, hash_ms]
	)
	return {
		"ctrl_md5": _ctrl_md5(prev),
		"battles": seen.size(),
		"changes": changes,
		"day_hashes": day_hashes,
		"day_sections": day_sections,
		"loop_ms": loop_ms,
		"hash_ms": hash_ms,
	}


func _preview_script() -> GDScript:
	# Load by path. Naming ProvinceInsight in this -s script turns the global
	# class into a raw GDScript and BattleManager.can_assault_province then
	# cannot call get_battle_preview.
	return load("res://scripts/map/ProvinceInsight.gd") as GDScript


func _call_previews(mm: Node) -> int:
	var pi := _preview_script()
	if pi == null:
		print("HeadlessRngDriftTwin1Test: preview script missing")
		return 0
	var n := 0
	for raw in _preview_pairs:
		if typeof(raw) != TYPE_ARRAY or (raw as Array).size() < 2:
			continue
		var a_id := int((raw as Array)[0])
		var b_id := int((raw as Array)[1])
		var a: Variant = mm.call("get_province", a_id) if mm.has_method("get_province") else null
		var b: Variant = mm.call("get_province", b_id) if mm.has_method("get_province") else null
		if a == null or b == null:
			continue
		pi.call("get_battle_preview", a, b)
		n += 1
	return n


func _collect_pairs(mm: Node, k_pairs: int) -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	for raw in _KNOWN_PAIRS:
		if out.size() >= k_pairs:
			break
		var a_id := int(raw[0])
		var b_id := int(raw[1])
		var key := "%d>%d" % [a_id, b_id]
		if seen.has(key):
			continue
		if not _land_pair_ok(mm, a_id, b_id):
			continue
		seen[key] = true
		out.append([a_id, b_id])
	if not mm.has_method("get_all_provinces"):
		return out
	var provs: Dictionary = mm.call("get_all_provinces")
	var pids: Array = []
	for k in provs.keys():
		var p: Object = provs[k]
		if p == null or bool(p.get("is_sea")):
			continue
		pids.append(int(k))
	pids.sort()
	for pid_v in pids:
		if out.size() >= k_pairs:
			break
		var pid := int(pid_v)
		var nbrs: Array = []
		if mm.has_method("get_adjacent_provinces"):
			nbrs = mm.call("get_adjacent_provinces", pid, true)
		var n_sorted: Array = []
		for n in nbrs:
			n_sorted.append(int(n))
		n_sorted.sort()
		for nid_v in n_sorted:
			if out.size() >= k_pairs:
				break
			var nid := int(nid_v)
			if nid <= pid:
				continue
			var key2 := "%d>%d" % [pid, nid]
			if seen.has(key2):
				continue
			if not _land_pair_ok(mm, pid, nid):
				continue
			seen[key2] = true
			out.append([pid, nid])
	return out


func _land_pair_ok(mm: Node, a_id: int, b_id: int) -> bool:
	if not mm.has_method("get_province"):
		return false
	var a: Object = mm.call("get_province", a_id)
	var b: Object = mm.call("get_province", b_id)
	if a == null or b == null:
		return false
	if bool(a.get("is_sea")) or bool(b.get("is_sea")):
		return false
	if not mm.has_method("get_adjacent_provinces"):
		return true
	var nbrs: Array = mm.call("get_adjacent_provinces", a_id, true)
	for n in nbrs:
		if int(n) == b_id:
			return true
	return false


func _token(s: String) -> String:
	var t := s.strip_edges()
	while t.find("  ") >= 0:
		t = t.replace("  ", " ")
	return t.replace(" ", "_")


## Same volatiles SaveStateHash._strip drops, so first_diff matches section_hashes.
func _strip_volatile(data: Dictionary) -> Dictionary:
	var d: Dictionary = data.duplicate(true)
	d.erase("map_ui")
	d.erase("province_editor")
	if d.get("metadata") is Dictionary:
		var meta: Dictionary = d["metadata"]
		for k in ["timestamp", "timestamp_unix", "last_played", "play_time_seconds", "wall_time"]:
			meta.erase(k)
		d["metadata"] = meta
	if d.get("time") is Dictionary:
		var time_block: Dictionary = d["time"]
		time_block.erase("paused")
		d["time"] = time_block
	_strip_timing(d)
	return d


func _strip_timing(v: Variant) -> void:
	if v is Dictionary:
		var d: Dictionary = v
		d.erase("ms")
		d.erase("total_ms")
		for child in d.values():
			_strip_timing(child)
	elif v is Array:
		for item in v:
			_strip_timing(item)


func _wipe_sim_state(bm: Node, pm: Node, fm: Node, lm: Node, tm: Node) -> void:
	_wipe_supply_leftover()
	_wipe_march_orders()
	if pm != null and pm.has_method("get_line_ids") and pm.has_method("remove_line"):
		for lid_v in pm.get_line_ids():
			pm.remove_line(str(lid_v))
	if fm != null:
		if "factories" in fm and fm.factories is Dictionary:
			(fm.factories as Dictionary).clear()
		if "province_to_factories" in fm and fm.province_to_factories is Dictionary:
			(fm.province_to_factories as Dictionary).clear()
	if lm != null:
		if lm.has_method("clear_all_formations"):
			lm.call("clear_all_formations")
		elif "formations" in lm and lm.formations is Dictionary:
			(lm.formations as Dictionary).clear()
		if "_garrisons_1936_seeded" in lm:
			lm._garrisons_1936_seeded = false
	if bm != null:
		if "_open_land_battles" in bm:
			bm._open_land_battles = []
		if "_pending_light_captures" in bm:
			bm._pending_light_captures = []
		if "_empty_hex_siege" in bm and bm._empty_hex_siege is Dictionary:
			(bm._empty_hex_siege as Dictionary).clear()
		if bm.has_method("reset_ai_war1_for_test"):
			bm.call("reset_ai_war1_for_test")
	if tm != null:
		if "_pending_sim_events" in tm:
			tm._pending_sim_events.clear()
		tm._live_f5_equiv_clock = false
		tm.paused = false
	var idm := get_root().get_node_or_null("InfrastructureDevelopmentManager")
	if idm != null and "active_projects" in idm and idm.active_projects is Dictionary:
		(idm.active_projects as Dictionary).clear()


func _wipe_supply_leftover() -> void:
	var sm := get_root().get_node_or_null("SupplyManager")
	if sm == null:
		return
	if "division_deployments" in sm and sm.division_deployments is Dictionary:
		(sm.division_deployments as Dictionary).clear()
	if sm.has_method("clear_force_registry"):
		sm.call("clear_force_registry")
	elif "force_registry" in sm and sm.force_registry != null and sm.force_registry.has_method("clear"):
		sm.force_registry.clear()
	if "attrition_ledger" in sm and sm.attrition_ledger != null and sm.attrition_ledger.has_method("clear"):
		sm.attrition_ledger.clear()


func _march_script() -> GDScript:
	return load("res://scripts/formations/FormationMovement.gd") as GDScript


func _wipe_march_orders() -> void:
	var scr := _march_script()
	if scr != null and scr.has_method("apply_save_data"):
		scr.call("apply_save_data", {})


func _clear_battle_residue(bm: Node, tm: Node) -> void:
	if bm != null:
		if "_open_land_battles" in bm:
			bm._open_land_battles = []
		if "_next_land_battle_seq" in bm:
			bm._next_land_battle_seq = 1
		if "_last_land_aar" in bm and bm._last_land_aar is Dictionary:
			(bm._last_land_aar as Dictionary).clear()
		if "_capture_flush_armed" in bm:
			bm._capture_flush_armed = false
		if "_pending_light_captures" in bm:
			bm._pending_light_captures = []
		if "_empty_hex_siege" in bm and bm._empty_hex_siege is Dictionary:
			(bm._empty_hex_siege as Dictionary).clear()
	if tm != null:
		if "_pending_sim_events" in tm:
			tm._pending_sim_events.clear()
		tm._live_f5_equiv_clock = false
		tm.paused = false


func _controller_map(mm: Node) -> Dictionary:
	var ctrl := {}
	var provs: Dictionary = mm.call("get_all_provinces")
	for k in provs.keys():
		var p: Object = provs[k]
		if p == null or bool(p.get("is_sea")):
			continue
		ctrl[int(k)] = str(p.get("controller_tag")).strip_edges().to_upper()
	return ctrl


func _ctrl_md5(ctrl: Dictionary) -> String:
	var keys: Array = ctrl.keys()
	keys.sort()
	var parts := PackedStringArray()
	for pid in keys:
		parts.append("%d=%s" % [int(pid), str(ctrl[pid])])
	return "\n".join(parts).md5_text()


func _battle_key(battle: Dictionary) -> String:
	var bid := str(battle.get("id", "")).strip_edges()
	if not bid.is_empty():
		return bid
	return "%s|%d|%d|%s" % [
		str(battle.get("att_tag", "")),
		int(battle.get("from_id", -1)),
		int(battle.get("to_id", -1)),
		str(battle.get("att_fid", "")),
	]


func _capture_managers() -> void:
	var gd := get_root().get_node_or_null("GameData")
	if gd != null and "peace_state" in gd and gd.peace_state is Dictionary:
		_peace_snap = (gd.peace_state as Dictionary).duplicate(true)
	_manager_snaps.clear()
	for name in [
		"GameData",
		"TechnologyManager",
		"WeatherManager",
		"TradeManager",
		"RelationsManager",
		"NationalSpiritManager",
		"DesignManager",
		"NationalModifierManager",
	]:
		var node := get_root().get_node_or_null(str(name))
		if node == null:
			continue
		var blob: Variant = {}
		if node.has_method("get_save_data"):
			blob = node.call("get_save_data")
		elif node.has_method("get_save_state"):
			blob = node.call("get_save_state")
		elif "country_modifiers" in node and node.country_modifiers is Dictionary:
			blob = {
				"country_modifiers": (node.country_modifiers as Dictionary).duplicate(true),
				"effect_seq": int(node._effect_seq) if "_effect_seq" in node else 0,
			}
		if blob is Dictionary:
			_manager_snaps[str(name)] = (blob as Dictionary).duplicate(true)


func _restore_managers() -> void:
	var gd := get_root().get_node_or_null("GameData")
	if gd != null and not _peace_snap.is_empty() and "peace_state" in gd:
		gd.peace_state = _peace_snap.duplicate(true)
	for name_v in _manager_snaps.keys():
		var name := str(name_v)
		var node := get_root().get_node_or_null(name)
		if node == null:
			continue
		var blob: Dictionary = (_manager_snaps[name] as Dictionary).duplicate(true)
		if node.has_method("clear_for_load"):
			node.call("clear_for_load")
		if node.has_method("apply_save_data"):
			node.call("apply_save_data", blob)
		elif node.has_method("apply_save_state"):
			node.call("apply_save_state", blob)
		elif "country_modifiers" in node:
			node.country_modifiers = blob.get("country_modifiers", {})
			if "_effect_seq" in node:
				node._effect_seq = int(blob.get("effect_seq", 0))


func _capture_stock(pm: Node) -> void:
	_stock_snap.clear()
	if pm == null:
		return
	for prop in _STOCK_PROPS:
		if prop in pm and pm.get(prop) is Dictionary:
			_stock_snap[prop] = (pm.get(prop) as Dictionary).duplicate(true)
	if "_resource_plants_seeded" in pm:
		_stock_snap["_resource_plants_seeded"] = bool(pm._resource_plants_seeded)
	if "_equipment_flow_seq" in pm:
		_stock_snap["_equipment_flow_seq"] = int(pm._equipment_flow_seq)


func _restore_stock(pm: Node) -> void:
	if pm == null:
		return
	for prop_v in _stock_snap.keys():
		var prop := str(prop_v)
		if prop == "_resource_plants_seeded":
			pm._resource_plants_seeded = bool(_stock_snap[prop])
			continue
		if prop == "_equipment_flow_seq":
			pm._equipment_flow_seq = int(_stock_snap[prop])
			continue
		if prop in pm and _stock_snap[prop] is Dictionary:
			pm.set(prop, (_stock_snap[prop] as Dictionary).duplicate(true))


func _script_has(scr: GDScript, method_name: String) -> bool:
	for m in scr.get_script_method_list():
		if typeof(m) == TYPE_DICTIONARY and str((m as Dictionary).get("name", "")) == method_name:
			return true
	return false
