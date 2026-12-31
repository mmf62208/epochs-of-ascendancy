class_name ModConflictScreen
extends CanvasLayer

## Pick a winner for each same-field clash. Saves to user://mods/load_order.json.

const LAYER := 140
const PANEL_NAME := "ModConflictPanel"


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	refresh()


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
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -340.0
	panel.offset_top = -240.0
	panel.offset_right = 340.0
	panel.offset_bottom = 240.0
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel(panel)
	add_child(panel)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.name = "Body"
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var title := Label.new()
	title.text = "Mod conflicts"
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
		return
	for row in rows:
		if typeof(row) != TYPE_DICTIONARY:
			continue
		list.add_child(_row_for(row as Dictionary))


func _row_for(rec: Dictionary) -> Control:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	var label := Label.new()
	var winner := str(rec.get("winner", ""))
	label.text = "%s  ·  now: %s" % [str(rec.get("label", rec.get("key", ""))), winner]
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_row_label(label)
	box.add_child(label)
	var mods: PackedStringArray = rec.get("mods", PackedStringArray())
	var values: Dictionary = rec.get("values", {})
	var key := str(rec.get("key", ""))
	var picks := HBoxContainer.new()
	picks.add_theme_constant_override("separation", 6)
	box.add_child(picks)
	for mod_id in mods:
		var btn := Button.new()
		var summary := str(values.get(mod_id, ""))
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
	visible = false
	queue_free()
