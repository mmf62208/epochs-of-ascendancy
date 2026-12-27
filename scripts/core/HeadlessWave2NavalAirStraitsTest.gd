# scripts/core/HeadlessWave2NavalAirStraitsTest.gd
## Ship Wave 2 headless regression suite (zero compile-time autoload refs; loads scripts after SceneTree boot):
## 1. Naval home-sea spawns (all 8 majors, ITA in Tyrrhenian/Adriatic/Ligurian Med) & nation TOE filter
## 2. Naval multi-hop sea-zone movement, friendly port basing & strait access check (command pipeline)
## 3. Air Wing direct friendly-airfield rebasing (never "can't march" / "no valid target")
## 4. Global strait & chokepoint coordinate/tag/connectivity audit
## 5. Map label & LOD polish (microstates, NUTS-3 gating) + Wave 1 intact
extends SceneTree

var _fails: PackedStringArray = []


func _check(cond: bool, msg: String) -> void:
	if not cond:
		_fails.append(msg)
		printerr("FAIL: ", msg)
	else:
		print("PASS: ", msg)


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	await process_frame
	_test_home_sea_spawns_and_nation_toe()
	_test_naval_movement_and_air_rebase()
	_test_global_straits_and_chokepoints()
	_test_label_lod_and_wave1_intact()

	if _fails.is_empty():
		print("HeadlessWave2NavalAirStraitsTest: ALL PASS")
		quit(0)
	else:
		printerr("HeadlessWave2NavalAirStraitsTest: FAILED (%d)" % _fails.size())
		quit(1)


func _test_home_sea_spawns_and_nation_toe() -> void:
	var sp: Script = load("res://scripts/formations/FormationSpawner.gd")
	_check(sp != null, "FormationSpawner.gd loads cleanly")
	if sp == null:
		return

	# 1a. ITA spawns in Mediterranean home sea zones (never North Sea / Channel / South Atlantic)
	var ita_sea0 := int(sp.call("home_sea_zone_for_country", "ITA", 0))
	var ita_sea1 := int(sp.call("home_sea_zone_for_country", "ITA", 1))
	var ita_sea2 := int(sp.call("home_sea_zone_for_country", "ITA", 2))
	_check(ita_sea0 == 950120, "ITA primary fleet spawns in Tyrrhenian Sea (950120), got %d" % ita_sea0)
	_check(ita_sea1 == 950121, "ITA secondary fleet spawns in Adriatic Sea (950121), got %d" % ita_sea1)
	_check(ita_sea2 == 950119, "ITA tertiary fleet spawns in Ligurian Sea (950119), got %d" % ita_sea2)
	_check(ita_sea0 not in [950000, 950001, 950080, 950027], "ITA never stranded in North Sea / Channel / South Atlantic")

	# 1b. All 8 majors have verified regional home sea zones
	_check(int(sp.call("home_sea_zone_for_country", "ENG", 0)) == 950001, "ENG primary fleet in English Channel (950001)")
	_check(int(sp.call("home_sea_zone_for_country", "GER", 0)) == 950000, "GER primary fleet in North Sea (950000)")
	_check(int(sp.call("home_sea_zone_for_country", "FRA", 0)) == 950127, "FRA primary fleet in Bay of Biscay (950127)")
	_check(int(sp.call("home_sea_zone_for_country", "USA", 0)) == 950135, "USA primary fleet in US East Atlantic / Sargasso (950135)")
	_check(int(sp.call("home_sea_zone_for_country", "SOV", 0)) == 950006, "SOV primary fleet in Black Sea (950006)")
	_check(int(sp.call("home_sea_zone_for_country", "JAP", 0)) == 950013, "JAP primary fleet in Sea of Japan (950013)")
	_check(int(sp.call("home_sea_zone_for_country", "POL", 0)) == 950002, "POL primary fleet in Baltic Sea (950002)")

	# 1c. Nation-filtered naval & air TOE (ITA has ITA-only ships, zero German/IJN/US leakage; Yamato & Zero intact)
	var ita_fleet_d := str(sp.call("naval_design_id_for_country", "ITA", false, 0))
	var ita_tf_d := str(sp.call("naval_design_id_for_country", "ITA", true, 0))
	_check(ita_fleet_d == "ita_frigate_1936", "ITA Fleet design is ita_frigate_1936 (got %s)" % ita_fleet_d)
	_check(ita_tf_d == "zara_class_1936", "ITA Task Force design is zara_class_1936 (got %s)" % ita_tf_d)
	_check("deutschland" not in ita_fleet_d and "emden" not in ita_fleet_d and "s_boat" not in ita_fleet_d, "ITA Fleet has zero German ships")
	_check(str(sp.call("naval_design_id_for_country", "FRA", false, 0)) == "dunkerque_class_1936", "FRA Fleet design is dunkerque_class_1936")
	_check(str(sp.call("naval_design_id_for_country", "JAP", false, 0)) == "yamato_battleship", "JAP Yamato preserved untouched")
	_check(str(sp.call("air_design_id_for_country", "JAP", 0)) == "a6m_zero_fighter", "JAP A6M Zero preserved untouched")
	_check(str(sp.call("air_design_id_for_country", "ITA", 0)) == "ita_fighter_1936", "ITA Air Wing design is ita_fighter_1936")

	# 1d. ita_frigate_1936.json has zero IJN modules
	var f := FileAccess.open("res://data/unit_templates/ita_frigate_1936.json", FileAccess.READ)
	_check(f != null, "ita_frigate_1936.json readable")
	if f != null:
		var txt := f.get_as_text()
		f.close()
		_check("ijn_" not in txt and "type93_long_lance" not in txt, "ita_frigate_1936.json has zero IJN modules")


