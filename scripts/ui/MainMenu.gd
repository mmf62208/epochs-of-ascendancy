# scripts/ui/MainMenu.gd
## In-game command center (CanvasLayer overlay — not a native OS window).
## Left: actions · Right: save browser with real slots · ESC / Close works always.
class_name MainMenu
extends CanvasLayer

const MENU_WIDTH := 960.0
const MENU_HEIGHT := 680.0
## Above living title (120) and UILayer HUD (110) so Esc→CC is not buried under the bar.
const COMMAND_CENTER_LAYER := 130
## Pause (`ESC`) inner pad so Resume / Return to Title / Quit sit inside the neon.
const PAUSE_PAD_LEFT := 20
const PAUSE_PAD_RIGHT := 16
const PAUSE_PAD_TOP := 8
const PAUSE_PAD_BOTTOM := 16
## SETTINGS pane must stay a readable column, never a ~40px strip.
const SETTINGS_SCROLL_MIN_PX := 180.0
const SAVES_SCROLL_MIN_PX := 96.0
const GAME_SCROLL_MIN_PX := 160.0
const LIVING_CC_NATIONS := ["GER", "ENG", "FRA", "JAP", "USA", "SOV", "ITA", "POL"]
const LIVING_CC_ERAS := [1918, 1936, 2026]
const _DadBuild := preload("res://scripts/core/DadBuild.gd")
const _HistoryBriefingDomain: GDScript = preload("res://scripts/core/HistoryBriefingDomain.gd")

signal menu_closed


## Facts for the Command Center living campaign pick. Unknown tag/year → GER 1936.
static func living_campaign_pick_facts(tag: String = "GER", year: int = 1936) -> Dictionary:
	var nations: Array = LIVING_CC_NATIONS
	var era_list: Array = LIVING_CC_ERAS
	var fallback := "GER"
	if _DadBuild.is_on():
		nations = _DadBuild.title_nations(LIVING_CC_NATIONS)
		era_list = _DadBuild.eras(LIVING_CC_ERAS)
		fallback = _DadBuild.default_nation()
	var t := tag.strip_edges().to_upper()
	var defaulted := false
	if t.is_empty() or not nations.has(t):
		t = fallback
		defaulted = true
	var y := int(year)
	var year_ok := false
	for era_v in era_list:
		if int(era_v) == y:
			year_ok = true
			break
	if not year_ok:
		y = 1936
		defaulted = true
	return {
		"ok": true,
		"player_tag": t,
		"year": y,
		"era": y,
		"nations": nations.duplicate(),
		"eras": era_list.duplicate(),
		"default_ger": t == "GER",
		"default_1936": y == 1936,
		"defaulted": defaulted,
		"live": true,
	}


## Apply a Command Center nation/era pick. Headless-safe (no Window). Env boot in TestRunner stays.
static func apply_living_campaign_pick(tag: String = "GER", year: int = 1936) -> Dictionary:
	var facts: Dictionary = living_campaign_pick_facts(tag, year)
	var t := str(facts.get("player_tag", "GER"))
	var y := int(facts.get("year", 1936))
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("boot_living_player"):
		var nation: Dictionary = LeaderManager.boot_living_player(t)
		facts["nation"] = nation
		facts["player_tag"] = str(nation.get("player_tag", t))
	elif typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("set_player_country_tag"):
		LeaderManager.set_player_country_tag(t)
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("boot_living_era"):
		var era: Dictionary = TimeManager.boot_living_era(y)
		facts["era_boot"] = era
		facts["year"] = int(era.get("year", y))
		facts["era"] = int(era.get("era", y))
	var resolved := str(facts.get("player_tag", t)).strip_edges().to_upper()
	if resolved.is_empty():
		resolved = t
	if typeof(SessionPlayers) != TYPE_NIL and SessionPlayers.has_method("adopt_living_human"):
		SessionPlayers.adopt_living_human(resolved)
	_seed_start_stockpile_if_empty()
	_refresh_living_player_surfaces(resolved)
	facts["ok"] = true
	facts["applied"] = true
	return facts


## Overlay Main menu and in-game Return to Title share this path: reset
## session leftovers, then reload the living title (TestScenario).
static func reload_to_living_title(host: Node = null) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	if host is MainMenu:
		(host as MainMenu)._return_to_title()
		return
	var existing: Node = null
	if tree.root != null:
		existing = tree.root.get_node_or_null("MainMenu")
	if existing is MainMenu and is_instance_valid(existing) and not existing.is_queued_for_deletion():
		(existing as MainMenu)._return_to_title()
		return
	_reset_session_and_change_to_title(tree)


static func _reset_session_and_change_to_title(tree: SceneTree) -> void:
	reset_session_leftovers(tree)
	if tree.root != null and tree.root.has_meta("eoa_return_title_scene"):
		var packed: Variant = tree.root.get_meta("eoa_return_title_scene")
		if packed is PackedScene:
			tree.change_scene_to_packed(packed)
			return
	tree.change_scene_to_file("res://scenes/TestScenario.tscn")


## Drop autoload UI caches that survive change_scene (stockpile, NEXT chip, popups).
static func reset_session_leftovers(tree: SceneTree = null) -> void:
	if tree == null:
		tree = Engine.get_main_loop() as SceneTree
	if typeof(SupplyManager) != TYPE_NIL and SupplyManager.has_method("clear_clock_bar_for_scene_change"):
		SupplyManager.call("clear_clock_bar_for_scene_change")
	if typeof(NationalModifierManager) != TYPE_NIL and NationalModifierManager.has_method("clear_all_modifiers"):
		NationalModifierManager.clear_all_modifiers()
	if typeof(CampaignEndDomain) != TYPE_NIL:
		CampaignEndDomain.reset_session_for_new_game()
	if typeof(PlayNextHook) != TYPE_NIL:
		PlayNextHook.reset_session()
	if typeof(BattleManager) != TYPE_NIL and BattleManager.has_method("clear_last_land_aar"):
		BattleManager.clear_last_land_aar()
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("set_stockpile"):
		ProductionManager.set_stockpile({})
	if typeof(ProductionManager) != TYPE_NIL and ProductionManager.has_method("reset_production_day_guard_for_new_campaign"):
		ProductionManager.call("reset_production_day_guard_for_new_campaign")
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("clear_session_notices"):
		LeaderEventUI.clear_session_notices()
	if tree != null and tree.root != null:
		var guide: Node = tree.root.get_node_or_null("FirstSessionGuide")
		if guide != null and is_instance_valid(guide) and guide.has_method("reset_session_for_new_game"):
			guide.call("reset_session_for_new_game")
	if tree == null:
		return
	_close_session_root_popups(tree)
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null and tree.root != null:
		mr = tree.root.find_child("MapRenderer", true, false)
	if mr != null and is_instance_valid(mr):
		if "selected_formation_id" in mr:
			mr.selected_formation_id = ""
		if mr.has_method("_hide_unit_card_keep_map_focus"):
			mr.call("_hide_unit_card_keep_map_focus")
		# Do not re-stick the previous nation's NEXT goal onto the still-live map.
		if "_next_hook_after_begin" in mr:
			mr._next_hook_after_begin = false
		if mr.has_method("_hide_next_hook_chip"):
			mr.call("_hide_next_hook_chip")
	for bar in tree.get_nodes_in_group("top_info_bar"):
		if bar == null or not is_instance_valid(bar):
			continue
		if bar.has_method("refresh_campaign_war_readout"):
			bar.call("refresh_campaign_war_readout")
		if bar.has_method("_update_resources"):
			bar.call("_update_resources")
		if bar.has_method("_close_overlay_screens"):
			bar.call("_close_overlay_screens")


