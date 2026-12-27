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
	var vp := _viewport_rect(chip)
	_place_march_hint(search, vp)
	_place_tip_strip(search, vp)
	_place_chip(chip, search)


static func apply_in_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var search := _hint_search_root(tree)
	var vp := _viewport_rect_from_tree(tree)
	# MarchSelectHint first so the cyan strip and NEXT stack below it.
	_place_march_hint(search, vp)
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


static func _collect_avoid(search: Node, skip_names: PackedStringArray) -> Array[Rect2]:
	var avoid: Array[Rect2] = []
	for nm in [
		"MapModeToolbar",
		"BtnMapModePill",
		"MarchSelectHint",
		"TutorialCard",
		"FirstSessionTipStrip",
		"PlayNextHookChip",
		"TopInfoBar",
		"WarProgressBar",
		"AscendancyDrawer",
	]:
		if skip_names.has(nm):
			continue
		_append_named_rect(search, nm, avoid)
	return avoid


static func _place_march_hint(search: Node, vp: Rect2) -> void:
	var march := _find_named(search, "MarchSelectHint") as Control
	if march == null and search != null and search.get_tree() != null:
		march = _find_named(search.get_tree().root, "MarchSelectHint") as Control
	if march == null or not march.is_visible_in_tree():
		return
	_unlock_top_wide(march)
	var size := march.size
	if size.x < 8.0 or size.y < 8.0:
		size = march.get_combined_minimum_size()
	if size.x < 8.0:
		size.x = 520.0
	if size.y < 8.0:
		size.y = 22.0
	var avoid_root: Node = search
	if search != null and search.get_tree() != null and search.get_tree().root != null:
		avoid_root = search.get_tree().root
	# Do not treat the cyan strip / NEXT as obstacles — those stack after this.
	var avoid := _collect_avoid(
		avoid_root,
		PackedStringArray(["MarchSelectHint", "FirstSessionTipStrip", "PlayNextHookChip", "TutorialCard"])
	)
	var min_y := MIN_Y
	for r in avoid:
		if r.size.x < 2.0:
			continue
		if r.position.x < 520.0 and r.position.y < TOP_HUD_BAND:
			min_y = maxf(min_y, r.end.y + GAP)
	var x := 18.0
	x = maxf(x, _info_panel_right(avoid_root) + GAP)
	var y := min_y
	if y + size.y > vp.size.y - GAP:
		y = maxf(MIN_Y, vp.size.y - GAP - size.y)
	if x + size.x > vp.size.x - GAP:
		size.x = maxf(160.0, vp.size.x - GAP - x)
	march.position = Vector2(x, y)
	march.size = size
	march.custom_minimum_size = Vector2(size.x, size.y)
	march.offset_left = x
	march.offset_top = y
	march.offset_right = x + size.x
	march.offset_bottom = y + size.y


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
		size.x = minf(720.0, maxf(480.0, vp.size.x - 360.0))
	for child in strip.find_children("*", "Label", true, false):
		if child is Label:
			var lab := child as Label
			lab.clip_text = false
			lab.autowrap_mode = TextServer.AUTOWRAP_OFF
	var avoid_root: Node = search
	if search != null and search.get_tree() != null and search.get_tree().root != null:
		avoid_root = search.get_tree().root
	var avoid := _collect_avoid(avoid_root, PackedStringArray(["FirstSessionTipStrip"]))
	var min_y := MIN_Y
	for r in avoid:
		if r.size.x < 2.0:
			continue
		# Left / top HUD chrome (Map: Political, selection banner, NEXT): stack below.
		if r.position.x < 520.0 and r.position.y < TOP_HUD_BAND:
			min_y = maxf(min_y, r.end.y + GAP)
	var x := 220.0
	x = maxf(x, _info_panel_right(avoid_root) + GAP)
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
	var avoid := _collect_avoid(avoid_root, PackedStringArray(["PlayNextHookChip"]))
	var vp := _viewport_rect(chip)
	var pos := chip.position
	var size := chip.size
	if size.x < 8.0:
		size = chip.get_combined_minimum_size()
	if size.x < 8.0:
		size = Vector2(420, 28)
	var min_y := MIN_Y
	for r in avoid:
		if r.size.x < 2.0:
			continue
		# Stack NEXT below Map: Political, MarchSelectHint, and the cyan strip.
		if r.position.x < 640.0 and r.position.y < TOP_HUD_BAND + 80.0:
			min_y = maxf(min_y, r.end.y + GAP)
	var x := 18.0
	x = maxf(x, _info_panel_right(avoid_root) + GAP)
	if x + size.x > vp.size.x - GAP:
		x = maxf(GAP, vp.size.x - GAP - size.x)
	var y := maxf(min_y, MIN_Y)
	if y + size.y > vp.size.y - GAP:
		y = maxf(MIN_Y, vp.size.y - GAP - size.y)
	if is_equal_approx(pos.x, x) and is_equal_approx(pos.y, y):
		return
	chip.position = Vector2(x, y)


static func _info_panel_right(search: Node) -> float:
	if search == null:
		return 0.0
	var panel := _find_named(search, "InfoPanel") as Control
	if panel == null or not panel.is_visible_in_tree():
		return 0.0
	var box := panel.get_global_rect()
	if box.size.x < 8.0 or box.size.y < 8.0:
		return 0.0
	return box.end.x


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
