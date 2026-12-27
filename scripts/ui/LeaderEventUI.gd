# scripts/ui/LeaderEventUI.gd
extends Node

## Connects LeaderManager signals to retirement popups and on-screen news toasts.

signal news_posted(entry: Dictionary)
signal persistent_alert_changed()

const MAX_NEWS_ITEMS := 80
const TOAST_DURATION_SEC := 12.0
const TOAST_LAYER_DEFAULT := 90
const PERSISTENT_ALERT_LAYER := 91
const WAR_GOAL_READY_KIND := "war_goal_ready"
const RESEARCH_COMPLETE_KIND := "research_complete"
const AGENT_OP_KIND := "agent_op"
const CONSTRUCTION_COMPLETE_KIND := "construction_complete"
## Above FirstSessionGuide (118), below the campaign end screen (125).
const READY_NOTICE_LAYER := 119
const READY_NOTICE_TITLE := "Justification ready"
const TOAST_DISMISSING_META := "eoa_toast_dismissing"
const NOTICE_CLOSE_GROUP := "eoa_ui_close_x"
const TOAST_PTR_MOVE_PX: float = 6.0
const TOAST_PTR_PREV_FILTER_META := "eoa_toast_ptr_prev_filter"
## Below TopInfoBar at 1280×800 (bar bottom ~72px). 60.0 still clipped the cyan border.
const MILESTONE_STRIP_OFFSET_TOP := 76.0
const MILESTONE_STRIP_OFFSET_BOTTOM := 116.0
const ALERT_CHIP_MIN_WIDTH := 180.0
const ALERT_CHIP_MAX_WIDTH := 640.0
const ALERT_CHIP_TEXT_PAD := 22.0
const TECH_ADVISOR_HOST := "TechAdvisorHost"

var news_history: Array[Dictionary] = []
## Player-initiated milestones stay until click/dismiss — never toast-timeout.
var persistent_alerts: Array[Dictionary] = []
var _alert_seq: int = 0
var _alert_layer: CanvasLayer
var _alert_strip: HBoxContainer
var _retirement_queue: Array[String] = []
var _active_retirement_popup: RetirementOfferPopup = null
var _replacement_queue: Array[String] = []
var _active_replacement_popup: LeaderReplacementPickerPopup = null
var _toast_layer: CanvasLayer
var _toast_container: VBoxContainer
var _spine_bisect_logs: bool = false
var _spine_bisect_logs_resolved: bool = false

# Preloaded custom icons for event toasts (beyond unicode); riot for crisis/riot cats per graphics wiring.
var _riot_crowd_icon: Texture2D = null
var _space_icon: Texture2D = null
var _secret_space_icon: Texture2D = null
var _mech_icon: Texture2D = null
var _versailles_icon: Texture2D = null
## Edge-trigger for `_process` pointer poll (computerUse / DisplayServer leftover).
var _notice_ptr_poll_held: bool = false
## After a user × close, surviving toasts ignore the pointer until it moves.
var _toast_ptr_passthrough: bool = false
var _toast_ptr_anchor: Vector2 = Vector2.ZERO
## Headless INPUT-1 / toast-click guards opt in. Product `post_news` / `show_toast`
## stay skipped in headless so Maginot / CompleteTest quit after RESULT=PASS.
var force_toast_ui: bool = false
## Headless DR-4: opt the coalesce path on without a windowed DisplayServer.
var force_live_f5_toast_path: bool = false
## After campaign_end latches: no new event windows (retirement, replacement).
var _campaign_end_hold: bool = false
var _playtest_hud_host: Node = null
var pending_tech_advisor: Dictionary = {}
var _tech_advisor_card: Node = null


func _ready() -> void:
	_ensure_toast_layer()
	_ensure_playtest_hud()
	_connect_leader_signals()
	_connect_milestone_signals()
	if _riot_crowd_icon == null:
		_riot_crowd_icon = load("res://assets/graphics/icons/events/riot_crowd_64.png") as Texture2D
		if _riot_crowd_icon == null:
			push_warning("LeaderEventUI: Failed to load riot_crowd_64.png for custom toast icons")
	if _space_icon == null:
		_space_icon = load("res://assets/graphics/icons/space_race/space_race_milestones_graph_64.png") as Texture2D
		if _space_icon == null:
			_space_icon = load("res://assets/graphics/icons/space_race/first_spaceflight.png") as Texture2D  # fallback
	if _secret_space_icon == null:
		_secret_space_icon = load("res://assets/graphics/icons/space_race/secret_space_fleet_warship_64.png") as Texture2D
		if _secret_space_icon == null:
			_secret_space_icon = load("res://assets/graphics/icons/space_race/secret_space.png") as Texture2D
	if _mech_icon == null:
		_mech_icon = load("res://assets/graphics/units/mechs/mech_designer_hangar_64.png") as Texture2D
		if _mech_icon == null:
			_mech_icon = load("res://assets/graphics/units/mechs/mech_designer_icon.png") as Texture2D
	if _versailles_icon == null:
		_versailles_icon = load("res://assets/graphics/icons/peace/versailles_alt_1919_peace_64.png") as Texture2D
		if _versailles_icon == null:
			_versailles_icon = load("res://assets/graphics/icons/peace/versailles_treaty.png") as Texture2D


func _ensure_playtest_hud() -> void:
	if _playtest_hud_host != null and is_instance_valid(_playtest_hud_host):
		return
	var scr: GDScript = load("res://scripts/ui/PlaytestHudHost.gd") as GDScript
	if scr == null:
		return
	_playtest_hud_host = scr.new()
	_playtest_hud_host.name = "PlaytestHudHost"
	add_child(_playtest_hud_host)


func toggle_notification_log() -> void:
	_ensure_playtest_hud()
	if _playtest_hud_host != null and _playtest_hud_host.has_method("toggle_log"):
		_playtest_hud_host.call("toggle_log")


func open_notification_log() -> void:
	_ensure_playtest_hud()
	if _playtest_hud_host != null and _playtest_hud_host.has_method("open_log"):
		_playtest_hud_host.call("open_log")


func close_notification_log() -> void:
	if _playtest_hud_host != null and _playtest_hud_host.has_method("close_log"):
		_playtest_hud_host.call("close_log")


func notification_log_is_open() -> bool:
	if _playtest_hud_host != null and _playtest_hud_host.has_method("is_log_open"):
		return bool(_playtest_hud_host.call("is_log_open"))
	return false


func _connect_leader_signals() -> void:
	if typeof(LeaderManager) == TYPE_NIL:
		return
	LeaderManager.leader_retirement_offered.connect(_on_retirement_offered)
	LeaderManager.leader_replacement_needed.connect(_on_leader_replacement_needed)
	LeaderManager.leader_died.connect(_on_leader_died)
	LeaderManager.leader_captured.connect(_on_leader_captured)
	LeaderManager.leader_introduced.connect(_on_leader_introduced)
	LeaderManager.officer_training_quality_notice.connect(_on_officer_training_quality_notice)


func _connect_milestone_signals() -> void:
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_signal("game_day_advanced"):
		if not TimeManager.game_day_advanced.is_connected(_on_persistent_alert_day):
			TimeManager.game_day_advanced.connect(_on_persistent_alert_day)


func post_persistent_alert(
	kind: String,
	title: String,
	body: String,
	target: String = "",
	payload: Dictionary = {},
) -> String:
	var k := kind.strip_edges().to_lower()
	if k.is_empty():
		return ""
	title = AlertChipCopy.format_title(k, title, payload)
	var dedupe := _persistent_alert_dedupe_key(k, payload)
	for row in persistent_alerts:
		if bool(row.get("dismissed", false)):
			continue
		if str(row.get("dedupe", "")) == dedupe:
			row["title"] = title
			row["body"] = body
			row["target"] = target if not target.is_empty() else str(row.get("target", ""))
			row["payload"] = payload.duplicate(true)
			_rebuild_persistent_alert_strip()
			persistent_alert_changed.emit()
			return str(row.get("id", ""))
	_alert_seq += 1
	var alert_id := "alert_%d" % _alert_seq
	var entry := {
		"id": alert_id,
		"kind": k,
		"title": title,
		"body": body,
		"target": target,
		"payload": payload.duplicate(true),
		"dedupe": dedupe,
		"dismissed": false,
		"created_day": _persistent_alert_day(),
	}
	persistent_alerts.append(entry)
	_rebuild_persistent_alert_strip()
	persistent_alert_changed.emit()
	return alert_id


