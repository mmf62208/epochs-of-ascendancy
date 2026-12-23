# scripts/ui/NotificationSettingsMount.gd
## Injects notification duration / manual-dismiss into Command Center Settings
## without editing MainMenu.gd (parallel PRs own that file).
class_name NotificationSettingsMount
extends RefCounted

const BLOCK_NAME := "NotificationSettings"


static func fill_into(parent: Node) -> Control:
	if parent == null or not is_instance_valid(parent):
		return null
	var existing := parent.get_node_or_null(BLOCK_NAME) as Control
	if existing != null:
		_sync_widgets(existing)
		return existing
	var block := VBoxContainer.new()
	block.name = BLOCK_NAME
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 6)
	parent.add_child(block)

	var hdr := Label.new()
	hdr.name = "NotificationSettingsHeader"
	hdr.text = "NOTIFICATIONS"
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_column_header(hdr)
	block.add_child(hdr)

	var row := HBoxContainer.new()
	row.name = "NotificationDurationRow"
	row.custom_minimum_size = Vector2(0, 32)
	block.add_child(row)
	var lab := Label.new()
	lab.name = "NotificationDurationLabel"
	lab.text = "Toast duration"
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(lab)
	row.add_child(lab)
	var value := Label.new()
	value.name = "NotificationDurationValue"
	value.custom_minimum_size = Vector2(48, 0)
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if typeof(RetrowaveTheme) != TYPE_NIL:
		value.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	row.add_child(value)

	var slider := HSlider.new()
	slider.name = "NotificationDurationSlider"
	slider.min_value = NotificationPreferences.MIN_DURATION_SEC
	slider.max_value = NotificationPreferences.MAX_DURATION_SEC
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(0, 22)
	slider.mouse_filter = Control.MOUSE_FILTER_STOP
	slider.focus_mode = Control.FOCUS_ALL
	block.add_child(slider)

	var manual := CheckButton.new()
	manual.name = "NotificationManualDismiss"
	manual.text = "Dismiss toasts manually (no auto fade)"
	manual.focus_mode = Control.FOCUS_ALL
	manual.mouse_filter = Control.MOUSE_FILTER_STOP
	manual.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_child(manual)

	var hint := Label.new()
	hint.name = "NotificationSettingsHint"
	hint.text = "Default toast time is 12 seconds (doubled). Open Menu → Notification Log for missed items."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		hint.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	block.add_child(hint)

	slider.value_changed.connect(func(v: float) -> void:
		NotificationPreferences.set_duration_sec(v)
		_sync_widgets(block)
	)
	manual.toggled.connect(func(on: bool) -> void:
		NotificationPreferences.set_manual_dismiss(on)
		_sync_widgets(block)
	)
	_sync_widgets(block)
	return block


static func _sync_widgets(block: Control) -> void:
	if block == null:
		return
	var slider := block.get_node_or_null("NotificationDurationSlider") as HSlider
	var value := block.get_node_or_null("NotificationDurationValue") as Label
	var manual := block.get_node_or_null("NotificationManualDismiss") as CheckButton
	var dur := NotificationPreferences.duration_sec()
	if slider != null and not is_equal_approx(slider.value, dur):
		slider.set_value_no_signal(dur)
	if value != null:
		value.text = "%ds" % int(round(dur))
	if slider != null:
		slider.editable = not NotificationPreferences.manual_dismiss()
	if manual != null and manual.button_pressed != NotificationPreferences.manual_dismiss():
		manual.set_pressed_no_signal(NotificationPreferences.manual_dismiss())
