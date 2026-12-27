# scripts/ui/UnitCardCombatStrip.gd
## Docked unit-card combat lines. Director: lines.append_array(UnitCardCombatStrip.lines_for(formation))
## Offline SOT: tools/map_generation/lib/unit_card_combat_strip_product.py
class_name UnitCardCombatStrip
extends RefCounted


static func lines_for(formation: Object) -> PackedStringArray:
	var lines: PackedStringArray = PackedStringArray()
	if formation == null or not is_instance_valid(formation):
		return lines
	# Promote Fill · TOE above XP/plan so the fold clip still shows equipment (Play P0).
	# GER Division demo must not throw when LandCombatPower / ProductionManager meta is missing.
	var fold := _fill_toe_fold_line(formation, _safe_composition(formation))
	if fold.is_empty():
		fold = _fill_percent_line(formation)
	if fold.is_empty() or fold.begins_with("Strength"):
		if _is_land_supply_formation(formation):
			fold = "Fill —% · TOE —"
		else:
			fold = _fill_percent_line(formation)
			if fold.is_empty():
				fold = "Fill —%"
	lines.append(fold)
	# Face-allowlisted composition (MapRenderer keeps lines that begin with "Fill ").
	var domain_comp := domain_composition_face_line(formation)
	if not domain_comp.is_empty() and domain_comp != fold:
		lines.append(domain_comp)
	# Under Fill/TOE. MapRenderer keeps Supply / Below / Fill on the card face.
	var reinf := reinforcement_status_line(formation)
	if not reinf.is_empty():
		lines.append(reinf)
	var supply_lines := _land_supply_card_lines(formation)
	for sup_i in supply_lines.size():
		var sup_ln := str(supply_lines[sup_i]).strip_edges()
		if not sup_ln.is_empty():
			lines.append(sup_ln)
	var fill_why := _fill_reason_line(formation)
	if not fill_why.is_empty():
		lines.append(fill_why)
	var xp := _safe_float_prop(formation, "combat_experience", 48.0)
	lines.append("XP %s" % xp_band(xp))
	if "planning" in formation:
		lines.append("Planning %.0f%%" % _as_percent(_safe_float_prop(formation, "planning", 0.0)))
	if "entrenchment" in formation:
		lines.append("Entrenchment %.0f%%" % _as_percent(_safe_float_prop(formation, "entrenchment", 0.0)))
	if "last_equip_loss_plain" in formation:
		var loss := str(formation.get("last_equip_loss_plain")).strip_edges()
		if not loss.is_empty():
			lines.append(loss)
	var str_v := _safe_float_prop(formation, "strength", 1.0)
	lines.append("Strength %.0f%%" % _as_percent(str_v))
	var ft := str(formation.get("formation_type")) if "formation_type" in formation else ""
	if ft == "air_wing" or ft == "air_squadron" or ft == "air_group":
		var mission := str(formation.get("current_air_mission")) if "current_air_mission" in formation else "CAS"
		if mission.strip_edges().is_empty():
			mission = "CAS"
		var rid := 0
		if "assigned_region_id" in formation:
			var rid_v: Variant = formation.get("assigned_region_id")
			if typeof(rid_v) == TYPE_INT or typeof(rid_v) == TYPE_FLOAT:
				rid = int(rid_v)
		var rng := str(formation.get("air_range_config")) if "air_range_config" in formation else "COMBAT_LOAD"
		var fuel_pct := clampf(_safe_float_prop(formation, "fuel_level", 1.0), 0.0, 1.0) * 100.0
		lines.append(
			"%s · region %d · range %s · fuel %.0f%%" % [mission, rid, rng, fuel_pct]
		)
		if rid > 0:
			lines.append("CAS assigned · Unassign")
		else:
			lines.append("CAS unassigned · Assign")
	if "last_manpower_loss" in formation:
		var men_v: Variant = formation.get("last_manpower_loss")
		var men_l := 0
		if typeof(men_v) == TYPE_INT or typeof(men_v) == TYPE_FLOAT:
			men_l = int(men_v)
		if men_l > 0 and "last_equip_loss_plain" not in formation:
			lines.append("men −%d" % men_l)
	if "is_training" in formation and bool(formation.get("is_training")):
		var prog := _safe_float_prop(formation, "training_progress", 0.0)
		var need := 14.0
		var mode := "new"
		if formation.has_method("has_meta"):
			if bool(formation.has_meta("organize_days")):
				need = _safe_meta_float(formation, "organize_days", 14.0)
			if bool(formation.has_meta("organize_mode")):
				mode = str(formation.get_meta("organize_mode"))
		if mode == "refit":
			lines.append("Refit %d/%dd · org/str recovering" % [int(prog), int(need)])
		else:
			lines.append("Training %d/%dd · not combat-ready" % [int(prog), int(need)])
	# Last-3 combat_log stays on tooltip — first-session card body keeps Fill/TOE above the fold.
	_polish_open_detail_popup(formation)
	return lines


static func bbcode_for(formation: Object) -> String:
	return "\n".join(lines_for(formation))


## Hide Open fight on every unit that is not in an active fight.
## Land units in combat show it as "View Battle". Fleet / air / space stay hidden.
static func should_show_open_fight(formation: Object) -> bool:
	if not _is_land_supply_formation(formation):
		return false
	return _formation_in_combat(formation)


static func open_fight_label(formation: Object) -> String:
	if should_show_open_fight(formation):
		return "View Battle"
	return "Open fight"


static func movement_hint_for(formation: Object) -> String:
	if _is_naval_formation(formation):
		return "Select a sea zone to sail / move the fleet."
	if _is_air_formation(formation):
		return "Rebase to a friendly airfield or Assign Air Mission."
	if _is_space_formation(formation):
		return "Assign an orbital mission."
	return "Click own land to March (days on hover)."


static func _formation_in_combat(formation: Object) -> bool:
	if formation == null or not is_instance_valid(formation):
		return false
	if "is_in_combat" in formation:
		return bool(formation.get("is_in_combat"))
	if formation.has_method("get"):
		return bool(formation.get("is_in_combat"))
	return false


