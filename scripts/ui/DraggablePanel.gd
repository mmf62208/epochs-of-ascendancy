# scripts/ui/DraggablePanel.gd
class_name DraggablePanel
extends Control

## Drag a panel by its root or by an optional handle (e.g. title bar).
## Clicking any part of the panel raises it above other open screens.

@export var drag_handle: Control = null
@export var panel_resizable: bool = true
@export var min_panel_size: Vector2 = Vector2(360, 320)
const RESIZE_GRIP_PX := 16.0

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
	_pass_title_bar_chrome(handle)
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
	set_process_input(true)
	set_process_unhandled_input(true)
	if panel_resizable:
		_ensure_resize_grip()


func _pass_title_bar_chrome(handle: Control) -> void:
	## Labels / HBoxes / margins on the title bar default to STOP and eat
	## gui_input before the handle. PASS lets the handle start a drag; buttons
	## stay STOP so Close still clicks.
	if handle == null:
		return
	for child in handle.get_children():
		if not (child is Control):
			continue
		var c := child as Control
		if c is BaseButton:
			c.mouse_filter = Control.MOUSE_FILTER_STOP
			continue
		c.mouse_filter = Control.MOUSE_FILTER_PASS
		_pass_title_bar_chrome(c)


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
		PanelScroll.harden(sc)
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
	var pos := get_global_mouse_position()
	if _button_at(self, pos):
		return true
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


func _button_at(n: Node, pos: Vector2) -> bool:
	if n == null:
		return false
	if n is BaseButton:
		var b := n as BaseButton
		if b.is_visible_in_tree() and b.get_global_rect().has_point(pos):
			return true
	for child in n.get_children():
		if _button_at(child, pos):
			return true
	return false


func _title_bar_rect() -> Rect2:
	var handle := drag_handle if drag_handle != null else self
	if handle == null or not is_instance_valid(handle):
		return get_global_rect()
	var r: Rect2 = handle.get_global_rect()
	if r.size.x < 8.0 or r.size.y < 8.0:
		r = Rect2(global_position, Vector2(maxf(size.x, 80.0), 40.0))
	return r


func _point_on_title_bar(screen_pos: Vector2) -> bool:
	return _title_bar_rect().has_point(screen_pos)


func _mark_input_handled() -> void:
	accept_event()
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _mouse_event_pos(event: InputEventMouse) -> Vector2:
	## `_input` / `push_input` populate global_position in viewport space.
	## gui_input `position` is local to the handle — prefer global_position.
	var gp := event.global_position
	if gp != Vector2.ZERO:
		return gp
	if event.position != Vector2.ZERO:
		return event.position
	return get_global_mouse_position()


func _begin_title_drag(at: Vector2) -> void:
	bring_to_front()
	_pin_top_left_anchors()
	_dragging = true
	user_placed = true
	_drag_offset = at - global_position


func _apply_title_drag(at: Vector2) -> void:
	user_placed = true
	_pin_top_left_anchors()
	global_position = _clamp_drag_position(at - _drag_offset)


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
				_begin_title_drag(_mouse_event_pos(mb))
				_mark_input_handled()
			else:
				if _dragging:
					_dragging = false
					_mark_input_handled()
	elif event is InputEventMouseMotion and _dragging:
		_apply_title_drag(_mouse_event_pos(event as InputEventMouse))
		_mark_input_handled()


func _input(event: InputEvent) -> void:
	## Title-bar Labels used to eat gui_input. `_input` starts a drag when the
	## press is in the title rect (not Close) and keeps receiving motion after
	## the cursor leaves the 40px bar — required for live 2D mouse drag.
	## Resize uses the same `_input` path: grip `gui_input` stops as soon as
	## the cursor leaves the 16px corner, so live shrink/grow never happened.
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if visible and is_visible_in_tree():
				var at_w := _mouse_event_pos(mb)
				if get_global_rect().has_point(at_w):
					var sc := PanelScroll.scroll_under_point(self, at_w)
					if sc != null:
						PanelScroll.apply_wheel(sc, mb.button_index == MOUSE_BUTTON_WHEEL_UP)
					_mark_input_handled()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var at := _mouse_event_pos(mb)
		if mb.pressed:
			if not visible or not is_visible_in_tree():
				return
			if _button_at(self, at):
				return
			if _point_on_resize_grip(at):
				_begin_resize(at)
				_mark_input_handled()
				return
			if not _point_on_title_bar(at):
				return
			_begin_title_drag(at)
			_mark_input_handled()
		elif _resizing:
			_resizing = false
			_mark_input_handled()
		elif _dragging:
			_dragging = false
			_mark_input_handled()
	elif event is InputEventMouseMotion:
		if _resizing:
			_apply_resize(_mouse_event_pos(event as InputEventMouse))
			_mark_input_handled()
		elif _dragging:
			_apply_title_drag(_mouse_event_pos(event as InputEventMouse))
			_mark_input_handled()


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
		_raise_resize_grip()
		return
	_resize_grip = Control.new()
	_resize_grip.name = "ResizeGrip"
	_resize_grip.custom_minimum_size = Vector2(RESIZE_GRIP_PX, RESIZE_GRIP_PX)
	_resize_grip.size = Vector2(RESIZE_GRIP_PX, RESIZE_GRIP_PX)
	_resize_grip.mouse_filter = Control.MOUSE_FILTER_STOP
	_resize_grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	_resize_grip.tooltip_text = "Drag to resize"
	_resize_grip.z_index = 40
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
	_raise_resize_grip()
	if not resized.is_connected(_update_resize_grip_position):
		resized.connect(_update_resize_grip_position)


func _raise_resize_grip() -> void:
	if _resize_grip == null or not is_instance_valid(_resize_grip):
		return
	_resize_grip.z_index = 40
	_resize_grip.mouse_filter = Control.MOUSE_FILTER_STOP
	move_child(_resize_grip, get_child_count() - 1)
	_update_resize_grip_position()


func _point_on_resize_grip(screen_pos: Vector2) -> bool:
	if not panel_resizable:
		return false
	if _resize_grip == null or not is_instance_valid(_resize_grip) or not _resize_grip.visible:
		return false
	return _resize_grip.get_global_rect().grow(6.0).has_point(screen_pos)


func _begin_resize(at: Vector2) -> void:
	bring_to_front()
	_pin_top_left_anchors()
	_raise_resize_grip()
	_resizing = true
	user_placed = true
	_resize_start_mouse = at
	_resize_start_size = size


func _apply_resize(at: Vector2) -> void:
	user_placed = true
	var delta := at - _resize_start_mouse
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


func _update_resize_grip_position() -> void:
	if _resize_grip == null or not is_instance_valid(_resize_grip):
		return
	var gw := clampf(RESIZE_GRIP_PX, 8.0, maxf(8.0, minf(size.x, size.y)))
	_resize_grip.custom_minimum_size = Vector2(gw, gw)
	_resize_grip.size = Vector2(gw, gw)
	_resize_grip.position = Vector2(maxf(0.0, size.x - gw), maxf(0.0, size.y - gw))


func _on_resize_grip_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			if mb.pressed:
				_begin_resize(_mouse_event_pos(mb))
				accept_event()
			else:
				_resizing = false
				accept_event()
	elif event is InputEventMouseMotion and _resizing:
		_apply_resize(_mouse_event_pos(event as InputEventMouse))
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
