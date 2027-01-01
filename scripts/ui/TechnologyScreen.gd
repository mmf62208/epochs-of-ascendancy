# scripts/ui/TechnologyScreen.gd
class_name TechnologyScreen
extends DraggablePanel

const TECH_DOMAIN_ICON_DIR := "res://assets/graphics/icons/tech_domains/"

@export var country_tag: String = "USA"

@onready var title_label: Label = $TitleBar/TitleLabel
@onready var close_button: Button = $TitleBar/CloseButton
@onready var slots_label: Label = $MarginContainer/VBoxContainer/SummaryBar/SlotsLabel
@onready var rp_label: Label = $MarginContainer/VBoxContainer/SummaryBar/RpLabel
@onready var year_label: Label = $MarginContainer/VBoxContainer/SummaryBar/YearLabel
@onready var available_label: Label = $MarginContainer/VBoxContainer/SummaryBar/AvailableLabel
@onready var completed_label: Label = $MarginContainer/VBoxContainer/SummaryBar/CompletedLabel
@onready var compromised_label: Label = $MarginContainer/VBoxContainer/SummaryBar/CompromisedLabel
@onready var agent_summary_label: Label = $MarginContainer/VBoxContainer/AgentBar/AgentSummaryLabel
@onready var available_filter: CheckButton = $MarginContainer/VBoxContainer/ToolRow/AvailableFilter
@onready var active_research_label: Label = (
	$MarginContainer/VBoxContainer/ActiveBar/ActiveResearchLabel
)
@onready var footer_label: Label = $MarginContainer/VBoxContainer/FooterLabel
@onready var domain_filter: OptionButton = $MarginContainer/VBoxContainer/ToolRow/DomainFilter
@onready var view_mode_filter: OptionButton = $MarginContainer/VBoxContainer/ToolRow/ViewModeFilter
@onready var era_slider: HSlider = $MarginContainer/VBoxContainer/ToolRow/EraSlider
@onready var era_value_label: Label = $MarginContainer/VBoxContainer/ToolRow/EraValueLabel
@onready var reset_view_button: Button = $MarginContainer/VBoxContainer/ToolRow/ResetViewButton
@onready var list_scroll: ScrollContainer = $MarginContainer/VBoxContainer/BodyRow/MainColumn/ListScroll
@onready var research_list: VBoxContainer = (
	$MarginContainer/VBoxContainer/BodyRow/MainColumn/ListScroll/ResearchList
)
@onready var graph_view: TechnologyGraphView = (
	$MarginContainer/VBoxContainer/BodyRow/MainColumn/TechnologyGraphView
)
@onready var doctrine_panel: PanelContainer = (
	$MarginContainer/VBoxContainer/BodyRow/MainColumn/DoctrinePanel
)
@onready var doctrine_header: Label = (
	$MarginContainer/VBoxContainer/BodyRow/MainColumn/DoctrinePanel/DoctrineMargin/DoctrineVBox/DoctrineHeader
)
@onready var doctrine_xp_label: Label = (
	$MarginContainer/VBoxContainer/BodyRow/MainColumn/DoctrinePanel/DoctrineMargin/DoctrineVBox/DoctrineXpLabel
)
@onready var open_training_button: Button = (
	$MarginContainer/VBoxContainer/BodyRow/MainColumn/DoctrinePanel/DoctrineMargin/DoctrineVBox/OpenTrainingButton
)
@onready var doctrine_list: VBoxContainer = (
	$MarginContainer/VBoxContainer/BodyRow/MainColumn/DoctrinePanel/DoctrineMargin/DoctrineVBox/DoctrineScroll/DoctrineList
)
@onready var inspector_panel: PanelContainer = $MarginContainer/VBoxContainer/BodyRow/InspectorPanel
@onready var inspector_title: Label = (
	$MarginContainer/VBoxContainer/BodyRow/InspectorPanel/InspectorMargin/InspectorVBox/InspectorTitle
)
@onready var inspector_benefit: Label = (
	$MarginContainer/VBoxContainer/BodyRow/InspectorPanel/InspectorMargin/InspectorVBox/InspectorBenefit
)
@onready var inspector_body_scroll: ScrollContainer = (
	$MarginContainer/VBoxContainer/BodyRow/InspectorPanel/InspectorMargin/InspectorVBox/InspectorBodyScroll
)
@onready var inspector_body: Label = (
	$MarginContainer/VBoxContainer/BodyRow/InspectorPanel/InspectorMargin/InspectorVBox/InspectorBodyScroll/InspectorBody
)
@onready var research_button: Button = (
	$MarginContainer/VBoxContainer/BodyRow/InspectorPanel/InspectorMargin/InspectorVBox/InspectorActions/ResearchButton
)
@onready var cancel_button: Button = (
	$MarginContainer/VBoxContainer/BodyRow/InspectorPanel/InspectorMargin/InspectorVBox/InspectorActions/CancelButton
)

var current_data: TechnologyScreenData
var _selected_tech_id: String = ""
var _domain_filter_id: String = "all"
var _view_mode: String = "list"
var _era_filter_key: String = "all"
var _available_only: bool = true
var _pending_select_tech_id: String = ""
var _select_refresh_queued: bool = false
var _domain_filter_ready: bool = false
var _domain_counts_cache: Dictionary = {}
var _view_mode_ready: bool = false
var _list_sig: String = ""
var _scroll_idle_queued: bool = false
var _active_refresh_queued: bool = false
var _full_refresh_queued: bool = false


func _ready() -> void:
	add_to_group("technology_screen")
	drag_handle = $TitleBar
	super._ready()
	set_meta("eoa_open_seq", Time.get_ticks_msec())
	# Stay above map/HUD; root-child Controls can sit under map canvas layers otherwise.
	z_index = 80
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	close_button.pressed.connect(_on_close_pressed)
	research_button.pressed.connect(_on_research_pressed)
	cancel_button.pressed.connect(_on_cancel_pressed)
	domain_filter.item_selected.connect(_on_domain_changed)
	view_mode_filter.item_selected.connect(_on_view_mode_changed)
	# Do NOT connect era_slider before first paint — value_changed→refresh_screen in _setup
	# was stacking 2–3 full tree rebuilds and freezing F5 before the panel appeared.
	reset_view_button.pressed.connect(_on_reset_view_pressed)
	open_training_button.pressed.connect(_on_open_training_pressed)
	if available_filter != null:
		available_filter.set_pressed_no_signal(true)
		_available_only = true
		available_filter.toggled.connect(_on_available_filter_toggled)
		available_filter.tooltip_text = "Show technologies you can research now (current year, nation, and prerequisites)."
	if graph_view:
		graph_view.node_selected.connect(_on_graph_node_selected)
	_apply_screen_theme()
	_connect_manager_signals()
	_setup_view_mode_filter()
	_setup_domain_filter_shell()
	_center_on_viewport()
	# First visible frame, then load data once.
	call_deferred("_deferred_first_refresh")


