class_name ModsPostLoadNotice
extends CanvasLayer

## Modal summary after the loading screen finishes. Names skipped mods and
## skipped load-order rows with reasons, plus how many conflicts to review.
## Full-rect STOP backdrop so title Begin cannot click through.

const LAYER := 135
const MAX_SKIP_LINES := 6
const FRAME_INSET := 48
const TOP_BAR_CLEAR := 72.0

var _waiting_for_loading := false
var _guard_held := false
const PANEL_NAME := "Panel"


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process_input(true)
	set_process_unhandled_input(true)
	set_process_unhandled_key_input(true)
	set_process(true)
	if _loading_screen_visible():
		_waiting_for_loading = true
		visible = false
	if not ModManager.post_load_should_notify():
		queue_free()
		return
	_build()
	refresh()
	if not _waiting_for_loading:
		_activate_notice()
	call_deferred("_layout_panel")


func _exit_tree() -> void:
	if is_in_group("away_overlay"):
		remove_from_group("away_overlay")
	if _guard_held:
		ModModalInputGuard.release(self)
		_guard_held = false


func _process(_delta: float) -> void:
	var loading := _loading_screen_visible()
	if _waiting_for_loading:
		if not loading:
			_waiting_for_loading = false
			_activate_notice()
		return
	if visible and loading:
		_waiting_for_loading = true
		visible = false
		if is_in_group("away_overlay"):
			remove_from_group("away_overlay")
		if _guard_held:
			ModModalInputGuard.release(self)
			_guard_held = false


func _activate_notice() -> void:
	visible = true
	if not is_in_group("away_overlay"):
		add_to_group("away_overlay")
	if not _guard_held:
		ModModalInputGuard.acquire(self)
		_guard_held = true
	call_deferred("_take_focus")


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


func _build() -> void:
	if get_node_or_null("Dim") != null:
		return
	var dim := ColorRect.new()
	dim.name = "Dim"
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.color = Color(0.02, 0.02, 0.06, 0.55)
	dim.gui_input.connect(_on_absorb_gui)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.name = PANEL_NAME
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 0.0
	panel.anchor_bottom = 0.0
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel(panel)
	add_child(panel)

	var margin := MarginContainer.new()
	margin.name = "FramePad"
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	# 9-slice corner ornaments are ~48px; pad titles inside the art.
	margin.add_theme_constant_override("margin_left", FRAME_INSET)
	margin.add_theme_constant_override("margin_right", FRAME_INSET)
	margin.add_theme_constant_override("margin_top", FRAME_INSET)
	margin.add_theme_constant_override("margin_bottom", 20)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.name = "Body"
	col.mouse_filter = Control.MOUSE_FILTER_PASS
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var title := Label.new()
	title.name = "Title"
	title.text = "Mods"
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_column_header(title)
	col.add_child(title)

	var scroll := ScrollContainer.new()
	scroll.name = "SummaryScroll"
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)

	var body := Label.new()
	body.name = "Summary"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.mouse_filter = Control.MOUSE_FILTER_STOP
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_row_label(body)

	# ScrollContainer lays out only its first child, so the summary and the
	# per-mod skipped rows share one VBox.
	var scroll_body := VBoxContainer.new()
	scroll_body.name = "SummaryList"
	scroll_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll_body.mouse_filter = Control.MOUSE_FILTER_PASS
	scroll_body.add_theme_constant_override("separation", 4)
	scroll.add_child(scroll_body)
	scroll_body.add_child(body)

	var skipped_rows := VBoxContainer.new()
	skipped_rows.name = "SkippedRows"
	skipped_rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	skipped_rows.mouse_filter = Control.MOUSE_FILTER_PASS
	skipped_rows.add_theme_constant_override("separation", 4)
	scroll_body.add_child(skipped_rows)

	var row := HBoxContainer.new()
	row.name = "Buttons"
	row.mouse_filter = Control.MOUSE_FILTER_STOP
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)

	var review := Button.new()
	review.name = "ReviewConflicts"
	review.text = "Review conflicts"
	review.focus_mode = Control.FOCUS_ALL
	review.mouse_filter = Control.MOUSE_FILTER_STOP
	review.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_primary_button(review)
	row.add_child(review)
	review.gui_input.connect(_on_button_gui)
	review.pressed.connect(_on_review_pressed)

	var ok := Button.new()
	ok.name = "Dismiss"
	ok.text = "OK"
	ok.focus_mode = Control.FOCUS_ALL
	ok.mouse_filter = Control.MOUSE_FILTER_STOP
	ok.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(ok)
	row.add_child(ok)
	ok.gui_input.connect(_on_button_gui)
	ok.pressed.connect(dismiss)

	_layout_panel()


