extends SceneTree

## SIM-10 diagnostic soak harness for main 87acba63.
## Untracked local harness — never committed.
## Modes (EOA_SIM_MODE):
##   old_sync     - synchronous advance_live_f5_equivalent_days(1), no process_frame yield (matches SIM-9)
##   flush_frames - advance_live_f5_equivalent_days(1) + 2x await process_frame per day (matches live F5 _process())
##   living_clock - advance_living_playtest_days(1) (sync light capture)

var _boot: GDScript
var _war: GDScript
var _cap: GDScript
var _end: GDScript


func _init() -> void:
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	call_deferred("_run")


func _run() -> void:
	var wall0 := Time.get_ticks_msec()
	var mode := OS.get_environment("EOA_SIM_MODE").strip_edges()
	if mode.is_empty():
		mode = "old_sync"
	var max_days := int(OS.get_environment("EOA_SIM_DAYS").strip_edges())
	if max_days <= 0:
		max_days = 400
	var seed_label := OS.get_environment("EOA_SIM_SEED").strip_edges()
	if seed_label.is_empty():
		seed_label = "20fe9063"
	var apply_seed := OS.get_environment("EOA_SIM_APPLY_SEED").strip_edges() == "1"
	if apply_seed:
		seed(int(seed_label.hash()))

	var mm := get_root().get_node_or_null("MapManager")
	var sm := get_root().get_node_or_null("SupplyManager")
	var bm := get_root().get_node_or_null("BattleManager")
	var tm := get_root().get_node_or_null("TimeManager")
	var lm := get_root().get_node_or_null("LeaderManager")
	var gd := get_root().get_node_or_null("GameData")
	var pm := get_root().get_node_or_null("ProductionManager")
	var fm := get_root().get_node_or_null("FactoryManager")
	_boot = load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	_war = load("res://scripts/core/WarStateDomain.gd") as GDScript
	_cap = load("res://scripts/core/CapitulationDomain.gd") as GDScript
	_end = load("res://scripts/core/CampaignEndDomain.gd") as GDScript

	if mm == null or tm == null or bm == null or _boot == null or _war == null:
		print("SIM10_ERR missing autoloads")
		quit(1)
		return

	# Clean reset + SIM-9 identical board boot
	if lm != null and "formations" in lm and lm.formations is Dictionary:
		(lm.formations as Dictionary).clear()
	if bm != null:
		bm.set("include_player_in_ai_land_battles", false)
		if "_open_land_battles" in bm:
			bm._open_land_battles = []
		if bm.has_method("reset_ai_war1_for_test"):
			bm.call("reset_ai_war1_for_test")
		if "_pending_light_captures" in bm:
			bm._pending_light_captures.clear()

	if not _boot.boot(mm, sm, "USA"):
		print("SIM10_ERR boot failed")
		quit(1)
		return
	_boot.set_observer("USA")
	var real_supply := OS.get_environment("EOA_SIM_REAL_SUPPLY").strip_edges() != "0"
	var skip_sf_prod := OS.get_environment("EOA_SIM_SKIP_STALLFIX_PROD").strip_edges() == "1"
	var boot_supply_res: Dictionary = {}
	if real_supply:
		boot_supply_res = _boot.boot_real_game_supply("")
	_cap.apply_economy_factories_to_map()
	_war.reset_for_test()
	_cap.reset_for_test()
	_end.call("reset_for_test")
	_war.clear_rule_overrides()

	# Spawn scenario formations (same rules as SIM-9 / ScenarioLoader)
	var majors := ["GER", "FRA", "ENG", "USA", "SOV", "ITA", "JAP"]
	var provs: Dictionary = mm.call("get_all_provinces")
	var by_owner: Dictionary = {}
	var land_n := 0
	var sea_n := 0
	for pid_k in provs.keys():
		var p = provs[pid_k]
		if p == null:
			continue
		if bool(p.is_sea):
			sea_n += 1
			continue
		land_n += 1
		var ot := str(p.owner_tag).strip_edges().to_upper()
		if ot.is_empty():
			continue
		if not by_owner.has(ot):
			by_owner[ot] = []
		(by_owner[ot] as Array).append(int(p.id))

	var spawner_scr: GDScript = load("res://scripts/formations/FormationSpawner.gd") as GDScript
	var spawner: Node = spawner_scr.new() as Node
	var owner_tags: Array = by_owner.keys()
	owner_tags.sort()
	var spawned_total := 0
	for tag_v in owner_tags:
		var tag := str(tag_v)
		var owned_arr: Array = by_owner[tag]
		owned_arr.sort()
		var owned_typed: Array[int] = []
		for pid_i in owned_arr:
			owned_typed.append(int(pid_i))
		var border_ids: Array = []
		for pid_i in owned_typed:
			var nbrs: Array = mm.call("get_adjacent_provinces", pid_i, true)
			for nid_v in nbrs:
				var np = mm.call("get_province", int(nid_v))
				if np != null and not bool(np.is_sea):
					var notag := str(np.owner_tag).strip_edges().to_upper()
					if not notag.is_empty() and notag != tag:
						border_ids.append(pid_i)
						break
		var cap_id := int(owned_typed[0]) if not owned_typed.is_empty() else 0
		var cnt := 8 if majors.has(tag) else 4
		spawner.spawn_test_formations_for_country(tag, cnt, cap_id, owned_typed, [], border_ids)
		spawned_total += cnt
	spawner.free()

	var garr_stats: Dictionary = {}
	if lm != null and lm.has_method("seed_1936_start_garrisons"):
		garr_stats = lm.call("seed_1936_start_garrisons", true)
	if skip_sf_prod and pm != null and "_stall_fix_toe_done" in pm:
		for tag_v2 in owner_tags:
			pm._stall_fix_toe_done[str(tag_v2)] = true

	# Track battle_resolved signal for ground-truth battle outcomes
	var battle_outcomes := {"attacker": 0, "defender": 0, "draw": 0, "other": 0, "deferred_true": 0, "deferred_false": 0}
	var battle_samples: Array = []
	if bm.has_signal("battle_resolved"):
		bm.battle_resolved.connect(func(res: Dictionary):
			var w := str(res.get("winner", "other")).to_lower()
			if battle_outcomes.has(w):
				battle_outcomes[w] = int(battle_outcomes[w]) + 1
			else:
				battle_outcomes["other"] = int(battle_outcomes["other"]) + 1
			if bool(res.get("deferred_capture", false)):
				battle_outcomes["deferred_true"] = int(battle_outcomes["deferred_true"]) + 1
			else:
				battle_outcomes["deferred_false"] = int(battle_outcomes["deferred_false"]) + 1
			if battle_samples.size() < 12:
				battle_samples.append({
					"day": int(tm.total_days_elapsed),
					"att": str(res.get("att_tag", res.get("attacker_tag", ""))),
					"def": str(res.get("def_tag", res.get("defender_tag", ""))),
					"to_id": int(res.get("to_id", res.get("province_id", -1))),
					"winner": w,
					"deferred": bool(res.get("deferred_capture", false)),
					"days": int(res.get("days_elapsed", 0)),
				})
		)

	# Initial controller & owner snapshots
	var prev_ctrl: Dictionary = _snap_ctrl(mm)
	var prev_owner: Dictionary = _snap_owner(mm)
	var init_ctrl: Dictionary = prev_ctrl.duplicate()

	var total_ctrl_flips := 0
	var total_owner_flips := 0
	var active_war_days := 0
	var cur_stall_days := 0
	var longest_stall_days := 0
	var peak_pending_captures := 0
	var first_flip_day := -1
	var flips_from_d338: int = 0
	var flip_samples: Array = []
	var rej_d340: Dictionary = {}
	var rej_d400: Dictionary = {}
	var war_last_flip: Dictionary = {}

	var wars_seen: Dictionary = {}
	var wars_ended: Array = []
	var prev_war_keys: Dictionary = {}
	var meas_prev_eq: Dictionary = {}
	var meas_pocket_refill := 0
	var meas_pocket_unit_days := 0
	var meas_connected_refill := 0
	var meas_prev_kind: Dictionary = {}
	var meas_prev_str: Dictionary = {}
	var meas_prev_stock: Dictionary = {}
	var meas_prev_prod_total: Dictionary = {}
	var meas_pocket_refill_strict := 0
	var meas_pocket_refill_transition := 0
	var meas_pocket_traces: Array = []
	var meas_rule_viol := {
		"rule1_eq_strict": 0,
		"rule1_str_strict": 0,
		"rule1_eq_same_day_transition": 0,
		"rule2_in_combat_str_excess": 0,
		"rule2_in_combat_eq_excess": 0,
		"rule3_free_str_on_zero_stock": 0,
		"rule3_free_eq_on_zero_stock": 0,
	}
	var meas_stock_pos_days: Dictionary = {}
	var meas_stock_pos_war_days: Dictionary = {}
	var meas_stock_war_days_total: Dictionary = {}
	var meas_line_match_snaps: Array = []
	var meas_rear_idle_d338: Dictionary = {}
	var meas_rear_idle_d550: Dictionary = {}
	var scenario_tags := ["GER", "FRA", "ENG", "USA", "SOV", "ITA", "JAP", "POL", "CHI"]
	var meas_rule3_by_tag: Dictionary = {}
	for st_tag in scenario_tags:
		meas_stock_pos_days[st_tag] = 0
		meas_stock_pos_war_days[st_tag] = 0
		meas_stock_war_days_total[st_tag] = 0
	_seed_prev_state(lm, pm, bm, meas_prev_eq, meas_prev_kind, meas_prev_str, meas_prev_stock, scenario_tags)

	print("SIM10_START mode=%s days=%d seed=%s apply_seed=%s land=%d sea=%d spawned=%d garr_placed=%d" % [
		mode, max_days, seed_label, str(apply_seed), land_n, sea_n, spawned_total, int(garr_stats.get("placed", 0))
	])

	for d in range(1, max_days + 1):
		if mode == "living_clock":
			tm.call("advance_living_playtest_days", 1)
		else:
			tm.call("advance_live_f5_equivalent_days", 1)
			if mode == "flush_frames":
				await process_frame
				await process_frame

		var pend_n := 0
		if "_pending_light_captures" in bm and bm._pending_light_captures is Array:
			pend_n = (bm._pending_light_captures as Array).size()
		if pend_n > peak_pending_captures:
			peak_pending_captures = pend_n

		# Check active wars
		var cur_wars: Dictionary = _get_active_wars(gd)
		for wk in cur_wars.keys():
			if not prev_war_keys.has(wk):
				var row: Dictionary = cur_wars[wk]
				wars_seen[wk] = {"a": str(row.get("a", "")), "b": str(row.get("b", "")), "start_day": d}
				print("SIM10_WAR_START day=%d pair=%s" % [d, str(wk)])
		for wk in prev_war_keys.keys():
			if not cur_wars.has(wk):
				var reason := _infer_peace_reason(gd, str(wk), str(prev_war_keys[wk].get("a", "")), str(prev_war_keys[wk].get("b", "")))
				wars_ended.append({"pair": str(wk), "end_day": d, "reason": reason})
				print("SIM10_WAR_END day=%d pair=%s reason=%s" % [d, str(wk), reason])
		prev_war_keys = cur_wars.duplicate(true)

		# Check daily controller & owner flips
		var day_ctrl_flips := 0
		var day_owner_flips := 0
		for pid_k in provs.keys():
			var p = provs[pid_k]
			if p == null or bool(p.is_sea):
				continue
			var pid := int(p.id)
			var c_now := str(p.controller_tag).strip_edges().to_upper()
			if c_now.is_empty():
				c_now = str(p.owner_tag).strip_edges().to_upper()
			var o_now := str(p.owner_tag).strip_edges().to_upper()
			if str(prev_ctrl.get(pid, "")) != c_now:
				day_ctrl_flips += 1
				if flip_samples.size() < 15:
					flip_samples.append({"day": d, "pid": pid, "from": str(prev_ctrl.get(pid, "")), "to": c_now})
				prev_ctrl[pid] = c_now
			if str(prev_owner.get(pid, "")) != o_now:
				day_owner_flips += 1
				prev_owner[pid] = o_now

		total_ctrl_flips += day_ctrl_flips
		total_owner_flips += day_owner_flips
		if d >= 338:
			flips_from_d338 += day_ctrl_flips
		if day_ctrl_flips > 0 and first_flip_day < 0:
			first_flip_day = d

		if d == 340 and bm.has_method("ai_reject_counters"):
			rej_d340 = bm.call("ai_reject_counters", false)
		if d == 400 and bm.has_method("ai_reject_counters"):
			rej_d400 = bm.call("ai_reject_counters", false)
		var snap_supply := d == 1 or d == 200 or d == 338 or d == 450 or d == max_days or d % 50 == 0
		var warring_tags := _warring_tags_set(cur_wars)
		var supply_day: Dictionary = _meas_supply_v2(
			d, lm, pm, bm, snap_supply, meas_prev_eq, meas_prev_kind, meas_prev_str,
			meas_prev_stock, meas_prev_prod_total, meas_pocket_traces, meas_rule_viol,
			meas_stock_pos_days, meas_stock_pos_war_days, meas_stock_war_days_total,
			scenario_tags, warring_tags, meas_rule3_by_tag
		)
		meas_pocket_refill += int(supply_day.get("pocket_refill", 0))
		meas_pocket_refill_strict += int(supply_day.get("pocket_refill_strict", 0))
		meas_pocket_refill_transition += int(supply_day.get("pocket_refill_transition", 0))
		meas_pocket_unit_days += int(supply_day.get("pocket_days", 0))
		meas_connected_refill += int(supply_day.get("connected_refill", 0))
		if d == 1 or d == 200 or d == 338 or d == 450 or d == max_days:
			meas_line_match_snaps.append(_meas_line_toe_match(d, lm, pm))
		if d == 338:
			meas_rear_idle_d338 = _meas_rear_idle(mm, lm, cur_wars)
		if d == max_days:
			meas_rear_idle_d550 = _meas_rear_idle(mm, lm, cur_wars)
		if not cur_wars.is_empty():
			active_war_days += 1
			if day_ctrl_flips > 0:
				cur_stall_days = 0
			else:
				cur_stall_days += 1
				if cur_stall_days > longest_stall_days:
					longest_stall_days = cur_stall_days

	# End-of-run checks
	var land_on_water := _count_land_on_water(lm, mm)
	var end_pending := 0
	if "_pending_light_captures" in bm and bm._pending_light_captures is Array:
		end_pending = (bm._pending_light_captures as Array).size()
	var end_wars: Dictionary = _get_active_wars(gd)
	var white_peace_n := 0
	var capit_n := 0
	for we in wars_ended:
		var r := str((we as Dictionary).get("reason", ""))
		if r == "stalemate":
			white_peace_n += 1
		elif r == "capitulation":
			capit_n += 1
	var net_diff_ctrl := 0
	var ctrl_gained: Dictionary = {}
	var ctrl_lost: Dictionary = {}
	for pid_k in init_ctrl.keys():
		var was := str(init_ctrl[pid_k])
		var now := str(prev_ctrl.get(pid_k, ""))
		if was == now:
			continue
		net_diff_ctrl += 1
		ctrl_gained[now] = int(ctrl_gained.get(now, 0)) + 1
		ctrl_lost[was] = int(ctrl_lost.get(was, 0)) + 1
	var ctrl_md5 := _dict_md5(prev_ctrl)
	var owner_md5 := _dict_md5(prev_owner)
	var bm_rej: Dictionary = bm.call("ai_reject_counters", false) if bm.has_method("ai_reject_counters") else {}
	var war_rej: Dictionary = _war.call("ai_reject_counters", false) if _war.has_method("ai_reject_counters") else {}
	var flips_per_wk := float(total_ctrl_flips) / (float(max_days) / 7.0)
	var flips_per_war_wk := float(total_ctrl_flips) / maxf(float(active_war_days) / 7.0, 0.0001) if active_war_days > 0 else 0.0
	var wall_ms := Time.get_ticks_msec() - wall0

	var summary := {
		"mode": mode,
		"days": max_days,
		"seed": seed_label,
		"apply_seed": apply_seed,
		"wall_ms": wall_ms,
		"total_ctrl_flips": total_ctrl_flips,
		"total_owner_flips": total_owner_flips,
		"net_diff_ctrl": net_diff_ctrl,
		"ctrl_gained": ctrl_gained,
		"ctrl_lost": ctrl_lost,
		"flips_from_d338": flips_from_d338,
		"first_flip_day": first_flip_day,
		"flips_per_wk": snapped(flips_per_wk, 0.001),
		"flips_per_war_wk": snapped(flips_per_war_wk, 0.001),
		"active_war_days": active_war_days,
		"longest_stall_days": longest_stall_days,
		"wars_started": wars_seen.size(),
		"wars_ended": wars_ended.size(),
		"wars_open_end": end_wars.size(),
		"white_peace_n": white_peace_n,
		"capitulation_n": capit_n,
		"battle_outcomes": battle_outcomes,
		"peak_pending_captures": peak_pending_captures,
		"end_pending_captures": end_pending,
		"land_on_water": land_on_water,
		"ctrl_md5": ctrl_md5,
		"owner_md5": owner_md5,
		"bm_rejects": bm_rej,
		"war_rejects": war_rej,
		"battle_samples": battle_samples,
		"flip_samples": flip_samples,
		"bm_rejects_d340": rej_d340,
		"bm_rejects_d400": rej_d400,
		"wars_ended_list": wars_ended,
		"pocket_refill": meas_pocket_refill,
		"pocket_unit_days": meas_pocket_unit_days,
		"connected_refill": meas_connected_refill,
		"stall_fix_stats": pm.stall_fix_stats if pm != null and "stall_fix_stats" in pm else {},
		"stall_fix_meas": bm.call("stall_fix_meas") if bm.has_method("stall_fix_meas") else {},
		"real_supply": real_supply,
		"skip_sf_prod": skip_sf_prod,
		"pocket_refill_strict": meas_pocket_refill_strict,
		"pocket_refill_transition": meas_pocket_refill_transition,
		"pocket_traces": meas_pocket_traces,
		"rule_violations": meas_rule_viol,
		"rule3_by_tag": meas_rule3_by_tag,
		"stock_pos_days": meas_stock_pos_days,
		"stock_pos_war_days": meas_stock_pos_war_days,
		"stock_war_days_total": meas_stock_war_days_total,
		"line_match_snaps": meas_line_match_snaps,
		"rear_idle_d338": meas_rear_idle_d338,
		"rear_idle_d550": meas_rear_idle_d550,
	}
	print("SIM10_SUMMARY " + JSON.stringify(summary))
	quit(0)


