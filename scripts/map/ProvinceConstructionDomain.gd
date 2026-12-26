# scripts/map/ProvinceConstructionDomain.gd
## Player-facing Province Info construction rows (infra / airfield / factory / port).
## Pure enough to unit-test without MapRenderer. Uses existing IDM + SpecialSite APIs.
class_name ProvinceConstructionDomain
extends RefCounted

const AIRFIELD_TIERS: PackedStringArray = [
	"airfield_tier_1",
	"airfield_tier_2",
	"airfield_tier_3",
	"airfield_tier_4",
]
const PORT_IDS: PackedStringArray = ["port_tier_2", "port_tier_3"]
const FACTORY_ID := "factory_tier_1"
const COASTAL_SITE_NEEDLES: PackedStringArray = [
	"maritime",
	"patrol",
	"strait",
	"straits",
	"naval",
	"atlantic",
	"north sea",
	"kiel",
	"skagerrak",
	"orkney",
	"faroes",
	"gibraltar",
	"iceland",
	"chokepoint",
	"canal",
	"harbor",
	"harbour",
	"baltic naval",
	"sea station",
	"sea_",
	"port_tier",
	"shipyard",
]


static func player_tag() -> String:
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		return str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	return ""


static func is_player_owned(province: Province, tag: String = "") -> bool:
	if province == null:
		return false
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		t = player_tag()
	if t.is_empty():
		return false
	var owner := str(province.owner_tag).strip_edges().to_upper()
	var ctrl := str(province.controller_tag).strip_edges().to_upper()
	return owner == t or ctrl == t


static func is_unowned_or_sea(province: Province) -> bool:
	if province == null:
		return true
	if bool(province.is_sea):
		return true
	var terrain := str(province.terrain).strip_edges().to_lower()
	if terrain == "sea" or terrain == "ocean":
		return true
	var domain := str(province.domain).strip_edges().to_lower()
	if domain == "sea" or domain == "ocean":
		return true
	var owner := str(province.owner_tag).strip_edges().to_upper()
	var ctrl := str(province.controller_tag).strip_edges().to_upper()
	if owner.is_empty() or owner == "UNOWNED":
		if ctrl.is_empty() or ctrl == "UNOWNED":
			return true
	return false


static func should_show_available_constructions(province: Province) -> bool:
	return not is_unowned_or_sea(province)


static func can_build_port_here(province: Province) -> bool:
	if province == null or is_unowned_or_sea(province):
		return false
	if province.has_method("resolve_has_port") and province.resolve_has_port():
		return true
	var domain := str(province.domain).strip_edges().to_lower()
	if domain in ["coastal_land", "coastal", "strait"]:
		return true
	if "coastal" in province.tags or "port" in province.tags or "harbor" in province.tags:
		return true
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_adjacent_provinces"):
		return false
	var adj: Array[int] = MapManager.get_adjacent_provinces(province.id, false)
	for pid in adj:
		var n: Province = MapManager.get_province(pid) if MapManager.has_method("get_province") else null
		if n != null and n.is_sea:
			return true
	return false


static func site_requires_coast(def: Dictionary) -> bool:
	if def.is_empty():
		return false
	var st := str(def.get("site_type", "")).strip_edges().to_lower()
	if st in ["port", "naval_shipyard"]:
		return true
	var blob := "%s %s %s" % [
		str(def.get("id", "")),
		str(def.get("name", "")),
		str(def.get("description", "")),
	]
	blob = blob.to_lower()
	for needle in COASTAL_SITE_NEEDLES:
		if needle in blob:
			return true
	return false


static func site_blocked_here(province: Province, def: Dictionary) -> bool:
	if is_unowned_or_sea(province):
		return true
	if site_requires_coast(def) and not can_build_port_here(province):
		return true
	return false