func _layout_panel() -> void:
	var panel := get_node_or_null(PANEL_NAME) as Control
	if panel == null:
		return
	var vp := get_viewport()
	var size := Vector2(1280, 800)
	if vp != null:
		size = vp.get_visible_rect().size
	var max_w := minf(640.0, maxf(360.0, size.x * 0.70))
	var max_h := minf(320.0, maxf(160.0, size.y * 0.42))
	var top := TOP_BAR_CLEAR
	if size.y < 520.0:
		top = 48.0
	panel.offset_left = -max_w * 0.5
	panel.offset_right = max_w * 0.5
	panel.offset_top = top
	panel.offset_bottom = top + max_h
	var scroll := find_child("SummaryScroll", true, false) as ScrollContainer
	if scroll != null:
		scroll.custom_minimum_size = Vector2(0, maxf(72.0, max_h - 140.0))


func refresh() -> void:
	_build()
	_layout_panel()
	var summary := find_child("Summary", true, false) as Label
	if summary != null:
		summary.text = _summary_text()
	_populate_skipped_rows()
	var review := find_child("ReviewConflicts", true, false) as Button
	if review != null:
		var n := ModManager.get_conflicts().size()
		review.visible = n > 0
		if n > 0:
			review.text = "Review conflicts (%d)" % n
		else:
			review.text = "Review conflicts"


func _summary_text() -> String:
	var lines: PackedStringArray = PackedStringArray()
	var skipped: Dictionary = ModManager.skipped_mods()
	var nskip := skipped.size()
	if nskip > 0:
		var ids := PackedStringArray()
		for mod_id in skipped.keys():
			ids.append(str(mod_id))
		lines.append("Skipped %d broken mod%s: %s" % [nskip, "s" if nskip != 1 else "", ", ".join(ids)])
	var issues: Array = ModManager.load_order_issues()
	if not issues.is_empty():
		lines.append("Skipped %d load-order row%s:" % [issues.size(), "s" if issues.size() != 1 else ""])
		var shown_i := 0
		for issue in issues:
			if shown_i >= MAX_SKIP_LINES:
				lines.append("...and %d more." % (issues.size() - shown_i))
				break
			if typeof(issue) != TYPE_DICTIONARY:
				continue
			var rec: Dictionary = issue
			lines.append("• %s" % ModUiCopy.load_order_issue_line(int(rec.get("index", -1)), str(rec.get("reason", ""))))
			shown_i += 1
	var nconf := ModManager.get_conflicts().size()
	if nconf > 0:
		lines.append("%d conflict%s. Top of the list wins until you pick." % [nconf, "s" if nconf != 1 else ""])
	var mismatch := ModManager.save_mismatch_warning()
	if not mismatch.is_empty():
		lines.append(mismatch)
	if lines.is_empty():
		return "Mods loaded."
	return "\n".join(lines)


func _populate_skipped_rows() -> void:
	var rows := find_child("SkippedRows", true, false) as VBoxContainer
	if rows == null:
		return
	for child in rows.get_children():
		rows.remove_child(child)
		child.queue_free()
	var skipped: Dictionary = ModManager.skipped_mods()
	var shown := 0
	for mod_id in skipped.keys():
		if shown >= MAX_SKIP_LINES:
			var more := Label.new()
			more.text = "...and %d more." % (skipped.size() - shown)
			rows.add_child(more)
			break
		var raw := str(skipped[mod_id])
		var label := Label.new()
		label.text = "• %s — %s" % [str(mod_id), ModUiCopy.readable_skip_reason(raw)]
		label.tooltip_text = raw
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.mouse_filter = Control.MOUSE_FILTER_STOP
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_row_label(label)
		rows.add_child(label)
		shown += 1


func _take_focus() -> void:
	if not visible or is_queued_for_deletion() or not is_inside_tree():
		return
	if _conflict_screen_open():
		return
	var ok := find_child("Dismiss", true, false) as Button
	if ok != null:
		ok.grab_focus()


