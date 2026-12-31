extends SceneTree

## Windowed 1280×800 ITA 1936 screenshots for Wave 3 Fix R1.
## Opens screens through TopInfoBar the way a player does (Lead / Dipl / Trade / Agnt).
##
##   DISPLAY=:99 EOA_PLAYER_TAG=ITA EOA_SMOKE_AUTO_BEGIN=1 \
##     tools/run_godot.sh --path . --resolution 1280x800 \
##     -s res://scripts/core/WindowedWave3R1LiveShots.gd

const PLAY_SIZE := Vector2i(1280, 800)
const TAG := "ITA"
const ROME := 710963
const WAIT_MAP_SECS := 420
const SETTLE_FRAMES := 24
const OUT_DIRS: PackedStringArray = [
	"/opt/cursor/artifacts",
	"/cursor/stores/self/eoa-wave3-r1-shots",
]

enum Phase {
	WAIT_MAP,
	SETTLE,
	LEADERS_OPEN,
	LEADERS_REOPEN,
	CAMPIONI,
	DIPLOMACY,
	TRADE,
	TRADE_TAB,
	AGENTS,
	DONE,
}

var _phase: int = Phase.WAIT_MAP
var _after_settle: int = Phase.LEADERS_OPEN
var _t0_msec: int = 0
var _settle_left: int = 0
var _last_wait_log: int = -1
var _pending_shot_name: String = ""
var _finished := false
var _ok := true


func _init() -> void:
	_t0_msec = Time.get_ticks_msec()
	OS.set_environment("EOA_PLAYER_TAG", TAG)
	OS.set_environment("EOA_SMOKE_AUTO_BEGIN", "1")
	OS.set_environment("EOA_SMOKE_ADVANCE_PAST_PLUS6", "0")
	OS.set_environment("EOA_CAMPAIGN_LOOP", "1")
	OS.set_environment("EOA_SCENARIO_EARLY_WARS", "0")
	OS.set_environment("EOA_CALENDAR_AUTOSAVE", "0")
	call_deferred("_start")


func _start() -> void:
	var ds := DisplayServer.get_name()
	_log("WindowedWave3R1LiveShots: DisplayServer=%s" % ds)
	if ds == "headless":
		_log("FAIL headless_display — need Xvfb/windowed")
		quit(1)
		return
	DisplayServer.window_set_size(PLAY_SIZE)
	if root is Window:
		(root as Window).size = PLAY_SIZE
		(root as Window).gui_embed_subwindows = true
	var err := change_scene_to_file("res://scenes/TestScenario.tscn")
	if err != OK:
		_log("FAIL scene_load %d" % err)
		quit(1)
		return
	_phase = Phase.WAIT_MAP
	if not process_frame.is_connected(_on_process):
		process_frame.connect(_on_process)


func _on_process() -> void:
	match _phase:
		Phase.WAIT_MAP:
			_tick_wait_map()
		Phase.SETTLE:
			_settle_left -= 1
			if _settle_left <= 0:
				if not _pending_shot_name.is_empty():
					_flush_shot(_pending_shot_name)
					_pending_shot_name = ""
				_phase = _after_settle
		Phase.LEADERS_OPEN:
			_do_leaders_open()
		Phase.LEADERS_REOPEN:
			_do_leaders_reopen()
		Phase.CAMPIONI:
			_do_campioni()
		Phase.DIPLOMACY:
			_do_diplomacy()
		Phase.TRADE:
			_do_trade()
		Phase.TRADE_TAB:
			_do_trade_tab()
		Phase.AGENTS:
			_do_agents()
		Phase.DONE:
			_finish()


func _go_settle(next_phase: int, frames: int = SETTLE_FRAMES) -> void:
	_after_settle = next_phase
	_settle_left = frames
	_phase = Phase.SETTLE


func _queue_shot(name: String, next_phase: int) -> void:
	_pending_shot_name = name
	_after_settle = next_phase
	_settle_left = 18
	_phase = Phase.SETTLE


func _tick_wait_map() -> void:
	var elapsed := int((Time.get_ticks_msec() - _t0_msec) / 1000.0)
	if elapsed >= WAIT_MAP_SECS:
		_log("FAIL map_timeout")
		quit(1)
		return
	if elapsed != _last_wait_log and elapsed > 0 and elapsed % 15 == 0:
		_last_wait_log = elapsed
		_log("wait_map elapsed=%d n=%d closed=%s" % [elapsed, _province_count(), str(_title_has_closed())])
	_dismiss_title()
	if not _map_is_ready():
		return
	_log("map_ready elapsed=%d n=%d" % [elapsed, _province_count()])
	_pause_clock()
	_boot_ita()
	_frame_rome()
	_go_settle(Phase.LEADERS_OPEN, 36)


func _do_leaders_open() -> void:
	var bar := _top_bar()
	if bar == null:
		_log("FAIL no TopInfoBar")
		quit(1)
		return
	_close_named("LeaderAssignmentScreen")
	_close_named("DiplomacyView")
	if bar.has_method("_on_leaders_pressed"):
		bar.call("_on_leaders_pressed")
	_log("opened Leaders")
	_queue_shot("01_leaders_open", Phase.LEADERS_REOPEN)


