# scripts/ui/DesignPickerPopup.gd
class_name DesignPickerPopup
extends Window

const _UnitIcons = preload("res://scripts/ui/UnitIconLibrary.gd")

const DEFAULT_WINDOW_SIZE := Vector2i(1120, 640)
const MAX_WINDOW_SIZE := Vector2i(1184, 720)
const ROW_DOMESTIC := Color("#d8f4ff")
const MIN_LIST_HEIGHT := 260
const MAX_LIST_HEIGHT := 420
const TOP_BAR_CLEARANCE := 52
const ROW_INDENT := "    "
const DISPLAY_NAME_MAX_LEN := 36
const DESIGN_LIST_LABEL_MAX_LEN := 64

const TIER_COLOR_ACTIVE := Color("#33e6ff")
const TIER_COLOR_ARCHIVE := Color("#ffb85a")
const TIER_COLOR_LOCKED := Color("#8a9ab8")
const HEADER_DOMESTIC := Color("#33e6ff")
const HEADER_FOREIGN := Color("#88b8ff")
const HEADER_PREVIOUS := Color("#e8b060")
const HEADER_OBSOLETE := Color("#8a92a8")
const HEADER_LOCKED := Color("#7a8aa4")
const ROW_UNIVERSAL := Color("#b8c8e0")
const LOCKED_ROW_BASE := Color("#9aa8c0")
const DIVIDER_COLOR := Color("#3a4460")

const DOMAIN_FILTER_TOOLTIPS: PackedStringArray = [
	"All equipment domains",
	"Land — armor, infantry, artillery",
	"Naval — ships and submarines",
	"Air — aircraft and air wings",
	"Space — orbital and strategic assets",
	"Support — logistics and auxiliary",
]

@export var factory_id: int = 0
@export var province_id: int = 0
@export var country_tag: String = "GER"

@onready var title_label: Label = $MarginContainer/VBoxContainer/TitleLabel
@onready var context_label: Label = $MarginContainer/VBoxContainer/ContextLabel
@onready var domain_filter: OptionButton = $MarginContainer/VBoxContainer/FilterRow/DomainFilter
@onready var show_obsolete_check: CheckBox = (
	$MarginContainer/VBoxContainer/FilterRow/ShowObsoleteCheck
)
var origin_filter: OptionButton = null
@onready var search_edit: LineEdit = $MarginContainer/VBoxContainer/SearchEdit
@onready var legend_label: Label = $MarginContainer/VBoxContainer/LegendLabel
@onready var list_scroll: ScrollContainer = $MarginContainer/VBoxContainer/ListScroll
@onready var design_list: ItemList = $MarginContainer/VBoxContainer/ListScroll/DesignList
@onready var confirm_button: Button = $MarginContainer/VBoxContainer/HBoxContainer/ConfirmButton
@onready var cancel_button: Button = $MarginContainer/VBoxContainer/HBoxContainer/CancelButton
@onready var lock_hint_label: Label = $MarginContainer/VBoxContainer/LockHintLabel

var _list_entries: Array[Dictionary] = []
var _visible_design_count: int = 0
var _hover_tooltip: PanelContainer = null
var _hover_tooltip_label: Label = null
var _hovered_row_idx: int = -1
var selected_design: String = ""
var _relocate_map_button: Button = null
var _relocate_target_pid: int = -1
var _relocate_target_name: String = ""
var _idle_count_spin: SpinBox = null
var _idle_count_label: Label = null
var extra_idle_count: int = 0
var _window_resizing := false
var _info_expanded := false
var _info_toggle: Button = null


func _ready() -> void:
	title = "Select Production Design"
	transparent_bg = false
	unresizable = false
	wrap_controls = false
	always_on_top = true
	mouse_passthrough = false
	close_requested.connect(_on_cancel_pressed)
	_clamp_window_to_viewport()

	RetrowaveTheme.style_popup_root(self)
	var bg := get_node_or_null("Background") as ColorRect
	if bg != null:
		bg.mouse_filter = Control.MOUSE_FILTER_STOP
	RetrowaveTheme.style_title(title_label, RetrowaveTheme.CYAN)
	RetrowaveTheme.style_body_label(context_label)
	context_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	context_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_search(search_edit)
	RetrowaveTheme.style_item_list(design_list)
	RetrowaveTheme.style_primary_button(confirm_button)
	RetrowaveTheme.style_secondary_button(cancel_button)
	_ensure_footer_buttons_unclipped()
	RetrowaveTheme.style_body_label(lock_hint_label)
	RetrowaveTheme.style_body_label(legend_label)
	lock_hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lock_hint_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	legend_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)

	var tag := country_tag.strip_edges().to_upper()
	title_label.text = "Production design — %s" % tag if not tag.is_empty() else "Production design"
	_sync_province_from_factory()
	_ensure_relocate_map_button()
	_update_factory_context_label()
	search_edit.placeholder_text = "Search name, nation, captured, role, year…"
	search_edit.tooltip_text = (
		"All words must match (e.g. panzer captured). "
		+ "Use clear (×) or Esc. Enter selects the first match."
	)
	search_edit.clear_button_enabled = true
	legend_label.text = _legend_key_text()
	show_obsolete_check.button_pressed = false

	_setup_domain_filter()
	_setup_origin_filter()
	_compact_top_bar()
	_ensure_info_toggle()
	_setup_idle_count_row()
	_update_filter_labels()
	_update_default_lock_hint()
	_apply_three_band_layout()

	confirm_button.disabled = true
	confirm_button.pressed.connect(_on_confirm_pressed)
	cancel_button.pressed.connect(_on_cancel_pressed)
	design_list.item_selected.connect(_on_design_selected)
	search_edit.text_changed.connect(_on_search_changed)
	search_edit.text_submitted.connect(_on_search_submitted)
	domain_filter.item_selected.connect(_on_filters_changed)
	if origin_filter != null and not origin_filter.item_selected.is_connected(_on_filters_changed):
		origin_filter.item_selected.connect(_on_filters_changed)
	show_obsolete_check.toggled.connect(_on_filters_changed)
	design_list.item_activated.connect(_on_design_activated)

	var bg_rect := get_node_or_null("Background") as Control
	if bg_rect != null:
		bg_rect.mouse_filter = Control.MOUSE_FILTER_STOP
	_setup_hover_tooltip()
	_rebuild_list()
	_update_legend_visibility()
	search_edit.call_deferred("grab_focus")
	_clamp_window_to_viewport()
	_ensure_window_resize_grip()
	_raise_and_center()
	# Scrim once, after the Window is shown. Do not re-attach from
	# _clamp / _raise_and_center — duplicate layers steal z-order on
	# Godot 4.7 embedded subwindows and the picker draws invisible.
	RetrowaveTheme.attach_modal_scrim(self)


func _legend_key_text() -> String:
	return (
		"ACTIVE: buildable domestic & foreign acquired  ·  "
		+ "ARCHIVE: older lines (toggle above)  ·  LOCKED: needs research\n"
		+ "🏠 Domestic  ·  🌐 ⚔/💰/📜 Foreign  ·  ◇ Universal  ·  ★ sole role  ·  ↺/⏳ archive\n"
		+ "Locked rows need research  ·  Good for/Weak for in context  ·  retool here  ·  relocate line"
	)


func _update_legend_visibility() -> void:
	if legend_label == null:
		return
	legend_label.visible = _info_expanded
	legend_label.tooltip_text = _legend_key_text()


func _clamp_window_to_viewport() -> void:
	unresizable = false
	wrap_controls = false
	always_on_top = true
	transparent_bg = false
	var longest := "ACTIVE — BUILDABLE  ·  🏠 DOMESTIC  ·  previously used"
	RetrowaveTheme.configure_list_picker_window(
		self, design_list, longest, 8, 720, 420, DEFAULT_WINDOW_SIZE.x
	)
	var host := _host_size()
	var side := 48
	var cap_w := clampi(host.x - side, 720, MAX_WINDOW_SIZE.x)
	var cap_h := mini(MAX_WINDOW_SIZE.y, host.y - TOP_BAR_CLEARANCE - 24)
	var want_w := mini(DEFAULT_WINDOW_SIZE.x, cap_w)
	var want_h := mini(DEFAULT_WINDOW_SIZE.y, cap_h)
	min_size = Vector2i(want_w, mini(420, want_h))
	max_size = Vector2i(maxi(host.x - 32, want_w), maxi(host.y - TOP_BAR_CLEARANCE - 8, 420))
	size = Vector2i(want_w, want_h)
	_apply_three_band_layout()
	if cancel_button != null:
		cancel_button.text = "Cancel"
	_ensure_footer_buttons_unclipped()
	_ensure_header_unclipped()


func _apply_three_band_layout() -> void:
	## Compact top + expanding design list + pinned footer. Intro/legend are
	## collapsed by default so the list and Factories/Continue stay on-screen.
	## Do not reset MarginContainer anchors here — that collapses the embedded
	## Window draw rect after popup_centered (R2 invisible-picker regression).
	var vbox := get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	if vbox != null:
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vbox.add_theme_constant_override("separation", 6)
	if title_label != null:
		title_label.visible = false
		title_label.size_flags_vertical = Control.SIZE_SHRINK_END
	if context_label != null:
		context_label.visible = _info_expanded
		context_label.size_flags_vertical = Control.SIZE_SHRINK_END
	if legend_label != null:
		legend_label.visible = _info_expanded
		legend_label.size_flags_vertical = Control.SIZE_SHRINK_END
	if lock_hint_label != null:
		lock_hint_label.visible = _info_expanded
		lock_hint_label.size_flags_vertical = Control.SIZE_SHRINK_END
	if list_scroll != null:
		list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		list_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		list_scroll.custom_minimum_size = Vector2(0, MIN_LIST_HEIGHT)
		list_scroll.clip_contents = true
		list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		list_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	if design_list != null:
		design_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
		design_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		design_list.custom_minimum_size = Vector2(200, 0)
		design_list.add_theme_font_size_override("font_size", RetrowaveTheme.font_px(16))
		design_list.tooltip_text = (
			"Select a design. Extra idle factories can be assigned below. "
			+ _legend_key_text()
		)
	var footer := get_node_or_null("MarginContainer/VBoxContainer/HBoxContainer") as Control
	if footer != null:
		footer.size_flags_vertical = Control.SIZE_SHRINK_END
		footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		footer.clip_contents = false
	_ensure_footer_buttons_unclipped()
	_ensure_header_unclipped()


