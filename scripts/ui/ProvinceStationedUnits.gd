# scripts/ui/ProvinceStationedUnits.gd
## Compact Stationed Units chips inside the Province Inspector.
## Mounted by ProvinceHudMount — does not edit MapRenderer.gd / scripts/map/.
class_name ProvinceStationedUnits
extends VBoxContainer

const SECTION_NAME := "ProvinceStationedUnits"
const CHIP_PREFIX := "StationedUnitChip_"

signal formation_selected(formation_id: String)

var _pid: int = -1
var _header: Label
var _rows: VBoxContainer
var _empty: Label
var _last_sig: String = ""


func _ready() -> void:
	name = SECTION_NAME
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 4)
	mouse_filter = Control.MOUSE_FILTER_PASS
	_build_chrome()


func bind_province(pid: int) -> void:
	_pid = pid
	refresh()


func refresh() -> void:
	if _rows == null:
		return
	if _pid < 0:
		_last_sig = ""
		for ch in _rows.get_children():
			ch.queue_free()
		visible = false
		return
	var forms: Array = _collect_stationed(_pid)
	var ids: PackedStringArray = PackedStringArray()
	for item in forms:
		ids.append(_formation_id(item))
	ids.sort()
	var sig := "%d|%s" % [_pid, ",".join(ids)]
	if sig == _last_sig:
		return
	_last_sig = sig
	for ch in _rows.get_children():
		ch.queue_free()
	if forms.is_empty():
		visible = false
		if _empty != null:
			_empty.visible = false
		return
	visible = true
	if _header != null:
		_header.text = "Stationed Units · %d" % forms.size()
	if _empty != null:
		_empty.visible = false
	for item in forms:
		_rows.add_child(_make_chip(item))


func find_chip(formation_id: String) -> Button:
	var want := CHIP_PREFIX + formation_id.strip_edges()
	var n := find_child(want, true, false)
	if n is Button:
		return n as Button
	return null


func select_formation(formation_id: String) -> bool:
	var fid := formation_id.strip_edges()
	if fid.is_empty():
		return false
	return _activate_formation(fid)


func _build_chrome() -> void:
	_header = Label.new()
	_header.name = "StationedUnitsHeader"
	_header.text = "Stationed Units"
	_header.add_theme_font_size_override("font_size", 15)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		_header.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		RetrowaveTheme.style_body_label(_header)
	add_child(_header)
	var rule := ColorRect.new()
	rule.name = "StationedUnitsRule"
	rule.custom_minimum_size = Vector2(0, 2)
	rule.color = Color("#33e6ff") if typeof(RetrowaveTheme) == TYPE_NIL else RetrowaveTheme.CYAN
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rule)
	_rows = VBoxContainer.new()
	_rows.name = "StationedUnitsRows"
	_rows.add_theme_constant_override("separation", 3)
	add_child(_rows)
	_empty = Label.new()
	_empty.name = "StationedUnitsEmpty"
	_empty.text = "No units stationed here."
	_empty.visible = false
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_body_label(_empty)
		_empty.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	add_child(_empty)


func _collect_stationed(province_id: int) -> Array:
	var out: Array = []
	if typeof(LeaderManager) == TYPE_NIL or LeaderManager == null:
		return out
	if not ("formations" in LeaderManager):
		return out
	var bag: Variant = LeaderManager.formations
	if not (bag is Dictionary):
		return out
	var d: Dictionary = bag as Dictionary
	for fid_v in d.keys():
		var f: Variant = d[fid_v]
		if f == null or not (f is Object):
			continue
		var fo: Object = f as Object
		if "campaign_inactive" in fo and bool(fo.campaign_inactive):
			continue
		if not ("stationed_province_id" in fo):
			continue
		if int(fo.stationed_province_id) != province_id:
			continue
		var fid := _formation_id(fo)
		if typeof(FormationMovement) != TYPE_NIL and not fid.is_empty():
			if FormationMovement.has_march(fid):
				var order: Dictionary = FormationMovement.get_march(fid)
				var dest := int(order.get("dest_id", -1))
				var otype := str(order.get("order_type", "")).to_lower()
				var rebasing := "rebase" in otype or "transfer" in otype
				if dest > 0 and dest != province_id and rebasing:
					continue
		out.append(fo)
	out.sort_custom(func(a: Variant, b: Variant) -> bool:
		return _chip_sort_key(a) < _chip_sort_key(b)
	)
	return out


