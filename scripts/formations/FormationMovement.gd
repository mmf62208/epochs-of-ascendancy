class_name FormationMovement
extends RefCounted

## Bridge for division map movement orders. Engineer repair deployment uses the same path
## as future general formation movement (move_to_province order type).
## Own-land march queue mirrors tools/map_generation/lib/unit_own_land_march_product.py

const ORDER_MOVE_TO_PROVINCE := "move_to_province"
const ORDER_OWN_LAND_MARCH := "own_land_march"
const ORDER_NAVAL_MOVE := "naval_move"
const ORDER_AIR_REBASE := "air_rebase"
const NAVAL_HOP_DAYS := 1.0
const AIR_REBASE_DAYS := 0.5

const BASE_HOP_DAYS := 1.0
const HOP_DAYS_MIN := 0.25
const HOP_DAYS_MAX := 3.0
const INFANTRY_SPEED := 1.0
const ARMOR_SPEED := 1.5
const MOUNTAIN_INFANTRY_DISCOUNT := 0.70
const ARMOR_MOUNTAIN_PENALTY := 1.60

## fid -> {path, hop_index, progress, hop_cost, dest_id, tag, from_id}
static var _orders: Dictionary = {}


## Move any land division to a province (registers presence + updates stationed_province_id).
## Hop-commit / arrive only — player clicks enqueue_own_land_march.
static func move_formation_to_province(
	formation_id: String,
	province_id: int,
	country_tag: String = "",
) -> Dictionary:
	if typeof(SupplyManager) == TYPE_NIL:
		return {"ok": false, "error": "SupplyManager unavailable"}
	return SupplyManager.move_formation_to_province(formation_id, province_id, country_tag)


## Engineer-capable divisions only — same movement pipeline, validates engineer brigades.
static func move_engineer_formation_to_province(
	formation_id: String,
	province_id: int,
	country_tag: String = "",
) -> Dictionary:
	if typeof(SupplyManager) == TYPE_NIL:
		return {"ok": false, "error": "SupplyManager unavailable"}
	return SupplyManager.deploy_engineer_formation_to_province(formation_id, province_id, country_tag)


static func _clamp(v: float, lo: float, hi: float) -> float:
	return maxf(lo, minf(hi, v))


static func hop_days(terrain: String, infra: float, template_speed: float, template_kind: String = "infantry") -> float:
	# mirrors unit_own_land_march_product.hop_days
	var terr := str(terrain).strip_edges().to_lower()
	if terr.is_empty():
		terr = "plains"
	var kind := str(template_kind).strip_edges().to_lower()
	if kind.is_empty():
		kind = "infantry"
	var days := BASE_HOP_DAYS * _terrain_cost(terr) * _infra_cost(infra) * _speed_cost(template_speed)
	if terr == "mountain" and "mountain" in kind:
		days *= MOUNTAIN_INFANTRY_DISCOUNT
	if terr == "mountain" and _is_armor_motor(kind):
		days *= ARMOR_MOUNTAIN_PENALTY
	return _clamp(days, HOP_DAYS_MIN, HOP_DAYS_MAX)


static func calendar_days(eta: float) -> int:
	if eta <= 0.0:
		return 0
	return maxi(1, int(ceili(eta - 1e-9)))


static func march_legal(dest_owner: String, player_tag: String, dest_is_land: bool) -> bool:
	if not dest_is_land:
		return false
	var owner := dest_owner.strip_edges().to_upper()
	var tag := player_tag.strip_edges().to_upper()
	return not owner.is_empty() and owner == tag


static func _pids_adjacent(a: int, b: int) -> bool:
	if a <= 0 or b <= 0 or a == b or typeof(MapManager) == TYPE_NIL:
		return false
	if MapManager.has_method("are_provinces_adjacent"):
		if bool(MapManager.are_provinces_adjacent(a, b)):
			return true
	if MapManager.has_method("get_adjacent_provinces"):
		for nv in MapManager.get_adjacent_provinces(a, true):
			if int(nv) == b:
				return true
	return false


static func _is_land_march_formation(formation: Object) -> bool:
	if formation == null:
		return false
	var ft := str(formation.formation_type) if "formation_type" in formation else ""
	if ft == Formation.TYPE_AIR_WING or ft == Formation.TYPE_AIR_SQUADRON or ft == Formation.TYPE_AIR_GROUP:
		return false
	if ft == Formation.TYPE_FLEET or ft == Formation.TYPE_TASK_FORCE or ft == Formation.TYPE_SHIP:
		return false
	if ft == Formation.TYPE_SPACE_WING or ft == Formation.TYPE_ORBITAL_GROUP:
		return false
	return true


static func _province_undefended_for(pid: int, owner_tag: String) -> bool:
	var tag := owner_tag.strip_edges().to_upper()
	if pid <= 0 or tag.is_empty():
		return false
	if typeof(BattleManager) == TYPE_NIL or not BattleManager.has_method("get_divisions_at_province"):
		return true
	var rows: Array = BattleManager.get_divisions_at_province(pid, tag)
	return rows.is_empty()


