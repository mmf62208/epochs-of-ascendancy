# scripts/ui/DiplomacyView.gd
class_name DiplomacyView
extends DraggablePanel

## Diplomacy View
##
## A lightweight central hub for diplomatic activity.
## Designed to sit alongside the Trade system and consume its excellent
## diplomacy hooks (get_offers_between, other_party_tag, trade_deal_outcome, etc.).
##
## === Future Extension Points (for Opinion / Events / Packages) ===
## - Add opinion/relations data via a future RelationsManager or NationalModifierManager queries.
##   Example hook: _populate_relations_metrics could call a new get_opinion_with() method.
##   The "Pulse" line is a natural place to surface opinion deltas.
##
## - Listen to new diplomacy event signals when they exist (e.g., on_diplomatic_event).
##   Could trigger highlights or toasts in the bilateral list.
##
## - Support "Diplomatic Packages" by grouping offers that share metadata["diplomatic_package_id"].
##   The current _add_bilateral_offer_row could be extended with package badges/grouping.
##
## - The bilateral filter row (_bilateral_filter) + _add_bilateral_filter_button pattern
##   is designed to be easily extended (e.g., "High Value Only", "Expiring Soon", "Strategic Only").
##
## - Override or extend _refresh_view() and _add_bilateral_offer_row() for richer visuals
##   (e.g., adding opinion bars per row when data becomes available).
##
## - The _pending_bilateral_filter pattern in TradeMarketView shows how external views
##   (Diplomacy, future Relations screens) can drive strong pre-filtered context.
##
## See TradeManager.gd "Future Diplomacy / Relations Layer Integration" section for the backend contract.
##
## Current scope (minimal foundation):
## - Country selector (hardcoded majors for demo)
## - Bilateral trade activity pulled live from TradeManager
## - SENT/RECEIVED + status indicators (reusing Trade patterns)
## - Easy navigation to Trade Market pre-filtered for the selected country
## - Placeholder sections for future Relations / Opinion / Events
##
## How to open:
##   var view = preload("res://scenes/ui/DiplomacyView.tscn").instantiate()
##   get_tree().root.add_child(view)
##   view.popup_centered()
##
## Integration points (already wired in TopInfoBar):
##   - TopInfoBar DiplomacyButton now opens this view.
##   - Future: MainMenu entry, hotkey, etc.
##
## Trade ↔ Diplomacy connection:
##   - Uses TradeManager.get_market_offers_display_data(..., other_party_tag)
##   - Listens to trade_deal_outcome for live refresh
##   - "View in Trade Market" button uses search "involves:TAG" pattern

const PLAYER_COUNTRY_FALLBACK := "USA"
const MAJOR_POWERS := ["USA", "GER", "SOV", "ENG", "FRA", "JAP", "ITA"]
## FIRST20-UX-WAR: always list Poland plus live land neighbours of the player.
const ALWAYS_LIST_TAGS := ["POL"]

var _player_country: String = PLAYER_COUNTRY_FALLBACK
var _selected_country: String = ""

@onready var background: ColorRect = $Background
@onready var margin: MarginContainer = $Margin
@onready var main_vbox: VBoxContainer = $Margin/MainVBox
@onready var title_label: Label = $Margin/MainVBox/TitleLabel

var country_selector: OptionButton
var player_label: Label
var bilateral_title: Label
var bilateral_filter_hbox: HBoxContainer
var offers_scroll: ScrollContainer
var lower_scroll: ScrollContainer
var offers_vbox: VBoxContainer
var relations_metrics: HBoxContainer   # Dynamically populated metrics for Relations Overview
var relations_panel: PanelContainer
var relations_lines: VBoxContainer

var _bilateral_filter: String = "ALL"  # ALL, SENT, RECEIVED

@onready var button_hbox: HBoxContainer = $Margin/MainVBox/ButtonHBox
@onready var refresh_btn: Button = $Margin/MainVBox/ButtonHBox/RefreshButton
@onready var trade_btn: Button = $Margin/MainVBox/ButtonHBox/TradeButton
@onready var close_btn: Button = $Margin/MainVBox/ButtonHBox/CloseButton

func _ready() -> void:
	set_meta("eoa_open_seq", Time.get_ticks_msec())
	_ensure_drag_title_bar()
	panel_resizable = true
	super._ready()
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	z_index = 100
	set_process_unhandled_input(true)
	RetrowaveTheme.style_popup_root(self)
	RetrowaveTheme.style_title(title_label)
	if main_vbox != null:
		main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
		main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	# Player country
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		_player_country = LeaderManager.get_player_country_tag()
	elif typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_player_country_tag_fallback"):
		_player_country = MapManager.get_player_country_tag_fallback()

	title_label.text = "Diplomacy"
	var drag_title := get_node_or_null("TitleBar/DragTitleLabel") as Label
	if drag_title != null:
		drag_title.text = "Diplomacy"
		title_label.visible = false

	_build_dynamic_ui()

	# Connect Trade signals for live updates
	if typeof(TradeManager) != TYPE_NIL:
		if not TradeManager.trade_deal_outcome.is_connected(_on_trade_outcome):
			TradeManager.trade_deal_outcome.connect(_on_trade_outcome)
	if typeof(RelationsManager) != TYPE_NIL:
		if RelationsManager.has_signal("alliance_resolved") and not RelationsManager.alliance_resolved.is_connected(_on_alliance_resolved):
			RelationsManager.alliance_resolved.connect(_on_alliance_resolved)
		if RelationsManager.has_signal("alliance_proposed") and not RelationsManager.alliance_proposed.is_connected(_on_alliance_proposed):
			RelationsManager.alliance_proposed.connect(_on_alliance_proposed)

	RetrowaveTheme.style_primary_button(refresh_btn)
	RetrowaveTheme.style_primary_button(trade_btn)
	RetrowaveTheme.style_secondary_button(close_btn)
	refresh_btn.text = "Refresh"
	trade_btn.text = "View Deals in Trade Market"
	close_btn.text = "Close"
	refresh_btn.pressed.connect(_refresh_view)
	trade_btn.pressed.connect(_open_trade_market_filtered)
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_signal("game_day_advanced"):
		if not TimeManager.game_day_advanced.is_connected(_on_justify_day_advanced):
			TimeManager.game_day_advanced.connect(_on_justify_day_advanced)
	# Space layer board — peer path next to Trade (orbital compact ledger).
	# Era-gated: 1936 scenarios must not show Space Board or other space-era options.
	if _diplomacy_space_board_allowed() and button_hbox and button_hbox.get_node_or_null("SpaceBoardButton") == null:
		var space_btn: Button = Button.new()
		space_btn.name = "SpaceBoardButton"
		space_btn.text = "Space Board"
		space_btn.pressed.connect(_open_space_layer_board)
		button_hbox.add_child(space_btn)
		button_hbox.move_child(space_btn, trade_btn.get_index() + 1)
	close_btn.pressed.connect(_on_close_pressed)

	# Default selection. A chip click can set eoa_focus_country before the window opens.
	# That meta still wins over war, chip, and the old GER/SOV fallback.
	_selected_country = _default_country()
	if has_meta("eoa_focus_country"):
		var focused := str(get_meta("eoa_focus_country")).strip_edges().to_upper()
		if not focused.is_empty():
			_selected_country = focused
	_populate_country_selector()
	_refresh_view()

	open_below_top_bar()
	call_deferred("open_below_top_bar")
	if get_tree() != null and get_tree().root != null and not get_tree().root.size_changed.is_connected(_clamp_below_top_bar):
		get_tree().root.size_changed.connect(_clamp_below_top_bar)

	# Subtle open animation
	margin.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(margin, "modulate:a", 1.0, 0.12)

## (a) current war enemy, (b) non-GER first-session chip target, (c) GER/SOV fallback.
## Germany at peace stays on SOV. The chip goal for GER is France; applying it
## here would move the peace default off SOV.
func _default_country() -> String:
	var player := str(_player_country).strip_edges().to_upper()
	if typeof(WarStateDomain) != TYPE_NIL and WarStateDomain.loop_enabled():
		var enemies: Array = WarStateDomain.enemies_of(player)
		if not enemies.is_empty():
			var foe := str(enemies[0]).strip_edges().to_upper()
			if not foe.is_empty() and foe != player:
				return foe
	if player != "GER" and typeof(PlayNextHook) != TYPE_NIL:
		var chip := PlayNextHook.chip_goal_target_tag(player)
		if not chip.is_empty() and chip != player:
			return chip
	if player != "GER":
		return "GER"
	return "SOV"


## Pre-select a nation. Safe before the window enters the tree.
func focus_country(tag: String) -> void:
	var focused := tag.strip_edges().to_upper()
	if focused.is_empty():
		return
	set_meta("eoa_focus_country", focused)
	_selected_country = focused
	if country_selector != null:
		_populate_country_selector()
		if is_inside_tree():
			_refresh_view()


