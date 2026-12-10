# scripts/combat/LandBattleAi.gd
## Budgeted AI start_land_battle planner. Mirrors land_battle_ai_init_product.
## Campaign slice: plan_marches (enqueue_own_land_march) + plan_follow_on (start_land_battle).
## Interactive F5 only — never one-tick execute_province_assault, never full daily combat.
class_name LandBattleAi
extends RefCounted

const HARD_MAX_STARTS_PER_DAY := 1
const HARD_MAX_MARCHES_PER_DAY := 1
const HARD_MAX_FOLLOW_ON := 1
const HARD_MAX_OPEN_PER_TAG := 2
const MIN_AGGRESSION_TO_START := 0.45
const MIN_AGGRESSION_VS_PLAYER := 0.40
const SCAN_TAGS_PER_DAY := 2
## SIM-1104-B: AI opens a defended hex only at this attacker:defender power ratio.
const MIN_ATTACK_STRENGTH_RATIO := 1.5

const PERSONALITY_AGGRESSION := {
	"GER": 0.88,
	"SOV": 0.70,
	"USA": 0.55,
	"ENG": 0.50,
	"FRA": 0.45,
	"ITA": 0.60,
	"JAP": 0.75,
	"POL": 0.52,
}

## Nation-tag tables moved to res://data/diplomacy/nation_tag_lists.json.
## CHI is absent from world_full on purpose for now; adding China to world_full is a separate later decision (OP, Dec 10 2026).
const NATION_TAG_LISTS_PATH := "res://data/diplomacy/nation_tag_lists.json"
const SCENARIO_WORLD_FULL := "res://data/scenarios/world_full.json"
const SCENARIO_WORLD_ACCURATE := "res://data/scenarios/world_accurate.json"
const OWNERSHIP_WORLD_FULL := "res://data/provinces_world_full"
const OWNERSHIP_WORLD_ACCURATE := "res://data/provinces_world_accurate"

static var _lists_ready: bool = false
static var _lists_error: String = ""
static var _democracy_tags: Array = []
static var _declare_extra_targets: Array = []
static var _preferred_foes: Dictionary = {}
static var _tag_sets_ready: bool = false
static var _tag_sets_error: String = ""
static var _shipped_tags: Dictionary = {}
static var _world_full_tags: Dictionary = {}
static var _tag_sources: PackedStringArray = PackedStringArray()


static func personality_aggression(tag: String) -> float:
	var t := tag.strip_edges().to_upper()
	if PERSONALITY_AGGRESSION.has(t):
		return float(PERSONALITY_AGGRESSION[t])
	return 0.5


static func score_opportunity(opp: Dictionary, player_tag: String = "") -> float:
	var tag := str(opp.get("tag", opp.get("att_tag", ""))).strip_edges().to_upper()
	var foe := str(opp.get("defender_tag", opp.get("def_tag", ""))).strip_edges().to_upper()
	var player := player_tag.strip_edges().to_upper()
	var score := personality_aggression(tag) * 10.0
	var prefs: Array = preferred_foes(tag)
	if not foe.is_empty() and prefs.has(foe):
		score += 2.5
	if not player.is_empty() and foe == player:
		score += 4.0
	if bool(opp.get("has_formation", false)):
		score += 3.0
	var dfn := float(opp.get("defender_power", 80.0))
	if dfn <= 60.0:
		score += 1.5
	elif dfn <= 75.0:
		score += 0.8
	# SIM-1104-B: a fair fight outranks the empty-hex walk when both exist.
	if bool(opp.get("empty_hex", false)):
		score -= 4.0
	elif attack_ratio_ok(opp) and opp.has("attacker_power"):
		score += 5.0
	return score


static func should_initiate(
	opp: Dictionary,
	player_tag: String = "",
	open_for_tag: int = 0,
	max_open: int = HARD_MAX_OPEN_PER_TAG,
) -> bool:
	if open_for_tag >= max_open:
		return false
	if not bool(opp.get("has_formation", false)):
		return false
	var tag := str(opp.get("tag", opp.get("att_tag", ""))).strip_edges().to_upper()
	var foe := str(opp.get("defender_tag", opp.get("def_tag", ""))).strip_edges().to_upper()
	var player := player_tag.strip_edges().to_upper()
	if not tag.is_empty() and tag == player:
		return false
	if not attack_ratio_ok(opp):
		return false
	var agr := personality_aggression(tag)
	var vs_player := not player.is_empty() and foe == player
	if vs_player:
		if agr < MIN_AGGRESSION_VS_PLAYER:
			return false
		return float(opp.get("score", 0.0)) >= 6.0
	if agr < MIN_AGGRESSION_TO_START:
		return false
	return float(opp.get("score", 0.0)) >= 7.0