func get_persistent_alerts() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for row in persistent_alerts:
		if bool(row.get("dismissed", false)):
			continue
		out.append(row)
	return out


func find_persistent_alert(kind: String, extra_key: String = "") -> Dictionary:
	var k := kind.strip_edges().to_lower()
	var extra := extra_key.strip_edges()
	for row in get_persistent_alerts():
		if str(row.get("kind", "")) != k:
			continue
		if extra.is_empty():
			return row
		var payload: Dictionary = row.get("payload", {}) as Dictionary
		var blob := "%s %s %s %s" % [
			str(row.get("title", "")),
			str(row.get("body", "")),
			str(payload.get("tag", "")),
			str(payload.get("tech_id", payload.get("mission_id", ""))),
		]
		if extra in blob or extra.to_upper() in blob.to_upper():
			return row
	return {}


func dismiss_persistent_alert(alert_id: String) -> bool:
	var want := alert_id.strip_edges()
	if want.is_empty():
		return false
	for row in persistent_alerts:
		if str(row.get("id", "")) != want:
			continue
		if bool(row.get("dismissed", false)):
			return false
		row["dismissed"] = true
		_rebuild_persistent_alert_strip()
		persistent_alert_changed.emit()
		return true
	return false


func activate_persistent_alert(alert_id: String) -> bool:
	var want := alert_id.strip_edges()
	for row in persistent_alerts:
		if str(row.get("id", "")) != want:
			continue
		if bool(row.get("dismissed", false)):
			return false
		_open_persistent_alert_target(row)
		dismiss_persistent_alert(want)
		return true
	return false


func present_tech_advisor(payload: Dictionary) -> void:
	pending_tech_advisor = payload.duplicate(true)
	if payload.is_empty():
		dismiss_tech_advisor()
		return
	if _should_skip_toast_ui():
		return
	_ensure_tech_advisor_card()
	if _tech_advisor_card != null and _tech_advisor_card.has_method("present"):
		_tech_advisor_card.call("present", pending_tech_advisor)


func get_pending_tech_advisor() -> Dictionary:
	return pending_tech_advisor.duplicate(true)


func dismiss_tech_advisor() -> void:
	pending_tech_advisor = {}
	if _tech_advisor_card != null and is_instance_valid(_tech_advisor_card) and _tech_advisor_card.has_method("dismiss"):
		_tech_advisor_card.call("dismiss")


func accept_tech_advisor_recommendation() -> bool:
	if pending_tech_advisor.is_empty():
		return false
	if _tech_advisor_card != null and is_instance_valid(_tech_advisor_card) and _tech_advisor_card.has_method("press_research_recommended"):
		return bool(_tech_advisor_card.call("press_research_recommended"))
	return _apply_tech_advisor_research()


func choose_other_tech_from_advisor() -> bool:
	if _tech_advisor_card != null and is_instance_valid(_tech_advisor_card) and _tech_advisor_card.has_method("press_choose_other"):
		return bool(_tech_advisor_card.call("press_choose_other"))
	var tag := str(pending_tech_advisor.get("tag", ""))
	dismiss_tech_advisor()
	_open_technology_screen(tag)
	return true


func is_tech_advisor_open() -> bool:
	if _tech_advisor_card != null and is_instance_valid(_tech_advisor_card) and _tech_advisor_card.has_method("is_open"):
		return bool(_tech_advisor_card.call("is_open"))
	return not pending_tech_advisor.is_empty()


func _ensure_tech_advisor_card() -> void:
	if _tech_advisor_card != null and is_instance_valid(_tech_advisor_card):
		return
	var scr: GDScript = load("res://scripts/ui/TechAdvisorCard.gd") as GDScript
	if scr == null:
		return
	_tech_advisor_card = scr.new()
	_tech_advisor_card.name = TECH_ADVISOR_HOST
	add_child(_tech_advisor_card)
	if _tech_advisor_card.has_signal("research_recommended"):
		_tech_advisor_card.connect("research_recommended", _on_tech_advisor_research_recommended)
	if _tech_advisor_card.has_signal("choose_other"):
		_tech_advisor_card.connect("choose_other", _on_tech_advisor_choose_other)
	if _tech_advisor_card.has_signal("dismissed"):
		_tech_advisor_card.connect("dismissed", _on_tech_advisor_dismissed)


func _on_tech_advisor_research_recommended(_tech_id: String) -> void:
	_apply_tech_advisor_research()


func _on_tech_advisor_choose_other() -> void:
	var tag := str(pending_tech_advisor.get("tag", ""))
	pending_tech_advisor = {}
	_open_technology_screen(tag)


func _on_tech_advisor_dismissed() -> void:
	pending_tech_advisor = {}


func _apply_tech_advisor_research() -> bool:
	var tag := str(pending_tech_advisor.get("tag", "")).strip_edges().to_upper()
	var rec_id := str(pending_tech_advisor.get("recommended_tech_id", "")).strip_edges()
	if tag.is_empty() or rec_id.is_empty():
		dismiss_tech_advisor()
		return false
	if typeof(TechnologyManager) == TYPE_NIL or not TechnologyManager.has_method("start_research"):
		dismiss_tech_advisor()
		return false
	var ok := bool(TechnologyManager.start_research(tag, rec_id))
	dismiss_tech_advisor()
	return ok


func _open_technology_screen(tag: String) -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var bar: Node = tree.root.find_child("TopInfoBar", true, false)
	if bar != null and bar.has_method("ensure_living_surface"):
		bar.call("ensure_living_surface", "research", tag)
		return
	var existing: Node = tree.root.find_child("TechnologyScreen", true, false)
	if existing != null:
		if "country_tag" in existing and not tag.is_empty():
			existing.set("country_tag", tag)
		if existing.has_method("refresh_screen"):
			existing.call("refresh_screen")
		if existing is CanvasItem:
			(existing as CanvasItem).visible = true
		return
	var packed: PackedScene = load("res://scenes/ui/TechnologyScreen.tscn") as PackedScene
	if packed == null:
		return
	var screen := packed.instantiate() as Control
	if screen == null:
		return
	screen.name = "TechnologyScreen"
	if "country_tag" in screen and not tag.is_empty():
		screen.set("country_tag", tag)
	tree.root.add_child(screen)


func pause_on_research_complete() -> void:
	if typeof(NotificationPreferences) == TYPE_NIL:
		return
	if not NotificationPreferences.auto_pause_on_research_complete():
		return
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("set_paused"):
		TimeManager.set_paused(true)
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var bar: Node = tree.root.find_child("TopInfoBar", true, false)
	if bar != null and bar.has_method("pause"):
		bar.call("pause")


func clear_persistent_alerts() -> void:
	persistent_alerts.clear()
	_rebuild_persistent_alert_strip()
	persistent_alert_changed.emit()


func tick_persistent_alerts_for_test() -> void:
	_on_persistent_alert_day(1936, 1, 1)


func war_goal_ready_body(defender_tag: String) -> String:
	var left := 60
	if typeof(WarStateDomain) != TYPE_NIL:
		var n := int(WarStateDomain.player_war_goal_expire_days_left(defender_tag))
		if n >= 0:
			left = n
	return "War Goal Ready (expires in %d days)" % left


func _persistent_alert_dedupe_key(kind: String, payload: Dictionary) -> String:
	return "%s|%s|%s" % [
		kind,
		str(payload.get("tag", "")).strip_edges().to_upper(),
		str(payload.get("tech_id", payload.get("mission_id", payload.get("design_id", payload.get("province_id", ""))))),
	]


