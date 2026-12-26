# scripts/ui/WarProgressBar.gd
## Compact live warscore / war-progress strip. Shown only while the player is at war.
class_name WarProgressBar
extends PanelContainer

const BAR_SIZE := Vector2(280.0, 22.0)
const TOP_GAP := 4.0

var _fill: ColorRect
var _label: Label
var _bound_tag: String = ""


func _ready() -> void:
	name = "WarProgressBar"
	visible = false
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 249
	clip_contents = false
	custom_minimum_size = BAR_SIZE
	_apply_style()
	_build()
	add_to_group("eoa_ui_text_scale")
	add_to_group("eoa_ui_scale")


func on_ui_scale_changed(_factor: float) -> void:
	if visible:
		refresh(_bound_tag)


func on_ui_text_scale_changed(_scale: float) -> void:
	_apply_fonts()
	if visible:
		refresh(_bound_tag)


func refresh(tag: String = "") -> Dictionary:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		t = _player_tag()
	_bound_tag = t
	var snap := NationalMetersDomain.war_progress_snapshot(t)
	var show := bool(snap.get("visible", false))
	visible = show
	if not show:
		tooltip_text = ""
		return snap
	var value := clampf(float(snap.get("value", 50.0)), 0.0, 100.0)
	var foes := str(snap.get("foe_short", "")).strip_edges()
	if foes.is_empty():
		_label.text = "War  %d" % int(round(value))
	else:
		_label.text = "War %d · %s" % [int(round(value)), foes]
	tooltip_text = str(snap.get("tooltip", ""))
	_apply_fill(value)
	_apply_fonts()
	return snap


func place_below_top_bar(top_bar: Control, avoid: Array[Rect2] = []) -> void:
	if not visible or not is_inside_tree():
		return
	var vp := get_viewport_rect()
	var y := 56.0
	if top_bar != null and is_instance_valid(top_bar):
		if top_bar.has_method("get_bar_height"):
			y = float(top_bar.call("get_bar_height")) + TOP_GAP
		else:
			y = top_bar.get_global_rect().end.y + TOP_GAP
	var w := custom_minimum_size.x
	if typeof(UiTextScale) != TYPE_NIL and UiTextScale.get_scale() > 1.05:
		w = 300.0
	var x := maxf(8.0, (vp.size.x - w) * 0.5)
	for r in avoid:
		if r.size.x < 4.0:
			continue
		var box := Rect2(Vector2(x, y), Vector2(w, BAR_SIZE.y))
		if box.intersects(r.grow(4.0)):
			if r.position.x < vp.size.x * 0.5:
				x = maxf(x, r.end.x + 8.0)
			else:
				y = maxf(y, r.end.y + 6.0)
	if x + w > vp.size.x - 8.0:
		x = maxf(8.0, vp.size.x - 8.0 - w)
	global_position = Vector2(x, y)
	size = Vector2(w, BAR_SIZE.y)


func _player_tag() -> String:
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		var t := str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
		if not t.is_empty():
			return t
	return "GER"


func _apply_style() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color("#131B2A")
	sb.border_color = Color("#2B3B54")
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.content_margin_left = 6.0
	sb.content_margin_right = 6.0
	sb.content_margin_top = 2.0
	sb.content_margin_bottom = 2.0
	add_theme_stylebox_override("panel", sb)


func _build() -> void:
	var host := Control.new()
	host.name = "WarProgressInner"
	host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	host.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(host)
	_fill = ColorRect.new()
	_fill.name = "WarProgressFill"
	_fill.color = Color("#F59E42")
	_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill.set_anchors_preset(Control.PRESET_LEFT_WIDE)
	_fill.offset_left = 0.0
	_fill.offset_top = 0.0
	_fill.offset_bottom = 0.0
	host.add_child(_fill)
	_label = Label.new()
	_label.name = "WarProgressLabel"
	_label.text = "War  50"
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.add_theme_color_override("font_color", Color("#EEF2FF"))
	_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	host.add_child(_label)


func _apply_fill(value: float) -> void:
	if _fill == null:
		return
	var ratio := clampf(value / 100.0, 0.04, 1.0)
	_fill.anchor_right = ratio
	_fill.offset_right = 0.0
	if value >= 60.0:
		_fill.color = Color("#5CE0A8")
	elif value <= 40.0:
		_fill.color = Color("#F26B6B")
	else:
		_fill.color = Color("#F59E42")


func _apply_fonts() -> void:
	if _label == null:
		return
	var px := 12
	if typeof(UiTextScale) != TYPE_NIL:
		px = UiTextScale.secondary_px(12)
	_label.add_theme_font_size_override("font_size", px)
