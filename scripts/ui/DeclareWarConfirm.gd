# scripts/ui/DeclareWarConfirm.gd
## Confirm card before a war is declared. UI + copy only. No world write.
## Layer 125 (EoaConfirmModal): above HUD UILayer 110, Diplomacy/Production
## panels, FirstSessionGuide 118, and OpeningDecisions 119. Below Command Center 130.
class_name DeclareWarConfirm
extends RefCounted


const LAYER_NAME := "DeclareWarConfirmLayer"
const LAYER_INDEX := 125
const CARD_WIDTH := 560.0
const PAD := 28
const CINZEL_PATH := "res://assets/fonts/Cinzel-VariableFont_wght.ttf"
const COL_TEXT := Color("#eef2ff")
const COL_DIM := Color("#9aa8c7")
const COL_CYAN := Color("#33e6ff")
const COL_RED := Color("#ff6666")
const COL_PANEL := Color("#16213e")
const COL_SCRIM := Color(0.023529, 0.039216, 0.086275, 0.63)
const COL_JUSTIFY_BG := Color("#10301f")
const COL_JUSTIFY := Color("#55ff99")
const COL_DECLARE_BG := Color("#3a1418")
const COL_DECLARE_TEXT := Color("#ffd9d9")
const COL_FOCUS := Color("#ffffff")

static var skip_confirm_for_tests: bool = false

static func set_skip_confirm_for_tests(enabled: bool) -> void:
	skip_confirm_for_tests = enabled


static var _layer: CanvasLayer = null
static var _on_confirm: Callable = Callable()
static var _confirming: bool = false
static var _pause_held: bool = false
static var _was_paused_before: bool = true


static func open(owner_tag: String, on_confirm: Callable) -> void:
	if skip_confirm_for_tests:
		if on_confirm.is_valid():
			on_confirm.call()
		return
	var replacing := _layer != null and is_instance_valid(_layer)
	if replacing:
		_free_layer()
	else:
		_remember_pause()
	_on_confirm = on_confirm
	_confirming = false
	_build(owner_tag)


static func result_text(declared: Dictionary, owner_tag: String) -> String:
	var name := _nation_name(owner_tag)
	if bool(declared.get("already", false)):
		return "You are already at war with %s." % name
	if bool(declared.get("ok", false)):
		var base := "War declared on %s." % name
		var join := _join_called(declared.get("called", []))
		if join.is_empty():
			return base
		return "%s %s" % [base, join]
	var reason := str(declared.get("reason", "")).strip_edges()
	if reason == "truce":
		return "You have a truce with %s. You cannot declare war until it ends." % name
	if reason == "allied":
		return "%s is your formal ally. You cannot declare war on an ally." % name
	if reason == "justifying":
		var line := "Justification is not finished yet."
		var extra := _justifying_days_phrase(owner_tag)
		if extra.is_empty():
			return line
		return "%s %s" % [line, extra]
	if reason == "no target" or reason == "bad pair":
		return "Pick a nation's province first."
	if reason == "campaign over":
		return "The campaign is over."
	if reason == "campaign loop inactive":
		return "War cannot be declared in this game mode."
	return "War could not be declared."


static func _script_at(path: String) -> GDScript:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as GDScript


static func _autoload_node(node_name: String) -> Node:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	return loop.root.get_node_or_null(node_name)


static func _nation_name(tag: String) -> String:
	var n := ""
	var chrome := _script_at("res://scripts/ui/CampaignWarChrome.gd")
	if chrome != null:
		n = str(chrome.call("display_name_for_tag", tag)).strip_edges()
	if n.is_empty():
		n = "that nation"
	return n


static func _player_name() -> String:
	var tag := ""
	var lm := _autoload_node("LeaderManager")
	if lm != null and lm.has_method("get_player_country_tag"):
		tag = str(lm.call("get_player_country_tag")).strip_edges().to_upper()
	return _nation_name(tag)


static func _join_called(called_v: Variant) -> String:
	var names: Array[String] = []
	if called_v is Array:
		for tag_v in called_v as Array:
			var nm := _nation_name(str(tag_v))
			if nm.is_empty() or nm == "that nation":
				continue
			names.append(nm)
	if names.is_empty():
		return ""
	if names.size() == 1:
		return "%s joins against you." % names[0]
	if names.size() == 2:
		return "%s and %s join against you." % [names[0], names[1]]
	var head := ", ".join(names.slice(0, names.size() - 1))
	return "%s and %s join against you." % [head, names[names.size() - 1]]


static func _justifying_days_phrase(owner_tag: String) -> String:
	var war := _script_at("res://scripts/core/WarStateDomain.gd")
	var chrome := _script_at("res://scripts/ui/CampaignWarChrome.gd")
	if war == null or chrome == null:
		return ""
	var owner := owner_tag.strip_edges().to_upper()
	if owner.is_empty() or not bool(war.call("player_has_justify", owner)):
		return ""
	var left := int(war.call("player_justify_days_left", owner))
	return "%s left." % str(chrome.call("days_phrase", left))