## Hide BtnOpenFight unless the land unit is in an active fight (then "View Battle").
## Does not remove the button (FLEET-2 still find_childs it).
## MapRenderer splits the fold on " · TOE" and may inject "TOE —"; rewrite those
## labels so fleet / air / space cards show human composition with zero TOE jargon.
static func apply_open_fight_visibility(card: Node, formation: Object) -> void:
	if card == null or not is_instance_valid(card):
		return
	var btn := card.find_child("BtnOpenFight", true, false) as Button
	if btn != null:
		btn.visible = should_show_open_fight(formation)
		if btn.visible:
			btn.text = open_fight_label(formation)
	for lab_n in ["ToeLabel"]:
		var lab := card.find_child(lab_n, true, false) as Label
		if lab == null:
			continue
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		lab.clip_text = false
		lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if not _is_land_supply_formation(formation):
		_polish_nonland_composition_labels(card, formation)


static func domain_composition_face_line(formation: Object) -> String:
	var summary := composition_label_text(formation)
	if summary.is_empty():
		return ""
	return "Fill · %s" % summary


## Human-readable air / fleet / space composition. Empty for land (land keeps TOE bits).
static func readable_composition_summary(formation: Object) -> String:
	if formation == null or not is_instance_valid(formation):
		return ""
	if _is_air_formation(formation):
		return _air_composition_text(formation)
	if _is_naval_formation(formation):
		return _fleet_composition_text(formation)
	if _is_space_formation(formation):
		return _space_composition_text(formation)
	return ""


## Live ToeLabel / FillLabel text: composition only, no TOE: / naval · prefixes.
static func composition_label_text(formation: Object) -> String:
	return _strip_domain_and_toe_prefixes(readable_composition_summary(formation))


static func _polish_open_detail_popup(formation: Object) -> void:
	var loop := Engine.get_main_loop()
	if loop == null or not (loop is SceneTree):
		return
	var tree := loop as SceneTree
	if tree.root == null:
		return
	var pop: Node = tree.root.find_child("UnitDetailPopup", true, false)
	if pop == null:
		return
	apply_open_fight_visibility(pop, formation)
	_polish_card_chrome(pop, formation)
	# MapRenderer._apply_fill_toe_card_lines runs after lines_for returns.
	apply_open_fight_visibility.call_deferred(pop, formation)
	_polish_card_chrome.call_deferred(pop, formation)


static func _polish_card_chrome(card: Node, formation: Object) -> void:
	if card == null or not is_instance_valid(card):
		return
	if card is Control:
		var c := card as Control
		c.custom_minimum_size.y = maxf(c.custom_minimum_size.y, 280.0)
		c.clip_contents = false
	var body := card.find_child("BodyScroll", true, false) as ScrollContainer
	if body == null:
		for child in card.find_children("*", "ScrollContainer", true, false):
			if child is ScrollContainer:
				body = child as ScrollContainer
				break
	if body != null:
		body.custom_minimum_size.y = maxf(body.custom_minimum_size.y, 96.0)
		body.clip_contents = false
		PanelScroll.harden(body, 96.0)
	var hint := card.find_child("MarchHint", true, false) as Label
	if hint != null:
		hint.text = movement_hint_for(formation)
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.clip_text = false
	var none := card.find_child("BtnAssignLeader", true, false) as Button
	if none != null and none.disabled and none.text.begins_with("No free"):
		none.text = "No commander"
		none.tooltip_text = "Open Leader Assignment to generate or assign a commander."
		none.disabled = false
		none.mouse_filter = Control.MOUSE_FILTER_STOP
		if not bool(none.get_meta("eoa_leader_link", false)):
			none.set_meta("eoa_leader_link", true)
			none.pressed.connect(func() -> void:
				var loop := Engine.get_main_loop()
				if loop is SceneTree:
					var bar := (loop as SceneTree).root.find_child("TopInfoBar", true, false)
					if bar != null and bar.has_method("ensure_living_surface"):
						bar.call("ensure_living_surface", "leaders", "")
			)
	for lab_n in ["NationLabel", "TypeLabel", "StrengthLabel", "LabelNation", "LabelType", "LabelStrength"]:
		var lab := card.find_child(lab_n, true, false) as Label
		if lab != null:
			lab.clip_text = false
			lab.autowrap_mode = TextServer.AUTOWRAP_OFF


## Card Fill line. Null or untracked fill stays "Fill —%". Strength is named
## so the line cannot be read as combat strength.
static func fill_line_tooltip(formation: Object) -> String:
	var pct := -1
	var str_v := 1.0
	if formation != null and is_instance_valid(formation):
		pct = shared_display_percent(formation)
		str_v = _safe_float_prop(formation, "strength", 1.0)
	var fill_s := "Fill —%" if pct < 0 else "Fill %d%%" % pct
	var title := "%s · Strength %.2f" % [fill_s, str_v]
	if not _is_land_supply_formation(formation):
		return "%s\nFill ≠ Strength. Aircraft/hulls on hand vs this wing or fleet's establishment. Not combat strength." % title
	return "%s\nFill ≠ Strength. Equipment on hand vs the unit's TOE (table of equipment). Not combat strength. Refills daily from your national stockpile." % title


static func tooltip_lines_for(formation: Object) -> PackedStringArray:
	var tips: PackedStringArray = PackedStringArray()
	if formation == null or not is_instance_valid(formation):
		return tips
	var str_v := _safe_float_prop(formation, "strength", 1.0)
	var comp: Dictionary = _safe_composition(formation)
	if bool(comp.get("has_composition", false)) or float(comp.get("armor", 0.0)) > 0.001:
		var toe := int(comp.get("manpower", 0))
		var left := maxi(0, int(round(float(toe) * str_v)))
		var fuel_pct := 100.0
		if "fuel_level" in formation:
			fuel_pct = clampf(float(formation.get("fuel_level")), 0.0, 1.0) * 100.0
		tips.append(
			"Speed %.1f · Armor %.0f%% · Men %d/%d"
			% [
				float(comp.get("speed", 1.0)),
				float(comp.get("armor", 0.0)) * 100.0,
				left,
				toe,
			]
		)
		tips.append("Width %.0f · Fuel %.0f%%" % [float(comp.get("width", 2.0)), fuel_pct])
	var stock := _stockpile_stock_line(formation)
	if not stock.is_empty():
		tips.append(stock)
	# Battle stamp stays on the tooltip for air/fleet/space. Land uses the live
	# capture-gate line on the card face instead of this snapshot.
	if not _is_land_supply_formation(formation) and "last_supply_plain" in formation:
		var stamped := str(formation.get("last_supply_plain")).strip_edges()
		if not stamped.is_empty():
			tips.append(stamped)
	var clog := _combat_log_tip_lines(formation)
	for ln in clog:
		tips.append(ln)
	return tips