static func _at_war_with(tag: String, other: String) -> bool:
	var a := tag.strip_edges().to_upper()
	var b := other.strip_edges().to_upper()
	if a.is_empty() or b.is_empty() or a == b:
		return false
	if typeof(WarStateDomain) == TYPE_NIL:
		return false
	return bool(WarStateDomain.is_at_war(a, b))


## Adjacent undefended enemy land, at war — one-hop advance that flips control on arrival.
static func can_advance_undefended_enemy(
	formation: Object,
	from_id: int,
	dest: Province,
	player_tag: String,
) -> bool:
	if formation == null or dest == null:
		return false
	if not _is_land_march_formation(formation):
		return false
	if bool(dest.is_sea):
		return false
	var tag := player_tag.strip_edges().to_upper()
	var owner := _ctrl_tag(dest)
	if tag.is_empty() or owner.is_empty() or owner == tag:
		return false
	if not _at_war_with(tag, owner):
		return false
	var dest_id := int(dest.id) if "id" in dest else -1
	if dest_id <= 0 or from_id <= 0 or not _pids_adjacent(from_id, dest_id):
		return false
	return _province_undefended_for(dest_id, owner)


static func _terrain_cost(terrain: String) -> float:
	match terrain:
		"plains":
			return 1.0
		"hills":
			return 1.20
		"forest":
			return 1.25
		"desert":
			return 1.30
		"urban":
			return 1.15
		"jungle":
			return 1.50
		"marsh", "marshes", "swamp":
			return 1.60
		"mountain", "mountains", "alpine":
			return 1.80
		_:
			return 1.0


static func _infra_cost(infra: float) -> float:
	var x := _clamp(float(infra), 0.0, 1.0)
	return 1.5 - 0.5 * x


static func _speed_cost(template_speed: float) -> float:
	var spd := float(template_speed)
	if spd <= 1e-9:
		return HOP_DAYS_MAX / BASE_HOP_DAYS
	return 1.0 / spd


static func _is_armor_motor(kind: String) -> bool:
	return "armor" in kind or "armour" in kind or "motor" in kind or "mech" in kind


static func _norm_terrain(raw: String) -> String:
	var t := raw.strip_edges().to_lower()
	if t in ["mountain", "mountains", "alpine", "snow_capped"]:
		return "mountain"
	if t in ["marsh", "marshes", "swamp", "wetland"]:
		return "marsh"
	if t in ["hills", "hill", "highland"]:
		return "hills"
	if t in ["forest", "woods"]:
		return "forest"
	if t in ["urban", "metro"]:
		return "urban"
	if t in ["desert", "arid"]:
		return "desert"
	if t in ["jungle"]:
		return "jungle"
	return "plains"


static func _infra_unit(province: Province) -> float:
	if province == null:
		return 0.5
	var infra := float(province.infrastructure)
	# IX-1: spine edges make hops cheaper than same-infra off-spine land.
	if province.built_road_neighbors.size() > 0:
		infra += 2.0
	return _clamp(infra / 10.0, 0.0, 1.0)


static func _ctrl_tag(province: Province) -> String:
	if province == null:
		return ""
	var ctrl := str(province.controller_tag).strip_edges().to_upper()
	if not ctrl.is_empty():
		return ctrl
	return str(province.owner_tag).strip_edges().to_upper()


static func template_profile(formation: Object) -> Dictionary:
	var kind := str(LandCombatPower.template_kind(formation))
	var speed := float(LandCombatPower.template_speed(formation))
	return {"template_kind": kind, "template_speed": speed}


static func find_own_land_path(from_id: int, to_id: int, owner_tag: String, max_hops: int = 80) -> Array[int]:
	var empty: Array[int] = []
	if from_id <= 0 or to_id <= 0 or typeof(MapManager) == TYPE_NIL:
		return empty
	if from_id == to_id:
		return [from_id]
	var tag := owner_tag.strip_edges().to_upper()
	if tag.is_empty():
		return empty
	var q: Array = [from_id]
	var prev: Dictionary = {}
	var seen: Dictionary = {from_id: true}
	var hops: Dictionary = {from_id: 0}
	var qi := 0
	while qi < q.size():
		var n: int = int(q[qi])
		qi += 1
		var nh: int = int(hops.get(n, 0))
		if nh >= max_hops:
			continue
		var nbs: Array = MapManager.get_adjacent_provinces(n, true)
		for nb in nbs:
			var xi := int(nb)
			if seen.has(xi):
				continue
			var p: Province = MapManager.get_province(xi) if MapManager.has_method("get_province") else null
			if p == null or bool(p.is_sea):
				continue
			if _ctrl_tag(p) != tag:
				continue
			seen[xi] = true
			prev[xi] = n
			hops[xi] = nh + 1
			if xi == to_id:
				var path: Array[int] = [to_id]
				var cur := to_id
				while prev.has(cur):
					cur = int(prev[cur])
					path.push_front(cur)
				return path
			q.append(xi)
	return empty