func _host_size() -> Vector2i:
	if DisplayServer.get_name() != "headless":
		var ds_sz := DisplayServer.window_get_size(0)
		if ds_sz.x >= 320 and ds_sz.y >= 240:
			return ds_sz
	if get_tree() != null and get_tree().root != null:
		var root_sz := get_tree().root.size
		if root_sz.x >= 320 and root_sz.y >= 240:
			return root_sz
	return Vector2i(1280, 800)


func _raise_and_center() -> void:
	always_on_top = true
	unresizable = false
	wrap_controls = false
	exclusive = false
	transparent_bg = false
	var host := _host_size()
	var cap_h := mini(MAX_WINDOW_SIZE.y, host.y - TOP_BAR_CLEARANCE - 24)
	var cap_w := clampi(host.x - 48, 720, MAX_WINDOW_SIZE.x)
	var want := Vector2i(mini(DEFAULT_WINDOW_SIZE.x, cap_w), mini(DEFAULT_WINDOW_SIZE.y, cap_h))
	min_size = Vector2i(want.x, mini(420, want.y))
	size = want
	popup_centered(size)
	size = want
	var pos := position
	pos.y = maxi(pos.y, TOP_BAR_CLEARANCE)
	if pos.y + size.y > host.y - 8:
		pos.y = maxi(TOP_BAR_CLEARANCE, host.y - size.y - 8)
	if pos.x < 8:
		pos.x = 8
	if pos.x + size.x > host.x - 8:
		pos.x = maxi(8, host.x - size.x - 8)
	position = pos
	var p := get_parent()
	if p != null:
		p.move_child(self, p.get_child_count() - 1)


func _ensure_window_resize_grip() -> void:
	if has_node("ResizeGrip"):
		return
	var grip := Control.new()
	grip.name = "ResizeGrip"
	grip.mouse_filter = Control.MOUSE_FILTER_STOP
	grip.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	grip.tooltip_text = "Drag to resize"
	grip.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	grip.offset_left = -18
	grip.offset_top = -18
	grip.offset_right = -2
	grip.offset_bottom = -2
	var mark := Label.new()
	mark.text = "⤡"
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	grip.add_child(mark)
	grip.gui_input.connect(_on_window_resize_grip)
	add_child(grip)


