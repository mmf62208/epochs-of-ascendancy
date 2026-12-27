# scripts/ui/tutorial/HistoryBriefingPanel.gd
## Paper-and-ink caption plate plus a private map overlay. Presentation only.
class_name HistoryBriefingPanel
extends CanvasLayer

signal closed

const LAYER := 117
const PAPER := Color("#F6F0E2")
const INK := Color("#1E1A18")
const PAPER_DARK := Color("#1E1A18")
const INK_DARK := Color("#F6F0E2")
const MARK := Color("#F6F0E2")
const MARK_EDGE := Color("#1E1A18")
const AUTO_S := 8.0
const TOP_CLEAR := 72.0

var _doc: Dictionary = {}
var _beats: Array = []
var _index: int = 0
var _open: bool = false
var _confirming: bool = false
var _closed_emitted: bool = false
var _auto: bool = false
var _auto_left: float = AUTO_S
var _built: bool = false
var _dark: bool = false
var _host: Control
var _ink: Control
var _plate: PanelContainer
var _title: Label
var _caption: Label
var _now: Label
var _note: Label
var _confirm: Control
var _auto_btn: CheckButton
## Fix Round 1: a click that closes the briefing must not reach the map.
## While the closing left button is still down, the full-rect ink blocker stays
## up (invisible) and eats the release; it hides once the button is up.
var _hide_after_release: bool = false


class MapInk extends Control:
	var host: HistoryBriefingPanel

	func _draw() -> void:
		if host != null:
			host.paint_on(self)


func _ready() -> void:
	_build()


func is_open() -> bool:
	return _open


func beat_index() -> int:
	return _index


func open_document(doc: Dictionary) -> void:
	_build()
	_doc = doc
	_beats = []
	var raw: Variant = doc.get("beats", [])
	if raw is Array:
		_beats = raw as Array
	_index = 0
	_confirming = false
	_closed_emitted = false
	_hide_after_release = false
	if _plate != null:
		_plate.visible = true
	if _ink != null:
		_ink.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_open = true
	_auto = false
	_auto_left = AUTO_S
	if _auto_btn != null:
		_auto_btn.button_pressed = false
	if _confirm != null:
		_confirm.visible = false
		_confirm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if _host != null:
		_host.visible = true
	set_process(true)
	set_process_input(true)
	_apply_plate()
	_show_beat(false)


## True only when this panel consumed the key. Space, 1–4, and Ctrl+S pass through.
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
		if _confirming:
			_keep_going()
		else:
			_ask_skip()
		return true
	if code == KEY_ENTER or code == KEY_KP_ENTER:
		if _confirming:
			return true
		_advance()
		return true
	return false


func on_map_click() -> void:
	if not _open or _confirming:
		return
	_advance()


## True while the closed briefing still holds its blocker for the closing release.
func is_holding_close_release() -> bool:
	return _hide_after_release


func paint_on(ink: Control) -> void:
	if not _open or _index < 0 or _index >= _beats.size():
		return
	var beat_v: Variant = _beats[_index]
	if typeof(beat_v) != TYPE_DICTIONARY:
		return
	var beat: Dictionary = beat_v
	var fx_v: Variant = beat.get("fx", [])
	if typeof(fx_v) != TYPE_ARRAY:
		return
	var tag := _player_tag()
	for fx_raw in fx_v as Array:
		if typeof(fx_raw) != TYPE_DICTIONARY:
			continue
		var fx: Dictionary = fx_raw
		var kind := str(fx.get("kind", "")).strip_edges()
		if kind == "fleet":
			_paint_fleet(ink, tag)
			continue
		var pts: Array[Vector2] = _fx_points(fx)
		if pts.is_empty():
			continue
		if kind == "glow":
			for p in pts:
				_paint_glow(ink, p)
		elif kind == "stripe":
			for p in pts:
				_paint_stripe(ink, p)
		elif kind == "dashed":
			_paint_dashed(ink, pts)
		elif kind == "shift":
			_paint_shift(ink, pts)
		elif kind == "badge":
			for pid_p in _fx_ids(fx):
				_paint_badge(ink, pid_p[0], pid_p[1])
		else:
			for p2 in pts:
				_paint_pin(ink, p2, MARK)