func _build_dynamic_ui() -> void:
	# Player info
	player_label = Label.new()
	player_label.text = "Your Nation: " + _nation_label(_player_country)
	RetrowaveTheme.style_row_label(player_label)
	main_vbox.add_child(player_label)

	# Country selector
	var selector_hbox := HBoxContainer.new()
	selector_hbox.add_theme_constant_override("separation", 8)
	main_vbox.add_child(selector_hbox)

	var sel_label := Label.new()
	sel_label.text = "View Relations With:"
	RetrowaveTheme.style_body_label(sel_label)
	selector_hbox.add_child(sel_label)

	country_selector = OptionButton.new()
	country_selector.custom_minimum_size.x = 220
	RetrowaveTheme.style_filter_option(country_selector)
	country_selector.item_selected.connect(_on_country_selected)
	selector_hbox.add_child(country_selector)

	# FIRST20-UX-WAR: Justify/Declare must sit on the main column at 1280x800,
	# not inside LowerScroll (Play: the whole dip_actions row was unreachable).
	_build_diplomatic_actions(main_vbox)

	# Dossier sits on the main column so empty-deal collapse cannot hide it.
	relations_panel = PanelContainer.new()
	relations_panel.name = "RelationsOverview"
	RetrowaveTheme.style_detail_panel_flat(relations_panel)
	relations_panel.custom_minimum_size = Vector2(0, 110)
	relations_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.add_child(relations_panel)

	var rel_margin := MarginContainer.new()
	rel_margin.add_theme_constant_override("margin_left", 12)
	rel_margin.add_theme_constant_override("margin_right", 12)
	rel_margin.add_theme_constant_override("margin_top", 10)
	rel_margin.add_theme_constant_override("margin_bottom", 10)
	relations_panel.add_child(rel_margin)

	var rel_vbox := VBoxContainer.new()
	rel_vbox.add_theme_constant_override("separation", 6)
	rel_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rel_margin.add_child(rel_vbox)

	var rel_header := Label.new()
	rel_header.name = "RelationsHeader"
	rel_header.text = "Relations Overview"
	RetrowaveTheme.style_column_header(rel_header)
	rel_vbox.add_child(rel_header)

	relations_metrics = HBoxContainer.new()
	relations_metrics.add_theme_constant_override("separation", 16)
	rel_vbox.add_child(relations_metrics)

	relations_lines = VBoxContainer.new()
	relations_lines.name = "RelationsLines"
	relations_lines.add_theme_constant_override("separation", 4)
	rel_vbox.add_child(relations_lines)
	_refresh_relations_overview()

	# Bilateral section header
	bilateral_title = Label.new()
	bilateral_title.text = "Bilateral Trade Activity"
	RetrowaveTheme.style_column_header(bilateral_title)
	main_vbox.add_child(bilateral_title)

	# Simple filter row for bilateral offers (lightweight polish)
	bilateral_filter_hbox = HBoxContainer.new()
	bilateral_filter_hbox.add_theme_constant_override("separation", 6)
	main_vbox.add_child(bilateral_filter_hbox)

	var filter_label := Label.new()
	filter_label.text = "Show:"
	RetrowaveTheme.style_body_label(filter_label)
	bilateral_filter_hbox.add_child(filter_label)

	_add_bilateral_filter_button("All", "ALL")
	_add_bilateral_filter_button("Sent by you", "SENT")
	_add_bilateral_filter_button("Received by you", "RECEIVED")

	# Deals + overview scroll so multiple bilateral deals and long treaty text stay readable.
	lower_scroll = ScrollContainer.new()
	lower_scroll.name = "LowerScroll"
	lower_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lower_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	lower_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	lower_scroll.clip_contents = true
	lower_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	lower_scroll.custom_minimum_size = Vector2(0, 180)
	main_vbox.add_child(lower_scroll)

	var lower_vbox := VBoxContainer.new()
	lower_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower_vbox.add_theme_constant_override("separation", 10)
	lower_scroll.add_child(lower_vbox)

	# Offers list (scrollable; taller so multiple deals fit cleanly)
	offers_scroll = ScrollContainer.new()
	offers_scroll.name = "OffersScroll"
	offers_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	offers_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	offers_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	offers_scroll.custom_minimum_size.y = 0
	offers_scroll.clip_contents = true
	offers_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	lower_vbox.add_child(offers_scroll)

	offers_vbox = VBoxContainer.new()
	offers_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	offers_vbox.add_theme_constant_override("separation", 4)
	offers_scroll.add_child(offers_vbox)

	if _diplomacy_scenario_year() == 1918:
		_build_armistice_block(lower_vbox)

	# === Agent Networks Status + Diplomatic Actions
	var agent_panel := PanelContainer.new()
	RetrowaveTheme.style_detail_panel_flat(agent_panel)
	agent_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lower_vbox.add_child(agent_panel)
	var agent_vbox := VBoxContainer.new()
	agent_vbox.add_theme_constant_override("separation", 3)
	agent_panel.add_child(agent_vbox)
	var agent_header := Label.new()
	agent_header.text = "Agent Networks & Operations (Persistent Effects + Detection)"
	RetrowaveTheme.style_column_header(agent_header)
	agent_vbox.add_child(agent_header)
	var agent_status := Label.new()
	if typeof(AgentManager) != TYPE_NIL:
		var nets := AgentManager.get_networks_for_country(_player_country) if AgentManager.has_method("get_networks_for_country") else []
		var net_text := "Your active networks: %d (supply/infra sabotage + intel; daily effects via Time)" % nets.size()
		if nets.size() > 0:
			net_text += " — Focuses: " + str(nets[0].focus if nets[0].has("focus") else "mixed")
		agent_status.text = net_text
		# Detection risk surface (polish persistent detection)
		if nets.size() > 0 and "detection_risk_accumulated" in nets[0]:
			agent_status.text += " | Detection risk accum: %.1f%%" % (float(nets[0].detection_risk_accumulated) * 100)
	else:
		agent_status.text = "Agent networks: use Agents screen to establish for persistent province pressure (effects persist, detection can dismantle)."
	RetrowaveTheme.style_body_label(agent_status)
	agent_vbox.add_child(agent_status)
	var net_note := Label.new()
	net_note.text = "Networks apply daily sabotage (depot throughput down, infra chip). Counter via missions or time decay. Detection posts news + reduces strength."
	net_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(net_note)
	net_note.add_theme_color_override("font_color", Color(0.65, 0.7, 0.8))
	agent_vbox.add_child(net_note)

	# Pass 25: alliance negotiation desk (pending in/out + accept/decline).
	var nego_header := Label.new()
	nego_header.text = "Alliance negotiation"
	RetrowaveTheme.style_column_header(nego_header)
	agent_vbox.add_child(nego_header)
	var nego_status := Label.new()
	nego_status.name = "AllianceNegoStatus"
	nego_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	nego_status.add_theme_font_size_override("font_size", 11)
	RetrowaveTheme.style_body_label(nego_status)
	agent_vbox.add_child(nego_status)
	var nego_row := HBoxContainer.new()
	nego_row.name = "AllianceNegoRow"
	nego_row.add_theme_constant_override("separation", 8)
	agent_vbox.add_child(nego_row)
	_refresh_alliance_negotiation_ui(nego_status, nego_row)

	# Opinion / CRS live readout
	var opinion_label := Label.new()
	opinion_label.name = "OpinionLabel"
	opinion_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(opinion_label)
	agent_vbox.add_child(opinion_label)
	_refresh_opinion_label(opinion_label)

	# Bottom buttons (reuse existing nodes from .tscn)
	refresh_btn.text = "Refresh"
	trade_btn.text = "View Deals in Trade Market"
	close_btn.text = "Close"

func _nation_label(tag: String) -> String:
	if typeof(CampaignWarChrome) != TYPE_NIL:
		var pretty := str(CampaignWarChrome.display_name_for_tag(tag)).strip_edges()
		if not pretty.is_empty():
			return pretty
	return tag.strip_edges().to_upper()


func _build_diplomatic_actions(parent: Node) -> void:
	var dip_actions := HBoxContainer.new()
	dip_actions.name = "DipActions"
	dip_actions.add_theme_constant_override("separation", 8)
	dip_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dip_actions.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	dip_actions.custom_minimum_size = Vector2(0, 32)
	dip_actions.clip_contents = false
	parent.add_child(dip_actions)
	var guarantee_btn := Button.new()
	guarantee_btn.text = "Guarantee Independence"
	guarantee_btn.custom_minimum_size = Vector2(140, 28)
	RetrowaveTheme.style_secondary_button(guarantee_btn)
	guarantee_btn.pressed.connect(func():
		var player_g := ""
		if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
			player_g = str(LeaderManager.get_player_country_tag()).to_upper()
		var other_g := str(_selected_country).to_upper()
		# Pass 24: formal independence guarantee on RelationsManager pair policy.
		if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("set_guarantee") and not player_g.is_empty() and not other_g.is_empty():
			RelationsManager.set_guarantee(player_g, other_g, true)
		if typeof(LeaderEventUI) != TYPE_NIL:
			var other_name := _nation_label(_selected_country)
			LeaderEventUI.post_news("Diplomatic Guarantee", "You guarantee %s independence. Formal guarantee recorded — repair queue treaty scope can include them." % other_name, "diplomatic")
			LeaderEventUI.show_toast("Guarantee issued to " + other_name + " — treaty recorded.", 4.0)
	)
	dip_actions.add_child(guarantee_btn)

	var alliance_btn := Button.new()
	alliance_btn.text = "Propose Alliance"
	alliance_btn.custom_minimum_size = Vector2(120, 28)
	RetrowaveTheme.style_secondary_button(alliance_btn)
	alliance_btn.pressed.connect(_on_propose_alliance_pressed)
	dip_actions.add_child(alliance_btn)

	var intel_btn := Button.new()
	intel_btn.text = "Request Intel Share"
	intel_btn.custom_minimum_size = Vector2(120, 28)
	RetrowaveTheme.style_secondary_button(intel_btn)
	intel_btn.pressed.connect(func():
		if typeof(LeaderEventUI) != TYPE_NIL:
			var other_name := _nation_label(_selected_country)
			LeaderEventUI.show_toast("Intel request to " + other_name + " (agent networks boost success chance).", 3.0)
			LeaderEventUI.post_news("Intel Exchange", "Requesting shared intel from %s via diplomatic channel + agent support." % other_name, "espionage")
	)
	dip_actions.add_child(intel_btn)

	var justify_btn := Button.new()
	justify_btn.name = "BtnJustifyWar"
	justify_btn.focus_mode = Control.FOCUS_NONE
	justify_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	justify_btn.custom_minimum_size = Vector2(200, 28)
	justify_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	justify_btn.clip_text = false
	RetrowaveTheme.style_primary_button(justify_btn)
	justify_btn.pressed.connect(_on_justify_war_pressed)
	dip_actions.add_child(justify_btn)
	_sync_justify_button()


