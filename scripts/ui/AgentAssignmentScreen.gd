# scripts/ui/AgentAssignmentScreen.gd
class_name AgentAssignmentScreen
extends DraggablePanel

const _CloseReleaseSwallow := preload("res://scripts/ui/CloseReleaseSwallow.gd")

@export var country_tag: String = "USA"

@onready var title_label: Label = $TitleBar/TitleLabel
@onready var close_button: Button = $TitleBar/CloseButton

@onready var total_agents_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/TotalAgentsLabel
)
@onready var available_agents_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/AvailableAgentsLabel
)
@onready var on_mission_label: Label = $MarginContainer/VBoxContainer/TopSummaryBar/OnMissionLabel
@onready var compromised_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/CompromisedLabel
)
@onready var inactive_label: Label = (
	$MarginContainer/VBoxContainer/TopSummaryBar/InactiveLabel
)
@onready var recruit_button: Button = $MarginContainer/VBoxContainer/TopSummaryBar/RecruitButton
@onready var feedback_hint: Label = $MarginContainer/VBoxContainer/FeedbackHint

@onready var roster_filter: OptionButton = (
	$MarginContainer/VBoxContainer/MainArea/ListsColumn/AgentsColumn/RosterFilterRow/RosterFilter
)
@onready var agents_header_row: HBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/ListsColumn/AgentsColumn/AgentsHeaderRow
)
@onready var agents_content: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/ListsColumn/AgentsColumn/AgentsList/AgentsContent
)
@onready var targets_content: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/ListsColumn/TargetsColumn/TargetsList/TargetsContent
)
@onready var intel_reports_content: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/IntelColumn/IntelReportsList/IntelReportsContent
)
@onready var national_effects_list: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/IntelColumn/NationalEffectsScroll/NationalEffectsList
)
@onready var recent_operations_content: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/IntelColumn/RecentOperationsList/RecentOperationsContent
)

@onready var agent_state_banner: PanelContainer = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/AgentStateBanner
)
@onready var agent_state_label: Label = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/AgentStateBanner/AgentStateMargin/AgentStateLabel
)
@onready var detail_label: Label = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/DetailLabel
)
@onready var history_list: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/HistoryList
)
@onready var mission_category_filter: OptionButton = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/MissionFilterRow/MissionCategoryFilter
)
@onready var missions_list: VBoxContainer = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/MissionsList
)
@onready var assign_mission_button: Button = (
	$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/AssignMissionButton
)

var current_data: AgentScreenData
var _selected_agent_id: String = ""
var _selected_target_tag: String = ""
var _roster_filters_initialized: bool = false
var _mission_filters_initialized: bool = false
var _detail_progress_row: HBoxContainer
var _highlight_ops_pulse: bool = false
var _portrait_picker_agent_id: String = ""
var _portrait_file_dialog: FileDialog = null
var _fitting_viewport: bool = false

const PANEL_DESIGN_SIZE := Vector2(1440, 780)
const VIEWPORT_MARGIN := 16.0
const TOP_BAR_RESERVE := 56.0
const TITLE_BAR_HEIGHT := 40.0
## Leave room at 1280×800 so a -150 / +120 title-bar drag is not clamped to 0.
const DRAG_SLACK := Vector2(160.0, 140.0)

const AGENT_HEADER_SPECS: Array[Dictionary] = [
	{"text": "Name", "width": 130},
	{"text": "Status", "width": 120},
	{"text": "Lvl", "width": 32},
	{"text": "Skills", "width": 150},
	{"text": "Mission", "width": 110},
	{"text": "", "width": 0, "expand": true},
]
const ROW_HEIGHT := 34

const ROSTER_FILTER_ALL := 0
const ROSTER_FILTER_AVAILABLE := 1
const ROSTER_FILTER_ON_MISSION := 2
const ROSTER_FILTER_COMPROMISED := 3
const ROSTER_FILTER_INACTIVE := 4

const STATUS_SORT_ORDER := {
	"compromised": 0,
	"on_mission": 1,
	"available": 2,
	"inactive": 3,
}

const AGENT_STOCK_PORTRAITS: PackedStringArray = [
	"res://assets/graphics/portraits/agents/agent_male.png",
	"res://assets/graphics/portraits/agents/agent_female.png",
	"res://assets/graphics/portraits/agents/agent_italian.png",
	"res://assets/graphics/portraits/agents/double_agent.png",
	"res://assets/graphics/portraits/agents/elite_spy.png",
	"res://assets/graphics/portraits/agents/visionary_scientist.png",
]
const AGENT_PORTRAIT_SLOT_FRAME := "res://assets/graphics/ui/agent_portrait_slot_frame.png"
const AGENT_PORTRAIT_USER_DIR := "user://agent_portraits"


func _ready() -> void:
	add_to_group("agent_screen")
	drag_handle = $TitleBar
	## Narrower than this clips Recruit Agent / All Categories at 1280×800.
	min_panel_size = Vector2(980, 520)
	super._ready()
	z_index = 80
	process_mode = Node.PROCESS_MODE_ALWAYS
	_apply_content_margins()
	_raise_title_chrome()
	_apply_screen_theme()
	_setup_agent_headers()
	_setup_roster_filter()
	if close_button != null:
		close_button.mouse_filter = Control.MOUSE_FILTER_STOP
		close_button.focus_mode = Control.FOCUS_NONE
		close_button.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		close_button.clip_text = false
		close_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		close_button.custom_minimum_size = Vector2(72, 28)
		close_button.size_flags_horizontal = Control.SIZE_SHRINK_END
		close_button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		if not close_button.pressed.is_connected(_on_close_pressed):
			close_button.pressed.connect(_on_close_pressed)
	if not resized.is_connected(_on_panel_resized):
		resized.connect(_on_panel_resized)
	recruit_button.pressed.connect(_on_recruit_pressed)
	recruit_button.tooltip_text = "Hire a new operative into your intelligence service."
	recruit_button.clip_text = false
	recruit_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	recruit_button.custom_minimum_size = Vector2(132, 28)
	recruit_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	if mission_category_filter != null:
		mission_category_filter.clip_text = false
		mission_category_filter.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		mission_category_filter.custom_minimum_size = Vector2(148, 28)
		mission_category_filter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if assign_mission_button != null:
		assign_mission_button.visible = false
		assign_mission_button.disabled = true
		assign_mission_button.tooltip_text = ""
	roster_filter.item_selected.connect(_on_roster_filter_changed)
	mission_category_filter.item_selected.connect(_on_mission_category_changed)
	_connect_agent_signals()
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_size_changed):
		vp.size_changed.connect(_on_viewport_size_changed)
	_center_on_viewport()
	_harden_header_fit()
	refresh_screen()
	call_deferred("_center_on_viewport")


func _apply_content_margins() -> void:
	var margin := get_node_or_null("MarginContainer") as MarginContainer
	if margin == null:
		return
	margin.offset_top = maxf(TITLE_BAR_HEIGHT, 48.0) + 6.0
	margin.grow_vertical = Control.GROW_DIRECTION_END
	margin.clip_contents = true
	margin.mouse_filter = Control.MOUSE_FILTER_STOP
	margin.add_theme_constant_override("margin_left", 26)
	margin.add_theme_constant_override("margin_right", 22)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 14)
	var main_area := get_node_or_null("MarginContainer/VBoxContainer/MainArea") as Control
	if main_area != null:
		main_area.clip_contents = true
	var detail := get_node_or_null("MarginContainer/VBoxContainer/MainArea/DetailPanel") as Control
	if detail != null:
		detail.clip_contents = true
		detail.custom_minimum_size = Vector2(220.0, 0.0)
	var intel := get_node_or_null("MarginContainer/VBoxContainer/MainArea/IntelColumn") as Control
	if intel != null:
		intel.clip_contents = true
		intel.custom_minimum_size = Vector2(220.0, 0.0)
	var effects_scroll := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/IntelColumn/NationalEffectsScroll"
	) as ScrollContainer
	if effects_scroll != null:
		PanelScroll.harden(effects_scroll, 72.0)
		effects_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		effects_scroll.clip_contents = true
		effects_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if national_effects_list != null:
		national_effects_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_layout_lists_column()


func _layout_lists_column() -> void:
	## Roster ScrollContainer + Target Countries as stacked non-overlapping sections.
	var lists := get_node_or_null("MarginContainer/VBoxContainer/MainArea/ListsColumn") as VBoxContainer
	if lists != null:
		lists.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lists.clip_contents = true
		lists.add_theme_constant_override("separation", 10)
	var agents_col := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AgentsColumn"
	) as VBoxContainer
	if agents_col != null:
		agents_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
		agents_col.size_flags_stretch_ratio = 2.4
		agents_col.clip_contents = true
		agents_col.custom_minimum_size.y = 160.0
	var agents_list := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/AgentsColumn/AgentsList"
	) as ScrollContainer
	if agents_list != null:
		PanelScroll.harden(agents_list, 180.0)
		agents_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
		agents_list.clip_contents = true
		agents_list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		agents_list.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	if agents_content != null:
		agents_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		agents_content.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var targets_col := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/TargetsColumn"
	) as VBoxContainer
	if targets_col != null:
		targets_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
		targets_col.size_flags_stretch_ratio = 1.0
		targets_col.clip_contents = true
		targets_col.custom_minimum_size.y = 140.0
	var targets_list := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/ListsColumn/TargetsColumn/TargetsList"
	) as ScrollContainer
	if targets_list != null:
		PanelScroll.harden(targets_list, 140.0)
		targets_list.size_flags_vertical = Control.SIZE_EXPAND_FILL
		targets_list.clip_contents = true
		targets_list.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		targets_list.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO


