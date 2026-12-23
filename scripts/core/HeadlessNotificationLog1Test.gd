extends SceneTree

## NOTIFY-LOG-1: toast filter, doubled duration, settings, HUD log drawer.
## Does not load WorldMap / 3520 polygons.
##
##   XDG_DATA_HOME=$(mktemp -d) XDG_CONFIG_HOME=$(mktemp -d) XDG_CACHE_HOME=$(mktemp -d) \
##     tools/run_godot.sh --headless --path . \
##     -s res://scripts/core/HeadlessNotificationLog1Test.gd

const SRC_LEADER := "res://scripts/ui/LeaderEventUI.gd"
const SRC_BAR := "res://scripts/ui/TopInfoBar.gd"
const SRC_FILTER := "res://scripts/ui/NotificationFilter.gd"
const SRC_PREFS := "res://scripts/ui/NotificationPreferences.gd"
const FORBIDDEN: PackedStringArray = [
	"res://scripts/map/MapRenderer.gd",
	"res://scripts/ui/tutorial/FirstSessionGuide.gd",
	"res://scripts/ui/MainMenu.gd",
	"res://scripts/map/MapViewInput.gd",
]

var _failures: int = 0


func _init() -> void:
	call_deferred("_start")


func _start() -> void:
	await _run()
	var ok := _failures == 0
	print("HeadlessNotificationLog1Test: ", "PASS" if ok else "FAIL", " (failures=", _failures, ")")
	print("HeadlessNotificationLog1Test: RESULT=", "PASS" if ok else "FAIL")
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if ok else 1)


func _fail(msg: String) -> void:
	_failures += 1
	print("  [FAIL] HeadlessNotificationLog1Test: ", msg)


func _pass(msg: String) -> void:
	print("  [PASS] HeadlessNotificationLog1Test: ", msg)


func _read(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return ""
	var txt := f.get_as_text()
	f.close()
	return txt


func _run() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 800))
	if root != null:
		root.size = Vector2i(1280, 800)
	_test_source_needles()
	_test_filter()
	_test_prefs()
	_test_history_and_log()
	_test_settings_mount()
	await _test_pause_settings_reachable()
	await process_frame


func _test_source_needles() -> void:
	var leader := _read(SRC_LEADER)
	if "TOAST_DURATION_SEC := 12.0" not in leader:
		_fail("LeaderEventUI default toast duration is not 12s")
	else:
		_pass("LeaderEventUI TOAST_DURATION_SEC is 12s")
	if "NotificationFilter.should_toast" not in leader:
		_fail("LeaderEventUI does not call NotificationFilter.should_toast")
	else:
		_pass("LeaderEventUI filters HUD toasts")
	if "toggle_notification_log" not in leader:
		_fail("LeaderEventUI missing toggle_notification_log")
	else:
		_pass("LeaderEventUI exposes notification log toggle")
	var bar := _read(SRC_BAR)
	if 'add_item("Notification Log", 8)' not in bar:
		_fail("TopInfoBar Menu is missing Notification Log")
	else:
		_pass("TopInfoBar Menu has Notification Log")
	if not ResourceLoader.exists(SRC_FILTER):
		_fail("NotificationFilter.gd missing")
	else:
		_pass("NotificationFilter.gd present")
	if not ResourceLoader.exists(SRC_PREFS):
		_fail("NotificationPreferences.gd missing")
	else:
		_pass("NotificationPreferences.gd present")
	var mount_src := _read("res://scripts/ui/NotificationSettingsMount.gd")
	if "ensure_in_pause_scroll" not in mount_src or "SettingsPinScroll" not in mount_src:
		_fail("NotificationSettingsMount does not wrap SettingsPin in a scroll")
	else:
		_pass("SettingsPin is wrapped in SettingsPinScroll for 1280×800 reachability")
	if "SettingsPinPad" not in mount_src or "margin_left" not in mount_src:
		_fail("SettingsPinScroll missing left pad for Idle pause / Missed items")
	else:
		_pass("SettingsPinScroll has left pad so settings copy is not clipped")
	for path in FORBIDDEN:
		if not ResourceLoader.exists(path):
			_fail("forbidden-path missing (unexpected): " + path)


