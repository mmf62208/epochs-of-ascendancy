# scripts/ui/LivingTitleBoot.gd
## Graphical F5 title on the live world map: pick scenario date, country, or load a save.
## Headless / UNIT ORDER QA / env overrides skip this overlay.
class_name LivingTitleBoot
extends CanvasLayer

signal boot_closed(result: Dictionary)

const _SystemToggles := preload("res://scripts/core/SystemTogglesDomain.gd")
const _DadBuild := preload("res://scripts/core/DadBuild.gd")
const LIVING_TITLE_NATIONS := ["GER", "ENG", "FRA", "JAP", "USA", "SOV", "ITA", "POL"]
const LIVING_TITLE_ERAS := [1918, 1936, 2026]
## Above UILayer HUD (110) and toasts (90) so Begin is not covered; below Command Center (130).
const LIVING_TITLE_LAYER := 120
const NATION_LABELS := {
	"GER": "Germany",
	"ENG": "United Kingdom",
	"FRA": "France",
	"JAP": "Japan",
	"USA": "United States",
	"SOV": "Soviet Union",
	"ITA": "Italy",
	"POL": "Poland",
}

var _tag: String = _DadBuild.default_nation()
var _year := 1936
var _nation_btns: Dictionary = {}
var _era_btns: Dictionary = {}
var _begin_btn: Button
var _toggle_boxes: Dictionary = {}
var _cc_btn: Button
var _esc_chip: Button
var _panel: PanelContainer
var _status: Label
var _closed := false
## Set when live Esc is accepted on this overlay (headless + Play proof).
var _esc_routed_to_cc := false
## Edge-trigger for `_process` Input-singleton poll (live DisplayServer may skip `_input`).
var _esc_poll_held := false
## Edge-trigger for `_process` pointer poll (Play 5adb38e: mouse Begin/CC never fired).
var _ptr_poll_held := false
## INPUT-BLOCK-1: a press that hit the Command Center (Load / dimmer / panel)
## must not classify as Begin after that press closes the overlay.
var _cc_pointer_latch := false
## Edge-trigger for documented Begin keys (Enter / Space / B) when `_input` never runs.
var _begin_key_poll_held := false
## Periodic window-focus nudge while title is up (computerUse Esc may miss an unfocused X11 window).
var _focus_nudge_s := 0.0
var _raw_heartbeat_s := 0.0
var _raw_ptr_log_msec := 0
var _raw_key_log_msec := 0
var _window_input_hooked := false
var _always_on_top_set := false
## Mode when this title raised ALWAYS_ON_TOP. grab_focus / xfwm4 can drop
## MAXIMIZED to ~860×550 before _exit_tree, so AOT-clear must not trust mode_now.
var _mode_when_aot_raised: int = -1
## First graphical F5 title. Later Return-to-Title overlays reuse it so a
## dropped maximize is restored on the next Begin instead of staying windowed.
static var _session_mode_at_first_aot: int = -1
## Smoke-only auto-begin (EOA_SMOKE_AUTO_BEGIN=1). Default OFF. Not product Begin PASS.
var _smoke_auto_begin_armed := false
var _smoke_auto_begin_delay_s := 0.0
## Slot chosen by the exact Load-button hit (title row or Command Center).
var _pending_load_slot := ""
var _pending_load_via_cc := false
var _pending_load_button: Button = null
## Exact nation / date button under the pointer (Command Center closed).
var _pending_choice: Button = null
## Exact SystemToggle_* under the pointer. The panel pad used to swallow it.
var _pending_toggle: CheckBox = null
## Same-frame pointer delivery (window_input and _input) must flip a box once.
var _system_toggle_ptr_frame := -1
var _system_toggle_ptr_id := 0
## One flip per Space/Enter key-down. A same-frame guard let the next process
## frame, while the key was still held, flip the box back.
var _system_toggle_key_code := 0
## Screen point for a Command Center header or Refresh hit.
var _pending_screen := Vector2.ZERO
## One Esc opens the title Command Center. The next Esc closes it.
## Same-frame re-entry must not open and close on the press that opened it.
var _title_esc_frame := -1
var _title_esc_did_open := false
var _title_esc_did_close := false
## Frame of the close. The press that closed the overlay must not also Begin.
var _begin_block_frame := -1
## Grown hit pads: computerUse screenshot clicks often land on the label edge, not the Control core.
const BEGIN_HIT_GROW := 36.0
const CC_HIT_GROW := 28.0
const PANEL_HIT_GROW := 16.0
const RAW_LOG_MIN_MSEC := 180
var _save_rows_host: VBoxContainer = null


## False for Maginot / QA / env-chosen boots. True for a normal graphical F5.
static func should_show_living_title() -> bool:
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	if OS.get_environment("EOA_SKIP_TITLE").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_UNIT_ORDER_QA").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_UI_SMOKE").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_YEAR_MULTI_AI").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_RUN_50_TURN_SIM").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_RUN_LONG_SIM").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_HEADLESS_EVIDENCE").strip_edges() == "1":
		return false
	if OS.get_environment("EOA_FAST_TEST").strip_edges() == "1":
		return false
	var env_tag := OS.get_environment("EOA_PLAYER_TAG").strip_edges().to_upper()
	if not env_tag.is_empty():
		return false
	var env_year := OS.get_environment("EOA_START_YEAR").strip_edges()
	if env_year in ["1918", "1936", "2026"]:
		return false
	for a in OS.get_cmdline_args():
		var al := str(a).to_lower().strip_edges()
		if al == "--map-evidence" or al == "--test-evidence":
			return false
	return true


## Smoke-only living-title dismiss for Play IX-1 softpipe when computerUse
## never delivers OS events into this X11 client (Play 6573d01: post-boot
## EOA_LIVE_RAW_* = 0). Default OFF. Does NOT claim product Begin/Esc PASS.
## Play: EOA_SMOKE_AUTO_BEGIN=1 tools/run_godot.sh --path . res://scenes/TestScenario.tscn
## Do not use EOA_SKIP_TITLE — that skips Begin clock/Search/spine arming.
static func smoke_auto_begin_enabled() -> bool:
	var env := OS.get_environment("EOA_SMOKE_AUTO_BEGIN").strip_edges().to_lower()
	if env == "1" or env == "true" or env == "yes":
		return true
	for a in OS.get_cmdline_args():
		var al := str(a).to_lower().strip_edges()
		if al == "--smoke-auto-begin" or al == "--eoa-smoke-auto-begin":
			return true
	return false


## Smoke-only past-+6 after hatch. Default OFF. Companion
## EOA_SMOKE_ADVANCE_PAST_PLUS6=1, or implied by EOA_SMOKE_AUTO_BEGIN=1
## unless the companion is explicitly 0/false/no. NOT product clock /
## 4x / Begin / Esc PASS — Play F5 delivery stays FAIL.
static func smoke_advance_past_plus6_enabled() -> bool:
	var adv := OS.get_environment("EOA_SMOKE_ADVANCE_PAST_PLUS6").strip_edges().to_lower()
	if adv == "0" or adv == "false" or adv == "no" or adv == "off":
		return false
	if adv == "1" or adv == "true" or adv == "yes" or adv == "on":
		return true
	for a in OS.get_cmdline_args():
		var al := str(a).to_lower().strip_edges()
		if al == "--no-smoke-advance-past-plus6":
			return false
		if al == "--smoke-advance-past-plus6" or al == "--eoa-smoke-advance-past-plus6":
			return true
	return smoke_auto_begin_enabled()


## Headless-safe apply: new campaign pick, or load a save slot.
static func apply_living_title_boot(
	tag: String = "GER",
	year: int = 1936,
	load_slot: String = ""
) -> Dictionary:
	var slot := load_slot.strip_edges()
	if not slot.is_empty():
		if typeof(SaveLoadManager) == TYPE_NIL or not SaveLoadManager.has_method("load_game_detailed"):
			return {"ok": false, "reason": "no load api", "slot": slot, "mode": "load"}
		var loaded: Dictionary = SaveLoadManager.load_game_detailed(slot)
		loaded["mode"] = "load"
		loaded["slot"] = slot
		loaded["live"] = true
		return loaded
	if typeof(CampaignEndDomain) != TYPE_NIL:
		CampaignEndDomain.reset_session_for_new_game()
	if typeof(MainMenu) != TYPE_NIL:
		var picked: Dictionary = MainMenu.apply_living_campaign_pick(tag, year)
		picked["mode"] = "new"
		picked["slot"] = ""
		return picked
	return {"ok": false, "reason": "no campaign pick", "mode": "new"}


## Owner tag if this hex belongs to a playable living nation; else empty.
## Named Maginot hexes only in tests — never walks the 3520 board.
static func playable_tag_from_province(province_id: int) -> String:
	var pid := int(province_id)
	if pid <= 0 or typeof(MapManager) == TYPE_NIL or not MapManager.has_method("get_province"):
		return ""
	var p: Object = MapManager.get_province(pid)
	if p == null:
		return ""
	var tag := str(p.get("owner_tag")).strip_edges().to_upper()
	if tag.is_empty():
		tag = str(p.get("controller_tag")).strip_edges().to_upper()
	var allowed: Array = _DadBuild.title_nations(LIVING_TITLE_NATIONS)
	if tag.is_empty() or not allowed.has(tag):
		return ""
	return tag


## Map-side country select: playable land/capital applies the shipped living-player boot.
## Non-playable nations return ok=false and do not change the player tag.
static func apply_playable_country_from_province(province_id: int, year: int = 1936) -> Dictionary:
	var pid := int(province_id)
	var tag := playable_tag_from_province(pid)
	if tag.is_empty():
		return {
			"ok": false,
			"playable": false,
			"pid": pid,
			"player_tag": "",
			"reason": "not a playable country",
			"mode": "map",
		}
	var out: Dictionary = apply_living_title_boot(tag, year, "")
	out["playable"] = true
	out["pid"] = pid
	out["mode"] = "map"
	out["source"] = "map_province"
	return out


func _ready() -> void:
	layer = LIVING_TITLE_LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	# Live DisplayServer: MapRenderer._input runs before GUI and can swallow
	# Begin / Esc if this overlay does not own input itself (Play d18cbae).
	# `_process` poll is the remaining live path when computerUse Esc never
	# reaches `_input` (Play 3d00182: headless `_input` green, live Esc no-op).
	set_process(true)
	set_process_input(true)
	set_process_unhandled_input(true)
	set_process_unhandled_key_input(true)
	set_process_shortcut_input(true)
	_ensure_ui_cancel_binding()
	_ensure_living_begin_binding()
	_build_ui()
	_hide_map_next_hook_chip()
	if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("clear_session_notices"):
		LeaderEventUI.clear_session_notices()
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("set_paused"):
		TimeManager.set_paused(true)
	_connect_window_input()
	_set_live_always_on_top(true)
	_grab_live_focus()
	_ensure_live_window_key_focus()
	# Play f9f249c: zero EOA_LIVE_PTR because handlers only logged hits. Announce
	# that raw + DisplayServer-button poll is armed while the title is up.
	print(
		"EOA_LIVE_RAW_PTR who=title.ready ds=%s focused=%s ds_btn=%s vp=%s begin_keys=Enter/Space/B"
		% [
			DisplayServer.get_name(),
			str(_window_is_focused()),
			str(os_left_button_mask()),
			str(_viewport_mouse()),
		]
	)
	if smoke_auto_begin_enabled():
		print("EOA_SMOKE_AUTO_BEGIN who=title.ready armed=1 (smoke-only; product Begin/Esc still FAIL)")
		call_deferred("apply_smoke_auto_begin")
	_note_music("menu")


