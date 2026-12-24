# scripts/ui/tutorial/FirstSessionGuide.gd
## Autoload. First-session guide owner. CanvasLayer 118. No fenced writes.
extends Node

const LAYER := 118
const _HistoryBriefingDomain: GDScript = preload("res://scripts/core/HistoryBriefingDomain.gd")
const _HistoryBriefingPanel: GDScript = preload("res://scripts/ui/tutorial/HistoryBriefingPanel.gd")
const _CloseReleaseSwallow: GDScript = preload("res://scripts/ui/CloseReleaseSwallow.gd")
const TICK_S := 0.25
const FLASH_S := 0.6
const TOP_CHROME := 56.0
const VIEW_PAD := 8.0
const AVOID_PAD := 16.0
const COUNTER_W := 48.0
const JUSTIFY_CANDIDATES: PackedStringArray = [
	"POL", "CZE", "FRA", "BEL", "NLD", "DEN", "AUT", "LIT", "ENG", "SOV", "ITA", "USA", "HUN",
]

var _layer: CanvasLayer
var _host: Control
var _spotlight: ColorRect
var _highlight: Control
var _leader: Control
var _card: TutorialCard
var _prompt: TutorialPrompt
var _blocker: ColorRect
var _progress: Dictionary = {}
var _tick_accum: float = 0.0
var _flash_left: float = 0.0
var _flash_id: String = ""
var _confirm_skip: bool = false
var _dont_show: bool = false
var _force_start: bool = false
var _loaded_save: bool = false
var _title_closed: bool = false
var _begin_msec: int = 0
var _map_mode_at_step: String = ""
var _step_log_copy: Array = []
var _map_input_gated: bool = false
var _saw_day_unpaused: bool = false
var _paused_for_justify: bool = false
var _target_tag: String = "POL"
var _battle_player: bool = false
var _under_attack: bool = false
var _leader_suppressed: bool = false
var _press_next: bool = false
var _press_got_it: bool = false
var _boot_connected: Dictionary = {}
var _pulse: float = 0.0
var _active_step: String = ""
var _highlight_rect: Rect2 = Rect2()
var _fight_chinese_pids: Array = []
var _fight_capture_armed: bool = false
var _briefing_active: bool = false
var _briefing_panel: Node = null
var _briefing_restore_unpause: bool = false
var _production_opened: bool = false
var _walk_progress: Dictionary = {}
var _walk_card: PanelContainer
var _walk_title: Label
var _walk_body: Label
var _walk_status: Label
var _walk_step_chip: Label
var _walk_active: bool = false
var _walk_unit_ordered: bool = false
var _walk_factory_assigned: bool = false
var _walk_research_started: bool = false
var _walk_agent_selected: bool = false
var _walk_agent_assigned: bool = false
var _walk_unpaused: bool = false
var _walk_saved: bool = false
var _walk_factory_fp: String = ""
var _walk_agent_screen: bool = false
var _guide_surfaces_forced_hidden: bool = false
var _boot_closed_pending: bool = false
## LivingTitleBoot `boot_closed` tag. Autoload `_ready` often runs while the
## title still has the default/GER player; `_player_tag()` must not stay GER
## after Begin ITA/JAP if LeaderManager lags one frame.
var _session_player_tag: String = ""
## Headless tests only. Merged last into `_snapshot_now` so a live-like
## overlay can prove 12-step auto-start would fire without the dismiss fix.
var _test_snapshot_overlay: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_progress = TutorialGuideDomain.load_cfg()
	_walk_progress = FirstSessionWalkthroughDomain.load_cfg()
	_build_layer()
	var tree := get_tree()
	if tree != null:
		if not tree.node_added.is_connected(_on_node_added):
			tree.node_added.connect(_on_node_added)
	_connect_signals()
	_scan_existing_title()
	set_process(true)
	set_process_input(true)


func _exit_tree() -> void:
	# A guide freed by load / restart must not leave MapRenderer deaf.
	_gate_map_input(false)


func _scan_existing_title() -> void:
	var boot := _find_open_title()
	if boot != null:
		_hook_title(boot)


func replay(from_title: bool) -> void:
	_progress = TutorialGuideDomain.reset_for_replay(_progress)
	TutorialGuideDomain.save_cfg(_progress)
	_reset_session(true)
	_force_start = true
	_loaded_save = false
	if from_title:
		var boot := _find_open_title()
		if boot != null and boot.has_method("start_tutorial_from_title"):
			boot.call("start_tutorial_from_title")
			return
	_hide_prompt()
	_eval_now()


func set_guide_enabled(on: bool) -> void:
	_progress["enabled"] = on
	_progress["answered"] = true
	if on:
		_progress["completed"] = false
		_progress["done_steps"] = []
		_progress["skipped_steps"] = []
		_progress["reshow_welcome"] = true
	else:
		_hide_card()
		_hide_prompt()
		_force_start = false
	TutorialGuideDomain.save_cfg(_progress)


func is_guide_enabled() -> bool:
	return bool(_progress.get("enabled", false))


func is_guide_completed() -> bool:
	return bool(_progress.get("completed", false))


func restart_now() -> void:
	replay(_find_open_title() != null)


func _build_layer() -> void:
	_layer = CanvasLayer.new()
	_layer.name = "FirstSessionLayer"
	_layer.layer = LAYER
	_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_layer)
	_host = Control.new()
	_host.name = "GuideHost"
	_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_host)
	_spotlight = ColorRect.new()
	_spotlight.name = "Spotlight"
	_spotlight.color = Color(0.02, 0.03, 0.08, 0.45)
	_spotlight.set_anchors_preset(Control.PRESET_FULL_RECT)
	_spotlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_spotlight.visible = false
	_host.add_child(_spotlight)
	_highlight = Control.new()
	_highlight.name = "TargetHighlight"
	_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_highlight.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_highlight.visible = false
	_highlight.draw.connect(_draw_highlight)
	_host.add_child(_highlight)
	_leader = Control.new()
	_leader.name = "LeaderLine"
	_leader.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_leader.set_anchors_preset(Control.PRESET_FULL_RECT)
	_leader.visible = false
	_leader.draw.connect(_draw_leader)
	_host.add_child(_leader)
	_blocker = ColorRect.new()
	_blocker.name = "TutorialPromptBlockerPopup"
	_blocker.color = Color(0.02, 0.03, 0.08, 0.55)
	_blocker.set_anchors_preset(Control.PRESET_FULL_RECT)
	_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
	_blocker.visible = false
	_blocker.gui_input.connect(_on_blocker_gui_input)
	_host.add_child(_blocker)
	_card = TutorialCard.new()
	_card.name = "TutorialCard"
	_card.next_pressed.connect(func() -> void: _press_next = true; _eval_now())
	_card.back_pressed.connect(_on_back)
	_card.skip_step_pressed.connect(_on_skip_step)
	_card.skip_tutorial_pressed.connect(func() -> void: _confirm_skip = true; _eval_now())
	_card.skip_off_pressed.connect(_turn_off)
	_card.skip_keep_pressed.connect(func() -> void: _confirm_skip = false; _eval_now())
	_card.close_pressed.connect(func() -> void: _confirm_skip = true; _eval_now())
	_card.got_it_pressed.connect(_on_got_it)
	_card.dont_show_again_toggled.connect(func(on: bool) -> void: _dont_show = on)
	if not _card.reflow_requested.is_connected(_on_card_reflow):
		_card.reflow_requested.connect(_on_card_reflow)
	_host.add_child(_card)
	if not _host.resized.is_connected(_on_host_resized):
		_host.resized.connect(_on_host_resized)
	_prompt = TutorialPrompt.new()
	_prompt.name = "TutorialPromptPopup"
	_prompt.anchor_left = 0.0
	_prompt.anchor_top = 0.0
	_prompt.anchor_right = 0.0
	_prompt.anchor_bottom = 0.0
	_prompt.set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	_prompt.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_prompt.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_prompt.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_prompt.grow_vertical = Control.GROW_DIRECTION_BOTH
	_prompt.show_basics.connect(_on_show_basics)
	_prompt.know_game.connect(_on_know_game)
	_host.add_child(_prompt)
	_build_walkthrough_card()


func _connect_signals() -> void:
	if typeof(CampaignWarChrome) != TYPE_NIL:
		CampaignWarChrome.ensure_ready_watch()
	if typeof(PlayNextHook) != TYPE_NIL:
		PlayNextHook.ensure_chip_watch()
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_signal("game_day_advanced"):
		if not TimeManager.game_day_advanced.is_connected(_on_day):
			TimeManager.game_day_advanced.connect(_on_day)
	if typeof(BattleManager) != TYPE_NIL and BattleManager.has_signal("battle_started"):
		if not BattleManager.battle_started.is_connected(_on_battle):
			BattleManager.battle_started.connect(_on_battle)
	if typeof(TechnologyManager) != TYPE_NIL and TechnologyManager.has_signal("research_started"):
		if not TechnologyManager.research_started.is_connected(_on_walk_research_started):
			TechnologyManager.research_started.connect(_on_walk_research_started)
	if typeof(AgentManager) != TYPE_NIL and AgentManager.has_signal("agent_assigned_to_mission"):
		if not AgentManager.agent_assigned_to_mission.is_connected(_on_walk_agent_assigned):
			AgentManager.agent_assigned_to_mission.connect(_on_walk_agent_assigned)
	_watch_owner_flips()


func _on_node_added(n: Node) -> void:
	if n == null:
		return
	var nm := str(n.name)
	if nm.begins_with("LivingTitleBoot"):
		_hook_title(n)
	elif nm == "WorldMap":
		call_deferred("_eval_now")
	elif nm == "ProductionAssignmentScreen":
		_production_opened = true
		call_deferred("_eval_now")
	elif nm == "AgentAssignmentScreen":
		_walk_agent_screen = true
		_walk_agent_selected = true
		note_core_action("agent_selected")
	elif nm == "LoadingScreen" or n.is_in_group("loading_screen"):
		_apply_loading_visibility_guard()
		call_deferred("_eval_now")


func _hook_title(boot: Node) -> void:
	_title_closed = false
	# LivingTitleBoot is new after Return to Title. Drop a leftover briefing
	# so `_process` cannot keep `_gate_map_input(true)` on the next MapRenderer.
	_dismiss_briefing_for_session_reset()
	if _boot_connected.has(boot):
		return
	_boot_connected[boot] = true
	if boot.has_signal("boot_closed"):
		boot.boot_closed.connect(_on_boot_closed)


func _on_boot_closed(result: Dictionary) -> void:
	_title_closed = true
	var boot_tag := str(result.get("player_tag", "")).strip_edges().to_upper()
	if not boot_tag.is_empty():
		_session_player_tag = boot_tag
	_loaded_save = str(result.get("mode", "")) == "load"
	if _loaded_save:
		_hide_card()
		_hide_prompt()
		_force_start = false
		return
	_begin_msec = Time.get_ticks_msec()
	if bool(_progress.get("completed", false)):
		_progress["reshow_welcome"] = false
	else:
		_progress["reshow_welcome"] = true
	_reset_runtime_flags()
	# Return-to-Title → New Game: loading overlay is still up. Keep dad-autostart
	# / prompt decisions, but do not paint the welcome / walkthrough over it.
	if _overlay_blocks_guide():
		_hide_card()
		_hide_prompt()
		_hide_walkthrough()
		_apply_guide_layer_visible(false)
		_boot_closed_pending = true
		_prepare_boot_closed_progress()
		return
	_finish_boot_closed_start()


func reset_session_for_new_game() -> void:
	# Autoload survives change_scene. A leftover briefing / prompt / map-gate
	# must not deafen the next MapRenderer after Return to Title.
	_dismiss_briefing_for_session_reset()
	_hide_prompt()
	_hide_card()
	_hide_walkthrough()
	_reset_walkthrough_runtime()
	_walk_active = false
	_boot_closed_pending = false
	_session_player_tag = ""
	_reset_session(false)
	_title_closed = false
	_loaded_save = false
	_apply_guide_layer_visible(false)


