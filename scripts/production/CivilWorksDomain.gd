class_name CivilWorksDomain
extends RefCounted

## Two-bucket Civil Works model (Forge Wave 2).
## Construction and Repair each take up to 5 General Factories at +10% each
## (+50% max). A factory is never in both buckets. Leftover General Factories
## past both caps are Idle surplus.

const BUCKET_CAP: int = 5
const BONUS_PER: float = 0.10
const BUCKET_CONSTRUCTION: String = "construction"
const BUCKET_REPAIR: String = "repair"

const NOTE: String = (
	"Civil Works: up to 5 General Factories on Construction (+10% each, +50% max) "
	+ "and up to 5 on Repair (+10% each, +50% max). A factory boosts Construction "
	+ "or Repair, never both. Unassigned factories fill Construction first. "
	+ "Auto-repair shifts them to Repair while provinces or sites are damaged."
)


static func empty_state() -> Dictionary:
	return {
		"construction_ids": PackedInt32Array(),
		"repair_ids": PackedInt32Array(),
		"auto_repair": false,
	}


static func clone_state(raw: Variant) -> Dictionary:
	var st := empty_state()
	if typeof(raw) != TYPE_DICTIONARY:
		return st
	var src: Dictionary = raw
	st["construction_ids"] = _ids_from(src.get("construction_ids", []))
	st["repair_ids"] = _ids_from(src.get("repair_ids", []))
	st["auto_repair"] = bool(src.get("auto_repair", false))
	return st


static func bonus_for_count(count: int) -> float:
	return float(clampi(count, 0, BUCKET_CAP)) * BONUS_PER


static func bonus_pct_for_count(count: int) -> int:
	return int(round(bonus_for_count(count) * 100.0))


static func construction_bonus(state: Dictionary) -> float:
	return bonus_for_count(_ids(state, BUCKET_CONSTRUCTION).size())


static func repair_bonus(state: Dictionary) -> float:
	return bonus_for_count(_ids(state, BUCKET_REPAIR).size())


static func construction_multiplier(state: Dictionary) -> float:
	return 1.0 + construction_bonus(state)


static func repair_multiplier(state: Dictionary) -> float:
	return 1.0 + repair_bonus(state)


static func reconcile(
	state: Dictionary,
	available_ids: Array,
	has_damage: bool,
	auto_fill: bool = true,
) -> Dictionary:
	var st := clone_state(state)
	var available: Dictionary = {}
	var ordered: PackedInt32Array = PackedInt32Array()
	for raw in available_ids:
		var fid := int(raw)
		if fid <= 0 or available.has(fid):
			continue
		available[fid] = true
		ordered.append(fid)
	var construction := _keep_available(_ids(st, BUCKET_CONSTRUCTION), available)
	var repair := _keep_available(_ids(st, BUCKET_REPAIR), available)
	# No double-dipping: construction wins if an id leaked into both.
	repair = _exclude(repair, construction)
	var leftover := _leftover(ordered, construction, repair)
	var auto_repair := bool(st.get("auto_repair", false))
	if auto_repair and has_damage:
		var moved := _shift_into(repair, leftover, construction, BUCKET_CAP)
		repair = moved["dst"]
		leftover = moved["leftover"]
		construction = moved["src"]
	elif auto_repair and not has_damage:
		var back := _shift_into(construction, leftover, repair, BUCKET_CAP)
		construction = back["dst"]
		leftover = back["leftover"]
		repair = back["src"]
	if auto_fill:
		while construction.size() < BUCKET_CAP and leftover.size() > 0:
			construction.append(leftover[0])
			leftover.remove_at(0)
	st["construction_ids"] = construction
	st["repair_ids"] = repair
	st["auto_repair"] = auto_repair
	return st


static func assign_one(state: Dictionary, bucket: String, available_ids: Array) -> Dictionary:
	var st := clone_state(state)
	var available: Array = []
	for raw in available_ids:
		available.append(int(raw))
	st = reconcile(st, available, false, false)
	var dst := _ids(st, bucket)
	if dst.size() >= BUCKET_CAP:
		return st
	var leftover := _leftover(
		_to_packed(available),
		_ids(st, BUCKET_CONSTRUCTION),
		_ids(st, BUCKET_REPAIR),
	)
	if leftover.is_empty():
		return st
	dst.append(leftover[0])
	if bucket == BUCKET_REPAIR:
		st["repair_ids"] = dst
	else:
		st["construction_ids"] = dst
	return st