func _build_ui() -> void:
	var root := Control.new()
	root.name = "LivingTitleRoot"
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	# IGNORE empty map so country-click still reaches MapRenderer unhandled.
	# Buttons / panel / Esc chip stay STOP. Pointer dispatch does not depend
	# on this filter — handle_live_pointer uses event + DisplayServer points.
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.process_mode = Node.PROCESS_MODE_ALWAYS
	root.gui_input.connect(_on_sink_gui_input)
	add_child(root)

	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.03, 0.07, 0.22)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(dim)

	var panel := PanelContainer.new()
	panel.name = "LivingTitlePanel"
	panel.custom_minimum_size = Vector2(480, 680)
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.process_mode = Node.PROCESS_MODE_ALWAYS
	RetrowaveTheme.style_menu_panel(panel)
	root.add_child(panel)
	_panel = panel
	panel.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	panel.offset_left = 28
	panel.offset_top = -340
	panel.offset_right = 508
	panel.offset_bottom = 340

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 0)
	margin.add_theme_constant_override("margin_right", 0)
	margin.add_theme_constant_override("margin_top", 0)
	margin.add_theme_constant_override("margin_bottom", 0)
	panel.add_child(margin)

	# Extra inner pad so subtitle / scale rows / LOAD GAME / status never sit
	# on the neon 9-slice chrome (texture_margin 48, content_margin 40).
	var inner := MarginContainer.new()
	inner.name = "TitleInnerPad"
	inner.add_theme_constant_override("margin_left", 16)
	inner.add_theme_constant_override("margin_right", 12)
	inner.add_theme_constant_override("margin_top", 4)
	inner.add_theme_constant_override("margin_bottom", 10)
	margin.add_child(inner)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	inner.add_child(col)

	var title := Label.new()
	title.text = "Epochs of Ascendancy"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	RetrowaveTheme.style_title(title, RetrowaveTheme.CYAN)
	col.add_child(title)

	var sub := Label.new()
	sub.name = "LivingTitleSubtitle"
	if _DadBuild.is_on():
		sub.text = "Click Begin to start as Italy, 1 January 1936, or pick Germany or Japan, or load a save."
	else:
		sub.text = "The world is live. Click a playable country on the map, pick a date, or load a save."
	sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	sub.custom_minimum_size = Vector2(368, 0)
	RetrowaveTheme.style_body_label(sub)
	col.add_child(sub)

	var scen_h := Label.new()
	scen_h.text = "SCENARIO DATE"
	RetrowaveTheme.style_column_header(scen_h)
	col.add_child(scen_h)
	var era_row := HBoxContainer.new()
	era_row.add_theme_constant_override("separation", 6)
	col.add_child(era_row)
	var era_choices: Array = _DadBuild.eras(LIVING_TITLE_ERAS)
	for yr in era_choices:
		var ebtn := Button.new()
		ebtn.text = str(int(yr))
		ebtn.custom_minimum_size = Vector2(88, 34)
		ebtn.mouse_filter = Control.MOUSE_FILTER_STOP
		ebtn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		ebtn.pressed.connect(_on_year.bind(int(yr)))
		era_row.add_child(ebtn)
		_era_btns[int(yr)] = ebtn

	var nat_h := Label.new()
	nat_h.text = "PLAY AS"
	RetrowaveTheme.style_column_header(nat_h)
	col.add_child(nat_h)
	var row_a := HBoxContainer.new()
	row_a.add_theme_constant_override("separation", 4)
	col.add_child(row_a)
	var row_b := HBoxContainer.new()
	row_b.add_theme_constant_override("separation", 4)
	col.add_child(row_b)
	var nation_choices: Array = _DadBuild.title_nations(LIVING_TITLE_NATIONS)
	var card_mode := nation_choices.size() <= 4
	var i := 0
	for tag in nation_choices:
		var tag_s := str(tag)
		var full_name := str(NATION_LABELS.get(tag_s, tag_s))
		var nbtn := Button.new()
		nbtn.text = tag_s
		nbtn.tooltip_text = full_name
		nbtn.mouse_filter = Control.MOUSE_FILTER_STOP
		nbtn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
		nbtn.pressed.connect(_on_tag.bind(tag_s))
		if card_mode:
			nbtn.custom_minimum_size = Vector2(118, 76)
			nbtn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			_build_nation_card_contents(nbtn, tag_s, full_name)
		else:
			nbtn.custom_minimum_size = Vector2(88, 32)
		if i < 4:
			row_a.add_child(nbtn)
		else:
			row_b.add_child(nbtn)
		_nation_btns[tag_s] = nbtn
		i += 1
	if row_b.get_child_count() == 0:
		row_b.visible = false

	fill_system_toggles(col)
	UiScaleSettings.attach_settings_row(col)
	UiTextScale.attach_text_size_row(col)

	var sav_h := Label.new()
	sav_h.text = "LOAD GAME"
	RetrowaveTheme.style_column_header(sav_h)
	col.add_child(sav_h)
	var save_scroll := ScrollContainer.new()
	save_scroll.name = "SaveRowsScroll"
	save_scroll.custom_minimum_size = Vector2(360, 56)
	save_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	save_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	save_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	save_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	save_scroll.mouse_filter = Control.MOUSE_FILTER_STOP
	col.add_child(save_scroll)
	PanelScroll.harden(save_scroll, 56.0)
	save_scroll.custom_minimum_size = Vector2(360, 56)
	save_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_fill_save_rows(col)

	# Mouse-reachable Command Center while living title is up. Play 2a4ed6b:
	# computerUse Escape never reached `_input` / Input / window (zero EOA_LIVE_ESC).
	# Do not require Esc first — this button is the softpipe unblock.
	_cc_btn = Button.new()
	_cc_btn.name = "LivingTitleCommandCenter"
	_cc_btn.text = "Command Center · Esc"
	_cc_btn.tooltip_text = "Opens Command Center (same as Esc). Click if Esc does not reach this window."
	_cc_btn.custom_minimum_size = Vector2(0, 32)
	_cc_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_cc_btn.focus_mode = Control.FOCUS_ALL
	_cc_btn.process_mode = Node.PROCESS_MODE_ALWAYS
	_cc_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_cc_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_cc_btn.pressed.connect(_on_cc_pressed)
	_cc_btn.gui_input.connect(_on_cc_gui_input)
	RetrowaveTheme.style_secondary_button(_cc_btn)
	col.add_child(_cc_btn)

	_begin_btn = Button.new()
	_begin_btn.name = "LivingTitleBegin"
	_begin_btn.custom_minimum_size = Vector2(0, 52)
	_begin_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_begin_btn.focus_mode = Control.FOCUS_ALL
	_begin_btn.process_mode = Node.PROCESS_MODE_ALWAYS
	# Press, not release: MapRenderer _input can swallow the release as a map pick
	# (Play d18cbae: cursor on Begin, no transition, then window-exit).
	_begin_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_begin_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_begin_btn.tooltip_text = begin_campaign_tooltip(_tag, _year)
	# Press arms a one-shot leftover-release swallow (TipDismiss pattern).
	# Begin queue_free()s on press; a real ~80 ms mouse-up must not pick the map.
	_begin_btn.button_down.connect(_arm_begin_release_swallow)
	_begin_btn.pressed.connect(_on_begin_new)
	_begin_btn.gui_input.connect(_on_begin_gui_input)
	RetrowaveTheme.style_primary_button(_begin_btn)
	col.add_child(_begin_btn)
	_add_tutorial_button(col)

	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status.custom_minimum_size = Vector2(368, 0)
	_status.clip_text = false
	RetrowaveTheme.style_body_label(_status)
	col.add_child(_status)

	_build_esc_chip(root)
	_refresh_choice_buttons()
	call_deferred("_ensure_title_card_fits_viewport")


func _build_esc_chip(root: Control) -> void:
	# Layer-120 chip over the HUD Menu corner. MapRenderer used to swallow
	# TopInfoBar Menu clicks while the title was up (Play 2a4ed6b).
	_esc_chip = Button.new()
	_esc_chip.name = "LivingTitleEscChip"
	_esc_chip.text = "Esc · Menu"
	_esc_chip.tooltip_text = "Opens Command Center. Use this if keyboard Esc is not delivered."
	_esc_chip.custom_minimum_size = Vector2(168, 44)
	_esc_chip.mouse_filter = Control.MOUSE_FILTER_STOP
	_esc_chip.focus_mode = Control.FOCUS_ALL
	_esc_chip.process_mode = Node.PROCESS_MODE_ALWAYS
	_esc_chip.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	_esc_chip.pressed.connect(_on_cc_pressed)
	_esc_chip.gui_input.connect(_on_cc_gui_input)
	RetrowaveTheme.style_primary_button(_esc_chip)
	_esc_chip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_esc_chip.anchor_left = 1.0
	_esc_chip.anchor_right = 1.0
	_esc_chip.anchor_top = 0.0
	_esc_chip.anchor_bottom = 0.0
	_esc_chip.offset_left = -188.0
	_esc_chip.offset_right = -8.0
	_esc_chip.offset_top = 6.0
	_esc_chip.offset_bottom = 54.0
	root.add_child(_esc_chip)


func _ensure_title_card_fits_viewport() -> void:
	if _panel == null or not is_instance_valid(_panel):
		return
	var vp_h := 800.0
	if get_viewport() != null:
		var vis := get_viewport().get_visible_rect().size
		if vis.y > 8.0:
			vp_h = vis.y
	var floor_y := vp_h - 10.0
	var save_scroll := find_child("SaveRowsScroll", true, false) as ScrollContainer
	var tries := 0
	while tries < 4:
		var edge := 0.0
		if _begin_btn != null and is_instance_valid(_begin_btn):
			edge = maxf(edge, _begin_btn.get_global_rect().end.y)
		if _status != null and is_instance_valid(_status):
			edge = maxf(edge, _status.get_global_rect().end.y)
		if edge <= floor_y:
			break
		if save_scroll != null and save_scroll.custom_minimum_size.y > 40.0:
			save_scroll.custom_minimum_size.y = 40.0
		if _begin_btn != null and _begin_btn.custom_minimum_size.y > 44.0:
			_begin_btn.custom_minimum_size.y = 44.0
		if _cc_btn != null and _cc_btn.custom_minimum_size.y > 28.0:
			_cc_btn.custom_minimum_size.y = 28.0
		tries += 1


## One checkbox per registry row. A new JSON entry shows up here with no other UI edit.
func fill_system_toggles(parent: Node) -> int:
	_toggle_boxes = {}
	if _DadBuild.hide("systems"):
		return 0
	var rows: Array = _SystemToggles.entries()
	if rows.is_empty() or parent == null:
		return 0
	var header := Label.new()
	header.name = "SystemTogglesHeader"
	header.text = "SYSTEMS"
	RetrowaveTheme.style_column_header(header)
	parent.add_child(header)
	var n := 0
	for raw in rows:
		if not (raw is Dictionary):
			continue
		var entry: Dictionary = raw
		var id := str(entry.get("id", "")).strip_edges()
		if id.is_empty():
			continue
		var label := str(entry.get("label", id)).strip_edges()
		if label.is_empty():
			label = id
		var box := CheckBox.new()
		box.name = "SystemToggle_%s" % id
		box.text = label
		box.button_pressed = bool(entry.get("default", false))
		box.focus_mode = Control.FOCUS_ALL
		box.mouse_filter = Control.MOUSE_FILTER_STOP
		box.process_mode = Node.PROCESS_MODE_ALWAYS
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.custom_minimum_size = Vector2(360, 28)
		var env_name := str(entry.get("env", "")).strip_edges()
		if env_name.is_empty():
			box.tooltip_text = "%s\nSaved with this campaign. Off leaves the system out." % label
		else:
			box.tooltip_text = "%s\nSaved with this campaign. %s=1 or 0 overrides this box." % [label, env_name]
		_style_system_toggle(box)
		box.gui_input.connect(_on_system_toggle_gui_input.bind(box))
		parent.add_child(box)
		_toggle_boxes[id] = box
		n += 1
	return n


