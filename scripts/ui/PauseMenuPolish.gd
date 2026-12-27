# scripts/ui/PauseMenuPolish.gd
## Runtime chrome for ESC Command Center / pause without editing MainMenu.gd.
##
## Fix R3: do not reparent GAME / SAVES / SessionPin. Pad the existing margin
## so the footer sits inside the neon frame, let GAME buttons keep natural
## height, and only wrap SETTINGS in a clipped scroll. Logo via alpha wordmark.
class_name PauseMenuPolish
extends RefCounted


static func apply(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	var panel := menu.find_child("MenuPanel", true, false) as Control
	if panel != null:
		panel.clip_contents = true
	_prefer_alpha_wordmark(menu)
	_pad_existing_margin(menu)
	_wrap_settings_scroll(menu)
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


static func _is_pause_menu(menu: Node) -> bool:
	var title := menu.find_child("CommandCenterTitle", true, false) as Label
	return title != null and title.text.strip_edges() == "Paused"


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
				break
	if _is_pause_menu(menu):
		wordmark.custom_minimum_size.y = minf(wordmark.custom_minimum_size.y, 24.0)


static func _pad_existing_margin(menu: Node) -> void:
	# Never wrap a second MarginContainer — that reparent is what ate SAVES.
	var pad := menu.find_child("MenuInnerPad", true, false) as MarginContainer
	if pad != null:
		_apply_frame_margins(pad)
		pad.clip_contents = false
		return
	var slot := menu.find_child("PanelSlot", true, false) as Control
	if slot == null:
		return
	for child in slot.get_children():
		if child is MarginContainer:
			_apply_frame_margins(child as MarginContainer)
			return


static func _apply_frame_margins(margin: MarginContainer) -> void:
	if margin == null:
		return
	margin.add_theme_constant_override("margin_left", 20)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 4)
	# Keep this small: a large bottom margin on an unconstrained VBox
	# pushes the footer *through* the neon instead of padding inside it.
	margin.add_theme_constant_override("margin_bottom", 12)


static func _first_scroll_child(scroll: ScrollContainer) -> Control:
	if scroll == null:
		return null
	for child in scroll.get_children():
		if child is Control and not (child is ScrollBar):
			return child as Control
	return null


static func _layout_pause_columns(menu: Node) -> void:
	if menu == null or not is_instance_valid(menu):
		return
	var pause_menu := _is_pause_menu(menu)
	var panel := menu.find_child("MenuPanel", true, false) as Control
	if panel != null:
		panel.clip_contents = true
	var close_dup := menu.find_child("ReturnToGame", true, false) as Control
	if close_dup != null and pause_menu:
		# Header ✕ already resumes. Hiding the duplicate frees footer space
		# so the status line sits inside the neon instead of on it.
		close_dup.visible = false
	var left := menu.find_child("GameActions", true, false) as Control
	var left_scroll := menu.find_child("GameActionsScroll", true, false) as ScrollContainer
	var session := menu.find_child("SessionPin", true, false) as Control
	var pin := menu.find_child("SettingsPin", true, false) as Control
	var pin_scroll := menu.find_child("SettingsPinScroll", true, false) as ScrollContainer
	var settings_scroll := menu.find_child("SettingsScroll", true, false) as ScrollContainer
	if left != null:
		left.size_flags_vertical = Control.SIZE_EXPAND_FILL
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_pack_pause_outer(left)
	if left_scroll != null:
		left_scroll.clip_contents = true
		left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Shrink-to-content so Resume / Save / Help / Tutorial keep natural
		# 38px height. Do not floor this at 96 — that crushed Save Game.
		left_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		left_scroll.size_flags_stretch_ratio = 0.0
		var inner := _first_scroll_child(left_scroll)
		if inner != null:
			inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			inner.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			if pause_menu:
				left_scroll.custom_minimum_size.y = _game_actions_target_height(inner)
			else:
				left_scroll.custom_minimum_size.y = 0.0
				left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		elif pause_menu:
			left_scroll.custom_minimum_size.y = 320.0
	if session != null:
		session.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		session.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		if pause_menu:
			for child in session.get_children():
				if child is Button:
					(child as Control).custom_minimum_size.y = 28.0
	if pin != null:
		pin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pin.size_flags_stretch_ratio = 1.0
	if pin_scroll != null:
		# NotificationSettingsMount hardcodes 220px; that floor is what shoved
		# the footer through the neon at 1280×800. Keep the wrap (Mute stays
		# reachable) but drop the floor on pause.
		pin_scroll.clip_contents = true
		pin_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		pin_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		pin_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pin_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		# 56px keeps Mute inside GameActions (Audio1) without the 220px
		# floor that shoved the footer through the neon (Wave1).
		pin_scroll.custom_minimum_size.y = 56.0 if pause_menu else 220.0
	if pause_menu:
		_pin_mute_to_settings_top(menu)
	if settings_scroll != null:
		settings_scroll.clip_contents = true
		settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		settings_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		# Leftover after GAME + SessionPin. A 72/120 floor would shove the
		# footer onto the neon at 1280×800.
		settings_scroll.custom_minimum_size.y = 0.0
	_fit_footer(menu, panel)


