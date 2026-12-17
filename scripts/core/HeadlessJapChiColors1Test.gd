extends SceneTree

## M1-A4. China and Japan paints must read as different countries.
## CHI is the INTERIM hex in ScenarioLoader._1936_NATION_COLORS.
## JAP stays the scenario-JSON major colour. PRC and MAN stay put.
## The unit plate stores the raw nation colour and paints c*0.62+0.16.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessJapChiColors1Test.gd

const CHI_HEX := "#FF00CC"
const JAP_HEX := "#FF4500"
const SOV_HEX := "#5C1A1A"
const MON_HEX := "#C4272F"
const MAN_HEX := "#FFDE00"
const PRC_HEX := "#DE2910"
const MIN_DISTANCE := 40.0

var _failures: int = 0


func _init() -> void:
	call_deferred("_run_and_quit")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessJapChiColors1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessJapChiColors1Test: ", msg)


func _run_and_quit() -> void:
	_run()
	var ok := _failures == 0
	print("HeadlessJapChiColors1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessJapChiColors1Test: RESULT=", "PASS" if ok else "FAIL")
	quit(0 if ok else 1)


func _lin(channel_255: float) -> float:
	var x := channel_255 / 255.0
	if x <= 0.04045:
		return x / 12.92
	return pow((x + 0.055) / 1.055, 2.4)


func _lab(hex_s: String) -> Vector3:
	var h := hex_s.strip_edges().trim_prefix("#")
	var r := _lin(float(h.substr(0, 2).hex_to_int()))
	var g := _lin(float(h.substr(2, 2).hex_to_int()))
	var b := _lin(float(h.substr(4, 2).hex_to_int()))
	var x := 0.4124564 * r + 0.3575761 * g + 0.1804375 * b
	var y := 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
	var z := 0.0193339 * r + 0.1191920 * g + 0.9503041 * b
	var fx := _lab_f(x / 0.95047)
	var fy := _lab_f(y / 1.0)
	var fz := _lab_f(z / 1.08883)
	return Vector3(116.0 * fy - 16.0, 500.0 * (fx - fy), 200.0 * (fy - fz))


func _lab_f(t: float) -> float:
	if t > 0.008856:
		return pow(t, 1.0 / 3.0)
	return 7.787037 * t + 16.0 / 116.0


func _cie76(a: String, b: String) -> float:
	return _lab(a).distance_to(_lab(b))


func _read_text(res_path: String) -> String:
	var abs_path := ProjectSettings.globalize_path(res_path)
	if not FileAccess.file_exists(abs_path):
		return ""
	return FileAccess.get_file_as_string(abs_path)


func _tag_color(json_text: String, tag: String) -> String:
	var at := json_text.find('"tag": "%s"' % tag)
	if at < 0:
		return ""
	var window := json_text.substr(at, 500)
	var key := '"color": "'
	var cpos := window.find(key)
	if cpos < 0:
		return ""
	var start := cpos + key.length()
	var end := window.find('"', start)
	if end < 0:
		return ""
	return window.substr(start, end - start).to_upper()


func _palette() -> Dictionary:
	var scr: Script = load("res://scripts/core/ScenarioLoader.gd") as Script
	if scr == null:
		_fail("ScenarioLoader missing")
		return {}
	var consts: Dictionary = scr.get_script_constant_map()
	var colors: Variant = consts.get("_1936_NATION_COLORS", null)
	if not (colors is Dictionary):
		_fail("palette const missing")
		return {}
	return colors as Dictionary


func _plate_channel(c: float) -> float:
	return clampf(c * 0.62 + 0.16, 0.18, 0.92)


func _run() -> void:
	var palette := _palette()
	if palette.is_empty():
		return
	var chi := str(palette.get("CHI", "")).to_upper()
	var mon := str(palette.get("MON", "")).to_upper()
	var man := str(palette.get("MAN", "")).to_upper()
	var prc := str(palette.get("PRC", "")).to_upper()
	var accurate := _read_text("res://data/scenarios/world_accurate.json")
	var full := _read_text("res://data/scenarios/world_full.json")
	var jap := _tag_color(accurate, "JAP")
	var jap_full := _tag_color(full, "JAP")
	var sov := _tag_color(accurate, "SOV")
	if chi != CHI_HEX:
		_fail("CHI palette %s expected %s" % [chi, CHI_HEX])
	else:
		_pass("CHI palette " + chi)
	if jap != JAP_HEX or jap_full != JAP_HEX:
		_fail("JAP scenario accurate=%s full=%s" % [jap, jap_full])
	else:
		_pass("JAP stays " + jap)
	if sov != SOV_HEX:
		_fail("SOV scenario " + sov)
	else:
		_pass("SOV stays " + sov)
	if mon != MON_HEX or man != MAN_HEX or prc != PRC_HEX:
		_fail("neighbours MON=%s MAN=%s PRC=%s" % [mon, man, prc])
	else:
		_pass("MON MAN PRC unchanged")
	var d_jap := _cie76(chi, jap if not jap.is_empty() else JAP_HEX)
	var d_sov := _cie76(chi, sov if not sov.is_empty() else SOV_HEX)
	var d_mon := _cie76(chi, mon if not mon.is_empty() else MON_HEX)
	var d_man := _cie76(chi, man if not man.is_empty() else MAN_HEX)
	print("JAPCHI chi=%s jap=%s d_jap=%.1f d_sov=%.1f d_mon=%.1f d_man=%.1f" % [chi, jap, d_jap, d_sov, d_mon, d_man])
	if d_jap < MIN_DISTANCE or d_sov < MIN_DISTANCE or d_mon < MIN_DISTANCE:
		_fail("CIE76 below %.0f jap=%.1f sov=%.1f mon=%.1f" % [MIN_DISTANCE, d_jap, d_sov, d_mon])
	else:
		_pass("CHI is clear of JAP, SOV, and MON")
	var scr: Script = load("res://scripts/map/MapRenderer.gd") as Script
	if scr == null:
		_fail("MapRenderer missing")
		return
	var mr: Node = scr.new() as Node
	if mr == null or not mr.has_method("_make_unit_nation_plate"):
		_fail("plate builder missing")
		if mr != null:
			mr.free()
		return
	var raw := Color(chi if not chi.is_empty() else CHI_HEX)
	var plate: Polygon2D = mr.call("_make_unit_nation_plate", raw) as Polygon2D
	if plate == null:
		_fail("plate was null")
		mr.free()
		return
	var meta: Color = plate.get_meta("eoa_owner_color") as Color
	var painted := Color(
		_plate_channel(raw.r),
		_plate_channel(raw.g),
		_plate_channel(raw.b),
		0.96
	)
	if not meta.is_equal_approx(raw):
		_fail("plate meta %s raw %s" % [meta, raw])
	elif not plate.color.is_equal_approx(painted):
		_fail("plate paint %s expected %s" % [plate.color, painted])
	else:
		_pass("plate meta is the nation colour and paint is c*0.62+0.16")
	plate.free()
	mr.free()
