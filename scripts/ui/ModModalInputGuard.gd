class_name ModModalInputGuard
extends RefCounted

## While a mods modal is up, LivingTitleBoot must not start the campaign
## from window_input / _input (GUI mouse filters do not stop those paths).
## Refcounted so the notice can close under the conflict screen.

const META := "eoa_mod_modal_saved_input"

static var _holds: int = 0
static var _tree: SceneTree = null
static var _node_added_cb: Callable = Callable()
static var _muted_boots: Array[Node] = []
static var _muted_game: Array = []
static var _released_frame: int = -100
const GAME_META := "eoa_mod_modal_saved_game_input"
const GAME_GROUPS := ["map_renderer", "camera_controller", "top_info_bar"]
const GAME_SCRIPTS := [
	"res://scripts/map/MapRenderer.gd",
	"res://scripts/map/CameraController.gd",
	"res://scripts/ui/TopInfoBar.gd",
]


static func acquire(from: Node) -> void:
	_holds += 1
	if _holds == 1:
		_tree = from.get_tree() if from != null and is_instance_valid(from) else null
		_node_added_cb = Callable(ModModalInputGuard, "_on_node_added")
		if _tree != null and not _tree.node_added.is_connected(_node_added_cb):
			_tree.node_added.connect(_node_added_cb)
		_apply(from)


static func release(from: Node) -> void:
	if _holds <= 0:
		return
	_holds -= 1
	if _holds == 0:
		_released_frame = int(Engine.get_process_frames())
		_restore(from)
		if _tree != null and _node_added_cb.is_valid() and _tree.node_added.is_connected(_node_added_cb):
			_tree.node_added.disconnect(_node_added_cb)
		_tree = null
		_node_added_cb = Callable()
		_muted_boots.clear()


static func reset_for_test() -> void:
	# Restore every muted title and game node before dropping the saved state.
	_restore(null)
	_released_frame = -100
	if _tree != null and _node_added_cb.is_valid() and _tree.node_added.is_connected(_node_added_cb):
		_tree.node_added.disconnect(_node_added_cb)
	_holds = 0
	_tree = null
	_node_added_cb = Callable()
	_muted_boots.clear()


static func is_held() -> bool:
	return _holds > 0


## Title actions (including TestRunner's backup polling) must ignore input
## while a mods modal is open, and on the frame the closing input dismissed it.
static func blocks_title_input() -> bool:
	return _holds > 0 or int(Engine.get_process_frames()) == _released_frame


static func _boots(from: Node) -> Array:
	var out: Array = []
	if from == null or not is_instance_valid(from) or not from.is_inside_tree():
		return out
	var tree := from.get_tree()
	if tree == null or tree.root == null:
		return out
	for n in tree.root.find_children("LivingTitleBoot*", "", true, false):
		if is_instance_valid(n):
			out.append(n)
	return out


static func _apply(from: Node) -> void:
	for boot in _boots(from):
		_mute_boot(boot)
	if _tree != null:
		for group_name in GAME_GROUPS:
			for n in _tree.get_nodes_in_group(group_name):
				_mute_game(n)


static func _on_node_added(node: Node) -> void:
	if _holds <= 0 or node == null or not is_instance_valid(node):
		return
	if not str(node.name).begins_with("LivingTitleBoot"):
		var scr: Script = node.get_script() as Script
		if scr != null and GAME_SCRIPTS.has(scr.resource_path):
			Callable(ModModalInputGuard, "_deferred_mute_game").call_deferred(node)
		return
	# node_added fires before the boot's _ready; defer until its window_input
	# connection and polling setup have completed.
	if _tree != null:
		Callable(ModModalInputGuard, "_deferred_mute_boot").call_deferred(node)


static func _deferred_mute_game(node: Node) -> void:
	if _holds <= 0 or not is_instance_valid(node) or node.is_queued_for_deletion():
		return
	_mute_game(node)


## Mute map, camera and top-bar input without touching MapRenderer.gd.
static func _mute_game(node: Node) -> void:
	if not is_instance_valid(node) or node.has_meta(GAME_META):
		return
	var saved := {
		"input": node.is_processing_input(),
		"unhandled": node.is_processing_unhandled_input(),
		"unhandled_key": node.is_processing_unhandled_key_input(),
		"shortcut": node.is_processing_shortcut_input(),
	}
	node.set_meta(GAME_META, saved)
	node.set_process_input(false)
	node.set_process_unhandled_input(false)
	node.set_process_unhandled_key_input(false)
	node.set_process_shortcut_input(false)
	_muted_game.append(node)


static func _deferred_mute_boot(boot: Node) -> void:
	if _holds <= 0 or not is_instance_valid(boot) or boot.is_queued_for_deletion() or not boot.is_inside_tree():
		return
	_mute_boot(boot)
	var modal := boot.get_tree().root.get_node_or_null("ModsPostLoadNotice")
	if modal != null and is_instance_valid(modal) and modal.has_method("_take_focus"):
		modal.call_deferred("_take_focus")


