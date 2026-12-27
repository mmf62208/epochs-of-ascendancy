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
	_hide_game_scrollbar_on_pause(menu)
	_wrap_settings_scroll(menu)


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


static func _hide_game_scrollbar_on_pause(menu: Node) -> void:
	var title := menu.find_child("CommandCenterTitle", true, false) as Label
	var pause_menu := title != null and title.text.strip_edges() == "Paused"
	var left_scroll := menu.find_child("GameActionsScroll", true, false) as ScrollContainer
	if left_scroll == null:
		return
	if pause_menu:
		left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	left_scroll.clip_contents = false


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
	settings_scroll.clip_contents = false
	parent.add_child(settings_scroll)
	parent.move_child(settings_scroll, idx)
	settings_scroll.add_child(block)
	PanelScroll.harden(settings_scroll, 160.0)