func listed_country_tags() -> Array:
	_refresh_player_country()
	var found: Dictionary = {}
	for tag in MAJOR_POWERS:
		found[str(tag)] = true
	if typeof(CampaignWarChrome) != TYPE_NIL:
		for tag_v in CampaignWarChrome.inspector_justify_tags(_player_country):
			var jt := str(tag_v).strip_edges().to_upper()
			if not jt.is_empty():
				found[jt] = true
	else:
		for tag in ALWAYS_LIST_TAGS:
			found[str(tag)] = true
		if typeof(WarStateDomain) != TYPE_NIL:
			for n in WarStateDomain.land_neighbours(_player_country):
				var nt := str(n).strip_edges().to_upper()
				if not nt.is_empty():
					found[nt] = true
	var keys: Array = []
	var player := str(_player_country).strip_edges().to_upper()
	for tag_v in found.keys():
		var kt := str(tag_v).strip_edges().to_upper()
		if kt.is_empty():
			continue
		if kt == player:
			continue
		if typeof(CampaignWarChrome) != TYPE_NIL and CampaignWarChrome.is_self_nation(player, kt):
			continue
		keys.append(kt)
	keys.sort()
	return keys


func _refresh_player_country() -> void:
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		var live := str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
		if not live.is_empty():
			_player_country = live
			return
	if typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_player_country_tag_fallback"):
		var fb := str(MapManager.get_player_country_tag_fallback()).strip_edges().to_upper()
		if not fb.is_empty():
			_player_country = fb


func _populate_country_selector() -> void:
	country_selector.clear()
	_refresh_player_country()
	var idx := 0
	var selected_idx := 0
	for tag_v in listed_country_tags():
		var tag := str(tag_v).strip_edges().to_upper()
		if tag == _player_country:
			continue
		if typeof(CampaignWarChrome) != TYPE_NIL and CampaignWarChrome.is_self_nation(_player_country, tag):
			continue
		country_selector.add_item(_nation_label(tag))
		country_selector.set_item_metadata(idx, tag)
		if tag == _selected_country:
			selected_idx = idx
		idx += 1
	if country_selector.item_count > 0:
		var self_sel := typeof(CampaignWarChrome) != TYPE_NIL and CampaignWarChrome.is_self_nation(_player_country, _selected_country)
		if self_sel or _selected_country == _player_country:
			_selected_country = str(country_selector.get_item_metadata(0))
			selected_idx = 0
		country_selector.selected = selected_idx


func _pid_owned_by(tag: String) -> int:
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_provinces_by_owner"):
		return -1
	var owned: Array = MapManager.get_provinces_by_owner(tag)
	owned.sort()
	for pid_v in owned:
		var pid := int(pid_v)
		var p: Province = MapManager.get_province(pid) if MapManager.has_method("get_province") else null
		if p == null or bool(p.is_sea):
			continue
		return pid
	return -1


func _sync_justify_button() -> void:
	var btn := find_child("BtnJustifyWar", true, false) as Button
	if btn == null:
		return
	_refresh_player_country()
	var player := str(_player_country).strip_edges().to_upper()
	var other := str(_selected_country).strip_edges().to_upper()
	if typeof(CampaignWarChrome) == TYPE_NIL:
		btn.visible = false
		return
	if CampaignWarChrome.is_self_nation(player, other):
		btn.visible = false
		return
	CampaignWarChrome.apply_button(btn, CampaignWarChrome.button_state_for_owner(player, other))
	if btn.text.strip_edges().begins_with("Declare war"):
		RetrowaveTheme.style_danger_button(btn)
	else:
		RetrowaveTheme.style_primary_button(btn)


func _on_justify_war_pressed() -> void:
	_refresh_player_country()
	var other := str(_selected_country).strip_edges().to_upper()
	if other.is_empty() or typeof(WarStateDomain) == TYPE_NIL:
		return
	if typeof(CampaignWarChrome) != TYPE_NIL and CampaignWarChrome.is_self_nation(_player_country, other):
		return
	var pid := _pid_owned_by(other)
	if pid <= 0:
		if typeof(LeaderEventUI) != TYPE_NIL:
			LeaderEventUI.show_toast("No province of %s to justify against" % _nation_label(other), 2.5)
		return
	if WarStateDomain.player_justify_is_ready_for(other):
		var confirm_pid := pid
		var confirm_other := other
		var confirm_script: GDScript = load("res://scripts/ui/DeclareWarConfirm.gd") as GDScript
		confirm_script.call("open", confirm_other, func() -> void:
			var declared: Dictionary = WarStateDomain.player_declare_from_province(confirm_pid)
			if typeof(LeaderEventUI) != TYPE_NIL:
				LeaderEventUI.show_toast(str(confirm_script.call("result_text", declared, confirm_other)), 2.5)
			if typeof(CampaignWarChrome) != TYPE_NIL:
				CampaignWarChrome.refresh_top_bar_war_readout()
			_sync_justify_button()
			if typeof(CampaignWarChrome) != TYPE_NIL:
				CampaignWarChrome.refresh_open_buttons()
		)
		return
	WarStateDomain.begin_player_justify_from_province(pid)
	if typeof(GameData) != TYPE_NIL and GameData.has_method("apply_war_goal_live"):
		GameData.apply_war_goal_live("justify", pid)
	if typeof(LeaderEventUI) != TYPE_NIL:
		LeaderEventUI.show_toast("Justification started", 2.5)
	_sync_justify_button()
	if typeof(CampaignWarChrome) != TYPE_NIL:
		CampaignWarChrome.refresh_open_buttons()

func _on_country_selected(_index: int) -> void:
	var meta: Variant = country_selector.get_item_metadata(_index)
	if typeof(meta) == TYPE_STRING and not str(meta).strip_edges().is_empty():
		_selected_country = str(meta).strip_edges().to_upper()
	else:
		_selected_country = country_selector.get_item_text(_index).strip_edges().to_upper()
	_refresh_view()


## Pass 25: propose alliance (negotiation — not instant treaty).
func _on_propose_alliance_pressed() -> void:
	var player_a := str(_player_country).to_upper()
	var other_a := str(_selected_country).to_upper()
	if player_a.is_empty() or other_a.is_empty():
		return
	if typeof(RelationsManager) == TYPE_NIL:
		if typeof(LeaderEventUI) != TYPE_NIL:
			LeaderEventUI.show_toast("RelationsManager unavailable", 2.5)
		return
	# Already allied?
	if RelationsManager.has_method("is_allied") and bool(RelationsManager.is_allied(player_a, other_a)):
		if typeof(LeaderEventUI) != TYPE_NIL:
			LeaderEventUI.show_toast("Already allied with " + other_a, 2.5)
		return
	# Incoming from them — offer Accept instead of new propose.
	if RelationsManager.has_method("has_pending_alliance") and RelationsManager.has_pending_alliance(other_a, player_a):
		_on_accept_alliance(other_a)
		return
	if RelationsManager.has_method("propose_alliance"):
		var res: Dictionary = RelationsManager.propose_alliance(player_a, other_a)
		var reason := str(res.get("reason", ""))
		if typeof(LeaderEventUI) != TYPE_NIL:
			if bool(res.get("ok", false)):
				if reason == "reciprocal_pending":
					LeaderEventUI.show_toast("%s already proposed to you — accept below" % other_a, 3.5)
				else:
					LeaderEventUI.post_news(
						"Alliance Proposal",
						"Alliance offer to %s is pending negotiation. AI may accept after 1–5 days based on CRS; or they can counter." % other_a,
						"diplomatic"
					)
					LeaderEventUI.show_toast("Alliance proposal to %s · pending" % other_a, 3.0)
			else:
				LeaderEventUI.show_toast("Propose failed · %s" % reason, 3.0)
	_refresh_view()


func _on_accept_alliance(from_tag: String) -> void:
	var player := str(_player_country).to_upper()
	if typeof(RelationsManager) == TYPE_NIL or not RelationsManager.has_method("accept_alliance"):
		return
	var res: Dictionary = RelationsManager.accept_alliance(player, from_tag)
	if typeof(LeaderEventUI) != TYPE_NIL:
		if bool(res.get("ok", false)):
			LeaderEventUI.post_news(
				"Alliance Treaty",
				"Mutual alliance with %s ratified after negotiation." % from_tag,
				"diplomatic"
			)
			LeaderEventUI.show_toast("Alliance with %s · formal treaty" % from_tag, 3.5)
		else:
			LeaderEventUI.show_toast("Accept failed · %s" % str(res.get("reason", "")), 3.0)
	_refresh_view()


func _on_decline_alliance(from_tag: String) -> void:
	var player := str(_player_country).to_upper()
	if typeof(RelationsManager) == TYPE_NIL or not RelationsManager.has_method("decline_alliance"):
		return
	var res: Dictionary = RelationsManager.decline_alliance(player, from_tag)
	if typeof(LeaderEventUI) != TYPE_NIL:
		if bool(res.get("ok", false)):
			LeaderEventUI.post_news("Alliance Declined", "You declined an alliance offer from %s." % from_tag, "diplomatic")
			LeaderEventUI.show_toast("Declined alliance from %s" % from_tag, 3.0)
		else:
			LeaderEventUI.show_toast("Decline failed · %s" % str(res.get("reason", "")), 2.5)
	_refresh_view()


## Pass 26/27: open free-form counter terms panel, then submit.
func _on_counter_alliance(from_tag: String) -> void:
	_open_counter_terms_dialog(from_tag)


## Pass 28: built-in counter templates (fill the free-form form).
const COUNTER_TEMPLATES: Array[Dictionary] = [
	{
		"id": "soft",
		"label": "Soft",
		"require_guarantee": false,
		"min_crs": 25.0,
		"note": "Soft counter: alliance welcome, light conditions",
	},
	{
		"id": "standard",
		"label": "Standard",
		"require_guarantee": true,
		"min_crs": 40.0,
		"note": "Standard: mutual defense + independence guarantee",
	},
	{
		"id": "hard",
		"label": "Hard",
		"require_guarantee": true,
		"min_crs": 60.0,
		"note": "Hard: high trust required + guarantee",
	},
	{
		"id": "guarantee_only",
		"label": "Guarantee",
		"require_guarantee": true,
		"min_crs": 0.0,
		"note": "Counter: alliance contingent on independence guarantee only",
	},
	{
		"id": "crs_gate",
		"label": "CRS gate",
		"require_guarantee": false,
		"min_crs": 55.0,
		"note": "CRS gate: deepen relations first, then alliance",
	},
]

const USER_COUNTER_TEMPLATES_PATH := "user://alliance_counter_templates.json"
const USER_TEMPLATE_MAX := 8


