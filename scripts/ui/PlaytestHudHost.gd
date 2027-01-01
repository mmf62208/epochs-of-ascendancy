# scripts/ui/PlaytestHudHost.gd
## Mounts Notification Log, Settings inject, Province construction, and hint
## layout without editing MainMenu / MapRenderer / FirstSessionGuide.
class_name PlaytestHudHost
extends Node

const HINT_PERIOD_SEC := 0.12
const MODS_NOTICE_SCRIPT := "res://scripts/ui/ModsPostLoadNotice.gd"
const WINDOW_SYNC_PERIOD_SEC := 0.2

var log_panel: Node
var _hint_accum: float = 0.0
var _window_sync_last_ms: int = -1
var _scale_connected: bool = false
var _mods_notice_tried: bool = false


func _ready() -> void:
	name = "PlaytestHudHost"
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process_input(true)
	add_to_group("eoa_ui_scale")
	add_to_group("eoa_ui_text_scale")
	var log_script: GDScript = load("res://scripts/ui/NotificationLogPanel.gd") as GDScript
	if log_script != null:
		log_panel = log_script.new()
		log_panel.name = "NotificationLogPanel"
		add_child(log_panel)
	var mount_script: GDScript = load("res://scripts/ui/ProvinceHudMount.gd") as GDScript
	if mount_script != null:
		var mount: Node = mount_script.new()
		mount.name = "ProvinceHudMount"
		add_child(mount)
	var tree := get_tree()
	if tree != null and not tree.node_added.is_connected(_on_node_added):
		tree.node_added.connect(_on_node_added)
	call_deferred("_inject_settings")
	call_deferred("_apply_ui_scale_if_live")
	call_deferred("_apply_layouts")
	set_process(true)


func toggle_log() -> void:
	if log_panel != null and log_panel.has_method("toggle_log"):
		log_panel.call("toggle_log")


func open_log() -> void:
	if log_panel != null and log_panel.has_method("open_log"):
		log_panel.call("open_log")


func close_log() -> void:
	if log_panel != null and log_panel.has_method("close_log"):
		log_panel.call("close_log")


func is_log_open() -> bool:
	if log_panel != null and log_panel.has_method("is_log_open"):
		return bool(log_panel.call("is_log_open"))
	return false


func on_ui_scale_changed(_factor: float) -> void:
	_apply_layouts()


func on_ui_text_scale_changed(_scale: float) -> void:
	ProvinceConstructionReadability.polish_from(self)
	_apply_layouts()


func _on_node_added(n: Node) -> void:
	if n == null:
		return
	var nm := str(n.name)
	if nm == "SettingsPin" or nm == "AudioSettings" or nm == "GameActionsScroll" or nm == "MainMenu":
		call_deferred("_inject_settings")
	if (
		nm == "FirstSessionTipStrip"
		or nm == "MarchSelectHint"
		or nm == "PlayNextHookChip"
		or nm == "MapModeToolbar"
		or nm == "TutorialCard"
		or nm == "InfoPanel"
		or nm == "UnitDetailPopup"
		or nm == "MapMinimap"
		or nm == "SpecialSitesContainer"
		or nm == "ConstructionBonusLabel"
	):
		call_deferred("_apply_layouts")


func _inject_settings() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	NotificationSettingsMount.ensure_in_pause_scroll(tree)
	var mods_script: GDScript = load("res://scripts/ui/ModsSettingsMount.gd") as GDScript
	if mods_script != null:
		var mount: RefCounted = mods_script.new()
		mount.call("ensure_in_pause_scroll", tree)
	_bind_mods_save_mismatch(tree)
	UiScaleSettings.attach_from_tree(tree)
	UiTextScale.attach_from_tree(tree)


func _apply_ui_scale_if_live() -> void:
	# Headless SceneTree tests own the viewport (T14 4K TopInfoBar, 1280 clamps).
	# Graphical play live-applies Auto / presets and follows window resizes.
	if DisplayServer.get_name() == "headless":
		return
	UiScaleSettings.apply_to_current_window()
	var tree := get_tree()
	if tree == null or tree.root == null or _scale_connected:
		return
	if tree.root.has_signal("size_changed") and not tree.root.size_changed.is_connected(_on_root_resized):
		tree.root.size_changed.connect(_on_root_resized)
		_scale_connected = true


func _on_root_resized() -> void:
	if DisplayServer.get_name() == "headless":
		return
	UiScaleSettings.apply_to_current_window()
	_apply_layouts()


func _apply_hints() -> void:
	HudHintLayout.apply_from(self)