func _do_leaders_reopen() -> void:
	var bar := _top_bar()
	if bar == null:
		_finish()
		return
	if bar.has_method("_on_leaders_pressed"):
		bar.call("_on_leaders_pressed")
	if bar.has_method("_on_leaders_pressed"):
		bar.call("_on_leaders_pressed")
	_log("reopened Leaders")
	_queue_shot("02_leaders_reopen", Phase.CAMPIONI)


func _do_campioni() -> void:
	var screen := _find_named("LeaderAssignmentScreen")
	if screen != null and screen.has_method("_select_national_position_inline"):
		screen.call("_select_national_position_inline", "chief_of_navy", false)
	var campioni := _find_row_named(screen, "Campioni")
	if campioni == null:
		campioni = _find_row_named(screen, "Inigo")
	if campioni != null:
		var assign_btn := campioni.find_child("RowAssignButton", true, false) as Button
		if assign_btn != null and not assign_btn.disabled:
			assign_btn.pressed.emit()
		elif screen != null and screen.has_method("select_leader_for_test"):
			screen.call("select_leader_for_test", str(campioni.get_meta("leader_id")))
	_log("Campioni Chief of Navy")
	_pending_shot_name = "03_leaders_campioni"
	_go_settle(Phase.DIPLOMACY, 24)


func _do_diplomacy() -> void:
	var bar := _top_bar()
	_close_named("LeaderAssignmentScreen")
	if bar != null and bar.has_method("_on_diplomacy_pressed"):
		bar.call("_on_diplomacy_pressed")
	var dip := _find_named("DiplomacyView")
	if dip != null and dip.has_method("focus_country"):
		dip.call("focus_country", "FRA")
	_log("opened Diplomacy FRA")
	_queue_shot("04_diplomacy_france", Phase.TRADE)


func _do_trade() -> void:
	var bar := _top_bar()
	_close_named("DiplomacyView")
	if bar != null and bar.has_method("_on_trade_pressed"):
		bar.call("_on_trade_pressed")
	var trade := _find_named("TradeMarketView")
	var pm: Node = root.get_node_or_null("ProductionManager")
	if pm != null and pm.has_method("add_stockpile"):
		pm.call("add_stockpile", {"steel": 5000.0, "oil": 5000.0})
	if trade != null and trade.has_method("_set_mode"):
		trade.call("_set_mode", "MY_OFFERS")
	if trade != null:
		var create_btn := trade.find_child("CreateOfferButton", true, false) as Button
		if create_btn != null:
			create_btn.pressed.emit()
	_log("Create Offer (then My Offers after Public Market deferred)")
	_go_settle(Phase.TRADE_TAB, 22)


func _do_trade_tab() -> void:
	var trade := _find_named("TradeMarketView")
	if trade != null:
		var my_btn := trade.find_child("MyOffersButton", true, false) as Button
		if my_btn == null:
			for child in _all_buttons(trade):
				if child.text == "My Offers":
					my_btn = child
					break
		if my_btn != null:
			my_btn.pressed.emit()
		elif trade.has_method("_set_mode"):
			trade.call("_set_mode", "MY_OFFERS")
	_log("My Offers tab")
	_queue_shot("05_my_offers", Phase.AGENTS)


func _all_buttons(n: Node) -> Array[Button]:
	var out: Array[Button] = []
	if n is Button:
		out.append(n as Button)
	for c in n.get_children():
		out.append_array(_all_buttons(c))
	return out


func _do_agents() -> void:
	var bar := _top_bar()
	_close_named("TradeMarketView")
	_close_named("DiplomacyView")
	_close_named("LeaderAssignmentScreen")
	if bar != null and bar.has_method("_on_agents_pressed"):
		bar.call("_on_agents_pressed")
	_log("opened Agents")
	_queue_shot("06_agents_portraits", Phase.DONE)


func _finish() -> void:
	if _finished:
		return
	_finished = true
	_phase = Phase.DONE
	_log("WindowedWave3R1LiveShots: RESULT=%s" % ("PASS" if _ok else "FAIL"))
	if OS.has_method("flush_stdout"):
		OS.call("flush_stdout")
	quit(0 if _ok else 1)


func _flush_shot(name: String) -> void:
	RenderingServer.force_draw()
	var vp := root.get_viewport()
	if vp == null:
		_ok = false
		_log("shot %s no viewport" % name)
		return
	var tex := vp.get_texture()
	if tex == null:
		_ok = false
		_log("shot %s no texture" % name)
		return
	var img := tex.get_image()
	if img == null or img.is_empty():
		_ok = false
		_log("shot %s empty image" % name)
		return
	for d in OUT_DIRS:
		DirAccess.make_dir_recursive_absolute(d)
		var path := "%s/%s.png" % [d, name]
		var err := img.save_png(path)
		_log("SHOT %s err=%d %dx%d" % [path, err, img.get_width(), img.get_height()])