func _test_filter() -> void:
	var filt: GDScript = load(SRC_FILTER) as GDScript
	if filt == null:
		_fail("NotificationFilter failed to load")
		return
	var player := "GER"
	var drop_infra: Dictionary = {
		"title": "Infrastructure Complete",
		"body": "SOV completed a rail yard in Smolensk.",
		"category": "infrastructure",
	}
	if bool(filt.call("should_toast", drop_infra, player)):
		_fail("routine AI infrastructure toast was not filtered")
	else:
		_pass("routine AI infrastructure toast filtered")
	var keep_player: Dictionary = {
		"title": "Infrastructure Complete",
		"body": "GER finished roads in Köln.",
		"category": "infrastructure",
	}
	if not bool(filt.call("should_toast", keep_player, player)):
		_fail("player infrastructure toast was filtered")
	else:
		_pass("player infrastructure toast kept")
	var drop_doctrine: Dictionary = {
		"title": "Doctrine Change",
		"body": "FRA adopted Superior Firepower.",
		"category": "doctrine",
	}
	if bool(filt.call("should_toast", drop_doctrine, player)):
		_fail("routine AI doctrine toast was not filtered")
	else:
		_pass("routine AI doctrine toast filtered")
	var drop_tech: Dictionary = {
		"title": "Research Complete",
		"body": "ITA finished Basic Machine Tools.",
		"category": "technology",
	}
	if bool(filt.call("should_toast", drop_tech, player)):
		_fail("routine AI tech toast was not filtered")
	else:
		_pass("routine AI tech toast filtered")
	var keep_war: Dictionary = {
		"title": "War declared",
		"body": "GER declared war on POL.",
		"category": "war",
	}
	if not bool(filt.call("should_toast", keep_war, player)):
		_fail("war toast was filtered")
	else:
		_pass("war toast kept")
	var keep_dip: Dictionary = {
		"title": "Alliance",
		"body": "ITA joined the Axis.",
		"category": "diplomatic",
	}
	if not bool(filt.call("should_toast", keep_dip, player)):
		_fail("diplomatic toast was filtered")
	else:
		_pass("diplomatic toast kept")
	if bool(filt.call("should_toast_simple", "Smolensk infra project ~45% complete (ETA 12d)", false, player)):
		_fail("infra progress line was not filtered")
	else:
		_pass("infra progress line filtered")
	if not bool(filt.call("should_toast_simple", "Road spine started — Köln hub.", false, player)):
		_fail("IX-1 Road spine toast was filtered")
	else:
		_pass("IX-1 Road spine toast kept")
	if not bool(filt.call("should_toast_simple", "Save failed", true, player)):
		_fail("error toast was filtered")
	else:
		_pass("error toast kept")


func _test_prefs() -> void:
	var prefs: GDScript = load(SRC_PREFS) as GDScript
	if prefs == null:
		_fail("NotificationPreferences failed to load")
		return
	prefs.call("reset_for_test")
	var dur := float(prefs.call("duration_sec"))
	if not is_equal_approx(dur, 12.0):
		_fail("default duration_sec is %s not 12" % str(dur))
	else:
		_pass("default duration is 12s")
	var news_d := float(prefs.call("effective_news_duration"))
	if not is_equal_approx(news_d, 12.0):
		_fail("effective_news_duration is %s not 12" % str(news_d))
	else:
		_pass("effective news duration 12s")
	prefs.call("set_duration_sec", 8.0)
	if not is_equal_approx(float(prefs.call("duration_sec")), 8.0):
		_fail("set_duration_sec did not stick")
	else:
		_pass("duration slider value persists in cache")
	prefs.call("set_manual_dismiss", true)
	if not bool(prefs.call("manual_dismiss")):
		_fail("manual_dismiss did not stick")
	elif float(prefs.call("effective_news_duration")) >= 0.0:
		_fail("manual dismiss did not disable auto fade")
	else:
		_pass("manual dismiss returns duration -1")
	prefs.call("reset_for_test")
	if bool(prefs.call("manual_dismiss")):
		_fail("reset_for_test left manual_dismiss on")
	else:
		_pass("reset_for_test restores defaults")