func _on_window_resize_grip(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_window_resizing = mb.pressed
	elif event is InputEventMouseMotion and _window_resizing:
		var mm := event as InputEventMouseMotion
		var host := _host_size()
		var next := size + Vector2i(mm.relative)
		next.x = clampi(next.x, min_size.x, mini(max_size.x, host.x - 16))
		next.y = clampi(next.y, min_size.y, mini(max_size.y, host.y - TOP_BAR_CLEARANCE - 8))
		size = next


func _compact_top_bar() -> void:
	## Filter + obsolete + search + compact map/info all share one row.
	if domain_filter == null or search_edit == null:
		return
	var row := domain_filter.get_parent()
	if row == null or search_edit.get_parent() == row:
		return
	search_edit.get_parent().remove_child(search_edit)
	row.add_child(search_edit)
	search_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	search_edit.custom_minimum_size = Vector2(140, 28)
	if show_obsolete_check != null:
		show_obsolete_check.size_flags_horizontal = Control.SIZE_SHRINK_END
		show_obsolete_check.clip_text = false
		show_obsolete_check.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING


func _ensure_info_toggle() -> void:
	if _info_toggle != null or domain_filter == null:
		return
	var row := domain_filter.get_parent()
	if row == null:
		return
	_info_toggle = Button.new()
	_info_toggle.toggle_mode = true
	_info_toggle.button_pressed = false
	_info_toggle.text = "Info / Legend"
	_info_toggle.tooltip_text = (
		"Show development / unlock intro and the design legend. Hidden by default so the list stays tall."
	)
	_info_toggle.clip_text = false
	_info_toggle.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_info_toggle.custom_minimum_size = Vector2(128, 28)
	_info_toggle.size_flags_horizontal = Control.SIZE_SHRINK_END
	RetrowaveTheme.style_secondary_button(_info_toggle)
	_info_toggle.toggled.connect(_on_info_toggled)
	row.add_child(_info_toggle)


func _on_info_toggled(pressed: bool) -> void:
	_info_expanded = pressed
	_apply_three_band_layout()
	_update_legend_visibility()
	if context_label != null:
		context_label.visible = _info_expanded and not context_label.text.strip_edges().is_empty()
	if lock_hint_label != null:
		lock_hint_label.visible = _info_expanded and not lock_hint_label.text.strip_edges().is_empty()


func _setup_idle_count_row() -> void:
	if _idle_count_spin != null or confirm_button == null:
		return
	var row := confirm_button.get_parent()
	if row == null:
		return
	if row is Control:
		(row as Control).size_flags_vertical = Control.SIZE_SHRINK_END
	_idle_count_label = Label.new()
	_idle_count_label.text = "Factories (1 + idle):"
	_idle_count_label.clip_text = false
	_idle_count_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_idle_count_label.custom_minimum_size = Vector2(168, 0)
	RetrowaveTheme.style_body_label(_idle_count_label)
	_idle_count_spin = SpinBox.new()
	_idle_count_spin.min_value = 1
	_idle_count_spin.max_value = 1
	_idle_count_spin.value = 1
	_idle_count_spin.custom_minimum_size = Vector2(72, 0)
	_idle_count_spin.tooltip_text = "Assign this design to this factory plus extra idle factories of the same type."
	row.add_child(_idle_count_label)
	row.move_child(_idle_count_label, 0)
	row.add_child(_idle_count_spin)
	row.move_child(_idle_count_spin, 1)
	_refresh_idle_count_spin()
	_ensure_footer_buttons_unclipped()


func _refresh_idle_count_spin() -> void:
	if _idle_count_spin == null:
		return
	var idle_n := 1
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("count_idle_factories_for_design"):
		var extra: int = int(
			ProductionManager.count_idle_factories_for_design(country_tag, selected_design, factory_id)
		)
		idle_n = 1 + extra
	_idle_count_spin.max_value = maxi(idle_n, 1)
	if _idle_count_spin.value > _idle_count_spin.max_value:
		_idle_count_spin.value = _idle_count_spin.max_value
	if _idle_count_label != null:
		_idle_count_label.text = "Factories (1 + idle):"
		_idle_count_label.clip_text = false
		_idle_count_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		_idle_count_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_idle_count_spin.tooltip_text = (
		"This factory plus up to %d idle factories of a matching type." % maxi(idle_n - 1, 0)
	)


func _ensure_footer_buttons_unclipped() -> void:
	## 1280×800 used to clip the bottom-right Continue label to "Conti".
	for btn in [cancel_button, confirm_button]:
		if btn == null:
			continue
		btn.clip_text = false
		btn.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		btn.autowrap_mode = TextServer.AUTOWRAP_OFF
		btn.size_flags_horizontal = Control.SIZE_SHRINK_END
		btn.size_flags_vertical = Control.SIZE_SHRINK_END
		var min_w := 112.0 if btn == confirm_button else 88.0
		btn.custom_minimum_size = Vector2(min_w, 32.0)
	if confirm_button != null:
		confirm_button.text = "Continue"
	if cancel_button != null:
		cancel_button.text = "Cancel"


func _ensure_header_unclipped() -> void:
	for ctrl in [show_obsolete_check, origin_filter, domain_filter, _info_toggle, _relocate_map_button]:
		if ctrl == null:
			continue
		if ctrl is Button:
			var btn := ctrl as Button
			btn.clip_text = false
			btn.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			btn.autowrap_mode = TextServer.AUTOWRAP_OFF
	if _info_toggle != null:
		_info_toggle.custom_minimum_size = Vector2(128, 28)
	if _relocate_map_button != null:
		_relocate_map_button.custom_minimum_size = Vector2(118, 28)
		_relocate_map_button.text = "Show on map"
	if search_edit != null:
		search_edit.clip_contents = false


func get_popup_global_rect() -> Rect2:
	return Rect2(Vector2(position), Vector2(size))


func get_global_rect() -> Rect2:
	return get_popup_global_rect()


func _setup_domain_filter() -> void:
	domain_filter.clear()
	var labels := DesignManager.DOMAIN_FILTER_DISPLAY
	if labels.is_empty():
		labels = DesignManager.DOMAIN_FILTER_LABELS
	for i in labels.size():
		domain_filter.add_item(labels[i])
		if i < DOMAIN_FILTER_TOOLTIPS.size():
			domain_filter.set_item_tooltip(i, DOMAIN_FILTER_TOOLTIPS[i])
	domain_filter.tooltip_text = "Filter designs by equipment domain"
	RetrowaveTheme.style_filter_option(domain_filter)
	domain_filter.custom_minimum_size.x = 168.0


func _setup_origin_filter() -> void:
	if origin_filter != null or domain_filter == null:
		return
	var row := domain_filter.get_parent()
	if row == null:
		return
	origin_filter = OptionButton.new()
	origin_filter.name = "OriginFilter"
	origin_filter.add_item("Domestic")
	origin_filter.add_item("Allied")
	origin_filter.add_item("Licensed")
	origin_filter.add_item("All")
	origin_filter.select(0)
	origin_filter.set_item_tooltip(0, "Native designs for this country only")
	origin_filter.set_item_tooltip(1, "Designs from allied nations")
	origin_filter.set_item_tooltip(2, "Licensed or purchased foreign designs")
	origin_filter.set_item_tooltip(3, "Domestic, allied, licensed, and acquired")
	origin_filter.tooltip_text = "Origin: Domestic (default), Allied, Licensed, or All"
	origin_filter.mouse_filter = Control.MOUSE_FILTER_STOP
	origin_filter.custom_minimum_size = Vector2(118, 32)
	RetrowaveTheme.style_filter_option(origin_filter)
	origin_filter.tooltip_text = "Origin: Domestic (default), Allied, Licensed, or All"
	row.add_child(origin_filter)
	row.move_child(origin_filter, domain_filter.get_index() + 1)


func get_origin_filter_key() -> String:
	return _origin_filter_key()


func get_visible_design_ids() -> PackedStringArray:
	var out := PackedStringArray()
	for entry in _list_entries:
		if bool(entry.get("is_header", false)):
			continue
		var did := str(entry.get("design_id", "")).strip_edges()
		if not did.is_empty():
			out.append(did)
	return out


func _origin_filter_key() -> String:
	if origin_filter == null:
		return "domestic"
	match origin_filter.selected:
		1:
			return "allied"
		2:
			return "licensed"
		3:
			return "all"
		_:
			return "domestic"


func _origin_allows(design_id: String, key: String) -> bool:
	if key == "all" or design_id.strip_edges().is_empty():
		return true
	if typeof(DesignManager) == TYPE_NIL:
		return key == "domestic"
	if key == "domestic":
		return DesignManager.is_design_domestic_for(country_tag, design_id)
	if key == "licensed":
		var kind := DesignManager.get_acquisition_kind(country_tag, design_id)
		return kind == DesignManager.ACQUISITION_LICENSED or kind == DesignManager.ACQUISITION_PURCHASED
	if key == "allied":
		var nation := DesignManager.get_design_nation_tag(design_id)
		var tag := country_tag.strip_edges().to_upper()
		if nation.is_empty() or nation == tag:
			return false
		if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("is_allied"):
			return bool(RelationsManager.is_allied(tag, nation))
		return false
	return true


func _filter_id_list_origin(ids: Array, key: String) -> Array:
	if key == "all":
		return ids
	var out: Array = []
	for raw in ids:
		var did := str(raw)
		if _origin_allows(did, key):
			out.append(did)
	return out


func _apply_origin_filter(catalog: Dictionary) -> Dictionary:
	var key := _origin_filter_key()
	if key == "all":
		return catalog
	var domestic_src: Dictionary = catalog.get("domestic", {}) as Dictionary
	var foreign_src: Dictionary = catalog.get("foreign", {}) as Dictionary
	var domestic: Dictionary = {
		"active": [],
		"previously_used": [],
		"obsolete": [],
	}
	var foreign: Dictionary = {
		"active": [],
		"previously_used": [],
		"obsolete": [],
	}
	if key == "domestic":
		for section in ["active", "previously_used", "obsolete"]:
			domestic[section] = _filter_id_list_origin(domestic_src.get(section, []) as Array, key)
		return {
			"domestic": domestic,
			"foreign": foreign,
			"locked_domestic": _filter_id_list_origin(catalog.get("locked_domestic", []) as Array, key),
			"locked_foreign": [],
			"active": domestic["active"],
			"previously_used": domestic["previously_used"],
			"obsolete": domestic["obsolete"],
		}
	for section in ["active", "previously_used", "obsolete"]:
		foreign[section] = _filter_id_list_origin(foreign_src.get(section, []) as Array, key)
		if key == "allied" or key == "licensed":
			# Allied/Licensed can also match acquired rows filed as domestic-universal.
			var extra: Array = _filter_id_list_origin(domestic_src.get(section, []) as Array, key)
			for did in extra:
				if did not in foreign[section]:
					(foreign[section] as Array).append(did)
	return {
		"domestic": domestic,
		"foreign": foreign,
		"locked_domestic": [],
		"locked_foreign": _filter_id_list_origin(catalog.get("locked_foreign", []) as Array, key),
		"active": foreign["active"],
		"previously_used": foreign["previously_used"],
		"obsolete": foreign["obsolete"],
	}


func _get_factory() -> Factory:
	if FactoryManager == null:
		return null
	return FactoryManager.get_factory(factory_id)


func _sync_province_from_factory() -> void:
	if province_id > 0:
		return
	var factory := _get_factory()
	if factory != null:
		province_id = factory.province_id


func _get_province() -> Province:
	if province_id <= 0 or typeof(MapManager) == TYPE_NIL:
		return null
	return MapManager.get_province(province_id)


func _update_factory_context_label() -> void:
	if context_label == null:
		return
	var factory := _get_factory()
	var plain := ""
	if typeof(MapTechnologyContext) != TYPE_NIL and factory != null:
		plain = MapTechnologyContext.build_factory_picker_context_plain(factory, country_tag)
	if plain.is_empty() and factory != null:
		plain = "%s factory" % factory.factory_type.replace("_", " ")
	if plain.is_empty():
		context_label.visible = false
		context_label.text = ""
		return
	if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
		var prov := _get_province()
		if prov != null:
			var banner := MapTechnologyContext.build_design_picker_province_banner_plain(
				prov, country_tag,
			)
			if not banner.is_empty():
				plain += "\n" + banner
			var domain_hint := _domain_province_fit_hint(prov)
			if not domain_hint.is_empty():
				plain += "\n" + domain_hint
			if factory != null:
				var tid_banner := str(factory.current_production_design).strip_edges()
				if not tid_banner.is_empty():
					var act := MapTechnologyContext.build_production_action_plain(
						prov, tid_banner, country_tag, factory,
					)
					if not act.is_empty():
						plain += "\nAction: " + act
	context_label.text = plain
	context_label.visible = _info_expanded and not plain.is_empty()
	var tip_lines: PackedStringArray = [
		"Designs must match factory type, research, province development, and terrain.",
		"Hover rows for fit, lock kind, and retool vs relocate guidance.",
	]
	if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
		var prov_tip := _get_province()
		if prov_tip != null:
			var invest_panel := MapTechnologyContext.build_invest_vs_reloc_panel_plain(
				prov_tip, country_tag,
			)
			if not invest_panel.is_empty():
				tip_lines.append(invest_panel)
			var dev_ctx := MapTechnologyContext.build_development_context_plain(prov_tip, true)
			if not dev_ctx.is_empty():
				tip_lines.append(dev_ctx)
	if province_id > 0 and factory != null:
		var tid_ctx := str(factory.current_production_design).strip_edges()
		if not tid_ctx.is_empty():
			var action := MapTechnologyContext.build_production_action_plain(
				_get_province(), tid_ctx, country_tag, factory,
			)
			if not action.is_empty():
				tip_lines.append("Current line: " + action)
	context_label.tooltip_text = "\n".join(tip_lines)
	_update_relocate_map_button()


func _ensure_relocate_map_button() -> void:
	if _relocate_map_button != null or context_label == null:
		return
	_relocate_map_button = Button.new()
	_relocate_map_button.visible = false
	_relocate_map_button.text = "Show on map"
	_relocate_map_button.clip_text = false
	_relocate_map_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_relocate_map_button.custom_minimum_size = Vector2(118, 28)
	_relocate_map_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	RetrowaveTheme.style_secondary_button(_relocate_map_button)
	_relocate_map_button.pressed.connect(_on_relocate_map_pressed)
	var row := domain_filter.get_parent() if domain_filter != null else context_label.get_parent()
	if row != null:
		row.add_child(_relocate_map_button)


func _update_relocate_map_button() -> void:
	if _relocate_map_button == null:
		return
	_relocate_target_pid = -1
	_relocate_target_name = ""
	var target_name := ""
	if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
		var prov := _get_province()
		if prov != null:
			var design_for_target := selected_design
			if design_for_target.is_empty() and _get_factory() != null:
				design_for_target = str(_get_factory().current_production_design).strip_edges()
			var target: Dictionary = MapTechnologyContext.get_primary_relocate_target(
				prov, country_tag, design_for_target,
			)
			target_name = str(target.get("name", ""))
			_relocate_target_pid = int(target.get("province_id", -1))
			_relocate_target_name = target_name
	var choice: Dictionary = {}
	if province_id > 0:
		var prov_btn := _get_province()
		if prov_btn != null and typeof(MapTechnologyContext) != TYPE_NIL:
			choice = MapTechnologyContext.assess_invest_reloc_choice(prov_btn, country_tag)
	var reloc_strength := str(choice.get("reloc_strength", ""))
	var show_map := (
		_relocate_target_pid > 0
		and _relocate_target_pid != province_id
		and not reloc_strength.is_empty()
	)
	_relocate_map_button.visible = show_map
	if show_map:
		_relocate_map_button.text = "Show on map"
		var headline := str(choice.get("headline", "")).strip_edges()
		var tip := "Opens the world map on %s (#%d) to assign production." % [
			target_name, _relocate_target_pid,
		]
		if not headline.is_empty():
			tip += "\n" + headline
		if reloc_strength == "strong":
			tip += "\n★ Recommended relocate for blocked lines here."
		_relocate_map_button.tooltip_text = tip


func _on_relocate_map_pressed() -> void:
	if _relocate_target_pid < 0 or typeof(MapTechnologyContext) == TYPE_NIL:
		return
	if not MapTechnologyContext.focus_province_on_map(_relocate_target_pid):
		push_warning("DesignPickerPopup: could not focus map on province #%d" % _relocate_target_pid)
		return
	var toast_name := _relocate_target_name
	if toast_name.is_empty():
		toast_name = "province #%d" % _relocate_target_pid
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
		var choice_toast: Dictionary = {}
		var prov_toast := _get_province()
		if prov_toast != null and typeof(MapTechnologyContext) != TYPE_NIL:
			choice_toast = MapTechnologyContext.assess_invest_reloc_choice(prov_toast, country_tag)
		var toast_msg := "Map focused on %s (#%d)" % [toast_name, _relocate_target_pid]
		if str(choice_toast.get("reloc_strength", "")) == "strong":
			toast_msg = "★ Map focused on %s — assign production there" % toast_name
		LeaderEventUI.show_toast(toast_msg, 3.5)


func _evaluate_design_gate(design_id: String) -> Dictionary:
	if typeof(MapTechnologyContext) == TYPE_NIL or province_id <= 0:
		return {"allowed": true}
	var prov := _get_province()
	if prov == null:
		return {"allowed": true}
	return MapTechnologyContext.evaluate_province_design_gate(
		prov, design_id, country_tag, _get_factory(),
	)


func _design_lock_reason(design_id: String) -> String:
	if typeof(MapTechnologyContext) != TYPE_NIL and province_id > 0:
		var reason := MapTechnologyContext.get_province_build_lock_reason(
			province_id, design_id, country_tag, _get_factory(),
		)
		if not reason.is_empty():
			return reason
	if typeof(DesignManager) != TYPE_NIL and not DesignManager.country_may_use_design(country_tag, design_id):
		return "Foreign design — not in national catalog"
	if typeof(TechnologyManager) == TYPE_NIL:
		return "Research required"
	var availability: Dictionary = TechnologyManager.get_design_availability(country_tag, design_id)
	return str(availability.get("reason", "Research required"))


func _design_lock_action(design_id: String) -> String:
	if typeof(MapTechnologyContext) != TYPE_NIL and province_id > 0:
		var action := MapTechnologyContext.get_province_build_lock_action(
			province_id, design_id, country_tag, _get_factory(),
		)
		if not action.is_empty():
			return action
	if typeof(TechnologyManager) == TYPE_NIL:
		return ""
	var availability: Dictionary = TechnologyManager.get_design_availability(country_tag, design_id)
	if not bool(availability.get("available", true)):
		return "Complete %s on the Technology screen." % str(
			availability.get("tech_name", "required research"),
		)
	return ""


func _design_lock_kind_icon(design_id: String) -> String:
	var gate := _evaluate_design_gate(design_id)
	if bool(gate.get("allowed", true)):
		return "Locked"
	match str(gate.get("kind", "tech")):
		"development":
			return "Development"
		"terrain":
			return "Terrain"
		"factory":
			return "Factory"
		"catalog":
			return "Catalog"
		_:
			return "Locked"


func _humanize_lock_reason(reason: String) -> String:
	var t := reason.strip_edges()
	t = t.replace("_", " ")
	if t.length() > 48:
		t = t.left(45) + "…"
	# Prefer role words over truncated tech ids (Monopl… / prop_figh…).
	if "monoplane" in t.to_lower():
		return "Requires Fighter research"
	if "prop_figh" in t.to_lower() or "prop fighter" in t.to_lower():
		return "Requires Fighter research"
	return t


func _is_searching() -> bool:
	return not search_edit.text.strip_edges().is_empty()


func _count_visible_in_list(design_ids: Array, needle: String) -> int:
	var n := 0
	for raw in design_ids:
		if _matches_search(str(raw), needle):
			n += 1
	return n


func _rebuild_list() -> void:
	design_list.clear()
	_list_entries.clear()
	selected_design = ""
	_visible_design_count = 0

	var catalog := _apply_origin_filter(_fetch_catalog())
	var needle := search_edit.text.strip_edges().to_lower()
	var searching := _is_searching()
	_update_legend_visibility()

	var domestic: Dictionary = catalog.get("domestic", {}) as Dictionary
	var foreign: Dictionary = catalog.get("foreign", {}) as Dictionary
	var locked_domestic: Array = catalog.get("locked_domestic", []) as Array
	var locked_foreign: Array = catalog.get("locked_foreign", []) as Array
	var origin_key := _origin_filter_key()
	var show_foreign_empty := not searching and origin_key != "domestic"

	var search_banner_idx := -1
	if searching:
		search_banner_idx = design_list.add_item("  🔍 Searching…")
		design_list.set_item_disabled(search_banner_idx, true)
		design_list.set_item_custom_fg_color(search_banner_idx, RetrowaveTheme.CYAN)
		_list_entries.append(_header_entry())

	var active_domestic: Array = domestic.get("active", []) as Array
	var active_foreign: Array = foreign.get("active", []) as Array
	var active_visible := _count_visible_in_list(active_domestic, needle) + _count_visible_in_list(
		active_foreign,
		needle,
	)
	if active_visible > 0 or not searching:
		_append_tier_header("ACTIVE — BUILDABLE", TIER_COLOR_ACTIVE)
		if not searching:
			_append_active_tier_hint()
		var had_domestic_active := _append_design_section(
			"🏠 DOMESTIC",
			active_domestic,
			DesignManager.DesignStatus.ACTIVE,
			needle,
			false,
			false,
			false,
			HEADER_DOMESTIC,
		)
		if had_domestic_active and origin_key != "domestic":
			_append_section_divider()
		if origin_key != "domestic":
			_append_design_section(
				"🌐 FOREIGN ACQUIRED",
				active_foreign,
				DesignManager.DesignStatus.ACTIVE,
				needle,
				true,
				false,
				show_foreign_empty,
				HEADER_FOREIGN,
			)

	if show_obsolete_check.button_pressed:
		var arch_dom_pu: Array = domestic.get("previously_used", []) as Array
		var arch_for_pu: Array = foreign.get("previously_used", []) as Array
		var arch_dom_ob: Array = domestic.get("obsolete", []) as Array
		var arch_for_ob: Array = foreign.get("obsolete", []) as Array
		var archive_visible := (
			_count_visible_in_list(arch_dom_pu, needle)
			+ _count_visible_in_list(arch_for_pu, needle)
			+ _count_visible_in_list(arch_dom_ob, needle)
			+ _count_visible_in_list(arch_for_ob, needle)
		)
		if archive_visible > 0 or not searching:
			_append_tier_header("ARCHIVE — OLDER LINES", TIER_COLOR_ARCHIVE)
			if not searching:
				_append_archive_tier_hint()
			var had_archive := false
			var section_added := _append_design_section(
				"↺ PREVIOUSLY USED · 🏠 DOMESTIC",
				arch_dom_pu,
				DesignManager.DesignStatus.PREVIOUSLY_USED,
				needle,
				false,
				false,
				false,
				HEADER_PREVIOUS,
			)
			if section_added:
				_append_section_divider()
			had_archive = section_added
			section_added = _append_design_section(
				"↺ PREVIOUSLY USED · 🌐 FOREIGN",
				arch_for_pu,
				DesignManager.DesignStatus.PREVIOUSLY_USED,
				needle,
				true,
				false,
				false,
				HEADER_PREVIOUS,
			)
			if section_added:
				_append_section_divider()
			had_archive = had_archive or section_added
			section_added = _append_design_section(
				"⏳ OBSOLETE · 🏠 DOMESTIC",
				arch_dom_ob,
				DesignManager.DesignStatus.OBSOLETE,
				needle,
				false,
				false,
				false,
				HEADER_OBSOLETE,
			)
			if section_added:
				_append_section_divider()
			had_archive = had_archive or section_added
			section_added = _append_design_section(
				"⏳ OBSOLETE · 🌐 FOREIGN",
				arch_for_ob,
				DesignManager.DesignStatus.OBSOLETE,
				needle,
				true,
				false,
				false,
				HEADER_OBSOLETE,
			)
			had_archive = had_archive or section_added
			if not had_archive and not searching:
				var note_idx := design_list.add_item("      No archive entries match the current filters")
				design_list.set_item_disabled(note_idx, true)
				design_list.set_item_custom_fg_color(note_idx, RetrowaveTheme.TEXT_DIM)
				_list_entries.append(_header_entry())

	var locked_visible := _count_visible_in_list(locked_domestic, needle) + _count_visible_in_list(
		locked_foreign,
		needle,
	)
	if locked_visible > 0 or (not searching and (not locked_domestic.is_empty() or not locked_foreign.is_empty())):
		_append_tier_header("LOCKED — RESEARCH REQUIRED", TIER_COLOR_LOCKED)
		if not searching:
			_append_locked_tier_hint()
		var had_locked_domestic := _append_design_section(
			"Locked · Domestic",
			locked_domestic,
			DesignManager.DesignStatus.ACTIVE,
			needle,
			false,
			true,
			false,
			HEADER_LOCKED,
		)
		if had_locked_domestic:
			_append_section_divider()
		_append_design_section(
			"Locked · Foreign",
			locked_foreign,
			DesignManager.DesignStatus.ACTIVE,
			needle,
			true,
			true,
			false,
			HEADER_LOCKED,
		)

	if search_banner_idx >= 0:
		var q := search_edit.text.strip_edges()
		design_list.set_item_text(
			search_banner_idx,
			"  🔍 «%s» — %d shown" % [q, _visible_design_count] if _visible_design_count > 0
			else "  🔍 «%s» — no matches (clear search or change filters)" % q,
		)

	if not _list_has_design_rows():
		for line in _global_empty_lines(needle, catalog):
			var idx := design_list.add_item(line)
			design_list.set_item_disabled(idx, true)
			design_list.set_item_custom_fg_color(idx, RetrowaveTheme.TEXT_DIM)
			_list_entries.append(_header_entry())

	_clamp_window_to_viewport()
	_sync_list_scroll_size()
	_scroll_list_to_top()
	confirm_button.disabled = true
	_update_summary_hint(catalog)
	_update_lock_hint()


func _header_entry() -> Dictionary:
	return {"design_id": "", "is_header": true, "status": -1, "foreign": false, "locked": false}


func _list_has_design_rows() -> bool:
	for entry in _list_entries:
		if bool(entry.get("is_header", true)):
			continue
		if not str(entry.get("design_id", "")).is_empty():
			return true
	return false


func _update_summary_hint(catalog: Dictionary) -> void:
	var domestic: Dictionary = catalog.get("domestic", {}) as Dictionary
	var foreign: Dictionary = catalog.get("foreign", {}) as Dictionary
	var active_n := (domestic.get("active", []) as Array).size() + (foreign.get("active", []) as Array).size()
	var foreign_n := (foreign.get("active", []) as Array).size()
	var locked_n := (catalog.get("locked_domestic", []) as Array).size() + (
		catalog.get("locked_foreign", []) as Array
	).size()
	var parts: PackedStringArray = ["%d buildable" % active_n]
	if foreign_n > 0:
		parts.append("%d foreign" % foreign_n)
	if locked_n > 0:
		parts.append("%d locked" % locked_n)
	if show_obsolete_check.button_pressed:
		var arch := (domestic.get("previously_used", []) as Array).size()
		arch += (foreign.get("previously_used", []) as Array).size()
		arch += (domestic.get("obsolete", []) as Array).size()
		arch += (foreign.get("obsolete", []) as Array).size()
		if arch > 0:
			parts.append("%d archive" % arch)
	var domain_label := _domain_filter_label()
	var origin_label := "Domestic"
	if origin_filter != null and origin_filter.selected >= 0:
		origin_label = origin_filter.get_item_text(origin_filter.selected)
	var needle := search_edit.text.strip_edges() if _is_searching() else ""
	var summary := "%s · %s · %s" % [" · ".join(parts), origin_label, domain_label]
	if not needle.is_empty():
		if _visible_design_count == 0:
			summary = "Search «%s» · no matches · %s" % [needle, domain_label]
		else:
			summary = "Search «%s» · %d shown · %s" % [needle, _visible_design_count, domain_label]
	lock_hint_label.text = summary
	lock_hint_label.tooltip_text = summary
	_apply_lock_hint_visibility()
	if not needle.is_empty() and _visible_design_count == 0:
		lock_hint_label.add_theme_color_override("font_color", RetrowaveTheme.MAGENTA)
	else:
		lock_hint_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)