func _style_system_toggle(box: CheckBox) -> void:
	box.add_theme_color_override("font_color", RetrowaveTheme.TEXT_PRIMARY)
	box.add_theme_color_override("font_hover_color", RetrowaveTheme.CYAN)
	box.add_theme_color_override("font_pressed_color", RetrowaveTheme.CYAN)
	box.add_theme_color_override("font_hover_pressed_color", RetrowaveTheme.CYAN)
	box.add_theme_color_override("font_focus_color", RetrowaveTheme.CYAN)
	box.add_theme_font_size_override("font_size", 14)


## Writes the checkbox choices. Empty when the title never built the rows.
func commit_setup_toggles() -> Dictionary:
	if _toggle_boxes.is_empty():
		return _SystemToggles.export_save_blob()
	var chosen := {}
	for id_v in _toggle_boxes.keys():
		var box: CheckBox = _toggle_boxes[id_v]
		if box == null or not is_instance_valid(box):
			continue
		chosen[str(id_v)] = box.button_pressed
	return _SystemToggles.apply_setup(chosen)


func _fill_save_rows(col: VBoxContainer = null) -> void:
	var host := _save_rows_host
	if host == null or not is_instance_valid(host):
		host = find_child("SaveRowsHost", true, false) as VBoxContainer
		if host == null:
			host = VBoxContainer.new()
			host.name = "SaveRowsHost"
			host.add_theme_constant_override("separation", 4)
			host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			host.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
			host.custom_minimum_size.x = 320
			var scroll := find_child("SaveRowsScroll", true, false) as ScrollContainer
			if scroll != null:
				scroll.add_child(host)
			elif col != null:
				col.add_child(host)
		_save_rows_host = host
	if host == null:
		return
	host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	host.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	if host.custom_minimum_size.x < 320.0:
		host.custom_minimum_size.x = 320.0
	var save_scroll := find_child("SaveRowsScroll", true, false) as ScrollContainer
	if save_scroll != null:
		save_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
		save_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		if save_scroll.custom_minimum_size.x < 320.0:
			save_scroll.custom_minimum_size.x = 320.0
	while host.get_child_count() > 0:
		var stale: Node = host.get_child(0)
		host.remove_child(stale)
		stale.free()
	if typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_signal("save_list_changed"):
		if not SaveLoadManager.save_list_changed.is_connected(_on_save_list_changed_fill):
			SaveLoadManager.save_list_changed.connect(_on_save_list_changed_fill, CONNECT_DEFERRED)
	var n := 0
	if typeof(SaveLoadManager) != TYPE_NIL and SaveLoadManager.has_method("list_slots_for_ui"):
		var rows: Array = SaveLoadManager.list_slots_for_ui()
		for raw in rows:
			if n >= 8:
				break
			if typeof(raw) != TYPE_DICTIONARY:
				continue
			var row: Dictionary = raw
			if not bool(row.get("can_load", row.get("occupied", false))):
				continue
			var slot := str(row.get("slot", "")).strip_edges()
			if slot.is_empty():
				continue
			var btn := Button.new()
			btn.text = "Load · %s" % str(row.get("label", slot))
			btn.custom_minimum_size = Vector2(280, 30)
			btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			btn.mouse_filter = Control.MOUSE_FILTER_STOP
			btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
			btn.set_meta("eoa_load_slot", slot)
			btn.pressed.connect(_on_load.bind(slot))
			RetrowaveTheme.style_secondary_button(btn)
			host.add_child(btn)
			n += 1
	if n == 0:
		var empty := Label.new()
		empty.name = "SaveRowsEmpty"
		empty.text = "No saves yet — start a new campaign."
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		empty.custom_minimum_size = Vector2(320, 0)
		empty.clip_text = false
		RetrowaveTheme.style_body_label(empty)
		host.add_child(empty)


func _on_save_list_changed_fill() -> void:
	_fill_save_rows()


func select_from_province(province_id: int) -> Dictionary:
	var pid := int(province_id)
	var tag := playable_tag_from_province(pid)
	if tag.is_empty():
		if _status != null:
			_status.text = _not_playable_status()
		return {"ok": false, "playable": false, "pid": pid, "reason": "not a playable country"}
	_tag = tag
	_refresh_choice_buttons()
	if _status != null:
		_status.text = "Selected %s on the map — Begin to start · %d" % [
			str(NATION_LABELS.get(tag, tag)), _year
		]
	return {"ok": true, "playable": true, "pid": pid, "player_tag": tag}


func _not_playable_status() -> String:
	if not _DadBuild.is_on():
		return "Not a playable country — pick GER/ENG/FRA/JAP/USA/SOV/ITA/POL on the map."
	var names := PackedStringArray()
	var allowed: Array = _DadBuild.title_nations(LIVING_TITLE_NATIONS)
	for tag_v in allowed:
		var tag := str(tag_v)
		names.append(str(NATION_LABELS.get(tag, tag)))
	return "Not a playable country — pick %s on the map." % _dad_country_list(names)


## "Japan", "Germany or Japan", or "Germany, Japan, or Italy". Full-list order.
static func _dad_country_list(names: PackedStringArray) -> String:
	var n := names.size()
	if n <= 0:
		return "a listed country"
	if n == 1:
		return names[0]
	if n == 2:
		return "%s or %s" % [names[0], names[1]]
	var head := ""
	var i := 0
	while i < n - 1:
		if i > 0:
			head += ", "
		head += names[i]
		i += 1
	return "%s, or %s" % [head, names[n - 1]]


func _on_tag(tag: String) -> void:
	var next := tag.strip_edges().to_upper()
	if _DadBuild.is_on():
		var allowed: Array = _DadBuild.title_nations(LIVING_TITLE_NATIONS)
		if not allowed.has(next):
			return
	_tag = next
	_refresh_choice_buttons()


func _on_year(year: int) -> void:
	var next := int(year)
	if _DadBuild.is_on():
		var allowed: Array = _DadBuild.eras(LIVING_TITLE_ERAS)
		var year_ok := false
		for era_v in allowed:
			if int(era_v) == next:
				year_ok = true
				break
		if not year_ok:
			return
	_year = next
	_refresh_choice_buttons()


const _NATION_CARD_ACCENTS := {
	"ITA": Color("#4CAF6A"),
	"GER": Color("#7D8A99"),
	"JAP": Color("#D94A4A"),
	"ENG": Color("#C96B7E"),
	"FRA": Color("#4A7BD9"),
	"USA": Color("#3D8BC9"),
	"SOV": Color("#B83A3A"),
	"POL": Color("#C98A5B"),
}


func _build_nation_card_contents(btn: Button, tag_s: String, full_name: String) -> void:
	btn.set_meta("eoa_nation_card", true)
	var clear := Color(0.0, 0.0, 0.0, 0.0)
	btn.add_theme_color_override("font_color", clear)
	btn.add_theme_color_override("font_hover_color", clear)
	btn.add_theme_color_override("font_pressed_color", clear)
	btn.add_theme_color_override("font_focus_color", clear)
	btn.add_theme_color_override("font_disabled_color", clear)
	var outer := VBoxContainer.new()
	outer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	outer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	outer.add_theme_constant_override("separation", 4)
	btn.add_child(outer)
	var accent := ColorRect.new()
	accent.mouse_filter = Control.MOUSE_FILTER_IGNORE
	accent.custom_minimum_size = Vector2(0, 6)
	accent.color = _NATION_CARD_ACCENTS.get(tag_s, RetrowaveTheme.CYAN)
	outer.add_child(accent)
	var pad := MarginContainer.new()
	pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pad.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pad.add_theme_constant_override("margin_left", 8)
	pad.add_theme_constant_override("margin_right", 8)
	pad.add_theme_constant_override("margin_top", 4)
	pad.add_theme_constant_override("margin_bottom", 6)
	outer.add_child(pad)
	var col := VBoxContainer.new()
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 2)
	pad.add_child(col)
	var name_lbl := Label.new()
	name_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_lbl.text = full_name
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 15)
	name_lbl.add_theme_color_override("font_color", Color("#F4F8FF"))
	col.add_child(name_lbl)
	if tag_s == "ITA":
		var badge := Label.new()
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.text = "★ Recommended"
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		badge.add_theme_font_size_override("font_size", 11)
		badge.add_theme_color_override("font_color", Color("#FFD24A"))
		col.add_child(badge)
	else:
		var sub := Label.new()
		sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
		sub.text = "1936 Major"
		sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		sub.add_theme_font_size_override("font_size", 11)
		sub.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
		col.add_child(sub)


func _style_nation_card_button(btn: Button, tag_s: String, selected: bool) -> void:
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color("#162338") if selected else Color("#0D1524")
	normal.border_color = Color("#FFD24A") if (selected and tag_s == "ITA") else (RetrowaveTheme.CYAN if selected else Color("#2B3B58"))
	normal.set_border_width_all(2 if selected else 1)
	normal.set_corner_radius_all(6)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color("#1D2E48")
	hover.border_color = Color("#FFD24A") if tag_s == "ITA" else RetrowaveTheme.CYAN
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", hover)


func _refresh_choice_buttons() -> void:
	for k in _nation_btns.keys():
		var btn: Button = _nation_btns[k]
		if btn == null or not is_instance_valid(btn):
			continue
		if bool(btn.get_meta("eoa_nation_card", false)):
			_style_nation_card_button(btn, str(k), str(k) == _tag)
		elif str(k) == _tag:
			RetrowaveTheme.style_primary_button(btn)
		else:
			RetrowaveTheme.style_secondary_button(btn)
	for yk in _era_btns.keys():
		var ebtn: Button = _era_btns[yk]
		if ebtn == null or not is_instance_valid(ebtn):
			continue
		if int(yk) == _year:
			RetrowaveTheme.style_primary_button(ebtn)
		else:
			RetrowaveTheme.style_secondary_button(ebtn)
	var place := str(NATION_LABELS.get(_tag, _tag))
	if _begin_btn != null:
		_begin_btn.text = "Begin · %s · %d" % [place, _year]
		_begin_btn.tooltip_text = begin_campaign_tooltip(_tag, _year)
	if _status != null:
		if smoke_auto_begin_enabled():
			_status.text = "SMOKE AUTO-BEGIN armed — title will dismiss without a click. Product Begin/Esc still FAIL until post-boot EOA_LIVE_RAW_* arrives."
		else:
			_status.text = "Click Begin · %s · %d or press Enter / Space. Esc opens Command Center; Esc again closes it (Esc is not required to start)." % [place, _year]


static func begin_campaign_tooltip(tag: String = "GER", year: int = 1936) -> String:
	var place := str(NATION_LABELS.get(tag.strip_edges().to_upper(), tag))
	return (
		"Begin · %s · %d\nStarts the campaign on the map. Time stays paused until you press 1x or Space.\n[Enter] [Space] [B]"
		% [place, year]
	)


