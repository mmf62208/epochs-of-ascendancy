# scripts/ui/OpeningDecisionsPanel.gd
## Self-contained Day-1 opening posture card for ITA / GER / JAP.
## Name does not end in Screen/Popup/View so MapViewInput never treats it as a
## sticky map-nav modal after close. Layer 119 while open (above the first-session
## guide); chip drops to 116.
class_name OpeningDecisionsPanel
extends CanvasLayer

signal closed
signal choice_applied(tag: String, choice_id: String)

const _Domain := preload("res://scripts/core/OpeningDecisionsDomain.gd")
const _CloseReleaseSwallow := preload("res://scripts/ui/CloseReleaseSwallow.gd")
const HOST_NAME := "OpeningDecisionsHost"
const LAYER_OPEN := 119
const LAYER_CHIP := 116
const CARD_WIDTH := 520.0
const CINZEL_PATH := "res://assets/fonts/Cinzel-VariableFont_wght.ttf"

var _tag: String = ""
var _open: bool = false
var _closed_emitted: bool = false
var _hide_after_release: bool = false
var _host: Control
var _dimmer: ColorRect
var _card: PanelContainer
var _chip: Button
var _title: Label
var _sub: Label
var _choices_box: VBoxContainer


static func maybe_present_after_title(scene: Node, result: Dictionary) -> Node:
	if scene == null:
		return null
	var tag := str(result.get("player_tag", "")).strip_edges().to_upper()
	if tag.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		tag = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	var year := 1936
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_current_year"):
		year = int(TimeManager.get_current_year())
	var loaded := str(result.get("mode", "new")).strip_edges().to_lower() == "load"
	if not loaded and str(result.get("slot", "")).strip_edges() != "":
		loaded = true
	var snap := {
		"player_tag": tag,
		"start_year": year,
		"loaded_save": loaded,
		"title_closed": true,
		"world_map_present": scene.get_node_or_null("WorldMap") != null,
		"campaign_end_open": false,
	}
	var existing: Node = scene.get_node_or_null(HOST_NAME)
	if _Domain.should_show(snap):
		var panel := _ensure_panel(scene, existing)
		panel.call("present", tag)
		return panel
	if _Domain.should_show_chip(snap):
		var chip_panel := _ensure_panel(scene, existing)
		chip_panel.call("show_chip_only", tag)
		return chip_panel
	if existing != null:
		existing.queue_free()
	return null


static func _ensure_panel(scene: Node, existing: Node) -> Node:
	if existing != null and is_instance_valid(existing):
		return existing
	var panel: Node = (load("res://scripts/ui/OpeningDecisionsPanel.gd") as GDScript).new()
	panel.name = HOST_NAME
	scene.add_child(panel)
	return panel


func _ready() -> void:
	layer = LAYER_OPEN
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_to_group("opening_decisions_panel")
	_build()
	set_process(false)
	set_process_input(false)


func is_open() -> bool:
	return _open


func is_holding_close_release() -> bool:
	return _hide_after_release


func player_tag() -> String:
	return _tag


func present(tag: String) -> void:
	_build()
	_tag = tag.strip_edges().to_upper()
	_closed_emitted = false
	_hide_after_release = false
	_open = true
	layer = LAYER_OPEN
	_fill_card()
	if _host != null:
		_host.visible = true
		_host.mouse_filter = Control.MOUSE_FILTER_STOP
	if _dimmer != null:
		_dimmer.visible = true
		_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
		_dimmer.modulate = Color(1, 1, 1, 1)
	if _card != null:
		_card.visible = true
	if _chip != null:
		_chip.visible = false
		_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process_input(true)
	set_process(true)


func show_chip_only(tag: String) -> void:
	_build()
	_tag = tag.strip_edges().to_upper()
	_open = false
	_closed_emitted = true
	layer = LAYER_CHIP
	_release_overlay(false)
	_show_chip()
	set_process_input(false)
	set_process(false)


