# scripts/ui/HudBottomLayout.gd
## Keep the docked unit card and bottom-left minimap from overlapping.
## Does not edit MapRenderer.
class_name HudBottomLayout
extends RefCounted

const GAP := 8.0
const CARD_X := 18.0
const MINI_LEFT := 12.0
const MINI_BOTTOM := 12.0
const MIN_TOP := 64.0


static func apply_from(origin: Node) -> void:
	if origin == null or not origin.is_inside_tree():
		return
	apply_in_tree(origin.get_tree())


static func apply_in_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var search := _search_root(tree)
	var mini := _find_named(search, "MapMinimap") as Control
	if mini == null:
		mini = _find_named(tree.root, "MapMinimap") as Control
	if mini == null:
		mini = _find_named(tree.root, "Minimap") as Control
	var card := _find_named(search, "UnitDetailPopup") as Control
	if card == null:
		card = _find_named(tree.root, "UnitDetailPopup") as Control
	var vp := _viewport_rect_from_tree(tree)
	if mini != null and mini.is_visible_in_tree():
		_dock_minimap(mini, vp)
	if card != null and card.is_visible_in_tree():
		_place_unit_card(card, mini, vp)


static func _dock_minimap(mini: Control, vp: Rect2) -> void:
	if mini == null:
		return
	var size := mini.size
	if size.x < 8.0 or size.y < 8.0:
		size = mini.get_combined_minimum_size()
	if size.x < 8.0:
		size.x = 188.0
	if size.y < 8.0:
		size.y = 108.0
	mini.set_anchors_preset(Control.PRESET_BOTTOM_LEFT, false)
	mini.offset_left = MINI_LEFT
	mini.offset_right = MINI_LEFT + size.x
	mini.offset_top = -MINI_BOTTOM - size.y
	mini.offset_bottom = -MINI_BOTTOM
	if mini.size.x < 8.0:
		mini.size = size
	# Keep inside the viewport if something stretched it.
	if mini.offset_right > vp.size.x - GAP:
		var w := maxf(80.0, vp.size.x - GAP - MINI_LEFT)
		mini.offset_right = MINI_LEFT + w


static func _place_unit_card(card: Control, mini: Control, vp: Rect2) -> void:
	if card == null:
		return
	card.set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	card.anchor_left = 0.0
	card.anchor_top = 0.0
	card.anchor_right = 0.0
	card.anchor_bottom = 0.0
	var size := card.size
	if size.x < 8.0 or size.y < 8.0:
		size = card.get_combined_minimum_size()
	if size.x < 8.0:
		size.x = 320.0
	if size.y < 8.0:
		size.y = 220.0
	var x := CARD_X
	var y := vp.size.y - GAP - size.y
	if mini != null and mini.is_visible_in_tree():
		var mini_h := maxf(mini.size.y, absf(mini.offset_bottom - mini.offset_top))
		if mini_h < 8.0:
			mini_h = 108.0
		var mini_w := maxf(mini.size.x, absf(mini.offset_right - mini.offset_left))
		if mini_w < 8.0:
			mini_w = 188.0
		var mini_top := vp.size.y - MINI_BOTTOM - mini_h
		var mini_right := MINI_LEFT + mini_w
		var mini_box := mini.get_global_rect()
		if mini_box.size.y > 2.0:
			mini_top = mini_box.position.y
			mini_right = mini_box.end.x
		var above := mini_top - GAP - size.y
		if above >= MIN_TOP:
			y = above
			x = CARD_X
		else:
			# Not enough vertical room: sit to the right of the minimap.
			x = mini_right + GAP
			y = vp.size.y - GAP - size.y
	if x + size.x > vp.size.x - GAP:
		x = maxf(GAP, vp.size.x - GAP - size.x)
	if y + size.y > vp.size.y - GAP:
		y = maxf(MIN_TOP, vp.size.y - GAP - size.y)
	if y < MIN_TOP:
		y = MIN_TOP
	card.position = Vector2(x, y)
	card.size = size
	card.offset_left = x
	card.offset_top = y
	card.offset_right = x + size.x
	card.offset_bottom = y + size.y


static func _search_root(tree: SceneTree) -> Node:
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr != null:
		var ui := mr.get_node_or_null("UI")
		if ui != null:
			return ui
	return tree.root


static func _viewport_rect_from_tree(tree: SceneTree) -> Rect2:
	var vp := Rect2(Vector2.ZERO, Vector2(1280, 800))
	if tree != null and tree.root != null:
		var vis := tree.root.get_visible_rect()
		if vis.size.x >= 8.0:
			vp = vis
	return vp


static func _find_named(root: Node, node_name: String) -> Node:
	if root == null:
		return null
	if str(root.name) == node_name:
		return root
	var found: Array[Node] = root.find_children(node_name, "", true, false)
	for n in found:
		if n is Control and (n as Control).is_visible_in_tree():
			return n
	if found.size() > 0:
		return found[0]
	return null
