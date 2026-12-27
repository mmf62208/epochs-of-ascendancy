# scripts/ui/ProductionAssignmentScreen.gd
class_name ProductionAssignmentScreen
extends DraggablePanel

const _CloseReleaseSwallow := preload("res://scripts/ui/CloseReleaseSwallow.gd")

@export var country_tag: String = "GER"

@onready var title_label: Label = $TitleBar/TitleLabel
@onready var close_button: Button = $TitleBar/CloseButton

@onready var total_factories_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/TotalFactoriesLabel
)
@onready var avg_efficiency_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/AverageEfficiencyLabel
)
@onready var retooling_label: Label = $MarginContainer/VBoxContainer/TopSummaryBar/RetoolingLabel
@onready var daily_output_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/DailyOutputLabel
)

@onready var status_filter: OptionButton = $MarginContainer/VBoxContainer/FilterBar/StatusFilter
@onready var type_filter: OptionButton = $MarginContainer/VBoxContainer/FilterBar/TypeFilter
@onready var search_edit: LineEdit = $MarginContainer/VBoxContainer/FilterBar/SearchEdit

@onready var header_row: HBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/FactoryColumn/HeaderRow
)
@onready var factory_list: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/FactoryColumn/FactoryList/FactoryListContent
)
@onready var detail_panel: PanelContainer = $MarginContainer/VBoxContainer/MainArea/DetailPanel
@onready var detail_title: Label = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailVBox/DetailTitle
)
@onready var detail_headline: Label = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailVBox/DetailHeadline
)
@onready var detail_scroll: ScrollContainer = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailVBox/DetailScroll
)
@onready var detail_label: Label = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailVBox/DetailScroll/DetailLabel
)
@onready var layer_button_row: HBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailVBox/LayerButtonRow
)

var current_data: ProductionScreenData
var filtered_factories: Array[Dictionary] = []
var _selected_factory_id: String = ""
var _build_shipyard_btn: Button = null
var _idle_general_label: Label = null
var _idle_general_note: Label = null
var _idle_surplus_banner: PanelContainer = null
var _idle_surplus_label: Label = null
var _idle_surplus_dismissed: bool = false
var _idle_surplus_dismiss_btn: Button = null
var _convert_shipyard_btn: Button = null

const HEADER_SPECS: Array[Dictionary] = [
	{"text": "Province", "width": 100},
	{"text": "Current Design", "width": 200},
	{"text": "Efficiency", "width": 90},
	{"text": "Retooling", "width": 80},
	{"text": "Daily Output", "width": 90},
	{"text": "", "width": 0, "expand": true},
	{"text": "Change", "width": 90},
	{"text": "Details", "width": 90},
]
const ROW_HEIGHT := 56


func _ready() -> void:
	add_to_group("production_screen")
	drag_handle = $TitleBar
	super._ready()
	set_meta("eoa_open_seq", Time.get_ticks_msec())
	z_index = 80
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	if close_button != null:
		close_button.mouse_filter = Control.MOUSE_FILTER_STOP
		close_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		close_button.pressed.connect(_on_close_pressed)
	_apply_screen_theme()
	_setup_filters()
	_setup_headers()
	status_filter.item_selected.connect(_on_filter_changed)
	type_filter.item_selected.connect(_on_filter_changed)
	search_edit.text_changed.connect(_on_filter_changed)
	if not ProductionManager.day_advanced.is_connected(_on_day_advanced):
		ProductionManager.day_advanced.connect(_on_day_advanced)
	_center_on_viewport()
	if not has_meta("wave2_view"):
		set_meta("wave2_view", "equipment")
	if not has_meta("wave2_tab"):
		set_meta("wave2_tab", "production")
	if not has_meta("wave2_expanded"):
		set_meta("wave2_expanded", {})
	ProductionWave2Chrome.ensure(self)
	if factory_list != null:
		var fl := factory_list.get_parent() as ScrollContainer
		if fl != null:
			PanelScroll.harden(fl, 160.0)
	if detail_scroll != null:
		PanelScroll.harden(detail_scroll, 96.0)
	# First visible frame, then load factory rows. Sync refresh in `_ready`
	# could stall the live click for minutes (TechnologyScreen same class).
	call_deferred("_deferred_first_refresh")


func _deferred_first_refresh() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	refresh_screen()
	_center_on_viewport()
	print("ProductionAssignmentScreen: opened for %s" % country_tag)


func _center_on_viewport() -> void:
	if user_placed:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var sz: Vector2 = vp.get_visible_rect().size
	var panel_sz := size
	if panel_sz.x < 8.0 or panel_sz.y < 8.0 or panel_sz.x >= sz.x - 8.0:
		panel_sz = Vector2(1080, 640)
	var max_w := maxf(sz.x - 176.0, 640.0)
	var max_h := maxf(sz.y - 196.0, 400.0)
	panel_sz = Vector2(minf(panel_sz.x, max_w), minf(panel_sz.y, max_h))
	custom_minimum_size = Vector2(360, 320)
	size = panel_sz
	set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_END
	global_position = (sz - panel_sz) * 0.5
	global_position.x = maxf(8.0, global_position.x)
	global_position.y = maxf(56.0, global_position.y)
	var title := get_node_or_null("TitleBar") as Control
	if title != null:
		_pass_title_bar_chrome(title)


func _exit_tree() -> void:
	if ProductionManager.day_advanced.is_connected(_on_day_advanced):
		ProductionManager.day_advanced.disconnect(_on_day_advanced)


func close_screen() -> void:
	if is_queued_for_deletion():
		return
	# Rename before queue_free so Close→Prod does not toggle-close the dying node.
	name = "ProductionAssignmentScreen_dying"
	var vp := get_viewport()
	if vp != null:
		MapViewInput.release_gui_focus(vp)
	queue_free()


func _on_close_pressed() -> void:
	if is_queued_for_deletion():
		return
	# Press-mode Close: swallow the matching mouse-up so it cannot map-pick.
	_CloseReleaseSwallow.arm_from(self)
	close_screen()


