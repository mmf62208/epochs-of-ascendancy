class_name ModConflictScreen
extends CanvasLayer

## Pick a winner for each same-field clash. Saves to user://mods/load_order.json.

const LAYER := 140
const PANEL_NAME := "ModConflictPanel"

var _previous_focus: Control = null
var _focus_tree: SceneTree = null
var _waiting_for_loading := false
var _guard_held := false


func _ready() -> void:
	var vp := get_viewport()
	if vp != null:
		_previous_focus = vp.gui_get_focus_owner()
	_focus_tree = get_tree()
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process_input(true)
	set_process_unhandled_input(true)
	set_process_unhandled_key_input(true)
	set_process(true)
	if _loading_screen_visible():
		# Keep the node so the request cannot be lost, but do not become a modal
		# until the loading overlay is gone.
		_waiting_for_loading = true
		visible = false
	# TopInfoBar._input always sees Space (set_input_as_handled does not
	# stop sibling _input). Join the overlay group it already respects so
	# Space/speed keys hold the clock while this modal is open.
	_build()
	refresh()
	if not _waiting_for_loading:
		_activate_modal()


func _process(_delta: float) -> void:
	var loading := _loading_screen_visible()
	if _waiting_for_loading:
		if not loading:
			_waiting_for_loading = false
			_activate_modal()
		return
	if visible and loading:
		_suspend_for_loading()


func _activate_modal() -> void:
	_waiting_for_loading = false
	visible = true
	if not is_in_group("away_overlay"):
		add_to_group("away_overlay")
	if not _guard_held:
		ModModalInputGuard.acquire(self)
		_guard_held = true
	call_deferred("_take_focus")


func _suspend_for_loading() -> void:
	_waiting_for_loading = true
	visible = false
	if is_in_group("away_overlay"):
		remove_from_group("away_overlay")
	if _guard_held:
		ModModalInputGuard.release(self)
		_guard_held = false


func _loading_screen_visible() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	for node in tree.get_nodes_in_group("loading_screen"):
		if node is CanvasLayer and (node as CanvasLayer).visible:
			return true
		if node is CanvasItem and (node as CanvasItem).visible:
			return true
	return false


func present() -> void:
	if _loading_screen_visible():
		_suspend_for_loading()
		return
	_activate_modal()
	if get_parent() != null:
		get_parent().move_child(self, -1)
	refresh()
	call_deferred("_take_focus")


func _exit_tree() -> void:
	if _guard_held:
		ModModalInputGuard.release(self)
		_guard_held = false


func _take_focus() -> void:
	if not visible or is_queued_for_deletion() or not is_inside_tree():
		return
	var ctl := _first_focusable()
	if ctl != null and is_instance_valid(ctl):
		ctl.grab_focus()


func _first_focusable() -> Control:
	var list := find_child("ConflictList", true, false)
	if list != null:
		var btn := _first_button_under(list)
		if btn != null:
			return btn
	return find_child("Close", true, false) as Control


func _first_button_under(n: Node) -> Button:
	if n is Button:
		return n as Button
	for child in n.get_children():
		var found := _first_button_under(child)
		if found != null:
			return found
	return null


func _is_escape(event: InputEvent) -> bool:
	if event == null:
		return false
	if event.is_action_pressed("ui_cancel"):
		return true
	if event is InputEventKey:
		var key := event as InputEventKey
		return key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE)
	return false


func _is_focus_nav(event: InputEvent) -> bool:
	if event == null:
		return false
	if event.is_action("ui_focus_next") or event.is_action("ui_focus_prev"):
		return true
	if event.is_action("ui_up") or event.is_action("ui_down") or event.is_action("ui_left") or event.is_action("ui_right"):
		return true
	return false


func _is_pointer_event(event: InputEvent) -> bool:
	return event is InputEventMouse or event is InputEventScreenTouch or event is InputEventScreenDrag


func _mark_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _input(event: InputEvent) -> void:
	if not visible or is_queued_for_deletion():
		return
	ModModalInputGuard.reassert()
	if _is_escape(event):
		_mark_handled()
		close_screen()
		return
	# Let the focused control inside this screen handle Enter and Space.
	if _is_focus_nav(event) or _is_pointer_event(event) or _is_accept_for_own_control(event):
		return
	_mark_handled()


func _is_accept_for_own_control(event: InputEvent) -> bool:
	var accept := event.is_action("ui_accept")
	if event is InputEventKey:
		var key := event as InputEventKey
		accept = accept or key.keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] or key.physical_keycode in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE]
	if not accept:
		return false
	var vp := get_viewport()
	var owner: Control = vp.gui_get_focus_owner() if vp != null else null
	return owner != null and is_ancestor_of(owner)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or is_queued_for_deletion():
		return
	if _is_escape(event):
		_mark_handled()
		close_screen()
		return
	if _is_focus_nav(event) or _is_pointer_event(event):
		return
	_mark_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	_unhandled_input(event)


