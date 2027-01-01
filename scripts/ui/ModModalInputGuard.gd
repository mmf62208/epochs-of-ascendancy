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
		_restore(from)
		if _tree != null and _node_added_cb.is_valid() and _tree.node_added.is_connected(_node_added_cb):
			_tree.node_added.disconnect(_node_added_cb)
		_tree = null
		_node_added_cb = Callable()
		_muted_boots.clear()


static func reset_for_test() -> void:
	if _tree != null and _node_added_cb.is_valid() and _tree.node_added.is_connected(_node_added_cb):
		_tree.node_added.disconnect(_node_added_cb)
	_holds = 0
	_tree = null
	_node_added_cb = Callable()
	_muted_boots.clear()


static func is_held() -> bool:
	return _holds > 0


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


static func _on_node_added(node: Node) -> void:
	if _holds <= 0 or node == null or not is_instance_valid(node):
		return
	if not str(node.name).begins_with("LivingTitleBoot"):
		return
	# node_added fires before the boot's _ready; defer until its window_input
	# connection and polling setup have completed.
	if _tree != null:
		Callable(ModModalInputGuard, "_deferred_mute_boot").call_deferred(node)


static func _deferred_mute_boot(boot: Node) -> void:
	if _holds <= 0 or not is_instance_valid(boot) or boot.is_queued_for_deletion():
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


static func _restore(from: Node) -> void:
	for boot in _muted_boots:
		if not is_instance_valid(boot) or not boot.has_meta(META):
			continue
		var saved_v: Variant = boot.get_meta(META)
		boot.remove_meta(META)
		if typeof(saved_v) != TYPE_DICTIONARY:
			continue
		var saved: Dictionary = saved_v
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
