# scripts/ui/OpeningDecisionsPanel.gd
## Self-contained Day-1 opening posture card for ITA / GER / JAP.
## Name does not end in Screen/Popup/View so MapViewInput never treats it as a
## sticky map-nav modal after close. Layer 119 while open (above the first-session
## guide); chip drops to 116.
##
## ITA 1936 history briefing (layer 117) used to sit under this card. A leftover
## Begin / briefing-dismiss press hit the dimmer and collapsed ITA to the
## Decide-Later chip. present_when_ready waits out that overlay, and the dimmer
## needs a fresh press+release after an open-frame grace window.
class_name OpeningDecisionsPanel
extends CanvasLayer

signal closed
signal choice_applied(tag: String, choice_id: String)

const _Domain := preload("res://scripts/core/OpeningDecisionsDomain.gd")
const _CloseReleaseSwallow := preload("res://scripts/ui/CloseReleaseSwallow.gd")
const HOST_NAME := "OpeningDecisionsHost"
const LAYER_OPEN := 119
const LAYER_CHIP := 116
const CARD_WIDTH := 572.0
const CINZEL_PATH := "res://assets/fonts/Cinzel-VariableFont_wght.ttf"
const OPEN_GRACE_MSEC := 400
const TOP_BAR_CLEAR := 64.0
const TOAST_SEC := 3.5
const TOAST_FADE_SEC := 0.45
const VIEW_W := 1280.0
const VIEW_H := 800.0


var _tag: String = ""
var _open: bool = false
var _closed_emitted: bool = false
var _hide_after_release: bool = false
var _waiting_present: bool = false
var _pending_tag: String = ""
var _defer_frames: int = 0
var _opened_msec: int = 0
var _dimmer_press_armed: bool = false
var _block_dimmer_until_mouse_up: bool = false
var _toast_left: float = 0.0
var _host: Control
var _dimmer: ColorRect
var _card: PanelContainer
var _chip: Button
var _title: Label
var _sub: Label
var _choices_box: VBoxContainer
var _tip: PanelContainer
var _tip_label: Label
var _toast: PanelContainer
var _toast_label: Label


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
		panel.call("present_when_ready", tag)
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


func is_waiting_to_present() -> bool:
	return _waiting_present


func is_holding_close_release() -> bool:
	return _hide_after_release


func player_tag() -> String:
	return _tag


func set_test_overlay_open(on: bool) -> void:
	set_meta("eoa_test_overlay_open", on)


func skip_open_grace_for_test() -> void:
	_opened_msec = Time.get_ticks_msec() - OPEN_GRACE_MSEC - 1
	_block_dimmer_until_mouse_up = false
	_dimmer_press_armed = false


func toast_is_visible() -> bool:
	return _toast != null and _toast.visible and _toast_left > 0.0


func toast_mouse_filter() -> int:
	if _toast == null:
		return Control.MOUSE_FILTER_IGNORE
	return _toast.mouse_filter


func toast_text() -> String:
	if _toast_label == null:
		return ""
	return _toast_label.text


func tip_is_visible() -> bool:
	return _tip != null and _tip.visible


func modal_global_rect() -> Rect2:
	if not _open:
		return Rect2()
	if _card != null and is_instance_valid(_card) and _card.visible:
		return _card.get_global_rect()
	if _host != null and is_instance_valid(_host) and _host.visible:
		return _host.get_global_rect()
	return Rect2()


func present_when_ready(tag: String) -> void:
	_build()
	_pending_tag = tag.strip_edges().to_upper()
	_waiting_present = true
	# FirstSessionGuide starts the ITA/GER/JAP history briefing on the same
	# boot_closed signal, often AFTER this panel is armed. Wait two process
	# frames so that overlay is visible before we decide to pop the card.
	_defer_frames = 2
	_open = false
	_closed_emitted = false
	if _chip != null:
		_chip.visible = false
		_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _host != null:
		_host.visible = false
		_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)