func _snap_ctrl(mm: Node) -> Dictionary:
	var out: Dictionary = {}
	var provs: Dictionary = mm.call("get_all_provinces")
	for k in provs.keys():
		var p = provs[k]
		if p == null or bool(p.is_sea):
			continue
		var c := str(p.controller_tag).strip_edges().to_upper()
		if c.is_empty():
			c = str(p.owner_tag).strip_edges().to_upper()
		out[int(p.id)] = c
	return out


func _snap_owner(mm: Node) -> Dictionary:
	var out: Dictionary = {}
	var provs: Dictionary = mm.call("get_all_provinces")
	for k in provs.keys():
		var p = provs[k]
		if p == null or bool(p.is_sea):
			continue
		out[int(p.id)] = str(p.owner_tag).strip_edges().to_upper()
	return out


func _dict_md5(d: Dictionary) -> String:
	var keys: Array = d.keys()
	keys.sort()
	var parts: PackedStringArray = []
	for k in keys:
		parts.append("%d=%s" % [int(k), str(d[k])])
	return (",".join(parts)).md5_text()


func _get_active_wars(gd: Node) -> Dictionary:
	if gd == null:
		return {}
	var cw: Variant = gd.peace_state.get("campaign_wars", {})
	if not (cw is Dictionary):
		return {}
	var wars: Variant = (cw as Dictionary).get("wars", {})
	return (wars as Dictionary).duplicate(true) if wars is Dictionary else {}


