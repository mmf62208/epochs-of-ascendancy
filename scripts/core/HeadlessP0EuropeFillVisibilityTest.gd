extends SceneTree

## P0 regression: zero on-screen European land province fills may be hidden at any zoom
## (0.035 .. 14.0), at 1280x800 or 3840x2160, including pan/zoom transitions and the
## inspector Close suspend/hold followed by a zoom-only change.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessP0EuropeFillVisibilityTest.gd

const ZOOMS: Array[float] = [0.035, 0.40, 0.75, 1.20, 2.50, 6.00, 14.0]
const EUROPE_CODES: Array[String] = ["ES", "FR", "IT", "HR", "BA", "RS", "SI", "PT", "CH", "AT", "DE", "BE", "NL", "ME", "MK", "AL", "XK"]

var _failures := 0
var _country: Dictionary = {}


func _init() -> void:
	OS.set_environment("EOA_SMOKE_AUTO_BEGIN", "1")
	_load_countries()
	call_deferred("_start")


func _load_countries() -> void:
	var f := FileAccess.open("res://data/provinces_world_accurate/provinces_base.json", FileAccess.READ)
	if f == null:
		return
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	var arr: Array = []
	if parsed is Dictionary and (parsed as Dictionary).has("provinces"):
		arr = (parsed as Dictionary)["provinces"]
	elif parsed is Array:
		arr = parsed
	for p in arr:
		if p is Dictionary:
			_country[int((p as Dictionary).get("id", -1))] = str((p as Dictionary).get("cntr_code", ""))


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessP0EuropeFillVisibilityTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessP0EuropeFillVisibilityTest: ", msg)


func _check(label: String, ok: bool) -> void:
	if ok:
		_pass(label)
	else:
		_fail(label)


func _frames(n: int) -> void:
	for _i in n:
		await process_frame


func _poly_aabb(node: Node2D) -> Rect2:
	var out := Rect2()
	var first := true
	for child in node.get_children():
		if not (child is Polygon2D):
			continue
		var poly := child as Polygon2D
		if str(poly.name).begins_with("AsiaEndStar"):
			continue
		for p in poly.polygon:
			var gp: Vector2 = poly.to_global(p)
			if first:
				out = Rect2(gp, Vector2.ZERO)
				first = false
			else:
				out = out.expand(gp)
	return out


func _fill_shown(node: Node2D) -> bool:
	if not node.is_visible_in_tree():
		return false
	var any := false
	for child in node.get_children():
		if child is Polygon2D and not str(child.name).begins_with("AsiaEndStar"):
			var p := child as Polygon2D
			if p.visible and p.modulate.a > 0.05 and p.color.a > 0.05:
				any = true
	return any


## Returns [europe_on_screen, europe_hidden, all_on_screen, all_hidden]
func _audit(mr: Node) -> Array:
	var pnodes: Dictionary = mr.get("province_nodes")
	var inv: Transform2D = mr.get_viewport().get_canvas_transform().affine_inverse()
	var vs: Vector2 = mr.get_viewport().get_visible_rect().size
	var a := inv * Vector2.ZERO
	var b := inv * vs
	var tr := Rect2(a, b - a).abs()
	var eu_on := 0
	var eu_hid := 0
	var on := 0
	var hid := 0
	for pid_v in pnodes.keys():
		var pid := int(pid_v)
		var nd: Node2D = pnodes[pid_v] as Node2D
		if nd == null or not is_instance_valid(nd):
			continue
		if not tr.intersects(_poly_aabb(nd), true):
			continue
		var shown := _fill_shown(nd)
		on += 1
		if not shown:
			hid += 1
		if EUROPE_CODES.has(str(_country.get(pid, ""))):
			eu_on += 1
			if not shown:
				eu_hid += 1
	return [eu_on, eu_hid, on, hid]


func _audit_check(mr: Node, cam: Camera2D, label: String) -> void:
	var r := _audit(mr)
	_check(
		"%s z=%.3f: Europe land fills visible %d/%d, all on-screen fills visible %d/%d" % [label, cam.zoom.x, r[0] - r[1], r[0], r[2] - r[3], r[2]],
		r[0] > 0 and r[1] == 0 and r[3] == 0
	)


