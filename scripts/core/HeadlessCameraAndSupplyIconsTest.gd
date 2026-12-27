extends SceneTree

## Ship Wave 1 headless test:
## 1. Continuous WASD/Arrow panning in _process(delta) + LineEdit/TextEdit & modal suppression + focus-out guard.
## 2. Screen-edge mouse panning deadzones + 4K scaled viewport edges + persisted ON/OFF toggle.
## 3. Screen-space-clamped FactoryStatus / AgentPresence / Infrastructure / Supply-hub icon radii across close/mid/far zoom.
## 4. Zero duplicate StrategicFlowOverlay add_child parent errors on repeated refresh/init.
##
##   tools/run_godot.sh --headless --path . -s res://scripts/core/HeadlessCameraAndSupplyIconsTest.gd

var MapRendererScript: Script = null
var FactoryStatusLayerScript: Script = null
var AgentPresenceLayerScript: Script = null
var InfraOverlayScript: Script = null
var StrategicFlowScript: Script = null
var MapZoomLODScript: Script = null

var _failures: int = 0
var _mr: Node = null
var _cam: Camera2D = null
var _container: Node2D = null
var _ui: CanvasLayer = null


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	_cleanup()
	var ok := _failures == 0
	print("HeadlessCameraAndSupplyIconsTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessCameraAndSupplyIconsTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessCameraAndSupplyIconsTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessCameraAndSupplyIconsTest: ", msg)


func _setup_fixture() -> bool:
	MapRendererScript = load("res://scripts/map/MapRenderer.gd") as Script
	FactoryStatusLayerScript = load("res://scripts/map/FactoryStatusLayer.gd") as Script
	AgentPresenceLayerScript = load("res://scripts/map/AgentPresenceLayer.gd") as Script
	InfraOverlayScript = load("res://scripts/map/InfrastructureOverlayLayer.gd") as Script
	StrategicFlowScript = load("res://scripts/map/StrategicFlowOverlayLayer.gd") as Script
	MapZoomLODScript = load("res://scripts/map/MapZoomLOD.gd") as Script
	if MapRendererScript == null or FactoryStatusLayerScript == null or AgentPresenceLayerScript == null or InfraOverlayScript == null or StrategicFlowScript == null or MapZoomLODScript == null:
		_fail("failed to load one or more map scripts")
		return false
	_mr = MapRendererScript.new() as Node
	if _mr == null:
		_fail("failed to instantiate MapRenderer")
		return false
	_container = Node2D.new()
	_container.name = "ProvinceContainers"
	_mr.add_child(_container)
	if "container" in _mr:
		_mr.set("container", _container)
	_ui = CanvasLayer.new()
	_ui.name = "UI"
	_mr.add_child(_ui)
	_cam = Camera2D.new()
	_cam.name = "MapCamera"
	_cam.position = Vector2(4000.0, 1800.0)
	_cam.zoom = Vector2.ONE
	_cam.enabled = true
	_mr.add_child(_cam)
	root.add_child(_mr)
	_cam.make_current()
	_mr.set("_close_suppress_edge", false)
	_mr.set("_close_click_was_north_strip", false)
	_mr.set("_close_camera_locked", false)
	_mr.set("_close_click_guard", false)
	_mr.set("_hold_camera_until_msec", 0)
	_mr.set("_map_pick_block_until_msec", 0)
	_mr.set("enable_map_wrap", false)
	_mr.set("_current_theater_bounds", Rect2(0.0, 0.0, 16000.0, 8000.0))
	return true


func _cleanup() -> void:
	for act in ["move_up", "move_down", "move_left", "move_right"]:
		Input.action_release(act)
	MapViewInput.set_edge_pan_enabled(true, true)
	if _mr != null and is_instance_valid(_mr):
		_mr.queue_free()
	_mr = null
	_cam = null
	_container = null
	_ui = null


func _run() -> void:
	if not _setup_fixture():
		return
	await process_frame
	await _test_wasd_continuous_and_suppressions()
	_test_edge_pan_toggle_and_deadzones()
	_test_supply_hub_icon_screen_clamps()
	_test_strategic_flow_overlay_parent_guard()