func _persistent_alert_day() -> int:
	if typeof(TimeManager) != TYPE_NIL and "total_days_elapsed" in TimeManager:
		return int(TimeManager.total_days_elapsed)
	return 0


func _on_persistent_alert_day(_year: int, _month: int, _day: int) -> void:
	var changed := false
	for row in persistent_alerts:
		if bool(row.get("dismissed", false)):
			continue
		if str(row.get("kind", "")) != WAR_GOAL_READY_KIND:
			continue
		var payload: Dictionary = row.get("payload", {}) as Dictionary
		var tag := str(payload.get("tag", "")).strip_edges().to_upper()
		if tag.is_empty():
			continue
		# #272: never auto-expire / auto-dismiss. Live rows only refresh the
		# countdown body; the player must click dismiss.
		row["body"] = war_goal_ready_body(tag)
		changed = true
	if changed:
		_rebuild_persistent_alert_strip()
		persistent_alert_changed.emit()


func _ensure_alert_strip() -> void:
	if _should_skip_toast_ui() and not force_toast_ui:
		return
	if _alert_strip != null and is_instance_valid(_alert_strip):
		_alert_strip.offset_top = MILESTONE_STRIP_OFFSET_TOP
		_alert_strip.offset_bottom = MILESTONE_STRIP_OFFSET_BOTTOM
		return
	if _alert_layer == null or not is_instance_valid(_alert_layer):
		_alert_layer = CanvasLayer.new()
		_alert_layer.name = "MilestoneAlertLayer"
		_alert_layer.layer = PERSISTENT_ALERT_LAYER
		add_child(_alert_layer)
	_alert_strip = HBoxContainer.new()
	_alert_strip.name = "MilestoneAlertStrip"
	_alert_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_strip.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_alert_strip.offset_left = -720.0
	_alert_strip.offset_top = MILESTONE_STRIP_OFFSET_TOP
	_alert_strip.offset_right = -16.0
	_alert_strip.offset_bottom = MILESTONE_STRIP_OFFSET_BOTTOM
	_alert_strip.alignment = BoxContainer.ALIGNMENT_END
	_alert_strip.add_theme_constant_override("separation", 6)
	_alert_layer.add_child(_alert_strip)


func _rebuild_persistent_alert_strip() -> void:
	if _should_skip_toast_ui() and not force_toast_ui:
		return
	_ensure_alert_strip()
	if _alert_strip == null or not is_instance_valid(_alert_strip):
		return
	for child in _alert_strip.get_children():
		_alert_strip.remove_child(child)
		child.queue_free()
	var live := get_persistent_alerts()
	_alert_strip.mouse_filter = (
		Control.MOUSE_FILTER_STOP if not live.is_empty() else Control.MOUSE_FILTER_IGNORE
	)
	for row in live:
		_alert_strip.add_child(_make_persistent_alert_badge(row))


func _make_persistent_alert_badge(row: Dictionary) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.name = "Alert_%s" % str(row.get("id", ""))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.set_meta("eoa_persistent_alert", true)
	panel.set_meta("eoa_alert_id", str(row.get("id", "")))
	RetrowaveTheme.style_detail_panel_flat(panel)
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)
	var open_btn := Button.new()
	open_btn.name = "AlertOpen"
	open_btn.text = str(row.get("title", "Alert"))
	open_btn.tooltip_text = str(row.get("body", ""))
	open_btn.focus_mode = Control.FOCUS_NONE
	open_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	open_btn.clip_text = false
	open_btn.autowrap_mode = TextServer.AUTOWRAP_OFF
	open_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var text_w := measure_alert_title_width(open_btn.text)
	var want_w := clampf(text_w + ALERT_CHIP_TEXT_PAD, ALERT_CHIP_MIN_WIDTH, ALERT_CHIP_MAX_WIDTH)
	if text_w + ALERT_CHIP_TEXT_PAD > ALERT_CHIP_MAX_WIDTH:
		open_btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		open_btn.custom_minimum_size = Vector2(ALERT_CHIP_MAX_WIDTH, 40)
	else:
		open_btn.custom_minimum_size = Vector2(want_w, 28)
	open_btn.set_meta("eoa_alert_text_width", text_w)
	RetrowaveTheme.style_primary_button(open_btn)
	panel.clip_contents = false
	var alert_id := str(row.get("id", ""))
	open_btn.pressed.connect(func() -> void:
		activate_persistent_alert(alert_id)
	)
	box.add_child(open_btn)
	var x_btn := Button.new()
	x_btn.name = "AlertDismiss"
	x_btn.text = "×"
	x_btn.tooltip_text = "Dismiss"
	x_btn.focus_mode = Control.FOCUS_NONE
	x_btn.action_mode = BaseButton.ACTION_MODE_BUTTON_PRESS
	x_btn.custom_minimum_size = Vector2(28, 28)
	RetrowaveTheme.style_secondary_button(x_btn)
	x_btn.pressed.connect(func() -> void:
		dismiss_persistent_alert(alert_id)
	)
	box.add_child(x_btn)
	return panel


func _open_persistent_alert_target(row: Dictionary) -> void:
	var target := str(row.get("target", "")).strip_edges().to_lower()
	var kind := str(row.get("kind", "")).strip_edges().to_lower()
	if target.is_empty():
		match kind:
			WAR_GOAL_READY_KIND:
				target = "diplomacy"
			RESEARCH_COMPLETE_KIND:
				target = "research"
			AGENT_OP_KIND:
				target = "agents"
			CONSTRUCTION_COMPLETE_KIND:
				target = "production"
			_:
				target = kind
	if kind == RESEARCH_COMPLETE_KIND and not pending_tech_advisor.is_empty():
		present_tech_advisor(pending_tech_advisor)
		# Still open Technology so the chip click lands on the advisor + tree.
		target = "research"
	var payload: Dictionary = row.get("payload", {}) as Dictionary
	var focus := str(payload.get("tag", "")).strip_edges().to_upper()
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var bar: Node = tree.root.find_child("TopInfoBar", true, false)
	if bar != null and bar.has_method("ensure_living_surface"):
		bar.call("ensure_living_surface", target, focus)
		return
	if target == "diplomacy":
		var dip: Node = tree.root.find_child("DiplomacyView", true, false)
		if dip != null and dip.has_method("focus_country") and not focus.is_empty():
			dip.call("focus_country", focus)


func measure_alert_title_width(title: String) -> float:
	var font := ThemeDB.fallback_font
	var font_size := 15
	if typeof(RetrowaveTheme) != TYPE_NIL:
		font_size = int(RetrowaveTheme.font_px(15))
	if font == null:
		return float(title.length()) * float(font_size) * 0.62
	return font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


func find_alert_open_button(alert_id: String = "") -> Button:
	_rebuild_persistent_alert_strip()
	if _alert_strip == null or not is_instance_valid(_alert_strip):
		return null
	var want := alert_id.strip_edges()
	for child in _alert_strip.get_children():
		if not (child is Control):
			continue
		var panel := child as Control
		if not want.is_empty() and str(panel.get_meta("eoa_alert_id", "")) != want:
			continue
		var btn := panel.find_child("AlertOpen", true, false) as Button
		if btn != null:
			return btn
	return null


func _ensure_toast_layer() -> void:
	if _toast_layer != null:
		return
	_toast_layer = CanvasLayer.new()
	_toast_layer.name = "LeaderNewsLayer"
	_toast_layer.layer = TOAST_LAYER_DEFAULT
	add_child(_toast_layer)

	_toast_container = VBoxContainer.new()
	_toast_container.name = "ToastContainer"
	# IGNORE empty chrome so a mis-sized stack cannot steal TopInfoBar 4x/pause
	# (CanvasLayer 90 sits above the default HUD layer).
	_toast_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_toast_container.clip_contents = true
	_toast_container.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_toast_container.offset_left = -420.0
	_toast_container.offset_top = -280.0
	_toast_container.offset_right = -16.0
	_toast_container.offset_bottom = -72.0
	_toast_container.add_theme_constant_override("separation", 8)
	_toast_layer.add_child(_toast_container)