func _apply_screen_theme() -> void:
	var margin := get_node_or_null("MarginContainer") as MarginContainer
	if margin != null:
		margin.add_theme_constant_override("margin_left", 26)
		margin.add_theme_constant_override("margin_top", 16)
		margin.add_theme_constant_override("margin_right", 22)
		margin.add_theme_constant_override("margin_bottom", 14)
	RetrowaveTheme.style_production_screen(self)
	RetrowaveTheme.style_title(title_label, RetrowaveTheme.CYAN)
	title_label.text = "Production — %s" % country_tag
	RetrowaveTheme.style_secondary_button(close_button)
	RetrowaveTheme.style_summary_metric(total_factories_label)
	RetrowaveTheme.style_summary_metric(avg_efficiency_label, RetrowaveTheme.CYAN)
	RetrowaveTheme.style_summary_metric(retooling_label, RetrowaveTheme.MAGENTA)
	RetrowaveTheme.style_summary_metric(daily_output_label)
	RetrowaveTheme.style_search(search_edit)
	search_edit.placeholder_text = "Search design or province..."
	# Multi-domain designer duties (always available) + space-gated specialty popup
	var filter_bar: HBoxContainer = $MarginContainer/VBoxContainer/FilterBar
	if filter_bar.get_node_or_null("DomainDesignBtn") == null:
		var domain_btn := Button.new()
		domain_btn.name = "DomainDesignBtn"
		domain_btn.text = "Design (All Domains)"
		domain_btn.pressed.connect(func():
			var scr = load("res://scripts/ui/DomainDesignPopup.gd")
			if scr == null:
				return
			var pop = scr.new()
			get_tree().root.add_child(pop)
			var tag := str(country_tag).strip_edges()
			if tag.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
				tag = str(LeaderManager.get_player_country_tag())
			if pop.has_method("set_player_tag"):
				pop.set_player_tag(tag)
			if pop.has_method("popup_centered"):
				pop.popup_centered()
		)
		RetrowaveTheme.style_secondary_button(domain_btn)
		filter_bar.add_child(domain_btn)
	if filter_bar.get_node_or_null("BuildShipyardBtn") == null:
		_build_shipyard_btn = Button.new()
		_build_shipyard_btn.name = "BuildShipyardBtn"
		_build_shipyard_btn.text = "Build Shipyard"
		_build_shipyard_btn.tooltip_text = "Build a new coastal Shipyard at an owned port province (required for naval hulls)."
		_build_shipyard_btn.pressed.connect(_on_build_shipyard_pressed)
		RetrowaveTheme.style_secondary_button(_build_shipyard_btn)
		filter_bar.add_child(_build_shipyard_btn)
	else:
		_build_shipyard_btn = filter_bar.get_node_or_null("BuildShipyardBtn") as Button
	if typeof(GameData) != TYPE_NIL and GameData.has_method("has_rule_flag") and GameData.call("has_rule_flag", "player", "space_designer_unlocked"):
		if filter_bar.get_node_or_null("SpaceDesignBtn") == null:
			var space_btn := Button.new()
			space_btn.name = "SpaceDesignBtn"
			space_btn.text = "🛸 Design Space"
			space_btn.pressed.connect(func():
				var pop := preload("res://scripts/ui/SpaceDesignPopup.gd").new()
				get_tree().root.add_child(pop)
				var tag2 := str(country_tag).strip_edges()
				if tag2.is_empty() and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
					tag2 = str(LeaderManager.get_player_country_tag())
				pop.set_player_tag(tag2)
			)
			RetrowaveTheme.style_secondary_button(space_btn)
			filter_bar.add_child(space_btn)
	# Dev OOB honesty banner stripped from player Production screen (M1 RC2 PR-A #19).
	RetrowaveTheme.style_filter_option(status_filter)
	RetrowaveTheme.style_filter_option(type_filter)
	RetrowaveTheme.style_detail_panel_flat(detail_panel)
	# Factory Detail block: nudge title/content down ~2–3px (not buttons).
	var detail_margin := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin"
	) as MarginContainer
	if detail_margin != null:
		detail_margin.add_theme_constant_override("margin_left", 14)
		detail_margin.add_theme_constant_override("margin_right", 12)
		detail_margin.add_theme_constant_override("margin_top", 15)
		detail_margin.add_theme_constant_override("margin_bottom", 12)
	if detail_title != null:
		RetrowaveTheme.style_detail_label(detail_title)
		detail_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		detail_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if detail_headline != null:
		RetrowaveTheme.style_body_label(detail_headline)
		detail_headline.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		detail_headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_headline.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	if detail_scroll != null:
		detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		detail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		detail_scroll.clip_contents = true
	RetrowaveTheme.style_body_label(detail_label)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var detail_vbox := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailVBox"
	) as VBoxContainer
	if detail_vbox != null and detail_vbox.get_node_or_null("ConvertShipyardBtn") == null:
		_convert_shipyard_btn = Button.new()
		_convert_shipyard_btn.name = "ConvertShipyardBtn"
		_convert_shipyard_btn.text = "Convert to Shipyard"
		_convert_shipyard_btn.visible = false
		_convert_shipyard_btn.custom_minimum_size = Vector2(0, 30)
		_convert_shipyard_btn.pressed.connect(_on_convert_shipyard_pressed)
		RetrowaveTheme.style_secondary_button(_convert_shipyard_btn)
		detail_vbox.add_child(_convert_shipyard_btn)
	call_deferred("_relayout_detail_wrap")


