# scripts/ui/ProvinceInfoScrollGuard.gd
## InfoPanel (including the native VScrollBar) must never leak mouse to map
## pan / camera / hover. MapRenderer._input still sees clicks unless we
## disable it for the gesture and mark GUI-handled on the bar.
class_name ProvinceInfoScrollGuard
extends Control

const GUTTER_PX := 36.0
const OUTSIDE_PX := 14.0
const BOTTOM_PAD_PX := 40.0
const BOTTOM_PAD_NAME := "ProvinceInfoBottomPad"
const BAR_GROW_PX := 10.0

var _panel: Control
var _scroll: ScrollContainer
var _dragging: bool = false
var _bar: VScrollBar = null
var _map_input_held_off: bool = false
var _saved_map_input: bool = true
var _saved_map_unhandled: bool = true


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
		_panel.mouse_filter = Control.MOUSE_FILTER_STOP
		_scroll = _panel.get_node_or_null("InfoScroll") as ScrollContainer
		if _scroll != null:
			_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
			_bar = _scroll.get_v_scroll_bar()
			if _bar != null:
				_bar.mouse_filter = Control.MOUSE_FILTER_STOP
				if not _bar.gui_input.is_connected(_on_bar_gui):
					_bar.gui_input.connect(_on_bar_gui)
	_layout_gutter()
	_ensure_bottom_pad()


func consumes_screen_point(pos: Vector2) -> bool:
	if _dragging:
		return true
	return _point_on_panel_or_bar(pos)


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
		if get_parent() != found and get_parent() != found.get_parent():
			var old := get_parent()
			if old != null:
				old.remove_child(self)
			var host: Node = found.get_parent()
			if host != null:
				host.add_child(self)
			else:
				(found as Control).add_child(self)
		bind_panel(found as Control)


func _process(_delta: float) -> void:
	if _panel == null or not is_instance_valid(_panel):
		_bind()
		return
	_layout_gutter()
	_ensure_bottom_pad()
	if _dragging and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_dragging = false
		_restore_map_input()
		_layout_gutter()


func _layout_gutter() -> void:
	if _panel == null or not is_instance_valid(_panel):
		visible = false
		return
	visible = _panel.visible
	if not visible:
		if _dragging:
			_dragging = false
			_restore_map_input()
		return
	anchor_left = 0.0
	anchor_top = 0.0
	anchor_right = 0.0
	anchor_bottom = 0.0
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _dragging:
		# Keep hover + pan eaten if the thumb drag leaves the bar.
		var parent_c := get_parent() as Control
		if parent_c != null:
			position = Vector2.ZERO
			size = parent_c.size
		else:
			var vp := get_viewport()
			if vp != null:
				position = Vector2.ZERO
				size = vp.get_visible_rect().size
		return
	var bar_rect := _bar_global_rect()
	var panel_rect := _panel.get_global_rect()
	var cover := panel_rect
	if bar_rect.size.x > 1.0:
		cover = cover.merge(bar_rect.grow(BAR_GROW_PX))
	else:
		cover = Rect2(
			Vector2(panel_rect.end.x - GUTTER_PX, panel_rect.position.y + 28.0),
			Vector2(GUTTER_PX + OUTSIDE_PX, maxf(panel_rect.size.y - 36.0, 40.0))
		)
	var parent_ctrl := get_parent() as Control
	var origin := Vector2.ZERO
	if parent_ctrl != null:
		origin = parent_ctrl.get_global_rect().position
	position = cover.position - origin
	size = Vector2(maxf(cover.size.x, GUTTER_PX + OUTSIDE_PX), maxf(cover.size.y, 40.0))
	# Keep the idle overlay on the scrollbar strip, not the whole inspector
	# (construction buttons must still receive GUI presses).
	if bar_rect.size.x > 1.0:
		var strip := bar_rect.grow(BAR_GROW_PX)
		strip.size.x = maxf(strip.size.x, GUTTER_PX + OUTSIDE_PX)
		position = strip.position - origin
		size = strip.size
	else:
		position = Vector2(cover.end.x - origin.x - GUTTER_PX, cover.position.y - origin.y + 28.0)
		size = Vector2(GUTTER_PX + OUTSIDE_PX, maxf(cover.size.y - 36.0, 40.0))


