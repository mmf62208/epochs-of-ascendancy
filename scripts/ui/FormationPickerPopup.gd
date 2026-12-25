# scripts/ui/FormationPickerPopup.gd
class_name FormationPickerPopup
extends Window

const _UnitIcons = preload("res://scripts/ui/UnitIconLibrary.gd")

signal formation_assigned(formation_id: String)

@export var leader_id: String = ""
@export var country_tag: String = "GER"
@export var leader_name: String = ""

@onready var title_label: Label = $MarginContainer/VBoxContainer/TitleLabel
@onready var search_edit: LineEdit = $MarginContainer/VBoxContainer/SearchEdit
@onready var formation_list: ItemList = $MarginContainer/VBoxContainer/FormationList
@onready var assign_button: Button = $MarginContainer/VBoxContainer/HBoxContainer/AssignButton
@onready var cancel_button: Button = $MarginContainer/VBoxContainer/HBoxContainer/CancelButton

var available_formations: Array[Dictionary] = []
var filtered_formations: Array[Dictionary] = []
var selected_formation_id: String = ""


func _ready() -> void:
	visible = false
	close_requested.connect(_on_cancel_pressed)
	RetrowaveTheme.style_popup_root(self)
	RetrowaveTheme.style_title(title_label, RetrowaveTheme.CYAN)
	RetrowaveTheme.style_search(search_edit)
	search_edit.placeholder_text = "Search formations..."
	RetrowaveTheme.style_item_list(formation_list)
	RetrowaveTheme.style_primary_button(assign_button)
	RetrowaveTheme.style_secondary_button(cancel_button)

	assign_button.disabled = true
	assign_button.pressed.connect(_on_assign_pressed)
	cancel_button.pressed.connect(_on_cancel_pressed)
	search_edit.text_changed.connect(_on_search_changed)
	formation_list.item_selected.connect(_on_formation_selected)

	_update_title()
	_load_available_formations()
	call_deferred("_present_popup")


func _present_popup() -> void:
	if not is_inside_tree():
		return
	var longest := "Assign Italo Balbo to Formation"
	if formation_list != null:
		for i in formation_list.item_count:
			var t := formation_list.get_item_text(i)
			if t.length() > longest.length():
				longest = t
	var sz := RetrowaveTheme.configure_list_picker_window(
		self,
		formation_list,
		longest,
		maxi(formation_list.item_count if formation_list != null else 8, 6),
		360,
		320,
		420,
	)
	if cancel_button != null:
		cancel_button.text = "Close (Esc)"
	popup_centered(sz)
	visible = true
	RetrowaveTheme.attach_modal_scrim(self)


func _update_title() -> void:
	if leader_name.is_empty():
		title_label.text = "Assign Leader to Formation"
		title = "Assign to Formation"
	else:
		title_label.text = "Assign %s to Formation" % leader_name
		title = "Assign %s" % leader_name


func _is_naval_formation(formation: Dictionary) -> bool:
	var ftype := str(formation.get("type", "")).strip_edges().to_lower()
	var cat := str(formation.get("category", "")).strip_edges().to_lower()
	var domain := str(formation.get("domain", "")).strip_edges().to_lower()
	return (
		ftype in ["fleet", "task_force", "naval", "navy", "flotilla", "submarine_flotilla", "carrier_group"]
		or cat.contains("naval") or cat.contains("fleet") or cat.contains("ship") or cat.contains("submarine")
		or domain == "naval"
	)


func _is_air_formation(formation: Dictionary) -> bool:
	var ftype := str(formation.get("type", "")).strip_edges().to_lower()
	var cat := str(formation.get("category", "")).strip_edges().to_lower()
	var domain := str(formation.get("domain", "")).strip_edges().to_lower()
	return (
		ftype in ["air_wing", "air_group", "air_army", "airforce", "air"]
		or cat.contains("air")
		or domain == "air"
	)


func _is_land_formation(formation: Dictionary) -> bool:
	if _is_naval_formation(formation) or _is_air_formation(formation):
		return false
	return true