static func attack_ratio_ok(opp: Dictionary, min_ratio: float = -1.0) -> bool:
	if bool(opp.get("empty_hex", false)):
		return true
	if not opp.has("attacker_power"):
		return true
	var def_p := float(opp.get("defender_power", 0.0))
	if def_p <= 1.0:
		return true
	var need := MIN_ATTACK_STRENGTH_RATIO
	if min_ratio > 0.0:
		need = min_ratio
	elif opp.has("min_ratio"):
		need = maxf(float(opp.get("min_ratio", MIN_ATTACK_STRENGTH_RATIO)), 1.0)
	return float(opp.get("attacker_power", 0.0)) + 0.0001 >= def_p * need


static func plan_day(
	opportunities: Array,
	player_tag: String = "GER",
	day_index: int = 0,
	open_hexes: Array = [],
	open_per_tag: Dictionary = {},
	max_starts: int = HARD_MAX_STARTS_PER_DAY,
) -> Dictionary:
	var player := player_tag.strip_edges().to_upper()
	if player.is_empty():
		player = "GER"
	var cap := clampi(int(max_starts), 1, 2)
	var busy: Dictionary = {}
	for hx in open_hexes:
		var pid := int(hx)
		if pid > 0:
			busy[pid] = true
	var scored: Array = []
	for raw in opportunities:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var src: Dictionary = raw
		var tag := str(src.get("tag", src.get("att_tag", ""))).strip_edges().to_upper()
		if tag.is_empty() or tag == player:
			continue
		var to_id := int(src.get("to_id", src.get("province_id", 0)))
		var from_id := int(src.get("from_id", src.get("from_province_id", 0)))
		if to_id <= 0 or from_id <= 0:
			continue
		if busy.has(to_id) or busy.has(from_id):
			continue
		var fid := str(src.get("formation_id", src.get("att_fid", ""))).strip_edges()
		var row := {
			"tag": tag,
			"from_id": from_id,
			"to_id": to_id,
			"defender_tag": str(src.get("defender_tag", src.get("def_tag", ""))).strip_edges().to_upper(),
			"formation_id": fid,
			"has_formation": bool(src.get("has_formation", false)) or not fid.is_empty(),
			"defender_power": float(src.get("defender_power", 80.0)),
			"empty_hex": bool(src.get("empty_hex", false)),
			"live_api": "start_land_battle",
		}
		if src.has("attacker_power"):
			row["attacker_power"] = float(src.get("attacker_power", 0.0))
		row["score"] = score_opportunity(row, player)
		var already := int(open_per_tag.get(tag, 0))
		if not should_initiate(row, player, already):
			continue
		scored.append(row)
	scored.sort_custom(func(a, b):
		var ds := float(b.get("score", 0.0)) - float(a.get("score", 0.0))
		if absf(ds) > 0.0001:
			return ds > 0.0
		return str(a.get("tag", "")) < str(b.get("tag", ""))
	)
	if scored.size() > 1:
		var top := float((scored[0] as Dictionary).get("score", 0.0))
		var ties: Array = []
		var rest: Array = []
		for item in scored:
			var row2: Dictionary = item
			if top - float(row2.get("score", 0.0)) <= 2.0:
				ties.append(row2)
			else:
				rest.append(row2)
		if ties.size() > 1:
			var start := int(day_index) % ties.size()
			var rotated: Array = []
			for i in range(ties.size()):
				rotated.append(ties[(start + i) % ties.size()])
			scored = rotated + rest
	var picks: Array = []
	for i in range(mini(cap, scored.size())):
		picks.append(scored[i])
	return {
		"ok": true,
		"picks": picks,
		"started_n": picks.size(),
		"eligible_n": scored.size(),
		"player_tag": player,
		"day_index": int(day_index),
		"max_starts": cap,
		"live_api": "start_land_battle",
		"never_instant": true,
	}


