# scripts/ui/LeaderAssignmentScreen.gd
class_name LeaderAssignmentScreen
extends DraggablePanel

const _CloseReleaseSwallow := preload("res://scripts/ui/CloseReleaseSwallow.gd")

@export var country_tag: String = "GER"

@onready var title_label: Label = $TitleBar/TitleLabel
@onready var close_button: Button = $CloseButton

@onready var total_leaders_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/TotalLeadersLabel
)
@onready var available_leaders_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/AvailableLeadersLabel
)
@onready var injured_leaders_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/InjuredLeadersLabel
)
@onready var captured_leaders_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/CapturedLeadersLabel
)

@onready var national_positions_container: HBoxContainer = (
	$MarginContainer/VBoxContainer/NationalPositionsSection/PositionsContainer
)
@onready var available_header_row: HBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/AvailableHeaderRow
)
@onready var available_leaders_list: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/AvailableLeadersList/AvailableLeadersContent
)
@onready var formations_content: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/FormationsWithoutLeader/FormationsList/FormationsContent
)
@onready var detail_panel: PanelContainer = $MarginContainer/VBoxContainer/MainArea/DetailPanel
@onready var detail_label: Label = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/DetailLabel
)

var current_data: LeaderScreenData
var _detail_traits_box: VBoxContainer
var _selected_leader_id: String = ""
var _selected_position_key: String = ""
var _inline_assign_button: Button
var _pending_replacements_button: Button
var _national_spirits_button: Button
var _fitting_viewport: bool = false

const NATIONAL_POSITIONS: Array[Dictionary] = [
	{"key": LeaderManager.POSITION_CHIEF_OF_ARMY, "label": "Chief of Army"},
	{"key": LeaderManager.POSITION_CHIEF_OF_NAVY, "label": "Chief of Navy"},
	{"key": LeaderManager.POSITION_CHIEF_OF_AIR_FORCE, "label": "Chief of Air Force"},
	{"key": LeaderManager.POSITION_CHIEF_OF_SPACE_FORCE, "label": "Chief of Space Force"},
]

const HEADER_SPECS: Array[Dictionary] = [
	{"text": "", "width": 28},  # portrait icon col
	{"text": "Name", "width": 150},
	{"text": "Status", "width": 64},
	{"text": "Type", "width": 110},
	{"text": "Skills", "width": 110},
	{"text": "Traits", "width": 140},
	{"text": "XP", "width": 56},
	{"text": "Assign", "width": 72},
	{"text": "Details", "width": 64},
]
const NO_NAVAL_FLEETS_HINT := "No unassigned fleets/naval formations"
const ROW_HEIGHT := 32
const PANEL_DESIGN_SIZE := Vector2(1224, 680)
const PANEL_ORIGIN := Vector2(40, 56)
const VIEWPORT_MARGIN := 16.0
const TOP_BAR_CLEARANCE := 56.0
const NOTICE_RESERVE := 24.0


func _ready() -> void:
	add_to_group("leader_screen")
	drag_handle = $TitleBar
	super._ready()
	set_meta("eoa_open_seq", Time.get_ticks_msec())
	mouse_filter = Control.MOUSE_FILTER_STOP
	set_process_input(true)
	min_panel_size = Vector2(800, 480)
	custom_minimum_size = min_panel_size
	_apply_content_margins()
	_setup_detail_panel()
	_apply_screen_theme()
	_setup_headers()
	_wire_close_button()
	_fit_to_viewport()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	_setup_pending_replacements_badge()
	_setup_national_spirits_button()
	_connect_leader_replacement_signals()
	refresh_screen()
	call_deferred("_fit_to_viewport")


func _wire_close_button() -> void:
	if close_button == null:
		return
	close_button.mouse_filter = Control.MOUSE_FILTER_STOP
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	if not close_button.pressed.is_connected(_on_close_pressed):
		close_button.pressed.connect(_on_close_pressed)


func _on_viewport_size_changed() -> void:
	if user_placed:
		return
	_fit_to_viewport()


func _notification(what: int) -> void:
	super._notification(what)
	if user_placed or _resizing:
		return
	if what == NOTIFICATION_WM_SIZE_CHANGED or what == NOTIFICATION_RESIZED:
		_fit_to_viewport()
	if what == NOTIFICATION_VISIBILITY_CHANGED and visible:
		_fit_to_viewport()


func _fit_to_viewport() -> void:
	if user_placed:
		return
	if _fitting_viewport:
		return
	var vp := get_viewport()
	if vp == null:
		return
	_fitting_viewport = true
	var avail: Vector2 = vp.get_visible_rect().size
	if avail.x < 8.0 or avail.y < 8.0:
		_fitting_viewport = false
		return
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_END
	var max_w: float = maxf(avail.x - VIEWPORT_MARGIN * 2.0 - 24.0, min_panel_size.x)
	var max_h: float = maxf(avail.y - TOP_BAR_CLEARANCE - NOTICE_RESERVE, min_panel_size.y)
	var w: float = minf(PANEL_DESIGN_SIZE.x, max_w)
	var h: float = minf(PANEL_DESIGN_SIZE.y, max_h)
	var left_x: float = maxf(VIEWPORT_MARGIN, (avail.x - w) * 0.5)
	if left_x + w > avail.x - VIEWPORT_MARGIN:
		left_x = maxf(8.0, avail.x - w - VIEWPORT_MARGIN)
		w = minf(w, avail.x - left_x - VIEWPORT_MARGIN)
	var top_y: float = maxf(TOP_BAR_CLEARANCE, (avail.y - h) * 0.5)
	if top_y + h > avail.y - NOTICE_RESERVE:
		top_y = maxf(TOP_BAR_CLEARANCE, avail.y - h - NOTICE_RESERVE)
		h = minf(h, avail.y - top_y - 8.0)
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	custom_minimum_size = min_panel_size
	size = Vector2(w, h)
	global_position = Vector2(left_x, top_y)
	clip_contents = true
	if close_button != null:
		close_button.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		close_button.offset_left = -88.0
		close_button.offset_top = 6.0
		close_button.offset_right = -8.0
		close_button.offset_bottom = 34.0
		close_button.z_index = 8
	_pin_inner_full_rect()
	var title_bar := get_node_or_null("TitleBar") as Control
	if title_bar != null:
		_pass_title_bar_chrome(title_bar)
	_fitting_viewport = false
	_layout_leader_columns()
	_clamp_panel_inside_viewport()


func _constrain_detail_wrap_width() -> void:
	var scroll := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll"
	) as ScrollContainer
	if scroll != null:
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		scroll.clip_contents = true
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var vbox := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox"
	) as Control
	if vbox != null:
		vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		vbox.custom_minimum_size.x = 0.0
		vbox.clip_contents = true
	if detail_label != null:
		_fit_wrap_label(detail_label)
	if _inline_assign_button != null and is_instance_valid(_inline_assign_button):
		_inline_assign_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_inline_assign_button.custom_minimum_size.x = 0.0
	if _detail_traits_box != null:
		_detail_traits_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_detail_traits_box.custom_minimum_size.x = 0.0
		_walk_fit_wrap(_detail_traits_box)
	if detail_panel != null:
		detail_panel.clip_contents = true
		detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _walk_fit_wrap(n: Node) -> void:
	if n == null:
		return
	if n is Label:
		_fit_wrap_label(n as Label)
	elif n is Button:
		var b := n as Button
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if b.custom_minimum_size.x > 0.0:
			b.custom_minimum_size.x = 0.0
	elif n is Control:
		var c := n as Control
		c.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		c.clip_contents = true
	for child in n.get_children():
		_walk_fit_wrap(child)


func _clamp_panel_inside_viewport() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var vis := vp.get_visible_rect()
	if vis.size.x < 8.0 or vis.size.y < 8.0:
		return
	clip_contents = true
	var r := get_global_rect()
	var max_w: float = maxf(min_panel_size.x, vis.end.x - 8.0 - r.position.x)
	var max_h: float = maxf(min_panel_size.y, vis.end.y - 8.0 - r.position.y)
	var next := size
	if next.x > max_w:
		next.x = max_w
	if next.y > max_h:
		next.y = max_h
	if next != size:
		size = next
	if global_position.x + size.x > vis.end.x - 8.0:
		global_position.x = maxf(vis.position.x + 8.0, vis.end.x - 8.0 - size.x)
	if global_position.x < vis.position.x + 8.0:
		global_position.x = vis.position.x + 8.0


func _fit_wrap_label(lab: Label) -> void:
	if lab == null:
		return
	lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.clip_text = false
	## 1px min-x is the Godot autowrap trick: wrap to the parent allocation
	## instead of reporting the unwrapped string as combined_minimum_size.
	lab.custom_minimum_size.x = 1.0