func _center_on_viewport() -> void:
	if user_placed:
		return
	var vp := get_viewport()
	if vp == null:
		return
	var sz: Vector2 = vp.get_visible_rect().size
	var panel_sz := size
	if panel_sz.x < 8.0 or panel_sz.y < 8.0:
		panel_sz = Vector2(1040, 620)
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
	global_position.y = maxf(56.0, global_position.y)  # below top bar
	var title := get_node_or_null("TitleBar") as Control
	if title != null:
		_pass_title_bar_chrome(title)


func _setup_domain_filter_shell() -> void:
	# Minimal filter UI without full domain scan (scan happens in first refresh).
	domain_filter.clear()
	domain_filter.add_item("All")
	domain_filter.set_item_metadata(0, "all")
	domain_filter.select(0)
	_domain_filter_id = "all"
	_domain_filter_ready = true


func _deferred_first_refresh() -> void:
	if not is_inside_tree():
		return
	# call_deferred runs before the first paint. Wait one frame so the shell
	# is on screen, then build the list.
	await get_tree().process_frame
	if not is_inside_tree():
		return
	_setup_era_slider_quiet()
	if not era_slider.value_changed.is_connected(_on_era_slider_changed):
		era_slider.value_changed.connect(_on_era_slider_changed)
	refresh_screen()
	_center_on_viewport()
	print("TechnologyScreen: opened for %s (entries will list after refresh)" % country_tag)


func _setup_era_slider_quiet() -> void:
	## Set era slider without emitting value_changed (avoids double refresh).
	var keys := TechnologyManager.get_era_swimlane_keys()
	var labels := TechnologyManager.get_era_swimlane_labels()
	era_slider.min_value = 0
	era_slider.max_value = maxf(float(keys.size() - 1), 0.0)
	era_slider.step = 1.0
	era_slider.set_value_no_signal(0.0)
	_era_filter_key = str(keys[0]) if not keys.is_empty() else "all"
	if not labels.is_empty():
		era_value_label.text = str(labels[0])


func _exit_tree() -> void:
	if typeof(TechnologyManager) == TYPE_NIL:
		return
	if TechnologyManager.research_state_changed.is_connected(_on_research_state_changed):
		TechnologyManager.research_state_changed.disconnect(_on_research_state_changed)
	if TechnologyManager.research_progress_changed.is_connected(_on_research_progress_changed):
		TechnologyManager.research_progress_changed.disconnect(_on_research_progress_changed)
	if TechnologyManager.agent_tech_state_changed.is_connected(_on_research_state_changed):
		TechnologyManager.agent_tech_state_changed.disconnect(_on_research_state_changed)
	if typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_signal("load_completed") and SaveLoadManager.load_completed.is_connected(_on_save_load_completed):
		SaveLoadManager.load_completed.disconnect(_on_save_load_completed)


func _connect_manager_signals() -> void:
	if typeof(TechnologyManager) == TYPE_NIL:
		return
	if not TechnologyManager.research_state_changed.is_connected(_on_research_state_changed):
		TechnologyManager.research_state_changed.connect(_on_research_state_changed)
	if TechnologyManager.has_signal("research_progress_changed") and not TechnologyManager.research_progress_changed.is_connected(_on_research_progress_changed):
		TechnologyManager.research_progress_changed.connect(_on_research_progress_changed)
	if typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_signal("load_completed") and not SaveLoadManager.load_completed.is_connected(_on_save_load_completed):
		SaveLoadManager.load_completed.connect(_on_save_load_completed)
	if not TechnologyManager.agent_tech_state_changed.is_connected(_on_research_state_changed):
		TechnologyManager.agent_tech_state_changed.connect(_on_research_state_changed)


func _on_research_state_changed(tag: String) -> void:
	if tag.strip_edges().to_upper() == country_tag.strip_edges().to_upper() and is_inside_tree():
		# Starts, cancellations, and completions historically update immediately.
		refresh_screen()


func _on_save_load_completed(_slot_name: String) -> void:
	# SaveLoadManager emits after every subsystem has applied the save. One
	# deferred refresh is enough even when several country signals fired first.
	_queue_full_refresh()


func _on_research_progress_changed(tag: String) -> void:
	if tag.strip_edges().to_upper() != country_tag.strip_edges().to_upper() or not is_inside_tree():
		return
	if _active_refresh_queued:
		return
	_active_refresh_queued = true
	call_deferred("_flush_active_research_refresh")


func _queue_full_refresh() -> void:
	if _full_refresh_queued or not is_inside_tree():
		return
	_full_refresh_queued = true
	call_deferred("_flush_full_refresh")


func _flush_full_refresh() -> void:
	_full_refresh_queued = false
	if is_inside_tree():
		refresh_screen()


func _flush_active_research_refresh() -> void:
	_active_refresh_queued = false
	if not is_inside_tree() or typeof(TechnologyManager) == TYPE_NIL:
		return
	# Keep the expensive tree/list/graph untouched while only progress changes.
	if current_data == null:
		_queue_full_refresh()
		return
	current_data.active_research = TechnologyManager.get_active_research_summaries(country_tag)
	_populate_active_bar()
	_update_in_progress_rows()
	if not _selected_tech_id.is_empty():
		var inspector_scroll_position := inspector_body_scroll.scroll_vertical if inspector_body_scroll != null else 0
		current_data.inspector = TechnologyManager.get_tech_inspector(country_tag, _selected_tech_id)
		_update_inspector()
		if inspector_body_scroll != null:
			inspector_body_scroll.scroll_vertical = inspector_scroll_position


func _update_in_progress_rows() -> void:
	if current_data == null or research_list == null:
		return
	var by_id: Dictionary = {}
	for raw in current_data.active_research:
		if typeof(raw) == TYPE_DICTIONARY:
			var summary := raw as Dictionary
			by_id[str(summary.get("tech_id", ""))] = summary
	for raw_entry in current_data.research_entries:
		if typeof(raw_entry) != TYPE_DICTIONARY:
			continue
		var entry := raw_entry as Dictionary
		var tech_id := str(entry.get("tech_id", ""))
		if not by_id.has(tech_id):
			continue
		var summary: Dictionary = by_id[tech_id]
		for key in ["progress_days", "total_days", "days_remaining", "eta_days", "progress_pct"]:
			if summary.has(key):
				entry[key] = summary[key]
		var panel: PanelContainer = null
		for child in research_list.get_children():
			if child is PanelContainer and str(child.get_meta("eoa_tech_id", "")) == tech_id:
				panel = child as PanelContainer
				break
		if panel == null:
			continue
		var bar := panel.get_meta("eoa_progress_bar", null) as ProgressBar
		if bar != null and is_instance_valid(bar):
			bar.value = float(entry.get("progress_pct", 0.0))
		var meta := panel.get_meta("eoa_progress_meta", null) as Label
		if meta != null and is_instance_valid(meta):
			var pct := int(round(float(entry.get("progress_pct", 0.0)) * 100.0))
			var eta := float(entry.get("eta_days", 0.0))
			var base := str(panel.get_meta("eoa_progress_meta_base", ""))
			meta.text = base + (" · %d%% · ~%.0fd ETA" % [pct, eta] if eta > 0.0 else " · %d%%" % pct)