func _test_wasd_continuous_and_suppressions() -> void:
	# Isolate WASD assertions from headless (0,0) mouse rim edge-pan
	MapViewInput.set_edge_pan_enabled(false, false)
	# 1) Continuous WASD/action pan across 8 frames
	_cam.global_position = Vector2(4000.0, 1800.0)
	_mr.set("_wasd_pan_vel", Vector2.ZERO)
	Input.action_press("move_up")
	Input.action_press("move_right")
	var prev := _cam.global_position
	var steps: Array[float] = []
	for _i in range(8):
		_mr.call("_handle_camera_input", 1.0 / 60.0)
		var d := _cam.global_position - prev
		if d.x <= 0.0 or d.y >= 0.0:
			_fail("WASD diagonal step wrong sign: %s" % str(d))
			Input.action_release("move_up")
			Input.action_release("move_right")
			return
		steps.append(d.length())
		prev = _cam.global_position
	Input.action_release("move_up")
	Input.action_release("move_right")
	if steps[steps.size() - 1] <= steps[0] * 1.1:
		_fail("WASD ramp should smoothly accelerate from initial tap (first=%.2f last=%.2f)" % [steps[0], steps[steps.size() - 1]])
		return
	# Decay to zero smoothly after release (no sticking)
	for _j in range(20):
		_mr.call("_handle_camera_input", 1.0 / 60.0)
	var settled_vel: Vector2 = _mr.get("_wasd_pan_vel") as Vector2
	if settled_vel != Vector2.ZERO:
		_fail("WASD velocity stuck after release: %s" % str(settled_vel))
		return

	# 2) LineEdit focus suppresses WASD completely
	var le := LineEdit.new()
	le.name = "TestSearchEdit"
	_ui.add_child(le)
	le.grab_focus()
	await process_frame
	var before_le := _cam.global_position
	Input.action_press("move_left")
	for _k in range(4):
		_mr.call("_handle_camera_input", 1.0 / 60.0)
	Input.action_release("move_left")
	if _cam.global_position.distance_to(before_le) > 0.01:
		_fail("LineEdit focus did not suppress WASD pan")
		le.queue_free()
		return
	le.release_focus()
	le.queue_free()
	await process_frame

	# 3) TextEdit focus suppresses WASD completely
	var te := TextEdit.new()
	te.name = "TestNotesEdit"
	_ui.add_child(te)
	te.grab_focus()
	await process_frame
	var before_te := _cam.global_position
	Input.action_press("move_down")
	for _k in range(4):
		_mr.call("_handle_camera_input", 1.0 / 60.0)
	Input.action_release("move_down")
	if _cam.global_position.distance_to(before_te) > 0.01:
		_fail("TextEdit focus did not suppress WASD pan")
		te.queue_free()
		return
	te.release_focus()
	te.queue_free()
	await process_frame

	# 4) Open modal (MainMenu) suppresses WASD
	var modal := Control.new()
	modal.name = "DiplomacyView"
	modal.size = Vector2(800.0, 600.0)
	modal.visible = true
	root.add_child(modal)
	await process_frame
	var before_modal := _cam.global_position
	Input.action_press("move_right")
	for _m in range(4):
		_mr.call("_handle_camera_input", 1.0 / 60.0)
	Input.action_release("move_right")
	if _cam.global_position.distance_to(before_modal) > 0.01:
		_fail("Visible DiplomacyView modal did not suppress WASD pan")
		modal.queue_free()
		return
	modal.queue_free()
	await process_frame

	# 5) Window focus-out clears velocity and latches until fresh release
	Input.action_press("move_up")
	_mr.call("_handle_camera_input", 1.0 / 60.0)
	_mr.notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT)
	var after_focus_out := _cam.global_position
	_mr.call("_handle_camera_input", 1.0 / 60.0)
	if _cam.global_position.distance_to(after_focus_out) > 0.01:
		_fail("Window focus-out did not latch held WASD key")
		Input.action_release("move_up")
		return
	Input.action_release("move_up")
	_mr.call("_handle_camera_input", 1.0 / 60.0)
	MapViewInput.set_edge_pan_enabled(true, false)
	_pass("WASD continuous ramp/decay, LineEdit/TextEdit/modal suppression, and focus-out latch")


func _test_edge_pan_toggle_and_deadzones() -> void:
	# 1) Persisted toggle ON/OFF via ConfigFile
	MapViewInput.reset_camera_settings_for_test()
	MapViewInput.set_edge_pan_enabled(false, true)
	MapViewInput.reset_camera_settings_for_test()
	if MapViewInput.is_edge_pan_enabled():
		_fail("edge_pan_enabled=false did not persist to ConfigFile")
		return
	if MapViewInput.edge_pan_direction_screen(root) != Vector2.ZERO:
		_fail("edge_pan_direction_screen must return ZERO when toggle is OFF")
		return
	MapViewInput.set_edge_pan_enabled(true, true)
	MapViewInput.reset_camera_settings_for_test()
	if not MapViewInput.is_edge_pan_enabled():
		_fail("edge_pan_enabled=true did not persist to ConfigFile")
		return

	# 2) 4K native (3840x2160) & 4K scaled viewport (1920x1080) edges + deadzones
	for sz in [Vector2(3840.0, 2160.0), Vector2(1920.0, 1080.0)]:
		var left := MapViewInput.edge_pan_direction_at(Vector2(2.0, sz.y * 0.5), sz, false, true, true)
		var right := MapViewInput.edge_pan_direction_at(Vector2(sz.x - 2.0, sz.y * 0.5), sz, false, true, true)
		var top := MapViewInput.edge_pan_direction_at(Vector2(sz.x * 0.5, 58.0), sz, true, true, true, true, false, 56.0)
		var bottom := MapViewInput.edge_pan_direction_at(Vector2(sz.x * 0.5, sz.y - 2.0), sz, false, true, true)
		if left != Vector2(-1, 0) or right != Vector2(1, 0) or top != Vector2(0, -1) or bottom != Vector2(0, 1):
			_fail("4K rim mismatch at %s: L=%s R=%s T=%s B=%s" % [str(sz), str(left), str(right), str(top), str(bottom)])
			return
		# Deadzones: interior, unfocused, mouse outside, hovered UI, behind TopInfoBar
		if MapViewInput.edge_pan_direction_at(sz * 0.5, sz, false, true, true) != Vector2.ZERO:
			_fail("interior must not edge pan at %s" % str(sz))
			return
		if MapViewInput.edge_pan_direction_at(Vector2(2.0, sz.y * 0.5), sz, false, false, true) != Vector2.ZERO:
			_fail("unfocused window must not edge pan at %s" % str(sz))
			return
		if MapViewInput.edge_pan_direction_at(Vector2(2.0, sz.y * 0.5), sz, false, true, false) != Vector2.ZERO:
			_fail("mouse outside window must not edge pan at %s" % str(sz))
			return
		if MapViewInput.edge_pan_direction_at(Vector2(sz.x - 2.0, sz.y * 0.5), sz, true, true, true) != Vector2.ZERO:
			_fail("hovered UI must block edge pan at %s" % str(sz))
			return
		if MapViewInput.edge_pan_direction_at(Vector2(sz.x * 0.5, 20.0), sz, true, true, true, true, false, 56.0) != Vector2.ZERO:
			_fail("TopInfoBar body above north_origin_y must not edge pan at %s" % str(sz))
			return
	_pass("screen-edge pan persisted toggle ON/OFF and 4K native/scaled rims + deadzones")