static func _mute_boot(boot: Node) -> void:
	if not is_instance_valid(boot) or boot.has_meta(META):
		return
	var saved: Dictionary = {
		"process_mode": boot.process_mode,
		"process": boot.is_processing(),
		"input": boot.is_processing_input(),
		"unhandled": boot.is_processing_unhandled_input(),
		"unhandled_key": boot.is_processing_unhandled_key_input(),
		"shortcut": boot.is_processing_shortcut_input(),
		"window_callables": [],
	}
	boot.process_mode = Node.PROCESS_MODE_DISABLED
	boot.set_process(false)
	boot.set_process_input(false)
	boot.set_process_unhandled_input(false)
	boot.set_process_unhandled_key_input(false)
	boot.set_process_shortcut_input(false)
	var win: Window = boot.get_window()
	if win != null:
		var kept: Array = []
		for c in win.window_input.get_connections():
			var cb: Callable = c["callable"]
			if cb.get_object() == boot:
				if win.window_input.is_connected(cb):
					win.window_input.disconnect(cb)
				kept.append(cb)
		saved["window_callables"] = kept
	boot.set_meta(META, saved)
	_muted_boots.append(boot)


static func _restore_game() -> void:
	for node in _muted_game:
		if not is_instance_valid(node) or not node.has_meta(GAME_META):
			continue
		var saved: Dictionary = node.get_meta(GAME_META)
		node.remove_meta(GAME_META)
		node.set_process_input(bool(saved.get("input", false)))
		node.set_process_unhandled_input(bool(saved.get("unhandled", false)))
		node.set_process_unhandled_key_input(bool(saved.get("unhandled_key", false)))
		node.set_process_shortcut_input(bool(saved.get("shortcut", false)))
	_muted_game.clear()


## The press that closed the modal may still be held on the next frame.
## Mark it as already seen so polling waits for a release.
static func _prime_closing_latches(boot: Node) -> void:
	var begin_held := (
		Input.is_key_pressed(KEY_ENTER) or Input.is_physical_key_pressed(KEY_ENTER)
		or Input.is_key_pressed(KEY_KP_ENTER) or Input.is_physical_key_pressed(KEY_KP_ENTER)
		or Input.is_key_pressed(KEY_SPACE) or Input.is_physical_key_pressed(KEY_SPACE)
		or (InputMap.has_action("ui_accept") and Input.is_action_pressed("ui_accept"))
	)
	var esc_held := Input.is_key_pressed(KEY_ESCAPE) or Input.is_physical_key_pressed(KEY_ESCAPE) 		or (InputMap.has_action("ui_cancel") and Input.is_action_pressed("ui_cancel"))
	var ptr_held := Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT)
	if not ptr_held and boot.has_method("os_left_button_held"):
		ptr_held = bool(boot.call("os_left_button_held"))
	var parent := boot.get_parent()
	if begin_held:
		if "_begin_key_poll_held" in boot:
			boot.set("_begin_key_poll_held", true)
		if parent != null:
			parent.set_meta("eoa_title_begin_key_held", true)
	if esc_held:
		if "_esc_poll_held" in boot:
			boot.set("_esc_poll_held", true)
		if parent != null:
			parent.set_meta("eoa_title_esc_held", true)
	if ptr_held:
		if "_ptr_poll_held" in boot:
			boot.set("_ptr_poll_held", true)
		if parent != null:
			parent.set_meta("eoa_title_ptr_held", true)


static func _restore(from: Node) -> void:
	_restore_game()
	for boot in _muted_boots:
		if not is_instance_valid(boot) or not boot.has_meta(META):
			continue
		var saved_v: Variant = boot.get_meta(META)
		boot.remove_meta(META)
		if typeof(saved_v) != TYPE_DICTIONARY:
			continue
		var saved: Dictionary = saved_v
		_prime_closing_latches(boot)
		boot.process_mode = int(saved.get("process_mode", Node.PROCESS_MODE_INHERIT))
		boot.set_process(saved.get("process", true) == true)
		boot.set_process_input(saved.get("input", true) == true)
		boot.set_process_unhandled_input(saved.get("unhandled", true) == true)
		boot.set_process_unhandled_key_input(saved.get("unhandled_key", true) == true)
		boot.set_process_shortcut_input(saved.get("shortcut", false) == true)
		var win: Window = boot.get_window()
		var cbs: Variant = saved.get("window_callables", [])
		if win != null and typeof(cbs) == TYPE_ARRAY:
			for cb_v in cbs as Array:
				if typeof(cb_v) != TYPE_CALLABLE:
					continue
				var cb: Callable = cb_v
				if cb.is_valid() and not win.window_input.is_connected(cb):
					win.window_input.connect(cb)
