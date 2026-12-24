extends SceneTree

## M1 RC v4 T0-1: live-clock simulation tick (Tech / Agents / Production+Shipyards)
## and AI notice / foreign supply-corridor filter + duplicate war toast.
##
## Drives the real live clock: TimeManager.advance_real_time (TopInfoBar 1 Hz path)
## with the interactive light-sim queue (_live_f5_equiv_clock), flushing queued
## day_emit events across frames like the windowed game.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessLiveClockTickT0Test.gd

const DAYS := 32
const GER_JSON := "res://data/tutorial/first_session_1936.json"
const GER_MD5 := "1435ed36498cb4fb41dcca67043e124a"

var _failures: int = 0
var _tm: Node = null


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessLiveClockTickT0Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessLiveClockTickT0Test: ", msg)


func _auto(n: String) -> Node:
	return root.get_node_or_null(n)


func _run() -> void:
	var t0 := Time.get_ticks_msec()
	var mm := _auto("MapManager")
	var sm := _auto("SupplyManager")
	_tm = _auto("TimeManager")
	var lm := _auto("LeaderManager")
	var boot := load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if mm == null or _tm == null or boot == null:
		_fail("autoloads / boot missing")
		_finish(t0)
		return
	if not bool(boot.call("boot", mm, sm, "ITA")):
		_fail("ITA world boot failed")
		_finish(t0)
		return
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", "ITA")
	if sm != null and "player_tag" in sm:
		sm.set("player_tag", "ITA")
	_pass("ITA 1936 board booted")
	if FileAccess.get_md5(GER_JSON) == GER_MD5:
		_pass("GER guide md5 " + GER_MD5)
	else:
		_fail("GER guide md5 changed: " + FileAccess.get_md5(GER_JSON))

	var tech := _auto("TechnologyManager")
	var agents := _auto("AgentManager")
	var pm := _auto("ProductionManager")

	# --- Tech ---
	var tech_ids: Array[String] = []
	if tech != null:
		for tid in ["steel_industry_1895", "national_revival_initiative"]:
			if bool(tech.call("start_research", "ITA", tid)):
				tech_ids.append(tid)
		if tech_ids.is_empty():
			for tid_v in (tech.get("technology_nodes") as Dictionary).keys():
				if bool(tech.call("start_research", "ITA", str(tid_v))):
					tech_ids.append(str(tid_v))
					break
	if tech_ids.is_empty():
		_fail("could not start any ITA research")
	else:
		_pass("ITA research started: %s" % ", ".join(tech_ids))

	# --- Agents ---
	var mission_agents: Array = []
	if agents != null:
		var roster: Array = agents.call("get_agents_for_country", "ITA")
		while roster.size() < 3 and agents.has_method("recruit_agent"):
			if agents.call("recruit_agent", "ITA") == null:
				break
			roster = agents.call("get_agents_for_country", "ITA")
		var mids: Array = (agents.get("mission_definitions") as Dictionary).keys()
		for a in roster:
			if mission_agents.size() >= 3:
				break
			for mid_v in mids:
				var mid := str(mid_v)
				var mdef: Dictionary = (agents.get("mission_definitions") as Dictionary)[mid_v]
				if bool(mdef.get("allow_self_target", false)):
					continue
				if bool(agents.call("assign_agent_to_mission", str(a.agent_id), mid, "FRA")):
					mission_agents.append(a)
					break
	if mission_agents.is_empty():
		_fail("could not deploy any ITA agent mission (roster=%d)" % (agents.call("get_agents_for_country", "ITA").size() if agents != null else -1))
	else:
		_pass("ITA agent missions deployed: %d" % mission_agents.size())

	# --- Production / shipyards ---
	if boot.has_method("boot_ai_production"):
		boot.call("boot_ai_production", "")
	var prod_lines: Array = _ita_lines(pm, false)
	var yard_lines: Array = _ita_lines(pm, true)
	_pass("ITA production lines=%d shipyard lines=%d" % [prod_lines.size(), yard_lines.size()])
	var prod_before := _lines_metric(pm, prod_lines)
	var yard_before := _lines_metric(pm, yard_lines)
	var stock_before := _stock_total(pm, "ITA")
	var yard_ids := _setup_ita_shipyard(pm)
	var yard_stock_before := _stock_for(pm, "ITA", yard_ids[1]) if yard_ids.size() == 2 else 0.0

	var start_elapsed := int(_tm.get("total_days_elapsed"))

	# Live clock: windowed-equivalent interactive light sim.
	_tm.set("_live_f5_equiv_clock", true)
	_tm.call("set_paused", false)
	_tm.call("set_time_scale", 4.0)
	var ticks := 0
	while int(_tm.get("total_days_elapsed")) - start_elapsed < DAYS and ticks < 4000:
		_tm.call("advance_real_time", 1.0)
		ticks += 1
		await process_frame
	# Let the deferred day_emit queue drain.
	for i in 240:
		await process_frame
		if (_tm.get("_pending_sim_events") as Array).is_empty():
			break
	var advanced := int(_tm.get("total_days_elapsed")) - start_elapsed
	if advanced < 30:
		_fail("live clock advanced only %d days (ticks=%d)" % [advanced, ticks])
	else:
		_pass("live clock advanced %d days via advance_real_time (ticks=%d, date=%s)" % [advanced, ticks, str(_tm.call("get_current_date")) if _tm.has_method("get_current_date") else "?"])

	# Tech progress
	if tech != null and not tech_ids.is_empty():
		var st: Dictionary = tech.call("get_country_state", "ITA")
		var best := 0.0
		for slot_v in st.get("active", []):
			var slot: Dictionary = slot_v
			var tot := maxf(0.001, float(slot.get("total_days", 1.0)))
			best = maxf(best, float(slot.get("progress_days", 0.0)) / tot)
		var completed: Dictionary = st.get("completed", {})
		for tid in tech_ids:
			if completed.has(tid):
				best = 1.0
		if best > 0.0:
			_pass("active tech progress %.1f%% after %d live days" % [best * 100.0, advanced])
		else:
			_fail("active tech still 0%% after %d live days" % advanced)

	# Agent progress
	if not mission_agents.is_empty():
		var worst := 1.0
		for a in mission_agents:
			var prog := float(a.mission_progress)
			if int(a.total_missions_completed) > 0 and not a.is_on_mission():
				prog = 1.0
			worst = minf(worst, prog)
		if worst > 0.0:
			_pass("agent mission progress min %.1f%% after %d live days" % [worst * 100.0, advanced])
		else:
			_fail("an agent mission still 0%% after %d live days" % advanced)

	# Production / shipyards
	var prod_after := _lines_metric(pm, prod_lines)
	var yard_after := _lines_metric(pm, yard_lines)
	var stock_after := _stock_total(pm, "ITA")
	if yard_ids.size() == 2:
		var yl = pm.call("get_line", str(yard_ids[0]))
		print("  AUDIT yard line ", yl, " prog=", yl.production_progress, " retool=", yl.retooling_days_remaining, " tmpl=", yl.current_template_id if yl != null else -1, " factory=", yl.factory_id if yl != null else -1)
		if yl != null and pm.has_method("evaluate_line_resources"):
			print("  AUDIT yard resources ", pm.call("get_line_production_layer", str(yard_ids[0])))
	var yard_stock_after := _stock_for(pm, "ITA", yard_ids[1]) if yard_ids.size() == 2 else 0.0
	var yard_metric_after := _lines_metric(pm, [yard_ids[0]]) if yard_ids.size() == 2 else 0.0
	print("  AUDIT lines prod=%s yard=%s stock %.1f -> %.1f" % [str(prod_lines), str(yard_lines), stock_before, stock_after])
	if stock_after > stock_before or prod_after > prod_before:
		_pass("production advanced on live clock: ITA equipment stockpile %.1f -> %.1f" % [stock_before, stock_after])
	else:
		_fail("production did not advance: ITA stockpile %.1f -> %.1f" % [stock_before, stock_after])
	if yard_ids.size() != 2:
		_fail("could not set up an ITA shipyard line for the audit")
	elif yard_stock_after > yard_stock_before or yard_metric_after > 0.0:
		_pass("shipyard advanced on live clock: %s line progress %.2f (stock %.0f -> %.0f)" % [yard_ids[1], yard_metric_after, yard_stock_before, yard_stock_after])
	else:
		_fail("shipyard did not advance: %s stock %.1f -> %.1f" % [yard_ids[1], yard_stock_before, yard_stock_after])

	_tm.set("_live_f5_equiv_clock", false)
	await _check_notices(mm)
	_finish(t0)


