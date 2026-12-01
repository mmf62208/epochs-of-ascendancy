extends SceneTree

## DR-3 supply readout on the unit-card face, plus a plain Fill 0–49% reason.
## Uses real Formation rows on real world_accurate province ids and the same
## _show_unit_detail_popup path as play, so a missing face allow-list fails.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessDr3SupplyReadoutTest.gd

const SAKJU := 903951
const CHONGJIN := 903954
const UDINE := 710932
const TOKYO := 903995
const ROMA := 710963
const HOKKAIDO := 904031
const RENDERER := "res://scripts/map/MapRenderer.gd"

var _failures: int = 0
var _mr: Node = null
var _mm: Node = null
var _bm: Node = null
var _lm: Node = null


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDr3SupplyReadoutTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDr3SupplyReadoutTest: ", msg)


func _run() -> void:
	_assert_allowlist_source()
	_mm = get_root().get_node_or_null("MapManager")
	_bm = get_root().get_node_or_null("BattleManager")
	_lm = get_root().get_node_or_null("LeaderManager")
	if _mm == null or _bm == null or _lm == null:
		_fail("autoloads missing")
		_finish()
		return
	_assert_capture_floor()
	if not _boot_board(_mm):
		_finish()
		return
	_set_capital(_mm, "JAP", TOKYO)
	_set_capital(_mm, "ITA", ROMA)
	if not _spawn_real_formations():
		_finish()
		return
	if not await _mount_renderer():
		_finish()
		return
	OS.set_environment("EOA_LIVE_F5_EQUIV", "1")
	_assert_play_cards()
	OS.set_environment("EOA_LIVE_F5_EQUIV", "")
	_assert_chongjin_encircled_without_light_sim()
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessDr3SupplyReadoutTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDr3SupplyReadoutTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _assert_allowlist_source() -> void:
	if not FileAccess.file_exists(RENDERER):
		_fail("MapRenderer.gd missing")
		return
	var src := FileAccess.get_file_as_string(RENDERER)
	var i := src.find("rest_ln.begins_with(\"Training\")")
	if i < 0:
		_fail("allow-list anchor missing")
		return
	var window := src.substr(i, 420)
	if not window.contains("begins_with(\"Supply \")"):
		_fail("allow-list does not keep Supply on the card face")
	elif not window.contains("begins_with(\"Below \")"):
		_fail("allow-list does not keep the capture sentence on the card face")
	elif not window.contains("begins_with(\"Fill \")"):
		_fail("allow-list does not keep the Fill reason on the card face")
	elif not window.contains("begins_with(\"Refit\")"):
		_fail("allow-list dropped Refit")
	else:
		_pass("face allow-list keeps Supply, Below, and Fill")


func _assert_capture_floor() -> void:
	if _bm == null:
		_fail("BattleManager missing")
		return
	var scr: Script = _bm.get_script() as Script
	if scr == null:
		_fail("BattleManager script missing")
		return
	var cmap: Dictionary = scr.get_script_constant_map()
	var min_supply := float(cmap.get("LIGHT_CAPTURE_MIN_SUPPLY", -1.0))
	if not is_equal_approx(min_supply, 0.50):
		_fail("LIGHT_CAPTURE_MIN_SUPPLY moved to %s" % str(min_supply))
	else:
		_pass("capture floor stays 0.50")


func _boot_board(mm: Node) -> bool:
	var boot: GDScript = load("res://scripts/core/CampaignLoopTestBoot.gd") as GDScript
	if boot == null:
		_fail("CampaignLoopTestBoot missing")
		return false
	var ok: bool = bool(boot.call("_load_board", mm, "JAP"))
	if not ok:
		_fail("world_accurate board did not load")
		return false
	var sakju: Object = mm.call("get_province", SAKJU) as Object
	var chongjin: Object = mm.call("get_province", CHONGJIN) as Object
	if sakju == null or str(sakju.get("name")) != "Sakju":
		_fail("Sakju %d missing" % SAKJU)
		return false
	if chongjin == null or not str(chongjin.get("name")).begins_with("Chongjin"):
		_fail("Chongjin %d missing" % CHONGJIN)
		return false
	_pass("board loaded (Sakju, Chongjin)")
	return true