func _boot_ita() -> void:
	var lm: Node = root.get_node_or_null("LeaderManager")
	if lm != null and lm.has_method("set_player_country_tag"):
		lm.call("set_player_country_tag", TAG)
	if lm != null and lm.has_method("boot_living_player"):
		lm.call("boot_living_player", TAG)
	var bar := _top_bar()
	if bar != null:
		if "player_country_tag" in bar:
			bar.set("player_country_tag", TAG)
		if bar.has_method("set_living_player_nation"):
			bar.call("set_living_player_nation", TAG)


func _frame_rome() -> void:
	var mm: Node = root.get_node_or_null("MapManager")
	var pos := Vector2.ZERO
	if mm != null and mm.has_method("get_province_centroid"):
		pos = mm.call("get_province_centroid", ROME) as Vector2
	if pos == Vector2.ZERO:
		pos = Vector2(2100, 1450)
	var mr := _map_renderer()
	if mr != null and mr.has_method("lock_pixel_guard_camera"):
		mr.call("lock_pixel_guard_camera", pos, 1.05)
		return
	var cam := _camera()
	if cam == null:
		return
	cam.zoom = Vector2(1.05, 1.05)
	cam.global_position = pos
	cam.enabled = true
	cam.make_current()


func _top_bar() -> Node:
	var layer := _ui_layer()
	if layer != null:
		var bar: Node = layer.get_node_or_null("TopInfoBar")
		if bar != null:
			return bar
	return _find_named("TopInfoBar")


func _ui_layer() -> Node:
	var scene := current_scene
	if scene != null:
		var layer: Node = scene.get_node_or_null("UILayer")
		if layer != null:
			return layer
	return root.get_node_or_null("UILayer")


func _find_named(nm: String) -> Node:
	var layer := _ui_layer()
	if layer != null:
		var hosted: Node = layer.get_node_or_null(nm)
		if hosted != null and is_instance_valid(hosted):
			return hosted
	var on_root: Node = root.get_node_or_null(nm)
	if on_root != null:
		return on_root
	return root.find_child(nm, true, false)


func _close_named(nm: String) -> void:
	var n := _find_named(nm)
	if n == null:
		return
	if n is Window:
		(n as Window).hide()
	n.queue_free()


func _find_row_named(screen: Node, needle: String) -> Control:
	if screen == null:
		return null
	var list := screen.find_child("AvailableLeadersContent", true, false)
	if list == null:
		list = screen
	for child in list.get_children():
		if not (child is Control):
			continue
		var blob := ""
		if child is Label:
			blob = (child as Label).text
		var title := child.find_child("NameLabel", true, false) as Label
		if title != null:
			blob = title.text
		if needle in blob or needle in child.name:
			return child as Control
	return null


func _map_is_ready() -> bool:
	if not _title_has_closed():
		return false
	if _province_count() < 3000:
		return false
	if _map_renderer() == null:
		return false
	if _top_bar() == null:
		return false
	return true


func _title_has_closed() -> bool:
	var tm: Node = root.get_node_or_null("TimeManager")
	if tm != null and tm.has_method("living_title_has_closed"):
		if bool(tm.call("living_title_has_closed")):
			return true
	var boot: Node = root.find_child("LivingTitleBoot", true, false)
	if boot != null and bool(boot.get("_closed")):
		return true
	if boot == null and _province_count() >= 3000:
		return int((Time.get_ticks_msec() - _t0_msec) / 1000.0) >= 8
	return false


func _province_count() -> int:
	var mm: Node = root.get_node_or_null("MapManager")
	if mm != null and mm.has_method("get_province_count"):
		return int(mm.call("get_province_count"))
	return 0


func _dismiss_title() -> void:
	var boot: Node = root.find_child("LivingTitleBoot", true, false)
	if boot == null:
		return
	if bool(boot.get("_closed")):
		return
	OS.set_environment("EOA_SMOKE_AUTO_BEGIN", "1")
	if boot.has_method("apply_smoke_auto_begin"):
		boot.call("apply_smoke_auto_begin")
	if not bool(boot.get("_closed")) and boot.has_method("handle_live_begin"):
		boot.call("handle_live_begin")
	if boot is CanvasItem:
		(boot as CanvasItem).visible = false


func _pause_clock() -> void:
	var tm: Node = root.get_node_or_null("TimeManager")
	if tm != null and tm.has_method("set_paused"):
		tm.call("set_paused", true)
	elif tm != null and "paused" in tm:
		tm.set("paused", true)


func _map_renderer() -> Node:
	var nodes: Array = get_nodes_in_group("map_renderer")
	if nodes.size() > 0 and nodes[0] is Node:
		return nodes[0] as Node
	return root.find_child("WorldMap", true, false)


func _camera() -> Camera2D:
	var mr := _map_renderer()
	if mr != null:
		var cam := mr.get_node_or_null("MapCamera") as Camera2D
		if cam != null:
			return cam
	var vp := root.get_viewport()
	if vp != null:
		return vp.get_camera_2d()
	return null


func _log(msg: String) -> void:
	print("WindowedWave3R1LiveShots: ", msg)