## Simple toast for save/menu/system feedback (non-news).
# Enhanced for important messages (toasts first): Always has close/dismiss X. For is_important, adds "Respond" button (e.g. opens PolicyLawScreen or launches dialogue for welfare/crisis choices).
# Clean, interactive, fun: Player informed immediately, can dismiss or act on cultural war / policy decisions.
func _eoa_spine_bisect_enabled() -> bool:
	if _spine_bisect_logs_resolved:
		return _spine_bisect_logs
	_spine_bisect_logs = (
		OS.get_environment("EOA_SMOKE_FRAME_GUARD") == "1"
		or OS.get_environment("EOA_SMOKE_SPINE_BISECT") == "1"
	)
	_spine_bisect_logs_resolved = true
	return _spine_bisect_logs


func _play_toast_sfx(is_error: bool) -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var am := tree.root.get_node_or_null("AudioManager")
	if am != null and am.has_method("play"):
		am.call("play", "toast_warn" if is_error else "toast_info")


func _eoa_flush(msg: String) -> void:
	# Cheap: silent unless the Play-launch frame guard / bisect flag is on.
	if not _eoa_spine_bisect_enabled():
		return
	print(msg)
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")


func show_toast(message: String, duration_sec: float = 6.0, is_error: bool = false, is_important: bool = false, on_respond: Callable = Callable()) -> void:
	# Same skip as post_news: headless -s toast timers + CanvasLayer hung
	# CompleteTest after spine 91% (and Maginot after RESULT=PASS).
	_play_toast_sfx(is_error)
	_eoa_flush("EOA_SMOKE_SPINE_BISECT who=LeaderEventUI.show_toast.enter")
	_record_simple_notice(message, is_error)
	if not NotificationFilter.should_toast_simple(message, is_error):
		_eoa_flush("EOA_SMOKE_SPINE_BISECT who=LeaderEventUI.show_toast.filtered")
		return
	if _should_skip_toast_ui():
		_eoa_flush("EOA_SMOKE_SPINE_BISECT who=LeaderEventUI.show_toast.skip")
		return
	_ensure_toast_layer()
	_eoa_flush("EOA_SMOKE_SPINE_BISECT who=LeaderEventUI.show_toast.after_ensure")
	var entry := {
		"title": "Notice" if not is_error else "Error",
		"body": _sanitize_notice_body(message),
		"category": "error" if is_error else "system",
	}
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(380, 0)
	var icon2 := UiSafeGlyphs.NOTICE if not is_error else UiSafeGlyphs.WARN
	var cat2 := "system" if not is_error else "error"
	# Flat panels only — ornamented 9-slice frame (panel_frame_512) eats ~48px corners
	# with unreadable "scroll" chrome; notices must stay legible.
	if is_error:
		var err_style := StyleBoxFlat.new()
		err_style.bg_color = Color("#2a1520")
		err_style.border_color = RetrowaveTheme.WARNING
		err_style.set_border_width_all(2)
		err_style.set_corner_radius_all(4)
		err_style.content_margin_left = 12
		err_style.content_margin_right = 12
		err_style.content_margin_top = 10
		err_style.content_margin_bottom = 10
		panel.add_theme_stylebox_override("panel", err_style)
	else:
		RetrowaveTheme.style_detail_panel_flat(panel)
	if entry.get("category") == "hand":
		var hand_style := StyleBoxFlat.new()
		hand_style.bg_color = Color(0.1, 0.05, 0.15)
		hand_style.border_color = Color(0.6, 0.4, 0.8, 0.6)
		hand_style.set_border_width_all(2)
		hand_style.set_corner_radius_all(4)
		panel.add_theme_stylebox_override("panel", hand_style)
		# Add simple icon for system toasts
		icon2 = UiSafeGlyphs.SPARK

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 10)
	margin.add_theme_constant_override("margin_top", 8)
	margin.add_theme_constant_override("margin_right", 10)
	margin.add_theme_constant_override("margin_bottom", 8)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	var title_row := HBoxContainer.new()
	# Custom riot icon TextureRect support also in simple show_toast path (e.g. direct "Riots: ..." calls from GameData)
	if ("riot" in message.to_lower() or is_important) and _riot_crowd_icon != null:
		var tr := TextureRect.new()
		tr.texture = _riot_crowd_icon
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(16, 16)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_row.add_child(tr)
	elif ("space" in message.to_lower() or "moon" in message.to_lower() or "mars" in message.to_lower() or "secret space" in message.to_lower()) and (_space_icon != null or _secret_space_icon != null):
		var tr := TextureRect.new()
		tr.texture = _secret_space_icon if "secret" in message.to_lower() else _space_icon
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(16, 16)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_row.add_child(tr)
	elif "mech" in message.to_lower() and _mech_icon != null:
		var tr := TextureRect.new()
		tr.texture = _mech_icon
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(16, 16)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_row.add_child(tr)
	elif ("versailles" in message.to_lower() or "1919" in message.to_lower() or "1918 peace" in message.to_lower()) and _versailles_icon != null:
		var tr := TextureRect.new()
		tr.texture = _versailles_icon
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(16, 16)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title_row.add_child(tr)
	else:
		var icon_lbl := Label.new()
		icon_lbl.text = icon2 + " "
		icon_lbl.add_theme_font_size_override("font_size", 13)
		title_row.add_child(icon_lbl)
	var title_label := Label.new()
	title_label.text = str(entry.get("title", "Notice"))
	RetrowaveTheme.style_column_header(title_label)
	if is_error:
		title_label.add_theme_color_override("font_color", RetrowaveTheme.WARNING)
	title_row.add_child(title_label)

	# Close/dismiss X for all toasts (user request for important messages).
	var close_btn := Button.new()
	close_btn.name = "NoticeClose"
	close_btn.text = "×"
	close_btn.custom_minimum_size = Vector2(20, 20)
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	close_btn.add_to_group(NOTICE_CLOSE_GROUP)
	# Press arms leftover-release swallow before MapRenderer `_input` sees the up.
	close_btn.button_down.connect(_on_notice_close_button_down)
	close_btn.pressed.connect(_user_close_toast.bind(weakref(panel)))
	title_row.add_child(close_btn)
	vbox.add_child(title_row)

	var body_label := Label.new()
	body_label.text = _sanitize_notice_body(str(entry.get("body", "")))
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(body_label)
	vbox.add_child(body_label)

	# For important (e.g. welfare/cultural crisis, depop narratives): Respond button for interactive play (opens policy or dialogue).
	if is_important:
		var respond_btn := Button.new()
		respond_btn.text = "Respond / View Policies"
		respond_btn.custom_minimum_size = Vector2(150, 24)
		respond_btn.pressed.connect(func():
			if on_respond.is_valid():
				on_respond.call()
			else:
				# Default: open PolicyLawScreen if available (via TopInfoBar or direct).
				if typeof(TopInfoBar) != TYPE_NIL:
					var bar = TopInfoBar.find_in_tree(get_tree())
					if bar and bar.has_method("_on_policies_pressed"):  # if wired
						bar._on_policies_pressed()
				# Fallback: toast reminder.
				show_toast("Open Policy / Law screen to adjust welfare/social services and respond to the cultural decision.", 4.0)
			# Dismiss after respond.
			_dismiss_toast(panel)
		)
		vbox.add_child(respond_btn)

	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	if "Road spine started" in message or "Road spine ~" in message:
		panel.set_meta("eoa_spine_start_toast", true)
	if "Province captured" in message:
		print("MAIN_FIX1_CAPTURE_SRC who=LeaderEventUI.show_toast message=%s" % message)
	_toast_container.add_child(panel)
	_eoa_flush(
		"EOA_SMOKE_SPINE_BISECT who=LeaderEventUI.show_toast.before_trim n=%d"
		% _toast_container.get_child_count()
	)
	_trim_live_f5_toast_stack()
	_eoa_flush(
		"EOA_SMOKE_SPINE_BISECT who=LeaderEventUI.show_toast.after_trim n=%d"
		% _toast_container.get_child_count()
	)
	var n_cap: int = _toast_container.get_child_count()
	if n_cap > 4:
		_eoa_flush(
			"EOA_SMOKE_SPINE_BISECT who=LeaderEventUI.show_toast.cap4_iter0 n=%d"
			% n_cap
		)
	_trim_toast_stack_to(4)

	if _simple_toast_is_milestone(message, panel):
		_arm_toast_timeout(panel, -1.0)
	else:
		_arm_toast_timeout(panel, NotificationPreferences.effective_simple_duration(duration_sec))
	_eoa_flush("EOA_SMOKE_SPINE_BISECT who=LeaderEventUI.show_toast.exit")