## Pack E (P1): show 60d/100d medium OOB using apply_oob_horizon_* / apply_medium_tank_oob_product.
func _ensure_oob_honesty_board(parent: VBoxContainer) -> void:
	if parent == null:
		return
	if parent.get_node_or_null("OobHonestyBoard") != null:
		return
	var box := VBoxContainer.new()
	box.name = "OobHonestyBoard"
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title := Label.new()
	title.text = "OOB honesty (60d / 100d) — live APIs"
	title.add_theme_color_override("font_color", Color(0.45, 0.9, 1.0))
	box.add_child(title)
	var summary := Label.new()
	summary.name = "OobSummary"
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	summary.text = _format_oob_summary()
	box.add_child(summary)
	var row := HBoxContainer.new()
	var b60 := Button.new()
	b60.text = "Prove 60d"
	b60.pressed.connect(func():
		if typeof(GameData) != TYPE_NIL and GameData.has_method("apply_oob_horizon_60d"):
			var r: Dictionary = GameData.apply_oob_horizon_60d(1)
			summary.text = "60d: %s" % str(r.get("summary", r.get("plain", r)))
		refresh_screen()
	)
	row.add_child(b60)
	var b100 := Button.new()
	b100.text = "Prove 100d"
	b100.pressed.connect(func():
		if typeof(GameData) != TYPE_NIL and GameData.has_method("apply_oob_horizon_100d"):
			var r: Dictionary = GameData.apply_oob_horizon_100d(1)
			summary.text = "100d: %s" % str(r.get("summary", r.get("plain", r)))
		refresh_screen()
	)
	row.add_child(b100)
	var bprod := Button.new()
	bprod.text = "Medium tank OOB"
	bprod.pressed.connect(func():
		if typeof(GameData) != TYPE_NIL and GameData.has_method("apply_medium_tank_oob_product"):
			var r: Dictionary = GameData.apply_medium_tank_oob_product(1)
			summary.text = "OOB: %s" % str(r.get("summary", r.get("plain", r)))
		refresh_screen()
	)
	row.add_child(bprod)
	box.add_child(row)
	## Insert after TopSummaryBar if present
	var insert_at := mini(2, parent.get_child_count())
	parent.add_child(box)
	parent.move_child(box, insert_at)


func _format_oob_summary() -> String:
	if typeof(GameData) != TYPE_NIL and GameData.has_method("format_medium_tank_oob_product_plain"):
		var t := str(GameData.format_medium_tank_oob_product_plain(1)).strip_edges()
		if not t.is_empty():
			return t.split("\n")[0]
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("medium_tank_oob_product_for_province"):
		var d: Dictionary = MapManager.medium_tank_oob_product_for_province(1)
		return str(d.get("summary", "OOB board ready — use Prove 60d / 100d"))
	return "OOB board ready — use Prove 60d / 100d (real apply_oob_horizon_* APIs)"


func _setup_headers() -> void:
	for child in header_row.get_children():
		child.queue_free()
	# Card list no longer needs multi-column headers — one readable title row.
	var label := Label.new()
	label.text = "Factory roster  ·  name + design  ·  efficiency / output  ·  actions"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_column_header(label)
	header_row.add_child(label)


func _setup_filters() -> void:
	status_filter.clear()
	status_filter.add_item("All")
	status_filter.add_item("producing")
	status_filter.add_item("retooling")
	status_filter.add_item("idle")
	status_filter.add_item("low_efficiency")

	type_filter.clear()
	type_filter.add_item("All")
	type_filter.add_item("shipyard")
	type_filter.add_item("tank_factory")
	type_filter.add_item("aircraft_factory")
	type_filter.add_item("general_factory")


func _is_design_picker_open() -> bool:
	if get_tree() == null or get_tree().root == null:
		return false
	for c in get_tree().root.get_children():
		if c is DesignPickerPopup and is_instance_valid(c) and (c as Window).visible:
			return true
	for c2 in get_children():
		if c2 is DesignPickerPopup and is_instance_valid(c2) and (c2 as Window).visible:
			return true
	return false


func _on_day_advanced(_report: Dictionary) -> void:
	if not is_inside_tree() or not visible:
		return
	if _is_design_picker_open():
		return
	# Update summary + per-row output (units/day, hull %/ETA, retooling) without
	# destroying factory row buttons while the player clicks "Change design".
	current_data = ProductionManager.get_production_screen_data(country_tag, false)
	_update_summary_bar()
	_update_idle_general_factory_ui()
	_refresh_live_factory_metrics()


func refresh_screen() -> void:
	_clear_layer_buttons()
	if not has_meta("wave2_view"):
		set_meta("wave2_view", "equipment")
	if not has_meta("wave2_tab"):
		set_meta("wave2_tab", "production")
	current_data = ProductionManager.get_production_screen_data(country_tag, false)
	_update_summary_bar()
	_update_idle_general_factory_ui()
	ProductionWave2Chrome.ensure(self)
	ProductionWave2Chrome.apply(self)
	_apply_filters()
	_refresh_selected_detail()
	_constrain_modal_to_frame()


func _find_factory_summary(fid: String) -> Dictionary:
	if current_data == null or fid.strip_edges().is_empty():
		return {}
	for factory in current_data.factories:
		if str(factory.get("factory_id", "")) == fid:
			return factory
	return {}


func _refresh_selected_detail() -> void:
	var summary := _find_factory_summary(_selected_factory_id)
	if summary.is_empty():
		return
	_refresh_detail_output(summary)


## Idle General Factories -> construction speed: header metric, onboarding note,
## and a dismissible surplus banner. All of it lives inside the Production panel.
func _ensure_idle_general_factory_ui() -> void:
	var summary_bar := get_node_or_null("MarginContainer/VBoxContainer/TopSummaryBar") as HBoxContainer
	var vbox := get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	if summary_bar == null or vbox == null:
		return
	if _idle_general_label == null or not is_instance_valid(_idle_general_label):
		_idle_general_label = summary_bar.get_node_or_null("IdleGeneralFactoriesLabel") as Label
		if _idle_general_label == null:
			_idle_general_label = Label.new()
			_idle_general_label.name = "IdleGeneralFactoriesLabel"
			summary_bar.add_child(_idle_general_label)
		RetrowaveTheme.style_summary_metric(_idle_general_label, RetrowaveTheme.CYAN)
		_idle_general_label.clip_text = true
		_idle_general_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_idle_general_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_idle_general_label.custom_minimum_size = Vector2(0, 0)
		_idle_general_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if _idle_general_note == null or not is_instance_valid(_idle_general_note):
		_idle_general_note = vbox.get_node_or_null("IdleGeneralFactoriesNote") as Label
		if _idle_general_note == null:
			_idle_general_note = Label.new()
			_idle_general_note.name = "IdleGeneralFactoriesNote"
			_idle_general_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			vbox.add_child(_idle_general_note)
			vbox.move_child(_idle_general_note, summary_bar.get_index() + 1)
		RetrowaveTheme.style_body_label(_idle_general_note)
		_idle_general_note.add_theme_font_size_override("font_size", 14)
	if _idle_surplus_banner == null or not is_instance_valid(_idle_surplus_banner):
		_idle_surplus_banner = vbox.get_node_or_null("IdleGeneralFactorySurplusBanner") as PanelContainer
		if _idle_surplus_banner == null:
			_idle_surplus_banner = PanelContainer.new()
			_idle_surplus_banner.name = "IdleGeneralFactorySurplusBanner"
			var row := HBoxContainer.new()
			row.name = "Row"
			row.add_theme_constant_override("separation", 12)
			_idle_surplus_banner.add_child(row)
			_idle_surplus_label = Label.new()
			_idle_surplus_label.name = "SurplusLabel"
			_idle_surplus_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			_idle_surplus_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(_idle_surplus_label)
			_idle_surplus_dismiss_btn = Button.new()
			_idle_surplus_dismiss_btn.name = "DismissButton"
			_idle_surplus_dismiss_btn.text = "Dismiss"
			_idle_surplus_dismiss_btn.pressed.connect(_on_idle_surplus_dismissed)
			row.add_child(_idle_surplus_dismiss_btn)
			vbox.add_child(_idle_surplus_banner)
		else:
			_idle_surplus_label = _idle_surplus_banner.get_node_or_null("Row/SurplusLabel") as Label
			_idle_surplus_dismiss_btn = _idle_surplus_banner.get_node_or_null("Row/DismissButton") as Button
		vbox.move_child(_idle_surplus_banner, _idle_general_note.get_index() + 1)
		if _idle_surplus_label != null:
			RetrowaveTheme.style_body_label(_idle_surplus_label)
		if _idle_surplus_dismiss_btn != null:
			RetrowaveTheme.style_secondary_button(_idle_surplus_dismiss_btn)
		_idle_surplus_banner.visible = false


