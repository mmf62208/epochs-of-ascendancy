# scripts/ui/HudHintLayout.gd
## Keep the cyan first-session tip strip, NEXT chip, and selection banner from
## stacking on Map: Political. Does not edit MapRenderer or FirstSessionGuide.
class_name HudHintLayout
extends RefCounted

const GAP := 8.0
const MIN_Y := 100.0
const TOP_HUD_BAND := 170.0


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
	var search := _hint_search_root(tree)
	_place_tip_strip(search, _viewport_rect(chip))
	_place_chip(chip, search)


static func apply_in_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var search := _hint_search_root(tree)
	var vp := _viewport_rect_from_tree(tree)
	_place_tip_strip(search, vp)
	var chip := _find_named(search, "PlayNextHookChip") as Control
	if chip != null and chip.is_visible_in_tree():
		_place_chip(chip, search)


static func _hint_search_root(tree: SceneTree) -> Node:
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr != null:
		var ui := mr.get_node_or_null("UI")
		if ui != null:
			return ui
	return tree.root


static func _viewport_rect(node: Node) -> Rect2:
	var tree := node.get_tree() if node != null else null
	return _viewport_rect_from_tree(tree)


static func _viewport_rect_from_tree(tree: SceneTree) -> Rect2:
	var vp := Rect2(Vector2.ZERO, Vector2(1280, 800))
	if tree != null and tree.root != null:
		var vis := tree.root.get_visible_rect()
		if vis.size.x >= 8.0:
			vp = vis
	return vp


static func _collect_avoid(search: Node, skip_name: String) -> Array[Rect2]:
	var avoid: Array[Rect2] = []
	for nm in [
		"MapModeToolbar",
		"BtnMapModePill",
		"MarchSelectHint",
		"TutorialCard",
		"FirstSessionTipStrip",
		"PlayNextHookChip",
		"TopInfoBar",
	]:
		if nm == skip_name:
			continue
		_append_named_rect(search, nm, avoid)
	return avoid


static func _place_tip_strip(search: Node, vp: Rect2) -> void:
	var strip := _find_named(search, "FirstSessionTipStrip") as Control
	if strip == null and search != null and search.get_tree() != null:
		strip = _find_named(search.get_tree().root, "FirstSessionTipStrip") as Control
	if strip == null or not strip.is_visible_in_tree():
		return
	_unlock_top_wide(strip)
	var size := strip.size
	if size.x < 8.0 or size.y < 8.0:
		size = strip.get_combined_minimum_size()
	if size.y < 8.0:
		size.y = 38.0
	if size.x < 8.0:
		size.x = minf(640.0, maxf(320.0, vp.size.x - 440.0))
	var avoid_root: Node = search
	if search != null and search.get_tree() != null and search.get_tree().root != null:
		avoid_root = search.get_tree().root
	var avoid := _collect_avoid(avoid_root, "FirstSessionTipStrip")
	var min_y := MIN_Y
	for r in avoid:
		if r.size.x < 2.0:
			continue
		# Left / top HUD chrome (Map: Political, selection banner, NEXT): stack below.
		if r.position.x < 520.0 and r.position.y < TOP_HUD_BAND:
			min_y = maxf(min_y, r.end.y + GAP)
	var x := 220.0
	if x + size.x > vp.size.x - GAP:
		size.x = maxf(280.0, vp.size.x - GAP - x)
	var y := min_y
	var box := _resolve_clear_box(Vector2(x, y), size, avoid, vp)
	x = box.position.x
	y = box.position.y
	size = box.size
	strip.position = Vector2(x, y)
	strip.size = size
	strip.custom_minimum_size = Vector2(size.x, size.y)
	strip.offset_left = x
	strip.offset_top = y
	strip.offset_right = x + size.x
	strip.offset_bottom = y + size.y


static func _resolve_clear_box(start: Vector2, size: Vector2, avoid: Array[Rect2], vp: Rect2) -> Rect2:
	var x := start.x
	var y := start.y
	var w := size.x
	var h := size.y
	if y + h > vp.size.y - GAP:
		y = maxf(MIN_Y, vp.size.y - GAP - h)
	for _i in range(12):
		var box := Rect2(Vector2(x, y), Vector2(w, h))
		var hit := false
		for r in avoid:
			if r.size.x < 2.0:
				continue
			if not box.intersects(r.grow(2.0)):
				continue
			hit = true
			# Right-side tutorial card: shrink the strip so it stays in the top band
			# instead of jumping under a 200 px card.
			if r.position.x >= x + 40.0:
				w = maxf(240.0, r.position.x - x - GAP)
			else:
				y = maxf(y, r.end.y + GAP)
			if y + h > vp.size.y - GAP:
				y = maxf(MIN_Y, vp.size.y - GAP - h)
			box = Rect2(Vector2(x, y), Vector2(w, h))
		if not hit:
			return box
	return Rect2(Vector2(x, y), Vector2(w, h))


static func _unlock_top_wide(ctrl: Control) -> void:
	if ctrl == null:
		return
	ctrl.set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	ctrl.anchor_left = 0.0
	ctrl.anchor_top = 0.0
	ctrl.anchor_right = 0.0
	ctrl.anchor_bottom = 0.0
	ctrl.grow_horizontal = Control.GROW_DIRECTION_END
	ctrl.grow_vertical = Control.GROW_DIRECTION_END


static func _place_chip(chip: Control, search: Node) -> void:
	if chip == null or not chip.is_visible_in_tree():
		return
	var avoid_root: Node = search
	if search != null and search.get_tree() != null and search.get_tree().root != null:
		avoid_root = search.get_tree().root
	var avoid := _collect_avoid(avoid_root, "PlayNextHookChip")
	var vp := _viewport_rect(chip)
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
		if r.position.y < TOP_HUD_BAND:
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
	var nodes: Array[Node] = []
	_collect_named(root, node_name, nodes)
	for n in nodes:
		if n is Control and (n as Control).is_visible_in_tree():
			var r := (n as Control).get_global_rect()
			if r.size.x > 2.0 and r.size.y > 2.0:
				out_rects.append(r)


static func _collect_named(root: Node, node_name: String, out_nodes: Array[Node]) -> void:
	if root == null:
		return
	if str(root.name) == node_name:
		out_nodes.append(root)
	var found: Array[Node] = root.find_children(node_name, "", true, false)
	for n in found:
		if n != null and not out_nodes.has(n):
			out_nodes.append(n)


static func _find_named(root: Node, node_name: String) -> Node:
	var found: Array[Node] = []
	_collect_named(root, node_name, found)
	for n in found:
		if n is Control and (n as Control).is_visible_in_tree():
			return n
	if found.size() > 0:
		return found[0]
	return null
