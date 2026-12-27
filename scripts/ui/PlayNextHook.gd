# scripts/ui/PlayNextHook.gd
## One recommended next beat for the play-strip / map chip.
## War first, then organize-ready, dry fuel, steel shortage, completing
## research/focus. Empty sit-down shows the first-session WarLoop path.
class_name PlayNextHook
extends RefCounted

## settle_peace opens PeaceConferenceWindow.open_living_sheet.
## Annex is apply_from_sheet → apply_peace_conference_settlement_live (not in apply()).

## Last foreign named hex the player clicked (toast / map pick). Never a 3520 scan.
static var last_diplomacy_pid: int = -1


static func recommend(player_tag: String = "") -> Dictionary:
	var tag := _living_player_tag(player_tag)
	var rec: Dictionary = rank_from_snapshot(_gather_facts(tag))
	rec["player_tag"] = tag
	if str(rec.get("source", "")) == "war_goal":
		var wtag := str(rec.get("target_tag", "")).strip_edges().to_upper()
		if wtag.is_empty():
			wtag = _province_owner_tag(int(rec.get("to_id", -1)))
			rec["target_tag"] = wtag
		rec["goal_score"] = score_chip_target(tag, wtag)
		if str(rec.get("goal_name", "")).strip_edges().is_empty():
			rec["goal_name"] = _chip_goal_display_name(wtag)
	return rec


## Same ranker as tools/map_generation/lib/play_next_hook_product.rank_next_beat.
static func rank_from_snapshot(facts: Dictionary = {}) -> Dictionary:
	var f: Dictionary = facts
	if bool(f.get("campaign_over", false)):
		return {
			"ok": true,
			"action": "campaign_over",
			"label": "Campaign over",
			"hint": "The campaign has ended",
			"fid": "",
			"to_id": -1,
			"source": "campaign_end",
		}
	var aar_pid := int(f.get("aar_next_pid", -1))
	if aar_pid > 0:
		var place := str(f.get("aar_place", "")).strip_edges()
		if place.is_empty():
			place = "the next hex"
		return {
			"ok": true,
			"action": "next_hex",
			"label": "Press %s next" % place,
			"hint": str(f.get("aar_line", "Take the next hex")),
			"fid": str(f.get("aar_fid", "")),
			"to_id": aar_pid,
			"source": "aar",
		}
	var eco := str(f.get("aar_economy", "")).strip_edges()
	if not eco.is_empty():
		return {
			"ok": true,
			"action": "unpause",
			"label": eco.trim_suffix("."),
			"hint": str(f.get("aar_line", eco)),
			"fid": str(f.get("aar_fid", "")),
			"to_id": int(f.get("aar_from_id", -1)),
			"source": "aar",
		}
	var hook := str(f.get("battle_hook", ""))
	if not hook.is_empty() or bool(f.get("has_open_battle", false)):
		var action := "unpause"
		var low := hook.to_lower()
		if "arrives tomorrow" in low:
			action = "hold"
		elif "break tomorrow" in low or "one day from breaking" in low:
			action = "press"
		elif "river/fort" in low:
			action = "hold"
		elif bool(f.get("has_open_battle", false)):
			action = "press"
		return {
			"ok": true,
			"action": action,
			"label": _action_label(action),
			"hint": hook if not hook.is_empty() else "Open fight — Press or Hold",
			"fid": str(f.get("battle_fid", "")),
			"to_id": int(f.get("battle_to_id", -1)),
			"source": "land_battle",
		}
	for row in f.get("training", []):
		if typeof(row) != TYPE_DICTIONARY:
			continue
		if float(row.get("days_left", 99.0)) > 1.001:
			continue
		return {
			"ok": true,
			"action": "send_trained",
			"label": "Training ready tomorrow",
			"hint": "Division ready — send to the front",
			"fid": str(row.get("fid", "")),
			"to_id": int(row.get("to_id", -1)),
			"source": "organize",
		}
	var dry: Variant = f.get("dry_fuel", [])
	if typeof(dry) == TYPE_ARRAY and not (dry as Array).is_empty():
		var first: Dictionary = dry[0] if typeof(dry[0]) == TYPE_DICTIONARY else {}
		var fuel_stock := float(f.get("fuel_stock", 0.0)) + float(f.get("oil_stock", 0.0))
		var empty := fuel_stock <= 0.001
		return {
			"ok": true,
			"action": "refuel",
			"label": "Tanks dry" if empty else "Refuel tanks",
			"hint": "Empty fuel stock — take oil or develop a well" if empty else "National fuel can refill",
			"fid": str(first.get("fid", "")),
			"to_id": int(first.get("to_id", -1)),
			"source": "fuel",
		}
	var steel_v := 99.0
	if f.has("steel_stock") and f.get("steel_stock") != null:
		steel_v = float(f.get("steel_stock"))
	if steel_v < 1.0 and bool(f.get("has_vehicle", false)):
		return {
			"ok": true,
			"action": "shortage",
			"label": "Steel short — produce / develop",
			"hint": "TOE lines cannot pay steel",
			"fid": "",
			"to_id": -1,
			"source": "industry",
		}
	if _days_left(f, "research_days_left") <= 1.001:
		var rname := str(f.get("research_name", "")).strip_edges()
		return {
			"ok": true,
			"action": "tech_done",
			"label": "Research completes tomorrow",
			"hint": rname if not rname.is_empty() else "Research completes tomorrow",
			"fid": str(f.get("research_id", "")),
			"to_id": -1,
			"source": "research",
		}
	if _days_left(f, "focus_days_left") <= 1.001:
		var fname := str(f.get("focus_name", "")).strip_edges()
		return {
			"ok": true,
			"action": "focus_done",
			"label": "Focus completes tomorrow",
			"hint": fname if not fname.is_empty() else "Focus completes tomorrow",
			"fid": str(f.get("focus_id", "")),
			"to_id": -1,
			"source": "focus",
		}
	var choke_v: Variant = f.get("fleet_choke", {})
	if choke_v is Dictionary and int((choke_v as Dictionary).get("pid", 0)) > 0:
		var ch: Dictionary = choke_v as Dictionary
		var sentence := str(ch.get("sentence", "")).strip_edges()
		if sentence.is_empty():
			sentence = "Channel off-station · supply bite"
		return {
			"ok": true,
			"action": "choke_flag",
			"label": sentence,
			"hint": sentence,
			"fid": str(ch.get("fid", "")),
			"to_id": int(ch.get("pid", -1)),
			"source": "choke",
			"bite": true,
		}
	var cas_v: Variant = f.get("cas_wing", {})
	if cas_v is Dictionary:
		var cas: Dictionary = cas_v as Dictionary
		var cas_fid := str(cas.get("fid", "")).strip_edges()
		if not cas_fid.is_empty():
			var cas_rid := int(cas.get("region", cas.get("region_id", 100)))
			if cas_rid <= 0:
				cas_rid = 100
			if bool(cas.get("unassign", false)) and bool(cas.get("assigned", false)):
				return {
					"ok": true,
					"action": "unassign_cas",
					"label": "Unassign CAS",
					"hint": "Pull the wing off the land fight",
					"fid": cas_fid,
					"to_id": int(cas.get("region", 0)),
					"source": "cas",
				}
			if not bool(cas.get("assigned", true)) or int(cas.get("region", cas.get("assigned_region_id", 0))) <= 0:
				return {
					"ok": true,
					"action": "assign_cas",
					"label": "Assign CAS to the front",
					"hint": "Assign the wing to the land fight region",
					"fid": cas_fid,
					"to_id": cas_rid,
					"source": "cas",
				}
	var peace_pid := int(f.get("peace_pid", -1))
	if peace_pid > 0:
		return {
			"ok": true,
			"action": "settle_peace",
			"label": "Settle the peace",
			"hint": "Open the peace conference to annex",
			"fid": str(f.get("aar_fid", "")),
			"to_id": peace_pid,
			"source": "peace",
			"winner": str(f.get("peace_winner", "")),
			"loser": str(f.get("peace_loser", "")),
		}
	var occ_v: Variant = f.get("occupation", {})
	if occ_v is Dictionary and int((occ_v as Dictionary).get("pid", 0)) > 0:
		var occ: Dictionary = occ_v as Dictionary
		var resist := float(occ.get("resistance", 0.0))
		var place := str(occ.get("place", "occupied land")).strip_edges()
		if place.is_empty():
			place = "occupied land"
		var occ_line := "Occupied %s · resistance %.0f%%" % [place, resist * 100.0]
		return {
			"ok": true,
			"action": "occupation_unrest",
			"label": occ_line,
			"hint": occ_line,
			"fid": "",
			"to_id": int(occ.get("pid", -1)),
			"source": "occupation",
		}
	var wpid := int(f.get("war_goal_pid", -1))
	if wpid > 0:
		var wtag := str(f.get("war_goal_tag", "")).strip_edges()
		var wname := _nation_display(wtag)
		var player_tag := ""
		if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
			player_tag = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
		var self_goal := typeof(CampaignWarChrome) != TYPE_NIL and CampaignWarChrome.is_self_nation(player_tag, wtag)
		if self_goal:
			pass
		elif bool(f.get("war_focus_at_war", false)):
			var alabel := "At war"
			if not wname.is_empty():
				alabel = "At war with %s" % wname
			return {
				"ok": true,
				"action": "declare",
				"label": alabel,
				"hint": alabel,
				"fid": "",
				"to_id": wpid,
				"source": "war_goal",
				"target_tag": wtag,
				"goal_name": wname,
			}
		elif not bool(f.get("war_justified", false)):
			var jlabel := "Justify the war goal"
			if not wname.is_empty():
				jlabel = "Justify war on %s" % wname
			return {
				"ok": true,
				"action": "justify",
				"label": jlabel,
				"hint": "Justify a claim before declaring war",
				"fid": "",
				"to_id": wpid,
				"source": "war_goal",
				"target_tag": wtag,
				"goal_name": wname,
			}
		elif not bool(f.get("war_declared", false)):
			var dlabel := "Declare war"
			if not wname.is_empty():
				dlabel = "Declare war on %s" % wname
			var dhint := "War goal justified — declare"
			# Campaign justify can be ready (14 days) before the stability
			# justify finishes (30 days). The Declare chip must name the cost.
			if bool(f.get("stability_declare_warn", false)):
				dhint = "Unjustified: −15% stability"
				dlabel = "%s · %s" % [dlabel, dhint]
			return {
				"ok": true,
				"action": "declare",
				"label": dlabel,
				"hint": dhint,
				"fid": "",
				"to_id": wpid,
				"source": "war_goal",
				"target_tag": wtag,
			}
	if bool(f.get("any_open_battle", false)) or bool(f.get("has_open_battle", false)):
		return {
			"ok": true,
			"action": "unpause",
			"label": "Open fight",
			"hint": "A land battle is live — completing bars / fights outrank WarLoop copy",
			"fid": str(f.get("battle_fid", "")),
			"to_id": int(f.get("battle_to_id", -1)),
			"source": "land_battle",
		}
	var vacant := str(f.get("vacant_chief", "")).strip_edges()
	if not vacant.is_empty():
		return {
			"ok": true,
			"action": "assign_chief",
			"label": "Assign %s" % vacant.replace("_", " "),
			"hint": "Vacant national chief — pick a leader",
			"fid": vacant,
			"to_id": -1,
			"source": "cabinet",
		}
	if f.has("research_queued") and not bool(f.get("research_queued", true)):
		return {
			"ok": true,
			"action": "set_research",
			"label": "Set research",
			"hint": "No tech queued — choose a path",
			"fid": "",
			"to_id": -1,
			"source": "cabinet",
		}
	if f.has("agent_roster_n") and int(f.get("agent_roster_n", 0)) <= 0:
		return {
			"ok": true,
			"action": "recruit_agent",
			"label": "Recruit an agent",
			"hint": "Build the team — research / intel / war",
			"fid": "",
			"to_id": -1,
			"source": "cabinet",
		}
	if f.has("agent_on_mission_n") and int(f.get("agent_on_mission_n", 0)) <= 0:
		var send_dip: Dictionary = {}
		var send_dip_v: Variant = f.get("diplomacy", {})
		if send_dip_v is Dictionary:
			send_dip = send_dip_v as Dictionary
		var send_other := str(send_dip.get("other_tag", "")).strip_edges().to_upper()
		var send_pid := int(send_dip.get("pid", -1))
		var send_label := "Send an agent"
		if not send_other.is_empty() and send_pid > 0:
			send_label = "Send an agent to %s" % send_other
		return {
			"ok": true,
			"action": "send_agent",
			"label": send_label,
			"hint": (send_label if send_pid > 0 else "Choose a specialist and a mission"),
			"fid": send_other,
			"to_id": send_pid if send_pid > 0 else -1,
			"source": "cabinet",
			"other_tag": send_other,
		}
	var dip_v: Variant = f.get("diplomacy", {})
	if dip_v is Dictionary and int((dip_v as Dictionary).get("pid", 0)) > 0:
		var dip: Dictionary = dip_v as Dictionary
		var other := str(dip.get("other_tag", "")).strip_edges().to_upper()
		var dpid := int(dip.get("pid", -1))
		var offers := int(dip.get("trade_offers", 0))
		var crs := float(dip.get("crs", 0.0))
		if crs > 0.001 and offers <= 0:
			var trade_line := str(dip.get("sentence", "")).strip_edges()
			if trade_line.is_empty() or trade_line.to_lower().begins_with("influence"):
				trade_line = "Trade with %s" % _nation_display(other)
			return {
				"ok": true,
				"action": "trade",
				"label": trade_line,
				"hint": trade_line,
				"fid": other,
				"to_id": dpid,
				"source": "trade",
				"other_tag": other,
			}
		var sentence := str(dip.get("sentence", "")).strip_edges()
		if sentence.is_empty():
			sentence = "Influence %s" % _nation_display(other)
		return {
			"ok": true,
			"action": "influence",
			"label": sentence,
			"hint": sentence,
			"fid": other,
			"to_id": dpid,
			"source": "diplomacy",
			"other_tag": other,
		}
	return {
		"ok": true,
		"action": "show_war_loop",
		"label": "WarLoop · B Fronts · Ctrl+click",
		"hint": "First-session path: chip · B · G · Ctrl+click assault",
		"fid": "",
		"to_id": -1,
		"source": "first_session",
	}