func _ensure_idle_kpi_surplus_line(surplus: int, idle_label: String) -> void:
	var vbox := get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	var summary_bar := get_node_or_null("MarginContainer/VBoxContainer/TopSummaryBar") as HBoxContainer
	if vbox == null or summary_bar == null:
		return
	summary_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	summary_bar.clip_contents = true
	for ch in summary_bar.get_children():
		if ch is Label:
			var lab := ch as Label
			lab.clip_text = true
			lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lab.custom_minimum_size.x = 0.0
	var line := vbox.get_node_or_null("IdleKpiSurplusLine") as Label
	if line == null:
		line = Label.new()
		line.name = "IdleKpiSurplusLine"
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.custom_minimum_size = Vector2(0, 0)
		if typeof(RetrowaveTheme) != TYPE_NIL:
			RetrowaveTheme.style_summary_metric(line, RetrowaveTheme.CYAN)
		vbox.add_child(line)
		vbox.move_child(line, summary_bar.get_index() + 1)
	line.text = idle_label if surplus > 0 else ""
	line.visible = surplus > 0
	line.tooltip_text = idle_label
	_constrain_modal_to_frame()


func _constrain_modal_to_frame() -> void:
	clip_contents = true
	var vp := get_viewport()
	if vp == null:
		return
	var vis := vp.get_visible_rect()
	var max_w := maxf(vis.size.x - 16.0, 320.0)
	var max_h := maxf(vis.size.y - 16.0, 240.0)
	if size.x > max_w:
		size.x = max_w
	if size.y > max_h:
		size.y = max_h
	if global_position.x < 0.0:
		global_position.x = 8.0
	if global_position.y < 0.0:
		global_position.y = 8.0
	if global_position.x + size.x > vis.size.x:
		global_position.x = maxf(8.0, vis.size.x - size.x - 8.0)
	if global_position.y + size.y > vis.size.y:
		global_position.y = maxf(8.0, vis.size.y - size.y - 8.0)


func _on_idle_surplus_dismissed() -> void:
	_idle_surplus_dismissed = true
	if _idle_surplus_banner != null and is_instance_valid(_idle_surplus_banner):
		_idle_surplus_banner.visible = false


func _update_idle_general_factory_ui() -> void:
	_ensure_idle_general_factory_ui()
	if typeof(ProductionManager) == TYPE_NIL or not ProductionManager.has_method("get_idle_general_factory_construction_summary"):
		return
	var summary: Dictionary = ProductionManager.get_idle_general_factory_construction_summary(country_tag)
	var idle := int(summary.get("idle_general_factories", 0))
	if _idle_general_label != null:
		_idle_general_label.text = str(summary.get("header_text", ""))
		_idle_general_label.tooltip_text = str(summary.get("note", ""))
	_ensure_idle_kpi_surplus_line(int(summary.get("surplus", 0)), str(summary.get("idle_label", "")))
	if _idle_general_note != null:
		_idle_general_note.text = str(summary.get("note", ""))
		_idle_general_note.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_idle_general_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_idle_general_note.custom_minimum_size.x = 0.0
	# Dismissal lasts until idle General Factories drop back to 5 or fewer.
	if idle <= 5:
		_idle_surplus_dismissed = false
	if _idle_surplus_banner != null:
		if _idle_surplus_label != null:
			_idle_surplus_label.text = "%s (%d surplus)" % [str(summary.get("surplus_alert_text", "")), int(summary.get("surplus", 0))]
		_idle_surplus_banner.visible = idle > 5 and not _idle_surplus_dismissed


## Test/read-only view of the in-Production idle General Factory UI state.
func get_idle_general_factory_ui_state() -> Dictionary:
	var snap: Dictionary = {}
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("get_civil_works_snapshot"):
		snap = ProductionManager.get_civil_works_snapshot(country_tag)
	var idle_lab := find_child("IdleSurplusLabel", true, false) as Label
	return {
		"header_text": _idle_general_label.text if _idle_general_label != null else str(snap.get("construction_header", "")),
		"note_text": _idle_general_note.text if _idle_general_note != null else str(snap.get("note", "")),
		"banner_visible": _idle_surplus_banner.visible if _idle_surplus_banner != null else int(snap.get("surplus", 0)) > 0,
		"banner_text": _idle_surplus_label.text if _idle_surplus_label != null else str(snap.get("idle_label", "")),
		"dismissed": _idle_surplus_dismissed,
		"construction": int(snap.get("construction", 0)),
		"repair": int(snap.get("repair", 0)),
		"surplus": int(snap.get("surplus", 0)),
		"idle_label": idle_lab.text if idle_lab != null else str(snap.get("idle_label", "")),
		"view": str(get_meta("wave2_view", "equipment")),
		"tab": str(get_meta("wave2_tab", "production")),
	}