func _set_capital(mm: Node, tag: String, pid: int) -> void:
	var c: Variant = mm.call("get_country", tag)
	if c is Dictionary:
		(c as Dictionary)["capital_province_id"] = pid
		return
	if c is Object and "capital_province_id" in c:
		c.set("capital_province_id", pid)
		return
	_fail("no country entry for %s" % tag)


func _spawn_real_formations() -> bool:
	var forms_v: Variant = _lm.get("formations")
	if forms_v is Dictionary:
		(forms_v as Dictionary).clear()
	if _lm.has_method("set_player_country_tag"):
		_lm.call("set_player_country_tag", "JAP")
	# Load by path at runtime. Naming those classes here compiles them before autoloads exist.
	var spawner_scr: GDScript = load("res://scripts/formations/FormationSpawner.gd") as GDScript
	if spawner_scr == null:
		_fail("formation spawner script missing")
		return false
	var owned_v: Variant = spawner_scr.call("collect_owned_land_ids", "JAP")
	if not (owned_v is Array) or (owned_v as Array).is_empty():
		_fail("JAP owns no land")
		return false
	var owned: Array = owned_v as Array
	var borders: Array = _border_ids("JAP", owned)
	var keys: Array = [TOKYO, 903986, 904007]
	var spawner: Node = spawner_scr.new() as Node
	if spawner == null:
		_fail("formation spawner did not construct")
		return false
	spawner.call("spawn_test_formations_for_country", "JAP", 8, TOKYO, owned, keys, borders)
	spawner.free()
	var garr: Object = _formation("JAP_formation_4")
	var div5: Object = _formation("JAP_formation_5")
	if garr == null or div5 == null:
		_fail("JAP OOB spawn missing Garrison 4 or Division 5")
		return false
	print(
		"DR3_SUPPLY spawn garrison name=%s type=%s pid=%d division5 name=%s type=%s pid=%d"
		% [
			str(garr.get("name")),
			str(garr.get("formation_type")),
			int(garr.get("stationed_province_id")),
			str(div5.get("name")),
			str(div5.get("formation_type")),
			int(div5.get("stationed_province_id")),
		]
	)
	if str(garr.get("name")) != "Garrison 4" or str(garr.get("formation_type")) != "garrison" or int(garr.get("stationed_province_id")) != SAKJU:
		_fail(
			"Garrison 4 is %s/%s @ %d, want garrison @ Sakju %d"
			% [str(garr.get("name")), str(garr.get("formation_type")), int(garr.get("stationed_province_id")), SAKJU]
		)
		return false
	if str(div5.get("name")) != "Division 5" or str(div5.get("formation_type")) != "division" or int(div5.get("stationed_province_id")) != CHONGJIN:
		_fail(
			"Division 5 is %s/%s @ %d, want division @ Chongjin %d"
			% [str(div5.get("name")), str(div5.get("formation_type")), int(div5.get("stationed_province_id")), CHONGJIN]
		)
		return false
	_pass("JAP Garrison 4 @ Sakju and Division 5 @ Chongjin")
	garr.set_meta("toe_fill", 0.0)
	var udine: Object = _make("dr3_ita_udine", "ITA", "division", "Udine Division", UDINE)
	udine.set_meta("toe_fill", 0.28)
	var thin: Object = _make("dr3_jap_hokkaido", "JAP", "division", "Hokkaido Division", HOKKAIDO)
	thin.set_meta("toe_fill", 0.80)
	var space_f: Object = _make("dr3_jap_space", "JAP", "space_wing", "Space Wing", TOKYO)
	space_f.set_meta("toe_fill", 0.0)
	var air: Object = _formation("JAP_formation_3")
	if air == null or str(air.get("formation_type")) != "air_wing":
		air = _make("dr3_jap_air", "JAP", "air_wing", "Air Wing", 902474)
	air.set_meta("toe_fill", 0.0)
	var fleet: Object = _formation("JAP_formation_2")
	if fleet == null or str(fleet.get("formation_type")) != "fleet":
		fleet = _make("dr3_jap_fleet", "JAP", "fleet", "Fleet", 904007)
	fleet.set_meta("toe_fill", 1.0)
	return true