func _build() -> void:
	if get_node_or_null(PANEL_NAME) != null:
		return
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.02, 0.02, 0.06, 0.55)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var panel := PanelContainer.new()
	panel.name = PANEL_NAME
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -340.0
	panel.offset_top = -240.0
	panel.offset_right = 340.0
	panel.offset_bottom = 240.0
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel(panel)
	add_child(panel)

	var margin := MarginContainer.new()
	margin.name = "FramePad"
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	# 9-slice corner ornaments are ~48px; keep the title inside the art.
	margin.add_theme_constant_override("margin_left", 48)
	margin.add_theme_constant_override("margin_right", 48)
	margin.add_theme_constant_override("margin_top", 48)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.name = "Body"
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var title := Label.new()
	title.name = "Title"
	title.text = "Mod conflicts"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_column_header(title)
	col.add_child(title)

	var blurb := Label.new()
	blurb.name = "Blurb"
	blurb.text = "Same field, different values. Top of the list wins unless you pick another. Your pick is saved."
	blurb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		blurb.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		RetrowaveTheme.style_row_label(blurb)
	col.add_child(blurb)

	var scroll := ScrollContainer.new()
	scroll.name = "ConflictScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	var list := VBoxContainer.new()
	list.name = "ConflictList"
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 10)
	scroll.add_child(list)

	var close := Button.new()
	close.name = "Close"
	close.text = "Close"
	close.focus_mode = Control.FOCUS_ALL
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(close)
	col.add_child(close)
	close.pressed.connect(close_screen)


func refresh() -> void:
	_build()
	var list := get_node_or_null("ModConflictPanel/MarginContainer/Body/ConflictScroll/ConflictList") as VBoxContainer
	if list == null:
		var body := find_child("ConflictList", true, false) as VBoxContainer
		list = body
	if list == null:
		return
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var rows: Array = ModManager.get_conflicts()
	if rows.is_empty():
		var empty := Label.new()
		empty.text = "No conflicts. Distinct fields from several mods already merge."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_row_label(empty)
		list.add_child(empty)
		call_deferred("_take_focus")
		return
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		list.add_child(_row_for(row as Dictionary))
	call_deferred("_take_focus")


func _row_for(rec: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var label := Label.new()
	var winner := str(rec.get("winner", ""))
	var key := str(rec.get("key", ""))
	var player := ModUiCopy.player_label_from_key(key)
	if player.is_empty():
		player = str(rec.get("label", key))
	var suffix := "using: %s" % winner if key.begins_with("res://data/technology/research_rules.json||early.extra_cost_by_year.") else "now: %s" % winner
	label.text = "%s  ·  %s" % [player, suffix]
	label.tooltip_text = key
	label.mouse_filter = Control.MOUSE_FILTER_STOP
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_row_label(label)
	box.add_child(label)
	var mods: PackedStringArray = rec.get("mods", PackedStringArray())
	var values: Dictionary = rec.get("values", {})
	var picks := HBoxContainer.new()
	picks.add_theme_constant_override("separation", 6)
	box.add_child(picks)
	for mod_id in mods:
		var btn := Button.new()
		var summary := str(values.get(mod_id, ""))
		summary = ModUiCopy.conflict_value_label(key, summary)
		if summary.length() > 24:
			summary = summary.substr(0, 21) + "..."
		btn.text = "%s  %s" % [mod_id, summary]
		btn.focus_mode = Control.FOCUS_ALL
		if typeof(RetrowaveTheme) != TYPE_NIL:
			if mod_id == winner:
				RetrowaveTheme.style_primary_button(btn)
			else:
				RetrowaveTheme.style_secondary_button(btn)
		var captured_key := key
		var captured_id := str(mod_id)
		btn.pressed.connect(func() -> void:
			ModManager.set_conflict_choice(captured_key, captured_id)
			refresh()
		)
		picks.add_child(btn)
	return box


func close_screen() -> void:
	if is_queued_for_deletion():
		return
	name = "ModConflictScreen_dying"
	visible = false
	if is_in_group("away_overlay"):
		remove_from_group("away_overlay")
	var parent := get_parent()
	if parent != null:
		parent.remove_child(self)
	_restore_focus_after_close()
	queue_free()


func _restore_focus_after_close() -> void:
	if is_instance_valid(_previous_focus) and not _previous_focus.is_queued_for_deletion() and _previous_focus.is_inside_tree():
		_previous_focus.grab_focus()
		return
	var tree := _focus_tree
	if tree != null and tree.root != null:
		var begin := tree.root.find_child("LivingTitleBegin", true, false) as Control
		if begin != null and is_instance_valid(begin) and begin.is_inside_tree():
			begin.grab_focus()