func _build() -> void:
	if _built:
		return
	_built = true
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = LAYER
	_host = Control.new()
	_host.name = "BriefingHost"
	_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_host.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_host)
	var ink := MapInk.new()
	ink.name = "BriefingInk"
	ink.host = self
	ink.set_anchors_preset(Control.PRESET_FULL_RECT)
	ink.offset_top = TOP_CLEAR
	ink.mouse_filter = Control.MOUSE_FILTER_STOP
	ink.process_mode = Node.PROCESS_MODE_ALWAYS
	ink.gui_input.connect(_on_ink_input)
	ink.resized.connect(func() -> void: ink.queue_redraw())
	_host.add_child(ink)
	_ink = ink
	_plate = PanelContainer.new()
	_plate.name = "BriefingPlate"
	_plate.process_mode = Node.PROCESS_MODE_ALWAYS
	_plate.mouse_filter = Control.MOUSE_FILTER_STOP
	_plate.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	_plate.offset_left = -260.0
	_plate.offset_right = 260.0
	_plate.offset_bottom = -12.0
	_plate.offset_top = -220.0
	_host.add_child(_plate)
	var box := VBoxContainer.new()
	box.name = "BriefingText"
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	_plate.add_child(box)
	_title = _make_label("Title", 18)
	_caption = _make_label("Caption", 15)
	_now = _make_label("NowLine", 15)
	_note = _make_label("MapNote", 14)
	box.add_child(_title)
	box.add_child(_caption)
	box.add_child(_now)
	box.add_child(_note)
	var row := HBoxContainer.new()
	row.name = "BriefingButtons"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	var back := _make_button("BtnBriefingBack", "Back")
	back.pressed.connect(_on_back)
	var next := _make_button("BtnBriefingNext", "Next")
	next.pressed.connect(_advance)
	var skip := _make_button("BtnBriefingSkip", "Skip briefing")
	skip.pressed.connect(_close)
	_auto_btn = CheckButton.new()
	_auto_btn.name = "BtnBriefingAuto"
	_auto_btn.text = "Auto"
	_auto_btn.focus_mode = Control.FOCUS_NONE
	_auto_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_auto_btn.process_mode = Node.PROCESS_MODE_ALWAYS
	_auto_btn.button_pressed = false
	_auto_btn.tooltip_text = "Advance every 8 seconds. Off by default."
	_auto_btn.toggled.connect(_on_auto)
	row.add_child(back)
	row.add_child(next)
	row.add_child(skip)
	row.add_child(_auto_btn)
	_confirm = Control.new()
	_confirm.name = "BriefingConfirm"
	_confirm.set_anchors_preset(Control.PRESET_FULL_RECT)
	_confirm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_confirm.visible = false
	_confirm.process_mode = Node.PROCESS_MODE_ALWAYS
	_host.add_child(_confirm)
	var dim := ColorRect.new()
	dim.color = Color(0.08, 0.07, 0.06, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_confirm.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_confirm.add_child(center)
	var ask := PanelContainer.new()
	ask.custom_minimum_size = Vector2(420, 0)
	ask.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(ask)
	var ask_box := VBoxContainer.new()
	ask_box.add_theme_constant_override("separation", 10)
	ask.add_child(ask_box)
	var q := _make_label("BriefingConfirmQuestion", 16)
	q.text = "Skip the history briefing?"
	ask_box.add_child(q)
	var ask_row := HBoxContainer.new()
	ask_row.alignment = BoxContainer.ALIGNMENT_CENTER
	ask_row.add_theme_constant_override("separation", 12)
	ask_box.add_child(ask_row)
	var yes := _make_button("BtnBriefingConfirmSkip", "Skip")
	yes.pressed.connect(_close)
	var no := _make_button("BtnBriefingConfirmKeep", "Keep going")
	no.pressed.connect(_keep_going)
	ask_row.add_child(yes)
	ask_row.add_child(no)
	_apply_plate()
	_host.visible = false
	set_process(false)
	set_process_input(false)


func _make_label(node_name: String, size_px: int) -> Label:
	var lab := Label.new()
	lab.name = node_name
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lab.custom_minimum_size = Vector2(448, 0)
	lab.add_theme_font_size_override("font_size", size_px)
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


func _process(delta: float) -> void:
	if _hide_after_release:
		if not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
			_finish_close_hide()
		return
	if not _open or not _auto or _confirming:
		return
	_auto_left -= delta
	if _auto_left > 0.0:
		return
	_auto_left = AUTO_S
	_advance()


func _input(event: InputEvent) -> void:
	if not handle_key(event):
		return
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _on_ink_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if mb.button_index != MOUSE_BUTTON_LEFT or not mb.pressed:
		return
	if _confirming:
		return
	_advance()


func _on_back() -> void:
	if not _open or _confirming or _index <= 0:
		return
	_index -= 1
	_auto_left = AUTO_S
	_show_beat(false)


func _on_auto(on: bool) -> void:
	_auto = on
	_auto_left = AUTO_S


func _advance() -> void:
	if not _open or _confirming:
		return
	if _beats.is_empty() or _index >= _beats.size() - 1:
		_close()
		return
	_index += 1
	_auto_left = AUTO_S
	_play_tick()
	_show_beat(true)


func _ask_skip() -> void:
	if not _open:
		return
	_confirming = true
	if _confirm != null:
		_confirm.visible = true
		_confirm.mouse_filter = Control.MOUSE_FILTER_STOP


func _keep_going() -> void:
	_confirming = false
	if _confirm != null:
		_confirm.visible = false
		_confirm.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _close() -> void:
	if _closed_emitted:
		return
	_closed_emitted = true
	_open = false
	_confirming = false
	_auto = false
	if _confirm != null:
		_confirm.visible = false
		_confirm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Next / Skip fire on button-down (ACTION_MODE_BUTTON_PRESS). If the
	# overlay hid now, the matching release would land on the map and pick a
	# province or unit. Keep the blocker up until that button is released.
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT) and _host != null:
		_hide_after_release = true
		if _ink != null:
			_ink.modulate = Color(1.0, 1.0, 1.0, 0.0)
			_ink.mouse_filter = Control.MOUSE_FILTER_STOP
		if _plate != null:
			_plate.visible = false
		set_process(true)
	else:
		_finish_close_hide()
	set_process_input(false)
	closed.emit()