func _infer_peace_reason(gd: Node, pair_key: String, a: String, b: String) -> String:
	if _cap != null and (_cap.is_capitulated(a) or _cap.is_capitulated(b)):
		return "capitulation"
	if gd != null:
		var cw: Variant = gd.peace_state.get("campaign_wars", {})
		if cw is Dictionary:
			var truces: Variant = (cw as Dictionary).get("truces", {})
			if truces is Dictionary and (truces as Dictionary).has(pair_key):
				var tr: Variant = (truces as Dictionary)[pair_key]
				if tr is Dictionary and not str((tr as Dictionary).get("reason", "")).is_empty():
					return str((tr as Dictionary).get("reason", ""))
	return "stalemate"


func _meas_supply(day: int, lm: Node, pm: Node, bm: Node, snap: bool, prev_eq: Dictionary) -> Dictionary:
	var out := {"pocket_refill": 0, "pocket_days": 0, "connected_refill": 0}
	if lm == null or pm == null or not (lm.formations is Dictionary):
		return out
	var by: Dictionary = {}
	for fid_v in (lm.formations as Dictionary).keys():
		var f = (lm.formations as Dictionary)[fid_v]
		if f == null:
			continue
		var ft := str(f.formation_type) if "formation_type" in f else ""
		if ft != "division" and ft != "garrison":
			continue
		var tag := str(f.country_tag).strip_edges().to_upper() if "country_tag" in f else ""
		if tag.is_empty():
			continue
		var fid := str(f.formation_id) if "formation_id" in f else str(fid_v)
		var pid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		var kind := "unknown"
		if bm != null and bm.has_method("_land_side_supply_state") and pid > 0:
			var st: Variant = bm.call("_land_side_supply_state", tag, pid)
			if st is Dictionary:
				kind = str((st as Dictionary).get("kind", "unknown"))
		var have: Dictionary = {}
		if pm.has_method("get_unit_equipment_stock"):
			var raw: Variant = pm.call("get_unit_equipment_stock", fid)
			if raw is Dictionary:
				have = raw
		var sum := 0
		for eq_k in have.keys():
			sum += int(have[eq_k])
		var prev := int(prev_eq.get(fid, sum))
		var delta := sum - prev
		prev_eq[fid] = sum
		if kind == "pocket" or kind == "encircled":
			out["pocket_days"] = int(out["pocket_days"]) + 1
			if delta > 0:
				out["pocket_refill"] = int(out["pocket_refill"]) + delta
		elif delta > 0:
			out["connected_refill"] = int(out["connected_refill"]) + delta
		if not snap:
			continue
		var acc: Dictionary = by.get(tag, {"n": 0, "str": 0.0, "fill": 0.0, "unit_eq": 0, "sup": {}})
		acc["n"] = int(acc["n"]) + 1
		acc["str"] = float(acc["str"]) + (float(f.strength) if "strength" in f else 1.0)
		var fill := 1.0
		if pm.has_method("unit_toe_fill_ratio"):
			fill = float(pm.call("unit_toe_fill_ratio", fid))
		acc["fill"] = float(acc["fill"]) + fill
		acc["unit_eq"] = int(acc["unit_eq"]) + sum
		var sh: Dictionary = acc["sup"]
		sh[kind] = int(sh.get(kind, 0)) + 1
		acc["sup"] = sh
		by[tag] = acc
	if not snap:
		return out
	var rows: Array = []
	for tag_v in by.keys():
		var tag_s := str(tag_v)
		var acc2: Dictionary = by[tag_s]
		var n := maxi(1, int(acc2["n"]))
		var stock := 0
		if pm.has_method("get_country_equipment_stockpile"):
			var pile: Variant = pm.call("get_country_equipment_stockpile", tag_s)
			if pile is Dictionary:
				for ek in (pile as Dictionary).keys():
					stock += int((pile as Dictionary)[ek])
		rows.append({
			"tag": tag_s,
			"n": int(acc2["n"]),
			"str": snapped(float(acc2["str"]) / float(n), 0.001),
			"fill": snapped(float(acc2["fill"]) / float(n), 0.001),
			"unit_eq": int(acc2["unit_eq"]),
			"stock": stock,
			"sup": acc2["sup"],
		})
	print("SIM10_SUPPLY day=%d pocket_refill_day=%d connected_refill_day=%d %s" % [
		day, int(out["pocket_refill"]), int(out["connected_refill"]), JSON.stringify(rows),
	])
	return out