static func apply(rec: Dictionary = {}) -> Dictionary:
	var r: Dictionary = rec
	if r.is_empty():
		r = recommend(_living_player_tag())
	var action := str(r.get("action", "unpause"))
	var fid := str(r.get("fid", ""))
	if action == "next_hex" and typeof(BattleManager) != TYPE_NIL \
			and BattleManager.has_method("apply_last_land_aar_next"):
		var nx: Dictionary = BattleManager.apply_last_land_aar_next()
		return {
			"ok": bool(nx.get("ok", false)),
			"action": "next_hex",
			"summary": str(nx.get("summary", r.get("hint", "Next hex"))),
		}
	if action in ["press", "hold"] and typeof(BattleManager) != TYPE_NIL \
			and BattleManager.has_method("set_land_battle_stance") and not fid.is_empty():
		var st: Dictionary = BattleManager.set_land_battle_stance(fid, action)
		return {
			"ok": bool(st.get("ok", false)),
			"action": action,
			"summary": str(st.get("next_hook", r.get("hint", action))),
		}
	if action == "refuel" and typeof(ProductionManager) != TYPE_NIL \
			and ProductionManager.has_method("refuel_formation_from_stockpile") and not fid.is_empty():
		var rf: Dictionary = ProductionManager.refuel_formation_from_stockpile(fid, 0.10)
		return {
			"ok": bool(rf.get("ok", false)),
			"action": "refuel",
			"summary": str(r.get("hint", "Refuel")),
		}
	if action == "send_trained" and typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("set_paused"):
		TimeManager.set_paused(false)
		return {"ok": true, "action": "send_trained", "summary": str(r.get("hint", "Training ready"))}
	if action == "shortage":
		return _open_living_surface("production", r)
	if action == "tech_done" or action == "set_research":
		return _open_living_surface("research", r)
	if action == "focus_done":
		return _open_living_surface("focus", r)
	if action == "assign_chief":
		return _open_living_surface("leaders", r)
	if action == "recruit_agent":
		var tag := _living_player_tag(str(r.get("player_tag", "")))
		if typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("recruit_agent"):
			AgentManager.recruit_agent(tag)
		return _open_living_surface("agents", r)
	if action == "send_agent":
		var spid := int(r.get("to_id", -1))
		var stag := _living_player_tag(str(r.get("player_tag", "")))
		var planted: Dictionary = send_agent_to_province(spid, stag)
		var ui: Dictionary = _open_living_surface("agents", r)
		ui["ok"] = bool(planted.get("ok", false))
		ui["action"] = "send_agent"
		ui["summary"] = str(planted.get("sentence", r.get("hint", "Send an agent")))
		ui["agent_id"] = str(planted.get("agent_id", ""))
		ui["to_id"] = int(planted.get("pid", spid))
		ui["other_tag"] = str(planted.get("other_tag", ""))
		ui["on_mission"] = bool(planted.get("on_mission", false))
		return ui
	if action == "trade":
		var tpid := int(r.get("to_id", -1))
		var ttag := _living_player_tag(str(r.get("player_tag", "")))
		var traded: Dictionary = apply_living_trade(tpid, ttag)
		var tui: Dictionary = _open_living_surface("trade", r)
		tui["ok"] = bool(traded.get("ok", false))
		tui["action"] = "trade"
		tui["summary"] = str(traded.get("sentence", r.get("hint", "Trade")))
		tui["offer_id"] = str(traded.get("offer_id", ""))
		tui["to_id"] = int(traded.get("pid", tpid))
		tui["other_tag"] = str(traded.get("other_tag", ""))
		return tui
	if action == "influence":
		var ipid := int(r.get("to_id", -1))
		var itag := _living_player_tag(str(r.get("player_tag", "")))
		var influenced: Dictionary = apply_living_diplomacy(ipid, itag)
		var ui: Dictionary = _open_living_surface("diplomacy", r)
		ui["ok"] = bool(influenced.get("ok", false))
		ui["action"] = "influence"
		ui["summary"] = str(influenced.get("sentence", r.get("hint", "Influence")))
		ui["crs"] = float(influenced.get("crs_after", influenced.get("crs", 0.0)))
		ui["other_tag"] = str(influenced.get("other_tag", ""))
		ui["to_id"] = ipid
		return ui
	if action == "choke_flag":
		var cpid := int(r.get("to_id", 950001))
		var cfid := str(r.get("fid", "")).strip_edges()
		var ctag := _living_player_tag(str(r.get("player_tag", "")))
		if ctag.is_empty():
			ctag = "ENG"
		if cfid.is_empty() and typeof(MapManager) != TYPE_NIL and MapManager.has_method("living_choke_state"):
			var st0: Dictionary = MapManager.living_choke_state(cpid, ctag)
			cfid = str(st0.get("fid", ""))
		if cfid.is_empty() or cpid <= 0 or typeof(LeaderManager) == TYPE_NIL:
			return {"ok": false, "action": "choke_flag", "summary": "No fleet to station"}
		var fleet: Object = LeaderManager.get_formation(cfid) if LeaderManager.has_method("get_formation") else null
		if fleet == null:
			return {"ok": false, "action": "choke_flag", "summary": "Unknown fleet"}
		var hop: Dictionary = {}
		if typeof(FormationMovement) != TYPE_NIL:
			hop = FormationMovement.enqueue_own_sea_hop(cfid, cpid, ctag)
		if "stationed_province_id" in fleet:
			fleet.stationed_province_id = cpid
		return {
			"ok": true,
			"action": "choke_flag",
			"stationed": true,
			"to_id": cpid,
			"fid": cfid,
			"summary": "Fleet stationed on the choke",
			"hop": hop,
		}
	if action == "assign_cas":
		var afid := str(r.get("fid", "")).strip_edges()
		var arid := int(r.get("to_id", 100))
		if arid <= 0:
			arid = 100
		if afid.is_empty() or typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("assign_air_wing_to_region"):
			return {"ok": false, "action": "assign_cas", "summary": "No wing to assign"}
		var assigned: Dictionary = LeaderManager.assign_air_wing_to_region(afid, arid, "CAS")
		return {
			"ok": bool(assigned.get("ok", false)),
			"action": "assign_cas",
			"fid": afid,
			"to_id": arid,
			"region_id": arid,
			"summary": "CAS assigned to region %d" % arid,
		}
	if action == "unassign_cas":
		var ufid := str(r.get("fid", "")).strip_edges()
		if ufid.is_empty() or typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("unassign_air_wing"):
			return {"ok": false, "action": "unassign_cas", "summary": "No wing to unassign"}
		var cleared: Dictionary = LeaderManager.unassign_air_wing(ufid)
		return {
			"ok": bool(cleared.get("ok", false)),
			"action": "unassign_cas",
			"fid": ufid,
			"to_id": 0,
			"region_id": 0,
			"summary": "CAS unassigned",
		}
	if action == "show_war_loop":
		var tree := Engine.get_main_loop() as SceneTree
		var mr: Node = null
		if tree != null:
			mr = tree.get_first_node_in_group("map_renderer")
			if mr == null and tree.current_scene != null:
				mr = tree.current_scene.find_child("MapRenderer", true, false)
		if mr != null and mr.has_method("show_first_session_war_path"):
			var wp: Dictionary = mr.call("show_first_session_war_path")
			return {
				"ok": true,
				"action": "show_war_loop",
				"summary": str(wp.get("toast", r.get("hint", "WarLoop"))),
			}
		return {"ok": true, "action": "show_war_loop", "summary": str(r.get("hint", "WarLoop"))}
	if action == "justify" and typeof(GameData) != TYPE_NIL and GameData.has_method("apply_war_goal_justify"):
		var jpid := int(r.get("to_id", 1))
		var justified: Dictionary = GameData.apply_war_goal_justify(jpid)
		return {
			"ok": bool(justified.get("ok", false)),
			"action": "justify",
			"summary": str(justified.get("summary", r.get("hint", "Justify the war goal"))),
			"target_tag": str(r.get("target_tag", "")),
		}
	if action == "declare":
		var dpid := int(r.get("to_id", 1))
		if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled():
			var declare_owner := _province_owner_tag(dpid)
			if declare_owner.is_empty():
				declare_owner = str(r.get("target_tag", "")).strip_edges().to_upper()
			note_declare_target(declare_owner, dpid)
			var loop_declared: Dictionary = WarStateDomain.player_declare_from_province(dpid)
			if typeof(CampaignWarChrome) != TYPE_NIL:
				CampaignWarChrome.refresh_top_bar_war_readout()
				CampaignWarChrome.refresh_open_buttons()
			refresh_goal_chip()
			var fresh := bool(loop_declared.get("ok", false)) and not bool(loop_declared.get("already", false))
			var summary := str(loop_declared.get("reason", r.get("hint", "Declare war")))
			if fresh and _stability_enabled() and typeof(StabilityJusticeDomain) != TYPE_NIL:
				var note: Dictionary = StabilityJusticeDomain.note_execute(dpid)
				if not bool(note.get("skipped", true)):
					var progress := str(note.get("progress", "")).strip_edges()
					if not progress.is_empty():
						summary = progress
			return {
				"ok": bool(loop_declared.get("ok", false)) or bool(loop_declared.get("already", false)),
				"action": "declare",
				"summary": summary,
			}
		if typeof(GameData) != TYPE_NIL and GameData.has_method("apply_war_goal_execute"):
			var declared: Dictionary = GameData.apply_war_goal_execute(dpid)
			return {
				"ok": bool(declared.get("ok", false)),
				"action": "declare",
				"summary": str(declared.get("summary", r.get("hint", "Declare war"))),
			}
		return {
			"ok": false,
			"action": "declare",
			"summary": str(r.get("hint", "Declare war")),
		}
	if action == "settle_peace":
		var pid := int(r.get("to_id", r.get("province_id", -1)))
		var winner := str(r.get("winner", "")).strip_edges().to_upper()
		var loser := str(r.get("loser", "")).strip_edges().to_upper()
		if winner.is_empty():
			winner = "GER"
		if loser.is_empty():
			loser = "FRA"
		if pid > 0:
			var sheet: Dictionary = PeaceConferenceWindow.open_living_sheet(winner, loser, pid)
			return {
				"ok": bool(sheet.get("ok", false)),
				"action": "settle_peace",
				"sheet": true,
				"opened": true,
				"panel": "peace",
				"unpause_only": false,
				"summary": str(sheet.get("title", "Peace conference opened")),
				"winner": str(sheet.get("winner", winner)),
				"loser": str(sheet.get("loser", loser)),
				"to_id": int(sheet.get("province_id", pid)),
				"province_id": int(sheet.get("province_id", pid)),
				"place": str(sheet.get("place", "")),
			}
	if action == "occupation_unrest":
		_show_occupation_overlay()
		return {
			"ok": true,
			"action": "occupation_unrest",
			"summary": str(r.get("hint", r.get("label", "Occupation unrest"))),
		}
	if action == "unpause" and typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("set_paused"):
		TimeManager.set_paused(false)
		return {"ok": true, "action": "unpause", "summary": str(r.get("hint", "Unpause"))}
	return {"ok": false, "action": action, "summary": "Nothing to apply"}