static func available_construction_ids(province: Province) -> Array[String]:
	var out: Array[String] = []
	if not should_show_available_constructions(province):
		return out
	var seen: Dictionary = {}
	if typeof(SpecialSiteManager) != TYPE_NIL and SpecialSiteManager.has_method("get_constructible_sites_for_province"):
		var raw: Variant = SpecialSiteManager.get_constructible_sites_for_province(province)
		if raw is Array:
			for item in raw as Array:
				var sid := str(item).strip_edges()
				if sid.is_empty() or seen.has(sid):
					continue
				var def := site_definition(sid)
				if site_blocked_here(province, def):
					continue
				seen[sid] = true
				out.append(sid)
	var port_id := next_port_id(province)
	if not port_id.is_empty() and not seen.has(port_id):
		out.append(port_id)
	return out


static func available_construction_names(province: Province) -> PackedStringArray:
	var names: PackedStringArray = []
	for sid in available_construction_ids(province):
		var def := site_definition(sid)
		var nm := str(def.get("name", sid)).strip_edges()
		if nm.is_empty():
			nm = sid
		names.append(nm)
	return names


static func existing_site_of_type(province: Province, site_type_name: String) -> SpecialSite:
	if province == null:
		return null
	var want := site_type_name.strip_edges().to_upper()
	var st: SpecialSite.SiteType = SpecialSite.SiteType.PORT
	match want:
		"AIRFIELD":
			st = SpecialSite.SiteType.AIRFIELD
		"PORT":
			st = SpecialSite.SiteType.PORT
		"FACTORY":
			st = SpecialSite.SiteType.FACTORY
		_:
			return null
	if province.has_method("get_special_sites_of_type"):
		var typed: Array[SpecialSite] = province.get_special_sites_of_type(st)
		if not typed.is_empty():
			return typed[0]
	for site in province.special_sites:
		if site != null and int(site.site_type) == int(st):
			return site
	return null


static func next_airfield_id(province: Province) -> String:
	var have := existing_site_of_type(province, "AIRFIELD")
	if have == null:
		return "airfield_tier_1"
	var tier := int(have.tier)
	if tier < 1:
		tier = 1
	if tier >= 4:
		return ""
	return "airfield_tier_%d" % (tier + 1)


static func next_port_id(province: Province) -> String:
	if not can_build_port_here(province):
		return ""
	var have := existing_site_of_type(province, "PORT")
	if have == null:
		return "port_tier_2"
	if int(have.tier) >= 3:
		return ""
	return "port_tier_3"


static func next_factory_id(province: Province) -> String:
	if existing_site_of_type(province, "FACTORY") != null:
		return ""
	return FACTORY_ID


static func site_definition(site_id: String) -> Dictionary:
	if site_id.is_empty():
		return {}
	if typeof(SpecialSiteManager) != TYPE_NIL and SpecialSiteManager.has_method("get_site_definition"):
		var d: Variant = SpecialSiteManager.get_site_definition(site_id)
		if d is Dictionary:
			return d
	return {}