static func _close_session_root_popups(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var names := PackedStringArray([
		"DiplomacyView",
		"ProductionAssignmentScreen",
		"LeaderAssignmentScreen",
		"AgentAssignmentScreen",
		"NationalSpiritsScreen",
		"TechnologyScreen",
		"OrderCommandPanel",
		"PolicyLawScreen",
		"UnitDetailPopup",
		"PeaceConferenceWindow",
		"DesignPickerPopup",
		"FormationPickerPopup",
		"LeaderPickerPopup",
		"LeaderReplacementPickerPopup",
		"RetoolingWarningPopup",
		"DomainDesignPopup",
		"RetirementOfferPopup",
		"MissionPickerPopup",
		"TrainingPathScreen",
		"SaveManagerPopup",
		"HHAgendaPopup",
		"TradeMarketView",
		"SpaceLayerBoardView",
		"HistoryBriefingPanel",
	])
	for nm in names:
		_retire_named_session_nodes(tree, nm)
	for child in tree.root.get_children():
		if child == null or not is_instance_valid(child) or child.is_queued_for_deletion():
			continue
		var nn := str(child.name)
		if nn.begins_with("EoaModalScrim") or nn.begins_with("HistoryBriefingPanel"):
			_retire_session_node(child)
			continue
		if child is Window and (nn.ends_with("Popup") or nn.ends_with("Screen") or nn.find("Picker") >= 0):
			_retire_session_node(child)


static func _retire_named_session_nodes(tree: SceneTree, nm: String) -> void:
	var guard := 0
	while guard < 8:
		var n: Node = tree.root.find_child(nm, true, false)
		if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
			break
		if str(n.name).ends_with("_dying"):
			break
		_retire_session_node(n)
		guard += 1


static func _retire_session_node(n: Node) -> void:
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return
	if n is Window:
		(n as Window).hide()
		(n as Window).visible = false
	n.name = "%s_dying" % str(n.name)
	n.queue_free()


static func _seed_start_stockpile_if_empty() -> void:
	if typeof(ProductionManager) == TYPE_NIL or not ProductionManager.has_method("add_stockpile"):
		return
	var steel := 0.0
	if "national_stockpile" in ProductionManager:
		steel = float(ProductionManager.national_stockpile.get("steel", 0.0))
	if steel >= 500.0:
		return
	ProductionManager.add_stockpile(
		{
			"steel": 12000.0,
			"aluminum": 4000.0,
			"fuel": 4000.0,
			"rubber": 2000.0,
			"coal": 8000.0,
		}
	)


static func _refresh_living_player_surfaces(player_tag: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var tag := player_tag.strip_edges().to_upper()
	for bar in tree.get_nodes_in_group("top_info_bar"):
		if bar == null or not is_instance_valid(bar):
			continue
		if "player_country_tag" in bar and not tag.is_empty():
			bar.player_country_tag = tag
		if bar.has_method("_update_resources"):
			bar.call("_update_resources")
		if bar.has_method("refresh_campaign_war_readout"):
			bar.call("refresh_campaign_war_readout")
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null and tree.root != null:
		mr = tree.root.find_child("MapRenderer", true, false)
	if mr == null or not is_instance_valid(mr):
		return
	# Begin applies the pick while LivingTitleBoot is still up. Refreshing now
	# hides the chip; LivingTitleBoot._finish deferred-shows it after close.
	if _living_title_boot_open():
		return
	if mr.has_method("refresh_next_hook_after_living_begin"):
		mr.call("refresh_next_hook_after_living_begin")
	elif mr.has_method("_refresh_next_hook_chip"):
		mr.call("_refresh_next_hook_chip")


static func _living_title_boot_open() -> bool:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or tree.root == null:
		return false
	var n: Node = tree.root.find_child("LivingTitleBoot", true, false)
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return false
	return not bool(n.get("_closed"))

var _closing := false
var _root: Control
var _panel: PanelContainer
var _options_vbox: VBoxContainer
var _save_list_vbox: VBoxContainer
var _status_label: Label
var _blocker: ColorRect

var _delete_confirm: ConfirmationDialog
var _pending_delete_slot := ""
var _confirm_layer: Control = null
var _rename_dialog: AcceptDialog
var _rename_field: LineEdit
var _pending_rename_slot := ""
var _save_as_dialog: AcceptDialog
var _save_as_field: LineEdit
var _nation_btns: Dictionary = {}
var _era_btns: Dictionary = {}
## Edge-trigger for `_process` pointer poll (computerUse leftover on CloseX).
var _close_ptr_poll_held: bool = false
var _clock_lock_held: bool = false
var _pause_layout: bool = false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	layer = COMMAND_CENTER_LAYER
	_build_ui()
	_ensure_dialogs()
	_acquire_clock_lock()
	_set_status("Paused · Save / Load slots on the right · ESC or Close to resume")
	_refresh_save_list()
	_connect_save_list_changed()
	set_process_input(true)
	set_process_unhandled_input(true)
	_note_music("menu")


func _node_is_open_living_title(n: Node) -> bool:
	if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
		return false
	if not str(n.name).begins_with("LivingTitleBoot"):
		return false
	if bool(n.get("_closed")):
		return false
	return true


func _any_open_living_title(n: Node) -> bool:
	if _node_is_open_living_title(n):
		return true
	for child in n.get_children():
		if _any_open_living_title(child):
			return true
	return false


func _living_title_is_up() -> bool:
	# Walk the tree (do not use find_child — queued leftovers lie title_up=false).
	# Do not reference LivingTitleBoot class_name (-s harness parse).
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	if tree.root != null and _any_open_living_title(tree.root):
		return true
	if tree.current_scene != null and _any_open_living_title(tree.current_scene):
		return true
	return false


func _find_open_living_title(n: Node) -> Node:
	if _node_is_open_living_title(n):
		return n
	for child in n.get_children():
		var found := _find_open_living_title(child)
		if found != null:
			return found
	return null


func _first_open_living_title() -> Node:
	var tree: SceneTree = get_tree()
	if tree == null:
		return null
	if tree.root != null:
		var from_root := _find_open_living_title(tree.root)
		if from_root != null:
			return from_root
	if tree.current_scene != null:
		return _find_open_living_title(tree.current_scene)
	return null


func _close_for_living_title_esc() -> void:
	# Title Esc closes. The press that opened this overlay must not also close it.
	var title_up_now := _living_title_is_up()
	var title := _first_open_living_title()
	if title != null and title.has_method("title_esc_opened_this_frame") and bool(title.call("title_esc_opened_this_frame")):
		print("EOA_LIVE_ESC who=MainMenu.keep_cc opened_this_frame=1")
		return
	print(
		"EOA_LIVE_ESC who=MainMenu.close_cc title_up=%s from_title_meta=%s"
		% [str(title_up_now), str(has_meta("eoa_opened_from_living_title"))]
	)
	if title != null and title.has_method("note_title_esc_closed"):
		title.call("note_title_esc_closed")
	_force_close()


func _is_live_escape_event(event: InputEvent) -> bool:
	if event is InputEventAction:
		var act: InputEventAction = event
		return bool(act.pressed) and str(act.action) == "ui_cancel"
	if event is InputEventKey:
		var key: InputEventKey = event
		if not key.pressed or key.echo:
			return false
		if key.keycode == KEY_ESCAPE or key.physical_keycode == KEY_ESCAPE:
			return true
		if key.key_label == KEY_ESCAPE:
			return true
		if int(key.unicode) == 27:
			return true
	if event != null and event.is_action_pressed("ui_cancel"):
		return true
	return false


func _mark_input_handled() -> void:
	var vp := get_viewport() if is_inside_tree() else null
	if vp != null:
		vp.set_input_as_handled()


func _input(event: InputEvent) -> void:
	if _closing:
		return
	if _confirm_blocks_event(event):
		_mark_input_handled()
		return
	if not _is_live_escape_event(event):
		return
	var title_up_now: bool = _living_title_is_up()
	print(
		"EOA_LIVE_ESC who=MainMenu._input process_mode=%s title_up=%s closing=%s tree=%s"
		% [str(process_mode), str(title_up_now), str(_closing), str(get_tree() != null)]
	)
	if _living_title_is_up() or has_meta("eoa_opened_from_living_title"):
		_close_for_living_title_esc()
		_mark_input_handled()
		return
	_route_escape_to_stack()
	_mark_input_handled()


func _route_escape_to_stack() -> void:
	# One owner: MapRenderer walks search → inspector → Command Center.
	# Closing here as well made the first Esc skip the layers underneath.
	var tree := get_tree()
	var mr: Node = tree.get_first_node_in_group("map_renderer") if tree != null else null
	if mr != null and mr.has_method("_handle_escape_key"):
		mr.call("_handle_escape_key")
		return
	_force_close()


func _unhandled_input(event: InputEvent) -> void:
	if _closing:
		return
	if _confirm_blocks_event(event):
		_mark_input_handled()
		return
	if not _is_live_escape_event(event):
		return
	print(
		"EOA_LIVE_ESC who=MainMenu._unhandled_input process_mode=%s title_up=%s"
		% [str(process_mode), str(_living_title_is_up())]
	)
	if _living_title_is_up() or has_meta("eoa_opened_from_living_title"):
		_close_for_living_title_esc()
		_mark_input_handled()
		return
	_route_escape_to_stack()
	_mark_input_handled()


func _build_ui() -> void:
	# Single full-rect root (STOP) so hit-testing reaches panel + buttons.
	# Previous layout put Blocker as a sibling under CanvasLayer while Root was
	# MOUSE_FILTER_IGNORE — clicks fell through to the dimmer and never hit Save/Load.
	_root = Control.new()
	_root.name = "Root"
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_root)

	_blocker = ColorRect.new()
	_blocker.name = "Blocker"
	_blocker.color = Color(0.02, 0.03, 0.06, 0.72)
	_blocker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_blocker.process_mode = Node.PROCESS_MODE_ALWAYS
	# Click dimmer outside the panel → return to game.
	_blocker.gui_input.connect(_on_blocker_gui_input)
	_root.add_child(_blocker)

	_panel = PanelContainer.new()
	_panel.name = "MenuPanel"
	_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(MENU_WIDTH, MENU_HEIGHT)
	_panel.clip_contents = true
	_root.add_child(_panel)
	RetrowaveTheme.style_menu_panel(_panel)

	# Child minimum sizes (autowrap labels, the save list) must not grow the
	# panel past the viewport. This slot reports a small minimum and fits
	# its child to the panel rect, so Settings stay inside 1280×800.
	var slot := _PanelSlot.new()
	slot.name = "PanelSlot"
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_panel.add_child(slot)

	var pause_menu := not _living_title_is_up() and not has_meta("eoa_opened_from_living_title")
	_pause_layout = pause_menu

	var margin := MarginContainer.new()
	margin.name = "MenuInnerPad"
	# Pad the existing margin (never wrap a second one — that ate SAVES).
	margin.add_theme_constant_override("margin_left", PAUSE_PAD_LEFT if pause_menu else 0)
	margin.add_theme_constant_override("margin_right", PAUSE_PAD_RIGHT if pause_menu else 0)
	margin.add_theme_constant_override("margin_top", PAUSE_PAD_TOP if pause_menu else 0)
	margin.add_theme_constant_override("margin_bottom", PAUSE_PAD_BOTTOM if pause_menu else 0)
	margin.clip_contents = false
	slot.add_child(margin)

	var outer := VBoxContainer.new()
	outer.name = "MenuOuter"
	outer.add_theme_constant_override("separation", 8 if pause_menu else 12)
	outer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	margin.add_child(outer)

	# Branding wordmark above Command Center title (alpha first so the neon
	# frame stays visible; 512 fallback if main missing).
	var wordmark_tex: Texture2D = null
	var wordmark_paths: PackedStringArray = PackedStringArray([
		"res://assets/graphics/branding/epochs_wordmark_alpha.png",
		"res://assets/graphics/branding/epochs_wordmark_512_alpha.png",
		"res://assets/graphics/branding/epochs_wordmark.png",
		"res://assets/graphics/branding/epochs_wordmark_512.png",
	])
	for wp in wordmark_paths:
		if ResourceLoader.exists(wp):
			wordmark_tex = load(wp) as Texture2D
			if wordmark_tex != null:
				break
	if wordmark_tex != null:
		var wordmark := TextureRect.new()
		wordmark.name = "Wordmark"
		wordmark.texture = wordmark_tex
		wordmark.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		wordmark.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var wm_h := 28.0 if pause_menu else 48.0
		var wm_aspect := float(wordmark_tex.get_width()) / maxf(1.0, float(wordmark_tex.get_height()))
		wordmark.custom_minimum_size = Vector2(wm_h * wm_aspect, wm_h)
		wordmark.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		wordmark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		outer.add_child(wordmark)

	# Title bar: title + upper-right ✕ to return to game.
	var title_row := HBoxContainer.new()
	title_row.name = "CommandCenterHeader"
	title_row.mouse_filter = Control.MOUSE_FILTER_STOP
	title_row.add_theme_constant_override("separation", 8)
	outer.add_child(title_row)

	var title := Label.new()
	title.name = "CommandCenterTitle"
	title.mouse_filter = Control.MOUSE_FILTER_STOP
	title.text = "Paused" if pause_menu else "Command Center"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 26)
	RetrowaveTheme.style_title(title, RetrowaveTheme.CYAN)
	title_row.add_child(title)

	var close_x := Button.new()
	close_x.name = "CloseX"
	close_x.text = "✕"
	close_x.tooltip_text = "Return to game (ESC)"
	close_x.custom_minimum_size = Vector2(44, 40)
	close_x.focus_mode = Control.FOCUS_ALL
	close_x.mouse_filter = Control.MOUSE_FILTER_STOP
	close_x.process_mode = Node.PROCESS_MODE_ALWAYS
	# Press closes even when the title overlay eats the matching release.
	close_x.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	close_x.add_to_group("eoa_ui_close_x")
	# Press arms leftover-release swallow before MapRenderer `_input` sees the up.
	close_x.button_down.connect(_on_close_x_button_down)
	close_x.pressed.connect(_force_close)
	RetrowaveTheme.style_secondary_button(close_x)
	# Slightly stronger “window chrome” read for the X.
	close_x.add_theme_font_size_override("font_size", 20)
	title_row.add_child(close_x)

	var sub := Label.new()
	sub.name = "CommandCenterSub"
	sub.text = "Save · Load · Campaign tools  ·  ✕ or ESC returns to map"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(sub)
	# Header ✕ already resumes on pause — hiding this frees footer space so
	# Resume / Return to Title / Quit sit inside the neon instead of on it.
	sub.visible = not pause_menu
	outer.add_child(sub)

	var content := HBoxContainer.new()
	content.name = "MenuContent"
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 16)
	outer.add_child(content)

	# --- Left: actions scroll, settings pinned so Mute stays on screen ---
	var left := VBoxContainer.new()
	left.name = "GameActions"
	# Wide enough for Master slider + Mute on one row at 1280×800.
	left.custom_minimum_size = Vector2(340, 0)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_theme_constant_override("separation", 8)
	content.add_child(left)

	var left_scroll := ScrollContainer.new()
	left_scroll.name = "GameActionsScroll"
	left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	left_scroll.clip_contents = true
	# Default deadzone is 0, so a 1px twitch turns the press into a scroll
	# and a release-mode button never emits. Resume stays press-mode for that.
	left_scroll.scroll_deadzone = 16
	if pause_menu:
		# Shrink-to-content so Resume / Save / Help / Tutorial keep natural
		# 38px height. Do not floor this at 96 — that crushed Save Game.
		left_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		left_scroll.size_flags_stretch_ratio = 0.0
		left_scroll.custom_minimum_size.y = GAME_SCROLL_MIN_PX
	else:
		left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(left_scroll)

	var left_inner := VBoxContainer.new()
	left_inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_inner.add_theme_constant_override("separation", 8)
	left_scroll.add_child(left_inner)

	var left_hdr := Label.new()
	left_hdr.text = "GAME"
	RetrowaveTheme.style_column_header(left_hdr)
	left_inner.add_child(left_hdr)

	_options_vbox = left_inner
	if pause_menu:
		var resume := Button.new()
		resume.name = "BtnResume"
		resume.text = "Resume"
		resume.custom_minimum_size = Vector2(0, 38)
		resume.focus_mode = Control.FOCUS_ALL
		resume.process_mode = Node.PROCESS_MODE_ALWAYS
		resume.mouse_filter = Control.MOUSE_FILTER_STOP
		# Same press-mode as the rest of GAME: a 1px twitch in the scroll
		# used to eat the first click on a release-mode Resume.
		resume.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		resume.pressed.connect(_force_close)
		RetrowaveTheme.style_primary_button(resume)
		left_inner.add_child(resume)
		resume.call_deferred("grab_focus")
	_add_action_button(left_inner, "Save Game (quicksave)", "save", not pause_menu)
	_add_action_button(left_inner, "Save As…", "save_as", false)
	_add_action_button(left_inner, "Refresh save list", "refresh", false)
	if not _DadBuild.hide("trade_market"):
		_add_action_button(left_inner, "Trade Market", "trade_market", true)
	_add_action_button(left_inner, "Help / About", "help", false)
	_add_tutorial_button(left_inner)

	var new_game := VBoxContainer.new()
	new_game.name = "NewGameBlock"
	new_game.add_to_group("eoa_cc_new_game")
	new_game.add_theme_constant_override("separation", 8)
	new_game.visible = not pause_menu
	left_inner.add_child(new_game)
	var camp_hdr := Label.new()
	camp_hdr.text = "CAMPAIGN"
	RetrowaveTheme.style_column_header(camp_hdr)
	new_game.add_child(camp_hdr)
	var camp_hint := Label.new()
	camp_hint.name = "CampaignHint"
	if _DadBuild.is_on():
		camp_hint.text = "Play as Italy, 1 January 1936. Germany, Japan, or Italy."
	else:
		camp_hint.text = "GER Maginot is the F5 default. Pick a nation and era."
	camp_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	camp_hint.custom_minimum_size = Vector2(300, 0)
	RetrowaveTheme.style_body_label(camp_hint)
	new_game.add_child(camp_hint)
	var nation_row_a := HBoxContainer.new()
	nation_row_a.add_theme_constant_override("separation", 4)
	new_game.add_child(nation_row_a)
	var nation_row_b := HBoxContainer.new()
	nation_row_b.add_theme_constant_override("separation", 4)
	new_game.add_child(nation_row_b)
	var nation_choices: Array = _DadBuild.title_nations(LIVING_CC_NATIONS)
	var ni := 0
	for tag in nation_choices:
		var nbtn := Button.new()
		nbtn.text = str(tag)
		nbtn.custom_minimum_size = Vector2(52, 32)
		nbtn.focus_mode = Control.FOCUS_ALL
		nbtn.process_mode = Node.PROCESS_MODE_ALWAYS
		nbtn.pressed.connect(_on_living_nation_pressed.bind(str(tag)))
		if ni < 4:
			nation_row_a.add_child(nbtn)
		else:
			nation_row_b.add_child(nbtn)
		_nation_btns[str(tag)] = nbtn
		ni += 1
	if nation_row_b.get_child_count() == 0:
		nation_row_b.visible = false
	var era_row := HBoxContainer.new()
	era_row.add_theme_constant_override("separation", 4)
	new_game.add_child(era_row)
	var era_choices: Array = _DadBuild.eras(LIVING_CC_ERAS)
	for yr in era_choices:
		var ebtn := Button.new()
		ebtn.text = str(int(yr))
		ebtn.custom_minimum_size = Vector2(68, 32)
		ebtn.focus_mode = Control.FOCUS_ALL
		ebtn.process_mode = Node.PROCESS_MODE_ALWAYS
		ebtn.pressed.connect(_on_living_era_pressed.bind(int(yr)))
		era_row.add_child(ebtn)
		_era_btns[int(yr)] = ebtn
	_refresh_living_campaign_buttons()
	_add_victory_paths_readout(left_inner)

	if DebugOverlay.dev_menu_allowed():
		var dbg_hdr := Label.new()
		dbg_hdr.text = "DEBUG"
		RetrowaveTheme.style_column_header(dbg_hdr)
		left_inner.add_child(dbg_hdr)
		_add_action_button(left_inner, "Open Debug Overlay (F10)", "debug", false)

	# SETTINGS first (expand/fill), then the session footer so Return / Quit
	# sit at the bottom of the column inside the neon — not on it.
	_add_audio_settings(left)
	var footer := VBoxContainer.new()
	footer.name = "PauseFooter"
	footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	footer.add_theme_constant_override("separation", 8)
	left.add_child(footer)
	_add_session_pin(footer)

	# --- Right: save browser ---
	var right := PanelContainer.new()
	right.name = "SavesPane"
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_child(right)
	RetrowaveTheme.style_detail_panel_flat(right)

	var right_m := MarginContainer.new()
	right_m.add_theme_constant_override("margin_left", 12)
	right_m.add_theme_constant_override("margin_right", 12)
	right_m.add_theme_constant_override("margin_top", 10)
	right_m.add_theme_constant_override("margin_bottom", 10)
	right.add_child(right_m)

	var right_v := VBoxContainer.new()
	right_v.add_theme_constant_override("separation", 8)
	right_m.add_child(right_v)

	var sav_hdr := Label.new()
	sav_hdr.text = "SAVES"
	RetrowaveTheme.style_column_header(sav_hdr)
	right_v.add_child(sav_hdr)

	var sav_hint := Label.new()
	sav_hint.name = "SaveListHint"
	sav_hint.text = "Click Save on a slot to write · Load to restore · Save Game uses quicksave · Ctrl+Shift+S opens this list"
	sav_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sav_hint.custom_minimum_size = Vector2(280, 0)
	# Labels default to IGNORE, which drops the tooltip. STOP so hover works.
	sav_hint.mouse_filter = Control.MOUSE_FILTER_STOP
	sav_hint.tooltip_text = "Save / Load · [Ctrl+Shift+S]"
	RetrowaveTheme.style_body_label(sav_hint)
	right_v.add_child(sav_hint)

	var scroll := ScrollContainer.new()
	scroll.name = "SavesScroll"
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.clip_contents = true
	scroll.custom_minimum_size = Vector2(0, SAVES_SCROLL_MIN_PX)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	right_v.add_child(scroll)

	_save_list_vbox = VBoxContainer.new()
	_save_list_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_list_vbox.add_theme_constant_override("separation", 10)
	scroll.add_child(_save_list_vbox)

	_status_label = Label.new()
	_status_label.name = "MenuStatus"
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.custom_minimum_size = Vector2(0, 28)
	_status_label.max_lines_visible = 2
	_status_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	RetrowaveTheme.style_body_label(_status_label)
	_status_label.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	outer.add_child(_status_label)

	var close_btn := Button.new()
	close_btn.name = "ReturnToGame"
	close_btn.text = "Return to Game (ESC)"
	close_btn.custom_minimum_size = Vector2(0, 40)
	close_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	close_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	close_btn.add_to_group("eoa_ui_close_x")
	close_btn.button_down.connect(_on_close_x_button_down)
	close_btn.pressed.connect(_force_close)
	RetrowaveTheme.style_primary_button(close_btn)
	# Header ✕ already resumes. Hiding the duplicate frees footer space.
	close_btn.visible = not pause_menu
	outer.add_child(close_btn)

	_wrap_settings_scroll()
	_harden_menu_scrolls()
	_center_panel()
	if get_viewport():
		get_viewport().size_changed.connect(_center_panel)
	call_deferred("_polish_menu_layout")