func _raise_title_chrome() -> void:
	## TitleBar is drawn after MarginContainer so Close / title stay above content
	## overflow (Play 1280×800: DetailPanel covered Close; Show: overlapped title).
	var title_bar := get_node_or_null("TitleBar") as Control
	var margin := get_node_or_null("MarginContainer") as Control
	var safe_top := maxf(TITLE_BAR_HEIGHT, 48.0)
	if margin != null:
		margin.offset_top = safe_top + 6.0
		margin.clip_contents = true
	if title_bar != null:
		title_bar.z_index = 20
		title_bar.mouse_filter = Control.MOUSE_FILTER_STOP
		title_bar.offset_bottom = safe_top
		move_child(title_bar, get_child_count() - 1)
		_pass_title_bar_chrome(title_bar)
	_raise_resize_grip()
	if title_label != null:
		title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		title_label.clip_text = true
		title_label.mouse_filter = Control.MOUSE_FILTER_PASS
		title_label.custom_minimum_size.x = 64.0
	if close_button != null:
		close_button.z_index = 21
		close_button.mouse_filter = Control.MOUSE_FILTER_STOP
		close_button.clip_text = false
		close_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		close_button.custom_minimum_size = Vector2(72, 28)
		close_button.size_flags_horizontal = Control.SIZE_SHRINK_END


func _on_viewport_size_changed() -> void:
	if user_placed:
		_on_panel_resized()
		return
	_center_on_viewport()


func _on_panel_resized() -> void:
	_raise_title_chrome()
	_layout_lists_column()
	_harden_header_fit()
	call_deferred("_relayout_agent_detail_wrap")


func _harden_header_fit() -> void:
	if recruit_button != null:
		recruit_button.clip_text = false
		recruit_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		recruit_button.custom_minimum_size = Vector2(132, 28)
	if close_button != null:
		close_button.clip_text = false
		close_button.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		close_button.custom_minimum_size = Vector2(72, 28)
	if mission_category_filter != null:
		mission_category_filter.clip_text = false
		mission_category_filter.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		mission_category_filter.custom_minimum_size = Vector2(148, 28)
	if total_agents_label != null:
		total_agents_label.clip_text = false
		total_agents_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		total_agents_label.custom_minimum_size.x = 110.0
		total_agents_label.visible = true
		total_agents_label.modulate.a = 1.0
	if available_agents_label != null:
		available_agents_label.clip_text = false
		available_agents_label.visible = true
	if on_mission_label != null:
		on_mission_label.clip_text = false
		on_mission_label.visible = true
	if compromised_label != null:
		compromised_label.clip_text = false
		compromised_label.visible = true
	if inactive_label != null:
		inactive_label.clip_text = false
		inactive_label.visible = true
	clip_contents = true


func _notification(what: int) -> void:
	super._notification(what)
	if user_placed:
		return
	if what == NOTIFICATION_WM_SIZE_CHANGED or what == NOTIFICATION_RESIZED:
		_center_on_viewport()
	if what == NOTIFICATION_VISIBILITY_CHANGED and visible:
		_center_on_viewport()


func _center_on_viewport() -> void:
	## Clamp the 1440×780 design panel into the live viewport so Close stays on-screen
	## at 1280×800 (playtester) and larger sizes. Left/top-only centering overflowed right.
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
	var max_w: float = maxf(avail.x - VIEWPORT_MARGIN * 2.0 - DRAG_SLACK.x, 640.0)
	var max_h: float = maxf(avail.y - TOP_BAR_RESERVE - VIEWPORT_MARGIN - DRAG_SLACK.y, 400.0)
	var w: float = minf(PANEL_DESIGN_SIZE.x, max_w)
	var h: float = minf(PANEL_DESIGN_SIZE.y, max_h)
	## Never lock custom_minimum_size to the fitted size — that blocked the
	## resize grip from shrinking toward min_panel_size (980).
	custom_minimum_size = min_panel_size
	size = Vector2(w, h)
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	var x: float = maxf(VIEWPORT_MARGIN, (avail.x - w) * 0.5)
	if x + w > avail.x - VIEWPORT_MARGIN:
		x = maxf(VIEWPORT_MARGIN, avail.x - w - VIEWPORT_MARGIN)
	var y: float = TOP_BAR_RESERVE
	if y + h > avail.y - VIEWPORT_MARGIN:
		y = maxf(VIEWPORT_MARGIN, avail.y - h - VIEWPORT_MARGIN)
	global_position = Vector2(x, y)
	clip_contents = true
	_raise_title_chrome()
	_harden_header_fit()
	_fitting_viewport = false


func _on_close_pressed() -> void:
	_CloseReleaseSwallow.arm_from(self)
	var vp := get_viewport()
	if vp != null:
		MapViewInput.release_gui_focus(vp)
	queue_free()


func _apply_screen_theme() -> void:
	RetrowaveTheme.style_production_screen(self)
	RetrowaveTheme.style_title(title_label, RetrowaveTheme.CYAN)
	title_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))
	title_label.modulate = Color.WHITE
	RetrowaveTheme.style_secondary_button(close_button)
	title_label.text = "Agents — %s" % country_tag
	RetrowaveTheme.style_summary_metric(total_agents_label)
	RetrowaveTheme.style_summary_metric(available_agents_label, RetrowaveTheme.SUCCESS)
	RetrowaveTheme.style_summary_metric(on_mission_label, RetrowaveTheme.CYAN)
	RetrowaveTheme.style_summary_metric(compromised_label, RetrowaveTheme.WARNING)
	RetrowaveTheme.style_summary_metric(inactive_label, RetrowaveTheme.TEXT_DIM)
	RetrowaveTheme.style_primary_button(recruit_button)
	RetrowaveTheme.style_filter_option(roster_filter)
	RetrowaveTheme.style_filter_option(mission_category_filter)
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/ListsColumn/AgentsColumn/AgentsTitle,
	)
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/ListsColumn/TargetsColumn/TargetsTitle,
	)
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/IntelColumn/IntelTitle,
		RetrowaveTheme.CYAN,
	)
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/IntelColumn/NationalEffectsTitle,
		RetrowaveTheme.WARNING,
	)
	var national_effects_title := $MarginContainer/VBoxContainer/MainArea/IntelColumn/NationalEffectsTitle
	if national_effects_title is Label:
		(national_effects_title as Label).tooltip_text = (
			"Temporary modifiers from agent missions. Open National Spirits for the full list."
		)
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/IntelColumn/RecentOpsTitle,
		RetrowaveTheme.MAGENTA,
	)
	RetrowaveTheme.style_detail_panel_flat(agent_state_banner)
	RetrowaveTheme.style_body_label(agent_state_label)
	agent_state_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/HistoryTitle,
	)
	RetrowaveTheme.style_title(
		$MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox/MissionsTitle,
	)
	RetrowaveTheme.style_detail_panel_flat($MarginContainer/VBoxContainer/MainArea/DetailPanel)
	RetrowaveTheme.style_detail_label(detail_label)
	detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	detail_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var detail_scroll := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll"
	) as ScrollContainer
	if detail_scroll != null:
		PanelScroll.harden(detail_scroll, 120.0)
		detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		detail_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		detail_scroll.clip_contents = true
	if assign_mission_button != null:
		assign_mission_button.visible = false
		assign_mission_button.disabled = true
	RetrowaveTheme.style_body_label(feedback_hint)
	feedback_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	feedback_hint.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	call_deferred("_relayout_agent_detail_wrap")


func _setup_roster_filter() -> void:
	if _roster_filters_initialized:
		return
	roster_filter.clear()
	roster_filter.add_item("All Agents")
	roster_filter.add_item("Available")
	roster_filter.add_item("On Mission")
	roster_filter.add_item("Compromised")
	roster_filter.add_item("Lost / Inactive")
	_roster_filters_initialized = true


func _setup_agent_headers() -> void:
	for child in agents_header_row.get_children():
		child.queue_free()
	var label := Label.new()
	label.text = "Roster  ·  name  ·  status / mission  ·  skills  ·  select"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_column_header(label)
	agents_header_row.add_child(label)


func _relayout_agent_detail_wrap() -> void:
	if detail_label == null:
		return
	var scroll := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll"
	) as ScrollContainer
	var w := 260.0
	if scroll != null and scroll.size.x > 40.0:
		w = maxf(scroll.size.x - 16.0, 160.0)
	detail_label.custom_minimum_size = Vector2(w, 0)
	if agent_state_label != null:
		agent_state_label.custom_minimum_size = Vector2(w, 0)
	if feedback_hint != null:
		feedback_hint.custom_minimum_size = Vector2(maxf(size.x - 80.0, 200.0), 0)