## Pass 29: load user-saved counter templates from disk.
func _load_user_counter_templates() -> Array:
	var out: Array = []
	if not FileAccess.file_exists(USER_COUNTER_TEMPLATES_PATH):
		return out
	var f := FileAccess.open(USER_COUNTER_TEMPLATES_PATH, FileAccess.READ)
	if f == null:
		return out
	var p := JSON.new()
	if p.parse(f.get_as_text()) != OK:
		return out
	if p.data is Array:
		for item in p.data:
			if item is Dictionary:
				out.append((item as Dictionary).duplicate(true))
	elif p.data is Dictionary and p.data.has("templates"):
		var arr = p.data["templates"]
		if arr is Array:
			for item in arr:
				if item is Dictionary:
					out.append((item as Dictionary).duplicate(true))
	return out


func _save_user_counter_templates(templates: Array) -> bool:
	var f := FileAccess.open(USER_COUNTER_TEMPLATES_PATH, FileAccess.WRITE)
	if f == null:
		return false
	var payload := {"version": 1, "templates": templates}
	f.store_string(JSON.stringify(payload))
	f.close()
	return true


func _add_user_counter_template(tpl: Dictionary) -> bool:
	var list := _load_user_counter_templates()
	var label := str(tpl.get("label", "Custom")).strip_edges()
	if label.is_empty():
		label = "Custom"
	tpl["label"] = label
	tpl["id"] = "user_%d" % Time.get_ticks_msec()
	tpl["user"] = true
	# Replace same label if exists.
	var replaced := false
	for i in list.size():
		if str((list[i] as Dictionary).get("label", "")) == label:
			list[i] = tpl.duplicate(true)
			replaced = true
			break
	if not replaced:
		list.append(tpl.duplicate(true))
	while list.size() > USER_TEMPLATE_MAX:
		list.pop_front()
	return _save_user_counter_templates(list)


func _delete_user_counter_template(label: String) -> bool:
	var list := _load_user_counter_templates()
	var next: Array = []
	for item in list:
		if str((item as Dictionary).get("label", "")) != label:
			next.append(item)
	return _save_user_counter_templates(next)


## Pass 30: campaign-shared templates (via RelationsManager save).
func _load_campaign_counter_templates() -> Array:
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("get_campaign_counter_templates"):
		return RelationsManager.get_campaign_counter_templates()
	return []


func _add_campaign_counter_template(tpl: Dictionary) -> bool:
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("add_campaign_counter_template"):
		tpl["campaign"] = true
		return bool(RelationsManager.add_campaign_counter_template(tpl))
	return false


func _delete_campaign_counter_template(label: String) -> bool:
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("delete_campaign_counter_template"):
		return bool(RelationsManager.delete_campaign_counter_template(label))
	return false


## Pass 27–29: free-form counter terms + built-in + user templates.
func _open_counter_terms_dialog(from_tag: String) -> void:
	var player := str(_player_country).to_upper()
	var other := from_tag.strip_edges().to_upper()
	# Reuse existing dialog if open.
	var existing := get_node_or_null("CounterTermsDialog") as Window
	if existing != null and is_instance_valid(existing):
		existing.queue_free()
	var dlg := Window.new()
	dlg.name = "CounterTermsDialog"
	dlg.title = "Counter-offer to %s" % other
	dlg.size = Vector2i(440, 420)
	dlg.unresizable = false
	dlg.transient = true
	dlg.exclusive = true
	add_child(dlg)
	RetrowaveTheme.style_popup_root(dlg)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 12)
	margin.add_theme_constant_override("margin_bottom", 12)
	dlg.add_child(margin)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	margin.add_child(v)
	var hint := Label.new()
	hint.text = "Set terms for your counter-offer. Templates fill the form; edit before send."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	RetrowaveTheme.style_body_label(hint)
	v.add_child(hint)
	# Pass 28: template chips.
	var tpl_cap := Label.new()
	tpl_cap.text = "Templates"
	tpl_cap.add_theme_font_size_override("font_size", 10)
	tpl_cap.add_theme_color_override("font_color", Color(0.7, 0.8, 0.95))
	v.add_child(tpl_cap)
	var tpl_row := HBoxContainer.new()
	tpl_row.add_theme_constant_override("separation", 4)
	v.add_child(tpl_row)
	var chk_g := CheckBox.new()
	chk_g.text = "Require independence guarantee"
	chk_g.button_pressed = true
	chk_g.focus_mode = Control.FOCUS_NONE
	v.add_child(chk_g)
	var crs_row := HBoxContainer.new()
	crs_row.add_theme_constant_override("separation", 8)
	v.add_child(crs_row)
	var crs_lbl := Label.new()
	crs_lbl.text = "Min CRS"
	crs_lbl.custom_minimum_size = Vector2(72, 0)
	RetrowaveTheme.style_body_label(crs_lbl)
	crs_row.add_child(crs_lbl)
	var crs_spin := SpinBox.new()
	crs_spin.min_value = 0.0
	crs_spin.max_value = 100.0
	crs_spin.step = 5.0
	crs_spin.value = 40.0
	crs_spin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	crs_spin.tooltip_text = "Counterparty must meet this CRS when accepting."
	crs_row.add_child(crs_spin)
	var note_lbl := Label.new()
	note_lbl.text = "Note"
	RetrowaveTheme.style_body_label(note_lbl)
	v.add_child(note_lbl)
	var note_edit := LineEdit.new()
	note_edit.placeholder_text = "e.g. mutual defense + guarantee of borders"
	note_edit.text = "Counter: alliance + terms"
	note_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_child(note_edit)
	var all_tpls: Array = []
	for bt in COUNTER_TEMPLATES:
		all_tpls.append(bt)
	for ut in _load_user_counter_templates():
		all_tpls.append(ut)
	for ct in _load_campaign_counter_templates():
		all_tpls.append(ct)
	for tpl in all_tpls:
		var tb := Button.new()
		var is_user := bool(tpl.get("user", false))
		var is_camp := bool(tpl.get("campaign", false))
		tb.text = str(tpl.get("label", tpl.get("id", "?")))
		if is_user:
			tb.text = "★ " + tb.text
		elif is_camp:
			tb.text = "◆ " + tb.text
		tb.focus_mode = Control.FOCUS_NONE
		tb.custom_minimum_size = Vector2(0, 22)
		tb.add_theme_font_size_override("font_size", 10)
		var tip := str(tpl.get("note", ""))
		if is_user:
			tip += "\n(local user · Shift+click to delete)"
		elif is_camp:
			tip += "\n(campaign save · Shift+click to delete)"
		tb.tooltip_text = tip
		RetrowaveTheme.style_secondary_button(tb)
		if is_user:
			tb.modulate = Color(1.08, 1.0, 0.85, 1.0)
		elif is_camp:
			tb.modulate = Color(0.9, 1.05, 1.1, 1.0)
		var tcopy: Dictionary = tpl.duplicate(true)
		tb.pressed.connect(func() -> void:
			if (is_user or is_camp) and Input.is_key_pressed(KEY_SHIFT):
				var lab := str(tcopy.get("label", ""))
				if is_user:
					_delete_user_counter_template(lab)
				else:
					_delete_campaign_counter_template(lab)
				if typeof(LeaderEventUI) != TYPE_NIL:
					LeaderEventUI.show_toast("Deleted template «%s»" % lab, 2.5)
				dlg.queue_free()
				_open_counter_terms_dialog(other)
				return
			chk_g.button_pressed = bool(tcopy.get("require_guarantee", false))
			crs_spin.value = float(tcopy.get("min_crs", 40.0))
			note_edit.text = str(tcopy.get("note", ""))
		)
		tpl_row.add_child(tb)
	# Pass 29/30: save current form as local or campaign template.
	var save_tpl_row := HBoxContainer.new()
	save_tpl_row.add_theme_constant_override("separation", 6)
	v.add_child(save_tpl_row)
	var name_edit := LineEdit.new()
	name_edit.placeholder_text = "Template name"
	name_edit.custom_minimum_size = Vector2(100, 0)
	name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_tpl_row.add_child(name_edit)
	var save_tpl_btn := Button.new()
	save_tpl_btn.text = "Save local"
	save_tpl_btn.focus_mode = Control.FOCUS_NONE
	save_tpl_btn.add_theme_font_size_override("font_size", 10)
	save_tpl_btn.tooltip_text = "Save to this machine (user://), max %d." % USER_TEMPLATE_MAX
	RetrowaveTheme.style_secondary_button(save_tpl_btn)
	save_tpl_btn.pressed.connect(func() -> void:
		var nm := name_edit.text.strip_edges()
		if nm.is_empty():
			nm = "Custom %.0f" % crs_spin.value
		var ok := _add_user_counter_template({
			"label": nm,
			"require_guarantee": chk_g.button_pressed,
			"min_crs": float(crs_spin.value),
			"note": note_edit.text.strip_edges(),
		})
		if typeof(LeaderEventUI) != TYPE_NIL:
			LeaderEventUI.show_toast(
				("Saved local «%s»" % nm) if ok else "Failed to save template",
				2.5
			)
		if ok:
			dlg.queue_free()
			_open_counter_terms_dialog(other)
	)
	save_tpl_row.add_child(save_tpl_btn)
	var save_camp_btn := Button.new()
	save_camp_btn.text = "Save campaign"
	save_camp_btn.focus_mode = Control.FOCUS_NONE
	save_camp_btn.add_theme_font_size_override("font_size", 10)
	save_camp_btn.tooltip_text = "Save into campaign save (shared across devices via save file)."
	RetrowaveTheme.style_secondary_button(save_camp_btn)
	save_camp_btn.modulate = Color(0.9, 1.05, 1.1, 1.0)
	save_camp_btn.pressed.connect(func() -> void:
		var nm := name_edit.text.strip_edges()
		if nm.is_empty():
			nm = "Camp %.0f" % crs_spin.value
		var ok := _add_campaign_counter_template({
			"label": nm,
			"require_guarantee": chk_g.button_pressed,
			"min_crs": float(crs_spin.value),
			"note": note_edit.text.strip_edges(),
		})
		if typeof(LeaderEventUI) != TYPE_NIL:
			LeaderEventUI.show_toast(
				("Saved campaign «%s»" % nm) if ok else "Failed to save campaign template",
				2.5
			)
		if ok:
			dlg.queue_free()
			_open_counter_terms_dialog(other)
	)
	save_tpl_row.add_child(save_camp_btn)
	var btn_row := HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 8)
	v.add_child(btn_row)
	var cancel := Button.new()
	cancel.text = "Cancel"
	cancel.focus_mode = Control.FOCUS_NONE
	RetrowaveTheme.style_secondary_button(cancel)
	cancel.pressed.connect(func() -> void:
		dlg.queue_free()
	)
	btn_row.add_child(cancel)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn_row.add_child(spacer)
	var submit := Button.new()
	submit.text = "Send counter"
	submit.focus_mode = Control.FOCUS_NONE
	RetrowaveTheme.style_secondary_button(submit)
	submit.modulate = Color(1.05, 0.95, 0.7, 1.0)
	submit.pressed.connect(func() -> void:
		_submit_counter_terms(player, other, {
			"require_guarantee": chk_g.button_pressed,
			"min_crs": float(crs_spin.value),
			"note": note_edit.text.strip_edges(),
		})
		dlg.queue_free()
	)
	btn_row.add_child(submit)
	dlg.close_requested.connect(func() -> void:
		dlg.queue_free()
	)
	dlg.popup_centered()