func _reset_session(keep_force: bool) -> void:
	_dismiss_briefing_for_session_reset()
	_confirm_skip = false
	_dont_show = false
	_flash_left = 0.0
	_flash_id = ""
	_target_tag = _spec_default_target()
	_paused_for_justify = false
	_battle_player = false
	_under_attack = false
	_press_next = false
	_press_got_it = false
	_reset_runtime_flags()
	if not keep_force:
		_force_start = false


func _reset_runtime_flags() -> void:
	_map_mode_at_step = ""
	_step_log_copy = _log_copy()
	_saw_day_unpaused = false
	_active_step = ""
	_fight_chinese_pids = []
	_fight_capture_armed = false
	_production_opened = false


func _process(delta: float) -> void:
	# `visible` stays true under a hidden host. Only a prompt the player can
	# see may keep the map deaf. A dismiss click's release stays gated until
	# the button is up so that release cannot still-click the map.
	# 4-core walkthrough never uses a full-screen blocker; gate only while the
	# pointer is on the compact card (same class as the 12-step TutorialCard).
	if _overlay_blocks_guide():
		_apply_loading_visibility_guard()
		_release_map_after_prompt()
		return
	if _guide_surfaces_forced_hidden:
		_apply_guide_layer_visible(true)
		if _boot_closed_pending:
			_finish_boot_closed_start()
		else:
			_eval_now()
	var prompt_up := _prompt != null and is_instance_valid(_prompt) and _prompt.is_visible_in_tree()
	var card_owns := _card_owns_pointer()
	var walk_owns := _walk_card_owns_pointer()
	if prompt_up or card_owns or walk_owns or _briefing_is_holding_map():
		_gate_map_input(true)
	else:
		_release_map_after_prompt()
	_pulse += delta
	_tick_accum += delta
	if _flash_left > 0.0:
		_flash_left -= delta
		if _flash_left <= 0.0:
			_finish_flash()
		_redraw_chrome()
		return
	if _tick_accum < TICK_S:
		_redraw_chrome()
		return
	_tick_accum = 0.0
	_eval_now()
	_redraw_chrome()


func _eval_now() -> void:
	if _overlay_blocks_guide():
		_hide_card()
		_hide_walkthrough()
		if _title_is_open() or _loading_overlay_active():
			_hide_prompt()
			if _title_is_open():
				_dismiss_briefing_for_session_reset()
		_apply_guide_layer_visible(false)
		return
	if _guide_surfaces_forced_hidden:
		_apply_guide_layer_visible(true)
	if _boot_closed_pending:
		_finish_boot_closed_start()
		return
	if _end_screen_open() or _title_is_open():
		_hide_card()
		if _title_is_open():
			_hide_prompt()
			_hide_walkthrough()
			_dismiss_briefing_for_session_reset()
		return
	if _opening_posture_open():
		# Track 4B + 4C: Opening Posture must not share 1280×800 with either
		# the top-right 12/9-step guide or the bottom-right 4C card.
		# `_walk_active` stays set so refresh_after_blocking_modal restores it.
		_hide_card()
		_hide_walkthrough()
		return
	if _briefing_is_holding_map():
		return
	var snap := _snapshot_now()
	# Italy/Japan dad-build: never the Germany 4C card, never GER STEP 1/12.
	# Check before `_walk_active` so a leftover GER 4C session cannot keep
	# painting STEP 1/5 ARMY (or fall through to GER 12-step) after Begin ITA.
	if _is_dad_nation_guide(snap):
		_hide_walkthrough()
		_walk_active = false
		if TutorialGuideDomain.should_show_prompt(snap, _progress) and not _force_start:
			if not _prompt.visible:
				_show_prompt()
			return
		_hide_prompt()
		if not TutorialGuideDomain.should_auto_start(snap, _progress) and not _force_start:
			_hide_card()
			return
		snap["guide_active"] = true
		_apply_result(TutorialGuideDomain.evaluate(snap, _progress))
		return
	if _walk_active:
		_eval_walkthrough()
		return
	if FirstSessionWalkthroughDomain.should_auto_start(_walkthrough_snapshot(), _walk_progress):
		start_4core_walkthrough()
		return
	# Dismiss / complete of the 4C walkthrough must not fall through to
	# STEP 1/12 WELCOME. Settings replay (`_force_start` / enabled=true) still
	# starts the 12-step guide. Do not `_hide_prompt()`: a visible welcome
	# prompt (including InputPolish hidden-host Esc) is not the 12-step card.
	if (
		bool(_walk_progress.get("completed", false))
		and not _force_start
		and not bool(_progress.get("enabled", false))
	):
		_hide_card()
		return
	if TutorialGuideDomain.should_show_prompt(snap, _progress) and not _prompt.visible and not _force_start:
		_show_prompt()
		return
	if _prompt.visible:
		return
	if not TutorialGuideDomain.should_auto_start(snap, _progress) and not _force_start:
		_hide_card()
		return
	snap["guide_active"] = true
	var result: Dictionary = TutorialGuideDomain.evaluate(snap, _progress)
	_apply_result(result)


func _apply_result(result: Dictionary) -> void:
	if not bool(result.get("visible", false)):
		_hide_card()
		return
	var sid := str(result.get("step_id", ""))
	if sid != _active_step:
		_on_step_enter(sid)
	var state := str(result.get("state", "active"))
	if state == "auto_skip":
		_present_card(result)
		_place_card(result)
		_play_step_sfx()
		_flash_id = sid
		_flash_left = _done_hold_s(result)
		return
	if state == "done":
		_present_card(result)
		_place_card(result)
		_play_step_sfx()
		if sid == "justify_wait":
			_pause_clock_once()
			_play_sfx("justify_ready")
		_flash_id = sid
		_flash_left = _done_hold_s(result)
		return
	result["confirm_skip"] = _confirm_skip
	_present_card(result)
	_place_card(result)


func _on_step_enter(sid: String) -> void:
	_active_step = sid
	_press_next = false
	_press_got_it = false
	_map_mode_at_step = _current_map_mode()
	_step_log_copy = _log_copy()
	_saw_day_unpaused = false
	if sid == "justify_wait":
		_paused_for_justify = false
	if sid == "fight":
		# A battle from before this step must not stick. Open battles are re-read each tick.
		_under_attack = false
		_arm_fight_capture_watch()
	else:
		_fight_capture_armed = false


func _finish_flash() -> void:
	var ids: Array = []
	if not _flash_id.is_empty():
		ids.append(_flash_id)
	var snap := _snapshot_now()
	snap["guide_active"] = true
	var result: Dictionary = TutorialGuideDomain.evaluate(snap, _progress)
	for extra in result.get("auto_skip_ids", []):
		var e := str(extra)
		if not ids.has(e):
			ids.append(e)
	var done: Array = TutorialGuideDomain.string_ids(_progress.get("done_steps", []))
	for idv in ids:
		if not done.has(str(idv)):
			done.append(str(idv))
	_progress["done_steps"] = done
	if _flash_id == "welcome":
		_progress["reshow_welcome"] = false
	if _flash_id == "justify":
		var tag := str(snap.get("justify_tag", "")).strip_edges().to_upper()
		if not tag.is_empty():
			_target_tag = tag
	TutorialGuideDomain.save_cfg(_progress)
	_flash_id = ""
	_eval_now()


func _present_card(result: Dictionary) -> void:
	if _card == null:
		return
	if not _card_model_unchanged(result):
		_card.present(result)
	_card.set_dont_show_again(_dont_show)
	_fit_card_to_copy(result)
	_spotlight.visible = bool(result.get("spotlight", false))
	_update_highlight(result)


## Ready/declare copy is longer than TutorialCard's 4-line body cap. Unclip
## and hug so "Poland." and "Declaring does not move troops." stay visible.
func _fit_card_to_copy(result: Dictionary) -> void:
	if _card == null or not is_instance_valid(_card):
		return
	var body := _card.find_child("Body", true, false) as Label
	if body == null:
		return
	var sid := str(result.get("step_id", ""))
	var copy := str(result.get("body", body.text))
	var ready_copy := sid == "declare" or copy.find("Declaring does not move troops") >= 0
	if not ready_copy:
		return
	body.max_lines_visible = -1
	body.clip_text = false
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	body.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_card.clip_contents = false
	if _card.has_method("_hug_content"):
		_card.call("_hug_content")
	else:
		_card.update_minimum_size()
		var fitted := _card.get_combined_minimum_size()
		var w := maxf(_card.size.x, fitted.x)
		var h := fitted.y
		_card.size = Vector2(w, h)
	var min_s := _card.get_combined_minimum_size()
	if _card.size.y + 1.0 < min_s.y:
		_card.size.y = min_s.y


func _hide_card() -> void:
	if _card != null:
		_card.visible = false
	if _spotlight != null:
		_spotlight.visible = false
	if _highlight != null:
		_highlight.visible = false
	if _leader != null:
		_leader.visible = false


func _show_prompt() -> void:
	if _overlay_blocks_guide():
		_hide_prompt()
		_apply_guide_layer_visible(false)
		return
	_hide_card()
	if _blocker != null:
		_blocker.mouse_filter = Control.MOUSE_FILTER_STOP
		_blocker.visible = true
	if _prompt != null:
		_prompt.present(_nation_line())
		_center_prompt()
		call_deferred("_center_prompt")
		print("EOA_FIRST_SESSION_PROMPT shown=1")
	_gate_map_input(true)


func _hide_prompt() -> void:
	if _prompt != null:
		_prompt.dismiss()
	if _blocker != null:
		_blocker.visible = false
		_blocker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_release_map_after_prompt()


func _release_map_after_prompt() -> void:
	if not _map_input_gated:
		return
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return
	_gate_map_input(false)
	_refresh_hover_after_prompt()


## Godot keeps gui_get_hovered_control on the hidden Popup until a motion.
## xdotool clicks do not send one, so the next wheel or click still sees it.
func _refresh_hover_after_prompt() -> void:
	var vp := get_viewport()
	if vp == null:
		return
	var pos := vp.get_mouse_position()
	var motion := InputEventMouseMotion.new()
	motion.position = pos
	motion.global_position = pos
	motion.relative = Vector2(0.25, 0.0)
	vp.push_input(motion)
	if vp.has_method("update_mouse_cursor_state"):
		vp.call("update_mouse_cursor_state")


func _center_prompt() -> void:
	if _prompt == null or _host == null:
		return
	var host_size := _host.size
	if host_size.x < 8.0:
		host_size = Vector2(1280, 800)
	_prompt.anchor_left = 0.0
	_prompt.anchor_top = 0.0
	_prompt.anchor_right = 0.0
	_prompt.anchor_bottom = 0.0
	_prompt.set_anchors_preset(Control.PRESET_TOP_LEFT, false)
	_prompt.reset_size()
	var cs := _prompt.get_combined_minimum_size()
	cs.x = maxf(cs.x, 520.0)
	if cs.y < 8.0:
		cs.y = maxf(_prompt.get_minimum_size().y, 1.0)
	_prompt.size = cs
	_prompt.position = Vector2((host_size.x - cs.x) * 0.5, (host_size.y - cs.y) * 0.5)


func _input(event: InputEvent) -> void:
	if _briefing_active and not _briefing_is_holding_map():
		_briefing_active = false
		_release_map_after_prompt()
	if _briefing_is_holding_map():
		return
	if _prompt != null and _prompt.is_visible_in_tree():
		if _is_prompt_wheel(event):
			_mark_input_handled()
			return
		if _is_prompt_enter(event):
			_prompt._on_show()
			_mark_input_handled()
			return
		if _is_prompt_escape(event):
			_prompt._on_know()
			_mark_input_handled()
		return
	if event is InputEventMouseButton or event is InputEventMouseMotion:
		if _card_owns_event(event) or _walk_card_owns_event(event):
			# Gate the map for this press. Do not mark handled: Got it still
			# needs the GUI click. MapRenderer._input is what falls through.
			_gate_map_input(true)


func _on_blocker_gui_input(event: InputEvent) -> void:
	if _is_prompt_wheel(event):
		_mark_input_handled()