func _pin_inner_full_rect() -> void:
	## Inner root fills the panel with padding only — never a negative left
	## offset or grow-both overflow that clips the first/last letters.
	var margin := get_node_or_null("MarginContainer") as MarginContainer
	if margin != null:
		## CanvasLayer-hosted Controls with FULL_RECT children can stretch to
		## the viewport (play: detail rect escaped the 1224×680 modal). Pin
		## top-left + explicit size so inner chrome stays inside `size`.
		margin.set_anchors_preset(Control.PRESET_TOP_LEFT, false)
		margin.grow_horizontal = Control.GROW_DIRECTION_END
		margin.grow_vertical = Control.GROW_DIRECTION_END
		margin.position = Vector2(0.0, 40.0)
		margin.size = Vector2(size.x, maxf(size.y - 40.0, 1.0))
		margin.custom_minimum_size = Vector2.ZERO
		margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		margin.clip_contents = true
	var bg := get_node_or_null("Background") as Control
	if bg != null:
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		bg.offset_left = 0.0
		bg.offset_top = 0.0
		bg.offset_right = 0.0
		bg.offset_bottom = 0.0
	var title_bar := get_node_or_null("TitleBar") as Control
	if title_bar != null:
		title_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
		title_bar.offset_left = 12.0
		title_bar.offset_top = 0.0
		title_bar.offset_right = -96.0
		title_bar.offset_bottom = 40.0
		title_bar.grow_horizontal = Control.GROW_DIRECTION_END
	var root_vbox := get_node_or_null("MarginContainer/VBoxContainer") as Control
	if root_vbox != null:
		root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL


func close_screen() -> void:
	if is_queued_for_deletion():
		return
	_CloseReleaseSwallow.arm_from(self)
	var vp := get_viewport()
	if vp != null:
		MapViewInput.release_gui_focus(vp)
	queue_free()


func _input(event: InputEvent) -> void:
	super._input(event)
	_close_from_cancel(event)


func _unhandled_input(event: InputEvent) -> void:
	_close_from_cancel(event)


func _close_from_cancel(event: InputEvent) -> void:
	if not _is_lead_cancel(event):
		return
	if is_queued_for_deletion() or _lead_escape_yields():
		return
	# Hidden-but-alive still receives `_input`. Do not close or mark handled.
	if not is_visible_in_tree():
		var vp_hidden := get_viewport()
		if vp_hidden != null:
			vp_hidden.gui_release_focus()
		return
	close_screen()
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _is_lead_cancel(event: InputEvent) -> bool:
	if event == null or not event.is_pressed() or event.is_echo():
		return false
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE or key.key_label == KEY_ESCAPE:
			return true
	return event.is_action_pressed("ui_cancel")


func _lead_escape_yields() -> bool:
	if _visible_diplomacy_window() != null:
		return true
	return not _is_frontmost_draggable()


func _visible_diplomacy_window() -> Window:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var n := tree.root.find_child("DiplomacyView", true, false)
	if n is Window and is_instance_valid(n) and not n.is_queued_for_deletion() and (n as Window).visible:
		return n as Window
	return null


func _apply_content_margins() -> void:
	var margin := get_node_or_null("MarginContainer") as MarginContainer
	if margin == null:
		return
	margin.add_theme_constant_override("margin_left", 16)
	margin.add_theme_constant_override("margin_right", 16)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 14)
	margin.clip_contents = true
	# Nudge Chief of Army/Navy/Air/Space + Officer Training block up ~1px.
	var root_vbox := get_node_or_null("MarginContainer/VBoxContainer") as VBoxContainer
	if root_vbox != null:
		root_vbox.add_theme_constant_override("separation", 8)
		root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nat_section := get_node_or_null(
		"MarginContainer/VBoxContainer/NationalPositionsSection"
	) as VBoxContainer
	if nat_section != null:
		nat_section.add_theme_constant_override("separation", 6)
		nat_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		nat_section.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_pin_inner_full_rect()
	_layout_leader_columns()


func _layout_leader_columns() -> void:
	var title_bar := get_node_or_null("TitleBar") as Control
	if title_bar != null:
		title_bar.offset_left = 0.0
		title_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if title_label != null:
		title_label.clip_text = false
		title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if total_leaders_label != null:
		total_leaders_label.clip_text = true
		total_leaders_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if available_leaders_label != null:
		available_leaders_label.clip_text = true
		available_leaders_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if injured_leaders_label != null:
		injured_leaders_label.clip_text = true
	if captured_leaders_label != null:
		captured_leaders_label.clip_text = true
	var summary := get_node_or_null("MarginContainer/VBoxContainer/TopSummaryBar") as Control
	if summary != null:
		summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		summary.clip_contents = true
	var main_area := get_node_or_null("MarginContainer/VBoxContainer/MainArea") as Control
	if main_area != null:
		main_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		main_area.size_flags_vertical = Control.SIZE_EXPAND_FILL
		main_area.clip_contents = true
	var lists := get_node_or_null("MarginContainer/VBoxContainer/MainArea/ListsColumn") as Control
	if lists != null:
		lists.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lists.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lists.size_flags_stretch_ratio = 1.8
		lists.clip_contents = true
	var leaders_col := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn"
	) as Control
	if leaders_col != null:
		leaders_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
		leaders_col.size_flags_stretch_ratio = 4.0
		leaders_col.clip_contents = true
	var leaders_scroll := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/AvailableLeadersList"
	) as ScrollContainer
	if leaders_scroll != null:
		PanelScroll.harden(leaders_scroll, 240.0)
		leaders_scroll.custom_minimum_size = Vector2(0, 240)
		leaders_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		leaders_scroll.size_flags_stretch_ratio = 4.0
		leaders_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		leaders_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var formations_col := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/FormationsWithoutLeader"
	) as Control
	if formations_col != null:
		formations_col.size_flags_vertical = Control.SIZE_SHRINK_END
		formations_col.size_flags_stretch_ratio = 0.0
	var formations_scroll := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/FormationsWithoutLeader/FormationsList"
	) as ScrollContainer
	if formations_scroll != null:
		PanelScroll.harden(formations_scroll, 36.0)
		formations_scroll.custom_minimum_size = Vector2(0, 36)
		## harden() sets EXPAND_FILL; that stole the leftover list height so
		## only ~6 of 8 ITA rows showed with an empty gap under Formations.
		formations_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		formations_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		formations_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if formations_col != null:
		formations_col.size_flags_vertical = Control.SIZE_SHRINK_END
		formations_col.size_flags_stretch_ratio = 0.0
	var detail_scroll := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll"
	) as ScrollContainer
	if detail_scroll != null:
		PanelScroll.harden(detail_scroll, 80.0)
	var formations_title := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/FormationsWithoutLeader/FormationsTitle"
	) as Label
	if formations_title != null:
		formations_title.clip_text = false
		formations_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var leaders_title := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/AvailableLeadersTitle"
	) as Label
	if leaders_title != null:
		leaders_title.clip_text = false
		leaders_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nat_title := get_node_or_null(
		"MarginContainer/VBoxContainer/NationalPositionsSection/SectionTitle"
	) as Label
	if nat_title != null:
		nat_title.clip_text = false
		nat_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if national_positions_container != null:
		national_positions_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		national_positions_container.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		national_positions_container.custom_minimum_size.y = 0.0
		national_positions_container.clip_contents = true
	if detail_panel != null:
		detail_panel.custom_minimum_size = Vector2(280, 200)
		detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
		detail_panel.size_flags_stretch_ratio = 1.35
		detail_panel.clip_contents = true
	var detail_vbox := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox"
	) as Control
	if detail_vbox != null:
		detail_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_vbox.clip_contents = true
	if _detail_traits_box != null:
		_detail_traits_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if detail_label != null:
		detail_label.clip_text = false
		detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		detail_label.custom_minimum_size.x = 1.0
	_constrain_detail_wrap_width()
	_fill_leader_list_height()
	_clamp_panel_inside_viewport()
	call_deferred("_fill_leader_list_height")


func _fill_leader_list_height() -> void:
	## VBox leftover was landing below Formations instead of in the list
	## scroll, so only ~5 of 8 ITA rows were fully visible. Size the column
	## from MainArea, then the scroll from the remaining pixels.
	var main_area := get_node_or_null("MarginContainer/VBoxContainer/MainArea") as Control
	var lists := get_node_or_null("MarginContainer/VBoxContainer/MainArea/ListsColumn") as Control
	var col := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn"
	) as Control
	var scroll := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/AvailableLeadersList"
	) as ScrollContainer
	if col == null or scroll == null:
		return
	var host_h := 0.0
	if main_area != null:
		host_h = main_area.size.y
	if lists != null:
		host_h = maxf(host_h, lists.size.y)
	if host_h >= 8.0:
		col.size_flags_vertical = Control.SIZE_EXPAND_FILL
		col.custom_minimum_size.y = host_h
		col.size.y = host_h
	if col.size.y < 8.0:
		return
	var used := 0.0
	var sep := 6.0
	var parent_vbox := col as VBoxContainer
	if parent_vbox != null:
		sep = float(parent_vbox.get_theme_constant("separation"))
	var other_n := 0
	for child in col.get_children():
		if child == scroll or not (child is Control):
			continue
		var c := child as Control
		if not c.visible:
			continue
		used += c.size.y
		other_n += 1
	if other_n > 0:
		used += sep * float(other_n)
	var avail: float = col.size.y - used
	var next_h: float = maxf(180.0, avail)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size.y = next_h
	if col is VBoxContainer:
		(col as VBoxContainer).queue_sort()
	if lists != null and lists is VBoxContainer:
		(lists as VBoxContainer).queue_sort()


