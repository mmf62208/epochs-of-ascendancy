class_name ModModalInputGuard
extends RefCounted

## While a mods modal is up, LivingTitleBoot must not start the campaign
## from window_input / _input (GUI mouse filters do not stop those paths).
## Refcounted so the notice can close under the conflict screen.

const META := "eoa_mod_modal_saved_input"

static var _holds: int = 0


static func acquire(from: Node) -> void:
	_holds += 1
	if _holds == 1:
		_apply(from)


static func release(from: Node) -> void:
	if _holds <= 0:
		return
	_holds -= 1
	if _holds == 0:
		_restore(from)


static func reset_for_test() -> void:
	_holds = 0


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
		if not is_instance_valid(boot):
			continue
		var saved: Dictionary = {
			"input": boot.is_processing_input(),
			"unhandled": boot.is_processing_unhandled_input(),
			"unhandled_key": boot.is_processing_unhandled_key_input(),
			"shortcut": boot.is_processing_shortcut_input(),
			"window_callables": [],
		}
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


static func _restore(from: Node) -> void:
	for boot in _boots(from):
		if not is_instance_valid(boot) or not boot.has_meta(META):
			continue
		var saved_v: Variant = boot.get_meta(META)
		boot.remove_meta(META)
		if typeof(saved_v) != TYPE_DICTIONARY:
			continue
		var saved: Dictionary = saved_v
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