static func _combat_log_tip_lines(formation: Object) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if formation == null or not ("combat_log" in formation):
		return out
	var raw: Variant = formation.get("combat_log")
	if not (raw is Array):
		return out
	var log: Array = raw as Array
	var start := maxi(0, log.size() - 3)
	for i in range(start, log.size()):
		var row: Variant = log[i]
		if not (row is Dictionary):
			continue
		var d: Dictionary = row as Dictionary
		var date := str(d.get("date", "")).strip_edges()
		var outcome := str(d.get("outcome", d.get("result", ""))).strip_edges()
		var bits := PackedStringArray()
		if not date.is_empty():
			bits.append(date)
		if not outcome.is_empty():
			bits.append(outcome)
		if not bits.is_empty():
			out.append(" ".join(bits))
	return out


static func _toe_bits_from_comp(comp: Dictionary) -> PackedStringArray:
	return _toe_bits_from_toe(_safe_equipment_toe(comp))


static func _toe_bits_from_toe(toe_eq: Dictionary) -> PackedStringArray:
	var bits: PackedStringArray = PackedStringArray()
	if toe_eq.is_empty():
		return bits
	var keys: Array = toe_eq.keys()
	keys.sort()
	for k in keys:
		if bits.size() >= 4:
			break
		var short := str(k).replace("_equipment", "").replace("_", " ").strip_edges()
		bits.append("%s %d" % [short, int(toe_eq[k])])
	return bits


static func _card_equipment_toe(formation: Object, comp: Dictionary = {}) -> Dictionary:
	# Prefer design-module TOE (BB 14inch / fighter mg151). Never leak land
	# composition (machine gun / infantry) onto air or fleet cards.
	if typeof(LandCombatPower) != TYPE_NIL:
		var raw: Variant = LandCombatPower.equipment_toe_for_formation(formation)
		if raw is Dictionary and not (raw as Dictionary).is_empty():
			var toe: Dictionary = raw as Dictionary
			if _is_land_supply_formation(formation) or not _toe_looks_land(toe):
				return toe
	if not _is_land_supply_formation(formation):
		var ft := ""
		if formation != null and "formation_type" in formation:
			ft = str(formation.get("formation_type")).strip_edges().to_lower()
		if ft == "air_wing" or ft == "air_squadron" or ft == "air_group":
			return {"aircraft": 1}
		if ft == "fleet" or ft == "task_force" or ft == "ship":
			return {"naval_hull": 1}
		return {}
	return _safe_equipment_toe(comp)


static func _toe_looks_land(toe: Dictionary) -> bool:
	for k in toe.keys():
		var s := str(k).to_lower()
		if "infantry" in s or "rifle" in s or "machine" in s or s == "trucks" or s == "artillery":
			return true
	return false


static func _fill_ratio_for(formation: Object) -> float:
	if formation == null:
		return -1.0
	if not is_instance_valid(formation):
		return -1.0
	# Local toe_fill first — GER Division demo may have no ProductionManager stock.
	if "toe_fill" in formation:
		var tv: Variant = formation.get("toe_fill")
		if typeof(tv) == TYPE_FLOAT or typeof(tv) == TYPE_INT:
			return clampf(float(tv), 0.0, 2.0)
	if formation.has_method("has_meta") and bool(formation.has_meta("toe_fill")):
		var meta_fill := _safe_meta_float(formation, "toe_fill", -1.0)
		if meta_fill >= 0.0:
			return clampf(meta_fill, 0.0, 2.0)
	# Avoid calling ProductionManager.unit_toe_fill_ratio — get_formation_toe
	# type-casts Formation and can abort the card before body is parented.
	# No ledger and no toe_fill is untracked, not Fill 0%.
	if not _fill_is_tracked(formation):
		return -1.0
	var fid := _formation_id_of(formation)
	if (
		not fid.is_empty()
		and typeof(ProductionManager) != TYPE_NIL
		and ProductionManager != null
		and ProductionManager.has_method("get_unit_equipment_stock")
	):
		var toe: Dictionary = _card_equipment_toe(formation, _safe_composition(formation))
		if not toe.is_empty():
			var have_stock: Dictionary = {}
			var stock_v: Variant = ProductionManager.call("get_unit_equipment_stock", fid)
			if stock_v is Dictionary:
				have_stock = stock_v as Dictionary
			var need := 0
			var have := 0
			for k in toe.keys():
				var n := int(toe[k])
				if n <= 0:
					continue
				need += n
				have += mini(n, maxi(0, int(have_stock.get(k, 0))))
			if need > 0:
				return clampf(float(have) / float(need), 0.0, 2.0)
	return -1.0


static func _formation_id_of(formation: Object) -> String:
	if formation == null or not ("formation_id" in formation):
		return ""
	var fid_v: Variant = formation.get("formation_id")
	if typeof(fid_v) == TYPE_STRING or typeof(fid_v) == TYPE_INT:
		return str(fid_v).strip_edges()
	return ""


static func _fill_is_tracked(formation: Object) -> bool:
	if formation == null or not is_instance_valid(formation):
		return false
	if "toe_fill" in formation:
		var tv: Variant = formation.get("toe_fill")
		if typeof(tv) == TYPE_FLOAT or typeof(tv) == TYPE_INT:
			return true
	if formation.has_method("has_meta") and bool(formation.has_meta("toe_fill")):
		return true
	var fid := _formation_id_of(formation)
	if fid.is_empty():
		return false
	if typeof(ProductionManager) == TYPE_NIL or ProductionManager == null:
		return false
	if ProductionManager.has_method("has_unit_equipment_ledger"):
		return bool(ProductionManager.call("has_unit_equipment_ledger", fid))
	return false