func _on_close_pressed() -> void:
	close_screen()


func _apply_screen_theme() -> void:
	RetrowaveTheme.style_production_screen(self)
	RetrowaveTheme.style_title(title_label, RetrowaveTheme.CYAN)
	RetrowaveTheme.style_secondary_button(close_button)
	_apply_screen_title()
	RetrowaveTheme.style_summary_metric(total_leaders_label)
	RetrowaveTheme.style_summary_metric(available_leaders_label, RetrowaveTheme.SUCCESS)
	RetrowaveTheme.style_summary_metric(injured_leaders_label, RetrowaveTheme.WARNING)
	RetrowaveTheme.style_summary_metric(captured_leaders_label, RetrowaveTheme.MAGENTA)
	RetrowaveTheme.style_title($MarginContainer/VBoxContainer/NationalPositionsSection/SectionTitle)
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/AvailableLeadersTitle,
	)
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/FormationsWithoutLeader/FormationsTitle,
	)
	# Flat detail chrome; expand content margins ~2px so text fits cleanly inside the blue outline.
	RetrowaveTheme.style_detail_panel_flat(detail_panel)
	if detail_panel != null:
		detail_panel.custom_minimum_size = Vector2(280, 200)
		detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var flat := StyleBoxFlat.new()
		flat.bg_color = RetrowaveTheme.BG_PANEL
		var border := RetrowaveTheme.CYAN
		border.a = 0.55
		flat.border_color = border
		flat.set_border_width_all(1)
		flat.set_corner_radius_all(4)
		flat.content_margin_left = 12
		flat.content_margin_right = 12
		flat.content_margin_top = 12
		flat.content_margin_bottom = 12
		detail_panel.add_theme_stylebox_override("panel", flat)
	var detail_margin := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin"
	) as MarginContainer
	if detail_margin != null:
		detail_margin.add_theme_constant_override("margin_left", 12)
		detail_margin.add_theme_constant_override("margin_right", 12)
		detail_margin.add_theme_constant_override("margin_top", 12)
		detail_margin.add_theme_constant_override("margin_bottom", 12)
	RetrowaveTheme.style_detail_label(detail_label)
	if detail_label != null:
		detail_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		detail_label.clip_text = false
		detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL


func _setup_detail_panel() -> void:
	_detail_traits_box = (
		detail_panel.get_node_or_null("DetailMargin/DetailScroll/DetailVBox/DetailTraitsVBox")
		as VBoxContainer
	)
	if _detail_traits_box == null:
		push_warning("LeaderAssignmentScreen: DetailTraitsVBox missing from scene")


func _setup_headers() -> void:
	if available_header_row == null:
		available_header_row = get_node_or_null(
			"MarginContainer/VBoxContainer/MainArea/ListsColumn/AvailableLeadersColumn/AvailableHeaderRow"
		) as HBoxContainer
	if available_header_row == null:
		push_warning("LeaderAssignmentScreen: AvailableHeaderRow not found")
		return

	for child in available_header_row.get_children():
		child.queue_free()

	for spec in HEADER_SPECS:
		var label := Label.new()
		label.text = str(spec.get("text", ""))
		label.clip_text = true
		var width := int(spec.get("width", 100))
		if width > 0:
			label.custom_minimum_size = Vector2(width, 0)
		if bool(spec.get("expand", false)) or width <= 0:
			label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		RetrowaveTheme.style_column_header(label)
		available_header_row.add_child(label)
		if str(spec.get("text", "")) == "XP":
			var header_spacer := Control.new()
			header_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			available_header_row.add_child(header_spacer)


func refresh_screen() -> void:
	current_data = LeaderManager.get_leader_screen_data(country_tag, false)
	_update_summary_bar()
	_update_pending_replacements_badge()
	_populate_national_positions()
	_populate_available_leaders()
	_populate_unassigned_formations()
	_layout_leader_columns()


func _setup_national_spirits_button() -> void:
	var summary_bar := total_leaders_label.get_parent() as HBoxContainer
	if summary_bar == null:
		return

	_national_spirits_button = Button.new()
	_national_spirits_button.text = "National Spirits"
	_national_spirits_button.clip_text = false
	_national_spirits_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_national_spirits_button.custom_minimum_size = Vector2(132, 0)
	_national_spirits_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_national_spirits_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_national_spirits_button.tooltip_text = "View national spirits and temporary modifiers."
	RetrowaveTheme.style_secondary_button(_national_spirits_button)
	_national_spirits_button.pressed.connect(_on_national_spirits_pressed)
	summary_bar.add_child(_national_spirits_button)


func _on_national_spirits_pressed() -> void:
	var host: Node = get_parent() if get_parent() != null else get_tree().root
	var existing := host.get_node_or_null("NationalSpiritsScreen")
	if existing == null:
		existing = get_tree().root.get_node_or_null("NationalSpiritsScreen")
	if existing != null:
		existing.queue_free()
		return

	var packed: PackedScene = load("res://scenes/ui/NationalSpiritsScreen.tscn")
	if packed == null:
		return
	var screen: NationalSpiritsScreen = packed.instantiate() as NationalSpiritsScreen
	if screen == null:
		return
	screen.country_tag = country_tag
	screen.name = "NationalSpiritsScreen"
	host.add_child(screen)
	screen.bring_to_front()
	screen.z_index = maxi(screen.z_index, z_index + 5)


func _setup_pending_replacements_badge() -> void:
	var summary_bar := total_leaders_label.get_parent() as HBoxContainer
	if summary_bar == null:
		return

	_pending_replacements_button = Button.new()
	_pending_replacements_button.visible = false
	_pending_replacements_button.text = "Replacements (0)"
	_pending_replacements_button.tooltip_text = (
		"Command vacancies awaiting your decision. Click to resolve the next one."
	)
	RetrowaveTheme.style_primary_button(_pending_replacements_button)
	_pending_replacements_button.pressed.connect(_on_pending_replacements_pressed)
	summary_bar.add_child(_pending_replacements_button)


func _connect_leader_replacement_signals() -> void:
	if typeof(LeaderManager) == TYPE_NIL:
		return
	if not LeaderManager.leader_replacement_needed.is_connected(_on_leader_replacement_queue_changed):
		LeaderManager.leader_replacement_needed.connect(_on_leader_replacement_queue_changed)
	if not LeaderManager.leader_replacement_resolved.is_connected(_on_leader_replacement_queue_changed):
		LeaderManager.leader_replacement_resolved.connect(_on_leader_replacement_queue_changed)


func _exit_tree() -> void:
	if typeof(LeaderManager) == TYPE_NIL:
		return
	if LeaderManager.leader_replacement_needed.is_connected(_on_leader_replacement_queue_changed):
		LeaderManager.leader_replacement_needed.disconnect(_on_leader_replacement_queue_changed)
	if LeaderManager.leader_replacement_resolved.is_connected(_on_leader_replacement_queue_changed):
		LeaderManager.leader_replacement_resolved.disconnect(_on_leader_replacement_queue_changed)


func _on_leader_replacement_queue_changed(
	_arg1: Variant = null,
	_arg2: Variant = null,
	_arg3: Variant = null,
) -> void:
	if not is_inside_tree():
		return
	var event_country := ""
	if _arg1 is Dictionary:
		event_country = str((_arg1 as Dictionary).get("country_tag", ""))
	if event_country.is_empty() or event_country == country_tag:
		_update_pending_replacements_badge()


func _update_pending_replacements_badge() -> void:
	if _pending_replacements_button == null:
		return
	if not LeaderManager.is_player_country(country_tag):
		_pending_replacements_button.visible = false
		_apply_screen_title()
		return

	var pending_count := LeaderManager.get_pending_replacement_count(country_tag)
	_pending_replacements_button.visible = pending_count > 0
	if pending_count > 0:
		_pending_replacements_button.text = "Replacements (%d)" % pending_count
		_pending_replacements_button.modulate = RetrowaveTheme.WARNING
	else:
		_pending_replacements_button.modulate = Color.WHITE
	_apply_screen_title()