func _setup_view_mode_filter() -> void:
	if _view_mode_ready:
		return
	view_mode_filter.clear()
	view_mode_filter.add_item("List")
	view_mode_filter.add_item("Graph")
	view_mode_filter.set_item_metadata(0, "list")
	view_mode_filter.set_item_metadata(1, "graph")
	view_mode_filter.select(0)
	_view_mode = "list"
	_view_mode_ready = true


func _setup_era_slider() -> void:
	## Legacy entry used by callers; quiet setup + one refresh.
	_setup_era_slider_quiet()
	if not era_slider.value_changed.is_connected(_on_era_slider_changed):
		era_slider.value_changed.connect(_on_era_slider_changed)


func _setup_domain_filter() -> void:
	_setup_domain_filter_shell()


func _rebuild_domain_filter(
	domains_present: Array[String],
	domain_counts: Dictionary = {},
	active_research: Array = [],
) -> void:
	var ids := TechnologyManager.get_domain_tab_ids()
	var labels := TechnologyManager.get_domain_tab_labels()
	var previous := _domain_filter_id
	domain_filter.clear()
	for i in range(mini(ids.size(), labels.size())):
		var domain_id := str(ids[i])
		if domain_id.begins_with("_"):
			continue
		if domain_id != "all" and domain_id not in domains_present:
			continue
		var idx := domain_filter.item_count
		var label := str(labels[i])
		if domain_counts.has(domain_id):
			label += " (%d)" % int(domain_counts[domain_id])
		if _domain_has_active_research(domain_id):
			label = "● " + label
		domain_filter.add_item(label)
		domain_filter.set_item_metadata(idx, domain_id)
		var dtex := _tech_domain_icon(domain_id)
		if dtex != null:
			domain_filter.set_item_icon(idx, dtex)
	var pick := 0
	for i in range(domain_filter.item_count):
		if str(domain_filter.get_item_metadata(i)) == previous:
			pick = i
			break
	if domain_filter.item_count > 0:
		domain_filter.select(pick)
		_domain_filter_id = str(domain_filter.get_item_metadata(pick))
	else:
		_domain_filter_id = "all"
	_domain_filter_ready = true


func _tech_domain_icon(domain_id: String) -> Texture2D:
	var d := domain_id.strip_edges().to_lower()
	if d == "all" or d.is_empty():
		return null
	# Map doctrine subdomains to doctrine pack icon
	if d.ends_with("_doctrine") or d == "doctrine":
		d = "doctrine"
	var path32 := "%s%s_32.png" % [TECH_DOMAIN_ICON_DIR, d]
	var path64 := "%s%s_64.png" % [TECH_DOMAIN_ICON_DIR, d]
	if ResourceLoader.exists(path32):
		return load(path32) as Texture2D
	if ResourceLoader.exists(path64):
		return load(path64) as Texture2D
	return null


func _apply_screen_theme() -> void:
	# Nudge content ~6px right / ~4px down for HUD chrome alignment.
	var margin := get_node_or_null("MarginContainer") as MarginContainer
	if margin != null:
		margin.add_theme_constant_override("margin_left", 26)
		margin.add_theme_constant_override("margin_top", 16)
		margin.add_theme_constant_override("margin_right", 20)
		margin.add_theme_constant_override("margin_bottom", 12)
	RetrowaveTheme.style_production_screen(self)
	RetrowaveTheme.style_title(title_label, RetrowaveTheme.CYAN)
	RetrowaveTheme.style_secondary_button(close_button)
	RetrowaveTheme.style_summary_metric(slots_label, RetrowaveTheme.CYAN)
	RetrowaveTheme.style_summary_metric(rp_label, RetrowaveTheme.MAGENTA)
	RetrowaveTheme.style_summary_metric(year_label)
	RetrowaveTheme.style_summary_metric(available_label, RetrowaveTheme.SUCCESS)
	RetrowaveTheme.style_summary_metric(completed_label)
	RetrowaveTheme.style_summary_metric(compromised_label, RetrowaveTheme.WARNING)
	RetrowaveTheme.style_body_label(agent_summary_label)
	if available_filter != null:
		available_filter.add_theme_font_size_override("font_size", RetrowaveTheme.font_px(14))
	RetrowaveTheme.style_filter_option(domain_filter)
	RetrowaveTheme.style_filter_option(view_mode_filter)
	# Flat panels — no ornamented red corner chrome on Technology.
	RetrowaveTheme.style_detail_panel_flat(inspector_panel)
	RetrowaveTheme.style_detail_panel_flat(doctrine_panel)
	var inspector_margin := get_node_or_null(
		"MarginContainer/VBoxContainer/BodyRow/InspectorPanel/InspectorMargin"
	) as MarginContainer
	if inspector_margin != null:
		# Title down ~2px, text inside box ~1px right.
		inspector_margin.add_theme_constant_override("margin_left", 15)
		inspector_margin.add_theme_constant_override("margin_top", 14)
		inspector_margin.add_theme_constant_override("margin_right", 12)
		inspector_margin.add_theme_constant_override("margin_bottom", 10)
	# Bold tech name line (e.g. Biplane Airframes): larger + primary color.
	RetrowaveTheme.style_title(inspector_title, RetrowaveTheme.TEXT_PRIMARY)
	inspector_title.add_theme_font_size_override("font_size", 18)
	inspector_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	inspector_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if inspector_benefit != null:
		RetrowaveTheme.style_body_label(inspector_benefit)
		inspector_benefit.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		inspector_benefit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		inspector_benefit.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	if inspector_body_scroll != null:
		inspector_body_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		inspector_body_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		inspector_body_scroll.clip_contents = true
		inspector_body_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_body_label(inspector_body)
	inspector_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	inspector_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_body_label(doctrine_header)
	RetrowaveTheme.style_body_label(doctrine_xp_label)
	RetrowaveTheme.style_primary_button(research_button)
	RetrowaveTheme.style_primary_button(open_training_button)
	RetrowaveTheme.style_secondary_button(cancel_button)
	RetrowaveTheme.style_secondary_button(reset_view_button)
	RetrowaveTheme.style_body_label($MarginContainer/VBoxContainer/ActiveBar/ActiveTitle)
	RetrowaveTheme.style_body_label(active_research_label)
	RetrowaveTheme.style_body_label(era_value_label)
	RetrowaveTheme.style_body_label(footer_label)
	call_deferred("_relayout_inspector_wrap")


func _unhandled_input(event: InputEvent) -> void:
	if not _is_tech_cancel(event):
		return
	if is_queued_for_deletion() or _tech_escape_yields():
		return
	queue_free()
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _is_tech_cancel(event: InputEvent) -> bool:
	if event == null or not event.is_pressed() or event.is_echo():
		return false
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE or key.key_label == KEY_ESCAPE:
			return true
	return event.is_action_pressed("ui_cancel")