static func _living_player_tag(player_tag: String = "") -> String:
	var tag := player_tag.strip_edges().to_upper()
	if not tag.is_empty():
		return tag
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		tag = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
		if not tag.is_empty():
			return tag
	return "GER"


## NEXT chip: open the living research / focus / production surface (not unpause-only).
## Headless has no TopInfoBar — still reports the same panel the F5 chip would open.
static func _open_living_surface(kind: String, rec: Dictionary) -> Dictionary:
	var k := kind.strip_edges().to_lower()
	if k == "shortage":
		k = "production"
	if k == "tech_done" or k == "technology" or k == "set_research":
		k = "research"
	if k == "focus_done":
		k = "focus"
	if k == "assign_chief":
		k = "leaders"
	if k == "recruit_agent" or k == "send_agent":
		k = "agents"
	if k == "influence" or k == "diplomacy":
		k = "diplomacy"
	if k == "trade":
		k = "trade"
	var ui_opened := false
	var tree := Engine.get_main_loop() as SceneTree
	var bar: Node = null
	if tree != null:
		bar = tree.get_first_node_in_group("top_info_bar")
	if bar != null and bar.has_method("open_living_surface"):
		var ui: Dictionary = bar.call("open_living_surface", k)
		ui_opened = bool(ui.get("ok", false))
	return {
		"ok": true,
		"action": str(rec.get("action", k)),
		"panel": k,
		"opened": k,
		"surface": k,
		"unpause_only": false,
		"ui_opened": ui_opened,
		"summary": "Open %s" % k,
	}