static func score_march_to_front(opp: Dictionary, player_tag: String = "") -> float:
	var tag := str(opp.get("tag", opp.get("att_tag", ""))).strip_edges().to_upper()
	var foe := str(opp.get("defender_tag", opp.get("def_tag", ""))).strip_edges().to_upper()
	var player := player_tag.strip_edges().to_upper()
	var score := personality_aggression(tag) * 10.0
	var prefs: Array = preferred_foes(tag)
	if not foe.is_empty() and prefs.has(foe):
		score += 2.5
	if not player.is_empty() and foe == player:
		score += 4.0
	if bool(opp.get("at_rear", false)) or bool(opp.get("at_capital", false)):
		score += 2.0
	if bool(opp.get("has_own_path", false)):
		score += 3.0
	if bool(opp.get("dest_is_own_land", true)):
		score += 1.0
	return score


static func should_enqueue_march(
	opp: Dictionary,
	player_tag: String = "",
	marches_today: int = 0,
	max_marches: int = HARD_MAX_MARCHES_PER_DAY,
) -> bool:
	if marches_today >= max_marches:
		return false
	var tag := str(opp.get("tag", opp.get("att_tag", ""))).strip_edges().to_upper()
	var player := player_tag.strip_edges().to_upper()
	if not tag.is_empty() and not player.is_empty() and tag == player:
		return false
	if bool(opp.get("already_marching", false)) or bool(opp.get("is_marching", false)):
		return false
	if bool(opp.get("in_combat", false)) or bool(opp.get("is_in_combat", false)):
		return false
	if opp.has("dest_is_own_land") and not bool(opp.get("dest_is_own_land", false)):
		return false
	var dest := int(opp.get("dest_id", 0))
	if dest <= 0:
		return false
	if not bool(opp.get("has_own_path", false)):
		return false
	var fid := str(opp.get("formation_id", opp.get("fid", ""))).strip_edges()
	if fid.is_empty():
		return false
	return true


static func should_follow_on(
	aar: Dictionary,
	player_tag: String = "",
	open_hexes: Array = [],
	follow_ons_today: int = 0,
	max_follow_on: int = HARD_MAX_FOLLOW_ON,
) -> bool:
	if aar.is_empty():
		return false
	if follow_ons_today >= max_follow_on:
		return false
	if str(aar.get("winner", "")).strip_edges().to_lower() != "attacker":
		return false
	var next_pid := int(aar.get("next_pid", 0))
	if next_pid <= 0:
		return false
	var fid := str(aar.get("fid", aar.get("formation_id", aar.get("att_fid", "")))).strip_edges()
	if fid.is_empty():
		return false
	var tag := str(aar.get("tag", aar.get("att_tag", ""))).strip_edges().to_upper()
	var player := player_tag.strip_edges().to_upper()
	if not tag.is_empty() and not player.is_empty() and tag == player:
		return false
	var busy: Dictionary = {}
	for hx in open_hexes:
		var pid := int(hx)
		if pid > 0:
			busy[pid] = true
	if busy.has(next_pid):
		return false
	return true


static func plan_marches(
	opportunities: Array,
	player_tag: String = "GER",
	day_index: int = 0,
	marching_fids: Array = [],
	combat_fids: Array = [],
	max_marches: int = HARD_MAX_MARCHES_PER_DAY,
) -> Dictionary:
	var player := player_tag.strip_edges().to_upper()
	if player.is_empty():
		player = "GER"
	var hard := HARD_MAX_MARCHES_PER_DAY
	if int(max_marches) > HARD_MAX_MARCHES_PER_DAY:
		hard = mini(int(max_marches), 3)
	var cap := clampi(int(max_marches), 0, hard)
	var marching: Dictionary = {}
	for raw_m in marching_fids:
		var mid := str(raw_m).strip_edges()
		if not mid.is_empty():
			marching[mid] = true
	var combat: Dictionary = {}
	for raw_c in combat_fids:
		var cid := str(raw_c).strip_edges()
		if not cid.is_empty():
			combat[cid] = true
	var scored: Array = []
	for raw in opportunities:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var src: Dictionary = raw
		var tag := str(src.get("tag", src.get("att_tag", ""))).strip_edges().to_upper()
		if tag.is_empty() or tag == player:
			continue
		var dest := int(src.get("dest_id", 0))
		var station := int(src.get("from_id", src.get("station_id", 0)))
		var fid := str(src.get("formation_id", src.get("fid", ""))).strip_edges()
		if dest <= 0 or fid.is_empty():
			continue
		if marching.has(fid) or combat.has(fid):
			continue
		var row := {
			"tag": tag,
			"from_id": station,
			"dest_id": dest,
			"to_id": int(src.get("to_id", src.get("province_id", 0))),
			"defender_tag": str(src.get("defender_tag", src.get("def_tag", ""))).strip_edges().to_upper(),
			"formation_id": fid,
			"has_own_path": bool(src.get("has_own_path", false)),
			"at_rear": bool(src.get("at_rear", false)) or bool(src.get("at_capital", false)),
			"at_capital": bool(src.get("at_capital", false)),
			"dest_is_own_land": bool(src.get("dest_is_own_land", true)),
			"already_marching": bool(src.get("already_marching", false)) or bool(src.get("is_marching", false)),
			"in_combat": bool(src.get("in_combat", false)) or bool(src.get("is_in_combat", false)),
			"live_api": "enqueue_own_land_march",
		}
		row["score"] = score_march_to_front(row, player)
		if not should_enqueue_march(row, player, 0, cap):
			continue
		scored.append(row)
	scored.sort_custom(func(a, b):
		var ds := float(b.get("score", 0.0)) - float(a.get("score", 0.0))
		if absf(ds) > 0.0001:
			return ds > 0.0
		return str(a.get("tag", "")) < str(b.get("tag", ""))
	)
	var picks: Array = []
	for i in range(mini(cap, scored.size())):
		picks.append(scored[i])
	return {
		"ok": true,
		"picks": picks,
		"marched_n": picks.size(),
		"eligible_n": scored.size(),
		"player_tag": player,
		"day_index": int(day_index),
		"max_marches": cap,
		"live_api": "enqueue_own_land_march",
		"never_instant": true,
	}