class _PanelSlot extends Container:
	func _get_minimum_size() -> Vector2:
		return Vector2(320, 160)

	func _notification(what: int) -> void:
		if what != NOTIFICATION_SORT_CHILDREN:
			return
		for c in get_children():
			var child := c as Control
			if child == null:
				continue
			fit_child_in_rect(child, Rect2(Vector2.ZERO, size))


func _on_blocker_gui_input(event: InputEvent) -> void:
	# Click outside panel (on dimmed map) closes menu — same as ✕ / ESC.
	# Press and release both stop here so the map never sees them.
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if _panel != null and is_instance_valid(_panel):
			var local := _panel.get_global_rect()
			if local.has_point(mb.global_position):
				return
		# CC-POLISH: the dimmer covers the HUD. A speed / Menu / date click
		# must not dismiss Paused by accident.
		if _top_bar_owns_point(mb.global_position):
			_root.accept_event()
			return
		if mb.pressed:
			_force_close()
		_root.accept_event()


func _center_panel() -> void:
	if _panel == null or get_viewport() == null:
		return
	var vp := get_viewport().get_visible_rect().size
	var w := minf(MENU_WIDTH, vp.x * 0.92)
	var h := minf(MENU_HEIGHT, vp.y * 0.88)
	_panel.custom_minimum_size = Vector2(w, h)
	_panel.size = Vector2(w, h)
	_panel.position = Vector2((vp.x - w) * 0.5, (vp.y - h) * 0.5)
	_polish_menu_layout()


func _is_pause_layout() -> bool:
	if _pause_layout:
		return true
	var title := find_child("CommandCenterTitle", true, false) as Label
	return title != null and title.text.strip_edges() == "Paused"


func _first_scroll_child(scroll: ScrollContainer) -> Control:
	if scroll == null:
		return null
	for child in scroll.get_children():
		if child is Control and not (child is ScrollBar):
			return child as Control
	return null


func _harden_one_scroll(scroll: ScrollContainer, min_height: float) -> void:
	if scroll == null:
		return
	PanelScroll.harden(scroll, min_height)
	scroll.clip_contents = true
	var bar := scroll.get_v_scroll_bar()
	if bar != null:
		bar.custom_minimum_size.x = maxf(bar.custom_minimum_size.x, 18.0)
		bar.z_index = maxi(bar.z_index, 20)
		bar.mouse_filter = Control.MOUSE_FILTER_STOP


func _settings_scroll() -> ScrollContainer:
	var named := find_child("SettingsScroll", true, false) as ScrollContainer
	if named != null:
		return named
	return find_child("SettingsPinScroll", true, false) as ScrollContainer


func _wrap_settings_scroll() -> void:
	if _settings_scroll() != null:
		return
	var pin := find_child("SettingsPin", true, false) as VBoxContainer
	var block := find_child("AudioSettings", true, false) as VBoxContainer
	if pin == null or block == null:
		return
	var parent := block.get_parent()
	if parent == null:
		return
	var idx := block.get_index()
	parent.remove_child(block)
	var settings_scroll := ScrollContainer.new()
	settings_scroll.name = "SettingsScroll"
	settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	settings_scroll.size_flags_stretch_ratio = 1.4
	settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	settings_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	settings_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	settings_scroll.clip_contents = true
	settings_scroll.custom_minimum_size.y = SETTINGS_SCROLL_MIN_PX
	parent.add_child(settings_scroll)
	parent.move_child(settings_scroll, idx)
	settings_scroll.add_child(block)
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_harden_one_scroll(settings_scroll, SETTINGS_SCROLL_MIN_PX)


func _harden_menu_scrolls() -> void:
	var game_scroll := find_child("GameActionsScroll", true, false) as ScrollContainer
	var settings_scroll := _settings_scroll()
	var saves_scroll := find_child("SavesScroll", true, false) as ScrollContainer
	if game_scroll != null:
		_harden_one_scroll(game_scroll, GAME_SCROLL_MIN_PX if _is_pause_layout() else 96.0)
	if settings_scroll != null:
		_harden_one_scroll(settings_scroll, SETTINGS_SCROLL_MIN_PX)
	if saves_scroll != null:
		_harden_one_scroll(saves_scroll, SAVES_SCROLL_MIN_PX)


func _game_actions_target_height(inner: Control) -> float:
	# Height of GAME header + Resume / Save Game / Help / Tutorial only.
	# Save As / Refresh / Trade / Victory Paths may scroll; a full-content
	# floor is what crushed SETTINGS into a ~40px strip at 1280×800.
	if inner == null:
		return GAME_SCROLL_MIN_PX
	var sep := 8.0
	if inner is VBoxContainer:
		sep = float((inner as VBoxContainer).get_theme_constant("separation"))
	var total := 0.0
	var counted := 0
	for child in inner.get_children():
		if not (child is Control):
			continue
		var c := child as Control
		if not c.visible:
			continue
		if c.name == "NewGameBlock":
			continue
		if c.find_child("VictoryPathsHeading", true, false) != null:
			continue
		if c is Label:
			var hdr := (c as Label).text.strip_edges()
			if hdr in ["DEBUG", "Victory Paths"]:
				break
			if hdr != "GAME":
				continue
		elif c is Button:
			var txt := (c as Button).text.strip_edges()
			var action_id := str(c.get_meta("eoa_cc_action", ""))
			var keep := c.name == "BtnResume" or c.name == "BtnTutorial"
			keep = keep or action_id == "save" or action_id == "help"
			keep = keep or txt.begins_with("Save Game") or txt.begins_with("Help") or txt.begins_with("?")
			if not keep:
				continue
		else:
			continue
		total += c.get_combined_minimum_size().y
		counted += 1
	if counted > 1:
		total += sep * float(counted - 1)
	if counted <= 0:
		return GAME_SCROLL_MIN_PX
	return clampf(total, GAME_SCROLL_MIN_PX, 240.0)


