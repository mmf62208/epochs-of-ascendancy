# scripts/core/OpeningDecisionsDomain.gd
## Day-1 1936 opening posture for ITA / GER / JAP.
## Player-only apply. Headless AI-vs-AI never calls apply_choice.
## No RNG. Does not touch seed 20fe9063de285f19d4f9b8a105abfd31.
class_name OpeningDecisionsDomain
extends RefCounted

const DATA_PATH := "res://data/decisions/opening_1936.json"
const SOURCE := "opening_decision"
const ENV_KEY := "EOA_OPENING_DECISIONS"
const SUPPORTED: PackedStringArray = ["ITA", "GER", "JAP"]
const FOCUSES: PackedStringArray = ["industry", "military", "diplomacy"]
const MIN_PERCENT_BUFF := 0.10
const ITA_CAPITAL_PID := 710963
const QA_ENVS: PackedStringArray = [
	"EOA_SKIP_TITLE",
	"EOA_UNIT_ORDER_QA",
	"EOA_UI_SMOKE",
	"EOA_YEAR_MULTI_AI",
	"EOA_RUN_50_TURN_SIM",
	"EOA_RUN_LONG_SIM",
	"EOA_HEADLESS_EVIDENCE",
	"EOA_FAST_TEST",
	"EOA_TEST_SAVE_LOAD",
	"EOA_RUN_SIM_CYCLES",
	"EOA_PERF4_SEED_ONLY",
]

static var last_camera_recenter_pid: int = -1
static var last_camera_recenter_tag: String = ""
static var _cache: Dictionary = {}
static var _cache_loaded: bool = false
static var _fallback_blob: Dictionary = {}


static func data_path() -> String:
	return DATA_PATH


static func load_catalog() -> Dictionary:
	if _cache_loaded and not _cache.is_empty():
		return _cache
	if not FileAccess.file_exists(DATA_PATH):
		return {}
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if parsed is Dictionary:
		_cache = parsed
		_cache_loaded = true
		return _cache
	return {}


static func reload_catalog() -> Dictionary:
	_cache_loaded = false
	_cache = {}
	return load_catalog()


static func supported_tags() -> PackedStringArray:
	var cat := load_catalog()
	var raw: Variant = cat.get("supported", SUPPORTED)
	var out: PackedStringArray = []
	if raw is Array:
		for item in raw as Array:
			var tag := str(item).strip_edges().to_upper()
			if not tag.is_empty():
				out.append(tag)
	if out.is_empty():
		return SUPPORTED
	return out


static func duration_months() -> int:
	var cat := load_catalog()
	return maxi(1, int(cat.get("duration_months", 24)))