func _tech_escape_yields() -> bool:
	var tree := get_tree()
	if tree != null and tree.root != null:
		var dip := tree.root.find_child("DiplomacyView", true, false)
		if dip != null and is_instance_valid(dip) and not dip.is_queued_for_deletion():
			if dip is Window and (dip as Window).visible:
				return true
			if dip is CanvasItem and (dip as CanvasItem).visible:
				return true
	return not _is_frontmost_draggable()


func _on_close_pressed() -> void:
	var vp := get_viewport()
	if vp != null:
		MapViewInput.release_gui_focus(vp)
	queue_free()


func _on_domain_changed(_index: int) -> void:
	var meta = domain_filter.get_item_metadata(domain_filter.selected)
	_domain_filter_id = str(meta) if meta != null else "all"
	refresh_screen()


func _on_view_mode_changed(_index: int) -> void:
	var meta = view_mode_filter.get_item_metadata(view_mode_filter.selected)
	_view_mode = str(meta) if meta != null else "list"
	_apply_view_visibility()
	refresh_screen()


func _on_era_slider_changed(value: float) -> void:
	var keys := TechnologyManager.get_era_swimlane_keys()
	var labels := TechnologyManager.get_era_swimlane_labels()
	var idx := clampi(int(round(value)), 0, maxi(keys.size() - 1, 0))
	_era_filter_key = str(keys[idx])
	if idx < labels.size():
		era_value_label.text = str(labels[idx])
	refresh_screen()


func _on_reset_view_pressed() -> void:
	if graph_view:
		graph_view.reset_view()


func _on_graph_node_selected(tech_id: String) -> void:
	_queue_row_select(tech_id)


func _on_available_filter_toggled(pressed: bool) -> void:
	_available_only = pressed
	refresh_screen()


func _populate_agent_bar() -> void:
	var summary: Dictionary = current_data.agent_tech_summary
	if summary.is_empty():
		agent_summary_label.text = "Espionage: no active technology operations"
		return
	var parts: PackedStringArray = []
	var bonus := float(summary.get("tech_intel_rp_bonus", 0.0))
	if bonus > 0.0:
		parts.append("+%.1f RP/day intel" % bonus)
	if bool(summary.get("theft_protection_active", false)):
		parts.append("theft shield to %d" % int(summary.get("theft_protection_until", 0)))
	var compromised := int(summary.get("compromised_tech_count", 0))
	if compromised > 0:
		parts.append("%d compromised projects" % compromised)
	var missions: Array = summary.get("active_tech_missions", []) as Array
	if not missions.is_empty():
		parts.append("%d active tech missions" % missions.size())
	if parts.is_empty():
		agent_summary_label.text = "Espionage: standing by"
	else:
		agent_summary_label.text = "Espionage: " + ", ".join(parts)


func _apply_filter_tooltips() -> void:
	if current_data == null:
		return
	domain_filter.tooltip_text = _domain_filter_tooltip_line(_domain_filter_id, _domain_counts_cache)
	if current_data.research_entries.is_empty():
		domain_filter.tooltip_text += "\nNo matches — try All or a different era."
	era_value_label.tooltip_text = "Era swimlane: %s" % _era_filter_key
	available_label.tooltip_text = "%d technologies available to start now" % current_data.available_count


func _apply_map_integration_hint() -> void:
	if current_data == null:
		return
	var parts: PackedStringArray = []
	if not current_data.map_integration_note.is_empty():
		parts.append(current_data.map_integration_note)
	if not current_data.map_legend_bbcode.is_empty():
		parts.append(_strip_bbcode_tags(current_data.map_legend_bbcode))
	slots_label.tooltip_text = "\n".join(parts) if not parts.is_empty() else ""
	var footer := "Map: tooltips show research, factory gates, and [RAD] Support/Radio on your provinces"
	if MapTechnologyContext.has_support_radio_bonuses(country_tag):
		footer += " (bonuses active)"
	footer_label.text = footer
	footer_label.tooltip_text = current_data.map_integration_note


func _strip_bbcode_tags(text: String) -> String:
	var out := ""
	var i := 0
	while i < text.length():
		if text[i] == "[":
			var close := text.find("]", i + 1)
			if close < 0:
				out += text.substr(i)
				break
			i = close + 1
			continue
		out += text[i]
		i += 1
	return out.strip_edges()


func _count_entries_by_domain(tag: String, era_key: String) -> Dictionary:
	## Prefer counting from an already-fetched list; avoid a second full tree build.
	if typeof(TechnologyManager) == TYPE_NIL:
		return {}
	if current_data != null and not current_data.research_entries.is_empty() and era_key == _era_filter_key:
		return _count_entries_by_domain_from_entries(current_data.research_entries)
	var preview = TechnologyManager.get_technology_screen_data(tag, "all", "", era_key)
	return _count_entries_by_domain_from_entries(preview.research_entries)


func _count_entries_by_domain_from_entries(entries: Array) -> Dictionary:
	var counts: Dictionary = {}
	var status_counts: Dictionary = {}
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var row := entry as Dictionary
		var domain_id := str(row.get("domain", ""))
		if domain_id.is_empty():
			continue
		counts[domain_id] = int(counts.get(domain_id, 0)) + 1
		if not status_counts.has(domain_id):
			status_counts[domain_id] = {"available": 0, "in_progress": 0, "completed": 0}
		var bucket: Dictionary = status_counts[domain_id] as Dictionary
		var st := str(row.get("status", ""))
		if bucket.has(st):
			bucket[st] = int(bucket[st]) + 1
	counts["all"] = entries.size()
	counts["_status_by_domain"] = status_counts
	return counts


func _domain_has_active_research(domain_id: String, active_research: Array = []) -> bool:
	if domain_id == "all":
		return false
	var slots := active_research
	if slots.is_empty() and current_data != null:
		slots = current_data.active_research
	for slot in slots:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		if str((slot as Dictionary).get("domain", "")) == domain_id:
			return true
	return false


func _domain_filter_tooltip_line(domain_id: String, counts: Dictionary) -> String:
	var total := int(counts.get(domain_id, 0))
	var status_map: Dictionary = counts.get("_status_by_domain", {}) as Dictionary
	if not status_map.has(domain_id):
		return "Filter: %s (%d technologies in current era)" % [domain_id, total]
	var bucket: Dictionary = status_map[domain_id] as Dictionary
	var line := (
		"Filter: %s — %d shown · %d available · %d in progress · %d completed"
		% [
			domain_id,
			total,
			int(bucket.get("available", 0)),
			int(bucket.get("in_progress", 0)),
			int(bucket.get("completed", 0)),
		]
	)
	if domain_id == "support" and MapTechnologyContext.has_support_radio_bonuses(country_tag):
		line += "\n[RAD] Active on map: planning boosts reinforcement; recon softens route interdiction."
	return line


func _on_open_training_pressed() -> void:
	if current_data == null or current_data.primary_leader_id.is_empty():
		return
	TrainingPathScreen.open(self, current_data.primary_leader_id)


