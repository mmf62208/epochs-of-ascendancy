extends SceneTree

## COMBAT-RULES-1. Switch on: preview, AI, and the live tick share one
## rules result. Switch off: terrain key, preview, and save keys stay put.
## Must FAIL on 87acba63 (no CombatRules) and PASS on the tip.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessCombatRules1Test.gd

const ENV_KEY := "EOA_COMBAT_RULES"
const RULES_PATH := "res://data/combat/combat_rules.json"
const NEUSS := 710413
const METTMANN := 710412
const PLAINS_FROM := 880001
const PLAINS_TO := 880002
const GER := "GER"
const FRA := "FRA"

var _failures := 0
var _bm: Node = null
var _mm: Node = null
var _lm: Node = null
var _rules: Object = null


func _init() -> void:
	call_deferred("_run_and_quit")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessCombatRules1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessCombatRules1Test: ", msg)


func _run_and_quit() -> void:
	_run()
	var ok := _failures == 0
	print("HeadlessCombatRules1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessCombatRules1Test: RESULT=", "PASS" if ok else "FAIL")
	print("RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _run() -> void:
	_bm = root.get_node_or_null("BattleManager")
	_mm = root.get_node_or_null("MapManager")
	_lm = root.get_node_or_null("LeaderManager")
	if _bm == null or _mm == null or _lm == null:
		_fail("autoloads missing")
		return
	var loaded := _load_rules()
	if not loaded:
		_fail("switch-on: CombatRules.gd missing, shared rules cannot run")
	_set_switch("1")
	_test_naming(true)
	if loaded:
		_test_json_and_ceiling()
	if not _setup_fixture():
		if _failures == 0:
			_fail("fixture aborted before a recorded failure")
		_set_switch("")
		return
	if loaded:
		_test_agreement("rhine-mountains-trench", NEUSS, METTMANN, true)
		_test_agreement("plains-entrenchment", PLAINS_FROM, PLAINS_TO, false)
	_set_switch("")
	_test_off("unset")
	_set_switch("0")
	_test_off("0")
	_set_switch("")


func _load_rules() -> bool:
	var scr: Script = load("res://scripts/combat/CombatRules.gd") as Script
	if scr == null:
		return false
	_rules = scr.new()
	return _rules != null


func _set_switch(value: String) -> void:
	if value.is_empty() and OS.has_method("unset_environment"):
		OS.unset_environment(ENV_KEY)
		return
	OS.set_environment(ENV_KEY, value)


func _switch_on() -> bool:
	return OS.get_environment(ENV_KEY).strip_edges() == "1"


func _test_naming(expect_norm: bool) -> void:
	var got := str(_bm.call("_land_terrain_key", "mountains"))
	var want := "mountain" if expect_norm else "mountains"
	if got != want:
		_fail("naming switch_on=%s mountains -> %s (want %s)" % [str(expect_norm), got, want])
		return
	_pass("naming switch_on=%s mountains -> %s" % [str(expect_norm), got])


func _test_json_and_ceiling() -> void:
	var file_text := FileAccess.get_file_as_string(RULES_PATH)
	var parsed: Variant = JSON.parse_string(file_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		_fail("combat_rules.json did not parse")
		return
	var file_cfg: Dictionary = parsed
	var loaded_v: Variant = _rules.call("rules")
	if typeof(loaded_v) != TYPE_DICTIONARY:
		_fail("CombatRules.rules() did not return a dictionary")
		return
	var cfg: Dictionary = loaded_v
	if str(cfg.get("slice", "")) != "COMBAT-RULES-1":
		_fail("rules slice missing (JSON not loaded)")
		return
	if absf(float(cfg.get("defense_bonus_ceiling", -1.0)) - float(file_cfg.get("defense_bonus_ceiling", -2.0))) > 0.0001:
		_fail("ceiling not read from JSON")
		return
	for key in [
		"planning_bonus_per_point",
		"entrenchment_bonus_per_point",
		"hard_ground_press_mult",
		"rhine_unbridged_attack_malus",
		"rhine_bridged_attack_malus",
		"fort_bonus",
	]:
		if absf(float(cfg.get(key, -1.0)) - float(file_cfg.get(key, -2.0))) > 0.0001:
			_fail("JSON value not used: %s" % key)
			return
	var edge_malus := Rx1RhineCrossing.attack_malus(NEUSS, METTMANN)
	if absf(edge_malus - float(cfg.get("rhine_unbridged_attack_malus", -1.0))) > 0.001:
		_fail("JSON Rhine malus %.3f != Rx1 edge %.3f" % [float(cfg.get("rhine_unbridged_attack_malus", 0.0)), edge_malus])
		return
	var stacked := _eval({
		"attacker_power": 100.0,
		"defender_power": 100.0,
		"planning": 0.0,
		"entrenchment": 1.0,
		"supply_attacker": 1.0,
		"supply_defender": 1.0,
		"stance": "press",
		"day_index": 0,
		"terrain": "mountains",
		"ground_hard": true,
		"rhine_kind": "unbridged",
		"fort_level": 0.0,
	})
	var ceiling := float(cfg.get("defense_bonus_ceiling", 0.0))
	var want_def := 100.0 * (1.0 + ceiling)
	var want_att := 100.0 * float(cfg.get("stance_press_mult", 1.25))
	if absf(float(stacked.get("defender_power", -1.0)) - want_def) > 0.02:
		_fail("ceiling def %.4f != %.4f" % [float(stacked.get("defender_power", -1.0)), want_def])
		return
	if absf(float(stacked.get("attacker_power", -1.0)) - want_att) > 0.02:
		_fail("ceiling att %.4f != %.4f" % [float(stacked.get("attacker_power", -1.0)), want_att])
		return
	if not bool(stacked.get("ceiling_applied", false)):
		_fail("stacked defense did not set ceiling_applied")
		return
	if not _has_mod(stacked, "defense_ceiling"):
		_fail("stacked defense missing defense_ceiling modifier")
		return
	if not _has_mod(stacked, "fort"):
		_fail("fort slot missing")
		return
	var fort_mult := _mod_mult(stacked, "fort")
	if absf(fort_mult - 1.0) > 0.0001:
		_fail("fort slot multiplier %.4f (want 1, no fort data)" % fort_mult)
		return
	var plain := _eval({
		"attacker_power": 100.0,
		"defender_power": 100.0,
		"planning": 0.0,
		"entrenchment": 0.25,
		"supply_attacker": 1.0,
		"supply_defender": 1.0,
		"stance": "press",
		"day_index": 0,
		"terrain": "plains",
		"ground_hard": false,
		"rhine_kind": "",
		"fort_level": 0.0,
	})
	var ent_mult := 1.0 + float(cfg.get("entrenchment_bonus_per_point", 0.20)) * 0.25
	if absf(float(plain.get("defender_power", -1.0)) - 100.0 * ent_mult) > 0.02:
		_fail("entrenchment def %.4f != %.4f (JSON bonus not used)" % [float(plain.get("defender_power", -1.0)), 100.0 * ent_mult])
		return
	if bool(plain.get("ceiling_applied", false)):
		_fail("mild entrenchment must not hit the ceiling")
		return
	_pass("JSON ceiling %.2f clamps stacked defense to def %.2f; fort slot x1" % [ceiling, want_def])


func _setup_fixture() -> bool:
	var adj_sys: Object = _new_obj("res://scripts/data/AdjacencySystem.gd")
	if adj_sys == null or not adj_sys.has_method("load_from_dict"):
		_fail("AdjacencySystem create failed")
		return false
	adj_sys.call("load_from_dict", {
		"adjacency": {
			str(NEUSS): [METTMANN],
			str(METTMANN): [NEUSS],
			str(PLAINS_FROM): [PLAINS_TO],
			str(PLAINS_TO): [PLAINS_FROM],
		}
	})
	var rows: Array = [
		{"id": NEUSS, "tag": GER, "name": "Rhein-Kreis Neuss", "terrain": "plains"},
		{"id": METTMANN, "tag": FRA, "name": "Mettmann", "terrain": "mountains"},
		{"id": PLAINS_FROM, "tag": GER, "name": "Plains From", "terrain": "plains"},
		{"id": PLAINS_TO, "tag": FRA, "name": "Plains To", "terrain": "plains"},
	]
	var provs: Dictionary = {}
	var countries: Dictionary = {
		GER: {"tag": GER, "name": "Germany", "capital_province_id": NEUSS},
		FRA: {"tag": FRA, "name": "France", "capital_province_id": METTMANN},
	}
	for row_v in rows:
		var row: Dictionary = row_v
		var pid := int(row["id"])
		var p: Object = _new_obj("res://scripts/data/Province.gd")
		if p == null:
			_fail("Province create failed")
			return false
		var tag := str(row["tag"])
		p.set("id", pid)
		p.set("owner_tag", tag)
		p.set("controller_tag", tag)
		p.set("terrain", str(row["terrain"]))
		p.set("name", str(row["name"]))
		p.set("is_sea", false)
		p.set("infrastructure", 5)
		p.set("development_level", 3)
		p.set("core_for", [tag])
		provs[pid] = p
		if adj_sys.has_method("register_province"):
			adj_sys.call("register_province", p)
	var mds: Script = load("res://scripts/data/MapScenarioData.gd") as Script
	if mds == null:
		_fail("MapScenarioData missing")
		return false
	var map_data: Object = mds.new(provs, {}, adj_sys, countries)
	if map_data == null or not _mm.has_method("initialize_from_map_data"):
		_fail("map init failed")
		return false
	_mm.call("initialize_from_map_data", map_data)
	if not _seed_division("cr1_ger_rhine", GER, NEUSS, 0.40, 0.0):
		return false
	if not _seed_division("cr1_fra_rhine", FRA, METTMANN, 0.0, 1.0):
		return false
	if not _seed_division("cr1_ger_plains", GER, PLAINS_FROM, 0.20, 0.0):
		return false
	if not _seed_division("cr1_fra_plains", FRA, PLAINS_TO, 0.0, 0.50):
		return false
	_pass("fixture Rhine mountains + plains entrenchment")
	return true


func _seed_division(fid: String, tag: String, pid: int, planning: float, trench: float) -> bool:
	var f: Object = _new_obj("res://scripts/formations/Formation.gd")
	if f == null:
		_fail("Formation create failed")
		return false
	f.set("formation_id", fid)
	f.set("country_tag", tag)
	f.set("formation_type", "division")
	f.set("design_id", "infantry_1936")
	f.set("stationed_province_id", pid)
	f.set("strength", 1.0)
	f.set("organization", 1.0)
	f.set("readiness", 1.0)
	f.set("planning", planning)
	f.set("entrenchment", trench)
	f.set("is_in_combat", false)
	f.set("name", fid)
	if _lm.has_method("register_formation"):
		_lm.call("register_formation", f)
	elif "formations" in _lm:
		_lm.formations[fid] = f
	else:
		_fail("cannot register %s" % fid)
		return false
	return true


func _test_agreement(label: String, from_id: int, to_id: int, expect_ceiling: bool) -> void:
	if not _switch_on():
		_fail("%s ran with the switch off" % label)
		return
	var battle := _battle_dict(from_id, to_id)
	_bm.call("_rebuild_land_battle_powers", battle)
	var base_att := float(battle.get("att_power", 0.0))
	var base_def := float(battle.get("def_power", 0.0))
	if base_att <= 0.0 or base_def <= 0.0:
		_fail("%s base power att=%.3f def=%.3f" % [label, base_att, base_def])
		return
	var cas_v: Variant = _bm.call("_land_battle_cas", battle)
	var cas: Dictionary = cas_v if cas_v is Dictionary else {}
	if absf(float(cas.get("cas_att", 0.0))) > 0.001 or absf(float(cas.get("cas_def", 0.0))) > 0.001:
		_fail("%s CAS att=%.3f def=%.3f (paths would disagree)" % [label, float(cas.get("cas_att", 0.0)), float(cas.get("cas_def", 0.0))])
		return
	var sit_v: Variant = _bm.call("_rules_situational", GER, from_id, FRA, to_id)
	if not (sit_v is Dictionary):
		_fail("%s situational missing" % label)
		return
	var sit: Dictionary = sit_v
	sit["attacker_power"] = base_att
	sit["defender_power"] = base_def
	sit["stance"] = "press"
	sit["day_index"] = 0
	sit["fort_level"] = 0.0
	var pure := _eval(sit)
	var ai_v: Variant = _bm.call("_ai_front_powers", GER, from_id, FRA, to_id)
	if not (ai_v is Dictionary):
		_fail("%s AI powers missing" % label)
		return
	var ai: Dictionary = ai_v
	if int(ai.get("att_n", 0)) != 1 or int(ai.get("def_n", 0)) != 1:
		_fail("%s expected 1v1 att_n=%s def_n=%s" % [label, str(ai.get("att_n", 0)), str(ai.get("def_n", 0))])
		return
	var att_p: Object = _province(from_id)
	var def_p: Object = _province(to_id)
	if att_p == null or def_p == null:
		_fail("%s provinces missing" % label)
		return
	var prev: Dictionary = _preview(att_p, def_p)
	var ev_v: Variant = _bm.call("_tick_one_open_land_battle", battle)
	if not (ev_v is Dictionary):
		_fail("%s tick missing" % label)
		return
	var ev: Dictionary = ev_v
	var live_att := float(ev.get("rules_attacker_power", -1.0))
	var live_def := float(ev.get("rules_defender_power", -1.0))
	var ai_att := float(ai.get("attacker_power", -2.0))
	var ai_def := float(ai.get("defender_power", -2.0))
	var pv_att := float(prev.get("attack_power", -3.0))
	var pv_def := float(prev.get("defense_power", -3.0))
	var pure_att := float(pure.get("attacker_power", -4.0))
	var pure_def := float(pure.get("defender_power", -4.0))
	print("AGREE %s live=%.4f/%.4f ai=%.4f/%.4f preview=%.4f/%.4f pure=%.4f/%.4f reason=%s ceiling=%s" % [
		label, live_att, live_def, ai_att, ai_def, pv_att, pv_def, pure_att, pure_def,
		str(pure.get("main_reason", "")), str(bool(pure.get("ceiling_applied", false))),
	])
	if not _near(live_att, ai_att) or not _near(live_def, ai_def):
		_fail("%s live != AI" % label)
		return
	if not _near(live_att, pv_att) or not _near(live_def, pv_def):
		_fail("%s live != preview" % label)
		return
	if not _near(live_att, pure_att) or not _near(live_def, pure_def):
		_fail("%s live != shared function" % label)
		return
	var odds := float(prev.get("odds_attacker_win", -1.0))
	var want_odds := clampf((live_att / maxf(1.0, live_att + live_def)) * 100.0, 10.0, 90.0)
	if absf(odds - want_odds) > 0.05:
		_fail("%s odds %.2f != %.2f" % [label, odds, want_odds])
		return
	if expect_ceiling != bool(pure.get("ceiling_applied", false)):
		_fail("%s ceiling_applied=%s want %s" % [label, str(bool(pure.get("ceiling_applied", false))), str(expect_ceiling)])
		return
	if str(def_p.terrain) == "mountains" and str(_bm.call("_land_terrain_key", "mountains")) != "mountain":
		_fail("%s mountains key did not normalize during agreement" % label)
		return
	_pass("%s live=AI=preview=rules att=%.2f def=%.2f" % [label, live_att, live_def])


func _test_off(label: String) -> void:
	if _switch_on():
		_fail("off case %s still enabled" % label)
		return
	_test_naming(false)
	var att_p: Object = _province(NEUSS)
	var def_p: Object = _province(METTMANN)
	if att_p == null or def_p == null:
		_fail("off %s provinces missing" % label)
		return
	var prev: Dictionary = _preview(att_p, def_p)
	var want_att := 100.0 + float(att_p.infrastructure) * 3.0 + float(att_p.development_level) * 2.0
	var want_def := 100.0 + float(def_p.infrastructure) * 3.0 + float(def_p.development_level) * 2.0
	var malus := Rx1RhineCrossing.attack_malus(NEUSS, METTMANN)
	if malus > 0.0:
		want_att *= (1.0 - malus)
	var att_n := _division_count(NEUSS)
	var def_n := _division_count(METTMANN)
	if att_n > 0:
		want_att += float(att_n) * 25.0
	if def_n > 0:
		want_def += float(def_n) * 25.0
	if absf(float(prev.get("attack_power", -1.0)) - want_att) > 0.05 or absf(float(prev.get("defense_power", -1.0)) - want_def) > 0.05:
		_fail("off %s preview %.3f/%.3f != infra %.3f/%.3f" % [
			label, float(prev.get("attack_power", -1.0)), float(prev.get("defense_power", -1.0)), want_att, want_def,
		])
		return
	if prev.has("rules_main_reason"):
		_fail("off %s preview added rules_main_reason" % label)
		return
	var ai_v: Variant = _bm.call("_ai_front_powers", GER, NEUSS, FRA, METTMANN)
	var ai: Dictionary = ai_v if ai_v is Dictionary else {}
	if ai.has("rules_main_reason") or ai.has("rules_modifiers"):
		_fail("off %s AI added rules keys" % label)
		return
	var battle := _battle_dict(PLAINS_FROM, PLAINS_TO)
	_bm.call("_rebuild_land_battle_powers", battle)
	var ev_v: Variant = _bm.call("_tick_one_open_land_battle", battle)
	var ev: Dictionary = ev_v if ev_v is Dictionary else {}
	if ev.has("rules_attacker_power") or ev.has("rules_defender_power") or ev.has("rules_main_reason"):
		_fail("off %s tick added rules keys" % label)
		return
	for key_v in battle.keys():
		var key := str(key_v)
		if key.begins_with("rules_"):
			_fail("off %s battle saved rules key %s" % [label, key])
			return
	var save_v: Variant = _bm.call("get_save_data")
	if save_v is Dictionary:
		var save: Dictionary = save_v
		for key_v2 in save.keys():
			var sk := str(key_v2)
			if "rules" in sk or "combat_rules" in sk:
				_fail("off %s save key %s" % [label, sk])
				return
	_pass("off %s naming raw, preview infra, no new save keys" % label)


func _battle_dict(from_id: int, to_id: int) -> Dictionary:
	var att_fid := "cr1_ger_rhine" if from_id == NEUSS else "cr1_ger_plains"
	var def_fid := "cr1_fra_rhine" if to_id == METTMANN else "cr1_fra_plains"
	var terrain := "mountains" if to_id == METTMANN else "plains"
	return {
		"id": "cr1_%d" % to_id,
		"from_id": from_id,
		"to_id": to_id,
		"att_tag": GER,
		"def_tag": FRA,
		"att_fid": att_fid,
		"def_fid": def_fid,
		"att_fids": [att_fid],
		"def_fids": [def_fid],
		"att_org": 1.0,
		"def_org": 1.0,
		"att_power": 1.0,
		"def_power": 1.0,
		"combat_width": 80.0,
		"terrain": terrain,
		"days_elapsed": 0,
		"att_stance": "press",
	}


func _division_count(pid: int) -> int:
	var raw: Variant = _bm.call("get_divisions_at_province", pid, "")
	if raw is Array:
		return (raw as Array).size()
	return 0


func _province(pid: int) -> Object:
	var raw: Variant = _mm.call("get_province", pid)
	if raw is Object:
		return raw
	return null


func _preview(att: Object, def: Object) -> Dictionary:
	# Loaded at runtime so this script does not compile ProvinceInsight
	# before autoloads exist.
	var scr: Script = load("res://scripts/map/ProvinceInsight.gd") as Script
	if scr == null:
		return {}
	var raw: Variant = scr.call("get_battle_preview", att, def)
	if raw is Dictionary:
		return raw
	return {}


func _eval(inputs: Dictionary) -> Dictionary:
	if _rules == null:
		return {}
	var raw: Variant = _rules.call("evaluate", inputs)
	if raw is Dictionary:
		return raw
	return {}


func _has_mod(result: Dictionary, id: String) -> bool:
	return _mod_mult(result, id) >= 0.0


func _mod_mult(result: Dictionary, id: String) -> float:
	var mods: Variant = result.get("modifiers", [])
	if not (mods is Array):
		return -1.0
	for raw in mods as Array:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		if str(row.get("id", "")) == id:
			if not row.has("side") or not row.has("label") or not row.has("multiplier"):
				return -1.0
			return float(row.get("multiplier", 0.0))
	return -1.0


func _near(a: float, b: float) -> bool:
	return absf(a - b) <= 0.05


func _new_obj(path: String) -> Object:
	var scr: Script = load(path) as Script
	if scr == null:
		return null
	return scr.new()