func _update_summary_bar() -> void:
	if current_data == null:
		return

	total_factories_label.text = "Factories  %d" % current_data.total_factories
	avg_efficiency_label.text = "Avg eff.  %.0f%%" % (current_data.average_efficiency * 100.0)
	avg_efficiency_label.modulate = _efficiency_color(current_data.average_efficiency)

	retooling_label.text = "Retooling  %d" % current_data.factories_in_retooling
	if current_data.has_many_retooling:
		retooling_label.modulate = RetrowaveTheme.WARNING
	else:
		retooling_label.modulate = RetrowaveTheme.MAGENTA

	daily_output_label.text = "Industrial Output: %.0f PP/day" % current_data.estimated_daily_output


func _apply_filters() -> void:
	filtered_factories.clear()
	if current_data == null:
		_populate_factory_list()
		return

	var status_filter_text := status_filter.get_item_text(status_filter.selected)
	var type_filter_text := type_filter.get_item_text(type_filter.selected)
	var search_text := search_edit.text.strip_edges().to_lower()

	for factory in current_data.factories:
		if not _matches_status_filter(factory, status_filter_text):
			continue
		if not _matches_type_filter(factory, type_filter_text):
			continue
		if not search_text.is_empty() and not _matches_search(factory, search_text):
			continue
		filtered_factories.append(factory)

	_populate_factory_list()
	_sync_detail_panel_to_filtered_list()


func _sync_detail_panel_to_filtered_list() -> void:
	if not _selected_factory_id.is_empty():
		for summary in filtered_factories:
			if str(summary.get("factory_id", "")) == _selected_factory_id:
				_refresh_detail_output(summary)
				return
	_selected_factory_id = ""
	if detail_title != null:
		detail_title.text = "Factory Detail"
	_clear_layer_buttons()
	if detail_headline != null:
		if filtered_factories.is_empty():
			detail_headline.text = "No factories match the current filter"
		else:
			detail_headline.text = "Select a factory to inspect details"
	if detail_label != null:
		detail_label.text = ""
	if _convert_shipyard_btn != null:
		_convert_shipyard_btn.visible = false


func _update_convert_shipyard_button(summary: Dictionary) -> void:
	if _convert_shipyard_btn == null:
		return
	var ftype := str(summary.get("factory_type", "")).strip_edges().to_lower()
	if ftype == "shipyard" or summary.is_empty():
		_convert_shipyard_btn.visible = false
		return
	var pid := int(summary.get("province_id", 0))
	var has_port := (
		typeof(FactoryManager) != TYPE_NIL
		and FactoryManager.has_method("province_has_port")
		and bool(FactoryManager.province_has_port(pid))
	)
	var has_tech := true
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_method("can_convert_factory_to_shipyard"):
		has_tech = bool(TechnologyManager.can_convert_factory_to_shipyard(country_tag))
	_convert_shipyard_btn.visible = true
	_convert_shipyard_btn.disabled = not (has_port and has_tech)
	if not has_port:
		_convert_shipyard_btn.tooltip_text = "Requires a coastal port province to convert into a Shipyard."
	elif not has_tech:
		_convert_shipyard_btn.tooltip_text = "Research Port Shipyard Methods to convert factories into Shipyards."
	else:
		_convert_shipyard_btn.tooltip_text = "Convert this factory into a coastal Shipyard for naval hull construction."


func _find_port_province_for_shipyard() -> int:
	if typeof(FactoryManager) == TYPE_NIL or not FactoryManager.has_method("province_has_port"):
		return -1
	# Prefer selected factory's province if it has a port.
	if not _selected_factory_id.is_empty() and current_data != null:
		for s in current_data.factories:
			if str(s.get("factory_id", "")) == _selected_factory_id:
				var spid := int(s.get("province_id", 0))
				if spid > 0 and bool(FactoryManager.province_has_port(spid)):
					return spid
	# Next check any owned province with a port via MapManager.
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_provinces_by_owner"):
		var owned: Array = MapManager.get_provinces_by_owner(country_tag)
		for pid_v in owned:
			var pid := int(pid_v)
			if pid > 0 and bool(FactoryManager.province_has_port(pid)):
				return pid
	# Fallback: scan existing owned factories' provinces.
	if current_data != null:
		for s in current_data.factories:
			var pid := int(s.get("province_id", 0))
			if pid > 0 and bool(FactoryManager.province_has_port(pid)):
				return pid
	return -1


func build_shipyard_for_current_country(province_id_override: int = -1) -> Factory:
	if typeof(FactoryManager) == TYPE_NIL or not FactoryManager.has_method("create_shipyard_for_province"):
		return null
	var pid := province_id_override if province_id_override > 0 else _find_port_province_for_shipyard()
	if pid <= 0:
		if detail_headline != null:
			detail_headline.text = "No coastal port province available for a shipyard"
		return null
	var yard: Factory = FactoryManager.create_shipyard_for_province(pid, country_tag, 4)
	if yard == null:
		if detail_headline != null:
			detail_headline.text = "Could not build shipyard in province #%d (needs port)" % pid
		return null
	_selected_factory_id = str(yard.factory_id)
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("invalidate_production_cache"):
		ProductionManager.invalidate_production_cache(country_tag)
	refresh_screen()
	return yard


func convert_selected_factory_to_shipyard(factory_id_override: int = -1) -> bool:
	if typeof(FactoryManager) == TYPE_NIL or not FactoryManager.has_method("convert_factory_to_shipyard"):
		return false
	var fid := factory_id_override if factory_id_override > 0 else int(_selected_factory_id)
	if fid <= 0:
		return false
	var ok := bool(FactoryManager.convert_factory_to_shipyard(fid, 4))
	if not ok:
		return false
	_selected_factory_id = str(fid)
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("invalidate_production_cache"):
		ProductionManager.invalidate_production_cache(country_tag)
	refresh_screen()
	return true


func _on_build_shipyard_pressed() -> void:
	build_shipyard_for_current_country()


func _on_convert_shipyard_pressed() -> void:
	convert_selected_factory_to_shipyard()


