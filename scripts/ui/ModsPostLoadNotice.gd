class_name ModsPostLoadNotice
extends CanvasLayer

## Non-blocking summary after the loading screen finishes. Names skipped
## mods with the schema/JSON reason, plus how many conflicts to review.

const LAYER := 135
const MAX_SKIP_LINES := 6


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	if not ModManager.post_load_should_notify():
		queue_free()
		return
	_build()
	refresh()


func _build() -> void:
	if get_node_or_null("Panel") != null:
		return
	var panel := PanelContainer.new()
	panel.name = "Panel"
	panel.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	panel.anchor_left = 0.5
	panel.anchor_right = 0.5
	panel.anchor_top = 1.0
	panel.anchor_bottom = 1.0
	panel.offset_left = -300.0
	panel.offset_right = 300.0
	panel.offset_top = -220.0
	panel.offset_bottom = -24.0
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel(panel)
	add_child(panel)

	var margin := MarginContainer.new()
	# 9-slice corner ornaments are ~48px; extra left pad keeps text off the frame.
	margin.add_theme_constant_override("margin_left", 36)
	margin.add_theme_constant_override("margin_right", 20)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var col := VBoxContainer.new()
	col.name = "Body"
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var title := Label.new()
	title.text = "Mods"
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_column_header(title)
	col.add_child(title)

	var body := Label.new()
	body.name = "Summary"
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_row_label(body)
	col.add_child(body)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	col.add_child(row)

	var review := Button.new()
	review.name = "ReviewConflicts"
	review.text = "Review conflicts"
	review.focus_mode = Control.FOCUS_ALL
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_primary_button(review)
	row.add_child(review)
	review.pressed.connect(func() -> void:
		var tree := get_tree()
		if tree != null and tree.root != null:
			var existing := tree.root.get_node_or_null("ModConflictScreen")
			if existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion():
				if existing.has_method("present"):
					existing.call("present")
			else:
				var scr: GDScript = load("res://scripts/ui/ModConflictScreen.gd") as GDScript
				if scr != null:
					var node: Node = scr.new()
					node.name = "ModConflictScreen"
					tree.root.add_child(node)
		dismiss()
	)

	var ok := Button.new()
	ok.name = "Dismiss"
	ok.text = "OK"
	ok.focus_mode = Control.FOCUS_ALL
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(ok)
	row.add_child(ok)
	ok.pressed.connect(dismiss)


func refresh() -> void:
	_build()
	var summary := find_child("Summary", true, false) as Label
	if summary != null:
		summary.text = _summary_text()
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
		lines.append("Skipped %d broken mod%s:" % [nskip, "s" if nskip != 1 else ""])
		var shown := 0
		for k in skipped.keys():
			if shown >= MAX_SKIP_LINES:
				lines.append("...and %d more." % (nskip - shown))
				break
			var reason := str(skipped[k])
			if reason.length() > 140:
				reason = reason.substr(0, 137) + "..."
			lines.append("• %s — %s" % [str(k), reason])
			shown += 1
	var nconf := ModManager.get_conflicts().size()
	if nconf > 0:
		lines.append("%d conflict%s. Top of the list wins until you pick." % [nconf, "s" if nconf != 1 else ""])
	var mismatch := ModManager.save_mismatch_warning()
	if not mismatch.is_empty():
		lines.append(mismatch)
	if lines.is_empty():
		return "Mods loaded."
	return "\n".join(lines)


func dismiss() -> void:
	visible = false
	queue_free()