func hide_for_campaign_end() -> void:
	_ensure_toast_layer()
	if _toast_layer != null:
		_toast_layer.visible = false
	_trim_toast_stack_to(0)


func hold_for_campaign_end() -> void:
	_campaign_end_hold = true
	hide_for_campaign_end()
	_dismiss_leader_popups()


func restore_after_campaign_end() -> void:
	_campaign_end_hold = false
	if _toast_layer != null:
		_toast_layer.visible = true


## Return to Title: drop leftover notices so the next Begin is not still showing GER chips.
func clear_session_notices() -> void:
	# _trim_toast_stack_to(0) keeps spine-start cards. RtT must drop every notice.
	if _toast_container != null:
		var kids: Array[Node] = _toast_container.get_children()
		for kid in kids:
			_dismiss_toast(kid)
	_dismiss_leader_popups()


func events_held_for_campaign_end() -> bool:
	return _campaign_end_hold


func _campaign_end_blocks_popups() -> bool:
	if _campaign_end_hold:
		return true
	if typeof(CampaignEndDomain) != TYPE_NIL and CampaignEndDomain.clock_locked():
		return true
	return false


func _dismiss_leader_popups() -> void:
	_retirement_queue.clear()
	_replacement_queue.clear()
	if _active_retirement_popup != null and is_instance_valid(_active_retirement_popup):
		_active_retirement_popup.hide()
		_active_retirement_popup.queue_free()
		_active_retirement_popup = null
	if _active_replacement_popup != null and is_instance_valid(_active_replacement_popup):
		_active_replacement_popup.hide()
		_active_replacement_popup.queue_free()
		_active_replacement_popup = null
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	for n in tree.root.get_children():
		if n == null or not is_instance_valid(n):
			continue
		if n is RetirementOfferPopup:
			n.queue_free()
			continue
		if n is Window and str((n as Window).title).find("Leadership Transition") >= 0:
			n.queue_free()


func post_news(title: String, body: String, category: String = "general", always_show: bool = false) -> void:
	var year := 1936
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_current_year"):
		year = LeaderManager.get_current_year()
	var entry := {
		"title": title,
		"body": body,
		"category": category,
		"year": year,
		"time": Time.get_unix_time_from_system(),
		"always_show": always_show,
	}
	_append_news_history(entry)
	news_posted.emit(entry)
	if str(title).strip_edges() == "Province captured" or "Province captured" in str(body):
		print(
			"MAIN_FIX1_CAPTURE_SRC who=LeaderEventUI.post_news title=%s body=%s cat=%s skip_ui=%s coalesce=%s always_show=%s"
			% [
				title,
				body,
				category,
				str(_should_skip_toast_ui()),
				str(_should_coalesce_live_f5_combat_toast(category, always_show)),
				str(always_show),
			]
		)
	if _should_skip_toast_ui():
		return
	if _should_coalesce_live_f5_combat_toast(category, always_show):
		return
	if not NotificationFilter.should_toast(entry):
		return
	_show_toast(entry)


func _should_skip_toast_ui() -> bool:
	# Headless Maginot / -s harness: toast timers + CanvasLayer hung quit after RESULT=PASS.
	# Graphical F5 1x still shows capture toasts (PLAYTEST item 14).
	# Guards set `force_toast_ui` on this node — do not read EOA_HEADLESS_TOAST_UI
	# here (that env is a test/gate hook, not product news-path policy).
	if _campaign_end_blocks_popups():
		return true
	if force_toast_ui:
		return false
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return true
	if typeof(TimeManager) != TYPE_NIL and bool(TimeManager.get("_living_playtest_clock")):
		return true
	return false


func _live_f5_toast_path() -> bool:
	if force_live_f5_toast_path:
		return true
	if typeof(TimeManager) != TYPE_NIL and TimeManager.has_method("is_live_f5_play_path"):
		return bool(TimeManager.is_live_f5_play_path())
	return DisplayServer.get_name() != "headless" and not OS.has_feature("dedicated_server")


func _should_coalesce_live_f5_combat_toast(category: String, always_show: bool = false) -> bool:
	# Stacked Province-captured cards on layer 90 stole 4x/pause after ~6 Jan.
	# Keep one combat toast; news_history still records every capture.
	# Justification-ready notices pass always_show so an existing combat toast
	# cannot drop them. Combat/capture coalescing is unchanged.
	if always_show:
		return false
	if not _live_f5_toast_path():
		return false
	var cat := category.strip_edges().to_lower()
	if cat not in ["combat", "war", "military"]:
		return false
	if _toast_container == null:
		return false
	return _toast_container.get_child_count() >= 1


func _trim_toast_stack_to(max_keep: int) -> int:
	# Snapshot + immediate remove. queue_free alone never drops get_child_count()
	# this frame — a while-count loop spun forever (~140 MB/s) on live F5.
	if _toast_container == null or max_keep < 0:
		return 0
	var kids: Array[Node] = _toast_container.get_children()
	var n: int = kids.size()
	if n <= max_keep:
		return 0
	var evict: Array[Node] = []
	var ki := 0
	while ki < kids.size():
		var kid: Node = kids[ki]
		if kid != null and kid.has_meta("eoa_spine_start_toast") and bool(kid.get_meta("eoa_spine_start_toast")):
			ki += 1
			continue
		if kid != null and _node_is_milestone_toast(kid):
			ki += 1
			continue
		evict.append(kid)
		ki += 1
	var excess: int = n - max_keep
	var cap: int = mini(excess, evict.size())
	var i := 0
	while i < cap:
		_dismiss_toast(evict[i])
		i += 1
	return cap


func _trim_live_f5_toast_stack() -> void:
	if _toast_container == null or not _live_f5_toast_path():
		_eoa_flush("EOA_SMOKE_SPINE_BISECT who=LeaderEventUI._trim_live_f5_toast_stack.skip")
		return
	var n0: int = _toast_container.get_child_count()
	_eoa_flush("EOA_SMOKE_SPINE_BISECT who=LeaderEventUI._trim_live_f5_toast_stack.enter n=%d" % n0)
	if n0 > 2:
		_eoa_flush(
			"EOA_SMOKE_SPINE_BISECT who=LeaderEventUI._trim_live_f5_toast_stack.iter0 n=%d"
			% n0
		)
	var iter: int = _trim_toast_stack_to(2)
	_eoa_flush(
		"EOA_SMOKE_SPINE_BISECT who=LeaderEventUI._trim_live_f5_toast_stack.exit n=%d iters=%d"
		% [_toast_container.get_child_count(), iter]
	)


func live_f5_toast_stack_cannot_steal_top_bar() -> bool:
	_ensure_toast_layer()
	if _toast_container == null:
		return false
	return _toast_container.mouse_filter == Control.MOUSE_FILTER_IGNORE


func get_recent_news(limit: int = 10) -> Array[Dictionary]:
	var count := mini(limit, news_history.size())
	if count <= 0:
		return []
	return news_history.slice(news_history.size() - count, news_history.size())