func _gate_map_input(block: bool) -> void:
	var mr := _map_renderer()
	if mr == null:
		_map_input_gated = block
		return
	if block:
		if mr.is_processing_input():
			mr.set_process_input(false)
		if mr.is_processing_unhandled_input():
			mr.set_process_unhandled_input(false)
		_map_input_gated = true
	elif _map_input_gated:
		mr.set_process_input(true)
		mr.set_process_unhandled_input(true)
		_map_input_gated = false
		if mr.has_method("reset_left_gesture_after_modal"):
			mr.call("reset_left_gesture_after_modal")


func _is_prompt_enter(event: InputEvent) -> bool:
	if not (event is InputEventKey):
		return false
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return false
	if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		return true
	if key.physical_keycode == KEY_ENTER or key.physical_keycode == KEY_KP_ENTER:
		return true
	return false


func _is_prompt_escape(event: InputEvent) -> bool:
	if event is InputEventAction:
		var act := event as InputEventAction
		return bool(act.pressed) and str(act.action) == "ui_cancel"
	if event is InputEventKey:
		var key := event as InputEventKey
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


func _is_prompt_wheel(event: InputEvent) -> bool:
	if not (event is InputEventMouseButton):
		return false
	var mb := event as InputEventMouseButton
	return mb.pressed and (
		mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN
	)


func _mark_input_handled() -> void:
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _card_owns_pointer() -> bool:
	if _card == null or not is_instance_valid(_card) or not _card.is_visible_in_tree():
		return false
	var vp := get_viewport()
	if vp == null:
		return false
	var pos := vp.get_mouse_position()
	if _card.get_global_rect().grow(2.0).has_point(pos):
		return true
	var hov: Control = vp.gui_get_hovered_control()
	var n: Node = hov
	while n != null:
		if n == _card:
			return true
		n = n.get_parent()
	return false


func _card_owns_event(event: InputEvent) -> bool:
	if _card == null or not is_instance_valid(_card) or not _card.is_visible_in_tree():
		return false
	if not (event is InputEventMouse):
		return _card_owns_pointer()
	var pos := (event as InputEventMouse).position
	return _card.get_global_rect().grow(2.0).has_point(pos)


func _card_model_unchanged(result: Dictionary) -> bool:
	if _card == null or not _card.visible:
		return false
	var cur: Variant = _card.get("_current")
	if not (cur is Dictionary):
		return false
	var prev: Dictionary = cur
	for k in [
		"step_id", "state", "title", "body", "status_text", "kind", "n",
		"accent", "confirm_skip", "status_color", "status_bold", "step_total",
	]:
		if str(prev.get(k, "")) != str(result.get(k, "")):
			return false
	if bool(prev.get("show_dont_show_again", false)) != bool(result.get("show_dont_show_again", false)):
		return false
	var prev_prog: Variant = prev.get("progress", {})
	var next_prog: Variant = result.get("progress", {})
	if str(prev_prog) != str(next_prog):
		return false
	return true


func _has_map_focus_target(result: Dictionary) -> bool:
	var spec_t: Variant = result.get("target", {})
	var t: Dictionary = spec_t if spec_t is Dictionary else {}
	var kind := str(t.get("kind", ""))
	if kind == "own_border_unit" or kind == "node_in_unit_card" or kind == "map_province" or kind == "own_unit_chip":
		return true
	var p1: Variant = result.get("p1_target", {})
	if p1 is Dictionary and str((p1 as Dictionary).get("kind", "")) == "own_border_unit":
		return true
	var blob := "%s %s %s %s" % [
		str(t.get("path", "")), str(t.get("name", "")),
		str(t.get("p1_else", "")), str(t.get("p1_prefer", "")),
	]
	for needle in [
		"DiplomacyButton", "BtnDeclareWar", "BtnOpenFight", "BtnStartBattle",
		"TimeSpeedContainer", "BtnMarchArm", "ProductionButton", "MapModeToolbar",
		"Menu button",
	]:
		if blob.find(needle) >= 0:
			return true
	return false


func _on_show_basics() -> void:
	# Option 1: compact 4-core walkthrough. Do not enable the 12-step GER guide
	# (mark_answered(true) was leaving enabled=true so Dismiss Guide fell through
	# to STEP 1/12 WELCOME). Replay / Settings still start the 12-step guide.
	_progress = TutorialGuideDomain.mark_answered(_progress, false)
	_progress["reshow_welcome"] = false
	TutorialGuideDomain.save_cfg(_progress)
	_force_start = false
	_hide_prompt()
	start_4core_walkthrough()


func _on_know_game() -> void:
	_progress = TutorialGuideDomain.mark_answered(_progress, false)
	TutorialGuideDomain.save_cfg(_progress)
	_walk_progress = FirstSessionWalkthroughDomain.mark_dismissed(_walk_progress)
	FirstSessionWalkthroughDomain.save_cfg(_walk_progress)
	_force_start = false
	_hide_prompt()
	_hide_card()
	_hide_walkthrough()
	_walk_active = false


func _on_got_it() -> void:
	_press_got_it = true
	var done: Array = TutorialGuideDomain.string_ids(_progress.get("done_steps", []))
	if not done.has("ending"):
		done.append("ending")
	_progress["done_steps"] = done
	_progress["completed"] = true
	if _dont_show:
		_progress["enabled"] = false
	TutorialGuideDomain.save_cfg(_progress)
	_play_step_sfx()
	_hide_card()
	_force_start = false


func _on_skip_step() -> void:
	var sid := _active_step
	if sid.is_empty():
		return
	var done: Array = TutorialGuideDomain.string_ids(_progress.get("done_steps", []))
	var skipped: Array = TutorialGuideDomain.string_ids(_progress.get("skipped_steps", []))
	if not done.has(sid):
		done.append(sid)
	if not skipped.has(sid):
		skipped.append(sid)
	_progress["done_steps"] = done
	_progress["skipped_steps"] = skipped
	if sid == "welcome":
		_progress["reshow_welcome"] = false
	TutorialGuideDomain.save_cfg(_progress)
	_eval_now()


func _on_back() -> void:
	var done: Array = TutorialGuideDomain.string_ids(_progress.get("done_steps", []))
	if done.is_empty():
		return
	done.pop_back()
	_progress["done_steps"] = done
	_progress["reshow_welcome"] = true
	TutorialGuideDomain.save_cfg(_progress)
	_eval_now()


func _turn_off() -> void:
	_progress["enabled"] = false
	_progress["answered"] = true
	TutorialGuideDomain.save_cfg(_progress)
	_confirm_skip = false
	_force_start = false
	_hide_card()
	_hide_prompt()


func _pause_clock_once() -> void:
	if _paused_for_justify:
		return
	var clock := _clock()
	if clock == null:
		return
	var paused := false
	if clock.has_method("is_paused"):
		paused = bool(clock.call("is_paused"))
	elif "is_paused" in clock:
		paused = bool(clock.get("is_paused"))
	if not paused and clock.has_method("pause"):
		clock.call("pause")
		_paused_for_justify = true


func _clock() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var bar := TopInfoBar.find_in_tree(tree)
	if bar != null:
		return bar
	return tree.get_first_node_in_group("top_info_bar")


func _on_day(_y: int, _m: int, _d: int) -> void:
	var paused := false
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("is_paused"):
		paused = bool(TimeManager.is_paused())
	if not paused:
		_saw_day_unpaused = true
		if _walk_active:
			note_core_action("unpause")


func _on_battle(context: Dictionary) -> void:
	var player := _player_tag()
	var atk := str(context.get("attacker", context.get("attacker_tag", ""))).to_upper()
	var dfn := str(context.get("defender", context.get("defender_tag", ""))).to_upper()
	# Step 10 completes only when the player starts the battle. Being the defender does not.
	if atk == player:
		_battle_player = true
	if dfn == player:
		_under_attack = true


func _snapshot_now() -> Dictionary:
	var player := _player_tag()
	var year := 1936
	if typeof(TimeManager) != TYPE_NIL and "scenario_start_year" in TimeManager:
		year = int(TimeManager.scenario_start_year)
	var paused := true
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("is_paused"):
		paused = bool(TimeManager.is_paused())
	var justify_tag := _find_justify_tag(player)
	var spec_target := _spec_default_target()
	if _target_tag.is_empty() or (_target_tag == "POL" and spec_target != "POL"):
		_target_tag = spec_target
	var target := _target_tag
	if not justify_tag.is_empty():
		target = justify_tag
	var at_war_target := bool(WarStateDomain.is_at_war(player, target))
	var at_war_any := false
	var enemy := ""
	var foes: Array = WarStateDomain.enemies_of(player)
	at_war_any = not foes.is_empty()
	if not foes.is_empty():
		enemy = str(foes[0])
		if not at_war_target:
			target = enemy
	var days_left := 14
	var days_total := 14
	var ready := false
	var has_j := not justify_tag.is_empty()
	var rules: Dictionary = WarStateDomain.rules()
	days_total = int(rules.get("player_justify_days", 14))
	if has_j:
		days_left = int(WarStateDomain.player_justify_days_left(target))
		ready = bool(WarStateDomain.player_justify_is_ready_for(target))
	if not _battle_player and _player_open_land_battle():
		_battle_player = true
	var under := _under_attack or _defender_open_land_battle()
	var log_new := _log_new_keys(_step_log_copy)
	var minutes := 0.0
	if _begin_msec > 0:
		minutes = float(Time.get_ticks_msec() - _begin_msec) / 60000.0
	var mode := _current_map_mode()
	var out := {
		"guide_active": bool(_progress.get("enabled", false)) or _force_start or TutorialGuideDomain.env_tutorial() == 1,
		"world_map_present": _find_named("WorldMap") != null,
		"title_open": _title_is_open(),
		"title_closed": _title_closed or not _title_is_open(),
		"player_tag": player,
		"start_year": year,
		"headless": TutorialGuideDomain.is_headless_runtime(),
		"qa_run": TutorialGuideDomain.is_qa_or_harness(),
		"has_saves": TutorialGuideDomain.user_has_saves(),
		"loaded_save": _loaded_save,
		"time_paused": paused,
		"day_advanced_then_paused": _saw_day_unpaused and paused,
		"map_mode": mode,
		"map_mode_changed": not _map_mode_at_step.is_empty() and mode != _map_mode_at_step,
		"inspector_visible": _inspector_visible(),
		"inspector_on_target": _inspector_on_tag(target),
		"own_unit_card_visible": _own_unit_card_visible(),
		"production_panel_visible": _production_panel_visible(),
		"at_war_with_target": at_war_target,
		"at_war_any": at_war_any,
		"war_enemy_tag": enemy,
		"war_enemy_name": _display_name(enemy),
		"player_has_justify": has_j,
		"justify_tag": justify_tag,
		"target_tag": target,
		"target_name": _display_name(target),
		"player_justify_ready": ready,
		"player_justify_days_left": days_left,
		"player_justify_days": days_total,
		"player_unit_adjacent_enemy": _unit_adjacent(player, target),
		"cue_order_move": log_new.has("order_move"),
		"cue_order_attack": log_new.has("order_attack"),
		"cue_save_ok": log_new.has("save_ok"),
		"battle_started_player": _battle_player,
		"captured_chinese_province": _player_holds_chinese_snapshot(),
		"siege_daily_press": _siege_daily_press(),
		"player_under_attack": under,
		"minutes_since_begin": minutes,
		"press_next": _press_next,
		"press_got_it": _press_got_it,
		"campaign_end_open": _end_screen_open(),
		"dad_build": _dad_on(),
	}
	for k in _test_snapshot_overlay.keys():
		out[k] = _test_snapshot_overlay[k]
	return out


func _watch_owner_flips() -> void:
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_signal("province_data_changed"):
		return
	if not MapManager.province_data_changed.is_connected(_on_province_data):
		MapManager.province_data_changed.connect(_on_province_data)


func _on_province_data(_pid: int, what: String) -> void:
	if what != "owner" or not _fight_capture_armed or _flash_left > 0.0:
		return
	_eval_now()