func _domain_filter_label() -> String:
	var labels := DesignManager.DOMAIN_FILTER_DISPLAY
	if labels.is_empty():
		labels = DesignManager.DOMAIN_FILTER_LABELS
	var idx := domain_filter.selected
	if idx >= 0 and idx < labels.size():
		return labels[idx]
	return "All domains"


func _design_fit_sort_key(design_id: String) -> int:
	var prov := _get_province()
	if prov == null or typeof(MapTechnologyContext) == TYPE_NIL:
		return 50
	var fit: Dictionary = MapTechnologyContext.evaluate_design_province_fit(
		prov, design_id, country_tag, _get_factory(),
	)
	match str(fit.get("rating", "")):
		"good":
			return 0
		"fair":
			return 1
		"poor":
			return 2
		"blocked":
			return 3
		_:
			return 4


func _domain_province_fit_hint(province: Province) -> String:
	if province == null or typeof(DesignManager) == TYPE_NIL or typeof(MapTechnologyContext) == TYPE_NIL:
		return ""
	if domain_filter.selected <= 0:
		return ""
	var domain := DesignManager.domain_from_filter_index(domain_filter.selected)
	if domain.is_empty():
		return ""
	var profile: Dictionary = MapTechnologyContext.assess_province_production_profile(province)
	for g in profile.get("good", []) as Array:
		if domain in str(g).to_lower():
			return "Filtered %s: strong province for this domain" % domain
	for w in profile.get("weak", []) as Array:
		if domain in str(w).to_lower():
			return "Filtered %s: weak here — use ↗ rows or another province" % domain
	return "Filter %s: acceptable for production here" % domain