func _polish_menu_layout() -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	_panel.clip_contents = true
	var pause_menu := _is_pause_layout()
	var left := find_child("GameActions", true, false) as Control
	var left_scroll := find_child("GameActionsScroll", true, false) as ScrollContainer
	var session := find_child("SessionPin", true, false) as Control
	var pin := find_child("SettingsPin", true, false) as Control
	var settings_scroll := _settings_scroll()
	var saves_scroll := find_child("SavesScroll", true, false) as ScrollContainer
	var footer := find_child("PauseFooter", true, false) as Control
	var close_dup := find_child("ReturnToGame", true, false) as Control
	if close_dup != null:
		close_dup.visible = not pause_menu
	if left != null:
		left.size_flags_vertical = Control.SIZE_EXPAND_FILL
		left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if left_scroll != null:
		left_scroll.clip_contents = true
		left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		left_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		left_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var inner := _first_scroll_child(left_scroll)
		if pause_menu:
			left_scroll.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			left_scroll.size_flags_stretch_ratio = 0.0
			if inner != null:
				inner.size_flags_horizontal = Control.SIZE_EXPAND_FILL
				inner.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
				left_scroll.custom_minimum_size.y = _game_actions_target_height(inner)
			else:
				left_scroll.custom_minimum_size.y = GAME_SCROLL_MIN_PX
		else:
			left_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
			left_scroll.custom_minimum_size.y = 0.0
	if session != null:
		session.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		session.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		if pause_menu:
			for child in session.get_children():
				if child is Button:
					(child as Control).custom_minimum_size.y = 32.0
	if footer != null:
		footer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		footer.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if pin != null:
		pin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pin.size_flags_vertical = Control.SIZE_EXPAND_FILL
		pin.size_flags_stretch_ratio = 1.4
	if settings_scroll != null:
		settings_scroll.clip_contents = true
		settings_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		settings_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
		settings_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		settings_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		settings_scroll.custom_minimum_size.y = SETTINGS_SCROLL_MIN_PX
		_harden_one_scroll(settings_scroll, SETTINGS_SCROLL_MIN_PX)
	if saves_scroll != null:
		saves_scroll.clip_contents = true
		saves_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		saves_scroll.custom_minimum_size.y = SAVES_SCROLL_MIN_PX
		_harden_one_scroll(saves_scroll, SAVES_SCROLL_MIN_PX)
	if pause_menu:
		_fit_status_line()


func _fit_status_line() -> void:
	if _status_label == null or _panel == null:
		return
	_status_label.custom_minimum_size = Vector2(0.0, 28.0)
	_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_status_label.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_status_label.max_lines_visible = 2