func _count_land_on_water(lm: Node, mm: Node) -> int:
	if lm == null or not ("formations" in lm) or not (lm.formations is Dictionary):
		return 0
	var bad := 0
	for fid in (lm.formations as Dictionary).keys():
		var f = (lm.formations as Dictionary)[fid]
		if f == null:
			continue
		var ft := str(f.formation_type) if "formation_type" in f else ""
		if ft != "division" and ft != "garrison":
			continue
		var pid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		if pid <= 0:
			continue
		var p = mm.call("get_province", pid)
		if p != null and bool(p.is_sea):
			bad += 1
	return bad


func _warring_tags_set(cur_wars: Dictionary) -> Dictionary:
	var s := {}
	for wk in cur_wars.keys():
		var row: Dictionary = cur_wars[wk]
		var a := str(row.get("a", "")).strip_edges().to_upper()
		var b := str(row.get("b", "")).strip_edges().to_upper()
		if not a.is_empty():
			s[a] = true
		if not b.is_empty():
			s[b] = true
	return s


func _tag_toe_stock(pm: Node, tag: String) -> int:
	if pm == null or not pm.has_method("get_country_equipment_stockpile"):
		return 0
	var pile: Variant = pm.call("get_country_equipment_stockpile", tag)
	if not (pile is Dictionary):
		return 0
	var tot := 0
	for ek in (pile as Dictionary).keys():
		var amt := int((pile as Dictionary)[ek])
		if amt <= 0:
			continue
		var cat := str(pm.call("toe_category_for_stockpile_key", str(ek))) if pm.has_method("toe_category_for_stockpile_key") else ""
		if not cat.is_empty() or str(ek) in ["infantry_equipment", "tanks", "support_equipment", "artillery", "anti_tank", "anti_air", "motorized"]:
			tot += amt
	return tot