func _border_ids(tag: String, owned: Array) -> Array:
	var owned_set: Dictionary = {}
	for raw in owned:
		owned_set[int(raw)] = true
	var out: Array = []
	var seen: Dictionary = {}
	if _mm == null or not _mm.has_method("get_adjacent_provinces"):
		return out
	for raw2 in owned:
		var pid := int(raw2)
		if pid <= 0 or seen.has(pid):
			continue
		var is_border := false
		var nbs_v: Variant = _mm.call("get_adjacent_provinces", pid, true)
		if not (nbs_v is Array):
			continue
		for nb in nbs_v as Array:
			var nid := int(nb)
			if owned_set.has(nid):
				continue
			var np: Object = _mm.call("get_province", nid) as Object
			if np == null or bool(np.get("is_sea")):
				continue
			var ot := str(np.get("owner_tag")).strip_edges().to_upper()
			if not ot.is_empty() and ot != tag:
				is_border = true
				break
		if is_border:
			seen[pid] = true
			out.append(pid)
	out.sort()
	return out


func _make(fid: String, tag: String, ftype: String, unit_name: String, pid: int) -> Object:
	var scr: GDScript = load("res://scripts/formations/Formation.gd") as GDScript
	if scr == null:
		return null
	var f: Object = scr.new() as Object
	if f == null:
		return null
	f.set("formation_id", fid)
	f.set("country_tag", tag)
	f.set("formation_type", ftype)
	f.set("name", unit_name)
	f.set("stationed_province_id", pid)
	f.set("strength", 1.0)
	f.set("organization", 1.0)
	f.set("readiness", 1.0)
	_lm.call("register_formation", f)
	return f


func _formation(fid: String) -> Object:
	if _lm == null or not _lm.has_method("get_formation"):
		return null
	var raw: Variant = _lm.call("get_formation", fid)
	if raw is Object:
		return raw as Object
	return null


func _mount_renderer() -> bool:
	var mr_script: Script = load(RENDERER) as Script
	if mr_script == null:
		_fail("MapRenderer script did not load")
		return false
	_mr = mr_script.new()
	var ui := CanvasLayer.new()
	ui.name = "UI"
	_mr.add_child(ui)
	root.add_child(_mr)
	await process_frame
	return true


func _assert_play_cards() -> void:
	_assert_state("JAP", SAKJU, "pocket", 0.15)
	_assert_state("JAP", CHONGJIN, "connected", 1.0)
	_assert_state("ITA", UDINE, "connected", 1.0)
	_assert_state("JAP", HOKKAIDO, "thin", 0.75)
	_assert_state("JAP", TOKYO, "connected", 1.0)
	var cap_row: Dictionary = _supply_state("JAP", TOKYO)
	if int(cap_row.get("capital", -1)) != TOKYO:
		_fail("Tokyo capital id on the supply row is %s" % str(cap_row.get("capital", -1)))
	else:
		_pass("supply row capital is Tokyo")
	var garr: Object = _formation("JAP_formation_4")
	var div5: Object = _formation("JAP_formation_5")
	var udine: Object = _formation("dr3_ita_udine")
	var thin: Object = _formation("dr3_jap_hokkaido")
	var tokyo: Object = _formation("JAP_formation_0")
	var air: Object = _formation("JAP_formation_3")
	if air == null or str(air.get("formation_type")) != "air_wing":
		air = _formation("dr3_jap_air")
	var fleet: Object = _formation("JAP_formation_2")
	if fleet == null or str(fleet.get("formation_type")) != "fleet":
		fleet = _formation("dr3_jap_fleet")
	var space_f: Object = _formation("dr3_jap_space")
	_assert_face(
		garr,
		[
			"Supply 15% · POCKET: no friendly neighbouring hex",
			"Below 50%: cannot capture empty hexes from here",
			"Fill 0%: no equipment issued yet.",
			"National stockpile is empty.",
			"it is not supply and not strength.",
		],
		[],
		"Sakju Garrison 4"
	)
	_assert_face(div5, ["Supply 100% · connected"], ["Below ", "POCKET", "ENCIRCLED", "thin corridor"], "Chongjin Division 5")
	_assert_face(
		udine,
		[
			"Supply 100% · connected",
			"Fill 28%: equipment on hand is below half the TOE.",
			"it is not supply and not strength.",
		],
		["Below "],
		"Udine"
	)
	_assert_face(thin, ["Supply 75% · thin corridor (1 friendly neighbour)"], ["Below "], "Hokkaido thin corridor")
	_assert_face(tokyo, ["Supply 100% · connected"], ["Below "], "Tokyo capital")
	_assert_no_supply(air, true, "air wing")
	_assert_no_supply(fleet, false, "fleet")
	_assert_no_supply(space_f, true, "space wing")