static func plan_follow_on(
	aar: Dictionary,
	player_tag: String = "",
	open_hexes: Array = [],
	max_follow_on: int = HARD_MAX_FOLLOW_ON,
) -> Dictionary:
	var cap := clampi(int(max_follow_on), 0, HARD_MAX_FOLLOW_ON)
	var empty := {
		"ok": true,
		"picks": [],
		"started_n": 0,
		"player_tag": player_tag.strip_edges().to_upper(),
		"max_follow_on": cap,
		"live_api": "start_land_battle",
		"never_instant": true,
	}
	if cap <= 0 or not should_follow_on(aar, player_tag, open_hexes, 0, cap):
		return empty
	var fid := str(aar.get("fid", aar.get("formation_id", aar.get("att_fid", "")))).strip_edges()
	var pick := {
		"tag": str(aar.get("tag", aar.get("att_tag", ""))).strip_edges().to_upper(),
		"to_id": int(aar.get("next_pid", 0)),
		"from_id": int(aar.get("from_id", aar.get("stage", 0))),
		"formation_id": fid,
		"live_api": "start_land_battle",
	}
	return {
		"ok": true,
		"picks": [pick],
		"started_n": 1,
		"player_tag": player_tag.strip_edges().to_upper(),
		"max_follow_on": cap,
		"live_api": "start_land_battle",
		"never_instant": true,
	}


static func democracy_tags() -> Array:
	_ensure_lists()
	return _democracy_tags.duplicate()


static func declare_extra_targets() -> Array:
	_ensure_lists()
	return _declare_extra_targets.duplicate()


## Copy of the ordered foe list. Missing tags return an empty array, same as the old dict get.
static func preferred_foes(tag: String) -> Array:
	_ensure_lists()
	var key := tag.strip_edges().to_upper()
	var raw: Variant = _preferred_foes.get(key, [])
	if raw is Array:
		return (raw as Array).duplicate()
	return []


static func tag_in_world_full(tag: String) -> bool:
	var err := _ensure_tag_sets()
	if not err.is_empty():
		return false
	return _world_full_tags.has(tag.strip_edges().to_upper())


static func tag_in_shipped_scenarios(tag: String) -> bool:
	var err := _ensure_tag_sets()
	if not err.is_empty():
		return false
	return _shipped_tags.has(tag.strip_edges().to_upper())


static func world_full_tag_count() -> int:
	_ensure_tag_sets()
	return _world_full_tags.size()


static func shipped_scenario_tag_count() -> int:
	_ensure_tag_sets()
	return _shipped_tags.size()


static func shipped_scenario_tag_sources() -> PackedStringArray:
	_ensure_tag_sets()
	return _tag_sources.duplicate()


