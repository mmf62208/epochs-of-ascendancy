class_name ModsSettingsMount
extends RefCounted

## Injects a small mod list into Command Center Settings (SettingsPin)
## without editing MainMenu.gd.

const BLOCK_NAME := "ModsSettings"


func ensure_in_pause_scroll(tree: SceneTree) -> Control:
	if tree == null or tree.root == null:
		return null
	NotificationSettingsMount.ensure_in_pause_scroll(tree)
	var pin := tree.root.find_child("SettingsPin", true, false)
	if pin is Control:
		return fill_into(pin)
	var audio := tree.root.find_child("AudioSettings", true, false)
	if audio != null:
		return fill_into(audio)
	return null


func fill_into(parent: Node) -> Control:
	if parent == null or not is_instance_valid(parent):
		return null
	var existing := parent.get_node_or_null(BLOCK_NAME) as Control
	if existing != null:
		_rebuild_list(existing)
		return existing
	var block := VBoxContainer.new()
	block.name = BLOCK_NAME
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	block.add_theme_constant_override("separation", 6)
	parent.add_child(block)

	var hdr_pad := MarginContainer.new()
	hdr_pad.name = "ModsSettingsHeaderPad"
	hdr_pad.add_theme_constant_override("margin_left", 12)
	hdr_pad.add_theme_constant_override("margin_right", 12)
	hdr_pad.add_theme_constant_override("margin_top", 10)
	hdr_pad.add_theme_constant_override("margin_bottom", 4)
	var hdr := Label.new()
	hdr.name = "ModsSettingsHeader"
	hdr.text = "MODS"
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_column_header(hdr)
	hdr_pad.add_child(hdr)
	block.add_child(hdr_pad)

	var hint := Label.new()
	hint.name = "ModsSettingsHint"
	hint.text = "Top of the list wins overlapping fields. Order is the load-order file."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(UiTextScale) != TYPE_NIL:
		hint.add_theme_font_size_override("font_size", UiTextScale.secondary_px(13))
	if typeof(RetrowaveTheme) != TYPE_NIL:
		hint.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	block.add_child(hint)

	var list := VBoxContainer.new()
	list.name = "ModsList"
	list.add_theme_constant_override("separation", 4)
	block.add_child(list)

	var conflicts := Button.new()
	conflicts.name = "ModsConflictsButton"
	conflicts.text = "Conflicts..."
	conflicts.focus_mode = Control.FOCUS_ALL
	conflicts.mouse_filter = Control.MOUSE_FILTER_STOP
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(conflicts)
	block.add_child(conflicts)
	conflicts.pressed.connect(func() -> void:
		var tree := conflicts.get_tree()
		if tree == null or tree.root == null:
			return
		var found := tree.root.get_node_or_null("ModConflictScreen")
		if found != null and is_instance_valid(found) and not found.is_queued_for_deletion():
			if found.has_method("present"):
				found.call("present")
			else:
				if found.has_method("refresh"):
					found.call("refresh")
				if found is CanvasLayer:
					(found as CanvasLayer).visible = true
			return
		var scr: GDScript = load("res://scripts/ui/ModConflictScreen.gd") as GDScript
		if scr == null:
			return
		var node: Node = scr.new()
		node.name = "ModConflictScreen"
		tree.root.add_child(node)
	)

	_rebuild_list(block)
	return block


func _rebuild_list(block: Control) -> void:
	var list := block.get_node_or_null("ModsList") as VBoxContainer
	if list == null:
		return
	for child in list.get_children():
		list.remove_child(child)
		child.queue_free()
	var rows: Array = ModManager.listed_mods()
	if rows.is_empty():
		var empty := Label.new()
		empty.text = "No mods listed. Add folders under user://mods and load_order.json."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_row_label(empty)
		list.add_child(empty)
		_sync_conflicts_button(block)
		return
	var n := 1
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		var rec: Dictionary = row
		var mod_id := str(rec.get("id", ""))
		var line := HBoxContainer.new()
		line.name = "ModRow_%s" % mod_id
		var order := Label.new()
		order.text = "%d." % n
		order.custom_minimum_size = Vector2(28, 0)
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_row_label(order)
		line.add_child(order)
		var chk := CheckButton.new()
		chk.name = "Enabled"
		chk.text = str(rec.get("name", mod_id))
		chk.focus_mode = Control.FOCUS_ALL
		chk.mouse_filter = Control.MOUSE_FILTER_STOP
		chk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var captured := mod_id
		chk.toggled.connect(func(on: bool) -> void:
			ModManager.set_mod_enabled(captured, on)
			_rebuild_list(block)
		)
		line.add_child(chk)
		chk.set_pressed_no_signal(bool(rec.get("enabled", true)))
		if bool(rec.get("skipped", false)):
			var skip := Label.new()
			skip.text = "skipped"
			skip.mouse_filter = Control.MOUSE_FILTER_STOP
			var reason := str(rec.get("reason", "")).strip_edges()
			if not reason.is_empty():
				skip.tooltip_text = reason
			if typeof(RetrowaveTheme) != TYPE_NIL:
				skip.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
			line.add_child(skip)
		list.add_child(line)
		n += 1
	_sync_conflicts_button(block)


func _sync_conflicts_button(block: Control) -> void:
	var btn := block.get_node_or_null("ModsConflictsButton") as Button
	if btn == null:
		return
	var n := ModManager.get_conflicts().size()
	if n <= 0:
		btn.text = "Conflicts..."
	else:
		btn.text = "Conflicts (%d)..." % n