func _assert_chongjin_encircled_without_light_sim() -> void:
	if bool(_bm.call("_interactive_light_sim")):
		_fail("light sim still on after clearing EOA_LIVE_F5_EQUIV")
		return
	_assert_state("JAP", CHONGJIN, "encircled", 0.40)
	var div5: Object = _formation("JAP_formation_5")
	_assert_face(
		div5,
		[
			"Supply 40% · ENCIRCLED",
			"Below 50%: cannot capture empty hexes from here",
		],
		[" · connected", "POCKET", "thin corridor"],
		"Chongjin full path"
	)


func _supply_state(tag: String, pid: int) -> Dictionary:
	if _bm == null or not _bm.has_method("_land_side_supply_state"):
		_fail("BattleManager._land_side_supply_state missing")
		return {}
	var raw: Variant = _bm.call("_land_side_supply_state", tag, pid)
	if raw is Dictionary:
		return raw as Dictionary
	return {}


func _assert_state(tag: String, pid: int, kind: String, supply: float) -> void:
	var row := _supply_state(tag, pid)
	print("DR3_SUPPLY state %s %d %s" % [tag, pid, str(row)])
	var got_kind := str(row.get("kind", ""))
	var got_supply := float(row.get("supply", -1.0))
	if got_kind != kind or not is_equal_approx(got_supply, supply):
		_fail("%s %d supply kind=%s supply=%s want %s %.2f" % [tag, pid, got_kind, str(got_supply), kind, supply])
	else:
		_pass("%s %d %s %.2f" % [tag, pid, kind, supply])


func _card_texts(formation: Object) -> PackedStringArray:
	var out := PackedStringArray(["", ""])
	if _mr == null or formation == null:
		return out
	_mr.call("_show_unit_detail_popup", formation)
	var ui: Node = _mr.get_node_or_null("UI")
	if ui == null:
		return out
	var card: Node = ui.get_node_or_null("UnitDetailPopup")
	if card == null:
		return out
	for ch in card.find_children("*", "Label", true, false):
		var lab := ch as Label
		if lab == null:
			continue
		if str(lab.text).contains("Stationed:"):
			out[0] = lab.text
			out[1] = lab.tooltip_text
			return out
	return out


func _assert_face(formation: Object, need: Array, forbid: Array, label: String) -> void:
	if formation == null:
		_fail("%s formation missing" % label)
		return
	var texts := _card_texts(formation)
	var face := str(texts[0])
	var tip := str(texts[1])
	if face.is_empty():
		_fail("%s card face missing" % label)
		return
	var ok := true
	for item in need:
		var needle := str(item)
		if not face.contains(needle):
			_fail("%s face missing [%s] face=%s" % [label, needle, face])
			ok = false
		elif tip.contains(needle):
			_fail("%s line stayed on the tooltip [%s]" % [label, needle])
			ok = false
	for item2 in forbid:
		var bad := str(item2)
		if face.contains(bad):
			_fail("%s face has [%s] face=%s" % [label, bad, face])
			ok = false
	if ok:
		_pass(label)


func _assert_no_supply(formation: Object, want_fill_reason: bool, label: String) -> void:
	if formation == null:
		_fail("%s formation missing" % label)
		return
	var texts := _card_texts(formation)
	var face := str(texts[0])
	if face.is_empty():
		_fail("%s card face missing" % label)
		return
	if face.contains("Supply ") or face.contains("Below "):
		_fail("%s showed a supply line: %s" % [label, face])
		return
	if want_fill_reason:
		if not face.contains("Fill 0%: no equipment issued yet.") or not face.contains("it is not supply and not strength."):
			_fail("%s missing Fill reason: %s" % [label, face])
			return
		if str(texts[1]).contains("Fill 0%: no equipment issued yet."):
			_fail("%s Fill reason stayed on the tooltip" % label)
			return
	_pass("%s has no supply line" % label)