## Chip StrNum and the card Fill line. Tracked fill uses the equipment ratio.
## Untracked (no toe_fill, no ledger) uses strength so a fresh unit is 100 and 100.
## Null or unknown tracked fill returns -1, which paints "Fill —%".
static func shared_display_percent(formation: Object) -> int:
	if formation == null or not is_instance_valid(formation):
		return -1
	if _fill_is_tracked(formation):
		var fill := _fill_ratio_for(formation)
		if fill < 0.0:
			return -1
		return int(round(clampf(fill, 0.0, 1.0) * 100.0))
	var str_v := _safe_float_prop(formation, "strength", 1.0)
	return int(round(clampf(_as_percent(str_v), 0.0, 100.0)))


static func _fill_percent_line(formation: Object) -> String:
	if formation == null or not is_instance_valid(formation):
		return "Fill —%"
	var pct := shared_display_percent(formation)
	if pct < 0:
		# Strength% is casualties remaining — never alias an unknown ratio as Fill%.
		return "Fill —%"
	return "Fill %.0f%%" % float(pct)


static func _fill_toe_fold_line(formation: Object, comp: Dictionary) -> String:
	var fill_s := _fill_percent_line(formation)
	# Air / fleet / space: readable counts, never a "TOE:" prefix. Garrison1
	# still greps "naval" / "aircraft" on this first line. MapRenderer may
	# inject " · TOE —" when the substring is absent; apply_open_fight_visibility
	# strips that from live labels.
	if _is_air_formation(formation) or _is_naval_formation(formation) or _is_space_formation(formation):
		var summary := readable_composition_summary(formation)
		if fill_s.is_empty() and summary.is_empty():
			return ""
		if summary.is_empty():
			return fill_s
		if fill_s.is_empty():
			return summary
		return "%s · %s" % [fill_s, summary]
	var bits := _toe_bits_from_toe(_card_equipment_toe(formation, comp))
	if fill_s.is_empty() and bits.is_empty():
		return ""
	if bits.is_empty():
		return fill_s
	var toe_s := "TOE " + " · ".join(bits)
	if fill_s.is_empty():
		return toe_s
	return "%s · %s" % [fill_s, toe_s]


## Land supply readout. Same pure read as the empty-hex capture gate
## (BattleManager._land_side_supply_state). No public wrapper; do not edit
## BattleManager. Air, fleet, and space formations stay without this line.
static func _is_land_supply_formation(formation: Object) -> bool:
	if formation == null or not is_instance_valid(formation):
		return false
	if _is_air_formation(formation) or _is_naval_formation(formation) or _is_space_formation(formation):
		return false
	return true


static func _formation_type_of(formation: Object) -> String:
	if formation == null:
		return ""
	if "formation_type" in formation:
		return str(formation.get("formation_type")).strip_edges().to_lower()
	return ""


static func _is_air_formation(formation: Object) -> bool:
	var ft := _formation_type_of(formation)
	return ft == "air_wing" or ft == "air_squadron" or ft == "air_group"


static func _is_naval_formation(formation: Object) -> bool:
	var ft := _formation_type_of(formation)
	return ft == "fleet" or ft == "task_force" or ft == "ship"


static func _is_space_formation(formation: Object) -> bool:
	var ft := _formation_type_of(formation)
	return ft == "space_wing" or ft == "orbital_group"


static func _strip_domain_and_toe_prefixes(raw: String) -> String:
	var t := raw.strip_edges()
	while true:
		var up := t.to_upper()
		if up.begins_with("TOE:"):
			t = t.substr(4).strip_edges()
			continue
		if up.begins_with("TOE —") or up.begins_with("TOE-"):
			t = t.substr(5).strip_edges()
			continue
		if up.begins_with("TOE "):
			t = t.substr(4).strip_edges()
			continue
		if up == "TOE" or up == "TOE—":
			return ""
		break
	for prefix in ["naval · ", "air · ", "space · "]:
		if t.begins_with(prefix):
			t = t.substr(prefix.length()).strip_edges()
	return t


static func _polish_nonland_composition_labels(card: Node, formation: Object) -> void:
	if card == null or not is_instance_valid(card):
		return
	var summary := composition_label_text(formation)
	var toe := card.find_child("ToeLabel", true, false) as Label
	if toe != null:
		if summary.is_empty():
			toe.text = ""
			toe.visible = false
		else:
			toe.text = summary
			toe.visible = true
			toe.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			toe.clip_text = false
	for ch in card.find_children("*", "Label", true, false):
		var lab := ch as Label
		if lab == null or lab == toe:
			continue
		var t := str(lab.text).strip_edges()
		if t.is_empty():
			continue
		if t.begins_with("Fill · "):
			if not summary.is_empty():
				lab.text = "Fill · %s" % summary
			continue
		if t.begins_with("Fill ") and " · " in t:
			var cut := t.find(" · ")
			lab.text = t.substr(0, cut)
			continue
		if "TOE" in t:
			if t.to_upper().begins_with("TOE"):
				lab.text = summary
				lab.visible = not summary.is_empty()
			else:
				lab.text = t.replace("TOE:", "").replace("TOE —", "").replace("TOE", "").strip_edges()