func _add_edge_pan_setting(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.name = "EdgePanRow"
	row.custom_minimum_size = Vector2(0, 32)
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	var box := CheckBox.new()
	box.name = "EdgePanEnabled"
	box.text = "Edge-of-Screen Camera Pan"
	box.tooltip_text = "Pan the map when the mouse sits on the screen edge. Default on."
	box.focus_mode = Control.FOCUS_ALL
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.button_pressed = MapViewInput.is_edge_pan_enabled()
	box.toggled.connect(_on_edge_pan_toggled)
	row.add_child(box)


func _on_edge_pan_toggled(on: bool) -> void:
	MapViewInput.set_edge_pan_enabled(on, true)


func _audio_node() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AudioManager")


func _top_bar_owns_point(screen: Vector2) -> bool:
	if get_tree() == null:
		return false
	var bar: Node = TopInfoBar.find_in_tree(get_tree())
	if bar is Control:
		var hud := bar as Control
		if hud.visible and hud.get_global_rect().has_point(screen):
			return true
	return screen.y >= 0.0 and screen.y <= 56.0


func _add_session_pin(parent: VBoxContainer) -> void:
	var pin := VBoxContainer.new()
	pin.name = "SessionPin"
	pin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pin.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	pin.add_theme_constant_override("separation", 8)
	parent.add_child(pin)
	_add_action_button(pin, "Return to Title", "return_to_main", false)
	_add_action_button(pin, "Quit", "exit", false, true)


func _add_audio_settings(parent: VBoxContainer) -> void:
	# Pinned under the actions scroll. Separator, then an 8 px gap, then the rows.
	var pin := VBoxContainer.new()
	pin.name = "SettingsPin"
	pin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pin.size_flags_stretch_ratio = 1.4
	pin.add_theme_constant_override("separation", 8)
	parent.add_child(pin)
	var sep := HSeparator.new()
	sep.name = "SettingsSeparator"
	var line := StyleBoxLine.new()
	var line_c := RetrowaveTheme.CYAN
	line_c.a = 0.35
	line.color = line_c
	line.thickness = 1
	sep.add_theme_stylebox_override("separator", line)
	sep.custom_minimum_size = Vector2(0, 1)
	pin.add_child(sep)
	var block := VBoxContainer.new()
	block.name = "AudioSettings"
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("separation", 0)
	pin.add_child(block)
	var hdr := Label.new()
	hdr.name = "SettingsHeader"
	hdr.text = "SETTINGS"
	RetrowaveTheme.style_column_header(hdr)
	block.add_child(hdr)
	var audio := _audio_node()
	block.add_child(_audio_slider("Master", "MasterVolume", _audio_db(audio, "get_master_db", 0.0), "set_master_db"))
	var mute_row := HBoxContainer.new()
	mute_row.name = "MuteRow"
	mute_row.custom_minimum_size = Vector2(0, 28)
	var mute := CheckButton.new()
	mute.name = "MuteAudio"
	mute.text = "Mute"
	mute.focus_mode = Control.FOCUS_ALL
	mute.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	mute.button_pressed = bool(audio.call("is_muted")) if audio != null and audio.has_method("is_muted") else false
	mute.toggled.connect(_on_audio_mute_toggled)
	mute_row.add_child(mute)
	block.add_child(mute_row)
	_add_edge_pan_setting(block)
	block.add_child(_audio_slider("UI", "UiVolume", _audio_db(audio, "get_ui_db", -12.0), "set_ui_db"))
	block.add_child(_audio_slider("SFX", "SfxVolume", _audio_db(audio, "get_sfx_db", 0.0), "set_sfx_db"))
	block.add_child(_audio_percent_slider("Music", "MusicVolume", _audio_music_percent(audio)))
	_add_first_session_settings(block)
	_add_autosave_settings(block)


func _connect_save_list_changed() -> void:
	var slm := _slm()
	if slm == null or not slm.has_signal("save_list_changed"):
		return
	if slm.is_connected("save_list_changed", _refresh_save_list):
		return
	slm.connect("save_list_changed", _refresh_save_list, CONNECT_DEFERRED)


func _add_autosave_settings(parent: VBoxContainer) -> void:
	var hdr := Label.new()
	hdr.name = "AutosaveSettingsHeader"
	hdr.text = "AUTOSAVE"
	RetrowaveTheme.style_column_header(hdr)
	parent.add_child(hdr)
	var slm := _slm()
	var cadence := "monthly"
	var idle_n := 10
	if slm != null and slm.has_method("get_autosave_cadence"):
		cadence = str(slm.call("get_autosave_cadence"))
	if slm != null and slm.has_method("get_idle_minutes"):
		idle_n = int(slm.call("get_idle_minutes"))
	parent.add_child(_autosave_option_row(
		"Cadence",
		"AutosaveCadence",
		PackedStringArray(["Off", "Monthly", "Yearly"]),
		_cadence_index(cadence),
		_on_autosave_cadence_selected
	))
	parent.add_child(_autosave_option_row(
		"Idle pause",
		"IdlePause",
		PackedStringArray(["Off", "5 min", "10 min", "20 min"]),
		_idle_index(idle_n),
		_on_idle_minutes_selected
	))
	var hint := Label.new()
	hint.text = "Idle pause writes Last played, then pauses. Dismissing the overlay leaves the clock paused."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	parent.add_child(hint)


func _autosave_option_row(label_text: String, node_name: String, items: PackedStringArray, selected: int, cb: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = "%sRow" % node_name
	row.custom_minimum_size = Vector2(0, 32)
	var lab := Label.new()
	lab.text = label_text
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(lab)
	row.add_child(lab)
	var opt := OptionButton.new()
	opt.name = node_name
	opt.focus_mode = Control.FOCUS_ALL
	for item in items:
		opt.add_item(item)
	opt.select(clampi(selected, 0, items.size() - 1))
	opt.item_selected.connect(cb)
	row.add_child(opt)
	return row


func _cadence_index(cadence: String) -> int:
	match str(cadence).strip_edges().to_lower():
		"off":
			return 0
		"yearly":
			return 2
		_:
			return 1


func _idle_index(minutes: int) -> int:
	match int(minutes):
		0:
			return 0
		5:
			return 1
		20:
			return 3
		_:
			return 2


func _on_autosave_cadence_selected(idx: int) -> void:
	var slm := _slm()
	if slm == null or not slm.has_method("set_autosave_cadence"):
		return
	var values: PackedStringArray = ["off", "monthly", "yearly"]
	var pick := clampi(idx, 0, values.size() - 1)
	slm.call("set_autosave_cadence", values[pick])


func _on_idle_minutes_selected(idx: int) -> void:
	var slm := _slm()
	if slm == null or not slm.has_method("set_idle_minutes"):
		return
	var values: PackedInt32Array = [0, 5, 10, 20]
	var pick := clampi(idx, 0, values.size() - 1)
	slm.call("set_idle_minutes", values[pick])


func _audio_db(audio: Node, getter: String, fallback: float) -> float:
	if audio != null and audio.has_method(getter):
		return float(audio.call(getter))
	return fallback


func _format_db(value: float) -> String:
	var n := int(round(value))
	if n < 0:
		return "−%d dB" % absi(n)
	return "%d dB" % n


func _audio_value_label(node_name: String, text: String) -> Label:
	var val := Label.new()
	val.name = "%sValue" % node_name
	val.text = text
	val.custom_minimum_size = Vector2(56, 0)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.add_theme_font_size_override("font_size", 13)
	val.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	val.clip_text = false
	return val


func _audio_slider(label_text: String, node_name: String, value: float, setter: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 28)
	var lab := Label.new()
	lab.text = label_text
	lab.custom_minimum_size = Vector2(64, 0)
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(lab)
	row.add_child(lab)
	var slider := HSlider.new()
	slider.name = node_name
	slider.min_value = -40.0
	slider.max_value = 0.0
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(80, 20)
	var val := _audio_value_label(node_name, _format_db(value))
	slider.value = value
	slider.value_changed.connect(_on_audio_slider.bind(setter))
	slider.value_changed.connect(func(v: float) -> void: val.text = _format_db(v))
	row.add_child(slider)
	row.add_child(val)
	return row


func _on_audio_slider(value: float, setter: String) -> void:
	var audio := _audio_node()
	if audio != null and audio.has_method(setter):
		audio.call(setter, value)


func _audio_music_percent(audio: Node) -> float:
	if audio != null and audio.has_method("get_music_linear"):
		return clampf(float(audio.call("get_music_linear")) * 100.0, 0.0, 100.0)
	return 50.0


func _audio_percent_slider(label_text: String, node_name: String, value: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.custom_minimum_size = Vector2(0, 28)
	var lab := Label.new()
	lab.text = label_text
	lab.custom_minimum_size = Vector2(64, 0)
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(lab)
	row.add_child(lab)
	var slider := HSlider.new()
	slider.name = node_name
	slider.min_value = 0.0
	slider.max_value = 100.0
	slider.step = 1.0
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.custom_minimum_size = Vector2(80, 20)
	var shown := "%d%%" % int(round(value))
	var val := _audio_value_label(node_name, shown)
	slider.value = value
	slider.value_changed.connect(_on_music_percent)
	slider.value_changed.connect(func(v: float) -> void: val.text = "%d%%" % int(round(v)))
	row.add_child(slider)
	row.add_child(val)
	return row


func _on_music_percent(value: float) -> void:
	var audio := _audio_node()
	if audio == null or not audio.has_method("get_music_linear") or not audio.has_method("set_music_linear"):
		return
	var cur := float(audio.call("get_music_linear")) * 100.0
	if absf(cur - value) < 0.51 and absf(cur - value) > 0.001:
		return
	audio.call("set_music_linear", clampf(value / 100.0, 0.0, 1.0))


func _note_music(mode: String) -> void:
	var audio := _audio_node()
	if audio != null and audio.has_method("note_presentation"):
		audio.call("note_presentation", mode)


func _control_has_point(node: Control, screen: Vector2) -> bool:
	if node == null or not is_instance_valid(node) or not node.visible:
		return false
	return node.get_global_rect().has_point(screen)


func _find_action_button(action_id: String) -> Button:
	var want := action_id.strip_edges()
	for n in find_children("*", "Button", true, false):
		if not (n is Button):
			continue
		var b := n as Button
		if str(b.get_meta("eoa_cc_action", "")) == want and not b.disabled and b.visible:
			return b
	return null


## "refresh", "return_to_title", "close", "header", or "" for a screen point. Geometry only.
func live_pointer_target(screen: Vector2) -> String:
	var refresh := _find_action_button("refresh")
	if refresh != null and _control_has_point(refresh, screen):
		return "refresh"
	var ret := _find_action_button("return_to_main")
	if ret != null and _control_has_point(ret, screen):
		return "return_to_title"
	var close_b := close_x_button()
	if close_b != null and _control_has_point(close_b, screen):
		return "close"
	var header := find_child("CommandCenterHeader", true, false) as Control
	if _control_has_point(header, screen):
		return "header"
	return ""


## One click for a live-pointer hit. Refresh also emits pressed once per frame.
func activate_live_pointer(screen: Vector2) -> String:
	var kind := live_pointer_target(screen)
	if kind == "refresh":
		var am := _audio_node()
		var btn := _find_action_button("refresh")
		if am != null and am.has_method("activate_button"):
			am.call("activate_button", btn)
		elif btn != null:
			btn.pressed.emit()
		return "refresh"
	if kind == "return_to_title":
		var ret := _find_action_button("return_to_main")
		_play_live_click(ret)
		_return_to_title()
		return "return_to_title"
	if kind == "close":
		_play_live_click(close_x_button())
		return "close"
	if kind == "header":
		_play_live_click(find_child("CommandCenterHeader", true, false))
		return "header"
	return ""


func _play_live_click(source: Object) -> void:
	var am := _audio_node()
	if am != null and am.has_method("play_ui_click"):
		am.call("play_ui_click", source)


func _on_audio_mute_toggled(on: bool) -> void:
	var audio := _audio_node()
	if audio != null and audio.has_method("set_muted"):
		audio.call("set_muted", on)


func _add_tutorial_button(parent: VBoxContainer) -> void:
	if _DadBuild.hide("tutorial"):
		return
	var btn := Button.new()
	btn.name = "BtnTutorial"
	btn.text = "?  Tutorial"
	btn.tooltip_text = "Walk through the basics again: time, map modes, war, battle, saving and how the game ends."
	btn.custom_minimum_size = Vector2(0, 38)
	btn.focus_mode = Control.FOCUS_ALL
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.pressed.connect(_on_tutorial_pressed)
	RetrowaveTheme.style_secondary_button(btn)
	parent.add_child(btn)


func _add_first_session_settings(parent: VBoxContainer) -> void:
	var hdr := Label.new()
	hdr.name = "GameSettingsHeader"
	hdr.text = "GAME"
	RetrowaveTheme.style_column_header(hdr)
	parent.add_child(hdr)
	var sub := Label.new()
	sub.name = "TutorialSettingsHeader"
	sub.text = "TUTORIAL"
	RetrowaveTheme.style_column_header(sub)
	parent.add_child(sub)
	var row := HBoxContainer.new()
	row.name = "FirstSessionGuideRow"
	row.custom_minimum_size = Vector2(0, 32)
	parent.add_child(row)
	var lab := Label.new()
	lab.text = "Show on new Germany 1936 games"
	lab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(lab)
	row.add_child(lab)
	var toggle := CheckButton.new()
	toggle.name = "FirstSessionGuideToggle"
	toggle.focus_mode = Control.FOCUS_ALL
	toggle.button_pressed = _guide_enabled()
	toggle.toggled.connect(_on_guide_toggled)
	row.add_child(toggle)
	var state := Label.new()
	state.name = "FirstSessionGuideState"
	state.text = "On" if toggle.button_pressed else "Off"
	state.custom_minimum_size = Vector2(36, 0)
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	state.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	state.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	row.add_child(state)
	var hint := Label.new()
	hint.name = "FirstSessionGuideHelper"
	hint.text = _first_session_helper_text()
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	parent.add_child(hint)
	var restart := Button.new()
	restart.name = "BtnRestartGuide"
	restart.text = ""
	restart.tooltip_text = "Start the tutorial again from step 1 on this map. Your game, units and date stay as they are."
	restart.focus_mode = Control.FOCUS_ALL
	restart.process_mode = Node.PROCESS_MODE_ALWAYS
	restart.mouse_filter = Control.MOUSE_FILTER_STOP
	restart.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	restart.custom_minimum_size = Vector2(0, 34)
	restart.pressed.connect(_confirm_restart_tutorial)
	RetrowaveTheme.style_secondary_button(restart)
	_add_restart_tutorial_face(restart)
	parent.add_child(restart)
	# M1-B2 history briefing. Additive.
	var brow := HBoxContainer.new()
	brow.name = "HistoryBriefingRow"
	brow.custom_minimum_size = Vector2(0, 32)
	parent.add_child(brow)
	var blab := Label.new()
	blab.text = "Show history briefing on new campaigns"
	blab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	blab.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_body_label(blab)
	brow.add_child(blab)
	var btog := CheckButton.new()
	btog.name = "HistoryBriefingToggle"
	btog.focus_mode = Control.FOCUS_ALL
	btog.button_pressed = _briefing_enabled()
	btog.toggled.connect(_on_briefing_toggled)
	brow.add_child(btog)
	var breplay := Button.new()
	breplay.name = "BtnReplayBriefing"
	breplay.text = "Replay history briefing"
	breplay.tooltip_text = "Play the 1936 history briefing again on this map. The clock pauses if it was running, then returns to how it was."
	breplay.focus_mode = Control.FOCUS_ALL
	breplay.process_mode = Node.PROCESS_MODE_ALWAYS
	breplay.mouse_filter = Control.MOUSE_FILTER_STOP
	breplay.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	breplay.custom_minimum_size = Vector2(0, 34)
	breplay.pressed.connect(_on_replay_briefing)
	RetrowaveTheme.style_secondary_button(breplay)
	parent.add_child(breplay)


func _add_restart_tutorial_face(restart: Button) -> void:
	var face := HBoxContainer.new()
	face.name = "RestartTutorialFace"
	face.mouse_filter = Control.MOUSE_FILTER_IGNORE
	face.set_anchors_preset(Control.PRESET_FULL_RECT)
	face.offset_left = 8.0
	face.offset_right = -8.0
	face.alignment = BoxContainer.ALIGNMENT_CENTER
	face.add_theme_constant_override("separation", 8)
	restart.add_child(face)
	var ring := Panel.new()
	ring.name = "RestartTutorialMark"
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.custom_minimum_size = Vector2(16, 16)
	ring.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ring_style := StyleBoxFlat.new()
	ring_style.bg_color = Color(0, 0, 0, 0)
	ring_style.border_color = RetrowaveTheme.CYAN
	ring_style.set_border_width_all(1)
	ring_style.set_corner_radius_all(8)
	ring.add_theme_stylebox_override("panel", ring_style)
	face.add_child(ring)
	var mark := Label.new()
	mark.text = "?"
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.set_anchors_preset(Control.PRESET_FULL_RECT)
	mark.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	mark.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	mark.add_theme_font_size_override("font_size", 11)
	mark.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	ring.add_child(mark)
	var words := HBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	words.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	words.alignment = BoxContainer.ALIGNMENT_CENTER
	words.add_theme_constant_override("separation", 6)
	face.add_child(words)
	var shown := Label.new()
	shown.name = "RestartTutorialLabel"
	shown.text = "Restart tutorial"
	shown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	shown.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	shown.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	shown.add_theme_font_size_override("font_size", 15)
	shown.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
	words.add_child(shown)
	var suffix := Label.new()
	suffix.name = "RestartTutorialSuffix"
	suffix.text = "from step 1"
	suffix.mouse_filter = Control.MOUSE_FILTER_IGNORE
	suffix.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	suffix.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	suffix.add_theme_font_size_override("font_size", 13)
	suffix.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	words.add_child(suffix)


func _guide_node() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("FirstSessionGuide")


func _guide_enabled() -> bool:
	var g := _guide_node()
	if g != null and g.has_method("is_guide_enabled"):
		return bool(g.call("is_guide_enabled"))
	return false


func _guide_completed() -> bool:
	var g := _guide_node()
	if g != null and g.has_method("is_guide_completed"):
		return bool(g.call("is_guide_completed"))
	return false


func _first_session_helper_text() -> String:
	var done := "yes" if _guide_completed() else "no"
	return "Runs until you finish or skip it. Finished: %s" % done


func _on_guide_toggled(on: bool) -> void:
	var g := _guide_node()
	if g != null and g.has_method("set_guide_enabled"):
		g.call("set_guide_enabled", on)
	var state := find_child("FirstSessionGuideState", true, false) as Label
	if state != null:
		state.text = "On" if on else "Off"
	var hint := find_child("FirstSessionGuideHelper", true, false) as Label
	if hint != null:
		hint.text = _first_session_helper_text()


func _confirm_restart_tutorial() -> void:
	var dlg := ConfirmationDialog.new()
	dlg.title = "Tutorial"
	dlg.dialog_text = "Restart the tutorial on this map? Your game keeps running as is."
	dlg.ok_button_text = "Restart tutorial"
	dlg.cancel_button_text = "Cancel"
	dlg.confirmed.connect(func() -> void:
		_replay_tutorial(false)
		dlg.queue_free()
	)
	dlg.canceled.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered()


func _on_tutorial_pressed() -> void:
	if _living_title_is_up():
		_replay_tutorial(true)
		return
	_confirm_restart_tutorial()


func _replay_tutorial(from_title: bool) -> void:
	var g := _guide_node()
	if g != null and g.has_method("replay"):
		g.call("replay", from_title)
	if not from_title:
		_force_close()


func _briefing_enabled() -> bool:
	var g := _guide_node()
	if g != null and g.has_method("is_briefing_enabled"):
		return bool(g.call("is_briefing_enabled"))
	return bool(_HistoryBriefingDomain.call("is_enabled"))


func _on_briefing_toggled(on: bool) -> void:
	var g := _guide_node()
	if g != null and g.has_method("set_briefing_enabled"):
		g.call("set_briefing_enabled", on)
		return
	_HistoryBriefingDomain.call("set_enabled", on)


func _on_replay_briefing() -> void:
	if _living_title_is_up():
		return
	var g := _guide_node()
	# Fix Round 1: close Settings first. While it is open it holds the overlay
	# clock lock, so the guide saw a paused clock and the lock release then
	# restored the running clock under the replay. Closing first restores the
	# real clock state, so the replay can pause it and hand it back on exit.
	_force_close()
	if g != null and is_instance_valid(g) and g.has_method("replay_briefing"):
		g.call("replay_briefing")


func _add_action_button(parent: VBoxContainer, text: String, id: String, primary: bool, danger: bool = false) -> void:
	var btn := Button.new()
	btn.text = text
	btn.custom_minimum_size = Vector2(0, 38)
	btn.focus_mode = Control.FOCUS_ALL
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.set_meta("eoa_cc_action", id)
	if id == "refresh":
		btn.name = "RefreshSaveList"
	elif id == "return_to_main":
		btn.name = "BtnReturnToTitle"
	elif id == "exit":
		btn.name = "BtnQuit"
	# Press, not release. GameActionsScroll used to eat the first click:
	# deadzone 0 treated a 1px move as a drag, so `pressed` never fired
	# until a second, still click. One emit on button-down.
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	# Bind by string id (stable); avoid async signal sinks that drop without await.
	btn.pressed.connect(_on_action.bind(id))
	if danger:
		RetrowaveTheme.style_danger_button(btn)
	elif primary:
		RetrowaveTheme.style_primary_button(btn)
	else:
		RetrowaveTheme.style_secondary_button(btn)
	parent.add_child(btn)


func _on_living_nation_pressed(tag: String) -> void:
	var year := 1936
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_current_year"):
		year = int(TimeManager.get_current_year())
	var out: Dictionary = apply_living_campaign_pick(tag, year)
	_refresh_living_campaign_buttons()
	_set_status("Playing %s · %d" % [str(out.get("player_tag", tag)), int(out.get("year", year))])
	_toast("Campaign · %s %d" % [str(out.get("player_tag", tag)), int(out.get("year", year))], 2.5)


func _on_living_era_pressed(year: int) -> void:
	var tag := "GER"
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		tag = str(LeaderManager.get_player_country_tag())
	var out: Dictionary = apply_living_campaign_pick(tag, year)
	_refresh_living_campaign_buttons()
	_set_status("Playing %s · %d" % [str(out.get("player_tag", tag)), int(out.get("year", year))])
	_toast("Era · %d" % int(out.get("year", year)), 2.5)


## Read-only path progress on the existing Command Center column.
## The node is absent unless EOA_VICTORY_PATHS=1, so the flag-off tree matches main.
func _add_victory_paths_readout(parent: Node) -> void:
	if parent == null:
		return
	if typeof(GameData) == TYPE_NIL or not GameData.has_method("victory_paths_enabled"):
		return
	if not bool(GameData.victory_paths_enabled()):
		return
	var text := _victory_paths_readout_text()
	## menu_panel_frame_512 draws 48px of chrome; PanelContainer content
	## margin is 40. Inset the block so the first glyph of Conquest is not
	## painted under the frame at 1280.
	var block := MarginContainer.new()
	block.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	block.add_theme_constant_override("margin_left", 12)
	block.add_theme_constant_override("margin_right", 12)
	block.add_theme_constant_override("margin_top", 0)
	block.add_theme_constant_override("margin_bottom", 0)
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 4)
	var heading := Label.new()
	heading.name = "VictoryPathsHeading"
	heading.text = "Victory Paths"
	heading.mouse_filter = Control.MOUSE_FILTER_IGNORE
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_column_header(heading)
	var label := Label.new()
	label.name = "VictoryPathsReadout"
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.clip_text = false
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_body_label(label)
	col.add_child(heading)
	col.add_child(label)
	block.add_child(col)
	parent.add_child(block)


func _victory_paths_readout_text() -> String:
	var text := ""
	if typeof(GameData) != TYPE_NIL and GameData.has_method("victory_paths_progress_text"):
		text = str(GameData.victory_paths_progress_text()).strip_edges()
	if not text.is_empty():
		return text
	return _victory_paths_zero_state_text()


func _victory_paths_zero_state_text() -> String:
	var fallback := "Conquest · 0/6 enemy capitals\nAtomic · 0/30\nArsenal of the World · 0% · 0/90\nScore · 0"
	var vp: GDScript = load("res://scripts/core/VictoryPathsDomain.gd") as GDScript
	if vp == null or not vp.has_method("load_rules"):
		return fallback
	var loaded: Variant = vp.call("load_rules")
	if not (loaded is Dictionary):
		return fallback
	var rules: Dictionary = loaded as Dictionary
	var paths_v: Variant = rules.get("paths", {})
	var paths: Dictionary = paths_v if paths_v is Dictionary else {}
	var order: Array = []
	var listed: Variant = rules.get("priority", [])
	if listed is Array:
		for item in listed as Array:
			var pid := str(item).strip_edges()
			if not pid.is_empty() and pid not in order:
				order.append(pid)
	for k in paths.keys():
		var extra := str(k)
		if extra not in order:
			order.append(extra)
	var enemy_n := 6
	var majors_v: Variant = rules.get("majors", [])
	if majors_v is Array:
		enemy_n = maxi((majors_v as Array).size() - 1, 1)
	var lines: PackedStringArray = PackedStringArray()
	for pid_v in order:
		var pid := str(pid_v)
		if not paths.has(pid):
			continue
		var path_v: Variant = paths[pid]
		if not (path_v is Dictionary):
			continue
		var path: Dictionary = path_v
		if bool(path.get("disabled", false)) or not bool(path.get("enabled", false)):
			continue
		var title := str(path.get("title", pid))
		if pid == "conquest":
			lines.append("%s · 0/%d enemy capitals" % [title, enemy_n])
		elif pid == "atomic":
			lines.append("%s · 0/%d" % [title, int(path.get("hold_days", 30))])
		elif pid == "arsenal":
			lines.append("%s · 0%% · 0/%d" % [title, int(path.get("sustain_days", 90))])
		else:
			lines.append("%s · 0" % title)
	if lines.is_empty():
		return fallback
	return "\n".join(lines)


func _refresh_living_campaign_buttons() -> void:
	var tag := "GER"
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		tag = str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
	var year := 1936
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("get_current_year"):
		year = int(TimeManager.get_current_year())
	for k in _nation_btns.keys():
		var btn: Button = _nation_btns[k]
		if btn == null or not is_instance_valid(btn):
			continue
		if str(k) == tag:
			RetrowaveTheme.style_primary_button(btn)
		else:
			RetrowaveTheme.style_secondary_button(btn)
	for yk in _era_btns.keys():
		var ebtn: Button = _era_btns[yk]
		if ebtn == null or not is_instance_valid(ebtn):
			continue
		if int(yk) == year:
			RetrowaveTheme.style_primary_button(ebtn)
		else:
			RetrowaveTheme.style_secondary_button(ebtn)


func _on_action(id: String) -> void:
	print("MainMenu: action=", id)
	match id:
		"save":
			_save_to_slot("quicksave")
		"save_as":
			_open_save_as_dialog()
		"refresh":
			_refresh_save_list()
			_set_status("Save list refreshed.")
		"trade_market":
			_open_trade_market()
		"help":
			_show_help()
		"return_to_main":
			_return_to_title()
		"exit":
			_closing = true
			_pause_game(false)
			menu_closed.emit()
			get_tree().quit()
		"debug":
			if not DebugOverlay.dev_menu_allowed():
				return
			var dbg: Node = get_tree().root.get_node_or_null("DebugOverlay")
			if dbg != null and dbg.has_method("toggle"):
				dbg.call("toggle")
		_:
			_set_status("Option: %s" % id)


func _slm() -> Node:
	# Prefer autoload path (always present after boot).
	if get_tree() != null and get_tree().root != null:
		var n: Node = get_tree().root.get_node_or_null("/root/SaveLoadManager")
		if n != null:
			return n
	return null


func _save_to_slot(slot: String) -> void:
	## Synchronous save on pressed (deferred only for list refresh). No await —
	## async coroutines from Button.pressed were easy to lose / appear as "nothing happens".
	var slm := _slm()
	if slm == null or not slm.has_method("save_game_detailed"):
		_set_status("SAVE FAILED: SaveLoadManager missing")
		_toast("Save system unavailable.", 3.0, true)
		push_error("MainMenu: SaveLoadManager missing")
		return
	var kind := "manual"
	if slm.has_method("slot_kind"):
		kind = str(slm.call("slot_kind", slot))
	if kind == "auto":
		_set_status("Autosave is written by the game. Choose a manual slot.")
		_toast("Autosave is written by the game.", 2.5, true)
		return
	var occupied := false
	if slm.has_method("slot_is_occupied"):
		occupied = bool(slm.call("slot_is_occupied", slot))
	# Quicksave overwrites without a dialog. Occupied manual slots confirm.
	if occupied and kind != "quick":
		_open_overwrite_confirm(slot)
		return
	_write_slot(slot)


func _write_slot(slot: String) -> void:
	var slm := _slm()
	if slm == null or not slm.has_method("save_game_detailed"):
		_set_status("SAVE FAILED: SaveLoadManager missing")
		return
	_set_status("Saving \"%s\"… (large boards take a few seconds)" % slot)
	print("MainMenu: saving slot=", slot)
	var result: Dictionary = slm.call("save_game_detailed", slot)
	if bool(result.get("ok", false)):
		var abs_p := str(result.get("absolute_path", result.get("path", "")))
		var kb := int(int(result.get("bytes", 0)) / 1024)
		_set_status("Saved \"%s\" · %d KB · %s" % [slot, kb, abs_p])
		print("MainMenu: save ok → %s (%d bytes)" % [abs_p, int(result.get("bytes", 0))])
		call_deferred("_refresh_save_list")
	else:
		var err := str(result.get("error", "Save failed"))
		_set_status("SAVE FAILED: %s" % err)
		_toast(err, 4.0, true)
		push_error("MainMenu: %s" % err)


func _refresh_save_list() -> void:
	if _save_list_vbox == null or not is_instance_valid(_save_list_vbox):
		return
	# Free immediately so a rewritten autosave does not leave a stale card
	# (queue_free keeps the old SlotCard_* in the tree until the frame ends).
	# Callers must reach here after Apply/Save `pressed` returns (deferred notify).
	while _save_list_vbox.get_child_count() > 0:
		var stale: Node = _save_list_vbox.get_child(0)
		_save_list_vbox.remove_child(stale)
		stale.free()

	var slm := _slm()
	if slm == null:
		var err := Label.new()
		err.text = "Save system unavailable."
		_save_list_vbox.add_child(err)
		return

	var path_hint := Label.new()
	var glob := ""
	if slm.has_method("get_saves_dir_global"):
		glob = str(slm.call("get_saves_dir_global"))
	path_hint.text = "Folder: %s" % (glob if not glob.is_empty() else "user://saves/")
	path_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(path_hint)
	_save_list_vbox.add_child(path_hint)

	var rows: Array = []
	if slm.has_method("list_slots_for_ui"):
		rows = slm.call("list_slots_for_ui")
	elif slm.has_method("list_saves"):
		for s in slm.call("list_saves"):
			if typeof(s) == TYPE_DICTIONARY:
				var ent: Dictionary = s
				ent["occupied"] = true
				ent["can_load"] = true
				ent["label"] = str(ent.get("slot", "?"))
				rows.append(ent)

	if rows.is_empty():
		var empty := Label.new()
		empty.text = "No slots — use Save Game or Save As…"
		_save_list_vbox.add_child(empty)
		return

	for info in rows:
		if typeof(info) != TYPE_DICTIONARY:
			continue
		_save_list_vbox.add_child(_make_save_row(info))


func _make_save_row(info: Dictionary) -> Control:
	var slot := str(info.get("slot", ""))
	var meta: Dictionary = info.get("metadata", {}) as Dictionary
	var occupied := bool(info.get("occupied", false))
	var label := str(info.get("label", slot))

	var row := PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 112)
	row.name = "SlotCard_%s" % slot
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_detail_panel_flat(row)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 6)
	row.add_child(outer)

	var title_row := HBoxContainer.new()
	outer.add_child(title_row)

	var badge := str(info.get("kind_badge", ""))
	var nation_line := str(info.get("nation_line", ""))
	var when_line := str(info.get("when_line", ""))
	var name_l := Label.new()
	name_l.name = "SlotTitle"
	if badge.is_empty():
		name_l.text = label if not label.is_empty() else slot
	else:
		name_l.text = "%s   %s" % [slot, badge]
	name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.add_theme_font_size_override("font_size", 14)
	RetrowaveTheme.style_column_header(name_l)
	title_row.add_child(name_l)

	var st := Label.new()
	st.name = "SlotStatus"
	st.text = "occupied" if occupied else "empty"
	RetrowaveTheme.style_body_label(st)
	if occupied:
		st.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	title_row.add_child(st)

	var detail := Label.new()
	detail.name = "SlotDetail"
	var unreadable := bool(info.get("unreadable", false)) or nation_line.find("unreadable") >= 0
	if unreadable:
		detail.text = "%s\n%s" % [
			nation_line if not nation_line.is_empty() else "Save unreadable",
			when_line if not when_line.is_empty() else "Save unreadable",
		]
		st.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
		st.text = "unreadable"
	elif occupied and not nation_line.is_empty():
		detail.text = "%s\n%s" % [nation_line, when_line]
	elif occupied:
		detail.text = _format_detail(meta)
	else:
		detail.text = "Empty slot — press Save to write here"
	detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(detail)
	outer.add_child(detail)

	var actions := HBoxContainer.new()
	actions.add_theme_constant_override("separation", 8)
	outer.add_child(actions)

	var load_b := Button.new()
	load_b.text = "Load"
	load_b.custom_minimum_size = Vector2(80, 32)
	load_b.disabled = not occupied
	load_b.mouse_filter = Control.MOUSE_FILTER_STOP
	load_b.set_meta("eoa_load_slot", slot)
	load_b.pressed.connect(_on_load_slot.bind(slot))
	RetrowaveTheme.style_primary_button(load_b)
	actions.add_child(load_b)

	var save_b := Button.new()
	save_b.text = "Save"
	save_b.custom_minimum_size = Vector2(80, 32)
	var can_save := bool(info.get("can_save", true))
	save_b.disabled = not can_save
	save_b.tooltip_text = "Autosave is written by the game." if not can_save else "Write current game into this slot"
	save_b.mouse_filter = Control.MOUSE_FILTER_STOP
	save_b.pressed.connect(_save_to_slot.bind(slot))
	RetrowaveTheme.style_secondary_button(save_b)
	actions.add_child(save_b)

	var ren_b := Button.new()
	ren_b.text = "Rename"
	ren_b.custom_minimum_size = Vector2(80, 32)
	ren_b.disabled = not occupied
	ren_b.pressed.connect(_open_rename.bind(slot))
	RetrowaveTheme.style_secondary_button(ren_b)
	actions.add_child(ren_b)

	var del_b := Button.new()
	del_b.text = "Delete"
	del_b.custom_minimum_size = Vector2(80, 32)
	del_b.disabled = not occupied
	del_b.pressed.connect(_open_delete.bind(slot))
	RetrowaveTheme.style_danger_button(del_b)
	actions.add_child(del_b)

	return row