func _tag_all_stock(pm: Node, tag: String) -> int:
	if pm == null or not pm.has_method("get_country_equipment_stockpile"):
		return 0
	var pile: Variant = pm.call("get_country_equipment_stockpile", tag)
	if not (pile is Dictionary):
		return 0
	var tot := 0
	for ek in (pile as Dictionary).keys():
		tot += int((pile as Dictionary)[ek])
	return tot


func _seed_prev_state(
	lm: Node, pm: Node, bm: Node,
	prev_eq: Dictionary, prev_kind: Dictionary, prev_str: Dictionary,
	prev_stock: Dictionary, scenario_tags: Array
) -> void:
	for t_v in scenario_tags:
		var t := str(t_v)
		prev_stock[t] = _tag_toe_stock(pm, t)
	if lm != null and (lm.formations is Dictionary):
		for fid_seed in (lm.formations as Dictionary).keys():
			var fs = (lm.formations as Dictionary)[fid_seed]
			if fs == null:
				continue
			var ts := str(fs.country_tag).strip_edges().to_upper() if "country_tag" in fs else ""
			if not ts.is_empty() and not prev_stock.has(ts):
				prev_stock[ts] = _tag_toe_stock(pm, ts)
	if lm == null or pm == null or not (lm.formations is Dictionary):
		return
	for fid_v in (lm.formations as Dictionary).keys():
		var f = (lm.formations as Dictionary)[fid_v]
		if f == null:
			continue
		var ft := str(f.formation_type) if "formation_type" in f else ""
		if ft != "division" and ft != "garrison":
			continue
		var fid := str(f.formation_id) if "formation_id" in f else str(fid_v)
		var tag := str(f.country_tag).strip_edges().to_upper() if "country_tag" in f else ""
		var pid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		var kind := "unknown"
		if bm != null and bm.has_method("_land_side_supply_state") and pid > 0:
			var st: Variant = bm.call("_land_side_supply_state", tag, pid)
			if st is Dictionary:
				kind = str((st as Dictionary).get("kind", "unknown"))
		var sum := 0
		if pm.has_method("get_unit_equipment_stock"):
			var raw: Variant = pm.call("get_unit_equipment_stock", fid)
			if raw is Dictionary:
				for eq_k in (raw as Dictionary).keys():
					sum += int((raw as Dictionary)[eq_k])
		prev_eq[fid] = sum
		prev_kind[fid] = kind
		prev_str[fid] = float(f.strength) if "strength" in f else 1.0