func _apply_screen_title() -> void:
	var base := "Leader Assignment — %s" % country_tag
	if (
		LeaderManager.is_player_country(country_tag)
		and LeaderManager.get_pending_replacement_count(country_tag) > 0
	):
		title_label.text = "%s  •  %d replacement(s) pending" % [
			base,
			LeaderManager.get_pending_replacement_count(country_tag),
		]
		title_label.modulate = RetrowaveTheme.WARNING
	else:
		title_label.text = base
		title_label.modulate = Color.WHITE


func _on_pending_replacements_pressed() -> void:
	var pending := LeaderManager.get_pending_leader_replacements(country_tag)
	if pending.is_empty():
		_update_pending_replacements_badge()
		return
	var request_id := str(pending[0].get("request_id", ""))
	if request_id.is_empty():
		return
	LeaderReplacementPickerPopup.open_for_request(request_id)


func _update_summary_bar() -> void:
	if current_data == null:
		return

	total_leaders_label.text = "Total Leaders: %d" % current_data.total_leaders
	available_leaders_label.text = "Available: %d" % current_data.available_leaders
	injured_leaders_label.text = "Injured: %d" % current_data.injured_leaders
	captured_leaders_label.text = "Captured: %d" % current_data.captured_leaders

	if current_data.injured_leaders > 0:
		injured_leaders_label.modulate = (
			RetrowaveTheme.WARNING if current_data.has_many_injured else Color(1.0, 0.9, 0.2)
		)
	else:
		injured_leaders_label.modulate = Color.WHITE


# =====================
# NATIONAL POSITIONS
# =====================

func _populate_national_positions() -> void:
	for child in national_positions_container.get_children():
		child.queue_free()

	for entry in NATIONAL_POSITIONS:
		var position_key: String = str(entry.get("key", ""))
		if position_key == LeaderManager.POSITION_CHIEF_OF_SPACE_FORCE and not _is_space_era_reached(country_tag):
			continue
		if position_key == LeaderManager.POSITION_CHIEF_OF_NAVY and not _country_has_port_or_coast(country_tag):
			continue
		var display_name: String = str(entry.get("label", position_key))
		var leader: Leader = LeaderManager.get_country_position_leader(country_tag, position_key)
		var card: Control = _create_national_position_card(display_name, position_key, leader)
		national_positions_container.add_child(card)

	var officer_training_card := _create_officer_training_card()
	national_positions_container.add_child(officer_training_card)


func _create_officer_training_card() -> Control:
	var training_leader := LeaderManager.get_officer_training_leader(country_tag)
	# Auto-clean bad/unavailable mentor (retired, deceased, captured, or otherwise unavailable) so card shows clean "Vacant"/"Assign"
	# like national position cards. Brand-new leaders are intentionally allowed (even if is_available_for_command is edge false during intro).
	if training_leader != null and not _leader_valid_for_officer_training(training_leader):
		LeaderManager.clear_officer_training_leader(country_tag)
		training_leader = null

	var quality_info := LeaderManager.get_officer_training_quality_display(country_tag)
	var debuff_months := LeaderManager.get_officer_training_debuff_months(country_tag)
	var cadet_cost := LeaderManager.get_officer_training_cadet_prestige_cost()

	var panel := PanelContainer.new()
	panel.name = "NationalPosition_%s" % LeaderManager.POSITION_OFFICER_TRAINING
	panel.custom_minimum_size = Vector2(160, 80)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_stretch_ratio = 1.35
	RetrowaveTheme.style_detail_panel_flat(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Officer Training"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 14)
	RetrowaveTheme.style_column_header(title)
	vbox.add_child(title)

	var is_vacant := training_leader == null or (training_leader != null and not _leader_valid_for_officer_training(training_leader))
	var leader_name := Label.new()
	var quality_txt := str(quality_info.get("text", "Poor (0%)"))
	if is_vacant:
		leader_name.text = "Vacant · %s" % quality_txt
		leader_name.modulate = RetrowaveTheme.WARNING
	else:
		leader_name.text = "%s · %s" % [training_leader.name, quality_txt]
	leader_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	leader_name.clip_text = true
	leader_name.add_theme_font_size_override("font_size", 12)
	RetrowaveTheme.style_row_label(leader_name)
	vbox.add_child(leader_name)

	if debuff_months > 0:
		var debuff_label := Label.new()
		debuff_label.text = "Recovering (%d mo)" % debuff_months
		debuff_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		debuff_label.clip_text = true
		debuff_label.add_theme_font_size_override("font_size", 9)
		debuff_label.modulate = RetrowaveTheme.WARNING
		vbox.add_child(debuff_label)

	var hbox := HBoxContainer.new()
	hbox.alignment = BoxContainer.ALIGNMENT_CENTER
	hbox.add_theme_constant_override("separation", 6)

	var change_btn := Button.new()
	change_btn.text = "Assign" if is_vacant else "Change"
	change_btn.custom_minimum_size = Vector2(70, 24)
	RetrowaveTheme.style_secondary_button(change_btn)
	change_btn.pressed.connect(
		_select_national_position_inline.bind(LeaderManager.POSITION_OFFICER_TRAINING, false)
	)
	hbox.add_child(change_btn)
	vbox.add_child(hbox)

	var generate_btn := Button.new()
	generate_btn.name = "GenerateCadetButton"
	# Own row so "Generate Cadet (-3 Prestige)" is unclipped at 1280×800.
	generate_btn.text = "Generate Cadet (-%d Ascendancy)" % int(cadet_cost)
	generate_btn.clip_text = false
	generate_btn.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	generate_btn.autowrap_mode = TextServer.AUTOWRAP_OFF
	generate_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	generate_btn.custom_minimum_size = Vector2(0, 26)
	generate_btn.tooltip_text = generate_btn.text
	RetrowaveTheme.style_primary_button(generate_btn)
	generate_btn.pressed.connect(_on_generate_cadet_pressed)
	vbox.add_child(generate_btn)
	panel.clip_contents = true
	panel.custom_minimum_size = Vector2(maxi(int(panel.custom_minimum_size.x), 340), 80)
	_decorate_position_card(panel, LeaderManager.POSITION_OFFICER_TRAINING)

	return panel


func _on_generate_cadet_pressed() -> void:
	# Use the proper entry point so per-cadet Prestige cost is applied
	var new_leader := LeaderManager.generate_and_register_leader_from_training(country_tag)
	if new_leader == null:
		return

	if typeof(LeaderEventUI) != TYPE_NIL:
		var branch_label := new_leader.leader_type.replace("_", " ").capitalize()
		LeaderEventUI.post_news(
			"Officer Graduated",
			"%s joined the roster as %s." % [new_leader.name, branch_label],
			"military",
		)
	refresh_screen()


func _on_assign_officer_training_pressed() -> void:
	_select_national_position_inline(LeaderManager.POSITION_OFFICER_TRAINING)


func _create_national_position_card(
	display_name: String,
	position_key: String,
	leader: Leader,
) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "NationalPosition_%s" % position_key
	panel.custom_minimum_size = Vector2(120, 64)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_detail_panel_flat(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 6)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = display_name
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.clip_text = false
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_column_header(title)
	vbox.add_child(title)

	var is_vacant := leader == null or (leader != null and (leader.is_retired or leader.is_deceased or not leader.is_available_for_command()))
	var leader_name := Label.new()
	leader_name.text = "Vacant" if is_vacant else leader.name
	leader_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if is_vacant and position_key == LeaderManager.POSITION_CHIEF_OF_ARMY:
		leader_name.modulate = RetrowaveTheme.WARNING
	RetrowaveTheme.style_row_label(leader_name)
	vbox.add_child(leader_name)

	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 6)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER

	var change_btn := Button.new()
	change_btn.text = "Assign" if is_vacant else "Change"
	RetrowaveTheme.style_secondary_button(change_btn)
	change_btn.pressed.connect(_select_national_position_inline.bind(position_key, false))
	btn_row.add_child(change_btn)

	if leader != null:
		var details_btn := Button.new()
		details_btn.text = "Details"
		RetrowaveTheme.style_secondary_button(details_btn)
		details_btn.pressed.connect(
			_on_national_position_details_pressed.bind(leader.leader_id)
		)
		btn_row.add_child(details_btn)

	vbox.add_child(btn_row)
	_decorate_position_card(panel, position_key)

	return panel


func _on_national_position_details_pressed(leader_id: String) -> void:
	var summary := LeaderManager.get_leader_summary(leader_id)
	if summary.is_empty():
		return
	_open_leader_detail_screen(summary)


func _on_change_national_position(position_key: String) -> void:
	_select_national_position_inline(position_key)