func _test_history_and_log() -> void:
	var ui: Node = root.get_node_or_null("LeaderEventUI")
	if ui == null:
		_fail("LeaderEventUI autoload missing")
		return
	if "news_history" in ui:
		ui.news_history.clear()
	ui.call("post_news", "Infrastructure Complete", "SOV finished a factory.", "infrastructure")
	ui.call("post_news", "War declared", "GER declared war on POL.", "war")
	ui.call("post_news", "Doctrine Change", "FRA adopted a new doctrine.", "doctrine")
	var recent: Variant = ui.call("get_recent_news", 10)
	var n := 0
	if recent is Array:
		n = (recent as Array).size()
	if n < 3:
		_fail("news_history did not keep filtered AI entries (got %d)" % n)
	else:
		_pass("news_history records filtered AI entries")
	if not ui.has_method("open_notification_log"):
		_fail("open_notification_log missing")
		return
	ui.call("open_notification_log")
	if not bool(ui.call("notification_log_is_open")):
		_fail("notification log did not open")
	else:
		_pass("notification log opens from HUD API")
	ui.call("close_notification_log")
	if bool(ui.call("notification_log_is_open")):
		_fail("notification log did not close")
	else:
		_pass("notification log closes")


func _test_settings_mount() -> void:
	var mount: GDScript = load("res://scripts/ui/NotificationSettingsMount.gd") as GDScript
	if mount == null:
		_fail("NotificationSettingsMount failed to load")
		return
	var host := VBoxContainer.new()
	host.name = "SettingsPin"
	root.add_child(host)
	var block: Variant = mount.call("fill_into", host)
	if not (block is Control):
		_fail("fill_into did not return a Control")
		host.queue_free()
		return
	var slider := host.find_child("NotificationDurationSlider", true, false)
	var manual := host.find_child("NotificationManualDismiss", true, false)
	if slider == null or manual == null:
		_fail("settings block missing slider or manual-dismiss")
	else:
		_pass("settings injects duration slider and manual dismiss")
	host.queue_free()