func _matches_status_filter(factory: Dictionary, status_filter_text: String) -> bool:
	if status_filter_text == "All":
		return true
	if status_filter_text == "low_efficiency":
		return float(factory.get("efficiency", 1.0)) < 0.4
	return factory.get("status", "") == status_filter_text


func _matches_type_filter(factory: Dictionary, type_filter_text: String) -> bool:
	if type_filter_text == "All":
		return true
	return factory.get("factory_type", "") == type_filter_text


func _matches_search(factory: Dictionary, search_text: String) -> bool:
	var design_raw := str(factory.get("current_design", ""))
	var design := design_raw.to_lower()
	var design_disp := RetrowaveTheme.format_design_display_name(design_raw).to_lower()
	var province := str(factory.get("province_id", ""))
	var prov_disp := _province_display_name(factory.get("province_id", "")).to_lower()
	return search_text in design or search_text in design_disp or search_text in province or search_text in prov_disp


func _populate_factory_list() -> void:
	if factory_list == null:
		return
	var view := str(get_meta("wave2_view", "equipment"))
	var tab := str(get_meta("wave2_tab", "production"))
	if tab == "stockpile":
		return
	if view != "province":
		ProductionWave2Chrome.populate_equipment_list(self, factory_list)
		return
	for child in factory_list.get_children():
		child.queue_free()

	for summary in filtered_factories:
		factory_list.add_child(_create_factory_row(summary))


func _create_factory_row(summary: Dictionary) -> PanelContainer:
	# Card layout: headline (province + design) + metrics line + actions.
	var panel := PanelContainer.new()
	RetrowaveTheme.style_detail_panel_flat(panel)
	panel.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var fid := str(summary.get("factory_id", ""))
	panel.set_meta("factory_id", fid)
	if fid == _selected_factory_id:
		panel.modulate = Color(0.9, 0.97, 1.05)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)

	# Info text only: nudge ~4px right (not buttons).
	var text_margin := MarginContainer.new()
	text_margin.add_theme_constant_override("margin_left", 4)
	text_margin.add_theme_constant_override("margin_right", 0)
	text_margin.add_theme_constant_override("margin_top", 0)
	text_margin.add_theme_constant_override("margin_bottom", 0)
	text_margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_child(text_margin)

	var text_box := VBoxContainer.new()
	text_box.add_theme_constant_override("separation", 2)
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_margin.add_child(text_box)

	var design_text: String = str(summary.get("current_design", ""))
	var row_cw := _civil_works_role(summary)
	if not row_cw.is_empty():
		design_text = "Civil Works · %s" % row_cw
	elif design_text.is_empty():
		design_text = "(idle)"
	else:
		design_text = _format_design_label(design_text)
	var prov_label := _province_display_name(summary.get("province_id", "?"))

	var title := Label.new()
	title.text = "%s  ·  %s" % [prov_label, design_text]
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_detail_label(title)
	text_box.add_child(title)

	var efficiency := float(summary.get("efficiency", 0.0))
	var metrics := Label.new()
	metrics.name = "OutputMetrics"
	metrics.text = _format_roster_metrics(summary)
	metrics.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	metrics.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_body_label(metrics)
	metrics.add_theme_color_override("font_color", _efficiency_color(efficiency))
	text_box.add_child(metrics)

	var hbox := HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	box.add_child(hbox)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)

	var change_btn := Button.new()
	change_btn.text = "Change design"
	change_btn.custom_minimum_size = Vector2(118, 30)
	change_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	change_btn.tooltip_text = "Pick a new design for this factory line."
	RetrowaveTheme.style_primary_button(change_btn)
	change_btn.pressed.connect(_on_change_pressed.bind(summary))
	hbox.add_child(change_btn)

	var details_btn := Button.new()
	details_btn.text = "Details"
	details_btn.custom_minimum_size = Vector2(90, 28)
	details_btn.tooltip_text = "Show full factory stats and production layers."
	RetrowaveTheme.style_secondary_button(details_btn)
	details_btn.pressed.connect(_on_details_pressed.bind(summary))
	hbox.add_child(details_btn)

	var hint_text := _add_line_hint_text(summary)
	if not hint_text.is_empty():
		var hint := Label.new()
		hint.name = "AddLineHint"
		hint.text = hint_text
		hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		box.add_child(hint)
		panel.custom_minimum_size = Vector2(0, ROW_HEIGHT + 18)

	return panel


func _civil_works_role(summary: Dictionary) -> String:
	var role := str(summary.get("civil_works_role", "")).strip_edges()
	if not role.is_empty():
		return role
	if bool(summary.get("is_civil_works", false)):
		return "Construction"
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("civil_works_role_for_factory"):
		return str(ProductionManager.civil_works_role_for_factory(int(summary.get("factory_id", 0))))
	return ""


func _add_line_hint_text(summary: Dictionary) -> String:
	# Text cue only. No create_line / assign_line_to_factory (Q2).
	var cw := _civil_works_role(summary)
	if not cw.is_empty():
		return "Civil Works · %s" % cw
	var raw_status := str(summary.get("status", "")).strip_edges().to_lower()
	var design := str(summary.get("current_design", "")).strip_edges()
	var assigned := int(summary.get("assigned_lines", 0))
	var max_lines := int(summary.get("max_lines", 1))
	var is_idle := raw_status == "idle" or design.is_empty() or bool(summary.get("is_idle", false))
	var ftype_key := str(summary.get("factory_type", "")).strip_edges().to_lower()
	var is_yard := ftype_key == "shipyard" or str(summary.get("output_kind", "")) == "shipyard"
	if is_idle:
		if is_yard:
			return "Idle shipyard · 1 hull. Use Change design to lay down a hull."
		return "Unassigned: nothing is being built here. Use Change design to start a line."
	if is_yard:
		return "1 hull per shipyard"
	if assigned < max_lines:
		var free_n := maxi(max_lines - assigned, 0)
		if free_n == 1:
			return "1 free line"
		return "%d free lines" % free_n
	return ""