static func _action_label(action: String) -> String:
	match action:
		"press":
			return "Press the front"
		"hold":
			return "Hold for tomorrow"
		"next_hex":
			return "Press the next hex"
		"send_trained":
			return "Training ready tomorrow"
		"refuel":
			return "Refuel tanks"
		"shortage":
			return "Steel short — produce / develop"
		"tech_done":
			return "Research completes tomorrow"
		"focus_done":
			return "Focus completes tomorrow"
		"choke_flag":
			return "Channel off-station · supply bite"
		"assign_cas":
			return "Assign CAS to the front"
		"unassign_cas":
			return "Unassign CAS"
		"settle_peace":
			return "Settle the peace"
		"occupation_unrest":
			return "Occupation unrest"
		"justify":
			return "Justify the war goal"
		"declare":
			return "Declare war"
		"show_war_loop":
			return "WarLoop · B Fronts · Ctrl+click"
		"assign_chief":
			return "Assign a chief"
		"set_research":
			return "Set research"
		"recruit_agent":
			return "Recruit an agent"
		"send_agent":
			return "Send an agent"
		"influence":
			return "Influence a neighbor"
		"trade":
			return "Trade with a neighbor"
		_:
			return "Unpause a day"


static func _vacant_chief(tag: String) -> String:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_country_position_leader"):
		return ""
	for pos in ["chief_of_army", "chief_of_navy", "chief_of_air_force"]:
		var leader = LeaderManager.get_country_position_leader(tag, pos)
		if leader == null:
			return pos
	return ""


static func _days_left(facts: Dictionary, key: String) -> float:
	if not facts.has(key) or facts.get(key) == null:
		return 99.0
	return float(facts.get(key, 99.0))


static func _gather_facts(player_tag: String) -> Dictionary:
	var tag := player_tag.strip_edges().to_upper()
	if tag.is_empty():
		tag = "GER"
	var facts: Dictionary = {"player_tag": tag}
	if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("peek_last_land_aar"):
		var aar: Dictionary = BattleManager.peek_last_land_aar()
		if not aar.is_empty():
			facts["aar_next_pid"] = int(aar.get("next_pid", -1))
			facts["aar_place"] = str(aar.get("next_place", ""))
			facts["aar_line"] = str(aar.get("line", ""))
			facts["aar_economy"] = str(aar.get("economy", ""))
			facts["aar_fid"] = str(aar.get("fid", ""))
			facts["aar_from_id"] = int(aar.get("from_id", -1))
	if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("get_open_land_battles"):
		var battles: Array = BattleManager.get_open_land_battles()
		for raw in battles:
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			facts["any_open_battle"] = true
			var b: Dictionary = raw
			if str(b.get("att_tag", "")).to_upper() != tag:
				continue
			var hook := str(b.get("next_hook", ""))
			if hook.is_empty() and BattleManager.has_method("land_battle_next_hook"):
				hook = str(BattleManager.land_battle_next_hook(b))
			facts["has_open_battle"] = true
			facts["battle_hook"] = hook
			facts["battle_fid"] = str(b.get("att_fid", ""))
			facts["battle_to_id"] = int(b.get("to_id", -1))
			break
	facts["training"] = _training_rows(tag)
	facts["dry_fuel"] = _dry_fuel_rows(tag)
	if ProductionManager != null:
		var raw = ProductionManager.get("national_stockpile")
		if raw is Dictionary:
			var st: Dictionary = raw
			facts["steel_stock"] = float(st.get("steel", 99.0))
			facts["fuel_stock"] = float(st.get("fuel", 0.0))
			facts["oil_stock"] = float(st.get("oil", 0.0))
	facts["has_vehicle"] = _has_vehicle(tag)
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("is_paused"):
		facts["paused"] = bool(TimeManager.is_paused())
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_method("completing_snapshot"):
		var snap: Dictionary = TechnologyManager.completing_snapshot(tag)
		facts["research_days_left"] = float(snap.get("research_days_left", 99.0))
		facts["research_id"] = str(snap.get("tech_id", ""))
		facts["research_name"] = str(snap.get("name", ""))
		facts["focus_days_left"] = float(snap.get("focus_days_left", 99.0))
	if typeof(GameData) != TYPE_NIL and GameData.has_method("get_focus_content_state"):
		var foc: Dictionary = GameData.get_focus_content_state(tag)
		if foc.has("days_left") or foc.has("days_remaining"):
			facts["focus_days_left"] = float(foc.get("days_left", foc.get("days_remaining", 99.0)))
			facts["focus_id"] = str(foc.get("focus_id", ""))
			facts["focus_name"] = str(foc.get("focus_id", ""))
	if typeof(ResourceHarvestCalculator) != TYPE_NIL:
		var dleft := float(ResourceHarvestCalculator.develop_days_remaining())
		if dleft >= 0.0:
			facts["develop_days_left"] = dleft
	facts["fleet_choke"] = _fleet_choke_row(tag)
	facts["cas_wing"] = _cas_row(tag)
	if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("peek_last_land_aar"):
		var peace_aar: Dictionary = BattleManager.peek_last_land_aar()
		if not peace_aar.is_empty():
			facts["peace_pid"] = int(peace_aar.get("peace_pid", -1))
			facts["peace_winner"] = str(peace_aar.get("peace_winner", tag))
			facts["peace_loser"] = str(peace_aar.get("peace_loser", ""))
	facts["occupation"] = _occupation_row(tag)
	facts["diplomacy"] = _diplomacy_row(tag)
	var wg: Dictionary = _war_goal_row(tag)
	facts["war_goal_pid"] = int(wg.get("pid", -1))
	facts["war_justified"] = bool(wg.get("justified", false))
	facts["war_declared"] = bool(wg.get("declared", false))
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled():
		var player := tag
		if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
			var pt := str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
			if not pt.is_empty():
				player = pt
		if tag == player:
			facts["war_declared"] = not WarStateDomain.enemies_of(tag).is_empty()
			# Flag on: a started stability justify pins the NEXT target to that
			# country. A fresh suggest must not relabel Japan as France.
			var pinned := _stability_war_goal_pin()
			if not pinned.is_empty():
				facts["war_justified"] = bool(pinned.get("ready", false))
				var ppid := int(pinned.get("pid", -1))
				if ppid > 0:
					facts["war_goal_pid"] = ppid
					facts["war_goal_tag"] = str(pinned.get("tag", ""))
				if bool(pinned.get("warn", false)):
					facts["stability_declare_warn"] = true
			else:
				# The claim the player started (guide or inspector) outranks
				# LandBattleAi.PREFERRED_FOES. suggest_player_target stays the
				# fallback when nothing is being justified and no claim just
				# became a war. Read-only: WarStateDomain is not written here.
				var focus: Dictionary = _sync_chip_war_focus(tag)
				var ftag := str(focus.get("tag", "")).strip_edges().to_upper()
				if not ftag.is_empty():
					facts["war_goal_tag"] = ftag
					var fpid := int(focus.get("pid", -1))
					if fpid > 0:
						facts["war_goal_pid"] = fpid
					else:
						facts["war_goal_pid"] = -1
					facts["war_justified"] = bool(focus.get("ready", false))
					facts["war_focus_at_war"] = bool(focus.get("at_war", false))
					if bool(facts.get("war_justified", false)) and _stability_declare_warn_needed():
						facts["stability_declare_warn"] = true
				else:
					facts["war_justified"] = WarStateDomain.player_justify_is_ready()
					var suggested: Dictionary = WarStateDomain.suggest_player_target()
					var spid := int(suggested.get("pid", -1))
					if spid > 0:
						facts["war_goal_pid"] = spid
						facts["war_goal_tag"] = str(suggested.get("tag", ""))
					if bool(facts.get("war_justified", false)) and _stability_declare_warn_needed():
						facts["stability_declare_warn"] = true
			if typeof(CampaignEndDomain) != TYPE_NIL and CampaignEndDomain.latched():
				facts["campaign_over"] = true
	facts["vacant_chief"] = _vacant_chief(tag)
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_method("completing_snapshot"):
		var queued := str(facts.get("research_id", "")).strip_edges()
		facts["research_queued"] = not queued.is_empty()
	facts["agent_roster_n"] = 0
	facts["agent_on_mission_n"] = 0
	if typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("get_agents_for_country"):
		var roster: Array = AgentManager.get_agents_for_country(tag)
		facts["agent_roster_n"] = roster.size()
		var on_mission := 0
		for ag in roster:
			if ag == null:
				continue
			var st := ""
			var mid := ""
			if ag is Dictionary:
				st = str(ag.get("status", ""))
				mid = str(ag.get("current_mission_id", ""))
			else:
				st = str(ag.status)
				mid = str(ag.current_mission_id)
			if st.strip_edges().to_lower() == "on_mission" or not mid.strip_edges().is_empty():
				on_mission += 1
		facts["agent_on_mission_n"] = on_mission
	return facts


static func _show_occupation_overlay() -> void:
	var tree := Engine.get_main_loop() as SceneTree
	var mr: Node = null
	if tree != null:
		mr = tree.get_first_node_in_group("map_renderer")
		if mr == null and tree.current_scene != null:
			mr = tree.current_scene.find_child("MapRenderer", true, false)
	if mr != null and mr.has_method("set_occupation_overlay_visible"):
		mr.call("set_occupation_overlay_visible", true)
		if mr.get("_occupation_layer") != null:
			var layer: Object = mr.get("_occupation_layer")
			if layer != null and "include_non_contested_heatmap" in layer:
				layer.include_non_contested_heatmap = true
			if layer != null and layer.has_method("set_mapmode"):
				layer.call("set_mapmode", "resistance")