func _meas_supply_v2(
	day: int, lm: Node, pm: Node, bm: Node, snap: bool,
	prev_eq: Dictionary, prev_kind: Dictionary, prev_str: Dictionary,
	prev_stock: Dictionary, prev_prod_total: Dictionary,
	pocket_traces: Array, rule_viol: Dictionary,
	stock_pos_days: Dictionary, stock_pos_war_days: Dictionary, stock_war_days_total: Dictionary,
	scenario_tags: Array, warring_tags: Dictionary,
	rule3_by_tag: Dictionary
) -> Dictionary:
	var out := {"pocket_refill": 0, "pocket_refill_strict": 0, "pocket_refill_transition": 0, "pocket_days": 0, "connected_refill": 0}
	if lm == null or pm == null or not (lm.formations is Dictionary):
		return out
	var cur_stock: Dictionary = {}
	var prod_delta: Dictionary = {}
	var sf_prod: Dictionary = {}
	if "stall_fix_stats" in pm and pm.stall_fix_stats is Dictionary:
		var pb: Variant = (pm.stall_fix_stats as Dictionary).get("produced", {})
		if pb is Dictionary:
			sf_prod = pb as Dictionary
	var stock_tags: Array = []
	for t_sc in scenario_tags:
		stock_tags.append(str(t_sc))
	for fid_all in (lm.formations as Dictionary).keys():
		var fa = (lm.formations as Dictionary)[fid_all]
		if fa == null:
			continue
		var ta := str(fa.country_tag).strip_edges().to_upper() if "country_tag" in fa else ""
		if not ta.is_empty() and not stock_tags.has(ta):
			stock_tags.append(ta)
	for t_v in stock_tags:
		var t := str(t_v)
		var st_now := _tag_toe_stock(pm, t)
		cur_stock[t] = st_now
		if scenario_tags.has(t) and st_now > 0:
			stock_pos_days[t] = int(stock_pos_days.get(t, 0)) + 1
		if scenario_tags.has(t) and warring_tags.has(t):
			stock_war_days_total[t] = int(stock_war_days_total.get(t, 0)) + 1
			if st_now > 0:
				stock_pos_war_days[t] = int(stock_pos_war_days.get(t, 0)) + 1
		var p_tot := 0
		if sf_prod.has(t) and sf_prod[t] is Dictionary:
			for pk in (sf_prod[t] as Dictionary).keys():
				p_tot += int((sf_prod[t] as Dictionary)[pk])
		prod_delta[t] = p_tot - int(prev_prod_total.get(t, 0))
		prev_prod_total[t] = p_tot

	var by: Dictionary = {}
	for fid_v in (lm.formations as Dictionary).keys():
		var f = (lm.formations as Dictionary)[fid_v]
		if f == null:
			continue
		var ft := str(f.formation_type) if "formation_type" in f else ""
		if ft != "division" and ft != "garrison":
			continue
		var tag := str(f.country_tag).strip_edges().to_upper() if "country_tag" in f else ""
		if tag.is_empty():
			continue
		var fid := str(f.formation_id) if "formation_id" in f else str(fid_v)
		var pid := int(f.stationed_province_id) if "stationed_province_id" in f else -1
		var kind := "unknown"
		if bm != null and bm.has_method("_land_side_supply_state") and pid > 0:
			var st: Variant = bm.call("_land_side_supply_state", tag, pid)
			if st is Dictionary:
				kind = str((st as Dictionary).get("kind", "unknown"))
		var p_kind := str(prev_kind.get(fid, kind))
		var have: Dictionary = {}
		if pm.has_method("get_unit_equipment_stock"):
			var raw: Variant = pm.call("get_unit_equipment_stock", fid)
			if raw is Dictionary:
				have = raw
		var sum := 0
		for eq_k in have.keys():
			sum += int(have[eq_k])
		var prev := int(prev_eq.get(fid, sum))
		var delta := sum - prev
		var cur_s := float(f.strength) if "strength" in f else 1.0
		var prev_s := float(prev_str.get(fid, cur_s))
		var delta_s := cur_s - prev_s
		var in_c := bool(f.is_in_combat) if "is_in_combat" in f else false

		var is_pocket_now := (kind == "pocket" or kind == "encircled")
		var was_pocket := (p_kind == "pocket" or p_kind == "encircled")
		if is_pocket_now:
			out["pocket_days"] = int(out["pocket_days"]) + 1
			if delta > 0:
				out["pocket_refill"] = int(out["pocket_refill"]) + delta
				if was_pocket:
					out["pocket_refill_strict"] = int(out["pocket_refill_strict"]) + delta
					rule_viol["rule1_eq_strict"] = int(rule_viol["rule1_eq_strict"]) + delta
				else:
					out["pocket_refill_transition"] = int(out["pocket_refill_transition"]) + delta
					rule_viol["rule1_eq_same_day_transition"] = int(rule_viol["rule1_eq_same_day_transition"]) + delta
				if pocket_traces.size() < 15:
					pocket_traces.append({
						"day": day, "fid": fid, "tag": tag, "pid": pid,
						"prev_kind": p_kind, "kind": kind, "delta_eq": delta, "delta_str": snapped(delta_s, 0.001)
					})
			if was_pocket and delta_s > 0.0001:
				rule_viol["rule1_str_strict"] = int(rule_viol["rule1_str_strict"]) + 1
		elif delta > 0:
			out["connected_refill"] = int(out["connected_refill"]) + delta

		if in_c:
			if delta_s > 0.011:
				rule_viol["rule2_in_combat_str_excess"] = int(rule_viol["rule2_in_combat_str_excess"]) + 1
			if delta > 4:
				rule_viol["rule2_in_combat_eq_excess"] = int(rule_viol["rule2_in_combat_eq_excess"]) + 1

		var st_before := int(prev_stock.get(tag, _tag_toe_stock(pm, tag)))
		var st_after := int(cur_stock.get(tag, _tag_toe_stock(pm, tag)))
		var p_d := int(prod_delta.get(tag, 0))
		if st_before == 0 and st_after == 0 and p_d == 0:
			if delta_s > 0.0001:
				rule_viol["rule3_free_str_on_zero_stock"] = int(rule_viol["rule3_free_str_on_zero_stock"]) + 1
				var rs: Dictionary = rule3_by_tag.get(tag, {"str": 0, "eq": 0})
				rs["str"] = int(rs.get("str", 0)) + 1
				rule3_by_tag[tag] = rs
			if delta > 0:
				rule_viol["rule3_free_eq_on_zero_stock"] = int(rule_viol["rule3_free_eq_on_zero_stock"]) + delta
				var re: Dictionary = rule3_by_tag.get(tag, {"str": 0, "eq": 0})
				re["eq"] = int(re.get("eq", 0)) + delta
				rule3_by_tag[tag] = re

		prev_eq[fid] = sum
		prev_kind[fid] = kind
		prev_str[fid] = cur_s

		if not snap:
			continue
		var acc: Dictionary = by.get(tag, {"n": 0, "str": 0.0, "fill": 0.0, "unit_eq": 0, "sup": {}})
		acc["n"] = int(acc["n"]) + 1
		acc["str"] = float(acc["str"]) + cur_s
		var fill := 1.0
		if pm.has_method("unit_toe_fill_ratio"):
			fill = float(pm.call("unit_toe_fill_ratio", fid))
		acc["fill"] = float(acc["fill"]) + fill
		acc["unit_eq"] = int(acc["unit_eq"]) + sum
		var sh: Dictionary = acc["sup"]
		sh[kind] = int(sh.get(kind, 0)) + 1
		acc["sup"] = sh
		by[tag] = acc

	for t_v2 in stock_tags:
		var t2 := str(t_v2)
		prev_stock[t2] = int(cur_stock.get(t2, 0))

	if not snap:
		return out
	var rows: Array = []
	for tag_v in scenario_tags:
		var tag_s := str(tag_v)
		if not by.has(tag_s):
			continue
		var acc2: Dictionary = by[tag_s]
		var n := maxi(1, int(acc2["n"]))
		rows.append({
			"tag": tag_s,
			"n": int(acc2["n"]),
			"str": snapped(float(acc2["str"]) / float(n), 0.001),
			"fill": snapped(float(acc2["fill"]) / float(n), 0.001),
			"unit_eq": int(acc2["unit_eq"]),
			"toe_stock": int(cur_stock.get(tag_s, 0)),
			"all_stock": _tag_all_stock(pm, tag_s),
			"sup": acc2["sup"],
		})
	print("SIM10_SUPPLY day=%d pocket_eod=%d pocket_strict=%d connected=%d %s" % [
		day, int(out["pocket_refill"]), int(out["pocket_refill_strict"]), int(out["connected_refill"]), JSON.stringify(rows),
	])
	return out