func _test_supply_hub_icon_screen_clamps() -> void:
	var zooms := [0.35, 1.5, 4.0, 8.0, 12.0]
	for z_v in zooms:
		var z: float = float(z_v)
		var fac_screen_r: float = FactoryStatusLayerScript.world_radius_for_zoom(z) * z
		if fac_screen_r < FactoryStatusLayerScript.MIN_SCREEN_RADIUS_PX - 0.05 or fac_screen_r > FactoryStatusLayerScript.MAX_SCREEN_RADIUS_PX + 0.05:
			_fail("FactoryStatusLayer screen radius out of bounds at z=%.2f: %.2f" % [z, fac_screen_r])
			return
		var ag_screen_r: float = AgentPresenceLayerScript.world_radius_for_zoom(z) * z
		if ag_screen_r < AgentPresenceLayerScript.MIN_SCREEN_RADIUS_PX - 0.05 or ag_screen_r > AgentPresenceLayerScript.MAX_SCREEN_RADIUS_PX + 0.05:
			_fail("AgentPresenceLayer screen radius out of bounds at z=%.2f: %.2f" % [z, ag_screen_r])
			return
		var infra_screen_r: float = InfraOverlayScript.clamped_marker_world_radius(24.0, z, 14.0, 6.0) * z
		if infra_screen_r < 5.95 or infra_screen_r > 14.05:
			_fail("InfrastructureOverlayLayer screen radius out of bounds at z=%.2f: %.2f" % [z, infra_screen_r])
			return
		var sup_screen_r: float = MapZoomLODScript.supply_node_world_radius(10.0, z) * z
		if sup_screen_r > MapZoomLODScript.SUPPLY_NODE_RADIUS_SCREEN_PX_CAP + 0.05:
			_fail("SupplyMapLayer node screen radius exceeded cap at z=%.2f: %.2f" % [z, sup_screen_r])
			return
	_pass("FactoryStatus / AgentPresence / Infrastructure / Supply-hub screen radii clamped across z=0.35..12.0")


func _test_strategic_flow_overlay_parent_guard() -> void:
	var base_count: int = _container.get_child_count()
	var flow: Node2D = StrategicFlowScript.new() as Node2D
	_mr.call("add_overlay_layer", "StrategicFlowOverlay", flow, 4)
	# Re-add the exact same already-parented node (the exact _arm_budgeted_flow_layer bug!)
	_mr.call("add_overlay_layer", "StrategicFlowOverlay", flow, 4)
	_mr.call("add_overlay_layer", "StrategicFlowOverlay", flow, 4)
	if flow.get_parent() != _container:
		_fail("StrategicFlowOverlay parent mismatch after repeated add_overlay_layer")
		return
	if _container.get_child_count() != base_count + 1:
		_fail("Expected %d children under ProvinceContainers, got %d" % [base_count + 1, _container.get_child_count()])
		return
	# Now replace with a fresh instance under the same name
	var flow2: Node2D = StrategicFlowScript.new() as Node2D
	_mr.call("add_overlay_layer", "StrategicFlowOverlay", flow2, 4)
	if flow2.get_parent() != _container or flow2.name != "StrategicFlowOverlay":
		_fail("Replacement StrategicFlowOverlay did not keep exact name/parent: name=%s" % str(flow2.name))
		return
	if _container.get_child_count() != base_count + 1:
		_fail("Expected %d children after replacement, got %d" % [base_count + 1, _container.get_child_count()])
		return
	_pass("add_overlay_layer cleanly guards repeated/reparented StrategicFlowOverlay with 0 duplicate errors")