func _arm_fight_capture_watch() -> void:
	_fight_chinese_pids = []
	_fight_capture_armed = false
	if _player_tag() != "JAP" or not _dad_on():
		return
	_fight_capture_armed = true
	_fight_chinese_pids = _chinese_province_ids()
	_watch_owner_flips()


func _chinese_province_ids() -> Array:
	var out: Array = []
	var seen: Dictionary = {}
	if typeof(MapManager) == TYPE_NIL:
		return out
	if MapManager.has_method("get_provinces_by_owner"):
		for raw in MapManager.get_provinces_by_owner("CHI"):
			var pid := int(raw)
			if pid > 0 and not seen.has(pid):
				seen[pid] = true
				out.append(pid)
	if MapManager.has_method("get_provinces_by_controller"):
		for raw2 in MapManager.get_provinces_by_controller("CHI"):
			var pid2 := int(raw2)
			if pid2 > 0 and not seen.has(pid2):
				seen[pid2] = true
				out.append(pid2)
	out.sort()
	return out


func _owner_tag_of(pid: int) -> String:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return ""
	var prov: Variant = MapManager.call("get_province", pid)
	if prov == null or not (prov is Object):
		return ""
	return str((prov as Object).get("owner_tag")).strip_edges().to_upper()


func _player_holds_chinese_snapshot() -> bool:
	if not _fight_capture_armed or _fight_chinese_pids.is_empty():
		return false
	var player := _player_tag()
	for raw in _fight_chinese_pids:
		var pid := int(raw)
		if TutorialGuideDomain.player_holds_snapshotted_province(_fight_chinese_pids, pid, _owner_tag_of(pid), player):
			return true
	return false


func _siege_daily_press() -> bool:
	if _active_step != "fight" or _player_tag() != "JAP" or not _dad_on():
		return false
	if typeof(BattleManager) == TYPE_NIL:
		return false
	var raw: Variant = BattleManager.get("_empty_hex_siege")
	if not (raw is Dictionary):
		return false
	var row_v: Variant = (raw as Dictionary).get(_player_tag(), {})
	if not (row_v is Dictionary):
		return false
	var row: Dictionary = row_v
	var to_id := int(row.get("to_id", -1))
	var days := int(row.get("days", 0))
	var need := int(row.get("need", 0))
	if to_id <= 0 or need <= 0:
		return false
	return days < need


func _player_tag() -> String:
	var overlay := str(_test_snapshot_overlay.get("player_tag", "")).strip_edges().to_upper()
	if not overlay.is_empty():
		return overlay
	if not _session_player_tag.is_empty():
		return _session_player_tag
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
		var t := str(LeaderManager.get_player_country_tag()).strip_edges().to_upper()
		if not t.is_empty():
			return t
	return "GER"


func _is_dad_nation_guide(snap: Dictionary) -> bool:
	var tag := str(snap.get("player_tag", "")).strip_edges().to_upper()
	if tag.is_empty() or tag == "GER":
		return false
	if not bool(snap.get("dad_build", false)):
		return false
	return TutorialGuideDomain.has_guide_for(tag, true)


func _display_name(tag: String) -> String:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		return ""
	var nm := str(CampaignWarChrome.display_name_for_tag(t)).strip_edges()
	if not nm.is_empty() and nm.to_upper() != t:
		return nm
	return t


func _dad_on() -> bool:
	return DadBuild.is_on()


func _spec_default_target() -> String:
	var spec: Dictionary = TutorialGuideDomain.spec_for(_player_tag(), _dad_on())
	var scenario_v: Variant = spec.get("scenario", {})
	if scenario_v is Dictionary:
		var t := str((scenario_v as Dictionary).get("default_target_tag", "")).strip_edges().to_upper()
		if not t.is_empty():
			return t
	return "POL"


func _find_justify_tag(player: String) -> String:
	var tags: Array = []
	for t in JUSTIFY_CANDIDATES:
		tags.append(str(t))
	if bool(TutorialGuideDomain.has_guide_for(player, _dad_on())):
		var spec_t := _spec_default_target()
		if not spec_t.is_empty() and not tags.has(spec_t):
			tags.append(spec_t)
	for n in WarStateDomain.land_neighbours(player):
		var nt := str(n).to_upper()
		if not tags.has(nt):
			tags.append(nt)
	for t in tags:
		if t == player:
			continue
		if bool(WarStateDomain.player_has_justify(t)):
			return t
	return ""


func _current_map_mode() -> String:
	var mr := _map_renderer()
	if mr != null and "current_map_mode" in mr:
		return str(mr.get("current_map_mode"))
	return "political"


func _inspector_visible() -> bool:
	var panel := _info_panel()
	return panel != null and panel.visible


func _inspector_on_tag(tag: String) -> bool:
	if not _inspector_visible():
		return false
	var mr := _map_renderer()
	if mr == null or not ("selected_province_id" in mr):
		return false
	var pid := int(mr.get("selected_province_id"))
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return false
	var p: Variant = MapManager.get_province(pid)
	if p == null:
		return false
	return str(p.get("owner_tag")).strip_edges().to_upper() == tag.to_upper()


func _production_panel_visible() -> bool:
	var screen := _find_named("ProductionAssignmentScreen")
	if screen != null and _node_visible_in_tree(screen):
		_production_opened = true
	return _production_opened


func _own_unit_card_visible() -> bool:
	var pop := _find_named("UnitDetailPopup")
	if pop != null and _node_visible_in_tree(pop) and not str(pop.name).ends_with("_dying"):
		return true
	var march := _find_named("BtnMarchArm")
	if march != null and _node_visible_in_tree(march) and not _under_named(march, "InfoPanel"):
		return true
	return false


func _under_named(n: Node, ancestor_name: String) -> bool:
	var cur := n
	while cur != null:
		if str(cur.name) == ancestor_name:
			return true
		cur = cur.get_parent()
	return false


func _node_visible_in_tree(n: Node) -> bool:
	if n == null or not n.is_inside_tree():
		return false
	if n is CanvasItem:
		return (n as CanvasItem).is_visible_in_tree()
	return true


func _player_open_land_battle() -> bool:
	if typeof(BattleManager) == TYPE_NIL or not BattleManager.has_method("get_open_land_battles"):
		return false
	var player := _player_tag()
	if player.is_empty():
		return false
	for raw in BattleManager.get_open_land_battles():
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var att := str(row.get("att_tag", row.get("attacker_tag", ""))).strip_edges().to_upper()
		if att == player:
			return true
	return false


func _defender_open_land_battle() -> bool:
	if typeof(BattleManager) == TYPE_NIL or not BattleManager.has_method("get_open_land_battles"):
		return false
	var player := _player_tag()
	if player.is_empty():
		return false
	for raw in BattleManager.get_open_land_battles():
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var row: Dictionary = raw
		var dfn := str(row.get("def_tag", row.get("defender_tag", ""))).strip_edges().to_upper()
		if dfn == player:
			return true
	return false


func _unit_adjacent(player: String, target: String) -> bool:
	return int(_border_unit(player, target).get("pid", -1)) > 0


func _border_unit(player: String, target: String) -> Dictionary:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
		return {}
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_adjacent_provinces"):
		return {}
	var want := target.strip_edges().to_upper()
	if want.is_empty():
		return {}
	var idle: Array = []
	var busy: Array = []
	var forms: Array = LeaderManager.get_formations_for_country(player)
	for f in forms:
		if f == null:
			continue
		var pid := int(f.get("stationed_province_id")) if "stationed_province_id" in f else -1
		if pid <= 0 or not _province_touches_tag(pid, want):
			continue
		var fid := str(f.get("formation_id")) if "formation_id" in f else ""
		var row := {"pid": pid, "fid": fid}
		if _formation_in_open_battle(fid):
			busy.append(row)
		else:
			idle.append(row)
	var pool: Array = idle if not idle.is_empty() else busy
	if pool.is_empty():
		return {}
	var best: Dictionary = pool[0]
	var cap := _capital_centroid(player)
	if cap != Vector2.ZERO and MapManager.has_method("get_province_centroid"):
		var best_d := INF
		for raw in pool:
			var row: Dictionary = raw
			var c: Vector2 = MapManager.get_province_centroid(int(row.get("pid", -1)))
			var d := c.distance_squared_to(cap)
			if d < best_d:
				best_d = d
				best = row
	return best


func _province_touches_tag(pid: int, tag: String) -> bool:
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_adjacent_provinces"):
		return false
	var want := tag.to_upper()
	for ap in MapManager.get_adjacent_provinces(pid, true):
		var p: Variant = MapManager.get_province(int(ap)) if MapManager.has_method("get_province") else null
		if p != null and str(p.get("owner_tag")).to_upper() == want:
			return true
	return false


func _formation_in_open_battle(fid: String) -> bool:
	if fid.is_empty() or typeof(BattleManager) == TYPE_NIL:
		return false
	if not BattleManager.has_method("get_land_battle_for_formation"):
		return false
	var battle: Dictionary = BattleManager.get_land_battle_for_formation(fid)
	return not battle.is_empty()


func _capital_centroid(player: String) -> Vector2:
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_country"):
		return Vector2.ZERO
	if not MapManager.has_method("get_province_centroid"):
		return Vector2.ZERO
	var country: Variant = MapManager.get_country(player)
	var pid := -1
	if country is Object and "capital_province_id" in country:
		pid = int(country.capital_province_id)
	elif country is Dictionary:
		pid = int((country as Dictionary).get("capital_province_id", -1))
	if pid <= 0:
		return Vector2.ZERO
	return MapManager.get_province_centroid(pid)


func _player_capital_pid(player: String) -> int:
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_country"):
		return -1
	var country: Variant = MapManager.get_country(player)
	var pid := -1
	if country is Object and "capital_province_id" in country:
		pid = int(country.capital_province_id)
	elif country is Dictionary:
		pid = int((country as Dictionary).get("capital_province_id", -1))
	return pid


func _active_target_tag() -> String:
	var player := _player_tag()
	var justify := _find_justify_tag(player)
	var target := _target_tag if not _target_tag.is_empty() else _spec_default_target()
	if not justify.is_empty():
		target = justify
	if typeof(WarStateDomain) != TYPE_NIL:
		var at_target := bool(WarStateDomain.is_at_war(player, target))
		var foes: Array = WarStateDomain.enemies_of(player)
		if not foes.is_empty() and not at_target:
			target = str(foes[0])
	return target


func _log_copy() -> Array:
	if typeof(AudioManager) != TYPE_NIL and AudioManager.has_method("request_log"):
		return AudioManager.request_log()
	return []


func _log_new_keys(prev: Array) -> Dictionary:
	var found := {}
	var now := _log_copy()
	var start := _log_overlap_start(prev, now)
	var i := start
	while i < now.size():
		found[str(now[i])] = true
		i += 1
	return found


func _log_overlap_start(prev: Array, now: Array) -> int:
	var maxk := mini(prev.size(), now.size())
	var k := maxk
	while k > 0:
		var ok := true
		var j := 0
		while j < k:
			if str(prev[prev.size() - k + j]) != str(now[j]):
				ok = false
				break
			j += 1
		if ok:
			return k
		k -= 1
	return 0


func _play_step_sfx() -> void:
	_play_sfx("tutorial_step")


func _play_sfx(key: String) -> void:
	if typeof(AudioManager) == TYPE_NIL:
		return
	if AudioManager.has_method("has_audio") and not bool(AudioManager.call("has_audio", key)):
		return
	if AudioManager.has_method("play"):
		AudioManager.play(key)


func _nation_line() -> String:
	var name := _display_name(_player_tag())
	if name.is_empty():
		name = "Germany"
	return "%s · 1 January 1936" % name


func _end_screen_open() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	for g in ["campaign_end_screen", "campaign_ink_end_screen"]:
		for n in tree.get_nodes_in_group(g):
			if n != null and is_instance_valid(n) and not n.is_queued_for_deletion():
				if str(n.name).ends_with("_dying"):
					continue
				return true
	return false