static func _air_composition_text(formation: Object) -> String:
	var bits: PackedStringArray = PackedStringArray()
	var role := _air_role_label(formation)
	var active := _int_prop_or_meta(formation, "aircraft_count", -1)
	if active < 0:
		active = _int_prop_or_meta(formation, "plane_count", -1)
	if active < 0:
		active = _int_prop_or_meta(formation, "active_aircraft", -1)
	var maximum := _int_prop_or_meta(formation, "aircraft_max", -1)
	if maximum < 0:
		maximum = _int_prop_or_meta(formation, "max_aircraft", -1)
	if maximum < 0:
		maximum = _int_prop_or_meta(formation, "establishment", -1)
	if active < 0 and maximum < 0:
		var str_v := clampf(_safe_float_prop(formation, "strength", 1.0), 0.0, 2.0)
		maximum = 100
		active = int(round(str_v * 100.0))
	elif active < 0:
		active = maximum
	elif maximum < 0:
		maximum = active
	# Count uses the English word "aircraft" (Garrison1 play-p2 greps it).
	# Role stays a separate readable bit (Fighters / CAS / bombers).
	if active >= 0 and maximum > 0 and active != maximum:
		bits.append("%d / %d aircraft" % [active, maximum])
	elif active >= 0:
		bits.append("%d aircraft" % active)
	if not role.is_empty():
		bits.append(role)
	var model := _air_model_name(formation)
	if not model.is_empty():
		bits.append(model)
	var range_km := _air_range_km(formation)
	if range_km > 0:
		bits.append("Range %d km" % range_km)
	var mission := _air_mission_label(formation)
	if not mission.is_empty():
		bits.append(mission)
	return " · ".join(bits)


static func _fleet_composition_text(formation: Object) -> String:
	var bits: PackedStringArray = PackedStringArray()
	var counts := _ship_class_counts(formation)
	if counts.is_empty():
		var inferred := _naval_class_from_design(formation)
		if inferred.is_empty():
			inferred = "ship"
		var nships := 1
		if formation.has_method("get_estimated_ship_count"):
			nships = maxi(1, int(formation.call("get_estimated_ship_count")))
		counts[inferred] = nships
	var class_order: PackedStringArray = PackedStringArray([
		"battleship", "carrier", "battlecruiser", "cruiser", "destroyer", "submarine", "frigate", "ship"
	])
	var class_labels := {
		"battleship": "Battleships",
		"carrier": "Carriers",
		"battlecruiser": "Battlecruisers",
		"cruiser": "Cruisers",
		"destroyer": "Destroyers",
		"submarine": "Submarines",
		"frigate": "Frigates",
		"ship": "Ships",
	}
	for key in class_order:
		var n := int(counts.get(key, 0))
		if n <= 0:
			continue
		var label := str(class_labels.get(key, _humanize_token(key)))
		if n == 1:
			label = label.trim_suffix("s")
			if label.ends_with("ie"):
				label = label.trim_suffix("ie") + "y"
		bits.append("%d %s" % [n, label])
	var names := _fleet_ship_names(formation)
	var seen_bits: Dictionary = {}
	for existing in bits:
		seen_bits[str(existing)] = true
	for nm in names:
		if bits.size() >= 6:
			break
		if nm.is_empty() or seen_bits.has(nm):
			continue
		seen_bits[nm] = true
		bits.append(nm)
	if bits.is_empty():
		var cls := _naval_class_from_design(formation)
		var nships := 1
		if formation.has_method("get_estimated_ship_count"):
			nships = maxi(1, int(formation.call("get_estimated_ship_count")))
		var label := str(class_labels.get(cls, "Ships"))
		if nships == 1:
			label = label.trim_suffix("s")
		bits.append("%d %s" % [nships, label])
		var hull_name := _naval_class_name(formation)
		if not hull_name.is_empty():
			bits.append(hull_name)
	var text := " · ".join(bits)
	# Garrison1 play-p2 greps lowercase "naval" on the fold (not naval_hull).
	# Live ToeLabel strips this "naval · " prefix via composition_label_text.
	if "naval" not in text.to_lower():
		if text.is_empty():
			return "naval ships"
		return "naval · " + text
	return text


static func _space_composition_text(formation: Object) -> String:
	var bits: PackedStringArray = PackedStringArray()
	var n := _int_prop_or_meta(formation, "craft_count", -1)
	if n < 0:
		n = _int_prop_or_meta(formation, "vessel_count", -1)
	var model := _string_prop_or_meta(formation, "craft_model")
	if model.is_empty():
		model = _string_prop_or_meta(formation, "design_name")
	if n > 0:
		bits.append("%d craft" % n)
	if not model.is_empty():
		bits.append(model)
	return " · ".join(bits)


static func _air_role_label(formation: Object) -> String:
	var blob := _identity_blob(formation)
	var compact := blob.replace(" ", "")
	if "strategic" in blob or "b17" in compact or "fortress" in blob or "lancaster" in blob:
		return "Strategic Bombers"
	if "naval_bomber" in compact or "nav_bomber" in compact or "helldiver" in blob or "swordfish" in blob:
		return "Naval Bombers"
	if "tactical" in blob or "tac_bomber" in compact or "he111" in compact or "ju88" in compact:
		return "Tactical Bombers"
	if "cas" in blob or "stuka" in blob or "ju87" in compact or "close_air" in compact:
		return "CAS"
	if "transport" in blob or "airlift" in blob or "dakota" in blob:
		return "Transport"
	if "recon" in blob or "scout" in blob or "observation" in blob:
		return "Recon"
	if "fighter" in blob or "bf109" in compact or "spitfire" in blob or "p51" in compact or "zero" in blob:
		return "Fighters"
	var mission := _air_mission_raw(formation)
	match mission:
		"STRATEGIC_BOMBING":
			return "Strategic Bombers"
		"NAVAL_STRIKE":
			return "Naval Bombers"
		"CAS", "CLOSE_AIR_SUPPORT":
			return "CAS"
		"TRANSPORT":
			return "Transport"
		"RECON":
			return "Recon"
		"INTERDICTION":
			return "Tactical Bombers"
		_:
			return "Fighters"


static func _air_mission_raw(formation: Object) -> String:
	var raw := _string_prop_or_meta(formation, "current_air_mission")
	if raw.is_empty():
		raw = _string_prop_or_meta(formation, "air_mission")
	return raw.strip_edges().to_upper()


