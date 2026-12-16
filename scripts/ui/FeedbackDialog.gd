# scripts/ui/FeedbackDialog.gd
## Send-feedback dialog. Child of the menu root. Does not pause or unpause the clock.
class_name FeedbackDialog
extends Control

const _Domain := preload("res://scripts/core/FeedbackDomain.gd")

var _note: TextEdit
var _shot: CheckBox
var _log: CheckBox
var _status: Label
var _send: Button
var _open_folder: Button
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	z_index = 50
	_build()
	var session := get_node_or_null("/root/FeedbackSession")
	if session != null and session.has_method("note_event"):
		session.call("note_event", "dialog:feedback")
	_refresh_send_gate()


func _build() -> void:
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)
	var panel := PanelContainer.new()
	panel.name = "FeedbackPanel"
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(520, 480)
	panel.size = Vector2(520, 520)
	var vp := Vector2(960, 680)
	if get_viewport() != null:
		vp = get_viewport().get_visible_rect().size
	panel.position = Vector2(maxf(8.0, (vp.x - 520.0) * 0.5), maxf(8.0, (vp.y - 520.0) * 0.5))
	var style := StyleBoxFlat.new()
	style.bg_color = RetrowaveTheme.BG_PANEL
	style.border_color = RetrowaveTheme.CYAN
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 14
	style.content_margin_bottom = 14
	panel.add_theme_stylebox_override("panel", style)
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)
	var title := Label.new()
	title.name = "FeedbackTitle"
	title.text = _Domain.TITLE
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_title(title, RetrowaveTheme.CYAN)
	box.add_child(title)
	var prompt := Label.new()
	prompt.name = "FeedbackPrompt"
	prompt.text = _Domain.PROMPT
	prompt.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(prompt)
	box.add_child(prompt)
	_note = TextEdit.new()
	_note.name = "NoteEdit"
	_note.custom_minimum_size = Vector2(0, 120)
	_note.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_note.placeholder_text = ""
	_note.text_changed.connect(_on_note_changed)
	box.add_child(_note)
	_shot = CheckBox.new()
	_shot.name = "IncludeScreenshot"
	_shot.text = _Domain.CHECK_SHOT
	_shot.button_pressed = true
	_shot.focus_mode = Control.FOCUS_ALL
	_shot.toggled.connect(_on_tick)
	box.add_child(_shot)
	_log = CheckBox.new()
	_log.name = "IncludeLog"
	_log.text = _Domain.CHECK_LOG
	_log.button_pressed = true
	_log.focus_mode = Control.FOCUS_ALL
	_log.toggled.connect(_on_tick)
	box.add_child(_log)
	var explain := Label.new()
	explain.name = "FeedbackExplain"
	explain.text = _Domain.EXPLAIN
	explain.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	explain.add_theme_font_size_override("font_size", 13)
	explain.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
	box.add_child(explain)
	var events := Label.new()
	events.name = "FeedbackEventsLine"
	events.text = _Domain.EVENTS_LINE
	events.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	events.add_theme_font_size_override("font_size", 13)
	events.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	box.add_child(events)
	_status = Label.new()
	_status.name = "StatusLabel"
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.add_theme_font_size_override("font_size", 13)
	_status.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
	box.add_child(_status)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	box.add_child(row)
	_send = Button.new()
	_send.name = "BtnSend"
	_send.text = _Domain.BTN_SEND_GO
	_send.custom_minimum_size = Vector2(120, 36)
	_send.focus_mode = Control.FOCUS_ALL
	_send.process_mode = Node.PROCESS_MODE_ALWAYS
	_send.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_send.pressed.connect(_on_send)
	RetrowaveTheme.style_primary_button(_send)
	row.add_child(_send)
	var cancel := Button.new()
	cancel.name = "BtnCancel"
	cancel.text = _Domain.BTN_CANCEL
	cancel.custom_minimum_size = Vector2(120, 36)
	cancel.focus_mode = Control.FOCUS_ALL
	cancel.process_mode = Node.PROCESS_MODE_ALWAYS
	cancel.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	cancel.pressed.connect(_on_cancel)
	RetrowaveTheme.style_secondary_button(cancel)
	row.add_child(cancel)
	_open_folder = Button.new()
	_open_folder.name = "BtnOpenFolder"
	_open_folder.text = _Domain.BTN_OPEN_FOLDER
	_open_folder.visible = false
	_open_folder.custom_minimum_size = Vector2(140, 36)
	_open_folder.focus_mode = Control.FOCUS_ALL
	_open_folder.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_open_folder.pressed.connect(_on_open_folder)
	RetrowaveTheme.style_secondary_button(_open_folder)
	row.add_child(_open_folder)
	cancel.call_deferred("grab_focus")