func _ita_lines(pm: Node, naval: bool) -> Array:
	var out: Array = []
	if pm == null:
		return out
	var rules: GDScript = load("res://scripts/production/ProductionNavalRules.gd") as GDScript
	for lid in pm.call("get_line_ids"):
		var line = pm.call("get_line", str(lid))
		if line == null:
			continue
		var owner := ""
		var fm = pm.get("factory_manager")
		if fm != null and int(line.factory_id) != 0:
			var f = fm.get_factory(int(line.factory_id))
			if f != null and "owner_tag" in f:
				owner = str(f.owner_tag).strip_edges().to_upper()
		if owner != "ITA":
			continue
		var is_naval := false
		if rules != null and rules.has_method("is_naval_design"):
			is_naval = bool(rules.call("is_naval_design", str(line.design_id)))
		if is_naval == naval:
			out.append(str(lid))
	return out


func _lines_metric(pm: Node, ids: Array) -> float:
	var total := 0.0
	for lid in ids:
		var line = pm.call("get_line", str(lid))
		if line == null:
			continue
		total += float(line.production_progress) + 1000.0 * float(line.completed_count)
	return total


## Put a 1936 ITA naval design on an ITA port shipyard. Returns [line_id, design_id] or [].
func _setup_ita_shipyard(pm: Node) -> Array:
	if pm == null or pm.get("factory_manager") == null:
		return []
	var fm = pm.get("factory_manager")
	var naval := "ita_frigate_1936"
	var mm := _auto("MapManager")
	var yard := -1
	var facs: Dictionary = fm.factories
	for fid_v in facs.keys():
		var f = facs[fid_v]
		if f != null and str(f.factory_type) == "shipyard" and str(f.owner_tag).strip_edges().to_upper() == "ITA":
			yard = int(fid_v)
			break
	if yard < 0 and fm.has_method("create_factory_for_province"):
		var all: Dictionary = mm.call("get_all_provinces")
		# Headless board load leaves has_port/domain unset; Genova 710870 is an ITA port.
		var genova = mm.call("get_province", 710870)
		if genova != null and str(genova.owner_tag).strip_edges().to_upper() == "ITA":
			genova.has_port = true
			var nf = fm.call("create_factory_for_province", 710870, "ITA", 0, "shipyard")
			if nf != null:
				yard = int(nf.factory_id)
				print("  AUDIT created ITA shipyard %d in Genova 710870" % yard)
	if yard < 0:
		var ita_n := 0
		var port_n := 0
		for pv in (mm.call("get_all_provinces") as Dictionary).values():
			if pv != null and str(pv.owner_tag).to_upper() == "ITA":
				ita_n += 1
				if pv.has_method("resolve_has_port") and bool(pv.resolve_has_port()):
					port_n += 1
		var doms := {}
		for pv2 in (mm.call("get_all_provinces") as Dictionary).values():
			if pv2 != null and str(pv2.owner_tag).to_upper() == "ITA":
				var dk := str(pv2.domain) if "domain" in pv2 else "?"
				doms[dk] = int(doms.get(dk, 0)) + 1
		print("  AUDIT ITA domains ", doms)
		print("  AUDIT no ITA shipyard/port ita_provs=", ita_n, " ports=", port_n, " factories=", facs.size(), " has_create=", fm.has_method("create_factory_for_province"))
		return []
	var lid := "t01_ita_shipyard_audit"
	if not bool(pm.call("bootstrap_line_on_factory", lid, naval, yard)):
		print("  AUDIT bootstrap shipyard line refused")
		return []
	return [lid, naval]


