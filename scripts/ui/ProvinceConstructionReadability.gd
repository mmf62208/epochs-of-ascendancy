# scripts/ui/ProvinceConstructionReadability.gd
## Bump the Province panel "Available Constructions" green middle bonus column
## without editing MapRenderer.gd.
class_name ProvinceConstructionReadability
extends RefCounted

const BONUS_NAME := "ConstructionBonusLabel"
const CONTAINER_NAME := "SpecialSitesContainer"


static func polish_from(origin: Node) -> void:
	if origin == null or not origin.is_inside_tree():
		return
	polish_in_tree(origin.get_tree())


static func polish_in_tree(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var container := tree.root.find_child(CONTAINER_NAME, true, false)
	if container != null:
		polish_container(container)
	var extra: Array[Node] = tree.root.find_children(CONTAINER_NAME, "", true, false)
	for n in extra:
		if n != container:
			polish_container(n)
	_polish_invest_unaffordable(tree.root)


static func _polish_invest_unaffordable(origin: Node) -> void:
	if origin == null:
		return
	var btn := origin.find_child("BtnInvestInfrastructure", true, false) as Button
	var status := origin.find_child("LabelInvestStatus", true, false) as Label
	if btn == null or status == null:
		return
	var tip := str(btn.tooltip_text)
	if not btn.disabled:
		return
	if "Mandate" not in tip and "mandate" not in tip.to_lower():
		return
	status.text = tip
	status.visible = true
	status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status.clip_text = false
	status.add_theme_color_override("font_color", Color("#F26B6B"))
	status.tooltip_text = tip


static func polish_container(container: Node) -> void:
	if container == null or not is_instance_valid(container):
		return
	for child in container.get_children():
		if child is Label:
			var lab := child as Label
			if "Available Constructions" in lab.text:
				_style_header(lab)
		elif child is HBoxContainer:
			_polish_row(child as HBoxContainer)


static func _polish_row(row: HBoxContainer) -> void:
	if row == null:
		return
	var labels: Array[Label] = []
	for c in row.get_children():
		if c is Label:
			labels.append(c as Label)
	if labels.is_empty():
		return
	for lab in labels:
		_rewrite_pp_to_mandate(lab)
	if labels.size() == 1:
		_style_secondary(labels[0])
		return
	# MapRenderer row: [info] [green bonus] [Build]. Middle column is the bonus.
	var bonus := labels[1]
	_style_bonus(bonus)
	if labels[0] != bonus:
		_style_secondary(labels[0])


static func _rewrite_pp_to_mandate(lab: Label) -> void:
	if lab == null:
		return
	var t := str(lab.text)
	if " PP)" in t:
		lab.text = t.replace(" PP)", " Mandate)")
	elif t.ends_with(" PP"):
		lab.text = t.substr(0, t.length() - 3) + " Mandate"
	elif " PP " in t:
		lab.text = t.replace(" PP ", " Mandate ")


static func _style_header(lab: Label) -> void:
	if lab == null:
		return
	var floor_px := _floor_px()
	lab.add_theme_font_size_override("font_size", maxi(floor_px, 14))
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.clip_text = false


static func _style_secondary(lab: Label) -> void:
	if lab == null:
		return
	var floor_px := _floor_px()
	var current := int(lab.get_theme_font_size("font_size"))
	lab.add_theme_font_size_override("font_size", maxi(floor_px, current))
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.clip_text = false
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL


static func _style_bonus(lab: Label) -> void:
	if lab == null:
		return
	if str(lab.name) != BONUS_NAME:
		lab.name = BONUS_NAME
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_bonus_label(lab)
	else:
		lab.add_theme_font_size_override("font_size", _floor_px())
		lab.modulate = Color(0.6, 0.9, 0.7)
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.clip_text = false
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.size_flags_vertical = Control.SIZE_SHRINK_BEGIN


static func _floor_px() -> int:
	if typeof(UiTextScale) != TYPE_NIL:
		return UiTextScale.secondary_floor()
	return 14