func _global_empty_lines(needle: String, catalog: Dictionary) -> PackedStringArray:
	var lines := PackedStringArray()
	if not needle.is_empty():
		lines.append("  No designs match «%s»" % needle)
		lines.append("      Try fewer words, a design id fragment, or clear search (×)")
		lines.append("      Search matches name, nation, captured/purchased, role, and year")
		if not show_obsolete_check.button_pressed:
			lines.append("      Enable «Show older designs» for archive lines")
		return lines
	var domain := _domain_filter_label()
	var origin_label := "Domestic"
	if origin_filter != null and origin_filter.selected >= 0:
		origin_label = origin_filter.get_item_text(origin_filter.selected)
	lines.append("  No buildable designs for %s · %s" % [origin_label, domain])
	if _origin_filter_key() != "all":
		lines.append("      Switch Origin to All, Allied, or Licensed to see foreign lines")
	var fac_empty := _get_factory()
	if fac_empty != null and str(fac_empty.factory_type).strip_edges().to_lower() != "shipyard":
		lines.append("      Note: Naval hulls require a Shipyard at a coastal port province.")
	lines.append("      Change domain filter or unlock lines in Technology")
	if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
		var prov_empty := _get_province()
		if prov_empty != null:
			var rec: Dictionary = MapTechnologyContext.get_relocate_recommendation(
				prov_empty, country_tag,
			)
			var tgt := MapTechnologyContext.normalize_relocate_label(
				str(rec.get("primary_target", "")),
			)
			if not tgt.is_empty():
				lines.append(
					"      Nothing buildable here — try ↗ %s or raise development" % tgt
				)
			var growth := MapTechnologyContext.build_development_growth_plain(prov_empty)
			if not growth.is_empty():
				lines.append("      " + growth)
	var foreign_n := (catalog.get("foreign", {}) as Dictionary).get("active", []) as Array
	if foreign_n.is_empty():
		lines.append("      Foreign lines appear after capture, trade, or licensing")
	return lines


func _append_tier_header(title: String, accent: Color) -> bool:
	var idx := design_list.add_item("▌ %s" % title)
	design_list.set_item_disabled(idx, true)
	design_list.set_item_custom_fg_color(idx, accent)
	_list_entries.append(_header_entry())
	return true


func _append_active_tier_hint() -> void:
	var hint := "      Buildable domestic and foreign-acquired lines"
	match _origin_filter_key():
		"domestic":
			hint = "      Domestic designs only — switch Origin to Allied / Licensed / All"
		"allied":
			hint = "      Allied-nation designs (toggle Origin for Domestic / Licensed / All)"
		"licensed":
			hint = "      Licensed and purchased designs (toggle Origin for Domestic / All)"
		_:
			hint = "      Buildable domestic and foreign-acquired lines"
	var fac_hint := _get_factory()
	if fac_hint != null and str(fac_hint.factory_type).strip_edges().to_lower() != "shipyard":
		hint += "  ·  Naval hulls require a Shipyard"
	var idx := design_list.add_item(hint)
	design_list.set_item_disabled(idx, true)
	design_list.set_item_custom_fg_color(idx, RetrowaveTheme.TEXT_DIM)
	_list_entries.append(_header_entry())


func _append_archive_tier_hint() -> void:
	var idx := design_list.add_item("      Previously used and obsolete lines (domestic & foreign)")
	design_list.set_item_disabled(idx, true)
	design_list.set_item_custom_fg_color(idx, RetrowaveTheme.TEXT_DIM)
	_list_entries.append(_header_entry())


func _append_locked_tier_hint() -> void:
	var idx := design_list.add_item("      Unlock via Technology — rows are preview-only")
	design_list.set_item_disabled(idx, true)
	design_list.set_item_custom_fg_color(idx, RetrowaveTheme.TEXT_DIM)
	_list_entries.append(_header_entry())


func _append_foreign_empty_block(section_title: String, header_color: Color) -> void:
	var header_idx := design_list.add_item("  %s  (0)" % section_title)
	design_list.set_item_disabled(header_idx, true)
	design_list.set_item_custom_fg_color(header_idx, header_color)
	_list_entries.append(_header_entry())
	for hint in [
		"      No captured, purchased, or licensed designs for this filter.",
		"      ⚔ Capture in war  ·  💰 Purchase on the market  ·  📜 License from allies.",
		"      Completed acquisitions appear here automatically.",
	]:
		var hint_idx := design_list.add_item(hint)
		design_list.set_item_disabled(hint_idx, true)
		design_list.set_item_custom_fg_color(hint_idx, RetrowaveTheme.TEXT_DIM)
		_list_entries.append(_header_entry())


func _append_section_divider() -> void:
	var idx := design_list.add_item("  ─── domestic / foreign ───")
	design_list.set_item_disabled(idx, true)
	design_list.set_item_custom_fg_color(idx, DIVIDER_COLOR)
	_list_entries.append(_header_entry())


func _append_design_section(
	title: String,
	design_ids: Array,
	status: DesignManager.DesignStatus,
	needle: String,
	is_foreign: bool,
	locked_section: bool,
	show_empty_note: bool,
	header_color: Color,
) -> bool:
	var sorted: Array[String] = []
	if typeof(DesignManager) != TYPE_NIL:
		sorted = DesignManager.sort_design_ids_for_display(design_ids)
	var visible: Array[String] = []
	var seen_keys: Dictionary = {}
	for design_id in sorted:
		if not _matches_search(design_id, needle):
			continue
		var dedup_key := _design_dedup_key(design_id)
		if seen_keys.has(dedup_key):
			var prev_idx: int = int(seen_keys[dedup_key])
			if _prefer_canonical_design_id(design_id, visible[prev_idx]):
				visible[prev_idx] = design_id
			continue
		seen_keys[dedup_key] = visible.size()
		visible.append(design_id)
	if visible.is_empty():
		if not show_empty_note:
			return false
		if is_foreign:
			_append_foreign_empty_block(title, header_color)
		else:
			var empty_idx := design_list.add_item("  %s  (0)" % title)
			design_list.set_item_disabled(empty_idx, true)
			design_list.set_item_custom_fg_color(empty_idx, RetrowaveTheme.TEXT_DIM)
			_list_entries.append(_header_entry())
			var hint_idx := design_list.add_item("      No designs in this section for the current filter.")
			design_list.set_item_disabled(hint_idx, true)
			design_list.set_item_custom_fg_color(hint_idx, RetrowaveTheme.TEXT_DIM)
			_list_entries.append(_header_entry())
		return false

	var header_idx := design_list.add_item("  %s  (%d)" % [title, visible.size()])
	design_list.set_item_disabled(header_idx, true)
	design_list.set_item_custom_fg_color(header_idx, header_color)
	_list_entries.append(_header_entry())

	var sub := _section_subtitle(status, is_foreign, locked_section)
	if not sub.is_empty():
		var sub_idx := design_list.add_item("      %s" % sub)
		design_list.set_item_disabled(sub_idx, true)
		design_list.set_item_custom_fg_color(sub_idx, RetrowaveTheme.TEXT_DIM)
		_list_entries.append(_header_entry())

	for design_id in visible:
		var row_idx := design_list.add_item(
			ROW_INDENT + _design_list_label(design_id, status, is_foreign, locked_section),
		)
		design_list.set_item_tooltip(row_idx, _design_row_tooltip_short(design_id, status, locked_section))
		var dtex: Texture2D = _UnitIcons.icon_for_design_id(str(design_id), 32)
		if dtex != null:
			design_list.set_item_icon(row_idx, dtex)
		_list_entries.append({
			"design_id": design_id,
			"is_header": false,
			"status": status,
			"foreign": is_foreign,
			"locked": locked_section,
		})
		_apply_row_color(row_idx, design_id, status, is_foreign, locked_section)
		design_list.set_item_disabled(row_idx, locked_section or not _is_design_selectable(design_id))
		_visible_design_count += 1
	return true


