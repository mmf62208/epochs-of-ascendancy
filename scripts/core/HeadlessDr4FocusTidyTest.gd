extends SceneTree

## DR-4 focus tidy. Unknown apply_focus warns once, returns false, registers nothing.
## The 1936 Focus stub lives on TopInfoBar.open_living_surface (banned). Not relabeled here.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessDr4FocusTidyTest.gd

var _failures: int = 0


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	_run()
	var ok := _failures == 0
	print("HeadlessDr4FocusTidyTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDr4FocusTidyTest: RESULT=", "PASS" if ok else "FAIL")
	print("FOCUS_STUB host=scripts/ui/TopInfoBar.gd open_living_surface skipped")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDr4FocusTidyTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDr4FocusTidyTest: ", msg)


func _run() -> void:
	var pm := get_root().get_node_or_null("ProductionManager")
	if pm == null or not pm.has_method("apply_focus") or not pm.has_method("get_active_modifier_ids"):
		_fail("ProductionManager apply_focus missing")
		return
	var before: Array = pm.call("get_active_modifier_ids")
	var first: bool = bool(pm.call("apply_focus", "industrial_effort"))
	var second: bool = bool(pm.call("apply_focus", "industrial_effort"))
	var after: Array = pm.call("get_active_modifier_ids")
	print("DR4_FOCUS first=%s second=%s before=%d after=%d" % [str(first), str(second), before.size(), after.size()])
	if first or second:
		_fail("apply_focus(industrial_effort) returned true")
	else:
		_pass("unknown focus returns false both times")
	if not pm.has_method("focus_warning_count"):
		_fail("unknown focus is not deduped (focus_warning_count missing)")
	else:
		var n := int(pm.call("focus_warning_count", "industrial_effort"))
		print("DR4_FOCUS warn_count=%d" % n)
		if n != 1:
			_fail("unknown focus warn count want 1 got %d" % n)
		else:
			_pass("unknown focus warned once")
	var registered := false
	for id_v in after:
		var id := str(id_v)
		if id == "industrial_effort" or id.find("industrial_effort") >= 0:
			registered = true
	if registered or before.size() != after.size():
		_fail("unknown focus registered a modifier before=%s after=%s" % [str(before), str(after)])
	else:
		_pass("unknown focus registered nothing")