func handle_key(event: InputEvent) -> bool:
	if not _open or not (event is InputEventKey):
		return false
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return false
	var code := key.keycode
	if code == KEY_NONE:
		code = key.physical_keycode
	if code == KEY_SPACE:
		return false
	if code >= KEY_1 and code <= KEY_4:
		return false
	if code == KEY_S and (key.ctrl_pressed or key.meta_pressed):
		return false
	if code == KEY_ESCAPE:
		_decide_later()
		return true
	return false


func _build() -> void:
	if _host != null:
		return
	_host = Control.new()
	_host.name = "OpeningHost"
	_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_host.mouse_filter = Control.MOUSE_FILTER_STOP
	_host.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_host)
	_dimmer = ColorRect.new()
	_dimmer.name = "OpeningDimmer"
	_dimmer.color = Color(0.023529, 0.039216, 0.086275, 0.63)
	_dimmer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
	_dimmer.gui_input.connect(_on_dimmer_gui)
	_host.add_child(_dimmer)
	var center := CenterContainer.new()
	center.name = "OpeningCenter"
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host.add_child(center)
	_card = PanelContainer.new()
	_card.name = "OpeningCard"
	_card.custom_minimum_size = Vector2(CARD_WIDTH, 0)
	_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_card.process_mode = Node.PROCESS_MODE_ALWAYS
	center.add_child(_card)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_info_panel_flat(_card)
	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 18)
	pad.add_theme_constant_override("margin_right", 18)
	pad.add_theme_constant_override("margin_top", 16)
	pad.add_theme_constant_override("margin_bottom", 14)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(pad)
	var box := VBoxContainer.new()
	box.name = "OpeningBody"
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(box)
	_title = _make_label("OpeningTitle", 18, RetrowaveTheme.CYAN if typeof(RetrowaveTheme) != TYPE_NIL else Color("#33e6ff"))
	_sub = _make_label("OpeningSub", 13, RetrowaveTheme.TEXT_DIM if typeof(RetrowaveTheme) != TYPE_NIL else Color("#9aa8c7"))
	box.add_child(_title)
	box.add_child(_sub)
	_choices_box = VBoxContainer.new()
	_choices_box.name = "OpeningChoices"
	_choices_box.add_theme_constant_override("separation", 8)
	_choices_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_choices_box)
	var later := _make_button("BtnOpeningLater", "Decide Later")
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(later)
	later.pressed.connect(_decide_later)
	later.tooltip_text = "Close this card. A small Opening chip stays on the HUD so you can choose later. No bonuses are applied."
	box.add_child(later)
	_chip = Button.new()
	_chip.name = "BtnOpeningChip"
	_chip.text = "Opening"
	_chip.tooltip_text = "Choose your 1936 opening posture."
	_chip.focus_mode = Control.FOCUS_NONE
	_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chip.visible = false
	_chip.process_mode = Node.PROCESS_MODE_ALWAYS
	_chip.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_chip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_chip.offset_left = -132.0
	_chip.offset_top = -56.0
	_chip.offset_right = -16.0
	_chip.offset_bottom = -16.0
	_chip.pressed.connect(_on_chip_pressed)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_primary_button(_chip)
	add_child(_chip)
	_host.visible = false


func _make_label(node_name: String, size_px: int, color: Color) -> Label:
	var lab := Label.new()
	lab.name = node_name
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.custom_minimum_size = Vector2(CARD_WIDTH - 44.0, 0)
	lab.add_theme_font_size_override("font_size", size_px)
	lab.add_theme_color_override("font_color", color)
	var font := _cinzel()
	if font != null:
		lab.add_theme_font_override("font", font)
	return lab


func _make_button(node_name: String, text: String) -> Button:
	var btn := Button.new()
	btn.name = node_name
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.custom_minimum_size = Vector2(0, 32)
	return btn


func _cinzel() -> Font:
	if ResourceLoader.exists(CINZEL_PATH):
		return load(CINZEL_PATH) as Font
	return null