static func _occupation_row(tag: String) -> Dictionary:
	var empty := {}
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return empty
	# Known living theaters only — never walk the 3520 board.
	var pids: Array = [710739, 902598]
	var store: Dictionary = {}
	if typeof(GameData) != TYPE_NIL and GameData.get("peace_state") is Dictionary:
		var ps: Dictionary = GameData.peace_state
		if ps.get("occupation_province") is Dictionary:
			store = ps["occupation_province"]
	for raw in pids:
		var pid := int(raw)
		var p: Object = MapManager.get_province(pid)
		if p == null:
			continue
		var owner := str(p.get("owner_tag")).strip_edges().to_upper()
		var ctrl := str(p.get("controller_tag")).strip_edges().to_upper()
		var seeded := store.has(str(pid))
		var occupied := not owner.is_empty() and not ctrl.is_empty() and owner != ctrl
		if not occupied and not seeded:
			continue
		if ctrl != tag and owner != tag:
			continue
		var resist := 0.55
		if seeded and store[str(pid)] is Dictionary:
			resist = float((store[str(pid)] as Dictionary).get("resistance_level", resist))
		elif occupied and typeof(GameData) != TYPE_NIL and GameData.has_method("get_occupation_province_state"):
			var st: Dictionary = GameData.get_occupation_province_state(pid)
			resist = float(st.get("resistance_level", resist))
		var place := _province_display_name(pid, str(p.get("name")))
		if place.is_empty():
			place = "#%d" % pid
		return {"pid": pid, "resistance": resist, "place": place, "owner": owner, "controller": ctrl}
	return empty


## Named living theaters only — never walk 3520. GER sees FRA Maginot; JAP sees CHI–JAP.
static func living_diplomacy_from_province(province_id: int, player_tag: String = "", remember: bool = true) -> Dictionary:
	var pid := int(province_id)
	var player := _living_player_tag(player_tag)
	var empty := {"ok": false, "pid": pid, "player_tag": player}
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return empty
	var p: Object = MapManager.get_province(pid)
	if p == null:
		return empty
	var other := str(p.get("owner_tag")).strip_edges().to_upper()
	if other.is_empty():
		other = str(p.get("controller_tag")).strip_edges().to_upper()
	if other.is_empty() or other == player:
		return empty
	var crs := 0.0
	var band_id := "neutral"
	var band_label := "Neutral"
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("get_snapshot"):
		var snap: Dictionary = RelationsManager.get_snapshot(player, other)
		crs = float(snap.get("crs", 0.0))
		var band_v: Variant = snap.get("band", {})
		if band_v is Dictionary:
			band_id = str((band_v as Dictionary).get("id", band_id))
			band_label = str((band_v as Dictionary).get("label", band_label))
			crs = float((band_v as Dictionary).get("crs", crs))
	var offers := 0
	if typeof(TradeManager) != TYPE_NIL and TradeManager.has_method("get_diplomatic_summary_with"):
		var trade: Dictionary = TradeManager.get_diplomatic_summary_with(player, other)
		offers = int(trade.get("active_offers", 0))
	var place := _province_display_name(pid, str(p.get("name")))
	if place.is_empty():
		place = _nation_display(other)
	band_label = _relation_label(player, other, band_label)
	var sentence := "Influence %s · %s" % [_nation_display(other), band_label]
	if absf(crs) > 0.05:
		sentence += " · CRS %.0f" % crs
	if offers > 0:
		sentence += " · trade %d" % offers
	if remember:
		last_diplomacy_pid = pid
	return {
		"ok": true,
		"pid": pid,
		"player_tag": player,
		"other_tag": other,
		"crs": crs,
		"band": band_id,
		"band_label": band_label,
		"trade_offers": offers,
		"place": place,
		"sentence": sentence,
	}


static func apply_living_diplomacy(province_id: int, player_tag: String = "") -> Dictionary:
	var facts: Dictionary = living_diplomacy_from_province(province_id, player_tag)
	if not bool(facts.get("ok", false)):
		return facts
	var player := str(facts.get("player_tag", "GER"))
	var other := str(facts.get("other_tag", ""))
	var crs_after := float(facts.get("crs", 0.0))
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("apply_vector_delta"):
		var snap: Dictionary = RelationsManager.apply_vector_delta(
			player, other, {"public": 5.0, "trust": 3.0, "alignment": 2.0}, "map_influence"
		)
		if not snap.is_empty():
			crs_after = float(snap.get("crs", crs_after))
			var band_v: Variant = snap.get("band", {})
			if band_v is Dictionary:
				crs_after = float((band_v as Dictionary).get("crs", crs_after))
				facts["band"] = str((band_v as Dictionary).get("id", facts.get("band", "")))
				facts["band_label"] = str((band_v as Dictionary).get("label", facts.get("band_label", "")))
	facts["crs_after"] = crs_after
	facts["applied"] = true
	var applied_band := _relation_label(player, other, str(facts.get("band_label", "Neutral")))
	facts["band_label"] = applied_band
	if absf(crs_after) > 0.05:
		facts["sentence"] = "Influence %s · %s · CRS %.0f" % [
			_nation_display(other), applied_band, crs_after
		]
	else:
		facts["sentence"] = "Influence %s · %s" % [_nation_display(other), applied_band]
	return facts


## Plant a player agent on the clicked/named foreign hex so AgentPresenceLayer can draw them.
static func send_agent_to_province(province_id: int, player_tag: String = "") -> Dictionary:
	var pid := int(province_id)
	var player := _living_player_tag(player_tag)
	var facts: Dictionary = living_diplomacy_from_province(pid, player, pid > 0)
	if not bool(facts.get("ok", false)):
		facts = _diplomacy_row(player)
	if not bool(facts.get("ok", false)):
		return {"ok": false, "pid": pid, "player_tag": player, "sentence": "No foreign hex"}
	pid = int(facts.get("pid", pid))
	player = str(facts.get("player_tag", player))
	var other := str(facts.get("other_tag", ""))
	if typeof(AgentManager) == TYPE_NIL or not AgentManager.has_method("establish_network"):
		facts["ok"] = false
		facts["sentence"] = "No AgentManager"
		return facts
	var agent_id := ""
	if AgentManager.has_method("get_available_agents"):
		var idle: Array = AgentManager.get_available_agents(player)
		if not idle.is_empty() and idle[0] != null:
			agent_id = str(idle[0].agent_id)
	if agent_id.is_empty() and AgentManager.has_method("recruit_agent"):
		var recruited: Object = AgentManager.recruit_agent(player)
		if recruited != null:
			agent_id = str(recruited.get("agent_id"))
	if agent_id.is_empty():
		facts["ok"] = false
		facts["sentence"] = "No agent to send"
		return facts
	var planted := false
	var net_ok := false
	if AgentManager.has_method("get_network") and AgentManager.get_network(pid) != null:
		net_ok = true
	else:
		net_ok = bool(AgentManager.establish_network(agent_id, pid, "intelligence"))
	var agent: Object = AgentManager.get_agent(agent_id) if AgentManager.has_method("get_agent") else null
	if agent != null:
		if str(agent.get("status")).strip_edges().to_lower() != "on_mission" \
				or int(agent.get("assigned_province_id")) != pid:
			agent.set("status", "on_mission")
			agent.set("current_mission_id", "network_lead")
			agent.set("assigned_province_id", pid)
			if not other.is_empty():
				agent.set("assigned_target_tag", other)
		planted = str(agent.get("status")).strip_edges().to_lower() == "on_mission" \
			and int(agent.get("assigned_province_id")) == pid
	if (not net_ok or planted) and AgentManager.has_signal("agent_assigned_to_mission"):
		AgentManager.agent_assigned_to_mission.emit(agent_id, "network_lead")
	facts["ok"] = planted
	facts["agent_id"] = agent_id
	facts["on_mission"] = planted
	facts["network"] = net_ok
	facts["applied"] = planted
	if planted:
		facts["sentence"] = "Agent in %s · #%d" % [other, pid]
	else:
		facts["sentence"] = "Send agent failed"
	return facts


## Open a living proposed offer with the neighbor on the clicked/named hex.
static func apply_living_trade(province_id: int, player_tag: String = "") -> Dictionary:
	var facts: Dictionary = living_diplomacy_from_province(province_id, player_tag, province_id > 0)
	if not bool(facts.get("ok", false)):
		facts = _diplomacy_row(_living_player_tag(player_tag))
	if not bool(facts.get("ok", false)):
		return facts
	var player := str(facts.get("player_tag", "GER"))
	var other := str(facts.get("other_tag", ""))
	var offer_id := ""
	if typeof(TradeManager) != TYPE_NIL and TradeManager.has_method("create_offer"):
		offer_id = str(TradeManager.create_offer(
			player, other, [], [], TradeManager.TradeVisibility.PUBLIC, 2
		))
	facts["offer_id"] = offer_id
	facts["applied"] = not offer_id.is_empty()
	facts["ok"] = not offer_id.is_empty()
	if offer_id.is_empty():
		facts["sentence"] = "Trade offer failed"
	else:
		facts["sentence"] = "Trade with %s · offer %s" % [other, offer_id]
	return facts