func _design_row_tooltip_short(
	design_id: String,
	status: DesignManager.DesignStatus,
	locked_section: bool,
) -> String:
	var display := design_id
	if GameData.design_data != null:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null and not template.display_name.is_empty():
			display = template.display_name
	var origin := ""
	if typeof(DesignManager) != TYPE_NIL:
		origin = DesignManager.format_origin_badge(country_tag, design_id)
	var year := 0
	if typeof(DesignManager) != TYPE_NIL:
		year = DesignManager.get_unlock_year(design_id)
	var bits: PackedStringArray = [display]
	if not origin.is_empty():
		bits.append(origin)
	if year > 0:
		bits.append(str(year))
	if locked_section:
		bits.append(_lock_suffix(design_id))
	match status:
		DesignManager.DesignStatus.PREVIOUSLY_USED:
			bits.append("Previously used")
		DesignManager.DesignStatus.OBSOLETE:
			bits.append("Obsolete")
	return " · ".join(bits)


func _design_row_tooltip(
	design_id: String,
	status: DesignManager.DesignStatus,
	locked_section: bool,
) -> String:
	var lines: PackedStringArray = []
	if GameData.design_data != null:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null and not template.display_name.is_empty():
			lines.append(template.display_name)
	lines.append(design_id)
	if typeof(DesignManager) != TYPE_NIL:
		lines.append(DesignManager.format_origin_tooltip(country_tag, design_id))
		lines.append("Service: %s" % DesignManager.get_unlock_year(design_id))
		var role := DesignManager.get_lifecycle_role(design_id)
		if not role.is_empty():
			lines.append("Role: %s" % role.replace("_", " "))
	if typeof(ProductionManager) != TYPE_NIL:
		var role_h := str(ProductionManager.role_label_for_design(design_id))
		if not role_h.is_empty():
			lines.append("Role: %s" % role_h)
	elif GameData.design_data != null:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null:
			lines.append("Role: %s" % ProductionCostCalculator.role_label_for_category(
				ProductionCostCalculator.infer_category(template)
			))
	match status:
		DesignManager.DesignStatus.PREVIOUSLY_USED:
			lines.append("Previously used in this role — still authorized for production.")
		DesignManager.DesignStatus.OBSOLETE:
			lines.append("Obsolete line — suitable for export stock or emergency runs.")
	if locked_section:
		lines.append(_lock_suffix(design_id))
		if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
			var prov_locked := _get_province()
			if prov_locked != null:
				var fit_locked := MapTechnologyContext.build_design_province_fit_plain(
					prov_locked, design_id, country_tag, _get_factory(),
				)
				if not fit_locked.is_empty():
					lines.append(fit_locked)
	else:
		var lock_reason := _design_lock_reason(design_id)
		var has_province_lock := (
			not lock_reason.is_empty() and lock_reason != "Research required"
		)
		if has_province_lock:
			lines.append(lock_reason)
			var lock_action := _design_lock_action(design_id)
			if not lock_action.is_empty():
				lines.append("→ %s" % lock_action)
		if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
			var prov := _get_province()
			if prov != null:
				lines.append(
					"Province: dev %d · %s%s"
					% [
						prov.development_level,
						str(prov.terrain).capitalize(),
						" · port" if prov.resolve_has_port() else "",
					]
				)
				var profile := MapTechnologyContext.build_province_production_profile_plain(prov)
				if not profile.is_empty():
					lines.append(profile)
				var fit_line := MapTechnologyContext.build_design_province_fit_plain(
					prov, design_id, country_tag, _get_factory(),
				)
				if not fit_line.is_empty():
					lines.append(fit_line)
				var action := MapTechnologyContext.build_production_action_plain(
					prov, design_id, country_tag, _get_factory(),
				)
				if not action.is_empty():
					lines.append("Action: " + action)
				if has_province_lock:
					var strategic := MapTechnologyContext.build_design_strategic_action_plain(
						prov, design_id, country_tag, _get_factory(),
					)
					if not strategic.is_empty() and strategic not in fit_line:
						lines.append(strategic)
	if (
		typeof(DesignManager) != TYPE_NIL
		and not DesignManager.is_design_factory_compatible(design_id, _get_factory())
	):
		lines.append("Needs a shipyard factory at a port.")
	if (
		typeof(DesignManager) != TYPE_NIL
		and DesignManager.is_only_design_in_role(country_tag, design_id)
	):
		lines.append("Only design remaining in this equipment role.")
	return "\n".join(lines)


func _matches_search(design_id: String, needle: String) -> bool:
	if needle.is_empty():
		return true
	var blob := ""
	if typeof(DesignManager) != TYPE_NIL:
		blob = DesignManager.design_row_search_blob(country_tag, design_id)
	else:
		blob = design_id.replace("_", " ").to_lower()
	for token in needle.split(" ", false):
		var t := token.strip_edges().to_lower()
		if t.is_empty():
			continue
		if blob.contains(t):
			continue
		# Allow searching "captured" / "purchased" style tokens against badge text
		if t in ["cap", "capture", "captured"] and ("captured" in blob or "⚔" in blob):
			continue
		if t in ["buy", "bought", "purchase", "purchased"] and ("purchased" in blob or "💰" in blob):
			continue
		if t in ["license", "licensed"] and ("licensed" in blob or "📜" in blob):
			continue
		return false
	return true


func _fetch_catalog() -> Dictionary:
	if typeof(DesignManager) == TYPE_NIL:
		return {
			"domestic": {"active": [], "previously_used": [], "obsolete": []},
			"foreign": {"active": [], "previously_used": [], "obsolete": []},
			"locked_domestic": [],
			"locked_foreign": [],
		}
	return DesignManager.get_designs_for_picker(
		country_tag,
		DesignManager.domain_from_filter_index(domain_filter.selected),
		show_obsolete_check.button_pressed,
		_get_factory(),
		true,
	)


func _section_subtitle(
	status: DesignManager.DesignStatus,
	is_foreign: bool,
	locked_section: bool,
) -> String:
	if locked_section:
		if is_foreign:
			return "Complete research to produce this acquired design"
		return "Complete research to unlock domestic production"
	if is_foreign:
		match status:
			DesignManager.DesignStatus.PREVIOUSLY_USED:
				return "Superseded in role — still buildable for reserves"
			DesignManager.DesignStatus.OBSOLETE:
				return "Legacy foreign stock — emergency or export runs"
			_:
				return "Captured, purchased, or licensed equipment"
	match status:
		DesignManager.DesignStatus.ACTIVE:
			return "Current lines for your nation and filter"
		DesignManager.DesignStatus.PREVIOUSLY_USED:
			return "Older domestic lines — rebuilds and reserves"
		DesignManager.DesignStatus.OBSOLETE:
			return "Aged out — export or emergency production"
		_:
			return ""


func _truncate_list_label(text: String, max_len: int = DESIGN_LIST_LABEL_MAX_LEN) -> String:
	if text.length() <= max_len:
		return text
	return text.left(maxi(1, max_len - 1)) + "…"


func _design_list_label(
	design_id: String,
	status: DesignManager.DesignStatus,
	is_foreign: bool,
	locked_section: bool,
) -> String:
	var display := design_id
	if GameData.design_data != null:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null and not template.display_name.is_empty():
			display = template.display_name

	var origin := "◇ Universal"
	if typeof(DesignManager) != TYPE_NIL:
		origin = DesignManager.format_origin_badge(country_tag, design_id)

	var status_mark := ""
	match status:
		DesignManager.DesignStatus.PREVIOUSLY_USED:
			status_mark = "↺ "
		DesignManager.DesignStatus.OBSOLETE:
			status_mark = "⏳ "

	var role_mark := ""
	if (
		not locked_section
		and typeof(DesignManager) != TYPE_NIL
		and DesignManager.is_only_design_in_role(country_tag, design_id)
	):
		role_mark = "★ "

	display = _truncate_list_label(display, DISPLAY_NAME_MAX_LEN)
	var badge := "[%s]" % origin
	var ship := ""
	if typeof(DesignManager) != TYPE_NIL and not DesignManager.is_design_factory_compatible(
		design_id,
		_get_factory(),
	):
		ship = "  ·  shipyard"

	var role := ""
	var pp := 0.0
	var noun := "units"
	if typeof(ProductionManager) != TYPE_NIL:
		role = ProductionManager.role_label_for_design(design_id)
		pp = ProductionManager.verified_production_cost(design_id)
		noun = ProductionManager.unit_noun_for_design(design_id)
	elif GameData.design_data != null:
		var template: UnitTemplate = GameData.design_data.get_template(design_id)
		if template != null:
			role = ProductionCostCalculator.role_label_for_category(
				ProductionCostCalculator.infer_category(template)
			)
			pp = ProductionCostCalculator.verified_production_cost(template, GameData.design_data, {})
			noun = ProductionCostCalculator.unit_noun_for_category(
				ProductionCostCalculator.infer_category(template), design_id
			)
	var daily := 0.0
	if pp > 0.0:
		daily = ProductionCostCalculator.get_base_daily_points() / pp
	var stats := ""
	if pp > 0.0:
		stats = "  ·  %.0f PP  ·  ~%.1f %s/day" % [pp, daily, noun]
	if not role.is_empty():
		stats = "  ·  %s%s" % [role, stats]

	if locked_section:
		var line := "%s  ·  %s  ·  %s%s%s" % [
			_lock_suffix(design_id),
			display,
			badge,
			ship,
			stats,
		]
		return line

	var line := "%s%s%s  ·  %s%s%s" % [role_mark, status_mark, display, badge, ship, stats]
	return line