static func unassign_one(state: Dictionary, bucket: String) -> Dictionary:
	var st := clone_state(state)
	var dst := _ids(st, bucket)
	if dst.is_empty():
		return st
	dst.remove_at(dst.size() - 1)
	if bucket == BUCKET_REPAIR:
		st["repair_ids"] = dst
	else:
		st["construction_ids"] = dst
	return st


static func snapshot(
	state: Dictionary,
	available_count: int,
	has_damage: bool,
) -> Dictionary:
	var st := clone_state(state)
	var construction_n := _ids(st, BUCKET_CONSTRUCTION).size()
	var repair_n := _ids(st, BUCKET_REPAIR).size()
	var assigned := construction_n + repair_n
	var idle := maxi(available_count - assigned, 0)
	var surplus := idle
	return {
		"construction": construction_n,
		"repair": repair_n,
		"construction_ids": _ids(st, BUCKET_CONSTRUCTION),
		"repair_ids": _ids(st, BUCKET_REPAIR),
		"construction_bonus": construction_bonus(st),
		"repair_bonus": repair_bonus(st),
		"construction_pct": bonus_pct_for_count(construction_n),
		"repair_pct": bonus_pct_for_count(repair_n),
		"construction_multiplier": construction_multiplier(st),
		"repair_multiplier": repair_multiplier(st),
		"auto_repair": bool(st.get("auto_repair", false)),
		"has_damage": has_damage,
		"available_general": available_count,
		"assigned_civil": assigned,
		"idle": idle,
		"surplus": surplus,
		"idle_label": idle_label(idle),
		"construction_header": bucket_header("Construction", construction_n),
		"repair_header": bucket_header("Repair", repair_n),
		"note": NOTE,
		"over_assigned": assigned > available_count,
	}


static func bucket_header(name: String, count: int) -> String:
	var pct := bonus_pct_for_count(count)
	var cap_bit := " MAX" if count >= BUCKET_CAP else ""
	return "%s: %d / %d (+%d%%%s)" % [name, count, BUCKET_CAP, pct, cap_bit]


static func idle_label(idle: int) -> String:
	if idle <= 0:
		return "Idle General Factories: 0"
	return "Idle General Factories: %d (surplus)" % idle


static func _ids(state: Dictionary, bucket: String) -> PackedInt32Array:
	if bucket == BUCKET_REPAIR:
		return _ids_from(state.get("repair_ids", []))
	return _ids_from(state.get("construction_ids", []))


static func _ids_from(raw: Variant) -> PackedInt32Array:
	var out := PackedInt32Array()
	var seen: Dictionary = {}
	if raw is PackedInt32Array:
		for fid in raw:
			if int(fid) > 0 and not seen.has(int(fid)):
				seen[int(fid)] = true
				out.append(int(fid))
		return out
	if typeof(raw) == TYPE_ARRAY:
		for item in raw as Array:
			var fid := int(item)
			if fid > 0 and not seen.has(fid):
				seen[fid] = true
				out.append(fid)
	return out


static func _keep_available(ids: PackedInt32Array, available: Dictionary) -> PackedInt32Array:
	var out := PackedInt32Array()
	for fid in ids:
		if available.has(fid):
			out.append(fid)
	return out


static func _exclude(ids: PackedInt32Array, blocked: PackedInt32Array) -> PackedInt32Array:
	var block: Dictionary = {}
	for fid in blocked:
		block[fid] = true
	var out := PackedInt32Array()
	for fid in ids:
		if not block.has(fid):
			out.append(fid)
	return out


static func _leftover(
	ordered: PackedInt32Array,
	construction: PackedInt32Array,
	repair: PackedInt32Array,
) -> PackedInt32Array:
	var used: Dictionary = {}
	for fid in construction:
		used[fid] = true
	for fid in repair:
		used[fid] = true
	var out := PackedInt32Array()
	for fid in ordered:
		if not used.has(fid):
			out.append(fid)
	return out


static func _shift_into(
	dst: PackedInt32Array,
	leftover: PackedInt32Array,
	src: PackedInt32Array,
	cap: int,
) -> Dictionary:
	var d := dst
	var left := leftover
	var s := src
	while d.size() < cap and left.size() > 0:
		d.append(left[0])
		left.remove_at(0)
	while d.size() < cap and s.size() > 0:
		var last := s[s.size() - 1]
		s.remove_at(s.size() - 1)
		d.append(last)
	return {"dst": d, "leftover": left, "src": s}


static func _to_packed(ids: Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	for raw in ids:
		out.append(int(raw))
	return out