func _on_note_changed() -> void:
	if _note.text.length() > _Domain.NOTE_MAX:
		_note.text = _note.text.substr(0, _Domain.NOTE_MAX)
	_refresh_send_gate()


func _on_tick(_on: bool) -> void:
	_refresh_send_gate()


func _refresh_send_gate() -> void:
	if _busy or _send == null:
		return
	var session := get_node_or_null("/root/FeedbackSession")
	if session != null and session.has_method("send_cooling_down") and bool(session.call("send_cooling_down")):
		_send.disabled = true
		return
	var note := ""
	if _note != null:
		note = _note.text.strip_edges()
	var any := not note.is_empty() or (_shot != null and _shot.button_pressed) or (_log != null and _log.button_pressed)
	_send.disabled = not any
	if not any:
		_status.text = _Domain.STATUS_NEED
	elif _status.text == _Domain.STATUS_NEED:
		_status.text = ""


func _on_cancel() -> void:
	queue_free()


func _on_open_folder() -> void:
	OS.shell_open(ProjectSettings.globalize_path("user://feedback"))


func _on_send() -> void:
	if _busy:
		return
	if _Domain.endpoint().is_empty():
		_status.text = _Domain.BTN_NOT_SET_UP
		_send.disabled = true
		return
	var note := _note.text
	if note.length() > _Domain.NOTE_MAX:
		note = note.substr(0, _Domain.NOTE_MAX)
	var want_shot := _shot.button_pressed
	var want_log := _log.button_pressed
	if note.strip_edges().is_empty() and not want_shot and not want_log:
		_status.text = _Domain.STATUS_NEED
		_send.disabled = true
		return
	_busy = true
	_send.disabled = true
	_send.text = _Domain.STATUS_SENDING
	_status.text = _Domain.STATUS_SENDING
	var jpg := PackedByteArray()
	var extra := ""
	if want_shot:
		var img := await _capture_game()
		var encoded: Dictionary = _Domain.encode_screenshot(img)
		if bool(encoded.get("ok", false)):
			var got: Variant = encoded.get("bytes", PackedByteArray())
			if got is PackedByteArray:
				jpg = got
		else:
			extra = str(encoded.get("reason", _Domain.STATUS_NO_SHOT))
	var log_text := ""
	var truncated := false
	if want_log:
		var tail: Dictionary = _Domain.read_log_tail("user://logs/godot.log")
		if bool(tail.get("ok", false)):
			log_text = str(tail.get("text", ""))
			truncated = bool(tail.get("truncated", false))
		else:
			if extra.is_empty():
				extra = _Domain.STATUS_NO_LOG
			else:
				extra = extra + " " + _Domain.STATUS_NO_LOG
	var result := {"ok": false, "zip": "", "reason": "not_set_up"}
	var session := get_node_or_null("/root/FeedbackSession")
	if session != null and session.has_method("submit_feedback"):
		result = await session.submit_feedback(note, jpg, log_text, truncated)
	_busy = false
	_send.text = _Domain.BTN_SEND_GO
	if bool(result.get("ok", false)):
		_status.text = _join_status(extra, _Domain.STATUS_OK)
		_send.disabled = true
		return
	if str(result.get("reason", "")) == "not_set_up":
		_status.text = _Domain.BTN_NOT_SET_UP
		_send.disabled = true
		return
	var zip_path := str(result.get("zip", ""))
	_send.disabled = true
	if zip_path.is_empty():
		_status.text = _join_status(extra, "Could not send right now (maybe no internet).")
		return
	_status.text = _join_status(extra, _Domain.STATUS_FAIL)
	if _open_folder != null:
		_open_folder.visible = true


func _join_status(extra: String, main: String) -> String:
	if extra.is_empty():
		return main
	return extra + "\n" + main


func _capture_game() -> Image:
	var root := get_parent() as CanvasItem
	var root_was := true
	if root != null:
		root_was = root.visible
		root.visible = false
	var self_was := visible
	visible = false
	await RenderingServer.frame_post_draw
	var img: Image = null
	var vp := get_viewport()
	if vp != null:
		var tex := vp.get_texture()
		if tex != null:
			img = tex.get_image()
	if root != null:
		root.visible = root_was
	visible = self_was
	return img