func _meas_line_toe_match(day: int, lm: Node, pm: Node) -> Dictionary:
	if pm == null or not ("_lines" in pm):
		return {"day": day, "total": 0, "toe_cat": 0, "toe_gap": 0, "ratio_toe": 0.0, "ratio_gap": 0.0}
	var tag_toe_keys: Dictionary = {}
	var tag_gap_keys: Dictionary = {}
	if lm != null and ("formations" in lm) and lm.formations is Dictionary:
		for fid_v in (lm.formations as Dictionary).keys():
			var f = (lm.formations as Dictionary)[fid_v]
			if f == null:
				continue
			var ft := str(f.formation_type) if "formation_type" in f else ""
			if ft != "division" and ft != "garrison":
				continue
			var tag := str(f.country_tag).strip_edges().to_upper() if "country_tag" in f else ""
			var fid := str(f.formation_id) if "formation_id" in f else str(fid_v)
			var toe: Dictionary = pm.call("get_formation_toe", fid) if pm.has_method("get_formation_toe") else {}
			var have: Dictionary = pm.call("get_unit_equipment_stock", fid) if pm.has_method("get_unit_equipment_stock") else {}
			if not tag_toe_keys.has(tag):
				tag_toe_keys[tag] = {}
				tag_gap_keys[tag] = {}
			for k in toe.keys():
				var need := int(toe[k])
				if need <= 0:
					continue
				(tag_toe_keys[tag] as Dictionary)[str(k)] = true
				if int(have.get(k, 0)) < need:
					(tag_gap_keys[tag] as Dictionary)[str(k)] = true
	var total := 0
	var toe_cat := 0
	var toe_needed := 0
	var toe_gap := 0
	var oob_total := 0
	var oob_toe := 0
	var sf_total := 0
	for lid_v in pm._lines.keys():
		var lid := str(lid_v)
		var line = pm._lines[lid_v]
		if line == null:
			continue
		var owner := ""
		if pm.has_method("_resolve_line_owner_tag"):
			owner = str(pm.call("_resolve_line_owner_tag", line, lid)).strip_edges().to_upper()
		var cat := str(pm.call("toe_category_for_stockpile_key", str(line.design_id))) if pm.has_method("toe_category_for_stockpile_key") else ""
		total += 1
		if lid.begins_with("oob_"):
			oob_total += 1
			if not cat.is_empty():
				oob_toe += 1
		elif lid.begins_with("stallfix_"):
			sf_total += 1
		if not cat.is_empty():
			toe_cat += 1
			if tag_toe_keys.has(owner) and (tag_toe_keys[owner] as Dictionary).has(cat):
				toe_needed += 1
			if tag_gap_keys.has(owner) and (tag_gap_keys[owner] as Dictionary).has(cat):
				toe_gap += 1
	return {
		"day": day, "total": total, "oob_total": oob_total, "oob_toe": oob_toe, "sf_total": sf_total,
		"toe_cat": toe_cat, "toe_needed": toe_needed, "toe_gap": toe_gap,
		"ratio_toe_cat": snapped(float(toe_cat) / float(maxi(1, total)), 0.001),
		"ratio_toe_needed": snapped(float(toe_needed) / float(maxi(1, total)), 0.001),
		"ratio_toe_gap": snapped(float(toe_gap) / float(maxi(1, total)), 0.001),
	}