func _decorate_position_card(panel: PanelContainer, position_key: String) -> void:
	if panel == null:
		return
	panel.set_meta("position_key", position_key)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.gui_input.connect(_on_position_card_gui.bind(position_key))
	if position_key == _selected_position_key:
		RetrowaveTheme.style_selected_detail_panel(panel)
		panel.modulate = Color(0.85, 1.05, 1.12)
	else:
		panel.modulate = Color.WHITE


func _on_position_card_gui(event: InputEvent, position_key: String) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var vp := get_viewport()
	if vp != null:
		var hovered := vp.gui_get_hovered_control()
		if hovered is BaseButton:
			return
	_select_national_position_inline(position_key)


func _select_national_position_inline(position_key: String, allow_toggle: bool = true) -> void:
	var key := position_key.strip_edges()
	if key.is_empty():
		return
	if allow_toggle and _selected_position_key == key:
		_selected_position_key = ""
		_selected_leader_id = ""
		_clear_inline_assign_button()
		if detail_label != null:
			detail_label.text = "Select a national position, then an eligible leader."
		_populate_national_positions()
		_populate_available_leaders()
		return
	_selected_position_key = key
	_selected_leader_id = ""
	_populate_national_positions()
	_populate_available_leaders()
	_show_position_prompt()


func _show_position_prompt() -> void:
	_clear_inline_assign_button()
	if detail_label == null:
		return
	var role := _position_display_name(_selected_position_key)
	detail_label.text = (
		"%s selected.\nEligible leaders are listed below. Click one to preview exact %% bonuses and penalties, then Assign."
		% role
	)


func _clear_inline_assign_button() -> void:
	if _inline_assign_button != null and is_instance_valid(_inline_assign_button):
		_inline_assign_button.queue_free()
	_inline_assign_button = null


func _current_occupant(position_key: String) -> Leader:
	if position_key == LeaderManager.POSITION_OFFICER_TRAINING:
		return LeaderManager.get_officer_training_leader(country_tag)
	return LeaderManager.get_country_position_leader(country_tag, position_key)


func _format_role_pct(value: float) -> String:
	var pct := value * 100.0
	if is_equal_approx(pct, round(pct)):
		return "%+.0f%%" % pct
	return "%+.1f%%" % pct


func _role_effect_lines(position_key: String, leader: Leader) -> PackedStringArray:
	var lines: PackedStringArray = []
	if leader == null:
		return lines
	var occupant := _current_occupant(position_key)
	var att := leader.get_attack_modifier()
	var org := leader.get_organization_modifier()
	var logi := leader.get_logistics_modifier()
	var plan := leader.get_planning_modifier()
	var defn := leader.get_defense_modifier()
	var o_att := occupant.get_attack_modifier() if occupant != null else 0.0
	var o_org := occupant.get_organization_modifier() if occupant != null else 0.0
	var o_logi := occupant.get_logistics_modifier() if occupant != null else 0.0
	var o_plan := occupant.get_planning_modifier() if occupant != null else 0.0
	var o_def := occupant.get_defense_modifier() if occupant != null else 0.0
	match position_key:
		LeaderManager.POSITION_CHIEF_OF_ARMY:
			lines.append(_role_line("Land combat", att * 0.8, o_att * 0.8, occupant))
			lines.append(_role_line("Defense", defn, o_def, occupant))
			lines.append(_role_line("Organization", org * 0.7, o_org * 0.7, occupant))
			lines.append(_role_line("Supply", logi, o_logi, occupant))
			lines.append(_role_line("Planning speed", plan * 1.2, o_plan * 1.2, occupant))
		LeaderManager.POSITION_CHIEF_OF_NAVY:
			lines.append(_role_line("Naval combat", att * 0.9, o_att * 0.9, occupant))
			lines.append(_role_line("Organization", org, o_org, occupant))
			lines.append(_role_line("Supply", logi, o_logi, occupant))
		LeaderManager.POSITION_CHIEF_OF_AIR_FORCE:
			lines.append(_role_line("Air combat", att * 0.6, o_att * 0.6, occupant))
			lines.append(_role_line("Organization", org, o_org, occupant))
			lines.append(_role_line("Supply", logi, o_logi, occupant))
		LeaderManager.POSITION_CHIEF_OF_SPACE_FORCE:
			lines.append(_role_line("Space combat", att * 0.6, o_att * 0.6, occupant))
			lines.append(_role_line("Organization", org, o_org, occupant))
		LeaderManager.POSITION_OFFICER_TRAINING:
			var suit := float(LeaderManager.get_officer_training_suitability(leader.leader_id)) / 100.0
			var o_suit := 0.0
			if occupant != null:
				o_suit = float(LeaderManager.get_officer_training_suitability(occupant.leader_id)) / 100.0
			lines.append(_role_line("Cadet training speed", suit, o_suit, occupant))
			lines.append(
				_role_line(
					"Cadet quality gain",
					suit * LeaderManager.OFFICER_TRAINING_MENTOR_BONUS_MULTIPLIER,
					o_suit * LeaderManager.OFFICER_TRAINING_MENTOR_BONUS_MULTIPLIER,
					occupant
				)
			)
			lines.append(_role_line("Organization", org, o_org, occupant))
			lines.append(_role_line("Planning speed", plan, o_plan, occupant))
		_:
			lines.append(_role_line("Combat", att, o_att, occupant))
			lines.append(_role_line("Organization", org, o_org, occupant))
	return lines


func _role_line(label: String, value: float, current: float, occupant: Leader) -> String:
	var body := "%s %s" % [label, _format_role_pct(value)]
	if occupant != null and not is_equal_approx(value, current):
		var delta := value - current
		body += "  (%s vs %s)" % [_format_role_pct(delta), occupant.name]
	return body


func _show_role_preview(leader_id: String) -> void:
	_selected_leader_id = leader_id.strip_edges()
	_clear_inline_assign_button()
	if _selected_leader_id.is_empty() or _selected_position_key.is_empty():
		return
	var leader: Leader = LeaderManager.get_leader(_selected_leader_id)
	if leader == null or detail_label == null:
		return
	var role := _position_display_name(_selected_position_key)
	var lines: PackedStringArray = [
		"%s — %s" % [leader.name, role],
		"%s Effects:" % role,
	]
	lines.append_array(_role_effect_lines(_selected_position_key, leader))
	var check: Dictionary = LeaderManager.can_assign_national_position(
		country_tag, _selected_position_key, _selected_leader_id
	)
	var already_holder := _leader_holds_selected_position(leader.leader_id)
	if already_holder:
		lines.append("")
		lines.append("%s currently holds this post." % leader.name)
	elif not bool(check.get("can_assign", false)):
		lines.append("")
		lines.append("Cannot assign: %s" % str(check.get("reason", "ineligible")))
	detail_label.text = "\n".join(lines)
	_fit_wrap_label(detail_label)
	_populate_trait_detail(LeaderManager.get_leader_summary(_selected_leader_id))
	if already_holder:
		var holder_host := detail_label.get_parent() as VBoxContainer
		if holder_host == null:
			holder_host = _detail_traits_box
		if holder_host != null:
			_inline_assign_button = Button.new()
			_inline_assign_button.name = "InlineAssignButton"
			_inline_assign_button.text = "Currently Assigned"
			_inline_assign_button.disabled = true
			_inline_assign_button.tooltip_text = "%s already holds %s" % [leader.name, role]
			_inline_assign_button.clip_text = false
			_inline_assign_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			_inline_assign_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_inline_assign_button.custom_minimum_size = Vector2(0, 28)
			RetrowaveTheme.style_secondary_button(_inline_assign_button)
			holder_host.add_child(_inline_assign_button)
			if detail_label.get_parent() == holder_host:
				holder_host.move_child(_inline_assign_button, detail_label.get_index() + 1)
		_constrain_detail_wrap_width()
		_clamp_panel_inside_viewport()
		return
	if not bool(check.get("can_assign", false)):
		_constrain_detail_wrap_width()
		_clamp_panel_inside_viewport()
		return
	var host := detail_label.get_parent() as VBoxContainer
	if host == null:
		host = _detail_traits_box
	if host == null:
		_constrain_detail_wrap_width()
		_clamp_panel_inside_viewport()
		return
	_inline_assign_button = Button.new()
	_inline_assign_button.name = "InlineAssignButton"
	_inline_assign_button.text = "Assign Role"
	_inline_assign_button.tooltip_text = "Assign %s to %s" % [leader.name, role]
	_inline_assign_button.clip_text = false
	_inline_assign_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_inline_assign_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_inline_assign_button.custom_minimum_size = Vector2(0, 28)
	RetrowaveTheme.style_primary_button(_inline_assign_button)
	_inline_assign_button.pressed.connect(_assign_inline_selection)
	host.add_child(_inline_assign_button)
	if detail_label.get_parent() == host:
		host.move_child(_inline_assign_button, detail_label.get_index() + 1)
	_constrain_detail_wrap_width()
	_clamp_panel_inside_viewport()