## Track 4B: hide the top-right guide AND the 4C walkthrough card while the
## Day-1 opening card is up (1280×800 overlap). Restore via
## refresh_after_blocking_modal on close.
func _opening_posture_open() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	for n in tree.get_nodes_in_group("opening_decisions_panel"):
		if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
			continue
		if str(n.name).ends_with("_dying"):
			continue
		if n.has_method("is_open") and bool(n.call("is_open")):
			return true
		if n.has_method("is_holding_close_release") and bool(n.call("is_holding_close_release")):
			return true
	return false


func refresh_after_blocking_modal() -> void:
	_eval_now()


func guide_card_visible() -> bool:
	return _card != null and is_instance_valid(_card) and _card.visible and _card.is_visible_in_tree()


func guide_card_global_rect() -> Rect2:
	if not guide_card_visible():
		return Rect2()
	return _card.get_global_rect()


func show_guide_card_for_test(title: String) -> void:
	if _card == null:
		return
	var model := {
		"visible": true,
		"step_id": "welcome",
		"title": title,
		"body": "This is your country. The game is paused.",
		"state": "active",
		"p1_anchor": "top_right",
	}
	_present_card(model)
	_place_card(model)
	_card.visible = true


func _title_is_open() -> bool:
	if _title_closed:
		return false
	var boot := _find_open_title()
	return boot != null


func _find_open_title() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return _find_open_title_in(tree.root)


func _find_open_title_in(n: Node) -> Node:
	if n != null and str(n.name).begins_with("LivingTitleBoot"):
		if n.is_queued_for_deletion() or bool(n.get("_closed")):
			return null
		return n
	for c in n.get_children():
		var found := _find_open_title_in(c)
		if found != null:
			return found
	return null


func _map_renderer() -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	var mr := tree.get_first_node_in_group("map_renderer")
	if mr != null:
		return mr
	return _find_named("MapRenderer")


func _info_panel() -> Control:
	var n := _find_named("InfoPanel")
	return n as Control


func _find_named(node_name: String) -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.find_child(node_name, true, false)


func _done_hold_s(result: Dictionary) -> float:
	var h := float(result.get("p1_done_hold_s", 0.0))
	if h > 0.0:
		return h
	return FLASH_S


func _on_card_reflow() -> void:
	if _card == null or not _card.visible:
		return
	var model: Dictionary = {}
	var cur: Variant = _card.get("_current")
	if cur is Dictionary:
		model = cur
	_place_card(model)


func _on_host_resized() -> void:
	_on_card_reflow()
	if _walk_card != null and _walk_card.visible:
		_place_walkthrough_card()


func _place_card(result: Dictionary) -> void:
	if _card == null or _host == null:
		return
	var host_size := _host.size
	if host_size.x < 8.0:
		host_size = Vector2(1280, 800)
	var card_size := _card.size
	if card_size.y < 8.0:
		card_size = _card.get_combined_minimum_size()
	if card_size.x < 8.0:
		card_size.x = 380.0
	var target_global := _target_rect(result)
	_highlight_rect = target_global
	var target := _rect_to_host(target_global)
	var has_target := target.size.x > 4.0 and target.size.y > 4.0 and _has_map_focus_target(result)
	var avoids := _avoid_rects_host(target if has_target else Rect2())
	var anchor := str(result.get("p1_anchor", ""))
	var order: Array[String] = []
	if not anchor.is_empty():
		order.append(anchor)
	if has_target:
		for slot_name in ["right_of_target", "left_of_target", "below_target"]:
			if not order.has(slot_name):
				order.append(slot_name)
	if not order.has("top_right"):
		order.append("top_right")
	var pos := _slot_top_right(card_size, host_size)
	var placed := false
	for slot_name in order:
		if not has_target and slot_name != "top_right":
			continue
		var candidate := _slot_position(slot_name, target, card_size, host_size)
		if _slot_fits(candidate, card_size, host_size, avoids):
			pos = candidate
			placed = true
			break
	_card.position = pos
	_leader_suppressed = has_target and not placed
	if _leader != null:
		_leader.visible = has_target and not _leader_suppressed
		_leader.queue_redraw()
	if _highlight != null:
		_highlight.visible = has_target and str(result.get("state", "")) != "done"
		_highlight.queue_redraw()


func _slot_top_right(card_size: Vector2, host_size: Vector2) -> Vector2:
	return Vector2(host_size.x - card_size.x - 24.0, 96.0)


func _slot_position(slot_name: String, target: Rect2, card_size: Vector2, host_size: Vector2) -> Vector2:
	match slot_name:
		"right_of_target":
			return Vector2(target.end.x + AVOID_PAD, target.position.y)
		"left_of_target":
			return Vector2(target.position.x - card_size.x - AVOID_PAD, target.position.y)
		"below_target":
			return Vector2(target.position.x, target.end.y + AVOID_PAD)
		"above_target":
			return Vector2(target.position.x, target.position.y - card_size.y - AVOID_PAD)
		_:
			return _slot_top_right(card_size, host_size)


func _slot_fits(pos: Vector2, card_size: Vector2, host_size: Vector2, avoids: Array) -> bool:
	if pos.x < VIEW_PAD or pos.y < TOP_CHROME:
		return false
	if pos.x + card_size.x > host_size.x - VIEW_PAD:
		return false
	if pos.y + card_size.y > host_size.y - VIEW_PAD:
		return false
	var card_r := Rect2(pos, card_size)
	for raw in avoids:
		if raw is Rect2 and card_r.intersects(raw as Rect2):
			return false
	return true


func _avoid_rects_host(target_host: Rect2) -> Array:
	var out: Array = []
	if target_host.size.x > 1.0 and target_host.size.y > 1.0:
		out.append(target_host.grow(AVOID_PAD))
	for node_name in ["InfoPanel", "UnitDetailPopup", "OpenFightSheet", "PlayNextHookChip"]:
		var node := _find_named(node_name)
		if node is Control and _node_visible_in_tree(node):
			out.append(_rect_to_host((node as Control).get_global_rect()))
	if _find_visible_control("OpenFightSheet") == null:
		var sheet := _open_fight_sheet_control()
		if sheet != null:
			out.append(_rect_to_host(sheet.get_global_rect()))
	return out


func _find_visible_control(node_name: String) -> Control:
	var node := _find_named(node_name)
	if node is Control and _node_visible_in_tree(node):
		return node as Control
	return null


func _open_fight_sheet_control() -> Control:
	var named := _find_visible_control("OpenFightSheet")
	if named != null:
		return named
	var btn := _find_named("BtnStartBattle")
	if not (btn is Control) or not _node_visible_in_tree(btn):
		return null
	var cur: Node = btn
	var hops := 0
	while cur != null and hops < 8:
		if cur != btn and cur is PanelContainer and _node_visible_in_tree(cur):
			return cur as Control
		cur = cur.get_parent()
		hops += 1
	return btn as Control


func _rect_to_host(global_rect: Rect2) -> Rect2:
	if _host == null:
		return global_rect
	if global_rect.size.x <= 0.0 and global_rect.size.y <= 0.0:
		return global_rect
	var inv := _host.get_global_transform_with_canvas().affine_inverse()
	var a := inv * global_rect.position
	var b := inv * global_rect.end
	return Rect2(
		Vector2(minf(a.x, b.x), minf(a.y, b.y)),
		Vector2(absf(b.x - a.x), absf(b.y - a.y))
	)


func _point_to_host(global_pt: Vector2) -> Vector2:
	if _host == null:
		return global_pt
	return _host.get_global_transform_with_canvas().affine_inverse() * global_pt


func _target_rect(result: Dictionary) -> Rect2:
	var spec_t: Variant = result.get("target", {})
	var t: Dictionary = spec_t if spec_t is Dictionary else {}
	var prefer := str(t.get("p1_prefer", ""))
	if not prefer.is_empty():
		var pref := _visible_control_rect(prefer)
		if pref.size.x > 4.0:
			return pref
	var when := str(t.get("p1_target_when", ""))
	if when == "inspector_on_target":
		if _inspector_on_tag(_active_target_tag()):
			var on_rect := _visible_control_rect(_path_tail(str(t.get("path", ""))))
			if on_rect.size.x > 4.0:
				return on_rect
		else:
			var else_rect := _visible_control_rect(_path_tail(str(t.get("p1_else", ""))))
			if else_rect.size.x > 4.0:
				return else_rect
	var kind := str(t.get("kind", ""))
	var p1_target: Variant = result.get("p1_target", {})
	var border_kind := p1_target is Dictionary and str((p1_target as Dictionary).get("kind", "")) == "own_border_unit"
	if kind == "node_in_unit_card":
		var card_rect := _visible_control_rect(str(t.get("name", "")))
		if card_rect.size.x > 4.0:
			return card_rect
		if border_kind:
			return _own_border_unit_rect()
	elif border_kind or kind == "own_border_unit":
		return _own_border_unit_rect()
	match kind:
		"node":
			var node := _node_from_path(str(t.get("path", "")))
			if node is Control and _node_visible_in_tree(node):
				return (node as Control).get_global_rect()
			if node is CanvasItem:
				return Rect2((node as CanvasItem).get_global_transform_with_canvas().origin, Vector2(48, 48))
		"own_border_unit":
			return _own_border_unit_rect()
		"map_province":
			return _map_province_target_rect(t)
		"own_unit_chip":
			return _own_unit_chip_rect()
		_:
			pass
	if str(result.get("step_id", "")) == "justify":
		var dipl := _visible_control_rect("DiplomacyButton")
		if dipl.size.x > 4.0:
			return dipl
	return Rect2()


func _path_tail(path: String) -> String:
	var last := path.get_file()
	if last.is_empty():
		last = path
	if last.find(" ") >= 0:
		last = last.split(" ")[0]
	return last


func _visible_control_rect(node_name: String) -> Rect2:
	if node_name.is_empty():
		return Rect2()
	var node := _find_named(node_name)
	if node is Control and _node_visible_in_tree(node):
		return (node as Control).get_global_rect()
	return Rect2()


func _own_border_unit_rect() -> Rect2:
	var unit := _border_unit(_player_tag(), _active_target_tag())
	var pid := int(unit.get("pid", -1))
	if pid <= 0:
		return Rect2()
	var mr := _map_renderer()
	if mr == null or not (mr is CanvasItem):
		return Rect2()
	if typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province_centroid"):
		return Rect2()
	var world: Vector2 = MapManager.get_province_centroid(pid)
	var canvas_xf: Transform2D = (mr as CanvasItem).get_global_transform_with_canvas()
	var screen: Vector2 = canvas_xf * world
	var zoom := absf(canvas_xf.get_scale().x)
	if zoom < 0.001:
		zoom = 1.0
	var box := clampf(56.0 * zoom, 40.0, 72.0)
	var ring := Rect2(screen - Vector2(box, box) * 0.5, Vector2(box, box))
	var fid := str(unit.get("fid", ""))
	if mr.has_method("mv1_formation_screen_pos") and not fid.is_empty():
		var counter: Vector2 = mr.call("mv1_formation_screen_pos", fid)
		if counter != Vector2.ZERO and screen.distance_to(counter) > COUNTER_W:
			print("EOA_P1A centroid off counter pid=%d fid=%s dist=%.1f; fallback province box" % [
				pid, fid, screen.distance_to(counter)
			])
			var prov := _province_screen_box(mr, pid)
			if prov.size.x > 4.0:
				return prov
	return ring


func _province_screen_box(mr: Node, pid: int) -> Rect2:
	if not mr.has_method("_province_node") or not mr.has_method("_get_province_polygon"):
		return Rect2()
	var node: Variant = mr.call("_province_node", pid)
	if not (node is Node2D):
		return Rect2()
	var poly_v: Variant = mr.call("_get_province_polygon", node)
	if not (poly_v is Polygon2D):
		return Rect2()
	var poly := poly_v as Polygon2D
	if poly.polygon.is_empty():
		return Rect2()
	var xf := poly.get_global_transform_with_canvas()
	var rect := Rect2()
	var first := true
	for pt in poly.polygon:
		var sp: Vector2 = xf * pt
		if first:
			rect = Rect2(sp, Vector2.ZERO)
			first = false
		else:
			rect = rect.expand(sp)
	return rect