func _submit_counter_terms(player: String, from_tag: String, terms: Dictionary) -> void:
	if typeof(RelationsManager) == TYPE_NIL or not RelationsManager.has_method("counter_alliance_offer"):
		return
	if str(terms.get("note", "")).is_empty():
		terms["note"] = "Counter-offer"
	var res: Dictionary = RelationsManager.counter_alliance_offer(player, from_tag, terms)
	if typeof(LeaderEventUI) != TYPE_NIL:
		if bool(res.get("ok", false)):
			var g := " + guarantee" if bool(terms.get("require_guarantee", false)) else ""
			var mcrs := float(terms.get("min_crs", 0.0))
			LeaderEventUI.post_news(
				"Alliance Counter-Offer",
				"You countered %s: note «%s» · min CRS %.0f%s." % [
					from_tag, str(terms.get("note", "")), mcrs, g
				],
				"diplomatic"
			)
			LeaderEventUI.show_toast("Counter to %s · CRS≥%.0f%s" % [from_tag, mcrs, g], 3.5)
		else:
			LeaderEventUI.show_toast("Counter failed · %s" % str(res.get("reason", "")), 3.0)
	_refresh_view()


func _on_cancel_alliance(to_tag: String) -> void:
	var player := str(_player_country).to_upper()
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("cancel_alliance_proposal"):
		RelationsManager.cancel_alliance_proposal(player, to_tag)
		if typeof(LeaderEventUI) != TYPE_NIL:
			LeaderEventUI.show_toast("Withdrew alliance offer to %s" % to_tag, 2.5)
	_refresh_view()


func _refresh_opinion_label(lbl: Label) -> void:
	if lbl == null:
		return
	var other := str(_selected_country).to_upper()
	var player := str(_player_country).to_upper()
	if typeof(RelationsManager) == TYPE_NIL or other.is_empty():
		lbl.text = "Opinion: RelationsManager offline"
		return
	var crs := 0.0
	var band_lbl := "Neutral"
	var allied := false
	if RelationsManager.has_method("get_crs"):
		crs = float(RelationsManager.get_crs(player, other))
	if RelationsManager.has_method("get_band"):
		var band: Dictionary = RelationsManager.get_band(player, other)
		band_lbl = str(band.get("label", band.get("id", "Neutral")))
	if RelationsManager.has_method("is_allied"):
		allied = bool(RelationsManager.is_allied(player, other))
	lbl.text = "CRS %.0f · %s%s" % [crs, band_lbl, " · ALLIED" if allied else ""]


func _refresh_alliance_negotiation_ui(status_lbl: Label = null, row: HBoxContainer = null) -> void:
	if status_lbl == null and main_vbox != null:
		status_lbl = main_vbox.find_child("AllianceNegoStatus", true, false) as Label
	if row == null and main_vbox != null:
		row = main_vbox.find_child("AllianceNegoRow", true, false) as HBoxContainer
	if status_lbl == null:
		return
	var player := str(_player_country).to_upper()
	var other := str(_selected_country).to_upper()
	if typeof(RelationsManager) == TYPE_NIL:
		status_lbl.text = "No RelationsManager — negotiation offline."
		return
	if RelationsManager.has_method("is_allied") and bool(RelationsManager.is_allied(player, other)):
		status_lbl.text = "Formal alliance active with %s." % UiLabels.nation(other)
		if row:
			for c in row.get_children():
				c.queue_free()
		return
	var lines: PackedStringArray = PackedStringArray()
	var incoming: Array = []
	var outgoing: Array = []
	if RelationsManager.has_method("get_incoming_alliance_proposals"):
		incoming = RelationsManager.get_incoming_alliance_proposals(player)
	if RelationsManager.has_method("get_outgoing_alliance_proposals"):
		outgoing = RelationsManager.get_outgoing_alliance_proposals(player)
	var from_other := false
	var to_other := false
	for p in incoming:
		if str(p.get("from", "")) == other:
			from_other = true
			var cnote := " · COUNTER" if bool(p.get("is_counter", false)) else ""
			var gnote := " · needs guarantee" if bool(p.get("require_guarantee", false)) else ""
			lines.append("Incoming from %s · CRS %.0f (pending)%s%s" % [other, float(p.get("crs", 0.0)), cnote, gnote])
	for p in outgoing:
		if str(p.get("to", "")) == other:
			to_other = true
			var cnote2 := " · COUNTER" if bool(p.get("is_counter", false)) else ""
			lines.append("Outgoing to %s · day %d (awaiting reply)%s" % [other, int(p.get("day", 0)), cnote2])
	if lines.is_empty():
		var hist: Array = []
		if RelationsManager.has_method("get_alliance_history_between"):
			hist = RelationsManager.get_alliance_history_between(player, other)
		if not hist.is_empty():
			var last: Dictionary = hist[hist.size() - 1] as Dictionary
			var st := str(last.get("status", "")).capitalize()
			lines.append("Last alliance proposal with %s: %s. Propose Alliance to open a new negotiation." % [UiLabels.nation(other), st])
		else:
			lines.append("No pending proposal with %s. Propose Alliance to open negotiation." % UiLabels.nation(other))
	# Also summarize other pending not with selected.
	var other_in := 0
	for p in incoming:
		if str(p.get("from", "")) != other:
			other_in += 1
	if other_in > 0:
		lines.append("+%d other incoming proposal(s)" % other_in)
	status_lbl.text = "\n".join(lines)
	if row == null:
		return
	for c in row.get_children():
		c.queue_free()
	if from_other:
		var acc := Button.new()
		acc.text = "Accept %s" % other
		acc.focus_mode = Control.FOCUS_NONE
		acc.custom_minimum_size = Vector2(0, 26)
		RetrowaveTheme.style_secondary_button(acc)
		acc.modulate = Color(0.85, 1.08, 0.9, 1.0)
		acc.pressed.connect(func() -> void: _on_accept_alliance(other))
		row.add_child(acc)
		var ctr := Button.new()
		ctr.text = "Counter…"
		ctr.focus_mode = Control.FOCUS_NONE
		ctr.custom_minimum_size = Vector2(0, 26)
		ctr.tooltip_text = "Open free-form counter terms (guarantee, min CRS, note)."
		RetrowaveTheme.style_secondary_button(ctr)
		ctr.modulate = Color(1.05, 0.95, 0.7, 1.0)
		ctr.pressed.connect(func() -> void: _on_counter_alliance(other))
		row.add_child(ctr)
		var dec := Button.new()
		dec.text = "Decline"
		dec.focus_mode = Control.FOCUS_NONE
		dec.custom_minimum_size = Vector2(0, 26)
		RetrowaveTheme.style_secondary_button(dec)
		dec.pressed.connect(func() -> void: _on_decline_alliance(other))
		row.add_child(dec)
	elif to_other:
		var can := Button.new()
		can.text = "Withdraw offer"
		can.focus_mode = Control.FOCUS_NONE
		can.custom_minimum_size = Vector2(0, 26)
		RetrowaveTheme.style_secondary_button(can)
		can.pressed.connect(func() -> void: _on_cancel_alliance(other))
		row.add_child(can)
	# Accept any other incoming
	for p in incoming:
		var fr := str(p.get("from", ""))
		if fr == other or fr.is_empty():
			continue
		var acc2 := Button.new()
		acc2.text = "Accept %s" % fr
		acc2.focus_mode = Control.FOCUS_NONE
		acc2.custom_minimum_size = Vector2(0, 26)
		acc2.add_theme_font_size_override("font_size", 10)
		RetrowaveTheme.style_secondary_button(acc2)
		acc2.pressed.connect(func() -> void: _on_accept_alliance(fr))
		row.add_child(acc2)


# Lightweight helper for bilateral offer filters
func _add_bilateral_filter_button(label: String, mode: String) -> void:
	var btn := Button.new()
	btn.text = label
	btn.custom_minimum_size.x = 90
	RetrowaveTheme.style_secondary_button(btn)

	if mode == _bilateral_filter:
		RetrowaveTheme.style_primary_button(btn)

	btn.pressed.connect(func():
		_bilateral_filter = mode
		_refresh_view()
	)

	bilateral_filter_hbox.add_child(btn)

