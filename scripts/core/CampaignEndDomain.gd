# scripts/core/CampaignEndDomain.gd
## Victory, defeat, and the 1949 time-limit latch.
## State: GameData.peace_state["campaign_end"].
class_name CampaignEndDomain
extends RefCounted


static func _end() -> Dictionary:
	if typeof(GameData) == TYPE_NIL:
		return {}
	var raw: Variant = GameData.peace_state.get("campaign_end", {})
	if raw is Dictionary:
		return raw
	return {}


static func _store(model: Dictionary) -> void:
	GameData.peace_state["campaign_end"] = model


static func reset_for_test() -> void:
	if typeof(GameData) == TYPE_NIL:
		return
	GameData.peace_state["campaign_end"] = {}


## Autoloads survive Return to Title. A new 1 Jan 1936 Begin must not
## keep the previous campaign's wars, latch, or leader-event hold.
static func reset_session_for_new_game() -> void:
	if typeof(WarStateDomain) != TYPE_NIL:
		WarStateDomain.reset_for_test()
	if typeof(CapitulationDomain) != TYPE_NIL:
		CapitulationDomain.reset_for_test()
	reset_for_test()
	if typeof(CampaignInkEndDomain) != TYPE_NIL:
		CampaignInkEndDomain.reset_for_test()
	if typeof(GameData) != TYPE_NIL:
		GameData.peace_state.erase("pending_continuation")
	var od: GDScript = load("res://scripts/core/OpeningDecisionsDomain.gd") as GDScript
	if od != null and od.has_method("reset_for_new_campaign"):
		od.call("reset_for_new_campaign")
	if typeof(CampaignEndScreen) != TYPE_NIL:
		CampaignEndScreen.dismiss_all()
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null:
		for n in tree.get_nodes_in_group("campaign_ink_end_screen"):
			if n == null or not is_instance_valid(n):
				continue
			if n.has_method("_dismiss_end_screen"):
				n.call("_dismiss_end_screen")
			else:
				n.queue_free()
		for p in tree.get_nodes_in_group("continuation_picker"):
			if p != null and is_instance_valid(p):
				p.queue_free()
		for op in tree.get_nodes_in_group("opening_decisions_panel"):
			if op != null and is_instance_valid(op):
				op.queue_free()
		for bar in tree.get_nodes_in_group("top_info_bar"):
			if bar != null and is_instance_valid(bar) and bar.has_method("refresh_campaign_war_readout"):
				bar.call("refresh_campaign_war_readout")
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("restore_after_campaign_end"):
		LeaderEventUI.restore_after_campaign_end()
	if typeof(TimeManager) != TYPE_NIL:
		if TimeManager.has_method("drop_pending_sim_events_on_campaign_end"):
			TimeManager.drop_pending_sim_events_on_campaign_end()
		if TimeManager.has_method("clear_overlay_clock_locks"):
			TimeManager.clear_overlay_clock_locks()
	# Absolute retake until-days outlive a clock that returns to day 0.
	if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("reset_ai_war1"):
		BattleManager.reset_ai_war1()


static func keep_playing_label(player: String = "") -> String:
	var tag := player.strip_edges().to_upper()
	if tag.is_empty():
		tag = _player()
	var name := tag
	if typeof(WarStateDomain) != TYPE_NIL:
		name = str(WarStateDomain.tag_name(tag)).strip_edges()
	if name.is_empty():
		name = tag if not tag.is_empty() else "Germany"
	return "Continue as %s" % name


static func latched() -> bool:
	return _end().has("outcome")


static func clock_locked() -> bool:
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return false
	var end := _end()
	if not end.has("outcome"):
		return false
	return not bool(end.get("keep_playing", false))


static func set_keep_playing() -> void:
	var end := _end()
	if not end.has("outcome"):
		return
	if not bool(WarStateDomain.rules().get("allow_keep_playing", true)):
		return
	end["keep_playing"] = true
	_store(end)
	if typeof(TimeManager) != TYPE_NIL:
		TimeManager.paused = false


static func view_model() -> Dictionary:
	return _end().duplicate(true)


static func date_string() -> String:
	if typeof(TimeManager) == TYPE_NIL:
		return ""
	return "%04d-%02d-%02d" % [int(TimeManager.current_year), int(TimeManager.current_month), int(TimeManager.current_day)]