func _connect_agent_signals() -> void:
	if typeof(AgentManager) == TYPE_NIL:
		return
	for sig_name in [
		"agent_recruited",
		"agent_assigned_to_mission",
		"mission_completed",
		"agent_captured",
		"agent_killed",
	]:
		if AgentManager.has_signal(sig_name) and not AgentManager.is_connected(
			sig_name, _on_agent_state_changed
		):
			AgentManager.connect(sig_name, _on_agent_state_changed)
	if typeof(NationalModifierManager) != TYPE_NIL:
		if NationalModifierManager.has_signal("national_modifier_applied") and not NationalModifierManager.national_modifier_applied.is_connected(_on_agent_state_changed):
			NationalModifierManager.national_modifier_applied.connect(_on_agent_state_changed)
		if NationalModifierManager.has_signal("national_modifier_expired") and not NationalModifierManager.national_modifier_expired.is_connected(_on_agent_state_changed):
			NationalModifierManager.national_modifier_expired.connect(_on_agent_state_changed)


func _exit_tree() -> void:
	if typeof(AgentManager) == TYPE_NIL:
		return
	for sig_name in [
		"agent_recruited",
		"agent_assigned_to_mission",
		"mission_completed",
		"agent_captured",
		"agent_killed",
	]:
		if AgentManager.is_connected(sig_name, _on_agent_state_changed):
			AgentManager.disconnect(sig_name, _on_agent_state_changed)
	if typeof(NationalModifierManager) != TYPE_NIL:
		if NationalModifierManager.has_signal("national_modifier_applied") and NationalModifierManager.national_modifier_applied.is_connected(_on_agent_state_changed):
			NationalModifierManager.national_modifier_applied.disconnect(_on_agent_state_changed)
		if NationalModifierManager.has_signal("national_modifier_expired") and NationalModifierManager.national_modifier_expired.is_connected(_on_agent_state_changed):
			NationalModifierManager.national_modifier_expired.disconnect(_on_agent_state_changed)


func _on_agent_state_changed(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void:
	if is_inside_tree():
		_highlight_ops_pulse = true
		refresh_screen()


func _on_roster_filter_changed(_index: int) -> void:
	_populate_agents()


func _on_mission_category_changed(_index: int) -> void:
	_update_detail_panel()


func refresh_screen() -> void:
	if typeof(AgentManager) == TYPE_NIL:
		return
	current_data = AgentManager.get_agent_screen_data(country_tag, false)
	_sync_mission_category_filter()
	_update_summary_bar()
	_update_feedback_hint()
	_apply_title_attention()
	_populate_agents()
	_populate_targets()
	_populate_intel_reports()
	_populate_national_effects()
	_populate_recent_operations()
	_highlight_ops_pulse = false
	_update_detail_panel()


func _sync_mission_category_filter() -> void:
	if current_data == null:
		return
	var previous := ""
	if mission_category_filter.item_count > 0 and mission_category_filter.selected >= 0:
		previous = mission_category_filter.get_item_text(mission_category_filter.selected)

	mission_category_filter.clear()
	mission_category_filter.add_item("All Categories")
	var seen: Dictionary = {}
	for cat in current_data.mission_categories:
		var canon := UiLabels.canonical_mission_category(str(cat))
		if canon.is_empty() or seen.has(canon):
			continue
		seen[canon] = true
		mission_category_filter.add_item(UiLabels.category(canon))

	if not _mission_filters_initialized:
		mission_category_filter.select(0)
		_mission_filters_initialized = true
		return

	var pick := 0
	for i in range(mission_category_filter.item_count):
		if mission_category_filter.get_item_text(i) == previous:
			pick = i
			break
	mission_category_filter.select(pick)


func _selected_mission_category_filter() -> String:
	if mission_category_filter.selected <= 0:
		return ""
	var label := mission_category_filter.get_item_text(mission_category_filter.selected)
	return UiLabels.canonical_mission_category(label)


func _update_summary_bar() -> void:
	if current_data == null:
		return
	var roster_cap := current_data.roster_cap
	if roster_cap <= 0 and typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("get_roster_cap"):
		roster_cap = int(AgentManager.get_roster_cap(country_tag))
	var mission_cap := current_data.mission_cap
	if mission_cap <= 0 and typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("get_active_mission_cap"):
		mission_cap = int(AgentManager.get_active_mission_cap(country_tag))
	total_agents_label.text = "Roster %d/%d" % [current_data.total_agents, roster_cap]
	available_agents_label.text = "Available: %d" % current_data.available_agents
	on_mission_label.text = "Active Missions %d/%d" % [current_data.on_mission_agents, mission_cap]
	compromised_label.text = "Compromised: %d" % current_data.compromised_agents
	inactive_label.text = "Lost: %d" % current_data.inactive_agents
	total_agents_label.tooltip_text = "Hired agents vs the dynamic roster cap (nation size, era, techs, intelligence agency)."
	on_mission_label.tooltip_text = "Simultaneous deployed missions vs the dynamic operations cap."

	var at_roster_cap := roster_cap > 0 and current_data.total_agents >= roster_cap
	recruit_button.disabled = at_roster_cap
	if at_roster_cap and typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("roster_cap_tooltip"):
		recruit_button.tooltip_text = str(AgentManager.roster_cap_tooltip(country_tag))
	elif at_roster_cap:
		recruit_button.tooltip_text = "Roster full (%d/%d). Cannot hire another agent until a slot opens." % [
			current_data.total_agents, roster_cap
		]
	else:
		recruit_button.tooltip_text = "Hire a new operative into your intelligence service."

	if current_data.compromised_agents > 0:
		compromised_label.modulate = RetrowaveTheme.WARNING
	else:
		compromised_label.modulate = Color.WHITE
	if current_data.inactive_agents > 0:
		inactive_label.modulate = RetrowaveTheme.TEXT_DIM
	else:
		inactive_label.modulate = Color.WHITE


func _update_feedback_hint() -> void:
	if current_data == null:
		feedback_hint.text = ""
		return

	var parts: PackedStringArray = []
	if current_data.total_agents == 0:
		feedback_hint.text = "Recruit your first agent to begin intelligence operations."
		return

	if current_data.on_mission_agents > 0:
		parts.append("%d deployed" % current_data.on_mission_agents)
	if current_data.compromised_agents > 0:
		parts.append("%d compromised" % current_data.compromised_agents)
	if current_data.inactive_agents > 0:
		parts.append("%d lost" % current_data.inactive_agents)

	var flow := "Select an agent and target to assign a mission."
	if not _selected_agent_id.is_empty() and not _selected_target_tag.is_empty():
		flow = "Review missions below, then assign when ready."
	elif not _selected_agent_id.is_empty():
		flow = "Choose a target country to see eligible missions."

	if parts.is_empty():
		feedback_hint.text = "%s  •  %d available" % [flow, current_data.available_agents]
	else:
		feedback_hint.text = "%s  •  %s" % [" · ".join(parts), flow]


func _apply_title_attention() -> void:
	var base := "Agents — %s" % country_tag
	if current_data == null:
		title_label.text = base
		title_label.modulate = Color.WHITE
		return
	if current_data.compromised_agents > 0:
		title_label.text = "%s  •  %d agent(s) compromised" % [base, current_data.compromised_agents]
		title_label.modulate = Color(1.0, 0.82, 0.45)
	elif current_data.on_mission_agents > 0:
		title_label.text = "%s  •  %d operation(s) active" % [base, current_data.on_mission_agents]
		title_label.modulate = Color(0.75, 0.95, 1.0)
	else:
		title_label.text = base
		title_label.modulate = Color.WHITE
	title_label.add_theme_color_override("font_color", Color(0.92, 0.96, 1.0))


func _populate_agents() -> void:
	for child in agents_content.get_children():
		child.queue_free()

	if current_data == null or current_data.agents.is_empty():
		var empty := Label.new()
		empty.text = "No agents recruited. Use Recruit Agent to build your network."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(empty)
		agents_content.add_child(empty)
		_selected_agent_id = ""
		return

	var rows: Array[Dictionary] = []
	for summary in current_data.agents:
		if typeof(summary) != TYPE_DICTIONARY:
			continue
		var entry := summary as Dictionary
		if not _passes_roster_filter(entry):
			continue
		rows.append(entry)

	rows.sort_custom(_compare_agent_summaries)

	if rows.is_empty():
		var filtered_empty := Label.new()
		filtered_empty.text = "No agents match this filter."
		RetrowaveTheme.style_body_label(filtered_empty)
		agents_content.add_child(filtered_empty)
		return

	for summary in rows:
		agents_content.add_child(_create_agent_row(summary))


func _compare_agent_summaries(a: Dictionary, b: Dictionary) -> bool:
	var group_a := str(a.get("status_group", ""))
	var group_b := str(b.get("status_group", ""))
	var order_a := int(STATUS_SORT_ORDER.get(group_a, 9))
	var order_b := int(STATUS_SORT_ORDER.get(group_b, 9))
	if order_a != order_b:
		return order_a < order_b
	return str(a.get("name", "")) < str(b.get("name", ""))


func _passes_roster_filter(summary: Dictionary) -> bool:
	var group := str(summary.get("status_group", ""))
	match roster_filter.selected:
		ROSTER_FILTER_AVAILABLE:
			return group == "available"
		ROSTER_FILTER_ON_MISSION:
			return group == "on_mission"
		ROSTER_FILTER_COMPROMISED:
			return group == "compromised"
		ROSTER_FILTER_INACTIVE:
			return group == "inactive"
		_:
			return true


func _create_agent_row(summary: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	var group := str(summary.get("status_group", ""))
	var on_mission := group == "on_mission"
	panel.custom_minimum_size = Vector2(0, 64 if on_mission else 52)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var agent_id := str(summary.get("agent_id", ""))
	var selected := agent_id == _selected_agent_id
	panel.name = "AgentRow_%s" % agent_id
	panel.set_meta("agent_id", agent_id)
	panel.set_meta("selected", selected)
	panel.tooltip_text = _build_agent_row_tooltip(summary)

	if selected:
		RetrowaveTheme.style_selected_detail_panel(panel)
	else:
		RetrowaveTheme.style_detail_panel_flat(panel)
		if group == "compromised" or bool(summary.get("is_compromised", false)):
			panel.modulate = Color(1.0, 0.72, 0.55)
		elif group == "inactive" or bool(summary.get("is_inactive", false)):
			panel.modulate = Color(0.55, 0.55, 0.6)
		elif group == "on_mission":
			panel.modulate = Color(0.78, 0.92, 1.0)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 4)
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(outer)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	outer.add_child(row)

	# Portrait slot — click the 36px face (picker stays on this card).
	var apath := str(summary.get("portrait_path", ""))
	row.add_child(_make_agent_portrait_slot(agent_id, apath))
	if _portrait_picker_agent_id == agent_id and not agent_id.is_empty():
		outer.add_child(_make_agent_portrait_picker(agent_id))

	var text_col := VBoxContainer.new()
	text_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_col.add_theme_constant_override("separation", 2)
	row.add_child(text_col)

	# Headline: name + level
	var title := Label.new()
	var badge := str(summary.get("status_badge", ""))
	var name_txt := str(summary.get("name", "Agent"))
	title.text = "%s%s  ·  Lv %s" % [
		(badge + " ") if not badge.is_empty() else "",
		name_txt,
		str(summary.get("level", 1)),
	]
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_detail_label(title)
	text_col.add_child(title)

	# Major status / mission line
	var status_text := str(summary.get("status_detail", _format_status(summary))).strip_edges()
	var mission_text := str(summary.get("mission_name", "")).strip_edges()
	if not mission_text.is_empty() and float(summary.get("mission_progress", 0.0)) > 0.0:
		mission_text += "  ·  %d%%" % int(float(summary.get("mission_progress", 0.0)) * 100.0)
	var benefit := Label.new()
	if mission_text.is_empty() or mission_text.to_lower() == status_text.to_lower():
		benefit.text = status_text
	else:
		benefit.text = "%s  ·  %s" % [status_text, mission_text]
	benefit.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	benefit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_body_label(benefit)
	match group:
		"compromised":
			benefit.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
		"on_mission":
			benefit.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		"inactive":
			benefit.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		_:
			benefit.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
	text_col.add_child(benefit)

	var skills := str(summary.get("skills_text", "")).strip_edges()
	if not skills.is_empty():
		var sk := Label.new()
		sk.text = skills
		sk.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(sk)
		sk.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		text_col.add_child(sk)

	var select_btn := Button.new()
	select_btn.name = "SelectAgentButton"
	select_btn.custom_minimum_size = Vector2(88, 32)
	if selected:
		select_btn.text = "Selected"
		select_btn.tooltip_text = "This agent is selected for assignment."
		RetrowaveTheme.style_primary_button(select_btn)
	else:
		select_btn.text = "Select"
		select_btn.tooltip_text = "View missions and history for this agent."
		RetrowaveTheme.style_secondary_button(select_btn)
	select_btn.pressed.connect(_on_agent_selected.bind(agent_id))
	row.add_child(select_btn)

	if on_mission:
		var progress_row := HBoxContainer.new()
		progress_row.add_theme_constant_override("separation", 6)
		outer.add_child(progress_row)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(0, 12)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.max_value = 1.0
		bar.value = float(summary.get("mission_progress", 0.0))
		bar.show_percentage = false
		RetrowaveTheme.style_progress_bar(bar)
		progress_row.add_child(bar)
		var pct_label := Label.new()
		pct_label.text = "%d%% complete" % int(float(summary.get("mission_progress", 0.0)) * 100.0)
		RetrowaveTheme.style_body_label(pct_label)
		pct_label.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		progress_row.add_child(pct_label)

	return panel


func _badge_label(badge: String, group: String) -> Label:
	var label := Label.new()
	label.text = badge
	label.custom_minimum_size = Vector2(72, 0)
	label.clip_text = true
	RetrowaveTheme.style_row_label(label)
	match group:
		"compromised":
			label.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
		"inactive":
			label.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
		"on_mission":
			label.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		_:
			label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	return label


func _status_label(text: String, min_width: int, group: String) -> Label:
	var label := _row_label(text, min_width)
	if group == "compromised":
		label.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
	elif group == "inactive":
		label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	elif group == "on_mission":
		label.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	return label


func _format_status(summary: Dictionary) -> String:
	return str(summary.get("status_detail", str(summary.get("status", "available")).capitalize()))


func _populate_targets() -> void:
	for child in targets_content.get_children():
		child.queue_free()

	if current_data == null:
		return

	for target_tag in current_data.target_countries:
		var panel := PanelContainer.new()
		RetrowaveTheme.style_detail_panel_flat(panel)
		if str(target_tag) == _selected_target_tag:
			RetrowaveTheme.style_selected_detail_panel(panel)
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		panel.add_child(row)
		var col := VBoxContainer.new()
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 2)
		row.add_child(col)
		var title := Label.new()
		title.text = UiLabels.nation(str(target_tag))
		title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_detail_label(title)
		col.add_child(title)
		var sub := Label.new()
		var is_home := str(target_tag).strip_edges().to_upper() == country_tag.strip_edges().to_upper()
		sub.text = "[Domestic] Own nation" if is_home else "[Foreign] Rival nation"
		RetrowaveTheme.style_body_label(sub)
		sub.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		col.add_child(sub)
		var btn := Button.new()
		btn.text = "Selected" if str(target_tag) == _selected_target_tag else "Use"
		btn.custom_minimum_size = Vector2(80, 28)
		if str(target_tag) == _selected_target_tag:
			btn.tooltip_text = "Click to clear %s as the mission target." % UiLabels.nation(str(target_tag))
			RetrowaveTheme.style_primary_button(btn)
		else:
			btn.tooltip_text = "Set %s as the mission target. Eligible missions appear in the detail panel." % UiLabels.nation(str(target_tag))
			RetrowaveTheme.style_secondary_button(btn)
		btn.pressed.connect(_on_target_selected.bind(str(target_tag)))
		row.add_child(btn)
		targets_content.add_child(panel)