func _format_detail(meta: Dictionary) -> String:
	if meta.is_empty():
		return "Occupied (no metadata)"
	var parts: PackedStringArray = []
	var sc := str(meta.get("scenario_id", "")).strip_edges()
	var tag := str(meta.get("player_tag", "")).strip_edges()
	var ts := str(meta.get("timestamp", meta.get("last_played", ""))).strip_edges()
	var ver := str(meta.get("game_version", "")).strip_edges()
	if not sc.is_empty():
		parts.append(sc.replace("_", " "))
	if not tag.is_empty():
		parts.append(tag)
	if not ts.is_empty():
		parts.append(ts.substr(0, mini(19, ts.length())))
	if not ver.is_empty():
		parts.append("v%s" % ver)
	return " · ".join(parts) if parts.size() > 0 else "Occupied"


func _on_load_slot(slot: String) -> void:
	# The same press is delivered by window_input and again by the viewport.
	if _closing:
		print("EOA_LOAD_APPLY skip duplicate slot=%s via=cc" % slot)
		return
	var slm := _slm()
	if slm != null and slm.has_method("load_confirm_required") and bool(slm.call("load_confirm_required", slot)):
		_open_load_confirm(slot)
		return
	_load_slot_now(slot)


func _load_slot_now(slot: String) -> void:
	if _closing:
		print("EOA_LOAD_APPLY skip duplicate slot=%s via=cc" % slot)
		return
	print("MainMenu: load slot=", slot)
	var slm := _slm()
	if slm == null or not slm.has_method("load_game_detailed"):
		_set_status("LOAD FAILED: SaveLoadManager missing")
		_toast("Load system unavailable.", 3.0, true)
		return
	if slm.has_method("check_scenario_compatibility"):
		var compat: Dictionary = slm.call("check_scenario_compatibility", slot)
		if not compat.get("compatible", true):
			var msg := "Scenario mismatch: save is %s, current is %s." % [
				str(compat.get("saved_scenario", "?")),
				str(compat.get("current_scenario", "?")),
			]
			_set_status(msg)
			_toast(msg, 3.5, true)
			return
	_set_status("Loading \"%s\"…" % slot)
	var result: Dictionary = slm.call("load_game_detailed", slot)
	if bool(result.get("duplicate", false)):
		print("EOA_LOAD_APPLY skip duplicate slot=%s via=cc" % slot)
		return
	if bool(result.get("ok", false)):
		_set_status("Loaded \"%s\"" % slot)
		_toast("Loaded %s" % slot, 2.0)
		print("MainMenu: load ok → %s" % slot)
		_sync_hud_after_load()
		# Closing the menu must not put the pre-menu clock back over the save.
		set_meta("eoa_loaded_clock", true)
		_force_close()
	else:
		var err := str(result.get("error", "Load failed"))
		_set_status("LOAD FAILED: %s" % err)
		_toast(err, 3.5, true)
		push_error("MainMenu: load failed %s" % err)