## Empty string when data matches the schema. Names the file and the problem otherwise.
static func nation_tag_lists_schema_error(data: Variant, source_name: String = NATION_TAG_LISTS_PATH) -> String:
	var sets_err := _ensure_tag_sets()
	if not sets_err.is_empty():
		return sets_err
	if not (data is Dictionary):
		return "nation_tag_lists: %s is not a JSON object" % source_name
	var body: Dictionary = data
	var required: Array = ["democracy_tags", "declare_extra_targets", "preferred_foes"]
	for key_v in required:
		var key := str(key_v)
		if not body.has(key):
			return "nation_tag_lists: %s missing key %s" % [source_name, key]
	var dem_err := _string_tag_array_error(body.get("democracy_tags"), source_name, "democracy_tags")
	if not dem_err.is_empty():
		return dem_err
	var extra_err := _string_tag_array_error(body.get("declare_extra_targets"), source_name, "declare_extra_targets")
	if not extra_err.is_empty():
		return extra_err
	var prefs_v: Variant = body.get("preferred_foes")
	if not (prefs_v is Dictionary):
		return "nation_tag_lists: %s preferred_foes is not an object" % source_name
	var prefs: Dictionary = prefs_v
	for foe_key in prefs.keys():
		var key_err := _tag_member_error(str(foe_key), source_name, "preferred_foes key")
		if not key_err.is_empty():
			return key_err
		var row_err := _string_tag_array_error(prefs[foe_key], source_name, "preferred_foes.%s" % str(foe_key))
		if not row_err.is_empty():
			return row_err
	return ""


static func nation_tag_lists_error_for_text(text: String, source_name: String = NATION_TAG_LISTS_PATH) -> String:
	var parsed: Variant = JSON.parse_string(text)
	if parsed == null:
		return "nation_tag_lists: %s is not valid JSON" % source_name
	return nation_tag_lists_schema_error(parsed, source_name)


static func nation_tag_lists_error_for_path(path: String) -> String:
	if not FileAccess.file_exists(path):
		return "nation_tag_lists: missing file %s" % path
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return "nation_tag_lists: unreadable file %s" % path
	var text := f.get_as_text()
	f.close()
	return nation_tag_lists_error_for_text(text, path)


static func _ensure_lists() -> void:
	if _lists_ready:
		return
	_lists_ready = true
	var err := nation_tag_lists_error_for_path(NATION_TAG_LISTS_PATH)
	if not err.is_empty():
		_lists_error = err
		push_error(err)
		return
	var f := FileAccess.open(NATION_TAG_LISTS_PATH, FileAccess.READ)
	if f == null:
		_lists_error = "nation_tag_lists: unreadable file %s" % NATION_TAG_LISTS_PATH
		push_error(_lists_error)
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		_lists_error = "nation_tag_lists: %s is not a JSON object" % NATION_TAG_LISTS_PATH
		push_error(_lists_error)
		return
	_store_lists(parsed)


static func _store_lists(data: Dictionary) -> void:
	var demos: Variant = data.get("democracy_tags", [])
	if demos is Array:
		_democracy_tags = (demos as Array).duplicate()
	var extras: Variant = data.get("declare_extra_targets", [])
	if extras is Array:
		_declare_extra_targets = (extras as Array).duplicate()
	var prefs_v: Variant = data.get("preferred_foes", {})
	if not (prefs_v is Dictionary):
		return
	var prefs_in: Dictionary = prefs_v
	for key_v in prefs_in.keys():
		var row_v: Variant = prefs_in[key_v]
		if row_v is Array:
			_preferred_foes[str(key_v)] = (row_v as Array).duplicate()


static func _ensure_tag_sets() -> String:
	if _tag_sets_ready:
		return _tag_sets_error
	var shipped: Dictionary = {}
	var full_tags: Dictionary = {}
	var sources_acc: Array = []
	var err := _fill_tag_sets(shipped, full_tags, sources_acc)
	var packed := PackedStringArray()
	for item in sources_acc:
		packed.append(str(item))
	_shipped_tags = shipped
	_world_full_tags = full_tags
	_tag_sources = packed
	_tag_sets_error = err
	_tag_sets_ready = true
	return err