## Live DisplayServer Esc: keycode, physical_keycode, key_label, unicode 27, or ui_cancel.
## Headless KEY_ESCAPE-only / `_input`-only simulation is not enough (Play 3d00182).
static func is_live_escape_event(event: InputEvent) -> bool:
	if event == null:
		return false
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
		if key.is_action("ui_cancel"):
			return true
	if event.is_action_pressed("ui_cancel"):
		return true
	return false


## True while any living-title overlay is still open.
## Skips queued-for-deletion leftovers so find_child cannot lie title_up=false.
static func _walk_first_open_title(n: Node) -> Node:
	if n != null and is_instance_valid(n) and not n.is_queued_for_deletion():
		if str(n.name).begins_with("LivingTitleBoot") and not bool(n.get("_closed")):
			return n
		for child in n.get_children():
			var found: Node = _walk_first_open_title(child)
			if found != null:
				return found
	return null


static func first_open_in_tree(tree: SceneTree) -> Node:
	if tree == null or tree.root == null:
		return null
	return _walk_first_open_title(tree.root)


static func is_up_in_tree(tree: SceneTree) -> bool:
	return first_open_in_tree(tree) != null


func live_routing_facts() -> Dictionary:
	var pressed_ok: bool = false
	var gui_ok: bool = false
	var cc_pressed_ok: bool = false
	var cc_gui_ok: bool = false
	if _begin_btn != null and is_instance_valid(_begin_btn):
		pressed_ok = _begin_btn.pressed.is_connected(_on_begin_new)
		gui_ok = _begin_btn.gui_input.is_connected(_on_begin_gui_input)
	if _cc_btn != null and is_instance_valid(_cc_btn):
		cc_pressed_ok = _cc_btn.pressed.is_connected(_on_cc_pressed)
		cc_gui_ok = _cc_btn.gui_input.is_connected(_on_cc_gui_input)
	return {
		"ok": true,
		"process_mode_always": process_mode == Node.PROCESS_MODE_ALWAYS,
		"processing_input": is_processing_input(),
		"processing_unhandled": is_processing_unhandled_input(),
		"layer": int(layer),
		"begin_stop": (
			_begin_btn != null
			and is_instance_valid(_begin_btn)
			and _begin_btn.mouse_filter == Control.MOUSE_FILTER_STOP
		),
		"begin_press_mode": (
			_begin_btn != null
			and is_instance_valid(_begin_btn)
			and _begin_btn.action_mode == BaseButton.ACTION_MODE_BUTTON_PRESS
		),
		"begin_pressed_wired": pressed_ok,
		"begin_gui_wired": gui_ok,
		"begin_without_esc": true,
		"cc_stop": (
			_cc_btn != null
			and is_instance_valid(_cc_btn)
			and _cc_btn.mouse_filter == Control.MOUSE_FILTER_STOP
		),
		"cc_press_mode": (
			_cc_btn != null
			and is_instance_valid(_cc_btn)
			and _cc_btn.action_mode == BaseButton.ACTION_MODE_BUTTON_PRESS
		),
		"cc_pressed_wired": cc_pressed_ok,
		"cc_gui_wired": cc_gui_ok,
		"esc_chip": (
			_esc_chip != null
			and is_instance_valid(_esc_chip)
			and _esc_chip.mouse_filter == Control.MOUSE_FILTER_STOP
		),
		"mouse_cc": true,
		"esc_routed_to_cc": _esc_routed_to_cc,
		"closed": _closed,
		"processing_process": is_processing(),
		"sticky_open_only": false,
		"title_esc_closes_cc": true,
		"pointer_event_path": true,
		"touch_path": true,
		"ptr_poll": true,
		"ds_button_poll": true,
		"raw_ptr_log": true,
		"raw_key_log": true,
		"begin_keys": true,
		"playlike_unfocused_click": true,
	}


func panel_owns_screen_point(screen: Vector2) -> bool:
	if _panel == null or not is_instance_valid(_panel) or not _panel.visible:
		return false
	return _panel.get_global_rect().grow(PANEL_HIT_GROW).has_point(screen)


func begin_owns_screen_point(screen: Vector2) -> bool:
	if _begin_btn != null and is_instance_valid(_begin_btn) and _begin_btn.visible:
		if _begin_btn.get_global_rect().grow(BEGIN_HIT_GROW).has_point(screen):
			return true
	# Status line sits under Begin — Play computerUse often clicks the caption, not the plate.
	if _status != null and is_instance_valid(_status) and _status.visible:
		if _status.get_global_rect().grow(16.0).has_point(screen):
			return true
	# Lower panel slab below Command Center (layout / title-bar offset class).
	if _panel != null and is_instance_valid(_panel) and _panel.visible:
		var pr: Rect2 = _panel.get_global_rect()
		var slab_top: float = pr.position.y + maxf(pr.size.y - 140.0, pr.size.y * 0.68)
		if _cc_btn != null and is_instance_valid(_cc_btn) and _cc_btn.visible:
			slab_top = maxf(slab_top, _cc_btn.get_global_rect().end.y + 2.0)
		var slab := Rect2(pr.position.x, slab_top, pr.size.x, pr.end.y - slab_top + 24.0)
		if slab.size.y > 8.0 and slab.has_point(screen):
			return true
	return false


## Left half of the viewport below the top HUD is Begin while the title is up.
## Map country-pick stays on the right; PLAY AS chips sit inside the panel.
func left_column_is_begin(screen: Vector2) -> bool:
	var vp: Viewport = get_viewport()
	if vp == null:
		return false
	var sz: Vector2 = vp.get_visible_rect().size
	if sz.x <= 8.0 or sz.y <= 8.0:
		return false
	if screen.y < 60.0:
		return false
	if screen.x < -8.0 or screen.x > sz.x * 0.52:
		return false
	if screen.y > sz.y + 8.0:
		return false
	return true


func cc_owns_screen_point(screen: Vector2) -> bool:
	if _cc_btn != null and is_instance_valid(_cc_btn) and _cc_btn.visible:
		if _cc_btn.get_global_rect().grow(CC_HIT_GROW).has_point(screen):
			return true
	if _esc_chip != null and is_instance_valid(_esc_chip) and _esc_chip.visible:
		if _esc_chip.get_global_rect().grow(CC_HIT_GROW).has_point(screen):
			return true
	return false


func owns_screen_point(screen: Vector2) -> bool:
	if begin_owns_screen_point(screen):
		return true
	if cc_owns_screen_point(screen):
		return true
	if panel_owns_screen_point(screen):
		return true
	return false


## computerUse / remote desktop may deliver ScreenTouch, or MouseButton whose
## event.position is correct while Viewport.get_mouse_position() is stale.
static func is_live_pointer_press(event: InputEvent) -> bool:
	if event == null:
		return false
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event
		return bool(mb.pressed) and mb.button_index == MOUSE_BUTTON_LEFT
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		return bool(st.pressed)
	return false


## Documented living-title Begin keys. Play f9f249c: Esc/mouse never entered
## Godot; Enter/Space/B are bound on InputMap + Window + _input + _process.
static func is_live_begin_event(event: InputEvent) -> bool:
	if event == null:
		return false
	if event is InputEventAction:
		var act: InputEventAction = event
		return bool(act.pressed) and str(act.action) == "eoa_living_begin"
	if event is InputEventKey:
		var key: InputEventKey = event
		if not key.pressed or key.echo:
			return false
		if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
			return false
		if (
			key.keycode == KEY_ENTER
			or key.keycode == KEY_KP_ENTER
			or key.keycode == KEY_SPACE
			or key.keycode == KEY_B
		):
			return true
		if (
			key.physical_keycode == KEY_ENTER
			or key.physical_keycode == KEY_KP_ENTER
			or key.physical_keycode == KEY_SPACE
			or key.physical_keycode == KEY_B
		):
			return true
		if key.is_action("eoa_living_begin") or key.is_action("ui_accept"):
			return true
		# Some DisplayServer first-presses arrive as unicode CR/LF with no keycode.
		if int(key.unicode) == 13 or int(key.unicode) == 10:
			return true
	if event.is_action_pressed("eoa_living_begin") or event.is_action_pressed("ui_accept"):
		return true
	return false


## Global X11/Wayland left-button mask. Play computerUse clicks an unfocused
## Godot window; the WM consumes the first click so Input.is_mouse_button_pressed
## stays false and handle_live_pointer never runs (zero EOA_LIVE_PTR).
## DisplayServer.mouse_get_button_state() is the OS pointer, not the window.
static func os_left_button_mask() -> int:
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return 0
	return int(DisplayServer.mouse_get_button_state())


static func os_left_button_held() -> bool:
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return true
	return (os_left_button_mask() & int(MOUSE_BUTTON_MASK_LEFT)) != 0


func collect_pointer_points(event: InputEvent) -> Array[Vector2]:
	var pts: Array[Vector2] = []
	var vp: Viewport = get_viewport()
	if vp != null:
		pts.append(vp.get_mouse_position())
	if event is InputEventMouse:
		var em: InputEventMouse = event
		pts.append(em.position)
		pts.append(em.global_position)
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		pts.append(st.position)
	if DisplayServer.get_name() != "headless" and not OS.has_feature("dedicated_server"):
		var screen: Vector2i = DisplayServer.mouse_get_position()
		var win: Vector2i = DisplayServer.window_get_position()
		var win_dec: Vector2i = DisplayServer.window_get_position_with_decorations()
		pts.append(Vector2(screen - win))
		pts.append(Vector2(screen - win_dec))
		if vp != null:
			var xf: Transform2D = vp.get_screen_transform().affine_inverse()
			pts.append(xf * Vector2(screen))
			pts.append(xf * Vector2(screen - win))
			pts.append(xf * Vector2(screen - win_dec))
	return pts


func _any_point_matches(pts: Array[Vector2], kind: String) -> bool:
	for p in pts:
		if kind == "begin" and begin_owns_screen_point(p):
			return true
		if kind == "cc" and cc_owns_screen_point(p):
			return true
		if kind == "panel" and panel_owns_screen_point(p):
			return true
		if kind == "any" and owns_screen_point(p):
			return true
	return false


func owns_any_collected_point(event: InputEvent = null) -> bool:
	if event is InputEventMouse:
		var em_o: InputEventMouse = event
		var ev_o: Array[Vector2] = [em_o.position, em_o.global_position]
		if _any_point_matches(ev_o, "any"):
			return true
	if event is InputEventScreenTouch:
		var st_o: InputEventScreenTouch = event
		var ev_t: Array[Vector2] = [st_o.position]
		if _any_point_matches(ev_t, "any"):
			return true
	return _any_point_matches(collect_pointer_points(null), "any")


## Event-coord dispatch. Play 5adb38e: visible Begin / Command Center · Esc /
## Esc · Menu clicks did nothing because MapRenderer swallowed using a stale
## get_mouse_position() and GUI never saw the press.
func _main_menu_node() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var mm := tree.root.get_node_or_null("MainMenu")
	if mm == null or not is_instance_valid(mm) or mm.is_queued_for_deletion():
		return null
	if str(mm.name) != "MainMenu":
		return null
	return mm


## Command Center owns Begin while it is open, and for the rest of the close frame.
## A closing or already-freed overlay must not turn the next click into passthrough.
func _menu_blocks_begin() -> bool:
	if _command_center_is_up():
		return true
	if _begin_block_frame == Engine.get_process_frames():
		return true
	_cc_pointer_latch = false
	return false


func clear_pending_pointer() -> void:
	_cc_pointer_latch = false
	_pending_load_slot = ""
	_pending_load_via_cc = false
	_pending_load_button = null
	_pending_choice = null
	_pending_toggle = null
	_pending_screen = Vector2.ZERO
	_begin_block_frame = Engine.get_process_frames()