func _test_pause_settings_reachable() -> void:
	DisplayServer.window_set_size(Vector2i(1280, 800))
	if root != null:
		root.size = Vector2i(1280, 800)
	var menu_scr: GDScript = load("res://scripts/ui/MainMenu.gd") as GDScript
	if menu_scr == null:
		_fail("MainMenu.gd failed to load")
		return
	var menu: Node = menu_scr.new()
	menu.name = "MainMenu"
	root.add_child(menu)
	await process_frame
	await process_frame
	var mount: GDScript = load("res://scripts/ui/NotificationSettingsMount.gd") as GDScript
	if mount != null and mount.has_method("ensure_in_pause_scroll"):
		mount.call("ensure_in_pause_scroll", self)
	await process_frame
	await process_frame
	var pin := menu.find_child("SettingsPin", true, false) as Control
	var pin_scroll := menu.find_child("SettingsPinScroll", true, false) as ScrollContainer
	var hdr := menu.find_child("NotificationSettingsHeader", true, false) as Control
	var slider := menu.find_child("NotificationDurationSlider", true, false) as Control
	var manual := menu.find_child("NotificationManualDismiss", true, false) as Control
	var settings_hdr := menu.find_child("SettingsHeader", true, false) as Control
	var tut_hdr := menu.find_child("TutorialSettingsHeader", true, false) as Control
	var auto_hdr := menu.find_child("AutosaveSettingsHeader", true, false) as Control
	var mute := menu.find_child("MuteAudio", true, false) as Control
	if pin == null or pin_scroll == null:
		_fail("real Pause/Settings missing SettingsPin or SettingsPinScroll")
		menu.queue_free()
		return
	if not _is_ancestor(pin_scroll, pin):
		_fail("SettingsPin is not inside SettingsPinScroll")
	else:
		_pass("SettingsPin lives inside SettingsPinScroll")
	var pad := menu.find_child("SettingsPinPad", true, false) as MarginContainer
	if pad == null or pad.get_theme_constant("margin_left") < 6:
		_fail("SettingsPinPad missing or left margin < 6px")
	else:
		_pass("SettingsPinPad left margin keeps Idle pause / Missed items off the clip edge")
	if hdr == null or slider == null or manual == null:
		_fail("NOTIFICATIONS / Toast duration / manual-dismiss missing on real Pause panel")
		menu.queue_free()
		return
	_pass("real Pause/Settings mounts NOTIFICATIONS + slider + manual-dismiss")
	if settings_hdr == null or tut_hdr == null or auto_hdr == null:
		_fail("SETTINGS / TUTORIAL / AUTOSAVE headers missing on Pause panel")
	else:
		_pass("SETTINGS / TUTORIAL / AUTOSAVE present on Pause panel")
	var vp := Rect2(Vector2.ZERO, Vector2(1280, 800))
	if mute != null:
		var mute_box := mute.get_global_rect()
		if not vp.intersects(mute_box):
			_fail("Mute was pushed off 1280×800 (must stay pinned at top of settings scroll)")
		else:
			_pass("Mute stays on-screen at 1280×800")
	if not _is_ancestor(pin_scroll, slider) or not _is_ancestor(pin_scroll, manual):
		_fail("toast controls are not in SettingsPinScroll")
		menu.queue_free()
		return
	_pass("toast controls are descendants of SettingsPinScroll")
	var all_ok := true
	var to_show: Array[Control] = [hdr, slider, manual]
	for ctrl in to_show:
		_scroll_child_into_view(pin_scroll, ctrl)
		await process_frame
		var sbox: Rect2 = pin_scroll.get_global_rect()
		var cbox: Rect2 = ctrl.get_global_rect()
		if not sbox.intersects(cbox):
			all_ok = false
			_fail("%s not reachable in SettingsPinScroll (scroll=%s ctrl=%s)" % [str(ctrl.name), str(sbox), str(cbox)])
	if all_ok:
		_pass("NOTIFICATIONS / Toast duration / manual-dismiss reachable at 1280×800")
	var scroll_box := pin_scroll.get_global_rect()
	if not vp.intersects(scroll_box):
		_fail("SettingsPinScroll itself is off the 1280×800 viewport")
	else:
		_pass("SettingsPinScroll sits in the 1280×800 viewport")
	menu.queue_free()


func _scroll_child_into_view(scroll: ScrollContainer, ctrl: Control) -> void:
	if scroll == null or ctrl == null:
		return
	var sbox: Rect2 = scroll.get_global_rect()
	var cbox: Rect2 = ctrl.get_global_rect()
	if sbox.size.y < 1.0:
		return
	var delta: float = cbox.position.y - sbox.position.y
	if delta < 0.0:
		scroll.scroll_vertical = maxi(0, scroll.scroll_vertical + int(delta) - 8)
		return
	var overflow: float = cbox.end.y - sbox.end.y
	if overflow > 0.0:
		scroll.scroll_vertical = scroll.scroll_vertical + int(overflow) + 8


func _is_ancestor(ancestor: Node, node: Node) -> bool:
	var walk: Node = node
	while walk != null:
		if walk == ancestor:
			return true
		walk = walk.get_parent()
	return false