static func _pack_pause_outer(left: Control) -> void:
	# Stop the content HBox from EXPAND-filling an unconstrained VBox — that
	# was parking the footer at y≈924, 180px below the 680px neon frame.
	if left == null:
		return
	var content := left.get_parent() as Control
	if content is HBoxContainer:
		content.size_flags_vertical = Control.SIZE_EXPAND_FILL
		for sibling in content.get_children():
			if sibling == left or not (sibling is Control):
				continue
			(sibling as Control).size_flags_vertical = Control.SIZE_EXPAND_FILL
			_cap_saves_scroll(sibling)
		var outer := content.get_parent() as Control
		if outer is VBoxContainer:
			(outer as VBoxContainer).add_theme_constant_override("separation", 8)
			outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
			for child in outer.get_children():
				if child is Label:
					var low := (child as Label).text.to_lower()
					if "returns to map" in low or "campaign tools" in low:
						(child as CanvasItem).visible = false


static func _pin_mute_to_settings_top(menu: Node) -> void:
	# Audio1 requires Mute's unclipped rect inside GameActions. Master +
	# SETTINGS header sit above Mute in MainMenu, so pin MuteRow first.
	var row := menu.find_child("MuteRow", true, false) as Control
	if row == null:
		return
	var host := row.get_parent()
	if host == null:
		return
	if host.get_child_count() > 0 and host.get_child(0) != row:
		host.move_child(row, 0)


static func _cap_saves_scroll(right: Node) -> void:
	if right == null:
		return
	for node in right.find_children("*", "ScrollContainer", true, false):
		if not (node is ScrollContainer):
			continue
		var scroll := node as ScrollContainer
		scroll.clip_contents = true
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		scroll.custom_minimum_size.y = 80.0
		scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL


static func _fit_footer(menu: Node, panel: Control) -> void:
	# Autowrap + custom_minimum_size.x=0 makes the status line report ~12
	# word-per-line min height and shove the footer through the neon.
	var inner_w := 640.0
	if panel != null:
		inner_w = maxf(panel.size.x - 80.0, 400.0)
	for lab in menu.find_children("*", "Label", true, false):
		if not (lab is Label):
			continue
		var t := (lab as Label).text
		if "ESC or Close" in t or "Save / Load slots on the right" in t:
			var footer := lab as Label
			footer.custom_minimum_size = Vector2(inner_w, 28.0)
			footer.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			footer.clip_text = false
			footer.max_lines_visible = 2
			return


static func _game_actions_target_height(inner: Control) -> float:
	# Height of GAME header + action buttons only. Victory Paths / DEBUG sit
	# below and may scroll; Help / Tutorial must stay in the viewport.
	if inner == null:
		return 320.0
	var sep := 8.0
	if inner is VBoxContainer:
		sep = float((inner as VBoxContainer).get_theme_constant("separation"))
	var total := 0.0
	var counted := 0
	for child in inner.get_children():
		if not (child is Control):
			continue
		var c := child as Control
		if not c.visible:
			continue
		if c.name == "NewGameBlock":
			continue
		if c.find_child("VictoryPathsHeading", true, false) != null:
			continue
		if c is Label and (c as Label).text.strip_edges() in ["DEBUG", "Victory Paths"]:
			break
		if c is Button and "Debug Overlay" in (c as Button).text:
			continue
		total += c.get_combined_minimum_size().y
		counted += 1
	if counted > 1:
		total += sep * float(counted - 1)
	if counted <= 0:
		return 320.0
	return maxf(total, 1.0)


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
