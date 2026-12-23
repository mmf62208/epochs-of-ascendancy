# scripts/ui/NotificationLogPanel.gd
## HUD drawer listing LeaderEventUI.news_history so missed toasts stay readable.
class_name NotificationLogPanel
extends CanvasLayer

const LAYER := 95
const PANEL_W := 440.0
const PANEL_MAX_H := 520.0

var _panel: PanelContainer
var _list: VBoxContainer
var _empty: Label
var _open: bool = false


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build()
	visible = false
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_signal("news_posted"):
		if not LeaderEventUI.news_posted.is_connected(_on_news_posted):
			LeaderEventUI.news_posted.connect(_on_news_posted)


func is_log_open() -> bool:
	return _open and visible


func toggle_log() -> void:
	if _open:
		close_log()
	else:
		open_log()


func open_log() -> void:
	_open = true
	visible = true
	_refresh()


func close_log() -> void:
	_open = false
	visible = false


func _on_news_posted(_entry: Dictionary) -> void:
	if _open:
		_refresh()


func _build() -> void:
	_panel = PanelContainer.new()
	_panel.name = "NotificationLogDrawer"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.set_meta("blocks_edge_pan", true)
	_panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_panel.anchor_left = 1.0
	_panel.anchor_right = 1.0
	_panel.offset_left = -PANEL_W - 12.0
	_panel.offset_right = -12.0
	_panel.offset_top = 60.0
	_panel.offset_bottom = 60.0 + PANEL_MAX_H
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_detail_panel_flat(_panel)
	add_child(_panel)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_panel.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	col.add_child(header)
	var title := Label.new()
	title.text = "Notification Log"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(title)
	title.add_theme_font_size_override("font_size", 16)
	header.add_child(title)
	var close_btn := Button.new()
	close_btn.name = "NotificationLogClose"
	close_btn.text = "×"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	close_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	close_btn.custom_minimum_size = Vector2(32, 28)
	close_btn.pressed.connect(close_log)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(close_btn)
	header.add_child(close_btn)

	var hint := Label.new()
	hint.text = "Missed toasts stay here. Routine AI builds are logged, not toasted."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		hint.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	col.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.name = "NotificationLogScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0, 400)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	col.add_child(scroll)

	_list = VBoxContainer.new()
	_list.name = "NotificationLogList"
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 6)
	scroll.add_child(_list)

	_empty = Label.new()
	_empty.text = "No notifications yet."
	_empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(_empty)
	col.add_child(_empty)


func _refresh() -> void:
	if _list == null:
		return
	for child in _list.get_children():
		child.queue_free()
	var items: Array[Dictionary] = []
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("get_recent_news"):
		var raw: Variant = LeaderEventUI.get_recent_news(80)
		if raw is Array:
			for row in raw:
				if row is Dictionary:
					items.append(row)
	_empty.visible = items.is_empty()
	var i := items.size() - 1
	while i >= 0:
		_list.add_child(_make_row(items[i]))
		i -= 1


func _make_row(entry: Dictionary) -> Control:
	var box := PanelContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.10, 0.16, 0.92)
	sb.border_color = Color(0.2, 0.55, 0.7, 0.45)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	box.add_theme_stylebox_override("panel", sb)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 2)
	box.add_child(col)
	var cat := str(entry.get("category", "general"))
	var head := Label.new()
	head.text = "%s  ·  %s" % [str(entry.get("title", "Notice")), cat]
	head.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	head.add_theme_font_size_override("font_size", 13)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		head.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	col.add_child(head)
	var body := Label.new()
	body.text = str(entry.get("body", ""))
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.add_theme_font_size_override("font_size", 12)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(body)
	col.add_child(body)
	return box