static func _hop_cost_into(pid: int, profile: Dictionary, from_id: int = -1) -> float:
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return 1.0
	var p: Province = MapManager.get_province(pid)
	var terr := "plains"
	var infra := 0.5
	if p != null:
		terr = _norm_terrain(str(p.terrain))
		infra = _infra_unit(p)
	var days := hop_days(
		terr,
		infra,
		float(profile.get("template_speed", INFANTRY_SPEED)),
		str(profile.get("template_kind", "infantry")),
	)
	# RX-1: edge-level Rhine multiplier stacks on top of the IX-1 road infra bonus.
	if from_id > 0 and typeof(MapManager) != TYPE_NIL and MapManager.has_method("rx1_move_mult"):
		days *= float(MapManager.rx1_move_mult(from_id, pid))
	return days


static func remaining_eta_days(order: Dictionary) -> float:
	if order.is_empty():
		return 0.0
	var path: Array = order.get("path", []) as Array
	var hop_i := int(order.get("hop_index", 1))
	var progress := float(order.get("progress", 0.0))
	var hop_cost := float(order.get("hop_cost", 1.0))
	var left := maxf(0.0, hop_cost - progress)
	var fid := str(order.get("formation_id", ""))
	var f: Object = null
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formation"):
		f = LeaderManager.get_formation(fid)
	var prof: Dictionary = template_profile(f)
	for i in range(hop_i + 1, path.size()):
		left += _hop_cost_into(int(path[i]), prof, int(path[i - 1]))
	return left


static func _preview_fail(
	fid: String,
	dest_id: int,
	reason: String,
	from_id: int = -1,
	already_here: bool = false,
) -> Dictionary:
	var empty_path: Array[int] = []
	return {
		"ok": false,
		"reason": reason,
		"already_here": already_here,
		"path": empty_path,
		"hops": 0,
		"eta_days": 0.0,
		"calendar_days": 0,
		"from_id": from_id,
		"dest_id": dest_id,
		"formation_id": fid,
	}