static func _diplomacy_row(tag: String) -> Dictionary:
	var empty := {}
	# Maginot FRA front + CHI–JAP edge — never 3520.
	var named: Array = [710739, 903981, 902598]
	if named.has(last_diplomacy_pid):
		var remembered: Dictionary = living_diplomacy_from_province(last_diplomacy_pid, tag, false)
		if bool(remembered.get("ok", false)):
			return remembered
	for raw in named:
		var row: Dictionary = living_diplomacy_from_province(int(raw), tag, false)
		if bool(row.get("ok", false)):
			return row
	return empty


static var _chip_goal_lock: Dictionary = {}
static var _chip_watch_on: bool = false
## Display memory of the nation the player is justifying, or just declared on.
## Keyed by player tag. Not war state. Cleared with the chip lock.
static var _chip_justify_focus: Dictionary = {}


## Debug overlay only. Release builds and a hidden overlay keep the plain sentence.
static func player_may_show_war_goal_jargon() -> bool:
	if not OS.is_debug_build():
		return false
	if typeof(DebugOverlay) == TYPE_NIL:
		return false
	var inst: DebugOverlay = DebugOverlay.instance
	return inst != null and is_instance_valid(inst) and inst.visible


static func reset_goal_lock_for_test() -> void:
	_chip_goal_lock = {}
	_chip_justify_focus = {}


## Subscribe the NEXT chip Why line to the same day signal the inspector
## Justify/Declare button uses. Disconnect per chip on free.
static func ensure_chip_watch() -> void:
	if _chip_watch_on:
		return
	_chip_watch_on = true
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_signal("game_day_advanced"):
		if not TimeManager.game_day_advanced.is_connected(_on_chip_watch_day):
			TimeManager.game_day_advanced.connect(_on_chip_watch_day)
	refresh_goal_chip()


static func reset_chip_watch_for_test() -> void:
	_chip_watch_on = false


static func _on_chip_watch_day(_year: int, _month: int, _day: int) -> void:
	refresh_goal_chip()


## Paint GoalWhy from live war/justify state. Prefer MapRenderer's own refresh
## when the chip lives there; otherwise walk PlayNextHookChip nodes.
static func refresh_goal_chip() -> void:
	_request_map_chip_refresh()
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return
	_refresh_goal_chip_in(tree.root)


static func _request_map_chip_refresh() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return false
	var mr := tree.get_first_node_in_group("map_renderer")
	if mr == null or not is_instance_valid(mr):
		return false
	if not mr.has_method("_refresh_next_hook_chip"):
		return false
	mr.call("_refresh_next_hook_chip")
	return true


