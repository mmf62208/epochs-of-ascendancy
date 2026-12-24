# scripts/ui/EoaConfirmModal.gd
## Dedicated top CanvasLayer for confirmation / action modals.
## Above HUD panels (UILayer 110, Diplomacy/Production/Tech/Agents z-local to that
## layer) and first-session chrome (118–119). Below Command Center (130).
class_name EoaConfirmModal
extends RefCounted

const LAYER := 125
const HOST_NAME := "EoaConfirmModalLayer"
const COL_SCRIM := Color(0.023529, 0.039216, 0.086275, 0.63)


static func layer_index() -> int:
	return LAYER


static func ensure_host() -> CanvasLayer:
	var loop := Engine.get_main_loop() as SceneTree
	if loop == null or loop.root == null:
		return null
	var existing := loop.root.get_node_or_null(HOST_NAME) as CanvasLayer
	if existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion():
		existing.layer = LAYER
		existing.visible = true
		existing.process_mode = Node.PROCESS_MODE_ALWAYS
		return existing
	var layer := CanvasLayer.new()
	layer.name = HOST_NAME
	layer.layer = LAYER
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	loop.root.add_child(layer)
	return layer


static func make_scrim(parent: Node, color: Color = COL_SCRIM) -> ColorRect:
	var scrim := ColorRect.new()
	scrim.name = "Scrim"
	scrim.color = color
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	if parent != null:
		parent.add_child(scrim)
	return scrim


static func make_center(parent: Node) -> CenterContainer:
	var center := CenterContainer.new()
	center.name = "Center"
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	if parent != null:
		parent.add_child(center)
	return center