func _map_province_target_rect(t: Dictionary) -> Rect2:
	var pid := -1
	if str(t.get("pid_hint", "")) == "capital":
		pid = _player_capital_pid(_player_tag())
	if pid <= 0:
		return Rect2()
	var mr := _map_renderer()
	if mr == null:
		return Rect2()
	return _province_screen_box(mr, pid)


func _own_unit_chip_rect() -> Rect2:
	var found := _nearest_own_unit(_player_tag())
	var pid := int(found.get("pid", -1))
	if pid <= 0:
		return Rect2()
	var mr := _map_renderer()
	if mr == null:
		return Rect2()
	var fid := str(found.get("fid", ""))
	if mr.has_method("mv1_formation_screen_pos") and not fid.is_empty():
		var counter: Vector2 = mr.call("mv1_formation_screen_pos", fid)
		if counter != Vector2.ZERO:
			return Rect2(counter - Vector2(COUNTER_W, COUNTER_W) * 0.5, Vector2(COUNTER_W, COUNTER_W))
	return _province_screen_box(mr, pid)


func _nearest_own_unit(player: String) -> Dictionary:
	if typeof(LeaderManager) == TYPE_NIL or not LeaderManager.has_method("get_formations_for_country"):
		return {}
	var forms: Array = LeaderManager.get_formations_for_country(player)
	var cap := _capital_centroid(player)
	var have_cap := cap != Vector2.ZERO and typeof(MapManager) != TYPE_NIL and MapManager.has_method("get_province_centroid")
	var best_pid := -1
	var best_fid := ""
	var best_d := INF
	for f in forms:
		if f == null:
			continue
		var pid := int(f.get("stationed_province_id")) if "stationed_province_id" in f else -1
		if pid <= 0:
			continue
		var fid := str(f.get("formation_id")) if "formation_id" in f else ""
		if not have_cap:
			return {"pid": pid, "fid": fid}
		var c: Vector2 = MapManager.get_province_centroid(pid)
		var d := c.distance_squared_to(cap)
		if best_pid < 0 or d < best_d:
			best_d = d
			best_pid = pid
			best_fid = fid
	if best_pid <= 0:
		return {}
	return {"pid": best_pid, "fid": best_fid}


# Live top-bar Menu button (TopInfoBar.menu_button, created dynamically and unnamed).
# Falls back to a MenuButton/Button labeled "Menu"/"M" inside TopInfoBar, then to a
# node explicitly named MenuButton (headless fixtures). Returns null rather than the bar.
func _save_menu_button() -> Node:
	var bar := _find_named("TopInfoBar")
	if bar != null:
		if "menu_button" in bar:
			var mb: Variant = bar.get("menu_button")
			if mb is Control and is_instance_valid(mb) and (mb as Control).is_visible_in_tree():
				return mb
		for cls in ["MenuButton", "Button"]:
			for child in bar.find_children("*", cls, true, false):
				if child is Button and (child as Button).is_visible_in_tree():
					var txt := (child as Button).text.strip_edges()
					if txt == "Menu" or txt == "M":
						return child
	var named := _find_named("MenuButton")
	if named != null and named != bar and str(named.name) != "TopInfoBar":
		return named
	return null


func _node_from_path(path: String) -> Node:
	var tree := get_tree()
	if tree == null:
		return null
	# The save step names the Menu button in prose. The live MenuButton is created in
	# code by TopInfoBar and has an auto name, so resolve it from the bar itself.
	# Never fall through to the "TopInfoBar" name token (that is the whole bar).
	if path.find("Menu button") >= 0:
		return _save_menu_button()
	var last := path.get_file()
	if last.is_empty():
		last = path
	if last.find(" ") >= 0:
		last = last.split(" ")[0]
	return _find_named(last)


func _update_highlight(result: Dictionary) -> void:
	_highlight_rect = _target_rect(result)
	if _highlight != null:
		_highlight.visible = (
			_has_map_focus_target(result)
			and _highlight_rect.size.x > 4.0
			and str(result.get("state", "")) != "done"
		)
		_highlight.queue_redraw()


func _draw_highlight() -> void:
	if _highlight_rect.size.x < 4.0:
		return
	if _active_step == "save":
		_draw_save_highlight()
		return
	var a := 0.45 + 0.55 * (0.5 + 0.5 * sin(_pulse * TAU))
	var col := RetrowaveTheme.CYAN
	if _card != null and str(_card._current.get("accent", "")) == "magenta":
		col = RetrowaveTheme.MAGENTA
	col.a = a
	var r := _highlight_rect.grow(4.0)
	_highlight.draw_rect(r, col, false, 2.0)
	var glow := col
	glow.a = a * 0.35
	_highlight.draw_rect(r.grow(8.0), glow, false, 8.0)


# Save-step Menu highlight (Ink spec): high-contrast gold on a dark backing.
# Draw order: fill tint, dark backing, outer glow, gold main ring on top.
func _draw_save_highlight() -> void:
	var t := 0.5 + 0.5 * sin(_pulse * TAU)
	var gold := Color("#FFD24A")
	var fill := gold
	fill.a = 0.10 + 0.18 * t
	_highlight.draw_rect(_highlight_rect, fill, true)
	var backing := Color("#0B0F1A")
	backing.a = 0.90
	var glow := gold
	glow.a = 0.35 + 0.35 * t
	var ring := gold
	ring.a = 0.80 + 0.20 * t
	# Menu sits near the top/right viewport edges: keep every stroke fully on screen.
	var frame := _save_highlight_frame(_highlight_rect)
	var ring_rect: Rect2 = frame["ring"]
	var glow_rect: Rect2 = frame["glow"]
	_highlight.draw_rect(ring_rect, backing, false, 7.0)
	_highlight.draw_rect(glow_rect, glow, false, 3.0)
	_highlight.draw_rect(ring_rect, ring, false, 4.0)


# Ring/backing rect (target grown 6) and outer glow rect (target grown 11), each edge
# pushed inward so the stroke (half its width outside the rect) stays inside the viewport.
# Unclipped sides keep Ink's exact offsets.
func _save_highlight_frame(target: Rect2) -> Dictionary:
	var vp := Rect2(Vector2.ZERO, Vector2(1280, 720))
	if _highlight != null and _highlight.is_inside_tree():
		vp = _highlight.get_viewport_rect()
	var ring := target.grow(6.0)
	var glow := target.grow(11.0)
	# Outermost ink: backing grows 6 + half of 7px = 9.5; glow grows 11 + half of 3px = 12.5.
	var ring_out := 3.5
	var glow_out := 1.5
	var margin := 1.0
	var rl := vp.position.x + ring_out + margin
	var rt := vp.position.y + ring_out + margin
	var rr := vp.end.x - ring_out - margin
	var rb := vp.end.y - ring_out - margin
	ring = Rect2(
		Vector2(maxf(ring.position.x, rl), maxf(ring.position.y, rt)),
		Vector2.ZERO
	)
	var ring_end := Vector2(minf(target.end.x + 6.0, rr), minf(target.end.y + 6.0, rb))
	ring.size = ring_end - ring.position
	var gl := vp.position.x + glow_out + margin
	var gt := vp.position.y + glow_out + margin
	var gr := vp.end.x - glow_out - margin
	var gb := vp.end.y - glow_out - margin
	glow = Rect2(
		Vector2(maxf(glow.position.x, gl), maxf(glow.position.y, gt)),
		Vector2.ZERO
	)
	var glow_end := Vector2(minf(target.end.x + 11.0, gr), minf(target.end.y + 11.0, gb))
	glow.size = glow_end - glow.position
	return {"ring": ring, "glow": glow}


func _draw_leader() -> void:
	if _leader_suppressed or _card == null or not _card.visible or _highlight_rect.size.x < 4.0:
		return
	var card_rect := Rect2(_card.position, _card.size)
	var to_pt := _point_to_host(_highlight_rect.get_center())
	var from_pt := _nearest_edge_point(card_rect, to_pt)
	var col := RetrowaveTheme.CYAN
	if str(_card._current.get("accent", "")) == "magenta":
		col = RetrowaveTheme.MAGENTA
	_draw_dash(_leader, from_pt, to_pt, col, 2.0)


func _nearest_edge_point(rect: Rect2, pt: Vector2) -> Vector2:
	var x := clampf(pt.x, rect.position.x, rect.end.x)
	var y := clampf(pt.y, rect.position.y, rect.end.y)
	if not rect.has_point(pt):
		return Vector2(x, y)
	var dl := pt.x - rect.position.x
	var dr := rect.end.x - pt.x
	var dt := pt.y - rect.position.y
	var db := rect.end.y - pt.y
	var m := minf(minf(dl, dr), minf(dt, db))
	if is_equal_approx(m, dl):
		return Vector2(rect.position.x, pt.y)
	if is_equal_approx(m, dr):
		return Vector2(rect.end.x, pt.y)
	if is_equal_approx(m, dt):
		return Vector2(pt.x, rect.position.y)
	return Vector2(pt.x, rect.end.y)


func _draw_dash(c: Control, a: Vector2, b: Vector2, col: Color, width: float) -> void:
	var delta := b - a
	var length := delta.length()
	if length < 2.0:
		return
	var dir := delta / length
	var step := 10.0
	var gap := 6.0
	var d := 0.0
	while d < length:
		var p0 := a + dir * d
		var p1 := a + dir * minf(d + step, length)
		c.draw_line(p0, p1, col, width)
		d += step + gap


func _redraw_chrome() -> void:
	if _highlight != null and _highlight.visible:
		_highlight.queue_redraw()
	if _leader != null and _leader.visible:
		_leader.queue_redraw()


# --- Track 4C: compact 4-core walkthrough + loading-screen guard -------------

func start_4core_walkthrough() -> void:
	_walk_progress = FirstSessionWalkthroughDomain.mark_enabled(_walk_progress)
	FirstSessionWalkthroughDomain.save_cfg(_walk_progress)
	_reset_walkthrough_runtime()
	_walk_active = true
	_force_start = false
	_hide_card()
	_hide_prompt()
	_step_log_copy = _log_copy()
	_walk_factory_fp = _player_factory_lines_fingerprint()
	if _overlay_blocks_guide():
		_hide_walkthrough()
		_apply_guide_layer_visible(false)
		return
	_eval_walkthrough()


func skip_4core_step() -> void:
	if not _walk_active:
		return
	var sid := str(_walk_card_step_id())
	if sid.is_empty():
		return
	_walk_progress = FirstSessionWalkthroughDomain.mark_step_done(_walk_progress, sid, true)
	FirstSessionWalkthroughDomain.save_cfg(_walk_progress)
	if bool(_walk_progress.get("completed", false)):
		dismiss_4core_walkthrough()
		return
	_eval_walkthrough()


func dismiss_4core_walkthrough() -> void:
	_walk_progress = FirstSessionWalkthroughDomain.mark_dismissed(_walk_progress)
	FirstSessionWalkthroughDomain.save_cfg(_walk_progress)
	_walk_active = false
	_hide_walkthrough()
	_reset_walkthrough_runtime()
	_suppress_legacy_12_step_after_4core()


func set_test_snapshot_overlay(overlay: Dictionary) -> void:
	_test_snapshot_overlay = overlay.duplicate(true)


func clear_test_snapshot_overlay() -> void:
	_test_snapshot_overlay.clear()


func current_legacy_guide_model() -> Dictionary:
	if _card == null or not is_instance_valid(_card):
		return {}
	var model: Variant = _card.get("_current")
	if model is Dictionary:
		return (model as Dictionary).duplicate(true)
	return {}


func is_legacy_12_step_visible() -> bool:
	if _overlay_blocks_guide():
		return false
	if _layer != null and not _layer.visible:
		return false
	if _host != null and not _host.visible:
		return false
	return (
		_card != null
		and is_instance_valid(_card)
		and _card.visible
		and _card.is_visible_in_tree()
	)