func _sync_hud_after_load() -> void:
	var top_bar: Node = null
	if get_tree() != null:
		top_bar = TopInfoBar.find_in_tree(get_tree())
	if top_bar != null:
		if top_bar.has_method("_update_date_time"):
			top_bar.call("_update_date_time")
		if top_bar.has_method("_update_resources"):
			top_bar.call("_update_resources")


func _ensure_dialogs() -> void:
	_delete_confirm = ConfirmationDialog.new()
	_delete_confirm.title = "Delete save"
	_delete_confirm.confirmed.connect(_on_delete_confirmed)
	add_child(_delete_confirm)

	_rename_dialog = AcceptDialog.new()
	_rename_dialog.title = "Rename save"
	_rename_dialog.ok_button_text = "Rename"
	_rename_dialog.confirmed.connect(_on_rename_confirmed)
	_rename_field = LineEdit.new()
	_rename_field.placeholder_text = "New slot name"
	_rename_dialog.add_child(_rename_field)
	add_child(_rename_dialog)

	_save_as_dialog = AcceptDialog.new()
	_save_as_dialog.title = "Save As"
	_save_as_dialog.ok_button_text = "Save"
	_save_as_dialog.confirmed.connect(_on_save_as_confirmed)
	_save_as_field = LineEdit.new()
	_save_as_field.placeholder_text = "Slot name (e.g. campaign_01)"
	_save_as_dialog.add_child(_save_as_field)
	add_child(_save_as_dialog)


func _open_save_as_dialog() -> void:
	_save_as_field.text = ""
	_save_as_dialog.popup_centered(Vector2i(420, 140))
	_save_as_field.grab_focus()


func _on_save_as_confirmed() -> void:
	var slot := _sanitize_slot_name(_save_as_field.text)
	if slot.is_empty():
		_toast("Enter letters, numbers, underscore.", 2.5, true)
		return
	_save_to_slot(slot)


## One confirm applies at most one Load / Save first / danger action.
var _confirm_action_taken := false


func _confirm_visible() -> bool:
	return _confirm_layer != null and is_instance_valid(_confirm_layer) and _confirm_layer.visible


## The confirm host covers the viewport and owns every click until it closes.
## MapRenderer must not treat those points as Command Center chrome or actions.
func confirm_contains_point(screen: Vector2) -> bool:
	if not _confirm_visible():
		return false
	if not _confirm_layer.is_visible_in_tree():
		return false
	return _confirm_layer.get_global_rect().has_point(screen)


func _begin_confirm_action() -> bool:
	if _confirm_action_taken:
		return false
	_confirm_action_taken = true
	return true


func _dismiss_confirm() -> void:
	if _confirm_layer != null and is_instance_valid(_confirm_layer):
		_confirm_layer.queue_free()
	_confirm_layer = null


func _confirm_blocks_event(event: InputEvent) -> bool:
	if not _confirm_visible() or event == null:
		return false
	if _is_live_escape_event(event):
		_dismiss_confirm()
		_pending_delete_slot = ""
		return true
	if not (event is InputEventKey):
		return false
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return false
	var accept := key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER or key.physical_keycode == KEY_ENTER
	if not accept and key.is_action_pressed("ui_accept"):
		accept = true
	if not accept:
		return false
	# Delete: Enter does nothing. Other confirms: Enter confirms.
	if _confirm_layer != null and str(_confirm_layer.name) == "DeleteSaveConfirm":
		return true
	_activate_confirm()
	return true


func _activate_confirm() -> void:
	if _confirm_layer == null or not is_instance_valid(_confirm_layer):
		return
	var btn: Node = _confirm_layer.find_child("BtnLoad", true, false)
	if btn == null:
		btn = _confirm_layer.find_child("BtnDanger", true, false)
	if btn is BaseButton:
		(btn as BaseButton).pressed.emit()


func _open_text_confirm(node_name: String, title: String, body: String, action_label: String, on_action: Callable, save_first_slot: String = "") -> void:
	_dismiss_confirm()
	_confirm_action_taken = false
	if _root == null or not is_instance_valid(_root):
		return
	var host := Control.new()
	host.name = node_name
	host.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.mouse_filter = Control.MOUSE_FILTER_STOP
	host.process_mode = Node.PROCESS_MODE_ALWAYS
	host.z_index = 40
	_root.add_child(host)
	_confirm_layer = host
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.45)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	host.add_child(dim)
	var panel := Panel.new()
	panel.name = "ConfirmPanel"
	panel.custom_minimum_size = Vector2(420, 180)
	panel.size = Vector2(420, 180)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var style := StyleBoxFlat.new()
	style.bg_color = RetrowaveTheme.BG_PANEL
	style.border_color = RetrowaveTheme.WARNING
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	panel.add_theme_stylebox_override("panel", style)
	var vp := Vector2(960, 680)
	if get_viewport() != null:
		vp = get_viewport().get_visible_rect().size
	panel.position = Vector2(maxf(8.0, (vp.x - 420.0) * 0.5), maxf(8.0, (vp.y - 180.0) * 0.5))
	host.add_child(panel)
	var title_l := Label.new()
	title_l.name = "ConfirmTitle"
	title_l.text = title
	title_l.position = Vector2(16, 14)
	title_l.size = Vector2(388, 28)
	title_l.add_theme_font_size_override("font_size", 16)
	title_l.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
	panel.add_child(title_l)
	var body_l := Label.new()
	body_l.name = "ConfirmBody"
	body_l.text = body
	body_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body_l.position = Vector2(16, 48)
	body_l.size = Vector2(388, 68)
	body_l.add_theme_font_size_override("font_size", 14)
	body_l.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
	panel.add_child(body_l)
	var cancel := Button.new()
	cancel.name = "BtnCancel"
	cancel.text = "Cancel"
	cancel.position = Vector2(300, 128)
	cancel.custom_minimum_size = Vector2(104, 36)
	cancel.focus_mode = Control.FOCUS_ALL
	cancel.process_mode = Node.PROCESS_MODE_ALWAYS
	# Press fires even when a later release is eaten by the map.
	cancel.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	cancel.pressed.connect(func() -> void:
		_pending_delete_slot = ""
		_dismiss_confirm()
	)
	RetrowaveTheme.style_secondary_button(cancel)
	panel.add_child(cancel)
	if not save_first_slot.is_empty():
		var save_first := Button.new()
		save_first.name = "BtnSaveFirst"
		save_first.text = "Save first"
		save_first.position = Vector2(150, 128)
		save_first.custom_minimum_size = Vector2(140, 36)
		var load_slot := save_first_slot
		save_first.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		save_first.pressed.connect(func() -> void:
			if not _begin_confirm_action():
				return
			_dismiss_confirm()
			_write_slot("quicksave")
			_load_slot_now(load_slot)
		)
		RetrowaveTheme.style_secondary_button(save_first)
		panel.add_child(save_first)
		var load_b := Button.new()
		load_b.name = "BtnLoad"
		load_b.text = action_label
		load_b.position = Vector2(16, 128)
		load_b.custom_minimum_size = Vector2(120, 36)
		load_b.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		load_b.pressed.connect(func() -> void:
			if not _begin_confirm_action():
				return
			_dismiss_confirm()
			on_action.call()
		)
		RetrowaveTheme.style_primary_button(load_b)
		panel.add_child(load_b)
	else:
		var danger := Button.new()
		danger.name = "BtnDanger"
		danger.text = action_label
		danger.position = Vector2(16, 128)
		danger.custom_minimum_size = Vector2(140, 36)
		danger.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		danger.pressed.connect(func() -> void:
			if not _begin_confirm_action():
				return
			_dismiss_confirm()
			on_action.call()
		)
		RetrowaveTheme.style_danger_button(danger)
		panel.add_child(danger)
	cancel.call_deferred("grab_focus")


func _open_overwrite_confirm(slot: String) -> void:
	var blurb := "'%s' will be replaced. This can't be undone." % slot
	var slm := _slm()
	if slm != null and slm.has_method("slot_replace_blurb"):
		blurb = str(slm.call("slot_replace_blurb", slot))
	_open_text_confirm("OverwriteSaveConfirm", "Overwrite save?", blurb, "Overwrite", _write_slot.bind(slot))


func _open_load_confirm(slot: String) -> void:
	_open_text_confirm(
		"LoadUnsavedConfirm",
		"Load '%s'?" % slot,
		"Progress since your last save will be lost.",
		"Load",
		_load_slot_now.bind(slot),
		slot
	)


func open_delete_confirm(slot: String) -> void:
	_open_delete(slot)


func _open_delete(slot: String) -> void:
	_pending_delete_slot = slot
	_open_text_confirm(
		"DeleteSaveConfirm",
		"Delete save?",
		"'%s' will be permanently deleted." % slot,
		"Delete",
		_on_delete_confirmed
	)