## Return-to-Title / session reset: hide immediately. Do not wait for a leftover
## mouse-up, and do not emit `closed` (the guide already dropped `_briefing_active`).
func force_dismiss() -> void:
	_hide_after_release = false
	_open = false
	_confirming = false
	_auto = false
	_closed_emitted = true
	if _confirm != null:
		_confirm.visible = false
		_confirm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_finish_close_hide()
	set_process_input(false)


func _finish_close_hide() -> void:
	_hide_after_release = false
	if _host != null:
		_host.visible = false
	if _plate != null:
		_plate.visible = true
	if _ink != null:
		_ink.modulate = Color(1.0, 1.0, 1.0, 1.0)
	set_process(false)


func _show_beat(framed: bool) -> void:
	if _title == null:
		return
	var scenario_v: Variant = _doc.get("scenario", {})
	var scenario: Dictionary = scenario_v if scenario_v is Dictionary else {}
	var shown := str(scenario.get("display_name", "")).strip_edges()
	if shown.is_empty():
		_title.text = "1 January 1936"
	else:
		_title.text = "%s, 1 January 1936" % shown
	var beat: Dictionary = {}
	if _index >= 0 and _index < _beats.size() and typeof(_beats[_index]) == TYPE_DICTIONARY:
		beat = _beats[_index]
	_caption.text = str(beat.get("caption", ""))
	_now.text = "Now: %s" % str(beat.get("now", ""))
	var note := str(_doc.get("map_note", ""))
	var scenario_v2: Variant = _doc.get("scenario", {})
	var player_tag := ""
	if scenario_v2 is Dictionary:
		player_tag = str((scenario_v2 as Dictionary).get("player_tag", "")).strip_edges().to_upper()
	if player_tag == "ITA" and "are being corrected" in note:
		note = ""
	var show_note := bool(beat.get("map_note", false)) or _index == _beats.size() - 1
	_note.visible = show_note and not note.is_empty()
	_note.text = note
	_fit_plate()
	if framed or _index >= 0:
		_frame_camera(beat)
	if _ink != null:
		_ink.queue_redraw()


func _fit_plate() -> void:
	if _plate == null:
		return
	var ms := _plate.get_combined_minimum_size()
	var h := maxf(ms.y + 16.0, 140.0)
	_plate.offset_bottom = -12.0
	_plate.offset_top = -12.0 - h