func _lock_prefix(design_id: String) -> String:
	return "Locked: %s" % _lock_suffix(design_id)


func _lock_suffix(design_id: String) -> String:
	var reason := _design_lock_reason(design_id)
	if reason.is_empty():
		return "Locked — research required"
	return "Locked — %s" % _humanize_lock_reason(reason)


func _apply_row_color(
	row_idx: int,
	design_id: String,
	status: DesignManager.DesignStatus,
	is_foreign: bool,
	locked_section: bool,
) -> void:
	if locked_section:
		var locked_base := LOCKED_ROW_BASE
		if is_foreign and typeof(DesignManager) != TYPE_NIL:
			locked_base = locked_base.lerp(
				DesignManager.acquisition_row_color(country_tag, design_id),
				0.35,
			)
		design_list.set_item_custom_fg_color(row_idx, locked_base.lerp(RetrowaveTheme.TEXT_PRIMARY, 0.12))
		return
	if (
		not is_foreign
		and typeof(DesignManager) != TYPE_NIL
		and DesignManager.is_only_design_in_role(country_tag, design_id)
	):
		design_list.set_item_custom_fg_color(row_idx, RetrowaveTheme.SUCCESS)
		return
	if is_foreign and typeof(DesignManager) != TYPE_NIL:
		design_list.set_item_custom_fg_color(
			row_idx,
			DesignManager.acquisition_row_color(country_tag, design_id),
		)
		return
	if typeof(DesignManager) != TYPE_NIL:
		var nation := DesignManager.get_design_nation_tag(design_id)
		if nation.is_empty():
			design_list.set_item_custom_fg_color(row_idx, ROW_UNIVERSAL)
			return
		if status == DesignManager.DesignStatus.ACTIVE:
			design_list.set_item_custom_fg_color(row_idx, ROW_DOMESTIC)
			return
	match status:
		DesignManager.DesignStatus.PREVIOUSLY_USED:
			design_list.set_item_custom_fg_color(row_idx, HEADER_PREVIOUS)
		DesignManager.DesignStatus.OBSOLETE:
			design_list.set_item_custom_fg_color(row_idx, HEADER_OBSOLETE)
		_:
			if (
				typeof(DesignManager) != TYPE_NIL
				and DesignManager.get_design_domain(design_id) == DesignManager.DOMAIN_SPACE
			):
				design_list.set_item_custom_fg_color(row_idx, RetrowaveTheme.MAGENTA)
			else:
				design_list.set_item_custom_fg_color(row_idx, RetrowaveTheme.TEXT_PRIMARY)


func _sync_list_scroll_size() -> void:
	if design_list != null:
		design_list.custom_minimum_size.y = 0
		design_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
	if list_scroll == null:
		return
	list_scroll.custom_minimum_size.y = MIN_LIST_HEIGHT
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_lock_hint_visibility()


func _apply_lock_hint_visibility() -> void:
	if lock_hint_label == null:
		return
	lock_hint_label.visible = _info_expanded and not lock_hint_label.text.strip_edges().is_empty()
	if confirm_button != null and not lock_hint_label.text.strip_edges().is_empty():
		confirm_button.tooltip_text = lock_hint_label.text


func _scroll_list_to_top() -> void:
	list_scroll.set_deferred("scroll_vertical", 0)


func _is_design_selectable(design_id: String) -> bool:
	if typeof(DesignManager) != TYPE_NIL:
		if not DesignManager.is_design_factory_compatible(design_id, _get_factory()):
			return false
	if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
		var prov := _get_province()
		if prov != null:
			var gate := MapTechnologyContext.evaluate_province_design_gate(
				prov, design_id, country_tag, _get_factory(),
			)
			return bool(gate.get("allowed", true))
	return _factory_allows_design(design_id)


func _factory_allows_design(design_id: String) -> bool:
	if typeof(TechnologyManager) == TYPE_NIL:
		return true
	return bool(
		TechnologyManager.factory_can_build_design(country_tag, _get_factory(), design_id).get(
			"allowed",
			true,
		)
	)


func _on_search_changed(_new_text: String) -> void:
	_update_legend_visibility()
	_rebuild_list()


func _on_search_submitted(_new_text: String) -> void:
	var idx := _first_selectable_index()
	if idx < 0:
		return
	design_list.select(idx)
	_on_design_selected(idx)


func _first_selectable_index() -> int:
	for i in _list_entries.size():
		var entry: Dictionary = _list_entries[i]
		if bool(entry.get("is_header", false)) or bool(entry.get("locked", false)):
			continue
		var did := str(entry.get("design_id", ""))
		if did.is_empty():
			continue
		if _is_design_selectable(did):
			return i
	return -1


func _on_design_activated(index: int) -> void:
	if index < 0 or index >= _list_entries.size():
		return
	var entry: Dictionary = _list_entries[index]
	if bool(entry.get("is_header", false)) or bool(entry.get("locked", false)):
		return
	var did := str(entry.get("design_id", ""))
	if did.is_empty() or not _is_design_selectable(did):
		return
	selected_design = did
	_on_confirm_pressed()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if _is_searching():
				search_edit.text = ""
			else:
				_on_cancel_pressed()
			get_viewport().set_input_as_handled()


func _on_filters_changed(_value: Variant = null) -> void:
	_update_filter_labels()
	_update_factory_context_label()
	_rebuild_list()


func _update_filter_labels() -> void:
	show_obsolete_check.text = (
		"Showing older designs" if show_obsolete_check.button_pressed else "Show older designs"
	)
	show_obsolete_check.tooltip_text = (
		"Show Previously Used and Obsolete sections (domestic and foreign)"
		if not show_obsolete_check.button_pressed
		else "Hide Previously Used and Obsolete sections"
	)


func _update_default_lock_hint() -> void:
	if not selected_design.is_empty():
		return
	_update_summary_hint(_fetch_catalog())


func _update_lock_hint() -> void:
	call_deferred("_apply_lock_hint_visibility")
	if selected_design.is_empty():
		_update_default_lock_hint()
		_update_relocate_map_button()
		return

	var parts: PackedStringArray = []
	if GameData.design_data != null:
		var sel_t: UnitTemplate = GameData.design_data.get_template(selected_design)
		if sel_t != null and not sel_t.display_name.is_empty():
			parts.append(sel_t.display_name)
	if typeof(DesignManager) != TYPE_NIL:
		parts.append(DesignManager.format_origin_badge(country_tag, selected_design))
		match DesignManager.get_design_status(country_tag, selected_design):
			DesignManager.DesignStatus.PREVIOUSLY_USED:
				parts.append("Previously used — still buildable")
			DesignManager.DesignStatus.OBSOLETE:
				parts.append("Obsolete — export or emergency OK")

	if (
		typeof(DesignManager) != TYPE_NIL
		and not DesignManager.is_design_factory_compatible(selected_design, _get_factory())
	):
		lock_hint_label.text = " · ".join(parts) + " · Requires shipyard factory at a port."
		return

	var lock_reason := _design_lock_reason(selected_design)
	if lock_reason.is_empty():
		if (
			typeof(DesignManager) != TYPE_NIL
			and DesignManager.is_only_design_in_role(country_tag, selected_design)
		):
			parts.append("★ Only design in this role")
		parts.append("Ready to assign")
		if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
			var prov_ok := _get_province()
			if prov_ok != null:
				var fit_ok := MapTechnologyContext.build_design_province_fit_plain(
					prov_ok, selected_design, country_tag, _get_factory(),
				)
				if not fit_ok.is_empty():
					parts.append(fit_ok)
		lock_hint_label.text = " · ".join(parts)
		lock_hint_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		_update_relocate_map_button()
		return
	else:
		if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
			var prov := _get_province()
			if prov != null:
				var fit: Dictionary = MapTechnologyContext.evaluate_design_province_fit(
					prov, selected_design, country_tag, _get_factory(),
				)
				var reloc := str(fit.get("relocate_target", "")).strip_edges()
				if reloc.is_empty():
					var rec: Dictionary = MapTechnologyContext.get_relocate_recommendation(
						prov, country_tag,
					)
					if bool(rec.get("should_relocate", false)):
						reloc = str(rec.get("primary_target", ""))
				if not reloc.is_empty():
					parts.append("↗ " + reloc)
		if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
			var prov := _get_province()
			if prov != null:
				var action_sel := MapTechnologyContext.build_production_action_plain(
					prov, selected_design, country_tag, _get_factory(),
				)
				if not action_sel.is_empty():
					parts.append(action_sel)
		parts.append(_lock_suffix(selected_design))
		if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
			var prov := _get_province()
			if prov != null:
				var fit_plain := MapTechnologyContext.build_design_province_fit_plain(
					prov, selected_design, country_tag, _get_factory(),
				)
				if not fit_plain.is_empty():
					parts.append(fit_plain)
				var choice := MapTechnologyContext.build_invest_vs_reloc_panel_plain(
					prov, country_tag,
				)
				if not choice.is_empty():
					parts.append(choice.replace("\n", " · "))
		else:
			var lock_action := _design_lock_action(selected_design)
			if not lock_action.is_empty():
				parts.append("→ " + lock_action)
		lock_hint_label.text = " · ".join(parts)
		lock_hint_label.add_theme_color_override("font_color", RetrowaveTheme.MAGENTA)
		_update_relocate_map_button()
		return
	if province_id > 0 and typeof(MapTechnologyContext) != TYPE_NIL:
		var prov := _get_province()
		if prov != null:
			var snap := MapTechnologyContext.collect_province_build_eligibility(prov, country_tag)
			var locked: Array = snap.get("locked_lines", [])
			if locked.size() > 0 and lock_reason.is_empty():
				parts.append("%d other locked line(s) in province" % locked.size())
				lock_hint_label.text = " · ".join(parts)
	lock_hint_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	_update_relocate_map_button()