func _format_roster_metrics(summary: Dictionary) -> String:
	var cw := _civil_works_role(summary)
	if not cw.is_empty():
		return "Civil Works · %s" % cw
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("format_factory_roster_metrics"):
		var formatted := str(ProductionManager.format_factory_roster_metrics(summary)).strip_edges()
		if not formatted.is_empty():
			return formatted
	var ftype := str(summary.get("factory_type", "factory")).replace("_", " ")
	if bool(summary.get("is_idle", false)) or str(summary.get("current_design", "")).strip_edges().is_empty():
		return "%s  ·  Idle" % ftype.capitalize()
	return str(summary.get("output_label", "Idle"))


func _refresh_live_factory_metrics() -> void:
	if current_data == null or factory_list == null:
		return
	var by_id: Dictionary = {}
	for factory in current_data.factories:
		by_id[str(factory.get("factory_id", ""))] = factory
	for child in factory_list.get_children():
		var fid := str(child.get_meta("factory_id", ""))
		if fid.is_empty() or not by_id.has(fid):
			continue
		var summary: Dictionary = by_id[fid]
		var metrics := child.find_child("OutputMetrics", true, false) as Label
		if metrics != null:
			metrics.text = _format_roster_metrics(summary)
		if fid == _selected_factory_id:
			_refresh_detail_output(summary)


func _row_label(text: String, min_width: int) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(min_width, 0)
	label.clip_text = true
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	RetrowaveTheme.style_row_label(label)
	return label


func _relayout_detail_wrap() -> void:
	if detail_label == null:
		return
	var w := 280.0
	if detail_scroll != null and detail_scroll.size.x > 40.0:
		w = maxf(detail_scroll.size.x - 12.0, 160.0)
	elif detail_panel != null and detail_panel.size.x > 40.0:
		w = maxf(detail_panel.size.x - 48.0, 160.0)
	detail_label.custom_minimum_size = Vector2(w, 0)
	if detail_title != null:
		detail_title.custom_minimum_size = Vector2(w, 0)
	if detail_headline != null:
		detail_headline.custom_minimum_size = Vector2(w, 0)


func _format_design_label(design_id: String) -> String:
	var display := RetrowaveTheme.format_design_display_name(design_id)
	if typeof(TechnologyManager) == TYPE_NIL:
		return display
	var availability: Dictionary = TechnologyManager.get_design_availability(country_tag, design_id)
	if bool(availability.get("available", true)):
		return display
	return "%s (Locked)" % display


func _efficiency_color(efficiency: float) -> Color:
	if efficiency >= 0.8:
		return RetrowaveTheme.SUCCESS
	if efficiency >= 0.5:
		return Color(1.0, 0.9, 0.2)
	return RetrowaveTheme.WARNING


func _refresh_detail_output(summary: Dictionary) -> void:
	var design: String = str(summary.get("current_design", ""))
	var cw := _civil_works_role(summary)
	var idle := (design.is_empty() or bool(summary.get("is_idle", false))) and cw.is_empty()
	var design_disp := "(idle)" if idle else _format_design_label(design)
	if not cw.is_empty():
		design_disp = "Civil Works · %s" % cw
	var output_label := str(summary.get("output_label", "")).strip_edges()
	if not cw.is_empty():
		output_label = "Civil Works · %s" % cw
	elif output_label.is_empty():
		output_label = "Idle" if idle else _format_roster_metrics(summary)
	if detail_headline != null:
		if not cw.is_empty():
			detail_headline.text = "%s  ·  Civil Works · %s" % [
				_province_display_name(summary.get("province_id", "?")),
				cw,
			]
		elif idle:
			detail_headline.text = "%s  ·  Unassigned  ·  Idle" % _province_display_name(
				summary.get("province_id", "?")
			)
		else:
			detail_headline.text = "%s  ·  %s  ·  %.0f%% eff  ·  %s" % [
				_province_display_name(summary.get("province_id", "?")),
				design_disp,
				float(summary.get("efficiency", 0.0)) * 100.0,
				output_label,
			]
	var lines: PackedStringArray = []
	var ftype := str(summary.get("factory_type", "unknown")).replace("_", " ")
	lines.append("Type: %s" % ftype)
	if not cw.is_empty():
		lines.append("Status: Civil Works · %s" % cw)
	elif idle:
		lines.append("Status: Idle / Unassigned")
	else:
		lines.append("Status: %s" % str(summary.get("status", "unknown")).replace("_", " "))
	lines.append("Design: %s" % design_disp)
	if typeof(TechnologyManager) != TYPE_NIL and not idle and cw.is_empty() and not design.is_empty():
		var tech_avail: Dictionary = TechnologyManager.get_design_availability(
			country_tag,
			str(summary.get("current_design", "")),
		)
		if not bool(tech_avail.get("available", true)):
			lines.append(str(tech_avail.get("reason", "Design locked by tech")))
	var retool_txt := "No"
	if bool(summary.get("is_retooling", false)):
		retool_txt = "Retooling · eff %.0f%%" % float(summary.get("retooling_eff_pct", 0.0))
		var rp := float(summary.get("retooling_pct", 0.0))
		if rp > 0.0:
			retool_txt = "Retooling · %.0f%% · eff %.0f%%" % [
				rp,
				float(summary.get("retooling_eff_pct", 0.0)),
			]
	lines.append(
		"Efficiency: %.1f%%   |   Retooling: %s"
		% [float(summary.get("efficiency", 0.0)) * 100.0, retool_txt]
	)
	if str(summary.get("output_kind", "")) == "shipyard" and not idle:
		lines.append("Hull: 1 hull per shipyard")
		lines.append(
			"Progress: %.0f%%   |   ETA: ~%dd"
			% [
				float(summary.get("progress_pct", 0.0)),
				int(ceili(maxf(float(summary.get("eta_days", 0.0)), 0.0))),
			]
		)
	elif not cw.is_empty():
		lines.append("Output: Civil Works · %s" % cw)
	elif idle:
		lines.append("Output: Idle")
	else:
		lines.append(
			"Output: %.1f %s/day"
			% [
				float(summary.get("units_per_day", 0.0)),
				str(summary.get("unit_noun", "units")),
			]
		)
	if str(summary.get("output_kind", "")) == "shipyard":
		lines.append("Lines: 1 hull")
	else:
		lines.append(
			"Lines: %d / %d"
			% [
				int(summary.get("assigned_lines", 0)),
				int(summary.get("max_lines", 1)),
			]
		)
	if detail_label != null:
		var layers: Dictionary = summary.get("line_layers", {})
		if layers.size() > 0:
			lines.append("")
			lines.append("— Production layers —")
			for lid in layers:
				var lyr := str(layers[lid])
				var line_name := _format_design_label(str(summary.get("current_design", "")))
				var ln: Variant = null
				if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("get_line"):
					ln = ProductionManager.get_line(str(lid))
				if ln != null and "design_id" in ln:
					var live_did := str(ln.design_id).strip_edges()
					if not live_did.is_empty():
						line_name = _format_design_label(live_did)
				if line_name.is_empty() or line_name == "(idle)":
					line_name = str(lid)
				lines.append("  Line %s: %s" % [line_name, lyr])
				if ln != null and ln.has_method("get_layer_trades_preview"):
					var tr: Dictionary = ln.get_layer_trades_preview()
					lines.append(
						"    trades  speed×%.2f  qual×%.2f  cost×%.2f  retool×%.2f"
						% [
							float(tr.get("speed", 1)),
							float(tr.get("quality", 1)),
							float(tr.get("cost", 1)),
							float(tr.get("retool", 1)),
						]
					)
					var desc := str(tr.get("desc", "")).strip_edges()
					if not desc.is_empty():
						lines.append("    %s" % desc)
		detail_label.text = "\n".join(lines)
		if detail_scroll != null:
			detail_scroll.scroll_vertical = 0
		_update_convert_shipyard_button(summary)
		call_deferred("_relayout_detail_wrap")


