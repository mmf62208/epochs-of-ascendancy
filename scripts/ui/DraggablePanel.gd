# scripts/ui/DraggablePanel.gd
class_name DraggablePanel
extends Control

## Drag a panel by its root or by an optional handle (e.g. title bar).
## Clicking any part of the panel raises it above other open screens.

@export var drag_handle: Control = null
@export var panel_resizable: bool = true
@export var min_panel_size: Vector2 = Vector2(360, 320)

var _dragging := false
var _drag_offset := Vector2.ZERO
var user_placed := false
var _resizing := false
var _resize_start_mouse := Vector2.ZERO
var _resize_start_size := Vector2.ZERO
var _resize_grip: Control = null

## Shared stacking so each bring-to-front lands above the last.
static var _stack_z: int = 100


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_pin_top_left_anchors()
	if z_index < 80:
		z_index = 80
	var handle := drag_handle if drag_handle != null else self
	handle.mouse_filter = Control.MOUSE_FILTER_STOP
	if not handle.gui_input.is_connected(_on_drag_input):
		handle.gui_input.connect(_on_drag_input)
	# Raise when clicking anywhere on the panel body (not only the title bar).
	if handle != self and not gui_input.is_connected(_on_panel_raise_input):
		gui_input.connect(_on_panel_raise_input)
	if not gui_input.is_connected(_on_panel_consume_input):
		gui_input.connect(_on_panel_consume_input)
	# Full-rect background must STOP so map pan/zoom cannot leak through empty chrome.
	var bg := get_node_or_null("Background") as Control
	if bg != null:
		bg.mouse_filter = Control.MOUSE_FILTER_STOP
	_harden_scroll_and_bars(self)
	set_process_unhandled_input(true)
	if panel_resizable:
		_ensure_resize_grip()


func bring_to_front() -> void:
	_stack_z = maxi(_stack_z + 1, 100)
	z_index = _stack_z
	var p := get_parent()
	if p != null:
		p.move_child(self, p.get_child_count() - 1)


func _pin_top_left_anchors() -> void:
	## Center / full-rect presets fight 2D dragging (Y especially). Top-left
	## offsets make global_position authoritative.
	if not is_zero_approx(anchor_left) or not is_zero_approx(anchor_top) \
			or not is_zero_approx(anchor_right) or not is_zero_approx(anchor_bottom):
		var keep := size
		set_anchors_preset(Control.PRESET_TOP_LEFT, false)
		grow_horizontal = Control.GROW_DIRECTION_END
		grow_vertical = Control.GROW_DIRECTION_END
		if keep.x >= 8.0 and keep.y >= 8.0:
			size = keep


func _harden_scroll_and_bars(n: Node) -> void:
	if n == null:
		return
	if n is ScrollContainer:
		var sc := n as ScrollContainer
		sc.mouse_filter = Control.MOUSE_FILTER_STOP
		if not sc.gui_input.is_connected(_on_panel_consume_input):
			sc.gui_input.connect(_on_panel_consume_input)
	if n is VScrollBar or n is HScrollBar:
		(n as Control).mouse_filter = Control.MOUSE_FILTER_STOP
	for child in n.get_children():
		_harden_scroll_and_bars(child)


func _on_panel_consume_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN \
				or mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_MIDDLE \
				or mb.button_index == MOUSE_BUTTON_RIGHT:
			accept_event()
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()
	elif event is InputEventMouseMotion and (_dragging or _resizing):
		accept_event()
		var vp_m := get_viewport()
		if vp_m != null:
			vp_m.set_input_as_handled()


func _on_panel_raise_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			bring_to_front()
			_on_panel_consume_input(event)


func _event_is_on_child_button() -> bool:
	var vp := get_viewport()
	if vp == null:
		return false
	var hov: Control = vp.gui_get_hovered_control()
	var walk: Node = hov
	while walk != null and walk != self:
		if walk is BaseButton:
			return true
		walk = walk.get_parent()
	return false


func _on_drag_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				# Close / action buttons live on the title bar — do not start a
				# drag or accept_event, or the button never sees the click.
				if _event_is_on_child_button():
					bring_to_front()
					return
				bring_to_front()
				_pin_top_left_anchors()
				_dragging = true
				user_placed = true
				_drag_offset = get_global_mouse_position() - global_position
				accept_event()
				var vp_p := get_viewport()
				if vp_p != null:
					vp_p.set_input_as_handled()
			else:
				_dragging = false
				accept_event()
	elif event is InputEventMouseMotion and _dragging:
		user_placed = true
		_pin_top_left_anchors()
		var next: Vector2 = get_global_mouse_position() - _drag_offset
		global_position = _clamp_drag_position(next)
		accept_event()
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()


