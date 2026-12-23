# scripts/ui/ProvinceInfoScrollGuard.gd
## InfoPanel scrollbar/slider mouse must never fall through to map selection.
## MapRenderer._input still sees clicks; we arm the existing swallow + mark
## GUI-handled so the grabber is the only consumer.
class_name ProvinceInfoScrollGuard
extends Control

const GUTTER_PX := 22.0
const OUTSIDE_PX := 10.0

var _panel: Control
var _scroll: ScrollContainer
var _dragging: bool = false
var _bar: VScrollBar = null


func _ready() -> void:
	if name.is_empty() or name == "Control":
		name = "ProvinceInfoScrollGuardView"
	mouse_filter = Control.MOUSE_FILTER_STOP
	mouse_default_cursor_shape = Control.CURSOR_VSIZE
	z_index = 30
	z_as_relative = false
	set_meta("blocks_edge_pan", true)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(true)
	set_process_input(true)
	_bind()


func bind_panel(panel: Control) -> void:
	_panel = panel
	if _panel != null:
		_scroll = _panel.get_node_or_null("InfoScroll") as ScrollContainer
		if _scroll != null:
			_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
			_bar = _scroll.get_v_scroll_bar()
			if _bar != null:
				_bar.mouse_filter = Control.MOUSE_FILTER_STOP
				if not _bar.gui_input.is_connected(_on_bar_gui):
					_bar.gui_input.connect(_on_bar_gui)
	_layout_gutter()


func _bind() -> void:
	if _panel != null:
		return
	var parent := get_parent()
	if parent is Control and str(parent.name) == "InfoPanel":
		bind_panel(parent as Control)
		return
	var tree := get_tree()
	if tree == null:
		return
	var found := tree.root.find_child("InfoPanel", true, false)
	if found is Control:
		if get_parent() != found:
			var old := get_parent()
			if old != null:
				old.remove_child(self)
			(found as Control).add_child(self)
		bind_panel(found as Control)


func _process(_delta: float) -> void:
	if _panel == null or not is_instance_valid(_panel):
		_bind()
		return
	_layout_gutter()


func _layout_gutter() -> void:
	if _panel == null or not is_instance_valid(_panel):
		visible = false
		return
	visible = _panel.visible
	if not visible:
		return
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	# Cover the native VScrollBar plus a few px past the cyan frame (the
	# grabber used to sit outside InfoPanel, so map _input won the click).
	if get_parent() == _panel.get_parent():
		position = Vector2(_panel.position.x + _panel.size.x - GUTTER_PX, _panel.position.y + 36.0)
		size = Vector2(GUTTER_PX + OUTSIDE_PX, maxf(_panel.size.y - 48.0, 40.0))
		return
	var r := _panel.get_rect()
	position = Vector2(maxf(r.size.x - GUTTER_PX, 0.0), 36.0)
	size = Vector2(GUTTER_PX + OUTSIDE_PX, maxf(r.size.y - 48.0, 40.0))


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			_arm_map_swallow()
			_apply_scroll_from_point(mb.position.y)
			accept_event()
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_wheel(mb)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_apply_scroll_from_point((event as InputEventMouseMotion).position.y)
		accept_event()
		var vp2 := get_viewport()
		if vp2 != null:
			vp2.set_input_as_handled()


func _on_bar_gui(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			_arm_map_swallow()
			accept_event()
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not _dragging and not _pointer_on_gutter(event):
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			_dragging = true
			_arm_map_swallow()
		else:
			_dragging = false
			_arm_map_swallow()
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()
	elif event is InputEventMouseMotion and _dragging:
		var vp2 := get_viewport()
		if vp2 != null:
			vp2.set_input_as_handled()
		if _scroll != null:
			_apply_scroll_from_point(get_local_mouse_position().y)


func _pointer_on_gutter(event: InputEvent) -> bool:
	if not visible or not (event is InputEventMouse):
		return false
	var pos := (event as InputEventMouse).position
	return get_global_rect().has_point(pos)


func _wheel(mb: InputEventMouseButton) -> void:
	if _scroll == null:
		return
	var step := 48
	if mb.button_index == MOUSE_BUTTON_WHEEL_UP:
		_scroll.scroll_vertical = maxi(0, _scroll.scroll_vertical - step)
	else:
		_scroll.scroll_vertical = _scroll.scroll_vertical + step


func _apply_scroll_from_point(local_y: float) -> void:
	if _scroll == null:
		return
	var bar := _scroll.get_v_scroll_bar()
	if bar == null:
		return
	var h := maxf(size.y, 1.0)
	var t := clampf(local_y / h, 0.0, 1.0)
	var span := maxf(bar.max_value - bar.min_value - bar.page, 0.0)
	bar.value = bar.min_value + span * t


func _arm_map_swallow() -> void:
	CloseReleaseSwallow.arm_from(self)
	var tree := get_tree()
	if tree == null:
		return
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null:
		mr = tree.root.find_child("MapRenderer", true, false)
	if mr != null and mr.has_method("arm_ui_close_release_swallow"):
		mr.call("arm_ui_close_release_swallow", true)