static func _remember_pause() -> void:
	if _pause_held:
		return
	var tm := _autoload_node("TimeManager")
	if tm == null or not tm.has_method("is_paused"):
		_was_paused_before = true
		_pause_held = true
		return
	_was_paused_before = bool(tm.call("is_paused"))
	if not _was_paused_before and tm.has_method("set_paused"):
		tm.call("set_paused", true)
	_pause_held = true


static func _restore_pause() -> void:
	if not _pause_held:
		return
	var tm := _autoload_node("TimeManager")
	if tm != null and not _was_paused_before and tm.has_method("set_paused"):
		tm.call("set_paused", false)
	_pause_held = false


static func _build(owner_tag: String) -> void:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return
	var nation := _nation_name(owner_tag)
	var player := _player_name()
	var layer := CanvasLayer.new()
	layer.name = LAYER_NAME
	layer.layer = EoaConfirmModal.LAYER
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	_layer = layer

	var sink := _KeySink.new()
	sink.name = "KeySink"
	layer.add_child(sink)

	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = COL_SCRIM
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.gui_input.connect(_on_scrim_gui_input)
	layer.add_child(scrim)

	var center := CenterContainer.new()
	center.name = "Center"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(center)

	var card := PanelContainer.new()
	card.name = "Card"
	card.custom_minimum_size = Vector2(CARD_WIDTH, 0.0)
	card.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	var card_style := StyleBoxFlat.new()
	card_style.bg_color = COL_PANEL
	card_style.border_color = COL_RED
	card_style.set_border_width_all(2)
	card_style.content_margin_left = 0
	card_style.content_margin_right = 0
	card_style.content_margin_top = 0
	card_style.content_margin_bottom = 0
	card.add_theme_stylebox_override("panel", card_style)
	center.add_child(card)

	var outer := VBoxContainer.new()
	outer.name = "Outer"
	outer.add_theme_constant_override("separation", 0)
	card.add_child(outer)

	var top_bar := ColorRect.new()
	top_bar.name = "TopBar"
	top_bar.color = COL_RED
	top_bar.custom_minimum_size = Vector2(0.0, 6.0)
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.add_child(top_bar)

	var margin := MarginContainer.new()
	margin.name = "Margin"
	margin.add_theme_constant_override("margin_left", PAD)
	margin.add_theme_constant_override("margin_right", PAD)
	margin.add_theme_constant_override("margin_top", PAD)
	margin.add_theme_constant_override("margin_bottom", PAD)
	outer.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.name = "VBox"
	vbox.add_theme_constant_override("separation", 8)
	margin.add_child(vbox)

	var title := Label.new()
	title.name = "Title"
	title.text = "Declare war on %s?" % nation
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.clip_text = false
	title.add_theme_font_size_override("font_size", 26)
	title.add_theme_color_override("font_color", COL_TEXT)
	var cinzel := load(CINZEL_PATH) as Font
	if cinzel != null:
		title.add_theme_font_override("font", cinzel)
	vbox.add_child(title)

	var sub := Label.new()
	sub.name = "Sub"
	sub.text = "This puts %s at war with %s." % [player, nation]
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.clip_text = false
	sub.add_theme_font_size_override("font_size", 16)
	sub.add_theme_color_override("font_color", COL_TEXT)
	vbox.add_child(sub)

	var justify_row := PanelContainer.new()
	justify_row.name = "JustifyRow"
	justify_row.custom_minimum_size = Vector2(0.0, 32.0)
	var just_style := StyleBoxFlat.new()
	just_style.bg_color = COL_JUSTIFY_BG
	just_style.border_color = COL_JUSTIFY
	just_style.set_border_width_all(1)
	just_style.content_margin_left = 10
	just_style.content_margin_right = 10
	just_style.content_margin_top = 6
	just_style.content_margin_bottom = 6
	justify_row.add_theme_stylebox_override("panel", just_style)
	var just_lbl := Label.new()
	just_lbl.name = "JustifyLabel"
	just_lbl.text = "✔ Justification ready. You can declare war now."
	just_lbl.add_theme_font_size_override("font_size", 14)
	just_lbl.add_theme_color_override("font_color", COL_JUSTIFY)
	just_lbl.clip_text = false
	justify_row.add_child(just_lbl)
	vbox.add_child(justify_row)

	var what := Label.new()
	what.name = "WhatHead"
	what.text = "What changes"
	what.add_theme_font_size_override("font_size", 14)
	what.add_theme_color_override("font_color", COL_CYAN)
	vbox.add_child(what)

	var bullets := VBoxContainer.new()
	bullets.name = "Bullets"
	bullets.add_theme_constant_override("separation", 4)
	var bullet_margin := MarginContainer.new()
	bullet_margin.name = "BulletIndent"
	bullet_margin.add_theme_constant_override("margin_left", 26)
	bullet_margin.add_child(bullets)
	vbox.add_child(bullet_margin)

	var b1 := Label.new()
	b1.name = "Bullet1"
	b1.text = "Your forces and %s's can fight each other." % nation
	b1.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b1.clip_text = false
	b1.add_theme_font_size_override("font_size", 15)
	b1.add_theme_color_override("font_color", COL_TEXT)
	bullets.add_child(b1)

	var b2 := Label.new()
	b2.name = "Bullet2"
	b2.text = "%s's allies and guarantors may join the war against you." % nation
	b2.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	b2.clip_text = false
	b2.add_theme_font_size_override("font_size", 15)
	b2.add_theme_color_override("font_color", COL_TEXT)
	bullets.add_child(b2)

	var warn := Label.new()
	warn.name = "Warn"
	warn.text = "Once declared, you cannot take it back."
	warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	warn.clip_text = false
	warn.add_theme_font_size_override("font_size", 13)
	warn.add_theme_color_override("font_color", COL_DIM)
	vbox.add_child(warn)

	var buttons := HBoxContainer.new()
	buttons.name = "Buttons"
	buttons.add_theme_constant_override("separation", 12)
	vbox.add_child(buttons)

	var btn_cancel := Button.new()
	btn_cancel.name = "BtnCancel"
	btn_cancel.text = "Cancel"
	btn_cancel.custom_minimum_size = Vector2(220, 52)
	btn_cancel.focus_mode = Control.FOCUS_ALL
	btn_cancel.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	var theme_script := _script_at("res://scripts/ui/RetrowaveTheme.gd")
	if theme_script != null:
		theme_script.call("style_primary_button", btn_cancel)
	_apply_focus_ring(btn_cancel, Color("#16213e"), Color("#33e6ff"))
	btn_cancel.pressed.connect(_on_cancel_pressed)
	buttons.add_child(btn_cancel)

	var spacer := Control.new()
	spacer.name = "BtnSpacer"
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	buttons.add_child(spacer)

	var btn_declare := Button.new()
	btn_declare.name = "BtnDeclare"
	btn_declare.text = "Declare war"
	btn_declare.custom_minimum_size = Vector2(260, 52)
	btn_declare.focus_mode = Control.FOCUS_ALL
	btn_declare.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_style_declare_button(btn_declare)
	btn_declare.pressed.connect(_on_declare_pressed)
	buttons.add_child(btn_declare)

	loop.root.add_child(layer)
	btn_cancel.focus_neighbor_left = btn_cancel.get_path()
	btn_cancel.focus_neighbor_right = btn_declare.get_path()
	btn_cancel.focus_neighbor_top = btn_cancel.get_path()
	btn_cancel.focus_neighbor_bottom = btn_cancel.get_path()
	btn_declare.focus_neighbor_left = btn_cancel.get_path()
	btn_declare.focus_neighbor_right = btn_declare.get_path()
	btn_declare.focus_neighbor_top = btn_declare.get_path()
	btn_declare.focus_neighbor_bottom = btn_declare.get_path()
	btn_cancel.grab_focus()
	btn_cancel.call_deferred("grab_focus")