func _refresh_view() -> void:
	if _selected_country.is_empty():
		return
	_sync_justify_button()

	_refresh_relations_overview()
	bilateral_title.text = "Bilateral Trade Activity — " + _nation_label(_selected_country)
	# Pass 25: refresh negotiation + CRS readout.
	_refresh_alliance_negotiation_ui()
	if main_vbox != null:
		var op := main_vbox.find_child("OpinionLabel", true, false) as Label
		if op:
			_refresh_opinion_label(op)

	var stale_offers: Array[Node] = []
	for child in offers_vbox.get_children():
		stale_offers.append(child)
	for child in stale_offers:
		offers_vbox.remove_child(child)
		child.free()

	var offers := []
	if typeof(TradeManager) != TYPE_NIL:
		offers = TradeManager.get_market_offers_display_data(
			_player_country,
			_selected_country,
			_player_country
		)
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("get_alliance_offers_display_data"):
		for row in RelationsManager.get_alliance_offers_display_data(_player_country, _selected_country):
			offers.append(row)

	# Apply lightweight bilateral filter
	if _bilateral_filter != "ALL":
		var filtered := []
		for o in offers:
			var is_sent := str(o.get("from_tag", "")) == _player_country
			if _bilateral_filter == "SENT" and is_sent:
				filtered.append(o)
			elif _bilateral_filter == "RECEIVED" and not is_sent:
				filtered.append(o)
		offers = filtered

	if offers.is_empty():
		if offers_scroll != null:
			offers_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			offers_scroll.custom_minimum_size.y = 80
		if lower_scroll != null:
			lower_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			lower_scroll.custom_minimum_size.y = 80
		var empty := Label.new()
		empty.name = "EmptyTradeDeals"
		empty.text = "No active trade deals with %s" % UiLabels.nation(_selected_country)
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty.custom_minimum_size.y = 24
		RetrowaveTheme.style_body_label(empty)
		empty.add_theme_font_size_override("font_size", 14)
		empty.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		offers_vbox.add_child(empty)
		var propose_row := CenterContainer.new()
		propose_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var propose := Button.new()
		propose.name = "ProposeTrade"
		propose.text = "Propose trade"
		RetrowaveTheme.style_primary_button(propose)
		propose.pressed.connect(_open_trade_market_filtered)
		propose_row.add_child(propose)
		offers_vbox.add_child(propose_row)
		return
	offers_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	offers_scroll.custom_minimum_size.y = 0
	if lower_scroll != null:
		lower_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		lower_scroll.custom_minimum_size.y = 0

	# Lightweight grouping for clarity when viewing "All"
	if _bilateral_filter == "ALL":
		var sent_offers := []
		var received_offers := []

		for o in offers:
			if str(o.get("from_tag", "")) == _player_country:
				sent_offers.append(o)
			else:
				received_offers.append(o)

		if sent_offers.size() > 0:
			var sent_header := Label.new()
			sent_header.text = "Your outgoing offers"
			sent_header.add_theme_color_override("font_color", Color(0.5, 0.85, 1.0))
			RetrowaveTheme.style_body_label(sent_header)
			offers_vbox.add_child(sent_header)

			for o in sent_offers:
				_add_bilateral_offer_row(o)

		if received_offers.size() > 0:
			if sent_offers.size() > 0:
				var sep := HSeparator.new()
				sep.modulate.a = 0.3
				offers_vbox.add_child(sep)

			var recv_header := Label.new()
			recv_header.text = "Incoming offers"
			recv_header.add_theme_color_override("font_color", Color(1.0, 0.7, 0.5))
			RetrowaveTheme.style_body_label(recv_header)
			offers_vbox.add_child(recv_header)

			for o in received_offers:
				_add_bilateral_offer_row(o)
	else:
		for offer in offers:
			_add_bilateral_offer_row(offer)

	# Populate improved Relations Overview metrics
	if typeof(TradeManager) != TYPE_NIL:
		_populate_relations_metrics(_player_country, _selected_country, offers)

		# === Interdiction Feedback: Show active/suspended TradeFlows for this bilateral pair ===
		var flows := TradeManager.get_active_trade_flows_between(_player_country, _selected_country)
		if flows.size() > 0:
			var flows_label := Label.new()
			var active_count := 0
			var suspended_count := 0
			for f in flows:
				if f.active:
					active_count += 1
				else:
					suspended_count += 1

			var text := "Active Trade Flows: %d" % active_count
			if suspended_count > 0:
				text += "  |  Suspended: %d" % suspended_count
				flows_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
			else:
				flows_label.add_theme_color_override("font_color", Color(0.4, 0.85, 0.6))

			# Show convoy protection from full regional control (trade/convoy wiring)
			if flows.size() > 0:
				var tf = flows[0]
				if tf.total_lost_to_interdiction > 0.01 or tf.metadata.has("regional_convoy_protection"):
					text += " | prot: %.0f%% lost: %.1f" % [100.0 * float(tf.metadata.get("regional_convoy_protection", 0.0)), tf.total_lost_to_interdiction]

			flows_label.text = text
			RetrowaveTheme.style_body_label(flows_label)
			relations_metrics.add_child(flows_label)
	else:
		_clear_relations_metrics()
		var fallback := Label.new()
		fallback.text = "Relations data unavailable"
		RetrowaveTheme.style_body_label(fallback)
		relations_metrics.add_child(fallback)

func _add_bilateral_offer_row(offer_data: Dictionary) -> void:
	var panel := PanelContainer.new()

	var from_tag := str(offer_data.get("from_tag", ""))
	var to_tag := str(offer_data.get("to_tag", ""))
	var is_from_me := from_tag == _player_country

	# Visual distinction: tint panels based on direction from player's perspective
	if is_from_me:
		# Outgoing / SENT — slight cyan tint
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.12, 0.18, 0.22, 0.92)
		style.border_color = Color(0.3, 0.65, 0.85)
		style.set_border_width_all(1)
		style.set_corner_radius_all(4)
		panel.add_theme_stylebox_override("panel", style)
	else:
		# Incoming / RECEIVED — warmer tint
		var style := StyleBoxFlat.new()
		style.bg_color = Color(0.18, 0.14, 0.12, 0.92)
		style.border_color = Color(0.85, 0.55, 0.35)
		style.set_border_width_all(1)
		style.set_corner_radius_all(4)
		panel.add_theme_stylebox_override("panel", style)

	var content := HBoxContainer.new()
	content.add_theme_constant_override("separation", 12)
	panel.add_child(content)

	# Left: Direction + status
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 2)
	content.add_child(left)

	var dir_label := Label.new()
	dir_label.text = ("You → " + to_tag) if is_from_me else (from_tag + " → You")
	RetrowaveTheme.style_row_label(dir_label)
	left.add_child(dir_label)

	# Role badge (SENT / RECEIVED)
	var role := "SENT" if is_from_me else "RECEIVED"
	var badge := Label.new()
	badge.text = "[" + role + "]"
	if role == "SENT":
		badge.add_theme_color_override("font_color", Color(0.5, 0.85, 1.0))
	else:
		badge.add_theme_color_override("font_color", Color(1.0, 0.7, 0.5))
	RetrowaveTheme.style_body_label(badge)
	left.add_child(badge)

	# Status (reuse logic from TradeMarketView)
	var status := str(offer_data.get("status", ""))
	if status != "PROPOSED":
		var s_label := Label.new()
		s_label.text = "• " + status.capitalize()
		if status == "ACCEPTED":
			s_label.add_theme_color_override("font_color", Color(0.4, 0.95, 0.6))
		elif status == "REJECTED":
			s_label.add_theme_color_override("font_color", Color(0.95, 0.55, 0.55))
		else:
			s_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
		RetrowaveTheme.style_body_label(s_label)
		left.add_child(s_label)

	# Expiry warning (lightweight improvement for clarity)
	var expires := int(offer_data.get("expires_turn", -1))
	if expires > 0:
		# Simple heuristic: warn if expires soon (within ~2 turns of typical game pace)
		var exp_label := Label.new()
		exp_label.text = "Expires turn " + str(expires)
		if expires <= 1940:  # rough "soon" threshold for demo
			exp_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		RetrowaveTheme.style_body_label(exp_label)
		left.add_child(exp_label)

	# Center: Items summary
	var center := VBoxContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_child(center)

	var items_label := Label.new()
	var offered := _summarize_items(offer_data.get("offered", []))
	var requested := _summarize_items(offer_data.get("requested", []))
	items_label.text = offered + "  →  " + requested
	RetrowaveTheme.style_row_label(items_label)
	center.add_child(items_label)

	var fairness: Dictionary = offer_data.get("fairness", {})
	if not fairness.is_empty():
		var f_label := Label.new()
		var score := float(fairness.get("score", 1.0))
		f_label.text = "Fairness: %.2f" % score
		if score > 1.15:
			f_label.add_theme_color_override("font_color", Color(0.4, 1.0, 0.6))
		elif score < 0.9:
			f_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.55))
		RetrowaveTheme.style_body_label(f_label)
		center.add_child(f_label)

	# Right: Actions
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation", 4)
	content.add_child(actions)

	var details_btn := Button.new()
	details_btn.text = "Details"
	details_btn.custom_minimum_size.x = 70
	RetrowaveTheme.style_secondary_button(details_btn)
	details_btn.pressed.connect(_on_offer_details.bind(offer_data.get("id", "")))
	actions.add_child(details_btn)

	# Quick action: Jump to Trade Market filtered for this bilateral pair
	var market_btn := Button.new()
	market_btn.text = "Market"
	market_btn.custom_minimum_size.x = 60
	RetrowaveTheme.style_secondary_button(market_btn)
	market_btn.pressed.connect(_open_trade_market_for_country.bind(_selected_country))
	actions.add_child(market_btn)

	offers_vbox.add_child(panel)

	# Thin separator
	var sep := HSeparator.new()
	sep.modulate.a = 0.25
	offers_vbox.add_child(sep)

func _summarize_items(items: Array) -> String:
	if items.is_empty():
		return "Nothing"
	var first: Dictionary = items[0]
	var name := str(first.get("display_short", first.get("id", "?")))
	if items.size() > 1:
		return name + " +" + str(items.size() - 1)
	return name

# === Relations Overview Helpers (lightweight, Trade-driven) ===
func _clear_relations_metrics() -> void:
	if relations_metrics:
		for child in relations_metrics.get_children():
			child.queue_free()