static func build_rows(province: Province, tag: String = "", status_override: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if province == null or is_unowned_or_sea(province):
		return out
	var player := tag.strip_edges().to_upper()
	if player.is_empty():
		player = player_tag()
	var owned := is_player_owned(province, player)
	var status: Dictionary = status_override.duplicate(true) if not status_override.is_empty() else _live_status(province)
	out.append(_infra_row(province, player, owned, status))
	out.append(_site_row(province, player, owned, "Airfield", next_airfield_id(province), "AIRFIELD", status))
	out.append(_site_row(province, player, owned, "Factory", next_factory_id(province), "FACTORY", status))
	out.append(_site_row(province, player, owned, "Port", next_port_id(province), "PORT", status))
	var special_uc: Dictionary = _special_site_under_construction_row(province, player, owned, status)
	if not special_uc.is_empty():
		out.append(special_uc)
	return out


static func _live_status(province: Province) -> Dictionary:
	if province == null:
		return {}
	if typeof(InfrastructureDevelopmentManager) != TYPE_NIL and InfrastructureDevelopmentManager.has_method("get_project_status"):
		var st: Dictionary = InfrastructureDevelopmentManager.get_project_status(province.id)
		if st is Dictionary:
			return st
	return {}


static func _queued_site_id(status: Dictionary) -> String:
	if status.is_empty() or not bool(status.get("active", false)):
		return ""
	for k in ["special_site_id", "site_id", "building"]:
		var top := str(status.get(k, "")).strip_edges()
		if not top.is_empty() and not _looks_like_axis_token(top):
			return top
	var mods_any: Variant = status.get("modifiers", {})
	if mods_any is Dictionary:
		var mods: Dictionary = mods_any
		for k in ["special_site_id", "special_site", "upgrade_target_id", "site_id", "building"]:
			var nested := str(mods.get(k, "")).strip_edges()
			if not nested.is_empty() and not _looks_like_axis_token(nested):
				return nested
	var project_id := str(status.get("project_id", "")).strip_edges().to_lower()
	for token in ["airfield", "factory", "port"]:
		if token in project_id:
			return token
	return ""


static func _looks_like_axis_token(value: String) -> bool:
	var t := value.strip_edges().to_lower()
	return t in ["infrastructure", "development", "special_site", "special_site_upgrade", "combined"]


static func _queued_axis(status: Dictionary) -> String:
	var axis := str(status.get("axis", "")).strip_edges().to_lower()
	if axis.is_empty():
		axis = str(status.get("kind", status.get("type", ""))).strip_edges().to_lower()
	return axis


static func _site_row_is_active(type_name: String, site_id: String, queued_site: String) -> bool:
	if queued_site.is_empty():
		return false
	if queued_site == site_id:
		return true
	var q := queued_site.to_lower()
	var t := type_name.strip_edges().to_lower()
	if t.is_empty():
		return false
	return t in q or q in t


static func _is_core_construction_queue(queued_site: String, axis: String) -> bool:
	var q := queued_site.strip_edges().to_lower()
	if "airfield" in q or q.begins_with("factory") or "port_tier" in q or q == "port":
		return true
	if q.is_empty():
		var a := axis.strip_edges().to_lower()
		return a in ["infrastructure", "development", "combined"]
	return false


static func _special_site_under_construction_row(
	_province: Province,
	_player: String,
	owned: bool,
	status: Dictionary
) -> Dictionary:
	if status.is_empty() or not bool(status.get("active", false)):
		return {}
	var queued_site := _queued_site_id(status)
	var axis := _queued_axis(status)
	if _is_core_construction_queue(queued_site, axis):
		return {}
	if queued_site.is_empty() and not axis.begins_with("special_site"):
		return {}
	var def := site_definition(queued_site)
	var nm := str(def.get("name", "")).strip_edges()
	if nm.is_empty():
		nm = queued_site if not queued_site.is_empty() else "Special Site"
	var pct := int(status.get("progress", 0))
	var eta := int(status.get("eta_days", status.get("days_remaining", 0)))
	var reason := "In queue · %d%% · ETA %dd" % [pct, eta]
	return {
		"kind": "special_site",
		"label": nm,
		"level_text": "Under Construction",
		"cost_text": "",
		"eta_text": "%dd" % eta if eta > 0 else "",
		"queue_text": reason,
		"button_text": "Queued",
		"enabled": false,
		"site_id": queued_site,
		"reason": reason,
		"owned": owned,
		"name": nm,
		"cost_mandate": 0,
		"under_construction": true,
		"progress_pct": pct,
		"eta_days": eta,
		"disabled_tooltip": reason,
	}


static func _slot_button_text(can: bool, idle_text: String, queued: bool, this_row_active: bool) -> String:
	if can:
		return idle_text
	if queued:
		return "Queued" if this_row_active else "Busy"
	return idle_text


static func _infra_row(province: Province, player: String, owned: bool, status: Dictionary) -> Dictionary:
	var level := int(province.infrastructure)
	var queued := bool(status.get("active", false))
	var queued_site := _queued_site_id(status)
	var axis := _queued_axis(status)
	var this_active := queued and queued_site.is_empty() and not axis.begins_with("special_site")
	var preview: Dictionary = {}
	if typeof(InfrastructureDevelopmentManager) != TYPE_NIL and InfrastructureDevelopmentManager.has_method("can_start_project"):
		preview = InfrastructureDevelopmentManager.can_start_project(province.id, "infrastructure", player)
	var reason := ""
	var can := owned and not queued and bool(preview.get("ok", false))
	if not owned:
		reason = "Not your province"
		can = false
	elif queued and this_active:
		reason = "In queue · %d%% · ETA %dd" % [int(status.get("progress", 0)), int(status.get("eta_days", 0))]
	elif queued:
		reason = "Slot busy — another project is queued here"
	elif not bool(preview.get("ok", false)):
		reason = str(preview.get("reason", "Cannot invest here."))
		reason = unaffordable_reason_text(reason, int(preview.get("cost_pp", 0)), player)
	var cost := int(preview.get("cost_pp", 0))
	var eta := int(preview.get("eta_days", 0))
	if not can and not queued:
		if reason.is_empty():
			reason = "Cannot invest here."
		reason = enrich_invest_reason(reason, province, player, cost)
	var idle := "Invest in Infrastructure"
	if can and level > 0:
		idle = "Upgrade"
	elif not can and level > 0:
		idle = "Invest in Infrastructure"
	return {
		"kind": "infrastructure",
		"label": "Infrastructure",
		"level_text": "Lv.%d" % level,
		"cost_text": "%d Mandate" % cost if cost > 0 else "",
		"eta_text": "%dd" % eta if eta > 0 else "",
		"queue_text": reason if queued else "",
		"button_text": _slot_button_text(can, idle, queued, this_active),
		"enabled": can,
		"site_id": "",
		"reason": reason,
		"owned": owned,
		"cost_mandate": cost,
		"under_construction": this_active,
		"progress_pct": int(status.get("progress", 0)) if this_active else 0,
		"eta_days": int(status.get("eta_days", 0)) if this_active else eta,
		"disabled_tooltip": reason if not can else "",
	}


static func _site_row(
	province: Province,
	player: String,
	owned: bool,
	label: String,
	site_id: String,
	type_name: String,
	status: Dictionary
) -> Dictionary:
	var have := existing_site_of_type(province, type_name)
	var level_text := "None"
	if have != null:
		level_text = "T%d" % int(have.tier)
	var queued := bool(status.get("active", false))
	var queued_site := _queued_site_id(status)
	var this_active := queued and _site_row_is_active(type_name, site_id, queued_site)
	var def := site_definition(site_id)
	var cons: Dictionary = def.get("construction", {}) if def.get("construction") is Dictionary else {}
	var cost := site_mandate_cost_from_def(def)
	var eta := int(cons.get("base_days", 0))
	var req_infra := int(cons.get("required_infra_level", 1))
	var reason := ""
	var can := owned and not site_id.is_empty() and not queued
	if not owned:
		reason = "Not your province"
		can = false
	elif site_id.is_empty():
		reason = "Max level"
		can = false
	elif queued:
		if this_active:
			reason = "In queue · %d%% · ETA %dd" % [int(status.get("progress", 0)), int(status.get("eta_days", 0))]
		else:
			reason = "Slot busy — another project is queued here"
		can = false
	elif int(province.infrastructure) < req_infra:
		reason = "Needs infra %d" % req_infra
		can = false
	elif can and cost > 0:
		var have_mand := _mandate_have(player)
		if cost > have_mand:
			reason = format_need_mandate(cost, have_mand)
			can = false
	var idle := "Build"
	if have != null and not site_id.is_empty():
		idle = "Upgrade"
	elif type_name == "FACTORY":
		idle = "Build Factory"
	return {
		"kind": type_name.to_lower(),
		"label": label,
		"level_text": level_text,
		"cost_text": "%d Mandate" % cost if cost > 0 else "",
		"eta_text": "%dd" % eta if eta > 0 else "",
		"queue_text": reason if queued else "",
		"button_text": _slot_button_text(can, idle, queued, this_active),
		"enabled": can,
		"site_id": site_id,
		"reason": reason,
		"owned": owned,
		"name": str(def.get("name", label)),
		"cost_mandate": cost,
		"under_construction": this_active,
		"progress_pct": int(status.get("progress", 0)) if this_active else 0,
		"eta_days": int(status.get("eta_days", 0)) if this_active else eta,
		"disabled_tooltip": reason if not can else "",
	}


static func site_mandate_cost_from_def(def: Dictionary) -> int:
	var cons: Dictionary = def.get("construction", {}) if def.get("construction") is Dictionary else {}
	return int(cons.get("mandate_cost", cons.get("political_power_cost", 0)))


static func format_need_mandate(need: int, have: int) -> String:
	return "Need %d Mandate (have %d)" % [need, have]


static func unaffordable_reason_text(reason: String, cost: int, tag: String) -> String:
	var raw := reason.strip_edges()
	if raw.is_empty():
		return raw
	var lower := raw.to_lower()
	if "insufficient mandate" in lower or ("need " in lower and "mandate" in lower):
		return format_need_mandate(cost, _mandate_have(tag))
	return raw


static func enrich_invest_reason(reason: String, province: Province, tag: String, cost: int) -> String:
	var out := unaffordable_reason_text(reason, cost, tag)
	if province == null:
		return out
	var infra := int(province.infrastructure)
	var dev := int(province.development_level)
	var ctx := "Infra: %d · Dev: %d" % [infra, dev]
	if out.is_empty():
		return ctx
	if "infra:" in out.to_lower() or "dev:" in out.to_lower():
		return out
	if infra > 0 and infra > dev:
		return "%s — %s (Dev cap)" % [out, ctx]
	return "%s — %s" % [out, ctx]


static func _mandate_have(tag: String) -> int:
	if typeof(GameData) != TYPE_NIL and GameData.has_method("get_mandate"):
		return int(GameData.get_mandate(tag))
	if typeof(GameData) != TYPE_NIL and GameData.has_method("get_political_power"):
		return int(GameData.get_political_power(tag))
	return 0


static func start_row(province: Province, row: Dictionary, tag: String = "") -> Dictionary:
	var result := {"ok": false, "reason": "unavailable"}
	if province == null:
		return result
	var player := tag.strip_edges().to_upper()
	if player.is_empty():
		player = player_tag()
	if not is_player_owned(province, player):
		return {"ok": false, "reason": "Not your province"}
	var kind := str(row.get("kind", ""))
	if kind == "infrastructure":
		if typeof(InfrastructureDevelopmentManager) == TYPE_NIL:
			return {"ok": false, "reason": "Construction system unavailable"}
		if InfrastructureDevelopmentManager.has_method("try_start_infrastructure_investment"):
			var res: Dictionary = InfrastructureDevelopmentManager.try_start_infrastructure_investment(province.id, player)
			return {
				"ok": bool(res.get("success", false)),
				"reason": str(res.get("reason", "")),
				"eta_days": int(res.get("eta_days", 0)),
			}
		return {"ok": false, "reason": "Invest API missing"}
	var site_id := str(row.get("site_id", ""))
	if site_id.is_empty():
		return {"ok": false, "reason": str(row.get("reason", "Nothing to build"))}
	if typeof(InfrastructureDevelopmentManager) == TYPE_NIL or not InfrastructureDevelopmentManager.has_method("start_special_site_project"):
		return {"ok": false, "reason": "Site construction unavailable"}
	var proj: Variant = InfrastructureDevelopmentManager.start_special_site_project(province.id, site_id, player)
	if proj == null:
		var cost := int(row.get("cost_mandate", 0))
		var have_m := _mandate_have(player)
		if cost > have_m:
			return {"ok": false, "reason": format_need_mandate(cost, have_m)}
		var preview: Dictionary = {}
		if InfrastructureDevelopmentManager.has_method("can_start_project"):
			preview = InfrastructureDevelopmentManager.can_start_project(province.id, "special_site", player)
		var why := str(preview.get("reason", "Could not start construction"))
		return {"ok": false, "reason": unaffordable_reason_text(why, cost, player) if why != "" else why}
	return {"ok": true, "reason": "Construction queued", "site_id": site_id}
