# scripts/ui/AscendancyDrawer.gd
## Click-to-toggle Ascendancy comparison drawer. Hosted beside TopInfoBar.
class_name AscendancyDrawer
extends PanelContainer

const DRAWER_SIZE := Vector2(340.0, 392.0)
const GAP := 6.0

var _title: Label
var _score: Label
var _rank: Label
var _note: Label
var _compare: VBoxContainer
var _cats: VBoxContainer
var _recent: VBoxContainer
var _bound_tag: String = ""


func _ready() -> void:
	name = "AscendancyDrawer"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 260
	clip_contents = false
	custom_minimum_size = DRAWER_SIZE
	_apply_style()
	_build()
	add_to_group("eoa_ui_text_scale")
	set_process(false)


func on_ui_text_scale_changed(_scale: float) -> void:
	_apply_fonts()
	if visible:
		refresh(_bound_tag)


func is_open() -> bool:
	return visible


func toggle_for(tag: String, anchor: Control = null) -> void:
	if visible and _bound_tag == tag.strip_edges().to_upper():
		close_drawer()
		return
	open_for(tag, anchor)


func open_for(tag: String, anchor: Control = null) -> void:
	_bound_tag = tag.strip_edges().to_upper()
	visible = true
	refresh(_bound_tag)
	call_deferred("_place_under_anchor", anchor)


func close_drawer() -> void:
	visible = false


func refresh(tag: String = "") -> void:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		t = _bound_tag
	if t.is_empty():
		return
	_bound_tag = t
	var data := NationalMetersDomain.ascendancy_drawer_data(t)
	if _title:
		_title.text = "Ascendancy"
	if _score:
		_score.text = str(int(data.get("score", 50)))
	if _rank:
		var rank := int(data.get("rank", 0))
		var ranked := int(data.get("ranked", 0))
		_rank.text = "Global rank %d / %d" % [rank, ranked]
	if _note:
		_note.text = str(data.get("note", "Prestige is folded into Ascendancy. Golden Age threshold: 90."))
	_fill_compare(data.get("top", []) as Array, t)
	_fill_cats(data.get("categories", []) as Array)
	_fill_recent(data.get("recent", []) as Array)
	_apply_fonts()


func _place_under_anchor(anchor: Control, avoid: Array[Rect2] = []) -> void:
	var vp := get_viewport_rect()
	var x := 16.0
	var y := 58.0
	if anchor != null and is_instance_valid(anchor):
		var r := anchor.get_global_rect()
		x = r.position.x
		y = r.end.y + GAP
	var w := maxf(DRAWER_SIZE.x, custom_minimum_size.x)
	var h := maxf(DRAWER_SIZE.y, custom_minimum_size.y)
	for obs in avoid:
		if obs.size.x < 4.0:
			continue
		var box := Rect2(Vector2(x, y), Vector2(w, h))
		if box.intersects(obs.grow(4.0)):
			x = maxf(x, obs.end.x + GAP)
	if x + w > vp.size.x - GAP:
		x = maxf(GAP, vp.size.x - GAP - w)
	if y + h > vp.size.y - GAP:
		y = maxf(58.0, vp.size.y - GAP - h)
	global_position = Vector2(x, y)
	size = Vector2(w, h)


func _apply_style() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#10182A")
	sb.border_color = Color("#33E6FF")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 12.0
	sb.content_margin_right = 12.0
	sb.content_margin_top = 10.0
	sb.content_margin_bottom = 10.0
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 8
	add_theme_stylebox_override("panel", sb)


