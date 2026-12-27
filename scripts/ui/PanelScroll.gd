# scripts/ui/PanelScroll.gd
class_name PanelScroll
extends RefCounted

## Shared ScrollContainer sizing + wheel capture for Agents, National Spirits,
## Leaders, and Province inspector lists. Keeps the thumb usable without
## growing the panel to fit every card, and marks wheel events handled so
## MapRenderer cannot zoom the map under a panel.

const DEFAULT_MIN_HEIGHT := 96.0


static func harden(scroll: ScrollContainer, min_height: float = DEFAULT_MIN_HEIGHT) -> void:
	if scroll == null or not is_instance_valid(scroll):
		return
	scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	scroll.clip_contents = true
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if scroll.vertical_scroll_mode == ScrollContainer.SCROLL_MODE_DISABLED:
		scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var min_h := maxf(min_height, 48.0)
	if scroll.custom_minimum_size.y < min_h:
		scroll.custom_minimum_size.y = min_h
	var bar := scroll.get_v_scroll_bar()
	if bar != null:
		bar.mouse_filter = Control.MOUSE_FILTER_STOP
		bar.custom_minimum_size.x = maxf(bar.custom_minimum_size.x, 18.0)
		bar.z_index = maxi(bar.z_index, 20)
	for child in scroll.get_children():
		if child is Control and not (child is ScrollBar):
			var c := child as Control
			c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			c.size_flags_vertical = Control.SIZE_SHRINK_BEGIN


static func harden_tree(root: Node, min_height: float = DEFAULT_MIN_HEIGHT) -> void:
	if root == null:
		return
	if root is ScrollContainer:
		harden(root as ScrollContainer, min_height)
	for child in root.get_children():
		harden_tree(child, min_height)


static func scroll_under_point(root: Control, point: Vector2) -> ScrollContainer:
	if root == null or not root.is_visible_in_tree():
		return null
	if not root.get_global_rect().has_point(point):
		return null
	return _find_scroll(root, point, null, INF)


static func _find_scroll(
	n: Node, point: Vector2, best: ScrollContainer, best_area: float
) -> ScrollContainer:
	var found := best
	var area_best := best_area
	if n is ScrollContainer:
		var sc := n as ScrollContainer
		if sc.is_visible_in_tree() and sc.get_global_rect().has_point(point):
			var area := maxf(sc.size.x * sc.size.y, 1.0)
			if found == null or area < area_best:
				found = sc
				area_best = area
	for child in n.get_children():
		found = _find_scroll(child, point, found, area_best)
		if found != null:
			area_best = maxf(found.size.x * found.size.y, 1.0)
	return found


static func apply_wheel(scroll: ScrollContainer, wheel_up: bool, step: int = 48) -> void:
	if scroll == null:
		return
	var delta := -step if wheel_up else step
	scroll.scroll_vertical = maxi(0, scroll.scroll_vertical + delta)


static func is_scrollable(scroll: ScrollContainer) -> bool:
	if scroll == null:
		return false
	var bar := scroll.get_v_scroll_bar()
	if bar != null and bar.max_value > bar.min_value + 1.0:
		return true
	var child_h := 0.0
	for child in scroll.get_children():
		if child is Control and not (child is ScrollBar):
			var c := child as Control
			child_h = maxf(child_h, c.get_combined_minimum_size().y)
			child_h = maxf(child_h, c.size.y)
	return child_h > scroll.size.y + 1.0