func _clamp_drag_position(pos: Vector2) -> Vector2:
	## Keep the title bar (not the entire panel) inside the viewport so a
	## near-fullscreen Agents/Production panel can still move freely in X and Y.
	var vp := get_viewport()
	if vp == null:
		return pos
	var r := vp.get_visible_rect()
	var s := size
	if s.x < 8.0 or s.y < 8.0:
		s = custom_minimum_size
	var title_h := 40.0
	var min_visible := 80.0
	var min_x: float = r.position.x + 4.0 - maxf(s.x - min_visible, 0.0)
	var max_x: float = r.end.x - min_visible
	var min_y: float = r.position.y + 4.0
	var max_y: float = r.end.y - title_h
	if max_x < min_x:
		max_x = min_x
	if max_y < min_y:
		max_y = min_y
	return Vector2(clampf(pos.x, min_x, max_x), clampf(pos.y, min_y, max_y))


func _ensure_resize_grip() -> void:
	if _resize_grip != null and is_instance_valid(_resize_grip):
		_update_resize_grip_position()
		return
	_resize_grip = Control.new()
	_resize_grip.name = "ResizeGrip"
	_resize_grip.custom_minimum_size = Vector2(18, 18)
	_resize_grip.size = Vector2(18, 18)
	_resize_grip.mouse_filter = Control.MOUSE_FILTER_STOP
	_resize_grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	_resize_grip.tooltip_text = "Drag to resize"
	_resize_grip.z_index = 30
	var grip_label := Label.new()
	grip_label.text = "⤡"
	grip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	grip_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	grip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	grip_label.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_resize_grip.add_child(grip_label)
	_resize_grip.gui_input.connect(_on_resize_grip_input)
	add_child(_resize_grip)
	_update_resize_grip_position()
	if not resized.is_connected(_update_resize_grip_position):
		resized.connect(_update_resize_grip_position)


func _update_resize_grip_position() -> void:
	if _resize_grip == null or not is_instance_valid(_resize_grip):
		return
	_resize_grip.position = Vector2(size.x - 18.0, size.y - 18.0)


func _on_resize_grip_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				bring_to_front()
				_resizing = true
				user_placed = true
				_resize_start_mouse = get_global_mouse_position()
				_resize_start_size = size
				accept_event()
			else:
				_resizing = false
				accept_event()
	elif event is InputEventMouseMotion and _resizing:
		var delta := get_global_mouse_position() - _resize_start_mouse
		var next := _resize_start_size + delta
		var vp := get_viewport()
		var max_w := 1600.0
		var max_h := 900.0
		if vp != null:
			var r := vp.get_visible_rect()
			max_w = maxf(min_panel_size.x, r.size.x - global_position.x - 8.0)
			max_h = maxf(min_panel_size.y, r.size.y - global_position.y - 8.0)
		next.x = clampf(next.x, min_panel_size.x, max_w)
		next.y = clampf(next.y, min_panel_size.y, max_h)
		_apply_live_size(next)
		_update_resize_grip_position()
		accept_event()


func _apply_live_size(next: Vector2) -> void:
	## Keep top-left anchors so `size` is authoritative. Never lock
	## custom_minimum_size to the current size (that blocks shrink).
	## Do not reset anchors on every drag tick — that snaps size.y up to
	## get_combined_minimum_size() and the grip cannot shrink.
	if not is_zero_approx(anchor_left) or not is_zero_approx(anchor_top) \
			or not is_zero_approx(anchor_right) or not is_zero_approx(anchor_bottom):
		set_anchors_preset(Control.PRESET_TOP_LEFT, false)
		grow_horizontal = Control.GROW_DIRECTION_END
		grow_vertical = Control.GROW_DIRECTION_END
	custom_minimum_size = min_panel_size
	size = next


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_WINDOW_FOCUS_OUT or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_dragging = false
		_resizing = false
		MapViewInput.note_nav_focus_lost()
		var vp_f := get_viewport()
		if vp_f != null:
			vp_f.gui_release_focus()
	if what == NOTIFICATION_EXIT_TREE:
		var vp := get_viewport()
		if vp != null:
			MapViewInput.release_gui_focus(vp)


func _unhandled_input(event: InputEvent) -> void:
	# Esc closes the topmost focused overlay of this type when this panel is frontmost.
	if event is InputEventKey and event.pressed and not event.echo:
		var k := event as InputEventKey
		if k.keycode == KEY_ESCAPE:
			if _is_frontmost_draggable():
				var vp := get_viewport()
				if vp != null:
					MapViewInput.release_gui_focus(vp)
				queue_free()
				if vp != null:
					vp.set_input_as_handled()


func _is_frontmost_draggable() -> bool:
	var p := get_parent()
	if p == null:
		return true
	var best_z := z_index
	var best: Node = self
	for c in p.get_children():
		if c is DraggablePanel and is_instance_valid(c) and (c as Control).visible:
			var d := c as DraggablePanel
			if d.z_index >= best_z:
				best_z = d.z_index
				best = d
	return best == self