static func _style_declare_button(btn: Button) -> void:
	btn.add_theme_stylebox_override("normal", _btn_box(COL_DECLARE_BG, COL_RED))
	btn.add_theme_stylebox_override("hover", _btn_box(Color("#4a1c22"), COL_RED))
	btn.add_theme_stylebox_override("pressed", _btn_box(Color("#2a1014"), COL_RED))
	btn.add_theme_stylebox_override("focus", _btn_box(COL_DECLARE_BG, COL_FOCUS))
	btn.add_theme_color_override("font_color", COL_DECLARE_TEXT)
	btn.add_theme_font_size_override("font_size", 15)


static func _apply_focus_ring(btn: Button, bg: Color, border: Color) -> void:
	btn.add_theme_stylebox_override("focus", _btn_box(bg, COL_FOCUS))
	if btn.get_theme_stylebox("normal") == null:
		btn.add_theme_stylebox_override("normal", _btn_box(bg, border))


static func _btn_box(bg: Color, border: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = bg
	style.border_color = border
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style


static func _on_scrim_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_cancel()


static func _on_cancel_pressed() -> void:
	_cancel()


static func _on_declare_pressed() -> void:
	_confirm()


static func _cancel() -> void:
	if _confirming:
		return
	_on_confirm = Callable()
	_close_and_restore()


static func _confirm() -> void:
	if _confirming:
		return
	_confirming = true
	var cb := _on_confirm
	_on_confirm = Callable()
	_close_and_restore()
	_confirming = false
	if cb.is_valid():
		cb.call()


static func _close_and_restore() -> void:
	_free_layer()
	_restore_pause()


static func _free_layer() -> void:
	if _layer == null:
		return
	var layer := _layer
	_layer = null
	if is_instance_valid(layer):
		layer.name = "DeclareWarConfirmLayer_dying"
		layer.hide()
		layer.queue_free()


static func handle_cancel_key() -> void:
	_cancel()


class _KeySink extends Node:
	func _input(event: InputEvent) -> void:
		if event.is_echo():
			return
		if event.is_action_pressed("ui_cancel"):
			var vp := get_viewport()
			if vp != null:
				vp.set_input_as_handled()
			DeclareWarConfirm.handle_cancel_key()