## Long form for every end screen ("1 January 1949"). Never a raw ISO date.
static func format_end_date(iso: String = "") -> String:
	var raw := iso.strip_edges()
	if raw.is_empty():
		raw = date_string()
	if typeof(GameDateDisplay) != TYPE_NIL:
		var out := GameDateDisplay.format_iso_date_readable(raw)
		if not out.is_empty():
			return out
	return raw


static func is_observer() -> bool:
	if typeof(WarStateDomain) != TYPE_NIL:
		if bool(WarStateDomain.campaign_observer()):
			return true
	if typeof(SessionPlayers) != TYPE_NIL:
		if bool(SessionPlayers.has_observer_seat()):
			return true
		for s in SessionPlayers.slots:
			if s is Dictionary and str((s as Dictionary).get("control", "")) == SessionPlayers.CONTROL_OBSERVER:
				return true
	return false


static func evaluate_and_latch(day_index: int) -> Dictionary:
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return {}
	if latched():
		return _end()
	var player := _player()
	if is_observer():
		if _time_reached():
			return _latch(_time_model(player, day_index))
		return {}
	var defeat := _defeat_model(player, day_index)
	if not defeat.is_empty():
		return _latch(defeat)
	var victory := _victory_model(player, day_index)
	if not victory.is_empty():
		return _latch(victory)
	if _time_reached():
		return _latch(_time_model(player, day_index))
	return {}


static func latch_defeat(tag: String, day_index: int) -> Dictionary:
	if latched():
		return _end()
	var player := _player()
	if tag.strip_edges().to_upper() != player:
		return {}
	return _latch(_defeat_model(player, day_index))


static func _latch(model: Dictionary) -> Dictionary:
	if model.is_empty():
		return {}
	model["keep_playing"] = false
	_store(model)
	if typeof(TimeManager) != TYPE_NIL:
		if TimeManager.has_method("set_paused"):
			TimeManager.set_paused(true)
		else:
			TimeManager.paused = true
		if TimeManager.has_method("drop_pending_sim_events_on_campaign_end"):
			TimeManager.drop_pending_sim_events_on_campaign_end()
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("hold_for_campaign_end"):
		LeaderEventUI.hold_for_campaign_end()
	if typeof(CampaignEndScreen) != TYPE_NIL:
		CampaignEndScreen.present(model)
	return model


static func _player() -> String:
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		var t := str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
		if not t.is_empty():
			return t
	return "GER"


static func _defeat_model(player: String, day_index: int) -> Dictionary:
	if typeof(CapitulationDomain) == TYPE_NIL or not CapitulationDomain.is_capitulated(player):
		return {}
	var date := date_string()
	var name := WarStateDomain.tag_name(player)
	var reason := "%s capitulated on %s" % [name, format_end_date(date)]
	return _pack("defeat", "defeat", player, day_index, "Defeat", reason, reason)


static func _victory_model(player: String, day_index: int) -> Dictionary:
	var r := WarStateDomain.rules()
	var need := int(r["victory_min_majors_defeated"])
	var count_minors := bool(r["victory_count_minors"])
	if _at_war_with_uncapitulated_major(player):
		return {}
	var beaten := _capitulated_by_side(player, count_minors)
	var majors_beaten := 0
	for tag in beaten:
		if CapitulationDomain.is_scenario_major(str(tag)) or (count_minors and not CapitulationDomain.is_scenario_major(str(tag))):
			if CapitulationDomain.is_scenario_major(str(tag)) or count_minors:
				majors_beaten += 1
	# Count scenario majors always. Count minors only when the override says so.
	var scored := 0
	for tag2 in beaten:
		var t := str(tag2)
		if CapitulationDomain.is_scenario_major(t):
			scored += 1
		elif count_minors:
			scored += 1
	if scored < need:
		return {}
	if beaten.is_empty():
		return {}
	var reason := "Decisive victory. %s." % nation_capitulated_phrase(scored)
	return _pack("victory", "decisive", player, day_index, "Victory", reason, reason)


static func nation_capitulated_phrase(count: int) -> String:
	if count == 1:
		return "1 nation capitulated"
	return "%d nations capitulated" % count