func present(tag: String) -> void:
	_waiting_present = false
	_pending_tag = ""
	_build()
	_tag = tag.strip_edges().to_upper()
	_closed_emitted = false
	_hide_after_release = false
	_open = true
	_opened_msec = Time.get_ticks_msec()
	_dimmer_press_armed = false
	_block_dimmer_until_mouse_up = Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	layer = LAYER_OPEN
	_fill_card()
	_hide_tip()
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
	_notify_first_session_guide()


func show_chip_only(tag: String) -> void:
	_waiting_present = false
	_pending_tag = ""
	_build()
	_tag = tag.strip_edges().to_upper()
	_open = false
	_closed_emitted = true
	layer = LAYER_CHIP
	_release_overlay(false)
	_show_chip()
	set_process_input(false)
	set_process(_toast_left > 0.0)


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


func intro_overlay_open() -> bool:
	if has_meta("eoa_test_overlay_open"):
		return bool(get_meta("eoa_test_overlay_open"))
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var bp := tree.root.find_child("HistoryBriefingPanel", true, false)
	if bp != null and is_instance_valid(bp):
		if bp.has_method("is_open") and bool(bp.call("is_open")):
			return true
		if bp.has_method("is_holding_close_release") and bool(bp.call("is_holding_close_release")):
			return true
	# FirstSessionGuide sets _briefing_active before the panel is always findable.
	var guide := tree.root.get_node_or_null("FirstSessionGuide")
	if guide != null and is_instance_valid(guide) and bool(guide.get("_briefing_active")):
		return true
	return false


func tooltip_placement(anchor: Rect2, tip_size: Vector2, viewport: Rect2 = Rect2()) -> Rect2:
	var vp := viewport
	if vp.size.x < 1.0 or vp.size.y < 1.0:
		vp = Rect2(0.0, 0.0, VIEW_W, VIEW_H)
	var sz := Vector2(maxf(tip_size.x, 48.0), maxf(tip_size.y, 24.0))
	var placed := RetrowaveTheme.clamp_tooltip_rect(sz, vp, anchor)
	if placed.position.x < 0.5 and placed.position.y < 0.5 and (anchor.position.x > 1.0 or anchor.position.y > 1.0):
		placed.position = Vector2(anchor.position.x, anchor.position.y + maxf(anchor.size.y, 1.0) + 4.0)
	if placed.position.y < TOP_BAR_CLEAR:
		var below := anchor.position.y + maxf(anchor.size.y, 1.0) + 4.0
		if below + placed.size.y <= vp.position.y + vp.size.y:
			placed.position.y = maxf(below, TOP_BAR_CLEAR)
		else:
			placed.position.y = TOP_BAR_CLEAR
	var max_x := vp.position.x + vp.size.x - placed.size.x - 4.0
	var max_y := vp.position.y + vp.size.y - placed.size.y - 4.0
	placed.position.x = clampf(placed.position.x, vp.position.x + 4.0, maxf(max_x, vp.position.x + 4.0))
	placed.position.y = clampf(placed.position.y, TOP_BAR_CLEAR, maxf(max_y, TOP_BAR_CLEAR))
	return placed