func _meas_rear_idle(mm: Node, lm: Node, cur_wars: Dictionary) -> Dictionary:
	var enemies_by_tag: Dictionary = {}
	for wk in cur_wars.keys():
		var row: Dictionary = cur_wars[wk]
		var a := str(row.get("a", "")).strip_edges().to_upper()
		var b := str(row.get("b", "")).strip_edges().to_upper()
		if not enemies_by_tag.has(a):
			enemies_by_tag[a] = {}
		if not enemies_by_tag.has(b):
			enemies_by_tag[b] = {}
		(enemies_by_tag[a] as Dictionary)[b] = true
		(enemies_by_tag[b] as Dictionary)[a] = true
	var out: Dictionary = {}
	if lm == null or not (lm.formations is Dictionary):
		return out
	for fid_v in (lm.formations as Dictionary).keys():
		var f = (lm.formations as Dictionary)[fid_v]
		if f == null or str(f.formation_type) != "division":
			continue
		var tag := str(f.country_tag).strip_edges().to_upper()
		if not enemies_by_tag.has(tag):
			continue
		var pid := int(f.stationed_province_id)
		if pid <= 0:
			continue
		var enemies: Dictionary = enemies_by_tag[tag]
		var on_front := false
		var one_hop := false
		var nbrs: Array = mm.call("get_adjacent_provinces", pid, true)
		for n1 in nbrs:
			var p1 = mm.call("get_province", int(n1))
			if p1 == null or bool(p1.is_sea):
				continue
			var c1 := str(p1.controller_tag).strip_edges().to_upper()
			if c1.is_empty():
				c1 = str(p1.owner_tag).strip_edges().to_upper()
			if enemies.has(c1):
				on_front = true
				break
		if not on_front:
			for n1 in nbrs:
				var p1 = mm.call("get_province", int(n1))
				if p1 == null or bool(p1.is_sea):
					continue
				var nbrs2: Array = mm.call("get_adjacent_provinces", int(n1), true)
				for n2 in nbrs2:
					var p2 = mm.call("get_province", int(n2))
					if p2 == null or bool(p2.is_sea):
						continue
					var c2 := str(p2.controller_tag).strip_edges().to_upper()
					if c2.is_empty():
						c2 = str(p2.owner_tag).strip_edges().to_upper()
					if enemies.has(c2):
						one_hop = true
						break
				if one_hop:
					break
		var rec: Dictionary = out.get(tag, {"front": 0, "one_hop": 0, "deep_rear": 0})
		if on_front:
			rec["front"] = int(rec["front"]) + 1
		elif one_hop:
			rec["one_hop"] = int(rec["one_hop"]) + 1
		else:
			rec["deep_rear"] = int(rec["deep_rear"]) + 1
		out[tag] = rec
	return out