func _update_intel_column_titles() -> void:
	var intel_title := $MarginContainer/VBoxContainer/MainArea/IntelColumn/IntelTitle as Label
	var effects_title := $MarginContainer/VBoxContainer/MainArea/IntelColumn/NationalEffectsTitle as Label
	var ops_title := $MarginContainer/VBoxContainer/MainArea/IntelColumn/RecentOpsTitle as Label
	if intel_title != null:
		var n := current_data.intel_reports.size() if current_data else 0
		intel_title.text = "Intel Reports (%d)" % n if n > 0 else "Intel Reports"
	if effects_title != null:
		var e := _visible_national_effects().size()
		effects_title.text = "National Effects (%d)" % e if e > 0 else "National Effects"
	if ops_title != null:
		var o := current_data.recent_operations.size() if current_data else 0
		ops_title.text = "Recent Operations (%d)" % o if o > 0 else "Recent Operations"


func _populate_intel_reports() -> void:
	for child in intel_reports_content.get_children():
		child.queue_free()

	if current_data == null:
		return

	_update_intel_column_titles()

	if current_data.intel_reports.is_empty():
		var empty := Label.new()
		empty.text = "No intelligence gathered yet.\nComplete intel-category missions to populate reports."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(empty)
		intel_reports_content.add_child(empty)
		return

	for report in current_data.intel_reports:
		if typeof(report) != TYPE_DICTIONARY:
			continue
		intel_reports_content.add_child(_create_intel_report_row(report as Dictionary))