func _on_design_selected(index: int) -> void:
	hide_hover_tooltip()
	if index < 0 or index >= _list_entries.size():
		selected_design = ""
		confirm_button.disabled = true
		_update_lock_hint()
		return

	var entry: Dictionary = _list_entries[index]
	if bool(entry.get("is_header", false)) or bool(entry.get("locked", false)):
		selected_design = ""
		confirm_button.disabled = true
		design_list.deselect(index)
		_update_lock_hint()
		return

	selected_design = str(entry.get("design_id", ""))
	confirm_button.disabled = not _is_design_selectable(selected_design)
	_refresh_idle_count_spin()
	_update_lock_hint()


func _design_dedup_key(design_id: String) -> String:
	var display := design_id
	if typeof(GameData) != TYPE_NIL and GameData.design_data != null:
		var tpl: UnitTemplate = GameData.design_data.get_template(design_id)
		if tpl != null and not tpl.display_name.is_empty():
			display = tpl.display_name
	var origin := ""
	if typeof(DesignManager) != TYPE_NIL:
		origin = DesignManager.format_origin_badge(country_tag, design_id)
	return "%s|%s" % [display.strip_edges().to_lower(), origin.strip_edges().to_lower()]


func _prefer_canonical_design_id(candidate_id: String, existing_id: String) -> bool:
	var c_generic := candidate_id.ends_with("_1918") or candidate_id.ends_with("_1936") or candidate_id.ends_with("_2026")
	var e_generic := existing_id.ends_with("_1918") or existing_id.ends_with("_1936") or existing_id.ends_with("_2026")
	if not c_generic and e_generic:
		return true
	return false


func _setup_hover_tooltip() -> void:
	if _hover_tooltip == null:
		_hover_tooltip = PanelContainer.new()
		_hover_tooltip.name = "HoverTooltipPanel"
		_hover_tooltip.visible = false
		_hover_tooltip.top_level = true
		_hover_tooltip.z_index = 200
		_hover_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.05, 0.07, 0.14, 0.97)
		style.border_color = RetrowaveTheme.CYAN
		style.set_border_width_all(2)
		style.set_corner_radius_all(6)
		style.content_margin_left = 10
		style.content_margin_right = 10
		style.content_margin_top = 8
		style.content_margin_bottom = 8
		_hover_tooltip.add_theme_stylebox_override("panel", style)
		_hover_tooltip_label = Label.new()
		_hover_tooltip_label.name = "HoverTooltipLabel"
		_hover_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_hover_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_hover_tooltip_label.custom_minimum_size = Vector2(220, 0)
		_hover_tooltip_label.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0, 1.0))
		_hover_tooltip_label.add_theme_font_size_override("font_size", 13)
		_hover_tooltip.add_child(_hover_tooltip_label)
		add_child(_hover_tooltip)
	if origin_filter != null:
		if not origin_filter.mouse_entered.is_connected(_on_origin_filter_mouse_entered):
			origin_filter.mouse_entered.connect(_on_origin_filter_mouse_entered)
		if not origin_filter.mouse_exited.is_connected(hide_hover_tooltip):
			origin_filter.mouse_exited.connect(hide_hover_tooltip)
	if design_list != null:
		if not design_list.gui_input.is_connected(_on_design_list_gui_input):
			design_list.gui_input.connect(_on_design_list_gui_input)
		if not design_list.mouse_exited.is_connected(hide_hover_tooltip):
			design_list.mouse_exited.connect(hide_hover_tooltip)
	if not focus_exited.is_connected(hide_hover_tooltip):
		focus_exited.connect(hide_hover_tooltip)
	if not visibility_changed.is_connected(_on_popup_visibility_changed):
		visibility_changed.connect(_on_popup_visibility_changed)


func _on_popup_visibility_changed() -> void:
	if not visible:
		hide_hover_tooltip()


func _origin_filter_hover_text() -> String:
	var sel := origin_filter.selected if origin_filter != null else 0
	match sel:
		0:
			return "Origin: Domestic\nNative and universal designs buildable by %s." % country_tag
		1:
			return "Origin: Allied\nEquipment designs from allied nations."
		2:
			return "Origin: Licensed\nLicensed or purchased foreign designs."
		_:
			return "Origin: All\nDomestic, allied, licensed, and captured designs."


func _show_hover_tooltip(text: String, anchor_pos: Vector2) -> void:
	if _hover_tooltip == null or _hover_tooltip_label == null:
		return
	var clean := text.strip_edges()
	if clean.is_empty():
		hide_hover_tooltip()
		return
	_hover_tooltip_label.text = clean
	_hover_tooltip.visible = true
	_hover_tooltip.reset_size()
	var win_sz := Vector2(maxi(size.x, 320), maxi(size.y, 240))
	var tip_sz := _hover_tooltip.get_combined_minimum_size()
	tip_sz.x = clampf(maxf(tip_sz.x, 240.0), 220.0, maxf(win_sz.x - 16.0, 220.0))
	tip_sz.y = clampf(maxf(tip_sz.y, 44.0), 40.0, maxf(win_sz.y - 16.0, 44.0))
	_hover_tooltip.size = tip_sz
	var clamped_x := clampf(anchor_pos.x, 8.0, maxf(win_sz.x - tip_sz.x - 8.0, 8.0))
	var clamped_y := clampf(anchor_pos.y, 8.0, maxf(win_sz.y - tip_sz.y - 8.0, 8.0))
	_hover_tooltip.position = Vector2(clamped_x, clamped_y)


func hide_hover_tooltip() -> void:
	_hovered_row_idx = -1
	if _hover_tooltip != null:
		_hover_tooltip.visible = false


func get_hover_tooltip_panel() -> PanelContainer:
	return _hover_tooltip


func show_origin_hover_tooltip() -> void:
	var pos := Vector2(24, 96)
	if origin_filter != null:
		var r := origin_filter.get_global_rect()
		pos = Vector2(r.position.x, r.position.y + r.size.y + 6.0)
	_show_hover_tooltip(_origin_filter_hover_text(), pos)


func show_design_row_hover_tooltip(index: int, cursor_pos: Vector2 = Vector2(48, 180)) -> void:
	if index < 0 or index >= _list_entries.size():
		hide_hover_tooltip()
		return
	var entry: Dictionary = _list_entries[index]
	if bool(entry.get("is_header", true)):
		hide_hover_tooltip()
		return
	var did := str(entry.get("design_id", "")).strip_edges()
	if did.is_empty():
		hide_hover_tooltip()
		return
	var tip := design_list.get_item_tooltip(index) if design_list != null else ""
	if tip.strip_edges().is_empty():
		tip = _design_row_tooltip_short(
			did,
			int(entry.get("status", DesignManager.DesignStatus.ACTIVE)) as DesignManager.DesignStatus,
			bool(entry.get("locked", false)),
		)
	_hovered_row_idx = index
	_show_hover_tooltip(tip, cursor_pos + Vector2(14, 14))


func _on_origin_filter_mouse_entered() -> void:
	show_origin_hover_tooltip()


func _on_design_list_gui_input(event: InputEvent) -> void:
	if not (event is InputEventMouseMotion):
		return
	var ev := event as InputEventMouseMotion
	var idx := design_list.get_item_at_position(ev.position, true)
	if idx < 0:
		hide_hover_tooltip()
		return
	var glob_pos := design_list.get_global_rect().position + ev.position
	show_design_row_hover_tooltip(idx, glob_pos)


func _is_target_factory_idle() -> bool:
	var fac := _get_factory()
	if fac == null:
		return false
	if str(fac.current_production_design).strip_edges().is_empty():
		return true
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("get_factory_summary"):
		var summary: Dictionary = ProductionManager.get_factory_summary(factory_id)
		if bool(summary.get("is_idle", false)) or str(summary.get("status", "")).to_lower() == "idle":
			return true
	return false


func _on_confirm_pressed() -> void:
	if selected_design.is_empty() or not _is_design_selectable(selected_design):
		return
	hide_hover_tooltip()
	var extra_idle := maxi(int(_idle_count_spin.value) - 1, 0) if _idle_count_spin != null else 0
	extra_idle_count = extra_idle
	if _is_target_factory_idle():
		var ok := ProductionManager.reassign_factory(factory_id, selected_design)
		if ok and extra_idle > 0 and ProductionManager.has_method("assign_idle_factories_to_design"):
			var fac := _get_factory()
			var tag := str(fac.owner_tag) if fac != null else country_tag
			if not tag.is_empty():
				ProductionManager.assign_idle_factories_to_design(tag, selected_design, extra_idle, factory_id)
		var main_screen := get_tree().get_first_node_in_group("production_screen")
		if main_screen != null and main_screen.has_method("refresh_screen"):
			main_screen.refresh_screen()
		hide()
		call_deferred("queue_free")
		return
	var warning_scene: PackedScene = load("res://scenes/ui/RetoolingWarningPopup.tscn")
	if warning_scene == null:
		return
	var warning: RetoolingWarningPopup = warning_scene.instantiate() as RetoolingWarningPopup
	if warning == null:
		return
	for c in get_tree().root.get_children():
		if c is RetoolingWarningPopup and is_instance_valid(c):
			(c as Window).hide()
			c.call_deferred("queue_free")
	warning.factory_id = factory_id
	warning.new_design = selected_design
	warning.extra_idle_count = extra_idle
	get_tree().root.add_child(warning)
	hide()
	call_deferred("queue_free")


func _on_cancel_pressed() -> void:
	hide_hover_tooltip()
	hide()
	call_deferred("queue_free")