func show_choice_tooltip_for_test(choice_id: String) -> Rect2:
	var btn := find_child("BtnOpeningChoice_%s" % choice_id, true, false) as Control
	if btn == null:
		return Rect2()
	_show_tip_for(btn, str(btn.get_meta("eoa_opening_tooltip", "")))
	if _tip == null or not _tip.visible:
		return Rect2()
	return _tip.get_global_rect()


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
	pad.add_theme_constant_override("margin_left", 20)
	pad.add_theme_constant_override("margin_right", 20)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 15)
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card.add_child(pad)
	var box := VBoxContainer.new()
	box.name = "OpeningBody"
	box.add_theme_constant_override("separation", 8)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.add_child(box)
	_title = _make_label("OpeningTitle", 20, RetrowaveTheme.CYAN if typeof(RetrowaveTheme) != TYPE_NIL else Color("#33e6ff"))
	_sub = _make_label("OpeningSub", 14, RetrowaveTheme.TEXT_DIM if typeof(RetrowaveTheme) != TYPE_NIL else Color("#9aa8c7"))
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
	_tip = PanelContainer.new()
	_tip.name = "OpeningChoiceTip"
	_tip.visible = false
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip.z_index = 20
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel_flat(_tip)
	_tip_label = Label.new()
	_tip_label.name = "OpeningChoiceTipLabel"
	_tip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_tip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tip_label.custom_minimum_size = Vector2(308.0, 0)
	_tip_label.add_theme_font_size_override("font_size", 14)
	_tip_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY if typeof(RetrowaveTheme) != TYPE_NIL else Color("#eef2ff"))
	var tip_pad := MarginContainer.new()
	tip_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tip_pad.add_theme_constant_override("margin_left", 10)
	tip_pad.add_theme_constant_override("margin_right", 10)
	tip_pad.add_theme_constant_override("margin_top", 8)
	tip_pad.add_theme_constant_override("margin_bottom", 8)
	tip_pad.add_child(_tip_label)
	_tip.add_child(tip_pad)
	add_child(_tip)
	_toast = PanelContainer.new()
	_toast.name = "OpeningConfirmToast"
	_toast.visible = false
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast.process_mode = Node.PROCESS_MODE_ALWAYS
	_toast.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_toast.offset_left = -286.0
	_toast.offset_right = 286.0
	_toast.offset_top = TOP_BAR_CLEAR + 8.0
	_toast.offset_bottom = TOP_BAR_CLEAR + 79.0
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_info_panel_flat(_toast)
	_toast_label = Label.new()
	_toast_label.name = "OpeningConfirmToastLabel"
	_toast_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.add_theme_font_size_override("font_size", 15)
	_toast_label.add_theme_color_override("font_color", RetrowaveTheme.CYAN if typeof(RetrowaveTheme) != TYPE_NIL else Color("#33e6ff"))
	var toast_pad := MarginContainer.new()
	toast_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	toast_pad.add_theme_constant_override("margin_left", 14)
	toast_pad.add_theme_constant_override("margin_right", 14)
	toast_pad.add_theme_constant_override("margin_top", 10)
	toast_pad.add_theme_constant_override("margin_bottom", 10)
	toast_pad.add_child(_toast_label)
	_toast.add_child(toast_pad)
	add_child(_toast)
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
	btn.custom_minimum_size = Vector2(0, 35)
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
	btn.set_meta("eoa_opening_tooltip", tooltip)
	wrap.set_meta("eoa_opening_tooltip", tooltip)
	var cid := str(choice.get("id", ""))
	btn.pressed.connect(func() -> void: _pick(cid))
	btn.mouse_entered.connect(func() -> void: _show_tip_for(btn, tooltip))
	btn.mouse_exited.connect(_hide_tip)
	wrap.mouse_entered.connect(func() -> void: _show_tip_for(wrap, tooltip))
	wrap.mouse_exited.connect(_hide_tip)
	col.add_child(btn)
	var body := _make_label("OpeningChoiceBody_%s" % cid, 13, RetrowaveTheme.TEXT_PRIMARY if typeof(RetrowaveTheme) != TYPE_NIL else Color("#eef2ff"))
	body.text = str(choice.get("summary", ""))
	col.add_child(body)
	return wrap


func _show_tip_for(anchor_ctl: Control, text: String) -> void:
	if _tip == null or _tip_label == null or not _open:
		return
	var body := text.strip_edges()
	if body.is_empty():
		_hide_tip()
		return
	_tip_label.text = body
	_tip.visible = true
	_tip.reset_size()
	var sz := _tip.get_combined_minimum_size()
	if sz.x < 48.0:
		sz.x = 280.0
	if sz.y < 24.0:
		sz.y = 48.0
	var vp := Rect2(0.0, 0.0, VIEW_W, VIEW_H)
	var tree_vp := get_viewport()
	if tree_vp != null:
		var vis := tree_vp.get_visible_rect()
		if vis.size.x >= 1.0 and vis.size.y >= 1.0:
			vp = vis
	var anc := Rect2(Vector2(120.0, 180.0), Vector2(400.0, 36.0))
	if anchor_ctl != null and is_instance_valid(anchor_ctl):
		anc = anchor_ctl.get_global_rect()
	# CanvasLayer engine PopupTooltips report (0,0). If the button rect is
	# still origin, fall back to the cursor so the custom tip never pins there.
	if anc.position.x < 0.5 and anc.position.y < 0.5:
		var mouse := Vector2.ZERO
		if tree_vp != null:
			mouse = tree_vp.get_mouse_position()
		if mouse.x > 1.0 or mouse.y > TOP_BAR_CLEAR:
			anc = Rect2(mouse + Vector2(12.0, 16.0), Vector2(24.0, 24.0))
		else:
			anc = Rect2(Vector2(120.0, 180.0), Vector2(400.0, 36.0))
	var placed := tooltip_placement(anc, sz, vp)
	_tip.global_position = placed.position
	_tip.size = placed.size
	_tip.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _hide_tip() -> void:
	if _tip != null:
		_tip.visible = false


