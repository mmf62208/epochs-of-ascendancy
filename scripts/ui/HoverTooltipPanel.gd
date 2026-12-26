# scripts/ui/HoverTooltipPanel.gd
## Explicit hover tooltip for disabled construction buttons inside InfoScroll.
## Godot 4 native tooltip_text does not pop on disabled Buttons in a ScrollContainer.
class_name HoverTooltipPanel
extends PanelContainer

const PANEL_NAME := "HoverTooltipPanel"
const LAYER_NAME := "HoverTooltipLayer"
const LAYER := 122
const LABEL_NAME := "HoverTooltipLabel"
const MIN_WIDTH := 220.0
const MIN_HEIGHT := 40.0

var _label: Label = null


func _ready() -> void:
	name = PANEL_NAME
	visible = false
	top_level = true
	z_index = 200
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_apply_style()
	if _label == null:
		_label = Label.new()
		_label.name = LABEL_NAME
		_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_label.custom_minimum_size = Vector2(MIN_WIDTH, 0.0)
		_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0, 1.0))
		_label.add_theme_font_size_override("font_size", 13)
		add_child(_label)


func _apply_style() -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.07, 0.14, 0.97)
	var cyan := Color("#33e6ff")
	if typeof(RetrowaveTheme) != TYPE_NIL:
		cyan = RetrowaveTheme.CYAN
	style.border_color = cyan
	style.border_width_left = 2
	style.border_width_top = 2
	style.border_width_right = 2
	style.border_width_bottom = 2
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	add_theme_stylebox_override("panel", style)


static func find_in_tree(tree: SceneTree) -> HoverTooltipPanel:
	if tree == null or tree.root == null:
		return null
	var existing := tree.root.find_child(PANEL_NAME, true, false)
	if existing is HoverTooltipPanel:
		return existing as HoverTooltipPanel
	return null


static func ensure(tree: SceneTree) -> HoverTooltipPanel:
	var found := find_in_tree(tree)
	if found != null:
		return found
	if tree == null or tree.root == null:
		return null
	var layer := tree.root.get_node_or_null(LAYER_NAME) as CanvasLayer
	if layer == null:
		layer = CanvasLayer.new()
		layer.name = LAYER_NAME
		layer.layer = LAYER
		tree.root.add_child(layer)
	var panel := HoverTooltipPanel.new()
	panel.name = PANEL_NAME
	layer.add_child(panel)
	return panel


static func hide_in_tree(tree: SceneTree) -> void:
	var panel := find_in_tree(tree)
	if panel != null:
		panel.hide_tip()


func hide_tip() -> void:
	visible = false
	if _label != null:
		_label.text = ""


func show_for(anchor: Control, text: String) -> void:
	var clean := text.strip_edges()
	if clean.is_empty() or anchor == null or not is_instance_valid(anchor):
		hide_tip()
		return
	if _label == null:
		_ready()
	_label.text = clean
	visible = true
	reset_size()
	var tip_sz := get_combined_minimum_size()
	var vp := get_viewport()
	var vr := Rect2(Vector2.ZERO, Vector2(1280.0, 800.0))
	if vp != null:
		vr = vp.get_visible_rect()
	var max_w := maxf(vr.size.x - 16.0, MIN_WIDTH)
	var max_h := maxf(vr.size.y - 16.0, MIN_HEIGHT)
	tip_sz.x = clampf(maxf(tip_sz.x, MIN_WIDTH), MIN_WIDTH, max_w)
	tip_sz.y = clampf(maxf(tip_sz.y, MIN_HEIGHT), MIN_HEIGHT, max_h)
	size = tip_sz
	custom_minimum_size = Vector2(MIN_WIDTH, MIN_HEIGHT)
	var pos := _beside_rect(anchor.get_global_rect(), tip_sz, vr)
	global_position = pos
	visible = true
	z_index = 200


func _beside_rect(anchor: Rect2, tip_sz: Vector2, vr: Rect2) -> Vector2:
	var pos := Vector2(anchor.position.x + anchor.size.x + 8.0, anchor.position.y)
	var min_x := vr.position.x + 8.0
	var min_y := vr.position.y + 8.0
	var max_x := vr.position.x + vr.size.x - tip_sz.x - 8.0
	var max_y := vr.position.y + vr.size.y - tip_sz.y - 8.0
	if pos.x > max_x:
		pos.x = anchor.position.x - tip_sz.x - 8.0
	if max_x < min_x:
		max_x = min_x
	if max_y < min_y:
		max_y = min_y
	pos.x = clampf(pos.x, min_x, max_x)
	pos.y = clampf(pos.y, min_y, max_y)
	return pos