func _create_intel_report_row(report: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	RetrowaveTheme.style_detail_panel_flat(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var nation := str(report.get("target_name", report.get("target_tag", ""))).strip_edges()
	if nation.is_empty():
		nation = str(report.get("label", "Unknown"))
	panel.tooltip_text = (
		"%s intelligence on %s: %d (%s tier).\n%s"
		% [
			report.get("label", ""),
			nation,
			int(report.get("value", 0)),
			report.get("tier", ""),
			report.get("estimate_text", ""),
		]
	)

	var title := Label.new()
	title.text = "%s — %s (%s)" % [nation, report.get("label", ""), report.get("tier", "")]
	RetrowaveTheme.style_body_label(title)

	var tier := str(report.get("tier", ""))
	if tier == "High":
		title.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
	elif tier == "Moderate":
		title.add_theme_color_override("font_color", RetrowaveTheme.CYAN)

	var value_label := Label.new()
	var estimate := str(report.get("estimate_text", "")).strip_edges()
	if estimate.is_empty():
		value_label.text = "Intel strength: %d" % int(report.get("value", 0))
	else:
		value_label.text = "%s  ·  strength %d" % [estimate, int(report.get("value", 0))]
	RetrowaveTheme.style_body_label(value_label)
	value_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	box.add_child(title)
	box.add_child(value_label)
	return panel


func _populate_national_effects() -> void:
	for child in national_effects_list.get_children():
		child.queue_free()

	if current_data == null:
		return

	var visible_effects := _visible_national_effects()
	_update_intel_column_titles()

	if visible_effects.is_empty():
		var empty := Label.new()
		empty.text = "No active national modifiers."
		RetrowaveTheme.style_body_label(empty)
		empty.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		national_effects_list.add_child(empty)
	else:
		for effect in visible_effects:
			national_effects_list.add_child(_create_national_effect_chip(effect as Dictionary))

	var spirits_btn := Button.new()
	spirits_btn.text = "Open National Spirits…"
	spirits_btn.tooltip_text = "Full national spirits list, filters, and modifier tooltips."
	RetrowaveTheme.style_secondary_button(spirits_btn)
	spirits_btn.pressed.connect(_on_open_national_spirits_pressed)
	national_effects_list.add_child(spirits_btn)


func _on_open_national_spirits_pressed() -> void:
	_open_national_spirits_screen()


func _is_dev_test_effect(eff_d: Dictionary) -> bool:
	var blob := (
		str(eff_d.get("source_label", "")) + " "
		+ str(eff_d.get("name", "")) + " "
		+ str(eff_d.get("source_detail", "")) + " "
		+ str(eff_d.get("tooltip_text", "")) + " "
		+ str(eff_d.get("id", ""))
	).to_lower()
	return blob.contains("test agent boost") or blob.contains("mission test")


func _visible_national_effects() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if current_data == null:
		return out
	for eff_v in current_data.national_effects:
		if typeof(eff_v) != TYPE_DICTIONARY:
			continue
		var eff_d := eff_v as Dictionary
		if _is_dev_test_effect(eff_d):
			continue
		if not NationalModifierDisplay.row_has_visible_modifiers(eff_d):
			continue
		out.append(eff_d)
	if not out.is_empty():
		return out
	# Roster-derived fallback: active agents keep a presence chip even if a
	# 1-month NMM duration expired while they are still on the roster.
	out.append_array(_live_agent_presence_effects())
	return out


func _live_agent_presence_effects() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if current_data == null:
		return out
	var names: PackedStringArray = []
	for summary in current_data.agents:
		if typeof(summary) != TYPE_DICTIONARY:
			continue
		var group := str((summary as Dictionary).get("status_group", ""))
		if group == "available" or group == "on_mission":
			names.append(str((summary as Dictionary).get("name", "Agent")))
	if names.is_empty():
		return out
	var listed := ", ".join(names)
	if names.size() > 3:
		var shown: PackedStringArray = []
		for i in range(3):
			shown.append(names[i])
		listed = "%s + %d more" % [", ".join(shown), names.size() - 3]
	out.append({
		"source_label": "Active agents",
		"name": "Intelligence network",
		"modifier_lines": PackedStringArray(["%s on roster" % listed]),
		"remaining_months": -1,
		"tooltip_text": "Passive national effects from agents still on the roster.",
		"id": "agent_presence",
	})
	return out


func _open_national_spirits_screen() -> void:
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


func _populate_recent_operations() -> void:
	for child in recent_operations_content.get_children():
		child.queue_free()

	if current_data == null:
		return

	if current_data.recent_operations.is_empty():
		var empty := Label.new()
		empty.text = "No operations yet. Deploy agents to build the log."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(empty)
		empty.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		recent_operations_content.add_child(empty)
		return

	for op in current_data.recent_operations:
		if typeof(op) != TYPE_DICTIONARY:
			continue
		recent_operations_content.add_child(_create_operation_log_row(op as Dictionary))


func _create_national_effect_chip(row: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	RetrowaveTheme.style_detail_panel_flat(panel)
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.clip_contents = false
	panel.tooltip_text = str(row.get("tooltip_text", ""))
	if bool(row.get("is_debuff", false)):
		panel.modulate = Color(1.0, 0.82, 0.75)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_child(box)

	var text := Label.new()
	var mod_lines: Array = row.get("modifier_lines", [])
	var mod_text := str(mod_lines[0]) if mod_lines.size() > 0 else "Active"
	var months := int(row.get("remaining_months", 0))
	if months < 0:
		text.text = "%s · %s" % [row.get("source_label", "Effect"), mod_text]
	else:
		text.text = "%s · %s (%d mo)" % [row.get("source_label", "Effect"), mod_text, months]
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.clip_text = false
	RetrowaveTheme.style_body_label(text)
	if bool(row.get("is_debuff", false)):
		text.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
	else:
		text.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
	box.add_child(text)

	return panel


func _create_operation_log_row(op: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	RetrowaveTheme.style_detail_panel_flat(panel)
	panel.tooltip_text = _build_operation_tooltip(op)

	if _highlight_ops_pulse and str(op.get("outcome", "")) == "in_progress":
		panel.modulate = Color(1.1, 1.15, 1.2)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 6)
	margin.add_theme_constant_override("margin_top", 4)
	margin.add_theme_constant_override("margin_right", 6)
	margin.add_theme_constant_override("margin_bottom", 4)
	panel.add_child(margin)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	margin.add_child(box)

	var outcome := str(op.get("outcome", ""))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	box.add_child(header)

	var headline := Label.new()
	var agent_name := str(op.get("agent_name", "Agent"))
	var mission_name := str(op.get("mission_name", "Operation"))
	var target := str(op.get("target_tag", "—"))

	if outcome == "in_progress":
		headline.text = "▶ %s — %s vs %s" % [agent_name, mission_name, target]
		headline.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	else:
		var status_line := str(op.get("status_line", outcome.capitalize()))
		headline.text = "%d · %s — %s" % [int(op.get("year", 0)), agent_name, status_line]
		_colorize_outcome_label(headline, outcome)

	headline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(headline)
	header.add_child(headline)

	if outcome != "in_progress":
		header.add_child(_outcome_badge(outcome))

	var impact := str(op.get("impact_text", "")).strip_edges()
	if not impact.is_empty():
		var impact_label := Label.new()
		if outcome == "in_progress":
			impact_label.text = impact
		else:
			impact_label.text = "Impact: %s" % impact
		impact_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(impact_label)
		impact_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		box.add_child(impact_label)

	if outcome == "in_progress":
		var progress := float(op.get("progress", 0.0))
		var bar_row := HBoxContainer.new()
		bar_row.add_theme_constant_override("separation", 6)
		var bar := ProgressBar.new()
		bar.custom_minimum_size = Vector2(80, 10)
		bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		bar.max_value = 1.0
		bar.value = progress
		bar.show_percentage = false
		bar_row.add_child(bar)
		var pct := Label.new()
		pct.text = "%d%%" % int(progress * 100.0)
		RetrowaveTheme.style_body_label(pct)
		pct.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		bar_row.add_child(pct)
		box.add_child(bar_row)

	var agent_id := _resolve_agent_id_from_op(op)
	if not agent_id.is_empty():
		var view_btn := Button.new()
		view_btn.text = "View Agent"
		RetrowaveTheme.style_secondary_button(view_btn)
		view_btn.pressed.connect(_on_agent_selected.bind(agent_id))
		box.add_child(view_btn)

	return panel


func _resolve_agent_id_from_op(op: Dictionary) -> String:
	var agent_id := str(op.get("agent_id", ""))
	if not agent_id.is_empty():
		return agent_id
	return _find_agent_id_by_name(str(op.get("agent_name", "")))


func _find_agent_id_by_name(agent_name: String) -> String:
	if current_data == null or agent_name.is_empty():
		return ""
	for summary in current_data.agents:
		if typeof(summary) != TYPE_DICTIONARY:
			continue
		if str(summary.get("name", "")) == agent_name:
			return str(summary.get("agent_id", ""))
	return ""


func _outcome_badge(outcome: String) -> Label:
	var badge := Label.new()
	match outcome:
		"success":
			badge.text = "SUCCESS"
			badge.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
		"partial":
			badge.text = "PARTIAL"
			badge.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		"failure":
			badge.text = "FAILURE"
			badge.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
		_:
			badge.text = outcome.capitalize()
	RetrowaveTheme.style_body_label(badge)
	return badge


func _update_detail_panel() -> void:
	for child in missions_list.get_children():
		child.queue_free()
	for child in history_list.get_children():
		child.queue_free()
	if assign_mission_button != null:
		assign_mission_button.visible = false
		assign_mission_button.disabled = true

	if _selected_agent_id.is_empty():
		agent_state_banner.visible = false
		_hide_selected_agent_header()
		detail_label.text = "Select an agent from the roster."
		return

	var summary: Dictionary = AgentManager.get_agent_summary(_selected_agent_id)
	if summary.is_empty():
		agent_state_banner.visible = false
		_hide_selected_agent_header()
		detail_label.text = "Agent not found."
		return

	_fill_selected_agent_header(summary)

	_update_agent_state_banner(summary)
	_clear_detail_progress_bar()
	_populate_mission_history(summary)

	if str(summary.get("status_group", "")) == "on_mission":
		_add_detail_mission_progress(summary)

	var lines: PackedStringArray = [
		str(summary.get("skills_text", "")),
		"XP %d  •  %d / %d missions successful" % [
			int(summary.get("experience", 0)),
			int(summary.get("successful_missions", 0)),
			int(summary.get("missions_completed", 0)),
		],
	]
	if not str(summary.get("mission_name", "")).is_empty():
		lines.append(
			"Active: %s vs %s (%d%%)"
			% [
				summary.get("mission_name", ""),
				summary.get("assigned_target_tag", ""),
				int(float(summary.get("mission_progress", 0.0)) * 100.0),
			]
		)
		var expected := str(summary.get("active_mission_impact", "")).strip_edges()
		if not expected.is_empty():
			lines.append("On success: %s" % expected)
	detail_label.text = "\n".join(lines)
	call_deferred("_relayout_agent_detail_wrap")

	if _selected_target_tag.is_empty():
		detail_label.text += "\n\nSelect a target country to view missions."
		return

	detail_label.text += "\n\nTarget: %s" % UiLabels.nation(_selected_target_tag)
	if not str(summary.get("assigned_target_tech_name", "")).is_empty():
		detail_label.text += "\nTech target: %s" % summary.get("assigned_target_tech_name", "")
	if typeof(TechnologyManager) != TYPE_NIL:
		var tech_sum: Dictionary = TechnologyManager.get_agent_tech_summary(country_tag)
		if int(tech_sum.get("compromised_tech_count", 0)) > 0:
			detail_label.text += "\nNational compromised tech: %d" % int(
				tech_sum.get("compromised_tech_count", 0)
			)
	call_deferred("_relayout_agent_detail_wrap")

	if not bool(summary.get("can_assign_mission", false)):
		var note := Label.new()
		note.text = _unavailable_mission_message(summary)
		note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(note)
		if bool(summary.get("is_compromised", false)) or bool(summary.get("is_inactive", false)):
			note.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
		missions_list.add_child(note)
		return

	var category_filter := _selected_mission_category_filter()
	var missions: Array = AgentManager.get_eligible_missions_for_agent(
		_selected_agent_id, category_filter, _selected_target_tag
	)
	if missions.is_empty():
		var empty := Label.new()
		if category_filter.is_empty():
			empty.text = "No missions available (skill requirements not met)."
		else:
			empty.text = "No %s missions available for this agent." % category_filter.capitalize()
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(empty)
		missions_list.add_child(empty)
		return

	for mission_row in missions:
		if typeof(mission_row) != TYPE_DICTIONARY:
			continue
		missions_list.add_child(_create_mission_preview(mission_row as Dictionary))


func _clear_detail_progress_bar() -> void:
	if _detail_progress_row != null and is_instance_valid(_detail_progress_row):
		_detail_progress_row.queue_free()
	_detail_progress_row = null


func _add_detail_mission_progress(summary: Dictionary) -> void:
	var scroll_vbox := $MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox
	_detail_progress_row = HBoxContainer.new()
	_detail_progress_row.add_theme_constant_override("separation", 8)
	var bar := ProgressBar.new()
	bar.custom_minimum_size = Vector2(0, 16)
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.max_value = 1.0
	bar.value = float(summary.get("mission_progress", 0.0))
	bar.show_percentage = false
	_detail_progress_row.add_child(bar)
	var label := Label.new()
	var pct := int(float(summary.get("mission_progress", 0.0)) * 100.0)
	label.text = "Mission progress: %d%%" % pct
	RetrowaveTheme.style_body_label(label)
	label.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	_detail_progress_row.add_child(label)
	var insert_idx: int = detail_label.get_index() + 1
	scroll_vbox.add_child(_detail_progress_row)
	scroll_vbox.move_child(_detail_progress_row, insert_idx)


func _populate_mission_history(summary: Dictionary) -> void:
	var history: Variant = summary.get("mission_history", [])
	if typeof(history) != TYPE_ARRAY or (history as Array).is_empty():
		var empty := Label.new()
		empty.text = "No completed operations on record."
		RetrowaveTheme.style_body_label(empty)
		empty.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		history_list.add_child(empty)
		return

	for entry in history as Array:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		history_list.add_child(_create_history_row(entry as Dictionary))


func _update_agent_state_banner(summary: Dictionary) -> void:
	var group := str(summary.get("status_group", ""))
	if group in ["available"]:
		agent_state_banner.visible = false
		agent_state_label.text = ""
		return

	agent_state_banner.visible = true
	var text := ""

	match group:
		"compromised":
			var until_year := int(summary.get("compromised_until_year", 0))
			var years_left := int(summary.get("recovery_years_remaining", 0))
			text = (
				"COVER BLOWN\n"
				+ "%s is in hiding and cannot run operations."
				% summary.get("name", "Agent")
			)
			if until_year > 0:
				text += "\nExpected return to duty: %d (%d yr remaining)." % [until_year, years_left]
		"inactive":
			var kind := str(summary.get("inactive_kind", ""))
			if kind == "killed":
				text = (
					"KILLED IN ACTION\n"
					+ "%s was lost during a detected operation. They remain on the roster as a record of service."
					% summary.get("name", "Agent")
				)
			elif kind == "captured":
				text = (
					"CAPTURED\n"
					+ "%s was taken by the enemy. All active links to this asset are severed."
					% summary.get("name", "Agent")
				)
			else:
				text = "This agent is no longer available for operations."
		"on_mission":
			text = (
				"DEPLOYED\n"
				+ "%s is in the field. Outcomes will appear in Recent Operations when the mission resolves."
				% summary.get("name", "Agent")
			)
		_:
			text = str(summary.get("status_detail", ""))

	agent_state_label.text = text
	if group == "compromised" or group == "inactive":
		agent_state_label.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
	elif group == "on_mission":
		agent_state_label.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	else:
		agent_state_label.remove_theme_color_override("font_color")


func _unavailable_mission_message(summary: Dictionary) -> String:
	if bool(summary.get("is_compromised", false)):
		var months := int(summary.get("compromised_months_left", 0))
		if months <= 0:
			months = int(summary.get("recovery_years_remaining", 0)) * 12
		if months > 0:
			return "Agent is compromised — %d month(s) until they can be deployed again." % months
		return "Agent is compromised and cannot be deployed until recovery completes."
	if bool(summary.get("is_inactive", false)):
		match str(summary.get("inactive_kind", "")):
			"killed":
				return "This agent was killed in action and cannot be assigned missions."
			"captured":
				return "This agent was captured and is no longer operational."
		return "This agent is no longer available for operations."
	return "This agent cannot start a new mission right now."


func _create_history_row(entry: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	RetrowaveTheme.style_detail_panel_flat(panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var outcome := str(entry.get("outcome", "?"))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 6)
	box.add_child(header)

	var headline := Label.new()
	headline.text = "%d · %s vs %s" % [
		int(entry.get("year", 0)),
		entry.get("mission_name", ""),
		entry.get("target_tag", "—"),
	]
	headline.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	headline.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(headline)
	_colorize_outcome_label(headline, outcome)
	header.add_child(headline)
	header.add_child(_outcome_badge(outcome))

	var impact := str(entry.get("impact_text", "")).strip_edges()
	if not impact.is_empty():
		var impact_label := Label.new()
		impact_label.text = impact
		impact_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(impact_label)
		impact_label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		box.add_child(impact_label)

	return panel


func _build_agent_row_tooltip(summary: Dictionary) -> String:
	var lines: PackedStringArray = [
		str(summary.get("name", "Agent")),
		str(summary.get("status_detail", "")),
		"Level %d · %d missions (%d successful)" % [
			int(summary.get("level", 1)),
			int(summary.get("missions_completed", 0)),
			int(summary.get("successful_missions", 0)),
		],
		str(summary.get("skills_text", "")),
	]
	if not str(summary.get("mission_name", "")).is_empty():
		lines.append(
			"Active: %s vs %s"
			% [summary.get("mission_name", ""), summary.get("assigned_target_tag", "")]
		)
	return "\n".join(lines)


func _build_operation_tooltip(op: Dictionary) -> String:
	var lines: PackedStringArray = [
		str(op.get("mission_name", "Operation")),
		"Agent: %s" % op.get("agent_name", ""),
		"Target: %s" % op.get("target_tag", "—"),
	]
	var impact := str(op.get("impact_text", "")).strip_edges()
	if not impact.is_empty():
		lines.append("")
		lines.append(impact)
	var fate := str(op.get("agent_fate", ""))
	if not fate.is_empty():
		lines.append("Agent fate: %s" % fate.capitalize())
	return "\n".join(lines)


func _create_mission_preview(mission_row: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	RetrowaveTheme.style_detail_panel_flat(panel)
	var mission_id := str(mission_row.get("mission_id", ""))
	panel.name = "MissionCard_%s" % mission_id
	panel.set_meta("mission_id", mission_id)
	var preview: Dictionary = mission_row.get("impact_preview", {})
	if not preview.is_empty():
		panel.tooltip_text = AgentMissionImpact.format_compact_preview(preview)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var chance_pct := int(float(mission_row.get("success_chance", 0.0)) * 100.0)
	var detection := float(mission_row.get("detection_risk", 0.0))
	var risk_label := _detection_risk_label(detection)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	box.add_child(header)

	var theater := str(mission_row.get("theater", "foreign"))
	var theater_tag := str(mission_row.get("theater_tag", "")).strip_edges()
	if theater_tag.is_empty():
		theater_tag = "[Domestic]" if theater == "domestic" else "[Foreign]"
	var title := Label.new()
	title.text = "%s %s (%s) — %d%% success · %d mo" % [
		theater_tag,
		mission_row.get("name", ""),
		UiLabels.category(str(mission_row.get("category", ""))),
		chance_pct,
		int(mission_row.get("duration_months", 0)),
	]
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(title)
	header.add_child(title)
	header.add_child(risk_label)
	var assign_btn := Button.new()
	assign_btn.name = "AssignMissionCardButton"
	assign_btn.text = "Assign"
	assign_btn.custom_minimum_size = Vector2(72, 28)
	var at_mission_cap := false
	if typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("is_mission_cap_reached"):
		at_mission_cap = bool(AgentManager.is_mission_cap_reached(country_tag))
	var home := country_tag.strip_edges().to_upper()
	var target := _selected_target_tag.strip_edges().to_upper()
	var theater_mismatch := (
		(theater == "domestic" and target != home)
		or (theater == "foreign" and (target.is_empty() or target == home))
	)
	assign_btn.disabled = (
		_selected_agent_id.is_empty()
		or _selected_target_tag.is_empty()
		or mission_id.is_empty()
		or at_mission_cap
		or theater_mismatch
	)
	if at_mission_cap and typeof(AgentManager) != TYPE_NIL and AgentManager.has_method("mission_cap_tooltip"):
		assign_btn.tooltip_text = str(AgentManager.mission_cap_tooltip(country_tag))
	elif theater_mismatch:
		assign_btn.tooltip_text = (
			"This [Domestic] mission targets your own nation only."
			if theater == "domestic"
			else "This [Foreign] mission targets a foreign nation only."
		)
	else:
		assign_btn.tooltip_text = "Deploy this mission with the selected agent against %s." % UiLabels.nation(_selected_target_tag)
	RetrowaveTheme.style_primary_button(assign_btn)
	assign_btn.pressed.connect(_assign_mission_from_card.bind(mission_id))
	header.add_child(assign_btn)
	var desc := str(mission_row.get("description", "")).strip_edges()
	if not desc.is_empty():
		var desc_lbl := Label.new()
		desc_lbl.text = desc
		desc_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc_lbl.clip_text = false
		RetrowaveTheme.style_body_label(desc_lbl)
		desc_lbl.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
		# Plain-English brief sits up front, before outcome lines.
		if box.get_child_count() > 1:
			box.add_child(desc_lbl)
			box.move_child(desc_lbl, 1)
		else:
			box.add_child(desc_lbl)

	for outcome_key in ["success", "partial", "failure"]:
		var impact_key := "impact_%s" % outcome_key
		var line_text := _clean_impact_preview_line(str(mission_row.get(impact_key, "")).strip_edges())
		if line_text.is_empty():
			continue
		var prefix := "✓" if outcome_key == "success" else ("◐" if outcome_key == "partial" else "✗")
		var line := Label.new()
		line.text = "%s %s" % [prefix, line_text]
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(line)
		line.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		box.add_child(line)

	return panel


func _clean_impact_preview_line(text: String) -> String:
	var cleaned := text
	cleaned = cleaned.replace("+0.10", "+10%")
	cleaned = cleaned.replace("0.10", "10%")
	cleaned = cleaned.replace("+0.1 ", "+10% ")
	if "research speed" in cleaned.to_lower() and "10%" in cleaned and "+10% research speed" in cleaned.to_lower():
		var once := false
		var parts: PackedStringArray = []
		for chunk in cleaned.split("·"):
			var bit := chunk.strip_edges()
			if "10%" in bit and "research" in bit.to_lower():
				if once:
					continue
				once = true
			parts.append(bit)
		cleaned = " · ".join(parts)
	return cleaned


func _detection_risk_label(risk: float) -> Label:
	var label := Label.new()
	if risk >= 0.4:
		label.text = "HIGH RISK"
		label.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
	elif risk >= 0.25:
		label.text = "MED RISK"
		label.add_theme_color_override("font_color", RetrowaveTheme.MAGENTA)
	else:
		label.text = "LOW RISK"
		label.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
	RetrowaveTheme.style_body_label(label)
	return label


func _colorize_outcome_label(label: Label, outcome: String) -> void:
	match outcome:
		"success":
			label.add_theme_color_override("font_color", RetrowaveTheme.SUCCESS)
		"failure":
			label.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
		"partial":
			label.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		"in_progress":
			label.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
		_:
			label.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)


func _on_agent_selected(agent_id: String) -> void:
	_selected_agent_id = agent_id
	refresh_screen()


func _on_target_selected(target_tag: String) -> void:
	var next := target_tag.strip_edges().to_upper()
	if next == _selected_target_tag.strip_edges().to_upper():
		_selected_target_tag = ""
	else:
		_selected_target_tag = target_tag
	_populate_targets()
	_update_feedback_hint()
	_update_detail_panel()


func _on_recruit_pressed() -> void:
	if typeof(AgentManager) == TYPE_NIL:
		return
	if AgentManager.has_method("is_roster_at_cap") and bool(AgentManager.is_roster_at_cap(country_tag)):
		recruit_button.disabled = true
		if AgentManager.has_method("roster_cap_tooltip"):
			recruit_button.tooltip_text = str(AgentManager.roster_cap_tooltip(country_tag))
		return
	var agent: Agent = AgentManager.recruit_agent(country_tag)
	if agent == null:
		refresh_screen()
		return
	_selected_agent_id = agent.agent_id
	if typeof(LeaderEventUI) != TYPE_NIL:
		LeaderEventUI.post_news(
			"Agent Recruited",
			"%s has joined the %s intelligence service." % [agent.name, country_tag],
			"espionage",
		)
	refresh_screen()


func _assign_mission_from_card(mission_id: String) -> void:
	if _selected_agent_id.is_empty() or _selected_target_tag.is_empty() or mission_id.is_empty():
		return
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.mission_requires_tech_target(mission_id):
		var actor_tag := country_tag
		var agent: Agent = AgentManager.get_agent(_selected_agent_id)
		if agent != null:
			actor_tag = agent.country_tag
		TechnologyMissionTargetPopup.open_picker(
			func(picker: TechnologyMissionTargetPopup) -> void:
				picker.actor_country = actor_tag
				picker.victim_country = _selected_target_tag
				picker.agent_id = _selected_agent_id
				picker.mission_id = mission_id
				picker.target_selected.connect(
					_on_tech_target_picked.bind(mission_id),
					CONNECT_ONE_SHOT,
				),
		)
		return
	_finalize_direct_assignment(mission_id, "")


func _on_tech_target_picked(tech_id: String, mission_id: String) -> void:
	_finalize_direct_assignment(mission_id, tech_id)


func _finalize_direct_assignment(mission_id: String, tech_id: String) -> void:
	if not AgentManager.assign_agent_to_mission(
		_selected_agent_id, mission_id, _selected_target_tag, tech_id
	):
		push_warning("Could not assign mission %s" % mission_id)
		return
	if typeof(LeaderEventUI) != TYPE_NIL:
		var mission: Dictionary = AgentManager.get_mission_definition(mission_id)
		var agent_name := str(AgentManager.get_agent_summary(_selected_agent_id).get("name", _selected_agent_id))
		var extra := ""
		if not tech_id.is_empty() and typeof(TechnologyManager) != TYPE_NIL:
			extra = " targeting %s" % TechnologyManager.get_tech_display_name(tech_id)
		LeaderEventUI.post_news(
			"Mission Assigned",
			"%s began %s in %s%s." % [
				agent_name,
				mission.get("name", mission_id),
				UiLabels.nation(_selected_target_tag),
				extra,
			],
			"espionage",
		)
	refresh_screen()


func _hide_selected_agent_header() -> void:
	var header := _selected_agent_header_node()
	if header != null:
		header.visible = false


func _selected_agent_header_node() -> HBoxContainer:
	var vbox := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox"
	) as VBoxContainer
	if vbox == null:
		return null
	return vbox.get_node_or_null("SelectedAgentHeader") as HBoxContainer


func _fill_selected_agent_header(summary: Dictionary) -> void:
	var vbox := get_node_or_null(
		"MarginContainer/VBoxContainer/MainArea/DetailPanel/DetailMargin/DetailScroll/DetailVBox"
	) as VBoxContainer
	if vbox == null:
		return
	var header := vbox.get_node_or_null("SelectedAgentHeader") as HBoxContainer
	if header == null:
		header = HBoxContainer.new()
		header.name = "SelectedAgentHeader"
		header.add_theme_constant_override("separation", 10)
		vbox.add_child(header)
		vbox.move_child(header, 0)
	header.visible = true
	for child in header.get_children():
		child.queue_free()
	var agent_id := str(summary.get("agent_id", _selected_agent_id))
	var portrait := _make_agent_portrait_slot(agent_id, str(summary.get("portrait_path", "")))
	portrait.custom_minimum_size = Vector2(48, 48)
	header.add_child(portrait)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 2)
	header.add_child(col)
	var name_lbl := Label.new()
	name_lbl.name = "SelectedAgentName"
	name_lbl.text = str(summary.get("name", "Agent"))
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_title(name_lbl, RetrowaveTheme.CYAN)
	col.add_child(name_lbl)
	var lvl := Label.new()
	lvl.name = "SelectedAgentLevel"
	lvl.text = "Level %d  ·  selected" % int(summary.get("level", 1))
	RetrowaveTheme.style_body_label(lvl)
	lvl.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	col.add_child(lvl)


func _row_label(text: String, min_width: int) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size = Vector2(min_width, 0)
	label.clip_text = true
	RetrowaveTheme.style_row_label(label)
	return label


func _make_agent_portrait_slot(agent_id: String, stock_path: String) -> Control:
	var wrap := Control.new()
	wrap.custom_minimum_size = Vector2(36, 36)
	wrap.mouse_filter = Control.MOUSE_FILTER_STOP
	wrap.tooltip_text = "Click the face to change this agent's portrait."
	var face := TextureRect.new()
	face.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	face.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	face.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var tex := _load_agent_face_texture(agent_id, stock_path)
	if tex != null:
		face.texture = tex
	else:
		face.modulate = Color(0.6, 0.6, 0.7)
	wrap.add_child(face)
	if ResourceLoader.exists(AGENT_PORTRAIT_SLOT_FRAME):
		var frame := TextureRect.new()
		frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		frame.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		frame.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		frame.texture = load(AGENT_PORTRAIT_SLOT_FRAME) as Texture2D
		wrap.add_child(frame)
	wrap.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			_toggle_agent_portrait_picker(agent_id)
			wrap.accept_event()
	)
	return wrap


func _make_agent_portrait_picker(agent_id: String) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "PortraitPicker"
	RetrowaveTheme.style_detail_panel_flat(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	panel.add_child(col)
	var faces := HBoxContainer.new()
	faces.add_theme_constant_override("separation", 4)
	col.add_child(faces)
	var catalog_paths := AgentPortraitCatalog.all_stock_paths()
	var shown := 0
	for path in catalog_paths:
		if shown >= 12:
			break
		var btn := TextureButton.new()
		btn.custom_minimum_size = Vector2(32, 32)
		btn.ignore_texture_size = true
		btn.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		var tex := AgentPortraitCatalog.load_texture(path)
		if tex != null:
			btn.texture_normal = tex
		btn.tooltip_text = path.get_file().get_basename().replace("_", " ")
		btn.pressed.connect(_on_stock_portrait_picked.bind(agent_id, path))
		faces.add_child(btn)
		shown += 1
	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	col.add_child(actions)
	var import_btn := Button.new()
	import_btn.text = "Import"
	import_btn.tooltip_text = "Copy a PNG into user://agent_portraits for this agent only."
	RetrowaveTheme.style_primary_button(import_btn)
	import_btn.pressed.connect(_on_import_portrait_pressed.bind(agent_id))
	actions.add_child(import_btn)
	var reset_btn := Button.new()
	reset_btn.text = "Reset"
	reset_btn.tooltip_text = "Restore this agent's stock face. Other agents unchanged."
	RetrowaveTheme.style_secondary_button(reset_btn)
	reset_btn.pressed.connect(_on_reset_portrait_pressed.bind(agent_id))
	actions.add_child(reset_btn)
	return panel


func _toggle_agent_portrait_picker(agent_id: String) -> void:
	if agent_id.is_empty():
		return
	if _portrait_picker_agent_id == agent_id:
		_portrait_picker_agent_id = ""
	else:
		_portrait_picker_agent_id = agent_id
	_populate_agents()


func _safe_portrait_agent_id(agent_id: String) -> String:
	var re := RegEx.new()
	re.compile("[^A-Za-z0-9_-]")
	return re.sub(agent_id, "", true)


func _custom_portrait_user_path(agent_id: String) -> String:
	var sid := _safe_portrait_agent_id(agent_id)
	if sid.is_empty():
		return ""
	return "%s/%s.png" % [AGENT_PORTRAIT_USER_DIR, sid]


func _stock_sidecar_path(agent_id: String) -> String:
	var sid := _safe_portrait_agent_id(agent_id)
	if sid.is_empty():
		return ""
	return "%s/%s.stock" % [AGENT_PORTRAIT_USER_DIR, sid]


func _load_agent_face_texture(agent_id: String, stock_path: String) -> Texture2D:
	var custom := _custom_portrait_user_path(agent_id)
	if not custom.is_empty() and FileAccess.file_exists(custom):
		var img := Image.new()
		if img.load(custom) == OK and img.get_width() > 0:
			return ImageTexture.create_from_image(img)
	if not stock_path.is_empty():
		var catalog_tex := AgentPortraitCatalog.load_texture(stock_path)
		if catalog_tex != null:
			return catalog_tex
		if ResourceLoader.exists(stock_path):
			return load(stock_path) as Texture2D
	return null


func _ensure_portrait_user_dir() -> bool:
	var d := DirAccess.open("user://")
	if d == null:
		return false
	if not d.dir_exists("agent_portraits"):
		return d.make_dir("agent_portraits") == OK
	return true


func _remember_original_stock(agent_id: String, current_stock: String) -> void:
	var side := _stock_sidecar_path(agent_id)
	if side.is_empty() or FileAccess.file_exists(side):
		return
	if current_stock.is_empty() or not current_stock.begins_with("res://assets/graphics/portraits/agents/"):
		return
	if not _ensure_portrait_user_dir():
		return
	var f := FileAccess.open(side, FileAccess.WRITE)
	if f == null:
		return
	f.store_string(current_stock)
	f.close()


func _on_stock_portrait_picked(agent_id: String, stock_path: String) -> void:
	if not stock_path.begins_with("res://assets/graphics/portraits/agents/"):
		return
	if typeof(AgentManager) == TYPE_NIL:
		return
	var agent: Agent = AgentManager.get_agent(agent_id)
	if agent == null:
		return
	_remember_original_stock(agent_id, agent.portrait_path)
	agent.portrait_path = stock_path
	_delete_custom_portrait(agent_id)
	AgentManager.invalidate_agent_cache(country_tag)
	_populate_agents()


func _on_reset_portrait_pressed(agent_id: String) -> void:
	_delete_custom_portrait(agent_id)
	var side := _stock_sidecar_path(agent_id)
	if typeof(AgentManager) != TYPE_NIL:
		var agent: Agent = AgentManager.get_agent(agent_id)
		if agent != null and not side.is_empty() and FileAccess.file_exists(side):
			var orig := FileAccess.get_file_as_string(side).strip_edges()
			if orig.begins_with("res://assets/graphics/portraits/agents/"):
				agent.portrait_path = orig
		AgentManager.invalidate_agent_cache(country_tag)
	_populate_agents()


func _delete_custom_portrait(agent_id: String) -> void:
	var path := _custom_portrait_user_path(agent_id)
	if path.is_empty() or path.begins_with("res://") or not FileAccess.file_exists(path):
		return
	var abs_path := ProjectSettings.globalize_path(path).replace("\\", "/")
	var res_abs := ProjectSettings.globalize_path("res://").replace("\\", "/")
	if abs_path.begins_with(res_abs):
		return
	DirAccess.remove_absolute(abs_path)


func _on_import_portrait_pressed(agent_id: String) -> void:
	_portrait_picker_agent_id = agent_id
	if _portrait_file_dialog == null or not is_instance_valid(_portrait_file_dialog):
		_portrait_file_dialog = FileDialog.new()
		_portrait_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
		_portrait_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_portrait_file_dialog.filters = PackedStringArray(["*.png ; PNG image"])
		_portrait_file_dialog.title = "Import agent portrait (PNG → user:// only)"
		_portrait_file_dialog.use_native_dialog = true
		_portrait_file_dialog.exclusive = true
		add_child(_portrait_file_dialog)
		_portrait_file_dialog.file_selected.connect(_on_portrait_file_selected)
		_portrait_file_dialog.canceled.connect(_on_portrait_file_dialog_released)
		_portrait_file_dialog.visibility_changed.connect(_on_portrait_file_dialog_visibility)
	_portrait_file_dialog.popup_centered_ratio(0.55)


func _on_portrait_file_dialog_visibility() -> void:
	if _portrait_file_dialog != null and is_instance_valid(_portrait_file_dialog) and not _portrait_file_dialog.visible:
		_on_portrait_file_dialog_released()


func _on_portrait_file_dialog_released() -> void:
	# Esc / cancel must drop exclusive grab so the next idle Esc can open CC.
	if _portrait_file_dialog != null and is_instance_valid(_portrait_file_dialog):
		_portrait_file_dialog.exclusive = false
		_portrait_file_dialog.visible = false
	var vp_fd: Viewport = get_viewport()
	if vp_fd != null:
		vp_fd.gui_release_focus()


func _on_portrait_file_selected(src_path: String) -> void:
	var agent_id := _portrait_picker_agent_id
	if agent_id.is_empty():
		return
	if not _import_portrait_png(agent_id, src_path):
		if feedback_hint != null:
			feedback_hint.text = "Portrait import failed — PNG copies to user://agent_portraits only (never res://)."
		return
	if typeof(AgentManager) != TYPE_NIL:
		var agent: Agent = AgentManager.get_agent(agent_id)
		if agent != null:
			_remember_original_stock(agent_id, agent.portrait_path)
		AgentManager.invalidate_agent_cache(country_tag)
	_populate_agents()


func _import_portrait_png(agent_id: String, src_path: String) -> bool:
	var dest := _custom_portrait_user_path(agent_id)
	if dest.is_empty() or dest.begins_with("res://"):
		return false
	if src_path.is_empty() or not src_path.to_lower().ends_with(".png"):
		return false
	var dest_abs := ProjectSettings.globalize_path(dest).replace("\\", "/")
	var res_abs := ProjectSettings.globalize_path("res://").replace("\\", "/")
	if dest_abs.begins_with(res_abs) or "/assets/" in dest_abs:
		return false
	if not _ensure_portrait_user_dir():
		return false
	var img := Image.new()
	if img.load(src_path) != OK or img.get_width() < 1:
		return false
	var bytes := FileAccess.get_file_as_bytes(src_path)
	if bytes.size() < 8:
		return false
	var f := FileAccess.open(dest, FileAccess.WRITE)
	if f == null:
		return false
	f.store_buffer(bytes)
	f.close()
	if dest.begins_with("res://"):
		return false
	return FileAccess.file_exists(dest)