static func _at_war_with_uncapitulated_major(player: String) -> bool:
	for e in WarStateDomain.enemies_of(player):
		var et := str(e)
		if CapitulationDomain.is_scenario_major(et) and not CapitulationDomain.is_capitulated(et):
			return true
	return false


static func _capitulated_by_side(player: String, _count_minors: bool) -> Array:
	var out: Array = []
	if typeof(CapitulationDomain) == TYPE_NIL:
		return out
	var side := {player: true}
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("is_formal_ally_or_guaranteed"):
		var caps: Dictionary = {}
		if typeof(GameData) != TYPE_NIL:
			var raw: Variant = GameData.peace_state.get("campaign_capitulation", {})
			if raw is Dictionary:
				var craw: Variant = (raw as Dictionary).get("capitulated", {})
				if craw is Dictionary:
					caps = craw
		for tag_v in caps.keys():
			var tag := str(tag_v)
			var row_v: Variant = caps[tag_v]
			if not (row_v is Dictionary):
				continue
			var enemies: Variant = (row_v as Dictionary).get("enemies", [])
			if not (enemies is Array):
				continue
			var on_side := false
			for e in enemies:
				var et := str(e).strip_edges().to_upper()
				if et == player or bool(side.get(et, false)):
					on_side = true
				elif RelationsManager.is_formal_ally_or_guaranteed(player, et):
					on_side = true
			if on_side:
				out.append(tag)
	else:
		for tag2 in CapitulationDomain.capitulated_tags():
			out.append(str(tag2))
	out.sort()
	return out


static func time_limit_due() -> bool:
	if typeof(TimeManager) == TYPE_NIL or typeof(WarStateDomain) == TYPE_NIL:
		return false
	if not WarStateDomain.loop_enabled():
		return false
	if int(TimeManager.current_year) < WarStateDomain.end_year():
		return false
	return _time_reached()


static func _time_reached() -> bool:
	var end := str(WarStateDomain.rules().get("end_date", ""))
	if end.is_empty():
		return false
	return date_string() >= end


static func _time_model(player: String, day_index: int) -> Dictionary:
	var ranked := factory_rank()
	var rank := 1
	for i in range(ranked.size()):
		if str(ranked[i]) == player:
			rank = i + 1
			break
	var share := factory_share(player)
	var reason := "Factory share %.1f%%." % (share * 100.0)
	if is_observer():
		var obs := _pack("neutral", "time", player, day_index, "Simulation ended", reason, reason)
		obs["rank"] = rank
		return obs
	if rank == 1:
		var model := _pack("victory", "time", player, day_index, "Victory: Ascendant", reason, reason)
		model["rank"] = rank
		return model
	var model2 := _pack("defeat", "time", player, day_index, "Defeat: Eclipsed (rank %d)" % rank, reason, reason)
	model2["rank"] = rank
	return model2


static func factory_rank() -> Array:
	var shares := _factory_totals()
	var countries: Array = []
	var raw: Variant = WarStateDomain.rules().get("scenario_countries", [])
	if raw is Array:
		for c in raw:
			countries.append(str(c).strip_edges().to_upper())
	var order: Dictionary = {}
	for i in range(countries.size()):
		order[str(countries[i])] = i
	countries.sort_custom(func(a, b):
		var fa := float(shares.get(str(a), 0.0))
		var fb := float(shares.get(str(b), 0.0))
		if not is_equal_approx(fa, fb):
			return fa > fb
		return int(order.get(str(a), 99)) < int(order.get(str(b), 99))
	)
	return countries


static func factory_share(tag: String) -> float:
	var totals := _factory_totals()
	var world := float(totals.get("_world", 0.0))
	if world <= 0.0:
		return 0.0
	return float(totals.get(tag.strip_edges().to_upper(), 0.0)) / world


static func _factory_totals() -> Dictionary:
	var out := {"_world": 0.0}
	if typeof(MapManager) == TYPE_NIL or not ("_provinces" in MapManager):
		return out
	var keys: Array = MapManager._provinces.keys()
	keys.sort()
	for pid_v in keys:
		var p: Province = MapManager._provinces[pid_v]
		if p == null or bool(p.is_sea):
			continue
		var ctrl := str(p.controller_tag).strip_edges().to_upper()
		if ctrl.is_empty():
			ctrl = str(p.owner_tag).strip_edges().to_upper()
		var fac := float(p.factories)
		out["_world"] = float(out["_world"]) + fac
		out[ctrl] = float(out.get(ctrl, 0.0)) + fac
	return out