func _on_details_pressed(summary: Dictionary) -> void:
	_selected_factory_id = str(summary.get("factory_id", ""))
	if detail_title != null:
		detail_title.text = "Factory %s" % str(summary.get("factory_id", "?"))
	_refresh_detail_output(summary)

	# Layer buttons in dedicated row (not stacked over the label).
	_clear_layer_buttons()
	var owner := str(summary.get("owner_tag", country_tag))
	var layer_avail: Array = []
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("get_available_production_layers"):
		layer_avail = ProductionManager.get_available_production_layers(owner)
	var line_ids: Array = summary.get("assigned_line_ids", [])
	var host: Node = layer_button_row if layer_button_row != null else detail_panel
	for lyr in ["mass", "automated", "additive", "nano"]:
		var btn := Button.new()
		btn.text = lyr.capitalize()
		btn.custom_minimum_size = Vector2(78, 28)
		btn.tooltip_text = "Set first production line to %s layer." % lyr
		if lyr in layer_avail or lyr == "mass":
			RetrowaveTheme.style_primary_button(btn)
		else:
			btn.disabled = true
		btn.pressed.connect(func():
			if line_ids.size() > 0:
				var first_lid := str(line_ids[0])
				if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("set_line_production_layer"):
					var r := ProductionManager.set_line_production_layer(first_lid, lyr)
					if r.get("success", false):
						_toast_layer("Line %s → %s" % [first_lid, lyr])
						refresh_screen()
						var fresh := _find_factory_summary(_selected_factory_id)
						if not fresh.is_empty():
							_on_details_pressed(fresh)
					else:
						_toast_layer("Cannot set %s: %s" % [lyr, str(r.get("error", r))])
			else:
				_toast_layer("No lines on this factory to set layer")
		)
		host.add_child(btn)
		if not has_meta("layer_btns"):
			set_meta("layer_btns", [])
		var btns: Array = get_meta("layer_btns")
		btns.append(btn)
	_populate_factory_list()



func _on_change_pressed(summary: Dictionary) -> void:
	_selected_factory_id = str(summary.get("factory_id", ""))
	var tree := get_tree()
	if tree != null and tree.root != null:
		for c in tree.root.get_children():
			if (c is DesignPickerPopup or c is RetoolingWarningPopup) and is_instance_valid(c):
				(c as Window).hide()
				c.call_deferred("queue_free")
	var picker_scene: PackedScene = load("res://scenes/ui/DesignPickerPopup.tscn")
	if picker_scene == null:
		push_warning("DesignPickerPopup.tscn not found")
		return

	var picker: DesignPickerPopup = picker_scene.instantiate() as DesignPickerPopup
	if picker == null:
		return

	picker.factory_id = int(summary.get("factory_id", 0))
	picker.country_tag = country_tag
	picker.always_on_top = true
	picker.unresizable = false
	get_tree().root.add_child(picker)
	if picker.has_method("_raise_and_center"):
		picker.call_deferred("_raise_and_center")



func _clear_layer_buttons():
	if has_meta("layer_btns"):
		for b in get_meta("layer_btns"):
			if is_instance_valid(b): b.queue_free()
		set_meta("layer_btns", [])

func _toast_layer(msg: String):
	print("[LAYER UI] ", msg)
	if detail_label:
		detail_label.text += "\n" + msg
	if typeof(DebugOverlay) != TYPE_NIL:
		DebugOverlay.toast_map_debug(msg)

func _on_filter_changed(_value: Variant = null) -> void:
	_apply_filters()


func _province_display_name(pid_v: Variant) -> String:
	var pid := int(pid_v) if str(pid_v).is_valid_int() else -1
	if pid > 0:
		if typeof(MapManager) != TYPE_NIL:
			if MapManager.has_method("get_province"):
				var p: Variant = MapManager.get_province(pid)
				if p != null and "name" in p:
					var pname := str(p.get("name")).strip_edges()
					if not pname.is_empty():
						return pname
			elif MapManager.has_method("get_province_name"):
				var pn2 := str(MapManager.get_province_name(pid)).strip_edges()
				if not pn2.is_empty():
					return pn2
		if typeof(GameData) != TYPE_NIL and "provinces" in GameData:
			var provs_v: Variant = GameData.get("provinces")
			if provs_v is Dictionary and (provs_v as Dictionary).has(pid):
				var p2: Variant = (provs_v as Dictionary)[pid]
				if p2 is Dictionary:
					var pn3 := str((p2 as Dictionary).get("name", "")).strip_edges()
					if not pn3.is_empty():
						return pn3
				elif p2 != null and "name" in p2:
					var pn4 := str(p2.get("name")).strip_edges()
					if not pn4.is_empty():
						return pn4
	return "Prov %s" % str(pid_v)
