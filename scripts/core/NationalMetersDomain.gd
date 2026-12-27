# scripts/core/NationalMetersDomain.gd
## Live Stab / War / Ascendancy / Mandate snapshot + tooltip breakdown.
## Prestige folds into Ascendancy; Political Power folds into Mandate.
class_name NationalMetersDomain
extends RefCounted

const MAJOR_TAGS: PackedStringArray = [
	"GER", "FRA", "ENG", "USA", "SOV", "ITA", "JAP", "CHI", "POL",
]
const LEDGER_CAP := 24
const SCENARIO_PATH := "res://data/scenarios/world_accurate.json"

static var _scenario_cache: Dictionary = {}
static var _scenario_loaded: bool = false


## Autoloads are not identifiers while this global class compiles (GameData depends on us).
static func _autoload(node_name: String) -> Node:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return null
	var tree := loop as SceneTree
	if tree.root == null:
		return null
	return tree.root.get_node_or_null(node_name)


static func _peace() -> Dictionary:
	var gd := _autoload("GameData")
	if gd == null:
		return {}
	var raw: Variant = gd.get("peace_state")
	if raw is Dictionary:
		return raw as Dictionary
	return {}


static func alias_pillar(pillar: String) -> String:
	var p := pillar.strip_edges().to_lower()
	match p:
		"prestige", "national_prestige", "prestige_gain", "world_standing":
			return "ascendancy"
		"political_power", "pp", "politicalpower":
			return "mandate"
		_:
			return p


static func is_prestige_alias(key: String) -> bool:
	return alias_pillar(key) == "ascendancy" and key.strip_edges().to_lower() != "ascendancy"


static func is_pp_alias(key: String) -> bool:
	return alias_pillar(key) == "mandate" and key.strip_edges().to_lower() != "mandate"


static func format_delta(amount: int) -> String:
	if amount > 0:
		return "+%d" % amount
	if amount < 0:
		return "%d" % amount
	return "0"


static func format_signed_float(amount: float, digits: int = 1) -> String:
	if amount > 0.0:
		return "%+.*f" % [digits, amount]
	if amount < 0.0:
		return "%.*f" % [digits, amount]
	return "0"