static func _pack(outcome: String, kind: String, player: String, day_index: int, title: String, reason: String, summary: String) -> Dictionary:
	var stats := _stats(player)
	var keep := bool(WarStateDomain.rules().get("allow_keep_playing", true))
	var keep_reason := ""
	if outcome == "defeat" and int(stats.get("provinces_end", 0)) <= 0:
		keep = false
		keep_reason = "Keep playing is unavailable: no remaining provinces."
	return {
		"outcome": outcome,
		"kind": kind,
		"day": day_index,
		"date": date_string(),
		"player_tag": player,
		"summary": summary,
		"title": title,
		"reason": reason,
		"stats": stats,
		"allow_continuation": bool(WarStateDomain.rules().get("allow_continuation", false)) and outcome == "defeat" and kind == "defeat",
		"allow_keep_playing": keep,
		"keep_playing_reason": keep_reason,
	}


static func _stats(player: String) -> Dictionary:
	var start_n := 0
	var end_n := 0
	var snapshotted := false
	if typeof(GameData) != TYPE_NIL:
		var cap: Variant = GameData.peace_state.get("campaign_capitulation", {})
		if cap is Dictionary:
			snapshotted = bool((cap as Dictionary).get("snapshotted", false))
			var owned: Variant = (cap as Dictionary).get("start_owned", {})
			if owned is Dictionary:
				var row: Variant = (owned as Dictionary).get(player, [])
				if row is Array:
					start_n = row.size()
	if typeof(MapManager) != TYPE_NIL:
		if MapManager.has_method("get_provinces_by_controller"):
			end_n = MapManager.get_provinces_by_controller(player).size()
		elif MapManager.has_method("get_provinces_by_owner"):
			end_n = MapManager.get_provinces_by_owner(player).size()
	# Display baseline: start_owned is only snapshotted on the first war day.
	# A peaceful 1949 timeout never snapshots, so the sheet read "0 → 421".
	# Use the live controlled count when no snapshot exists. Wartime start vs
	# 1936 Begin is backlog (snapshot-at-boot), not this display fix.
	if start_n == 0 and not snapshotted:
		start_n = end_n
	var wars := 0
	if typeof(GameData) != TYPE_NIL:
		var ws: Variant = GameData.peace_state.get("campaign_wars", {})
		if ws is Dictionary:
			var log: Variant = (ws as Dictionary).get("log", [])
			if log is Array:
				for ev in log:
					if ev is Dictionary and str((ev as Dictionary).get("action", "")) == "declare":
						var a := str((ev as Dictionary).get("a", ""))
						var b := str((ev as Dictionary).get("b", ""))
						if a == player or b == player:
							wars += 1
	var beaten: Array = []
	if typeof(CapitulationDomain) != TYPE_NIL:
		beaten = _side_tags(player)
	return {
		"days": int(TimeManager.total_days_elapsed) if typeof(TimeManager) != TYPE_NIL else 0,
		"provinces_start": start_n,
		"provinces_end": end_n,
		"wars_fought": wars,
		"capitulated_by_side": beaten.size(),
		"capitulated_tags": beaten,
		"factory_share": factory_share(player),
	}


static func _side_tags(player: String) -> Array:
	var out: Array = []
	if typeof(GameData) == TYPE_NIL or typeof(CapitulationDomain) == TYPE_NIL:
		return out
	var raw: Variant = GameData.peace_state.get("campaign_capitulation", {})
	if not (raw is Dictionary):
		return out
	var caps: Variant = (raw as Dictionary).get("capitulated", {})
	if not (caps is Dictionary):
		return out
	var keys: Array = (caps as Dictionary).keys()
	keys.sort()
	for k in keys:
		var row_v: Variant = (caps as Dictionary)[k]
		if not (row_v is Dictionary):
			continue
		var enemies: Variant = (row_v as Dictionary).get("enemies", [])
		if not (enemies is Array):
			continue
		for e in enemies:
			var et := str(e).strip_edges().to_upper()
			if et == player:
				out.append(str(k))
				break
			if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("is_formal_ally_or_guaranteed"):
				if RelationsManager.is_formal_ally_or_guaranteed(player, et):
					out.append(str(k))
					break
	return out