func _show_confirm_toast(choice: Dictionary) -> void:
	if _toast == null or _toast_label == null:
		return
	_toast_label.text = _Domain.confirm_line(choice)
	_toast.visible = true
	_toast.modulate = Color(1, 1, 1, 1)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_left = TOAST_SEC
	set_process(true)


func _input(event: InputEvent) -> void:
	if not handle_key(event):
		return
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _process(delta: float) -> void:
	if _waiting_present:
		_try_flush_pending()
	if _block_dimmer_until_mouse_up and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_block_dimmer_until_mouse_up = false
		_dimmer_press_armed = false
		_opened_msec = Time.get_ticks_msec()
	if _hide_after_release and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_finish_close_hide()
	if _toast_left > 0.0:
		_toast_left -= delta
		if _toast != null:
			if _toast_left <= 0.0:
				_toast.visible = false
				_toast_left = 0.0
			elif _toast_left < TOAST_FADE_SEC:
				var a := clampf(_toast_left / TOAST_FADE_SEC, 0.0, 1.0)
				_toast.modulate = Color(1, 1, 1, a)
	if not _open and not _waiting_present and not _hide_after_release and _toast_left <= 0.0:
		set_process(false)


func _try_flush_pending() -> void:
	if not _waiting_present:
		return
	if _defer_frames > 0:
		_defer_frames -= 1
		return
	if intro_overlay_open():
		return
	var tag := _pending_tag
	_waiting_present = false
	_pending_tag = ""
	present(tag)


func _on_dimmer_gui(event: InputEvent) -> void:
	if not _open:
		return
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if _block_dimmer_until_mouse_up:
		return
	if Time.get_ticks_msec() - _opened_msec < OPEN_GRACE_MSEC:
		return
	if mb.pressed:
		_dimmer_press_armed = true
		return
	if not _dimmer_press_armed:
		return
	_dimmer_press_armed = false
	_decide_later()


func _pick(choice_id: String) -> void:
	if not _open:
		return
	var choice := _Domain.choice_by_id(_tag, choice_id)
	var result: Dictionary = _Domain.apply_choice(_tag, choice_id)
	if not bool(result.get("ok", false)):
		return
	choice_applied.emit(_tag, choice_id)
	_Domain.recenter_camera_after_choice(_tag, choice_id)
	_show_confirm_toast(choice)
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
	_waiting_present = false
	_dimmer_press_armed = false
	set_process_input(false)
	_hide_tip()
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
	_notify_first_session_guide()


func _finish_close_hide() -> void:
	_hide_after_release = false
	var keep := bool(get_meta("eoa_opening_keep_chip", false))
	if has_meta("eoa_opening_keep_chip"):
		remove_meta("eoa_opening_keep_chip")
	_release_overlay(keep)
	_notify_first_session_guide()
	if _toast_left <= 0.0:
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


func _notify_first_session_guide() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var guide := tree.root.get_node_or_null("FirstSessionGuide")
	if guide != null and is_instance_valid(guide) and guide.has_method("refresh_after_blocking_modal"):
		guide.call("refresh_after_blocking_modal")


func _release_focus() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.gui_release_focus()
		var foc := vp.gui_get_focus_owner()
		if foc != null and is_instance_valid(foc) and is_ancestor_of(foc):
			foc.release_focus()