func _suppress_legacy_12_step_after_4core() -> void:
	# Persist so Esc, map clicks, the next `_eval_now` tick, and
	# Return-to-Title → New Game cannot reopen STEP 1/12. Settings replay
	# (`replay` / `set_guide_enabled(true)`) still clears these flags.
	_progress["answered"] = true
	_progress["enabled"] = false
	_progress["completed"] = true
	_progress["reshow_welcome"] = false
	_force_start = false
	TutorialGuideDomain.save_cfg(_progress)
	_hide_card()
	_hide_prompt()


func is_4core_walkthrough_visible() -> bool:
	if _overlay_blocks_guide():
		return false
	if _layer != null and not _layer.visible:
		return false
	if _host != null and not _host.visible:
		return false
	return (
		_walk_card != null
		and is_instance_valid(_walk_card)
		and _walk_card.visible
		and _walk_card.is_visible_in_tree()
	)


func is_welcome_prompt_visible() -> bool:
	if _overlay_blocks_guide():
		return false
	if _layer != null and not _layer.visible:
		return false
	return _prompt != null and is_instance_valid(_prompt) and _prompt.is_visible_in_tree()


func is_guide_layer_shown() -> bool:
	if _overlay_blocks_guide():
		return false
	return _layer != null and _layer.visible and _host != null and _host.visible


func current_4core_step_id() -> String:
	return _walk_card_step_id()


func note_core_action(kind: String) -> void:
	var k := kind.strip_edges().to_lower()
	match k:
		"unit_order", "order_move", "order_attack":
			_walk_unit_ordered = true
		"factory", "factory_assigned", "production":
			_walk_factory_assigned = true
		"research", "research_started", "tech":
			_walk_research_started = true
		"agent_selected":
			_walk_agent_selected = true
		"agent", "agent_assigned":
			_walk_agent_selected = true
			_walk_agent_assigned = true
		"unpause", "clock_unpaused":
			_walk_unpaused = true
		"save", "save_ok":
			_walk_saved = true
		_:
			return
	if _walk_active:
		_eval_walkthrough()


func _build_walkthrough_card() -> void:
	_walk_card = PanelContainer.new()
	_walk_card.name = "Walkthrough4CoreCard"
	_walk_card.visible = false
	_walk_card.mouse_filter = Control.MOUSE_FILTER_STOP
	_walk_card.focus_mode = Control.FOCUS_NONE
	_walk_card.custom_minimum_size = Vector2(300, 0)
	var sb := StyleBoxFlat.new()
	sb.bg_color = RetrowaveTheme.BG_PANEL
	sb.border_color = RetrowaveTheme.CYAN
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	_walk_card.add_theme_stylebox_override("panel", sb)
	var margin := MarginContainer.new()
	margin.name = "WalkthroughMargin"
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_bottom", 10)
	_walk_card.add_child(margin)
	var col := VBoxContainer.new()
	col.name = "WalkthroughCol"
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_theme_constant_override("separation", 6)
	margin.add_child(col)
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	header.add_theme_constant_override("separation", 8)
	col.add_child(header)
	_walk_step_chip = Label.new()
	_walk_step_chip.name = "WalkthroughStepChip"
	_walk_step_chip.focus_mode = Control.FOCUS_NONE
	_walk_step_chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_walk_step_chip.add_theme_font_size_override("font_size", 11)
	_walk_step_chip.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	header.add_child(_walk_step_chip)
	var cat := Label.new()
	cat.name = "WalkthroughCategory"
	cat.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cat.add_theme_font_size_override("font_size", 11)
	cat.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	header.add_child(cat)
	_walk_title = Label.new()
	_walk_title.name = "WalkthroughTitle"
	_walk_title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_walk_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_walk_title.add_theme_font_size_override("font_size", 15)
	_walk_title.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
	col.add_child(_walk_title)
	_walk_body = Label.new()
	_walk_body.name = "WalkthroughBody"
	_walk_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_walk_body.custom_minimum_size = Vector2(276, 0)
	_walk_body.max_lines_visible = 3
	_walk_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_walk_body.add_theme_font_size_override("font_size", 12)
	_walk_body.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
	col.add_child(_walk_body)
	_walk_status = Label.new()
	_walk_status.name = "WalkthroughStatus"
	_walk_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_walk_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_walk_status.add_theme_font_size_override("font_size", 12)
	_walk_status.add_theme_color_override("font_color", RetrowaveTheme.CYAN)
	col.add_child(_walk_status)
	var footer := HBoxContainer.new()
	footer.name = "WalkthroughFooter"
	footer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_theme_constant_override("separation", 8)
	col.add_child(footer)
	var dismiss := _make_walk_btn("Dismiss Guide")
	dismiss.name = "BtnWalkthroughDismiss"
	dismiss.pressed.connect(dismiss_4core_walkthrough)
	footer.add_child(dismiss)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer.add_child(spacer)
	var skip := _make_walk_btn("Skip Step")
	skip.name = "BtnWalkthroughSkip"
	skip.pressed.connect(skip_4core_step)
	footer.add_child(skip)
	_walk_card.set_meta("category_label", cat)
	_host.add_child(_walk_card)