func _make_prov(prov_scr: Script, pid: int, pname: String, owner: String, is_sea: bool, dom: String, adjs: Array[int]) -> Object:
	var p: Object = prov_scr.new()
	p.set("id", pid)
	p.set("name", pname)
	p.set("owner_tag", owner)
	p.set("controller_tag", owner)
	p.set("is_sea", is_sea)
	p.set("domain", dom)
	p.set("adjacencies", adjs)
	return p


func _test_naval_movement_and_air_rebase() -> void:
	var mm: Node = get_root().get_node_or_null("MapManager")
	var lm: Node = get_root().get_node_or_null("LeaderManager")
	var prov_scr: Script = load("res://scripts/data/Province.gd")
	var site_scr: Script = load("res://scripts/map/SpecialSite.gd")
	var form_scr: Script = load("res://scripts/formations/Formation.gd")
	var fm: Script = load("res://scripts/formations/FormationMovement.gd")
	_check(mm != null and lm != null and prov_scr != null and site_scr != null and form_scr != null and fm != null, "Core autoloads and movement scripts present")
	if mm == null or lm == null or prov_scr == null or site_scr == null or form_scr == null or fm == null:
		return

	# Register synthetic Med graph matching world_accurate IDs for fast deterministic command-pipeline test
	var p_rome: Object = _make_prov(prov_scr, 710963, "Roma", "ITA", false, "land", [950120])
	var s_port: Object = site_scr.new()
	s_port.set("site_type", site_scr.SiteType.PORT)
	s_port.set("construction_state", site_scr.ConstructionState.COMPLETED)
	(p_rome.get("special_sites") as Array).append(s_port)
	var s_air1: Object = site_scr.new()
	s_air1.set("site_type", site_scr.SiteType.AIRFIELD)
	s_air1.set("construction_state", site_scr.ConstructionState.COMPLETED)
	(p_rome.get("special_sites") as Array).append(s_air1)

	var p_palermo: Object = _make_prov(prov_scr, 710908, "Palermo", "ITA", false, "land", [950120])
	var s_air2: Object = site_scr.new()
	s_air2.set("site_type", site_scr.SiteType.AIRFIELD)
	s_air2.set("construction_state", site_scr.ConstructionState.COMPLETED)
	(p_palermo.get("special_sites") as Array).append(s_air2)

	var p_tyrr: Object = _make_prov(prov_scr, 950120, "Tyrrhenian Sea", "", true, "sea", [950004, 710963, 710908])
	var p_cmed: Object = _make_prov(prov_scr, 950004, "Central Mediterranean", "", true, "sea", [950120, 950005])
	var p_emed: Object = _make_prov(prov_scr, 950005, "Eastern Mediterranean", "", true, "sea", [950004, 950021])
	var p_suez: Object = _make_prov(prov_scr, 950021, "Suez Canal Zone", "ENG", true, "strait", [950005, 950007])
	var p_red: Object = _make_prov(prov_scr, 950007, "Red Sea Zone", "", true, "sea", [950021])

	for p in [p_rome, p_palermo, p_tyrr, p_cmed, p_emed, p_suez, p_red]:
		mm._provinces[int(p.get("id"))] = p

	# Create ITA Fleet in Tyrrhenian Sea (950120)
	var fleet: Object = form_scr.new()
	fleet.set("formation_id", "wave2_test_ita_fleet")
	fleet.set("name", "ITA Fleet 2")
	fleet.set("country_tag", "ITA")
	fleet.set("formation_type", "fleet")
	fleet.set("naval_design_id", "ita_frigate_1936")
	fleet.set("stationed_province_id", 950120)
	lm.call("register_formation", fleet)

	# 2a. Multi-hop sea-zone move preview & enqueue (Tyrrhenian -> Central Med -> Eastern Med -> Suez -> Red Sea)
	var pv_sea: Dictionary = fm.call("preview_formation_move", "wave2_test_ita_fleet", 950007, "ITA")
	_check(bool(pv_sea.get("ok", false)), "Fleet multi-hop sea preview ok (reason=%s)" % str(pv_sea.get("reason", "")))
	_check(bool(pv_sea.get("naval", false)) and int(pv_sea.get("hops", 0)) == 4, "Fleet sea route has 4 hops via Suez (got %d)" % int(pv_sea.get("hops", 0)))

	var enq_sea: Dictionary = fm.call("enqueue_formation_move", "wave2_test_ita_fleet", 950005, "ITA")
	_check(bool(enq_sea.get("ok", false)) and bool(fm.call("has_march", "wave2_test_ita_fleet")), "Fleet sea move enqueued via command pipeline")
	fm.call("tick_all_marches", 2.0)
	_check(int(fleet.get("stationed_province_id")) == 950005, "Fleet arrived in Eastern Med (950005) after 2 tick days (at %d)" % int(fleet.get("stationed_province_id")))

	# 2b. Fleet rebase to friendly coastal port (Roma 710963)
	var pv_port: Dictionary = fm.call("preview_formation_move", "wave2_test_ita_fleet", 710963, "ITA")
	_check(bool(pv_port.get("ok", false)) and bool(pv_port.get("rebase_port", false)), "Fleet friendly port rebase preview ok")
	var enq_port: Dictionary = fm.call("enqueue_formation_move", "wave2_test_ita_fleet", 710963, "ITA")
	_check(bool(enq_port.get("ok", false)), "Fleet port rebase enqueued")
	fm.call("tick_all_marches", 3.0)
	_check(int(fleet.get("stationed_province_id")) == 710963, "Fleet rebased to friendly port Roma (710963), got %d" % int(fleet.get("stationed_province_id")))

	# 3. Air Wing direct friendly-airfield rebasing (Roma -> Palermo across sea, never overland march)
	var wing: Object = form_scr.new()
	wing.set("formation_id", "wave2_test_ita_wing")
	wing.set("name", "ITA Air Wing 1")
	wing.set("country_tag", "ITA")
	wing.set("formation_type", "air_wing")
	wing.set("air_design_id", "ita_fighter_1936")
	wing.set("stationed_province_id", 710963)
	lm.call("register_formation", wing)

	var pv_air: Dictionary = fm.call("preview_formation_move", "wave2_test_ita_wing", 710908, "ITA")
	_check(bool(pv_air.get("ok", false)), "Air Wing direct friendly-airfield rebase preview ok (reason=%s)" % str(pv_air.get("reason", "")))
	_check(bool(pv_air.get("air_rebase", false)) and int(pv_air.get("hops", 0)) == 1 and int(pv_air.get("calendar_days", 0)) == 1, "Air Wing direct rebase is 1 hop / 1 day")
	var enq_air: Dictionary = fm.call("enqueue_formation_move", "wave2_test_ita_wing", 710908, "ITA")
	_check(bool(enq_air.get("ok", false)), "Air Wing rebase enqueued via command pipeline")
	fm.call("tick_all_marches", 1.0)
	_check(int(wing.get("stationed_province_id")) == 710908, "Air Wing rebased to Palermo (710908) after 1 tick day (at %d)" % int(wing.get("stationed_province_id")))