func _apply_plate() -> void:
	_dark = _use_dark()
	var bg := PAPER_DARK if _dark else PAPER
	var fg := INK_DARK if _dark else INK
	if _plate != null:
		var style := StyleBoxFlat.new()
		style.bg_color = bg
		style.border_color = fg
		style.set_border_width_all(2)
		style.set_corner_radius_all(2)
		style.content_margin_left = 16
		style.content_margin_right = 16
		style.content_margin_top = 12
		style.content_margin_bottom = 12
		_plate.add_theme_stylebox_override("panel", style)
	for lab in [_title, _caption, _now, _note]:
		if lab != null:
			lab.add_theme_color_override("font_color", fg)
	_style_buttons(bg, fg)
	var confirm_panel := _confirm.get_child(1).get_child(0) if _confirm != null and _confirm.get_child_count() > 1 else null
	if confirm_panel is PanelContainer:
		var ask_style := StyleBoxFlat.new()
		ask_style.bg_color = bg
		ask_style.border_color = fg
		ask_style.set_border_width_all(2)
		ask_style.content_margin_left = 16
		ask_style.content_margin_right = 16
		ask_style.content_margin_top = 14
		ask_style.content_margin_bottom = 14
		(confirm_panel as PanelContainer).add_theme_stylebox_override("panel", ask_style)


func _style_buttons(bg: Color, fg: Color) -> void:
	var nodes: Array[Button] = []
	if _host == null:
		return
	for n in _host.find_children("*", "Button", true, false):
		if n is Button:
			nodes.append(n as Button)
	var fill := bg.darkened(0.06) if not _dark else bg.lightened(0.12)
	for btn in nodes:
		var normal := StyleBoxFlat.new()
		normal.bg_color = fill
		normal.border_color = fg
		normal.set_border_width_all(1)
		normal.set_corner_radius_all(2)
		normal.content_margin_left = 10
		normal.content_margin_right = 10
		normal.content_margin_top = 4
		normal.content_margin_bottom = 4
		btn.add_theme_stylebox_override("normal", normal)
		btn.add_theme_stylebox_override("hover", normal)
		btn.add_theme_stylebox_override("pressed", normal)
		btn.add_theme_stylebox_override("focus", normal)
		btn.add_theme_color_override("font_color", fg)
		btn.add_theme_color_override("font_hover_color", fg)
		btn.add_theme_font_size_override("font_size", 14)
	if _auto_btn != null:
		_auto_btn.add_theme_color_override("font_color", fg)
		_auto_btn.add_theme_font_size_override("font_size", 14)


func _use_dark() -> bool:
	var raw := OS.get_environment("EOA_BRIEFING_PLATE").strip_edges().to_lower()
	if raw == "dark":
		return true
	if raw == "light":
		return false
	if DisplayServer.get_name() == "headless":
		return false
	if DisplayServer.has_method("is_dark_mode"):
		return bool(DisplayServer.is_dark_mode())
	return false


func _is_italy_briefing() -> bool:
	var scen: Variant = _doc.get("scenario", {})
	if scen is Dictionary:
		return str((scen as Dictionary).get("player_tag", "")).strip_edges().to_upper() == "ITA"
	return false


func _italy_homeland_bounds() -> Dictionary:
	## Frame mainland Italy (Alps) through Sicily, Malta & Sardinia centered around ~41.8N, 12.6E.
	var min_p := Vector2(INF, INF)
	var max_p := Vector2(-INF, -INF)
	var n := 0
	var roma := MapManager.get_province_centroid(710963)
	var provs: Variant = null
	if MapManager.has_method("get_all_provinces"):
		provs = MapManager.call("get_all_provinces")
	elif "_provinces" in MapManager:
		provs = MapManager.get("_provinces")
	elif "provinces" in MapManager:
		provs = MapManager.get("provinces")
	if provs is Dictionary:
		for pid_v in (provs as Dictionary).keys():
			var pid := int(pid_v)
			if pid >= 900000:
				continue
			var p: Variant = (provs as Dictionary)[pid_v]
			if p == null or not (p is Object) or bool(p.get("is_sea")):
				continue
			var own := str(p.get("owner_tag")).strip_edges().to_upper()
			var pname := str(p.get("name")).strip_edges().to_lower()
			if own != "ITA" and pname != "malta":
				continue
			var c: Vector2 = MapManager.get_province_centroid(pid)
			if c == Vector2.ZERO:
				continue
			# Restrict to Italian peninsula + Sicily/Sardinia/Malta (excludes Libya).
			if roma != Vector2.ZERO and c.distance_to(roma) > 420.0:
				continue
			n += 1
			min_p.x = minf(min_p.x, c.x)
			min_p.y = minf(min_p.y, c.y)
			max_p.x = maxf(max_p.x, c.x)
			max_p.y = maxf(max_p.y, c.y)
	if n < 2:
		return {}
	var bounds := Rect2(min_p, max_p - min_p)
	var pad_y := maxf(bounds.size.y * 0.08, 18.0)
	var pad_x := maxf(bounds.size.x * 0.10, 18.0)
	bounds = bounds.grow_individual(pad_x, pad_y, pad_x, pad_y)
	var center := bounds.get_center()
	return {"bounds": bounds, "center": center}


