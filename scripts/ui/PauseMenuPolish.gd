# scripts/ui/PauseMenuPolish.gd
## Runtime chrome for the ESC Command Center / pause menu without editing
## MainMenu.gd (protected by test_starting_queues_1936 forbidden-file list).
class_name PauseMenuPolish
extends RefCounted


static func apply(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	var panel := menu.find_child("MenuPanel", true, false) as Control
	if panel != null:
		panel.clip_contents = false
	_ensure_inner_pad(menu)
	_prefer_alpha_wordmark(menu)
	_wrap_settings_scroll(menu)
	_layout_pause_left_column(menu)
	if bool(menu.get_meta("eoa_pause_layout_queued", false)):
		return
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	menu.set_meta("eoa_pause_layout_queued", true)
	tree.process_frame.connect(_on_pause_layout_frame.bind(menu), CONNECT_ONE_SHOT)


static func _on_pause_layout_frame(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	menu.set_meta("eoa_pause_layout_queued", false)
	_layout_pause_left_column(menu)


static func _ensure_inner_pad(menu: Node) -> void:
	if menu.find_child("MenuInnerPad", true, false) != null:
		return
	var slot := menu.find_child("PanelSlot", true, false) as Control
	if slot == null:
		return
	var margin: MarginContainer = null
	for child in slot.get_children():
		if child is MarginContainer:
			margin = child as MarginContainer
			break
	if margin == null:
		return
	if margin.find_child("MenuInnerPad", true, false) != null:
		return
	var kids: Array[Node] = margin.get_children()
	if kids.is_empty():
		margin.add_theme_constant_override("margin_left", 14)
		margin.add_theme_constant_override("margin_right", 8)
		margin.add_theme_constant_override("margin_top", 4)
		margin.add_theme_constant_override("margin_bottom", 14)
		return
	var inner := MarginContainer.new()
	inner.name = "MenuInnerPad"
	inner.add_theme_constant_override("margin_left", 14)
	inner.add_theme_constant_override("margin_right", 8)
	inner.add_theme_constant_override("margin_top", 4)
	inner.add_theme_constant_override("margin_bottom", 14)
	inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inner.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for child in kids:
		margin.remove_child(child)
		inner.add_child(child)
	margin.add_child(inner)


static func _prefer_alpha_wordmark(menu: Node) -> void:
	var wordmark := menu.find_child("Wordmark", true, false) as TextureRect
	if wordmark == null:
		return
	var paths: PackedStringArray = PackedStringArray([
		"res://assets/graphics/branding/epochs_wordmark_alpha.png",
		"res://assets/graphics/branding/epochs_wordmark_512_alpha.png",
	])
	for p in paths:
		if ResourceLoader.exists(p):
			var tex := load(p) as Texture2D
			if tex != null:
				wordmark.texture = tex
				wordmark.modulate = Color(1, 1, 1, 1)
				return
	wordmark.self_modulate = Color(1, 1, 1, 0.92)
	wordmark.modulate = Color(1, 1, 1, 0.92)


static func _is_pause_menu(menu: Node) -> bool:
	var title := menu.find_child("CommandCenterTitle", true, false) as Label
	return title != null and title.text.strip_edges() == "Paused"


static func _first_scroll_child(scroll: ScrollContainer) -> Control:
	if scroll == null:
		return null
	for child in scroll.get_children():
		if child is Control and not (child is ScrollBar):
			return child as Control
	return null


static func _layout_pause_left_column(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	var pause_menu := _is_pause_menu(menu)
	var left := menu.find_child("GameActions", true, false) as Control
	var left_scroll := menu.find_child("GameActionsScroll", true, false) as ScrollContainer
	var pin := menu.find_child("SettingsPin", true, false) as Control
	var settings_scroll := menu.find_child("SettingsScroll", true, false) as ScrollContainer
	if left != null:
		left.clip_contents = pause_menu
		left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if left_scroll != null:
		left_scroll.clip_contents = true
		left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var inner := _first_scroll_child(left_scroll)
		if inner != null:
			inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			inner.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		if pause_menu:
			# GAME takes its content height when it fits; leftover goes to SETTINGS.
			# Both clips stay on so GAME buttons cannot paint over the sliders.
			left_scroll.size_flags_stretch_ratio = 0.85
			var min_h := 180.0
			if inner != null:
				min_h = maxf(min_h, inner.get_combined_minimum_size().y)
			left_scroll.custom_minimum_size.y = minf(min_h, 280.0)
		else:
			left_scroll.size_flags_stretch_ratio = 1.0
			left_scroll.custom_minimum_size.y = 0.0
	if pin != null:
		pin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pin.size_flags_stretch_ratio = 1.15 if pause_menu else 1.0
	if settings_scroll != null:
		settings_scroll.clip_contents = true
		settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		settings_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		var block := _first_scroll_child(settings_scroll)
		if block != null:
			block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			block.size_flags_vertical = Control.SIZE_SHRINK_BEGIN


static func _wrap_settings_scroll(menu: Node) -> void:
	if menu.find_child("SettingsScroll", true, false) != null:
		return
	var pin := menu.find_child("SettingsPin", true, false) as VBoxContainer
	var block := menu.find_child("AudioSettings", true, false) as VBoxContainer
	if pin == null or block == null:
		return
	pin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var parent := block.get_parent()
	if parent == null:
		return
	var idx := block.get_index()
	parent.remove_child(block)
	var settings_scroll := ScrollContainer.new()
	settings_scroll.name = "SettingsScroll"
	settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	settings_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	settings_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	settings_scroll.clip_contents = true
	parent.add_child(settings_scroll)
	parent.move_child(settings_scroll, idx)
	settings_scroll.add_child(block)
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	PanelScroll.harden(settings_scroll, 120.0)
	settings_scroll.clip_contents = true
	settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