func _ensure_bottom_pad() -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	var margin := _panel.get_node_or_null("InfoScroll/InfoContentMargin") as MarginContainer
	if margin != null:
		margin.add_theme_constant_override("margin_bottom", 28)
	var content := _panel.get_node_or_null("InfoScroll/InfoContentMargin/InfoContent") as VBoxContainer
	if content == null:
		content = _panel.get_node_or_null("InfoScroll/InfoContent") as VBoxContainer
	if content == null:
		return
	var pad := content.get_node_or_null(BOTTOM_PAD_NAME) as Control
	if pad == null:
		pad = Control.new()
		pad.name = BOTTOM_PAD_NAME
		pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
		content.add_child(pad)
	pad.custom_minimum_size = Vector2(0, BOTTOM_PAD_PX)
	pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var last := content.get_child_count() - 1
	if last >= 0 and content.get_child(last) != pad:
		content.move_child(pad, last)


func _gui_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			_arm_map_swallow()
			if mb.pressed:
				_hold_map_input()
			else:
				_restore_map_input()
			_apply_scroll_from_point(mb.position.y)
			_mark_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_wheel(mb)
			_mark_handled()
	elif event is InputEventMouseMotion and _dragging:
		_apply_scroll_from_point((event as InputEventMouseMotion).position.y)
		_mark_handled()