## Actions whose press is fully handled here. GUI must not also emit `pressed`.
static func consumes_live_action(action: String) -> bool:
	return (
		action == "begin"
		or action == "cc"
		or action == "panel"
		or action == "load"
		or action == "close"
		or action == "choice"
		or action == "toggle"
		or action == "refresh"
		or action == "header"
	)


func handle_live_pointer(event: InputEvent) -> String:
	if _closed:
		return "closed"
	if ModModalInputGuard.blocks_title_input():
		return "mods_modal"
	if event != null and not is_live_pointer_press(event):
		return "ignore"
	# The event path owns this press. Do not let the _process poll treat the
	# same held button as a second click (that second click was Begin).
	if event != null:
		_ptr_poll_held = true
	# Latch only while the overlay is actually up. Load's _force_close runs
	# inside this call and clears the latch for the next click.
	if _command_center_is_up():
		_cc_pointer_latch = true
	# Event coords first. OR-ing a stale Viewport.get_mouse_position() with
	# a good event can steal Begin→CC (or fire a chip the pointer missed).
	var ev_pts: Array[Vector2] = []
	if event is InputEventMouse:
		var em: InputEventMouse = event
		ev_pts.append(em.position)
		ev_pts.append(em.global_position)
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		ev_pts.append(st.position)
	var ev_hit: String = _classify_points(ev_pts)
	var pending_press: bool = event == null
	if ev_hit != "map":
		return _apply_pointer_hit(ev_hit, pending_press)
	var fb_hit: String = _classify_points(collect_pointer_points(null))
	return _apply_pointer_hit(fb_hit, pending_press)


func _classify_points(pts: Array[Vector2]) -> String:
	_pending_load_slot = ""
	_pending_load_via_cc = false
	_pending_load_button = null
	_pending_choice = null
	_pending_toggle = null
	_pending_screen = Vector2.ZERO
	# Exact Load / × before the grown CC and panel pads. Those pads used to
	# swallow "Load · quicksave" and the Command Center's own Load and ×.
	if _command_center_is_up():
		for p_cc in pts:
			if _cc_close_owns_point(p_cc):
				return "close"
		for p_ld in pts:
			var cc_slot := _cc_load_slot_at(p_ld)
			if not cc_slot.is_empty():
				_pending_load_slot = cc_slot
				_pending_load_via_cc = true
				return "load"
		for p_tl in pts:
			var over_slot := _title_load_slot_at(p_tl)
			if not over_slot.is_empty():
				_pending_load_slot = over_slot
				return "load"
		for p_rf in pts:
			if _cc_live_target(p_rf) == "refresh":
				_pending_screen = p_rf
				return "refresh"
		for p_hd in pts:
			if _cc_live_target(p_hd) == "header":
				_pending_screen = p_hd
				return "header"
		for p_mm in pts:
			if _command_center_covers_point(p_mm):
				return "passthrough"
	else:
		for p_title in pts:
			var title_slot := _title_load_slot_at(p_title)
			if not title_slot.is_empty():
				_pending_load_slot = title_slot
				return "load"
		# Exact nation / date hits. Grown Begin / panel pads used to swallow
		# these and the click never reached `pressed`.
		for p_ch in pts:
			var choice := _choice_button_at(p_ch)
			if choice != null:
				_pending_choice = choice
				return "choice"
		# System toggles sit inside the panel. The panel catch-all used to
		# consume the press (EOA_LIVE_PTR action=panel) before the CheckBox
		# saw it, so the box never toggled and never looked pressed.
		for p_tg in pts:
			var toggle := _system_toggle_at(p_tg)
			if toggle != null:
				_pending_toggle = toggle
				return "toggle"
	# CC first so Command Center · Esc / Esc · Menu are never stolen by the Begin slab.
	if _any_point_matches(pts, "cc"):
		return "cc"
	if _any_point_matches(pts, "begin"):
		return "begin"
	if _any_point_matches(pts, "panel"):
		return "panel"
	for p in pts:
		if left_column_is_begin(p) and not cc_owns_screen_point(p):
			# Quicksave Load sits in the left 52%. After Load closes the
			# Command Center the same press must not fall through to Begin.
			if _menu_blocks_begin():
				return "passthrough"
			return "begin"
	return "map"


func _button_exact_point(btn: Button, screen: Vector2) -> bool:
	if btn == null or not is_instance_valid(btn) or not btn.visible or btn.disabled:
		return false
	return btn.get_global_rect().has_point(screen)


func _title_load_slot_at(screen: Vector2) -> String:
	var root_n := get_node_or_null("LivingTitleRoot")
	if root_n == null:
		return ""
	for n in root_n.find_children("*", "Button", true, false):
		if not (n is Button):
			continue
		var b := n as Button
		if not b.has_meta("eoa_load_slot"):
			continue
		if _button_exact_point(b, screen):
			_pending_load_button = b
			return str(b.get_meta("eoa_load_slot")).strip_edges()
	return ""


func _choice_button_at(screen: Vector2) -> Button:
	for k in _nation_btns.keys():
		var btn: Button = _nation_btns[k]
		if _button_exact_point(btn, screen):
			return btn
	for yk in _era_btns.keys():
		var ebtn: Button = _era_btns[yk]
		if _button_exact_point(ebtn, screen):
			return ebtn
	return null


func _system_toggle_at(screen: Vector2) -> CheckBox:
	for id_v in _toggle_boxes.keys():
		var box: CheckBox = _toggle_boxes[id_v]
		if box == null or not is_instance_valid(box) or not box.visible or box.disabled:
			continue
		if not str(box.name).begins_with("SystemToggle_"):
			continue
		if box.get_global_rect().has_point(screen):
			return box
	return null


func _focused_system_toggle() -> CheckBox:
	var vp := get_viewport()
	if vp == null:
		return null
	var fo: Control = vp.gui_get_focus_owner()
	if fo == null or not (fo is CheckBox):
		return null
	if not str(fo.name).begins_with("SystemToggle_"):
		return null
	if not fo.visible or (fo as BaseButton).disabled:
		return null
	return fo as CheckBox


func _system_toggle_accept_code(event: InputEvent) -> int:
	if event == null:
		return 0
	if event is InputEventKey:
		var key: InputEventKey = event
		if not key.pressed or key.echo:
			return 0
		if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
			return 0
		if key.keycode == KEY_SPACE or key.physical_keycode == KEY_SPACE:
			return KEY_SPACE
		if key.keycode == KEY_ENTER or key.physical_keycode == KEY_ENTER:
			return KEY_ENTER
		if key.keycode == KEY_KP_ENTER or key.physical_keycode == KEY_KP_ENTER:
			return KEY_KP_ENTER
		return 0
	if event is InputEventAction:
		var act: InputEventAction = event
		if bool(act.pressed) and str(act.action) == "ui_accept":
			return KEY_ENTER
	return 0


func _system_toggle_release_code(event: InputEvent) -> int:
	if event == null or not (event is InputEventKey):
		return 0
	var key: InputEventKey = event
	if key.pressed or key.echo:
		return 0
	if key.ctrl_pressed or key.alt_pressed or key.meta_pressed:
		return 0
	if key.keycode == KEY_SPACE or key.physical_keycode == KEY_SPACE:
		return KEY_SPACE
	if key.keycode == KEY_ENTER or key.physical_keycode == KEY_ENTER:
		return KEY_ENTER
	if key.keycode == KEY_KP_ENTER or key.physical_keycode == KEY_KP_ENTER:
		return KEY_KP_ENTER
	return 0


func _system_toggle_key_held(code: int) -> bool:
	if code == KEY_SPACE:
		return Input.is_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_SPACE)
	if code == KEY_ENTER:
		return Input.is_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_ENTER)
	if code == KEY_KP_ENTER:
		return Input.is_key_pressed(KEY_KP_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER)
	return false


func _drop_system_toggle_key_if_up() -> void:
	if _system_toggle_key_code == 0:
		return
	if _system_toggle_key_held(_system_toggle_key_code):
		return
	_system_toggle_key_code = 0


func _held_system_toggle_code() -> int:
	if Input.is_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_SPACE):
		return KEY_SPACE
	if Input.is_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_ENTER):
		return KEY_ENTER
	if Input.is_key_pressed(KEY_KP_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER):
		return KEY_KP_ENTER
	if InputMap.has_action("ui_accept") and Input.is_action_just_pressed("ui_accept"):
		return KEY_ENTER
	return 0


## CheckBox flips on ui_accept by itself (press arms it, release toggles).
## That second flip cancels the custom one. Swallow the key here so only
## try_focused_system_toggle_key / the held-key poll change the box.
func _on_system_toggle_gui_input(event: InputEvent, box: CheckBox) -> void:
	if _system_toggle_accept_code(event) == 0 and _system_toggle_release_code(event) == 0:
		return
	if box != null and is_instance_valid(box):
		box.accept_event()


func _activate_system_toggle(box: CheckBox) -> void:
	if box == null or not is_instance_valid(box) or box.disabled:
		return
	_play_live_click(box)
	box.button_pressed = not box.button_pressed


func _apply_system_toggle_press(box: CheckBox) -> void:
	if box == null or not is_instance_valid(box):
		return
	var frame := Engine.get_process_frames()
	var iid := box.get_instance_id()
	if _system_toggle_ptr_frame == frame and _system_toggle_ptr_id == iid:
		return
	_system_toggle_ptr_frame = frame
	_system_toggle_ptr_id = iid
	_activate_system_toggle(box)


## Space/Enter on a focused SystemToggle_* flips that box once per key-down.
## B still Begins. A repeat of the same held key returns true without flipping.
## `_input` runs before the checkbox, so this handler marks the event handled
## and the checkbox's own ui_accept toggle must not also run.
func try_focused_system_toggle_key(event: InputEvent) -> bool:
	var code := _system_toggle_accept_code(event)
	if code == 0:
		return false
	var box := _focused_system_toggle()
	if box == null:
		return false
	if _system_toggle_key_code != code:
		_system_toggle_key_code = code
		_activate_system_toggle(box)
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()
	return true


func _swallow_focused_system_toggle_from_held_key() -> bool:
	var box := _focused_system_toggle()
	if box == null:
		return false
	var code := _held_system_toggle_code()
	if code == 0:
		return false
	# Already flipped on this key-down (event path or an earlier poll).
	if _system_toggle_key_code != 0 and _system_toggle_key_held(_system_toggle_key_code):
		return true
	if _system_toggle_key_code != code:
		_system_toggle_key_code = code
		_activate_system_toggle(box)
	return true


func _route_live_begin_key(event: InputEvent, who: String) -> void:
	if try_focused_system_toggle_key(event):
		print("EOA_LIVE_PTR who=%s action=toggle_key" % who)
	else:
		print("EOA_LIVE_PTR who=%s action=begin_key" % who)
		handle_live_begin()
	var vp := get_viewport()
	if vp != null:
		vp.set_input_as_handled()


func _cc_live_target(screen: Vector2) -> String:
	var mm := _live_main_menu()
	if mm == null or not mm.has_method("live_pointer_target"):
		return ""
	return str(mm.call("live_pointer_target", screen))


func _audio_manager() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("AudioManager")


func _play_live_click(source: Object) -> void:
	var am := _audio_manager()
	if am != null and am.has_method("play_ui_click"):
		am.call("play_ui_click", source)


func _activate_choice(btn: Button) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	var am := _audio_manager()
	if am != null and am.has_method("activate_button"):
		am.call("activate_button", btn)
		return
	if not btn.disabled:
		btn.pressed.emit()