func _populate_relations_metrics(player_tag: String, other_tag: String, current_offers: Array) -> void:
	_clear_relations_metrics()

	if typeof(TradeManager) == TYPE_NIL:
		return

	var summary := TradeManager.get_diplomatic_summary_with(player_tag, other_tag)

	# Metric 1: Active Deals
	var deals_label := Label.new()
	deals_label.text = "Active Deals: %d" % summary.get("active_offers", 0)
	RetrowaveTheme.style_row_label(deals_label)
	relations_metrics.add_child(deals_label)

	# Metric 2: Direction
	var dir_label := Label.new()
	dir_label.text = "You sent: %d  |  Received: %d" % [
		summary.get("sent_by_player", 0),
		summary.get("received_by_player", 0)
	]
	RetrowaveTheme.style_body_label(dir_label)
	relations_metrics.add_child(dir_label)

	# Metric 3: Diplomatic Activity (counters as engagement signal)
	var counter_count := 0
	for o in current_offers:
		if o.get("metadata", {}).get("is_counter", false):
			counter_count += 1

	var activity_label := Label.new()
	if counter_count > 0:
		activity_label.text = "Recent diplomatic engagement: %d counters" % counter_count
		activity_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.4))
	else:
		activity_label.text = "Steady diplomatic channel"
		activity_label.add_theme_color_override("font_color", Color(0.6, 0.85, 0.7))
	RetrowaveTheme.style_body_label(activity_label)
	relations_metrics.add_child(activity_label)

	# Metric 4: Simple Activity Level (lightweight heuristic)
	var total_activity: int = int(summary.get("active_offers", 0)) + counter_count
	var level_label := Label.new()
	var level_text := ""
	var level_color := Color(0.7, 0.75, 0.85)

	if total_activity >= 5:
		level_text = "High diplomatic activity"
		level_color = Color(0.4, 1.0, 0.6)
	elif total_activity >= 2:
		level_text = "Moderate diplomatic activity"
		level_color = Color(1.0, 0.9, 0.5)
	else:
		level_text = "Low diplomatic activity"

	level_label.text = level_text
	level_label.add_theme_color_override("font_color", level_color)
	RetrowaveTheme.style_body_label(level_label)
	relations_metrics.add_child(level_label)

	# Metric 5: Strategic Items in play (lightweight, high-value context)
	var strategic_count := 0
	for o in current_offers:
		for item in o.get("offered", []) + o.get("requested", []):
			var itype := str(item.get("type", ""))
			if itype in ["PROVINCE", "DESIGN"]:
				strategic_count += 1

	if strategic_count > 0:
		var strat_label := Label.new()
		strat_label.text = "Strategic items involved: %d" % strategic_count
		strat_label.add_theme_color_override("font_color", Color(0.9, 0.7, 0.4))
		RetrowaveTheme.style_body_label(strat_label)
		relations_metrics.add_child(strat_label)

	# New lightweight metric: Expiring Soon
	var expiring_soon := 0
	for o in current_offers:
		var exp := int(o.get("expires_turn", -1))
		if exp > 0 and exp <= 1942:  # rough "soon" threshold for the era
			expiring_soon += 1

	if expiring_soon > 0:
		var exp_label := Label.new()
		exp_label.text = "Expiring soon: %d" % expiring_soon
		exp_label.add_theme_color_override("font_color", Color(1.0, 0.6, 0.4))
		RetrowaveTheme.style_body_label(exp_label)
		relations_metrics.add_child(exp_label)

	# Relationship Pulse (lightweight textual summary) - made more prominent
	var pulse_label := Label.new()
	var pulse_text := ""
	var pulse_color := Color(0.7, 0.75, 0.85)

	if total_activity >= 5 or counter_count >= 2:
		pulse_text = "Active diplomatic channel with recent engagement"
		pulse_color = Color(0.4, 1.0, 0.7)
	elif total_activity >= 2:
		pulse_text = "Steady bilateral relationship"
		pulse_color = Color(0.7, 0.85, 0.7)
	else:
		pulse_text = "Low current diplomatic activity"

	pulse_label.text = "● Pulse: " + pulse_text
	pulse_label.add_theme_color_override("font_color", pulse_color)
	RetrowaveTheme.style_body_label(pulse_label)
	relations_metrics.add_child(pulse_label)

func _on_offer_details(offer_id: String) -> void:
	if typeof(TradeManager) != TYPE_NIL and not offer_id.is_empty():
		TradeManager.request_offer_details(offer_id, _player_country)

func _open_trade_market_filtered() -> void:
	_open_trade_market_for_country(_selected_country)

func _open_trade_market_for_country(country: String) -> void:
	if country.is_empty():
		return

	var packed := load("res://scenes/ui/TradeMarketView.tscn")
	if packed:
		var view = packed.instantiate()
		get_tree().root.add_child(view)
		if view.has_method("show_market"):
			view.show_market("PUBLIC", country)
		else:
			view.popup_centered(Vector2i(1100, 700))
	else:
		if typeof(LeaderEventUI) != TYPE_NIL:
			LeaderEventUI.show_toast("Trade Market not available.", 2.0, true)


func _open_space_layer_board() -> void:
	var existing := get_tree().root.get_node_or_null("SpaceLayerBoardView")
	if existing != null:
		if existing is Window:
			existing.hide()
		existing.call_deferred("queue_free")
	var script = load("res://scripts/ui/SpaceLayerBoardView.gd")
	if script == null:
		if typeof(LeaderEventUI) != TYPE_NIL:
			LeaderEventUI.show_toast("Space board not available.", 2.0, true)
		return
	var view = script.new()
	view.name = "SpaceLayerBoardView"
	get_tree().root.add_child(view)
	var tag := _player_country if not _player_country.is_empty() else "USA"
	if view.has_method("show_board"):
		view.show_board(tag)
	elif view is Window:
		(view as Window).popup_centered()

func _on_trade_outcome(offer_id: String, from: String, to: String, _status: int, _vis, _meta) -> void:
	# Refresh if this deal involves the currently viewed bilateral pair
	if _selected_country.is_empty():
		return
	if from == _selected_country or to == _selected_country or from == _player_country or to == _player_country:
		_refresh_view()


func _on_alliance_proposed(from_tag: String, to_tag: String, _proposal: Dictionary) -> void:
	if _touches_diplomacy_pair(from_tag, to_tag):
		_refresh_view()


func _on_alliance_resolved(from_tag: String, to_tag: String, _accepted: bool, _proposal: Dictionary) -> void:
	if _touches_diplomacy_pair(from_tag, to_tag):
		_refresh_view()


func _touches_diplomacy_pair(from_tag: String, to_tag: String) -> bool:
	var fr := from_tag.strip_edges().to_upper()
	var to := to_tag.strip_edges().to_upper()
	var player := str(_player_country).to_upper()
	var other := str(_selected_country).to_upper()
	if fr.is_empty() and to.is_empty():
		return false
	if player.is_empty():
		return true
	return fr == player or to == player or fr == other or to == other

func _on_close_pressed() -> void:
	close_screen()


func close_screen() -> void:
	if is_queued_for_deletion():
		return
	_close_diplomacy()


func _on_justify_day_advanced(_year: int, _month: int, _day: int) -> void:
	_sync_justify_button()
	_refresh_relations_overview()


func _exit_tree() -> void:
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_signal("game_day_advanced"):
		if TimeManager.game_day_advanced.is_connected(_on_justify_day_advanced):
			TimeManager.game_day_advanced.disconnect(_on_justify_day_advanced)


func _input(event: InputEvent) -> void:
	_close_from_cancel(event)


func _unhandled_input(event: InputEvent) -> void:
	_close_from_cancel(event)


func _close_from_cancel(event: InputEvent) -> void:
	if not _is_diplomacy_cancel(event):
		return
	if is_queued_for_deletion():
		return
	# A hidden leftover must not eat Esc. Play mid-war: four presses and no
	# EOA_LIVE_ESC while Menu still opened Paused. Window has no
	# is_visible_in_tree(); `visible` plus hidden CanvasItem parents is the check.
	# Releasing focus lets the next key hit the root viewport.
	if not _diplomacy_window_is_showing():
		var tree := get_tree()
		if tree != null and tree.root is Window:
			(tree.root as Window).grab_focus()
		var vp_hidden := get_viewport()
		if vp_hidden != null:
			vp_hidden.gui_release_focus()
		return
	hide()
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
	close_screen()


func _diplomacy_window_is_showing() -> bool:
	if not is_inside_tree() or not visible:
		return false
	var parent := get_parent()
	while parent != null:
		if parent is CanvasItem and not (parent as CanvasItem).is_visible_in_tree():
			return false
		parent = parent.get_parent()
	return true


func _is_diplomacy_cancel(event: InputEvent) -> bool:
	if event == null or not event.is_pressed() or event.is_echo():
		return false
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE or key.key_label == KEY_ESCAPE:
			return true
	return event.is_action_pressed("ui_cancel")


func _diplomacy_scenario_year() -> int:
	if typeof(TimeManager) != TYPE_NIL and "current_year" in TimeManager:
		return int(TimeManager.current_year)
	return 1936


func _diplomacy_space_board_allowed() -> bool:
	var yr := _diplomacy_scenario_year()
	if yr >= 1957:
		return true
	var tag := str(_player_country).strip_edges().to_upper()
	if typeof(SpaceLayerManager) != TYPE_NIL and SpaceLayerManager.has_method("is_space_unlocked"):
		if bool(SpaceLayerManager.is_space_unlocked(tag)):
			return true
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_method("is_tech_completed"):
		for tid in ["rocketry_1955", "orbital_rocketry", "space_program", "satellite_launch"]:
			if bool(TechnologyManager.is_tech_completed(tag, tid)):
				return true
	return false


func _peace_conference_is_live() -> bool:
	if _diplomacy_scenario_year() != 1918:
		return false
	if typeof(GameData) == TYPE_NIL or not GameData.has_method("get_peace_state"):
		return false
	var ps: Dictionary = GameData.get_peace_state()
	if bool(ps.get("conference_1918_completed", false)):
		return false
	if bool(ps.get("conference_open", false)):
		return true
	return int(ps.get("conference_day", -1)) >= 0