func _conflict_screen_open() -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var existing := tree.root.get_node_or_null("ModConflictScreen")
	return existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion()


func _on_review_pressed() -> void:
	_mark_handled()
	_open_conflict_screen()
	dismiss()


func _open_conflict_screen() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var existing := tree.root.get_node_or_null("ModConflictScreen")
	if existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion():
		if existing.has_method("present"):
			existing.call("present")
		return
	var scr: GDScript = load("res://scripts/ui/ModConflictScreen.gd") as GDScript
	if scr == null:
		return
	var node: Node = scr.new()
	node.name = "ModConflictScreen"
	tree.root.add_child(node)


func _on_button_gui(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed:
			_mark_handled()
	elif event is InputEventScreenTouch:
		var st := event as InputEventScreenTouch
		if st.pressed:
			_mark_handled()


func _on_absorb_gui(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventScreenTouch:
		_mark_handled()


func _is_escape(event: InputEvent) -> bool:
	if event == null:
		return false
	if event.is_action_pressed("ui_cancel"):
		return true
	if event is InputEventKey:
		var key := event as InputEventKey
		return key.pressed and not key.echo and (key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE)
	return false


func _is_notice_activate_key(event: InputEvent) -> bool:
	if event == null:
		return false
	if event.is_action_pressed("ui_accept"):
		return true
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return false
		if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
			return false
		return (
			key.keycode == KEY_ENTER
			or key.keycode == KEY_KP_ENTER
			or key.keycode == KEY_SPACE
			or key.physical_keycode == KEY_ENTER
			or key.physical_keycode == KEY_KP_ENTER
			or key.physical_keycode == KEY_SPACE
		)
	return false


func _is_begin_key(event: InputEvent) -> bool:
	if event == null:
		return false
	if event is InputEventAction:
		var act := event as InputEventAction
		return bool(act.pressed) and str(act.action) == "eoa_living_begin"
	if event is InputEventKey:
		var key := event as InputEventKey
		if not key.pressed or key.echo:
			return false
		if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
			return false
		return (
			key.keycode == KEY_ENTER
			or key.keycode == KEY_KP_ENTER
			or key.keycode == KEY_SPACE
			or key.keycode == KEY_B
			or key.physical_keycode == KEY_ENTER
			or key.physical_keycode == KEY_KP_ENTER
			or key.physical_keycode == KEY_SPACE
			or key.physical_keycode == KEY_B
		)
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
		dismiss()
		return
	# Pointer stays unhandled here so notice buttons receive GUI clicks.
	if _is_pointer_event(event):
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			var point := (event as InputEventMouseButton).position
			for button_name in ["Dismiss", "ReviewConflicts"]:
				var button := find_child(button_name, true, false) as Button
				if button != null and button.visible and button.get_global_rect().has_point(point):
					_mark_handled()
					if not button.disabled:
						button.grab_focus()
						button.pressed.emit()
					return
		# Dim STOP + mute LivingTitleBoot block Begin underneath.
		return
	if _is_notice_activate_key(event):
		# Consume Enter/Space here (do not rely on the button to eat them)
		# so LivingTitleBoot cannot start the campaign, then fire the
		# focused notice button ourselves.
		_mark_handled()
		var vp := get_viewport()
		var owner: Control = vp.gui_get_focus_owner() if vp != null else null
		if owner != null and is_ancestor_of(owner) and owner is BaseButton:
			var btn := owner as BaseButton
			if not btn.disabled:
				btn.pressed.emit()
		return
	if _is_begin_key(event):
		_mark_handled()
		return


func _unhandled_input(event: InputEvent) -> void:
	if not visible or is_queued_for_deletion():
		return
	if _is_escape(event):
		_mark_handled()
		dismiss()
		return
	if _is_begin_key(event) or _is_pointer_event(event):
		_mark_handled()


func _unhandled_key_input(event: InputEvent) -> void:
	_unhandled_input(event)


func dismiss() -> void:
	if is_queued_for_deletion():
		return
	name = "ModsPostLoadNotice_dying"
	visible = false
	var parent := get_parent()
	if parent != null:
		parent.remove_child(self)
	queue_free()