func _show_toast(entry: Dictionary) -> void:
	_ensure_toast_layer()
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(400, 0)
	# Start flat; category StyleBoxFlat below replaces — never use ornamented frame.

	# Better per-category styling + icons (unicode for event visual polish; tie to portraits later in lists)
	var cat := str(entry.get("category", "general")).to_lower()
	var icon := UiSafeGlyphs.NOTICE
	match cat:
		"war", "combat", "military": icon = UiSafeGlyphs.WAR
		"diplomatic", "espionage", "hand_event", "revelation": icon = UiSafeGlyphs.DIPLO
		"crisis", "death", "capture": icon = UiSafeGlyphs.WARN
		"infrastructure", "econ": icon = UiSafeGlyphs.BUILD
		"technology", "training": icon = UiSafeGlyphs.SCI
		"hand_glimmer", "revelation_aid_player", "targeted", "narrative_escalation": icon = UiSafeGlyphs.HAND
		"system", "golden": icon = UiSafeGlyphs.SPARK
		"retirement", "intro": icon = UiSafeGlyphs.PERSON
		"separatism", "independence": icon = UiSafeGlyphs.FLAG
		"sabotage", "sabotage_event": icon = UiSafeGlyphs.SABOTAGE
		"scandal", "manufactured": icon = UiSafeGlyphs.NOTICE
		"mutiny", "naval", "coastal": icon = UiSafeGlyphs.NAVAL
		"famine", "weather_extreme": icon = UiSafeGlyphs.GRAIN
	var cat_color := Color(0.8, 0.85, 0.95)
	if cat in ["war", "combat", "crisis", "death"]: cat_color = Color(0.95, 0.6, 0.55)
	elif cat in ["diplomatic", "revelation", "golden"]: cat_color = Color(0.5, 0.85, 0.7)
	elif "hand" in cat or "espionage" in cat: cat_color = Color(0.9, 0.7, 0.4)
	elif cat in ["separatism", "mutiny", "famine"]: cat_color = Color(0.85, 0.55, 0.55)
	elif cat in ["sabotage", "scandal"]: cat_color = Color(0.75, 0.65, 0.45)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.11, 0.16, 0.96)
	style.border_color = cat_color
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 12
	style.content_margin_right = 12
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_theme_stylebox_override("panel", style)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 12)
	margin.add_theme_constant_override("margin_top", 10)
	margin.add_theme_constant_override("margin_right", 12)
	margin.add_theme_constant_override("margin_bottom", 10)
	panel.add_child(margin)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	margin.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vbox.add_child(header)

	# Custom TextureRect for crisis/riot category (use riot crowd asset instead of pure unicode for high-value events)
	var used_custom_icon := false
	if (cat == "crisis" or "riot" in cat or "riot" in str(entry.get("title","")).to_lower() or "riot" in str(entry.get("body","")).to_lower()) and _riot_crowd_icon != null:
		var tr := TextureRect.new()
		tr.texture = _riot_crowd_icon
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(18, 18)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(tr)
		used_custom_icon = true
	elif ("space" in cat or "technology" in cat or "moon" in str(entry.get("title","")).to_lower() or "mars" in str(entry.get("title","")).to_lower() or "secret" in str(entry.get("title","")).to_lower() or "space" in str(entry.get("body","")).to_lower()) and (_space_icon != null or _secret_space_icon != null):
		var tr := TextureRect.new()
		tr.texture = _secret_space_icon if ("secret" in str(entry.get("title","")).to_lower() or "covert" in str(entry.get("body","")).to_lower()) else _space_icon
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(18, 18)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(tr)
		used_custom_icon = true
	elif ("mech" in str(entry.get("title","")).to_lower() or "mech" in str(entry.get("body","")).to_lower() or "diesel" in str(entry.get("title","")).to_lower()) and _mech_icon != null:
		var tr := TextureRect.new()
		tr.texture = _mech_icon
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(18, 18)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(tr)
		used_custom_icon = true
	elif ("versailles" in str(entry.get("title","")).to_lower() or "1919" in str(entry.get("title","")).to_lower() or "peace" in str(entry.get("title","")).to_lower() or "1918" in str(entry.get("title","")).to_lower()) and _versailles_icon != null:
		var tr := TextureRect.new()
		tr.texture = _versailles_icon
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.custom_minimum_size = Vector2(18, 18)
		tr.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		header.add_child(tr)
		used_custom_icon = true
	if not used_custom_icon:
		var icon_label := Label.new()
		icon_label.text = icon + " "
		icon_label.add_theme_font_size_override("font_size", 14)
		header.add_child(icon_label)

	var title_label := Label.new()
	title_label.text = str(entry.get("title", "News"))
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	RetrowaveTheme.style_column_header(title_label)
	title_label.add_theme_color_override("font_color", cat_color)
	header.add_child(title_label)

	var dismiss_button := Button.new()
	dismiss_button.name = "NoticeClose"
	dismiss_button.text = "×"
	dismiss_button.tooltip_text = "Dismiss notification"
	dismiss_button.custom_minimum_size = Vector2(32, 28)
	dismiss_button.focus_mode = Control.FOCUS_NONE
	dismiss_button.mouse_filter = Control.MOUSE_FILTER_STOP
	dismiss_button.add_to_group(NOTICE_CLOSE_GROUP)
	RetrowaveTheme.style_secondary_button(dismiss_button)
	header.add_child(dismiss_button)

	var body_label := Label.new()
	body_label.text = _sanitize_notice_body(str(entry.get("body", "")))
	body_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	RetrowaveTheme.style_body_label(body_label)
	vbox.add_child(body_label)

	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var body_l := str(entry.get("body", "")).to_lower()
	var title_l := str(entry.get("title", "")).to_lower()
	if "road spine" in body_l or "road spine" in title_l or "ix-1" in title_l:
		panel.set_meta("eoa_spine_start_toast", true)
	if "province captured" in title_l or "province captured" in body_l:
		print(
			"MAIN_FIX1_CAPTURE_SRC who=LeaderEventUI._show_toast title=%s body=%s"
			% [str(entry.get("title", "")), str(entry.get("body", ""))]
		)
	if str(entry.get("title", "")).strip_edges() == READY_NOTICE_TITLE and bool(entry.get("always_show", false)):
		panel.set_meta("eoa_justify_ready_toast", true)
		panel.set_meta("eoa_milestone_toast", true)
	_toast_container.add_child(panel)
	_apply_ready_notice_layer(entry)
	_trim_live_f5_toast_stack()
	_trim_toast_stack_to(4)

	if _toast_is_milestone(panel, entry):
		_arm_toast_timeout(panel, -1.0)
	else:
		_arm_toast_timeout(panel, NotificationPreferences.effective_news_duration())
	dismiss_button.button_down.connect(_on_notice_close_button_down)
	dismiss_button.pressed.connect(_user_close_toast.bind(weakref(panel)))


func _append_news_history(entry: Dictionary) -> void:
	news_history.append(entry)
	if news_history.size() > MAX_NEWS_ITEMS:
		news_history.pop_front()


func _sanitize_notice_body(text: String) -> String:
	var s := UiSafeGlyphs.sanitize(text)
	s = s.replace(" · CRS 0", "").replace(" CRS 0", "").replace("CRS 0 · ", "").replace("CRS 0", "")
	while "  " in s:
		s = s.replace("  ", " ")
	while " · ·" in s:
		s = s.replace(" · ·", " ·")
	return s.strip_edges().trim_suffix("·").strip_edges()


func _record_simple_notice(message: String, is_error: bool) -> void:
	var msg := _sanitize_notice_body(message)
	if msg.is_empty():
		return
	var year := 1936
	if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_current_year"):
		year = LeaderManager.get_current_year()
	var entry := {
		"title": "Error" if is_error else "Notice",
		"body": msg,
		"category": "error" if is_error else "system",
		"year": year,
		"time": Time.get_unix_time_from_system(),
		"always_show": is_error,
	}
	_append_news_history(entry)
	news_posted.emit(entry)