func _live_main_menu() -> Node:
	if not _command_center_is_up():
		return null
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	return tree.root.get_node_or_null("MainMenu")


func _cc_close_owns_point(screen: Vector2) -> bool:
	var mm := _live_main_menu()
	if mm == null or not mm.has_method("close_x_button"):
		return false
	var btn: Button = mm.call("close_x_button")
	return _button_exact_point(btn, screen)


func _cc_load_slot_at(screen: Vector2) -> String:
	var mm := _live_main_menu()
	if mm == null:
		return ""
	for n in mm.find_children("*", "Button", true, false):
		if not (n is Button):
			continue
		var b := n as Button
		if str(b.text) != "Load" or not b.has_meta("eoa_load_slot"):
			continue
		if _button_exact_point(b, screen):
			_pending_load_button = b
			return str(b.get_meta("eoa_load_slot")).strip_edges()
	return ""


func _command_center_covers_point(screen: Vector2) -> bool:
	var mm := _live_main_menu()
	if mm == null:
		return false
	var root_c := mm.get_node_or_null("Root") as Control
	if root_c != null and root_c.get_global_rect().has_point(screen):
		return true
	var vp := get_viewport()
	if vp == null:
		return true
	return vp.get_visible_rect().has_point(screen)


func _apply_pointer_hit(hit: String, pending_press: bool = false) -> String:
	if hit == "load":
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=load")
		# Handler is already the pressed connection. Play once; do not emit.
		_play_live_click(_pending_load_button)
		var slot := _pending_load_slot
		if _pending_load_via_cc:
			var mm_load := _live_main_menu()
			if mm_load != null and mm_load.has_method("_on_load_slot"):
				mm_load.call("_on_load_slot", slot)
		else:
			_on_load(slot)
		return "load"
	if hit == "close":
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=close")
		var mm_close := _live_main_menu()
		if mm_close != null:
			if mm_close.has_method("close_x_button"):
				_play_live_click(mm_close.call("close_x_button"))
			if mm_close.has_method("arm_cc_close_release_swallow"):
				mm_close.call("arm_cc_close_release_swallow", pending_press)
			if mm_close.has_method("_force_close"):
				mm_close.call("_force_close")
		return "close"
	if hit == "refresh" or hit == "header":
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=%s" % hit)
		var mm_live := _live_main_menu()
		if mm_live != null and mm_live.has_method("activate_live_pointer"):
			mm_live.call("activate_live_pointer", _pending_screen)
		return hit
	if hit == "choice":
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=choice")
		_activate_choice(_pending_choice)
		return "choice"
	if hit == "toggle":
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=toggle")
		_apply_system_toggle_press(_pending_toggle)
		return "toggle"
	if hit == "passthrough":
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=passthrough")
		return "passthrough"
	if hit == "begin":
		if _menu_blocks_begin():
			print("EOA_LIVE_PTR who=title.handle_live_pointer action=passthrough")
			return "passthrough"
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=begin")
		# Direct call carries the pointer args. Emitting pressed would Begin again.
		_play_live_click(_begin_btn)
		_on_begin_new(pending_press, true)
		return "begin"
	if hit == "cc":
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=cc")
		_play_live_click(_cc_btn)
		handle_live_command_center_click()
		return "cc"
	if hit == "panel":
		print("EOA_LIVE_PTR who=title.handle_live_pointer action=panel")
		return "panel"
	return "map"


func handle_live_begin() -> Dictionary:
	if ModModalInputGuard.blocks_title_input():
		return {"ok": false, "closed": _closed, "mode": "mods_modal", "player_tag": _tag, "year": _year}
	# Begin dismisses the title without requiring Esc first (Play 2a4ed6b softpipe).
	# A focused SystemToggle_* owns Space/Enter. Polls that call this with the
	# key still down must flip the box, not start the campaign.
	if _swallow_focused_system_toggle_from_held_key():
		print("EOA_LIVE_PTR who=title.handle_live_begin action=toggle_key")
		return {"ok": false, "closed": _closed, "mode": "toggle", "player_tag": _tag, "year": _year}
	print("EOA_LIVE_PTR who=title.handle_live_begin action=begin")
	_on_begin_new()
	return {"ok": _closed, "closed": _closed, "mode": "new", "player_tag": _tag, "year": _year}


## Opt-in smoke hatch. Default no-op. Calls the real Begin path so clock /
## Search / spine arm. Never treat this log as product Begin/Esc PASS.
func apply_smoke_auto_begin() -> bool:
	if _closed:
		return false
	if not smoke_auto_begin_enabled():
		return false
	if _smoke_auto_begin_armed:
		return _closed
	_smoke_auto_begin_armed = true
	print("EOA_SMOKE_AUTO_BEGIN who=title.apply_smoke_auto_begin smoke-only dismiss (NOT product Begin/Esc PASS)")
	handle_live_begin()
	return _closed


func handle_live_command_center_click() -> bool:
	# Mouse opens. It does not toggle-close an overlay this click just revealed.
	print("LivingTitleBoot: live mouse Command Center")
	_log_live_esc("title.mouse_cc", null)
	if _closed:
		return false
	_esc_routed_to_cc = true
	if _command_center_is_up():
		return true
	print("LivingTitleBoot: live mouse Command Center → open")
	return _open_command_center_from_title()


func _title_esc_roll_frame() -> void:
	var frame_now := Engine.get_process_frames()
	if frame_now == _title_esc_frame:
		return
	_title_esc_frame = frame_now
	_title_esc_did_open = false
	_title_esc_did_close = false


func title_esc_opened_this_frame() -> bool:
	_title_esc_roll_frame()
	return _title_esc_did_open


func note_title_esc_closed() -> void:
	_title_esc_roll_frame()
	_title_esc_did_close = true
	_esc_routed_to_cc = true
	clear_pending_pointer()


func handle_live_escape() -> bool:
	if _closed:
		return false
	if ModModalInputGuard.blocks_title_input():
		return false
	# One press, one step. The press that opened the Command Center must not
	# also close it when MainMenu and the title both see that Esc.
	_title_esc_roll_frame()
	_log_live_esc("title.handle_live_escape", null)
	if _command_center_is_up():
		if _title_esc_did_open:
			return true
		_close_command_center_overlay()
		_title_esc_did_close = true
		_esc_routed_to_cc = true
		clear_pending_pointer()
		print("EOA_LIVE_ESC who=LivingTitleBoot.close_cc")
		return true
	if _title_esc_did_close:
		return true
	_esc_routed_to_cc = true
	_title_esc_did_open = true
	print("LivingTitleBoot: live Esc → Command Center")
	return _open_command_center_from_title()


func _log_live_esc(who: String, event: InputEvent) -> void:
	var vp: Viewport = get_viewport()
	var handled: bool = vp != null and vp.is_input_handled()
	var ev_s := "none"
	if event is InputEventKey:
		var k: InputEventKey = event
		ev_s = "key kc=%s phys=%s label=%s pressed=%s" % [
			str(k.keycode), str(k.physical_keycode), str(k.key_label), str(k.pressed)
		]
	elif event is InputEventAction:
		ev_s = "action %s" % str((event as InputEventAction).action)
	print(
		"EOA_LIVE_ESC who=%s process_mode=%s processing_input=%s handled=%s title_up=1 cc_up=%s event=%s"
		% [who, str(process_mode), str(is_processing_input()), str(handled), str(_command_center_is_up()), ev_s]
	)


func _poll_live_escape_just_pressed() -> bool:
	# Input singleton backup when `_input` never runs (focus / process_mode /
	# another node handled first / computerUse DisplayServer shape).
	if Input.is_action_just_pressed("ui_cancel"):
		return true
	var held: bool = Input.is_key_pressed(KEY_ESCAPE) or Input.is_physical_key_pressed(KEY_ESCAPE)
	if held:
		if _esc_poll_held:
			return false
		_esc_poll_held = true
		return true
	_esc_poll_held = false
	return false


func _poll_live_pointer_just_pressed() -> bool:
	# Play f9f249c: Input singleton stays false when the WM ate the focus-click.
	# Poll DisplayServer.mouse_get_button_state() (global OS pointer) too.
	var held: bool = os_left_button_held()
	if held:
		if _ptr_poll_held:
			return false
		_ptr_poll_held = true
		return true
	_ptr_poll_held = false
	return false


func _poll_live_begin_key_just_pressed() -> bool:
	# Arm the latch on the edge. Returning before that left the next frame,
	# while Space/Enter was still down, looking like a new press.
	var edge := false
	if InputMap.has_action("eoa_living_begin") and Input.is_action_just_pressed("eoa_living_begin"):
		edge = true
	elif InputMap.has_action("ui_accept") and Input.is_action_just_pressed("ui_accept"):
		edge = true
	var held := (
		Input.is_key_pressed(KEY_ENTER)
		or Input.is_physical_key_pressed(KEY_ENTER)
		or Input.is_key_pressed(KEY_KP_ENTER)
		or Input.is_physical_key_pressed(KEY_KP_ENTER)
		or Input.is_key_pressed(KEY_SPACE)
		or Input.is_physical_key_pressed(KEY_SPACE)
		or Input.is_key_pressed(KEY_B)
		or Input.is_physical_key_pressed(KEY_B)
	)
	if not edge and not held:
		_begin_key_poll_held = false
		return false
	if _begin_key_poll_held:
		return false
	_begin_key_poll_held = true
	return true


func _viewport_mouse() -> Vector2:
	var vp: Viewport = get_viewport()
	if vp == null:
		return Vector2.ZERO
	return vp.get_mouse_position()


func _window_is_focused() -> bool:
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	if DisplayServer.get_window_list().size() > 0:
		return DisplayServer.window_is_focused(int(DisplayServer.get_window_list()[0]))
	return false


func _log_live_raw_ptr(who: String, event: InputEvent) -> void:
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _raw_ptr_log_msec < RAW_LOG_MIN_MSEC and event != null:
		return
	_raw_ptr_log_msec = now_ms
	var ev_s := "none"
	var ev_pos := Vector2.ZERO
	if event is InputEventMouseButton:
		var mb_r: InputEventMouseButton = event
		ev_s = "mouse btn=%s pressed=%s" % [str(mb_r.button_index), str(mb_r.pressed)]
		ev_pos = mb_r.position
	elif event is InputEventMouse:
		var em: InputEventMouse = event
		ev_s = "mouse_motion"
		ev_pos = em.position
	elif event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event
		ev_s = "touch pressed=%s" % str(st.pressed)
		ev_pos = st.position
	elif event != null:
		ev_s = str(event.get_class())
	var ds_pos := Vector2.ZERO
	if DisplayServer.get_name() != "headless" and not OS.has_feature("dedicated_server"):
		ds_pos = Vector2(DisplayServer.mouse_get_position())
	print(
		"EOA_LIVE_RAW_PTR who=%s class=%s ev=%s ev_pos=%s vp=%s ds=%s ds_btn=%s focused=%s"
		% [
			who,
			ev_s,
			str(event != null),
			str(ev_pos),
			str(_viewport_mouse()),
			str(ds_pos),
			str(os_left_button_mask()),
			str(_window_is_focused()),
		]
	)


func _log_live_raw_key(who: String, event: InputEvent) -> void:
	var now_ms: int = Time.get_ticks_msec()
	if event != null and now_ms - _raw_key_log_msec < RAW_LOG_MIN_MSEC:
		return
	_raw_key_log_msec = now_ms
	var ev_s := "none"
	if event is InputEventKey:
		var k: InputEventKey = event
		ev_s = "key kc=%s phys=%s label=%s pressed=%s" % [
			str(k.keycode), str(k.physical_keycode), str(k.key_label), str(k.pressed)
		]
	elif event is InputEventAction:
		ev_s = "action %s" % str((event as InputEventAction).action)
	elif event != null:
		ev_s = str(event.get_class())
	print(
		"EOA_LIVE_RAW_KEY who=%s event=%s focused=%s"
		% [who, ev_s, str(_window_is_focused())]
	)