func _stock_for(pm: Node, tag: String, design: String) -> float:
	if pm == null or not ("country_equipment_stockpiles" in pm):
		return 0.0
	var ns: Dictionary = pm.get("country_equipment_stockpiles")
	var row: Variant = ns.get(tag, {})
	if row is Dictionary:
		return float((row as Dictionary).get(design, 0))
	return 0.0


func _stock_total(pm: Node, tag: String) -> float:
	if pm != null and "country_equipment_stockpiles" in pm:
		var cs: Variant = pm.get("country_equipment_stockpiles")
		if cs is Dictionary and (cs as Dictionary).has(tag) and (cs as Dictionary)[tag] is Dictionary:
			var t := 0.0
			for v in ((cs as Dictionary)[tag] as Dictionary).values():
				t += float(v)
			return t
	return 0.0
	
	if pm == null or not ("national_stockpile" in pm):
		return 0.0
	var ns: Variant = pm.get("national_stockpile")
	if not (ns is Dictionary) or not (ns as Dictionary).has(tag):
		return 0.0
	var row: Variant = (ns as Dictionary)[tag]
	var total := 0.0
	if row is Dictionary:
		for v in (row as Dictionary).values():
			if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
				total += float(v)
	return total


func count_visible(ui: Node, message: String) -> int:
	var box: Variant = ui.get("_toast_container")
	if not (box is VBoxContainer) or not is_instance_valid(box):
		return 0
	var n := 0
	for child in (box as VBoxContainer).get_children():
		if child == null or not is_instance_valid(child) or child.is_queued_for_deletion():
			continue
		for lbl in child.find_children("*", "Label", true, false):
			if str((lbl as Label).text).strip_edges() == message.strip_edges():
				n += 1
				break
	return n