func _on_delete_confirmed() -> void:
	var slot := _pending_delete_slot
	_pending_delete_slot = ""
	var slm := _slm()
	if slot.is_empty() or slm == null:
		return
	if slm.has_method("delete_save") and slm.call("delete_save", slot):
		_set_status("Deleted \"%s\"" % slot)
		_refresh_save_list()
	else:
		_set_status("Could not delete \"%s\"" % slot)


func _open_rename(slot: String) -> void:
	_pending_rename_slot = slot
	_rename_field.text = slot
	_rename_dialog.popup_centered(Vector2i(400, 140))
	_rename_field.grab_focus()


func _on_rename_confirmed() -> void:
	var old_s := _pending_rename_slot
	var new_s := _sanitize_slot_name(_rename_field.text)
	_pending_rename_slot = ""
	if old_s.is_empty() or new_s.is_empty() or new_s == old_s:
		return
	var slm := _slm()
	if slm and slm.has_method("rename_save") and slm.call("rename_save", old_s, new_s):
		_set_status("Renamed \"%s\" → \"%s\"" % [old_s, new_s])
		_refresh_save_list()
	else:
		_toast("Rename failed.", 2.5, true)


func _sanitize_slot_name(raw: String) -> String:
	var s := raw.strip_edges().to_lower().replace(" ", "_")
	var cleaned := ""
	for i in s.length():
		var ch := s[i]
		var code := ch.unicode_at(0)
		var ok := (code >= 97 and code <= 122) or (code >= 48 and code <= 57) or ch == "_" or ch == "-"
		if ok:
			cleaned += ch
	return cleaned


func _open_trade_market() -> void:
	var existing := get_tree().root.get_node_or_null("TradeMarketView")
	if existing != null:
		existing.queue_free()
		_toast("Trade market closed.", 1.5)
		return
	var packed := load("res://scenes/ui/TradeMarketView.tscn")
	if packed == null:
		_toast("Trade Market not available.", 2.5, true)
		return
	var view = packed.instantiate()
	view.name = "TradeMarketView"
	get_tree().root.add_child(view)
	if view.has_method("show_market"):
		view.show_market("PUBLIC")
	elif view.has_method("popup_centered"):
		view.popup_centered(Vector2i(1100, 700))
	_force_close()


func first_session_help_text() -> String:
	if _DadBuild.is_on():
		return (
			"Epochs of Ascendancy — First Session\n\n"
			+ "Command Center: Save / Load slots · pick Germany, Japan, or Italy · 1936 · ESC resumes map\n"
			+ "Title: Click Begin to start as Italy, 1 January 1936, or load a save.\n\n"
			+ "— Session —\n"
			+ "Ctrl+S — Quicksave\n"
			+ "Ctrl+L — Quickload\n"
			+ "Ctrl+Shift+S — Save browser\n"
			+ "ESC — Dismiss overlays / Command Center\n\n"
			+ "— War path —\n"
			+ "B — Live border Fronts\n"
			+ "Shift+I — WarLoop first-session path\n"
			+ "I — EquipmentFlow glyphs\n"
			+ "G — Supply corridor hub → front\n"
			+ "Ctrl+click — Assault adjacent enemy\n\n"
			+ "— Mapmodes —\n"
			+ "F1–F4 political/strain/vitality/development\n"
			+ "F5 supply · F6 loyalty · F7 infra · F8 weather\n"
			+ "F9 resources · Shift+F9 states · Ctrl+F9 terrain\n\n"
			+ "— Navigation —\n"
			+ "Home Europe · Shift+Home world · End Asia · Shift+U unit counters\n\n"
			+ "Default play as Italy, 1 January 1936."
		)
	return (
		"Epochs of Ascendancy — First Session\n\n"
		+ "Command Center: Save / Load slots · pick GER/ENG/FRA/JAP · 1918/1936/2026 · ESC resumes map\n"
		+ "Title: pick scenario date, country, or load a save (map stays live underneath)\n\n"
		+ "— Session —\n"
		+ "Ctrl+S — Quicksave\n"
		+ "Ctrl+L — Quickload\n"
		+ "Ctrl+Shift+S — Save browser\n"
		+ "ESC — Dismiss overlays / Command Center\n\n"
		+ "— War path —\n"
		+ "B — Live border Fronts\n"
		+ "Shift+I — WarLoop first-session path\n"
		+ "I — EquipmentFlow glyphs\n"
		+ "G — Supply corridor hub → front\n"
		+ "Ctrl+click — Assault adjacent enemy\n\n"
		+ "— Mapmodes —\n"
		+ "F1–F4 political/strain/vitality/development\n"
		+ "F5 supply · F6 loyalty · F7 infra · F8 weather\n"
		+ "F9 resources · Shift+F9 states · Ctrl+F9 terrain\n\n"
		+ "— Navigation —\n"
		+ "Home Europe · Shift+Home world · End Asia · Shift+U unit counters\n\n"
		+ "Default F5 play as GER 1936 (Europe Maginot theater). Env EOA_PLAYER_TAG / EOA_START_YEAR still override boot."
	)


func _show_help() -> void:
	var dlg := AcceptDialog.new()
	dlg.title = "Epochs of Ascendancy — First Session"
	dlg.dialog_text = first_session_help_text()
	dlg.confirmed.connect(dlg.queue_free)
	add_child(dlg)
	dlg.popup_centered(Vector2i(560, 420))


func _return_to_title() -> void:
	_closing = true
	_set_status("Reloading…")
	_pause_game(false)
	menu_closed.emit()
	queue_free()
	var tree := get_tree()
	if tree == null:
		return
	_reset_session_and_change_to_title(tree)


func _map_renderer_for_close() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr != null:
		return mr
	if tree.root != null:
		return tree.root.find_child("MapRenderer", true, false)
	return null


func arm_cc_close_release_swallow(pending_press: bool = false) -> void:
	var mr: Node = _map_renderer_for_close()
	if mr != null and mr.has_method("arm_ui_close_release_swallow"):
		mr.call("arm_ui_close_release_swallow", pending_press)


func _on_close_x_button_down() -> void:
	# Real press reached CloseX — do not also poll-close on this hold.
	_close_ptr_poll_held = true
	arm_cc_close_release_swallow()


func close_x_button() -> Button:
	return find_child("CloseX", true, false) as Button


func handle_live_close_pointer(event: InputEvent = null) -> String:
	# Poll / event backup when computerUse never delivers button_down on ✕.
	var btn: Button = close_x_button()
	if btn == null or not is_instance_valid(btn):
		return "none"
	var pts: Array[Vector2] = []
	if event is InputEventMouse:
		var em: InputEventMouse = event as InputEventMouse
		pts.append(em.position)
		pts.append(em.global_position)
	var vp: Viewport = get_viewport()
	if vp != null:
		pts.append(vp.get_mouse_position())
	var ds_mouse: Vector2i = DisplayServer.mouse_get_position()
	pts.append(Vector2(float(ds_mouse.x), float(ds_mouse.y)))
	var rect: Rect2 = btn.get_global_rect()
	var over: bool = false
	for p in pts:
		if rect.has_point(p):
			over = true
			break
	if not over:
		return "miss"
	arm_cc_close_release_swallow(event == null)
	_force_close()
	return "close"


func _os_left_button_held() -> bool:
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return true
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	return (int(DisplayServer.mouse_get_button_state()) & int(MOUSE_BUTTON_MASK_LEFT)) != 0


func _poll_close_x_just_pressed() -> bool:
	var held: bool = _os_left_button_held()
	if held:
		if _close_ptr_poll_held:
			return false
		_close_ptr_poll_held = true
		return true
	_close_ptr_poll_held = false
	return false


func _process(_delta: float) -> void:
	if _closing:
		return
	if _poll_close_x_just_pressed():
		handle_live_close_pointer(null)


func _clear_title_pending_pointer() -> void:
	var tree := get_tree()
	if tree == null:
		return
	var stack: Array[Node] = []
	if tree.root != null:
		stack.append(tree.root)
	if tree.current_scene != null:
		stack.append(tree.current_scene)
	while stack.size() > 0:
		var n: Node = stack.pop_back()
		if n != null and is_instance_valid(n) and str(n.name).begins_with("LivingTitleBoot"):
			if n.has_method("clear_pending_pointer"):
				n.call("clear_pending_pointer")
		if n == null:
			continue
		for c in n.get_children():
			stack.append(c)


func _force_close() -> void:
	_note_music("menu" if _living_title_is_up() else "game")
	# Swallow is armed on CloseX button_down / poll handle, not here.
	# `_force_close` re-arm cleared poll `pending_press` (same-spot stayed dead).
	# Esc, X, and the backdrop all land here. Drop the title latch so the next
	# Begin click is not a leftover passthrough, and drop any map press.
	_clear_title_pending_pointer()
	var mr_close := _map_renderer_for_close()
	if mr_close != null and mr_close.has_method("clear_overlay_close_map_gesture"):
		mr_close.call("clear_overlay_close_map_gesture")
	if _closing:
		_release_clock_lock()
		menu_closed.emit()
		queue_free()
		return
	_closing = true
	_release_clock_lock()
	menu_closed.emit()
	queue_free()


func _acquire_clock_lock() -> void:
	if _clock_lock_held:
		return
	if typeof(TimeManager) == TYPE_NIL:
		return
	if TimeManager.has_method("acquire_overlay_clock_lock"):
		TimeManager.acquire_overlay_clock_lock()
		_clock_lock_held = true
		return
	_pause_game(true)


func _release_clock_lock() -> void:
	if not _clock_lock_held:
		return
	if Engine.time_scale < 0.001:
		Engine.time_scale = 1.0
	if typeof(TimeManager) != TYPE_NIL:
		if has_meta("eoa_loaded_clock"):
			remove_meta("eoa_loaded_clock")
			if TimeManager.has_method("note_overlay_clock_from_current"):
				TimeManager.note_overlay_clock_from_current()
		if TimeManager.has_method("release_overlay_clock_lock"):
			TimeManager.release_overlay_clock_lock()
	_clock_lock_held = false


func _exit_tree() -> void:
	_release_clock_lock()


func _pause_game(pause: bool) -> void:
	if typeof(TimeManager) == TYPE_NIL:
		return
	if pause:
		if not has_meta("was_paused_before_menu"):
			set_meta("was_paused_before_menu", TimeManager.is_paused())
		if TimeManager.has_method("acquire_overlay_clock_lock") and not _clock_lock_held:
			TimeManager.acquire_overlay_clock_lock()
			_clock_lock_held = true
		else:
			TimeManager.set_paused(true)
		if Engine.time_scale < 0.001:
			Engine.time_scale = 1.0
	else:
		var top_bar: Node = TopInfoBar.find_in_tree(get_tree()) if get_tree() != null else null
		if has_meta("eoa_loaded_clock"):
			remove_meta("eoa_loaded_clock")
			if has_meta("was_paused_before_menu"):
				remove_meta("was_paused_before_menu")
			if _clock_lock_held and TimeManager.has_method("note_overlay_clock_from_current"):
				TimeManager.note_overlay_clock_from_current()
			if _clock_lock_held and TimeManager.has_method("release_overlay_clock_lock"):
				TimeManager.release_overlay_clock_lock()
				_clock_lock_held = false
			Engine.time_scale = 1.0
			if top_bar != null and top_bar.has_method("resync_speed_from_time_manager"):
				top_bar.call("resync_speed_from_time_manager")
			return
		if _clock_lock_held and TimeManager.has_method("release_overlay_clock_lock"):
			TimeManager.release_overlay_clock_lock()
			_clock_lock_held = false
		else:
			var was_paused: bool = get_meta("was_paused_before_menu", true)
			TimeManager.set_paused(was_paused)
		Engine.time_scale = 1.0
		if has_meta("was_paused_before_menu"):
			remove_meta("was_paused_before_menu")
		if top_bar != null:
			if top_bar.has_method("resync_speed_from_time_manager"):
				top_bar.call("resync_speed_from_time_manager")
			elif top_bar.has_method("_sync_pause_from_time_manager"):
				top_bar.call("_sync_pause_from_time_manager")
				if top_bar.has_method("_update_speed_buttons"):
					top_bar.call("_update_speed_buttons")


func _set_status(text: String) -> void:
	if _status_label:
		_status_label.text = text


func _toast(message: String, duration: float = 2.5, is_error: bool = false) -> void:
	# Autoload node — call methods on the instance, never class_name.has_method (illegal in 4.7).
	var lui: Node = get_tree().root.get_node_or_null("/root/LeaderEventUI") if get_tree() else null
	if lui != null and lui.has_method("show_toast"):
		lui.call("show_toast", message, duration, is_error)