func _assign_inline_selection() -> void:
	if _selected_leader_id.is_empty() or _selected_position_key.is_empty():
		return
	var check: Dictionary = LeaderManager.can_assign_national_position(
		country_tag, _selected_position_key, _selected_leader_id
	)
	if not bool(check.get("can_assign", false)):
		if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
			LeaderEventUI.show_toast(
				"Cannot assign: %s" % str(check.get("reason", "ineligible")), 3.0, true
			)
		return
	var assigned := false
	if _selected_position_key == LeaderManager.POSITION_OFFICER_TRAINING:
		assigned = LeaderManager.set_officer_training_leader(country_tag, _selected_leader_id)
	else:
		assigned = LeaderManager.set_country_position(
			country_tag, _selected_position_key, _selected_leader_id, false
		)
	if not assigned:
		if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
			LeaderEventUI.show_toast("Assign failed (internal). Try another leader.", 2.5, true)
		return
	var keep_pos := _selected_position_key
	var keep_leader := _selected_leader_id
	refresh_screen()
	_selected_position_key = keep_pos
	_selected_leader_id = keep_leader
	_populate_national_positions()
	_populate_available_leaders()
	_show_role_preview(keep_leader)

## Local validity for officer training mentor display/assignment (mirrors can_assign + brand-new exception).
## Used to show "Vacant"/"Assign" cleanly and auto-clear bad state so user can assign a fresh/new leader (e.g. cadet) without seeing stale "retiring" mentor.
func _leader_valid_for_officer_training(leader: Leader) -> bool:
	if leader == null:
		return false
	if leader.is_injured or leader.is_captured or leader.is_retired or leader.is_deceased:
		return false
	# Brand new (recent start_year, e.g. Patton in 1936 start) are allowed as mentors even during intro window.
	# (Duplicate lightweight check to avoid calling private; mirrors LeaderManager._is_brand_new + popup logic.)
	if leader.start_year > 0 and typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_current_year"):
		var cy: int = LeaderManager.get_current_year()
		if cy - leader.start_year < 2:
			return true
	if not leader.is_available_for_command():
		# Non-brand-new unavailable are invalid for mentor.
		return false
	return true


# =====================
# AVAILABLE LEADERS
# =====================

func _populate_available_leaders() -> void:
	for child in available_leaders_list.get_children():
		child.queue_free()

	if current_data == null:
		return

	var shown := 0
	for leader_summary in current_data.leaders:
		if bool(leader_summary.get("is_captured", false)):
			continue
		if bool(leader_summary.get("is_injured", false)):
			continue
		if not _selected_position_key.is_empty() and not _leader_summary_eligible_for_position(
			leader_summary, _selected_position_key
		) and not _leader_holds_selected_position(str(leader_summary.get("leader_id", ""))):
			continue
		available_leaders_list.add_child(_create_leader_row(leader_summary))
		shown += 1
	if shown == 0 and not _selected_position_key.is_empty():
		var empty := Label.new()
		empty.name = "NoEligibleLeadersHint"
		empty.text = "No eligible leaders for %s." % _position_display_name(_selected_position_key)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(empty)
		available_leaders_list.add_child(empty)


func _leader_summary_eligible_for_position(summary: Dictionary, position_key: String) -> bool:
	var lid := str(summary.get("leader_id", "")).strip_edges()
	if lid.is_empty() or position_key.strip_edges().is_empty():
		return false
	if position_key != LeaderManager.POSITION_OFFICER_TRAINING:
		var ldr: Leader = LeaderManager.get_leader(lid)
		if ldr != null and ldr.is_in_officer_training:
			return false
	var check: Dictionary = LeaderManager.can_assign_national_position(
		country_tag, position_key, lid
	)
	return bool(check.get("can_assign", false))


func _leader_holds_selected_position(leader_id: String) -> bool:
	var lid := leader_id.strip_edges()
	if lid.is_empty() or _selected_position_key.is_empty():
		return false
	var posted: Leader = LeaderManager.get_country_position_leader(country_tag, _selected_position_key)
	return posted != null and posted.leader_id == lid


func _populate_unassigned_formations() -> void:
	for child in formations_content.get_children():
		child.queue_free()

	var raw_formations: Array[Dictionary] = LeaderManager.get_available_formations(country_tag)
	var ltype := _selected_leader_type_for(_selected_leader_id)
	var is_admiral := ltype in ["admiral", "naval", "fleet_admiral", "grand_admiral"]
	var is_air := ltype in ["air_marshal", "air", "air_general"]
	var is_land := ltype in ["general", "field_marshal", "army", "land"]
	var available_formations: Array[Dictionary] = []
	for f in raw_formations:
		var f_naval := _is_naval_formation_dict(f)
		var f_air := _is_air_formation_dict(f)
		if is_admiral and not f_naval:
			continue
		if is_air and not f_air:
			continue
		if is_land and (f_naval or f_air):
			continue
		available_formations.append(f)
	if available_formations.is_empty():
		var note := Label.new()
		note.name = "NoFleetsHint"
		if is_admiral:
			note.text = NO_NAVAL_FLEETS_HINT if _country_naval_fleet_count() <= 0 else "No unassigned naval fleets."
		elif is_air:
			note.text = "No unassigned air wings."
		elif is_land:
			note.text = "No unassigned land formations."
		else:
			note.text = "No formations without a leader."
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(note)
		formations_content.add_child(note)
		return

	const _UnitIcons = preload("res://scripts/ui/UnitIconLibrary.gd")
	for formation in available_formations:
		var row := HBoxContainer.new()
		row.custom_minimum_size = Vector2(0, ROW_HEIGHT)
		row.add_theme_constant_override("separation", 6)

		var icon_tr := TextureRect.new()
		icon_tr.custom_minimum_size = Vector2(28, 28)
		icon_tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon_tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var utex: Texture2D = _UnitIcons.icon_for_formation_dict(formation as Dictionary, 32)
		if utex != null:
			icon_tr.texture = utex
		icon_tr.visible = icon_tr.texture != null
		row.add_child(icon_tr)

		var name_label := Label.new()
		name_label.text = str(formation.get("name", formation.get("formation_id", "")))
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		RetrowaveTheme.style_row_label(name_label)
		row.add_child(name_label)

		var type_label := Label.new()
		type_label.text = str(formation.get("type", "division"))
		RetrowaveTheme.style_body_label(type_label)
		row.add_child(type_label)

		formations_content.add_child(row)