static func country_doc(tag: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	var cat := load_catalog()
	var countries_v: Variant = cat.get("countries", {})
	if not (countries_v is Dictionary):
		return {}
	var countries: Dictionary = countries_v
	var row_v: Variant = countries.get(t, {})
	if row_v is Dictionary:
		return row_v
	return {}


static func choices_for(tag: String) -> Array[Dictionary]:
	var doc := country_doc(tag)
	var raw: Variant = doc.get("choices", [])
	var out: Array[Dictionary] = []
	if not (raw is Array):
		return out
	for item in raw as Array:
		if item is Dictionary:
			out.append(item)
	return out


static func choice_by_id(tag: String, choice_id: String) -> Dictionary:
	var want := choice_id.strip_edges()
	if want.is_empty():
		return {}
	for row in choices_for(tag):
		if str(row.get("id", "")).strip_edges() == want:
			return row
	return {}


## Catalog title for a choice id (`ita_autarky_iri` → `Factory Boost`).
static func choice_title(choice_id: String) -> String:
	var want := choice_id.strip_edges()
	if want.is_empty():
		return ""
	var compact := want.replace(" ", "_")
	for tag in supported_tags():
		var row := choice_by_id(tag, want)
		if row.is_empty() and compact != want:
			row = choice_by_id(tag, compact)
		if row.is_empty():
			continue
		var title := str(row.get("title", "")).strip_edges()
		if not title.is_empty():
			return title
	return ""


static func is_supported(tag: String) -> bool:
	return supported_tags().has(tag.strip_edges().to_upper())


static func env_opening() -> int:
	var raw := OS.get_environment(ENV_KEY).strip_edges()
	if raw == "1":
		return 1
	if raw == "0":
		return 0
	return -1


## Snapshot keys headless / qa_run / loaded_save win over live detection.
## EOA_OPENING_DECISIONS=0 is always off. =1 still requires 1936 + supported tag
## + closed title + new game (never AI, never a loaded save).
static func should_show(snapshot: Dictionary) -> bool:
	if env_opening() == 0:
		return false
	if bool(snapshot.get("loaded_save", false)):
		return false
	if bool(snapshot.get("campaign_end_open", false)):
		return false
	if int(snapshot.get("start_year", 0)) != 1936:
		return false
	var tag := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	if not is_supported(tag):
		return false
	if has_applied(tag):
		return false
	if not bool(snapshot.get("title_closed", false)):
		return false
	if snapshot.has("world_map_present") and not bool(snapshot.get("world_map_present", false)):
		return false
	if env_opening() == 1:
		return true
	if _headless(snapshot):
		return false
	if _qa(snapshot):
		return false
	return true


static func should_show_chip(snapshot: Dictionary) -> bool:
	if env_opening() == 0:
		return false
	if bool(snapshot.get("campaign_end_open", false)):
		return false
	var tag := str(snapshot.get("player_tag", "")).strip_edges().to_upper()
	if not is_supported(tag):
		return false
	if has_applied(tag):
		return false
	if not is_dismissed(tag):
		return false
	if _headless(snapshot) and env_opening() != 1:
		return false
	return true


static func _headless(snapshot: Dictionary) -> bool:
	if snapshot.has("headless"):
		return bool(snapshot.get("headless", false))
	if DisplayServer.get_name() == "headless":
		return true
	if OS.has_feature("dedicated_server"):
		return true
	return false


static func _qa(snapshot: Dictionary) -> bool:
	if snapshot.has("qa_run"):
		return bool(snapshot.get("qa_run", false))
	for k in QA_ENVS:
		if OS.get_environment(k).strip_edges() == "1":
			return true
	if not OS.get_environment("EOA_PLAYER_TAG").strip_edges().is_empty():
		return true
	var year := OS.get_environment("EOA_START_YEAR").strip_edges()
	if year == "1918" or year == "1936" or year == "2026":
		return true
	return false


static func blob() -> Dictionary:
	if typeof(GameData) != TYPE_NIL:
		if GameData.has_method("_init_peace_state_if_needed"):
			GameData._init_peace_state_if_needed()
		if not GameData.peace_state.has("opening_decisions") or not (GameData.peace_state["opening_decisions"] is Dictionary):
			GameData.peace_state["opening_decisions"] = {}
		return GameData.peace_state["opening_decisions"]
	return _fallback_blob


static func export_save_blob() -> Dictionary:
	return blob().duplicate(true)


static func apply_save_blob(data: Dictionary) -> void:
	var dst := blob()
	dst.clear()
	for key in data.keys():
		var row_v: Variant = data[key]
		if row_v is Dictionary:
			dst[str(key).strip_edges().to_upper()] = (row_v as Dictionary).duplicate(true)


static func tag_state(tag: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	var raw: Variant = blob().get(t, {})
	if raw is Dictionary:
		return raw
	return {}


static func has_applied(tag: String) -> bool:
	var st := tag_state(tag)
	if bool(st.get("applied", false)):
		return true
	return not str(st.get("choice_id", "")).strip_edges().is_empty()


static func is_dismissed(tag: String) -> bool:
	return bool(tag_state(tag).get("dismissed", false))


static func applied_choice_id(tag: String) -> String:
	return str(tag_state(tag).get("choice_id", "")).strip_edges()


static func effect_id_for(choice_id: String) -> String:
	return "opening_%s" % choice_id.strip_edges()


static func mark_dismissed(tag: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return {"ok": false, "reason": "no tag"}
	if has_applied(t):
		return {"ok": false, "reason": "already applied", "tag": t}
	var st: Dictionary = tag_state(t).duplicate(true)
	st["dismissed"] = true
	st["applied"] = false
	st["year"] = 1936
	blob()[t] = st
	return {"ok": true, "tag": t, "dismissed": true}


static func apply_choice(tag: String, choice_id: String) -> Dictionary:
	var t := tag.strip_edges().to_upper()
	var cid := choice_id.strip_edges()
	if t.is_empty() or cid.is_empty():
		return {"ok": false, "reason": "missing tag or choice"}
	if not is_supported(t):
		return {"ok": false, "reason": "unsupported tag", "tag": t}
	if has_applied(t):
		return {"ok": false, "reason": "already applied", "tag": t, "choice_id": applied_choice_id(t)}
	var choice := choice_by_id(t, cid)
	if choice.is_empty():
		return {"ok": false, "reason": "unknown choice", "tag": t, "choice_id": cid}
	var months := duration_months()
	var eid := effect_id_for(cid)
	var mods_v: Variant = choice.get("modifiers", {})
	var mods: Dictionary = mods_v if mods_v is Dictionary else {}
	if not mods.is_empty() and typeof(NationalModifierManager) != TYPE_NIL:
		var effect := {
			"effect_id": eid,
			"source": SOURCE,
			"source_detail": cid,
			"modifiers": mods.duplicate(true),
			"duration_months": months,
			"remaining_months": months,
			"is_debuff": _mods_are_debuff(mods),
		}
		NationalModifierManager.apply_national_effect(t, effect)
	var pillars_applied: Dictionary = {}
	var pillars_v: Variant = choice.get("pillars", {})
	if pillars_v is Dictionary and typeof(GameData) != TYPE_NIL and GameData.has_method("apply_pillar_shift"):
		for pk in (pillars_v as Dictionary).keys():
			var amt := int((pillars_v as Dictionary)[pk])
			if amt == 0:
				continue
			GameData.apply_pillar_shift(t, str(pk), amt, SOURCE)
			pillars_applied[str(pk)] = amt
	var equipment_applied: Dictionary = {}
	var eq_v: Variant = choice.get("equipment", {})
	if eq_v is Dictionary and typeof(ProductionManager) != TYPE_NIL:
		for ek in (eq_v as Dictionary).keys():
			var qty := int((eq_v as Dictionary)[ek])
			if qty <= 0:
				continue
			if ProductionManager.has_method("add_to_country_equipment_stockpile"):
				ProductionManager.add_to_country_equipment_stockpile(t, str(ek), qty)
				equipment_applied[str(ek)] = qty
	var relations_applied: Array = []
	var rel_v: Variant = choice.get("relations", [])
	if rel_v is Array and typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("apply_vector_delta"):
		for item in rel_v as Array:
			if not (item is Dictionary):
				continue
			var row: Dictionary = item
			var other := str(row.get("other", "")).strip_edges().to_upper()
			var deltas_v: Variant = row.get("deltas", {})
			if other.is_empty() or not (deltas_v is Dictionary):
				continue
			var deltas: Dictionary = deltas_v
			RelationsManager.apply_vector_delta(t, other, deltas, SOURCE)
			relations_applied.append({"other": other, "deltas": deltas.duplicate(true)})
	var factory_ids: Array = _grant_opening_factories(t, int(choice.get("factories", 0)))
	var st := {
		"choice_id": cid,
		"applied": true,
		"dismissed": false,
		"year": 1936,
		"effect_id": eid,
		"focus": str(choice.get("focus", "")),
		"pillars_applied": pillars_applied,
		"equipment_applied": equipment_applied,
		"relations_applied": relations_applied,
		"factories_granted": factory_ids,
		"factories_count": factory_ids.size(),
	}
	blob()[t] = st
	recenter_camera_after_choice(t, cid)
	return {
		"ok": true,
		"tag": t,
		"choice_id": cid,
		"effect_id": eid,
		"focus": str(choice.get("focus", "")),
		"applied": true,
		"factories_granted": factory_ids.size(),
	}


static func reset_for_new_campaign() -> void:
	var tags: Array = blob().keys()
	for key in tags:
		_reverse_tag(str(key))
	blob().clear()
	_fallback_blob.clear()


static func reset_for_test() -> void:
	reset_for_new_campaign()
	reload_catalog()


static func _reverse_tag(tag: String) -> void:
	var t := tag.strip_edges().to_upper()
	var st := tag_state(t)
	if st.is_empty():
		return
	var eid := str(st.get("effect_id", "")).strip_edges()
	if eid.is_empty():
		var cid := str(st.get("choice_id", "")).strip_edges()
		if not cid.is_empty():
			eid = effect_id_for(cid)
	if not eid.is_empty() and typeof(NationalModifierManager) != TYPE_NIL:
		NationalModifierManager.remove_effect(t, eid)
	var pillars_v: Variant = st.get("pillars_applied", {})
	if pillars_v is Dictionary and typeof(GameData) != TYPE_NIL and GameData.has_method("apply_pillar_shift"):
		for pk in (pillars_v as Dictionary).keys():
			var amt := int((pillars_v as Dictionary)[pk])
			if amt == 0:
				continue
			GameData.apply_pillar_shift(t, str(pk), -amt, SOURCE)
	var eq_v: Variant = st.get("equipment_applied", {})
	if eq_v is Dictionary and typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("take_from_country_equipment_stockpile"):
		for ek in (eq_v as Dictionary).keys():
			var qty := int((eq_v as Dictionary)[ek])
			if qty > 0:
				ProductionManager.take_from_country_equipment_stockpile(t, str(ek), qty)
	var rel_v: Variant = st.get("relations_applied", [])
	if rel_v is Array and typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("apply_vector_delta"):
		for item in rel_v as Array:
			if not (item is Dictionary):
				continue
			var row: Dictionary = item
			var other := str(row.get("other", "")).strip_edges().to_upper()
			var deltas_v: Variant = row.get("deltas", {})
			if other.is_empty() or not (deltas_v is Dictionary):
				continue
			var neg: Dictionary = {}
			for dk in (deltas_v as Dictionary).keys():
				neg[str(dk)] = -float((deltas_v as Dictionary)[dk])
			RelationsManager.apply_vector_delta(t, other, neg, SOURCE)
	var fac_v: Variant = st.get("factories_granted", [])
	if fac_v is Array and typeof(FactoryManager) != TYPE_NIL and FactoryManager.has_method("unregister_factory"):
		for fid in fac_v as Array:
			FactoryManager.unregister_factory(int(fid))


static func _mods_are_debuff(mods: Dictionary) -> bool:
	for k in mods.keys():
		if float(mods[k]) < 0.0:
			return true
	return false


static func catalog_issues() -> PackedStringArray:
	var issues: PackedStringArray = []
	var cat := load_catalog()
	if cat.is_empty():
		issues.append("catalog missing or empty")
		return issues
	if int(cat.get("year", 0)) != 1936:
		issues.append("year must be 1936")
	if int(cat.get("duration_months", 0)) < 1:
		issues.append("duration_months must be >= 1")
	var seen_ids: Dictionary = {}
	for tag in supported_tags():
		var rows := choices_for(tag)
		if rows.size() != 3:
			issues.append("%s must have exactly 3 choices (got %d)" % [tag, rows.size()])
		var focuses: Dictionary = {}
		for row in rows:
			var cid := str(row.get("id", "")).strip_edges()
			if cid.is_empty():
				issues.append("%s has a choice with empty id" % tag)
				continue
			if seen_ids.has(cid):
				issues.append("duplicate choice id %s" % cid)
			seen_ids[cid] = true
			var focus := str(row.get("focus", "")).strip_edges().to_lower()
			if not FOCUSES.has(focus):
				issues.append("%s %s bad focus %s" % [tag, cid, focus])
			if focuses.has(focus):
				issues.append("%s repeats focus %s" % [tag, focus])
			focuses[focus] = true
			var title := str(row.get("title", "")).strip_edges()
			var summary := str(row.get("summary", "")).strip_edges()
			var tooltip := str(row.get("tooltip", "")).strip_edges()
			if title.is_empty() or summary.is_empty() or tooltip.is_empty():
				issues.append("%s %s missing title/summary/tooltip" % [tag, cid])
			for frag in _required_tooltip_fragments(row):
				if tooltip.find(frag) < 0:
					issues.append("%s %s tooltip missing '%s'" % [tag, cid, frag])
			if not _choice_has_effect(row):
				issues.append("%s %s has no mechanical effects" % [tag, cid])
			for pct_issue in _percent_buff_issues(tag, cid, row):
				issues.append(pct_issue)
	return issues


static func _choice_has_effect(choice: Dictionary) -> bool:
	var mods_v: Variant = choice.get("modifiers", {})
	if mods_v is Dictionary and not (mods_v as Dictionary).is_empty():
		return true
	var pillars_v: Variant = choice.get("pillars", {})
	if pillars_v is Dictionary and not (pillars_v as Dictionary).is_empty():
		return true
	var eq_v: Variant = choice.get("equipment", {})
	if eq_v is Dictionary and not (eq_v as Dictionary).is_empty():
		return true
	var rel_v: Variant = choice.get("relations", [])
	if rel_v is Array and not (rel_v as Array).is_empty():
		return true
	if int(choice.get("factories", 0)) > 0:
		return true
	return false


static func build_tooltip(choice: Dictionary) -> String:
	var authored := str(choice.get("tooltip", "")).strip_edges()
	if not authored.is_empty():
		return authored
	return "\n".join(_required_tooltip_fragments(choice))


static func confirm_line(choice: Dictionary) -> String:
	var title := str(choice.get("title", "")).strip_edges()
	var tip := build_tooltip(choice)
	var first := ""
	for line in tip.split("\n"):
		var bit := str(line).strip_edges().trim_prefix("•").strip_edges()
		if not bit.is_empty():
			first = bit
			break
	if title.is_empty():
		return first
	if first.is_empty():
		return title
	return "%s — %s" % [title, first]


static func _required_tooltip_fragments(choice: Dictionary) -> PackedStringArray:
	var lines: PackedStringArray = []
	var months := duration_months()
	var mods_v: Variant = choice.get("modifiers", {})
	if mods_v is Dictionary:
		for key in (mods_v as Dictionary).keys():
			var k := str(key)
			var val := float((mods_v as Dictionary)[key])
			if k == "stability":
				lines.append("Stability %+d for %d months" % [int(val), months])
			elif absf(val) < 1.0 and val != 0.0:
				lines.append("%s %+d%% for %d months" % [_mod_label(k), int(round(val * 100.0)), months])
			else:
				lines.append("%s %+d for %d months" % [_mod_label(k), int(val), months])
	var pillars_v: Variant = choice.get("pillars", {})
	if pillars_v is Dictionary:
		for key in (pillars_v as Dictionary).keys():
			lines.append("%s %+d" % [_pillar_label(str(key)), int((pillars_v as Dictionary)[key])])
	var eq_v: Variant = choice.get("equipment", {})
	if eq_v is Dictionary:
		for key in (eq_v as Dictionary).keys():
			lines.append("%s stockpile %+d" % [_equip_label(str(key)), int((eq_v as Dictionary)[key])])
	var rel_v: Variant = choice.get("relations", [])
	if rel_v is Array:
		for item in rel_v as Array:
			if not (item is Dictionary):
				continue
			var row: Dictionary = item
			var other := str(row.get("other", "")).strip_edges().to_upper()
			var deltas_v: Variant = row.get("deltas", {})
			if other.is_empty() or not (deltas_v is Dictionary):
				continue
			var bits: PackedStringArray = []
			for dk in (deltas_v as Dictionary).keys():
				bits.append("%s %+d" % [str(dk), int((deltas_v as Dictionary)[dk])])
			lines.append("Relations with %s: %s" % [_nation_label(other), ", ".join(bits)])
	var factories_n := int(choice.get("factories", 0))
	if factories_n > 0:
		lines.append("Civilian factories %+d" % factories_n)
	return lines


static func _mod_label(key: String) -> String:
	match key:
		"factory_output":
			return "Factory output"
		"army_org_factor":
			return "Army organization"
		"training_efficiency":
			return "Training efficiency"
		"attack_factor":
			return "Attack factor"
		"stability":
			return "Stability"
		_:
			return key.replace("_", " ").capitalize()


static func _pillar_label(key: String) -> String:
	match key:
		"industrial_base":
			return "Industrial base"
		"mandate":
			return "Mandate"
		"ascendancy":
			return "Ascendancy"
		_:
			return key.replace("_", " ").capitalize()


static func _equip_label(key: String) -> String:
	match key:
		"infantry_equipment":
			return "Infantry equipment"
		_:
			return key.replace("_", " ").capitalize()


static func _nation_label(tag: String) -> String:
	match tag:
		"GER":
			return "Germany"
		"ITA":
			return "Italy"
		"JAP":
			return "Japan"
		"ENG":
			return "United Kingdom"
		"FRA":
			return "France"
		"USA":
			return "United States"
		"SOV":
			return "Soviet Union"
		"CHI":
			return "China"
		_:
			return tag


static func capital_province_id(tag: String) -> int:
	match tag.strip_edges().to_upper():
		"ITA":
			return ITA_CAPITAL_PID
		_:
			return 0


static func factory_count_for(tag: String) -> int:
	if typeof(FactoryManager) != TYPE_NIL and FactoryManager.has_method("count_factories_for_owner"):
		return int(FactoryManager.count_factories_for_owner(tag))
	return 0


static func _grant_opening_factories(tag: String, count: int) -> Array:
	var ids: Array = []
	if count <= 0:
		return ids
	if typeof(FactoryManager) == TYPE_NIL or not FactoryManager.has_method("create_factory_for_province"):
		return ids
	var pid := capital_province_id(tag)
	if pid <= 0:
		pid = ITA_CAPITAL_PID if tag == "ITA" else 0
	var i := 0
	while i < count:
		var fac: Variant = FactoryManager.create_factory_for_province(pid, tag)
		if fac != null and "factory_id" in fac:
			ids.append(int(fac.factory_id))
		i += 1
	return ids


static func recenter_camera_after_choice(tag: String, choice_id: String) -> bool:
	var t := tag.strip_edges().to_upper()
	var cid := choice_id.strip_edges()
	var title := choice_title(cid)
	var is_factory_boost := t == "ITA" and (cid == "ita_autarky_iri" or title == "Factory Boost")
	if not is_factory_boost:
		last_camera_recenter_pid = -1
		last_camera_recenter_tag = ""
		return false
	last_camera_recenter_pid = ITA_CAPITAL_PID
	last_camera_recenter_tag = t
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return true
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null:
		mr = tree.root.find_child("MapRenderer", true, false)
	if mr != null and mr.has_method("_center_camera_on_province"):
		mr.call("_center_camera_on_province", ITA_CAPITAL_PID, "soft")
	elif mr != null and mr.has_method("center_on_province"):
		mr.call("center_on_province", ITA_CAPITAL_PID)
	return true


static func _percent_buff_issues(tag: String, cid: String, choice: Dictionary) -> PackedStringArray:
	var issues: PackedStringArray = []
	var mods_v: Variant = choice.get("modifiers", {})
	if mods_v is Dictionary:
		for key in (mods_v as Dictionary).keys():
			var k := str(key)
			if k == "stability":
				continue
			var val := float((mods_v as Dictionary)[key])
			if val > 0.0 and absf(val) < 1.0 and val + 0.0001 < MIN_PERCENT_BUFF:
				issues.append(
					"%s %s %s %+d%% is below +10%% floor"
					% [tag, cid, k, int(round(val * 100.0))]
				)
	var tooltip := str(choice.get("tooltip", ""))
	var re := RegEx.new()
	if re.compile("\\+(\\d+(?:\\.\\d+)?)%") == OK:
		for m in re.search_all(tooltip):
			var pct := float(m.get_string(1))
			if pct + 0.0001 < 10.0:
				issues.append("%s %s tooltip %+g%% is below +10%% floor" % [tag, cid, pct])
	return issues