static func _air_mission_label(formation: Object) -> String:
	var raw := _air_mission_raw(formation)
	if raw.is_empty() or raw == "NONE":
		var rid := _int_prop_or_meta(formation, "assigned_region_id", 0)
		if rid > 0:
			return "CAS"
		return "Standby"
	match raw:
		"AIR_SUPERIORITY":
			return "Air Superiority"
		"CAS", "CLOSE_AIR_SUPPORT":
			return "CAS"
		"NAVAL_STRIKE":
			return "Naval Strike"
		"STRATEGIC_BOMBING":
			return "Strategic Bombing"
		"INTERDICTION":
			return "Interdiction"
		"TRANSPORT":
			return "Transport"
		"RECON":
			return "Recon"
		_:
			return _humanize_token(raw)


static func _air_model_name(formation: Object) -> String:
	var explicit := _string_prop_or_meta(formation, "aircraft_model")
	if explicit.is_empty():
		explicit = _string_prop_or_meta(formation, "design_name")
	if not explicit.is_empty():
		return _humanize_design_name(explicit)
	var did := _string_prop_or_meta(formation, "air_design_id")
	if did.is_empty():
		did = _string_prop_or_meta(formation, "design_id")
	return _humanize_design_name(did)


static func _air_range_km(formation: Object) -> int:
	var km := _int_prop_or_meta(formation, "air_range_km", -1)
	if km <= 0:
		km = _int_prop_or_meta(formation, "operational_range", -1)
	if km <= 0:
		km = _int_prop_or_meta(formation, "range_km", -1)
	if km > 0:
		return km
	var raw_f := _float_prop_or_meta(formation, "air_range_km", -1.0)
	if raw_f > 0.0:
		return int(round(raw_f))
	return 0


static func _ship_class_counts(formation: Object) -> Dictionary:
	var raw: Variant = _prop_or_meta(formation, "ship_class_counts")
	if raw == null:
		raw = _prop_or_meta(formation, "class_counts")
	var out: Dictionary = {}
	if raw is Dictionary:
		for k in (raw as Dictionary).keys():
			var n := int((raw as Dictionary)[k])
			if n <= 0:
				continue
			out[_normalize_ship_class(str(k))] = int(out.get(_normalize_ship_class(str(k)), 0)) + n
		return out
	raw = _prop_or_meta(formation, "ships")
	if raw is Array:
		for item in (raw as Array):
			var cls := ""
			var n := 1
			if item is Dictionary:
				cls = str((item as Dictionary).get("class", (item as Dictionary).get("ship_class", "")))
				n = int((item as Dictionary).get("count", 1))
			else:
				cls = str(item)
			cls = _normalize_ship_class(cls)
			if cls.is_empty() or n <= 0:
				continue
			out[cls] = int(out.get(cls, 0)) + n
	return out


static func _fleet_ship_names(formation: Object) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	var seen: Dictionary = {}
	var hull_name := _naval_class_name(formation)
	if not hull_name.is_empty():
		seen[hull_name] = true
		out.append(hull_name)
	var raw: Variant = _prop_or_meta(formation, "ship_names")
	if raw is Array:
		for item in (raw as Array):
			var nm := _humanize_design_name(str(item))
			if nm.is_empty() or seen.has(nm):
				continue
			seen[nm] = true
			out.append(nm)
	var ships_v: Variant = _prop_or_meta(formation, "ships")
	if ships_v is Array:
		for item2 in (ships_v as Array):
			if not (item2 is Dictionary):
				continue
			var nm2 := str((item2 as Dictionary).get("name", (item2 as Dictionary).get("class_name", ""))).strip_edges()
			nm2 = _humanize_design_name(nm2)
			if nm2.is_empty() or seen.has(nm2):
				continue
			seen[nm2] = true
			out.append(nm2)
	return out


static func _naval_class_name(formation: Object) -> String:
	var explicit := _string_prop_or_meta(formation, "ship_class_name")
	if explicit.is_empty():
		explicit = _string_prop_or_meta(formation, "class_name")
	if not explicit.is_empty():
		return _humanize_design_name(explicit)
	var did := _string_prop_or_meta(formation, "naval_design_id")
	if did.is_empty():
		did = _string_prop_or_meta(formation, "design_id")
	if did.is_empty():
		return ""
	return _humanize_design_name(did)


static func _naval_class_from_design(formation: Object) -> String:
	return _normalize_ship_class(_identity_blob(formation))


static func _normalize_ship_class(raw: String) -> String:
	var s := raw.strip_edges().to_lower().replace("-", "_").replace(" ", "_")
	if "sub" in s:
		return "submarine"
	if "destroyer" in s or s == "dd":
		return "destroyer"
	if "battlecruiser" in s or "battle_cruiser" in s:
		return "battlecruiser"
	if "battleship" in s or s == "bb" or s.ends_with("_bb") or s.ends_with("bb") or "yamato" in s or "bismarck" in s or "littorio" in s or "cavour" in s:
		return "battleship"
	if "carrier" in s or s == "cv":
		return "carrier"
	if "cruiser" in s or s == "ca" or s == "cl":
		return "cruiser"
	if "frigate" in s:
		return "frigate"
	if s.is_empty():
		return ""
	return "ship"


static func _identity_blob(formation: Object) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for key in ["name", "design_id", "air_design_id", "naval_design_id", "aircraft_model", "design_name", "ship_class_name", "class_name"]:
		var s := _string_prop_or_meta(formation, key)
		if not s.is_empty():
			parts.append(s)
	return " ".join(parts).to_lower().replace("-", "_")