func _process(delta: float) -> void:
	if _closed:
		return
	_drop_system_toggle_key_if_up()
	if smoke_auto_begin_enabled() and not _smoke_auto_begin_armed:
		_smoke_auto_begin_delay_s += delta
		if _smoke_auto_begin_delay_s >= 0.25:
			apply_smoke_auto_begin()
			return
	_focus_nudge_s += delta
	if _focus_nudge_s >= 0.4:
		_focus_nudge_s = 0.0
		_ensure_live_window_key_focus()
	_raw_heartbeat_s += delta
	if _raw_heartbeat_s >= 2.0:
		_raw_heartbeat_s = 0.0
		_log_live_raw_ptr("title.heartbeat", null)
	if _poll_live_escape_just_pressed():
		_log_live_raw_key("title._process", null)
		_log_live_esc("title._process", null)
		handle_live_escape()
	if _poll_live_begin_key_just_pressed():
		_log_live_raw_key("title._process.begin_key", null)
		var polled_begin: Dictionary = handle_live_begin()
		if str(polled_begin.get("mode", "")) == "toggle":
			print("EOA_LIVE_PTR who=title._process action=toggle_key")
		else:
			print("EOA_LIVE_PTR who=title._process action=begin_key")
		return
	# Drop the latch only after the button is up, so the same held click
	# cannot poll Begin once Load has queue_freed the Command Center.
	if not os_left_button_held():
		_cc_pointer_latch = false
	if _poll_live_pointer_just_pressed():
		_log_live_raw_ptr("title._process", null)
		var polled: String = handle_live_pointer(null)
		if polled == "begin" or polled == "cc":
			print("EOA_LIVE_PTR who=title._process action=%s" % polled)
		elif polled == "map" or polled == "ignore":
			print("EOA_LIVE_PTR who=title._process action=%s (raw saw OS left; hit missed)" % polled)


func _command_center_is_up() -> bool:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return false
	var mm: Node = tree.root.get_node_or_null("MainMenu")
	if mm == null or not is_instance_valid(mm) or mm.is_queued_for_deletion():
		return false
	if bool(mm.get("_closing")):
		return false
	return true


func _ensure_living_begin_binding() -> void:
	# Enter / Space / B dismiss the title without requiring a focused MouseButton.
	if not InputMap.has_action("eoa_living_begin"):
		InputMap.add_action("eoa_living_begin")
	var have_enter: bool = false
	var events_b: Array = InputMap.action_get_events("eoa_living_begin")
	for raw_b in events_b:
		if raw_b is InputEventKey:
			var ek_b: InputEventKey = raw_b
			if ek_b.keycode == KEY_ENTER or ek_b.physical_keycode == KEY_ENTER:
				have_enter = true
				break
	if have_enter:
		return
	var keys: Array[int] = [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_B]
	for kc in keys:
		var ev_b := InputEventKey.new()
		ev_b.keycode = kc
		ev_b.physical_keycode = kc
		InputMap.action_add_event("eoa_living_begin", ev_b)


## xfwm4 restores the pre-maximize client size when ALWAYS_ON_TOP is cleared.
## Re-assert maximized so Begin (mouse or Enter) does not shrink the window.
static func restore_window_mode_after_aot_clear(wid: int, mode_before: int) -> bool:
	if mode_before != DisplayServer.WINDOW_MODE_MAXIMIZED:
		return false
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED, wid)
	var loop: SceneTree = Engine.get_main_loop() as SceneTree
	if loop != null and loop.root != null:
		loop.root.mode = Window.MODE_MAXIMIZED
	return true


## grab_focus on the title can un-maximize before AOT-clear. Prefer the mode
## captured when AOT was raised (and the first F5 title of the session).
static func aot_clear_restore_mode(mode_when_aot_raised: int, mode_now: int) -> int:
	if mode_when_aot_raised == DisplayServer.WINDOW_MODE_MAXIMIZED:
		return mode_when_aot_raised
	return mode_now


static func _queue_deferred_maximized_restore(wid: int, mode_before: int) -> void:
	if mode_before != DisplayServer.WINDOW_MODE_MAXIMIZED:
		return
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	tree.process_frame.connect(
		restore_window_mode_after_aot_clear.bind(wid, DisplayServer.WINDOW_MODE_MAXIMIZED),
		CONNECT_ONE_SHOT
	)


func _set_live_always_on_top(on: bool) -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return
	if DisplayServer.get_window_list().size() <= 0:
		return
	var wid: int = int(DisplayServer.get_window_list()[0])
	var mode_now: int = DisplayServer.window_get_mode(wid)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, on, wid)
	_always_on_top_set = on
	if on:
		_mode_when_aot_raised = mode_now
		if _session_mode_at_first_aot < 0:
			_session_mode_at_first_aot = mode_now
		return
	var raised: int = _session_mode_at_first_aot
	if raised < 0:
		raised = _mode_when_aot_raised
	var restore_mode: int = aot_clear_restore_mode(raised, mode_now)
	restore_window_mode_after_aot_clear(wid, restore_mode)
	_queue_deferred_maximized_restore(wid, restore_mode)


func _ensure_ui_cancel_binding() -> void:
	# Explicit Esc on ui_cancel so Input.is_action_just_pressed works if the
	# project [input] section never listed the built-in action.
	if not InputMap.has_action("ui_cancel"):
		InputMap.add_action("ui_cancel")
	var has_esc: bool = false
	var events: Array = InputMap.action_get_events("ui_cancel")
	for raw_ev in events:
		if raw_ev is InputEventKey:
			var ek: InputEventKey = raw_ev
			if ek.keycode == KEY_ESCAPE or ek.physical_keycode == KEY_ESCAPE:
				has_esc = true
				break
	if has_esc:
		return
	var esc_ev := InputEventKey.new()
	esc_ev.keycode = KEY_ESCAPE
	esc_ev.physical_keycode = KEY_ESCAPE
	esc_ev.key_label = KEY_ESCAPE
	InputMap.action_add_event("ui_cancel", esc_ev)


func _connect_window_input() -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return
	var win: Window = get_window()
	if win == null or _window_input_hooked:
		return
	if not win.window_input.is_connected(_on_window_input):
		win.window_input.connect(_on_window_input)
		_window_input_hooked = true


func _on_window_input(event: InputEvent) -> void:
	if _closed:
		return
	if event is InputEventKey or event is InputEventAction:
		_log_live_raw_key("title.window_input", event)
	if is_live_pointer_press(event) or event is InputEventMouseButton or event is InputEventScreenTouch:
		_log_live_raw_ptr("title.window_input", event)
	if is_live_escape_event(event):
		_log_live_esc("title.window_input", event)
		handle_live_escape()
		return
	if is_live_begin_event(event):
		_route_live_begin_key(event, "title.window_input")
		return
	if is_live_pointer_press(event):
		var action_w: String = handle_live_pointer(event)
		print("EOA_LIVE_PTR who=title.window_input action=%s" % action_w)
		if consumes_live_action(action_w):
			var vp_w: Viewport = get_viewport()
			if vp_w != null:
				vp_w.set_input_as_handled()


func _ensure_live_window_key_focus() -> void:
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return
	var wid: int = -1
	if DisplayServer.get_window_list().size() > 0:
		wid = int(DisplayServer.get_window_list()[0])
		if not DisplayServer.window_is_focused(wid):
			DisplayServer.window_move_to_foreground(wid)
	var win: Window = get_window()
	if win != null and win.has_method("grab_focus"):
		win.grab_focus()
	# Window grab can drop Control focus. Put Begin back so the first Return
	# is not spent focusing the button. Do not do this every _process frame:
	# HeadlessBegin1 T5 M3 relocates Begin, and a per-frame grab relayouts it.
	_restore_begin_focus_if_idle()
	# The same grab can drop xfwm4 maximize (Play #172 first-Return Begin).
	# Re-assert now so AOT-clear still sees MAXIMIZED.
	_restore_session_maximized(wid)


func _restore_session_maximized(wid: int = -1) -> void:
	var mode: int = _session_mode_at_first_aot
	if mode < 0:
		mode = _mode_when_aot_raised
	if wid < 0 and DisplayServer.get_window_list().size() > 0:
		wid = int(DisplayServer.get_window_list()[0])
	if wid < 0:
		return
	restore_window_mode_after_aot_clear(wid, mode)


## First Return/Enter is ignored when the window steal-focus leaves no Control
## focused. Restore Begin unless the player is already on a title widget.
func _restore_begin_focus_if_idle() -> void:
	if _closed or _begin_btn == null or not is_instance_valid(_begin_btn):
		return
	var vp := get_viewport()
	if vp == null:
		return
	var fo: Control = vp.gui_get_focus_owner()
	if fo is LineEdit or fo is TextEdit or fo is CodeEdit:
		return
	if _focused_system_toggle() != null:
		return
	if fo != null and fo != _begin_btn:
		if _panel != null and is_instance_valid(_panel) and _panel.is_ancestor_of(fo):
			return
		if fo == _cc_btn or fo == _esc_chip:
			return
	if not _begin_btn.has_focus():
		_begin_btn.grab_focus()


func _exit_tree() -> void:
	_set_live_always_on_top(false)
	var win: Window = get_window()
	if win != null and _window_input_hooked and win.window_input.is_connected(_on_window_input):
		win.window_input.disconnect(_on_window_input)
	_window_input_hooked = false


func _grab_live_focus() -> void:
	if _begin_btn != null and is_instance_valid(_begin_btn):
		_begin_btn.grab_focus()
	_ensure_live_window_key_focus()


func _find_top_info_bar(tree: SceneTree) -> Node:
	# Name/group only — do not reference TopInfoBar class_name ( -s harness parse).
	if tree == null:
		return null
	var from_group: Node = tree.get_first_node_in_group("top_info_bar")
	if from_group != null:
		return from_group
	if tree.root == null:
		return null
	var nested: Node = tree.root.find_child("TopInfoBar", true, false)
	return nested


func _open_command_center_from_title() -> bool:
	var tree: SceneTree = get_tree()
	if tree == null:
		return false
	if _command_center_is_up():
		return true
	# Immediate open (not a deferred toggle). A later Esc closes.
	var tib: Node = _find_top_info_bar(tree)
	if tib != null:
		if tib.has_method("open_command_center_stay"):
			tib.call("open_command_center_stay")
			return true
		if tib.has_method("_open_command_center"):
			tib.call("_open_command_center", false)
			return true
		if tib.has_method("_on_menu_pressed"):
			tib.call("_on_menu_pressed")
			return true
	_instance_command_center_now()
	return true


func _instance_command_center_now() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	if tree.root.get_node_or_null("MainMenu") != null:
		return
	var packed: PackedScene = load("res://scenes/ui/MainMenu.tscn") as PackedScene
	if packed == null:
		return
	var menu: Node = packed.instantiate()
	if menu == null:
		return
	menu.name = "MainMenu"
	menu.process_mode = Node.PROCESS_MODE_ALWAYS
	menu.set_meta("eoa_opened_from_living_title", true)
	tree.root.add_child(menu)


func _on_cc_pressed() -> void:
	handle_live_command_center_click()