func _load_available_formations() -> void:
	var raw_formations: Array[Dictionary] = LeaderManager.get_available_formations(country_tag)
	var leader_type := ""
	if not leader_id.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_leader"):
		var ldr: Leader = LeaderManager.get_leader(leader_id)
		if ldr != null:
			leader_type = str(ldr.leader_type).strip_edges().to_lower()
	var is_admiral := leader_type in ["admiral", "naval", "fleet_admiral", "grand_admiral"]
	var is_air_cmd := leader_type in ["air_marshal", "air", "marshal_of_air"]
	var is_land_cmd := leader_type in ["general", "field_marshal", "army", "land"]
	available_formations = []
	for f in raw_formations:
		var naval := _is_naval_formation(f)
		var air := _is_air_formation(f)
		if is_admiral and not naval:
			continue
		if is_air_cmd and not air:
			continue
		if is_land_cmd and (naval or air):
			continue
		available_formations.append(f)
	filtered_formations = available_formations.duplicate()
	selected_formation_id = ""
	assign_button.disabled = true
	_refresh_list()


func _refresh_list() -> void:
	formation_list.clear()

	if filtered_formations.is_empty():
		var empty := "(No available formations)"
		var leader_type := ""
		if not leader_id.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_leader"):
			var ldr: Leader = LeaderManager.get_leader(leader_id)
			if ldr != null:
				leader_type = str(ldr.leader_type).strip_edges().to_lower()
		if leader_type in ["admiral", "naval", "fleet_admiral", "grand_admiral"]:
			empty = "(No naval fleets available)"
		formation_list.add_item(empty)
		return

	for formation in filtered_formations:
		var display_name: String = str(formation.get("name", formation.get("formation_id", "")))
		var formation_type: String = str(formation.get("type", "division"))
		var category: String = str(formation.get("category", ""))
		var pname := str(formation.get("province_name", "")).strip_edges()
		if pname.is_empty() and int(formation.get("province_id", -1)) > 0:
			pname = "#%d" % int(formation.get("province_id", -1))
		var str_pct := int(round(float(formation.get("strength", 1.0)) * 100.0))
		var bits: PackedStringArray = PackedStringArray()
		bits.append(display_name)
		if not formation_type.is_empty():
			bits.append(formation_type)
		if not category.is_empty() and category != formation_type:
			bits.append(category)
		if not pname.is_empty():
			bits.append(pname)
		bits.append("Str %d%%" % str_pct)
		var idx := formation_list.item_count
		formation_list.add_item(" · ".join(bits))
		var tex: Texture2D = _UnitIcons.icon_for_formation_dict(formation as Dictionary, 32)
		if tex != null:
			formation_list.set_item_icon(idx, tex)


func _on_search_changed(new_text: String) -> void:
	var needle := new_text.strip_edges().to_lower()
	filtered_formations.clear()

	for formation in available_formations:
		var display_name: String = str(formation.get("name", "")).to_lower()
		var formation_id: String = str(formation.get("formation_id", "")).to_lower()
		var formation_type: String = str(formation.get("type", "")).to_lower()
		if (
			needle.is_empty()
			or needle in display_name
			or needle in formation_id
			or needle in formation_type
		):
			filtered_formations.append(formation)

	selected_formation_id = ""
	assign_button.disabled = true
	_refresh_list()


func _on_formation_selected(index: int) -> void:
	if index < 0 or index >= filtered_formations.size():
		selected_formation_id = ""
		assign_button.disabled = true
		return
	selected_formation_id = str(filtered_formations[index].get("formation_id", ""))
	assign_button.disabled = selected_formation_id.is_empty()


func _on_assign_pressed() -> void:
	if leader_id.is_empty() or selected_formation_id.is_empty():
		return

	var success: bool = LeaderManager.assign_leader_to_formation(leader_id, selected_formation_id)
	if success:
		formation_assigned.emit(selected_formation_id)
		var main_screen: Node = get_tree().get_first_node_in_group("leader_screen")
		if main_screen != null and main_screen.has_method("refresh_screen"):
			main_screen.call("refresh_screen")

	hide()
	call_deferred("queue_free")


func _on_cancel_pressed() -> void:
	hide()
	call_deferred("queue_free")


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_on_cancel_pressed()