func _build() -> void:
	var col := VBoxContainer.new()
	col.name = "DrawerBody"
	col.add_theme_constant_override("separation", 8)
	add_child(col)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	col.add_child(head)
	_title = Label.new()
	_title.name = "DrawerTitle"
	_title.text = "Ascendancy"
	_title.add_theme_color_override("font_color", Color("#33E6FF"))
	head.add_child(_title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var close_btn := Button.new()
	close_btn.name = "DrawerClose"
	close_btn.text = "Close"
	close_btn.custom_minimum_size = Vector2(56, 24)
	close_btn.pressed.connect(close_drawer)
	head.add_child(close_btn)

	_score = Label.new()
	_score.name = "DrawerScore"
	_score.text = "50"
	_score.add_theme_color_override("font_color", Color("#F5C451"))
	col.add_child(_score)
	_rank = Label.new()
	_rank.name = "DrawerRank"
	_rank.text = "Global rank —"
	_rank.add_theme_color_override("font_color", Color("#9AA8C7"))
	col.add_child(_rank)
	_note = Label.new()
	_note.name = "DrawerNote"
	_note.text = "Prestige is folded into Ascendancy. Golden Age threshold: 90."
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_note.add_theme_color_override("font_color", Color("#F5C451"))
	col.add_child(_note)

	col.add_child(_section_label("Top nations"))
	_compare = VBoxContainer.new()
	_compare.name = "DrawerCompare"
	_compare.add_theme_constant_override("separation", 2)
	col.add_child(_compare)

	col.add_child(_section_label("Category breakdown"))
	_cats = VBoxContainer.new()
	_cats.name = "DrawerCategories"
	_cats.add_theme_constant_override("separation", 2)
	col.add_child(_cats)

	col.add_child(_section_label("Recent gains / losses"))
	_recent = VBoxContainer.new()
	_recent.name = "DrawerRecent"
	_recent.add_theme_constant_override("separation", 2)
	col.add_child(_recent)


func _section_label(text: String) -> Label:
	var lab := Label.new()
	lab.text = text
	lab.add_theme_color_override("font_color", Color("#94A3B8"))
	return lab


func _fill_compare(top: Array, self_tag: String) -> void:
	_clear_box(_compare)
	if top.is_empty():
		_compare.add_child(_dim_label("No ranking yet."))
		return
	var i := 1
	for raw in top:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var t := str(row.get("tag", ""))
		var line := "%d. %s  %d" % [i, t, int(row.get("score", 0))]
		var lab := Label.new()
		lab.text = line
		if t == self_tag:
			lab.add_theme_color_override("font_color", Color("#F5C451"))
		else:
			lab.add_theme_color_override("font_color", Color("#EEF2FF"))
		_compare.add_child(lab)
		i += 1


func _fill_cats(cats: Array) -> void:
	_clear_box(_cats)
	var any := false
	for raw in cats:
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var amt := float(row.get("amount", 0.0))
		if is_zero_approx(amt):
			continue
		any = true
		_cats.add_child(_dim_label("%s  %s" % [
			str(row.get("label", "?")),
			NationalMetersDomain.format_signed_float(amt, 1),
		]))
	if not any:
		_cats.add_child(_dim_label("No category split beyond the baseline score."))


func _fill_recent(recent: Array) -> void:
	_clear_box(_recent)
	if recent.is_empty():
		_recent.add_child(_dim_label("No recent Ascendancy changes."))
		return
	var start := maxi(0, recent.size() - 6)
	for i in range(start, recent.size()):
		var raw: Variant = recent[i]
		if not (raw is Dictionary):
			continue
		var row: Dictionary = raw
		var delta := int(row.get("delta", 0))
		var src := str(row.get("source", "event")).replace("_", " ")
		var lab := Label.new()
		lab.text = "%s  %s" % [NationalMetersDomain.format_delta(delta), src]
		lab.add_theme_color_override("font_color", Color("#5CE0A8") if delta >= 0 else Color("#F26B6B"))
		_recent.add_child(lab)


func _dim_label(text: String) -> Label:
	var lab := Label.new()
	lab.text = text
	lab.add_theme_color_override("font_color", Color("#9AA8C7"))
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return lab


func _clear_box(box: VBoxContainer) -> void:
	if box == null:
		return
	for c in box.get_children():
		box.remove_child(c)
		c.queue_free()


func _apply_fonts() -> void:
	var title_px := 16
	var body_px := 13
	if typeof(UiTextScale) != TYPE_NIL:
		title_px = UiTextScale.secondary_px(16)
		body_px = UiTextScale.secondary_px(13)
	if _title:
		_title.add_theme_font_size_override("font_size", title_px)
	if _score:
		_score.add_theme_font_size_override("font_size", title_px + 8)
	if _rank:
		_rank.add_theme_font_size_override("font_size", body_px)
	_font_tree(self, body_px)


func _font_tree(n: Node, body_px: int) -> void:
	if n is Label and n != _title and n != _score:
		(n as Label).add_theme_font_size_override("font_size", body_px)
	for c in n.get_children():
		_font_tree(c, body_px)