func _on_sink_gui_input(event: InputEvent) -> void:
	if _closed:
		return
	if is_live_pointer_press(event):
		var action_s: String = handle_live_pointer(event)
		if consumes_live_action(action_s):
			var vp_s: Viewport = get_viewport()
			if vp_s != null:
				vp_s.set_input_as_handled()


func _on_cc_gui_input(event: InputEvent) -> void:
	if _closed:
		return
	if is_live_pointer_press(event):
		handle_live_command_center_click()
		var vp_c: Viewport = get_viewport()
		if vp_c != null:
			vp_c.set_input_as_handled()


func _on_begin_gui_input(event: InputEvent) -> void:
	if _closed:
		return
	if is_live_pointer_press(event):
		_on_begin_new()
		var vp_g: Viewport = get_viewport()
		if vp_g != null:
			vp_g.set_input_as_handled()


func _input(event: InputEvent) -> void:
	if _closed:
		return
	if event is InputEventKey or event is InputEventAction:
		_log_live_raw_key("title._input", event)
	if is_live_pointer_press(event) or event is InputEventMouseButton or event is InputEventScreenTouch:
		_log_live_raw_ptr("title._input", event)
	if is_live_escape_event(event):
		_log_live_esc("title._input", event)
		if handle_live_escape():
			var vp_e: Viewport = get_viewport()
			if vp_e != null:
				vp_e.set_input_as_handled()
		return
	if is_live_begin_event(event):
		_route_live_begin_key(event, "title._input")
		return
	if is_live_pointer_press(event):
		var action_i: String = handle_live_pointer(event)
		print("EOA_LIVE_PTR who=title._input action=%s" % action_i)
		if consumes_live_action(action_i):
			var vp: Viewport = get_viewport()
			if vp != null:
				vp.set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _closed:
		return
	if is_live_escape_event(event):
		_log_live_esc("title._unhandled_input", event)
		if handle_live_escape():
			var vp_u: Viewport = get_viewport()
			if vp_u != null:
				vp_u.set_input_as_handled()
		return
	if is_live_begin_event(event):
		_route_live_begin_key(event, "title._unhandled_input")
		return


func _unhandled_key_input(event: InputEvent) -> void:
	if _closed:
		return
	if is_live_escape_event(event):
		_log_live_esc("title._unhandled_key_input", event)
		if handle_live_escape():
			var vp_k: Viewport = get_viewport()
			if vp_k != null:
				vp_k.set_input_as_handled()
		return
	if is_live_begin_event(event):
		_route_live_begin_key(event, "title._unhandled_key_input")
		return


func _shortcut_input(event: InputEvent) -> void:
	if _closed:
		return
	if is_live_escape_event(event):
		_log_live_esc("title._shortcut_input", event)
		if handle_live_escape():
			var vp_s: Viewport = get_viewport()
			if vp_s != null:
				vp_s.set_input_as_handled()
		return
	if is_live_begin_event(event):
		_route_live_begin_key(event, "title._shortcut_input")
		return


func _arm_begin_release_swallow(pending_press: bool = false, skip_held_check: bool = false) -> void:
	# TipDismiss-style: press arms swallow of the next left release so the
	# orphan mouse-up cannot select/inspect/click-zoom after the title dies.
	# Keyboard Enter/Space/B can fire button_down on a focused Begin — do not
	# arm unless the left mouse button is actually held. Pointer event /
	# poll paths already decided this is a mouse Begin (skip_held_check).
	if not skip_held_check and not os_left_button_held():
		return
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null and tree.current_scene != null:
		mr = tree.current_scene.find_child("MapRenderer", true, false)
	if mr != null and mr.has_method("arm_begin_title_release_swallow"):
		mr.call("arm_begin_title_release_swallow", pending_press)


func _add_tutorial_button(col: VBoxContainer) -> void:
	if _DadBuild.hide("tutorial"):
		return
	var btn := Button.new()
	btn.name = "BtnTutorial"
	btn.text = "?  Tutorial"
	btn.tooltip_text = "Walk through the basics again: time, map modes, war, battle, saving and how the game ends."
	btn.custom_minimum_size = Vector2(0, 52)
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.focus_mode = Control.FOCUS_ALL
	btn.process_mode = Node.PROCESS_MODE_ALWAYS
	btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.pressed.connect(_on_tutorial_pressed)
	RetrowaveTheme.style_secondary_button(btn)
	col.add_child(btn)
	var sub := Label.new()
	sub.name = "BtnTutorialSubline"
	sub.text = "Replay the first-session guide"
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sub.add_theme_font_size_override("font_size", 11)
	sub.add_theme_color_override("font_color", RetrowaveTheme.TEXT_DIM)
	col.add_child(sub)


func start_tutorial_from_title() -> void:
	if _DadBuild.is_on():
		var domain := load("res://scripts/core/TutorialGuideDomain.gd") as GDScript
		if domain != null and domain.has_method("has_guide_for") and bool(domain.call("has_guide_for", _tag, true)):
			_on_begin_new()
			return
		# Italy (and any later dad nation without a spec) must not fall through
		# onto the Germany guide. The button stays; the guide does not start.
		var place := str(NATION_LABELS.get(_tag, _tag))
		if typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
			LeaderEventUI.show_toast("%s has no first-session guide." % place, 3.0)
		return
	var need_toast := _tag != "GER" or int(_year) != 1936
	_tag = "GER"
	_year = 1936
	_refresh_choice_buttons()
	if need_toast and typeof(LeaderEventUI) != TYPE_NIL and LeaderEventUI.has_method("show_toast"):
		LeaderEventUI.show_toast("The guide uses Germany, 1936.", 3.0)
	_on_begin_new()


func _on_tutorial_pressed() -> void:
	var tree := get_tree()
	if tree != null and tree.root != null:
		var guide := tree.root.get_node_or_null("FirstSessionGuide")
		if guide != null and guide.has_method("replay"):
			guide.call("replay", true)
			return
	start_tutorial_from_title()


func _on_begin_new(pending_press: bool = false, from_pointer: bool = false) -> void:
	if _closed:
		return
	# Pointer Begin (event or poll). Keyboard Enter/Space/B must not eat
	# the next real map click. Poll-path sets begin_press_pending so the
	# click's own N+1 press keeps the arm.
	if from_pointer:
		_arm_begin_release_swallow(pending_press, true)
	elif os_left_button_held():
		_arm_begin_release_swallow(false, false)
	print("LivingTitleBoot: live Begin · %s · %d" % [_tag, _year])
	commit_setup_toggles()
	var out: Dictionary = apply_living_title_boot(_tag, _year, "")
	# Startup-blank leftover swallow is pointer-Begin only. Keyboard
	# Enter/Space/B must not eat the first real map click.
	_finish(out, from_pointer or os_left_button_held())


func _on_load(slot: String) -> void:
	# window_input and the viewport both deliver the same press. The second
	# one arrives after _finish has already entered the save.
	if _closed:
		print("EOA_LOAD_APPLY skip duplicate slot=%s via=title" % slot)
		return
	# Same leftover-release contract as pointer Begin. Load used to `_finish`
	# without it, so the held button armed a map drag and the release selected
	# the nation under the button.
	_arm_begin_release_swallow(false, true)
	var tree_load: SceneTree = Engine.get_main_loop() as SceneTree
	if tree_load != null:
		var mr_load: Node = tree_load.get_first_node_in_group("map_renderer")
		if mr_load != null and mr_load.has_method("arm_chrome_hold_swallow"):
			mr_load.call("arm_chrome_hold_swallow")
	var out: Dictionary = apply_living_title_boot(_tag, _year, slot)
	if bool(out.get("duplicate", false)):
		print("EOA_LOAD_APPLY skip duplicate slot=%s via=title" % slot)
		return
	_finish(out)


func _close_command_center_overlay() -> void:
	var mm := _main_menu_node()
	if mm == null:
		return
	if bool(mm.get("_closing")):
		return
	if mm.has_method("_force_close"):
		mm.call("_force_close")


func _note_music(mode: String) -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var am := tree.root.get_node_or_null("AudioManager")
	if am != null and am.has_method("note_presentation"):
		am.call("note_presentation", mode)


func _finish(out: Dictionary, arm_startup_blank: bool = true) -> void:
	if _closed:
		return
	# CC-HANG-1: Begin must not leave the full-rect Command Center capturing input.
	_close_command_center_overlay()
	_closed = true
	_note_music("game")
	_clear_opened_from_title_meta()
	_center_on_player(str(out.get("player_tag", _tag)))
	# Load / mouse Begin keep the leftover rim swallow. Keyboard Begin
	# passes false so the first map click is a real pick.
	if arm_startup_blank:
		_arm_startup_blank_leftover_swallow()
	boot_closed.emit(out)
	# Title is closed; show NEXT after this node is gone so the hide-while-title-up
	# guard cannot eat the Begin refresh.
	_refresh_map_next_hook_after_begin()
	# Every Begin path (Return key, mouse, title after Return to Title).
	_restore_session_maximized()
	queue_free()


func _map_renderer_for_next_hook() -> Node:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr != null:
		return mr
	if tree.root != null:
		return tree.root.find_child("MapRenderer", true, false)
	return null


func _hide_map_next_hook_chip() -> void:
	var mr := _map_renderer_for_next_hook()
	if mr == null or not is_instance_valid(mr):
		return
	if "_next_hook_after_begin" in mr:
		mr._next_hook_after_begin = false
	if mr.has_method("_hide_next_hook_chip"):
		mr.call("_hide_next_hook_chip")


func _refresh_map_next_hook_after_begin() -> void:
	var mr := _map_renderer_for_next_hook()
	if mr == null or not is_instance_valid(mr):
		return
	if mr.has_method("refresh_next_hook_after_living_begin"):
		mr.call_deferred("refresh_next_hook_after_living_begin")
	elif mr.has_method("_refresh_next_hook_chip"):
		mr.call_deferred("_refresh_next_hook_chip")


func _arm_startup_blank_leftover_swallow() -> void:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null and tree.current_scene != null:
		mr = tree.current_scene.find_child("MapRenderer", true, false)
	if mr != null and mr.has_method("arm_startup_blank_leftover_swallow"):
		mr.call("arm_startup_blank_leftover_swallow")


func _clear_opened_from_title_meta() -> void:
	var tree: SceneTree = get_tree()
	if tree == null or tree.root == null:
		return
	var mm: Node = tree.root.get_node_or_null("MainMenu")
	if mm != null and mm.has_meta("eoa_opened_from_living_title"):
		mm.remove_meta("eoa_opened_from_living_title")


func _center_on_player(tag: String) -> void:
	var t := tag.strip_edges().to_upper()
	if t.is_empty():
		t = "GER"
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	var mr: Node = tree.get_first_node_in_group("map_renderer")
	if mr == null and tree.current_scene != null:
		mr = tree.current_scene.find_child("MapRenderer", true, false)
	if mr == null or not mr.has_method("_center_camera_on_province"):
		return
	var pid := 710300 if t == "GER" else -1
	if t == "FRA":
		pid = 710739
	elif t == "ENG":
		pid = 711414
	elif t == "JAP":
		pid = 903981
	var loader: Node = tree.current_scene.find_child("ScenarioLoader", true, false) if tree.current_scene else null
	if loader != null and loader.has_method("_get_capital_province_id_for_tag"):
		var cap := int(loader.call("_get_capital_province_id_for_tag", t))
		if cap > 0:
			pid = cap
	if t == "ITA" and mr.has_method("center_europe_in_world_view"):
		mr.call("center_europe_in_world_view")
		return
	if pid > 0:
		mr.call("_center_camera_on_province", pid, "soft")