func _test_global_straits_and_chokepoints() -> void:
	var f := FileAccess.open("res://data/provinces_world_accurate/naval_chokepoints.json", FileAccess.READ)
	_check(f != null, "world_accurate naval_chokepoints.json readable")
	if f == null:
		return
	var parsed = JSON.parse_string(f.get_as_text())
	f.close()
	_check(parsed is Dictionary, "naval_chokepoints.json parsed as Dictionary")
	var raw_ids: Array = (parsed as Dictionary).get("chokepoint_province_ids", [])
	var ids: Array[int] = []
	for x in raw_ids:
		ids.append(int(x))
	_check(ids.size() == 34, "Integrity chokepoint list stays 34 (got %d)" % ids.size())
	var raw_markers: Array = (parsed as Dictionary).get("strait_marker_province_ids", [])
	var markers: Array[int] = []
	for mv in raw_markers:
		markers.append(int(mv))
	_check(markers.size() == 15, "Strait marker subset has 15 real global straits/passages (got %d)" % markers.size())
	for open_sea in [950108, 950080, 950081, 950093, 950058, 950006]:
		_check(open_sea not in markers, "Open sea %d is not a strait marker" % open_sea)
	for real_strait in [950001, 950019, 950020, 950021, 950022, 950023, 950024, 950025]:
		_check(real_strait in ids, "Real strait %d present in naval_chokepoints.json" % real_strait)
	var anchors: Dictionary = (parsed as Dictionary).get("chokepoint_water_anchors", {})
	_check(anchors.size() == 15, "All 15 chokepoints have verified open-water anchors (got %d)" % anchors.size())
	var malacca: Array = anchors.get("950023", []) as Array
	_check(malacca.size() == 2 and float(malacca[1]) > 2300.0, "Malacca anchor sits in Strait of Malacca water (y=%.1f), not inland Thailand" % (float(malacca[1]) if malacca.size() == 2 else 0.0))

	var mm: Node = get_root().get_node_or_null("MapManager")
	var sl: Node = get_root().get_node_or_null("ScenarioLoader")
	if sl != null and "current_province_data_dir" in sl:
		sl.set("current_province_data_dir", "provinces_world_accurate")
	if mm != null and mm.has_method("reload_naval_chokepoints"):
		mm.call("reload_naval_chokepoints")
	if mm != null and mm.has_method("get_chokepoint_anchor"):
		var anc: Vector2 = mm.call("get_chokepoint_anchor", 950023)
		_check(anc.y > 2300.0, "MapManager.get_chokepoint_anchor(950023) returns verified Malacca water (y=%.1f)" % anc.y)