func _make_walk_btn(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.custom_minimum_size = Vector2(0, 28)
	btn.button_down.connect(func() -> void:
		_CloseReleaseSwallow.arm_from(btn)
	)
	RetrowaveTheme.style_secondary_button(btn)
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	return btn


func _eval_walkthrough() -> void:
	if not _walk_active:
		_hide_walkthrough()
		return
	if _opening_posture_open():
		_hide_walkthrough()
		return
	if _overlay_blocks_guide():
		_hide_walkthrough()
		_apply_guide_layer_visible(false)
		return
	_refresh_walkthrough_cues()
	var snap := _walkthrough_snapshot()
	snap["walkthrough_active"] = true
	var result: Dictionary = FirstSessionWalkthroughDomain.evaluate(snap, _walk_progress)
	if not bool(result.get("visible", false)):
		if bool(_walk_progress.get("completed", false)):
			_walk_active = false
			_suppress_legacy_12_step_after_4core()
		_hide_walkthrough()
		return
	var sid := str(result.get("step_id", ""))
	var state := str(result.get("state", "active"))
	if state == "done":
		_present_walkthrough(result)
		_walk_progress = FirstSessionWalkthroughDomain.mark_step_done(_walk_progress, sid, false)
		FirstSessionWalkthroughDomain.save_cfg(_walk_progress)
		if bool(_walk_progress.get("completed", false)):
			_walk_active = false
			_hide_walkthrough()
			_suppress_legacy_12_step_after_4core()
			return
		result = FirstSessionWalkthroughDomain.evaluate(_walkthrough_snapshot(), _walk_progress)
		if not bool(result.get("visible", false)):
			_hide_walkthrough()
			return
	_present_walkthrough(result)


func _present_walkthrough(result: Dictionary) -> void:
	if _walk_card == null or _host == null:
		return
	if _overlay_blocks_guide():
		_hide_walkthrough()
		return
	var n := int(result.get("n", 0))
	var total := int(result.get("step_total", FirstSessionWalkthroughDomain.STEP_COUNT))
	_walk_step_chip.text = "STEP %d / %d" % [n, total]
	var cat: Label = _walk_card.get_meta("category_label") as Label
	if cat != null:
		cat.text = str(result.get("category", "")).to_upper()
	_walk_title.text = str(result.get("title", ""))
	_walk_body.text = str(result.get("body", ""))
	_walk_status.text = str(result.get("status_text", ""))
	_walk_status.visible = not _walk_status.text.is_empty()
	_walk_card.set_meta("step_id", str(result.get("step_id", "")))
	_walk_card.visible = true
	_walk_card.reset_size()
	_place_walkthrough_card()


func _place_walkthrough_card() -> void:
	if _walk_card == null or _host == null:
		return
	var host_size := _host.size
	if host_size.x < 8.0:
		host_size = Vector2(1280, 800)
	_walk_card.reset_size()
	var cs := _walk_card.get_combined_minimum_size()
	cs.x = maxf(cs.x, 300.0)
	if cs.y < 8.0:
		cs.y = 132.0
	_walk_card.size = cs
	# Bottom-right corner. Never cover the map centre at 1280×800.
	var pos := Vector2(host_size.x - cs.x - 16.0, host_size.y - cs.y - 16.0)
	pos.x = clampf(pos.x, 16.0, host_size.x - cs.x - 8.0)
	pos.y = clampf(pos.y, TOP_CHROME, host_size.y - cs.y - 8.0)
	var center := Vector2(host_size.x * 0.5, host_size.y * 0.5)
	var card_r := Rect2(pos, cs)
	if card_r.has_point(center):
		pos = Vector2(host_size.x - cs.x - 16.0, host_size.y - cs.y - 16.0)
	_walk_card.position = pos


func _hide_walkthrough() -> void:
	if _walk_card != null and is_instance_valid(_walk_card):
		_walk_card.visible = false


func _walk_card_step_id() -> String:
	if _walk_card == null or not is_instance_valid(_walk_card):
		return ""
	return str(_walk_card.get_meta("step_id", ""))


func _reset_walkthrough_runtime() -> void:
	_walk_unit_ordered = false
	_walk_factory_assigned = false
	_walk_research_started = false
	_walk_agent_selected = false
	_walk_agent_assigned = false
	_walk_unpaused = false
	_walk_saved = false
	_walk_factory_fp = ""
	_walk_agent_screen = false


func _refresh_walkthrough_cues() -> void:
	var log_new := _log_new_keys(_step_log_copy)
	if log_new.has("order_move") or log_new.has("order_attack"):
		_walk_unit_ordered = true
	if log_new.has("save_ok"):
		_walk_saved = true
	if not _clock_is_paused():
		_walk_unpaused = true
	if _factory_fingerprint_changed():
		_walk_factory_assigned = true
	if _agent_screen_visible():
		_walk_agent_selected = true


func _walkthrough_snapshot() -> Dictionary:
	var base := _snapshot_now()
	base["walkthrough_active"] = _walk_active
	base["loading_overlay"] = _loading_overlay_active()
	base["unit_ordered"] = _walk_unit_ordered
	base["factory_assigned"] = _walk_factory_assigned
	base["research_started"] = _walk_research_started
	base["agent_selected"] = _walk_agent_selected or _walk_agent_screen
	base["agent_assigned"] = _walk_agent_assigned
	base["clock_unpaused"] = _walk_unpaused or not bool(base.get("time_paused", true))
	base["agent_screen_visible"] = _agent_screen_visible()
	base["cue_save_ok"] = bool(base.get("cue_save_ok", false)) or _walk_saved
	base["cue_order_move"] = bool(base.get("cue_order_move", false)) or _walk_unit_ordered
	return base


func _factory_fingerprint_changed() -> bool:
	if _walk_factory_fp.is_empty():
		_walk_factory_fp = _player_factory_lines_fingerprint()
		return false
	var now := _player_factory_lines_fingerprint()
	if now.is_empty() or now == _walk_factory_fp:
		return false
	return true


func _player_factory_lines_fingerprint() -> String:
	if typeof(FactoryManager) == TYPE_NIL:
		return ""
	var facts: Variant = FactoryManager.get("factories")
	if not (facts is Dictionary):
		return ""
	var player := _player_tag()
	var parts: PackedStringArray = PackedStringArray()
	for key in (facts as Dictionary).keys():
		var f: Variant = (facts as Dictionary)[key]
		if f == null or not (f is Object):
			continue
		var owner := str((f as Object).get("owner_tag")).strip_edges().to_upper()
		if owner != player:
			continue
		var fid := str((f as Object).get("factory_id"))
		var lines: Variant = (f as Object).get("assigned_lines")
		var line_s := ""
		if lines is Array:
			for lid in lines:
				line_s += str(lid) + ","
		parts.append("%s:%s" % [fid, line_s])
	parts.sort()
	return ",".join(parts)


func _agent_screen_visible() -> bool:
	if _walk_agent_screen:
		return true
	var screen := _find_named("AgentAssignmentScreen")
	return screen != null and _node_visible_in_tree(screen)


func _on_walk_research_started(_country_tag: String, _tech_id: String) -> void:
	note_core_action("research_started")


func _on_walk_agent_assigned(_agent_id: String, _mission_id: String) -> void:
	note_core_action("agent_assigned")


func _walk_card_owns_pointer() -> bool:
	if _walk_card == null or not is_instance_valid(_walk_card) or not _walk_card.is_visible_in_tree():
		return false
	var vp := get_viewport()
	if vp == null:
		return false
	var pos := vp.get_mouse_position()
	if _walk_card.get_global_rect().grow(2.0).has_point(pos):
		return true
	var hov: Control = vp.gui_get_hovered_control()
	var n: Node = hov
	while n != null:
		if n == _walk_card:
			return true
		n = n.get_parent()
	return false


func _walk_card_owns_event(event: InputEvent) -> bool:
	if _walk_card == null or not is_instance_valid(_walk_card) or not _walk_card.is_visible_in_tree():
		return false
	if not (event is InputEventMouse):
		return _walk_card_owns_pointer()
	var pos := (event as InputEventMouse).position
	return _walk_card.get_global_rect().grow(2.0).has_point(pos)


func _overlay_blocks_guide() -> bool:
	if _title_is_open():
		return true
	if _loading_overlay_active():
		return true
	return false


func _loading_overlay_active() -> bool:
	var tree := get_tree()
	if tree == null:
		return false
	for n in tree.get_nodes_in_group("loading_screen"):
		if n == null or not is_instance_valid(n) or n.is_queued_for_deletion():
			continue
		if str(n.name).ends_with("_dying"):
			continue
		if n is CanvasLayer:
			if (n as CanvasLayer).visible:
				return true
		elif n is CanvasItem:
			if (n as CanvasItem).visible:
				return true
		else:
			return true
	return false


func _apply_guide_layer_visible(on: bool) -> void:
	_guide_surfaces_forced_hidden = not on
	if _layer != null:
		_layer.visible = on
	if _host != null:
		_host.visible = on


func _apply_loading_visibility_guard() -> void:
	if not _overlay_blocks_guide():
		if _guide_surfaces_forced_hidden:
			_apply_guide_layer_visible(true)
		return
	_hide_card()
	_hide_prompt()
	_hide_walkthrough()
	_apply_guide_layer_visible(false)


func _prepare_boot_closed_progress() -> void:
	var snap := _snapshot_now()
	var boot_tag := str(snap.get("player_tag", "")).strip_edges().to_upper()
	var boot_has_guide := TutorialGuideDomain.has_guide_for(boot_tag, true)
	# GER 4C Dismiss persist-sets guide completed=true. That is not Italy/Japan
	# completing their own spec — a new ITA/JAP dad campaign must autostart.
	if (
		bool(snap.get("dad_build", false))
		and boot_has_guide
		and boot_tag != "GER"
		and bool(_progress.get("completed", false))
		and not bool(_progress.get("enabled", false))
	):
		_progress["completed"] = false
		_progress["answered"] = false
		_progress["done_steps"] = []
		_progress["skipped_steps"] = []
	_progress = TutorialGuideDomain.dad_autostart_progress(snap, _progress)
	if bool(snap.get("dad_build", false)) and boot_has_guide and bool(_progress.get("enabled", false)) and not bool(_progress.get("completed", false)):
		_progress["done_steps"] = []
		_progress["skipped_steps"] = []
		_progress["reshow_welcome"] = true
		_target_tag = _spec_default_target()
	TutorialGuideDomain.save_cfg(_progress)


func _finish_boot_closed_start() -> void:
	_boot_closed_pending = false
	if _overlay_blocks_guide():
		_boot_closed_pending = true
		_hide_card()
		_hide_prompt()
		_hide_walkthrough()
		_apply_guide_layer_visible(false)
		return
	_prepare_boot_closed_progress()
	if _try_start_briefing_on_boot():
		return
	var snap := _snapshot_now()
	if _is_dad_nation_guide(snap):
		_hide_walkthrough()
		_walk_active = false
		if TutorialGuideDomain.should_show_prompt(snap, _progress):
			_show_prompt()
			return
		if TutorialGuideDomain.should_auto_start(snap, _progress) or _force_start:
			_eval_now()
		return
	if _walk_active:
		_eval_walkthrough()
		return
	if TutorialGuideDomain.should_show_prompt(snap, _progress):
		_show_prompt()
		return
	if FirstSessionWalkthroughDomain.should_auto_start(_walkthrough_snapshot(), _walk_progress):
		start_4core_walkthrough()
		return
	if (
		bool(_walk_progress.get("completed", false))
		and not _force_start
		and not bool(_progress.get("enabled", false))
	):
		_hide_card()
		_hide_prompt()
		return
	if TutorialGuideDomain.should_auto_start(snap, _progress) or _force_start:
		_eval_now()


## True while Esc belongs to the guide (visible prompt or live briefing).
## TopInfoBar's gated-MapRenderer Esc backup must not steal these.
func is_holding_escape() -> bool:
	if _prompt != null and is_instance_valid(_prompt) and _prompt.is_visible_in_tree():
		return true
	return _briefing_is_holding_map()


func _briefing_is_holding_map() -> bool:
	if not _briefing_active:
		return false
	if _briefing_panel == null or not is_instance_valid(_briefing_panel):
		_briefing_active = false
		return false
	if _briefing_panel.has_method("is_open") and bool(_briefing_panel.call("is_open")):
		return true
	if _briefing_panel.has_method("is_holding_close_release") and bool(_briefing_panel.call("is_holding_close_release")):
		return true
	_briefing_active = false
	return false


func _dismiss_briefing_for_session_reset() -> void:
	_briefing_active = false
	_briefing_restore_unpause = false
	if _briefing_panel != null and is_instance_valid(_briefing_panel):
		var closed_cb := Callable(self, "_on_briefing_closed")
		if _briefing_panel.has_signal("closed") and _briefing_panel.is_connected("closed", closed_cb):
			_briefing_panel.disconnect("closed", closed_cb)
		if _briefing_panel.has_method("force_dismiss"):
			_briefing_panel.call("force_dismiss")
		if not _briefing_panel.is_queued_for_deletion():
			_briefing_panel.name = "HistoryBriefingPanel_dying"
			_briefing_panel.queue_free()
	_briefing_panel = null
	_gate_map_input(false)


# M1-B2 history briefing. Additive. Local UI only; no sim writes.
func _try_start_briefing_on_boot() -> bool:
	if not bool(_HistoryBriefingDomain.call("should_show", _briefing_snapshot())):
		return false
	_start_briefing(false)
	return _briefing_active


func _briefing_snapshot() -> Dictionary:
	var snap := _snapshot_now()
	snap["show_on_new_campaigns"] = bool(_HistoryBriefingDomain.call("is_enabled"))
	return snap


func replay_briefing() -> void:
	var year := 1936
	if typeof(TimeManager) != TYPE_NIL and "scenario_start_year" in TimeManager:
		year = int(TimeManager.scenario_start_year)
	if year != 1936:
		return
	if str(_HistoryBriefingDomain.call("path_for", _player_tag())).is_empty():
		return
	_start_briefing(true)


func set_briefing_enabled(on: bool) -> void:
	_HistoryBriefingDomain.call("set_enabled", on)


func is_briefing_enabled() -> bool:
	return bool(_HistoryBriefingDomain.call("is_enabled"))


func _start_briefing(restore_unpause: bool) -> void:
	var doc_v: Variant = _HistoryBriefingDomain.call("load_doc", _player_tag())
	if typeof(doc_v) != TYPE_DICTIONARY or (doc_v as Dictionary).is_empty():
		return
	var doc: Dictionary = doc_v
	_hide_card()
	_hide_prompt()
	if _briefing_active:
		_ensure_briefing_panel()
		if _briefing_panel != null and _briefing_panel.has_method("open_document"):
			_briefing_panel.call("open_document", doc)
		_gate_map_input(true)
		return
	var was_paused := _clock_is_paused()
	if not was_paused:
		_pause_public_clock()
	_briefing_restore_unpause = restore_unpause and not was_paused
	_briefing_active = true
	_ensure_briefing_panel()
	if _briefing_panel != null and _briefing_panel.has_method("open_document"):
		_briefing_panel.call("open_document", doc)
		var btag := str(_briefing_snapshot().get("player_tag", "")).strip_edges().to_upper()
		print("[Briefing] launched for %s" % (btag if not btag.is_empty() else "UNKNOWN"))
	_gate_map_input(true)


func _ensure_briefing_panel() -> void:
	if _briefing_panel != null and is_instance_valid(_briefing_panel):
		return
	var panel: Node = _HistoryBriefingPanel.new()
	panel.name = "HistoryBriefingPanel"
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	if panel.has_signal("closed"):
		panel.connect("closed", Callable(self, "_on_briefing_closed"))
	add_child(panel)
	_briefing_panel = panel


func _on_briefing_closed() -> void:
	_briefing_active = false
	# Same release guard as the prompt: if the closing click's left button is
	# still down, keep the map deaf until it is up (_process releases it).
	_release_map_after_prompt()
	if _briefing_restore_unpause:
		_restore_briefing_clock()
	_handoff_after_briefing()


func _handoff_after_briefing() -> void:
	var snap := _snapshot_now()
	var tag := str(snap.get("player_tag", "")).strip_edges().to_upper()
	var has := TutorialGuideDomain.has_guide_for(tag, bool(snap.get("dad_build", false)))
	# Italy/Japan dad 9/7-step: skip GER 4C auto-start and the 4C-completed
	# suppress that otherwise hid or replaced the nation spec after Skip Briefing.
	if _is_dad_nation_guide(snap):
		_hide_walkthrough()
		_walk_active = false
		if has and (TutorialGuideDomain.should_auto_start(snap, _progress) or _force_start):
			_eval_now()
			return
		if tag == "ITA" and not _force_start:
			if _clock_is_paused():
				_toast_paused_ready()
			return
		if has and TutorialGuideDomain.should_show_prompt(snap, _progress):
			_show_prompt()
			return
		if _clock_is_paused():
			_toast_paused_ready()
		return
	if (
		bool(_walk_progress.get("completed", false))
		and not _force_start
		and not bool(_progress.get("enabled", false))
	):
		_hide_card()
		_hide_prompt()
		if _clock_is_paused():
			_toast_paused_ready()
		return
	if FirstSessionWalkthroughDomain.should_auto_start(_walkthrough_snapshot(), _walk_progress):
		start_4core_walkthrough()
		return
	# Dedupe P1 #13: Italy already received its 1936 opening briefing; if the guide auto-starts, go straight to it with no redundant pause notice.
	if has and (TutorialGuideDomain.should_auto_start(snap, _progress) or _force_start):
		_eval_now()
		return
	if tag == "ITA" and not _force_start:
		if _clock_is_paused():
			_toast_paused_ready()
		return
	if has and TutorialGuideDomain.should_show_prompt(snap, _progress):
		_show_prompt()
		return
	if _clock_is_paused():
		_toast_paused_ready()


func _toast_paused_ready() -> void:
	if _briefing_active or _force_start:
		return
	if _card != null and is_instance_valid(_card) and _card.visible:
		return
	if _prompt != null and is_instance_valid(_prompt) and _prompt.visible:
		return
	var snap := _snapshot_now()
	if TutorialGuideDomain.should_auto_start(snap, _progress) or TutorialGuideDomain.should_show_prompt(snap, _progress):
		return
	if typeof(LeaderEventUI) == TYPE_NIL:
		return
	if LeaderEventUI.has_method("show_toast"):
		LeaderEventUI.show_toast("The game is paused. Press Space when you are ready.")


func _clock_is_paused() -> bool:
	var clock := _clock()
	if clock != null and "is_paused" in clock:
		return bool(clock.get("is_paused"))
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("is_paused"):
		return bool(TimeManager.is_paused())
	return true


func _pause_public_clock() -> void:
	var clock := _clock()
	if clock != null and clock.has_method("pause"):
		clock.call("pause")


func _restore_briefing_clock() -> void:
	_briefing_restore_unpause = false
	var clock := _clock()
	if clock == null or not ("is_paused" in clock) or not bool(clock.get("is_paused")):
		return
	var btn: Button = clock.get("pause_button") as Button
	if btn != null:
		btn.pressed.emit()