func _on_research_pressed() -> void:
	if _selected_tech_id.is_empty() or typeof(TechnologyManager) == TYPE_NIL:
		return
	if TechnologyManager.start_research(country_tag, _selected_tech_id):
		refresh_screen()


func _on_cancel_pressed() -> void:
	if _selected_tech_id.is_empty() or typeof(TechnologyManager) == TYPE_NIL:
		return
	if TechnologyManager.cancel_research(country_tag, _selected_tech_id):
		refresh_screen()


func refresh_screen() -> void:
	if typeof(TechnologyManager) == TYPE_NIL:
		return
	# Single data pull (was 2× get_technology_screen_data + domain recount = freeze on open).
	var era_key := "all" if _available_only else _era_filter_key
	current_data = TechnologyManager.get_technology_screen_data(
		country_tag,
		_domain_filter_id,
		_selected_tech_id,
		era_key,
		_view_mode == "graph",
	)
	# Available-only filter zeros list counts (locked/completed/compromised) so
	# the header must snapshot Done/Compromised before that wipe.
	var header_completed := current_data.completed_count
	var header_compromised := current_data.compromised_count
	if _available_only:
		_filter_available_entries()
	if not _selected_tech_id.is_empty():
		var still_visible := false
		for entry in current_data.research_entries:
			if str(entry.get("tech_id", "")) == _selected_tech_id:
				still_visible = true
				break
		if not still_visible and not current_data.research_entries.is_empty():
			_selected_tech_id = str(current_data.research_entries[0].get("tech_id", ""))
			current_data = TechnologyManager.get_technology_screen_data(
				country_tag,
				_domain_filter_id,
				_selected_tech_id,
				era_key,
				_view_mode == "graph",
			)
			header_completed = current_data.completed_count
			header_compromised = current_data.compromised_count
			if _available_only:
				_filter_available_entries()
	elif not current_data.research_entries.is_empty():
		_selected_tech_id = str(current_data.research_entries[0].get("tech_id", ""))
		current_data.selected_tech_id = _selected_tech_id
		if typeof(TechnologyManager) != TYPE_NIL:
			current_data.inspector = TechnologyManager.get_tech_inspector(country_tag, _selected_tech_id)

	var domain_counts := _count_entries_by_domain_from_entries(current_data.research_entries)
	_domain_counts_cache = domain_counts
	_rebuild_domain_filter(current_data.domains_present, domain_counts, current_data.active_research)

	title_label.text = "Technology — %s" % country_tag
	slots_label.text = "Slots: %d/%d" % [
		current_data.research_slots_used,
		current_data.research_slots_max,
	]
	if current_data.in_progress_count > 0:
		slots_label.text += " · %d researching" % current_data.in_progress_count
	elif current_data.has_idle_slot:
		slots_label.text += " · idle"
	rp_label.text = "RP/day: %.1f" % current_data.daily_rp
	var rp_tip := current_data.daily_rp_tooltip
	if typeof(TechnologyManager) != TYPE_NIL:
		var support := MapTechnologyContext.build_support_radio_glance_bbcode(country_tag)
		if not support.is_empty():
			rp_tip = (rp_tip + "\n" + support) if not rp_tip.is_empty() else _strip_bbcode_tags(support)
		if current_data.has_idle_slot and not current_data.banked_rp_label.is_empty():
			rp_tip = (rp_tip + "\n" + current_data.banked_rp_label) if not rp_tip.is_empty() else current_data.banked_rp_label
	rp_label.tooltip_text = rp_tip
	year_label.text = "Year: %d" % current_data.current_year
	available_label.text = "Available: %d" % current_data.available_count
	# Done/Compromised must survive the Available filter wipe. Prefer the
	# live country completed dict so the header increments on completion
	# even when the list is showing only researchable rows.
	var done_n := header_completed
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_method("get_completed_count"):
		done_n = int(TechnologyManager.get_completed_count(country_tag))
	completed_label.text = "Done: %d" % done_n
	compromised_label.text = "Compromised: %d" % header_compromised
	if current_data.compromised_count > 0:
		compromised_label.modulate = RetrowaveTheme.WARNING
	else:
		compromised_label.modulate = Color.WHITE
	_populate_agent_bar()
	_apply_map_integration_hint()
	_apply_filter_tooltips()
	_populate_active_bar()
	_apply_view_visibility()
	_populate_research_list()
	_populate_graph()
	_populate_doctrine_panel()
	_update_inspector()


func _apply_view_visibility() -> void:
	var is_doctrine := _domain_filter_id == "doctrine"
	doctrine_panel.visible = is_doctrine
	list_scroll.visible = _view_mode == "list"
	if graph_view:
		graph_view.visible = _view_mode == "graph"
	if is_doctrine:
		if list_scroll.visible:
			list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			list_scroll.custom_minimum_size = Vector2(0, 120)
		if graph_view and graph_view.visible:
			graph_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
			graph_view.custom_minimum_size = Vector2(0, 140)
		doctrine_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	else:
		list_scroll.custom_minimum_size = Vector2.ZERO
		if graph_view:
			graph_view.custom_minimum_size = Vector2.ZERO
	reset_view_button.visible = _view_mode == "graph"


func _populate_active_bar() -> void:
	if current_data.active_research.is_empty():
		if current_data.has_idle_slot and not current_data.banked_rp_label.is_empty():
			active_research_label.text = current_data.banked_rp_label
			active_research_label.modulate = Color.WHITE
		else:
			active_research_label.text = "—"
			active_research_label.modulate = RetrowaveTheme.TEXT_DIM
		active_research_label.tooltip_text = current_data.banked_rp_label
		active_research_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		return
	var parts: PackedStringArray = []
	for slot in current_data.active_research:
		if typeof(slot) != TYPE_DICTIONARY:
			continue
		var pct := int(round(float(slot.get("progress_pct", 0.0)) * 100.0))
		var eta := float(slot.get("eta_days", slot.get("days_remaining", 0.0)))
		var filled := int(round(float(slot.get("progress_pct", 0.0)) * 6.0))
		var bar := ""
		for i in range(6):
			bar += "█" if i < filled else "░"
		var domain := str(slot.get("domain", ""))
		var prefix := "[RAD] " if domain == "support" else ""
		if eta > 0.0:
			parts.append("%s%s %s %d%% ~%.0fd" % [prefix, slot.get("name", ""), bar, pct, eta])
		else:
			parts.append("%s%s %s %d%%" % [prefix, slot.get("name", ""), bar, pct])
	active_research_label.text = ", ".join(parts)
	if current_data.has_idle_slot and not current_data.banked_rp_label.is_empty():
		active_research_label.text += " · " + current_data.banked_rp_label
	var tip_parts: PackedStringArray = ["Active research at %.1f RP/day" % current_data.daily_rp]
	if current_data.has_idle_slot and not current_data.banked_rp_label.is_empty():
		tip_parts.append(current_data.banked_rp_label)
	if MapTechnologyContext.has_support_radio_bonuses(country_tag):
		tip_parts.append(_strip_bbcode_tags(MapTechnologyContext.build_support_supply_effect_bbcode(country_tag)))
	active_research_label.tooltip_text = "\n".join(tip_parts)
	active_research_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	active_research_label.modulate = Color.WHITE