func _check_notices(mm: Node) -> void:
	var ui := _auto("LeaderEventUI")
	if ui == null:
		_fail("LeaderEventUI missing")
		return
	ui.set("force_toast_ui", true)
	# The map's SupplyMapLayer sweeps foreign / duplicate notices each frame.
	var sml_boot: GDScript = load("res://scripts/supply/SupplyMapLayer.gd") as GDScript
	var sweeper: Node = sml_boot.new()
	sweeper.name = "T01SupplyMapLayer"
	root.add_child(sweeper)
	var hist_before: int = (ui.get("news_history") as Array).size()
	var foreign: Array[String] = [
		"Infrastructure project complete in Bas-Rhin -> level 5",
		"Infrastructure project complete in Arizona South -> level 4",
		"Supply · Berlin → Baden-Baden",
		"English Channel Zone choke flagged",
	]
	for m in foreign:
		ui.call("show_toast", m, 3.0)
	for i in 3:
		await process_frame
	var leaked := 0
	for m in foreign:
		if count_visible(ui, m) > 0:
			leaked += 1
			_fail("foreign notice surfaced to ITA: " + m)
	var hist: Array = ui.get("news_history")
	for i in range(hist_before, hist.size()):
		var body := str((hist[i] as Dictionary).get("body", ""))
		if body in foreign:
			leaked += 1
			_fail("foreign notice recorded in notification log: " + body)
	if leaked == 0:
		_pass("0 foreign AI construction/supply notices surfaced to ITA")
	# Own notice still shows.
	var own := "Infrastructure project complete in Roma -> level 5"
	var roma = mm.call("get_province", 710963)
	if roma != null:
		own = "Infrastructure project complete in %s -> level 5" % str(roma.name)
	ui.call("show_toast", own, 3.0)
	await process_frame
	if count_visible(ui, own) == 1:
		_pass("player's own infra notice still shown (%s)" % own)
	else:
		_fail("player's own infra notice was hidden (%s)" % own)

	# Foreign supply corridors in the overlay data feed.
	var sml_scr: GDScript = load("res://scripts/supply/SupplyMapLayer.gd") as GDScript
	var plan_scr: GDScript = load("res://scripts/supply/SupplyRoutePlan.gd") as GDScript
	if sml_scr != null and plan_scr != null:
		var layer: Node = sml_scr.new()
		root.add_child(layer)
		var ita_plan = plan_scr.new()
		ita_plan.owner_tag = "ITA"
		var ger_plan = plan_scr.new()
		ger_plan.owner_tag = "GER"
		layer.call("set_routes", [ita_plan, ger_plan])
		var drawn: Array = layer.get("_routes_to_draw")
		var foreign_routes := 0
		for p in drawn:
			if str(p.owner_tag) != "ITA":
				foreign_routes += 1
		if foreign_routes == 0 and drawn.size() == 1:
			_pass("0 foreign supply corridors surfaced to ITA (route feed filtered)")
		else:
			_fail("foreign supply corridors in feed: %d (drawn=%d)" % [foreign_routes, drawn.size()])
		layer.queue_free()

	# Duplicate war toast.
	var war := "War declared on France."
	var confirm: GDScript = load("res://scripts/ui/DeclareWarConfirm.gd") as GDScript
	if confirm != null:
		war = str(confirm.call("result_text", {"ok": true, "called": []}, "FRA"))
	ui.call("show_toast", war, 2.5)
	ui.call("show_toast", war, 2.5)
	for i in 3:
		await process_frame
	var n := count_visible(ui, war)
	if n == 1:
		_pass("only 1 war toast for '%s'" % war)
	else:
		_fail("war toast '%s' visible count=%d (want 1)" % [war, n])


func _finish(t0: int) -> void:
	var sec := float(Time.get_ticks_msec() - t0) / 1000.0
	print("HeadlessLiveClockTickT0Test: seconds=%.1f" % sec)
	print("HeadlessLiveClockTickT0Test: RESULT=%s failures=%d" % ["PASS" if _failures == 0 else "FAIL", _failures])
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if _failures == 0 else 1)