func _fill_card() -> void:
	var doc: Dictionary = _Domain.country_doc(_tag)
	var nation := str(doc.get("display_name", _tag))
	_title.text = "Opening posture — %s" % nation
	_sub.text = str(doc.get("headline", "Choose a Day-1 industrial, military, or diplomatic posture."))
	for child in _choices_box.get_children():
		_choices_box.remove_child(child)
		child.queue_free()
	var i := 0
	for row in _Domain.choices_for(_tag):
		i += 1
		_choices_box.add_child(_make_choice_row(row, i))


func _make_choice_row(choice: Dictionary, index: int) -> Control:
	var wrap := PanelContainer.new()
	wrap.name = "OpeningChoice_%s" % str(choice.get("id", index))
	wrap.mouse_filter = Control.MOUSE_FILTER_STOP
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel_flat(wrap)
	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", 4)
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	wrap.add_child(inner)
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_bottom", 8)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.add_child(margin)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(col)
	var focus := str(choice.get("focus", "")).capitalize()
	var btn := _make_button("BtnOpeningChoice_%s" % str(choice.get("id", "")), "%s · %s" % [focus, str(choice.get("title", ""))])
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_primary_button(btn)
	var tooltip := _Domain.build_tooltip(choice)
	btn.tooltip_text = tooltip
	var cid := str(choice.get("id", ""))
	btn.pressed.connect(func() -> void: _pick(cid))
	col.add_child(btn)
	var body := _make_label("OpeningChoiceBody_%s" % cid, 12, RetrowaveTheme.TEXT_PRIMARY if typeof(RetrowaveTheme) != TYPE_NIL else Color("#eef2ff"))
	body.text = str(choice.get("summary", ""))
	body.tooltip_text = tooltip
	col.add_child(body)
	return wrap


func _input(event: InputEvent) -> void:
	if not handle_key(event):
		return
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _process(_delta: float) -> void:
	if not _hide_after_release:
		return
	if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_finish_close_hide()


func _on_dimmer_gui(event: InputEvent) -> void:
	if not _open:
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	_decide_later()


func _pick(choice_id: String) -> void:
	if not _open:
		return
	var result: Dictionary = _Domain.apply_choice(_tag, choice_id)
	if not bool(result.get("ok", false)):
		return
	choice_applied.emit(_tag, choice_id)
	_close(false)


func _decide_later() -> void:
	if not _open:
		return
	_Domain.mark_dismissed(_tag)
	_close(true)


func _on_chip_pressed() -> void:
	if _open:
		return
	present(_tag)


func _close(keep_chip: bool) -> void:
	if _closed_emitted and not _open:
		return
	_closed_emitted = true
	_open = false
	set_process_input(false)
	_CloseReleaseSwallow.arm_from(self)
	_release_focus()
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _host != null:
		_hide_after_release = true
		if _dimmer != null:
			_dimmer.modulate = Color(1, 1, 1, 0)
			_dimmer.mouse_filter = Control.MOUSE_FILTER_STOP
		if _card != null:
			_card.visible = false
		set_process(true)
		set_meta("eoa_opening_keep_chip", keep_chip)
	else:
		_release_overlay(keep_chip)
	closed.emit()


func _finish_close_hide() -> void:
	_hide_after_release = false
	var keep := bool(get_meta("eoa_opening_keep_chip", false))
	if has_meta("eoa_opening_keep_chip"):
		remove_meta("eoa_opening_keep_chip")
	_release_overlay(keep)
	set_process(false)


func _release_overlay(keep_chip: bool) -> void:
	if _card != null:
		_card.visible = false
	if _dimmer != null:
		_dimmer.visible = false
		_dimmer.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dimmer.modulate = Color(1, 1, 1, 1)
	if _host != null:
		_host.visible = false
		_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_release_focus()
	if keep_chip:
		_show_chip()
	elif _chip != null:
		_chip.visible = false
		_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _show_chip() -> void:
	layer = LAYER_CHIP
	if _chip == null:
		return
	_chip.visible = true
	_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	_chip.text = "Opening"


func _release_focus() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.gui_release_focus()
		var foc := vp.gui_get_focus_owner()
		if foc != null and is_instance_valid(foc) and is_ancestor_of(foc):
			foc.release_focus()