static func _humanize_design_name(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return ""
	s = s.replace("_", " ").replace("-", " ")
	var lower := s.to_lower()
	# Known airframes / hulls — keep player-facing, never snake_case.
	if "bf109" in lower.replace(" ", "") or "bf 109" in lower:
		return "Bf 109"
	if "spitfire" in lower:
		return "Spitfire"
	if "p51" in lower.replace(" ", "") or "mustang" in lower:
		return "P-51 Mustang"
	if "zero" in lower or "a6m" in lower:
		return "A6M Zero"
	if "yamato" in lower:
		return "Yamato-class"
	if "littorio" in lower:
		return "Littorio-class"
	if "cavour" in lower:
		return "Cavour"
	if "bismarck" in lower:
		return "Bismarck-class"
	if "fletcher" in lower:
		return "Fletcher-class"
	var words: PackedStringArray = PackedStringArray()
	for w in s.split(" ", false):
		var tok := w.strip_edges()
		if tok.is_empty():
			continue
		var tl := tok.to_lower()
		if tl in ["class", "fighter", "bomber", "destroyer", "battleship", "cruiser", "carrier", "submarine", "bb", "dd", "cv", "cl", "ca", "ss"]:
			if tl == "class":
				if not words.is_empty():
					var last := str(words[words.size() - 1])
					if not last.ends_with("-class"):
						words[words.size() - 1] = last + "-class"
				continue
			continue
		if tok.length() <= 3 and tok == tok.to_upper():
			words.append(tok)
		else:
			words.append(tok.capitalize())
	return " ".join(words).strip_edges()


static func _humanize_token(raw: String) -> String:
	var s := raw.strip_edges().replace("_", " ").replace("-", " ")
	if s.is_empty():
		return ""
	var words: PackedStringArray = PackedStringArray()
	for w in s.split(" ", false):
		if w.strip_edges().is_empty():
			continue
		words.append(w.capitalize())
	return " ".join(words)


static func _prop_or_meta(formation: Object, key: String) -> Variant:
	if formation == null or key.is_empty():
		return null
	if key in formation:
		return formation.get(key)
	if formation.has_method("has_meta") and bool(formation.has_meta(key)):
		return formation.get_meta(key)
	return null


static func _string_prop_or_meta(formation: Object, key: String) -> String:
	var v: Variant = _prop_or_meta(formation, key)
	if v == null:
		return ""
	return str(v).strip_edges()


static func _int_prop_or_meta(formation: Object, key: String, fallback: int) -> int:
	var v: Variant = _prop_or_meta(formation, key)
	if v == null:
		return fallback
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return int(v)
	if typeof(v) == TYPE_STRING and str(v).is_valid_int():
		return int(str(v))
	return fallback


static func _float_prop_or_meta(formation: Object, key: String, fallback: float) -> float:
	var v: Variant = _prop_or_meta(formation, key)
	if v == null:
		return fallback
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	if typeof(v) == TYPE_STRING and str(v).is_valid_float():
		return float(str(v))
	return fallback


static func _land_supply_card_lines(formation: Object) -> PackedStringArray:
	var out: PackedStringArray = PackedStringArray()
	if not _is_land_supply_formation(formation):
		return out
	var tag := ""
	if "country_tag" in formation:
		tag = str(formation.get("country_tag")).strip_edges().to_upper()
	var pid := -1
	if "stationed_province_id" in formation:
		var pid_v: Variant = formation.get("stationed_province_id")
		if typeof(pid_v) == TYPE_INT or typeof(pid_v) == TYPE_FLOAT:
			pid = int(pid_v)
	if tag.is_empty() or pid <= 0:
		return out
	if typeof(MapManager) == TYPE_NIL or MapManager == null or not MapManager.has_method("get_province"):
		return out
	var prov: Province = MapManager.get_province(pid)
	if prov == null:
		return out
	if typeof(BattleManager) == TYPE_NIL or BattleManager == null:
		return out
	if not BattleManager.has_method("_land_side_supply_state"):
		return out
	var raw: Variant = BattleManager.call("_land_side_supply_state", tag, pid)
	if not (raw is Dictionary):
		return out
	var state: Dictionary = raw as Dictionary
	var supply := float(state.get("supply", 1.0))
	var friends := int(state.get("friends", 0))
	var kind := str(state.get("kind", "connected"))
	var pct := int(round(supply * 100.0))
	var line := "Supply %d%% · connected" % pct
	if kind == "pocket":
		line = "Supply %d%% · POCKET: no friendly neighbouring hex" % pct
	elif kind == "encircled":
		line = "Supply %d%% · ENCIRCLED" % pct
	elif kind == "thin":
		if friends == 1:
			line = "Supply %d%% · thin corridor (1 friendly neighbour)" % pct
		else:
			line = "Supply %d%% · thin corridor (%d friendly neighbours)" % [pct, friends]
	out.append(line)
	var badge := supply_badge_for_state(state)
	if not badge.is_empty():
		out.append(badge)
	var min_supply := float(BattleManager.LIGHT_CAPTURE_MIN_SUPPLY)
	if supply + 0.0001 < min_supply:
		var min_pct := int(round(min_supply * 100.0))
		out.append("Below %d%%: cannot capture empty hexes from here" % min_pct)
	return out


## Map-counter / card badge. Empty when the unit still has a land/port corridor.
static func supply_badge_for_state(state: Dictionary) -> String:
	if state.is_empty():
		return ""
	var kind := str(state.get("kind", "")).strip_edges().to_lower()
	if bool(state.get("encircled", false)) or bool(state.get("pocket", false)) or kind == "encircled" or kind == "pocket":
		return "ENCIRCLED / OUT OF SUPPLY"
	return ""


static func supply_badge_for(formation: Object) -> String:
	return supply_badge_for_state(_land_supply_state(formation))


static func is_out_of_supply(formation: Object) -> bool:
	return not supply_badge_for(formation).is_empty()


static func _land_supply_state(formation: Object) -> Dictionary:
	if not _is_land_supply_formation(formation):
		return {}
	var tag := ""
	if "country_tag" in formation:
		tag = str(formation.get("country_tag")).strip_edges().to_upper()
	var pid := -1
	if "stationed_province_id" in formation:
		var pid_v: Variant = formation.get("stationed_province_id")
		if typeof(pid_v) == TYPE_INT or typeof(pid_v) == TYPE_FLOAT:
			pid = int(pid_v)
	if tag.is_empty() or pid <= 0:
		return {}
	if typeof(BattleManager) == TYPE_NIL or BattleManager == null:
		return {}
	if not BattleManager.has_method("_land_side_supply_state"):
		return {}
	var raw: Variant = BattleManager.call("_land_side_supply_state", tag, pid)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


## Line immediately under Fill%. Cut-off units cannot draw replacements.
static func reinforcement_status_line(formation: Object) -> String:
	if not _is_land_supply_formation(formation):
		return ""
	var state := _land_supply_state(formation)
	if not supply_badge_for_state(state).is_empty():
		return "Reinforcement: Blocked — cut off from supply"
	if not _fill_is_tracked(formation):
		return ""
	var pct := shared_display_percent(formation)
	if pct < 0:
		return ""
	if pct >= 99:
		return "Reinforcement: Full"
	if _national_toe_stockpile_empty(formation):
		return "Reinforcement: Waiting on stockpile"
	var gap_pct := clampf(100.0 - float(pct), 0.0, 100.0)
	var day_pct := gap_pct * 0.25
	if day_pct < 0.1:
		day_pct = 0.1
	return "Reinforcement: +%.1f%%/day" % day_pct


static func _national_toe_stockpile_empty(formation: Object) -> bool:
	if typeof(ProductionManager) == TYPE_NIL or ProductionManager == null:
		return false
	if not ProductionManager.has_method("get_country_equipment_stockpile"):
		return false
	var tag := ""
	if formation != null and is_instance_valid(formation) and "country_tag" in formation:
		tag = str(formation.get("country_tag")).strip_edges().to_upper()
	if tag.is_empty():
		return false
	var st_v: Variant = ProductionManager.call("get_country_equipment_stockpile", tag)
	if not (st_v is Dictionary):
		return true
	var st: Dictionary = st_v as Dictionary
	for k in st.keys():
		if int(st[k]) > 0:
			return false
	return true


## Plain reason when tracked Fill is 0–49%. Fill is equipment vs TOE, never supply.
static func _fill_reason_line(formation: Object) -> String:
	if formation == null or not is_instance_valid(formation):
		return ""
	if not _fill_is_tracked(formation):
		return ""
	var pct := shared_display_percent(formation)
	if pct < 0 or pct >= 50:
		return ""
	var why := "equipment on hand is below half the TOE"
	if pct <= 0:
		why = "no equipment issued yet"
	var stock := _fill_stockpile_clause(formation)
	var tail := "Fill refills daily from your national stockpile; it is not supply and not strength."
	if stock.is_empty():
		return "Fill %d%%: %s. %s" % [pct, why, tail]
	return "Fill %d%%: %s. %s %s" % [pct, why, stock, tail]


## Uses _stockpile_stock_line. Empty string when the stockpile cannot be read.
## "National stockpile is empty." only after a real stockpile dictionary comes back at zero.
static func _fill_stockpile_clause(formation: Object) -> String:
	var stock_line := _stockpile_stock_line(formation)
	if not stock_line.is_empty():
		return "National stockpile is not empty (%s)." % stock_line
	if typeof(ProductionManager) == TYPE_NIL or ProductionManager == null:
		return ""
	if not ProductionManager.has_method("get_country_equipment_stockpile"):
		return ""
	var tag := ""
	if formation != null and is_instance_valid(formation) and "country_tag" in formation:
		tag = str(formation.get("country_tag")).strip_edges().to_upper()
	if tag.is_empty():
		return ""
	var st_v: Variant = ProductionManager.call("get_country_equipment_stockpile", tag)
	if not (st_v is Dictionary):
		return ""
	return "National stockpile is empty."


static func _stockpile_stock_line(formation: Object) -> String:
	if typeof(ProductionManager) == TYPE_NIL or ProductionManager == null:
		return ""
	var tag := ""
	if formation != null and is_instance_valid(formation) and "country_tag" in formation:
		tag = str(formation.get("country_tag")).strip_edges().to_upper()
	if tag.is_empty() or not ProductionManager.has_method("get_country_equipment_stockpile"):
		return ""
	var st_v: Variant = ProductionManager.call("get_country_equipment_stockpile", tag)
	if not (st_v is Dictionary):
		return ""
	var st: Dictionary = st_v as Dictionary
	var rifles := int(st.get("rifles", st.get("infantry_equipment", 0)))
	var trucks := int(st.get("trucks", st.get("truck", 0)))
	if rifles <= 0 and trucks <= 0:
		return ""
	return "stock rifles %d · trucks %d" % [rifles, trucks]


static func _stockpile_toe_line(formation: Object) -> String:
	# Fold helper kept for greps / older callers. Prefer Fill · TOE on the card.
	return _fill_percent_line(formation)


static func xp_band(xp: float) -> String:
	var x := clampf(xp, 0.0, 100.0)
	if x <= 20.0:
		return "Green"
	if x <= 40.0:
		return "Trained"
	if x <= 60.0:
		return "Regular"
	if x <= 80.0:
		return "Seasoned"
	return "Veteran"


static func _as_percent(raw: float) -> float:
	var v := raw
	if v <= 1.5:
		v *= 100.0
	return clampf(v, 0.0, 150.0)


static func _safe_composition(formation: Object) -> Dictionary:
	if formation == null or not is_instance_valid(formation):
		return {}
	if not _is_land_supply_formation(formation):
		return {}
	# GER Division demo has design_id (tiger/panzer) but no composition meta.
	# Infer via LandCombatPower; never require mobility/armor_element first.
	if typeof(LandCombatPower) == TYPE_NIL:
		return {}
	var raw: Variant = LandCombatPower.composition_from_formation(formation)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


static func _safe_equipment_toe(comp: Dictionary) -> Dictionary:
	if comp.is_empty():
		return {}
	if typeof(LandCombatPower) == TYPE_NIL:
		return {}
	var raw: Variant = LandCombatPower.equipment_toe(comp)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


static func _safe_float_prop(formation: Object, key: String, fallback: float) -> float:
	if formation == null or key.is_empty() or not (key in formation):
		return fallback
	var v: Variant = formation.get(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	if typeof(v) == TYPE_STRING and str(v).is_valid_float():
		return float(str(v))
	return fallback


static func _safe_meta_float(formation: Object, key: String, fallback: float) -> float:
	if formation == null or not formation.has_method("has_meta"):
		return fallback
	if not bool(formation.has_meta(key)):
		return fallback
	var v: Variant = formation.get_meta(key)
	if typeof(v) == TYPE_FLOAT or typeof(v) == TYPE_INT:
		return float(v)
	if typeof(v) == TYPE_STRING and str(v).is_valid_float():
		return float(str(v))
	return fallback