func _filter_available_entries() -> void:
	if current_data == null:
		return
	current_data.filter_available_entries()


func _research_list_signature() -> String:
	if current_data == null:
		return ""
	var bits: PackedStringArray = PackedStringArray()
	for entry in current_data.research_entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = entry as Dictionary
		bits.append("%s:%s:%s" % [
			str(row.get("tech_id", "")),
			str(row.get("status", "")),
			str(row.get("progress_pct", "")),
		])
	return "%s|%s|%s|%d" % [_domain_filter_id, str(_available_only), "|".join(bits), bits.size()]


func _wire_list_scroll_throttle() -> void:
	if list_scroll == null:
		return
	var bar := list_scroll.get_v_scroll_bar()
	if bar != null and not bar.value_changed.is_connected(_on_list_scrolled):
		bar.value_changed.connect(_on_list_scrolled)


func _on_list_scrolled(_value: float) -> void:
	# Scroll must not rebuild/relayout the full tech list.
	if _scroll_idle_queued:
		return
	_scroll_idle_queued = true
	call_deferred("_flush_list_scroll_idle")


func _flush_list_scroll_idle() -> void:
	_scroll_idle_queued = false


func _apply_row_selection_modulates() -> void:
	if research_list == null:
		return
	for child in research_list.get_children():
		if not (child is PanelContainer):
			continue
		var panel := child as PanelContainer
		var tech_id := str(panel.get_meta("eoa_tech_id", ""))
		if tech_id.is_empty():
			continue
		var status := str(panel.get_meta("eoa_tech_status", "locked"))
		if tech_id == _selected_tech_id:
			panel.modulate = Color(1.0, 0.95, 0.75)
		elif status == "available":
			panel.modulate = Color(0.85, 1.0, 0.9)
		elif status == "in_progress":
			panel.modulate = Color(0.75, 0.9, 1.0)
		elif status == "completed":
			panel.modulate = Color(0.7, 0.85, 0.7)
		elif status == "compromised":
			panel.modulate = Color(1.0, 0.6, 0.6)
		else:
			panel.modulate = Color(0.65, 0.65, 0.7)


func _populate_research_list() -> void:
	_wire_list_scroll_throttle()
	var sig := _research_list_signature()
	if sig == _list_sig and research_list.get_child_count() > 0:
		_apply_row_selection_modulates()
		return
	_list_sig = sig
	# Build rows off the tree. In-tree add_child lays out on every row (O(n²)).
	var parent := research_list.get_parent()
	var idx := research_list.get_index() if parent != null else 0
	if parent != null:
		parent.remove_child(research_list)
	for child in research_list.get_children():
		research_list.remove_child(child)
		child.queue_free()
	if list_scroll != null and list_scroll.visible:
		if current_data.research_entries.is_empty():
			var empty := Label.new()
			empty.text = (
				"No technologies match domain (%s) or era (%s). Try All domains or a wider era."
				% [_domain_filter_id, _era_filter_key]
			)
			empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			RetrowaveTheme.style_body_label(empty)
			research_list.add_child(empty)
		else:
			for entry in current_data.research_entries:
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				research_list.add_child(_create_research_row(entry as Dictionary))
	if parent != null:
		parent.add_child(research_list)
		parent.move_child(research_list, mini(idx, parent.get_child_count() - 1))


func _populate_graph() -> void:
	if graph_view == null or not graph_view.visible:
		return
	graph_view.set_graph_data(
		current_data.graph_nodes,
		current_data.graph_edges,
		_selected_tech_id,
	)


func _populate_doctrine_panel() -> void:
	for child in doctrine_list.get_children():
		child.queue_free()
	if not doctrine_panel.visible:
		return

	doctrine_xp_label.text = "National Doctrine XP: %d — %s" % [
		current_data.doctrine_xp,
		current_data.doctrine_xp_hint,
	]
	if current_data.primary_leader_name.is_empty():
		open_training_button.text = "Open Leader Training Paths"
		open_training_button.disabled = true
		open_training_button.tooltip_text = "No active leader found for this country."
	else:
		open_training_button.text = "Training Paths — %s" % current_data.primary_leader_name
		open_training_button.disabled = false
		open_training_button.tooltip_text = "Invest leader XP in doctrine schools (requires unlocked doctrine keys)."

	if current_data.doctrine_training_entries.is_empty():
		var empty := Label.new()
		empty.text = "No training path definitions loaded."
		RetrowaveTheme.style_body_label(empty)
		doctrine_list.add_child(empty)
		return

	for entry in current_data.doctrine_training_entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		doctrine_list.add_child(_create_doctrine_row(entry as Dictionary))


func _create_doctrine_row(entry: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	RetrowaveTheme.style_detail_panel_flat(panel)
	var unlocked := bool(entry.get("doctrine_unlocked", false))
	if unlocked:
		panel.modulate = Color(0.85, 1.0, 0.92)
	else:
		panel.modulate = Color(0.6, 0.6, 0.68)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)

	var title := Label.new()
	title.text = str(entry.get("name", ""))
	RetrowaveTheme.style_body_label(title)
	box.add_child(title)

	var req := str(entry.get("doctrine_requirement", ""))
	var status := Label.new()
	if unlocked:
		status.text = "Doctrine unlocked — leaders may invest XP (max level %d)" % int(
			entry.get("max_level", 3),
		)
		status.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
	else:
		var tech_name := str(entry.get("unlock_tech_name", ""))
		if tech_name.is_empty():
			status.text = "Requires research: %s" % req
		else:
			status.text = "Requires: %s" % tech_name
		status.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
	RetrowaveTheme.style_body_label(status)
	box.add_child(status)

	var desc := Label.new()
	desc.text = str(entry.get("description", ""))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(desc)
	desc.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	box.add_child(desc)

	return panel