func _create_leader_row(summary: Dictionary) -> HBoxContainer:
	var hbox := HBoxContainer.new()
	hbox.set_meta("leader_id", str(summary.get("leader_id", "")))
	hbox.custom_minimum_size = Vector2(0, ROW_HEIGHT)
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.clip_contents = true
	hbox.add_theme_constant_override("separation", 6)
	if str(summary.get("leader_id", "")) == _selected_leader_id and not _selected_leader_id.is_empty():
		hbox.modulate = Color(0.85, 1.08, 1.16)

	# Portrait icon (new leader portraits support in list UIs)
	var p_rect := TextureRect.new()
	p_rect.custom_minimum_size = Vector2(24, 24)
	p_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	p_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var ppath := str(summary.get("portrait_path", ""))
	if ppath.is_empty() or not ResourceLoader.exists(ppath):
		if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("_fallback_leader_portrait"):
			ppath = str(LeaderManager._fallback_leader_portrait(country_tag, str(summary.get("leader_type", ""))))
	if ppath != "" and ResourceLoader.exists(ppath):
		var tex := load(ppath) as Texture2D
		if tex:
			p_rect.texture = tex
	if p_rect.texture == null and ResourceLoader.exists("res://assets/graphics/portraits/leaders/usa_general.png"):
		p_rect.texture = load("res://assets/graphics/portraits/leaders/usa_general.png") as Texture2D
	p_rect.visible = p_rect.texture != null
	hbox.add_child(p_rect)

	var name_btn := Button.new()
	var leader_name := str(summary.get("name", "Unknown"))
	if _leader_has_level_up_option(summary):
		leader_name += " ▲"
	name_btn.text = leader_name
	name_btn.flat = true
	name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
	name_btn.custom_minimum_size = Vector2(150, 0)
	name_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	name_btn.clip_text = true
	name_btn.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_btn.tooltip_text = _leader_row_tooltip(summary)
	_style_leader_name_button(name_btn)
	name_btn.pressed.connect(_on_leader_name_pressed.bind(summary))
	hbox.add_child(name_btn)

	hbox.add_child(_row_label(_format_leader_status(summary), 64, false))

	var type_name: String = str(summary.get("leader_type_name", summary.get("leader_type", "")))
	hbox.add_child(_row_label(type_name.capitalize(), 110, false))
	hbox.add_child(
		_row_label(
			"A:%d  D:%d  L:%d  P:%d" % [
				int(summary.get("attack_skill", 0)),
				int(summary.get("defense_skill", 0)),
				int(summary.get("logistics_skill", 0)),
				int(summary.get("planning_skill", 0)),
			],
			110,
			false,
		)
	)
	var traits_lab := _row_label(_format_traits_row(summary), 140, false)
	traits_lab.name = "TraitsLabel"
	traits_lab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	hbox.add_child(_fixed_col(traits_lab, 140))

	var xp_label := Label.new()
	xp_label.name = "XpLabel"
	xp_label.text = str(int(summary.get("experience", 0)))
	xp_label.custom_minimum_size = Vector2(56, 0)
	xp_label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	xp_label.clip_text = true
	xp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	xp_label.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
	RetrowaveTheme.style_row_label(xp_label)
	hbox.add_child(_fixed_col(xp_label, 56))

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(spacer)

	var assign_btn := Button.new()
	assign_btn.name = "RowAssignButton"
	assign_btn.text = "Assign"
	assign_btn.clip_text = false
	assign_btn.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	assign_btn.custom_minimum_size = Vector2(72, 0)
	assign_btn.add_theme_font_size_override("font_size", 13)
	RetrowaveTheme.style_primary_button(assign_btn)
	var is_assigned := not str(summary.get("assigned_army_id", "")).is_empty()
	var is_national := _format_leader_status(summary) == "National"
	var slot_active := not _selected_position_key.is_empty()
	assign_btn.visible = not is_national
	if is_national:
		assign_btn.text = "National"
		assign_btn.tooltip_text = "This leader already holds a national post and cannot be assigned to a formation."
		assign_btn.disabled = true
	elif slot_active:
		if _leader_holds_selected_position(str(summary.get("leader_id", ""))):
			assign_btn.text = "Currently Assigned"
			assign_btn.custom_minimum_size = Vector2(132, 0)
			assign_btn.tooltip_text = "%s already holds %s" % [
				str(summary.get("name", "leader")),
				_position_display_name(_selected_position_key),
			]
			assign_btn.disabled = true
		else:
			assign_btn.text = "Assign Role"
			assign_btn.custom_minimum_size = Vector2(96, 0)
			assign_btn.tooltip_text = "Assign %s to %s" % [
				str(summary.get("name", "leader")),
				_position_display_name(_selected_position_key),
			]
			assign_btn.disabled = not _leader_summary_eligible_for_position(summary, _selected_position_key)
	else:
		assign_btn.disabled = is_assigned
		if is_assigned:
			assign_btn.text = "Assigned"
			assign_btn.tooltip_text = "This leader already commands a formation."
		else:
			assign_btn.tooltip_text = "Assign %s to a formation." % str(summary.get("name", "leader"))
	assign_btn.pressed.connect(_on_assign_pressed.bind(summary))
	hbox.add_child(assign_btn)

	var details_btn := Button.new()
	details_btn.name = "RowDetailsButton"
	details_btn.text = "Details"
	details_btn.custom_minimum_size = Vector2(80, 0)
	details_btn.clip_text = false
	details_btn.custom_minimum_size = Vector2(64, 0)
	RetrowaveTheme.style_secondary_button(details_btn)
	details_btn.pressed.connect(_on_details_pressed.bind(summary))
	hbox.add_child(details_btn)

	return hbox


func _style_leader_name_button(button: Button) -> void:
	button.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	button.add_theme_color_override("font_hover_color", RetrowaveTheme.MAGENTA)
	button.add_theme_color_override("font_pressed_color", RetrowaveTheme.MAGENTA)
	button.add_theme_font_size_override("font_size", 14)
	button.focus_mode = Control.FOCUS_NONE


func _leader_has_level_up_option(summary: Dictionary) -> bool:
	for entry in summary.get("trait_display", []) as Array:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if bool((entry as Dictionary).get("can_level_up", false)):
			return true
	return false


func select_leader_for_test(leader_id: String) -> void:
	_selected_leader_id = leader_id.strip_edges()
	_populate_unassigned_formations()
	if not _selected_position_key.is_empty() and not _selected_leader_id.is_empty():
		_show_role_preview(_selected_leader_id)


func _on_leader_name_pressed(summary: Dictionary) -> void:
	var lid := str(summary.get("leader_id", "")).strip_edges()
	if not _selected_position_key.is_empty() and not lid.is_empty():
		_show_role_preview(lid)
		return
	_open_leader_detail_screen(summary)


func _selected_leader_type_for(leader_id: String) -> String:
	if leader_id.is_empty() or typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_leader"):
		return ""
	var ldr: Leader = LeaderManager.get_leader(leader_id)
	if ldr == null:
		return ""
	return str(ldr.leader_type).strip_edges().to_lower()


func _country_naval_fleet_count() -> int:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
		return 0
	var n := 0
	var rows: Array = LeaderManager.get_formations_for_country(country_tag)
	for f in rows:
		if f == null:
			continue
		var ft := ""
		var cat := ""
		if f is Dictionary:
			var d: Dictionary = f
			ft = str(d.get("type", d.get("formation_type", "")))
			cat = str(d.get("category", ""))
		else:
			if "formation_type" in f:
				ft = str(f.formation_type)
			if f.has_method("get_category"):
				cat = str(f.call("get_category"))
		var blob := {"type": ft, "category": cat, "domain": ""}
		if _is_naval_formation_dict(blob):
			n += 1
	return n


func _is_naval_formation_dict(formation: Dictionary) -> bool:
	var ftype := str(formation.get("type", "")).strip_edges().to_lower()
	var cat := str(formation.get("category", "")).strip_edges().to_lower()
	var domain := str(formation.get("domain", "")).strip_edges().to_lower()
	return (
		ftype in ["fleet", "task_force", "naval", "navy", "flotilla", "submarine_flotilla", "carrier_group"]
		or cat.contains("naval") or cat.contains("fleet") or cat.contains("ship") or cat.contains("submarine")
		or domain == "naval"
	)


func _is_air_formation_dict(formation: Dictionary) -> bool:
	var ftype := str(formation.get("type", "")).strip_edges().to_lower()
	var cat := str(formation.get("category", "")).strip_edges().to_lower()
	var domain := str(formation.get("domain", "")).strip_edges().to_lower()
	return (
		ftype in ["air_wing", "wing", "squadron", "air_group", "air"]
		or cat.contains("air") or cat.contains("fighter") or cat.contains("bomber")
		or domain == "air"
	)


func _open_leader_detail_screen(summary: Dictionary) -> void:
	var leader_id := str(summary.get("leader_id", ""))
	if leader_id.is_empty():
		return
	_selected_leader_id = leader_id
	_populate_unassigned_formations()
	var tree := get_tree()
	if tree != null and tree.root != null:
		LeaderDetailScreen.open(tree.root, leader_id)
	else:
		LeaderDetailScreen.open(self, leader_id)


func _fixed_col(ctrl: Control, width: int) -> Control:
	## Caps a row/header cell so long trait strings cannot paint into XP.
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(float(width), float(ROW_HEIGHT))
	wrap.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	wrap.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	wrap.clip_contents = true
	ctrl.set_anchors_preset(Control.PRESET_FULL_RECT)
	ctrl.offset_left = 0.0
	ctrl.offset_top = 0.0
	ctrl.offset_right = 0.0
	ctrl.offset_bottom = 0.0
	ctrl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if ctrl is Label:
		var lab := ctrl as Label
		lab.clip_text = true
		lab.autowrap_mode = TextServer.AUTOWRAP_OFF
		lab.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	wrap.add_child(ctrl)
	return wrap


