# scripts/ui/PauseMenuPolish.gd
## Runtime chrome for the ESC Command Center / pause menu without editing
## MainMenu.gd (protected by test_starting_queues_1936 forbidden-file list).
##
## Live 1280×800 (Play Fix R2): keep MenuPanel.clip_contents = true so SETTINGS
## / SAVES cannot paint past the neon frame. SessionPin stays pinned outside
## GameActionsScroll (first Return click) while the GAME scroll clips Help /
## Tutorial so they cannot paint onto Return. Logo via alpha wordmark.
class_name PauseMenuPolish
extends RefCounted


static func apply(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	var panel := menu.find_child("MenuPanel", true, false) as Control
	if panel != null:
		# MainMenu.gd sets this true. Never turn it off: that is what let
		# SETTINGS / SAVES spill below the neon border at 1280×800.
		_clip_control(panel)
	_ensure_inner_pad(menu)
	_prefer_alpha_wordmark(menu)
	_wrap_settings_scroll(menu)
	_name_and_clip_saves(menu)
	_layout_pause_columns(menu)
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
	_layout_pause_columns(menu)


static func _ensure_inner_pad(menu: Node) -> void:
	if menu.find_child("MenuInnerPad", true, false) != null:
		var pad := menu.find_child("MenuInnerPad", true, false) as Control
		if pad != null:
			pad.clip_contents = true
			pad.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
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
	inner.clip_contents = true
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


static func _clip_control(n: Control) -> void:
	if n == null:
		return
	n.clip_contents = true
	n.clip_children = Control.CLIP_CHILDREN_AND_DRAW


static func _name_and_clip_saves(menu: Node) -> void:
	var panel := menu.find_child("MenuPanel", true, false) as Control
	if panel == null:
		return
	for sc in panel.find_children("*", "ScrollContainer", true, false):
		if not (sc is ScrollContainer):
			continue
		var scroll := sc as ScrollContainer
		scroll.clip_contents = true
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		if str(scroll.name).begins_with("@"):
			scroll.name = "SavesScroll"
		elif str(scroll.name) == "ScrollContainer":
			scroll.name = "SavesScroll"
	var left := menu.find_child("GameActions", true, false)
	var content: Node = left.get_parent() if left != null else null
	if content == null:
		return
	for child in content.get_children():
		if child == left:
			continue
		if child is PanelContainer:
			var right := child as PanelContainer
			if str(right.name).begins_with("@") or str(right.name) == "PanelContainer":
				right.name = "SavesPanel"
			right.clip_contents = true
			right.size_flags_vertical = Control.SIZE_EXPAND_FILL
			right.size_flags_horizontal = Control.SIZE_EXPAND_FILL


static func _clip_scroll(scroll: ScrollContainer) -> void:
	if scroll == null:
		return
	_clip_control(scroll)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var inner := _first_scroll_child(scroll)
	if inner != null:
		inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		inner.size_flags_vertical = Control.SIZE_SHRINK_BEGIN


static func _layout_pause_columns(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	var pause_menu := _is_pause_menu(menu)
	# SessionPin stays pinned OUTSIDE GameActionsScroll so the first Return to
	# Title click is not eaten as a drag-scroll (HeadlessCampaignSave1Test).
	# Help/Tutorial cannot paint onto Return because the GAME scroll clips.
	var panel := menu.find_child("MenuPanel", true, false) as Control
	if panel != null:
		_clip_control(panel)
	var pad := menu.find_child("MenuInnerPad", true, false) as Control
	if pad != null:
		_clip_control(pad)
		pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var left := menu.find_child("GameActions", true, false) as Control
	var left_scroll := menu.find_child("GameActionsScroll", true, false) as ScrollContainer
	var pin := menu.find_child("SettingsPin", true, false) as Control
	var settings_scroll := menu.find_child("SettingsScroll", true, false) as ScrollContainer
	var saves_scroll := menu.find_child("SavesScroll", true, false) as ScrollContainer
	var saves_panel := menu.find_child("SavesPanel", true, false) as Control
	var session := menu.find_child("SessionPin", true, false) as Control
	if left != null:
		_clip_control(left)
		left.size_flags_vertical = Control.SIZE_EXPAND_FILL
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clip_scroll(left_scroll)
	if left_scroll != null:
		# Do not floor this at inner-content height: that is what shoved
		# SETTINGS / SAVES past the neon frame at 1280×800.
		left_scroll.custom_minimum_size = Vector2(0, 96.0 if pause_menu else 0.0)
		left_scroll.size_flags_stretch_ratio = 1.0
	if session != null:
		session.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		session.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if pin != null:
		_clip_control(pin)
		pin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pin.size_flags_stretch_ratio = 1.0
	_clip_scroll(settings_scroll)
	if settings_scroll != null:
		settings_scroll.custom_minimum_size = Vector2(0, 72.0 if pause_menu else 0.0)
	_clip_scroll(saves_scroll)
	if saves_panel != null:
		_clip_control(saves_panel)
		saves_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if panel != null:
		for sc in panel.find_children("*", "ScrollContainer", true, false):
			if sc is ScrollContainer:
				_clip_scroll(sc as ScrollContainer)


static func _wrap_settings_scroll(menu: Node) -> void:
	if menu.find_child("SettingsScroll", true, false) != null:
		return
	var pin := menu.find_child("SettingsPin", true, false) as VBoxContainer
	var block := menu.find_child("AudioSettings", true, false) as VBoxContainer
	if pin == null or block == null:
		return
	pin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pin.clip_contents = true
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