func _toast_is_milestone(panel: PanelContainer, entry: Dictionary) -> bool:
	if panel != null and _node_is_milestone_toast(panel):
		return true
	var title := str(entry.get("title", "")).strip_edges()
	if title == READY_NOTICE_TITLE:
		return true
	var cat := str(entry.get("category", "")).strip_edges().to_lower()
	if cat in [WAR_GOAL_READY_KIND, RESEARCH_COMPLETE_KIND, AGENT_OP_KIND, CONSTRUCTION_COMPLETE_KIND]:
		return true
	var kind := str(entry.get("kind", "")).strip_edges().to_lower()
	if kind in [WAR_GOAL_READY_KIND, RESEARCH_COMPLETE_KIND, AGENT_OP_KIND, CONSTRUCTION_COMPLETE_KIND]:
		return true
	return false


func _simple_toast_is_milestone(message: String, panel: PanelContainer) -> bool:
	if panel != null and _node_is_milestone_toast(panel):
		return true
	var msg := message.strip_edges().to_lower()
	if "justification ready" in msg or "war goal ready" in msg:
		if panel != null:
			panel.set_meta("eoa_milestone_toast", true)
		return true
	return false


func _node_is_milestone_toast(node: Node) -> bool:
	if node == null:
		return false
	if node.has_meta("eoa_milestone_toast") and bool(node.get_meta("eoa_milestone_toast")):
		return true
	if node.has_meta("eoa_justify_ready_toast") and bool(node.get_meta("eoa_justify_ready_toast")):
		return true
	return false


func _arm_toast_timeout(panel: PanelContainer, duration_sec: float) -> void:
	# Bind WeakRef, never the Control itself. A typed PanelContainer callback
	# on a freed toast is Godot "Cannot convert argument 1 from Object to Object".
	if panel == null or not is_instance_valid(panel):
		return
	if duration_sec < 0.0:
		return
	var wr: WeakRef = weakref(panel)
	var tree: SceneTree = get_tree()
	if tree == null:
		return
	var timer: SceneTreeTimer = tree.create_timer(maxf(1.0, duration_sec))
	if timer == null:
		return
	timer.timeout.connect(_on_toast_timer_expired.bind(wr), CONNECT_ONE_SHOT)


func _dismiss_toast(panel: Variant = null) -> void:
	var toast: Object = _toast_object_from_ref(panel)
	if toast == null or not is_instance_valid(toast):
		return
	if toast.has_meta(TOAST_DISMISSING_META) and bool(toast.get_meta(TOAST_DISMISSING_META)):
		return
	toast.set_meta(TOAST_DISMISSING_META, true)
	# Swallow is armed on NoticeClose button_down / poll handle, not here.
	# Dismiss-arm mutants survived: timer / Respond close has no leftover click.
	var vp: Viewport = get_viewport()
	if vp != null:
		vp.set_input_as_handled()
	if toast is Node:
		var node: Node = toast as Node
		var parent: Node = node.get_parent()
		if parent != null:
			# IX-1: child count must drop this frame (queue_free alone spun).
			parent.remove_child(node)
		# Deferred free so the same leftover release cannot pick while the
		# Control is mid-pressed teardown (TipDismiss / BEGIN-1 leftover class).
		call_deferred("_free_notice_toast_node", node)
	_restore_toast_layer_after_ready_notice()


func _guide_card_visible() -> bool:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return false
	var guide := tree.root.get_node_or_null("FirstSessionGuide")
	if guide == null:
		return false
	var card: Variant = guide.get("_card")
	if not (card is CanvasItem):
		return false
	var ci := card as CanvasItem
	return ci.visible and ci.is_visible_in_tree()


func _ready_notice_toast_open() -> bool:
	if _toast_container == null:
		return false
	for c in _toast_container.get_children():
		if c != null and c.has_meta("eoa_justify_ready_toast") and bool(c.get_meta("eoa_justify_ready_toast")):
			return true
	return false


## Ready notice uses layer 119 every time it is shown, guide card or not.
## Other toasts stay on the default layer. Dismiss restores 90.
func _apply_ready_notice_layer(entry: Dictionary) -> void:
	if _toast_layer == null:
		return
	var title := str(entry.get("title", "")).strip_edges()
	var always := bool(entry.get("always_show", false))
	if title == READY_NOTICE_TITLE and always:
		_toast_layer.layer = READY_NOTICE_LAYER
		return
	if not _ready_notice_toast_open():
		_toast_layer.layer = TOAST_LAYER_DEFAULT


func _restore_toast_layer_after_ready_notice() -> void:
	if _toast_layer == null:
		return
	if _ready_notice_toast_open():
		return
	_toast_layer.layer = TOAST_LAYER_DEFAULT


func _user_close_toast(panel_ref: Variant) -> void:
	# User × / poll close only. Timer, trim, and Respond stay on `_dismiss_toast`.
	var toast: Object = _toast_object_from_ref(panel_ref)
	if toast == null or not is_instance_valid(toast):
		return
	if toast.has_meta(TOAST_DISMISSING_META) and bool(toast.get_meta(TOAST_DISMISSING_META)):
		return
	_dismiss_toast(toast)
	_begin_toast_stack_passthrough()


func _save_and_ignore_toast_filters(ctrl: Control) -> void:
	if ctrl == null or not is_instance_valid(ctrl):
		return
	if not ctrl.has_meta(TOAST_PTR_PREV_FILTER_META):
		ctrl.set_meta(TOAST_PTR_PREV_FILTER_META, int(ctrl.mouse_filter))
	ctrl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var kids: Array[Node] = ctrl.get_children()
	var i: int = 0
	while i < kids.size():
		var kid: Node = kids[i]
		if kid is Control:
			_save_and_ignore_toast_filters(kid as Control)
		i += 1


func _restore_toast_filters(ctrl: Control) -> void:
	if ctrl == null or not is_instance_valid(ctrl):
		return
	if ctrl.has_meta(TOAST_PTR_PREV_FILTER_META):
		ctrl.mouse_filter = int(ctrl.get_meta(TOAST_PTR_PREV_FILTER_META))
		ctrl.remove_meta(TOAST_PTR_PREV_FILTER_META)
	var kids: Array[Node] = ctrl.get_children()
	var i: int = 0
	while i < kids.size():
		var kid: Node = kids[i]
		if kid is Control:
			_restore_toast_filters(kid as Control)
		i += 1


func _begin_toast_stack_passthrough() -> void:
	var vp: Viewport = get_viewport()
	if vp != null:
		_toast_ptr_anchor = vp.get_mouse_position()
	_toast_ptr_passthrough = true
	if _toast_container == null:
		return
	var kids: Array[Node] = _toast_container.get_children()
	var i: int = 0
	while i < kids.size():
		var kid: Node = kids[i]
		if kid is Control:
			_save_and_ignore_toast_filters(kid as Control)
		i += 1


func _end_toast_stack_passthrough() -> void:
	if _toast_container != null:
		var kids: Array[Node] = _toast_container.get_children()
		var i: int = 0
		while i < kids.size():
			var kid: Node = kids[i]
			if kid is Control:
				_restore_toast_filters(kid as Control)
			i += 1
	_toast_ptr_passthrough = false


func _tick_toast_stack_passthrough() -> void:
	if not _toast_ptr_passthrough:
		return
	if _toast_container == null or _toast_container.get_child_count() == 0:
		_end_toast_stack_passthrough()
		return
	var vp: Viewport = get_viewport()
	var pos: Vector2 = vp.get_mouse_position() if vp != null else Vector2.ZERO
	if pos.distance_to(_toast_ptr_anchor) >= TOAST_PTR_MOVE_PX:
		_end_toast_stack_passthrough()


func _toast_object_from_ref(panel: Variant) -> Object:
	if panel == null:
		return null
	if panel is WeakRef:
		var got: Variant = (panel as WeakRef).get_ref()
		if got is Object:
			return got as Object
		return null
	if panel is Object:
		return panel as Object
	return null


func _on_toast_timer_expired(panel: Variant = null) -> void:
	# Variant / WeakRef: a freed Control cannot convert into typed PanelContainer.
	if panel == null:
		return
	var toast: Object = _toast_object_from_ref(panel)
	if toast == null or not is_instance_valid(toast):
		return
	_dismiss_toast(toast)