func _frame_camera(beat: Dictionary) -> void:
	var mr := _map_renderer()
	if mr == null:
		return
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province_centroid"):
		return
	var cam_v: Variant = beat.get("camera", {})
	if typeof(cam_v) != TYPE_DICTIONARY:
		return
	var is_ita := _is_italy_briefing()
	var bounds := Rect2()
	var center := Vector2.ZERO
	var use_ita_wide := is_ita and (_index == 0 or str(beat.get("id", "")) == "adriatic")
	if use_ita_wide:
		var ita_frame := _italy_homeland_bounds()
		if not ita_frame.is_empty():
			bounds = ita_frame["bounds"] as Rect2
			center = ita_frame["center"] as Vector2
	if bounds.size.x <= 0.0:
		var ids: Array = _province_ids((cam_v as Dictionary).get("provinces", []))
		var min_p := Vector2(INF, INF)
		var max_p := Vector2(-INF, -INF)
		var n := 0
		for pid_v in ids:
			var c: Vector2 = MapManager.get_province_centroid(int(pid_v))
			if c == Vector2.ZERO:
				continue
			n += 1
			min_p.x = minf(min_p.x, c.x)
			min_p.y = minf(min_p.y, c.y)
			max_p.x = maxf(max_p.x, c.x)
			max_p.y = maxf(max_p.y, c.y)
		if n == 0:
			return
		bounds = Rect2(min_p, max_p - min_p)
		if bounds.size.x < 8.0 or bounds.size.y < 8.0:
			bounds = bounds.grow(48.0)
		center = bounds.get_center()
	var cam := _camera()
	var fill_ratio := 0.55
	if use_ita_wide and cam != null and cam.get_viewport() != null:
		var vp_h_wide := cam.get_viewport().get_visible_rect().size.y
		var usable_h := maxf(240.0, vp_h_wide - 96.0 - 140.0)
		fill_ratio = clampf((usable_h * 0.92) / maxf(vp_h_wide, 1.0), 0.52, 0.78)
	# MapRenderer.fit_camera_to_bounds returns early while the inspector-Close
	# camera lock is set, so a replay after closing a province card changed the
	# text but never panned. Use the public fit when it is free; otherwise frame
	# the same way here and move the lock to the new pose so MapRenderer's
	# per-frame reassert holds the briefing framing instead of snapping back.
	var locked := "_close_camera_locked" in mr and bool(mr.get("_close_camera_locked"))
	if not locked and mr.has_method("fit_camera_to_bounds"):
		mr.call("fit_camera_to_bounds", bounds, center, fill_ratio)
	elif cam != null:
		_fit_camera_direct(mr, cam, bounds, center, fill_ratio)
	else:
		return
	if cam == null or cam.zoom.y <= 0.001:
		return
	# Cap Italy wide opening at zoom <= 1.25 (other ITA briefing stops <= 1.85).
	var ita_z_cap := 1.25 if use_ita_wide else 1.85
	if is_ita and cam.zoom.x > ita_z_cap:
		cam.zoom = Vector2(ita_z_cap, ita_z_cap)
	var vp_h := 720.0
	if cam.get_viewport() != null:
		vp_h = cam.get_viewport().get_visible_rect().size.y
	if use_ita_wide:
		# Center vertically in usable band [96, vp_h - 140] so Alps -> Sicily + Malta fit cleanly.
		var band_mid := (96.0 + (vp_h - 140.0)) * 0.5
		var offset_px := (vp_h * 0.5) - band_mid
		cam.global_position.y += offset_px / cam.zoom.y
	else:
		cam.global_position.y += (vp_h * 0.18) / cam.zoom.y
	if "_close_camera_locked" in mr and bool(mr.get("_close_camera_locked")):
		mr.set("_close_camera_lock_pos", cam.global_position)
		mr.set("_close_camera_lock_zoom", cam.zoom)
	if mr.has_method("_sync_unit_counter_paint"):
		mr.call("_sync_unit_counter_paint", cam.zoom.x)