func _row_label(text: String, min_width: int, expand: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(min_width, 0)
	## clip_text keeps combined min at custom_minimum_size so the panel can
	## fit 1280×800; expand-fill still shows the full string at 1200px width.
	label.clip_text = true
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.tooltip_text = text
	if expand:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	RetrowaveTheme.style_row_label(label)
	label.clip_text = true
	return label


func _format_leader_status(summary: Dictionary) -> String:
	var leader_id := str(summary.get("leader_id", ""))
	if leader_id.is_empty():
		return "—"
	for entry in NATIONAL_POSITIONS:
		var position_key: String = str(entry.get("key", ""))
		var posted: Leader = LeaderManager.get_country_position_leader(country_tag, position_key)
		if posted != null and posted.leader_id == leader_id:
			return "National"
	var assigned := str(summary.get("assigned_army_id", ""))
	if assigned.is_empty():
		return "Free"
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_formation"):
		var form: Formation = LeaderManager.get_formation(assigned)
		if form != null:
			var ftype := str(form.formation_type).strip_edges().to_lower()
			match ftype:
				Formation.TYPE_FLEET, Formation.TYPE_TASK_FORCE, Formation.TYPE_SHIP:
					return "Fleet"
				Formation.TYPE_AIR_WING, Formation.TYPE_AIR_SQUADRON, Formation.TYPE_AIR_GROUP:
					return "Air"
				Formation.TYPE_SPACE_WING, Formation.TYPE_ORBITAL_GROUP:
					return "Space"
				Formation.TYPE_GARRISON:
					return "Garrison"
				_:
					return "Army"
	return "Army"


func _format_traits_row(summary: Dictionary) -> String:
	var display: Array = summary.get("trait_display", []) as Array
	if not display.is_empty():
		var parts: PackedStringArray = []
		for entry in display:
			if typeof(entry) != TYPE_DICTIONARY:
				continue
			var row := entry as Dictionary
			var roman: String = str(row.get("roman", ""))
			var suffix := " %s" % roman if not roman.is_empty() else ""
			parts.append("%s%s" % [row.get("name", row.get("id", "")), suffix])
		return ", ".join(parts)

	var traits: Array = summary.get("traits", []) as Array
	return ", ".join(traits)


func _on_details_pressed(summary: Dictionary) -> void:
	_open_leader_detail_screen(summary)
	detail_label.text = "Name: %s\n(Character sheet opened.)" % summary.get("name", "")
	_populate_trait_detail(summary)


func _populate_trait_detail(summary: Dictionary) -> void:
	if _detail_traits_box == null:
		return
	for child in _detail_traits_box.get_children():
		child.queue_free()

	var selected_name := str(summary.get("name", "")).strip_edges()
	if not selected_name.is_empty():
		var who := Label.new()
		who.name = "SelectedLeaderName"
		who.text = selected_name
		RetrowaveTheme.style_title(who, RetrowaveTheme.CYAN)
		_fit_wrap_label(who)
		_detail_traits_box.add_child(who)

	var display: Array = summary.get("trait_display", []) as Array
	if display.is_empty():
		var note := Label.new()
		note.text = "No traits."
		RetrowaveTheme.style_body_label(note)
		_detail_traits_box.add_child(note)
		return

	var leader_xp := int(summary.get("experience", 0))
	for entry in display:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var row := entry as Dictionary
		var trait_row := VBoxContainer.new()
		trait_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		trait_row.clip_contents = true
		trait_row.add_theme_constant_override("separation", 2)

		var title := Label.new()
		var level := int(row.get("level", 1))
		var max_level := int(row.get("max_level", 1))
		var roman: String = str(row.get("roman", ""))
		title.text = "%s %s (%d/%d)" % [row.get("name", ""), roman, level, max_level]
		RetrowaveTheme.style_column_header(title)
		_fit_wrap_label(title)
		trait_row.add_child(title)

		var desc := str(row.get("description", ""))
		var effects_text := str(row.get("effects_text", ""))
		if not desc.is_empty() or not effects_text.is_empty():
			var body := Label.new()
			body.text = desc
			if not effects_text.is_empty():
				body.text += "\n" + effects_text if not desc.is_empty() else effects_text
			RetrowaveTheme.style_body_label(body)
			_fit_wrap_label(body)
			trait_row.add_child(body)

		if bool(row.get("can_level_up", false)):
			var cost := int(row.get("level_up_cost", 0))
			var lvl_box := VBoxContainer.new()
			lvl_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			lvl_box.clip_contents = true
			lvl_box.add_theme_constant_override("separation", 4)
			var level_btn := Button.new()
			level_btn.text = "Level Up"
			level_btn.clip_text = false
			level_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			level_btn.custom_minimum_size = Vector2(0, 28)
			RetrowaveTheme.style_primary_button(level_btn)
			level_btn.disabled = leader_xp < cost
			var trait_id: String = str(row.get("id", ""))
			level_btn.pressed.connect(_on_level_trait_pressed.bind(trait_id))
			lvl_box.add_child(level_btn)
			var xp_lbl := Label.new()
			var need := maxi(cost - leader_xp, 0)
			if need > 0:
				xp_lbl.text = "XP: %d / %d (need %d more)" % [leader_xp, cost, need]
			else:
				xp_lbl.text = "XP: %d / %d — Ready" % [leader_xp, cost]
			RetrowaveTheme.style_body_label(xp_lbl)
			_fit_wrap_label(xp_lbl)
			xp_lbl.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS if need == 0 else RetrowaveTheme.TEXT_DIM)
			lvl_box.add_child(xp_lbl)
			trait_row.add_child(lvl_box)
		elif level >= max_level:
			var cap_lbl := Label.new()
			cap_lbl.text = "MAX LEVEL (%d/%d)  ·  Leader XP: %d" % [level, max_level, leader_xp]
			RetrowaveTheme.style_body_label(cap_lbl)
			_fit_wrap_label(cap_lbl)
			cap_lbl.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
			trait_row.add_child(cap_lbl)

		_detail_traits_box.add_child(trait_row)
	_constrain_detail_wrap_width()


func _on_level_trait_pressed(trait_id: String) -> void:
	if _selected_leader_id.is_empty():
		return
	var result: Dictionary = LeaderManager.spend_xp_on_trait(_selected_leader_id, trait_id)
	if not bool(result.get("success", false)):
		push_warning("Could not level trait %s: %s" % [trait_id, result.get("reason", "")])
		return
	refresh_screen()
	var leader_summary := LeaderManager.get_leader_summary(_selected_leader_id)
	if not leader_summary.is_empty():
		_on_details_pressed(leader_summary)


func _leader_row_tooltip(summary: Dictionary) -> String:
	var nm := str(summary.get("name", "Leader"))
	var tname := str(summary.get("leader_type_name", summary.get("leader_type", ""))).capitalize()
	var lines: PackedStringArray = [nm]
	if not tname.is_empty():
		lines.append(tname)
	lines.append(_format_leader_status(summary))
	if not _selected_position_key.is_empty():
		lines.append("Eligible for %s — Assign Role to post in one click." % _position_display_name(_selected_position_key))
	else:
		lines.append("Click Assign to pick a formation, or Details for the character sheet.")
	return "\n".join(lines)


func _on_assign_pressed(summary: Dictionary) -> void:
	var leader_id: String = str(summary.get("leader_id", ""))
	if leader_id.is_empty():
		return
	if not _selected_position_key.is_empty():
		_selected_leader_id = leader_id
		_show_role_preview(leader_id)
		_assign_inline_selection()
		return

	var picker_scene: PackedScene = load("res://scenes/ui/FormationPickerPopup.tscn")
	if picker_scene == null:
		push_warning("FormationPickerPopup.tscn not found")
		return

	var picker: FormationPickerPopup = picker_scene.instantiate() as FormationPickerPopup
	if picker == null:
		return

	picker.leader_id = leader_id
	picker.country_tag = country_tag
	picker.leader_name = str(summary.get("name", ""))
	var tree := get_tree()
	if tree != null and tree.root != null:
		tree.root.add_child(picker)


func _position_display_name(position_key: String) -> String:
	if position_key == LeaderManager.POSITION_OFFICER_TRAINING:
		return "Officer Training"
	for entry in NATIONAL_POSITIONS:
		if str(entry.get("key", "")) == position_key:
			return str(entry.get("label", position_key))
	return position_key.replace("_", " ").capitalize()


func _is_space_era_reached(tag: String) -> bool:
	var yr := 1936
	if typeof(TimeManager) != TYPE_NIL:
		yr = int(TimeManager.current_year)
	if yr >= 1957:
		return true
	if typeof(SpaceLayerManager) != TYPE_NIL and SpaceLayerManager.has_method("is_space_unlocked"):
		if bool(SpaceLayerManager.is_space_unlocked(tag)):
			return true
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_method("has_completed_tech"):
		for tid in ["rocketry_1955", "orbital_rocketry", "space_program", "satellite_launch"]:
			if bool(TechnologyManager.has_completed_tech(tag, tid)):
				return true
	return false


func _country_has_port_or_coast(tag: String) -> bool:
	var clean_tag := tag.strip_edges().to_upper()
	if clean_tag.is_empty():
		return true
	if typeof(MapManager) != TYPE_NIL and "provinces" in MapManager:
		var provs_v: Variant = MapManager.get("provinces")
		if provs_v is Dictionary and not (provs_v as Dictionary).is_empty():
			var found_any_owned := false
			for p in (provs_v as Dictionary).values():
				if p == null:
					continue
				var owner_s := str(p.get("owner_tag") if "owner_tag" in p else "").strip_edges().to_upper()
				if owner_s != clean_tag:
					continue
				found_any_owned = true
				var is_coastal := bool(p.get("is_coastal")) if "is_coastal" in p else false
				var port_lvl := int(p.get("naval_base_level")) if "naval_base_level" in p else 0
				var has_port := bool(p.get("has_port")) if "has_port" in p else false
				if is_coastal or port_lvl > 0 or has_port:
					return true
			if found_any_owned:
				return false
	return true
