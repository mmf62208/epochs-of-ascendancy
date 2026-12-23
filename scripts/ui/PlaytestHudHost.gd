# scripts/ui/PlaytestHudHost.gd
## Mounts Notification Log, Settings inject, Province construction, and hint
## layout without editing MainMenu / MapRenderer / FirstSessionGuide.
class_name PlaytestHudHost
extends Node

const HINT_PERIOD_SEC := 0.12

var log_panel: Node
var _hint_accum: float = 0.0


func _ready() -> void:
	name = "PlaytestHudHost"
	process_mode = Node.PROCESS_MODE_ALWAYS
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


func _on_node_added(n: Node) -> void:
	if n == null:
		return
	var nm := str(n.name)
	if nm == "SettingsPin" or nm == "AudioSettings" or nm == "GameActionsScroll" or nm == "MainMenu":
		call_deferred("_inject_settings")
	if nm == "FirstSessionTipStrip" or nm == "MarchSelectHint" or nm == "PlayNextHookChip" or nm == "MapModeToolbar" or nm == "TutorialCard":
		call_deferred("_apply_hints")


func _inject_settings() -> void:
	var tree := get_tree()
	if tree == null or tree.root == null:
		return
	NotificationSettingsMount.ensure_in_pause_scroll(tree)


func _apply_hints() -> void:
	HudHintLayout.apply_from(self)


func _process(delta: float) -> void:
	_hint_accum += delta
	if _hint_accum < HINT_PERIOD_SEC:
		return
	_hint_accum = 0.0
	HudHintLayout.apply_from(self)