## Same checks / BFS / ETA as enqueue_own_land_march, but writes nothing.
## Safe to call on hover. Return shape is the SOT for commit.
static func preview_own_land_march(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var fid := formation_id.strip_edges()
	var tag := country_tag.strip_edges().to_upper()
	if fid.is_empty() or tag.is_empty() or dest_id <= 0:
		return _preview_fail(fid, dest_id, "bad args")
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formation"):
		return _preview_fail(fid, dest_id, "no formation")
	var f: Formation = LeaderManager.get_formation(fid)
	if f == null:
		return _preview_fail(fid, dest_id, "unknown unit")
	if str(f.country_tag).strip_edges().to_upper() != tag:
		return _preview_fail(fid, dest_id, "not your unit")
	var from_id := int(f.stationed_province_id) if "stationed_province_id" in f else -1
	if from_id < 0:
		return _preview_fail(fid, dest_id, "no station", from_id)
	if from_id == dest_id:
		return _preview_fail(fid, dest_id, "already here", from_id, true)
	if typeof(MapManager) == TYPE_NIL:
		return _preview_fail(fid, dest_id, "no map", from_id)
	var dest: Province = MapManager.get_province(dest_id)
	if dest == null:
		return _preview_fail(fid, dest_id, "no dest", from_id)
	var capture_on_arrival := false
	var path: Array[int] = []
	if march_legal(_ctrl_tag(dest), tag, not bool(dest.is_sea)):
		path = find_own_land_path(from_id, dest_id, tag)
		if path.size() < 2:
			return _preview_fail(fid, dest_id, "no own-land path", from_id)
	elif can_advance_undefended_enemy(f, from_id, dest, tag):
		path = [from_id, dest_id]
		capture_on_arrival = true
	else:
		return _preview_fail(fid, dest_id, "not your land", from_id)
	var prof: Dictionary = template_profile(f)
	var first_cost := _hop_cost_into(int(path[1]), prof, int(path[0]))
	# Local order only — remaining_eta_days is read-only and this dict is not stored.
	var order := {
		"formation_id": fid,
		"country_tag": tag,
		"path": path,
		"hop_index": 1,
		"progress": 0.0,
		"hop_cost": first_cost,
		"dest_id": dest_id,
		"from_id": from_id,
		"order_type": ORDER_OWN_LAND_MARCH,
		"capture_on_arrival": capture_on_arrival,
	}
	var eta := remaining_eta_days(order)
	var hops_n := path.size() - 1
	return {
		"ok": true,
		"reason": "",
		"already_here": false,
		"path": path,
		"hops": hops_n,
		"eta_days": eta,
		"calendar_days": calendar_days(eta),
		"from_id": from_id,
		"dest_id": dest_id,
		"formation_id": fid,
		"hop_cost": first_cost,
		"capture_on_arrival": capture_on_arrival,
	}


static func enqueue_own_land_march(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var preview: Dictionary = preview_own_land_march(formation_id, dest_id, country_tag)
	if not bool(preview.get("ok", false)):
		return preview
	var fid := str(preview.get("formation_id", formation_id.strip_edges()))
	var tag := country_tag.strip_edges().to_upper()
	var path: Array = preview.get("path", []) as Array
	var from_id := int(preview.get("from_id", -1))
	var first_cost := float(preview.get("hop_cost", 1.0))
	var order := {
		"formation_id": fid,
		"country_tag": tag,
		"path": path,
		"hop_index": 1,
		"progress": 0.0,
		"hop_cost": first_cost,
		"dest_id": dest_id,
		"from_id": from_id,
		"order_type": ORDER_OWN_LAND_MARCH,
		"capture_on_arrival": bool(preview.get("capture_on_arrival", false)),
	}
	_orders[fid] = order
	var out: Dictionary = preview.duplicate(true)
	out["replaced"] = true
	return out


## Adjacent-sea hop only (no land BFS, no 3520 scan). Fleet / TF / ship.
static func enqueue_own_sea_hop(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var fid := formation_id.strip_edges()
	var tag := country_tag.strip_edges().to_upper()
	if fid.is_empty() or tag.is_empty() or dest_id <= 0:
		return {"ok": false, "reason": "bad args"}
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formation"):
		return {"ok": false, "reason": "no formation"}
	var f: Formation = LeaderManager.get_formation(fid)
	if f == null:
		return {"ok": false, "reason": "unknown unit"}
	if str(f.country_tag).strip_edges().to_upper() != tag:
		return {"ok": false, "reason": "not your unit"}
	var ft := str(f.formation_type) if "formation_type" in f else ""
	if ft != Formation.TYPE_FLEET and ft != Formation.TYPE_TASK_FORCE and ft != Formation.TYPE_SHIP:
		return {"ok": false, "reason": "not a fleet"}
	var from_id := int(f.stationed_province_id) if "stationed_province_id" in f else -1
	if from_id <= 0:
		return {"ok": false, "reason": "no station"}
	if from_id == dest_id:
		return {"ok": false, "reason": "already here", "already_here": true}
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return {"ok": false, "reason": "no map"}
	var dest: Province = MapManager.get_province(dest_id)
	var from_p: Province = MapManager.get_province(from_id)
	if dest == null or from_p == null:
		return {"ok": false, "reason": "no dest"}
	if not bool(dest.is_sea) or not bool(from_p.is_sea):
		return {"ok": false, "reason": "not sea"}
	var adjacent := false
	if MapManager.has_method("get_adjacent_provinces"):
		for nv in MapManager.get_adjacent_provinces(from_id, false):
			if int(nv) == dest_id:
				adjacent = true
				break
	if not adjacent and MapManager.has_method("are_provinces_adjacent"):
		adjacent = bool(MapManager.are_provinces_adjacent(from_id, dest_id))
	if not adjacent:
		return {"ok": false, "reason": "not adjacent sea"}
	var path: Array[int] = [from_id, dest_id]
	var order := {
		"formation_id": fid,
		"country_tag": tag,
		"path": path,
		"hop_index": 1,
		"progress": 0.0,
		"hop_cost": 1.0,
		"dest_id": dest_id,
		"from_id": from_id,
		"order_type": "own_sea_hop",
	}
	_orders[fid] = order
	return {
		"ok": true,
		"reason": "",
		"path": path,
		"hops": 1,
		"eta_days": 1.0,
		"calendar_days": 1,
		"from_id": from_id,
		"dest_id": dest_id,
		"formation_id": fid,
		"sea": true,
		"replaced": true,
	}



static func is_naval_formation(formation: Object) -> bool:
	if formation == null:
		return false
	var ft := str(formation.formation_type) if "formation_type" in formation else ""
	return ft == Formation.TYPE_FLEET or ft == Formation.TYPE_TASK_FORCE or ft == Formation.TYPE_SHIP


static func is_air_formation(formation: Object) -> bool:
	if formation == null:
		return false
	var ft := str(formation.formation_type) if "formation_type" in formation else ""
	return ft == Formation.TYPE_AIR_WING or ft == Formation.TYPE_AIR_SQUADRON or ft == Formation.TYPE_AIR_GROUP


static func _is_water_province(province: Province) -> bool:
	if province == null:
		return false
	if bool(province.is_sea):
		return true
	var dom := str(province.domain).strip_edges().to_lower() if "domain" in province else ""
	return dom in ["sea", "strait", "ocean"]


static func province_has_friendly_port(province: Province, country_tag: String) -> bool:
	if province == null or _is_water_province(province):
		return false
	var tag := country_tag.strip_edges().to_upper()
	if tag.is_empty() or _ctrl_tag(province) != tag:
		return false
	if province.has_method("has_special_site_of_type") and province.has_special_site_of_type(SpecialSite.SiteType.PORT):
		return true
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_adjacent_provinces"):
		for nv in MapManager.get_adjacent_provinces(province.id, false):
			var np: Province = MapManager.get_province(int(nv))
			if _is_water_province(np):
				return true
	return false


static func province_has_friendly_airfield(province: Province, country_tag: String) -> bool:
	if province == null or _is_water_province(province):
		return false
	var tag := country_tag.strip_edges().to_upper()
	if tag.is_empty() or _ctrl_tag(province) != tag:
		return false
	if province.has_method("has_special_site_of_type") and province.has_special_site_of_type(SpecialSite.SiteType.AIRFIELD):
		return true
	# Fallback: capital or major airfield-capable friendly hub if sites were not instantiated in minimal tests.
	if province.has_method("has_feature") and (province.has_feature("capital") or province.has_feature("airfield")):
		return true
	return false


## Strait / chokepoint access check: passable unless controlled by a belligerent at war with country_tag.
static func can_pass_strait(pid: int, country_tag: String) -> bool:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL:
		return true
	if not MapManager.has_method("has_strategic_chokepoint") or not bool(MapManager.has_strategic_chokepoint(pid)):
		return true
	var tag := country_tag.strip_edges().to_upper()
	if tag.is_empty():
		return true
	var ctrl := ""
	if MapManager.has_method("get_chokepoint_contest_state"):
		var st: Dictionary = MapManager.get_chokepoint_contest_state(pid)
		ctrl = str(st.get("controller", "")).strip_edges().to_upper()
	if ctrl.is_empty() or ctrl == tag:
		return true
	if _at_war_with(tag, ctrl):
		return false
	return true



## Extra sea-zone links from naval_chokepoints.json. Kept out of province_adjacency.json
## so coarsened Ligurian/Tyrrhenian theater adjacency stays coast-only.
static var _wave2_sea_links_loaded: bool = false
static var _wave2_sea_links: Dictionary = {}

static func _wave2_sea_neighbors(pid: int) -> Array:
	if not _wave2_sea_links_loaded:
		_wave2_sea_links_loaded = true
		var path := "res://data/provinces_world_accurate/naval_chokepoints.json"
		if FileAccess.file_exists(path):
			var f := FileAccess.open(path, FileAccess.READ)
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			f.close()
			if parsed is Dictionary:
				for pair_v in (parsed as Dictionary).get("wave2_sea_links", []):
					if not (pair_v is Array) or (pair_v as Array).size() < 2:
						continue
					var a := int((pair_v as Array)[0])
					var b := int((pair_v as Array)[1])
					if not _wave2_sea_links.has(a):
						_wave2_sea_links[a] = []
					if not _wave2_sea_links.has(b):
						_wave2_sea_links[b] = []
					(_wave2_sea_links[a] as Array).append(b)
					(_wave2_sea_links[b] as Array).append(a)
	var out: Array = _wave2_sea_links.get(pid, [])
	return out


## BFS across connected sea/strait zones (and friendly coastal port endpoints) respecting strait access.
static func find_naval_path(from_id: int, to_id: int, country_tag: String, max_hops: int = 80) -> Array[int]:
	var empty: Array[int] = []
	if from_id <= 0 or to_id <= 0 or from_id == to_id:
		return empty
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return empty
	var from_p: Province = MapManager.get_province(from_id)
	var to_p: Province = MapManager.get_province(to_id)
	if from_p == null or to_p == null:
		return empty
	var tag := country_tag.strip_edges().to_upper()
	var to_is_water := _is_water_province(to_p)
	if not to_is_water and not province_has_friendly_port(to_p, tag):
		return empty
	if not can_pass_strait(to_id, tag):
		return empty
	var queue: Array[int] = [from_id]
	var parent: Dictionary = {from_id: -1}
	var dist: Dictionary = {from_id: 0}
	var head := 0
	while head < queue.size():
		var cur: int = queue[head]
		head += 1
		var d: int = int(dist.get(cur, 0))
		if d >= max_hops:
			continue
		var nbrs: Array = []
		if MapManager.has_method("get_adjacent_provinces"):
			nbrs = (MapManager.get_adjacent_provinces(cur, false) as Array).duplicate()
		if nbrs.is_empty():
			var cp: Province = MapManager.get_province(cur)
			if cp != null and "adjacencies" in cp:
				nbrs = (cp.adjacencies as Array).duplicate()
		for extra_v in _wave2_sea_neighbors(cur):
			var extra_id := int(extra_v)
			if extra_id not in nbrs:
				nbrs.append(extra_id)
		for nv in nbrs:
			var nid := int(nv)
			if parent.has(nid):
				continue
			if nid == to_id:
				parent[nid] = cur
				var rev: Array[int] = []
				var walk := to_id
				while walk != -1:
					rev.append(walk)
					walk = int(parent.get(walk, -1))
				rev.reverse()
				return rev
			var np: Province = MapManager.get_province(nid)
			if not _is_water_province(np):
				continue
			if not can_pass_strait(nid, tag):
				continue
			parent[nid] = cur
			dist[nid] = d + 1
			queue.append(nid)
	return empty


static func preview_naval_move(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var fid := formation_id.strip_edges()
	var tag := country_tag.strip_edges().to_upper()
	if fid.is_empty() or tag.is_empty() or dest_id <= 0:
		return _preview_fail(fid, dest_id, "bad args")
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formation"):
		return _preview_fail(fid, dest_id, "no formation")
	var f: Formation = LeaderManager.get_formation(fid)
	if f == null:
		return _preview_fail(fid, dest_id, "unknown unit")
	if str(f.country_tag).strip_edges().to_upper() != tag:
		return _preview_fail(fid, dest_id, "not your unit")
	if not is_naval_formation(f):
		return _preview_fail(fid, dest_id, "not a fleet")
	var from_id := int(f.stationed_province_id) if "stationed_province_id" in f else -1
	if from_id <= 0:
		return _preview_fail(fid, dest_id, "no station", from_id)
	if from_id == dest_id:
		return _preview_fail(fid, dest_id, "already here", from_id, true)
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return _preview_fail(fid, dest_id, "no map", from_id)
	var dest: Province = MapManager.get_province(dest_id)
	if dest == null:
		return _preview_fail(fid, dest_id, "no dest", from_id)
	var to_water := _is_water_province(dest)
	var to_port := (not to_water) and province_has_friendly_port(dest, tag)
	if not to_water and not to_port:
		return _preview_fail(fid, dest_id, "select a sea zone or friendly port", from_id)
	if not can_pass_strait(dest_id, tag):
		return _preview_fail(fid, dest_id, "strait blocked by enemy", from_id)
	var path: Array[int] = find_naval_path(from_id, dest_id, tag)
	if path.size() < 2:
		return _preview_fail(fid, dest_id, "no sea route", from_id)
	var hops_n := path.size() - 1
	var eta := float(hops_n) * NAVAL_HOP_DAYS
	return {
		"ok": true,
		"reason": "",
		"already_here": false,
		"path": path,
		"hops": hops_n,
		"eta_days": eta,
		"calendar_days": calendar_days(eta),
		"from_id": from_id,
		"dest_id": dest_id,
		"formation_id": fid,
		"hop_cost": NAVAL_HOP_DAYS,
		"sea": true,
		"naval": true,
		"rebase_port": to_port,
		"order_type": ORDER_NAVAL_MOVE,
	}


static func enqueue_naval_move(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var preview: Dictionary = preview_naval_move(formation_id, dest_id, country_tag)
	if not bool(preview.get("ok", false)):
		return preview
	var fid := str(preview.get("formation_id", formation_id.strip_edges()))
	var tag := country_tag.strip_edges().to_upper()
	var path: Array = preview.get("path", []) as Array
	var from_id := int(preview.get("from_id", -1))
	var order := {
		"formation_id": fid,
		"country_tag": tag,
		"path": path,
		"hop_index": 1,
		"progress": 0.0,
		"hop_cost": NAVAL_HOP_DAYS,
		"dest_id": dest_id,
		"from_id": from_id,
		"order_type": ORDER_NAVAL_MOVE,
		"naval": true,
		"rebase_port": bool(preview.get("rebase_port", false)),
	}
	_orders[fid] = order
	var out: Dictionary = preview.duplicate(true)
	out["replaced"] = true
	return out


## Direct friendly-airfield rebasing for Air Wings (hours / ~1 day, never overland march).
static func preview_air_rebase(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var fid := formation_id.strip_edges()
	var tag := country_tag.strip_edges().to_upper()
	if fid.is_empty() or tag.is_empty() or dest_id <= 0:
		return _preview_fail(fid, dest_id, "bad args")
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formation"):
		return _preview_fail(fid, dest_id, "no formation")
	var f: Formation = LeaderManager.get_formation(fid)
	if f == null:
		return _preview_fail(fid, dest_id, "unknown unit")
	if str(f.country_tag).strip_edges().to_upper() != tag:
		return _preview_fail(fid, dest_id, "not your unit")
	if not is_air_formation(f):
		return _preview_fail(fid, dest_id, "not an air wing")
	var from_id := int(f.stationed_province_id) if "stationed_province_id" in f else -1
	if from_id <= 0:
		return _preview_fail(fid, dest_id, "no station", from_id)
	if from_id == dest_id:
		return _preview_fail(fid, dest_id, "already here", from_id, true)
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return _preview_fail(fid, dest_id, "no map", from_id)
	var dest: Province = MapManager.get_province(dest_id)
	if dest == null:
		return _preview_fail(fid, dest_id, "no dest", from_id)
	if not province_has_friendly_airfield(dest, tag):
		if _is_water_province(dest) or _ctrl_tag(dest) != tag:
			return _preview_fail(fid, dest_id, "select a friendly airfield", from_id)
		return _preview_fail(fid, dest_id, "no airfield in province", from_id)
	var path: Array[int] = [from_id, dest_id]
	return {
		"ok": true,
		"reason": "",
		"already_here": false,
		"path": path,
		"hops": 1,
		"eta_days": AIR_REBASE_DAYS,
		"calendar_days": 1,
		"from_id": from_id,
		"dest_id": dest_id,
		"formation_id": fid,
		"hop_cost": AIR_REBASE_DAYS,
		"air_rebase": true,
		"order_type": ORDER_AIR_REBASE,
	}


static func enqueue_air_rebase(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var preview: Dictionary = preview_air_rebase(formation_id, dest_id, country_tag)
	if not bool(preview.get("ok", false)):
		return preview
	var fid := str(preview.get("formation_id", formation_id.strip_edges()))
	var tag := country_tag.strip_edges().to_upper()
	var path: Array = preview.get("path", []) as Array
	var from_id := int(preview.get("from_id", -1))
	var order := {
		"formation_id": fid,
		"country_tag": tag,
		"path": path,
		"hop_index": 1,
		"progress": 0.0,
		"hop_cost": AIR_REBASE_DAYS,
		"dest_id": dest_id,
		"from_id": from_id,
		"order_type": ORDER_AIR_REBASE,
		"air_rebase": true,
	}
	_orders[fid] = order
	var out: Dictionary = preview.duplicate(true)
	out["replaced"] = true
	return out


## Unified command-pipeline preview/enqueue dispatcher for land, naval, and air formations.
static func preview_formation_move(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var fid := formation_id.strip_edges()
	if not fid.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formation"):
		var f: Formation = LeaderManager.get_formation(fid)
		if is_naval_formation(f):
			return preview_naval_move(fid, dest_id, country_tag)
		if is_air_formation(f):
			return preview_air_rebase(fid, dest_id, country_tag)
	return preview_own_land_march(fid, dest_id, country_tag)


static func enqueue_formation_move(
	formation_id: String,
	dest_id: int,
	country_tag: String,
) -> Dictionary:
	var fid := formation_id.strip_edges()
	if not fid.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formation"):
		var f: Formation = LeaderManager.get_formation(fid)
		if is_naval_formation(f):
			return enqueue_naval_move(fid, dest_id, country_tag)
		if is_air_formation(f):
			return enqueue_air_rebase(fid, dest_id, country_tag)
	return enqueue_own_land_march(fid, dest_id, country_tag)


static func clear_march(formation_id: String) -> bool:
	var fid := formation_id.strip_edges()
	if fid.is_empty() or not _orders.has(fid):
		return false
	_orders.erase(fid)
	return true


static func has_march(formation_id: String) -> bool:
	return _orders.has(formation_id.strip_edges())


static func list_marches() -> Array:
	var out: Array = []
	for fid_v in _orders.keys():
		var row: Dictionary = get_march(str(fid_v))
		if not row.is_empty():
			out.append(row)
	return out


static func soonest_calendar_eta_to(province_id: int, country_tag: String = "") -> int:
	var dest := int(province_id)
	var tag := country_tag.strip_edges().to_upper()
	var best := 99
	if dest <= 0:
		return best
	for fid_v in _orders.keys():
		var order: Dictionary = _orders[fid_v] as Dictionary
		if int(order.get("dest_id", -1)) != dest:
			continue
		if not tag.is_empty() and str(order.get("country_tag", "")).to_upper() != tag:
			continue
		var eta := calendar_days(remaining_eta_days(order))
		if eta > 0 and eta < best:
			best = eta
	return best


## Test / HUD helper: record an in-flight order so Stationed Units can drop a
## departing Air Wing from the origin province immediately on rebase.
static func put_order(order: Dictionary) -> void:
	var fid := str(order.get("formation_id", "")).strip_edges()
	if fid.is_empty():
		return
	_orders[fid] = order.duplicate(true)


static func get_march(formation_id: String) -> Dictionary:
	var fid := formation_id.strip_edges()
	if not _orders.has(fid):
		return {}
	return (_orders[fid] as Dictionary).duplicate(true)


static func get_save_data() -> Dictionary:
	var marches := {}
	for fid_v in _orders.keys():
		var fid := str(fid_v)
		var order: Dictionary = (_orders[fid] as Dictionary).duplicate(true)
		var path_out: Array = []
		for pid in order.get("path", []):
			path_out.append(int(pid))
		if path_out.size() < 2 or fid.is_empty():
			continue
		marches[fid] = {
			"formation_id": fid,
			"country_tag": str(order.get("country_tag", "")),
			"path": path_out,
			"hop_index": int(order.get("hop_index", 1)),
			"progress": float(order.get("progress", 0.0)),
			"hop_cost": float(order.get("hop_cost", 1.0)),
			"dest_id": int(order.get("dest_id", -1)),
			"from_id": int(order.get("from_id", -1)),
			"order_type": str(order.get("order_type", ORDER_OWN_LAND_MARCH)),
			"capture_on_arrival": bool(order.get("capture_on_arrival", false)),
		}
	return {"version": 1, "marches": marches}


static func apply_save_data(data: Dictionary) -> void:
	_orders.clear()
	if data.is_empty():
		return
	var marches: Dictionary = data.get("marches", {}) as Dictionary
	for fid_v in marches.keys():
		var raw = marches[fid_v]
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var fid := str(row.get("formation_id", fid_v)).strip_edges()
		var path_out: Array = []
		for pid in row.get("path", []):
			path_out.append(int(pid))
		if fid.is_empty() or path_out.size() < 2:
			continue
		if int(row.get("dest_id", 0)) <= 0:
			continue
		_orders[fid] = {
			"formation_id": fid,
			"country_tag": str(row.get("country_tag", "")).strip_edges().to_upper(),
			"path": path_out,
			"hop_index": int(row.get("hop_index", 1)),
			"progress": float(row.get("progress", 0.0)),
			"hop_cost": float(row.get("hop_cost", 1.0)),
			"dest_id": int(row.get("dest_id", -1)),
			"from_id": int(row.get("from_id", -1)),
			"order_type": str(row.get("order_type", ORDER_OWN_LAND_MARCH)),
			"capture_on_arrival": bool(row.get("capture_on_arrival", false)),
		}
	if not _orders.is_empty():
		print("FormationMovement: restored %d own-land march(es)" % _orders.size())


## Advance every queued march by `days` (interactive + headless day flush).
## Returns [{formation_id, from_id, to_id, arrived, dest_id}]
static func tick_all_marches(days: float = 1.0) -> Array:
	var moved: Array = []
	if days <= 0.0 or _orders.is_empty():
		return moved
	var fids: Array = _orders.keys()
	for fid_v in fids:
		var fid := str(fid_v)
		if not _orders.has(fid):
			continue
		var order: Dictionary = _orders[fid] as Dictionary
		order["progress"] = float(order.get("progress", 0.0)) + days
		var hops_done: Array = _commit_ready_hops(order)
		for h in hops_done:
			moved.append(h)
		if bool(order.get("arrived", false)):
			_orders.erase(fid)
		else:
			_orders[fid] = order
	for mv in moved:
		if mv is Dictionary:
			_notify_map_light(
				int(mv.get("from_id", -1)),
				int(mv.get("to_id", -1)),
				bool(mv.get("arrived", false)),
				int(mv.get("dest_id", -1)),
			)
	return moved


static func _commit_ready_hops(order: Dictionary) -> Array:
	var out: Array = []
	var path: Array = order.get("path", []) as Array
	var tag := str(order.get("country_tag", ""))
	var fid := str(order.get("formation_id", ""))
	var dest_id := int(order.get("dest_id", -1))
	while float(order.get("progress", 0.0)) + 1e-6 >= float(order.get("hop_cost", 1.0)):
		var hop_i := int(order.get("hop_index", 1))
		if hop_i >= path.size():
			order["arrived"] = true
			break
		var to_pid := int(path[hop_i])
		var from_pid := int(path[hop_i - 1]) if hop_i > 0 else int(order.get("from_id", -1))
		order["progress"] = float(order.get("progress", 0.0)) - float(order.get("hop_cost", 1.0))
		var res: Dictionary = move_formation_to_province(fid, to_pid, tag)
		if not bool(res.get("ok", false)) and typeof(LeaderManager) != TYPE_NIL:
			var f: Formation = LeaderManager.get_formation(fid)
			if f != null:
				f.stationed_province_id = to_pid
		var arrived := hop_i >= path.size() - 1 or to_pid == dest_id
		if arrived and bool(order.get("capture_on_arrival", false)):
			if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("_apply_attacker_win_capture_light"):
				BattleManager.call("_apply_attacker_win_capture_light", tag, to_pid, from_pid, fid)
		var hop_row := {
			"formation_id": fid,
			"from_id": from_pid,
			"to_id": to_pid,
			"dest_id": dest_id,
			"arrived": arrived,
			"captured": arrived and bool(order.get("capture_on_arrival", false)),
		}
		if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("try_reinforce_land_battle"):
			var rf: Dictionary = BattleManager.try_reinforce_land_battle(fid, to_pid, tag)
			hop_row["reinforced"] = bool(rf.get("joined", false))
			hop_row["reinforce"] = rf
		out.append(hop_row)
		var f2: Object = null
		if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formation"):
			f2 = LeaderManager.get_formation(fid)
		if f2 != null:
			LandCombatPower.apply_fuel_burn(f2, "march")
		if arrived:
			order["arrived"] = true
			order["hop_index"] = path.size()
			break
		order["hop_index"] = hop_i + 1
		var otype := str(order.get("order_type", ORDER_OWN_LAND_MARCH))
		if otype == ORDER_NAVAL_MOVE:
			order["hop_cost"] = NAVAL_HOP_DAYS
		elif otype == ORDER_AIR_REBASE:
			order["hop_cost"] = AIR_REBASE_DAYS
		else:
			order["hop_cost"] = _hop_cost_into(int(path[hop_i + 1]), template_profile(f2), int(path[hop_i]))
	return out


static func _notify_map_light(from_pid: int, to_pid: int, arrived: bool = false, dest_id: int = -1) -> void:
	var tree := Engine.get_main_loop()
	if tree == null or not (tree is SceneTree):
		return
	for mr in (tree as SceneTree).get_nodes_in_group("map_renderer"):
		if mr.has_method("refresh_after_capture_light"):
			mr.call_deferred("refresh_after_capture_light", to_pid, from_pid)
		if mr.has_method("_on_march_hop_ui"):
			mr.call_deferred("_on_march_hop_ui", to_pid, arrived, dest_id, {})
