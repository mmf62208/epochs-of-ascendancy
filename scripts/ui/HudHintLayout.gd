# scripts/ui/HudHintLayout.gd
## Keep the NEXT / first-session hint chip clear of Map: Political and the
## "Select a unit" banner. Does not edit MapRenderer or FirstSessionGuide.
class_name HudHintLayout
extends RefCounted

const GAP := 8.0
const MIN_Y := 100.0


static func apply_from(origin: Node) -> void:
	if origin == null or not origin.is_inside_tree():
		return
	var tree := origin.get_tree()
	if tree == null or tree.root == null:
		return
	apply_in_tree(tree)


static func apply_to_chip(chip: Control) -> void:
	if chip == null or not is_instance_valid(chip) or not chip.is_inside_tree():
		return
	var tree := chip.get_tree()
	if tree == null:
		return
	_place_chip(chip, _hint_search_root(tree))


static func apply_in_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var search := _hint_search_root(tree)
	var chip := _find_named(search, "PlayNextHookChip") as Control
	if chip == null or not chip.is_visible_in_tree():
		return
	_place_chip(chip, search)


static func _hint_search_root(tree: SceneTree) -> Node:
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr != null:
		var ui := mr.get_node_or_null("UI")
		if ui != null:
			return ui
	return tree.root


static func _place_chip(chip: Control, search: Node) -> void:
	if chip == null or not chip.is_visible_in_tree():
		return
	var avoid: Array[Rect2] = []
	_append_named_rect(search, "MapModeToolbar", avoid)
	_append_named_rect(search, "BtnMapModePill", avoid)
	_append_named_rect(search, "FirstSessionTipStrip", avoid)
	var vp := Rect2(Vector2.ZERO, Vector2(1280, 800))
	var tree := chip.get_tree()
	if tree != null and tree.root != null:
		var vis := tree.root.get_visible_rect()
		if vis.size.x >= 8.0:
			vp = vis
	var pos := chip.position
	var size := chip.size
	if size.x < 8.0:
		size = chip.get_combined_minimum_size()
	if size.x < 8.0:
		size = Vector2(420, 28)
	var box := Rect2(pos, size)
	var hit := false
	var min_y := MIN_Y
	var min_x := 180.0
	for r in avoid:
		if r.size.x < 2.0:
			continue
		min_y = maxf(min_y, r.end.y + GAP)
		if r.position.x < 400.0:
			min_x = maxf(min_x, r.end.x + GAP)
		if box.intersects(r.grow(2.0)):
			hit = true
	if pos.y + 0.5 < MIN_Y:
		hit = true
	if not hit and pos.y + 0.5 >= min_y:
		return
	var x := clampf(pos.x, min_x, maxf(min_x, vp.size.x - size.x - GAP))
	if x + size.x > vp.size.x - GAP:
		x = maxf(GAP, vp.size.x - GAP - size.x)
	var y := maxf(min_y, MIN_Y)
	if y + size.y > vp.size.y - GAP:
		y = maxf(MIN_Y, vp.size.y - GAP - size.y)
	chip.position = Vector2(x, y)


static func _append_named_rect(root: Node, node_name: String, out_rects: Array[Rect2]) -> void:
	var n := _find_named(root, node_name)
	if n is Control and (n as Control).is_visible_in_tree():
		var r := (n as Control).get_global_rect()
		if r.size.x > 2.0 and r.size.y > 2.0:
			out_rects.append(r)


static func _find_named(root: Node, node_name: String) -> Node:
	if root == null:
		return null
	if str(root.name) == node_name:
		return root
	var direct := root.find_child(node_name, true, false)
	return direct
