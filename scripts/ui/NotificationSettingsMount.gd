# scripts/ui/NotificationSettingsMount.gd
## Injects notification duration / manual-dismiss into Command Center Settings
## without editing MainMenu.gd (parallel PRs own that file).
class_name NotificationSettingsMount
extends RefCounted

const BLOCK_NAME := "NotificationSettings"


## Wrap SettingsPin in a ScrollContainer in-place so SETTINGS/Mute stay on
## screen (Audio1) while TUTORIAL / AUTOSAVE / NOTIFICATIONS are reachable
## at 1280×800. Do not bury Mute under GAME buttons in GameActionsScroll.
static func ensure_in_pause_scroll(tree: SceneTree) -> Control:
	if tree == null or tree.root == null:
		return null
	var pin := tree.root.find_child("SettingsPin", true, false)
	if pin is Control:
		_wrap_pin_in_scroll(pin as Control)
		return fill_into(pin)
	var audio := tree.root.find_child("AudioSettings", true, false)
	if audio != null:
		return fill_into(audio)
	return null


static func _wrap_pin_in_scroll(pin: Control) -> void:
	if pin == null:
		return
	var parent := pin.get_parent()
	if parent == null:
		return
	if parent is MarginContainer and parent.get_parent() is ScrollContainer:
		var existing_scroll := parent.get_parent() as ScrollContainer
		existing_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		existing_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ensure_left_pad(existing_scroll, pin)
		return
	if parent is ScrollContainer:
		parent.size_flags_vertical = Control.SIZE_EXPAND_FILL
		parent.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ensure_left_pad(parent as ScrollContainer, pin)
		return
	var wrap := parent.get_node_or_null("SettingsPinScroll") as ScrollContainer
	if wrap == null:
		wrap = ScrollContainer.new()
		wrap.name = "SettingsPinScroll"
		wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
		wrap.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		wrap.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		wrap.mouse_filter = Control.MOUSE_FILTER_STOP
		wrap.clip_contents = true
		wrap.custom_minimum_size = Vector2(0, 180)
		wrap.size_flags_stretch_ratio = 1.25
		var idx := pin.get_index()
		parent.add_child(wrap)
		parent.move_child(wrap, idx)
	if pin.get_parent() != wrap and not (pin.get_parent() is MarginContainer and pin.get_parent().get_parent() == wrap):
		var old: Node = pin.get_parent()
		if old != null:
			old.remove_child(pin)
		wrap.add_child(pin)
	pin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ensure_left_pad(wrap, pin)


static func _ensure_left_pad(scroll: ScrollContainer, pin: Control) -> void:
	if scroll == null or pin == null:
		return
	var pad := scroll.get_node_or_null("SettingsPinPad") as MarginContainer
	if pad == null and pin.get_parent() is MarginContainer:
		pad = pin.get_parent() as MarginContainer
	if pad == null:
		pad = MarginContainer.new()
		pad.name = "SettingsPinPad"
		pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var host: Node = pin.get_parent()
		var idx := pin.get_index()
		if host != null:
			host.remove_child(pin)
			host.add_child(pad)
			host.move_child(pad, idx)
		pad.add_child(pin)
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 4)
	pad.add_theme_constant_override("margin_top", 2)
	pad.add_theme_constant_override("margin_bottom", 4)
	pin.size_flags_horizontal = Control.SIZE_EXPAND_FILL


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
	if typeof(UiTextScale) != TYPE_NIL:
		hint.add_theme_font_size_override("font_size", UiTextScale.secondary_px(14))
	else:
		hint.add_theme_font_size_override("font_size", 14)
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

	var pause_research := CheckButton.new()
	pause_research.name = "AutoPauseResearchComplete"
	pause_research.text = "Auto-pause on Research Complete"
	pause_research.tooltip_text = "When a player technology finishes, pause game speed. Default off."
	pause_research.focus_mode = Control.FOCUS_ALL
	pause_research.mouse_filter = Control.MOUSE_FILTER_STOP
	pause_research.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_child(pause_research)
	pause_research.toggled.connect(func(on: bool) -> void:
		NotificationPreferences.set_auto_pause_on_research_complete(on)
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
	var pause_research := block.get_node_or_null("AutoPauseResearchComplete") as CheckButton
	if pause_research != null:
		var want := NotificationPreferences.auto_pause_on_research_complete()
		if pause_research.button_pressed != want:
			pause_research.set_pressed_no_signal(want)