func _refresh_relations_overview() -> void:
	if relations_panel == null or relations_lines == null:
		return
	for child in relations_lines.get_children():
		child.queue_free()
	var lines := _relations_overview_lines()
	if lines.is_empty():
		relations_panel.visible = false
		return
	relations_panel.visible = true
	for line in lines:
		var lab := Label.new()
		lab.text = line
		lab.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		RetrowaveTheme.style_body_label(lab)
		relations_lines.add_child(lab)


func _relations_overview_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	var other := str(_selected_country).strip_edges().to_upper()
	var player := str(_player_country).strip_edges().to_upper()
	if other.is_empty() or player.is_empty():
		return lines
	var allied := false
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("is_allied"):
		allied = bool(RelationsManager.is_allied(player, other))
	lines.append("Alliance: %s" % ("yes" if allied else "none"))
	var guaranteed := false
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("has_guarantee"):
		guaranteed = (
			bool(RelationsManager.has_guarantee(player, other))
			or bool(RelationsManager.has_guarantee(other, player))
		)
	lines.append("Guarantee: %s" % ("yes" if guaranteed else "no"))
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("get_crs"):
		var crs := float(RelationsManager.get_crs(player, other))
		var band := "Neutral"
		if RelationsManager.has_method("get_band"):
			var info: Dictionary = RelationsManager.get_band(player, other)
			band = str(info.get("label", info.get("id", band)))
		lines.append("Relations score: %s (%.0f)" % [band, crs])
		lines.append("Diplomatic Stance / Treaties: %s" % ("Allied" if allied else ("Guarantee" if guaranteed else "None")))
	else:
		lines.append("Relations score: —")
		lines.append("Diplomatic Stance / Treaties: none")
	lines.append("Ideology: %s" % _nation_ideology_label(other))
	var threat := _relative_strength_label(player, other)
	lines.append("Threat / Relative Strength: %s" % threat)
	if typeof(WarStateDomain) != TYPE_NIL:
		if bool(WarStateDomain.player_justify_is_ready_for(other)):
			var left := 60
			var n := int(WarStateDomain.player_war_goal_expire_days_left(other))
			if n >= 0:
				left = n
			lines.append("War Goal Ready (expires in %d days)" % left)
		elif bool(WarStateDomain.player_has_justify(other)):
			var just_left := int(WarStateDomain.player_justify_days_left(other))
			lines.append("War Goal: justifying (%d days left)" % just_left)
		else:
			lines.append("War Goal: none")
		lines.append("At war: %s" % ("yes" if WarStateDomain.is_at_war(player, other) else "no"))
	else:
		lines.append("War Goal: none")
	return lines


func _nation_ideology_label(tag: String) -> String:
	var known := {
		"USA": "Democratic", "ENG": "Democratic", "FRA": "Democratic",
		"GER": "Fascist", "ITA": "Fascist", "JAP": "Fascist",
		"SOV": "Communist", "CHI": "Authoritarian",
	}
	return str(known.get(tag.strip_edges().to_upper(), "Unaligned"))


func _relative_strength_label(player: String, other: String) -> String:
	if typeof(RelationsManager) != TYPE_NIL and RelationsManager.has_method("get_power_matchup_report"):
		var report: Dictionary = RelationsManager.get_power_matchup_report(player, other)
		var mu: Dictionary = report.get("matchup", {}) as Dictionary if report.get("matchup") is Dictionary else {}
		var label := str(mu.get("label", "")).strip_edges()
		if not label.is_empty():
			return label.capitalize()
	return "Peer"


func _build_armistice_block(host: VBoxContainer) -> void:
	var treaty_panel := PanelContainer.new()
	treaty_panel.name = "ArmisticeBlock"
	RetrowaveTheme.style_detail_panel_flat(treaty_panel)
	treaty_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.add_child(treaty_panel)
	var treaty_margin := MarginContainer.new()
	treaty_margin.add_theme_constant_override("margin_left", 12)
	treaty_margin.add_theme_constant_override("margin_right", 12)
	treaty_margin.add_theme_constant_override("margin_top", 10)
	treaty_margin.add_theme_constant_override("margin_bottom", 10)
	treaty_panel.add_child(treaty_margin)
	var treaty_vbox := VBoxContainer.new()
	treaty_vbox.add_theme_constant_override("separation", 4)
	treaty_margin.add_child(treaty_vbox)
	var treaty_header := Label.new()
	treaty_header.text = "Armistice Treaty Status"
	RetrowaveTheme.style_column_header(treaty_header)
	treaty_vbox.add_child(treaty_header)
	var treaty_label := Label.new()
	treaty_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	treaty_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	treaty_label.text = "The armistice conference is not open yet."
	if typeof(GameData) != TYPE_NIL and GameData.has_method("get_peace_state"):
		var ps: Dictionary = GameData.get_peace_state()
		var ptag := _player_country
		var lev: int = int(GameData.get_inclusion_leverage(ptag)) if GameData.has_method("get_inclusion_leverage") else 0
		var gr: int = int((ps.get("grievance", {}) as Dictionary).get(ptag, 0)) if ps.get("grievance") is Dictionary else 0
		var completed: bool = bool(ps.get("conference_1918_completed", false))
		if completed:
			treaty_label.text = "Resolved. Leverage used: %d. Grievance: %d." % [lev, gr]
		else:
			treaty_label.text = "Pre-conference. Inclusion leverage: %d. Grievance: %d." % [lev, gr]
	RetrowaveTheme.style_body_label(treaty_label)
	treaty_vbox.add_child(treaty_label)
	var open_btn := Button.new()
	open_btn.name = "OpenPeaceConference"
	open_btn.text = "Open Peace Conference"
	var live := _peace_conference_is_live()
	open_btn.disabled = not live
	open_btn.tooltip_text = "The peace conference is not open yet." if not live else "Open the peace conference."
	if live:
		RetrowaveTheme.style_primary_button(open_btn)
	else:
		RetrowaveTheme.style_secondary_button(open_btn)
	open_btn.pressed.connect(func() -> void:
		if not _peace_conference_is_live():
			return
		if typeof(PeaceConferenceWindow) != TYPE_NIL:
			PeaceConferenceWindow.open_living_sheet()
	)
	treaty_vbox.add_child(open_btn)

func _notification(what: int) -> void:
	super._notification(what)
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_close_diplomacy()
	if what == NOTIFICATION_EXIT_TREE:
		var vp := get_viewport()
		if vp != null:
			MapViewInput.release_gui_focus(vp)
	if user_placed or _resizing:
		return
	if what == NOTIFICATION_WM_SIZE_CHANGED or what == NOTIFICATION_RESIZED:
		call_deferred("open_below_top_bar")
	if what == NOTIFICATION_VISIBILITY_CHANGED and visible:
		call_deferred("open_below_top_bar")


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		accept_event()
		var vp := get_viewport()
		if vp != null:
			vp.set_input_as_handled()


func _close_diplomacy() -> void:
	var vp := get_viewport()
	if vp != null:
		MapViewInput.release_gui_focus(vp)
	hide()
	queue_free()

# === Future Extension Points ===
# These stubs make it obvious where future features (opinion, events, packages) should live.

func _build_future_relations_section(parent: VBoxContainer) -> void:
	# Future: Add opinion bar, recent events list, package summary, etc.
	# Example:
	# var opinion_bar = ...
	# parent.add_child(opinion_bar)
	pass

# Example hook for future systems:
# func on_diplomatic_event_received(event: Dictionary) -> void:
#     if event.get("involves", "") == _selected_country:
#         _refresh_view()
#     pass

## Live Map: Political chip is pinned near (18, 84); title must sit below that band.
const TOP_BAR_CLEARANCE := 112

func _ensure_drag_title_bar() -> void:
	var bar := get_node_or_null("TitleBar") as Control
	if bar == null:
		var hb := HBoxContainer.new()
		hb.name = "TitleBar"
		hb.mouse_filter = Control.MOUSE_FILTER_STOP
		hb.set_anchors_preset(Control.PRESET_TOP_WIDE)
		hb.offset_left = 12.0
		hb.offset_top = 0.0
		hb.offset_right = -12.0
		hb.offset_bottom = 40.0
		hb.z_index = 20
		var lbl := Label.new()
		lbl.name = "DragTitleLabel"
		lbl.text = "Diplomacy"
		lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		lbl.mouse_filter = Control.MOUSE_FILTER_PASS
		lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		hb.add_child(lbl)
		add_child(hb)
		bar = hb
	drag_handle = bar
	if margin != null:
		margin.offset_top = 40.0


func open_below_top_bar() -> void:
	if user_placed:
		return
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	var rect := _compute_below_top_bar_rect()
	set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	grow_horizontal = Control.GROW_DIRECTION_END
	grow_vertical = Control.GROW_DIRECTION_END
	custom_minimum_size = Vector2(640, 400)
	size = Vector2(rect.size)
	position = Vector2(rect.position)
	global_position = Vector2(rect.position)
	_ensure_drag_title_bar()
	var title_bar := get_node_or_null("TitleBar") as Control
	if title_bar != null:
		_pass_title_bar_chrome(title_bar)


func _clamp_below_top_bar() -> void:
	if not visible or is_queued_for_deletion() or user_placed:
		return
	open_below_top_bar()


func _compute_below_top_bar_rect() -> Rect2i:
	var host_size := Vector2i(1280, 800)
	var vp := get_viewport()
	if vp != null:
		var vis := vp.get_visible_rect().size
		if vis.x >= 320.0 and vis.y >= 240.0:
			host_size = Vector2i(int(vis.x), int(vis.y))
	else:
		var tree := get_tree()
		if tree != null and tree.root != null:
			var vp_size := tree.root.size
			if vp_size.x >= 320 and vp_size.y >= 240:
				host_size = vp_size
	var max_w := maxi(640, host_size.x - 32)
	var max_h := maxi(400, host_size.y - TOP_BAR_CLEARANCE - 24)
	var w := mini(1040, max_w)
	var h := mini(640, max_h)
	var x := maxi(16, int((host_size.x - w) / 2))
	var y := TOP_BAR_CLEARANCE
	if y + h > host_size.y - 16:
		y = maxi(TOP_BAR_CLEARANCE, host_size.y - h - 16)
		h = mini(h, host_size.y - y - 16)
	return Rect2i(Vector2i(x, y), Vector2i(w, h))