## Same framing as MapRenderer.fit_camera_to_bounds (fill 0.55, clamped zoom).
func _fit_camera_direct(mr: Node, cam: Camera2D, bounds: Rect2, center: Vector2, fill_ratio: float) -> void:
	if bounds.size.x <= 0.0:
		return
	var min_z := float(mr.get("min_zoom")) if "min_zoom" in mr else 0.06
	var max_z := float(mr.get("max_zoom")) if "max_zoom" in mr else 8.0
	var vp := Vector2(1280.0, 720.0)
	if cam.get_viewport() != null:
		vp = cam.get_viewport().get_visible_rect().size
	var z := min_z
	if bounds.size.y > 0.0 and vp.x > 0.0:
		z = clampf(minf(vp.x * fill_ratio / bounds.size.x, vp.y * fill_ratio / bounds.size.y), min_z, max_z)
	cam.zoom = Vector2(z, z)
	cam.global_position = center
	if "_close_camera_locked" in mr:
		# Re-base the Close lock on the briefing pose (after the caller's
		# downward nudge the caller refreshes it again).
		mr.set("_close_camera_lock_pos", cam.global_position)
		mr.set("_close_camera_lock_zoom", cam.zoom)


func _map_renderer() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var mr := tree.get_first_node_in_group("map_renderer")
	if mr != null:
		return mr
	if tree.root == null:
		return null
	return tree.root.find_child("MapRenderer", true, false)


func _camera() -> Camera2D:
	var mr := _map_renderer()
	if mr != null and mr.get_viewport() != null:
		var from_map := mr.get_viewport().get_camera_2d()
		if from_map != null:
			return from_map
	var vp := get_viewport()
	if vp == null:
		return null
	return vp.get_camera_2d()


func _player_tag() -> String:
	var scenario_v: Variant = _doc.get("scenario", {})
	if scenario_v is Dictionary:
		return str((scenario_v as Dictionary).get("player_tag", "")).strip_edges().to_upper()
	return ""


func _province_ids(raw: Variant) -> Array:
	var out: Array = []
	if typeof(raw) != TYPE_ARRAY:
		return out
	for row_v in raw as Array:
		if typeof(row_v) != TYPE_DICTIONARY:
			continue
		var pid := int((row_v as Dictionary).get("id", 0))
		if pid > 0:
			out.append(pid)
	return out


func _fx_ids(fx: Dictionary) -> Array:
	var out: Array = []
	var raw: Variant = fx.get("provinces", [])
	if typeof(raw) != TYPE_ARRAY:
		return out
	for row_v in raw as Array:
		if typeof(row_v) != TYPE_DICTIONARY:
			continue
		var pid := int((row_v as Dictionary).get("id", 0))
		if pid <= 0:
			continue
		var pt := _screen_point(pid)
		if not _in_frame(pt):
			continue
		out.append([pid, pt])
	return out


func _fx_points(fx: Dictionary) -> Array[Vector2]:
	var out: Array[Vector2] = []
	for pair in _fx_ids(fx):
		out.append(pair[1] as Vector2)
	return out


func _screen_point(pid: int) -> Vector2:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL:
		return Vector2.INF
	if not MapManager.has_method("get_province_centroid"):
		return Vector2.INF
	var world: Vector2 = MapManager.get_province_centroid(pid)
	if world == Vector2.ZERO:
		return Vector2.INF
	var cam := _camera()
	if cam == null:
		return Vector2.INF
	var screen: Vector2 = cam.get_canvas_transform() * world
	if _ink == null:
		return screen
	return screen - _ink.global_position


func _in_frame(p: Vector2) -> bool:
	if p.x > 1.0e8 or p.y > 1.0e8:
		return false
	if _ink == null:
		return false
	var sz := _ink.size
	if sz.x < 8.0 or sz.y < 8.0:
		return false
	return Rect2(Vector2.ZERO, sz).grow(24.0).has_point(p)


func _paint_glow(c: CanvasItem, p: Vector2) -> void:
	var rect := Rect2(p - Vector2(18, 14), Vector2(36, 28))
	c.draw_rect(rect, Color(MARK.r, MARK.g, MARK.b, 0.28), true)
	c.draw_rect(rect, MARK_EDGE, false, 2.0)