static func snapshot(tag: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		t = _player_tag()
	var stab := _stability_meter(t)
	var war := _war_support_meter(t)
	var asc := _ascendancy_meter(t)
	var mand := _mandate_meter(t)
	var wars := war_progress_snapshot(t)
	return {
		"tag": t,
		"stability": stab,
		"war_support": war,
		"ascendancy": asc,
		"mandate": mand,
		"at_war": bool(wars.get("visible", false)),
		"war_progress": wars,
	}


static func war_progress_snapshot(tag: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		t = _player_tag()
	var enemies: Array = _war_enemies(t)
	var rows: Array[Dictionary] = []
	var combined := 50.0
	var weight_sum := 0.0
	var weighted := 0.0
	for e in enemies:
		var foe := str(e).strip_edges().to_upper()
		if foe.is_empty():
			continue
		var our_push := _capitulation_progress(foe)
		var their_push := _capitulation_progress(t)
		var balance := clampf(50.0 + (our_push - their_push) * 50.0, 0.0, 100.0)
		var foe_name := _war_tag_name(foe)
		if foe_name.is_empty():
			foe_name = foe
		rows.append({
			"foe": foe,
			"foe_name": foe_name,
			"our_push": our_push,
			"their_push": their_push,
			"balance": balance,
		})
		weighted += balance
		weight_sum += 1.0
	if weight_sum > 0.0:
		combined = weighted / weight_sum
	var visible := not rows.is_empty()
	var tooltip := "Not at war."
	var foe_short := ""
	if visible:
		var lines: PackedStringArray = PackedStringArray(["War Progress (warscore balance)"])
		for row in rows:
			lines.append(
				"%s  %d  (us %.0f%% · them %.0f%%)"
				% [
					str(row.get("foe_name", row.get("foe", "?"))),
					int(round(float(row.get("balance", 50.0)))),
					float(row.get("our_push", 0.0)) * 100.0,
					float(row.get("their_push", 0.0)) * 100.0,
				]
			)
		lines.append("50 is even. Higher means we are winning the war.")
		tooltip = "\n".join(lines)
		var first_foe := str(rows[0].get("foe", "")).strip_edges().to_upper()
		if rows.size() == 1:
			foe_short = first_foe
		else:
			foe_short = "%s +%d" % [first_foe, rows.size() - 1]
	return {
		"visible": visible,
		"value": combined,
		"display": "%d" % int(round(combined)),
		"wars": rows,
		"foe_short": foe_short,
		"tooltip": tooltip,
	}


static func ascendancy_drawer_data(tag: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		t = _player_tag()
	var meter := _ascendancy_meter(t)
	var ranking := _ascendancy_ranking(t)
	var categories := _ascendancy_categories(t, meter)
	var recent := _recent_ledger(t, "ascendancy")
	return {
		"tag": t,
		"score": int(meter.get("value", 50)),
		"display": str(meter.get("display", "50")),
		"rank": int(ranking.get("rank", 0)),
		"ranked": int(ranking.get("ranked", 0)),
		"top": ranking.get("top", []),
		"categories": categories,
		"recent": recent,
		"tooltip": str(meter.get("tooltip", "")),
		"prestige_folded": true,
		"golden_age_threshold": 90,
		"note": "Prestige is folded into Ascendancy. Golden Age threshold: 90.",
	}


static func format_meter_tooltip(meter: Dictionary) -> String:
	var lines: PackedStringArray = PackedStringArray()
	var title := str(meter.get("label", "Meter"))
	var tag := str(meter.get("tag", ""))
	var display := str(meter.get("display", str(int(meter.get("value", 0)))))
	if tag.is_empty():
		lines.append("%s: %s" % [title, display])
	else:
		lines.append("%s (%s): %s" % [title, tag, display])
	var mods: Variant = meter.get("modifiers", [])
	if mods is Array and not (mods as Array).is_empty():
		lines.append("Breakdown:")
		for raw in mods as Array:
			if not (raw is Dictionary):
				continue
			var row: Dictionary = raw
			var amt := float(row.get("amount", 0.0))
			if is_zero_approx(amt) and str(row.get("category", "")) != "base":
				continue
			lines.append("  %s  %s" % [str(row.get("label", "?")), format_signed_float(amt, 1)])
			if str(row.get("label", "")) == "Temporary national effects":
				var named: Variant = meter.get("nmm_named", [])
				if named is Array:
					for nraw in named as Array:
						if not (nraw is Dictionary):
							continue
						var nrow: Dictionary = nraw
						lines.append("    %s  %s" % [
							str(nrow.get("label", "?")).strip_edges(),
							format_signed_float(float(nrow.get("amount", 0.0)), 1),
						])
	var trend := float(meter.get("trend", 0.0))
	var trend_label := str(meter.get("trend_label", ""))
	if not trend_label.is_empty():
		lines.append("Trend: %s" % trend_label)
	elif not is_zero_approx(trend):
		lines.append("Trend: %s / month" % format_signed_float(trend, 1))
	var band := str(meter.get("band", "")).strip_edges()
	if not band.is_empty():
		lines.append(band)
	if str(meter.get("id", "")) == "ascendancy":
		var recent: Variant = meter.get("recent", [])
		if not (recent is Array) or (recent as Array).is_empty():
			recent = _recent_ledger(tag, "ascendancy")
		if recent is Array and not (recent as Array).is_empty():
			lines.append("Recent changes:")
			var rows: Array = recent as Array
			var start := maxi(0, rows.size() - 5)
			var i := rows.size() - 1
			var shown := 0
			while i >= start and shown < 5:
				var rec: Variant = rows[i]
				i -= 1
				if not (rec is Dictionary):
					continue
				var rd: Dictionary = rec
				var delta := float(rd.get("delta", 0))
				var src := str(rd.get("source", "change")).replace("_", " ")
				var day := int(rd.get("day", 0))
				var date_bit := " (day %d)" % day if day > 0 else ""
				lines.append("  %s %s%s" % [format_signed_float(delta, 0), src, date_bit])
				shown += 1
	return "\n".join(lines)


static func merge_legacy_save_keys(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	if out.has("prestige") and out.get("prestige") is Dictionary:
		var prestige: Dictionary = out["prestige"]
		var asc: Dictionary = {}
		if out.get("ascendancy") is Dictionary:
			asc = (out["ascendancy"] as Dictionary).duplicate(true)
		for k in prestige.keys():
			var tag := str(k).to_upper()
			var folded := int(prestige[k])
			if asc.has(tag):
				asc[tag] = clampi(int(asc[tag]) + folded - 50, 0, 100)
			else:
				asc[tag] = clampi(folded, 0, 100)
		out["ascendancy"] = asc
	if out.has("political_power") and out.get("political_power") is Dictionary:
		var pp: Dictionary = out["political_power"]
		var mand: Dictionary = {}
		if out.get("mandate") is Dictionary:
			mand = (out["mandate"] as Dictionary).duplicate(true)
		for k2 in pp.keys():
			var tag2 := str(k2).to_upper()
			var folded2 := int(pp[k2])
			if not mand.has(tag2):
				mand[tag2] = clampi(folded2, 0, 100)
			else:
				mand[tag2] = clampi(maxi(int(mand[tag2]), folded2), 0, 100)
		out["mandate"] = mand
	return out


static func _player_tag() -> String:
	var lm := _autoload("LeaderManager")
	if lm != null and lm.has_method("get_player_country_tag"):
		var t := str(lm.call("get_player_country_tag")).strip_edges().to_upper()
		if not t.is_empty():
			return t
	return "GER"


static func _scenario_row(tag: String) -> Dictionary:
	_load_scenario()
	return _scenario_cache.get(tag, {}) as Dictionary


static func _load_scenario() -> void:
	if _scenario_loaded:
		return
	_scenario_loaded = true
	_scenario_cache = {}
	if not FileAccess.file_exists(SCENARIO_PATH):
		return
	var f := FileAccess.open(SCENARIO_PATH, FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return
	var countries: Variant = (parsed as Dictionary).get("countries", [])
	if not (countries is Array):
		return
	for entry in countries:
		if not (entry is Dictionary):
			continue
		var d := entry as Dictionary
		var tag := str(d.get("tag", "")).strip_edges().to_upper()
		if tag.is_empty():
			continue
		_scenario_cache[tag] = {
			"stability": float(d.get("stability", 65.0)),
			"war_support": float(d.get("war_support", 50.0)),
			"name": str(d.get("name", tag)),
		}


static func _pillar(tag: String, pillar: String, fallback: int = 50) -> int:
	var gd := _autoload("GameData")
	if gd == null:
		return fallback
	var key := alias_pillar(pillar)
	if gd.has_method("get_pillar"):
		return int(gd.call("get_pillar", tag, key))
	return fallback


static func _nmm_mod_raw(tag: String, key: String) -> float:
	var nmm := _autoload("NationalModifierManager")
	if nmm == null or not nmm.has_method("get_national_modifier"):
		return 0.0
	return float(nmm.call("get_national_modifier", tag, key))


static func _nmm_mod(tag: String, key: String) -> float:
	## NMM aliases prestige→ascendancy and PP→mandate. Do not add them twice.
	return _nmm_mod_raw(tag, key)


static func _spirit_mod(tag: String, key: String) -> Dictionary:
	var amount := 0.0
	var parts: Array[Dictionary] = []
	var nsm := _autoload("NationalSpiritManager")
	if nsm == null:
		return {"amount": 0.0, "parts": parts}
	var defs: Dictionary = {}
	if "spirit_definitions" in nsm and nsm.get("spirit_definitions") is Dictionary:
		defs = nsm.get("spirit_definitions")
	var ids: Array = []
	if nsm.has_method("ensure_country_spirits"):
		nsm.call("ensure_country_spirits", tag)
	if "country_spirits" in nsm and nsm.get("country_spirits") is Dictionary:
		var raw: Variant = (nsm.get("country_spirits") as Dictionary).get(tag, [])
		if raw is Array:
			ids = raw
	for sid_v in ids:
		var sid := str(sid_v)
		if not defs.has(sid):
			continue
		var def: Dictionary = defs[sid] as Dictionary
		var mods: Dictionary = def.get("modifiers", {}) if def.get("modifiers") is Dictionary else {}
		var hit := 0.0
		if mods.has(key):
			hit += float(mods[key])
		if key == "ascendancy" and mods.has("prestige"):
			hit += float(mods["prestige"])
		if key == "mandate" and mods.has("political_power"):
			hit += float(mods["political_power"])
		if is_zero_approx(hit):
			continue
		amount += hit
		parts.append({
			"category": "national_spirits",
			"label": str(def.get("name", sid)),
			"amount": hit,
		})
	return {"amount": amount, "parts": parts}


static func _agent_advisor_mod(tag: String, key: String) -> Dictionary:
	var amount := 0.0
	var parts: Array[Dictionary] = []
	var nmm := _autoload("NationalModifierManager")
	if nmm == null or not nmm.has_method("get_active_effects"):
		return {"amount": 0.0, "parts": parts}
	var effects: Variant = nmm.call("get_active_effects", tag)
	if not (effects is Array):
		return {"amount": 0.0, "parts": parts}
	for effect_v in effects as Array:
		if not (effect_v is Dictionary):
			continue
		var effect: Dictionary = effect_v
		var src := str(effect.get("source", "")).to_lower()
		var mods: Dictionary = effect.get("modifiers", {}) if effect.get("modifiers") is Dictionary else {}
		var hit := 0.0
		if mods.has(key):
			hit += float(mods[key])
		if key == "ascendancy" and mods.has("prestige"):
			hit += float(mods["prestige"])
		if key == "mandate" and mods.has("political_power"):
			hit += float(mods["political_power"])
		if is_zero_approx(hit):
			continue
		var is_agent := src.contains("agent") or src.contains("influence") or src.contains("advisor")
		if not is_agent:
			continue
		amount += hit
		var label := str(effect.get("source_detail", "")).strip_edges()
		if label.is_empty():
			label = str(effect.get("source", "Agent / advisor"))
		parts.append({
			"category": "agents",
			"label": label,
			"amount": hit,
		})
	return {"amount": amount, "parts": parts}


static func _at_war(tag: String) -> bool:
	return not _war_enemies(tag).is_empty()


static func _occupation_mod(tag: String) -> float:
	var peace := _peace()
	if peace.is_empty():
		return 0.0
	var hit := 0.0
	var riots: Variant = peace.get("active_riots", {})
	if riots is Dictionary:
		var row: Variant = (riots as Dictionary).get(tag, {})
		if row is Dictionary and not (row as Dictionary).is_empty():
			hit -= 4.0
		elif row is Array and not (row as Array).is_empty():
			hit -= 4.0
	var unrest: Variant = peace.get("occupation_unrest", {})
	if unrest is Dictionary and (unrest as Dictionary).has(tag):
		hit -= clampf(float((unrest as Dictionary)[tag]), 0.0, 12.0)
	return hit


static func _cohesion_stability_mod(tag: String) -> float:
	var gd := _autoload("GameData")
	if gd == null or not gd.has_method("get_pillar"):
		return 0.0
	var coh := float(gd.call("get_pillar", tag, "cohesion"))
	return (coh - 70.0) * 0.15


static func _trust_erosion_mod(tag: String) -> float:
	var te: Variant = _peace().get("trust_erosion", {})
	if te is Dictionary and (te as Dictionary).has(tag):
		return -float((te as Dictionary)[tag]) * 0.08
	return 0.0


static func _honors_prestige_mod(_tag: String) -> float:
	## Honors already apply as GameData Ascendancy pillar shifts.
	var gd := _autoload("GameData")
	if gd != null and gd.has_method("get_ascendancy"):
		return 0.0
	return 0.0


static func _war_script() -> GDScript:
	return load("res://scripts/core/WarStateDomain.gd") as GDScript


static func _cap_script() -> GDScript:
	return load("res://scripts/core/CapitulationDomain.gd") as GDScript


static func _war_enemies(tag: String) -> Array:
	var scr := _war_script()
	if scr == null:
		return []
	var raw: Variant = scr.call("enemies_of", tag)
	if raw is Array:
		return raw as Array
	return []


static func _war_tag_name(tag: String) -> String:
	var scr := _war_script()
	if scr == null:
		return tag
	return str(scr.call("tag_name", tag))


static func _capitulation_progress(tag: String) -> float:
	var scr := _cap_script()
	if scr == null:
		return 0.0
	return clampf(float(scr.call("progress", tag)), 0.0, 1.5)


static func _stability_meter(tag: String) -> Dictionary:
	var rec := _scenario_row(tag)
	var base := float(rec.get("stability", 65.0))
	var mods: Array[Dictionary] = []
	mods.append({"category": "base", "label": "National baseline", "amount": base})
	var spirits := _spirit_mod(tag, "stability")
	var agents := _agent_advisor_mod(tag, "stability")
	var nmm_other := _nmm_mod(tag, "stability") - float(agents.get("amount", 0.0))
	var coh := _cohesion_stability_mod(tag)
	var war_hit := -6.0 if _at_war(tag) else 0.0
	var occ := _occupation_mod(tag)
	var erosion := _trust_erosion_mod(tag)
	_append_parts(mods, spirits.get("parts", []))
	_append_parts(mods, agents.get("parts", []))
	if not is_zero_approx(nmm_other):
		mods.append({"category": "national_spirits", "label": "Temporary national effects", "amount": nmm_other})
	if not is_zero_approx(coh):
		mods.append({"category": "base", "label": "Public cohesion", "amount": coh})
	if not is_zero_approx(war_hit):
		mods.append({"category": "war", "label": "At war", "amount": war_hit})
	if not is_zero_approx(occ):
		mods.append({"category": "occupation", "label": "Occupation / unrest", "amount": occ})
	if not is_zero_approx(erosion):
		mods.append({"category": "occupation", "label": "Trust erosion", "amount": erosion})
	var total := 0.0
	for row in mods:
		total += float(row.get("amount", 0.0))
	var value := int(round(clampf(total, 0.0, 100.0)))
	var trend := erosion * 0.25 + (war_hit * 0.05)
	var band := "High stability — bonus industrial output and strong domestic cohesion."
	if value < 40:
		band = "Low stability — heightened unrest risk and reduced factory efficiency."
	elif value < 70:
		band = "Moderate stability — standard industrial output, compliance, and political cohesion."
	var meter := {
		"id": "stability",
		"label": "Stability",
		"tag": tag,
		"value": value,
		"display": "%d%%" % value,
		"base": base,
		"modifiers": mods,
		"trend": trend,
		"trend_label": "%s / month" % format_signed_float(trend, 1) if not is_zero_approx(trend) else "Stable",
		"band": band,
	}
	meter["nmm_named"] = _nmm_named_parts(tag, "stability")
	meter["tooltip"] = format_meter_tooltip(meter)
	return meter


static func _war_support_meter(tag: String) -> Dictionary:
	var rec := _scenario_row(tag)
	var base := float(rec.get("war_support", 50.0))
	var mods: Array[Dictionary] = []
	mods.append({"category": "base", "label": "National baseline", "amount": base})
	var spirits := _spirit_mod(tag, "war_support")
	var agents := _agent_advisor_mod(tag, "war_support")
	var nmm_other := _nmm_mod(tag, "war_support") - float(agents.get("amount", 0.0))
	var war_hit := 8.0 if _at_war(tag) else 0.0
	var occ := _occupation_mod(tag) * 0.5
	_append_parts(mods, spirits.get("parts", []))
	_append_parts(mods, agents.get("parts", []))
	if not is_zero_approx(nmm_other):
		mods.append({"category": "national_spirits", "label": "Temporary national effects", "amount": nmm_other})
	if not is_zero_approx(war_hit):
		mods.append({"category": "war", "label": "At war (mobilization)", "amount": war_hit})
	if not is_zero_approx(occ):
		mods.append({"category": "occupation", "label": "Occupation strain", "amount": occ})
	var total := 0.0
	for row in mods:
		total += float(row.get("amount", 0.0))
	var value := int(round(clampf(total, 0.0, 100.0)))
	var trend := (8.0 * 0.04) if _at_war(tag) else -0.2
	var band := "High war readiness — supports mobilization, war economy, and offensive resolve."
	if value < 30:
		band = "Low war support — public resistance to mobilization and offensive wars."
	elif value < 60:
		band = "Moderate war support — partial mobilization and defensive readiness."
	var meter := {
		"id": "war_support",
		"label": "War Support",
		"tag": tag,
		"value": value,
		"display": "%d%%" % value,
		"base": base,
		"modifiers": mods,
		"trend": trend,
		"trend_label": "%s / month" % format_signed_float(trend, 1),
		"band": band,
	}
	meter["tooltip"] = format_meter_tooltip(meter)
	return meter


static func _ascendancy_meter(tag: String) -> Dictionary:
	var base := float(_pillar(tag, "ascendancy", 50))
	var mods: Array[Dictionary] = []
	mods.append({"category": "base", "label": "Ascendancy (world standing)", "amount": base})
	var spirits := _spirit_mod(tag, "ascendancy")
	var agents := _agent_advisor_mod(tag, "ascendancy")
	var nmm_other := _nmm_mod(tag, "ascendancy") - float(agents.get("amount", 0.0))
	var honors := _honors_prestige_mod(tag)
	var war_hit := 2.0 if _at_war(tag) else 0.0
	var gain_rate := _nmm_mod_raw(tag, "prestige_gain")
	_append_parts(mods, spirits.get("parts", []))
	_append_parts(mods, agents.get("parts", []))
	var named_asc := _nmm_named_parts(tag, "ascendancy")
	if not named_asc.is_empty():
		_append_parts(mods, named_asc)
	elif not is_zero_approx(nmm_other):
		mods.append({"category": "national_spirits", "label": "Temporary national effects", "amount": nmm_other})
	if not is_zero_approx(honors):
		mods.append({"category": "agents", "label": "Honors / officer tradition", "amount": honors})
	if not is_zero_approx(war_hit):
		mods.append({"category": "war", "label": "Wartime standing", "amount": war_hit})
	var total := 0.0
	for row in mods:
		total += float(row.get("amount", 0.0))
	var value := int(round(clampf(total, 0.0, 100.0)))
	var trend := gain_rate + float(agents.get("amount", 0.0)) * 0.05
	var band := "The world respects and fears this nation. Prestige is folded into this score. Golden Age threshold: 90."
	if value < 35:
		band = "Low Ascendancy — limited diplomatic weight and weaker agent quality. Prestige is folded into this score. Golden Age threshold: 90."
	elif value < 90:
		band = "Moderate Ascendancy — standard world standing. Prestige is folded into this score. Golden Age threshold: 90."
	else:
		band = "Golden Age range — Prestige is folded into this score. Threshold is 90."
	var meter := {
		"id": "ascendancy",
		"label": "Ascendancy",
		"tag": tag,
		"value": value,
		"display": str(value),
		"base": base,
		"modifiers": mods,
		"trend": trend,
		"trend_label": "%s / month" % format_signed_float(trend, 1) if not is_zero_approx(trend) else "Stable",
		"band": band,
	}
	meter["recent"] = _recent_ledger(tag, "ascendancy")
	meter["tooltip"] = format_meter_tooltip(meter)
	return meter


static func _mandate_meter(tag: String) -> Dictionary:
	var base := float(_pillar(tag, "mandate", 50))
	var mods: Array[Dictionary] = []
	mods.append({"category": "base", "label": "Mandate (political currency)", "amount": base})
	var spirits := _spirit_mod(tag, "mandate")
	var agents := _agent_advisor_mod(tag, "mandate")
	var nmm_other := _nmm_mod(tag, "mandate") - float(agents.get("amount", 0.0))
	_append_parts(mods, spirits.get("parts", []))
	_append_parts(mods, agents.get("parts", []))
	if not is_zero_approx(nmm_other):
		mods.append({"category": "national_spirits", "label": "Temporary national effects", "amount": nmm_other})
	# Mandate is the spendable stockpile (pillar). Extra mods are trend, not extra cash.
	var value := int(round(clampf(base, 0.0, 100.0)))
	var recent := _recent_ledger(tag, "mandate")
	var trend := 0.0
	for row2 in recent:
		trend += float(row2.get("delta", 0))
	if recent.size() > 0:
		trend /= float(recent.size())
	var band := "Spend Mandate on decisions, construction, and national actions. Political Power is this currency."
	if value < 20:
		band = "Mandate is tight — few political actions or construction starts until it recovers."
	elif value >= 80:
		band = "High Mandate — room to push laws, investments, and diplomatic initiatives."
	var meter := {
		"id": "mandate",
		"label": "Mandate",
		"tag": tag,
		"value": value,
		"display": str(value),
		"base": base,
		"modifiers": mods,
		"trend": trend,
		"trend_label": "%s recent avg" % format_signed_float(trend, 1) if not recent.is_empty() else "No recent spend",
		"band": band,
	}
	meter["tooltip"] = format_meter_tooltip(meter)
	return meter


static func _nmm_named_parts(tag: String, key: String) -> Array[Dictionary]:
	var parts: Array[Dictionary] = []
	var nmm := _autoload("NationalModifierManager")
	if nmm == null or not nmm.has_method("get_active_effects"):
		return parts
	var effects: Variant = nmm.call("get_active_effects", tag)
	if not (effects is Array):
		return parts
	for effect_v in effects as Array:
		if not (effect_v is Dictionary):
			continue
		var effect: Dictionary = effect_v
		var src := str(effect.get("source", "")).to_lower()
		if src.contains("agent") or src.contains("influence") or src.contains("advisor"):
			continue
		var mods: Dictionary = effect.get("modifiers", {}) if effect.get("modifiers") is Dictionary else {}
		var hit := 0.0
		if mods.has(key):
			hit += float(mods[key])
		if key == "ascendancy" and mods.has("prestige"):
			hit += float(mods["prestige"])
		if key == "mandate" and mods.has("political_power"):
			hit += float(mods["political_power"])
		if is_zero_approx(hit):
			continue
		var label := str(effect.get("source_detail", "")).strip_edges()
		if label.is_empty():
			label = str(effect.get("name", "")).strip_edges()
		if label.is_empty():
			label = str(effect.get("source", "")).replace("_", " ").strip_edges()
		if label.is_empty():
			label = str(effect.get("effect_id", "Temporary effect")).replace("_", " ")
		parts.append({
			"category": "national_spirits",
			"label": "  %s" % label,
			"amount": hit,
		})
	return parts


static func _append_parts(mods: Array[Dictionary], parts: Variant) -> void:
	if not (parts is Array):
		return
	for p in parts as Array:
		if p is Dictionary:
			mods.append(p)


static func _ascendancy_ranking(tag: String) -> Dictionary:
	var scores: Array[Dictionary] = []
	var seen: Dictionary = {}
	for t in MAJOR_TAGS:
		seen[t] = true
		scores.append({"tag": t, "score": _pillar(t, "ascendancy", 50)})
	var peace := _peace()
	if not peace.is_empty():
		var raw: Variant = peace.get("ascendancy", {})
		if raw is Dictionary:
			for k in (raw as Dictionary).keys():
				var tt := str(k).to_upper()
				if seen.has(tt):
					continue
				seen[tt] = true
				scores.append({"tag": tt, "score": int((raw as Dictionary)[k])})
	scores.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if int(a.get("score", 0)) == int(b.get("score", 0)):
			return str(a.get("tag", "")) < str(b.get("tag", ""))
		return int(a.get("score", 0)) > int(b.get("score", 0))
	)
	var rank := 0
	var i := 1
	for row in scores:
		if str(row.get("tag", "")) == tag:
			rank = i
			break
		i += 1
	if rank == 0:
		rank = scores.size() + 1
		scores.append({"tag": tag, "score": _pillar(tag, "ascendancy", 50)})
	var top: Array[Dictionary] = []
	for j in range(mini(5, scores.size())):
		top.append(scores[j])
	return {"rank": rank, "ranked": scores.size(), "top": top}


static func _ascendancy_categories(tag: String, meter: Dictionary) -> Array[Dictionary]:
	var buckets := {
		"diplomatic": 0.0,
		"military": 0.0,
		"scientific": 0.0,
		"agents": 0.0,
		"other": 0.0,
	}
	var mods: Variant = meter.get("modifiers", [])
	if mods is Array:
		for raw in mods as Array:
			if not (raw is Dictionary):
				continue
			var cat := str((raw as Dictionary).get("category", "other"))
			var amt := float((raw as Dictionary).get("amount", 0.0))
			var label := str((raw as Dictionary).get("label", "")).to_lower()
			if cat == "agents" or label.contains("agent"):
				buckets["agents"] = float(buckets["agents"]) + amt
			elif cat == "war" or label.contains("war") or label.contains("victory"):
				buckets["military"] = float(buckets["military"]) + amt
			elif label.contains("space") or label.contains("tech") or label.contains("science"):
				buckets["scientific"] = float(buckets["scientific"]) + amt
			elif cat == "base":
				pass
			elif cat == "national_spirits" or label.contains("treaty") or label.contains("sphere"):
				buckets["diplomatic"] = float(buckets["diplomatic"]) + amt
			else:
				buckets["other"] = float(buckets["other"]) + amt
	for row in _recent_ledger(tag, "ascendancy"):
		var src := str(row.get("source", "")).to_lower()
		var d := float(row.get("delta", 0))
		if src.contains("agent"):
			buckets["agents"] = float(buckets["agents"]) + d
		elif src.contains("space") or src.contains("tech"):
			buckets["scientific"] = float(buckets["scientific"]) + d
		elif src.contains("war") or src.contains("victory") or src.contains("infra"):
			buckets["military"] = float(buckets["military"]) + d
		elif src.contains("versailles") or src.contains("sphere") or src.contains("anschluss"):
			buckets["diplomatic"] = float(buckets["diplomatic"]) + d
	var out: Array[Dictionary] = [
		{"id": "diplomatic", "label": "Diplomatic", "amount": buckets["diplomatic"]},
		{"id": "military", "label": "Military", "amount": buckets["military"]},
		{"id": "scientific", "label": "Scientific", "amount": buckets["scientific"]},
		{"id": "agents", "label": "Agents / honors", "amount": buckets["agents"]},
		{"id": "other", "label": "Other", "amount": buckets["other"]},
	]
	return out


static func _recent_ledger(tag: String, pillar: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var raw: Variant = _peace().get("meter_ledger", [])
	if not (raw is Array):
		return out
	var want := alias_pillar(pillar)
	for item in raw as Array:
		if not (item is Dictionary):
			continue
		var row: Dictionary = item
		if str(row.get("tag", "")).to_upper() != tag:
			continue
		if alias_pillar(str(row.get("pillar", ""))) != want:
			continue
		out.append(row)
	if out.size() > 8:
		out = out.slice(out.size() - 8, out.size())
	return out


static func append_ledger(tag: String, pillar: String, amount: int, source: String) -> void:
	var gd := _autoload("GameData")
	if gd == null:
		return
	var peace: Dictionary = _peace()
	if not peace.has("meter_ledger") or not (peace["meter_ledger"] is Array):
		peace["meter_ledger"] = []
	var day := 0
	var tm := _autoload("TimeManager")
	if tm != null and "total_days_elapsed" in tm:
		day = int(tm.get("total_days_elapsed"))
	var ledger: Array = peace["meter_ledger"]
	ledger.append({
		"tag": tag.strip_edges().to_upper(),
		"pillar": alias_pillar(pillar),
		"delta": amount,
		"source": source,
		"day": day,
	})
	while ledger.size() > LEDGER_CAP:
		ledger.remove_at(0)
	peace["meter_ledger"] = ledger
	gd.set("peace_state", peace)