func _apply_layouts() -> void:
	HudHintLayout.apply_from(self)
	HudBottomLayout.apply_from(self)
	ProvinceConstructionReadability.polish_from(self)
	# Readability can copy a stale Roma invest tooltip onto LabelInvestStatus.
	# Re-run inspector polish AFTER that so sea / foreign never keep it.
	ProvinceInspectorPolish.apply_from_tree(get_tree())
	_place_war_progress()


func _place_war_progress() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	var bar := tree.root.find_child("TopInfoBar", true, false)
	if bar != null and bar.has_method("_place_meter_overlays"):
		bar.call("_place_meter_overlays")
	elif bar != null and bar.has_method("_refresh_war_progress"):
		var tag := ""
		if typeof(LeaderManager) != TYPE_NIL and LeaderManager.has_method("get_player_country_tag"):
			tag = str(LeaderManager.get_player_country_tag())
		bar.call("_refresh_war_progress", tag)


func _input(event: InputEvent) -> void:
	# HUD-side Search unfocus: map clicks must not leave LineEdit focused so
	# WASD camera pan works without Esc. Do not edit scripts/map/.
	if not (event is InputEventMouseButton):
		return
	var mb: InputEventMouseButton = event
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	var search := _find_map_search()
	if search != null and search.has_method("release_focus_if_click_outside"):
		search.call("release_focus_if_click_outside", mb.global_position)


func _find_map_search() -> Node:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return null
	var n := tree.root.find_child("MapProvinceSearch", true, false)
	if n != null:
		return n
	return tree.root.find_child("SearchLineEdit", true, false)


## Poll about five times a second. Use wall clock: Godot shortens _process delta
## when frames are slow and exceed the maximum number of physics steps.
func advance_window_sync_timer(_delta: float = 0.0, now_ms: int = -1) -> bool:
	var now := Time.get_ticks_msec() if now_ms < 0 else now_ms
	if _window_sync_last_ms < 0:
		_window_sync_last_ms = now
		return false
	if now - _window_sync_last_ms < int(WINDOW_SYNC_PERIOD_SEC * 1000.0):
		return false
	_window_sync_last_ms = now
	return true


func _process(delta: float) -> void:
	if DisplayServer.get_name() != "headless" and advance_window_sync_timer(delta):
		UiScaleSettings.sync_window_to_display(get_tree().root as Window)
	_hint_accum += delta
	if not _mods_notice_tried:
		_try_mods_post_load_notice()
	if _hint_accum < HINT_PERIOD_SEC:
		return
	_hint_accum = 0.0
	_apply_layouts()


func _try_mods_post_load_notice() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	if _loading_screen_visible(tree):
		return
	if not ModManager.post_load_should_notify():
		_mods_notice_tried = true
		return
	var existing := tree.root.get_node_or_null("ModsPostLoadNotice")
	if existing != null and is_instance_valid(existing) and not existing.is_queued_for_deletion():
		_mods_notice_tried = true
		return
	var script_path := _mods_notice_script_path()
	if script_path.is_empty() or not ResourceLoader.exists(script_path):
		return
	var notice_script: GDScript = load(script_path) as GDScript
	if notice_script == null:
		return
	var notice: Node = notice_script.new()
	if notice == null:
		return
	notice.name = "ModsPostLoadNotice"
	tree.root.add_child(notice)
	if not is_instance_valid(notice) or notice.is_queued_for_deletion():
		return
	_mods_notice_tried = true


func _mods_notice_script_path() -> String:
	if has_meta("eoa_test_notice_script_path"):
		return str(get_meta("eoa_test_notice_script_path"))
	return MODS_NOTICE_SCRIPT


func _bind_mods_save_mismatch(tree: SceneTree) -> void:
	if tree == null or tree.root == null:
		return
	var sl: Node = tree.root.get_node_or_null("/root/SaveLoadManager")
	if sl == null or not sl.has_signal("mods_setup_mismatch"):
		return
	if not sl.mods_setup_mismatch.is_connected(_on_mods_save_mismatch):
		sl.mods_setup_mismatch.connect(_on_mods_save_mismatch)


func _on_mods_save_mismatch(_warning: String) -> void:
	_mods_notice_tried = false


func _loading_screen_visible(tree: SceneTree) -> bool:
	for n in tree.get_nodes_in_group("loading_screen"):
		if n is CanvasLayer and (n as CanvasLayer).visible:
			return true
		if n is CanvasItem and (n as CanvasItem).visible:
			return true
	return false