static func _fill_tag_sets(shipped: Dictionary, full_tags: Dictionary, sources: Array) -> String:
	var full_read: Dictionary = _read_json_object(SCENARIO_WORLD_FULL)
	if not bool(full_read.get("ok", false)):
		return str(full_read.get("error", ""))
	sources.append(SCENARIO_WORLD_FULL)
	var full_err := _add_country_tags(full_read.get("data"), SCENARIO_WORLD_FULL, full_tags)
	if not full_err.is_empty():
		return full_err
	var ship_full_err := _add_country_tags(full_read.get("data"), SCENARIO_WORLD_FULL, shipped)
	if not ship_full_err.is_empty():
		return ship_full_err
	var own_full_err := _add_ownership_dir(OWNERSHIP_WORLD_FULL, full_tags, sources)
	if not own_full_err.is_empty():
		return own_full_err
	var own_ship_err := _add_ownership_dir(OWNERSHIP_WORLD_FULL, shipped, sources)
	if not own_ship_err.is_empty():
		return own_ship_err
	var acc_read: Dictionary = _read_json_object(SCENARIO_WORLD_ACCURATE)
	if not bool(acc_read.get("ok", false)):
		return str(acc_read.get("error", ""))
	sources.append(SCENARIO_WORLD_ACCURATE)
	var acc_err := _add_country_tags(acc_read.get("data"), SCENARIO_WORLD_ACCURATE, shipped)
	if not acc_err.is_empty():
		return acc_err
	return _add_ownership_dir(OWNERSHIP_WORLD_ACCURATE, shipped, sources)


static func _read_json_object(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {"ok": false, "error": "nation_tag_lists: missing file %s" % path}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "nation_tag_lists: unreadable file %s" % path}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	if not (parsed is Dictionary):
		return {"ok": false, "error": "nation_tag_lists: %s is not a JSON object" % path}
	return {"ok": true, "error": "", "data": parsed}


static func _add_country_tags(data: Variant, path: String, into: Dictionary) -> String:
	if not (data is Dictionary):
		return "nation_tag_lists: %s is not a JSON object" % path
	var countries: Variant = (data as Dictionary).get("countries", [])
	if not (countries is Array):
		return "nation_tag_lists: %s countries is not an array" % path
	for row_v in countries:
		if not (row_v is Dictionary):
			return "nation_tag_lists: %s countries entry is not an object" % path
		var tag := str((row_v as Dictionary).get("tag", "")).strip_edges().to_upper()
		if not tag.is_empty():
			into[tag] = true
	return ""


static func _add_ownership_dir(dir_path: String, into: Dictionary, sources: Array) -> String:
	var dir := DirAccess.open(dir_path)
	if dir == null:
		return "nation_tag_lists: cannot open %s" % dir_path
	var names: PackedStringArray = dir.get_files()
	names.sort()
	var found := 0
	for name in names:
		if not name.begins_with("province_ownership_") or not name.ends_with(".json"):
			continue
		found += 1
		var path := dir_path.path_join(name)
		var read: Dictionary = _read_json_object(path)
		if not bool(read.get("ok", false)):
			return str(read.get("error", ""))
		if not sources.has(path):
			sources.append(path)
		var owners_err := _add_owner_tags(read.get("data"), path, into)
		if not owners_err.is_empty():
			return owners_err
	if found == 0:
		return "nation_tag_lists: no province_ownership_*.json in %s" % dir_path
	return ""


static func _add_owner_tags(data: Variant, path: String, into: Dictionary) -> String:
	if not (data is Dictionary):
		return "nation_tag_lists: %s is not a JSON object" % path
	var owners: Variant = (data as Dictionary).get("owners", {})
	if not (owners is Dictionary):
		return "nation_tag_lists: %s owners is not an object" % path
	var table: Dictionary = owners
	for pid_key in table.keys():
		var tag := str(table[pid_key]).strip_edges().to_upper()
		if not tag.is_empty():
			into[tag] = true
	return ""


static func _string_tag_array_error(value: Variant, source_name: String, label: String) -> String:
	if not (value is Array):
		return "nation_tag_lists: %s %s is not an array" % [source_name, label]
	var arr: Array = value
	for i in arr.size():
		var elem: Variant = arr[i]
		if not (elem is String):
			return "nation_tag_lists: %s %s element %d is not a string" % [source_name, label, i]
		var tag_err := _tag_member_error(str(elem), source_name, "%s element %d" % [label, i])
		if not tag_err.is_empty():
			return tag_err
	return ""


static func _tag_member_error(tag: String, source_name: String, where: String) -> String:
	if not _is_upper_tag(tag):
		return "nation_tag_lists: %s %s '%s' is not an upper-case 3-letter tag" % [source_name, where, tag]
	if not _shipped_tags.has(tag):
		return "nation_tag_lists: %s tag %s is not in the shipped scenario tag union (world_full + world_accurate)" % [source_name, tag]
	return ""


static func _is_upper_tag(tag: String) -> bool:
	if tag.length() != 3:
		return false
	for i in 3:
		var code := tag.unicode_at(i)
		if code < 65 or code > 90:
			return false
	return true