func _test_label_lod_and_wave1_intact() -> void:
	var pol_scr: Script = load("res://scripts/map/MapPoliticalLabelsLayer.gd")
	_check(pol_scr != null, "MapPoliticalLabelsLayer.gd loads cleanly")
	if pol_scr != null:
		_check(bool(pol_scr.call("is_microstate_label", "LIE", 1)), "LIE classified as microstate")
		_check(bool(pol_scr.call("is_microstate_label", "LUX", 1)), "LUX classified as microstate")
		_check(bool(pol_scr.call("is_microstate_label", "MLT", 1)), "MLT classified as microstate")
		_check(bool(pol_scr.call("is_microstate_label", "CYP", 1)), "CYP classified as microstate")
		_check(not bool(pol_scr.call("is_microstate_label", "ITA", 121)), "ITA is not a microstate")
		_check(float(pol_scr.call("nation_label_min_zoom", "LUX", 1)) >= 0.70, "Microstate min_zoom >= 0.70")
		_check(float(pol_scr.call("nation_label_min_zoom", "ITA", 121)) == 0.0, "Major nation min_zoom == 0.0")

	var lod_scr: Script = load("res://scripts/map/MapZoomLOD.gd")
	_check(lod_scr != null, "MapZoomLOD.gd loads cleanly")
	if lod_scr != null:
		_check(not bool(lod_scr.call("show_nuts3_district_label", 710385, 1.55, false)), "NUTS-3 non-capital gated at mid zoom 1.55")
		_check(bool(lod_scr.call("show_nuts3_district_label", 710385, 1.95, false)), "NUTS-3 non-capital visible at close zoom 1.95")
		_check(bool(lod_scr.call("show_nuts3_district_label", 710963, 1.20, true)), "Capital province label always visible")

	var infra_scr: Script = load("res://scripts/map/InfrastructureOverlayLayer.gd")
	_check(infra_scr != null, "InfrastructureOverlayLayer.gd loads cleanly")
	if infra_scr != null:
		var r_close: float = float(infra_scr.call("clamped_marker_world_radius", 10.0, 4.0, 12.0, 4.0))
		_check(r_close * 4.0 <= 12.05, "Wave 1 compact supply-hub screen-radius clamp intact (%.2fpx)" % (r_close * 4.0))