func _create_research_row(entry: Dictionary) -> PanelContainer:
	var tech_id := str(entry.get("tech_id", ""))
	var panel := PanelContainer.new()
	# Flat highlight only — no red ornamented corners on tech rows.
	RetrowaveTheme.style_detail_panel_flat(panel)
	panel.set_meta("eoa_tech_id", tech_id)
	panel.set_meta("eoa_tech_status", str(entry.get("status", "locked")))
	panel.gui_input.connect(_on_row_gui_input.bind(tech_id, panel))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.clip_contents = true

	var status := str(entry.get("status", "locked"))
	var selected := tech_id == _selected_tech_id
	if selected:
		panel.modulate = Color(1.0, 0.95, 0.75)
	elif status == "available":
		panel.modulate = Color(0.85, 1.0, 0.9)
	elif status == "in_progress":
		panel.modulate = Color(0.75, 0.9, 1.0)
	elif status == "completed":
		panel.modulate = Color(0.7, 0.85, 0.7)
	elif status == "compromised":
		panel.modulate = Color(1.0, 0.6, 0.6)
	else:
		panel.modulate = Color(0.65, 0.65, 0.7)

	# Keep locked / row text ~4px inside the highlighted area.
	var inset := MarginContainer.new()
	inset.add_theme_constant_override("margin_left", 4)
	inset.add_theme_constant_override("margin_right", 4)
	inset.add_theme_constant_override("margin_top", 0)
	inset.add_theme_constant_override("margin_bottom", 0)
	inset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	inset.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(inset)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inset.add_child(box)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(header)
	var domain_id := str(entry.get("domain", ""))
	var dtex := _tech_domain_icon(domain_id)
	if dtex != null:
		var tr := TextureRect.new()
		tr.texture = dtex
		tr.custom_minimum_size = Vector2(28, 28)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		header.add_child(tr)

	# Headline: tech name (status as subtitle).
	var title := Label.new()
	var status_icon := ""
	match status:
		"available":
			status_icon = "◆ "
		"in_progress":
			status_icon = "⏳ "
		"completed":
			status_icon = "✓ "
		"compromised":
			status_icon = "⚠ "
		"locked":
			status_icon = "[LOCK] "
	if domain_id == "support":
		status_icon = "[RAD] " + status_icon
	title.text = "%s%s" % [status_icon, entry.get("name", "")]
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	RetrowaveTheme.style_detail_label(title)
	header.add_child(title)

	# Major benefit line — always visible under the name.
	var effect := Label.new()
	var effect_txt := str(entry.get("short_effect", "")).strip_edges()
	if effect_txt.is_empty():
		effect_txt = "%s · %d days" % [
			status.replace("_", " ").capitalize(),
			int(entry.get("cost_days", 0)),
		]
	else:
		effect_txt = "%s — %s" % [status.replace("_", " ").capitalize(), effect_txt]
	effect.text = effect_txt
	effect.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	effect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	effect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	RetrowaveTheme.style_body_label(effect)
	effect.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	box.add_child(effect)

	if status == "in_progress":
		var bar := ProgressBar.new()
		bar.min_value = 0.0
		bar.max_value = 1.0
		bar.value = float(entry.get("progress_pct", 0.0))
		bar.show_percentage = true
		bar.custom_minimum_size = Vector2(0, 14)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		RetrowaveTheme.style_progress_bar(bar)
		box.add_child(bar)
		panel.set_meta("eoa_progress_bar", bar)

	var meta := Label.new()
	var meta_text := "%s · Tier %d · %s" % [
		_format_tech_label(str(entry.get("epoch", ""))),
		int(entry.get("tier", 0)),
		_format_tech_label(str(entry.get("domain", ""))),
	]
	if status == "in_progress":
		var pct := int(round(float(entry.get("progress_pct", 0.0)) * 100.0))
		var eta := float(entry.get("eta_days", 0.0))
		if eta > 0.0:
			meta_text += " · %d%% · ~%.0fd ETA" % [pct, eta]
	meta.text = meta_text
	meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	meta.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	meta.mouse_filter = Control.MOUSE_FILTER_IGNORE
	RetrowaveTheme.style_body_label(meta)
	meta.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	box.add_child(meta)
	if status == "in_progress":
		panel.set_meta("eoa_progress_meta", meta)
		panel.set_meta("eoa_progress_meta_base", "%s · Tier %d · %s" % [
			_format_tech_label(str(entry.get("epoch", ""))),
			int(entry.get("tier", 0)),
			_format_tech_label(str(entry.get("domain", ""))),
		])
	if status == "locked":
		var prereq_bits: PackedStringArray = []
		var lines_v: Variant = entry.get("prerequisite_lines", [])
		if lines_v is PackedStringArray:
			prereq_bits = lines_v as PackedStringArray
		elif lines_v is Array:
			for raw in lines_v as Array:
				prereq_bits.append(str(raw))
		if prereq_bits.is_empty():
			var raw_ids: Array = entry.get("prerequisites", []) as Array
			for pid in raw_ids:
				prereq_bits.append(str(pid).replace("_", " ").capitalize())
		if not prereq_bits.is_empty():
			var req := Label.new()
			req.text = "Requires: %s" % ", ".join(prereq_bits)
			req.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			req.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			req.mouse_filter = Control.MOUSE_FILTER_IGNORE
			RetrowaveTheme.style_body_label(req)
			req.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
			box.add_child(req)
		else:
			var req := Label.new()
			req.text = "Locked — check era, prior research, and doctrine requirements in the inspector."
			req.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			req.mouse_filter = Control.MOUSE_FILTER_IGNORE
			RetrowaveTheme.style_body_label(req)
			req.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
			box.add_child(req)

	return panel


func _on_row_gui_input(event: InputEvent, tech_id: String, panel: PanelContainer) -> void:
	if not is_instance_valid(self) or not is_instance_valid(panel):
		return
	if event is InputEventMouseMotion:
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			panel.accept_event()
			_queue_row_select(tech_id)


func _queue_row_select(tech_id: String) -> void:
	_pending_select_tech_id = tech_id
	if _select_refresh_queued:
		return
	_select_refresh_queued = true
	call_deferred("_flush_deferred_row_select")


func _flush_deferred_row_select() -> void:
	_select_refresh_queued = false
	if not is_instance_valid(self) or not is_inside_tree():
		return
	if not _pending_select_tech_id.is_empty():
		_selected_tech_id = _pending_select_tech_id
		_pending_select_tech_id = ""
	if current_data != null:
		current_data.selected_tech_id = _selected_tech_id
		if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_method("get_tech_inspector"):
			current_data.inspector = TechnologyManager.get_tech_inspector(country_tag, _selected_tech_id)
	_apply_row_selection_modulates()
	_update_inspector()