func _on_bar_gui(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_dragging = mb.pressed
			_arm_map_swallow()
			if mb.pressed:
				_hold_map_input()
			else:
				_restore_map_input()
			_mark_handled()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_wheel(mb)
			_mark_handled()
	elif event is InputEventMouseMotion:
		if _dragging or _point_on_panel_or_bar((event as InputEventMouseMotion).position):
			_arm_map_swallow()
			_mark_handled()


func _input(event: InputEvent) -> void:
	if not (event is InputEventMouse):
		return
	var mouse := event as InputEventMouse
	var ours := _dragging or _event_is_ours(mouse)
	if not ours:
		if event is InputEventMouseButton and not (event as InputEventMouseButton).pressed and _dragging:
			ours = true
		else:
			if _map_input_held_off and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
				_restore_map_input()
			return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_wheel(mb)
			_arm_map_swallow()
			_mark_handled()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		var on_bar := _dragging or _point_on_bar(mb.position)
		if mb.pressed:
			_hold_map_input()
			_arm_map_swallow()
			if on_bar:
				_dragging = true
				_apply_scroll_from_point(_local_y_from_screen(mb.position))
				_mark_handled()
			else:
				# Body press: MapRenderer stays deaf for this gesture so a drag
				# on the list cannot pan Italy→Norway. GUI still sees the event
				# unless we marked handled — redispatch construction buttons.
				_dragging = false
				_mark_handled()
				_redispatch_gui(mb)
		else:
			if _dragging or on_bar:
				_dragging = false
				_arm_map_swallow()
				_mark_handled()
			_restore_map_input()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if _dragging or _point_on_bar(mm.position) or Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			if _dragging:
				_apply_scroll_from_point(_local_y_from_screen(mm.position))
			_arm_map_swallow()
			_mark_handled()
		else:
			_arm_map_swallow()
			_mark_handled()


func _event_is_ours(mouse: InputEventMouse) -> bool:
	if _modal_blocks_inspector():
		return false
	if not _point_on_panel_or_bar(mouse.position):
		return false
	var vp := get_viewport()
	if vp == null:
		return true
	var hov: Control = vp.gui_get_hovered_control()
	if hov == null:
		return true
	if hov == self or _control_under_panel(hov):
		return true
	# A Command Center / confirm / other HUD control is on top of InfoPanel.
	return false


func _modal_blocks_inspector() -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	if MapHoverModalGuard.any_modal_open(tree):
		MapHoverModalGuard.hide_in_tree(tree)
		return true
	var mm := tree.root.find_child("MainMenu", true, false)
	if mm is CanvasItem and (mm as CanvasItem).is_visible_in_tree():
		return true
	if mm is CanvasLayer and (mm as CanvasLayer).visible:
		return true
	return false


func _point_on_panel_or_bar(pos: Vector2) -> bool:
	if not visible:
		return false
	if _panel != null and is_instance_valid(_panel) and _panel.visible:
		if _panel.get_global_rect().has_point(pos):
			return true
	if _point_on_bar(pos):
		return true
	if get_global_rect().has_point(pos):
		return true
	return false


func _point_on_bar(pos: Vector2) -> bool:
	var bar := _bar_global_rect().grow(BAR_GROW_PX)
	if bar.size.x > 1.0 and bar.has_point(pos):
		return true
	if get_global_rect().has_point(pos):
		return true
	return false


func _bar_global_rect() -> Rect2:
	if _scroll != null and is_instance_valid(_scroll):
		_bar = _scroll.get_v_scroll_bar()
	if _bar != null and is_instance_valid(_bar) and _bar.is_visible_in_tree():
		var r := _bar.get_global_rect()
		if r.size.x > 1.0 and r.size.y > 1.0:
			return r
	if _scroll != null and is_instance_valid(_scroll):
		var sr := _scroll.get_global_rect()
		return Rect2(Vector2(sr.end.x - 16.0, sr.position.y), Vector2(16.0 + OUTSIDE_PX, sr.size.y))
	return Rect2()


func _local_y_from_screen(screen: Vector2) -> float:
	return screen.y - get_global_rect().position.y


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


func _mark_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _control_under_panel(n: Node) -> bool:
	while n != null:
		if n == _panel or n == self:
			return true
		n = n.get_parent()
	return false


func _redispatch_gui(event: InputEvent) -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var hov: Control = vp.gui_get_hovered_control()
	if hov == null or hov == self:
		return
	if not _control_under_panel(hov):
		return
	hov.gui_input.emit(event)
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or not (hov is BaseButton):
		return
	var btn := hov as BaseButton
	if btn.disabled:
		return
	if btn.action_mode == BaseButton.ACTION_MODE_BUTTON_PRESS:
		btn.emit_signal("pressed")


func _hold_map_input() -> void:
	var mr := _map_renderer()
	if mr == null:
		return
	if not _map_input_held_off:
		_saved_map_input = mr.is_processing_input()
		_saved_map_unhandled = mr.is_processing_unhandled_input()
		_map_input_held_off = true
	mr.set_process_input(false)
	mr.set_process_unhandled_input(false)
	if mr.has_method("_end_left_button_down"):
		mr.call("_end_left_button_down")
	if "_left_pan_armed" in mr:
		mr.set("_left_pan_armed", false)
	if "_left_pan_active" in mr:
		mr.set("_left_pan_active", false)
	if "_left_btn_down" in mr:
		mr.set("_left_btn_down", false)
	if "_is_middle_dragging" in mr:
		mr.set("_is_middle_dragging", false)


func _restore_map_input() -> void:
	if not _map_input_held_off:
		return
	_map_input_held_off = false
	var mr := _map_renderer()
	if mr == null:
		return
	mr.set_process_input(_saved_map_input)
	mr.set_process_unhandled_input(_saved_map_unhandled)


func _map_renderer() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null:
		mr = tree.root.find_child("MapRenderer", true, false)
	return mr


func _arm_map_swallow() -> void:
	CloseReleaseSwallow.arm_from(self)
	var mr := _map_renderer()
	if mr != null and mr.has_method("arm_ui_close_release_swallow"):
		mr.call("arm_ui_close_release_swallow", true)
	if mr != null and mr.has_method("arm_chrome_hold_swallow"):
		mr.call("arm_chrome_hold_swallow")
	if mr != null and hover_tooltip_node(mr) != null:
		var tip: Node = hover_tooltip_node(mr)
		if tip.has_method("hide_tooltip"):
			tip.call("hide_tooltip")
		elif tip is CanvasItem:
			(tip as CanvasItem).visible = false


func hover_tooltip_node(mr: Node) -> Node:
	if mr == null:
		return null
	if "hover_tooltip" in mr:
		var t: Variant = mr.get("hover_tooltip")
		if t is Node:
			return t as Node
	return mr.get_node_or_null("ProvinceHoverTooltip")
