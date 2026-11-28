extends SceneTree

## DR-1 LOAD-POLISH. Non-editor launches replace Godot's " (DEBUG)" suffix.
## Editor launches leave the OS title alone (helper returns empty).
## Fails on e82c5275: TestRunner has no player_window_title helper.
## This headless editor binary must not call window_set_title.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessDr1TitleTest.gd

var _failures: int = 0


func _init() -> void:
	call_deferred("_run")


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessDr1TitleTest: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessDr1TitleTest: ", msg)


func _run() -> void:
	var cfg := str(ProjectSettings.get_setting("application/config/name", ""))
	if cfg != "Epochs-of-Ascendancy":
		_fail("application/config/name is %s" % cfg)
	else:
		_pass("config/name stays Epochs-of-Ascendancy")
	var src := ""
	if FileAccess.file_exists("res://scripts/core/TestRunner.gd"):
		src = FileAccess.get_file_as_string("res://scripts/core/TestRunner.gd")
	if src.find("static func player_window_title") < 0 or src.find("static func apply_player_window_title") < 0:
		_fail("TestRunner player window title helper missing")
		_finish()
		return
	var scr := load("res://scripts/core/TestRunner.gd") as GDScript
	if scr == null:
		_fail("TestRunner script did not load")
		_finish()
		return
	var plain := str(scr.call("player_window_title", false))
	var editor_title := str(scr.call("player_window_title", true))
	print("DR1_TITLE non_editor=%s editor_helper=%s" % [plain, editor_title])
	if plain != "Epochs of Ascendancy" or plain.find("(DEBUG)") >= 0:
		_fail("non-editor title is '%s'" % plain)
	elif editor_title != "":
		_fail("editor helper returned '%s' (must leave the OS title alone)" % editor_title)
	else:
		_pass("helper strips (DEBUG) for non-editor and leaves editor alone")
	# This Godot build has window_set_title and no window_get_title.
	# The helper return value is the headless assert: editor/headless must
	# return empty (no DisplayServer write). A non-editor launch returns the
	# player title, which has no "(DEBUG)" suffix.
	var applied := str(scr.call("apply_player_window_title"))
	var editor_bin := OS.has_feature("editor")
	var headless := DisplayServer.get_name() == "headless"
	print("DR1_TITLE apply=%s editor=%s headless=%s" % [applied, str(editor_bin), str(headless)])
	if editor_bin or headless:
		if applied != "":
			_fail("editor/headless apply returned '%s' (must not set a title)" % applied)
		else:
			_pass("editor/headless apply leaves the OS title alone")
	elif applied.find("(DEBUG)") >= 0 or applied != "Epochs of Ascendancy":
		_fail("non-editor apply returned '%s'" % applied)
	else:
		_pass("non-editor apply returns Epochs of Ascendancy")
	_finish()


func _finish() -> void:
	var ok := _failures == 0
	print("HeadlessDr1TitleTest: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessDr1TitleTest: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)