func _start() -> void:
	await _frames(2)
	_check("province country table loaded (%d)" % _country.size(), _country.size() >= 3596)
	var err := change_scene_to_file("res://scenes/TestScenario.tscn")
	if err != OK:
		_fail("TestScenario.tscn failed to load (%d)" % err)
		_finish()
		return
	var mr: Node = null
	var deadline := Time.get_ticks_msec() + 300000
	while Time.get_ticks_msec() < deadline:
		await process_frame
		var cand := get_first_node_in_group("map_renderer")
		if cand != null and "province_nodes" in cand and (cand.get("province_nodes") as Dictionary).size() >= 3000:
			mr = cand
			break
	if mr == null:
		_fail("MapRenderer did not finish booting 1936 board")
		_finish()
		return
	await _frames(40)
	var pnodes: Dictionary = mr.get("province_nodes")
	_check("world_full board has 3596 province nodes (%d)" % pnodes.size(), pnodes.size() == 3596)
	var cam: Camera2D = mr.get_viewport().get_camera_2d()
	if cam == null:
		_fail("Camera2D missing")
		_finish()
		return
	var cents: Dictionary = mr.get("province_centroids")
	var pavia: Vector2 = cents[710878]
	var madrid: Vector2 = cents[710643]
	var paris: Vector2 = cents[710707]

	for vp in [Vector2i(1280, 800), Vector2i(3840, 2160)]:
		DisplayServer.window_set_size(vp)
		root.size = vp
		await _frames(5)
		var tag := "%dx%d" % [vp.x, vp.y]
		_check("%s viewport applied (%s)" % [tag, str(mr.get_viewport().get_visible_rect().size)], mr.get_viewport().get_visible_rect().size == Vector2(vp))
		mr.set("_viewport_cull_suspend_until_msec", 0)
		mr.set("_viewport_cull_hold_after_close", false)
		mr.call("_unlock_close_camera")

		# Static zooms centered on Pavia / northern Italy.
		for z in ZOOMS:
			cam.zoom = Vector2(z, z)
			cam.global_position = pavia
			await _frames(6)
			_audit_check(mr, cam, tag + " static Pavia")

		# Pan/zoom transitions: close on Pavia, pan to Madrid and Paris, zoom back out stepwise.
		cam.zoom = Vector2(3.5, 3.5)
		cam.global_position = pavia
		await _frames(6)
		cam.global_position = madrid
		await _frames(4)
		_audit_check(mr, cam, tag + " close pan Madrid")
		cam.global_position = paris
		await _frames(4)
		_audit_check(mr, cam, tag + " close pan Paris")
		cam.global_position = pavia
		var zz := 3.5
		while zz > 0.66:
			zz *= 0.85
			cam.zoom = Vector2(zz, zz)
			await _frames(1)
			_audit_check(mr, cam, tag + " wheel-out step")
		await _frames(10)

		# Close suspend/hold, then zoom-only changes (the m1-rc5 Swiss-cheese repro).
		for close_z in [4.0, 2.5]:
			cam.zoom = Vector2(close_z, close_z)
			cam.global_position = pavia
			await _frames(8)
			if mr.has_method("_dismiss_inspector_and_restore_input"):
				mr.call("_dismiss_inspector_and_restore_input")
			await _frames(2)
			mr.call("_unlock_close_camera")
			for z in [1.2, 0.9, 0.7, 0.4]:
				cam.zoom = Vector2(z, z)
				await _frames(8)
				_audit_check(mr, cam, tag + " after Close at %.1f then zoom-out" % close_z)
			# small pan under the 500u hold threshold, then zoom in again
			cam.global_position = pavia + Vector2(120, -60)
			cam.zoom = Vector2(1.5, 1.5)
			await _frames(8)
			_audit_check(mr, cam, tag + " after Close + small pan")
			mr.set("_viewport_cull_suspend_until_msec", 0)
			mr.set("_viewport_cull_hold_after_close", false)
			mr.call("_unlock_close_camera")
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessP0EuropeFillVisibilityTest: RESULT=%s failures=%d" % ["PASS" if ok else "FAIL", _failures])
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)