static func _refresh_goal_chip_in(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	if node is Button and str(node.name) == "PlayNextHookChip":
		_apply_goal_why(node as Button)
		_bind_chip_refresh(node as Control)
	for child in node.get_children():
		# Map trees are huge; the live chip is refreshed via MapRenderer above.
		if child is Node2D or child is Node3D:
			continue
		if child is Node:
			_refresh_goal_chip_in(child)


static func _apply_goal_why(chip: Button) -> void:
	if chip == null or not is_instance_valid(chip):
		return
	var rec: Dictionary = {}
	var painted: Variant = chip.get_meta("play_next_rec", {})
	if painted is Dictionary:
		rec = painted
	var tag := str(rec.get("target_tag", "")).strip_edges().to_upper()
	var display := str(rec.get("goal_name", "")).strip_edges()
	if tag.is_empty():
		tag = chip_goal_target_tag()
	if display.is_empty():
		display = _chip_goal_display_name(tag)
	var why := chip.get_node_or_null("GoalWhy") as Label
	if why != null:
		var line := goal_why_line(tag, display)
		why.text = line
		why.visible = not line.is_empty()
		_bind_chip_refresh(chip)
	HudHintLayout.apply_to_chip(chip)


static func _bind_chip_refresh(chip: Control) -> void:
	if chip == null or not is_instance_valid(chip):
		return
	if bool(chip.get_meta("pnh_day_bound", false)):
		return
	if typeof(TimeManager) == TYPE_NIL or not TimeManager.has_signal("game_day_advanced"):
		return
	var day_cb := _on_mounted_chip_day.bind(chip)
	chip.set_meta("pnh_day_cb", day_cb)
	chip.set_meta("pnh_day_bound", true)
	if not TimeManager.game_day_advanced.is_connected(day_cb):
		TimeManager.game_day_advanced.connect(day_cb)
	var free_cb := _on_mounted_chip_free.bind(chip)
	chip.set_meta("pnh_free_cb", free_cb)
	if not chip.tree_exiting.is_connected(free_cb):
		chip.tree_exiting.connect(free_cb)


static func _on_mounted_chip_free(chip: Control) -> void:
	if chip == null or typeof(TimeManager) == TYPE_NIL or not TimeManager.has_signal("game_day_advanced"):
		return
	var raw: Variant = chip.get_meta("pnh_day_cb", Callable())
	if raw is Callable:
		var day_cb: Callable = raw
		if day_cb.is_valid() and TimeManager.game_day_advanced.is_connected(day_cb):
			TimeManager.game_day_advanced.disconnect(day_cb)


static func _on_mounted_chip_day(_year: int, _month: int, _day: int, chip: Control) -> void:
	if chip == null or not is_instance_valid(chip):
		return
	if chip is Button:
		_apply_goal_why(chip as Button)


## Autoloads survive Return to Title. Drop the last foreign hex, the NEXT
## chip lock, and the last land AAR so a fresh Begin cannot keep
## "Press Bytomski next" from the previous nation's war.
static func reset_session() -> void:
	last_diplomacy_pid = -1
	reset_goal_lock_for_test()
	if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("clear_last_land_aar"):
		BattleManager.clear_last_land_aar()


static func chip_goal_pinned() -> bool:
	return not _stability_war_goal_pin().is_empty()


## Preferred foe 1.0, then 0.8, 0.6… A neighbour who is not preferred stays near 0.42.
static func score_chip_target(player_tag: String, defender: String) -> float:
	var foe := defender.strip_edges().to_upper()
	if foe.is_empty():
		return 0.0
	var prefs: Array = []
	if typeof(LandBattleAi) != TYPE_NIL:
		var raw: Variant = LandBattleAi.PREFERRED_FOES.get(player_tag.strip_edges().to_upper(), [])
		if raw is Array:
			prefs = raw
	var i := 0
	for p in prefs:
		if str(p).strip_edges().to_upper() == foe:
			return maxf(0.2, 1.0 - 0.2 * float(i))
		i += 1
	return 0.42


## Read-only chip target. suggest_player_target follows the live player, so a
## mismatched argument returns empty instead of another nation's foe.
static func chip_goal_target_tag(player_tag: String = "") -> String:
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return ""
	var player := player_tag.strip_edges().to_upper()
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		var live := str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
		if player.is_empty():
			player = live
		elif not live.is_empty() and live != player:
			return ""
	var focus: Dictionary = _sync_chip_war_focus(player)
	var ftag := str(focus.get("tag", "")).strip_edges().to_upper()
	if not ftag.is_empty() and ftag != player:
		return ftag
	var suggested: Dictionary = WarStateDomain.suggest_player_target()
	var tag := str(suggested.get("tag", "")).strip_edges().to_upper()
	if tag.is_empty() or tag == player:
		return ""
	return tag


static func goal_why_line(defender: String, display_name: String) -> String:
	var name := display_name.strip_edges()
	if name.is_empty():
		name = defender.strip_edges().to_upper()
	var player := ""
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		player = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	var foe := defender.strip_edges().to_upper()
	var because := _why_because(player, foe, name)
	var loop_on := (
		not player.is_empty()
		and typeof(WarStateDomain) != TYPE_NIL
		and WarStateDomain.loop_enabled()
	)
	if loop_on:
		if WarStateDomain.is_at_war(player, foe):
			return "At war with %s" % name
		if WarStateDomain.player_justify_is_ready_for(foe):
			return "Ready: declare war on %s" % name
		# No row: player_justify_days_left would invent the 14-day default.
		if not WarStateDomain.player_has_justify(foe):
			var focus: Dictionary = _sync_chip_war_focus(player)
			if bool(focus.get("at_war", false)):
				var fname := str(focus.get("name", "")).strip_edges()
				if fname.is_empty():
					fname = _chip_goal_display_name(str(focus.get("tag", "")))
				if not fname.is_empty():
					return "At war with %s" % fname
			return "Why: %s · Diplomacy" % because
	var days := 0
	if typeof(WarStateDomain) != TYPE_NIL:
		days = maxi(0, int(WarStateDomain.player_justify_days_left(defender)))
	var days_txt := CampaignWarChrome.days_phrase(days)
	return "Why: %s · ~%s · Diplomacy" % [because, days_txt]


static func _why_because(player: String, foe: String, name: String) -> String:
	var because := "borders your frontier"
	if player.is_empty() or foe.is_empty():
		return because
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("has_guarantee"):
		if bool(RelationsManager.has_guarantee(foe, player)):
			return "%s guarantees your frontier" % name
		if bool(RelationsManager.has_guarantee(player, foe)):
			return "you guarantee %s" % name
	return because


static func goal_tooltip_copy(display_name: String) -> Dictionary:
	var name := display_name.strip_edges()
	if name.is_empty():
		name = "that country"
	var body := "%s is the country this goal would bring into a war. The claim runs for the days shown on the chip. Open Diplomacy to read the relationship before you commit." % name
	return {
		"title": "Justify war goal",
		"body": body,
		"click": "Click · open Diplomacy on %s" % name,
	}


## Keep the chip's country until the goal is done, or a clearly better one has waited 30 days.
static func stick_chip_goal(rec: Dictionary, day: int) -> Dictionary:
	var out := {"rec": rec, "changed": false, "reason": ""}
	if str(rec.get("source", "")) != "war_goal":
		return out
	var tag := str(rec.get("target_tag", "")).strip_edges().to_upper()
	var pid := int(rec.get("to_id", -1))
	var score := float(rec.get("goal_score", 0.42))
	if tag.is_empty():
		return out
	if _chip_goal_lock.is_empty():
		_chip_goal_lock = {"tag": tag, "pid": pid, "score": score, "day": day, "rec": rec.duplicate(true)}
		return out
	var old_tag := str(_chip_goal_lock.get("tag", "")).strip_edges().to_upper()
	var old_pid := int(_chip_goal_lock.get("pid", -1))
	if old_tag == tag:
		_chip_goal_lock["score"] = score
		_chip_goal_lock["rec"] = rec.duplicate(true)
		_chip_goal_lock["tag"] = tag
		if pid > 0:
			_chip_goal_lock["pid"] = pid
		return out
	var blocked := _chip_goal_block_reason(old_tag, old_pid)
	var waited := day - int(_chip_goal_lock.get("day", day))
	var better := score > float(_chip_goal_lock.get("score", 0.0)) + 0.15 and waited >= 30
	if blocked.is_empty() and not better:
		var kept: Dictionary = (_chip_goal_lock.get("rec", {}) as Dictionary).duplicate(true)
		if kept.is_empty():
			return out
		out["rec"] = kept
		return out
	var reason := blocked if not blocked.is_empty() else "a stronger goal is ready"
	_chip_goal_lock = {"tag": tag, "pid": pid, "score": score, "day": day, "rec": rec.duplicate(true)}
	out["changed"] = true
	out["reason"] = reason
	out["rec"] = rec
	return out


static func _chip_goal_block_reason(tag: String, pid: int) -> String:
	if tag.is_empty() or pid <= 0:
		return "that target is no longer valid"
	if typeof(WarStateDomain) == TYPE_NIL:
		return ""
	var player := ""
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		player = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	if player.is_empty():
		return ""
	# Stay on the nation whose war just started. A higher preferred foe must
	# not replace "At war with Poland" the moment the justify row is erased.
	if bool(WarStateDomain.is_at_war(player, tag)):
		return ""
	var focus: Dictionary = _stored_focus(player)
	var focus_tag := str(focus.get("tag", "")).strip_edges().to_upper()
	if focus_tag.is_empty() or focus_tag == tag:
		return ""
	if WarStateDomain.player_has_justify(focus_tag) or WarStateDomain.is_at_war(player, focus_tag):
		var fname := str(focus.get("name", "")).strip_edges()
		if fname.is_empty():
			fname = _chip_goal_display_name(focus_tag)
		return "the claim is on %s" % fname
	return ""


## Remember the nation on the Declare click before the justify row is erased.
## Display memory only. WarStateDomain is not written.
static func note_declare_target(tag: String, pid: int) -> void:
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return
	var player := ""
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		player = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	var foe := tag.strip_edges().to_upper()
	if player.is_empty() or foe.is_empty() or foe == player:
		return
	var ready := WarStateDomain.player_justify_is_ready_for(foe)
	var at_war := WarStateDomain.is_at_war(player, foe)
	if not ready and not at_war and not WarStateDomain.player_has_justify(foe):
		return
	var prev: Dictionary = _stored_focus(player)
	var use_pid := pid
	if use_pid <= 0 and str(prev.get("tag", "")).strip_edges().to_upper() == foe:
		use_pid = int(prev.get("pid", -1))
	if use_pid <= 0:
		use_pid = _focus_border_pid(player, foe)
	_chip_justify_focus[player] = {
		"tag": foe,
		"pid": use_pid,
		"name": _chip_goal_display_name(foe),
		"ready": ready and not at_war,
		"at_war": at_war,
	}


static func _stored_focus(player: String) -> Dictionary:
	var raw: Variant = _chip_justify_focus.get(player.strip_edges().to_upper(), {})
	if raw is Dictionary:
		return raw as Dictionary
	return {}


## Active player justify, else the nation that justify just turned into a war.
## Empty when the player is choosing a new target. Does not write war state.
static func _sync_chip_war_focus(player: String) -> Dictionary:
	var p := player.strip_edges().to_upper()
	if p.is_empty() or typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return {}
	var active := _scan_justify_tag(p)
	var stored: Dictionary = _stored_focus(p)
	var stored_tag := str(stored.get("tag", "")).strip_edges().to_upper()
	var tag := ""
	if not active.is_empty():
		tag = active
	elif not stored_tag.is_empty() and WarStateDomain.is_at_war(p, stored_tag):
		tag = stored_tag
	else:
		if not stored_tag.is_empty():
			_chip_justify_focus.erase(p)
		return {}
	var pid := -1
	if stored_tag == tag:
		pid = int(stored.get("pid", -1))
	if pid <= 0:
		var suggested: Dictionary = WarStateDomain.suggest_player_target()
		if str(suggested.get("tag", "")).strip_edges().to_upper() == tag:
			pid = int(suggested.get("pid", -1))
	if pid <= 0:
		pid = _focus_border_pid(p, tag)
	var ready := WarStateDomain.player_justify_is_ready_for(tag)
	var at_war := WarStateDomain.is_at_war(p, tag)
	var fname := _chip_goal_display_name(tag)
	var rec := {
		"tag": tag,
		"pid": pid,
		"name": fname,
		"ready": ready,
		"at_war": at_war,
	}
	_chip_justify_focus[p] = rec
	return rec


static func _scan_justify_tag(player: String) -> String:
	if typeof(WarStateDomain) == TYPE_NIL or not WarStateDomain.loop_enabled():
		return ""
	var tree := Engine.get_main_loop() as SceneTree
	if tree != null and tree.root != null:
		var guide := tree.root.get_node_or_null("FirstSessionGuide")
		if guide != null and guide.has_method("_find_justify_tag"):
			return str(guide.call("_find_justify_tag", player)).strip_edges().to_upper()
	var ordered: Array = [
		"POL", "CZE", "FRA", "BEL", "NLD", "DEN", "AUT", "LIT", "ENG", "SOV", "ITA", "USA", "HUN", "CHI",
	]
	for raw in ordered:
		var t := str(raw).strip_edges().to_upper()
		if t == player:
			continue
		if WarStateDomain.player_has_justify(t):
			return t
	for raw_n in WarStateDomain.land_neighbours(player):
		var nt := str(raw_n).strip_edges().to_upper()
		if nt == player:
			continue
		if WarStateDomain.player_has_justify(nt):
			return nt
	return ""


static func _focus_border_pid(player: String, foe: String) -> int:
	if foe.is_empty() or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_provinces_by_owner"):
		return -1
	var best := -1
	if MapManager.has_method("get_adjacent_provinces"):
		var owned: Array = MapManager.get_provinces_by_owner(player)
		for pid_v in owned:
			var pid := int(pid_v)
			var nbrs: Array = MapManager.get_adjacent_provinces(pid, true)
			for nid_v in nbrs:
				var n: Province = MapManager.get_province(int(nid_v))
				if n == null or bool(n.is_sea):
					continue
				if str(n.owner_tag).strip_edges().to_upper() != foe:
					continue
				var nid := int(nid_v)
				if best < 0 or nid < best:
					best = nid
	if best > 0:
		return best
	var foe_land: Array = MapManager.get_provinces_by_owner(foe)
	for raw_f in foe_land:
		var fp: Province = MapManager.get_province(int(raw_f))
		if fp == null or bool(fp.is_sea):
			continue
		return int(raw_f)
	return -1


static func _chip_goal_display_name(tag: String) -> String:
	return _nation_display(tag)


static func _nation_display(tag: String) -> String:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return ""
	if typeof(CampaignWarChrome) != TYPE_NIL:
		var named := str(CampaignWarChrome.display_name_for_tag(t)).strip_edges()
		if not named.is_empty():
			return named
	if typeof(WarStateDomain) != TYPE_NIL:
		var wn := str(WarStateDomain.tag_name(t)).strip_edges()
		if not wn.is_empty():
			return wn
	return t


static func _province_display_name(pid: int, raw_name: String = "") -> String:
	if typeof(MapPolishFormatters) != TYPE_NIL:
		return MapPolishFormatters.province_ui_display_name(pid, raw_name)
	var n := raw_name.strip_edges()
	if not n.is_empty():
		return n
	if pid > 0:
		return "#%d" % pid
	return "Province"


static func _relation_label(player: String, other: String, fallback: String = "Neutral") -> String:
	if typeof(CampaignWarChrome) != TYPE_NIL:
		return CampaignWarChrome.relation_label_for(player, other, fallback)
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.is_at_war(player, other):
		return "At war"
	var band := fallback.strip_edges()
	if band.is_empty():
		return "Neutral"
	return band


static func _stability_enabled() -> bool:
	return typeof(GameData) != TYPE_NIL and GameData.has_method("stability_justice_enabled") and bool(GameData.stability_justice_enabled())


static func _province_owner_tag(pid: int) -> String:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return ""
	var p: Object = MapManager.get_province(pid)
	if p == null:
		return ""
	return str(p.get("owner_tag")).strip_edges().to_upper()


## Active stability justify, flag on only. Empty when the flag is off, so the
## suggest path below stays the shipped one.
static func _stability_war_goal_pin() -> Dictionary:
	if not _stability_enabled() or typeof(StabilityJusticeDomain) == TYPE_NIL:
		return {}
	var st: Dictionary = StabilityJusticeDomain.justify_status()
	if not bool(st.get("active", false)):
		return {}
	var pid := int(st.get("province_id", 0))
	var owner := _province_owner_tag(pid)
	if pid <= 0 or owner.is_empty():
		return {}
	var ready := false
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled():
		ready = WarStateDomain.player_justify_is_ready_for(owner)
	return {
		"pid": pid,
		"tag": owner,
		"ready": ready,
		"warn": ready and not bool(st.get("complete", false)),
	}


static func _stability_declare_warn_needed() -> bool:
	if not _stability_enabled() or typeof(StabilityJusticeDomain) == TYPE_NIL:
		return false
	var st: Dictionary = StabilityJusticeDomain.justify_status()
	return not bool(st.get("complete", false))


static func _war_goal_row(tag: String) -> Dictionary:
	var out := {"pid": -1, "justified": false, "declared": false}
	if typeof(GameData) != TYPE_NIL and GameData.has_method("get_war_goal_state"):
		var st: Dictionary = GameData.get_war_goal_state()
		out["justified"] = bool(st.get("justified", false))
		out["declared"] = int(st.get("pushes", 0)) > 0
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return out
	var target := 710739 if tag == "GER" else (902598 if tag == "JAP" else -1)
	if target <= 0:
		return out
	var p: Object = MapManager.get_province(target)
	if p == null:
		return out
	var owner := str(p.get("owner_tag")).strip_edges().to_upper()
	if owner.is_empty() or owner == tag:
		return out
	out["pid"] = target
	return out


static func _fleet_choke_row(tag: String) -> Dictionary:
	var empty := {}
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("living_choke_state"):
		return empty
	# Known Channel theater only — never walk 3520 seas.
	var pid := 950001
	if tag != "ENG" and tag != "GBR":
		return empty
	var st: Dictionary = MapManager.living_choke_state(pid, tag)
	if not bool(st.get("ok", false)):
		return empty
	# ENG Channel NEXT whenever the strait is a living choke. Off-station bites;
	# on-station still names the choke so Maginot recommend("ENG") is not CAS leak
	# after the fleet is parked back on 950001.
	return {
		"fid": str(st.get("fid", "")),
		"pid": pid,
		"sentence": str(st.get("sentence", "Channel choke flagged")),
		"bonus": float(st.get("bonus", 0.85)),
		"bite": bool(st.get("bite", false)),
		"on_station": bool(st.get("on_station", false)),
	}


static func _cas_row(tag: String) -> Dictionary:
	var empty := {}
	if typeof(LeaderManager) == TYPE_NIL or not ("formations" in LeaderManager):
		return empty
	var forms: Variant = LeaderManager.formations
	if typeof(forms) != TYPE_DICTIONARY:
		return empty
	var scanned := 0
	for key in (forms as Dictionary):
		if scanned >= 48:
			break
		scanned += 1
		var f: Object = (forms as Dictionary)[key]
		if f == null:
			continue
		if str(f.get("country_tag")).strip_edges().to_upper() != tag:
			continue
		var ft := str(f.formation_type) if "formation_type" in f else ""
		if ft != "air_wing" and ft != "air_squadron" and ft != "air_group":
			continue
		var rid := int(f.get("assigned_region_id")) if "assigned_region_id" in f else 0
		var fid := str(f.get("formation_id")) if "formation_id" in f else str(key)
		var want := 100 if tag == "GER" else rid
		if want <= 0:
			want = 100
		return {
			"fid": fid,
			"region": want if rid <= 0 else rid,
			"assigned_region_id": rid,
			"assigned": rid > 0,
			"unassign": false,
		}
	return empty


static func _training_days_left(formation: Object) -> float:
	if formation == null:
		return 99.0
	var need := 14.0
	if formation.has_meta("organize_days"):
		need = float(formation.get_meta("organize_days"))
	var prog := float(formation.get("training_progress")) if "training_progress" in formation else 0.0
	return maxf(0.0, need - prog)


static func _training_rows(tag: String) -> Array:
	var rows: Array = []
	if typeof(LeaderManager) == TYPE_NIL or not ("formations" in LeaderManager):
		return rows
	var forms: Variant = LeaderManager.formations
	if typeof(forms) != TYPE_DICTIONARY:
		return rows
	var scanned := 0
	for fid in forms:
		if scanned >= 48:
			break
		scanned += 1
		var f: Object = (forms as Dictionary)[fid]
		if f == null:
			continue
		if str(f.get("country_tag")).strip_edges().to_upper() != tag:
			continue
		if not ("is_training" in f) or not bool(f.get("is_training")):
			continue
		rows.append({
			"fid": str(f.get("formation_id")) if "formation_id" in f else str(fid),
			"days_left": _training_days_left(f),
			"to_id": int(f.get("stationed_province_id")) if "stationed_province_id" in f else -1,
		})
	return rows


static func _dry_fuel_rows(tag: String) -> Array:
	var rows: Array = []
	if typeof(LeaderManager) == TYPE_NIL or not ("formations" in LeaderManager):
		return rows
	var forms: Variant = LeaderManager.formations
	if typeof(forms) != TYPE_DICTIONARY:
		return rows
	var scanned := 0
	for fid in forms:
		if scanned >= 48:
			break
		scanned += 1
		var f: Object = (forms as Dictionary)[fid]
		if f == null:
			continue
		if str(f.get("country_tag")).strip_edges().to_upper() != tag:
			continue
		if "is_training" in f and bool(f.get("is_training")):
			continue
		var use := 0.0
		if typeof(LandCombatPower) != TYPE_NIL:
			var comp: Dictionary = LandCombatPower.composition_from_formation(f)
			use = float(comp.get("fuel_use", 0.0))
		if use <= 1e-9:
			continue
		var fl := 1.0
		if "fuel_level" in f:
			fl = float(f.get("fuel_level"))
		if fl >= 0.35:
			continue
		rows.append({
			"fid": str(f.get("formation_id")) if "formation_id" in f else str(fid),
			"to_id": int(f.get("stationed_province_id")) if "stationed_province_id" in f else -1,
		})
	return rows


static func _has_vehicle(tag: String) -> bool:
	if typeof(LeaderManager) == TYPE_NIL or not ("formations" in LeaderManager):
		return false
	var forms: Variant = LeaderManager.formations
	if typeof(forms) != TYPE_DICTIONARY:
		return false
	var n := 0
	for fid in forms:
		if n >= 24:
			break
		n += 1
		var f: Object = (forms as Dictionary)[fid]
		if f == null:
			continue
		if str(f.get("country_tag")).strip_edges().to_upper() != tag:
			continue
		if typeof(LandCombatPower) != TYPE_NIL:
			var comp: Dictionary = LandCombatPower.composition_from_formation(f)
			if float(comp.get("fuel_use", 0.0)) > 1e-9:
				return true
	return false


static func _recommend_organize(tag: String) -> Dictionary:
	var facts := {"training": _training_rows(tag)}
	var rec := rank_from_snapshot(facts)
	if str(rec.get("source", "")) != "organize":
		return {}
	return rec


static func _recommend_fuel(tag: String) -> Dictionary:
	var facts: Dictionary = {"dry_fuel": _dry_fuel_rows(tag)}
	if ProductionManager != null:
		var raw = ProductionManager.get("national_stockpile")
		if raw is Dictionary:
			var st: Dictionary = raw
			facts["fuel_stock"] = float(st.get("fuel", 0.0))
			facts["oil_stock"] = float(st.get("oil", 0.0))
	var rec := rank_from_snapshot(facts)
	if str(rec.get("source", "")) != "fuel":
		return {}
	return rec


static func _recommend_shortage(tag: String) -> Dictionary:
	var facts: Dictionary = {"has_vehicle": _has_vehicle(tag)}
	if ProductionManager != null:
		var raw = ProductionManager.get("national_stockpile")
		if raw is Dictionary:
			var st: Dictionary = raw
			facts["steel_stock"] = float(st.get("steel", 99.0))
	var rec := rank_from_snapshot(facts)
	if str(rec.get("source", "")) != "industry":
		return {}
	return rec