func _paint_pin(c: CanvasItem, p: Vector2, col: Color) -> void:
	var diamond := PackedVector2Array([
		p + Vector2(0, -12),
		p + Vector2(8, -2),
		p + Vector2(0, 6),
		p + Vector2(-8, -2),
	])
	c.draw_colored_polygon(diamond, col)
	c.draw_line(p + Vector2(0, 6), p + Vector2(0, 18), MARK_EDGE, 2.0)


func _paint_stripe(c: CanvasItem, p: Vector2) -> void:
	var rect := Rect2(p - Vector2(20, 14), Vector2(40, 28))
	c.draw_rect(rect, Color(0.35, 0.28, 0.18, 0.22), true)
	var x := rect.position.x
	while x < rect.end.x:
		c.draw_line(Vector2(x, rect.position.y), Vector2(x + 10.0, rect.end.y), MARK_EDGE, 1.0)
		x += 6.0
	c.draw_rect(rect, MARK_EDGE, false, 1.5)


func _paint_dashed(c: CanvasItem, pts: Array[Vector2]) -> void:
	var i := 0
	while i < pts.size():
		_paint_pin(c, pts[i], MARK)
		if i + 1 < pts.size():
			_draw_dashed(c, pts[i], pts[i + 1])
		i += 1


func _paint_shift(c: CanvasItem, pts: Array[Vector2]) -> void:
	var i := 0
	while i < pts.size():
		var p: Vector2 = pts[i]
		c.draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), MARK, true)
		c.draw_rect(Rect2(p - Vector2(5, 5), Vector2(10, 10)), MARK_EDGE, false, 1.5)
		if i + 1 < pts.size():
			c.draw_line(p, pts[i + 1], MARK_EDGE, 2.0)
		i += 1


func _paint_badge(c: CanvasItem, pid: int, p: Vector2) -> void:
	var col := _badge_color(_owner_of(pid, _player_tag()))
	c.draw_circle(p, 8.0, col)
	c.draw_arc(p, 11.0, 0.0, TAU, 24, MARK_EDGE, 2.0)


func _paint_fleet(c: CanvasItem, tag: String) -> void:
	var pid := _fleet_station(tag)
	if pid <= 0:
		return
	var p := _screen_point(pid)
	if not _in_frame(p):
		return
	_paint_badge(c, pid, p)


func _fleet_station(tag: String) -> int:
	if tag.is_empty() or typeof(LeaderManager) == TYPE_NIL:
		return 0
	if not LeaderManager.has_method("get_formations_for_country"):
		return 0
	var rows: Array = LeaderManager.get_formations_for_country(tag)
	for row in rows:
		if row == null:
			continue
		var kind := str(row.get("formation_type")).strip_edges()
		if kind != "fleet" and kind != "task_force" and kind != "ship":
			continue
		var pid := int(row.get("stationed_province_id"))
		if pid > 0:
			return pid
	return 0


func _owner_of(pid: int, fallback: String) -> String:
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province_owner"):
		return fallback
	var own := str(MapManager.get_province_owner(pid)).strip_edges().to_upper()
	if own.is_empty():
		return fallback
	return own


func _badge_color(tag: String) -> Color:
	match tag:
		"GER":
			return Color(0.45, 0.40, 0.36)
		"JAP":
			return Color(0.48, 0.36, 0.34)
		"ITA":
			return Color(0.40, 0.46, 0.36)
		"ENG":
			return Color(0.34, 0.40, 0.48)
		"CHI":
			return Color(0.48, 0.44, 0.32)
		_:
			return Color(0.40, 0.38, 0.36)


func _draw_dashed(c: CanvasItem, a: Vector2, b: Vector2) -> void:
	var delta := b - a
	var length := delta.length()
	if length < 2.0:
		return
	var dir := delta / length
	var t := 0.0
	var on := true
	while t < length:
		var t2 := minf(t + 10.0, length)
		if on:
			c.draw_line(a + dir * t, a + dir * t2, MARK_EDGE, 2.0)
		on = not on
		t = t2


func _play_tick() -> void:
	if typeof(AudioManager) == TYPE_NIL:
		return
	if AudioManager.has_method("has_audio") and not bool(AudioManager.call("has_audio", "tutorial_step")):
		return
	if AudioManager.has_method("play"):
		AudioManager.play("tutorial_step")