func _chip_sort_key(item: Variant) -> String:
	var cat := _formation_category(item)
	var rank := "3"
	if cat == "air":
		rank = "0"
	elif cat == "naval":
		rank = "1"
	elif cat == "space":
		rank = "2"
	return "%s_%s" % [rank, _formation_name(item)]


func _make_chip(item: Variant) -> Control:
	var fid := _formation_id(item)
	var btn := Button.new()
	btn.name = CHIP_PREFIX + (fid if not fid.is_empty() else str(btn.get_instance_id()))
	btn.text = _chip_caption(item)
	btn.tooltip_text = btn.text if fid.is_empty() else "%s\n%s" % [btn.text, fid]
	btn.focus_mode = Control.FOCUS_NONE
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 26)
	btn.add_theme_font_size_override("font_size", 12)
	if typeof(RetrowaveTheme) != TYPE_NIL:
		RetrowaveTheme.style_secondary_button(btn)
	if fid.is_empty():
		btn.disabled = true
	else:
		var captured := fid
		btn.pressed.connect(func() -> void:
			_activate_formation(captured)
		)
	return btn


func _chip_caption(item: Variant) -> String:
	var name_s := _formation_name(item)
	var cat := _formation_category(item)
	if cat == "air":
		return "Air Wing: %s" % name_s
	if cat == "naval":
		return "Fleet: %s" % name_s
	if cat == "space":
		return "Space: %s" % name_s
	return name_s


func _formation_id(item: Variant) -> String:
	if item is Object and "formation_id" in (item as Object):
		return str((item as Object).formation_id).strip_edges()
	if item is Dictionary:
		return str((item as Dictionary).get("formation_id", "")).strip_edges()
	return ""


func _formation_name(item: Variant) -> String:
	if item is Object and "name" in (item as Object):
		var n := str((item as Object).name).strip_edges()
		if not n.is_empty():
			return n
	if item is Dictionary:
		var dn := str((item as Dictionary).get("name", "")).strip_edges()
		if not dn.is_empty():
			return dn
	var fid := _formation_id(item)
	return fid if not fid.is_empty() else "Unit"


func _formation_category(item: Variant) -> String:
	if item is Object:
		var fo: Object = item as Object
		if fo.has_method("get_category"):
			return str(fo.call("get_category")).strip_edges().to_lower()
		if "formation_type" in fo:
			return _category_from_type(str(fo.formation_type))
	if item is Dictionary:
		var d: Dictionary = item
		var cat := str(d.get("category", "")).strip_edges().to_lower()
		if not cat.is_empty():
			return cat
		return _category_from_type(str(d.get("type", d.get("formation_type", ""))))
	return "land"


func _category_from_type(ftype: String) -> String:
	var ft := ftype.strip_edges().to_lower()
	if ft == "space_wing" or ft == "orbital_group" or "space" in ft:
		return "space"
	if ft == "air_wing" or ft == "air_squadron" or ft == "air_group" or "air" in ft:
		return "air"
	if ft == "fleet" or ft == "task_force" or ft == "ship" or "fleet" in ft:
		return "naval"
	return "land"


func _activate_formation(fid: String) -> bool:
	if fid.is_empty():
		return false
	if typeof(LeaderManager) == TYPE_NIL or LeaderManager == null:
		return false
	if not LeaderManager.has_method("get_formation"):
		return false
	var f: Variant = LeaderManager.get_formation(fid)
	if f == null or not (f is Object):
		return false
	var fo: Object = f as Object
	var mr := _map_renderer()
	if mr != null:
		if mr.has_method("_select_map_unit"):
			mr.call("_select_map_unit", fo)
		elif "selected_formation_id" in mr:
			mr.set("selected_formation_id", fid)
		if mr.has_method("_show_unit_detail_popup"):
			mr.call("_show_unit_detail_popup", fo)
	var pop := _unit_detail_popup(mr)
	if pop != null:
		UnitCardCombatStrip.apply_open_fight_visibility(pop, fo)
	formation_selected.emit(fid)
	return pop != null


func _map_renderer() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null:
		mr = tree.root.find_child("MapRenderer", true, false)
	if mr != null:
		return mr
	for n in tree.root.find_children("*", "Node2D", true, false):
		if n != null and n.has_method("_show_unit_detail_popup"):
			return n
	return null


func _unit_detail_popup(mr: Node) -> Node:
	if mr != null:
		var ui: Node = mr.get_node_or_null("UI")
		if ui != null:
			var pop: Node = ui.get_node_or_null("UnitDetailPopup")
			if pop != null:
				return pop
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.find_child("UnitDetailPopup", true, false)