func _on_retirement_offered(leader_id: String) -> void:
	if leader_id.is_empty():
		return
	if _campaign_end_blocks_popups():
		return
	if leader_id not in _retirement_queue:
		_retirement_queue.append(leader_id)
	_try_show_next_retirement()


func _try_show_next_retirement() -> void:
	if _campaign_end_blocks_popups():
		_retirement_queue.clear()
		return
	if _active_retirement_popup != null and is_instance_valid(_active_retirement_popup):
		return
	if _retirement_queue.is_empty():
		return

	var next_id: String = _retirement_queue[0]
	_retirement_queue.remove_at(0)
	var popup := RetirementOfferPopup.open_for_leader(next_id)
	if popup == null:
		return
	_active_retirement_popup = popup
	popup.retirement_completed.connect(_on_retirement_popup_completed)


func _on_retirement_popup_completed(resolved_leader_id: String, outcome: String) -> void:
	_active_retirement_popup = null
	var leader_name := _leader_display_name(resolved_leader_id)

	match outcome:
		"honors", "retired_anyway":
			post_news(
				"%s Retires" % leader_name,
				"%s has retired with honors. The nation gains prestige."
				% leader_name,
				"retirement",
			)
		"stayed":
			post_news(
				"%s Stays in Command" % leader_name,
				"\"Your country still needs you…\" %s will remain for one more year."
				% leader_name,
				"retirement",
			)
	_try_show_next_retirement()
	_try_show_next_replacement()


func _on_leader_replacement_needed(request: Dictionary) -> void:
	# Only player countries emit this signal (AI vacancies auto-resolve in LeaderManager).
	if _campaign_end_blocks_popups():
		return
	var request_id := str(request.get("request_id", ""))
	var country_tag := str(request.get("country_tag", ""))
	if request_id.is_empty() or not LeaderManager.is_player_country(country_tag):
		return
	if request_id not in _replacement_queue:
		_replacement_queue.append(request_id)
	_try_show_next_replacement()


func _try_show_next_replacement() -> void:
	if _campaign_end_blocks_popups():
		_replacement_queue.clear()
		return
	if DisplayServer.get_name() == "headless":
		return
	if _active_retirement_popup != null and is_instance_valid(_active_retirement_popup):
		return
	if _active_replacement_popup != null and is_instance_valid(_active_replacement_popup):
		return
	if _replacement_queue.is_empty():
		return

	var next_id: String = _replacement_queue[0]
	_replacement_queue.remove_at(0)
	if LeaderManager.get_leader_replacement_request(next_id).is_empty():
		_try_show_next_replacement()
		return

	var popup := LeaderReplacementPickerPopup.open_for_request(next_id)
	if popup == null:
		return
	_active_replacement_popup = popup
	popup.replacement_completed.connect(_on_replacement_popup_completed)


func _on_replacement_popup_completed(
	request: Dictionary,
	new_leader_id: String,
	left_vacant: bool,
) -> void:
	_active_replacement_popup = null
	var vacancy_label := str(request.get("target_label", "command"))
	if left_vacant:
		post_news(
			"Command Vacant",
			"%s remains without a permanent commander for now." % vacancy_label,
			"military",
		)
	elif not new_leader_id.is_empty():
		var new_name := _leader_display_name(new_leader_id)
		post_news(
			"New Commander Assigned",
			"%s now leads %s." % [new_name, vacancy_label],
			"military",
		)
	_try_show_next_replacement()


func _on_leader_died(leader_id: String, cause: String) -> void:
	var leader_name := _leader_display_name(leader_id)
	var cause_text := cause.replace("_", " ")
	post_news(
		"%s Killed in Action" % leader_name if cause != "natural" else "%s Has Died" % leader_name,
		"%s is no longer with us (%s)." % [leader_name, cause_text],
		"death",
	)


func _on_leader_captured(leader_id: String, cause: String) -> void:
	var leader_name := _leader_display_name(leader_id)
	post_news(
		"%s Captured" % leader_name,
		"%s has been captured (%s)." % [leader_name, cause.replace("_", " ")],
		"capture",
	)


func _on_leader_introduced(leader_id: String) -> void:
	if _campaign_end_blocks_popups():
		return
	var leader_name := _leader_display_name(leader_id)
	post_news(
		"New Commander: %s" % leader_name,
		"%s has entered national command in %d."
		% [leader_name, LeaderManager.get_current_year()],
		"intro",
	)


func _on_officer_training_quality_notice(
	country_tag: String,
	message: String,
	severity: String,
) -> void:
	var title := "Officer Training — %s" % country_tag
	var category := "training"
	match severity:
		"success":
			title = "Training Excellence — %s" % country_tag
			category = "training_success"
		"warning":
			title = "Training Warning — %s" % country_tag
			category = "training_warning"
		"critical":
			title = "Training Crisis — %s" % country_tag
			category = "training_critical"
	post_news(title, message, category)


func _leader_display_name(leader_id: String) -> String:
	var summary := LeaderManager.get_leader_summary(leader_id)
	if summary.is_empty():
		return leader_id
	return str(summary.get("name", leader_id))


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


func arm_notice_close_release_swallow(pending_press: bool = false) -> void:
	var mr: Node = _map_renderer_for_close()
	if mr != null and mr.has_method("arm_ui_close_release_swallow"):
		mr.call("arm_ui_close_release_swallow", pending_press)


func _on_notice_close_button_down() -> void:
	# Real press reached the Control — do not also poll-close on this hold.
	# Arm here: leftover after overlay free picks Köln if this is disconnected
	# (M7b). Poll is held off on this same down.
	_notice_ptr_poll_held = true
	arm_notice_close_release_swallow()


func _free_notice_toast_node(node: Node) -> void:
	if node == null or not is_instance_valid(node):
		return
	var parent: Node = node.get_parent()
	if parent != null:
		parent.remove_child(node)
	node.queue_free()


func notice_close_button() -> Button:
	var tree: SceneTree = get_tree()
	if tree != null:
		for n in tree.get_nodes_in_group(NOTICE_CLOSE_GROUP):
			if n == null or not is_instance_valid(n) or not (n is Button):
				continue
			var grouped: Button = n as Button
			if grouped.name != "NoticeClose":
				continue
			if grouped.visible and grouped.is_visible_in_tree():
				if grouped.mouse_filter == Control.MOUSE_FILTER_IGNORE:
					continue
				return grouped
	if _toast_container == null:
		return null
	var fallback: Button = _toast_container.find_child("NoticeClose", true, false) as Button
	if fallback != null and fallback.mouse_filter == Control.MOUSE_FILTER_IGNORE:
		return null
	return fallback


func handle_live_close_pointer(event: InputEvent = null) -> String:
	# Poll / event backup when computerUse never delivers button_down.
	var btn: Button = notice_close_button()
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
	if event != null and not over:
		return "miss"
	if event == null and not over:
		return "miss"
	arm_notice_close_release_swallow(event == null)
	var panel: Node = btn
	while panel != null and not (panel is PanelContainer):
		panel = panel.get_parent()
	if panel != null:
		_user_close_toast(panel)
	return "close"


func _os_left_button_held() -> bool:
	if Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		return true
	if DisplayServer.get_name() == "headless" or OS.has_feature("dedicated_server"):
		return false
	return (int(DisplayServer.mouse_get_button_state()) & int(MOUSE_BUTTON_MASK_LEFT)) != 0


func _poll_notice_close_just_pressed() -> bool:
	var held: bool = _os_left_button_held()
	if held:
		if _notice_ptr_poll_held:
			return false
		_notice_ptr_poll_held = true
		return true
	_notice_ptr_poll_held = false
	return false


func _input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		_tick_toast_stack_passthrough()


func _process(_delta: float) -> void:
	_tick_toast_stack_passthrough()
	if _poll_notice_close_just_pressed():
		handle_live_close_pointer(null)