static func _format_tech_label(raw: String) -> String:
	var s := raw.strip_edges()
	if s.is_empty():
		return ""
	# If this looks like a known tech node id, resolve its display name first.
	if typeof(TechnologyManager) != TYPE_NIL:
		var nodes_v: Variant = TechnologyManager.get("technologies")
		if nodes_v is Dictionary and (nodes_v as Dictionary).has(s):
			var node_v: Variant = (nodes_v as Dictionary)[s]
			if node_v is Dictionary:
				var dn := str((node_v as Dictionary).get("name", "")).strip_edges()
				if not dn.is_empty():
					return dn
			elif node_v != null and "name" in node_v:
				var dn2 := str(node_v.get("name")).strip_edges()
				if not dn2.is_empty():
					return dn2
	# Format compound separator lines like "air_equipment · pre_war"
	if s.contains(" · "):
		var segs := s.split(" · ")
		var out_segs: PackedStringArray = []
		for seg in segs:
			out_segs.append(_format_tech_label(str(seg)))
		return " · ".join(out_segs)
	# Format comma-separated ids ("usa_fighter_1918, ger_fighter_1918")
	if s.contains(","):
		var parts: PackedStringArray = []
		for chunk in s.split(",", false):
			parts.append(_format_tech_label(str(chunk).strip_edges()))
		return ", ".join(parts)
	# Format colon-prefixed lines like "Unlocks design: usa_fighter_1918"
	var colon_idx := s.find(":")
	if colon_idx > 0 and colon_idx < s.length() - 1:
		var lhs := s.substr(0, colon_idx).strip_edges()
		var rhs := s.substr(colon_idx + 1).strip_edges()
		if rhs.contains("_"):
			return "%s: %s" % [lhs, _format_tech_label(rhs)]
	if not s.contains("_"):
		return s
	var acronyms := {"usa": "USA", "uk": "UK", "eng": "ENG", "ger": "GER", "ita": "ITA", "jap": "JAP", "sov": "SOV", "fra": "FRA", "aa": "AA", "at": "AT", "cas": "CAS", "hq": "HQ", "ic": "IC", "rp": "RP", "oob": "OOB", "ww1": "WW1", "ww2": "WW2"}
	var tokens := s.split("_", false)
	var words: PackedStringArray = []
	var trailing_year := ""
	if tokens.size() >= 2 and tokens[tokens.size() - 1].is_valid_int() and tokens[tokens.size() - 1].length() == 4:
		trailing_year = tokens[tokens.size() - 1]
		tokens = tokens.slice(0, tokens.size() - 1)
	for tok in tokens:
		var low := str(tok).to_lower()
		if acronyms.has(low):
			words.append(str(acronyms[low]))
		elif low == "pre" and tokens.size() == 2 and str(tokens[1]).to_lower() == "war":
			return "Pre-War"
		else:
			words.append(low.capitalize())
	var joined := " ".join(words)
	if not trailing_year.is_empty():
		return "%s (%s)" % [joined, trailing_year]
	return joined


func _relayout_inspector_wrap() -> void:
	if inspector_body_scroll == null or inspector_body == null:
		return
	var w := inspector_body_scroll.size.x
	if w < 40.0 and inspector_panel != null:
		w = maxf(inspector_panel.size.x - 40.0, 160.0)
	if w < 40.0:
		w = 220.0
	inspector_body.custom_minimum_size = Vector2(w - 8.0, 0)
	if inspector_title != null:
		inspector_title.custom_minimum_size = Vector2(w - 8.0, 0)
	if inspector_benefit != null:
		inspector_benefit.custom_minimum_size = Vector2(w - 8.0, 0)


func _update_inspector() -> void:
	var info: Dictionary = current_data.inspector
	if info.is_empty():
		inspector_title.text = "Select a technology"
		if inspector_benefit != null:
			inspector_benefit.text = ""
		inspector_body.text = ""
		research_button.disabled = true
		cancel_button.disabled = true
		return

	var domain_id := str(info.get("domain", "")).to_lower()
	var title_prefix := ""
	if domain_id == "support":
		title_prefix = "[RAD] "
	# Headline: name + status (always visible above scroll).
	inspector_title.text = "%s%s" % [title_prefix, str(info.get("name", ""))]
	# Major benefit line (always visible under headline).
	var benefit := str(info.get("short_effect", "")).strip_edges()
	if benefit.is_empty():
		benefit = "%s · %s · %d days" % [
			str(info.get("domain", "")).capitalize(),
			str(info.get("status", "")).replace("_", " ").capitalize(),
			int(info.get("cost_days", 0)),
		]
	else:
		benefit = "[%s] %s" % [
			str(info.get("status", "")).replace("_", " ").capitalize(),
			benefit,
		]
	if inspector_benefit != null:
		inspector_benefit.text = benefit

	var lines: PackedStringArray = []
	lines.append("Domain: %s · %s" % [_format_tech_label(str(info.get("domain", ""))), _format_tech_label(str(info.get("epoch", "")))])
	lines.append("Era: %s · Cost: %d days" % [info.get("era_range", ""), int(info.get("cost_days", 0))])
	var status := str(info.get("status", ""))
	if status == "in_progress":
		var pct := int(round(float(info.get("progress_pct", 0.0)) * 100.0))
		var done := float(info.get("progress_days", 0.0))
		var total := float(info.get("total_days", info.get("cost_days", 1)))
		var left := float(info.get("days_remaining", 0.0))
		var eta := float(info.get("eta_days", left))
		var rp := float(info.get("daily_rp", 1.0))
		var bar_filled := int(round(float(info.get("progress_pct", 0.0)) * 8.0))
		var bar := ""
		for i in range(8):
			bar += "█" if i < bar_filled else "░"
		lines.append("Progress: %s  %d%%" % [bar, pct])
		lines.append(
			"%.0f / %.0f days done · ~%.0f days remaining at %.1f RP/day"
			% [done, total, eta, rp]
		)
	elif status == "completed":
		lines.append("Completed — bonuses active.")
		if domain_id == "support":
			var route_fx := MapTechnologyContext.build_support_supply_effect_bbcode(country_tag)
			if not route_fx.is_empty():
				lines.append(_strip_bbcode_tags(route_fx))
	elif status == "compromised":
		lines.append("Compromised — research halted until counter-intel clears the breach.")
	if str(info.get("node_kind", "")) == "doctrine":
		lines.append("Doctrine node — unlocks leader training eligibility.")
	if domain_id == "support":
		lines.append("Support tree — radio, planning speed, and recon feed Supply and Combat.")
		var support := MapTechnologyContext.build_support_radio_glance_bbcode(country_tag)
		if not support.is_empty():
			lines.append(_strip_bbcode_tags(support))
	if str(info.get("flavor", "")) != "":
		lines.append(str(info.get("flavor", "")))

	var prereqs: Array = info.get("prerequisite_lines", []) as Array
	if not prereqs.is_empty():
		var fmt_prereqs: PackedStringArray = []
		for pr in prereqs:
			fmt_prereqs.append(_format_tech_label(str(pr)))
		lines.append("Prerequisites: " + ", ".join(fmt_prereqs))

	var unlocks: Array = info.get("unlock_lines", []) as Array
	if not unlocks.is_empty():
		lines.append("Unlocks:")
		for line in unlocks:
			lines.append("  • " + _format_tech_label(str(line)))

	var agent_lines: Array = info.get("agent_lines", []) as Array
	if not agent_lines.is_empty():
		lines.append("Agents / espionage:")
		for line in agent_lines:
			lines.append("  • " + str(line))

	if _domain_filter_id == "doctrine":
		lines.append("")
		lines.append("After research: open Leader Training Paths to spend XP on schools.")

	inspector_body.text = "\n".join(lines)
	if inspector_body_scroll != null:
		inspector_body_scroll.scroll_vertical = 0
	call_deferred("_relayout_inspector_wrap")

	research_button.disabled = status == "compromised" or not bool(info.get("can_start", false))
	cancel_button.disabled = not bool(info.get("can_cancel", false))
	if status == "compromised":
		research_button.tooltip_text = "Research halted — security breach. Wait for counter-intel or year expiry."
	else:
		research_button.tooltip_text = "Assign a free research slot to this technology."